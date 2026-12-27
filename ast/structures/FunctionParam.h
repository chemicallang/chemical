// Copyright (c) Chemical Language Foundation 2025.

#pragma once

#include "ast/base/ASTNode.h"
#include "ast/base/TypeLoc.h"

class FunctionType;

class ASTDiagnoser;

struct FunctionParamAttributes {

    /**
     * has the address been taken of the function param
     * this means now a variable will be generated in which the parameter value
     * will be stored and loaded subsequently
     */
    bool has_address_taken_of = false;

    /**
     * this indicates that the parameter has atleast a single move
     */
    bool has_move = false;
    /**
     * has moved is used to track that var init statement has a assignment to it
     * if it has, during symbol resolution the assignment statement notifies this
     * var init statement
     */
    bool has_assignment = false;

    /**
     * is this parameter implicit
     */
    bool is_implicit = false;

    /**
     * `distinct` parameter modifier (A1.17): this parameter's storage range is
     * disjoint from every other pointer-like parameter of the same function.
     */
    bool is_distinct = false;

};

class FunctionParam : public ASTNode {
public:

    chem::string_view name;
    TypeLoc type;
    unsigned int index;
    Value* defValue;
    FunctionParamAttributes attrs;


    /**
     * constructor
     */
    constexpr FunctionParam(
            chem::string_view name,
            TypeLoc type,
            unsigned int index,
            Value* defValue,
            bool is_implicit,
            ASTNode* parent_node,
            SourceLocation location
    ) : ASTNode(ASTNodeKind::FunctionParam, parent_node, location), name(name), type(type),
        index(index), defValue(defValue), attrs(false, false, false, is_implicit)
    {

    }

    inline const chem::string_view& name_view() const noexcept {
        return name;
    }

    inline bool has_address_taken() const noexcept {
        return attrs.has_address_taken_of;
    }

    inline void set_has_address_taken(bool value) {
        attrs.has_address_taken_of = value;
    }

    inline bool is_implicit() const {
        return attrs.is_implicit;
    }

    inline void set_is_implicit(bool value) {
        attrs.is_implicit = value;
    }

    inline bool is_distinct() const noexcept {
        return attrs.is_distinct;
    }

    inline void set_is_distinct(bool value) noexcept {
        attrs.is_distinct = value;
    }

    inline bool get_has_assignment() const noexcept {
        return attrs.has_assignment;
    }

    inline void set_has_assignment() {
        attrs.has_assignment = true;
    }

    inline BaseType *known_type() {
        return type;
    }

    [[nodiscard]]
    FunctionParam *copy(ASTAllocator& allocator) const;

    bool link_implicit_param(ASTAllocator& allocator, ASTDiagnoser& diagnoser);


};