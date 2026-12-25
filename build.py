"""Builds Chromium on a Windows machine, or in time-limited stages on GitHub-hosted runners.

  python build.py fetch                      sources, toolchain, patches, gn gen
  python build.py patch                      other patches for sources that were built before
  python build.py compile [--until-minute 290] ninja until it finishes or the time is up

ENGINE_WORK is the folder for sources and output, C:/b by default. It needs about 100 GB.

The minute is counted from STAGE_STARTED (unix time), so a slow download leaves less time
for compiling, not for saving the state. `compile` writes finished=true|false to GITHUB_OUTPUT.
"""
import argparse
import os
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent
WORK = Path(os.environ.get('ENGINE_WORK', 'C:/b'))
SRC = WORK / 'src'
DEPOT = WORK / 'depot_tools'
OUT = SRC / 'out' / 'Release'
VERSION = (ROOT / 'CHROMIUM_VERSION').read_text().strip()

GCLIENT = '''solutions = [{
  "name": "src",
  "url": "https://chromium.googlesource.com/chromium/src.git",
  "managed": False,
  "custom_deps": {"src/third_party/angle/third_party/VK-GL-CTS/src": None},
  "custom_vars": {"checkout_configuration": "small", "checkout_pgo_profiles": True},
}]
'''


def environment(update=False):
    env = dict(os.environ, DEPOT_TOOLS_WIN_TOOLCHAIN='0', DEPOT_TOOLS_METRICS='0')
    env['PATH'] = f'{DEPOT}{os.pathsep}{env["PATH"]}'
    # Only for this build: the git settings of the user stay as they are.
    env.update(GIT_CONFIG_COUNT='2', GIT_CONFIG_KEY_0='core.longpaths', GIT_CONFIG_VALUE_0='true',
               GIT_CONFIG_KEY_1='core.autocrlf', GIT_CONFIG_VALUE_1='false')
    if not update:
        env['DEPOT_TOOLS_UPDATE'] = '0'
    return env


def run(*cmd, cwd=WORK, **kw):
    print('>', *cmd, flush=True)
    subprocess.run([str(c) for c in cmd], cwd=cwd, check=True, env=environment(**kw))


def patches():
    lines = (line.strip() for line in (ROOT / 'patches' / 'series').read_text().splitlines())
    return [ROOT / 'patches' / line for line in lines if line and not line.startswith('#')]


def git(*args, cwd=None):
    """Output of a git command for the sources, split at NUL."""
    out = subprocess.run(['git', *map(str, args)], cwd=cwd or SRC, check=True, stdout=subprocess.PIPE, env=environment()).stdout
    return [item for item in out.decode().split('\0') if item]


def by_repository(names):
    """Files grouped by their git repository: ANGLE, Dawn and others have their own inside the sources."""
    groups = {}
    for name in sorted(names):
        folder = (SRC / name).parent
        while not (folder / '.git').exists():
            folder = folder.parent
        groups.setdefault(folder, []).append((SRC / name).relative_to(folder).as_posix())
    return groups


def apply_patches():
    """Brings the sources to the current patches. Files that stay the same keep their time, so ninja skips them."""
    listed = WORK / 'patched.txt'
    before = set(listed.read_text(encoding='utf8').split()) if listed.exists() else set()
    now = {line.split('\t')[2] for patch in patches() for line in git('apply', '--numstat', '-z', patch)}
    old = {}
    for name in before:
        old[name] = (SRC / name).read_bytes(), (SRC / name).stat().st_mtime_ns
        (SRC / name).unlink()
    for folder, names in by_repository(before).items():
        ours = git('ls-files', '-z', '--', *names, cwd=folder)
        if ours:  # The rest are new files made by patches.
            run('git', 'checkout', '-q', 'HEAD', '--', *ours, cwd=folder)
    for patch in patches():
        run('git', 'apply', '--verbose', patch, cwd=SRC)
    for name, (data, time_ns) in old.items():
        if (SRC / name).exists() and (SRC / name).read_bytes() == data:
            os.utime(SRC / name, ns=(time_ns, time_ns))
        else:
            print('Changed since the last build:', name, flush=True)
    listed.write_text('\n'.join(sorted(now)), encoding='utf8')


def generate():
    OUT.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(ROOT / 'args.gn', OUT / 'args.gn')
    run(SRC / 'buildtools' / 'win' / 'gn.exe', 'gen', OUT, '--fail-on-unused-args', cwd=SRC)


def fetch():
    WORK.mkdir(parents=True, exist_ok=True)
    # Safe to repeat after a failure: finished clones are kept.
    if not (DEPOT / '.git').exists():
        run('git', 'clone', '-q', '--depth=1', 'https://chromium.googlesource.com/chromium/tools/depot_tools.git', DEPOT)
    # The first run downloads the Python that depot_tools uses.
    run(DEPOT / 'update_depot_tools.bat', update=True)
    # Two commits: the build writes the last change into the version files and needs its parent.
    if not (SRC / 'DEPS').exists():
        run('git', 'clone', '-q', '-c', 'advice.detachedHead=false', '-b', VERSION, '--depth=2',
            'https://chromium.googlesource.com/chromium/src.git', SRC)
    (WORK / '.gclient').write_text(GCLIENT)
    run(DEPOT / 'gclient.bat', 'sync', '--no-history', '-D')
    apply_patches()
    generate()


def run_limited(cmd, seconds, cwd=None, env=None):
    """Exit code of the command, or None if it was interrupted because the time was up."""
    process = subprocess.Popen([str(c) for c in cmd], cwd=cwd, env=env, creationflags=subprocess.CREATE_NEW_PROCESS_GROUP)
    try:
        return process.wait(None if seconds is None else max(seconds, 1))
    except subprocess.TimeoutExpired:
        # Ninja removes half-written files on Ctrl+Break, so the next stage does not trust them.
        process.send_signal(signal.CTRL_BREAK_EVENT)
        try:
            process.wait(180)
        except subprocess.TimeoutExpired:
            subprocess.run(['taskkill', '/T', '/F', '/PID', str(process.pid)], check=False)
            process.wait()
        return None


def compile_(until_minute, jobs):
    end = None if until_minute is None else float(os.environ.get('STAGE_STARTED') or time.time()) + until_minute * 60
    left = lambda: None if end is None else end - time.time()
    if end is not None:
        print(f'Compiling for up to {left() / 60:.0f} min', flush=True)
    # -k 0: one error does not stop everything else.
    ninja = [SRC / 'third_party' / 'ninja' / 'ninja.exe', '-j', jobs, '-k', 0, '-C', OUT]
    # Patched files first: a mistake in a patch shows up in hours, not in days.
    sources = [line for line in (WORK / 'patched.txt').read_text(encoding='utf8').split() if line.endswith(('.cc', '.cpp'))]
    code = run_limited([*ninja, *(f'../../{name}^' for name in sources)], left(), cwd=SRC, env=environment()) if sources else 0
    if code == 0:
        print('Patched files are compiled', flush=True)
        code = run_limited([*ninja, 'chrome', 'mini_installer'], left(), cwd=SRC, env=environment())
    if code:
        sys.exit(code)
    if os.environ.get('GITHUB_OUTPUT'):
        with open(os.environ['GITHUB_OUTPUT'], 'a', encoding='utf8') as f:
            f.write(f'finished={"true" if code == 0 else "false"}\n')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('command', choices=['fetch', 'patch', 'compile'])
    parser.add_argument('--until-minute', type=float, help='no limit if omitted')
    parser.add_argument('--jobs', type=int, default=4)
    options = parser.parse_args()
    if options.command == 'fetch':
        fetch()
    elif options.command == 'patch':
        apply_patches()
        generate()
    else:
        compile_(options.until_minute, options.jobs)
