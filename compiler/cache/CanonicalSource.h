// Copyright (c) Chemical Language Foundation 2026.

#pragma once

#include "ContentHash.h"
#include <string>
#include <string_view>

namespace chem::cache {

/**
 * Canonical source hashing policy (A1.15 M1):
 *
 *   raw_hash       = SHA-256 of the exact file bytes (positions, comments and
 *                    whitespace included).
 *   canonical_hash = SHA-256("tokens-v1", token stream) where
 *                    - line comments, block comments and all whitespace or
 *                      newlines outside literals are dropped;
 *                    - tokens are encoded as (kind tag, exact spelling), so
 *                      literal spellings and token contents are preserved;
 *                    - tokens are never merged across a removed block comment
 *                      (a commented split "foo" "bar" differs from "foobar").
 *
 * Comments/whitespace therefore change raw_hash (so M1's whole-job check cache
 * invalidates the edited job, as required for positions/location-sensitive
 * diagnostics) but not canonical_hash. Lexing failure (unterminated block
 * comment/string/char/backtick) yields canonical_ok=false and callers must not
 * use the canonical hash as a soundness basis.
 */
struct CanonicalSourceResult {
    bool canonical_ok = false;
    Hash256 canonical_hash{};
};

/** Hash the canonical token stream of source text. Never throws. */
CanonicalSourceResult canonicalHashBytes(std::string_view source);

/** Read a file and compute raw + canonical hashes. Returns false if unreadable. */
struct SourceHashes {
    bool ok = false;
    Hash256 raw_hash{};
    bool canonical_ok = false;
    Hash256 canonical_hash{};
};

SourceHashes hashSourceFile(const std::string& path);

} // namespace chem::cache
