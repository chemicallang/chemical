/* Exploratory LD_PRELOAD malloc/free counter for the A1.9 closure micro.
 * Counts are written as JSON to the path in MALLOC_COUNT_FILE at exit. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <fcntl.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static void* (*real_malloc)(size_t);
static void* (*real_calloc)(size_t, size_t);
static void* (*real_realloc)(void*, size_t);
static void (*real_free)(void*);
static unsigned long long n_malloc, n_calloc, n_realloc, n_free;
static __thread int busy;

static void resolve(void) {
    if (!real_malloc) real_malloc = dlsym(RTLD_NEXT, "malloc");
    if (!real_calloc) real_calloc = dlsym(RTLD_NEXT, "calloc");
    if (!real_realloc) real_realloc = dlsym(RTLD_NEXT, "realloc");
    if (!real_free) real_free = dlsym(RTLD_NEXT, "free");
}

void* malloc(size_t n) {
    if (busy) { resolve(); return real_malloc(n); }
    busy = 1; resolve(); n_malloc++;
    void* p = real_malloc(n); busy = 0; return p;
}
void* calloc(size_t a, size_t b) {
    if (busy) { resolve(); return real_calloc(a, b); }
    busy = 1; resolve(); n_calloc++;
    void* p = real_calloc(a, b); busy = 0; return p;
}
void* realloc(void* q, size_t n) {
    if (busy) { resolve(); return real_realloc(q, n); }
    busy = 1; resolve(); n_realloc++;
    void* p = real_realloc(q, n); busy = 0; return p;
}
void free(void* q) {
    if (busy) { resolve(); real_free(q); return; }
    busy = 1; resolve(); n_free++;
    real_free(q); busy = 0;
}

__attribute__((destructor)) static void dump_counts(void) {
    const char* path = getenv("MALLOC_COUNT_FILE");
    if (!path) return;
    char buf[256];
    int n = snprintf(buf, sizeof(buf),
        "{\"malloc\":%llu,\"calloc\":%llu,\"realloc\":%llu,\"free\":%llu}\n",
        n_malloc, n_calloc, n_realloc, n_free);
    int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd >= 0) {
        ssize_t ignored = write(fd, buf, (size_t)n);
        (void)ignored;
        close(fd);
    }
}
