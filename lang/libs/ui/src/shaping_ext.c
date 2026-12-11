/* P2.6 runtime-only HarfBuzz/FriBidi bridge. No third-party headers or link
 * dependency; libraries are resolved with dlopen at runtime. */
#include <dlfcn.h>
#include <stdint.h>
#include <stddef.h>
#include <string.h>

typedef struct hb_blob_t hb_blob_t;
typedef struct hb_face_t hb_face_t;
typedef struct hb_font_t hb_font_t;
typedef struct hb_buffer_t hb_buffer_t;
typedef struct { uint32_t codepoint, mask, cluster, var1, var2; } hb_glyph_info_t;
typedef struct { int32_t x_advance, y_advance, x_offset, y_offset; uint32_t var; } hb_glyph_position_t;
typedef struct { uint32_t tag, value, start, end; } hb_feature_t;

static void *g_hb;
static void *g_fb;
static int g_hb_tried, g_fb_tried;
static int g_hb_forced_unavailable;
static hb_blob_t *(*p_blob_create)(const char*, unsigned int, int, void*, void*);
static hb_face_t *(*p_face_create)(hb_blob_t*, unsigned int);
static hb_font_t *(*p_font_create)(hb_face_t*);
static void (*p_font_set_scale)(hb_font_t*, int, int);
static hb_buffer_t *(*p_buffer_create)(void);
static void (*p_buffer_destroy)(hb_buffer_t*);
static void (*p_buffer_add_codepoints)(hb_buffer_t*, const uint32_t*, int, unsigned int, int);
static void (*p_buffer_guess_segment_properties)(hb_buffer_t*);
static void (*p_buffer_set_direction)(hb_buffer_t*, int);
static void (*p_buffer_set_script)(hb_buffer_t*, uint32_t);
static int (*p_shape)(hb_font_t*, hb_buffer_t*, const hb_feature_t*, unsigned int);
static unsigned int (*p_buffer_get_length)(hb_buffer_t*);
static hb_glyph_info_t *(*p_buffer_get_glyph_infos)(hb_buffer_t*, unsigned int*);
static hb_glyph_position_t *(*p_buffer_get_glyph_positions)(hb_buffer_t*, unsigned int*);
static void (*p_blob_destroy)(hb_blob_t*);
static void (*p_face_destroy)(hb_face_t*);
static void (*p_font_destroy)(hb_font_t*);

static int hb_load(void) {
    if (g_hb_tried) return g_hb != NULL;
    g_hb_tried = 1;
    g_hb = dlopen("libharfbuzz.so.0", RTLD_LAZY);
    if (!g_hb) return 0;
#define HB_FN(name, var) do { *(void**)(&var) = dlsym(g_hb, name); if (!var) { dlclose(g_hb); g_hb = NULL; return 0; } } while (0)
    HB_FN("hb_blob_create", p_blob_create);
    HB_FN("hb_face_create", p_face_create);
    HB_FN("hb_font_create", p_font_create);
    HB_FN("hb_font_set_scale", p_font_set_scale);
    HB_FN("hb_buffer_create", p_buffer_create);
    HB_FN("hb_buffer_destroy", p_buffer_destroy);
    HB_FN("hb_buffer_add_codepoints", p_buffer_add_codepoints);
    HB_FN("hb_buffer_guess_segment_properties", p_buffer_guess_segment_properties);
    HB_FN("hb_buffer_set_direction", p_buffer_set_direction);
    HB_FN("hb_buffer_set_script", p_buffer_set_script);
    HB_FN("hb_shape", p_shape);
    HB_FN("hb_buffer_get_length", p_buffer_get_length);
    HB_FN("hb_buffer_get_glyph_infos", p_buffer_get_glyph_infos);
    HB_FN("hb_buffer_get_glyph_positions", p_buffer_get_glyph_positions);
    HB_FN("hb_blob_destroy", p_blob_destroy);
    HB_FN("hb_face_destroy", p_face_destroy);
    HB_FN("hb_font_destroy", p_font_destroy);
#undef HB_FN
    return 1;
}

int ui_hb_available(void) { return g_hb_forced_unavailable ? 0 : hb_load(); }

/* Test-only switch used by the P2.5d Auto fallback test. It does not unload
 * the library; callers must reset it to 0. */
void ui_hb_test_force_unavailable(int on) { g_hb_forced_unavailable = on ? 1 : 0; }

int ui_hb_shape(const uint8_t *font_data, unsigned int font_len, unsigned int face_index,
                const uint32_t *cps, unsigned int count, int scale_q, int direction,
                uint32_t script, uint32_t feature_bits,
                uint32_t *gids, int32_t *adv, int32_t *dx, int32_t *dy,
                uint32_t *clusters, unsigned int *out_count) {
    if (!hb_load() || !font_data || !cps || !gids || !adv || !dx || !dy || !clusters || !out_count) return 1;
    hb_blob_t *blob = p_blob_create((const char*)font_data, font_len, 1, NULL, NULL); /* READONLY */
    if (!blob) return 2;
    hb_face_t *face = p_face_create(blob, face_index);
    if (!face) { p_blob_destroy(blob); return 3; }
    hb_font_t *font = p_font_create(face);
    if (!font) { p_face_destroy(face); p_blob_destroy(blob); return 4; }
    p_font_set_scale(font, scale_q, scale_q);
    hb_buffer_t *buf = p_buffer_create();
    if (!buf) { p_font_destroy(font); p_face_destroy(face); p_blob_destroy(blob); return 5; }
    p_buffer_add_codepoints(buf, cps, (int)count, 0, (int)count);
    if (direction == 4 || direction == 5) p_buffer_set_direction(buf, direction);
    else p_buffer_guess_segment_properties(buf);
    if (script != 0u) p_buffer_set_script(buf, script);
    hb_feature_t feats[4]; unsigned int nf = 0;
    if (feature_bits & 1u) { feats[nf].tag=0x6C696761u; feats[nf].value=1u; feats[nf].start=0u; feats[nf].end=0xFFFFFFFFu; nf++; }
    if (feature_bits & 2u) { feats[nf].tag=0x746E756Du; feats[nf].value=1u; feats[nf].start=0u; feats[nf].end=0xFFFFFFFFu; nf++; }
    if (feature_bits & 4u) { feats[nf].tag=0x7A65726Fu; feats[nf].value=1u; feats[nf].start=0u; feats[nf].end=0xFFFFFFFFu; nf++; }
    if (feature_bits & 8u) { feats[nf].tag=0x73733031u; feats[nf].value=1u; feats[nf].start=0u; feats[nf].end=0xFFFFFFFFu; nf++; }
    if (!p_shape(font, buf, nf ? feats : NULL, nf)) {
        p_buffer_destroy(buf); p_font_destroy(font); p_face_destroy(face); p_blob_destroy(blob); return 6;
    }
    unsigned int n = p_buffer_get_length(buf);
    unsigned int len=0; hb_glyph_info_t *info=p_buffer_get_glyph_infos(buf,&len);
    hb_glyph_position_t *pos=p_buffer_get_glyph_positions(buf,&len);
    if (!info || !pos) { p_buffer_destroy(buf); p_font_destroy(font); p_face_destroy(face); p_blob_destroy(blob); return 7; }
    if (n > *out_count) n = *out_count;
    for (unsigned int i=0u;i<n;i++) {
        gids[i]=info[i].codepoint; clusters[i]=info[i].cluster;
        adv[i]=pos[i].x_advance; dx[i]=pos[i].x_offset; dy[i]=pos[i].y_offset;
    }
    *out_count=n;
    p_buffer_destroy(buf); p_font_destroy(font); p_face_destroy(face); p_blob_destroy(blob);
    return 0;
}

typedef uint32_t FbChar; typedef int32_t FbIndex; typedef int32_t FbPar; typedef uint8_t FbLevel;
static int (*p_fb_log2vis)(const FbChar*, FbIndex, FbPar*, FbChar*, FbIndex*, FbIndex*, FbLevel*);
int ui_ext_fribidi_available(void) {
    if (g_fb_tried) return g_fb != NULL;
    g_fb_tried=1; g_fb=dlopen("libfribidi.so.0", RTLD_LAZY);
    if (!g_fb) return 0;
    *(void**)(&p_fb_log2vis)=dlsym(g_fb,"fribidi_log2vis");
    if (!p_fb_log2vis) { dlclose(g_fb); g_fb=NULL; return 0; }
    return 1;
}
int ui_ext_fribidi_reorder(const uint32_t *cps, unsigned int count, int base_dir,
                       uint32_t *visual, int32_t *l2v, int32_t *v2l, uint8_t *levels) {
    if (!ui_ext_fribidi_available() || !cps || !visual || !l2v || !v2l || !levels) return 1;
    FbPar p = (base_dir == 1) ? 1 : 0;
    int r=p_fb_log2vis((const FbChar*)cps,(FbIndex)count,&p,(FbChar*)visual,(FbIndex*)l2v,(FbIndex*)v2l,(FbLevel*)levels);
    return r ? 0 : 2;
}
