/*
 * P6.7 GTK3 cairo comparison adapter.
 *
 * This is a real GTK3/cairo render probe, not a mock: it realises a
 * GtkOffscreenWindow + GtkDrawingArea, draws the same scenario contract into a
 * cairo image surface every frame, and records wall-clock draw times. It does
 * not include a compositor present or a real window manager.
 *
 * Build:  make -C bench/ui-compare/adapters/gtk
 * Run:    xvfb-run -a ./build/ui_compare_gtk --scenario static-1k ...
 */
#include <cairo/cairo.h>
#include <gtk/gtk.h>
#include <math.h>
#include <pango/pangocairo.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

typedef enum { SCENE_STATIC = 0, SCENE_LIST, SCENE_CHART, SCENE_CHAT } SceneKind;

typedef struct {
    SceneKind kind;
    int width;
    int height;
    int nodes;
    double row_height;
    int font_px;
    bool text;
    double velocity;
    int frames;
    int warmup;
    unsigned seed;
    double offset_y;
    long long frame_index;
} Scene;

static Scene g_scene;
static const char *g_scenario = "static-1k";

static double monotonic_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000.0 + ts.tv_nsec / 1000000.0;
}

static long long rss_kb(void) {
    FILE *f = fopen("/proc/self/status", "r");
    char line[256];
    long long kb = -1;
    if (!f) return -1;
    while (fgets(line, sizeof(line), f)) {
        if (strncmp(line, "VmRSS:", 6) == 0) {
            sscanf(line + 6, "%lld", &kb);
            break;
        }
    }
    fclose(f);
    return kb;
}

static void rounded_rect(cairo_t *cr, double x, double y, double w, double h, double r) {
    double pi = 3.14159265358979323846;
    cairo_new_sub_path(cr);
    cairo_arc(cr, x + w - r, y + r, r, -pi / 2, 0);
    cairo_arc(cr, x + w - r, y + h - r, r, 0, pi / 2);
    cairo_arc(cr, x + r, y + h - r, r, pi / 2, pi);
    cairo_arc(cr, x + r, y + r, r, pi, 3 * pi / 2);
    cairo_close_path(cr);
}

static void set_color(cairo_t *cr, int which) {
    switch (which % 4) {
        case 0: cairo_set_source_rgb(cr, 0.16, 0.17, 0.20); break;
        case 1: cairo_set_source_rgb(cr, 0.12, 0.13, 0.15); break;
        case 2: cairo_set_source_rgb(cr, 0.14, 0.25, 0.44); break;
        default: cairo_set_source_rgb(cr, 0.10, 0.10, 0.12); break;
    }
}

static void draw_text(cairo_t *cr, const char *text, double x, double y, double px, bool bold) {
    PangoLayout *layout = pango_cairo_create_layout(cr);
    PangoFontDescription *desc = pango_font_description_new();
    pango_font_description_set_family(desc, "Sans");
    pango_font_description_set_absolute_size(desc, px * PANGO_SCALE);
    pango_font_description_set_weight(desc, bold ? PANGO_WEIGHT_BOLD : PANGO_WEIGHT_NORMAL);
    pango_layout_set_font_description(layout, desc);
    pango_layout_set_text(layout, text, -1);
    cairo_set_source_rgb(cr, 0.88, 0.89, 0.92);
    cairo_move_to(cr, x, y);
    pango_cairo_show_layout(cr, layout);
    pango_font_description_free(desc);
    g_object_unref(layout);
}

static void draw_scene(cairo_t *cr, Scene *s) {
    const double W = s->width;
    const double H = s->height;
    cairo_set_source_rgb(cr, 0.055, 0.058, 0.070);
    cairo_paint(cr);
    cairo_set_line_width(cr, 1.0);

    if (s->kind == SCENE_STATIC) {
        const double pad = 16.0, gap = 4.0, cw = 48.0, ch = 24.0;
        double x = pad, y = pad;
        for (int i = 0; i < s->nodes; i++) {
            if (x + cw > W - pad) { x = pad; y += ch + gap; }
            set_color(cr, i);
            rounded_rect(cr, x, y, cw, ch, 4.0);
            cairo_fill_preserve(cr);
            cairo_set_source_rgb(cr, 0.28, 0.30, 0.36);
            cairo_stroke(cr);
            x += cw + gap;
        }
        return;
    }

    if (s->kind == SCENE_LIST) {
        const double pad = 16.0, header = 32.0, row_h = s->row_height > 0 ? s->row_height : 28.0;
        const double viewport = H - 96.0 < 120.0 ? 120.0 : H - 96.0;
        const double top = pad + header + 8.0;
        cairo_set_source_rgb(cr, 0.10, 0.11, 0.14);
        cairo_rectangle(cr, pad, pad, W - 2 * pad, header);
        cairo_fill(cr);
        draw_text(cr, "Release            Service     Status     Latency", pad + 8, pad + 7, 13, true);
        cairo_save(cr);
        cairo_rectangle(cr, pad, top, W - 2 * pad, viewport);
        cairo_clip(cr);
        int start = (int)floor(s->offset_y / row_h) - 4;
        if (start < 0) start = 0;
        int end = start + (int)ceil(viewport / row_h) + 8;
        if (end > s->nodes) end = s->nodes;
        char a[64], b[64];
        for (int i = start; i < end; i++) {
            double y = top + i * row_h - s->offset_y;
            cairo_set_source_rgb(cr, (i & 1) ? 0.09 : 0.11, (i & 1) ? 0.10 : 0.12, (i & 1) ? 0.13 : 0.15);
            cairo_rectangle(cr, pad, y, W - 2 * pad, row_h);
            cairo_fill(cr);
            snprintf(a, sizeof(a), "v2026.12.%d", i);
            snprintf(b, sizeof(b), "%d ms", 42 + (i % 17));
            draw_text(cr, a, pad + 8, y + 5, 13, false);
            draw_text(cr, "api", pad + 268, y + 5, 13, false);
            draw_text(cr, "Healthy", pad + 468, y + 5, 13, false);
            draw_text(cr, b, pad + 648, y + 5, 13, false);
        }
        cairo_restore(cr);
        return;
    }

    if (s->kind == SCENE_CHART) {
        const double pad = 16.0;
        draw_text(cr, "Chart", pad, pad, 24, true);
        double x0 = pad + 48, y0 = 64, x1 = W - pad - 16, y1 = H - pad - 32;
        cairo_set_source_rgb(cr, 0.18, 0.20, 0.25);
        cairo_rectangle(cr, x0, y0, x1 - x0, y1 - y0);
        cairo_stroke(cr);
        cairo_set_source_rgb(cr, 0.25, 0.55, 0.95);
        for (int i = 0; i < s->nodes; i++) {
            double px = (double)i / (double)(s->nodes > 1 ? s->nodes - 1 : 1);
            double py = (50.0 + (double)((i * 13) % 97) + (double)(i % 7) * 3.0) / 160.0;
            double x = x0 + px * (x1 - x0);
            double y = y1 - py * (y1 - y0);
            if (i == 0) cairo_move_to(cr, x, y); else cairo_line_to(cr, x, y);
        }
        cairo_stroke(cr);
        draw_text(cr, "0", x0 - 18, y1 - 8, 13, false);
        draw_text(cr, "9999", x1 - 34, y1 + 8, 13, false);
        draw_text(cr, "160", 4, y0 - 6, 13, false);
        return;
    }

    /* chat */
    const double pad = 16.0, gap = 16.0, extent = 76.0, body = 72.0;
    const double viewport = H - 150.0 < 120.0 ? 120.0 : H - 150.0;
    const double top = pad + 34.0 + gap;
    draw_text(cr, "Messages", pad, pad, 24, true);
    cairo_save(cr);
    cairo_rectangle(cr, pad, top, W - 2 * pad, viewport);
    cairo_clip(cr);
    int start = (int)floor(s->offset_y / extent) - 4;
    if (start < 0) start = 0;
    int end = start + (int)ceil(viewport / extent) + 8;
    if (end > s->nodes) end = s->nodes;
    static const char *names[] = {"Ada", "Grace", "Linus", "Margaret", "Alan", "Barbara"};
    for (int i = start; i < end; i++) {
        double y = top + i * extent - s->offset_y;
        cairo_set_source_rgb(cr, 0.10, 0.11, 0.14);
        rounded_rect(cr, pad, y, W - 2 * pad, body, 8);
        cairo_fill(cr);
        cairo_set_source_rgb(cr, 0.22, 0.45, 0.85);
        cairo_arc(cr, pad + 32, y + 36, 16, 0, 2 * 3.14159265358979323846);
        cairo_fill(cr);
        draw_text(cr, names[i % 6], pad + 60, y + 8, 14, true);
        draw_text(cr, "Deterministic virtualized message body for the chat benchmark scene.", pad + 60, y + 32, 14, false);
    }
    cairo_restore(cr);
    (void)gap;
}

static gboolean on_draw(GtkWidget *widget, cairo_t *cr, gpointer data) {
    (void)widget;
    Scene *s = (Scene *)data;
    draw_scene(cr, s);
    return TRUE;
}

static int cmp_double(const void *a, const void *b) {
    double x = *(const double *)a, y = *(const double *)b;
    return (x > y) - (x < y);
}

static double pct(double *values, int n, double p) {
    int rank = (int)((p / 100.0) * n + 0.999999999);
    if (rank < 1) rank = 1;
    if (rank > n) rank = n;
    return values[rank - 1];
}

static void parse_args(int argc, char **argv, Scene *s, const char **out) {
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--scenario") && i + 1 < argc) g_scenario = argv[++i];
        else if (!strcmp(argv[i], "--width") && i + 1 < argc) s->width = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--height") && i + 1 < argc) s->height = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--nodes") && i + 1 < argc) s->nodes = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--row-height") && i + 1 < argc) s->row_height = atof(argv[++i]);
        else if (!strcmp(argv[i], "--font-px") && i + 1 < argc) s->font_px = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--text") && i + 1 < argc) s->text = atoi(argv[++i]) != 0;
        else if (!strcmp(argv[i], "--velocity") && i + 1 < argc) s->velocity = atof(argv[++i]);
        else if (!strcmp(argv[i], "--frames") && i + 1 < argc) s->frames = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--warmup") && i + 1 < argc) s->warmup = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--seed") && i + 1 < argc) s->seed = (unsigned)atoi(argv[++i]);
        else if (!strcmp(argv[i], "--out") && i + 1 < argc) *out = argv[++i];
    }
    if (!strcmp(g_scenario, "list-100k")) s->kind = SCENE_LIST;
    else if (!strcmp(g_scenario, "chart-10k")) s->kind = SCENE_CHART;
    else if (!strcmp(g_scenario, "chat-10k")) s->kind = SCENE_CHAT;
    else s->kind = SCENE_STATIC;
}

int main(int argc, char **argv) {
    double t0 = monotonic_ms();
    Scene s = {.kind = SCENE_STATIC, .width = 1920, .height = 1080, .nodes = 1000,
               .row_height = 0, .font_px = 0, .text = false, .velocity = 0,
               .frames = 20, .warmup = 5, .seed = 1, .offset_y = 0, .frame_index = 0};
    const char *out = NULL;
    parse_args(argc, argv, &s, &out);
    if (!out) {
        fprintf(stderr, "ui_compare_gtk: --out is required\n");
        return 2;
    }

    gtk_init(&argc, &argv);
    GtkWidget *win = gtk_offscreen_window_new();
    GtkWidget *area = gtk_drawing_area_new();
    gtk_widget_set_size_request(area, s.width, s.height);
    gtk_container_add(GTK_CONTAINER(win), area);
    g_signal_connect(area, "draw", G_CALLBACK(on_draw), &s);
    gtk_widget_show_all(win);
    while (gtk_events_pending()) gtk_main_iteration();

    cairo_surface_t *surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, s.width, s.height);
    cairo_t *cr = cairo_create(surface);

    double *samples = calloc((size_t)s.frames, sizeof(double));
    if (!samples) return 2;
    int measured = 0;
    double startup_ms = -1;
    for (int f = 0; f < s.warmup + s.frames; f++) {
        if (s.velocity != 0.0) {
            s.offset_y -= s.velocity * 0.016;
            if (s.offset_y < 0) s.offset_y = 0;
        }
        double t = monotonic_ms();
        gtk_widget_draw(area, cr);
        cairo_surface_flush(surface);
        double dt = (monotonic_ms() - t) * 1000.0;
        if (f == 0) startup_ms = monotonic_ms() - t0;
        if (f >= s.warmup) {
            samples[measured++] = dt;
        }
        s.frame_index++;
        while (gtk_events_pending()) gtk_main_iteration();
    }

    qsort(samples, (size_t)measured, sizeof(double), cmp_double);
    double sum = 0;
    for (int i = 0; i < measured; i++) sum += samples[i];
    double mean = measured ? sum / measured : 0;
    long long rss = rss_kb();
    char rss_buf[32];
    if (rss >= 0) snprintf(rss_buf, sizeof(rss_buf), "%lld", rss);
    else snprintf(rss_buf, sizeof(rss_buf), "null");

    FILE *f = fopen(out, "w");
    if (!f) { perror("ui_compare_gtk: fopen"); return 2; }
    fprintf(f,
            "{\n"
            "  \"schema\": 1,\n"
            "  \"toolkit\": \"gtk\",\n"
            "  \"toolkit_version\": \"GTK %d.%d.%d\",\n"
            "  \"scenario\": \"%s\",\n"
            "  \"status\": \"ok\",\n"
            "  \"warmup_frames\": %d,\n"
            "  \"frames\": %d,\n"
            "  \"samples_us\": [",
            gtk_get_major_version(), gtk_get_minor_version(), gtk_get_micro_version(),
            g_scenario, s.warmup, measured);
    for (int i = 0; i < measured; i++) fprintf(f, "%s%.3f", i ? "," : "", samples[i]);
    fprintf(f,
            "],\n"
            "  \"frame_us\": {\"samples\": %d, \"p50\": %.3f, \"p95\": %.3f, \"p99\": %.3f, \"max\": %.3f, \"mean\": %.3f},\n"
            "  \"startup_ms\": %.3f,\n"
            "  \"rss_kb\": %s,\n"
            "  \"binary_bytes\": null,\n"
            "  \"notes\": [\"GTK3 offscreen window + GtkDrawingArea drawn into a cairo image surface; no compositor present\"],\n"
            "  \"deviations\": [\"cards/rows/chart are cairo primitives rather than 1000/100000 retained GTK widgets\", \"text uses the host Sans/Pango font, not the Chemical pinned test font\"]\n"
            "}\n",
            measured, pct(samples, measured, 50), pct(samples, measured, 95),
            pct(samples, measured, 99), samples[measured - 1], mean, startup_ms,
            rss_buf);
    fclose(f);
    cairo_destroy(cr);
    cairo_surface_destroy(surface);
    free(samples);
    (void)s.text;
    (void)s.font_px;
    (void)s.seed;
    return 0;
}
