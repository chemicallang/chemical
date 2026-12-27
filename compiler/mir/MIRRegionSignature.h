// Copyright (c) Chemical Language Foundation 2025.
//
// Region signatures (S4.2). These are built from declarations before body
// lowering and are read by MIRBorrowCheck. Region ids are per-function: they
// never enter MIRTypeRecord (types stay lifetime-erased).
//
// See lang/docs/safety-implementation-plan.md §6.4 and §7.

#pragma once

#include "MIRTypes.h"

#include <cstdint>
#include <string_view>
#include <utility>
#include <vector>

namespace mir {

using MIRRegionId = uint32_t;

/** `'static`: outlives every function-local region. */
constexpr MIRRegionId MIR_REGION_STATIC = 0;
/** An elided `&self`/`&T` region; the borrow checker allocates a fresh var. */
constexpr MIRRegionId MIR_REGION_ELIDED = 0xFFFFFFFEu;

/**
 * Origin bit numbering (A1.1 additive origin masks).
 *
 * Bits are canonical across the compiler:
 *   bit 0              = static origin (`MIR_ORIGIN_STATIC_BIT`)
 *   bits 1 .. P        = parameter origins, one per function parameter
 *                        (`origin_param_bit(i)` = 1 + i)
 *   bits P+1 ..        = function-local root origins, allocated on demand
 *                        (`origin_local_bit(P, local_index)` = 1 + P + local_index)
 *
 * Masks are dynamic bitsets (`words` is canonical: trailing zero words are
 * removed), so functions with more than 64 origins are safe. An out-of-range
 * test/clear is harmless; setting a high bit grows the mask.
 */
using MIROriginBit = uint32_t;
constexpr MIROriginBit MIR_ORIGIN_STATIC_BIT = 0;
constexpr MIROriginBit MIR_ORIGIN_PARAM_BASE = 1;

inline MIROriginBit origin_param_bit(uint32_t param_index) {
    return MIR_ORIGIN_PARAM_BASE + param_index;
}

inline MIROriginBit origin_local_base(uint32_t param_count) {
    return MIR_ORIGIN_PARAM_BASE + param_count;
}

inline MIROriginBit origin_local_bit(uint32_t param_count, uint32_t local_index) {
    return origin_local_base(param_count) + local_index;
}

/** Dynamic bitset of origin bits. Deterministic, copyable, safe over >64 bits. */
class MIROriginMask {
public:
    MIROriginMask() = default;

    static MIROriginMask for_bit(MIROriginBit bit);
    static MIROriginMask static_origin() { return for_bit(MIR_ORIGIN_STATIC_BIT); }
    static MIROriginMask from_words(const std::vector<uint64_t>& words);

    bool empty() const { return words_.empty(); }
    uint32_t word_count() const { return static_cast<uint32_t>(words_.size()); }
    const std::vector<uint64_t>& words() const { return words_; }
    std::vector<uint64_t>& words() { return words_; }

    bool test(MIROriginBit bit) const;
    void set(MIROriginBit bit);
    void clear(MIROriginBit bit);

    void unite(const MIROriginMask& other);
    void intersect(const MIROriginMask& other);
    /** True when every bit in `other` is also set in this mask. */
    bool contains_bits(const MIROriginMask& other) const;
    /** True when every bit in this mask is also set in `other`. */
    bool subset_of(const MIROriginMask& other) const { return other.contains_bits(*this); }
    bool intersects(const MIROriginMask& other) const;
    bool equal(const MIROriginMask& other) const;
    uint64_t hash() const;
    /** Append the canonical words (trailing zeros trimmed) to `out`. */
    void serialize_words(std::vector<uint64_t>& out) const;

    bool operator==(const MIROriginMask& other) const { return equal(other); }
    bool operator!=(const MIROriginMask& other) const { return !equal(other); }

private:
    void trim();
    std::vector<uint64_t> words_;
};

/** Per-parameter escape summary for audit-gated trusted wrappers (A1.27). */
enum class MIRParamEscape : uint8_t {
    Unspecified = 0,
    /** The parameter is not retained past the call. */
    NoEscape = 1,
    /** The parameter may escape only through the returned reference. */
    ReturnsScope = 2,
};

/** Source of the additive origin-mask summary (A1.2 metadata / legacy regions). */
enum class MIROriginContract : uint8_t {
    /** No origin-mask summary (synthetic/legacy signature path). */
    None = 0,
    /** Explicit lifetime/region syntax: masks derived from regions/outlives. */
    ExistingLifetime = 1,
    /** No binder/@from: conservative union of listed reference parameters. */
    InferredUnion = 2,
    /** `@from(...)`: exact listed parameter origins (+ static iff listed). */
    ExplicitFrom = 3,
};

/**
 * One reference-carrying field of an aggregate parameter (S4.2b).
 *
 * `field_name` is the interned name constant the field-access instructions
 * use, so the borrow checker can key its field facts exactly like a source
 * `p.field` access. `region` is the declared lifetime argument that field's
 * reference uses (resolved through the parameter type's lifetime args), and
 * `variance` records whether that use is covariant/invariant.
 */
struct MIRParamPathStep {
    /** Field-name constant for a field step, or MIR_INVALID_ID. */
    ConstantId field = MIR_INVALID_ID;
    /** Constant array index for an index step, or MIR_INVALID_ID. */
    uint32_t index = MIR_INVALID_ID;
    bool is_index = false;
};

struct MIRParamFieldRegion {
    uint32_t field_index = MIR_INVALID_ID;
    ConstantId field_name = MIR_INVALID_ID;
    /** Full root-to-leaf field/index path for a nested aggregate leaf. */
    std::vector<MIRParamPathStep> path;
    MIRRegionId region = MIR_INVALID_ID;
    MIRVariance variance = MIRVariance::Bivariant;
};

/**
 * One function's region signature.
 *
 * Region ids 1..lifetime_param_count are the declared lifetime parameters in
 * declaration order. `MIR_REGION_STATIC` and `MIR_REGION_ELIDED` are reserved.
 * `MIR_INVALID_ID` means "no region" (a by-value parameter, or a non-reference
 * return).
 */
struct MIRRegionSignature {
    uint32_t lifetime_param_count = 0;
    /** One entry per function parameter (the receiver is included when present). */
    std::vector<MIRRegionId> param_regions;
    MIRRegionId return_region = MIR_INVALID_ID;
    /** `first` outlives `second` (`where 'a: 'b`). */
    std::vector<std::pair<MIRRegionId, MIRRegionId>> outlives;
    /**
     * Per parameter, the reference fields of an aggregate type and the
     * declared region each one carries (S4.2b). Empty for non-aggregate
     * parameters and for aggregates without lifetime-parameterised fields.
     */
    std::vector<std::vector<MIRParamFieldRegion>> param_field_regions;
    /**
     * One byte per parameter: nonzero when the parameter's pointee can store a
     * reference/borrow view (so a higher-ranked callback could retain it).
     * Empty for older signatures, which keep the conservative multi-borrow
     * check.
     */
    std::vector<uint8_t> param_may_retain;
    /**
     * Per parameter, the declared regions that its retaining storage can
     * hold. For `slot: &'a mut &'b T`, `param_regions` is `'a` and this entry
     * is `'b`. Empty means the storage has no named region (an opaque generic
     * or callback), so the call-site region proof cannot use it.
     */
    std::vector<std::vector<MIRRegionId>> param_retain_regions;
    /** HRTB binders recorded for a declaration's own lifetime parameters. */
    std::vector<MIRRegionId> hrtb_binders;
    /**
     * The declared return type contains a `FutureHandle`. The borrow checker
     * seeds caller-owned loans for reference parameters only on such functions;
     * ordinary reference-returning APIs keep their pre-existing inference and
     * avoid treating every raw-pointer helper as a future-frame alias.
     */
    bool future_return = false;

    /**
     * A1.1 additive origin masks. `origin_param_count` is the function's
     * parameter count (the bit-space width used for local roots);
     * `param_origin_masks[i]` is the origin(s) parameter i may carry;
     * `return_origin_mask` is the permitted origin set of the return value;
     * `local_origin_mask` is reserved for any function-local root origin bits
     * recorded by an analysis (empty in declaration summaries; helper
     * `local_origin_bit_mask` allocates local-root bits on demand).
     */
    MIROriginContract origin_contract = MIROriginContract::None;
    uint32_t origin_param_count = 0;
    std::vector<MIROriginMask> param_origin_masks;
    MIROriginMask return_origin_mask;
    MIROriginMask local_origin_mask;

    /**
     * A1.27 audit-gated wrapper escape summary. Additive and empty for every
     * unannotated declaration / synthetic signature; call-site handling only
     * changes behaviour when `has_wrapper_summary()` is true.
     */
    bool trusted_wrapper = false;
    std::vector<uint8_t> wrapper_param_escape;

    bool has_wrapper_summary() const {
        return trusted_wrapper && !wrapper_param_escape.empty();
    }

    /** True when operand/parameter `i` exists and is classified at all. */
    bool param_is_noescape(uint32_t i) const {
        return i < wrapper_param_escape.size() &&
               wrapper_param_escape[i] !=
                   static_cast<uint8_t>(MIRParamEscape::Unspecified);
    }

    bool has_regions() const {
        return lifetime_param_count != 0 || return_region != MIR_INVALID_ID ||
               !param_regions.empty() || !outlives.empty() ||
               !param_field_regions.empty() || !param_may_retain.empty() ||
               !param_retain_regions.empty() || !hrtb_binders.empty() ||
               has_origin_masks() || has_wrapper_summary();
    }

    /** True when this signature carries an origin summary/contract. */
    bool has_origin_masks() const {
        if (origin_contract == MIROriginContract::InferredUnion ||
            origin_contract == MIROriginContract::ExplicitFrom) {
            return true;
        }
        if (!return_origin_mask.empty() || !local_origin_mask.empty()) return true;
        for (const MIROriginMask& mask : param_origin_masks) {
            if (!mask.empty()) return true;
        }
        return false;
    }

    uint32_t local_origin_base() const { return origin_local_base(origin_param_count); }
    bool is_static_origin_bit(MIROriginBit bit) const {
        return bit == MIR_ORIGIN_STATIC_BIT;
    }
    bool is_param_origin_bit(MIROriginBit bit) const {
        return bit >= MIR_ORIGIN_PARAM_BASE && bit < local_origin_base();
    }
    bool is_local_origin_bit(MIROriginBit bit) const {
        return bit >= local_origin_base();
    }
    uint32_t param_index_for_origin_bit(MIROriginBit bit) const {
        return is_param_origin_bit(bit)
                   ? bit - MIR_ORIGIN_PARAM_BASE
                   : MIR_INVALID_ID;
    }
    MIROriginMask static_origin_mask() const { return MIROriginMask::static_origin(); }
    MIROriginMask param_origin_bit_mask(uint32_t param_index) const {
        return MIROriginMask::for_bit(origin_param_bit(param_index));
    }
    /** A mask containing one function-local root bit (base = 1 + params). */
    MIROriginMask local_origin_bit_mask(uint32_t local_index) const {
        return MIROriginMask::for_bit(
            origin_local_bit(origin_param_count, local_index));
    }
    /** Union of all parameter origin bits in the return/param summary. */
    MIROriginMask all_param_origin_bits() const {
        MIROriginMask mask;
        for (uint32_t i = 0; i < origin_param_count; ++i) {
            mask.set(origin_param_bit(i));
        }
        return mask;
    }
    /**
     * Deterministic 64-bit FNV-1a summary hash over the full signature
     * (existing region fields + origin masks/contract), for cache hashing.
     */
    uint64_t summary_hash() const;
    /** Stable origin-mask word serialization (contract + masks, header words). */
    std::vector<uint64_t> serialize_origin_words() const;
    /**
     * Stable wrapper-summary serialization (independent version header). Empty
     * for signatures without a wrapper summary so existing origin-word bytes
     * are unchanged.
     */
    std::vector<uint64_t> serialize_wrapper_summary() const;
};

/**
 * Inputs used to populate the origin mask fields of a signature. Kept free of
 * AST types so MIR tests and the lowering boundary share one implementation.
 */
struct MIRRegionOriginConfig {
    MIROriginContract contract = MIROriginContract::None;
    uint32_t param_count = 0;
    /** Per-parameter "carries a reference/borrow origin" flags. */
    std::vector<uint8_t> param_carries_borrow;
    /** 0-based parameter indices (sorted/unique, from A1.2 metadata). */
    std::vector<uint32_t> source_param_indices;
    bool includes_static = false;
};

/**
 * Populate `param_origin_masks`, `return_origin_mask` and `origin_contract`
 * from `config` and the existing region fields. Does nothing for
 * `MIROriginContract::None`, keeping the legacy `make_region_signature` path
 * unchanged.
 */
void populate_origin_masks(MIRRegionSignature& sig,
                           const MIRRegionOriginConfig& config);

/**
 * Resolve one lifetime *name* to a region id in `lifetime_params`.
 * Returns `MIR_INVALID_ID` for an unknown name. `"static"` is
 * `MIR_REGION_STATIC`; `"elided"`/`"self"` are `MIR_REGION_ELIDED`.
 */
MIRRegionId region_id_for_lifetime(
    const std::vector<std::string_view>& lifetime_params,
    std::string_view name);

/**
 * The pure mapping step: resolve lifetime *names* (the token spelling without
 * the leading quote) to per-function region ids. Unknown names map to
 * `MIR_INVALID_ID` (the front end has already rejected them; this is
 * defensive). `"static"` is `MIR_REGION_STATIC`; `"elided"`/`"self"` are
 * `MIR_REGION_ELIDED`.
 */
MIRRegionSignature make_region_signature(
    const std::vector<std::string_view>& lifetime_params,
    const std::vector<std::string_view>& param_lifetimes,
    std::string_view return_lifetime,
    const std::vector<std::pair<std::string_view, std::string_view>>& outlives);

} // namespace mir
