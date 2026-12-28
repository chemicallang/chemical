// Copyright (c) Chemical Language Foundation 2025.

#pragma once

#include <utility>
#include <atomic>
#include <cstddef>

#include "ast/base/BaseType.h"
#include "ast/base/ASTNode.h"
#include "std/chem_string_view.h"

/**
 * Thread-safe reference from a LinkedType (or a GenericType's referenced
 * LinkedType) to the AST node it resolves to.
 *
 * Signature linking runs in parallel and may publish a link while other
 * threads canonicalize or inspect the type, so every read and write goes
 * through acquire/release atomic operations on the single stored pointer.
 * The wrapper keeps the field pointer-sized and converts implicitly to
 * ASTNode* so existing call sites remain source-compatible.
 */
class LinkedNodeRef {
    mutable ASTNode* value;
public:
    constexpr explicit LinkedNodeRef(ASTNode* linked) : value(linked) {

    }

    constexpr LinkedNodeRef(std::nullptr_t) : value(nullptr) {

    }

    LinkedNodeRef(const LinkedNodeRef& other) : value(other.load()) {

    }

    LinkedNodeRef(LinkedNodeRef&& other) noexcept : value(other.load()) {

    }

    LinkedNodeRef& operator=(const LinkedNodeRef& other) {
        store(other.load());
        return *this;
    }

    LinkedNodeRef& operator=(LinkedNodeRef&& other) noexcept {
        store(other.load());
        return *this;
    }

    ASTNode* load(std::memory_order order = std::memory_order_acquire) const {
        return std::atomic_ref<ASTNode*>(value).load(order);
    }

    void store(ASTNode* linked, std::memory_order order = std::memory_order_release) {
        std::atomic_ref<ASTNode*>(value).store(linked, order);
    }

    operator ASTNode*() const {
        return load();
    }

    ASTNode* operator->() const {
        return load();
    }

    LinkedNodeRef& operator=(ASTNode* linked) {
        store(linked);
        return *this;
    }

};

struct LinkedTypeAttrs {

    bool is_named = false;

    bool is_value = false;

};

class LinkedType : public BaseType {
public:

    LinkedNodeRef linked;
    LinkedTypeAttrs attrs;

    constexpr LinkedType(ASTNode* linked) : BaseType(BaseTypeKind::Linked), linked(linked) {

    }

    constexpr LinkedType(
            ASTNode* linked,
            bool is_named,
            bool is_value
    ) : BaseType(BaseTypeKind::Linked), linked(linked), attrs(is_named, is_value) {

    }

    inline bool is_value() {
        return attrs.is_value;
    }

    inline bool is_named() {
        return attrs.is_named;
    }

    uint64_t byte_size(const TargetData& data) final;

    ASTNode* linked_node() final {
        return linked;
    }

    bool is_same(BaseType *other) final;

    bool satisfies(BaseType *type) final;

    bool satisfies(Value *value, bool assignment) override;

    [[nodiscard]]
    LinkedType *copy(ASTAllocator& allocator) override {
        // the attributes decide how the type is resolved (by name, by value),
        // and how it is represented, so a copy must keep them
        return new (allocator.allocate<LinkedType>()) LinkedType(linked, attrs.is_named, attrs.is_value);
    }

    inline chem::string_view linked_name() {
        return linked->get_node_identifier();
    }


};

class NamedLinkedType : public LinkedType {
private:

    chem::string_view link_name;

public:

    constexpr NamedLinkedType(
        chem::string_view type
    ) : LinkedType(nullptr, true, false), link_name(type) {

    }

    constexpr NamedLinkedType(
        chem::string_view type,
        ASTNode* linked
    ) : LinkedType(linked, true, false), link_name(type) {

    }

    [[nodiscard]]
    LinkedType *copy(ASTAllocator& allocator) override {
        // an unresolved named type is resolved by the name it carries, so a copy
        // without the name would be unresolvable and crash later passes
        return new (allocator.allocate<NamedLinkedType>()) NamedLinkedType(link_name, linked);
    }

    /**
     * avoid using it, however this could provide debugging capabilities if you know linked type is a named linked type
     */
    inline chem::string_view debug_link_name() {
        return link_name;
    }

};