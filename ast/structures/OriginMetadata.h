// Copyright (c) Chemical Language Foundation 2025.

#pragma once

#include <cstdint>
#include <vector>
#include "std/chem_string_view.h"

class BaseType;

/**
 * Return-origin metadata carried by a FunctionDeclaration (A1.2 frontend
 * handoff to the MIR origin-mask pass in A1.1).
 *
 * The legacy lifetime fields (`ReferenceType::lifetime`, `GenericType::
 * lifetime_args`, `FunctionDeclaration::return_lifetime`, where clauses and
 * `GenericFuncDecl::lifetime_params`) remain the source of truth for
 * `ExistingLifetime` declarations. The metadata below is additive and does not
 * change their behavior.
 */
enum class ReturnOriginKind : uint8_t {
    /**
     * Explicit lifetime syntax is present (or the declaration did not go
     * through source inference): existing lifetime/region semantics apply
     * unchanged.
     */
    ExistingLifetime = 0,
    /**
     * No lifetime binders and no `@from`: the return borrow's origin is the
     * conservative union of every reference/borrow-carrying parameter listed
     * in `source_param_indices`.
     */
    InferredUnion = 1,
    /**
     * `@from(...)` explicitly narrowed the return origin to the listed
     * parameters (`source_param_indices`) and/or `'static`
     * (`includes_static`). This must not be widened to the inferred union.
     */
    ExplicitFrom = 2,
};

struct FunctionOriginMetadata {
    /** Origin model for this function's return value. */
    ReturnOriginKind kind = ReturnOriginKind::ExistingLifetime;

    /**
     * True once the metadata has been resolved/validated by the frontend
     * (parser for `@from`, TypeVerify for inferred unions).
     */
    bool resolved = false;

    /**
     * `@from(...)` contained the `static` origin. Only meaningful for
     * `ExplicitFrom` (false for inferred unions and legacy lifetimes).
     */
    bool includes_static = false;

    /**
     * An `@from(...)` annotation was attached. Kept for quick checks and for
     * distinguishing an explicit empty/invalid annotation while parsing.
     */
    bool from_annotation = false;

    /**
     * The parser recorded explicit lifetime syntax on this declaration
     * (function lifetime binders, written reference/generic lifetime names,
     * or a `: 'self T` return-lifetime prefix). Preserved on copies so
     * generic instantiations keep the same classification.
     */
    bool uses_explicit_lifetime_syntax = false;

    /**
     * Internal parser state: the `@from` annotation already reported an
     * argument/placement error, so resolution must not emit cascading errors.
     * Not part of the A1.1 handoff contract.
     */
    bool annotation_had_error = false;

    /**
     * 0-based indices into `FunctionDeclaration::params`, sorted ascending and
     * unique. Populated for `ExplicitFrom` (the listed parameter origins) and
     * `InferredUnion` (every reference/borrow-carrying parameter). Empty for
     * `ExistingLifetime` (legacy lifetime fields are authoritative).
     */
    std::vector<uint32_t> source_param_indices;

    /**
     * Raw `@from(...)` argument spellings while the annotation is parsed
     * before the parameter list exists. Cleared by parser resolution; not part
     * of the A1.1 handoff contract.
     */
    std::vector<chem::string_view> raw_from_args;

    inline bool is_explicit_from() const {
        return kind == ReturnOriginKind::ExplicitFrom;
    }

    inline bool is_inferred_union() const {
        return kind == ReturnOriginKind::InferredUnion;
    }
};

/**
 * True when `type` is a reference/borrow-carrying type: a direct reference,
 * a borrow view (span/mut_span/string_view/str/FutureHandle/...), a generic
 * with lifetime arguments, or an aggregate/array carrying one of those.
 * Used by the frontend origin metadata and `@from` validation.
 */
bool origin_type_carries_borrow(BaseType* type);

/**
 * True when `type` mentions an explicitly written lifetime (direct reference
 * lifetime, generic lifetime argument, or nested aggregate field/argument).
 * Synthetic `elided` names assigned by elision are ignored.
 */
bool origin_type_has_written_lifetime(BaseType* type);

