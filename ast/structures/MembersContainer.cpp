// Copyright (c) Chemical Language Foundation 2025.

#include "MembersContainer.h"

#include <ranges>
#include "compiler/SymbolResolver.h"
#include "StructMember.h"
#include "FunctionDeclaration.h"
#include "VariablesContainer.h"
#include "ast/structures/VariantMember.h"
#include "ast/structures/UnnamedStruct.h"
#include "ast/structures/UnnamedUnion.h"
#include "ast/structures/GenericStructDecl.h"
#include "ast/structures/GenericVariantDecl.h"
#include "ast/structures/GenericUnionDecl.h"
#include "ast/structures/GenericInterfaceDecl.h"
#include "ast/structures/VariantMember.h"
#include "ast/structures/GenericTypeDecl.h"
#include "ast/values/StructValue.h"
#include "ast/utils/GenericUtils.h"
#include "ast/types/GenericType.h"
#include "ast/types/LinkedType.h"
#include "ast/types/PointerType.h"
#include "ast/types/VoidType.h"
#include "ast/structures/UnsafeBlock.h"
#include "ast/types/CapturingFunctionType.h"
#include "ast/types/ArrayType.h"
#include "ast/statements/AliasStmt.h"
#include "ast/statements/Typealias.h"
#include "ast/structures/GenericTypeDecl.h"
#include "ast/structures/If.h"
#include "ast/structures/FunctionDeclaration.h"
#include "ast/structures/InterfaceDefinition.h"
#include "compiler/symres/DeclareTopLevel.h"
#include <iostream>

#include "ImplDefinition.h"

ASTNode *VariablesContainer::child_member_or_inherited_struct(const chem::string_view& name) {
    auto direct_var = direct_variable(name);
    if(direct_var) return direct_var;
    for(auto& inherits : inherited) {
        const auto struct_def = inherits.type->get_direct_linked_struct();
        if(struct_def && struct_def->name_view().data() == name) {
            return struct_def;
        }
    }
    return nullptr;
}

// BaseDefMember *VariablesContainer::inherited_member(const chem::string_view& name) {
//     for(auto& inherits : inherited) {
//         const auto struct_def = inherits.type->get_direct_linked_struct();
//         if(struct_def) {
//             const auto mem = struct_def->child_member(name);
//             if(mem) return mem;
//         }
//     }
//     return nullptr;
// }

BaseDefMember* VariablesContainerBase::largest_member() {
    BaseDefMember* member = nullptr;
    // TODO: using default target data
    // this function is being used by other functions
    auto created = create_target_data();
    for(const auto var : variables()) {
        if(member == nullptr || var->byte_size(created) > member->byte_size(created)) {
            member = var;
        }
    }
    return member;
}

uint64_t VariablesContainerBase::total_byte_size(const TargetData& target) {
    size_t offset = 0;
    size_t maxAlignment = 1;
    for (const auto member : variables()) {
        // Update max alignment
        const auto member_alignment = (size_t) member->known_type()->type_alignment(target);
        maxAlignment = std::max(maxAlignment, member_alignment);
        // Align the current offset
        size_t padding = (member_alignment - (offset % member_alignment)) % member_alignment;
        offset += padding;

        // Add the size of the member
        offset += member->byte_size(target);
    }
    // Align the total size to the largest alignment
    size_t totalPadding = (maxAlignment - (offset % maxAlignment)) % maxAlignment;
    offset += totalPadding;
    return offset;
}

uint64_t VariablesContainer::largest_member_byte_size(const TargetData& target) {
    uint64_t size = 0;
    uint64_t previous;
    for (const auto mem: variables()) {
        previous = mem->byte_size(target);
        if (previous > size) {
            size = previous;
        }
    }
    return size;
}

bool VariablesContainer::isDirectChild(ASTNode* node) {
    const auto p = node->parent();
    if(p == nullptr) return false;
    switch(p->kind()) {
        case ASTNodeKind::GenericStructDecl:
            return p->as_gen_struct_def_unsafe()->master_impl == this;
        case ASTNodeKind::GenericUnionDecl:
            return p->as_gen_union_decl_unsafe()->master_impl == this;
        case ASTNodeKind::GenericVariantDecl:
            return p->as_gen_variant_decl_unsafe()->master_impl == this;
        case ASTNodeKind::GenericInterfaceDecl:
            return p->as_gen_interface_decl_unsafe()->master_impl == this;
        default:
            return p == this;
    }
}

bool MembersContainer::getAllMembersDefaultInitialized() {

    if(default_initialized.has_value()) {
        return default_initialized.value();
    }

    // state variable
    bool final_def_initialized = true;
    bool variables_initialized = true;

    // check all variables have been default initialized
    for(const auto var : variables()) {
        if(var->default_value() != nullptr) {
            continue;
        }
        variables_initialized = false;
        const auto container = var->known_type()->get_members_container();
        if(container) {
            if(container == this) {
                // self composition (recursion)
                continue;
            }
            if(!container->getAllMembersDefaultInitialized()) {
                final_def_initialized = false;
            }
        } else {
            final_def_initialized = false;
        }
    }

    // check if all inherited members are default initialized
    for(auto& inh : inherited) {
        const auto container = inh.type->get_members_container();
        if(container == this) {
            // self inheritance (recursion)
            continue;
        }
        const auto initialized = container->getAllMembersDefaultInitialized();
        if(!initialized) {
            final_def_initialized = false;
        }
    }

    // check if default constructor exists
    const auto cons = default_constructor_func();
    if(cons) {
        setAllMembersDefaultInitialized(true);
        return true;
    }

    setAllMembersDefaultInitialized(final_def_initialized);
    return true;

}

void MembersContainer::take_members_from_parsed_nodes(SymbolResolver& linker, std::vector<ASTNode*>& from_nodes) {

    // Constructors overload by argument type (a call picks the one whose
    // parameters satisfy the arguments), and the std library relies on that
    // (`string` has several `make` overloads). Any other same-named function
    // would silently shadow the earlier one, so it is rejected.
    auto same_name_is_overload = [](ASTNode* existing, FunctionDeclaration* incoming) -> bool {
        if (existing == nullptr || incoming == nullptr || !incoming->is_constructor_fn()) {
            return false;
        }
        return existing->kind() == ASTNodeKind::FunctionDecl
               && existing->as_function_unsafe()->is_constructor_fn();
    };

    for(const auto node : from_nodes) {
        switch(node->kind()) {
            case ASTNodeKind::StructMember:
            case ASTNodeKind::UnnamedStruct:
            case ASTNodeKind::UnnamedUnion:
            case ASTNodeKind::VariantMember:
                if(!insert_variable(node->as_base_def_member_unsafe())) {
                    linker.error(node) << "couldn't insert member because '" << node->as_base_def_member_unsafe()->name << "' already exists";
                }
                break;
            case ASTNodeKind::IfStmt: {
                const auto stmt = node->as_if_stmt_unsafe();
                const auto scope = stmt->get_evaluated_scope_by_linking(linker);
                if(scope) {
                    take_members_from_parsed_nodes(linker, scope->nodes);
                }
                break;
            }
            case ASTNodeKind::UnsafeBlock:
                // TODO make all nodes unsafe
                take_members_from_parsed_nodes(linker, node->as_unsafe_block_unsafe()->scope.nodes);
                break;
            case ASTNodeKind::FunctionDecl: {
                const auto func = node->as_function_unsafe();
                const auto existing = indexes.find(func->name_view());
                if (existing != indexes.end() && !same_name_is_overload(existing->second, func)) {
                    linker.error(node) << "couldn't insert member because '" << func->name_view() << "' already exists";
                } else {
                    insert_func(func);
                }
                break;
            }
            case ASTNodeKind::GenericFuncDecl: {
                // TODO multi function node doesn't support generic functions
                const auto func = node->as_gen_func_decl_unsafe();
                const auto name = func->master_impl->name_view();
                const auto existing = indexes.find(name);
                if (existing != indexes.end() && !same_name_is_overload(existing->second, func->master_impl)) {
                    linker.error(node) << "couldn't insert member because '" << name << "' already exists";
                } else {
                    insert_func(func);
                }
                break;
            }
            case ASTNodeKind::TypealiasStmt: {
                // Container-scoped aliases (including associated-type
                // declarations) are addressable as children, which is what
                // `Self::Item` projection resolution uses.
                const auto alias = node->as_typealias_unsafe();
                auto existing = indexes.find(alias->name_view());
                if (existing != indexes.end() && existing->second != node) {
                    linker.error(node) << "couldn't insert type alias because '"
                                       << alias->name_view() << "' already exists";
                } else {
                    indexes[alias->name_view()] = node;
                }
                evaluated_container.emplace_back(node);
                break;
            }
            case ASTNodeKind::GenericTypeDecl: {
                const auto alias = node->as_gen_type_decl_unsafe()->master_impl;
                auto existing = indexes.find(alias->name_view());
                if (existing != indexes.end() && existing->second != node) {
                    linker.error(node) << "couldn't insert generic type alias because '"
                                       << alias->name_view() << "' already exists";
                } else {
                    indexes[alias->name_view()] = node;
                }
                evaluated_container.emplace_back(node);
                break;
            }
            default:
                evaluated_container.emplace_back(node);
                switch (node->kind()) {
                    case ASTNodeKind::ImplDecl:
                        node->as_impl_def_unsafe()->take_members_from_parsed_nodes(linker);
                        break;
                    default:
                        break;
                }
                break;
        }
    }
}

//void MembersContainer::declare_and_link_no_scope(SymbolResolver &linker) {
//    for(auto& inherits : inherited) {
//        const auto def = inherits.type->get_members_container();
//        if(def) {
//            declare_inherited_members(def, linker);
//        }
//    }
//    // this will only declare aliases
//    declare_parsed_nodes(linker);
//    // declare all the variables manually
//    for (const auto var : variables()) {
//        if(var->name.empty()) {
//#ifdef DEBUG
//            switch(var->kind()) {
//                case ASTNodeKind::UnnamedStruct:
//                case ASTNodeKind::UnnamedUnion:
//                    break;
//                default:
//                    CHEM_THROW_RUNTIME("why does this variable has empty name");
//            }
//#endif
//            continue;
//        } else {
//            linker.declare(var->name, var);
//        }
//    }
//    // declare all the functions
//    TopLevelDeclSymDeclare declarer(linker);
//
//    for(auto& func : functions()) {
//        declarer.visit(func);
//    }
//    for (auto& func: functions()) {
//        func->declare_and_link(linker, (ASTNode*&) func);
//    }
//}
//
//void MembersContainer::declare_and_link(SymbolResolver &linker) {
//    linker.scope_start();
//    declare_and_link_no_scope(linker);
//    linker.scope_end();
//}

FunctionDeclaration* MembersContainer::base_function_with_name(const chem::string_view& name_view) {
    const auto func = direct_child_function(name_view);
    if (func && !func->is_override()) return func;
    // search in inherited interfaces
    for (auto& inh : inherited) {
        const auto linked = inh.type->get_direct_linked_canonical_node();
        if (linked && linked->kind() == ASTNodeKind::InterfaceDecl) {
            const auto interface = linked->as_interface_def_unsafe();
            const auto another = interface->base_function_with_name(name_view);
            if (another) {
                return another;
            }
        }
    }
    // none found
    return nullptr;
}

void MembersContainer::register_use_to_inherited_interfaces(ExtendableMembersContainerNode* definition) {
    for(auto& inherits : inherited) {
        const auto interface = inherits.type->get_direct_linked_interface();
        if(interface) {
            interface->register_use(definition);
            interface->register_use_to_inherited_interfaces(definition);
        }
    }
}

FunctionOverridingInfo MembersContainer::get_func_overriding_info(FunctionDeclaration* function) {
    if(inherited.empty()) return { nullptr, nullptr, nullptr };
    for(auto& inherits : inherited) {
        auto& type = *inherits.type;
        const auto linked_node = type.get_direct_linked_node();
        if(linked_node) {
            const auto linked_node_kind = linked_node->kind();
            if (linked_node_kind == ASTNodeKind::InterfaceDecl) {
                const auto interface = linked_node->as_interface_def_unsafe();
                const auto child_func = interface->direct_child_function(function->name_view());
                if (child_func) {
                    return { &inherits, interface, child_func};
                } else {
                    continue;
                }
            } else if (linked_node_kind == ASTNodeKind::StructDecl) {
                const auto struct_def = linked_node->as_struct_def_unsafe();
                const auto child_func = struct_def->direct_child_function(function->name_view());
                if (child_func) {
                    return { &inherits, struct_def, child_func};
                } else {
                    const auto info = struct_def->get_func_overriding_info(function);
                    if (info.type) {
                        return info;
                    }
                }
            }
        }
    }
    return { nullptr, nullptr, nullptr };
}

InterfaceDefinition* MembersContainer::get_overriding_interface(FunctionDeclaration* function) {
    const auto info = get_func_overriding_info(function);
    return info.base_container ? info.base_container->as_interface_def() : nullptr;
}

FunctionDeclaration* MembersContainer::get_first_constructor() {
    for(const auto function : non_gen_range()) {
        if(function->is_constructor_fn()) {
            return function;
        }
    }
    return nullptr;
}

FunctionDeclaration* MembersContainer::get_first_user_defined_constructor() {
    for(const auto function : non_gen_range()) {
        if(function->is_constructor_fn() && !function->is_generated_fn()) {
            return function;
        }
    }
    return nullptr;
}

FunctionDeclaration* MembersContainer::destructor_func() {
    // `@no_drop` containers have no drop glue, even if a destructor was
    // explicitly declared. This is the storage primitive behind ManuallyDrop
    // and MaybeUninit; leaking is safe, dropping the wrong value is not.
    if (no_drop) return nullptr;
    for (const auto function : non_gen_range()) {
        if(function->is_delete_fn()) {
            return function;
        }
    }
    return nullptr;
}

FunctionDeclaration* MembersContainer::default_constructor_func() {
    for(const auto function : non_gen_range()) {
        if(function->is_constructor_fn() && function->params.empty()) {
            return function;
        }
    }
    return nullptr;
}

FunctionDeclaration* MembersContainer::constructor_func(std::vector<Value*>& forArgs) {
    for (const auto function : non_gen_range()) {
        if(function->is_constructor_fn() && function->satisfy_args(forArgs)) {
            return function;
        }
    }
    return nullptr;
}

FunctionDeclaration* MembersContainer::implicit_constructor_func(Value* value) {
    for (const auto & function : non_gen_range()) {
        if(function->is_implicit() && function->params.size() == 1 && function->params[0]->type->satisfies(value, false)) {
            return function;
        }
    }
    return nullptr;
}

bool all_variables_type_require(VariablesContainerBase& container, bool(*requirement)(BaseType*, Value*), bool variant_container) {
    if(variant_container) {
        for(const auto var : container.variables()) {
            const auto mem = var->as_variant_member_unsafe();
            for(auto& val : mem->values) {
                if(!requirement(val.second->type, val.second->def_value)) {
                    return false;
                }
            }
        }
        return true;
    } else {
        for(const auto var : container.variables()) {
            switch(var->kind()) {
                case ASTNodeKind::UnnamedStruct:
                    if(!all_variables_type_require(*var->as_unnamed_struct_unsafe(), requirement, false)){
                        return false;
                    }
                    break;
                case ASTNodeKind::UnnamedUnion:
                    if(!all_variables_type_require(*var->as_unnamed_union_unsafe(), requirement, false)){
                        return false;
                    }
                    break;
                case ASTNodeKind::StructMember:
                    if(!requirement(var->as_struct_member_unsafe()->type, var->as_struct_member_unsafe()->defValue)) {
                        return false;
                    }
                    break;
                default:
                    break;
            }
        }
        return true;
    }
}

bool all_variables_type_require(VariablesContainer& container, bool(*requirement)(BaseType*, Value*), bool variant_container) {
    for(const auto& inh : container.inherited) {
        if(!requirement(inh.type, nullptr)) {
            return false;
        }
    }
    if(variant_container) {
        for(const auto var : container.variables()) {
            const auto mem = var->as_variant_member_unsafe();
            for(auto& val : mem->values) {
                if(!requirement(val.second->type, val.second->def_value)) {
                    return false;
                }
            }
        }
        return true;
    } else {
        for(const auto var : container.variables()) {
            switch(var->kind()) {
                case ASTNodeKind::UnnamedStruct:
                    if(!all_variables_type_require(*var->as_unnamed_struct_unsafe(), requirement, false)){
                        return false;
                    }
                    break;
                case ASTNodeKind::UnnamedUnion:
                    if(!all_variables_type_require(*var->as_unnamed_union_unsafe(), requirement, false)){
                        return false;
                    }
                    break;
                case ASTNodeKind::StructMember:
                    if(!requirement(var->as_struct_member_unsafe()->type, var->as_struct_member_unsafe()->defValue)) {
                        return false;
                    }
                    break;
                default:
                    break;
            }
        }
        return true;
    }
}

bool variables_type_require(VariablesContainerBase& container, bool(*requirement)(BaseType*), bool variant_container) {
    if(variant_container) {
        for(const auto var : container.variables()) {
            const auto mem = var->as_variant_member_unsafe();
            for(auto& val : mem->values) {
                if(requirement(val.second->type->canonical())) {
                    return true;
                }
            }
        }
        return false;
    } else {
        for(const auto var : container.variables()) {
            switch(var->kind()) {
                case ASTNodeKind::UnnamedStruct:
                    if(variables_type_require(*var->as_unnamed_struct_unsafe(), requirement, false)){
                        return true;
                    }
                    break;
                case ASTNodeKind::UnnamedUnion:
                    if(variables_type_require(*var->as_unnamed_union_unsafe(), requirement, false)){
                        return true;
                    }
                    break;
                case ASTNodeKind::StructMember:
                    if(requirement(var->as_struct_member_unsafe()->type->canonical())) {
                        return true;
                    }
                    break;
                default:
                    break;
            }
        }
        return false;
    }
}

bool variables_type_require(VariablesContainer& container, bool(*requirement)(BaseType*), bool variant_container) {
    for(const auto& inh : container.inherited) {
        if(requirement(inh.type->canonical())) {
            return true;
        }
    }
    if(variant_container) {
        for(const auto var : container.variables()) {
            const auto mem = var->as_variant_member_unsafe();
            for(auto& val : mem->values) {
                if(requirement(val.second->type->canonical())) {
                    return true;
                }
            }
        }
        return false;
    } else {
        for(const auto var : container.variables()) {
            switch(var->kind()) {
                case ASTNodeKind::UnnamedStruct:
                    if(variables_type_require(*var->as_unnamed_struct_unsafe(), requirement, false)){
                        return true;
                    }
                    break;
                case ASTNodeKind::UnnamedUnion:
                    if(variables_type_require(*var->as_unnamed_union_unsafe(), requirement, false)){
                        return true;
                    }
                    break;
                case ASTNodeKind::StructMember:
                    if(requirement(var->as_struct_member_unsafe()->type->canonical())) {
                        return true;
                    }
                    break;
                default:
                    break;
            }
        }
        return false;
    }
}

inline bool members_type_require(MembersContainer& container, bool(*requirement)(BaseType*)) {
    return variables_type_require(container, requirement, ASTNode::isVariantDecl(container.kind()));
}

inline bool one_member_type_requires(MembersContainer& container, bool(*requirement)(BaseType*)) {
    return variables_type_require(container, requirement, ASTNode::isVariantDecl(container.kind()));
}

inline bool all_members_type_require(MembersContainer& container, bool(*requirement)(BaseType*, Value*)) {
    return all_variables_type_require(container, requirement, ASTNode::isVariantDecl(container.kind()));
}

bool MembersContainer::all_members_def_constructible() {
    return all_members_type_require(*this, [](BaseType* type, Value* defValue)-> bool {
        const auto container = type->get_master_members_container();
        if(container) {
            return container->default_constructor_func() != nullptr;
        } else {
            // non container value must have default value
            // for constructor to be generated
            return defValue != nullptr;
        }
    });
}

void MembersContainer::generate_automatic_functions(ASTAllocator& allocator, ASTDiagnoser& diagnoser, ASTNode* returnNode) {
    if(automatic_functions_generated) return;
    automatic_functions_generated = true;
    for(const auto var : variables()) {
        auto type = var->known_type();
        if(!type) continue;
        auto resolved = type->canonical();
        MembersContainer* member_container = nullptr;
        if(resolved->kind() == BaseTypeKind::CapturingFunction) {
            member_container = resolved->as_capturing_func_type_unsafe()->instance_type->get_members_container();
        } else if(resolved->kind() == BaseTypeKind::Array) {
            auto elem_type = resolved->as_array_type_unsafe()->elem_type;
            member_container = elem_type->get_members_container();
        } else {
            member_container = resolved->get_members_container();
        }
        if(member_container && !member_container->has_destructor()) {
            member_container->generate_automatic_functions(allocator, diagnoser, (ASTNode*) member_container);
        }
    }
    switch(kind()) {
        case ASTNodeKind::StructDecl:
            as_struct_def_unsafe()->generate_functions(allocator, diagnoser, returnNode);
            break;
        case ASTNodeKind::VariantDecl:
            as_variant_def_unsafe()->generate_functions(allocator, diagnoser, returnNode);
            break;
        default:
            break;
    }
}

namespace {

using GenericTypeBindings = std::vector<std::pair<GenericTypeParameter*, BaseType*>>;

bool type_may_require_destructor(BaseType* type,
                                 const GenericTypeBindings& bindings,
                                 unsigned depth);

bool generic_type_may_require_destructor(GenericType* generic,
                                         const GenericTypeBindings& bindings,
                                         unsigned depth) {
    if (generic == nullptr || depth > 32) return false;
    ASTNode* linked = generic->referenced ? generic->referenced->linked : nullptr;
    // A concrete instantiation that already has a destructor (or a generic
    // master with a user destructor, e.g. `Box<T>`) always needs drop glue.
    MembersContainer* master = linked ? linked->get_master_members_container() : nullptr;
    if (master == nullptr) return false;
    if (master->no_drop) return false;
    if (master->destructor_func() != nullptr) return true;
    // Find the generic parameter list that the arguments bind to.
    const std::vector<GenericTypeParameter*>* params = nullptr;
    if (linked != nullptr) {
        switch (linked->kind()) {
            case ASTNodeKind::GenericStructDecl:
                params = &linked->as_gen_struct_def_unsafe()->generic_params;
                break;
            case ASTNodeKind::GenericVariantDecl:
                params = &linked->as_gen_variant_decl_unsafe()->generic_params;
                break;
            case ASTNodeKind::GenericUnionDecl:
                params = &linked->as_gen_union_decl_unsafe()->generic_params;
                break;
            case ASTNodeKind::GenericInterfaceDecl:
                params = &linked->as_gen_interface_decl_unsafe()->generic_params;
                break;
            case ASTNodeKind::GenericTypeDecl:
                params = &linked->as_gen_type_decl_unsafe()->generic_params;
                break;
            default:
                break;
        }
    }
    if (params == nullptr && master->generic_parent != nullptr) {
        params = &master->generic_parent->generic_params;
    }
    if (params == nullptr) return false;
    GenericTypeBindings local = bindings;
    const size_t count = params->size();
    for (size_t i = 0; i < count; ++i) {
        BaseType* arg = i < generic->types.size()
                              ? const_cast<BaseType*>(generic->types[i].getType())
                              : nullptr;
        if (arg == nullptr && (*params)[i] != nullptr) {
            arg = const_cast<BaseType*>((*params)[i]->def_type.getType());
        }
        if (arg != nullptr) local.emplace_back((*params)[i], arg);
    }
    // A generic type owns a member if substituting the arguments makes that
    // member require destruction (e.g. `Option<Box<Node>>` owns `Node`).
    for (auto& inh : master->inherited) {
        if (type_may_require_destructor(inh.type, local, depth + 1)) return true;
    }
    if (master->kind() == ASTNodeKind::VariantDecl) {
        for (auto* var : master->variables()) {
            if (var == nullptr) continue;
            auto* member = var->as_variant_member_unsafe();
            if (member == nullptr) continue;
            for (auto& value : member->values) {
                if (value.second != nullptr &&
                    type_may_require_destructor(value.second->type, local, depth + 1)) {
                    return true;
                }
            }
        }
        return false;
    }
    for (auto* var : master->variables()) {
        if (var == nullptr) continue;
        if (type_may_require_destructor(var->known_type(), local, depth + 1)) return true;
    }
    return false;
}

bool type_may_require_destructor(BaseType* type,
                                 const GenericTypeBindings& bindings,
                                 unsigned depth) {
    if (type == nullptr || depth > 32) return false;
    switch (type->kind()) {
        case BaseTypeKind::Pointer:
        case BaseTypeKind::Reference:
            // borrowing / raw pointers do not own their pointee
            return false;
        case BaseTypeKind::Array: {
            BaseType* elem = const_cast<BaseType*>(
                type->as_array_type_unsafe()->elem_type.getType());
            return type_may_require_destructor(elem, bindings, depth + 1);
        }
        case BaseTypeKind::CapturingFunction: {
            BaseType* inst = const_cast<BaseType*>(
                type->as_capturing_func_type_unsafe()->instance_type.getType());
            return type_may_require_destructor(inst, bindings, depth + 1);
        }
        case BaseTypeKind::Generic:
            return generic_type_may_require_destructor(
                type->as_generic_type_unsafe(), bindings, depth + 1);
        case BaseTypeKind::Linked: {
            ASTNode* linked = type->as_linked_type_unsafe()->linked;
            if (linked != nullptr && linked->kind() == ASTNodeKind::GenericTypeParam) {
                auto* param = linked->as_generic_type_param_unsafe();
                for (auto it = bindings.rbegin(); it != bindings.rend(); ++it) {
                    if (it->first == param) {
                        return type_may_require_destructor(it->second, bindings, depth + 1);
                    }
                }
                BaseType* active = param->known_type();
                if (active != nullptr && active != type) {
                    return type_may_require_destructor(active, bindings, depth + 1);
                }
                return false;
            }
            if (linked != nullptr && linked->kind() == ASTNodeKind::TypealiasStmt) {
                return type_may_require_destructor(
                    linked->as_typealias_unsafe()->actual_type, bindings, depth + 1);
            }
            return type->requires_destructor();
        }
        default:
            return type->requires_destructor();
    }
}

} // namespace

bool MembersContainer::any_member_has_destructor() {
    // Inspect the raw member types rather than their canonicalized form:
    // canonicalizing a generic instance (`Option<Box<Node>>`) strips its
    // arguments and hides whether a concrete instantiation owns a destructible
    // value. That made generated drop glue miss recursive types wrapped in a
    // generic (`Option<Box<Node>>`) and leak every node.
    GenericTypeBindings empty;
    for (const auto& inh : inherited) {
        if (type_may_require_destructor(inh.type, empty, 0)) return true;
    }
    if (kind() == ASTNodeKind::VariantDecl) {
        for (auto* var : variables()) {
            if (var == nullptr) continue;
            auto* member = var->as_variant_member_unsafe();
            if (member == nullptr) continue;
            for (auto& value : member->values) {
                if (value.second != nullptr &&
                    type_may_require_destructor(value.second->type, empty, 0)) {
                    return true;
                }
            }
        }
        return false;
    }
    for (auto* var : variables()) {
        if (var == nullptr) continue;
        switch (var->kind()) {
            case ASTNodeKind::StructMember:
                if (type_may_require_destructor(var->as_struct_member_unsafe()->type,
                                                empty, 0)) {
                    return true;
                }
                break;
            case ASTNodeKind::UnnamedStruct:
            case ASTNodeKind::UnnamedUnion: {
                VariablesContainerBase* nested =
                    var->kind() == ASTNodeKind::UnnamedStruct
                        ? static_cast<VariablesContainerBase*>(
                              var->as_unnamed_struct_unsafe())
                        : static_cast<VariablesContainerBase*>(
                              var->as_unnamed_union_unsafe());
                for (auto* member : nested->variables()) {
                    if (member != nullptr && member->kind() == ASTNodeKind::StructMember &&
                        type_may_require_destructor(member->as_struct_member_unsafe()->type,
                                                    empty, 0)) {
                        return true;
                    }
                }
                break;
            }
            default:
                if (type_may_require_destructor(var->known_type(), empty, 0)) {
                    return true;
                }
                break;
        }
    }
    return false;
}

void MembersContainer::insert_func(FunctionDeclaration* decl) {
    evaluated_container.emplace_back(decl);
    indexes[decl->name_view()] = decl;
}

void MembersContainer::insert_func(GenericFuncDecl* decl) {
    evaluated_container.emplace_back(decl);
    indexes[decl->master_impl->name_view()] = decl;
}

FunctionDeclaration* MembersContainer::create_def_constructor(ASTAllocator& allocator, const chem::string_view& parent_name, ASTNode* returnNode) {
    const auto loc = encoded_location();
    const auto returnType = new (allocator.allocate<LinkedType>()) LinkedType(returnNode);
    const auto decl = new (allocator.allocate<FunctionDeclaration>()) FunctionDeclaration("make", {returnType, loc}, false, this, loc);
    decl->body.emplace(Scope{nullptr, loc});
    decl->set_is_generated_fn(true);
    decl->set_constructor_fn(true);
    insert_func(decl);
    return decl;
}

FunctionDeclaration* MembersContainer::create_destructor(ASTAllocator& allocator, ASTNode* returnNode, bool is_extern) {
    const auto loc = encoded_location();
    const auto returnType = TypeLoc(new (allocator.allocate<VoidType>()) VoidType(), loc);
    const auto decl = new (allocator.allocate<FunctionDeclaration>()) FunctionDeclaration("delete", returnType, false, this, loc);
    decl->params.emplace_back(new (allocator.allocate<FunctionParam>()) FunctionParam("self", { new (allocator.allocate<PointerType>()) PointerType(new (allocator.allocate<LinkedType>()) LinkedType(returnNode), true), loc }, 0, nullptr, true, decl, loc));
    decl->set_is_generated_fn(true);
    decl->set_delete_fn(true);
    insert_func(decl);
    if(is_extern == false) {
        decl->body.emplace(Scope{nullptr, loc});
    }
    return decl;
}

FunctionDeclaration* MembersContainer::create_def_constructor_checking(ASTAllocator& allocator, ASTDiagnoser& diagnoser, const chem::string_view& container_name, ASTNode* returnNode) {
    auto delFunc = direct_child_function("make");
    if(delFunc) {
        diagnoser.warn("default constructor is created by name 'make', a function by name 'make' already exists, please create a manual constructor to avoid this", (AnnotableNode*) delFunc);
        return nullptr;
    }
    return create_def_constructor(allocator, container_name, returnNode);
}

FunctionDeclaration* MembersContainer::create_def_destructor(ASTAllocator& allocator, ASTDiagnoser& diagnoser, ASTNode* returnNode, bool is_extern) {
    auto delFunc = direct_child_function("delete");
    if(delFunc) {
        diagnoser.warn("default destructor is created by name 'delete', a function by name 'delete' already exists, please create a manual destructor to avoid this", (AnnotableNode*) delFunc);
        return nullptr;
    }
    return create_destructor(allocator, returnNode, is_extern);
}

bool MembersContainer::extends_node(ASTNode* other) {
    if(inherited.empty()) {
        return false;
    }
    const auto otherKind = other->kind();
    if (otherKind == ASTNodeKind::StructDecl) {
        const auto inherited_node = inherited.front().type->get_direct_linked_node();
        if(!inherited_node) return false;
        if(inherited_node == other) {
            return true;
        } else {
            const auto container = inherited_node->get_members_container();
            return container && container->extends_node(other);
        }
    } else if(otherKind == ASTNodeKind::InterfaceDecl) {
        for(auto& inh : inherited) {
            const auto inherited_node = inh.type->get_direct_linked_node();
            if(!inherited_node) {
                continue;
            }
            if(inherited_node == other) {
                return true;
            }
            const auto container = inherited_node->get_members_container();
            if(container && container->extends_node(other)) {
                return true;
            }
        }
    }
    return false;
}

std::pair<BaseType*, long> VariablesContainer::variable_type_w_index(const chem::string_view& varName, bool check_inherited_names) {
    long parents_size = 0;
    for(auto& inherits : inherited) {
        const auto struct_def = inherits.type->linked_node()->as_struct_def();
        if(struct_def) {
            if(check_inherited_names && struct_def->name_view() == varName) {
                // user wants the struct
                return { inherits.type, parents_size };
            }
            parents_size += 1;
        }
    }
    auto found = indexes.find(varName);
    if(found == indexes.end()) {
        return { nullptr, -1 };
    } else {
        const auto mem_index = direct_mem_index(found->second->as_base_def_member_unsafe());
        if(mem_index == -1) {
            // must not be a direct child
            return { nullptr, - 1 };
        }
        return { found->second->known_type(), mem_index + parents_size };
    }
}

long VariablesContainerBase::direct_mem_index(BaseDefMember* member) {
    // calculating index of child by looping over direct variables
    long i = 0;
    for(const auto var : variables()) {
        if(var == member) {
            return i;
        }
        i++;
    }
    return -1;
}

long VariablesContainer::direct_child_index(const chem::string_view& varName) {
    const auto c = direct_child(varName);
    if(c == nullptr) return -1;
    return direct_mem_index(c->as_base_def_member_unsafe());
}

bool VariablesContainer::does_override(InterfaceDefinition* interface) {
    for(auto& inherits : inherited) {
        const auto container = inherits.type->get_members_container();
        if(container == interface || container->does_override(interface)) {
            return true;
        }
    }
    return false;
}

void VariablesContainer::adopt(MembersContainer* definition) {
    for(auto& inherits : definition->inherited) {
        // adopt inherited container
        const auto container = inherits.type->get_members_container();
        if(container) adopt(container);
    }
    for(const auto node : definition->evaluated_nodes()) {
        switch(node->kind()) {
            case ASTNodeKind::FunctionDecl:
                // will not overwrite any existing function with same name
                indexes.try_emplace(node->as_function_unsafe()->name_view(), node);
                break;
            case ASTNodeKind::GenericFuncDecl:
                // will not overwrite any existing function with same name
                indexes.try_emplace(node->as_gen_func_decl_unsafe()->master_impl->name_view(), node);
                break;
            default:
                break;
        }
    }
}

void VariablesContainer::adopt(ExtendableMembersContainerNode* definition) {
    adopt(definition->as_members_container_unsafe());
}

bool VariablesContainer::build_path_to_child(std::vector<int>& path, const chem::string_view& child_name) {
    const auto child_ind = direct_child_index(child_name);
    if(child_ind != -1) {
        path.emplace_back(child_ind);
        return true;
    }
    auto inherit_index = 0;
    for(auto& inherits : inherited) {
        const auto linked_struct = inherits.type->get_direct_linked_struct();
        if(linked_struct) {
            const auto curr_size = path.size();
            path.emplace_back(inherit_index);
            auto found = linked_struct->build_path_to_child(path, child_name);
            if(found) {
                return true;
            } else if(curr_size != path.size()){
                path.erase(path.begin() + ((long long) curr_size), path.end());
            }
        }
        inherit_index++;
    }
    return false;
}

void VariablesContainerBase::take_variables_from_parsed_nodes(SymbolResolver& linker, ASTDiagnoser& diagnoser, std::vector<ASTNode*>& from_nodes) {
    for(const auto node : from_nodes) {
        switch(node->kind()) {
            case ASTNodeKind::StructMember:
            case ASTNodeKind::UnnamedStruct:
            case ASTNodeKind::UnnamedUnion:
            case ASTNodeKind::VariantMember:{
                const auto member = node->as_base_def_member_unsafe();
                if(!insert_variable(member)) {
                    diagnoser.error(member) << "couldn't insert because a member with name '" << member->name << "' already exists";
                }
                break;
            }
            case ASTNodeKind::IfStmt: {
                const auto stmt = node->as_if_stmt_unsafe();
                stmt->link_conditions(linker);
                const auto scope = stmt->get_evaluated_scope_by_linking(linker);
                if(scope) {
                    take_variables_from_parsed_nodes(linker, diagnoser, scope->nodes);
                }
                break;
            }
            default:
                break;
        }
    }
}

chem::string_view InheritedType::ref_type_name() {
    if(type->kind() == BaseTypeKind::Generic) {
        return ((GenericType*) type.getType())->referenced->linked_name();
    } else if(type->kind() == BaseTypeKind::Linked) {
        return ((LinkedType*) type.getType())->linked_name();
    }
#ifdef DEBUG
    CHEM_THROW_RUNTIME("unable to retrieve referenced type name from type");
#else
    std::cerr << "unable to retrieve referenced type name from type " + type->representation() << std::endl;
#endif
    return "";
}

InheritedType InheritedType::copy(ASTAllocator& allocator) const {
    return InheritedType(type.copy(allocator), specifier);
}