// Copyright (c) Chemical Language Foundation 2026.
//
// Deterministic `--check-report` / `--bce-report` output for A1.4 check
// elision. Collected per module after lowering (thread-safe accumulation from
// parallel workers), sorted once and printed to stderr.

#pragma once

#include "MIRCheckSite.h"
#include "MIRModule.h"

#include <iosfwd>
#include <mutex>
#include <string>
#include <unordered_set>
#include <vector>

namespace mir {

struct MIRCheckReportEntry {
    std::string function;
    uint32_t inst = MIR_INVALID_ID;
    MIRCheckKind kind = MIRCheckKind::Other;
    MIRCheckStatus status = MIRCheckStatus::Pending;
    MIRCheckReason reason = MIRCheckReason::Pending;
    std::string abstract_fact;
    std::string location;
};

struct MIRCheckPolicyEntry {
    std::string function;
    uint32_t skipped_overflow = 0;
};

class MIRCheckReportCollector {
public:
    /** Record all check sites of `fn` (deduplicated by function name + inst). */
    void add_function(const MIRModule& module, const MIRFunction& fn);

    /**
     * Print sorted report lines + summary to `os`.
     * `check_report` prints one line per check; `bce_report` prints eliminated
     * proofs only. Neither flag prints nothing. Summary lines are emitted for
     * each enabled report even when no checks were found.
     */
    void emit(std::ostream& os, bool bce_report, bool check_report) const;

private:
    mutable std::mutex mutex_;
    std::vector<MIRCheckReportEntry> entries_;
    std::vector<MIRCheckPolicyEntry> policy_entries_;
    std::unordered_set<std::string> seen_;
    std::unordered_set<std::string> seen_policy_;
};

/** Format a source location as `file:line:col` (1-based line/column) or `?`. */
std::string mir_check_source_location(const MIRModule& module, const MIRFunction& fn,
                                      uint32_t source_index);

} // namespace mir
