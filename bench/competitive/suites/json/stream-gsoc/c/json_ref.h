/* Independent C reference driver support for the A1.20 JSON suite.
 *
 * NOT a Blood/yyjson/simdjson rival and NOT a performance claim: this is a
 * small self-contained recursive-descent JSON parser/serializer used only as
 * a parity/smoke reference.  Generated fixture.h supplies FIXTURE/FIXTURE_LEN.
 */
#ifndef JSON_BENCH_COMMON_H
#define JSON_BENCH_COMMON_H

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "fixture.h"

#define FNV64_OFFSET 1469598103934665603ULL
#define FNV64_PRIME  1099511628211ULL

typedef enum { J_NULL, J_BOOL, J_NUM, J_STR, J_ARR, J_OBJ } JKind;

typedef struct JVal JVal;
typedef struct {
    char *key;
    size_t klen;
    JVal *val;
} JMember;

struct JVal {
    JKind kind;
    union {
        int b;
        struct { char *ptr; size_t len; } str;
        struct { JVal **items; size_t len, cap; } arr;
        struct { JMember *items; size_t len, cap; } obj;
    } u;
};

static void *xmalloc(size_t n) {
    void *p = malloc(n ? n : 1);
    if (!p) { fputs("oom\n", stderr); exit(70); }
    return p;
}

static void *xrealloc(void *p, size_t n) {
    void *q = realloc(p, n ? n : 1);
    if (!q) { fputs("oom\n", stderr); exit(70); }
    return q;
}

/* ------------------------------------------------------------------------- */
/* Stream transcript state                                                   */
/* ------------------------------------------------------------------------- */
typedef struct {
    uint64_t h;
    uint64_t nbytes;
    uint64_t events;
} StreamState;

static void ss_feed(StreamState *ss, unsigned char b) {
    ss->h ^= (uint64_t)b;
    ss->h *= FNV64_PRIME;
    ss->nbytes++;
}

static void ss_feed_u64le(StreamState *ss, uint64_t v) {
    for (int shift = 0; shift < 64; shift += 8) {
        ss_feed(ss, (unsigned char)((v >> shift) & 0xFFu));
    }
}

static void ss_tag(StreamState *ss, char tag) {
    ss->events++;
    ss_feed(ss, (unsigned char)tag);
}

static void ss_payload(StreamState *ss, char tag, const char *data, size_t len) {
    ss->events++;
    ss_feed(ss, (unsigned char)tag);
    ss_feed_u64le(ss, (uint64_t)len);
    for (size_t i = 0; i < len; i++) {
        ss_feed(ss, (unsigned char)data[i]);
    }
}

/* ------------------------------------------------------------------------- */
/* Byte buffer for canonical output                                          */
/* ------------------------------------------------------------------------- */
typedef struct {
    char *data;
    size_t len;
    size_t cap;
} ByteBuf;

static void bb_init(ByteBuf *b) {
    b->cap = 256;
    b->len = 0;
    b->data = (char *)xmalloc(b->cap);
}

static void bb_reserve(ByteBuf *b, size_t extra) {
    if (b->len + extra <= b->cap) return;
    while (b->len + extra > b->cap) b->cap *= 2;
    b->data = (char *)xrealloc(b->data, b->cap);
}

static void bb_putc(ByteBuf *b, char c) {
    bb_reserve(b, 1);
    b->data[b->len++] = c;
}

static void bb_put(ByteBuf *b, const char *s, size_t n) {
    bb_reserve(b, n);
    memcpy(b->data + b->len, s, n);
    b->len += n;
}

static void bb_puts(ByteBuf *b, const char *s) {
    bb_put(b, s, strlen(s));
}

static void bb_put_u64(ByteBuf *b, uint64_t v) {
    char tmp[32];
    size_t n = 0;
    if (v == 0) { bb_putc(b, '0'); return; }
    while (v > 0) {
        tmp[n++] = (char)('0' + (int)(v % 10));
        v /= 10;
    }
    while (n > 0) bb_putc(b, tmp[--n]);
}

static void bb_put_i64(ByteBuf *b, int64_t v) {
    if (v < 0) {
        bb_putc(b, '-');
        uint64_t mag = (uint64_t)0 - (uint64_t)v;
        bb_put_u64(b, mag);
    } else {
        bb_put_u64(b, (uint64_t)v);
    }
}

static void bb_put_hex16(ByteBuf *b, uint64_t v) {
    static const char hex[] = "0123456789abcdef";
    for (int shift = 60; shift >= 0; shift -= 4) {
        bb_putc(b, hex[(v >> shift) & 15u]);
    }
}

/* ------------------------------------------------------------------------- */
/* Parser                                                                    */
/* ------------------------------------------------------------------------- */
typedef struct {
    const char *s;
    size_t len;
    size_t pos;
    int depth;
    int ok;
    StreamState *stream; /* non-NULL => stream mode (no AST built) */
} Parser;

static void parser_init(Parser *p, const char *s, size_t len, StreamState *stream) {
    p->s = s;
    p->len = len;
    p->pos = 0;
    p->depth = 0;
    p->ok = 1;
    p->stream = stream;
}

static int p_at_end(Parser *p) { return p->pos >= p->len; }
static char p_cur(Parser *p) { return p_at_end(p) ? '\0' : p->s[p->pos]; }

static void p_skip_ws(Parser *p) {
    while (p->pos < p->len) {
        char c = p->s[p->pos];
        if (c == ' ' || c == '\n' || c == '\r' || c == '\t') p->pos++;
        else break;
    }
}

static int is_digit_ch(char c) { return c >= '0' && c <= '9'; }

static int hex_val_ch(char c, unsigned *out) {
    if (c >= '0' && c <= '9') { *out = (unsigned)(c - '0'); return 1; }
    if (c >= 'a' && c <= 'f') { *out = (unsigned)(c - 'a' + 10); return 1; }
    if (c >= 'A' && c <= 'F') { *out = (unsigned)(c - 'A' + 10); return 1; }
    return 0;
}

static void buf_put_utf8(char **buf, size_t *len, size_t *cap, unsigned cp) {
    if (*len + 4 > *cap) {
        *cap *= 2;
        *buf = (char *)xrealloc(*buf, *cap);
    }
    if (cp <= 0x7Fu) {
        (*buf)[(*len)++] = (char)cp;
    } else if (cp <= 0x7FFu) {
        (*buf)[(*len)++] = (char)(0xC0u | (cp >> 6));
        (*buf)[(*len)++] = (char)(0x80u | (cp & 0x3Fu));
    } else if (cp <= 0xFFFFu) {
        (*buf)[(*len)++] = (char)(0xE0u | (cp >> 12));
        (*buf)[(*len)++] = (char)(0x80u | ((cp >> 6) & 0x3Fu));
        (*buf)[(*len)++] = (char)(0x80u | (cp & 0x3Fu));
    } else {
        (*buf)[(*len)++] = (char)(0xF0u | (cp >> 18));
        (*buf)[(*len)++] = (char)(0x80u | ((cp >> 12) & 0x3Fu));
        (*buf)[(*len)++] = (char)(0x80u | ((cp >> 6) & 0x3Fu));
        (*buf)[(*len)++] = (char)(0x80u | (cp & 0x3Fu));
    }
}

/* Parse a JSON string starting at p->pos (must be '"').  Returns malloc'd
 * decoded bytes (NUL-terminated) and length. */
static char *parse_string_bytes(Parser *p, size_t *out_len) {
    if (p_at_end(p) || p->s[p->pos] != '"') { p->ok = 0; return NULL; }
    p->pos++;
    size_t cap = 64, len = 0;
    char *out = (char *)xmalloc(cap);
    while (!p_at_end(p)) {
        unsigned char c = (unsigned char)p->s[p->pos];
        if (c == '"') {
            p->pos++;
            if (len >= cap) {
                cap = len + 1;
                out = (char *)xrealloc(out, cap);
            }
            out[len] = '\0';
            *out_len = len;
            return out;
        }
        if (c <= 0x1Fu) { p->ok = 0; free(out); return NULL; }
        if (c == '\\') {
            p->pos++;
            if (p_at_end(p)) { p->ok = 0; free(out); return NULL; }
            char e = p->s[p->pos++];
            char simple = 0;
            if (e == '"') simple = '"';
            else if (e == '\\') simple = '\\';
            else if (e == '/') simple = '/';
            else if (e == 'b') simple = '\b';
            else if (e == 'f') simple = '\f';
            else if (e == 'n') simple = '\n';
            else if (e == 'r') simple = '\r';
            else if (e == 't') simple = '\t';
            if (simple) {
                if (len + 1 >= cap) { cap *= 2; out = (char *)xrealloc(out, cap); }
                out[len++] = simple;
            } else if (e == 'u') {
                if (p->pos + 4 > p->len) { p->ok = 0; free(out); return NULL; }
                unsigned code = 0;
                for (int k = 0; k < 4; k++) {
                    unsigned hv;
                    if (!hex_val_ch(p->s[p->pos + (size_t)k], &hv)) {
                        p->ok = 0; free(out); return NULL;
                    }
                    code = (code << 4) | hv;
                }
                p->pos += 4;
                if (code >= 0xD800u && code <= 0xDBFFu) {
                    if (p->pos + 6 > p->len || p->s[p->pos] != '\\' || p->s[p->pos + 1] != 'u') {
                        p->ok = 0; free(out); return NULL;
                    }
                    p->pos += 2;
                    unsigned lo = 0;
                    for (int k = 0; k < 4; k++) {
                        unsigned hv;
                        if (!hex_val_ch(p->s[p->pos + (size_t)k], &hv)) {
                            p->ok = 0; free(out); return NULL;
                        }
                        lo = (lo << 4) | hv;
                    }
                    p->pos += 4;
                    if (lo < 0xDC00u || lo > 0xDFFFu) { p->ok = 0; free(out); return NULL; }
                    unsigned full = 0x10000u + (((code - 0xD800u) << 10) | (lo - 0xDC00u));
                    buf_put_utf8(&out, &len, &cap, full);
                } else if (code >= 0xDC00u && code <= 0xDFFFu) {
                    p->ok = 0; free(out); return NULL;
                } else {
                    buf_put_utf8(&out, &len, &cap, code);
                }
            } else {
                p->ok = 0; free(out); return NULL;
            }
        } else {
            if (len + 1 >= cap) { cap *= 2; out = (char *)xrealloc(out, cap); }
            out[len++] = (char)c;
            p->pos++;
        }
    }
    p->ok = 0;
    free(out);
    return NULL;
}

static JVal *parse_value(Parser *p, int build);

static JVal *jval_new(JKind kind) {
    JVal *v = (JVal *)xmalloc(sizeof(JVal));
    memset(v, 0, sizeof(*v));
    v->kind = kind;
    return v;
}

static void arr_push(JVal *arr, JVal *item) {
    if (arr->u.arr.len == arr->u.arr.cap) {
        arr->u.arr.cap = arr->u.arr.cap ? arr->u.arr.cap * 2 : 8;
        arr->u.arr.items = (JVal **)xrealloc(arr->u.arr.items, arr->u.arr.cap * sizeof(JVal *));
    }
    arr->u.arr.items[arr->u.arr.len++] = item;
}

static void obj_push(JVal *obj, char *key, size_t klen, JVal *val) {
    if (obj->u.obj.len == obj->u.obj.cap) {
        obj->u.obj.cap = obj->u.obj.cap ? obj->u.obj.cap * 2 : 8;
        obj->u.obj.items = (JMember *)xrealloc(obj->u.obj.items, obj->u.obj.cap * sizeof(JMember));
    }
    obj->u.obj.items[obj->u.obj.len].key = key;
    obj->u.obj.items[obj->u.obj.len].klen = klen;
    obj->u.obj.items[obj->u.obj.len].val = val;
    obj->u.obj.len++;
}

static JVal *parse_number(Parser *p, int build) {
    size_t start = p->pos;
    if (!p_at_end(p) && p->s[p->pos] == '-') p->pos++;
    if (p_at_end(p)) { p->ok = 0; return NULL; }
    if (p->s[p->pos] == '0') {
        p->pos++;
        if (!p_at_end(p) && is_digit_ch(p->s[p->pos])) { p->ok = 0; return NULL; }
    } else {
        if (!is_digit_ch(p->s[p->pos])) { p->ok = 0; return NULL; }
        while (!p_at_end(p) && is_digit_ch(p->s[p->pos])) p->pos++;
    }
    if (!p_at_end(p) && p->s[p->pos] == '.') {
        p->pos++;
        if (p_at_end(p) || !is_digit_ch(p->s[p->pos])) { p->ok = 0; return NULL; }
        while (!p_at_end(p) && is_digit_ch(p->s[p->pos])) p->pos++;
    }
    if (!p_at_end(p) && (p->s[p->pos] == 'e' || p->s[p->pos] == 'E')) {
        p->pos++;
        if (!p_at_end(p) && (p->s[p->pos] == '+' || p->s[p->pos] == '-')) p->pos++;
        if (p_at_end(p) || !is_digit_ch(p->s[p->pos])) { p->ok = 0; return NULL; }
        while (!p_at_end(p) && is_digit_ch(p->s[p->pos])) p->pos++;
    }
    size_t n = p->pos - start;
    if (p->stream) {
        ss_payload(p->stream, 'D', p->s + start, n);
        return NULL;
    }
    if (!build) return NULL;
    JVal *v = jval_new(J_NUM);
    v->u.str.ptr = (char *)xmalloc(n + 1);
    memcpy(v->u.str.ptr, p->s + start, n);
    v->u.str.ptr[n] = '\0';
    v->u.str.len = n;
    return v;
}

static JVal *parse_literal(Parser *p, const char *word, size_t wlen, JKind kind, int bool_val, char stream_tag) {
    if (p->pos + wlen > p->len || memcmp(p->s + p->pos, word, wlen) != 0) {
        p->ok = 0;
        return NULL;
    }
    p->pos += wlen;
    if (p->stream) {
        ss_tag(p->stream, stream_tag);
        return NULL;
    }
    JVal *v = jval_new(kind);
    if (kind == J_BOOL) v->u.b = bool_val;
    return v;
}

static JVal *parse_object(Parser *p) {
    p->pos++; /* '{' */
    if (p->stream) ss_tag(p->stream, '{');
    JVal *obj = NULL;
    if (!p->stream) {
        obj = jval_new(J_OBJ);
    }
    p_skip_ws(p);
    if (!p_at_end(p) && p->s[p->pos] == '}') {
        p->pos++;
        if (p->stream) ss_tag(p->stream, '}');
        return obj;
    }
    while (1) {
        p_skip_ws(p);
        if (p_at_end(p) || p->s[p->pos] != '"') { p->ok = 0; return obj; }
        size_t klen = 0;
        char *key = parse_string_bytes(p, &klen);
        if (!p->ok) return obj;
        if (p->stream) {
            ss_payload(p->stream, 'K', key, klen);
            free(key);
        }
        p_skip_ws(p);
        if (p_at_end(p) || p->s[p->pos] != ':') { p->ok = 0; if (obj) { /* leak ok */ } return obj; }
        p->pos++;
        JVal *val = parse_value(p, !p->stream);
        if (!p->ok) return obj;
        if (!p->stream) {
            obj_push(obj, key, klen, val);
        }
        p_skip_ws(p);
        if (p_at_end(p)) { p->ok = 0; return obj; }
        if (p->s[p->pos] == ',') { p->pos++; continue; }
        if (p->s[p->pos] == '}') {
            p->pos++;
            if (p->stream) ss_tag(p->stream, '}');
            return obj;
        }
        p->ok = 0;
        return obj;
    }
}

static JVal *parse_array(Parser *p) {
    p->pos++; /* '[' */
    if (p->stream) ss_tag(p->stream, '[');
    JVal *arr = NULL;
    if (!p->stream) arr = jval_new(J_ARR);
    p_skip_ws(p);
    if (!p_at_end(p) && p->s[p->pos] == ']') {
        p->pos++;
        if (p->stream) ss_tag(p->stream, ']');
        return arr;
    }
    while (1) {
        JVal *item = parse_value(p, !p->stream);
        if (!p->ok) return arr;
        if (!p->stream) arr_push(arr, item);
        p_skip_ws(p);
        if (p_at_end(p)) { p->ok = 0; return arr; }
        if (p->s[p->pos] == ',') { p->pos++; continue; }
        if (p->s[p->pos] == ']') {
            p->pos++;
            if (p->stream) ss_tag(p->stream, ']');
            return arr;
        }
        p->ok = 0;
        return arr;
    }
}

static JVal *parse_value(Parser *p, int build) {
    p->depth++;
    if (p->depth > 256) { p->ok = 0; p->depth--; return NULL; }
    p_skip_ws(p);
    if (p_at_end(p)) { p->ok = 0; p->depth--; return NULL; }
    char c = p->s[p->pos];
    JVal *out = NULL;
    if (c == '{') {
        out = parse_object(p);
    } else if (c == '[') {
        out = parse_array(p);
    } else if (c == '"') {
        size_t slen = 0;
        char *bytes = parse_string_bytes(p, &slen);
        if (p->ok) {
            if (p->stream) {
                ss_payload(p->stream, 'S', bytes, slen);
                free(bytes);
            } else if (build) {
                out = jval_new(J_STR);
                out->u.str.ptr = bytes;
                out->u.str.len = slen;
            } else {
                free(bytes);
            }
        }
    } else if (c == 't') {
        out = parse_literal(p, "true", 4, J_BOOL, 1, 'T');
    } else if (c == 'f') {
        out = parse_literal(p, "false", 5, J_BOOL, 0, 'F');
    } else if (c == 'n') {
        out = parse_literal(p, "null", 4, J_NULL, 0, 'N');
    } else if (c == '-' || is_digit_ch(c)) {
        out = parse_number(p, build);
    } else {
        p->ok = 0;
    }
    p->depth--;
    return out;
}

static JVal *parse_document(const char *text, size_t len, StreamState *stream) {
    Parser p;
    parser_init(&p, text, len, stream);
    JVal *root = parse_value(&p, stream == NULL);
    if (p.ok) {
        p_skip_ws(&p);
        if (p.pos != p.len) p.ok = 0;
    }
    if (!p.ok) return NULL;
    return root;
}

static int parse_document_stream(const char *text, size_t len, StreamState *ss) {
    Parser p;
    parser_init(&p, text, len, ss);
    (void)parse_value(&p, 0);
    if (p.ok) {
        p_skip_ws(&p);
        if (p.pos != p.len) p.ok = 0;
    }
    return p.ok;
}

/* ------------------------------------------------------------------------- */
/* Canonical DOM emitter (matches Chemical json::stringify escaping)         */
/* ------------------------------------------------------------------------- */
static void emit_json_string(ByteBuf *b, const char *s, size_t len) {
    static const char hex[] = "0123456789abcdef";
    bb_putc(b, '"');
    for (size_t i = 0; i < len; i++) {
        unsigned char c = (unsigned char)s[i];
        if (c == '"') bb_put(b, "\\\"", 2);
        else if (c == '\\') bb_put(b, "\\\\", 2);
        else if (c == '\b') bb_put(b, "\\b", 2);
        else if (c == '\f') bb_put(b, "\\f", 2);
        else if (c == '\n') bb_put(b, "\\n", 2);
        else if (c == '\r') bb_put(b, "\\r", 2);
        else if (c == '\t') bb_put(b, "\\t", 2);
        else if (c < 0x20u) {
            char esc[6] = {'\\', 'u', '0', '0', hex[(c >> 4) & 15], hex[c & 15]};
            bb_put(b, esc, 6);
        } else {
            bb_putc(b, (char)c);
        }
    }
    bb_putc(b, '"');
}

static void emit_value(ByteBuf *b, const JVal *v) {
    if (!v) return; /* unreachable for valid AST */
    switch (v->kind) {
        case J_NULL: bb_puts(b, "null"); break;
        case J_BOOL: bb_puts(b, v->u.b ? "true" : "false"); break;
        case J_NUM: bb_put(b, v->u.str.ptr, v->u.str.len); break;
        case J_STR: emit_json_string(b, v->u.str.ptr, v->u.str.len); break;
        case J_ARR:
            bb_putc(b, '[');
            for (size_t i = 0; i < v->u.arr.len; i++) {
                if (i) bb_putc(b, ',');
                emit_value(b, v->u.arr.items[i]);
            }
            bb_putc(b, ']');
            break;
        case J_OBJ:
            bb_putc(b, '{');
            for (size_t i = 0; i < v->u.obj.len; i++) {
                if (i) bb_putc(b, ',');
                emit_json_string(b, v->u.obj.items[i].key, v->u.obj.items[i].klen);
                bb_putc(b, ':');
                emit_value(b, v->u.obj.items[i].val);
            }
            bb_putc(b, '}');
            break;
    }
}

/* ------------------------------------------------------------------------- */
/* Typed extraction helpers                                                  */
/* ------------------------------------------------------------------------- */
static const JVal *j_field(const JVal *obj, const char *key) {
    if (!obj || obj->kind != J_OBJ) return NULL;
    size_t klen = strlen(key);
    for (size_t i = 0; i < obj->u.obj.len; i++) {
        if (obj->u.obj.items[i].klen == klen &&
            memcmp(obj->u.obj.items[i].key, key, klen) == 0) {
            return obj->u.obj.items[i].val;
        }
    }
    return NULL;
}

static uint64_t hash_feed(uint64_t h, const void *data, size_t len) {
    const unsigned char *p = (const unsigned char *)data;
    for (size_t i = 0; i < len; i++) {
        h ^= (uint64_t)p[i];
        h *= FNV64_PRIME;
    }
    return h;
}

static int64_t parse_i64_token(const char *s, size_t len) {
    size_t i = 0;
    int neg = 0;
    if (i < len && s[i] == '-') { neg = 1; i++; }
    else if (i < len && s[i] == '+') { i++; }
    int64_t val = 0;
    int digits = 0;
    while (i < len && s[i] >= '0' && s[i] <= '9') {
        val = val * 10 + (int64_t)(s[i] - '0');
        digits++;
        i++;
    }
    if (digits == 0 || i != len) return 0;
    return neg ? -val : val;
}

static int64_t parse_scaled100_token(const char *s, size_t len) {
    size_t i = 0;
    int neg = 0;
    if (i < len && s[i] == '-') { neg = 1; i++; }
    else if (i < len && s[i] == '+') { i++; }
    int64_t whole = 0;
    int digits = 0;
    while (i < len && s[i] >= '0' && s[i] <= '9') {
        whole = whole * 10 + (int64_t)(s[i] - '0');
        digits++;
        i++;
    }
    int64_t frac = 0;
    int frac_digits = 0;
    if (i < len && s[i] == '.') {
        i++;
        while (i < len && s[i] >= '0' && s[i] <= '9') {
            int d = s[i] - '0';
            if (frac_digits == 0) frac = (int64_t)d * 10;
            else if (frac_digits == 1) frac += d;
            else if (d != 0) return 0;
            frac_digits++;
            i++;
        }
    }
    if (digits == 0) return 0;
    int64_t val = whole * 100 + frac;
    return neg ? -val : val;
}

static int64_t j_int(const JVal *v) {
    if (!v || v->kind != J_NUM) return 0;
    return parse_i64_token(v->u.str.ptr, v->u.str.len);
}

static int64_t j_scaled100(const JVal *v) {
    if (!v || v->kind != J_NUM) return 0;
    return parse_scaled100_token(v->u.str.ptr, v->u.str.len);
}

static int64_t j_field_int(const JVal *obj, const char *key) {
    return j_int(j_field(obj, key));
}

static uint64_t hash_field_string(const JVal *obj, const char *key, uint64_t *h) {
    const JVal *v = j_field(obj, key);
    if (!v || v->kind != J_STR) return 0;
    *h = hash_feed(*h, v->u.str.ptr, v->u.str.len);
    unsigned char zero = 0;
    *h = hash_feed(*h, &zero, 1);
    return (uint64_t)v->u.str.len;
}

#endif /* JSON_BENCH_COMMON_H */
