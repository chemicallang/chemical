// Copyright (c) Chemical Language Foundation 2026.

#pragma once

#include "CacheEntry.h"
#include "core/diag/Diagnostic.h"

#include <cstdint>
#include <string>
#include <vector>

namespace chem::cache {

/**
 * Process-local structured diagnostic collector. Installed around a cached
 * whole-job --check run. Diagnostic emission points call
 * `capturePrintDiagnostics` (hooked in Diagnoser::print_diagnostics) so the
 * fresh run still prints normally while an identical structured copy is
 * recorded for the content-addressed diagnostics blob.
 *
 * Replay never formats on a cache hit: the stored byte streams are replayed
 * and structured records are retained for audit/future per-module replay.
 */
class DiagnosticCapture {
public:
    DiagnosticCapture() = default;
    DiagnosticCapture(const DiagnosticCapture&) = delete;
    DiagnosticCapture& operator=(const DiagnosticCapture&) = delete;
    ~DiagnosticCapture();

    void begin();
    std::vector<StoredDiagnostic> finish();
    bool active() const { return active_; }

    void append(std::vector<Diag>& diagnostics, const chem::string_view& path,
                const chem::string_view& tag);
    void noteFormatted(uint32_t count);
    uint64_t unformattedDiagCount() const { return count_; }

private:
    bool active_ = false;
    std::vector<StoredDiagnostic> records_;
    uint64_t count_ = 0;
};

/**
 * Hook called from Diagnoser::print_diagnostics. Returns immediately when no
 * capture is active (single relaxed atomic load). Thread-safe.
 */
void capturePrintDiagnostics(std::vector<Diag>& diagnostics,
                             const chem::string_view& path,
                             const chem::string_view& tag);
void noteDiagnosticsFormatted(uint32_t count);
bool diagnosticCaptureActive();

/**
 * Quiet window used while opportunistically materializing declarations for a
 * cached module. Diagnostics are counted but neither printed nor formatted;
 * on any diagnostic the caller discards the materialization attempt. Not
 * nested; materialization runs sequentially in the job's module loop.
 */
void beginQuietDiagnostics();
uint64_t endQuietDiagnostics();
bool quietDiagnosticsActive();
void noteQuietDiagnostics(uint64_t count);

} // namespace chem::cache
