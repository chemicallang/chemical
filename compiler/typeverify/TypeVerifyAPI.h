// Copyright (c) Chemical Language Foundation 2025.

#pragma once

#include <span>

class ASTDiagnoser;
class ASTNode;

class ASTAllocator;

class Value;

class BaseType;

class ImplementationsIndex;
class CoreNodes;
struct TargetData;

void unsatisfied_type_err(ASTDiagnoser& diagnoser, Value* value, BaseType* type);

inline void unsatisfied_type_err(ASTDiagnoser& diagnoser, ASTAllocator& allocator, Value* value, BaseType* type) {
    unsatisfied_type_err(diagnoser, value, type);
}

void type_verify(
    ImplementationsIndex& index,
    CoreNodes& coreNodes,
    ASTDiagnoser& diagnoser,
    ASTAllocator& allocator,
    const TargetData& target_data,
    std::span<ASTNode*> nodes
);

void prepare_lifetime_elision(ASTDiagnoser& diagnoser, std::span<ASTNode*> nodes);
