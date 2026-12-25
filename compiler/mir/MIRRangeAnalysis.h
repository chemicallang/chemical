// Copyright (c) Chemical Language Foundation 2025.
//
// Sparse interval + difference-constraint analysis over MIR values/places.
// AST-free, target-free and deterministic: it reads only the MIR module type
// table, constant pool, function instructions/blocks and the operands. The
// result is published through MIRFacts (optional field / accessor) for later
// bounds/overflow/div/shift check elimination (A1.4).
//
// Soundness contract: every fact exposed by this header is a conservative
// over-approximation of the runtime value at the queried point. Unknown or
// unsupported operations degrade to the type's full range / Top; loop headers
// are widened and capped; an aborted analysis exposes no facts. No fact is
// derived from AST/target/LLVM data or from an unproven assumption about
// integer overflow.

#pragma once

#include "MIRModule.h"

#include <cstdint>
#include <vector>

namespace mir {

// ── integer types and interval domain ──────────────────────────────────────

/** Integer classification extracted from the MIR type table. */
struct MIRIntTypeInfo {
    bool known = false;
    bool is_unsigned = true;
    uint8_t bits = 0; // 1..64 when known; >64 (i128/u128) is conservatively unknown
    bool is_bool = false;
};

/**
 * Extract signedness/width for a MIR integer or bool type. Widths wider than
 * 64 bits (i128/u128) are reported as unknown so no unsound bound is invented.
 */
bool miri_int_type_info(const MIRTypeTable& types, TypeId type, MIRIntTypeInfo& out);

/**
 * Inclusive integer interval. `lo_bits`/`hi_bits` are canonical 64-bit bit
 * patterns: for signed types they hold the sign-extended two's-complement value
 * (so full i64 bounds are representable without undefined signed overflow);
 * for unsigned types they hold the unsigned value (supporting u64 full range).
 *
 *   Kind::Top      = unknown (no usable type range)
 *   Kind::Empty    = bottom (unreachable)
 *   Kind::Interval = inclusive [lo, hi] with lo <= hi
 */
struct MIRIntRange {
    enum class Kind : uint8_t { Empty = 0, Top = 1, Interval = 2 };

    Kind kind = Kind::Top;
    bool is_unsigned = true;
    uint8_t bits = 0;
    uint64_t lo_bits = 0;
    uint64_t hi_bits = 0;

    static MIRIntRange top();
    static MIRIntRange empty();
    static MIRIntRange full(bool is_unsigned, uint8_t bits);
    static MIRIntRange constant_u64(uint64_t value, bool is_unsigned, uint8_t bits);
    static MIRIntRange constant_i64(int64_t value, bool is_unsigned, uint8_t bits);
    static MIRIntRange constant_raw(uint64_t raw_bits, bool is_unsigned, uint8_t bits);

    bool is_top() const { return kind == Kind::Top; }
    bool is_empty() const { return kind == Kind::Empty; }
    bool is_interval() const { return kind == Kind::Interval; }
    bool is_full() const;
    bool is_constant() const;
    bool constant_u64(uint64_t& out) const;
    bool constant_i64(int64_t& out) const;
    bool contains_zero() const;
    bool contains_unsigned(uint64_t v) const;
    bool contains_signed(int64_t v) const;

    bool operator==(const MIRIntRange& other) const;
    bool operator!=(const MIRIntRange& other) const { return !(*this == other); }
};

MIRIntRange miri_range_join(const MIRIntRange& a, const MIRIntRange& b);
MIRIntRange miri_range_intersect(const MIRIntRange& a, const MIRIntRange& b);

/** True when mathematical a+b (etc.) fits the target type for every value in the ranges. */
bool miri_add_would_not_overflow(const MIRIntRange& a, const MIRIntRange& b,
                                 const MIRIntTypeInfo& target);
bool miri_sub_would_not_overflow(const MIRIntRange& a, const MIRIntRange& b,
                                 const MIRIntTypeInfo& target);
bool miri_mul_would_not_overflow(const MIRIntRange& a, const MIRIntRange& b,
                                 const MIRIntTypeInfo& target);
bool miri_neg_would_not_overflow(const MIRIntRange& a, const MIRIntTypeInfo& target);
/** True when division/remainder is defined for every value in the ranges. */
bool miri_division_safe(const MIRIntRange& numerator, const MIRIntRange& divisor,
                        const MIRIntTypeInfo& target);
/** True when every value in the shift-amount range is in [0, target.bits). */
bool miri_shift_amount_safe(const MIRIntRange& amount, const MIRIntTypeInfo& target);

// ── value facts ─────────────────────────────────────────────────────────────

/** Per-value facts. Missing/default facts are unknown/Top; booleans default false. */
struct MIRValueFact {
    /** Integer/bool range; Top for non-integer, unknown-width or unknown values. */
    MIRIntRange range;
    /** True only when proven non-zero (int != 0 or pointer non-null). */
    bool nonzero = false;
    /** True only when proven non-null (pointer/reference/address). */
    bool nonnull = false;
    /** True only when proven to be the null pointer/value. */
    bool is_null = false;
    /**
     * Largest guaranteed power-of-two divisor of the value's address/integer
     * (0 = no alignment claim). A value aligned to 8 is also aligned to 4, 2, 1.
     */
    uint32_t alignment = 0;
    /** True for an integer singleton range or a known null pointer. */
    bool known_constant = false;

    static MIRValueFact unknown();
    bool operator==(const MIRValueFact& other) const;
    bool operator!=(const MIRValueFact& other) const { return !(*this == other); }
};

struct MIRPlaceFact {
    MIRValueFact fact;
    /** Value whose fact currently flows into this place (MIR_INVALID_ID = none). */
    ValueId source_value = MIR_INVALID_ID;
    bool operator==(const MIRPlaceFact& other) const {
        return fact == other.fact && source_value == other.source_value;
    }
    bool operator!=(const MIRPlaceFact& other) const { return !(*this == other); }
};

/**
 * Difference constraints over a capped set of integer values plus a synthetic
 * zero node: `bound(a,b,c)` means `a - b <= c` (equivalently a <= b + c).
 * Rows/columns are stored in sorted node order; `bounds` is row-major, and
 * `INT64_MAX` is the no-constraint sentinel.
 */
struct MIRDiffState {
    static constexpr ValueId Zero = 0xFFFFFFFEu;
    static constexpr int64_t Inf = INT64_MAX;

    std::vector<ValueId> nodes;
    std::vector<int64_t> bounds;

    MIRDiffState();
    void reset();
    uint32_t node_count() const;
    int find_node(ValueId v) const;
    int64_t bound_at(int row, int col) const;
    int64_t bound(ValueId a, ValueId b) const; // Inf when absent
    bool proves_constraint(ValueId a, ValueId b, int64_t c) const;

    /** Insert a sorted node if the configured cap allows; returns node presence. */
    bool ensure_node(ValueId v, uint32_t max_value_nodes);
    /** Add `a - b <= c` and incrementally close; false if the system becomes inconsistent. */
    bool add_constraint(ValueId a, ValueId b, int64_t c);
    /** Recompute transitive closure (Floyd-Warshall, saturated). */
    bool close();
    bool operator==(const MIRDiffState& other) const;
    bool operator!=(const MIRDiffState& other) const { return !(*this == other); }
};

/** Facts at one program point: SSA value facts + place facts + diff constraints. */
struct MIRRangeState {
    bool infeasible = false;
    std::vector<std::pair<ValueId, MIRValueFact>> values; // sorted by ValueId
    std::vector<std::pair<PlaceId, MIRPlaceFact>> places; // sorted by PlaceId
    MIRDiffState diff;

    MIRRangeState();
    const MIRValueFact* find_value(ValueId v) const;
    const MIRPlaceFact* find_place(PlaceId p) const;
    bool diff_proves(ValueId a, ValueId b, int64_t c) const;
    bool operator==(const MIRRangeState& other) const;
    bool operator!=(const MIRRangeState& other) const { return !(*this == other); }
};

// ── analysis result ────────────────────────────────────────────────────────

struct MIRRangeAnalysisOptions {
    /** Block-entry updates before interval widening kicks in. */
    uint32_t join_threshold = 8;
    /** Hard per-block update cap; beyond it the block entry is forced to Top. */
    uint32_t max_block_updates = 32;
    /** Maximum tracked value nodes in the difference-constraint graph. */
    uint32_t max_diff_nodes = 16;
    /** Hard worklist pop cap; exceeding it aborts the analysis conservatively. */
    uint32_t max_pops = 200000;
};

struct MIRRangeAnalysisStats {
    uint32_t blocks = 0;
    uint32_t instructions = 0;
    uint32_t values = 0;
    uint32_t worklist_pops = 0;
    uint32_t join_updates = 0;
    uint32_t widen_events = 0;
    uint32_t widened_blocks = 0;
    uint32_t capped_blocks = 0;
    uint32_t diff_node_cap_hits = 0;
    bool bailed_out = false;
    uint64_t elapsed_nanoseconds = 0; // telemetry only; excluded from content_hash
};

struct MIRRangeBlockInfo {
    bool reachable = false;
    MIRRangeState entry;
    MIRRangeState exit;
};

/**
 * Result of `compute_range_facts(module, function, out)`. Facts are
 * flow-sensitive at block boundaries; `facts_at_inst` replays the enclosing
 * block from its entry state to the queried instruction (before it executes).
 * `values` holds each value's sound definition fact (valid at every use);
 * guarded refinements are available through the `_at` query helpers.
 */
struct MIRRangeFacts {
    bool computed = false;
    bool bailed_out = false;
    std::vector<MIRValueFact> values; // by ValueId; unknown if not defined on a reachable path
    std::vector<MIRRangeBlockInfo> blocks; // by function.blocks index
    std::vector<uint32_t> block_of_inst; // by instruction index -> block index, or MIR_INVALID_ID
    MIRRangeAnalysisOptions options; // options used (needed for exact replay)
    MIRRangeAnalysisStats stats;

    /** Definition fact for `v` (unknown when out of range/undefined). */
    const MIRValueFact& value_fact(ValueId v) const;
    bool range_of(ValueId v, MIRIntRange& out) const;
    bool known_int_value(ValueId v, int64_t& out) const;
    bool known_uint_value(ValueId v, uint64_t& out) const;
    bool proves_nonzero(ValueId v) const;
    bool proves_nonnull(ValueId v) const;
    bool proves_aligned(ValueId v, uint32_t alignment) const;
    bool proves_in_bounds(ValueId index, ValueId len) const;

    /**
     * State immediately before instruction `inst`; false if unreachable /
     * invalid / bailed. The module/function arguments are the same ones the
     * facts were computed for and are used only to replay the enclosing block
     * from its stored entry state (facts carry no dangling pointers).
     */
    bool facts_at_inst(const MIRModule& module, const MIRFunction& function,
                       uint32_t inst, MIRRangeState& out) const;
    bool facts_valid_at(uint32_t inst) const;

    bool value_fact_at(const MIRModule& module, const MIRFunction& function,
                       uint32_t inst, ValueId v, MIRValueFact& out) const;
    bool range_of_at(const MIRModule& module, const MIRFunction& function,
                     uint32_t inst, ValueId v, MIRIntRange& out) const;
    bool proves_nonzero_at(const MIRModule& module, const MIRFunction& function,
                           uint32_t inst, ValueId v) const;
    bool proves_nonnull_at(const MIRModule& module, const MIRFunction& function,
                           uint32_t inst, ValueId v) const;
    bool proves_aligned_at(const MIRModule& module, const MIRFunction& function,
                           uint32_t inst, ValueId v, uint32_t alignment) const;
    bool relation_holds_at(const MIRModule& module, const MIRFunction& function,
                           uint32_t inst, ValueId a, ValueId b, MIRBinaryOp pred) const;
    bool proves_in_bounds_at(const MIRModule& module, const MIRFunction& function,
                             uint32_t inst, ValueId index, ValueId len) const;

    /** Proof queries for A1.4 check elimination at `inst` (state before inst). */
    bool proves_no_overflow_at(const MIRModule& module, const MIRFunction& function,
                               uint32_t inst) const;
    bool add_would_not_overflow_at(const MIRModule& module, const MIRFunction& function,
                                   uint32_t inst) const;
    bool sub_would_not_overflow_at(const MIRModule& module, const MIRFunction& function,
                                   uint32_t inst) const;
    bool mul_would_not_overflow_at(const MIRModule& module, const MIRFunction& function,
                                   uint32_t inst) const;
    bool neg_would_not_overflow_at(const MIRModule& module, const MIRFunction& function,
                                   uint32_t inst) const;
    bool proves_div_safe_at(const MIRModule& module, const MIRFunction& function,
                            uint32_t inst) const;
    bool proves_shift_safe_at(const MIRModule& module, const MIRFunction& function,
                              uint32_t inst) const;

    /** Deterministic FNV-1a hash of the fact content (timing/stats excluded). */
    uint64_t content_hash() const;
};

/**
 * Analyze one function. `options` is optional (tests use it to exercise the
 * widening/cap paths); the default parameters are deterministic and bounded.
 * The helper is not invoked implicitly by `compute_function_facts`.
 */
void compute_range_facts(const MIRModule& module, const MIRFunction& function,
                         MIRRangeFacts& out,
                         const MIRRangeAnalysisOptions& options = {});

} // namespace mir
