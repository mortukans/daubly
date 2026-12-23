/* Daubly reference engine in C. The Swift package DaublyCore follows this file stage by stage.
 * Flat arrays, no recursion. Build: cc -O2 -shared -fPIC -o libdaubly.so daubly_core.c -lm */
#include <math.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef struct { float sigmaS, sigmaR; int rounds; float blur; } SmoothParams;

#define HUE_WEIGHT 5.0f
/* ---------------------------------------------------------------- colour */
static double lin_table[256]; static int lin_ready = 0;
static void lin_init(void) {
    if (lin_ready) return;
    for (int i = 0; i < 256; i++) { double v = i / 255.0; lin_table[i] = v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4); }
    lin_ready = 1;
}
static void linear_to_oklab(double r, double g, double b, float *out) {
    double l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
    double m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
    double s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    out[0] = (float)(0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s);
    out[1] = (float)(1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s);
    out[2] = (float)(0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s);
}

/* 1a. Area average in linear light. RGBA8 premultiplied over white. lab: 3 floats per pixel. */
void d_resample(const uint8_t *rgba, int sw, int sh, int dw, int dh, float *lab) {
    lin_init();
    double sx = (double)sw / dw, sy = (double)sh / dh;
    double *row = calloc((size_t)dw * 3, sizeof(double));
    for (int y = 0; y < dh; y++) {
        double y0 = y * sy, y1 = (y + 1) * sy; int iy0 = (int)y0, iy1 = (int)ceil(y1); if (iy1 > sh) iy1 = sh;
        memset(row, 0, sizeof(double) * dw * 3); double wsum = 0;
        for (int j = iy0; j < iy1; j++) {
            double wy = fmin(y1, j + 1) - fmax(y0, j); if (wy <= 0) continue; wsum += wy;
            const uint8_t *src = rgba + (size_t)j * sw * 4;
            for (int x = 0; x < dw; x++) {
                double x0 = x * sx, x1 = (x + 1) * sx; int ix0 = (int)x0, ix1 = (int)ceil(x1); if (ix1 > sw) ix1 = sw;
                double r = 0, g = 0, b = 0, w = 0;
                for (int i = ix0; i < ix1; i++) {
                    double wx = fmin(x1, i + 1) - fmax(x0, i); if (wx <= 0) continue;
                    const uint8_t *p = src + i * 4; int white = 255 - p[3];
                    r += wx * lin_table[p[0] + white > 255 ? 255 : p[0] + white]; g += wx * lin_table[p[1] + white > 255 ? 255 : p[1] + white];
                    b += wx * lin_table[p[2] + white > 255 ? 255 : p[2] + white]; w += wx;
                }
                row[x * 3] += wy * r / w; row[x * 3 + 1] += wy * g / w; row[x * 3 + 2] += wy * b / w;
            }
        }
        for (int x = 0; x < dw; x++) linear_to_oklab(row[x * 3] / wsum, row[x * 3 + 1] / wsum, row[x * 3 + 2] / wsum, lab + ((size_t)y * dw + x) * 3);
    }
    free(row);
}

/* 1b. Small separable [1 2 1] blur, `passes` times. */
void d_blur(float *lab, int w, int h, int passes) {
    float *tmp = malloc(sizeof(float) * 3 * (w > h ? w : h));
    for (int p = 0; p < passes; p++) {
        for (int y = 0; y < h; y++) {
            float *r = lab + (size_t)y * w * 3; memcpy(tmp, r, sizeof(float) * 3 * w);
            for (int x = 0; x < w; x++) { int a = x > 0 ? x - 1 : 0, b = x < w - 1 ? x + 1 : x;
                for (int c = 0; c < 3; c++) r[x * 3 + c] = 0.25f * tmp[a * 3 + c] + 0.5f * tmp[x * 3 + c] + 0.25f * tmp[b * 3 + c]; }
        }
        for (int x = 0; x < w; x++) {
            for (int y = 0; y < h; y++) for (int c = 0; c < 3; c++) tmp[y * 3 + c] = lab[((size_t)y * w + x) * 3 + c];
            for (int y = 0; y < h; y++) { int a = y > 0 ? y - 1 : 0, b = y < h - 1 ? y + 1 : y;
                for (int c = 0; c < 3; c++) lab[((size_t)y * w + x) * 3 + c] = 0.25f * tmp[a * 3 + c] + 0.5f * tmp[y * 3 + c] + 0.25f * tmp[b * 3 + c]; }
        }
    }
    free(tmp);
}

/* 1d. Tone: half-strength levels and local contrast on lightness only, so eyes and mouths survive a small palette. */
void d_tone(float *lab, int w, int h, float vivid, float levels, float local, float limit, int radius) {
    size_t n = (size_t)w * h; int hist[1024] = { 0 }; for (size_t i = 0; i < n; i++) { int b = (int)(lab[i * 3] * 1023); hist[b < 0 ? 0 : b > 1023 ? 1023 : b]++; }
    size_t cut = n / 200, sum = 0; int lo = 0, hi = 1023; while (lo < 1023 && (sum += hist[lo]) <= cut) lo++; sum = 0; while (hi > 0 && (sum += hist[hi]) <= cut) hi--;
    float a = lo / 1023.0f, b = hi / 1023.0f; if (b - a < 0.25f) { float m = (a + b) / 2; a = m - 0.125f; b = m + 0.125f; }
    float ta = a + (0.12f - a) * levels, tb = b + (0.97f - b) * levels; if (ta > a) ta = a; if (tb < b) tb = b;
    float k = (tb - ta) / (b - a); for (size_t i = 0; i < n; i++) { float l = lab[i * 3], v = ta + (l - a) * k; v = v < 0 ? 0 : v > 1 ? 1 : v; float ratio = l > 0.02f ? v / l : 1; ratio = ratio < 1 ? 1 : ratio > 1.8f ? 1.8f : ratio; float x = lab[i * 3 + 1], y = lab[i * 3 + 2], strong = (sqrtf(x * x + y * y) - 0.14f) / 0.12f; strong = strong < 0 ? 0 : strong > 1 ? 1 : strong; float gain = 1 + (vivid * (1 + 0.7f * (ratio - 1)) - 1) * (1 - strong); /* lifted shadows keep their colour */ lab[i * 3] = v; lab[i * 3 + 1] *= gain; lab[i * 3 + 2] *= gain; }
    /* three box blurs of the lightness */
    float *l = malloc(sizeof(float) * n), *t = malloc(sizeof(float) * n); for (size_t i = 0; i < n; i++) l[i] = lab[i * 3];
    for (int r = 0; r < 3; r++) {
        for (int y = 0; y < h; y++) { double acc = 0; int c = 0; for (int x = -radius; x < w; x++) { int in = x + radius, out = x - radius - 1; if (in < w) { acc += l[(size_t)y * w + in]; c++; } if (out >= 0) { acc -= l[(size_t)y * w + out]; c--; } if (x >= 0) t[(size_t)y * w + x] = (float)(acc / c); } }
        for (int x = 0; x < w; x++) { double acc = 0; int c = 0; for (int y = -radius; y < h; y++) { int in = y + radius, out = y - radius - 1; if (in < h) { acc += t[(size_t)in * w + x]; c++; } if (out >= 0) { acc -= t[(size_t)out * w + x]; c--; } if (y >= 0) l[(size_t)y * w + x] = (float)(acc / c); } }
    }
    for (size_t i = 0; i < n; i++) { float d = (lab[i * 3] - l[i]) * local; d = d > limit ? limit : d < -limit ? -limit : d; float v = lab[i * 3] + d; lab[i * 3] = v < 0 ? 0 : v > 1 ? 1 : v; }
    free(l); free(t);
}

/* The subject mask: 0 background, 128 ordinary, 255 face. Piecewise linear between the three values. */
static float weight_of(int m, float low, float high) { return m < 128 ? low + (1 - low) * (m / 128.0f) : 1 + (high - 1) * ((m - 128) / 127.0f); }

/* 1c. Edge-preserving smoothing: domain transform, recursive form. `mask` 0..255 (NULL = all subject):
 * outside the subject the same edge counts less, so the background becomes calmer. */
void d_smooth(float *lab, int w, int h, float sigmaS, float sigmaR, int rounds, const uint8_t *mask, float calm) {
    size_t n = (size_t)w * h;
    float *dx = malloc(sizeof(float) * n), *dy = malloc(sizeof(float) * n);
    float k = sigmaS / sigmaR;
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
        size_t i = (size_t)y * w + x; const float *p = lab + i * 3; float gx = 0, gy = 0;
        if (x > 0) { const float *q = p - 3; gx = fabsf(p[0] - q[0]) + 1.6f * (fabsf(p[1] - q[1]) + fabsf(p[2] - q[2])); }
        if (y > 0) { const float *q = p - (size_t)w * 3; gy = fabsf(p[0] - q[0]) + 1.6f * (fabsf(p[1] - q[1]) + fabsf(p[2] - q[2])); }
        float e = mask ? weight_of(mask[i], calm, 1.5f) : 1.0f;
        dx[i] = 1 + k * gx * e; dy[i] = 1 + k * gy * e;
    }
    for (int r = 1; r <= rounds; r++) {
        double s = sigmaS * sqrt(3.0) * pow(2.0, rounds - r) / sqrt(pow(4.0, rounds) - 1);
        float la = (float)(-sqrt(2.0) / s);
        for (int y = 0; y < h; y++) {
            float *q = lab + (size_t)y * w * 3; const float *d = dx + (size_t)y * w;
            for (int x = 1; x < w; x++) { float v = expf(la * d[x]); for (int c = 0; c < 3; c++) q[x * 3 + c] += v * (q[(x - 1) * 3 + c] - q[x * 3 + c]); }
            for (int x = w - 2; x >= 0; x--) { float v = expf(la * d[x + 1]); for (int c = 0; c < 3; c++) q[x * 3 + c] += v * (q[(x + 1) * 3 + c] - q[x * 3 + c]); }
        }
        for (int y = 1; y < h; y++) { float *q = lab + (size_t)y * w * 3, *u = q - (size_t)w * 3; const float *d = dy + (size_t)y * w;
            for (int x = 0; x < w; x++) { float v = expf(la * d[x]); for (int c = 0; c < 3; c++) q[x * 3 + c] += v * (u[x * 3 + c] - q[x * 3 + c]); } }
        for (int y = h - 2; y >= 0; y--) { float *q = lab + (size_t)y * w * 3, *u = q + (size_t)w * 3; const float *d = dy + (size_t)(y + 1) * w;
            for (int x = 0; x < w; x++) { float v = expf(la * d[x]); for (int c = 0; c < 3; c++) q[x * 3 + c] += v * (u[x * 3 + c] - q[x * 3 + c]); } }
    }
    free(dx); free(dy);
}

/* 1e. Kuwahara with four quadrants on summed tables: soft edges snap to one side, so no thin in-between rings appear. */
void d_crisp(float *lab, int w, int h, int radius) {
    int W = w + 1; size_t n = (size_t)W * (h + 1); double *t = calloc(n * 4, sizeof(double)); /* L, a, b, squares */
    for (int y = 0; y < h; y++) { double r[4] = { 0, 0, 0, 0 }; for (int x = 0; x < w; x++) { const float *p = lab + ((size_t)y * w + x) * 3; r[0] += p[0]; r[1] += p[1]; r[2] += p[2]; r[3] += (double)p[0] * p[0] + HUE_WEIGHT * ((double)p[1] * p[1] + (double)p[2] * p[2]);
        double *q = t + ((size_t)(y + 1) * W + x + 1) * 4, *u = t + ((size_t)y * W + x + 1) * 4; for (int c = 0; c < 4; c++) q[c] = u[c] + r[c]; } }
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { double best = 1e300, m[3] = { 0, 0, 0 };
        for (int q = 0; q < 4; q++) { int x0 = q & 1 ? x : x - radius, x1 = q & 1 ? x + radius : x, y0 = q & 2 ? y : y - radius, y1 = q & 2 ? y + radius : y; if (x0 < 0) x0 = 0; if (y0 < 0) y0 = 0; if (x1 > w - 1) x1 = w - 1; if (y1 > h - 1) y1 = h - 1;
            const double *a = t + ((size_t)y0 * W + x0) * 4, *b = t + ((size_t)y0 * W + x1 + 1) * 4, *c = t + ((size_t)(y1 + 1) * W + x0) * 4, *d = t + ((size_t)(y1 + 1) * W + x1 + 1) * 4; double k = 1.0 / ((x1 - x0 + 1) * (y1 - y0 + 1)), v[4];
            for (int z = 0; z < 4; z++) v[z] = (d[z] - b[z] - c[z] + a[z]) * k; double var = v[3] - v[0] * v[0] - HUE_WEIGHT * (v[1] * v[1] + v[2] * v[2]); if (var < best - 1e-9) { best = var; m[0] = v[0]; m[1] = v[1]; m[2] = v[2]; } }
        float *p = lab + ((size_t)y * w + x) * 3; p[0] = (float)m[0]; p[1] = (float)m[1]; p[2] = (float)m[2]; }
    free(t);
}

/* ---------------------------------------------------------------- 2 palette */
static uint64_t sm_next(uint64_t *s) {
    *s += 0x9E3779B97F4A7C15ULL; uint64_t z = *s;
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL; z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL; return z ^ (z >> 31);
}
static double sm_unit(uint64_t *s) { return (sm_next(s) >> 11) * (1.0 / 9007199254740992.0); }
static inline float dist2(const float *a, const float *b) {
    float l = a[0] - b[0], x = a[1] - b[1], y = a[2] - b[2]; return l * l + HUE_WEIGHT * (x * x + y * y);
}
#define BL 40
#define BA 40
#define BB 40
/* Weighted k-means++ on a histogram. Returns the number of colours, sorted light to dark. */
int d_palette(const float *lab, int n, const uint8_t *mask, int want, float minDist, uint64_t seed, int restarts, float *out) {
    int bins = BL * BA * BB; double *acc = calloc((size_t)bins * 4, sizeof(double)); /* w, L, a, b */
    for (int i = 0; i < n; i++) {
        const float *p = lab + (size_t)i * 3;
        int l = (int)(p[0] * BL), a = (int)((p[1] + 0.3f) / 0.6f * BA), b = (int)((p[2] + 0.35f) / 0.6f * BB);
        l = l < 0 ? 0 : l >= BL ? BL - 1 : l; a = a < 0 ? 0 : a >= BA ? BA - 1 : a; b = b < 0 ? 0 : b >= BB ? BB - 1 : b;
        double w = mask ? weight_of(mask[i], 0.4f, 8.0f) : 1.0; double *q = acc + (size_t)((l * BA + a) * BB + b) * 4;
        q[0] += w; q[1] += w * p[0]; q[2] += w * p[1]; q[3] += w * p[2];
    }
    int m = 0; float *pt = malloc(sizeof(float) * 3 * bins); double *wt = malloc(sizeof(double) * bins);
    for (int i = 0; i < bins; i++) { double *q = acc + (size_t)i * 4; if (q[0] < 1.0) continue;
        pt[m * 3] = (float)(q[1] / q[0]); pt[m * 3 + 1] = (float)(q[2] / q[0]); pt[m * 3 + 2] = (float)(q[3] / q[0]);
        double chroma = sqrt((double)pt[m * 3 + 1] * pt[m * 3 + 1] + (double)pt[m * 3 + 2] * pt[m * 3 + 2]);
        wt[m] = pow(q[0], 0.62) * (1.0 + 3.0 * chroma + 0.8 * fmax(0.0, 0.35 - pt[m * 3])); m++; }
    free(acc);
    int start = want + (want + 2) / 3; int k = start < m ? start : m; double best = 1e300; int *own = malloc(sizeof(int) * (m > 0 ? m : 1)); double *near2 = malloc(sizeof(double) * (m > 0 ? m : 1));
    float *c = malloc(sizeof(float) * 3 * (k > 0 ? k : 1)); double *sum = malloc(sizeof(double) * 4 * (k > 0 ? k : 1)); uint64_t rng = seed;
    for (int t = 0; t < restarts; t++) {
        double total = 0; for (int i = 0; i < m; i++) total += wt[i];
        double pick = sm_unit(&rng) * total; int j = 0; while (j < m - 1 && pick >= wt[j]) { pick -= wt[j]; j++; }
        memcpy(c, pt + j * 3, 12); for (int i = 0; i < m; i++) near2[i] = dist2(pt + i * 3, c);
        for (int f = 1; f < k; f++) {
            total = 0; for (int i = 0; i < m; i++) total += wt[i] * near2[i];
            pick = sm_unit(&rng) * total; j = 0; while (j < m - 1 && pick >= wt[j] * near2[j]) { pick -= wt[j] * near2[j]; j++; }
            memcpy(c + f * 3, pt + j * 3, 12);
            for (int i = 0; i < m; i++) { double d = dist2(pt + i * 3, c + f * 3); if (d < near2[i]) near2[i] = d; }
        }
        double err = 0;
        for (int it = 0; it < 24; it++) {
            memset(sum, 0, sizeof(double) * 4 * k); err = 0;
            for (int i = 0; i < m; i++) { float bd = 1e30f; int bi = 0; for (int f = 0; f < k; f++) { float d = dist2(pt + i * 3, c + f * 3); if (d < bd) { bd = d; bi = f; } }
                own[i] = bi; err += wt[i] * bd; double *q = sum + bi * 4; q[0] += wt[i]; for (int z = 0; z < 3; z++) q[z + 1] += wt[i] * pt[i * 3 + z]; }
            double moved = 0;
            for (int f = 0; f < k; f++) if (sum[f * 4] > 0) for (int z = 0; z < 3; z++) { float v = (float)(sum[f * 4 + z + 1] / sum[f * 4]); moved += fabs(v - c[f * 3 + z]); c[f * 3 + z] = v; }
            if (moved < 1e-5) break;
        }
        if (err < best) { best = err; memcpy(out, c, sizeof(float) * 3 * k); }
    }
    /* merge colours that nobody could tell apart */
    int count = k; double *mass = calloc(k > 0 ? k : 1, sizeof(double));
    for (int i = 0; i < m; i++) { float bd = 1e30f; int bi = 0; for (int f = 0; f < k; f++) { float d = dist2(pt + i * 3, out + f * 3); if (d < bd) { bd = d; bi = f; } } mass[bi] += wt[i]; }
    while (count > 2) {
        float bd = 1e30f; int x = 0, y = 1;
        for (int i = 0; i < count; i++) for (int j = i + 1; j < count; j++) { float d = dist2(out + i * 3, out + j * 3); if (count > want) d *= (float)(mass[i] * mass[j] / fmax(mass[i] + mass[j], 1e-9)); if (d < bd) { bd = d; x = i; y = j; } }
        if (count <= want && bd >= minDist * minDist) break;
        double s = mass[x] + mass[y]; if (s <= 0) s = 1;
        for (int z = 0; z < 3; z++) out[x * 3 + z] = (float)((out[x * 3 + z] * mass[x] + out[y * 3 + z] * mass[y]) / s);
        mass[x] += mass[y]; count--; memmove(out + y * 3, out + (y + 1) * 3, sizeof(float) * 3 * (count - y)); memmove(mass + y, mass + y + 1, sizeof(double) * (count - y));
    }
    for (int i = 1; i < count; i++) { float v[3]; memcpy(v, out + i * 3, 12); int j = i - 1; while (j >= 0 && out[j * 3] < v[0]) { memcpy(out + (j + 1) * 3, out + j * 3, 12); j--; } memcpy(out + (j + 1) * 3, v, 12); }
    free(pt); free(wt); free(own); free(near2); free(c); free(sum); free(mass);
    return count;
}

/* ---------------------------------------------------------------- 3 regions */
/* 3a. Nearest colour, then ICM with a Potts term over the 8 neighbours: calm, rounded borders. */
void d_assign(const float *lab, int w, int h, const float *pal, int k, float beta, int rounds, uint8_t *label) {
    size_t n = (size_t)w * h; for (size_t i = 0; i < n; i++) { float bd = 1e30f; int bi = 0; for (int f = 0; f < k; f++) { float d = dist2(lab + i * 3, pal + f * 3); if (d < bd) { bd = d; bi = f; } } label[i] = (uint8_t)bi; }
    for (int r = 0; r < rounds; r++) {
        int changed = 0;
        for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
            size_t i = (size_t)y * w + x; uint8_t near[8]; float wgt[8]; int m = 0; uint8_t own = label[i]; int same = 1;
            for (int dy = -1; dy <= 1; dy++) for (int dx = -1; dx <= 1; dx++) { if (!dx && !dy) continue; int xx = x + dx, yy = y + dy; if (xx < 0 || yy < 0 || xx >= w || yy >= h) continue;
                near[m] = label[(size_t)yy * w + xx]; wgt[m] = dx && dy ? 0.7f : 1.0f; if (near[m] != own) same = 0; m++; }
            if (same) continue;
            float bc = 1e30f; uint8_t bl = own;
            for (int t = -1; t < m; t++) { uint8_t cand = t < 0 ? own : near[t]; float cost = dist2(lab + i * 3, pal + cand * 3); for (int q = 0; q < m; q++) if (near[q] != cand) cost += beta * wgt[q]; if (cost < bc - 1e-9f) { bc = cost; bl = cand; } }
            if (bl != own) { label[i] = bl; changed++; }
        }
        if (!changed) break;
    }
}

/* 3b. Connected components (4 neighbours), explicit stack. */
int d_components(const uint8_t *label, int w, int h, int32_t *region) {
    size_t n = (size_t)w * h; for (size_t i = 0; i < n; i++) region[i] = -1;
    int32_t *stack = malloc(sizeof(int32_t) * n); int count = 0;
    for (size_t s = 0; s < n; s++) { if (region[s] >= 0) continue; int top = 0; stack[top++] = (int32_t)s; region[s] = count; uint8_t c = label[s];
        while (top) { int32_t i = stack[--top]; int x = i % w;
            if (x > 0 && region[i - 1] < 0 && label[i - 1] == c) { region[i - 1] = count; stack[top++] = i - 1; }
            if (x < w - 1 && region[i + 1] < 0 && label[i + 1] == c) { region[i + 1] = count; stack[top++] = i + 1; }
            if (i >= w && region[i - w] < 0 && label[i - w] == c) { region[i - w] = count; stack[top++] = i - w; }
            if ((size_t)i + w < n && region[i + w] < 0 && label[i + w] == c) { region[i + w] = count; stack[top++] = i + w; } }
        count++; }
    free(stack); return count;
}

/* 3c. Squared distance from each pixel centre to the nearest centre of a pixel with another label (or outside the picture). */
void d_edt(const int32_t *region, int w, int h, float *out) {
    float *col = malloc(sizeof(float) * (size_t)w * h);
    for (int x = 0; x < w; x++) {
        int run = 0; for (int y = 0; y < h; y++) { size_t i = (size_t)y * w + x; run = (y > 0 && region[i - w] == region[i]) ? run + 1 : 1; col[i] = (float)run; }
        run = 0; for (int y = h - 1; y >= 0; y--) { size_t i = (size_t)y * w + x; run = (y < h - 1 && region[i + w] == region[i]) ? run + 1 : 1; if (run < col[i]) col[i] = (float)run; }
    }
    int *v = malloc(sizeof(int) * (w + 2)); double *z = malloc(sizeof(double) * (w + 3)), *f = malloc(sizeof(double) * (w + 2));
    for (int y = 0; y < h; y++) {
        size_t base = (size_t)y * w; int a = 0;
        while (a < w) { int b = a; while (b < w && region[base + b] == region[base + a]) b++;
            int m = b - a + 2; f[0] = 0; f[m - 1] = 0; for (int i = 1; i < m - 1; i++) { double d = col[base + a + i - 1]; f[i] = d * d; }
            int k = 0; v[0] = 0; z[0] = -1e20f; z[1] = 1e20f;
            for (int q = 1; q < m; q++) { double s; for (;;) { int p = v[k]; s = ((f[q] + (double)q * q) - (f[p] + (double)p * p)) / (2.0 * (q - p)); if (s > z[k] || k == 0) break; k--; }
                if (s <= z[k]) { v[k] = q; z[k + 1] = 1e20f; } else { k++; v[k] = q; z[k] = s; z[k + 1] = 1e20f; } }
            k = 0; for (int q = 1; q < m - 1; q++) { while (z[k + 1] < q) k++; double d = q - v[k]; out[base + a + q - 1] = (float)(d * d + f[v[k]]); }
            a = b; }
    }
    free(col); free(v); free(z); free(f);
}
/* Squared distance to the nearest set pixel. */
static void edt_to(const uint8_t *set, int w, int h, float *out) {
    float *col = malloc(sizeof(float) * (size_t)w * h); const float far = 1e5f;
    for (int x = 0; x < w; x++) { float run = far; for (int y = 0; y < h; y++) { size_t i = (size_t)y * w + x; run = set[i] ? 0 : run + 1; col[i] = run; }
        run = far; for (int y = h - 1; y >= 0; y--) { size_t i = (size_t)y * w + x; run = set[i] ? 0 : run + 1; if (run < col[i]) col[i] = run; } }
    int *v = malloc(sizeof(int) * (w + 1)); double *z = malloc(sizeof(double) * (w + 2)), *f = malloc(sizeof(double) * (w + 1));
    for (int y = 0; y < h; y++) { size_t base = (size_t)y * w; for (int x = 0; x < w; x++) f[x] = (double)col[base + x] * col[base + x];
        int k = 0; v[0] = 0; z[0] = -1e20; z[1] = 1e20;
        for (int q = 1; q < w; q++) { double s; for (;;) { int p = v[k]; s = ((f[q] + (double)q * q) - (f[p] + (double)p * p)) / (2.0 * (q - p)); if (s > z[k] || k == 0) break; k--; }
            if (s <= z[k]) { v[k] = q; z[k + 1] = 1e20; } else { k++; v[k] = q; z[k] = s; z[k + 1] = 1e20; } }
        k = 0; for (int q = 0; q < w; q++) { while (z[k + 1] < q) k++; double d = q - v[k]; out[base + q] = (float)(d * d + f[v[k]]); } }
    free(col); free(v); free(z); free(f);
}

typedef struct { int count; int *area; float *mean; float *subject; uint8_t *color; float *radius; } Stats;
static void stats_free(Stats *s) { free(s->area); free(s->mean); free(s->subject); free(s->color); free(s->radius); }
static Stats stats_make(const float *lab, const uint8_t *label, const int32_t *region, const uint8_t *mask, const float *edt, int n, int count) {
    Stats s = { count, calloc(count, sizeof(int)), calloc((size_t)count * 3, sizeof(float)), calloc(count, sizeof(float)), calloc(count, 1), calloc(count, sizeof(float)) };
    double *acc = calloc((size_t)count * 4, sizeof(double));
    for (int i = 0; i < n; i++) { int r = region[i]; s.area[r]++; s.color[r] = label[i]; double *q = acc + (size_t)r * 4; q[0] += lab[(size_t)i * 3]; q[1] += lab[(size_t)i * 3 + 1]; q[2] += lab[(size_t)i * 3 + 2]; q[3] += mask ? mask[i] : 128;
        if (edt && edt[i] > s.radius[r]) s.radius[r] = edt[i]; }
    for (int r = 0; r < count; r++) { for (int c = 0; c < 3; c++) s.mean[r * 3 + c] = (float)(acc[r * 4 + c] / s.area[r]); s.subject[r] = (float)(acc[r * 4 + 3] / s.area[r]); s.radius[r] = sqrtf(s.radius[r]) - 0.5f; }
    free(acc); return s;
}
static int cmp_u64(const void *a, const void *b) { uint64_t x = *(const uint64_t *)a, y = *(const uint64_t *)b; return x < y ? -1 : x > y; }
/* Adjacency in compressed rows: neighbours and shared border lengths of each region. */
typedef struct { int *start, *to, *len; } Graph;
static Graph graph_make(const int32_t *region, int w, int h, int count) {
    size_t cap = 0; for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { size_t i = (size_t)y * w + x; if (x < w - 1 && region[i] != region[i + 1]) cap += 2; if (y < h - 1 && region[i] != region[i + w]) cap += 2; }
    uint64_t *key = malloc(sizeof(uint64_t) * (cap + 1)); size_t m = 0;
    for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { size_t i = (size_t)y * w + x; uint64_t a = region[i];
        if (x < w - 1 && region[i] != region[i + 1]) { uint64_t b = region[i + 1]; key[m++] = a << 32 | b; key[m++] = b << 32 | a; }
        if (y < h - 1 && region[i] != region[i + w]) { uint64_t b = region[i + w]; key[m++] = a << 32 | b; key[m++] = b << 32 | a; } }
    qsort(key, m, sizeof(uint64_t), cmp_u64);
    Graph g = { calloc(count + 1, sizeof(int)), malloc(sizeof(int) * (m + 1)), malloc(sizeof(int) * (m + 1)) }; int e = 0;
    for (size_t i = 0; i < m;) { size_t j = i; while (j < m && key[j] == key[i]) j++; g.to[e] = (int)(key[i] & 0xffffffffu); g.len[e] = (int)(j - i); g.start[(key[i] >> 32) + 1]++; e++; i = j; }
    for (int r = 0; r < count; r++) g.start[r + 1] += g.start[r];
    free(key); return g;
}
static void graph_free(Graph *g) { free(g->start); free(g->to); free(g->len); }
static int find(int *p, int i) { while (p[i] != i) { p[i] = p[p[i]]; i = p[i]; } return i; }

typedef struct { float minArea, minRadius, background, face; float rescue; float corner; } RegionParams;
static float need(const RegionParams *p, float subject) { return subject < 128 ? p->background + (1 - p->background) * (subject / 128) : 1 + (p->face - 1) * ((subject - 128) / 127); }

/* 3d. One round: every region below the limits joins its best neighbour. Returns the number of merges. */
static int merge_round(const float *lab, const float *pal, uint8_t *label, int32_t *region, const uint8_t *mask, int w, int h, float areaLimit, float radiusLimit, const RegionParams *p) {
    int n = w * h, count = d_components(label, w, h, region); if (count < 2) return 0;
    float *edt = NULL; if (radiusLimit > 0) { edt = malloc(sizeof(float) * n); d_edt(region, w, h, edt); }
    Stats s = stats_make(lab, label, region, mask, edt, n, count); Graph g = graph_make(region, w, h, count);
    uint64_t *order = malloc(sizeof(uint64_t) * count); int m = 0;
    for (int r = 0; r < count; r++) { float f = need(p, s.subject[r]); if (s.area[r] < areaLimit * f * f || (radiusLimit > 0 && s.radius[r] < radiusLimit * f)) order[m++] = (uint64_t)s.area[r] << 32 | (uint32_t)r; }
    qsort(order, m, sizeof(uint64_t), cmp_u64);
    int *parent = malloc(sizeof(int) * count); for (int r = 0; r < count; r++) parent[r] = r;
    int merges = 0;
    for (int t = 0; t < m; t++) {
        int r = (int)(order[t] & 0xffffffffu); if (find(parent, r) != r) continue;
        int border = 0; for (int e = g.start[r]; e < g.start[r + 1]; e++) border += g.len[e];
        float best = 1e30f; int to = -1;
        for (int e = g.start[r]; e < g.start[r + 1]; e++) { int q = find(parent, g.to[e]); if (q == r) continue;
            int shared = 0; for (int u = g.start[r]; u < g.start[r + 1]; u++) if (find(parent, g.to[u]) == q) shared += g.len[u];
            float d = sqrtf(dist2(s.mean + r * 3, pal + s.color[q] * 3)); float cost = d + 0.09f * (1.0f - (float)shared / border) + (s.area[q] < s.area[r] ? 0.05f : 0);
            if (cost < best) { best = cost; to = q; } }
        if (to < 0) continue;
        parent[r] = to; s.area[to] += s.area[r]; merges++;
    }
    if (merges) for (int i = 0; i < n; i++) label[i] = s.color[find(parent, region[i])];
    free(order); free(parent); free(edt); graph_free(&g); stats_free(&s); return merges;
}

/* 3e. Small but striking shapes (pupils, nostrils, a mouth) grow to a paintable size instead of vanishing. */
static void rescue(const float *lab, const float *pal, uint8_t *label, int32_t *region, const uint8_t *mask, int w, int h, const RegionParams *p) {
    int n = w * h, count = d_components(label, w, h, region); float *edt = malloc(sizeof(float) * n); d_edt(region, w, h, edt);
    Stats s = stats_make(lab, label, region, mask, edt, n, count); Graph g = graph_make(region, w, h, count); uint8_t *grow = calloc(count, 1); int maxGrow = 0;
    for (int r = 0; r < count; r++) {
        float f = need(p, s.subject[r]), wantR = p->minRadius * f, wantA = p->minArea * f * f; if (s.radius[r] >= wantR && s.area[r] >= wantA) continue;
        if (s.radius[r] < wantR * 0.4f || s.subject[r] < 50) continue;
        double sum = 0, len = 0; for (int e = g.start[r]; e < g.start[r + 1]; e++) { sum += g.len[e] * sqrt(dist2(s.mean + r * 3, pal + s.color[g.to[e]] * 3)); len += g.len[e]; }
        if (len == 0 || sum / len < p->rescue) continue;
        float byRadius = wantR - s.radius[r], byArea = sqrtf(fmaxf(0, wantA - s.area[r]) / 3.14159f) * 0.5f; int k = (int)ceilf(fmaxf(byRadius, byArea) + 0.3f); if (k > 6) k = 6;
        grow[r] = (uint8_t)k; if (k > maxGrow) maxGrow = k;
    }
    uint8_t *next = malloc(n);
    int32_t *now = malloc(sizeof(int32_t) * n); memcpy(now, region, sizeof(int32_t) * n);
    for (int step = 1; step <= maxGrow; step++) { /* octagon-like growth: 4 and 8 neighbours in turn */
        int32_t *src = malloc(sizeof(int32_t) * n); memcpy(src, now, sizeof(int32_t) * n); int diag = step % 2 == 0;
        for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { size_t i = (size_t)y * w + x; if (grow[src[i]]) continue; int hit = -1;
            for (int dy = -1; dy <= 1 && hit < 0; dy++) for (int dx = -1; dx <= 1; dx++) { if ((!dx && !dy) || (dx && dy && !diag)) continue; int xx = x + dx, yy = y + dy; if (xx < 0 || yy < 0 || xx >= w || yy >= h) continue;
                int q = src[(size_t)yy * w + xx]; if (grow[q] >= step) { hit = q; break; } }
            if (hit >= 0) now[i] = hit; }
        free(src); }
    for (int i = 0; i < n; i++) next[i] = s.color[now[i]];
    memcpy(label, next, n); free(next); free(now); free(grow); free(edt); graph_free(&g); stats_free(&s);
}

/* 3f. Cut off tails and necks thinner than the brush: morphological opening, freed pixels go to the best neighbour. */
static int trim(const float *lab, const float *pal, uint8_t *label, int32_t *region, const uint8_t *mask, int w, int h, float radius, const RegionParams *p) {
    int n = w * h; d_components(label, w, h, region); float *edt = malloc(sizeof(float) * n), *dist = malloc(sizeof(float) * n); uint8_t *core = malloc(n); d_edt(region, w, h, edt);
    float lim = (radius + 0.5f) * (radius + 0.5f); for (int i = 0; i < n; i++) core[i] = edt[i] >= lim;
    edt_to(core, w, h, dist); float reach = (radius + p->corner) * (radius + p->corner);
    int32_t *queue = malloc(sizeof(int32_t) * n), *later = malloc(sizeof(int32_t) * n); uint8_t *open = malloc(n); int left = 0, m = 0;
    for (int i = 0; i < n; i++) { open[i] = dist[i] > reach; if (open[i]) queue[m++] = i; } left = m;
    /* layers: a freed pixel takes the closest colour among its settled neighbours */
    uint8_t *pick = malloc(n);
    while (m) { int k = 0, done = 0;
        for (int t = 0; t < m; t++) { int i = queue[t], x = i % w; float bc = 1e30f; int bl = -1;
            const int nb[4] = { x > 0 ? i - 1 : -1, x < w - 1 ? i + 1 : -1, i >= w ? i - w : -1, i + w < n ? i + w : -1 };
            for (int q = 0; q < 4; q++) { int j = nb[q]; if (j < 0 || open[j]) continue; float d = dist2(lab + (size_t)i * 3, pal + label[j] * 3); if (d < bc) { bc = d; bl = label[j]; } }
            if (bl >= 0) { pick[i] = (uint8_t)bl; open[i] = 2; done++; } else later[k++] = i; }
        /* `open == 2` still counts as open within this layer */
        for (int t = 0; t < m; t++) { int i = queue[t]; if (open[i] == 2) { open[i] = 0; label[i] = pick[i]; } }
        if (!done) break; int32_t *swap = queue; queue = later; later = swap; m = k; }
    free(edt); free(dist); free(core); free(queue); free(later); free(open); free(pick); return left;
}

/* 3g. Majority vote in a disc: ragged borders become calm ones. */
void d_majority(uint8_t *label, int w, int h, int radius, int rounds) {
    int n = w * h, ox[121], oy[121], m = 0; uint8_t *src = malloc(n); for (int y = -radius; y <= radius; y++) for (int x = -radius; x <= radius; x++) if (x * x + y * y <= radius * radius + 1) { ox[m] = x; oy[m] = y; m++; }
    for (int r = 0; r < rounds; r++) { memcpy(src, label, n);
        for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { size_t i = (size_t)y * w + x; uint8_t own = src[i];
            int same = 1; for (int q = 0; q < m && same; q++) { int xx = x + ox[q], yy = y + oy[q]; if (xx >= 0 && yy >= 0 && xx < w && yy < h && src[(size_t)yy * w + xx] != own) same = 0; } if (same) continue;
            int count[256]; uint8_t list[121]; int k = 0; for (int q = 0; q < m; q++) { int xx = x + ox[q], yy = y + oy[q]; if (xx < 0 || yy < 0 || xx >= w || yy >= h) continue; uint8_t c = src[(size_t)yy * w + xx]; int seen = 0; for (int z = 0; z < k; z++) if (list[z] == c) { seen = 1; break; } if (!seen) { list[k++] = c; count[c] = 0; } count[c]++; }
            int best = count[own]; uint8_t to = own; for (int z = 0; z < k; z++) if (count[list[z]] > best) { best = count[list[z]]; to = list[z]; } label[i] = to; } }
    free(src);
}

/* 3. The whole clean-up. After it every region has at least minArea and minRadius. Returns the region count. */
int d_regions(const float *lab, int w, int h, const float *pal, int k, const uint8_t *mask, const RegionParams *p, uint8_t *label, int32_t *region) {
    (void)k; float steps[4] = { 5, 0.08f * p->minArea, 0.2f * p->minArea, 0.4f * p->minArea };
    for (int i = 0; i < 4; i++) for (int r = 0; r < 3; r++) if (!merge_round(lab, pal, label, region, mask, w, h, steps[i], i == 3 ? 0.35f * p->minRadius : 0, p)) break;
    rescue(lab, pal, label, region, mask, w, h, p);
    for (int r = 0; r < 3; r++) { trim(lab, pal, label, region, mask, w, h, p->minRadius * (0.55f + 0.1f * r), p); merge_round(lab, pal, label, region, mask, w, h, p->minArea * 0.6f, p->minRadius * 0.7f, p); d_majority(label, w, h, r == 0 ? 3 : 2, 2); }
    for (int r = 0; r < 40; r++) if (!merge_round(lab, pal, label, region, mask, w, h, p->minArea, p->minRadius, p)) break;
    return d_components(label, w, h, region);
}

/* ---------------------------------------------------------------- 4 contours */
typedef struct { float *data; int count, cap; } FBuf; typedef struct { int32_t *data; int count, cap; } IBuf;
static void fpush(FBuf *b, float v) { if (b->count == b->cap) { b->cap = b->cap ? b->cap * 2 : 1024; b->data = realloc(b->data, sizeof(float) * b->cap); } b->data[b->count++] = v; }
static void ipush(IBuf *b, int32_t v) { if (b->count == b->cap) { b->cap = b->cap ? b->cap * 2 : 1024; b->data = realloc(b->data, sizeof(int32_t) * b->cap); } b->data[b->count++] = v; }
typedef struct {
    IBuf latticeStart, lattice;         /* arc -> lattice points (x, y pairs) */
    IBuf arcLeft, arcClosed, arcBorder; /* flags per arc */
    IBuf ringRegion, ringStart, ringArcs; /* ring -> arcs, value = arc * 2 + reversed */
    IBuf curveStart; FBuf curve;        /* arc -> x0 y0, then 6 floats per cubic */
    FBuf labels; IBuf labelStart;       /* region -> x, y, radius triples */
} Contours;

static inline int at(const int32_t *region, int w, int h, int x, int y) { return x < 0 || y < 0 || x >= w || y >= h ? -1 : region[(size_t)y * w + x]; }
static const int DX[4] = { 1, 0, -1, 0 }, DY[4] = { 0, 1, 0, -1 };
/* region lies on the right hand (y down): E above, S right, W below, N left */
static inline int side(const int32_t *g, int w, int h, int x, int y, int d, int own) {
    switch (d) { case 0: return own ? at(g, w, h, x, y) : at(g, w, h, x, y - 1); case 1: return own ? at(g, w, h, x - 1, y) : at(g, w, h, x, y);
        case 2: return own ? at(g, w, h, x - 1, y - 1) : at(g, w, h, x - 1, y); default: return own ? at(g, w, h, x, y - 1) : at(g, w, h, x - 1, y - 1); } }
static int degree(const int32_t *g, int w, int h, int x, int y) {
    int a = at(g, w, h, x - 1, y - 1), b = at(g, w, h, x, y - 1), c = at(g, w, h, x, y), d = at(g, w, h, x - 1, y); return (a != b) + (b != c) + (c != d) + (d != a); }
/* undirected edge id: horizontal 2v, vertical 2v + 1, v = upper or left end */
static inline int edge_id(int w, int x, int y, int d) { int vx = d == 2 ? x - 1 : x, vy = d == 3 ? y - 1 : y; return 2 * (vy * (w + 1) + vx) + (d & 1); }

Contours *d_trace(const int32_t *region, int w, int h, int count) {
    Contours *c = calloc(1, sizeof(Contours)); int V = (w + 1) * (h + 1);
    uint8_t *seen = calloc(V, 1); int32_t *arcOf = calloc((size_t)V * 2, sizeof(int32_t)); (void)count;
    int32_t *px = malloc(sizeof(int32_t) * (size_t)V * 4); uint8_t *pd = malloc((size_t)V * 4);
    /* start edges in scan order: every ring has at least one east-going edge */
    for (int sy = 0; sy <= h; sy++) for (int sx = 0; sx < w; sx++) {
        int r = side(region, w, h, sx, sy, 0, 1); if (r < 0 || side(region, w, h, sx, sy, 0, 0) == r || (seen[sy * (w + 1) + sx] & 1)) continue;
        int x = sx, y = sy, d = 0, len = 0;
        do { int v = y * (w + 1) + x; seen[v] |= (uint8_t)(1 << d); px[len] = v; pd[len++] = (uint8_t)d; x += DX[d]; y += DY[d];
            static const int turn[3] = { 1, 0, 3 }; for (int t = 0; t < 3; t++) { int nd = (d + turn[t]) & 3; if (side(region, w, h, x, y, nd, 1) == r && side(region, w, h, x, y, nd, 0) != r) { d = nd; break; } }
        } while (!(x == sx && y == sy && d == 0));
        ipush(&c->ringRegion, r); ipush(&c->ringStart, c->ringArcs.count);
        int first = -1; for (int i = 0; i < len; i++) if (degree(region, w, h, px[i] % (w + 1), px[i] / (w + 1)) > 2) { first = i; break; }
        int closed = first < 0, i0 = closed ? 0 : first, i = 0;
        while (i < len) {
            int a = (i0 + i) % len, m = 1; if (closed) m = len; else while (degree(region, w, h, px[(a + m) % len] % (w + 1), px[(a + m) % len] / (w + 1)) <= 2) m++;
            int ex = px[a] % (w + 1), ey = px[a] / (w + 1), id = edge_id(w, ex, ey, pd[a]);
            if (arcOf[id]) { ipush(&c->ringArcs, (arcOf[id] - 1) * 2 + 1); }
            else { int arc = c->latticeStart.count; ipush(&c->latticeStart, c->lattice.count / 2); ipush(&c->arcClosed, closed); ipush(&c->arcBorder, side(region, w, h, ex, ey, pd[a], 0) < 0); ipush(&c->arcLeft, side(region, w, h, ex, ey, pd[a], 0));
                for (int t = 0; t < m; t++) { int q = (a + t) % len; int qx = px[q] % (w + 1), qy = px[q] / (w + 1); arcOf[edge_id(w, qx, qy, pd[q])] = arc + 1; ipush(&c->lattice, qx); ipush(&c->lattice, qy); }
                int e = px[(a + m) % len]; ipush(&c->lattice, e % (w + 1)); ipush(&c->lattice, e / (w + 1)); ipush(&c->ringArcs, arc * 2); }
            i += m; }
    }
    ipush(&c->latticeStart, c->lattice.count / 2); ipush(&c->ringStart, c->ringArcs.count);
    free(seen); free(arcOf); free(px); free(pd); return c;
}

/* --- curve fitting (Schneider), explicit stack */
typedef struct { double x, y; } P2;
static P2 sub(P2 a, P2 b) { P2 r = { a.x - b.x, a.y - b.y }; return r; }
static double dot(P2 a, P2 b) { return a.x * b.x + a.y * b.y; }
static P2 unit(P2 a) { double l = sqrt(dot(a, a)); P2 r = { 0, 0 }; if (l > 1e-12) { r.x = a.x / l; r.y = a.y / l; } return r; }
static P2 bez(const P2 *b, double t) { double s = 1 - t, a = s * s * s, c = 3 * s * s * t, d = 3 * s * t * t, e = t * t * t; P2 r = { a * b[0].x + c * b[1].x + d * b[2].x + e * b[3].x, a * b[0].y + c * b[1].y + d * b[2].y + e * b[3].y }; return r; }
static void fit_one(const P2 *p, int n, const double *u, P2 t0, P2 t1, P2 *b) {
    double c00 = 0, c01 = 0, c11 = 0, x0 = 0, x1 = 0; P2 a = p[0], z = p[n - 1];
    for (int i = 0; i < n; i++) { double t = u[i], s = 1 - t, b0 = s * s * s, b1 = 3 * s * s * t, b2 = 3 * s * t * t, b3 = t * t * t; P2 A0 = { t0.x * b1, t0.y * b1 }, A1 = { t1.x * b2, t1.y * b2 };
        P2 r = { p[i].x - (a.x * (b0 + b1) + z.x * (b2 + b3)), p[i].y - (a.y * (b0 + b1) + z.y * (b2 + b3)) }; c00 += dot(A0, A0); c01 += dot(A0, A1); c11 += dot(A1, A1); x0 += dot(A0, r); x1 += dot(A1, r); }
    double det = c00 * c11 - c01 * c01, l0 = 0, l1 = 0; if (fabs(det) > 1e-12) { l0 = (x0 * c11 - x1 * c01) / det; l1 = (c00 * x1 - c01 * x0) / det; }
    P2 dv = sub(z, a); double seg = sqrt(dot(dv, dv)); if (l0 < 1e-3 * seg || l1 < 1e-3 * seg || l0 > 2.0 * seg || l1 > 2.0 * seg || seg < 1e-9) l0 = l1 = seg / 3;
    b[0] = a; b[3] = z; b[1].x = a.x + t0.x * l0; b[1].y = a.y + t0.y * l0; b[2].x = z.x + t1.x * l1; b[2].y = z.y + t1.y * l1; }
static double worst(const P2 *p, int n, const double *u, const P2 *b, int *split) { double m = 0; *split = n / 2; for (int i = 1; i < n - 1; i++) { P2 d = sub(bez(b, u[i]), p[i]); double e = dot(d, d); if (e > m) { m = e; *split = i; } } return m; }
static void reparam(const P2 *p, int n, double *u, const P2 *b) {
    P2 d1[3], d2[2]; for (int i = 0; i < 3; i++) { d1[i].x = 3 * (b[i + 1].x - b[i].x); d1[i].y = 3 * (b[i + 1].y - b[i].y); } for (int i = 0; i < 2; i++) { d2[i].x = 2 * (d1[i + 1].x - d1[i].x); d2[i].y = 2 * (d1[i + 1].y - d1[i].y); }
    for (int i = 1; i < n - 1; i++) { double t = u[i], s = 1 - t; P2 q = sub(bez(b, t), p[i]); P2 q1 = { s * s * d1[0].x + 2 * s * t * d1[1].x + t * t * d1[2].x, s * s * d1[0].y + 2 * s * t * d1[1].y + t * t * d1[2].y }; P2 q2 = { s * d2[0].x + t * d2[1].x, s * d2[0].y + t * d2[1].y };
        double den = dot(q1, q1) + dot(q, q2); if (fabs(den) > 1e-12) { double v = t - dot(q, q1) / den; if (v >= 0 && v <= 1) u[i] = v; } } }
static P2 tangent(const P2 *p, int n, int i, int dir) { int j = i + dir * 3; if (j < 0) j = 0; if (j > n - 1) j = n - 1; P2 t = unit(sub(p[j], p[i])); if (t.x == 0 && t.y == 0 && i + dir >= 0 && i + dir < n) t = unit(sub(p[i + dir], p[i])); return t; }
static void fit_curve(const P2 *p, int n, P2 t0, P2 t1, double tol, FBuf *out) {
    typedef struct { int a, b; P2 t0, t1; } Job; Job *stack = malloc(sizeof(Job) * (n + 2)); int top = 0; double *u = malloc(sizeof(double) * n);
    Job j0 = { 0, n - 1, t0, t1 }; stack[top++] = j0;
    while (top) { Job j = stack[--top]; const P2 *q = p + j.a; int m = j.b - j.a + 1; P2 b[4]; int split = m / 2;
        if (m == 2) { double l = sqrt(dot(sub(q[1], q[0]), sub(q[1], q[0]))) / 3; b[0] = q[0]; b[3] = q[1]; b[1].x = q[0].x + j.t0.x * l; b[1].y = q[0].y + j.t0.y * l; b[2].x = q[1].x + j.t1.x * l; b[2].y = q[1].y + j.t1.y * l; }
        else { u[0] = 0; for (int i = 1; i < m; i++) { P2 d = sub(q[i], q[i - 1]); u[i] = u[i - 1] + sqrt(dot(d, d)); } double len = u[m - 1]; if (len < 1e-9) len = 1; for (int i = 1; i < m; i++) u[i] /= len; u[m - 1] = 1;
            fit_one(q, m, u, j.t0, j.t1, b); double e = worst(q, m, u, b, &split);
            for (int it = 0; it < 4 && e > tol * tol && e < 16 * tol * tol; it++) { reparam(q, m, u, b); fit_one(q, m, u, j.t0, j.t1, b); e = worst(q, m, u, b, &split); }
            if (e > tol * tol) { int s = j.a + split; P2 fw = tangent(p + j.a, m, split, 1), bw = tangent(p + j.a, m, split, -1); P2 c = unit(sub(fw, bw)); if (c.x == 0 && c.y == 0) c = fw; P2 back = { -c.x, -c.y };
                Job r = { s, j.b, c, j.t1 }, l = { j.a, s, j.t0, back }; stack[top++] = r; stack[top++] = l; continue; } }
        for (int i = 1; i < 4; i++) { fpush(out, (float)b[i].x); fpush(out, (float)b[i].y); } }
    free(stack); free(u);
}
static void line_to(FBuf *o, P2 a, P2 b) { fpush(o, (float)(a.x + (b.x - a.x) / 3)); fpush(o, (float)(a.y + (b.y - a.y) / 3)); fpush(o, (float)(a.x + (b.x - a.x) * 2 / 3)); fpush(o, (float)(a.y + (b.y - a.y) * 2 / 3)); fpush(o, (float)b.x); fpush(o, (float)b.y); }

/* 4b. Junctions settle a little, arcs are smoothed between them, then become cubics. Both neighbours use the same arc. */
void d_curves(Contours *c, int w, int h, double sigma, double tol, double limit) {
    int arcs = c->arcClosed.count, V = (w + 1) * (h + 1); float *jx = calloc(V, sizeof(float)), *jy = calloc(V, sizeof(float)); uint8_t *jn = calloc(V, 1);
    for (int a = 0; a < arcs; a++) { if (c->arcClosed.data[a]) continue; int s = c->latticeStart.data[a], e = c->latticeStart.data[a + 1] - 1; const int32_t *l = c->lattice.data; int m = e - s, step = m < 6 ? m / 2 : 3; if (step < 1) step = 1;
        int ends[2][2] = { { s, s + step }, { e, e - step } }; for (int q = 0; q < 2; q++) { int i = ends[q][0], j = ends[q][1], v = l[i * 2 + 1] * (w + 1) + l[i * 2]; jx[v] += (float)(l[j * 2] - l[i * 2]); jy[v] += (float)(l[j * 2 + 1] - l[i * 2 + 1]); jn[v]++; } }
    for (int v = 0; v < V; v++) if (jn[v]) { int x = v % (w + 1), y = v / (w + 1); if (x == 0 || y == 0 || x == w || y == h) { jx[v] = jy[v] = 0; continue; } float dx = jx[v] / (jn[v] + 1), dy = jy[v] / (jn[v] + 1), l = sqrtf(dx * dx + dy * dy); if (l > 0.8f) { dx *= 0.8f / l; dy *= 0.8f / l; } jx[v] = dx; jy[v] = dy; }
    int R = (int)ceil(sigma * 2.5); double *kern = malloc(sizeof(double) * (R + 1)), ks = 0; for (int i = 0; i <= R; i++) { kern[i] = exp(-0.5 * i * i / (sigma * sigma)); ks += i ? 2 * kern[i] : kern[i]; } for (int i = 0; i <= R; i++) kern[i] /= ks;
    P2 *raw = NULL, *pt = NULL; int cap = 0; uint8_t *cut = NULL; c->curveStart.count = 0; c->curve.count = 0;
    for (int a = 0; a < arcs; a++) { int s = c->latticeStart.data[a], n = c->latticeStart.data[a + 1] - s; const int32_t *l = c->lattice.data + s * 2; ipush(&c->curveStart, c->curve.count);
        if (n > cap) { cap = n * 2; raw = realloc(raw, sizeof(P2) * cap); pt = realloc(pt, sizeof(P2) * cap); cut = realloc(cut, cap); }
        for (int i = 0; i < n; i++) { raw[i].x = l[i * 2]; raw[i].y = l[i * 2 + 1]; }
        if (c->arcBorder.data[a]) { fpush(&c->curve, (float)raw[0].x); fpush(&c->curve, (float)raw[0].y); int last = 0; for (int i = 1; i < n; i++) { int end = i == n - 1; if (!end) { P2 d0 = sub(raw[i], raw[i - 1]), d1 = sub(raw[i + 1], raw[i]); if (d0.x == d1.x && d0.y == d1.y) continue; } line_to(&c->curve, raw[last], raw[i]); last = i; } continue; }
        int closed = c->arcClosed.data[a];
        if (!closed) { int v0 = l[1] * (w + 1) + l[0], v1 = l[(n - 1) * 2 + 1] * (w + 1) + l[(n - 1) * 2]; raw[0].x += jx[v0]; raw[0].y += jy[v0]; raw[n - 1].x += jx[v1]; raw[n - 1].y += jy[v1]; }
        int per = n - 1;
        for (int i = 0; i < n; i++) { if (!closed && (i == 0 || i == n - 1)) { pt[i] = raw[i]; continue; } double x = raw[i].x * kern[0], y = raw[i].y * kern[0];
            for (int q = 1; q <= R; q++) for (int sg = -1; sg <= 1; sg += 2) { int j = i + sg * q; P2 o; if (closed) { j = ((j % per) + per) % per; o = raw[j]; } else if (j < 0) { int z = -j > n - 1 ? n - 1 : -j; o.x = 2 * raw[0].x - raw[z].x; o.y = 2 * raw[0].y - raw[z].y; } else if (j > n - 1) { int z = 2 * (n - 1) - j; if (z < 0) z = 0; o.x = 2 * raw[n - 1].x - raw[z].x; o.y = 2 * raw[n - 1].y - raw[z].y; } else o = raw[j]; x += kern[q] * o.x; y += kern[q] * o.y; }
            double dx = x - raw[i].x, dy = y - raw[i].y, len = sqrt(dx * dx + dy * dy); if (len > limit) { dx *= limit / len; dy *= limit / len; } pt[i].x = raw[i].x + dx; pt[i].y = raw[i].y + dy; }
        fpush(&c->curve, (float)pt[0].x); fpush(&c->curve, (float)pt[0].y);
        if (n == 2) { line_to(&c->curve, pt[0], pt[1]); continue; }
        /* real corners stay corners */
        memset(cut, 0, n); int reach = 4;
        for (int i = reach; i < n - reach; i++) { P2 u = unit(sub(pt[i], pt[i - reach])), v = unit(sub(pt[i + reach], pt[i])); double cs = dot(u, v); if (cs < 0.55) { int top = 1; for (int q = i - reach; q <= i + reach; q++) { if (q < reach || q >= n - reach || q == i) continue; P2 u2 = unit(sub(pt[q], pt[q - reach])), v2 = unit(sub(pt[q + reach], pt[q])); double c2 = dot(u2, v2); if (c2 < cs || (c2 == cs && q < i)) { top = 0; break; } } cut[i] = (uint8_t)top; } }
        P2 startT = tangent(pt, n, 0, 1), endT = tangent(pt, n, n - 1, -1); if (closed) { int f = 3 < per ? 3 : per - 1; P2 cT = unit(sub(pt[f], pt[per - f])); if (cT.x != 0 || cT.y != 0) { startT = cT; endT.x = -cT.x; endT.y = -cT.y; } }
        int from = 0; P2 t0 = startT; for (int i = 1; i < n; i++) if (cut[i] || i == n - 1) { P2 t1 = i == n - 1 ? endT : tangent(pt + from, i - from + 1, i - from, -1); fit_curve(pt + from, i - from + 1, t0, t1, tol, &c->curve); from = i; if (i < n - 1) t0 = tangent(pt + i, n - i, 0, 1); }
    }
    ipush(&c->curveStart, c->curve.count); free(jx); free(jy); free(jn); free(kern); free(raw); free(pt); free(cut);
}

/* ---------------------------------------------------------------- 5 numbers */
void d_labels(Contours *c, const int32_t *region, int w, int h, int count, float spacing) {
    int n = w * h; float *edt = malloc(sizeof(float) * n); d_edt(region, w, h, edt); int *start = calloc(count + 1, sizeof(int)), *list = malloc(sizeof(int) * n);
    for (int i = 0; i < n; i++) start[region[i] + 1]++; for (int r = 0; r < count; r++) start[r + 1] += start[r]; int *fill = malloc(sizeof(int) * count); memcpy(fill, start, sizeof(int) * count); for (int i = 0; i < n; i++) list[fill[region[i]]++] = i;
    c->labels.count = 0; c->labelStart.count = 0;
    for (int r = 0; r < count; r++) { ipush(&c->labelStart, c->labels.count / 3); float first = 0; float got[12][2]; int m = 0;
        while (m < 12) { float best = 0; int bi = -1; for (int t = start[r]; t < start[r + 1]; t++) { int i = list[t]; if (edt[i] <= best) continue; int x = i % w, y = i / w, ok = 1; for (int q = 0; q < m; q++) { float dx = got[q][0] - x, dy = got[q][1] - y; if (dx * dx + dy * dy < spacing * spacing) { ok = 0; break; } } if (ok) { best = edt[i]; bi = i; } }
            if (bi < 0) break; float rad = sqrtf(best) - 0.5f; if (m == 0) first = rad; else if (rad < 0.6f * first || rad < 5) break;
            /* centre between equal maxima */
            int x = bi % w, y = bi / w, x1 = x, y1 = y; while (x1 + 1 < w && region[y * w + x1 + 1] == r && edt[y * w + x1 + 1] == best) x1++; while (y1 + 1 < h && region[(y1 + 1) * w + x] == r && edt[(y1 + 1) * w + x] == best) y1++;
            if (x1 > x) x = (x + x1) / 2; else if (y1 > y) y = (y + y1) / 2;
            got[m][0] = (float)x; got[m][1] = (float)y; m++; fpush(&c->labels, x + 0.5f); fpush(&c->labels, y + 0.5f); fpush(&c->labels, sqrtf(edt[y * w + x]) - 0.5f); } }
    ipush(&c->labelStart, c->labels.count / 3); free(edt); free(start); free(list); free(fill);
}
void d_free(Contours *c) { IBuf *i[] = { &c->latticeStart, &c->lattice, &c->arcLeft, &c->arcClosed, &c->arcBorder, &c->ringRegion, &c->ringStart, &c->ringArcs, &c->curveStart, &c->labelStart }; for (int k = 0; k < 10; k++) free(i[k]->data); free(c->curve.data); free(c->labels.data); free(c); }
