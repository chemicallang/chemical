// Copyright (c) Chemical Language Foundation 2026.

#pragma once

#include <cstdint>
#include <vector>
#include "std/chem_string_view.h"

/**
 * A1.27 per-parameter escape classification for audit-gated trusted wrappers.
 *
 * The classification is only meaningful when the declaration carries
 * `@trusted_wrapper` and its module/path/qualified name is present in the
 * committed allowlist (`compiler/frontend/TrustedWrapperAudit.h`). The marker
 * is additive: it never changes `is_unsafe`, never exempts a public raw-pointer
 * surface, and is ignored by every unannotated declaration.
 */
enum class WrapperParamEscape : uint8_t {
    Unspecified = 0,
    /** The parameter is only used during the call; it is never retained. */
    NoEscape = 1,
    /** The parameter may escape only through the function's return value. */
    ReturnsScope = 2,
};

struct WrapperEscapeMetadata {
    /** `@trusted_wrapper` was present on the declaration. */
    bool trusted_annotation = false;
    /** At least one `@noescape`/`@returns_scope` annotation was present. */
    bool summary_annotation = false;
    /** The annotation handlers already reported malformed/duplicate args. */
    bool annotation_had_error = false;
    /** A `@noescape(...)` annotation handler ran on this declaration. */
    bool noescape_annotation_seen = false;
    /** A `@returns_scope(...)` annotation handler ran on this declaration. */
    bool returns_scope_annotation_seen = false;
    /** Resolver ran and structural/allowlist validation completed. */
    bool resolved = false;
    /** Allowlist + structural validation passed; summary may be consumed. */
    bool trusted_accepted = false;

    /** Raw annotation argument names collected before parameters are parsed. */
    std::vector<chem::string_view> raw_noescape;
    std::vector<chem::string_view> raw_returns_scope;

    /**
     * Resolved classification, one byte per function parameter (size matches
     * `FunctionDeclaration::params` after successful resolution). Empty on
     * unannotated/failed declarations.
     */
    std::vector<uint8_t> param_escape;

    bool has_summary() const {
        return summary_annotation;
    }
};
