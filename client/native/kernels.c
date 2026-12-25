// The loops all the time of an embedding is spent in (FR-7.8): the matrix
// product, the attention of one head, the gated activation, the normalization
// and the rotary positions. And the one of the graph's layout (FR-8.5): the
// nodes pushing each other apart.
// `lib/native/kernels.dart` calls them, and has the same in Dart for where
// this library is missing.
//
// The matrix product has a kernel per processor: AVX2 with FMA when an x86
// processor has them (asked once, at run time), else SSE2; NEON on ARM. Each
// works out a few rows of x against four rows of w at once, so that a value
// read is used several times and the sums stay in registers. The others
// are plain loops that the compiler turns into vector code.

#include <math.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#if defined(_WIN32)
#define EXPORT __declspec(dllexport)
#else
#define EXPORT __attribute__((visibility("default"))) __attribute__((used))
#endif

#if defined(__x86_64__) || defined(_M_X64)
#define X64 1
#include <immintrin.h>
#if defined(_MSC_VER)
#include <intrin.h>
#define TARGET_AVX2
#else
#include <cpuid.h>
#define TARGET_AVX2 __attribute__((target("avx2,fma")))
#endif
#elif defined(__aarch64__) || defined(_M_ARM64)
#define ARM64 1
#include <arm_neon.h>
#endif

#if defined(_MSC_VER)
#define INLINE static __forceinline
#define RESTRICT __restrict
#else
#define INLINE static inline __attribute__((always_inline))
#define RESTRICT restrict
#endif

typedef void (*kernel)(const float *x, const float *w, float *y,
                       int32_t tokens, int32_t inputs, int32_t stride);

// Every kernel: y[t * stride + k] = sum over j of x[t * inputs + j] *
// w[k * inputs + j], for each token t and the four outputs k.

#if X64

static float sum4(__m128 v) {
  __m128 s = _mm_add_ps(v, _mm_movehl_ps(v, v));
  return _mm_cvtss_f32(_mm_add_ss(s, _mm_shuffle_ps(s, s, 1)));
}

static void sse2(const float *x, const float *w, float *y, int32_t tokens,
                 int32_t inputs, int32_t stride) {
  const float *w1 = w + inputs, *w2 = w1 + inputs, *w3 = w2 + inputs;
  for (int32_t t = 0; t < tokens; t += 2) {
    const int two = t + 1 < tokens;
    const float *a = x + (size_t)t * inputs;
    const float *b = two ? a + inputs : a;
    __m128 a0 = _mm_setzero_ps(), a1 = a0, a2 = a0, a3 = a0;
    __m128 b0 = a0, b1 = a0, b2 = a0, b3 = a0;
    for (int32_t j = 0; j < inputs; j += 4) {
      const __m128 p = _mm_loadu_ps(a + j), q = _mm_loadu_ps(b + j);
      __m128 c = _mm_loadu_ps(w + j);
      a0 = _mm_add_ps(a0, _mm_mul_ps(p, c));
      b0 = _mm_add_ps(b0, _mm_mul_ps(q, c));
      c = _mm_loadu_ps(w1 + j);
      a1 = _mm_add_ps(a1, _mm_mul_ps(p, c));
      b1 = _mm_add_ps(b1, _mm_mul_ps(q, c));
      c = _mm_loadu_ps(w2 + j);
      a2 = _mm_add_ps(a2, _mm_mul_ps(p, c));
      b2 = _mm_add_ps(b2, _mm_mul_ps(q, c));
      c = _mm_loadu_ps(w3 + j);
      a3 = _mm_add_ps(a3, _mm_mul_ps(p, c));
      b3 = _mm_add_ps(b3, _mm_mul_ps(q, c));
    }
    float *o = y + (size_t)t * stride;
    o[0] = sum4(a0), o[1] = sum4(a1), o[2] = sum4(a2), o[3] = sum4(a3);
    if (!two) break;
    o += stride;
    o[0] = sum4(b0), o[1] = sum4(b1), o[2] = sum4(b2), o[3] = sum4(b3);
  }
}

// The sums of four registers, one per output.
TARGET_AVX2 static void store4(float *o, __m256 a, __m256 b, __m256 c,
                               __m256 d) {
  const __m256 s = _mm256_hadd_ps(_mm256_hadd_ps(a, b), _mm256_hadd_ps(c, d));
  _mm_storeu_ps(o, _mm_add_ps(_mm256_castps256_ps128(s),
                              _mm256_extractf128_ps(s, 1)));
}

TARGET_AVX2 static void avx2(const float *x, const float *w, float *y,
                             int32_t tokens, int32_t inputs, int32_t stride) {
  const float *w1 = w + inputs, *w2 = w1 + inputs, *w3 = w2 + inputs;
  for (int32_t t = 0; t < tokens; t += 3) {
    const int32_t left = tokens - t;
    const float *a = x + (size_t)t * inputs;
    const float *b = left > 1 ? a + inputs : a;
    const float *d = left > 2 ? b + inputs : a;
    __m256 a0 = _mm256_setzero_ps(), a1 = a0, a2 = a0, a3 = a0;
    __m256 b0 = a0, b1 = a0, b2 = a0, b3 = a0;
    __m256 d0 = a0, d1 = a0, d2 = a0, d3 = a0;
    for (int32_t j = 0; j < inputs; j += 8) {
      const __m256 p = _mm256_loadu_ps(a + j), q = _mm256_loadu_ps(b + j);
      const __m256 r = _mm256_loadu_ps(d + j);
      __m256 c = _mm256_loadu_ps(w + j);
      a0 = _mm256_fmadd_ps(p, c, a0);
      b0 = _mm256_fmadd_ps(q, c, b0);
      d0 = _mm256_fmadd_ps(r, c, d0);
      c = _mm256_loadu_ps(w1 + j);
      a1 = _mm256_fmadd_ps(p, c, a1);
      b1 = _mm256_fmadd_ps(q, c, b1);
      d1 = _mm256_fmadd_ps(r, c, d1);
      c = _mm256_loadu_ps(w2 + j);
      a2 = _mm256_fmadd_ps(p, c, a2);
      b2 = _mm256_fmadd_ps(q, c, b2);
      d2 = _mm256_fmadd_ps(r, c, d2);
      c = _mm256_loadu_ps(w3 + j);
      a3 = _mm256_fmadd_ps(p, c, a3);
      b3 = _mm256_fmadd_ps(q, c, b3);
      d3 = _mm256_fmadd_ps(r, c, d3);
    }
    float *o = y + (size_t)t * stride;
    store4(o, a0, a1, a2, a3);
    if (left > 1) store4(o + stride, b0, b1, b2, b3);
    if (left > 2) store4(o + 2 * (size_t)stride, d0, d1, d2, d3);
  }
}

// AVX2 and FMA, and a system that saves their registers.
static int has_avx2(void) {
  uint32_t r1[4] = {0}, r7[4] = {0};
#if defined(_MSC_VER)
  __cpuid((int *)r1, 0);
  if (r1[0] < 7) return 0;
  __cpuid((int *)r1, 1);
  __cpuidex((int *)r7, 7, 0);
#else
  if (!__get_cpuid(1, &r1[0], &r1[1], &r1[2], &r1[3])) return 0;
  if (!__get_cpuid_count(7, 0, &r7[0], &r7[1], &r7[2], &r7[3])) return 0;
#endif
  const uint32_t fma = 1u << 12, osxsave = 1u << 27, avx = 1u << 28;
  if ((r1[2] & (fma | osxsave | avx)) != (fma | osxsave | avx)) return 0;
  if (!(r7[1] & (1u << 5))) return 0;
  uint64_t saved;
#if defined(_MSC_VER)
  saved = _xgetbv(0);
#else
  uint32_t low, high;
  __asm__("xgetbv" : "=a"(low), "=d"(high) : "c"(0));
  saved = low;
#endif
  return (saved & 6) == 6;
}

#elif ARM64

static void neon(const float *x, const float *w, float *y, int32_t tokens,
                 int32_t inputs, int32_t stride) {
  const float *w1 = w + inputs, *w2 = w1 + inputs, *w3 = w2 + inputs;
  for (int32_t t = 0; t < tokens; t += 4) {
    const int32_t left = tokens - t;
    const float *a = x + (size_t)t * inputs;
    const float *b = left > 1 ? a + inputs : a;
    const float *d = left > 2 ? b + inputs : a;
    const float *e = left > 3 ? d + inputs : a;
    float32x4_t a0 = vdupq_n_f32(0), a1 = a0, a2 = a0, a3 = a0;
    float32x4_t b0 = a0, b1 = a0, b2 = a0, b3 = a0;
    float32x4_t d0 = a0, d1 = a0, d2 = a0, d3 = a0;
    float32x4_t e0 = a0, e1 = a0, e2 = a0, e3 = a0;
    for (int32_t j = 0; j < inputs; j += 4) {
      const float32x4_t p = vld1q_f32(a + j), q = vld1q_f32(b + j);
      const float32x4_t r = vld1q_f32(d + j), s = vld1q_f32(e + j);
      const float32x4_t c0 = vld1q_f32(w + j), c1 = vld1q_f32(w1 + j);
      const float32x4_t c2 = vld1q_f32(w2 + j), c3 = vld1q_f32(w3 + j);
      a0 = vfmaq_f32(a0, p, c0), a1 = vfmaq_f32(a1, p, c1);
      a2 = vfmaq_f32(a2, p, c2), a3 = vfmaq_f32(a3, p, c3);
      b0 = vfmaq_f32(b0, q, c0), b1 = vfmaq_f32(b1, q, c1);
      b2 = vfmaq_f32(b2, q, c2), b3 = vfmaq_f32(b3, q, c3);
      d0 = vfmaq_f32(d0, r, c0), d1 = vfmaq_f32(d1, r, c1);
      d2 = vfmaq_f32(d2, r, c2), d3 = vfmaq_f32(d3, r, c3);
      e0 = vfmaq_f32(e0, s, c0), e1 = vfmaq_f32(e1, s, c1);
      e2 = vfmaq_f32(e2, s, c2), e3 = vfmaq_f32(e3, s, c3);
    }
    float *o = y + (size_t)t * stride;
    vst1q_f32(o, vpaddq_f32(vpaddq_f32(a0, a1), vpaddq_f32(a2, a3)));
    if (left < 2) break;
    o += stride;
    vst1q_f32(o, vpaddq_f32(vpaddq_f32(b0, b1), vpaddq_f32(b2, b3)));
    if (left < 3) break;
    o += stride;
    vst1q_f32(o, vpaddq_f32(vpaddq_f32(d0, d1), vpaddq_f32(d2, d3)));
    if (left < 4) break;
    o += stride;
    vst1q_f32(o, vpaddq_f32(vpaddq_f32(e0, e1), vpaddq_f32(e2, e3)));
  }
}

#else

// Any other processor (a 32-bit phone): eight sums, which the compiler puts
// in registers of its own.
static void plain(const float *x, const float *w, float *y, int32_t tokens,
                  int32_t inputs, int32_t stride) {
  for (int32_t t = 0; t < tokens; t++) {
    const float *a = x + (size_t)t * inputs;
    for (int k = 0; k < 4; k++) {
      const float *c = w + (size_t)k * inputs;
      float s[8] = {0};
      for (int32_t j = 0; j < inputs; j += 8) {
        for (int i = 0; i < 8; i++) s[i] += a[j + i] * c[j + i];
      }
      y[(size_t)t * stride + k] =
          s[0] + s[1] + s[2] + s[3] + s[4] + s[5] + s[6] + s[7];
    }
  }
}

#endif

#if X64
// Asked again at worst: the answer is always the same.
static int use_avx2(void) {
  static volatile int answer = -1;
  if (answer < 0) answer = has_avx2();
  return answer;
}
#endif

// y = x w', where x has `tokens` rows of `inputs` floats and w has `outputs`
// rows of `inputs`. y has `tokens` rows, `stride` floats apart. `inputs` is a
// multiple of 8 and `outputs` of 4.
EXPORT void cephal_matmul(const float *x, const float *w, float *y,
                          int32_t tokens, int32_t inputs, int32_t outputs,
                          int32_t stride) {
#if X64
  const kernel run = use_avx2() ? avx2 : sse2;
#elif ARM64
  const kernel run = neon;
#else
  const kernel run = plain;
#endif
  for (int32_t o = 0; o < outputs; o += 4) {
    run(x, w + (size_t)o * inputs, y + o, tokens, inputs, stride);
  }
}

// e^x to about 1e-7 of its value, 0 below -87 (Cephes' expf).
INLINE float exp_of(float x) {
  const float in = x < -87.0f ? -87.0f : x > 88.0f ? 88.0f : x;
  const float half = in < 0 ? -0.5f : 0.5f;
  const int32_t k = (int32_t)(in * 1.44269504088896341f + half);
  const float f = (float)k;
  const float r = in - f * 0.693359375f + f * 2.12194440e-4f;
  float p = 1.9875691500e-4f;
  p = p * r + 1.3981999507e-3f;
  p = p * r + 8.3334519073e-3f;
  p = p * r + 4.1665795894e-2f;
  p = p * r + 1.6666665459e-1f;
  p = p * r + 5.0000001201e-1f;
  p = p * r * r + r + 1.0f;
  const int32_t bits = (k + 127) << 23;
  float scale;
  memcpy(&scale, &bits, 4);
  return x < -87.0f ? 0.0f : p * scale;
}

INLINE void attend(const float *RESTRICT q, const float *RESTRICT k,
                   const float *RESTRICT v, float *RESTRICT y,
                   float *RESTRICT scratch, int32_t n, int32_t stride,
                   int32_t out_stride, int32_t d, int32_t window,
                   float scale) {
  // The keys on their side: a value of the query is then used against every
  // token at once.
  float *RESTRICT keys = scratch + n;
  for (int32_t i = 0; i < d; i++) {
    for (int32_t s = 0; s < n; s++) {
      keys[(size_t)i * n + s] = k[(size_t)s * stride + i];
    }
  }
  float *RESTRICT score = scratch;
  for (int32_t t = 0; t < n; t++) {
    const int32_t from = t > window ? t - window : 0;
    const int32_t to = n - t > window + 1 ? t + window + 1 : n;
    const float *RESTRICT query = q + (size_t)t * stride;
    for (int32_t s = from; s < to; s++) score[s] = 0;
    for (int32_t i = 0; i < d; i += 4) {
      const float a = query[i] * scale, b = query[i + 1] * scale;
      const float c = query[i + 2] * scale, e = query[i + 3] * scale;
      const float *RESTRICT ka = keys + (size_t)i * n;
      const float *RESTRICT kb = ka + n, *RESTRICT kc = kb + n;
      const float *RESTRICT ke = kc + n;
      for (int32_t s = from; s < to; s++) {
        score[s] += a * ka[s] + b * kb[s] + c * kc[s] + e * ke[s];
      }
    }
    float max = score[from];
    for (int32_t s = from; s < to; s++) max = score[s] > max ? score[s] : max;
    for (int32_t s = from; s < to; s++) score[s] = exp_of(score[s] - max);
    float sum = 0;
    for (int32_t s = from; s < to; s++) sum += score[s];
    float *RESTRICT out = y + (size_t)t * out_stride;
    for (int32_t i = 0; i < d; i++) out[i] = 0;
    for (int32_t s = from; s < to; s++) {
      const float p = score[s] / sum;
      const float *RESTRICT value = v + (size_t)s * stride;
      for (int32_t i = 0; i < d; i++) out[i] += p * value[i];
    }
  }
}

INLINE void gate(const float *RESTRICT x, float *RESTRICT y, int32_t tokens,
                 int32_t size) {
  for (int32_t t = 0; t < tokens; t++) {
    const float *RESTRICT a = x + (size_t)t * 2 * size;
    const float *RESTRICT b = a + size;
    float *RESTRICT out = y + (size_t)t * size;
    for (int32_t i = 0; i < size; i++) {
      out[i] = a[i] / (1.0f + exp_of(-a[i])) * b[i];
    }
  }
}

#if X64
TARGET_AVX2 static void attend_avx2(const float *q, const float *k,
                                    const float *v, float *y, float *scratch,
                                    int32_t n, int32_t stride,
                                    int32_t out_stride, int32_t d,
                                    int32_t window, float scale) {
  attend(q, k, v, y, scratch, n, stride, out_stride, d, window, scale);
}

TARGET_AVX2 static void gate_avx2(const float *x, float *y, int32_t tokens,
                                  int32_t size) {
  gate(x, y, tokens, size);
}
#endif

// The attention of one head: q, k and v have `n` rows, `stride` floats apart,
// of which the head has `d` (a multiple of 4); y has as many, `out_stride`
// apart. A token looks at those
// at most `window` away. `scratch` has room for n * (d + 1) floats.
EXPORT void cephal_attend(const float *q, const float *k, const float *v,
                          float *y, float *scratch, int32_t n, int32_t stride,
                          int32_t out_stride, int32_t d, int32_t window,
                          float scale) {
#if X64
  if (use_avx2()) {
    attend_avx2(q, k, v, y, scratch, n, stride, out_stride, d, window, scale);
    return;
  }
#endif
  attend(q, k, v, y, scratch, n, stride, out_stride, d, window, scale);
}

// y = silu(a) * b, where each row of x is a then b, `size` floats each.
EXPORT void cephal_gated_silu(const float *x, float *y, int32_t tokens,
                              int32_t size) {
#if X64
  if (use_avx2()) {
    gate_avx2(x, y, tokens, size);
    return;
  }
#endif
  gate(x, y, tokens, size);
}

// Layer normalization without a bias: each of the `tokens` rows of x, `size`
// floats each (a multiple of 8), brought to a mean of 0 and a variance of 1,
// then scaled by w. y may be x.
EXPORT void cephal_normalize(const float *x, const float *w, float *y,
                             int32_t tokens, int32_t size, float eps) {
  for (int32_t t = 0; t < tokens; t++) {
    const float *row = x + (size_t)t * size;
    float *out = y + (size_t)t * size;
    float sums[8] = {0};
    for (int32_t j = 0; j < size; j += 8) {
      for (int i = 0; i < 8; i++) sums[i] += row[j + i];
    }
    float mean = 0;
    for (int i = 0; i < 8; i++) mean += sums[i];
    mean /= (float)size;
    float squares[8] = {0};
    for (int32_t j = 0; j < size; j += 8) {
      for (int i = 0; i < 8; i++) {
        const float d = row[j + i] - mean;
        squares[i] += d * d;
      }
    }
    float variance = 0;
    for (int i = 0; i < 8; i++) variance += squares[i];
    const float inverse = 1.0f / sqrtf(variance / (float)size + eps);
    for (int32_t j = 0; j < size; j++) out[j] = (row[j] - mean) * inverse * w[j];
  }
}

// Rotary positions, in place: `heads` heads of `d` floats at the start of each
// of the `n` rows of x, `stride` floats apart. The value i of a head and the
// value i + d / 2 turn by the angle whose cosine and sine are at
// [t * d / 2 + i].
EXPORT void cephal_rotate(float *x, const float *cosines, const float *sines,
                          int32_t n, int32_t stride, int32_t heads, int32_t d) {
  const int32_t half = d / 2;
  for (int32_t t = 0; t < n; t++) {
    const float *RESTRICT c = cosines + (size_t)t * half;
    const float *RESTRICT s = sines + (size_t)t * half;
    for (int32_t head = 0; head < heads; head++) {
      float *RESTRICT a = x + (size_t)t * stride + (size_t)head * d;
      float *RESTRICT b = a + half;
      for (int32_t i = 0; i < half; i++) {
        const float p = a[i], q = b[i];
        a[i] = p * c[i] - q * s[i];
        b[i] = q * c[i] + p * s[i];
      }
    }
  }
}

// The push of node j on node i when they are at one place: apart in a fixed
// direction, the same each time (`ForceLayout.run`).
static void push_near(int32_t i, int32_t j, float k2, float *fx, float *fy) {
  const int32_t a = i < j ? i : j, b = i < j ? j : i;
  const float side = i < j ? 1.0f : -1.0f;
  const float ex = 0.1f * (float)(((a - b) % 7 + 7) % 7 - 3);
  const float ey = 0.1f * (float)((a + b) % 5 - 2) + 0.05f;
  const float f = side * k2 / (ex * ex + ey * ey);
  *fx += ex * f;
  *fy += ey * f;
}

// Adds to fx and fy how the n nodes at (x, y) push each of the nodes from..to
// apart: k2 / d along the line between two, d their distance.
EXPORT void cephal_repel(const float *RESTRICT x, const float *RESTRICT y,
                         float *RESTRICT fx, float *RESTRICT fy, int32_t n,
                         int32_t from, int32_t to, float k2) {
  const float near = 0.01f;
  for (int32_t i = from; i < to; i++) {
    float sx = 0, sy = 0;
    // How many are at the place of i, itself among them.
    int32_t close = 0;
    int32_t j = 0;
#if X64
    const __m128 xi = _mm_set1_ps(x[i]), yi = _mm_set1_ps(y[i]);
    const __m128 k = _mm_set1_ps(k2), limit = _mm_set1_ps(near);
    __m128 ax = _mm_setzero_ps(), ay = ax;
    __m128i c = _mm_setzero_si128();
    for (; j + 4 <= n; j += 4) {
      const __m128 ex = _mm_sub_ps(xi, _mm_loadu_ps(x + j));
      const __m128 ey = _mm_sub_ps(yi, _mm_loadu_ps(y + j));
      const __m128 d2 = _mm_add_ps(_mm_mul_ps(ex, ex), _mm_mul_ps(ey, ey));
      const __m128 is_near = _mm_cmplt_ps(d2, limit);
      const __m128 f = _mm_andnot_ps(is_near, _mm_div_ps(k, d2));
      ax = _mm_add_ps(ax, _mm_mul_ps(ex, f));
      ay = _mm_add_ps(ay, _mm_mul_ps(ey, f));
      c = _mm_sub_epi32(c, _mm_castps_si128(is_near));
    }
    sx = sum4(ax), sy = sum4(ay);
    int32_t counts[4];
    _mm_storeu_si128((__m128i *)counts, c);
    close = counts[0] + counts[1] + counts[2] + counts[3];
#elif ARM64
    const float32x4_t xi = vdupq_n_f32(x[i]), yi = vdupq_n_f32(y[i]);
    const float32x4_t k = vdupq_n_f32(k2), limit = vdupq_n_f32(near);
    float32x4_t ax = vdupq_n_f32(0), ay = ax;
    uint32x4_t c = vdupq_n_u32(0);
    for (; j + 4 <= n; j += 4) {
      const float32x4_t ex = vsubq_f32(xi, vld1q_f32(x + j));
      const float32x4_t ey = vsubq_f32(yi, vld1q_f32(y + j));
      const float32x4_t d2 = vaddq_f32(vmulq_f32(ex, ex), vmulq_f32(ey, ey));
      const uint32x4_t is_near = vcltq_f32(d2, limit);
      const float32x4_t f = vbslq_f32(is_near, vdupq_n_f32(0), vdivq_f32(k, d2));
      ax = vfmaq_f32(ax, ex, f);
      ay = vfmaq_f32(ay, ey, f);
      c = vsubq_u32(c, is_near);
    }
    sx = vaddvq_f32(ax), sy = vaddvq_f32(ay);
    close = (int32_t)vaddvq_u32(c);
#endif
    for (; j < n; j++) {
      const float ex = x[i] - x[j], ey = y[i] - y[j];
      const float d2 = ex * ex + ey * ey;
      if (d2 < near) {
        close++;
        continue;
      }
      const float f = k2 / d2;
      sx += ex * f;
      sy += ey * f;
    }
    for (j = 0; close > 1 && j < n; j++) {
      const float ex = x[i] - x[j], ey = y[i] - y[j];
      if (j != i && ex * ex + ey * ey < near) push_near(i, j, k2, &sx, &sy);
    }
    fx[i] += sx;
    fy[i] += sy;
  }
}
