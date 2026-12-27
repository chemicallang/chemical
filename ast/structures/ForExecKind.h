// Copyright (c) Chemical Language Foundation 2026.
//
// Execution kind of a `for` loop. `Sequential` is the ordinary loop; `Par`,
// `Simd` and `ParSimd` come from the additive contextual modifiers
// `par for`, `simd for`, `par simd for` (A1.17).

#pragma once

#include <cstdint>

enum class ForExecKind : uint8_t {
    Sequential = 0,
    Simd = 1,
    Par = 2,
    ParSimd = 3,
};

inline bool for_exec_is_parallel(ForExecKind kind) noexcept {
    return kind == ForExecKind::Par || kind == ForExecKind::ParSimd;
}

inline bool for_exec_is_simd(ForExecKind kind) noexcept {
    return kind == ForExecKind::Simd || kind == ForExecKind::ParSimd;
}
