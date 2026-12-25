# antique-engine

Build scripts and patches for the Chromium-based engine of Antique, a browser profile manager for Windows.

- `CHROMIUM_VERSION`: the Chromium tag to build
- `args.gn`: build arguments
- `patches/series`: patches in the order they are applied; empty means unmodified Chromium
- `shaders/`: HLSL that `gpu.patch` puts into ANGLE and Dawn
- `third_party/`: licenses of what the patches use
- `.github/workflows/build.yml`: the build, started manually from the Actions tab. With `state_run` it continues from the state of an earlier run and compiles only what the patches changed
