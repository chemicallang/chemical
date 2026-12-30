// Copyright (c) Chemical Language Foundation 2026.
//
// A1.14 scoped-closure capture-alias soundness check.
//
// MIR lowering erases captures into closure environments / raw pointers, and
// the intraprocedural MIR borrow checker does not know that a scoped worker's
// captured places stay borrowed until the enclosing scope exits (or, for a
// `ScopedTask` handle, until a direct unconditional `join()`). This AST pass
// recovers that information from LambdaFunction::captureList and models each
// scope entry as a caller-thread body plus spawned workers with ordered
// live intervals.
//
// Design is deliberately conservative: a spawned worker is live from its
// spawn point until a recognized direct, unconditional `ScopedTask.join()` on
// its simple local handle (or until scope exit if never joined / dropped /
// aliased / escaped / spawned under control flow). The rules are:
//   SAFE-SCOPED-002  overlapping mutable/body access to the same capture root
//   SAFE-SCOPED-003  worker borrow of a body local that outlives that local
//   SAFE-SCOPED-004  unknown/erased/indirect scoped callback provenance
//
// Disjoint locals, shared `&T` when the Send/Sync checks pass, sequential
// spawn/join reuse of a `&mut` root, and owned synchronization handles such as
// Arc<Mutex<T>> remain accepted.

#include "ScopedCaptureCheck.h"

#include <algorithm>
#include <cstdint>
#include <map>
#include <memory>
#include <set>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

#include "compiler/ASTDiagnoser.h"
#include "compiler/typeverify/TypeVerify.h"
#include "preprocess/visitors/RecursiveVisitor.h"

#include "ast/base/ASTNode.h"
#include "ast/base/BaseType.h"
#include "ast/base/TypeLoc.h"
#include "ast/statements/Assignment.h"
#include "ast/statements/UnresolvedDecl.h"
#include "ast/statements/VarInit.h"
#include "ast/structures/BlockScope.h"
#include "ast/structures/CapturedVariable.h"
#include "ast/structures/DoWhileLoop.h"
#include "ast/structures/ForInLoop.h"
#include "ast/structures/ForLoop.h"
#include "ast/structures/FunctionDeclaration.h"
#include "ast/structures/FunctionParam.h"
#include "ast/structures/GenericStructDecl.h"
#include "ast/structures/If.h"
#include "ast/structures/LoopBlock.h"
#include "ast/structures/Namespace.h"
#include "ast/statements/SwitchStatement.h"
#include "ast/statements/ThrowStatement.h"
#include "ast/structures/Scope.h"
#include "ast/structures/StructDefinition.h"
#include "ast/structures/StructMember.h"
#include "ast/structures/WhileLoop.h"
#include "ast/types/ArrayType.h"
#include "ast/types/CapturingFunctionType.h"
#include "ast/types/FunctionType.h"
#include "ast/types/GenericType.h"
#include "ast/types/PointerType.h"
#include "ast/types/ReferenceType.h"
#include "ast/values/AccessChain.h"
#include "ast/values/AddrOfValue.h"
#include "ast/values/CastedValue.h"
#include "ast/values/DereferenceValue.h"
#include "ast/values/FunctionCall.h"
#include "ast/values/IfValue.h"
#include "ast/values/LambdaFunction.h"
#include "ast/values/LoopValue.h"
#include "ast/values/ReferenceOfValue.h"
#include "ast/values/SwitchValue.h"
#include "ast/values/UnsafeValue.h"
#include "ast/values/VariableIdentifier.h"

namespace chem::safety {

namespace {

static Value* unwrap_direct_value(Value* value) {
    for (unsigned i = 0; i < 16 && value != nullptr; ++i) {
        switch (value->val_kind()) {
            case ValueKind::UnsafeValue:
                value = static_cast<UnsafeValue*>(value)->getValue();
                continue;
            case ValueKind::CastedValue:
                value = value->as_casted_value_unsafe()->value;
                continue;
            case ValueKind::AccessChain: {
                auto* chain = value->as_access_chain_unsafe();
                if (chain->values.size() != 1) return value;
                value = chain->values[0];
                continue;
            }
            default:
                return value;
        }
    }
    return value;
}

static VariableIdentifier* bare_identifier(Value* value) {
    for (unsigned depth = 0; depth < 8 && value != nullptr; ++depth) {
        if (value->val_kind() == ValueKind::Identifier) {
            return value->as_identifier_unsafe();
        }
        if (value->val_kind() != ValueKind::AccessChain) return nullptr;
        auto* chain = value->as_access_chain_unsafe();
        if (chain->values.size() != 1) return nullptr;
        value = chain->values[0];
    }
    return nullptr;
}

static std::string node_name(ASTNode* node) {
    if (node == nullptr) return std::string();
    switch (node->kind()) {
        case ASTNodeKind::VarInitStmt:
            return node->as_var_init_unsafe()->name_str();
        case ASTNodeKind::FunctionParam: {
            const auto name = node->as_func_param_unsafe()->name_view();
            return std::string(name.data(), name.size());
        }
        case ASTNodeKind::CapturedVariable: {
            const auto name = node->as_captured_var_unsafe()->name;
            return std::string(name.data(), name.size());
        }
        default:
            return std::string();
    }
}

static bool is_tracked_root(ASTNode* node) {
    if (node == nullptr) return false;
    return node->kind() == ASTNodeKind::VarInitStmt ||
           node->kind() == ASTNodeKind::FunctionParam;
}

static bool is_mutable_reference_type(BaseType* type) {
    if (type == nullptr) return false;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr || canonical->kind() != BaseTypeKind::Reference) return false;
    return canonical->as_reference_type_unsafe()->is_mutable;
}

static bool type_contains_borrow(BaseType* type,
                                 std::unordered_set<BaseType*>& visiting,
                                 unsigned depth = 0) {
    if (type == nullptr || depth > 8) return false;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr) canonical = type;
    if (!visiting.insert(canonical).second) return false;
    bool result = false;
    switch (canonical->kind()) {
        case BaseTypeKind::Reference:
            result = true;
            break;
        case BaseTypeKind::Array:
            result = type_contains_borrow(
                const_cast<BaseType*>(
                    canonical->as_array_type_unsafe()->elem_type.getType()),
                visiting, depth + 1);
            break;
        case BaseTypeKind::Generic: {
            auto* generic = canonical->as_generic_type_unsafe();
            for (chem::string_view lifetime : generic->lifetime_args) {
                if (!lifetime.empty() && lifetime != "static" &&
                    lifetime != "'static") {
                    result = true;
                    break;
                }
            }
            if (!result) {
                for (auto& arg : generic->types) {
                    if (type_contains_borrow(
                            const_cast<BaseType*>(arg.getType()),
                            visiting, depth + 1)) {
                        result = true;
                        break;
                    }
                }
            }
            break;
        }
        default:
            break;
    }
    visiting.erase(canonical);
    return result;
}

static bool type_contains_borrow(BaseType* type) {
    std::unordered_set<BaseType*> visiting;
    return type_contains_borrow(type, visiting);
}

struct FieldKey {
    StructMember* member = nullptr;

    bool operator==(const FieldKey& other) const {
        return member == other.member;
    }
};

struct Place {
    ASTNode* root = nullptr;
    std::vector<FieldKey> path;
    bool wildcard = false;

    bool valid() const { return root != nullptr; }
};

static bool same_path(const Place& a, const Place& b) {
    if (a.path.size() != b.path.size()) return false;
    for (size_t i = 0; i < a.path.size(); ++i) {
        if (a.path[i].member != b.path[i].member) return false;
    }
    return true;
}

static bool path_prefix(const std::vector<FieldKey>& prefix,
                        const std::vector<FieldKey>& full) {
    if (prefix.size() > full.size()) return false;
    for (size_t i = 0; i < prefix.size(); ++i) {
        if (prefix[i].member != full[i].member) return false;
    }
    return true;
}

static bool places_overlap(const Place& a, const Place& b) {
    if (a.root == nullptr || b.root == nullptr || a.root != b.root) {
        return false;
    }
    if (a.path.empty() || b.path.empty()) return true;
    return path_prefix(a.path, b.path) || path_prefix(b.path, a.path);
}

static bool is_pointer_or_reference_type(BaseType* type) {
    if (type == nullptr) return false;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr) return false;
    return canonical->kind() == BaseTypeKind::Reference ||
           canonical->kind() == BaseTypeKind::Pointer;
}

static bool is_concrete_struct_member(StructMember* member) {
    if (member == nullptr) return false;
    ASTNode* parent = member->parent();
    if (parent == nullptr) return false;
    switch (parent->kind()) {
        case ASTNodeKind::StructDecl:
        case ASTNodeKind::GenericStructDecl:
        case ASTNodeKind::UnnamedStruct:
            return true;
        default:
            return false;
    }
}

static Place resolve_place_value(Value* value, unsigned depth);

static Place resolve_place_node(ASTNode* node, unsigned depth) {
    if (node == nullptr || depth > 24) return Place{};
    if (node->kind() == ASTNodeKind::CapturedVariable) {
        auto* cap = node->as_captured_var_unsafe();
        bool aliases_outer = cap->capture_by_ref;
        if (!aliases_outer) {
            BaseType* type = cap->known_type();
            if (type != nullptr) {
                BaseType* canonical = type->canonical();
                aliases_outer = canonical != nullptr &&
                    canonical->kind() == BaseTypeKind::Reference;
                if (!aliases_outer) aliases_outer = type_contains_borrow(type);
            }
        }
        if (!aliases_outer || cap->linked == nullptr) return Place{};
        return resolve_place_node(cap->linked, depth + 1);
    }
    if (node->kind() == ASTNodeKind::UnresolvedDecl) return Place{};
    if (node->kind() == ASTNodeKind::VarInitStmt) {
        auto* init = node->as_var_init_unsafe();
        if (is_pointer_or_reference_type(init->known_type())) {
            const bool safe_alias =
                !init->attrs.has_assignment && !init->attrs.has_address_taken;
            Place initializer = init->value
                ? resolve_place_value(init->value, depth + 1)
                : Place{};
            if (initializer.root == init) {
                return Place{init, {}, true};
            }
            if (initializer.valid()) {
                if (safe_alias) return initializer;
                initializer.path.clear();
                initializer.wildcard = true;
                return initializer;
            }
            return Place{init, {}, true};
        }
        return Place{node, {}, false};
    }
    if (node->kind() == ASTNodeKind::FunctionParam) {
        return Place{node, {}, false};
    }
    return Place{};
}

static Place resolve_access_chain(AccessChain* chain, unsigned depth) {
    if (chain == nullptr || chain->values.empty()) return Place{};
    Place current = resolve_place_value(chain->values[0], depth + 1);
    if (!current.valid()) return Place{};
    if (current.wildcard && current.path.empty()) return current;
    for (size_t i = 1; i < chain->values.size(); ++i) {
        Value* element = chain->values[i];
        if (element == nullptr || element->val_kind() != ValueKind::Identifier) {
            current.path.clear();
            current.wildcard = true;
            return current;
        }
        auto* id = element->as_identifier_unsafe();
        ASTNode* linked = id->linked;
        if (linked != nullptr && linked->kind() == ASTNodeKind::StructMember) {
            auto* member = linked->as_struct_member_unsafe();
            if (!is_concrete_struct_member(member) || current.wildcard) {
                current.path.clear();
                current.wildcard = true;
                return current;
            }
            current.path.push_back(FieldKey{member});
            continue;
        }
        if (linked != nullptr && linked->kind() == ASTNodeKind::FunctionDecl) {
            if (i + 1 == chain->values.size()) {
                current.wildcard = true;
                return current;
            }
            current.path.clear();
            current.wildcard = true;
            return current;
        }
        current.path.clear();
        current.wildcard = true;
        return current;
    }
    return current;
}

static Place resolve_place_value(Value* value, unsigned depth) {
    if (value == nullptr || depth > 24) return Place{};
    switch (value->val_kind()) {
        case ValueKind::UnsafeValue:
            return resolve_place_value(
                static_cast<UnsafeValue*>(value)->getValue(), depth + 1);
        case ValueKind::CastedValue: {
            auto* casted = value->as_casted_value_unsafe();
            BaseType* result_type = casted->getType();
            BaseType* inner_type =
                casted->value ? casted->value->getType() : nullptr;
            Place inner = resolve_place_value(casted->value, depth + 1);
            if (inner.valid() &&
                (is_pointer_or_reference_type(result_type) ||
                 is_pointer_or_reference_type(inner_type))) {
                inner.path.clear();
                inner.wildcard = true;
            }
            return inner;
        }
        case ValueKind::Identifier:
            return resolve_place_node(
                value->as_identifier_unsafe()->linked, depth + 1);
        case ValueKind::AccessChain:
            return resolve_access_chain(value->as_access_chain_unsafe(),
                                        depth + 1);
        case ValueKind::ReferenceOfValue:
            return resolve_place_value(
                value->as_reference_of_value_unsafe()->value, depth + 1);
        case ValueKind::AddrOfValue:
            return resolve_place_value(
                value->as_addr_of_value_unsafe()->value, depth + 1);
        case ValueKind::DereferenceValue:
            return resolve_place_value(
                value->as_dereference_value_unsafe()->getValue(), depth + 1);
        case ValueKind::IndexOperator: {
            Place parent = resolve_place_value(
                value->as_index_op_unsafe()->parent_val, depth + 1);
            if (parent.valid()) {
                parent.path.clear();
                parent.wildcard = true;
            }
            return parent;
        }
        case ValueKind::Expression: {
            auto* expr = value->as_expression_unsafe();
            if (!is_pointer_or_reference_type(expr->getType()) &&
                !is_pointer_or_reference_type(
                    expr->firstValue ? expr->firstValue->getType() : nullptr) &&
                !is_pointer_or_reference_type(
                    expr->secondValue ? expr->secondValue->getType() : nullptr)) {
                return Place{};
            }
            Place place = resolve_place_value(expr->firstValue, depth + 1);
            if (!place.valid()) {
                place = resolve_place_value(expr->secondValue, depth + 1);
            }
            if (place.valid()) {
                place.path.clear();
                place.wildcard = true;
            }
            return place;
        }
        default:
            return Place{};
    }
}

static Place resolve_place_value(Value* value) {
    return resolve_place_value(value, 0);
}

static bool place_value_is_mutable(Value* value, unsigned depth = 0) {
    if (value == nullptr || depth > 16) return false;
    switch (value->val_kind()) {
        case ValueKind::UnsafeValue:
            return place_value_is_mutable(
                static_cast<UnsafeValue*>(value)->getValue(), depth + 1);
        case ValueKind::Identifier:
            return is_mutable_reference_type(value->getType());
        case ValueKind::AccessChain: {
            auto* chain = value->as_access_chain_unsafe();
            if (is_mutable_reference_type(value->getType())) return true;
            if (!chain->values.empty() &&
                place_value_is_mutable(chain->values[0], depth + 1)) {
                return true;
            }
            if (!chain->values.empty()) {
                Value* last = chain->values.back();
                if (last != nullptr &&
                    last->val_kind() == ValueKind::Identifier) {
                    ASTNode* linked = last->as_identifier_unsafe()->linked;
                    if (linked != nullptr &&
                        linked->kind() == ASTNodeKind::FunctionDecl) {
                        return true;
                    }
                }
            }
            return false;
        }
        case ValueKind::ReferenceOfValue:
            return value->as_reference_of_value_unsafe()->is_mutable;
        case ValueKind::AddrOfValue:
            return value->as_addr_of_value_unsafe()->is_mutable;
        case ValueKind::DereferenceValue: {
            Value* inner = value->as_dereference_value_unsafe()->getValue();
            return is_mutable_reference_type(inner ? inner->getType() : nullptr) ||
                   place_value_is_mutable(inner, depth + 1);
        }
        case ValueKind::CastedValue: {
            auto* casted = value->as_casted_value_unsafe();
            return is_mutable_reference_type(casted->getType()) ||
                   place_value_is_mutable(casted->value, depth + 1);
        }
        case ValueKind::IndexOperator: {
            auto* index = value->as_index_op_unsafe();
            return is_mutable_reference_type(value->getType()) ||
                   place_value_is_mutable(index->parent_val, depth + 1);
        }
        case ValueKind::Expression: {
            auto* expr = value->as_expression_unsafe();
            return is_mutable_reference_type(expr->getType()) ||
                   place_value_is_mutable(expr->firstValue, depth + 1) ||
                   place_value_is_mutable(expr->secondValue, depth + 1);
        }
        default:
            return is_mutable_reference_type(value->getType());
    }
}

static bool is_place_syntax(Value* value) {
    if (value == nullptr) return false;
    switch (value->val_kind()) {
        case ValueKind::Identifier:
        case ValueKind::AccessChain:
        case ValueKind::IndexOperator:
        case ValueKind::DereferenceValue:
        case ValueKind::ReferenceOfValue:
        case ValueKind::AddrOfValue:
        case ValueKind::UnsafeValue:
        case ValueKind::CastedValue:
            return true;
        default:
            return false;
    }
}

static LambdaFunction* resolve_direct_lambda(Value* value) {
    value = unwrap_direct_value(value);
    if (value != nullptr && value->val_kind() == ValueKind::LambdaFunc) {
        return value->as_lambda_func_unsafe();
    }
    return nullptr;
}

static bool is_noncapturing_callable(Value* value) {
    value = unwrap_direct_value(value);
    if (value == nullptr) return false;
    if (value->val_kind() == ValueKind::Identifier) {
        ASTNode* linked = value->as_identifier_unsafe()->linked;
        if (linked != nullptr && linked->kind() == ASTNodeKind::FunctionDecl) {
            return true;
        }
    }
    BaseType* type = value->getType();
    if (type == nullptr) return false;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr) return false;
    if (canonical->kind() == BaseTypeKind::Function) return true;
    if (canonical->kind() == BaseTypeKind::Pointer) {
        BaseType* pointee = canonical->as_pointer_type_unsafe()->type;
        if (pointee != nullptr) {
            BaseType* pc = pointee->canonical();
            return pc != nullptr && pc->kind() == BaseTypeKind::Function;
        }
    }
    return false;
}

static bool value_is_marker_param(Value* value) {
    value = unwrap_direct_value(value);
    if (value == nullptr || value->val_kind() != ValueKind::Identifier) {
        return false;
    }
    ASTNode* linked = value->as_identifier_unsafe()->linked;
    for (unsigned i = 0; i < 16 && linked != nullptr; ++i) {
        if (linked->kind() == ASTNodeKind::CapturedVariable) {
            linked = linked->as_captured_var_unsafe()->linked;
            continue;
        }
        break;
    }
    if (linked == nullptr || linked->kind() != ASTNodeKind::FunctionParam) {
        return false;
    }
    auto* param = linked->as_func_param_unsafe();
    if (!param->type) return false;
    return is_scoped_send_capture_type(
        const_cast<BaseType*>(param->type.getType()));
}

static bool function_has_scoped_marker_param(FunctionDeclaration* fn) {
    if (fn == nullptr) return false;
    for (FunctionParam* param : fn->params) {
        if (param == nullptr || !param->type) continue;
        if (is_scoped_send_capture_type(
                const_cast<BaseType*>(param->type.getType()))) {
            return true;
        }
    }
    return false;
}

static bool value_is_param_identity(Value* value, FunctionParam* target) {
    if (target == nullptr) return false;
    value = unwrap_direct_value(value);
    if (value == nullptr || value->val_kind() != ValueKind::Identifier) {
        return false;
    }
    ASTNode* linked = value->as_identifier_unsafe()->linked;
    for (unsigned i = 0; i < 16 && linked != nullptr; ++i) {
        if (linked->kind() == ASTNodeKind::CapturedVariable) {
            linked = linked->as_captured_var_unsafe()->linked;
            continue;
        }
        break;
    }
    return linked == target;
}

static bool type_is_scoped_task(BaseType* type) {
    if (type == nullptr) return false;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr) canonical = type;
    if (canonical->kind() == BaseTypeKind::Reference) {
        canonical = canonical->as_reference_type_unsafe()->type;
        if (canonical == nullptr) return false;
        canonical = canonical->canonical();
        if (canonical == nullptr) return false;
    }
    unsigned depth = 0;
    while (canonical != nullptr && depth++ < 8) {
        ASTNode* linked = canonical->get_direct_linked_canonical_node();
        if (linked != nullptr) {
            if (linked->kind() == ASTNodeKind::StructDecl) {
                return linked->as_struct_def_unsafe()->name_view() == "ScopedTask";
            }
            if (linked->kind() == ASTNodeKind::GenericStructDecl) {
                auto* gen = linked->as_gen_struct_def_unsafe();
                return gen != nullptr && gen->master_impl != nullptr &&
                       gen->master_impl->name_view() == "ScopedTask";
            }
        }
        if (canonical->kind() == BaseTypeKind::Generic) {
            auto* gen = canonical->as_generic_type_unsafe();
            if (gen->referenced != nullptr) {
                linked = gen->referenced->linked;
                if (linked != nullptr) {
                    if (linked->kind() == ASTNodeKind::StructDecl) {
                        return linked->as_struct_def_unsafe()->name_view() == "ScopedTask";
                    }
                    if (linked->kind() == ASTNodeKind::GenericStructDecl) {
                        auto* gs = linked->as_gen_struct_def_unsafe();
                        return gs != nullptr && gs->master_impl != nullptr &&
                               gs->master_impl->name_view() == "ScopedTask";
                    }
                }
            }
        }
        break;
    }
    return false;
}

static bool type_is_owned_scoped_task(BaseType* type) {
    if (type == nullptr) return false;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr) canonical = type;
    if (canonical->kind() == BaseTypeKind::Reference ||
        canonical->kind() == BaseTypeKind::Pointer) {
        return false;
    }
    return type_is_scoped_task(canonical);
}

enum class ScopedCallKind : uint8_t {
    None,
    ScopeEntry,
    Spawn,
    Join,
};

enum class ValueArgMode : uint8_t {
    None,
    Shared,
    Mutable,
};

struct ScopedCallInfo {
    ScopedCallKind kind = ScopedCallKind::None;
    bool deferred = false;
    bool method_spawn = false;
    bool returns_task = false;
    size_t closure_arg = 0;
    ValueArgMode value_mode = ValueArgMode::None;
    size_t value_arg = 0;
    FunctionDeclaration* callee = nullptr;
};

static bool nearest_library_namespace(FunctionDeclaration* callee,
                                      chem::string_view& ns_name) {
    if (callee == nullptr) return false;
    ASTNode* parent = callee->parent();
    while (parent != nullptr && parent->kind() != ASTNodeKind::NamespaceDecl) {
        if (parent->kind() == ASTNodeKind::FunctionDecl) return false;
        parent = parent->parent();
    }
    if (parent == nullptr) return false;
    auto* ns = parent->as_namespace_unsafe();
    ns_name = ns->name_view();
    if (ns_name != "concurrency" && ns_name != "concurrent" &&
        ns_name != "thread") {
        return false;
    }
    ASTNode* outer = ns->parent();
    if (outer == nullptr || outer->kind() != ASTNodeKind::NamespaceDecl) {
        return false;
    }
    return outer->as_namespace_unsafe()->name_view() == "std";
}

static ScopedCallInfo classify_call(FunctionCall* call) {
    ScopedCallInfo info;
    if (call == nullptr) return info;
    FunctionDeclaration* callee = call->safe_linked_func();
    if (callee == nullptr) return info;
    info.callee = callee;
    chem::string_view ns_name;
    if (!nearest_library_namespace(callee, ns_name)) return info;
    const auto raw_name = callee->name_view();
    const std::string name(raw_name.data(), raw_name.size());

    if (name == "scope" && ns_name == "concurrency") {
        info.kind = ScopedCallKind::ScopeEntry;
        info.deferred = true;
        info.closure_arg = 0;
        return info;
    }
    if (name == "scoped_run_closure") {
        info.kind = ScopedCallKind::ScopeEntry;
        info.deferred = true;
        info.closure_arg = 0;
        return info;
    }
    if (name == "spawn" && ns_name == "concurrency") {
        ASTNode* holder = callee->parent();
        if (holder != nullptr && holder->kind() == ASTNodeKind::StructDecl &&
            holder->as_struct_def_unsafe()->name_view() == "Scope") {
            info.kind = ScopedCallKind::Spawn;
            info.deferred = true;
            info.method_spawn = true;
            info.returns_task = true;
            info.closure_arg = 0;
            return info;
        }
        return info;
    }
    if (name == "join" && ns_name == "concurrency") {
        ASTNode* holder = callee->parent();
        if (holder != nullptr && holder->kind() == ASTNodeKind::StructDecl &&
            holder->as_struct_def_unsafe()->name_view() == "ScopedTask") {
            info.kind = ScopedCallKind::Join;
            return info;
        }
        return info;
    }
    if (name.rfind("scoped_spawn_closure", 0) != 0) {
        return info;
    }
    const bool has_in = name.find("_in") != std::string::npos;
    // std::concurrency's public generic spawn helpers all take the scope
    // handle first (including `_value`/`_mut`); std::concurrent's only public
    // bridge is the `_in` form; std::thread's `_in` forms take the handle
    // first while its other single-call forms do not.
    bool has_scope_arg = false;
    if (ns_name == "concurrency") {
        has_scope_arg = true;
    } else if (ns_name == "concurrent") {
        has_scope_arg = has_in;
    } else if (ns_name == "thread") {
        has_scope_arg = has_in;
    }
    const size_t closure_idx = has_scope_arg ? 1 : 0;
    info.kind = ScopedCallKind::Spawn;
    info.deferred = has_scope_arg;
    info.closure_arg = closure_idx;
    BaseType* ret_type = callee->returnType
        ? const_cast<BaseType*>(callee->returnType.getType())
        : nullptr;
    info.returns_task = type_is_scoped_task(ret_type);
    if (!info.returns_task && ns_name == "concurrency") {
        // All public std::concurrency scoped spawn helpers return ScopedTask<T>.
        info.returns_task = true;
    } else if (!info.returns_task && ns_name == "concurrent" && has_in) {
        // The std::concurrent bridge `scoped_spawn_closure_in` returns
        // std::concurrency.ScopedTask<Unit>.
        info.returns_task = true;
    }
    if (call->values.size() > closure_idx + 1) {
        FunctionParam* value_param =
            callee->func_param_for_arg_at(static_cast<unsigned>(closure_idx + 1));
        BaseType* param_type = value_param && value_param->type
            ? const_cast<BaseType*>(value_param->type.getType())
            : nullptr;
        if (param_type != nullptr) {
            BaseType* canonical = param_type->canonical();
            if (canonical != nullptr &&
                canonical->kind() == BaseTypeKind::Reference) {
                info.value_mode =
                    canonical->as_reference_type_unsafe()->is_mutable
                        ? ValueArgMode::Mutable
                        : ValueArgMode::Shared;
                info.value_arg = closure_idx + 1;
            }
        }
        if (info.value_mode == ValueArgMode::None) {
            if (name.find("_mut") != std::string::npos) {
                info.value_mode = ValueArgMode::Mutable;
                info.value_arg = closure_idx + 1;
            } else if (name.find("_value") != std::string::npos) {
                info.value_mode = ValueArgMode::Shared;
                info.value_arg = closure_idx + 1;
            }
        }
    }
    return info;
}

struct ParamUseInfo {
    bool immediate = false;
    bool deferred = false;
    bool scope_body = false;
    unsigned deferred_count = 0;
    bool unknown = false;
};

struct AccessEvent {
    Place place;
    bool mutable_access = false;
    SourceLocation location = SourceLocation(0);
    std::string name;
};

struct Loan {
    Place place;
    bool mutable_access = false;
    bool borrowed = false;
    SourceLocation location = SourceLocation(0);
    std::string name;
};

struct Participant {
    std::vector<AccessEvent> accesses;
    std::vector<Loan> loans;
};

struct ScopeRegion;

struct TaskState {
    ScopeRegion* owner = nullptr;
    std::unique_ptr<Participant> worker;
    SourceLocation spawn_location = SourceLocation(0);
    unsigned spawn_loop_id = 0;
    bool escaped = false;
    bool unjoinable = false;
    bool may_repeat = false;
    bool loop_carried = false;
    bool loop_bad = false;
};

struct FlowState {
    std::set<TaskState*> live;
    std::map<ASTNode*, TaskState*> handles;
    std::map<ASTNode*, TaskState*> stale;
    bool collapsed = false;

    bool operator==(const FlowState& o) const {
        return collapsed == o.collapsed && live == o.live &&
               handles == o.handles && stale == o.stale;
    }
};

struct ScopeRegion {
    LambdaFunction* body = nullptr;
    SourceLocation call_location = SourceLocation(0);
    Participant body_part;
    std::vector<std::unique_ptr<TaskState>> tasks;
    std::unordered_set<ASTNode*> body_locals;
    std::unordered_map<ASTNode*, unsigned> var_loop;
    std::unordered_map<Value*, TaskState*> spawn_calls;
    size_t frame_base = 0;
};

class Analyzer;

static void combine_param_use(ParamUseInfo& into, const ParamUseInfo& from) {
    into.immediate = into.immediate || from.immediate;
    into.deferred = into.deferred || from.deferred;
    into.scope_body = into.scope_body || from.scope_body;
    into.deferred_count += from.deferred_count;
    into.unknown = into.unknown || from.unknown;
}


class Analyzer : public RecursiveVisitor<Analyzer> {
public:
    ASTDiagnoser& diag;
    std::vector<ScopeRegion*> regions;
    Participant* current_participant = nullptr;
    bool collect_body_locals = false;
    bool current_scoped_callback = false;
    bool in_nested_lambda = false;
    std::vector<FlowState> flows;
    bool flow_ctx = false;
    bool in_loop_init = false;
    unsigned no_release_depth = 0;
    unsigned next_loop_id = 1;
    struct LoopContext {
        unsigned id = 0;
        bool is_do_while = false;
        std::vector<TaskState*> fresh;
        std::vector<FlowState> breaks;
        std::vector<FlowState> continues;
        size_t frame_base = 0;
        size_t access_start = 0;
    };
    std::vector<LoopContext> loop_stack;
    std::vector<std::vector<ASTNode*>> local_frames;
    std::map<std::pair<FunctionDeclaration*, FunctionParam*>, ParamUseInfo> param_use_cache;
    std::set<std::pair<FunctionDeclaration*, FunctionParam*>> param_use_active;
    std::set<std::pair<uint64_t, uint64_t>> reported;

    explicit Analyzer(ASTDiagnoser& diag) : diag(diag) {}

    void report(SourceLocation loc, const char* code, const std::string& message) {
        uint64_t loc_key = loc.encoded;
        uint64_t code_key = reinterpret_cast<uint64_t>(code);
        if (!reported.insert({loc_key, code_key}).second) return;
        diag.error(loc).with_code(code) << message;
    }

    ParamUseInfo classify_param_use(FunctionDeclaration* fn, FunctionParam* param);

    void mark_task_escaped(TaskState* task) {
        if (task != nullptr) task->escaped = true;
    }

    bool escape_handle_node(ASTNode* node) {
        if (node == nullptr) return false;
        bool found = false;
        for (auto& f : flows) {
            auto h = f.handles.find(node);
            if (h != f.handles.end()) {
                mark_task_escaped(h->second);
                found = true;
            }
            auto s = f.stale.find(node);
            if (s != f.stale.end()) {
                mark_task_escaped(s->second);
                found = true;
            }
        }
        if (found) return true;
        Place p = resolve_place_node(node, 0);
        if (p.valid() && p.root != node) {
            for (auto& f : flows) {
                auto h = f.handles.find(p.root);
                if (h != f.handles.end()) {
                    mark_task_escaped(h->second);
                    found = true;
                }
                auto s = f.stale.find(p.root);
                if (s != f.stale.end()) {
                    mark_task_escaped(s->second);
                    found = true;
                }
            }
        }
        return found;
    }

    bool is_owned_task_local(ASTNode* node) {
        if (node == nullptr || node->kind() != ASTNodeKind::VarInitStmt) {
            return false;
        }
        auto* init = node->as_var_init_unsafe();
        return type_is_owned_scoped_task(init->known_type());
    }

    unsigned lookup_var_loop(ASTNode* node) const {
        if (node == nullptr) return 0;
        for (auto it = regions.rbegin(); it != regions.rend(); ++it) {
            auto f = (*it)->var_loop.find(node);
            if (f != (*it)->var_loop.end()) return f->second;
        }
        return 0;
    }

    void update_task_handle_loop(TaskState* task, ASTNode* handle) {
        if (task == nullptr || task->spawn_loop_id == 0) return;
        if (lookup_var_loop(handle) != task->spawn_loop_id) {
            task->loop_carried = true;
            task->unjoinable = true;
        }
    }

    bool can_release_task(TaskState* task) {
        if (!flow_ctx || no_release_depth > 0 || task == nullptr ||
            task->escaped || task->unjoinable || task->loop_carried ||
            regions.empty() || task->owner != regions.back()) {
            return false;
        }
        if (!loop_stack.empty()) {
            LoopContext& lc = loop_stack.back();
            if (!lc.is_do_while && task->spawn_loop_id != lc.id) return false;
        }
        return true;
    }

    void bind_spawn_handle(ASTNode* dst, TaskState* task) {
        if (dst == nullptr || task == nullptr) return;
        for (auto& f : flows) {
            f.stale.erase(dst);
            f.handles[dst] = task;
        }
        update_task_handle_loop(task, dst);
    }

    bool try_bind_handle_move(ASTNode* src, ASTNode* dst) {
        if (src == nullptr || dst == nullptr || src == dst || regions.empty()) {
            return false;
        }
        bool any_bound = false;
        for (auto& f : flows) {
            auto source = f.handles.find(src);
            if (source != f.handles.end() && source->second != nullptr) {
                TaskState* task = source->second;
                f.handles.erase(source);
                f.stale[src] = task;
                f.handles.erase(dst);
                f.stale.erase(dst);
                f.handles[dst] = task;
                update_task_handle_loop(task, dst);
                any_bound = true;
            } else {
                auto stale = f.stale.find(src);
                if (stale != f.stale.end()) {
                    mark_task_escaped(stale->second);
                }
                auto existing = f.handles.find(dst);
                if (existing != f.handles.end()) {
                    mark_task_escaped(existing->second);
                    f.handles.erase(existing);
                }
                f.stale.erase(dst);
            }
        }
        return any_bound;
    }

    void escape_handle_in_place(Value* value, unsigned depth = 0) {
        if (value == nullptr || depth > 16) return;
        switch (value->val_kind()) {
            case ValueKind::Identifier: {
                auto* id = value->as_identifier_unsafe();
                escape_handle_node(id->linked);
                return;
            }
            case ValueKind::AccessChain: {
                auto* chain = value->as_access_chain_unsafe();
                if (!chain->values.empty()) {
                    escape_handle_in_place(chain->values[0], depth + 1);
                }
                return;
            }
            case ValueKind::IndexOperator:
                escape_handle_in_place(
                    value->as_index_op_unsafe()->parent_val, depth + 1);
                return;
            case ValueKind::DereferenceValue:
                escape_handle_in_place(
                    value->as_dereference_value_unsafe()->getValue(), depth + 1);
                return;
            case ValueKind::ReferenceOfValue:
                escape_handle_in_place(
                    value->as_reference_of_value_unsafe()->value, depth + 1);
                return;
            case ValueKind::AddrOfValue:
                escape_handle_in_place(
                    value->as_addr_of_value_unsafe()->value, depth + 1);
                return;
            case ValueKind::UnsafeValue:
                escape_handle_in_place(
                    static_cast<UnsafeValue*>(value)->getValue(), depth + 1);
                return;
            case ValueKind::CastedValue:
                escape_handle_in_place(
                    value->as_casted_value_unsafe()->value, depth + 1);
                return;
            default:
                return;
        }
    }

    void visit_place_subexpressions(Value* value, unsigned depth = 0) {
        if (value == nullptr || depth > 16) return;
        switch (value->val_kind()) {
            case ValueKind::Identifier:
                return;
            case ValueKind::AccessChain: {
                auto* chain = value->as_access_chain_unsafe();
                for (Value* element : chain->values) {
                    if (element == nullptr ||
                        element->val_kind() == ValueKind::Identifier) {
                        continue;
                    }
                    if (element->val_kind() == ValueKind::IndexOperator) {
                        auto* index = element->as_index_op_unsafe();
                        if (index->idx != nullptr) visit_it(index->idx);
                        continue;
                    }
                    if (is_place_syntax(element)) {
                        visit_place_subexpressions(element, depth + 1);
                    } else {
                        visit_it(element);
                    }
                }
                return;
            }
            case ValueKind::IndexOperator: {
                auto* index = value->as_index_op_unsafe();
                if (index->idx != nullptr) visit_it(index->idx);
                visit_place_subexpressions(index->parent_val, depth + 1);
                return;
            }
            case ValueKind::DereferenceValue:
                visit_place_subexpressions(
                    value->as_dereference_value_unsafe()->getValue(), depth + 1);
                return;
            case ValueKind::ReferenceOfValue:
                visit_place_subexpressions(
                    value->as_reference_of_value_unsafe()->value, depth + 1);
                return;
            case ValueKind::AddrOfValue:
                visit_place_subexpressions(
                    value->as_addr_of_value_unsafe()->value, depth + 1);
                return;
            case ValueKind::UnsafeValue:
                visit_place_subexpressions(
                    static_cast<UnsafeValue*>(value)->getValue(), depth + 1);
                return;
            case ValueKind::CastedValue:
                visit_place_subexpressions(
                    value->as_casted_value_unsafe()->value, depth + 1);
                return;
            default:
                visit_it(value);
                return;
        }
    }

    const AccessEvent* find_worker_conflict(const Participant& a,
                                            const Participant& b) {
        for (const AccessEvent& ea : a.accesses) {
            if (!ea.place.valid()) continue;
            for (const AccessEvent& eb : b.accesses) {
                if (!eb.place.valid()) continue;
                if (!places_overlap(ea.place, eb.place)) continue;
                if (!ea.mutable_access && !eb.mutable_access) continue;
                return &eb;
            }
        }
        return nullptr;
    }

    void report_worker_conflict(const Participant& old_worker,
                                const Participant& new_worker) {
        const AccessEvent* ev = find_worker_conflict(old_worker, new_worker);
        if (ev == nullptr) return;
        const std::string name = !ev->name.empty()
            ? ev->name : node_name(ev->place.root);
        report(ev->location, "SAFE-SCOPED-002",
               "a mutable capture of '" + name +
               "' aliases another live scoped worker in the same scope; join "
               "the earlier task before spawning the next or use disjoint "
               "values or synchronized shared state");
    }

    void check_worker_vs_live(const Participant& worker) {
        for (auto& f : flows) {
            for (TaskState* t : f.live) {
                if (t == nullptr || !t->worker) continue;
                report_worker_conflict(*t->worker, worker);
            }
        }
    }

    void add_access(Participant* participant, const Place& place,
                    bool mutable_access, SourceLocation location,
                    const std::string& name) {
        if (participant == nullptr || !place.valid() ||
            !is_tracked_root(place.root)) {
            return;
        }
        participant->accesses.push_back(
            AccessEvent{place, mutable_access, location, name});
        if (flows.empty() || regions.empty() ||
            participant != &regions.back()->body_part) {
            return;
        }
        for (auto& f : flows) {
            for (TaskState* t : f.live) {
                if (t == nullptr || !t->worker) continue;
                for (const AccessEvent& wa : t->worker->accesses) {
                    if (!wa.place.valid() || !places_overlap(place, wa.place)) {
                        continue;
                    }
                    if (!mutable_access && !wa.mutable_access) continue;
                    const std::string n = !wa.name.empty() ? wa.name
                        : (!name.empty() ? name : node_name(place.root));
                    if (mutable_access) {
                        report(location, "SAFE-SCOPED-002",
                               "a scope-body access to '" + n +
                               "' overlaps a live scoped task's capture; join "
                               "the task before accessing it or use disjoint "
                               "values or synchronized shared state");
                    } else {
                        report(wa.location, "SAFE-SCOPED-002",
                               "a mutable capture of '" + n +
                               "' overlaps a live scope-body access in the "
                               "same scope; join the task before accessing it "
                               "or use disjoint values or synchronized shared "
                               "state");
                    }
                    return;
                }
            }
        }
    }

    void add_loan(Participant* participant, const Place& place,
                  bool mutable_access, bool borrowed, SourceLocation location,
                  const std::string& name) {
        if (participant == nullptr || !place.valid() ||
            !is_tracked_root(place.root)) {
            return;
        }
        participant->loans.push_back(
            Loan{place, mutable_access, borrowed, location, name});
        participant->accesses.push_back(
            AccessEvent{place, mutable_access, location, name});
    }

    void record_place_access(Value* value, bool force_mutable,
                             SourceLocation fallback_location) {
        Place place = resolve_place_value(value);
        if (!place.valid()) return;
        bool mutable_access =
            force_mutable || place_value_is_mutable(value);
        std::string name = node_name(place.root);
        if (name.empty() && value != nullptr &&
            value->val_kind() == ValueKind::Identifier) {
            const auto raw = value->as_identifier_unsafe()->value;
            name.assign(raw.data(), raw.size());
        }
        add_access(current_participant, place, mutable_access,
                   value ? value->encoded_location() : fallback_location, name);
    }

    void check_internal_loans(Participant& worker) {
        for (size_t i = 0; i < worker.loans.size(); ++i) {
            for (size_t j = i + 1; j < worker.loans.size(); ++j) {
                const Loan& a = worker.loans[i];
                const Loan& b = worker.loans[j];
                if (!places_overlap(a.place, b.place)) continue;
                if (!a.mutable_access && !b.mutable_access) continue;
                const std::string name = !b.name.empty() ? b.name
                    : (!a.name.empty() ? a.name : node_name(a.place.root));
                report(b.location, "SAFE-SCOPED-002",
                       "a mutable capture of '" + name +
                       "' aliases another access in the same locked scope; "
                       "use disjoint values or synchronized shared state");
                return;
            }
        }
    }

    static void merge_participant(Participant& dst, const Participant& src) {
        dst.accesses.insert(dst.accesses.end(), src.accesses.begin(), src.accesses.end());
    }

    void merge_region_into(ScopeRegion& region, Participant& dst) {
        merge_participant(dst, region.body_part);
        for (auto& task : region.tasks) {
            if (task && task->worker) {
                merge_participant(dst, *task->worker);
            }
        }
    }

    void check_one_local(ASTNode* local) {
        if (local == nullptr) return;
        for (auto& f : flows) {
            for (TaskState* t : f.live) {
                if (t == nullptr || !t->worker) continue;
                for (const Loan& loan : t->worker->loans) {
                    if (!loan.borrowed || !loan.place.valid()) continue;
                    if (loan.place.root != local) continue;
                    const std::string name = !loan.name.empty() ? loan.name
                        : node_name(loan.place.root);
                    report(loan.location, "SAFE-SCOPED-003",
                           "a scoped worker cannot retain a borrow of '" + name +
                           "', which is declared inside the scope body, past that "
                           "local's lifetime; join the task before the local "
                           "leaves scope");
                    return;
                }
            }
        }
    }

    void check_locals_vec(const std::vector<ASTNode*>& locals) {
        for (ASTNode* local : locals) check_one_local(local);
    }

    void check_region(ScopeRegion& region) {
        for (auto& task_ptr : region.tasks) {
            if (!task_ptr) continue;
            TaskState& task = *task_ptr;
            if (!task.may_repeat) continue;
            for (const Loan& loan : task.worker->loans) {
                if (!loan.mutable_access) continue;
                const std::string name = !loan.name.empty() ? loan.name
                    : node_name(loan.place.root);
                report(task.spawn_location, "SAFE-SCOPED-002",
                       "a mutable capture of '" + name +
                       "' from a loop-spawned scoped worker may overlap another "
                       "instance of the worker; join the task before looping or "
                       "use synchronized shared state");
                break;
            }
        }
        for (auto& task_ptr : region.tasks) {
            if (!task_ptr || !task_ptr->may_repeat) continue;
            for (const Loan& loan : task_ptr->worker->loans) {
                if (!loan.borrowed || !loan.place.valid()) continue;
                if (region.body_locals.count(loan.place.root) == 0) continue;
                const std::string name = !loan.name.empty() ? loan.name
                    : node_name(loan.place.root);
                report(loan.location, "SAFE-SCOPED-003",
                       "a scoped worker cannot retain a borrow of '" + name +
                       "', which is declared inside the scope body, past that "
                       "local's lifetime; join the task before the local leaves "
                       "scope");
                break;
            }
        }
    }

    void normalize_flows() {
        if (flows.empty()) return;
        bool collapsed = false;
        for (auto& f : flows) {
            for (auto it = f.handles.begin(); it != f.handles.end();) {
                if (f.live.count(it->second) == 0) it = f.handles.erase(it);
                else ++it;
            }
            for (auto it = f.stale.begin(); it != f.stale.end();) {
                if (f.live.count(it->second) == 0) it = f.stale.erase(it);
                else ++it;
            }
            if (f.collapsed) collapsed = true;
        }
        if (!collapsed) {
            std::vector<FlowState> unique;
            for (auto& f : flows) {
                bool dup = false;
                for (auto& u : unique) {
                    if (u == f) { dup = true; break; }
                }
                if (!dup) unique.push_back(std::move(f));
            }
            flows = std::move(unique);
            if (flows.size() <= 64) return;
        }
        FlowState c;
        c.collapsed = true;
        for (auto& f : flows) {
            for (TaskState* t : f.live) c.live.insert(t);
        }
        if (!regions.empty()) {
            for (auto& tp : regions.back()->tasks) {
                if (!tp) continue;
                c.live.insert(tp.get());
                tp->unjoinable = true;
            }
        }
        flows.assign(1, std::move(c));
    }

    static void append_flows(std::vector<FlowState>& dst,
                             const std::vector<FlowState>& src) {
        dst.insert(dst.end(), src.begin(), src.end());
    }

    void mark_loop_bypass(bool all_loops) {
        if (loop_stack.empty()) return;
        size_t start = all_loops ? 0 : loop_stack.size() - 1;
        for (size_t i = start; i < loop_stack.size(); ++i) {
            for (TaskState* t : loop_stack[i].fresh) {
                if (t == nullptr || t->loop_bad) continue;
                for (auto& f : flows) {
                    if (f.live.count(t)) { t->loop_bad = true; break; }
                }
            }
        }
    }

    void check_loop_fresh(LoopContext& lc,
                          const std::vector<FlowState>& states) {
        for (TaskState* t : lc.fresh) {
            if (t == nullptr) continue;
            bool live = t->loop_bad;
            if (!live) {
                for (auto& s : states) {
                    if (s.live.count(t)) { live = true; break; }
                }
            }
            if (!live) continue;
            t->may_repeat = true;
            t->unjoinable = true;
            if (current_participant == nullptr || !t->worker) continue;
            for (size_t i = lc.access_start;
                 i < current_participant->accesses.size(); ++i) {
                const AccessEvent& be = current_participant->accesses[i];
                if (!be.place.valid()) continue;
                const AccessEvent* wa = nullptr;
                for (const AccessEvent& w : t->worker->accesses) {
                    if (!w.place.valid() || !places_overlap(be.place, w.place)) {
                        continue;
                    }
                    if (!be.mutable_access && !w.mutable_access) continue;
                    wa = &w;
                    break;
                }
                if (wa == nullptr) continue;
                const std::string name = !wa->name.empty() ? wa->name
                    : (!be.name.empty() ? be.name : node_name(be.place.root));
                if (be.mutable_access) {
                    report(be.location, "SAFE-SCOPED-002",
                           "a scope-body access to '" + name +
                           "' overlaps a live scoped task's capture; join the "
                           "task before accessing it or use disjoint values or "
                           "synchronized shared state");
                } else {
                    report(wa->location, "SAFE-SCOPED-002",
                           "a mutable capture of '" + name +
                           "' overlaps a live scope-body access in the same "
                           "scope; join the task before accessing it or use "
                           "disjoint values or synchronized shared state");
                }
                break;
            }
        }
    }

    void simple_loop_begin() {
        LoopContext lc;
        lc.id = next_loop_id++;
        loop_stack.push_back(std::move(lc));
    }

    void simple_loop_end() {
        if (loop_stack.empty()) return;
        LoopContext done = std::move(loop_stack.back());
        loop_stack.pop_back();
        for (TaskState* t : done.fresh) {
            if (t != nullptr) {
                t->may_repeat = true;
                t->unjoinable = true;
            }
        }
    }

    struct ContextSnapshot {
        Participant* participant = nullptr;
        bool collect_locals = false;
        bool in_nested_lambda = false;
        bool flow_ctx = false;
        bool in_loop_init = false;
        unsigned no_release_depth = 0;
    };

    ContextSnapshot save_context() const {
        return ContextSnapshot{current_participant, collect_body_locals,
                               in_nested_lambda, flow_ctx, in_loop_init,
                               no_release_depth};
    }

    void restore_context(const ContextSnapshot& saved) {
        current_participant = saved.participant;
        collect_body_locals = saved.collect_locals;
        in_nested_lambda = saved.in_nested_lambda;
        flow_ctx = saved.flow_ctx;
        in_loop_init = saved.in_loop_init;
        no_release_depth = saved.no_release_depth;
    }

    void analyze_scope_region(LambdaFunction* body, SourceLocation call_location) {
        if (body == nullptr) return;
        ContextSnapshot saved = save_context();
        std::vector<FlowState> saved_flows = flows;
        std::vector<LoopContext> saved_loops = loop_stack;
        std::vector<std::vector<ASTNode*>> saved_frames = local_frames;
        ScopeRegion region;
        region.body = body;
        region.call_location = call_location;
        for (FunctionParam* param : body->params) {
            if (param != nullptr) region.body_locals.insert(param);
        }
        regions.push_back(&region);
        current_participant = &region.body_part;
        collect_body_locals = true;
        in_nested_lambda = false;
        flow_ctx = true;
        in_loop_init = false;
        no_release_depth = 0;
        loop_stack.clear();
        if (saved.flow_ctx && !saved_flows.empty()) {
            flows = saved_flows;
        } else {
            flows.assign(1, FlowState{});
        }
        region.frame_base = local_frames.size();
        VisitScope(&body->scope);
        for (ASTNode* loc : region.body_locals) check_one_local(loc);
        regions.pop_back();
        flows = std::move(saved_flows);
        loop_stack = std::move(saved_loops);
        restore_context(saved);
        local_frames = std::move(saved_frames);
        check_region(region);
        if (saved.participant != nullptr) {
            merge_region_into(region, *saved.participant);
        }
    }

    struct WorkerAnalysisResult {
        std::unique_ptr<Participant> participant;
        bool has_unknown = false;
    };

    std::unique_ptr<Participant> analyze_worker_lambda(
            LambdaFunction* lambda,
            Value* value_arg,
            ValueArgMode value_mode,
            bool& has_unknown) {
        auto worker = std::make_unique<Participant>();
        has_unknown = false;
        for (CapturedVariable* cap : lambda->captureList) {
            if (cap == nullptr) continue;
            SourceLocation loc = cap->encoded_location();
            const std::string cap_name(cap->name.data(), cap->name.size());
            ASTNode* raw_linked = cap->linked;
            if (escape_handle_node(raw_linked)) continue;
            Place capture_place = resolve_place_node(raw_linked, 0);
            if (!capture_place.valid() ||
                !is_tracked_root(capture_place.root)) {
                report(loc, "SAFE-SCOPED-004",
                       "cannot prove the capture provenance of this scoped callback; "
                       "pass a directly written lambda (erased/indirect callbacks are "
                       "rejected conservatively)");
                has_unknown = true;
                continue;
            }
            capture_place.path.clear();
            capture_place.wildcard = true;
            bool borrowed = cap->capture_by_ref;
            bool mutable_access = cap->refType.is_mutable;
            if (!borrowed) {
                BaseType* cap_type = cap->known_type();
                if (cap_type != nullptr) {
                    BaseType* canonical = cap_type->canonical();
                    if (canonical != nullptr &&
                        canonical->kind() == BaseTypeKind::Reference) {
                        borrowed = true;
                        mutable_access =
                            canonical->as_reference_type_unsafe()->is_mutable;
                    } else if (type_contains_borrow(cap_type)) {
                        borrowed = true;
                        mutable_access = true;
                    }
                }
            }
            if (!borrowed && !cap->capture_by_ref) {
                // An owned by-value capture moves its value out of the body; it
                // is not an alias of the caller's place.
                continue;
            }
            add_loan(worker.get(), capture_place, mutable_access, borrowed,
                     loc, cap_name);
        }

        if (value_arg != nullptr && value_mode != ValueArgMode::None) {
            Place value_place = resolve_place_value(value_arg);
            SourceLocation loc = value_arg->encoded_location();
            if (!value_place.valid() ||
                !is_tracked_root(value_place.root)) {
                report(loc, "SAFE-SCOPED-004",
                       "cannot prove the capture provenance of this scoped helper "
                       "argument; pass a direct place expression so the aliased root "
                       "is known");
                has_unknown = true;
            } else {
                std::string name = node_name(value_place.root);
                add_loan(worker.get(), value_place,
                         value_mode == ValueArgMode::Mutable, true, loc, name);
            }
        }

        check_internal_loans(*worker);

        ContextSnapshot saved = save_context();
        std::vector<LoopContext> saved_loops = loop_stack;
        current_participant = worker.get();
        collect_body_locals = false;
        in_nested_lambda = false;
        flow_ctx = false;
        in_loop_init = false;
        no_release_depth = 0;
        loop_stack.clear();
        VisitScope(&lambda->scope);
        loop_stack = std::move(saved_loops);
        restore_context(saved);
        return worker;
    }

    TaskState* add_task(std::unique_ptr<Participant> worker,
                        SourceLocation spawn_location,
                        bool returns_task,
                        FunctionCall* spawn_call) {
        if (regions.empty() || worker == nullptr) return nullptr;
        ScopeRegion* region = regions.back();
        auto task = std::make_unique<TaskState>();
        task->owner = region;
        task->worker = std::move(worker);
        task->spawn_location = spawn_location;
        if (!returns_task || !flow_ctx) task->unjoinable = true;
        if (!loop_stack.empty()) {
            task->spawn_loop_id = loop_stack.back().id;
            for (auto& lc : loop_stack) lc.fresh.push_back(task.get());
        }
        TaskState* raw = task.get();
        check_worker_vs_live(*task->worker);
        region->tasks.push_back(std::move(task));
        for (auto& f : flows) f.live.insert(raw);
        if (returns_task && spawn_call != nullptr) {
            region->spawn_calls[spawn_call] = raw;
        }
        return raw;
    }

    TaskState* spawn_result_for_value(Value* value) {
        if (regions.empty()) return nullptr;
        Value* core = unwrap_direct_value(value);
        if (core == nullptr || core->val_kind() != ValueKind::FunctionCall) {
            return nullptr;
        }
        ScopeRegion* region = regions.back();
        auto found = region->spawn_calls.find(core);
        if (found == region->spawn_calls.end()) return nullptr;
        return found->second;
    }

    void visit_spawn_operands(FunctionCall* call, const ScopedCallInfo& info) {
        if (call->parent_val != nullptr) visit_it(call->parent_val);
        for (auto& arg : call->generic_list) visit_it(arg);
        for (size_t i = 0; i < call->values.size(); ++i) {
            if (i == info.closure_arg) continue;
            if (info.value_mode != ValueArgMode::None && i == info.value_arg) {
                continue;
            }
            visit_it(call->values[i]);
        }
    }

    void handle_scope_entry(FunctionCall* call, const ScopedCallInfo& info) {
        if (info.closure_arg >= call->values.size()) {
            RecursiveVisitor<Analyzer>::VisitFunctionCall(call);
            return;
        }
        Value* body_arg = call->values[info.closure_arg];
        if (value_is_marker_param(body_arg)) {
            visit_it(call->parent_val);
            for (size_t i = 0; i < call->values.size(); ++i) {
                if (i != info.closure_arg) visit_it(call->values[i]);
            }
            return;
        }
        LambdaFunction* body = resolve_direct_lambda(body_arg);
        if (body == nullptr) {
            if (!is_noncapturing_callable(body_arg)) {
                report(body_arg ? body_arg->encoded_location()
                                : call->encoded_location(),
                       "SAFE-SCOPED-004",
                       "cannot prove the capture provenance of this scoped scope "
                       "body; pass a directly written lambda (erased/indirect "
                       "callbacks are rejected conservatively)");
            }
        } else {
            analyze_scope_region(body, call->encoded_location());
        }
        visit_it(call->parent_val);
        for (size_t i = 0; i < call->values.size(); ++i) {
            if (i != info.closure_arg) visit_it(call->values[i]);
        }
    }

    void handle_spawn_call(FunctionCall* call, const ScopedCallInfo& info) {
        if (info.closure_arg >= call->values.size()) {
            RecursiveVisitor<Analyzer>::VisitFunctionCall(call);
            return;
        }
        Value* closure_arg = call->values[info.closure_arg];
        if (value_is_marker_param(closure_arg)) {
            visit_it(call->parent_val);
            for (size_t i = 0; i < call->values.size(); ++i) {
                if (i != info.closure_arg && i != info.value_arg) {
                    visit_it(call->values[i]);
                }
            }
            return;
        }
        LambdaFunction* lambda = resolve_direct_lambda(closure_arg);
        bool noncapturing_fn = lambda == nullptr &&
            is_noncapturing_callable(closure_arg);
        if (lambda == nullptr && !noncapturing_fn) {
            report(closure_arg ? closure_arg->encoded_location()
                               : call->encoded_location(),
                   "SAFE-SCOPED-004",
                   "cannot prove the capture provenance of this scoped worker; "
                   "pass a directly written lambda (erased/indirect callbacks are "
                   "rejected conservatively)");
            visit_it(call->parent_val);
            for (size_t i = 0; i < call->values.size(); ++i) {
                if (i != info.closure_arg && i != info.value_arg) {
                    visit_it(call->values[i]);
                }
            }
            return;
        }

        Value* value_arg = nullptr;
        if (info.value_mode != ValueArgMode::None &&
            info.value_arg < call->values.size()) {
            value_arg = call->values[info.value_arg];
        }

        std::unique_ptr<Participant> worker;
        bool had_unknown = false;
        if (lambda != nullptr) {
            worker = analyze_worker_lambda(
                lambda, value_arg, info.value_mode, had_unknown);
        } else if (value_arg != nullptr && info.value_mode != ValueArgMode::None) {
            worker = std::make_unique<Participant>();
            Place value_place = resolve_place_value(value_arg);
            if (!value_place.valid() ||
                !is_tracked_root(value_place.root)) {
                report(value_arg->encoded_location(), "SAFE-SCOPED-004",
                       "cannot prove the capture provenance of this scoped helper "
                       "argument; pass a direct place expression so the aliased root "
                       "is known");
                had_unknown = true;
            } else {
                std::string name = node_name(value_place.root);
                add_loan(worker.get(), value_place,
                         info.value_mode == ValueArgMode::Mutable, true,
                         value_arg->encoded_location(), name);
            }
            check_internal_loans(*worker);
        } else {
            worker = std::make_unique<Participant>();
        }

        // Operands (receiver text/args other than the closure and value borrow)
        // are evaluated before the spawn call creates the worker.
        visit_spawn_operands(call, info);

        if (info.deferred) {
            if (regions.empty()) {
                report(closure_arg ? closure_arg->encoded_location()
                                   : call->encoded_location(),
                       "SAFE-SCOPED-004",
                       "a deferred scoped worker spawn must be inside a statically "
                       "modeled scope body; inline the spawn inside "
                       "std::concurrency.scope/scoped_run_closure");
            } else {
                add_task(std::move(worker), call->encoded_location(),
                         info.returns_task, call);
            }
        } else {
            // The single-call form joins before returning. It overlaps any
            // enclosing scope's persistent workers, so merge its accesses into
            // the current thread participant at the call's event order.
            if (current_participant != nullptr) {
                if (!regions.empty() && current_participant != &regions.back()->body_part) {
                    for (const Loan& loan : worker->loans) {
                        if (!loan.borrowed || !loan.place.valid()) continue;
                        for (ScopeRegion* region : regions) {
                            if (region->body_locals.find(loan.place.root) ==
                                region->body_locals.end()) {
                                continue;
                            }
                            const std::string name = !loan.name.empty()
                                ? loan.name : node_name(loan.place.root);
                            report(loan.location, "SAFE-SCOPED-003",
                                   "a scoped worker cannot retain a borrow of '" +
                                   name + "', which is declared inside the scope "
                                   "body, past that local's lifetime; join the task "
                                   "before the local leaves scope");
                        }
                    }
                }
                check_worker_vs_live(*worker);
                merge_participant(*current_participant, *worker);
            }
        }
    }

    void handle_scoped_callback_helper(FunctionCall* call, FunctionDeclaration* callee) {
        std::vector<bool> processed(call->values.size(), false);
        for (size_t i = 0; i < call->values.size(); ++i) {
            FunctionParam* param = callee->func_param_for_arg_at(
                static_cast<unsigned>(i));
            if (param == nullptr || !param->type) continue;
            if (!is_scoped_send_capture_type(
                    const_cast<BaseType*>(param->type.getType()))) {
                continue;
            }
            processed[i] = true;
        }
        if (call->parent_val != nullptr) visit_it(call->parent_val);
        for (size_t i = 0; i < call->values.size(); ++i) {
            if (!processed[i] && call->values[i] != nullptr) {
                visit_it(call->values[i]);
            }
        }
        for (size_t i = 0; i < call->values.size(); ++i) {
            if (!processed[i]) continue;
            FunctionParam* param = callee->func_param_for_arg_at(
                static_cast<unsigned>(i));
            Value* arg = call->values[i];
            if (value_is_marker_param(arg)) {
                continue;
            }
            ParamUseInfo use = classify_param_use(callee, param);
            LambdaFunction* lambda = resolve_direct_lambda(arg);
            bool noncapturing_fn = lambda == nullptr && is_noncapturing_callable(arg);
            if (use.scope_body) {
                if (lambda != nullptr) {
                    analyze_scope_region(lambda, call->encoded_location());
                } else if (!noncapturing_fn) {
                    report(arg ? arg->encoded_location() : call->encoded_location(),
                           "SAFE-SCOPED-004",
                           "cannot prove the capture provenance of this scoped "
                           "callback; pass a directly written lambda");
                }
                continue;
            }
            if (use.unknown && lambda == nullptr) {
                report(arg ? arg->encoded_location() : call->encoded_location(),
                       "SAFE-SCOPED-004",
                       "cannot prove the capture provenance of this scoped "
                       "callback; pass a directly written lambda");
                continue;
            }
            if (!use.immediate && !use.deferred) {
                // The audited helper does not submit this callback (for example
                // it discards it), so there is no worker to model.
                continue;
            }
            if (lambda == nullptr && !noncapturing_fn) {
                report(arg ? arg->encoded_location() : call->encoded_location(),
                       "SAFE-SCOPED-004",
                       "cannot prove the capture provenance of this scoped "
                       "callback; pass a directly written lambda");
                continue;
            }
            bool deferred = use.deferred;
            unsigned repetitions = deferred ? std::max(1u, use.deferred_count) : 1u;
            for (unsigned rep = 0; rep < repetitions; ++rep) {
                std::unique_ptr<Participant> worker;
                if (lambda != nullptr) {
                    bool had_unknown = false;
                    worker = analyze_worker_lambda(
                        lambda, nullptr, ValueArgMode::None, had_unknown);
                } else {
                    worker = std::make_unique<Participant>();
                }
                if (deferred) {
                    if (regions.empty()) {
                        report(arg ? arg->encoded_location() : call->encoded_location(),
                               "SAFE-SCOPED-004",
                               "a deferred scoped worker helper must be called inside "
                               "a statically modeled scope body");
                    } else {
                        add_task(std::move(worker), call->encoded_location(),
                                 false, nullptr);
                    }
                } else if (current_participant != nullptr) {
                    check_worker_vs_live(*worker);
                    merge_participant(*current_participant, *worker);
                }
            }
        }
    }

    Value* method_receiver(FunctionCall* call) {
        if (call == nullptr || call->parent_val == nullptr) return nullptr;
        Value* parent = unwrap_direct_value(call->parent_val);
        if (parent == nullptr) return nullptr;
        if (parent->val_kind() != ValueKind::AccessChain) return nullptr;
        auto* chain = parent->as_access_chain_unsafe();
        if (chain == nullptr || chain->values.size() != 2) return nullptr;
        return chain->values[0];
    }

    void handle_join_call(FunctionCall* call) {
        Value* receiver = method_receiver(call);
        Value* recv_core = receiver ? unwrap_direct_value(receiver) : nullptr;
        bool handled_receiver = false;
        if (recv_core != nullptr && recv_core->val_kind() == ValueKind::Identifier) {
            ASTNode* linked = recv_core->as_identifier_unsafe()->linked;
            for (auto& f : flows) {
                auto h = f.handles.find(linked);
                if (h == f.handles.end()) continue;
                TaskState* t = h->second;
                handled_receiver = true;
                if (t != nullptr && f.live.count(t) && can_release_task(t) &&
                    !f.collapsed) {
                    f.live.erase(t);
                }
            }
            for (auto& f : flows) {
                if (f.handles.find(linked) != f.handles.end()) continue;
                auto s = f.stale.find(linked);
                if (s != f.stale.end()) {
                    mark_task_escaped(s->second);
                    handled_receiver = true;
                    continue;
                }
                Place rp = resolve_place_node(linked, 0);
                if (!rp.valid() || rp.root == linked) continue;
                auto hr = f.handles.find(rp.root);
                if (hr != f.handles.end()) {
                    mark_task_escaped(hr->second);
                    handled_receiver = true;
                    continue;
                }
                auto sr = f.stale.find(rp.root);
                if (sr != f.stale.end()) {
                    mark_task_escaped(sr->second);
                    handled_receiver = true;
                }
            }
        } else if (recv_core != nullptr &&
                   recv_core->val_kind() == ValueKind::FunctionCall) {
            FunctionCall* recv_call = recv_core->as_func_call_unsafe();
            visit_it(recv_call);
            TaskState* t = spawn_result_for_value(recv_call);
            if (t != nullptr) {
                for (auto& f : flows) {
                    if (f.live.count(t) && can_release_task(t) && !f.collapsed) {
                        f.live.erase(t);
                    }
                }
            }
            handled_receiver = true;
        }
        if (!handled_receiver) {
            if (call->parent_val != nullptr) visit_it(call->parent_val);
        }
        for (auto& arg : call->generic_list) visit_it(arg);
        for (Value* val : call->values) {
            if (val != nullptr) visit_it(val);
        }
    }

    void VisitFunctionCall(FunctionCall* call) {
        if (call == nullptr) return;
        ScopedCallInfo info = classify_call(call);
        if (info.kind == ScopedCallKind::ScopeEntry) {
            handle_scope_entry(call, info);
            return;
        }
        if (info.kind == ScopedCallKind::Spawn) {
            handle_spawn_call(call, info);
            return;
        }
        if (info.kind == ScopedCallKind::Join) {
            handle_join_call(call);
            return;
        }
        if (info.callee != nullptr &&
            (info.callee->attrs.scoped_callback ||
             function_has_scoped_marker_param(info.callee))) {
            handle_scoped_callback_helper(call, info.callee);
            return;
        }
        RecursiveVisitor<Analyzer>::VisitFunctionCall(call);
    }

    void VisitVariableIdentifier(VariableIdentifier* id) {
        if (id == nullptr) return;
        if (escape_handle_node(id->linked)) return;
        Place place = resolve_place_value(id);
        if (current_participant != nullptr && place.valid() &&
            is_tracked_root(place.root)) {
            bool mutable_access = place_value_is_mutable(id);
            std::string name = node_name(place.root);
            if (name.empty()) name.assign(id->value.data(), id->value.size());
            add_access(current_participant, place, mutable_access,
                       id->encoded_location(), name);
        }
    }

    void VisitAccessChain(AccessChain* chain) {
        if (chain == nullptr) return;
        if (!chain->values.empty()) {
            escape_handle_in_place(chain->values[0]);
        }
        if (current_participant != nullptr) {
            record_place_access(chain, false, chain->encoded_location());
        }
        for (size_t i = 0; i < chain->values.size(); ++i) {
            Value* element = chain->values[i];
            if (element == nullptr ||
                element->val_kind() == ValueKind::Identifier) {
                continue;
            }
            if (element->val_kind() == ValueKind::IndexOperator) {
                auto* index = element->as_index_op_unsafe();
                if (index->idx != nullptr) visit_it(index->idx);
                continue;
            }
            if (i == 0 || !is_place_syntax(element)) {
                visit_it(element);
            } else {
                visit_place_subexpressions(element);
            }
        }
    }

    void VisitIndexOperator(IndexOperator* value) {
        if (value == nullptr) return;
        escape_handle_in_place(value->parent_val);
        if (current_participant != nullptr) {
            record_place_access(value, false, value->encoded_location());
        }
        visit_place_subexpressions(value->parent_val);
        if (value->idx != nullptr) visit_it(value->idx);
    }

    bool try_handle_move_assignment(AssignStatement* assign) {
        if (assign == nullptr || assign->assOp != Operation::Assignment) {
            return false;
        }
        VariableIdentifier* dst_id = bare_identifier(assign->lhs);
        VariableIdentifier* src_id = bare_identifier(assign->value);
        if (dst_id == nullptr || src_id == nullptr) return false;
        ASTNode* dst = dst_id->linked;
        ASTNode* src = src_id->linked;
        if (!is_owned_task_local(dst)) return false;
        return try_bind_handle_move(src, dst);
    }

    void VisitAssignmentStmt(AssignStatement* assign) {
        if (assign == nullptr) return;
        if (try_handle_move_assignment(assign)) return;
        if (assign->assOp == Operation::Assignment && assign->value != nullptr) {
            VariableIdentifier* dst_id = bare_identifier(assign->lhs);
            if (dst_id != nullptr && is_owned_task_local(dst_id->linked)) {
                Value* core = unwrap_direct_value(assign->value);
                if (core != nullptr && core->val_kind() == ValueKind::FunctionCall) {
                    ScopedCallInfo ci =
                        classify_call(core->as_func_call_unsafe());
                    if (ci.kind == ScopedCallKind::Spawn && ci.deferred &&
                        ci.returns_task) {
                        visit_it(assign->value);
                        TaskState* task = spawn_result_for_value(assign->value);
                        if (task != nullptr && !regions.empty() &&
                            task->owner == regions.back()) {
                            bind_spawn_handle(dst_id->linked, task);
                        }
                        return;
                    }
                }
            }
        }
        if (assign->lhs != nullptr) {
            record_place_access(assign->lhs, true, assign->encoded_location());
            escape_handle_in_place(assign->lhs);
            visit_place_subexpressions(assign->lhs);
        }
        if (assign->value != nullptr) visit_it(assign->value);
    }

    void VisitIncDecNode(IncDecNode* node) {
        if (node == nullptr) return;
        Value* target = node->value.getValue();
        record_place_access(target, true, node->encoded_location());
        escape_handle_in_place(target);
        visit_place_subexpressions(target);
    }

    void VisitIncDecValue(IncDecValue* value) {
        if (value == nullptr) return;
        Value* target = value->getValue();
        record_place_access(target, true, value->encoded_location());
        escape_handle_in_place(target);
        visit_place_subexpressions(target);
    }

    void VisitReferenceOfValue(ReferenceOfValue* value) {
        if (value == nullptr) return;
        record_place_access(value->value, value->is_mutable,
                            value->encoded_location());
        escape_handle_in_place(value->value);
        visit_place_subexpressions(value->value);
    }

    void VisitAddrOfValue(AddrOfValue* value) {
        if (value == nullptr) return;
        record_place_access(value->value, value->is_mutable,
                            value->encoded_location());
        escape_handle_in_place(value->value);
        visit_place_subexpressions(value->value);
    }

    void mark_scope_frame_end() {
        if (!local_frames.empty()) {
            if (flow_ctx && collect_body_locals && !in_nested_lambda &&
                !regions.empty()) {
                check_locals_vec(local_frames.back());
            }
            local_frames.pop_back();
        }
    }

    void VisitScope(Scope* scope) {
        if (scope == nullptr) return;
        local_frames.emplace_back();
        for (ASTNode* node : scope->nodes) {
            if (node != nullptr) visit_it(node);
        }
        mark_scope_frame_end();
    }

    void VisitBlockScope(BlockScope* scope) {
        if (scope == nullptr) return;
        local_frames.emplace_back();
        for (ASTNode* node : scope->nodes) {
            if (node != nullptr) visit_it(node);
        }
        mark_scope_frame_end();
    }

    void VisitVarInitStmt(VarInitStatement* init) {
        if (init == nullptr) return;
        if (collect_body_locals && !in_nested_lambda && !regions.empty()) {
            ScopeRegion* region = regions.back();
            region->body_locals.insert(init);
            region->var_loop[init] =
                (loop_stack.empty() || in_loop_init) ? 0u : loop_stack.back().id;
            if (!local_frames.empty()) local_frames.back().push_back(init);
        }
        if (init->type) {
            visit_it(init->type);
        }
        bool moved = false;
        VariableIdentifier* move_src = bare_identifier(init->value);
        if (move_src != nullptr &&
            type_is_owned_scoped_task(init->known_type())) {
            moved = try_bind_handle_move(move_src->linked, init);
        }
        if (!moved && init->value != nullptr) {
            visit_it(init->value);
        }
        TaskState* task = spawn_result_for_value(init->value);
        if (task != nullptr && !regions.empty() &&
            task->owner == regions.back()) {
            bind_spawn_handle(init, task);
        }
    }

    void VisitLambdaFunction(LambdaFunction* lambda) {
        if (lambda == nullptr) return;
        if (current_participant != nullptr) {
            for (CapturedVariable* cap : lambda->captureList) {
                if (cap == nullptr) continue;
                if (escape_handle_node(cap->linked)) continue;
                Place cap_place = resolve_place_node(cap->linked, 0);
                if (!cap_place.valid() || !is_tracked_root(cap_place.root)) {
                    continue;
                }
                cap_place.path.clear();
                cap_place.wildcard = true;
                bool borrowed = cap->capture_by_ref;
                bool mutable_access = cap->refType.is_mutable;
                if (!borrowed) {
                    BaseType* cap_type = cap->known_type();
                    if (cap_type != nullptr) {
                        BaseType* canonical = cap_type->canonical();
                        if (canonical != nullptr &&
                            canonical->kind() == BaseTypeKind::Reference) {
                            borrowed = true;
                            mutable_access =
                                canonical->as_reference_type_unsafe()->is_mutable;
                        } else if (type_contains_borrow(cap_type)) {
                            borrowed = true;
                            mutable_access = true;
                        }
                    }
                }
                if (!borrowed) continue;
                const std::string cap_name(cap->name.data(), cap->name.size());
                add_access(current_participant, cap_place, mutable_access,
                           cap->encoded_location(), cap_name);
            }
        }
        ContextSnapshot saved = save_context();
        std::vector<LoopContext> saved_loops = loop_stack;
        collect_body_locals = false;
        in_nested_lambda = true;
        flow_ctx = false;
        in_loop_init = false;
        no_release_depth = 0;
        loop_stack.clear();
        VisitScope(&lambda->scope);
        loop_stack = std::move(saved_loops);
        restore_context(saved);
    }

    void VisitExpression(Expression* expr) {
        if (expr == nullptr) return;
        if (expr->operation == Operation::LogicalAND ||
            expr->operation == Operation::LogicalOR) {
            no_release_depth++;
            visit_it(expr->firstValue);
            visit_it(expr->secondValue);
            no_release_depth--;
            return;
        }
        if (expr->operation == Operation::Conditional) {
            visit_it(expr->firstValue);
            no_release_depth++;
            visit_it(expr->secondValue);
            no_release_depth--;
            return;
        }
        RecursiveVisitor<Analyzer>::VisitExpression(expr);
    }

    void VisitIfStmt(IfStatement* stmt) {
        if (stmt == nullptr) return;
        if (!flow_ctx) {
            visit_it(stmt->condition);
            visit_it(stmt->ifBody);
            for (auto& elif : stmt->elseIfs) {
                visit_it(elif.first);
                visit_it(elif.second);
            }
            if (stmt->elseBody.has_value()) {
                visit_it(stmt->elseBody.value());
            }
            return;
        }
        visit_it(stmt->condition);
        std::vector<FlowState> base = flows;
        std::vector<FlowState> out;
        flows = base;
        visit_it(stmt->ifBody);
        append_flows(out, flows);
        for (auto& elif : stmt->elseIfs) {
            flows = base;
            no_release_depth++;
            visit_it(elif.first);
            no_release_depth--;
            visit_it(elif.second);
            append_flows(out, flows);
        }
        flows = base;
        if (stmt->elseBody.has_value()) {
            visit_it(stmt->elseBody.value());
        }
        append_flows(out, flows);
        flows = std::move(out);
        normalize_flows();
    }

    void VisitIfValue(IfValue* value) {
        if (value == nullptr) return;
        VisitIfStmt(&value->stmt);
    }

    void VisitSwitchStmt(SwitchStatement* stmt) {
        if (stmt == nullptr) return;
        if (!flow_ctx) {
            visit_it(stmt->expression);
            for (auto& thing : stmt->cases) visit_it(thing.first);
            for (auto& scope : stmt->scopes) visit_it(scope);
            return;
        }
        no_release_depth++;
        visit_it(stmt->expression);
        for (auto& thing : stmt->cases) visit_it(thing.first);
        no_release_depth--;
        std::vector<FlowState> base = flows;
        std::vector<FlowState> out;
        for (auto& scope : stmt->scopes) {
            flows = base;
            visit_it(scope);
            append_flows(out, flows);
        }
        if (!stmt->has_default_case() || stmt->scopes.empty()) {
            append_flows(out, base);
        }
        flows = std::move(out);
        normalize_flows();
    }

    void VisitSwitchValue(SwitchValue* value) {
        if (value == nullptr) return;
        VisitSwitchStmt(&value->stmt);
    }

    void VisitWhileLoopStmt(WhileLoop* loop) {
        if (loop == nullptr) return;
        if (!flow_ctx) {
            simple_loop_begin();
            visit_it(loop->condition);
            visit_it(loop->body);
            simple_loop_end();
            return;
        }
        LoopContext lc;
        lc.id = next_loop_id++;
        lc.frame_base = local_frames.size();
        lc.access_start = current_participant
            ? current_participant->accesses.size() : 0;
        loop_stack.push_back(lc);
        no_release_depth++;
        visit_it(loop->condition);
        no_release_depth--;
        std::vector<FlowState> cond = flows;
        std::vector<FlowState> states;
        append_flows(states, cond);
        flows = cond;
        visit_it(loop->body);
        std::vector<FlowState> body_fall = flows;
        append_flows(states, body_fall);
        LoopContext done = std::move(loop_stack.back());
        loop_stack.pop_back();
        append_flows(states, done.continues);
        append_flows(states, done.breaks);
        check_loop_fresh(done, states);
        flows = std::move(states);
        normalize_flows();
    }

    void VisitDoWhileLoopStmt(DoWhileLoop* loop) {
        if (loop == nullptr) return;
        if (!flow_ctx) {
            simple_loop_begin();
            visit_it(loop->body);
            visit_it(loop->condition);
            simple_loop_end();
            return;
        }
        LoopContext lc;
        lc.id = next_loop_id++;
        lc.is_do_while = true;
        lc.frame_base = local_frames.size();
        lc.access_start = current_participant
            ? current_participant->accesses.size() : 0;
        loop_stack.push_back(lc);
        visit_it(loop->body);
        std::vector<FlowState> body_fall = flows;
        LoopContext& active = loop_stack.back();
        std::vector<FlowState> cont = active.continues;
        std::vector<FlowState> cond_in;
        append_flows(cond_in, body_fall);
        append_flows(cond_in, cont);
        flows = cond_in;
        no_release_depth++;
        visit_it(loop->condition);
        no_release_depth--;
        std::vector<FlowState> cond_out = flows;
        LoopContext done = std::move(loop_stack.back());
        loop_stack.pop_back();
        std::vector<FlowState> states;
        append_flows(states, cond_out);
        append_flows(states, body_fall);
        append_flows(states, cont);
        append_flows(states, done.breaks);
        check_loop_fresh(done, states);
        std::vector<FlowState> out;
        append_flows(out, cond_out);
        append_flows(out, done.breaks);
        flows = std::move(out);
        normalize_flows();
    }

    void VisitForLoopStmt(ForLoop* loop) {
        if (loop == nullptr) return;
        if (!flow_ctx) {
            simple_loop_begin();
            visit_it(loop->initializer);
            visit_it(loop->conditionExpr);
            visit_it(loop->incrementerExpr);
            visit_it(loop->body);
            simple_loop_end();
            return;
        }
        LoopContext lc;
        lc.id = next_loop_id++;
        lc.frame_base = local_frames.size();
        lc.access_start = current_participant
            ? current_participant->accesses.size() : 0;
        loop_stack.push_back(lc);
        in_loop_init = true;
        no_release_depth++;
        visit_it(loop->initializer);
        no_release_depth--;
        in_loop_init = false;
        no_release_depth++;
        visit_it(loop->conditionExpr);
        no_release_depth--;
        std::vector<FlowState> cond = flows;
        std::vector<FlowState> states;
        append_flows(states, cond);
        flows = cond;
        visit_it(loop->body);
        std::vector<FlowState> body_fall = flows;
        LoopContext& active = loop_stack.back();
        std::vector<FlowState> cont = active.continues;
        std::vector<FlowState> inc_in;
        append_flows(inc_in, body_fall);
        append_flows(inc_in, cont);
        flows = inc_in;
        no_release_depth++;
        visit_it(loop->incrementerExpr);
        no_release_depth--;
        std::vector<FlowState> inc_out = flows;
        append_flows(states, inc_out);
        append_flows(states, body_fall);
        append_flows(states, cont);
        LoopContext done = std::move(loop_stack.back());
        loop_stack.pop_back();
        append_flows(states, done.breaks);
        check_loop_fresh(done, states);
        std::vector<FlowState> out;
        append_flows(out, cond);
        append_flows(out, inc_out);
        append_flows(out, done.breaks);
        flows = std::move(out);
        normalize_flows();
    }

    void VisitForInLoopStmt(ForInLoop* loop) {
        if (loop == nullptr) return;
        if (!flow_ctx) {
            simple_loop_begin();
            visit_it(loop->expr);
            visit_it(loop->body);
            simple_loop_end();
            return;
        }
        LoopContext lc;
        lc.id = next_loop_id++;
        lc.frame_base = local_frames.size();
        lc.access_start = current_participant
            ? current_participant->accesses.size() : 0;
        loop_stack.push_back(lc);
        no_release_depth++;
        visit_it(loop->expr);
        no_release_depth--;
        std::vector<FlowState> cond = flows;
        std::vector<FlowState> states;
        append_flows(states, cond);
        flows = cond;
        visit_it(loop->body);
        std::vector<FlowState> body_fall = flows;
        append_flows(states, body_fall);
        LoopContext done = std::move(loop_stack.back());
        loop_stack.pop_back();
        append_flows(states, done.continues);
        append_flows(states, done.breaks);
        check_loop_fresh(done, states);
        flows = std::move(states);
        normalize_flows();
    }

    void VisitLoopBlock(LoopBlock* node) {
        if (node == nullptr) return;
        if (!flow_ctx) {
            simple_loop_begin();
            visit_it(node->body);
            simple_loop_end();
            return;
        }
        LoopContext lc;
        lc.id = next_loop_id++;
        lc.frame_base = local_frames.size();
        lc.access_start = current_participant
            ? current_participant->accesses.size() : 0;
        loop_stack.push_back(lc);
        visit_it(node->body);
        std::vector<FlowState> body_fall = flows;
        LoopContext done = std::move(loop_stack.back());
        loop_stack.pop_back();
        std::vector<FlowState> states;
        append_flows(states, body_fall);
        append_flows(states, done.continues);
        append_flows(states, done.breaks);
        check_loop_fresh(done, states);
        flows = std::move(states);
        normalize_flows();
    }

    void VisitLoopValue(LoopValue* value) {
        if (value == nullptr) return;
        VisitLoopBlock(&value->stmt);
    }

    void VisitReturnStmt(ReturnStatement* stmt) {
        if (stmt == nullptr) return;
        if (stmt->value != nullptr) visit_it(stmt->value);
        if (!flow_ctx) return;
        if (!regions.empty()) {
            ScopeRegion* r = regions.back();
            for (ASTNode* loc : r->body_locals) check_one_local(loc);
        }
        mark_loop_bypass(true);
        flows.clear();
    }

    void VisitThrowStmt(ThrowStatement* stmt) {
        if (stmt == nullptr) return;
        if (stmt->value != nullptr) visit_it(stmt->value);
        if (!flow_ctx) return;
        for (ScopeRegion* r : regions) {
            for (ASTNode* loc : r->body_locals) check_one_local(loc);
        }
        mark_loop_bypass(true);
        flows.clear();
    }

    void VisitBreakStmt(BreakStatement* node) {
        if (node == nullptr) return;
        if (node->value != nullptr) visit_it(node->value);
        if (!flow_ctx) return;
        if (!loop_stack.empty()) {
            LoopContext& lc = loop_stack.back();
            for (size_t i = lc.frame_base; i < local_frames.size(); ++i) {
                check_locals_vec(local_frames[i]);
            }
            lc.breaks.insert(lc.breaks.end(), flows.begin(), flows.end());
            mark_loop_bypass(false);
        }
        flows.clear();
    }

    void VisitContinueStmt(ContinueStatement* node) {
        if (node == nullptr) return;
        if (!flow_ctx) return;
        if (!loop_stack.empty()) {
            LoopContext& lc = loop_stack.back();
            for (size_t i = lc.frame_base; i < local_frames.size(); ++i) {
                check_locals_vec(local_frames[i]);
            }
            lc.continues.insert(lc.continues.end(), flows.begin(), flows.end());
            mark_loop_bypass(false);
        }
        flows.clear();
    }

    void VisitFunctionDecl(FunctionDeclaration* decl) {
        if (decl == nullptr) return;
        if (decl->is_generated_fn()) return;
        std::vector<ScopeRegion*> saved_regions = regions;
        Participant* saved_participant = current_participant;
        bool saved_collect = collect_body_locals;
        bool saved_nested = in_nested_lambda;
        bool saved_callback = current_scoped_callback;
        std::vector<FlowState> saved_flows = flows;
        bool saved_flow_ctx = flow_ctx;
        bool saved_loop_init = in_loop_init;
        unsigned saved_no_release = no_release_depth;
        std::vector<LoopContext> saved_loops = loop_stack;
        std::vector<std::vector<ASTNode*>> saved_frames = local_frames;
        regions.clear();
        current_participant = nullptr;
        collect_body_locals = false;
        in_nested_lambda = false;
        current_scoped_callback = decl->attrs.scoped_callback;
        flows.clear();
        flow_ctx = false;
        in_loop_init = false;
        no_release_depth = 0;
        loop_stack.clear();
        local_frames.clear();
        RecursiveVisitor<Analyzer>::VisitFunctionDecl(decl);
        local_frames = std::move(saved_frames);
        loop_stack = std::move(saved_loops);
        no_release_depth = saved_no_release;
        in_loop_init = saved_loop_init;
        flow_ctx = saved_flow_ctx;
        flows = std::move(saved_flows);
        current_scoped_callback = saved_callback;
        in_nested_lambda = saved_nested;
        collect_body_locals = saved_collect;
        current_participant = saved_participant;
        regions = std::move(saved_regions);
    }

};

class ParamUseScanner : public RecursiveVisitor<ParamUseScanner> {
public:
    Analyzer& owner;
    FunctionParam* target;
    ParamUseInfo info;

    ParamUseScanner(Analyzer& owner, FunctionParam* target)
        : owner(owner), target(target) {}

    void VisitFunctionCall(FunctionCall* call) {
        if (call == nullptr) return;
        ScopedCallInfo ci = classify_call(call);
        if (ci.kind == ScopedCallKind::ScopeEntry) {
            if (ci.closure_arg < call->values.size() &&
                value_is_param_identity(call->values[ci.closure_arg], target)) {
                info.scope_body = true;
            }
        } else if (ci.kind == ScopedCallKind::Spawn) {
            if (ci.closure_arg < call->values.size() &&
                value_is_param_identity(call->values[ci.closure_arg], target)) {
                if (ci.deferred) {
                    info.deferred = true;
                    info.deferred_count++;
                } else {
                    info.immediate = true;
                }
            }
        } else if (ci.callee != nullptr && ci.callee->body.has_value() &&
                   function_has_scoped_marker_param(ci.callee)) {
            for (size_t i = 0; i < call->values.size(); ++i) {
                FunctionParam* param = ci.callee->func_param_for_arg_at(
                    static_cast<unsigned>(i));
                if (param == nullptr || !param->type) continue;
                if (!is_scoped_send_capture_type(
                        const_cast<BaseType*>(param->type.getType()))) {
                    continue;
                }
                if (value_is_param_identity(call->values[i], target)) {
                    ParamUseInfo nested = owner.classify_param_use(ci.callee, param);
                    combine_param_use(info, nested);
                }
            }
        }
        RecursiveVisitor<ParamUseScanner>::VisitFunctionCall(call);
    }
};


ParamUseInfo Analyzer::classify_param_use(FunctionDeclaration* fn, FunctionParam* param) {
        ParamUseInfo result;
        if (fn == nullptr || param == nullptr || !fn->body.has_value()) {
            return result;
        }
        auto key = std::make_pair(fn, param);
        auto found = param_use_cache.find(key);
        if (found != param_use_cache.end()) return found->second;
        if (!param_use_active.insert(key).second) {
            result.unknown = true;
            return result;
        }
        ParamUseScanner scanner(*this, param);
        for (ASTNode* node : fn->body->nodes) {
            if (node != nullptr) scanner.visit(node);
        }
        param_use_active.erase(key);
        result = scanner.info;
        param_use_cache[key] = result;
        return result;
    }

} // namespace

void check_scoped_capture_aliases(std::span<ASTNode*> nodes,
                                  ASTDiagnoser& diagnoser) {
    Analyzer analyzer(diagnoser);
    for (ASTNode* node : nodes) {
        if (node == nullptr) continue;
        analyzer.visit(node);
    }
}

} // namespace chem::safety
