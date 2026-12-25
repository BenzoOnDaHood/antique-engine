// Matrices for nvidia_turing_f16.hlsl. Every element of a product is a dot product of a row and a column.
// round and widen have other names here: DXC takes float4 for float2x2 and does not know which one is meant.
#define ANTIQUE_F16_SHAPE(R, C) \
  float##R##x##C antique_f16_round_matrix(float##R##x##C m) { \
    for (uint r = 0; r < R; r++) m[r] = antique_f16_round(m[r]); \
    return m; \
  } \
  float##R##x##C antique_f16_widen_matrix(float##R##x##C m) { \
    for (uint r = 0; r < R; r++) m[r] = antique_f16_widen(m[r]); \
    return m; \
  } \
  float##R antique_f16_mul(float##R##x##C m, float##C v) { \
    float##R x; \
    for (uint r = 0; r < R; r++) x[r] = antique_f16_dot(m[r], v); \
    return x; \
  } \
  float##C antique_f16_mul(float##R v, float##R##x##C m) { \
    float##C##x##R t = transpose(m); \
    float##C x; \
    for (uint c = 0; c < C; c++) x[c] = antique_f16_dot(v, t[c]); \
    return x; \
  }
ANTIQUE_F16_SHAPE(2, 2)
ANTIQUE_F16_SHAPE(2, 3)
ANTIQUE_F16_SHAPE(2, 4)
ANTIQUE_F16_SHAPE(3, 2)
ANTIQUE_F16_SHAPE(3, 3)
ANTIQUE_F16_SHAPE(3, 4)
ANTIQUE_F16_SHAPE(4, 2)
ANTIQUE_F16_SHAPE(4, 3)
ANTIQUE_F16_SHAPE(4, 4)
#define ANTIQUE_F16_PRODUCT(R, K, C) \
  float##R##x##C antique_f16_mul(float##R##x##K a, float##K##x##C b) { \
    float##R##x##C m; \
    for (uint r = 0; r < R; r++) m[r] = antique_f16_mul(a[r], b); \
    return m; \
  }
#define ANTIQUE_F16_PRODUCTS(R, K) ANTIQUE_F16_PRODUCT(R, K, 2) ANTIQUE_F16_PRODUCT(R, K, 3) ANTIQUE_F16_PRODUCT(R, K, 4)
ANTIQUE_F16_PRODUCTS(2, 2)
ANTIQUE_F16_PRODUCTS(2, 3)
ANTIQUE_F16_PRODUCTS(2, 4)
ANTIQUE_F16_PRODUCTS(3, 2)
ANTIQUE_F16_PRODUCTS(3, 3)
ANTIQUE_F16_PRODUCTS(3, 4)
ANTIQUE_F16_PRODUCTS(4, 2)
ANTIQUE_F16_PRODUCTS(4, 3)
ANTIQUE_F16_PRODUCTS(4, 4)

float antique_f16_determinant(float2x2 m) {
  return antique_f16_round(antique_f16_round(m[1].y * m[0].x) - antique_f16_round(m[1].x * m[0].y));
}
// a.x * b.x - a.y * b.y + a.z * b.z, from left to right.
float antique_f16_cofactors(float3 a, float3 b) {
  float3 p = antique_f16_round(a * b);
  return antique_f16_round(antique_f16_round(p.x - p.y) + p.z);
}
float antique_f16_determinant(float3x3 m) {
  float3 a = antique_f16_round(m[2].zzy * m[1].yxx), b = antique_f16_round(m[2].yxx * m[1].zzy);
  return antique_f16_cofactors(antique_f16_round(a - b), m[0]);
}
float antique_f16_determinant(float4x4 m) {
  float4 p = m[2], q = m[3];
  float3 a = antique_f16_round(q.wwz * p.zyy), b = antique_f16_round(q.zyy * p.wwz);
  float3 low = antique_f16_round(a - b);  // zw, yw, yz
  float3 c = antique_f16_round(q.wzy * p.xxx), d = antique_f16_round(q.xxx * p.wzy);
  float3 high = antique_f16_round(c - d);  // xw, xz, xy
  float4 r = float4(antique_f16_cofactors(m[1].yzw, low), antique_f16_cofactors(m[1].xzw, float3(low.x, high.x, high.y)),
                    antique_f16_cofactors(m[1].xyw, float3(low.y, high.x, high.z)),
                    antique_f16_cofactors(m[1].xyz, float3(low.z, high.y, high.z)));
  float4 s = antique_f16_round(m[0] * r);
  return antique_f16_round(antique_f16_round(antique_f16_round(s.x - s.y) + s.z) - s.w);
}
#line 1
