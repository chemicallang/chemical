// Copyright (c) Chemical Language Foundation 2026.
//
// A1.26 internal layout facts + opt-in layout solver.
//
// This is analysis-only machinery for future opt-in/new types. It is NOT
// consulted by MIRTypeBuilder, compute_aggregate_layout, the C emitter or the
// LLVM emitter, and it never mutates MIRTypeTable or any public layout/ABI.
// Existing types keep their current layout byte-for-byte:
//
//   Option<&T>     16/8   (not 8), Option<Box<T>> 16/8, Option<*T> 16/8,
//   Option<string> 40/8,  function 80/16, Option<function> 96/16,
//   enums/variants keep their fixed i32 tag, @repr("C")/packed/transparent
//   unchanged.
//
// Facts published here are:
//   * versioned per-TypeId structural layout facts: size, alignment, field
//     count / names / offsets / sizes / padding, array stride, packed /
//     transparent / explicit-alignment metadata, variant tag metadata,
//     copy/freeze/interior-mutability/recursive/volatile classification;
//   * conservative niche/validity facts: unused valid bit patterns for bool,
//     non-null references, recognised non-null Box-like wrappers and
//     explicitly supplied finite-enum/integer range hints. Unknown/Opaque,
//     raw pointers, floats, functions, arrays, named aggregates (including
//     erased @repr("C")/FFI types), volatile members and recursive/cyclic or
//     depth-capped types contribute no niche.
//
// The solver (`solve_type_layout`, `solve_option_layout`) computes a
// hypothetical layout without touching the type table. Default options
// (enable_niches=false, enable_reference_nonnull_abi=false) reproduce the
// current tagged layout exactly. With niches enabled it models tagless
// `Option<T>`-like wrappers (e.g. Option<&T>/Option<Box<T>> -> 8/8 on LP64)
// for future opt-in/new types only.
//
// MIR records an enum as a 4-byte signed Int and does not retain its member
// list, and does not record @repr("C") (see MIRAliasFacts.h limitations).
// Therefore finite-enum niches require an explicit MIRLayoutHint, and every
// named aggregate is conservatively treated as no-niche so FFI/C-repr types
// cannot accidentally gain validity assumptions.
//
// `content_hash()` and `serialize()` are deterministic (FNV-1a over numeric
// facts + names, no addresses/timing) for future cache hashing / snapshot
// locking.

#pragma once

#include "MIRModule.h"
#include "MIRTypeTable.h"

#include <cstdint>
#include <string>
#include <vector>

namespace mir {

/** Version of the published facts/solver schema. */
inline constexpr uint32_t MIR_LAYOUT_FACTS_VERSION = 1u;

/** Layout representation marker observable from MIR. `@repr("C")` is erased
 *  into Default by the front end; named aggregates never receive niches. */
enum class MIRLayoutReprKind : uint8_t {
    Default = 0,
    Packed = 1,
    Transparent = 2,
};

/** What validity information is proven for a type's value bits. */
enum class MIRValidityKind : uint8_t {
    Unknown = 0,
    Bool,
    IntegerRange,
    FiniteEnum,
    NonNullPointer,
};

/** Niche classification: what unused valid bit pattern a type has. */
enum class MIRNicheKind : uint8_t {
    None = 0,
    BoolInvalidValues, // bool: 0/1 valid, 2..255 invalid
    NonNullReference,  // &T / &mut T: null pattern invalid
    NonNullBox,        // recognised Box/NonNull/Unique/Arc/Rc-like wrapper
    FiniteEnum,        // explicit enum hint with unused discriminant values
    IntegerRange,      // explicit/proved integer range with unused values
};

const char* mir_layout_repr_name(MIRLayoutReprKind kind);
const char* mir_validity_kind_name(MIRValidityKind kind);
const char* mir_niche_kind_name(MIRNicheKind kind);

/** Inclusive scalar validity range. Width is the storage width in bits
 *  (1..64; wider integers stay Unknown). Signed and unsigned endpoints are
 *  kept separately so full i64/u64 ranges are representable without UB. */
struct MIRLayoutRange {
    bool known = false;
    uint32_t bits = 0;
    bool is_unsigned = false;
    int64_t signed_lo = 0;
    int64_t signed_hi = 0;
    uint64_t unsigned_lo = 0;
    uint64_t unsigned_hi = 0;

    bool operator==(const MIRLayoutRange& other) const;
    bool operator!=(const MIRLayoutRange& other) const { return !(*this == other); }
};

/** Validity + niche facts for one type. `valid_value_count` and `niche_count`
 *  are exact for widths <= 63 and saturate at UINT64_MAX otherwise. */
struct MIRNicheFacts {
    MIRValidityKind validity_kind = MIRValidityKind::Unknown;
    bool has_valid_range = false;
    MIRLayoutRange valid_range;
    uint64_t valid_value_count = 0;
    MIRNicheKind kind = MIRNicheKind::None;
    uint64_t niche_count = 0;
    /** A concrete invalid bit pattern usable as a tagless sentinel, when a
     *  contiguous range makes one obvious (e.g. bool 2, enum next value). */
    bool has_niche_value = false;
    uint64_t niche_value_bits = 0;

    bool has_niche() const {
        return kind != MIRNicheKind::None && niche_count > 0;
    }
    bool operator==(const MIRNicheFacts& other) const;
    bool operator!=(const MIRNicheFacts& other) const { return !(*this == other); }
};

/** Explicit opt-in validity input for scalar types (MIR does not retain enum
 *  member counts or proven ranges). Ignored if it does not match the type's
 *  width/signedness. `enum_member_count` without a range assumes dense member
 *  values 0..N-1. */
struct MIRLayoutHint {
    TypeId type = MIR_INVALID_ID;
    bool finite_enum = false;
    uint32_t enum_member_count = 0;
    bool has_valid_range = false;
    MIRLayoutRange valid_range;
};

struct MIRLayoutAnalysisOptions {
    /** Recursion/depth cap (clamped to 1..64). */
    uint32_t max_depth = 32;
    std::vector<MIRLayoutHint> hints;
    /** Extra type ids explicitly treated as non-null Box-like wrappers. */
    std::vector<TypeId> nonnull_wrappers;
};

/** One aggregate field in the published facts. */
struct MIRLayoutFieldFact {
    uint32_t index = 0;
    TypeId type = MIR_INVALID_ID;
    std::string name;
    uint8_t kind = 0;  // MIRFieldKind
    uint8_t flags = 0; // MIRFieldFlags
    uint32_t offset = 0;
    uint32_t size = 0;
    /** Effective alignment (packed -> 1, else max(natural, explicit)). */
    uint32_t alignment = 0;
    uint32_t natural_alignment = 0;
    uint32_t explicit_alignment = 0;
    uint32_t padding_before = 0;
    bool volatile_field = false;

    bool operator==(const MIRLayoutFieldFact& other) const;
    bool operator!=(const MIRLayoutFieldFact& other) const { return !(*this == other); }
};

/** Versioned layout facts for one TypeId. */
struct MIRLayoutFacts {
    uint32_t version = MIR_LAYOUT_FACTS_VERSION;
    TypeId type = MIR_INVALID_ID;
    std::string type_name;
    MIRTypeKind kind = MIRTypeKind::Opaque;
    uint8_t flags = 0;
    uint8_t int_kind = 0;
    bool is_signed = false;
    bool complete = false;
    bool size_known = false;
    bool alignment_known = false;
    uint32_t size = 0;
    uint32_t alignment = 0;

    uint32_t field_count = 0;
    std::vector<MIRLayoutFieldFact> fields;
    uint32_t padding_bytes = 0;

    MIRLayoutReprKind repr = MIRLayoutReprKind::Default;
    bool packed = false;
    bool transparent = false;
    uint32_t explicit_alignment = 0;

    bool copy = false;
    bool freeze = false;
    bool interior_mutability = false;
    bool volatile_field = false;
    bool recursive = false;
    bool depth_capped = false;

    bool is_array = false;
    TypeId element_type = MIR_INVALID_ID;
    uint32_t array_length = 0;
    uint32_t element_size = 0;
    uint32_t element_alignment = 0;
    uint32_t array_stride = 0;

    bool has_variant_tag = false;
    TypeId variant_tag_type = MIR_INVALID_ID;
    uint32_t variant_tag_offset = 0;
    uint32_t variant_tag_size = 0;
    uint32_t variant_tag_alignment = 0;
    uint32_t variant_case_count = 0;

    /** Analysis-only niche/validity facts; never applied to existing layouts. */
    MIRNicheFacts niche;

    bool has_niche() const { return niche.has_niche(); }
    bool operator==(const MIRLayoutFacts& other) const;
    bool operator!=(const MIRLayoutFacts& other) const { return !(*this == other); }

    /** Deterministic FNV-1a hash over the published facts (no timing). */
    uint64_t content_hash() const;
    /** Deterministic compact serialization (no addresses/timing). */
    std::string serialize() const;
};

/** Module-level snapshot: explicit opt-in only (never run per emission). */
struct MIRModuleLayoutFacts {
    uint32_t version = MIR_LAYOUT_FACTS_VERSION;
    std::vector<MIRLayoutFacts> types;

    uint64_t content_hash() const;
    std::string serialize() const;
};

/**
 * Compute facts for `type` in `module`. Returns true when the type record and
 * its directly referenced layout are complete; `out` is still populated
 * (conservatively, no niche) when false. Never mutates the type table.
 */
bool compute_layout_facts(const MIRModule& module, TypeId type,
                          MIRLayoutFacts& out,
                          const MIRLayoutAnalysisOptions* options = nullptr);

/** Explicit module-wide snapshot in type-id order. */
void compute_module_layout_facts(const MIRModule& module,
                                 MIRModuleLayoutFacts& out,
                                 const MIRLayoutAnalysisOptions* options = nullptr);

/** Solver options. Defaults are byte-identical to the current layout. */
struct MIRLayoutSolverOptions {
    /** Enable niche-based tagless layout for hypothetical new wrappers. */
    bool enable_niches = false;
    /** Permit the non-null reference niche to be used. References are already
     *  non-null by language contract, but the ABI/reference layout stays
     *  unchanged unless this explicit opt-in is set. */
    bool enable_reference_nonnull_abi = false;
    uint32_t max_depth = 32;
    std::vector<MIRLayoutHint> hints;
    /** Extra type ids explicitly opted in as non-null Box-like wrappers. */
    std::vector<TypeId> nonnull_wrappers;
};

/** Hypothetical layout plan; never written back into the type table. */
struct MIRLayoutPlan {
    uint32_t version = MIR_LAYOUT_FACTS_VERSION;
    /** For Option-like plans: the payload type. For type plans: the type. */
    TypeId type = MIR_INVALID_ID;
    TypeId payload_type = MIR_INVALID_ID;
    bool option_like = false;
    bool declined = false;
    bool complete = false;
    bool size_known = false;
    bool alignment_known = false;
    /** True when the plan has an explicit i32 tag. */
    bool tagged = false;
    bool uses_niche = false;
    MIRNicheKind niche_kind = MIRNicheKind::None;
    uint64_t niche_count = 0;
    bool niche_value_known = false;
    uint64_t niche_value_bits = 0;
    uint32_t size = 0;
    uint32_t alignment = 0;
    uint32_t payload_offset = 0;
    uint32_t payload_size = 0;
    uint32_t payload_alignment = 0;
    uint32_t tag_offset = 0;
    uint32_t tag_size = 0;
    uint32_t tag_alignment = 0;
    uint32_t field_count = 0;

    bool operator==(const MIRLayoutPlan& other) const;
    bool operator!=(const MIRLayoutPlan& other) const { return !(*this == other); }
    uint64_t content_hash() const;
    std::string serialize() const;
};

/**
 * Solve the hypothetical layout of an existing/new TypeId from facts. This is
 * a read-only view of its current layout; it never applies niches to an
 * existing type (opt-in/new types get a new TypeId/module, and wrappers use
 * `solve_option_layout`). Unknown/Opaque/unsupported types are declined.
 */
bool solve_type_layout(const MIRModule& module, TypeId type,
                       const MIRLayoutSolverOptions& options,
                       MIRLayoutPlan& out);

/**
 * Solve the hypothetical layout of a new `Option<T>`-like tagged wrapper
 * (2 cases: payload T and unit). Defaults reproduce the current MIR variant
 * layout (`{ i32 tag; union { payload; unit; } }`). With niches enabled and a
 * usable payload niche, the wrapper is tagless and reuses the niche as the
 * absent-case sentinel. Deterministic, cycle/depth guarded, conservative.
 */
bool solve_option_layout(const MIRModule& module, TypeId payload_type,
                         const MIRLayoutSolverOptions& options,
                         MIRLayoutPlan& out);

} // namespace mir
