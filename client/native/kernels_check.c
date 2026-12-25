// Checks each kernel of kernels.c against the same sums written plainly, on
// the processor it runs on. CI runs it on ARM, which phones and recent Macs
// have and where the tests of the app do not run:
//
//   cc -std=c11 -O3 -Wall -Werror native/kernels_check.c -lm -o check && ./check

#include "kernels.c"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>

static float *values(size_t n, float size) {
  float *v = malloc((n + 1) * sizeof(float));
  for (size_t i = 0; i < n; i++) {
    v[i] = size * (2.0f * (float)rand() / (float)RAND_MAX - 1.0f);
  }
  return v;
}

static int wrong = 0, compared = 0;

static void compare(const char *what, float got, double want) {
  compared++;
  if (fabs(got - want) <= 1e-5 + 2e-5 * fabs(want)) return;
  if (wrong++ < 10) printf("%s: %g, not %g\n", what, got, want);
}

static void product(const char *what, kernel run) {
  const int shapes[][2] = {{1, 8}, {2, 16}, {3, 24}, {4, 8}, {5, 384}, {9, 40}};
  const int stride = 7;
  for (size_t s = 0; s < sizeof shapes / sizeof *shapes; s++) {
    const int tokens = shapes[s][0], inputs = shapes[s][1];
    float *x = values((size_t)tokens * inputs, 1), *w = values(4u * inputs, 1);
    float *y = values((size_t)tokens * stride, 0);
    run(x, w, y, tokens, inputs, stride);
    for (int t = 0; t < tokens; t++) {
      for (int k = 0; k < stride; k++) {
        double sum = 0;
        for (int j = 0; k < 4 && j < inputs; j++) {
          sum += (double)x[t * inputs + j] * w[k * inputs + j];
        }
        // Past the four outputs, nothing is written.
        compare(what, y[t * stride + k], sum);
      }
    }
    free(x), free(w), free(y);
  }
}

static void attention(int n, int window) {
  enum { d = 8, stride = 24, out_stride = 16 };
  float *q = values(n * stride, 2), *k = values(n * stride, 2);
  float *v = values(n * stride, 1), *y = values(n * out_stride, 0);
  float *scratch = values((size_t)n * (d + 1), 0);
  cephal_attend(q, k, v, y, scratch, n, stride, out_stride, d, window, 0.5f);
  for (int t = 0; t < n; t++) {
    double sum = 0, out[d] = {0};
    for (int s = 0; s < n; s++) {
      if (abs(s - t) > window) continue;
      double score = 0;
      for (int i = 0; i < d; i++) {
        score += (double)q[t * stride + i] * k[s * stride + i];
      }
      const double e = exp(score * 0.5);
      sum += e;
      for (int i = 0; i < d; i++) out[i] += e * v[s * stride + i];
    }
    for (int i = 0; i < d; i++) {
      compare("attend", y[t * out_stride + i], out[i] / sum);
    }
  }
  free(q), free(k), free(v), free(y), free(scratch);
}

static void gated(void) {
  enum { tokens = 3, size = 40 };
  float *x = values(tokens * 2 * size, 1), *y = values(tokens * size, 0);
  for (int i = 0; i < tokens * 2 * size; i += 3) x[i] *= 150;
  cephal_gated_silu(x, y, tokens, size);
  for (int t = 0; t < tokens; t++) {
    for (int i = 0; i < size; i++) {
      const double a = x[t * 2 * size + i], b = x[t * 2 * size + size + i];
      compare("gated_silu", y[t * size + i], a / (1 + exp(-a)) * b);
    }
  }
  free(x), free(y);
}

static void normalized(void) {
  enum { tokens = 3, size = 40 };
  float *x = values(tokens * size, 9), *w = values(size, 1);
  float *y = values(tokens * size, 0);
  cephal_normalize(x, w, y, tokens, size, 1e-5f);
  for (int t = 0; t < tokens; t++) {
    double mean = 0, variance = 0;
    for (int i = 0; i < size; i++) mean += x[t * size + i];
    mean /= size;
    for (int i = 0; i < size; i++) variance += pow(x[t * size + i] - mean, 2);
    for (int i = 0; i < size; i++) {
      compare("normalize", y[t * size + i],
              (x[t * size + i] - mean) / sqrt(variance / size + 1e-5) * w[i]);
    }
  }
  free(x), free(w), free(y);
}

static void rotated(void) {
  enum { n = 5, heads = 2, d = 8, stride = 20 };
  float *x = values(n * stride, 1), *y = values(n * stride, 0);
  float *c = values(n * d / 2, 1), *s = values(n * d / 2, 1);
  memcpy(y, x, n * stride * sizeof(float));
  cephal_rotate(y, c, s, n, stride, heads, d);
  for (int i = 0; i < n * stride; i++) {
    const int t = i / stride, at = i % stride, k = at % d;
    double want = x[i];  // Past the heads, nothing changes.
    if (at < heads * d && k < d / 2) {
      want = (double)x[i] * c[t * d / 2 + k] - (double)x[i + d / 2] * s[t * d / 2 + k];
    } else if (at < heads * d) {
      const int j = t * d / 2 + k - d / 2;
      want = (double)x[i] * c[j] + (double)x[i - d / 2] * s[j];
    }
    compare("rotate", y[i], want);
  }
  free(x), free(y), free(c), free(s);
}

static void repelled(void) {
  enum { n = 43 };
  float *x = values(n, 50), *y = values(n, 50);
  float *fx = values(n, 0), *fy = values(n, 0);
  // Three at one place, and two almost.
  x[7] = x[3], y[7] = y[3], x[41] = x[3], y[41] = y[3];
  x[9] = x[8] + 0.05f, y[9] = y[8];
  cephal_repel(x, y, fx, fy, n, 0, 20, 4900);
  cephal_repel(x, y, fx, fy, n, 20, n, 4900);
  for (int i = 0; i < n; i++) {
    double sx = 0, sy = 0;
    for (int j = 0; j < n; j++) {
      if (j == i) continue;
      double ex = (double)x[i] - x[j], ey = (double)y[i] - y[j], side = 1;
      if (ex * ex + ey * ey < 0.01) {
        const int a = i < j ? i : j, b = i < j ? j : i;
        ex = 0.1 * (((a - b) % 7 + 7) % 7 - 3), ey = 0.1 * ((a + b) % 5 - 2) + 0.05;
        side = i < j ? 1 : -1;
      }
      const double f = side * 4900 / (ex * ex + ey * ey);
      sx += ex * f, sy += ey * f;
    }
    compare("repel x", fx[i] / 100, sx / 100);
    compare("repel y", fy[i] / 100, sy / 100);
  }
  free(x), free(y), free(fx), free(fy);
}

int main(void) {
#if X64
  product("sse2", sse2);
  if (use_avx2()) product("avx2", avx2);
#elif ARM64
  product("neon", neon);
#else
  product("plain", plain);
#endif
  attention(1, 64);
  attention(30, 100);
  attention(30, 5);
  gated();
  normalized();
  rotated();
  repelled();
  printf("%d values compared, %d wrong\n", compared, wrong);
  return wrong != 0;
}
