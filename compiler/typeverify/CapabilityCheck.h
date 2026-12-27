// Copyright (c) Chemical Language Foundation 2025.

#pragma once

#include <span>

class ASTDiagnoser;
class ASTNode;
struct LabModule;

/**
 * Opt-in module capability check (A1.13).
 *
 * Runs after type verification for a source file. Each top-level declaration
 * is looked up in its defining module; modules that do not declare `caps` are
 * skipped immediately (no expression traversal), so existing packages keep
 * their old behaviour. For a module that declared `caps`, the checker enforces
 * service calls (fs/net/env/process + std::get_env + intrinsics::embed_file),
 * unsafe constructs/raw pointers, FFI declarations/calls, and fails closed on
 * indirect/dynamic calls unless all six capabilities are granted.
 *
 * This is a compile-time check only: no runtime metadata or guards are emitted.
 */
void capability_check(
        std::span<ASTNode*> nodes,
        LabModule* file_module,
        ASTDiagnoser& diagnoser
);
