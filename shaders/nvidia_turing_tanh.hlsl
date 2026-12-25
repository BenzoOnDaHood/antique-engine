// tanh of NVIDIA cards since Turing, bit for bit. Comes after nvidia_turing_trig.hlsl. Only for DXC: FXC makes tanh
// from exp, which is the same on Pascal. The larger the number, the more segments there are for each power of two.
static const int3 antique_tanh_table[51] = {
  int3(131072, 32768, -4), int3(262140, 65532, -24), int3(524248, 131048, -208), int3(1048236, 130952, -328),
  int3(1571716, 130788, -440), int3(2094424, 261168, -2544), int3(3136536, 259904, -3552), int3(4172596, 258128, -4472),
  int3(5200620, 255888, -5408), int3(6218744, 253184, -6320), int3(7225152, 250024, -7128), int3(8218080, 493088, -33104),
  int3(10157208, 476480, -38592), int3(12024448, 457144, -42976), int3(13809984, 435608, -46304), int3(15506000, 825136, -197184),
  int3(18609312, 725984, -201216), int3(21312208, 625008, -193216), int3(23619344, 528176, -177376), int3(25555088, 439376, -157168),
  int3(27155824, 360816, -135648), int3(28463888, 293072, -114304), int3(29522280, 236008, -94768), int3(30371904, 188720, -77472),
  int3(31049608, 150080, -62752), int3(31587440, 118800, -50304), int3(32012536, 93728, -40144), int3(32347456, 73748, -31892),
  int3(32610690, 57884, -25180), int3(32817162, 45348, -19796), int3(32978842, 35492, -15568), int3(33105314, 27740, -12188),
  int3(33204138, 21670, -9552), int3(33281310, 16914, -7468), int3(33341530, 13198, -5840), int3(33388508, 10292, -4556),
  int3(33425140, 8024, -3556), int3(33453696, 6254, -2772), int3(33475954, 4874, -2164), int3(33493296, 3798, -1684),
  int3(33506810, 2958, -1308), int3(33517338, 2304, -1016), int3(33525540, 1794, -788), int3(33532000, 5272, -7008),
  int3(33546176, 1944, -2592), int3(33551392, 712, -928), int3(33553312, 264, -352), int3(33554024, 96, -128),
  int3(33554280, 40, -64), int3(33554376, 16, -32), int3(33554408, 8, -16)
};
static const uint2 antique_tanh_split[11] = {
  uint2(0, 0), uint2(0, 1), uint2(0, 2), uint2(1, 3), uint2(1, 5), uint2(2, 7), uint2(2, 11), uint2(2, 15), uint2(3, 19),
  uint2(4, 27), uint2(3, 43)
};

float antique_tanh(float x) {
  uint bits = asuint(x), sign = bits & 0x80000000, e = (bits >> 23) & 0xff, m = bits & 0x7fffff;
  uint2 split = antique_tanh_split[clamp(int(e) - 119, 0, 10)];
  float r = antique_polynomial(antique_tanh_table[split.y + (m >> (23 - split.x))], (m >> (6 - split.x)) & 0x1ffff, sign, false);
  if (e >= 130) r = asfloat(sign | 0x3f800000);
  if (e < 119 || (e == 0xff && m != 0)) r = x;
  return r;
}
float2 antique_tanh(float2 x) { return float2(antique_tanh(x.x), antique_tanh(x.y)); }
float3 antique_tanh(float3 x) { return float3(antique_tanh(x.xy), antique_tanh(x.z)); }
float4 antique_tanh(float4 x) { return float4(antique_tanh(x.xy), antique_tanh(x.zw)); }
#define tanh antique_tanh
#line 1
