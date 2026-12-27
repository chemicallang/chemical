// Copyright (c) Chemical Language Foundation 2025.

//
// Created by Waqas Tahir on 27/02/2024.
//

#pragma once

#include <utility>

#include "ast/base/Value.h"
#include "EnumMember.h"
#include "ast/base/ASTNode.h"
#include "ast/base/AccessSpecifier.h"
#include "ast/types/LinkedType.h"
#include "ast/base/TypeLoc.h"
#include <unordered_map>
#include <algorithm>

struct EnumDeclAttributes {

    AccessSpecifier specifier;

    bool deprecated;

    /** Opt-in linear modifier (parsed for a stable diagnostic; enums are not supported). */
    bool is_linear = false;

};

class EnumDeclaration : public ASTNode {
public:

    EnumDeclAttributes attrs;
    chem::string_view located_id; ///< The name of the enum.
    std::unordered_map<chem::string_view, EnumMember*> members; ///< The values of the enum.
    std::vector<EnumMember*> members_vec; ///< cached vector of members for CBI interface
    TypeLoc underlying_type;

    // this is calculated during symbol resolution
    IntNType* underlying_integer_type = nullptr;

    /**
     * this is the index at which any enum that inherits this enum should start
     * set by the parser
     */
    int next_start;

    // TODO remove this linked_type, we don't want to store stuff, that's not required
    LinkedType linked_type;

    /**
     * @brief Construct a new EnumDeclaration object.
     *
     * @param name The name of the enum.
     * @param values The values of the enum.
     */
    EnumDeclaration(
            chem::string_view name_id,
            TypeLoc underlying_type,
            ASTNode* parent_node,
            SourceLocation location,
            AccessSpecifier specifier = AccessSpecifier::Internal
    ) : ASTNode(ASTNodeKind::EnumDecl, parent_node, location), located_id(name_id),
        linked_type(this), underlying_type(underlying_type), attrs(specifier, false) {

    }

    inline const chem::string_view& name_view() {
        return located_id;
    }

    inline bool deprecated() {
        return attrs.deprecated;
    }

    inline void set_deprecated(bool value) {
        attrs.deprecated = value;
    }

    AccessSpecifier specifier() {
        return attrs.specifier;
    }

    void set_specifier(AccessSpecifier specifier) {
        attrs.specifier = specifier;
    }

    inline bool is_linear() const noexcept {
        return attrs.is_linear;
    }

    inline void set_linear(bool value) noexcept {
        attrs.is_linear = value;
    }

    /**
     * Returns the underlying integer type of this enum.
     *
     * Explicit integer-type enums (`: int`, `: u8`, ...) have this resolved at
     * parse time, and inherited enums get it during the symres pass. This getter
     * also resolves it on demand as a fallback, by following the enum's actual
     * underlying type: if it is an integer type we return it directly, and if it
     * is an inherited enum we follow the parent chain (which always bottoms out
     * at an explicit integer type). This makes resolution robust to the parallel
     * per-file symres ordering, where an expression in one file can be
     * type-checked before the referenced enum's symres pass has run.
     */
    [[nodiscard]]
    inline IntNType* get_underlying_integer_type() const {
        if(underlying_integer_type) return underlying_integer_type;
        // the chain is walked iteratively with a hop limit, because an enum that inherits
        // itself (or a cycle of enums) would otherwise recurse without bound
        const EnumDeclaration* current = this;
        unsigned hops = 0;
        while(current != nullptr && hops++ < 256) {
            if(current != this && current->underlying_integer_type != nullptr) {
                return current->underlying_integer_type;
            }
            BaseType* ut = current->underlying_type;
            if(ut == nullptr) return nullptr;
            BaseType* can = ut->canonical();
            if(can == nullptr) return nullptr;
            if(can->kind() == BaseTypeKind::IntN) {
                return can->as_intn_type_unsafe();
            }
            EnumDeclaration* ed = can->get_direct_linked_enum();
            if(ed == nullptr || ed == current || ed == this) return nullptr;
            current = ed;
        }
        return nullptr;
    }

    /**
     * this will only return a enum decl if this enum inherits one, otherwise
     * nullptr is returned
     */
    EnumDeclaration* get_inherited_enum_decl();

    EnumDeclaration* copy(ASTAllocator &allocator) override {
        const auto decl = new (allocator.allocate<EnumDeclaration>()) EnumDeclaration(
            located_id,
            underlying_type.copy(allocator),
            parent(),
            encoded_location(),
            specifier()
        );
        decl->attrs = attrs;
        for(auto& member : members) {
            decl->members[member.first] = member.second->copy(allocator);
        }
        decl->next_start = next_start;
        decl->underlying_integer_type = underlying_integer_type;
        return decl;
    }

    inline BaseType* known_type() {
        return &linked_type;
    }

    /**
     * lazily populate and return a vector of enum members for CBI interface
     *
     * Members are stored in an unordered_map (hash order), but CBI consumers
     * rely on positional ordinal semantics (vector position == member index),
     * so the cached vector is sorted by each member's index.
     */
    std::vector<EnumMember*>& get_members_vec() {
        if(members_vec.empty() && !members.empty()) {
            members_vec.reserve(members.size());
            for(auto& pair : members) {
                members_vec.push_back(pair.second);
            }
            std::sort(std::begin(members_vec), std::end(members_vec), [](EnumMember* a, EnumMember* b) {
                return a->get_index_dirty() < b->get_index_dirty();
            });
        }
        return members_vec;
    }

    uint64_t byte_size(const TargetData& target) final {
        return underlying_type->byte_size(target);
    }


};