// Copyright (c) Chemical Language Foundation 2026.

#pragma once

#include <span>

class ASTDiagnoser;
class ASTNode;

namespace chem::safety {

/**
 * A1.14 scoped-closure capture-alias check.
 *
 * Runs over one file's resolved AST after type verification. For every
 * `std::concurrency.scope` / `scoped_run_closure` region it conservatively
 * models the caller-thread body and every worker spawned into that scope as
 * concurrent participants with ordered live intervals. A worker is live from
 * spawn until a recognized direct unconditional `ScopedTask.join()` on its
 * simple local handle (or until scope exit if never joined / escaped /
 * spawned under control flow). Mutable/body access overlaps, borrowed
 * captures that outlive locals declared inside the scope body, and
 * unprovable/erased callback capture provenance are rejected with stable
 * SAFE-SCOPED-* diagnostics.
 *
 * The check is read-only and fail-closed: it never weakens the Send/Sync
 * typing rules and does not rely on MIR lowering preserving capture metadata.
 */
void check_scoped_capture_aliases(std::span<ASTNode*> nodes, ASTDiagnoser& diagnoser);

} // namespace chem::safety
