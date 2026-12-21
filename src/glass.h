// Glassy - portable liquid-glass rendering core (shared by the Windows, Linux and macOS backends)
// No platform headers here. Pixels are 32-bit little-endian BGRA (memory order B,G,R,A),
// which is also how Win32 DIB sections, X11 32bpp ZPixmap images and CoreGraphics
// kCGImageAlphaPremultipliedFirst | kCGImageByteOrder32Little buffers are laid out.
//
// License: MIT
#ifndef GLASSY_GLASS_H
#define GLASSY_GLASS_H

#include <math.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

// ---- Defaults / limits ---------------------------------------------
#define ZOOM_MIN_Q   1250      // 1.25x (x1000)
#define ZOOM_MAX_Q   20000     // 20x
#define ZOOM_DEF_Q   2500
#define LENS_MIN     150
#define LENS_MAX     900
#define LENS_DEF     400
#define LENS_STEP    40
#define MAXSRC       1200

// ---- Liquid glass parameters ---------------------------------------
#define GL_K      0.45f    // edge refraction strength
#define GL_R0     0.70f    // radius ratio where the refraction band starts
#define GL_CA_R0  0.86f    // chromatic aberration start radius
#define GL_CA     0.050f   // chromatic aberration strength

typedef struct {
    int sz;
    uint8_t *cov, *aw, *ak, *ca;
    int16_t *offG, *offR, *offB;
} Glass;

static float glass_sstep(float a, float b, float x) {
    float t = (x - a) / (b - a);
    if (t < 0) t = 0;
    if (t > 1) t = 1;
    return t * t * (3.f - 2.f * t);
}

static float glass_clamp01(float v) { return v < 0 ? 0 : (v > 1 ? 1 : v); }

static void glass_free(Glass *g) {
    free(g->cov); free(g->aw); free(g->ak); free(g->ca);
    free(g->offG); free(g->offR); free(g->offB);
    memset(g, 0, sizeof(*g));
}

// Builds the per-size lookup tables: refraction offset, chromatic aberration mask,
// specular rim, glint and inner shadow.
static int glass_build(Glass *g, int sz) {
    glass_free(g);
    size_t n = (size_t)sz * sz;
    g->cov = (uint8_t *)malloc(n);
    g->aw  = (uint8_t *)malloc(n);
    g->ak  = (uint8_t *)malloc(n);
    g->ca  = (uint8_t *)malloc(n);
    g->offG = (int16_t *)malloc(n * 2 * sizeof(int16_t));
    g->offR = (int16_t *)malloc(n * 2 * sizeof(int16_t));
    g->offB = (int16_t *)malloc(n * 2 * sizeof(int16_t));
    if (!g->cov || !g->aw || !g->ak || !g->ca || !g->offG || !g->offR || !g->offB) {
        glass_free(g);
        return -1;
    }
    float R = sz / 2.0f;
    const float lx = -0.70710678f, ly = -0.70710678f;           // light comes from the top-left
    for (int y = 0; y < sz; y++) {
        for (int x = 0; x < sz; x++) {
            size_t i = (size_t)y * sz + x;
            float nx = (x + 0.5f - R) / R, ny = (y + 0.5f - R) / R;
            float r = sqrtf(nx * nx + ny * ny);
            float dist = (1.f - r) * R;                         // pixels inward from the edge
            g->cov[i] = (uint8_t)(glass_clamp01(dist + 0.5f) * 255.f + 0.5f);

            // --- refraction: a wider area gets squeezed in near the edge
            float rr = r > 1.f ? 1.f : r;
            float t = glass_sstep(GL_R0, 1.f, rr);
            float f = 1.f + GL_K * t * t;
            float ox = nx * f, oy = ny * f;
            g->offG[2 * i]     = (int16_t)lrintf(ox * 4096.f);
            g->offG[2 * i + 1] = (int16_t)lrintf(oy * 4096.f);
            float tc = glass_sstep(GL_CA_R0, 1.f, rr);
            g->ca[i] = (r >= GL_CA_R0 && r < 1.f) ? 1 : 0;
            float fr = 1.f + GL_CA * tc, fb = 1.f - GL_CA * tc;
            g->offR[2 * i]     = (int16_t)lrintf(ox * fr * 4096.f);
            g->offR[2 * i + 1] = (int16_t)lrintf(oy * fr * 4096.f);
            g->offB[2 * i]     = (int16_t)lrintf(ox * fb * 4096.f);
            g->offB[2 * i + 1] = (int16_t)lrintf(oy * fb * 4096.f);

            // --- light: direction-dependent brightness along the edge (strong top-left, weak bottom-right)
            float cosl = r > 1e-4f ? (nx * lx + ny * ly) / r : 0.f;
            float I1 = cosl > 0 ? cosl * cosl : 0.f;
            float I2 = cosl < 0 ? cosl * cosl : 0.f;
            float dirI = 0.28f + 0.72f * fmaxf(I1, 0.65f * I2);

            float d1 = dist - 1.3f;
            float rim = expf(-(d1 * d1) / 2.42f);               // thin bright rim line
            float aw = rim * dirI * 0.95f;
            float sheen = glass_sstep(0.80f, 1.f, rr) * (0.05f + 0.20f * fmaxf(I1, 0.6f * I2));
            aw = 1.f - (1.f - aw) * (1.f - sheen);
            float gx = nx + 0.38f, gy = ny + 0.52f;
            float glint = 0.09f * expf(-(gx * gx + gy * gy) * 9.f);   // soft glint at the top-left
            aw = 1.f - (1.f - aw) * (1.f - glint);

            float d2 = dist - 5.5f;
            float inner = expf(-(d2 * d2) / 12.5f) * 0.10f * (1.f - I1); // thin shadow just inside the rim
            float ak = inner + 0.10f * glass_sstep(0.82f, 1.f, rr) * (1.f - I1);
            g->aw[i] = (uint8_t)(glass_clamp01(aw) * 255.f + 0.5f);
            g->ak[i] = (uint8_t)(glass_clamp01(ak) * 255.f + 0.5f);
        }
    }
    g->sz = sz;
    return 0;
}

static inline uint32_t glass_lerp32(uint32_t a, uint32_t b, uint32_t t) {
    uint32_t rb = (((a & 0x00FF00FFu) * (256 - t) + (b & 0x00FF00FFu) * t) >> 8) & 0x00FF00FFu;
    uint32_t g  = (((a & 0x0000FF00u) * (256 - t) + (b & 0x0000FF00u) * t) >> 8) & 0x0000FF00u;
    return rb | g;
}

static inline uint32_t glass_bilin(const uint32_t *s, int stride, int lim, int X, int Y) {
    if (X < 0) X = 0; else if (X > lim) X = lim;
    if (Y < 0) Y = 0; else if (Y > lim) Y = lim;
    int x0 = X >> 16, y0 = Y >> 16;
    uint32_t fx = (X >> 8) & 255, fy = (Y >> 8) & 255;
    const uint32_t *r0 = s + (size_t)y0 * stride + x0, *r1 = r0 + stride;
    return glass_lerp32(glass_lerp32(r0[0], r0[1], fx), glass_lerp32(r1[0], r1[1], fx), fy);
}

// src: captured sc x sc pixel area (center = cursor), sw: source width covered by the lens.
// out: sz x sz premultiplied BGRA image.
static void glass_render(const Glass *g, const uint32_t *src, int stride, int sc, int sw, uint32_t *out) {
    size_t n = (size_t)g->sz * g->sz;
    int cfp = (sc / 2) << 16;
    int lim = ((sc - 1) << 16) - 1;
    int mul = sw * 8;
    for (size_t i = 0; i < n; i++) {
        unsigned cv = g->cov[i];
        if (!cv) { out[i] = 0; continue; }
        uint32_t c = glass_bilin(src, stride, lim, cfp + g->offG[2 * i] * mul, cfp + g->offG[2 * i + 1] * mul);
        if (g->ca[i]) {
            uint32_t cr = glass_bilin(src, stride, lim, cfp + g->offR[2 * i] * mul, cfp + g->offR[2 * i + 1] * mul);
            uint32_t cb = glass_bilin(src, stride, lim, cfp + g->offB[2 * i] * mul, cfp + g->offB[2 * i + 1] * mul);
            c = (cr & 0x00FF0000u) | (c & 0x0000FF00u) | (cb & 0x000000FFu);
        }
        unsigned aw = g->aw[i], ak = g->ak[i];
        if (aw | ak) {
            unsigned R = (c >> 16) & 255, G = (c >> 8) & 255, B = c & 255;
            if (aw) { R += ((255 - R) * aw + 127) / 255; G += ((255 - G) * aw + 127) / 255; B += ((255 - B) * aw + 127) / 255; }
            if (ak) { R = R * (255 - ak) / 255; G = G * (255 - ak) / 255; B = B * (255 - ak) / 255; }
            c = (R << 16) | (G << 8) | B;
        }
        if (cv == 255) out[i] = c | 0xFF000000u;
        else {
            unsigned R = ((c >> 16) & 255) * cv / 255, G = ((c >> 8) & 255) * cv / 255, B = (c & 255) * cv / 255;
            out[i] = (cv << 24) | (R << 16) | (G << 8) | B;
        }
    }
}

static inline long glass_clamp(long v, long lo, long hi) { return v < lo ? lo : (v > hi ? hi : v); }

#endif
