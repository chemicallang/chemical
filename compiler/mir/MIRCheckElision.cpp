// Copyright (c) Chemical Language Foundation 2026.

#include "MIRCheckElision.h"
#include "MIRRangeReport.h"

#include "MIRTraversal.h"

#include <algorithm>
#include <cstring>
#include <string>
#include <vector>

namespace mir {

namespace {

int64_t bits_to_signed(uint64_t raw) {
    int64_t v = 0;
    std::memcpy(&v, &raw, sizeof(v));
    return v;
}

std::string format_range(const MIRIntRange& r) {
    if (r.is_unsigned) {
        return "[" + std::to_string(r.lo_bits) + "," + std::to_string(r.hi_bits) + "]";
    }
    return "[" + std::to_string(bits_to_signed(r.lo_bits)) + "," +
           std::to_string(bits_to_signed(r.hi_bits)) + "]";
}

std::string format_type(const MIRModule& module, TypeId type) {
    if (type == MIR_INVALID_ID) return "?";
    MIRIntTypeInfo info;
    if (!miri_int_type_info(module.types, type, info)) {
        return module.types.name_of(type);
    }
    std::string s;
    s += info.is_unsigned ? "u" : "i";
    s += std::to_string(info.bits);
    return s;
}

const char* binop_symbol(MIRBinaryOp op) {
    switch (op) {
        case MIRBinaryOp::Add: return "+";
        case MIRBinaryOp::Sub: return "-";
        case MIRBinaryOp::Mul: return "*";
        case MIRBinaryOp::Div: return "/";
        case MIRBinaryOp::Rem: return "%";
        case MIRBinaryOp::Shl: return "<<";
        case MIRBinaryOp::Shr: return ">>";
        case MIRBinaryOp::Lt: return "<";
        case MIRBinaryOp::Le: return "<=";
        case MIRBinaryOp::Gt: return ">";
        case MIRBinaryOp::Ge: return ">=";
        case MIRBinaryOp::Eq: return "==";
        case MIRBinaryOp::Ne: return "!=";
        default: return "?";
    }
}

std::string build_range_evidence(const MIRRangeFacts& ranges, const MIRModule& module,
                                 const MIRFunction& fn, uint32_t inst,
                                 const char* prefix, ValueId value) {
    MIRIntRange r;
    if (value == MIR_INVALID_ID || !ranges.range_of_at(module, fn, inst, value, r)) return {};
    return std::string(prefix) + "=" + format_range(r);
}

void append_evidence(std::string& out, const std::string& piece) {
    if (piece.empty()) return;
    if (!out.empty()) out += ",";
    out += piece;
}

bool compare_condition_relation(const MIRRangeFacts& ranges, const MIRModule& module,
                                const MIRFunction& fn, const MIRCheckSite& site,
                                std::string& evidence) {
    if (site.condition == MIR_INVALID_ID || site.condition >= fn.values.size()) return false;
    const uint32_t def_inst = fn.values[site.condition].def_inst;
    if (def_inst == MIR_INVALID_ID || def_inst >= fn.instructions.size()) return false;
    const MIRInstruction& def = fn.instructions[def_inst];
    if (def.opcode() != MIROpcode::Compare) return false;
    const MIROperand* a = operand_at(fn, def, 0);
    const MIROperand* b = operand_at(fn, def, 1);
    const MIROperand* pc = operand_at(fn, def, 2);
    if (!a || !b || !pc || a->kind() != MIROperandKind::Value ||
        b->kind() != MIROperandKind::Value || pc->kind() != MIROperandKind::Constant ||
        pc->id >= module.constants.size()) {
        return false;
    }
    const MIRConstant& c = module.constants.get(pc->id);
    if (c.bits > static_cast<uint64_t>(MIRBinaryOp::Ne)) return false;
    const auto pred = static_cast<MIRBinaryOp>(c.bits);
    if (pred != MIRBinaryOp::Eq && pred != MIRBinaryOp::Ne &&
        pred != MIRBinaryOp::Lt && pred != MIRBinaryOp::Le &&
        pred != MIRBinaryOp::Gt && pred != MIRBinaryOp::Ge) {
        return false;
    }
    if (!ranges.relation_holds_at(module, fn, site.condbr_inst, a->id, b->id, pred)) {
        return false;
    }
    evidence = "relation=v" + std::to_string(a->id) + binop_symbol(pred) + "v" +
               std::to_string(b->id);
    return true;
}

bool condition_known_true(const MIRRangeFacts& ranges, const MIRModule& module,
                          const MIRFunction& fn, const MIRCheckSite& site,
                          std::string& evidence) {
    if (site.condition == MIR_INVALID_ID) return false;
    MIRValueFact fact;
    if (!ranges.value_fact_at(module, fn, site.condbr_inst, site.condition, fact)) {
        return false;
    }
    if (fact.range.is_interval() && fact.range.is_constant()) {
        uint64_t value = 0;
        if (fact.range.constant_u64(value) && value != 0) {
            evidence = "condition=[1,1]";
            return true;
        }
    }
    if (fact.range.is_interval() && !fact.range.contains_zero() &&
        fact.range.is_unsigned && fact.range.bits == 1) {
        // A 1-bit bool range that excludes zero is exactly true.
        evidence = "condition=" + format_range(fact.range);
        return true;
    }
    return false;
}

MIRCheckReason overflow_reason(MIRBinaryOp op) {
    switch (op) {
        case MIRBinaryOp::Add: return MIRCheckReason::ProvenOverflowAdd;
        case MIRBinaryOp::Sub: return MIRCheckReason::ProvenOverflowSub;
        case MIRBinaryOp::Mul: return MIRCheckReason::ProvenOverflowMul;
        default: return MIRCheckReason::KeptNoProof;
    }
}

bool prove_site(const MIRRangeFacts& ranges, const MIRModule& module,
                const MIRFunction& fn, const MIRCheckSite& site,
                MIRCheckReason& out_reason, std::string& evidence) {
    evidence.clear();
    const uint32_t inst = site.condbr_inst;

    auto try_condition = [&]() -> bool {
        std::string ev;
        if (condition_known_true(ranges, module, fn, site, ev)) {
            out_reason = MIRCheckReason::ProvenConditionKnownTrue;
            evidence = std::move(ev);
            return true;
        }
        if (compare_condition_relation(ranges, module, fn, site, ev)) {
            out_reason = MIRCheckReason::ProvenConditionRelation;
            evidence = std::move(ev);
            return true;
        }
        return false;
    };

    switch (site.proof) {
        case MIRCheckProofKind::Bounds: {
            if (site.index != MIR_INVALID_ID && site.len != MIR_INVALID_ID &&
                ranges.proves_in_bounds_at(module, fn, inst, site.index, site.len)) {
                out_reason = MIRCheckReason::ProvenBounds;
                std::string ev;
                append_evidence(ev, build_range_evidence(ranges, module, fn, inst, "index",
                                                          site.index));
                append_evidence(ev, build_range_evidence(ranges, module, fn, inst, "len",
                                                          site.len));
                MIRRangeState st;
                if (ranges.facts_at_inst(module, fn, inst, st) &&
                    st.diff.proves_constraint(site.index, site.len, -1)) {
                    append_evidence(ev, "diff=index-len<=-1");
                }
                evidence = ev.empty() ? "bounds=index<len" : ev;
                return true;
            }
            if (try_condition()) return true;
            return false;
        }
        case MIRCheckProofKind::OverflowBinary: {
            bool proved = false;
            if (site.arith_inst != MIR_INVALID_ID &&
                site.arith_inst < fn.instructions.size()) {
                const MIRInstruction& ins = fn.instructions[site.arith_inst];
                if (ins.opcode() == MIROpcode::Binary) {
                    switch (site.binop) {
                        case MIRBinaryOp::Add:
                            proved = ranges.add_would_not_overflow_at(module, fn,
                                                                      site.arith_inst);
                            break;
                        case MIRBinaryOp::Sub:
                            proved = ranges.sub_would_not_overflow_at(module, fn,
                                                                      site.arith_inst);
                            break;
                        case MIRBinaryOp::Mul:
                            proved = ranges.mul_would_not_overflow_at(module, fn,
                                                                      site.arith_inst);
                            break;
                        default:
                            proved = ranges.proves_no_overflow_at(module, fn,
                                                                  site.arith_inst);
                            break;
                    }
                }
            }
            if (!proved) {
                // Fallback direct domain proof at the check point (covers a
                // check whose arithmetic instruction was omitted from metadata).
                MIRIntRange lr, rr;
                MIRIntTypeInfo ti;
                if (site.lhs != MIR_INVALID_ID && site.rhs != MIR_INVALID_ID &&
                    miri_int_type_info(module.types, site.type, ti) &&
                    ranges.range_of_at(module, fn, inst, site.lhs, lr) &&
                    ranges.range_of_at(module, fn, inst, site.rhs, rr)) {
                    switch (site.binop) {
                        case MIRBinaryOp::Add:
                            proved = miri_add_would_not_overflow(lr, rr, ti);
                            break;
                        case MIRBinaryOp::Sub:
                            proved = miri_sub_would_not_overflow(lr, rr, ti);
                            break;
                        case MIRBinaryOp::Mul:
                            proved = miri_mul_would_not_overflow(lr, rr, ti);
                            break;
                        default:
                            break;
                    }
                }
            }
            if (proved) {
                out_reason = overflow_reason(site.binop);
                const uint32_t at = site.arith_inst != MIR_INVALID_ID
                                        ? site.arith_inst
                                        : inst;
                std::string ev;
                append_evidence(ev, build_range_evidence(ranges, module, fn, at, "lhs",
                                                          site.lhs));
                append_evidence(ev, build_range_evidence(ranges, module, fn, at, "rhs",
                                                          site.rhs));
                append_evidence(ev, "type=" + format_type(module, site.type));
                evidence = ev;
                return true;
            }
            if (try_condition()) return true;
            return false;
        }
        case MIRCheckProofKind::OverflowNeg: {
            bool proved = false;
            if (site.arith_inst != MIR_INVALID_ID &&
                site.arith_inst < fn.instructions.size() &&
                fn.instructions[site.arith_inst].opcode() == MIROpcode::Unary) {
                proved = ranges.neg_would_not_overflow_at(module, fn, site.arith_inst);
            }
            if (!proved && site.lhs != MIR_INVALID_ID) {
                MIRIntRange orng;
                MIRIntTypeInfo ti;
                if (miri_int_type_info(module.types, site.type, ti) &&
                    ranges.range_of_at(module, fn, inst, site.lhs, orng)) {
                    proved = miri_neg_would_not_overflow(orng, ti);
                }
            }
            if (proved) {
                out_reason = MIRCheckReason::ProvenOverflowNeg;
                const uint32_t at = site.arith_inst != MIR_INVALID_ID
                                        ? site.arith_inst
                                        : inst;
                std::string ev;
                append_evidence(ev, build_range_evidence(ranges, module, fn, at, "operand",
                                                          site.lhs));
                append_evidence(ev, "type=" + format_type(module, site.type));
                evidence = ev;
                return true;
            }
            if (try_condition()) return true;
            return false;
        }
        case MIRCheckProofKind::DivZero: {
            if (site.rhs != MIR_INVALID_ID &&
                ranges.proves_nonzero_at(module, fn, inst, site.rhs)) {
                out_reason = MIRCheckReason::ProvenDivNonzero;
                std::string ev;
                append_evidence(ev, build_range_evidence(ranges, module, fn, inst, "rhs",
                                                          site.rhs));
                append_evidence(ev, "nonzero=true");
                evidence = ev;
                return true;
            }
            if (try_condition()) return true;
            return false;
        }
        case MIRCheckProofKind::DivOverflow: {
            MIRIntRange num, den;
            MIRIntTypeInfo ti;
            if (site.lhs != MIR_INVALID_ID && site.rhs != MIR_INVALID_ID &&
                miri_int_type_info(module.types, site.type, ti) &&
                ranges.range_of_at(module, fn, inst, site.lhs, num) &&
                ranges.range_of_at(module, fn, inst, site.rhs, den) &&
                miri_division_safe(num, den, ti)) {
                out_reason = MIRCheckReason::ProvenDivSafe;
                std::string ev;
                append_evidence(ev, "lhs=" + format_range(num));
                append_evidence(ev, "rhs=" + format_range(den));
                append_evidence(ev, "type=" + format_type(module, site.type));
                evidence = ev;
                return true;
            }
            if (try_condition()) return true;
            return false;
        }
        case MIRCheckProofKind::ShiftNonNeg: {
            MIRIntRange amount;
            if (site.lhs != MIR_INVALID_ID &&
                ranges.range_of_at(module, fn, inst, site.lhs, amount)) {
                const bool nonneg = amount.is_unsigned ||
                    ((amount.lo_bits >> 63u) == 0u);
                if (nonneg) {
                    out_reason = MIRCheckReason::ProvenShiftAmount;
                    std::string ev;
                    append_evidence(ev, "amount=" + format_range(amount));
                    append_evidence(ev, "lower>=0");
                    evidence = ev;
                    return true;
                }
            }
            if (try_condition()) return true;
            return false;
        }
        case MIRCheckProofKind::ShiftRange: {
            MIRIntRange amount;
            MIRIntTypeInfo ti;
            if (site.lhs != MIR_INVALID_ID &&
                miri_int_type_info(module.types, site.type, ti) &&
                ranges.range_of_at(module, fn, inst, site.lhs, amount) &&
                miri_shift_amount_safe(amount, ti)) {
                out_reason = MIRCheckReason::ProvenShiftAmount;
                std::string ev;
                append_evidence(ev, "amount=" + format_range(amount));
                append_evidence(ev, "width=" + std::to_string(ti.bits));
                evidence = ev;
                return true;
            }
            if (try_condition()) return true;
            return false;
        }
        case MIRCheckProofKind::None:
            return try_condition();
    }
    return false;
}

bool condbr_matches(const MIRFunction& fn, const MIRCheckSite& site) {
    if (site.condbr_inst == MIR_INVALID_ID ||
        site.condbr_inst >= fn.instructions.size()) {
        return false;
    }
    const MIRInstruction& cb = fn.instructions[site.condbr_inst];
    if (cb.opcode() != MIROpcode::CondBr || cb.operand_count < 3) return false;
    const MIROperand* cond = operand_at(fn, cb, 0);
    const MIROperand* t = operand_at(fn, cb, 1);
    const MIROperand* f = operand_at(fn, cb, 2);
    if (!cond || !t || !f) return false;
    if (cond->kind() != MIROperandKind::Value || cond->id != site.condition) return false;
    if (t->kind() != MIROperandKind::Block || t->id != site.ok_block) return false;
    if (f->kind() != MIROperandKind::Block || f->id != site.abort_block) return false;
    return true;
}

void rewrite_eliminated(MIRFunction& fn, const MIRCheckSite& site) {
    MIRInstruction& cb = fn.instructions[site.condbr_inst];
    const uint32_t off = cb.operand_offset;
    cb.opcode_and_flags = MIRInstruction::make(MIROpcode::Br).opcode_and_flags;
    cb.result_or_place = MIR_NULL;
    cb.operand_count = 1;
    fn.operands[off] = MIROperand::block(site.ok_block);
    // The fail call in the now-unreachable cold block must not emit a
    // reference to the fail runtime helper for an eliminated check. StorageLive
    // is a no-op marker on every backend (and MIR dataflow).
    if (site.fail_call_inst != MIR_INVALID_ID &&
        site.fail_call_inst < fn.instructions.size()) {
        MIRInstruction& call = fn.instructions[site.fail_call_inst];
        if (call.opcode() == MIROpcode::Call) {
            call.opcode_and_flags = MIRInstruction::make(MIROpcode::StorageLive).opcode_and_flags;
            call.result_or_place = MIR_NULL;
            call.operand_count = 0;
        }
    }
}

std::string kept_evidence(const MIRRangeFacts& ranges, const MIRModule& module,
                          const MIRFunction& fn, const MIRCheckSite& site,
                          const char* fallback) {
    std::string ev;
    MIRValueFact f;
    if (site.rhs != MIR_INVALID_ID &&
        ranges.value_fact_at(module, fn, site.condbr_inst, site.rhs, f)) {
        if (f.range.is_interval()) append_evidence(ev, "rhs=" + format_range(f.range));
    } else if (site.lhs != MIR_INVALID_ID &&
               ranges.value_fact_at(module, fn, site.condbr_inst, site.lhs, f)) {
        if (f.range.is_interval()) append_evidence(ev, "lhs=" + format_range(f.range));
    } else if (site.condition != MIR_INVALID_ID &&
               ranges.value_fact_at(module, fn, site.condbr_inst, site.condition, f)) {
        if (f.range.is_interval()) {
            append_evidence(ev, "condition=" + format_range(f.range));
        }
    }
    if (ev.empty()) ev = fallback;
    return ev;
}

} // namespace

MIRCheckElisionResult elide_function_checks(const MIRModule& module, MIRFunction& fn,
                                            const MIRCheckElisionOptions& options) {
    MIRCheckElisionResult result;
    result.stats.total = static_cast<uint32_t>(fn.check_sites.size());
    result.stats.skipped_wrap = fn.check_skipped_overflow_wrap;
    if (fn.check_sites.empty()) return result;

    if (!options.enabled) {
        for (MIRCheckSite& site : fn.check_sites) {
            site.status = MIRCheckStatus::Kept;
            site.reason = MIRCheckReason::KeptDisabled;
            if (options.collect_reports) site.abstract_fact = "analysis=disabled";
            ++result.stats.kept;
        }
        return result;
    }

    MIRRangeFacts ranges;
    compute_range_facts(module, fn, ranges, options.range_options);
    result.stats.analysis_ran = true;
    result.stats.analysis_bailed = ranges.bailed_out;
    if (!ranges.computed || ranges.bailed_out) {
        const MIRCheckReason reason = ranges.bailed_out
                                          ? MIRCheckReason::KeptAnalysisBailed
                                          : MIRCheckReason::KeptAnalysisUnavailable;
        for (MIRCheckSite& site : fn.check_sites) {
            site.status = MIRCheckStatus::Kept;
            site.reason = reason;
            if (options.collect_reports) {
                site.abstract_fact = ranges.bailed_out ? "analysis=bailed"
                                                       : "analysis=unavailable";
            }
            ++result.stats.kept;
        }
        return result;
    }

    for (MIRCheckSite& site : fn.check_sites) {
        if (!condbr_matches(fn, site)) {
            site.status = MIRCheckStatus::Kept;
            site.reason = MIRCheckReason::KeptRewriteMismatch;
            if (options.collect_reports) site.abstract_fact = "descriptor=mismatch";
            ++result.stats.kept;
            continue;
        }
        if (!ranges.facts_valid_at(site.condbr_inst)) {
            // Unreachable checks are kept (never silently dropped) so an
            // unreachable path cannot suppress diagnostics / @checkfree errors.
            site.status = MIRCheckStatus::Kept;
            site.reason = MIRCheckReason::KeptUnreachable;
            if (options.collect_reports) site.abstract_fact = "point=unreachable";
            ++result.stats.kept;
            continue;
        }
        MIRCheckReason reason = MIRCheckReason::KeptNoProof;
        std::string evidence;
        if (prove_site(ranges, module, fn, site, reason, evidence)) {
            rewrite_eliminated(fn, site);
            site.status = MIRCheckStatus::Eliminated;
            site.reason = reason;
            if (options.collect_reports) site.abstract_fact = evidence;
            ++result.stats.eliminated;
        } else {
            site.status = MIRCheckStatus::Kept;
            const bool unsupported = site.kind == MIRCheckKind::Enum ||
                                     site.kind == MIRCheckKind::Uninit ||
                                     site.kind == MIRCheckKind::Alloc ||
                                     site.kind == MIRCheckKind::CallMoved ||
                                     site.kind == MIRCheckKind::Other;
            site.reason = unsupported ? MIRCheckReason::KeptUnsupportedKind
                                      : reason;
            if (options.collect_reports) {
                site.abstract_fact = kept_evidence(
                    ranges, module, fn, site,
                    unsupported ? "proof=unsupported" : "proof=none");
            }
            ++result.stats.kept;
        }
    }
    return result;
}

std::string checkfree_survivor_error(const MIRModule& module, const MIRFunction& fn) {
    std::vector<const MIRCheckSite*> survivors;
    for (const MIRCheckSite& site : fn.check_sites) {
        if (site.status == MIRCheckStatus::Kept) survivors.push_back(&site);
    }
    if (survivors.empty()) return {};
    std::stable_sort(survivors.begin(), survivors.end(),
                     [](const MIRCheckSite* a, const MIRCheckSite* b) {
                         return a->condbr_inst < b->condbr_inst;
                     });
    uint32_t counts[9] = {0};
    for (const MIRCheckSite* site : survivors) {
        const uint32_t idx = static_cast<uint32_t>(site->kind);
        if (idx < 9) ++counts[idx];
    }
    std::string name = "<unnamed>";
    if (fn.symbol != MIR_INVALID_ID && fn.symbol < module.symbols.size()) {
        name = module.symbols.mangled_name(module.symbols.get(fn.symbol));
    }
    std::string msg = "SAFE-CHECKFREE-003: @checkfree function '";
    msg += name;
    msg += "' has ";
    msg += std::to_string(survivors.size());
    msg += " surviving runtime check(s) (";
    bool first = true;
    for (uint32_t k = 0; k < 9; ++k) {
        if (counts[k] == 0) continue;
        if (!first) msg += " ";
        first = false;
        msg += mir_check_kind_name(static_cast<MIRCheckKind>(k));
        msg += "=";
        msg += std::to_string(counts[k]);
    }
    msg += "); survivors: ";
    first = true;
    for (const MIRCheckSite* site : survivors) {
        if (!first) msg += ", ";
        first = false;
        msg += mir_check_kind_name(site->kind);
        msg += "@";
        msg += mir_check_source_location(module, fn, site->source_index);
        msg += "(inst=";
        msg += std::to_string(site->condbr_inst);
        msg += ")";
    }
    return msg;
}

} // namespace mir
