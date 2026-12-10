/*
 * P1.9b CPU raster hot loops.
 *
 * Small in-tree C helper for clear/fill, solid spans, rounded-rect coverage
 * and damage copies. The Chemical wrapper validates the buffer, stride and
 * clip before calling any function here. These functions never allocate.
 *
 * The arithmetic and 16x16 rounded-corner coverage match the scalar Chemical
 * implementation in raster.ch byte-for-byte. SSE2 is used for fully covered
 * alpha spans on x86-64; TinyCC and non-SSE2 targets use the portable loop.
 */
#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include <math.h>


#if defined(__SSE2__) && !defined(__TINYC__)
#include <emmintrin.h>
#define UI_RASTER_SSE2 1
#else
#define UI_RASTER_SSE2 0
#endif

static inline uint8_t ui_div255(uint32_t c) {
    uint32_t n = c + 128u;
    return (uint8_t)((n + (n >> 8u)) >> 8u);
}

static inline uint8_t ui_clamp_u8(uint32_t v) {
    return v > 255u ? 255u : (uint8_t)v;
}

static inline float ui_clamp_opacity(float v) {
    if (v != v || v < 0.0f) return 0.0f;
    if (v > 1.0f) return 1.0f;
    return v;
}

static inline void ui_blend_cov(uint8_t *d, uint8_t r, uint8_t g, uint8_t b,
                                uint8_t a, uint8_t cov, float opacity) {
    if (cov == 0u) return;
    if (cov == 255u && a == 255u && opacity >= 1.0f) {
        /* Fully covered opaque edge pixel: same result as the blend below,
         * but a direct 32-bit store. Border/edge spans are overwhelmingly
         * this case. */
#if defined(__BYTE_ORDER__) && __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__
        uint32_t v = (uint32_t)r | ((uint32_t)g << 8u) |
                     ((uint32_t)b << 16u) | ((uint32_t)a << 24u);
        *(uint32_t *)(void *)d = v;
#else
        d[0] = r; d[1] = g; d[2] = b; d[3] = a;
#endif
        return;
    }
    uint32_t sa = ((uint32_t)a * (uint32_t)cov) / 255u;
    sa = (sa * (uint32_t)(ui_clamp_opacity(opacity) * 255.0f)) / 255u;
    if (sa == 0u) return;
    uint32_t sr = ((uint32_t)r * sa) / 255u;
    uint32_t sg = ((uint32_t)g * sa) / 255u;
    uint32_t sb = ((uint32_t)b * sa) / 255u;
    uint32_t ia = 255u - sa;
    d[0] = ui_clamp_u8(sr + ui_div255((uint32_t)d[0] * ia));
    d[1] = ui_clamp_u8(sg + ui_div255((uint32_t)d[1] * ia));
    d[2] = ui_clamp_u8(sb + ui_div255((uint32_t)d[2] * ia));
    d[3] = ui_clamp_u8(sa + ui_div255((uint32_t)d[3] * ia));
}

static void ui_blend_span_scalar(uint8_t *p, uint32_t n, uint8_t r, uint8_t g,
                                 uint8_t b, uint8_t a, uint8_t cov,
                                 float opacity) {
    uint32_t i = 0u;
    for (; i < n; i++) ui_blend_cov(p + (size_t)i * 4u, r, g, b, a, cov, opacity);
}

static void ui_blend_span(uint8_t *p, uint32_t n, uint8_t r, uint8_t g,
                          uint8_t b, uint8_t a, float opacity) {
    if (n == 0u) return;
    float op = ui_clamp_opacity(opacity);
    if (op != 1.0f) {
        ui_blend_span_scalar(p, n, r, g, b, a, 255u, op);
        return;
    }
    if (a == 255u) {
        /* Opaque source: a 32-bit store per pixel ("R", "G", "B", "A" in
         * memory order on little-endian targets; byte stores otherwise). */
#if defined(__BYTE_ORDER__) && __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__
        uint32_t v = (uint32_t)r | ((uint32_t)g << 8u) |
                     ((uint32_t)b << 16u) | ((uint32_t)a << 24u);
        uint32_t i = 0u;
#if UI_RASTER_SSE2
        __m128i vv = _mm_set1_epi32((int)v);
        for (; i + 4u <= n; i += 4u) {
            _mm_storeu_si128((__m128i *)(void *)(p + (size_t)i * 4u), vv);
        }
#endif
        for (; i < n; i++) {
            p[(size_t)i * 4u + 0u] = r;
            p[(size_t)i * 4u + 1u] = g;
            p[(size_t)i * 4u + 2u] = b;
            p[(size_t)i * 4u + 3u] = a;
        }
        return;
#else
        uint32_t i = 0u;
        for (; i < n; i++) {
            p[(size_t)i * 4u + 0u] = r;
            p[(size_t)i * 4u + 1u] = g;
            p[(size_t)i * 4u + 2u] = b;
            p[(size_t)i * 4u + 3u] = a;
        }
        return;
#endif
    }
    if (a == 0u) return;

    uint32_t sa = a;
    uint32_t sr = ((uint32_t)r * sa) / 255u;
    uint32_t sg = ((uint32_t)g * sa) / 255u;
    uint32_t sb = ((uint32_t)b * sa) / 255u;
    uint32_t ia = 255u - sa;
#if UI_RASTER_SSE2
    __m128i zero = _mm_setzero_si128();
    __m128i iav = _mm_set1_epi16((short)ia);
    __m128i c128 = _mm_set1_epi16(128);
    __m128i src = _mm_setr_epi16((short)sr, (short)sg, (short)sb, (short)sa,
                                  (short)sr, (short)sg, (short)sb, (short)sa);
    uint32_t i = 0u;
    for (; i + 4u <= n; i += 4u) {
        uint8_t *q = p + (size_t)i * 4u;
        __m128i d = _mm_loadu_si128((const __m128i *)(const void *)q);
        __m128i lo = _mm_unpacklo_epi8(d, zero);
        __m128i hi = _mm_unpackhi_epi8(d, zero);
        lo = _mm_mullo_epi16(lo, iav);
        hi = _mm_mullo_epi16(hi, iav);
        lo = _mm_add_epi16(lo, c128);
        hi = _mm_add_epi16(hi, c128);
        lo = _mm_add_epi16(lo, _mm_srli_epi16(lo, 8));
        hi = _mm_add_epi16(hi, _mm_srli_epi16(hi, 8));
        lo = _mm_srli_epi16(lo, 8);
        hi = _mm_srli_epi16(hi, 8);
        lo = _mm_add_epi16(lo, src);
        hi = _mm_add_epi16(hi, src);
        _mm_storeu_si128((__m128i *)(void *)q, _mm_packus_epi16(lo, hi));
    }
    for (; i < n; i++) ui_blend_cov(p + (size_t)i * 4u, r, g, b, a, 255u, 1.0f);
#else
    ui_blend_span_scalar(p, n, r, g, b, a, 255u, 1.0f);
#endif
}

static void ui_blend_span_cov(uint8_t *p, uint32_t n, uint8_t r, uint8_t g,
                               uint8_t b, uint8_t a, uint8_t cov,
                               float opacity) {
    if (n == 0u || cov == 0u) return;
    if (cov == 255u) {
        ui_blend_span(p, n, r, g, b, a, opacity);
        return;
    }
    uint32_t sa = ((uint32_t)a * (uint32_t)cov) / 255u;
    sa = (sa * (uint32_t)(ui_clamp_opacity(opacity) * 255.0f)) / 255u;
    if (sa == 0u) return;
    uint32_t sr = ((uint32_t)r * sa) / 255u;
    uint32_t sg = ((uint32_t)g * sa) / 255u;
    uint32_t sb = ((uint32_t)b * sa) / 255u;
    uint32_t ia = 255u - sa;
    uint32_t i = 0u;
    for (; i < n; i++) {
        uint8_t *d = p + (size_t)i * 4u;
        d[0] = ui_clamp_u8(sr + ui_div255((uint32_t)d[0] * ia));
        d[1] = ui_clamp_u8(sg + ui_div255((uint32_t)d[1] * ia));
        d[2] = ui_clamp_u8(sb + ui_div255((uint32_t)d[2] * ia));
        d[3] = ui_clamp_u8(sa + ui_div255((uint32_t)d[3] * ia));
    }
}

void ui_raster_clear(uint8_t *pixels, size_t bytes) {
    if (pixels == NULL || bytes == 0u) return;
    memset(pixels, 0, bytes);
}

void ui_raster_fill(uint8_t *pixels, uint32_t w, uint32_t h, uint32_t stride,
                    uint8_t r, uint8_t g, uint8_t b, uint8_t a) {
    if (pixels == NULL || w == 0u || h == 0u || stride < w * 4u) return;
    uint32_t y = 0u;
    for (; y < h; y++) {
        uint8_t *row = pixels + (size_t)y * stride;
        uint32_t x = 0u;
#if UI_RASTER_SSE2
        uint32_t v = (uint32_t)r | ((uint32_t)g << 8u) |
                     ((uint32_t)b << 16u) | ((uint32_t)a << 24u);
        __m128i vv = _mm_set1_epi32((int)v);
        for (; x + 4u <= w; x += 4u) {
            _mm_storeu_si128((__m128i *)(void *)(row + (size_t)x * 4u), vv);
        }
#endif
        for (; x < w; x++) {
            row[(size_t)x * 4u + 0u] = r;
            row[(size_t)x * 4u + 1u] = g;
            row[(size_t)x * 4u + 2u] = b;
            row[(size_t)x * 4u + 3u] = a;
        }
    }
}

void ui_raster_blend_rect(uint8_t *pixels, uint32_t w, uint32_t h,
                          uint32_t stride, uint32_t x0, uint32_t y0,
                          uint32_t x1, uint32_t y1, uint8_t r, uint8_t g,
                          uint8_t b, uint8_t a, float opacity) {
    if (pixels == NULL || x0 >= x1 || y0 >= y1 || stride < w * 4u) return;
    if (x1 > w) x1 = w;
    if (y1 > h) y1 = h;
    uint32_t y = y0;
    float op = ui_clamp_opacity(opacity);
    if (a == 255u && op == 1.0f) {
        /* Opaque solid rect: direct 32-bit stores, no blend per pixel. */
#if defined(__BYTE_ORDER__) && __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__
        uint32_t v = (uint32_t)r | ((uint32_t)g << 8u) |
                     ((uint32_t)b << 16u) | ((uint32_t)a << 24u);
        for (; y < y1; y++) {
            uint8_t *row = pixels + (size_t)y * stride;
            uint32_t x = x0;
#if UI_RASTER_SSE2
            __m128i vv = _mm_set1_epi32((int)v);
            for (; x + 4u <= x1; x += 4u) {
                _mm_storeu_si128((__m128i *)(void *)(row + (size_t)x * 4u), vv);
            }
#endif
            for (; x < x1; x++) {
                row[(size_t)x * 4u + 0u] = r;
                row[(size_t)x * 4u + 1u] = g;
                row[(size_t)x * 4u + 2u] = b;
                row[(size_t)x * 4u + 3u] = a;
            }
        }
        return;
#else
        /* Non-little-endian fallback keeps the same byte order semantics. */
        for (; y < y1; y++) {
            uint8_t *row = pixels + (size_t)y * stride;
            for (uint32_t x = x0; x < x1; x++) {
                row[(size_t)x * 4u + 0u] = r;
                row[(size_t)x * 4u + 1u] = g;
                row[(size_t)x * 4u + 2u] = b;
                row[(size_t)x * 4u + 3u] = a;
            }
        }
        return;
#endif
    }
    for (; y < y1; y++) {
        ui_blend_span(pixels + (size_t)y * stride + (size_t)x0 * 4u, x1 - x0,
                      r, g, b, a, opacity);
    }
}

/* R8 alpha-mask blit: source is the glyph atlas, dest is RGBA8.
 *
 * Per-coverage source terms only (1280 bytes). The old implementation
 * materialised a 256x256x4 (256 KiB) "source + dest*inverse-alpha" table and
 * rebuilt it whenever colour/opacity changed. Real UIs alternate text and icon
 * colours run-by-run, so that rebuild (65,536 divisions) ran thousands of times
 * per frame and dominated text scenes. Keeping the small table and doing the
 * four div-by-255 blends per covered pixel is the same integer arithmetic and
 * is far cheaper for typical glyph coverage. The UI renderer is single-threaded. */
static uint8_t ui_alpha_src[256][4];
static uint8_t ui_alpha_ia[256];
static uint32_t ui_alpha_table_key = 0xffffffffu;

static void ui_build_alpha_table(uint8_t r, uint8_t g, uint8_t b, uint8_t a,
                                 float opacity) {
    uint32_t oq = (uint32_t)(ui_clamp_opacity(opacity) * 255.0f + 0.5f);
    uint32_t key = (((uint32_t)r << 24u) | ((uint32_t)g << 16u) |
                    ((uint32_t)b << 8u) | (uint32_t)a) ^ (oq << 4u);
    if (key == ui_alpha_table_key) return;
    ui_alpha_table_key = key;
    for (uint32_t cov = 0u; cov < 256u; cov++) {
        uint32_t sa = ((uint32_t)a * cov) / 255u;
        sa = (sa * oq) / 255u;
        ui_alpha_src[cov][0] = ui_clamp_u8(((uint32_t)r * sa) / 255u);
        ui_alpha_src[cov][1] = ui_clamp_u8(((uint32_t)g * sa) / 255u);
        ui_alpha_src[cov][2] = ui_clamp_u8(((uint32_t)b * sa) / 255u);
        ui_alpha_src[cov][3] = ui_clamp_u8(sa);
        ui_alpha_ia[cov] = ui_clamp_u8(255u - sa);
    }
}

void ui_raster_blend_alpha_mask(uint8_t *pixels, uint32_t dw, uint32_t dh,
                                uint32_t stride, const uint8_t *mask,
                                uint32_t mw, uint32_t mh, uint32_t mx,
                                uint32_t my, uint32_t pw, uint32_t ph,
                                int32_t dx, int32_t dy, uint8_t r, uint8_t g,
                                uint8_t b, uint8_t a, float opacity) {
    if (pixels == NULL || mask == NULL || stride < dw * 4u) return;
    if ((size_t)mx + (size_t)pw > mw || (size_t)my + (size_t)ph > mh) return;
    ui_build_alpha_table(r, g, b, a, opacity);
    int32_t cx0 = dx < 0 ? 0 : dx;
    int32_t cy0 = dy < 0 ? 0 : dy;
    int32_t cx1 = dx + (int32_t)pw;
    int32_t cy1 = dy + (int32_t)ph;
    if (cx1 > (int32_t)dw) cx1 = (int32_t)dw;
    if (cy1 > (int32_t)dh) cy1 = (int32_t)dh;
    if (cx0 >= cx1 || cy0 >= cy1) return;
    uint32_t moffx = mx + (uint32_t)(cx0 - dx);
    for (int32_t oy = cy0; oy < cy1; oy++) {
        uint32_t sy = my + (uint32_t)(oy - dy);
        const uint8_t *mrow = mask + (size_t)sy * (size_t)mw + moffx;
        uint8_t *drow = pixels + (size_t)oy * stride + (size_t)cx0 * 4u;
        uint32_t n = (uint32_t)(cx1 - cx0);
        for (uint32_t x = 0u; x < n; x++) {
            uint8_t cov = mrow[x];
            if (cov != 0u) {
                uint8_t *d = drow + (size_t)x * 4u;
                const uint8_t *src = ui_alpha_src[cov];
                uint32_t ia = (uint32_t)ui_alpha_ia[cov];
                d[0] = ui_clamp_u8((uint32_t)src[0] + ui_div255((uint32_t)d[0] * ia));
                d[1] = ui_clamp_u8((uint32_t)src[1] + ui_div255((uint32_t)d[1] * ia));
                d[2] = ui_clamp_u8((uint32_t)src[2] + ui_div255((uint32_t)d[2] * ia));
                d[3] = ui_clamp_u8((uint32_t)src[3] + ui_div255((uint32_t)d[3] * ia));
            }
        }
    }
}

/* Analytic rounded-box coverage (no 16x16 supersampling).
 *
 * The signed-distance approximation is linearized near the rounded edge:
 *   q = max(|p-center| - (half-radius), 0)
 *   coverage = 0.5 - (q.q - radius^2) / (2*radius)
 * The inner core is exactly 255; solid rects remain exact. This is integer
 * blend arithmetic around a deterministic float coverage value and has no
 * FMA-dependent path. */
static inline uint8_t ui_round_cov(uint32_t px, uint32_t py, float rx, float ry,
                                   float rw, float rh, float radius) {
    float rad = radius;
    if (rad <= 0.0f) return 255u;
    if (rad > rw * 0.5f) rad = rw * 0.5f;
    if (rad > rh * 0.5f) rad = rh * 0.5f;
    if (rad <= 0.0f) return 255u;

    float halfw = rw * 0.5f;
    float halfh = rh * 0.5f;
    float cx = (float)px + 0.5f;
    float cy = (float)py + 0.5f;
    float dx = cx - (rx + halfw);
    float dy = cy - (ry + halfh);
    if (dx < 0.0f) dx = 0.0f - dx;
    if (dy < 0.0f) dy = 0.0f - dy;
    float qx = dx - (halfw - rad);
    float qy = dy - (halfh - rad);
    if (qx < 0.0f) qx = 0.0f;
    if (qy < 0.0f) qy = 0.0f;
    if (qx <= 0.0f && qy <= 0.0f) return 255u;

    float cov;
    if (qx <= 0.0f) {
        /* Straight horizontal edge: the SDF distance is qy - rad. */
        cov = 0.5f - (qy - rad);
    } else if (qy <= 0.0f) {
        /* Straight vertical edge. */
        cov = 0.5f - (qx - rad);
    } else {
        /* Rounded corner: linearized distance near the arc. */
        float q2 = qx * qx + qy * qy;
        float r2 = rad * rad;
        cov = 0.5f - (q2 - r2) / (2.0f * rad);
    }
    if (cov != cov || cov <= 0.0f) return 0u;
    if (cov >= 1.0f) return 255u;
    return (uint8_t)(cov * 255.0f);
}

void ui_raster_rounded_rect(uint8_t *pixels, uint32_t w, uint32_t h,
                            uint32_t stride, uint32_t x0, uint32_t y0,
                            uint32_t x1, uint32_t y1, float rx, float ry,
                            float rw, float rh, float radius, uint8_t r,
                            uint8_t g, uint8_t b, uint8_t a, float opacity) {
    if (pixels == NULL || x0 >= x1 || y0 >= y1 || stride < w * 4u) return;
    if (x1 > w) x1 = w;
    if (y1 > h) y1 = h;

    float rad = radius;
    if (rad > rw * 0.5f) rad = rw * 0.5f;
    if (rad > rh * 0.5f) rad = rh * 0.5f;
    if (rad < 0.0f) rad = 0.0f;

    /* Fast path: integer device rect/radius, fully on-screen. The covered area
     * is the union of two fully-opaque spans (a plus shape) and four identical
     * radial corner tables; analytic coverage is unchanged. */
    {
        int fast = rx >= 0.0f && ry >= 0.0f && rw > 0.0f && rh > 0.0f &&
                   rx + rw <= (float)w && ry + rh <= (float)h &&
                   rx == floorf(rx) && ry == floorf(ry) &&
                   rw == floorf(rw) && rh == floorf(rh) &&
                   rad == floorf(rad) &&
                   x0 == (uint32_t)rx && y0 == (uint32_t)ry &&
                   x1 == (uint32_t)(rx + rw) && y1 == (uint32_t)(ry + rh) &&
                   (rad <= 0.0f || (int)rad <= 64);
        if (fast) {
            uint32_t lx0 = (uint32_t)rx, ly0 = (uint32_t)ry;
            uint32_t lx1 = lx0 + (uint32_t)rw, ly1 = ly0 + (uint32_t)rh;
            if (rad <= 0.0f) {
                ui_raster_blend_rect(pixels, w, h, stride, lx0, ly0, lx1, ly1, r, g, b, a, opacity);
                return;
            }
            uint32_t rr = (uint32_t)rad;
            uint8_t corner[64 * 64];
            uint32_t dy, dx;
            for (dy = 0u; dy < rr; dy++) {
                float qy = rad - ((float)dy + 0.5f);
                for (dx = 0u; dx < rr; dx++) {
                    float qx = rad - ((float)dx + 0.5f);
                    float d2 = qx * qx + qy * qy;
                    float co = 0.5f - (d2 - rad * rad) / (2.0f * rad);
                    corner[dy * rr + dx] = co <= 0.0f ? 0u : (co >= 1.0f ? 255u : (uint8_t)(co * 255.0f));
                }
            }
            if (rw > 2.0f * rad) {
                ui_raster_blend_rect(pixels, w, h, stride, lx0 + rr, ly0, lx1 - rr, ly1, r, g, b, a, opacity);
            }
            if (rh > 2.0f * rad) {
                ui_raster_blend_rect(pixels, w, h, stride, lx0, ly0 + rr, lx0 + rr, ly1 - rr, r, g, b, a, opacity);
                ui_raster_blend_rect(pixels, w, h, stride, lx1 - rr, ly0 + rr, lx1, ly1 - rr, r, g, b, a, opacity);
            }
            for (dy = 0u; dy < rr; dy++) {
                for (dx = 0u; dx < rr; dx++) {
                    uint8_t cov = corner[dy * rr + dx];
                    if (cov == 0u) continue;
                    uint32_t xl = lx0 + dx, xr = lx1 - 1u - dx;
                    uint32_t yt = ly0 + dy, yb = ly1 - 1u - dy;
                    ui_blend_cov(pixels + (size_t)yt * stride + (size_t)xl * 4u, r, g, b, a, cov, opacity);
                    ui_blend_cov(pixels + (size_t)yt * stride + (size_t)xr * 4u, r, g, b, a, cov, opacity);
                    ui_blend_cov(pixels + (size_t)yb * stride + (size_t)xl * 4u, r, g, b, a, cov, opacity);
                    ui_blend_cov(pixels + (size_t)yb * stride + (size_t)xr * 4u, r, g, b, a, cov, opacity);
                }
            }
            return;
        }
    }

    uint32_t sx0 = x0;
    uint32_t sx1 = x1;
    uint32_t sy0 = y0;
    uint32_t sy1 = y1;
    if (rad > 0.0f) {
        float fl = rx + rad - 0.5f;
        float fr = rx + rw - rad - 0.5f;
        float ft = ry + rad - 0.5f;
        float fb = ry + rh - rad - 0.5f;
        if (fl > 0.0f) sx0 = (uint32_t)(fl + 0.999999f);
        if (fr > 0.0f) sx1 = (uint32_t)fr;
        if (ft > 0.0f) sy0 = (uint32_t)(ft + 0.999999f);
        if (fb > 0.0f) sy1 = (uint32_t)fb;
        if (sx0 < x0) sx0 = x0;
        if (sx1 > x1) sx1 = x1;
        if (sy0 < y0) sy0 = y0;
        if (sy1 > y1) sy1 = y1;
    }

    uint32_t y = y0;
    for (; y < y1; y++) {
        uint8_t *row = pixels + (size_t)y * stride;
        int solid_row = y >= sy0 && y < sy1;
        if (solid_row) {
            if (sx1 > sx0) {
                ui_blend_span(row + (size_t)sx0 * 4u, sx1 - sx0, r, g, b, a,
                              opacity);
            }
            uint32_t x = x0;
            for (; x < sx0; x++) {
                uint8_t cov = ui_round_cov(x, y, rx, ry, rw, rh, rad);
                if (cov != 0u) ui_blend_cov(row + (size_t)x * 4u, r, g, b, a,
                                            cov, opacity);
            }
            x = sx1;
            for (; x < x1; x++) {
                uint8_t cov = ui_round_cov(x, y, rx, ry, rw, rh, rad);
                if (cov != 0u) ui_blend_cov(row + (size_t)x * 4u, r, g, b, a,
                                            cov, opacity);
            }
        } else {
            uint32_t x = x0;
            if (sx1 > sx0) {
                for (; x < sx0; x++) {
                    uint8_t cov = ui_round_cov(x, y, rx, ry, rw, rh, rad);
                    if (cov != 0u) ui_blend_cov(row + (size_t)x * 4u, r, g, b,
                                                a, cov, opacity);
                }
                uint8_t covmid = ui_round_cov(sx0, y, rx, ry, rw, rh, rad);
                ui_blend_span_cov(row + (size_t)sx0 * 4u, sx1 - sx0, r, g, b, a,
                                  covmid, opacity);
                x = sx1;
                for (; x < x1; x++) {
                    uint8_t cov = ui_round_cov(x, y, rx, ry, rw, rh, rad);
                    if (cov != 0u) ui_blend_cov(row + (size_t)x * 4u, r, g, b,
                                                a, cov, opacity);
                }
            } else {
                for (; x < x1; x++) {
                    uint8_t cov = ui_round_cov(x, y, rx, ry, rw, rh, rad);
                    if (cov != 0u) ui_blend_cov(row + (size_t)x * 4u, r, g, b,
                                                a, cov, opacity);
                }
            }
        }
    }
}

/* Rounded-rect border: outer min inner coverage, matching the scalar Chemical
 * path byte-for-byte. Interior pixels more than one device pixel inside the
 * inner rounded rect are provably coverage 0, so the ring test skips them
 * before touching the float distance field. */
void ui_raster_rounded_border(uint8_t *pixels, uint32_t w, uint32_t h,
                              uint32_t stride, uint32_t x0, uint32_t y0,
                              uint32_t x1, uint32_t y1, float rx, float ry,
                              float rw, float rh, float radius,
                              float border_width, uint8_t r, uint8_t g,
                              uint8_t b, uint8_t a, float opacity) {
    if (pixels == NULL || x0 >= x1 || y0 >= y1 || stride < w * 4u) return;
    if (x1 > w) x1 = w;
    if (y1 > h) y1 = h;

    float bw = border_width;
    if (bw < 0.0f) bw = 0.0f;

    /* Fast path: integer device rect/radius/border (the common card/control
     * case), fully on-screen. The ring splits into four fully covered straight
     * spans plus four identical radial corner tables. Coverage is the same
     * analytic SDF as ui_round_cov, so the result is pixel-identical; any
     * fractional or clipped case falls through to the general loop. */
    {
        float rad = radius;
        if (rad > rw * 0.5f) rad = rw * 0.5f;
        if (rad > rh * 0.5f) rad = rh * 0.5f;
        int fast = bw >= 1.0f && bw == floorf(bw) && rad >= 1.0f && bw < rad &&
                   rx >= 0.0f && ry >= 0.0f && rw > 0.0f && rh > 0.0f &&
                   rx + rw <= (float)w && ry + rh <= (float)h &&
                   rad == floorf(rad) && rx == floorf(rx) && ry == floorf(ry) &&
                   rw == floorf(rw) && rh == floorf(rh) &&
                   x0 == (uint32_t)rx && y0 == (uint32_t)ry &&
                   x1 == (uint32_t)(rx + rw) && y1 == (uint32_t)(ry + rh) &&
                   (int)rad <= 64;
        if (fast) {
            uint32_t rr = (uint32_t)rad;
            uint32_t bw_i = (uint32_t)bw;
            uint8_t corner[64 * 64];
            float ri = rad - (float)bw_i;
            uint32_t dy, dx;
            for (dy = 0u; dy < rr; dy++) {
                float qy = rad - ((float)dy + 0.5f);
                for (dx = 0u; dx < rr; dx++) {
                    float qx = rad - ((float)dx + 0.5f);
                    float d2 = qx * qx + qy * qy;
                    float co = 0.5f - (d2 - rad * rad) / (2.0f * rad);
                    uint8_t covo = co <= 0.0f ? 0u : (co >= 1.0f ? 255u : (uint8_t)(co * 255.0f));
                    float ci = 0.5f - (d2 - ri * ri) / (2.0f * ri);
                    uint8_t covi = ci <= 0.0f ? 0u : (ci >= 1.0f ? 255u : (uint8_t)(ci * 255.0f));
                    corner[dy * rr + dx] = covo > covi ? (uint8_t)(covo - covi) : 0u;
                }
            }
            uint32_t lx0 = (uint32_t)rx, ly0 = (uint32_t)ry;
            uint32_t lx1 = lx0 + (uint32_t)rw, ly1 = ly0 + (uint32_t)rh;
            /* Straight edge spans (fully covered, so the solid span writer is
             * byte-identical to blending coverage 255). */
            if (rw > 2.0f * rad) {
                uint32_t sx0 = lx0 + rr, sx1 = lx1 - rr;
                ui_raster_blend_rect(pixels, w, h, stride, sx0, ly0, sx1, ly0 + bw_i, r, g, b, a, opacity);
                ui_raster_blend_rect(pixels, w, h, stride, sx0, ly1 - bw_i, sx1, ly1, r, g, b, a, opacity);
            }
            if (rh > 2.0f * rad) {
                uint32_t sy0 = ly0 + rr, sy1 = ly1 - rr;
                ui_raster_blend_rect(pixels, w, h, stride, lx0, sy0, lx0 + bw_i, sy1, r, g, b, a, opacity);
                ui_raster_blend_rect(pixels, w, h, stride, lx1 - bw_i, sy0, lx1, sy1, r, g, b, a, opacity);
            }
            /* Four mirrored corners from one radial table. */
            for (dy = 0u; dy < rr; dy++) {
                for (dx = 0u; dx < rr; dx++) {
                    uint8_t cov = corner[dy * rr + dx];
                    if (cov == 0u) continue;
                    uint32_t xl = lx0 + dx, xr = lx1 - 1u - dx;
                    uint32_t yt = ly0 + dy, yb = ly1 - 1u - dy;
                    ui_blend_cov(pixels + (size_t)yt * stride + (size_t)xl * 4u, r, g, b, a, cov, opacity);
                    ui_blend_cov(pixels + (size_t)yt * stride + (size_t)xr * 4u, r, g, b, a, cov, opacity);
                    ui_blend_cov(pixels + (size_t)yb * stride + (size_t)xl * 4u, r, g, b, a, cov, opacity);
                    ui_blend_cov(pixels + (size_t)yb * stride + (size_t)xr * 4u, r, g, b, a, cov, opacity);
                }
            }
            return;
        }
    }
    float iw = rw - 2.0f * bw;
    float ih = rh - 2.0f * bw;
    if (iw < 0.0f) iw = 0.0f;
    if (ih < 0.0f) ih = 0.0f;
    float ir = radius - bw;
    if (ir < 0.0f) ir = 0.0f;
    float ix = rx + bw;
    float iy = ry + bw;

    uint32_t y = y0;
    for (; y < y1; y++) {
        uint8_t *row = pixels + (size_t)y * stride;
        float cy = (float)y + 0.5f;
        int inner_y = (iw > 0.0f && ih > 0.0f &&
                       cy >= iy + 1.0f && cy < iy + ih - 1.0f);
        float corner_m = ir + 1.0f;
        int near_top = cy < iy + corner_m;
        int near_bottom = cy > iy + ih - corner_m;
        uint32_t x = x0;
        for (; x < x1; x++) {
            float cx = (float)x + 0.5f;
            if (inner_y && cx >= ix + 1.0f && cx < ix + iw - 1.0f &&
                !((near_top || near_bottom) &&
                  ((cx < ix + corner_m) || (cx > ix + iw - corner_m)))) {
                continue;
            }
            uint8_t cov = ui_round_cov(x, y, rx, ry, rw, rh, radius);
            if (cov == 0u) continue;
            uint8_t ic = ui_round_cov(x, y, ix, iy, iw, ih, ir);
            if (cov <= ic) continue;
            cov = (uint8_t)(cov - ic);
            ui_blend_cov(row + (size_t)x * 4u, r, g, b, a, cov, opacity);
        }
    }
}

void ui_raster_copy(uint8_t *dst, uint32_t dw, uint32_t dh, uint32_t dstride,
                    const uint8_t *src, uint32_t sw, uint32_t sh,
                    uint32_t sstride, uint32_t sx, uint32_t sy, uint32_t cw,
                    uint32_t ch, uint32_t dx, uint32_t dy) {
    if (dst == NULL || src == NULL || cw == 0u || ch == 0u) return;
    if (dstride < dw * 4u || sstride < sw * 4u) return;
    if (sx + cw > sw || sy + ch > sh || dx + cw > dw || dy + ch > dh) return;
    uint32_t y = 0u;
    for (; y < ch; y++) {
        memmove(dst + (size_t)(dy + y) * dstride + (size_t)dx * 4u,
                src + (size_t)(sy + y) * sstride + (size_t)sx * 4u,
                (size_t)cw * 4u);
    }
}

/* P3.9 damage tiles: zero only one device rectangle. */
void ui_raster_clear_rect(uint8_t *pixels, uint32_t w, uint32_t h,
                          uint32_t stride, uint32_t x0, uint32_t y0,
                          uint32_t x1, uint32_t y1) {
    if (pixels == NULL || x0 >= x1 || y0 >= y1 || stride < w * 4u) return;
    if (x1 > w) x1 = w;
    if (y1 > h) y1 = h;
    uint32_t y = y0;
    for (; y < y1; y++) {
        memset(pixels + (size_t)y * stride + (size_t)x0 * 4u, 0,
               (size_t)(x1 - x0) * 4u);
    }
}

/* P3.9 scroll blit: move the overlap of [x0,x1)x[y0,y1) inside one buffer by
 * (dx,dy). Row order is chosen so a downward/rightward move never overwrites a
 * source row before it is read; memmove handles horizontal overlap. */
void ui_raster_blit_offset(uint8_t *pixels, uint32_t w, uint32_t h,
                           uint32_t stride, uint32_t x0, uint32_t y0,
                           uint32_t x1, uint32_t y1, int32_t dx, int32_t dy) {
    if (pixels == NULL || x0 >= x1 || y0 >= y1 || stride < w * 4u) return;
    if (x1 > w) x1 = w;
    if (y1 > h) y1 = h;
    int64_t ix0 = (int64_t)x0, ix1 = (int64_t)x1;
    int64_t iy0 = (int64_t)y0, iy1 = (int64_t)y1;
    /* Destination p reads source p-(dx,dy). Keep only destinations whose
     * source is still inside the region: p in region and p-(dx,dy) in region. */
    int64_t rx0 = ix0 > ix0 + (int64_t)dx ? ix0 : ix0 + (int64_t)dx;
    int64_t rx1 = ix1 < ix1 + (int64_t)dx ? ix1 : ix1 + (int64_t)dx;
    int64_t ry0 = iy0 > iy0 + (int64_t)dy ? iy0 : iy0 + (int64_t)dy;
    int64_t ry1 = iy1 < iy1 + (int64_t)dy ? iy1 : iy1 + (int64_t)dy;
    if (rx0 >= rx1 || ry0 >= ry1) return;
    int64_t y;
    if (dy > 0) {
        for (y = ry1 - 1; y >= ry0; y--) {
            uint8_t *dst = pixels + (size_t)y * stride + (size_t)rx0 * 4u;
            const uint8_t *src =
                pixels + (size_t)(y - dy) * stride + (size_t)(rx0 - dx) * 4u;
            memmove(dst, src, (size_t)(rx1 - rx0) * 4u);
        }
    } else if (dy < 0) {
        for (y = ry0; y < ry1; y++) {
            uint8_t *dst = pixels + (size_t)y * stride + (size_t)rx0 * 4u;
            const uint8_t *src =
                pixels + (size_t)(y - dy) * stride + (size_t)(rx0 - dx) * 4u;
            memmove(dst, src, (size_t)(rx1 - rx0) * 4u);
        }
    } else {
        for (y = ry0; y < ry1; y++) {
            uint8_t *dst = pixels + (size_t)y * stride + (size_t)rx0 * 4u;
            const uint8_t *src =
                pixels + (size_t)y * stride + (size_t)(rx0 - dx) * 4u;
            memmove(dst, src, (size_t)(rx1 - rx0) * 4u);
        }
    }
}

/* P3.9 present: convert only device rects from RGBA8 to Cairo's BGRA8. */
uint64_t ui_raster_to_bgra(uint8_t *dst, uint32_t dstride, const uint8_t *src,
                           uint32_t sw, uint32_t sh, uint32_t sstride,
                           uint32_t x0, uint32_t y0, uint32_t x1, uint32_t y1) {
    if (dst == NULL || src == NULL || x0 >= x1 || y0 >= y1) return 0u;
    if (x1 > sw) x1 = sw;
    if (y1 > sh) y1 = sh;
    if (sstride < sw * 4u || dstride < sw * 4u) return 0u;
    uint32_t y = y0;
    uint64_t count = 0u;
    for (; y < y1; y++) {
        const uint8_t *srow = src + (size_t)y * sstride + (size_t)x0 * 4u;
        uint8_t *drow = dst + (size_t)y * dstride + (size_t)x0 * 4u;
        uint32_t x = x0;
        for (; x < x1; x++) {
            drow[0] = srow[2];
            drow[1] = srow[1];
            drow[2] = srow[0];
            drow[3] = srow[3];
            srow += 4u;
            drow += 4u;
            count++;
        }
    }
    return count;
}
