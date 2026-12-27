// Copyright (c) Chemical Language Foundation 2026.
//
// A1.22 opt-in linear type must-consume analysis over MIR. See
// MIRLinearCheck.cpp and docs/memory-safety-a1.22-linear.md.

#pragma once

#include "MIRModule.h"

#include <string>
#include <vector>

namespace mir {

struct MIRLinearDiagnostic {
    uint32_t function_index = MIR_INVALID_ID;
    uint32_t block_index = MIR_INVALID_ID;
    uint32_t inst_index = MIR_INVALID_ID;
    uint32_t path = MIR_INVALID_ID;
    const char* code = nullptr; // SAFE-LINEAR-001 / SAFE-LINEAR-002
    std::string message;
    MIRSourceLoc loc{};
    bool has_loc = false;
};

struct MIRLinearCheckResult {
    std::vector<MIRLinearDiagnostic> diagnostics;
    bool ok() const { return diagnostics.empty(); }
};

/** Analyze one function's linear must-consume obligations. */
MIRLinearCheckResult check_function_linear(const MIRModule& module,
                                           const MIRFunction& function,
                                           uint32_t function_index = MIR_INVALID_ID);

/** Analyze every function in the module (fast path when no linear type exists). */
MIRLinearCheckResult check_module_linear(const MIRModule& module);

} // namespace mir
