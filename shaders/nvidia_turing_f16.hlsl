// 16-bit floats of NVIDIA cards since Turing for cards that only have 32-bit ones. Comes after nvidia_turing_trig.hlsl
// and nvidia_turing_tanh.hlsl, only for DXC. Tint prints float for f16 and calls these functions.
//
// Every value is a 32-bit float that a 16-bit one can hold. The card rounds sums, products and most functions to the
// nearest value, and drops the low bits of sqrt, exp2, log2 and tanh. The rest is what DXC makes of the HLSL functions.
float antique_f16_round(float x) {
  uint bits = asuint(x), sign = bits & 0x80000000, a = bits & 0x7fffffff, r = (a + 0xfff + ((a >> 13) & 1)) & 0xffffe000;
  precise float up = asfloat(a) + 0.5, tiny = up - 0.5;  // Leaves multiples of 2^-24.
  if (a < 0x38800000) r = asuint(tiny);
  if (a >= 0x477ff000) r = 0x7f800000;
  if (a > 0x7f800000) { r = 0x7fffffff; sign = 0; }
  return asfloat(r | sign);
}
float antique_f16_cut(float x) {
  uint a = asuint(x) & 0x7fffffff;
  float r = f16tof32(f32tof16(x));
  if (a >= 0x47800000) r = x > 0 ? asfloat(0x7f800000) : asfloat(0xff800000);
  if (a > 0x7f800000) r = asfloat(0x7fffffff);
  return r;
}
// a * b + c with one rounding. If the sum of floats is not exact, its last bit is made odd, then the second rounding is right.
float antique_f16_mad(float a, float b, float c) {
  precise float p = a * b, s = p + c, d = s - p, lost = (p - (s - d)) + (c - d);
  uint bits = asuint(s);
  if (abs(lost) > 0 && (bits & 1) == 0) bits = (lost > 0) == (s > 0) ? bits + 1 : bits - 1;
  return antique_f16_round(asfloat(bits));
}

// To f32: a NaN loses its bits, as on the card.
float antique_f16_widen(float x) { return (asuint(x) & 0x7fffffff) > 0x7f800000 ? asfloat(0x7fffffff) : x; }
uint antique_f16_asuint16(float x) {
  uint bits = asuint(x);
  return (bits & 0x7fffffff) > 0x7f800000 ? ((bits >> 16) & 0x8000) | 0x7c00 | ((bits >> 13) & 0x3ff) : f32tof16(x);
}
float antique_f16_asfloat16(uint h) {
  return (h & 0x7fff) > 0x7c00 ? asfloat(((h & 0x8000) << 16) | 0x7f800000 | ((h & 0x3ff) << 13)) : f16tof32(h & 0xffff);
}

float antique_f16_sin(float x) { return antique_f16_round(sin(x)); }
float antique_f16_cos(float x) { return antique_f16_round(cos(x)); }
float antique_f16_tan(float x) { return antique_f16_round(tan(x)); }
float antique_f16_asin(float x) { return antique_f16_round(asin(x)); }
float antique_f16_acos(float x) { return antique_f16_round(acos(x)); }
float antique_f16_atan(float x) { return antique_f16_round(atan(x)); }
float antique_f16_sinh(float x) { return antique_f16_round(sinh(x)); }
float antique_f16_cosh(float x) { return antique_f16_round(cosh(x)); }
float antique_f16_tanh(float x) { return antique_f16_cut(tanh(x)); }
float antique_f16_sqrt(float x) { return antique_f16_cut(sqrt(x)); }
float antique_f16_rsqrt(float x) { return antique_f16_cut(rsqrt(x)); }
float antique_f16_exp2(float x) { return antique_f16_cut(exp2(x)); }
float antique_f16_log2(float x) { return antique_f16_cut(log2(x)); }
float antique_f16_exp(float x) { return antique_f16_exp2(antique_f16_round(x * 1.4423828125)); }
float antique_f16_log(float x) { return antique_f16_round(antique_f16_log2(x) * 0.693359375); }
float antique_f16_frac(float x) { return antique_f16_round(frac(x)); }

float antique_f16_divide(float a, float b) { return antique_f16_round(a * antique_f16_round(1.0 / b)); }
float antique_f16_pow(float a, float b) { return antique_f16_exp2(antique_f16_round(antique_f16_log2(a) * b)); }
float antique_f16_atan2(float y, float x) {
  float a = antique_f16_atan(antique_f16_divide(y, x)), r = a;
  if (x < 0 && y >= 0) r = antique_f16_round(a + 3.140625);
  if (x < 0 && y < 0) r = antique_f16_round(a - 3.140625);
  if (x == 0 && y < 0) r = -1.5703125;
  if (x == 0 && y >= 0) r = 1.5703125;
  return r;
}
float antique_f16_ldexp(float x, int e) { return antique_f16_round(antique_f16_exp2(antique_f16_round(float(e))) * x); }
float antique_f16_lerp(float a, float b, float c) {
  return antique_f16_round(antique_f16_round(antique_f16_round(b - a) * c) + a);
}
float antique_f16_smoothstep(float low, float high, float x) {
  float s = saturate(antique_f16_divide(antique_f16_round(x - low), antique_f16_round(high - low)));
  return antique_f16_round(antique_f16_round(s * s) * antique_f16_round(3.0 - antique_f16_round(s * 2.0)));
}

// Sums over a subgroup: pairs at the distance of 16, 8, 4, 2 and 1 lanes if all lanes are active, otherwise each lane
// adds what the lanes 1, 2, 4... active ones before it have.
float antique_f16_fold(bool product, float a, float b) { return antique_f16_round(product ? a * b : a + b); }
int antique_f16_highest(uint4 mask) {
  return mask.w ? 96 + int(firstbithigh(mask.w)) : mask.z ? 64 + int(firstbithigh(mask.z)) :
         mask.y ? 32 + int(firstbithigh(mask.y)) : mask.x ? int(firstbithigh(mask.x)) : -1;
}
float antique_f16_scan(bool product, bool exclusive, float x) {
  uint lane = WaveGetLaneIndex();
  uint4 before = WaveActiveBallot(true);
  for (uint i = 0; i < 4; i++) before[i] &= lane >= i * 32 + 32 ? 0xffffffff : lane <= i * 32 ? 0 : (1u << (lane - i * 32)) - 1;
  int from = antique_f16_highest(before);
  if (exclusive) {
    float previous = WaveReadLaneAt(x, from < 0 ? lane : uint(from));
    x = from < 0 ? (product ? 1.0 : 0.0) : previous;
  }
  for (uint d = 1; d < WaveGetLaneCount(); d *= 2) {
    uint source = from < 0 ? lane : uint(from);
    float value = WaveReadLaneAt(x, source);
    int next = WaveReadLaneAt(from, source);
    if (from >= 0) x = antique_f16_fold(product, x, value);
    from = next;
  }
  return x;
}
float antique_f16_reduce(bool product, float x) {
  uint lanes = WaveGetLaneCount();
  if (WaveActiveCountBits(true) == lanes) {
    for (uint d = lanes / 2; d > 0; d /= 2) x = antique_f16_fold(product, x, WaveReadLaneAt(x, WaveGetLaneIndex() ^ d));
    return x;
  }
  return WaveReadLaneAt(antique_f16_scan(product, false, x), uint(antique_f16_highest(WaveActiveBallot(true))));
}
float antique_f16_WaveActiveSum(float x) { return antique_f16_reduce(false, x); }
float antique_f16_WaveActiveProduct(float x) { return antique_f16_reduce(true, x); }
float antique_f16_WavePrefixSum(float x) { return antique_f16_scan(false, true, x); }
float antique_f16_WavePrefixProduct(float x) { return antique_f16_scan(true, true, x); }

#define ANTIQUE_F16_1(R, T, f) \
  R##2 f(T##2 x) { return R##2(f(x.x), f(x.y)); } \
  R##3 f(T##3 x) { return R##3(f(x.x), f(x.y), f(x.z)); } \
  R##4 f(T##4 x) { return R##4(f(x.x), f(x.y), f(x.z), f(x.w)); }
#define ANTIQUE_F16_2(T, f) \
  float2 f(float2 x, T##2 y) { return float2(f(x.x, y.x), f(x.y, y.y)); } \
  float3 f(float3 x, T##3 y) { return float3(f(x.x, y.x), f(x.y, y.y), f(x.z, y.z)); } \
  float4 f(float4 x, T##4 y) { return float4(f(x.x, y.x), f(x.y, y.y), f(x.z, y.z), f(x.w, y.w)); }
#define ANTIQUE_F16_3(f) \
  float2 f(float2 x, float2 y, float2 z) { return float2(f(x.x, y.x, z.x), f(x.y, y.y, z.y)); } \
  float3 f(float3 x, float3 y, float3 z) { return float3(f(x.x, y.x, z.x), f(x.y, y.y, z.y), f(x.z, y.z, z.z)); } \
  float4 f(float4 x, float4 y, float4 z) { \
    return float4(f(x.x, y.x, z.x), f(x.y, y.y, z.y), f(x.z, y.z, z.z), f(x.w, y.w, z.w)); \
  }
ANTIQUE_F16_1(float, float, antique_f16_round)
ANTIQUE_F16_1(float, float, antique_f16_widen)
ANTIQUE_F16_1(uint, float, antique_f16_asuint16)
ANTIQUE_F16_1(float, uint, antique_f16_asfloat16)
ANTIQUE_F16_1(float, float, antique_f16_sin)
ANTIQUE_F16_1(float, float, antique_f16_cos)
ANTIQUE_F16_1(float, float, antique_f16_tan)
ANTIQUE_F16_1(float, float, antique_f16_asin)
ANTIQUE_F16_1(float, float, antique_f16_acos)
ANTIQUE_F16_1(float, float, antique_f16_atan)
ANTIQUE_F16_1(float, float, antique_f16_sinh)
ANTIQUE_F16_1(float, float, antique_f16_cosh)
ANTIQUE_F16_1(float, float, antique_f16_tanh)
ANTIQUE_F16_1(float, float, antique_f16_sqrt)
ANTIQUE_F16_1(float, float, antique_f16_rsqrt)
ANTIQUE_F16_1(float, float, antique_f16_exp2)
ANTIQUE_F16_1(float, float, antique_f16_log2)
ANTIQUE_F16_1(float, float, antique_f16_exp)
ANTIQUE_F16_1(float, float, antique_f16_log)
ANTIQUE_F16_1(float, float, antique_f16_frac)
ANTIQUE_F16_1(float, float, antique_f16_WaveActiveSum)
ANTIQUE_F16_1(float, float, antique_f16_WaveActiveProduct)
ANTIQUE_F16_1(float, float, antique_f16_WavePrefixSum)
ANTIQUE_F16_1(float, float, antique_f16_WavePrefixProduct)
ANTIQUE_F16_2(float, antique_f16_pow)
ANTIQUE_F16_2(float, antique_f16_atan2)
ANTIQUE_F16_2(int, antique_f16_ldexp)
ANTIQUE_F16_3(antique_f16_mad)
ANTIQUE_F16_3(antique_f16_lerp)
ANTIQUE_F16_3(antique_f16_smoothstep)

float antique_f16_dot(float2 a, float2 b) { return antique_f16_mad(a.y, b.y, antique_f16_round(a.x * b.x)); }
float antique_f16_dot(float3 a, float3 b) { return antique_f16_mad(a.z, b.z, antique_f16_dot(a.xy, b.xy)); }
float antique_f16_dot(float4 a, float4 b) { return antique_f16_mad(a.w, b.w, antique_f16_dot(a.xyz, b.xyz)); }
float antique_f16_squares(float2 v) { v = antique_f16_round(v * v); return antique_f16_round(v.x + v.y); }
float antique_f16_squares(float3 v) { return antique_f16_round(antique_f16_squares(v.xy) + antique_f16_round(v.z * v.z)); }
float antique_f16_squares(float4 v) { return antique_f16_round(antique_f16_squares(v.xyz) + antique_f16_round(v.w * v.w)); }
float antique_f16_length(float v) { return abs(v); }
float antique_f16_distance(float a, float b) { return abs(antique_f16_round(a - b)); }
#define ANTIQUE_F16_VECTOR(T) \
  float antique_f16_length(T v) { return antique_f16_sqrt(antique_f16_squares(v)); } \
  float antique_f16_distance(T a, T b) { return antique_f16_length(antique_f16_round(a - b)); } \
  T antique_f16_normalize(T v) { return antique_f16_round(antique_f16_rsqrt(antique_f16_dot(v, v)) * v); } \
  T antique_f16_faceforward(T n, T i, T g) { return antique_f16_dot(g, i) < 0 ? n : -n; } \
  T antique_f16_reflect(T i, T n) { \
    return antique_f16_round(i - antique_f16_round(antique_f16_round(antique_f16_dot(i, n) * 2.0) * n)); \
  } \
  T antique_f16_refract(T i, T n, float eta) { \
    float d = antique_f16_dot(i, n), e = antique_f16_round(1.0 - antique_f16_round(d * d)); \
    float k = antique_f16_round(1.0 - antique_f16_round(antique_f16_round(eta * eta) * e)); \
    float m = antique_f16_round(antique_f16_round(eta * d) + antique_f16_sqrt(k)); \
    T r = antique_f16_round(antique_f16_round(eta * i) - antique_f16_round(m * n)); \
    return k >= 0 ? r : (T)0; \
  }
ANTIQUE_F16_VECTOR(float2)
ANTIQUE_F16_VECTOR(float3)
ANTIQUE_F16_VECTOR(float4)
float3 antique_f16_cross(float3 a, float3 b) {
  return antique_f16_round(antique_f16_round(a.yzx * b.zxy) - antique_f16_round(a.zxy * b.yzx));
}

// Buffers. Two values share a word, so one of them is replaced only if the word has not changed meanwhile.
#define ANTIQUE_F16_LOAD(B) \
  float antique_f16_load(B b, uint at) { return antique_f16_asfloat16(b.Load(at & ~3u) >> ((at & 2) << 3) & 0xffff); } \
  float2 antique_f16_load2(B b, uint at) { uint v = b.Load(at); return antique_f16_asfloat16(uint2(v & 0xffff, v >> 16)); } \
  float4 antique_f16_load4(B b, uint at) { \
    uint2 v = b.Load2(at); \
    return antique_f16_asfloat16(uint4(v.x & 0xffff, v.x >> 16, v.y & 0xffff, v.y >> 16)); \
  } \
  float3 antique_f16_load3(B b, uint at) { return antique_f16_load4(b, at).xyz; }
ANTIQUE_F16_LOAD(ByteAddressBuffer)
ANTIQUE_F16_LOAD(RWByteAddressBuffer)
void antique_f16_store(RWByteAddressBuffer b, uint at, float x) {
  uint shift = (at & 2) << 3, value = antique_f16_asuint16(x) << shift, mask = 0xffffu << shift, old = b.Load(at & ~3u), found;
  [loop] while (true) {
    b.InterlockedCompareExchange(at & ~3u, old, (old & ~mask) | value, found);
    if (found == old) break;
    old = found;
  }
}
void antique_f16_store2(RWByteAddressBuffer b, uint at, float2 x) {
  uint2 v = antique_f16_asuint16(x);
  b.Store(at, v.x | v.y << 16);
}
void antique_f16_store3(RWByteAddressBuffer b, uint at, float3 x) {
  antique_f16_store2(b, at, x.xy);
  antique_f16_store(b, at + 4, x.z);
}
void antique_f16_store4(RWByteAddressBuffer b, uint at, float4 x) {
  uint4 v = antique_f16_asuint16(x);
  b.Store2(at, v.xz | v.yw << 16);
}
#line 1
