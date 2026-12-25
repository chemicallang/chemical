// Copyright (c) Chemical Language Foundation 2026.
//
// Post-CFG runtime check elision (A1.4). Consumes the A1.3 range/difference
// facts to remove checks proven redundant; any check that cannot be proven is
// kept intact (same failing block / trap behavior). Never turns checks off.

#pragma once

#include "MIRCheckSite.h"
#include "MIRModule.h"
#include "MIRRangeAnalysis.h"

#include <cstdint>
#include <string>

namespace mir {

struct MIRCheckElisionOptions {
    bool enabled = true;
    /** Populate per-check abstract fact/evidence strings for reports. */
    bool collect_reports = false;
    MIRRangeAnalysisOptions range_options{};
};

struct MIRCheckElisionStats {
    uint32_t total = 0;
    uint32_t eliminated = 0;
    uint32_t kept = 0;
    uint32_t skipped_wrap = 0;
    bool analysis_ran = false;
    bool analysis_bailed = false;
};

struct MIRCheckElisionResult {
    MIRCheckElisionStats stats;
};

/**
 * Run range analysis over `fn` and elide each recorded runtime check proven
 * redundant. The function is mutated in place (CondBr rewritten to Br to the
 * success continuation; the fail call neutralized so eliminated checks emit no
 * fail-symbol reference). Survivors are left byte-for-byte as lowered.
 * Records status/reason on every `fn.check_sites` entry.
 */
MIRCheckElisionResult elide_function_checks(const MIRModule& module, MIRFunction& fn,
                                            const MIRCheckElisionOptions& options = {});

/**
 * Build the fatal `SAFE-CHECKFREE-003` error text when `fn` still has kept
 * checks (lists kinds/counts/locations). Empty when the function is check-free.
 */
std::string checkfree_survivor_error(const MIRModule& module, const MIRFunction& fn);

} // namespace mir
