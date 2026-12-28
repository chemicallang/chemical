// Copyright (c) Chemical Language Foundation 2026.

#include "DiagnosticBuffer.h"
#include "IncrementalCache.h"

#include <algorithm>
#include <atomic>
#include <mutex>

namespace chem::cache {

namespace {
std::atomic<bool> g_active{false};
std::recursive_mutex g_mutex;
DiagnosticCapture* g_capture = nullptr;
std::atomic<uint64_t> g_formatted{0};
std::atomic<bool> g_quiet{false};
std::atomic<uint64_t> g_quiet_count{0};
}

DiagnosticCapture::~DiagnosticCapture() {
    if (active_) {
        std::lock_guard<std::recursive_mutex> lock(g_mutex);
        if (g_capture == this) {
            g_capture = nullptr;
            g_active.store(false, std::memory_order_release);
            active_ = false;
        }
    }
}

void DiagnosticCapture::begin() {
    std::lock_guard<std::recursive_mutex> lock(g_mutex);
    records_.clear();
    count_ = 0;
    g_capture = this;
    active_ = true;
    g_active.store(true, std::memory_order_release);
}

std::vector<StoredDiagnostic> DiagnosticCapture::finish() {
    std::lock_guard<std::recursive_mutex> lock(g_mutex);
    if (g_capture == this) {
        g_capture = nullptr;
        g_active.store(false, std::memory_order_release);
    }
    active_ = false;
    auto out = std::move(records_);
    records_.clear();
    // Deterministic content-addressed blob: sort by stable structured fields.
    std::stable_sort(out.begin(), out.end(), [](const StoredDiagnostic& a, const StoredDiagnostic& b) {
        if (a.path != b.path) return a.path < b.path;
        if (a.start_line != b.start_line) return a.start_line < b.start_line;
        if (a.start_char != b.start_char) return a.start_char < b.start_char;
        if (a.tag != b.tag) return a.tag < b.tag;
        if (a.severity != b.severity) return a.severity < b.severity;
        if (a.message != b.message) return a.message < b.message;
        return a.stream < b.stream;
    });
    return out;
}

void DiagnosticCapture::append(std::vector<Diag>& diagnostics, const chem::string_view& path,
                               const chem::string_view& tag) {
    std::lock_guard<std::recursive_mutex> lock(g_mutex);
    if (!active_) return;
    const std::string fallback_path(path.data(), path.size());
    const std::string tag_str(tag.data(), tag.size());
    for (const auto& diag : diagnostics) {
        records_.push_back(storedDiagnosticFromDiag(diag, fallback_path, tag_str));
        count_++;
    }
}

void DiagnosticCapture::noteFormatted(uint32_t count) {
    count_ += count;
    g_formatted.fetch_add(count, std::memory_order_relaxed);
}

void capturePrintDiagnostics(std::vector<Diag>& diagnostics,
                             const chem::string_view& path,
                             const chem::string_view& tag) {
    if (!g_active.load(std::memory_order_acquire)) return;
    std::lock_guard<std::recursive_mutex> lock(g_mutex);
    if (!g_capture || !g_capture->active()) return;
    g_capture->append(diagnostics, path, tag);
}

void noteDiagnosticsFormatted(uint32_t count) {
    if (count == 0) return;
    g_formatted.fetch_add(count, std::memory_order_relaxed);
    globalCacheStats().diagnostics_formatted.fetch_add(count, std::memory_order_relaxed);
}

bool diagnosticCaptureActive() {
    return g_active.load(std::memory_order_acquire);
}

void beginQuietDiagnostics() {
    g_quiet_count.store(0, std::memory_order_relaxed);
    g_quiet.store(true, std::memory_order_release);
}

uint64_t endQuietDiagnostics() {
    g_quiet.store(false, std::memory_order_release);
    return g_quiet_count.load(std::memory_order_relaxed);
}

bool quietDiagnosticsActive() {
    return g_quiet.load(std::memory_order_acquire);
}

void noteQuietDiagnostics(uint64_t count) {
    if (count != 0) g_quiet_count.fetch_add(count, std::memory_order_relaxed);
}

} // namespace chem::cache
