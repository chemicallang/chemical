// Copyright (c) Chemical Language Foundation 2026.

#include "MIRRangeReport.h"

#include <algorithm>
#include <ostream>
#include <sstream>
#include <string>

namespace mir {

const char* mir_check_kind_name(MIRCheckKind kind) {
    switch (kind) {
        case MIRCheckKind::Bounds: return "bounds";
        case MIRCheckKind::Overflow: return "overflow";
        case MIRCheckKind::DivZero: return "div-zero";
        case MIRCheckKind::DivOverflow: return "div-overflow";
        case MIRCheckKind::Shift: return "shift";
        case MIRCheckKind::Enum: return "enum";
        case MIRCheckKind::Uninit: return "uninit";
        case MIRCheckKind::Alloc: return "alloc";
        case MIRCheckKind::CallMoved: return "call-moved";
        case MIRCheckKind::Other: return "other";
    }
    return "other";
}

const char* mir_check_reason_name(MIRCheckReason reason) {
    switch (reason) {
        case MIRCheckReason::Pending: return "pending";
        case MIRCheckReason::ProvenBounds: return "proven-bounds";
        case MIRCheckReason::ProvenOverflowAdd: return "proven-overflow-add";
        case MIRCheckReason::ProvenOverflowSub: return "proven-overflow-sub";
        case MIRCheckReason::ProvenOverflowMul: return "proven-overflow-mul";
        case MIRCheckReason::ProvenOverflowNeg: return "proven-overflow-neg";
        case MIRCheckReason::ProvenDivNonzero: return "proven-div-nonzero";
        case MIRCheckReason::ProvenDivSafe: return "proven-div-safe";
        case MIRCheckReason::ProvenShiftAmount: return "proven-shift-amount";
        case MIRCheckReason::ProvenConditionKnownTrue: return "condition-known-true";
        case MIRCheckReason::ProvenConditionRelation: return "condition-relation";
        case MIRCheckReason::KeptNoProof: return "kept-no-proof";
        case MIRCheckReason::KeptAnalysisBailed: return "kept-analysis-bailed";
        case MIRCheckReason::KeptAnalysisUnavailable: return "kept-analysis-unavailable";
        case MIRCheckReason::KeptDisabled: return "kept-disabled";
        case MIRCheckReason::KeptUnsupportedKind: return "kept-unsupported-kind";
        case MIRCheckReason::KeptRewriteMismatch: return "kept-rewrite-mismatch";
        case MIRCheckReason::KeptUnreachable: return "kept-unreachable";
    }
    return "unknown";
}

std::string mir_check_source_location(const MIRModule& module, const MIRFunction& fn,
                                      uint32_t source_index) {
    if (source_index == MIR_NO_SOURCE || source_index >= fn.sources.size()) return "?";
    const MIRSourceLoc& loc = fn.sources[source_index];
    if (loc.file >= module.source_files.size() || module.source_files[loc.file].empty()) {
        return "?";
    }
    return module.source_files[loc.file] + ":" +
           std::to_string(loc.line + 1u) + ":" + std::to_string(loc.column + 1u);
}

namespace {

std::string report_function_name(const MIRModule& module, const MIRFunction& fn) {
    if (fn.symbol != MIR_INVALID_ID && fn.symbol < module.symbols.size()) {
        std::string name = module.symbols.mangled_name(module.symbols.get(fn.symbol));
        if (!name.empty()) return name;
        return "<symbol:" + std::to_string(fn.symbol) + ">";
    }
    return "<unnamed>";
}

std::string sanitize_field(const std::string& value) {
    std::string out;
    out.reserve(value.size());
    for (char c : value) {
        if (c == ' ' || c == '\t' || c == '\n' || c == '\r') out += '_';
        else out += c;
    }
    if (out.empty()) out = "?";
    return out;
}

} // namespace

void MIRCheckReportCollector::add_function(const MIRModule& module, const MIRFunction& fn) {
    if (fn.check_sites.empty() && fn.check_skipped_overflow_wrap == 0) return;
    const std::string function = report_function_name(module, fn);
    std::lock_guard<std::mutex> lock(mutex_);
    for (const MIRCheckSite& site : fn.check_sites) {
        const std::string key = function + "\x1f" + std::to_string(site.condbr_inst) +
                                "\x1f" + std::to_string(static_cast<uint32_t>(site.kind));
        if (!seen_.insert(key).second) continue;
        MIRCheckReportEntry entry;
        entry.function = function;
        entry.inst = site.condbr_inst;
        entry.kind = site.kind;
        entry.status = site.status;
        entry.reason = site.reason;
        entry.abstract_fact = site.abstract_fact;
        entry.location = mir_check_source_location(module, fn, site.source_index);
        entries_.push_back(std::move(entry));
    }
    if (fn.check_skipped_overflow_wrap > 0) {
        const std::string key = function + "\x1fwrap";
        if (seen_policy_.insert(key).second) {
            policy_entries_.push_back(
                MIRCheckPolicyEntry{function, fn.check_skipped_overflow_wrap});
        }
    }
}

void MIRCheckReportCollector::emit(std::ostream& os, bool bce_report,
                                   bool check_report) const {
    if (!bce_report && !check_report) return;
    static std::mutex output_mutex;
    std::ostringstream buffer;
    std::ostream& out = buffer;
    std::lock_guard<std::mutex> lock(mutex_);
    std::vector<MIRCheckReportEntry> sorted = entries_;
    std::sort(sorted.begin(), sorted.end(),
              [](const MIRCheckReportEntry& a, const MIRCheckReportEntry& b) {
                  if (a.function != b.function) return a.function < b.function;
                  if (a.inst != b.inst) return a.inst < b.inst;
                  return static_cast<uint32_t>(a.kind) < static_cast<uint32_t>(b.kind);
              });
    std::vector<MIRCheckPolicyEntry> policy = policy_entries_;
    std::sort(policy.begin(), policy.end(),
              [](const MIRCheckPolicyEntry& a, const MIRCheckPolicyEntry& b) {
                  return a.function < b.function;
              });

    uint32_t total = 0;
    uint32_t eliminated = 0;
    uint32_t kept = 0;
    for (const MIRCheckReportEntry& e : sorted) {
        ++total;
        if (e.status == MIRCheckStatus::Eliminated) ++eliminated;
        else ++kept;
    }

    if (check_report) {
        for (const MIRCheckReportEntry& e : sorted) {
            out << "check-report function=" << sanitize_field(e.function)
                << " kind=" << mir_check_kind_name(e.kind)
                << " status=" << (e.status == MIRCheckStatus::Eliminated ? "eliminated"
                                                                         : "kept")
                << " reason=" << mir_check_reason_name(e.reason)
                << " abstract_fact="
                << sanitize_field(e.abstract_fact.empty() ? "unknown" : e.abstract_fact)
                << " inst=" << e.inst
                << " loc=" << sanitize_field(e.location) << "\n";
        }
        for (const MIRCheckPolicyEntry& p : policy) {
            out << "check-report policy function=" << sanitize_field(p.function)
                << " overflow=wrap skipped_overflow=" << p.skipped_overflow << "\n";
        }
        out << "check-report summary total=" << total << " eliminated=" << eliminated
            << " kept=" << kept << "\n";
    }
    if (bce_report) {
        for (const MIRCheckReportEntry& e : sorted) {
            if (e.status != MIRCheckStatus::Eliminated) continue;
            out << "bce-report function=" << sanitize_field(e.function)
                << " kind=" << mir_check_kind_name(e.kind)
                << " status=eliminated"
                << " reason=" << mir_check_reason_name(e.reason)
                << " evidence="
                << sanitize_field(e.abstract_fact.empty() ? "unknown" : e.abstract_fact)
                << " inst=" << e.inst
                << " loc=" << sanitize_field(e.location) << "\n";
        }
        for (const MIRCheckPolicyEntry& p : policy) {
            out << "bce-report policy function=" << sanitize_field(p.function)
                << " overflow=wrap skipped_overflow=" << p.skipped_overflow << "\n";
        }
        out << "bce-report summary total=" << total << " eliminated=" << eliminated
            << " kept=" << kept << "\n";
    }
    const std::string text = buffer.str();
    if (!text.empty()) {
        std::lock_guard<std::mutex> out_lock(output_mutex);
        os << text;
    }
}

} // namespace mir
