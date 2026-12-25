// Copyright (c) Chemical Language Foundation 2025.

#include "PointerType.h"
#include "StringType.h"
#include "ast/base/Value.h"
#include "LiteralType.h"
#include "ArrayType.h"
#include <memory>
#include "VoidType.h"
#include "ReferenceType.h"
#include "compiler/lab/TargetData.h"
#include "IntNType.h"
#include "ast/values/LambdaFunction.h"

ASTNode *PointerType::linked_node() {
    return type->linked_node();
}

inline bool is_StrLikeIntNTypeKind(IntNTypeKind kind) {
    switch(kind) {
        case IntNTypeKind::Char:
        case IntNTypeKind::UChar:
        case IntNTypeKind::U8:
            return true;
        default:
            return false;
    }
}

bool PointerType::satisfies(BaseType *given) {
    const auto other_pure = given->canonical();
    const auto other_kind = other_pure->kind();
    if(other_kind == BaseTypeKind::NullPtr) {
        return true;
    }
    const auto current = type->canonical();
    const auto type_kind = current->kind();
    if(other_kind == BaseTypeKind::String && !is_mutable) {
        // this is a char* or uchar* which is a string
        if(type_kind == BaseTypeKind::Any || (type_kind == BaseTypeKind::IntN && is_StrLikeIntNTypeKind(current->as_intn_type_unsafe()->IntNKind()))) {
            return true;
        }
    }
    if(other_kind == BaseTypeKind::Array) {
        const auto pure_type = ((ArrayType*) other_pure);
        return current->satisfies(pure_type->elem_type->canonical());
    }
    if(other_kind == BaseTypeKind::Function && type->kind() == BaseTypeKind::Void) {
        return true;
    }
    if(other_kind == BaseTypeKind::Pointer && other_pure->as_pointer_type_unsafe()->type) {
        const auto pointer = other_pure->as_pointer_type_unsafe();
        if(!pointer->is_mutable && is_mutable) {
            return false;
        }
        if(type_kind == BaseTypeKind::Void) {
            return true;
        }
        // pointer to integer types must be checked explicitly, *char must not be satisfied by *int
        // because int satisfies char
        const auto other_pointee = pointer->type->canonical();
        if(type_kind == BaseTypeKind::IntN) {
            const auto other_pointee_kind = other_pointee->kind();
            if(other_pointee_kind == BaseTypeKind::IntN && !current->as_intn_type_unsafe()->pointee_satisfies(other_pointee->as_intn_type_unsafe())) {
                return false;
            }
        }
        return current->satisfies(other_pointee);
    }
    return false;
}

bool ReferenceType::satisfies(BaseType* giveNonCan, Value* value, bool assignment) {
    const auto given = giveNonCan->canonical();
    const auto givenKind = given->kind();
    if (value && value->kind() == ValueKind::LambdaFunc) {
        const auto can = type->canonical();
        if (can->kind() == BaseTypeKind::CapturingFunction) {
            return can->satisfies(value, assignment);
        }
    }
    if(givenKind == BaseTypeKind::Reference) {
        const auto ref = ((ReferenceType*) given);
        // A `'static` target cannot be satisfied by a shorter (elided or
        // named) source lifetime. Accepting it would let a stack reference
        // masquerade as static storage in safe code.
        const auto target_static =
            lifetime == "static" || lifetime == "'static";
        const auto source_static =
            ref->lifetime == "static" || ref->lifetime == "'static";
        if (target_static && !source_static) return false;
        // A reference to a fixed array of length N must not accept a reference
        // to an array of another length (or an unsized slice view): indexing
        // through the reference uses N for bounds checks and stride, so a
        // shorter caller array would become an out-of-bounds access.
        if (type != nullptr && ref->type != nullptr) {
            BaseType* target_inner = type->canonical();
            BaseType* source_inner = ref->type->canonical();
            if (target_inner != nullptr && source_inner != nullptr &&
                target_inner->kind() == BaseTypeKind::Array &&
                source_inner->kind() == BaseTypeKind::Array) {
                auto* ta = target_inner->as_array_type_unsafe();
                auto* sa = source_inner->as_array_type_unsafe();
                if (ta->has_array_size() &&
                    (!sa->has_array_size() ||
                     ta->get_array_size() != sa->get_array_size())) {
                    return false;
                }
            }
        }
        return type->satisfies(ref->type) && (!is_mutable || ref->is_mutable);
    }
    // when assigning to a ref, we don't require l value
    if(!assignment) {
        // if (givenKind == BaseTypeKind::IntN || givenKind == BaseTypeKind::Bool) {
        //     if(value) {
        //         const auto typeSatisfies = type->satisfies(given);
        //         return is_mutable ? typeSatisfies && value->is_ref_l_value() : typeSatisfies;
        //     } else {
        //         return is_mutable ? false : type->satisfies(given);
        //     }
        // }
        // For non-primitive types (structs, variants, etc.), if the inner type
        // matches, the reference type is always satisfied because such values
        // always have identity and can bind to mutable or immutable references
        if (!is_mutable && value && value->isValueRValueInFrontend()) {
            return type->satisfies(given);
        }
    }
    return false;
}

bool ReferenceType::satisfies(Value* value, bool assignment) {
    const auto val_type = value->getType();
    return val_type != nullptr && satisfies(val_type, value, assignment);
}

uint64_t PointerType::byte_size(const TargetData& target) {
    return target.is64Bit ? 8 : 4;
}

uint64_t ReferenceType::byte_size(const TargetData& target) {
    return target.is64Bit ? 8 : 4;
}