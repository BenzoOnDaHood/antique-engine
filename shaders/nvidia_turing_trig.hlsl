// sin, cos and tan of NVIDIA cards since Turing, bit for bit, for cards that round differently.
//
// The card multiplies the angle by 1/2pi and drops the low bits, takes 25 bits of the fraction of a turn and
// looks up one of 64 quadratic polynomials. The square is made without partial products below 2^19 and the
// result is truncated. The table and the rule for the square are from PantheonSim, Apache License 2.0:
// https://github.com/pantheongpu/pantheonsim (include/vgpu/exec/mufu_model.hpp, mufu_tables.inc)
static const int3 antique_table[64] = {
  int3(0, 205896, -112), int3(823463, 205840, -384), int3(1646436, 205648, -608), int3(2468414, 205344, -880),
  int3(3288906, 204904, -1096), int3(4107418, 204352, -1368), int3(4923453, 203672, -1608), int3(5736526, 202864, -1832),
  int3(6546141, 201944, -2096), int3(7351816, 200896, -2336), int3(8153060, 199728, -2576), int3(8949394, 198440, -2816),
  int3(9740335, 197032, -3048), int3(10525413, 195504, -3280), int3(11304145, 193864, -3528), int3(12076070, 192104, -3760),
  int3(12840725, 190224, -3976), int3(13597643, 188232, -4200), int3(14346367, 186128, -4424), int3(15086452, 183912, -4648),
  int3(15817450, 181584, -4864), int3(16538916, 179152, -5096), int3(17250422, 176608, -5312), int3(17951542, 173952, -5504),
  int3(18641840, 171200, -5720), int3(19320916, 168336, -5904), int3(19988350, 165376, -6104), int3(20643746, 162320, -6320),
  int3(21286703, 159160, -6496), int3(21916841, 155912, -6712), int3(22533776, 152560, -6872), int3(23137138, 149120, -7048),
  int3(23726565, 145592, -7232), int3(24301698, 141976, -7408), int3(24862194, 138272, -7568), int3(25407711, 134488, -7736),
  int3(25937924, 130624, -7904), int3(26452518, 126672, -8032), int3(26951170, 122656, -8200), int3(27433593, 118560, -8344),
  int3(27899488, 114392, -8472), int3(28348583, 110152, -8592), int3(28780594, 105856, -8744), int3(29195273, 101488, -8856),
  int3(29592364, 97064, -8984), int3(29971632, 92576, -9088), int3(30332846, 88032, -9184), int3(30675788, 83440, -9296),
  int3(31000253, 78792, -9376), int3(31306042, 74104, -9480), int3(31592974, 69368, -9568), int3(31860879, 64584, -9624),
  int3(32109590, 59768, -9704), int3(32338961, 54912, -9760), int3(32548845, 50032, -9840), int3(32739132, 45112, -9888),
  int3(32909694, 40168, -9936), int3(33060432, 35200, -9976), int3(33191257, 30208, -10000), int3(33302087, 25208, -10064),
  int3(33392857, 20184, -10080), int3(33463517, 15144, -10080), int3(33514014, 10104, -10104), int3(33544326, 5056, -10120)
};

// The highest bit. Its neighbour is cleared, otherwise the conversion to float may round up to the next power.
int antique_top(uint v) { return int(asuint(float(v & ~(v >> 1))) >> 23) - 127; }

uint antique_square(uint x) {
  uint h = x >> 9, l = x & 0x1ff;
  return ((h * h) >> 1) + ((l >> 8) & (0 - ((h >> 1) & 1))) + ((l >> 7) & (0 - ((h >> 2) & 1))) +
         ((l >> 6) & (0 - ((h >> 3) & 1))) + ((l >> 5) & (0 - ((h >> 4) & 1))) + ((l >> 4) & (0 - ((h >> 5) & 1))) +
         ((l >> 3) & (0 - ((h >> 6) & 1))) + ((l >> 2) & (0 - ((h >> 7) & 1)));
}

// Segment i of the polynomials at x, the sum has 40 bits after the point and is kept as a * 256 + b.
float antique_polynomial(int3 c, uint x, uint sign, bool last) {
  int s = int(antique_square(x)), low = c.y * int(x & 0xff) + c.z * (s & 0xff);
  uint a = uint(c.x) * 128 + uint(c.y * int(x >> 8) + c.z * (s >> 8) + (low >> 8)), b = uint(low & 0xff);
  bool tiny = a < 0x1000000;
  uint v = tiny ? (a << 8) | b : a;
  int extra = antique_top(v) - 23;
  if (extra > 0) v = (v >> uint(extra)) << uint(extra);
  uint r = asuint(float(v) * (tiny ? 9.094947017729282e-13 : 2.3283064365386963e-10));
  if (last && a < 0x80000000) r = 0x3f800000;  // The sum did not fit into 40 bits: exactly 1.
  if (v == 0) r = 0;
  return asfloat(r | sign);
}

float antique_unit(float angle, bool cosine) {
  uint bits = asuint(angle), sign = cosine ? 0 : bits & 0x80000000, e = (bits >> 23) & 0xff, m = (bits & 0x7fffff) | 0x800000;
  // m * 0xA2F983, that is 1/2pi, the upper 24 bits without rounding.
  uint m1 = m >> 12, m0 = m & 0xfff, mid = m1 * 0x983 + m0 * 0xA2F + ((m0 * 0x983) >> 12), p = m1 * 0xA2F + (mid >> 12);
  int shift = int(e) - 127;
  if (p < 0x800000) { p = (p << 1) | ((mid >> 11) & 1); shift--; }
  uint phase = shift >= 25 ? 0 : shift >= 0 ? p << uint(shift) : shift > -24 ? p >> uint(-shift) : 0;
  if (cosine) phase += 0x800000;
  uint z = phase & 0x7fffff;
  if (phase & 0x800000) z ^= 0x7fffff;
  if (phase & 0x1000000) sign ^= 0x80000000;
  float r = antique_polynomial(antique_table[z >> 17], z & 0x1ffff, sign, (z >> 17) == 63);
  if (e == 0) r = cosine ? 1.0 : angle;
  if (e == 0xff) r = asfloat(bits | 0x7fc00000);
  return r;
}

float antique_sin(float x) { return antique_unit(x, false); }
float2 antique_sin(float2 x) { return float2(antique_sin(x.x), antique_sin(x.y)); }
float3 antique_sin(float3 x) { return float3(antique_sin(x.xy), antique_sin(x.z)); }
float4 antique_sin(float4 x) { return float4(antique_sin(x.xy), antique_sin(x.zw)); }
float antique_cos(float x) { return antique_unit(x, true); }
float2 antique_cos(float2 x) { return float2(antique_cos(x.x), antique_cos(x.y)); }
float3 antique_cos(float3 x) { return float3(antique_cos(x.xy), antique_cos(x.z)); }
float4 antique_cos(float4 x) { return float4(antique_cos(x.xy), antique_cos(x.zw)); }
float antique_tan(float x) { return antique_sin(x) / antique_cos(x); }
float2 antique_tan(float2 x) { return antique_sin(x) / antique_cos(x); }
float3 antique_tan(float3 x) { return antique_sin(x) / antique_cos(x); }
float4 antique_tan(float4 x) { return antique_sin(x) / antique_cos(x); }
#define sin antique_sin
#define cos antique_cos
#define tan antique_tan
#line 1
