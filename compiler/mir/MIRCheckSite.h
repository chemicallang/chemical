// Copyright (c) Chemical Language Foundation 2026.
//
// Additive metadata describing one lowering-time runtime safety check
// (bounds / overflow / div-zero / div-overflow / shift / enum / other).
// The descriptor is recorded when `MIRLowerer::emit_abort_unless` emits the
// check branch so the post-CFG check-elision pass (A1.4) can prove it
// redundant against A1.3 range facts and rewrite the branch in place.

#pragma once

#include "MIRTypes.h"
#include "MIRInstruction.h"

#include <cstdint>
#include <string>

namespace mir {

enum class MIRCheckKind : uint8_t {
    Bounds = 0,
    Overflow,
    DivZero,
    DivOverflow,
    Shift,
    Enum,
    Uninit,
    Alloc,
    CallMoved,
    Other,
};

enum class MIRCheckProofKind : uint8_t {
    None = 0,
    Bounds,
    OverflowBinary,
    OverflowNeg,
    DivZero,
    DivOverflow,
    ShiftNonNeg,
    ShiftRange,
};

enum class MIRCheckStatus : uint8_t { Pending = 0, Eliminated = 1, Kept = 2 };

enum class MIRCheckReason : uint8_t {
    Pending = 0,
    ProvenBounds,
    ProvenOverflowAdd,
    ProvenOverflowSub,
    ProvenOverflowMul,
    ProvenOverflowNeg,
    ProvenDivNonzero,
    ProvenDivSafe,
    ProvenShiftAmount,
    ProvenConditionKnownTrue,
    ProvenConditionRelation,
    KeptNoProof,
    KeptAnalysisBailed,
    KeptAnalysisUnavailable,
    KeptDisabled,
    KeptUnsupportedKind,
    KeptRewriteMismatch,
    KeptUnreachable,
};

struct MIRCheckSite {
    MIRCheckKind kind = MIRCheckKind::Other;
    MIRCheckStatus status = MIRCheckStatus::Pending;
    MIRCheckProofKind proof = MIRCheckProofKind::None;
    MIRCheckReason reason = MIRCheckReason::Pending;

    uint32_t condbr_inst = MIR_INVALID_ID;
    uint32_t fail_call_inst = MIR_INVALID_ID;
    BlockId ok_block = MIR_NULL;
    BlockId abort_block = MIR_NULL;

    ValueId condition = MIR_INVALID_ID;
    ValueId lhs = MIR_INVALID_ID;    // overflow/div lhs, shift amount
    ValueId rhs = MIR_INVALID_ID;    // overflow/div rhs
    ValueId result = MIR_INVALID_ID; // arithmetic result (overflow/neg)
    ValueId index = MIR_INVALID_ID;  // bounds index
    ValueId len = MIR_INVALID_ID;    // bounds length

    TypeId type = MIR_INVALID_ID;
    MIRBinaryOp binop = MIRBinaryOp::Add;
    uint32_t arith_inst = MIR_INVALID_ID;
    uint32_t source_index = 0xFFFFu; // MIR_NO_SOURCE

    /**
     * Compact `key=value` fact/evidence text. Populated only when a report
     * (`--bce-report` / `--check-report`) is requested, so the default compile
     * path allocates nothing per check.
     */
    std::string abstract_fact;
};

/** Proof operands supplied by the check-emission site (internal lowering detail). */
struct MIRCheckProofSpec {
    MIRCheckKind kind = MIRCheckKind::Other;
    bool kind_explicit = false;
    MIRCheckProofKind proof = MIRCheckProofKind::None;
    ValueId lhs = MIR_INVALID_ID;
    ValueId rhs = MIR_INVALID_ID;
    ValueId result = MIR_INVALID_ID;
    ValueId index = MIR_INVALID_ID;
    ValueId len = MIR_INVALID_ID;
    TypeId type = MIR_INVALID_ID;
    MIRBinaryOp binop = MIRBinaryOp::Add;
};

const char* mir_check_kind_name(MIRCheckKind kind);
const char* mir_check_reason_name(MIRCheckReason reason);

} // namespace mir
