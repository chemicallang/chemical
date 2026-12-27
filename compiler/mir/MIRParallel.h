// Copyright (c) Chemical Language Foundation 2026.
//
// A1.17 static parallel-loop / `distinct` checks and MIR loop metadata.
// No runtime library or scheduler symbols are introduced here: M1/M2 lower
// accepted loops sequentially and record metadata for M2 vectorization hints.

#pragma once

#include "MIRTypes.h"

#include <cstdint>
#include <span>
#include <vector>

class ASTDiagnoser;
class ASTNode;
class BaseType;
class ForLoop;
class Value;
class ImplementationsIndex;
class CoreNodes;
struct TargetData;

namespace mir {

enum class MIRLoopExec : uint8_t {
    Simd = 1,
    Par = 2,
    ParSimd = 3,
};

/** One accepted par/simd loop record on a MIR function (empty for ordinary loops). */
struct MIRParallelLoop {
    BlockId header = MIR_NULL;
    BlockId latch = MIR_NULL;
    MIRLoopExec kind = MIRLoopExec::Simd;
    uint32_t loop_id = 0;
    bool checkfree_bulk = false;
};

/** Static independence + `distinct` checker for one file's resolved AST. */
void check_parallel_loops(ImplementationsIndex& impls,
                          CoreNodes& core,
                          ASTDiagnoser& diagnoser,
                          const TargetData& target,
                          std::span<ASTNode*> nodes);

/** Call-site disjointness check for `distinct` parameter contracts. */
void check_distinct_call_sites(ImplementationsIndex& impls,
                               CoreNodes& core,
                               ASTDiagnoser& diagnoser,
                               const TargetData& target,
                               std::span<ASTNode*> nodes);

/**
 * True when `base[index]` in a `simd for`/`par simd for` counted loop is
 * statically proven in bounds (fixed array, matching loop index and constant
 * bound <= array length). Used by MIR lowering to omit the redundant fixed-
 * array bounds check. Revalidates the proof itself; never trusts an unchecked
 * AST.
 */
bool parallel_counted_access_checkfree(const ForLoop* loop, Value* base,
                                       Value* index);

} // namespace mir
