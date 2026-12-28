// Copyright (c) Chemical Language Foundation 2025.

#include "core/source/SourceLocation.h"
#include "ast/base/ast_fwd.h"
#include "compiler/lab/BackendContext.h"
#include "ast/statements/Assignment.h"
#include "ast/statements/UsingStmt.h"
#include "ast/statements/Export.h"
#include "ast/statements/InlineAsmStmt.h"
#include "ast/statements/Break.h"
#include "ast/statements/DestructStmt.h"
#include "ast/statements/DeallocStmt.h"
#include "ast/statements/ProvideStmt.h"
#include "ast/statements/AccessChainNode.h"
#include "ast/statements/Unreachable.h"
#include "ast/statements/Return.h"
#include "ast/statements/SwitchStatement.h"
#include "ast/statements/UnresolvedDecl.h"
#include "ast/statements/Typealias.h"
#include "ast/structures/DoWhileLoop.h"
#include "ast/structures/ComptimeBlock.h"
#include "ast/structures/EnumDeclaration.h"
#include "ast/structures/EnumMember.h"
#include "ast/structures/FunctionParam.h"
#include "ast/structures/FunctionDeclaration.h"
#include "ast/structures/ForLoop.h"
#include "ast/structures/CapturedVariable.h"
#include "ast/structures/GenericFuncDecl.h"
#include "ast/structures/GenericImplDecl.h"
#include "ast/structures/GenericInterfaceDecl.h"
#include "ast/structures/GenericStructDecl.h"
#include "ast/structures/GenericUnionDecl.h"
#include "ast/structures/GenericVariantDecl.h"
#include "ast/structures/Namespace.h"
#include "ast/structures/If.h"
#include "ast/structures/LoopBlock.h"
#include "ast/structures/WhileLoop.h"
#include "ast/structures/UnsafeBlock.h"
#include "ast/structures/VariantDefinition.h"
#include "ast/structures/VariantMember.h"
#include "ast/structures/ImplDefinition.h"
#include "compiler/generics/InstantiationsContainer.h"
#include "ast/values/VariantCase.h"
#include "ast/values/VariantCaseVariable.h"
#include "ast/structures/VariantMemberParam.h"
#include "ast/structures/TryCatch.h"
#include "ast/values/ValueNode.h"
#include "ast/values/ArrayValue.h"
#include "ast/values/FunctionCall.h"
#include "ast/types/ArrayType.h"
#include "ast/types/GenericType.h"
#include "ast/base/ExtendableMembersContainerNode.h"
#include "ast/types/PointerType.h"
#include "ast/types/ReferenceType.h"
#include "ast/base/TypeBuilder.h"
#include "ast/types/VoidType.h"
#include "ast/types/FunctionType.h"
#include "ast/types/CapturingFunctionType.h"
#include "ast/structures/StructDefinition.h"
#include "ast/structures/StructMember.h"
#include "ast/types/MaybeRuntimeType.h"
#include "ast/types/RuntimeType.h"
#include "ast/values/NullValue.h"
#include "ast/values/UnsafeValue.h"
#include "ast/values/AwaitExpression.h"
#include "ast/values/GenericInstIdentifier.h"
#include "ast/values/StringValue.h"
#include "ast/values/IfValue.h"
#include "ast/types/LinkedValueType.h"
#include "compiler/symres/SymbolResolver.h"
#include "ast/utils/ASTUtils.h"
#include "SymResLinkBody.h"

#include <iostream>
#include <vector>
#include <unordered_map>
#include <map>
#include <set>
#include <unordered_set>

#include "SymResLinkBodyAPI.h"
#include "compiler/cbi/model/CompilerBinder.h"
#include "ast/utils/GenericUtils.h"
#include "NodeSymbolDeclarer.h"
#include "rang.hpp"
#include "ast/base/ChildResolution.h"
#include "preprocess/visitors/RecursiveVisitor.h"

void sym_res_link_body(SymbolResolver& resolver, Scope* scope) {
    SymResLinkBody linker(resolver);
    linker.VisitScope(scope);
}

void visit_namespace_start(SymResLinkBody& visitor, Namespace* node) {
    visitor.table.scope_start();
    if(node->root) {
        node->root->declare_extended_in_table(visitor.table);
    } else {
        node->declare_extended_in_table(visitor.table);
        SymbolTableShadowDeclarer declarer(visitor.table);
        for(const auto child : node->nodes) {
            declare_node(declarer, child, AccessSpecifier::Private);
        }
    }
}

void visit_non_generic_decl_only(SymResLinkBody& visitor, ASTNode* node) {
    switch (node->kind()) {
        case ASTNodeKind::GenericFuncDecl:
        case ASTNodeKind::GenericTypeDecl:
        case ASTNodeKind::GenericStructDecl:
        case ASTNodeKind::GenericUnionDecl:
        case ASTNodeKind::GenericVariantDecl:
        case ASTNodeKind::GenericInterfaceDecl:
        case ASTNodeKind::GenericImplDecl:
            return;
        case ASTNodeKind::NamespaceDecl: {
            const auto ns = node->as_namespace_unsafe();
            visit_namespace_start(visitor, ns);
            for (const auto child : ns->nodes) {
                visit_non_generic_decl_only(visitor, child);
            }
            visitor.table.scope_end();
            return;
        }
        case ASTNodeKind::IfStmt: {
            const auto stmt = node->as_if_stmt_unsafe();
            if (node->is_top_level()) {
                // must not re-evaluate comptime top level if statement
                // it is evaluated in declare top level
                if (stmt->computed_scope.has_value()) {
                    const auto scope = stmt->computed_scope.value();
                    if (scope) {
                        for (const auto child : scope->nodes) {
                            visit_non_generic_decl_only(visitor, child);
                        }
                    }
                }
                return;
            }
            return;
        }
        default:
            visitor.visit(node);
            return;
    }
}

void visit_generic_decl_only(SymResLinkBody& visitor, ASTNode* node) {
    switch (node->kind()) {
        case ASTNodeKind::GenericFuncDecl:
        case ASTNodeKind::GenericTypeDecl:
        case ASTNodeKind::GenericStructDecl:
        case ASTNodeKind::GenericUnionDecl:
        case ASTNodeKind::GenericVariantDecl:
        case ASTNodeKind::GenericInterfaceDecl:
        case ASTNodeKind::GenericImplDecl:
            visitor.visit(node);
            return;
        case ASTNodeKind::UsingStmt:
            // `using` imports apply to the generic bodies in this file too: this
            // pass links those bodies before the full body pass, so the imports
            // must be declared here as well (otherwise an unqualified name the
            // file imports is unresolved inside every generic declaration).
            visitor.visit(node);
            return;
        case ASTNodeKind::NamespaceDecl: {
            const auto ns = node->as_namespace_unsafe();
            visit_namespace_start(visitor, ns);
            for (const auto child : ns->nodes) {
                visit_generic_decl_only(visitor, child);
            }
            visitor.table.scope_end();
            return;
        }
        case ASTNodeKind::IfStmt: {
            const auto stmt = node->as_if_stmt_unsafe();
            if (node->is_top_level()) {
                // must not re-evaluate comptime top level if statement
                // it is evaluated in declare top level
                if (stmt->computed_scope.has_value()) {
                    const auto scope = stmt->computed_scope.value();
                    if (scope) {
                        for (const auto child : scope->nodes) {
                            visit_generic_decl_only(visitor, child);
                        }
                    }
                }
                return;
            }
            return;
        }
        default:
            return;
    }
}

SymResLinkBodyResult sym_res_link_body_pass(SymbolResolver& resolver, Scope* scope, const SymbolRange& range) {
    SymResLinkBody visitor(resolver);
    resolver.enable_file_symbols(visitor.table, range);
    for (const auto node : scope->nodes) {
        visit_non_generic_decl_only(visitor, node);
    }
    return SymResLinkBodyResult {
        .has_errors = visitor.diagnoser.has_errors(),
        .diagnostics = std::move(visitor.diagnoser.diagnostics)
    };
}

SymResLinkBodyResult sym_res_link_body_generic_decls_pass(SymbolResolver& resolver, Scope* scope, const SymbolRange& range) {
    SymResLinkBody visitor(resolver);
    resolver.enable_file_symbols(visitor.table, range);
    for (const auto node : scope->nodes) {
        visit_generic_decl_only(visitor, node);
    }
    return SymResLinkBodyResult {
        .has_errors = visitor.diagnoser.has_errors(),
        .diagnostics = std::move(visitor.diagnoser.diagnostics)
    };
}

void SymResLinkBody::declare_local_var(const chem::string_view &name, ASTNode *node) {
#ifdef DEBUG
    if(name.empty()) {
        std::cerr << rang::fg::red << "empty symbol being declared" << rang::fg::reset << std::endl;
        return;
    }
#endif
    const auto previous = table.declare_no_shadow_sym(name, node);
    if(previous) {
        if(in_lambda_scope && previous->index < lambda_scope_start) {
            // previous symbol outside lambda scope, allow shadowing
            table.declare(name, node);
            return;
        }
        if(previous->activeNode->is_member_or_top_level()) {
            // previous symbol is a top level symbol or a member (function or struct/variant member), allow shadowing
            table.declare(name, node);
            return;
        }
        // error out, symbol now allowed to be shadowed
        diagnoser.error(node) << "symbol with name '" << name << "' already exists";
        diagnoser.warn(previous->activeNode) << "symbol has a conflict";
        // shadow the symbol, why shadow ? so errors consider user's intention to shadow
        table.declare(name, node);
    }
}

void SymResLinkBody::declare_no_shadow(const chem::string_view& name, ASTNode* node) {
#ifdef DEBUG
    if(name.empty()) {
        std::cerr << rang::fg::red << "empty symbol being declared" << rang::fg::reset << std::endl;
        return;
    }
#endif
    const auto previous = table.declare_no_shadow(name, node);
    if(previous) {
        diagnoser.error(node) << "symbol with name '" << name << "' already exists";
        diagnoser.warn(previous) << "symbol has a conflict";
        // shadow the symbol
        table.declare(name, node);
    }
}

BaseType* SymResLinkBody::getErroredType() {
    return getTypeBuilder().getVoidType();
}

/**
 * when nodes are to be declared and used sequentially, so node can be referenced
 * after it is declared, this method should be called
 * for example, this code, i should be declared first then incremented
 * var i = 0;
 * i++; <--- i is declared above (if it's below it shouldn't be referencable)
 */
void link_seq(SymResLinkBody& visitor, Scope& scope) {
    auto& nodes = scope.nodes;
    if(nodes.empty()) return;
    visitor.VisitScope(&scope);
}

// collects the names of every field of a container, including the ones it inherits from
static void collect_container_field_names(MembersContainer* container, std::vector<chem::string_view>& names, std::unordered_set<MembersContainer*>& visited) {
    if(!visited.insert(container).second) {
        return;
    }
    for(const auto var : container->variables()) {
        names.emplace_back(var->name);
    }
    for(auto& inherits : container->inherited) {
        const auto def = inherits.type->get_members_container();
        if(def) {
            collect_container_field_names(def, names, visited);
        }
    }
}

// a field declared by a container must not reuse the name of a field inherited from one of
// its base types. Both fields would still need their own initializer, so the struct value
// (and the generated C struct) would end up with a duplicate / ambiguous member
static void reject_inherited_field_collisions(ASTDiagnoser& diagnoser, MembersContainer* container) {
    if(container->inherited.empty()) {
        return;
    }
    std::vector<chem::string_view> inherited_names;
    std::unordered_set<MembersContainer*> visited;
    for(auto& inherits : container->inherited) {
        const auto def = inherits.type->get_members_container();
        if(def) {
            collect_container_field_names(def, inherited_names, visited);
        }
    }
    if(inherited_names.empty()) {
        return;
    }
    for(const auto var : container->variables()) {
        if(var->name.empty()) {
            continue;
        }
        for(const auto& inherited_name : inherited_names) {
            if(var->name == inherited_name) {
                diagnoser.error(var) << "member '" << var->name << "' already exists in an inherited type";
                break;
            }
        }
    }
}

void declare_inherited_container_members(MembersContainer* container, SymbolTable& table, ASTDiagnoser& diagnoser) {
    for(const auto var : container->variables()) {
        table.declare(var->name, var);
    }
    for (const auto func: container->evaluated_nodes()) {
        switch(func->kind()) {
            case ASTNodeKind::FunctionDecl:
                table.declare(func->as_function_unsafe()->name_view(), func);
                break;
            case ASTNodeKind::GenericFuncDecl:
                table.declare(func->as_gen_func_decl_unsafe()->name_view(), func);
                break;
            default:
                break;
        }
    }
    for(auto& inherits : container->inherited) {
        const auto def = inherits.type->get_members_container();
        if(def) {
            if(def == container) {
                diagnoser.error(inherits.type.encoded_location()) << "recursion in inheritance is not allowed";
                continue;
            }
            declare_inherited_container_members(def, table, diagnoser);
        }
    }
}

void redeclare_inherited_container_members(MembersContainer* container, SymbolTable& table, ASTDiagnoser& diagnoser) {
    for(auto& inherits : container->inherited) {
        const auto def = inherits.type->get_members_container();
        if(def) {
            declare_inherited_container_members(def, table, diagnoser);
        }
    }
}

void redeclare_variables_and_functions(MembersContainer* container, SymbolTable& table) {
    for (const auto var: container->variables()) {
        table.declare(var->name, var);
    }
    for(const auto func : container->evaluated_nodes()) {
        switch(func->kind()) {
            case ASTNodeKind::FunctionDecl:
                table.declare(func->as_function_unsafe()->name_view(), func);
                break;
            case ASTNodeKind::GenericFuncDecl:
                table.declare(func->as_gen_func_decl_unsafe()->name_view(), func);
                break;
            default:
                break;
        }
    }
}

void declare_parsed_nodes(SymResLinkBody& visitor, std::vector<ASTNode*>& nodes) {
    if (nodes.empty()) return;
    for(const auto node : nodes) {
        switch(node->kind()) {
            case ASTNodeKind::IfStmt: {
                const auto stmt = node->as_if_stmt_unsafe();
                const auto scope = stmt->get_evaluated_scope_by_linking(visitor.getResolver());
                if(scope) {
                    declare_parsed_nodes(visitor, scope->nodes);
                }
                break;
            }
            default:
                break;
        }
    }
}

void declare_parsed_nodes(SymResLinkBody& visitor, VariablesContainerBase* container) {
    declare_parsed_nodes(visitor, container->get_parsed_nodes_container());
}

void SymResLinkBody::LinkMembersContainerNoScope(MembersContainer* container) {
    auto& inherited = container->inherited;
    for(auto& inherits : inherited) {
        const auto def = inherits.type->get_members_container();
        if(def) {
            declare_inherited_container_members(def, table, diagnoser);
        }
    }
    reject_inherited_field_collisions(diagnoser, container);
    // this will only declare aliases
    declare_parsed_nodes(*this, container);
    // declare all the variables manually
    for (const auto var : container->variables()) {
        if(var->name.empty()) {
#ifdef DEBUG
            switch(var->kind()) {
                case ASTNodeKind::UnnamedStruct:
                case ASTNodeKind::UnnamedUnion:
                    break;
                default:
                    CHEM_THROW_RUNTIME("why does this variable has empty name");
            }
#endif
            continue;
        } else {
            table.declare(var->name, var);
        }
    }
    SymbolTableShadowDeclarer declarer(table);
    // declare all the functions
    for(auto& func : container->evaluated_nodes()) {
        declare_node(declarer, func, AccessSpecifier::Private);
    }
    for (const auto func: container->evaluated_nodes()) {
        visit(func);
    }
}

void link_assignable(SymResLinkBody& symRes, Value* lhs, BaseType* expected_type) {
    switch(lhs->kind()) {
        case ValueKind::Identifier: {
            const auto prev = symRes.expected_type;
            symRes.expected_type = expected_type;
            symRes.VisitVariableIdentifier(lhs->as_identifier_unsafe(), false);
            symRes.expected_type = prev;
            break;
        }
        case ValueKind::AccessChain: {
            const auto prev = symRes.expected_type;
            symRes.expected_type = expected_type;
            symRes.VisitAccessChain(lhs->as_access_chain_unsafe(), true, true);
            symRes.expected_type = prev;
            break;
        }
        default:
            symRes.visit(lhs, expected_type);
    }
}

inline void link_val(SymResLinkBody &symRes, Value* value, BaseType* expected_type, bool assign) {
    if(assign && value->kind() == ValueKind::Identifier) {
        const auto id = value->as_identifier_unsafe();
        const auto prev = symRes.expected_type;
        symRes.expected_type = expected_type;
        symRes.VisitVariableIdentifier(id, false);
        symRes.expected_type = prev;
    } else {
        symRes.visit(value, expected_type);
    }
}

void SymResLinkBody::check_unsafe_member_access(ASTNode* linked, Value* at, bool is_write) {
    if (!safe_context || linked == nullptr) return;
    bool is_volatile = false;
    if (linked->kind() == ASTNodeKind::StructMember) {
        is_volatile = linked->as_struct_member_unsafe()->is_volatile();
    } else if (linked->kind() == ASTNodeKind::VarInitStmt) {
        is_volatile = linked->as_var_init_unsafe()->is_volatile();
    }
    if (is_volatile) {
        diagnoser.error(at).with_code("SAFE-VALID-006")
            << "access to a @volatile value requires an explicit unsafe boundary "
               "(@volatile is not atomic)";
        return;
    }
    // A top-level `var` is process-wide mutable storage: an unsynchronized
    // read or write is a data race and a safe-code soundness hole. Thread-local
    // globals and compile-time declarations do not have that hazard. Immutable
    // globals are checked separately for `Sync` at their declaration.
    if (linked->kind() == ASTNodeKind::VarInitStmt) {
        auto* global = linked->as_var_init_unsafe();
        if (global->is_top_level() && global->is_extern() && !comptime_context) {
            diagnoser.error(at).with_code("SAFE-GLOBAL-001")
                << "access to an extern global requires an unsafe boundary";
            return;
        }
        if (global->is_top_level() && !global->is_comptime() &&
            !global->is_const() && !global->is_thread_local() && !comptime_context) {
            diagnoser.error(at).with_code("SAFE-GLOBAL-001")
                << "access to a mutable global requires an unsafe boundary or "
                   "thread-local/synchronized storage";
            return;
        }
    }
    // A named union's active member is not tracked. Reading any field can
    // reinterpret the storage as a different type, so the union author/caller
    // must take the explicit unsafe boundary.
    if (linked->kind() == ASTNodeKind::StructMember) {
        ASTNode* parent = linked->parent();
        if (!is_write && parent != nullptr &&
            (parent->kind() == ASTNodeKind::UnionDecl ||
             parent->kind() == ASTNodeKind::GenericUnionDecl)) {
            diagnoser.error(at).with_code("SAFE-VALID-007")
                << "reading a union field requires an explicit unsafe boundary; "
                   "the active union member is not tracked";
            return;
        }
    }
    // A public anonymous union has the same hazard. Private/internal anonymous
    // unions are already inaccessible outside their type/module.
    if (linked->kind() == ASTNodeKind::UnnamedUnion) {
        if (!is_write && linked->as_unnamed_union_unsafe()->specifier == AccessSpecifier::Public) {
            diagnoser.error(at).with_code("SAFE-VALID-007")
                << "reading a public anonymous union field requires an explicit "
                   "unsafe boundary";
        }
    }
}

void SymResLinkBody::check_raw_pointer_access(Value* operand, Value* at, const char* action) {
    if (!safe_context || operand == nullptr || at == nullptr) return;
    BaseType* type = operand->getType();
    if (type == nullptr) return;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr || canonical->kind() != BaseTypeKind::Pointer) return;
    diagnoser.error(at).with_code("SAFE-UNSAFE-001") << action;
}

bool find_link_in_parent(VariableIdentifier* id, Value* parent, SymResLinkBody& visitor) {
    auto& value = id->value;
    auto child = provide_child(visitor.getChildResolver(), parent, value, nullptr);
    if(!child) {
        // The method may be supplied by a dormant generic implementation for a
        // concrete generic target (e.g. `impl<T> Serializer for vector<T>`).
        // Demand instantiate it once, then retry the ordinary lookup.
        if(instantiate_generic_impls_for(
            visitor.generic_instantiator, parent, nullptr, value, id->encoded_location()
        )) {
            child = provide_child(visitor.getChildResolver(), parent, value, nullptr);
        }
    }
    if(child) {
        id->linked = child;
        id->setType(child->known_type());
        id->process_linked(&visitor.diagnoser, visitor.current_func_type);
        return true;
    } else {
        id->linked = visitor.get_unresolved_decl();
        id->setType(id->linked->known_type());
        visitor.diagnoser.error(id) << "unresolved child '" << value << "' in parent '" << parent->representation() << "'";
        return false;
    }
}

// defined below; used while walking `Type<Args>.member` chains
static StructDefinition* specialize_generic_container_identifier(
    SymResLinkBody& visitor, GenericInstIdentifier* ref
);

void SymResLinkBody::VisitAccessChain(AccessChain* chain, bool check_validity, bool assignment) {
    // load the expected type beforehand
    const auto exp_type = expected_type;
    auto& values = chain->values;
    const auto first_val = values[0];

    link_val(*this, first_val, values.size() == 1 ? exp_type : nullptr, assignment);

    // auto prepend self identifier, if not present and linked with struct member, anon union or anon struct
    if(first_val->kind() == ValueKind::Identifier) {
        const auto linked = first_val->as_identifier_unsafe()->linked;
        const auto linked_kind = linked->kind();
        if(linked_kind == ASTNodeKind::StructMember || linked_kind == ASTNodeKind::UnnamedUnion || linked_kind == ASTNodeKind::UnnamedStruct) {
            auto self_param = current_func_type->get_self_param();
            if (!self_param) {
                //auto decl = current_func_type->as_function();
                //if (!decl || !decl->is_constructor_fn() && !decl->is_comptime()) {
                diagnoser.error(values[0]) << "unresolved identifier '" << values[0]->representation() << "', because function doesn't take a self argument";
                //}
            }
        }
    }

    if(values.size() == 1) {
        chain->setType(values[0]->getType());
        return;
    }

    const auto values_size = values.size();
    const auto last = values_size - 1;
    unsigned i = 1;
    while (i < values_size) {
        // `Type<Args>.member`: instantiate the container before resolving the
        // member so the lookup sees the concrete container's members.
        if (values[i - 1]->val_kind() == ValueKind::GenericInstIdentifier) {
            specialize_generic_container_identifier(
                *this, values[i - 1]->as_generic_inst_identifier_unsafe()
            );
        }
        const auto id = values[i]->as_identifier();
        if(id == nullptr) {
            break;
        }
        check_raw_pointer_access(
            values[i - 1], id,
            "accessing a field or method through a raw pointer requires an unsafe boundary"
        );
        if (find_link_in_parent(id, values[i - 1], *this)) {
            check_unsafe_member_access(id->linked, id, assignment);
        }
        i++;
    }

    // a chain may end in a bare generic function reference (ns::ident<int>): the
    // leaf wraps its identifier, and now that the identifier is linked we can
    // instantiate the generic function with the explicit arguments
    if(values[last]->kind() == ValueKind::GenericInstIdentifier) {
        link_generic_func_reference(values[last]->as_generic_inst_identifier_unsafe());
    }

    // the last item holds the type for this access chain
    chain->setType(values[last]->getType());

}

void SymResLinkBody::VisitGenericInstIdentifier(GenericInstIdentifier* ref) {
    // a generic function reference IS an identifier, so resolve it exactly like a
    // bare identifier would be resolved (this links it to the generic declaration)
    VisitVariableIdentifier(ref, true);
    // now instantiate the function with the explicit arguments and relink the
    // identifier to the concrete declaration
    link_generic_func_reference(ref);
}

void SymResLinkBody::link_generic_func_reference(GenericInstIdentifier* ref) {
    const auto linked = ref->linked;
    if(linked == nullptr || linked->kind() != ASTNodeKind::GenericFuncDecl) {
        // generic arguments on something that is not a generic function — leave it
        // to the type checker to report
        return;
    }
    auto& gen_decl = *linked->as_gen_func_decl_unsafe();
    // link the generic argument types (they are not linked anywhere else)
    for(auto& type : ref->generic_list) {
        visit(const_cast<BaseType*>(type.getType()), type.getLocation());
    }
    // inside a generic declaration the instantiation is deferred to the generic
    // instantiator, which visits the instantiated body (mirrors generic calls)
    const auto curr_func = current_func_type ? current_func_type->as_function() : nullptr;
    if(generic_context || (curr_func != nullptr && curr_func->generic_parent != nullptr)) {
        ref->setType(gen_decl.master_impl->known_type());
        return;
    }
    std::vector<TypeLoc> generic_args;
    if(!initialize_generic_args(diagnoser, generic_args, gen_decl.generic_params, ref->generic_list)) {
        return;
    }
    if(!check_inferred_generic_args(diagnoser, generic_args, gen_decl.generic_params, ref->encoded_location())) {
        return;
    }
    // canonicalize the generic arguments (matches GenericFuncDecl::instantiate_call)
    for(auto& type : generic_args) {
        if(type) {
            type = { type->canonical(), type.getLocation() };
        }
    }
    const auto concrete = gen_decl.register_generic_args(
        generic_instantiator,
        generic_args,
        ref->encoded_location(),
        InstantiationRequirement::SignatureFinalization
    );
    if(concrete == nullptr) {
        return;
    }
    ref->linked = concrete;
    ref->setType(concrete->known_type());
    ref->process_linked(&diagnoser, current_func_type);
}

void SymResLinkBody::VisitVariableIdentifier(VariableIdentifier* identifier, bool check_access) {
    auto& value = identifier->value;
    // CBI-generated identifiers may be pre-linked by the plugin (e.g. a resolved
    // variant member / generic decl / struct that is not name-resolvable in this
    // scope). honor the pre-set link instead of re-resolving by name; the parser
    // only pre-links identifiers under the LSP build, so this primarily affects
    // plugin-generated ASTs.
    if(identifier->linked != nullptr) {
        if(identifier->getType() == nullptr) {
            identifier->setType(identifier->linked->known_type());
        }
        check_unsafe_member_access(identifier->linked, identifier);
        identifier->process_linked(&diagnoser, current_func_type);
        return;
    }
    if(in_lambda_scope) {
        auto sym = tld_resolve_bucket(value);
        if(sym == nullptr || sym->activeNode == nullptr) {
            // since we couldn't find a linked declaration, we will
            // link this identifier with unresolved declaration
            identifier->linked = get_unresolved_decl();
            identifier->setType(identifier->linked->known_type());
            diagnoser.error(identifier) << "unresolved variable identifier '" << value << "' not found";
            return;
        }
        if(sym->index < lambda_scope_start && !sym->activeNode->isNonLocalDeclaration()) {
            switch (out_scope_res_behavior) {
                case OutScopeResBehavior::Error: {
                    // since the symbol is outside lambda scope
                    // we'll link this with unresolved declaration
                    identifier->linked = get_unresolved_decl();
                    identifier->setType(identifier->linked->known_type());
                    diagnoser.error(identifier) << "symbol '" << value << "' is outside of lambda scope";
                    break;
                }
            }
        } else {
            identifier->linked = sym->activeNode;
            identifier->setType(identifier->linked->known_type());
            check_unsafe_member_access(identifier->linked, identifier);
            identifier->process_linked(&diagnoser, current_func_type);
            return;
        }
    }
    const auto linked = tld_find(value);
    if(linked) {
        ASTNode* resolved = linked;
        // A generic function with only lifetime parameters has no type
        // arguments to infer. Using it as a value (`apply(read_gen, &x)`) still
        // needs a concrete declaration to emit; instantiate its single
        // higher-ranked shape now.
        if (linked->kind() == ASTNodeKind::GenericFuncDecl) {
            auto* gen = linked->as_gen_func_decl_unsafe();
            if (gen->generic_params.empty()) {
                std::vector<TypeLoc> generic_args;
                auto* concrete = gen->register_generic_args(
                    generic_instantiator,
                    generic_args,
                    identifier->encoded_location(),
                    InstantiationRequirement::SignatureFinalization
                );
                if (concrete != nullptr) resolved = concrete;
            }
        }
        identifier->linked = resolved;
        identifier->setType(resolved->known_type());
        check_unsafe_member_access(identifier->linked, identifier);
        identifier->process_linked(&diagnoser, current_func_type);
        return;
    } else {
        // since we couldn't find a linked declaration, we will
        // link this identifier with unresolved declaration
        identifier->linked = get_unresolved_decl();
        identifier->setType(identifier->linked->known_type());
        diagnoser.error(identifier) << "unresolved variable identifier '" << value << "' not found";
    }
}

void SymResLinkBody::VisitAssignmentStmt(AssignStatement *assign) {
    const auto lhs = assign->lhs;
    const auto value = assign->value;

    link_assignable(*this, lhs, nullptr);

    const auto lhsType = lhs->getType();

    // `p += n` / `p -= n` is raw pointer arithmetic, not an overloaded
    // arithmetic assignment on a value type.
    if (assign->assOp == Operation::AddTo || assign->assOp == Operation::SubtractFrom ||
        assign->assOp == Operation::Addition || assign->assOp == Operation::Subtraction) {
        auto* lhs_canon = lhsType ? lhsType->canonical() : nullptr;
        if (lhs_canon != nullptr && lhs_canon->kind() == BaseTypeKind::Pointer) {
            check_raw_pointer_access(
                lhs, lhs,
                "pointer arithmetic on a raw pointer requires an unsafe boundary"
            );
        }
    }

    visit(value, lhsType);

    // check if operator is overloaded
    // direct assignment cannot be overloaded
    if(assign->assOp != Operation::Assignment) {
        const auto can_node = lhsType->get_linked_canonical_node(true, false);
        if(can_node) {
            const auto container = can_node->get_members_container();
            if(container) {
                const auto func = getImplsIndex().get_ass_op_impl(getCoreNodes(), container, assign->assOp);
                if (func == nullptr) {
                    diagnoser.error(assign) << "couldn't find overloaded operator implementation for assignment operator";
                    return;
                }
                if(func->params.size() != 2) {
                    diagnoser.error("expected overload implementation to have exactly two parameters", assign);
                    return;
                }
                return;
            }
        }
    }

    // we should report has assignment, even if it's a different operator
    // so the parameter can be allocated in a temporary variable for modification
    lhs->report_assignment_of_chain_id();


}

void UsingStmt::declare_symbols(SymbolTable& table, ASTDiagnoser& diagnoser) {
    auto linked = chain->get_chain_last_linked();
    if(!linked) {
        diagnoser.error(this) << "couldn't find symbol '" << chain->representation() << "'";
        return;
    }
    if(is_namespace()) {
        auto ns = linked->as_namespace();
        if(ns) {
            for(auto& node_pair : ns->extended) {
                const auto node = node_pair.second;
                table.declare(chem::string_view(node_pair.first.data(), node_pair.first.size()), node);
            }
        } else {
            diagnoser.error("expected value to be a namespace, however it isn't", this);
        }
    } else {
        const auto& name_view = linked->get_node_identifier();
        if (!name_view.empty()) table.declare(name_view, linked);
    }
}

void SymResLinkBody::VisitUsingStmt(UsingStmt* node) {
    if(!node->is_failed_chain_link()) {
        // we need to declare symbols once again, because all files in a module link signature
        // and then declare_and_link of all files is called, so after link_signature of each
        // file, symbols are dropped
        node->declare_symbols(table, diagnoser);
    }
}

static bool isValidExportParent(ASTNode* parent) {
    switch(parent->kind()) {
        case ASTNodeKind::FileScope:
            return true;
        case ASTNodeKind::IfStmt:
            return isValidExportParent(parent->as_if_stmt_unsafe()->parent());
        default:
            return false;
    }
}

void SymResLinkBody::VisitExportStmt(ExportStmt* node) {
    if (node->parent() && !isValidExportParent(node->parent())) {
        diagnoser.error("Export statement can only be used as a top level statement", node);
        return;
    }

}

void SymResLinkBody::VisitBreakStmt(BreakStatement* node) {
    if(node->value) {
        // TODO: we may need to pass expected type from
        //    where it is being assigned
        visit(node->value);
        // Breaking with a value moves it into the loop-expression result slot;
        // record the move so the source (e.g. a destructured variant payload) has
        // its drop flag cleared instead of being destroyed twice (B16). Only
        // destructible values participate in move semantics: a primitive is
        // copied, so marking it moved would be wrong. A destructured payload may
        // be exposed as a reference (no destructor on the reference type), so
        // also accept identifiers bound by a pattern match.
        bool mark_break_move = false;
        const auto break_type = node->value->getType();
        if(break_type != nullptr && break_type->get_destructor() != nullptr) {
            mark_break_move = true;
        } else if(auto* break_id = node->value->as_identifier()) {
            mark_break_move = break_id->linked != nullptr && break_id->linked->kind() == ASTNodeKind::PatternMatchId;
        } else if(auto* break_chain = node->value->as_access_chain()) {
            // a destructured payload may be exposed as a single-id access chain
            if(break_chain->values.size() == 1) {
                if(auto* chain_id = break_chain->values.front()->as_identifier()) {
                    mark_break_move = chain_id->linked != nullptr && chain_id->linked->kind() == ASTNodeKind::PatternMatchId;
                }
            }
        }
    }
    const auto loop_node = node->get_loop_node_above();
    if(loop_node) {
        node->target_loop_node = loop_node;
        loop_node->attrs.has_break = true;
    } else {
        diagnoser.error("break statement requires a loop above that contains it", node);
    }
}

void SymResLinkBody::VisitDeleteStmt(DestructStmt* node) {
    const auto array_value = node->array_value;
    if(array_value) {
        visit(array_value);
    }
    visit(node->identifier);
    check_raw_pointer_access(
        node->identifier, node->identifier,
        "destroying a value through a raw pointer requires an unsafe boundary"
    );
}

void SymResLinkBody::VisitDeallocStmt(DeallocStmt* node) {
    visit(node->ptr);
    check_raw_pointer_access(
        node->ptr, node->ptr,
        "deallocating a raw pointer requires an unsafe boundary"
    );
}

void SymResLinkBody::VisitProvideStmt(ProvideStmt* node) {
    auto& value = node->value;
    visit(value);
}

bool link_call_without_parent(SymResLinkBody& visitor, FunctionCall* call, BaseType* expected_type, bool link_implicit_constructor);

void link_with_implicit_constructor(SymResLinkBody& visitor, FunctionDeclaration* decl, Value* value) {
    VariableIdentifier id(decl->name_view(), ZERO_LOC);
    id.linked = decl;
    id.setType(decl->known_type());
    FunctionCall imp_call(&id, ZERO_LOC);
    imp_call.values.emplace_back(value);
    link_call_without_parent(visitor, &imp_call, nullptr, false);
}

void SymResLinkBody::VisitReturnStmt(ReturnStatement* node) {
    auto& value = node->value;
    if (value) {

        const auto func_type = current_func_type;
        BaseType* exp_type = func_type->returnType ? func_type->returnType : nullptr;
        // An async function/closure's declared return type is
        // `FutureHandle<T>`, but the body's `return expr` produces the inner
        // `T`. Use the unwrapped type for linking and the move check,
        // otherwise `return local_struct` fails with "unknown value being
        // moved, where the struct types don't match" (B16).
        if(func_type->isAsync()) {
            const auto inner = func_type->inner_return_type();
            if(inner != nullptr) {
                exp_type = inner;
            }
        }
        visit(value, exp_type);

        if(func_type->data.signature_resolved && func_type->returnType) {
            const auto func = func_type->as_function();
            if(func && func->is_constructor_fn()) {
                return;
            }
            const auto implicit = func_type->returnType->implicit_constructor_for(value);
            if (implicit &&
                // this check means current function is not the implicit constructor we're trying to link for value
                // basically an implicit constructor can has a value returned of a type for which it's an implicit constructor of (in comptime)
                implicit != func_type &&
                // this check means current function's parent (if it's inside a struct) is not the same parent as the implicit constructor parent
                // meaning implicit constructor and the function that's going to use the implicit constructor can't be inside same container
                (func && func->parent() != implicit->parent())
            ) {
                link_with_implicit_constructor(*this, implicit, value);
                return;
            }
        }
    }
}

void SymResLinkBody::VisitInlineAsmStmt(InlineAsmStatement* node) {
    if (safe_context) {
        diagnoser.error(node).with_code("SAFE-UNSAFE-003")
            << "inline assembly requires an unsafe boundary";
    }
    for(auto& op : node->output_operands) {
        visit(op.expr);
    }
    for(auto& op : node->input_operands) {
        visit(op.expr);
    }
}

VariantCase* create_variant_case(SymResLinkBody& visitor, SwitchStatement* stmt, VariantDefinition* def, const chem::string_view id, SourceLocation loc) {
    // explicit nullptr for ChildResolver, because we're just looking for direct variant members
    const auto child = def->child(nullptr, id);
    if(child) {
        if(child->kind() == ASTNodeKind::VariantMember) {
            return new (visitor.getAstAllocator().allocate<VariantCase>()) VariantCase(child->as_variant_member_unsafe(), stmt, visitor.getTypeBuilder().getVoidType(), loc);
        } else {
            visitor.diagnoser.error(loc) << "couldn't find variant member with name '" << id << "'";
        }
    } else {
        visitor.diagnoser.error(loc) << "couldn't find the variant member with name '" << id << "'";
    }
    return nullptr;
}

VariantCase* create_variant_case(SymResLinkBody& visitor, SwitchStatement* stmt, VariantDefinition* def, VariableIdentifier* id) {
    return create_variant_case(visitor, stmt, def, id->value, id->encoded_location());
}

void create_var_case_var(const chem::string_view& name, SymResLinkBody& linker, ASTAllocator& allocator, VariantCase* varCase, SwitchStatement* stmt, bool name_based, unsigned param_index, SourceLocation location) {
    const auto param = name_based ? varCase->member->values.find(name) : (varCase->member->values.begin() + param_index);
    if (param != varCase->member->values.end() && param_index < varCase->member->values.size()) {

        auto variable = new(allocator.allocate<VariantCaseVariable>()) VariantCaseVariable(name, param->second, stmt, location);
        varCase->identifier_list.emplace_back(variable);
        linker.visit(variable);

    } else {
        linker.diagnoser.error("couldn't find variant member parameter with that name", location);
    }
}

void create_var_case_var(VariableIdentifier* id, SymResLinkBody& linker, ASTAllocator& allocator, VariantCase* varCase, SwitchStatement* stmt, bool name_based, unsigned param_index) {
    create_var_case_var(id->value, linker, allocator, varCase, stmt, name_based, param_index, id->encoded_location());
}

VariantCase* create_variant_case(SymResLinkBody& visitor, SwitchStatement* stmt, VariantDefinition* def, FunctionCall* call) {
    auto& astAlloc = visitor.getAstAllocator();
    if(call->parent_val->kind() == ValueKind::Identifier) {
        const auto first_id = call->parent_val->as_identifier_unsafe();
        const auto varCase = create_variant_case(visitor, stmt, def, first_id);
        if(varCase) {
            // put all values as variant case variables
            unsigned param_index = 0;
            for (const auto value: call->values) {
                if (value->kind() == ValueKind::Identifier) {
                    create_var_case_var(value->as_identifier_unsafe(), visitor, astAlloc, varCase, stmt, false, param_index);
                } else if(value->kind() == ValueKind::AccessChain && value->as_access_chain_unsafe()->values.back()->kind() == ValueKind::Identifier) {
                    create_var_case_var(value->as_access_chain_unsafe()->values.back()->as_identifier_unsafe(), visitor, astAlloc, varCase, stmt, false, param_index);
                } else {
                    visitor.diagnoser.error("expected value to be a identifier", value);
                }
                param_index++;
            }
            return varCase;
        }
        return nullptr;
    } else {
        visitor.diagnoser.error("expected first value in the function call to be identifier", call->parent_val);
    }
    return nullptr;
}

VariantCase* create_variant_case(SymResLinkBody& visitor, SwitchStatement* stmt, VariantDefinition* def, StructValue* structVal) {
    auto& astAlloc = visitor.getAstAllocator();
    const auto refType = structVal->getRefType();
    if (refType->kind() != BaseTypeKind::Linked || !refType->as_linked_type_unsafe()->is_named()) {
        visitor.diagnoser.error("unknown type in struct value for variant case", structVal);
        return nullptr;
    }
    const auto namedType = (NamedLinkedType*) refType;
    const auto varCase = create_variant_case(visitor, stmt, def, namedType->debug_link_name(), structVal->encoded_location());
    unsigned int index = 0;
    for (auto& val : structVal->values) {
        create_var_case_var(val.first, visitor, astAlloc, varCase, stmt, true, index, structVal->encoded_location());
        index++;
    }
    return varCase;
}

void SymResLinkBody::VisitSwitchStmt(SwitchStatement *stmt) {

    const auto expression = stmt->expression;
    auto& scopes = stmt->scopes;
    auto& cases = stmt->cases;

    VariantDefinition* variant_def = nullptr;

    visit(expression);

    variant_def = stmt->getVarDefFromExpr();
    if(variant_def) {
        if (scopes.size() < variant_def->variables().size() && !stmt->has_default_case()) {
            diagnoser.error("expected all cases of variant in switch statement when no default case is specified", (ASTNode*) stmt);
            return;
        }
        // currently only checking for the variant
        stmt->attrs.operating_on_closed_value = true;
    } else {
        // check it's a integer type
        // switching on float, double, reference and other structural types is not allowed
        if (!expression->getType()->isIntOrBoolLikeMarkedStorage()) {
            diagnoser.error(expression) << "switch expression should have integer like type (integer or enum) but has " << expression->getType()->representation();
        }
    }


    unsigned i = 0;
    const auto scopes_size = scopes.size();
    while(i < scopes_size) {
        auto& scope = scopes[i];
        table.scope_start();
        for(auto& switch_case : cases) {
            if(switch_case.second == i && switch_case.first) {
                if(variant_def) {
                    // it's a variant definition, declare the identifier list
                    // link with the case
                    const auto case_kind = switch_case.first->val_kind();
                    switch(case_kind) {
                        case ValueKind::StructValue: {
                            const auto varCase = create_variant_case(*this, stmt, variant_def, switch_case.first->as_struct_value_unsafe());
                            if (varCase) {
                                switch_case.first = varCase;
                            }
                            continue;
                        }
                        case ValueKind::Identifier: {
                            const auto varCase = create_variant_case(*this, stmt, variant_def, switch_case.first->as_identifier_unsafe());
                            if (varCase) {
                                switch_case.first = varCase;
                            }
                            continue;
                        }
                        case ValueKind::FunctionCall: {
                            const auto varCase = create_variant_case(*this, stmt, variant_def, switch_case.first->as_func_call_unsafe());
                            if (varCase) {
                                switch_case.first = varCase;
                            }
                            continue;
                        }
                        case ValueKind::AccessChain:{
                            const auto chain = switch_case.first->as_access_chain_unsafe();
                            if(chain && chain->values.size() == 1) {
                                const auto kind = chain->values.back()->val_kind();
                                if(kind == ValueKind::FunctionCall) {
                                    const auto varCase = create_variant_case(*this, stmt, variant_def, chain->values.back()->as_func_call_unsafe());
                                    if(varCase) {
                                        switch_case.first = varCase;
                                    }
                                } else if(kind == ValueKind::Identifier) {
                                    const auto varCase = create_variant_case(*this, stmt, variant_def, chain->values.back()->as_identifier_unsafe());
                                    if(varCase) {
                                        switch_case.first = varCase;
                                    }
                                } else {
                                    diagnoser.error("unknown value in switch when resolving variant cases", switch_case.first);
                                }
                            } else {
                                diagnoser.error("unknown value in switch when resolving variant cases", switch_case.first);
                            }
                            continue;
                        }
                        default:
                            diagnoser.error("unknown value in switch when resolving variant cases", switch_case.first);
                    }
                } else {
                    // link the switch case value
                    visit(switch_case.first);
                }
            }
        }
        link_seq(*this, scope);
        table.scope_end();
        i++;
    }

    // restoring all the moved identifiers and chains, in all the scopes
}

void SymResLinkBody::VisitTypealiasStmt(TypealiasStatement* node) {
    if(!node->is_top_level()) {
        table.declare(node->name_view(), node);
        visit(node->actual_type);
    }
    if(node->actual_type->kind() == BaseTypeKind::IfType) {
        const auto if_type = node->actual_type->as_if_type_unsafe();
        auto evaluated = if_type->evaluate(getComptimeScope());
        if(evaluated) {
            node->actual_type = evaluated;
        } else {
            diagnoser.error("couldn't evaluate the if type", node->actual_type.encoded_location());
            node->actual_type = if_type->thenType;
        }
    }
}

static void refine_var_capture_witness(VarInitStatement* node, ASTAllocator& allocator) {
    if (node == nullptr || !node->type || !node->value) return;
    BaseType* target = node->type->canonical();
    if (target == nullptr || target->kind() != BaseTypeKind::CapturingFunction) return;
    auto* cap = target->as_capturing_func_type_unsafe();
    if (cap->capture_env) return;
    Value* value = node->value;
    while (value != nullptr) {
        if (value->val_kind() == ValueKind::CastedValue) {
            value = value->as_casted_value_unsafe()->value;
        } else if (value->val_kind() == ValueKind::UnsafeValue) {
            value = static_cast<UnsafeValue*>(value)->getValue();
        } else if (value->val_kind() == ValueKind::AccessChain &&
                   value->as_access_chain_unsafe()->values.size() == 1) {
            value = value->as_access_chain_unsafe()->values[0];
        } else {
            break;
        }
    }
    TypeLoc witness = nullptr;
    if (value != nullptr && value->val_kind() == ValueKind::LambdaFunc) {
        witness = value->as_lambda_func_unsafe()->capture_env;
    } else if (value != nullptr && value->getType() != nullptr) {
        BaseType* source = value->getType()->canonical();
        if (source != nullptr && source->kind() == BaseTypeKind::CapturingFunction) {
            witness = source->as_capturing_func_type_unsafe()->capture_env;
        }
    }
    if (!witness) return;
    auto* specialized = new (allocator.allocate<CapturingFunctionType>())
        CapturingFunctionType(cap->func_type, cap->instance_type, witness,
                              cap->call_kind_value(), cap->from_generic_bound,
                              cap->async_closure);
    node->type = TypeLoc(specialized, node->type.getLocation());
}

static LambdaFunction* unwrap_lambda_value(Value* value) {
    while (value != nullptr) {
        if (value->val_kind() == ValueKind::CastedValue) {
            value = value->as_casted_value_unsafe()->value;
        } else if (value->val_kind() == ValueKind::UnsafeValue) {
            value = static_cast<UnsafeValue*>(value)->getValue();
        } else if (value->val_kind() == ValueKind::AccessChain &&
                   value->as_access_chain_unsafe()->values.size() == 1) {
            value = value->as_access_chain_unsafe()->values[0];
        } else {
            break;
        }
    }
    return value != nullptr && value->val_kind() == ValueKind::LambdaFunc
               ? value->as_lambda_func_unsafe() : nullptr;
}

static BaseType* default_function_instance_type(SymbolResolver& linker) {
    ASTNode* stdns = linker.find("std");
    if (stdns == nullptr || stdns->kind() != ASTNodeKind::NamespaceDecl) {
        return nullptr;
    }
    auto* ns = stdns->as_namespace_unsafe();
    auto it = ns->extended.find(chem::string_view("default_function_instance"));
    if (it == ns->extended.end()) return nullptr;
    ASTNode* node = it->second;
    if (node == nullptr || node->kind() != ASTNodeKind::StructDecl) return nullptr;
    return node->as_struct_def_unsafe()->known_type();
}

void SymResLinkBody::VisitVarInitStmt(VarInitStatement* node) {
    if(node->is_top_level()) {
        return;
    }
    auto& type = node->type;
    const auto value = node->value;
    if (!type && !value) {
        return;
    }
    auto& attrs = node->attrs;
    if(type) {
        visit(type);
    }
    if(value) {
        visit(value, node->type_ptr_fast());
    }
    // An untyped capturing lambda initializer needs a callable type, not the
    // raw function-pointer type its AST node carries. Infer the ordinary
    // `std::function` layout with the actual capture witness; type checking
    // upgrades the callable kind to FnOnce if the body moves a capture.
    if (!type && value) {
        LambdaFunction* lambda = unwrap_lambda_value(value);
        if (lambda != nullptr && !lambda->captureList.empty() &&
            lambda->capture_env != nullptr) {
            if (BaseType* instance = default_function_instance_type(linker)) {
                auto* inferred = new (getAstAllocator().allocate<CapturingFunctionType>())
                    CapturingFunctionType(TypeLoc((FunctionType*) lambda,
                                                  lambda->encoded_location()),
                                          TypeLoc(instance, lambda->encoded_location()),
                                          lambda->capture_env,
                                          lambda->isAsync()
                                              ? CaptureCallKind::FnOnce
                                              : CaptureCallKind::Fn);
                inferred->async_closure = lambda->isAsync();
                type = TypeLoc(inferred, lambda->encoded_location());
                lambda->inferred_capture_target = true;
                lambda->capture_instance_type = instance;
                if (lambda->isAsync()) {
                    lambda->capture_target_once = true;
                }
            }
        }
    }
    refine_var_capture_witness(node, getAstAllocator());

    // special symbol declaration that checks for duplicate symbols
    declare_local_var(node->id_view(), node);

    if (attrs.signature_resolved) {
        if(type && value) {
            const auto as_array = value->as_array_value();
            if(type->kind() == BaseTypeKind::Array && as_array) {
                const auto arr_type = ((ArrayType*) type.getType());
                if(arr_type->has_no_array_size()) {
                    arr_type->set_array_size(as_array->array_size());
                } else if(!as_array->has_explicit_size()) {
                    as_array->set_array_size(arr_type->get_array_size());
                }
            }
        }
    }
}

void SymResLinkBody::VisitComptimeBlock(ComptimeBlock* node) {
    link_seq(*this, node->body);
}

void verify_bool_ptr_condition(ASTDiagnoser& linker, BaseType* condType, SourceLocation loc) {
    const auto pure = condType->canonical();
    switch(pure->kind()) {
        case BaseTypeKind::IntN:
        case BaseTypeKind::Bool:
        case BaseTypeKind::NullPtr:
        case BaseTypeKind::Pointer:
        case BaseTypeKind::Function:
            return;
        default:
            linker.error("only integer / boolean / pointer types can be used as a condition", loc);

    }
}

void SymResLinkBody::VisitDoWhileLoopStmt(DoWhileLoop* node) {
    table.scope_start();
    link_seq(*this, node->body);
    visit(node->condition);
    verify_bool_ptr_condition(diagnoser, node->condition->getType(), node->condition->encoded_location());
    table.scope_end();
}

void SymResLinkBody::VisitEnumMember(EnumMember* node) {
    if(node->init_value) {
        visit(node->init_value);
    }
    table.declare(node->name, node);
}

// collects every enum member referenced by a value expression. An enum member whose
// initializer (transitively) refers back to itself would send code generation into
// infinite recursion, so those definitions are rejected
class EnumMemberRefCollector : public RecursiveVisitor<EnumMemberRefCollector> {
public:

    std::vector<EnumMember*> refs;

    template<typename T>
    inline void visit(T* ptr) {
        VisitByPtrTypeNoNullCheck(ptr);
    }
    inline void visit(ASTNode* node) {
        VisitNodeNoNullCheck(node);
    }
    inline void visit(BaseDefMember* node) {
        VisitNodeNoNullCheck(node);
    }
    inline void visit(Value* value) {
        VisitValueNoNullCheck(value);
    }
    inline void visit(BaseType*& type_ref) {
        VisitTypeNoNullCheck(type_ref);
    }
    inline void visit(TypeLoc& type) {
        auto changed = const_cast<BaseType*>(type.getType());
        VisitTypeNoNullCheck(changed);
    }
    inline void visit(LinkedType*& type_ref) {
        visit((BaseType*&) type_ref);
    }
    inline void visit(Scope& scope) {
        VisitScope(&scope);
    }

    void VisitVariableIdentifier(VariableIdentifier* value) {
        if(value->linked && value->linked->kind() == ASTNodeKind::EnumMember) {
            refs.emplace_back(value->linked->as_enum_member_unsafe());
        }
    }

};

static std::vector<EnumMember*> collect_enum_member_refs(EnumMember* member) {
    std::vector<EnumMember*> result;
    if(member->init_value == nullptr) {
        return result;
    }
    EnumMemberRefCollector collector;
    collector.visit_it(member->init_value);
    return std::move(collector.refs);
}

// walks the members referenced by the initializer of `start`, reporting whether that
// walk reaches `start` again, which means the value definition is cyclic
static bool enum_member_value_is_cyclic(EnumMember* start) {
    std::unordered_map<EnumMember*, bool> visited;
    std::vector<EnumMember*> worklist = collect_enum_member_refs(start);
    while(!worklist.empty()) {
        const auto current = worklist.back();
        worklist.pop_back();
        if(current == start) {
            return true;
        }
        if(visited.find(current) != visited.end()) {
            continue;
        }
        visited[current] = true;
        for(const auto next : collect_enum_member_refs(current)) {
            worklist.emplace_back(next);
        }
    }
    return false;
}

// every member value of an enum is stored in the enum's underlying integer type, so a
// member whose value does not fit that type would be silently truncated
static void verify_enum_member_values(ASTDiagnoser& diagnoser, EnumDeclaration* node, const TargetData& target_data) {
    // a member value that refers back to itself would send code generation into infinite
    // recursion, so it is reported regardless of the underlying type
    for(auto& [name, member] : node->members) {
        if(enum_member_value_is_cyclic(member)) {
            diagnoser.error(member) << "value of enum member '" << name << "' refers back to itself (cyclic enum member value)";
        }
    }
    const auto underlying = node->get_underlying_integer_type();
    if(underlying == nullptr) {
        return;
    }
    const auto bits = underlying->num_bits(target_data);
    const auto is_unsigned = underlying->is_unsigned();
    for(auto& [name, member] : node->members) {
        const auto index = member->get_index_dirty();
        if(index < 0) {
            if(is_unsigned) {
                diagnoser.error(member) << "enum member '" << name << "' value " << index << " cannot be stored in an unsigned underlying type";
            }
            continue;
        }
        if(bits >= 64) {
            continue;
        }
        const auto value = static_cast<uint64_t>(index);
        const auto max_value = is_unsigned ? ((1ULL << bits) - 1) : ((1ULL << (bits - 1)) - 1);
        if(value > max_value) {
            diagnoser.error(member) << "enum member '" << name << "' value " << index << " does not fit in the enum's underlying type";
        }
    }
}

void SymResLinkBody::VisitEnumDecl(EnumDeclaration* node) {
    auto& members = node->members;
    table.scope_start();
    // since members is an unordered map, first we declare all enums
    // then we link their init values
    for(auto& mem : members) {
        table.declare(mem.first, mem.second);
    }
    // since now all identifiers will be available regardless of order of the map
    for(auto& mem : members) {
        auto& value = mem.second->init_value;
        if(value) {
            visit(value);
        }
    }
    verify_enum_member_values(diagnoser, node, getTargetData());
    table.scope_end();
}

void SymResLinkBody::VisitForLoopStmt(ForLoop* node) {
    table.scope_start();
    visit(node->initializer);
    visit(node->conditionExpr);
    // the C-style `for(init; cond; step)` condition must obey the same rule as
    // `if`/`while` conditions (integer / boolean / pointer types only)
    if(node->conditionExpr != nullptr && node->conditionExpr->getType() != nullptr) {
        verify_bool_ptr_condition(diagnoser, node->conditionExpr->getType(), node->conditionExpr->encoded_location());
    }
    visit(node->incrementerExpr);
    link_seq(*this, node->body);
    table.scope_end();
}

static void set_for_in_elem_type(ForInLoop* node, BaseType* elem_type) {
    if (node->is_reference()) {
        node->elem_type->as_reference_type_unsafe()->type = elem_type;
    } else {
        node->elem_type = elem_type;
    }
}

static BaseType* chunk_element_type(FunctionDeclaration* current_chunk_func) {
    BaseType* ret = current_chunk_func->returnType;
    if (ret->kind() == BaseTypeKind::Generic) {
        const auto gen = ret->as_generic_type_unsafe();
        if (!gen->types.empty()) {
            return gen->types.front();
        }
    }
    return nullptr;
}

void SymResLinkBody::VisitForInLoopStmt(ForInLoop* node) {
    table.scope_start();
    visit(node->expr);

    const auto exprTy = node->expr->getType();
    const auto type = exprTy->canonical();
    if (type->kind() == BaseTypeKind::Array) {
        const auto arrType = type->as_array_type_unsafe();
        const auto arrSize = arrType->get_array_size();
        if (arrSize == 0) {
            diagnoser.error("array size is not known at compile time so it cannot be iterated", node->expr);
            diagnoser.hint(node->expr->encoded_location()) << "use a std::span to iterate over an array";
            return;
        }
        if (node->is_reference()) {
            set_for_in_elem_type(node, arrType->elem_type);
        } else {
            set_for_in_elem_type(node, arrType->elem_type);
        }
        node->iteration_kind = ForInLoopIterationKind::Array;
    } else {
        const auto linked = type->get_linked_node(true, false);
        if (!linked) {
            diagnoser.error("couldn't get container from expression", node->expr);
            return;
        }
        const auto container = linked->get_members_container();
        if (!container) {
            diagnoser.error("couldn't get container from expression", node->expr);
            return;
        }
        const auto iterDataFunc = getImplsIndex().get_linear_data_impl(getCoreNodes(), container);
        if (iterDataFunc) {
            // Linear is an unsafe interface: its implementation must be
            // `unsafe impl` (enforced when the impl is indexed), because
            // data() feeds for-in pointer arithmetic. If we get here, the
            // implementor has accepted that contract.
            const auto iterSizeFunc = getImplsIndex().get_linear_size_impl(getCoreNodes(), container);
            if (!iterSizeFunc) {
                diagnoser.error("couldn't get 'core::iterable::Linear::size' implementation", node->expr);
                return;
            }
            if (iterDataFunc->returnType->kind() != BaseTypeKind::Pointer) {
                diagnoser.error("expected 'core::iterable::Linear::data' return type to be a pointer", node->expr);
                return;
            }
            const auto ty = iterDataFunc->returnType->as_pointer_type_unsafe()->type;
            set_for_in_elem_type(node, ty);
            node->iteration_kind = ForInLoopIterationKind::Linear;
        } else {
            const auto chunkCurrentFunc = getImplsIndex().get_chunked_current_chunk_impl(getCoreNodes(), container);
            if (chunkCurrentFunc) {
                const auto elem = chunk_element_type(chunkCurrentFunc);
                if (!elem) {
                    diagnoser.error("expected 'core::iterable::Chunked::current_chunk' to return core::iterable::Chunk<T>", node->expr);
                    return;
                }
                set_for_in_elem_type(node, elem);
                node->iteration_kind = ForInLoopIterationKind::Chunked;
            } else {
                const auto iterableCurrentFunc = getImplsIndex().get_iterable_current_impl(getCoreNodes(), container);
                if (!iterableCurrentFunc) {
                    diagnoser.error("expected container to implement 'core::iterable::Linear', 'core::iterable::Chunked', or 'core::iterable::Iterable'", node->expr);
                    return;
                }
                if (node->is_reversed()) {
                    const auto rbeginFunc = getImplsIndex().get_reversible_iterable_rbegin_impl(getCoreNodes(), container);
                    const auto previousFunc = getImplsIndex().get_reversible_iterable_previous_impl(getCoreNodes(), container);
                    const auto countFunc = getImplsIndex().get_reversible_iterable_count_impl(getCoreNodes(), container);
                    if (!rbeginFunc || !previousFunc || !countFunc) {
                        diagnoser.error("reversed iteration requires 'core::iterable::ReversibleIterable' implementation", node->expr);
                        return;
                    }
                }
                if (iterableCurrentFunc->returnType->kind() != BaseTypeKind::Reference) {
                    diagnoser.error("expected 'core::iterable::Iterable::current' return type to be a reference", node->expr);
                    return;
                }
                const auto ty = iterableCurrentFunc->returnType->as_reference_type_unsafe()->type;
                set_for_in_elem_type(node, ty);
                node->iteration_kind = ForInLoopIterationKind::Iterable;
            }
        }
    }

    // we declare the same id
    declare_no_shadow(node->id, node);
    if (node->index_init != nullptr) {
        declare_no_shadow(node->index_init->id_view(), node->index_init);
    }

    link_seq(*this, node->body);
    table.scope_end();
}

void SymResLinkBody::VisitFunctionParam(FunctionParam* node) {
    // A parameter is declared in the function's own scope. Two parameters with the
    // same name in the same list are an error. A parameter (e.g. in a lambda or a
    // nested scope) shadowing a symbol declared in an enclosing scope stays allowed,
    // so only a previous declaration in the *current* scope is rejected.
    const auto previous = table.declare_no_shadow_sym(node->name, node);
    if(previous) {
        if(previous->index >= table.current_scope_start()) {
            diagnoser.error(node) << "symbol with name '" << node->name << "' already exists";
            diagnoser.warn(previous->activeNode) << "symbol has a conflict";
        }
        table.declare(node->name, node);
    }
    // While linking a generic declaration's body, materialize a fully concrete
    // parameter type (`Box<int>`) before the body runs. The signature pass defers
    // generic instantiations, so without this the parameter still refers to the
    // master declaration and field access resolves against the generic parameter
    // (B20). Only struct-like containers are materialized here; partially applied
    // types and interfaces/aliases/functions stay deferred.
    if(generic_context && node->type) {
        visit(node->type);
    }
}

void SymResLinkBody::VisitGenericTypeParam(GenericTypeParameter* node) {
    for(auto& t : node->traits) {
        visit(t);
    }
    declare_no_shadow(node->identifier, node);
    if(node->def_type) {
        visit(node->def_type);
    }
}

void set_implicit_self_linked_to(FunctionParam* param, BaseType* linked_type) {
    if (param->type->kind() == BaseTypeKind::Reference) {
        param->type->as_reference_type_unsafe()->type = linked_type;
    } else {
        param->type = TypeLoc(linked_type, param->type.encoded_location());
    }
}

void set_implicit_self_linked_to(ASTAllocator& allocator, FunctionParam* param, ASTNode* linked_node) {
    const auto linked_type = new (allocator.allocate<LinkedType>()) LinkedType(linked_node, false, false);
    if (param->type->kind() == BaseTypeKind::Reference) {
        param->type->as_reference_type_unsafe()->type = linked_type;
    } else {
        param->type = TypeLoc(linked_type, param->type.encoded_location());
    }
}

bool link_self_type(ASTAllocator& allocator, ASTDiagnoser& diagnoser, FunctionParam* param) {
    auto parent_node = param->parent();
    auto parent_kind = parent_node->kind();
    if (parent_kind == ASTNodeKind::FunctionDecl || parent_kind == ASTNodeKind::StructMember) {
        const auto p = parent_node->parent();
        if (p) {
            parent_node = p;
            parent_kind = p->kind();
        }
    }
    switch (parent_kind) {
        case ASTNodeKind::ImplDecl: {
            const auto struct_type = parent_node->as_impl_def_unsafe()->struct_type;
            if(struct_type) {
                set_implicit_self_linked_to(param, struct_type);
                return true;
            } else {
                diagnoser.error("couldn't get self / other implicit parameter type", param);
                return false;
            }
        }
        case ASTNodeKind::GenericImplDecl: {
            const auto struct_type = parent_node->as_gen_impl_decl_unsafe()->master_impl->struct_type;
            if(struct_type) {
                set_implicit_self_linked_to(param, struct_type);
                return true;
            } else {
                diagnoser.error("couldn't get self / other implicit parameter type", param);
                return false;
            }
        }
        case ASTNodeKind::GenericInterfaceDecl:
        case ASTNodeKind::GenericUnionDecl:
        case ASTNodeKind::GenericStructDecl:
        case ASTNodeKind::GenericVariantDecl:
        case ASTNodeKind::StructDecl:
        case ASTNodeKind::VariantDecl:
        case ASTNodeKind::UnionDecl:
        case ASTNodeKind::InterfaceDecl:
            set_implicit_self_linked_to(allocator, param, parent_node);
            return true;
        default:
            diagnoser.error("couldn't get self / other implicit parameter type", param);
            return false;
    }
}

bool FunctionParam::link_implicit_param(ASTAllocator& allocator, ASTDiagnoser& diagnoser) {
    return link_self_type(allocator, diagnoser, this);
}

const auto missing_return_err_msg = "missing return for function that has a non void return type";

void verify_has_return(ASTDiagnoser& diagnoser, Scope& scope, SourceLocation location) {
    if(scope.nodes.empty()) {
        diagnoser.error(missing_return_err_msg, location);
        return;
    }
    // go from the back to verify nodes
    const auto last = scope.nodes.back();
    switch(last->kind()) {
        case ASTNodeKind::ReturnStmt:
        case ASTNodeKind::UnreachableStmt:
            return;
        case ASTNodeKind::IfStmt: {
            const auto stmt = last->as_if_stmt_unsafe();
            if (!stmt->elseBody.has_value()) {
                diagnoser.error("missing return in else body for function that has non void return type", stmt->encoded_location());
                return;
            }
            verify_has_return(diagnoser, stmt->ifBody, stmt->ifBody.encoded_location());
            for(auto& elseIf : stmt->elseIfs) {
                verify_has_return(diagnoser, elseIf.second, elseIf.second.encoded_location());
            }
            verify_has_return(diagnoser, stmt->elseBody.value(), stmt->elseBody.value().encoded_location());
            return;
        }
        case ASTNodeKind::SwitchStmt:{
            const auto stmt = last->as_switch_stmt_unsafe();
            if(stmt->defScopeInd == -1 && !stmt->attrs.operating_on_closed_value) {
                diagnoser.error("missing default case where switch is the last statement of the function", stmt->encoded_location());
            }
            for(auto& child_scope : stmt->scopes) {
                verify_has_return(diagnoser, child_scope, child_scope.encoded_location());
            }
            return;
        }
        case ASTNodeKind::LoopBlock:{
            const auto stmt = last->as_loop_block_unsafe();
            if(!stmt->attrs.has_break) {
                return;
            }
            break;
        }
        case ASTNodeKind::ProvideStmt: {
            const auto stmt = (ProvideStmt*) last;
            verify_has_return(diagnoser, stmt->body, stmt->body.encoded_location());
            return;
        }
        case ASTNodeKind::UnsafeBlock: {
            const auto blk = last->as_unsafe_block_unsafe();
            verify_has_return(diagnoser, blk->scope, blk->scope.encoded_location());
            return;
        }
        case ASTNodeKind::ComptimeBlock: {
            const auto blk = (ComptimeBlock*) last;
            verify_has_return(diagnoser, blk->body, blk->body.encoded_location());
            return;
        }
        default:
            break;
    }
    diagnoser.error(missing_return_err_msg, location);
}

void SymResLinkBody::VisitFunctionDecl(FunctionDeclaration* node) {
    if(node->body.has_value()) {
        // if has body declare params
        table.scope_start();

        // save the function type
        auto prev_func_type = current_func_type;
        current_func_type = node;

        // linking
        for (const auto param : node->params) {
            visit(param);
        }
        if(node->FunctionType::data.signature_resolved) {
            if(node->is_comptime()) {
                comptime_context = true;
            }
            link_seq(*this, node->body.value());
            // An async function's return type is `FutureHandle<T>`; the body must
            // produce the inner `T`, so the "needs a return" check unwraps it. A
            // void async function uses the zero-sized `Unit` result, which must
            // not require a `return`.
            const auto check_ret = node->inner_return_type();
            bool needs_return = check_ret != nullptr;
            if(needs_return) {
                const auto check_canon = check_ret->canonical();
                if(check_canon->kind() == BaseTypeKind::Void) {
                    needs_return = false;
                } else {
                    const auto linked = check_ret->linked_node();
                    if(linked != nullptr && linked->kind() == ASTNodeKind::StructDecl
                       && linked->as_struct_def_unsafe()->name_view() == chem::string_view("Unit")) {
                        needs_return = false;
                    }
                }
            }
            if(needs_return) {
                verify_has_return(diagnoser, node->body.value(), node->encoded_location());
            }
            comptime_context = false;
        }
        table.scope_end();

        // retore the function type
        current_func_type = prev_func_type;
    }

}

void SymResLinkBody::VisitInterfaceDecl(InterfaceDefinition* node) {
    LinkMembersContainer(node);
}

void SymResLinkBody::VisitStructDecl(StructDefinition* node) {
    LinkMembersContainer(node);
}

void SymResLinkBody::VisitVariantDecl(VariantDefinition* node) {
    LinkMembersContainer(node);
    // a variant is exactly one of its cases, so a variant that declares no case can
    // never have a value
    if(!node->is_compiler_decl() && node->variables().empty()) {
        diagnoser.error(node) << "a variant must declare at least one case";
    }
}

void SymResLinkBody::VisitCapturedVariable(CapturedVariable* node) {
    const auto found = tld_find(node->name);
    if(found != nullptr) {
        node->linked = found;
    } else {
        diagnoser.error(node) << "unresolved identifier '" << node->name << "' captured";
        node->linked = get_unresolved_decl();
    }
    table.declare(node->name, node);
}

void SymResLinkBody::VisitGenericFuncDecl(GenericFuncDecl* node) {
    // symbol resolve the master declaration
    table.scope_start();
    const auto prev_gen_context = generic_context;
    generic_context = true;
    for(const auto param : node->generic_params) {
        visit(param);
    }
    visit(node->master_impl);
    generic_context = prev_gen_context;
    table.scope_end();
    std::vector<FunctionDeclaration*> snapshot;
    {
        std::lock_guard<std::recursive_mutex> lock(linker.generic_inst_reg_mutex);
        snapshot = node->instantiations;
        node->body_linked = true;
    }
    // finalizing the body of every function that was instantiated before declare_and_link
    auto& allocator = getAstAllocator();
    for(const auto inst : snapshot) {
        if (inst->generic_instantiation >= 0) {
            generic_instantiator.waitSignatureFinalized(node, (size_t) inst->generic_instantiation);
        }
        node->finalize_body(allocator, inst);
    }
    // finalize the body of all instantiations
    // this basically visits the instantiations body and makes the types concrete
    generic_instantiator.FinalizeBody(node, std::span<FunctionDeclaration*>(snapshot));
}

static bool generic_impl_arg_is_still_generic(BaseType* type) {
    if(type == nullptr) return false;
    switch(type->kind()) {
        case BaseTypeKind::Linked: {
            ASTNode* linked = type->as_linked_type_unsafe()->linked;
            return linked != nullptr && linked->kind() == ASTNodeKind::GenericTypeParam;
        }
        case BaseTypeKind::Generic: {
            auto* generic = type->as_generic_type_unsafe();
            for(auto& arg : generic->types) {
                if(generic_impl_arg_is_still_generic((BaseType*) arg)) return true;
            }
            ASTNode* linked = generic->referenced ? generic->referenced->linked : nullptr;
            return linked != nullptr && linked->kind() == ASTNodeKind::GenericTypeParam;
        }
        case BaseTypeKind::Pointer:
            return generic_impl_arg_is_still_generic(type->as_pointer_type_unsafe()->type);
        case BaseTypeKind::Reference:
            return generic_impl_arg_is_still_generic(type->as_reference_type_unsafe()->type);
        case BaseTypeKind::Array:
            return generic_impl_arg_is_still_generic(type->as_array_type_unsafe()->elem_type);
        default:
            return false;
    }
}

void SymResLinkBody::VisitGenericImplDecl(GenericImplDecl* node) {
    auto& generic_params = node->generic_params;
    table.scope_start();
    const auto prev_gen_context = generic_context;
    generic_context = true;
    for(const auto param : generic_params) {
        visit(param);
    }
    // declare and link, but don't generate any default constructors / destructors / such things
    visit(node->master_impl);
    generic_context = prev_gen_context;
    table.scope_end();
    // Snapshot + publish under the registration mutex. On-demand registration
    // can append concurrently; a registration that happens after this snapshot
    // sees `body_linked == true` and finalizes its own body, so no instantiation
    // is lost (and the snapshot is not invalidated by a vector reallocation).
    std::vector<ImplDefinition*> snapshot;
    std::vector<InstantiationType> inst_types;
    {
        std::lock_guard<std::recursive_mutex> lock(linker.generic_inst_reg_mutex);
        snapshot = node->instantiations;
        auto types_span = generic_instantiator.getContainer().getInstantiationTypesFor(node);
        inst_types.assign(types_span.begin(), types_span.end());
        node->body_linked = true;
    }
    // finalizing body of instantiations that occurred before declare_and_link.
    // Skip nested instantiations whose arguments still contain a generic
    // parameter: their body can only be linked once the parameter is concrete.
    auto& allocator = getAstAllocator();
    std::vector<ImplDefinition*> concrete_snapshot;
    concrete_snapshot.reserve(snapshot.size());
    for(const auto inst : snapshot) {
        const int idx = inst->generic_instantiation;
        if (idx >= 0) {
            generic_instantiator.waitSignatureFinalized(node, (size_t) idx);
        }
        bool still_generic = false;
        if(idx >= 0 && static_cast<size_t>(idx) < inst_types.size()) {
            for(BaseType* type : inst_types[idx]) {
                if(generic_impl_arg_is_still_generic(type)) {
                    still_generic = true;
                    break;
                }
            }
        }
        if(still_generic) continue;
        node->finalize_body(allocator, inst);
        concrete_snapshot.push_back(inst);
    }
    // finalize the body of all concrete instantiations
    // this basically visits the instantiations body and makes the types concrete
    generic_instantiator.FinalizeBody(node, std::span<ImplDefinition*>(concrete_snapshot));
}

void SymResLinkBody::VisitGenericInterfaceDecl(GenericInterfaceDecl* node) {
    table.scope_start();
    const auto prev_gen_context = generic_context;
    generic_context = true;
    for(const auto param : node->generic_params) {
        visit(param);
    }
    // declare and link, but don't generate any default constructors / destructors / such things
    visit(node->master_impl);
    generic_context = prev_gen_context;
    table.scope_end();
    std::vector<InterfaceDefinition*> snapshot;
    {
        std::lock_guard<std::recursive_mutex> lock(linker.generic_inst_reg_mutex);
        snapshot = node->instantiations;
        node->body_linked = true;
    }
    // finalizing body of instantiations that occurred before declare_and_link
    auto& allocator = getAstAllocator();
    for(const auto inst : snapshot) {
        if (inst->generic_instantiation >= 0) {
            generic_instantiator.waitSignatureFinalized(node, (size_t) inst->generic_instantiation);
        }
        node->finalize_body(allocator, inst);
    }
    // finalize the body of all instantiations
    // this basically visits the instantiations body and makes the types concrete
    generic_instantiator.FinalizeBody(node, std::span<InterfaceDefinition*>(snapshot));
}

void SymResLinkBody::VisitGenericStructDecl(GenericStructDecl* node) {
    table.scope_start();
    const auto prev_gen_context = generic_context;
    generic_context = true;
    for(const auto param : node->generic_params) {
        visit(param);
    }
    // declare and link, but don't generate any default constructors / destructors / such things
    visit(node->master_impl);
    generic_context = prev_gen_context;
    table.scope_end();
    std::vector<StructDefinition*> snapshot;
    {
        std::lock_guard<std::recursive_mutex> lock(linker.generic_inst_reg_mutex);
        snapshot = node->instantiations;
        node->body_linked = true;
    }
    // finalizing body of instantiations that occurred before declare_and_link
    auto& allocator = getAstAllocator();
    for(const auto inst : snapshot) {
        if (inst->generic_instantiation >= 0) {
            generic_instantiator.waitSignatureFinalized(node, (size_t) inst->generic_instantiation);
        }
        node->finalize_body(allocator, inst);
    }
    // finalize the body of all instantiations
    // this basically visits the instantiations body and makes the types concrete
    generic_instantiator.FinalizeBody(node, std::span<StructDefinition*>(snapshot));
}

void SymResLinkBody::VisitGenericUnionDecl(GenericUnionDecl* node) {
    table.scope_start();
    const auto prev_gen_context = generic_context;
    generic_context = true;
    for(const auto param : node->generic_params) {
        visit(param);
    }
    // declare and link, but don't generate any default constructors / destructors / such things
    visit(node->master_impl);
    generic_context = prev_gen_context;
    table.scope_end();
    std::vector<UnionDef*> snapshot;
    {
        std::lock_guard<std::recursive_mutex> lock(linker.generic_inst_reg_mutex);
        snapshot = node->instantiations;
        node->body_linked = true;
    }
    // finalizing body of instantiations that occurred before declare_and_link
    auto& allocator = getAstAllocator();
    for(const auto inst : snapshot) {
        if (inst->generic_instantiation >= 0) {
            generic_instantiator.waitSignatureFinalized(node, (size_t) inst->generic_instantiation);
        }
        node->finalize_body(allocator, inst);
    }
    // finalize the body of all instantiations
    // this basically visits the instantiations body and makes the types concrete
    generic_instantiator.FinalizeBody(node, std::span<UnionDef*>(snapshot));
}

void SymResLinkBody::VisitGenericVariantDecl(GenericVariantDecl* node) {
    table.scope_start();
    const auto prev_gen_context = generic_context;
    generic_context = true;
    for(const auto param : node->generic_params) {
        visit(param);
    }
    // declare and link, but don't generate any default constructors / destructors / such things
    visit(node->master_impl);
    generic_context = prev_gen_context;
    table.scope_end();
    std::vector<VariantDefinition*> snapshot;
    {
        std::lock_guard<std::recursive_mutex> lock(linker.generic_inst_reg_mutex);
        snapshot = node->instantiations;
        node->body_linked = true;
    }
    // finalizing body of instantiations that occurred before declare_and_link
    auto& allocator = getAstAllocator();
    for(const auto inst : snapshot) {
        if (inst->generic_instantiation >= 0) {
            generic_instantiator.waitSignatureFinalized(node, (size_t) inst->generic_instantiation);
        }
        node->finalize_body(allocator, inst);
    }
    // finalize the body of all instantiations
    // this basically visits the instantiations body and makes the types concrete
    generic_instantiator.FinalizeBody(node, std::span<VariantDefinition*>(snapshot));
}

void link_body(
        Scope& body,
        Value*& conditionExpr,
        SymResLinkBody& symRes
) {
    auto& table = symRes.table;
    table.scope_start();
    if(conditionExpr->kind() == ValueKind::PatternMatchExpr) {
        // we must link it here
        // since pattern matching introduces symbols to link against
        symRes.visit(conditionExpr);
    }
    link_seq(symRes, body);
    table.scope_end();
}

void link_conditions_no_patt_match_expr(IfStatement* stmt, SymResLinkBody &symRes) {
    if(stmt->condition->kind() != ValueKind::PatternMatchExpr) {
        symRes.visit(stmt->condition);
        verify_bool_ptr_condition(symRes.diagnoser, stmt->condition->getType(), stmt->condition->encoded_location());
    }
    for (auto& cond: stmt->elseIfs) {
        if(cond.first->kind() != ValueKind::PatternMatchExpr) {
            symRes.visit(cond.first);
            verify_bool_ptr_condition(symRes.diagnoser, cond.first->getType(), cond.first->encoded_location());
        }
    }
}

Scope* IfStatement::link_evaluated_scope(SymbolResolver& linker) {
    if(computed_scope.has_value()) {
        return computed_scope.value();
    }
    link_conditions(linker);
    auto condition_val = get_condition_const(linker.comptime_scope);
    if(condition_val.has_value()) {
        auto eval = get_evaluated_scope(linker.comptime_scope, &linker, condition_val.value());
        computed_scope = eval;
        return eval;
    } else {
        linker.error("couldn't evaluate if statement at compile time", this);
        return nullptr;
    }
}

void SymResLinkBody::VisitIfStmt(IfStatement* node) {

    if (node->is_top_level()) {
        // must not re-evaluate comptime top level if statement
        // it is evaluated in declare top level
        if (node->computed_scope.has_value()) {
            const auto scope = node->computed_scope.value();
            if (scope) {
                visit(scope);
            }
        }
        return;
    }

    link_conditions_no_patt_match_expr(node, *this);

    // evaluate the scope and only link that scope
    if(node->is_comptime()) {
        auto condition_val = node->get_condition_const(getComptimeScope());
        if (condition_val.has_value()) {
            auto eval = node->get_evaluated_scope(getComptimeScope(), &diagnoser, condition_val.value());
            // computed scope is calculated once in sym res link body
            node->computed_scope = eval;
            if (eval) {
                visit(eval);
            }
            return;
        } else {
            diagnoser.error("couldn't evaluate if statement at compile time", node);
        }
    }

    // link the body
    link_body(node->ifBody, node->condition, *this);
    // link the else ifs
    for(auto& elseIf : node->elseIfs) {
        link_body(elseIf.second, elseIf.first, *this);
    }
    // link the else body
    if(node->elseBody.has_value()) {
        table.scope_start();
        link_seq(*this, node->elseBody.value());
        table.scope_end();
    }

}

void SymResLinkBody::VisitImplDecl(ImplDefinition* node) {
    const auto linked_node = node->interface_type
        ? node->interface_type->get_direct_linked_canonical_node() : nullptr;
    const auto linked = linked_node ? linked_node->as_interface_def() : nullptr;
    table.scope_start();
    const auto struct_linked = node->struct_type ? node->struct_type->get_direct_linked_struct() : nullptr;
    if(linked) {
        for (const auto func: linked->evaluated_nodes()) {
            switch(func->kind()) {
                case ASTNodeKind::FunctionDecl:
                    table.declare(func->as_function_unsafe()->name_view(), func);
                    break;
                case ASTNodeKind::GenericFuncDecl:
                    table.declare(func->as_gen_func_decl_unsafe()->name_view(), func);
                    break;
                default:
                    break;
            }
        }
    }
    // redeclare everything inside struct
    if(struct_linked) {
        redeclare_inherited_container_members(struct_linked, table, diagnoser);
        redeclare_variables_and_functions(struct_linked, table);
        // make struct adopt all the methods of interface
        // this should be done when the struct has been linked
        // if its body is being linked, we don't want to call the methods in interface
        if (linked) struct_linked->adopt(linked);
        else if (node->interface_type == nullptr) struct_linked->adopt(node);
    }
    // Inside `impl<T: Show> Show for Wrapper<T>`, a field of type Wrapper's T
    // must be able to call Show methods. Map the target struct's parameters to
    // the impl's parameters for the duration of this body.
    std::unordered_map<GenericTypeParameter*, GenericTypeParameter*> aliases;
    if(node->generic_parent != nullptr && node->generic_parent->kind() == ASTNodeKind::GenericImplDecl &&
       node->struct_type != nullptr) {
        auto* gen_impl = (GenericImplDecl*) node->generic_parent;
        auto* target_type = const_cast<BaseType*>(node->struct_type.getType());
        if(target_type != nullptr && target_type->kind() == BaseTypeKind::Generic) {
            auto* target_gen = target_type->as_generic_type_unsafe();
            ASTNode* target_decl = target_gen->referenced->linked;
            std::vector<GenericTypeParameter*>* target_params = nullptr;
            if(target_decl != nullptr) {
                switch(target_decl->kind()) {
                    case ASTNodeKind::GenericStructDecl:
                        target_params = &target_decl->as_gen_struct_def_unsafe()->generic_params;
                        break;
                    case ASTNodeKind::GenericUnionDecl:
                        target_params = &target_decl->as_gen_union_decl_unsafe()->generic_params;
                        break;
                    case ASTNodeKind::GenericVariantDecl:
                        target_params = &target_decl->as_gen_variant_decl_unsafe()->generic_params;
                        break;
                    default:
                        break;
                }
            }
            if(target_params != nullptr) {
                const auto count = target_gen->types.size() < target_params->size()
                    ? target_gen->types.size() : target_params->size();
                for(size_t i = 0; i < count; i++) {
                    auto* arg_type = const_cast<BaseType*>(target_gen->types[i].getType());
                    auto* arg_linked = arg_type ? arg_type->get_direct_linked_node() : nullptr;
                    if(arg_linked != nullptr && arg_linked->kind() == ASTNodeKind::GenericTypeParam) {
                        aliases[(*target_params)[i]] = arg_linked->as_generic_type_param_unsafe();
                    }
                }
            }
        }
        (void) gen_impl;
    }
    auto* prev_aliases = linker.child_resolver.active_param_aliases;
    linker.child_resolver.active_param_aliases = aliases.empty() ? nullptr : &aliases;
    LinkMembersContainerNoScope(node);
    linker.child_resolver.active_param_aliases = prev_aliases;
    table.scope_end();
}

void SymResLinkBody::VisitNamespaceDecl(Namespace* node) {
    visit_namespace_start(*this, node);
    for(const auto child : node->nodes) {
        visit(child);
    }
    table.scope_end();
}

void SymResLinkBody::VisitScope(Scope* node) {
    for (const auto child: node->nodes) {
        visit(child);
    }
}

void SymResLinkBody::VisitBlockScope(BlockScope* node) {
    table.scope_start();
    for (const auto child: node->nodes) {
        visit(child);
    }
    table.scope_end();
}

void SymResLinkBody::VisitLoopBlock(LoopBlock* node) {
    link_seq(*this, node->body);

}

// void TryCatch::declare_and_link(SymbolResolver &linker, ASTNode*& node_ptr) {
//    // Try catch not supported !
//    tryCall->link(linker, (Value*&) tryCall);
//    if(catchScope.has_value()) {
//        catchScope->link_sequentially(linker);
//    }
// }

void SymResLinkBody::VisitUnionDecl(UnionDef* node) {
    LinkMembersContainer(node);
}

void SymResLinkBody::VisitUnreachableStmt(UnreachableStmt* node) {
    if (safe_context && !node->is_generated) {
        diagnoser.error(node).with_code("SAFE-UNSAFE-002")
            << "unreachable requires an unsafe block";
    }
}

void SymResLinkBody::VisitUnsafeBlock(UnsafeBlock* node) {
    auto prev = safe_context;
    safe_context = false;
    link_seq(*this, node->scope);
    safe_context = prev;
}

void SymResLinkBody::VisitVariantCaseVariable(VariantCaseVariable* node) {
    // const auto member = node->member_param->parent();
    // auto child = member->values.find(node->name);
    // if(child == member->values.end()) {
    //     diagnoser.error(node) << "variant case member variable not found in switch statement, name '" << node->name << "' not found";
    //     return;
    // }
    // node->member_param = child->second;
    table.declare(node->name, node);
}

void SymResLinkBody::VisitWhileLoopStmt(WhileLoop* node) {
    table.scope_start();
    visit(node->condition);
    verify_bool_ptr_condition(diagnoser, node->condition->getType(), node->condition->encoded_location());
    link_seq(*this, node->body);
    table.scope_end();
}

void SymResLinkBody::VisitValueNode(ValueNode* node) {
    visit(node->value);
}

void SymResLinkBody::VisitValueWrapper(ValueWrapperNode* node) {
    visit(node->value);
}

void SymResLinkBody::VisitAccessChainNode(AccessChainNode* node) {
    visit(&node->chain);
}

void SymResLinkBody::VisitIncDecNode(IncDecNode* node) {
    visit(&node->value);
}

void SymResLinkBody::VisitPatternMatchExprNode(PatternMatchExprNode* node) {
    visit(&node->value);
}

void SymResLinkBody::VisitPlacementNewNode(PlacementNewNode* node) {
    visit(&node->value);
}

void SymResLinkBody::VisitEmbeddedNode(EmbeddedNode* node) {
    auto found = getCompilerBinder().findHook(node->name, CBIFunctionType::SymResNode);
    if(found) {
        ((EmbeddedNodeSymbolResolveFunc) found)(this, node);
    } else {
        diagnoser.error(node) << "couldn't find symbol resolve method for embedded node with name '" << node->name << "'";
    }
}

// --------------- Values and Types BEGIN HERE -----------------
// -------------------------------------------------------------
// -------------------------------------------------------------


void SymResLinkBody::VisitAccessChain(AccessChain *chain) {

    VisitAccessChain(chain, true, false);

}

static BaseType* callable_bound_signature_for(FunctionDeclaration* fd,
                                               GenericTypeParameter* param,
                                               CaptureCallKind* kind_out = nullptr);

static FunctionDeclaration* callable_callee(FunctionCall* call) {
    if (call == nullptr) return nullptr;
    if (FunctionDeclaration* fd = call->safe_linked_func()) return fd;
    if (call->parent_val == nullptr) return nullptr;
    ASTNode* linked = call->parent_val->get_chain_last_linked();
    if (linked == nullptr) return nullptr;
    if (linked->kind() == ASTNodeKind::FunctionDecl) {
        return linked->as_function_unsafe();
    }
    if (linked->kind() == ASTNodeKind::GenericFuncDecl) {
        return linked->as_gen_func_decl_unsafe()->master_impl;
    }
    return nullptr;
}

void link_call_values(SymResLinkBody& visitor, FunctionCall* call) {

    const auto parent_val = call->parent_val;
    auto& values = call->values;
    auto& diagnoser = visitor.diagnoser;

    const auto parent = parent_val->get_chain_last_linked();
    if(parent) {
        const auto variant_mem = parent->as_variant_member();
        if (variant_mem) {

            unsigned i = 0;
            const auto values_size = values.size();
            const auto total_params = variant_mem->values.size();
            while (i < values_size) {
                auto& value_ptr = values[i];
                auto& value = *value_ptr;
                if(i < total_params) {
                    const auto param = (variant_mem->values.begin() + i)->second;
                    const auto expected_type = param->type;
                    visitor.visit(&value, expected_type);
                } else {
                    diagnoser.error(value_ptr) << "too many arguments given, expected " << std::to_string(total_params) << " given " << std::to_string(values_size);
                }
                i++;
            }

            // checking arguments exist for all variant call parameters
            while (i < total_params) {
                auto param = (variant_mem->values.begin() + i)->second;
                if (param && param->def_value == nullptr) {
                    diagnoser.error(call) << "variant call parameter '" << param->name << "' doesn't have a default value and no argument exists for it";
                }
                i++;
            }

            return;
        }
    }

    auto func_type = call->function_type();
    if (func_type && !func_type->data.signature_resolved) {
        diagnoser.error("calling a function whose signature couldn't be resolved", call);
        return;
    }

    // checking arguments exist for all function call values
    if(func_type) {

        const auto func_param_size = func_type->expectedArgsSize();

        unsigned i = 0;
        const auto values_size = values.size();
        while (i < values_size) {
            auto& value = *values[i];
            const auto param = func_type->func_param_for_arg_at(i);
            if(param) {
                BaseType* expected_type = const_cast<BaseType*>(param->type.getType());
                if (expected_type != nullptr) {
                    ASTNode* expected_node = expected_type->get_direct_linked_node();
                    if (expected_node != nullptr &&
                        expected_node->kind() == ASTNodeKind::GenericTypeParam) {
                        FunctionDeclaration* callee = callable_callee(call);
                        CaptureCallKind bound_kind = CaptureCallKind::Fn;
                        if (BaseType* bound_sig = callable_bound_signature_for(
                                callee,
                                expected_node->as_generic_type_param_unsafe(),
                                &bound_kind)) {
                            expected_type = bound_sig;
                            // A capturing lambda needs a capturing expected type
                            // so the capture links against the concrete bound
                            // signature and generic inference sees its witness.
                            if (LambdaFunction* lambda = unwrap_lambda_value(&value);
                                lambda != nullptr && !lambda->captureList.empty()) {
                                if (BaseType* instance =
                                        default_function_instance_type(visitor.linker)) {
                                    expected_type = new (visitor.getAstAllocator()
                                        .allocate<CapturingFunctionType>())
                                        CapturingFunctionType(
                                            TypeLoc(bound_sig, value.encoded_location()),
                                            TypeLoc(instance, value.encoded_location()),
                                            nullptr, bound_kind, true);
                                }
                            }
                        }
                    }
                }
                visitor.visit(&value, expected_type);
            } else {
                diagnoser.error(&value) << "too many arguments given, expected " << std::to_string(func_param_size) << " given " << std::to_string(values_size);
            }
            i++;
        }

        while (i < func_param_size) {
            auto param = func_type->func_param_for_arg_at(i);
            if (param) {
                if (param->defValue == nullptr && !func_type->isInVarArgs(i)) {
                    diagnoser.error(call) << "function parameter '" << param->name << "' doesn't have a default value and no argument exists for it";
                }
            }
            i++;
        }

    } else {

        unsigned i = 0;
        const auto values_size = values.size();
        while (i < values_size) {
            auto& value_ptr = values[i];
            auto& value = *value_ptr;
            // expected_type -> nullptr (because user is probably calling constructor, and we can only know which constructor to call, after arguments are linked and their type is known)
            visitor.visit(&value, nullptr);
            i++;
        }

    }

}

void link_call_args_implicit_constructor(SymResLinkBody& visitor, FunctionCall* call){
    auto& diagnoser = visitor.diagnoser;

    const auto parent = call->parent_val->get_chain_last_linked();
    if(parent) {
        const auto variant_mem = parent->as_variant_member();
        if (variant_mem) {

            unsigned i = 0;
            const auto values_size = call->values.size();
            const auto total_params = variant_mem->values.size();
            while (i < values_size) {
                const auto value_ptr = call->values[i];
                if(i < total_params) {
                    const auto param = (variant_mem->values.begin() + i)->second;
                    auto implicit_constructor = param->type->implicit_constructor_for(value_ptr);
                    if (implicit_constructor) {
                        link_with_implicit_constructor(visitor, implicit_constructor, value_ptr);
                    }
                } else {
                    diagnoser.error(value_ptr) << "too many arguments given, expected " << std::to_string(total_params) << " given " << std::to_string(values_size);
                }
                i++;
            }

            return;
        }
    }

    auto func_type = call->function_type();
    if(!func_type || !func_type->data.signature_resolved) return;
    unsigned i = 0;
    while(i < call->values.size()) {
        const auto param = func_type->func_param_for_arg_at(i);
        if (param) {
            const auto value = call->values[i];
            auto implicit_constructor = param->type->implicit_constructor_for(value);
            if (implicit_constructor) {
                link_with_implicit_constructor(visitor, implicit_constructor, value);
            }
        }
        i++;
    }

}

bool link_call_gen_args(SymResLinkBody& visitor, FunctionCall* call) {
    for(auto& type : call->generic_list) {
        visitor.visit(const_cast<BaseType*>(type.getType()), type.getLocation());
    }
    return true;
}

void update_parent_val_linked(Value* value, ASTNode* node, BaseType* type) {
    switch(value->kind()) {
        case ValueKind::Identifier:
            value->as_identifier_unsafe()->linked = node;
            value->as_identifier_unsafe()->setType(type);
            return;
        case ValueKind::AccessChain: {
            const auto last = value->as_access_chain_unsafe()->values.back();
#ifdef DEBUG
            if(last->kind() != ValueKind::Identifier) {
                CHEM_THROW_RUNTIME("this should always be an id");
            }
#endif
            const auto id = last->as_identifier_unsafe();
            id->linked = node;
            id->setType(type);
            value->setType(type);
            return;
        }
        default:
            return;
    }
}

void materialize_lambda(
        LambdaFunction* func,
        ASTDiagnoser& diagnoser,
        FunctionType* func_type
) {
    func->returnType = func_type->returnType;
    const auto& from_params = func_type->params;
    auto& to_params = func->params;
    auto total = from_params.size();
    auto start = 0;
    while(start < total) {
        const auto from_param = from_params[start];
        if(start >= to_params.size()) {
            return;
        }
        to_params[start]->type = from_param->type;
        start++;
    }
}

static BaseType* callable_bound_signature_for(FunctionDeclaration* fd,
                                               GenericTypeParameter* param,
                                               CaptureCallKind* kind_out) {
    if (kind_out != nullptr) *kind_out = CaptureCallKind::Fn;
    if (fd == nullptr || fd->where_clause == nullptr || param == nullptr) {
        return nullptr;
    }
    for (auto& constraint : fd->where_clause->constraints) {
        const bool same_param = constraint.param == param ||
            (constraint.param != nullptr &&
             constraint.param->param_index == param->param_index &&
             constraint.param_name == param->identifier);
        if (!same_param) continue;
        for (auto& trait_type : constraint.constraints) {
            ASTNode* node = trait_type->get_direct_linked_node();
            if (node == nullptr) continue;
            InterfaceDefinition* iface = nullptr;
            if (node->kind() == ASTNodeKind::InterfaceDecl) {
                iface = node->as_interface_def_unsafe();
            } else if (node->kind() == ASTNodeKind::GenericInterfaceDecl) {
                iface = node->as_gen_interface_decl_unsafe()->master_impl;
            }
            if (iface == nullptr) continue;
            const auto name = iface->name_view();
            if (name != chem::string_view("Fn") &&
                name != chem::string_view("FnMut") &&
                name != chem::string_view("FnOnce")) {
                continue;
            }
            if (kind_out != nullptr) {
                if (name == chem::string_view("FnOnce")) {
                    *kind_out = CaptureCallKind::FnOnce;
                } else if (name == chem::string_view("FnMut")) {
                    *kind_out = CaptureCallKind::FnMut;
                }
            }
            BaseType* canonical = trait_type->canonical();
            auto* generic = (trait_type->kind() == BaseTypeKind::Generic)
                                ? trait_type->as_generic_type_unsafe()
                                : (canonical && canonical->kind() == BaseTypeKind::Generic
                                       ? canonical->as_generic_type_unsafe()
                                       : nullptr);
            if (generic != nullptr && !generic->types.empty()) {
                return const_cast<BaseType*>(generic->types[0].getType());
            }
        }
    }
    return nullptr;
}

// probably won't use allocator (see materialize_lambda_parameters)
void materialize_argument_type(ASTAllocator& allocator, ASTDiagnoser& diagnoser, BaseType* expected_type, Value* arg) {
    switch(arg->kind()) {
        case ValueKind::LambdaFunc: {
            const auto func = arg->as_lambda_func_unsafe();
            const auto func_type = expected_type->get_canonical_function_type();
            if(func_type) {
                materialize_lambda(arg->as_lambda_func_unsafe(), diagnoser, func_type);
            } else {
                diagnoser.error("function doesn't expect a lambda function argument for this parameter", arg);
            }
        }
        default:
            return;
    }
}

void FunctionCall::report_concrete_types(ASTAllocator& allocator, ASTDiagnoser& diagnoser) {

    const auto call = this;
    const auto parent_val = call->parent_val;
    auto& values = call->values;

    const auto parent = parent_val->get_chain_last_linked();
    if(parent) {
        const auto variant_mem = parent->as_variant_member();
        if (variant_mem) {
            unsigned i = 0;
            const auto values_size = values.size();
            const auto total_params = variant_mem->values.size();
            while (i < values_size) {
                const auto param = i < total_params ? (variant_mem->values.begin() + i)->second : nullptr;
                const auto expected_type = param ? param->type : nullptr;
                materialize_argument_type(allocator, diagnoser, expected_type, values[i]);
                i++;
            }

            return;
        }
    }

    auto func_type = call->function_type();
    if (func_type && !func_type->data.signature_resolved) {
        return;
    }

    FunctionDeclaration* callee = callable_callee(call);
    unsigned i = 0;
    const auto values_size = values.size();
    while (i < values_size) {
        const auto param = func_type ? func_type->func_param_for_arg_at(i) : nullptr;
        BaseType* expected_type = param ? const_cast<BaseType*>(param->type.getType()) : nullptr;
        if (expected_type != nullptr) {
            ASTNode* expected_node = expected_type->get_direct_linked_node();
            if (expected_node != nullptr &&
                expected_node->kind() == ASTNodeKind::GenericTypeParam) {
                if (BaseType* bound_sig = callable_bound_signature_for(
                        callee, expected_node->as_generic_type_param_unsafe())) {
                    expected_type = bound_sig;
                }
            }
        }
        materialize_argument_type(allocator, diagnoser, expected_type, values[i]);
        i++;
    }

}

// can call a normal function
// can call a generic function (after instantiation, we can determine the type)
// can call a stored function pointer
// can call a capturing lambda function
// can call a struct which has a constructor
// can call a generic struct which has a constructor
// can call a variant member of a variant
// can call a variant member to instantiate a generic variant
static BaseType* callable_bound_signature(SymResLinkBody& visitor, ASTNode* linked) {
    if (linked == nullptr) return nullptr;
    if (linked->kind() == ASTNodeKind::FunctionParam) {
        auto* fp = linked->as_func_param_unsafe();
        BaseType* pt = fp && fp->type ? const_cast<BaseType*>(fp->type.getType()) : nullptr;
        linked = pt ? pt->get_direct_linked_node() : nullptr;
    }
    if (linked == nullptr || linked->kind() != ASTNodeKind::GenericTypeParam) {
        return nullptr;
    }
    auto* param = linked->as_generic_type_param_unsafe();
    auto* body = visitor.current_func_type;
    auto* func = body ? body->as_function() : nullptr;
    if (func == nullptr || func->where_clause == nullptr) return nullptr;
    for (auto& constraint : func->where_clause->constraints) {
        if (constraint.param != param) continue;
        for (auto& trait_type : constraint.constraints) {
            ASTNode* node = trait_type->get_direct_linked_node();
            if (node == nullptr) continue;
            InterfaceDefinition* iface = nullptr;
            if (node->kind() == ASTNodeKind::InterfaceDecl) {
                iface = node->as_interface_def_unsafe();
            } else if (node->kind() == ASTNodeKind::GenericInterfaceDecl) {
                iface = node->as_gen_interface_decl_unsafe()->master_impl;
            }
            if (iface == nullptr) continue;
            const auto name = iface->name_view();
            if (name != chem::string_view("Fn") &&
                name != chem::string_view("FnMut") &&
                name != chem::string_view("FnOnce")) {
                continue;
            }
            BaseType* trait = trait_type;
            BaseType* canonical = trait ? trait->canonical() : nullptr;
            auto* generic = (trait && trait->kind() == BaseTypeKind::Generic)
                                ? trait->as_generic_type_unsafe()
                                : (canonical && canonical->kind() == BaseTypeKind::Generic
                                       ? canonical->as_generic_type_unsafe()
                                       : nullptr);
            if (generic != nullptr && !generic->types.empty()) {
                return const_cast<BaseType*>(generic->types[0].getType());
            }
        }
    }
    return nullptr;
}

// Specialize `Type<Args>` when it appears as the receiver of a value chain.
// The parser keeps the explicit arguments on a GenericInstIdentifier; symbol
// resolution links it to the generic declaration first, and this turns it into
// the concrete instantiation so the following member lookup (`.new`, `.pick`,
// ...) resolves through the instantiated container instead of its master.
static StructDefinition* specialize_generic_container_identifier(
    SymResLinkBody& visitor, GenericInstIdentifier* ref
) {
    auto* linked = ref->linked;
    if (linked == nullptr || linked->kind() != ASTNodeKind::GenericStructDecl) {
        return nullptr;
    }
    auto* gen = linked->as_gen_struct_def_unsafe();
    // Generic argument types are not linked anywhere else.
    for (auto& type : ref->generic_list) {
        visitor.visit(const_cast<BaseType*>(type.getType()), type.getLocation());
    }
    std::vector<TypeLoc> generic_args;
    if (!initialize_generic_args(visitor.diagnoser, generic_args, gen->generic_params, ref->generic_list)) {
        return nullptr;
    }
    if (!check_inferred_generic_args(visitor.diagnoser, generic_args, gen->generic_params, ref->encoded_location())) {
        return nullptr;
    }
    auto* concrete = gen->register_generic_args(
        visitor.generic_instantiator,
        generic_args,
        InstantiationRequirement::SignatureFinalization
    );
    if (concrete == nullptr) {
        return nullptr;
    }
    ref->linked = concrete;
    ref->setType(concrete->known_type());
    return concrete;
}

// A static function declared inside a generic struct can be called through the
// unparameterized container name (`UiHarness.new(...)`). Before this fix the
// call stayed linked to the master declaration, whose symbol is never emitted,
// so codegen produced a reference to a missing symbol (`ui_test_UiHarnessnew`).
// Infer the container's type arguments from the call (or take the explicit
// `Type<Args>` arguments) and relink the call to the instantiated method.
static FunctionDeclaration* specialize_static_generic_container_call(
    SymResLinkBody& visitor, FunctionCall* call, FunctionDeclaration* func_decl, Value* container_val
) {
    if (func_decl == nullptr || func_decl->has_self_param()) {
        return nullptr;
    }
    // Inside a generic body the call is deferred to the generic instantiator,
    // which relinks it against the enclosing instantiation. Materializing it
    // here would infer the container's parameters from an unsubstituted body.
    auto* curr_func = visitor.current_func_type ? visitor.current_func_type->as_function() : nullptr;
    if (visitor.generic_context || (curr_func != nullptr && curr_func->generic_parent != nullptr)) {
        return nullptr;
    }
    // A bare unqualified static call (`helper(x)` inside the container) has no
    // explicit container reference; leave those to normal resolution/the
    // enclosing instantiation.
    if (container_val == nullptr) {
        return nullptr;
    }
    auto* owner = func_decl->parent();
    if (owner == nullptr) {
        return nullptr;
    }
    GenericStructDecl* gen_struct = nullptr;
    if (owner->kind() == ASTNodeKind::GenericStructDecl) {
        // Members parsed inside a generic struct keep the generic declaration as
        // their parent until the container is instantiated.
        gen_struct = owner->as_gen_struct_def_unsafe();
    } else if (owner->kind() == ASTNodeKind::StructDecl) {
        auto* container = owner->as_struct_def_unsafe();
        if (container->generic_parent == nullptr ||
            container->generic_parent->kind() != ASTNodeKind::GenericStructDecl) {
            return nullptr;
        }
        // Instance methods are resolved through an already-concrete container.
        if (container->generic_instantiation >= 0) {
            return nullptr;
        }
        gen_struct = container->generic_parent->as_gen_struct_def_unsafe();
    } else {
        return nullptr;
    }

    GenericInstIdentifier* receiver_ref = nullptr;
    std::vector<TypeLoc> explicit_args;
    if (container_val != nullptr) {
        if (auto* id = container_val->get_last_id()) {
            if (id->val_kind() == ValueKind::GenericInstIdentifier) {
                receiver_ref = id->as_generic_inst_identifier_unsafe();
                explicit_args = receiver_ref->generic_list;
                for (auto& type : explicit_args) {
                    visitor.visit(const_cast<BaseType*>(type.getType()), type.getLocation());
                }
            }
        }
    }
    // A bare generic container name cannot express the container's arguments on
    // the receiver, so the parser attaches them to the call itself:
    // `Pin.from_raw<int>(ptr)` (call->generic_list). The static method here has
    // no generic parameters of its own (generic methods resolve through their
    // GenericFuncDecl), so these arguments belong to the container. Ignoring
    // them made inference fail on `null` before type checking could diagnose
    // the unsafe call.
    if (receiver_ref == nullptr && func_decl->generic_parent == nullptr && !call->generic_list.empty()) {
        explicit_args = call->generic_list;
    }

    std::vector<TypeLoc> generic_args;
    if (!initialize_generic_args(visitor.diagnoser, generic_args, gen_struct->generic_params, explicit_args)) {
        return nullptr;
    }

    // Infer the remaining type parameters from the actual arguments. This is
    // what makes `UiHarness.new(&mut app, options)` infer `A` from
    // `app : &'a mut A` without an explicit `<...>` list.
    if (explicit_args.size() < gen_struct->generic_params.size()) {
        unsigned i = 0;
        while (i < call->values.size()) {
            auto* param = func_decl->func_param_for_arg_at(i);
            if (param == nullptr || param->type == nullptr) {
                break;
            }
            auto* arg = call->values[i];
            auto* arg_type = arg != nullptr ? arg->getType() : nullptr;
            if (arg_type != nullptr) {
                infer_types_by_args(
                    visitor.diagnoser,
                    gen_struct,
                    (unsigned) explicit_args.size(),
                    const_cast<BaseType*>(param->type.getType()),
                    {arg_type, arg->encoded_location()},
                    generic_args,
                    call
                );
            }
            i++;
        }
    }
    if (!check_inferred_generic_args(visitor.diagnoser, generic_args, gen_struct->generic_params, call->encoded_location())) {
        return nullptr;
    }

    auto* concrete = gen_struct->register_generic_args(
        visitor.generic_instantiator,
        generic_args,
        InstantiationRequirement::SignatureFinalization
    );
    if (concrete == nullptr) {
        return nullptr;
    }

    auto* concrete_func = concrete->direct_child_function(func_decl->identifier);
    if (concrete_func == nullptr) {
        visitor.diagnoser.error(call)
            << "couldn't find static method '" << func_decl->identifier
            << "' on the instantiated type";
        return nullptr;
    }

    if (receiver_ref != nullptr) {
        receiver_ref->linked = concrete;
        receiver_ref->setType(concrete->known_type());
    } else if (container_val != nullptr) {
        if (auto* id = container_val->get_last_id()) {
            id->linked = concrete;
            id->setType(concrete->known_type());
        }
    }
    if (auto* callee_id = call->parent_val->get_last_id()) {
        callee_id->linked = concrete_func;
        callee_id->setType(concrete_func->known_type());
    }
    call->parent_val->setType(concrete_func->known_type());
    return concrete_func;
}

bool link_call_without_parent(SymResLinkBody& visitor, FunctionCall* call, BaseType* expected_type, bool link_implicit_constructor) {

    GenericFuncDecl* gen_decl = nullptr;
    GenericVariantDecl* gen_var_decl = nullptr;

    const auto parent_val = call->parent_val;

    // relinking generic decl
    const auto parent_id = parent_val->get_last_id();
    if(parent_id) {

        const auto k = parent_id->linked->kind();

        if(k == ASTNodeKind::GenericFuncDecl) {

            gen_decl = parent_id->linked->as_gen_func_decl_unsafe();

            // we link with the master implementation currently, we still need to instantiate a new implementation
            parent_id->linked = gen_decl->master_impl;

        } else if(k == ASTNodeKind::VariantMember) {

            const auto mem = parent_id->linked->as_variant_member_unsafe();
            const auto mem_gen = mem->parent()->generic_parent;
            if(mem_gen != nullptr) {
                gen_var_decl = mem_gen->as_gen_variant_decl_unsafe();
                // we do not relink, because it's already linked with master implementation's variant member
                // parent_id->linked = gen_decl->master_impl;
            }

        }

    }

    const auto linked = parent_val->get_chain_last_linked();
    // enum member being used as a no value
    const auto linked_kind = linked ? linked->kind() : ASTNodeKind::EnumMember;
    const auto func_decl = linked_kind == ASTNodeKind::FunctionDecl ? linked->as_function_unsafe() : nullptr;

    const auto gen_args_linked = link_call_gen_args(visitor, call);

    // link the values, based on which constructor is determined
    link_call_values(visitor, call);

    // A static function declared in a generic struct called through the bare
    // container name (`Type.method(...)`) must be specialized before the call's
    // type is determined, otherwise it keeps pointing at the non-emitted master.
    if (func_decl != nullptr) {
        specialize_static_generic_container_call(
            visitor, call, func_decl, get_parent_from(parent_val)
        );
    }

    if(!gen_args_linked) {
        // link_constructor may try to register a generic instantiation
        // if generic args aren't linked, we don't want to do that
        return false;
    }

    // determine constructor being called
    // after this call, parent id should NOT be linked with a struct / generic struct / variant
    call->link_constructor(visitor.getAllocator(), visitor.generic_instantiator, !visitor.generic_context, InstantiationRequirement::SignatureFinalization);

    // A generic type parameter bounded by `Fn<F>`/`FnMut<F>`/`FnOnce<F>` is
    // callable through the signature `F`. The concrete instantiation replaces
    // the parameter before MIR lowering; here we only need to give the call its
    // signature so generic-body linking can continue.
    if (linked_kind == ASTNodeKind::GenericTypeParam ||
        linked_kind == ASTNodeKind::FunctionParam) {
        if (BaseType* callable_sig = callable_bound_signature(visitor, linked)) {
            FunctionType* callable_fn = callable_sig->get_canonical_function_type();
            if (callable_fn != nullptr && callable_fn->returnType) {
                call->setType(const_cast<BaseType*>(callable_fn->returnType.getType()));
                goto ending_block;
            }
        }
    }

    // check if variant member is not being called
    // then we must get a function type
    if(linked_kind != ASTNodeKind::VariantMember) {
        // if its not a variant, it should give us a function type to be valid
        const auto func_type = call->get_function_type_during_linking();
        if(!func_type) {
            visitor.diagnoser.error(call) << "cannot call a non function type";
            call->setType(visitor.get_unresolved_decl()->known_type());
            return false;
        }
    }

    if(gen_decl || gen_var_decl) {
        // this will handle the generics
        goto instantiate_block;
    }

    // here to till ending_block, code runs for non generic things
    // figuring out the type for function call
    call->determine_type(visitor.getAstAllocator(), visitor.diagnoser);

ending_block:
    if(link_implicit_constructor) {
        link_call_args_implicit_constructor(visitor, call);
    }
    return true;

instantiate_block:
    const auto func_type = visitor.current_func_type;
    const auto curr_func = func_type->as_function();
    if ((curr_func && curr_func->generic_parent != nullptr) || visitor.generic_context) {
        // A constructor call whose generic arguments are all concrete can be
        // materialized right here, exactly like a fully-concrete `Box<int>`
        // type written in a generic body. Deferring it would leave the call
        // typed as the generic declaration itself, so anything that reads the
        // payload type of a destructuring pattern (`var Some(v) = opt`) would
        // see the declaration's own parameter (`T`) instead of the argument.
        bool materialize_concrete = false;
        if (gen_var_decl) {
            std::vector<TypeLoc> resolved_args;
            if (gen_var_decl->resolve_call_generic_args(
                    visitor.generic_instantiator, call, expected_type, resolved_args)) {
                materialize_concrete = true;
                for (const auto& arg : resolved_args) {
                    if (type_mentions_generic_param(arg.getType())) {
                        materialize_concrete = false;
                        break;
                    }
                }
            }
            // The arguments themselves must be concrete too: materializing while an
            // argument is still typed by the enclosing generic (`T`) would check it
            // against the substituted payload of the instantiation and report a
            // false mismatch. Those calls stay deferred and are fixed up when the
            // enclosing function is instantiated.
            if (materialize_concrete) {
                for (auto* arg_value : call->values) {
                    if (arg_value == nullptr) continue;
                    BaseType* arg_type = arg_value->getType();
                    if (arg_type == nullptr || type_mentions_generic_param(arg_type)) {
                        materialize_concrete = false;
                        break;
                    }
                }
            }
        }
        if (!materialize_concrete) {
            // since current function has a generic parent (it is generic), we do not want to instantiate this call here
            // this call will be instantiated by the generic instantiator, even if this calls itself (recursion), instantiator checks that
            // changing back to generic decl, since instantiator needs access to it
            if(gen_decl) {
                parent_id->linked = gen_decl;
                call->setType(gen_decl->master_impl->returnType);
            } else {
                if(gen_var_decl) {
                    call->setType(gen_var_decl->known_type());
                }
            }
            return true;
        }
    }
    if(gen_decl) {
        auto new_link = gen_decl->instantiate_call(visitor.generic_instantiator, call, expected_type, InstantiationRequirement::SignatureFinalization);
        // instantiate call can return null, when the inferred types aren found to be not specialized
        if (!new_link) {
            parent_id->linked = gen_decl;
            call->setType(gen_decl->master_impl->returnType);
            return true;
        }

        // update linkage of parent identifier
        update_parent_val_linked(parent_val, new_link, new_link->known_type());
        // instantiated function's return type is the call's type
        call->setType(new_link->returnType);

        // if constructor function is being called, we must set the return type
        // to generic
        if(linked_kind == ASTNodeKind::FunctionDecl) {
            auto& allocator = visitor.getAstAllocator();
            if (func_decl->is_constructor_fn() && func_decl->parent()) {
                const auto struct_def = func_decl->parent()->as_struct_def();
                if (struct_def->generic_parent != nullptr) {
                    call->setType(new(allocator.allocate<GenericType>()) GenericType(new(allocator.allocate<LinkedType>()) LinkedType(struct_def)));
                }
            }
        }

        // report concrete types, for example lambda functions
        // so they know the expected types
        call->report_concrete_types(visitor.getAstAllocator(), visitor.diagnoser);

    } else if(gen_var_decl) {
        auto new_link = gen_var_decl->instantiate_call(visitor.generic_instantiator, call, expected_type, InstantiationRequirement::SignatureFinalization);
        if(!new_link) {
            // no re-linkage required, because it's already linked with master implementation
            return true;
        }
        const auto var_id = get_parent_from(parent_val);
        if(var_id) {
            // every variable is like this MyVariant.Member() <-- get parent from parent is MyVariant
            var_id->as_identifier()->linked = new_link;
        }
        const auto mem = parent_id->linked->as_variant_member_unsafe();
        const auto new_mem = new_link->direct_child(mem->name)->as_variant_member_unsafe();

        // update linkage of parent identifier
        parent_id->linked = new_mem;
        // set the type to be variant definition for current type
        auto& allocator = visitor.getAstAllocator();
        call->setType(
                new (allocator.allocate<GenericType>()) GenericType(new (allocator.allocate<LinkedType>()) LinkedType(new_mem->parent()), call->generic_list)
        );

    } else {
#ifdef DEBUG
        CHEM_THROW_RUNTIME("no condition satisfied in function call");
#endif
    }
    goto ending_block;
}

void SymResLinkBody::VisitFunctionCall(FunctionCall* call) {
    // load the expected type beforehand
    const auto exp_type = expected_type;
    const auto parent_val = call->parent_val;
    visit(parent_val, nullptr);
    link_call_without_parent(*this, call, exp_type, true);
    // we miss setting the type of the function call (even though we shouldn't)
    // therefore this checks and fixes that
    if (call->getType() == nullptr) {
        call->setType(get_unresolved_decl()->known_type());
    }
    // a destructor already runs automatically when its value is deleted or goes out of
    // scope, so calling it directly would run it a second time. use `delete value` instead
    const auto linked = call->safe_linked_func();
    if(linked != nullptr && linked->is_delete_fn()) {
        diagnoser.error(call) << "a destructor function cannot be called directly, it runs automatically when the value is deleted";
    }
    // Calling an extern (C/FFI) function is inherently unchecked: its
    // contract is not visible to the compiler. Require an explicit unsafe
    // context (S2.6).
    if (safe_context && linked != nullptr && linked->is_extern()) {
        diagnoser.error(call).with_code("SAFE-FFI-001")
            << "calling an extern function requires an unsafe context";
    }
}

void SymResLinkBody::VisitEmbeddedValue(EmbeddedValue* value) {
    auto found = getCompilerBinder().findHook(value->name, CBIFunctionType::SymResValue);
    if(found) {
        ((EmbeddedValueSymbolResolveFunc) found)(this, value);
    } else {
        diagnoser.error(value) << "couldn't find symbol resolve method for embedded value with name '" << value->name << "'";
    }
}

void SymResLinkBody::VisitComptimeValue(ComptimeValue* value) {
    visit(value->getValue(), expected_type);
    // type determined during symbol resolution needs to be set
    value->setType(value->getValue()->getType());
}

void SymResLinkBody::VisitIncDecValue(IncDecValue* value) {
    const auto val = value->getValue();
    visit(val, expected_type);
    // `p++` / `--p` advance a raw pointer by its pointee size.
    check_raw_pointer_access(
        val, value,
        "pointer increment/decrement on a raw pointer requires an unsafe boundary"
    );
    // report assignment, if this is a linked parameter / var init
    val->report_assignment_of_chain_id();
    instantiate_generic_impls_for(
        generic_instantiator, val, nullptr, chem::string_view(), value->encoded_location()
    );
    // type determined at symbol resolution must be set
    value->setType(value->determine_type(diagnoser, getCoreNodes(), getImplsIndex()));
}

void SymResLinkBody::VisitVariantCase(VariantCase* value) {
    // DOES NOTHING AT THE MOMENT
}

void SymResLinkBody::VisitArrayType(ArrayType* arrType) {
    auto& elem_type = arrType->elem_type;
    visit(elem_type);
    if(arrType->array_size_value) {
        visit(arrType->array_size_value);
        const auto evaluated = arrType->array_size_value->evaluated_value(getComptimeScope());
        const auto number = evaluated->get_number();
        if(number.has_value()) {
            arrType->set_array_size(number.value());
            return;
        }
        // the array size must be known at compile time, as the array is a value type
        // whose size contributes to the size of whatever contains it
        if(arrType->has_no_array_size()) {
            diagnoser.error("array size is not known at compile time, it must be a compile time constant", arrType->array_size_value);
        }
        return;
    }
}

void SymResLinkBody::VisitDynamicType(DynamicType* type) {
    visit(type->referenced, type_location);
}

void link_param(SymResLinkBody& symRes, FunctionParam* param) {
    if(param->is_implicit()) {
        param->link_implicit_param(symRes.getAstAllocator(), symRes.diagnoser);
    } else {
        if(param->type) {
            symRes.visit(param->type);
        }
    }
}

void SymResLinkBody::VisitFunctionType(FunctionType* type) {
    for (auto &param : type->params) {
        link_param(*this, param);
    }
    visit(type->returnType);
    // TODO: cannot track this
    type->data.signature_resolved = true;
}


// Number of generic parameters declared by the generic declaration `gen_type`
// refers to (0 for a non-generic declaration).
static size_t generic_decl_param_count(ASTNode* linked) {
    if(linked == nullptr) {
        return 0;
    }
    switch(linked->kind()) {
        case ASTNodeKind::GenericStructDecl:
            return linked->as_gen_struct_def_unsafe()->generic_params.size();
        case ASTNodeKind::GenericUnionDecl:
            return linked->as_gen_union_decl_unsafe()->generic_params.size();
        case ASTNodeKind::GenericVariantDecl:
            return linked->as_gen_variant_decl_unsafe()->generic_params.size();
        default:
            // Interfaces, type aliases and generic functions keep the existing
            // deferred behaviour: instantiating them early (or with an
            // unresolved parameter) breaks interface dispatch and function
            // references. Struct-like containers are the case that needs the
            // early materialization (field access on the instance).
            return 0;
    }
}

void SymResLinkBody::VisitGenericType(GenericType* gen_type) {
    visit(gen_type->referenced, type_location);
    for(auto& type : gen_type->types) {
        visit(type);
    }

    if(generic_context) {
        // Type aliases can be expanded inline (their `instantiate_inline` does so).
        if(!gen_type->instantiate_inline(generic_instantiator, type_location)) {
            // A fully-concrete instantiation (`Box<int>`) written inside a generic
            // body must be materialized here. Leaving it deferred (linked to the
            // master declaration) made member access resolve against the master's
            // generic parameter instead of the substituted type (B20: field access
            // on a composite/generic type inside a generic body).
            //
            // Only do this when every argument is concrete and the count matches:
            // a partially-applied type (`Box<T>`, `vector<T>` with `T` from the
            // enclosing generic) must stay deferred, or instantiating it with an
            // unresolved parameter poisons the type.
            const auto linked = gen_type->referenced->linked;
            const auto params = generic_decl_param_count(linked);
            if(params > 0 && gen_type->types.size() == params) {
                bool mentions_param = false;
                for(const auto& arg : gen_type->types) {
                    if(type_mentions_generic_param(arg.getType())) {
                        mentions_param = true;
                        break;
                    }
                }
                if(!mentions_param) {
                    gen_type->instantiate(generic_instantiator, type_location, InstantiationRequirement::SignatureFinalization);
                }
            }
        }
    } else {
        gen_type->instantiate(generic_instantiator, type_location, InstantiationRequirement::SignatureFinalization);
    }
}

void SymResLinkBody::VisitLinkedType(LinkedType* type) {
    if(type->attrs.is_named) {
        const auto namedType = (NamedLinkedType*) type;
        auto link_name = namedType->debug_link_name();
        const auto found = tld_find(link_name);
        if(found) {
            if(type->linked != found) type->linked = found;
        } else if(type->linked == nullptr) {
            type->linked = get_unresolved_decl();
            diagnoser.error(type_location) << "unresolved symbol, couldn't find referenced type '" << link_name << '\'';
            return;
        }
        return;
    } else if(type->attrs.is_value) {
        const auto value_type = (LinkedValueType*) type;
        const auto value = value_type->value;
        visit(value);
        const auto linked = value->get_chain_last_linked();
        if(linked) {
            if(type->linked != linked) type->linked = linked;
        } else {
            // no need to error because we visited value, which prob cased an error if unresolved
            type->linked = get_unresolved_decl();
        }
        return;
    }
}

void SymResLinkBody::VisitPointerType(PointerType* type) {
    visit(type->type, type_location);
}

void SymResLinkBody::VisitReferenceType(ReferenceType* type) {
    visit(type->type, type_location);
}

static bool is_future_handle_ast_type(BaseType* type);

void SymResLinkBody::VisitCapturingFunctionType(CapturingFunctionType* type) {
    visit(type->func_type);
    visit(type->instance_type);
    if (type->capture_env) visit(type->capture_env);
    // Explicit `std::FnOnce<(args) => FutureHandle<...>>` targets denote the
    // async-closure ABI. Marking the type keeps the call site from mistaking a
    // synchronous capturing callback returning a future for an async closure.
    if (type->call_kind_value() == CaptureCallKind::FnOnce &&
        type->get_func_type() != nullptr && type->get_func_type()->returnType &&
        is_future_handle_ast_type(
            const_cast<BaseType*>(type->get_func_type()->returnType.getType()))) {
        type->async_closure = true;
    }
}

void link_container(SymResLinkBody& visitor, VariablesContainerBase* container) {
    for(const auto var : container->variables()) {
        switch(var->kind()) {
            case ASTNodeKind::StructMember:
                visitor.visit(var->as_struct_member_unsafe()->type);
                break;
            case ASTNodeKind::UnnamedUnion:
                link_container(visitor, var->as_unnamed_union_unsafe());
                break;
            case ASTNodeKind::UnnamedStruct:
                link_container(visitor, var->as_unnamed_struct_unsafe());
                break;
            default:
#ifdef DEBUG
                CHEM_THROW_RUNTIME("unknown type of variable member");
#else
                continue;
#endif
        }
    }
}

void SymResLinkBody::VisitStructType(StructType* type) {
    type->take_variables_from_parsed_nodes(getResolver(), diagnoser);
    link_container(*this, type);
    if(!type->name.empty()) {
        declare_no_shadow(type->name, type);
    }
}

void SymResLinkBody::VisitUnionType(UnionType* type) {
    type->take_variables_from_parsed_nodes(getResolver(), diagnoser);
    link_container(*this, type);
    if(!type->name.empty()) {
        declare_no_shadow(type->name, type);
    }
}

void SymResLinkBody::VisitIfType(IfType* type) {
    visit(type->condition);
    visit(type->thenType);
    for(auto& pair : type->elseIfs) {
        visit(pair.first);
        visit(pair.second);
    }
    visit(type->elseType);
}

void SymResLinkBody::VisitAddrOfValue(AddrOfValue* addrOfValue) {
    const auto value = addrOfValue->value;
    visit(value);
    value->report_addr_taken_of_chain_id();
    // lets determine the type of this value
    addrOfValue->determine_type();

}

void SymResLinkBody::VisitReferenceOfValue(ReferenceOfValue* refValue) {
    const auto value = refValue->value;
    visit(value);
    value->report_addr_taken_of_chain_id();
    // lets determine the type of this value
    refValue->determine_type();
    // A reference derived from a raw pointer (`&*p`, `&mut *p`) inherits
    // provenance that safe code cannot establish (S4.8).
    if (safe_context && value != nullptr &&
        value->val_kind() == ValueKind::DereferenceValue) {
        auto* deref = value->as_dereference_value_unsafe();
        BaseType* inner = deref->getValue() ? deref->getValue()->getType() : nullptr;
        BaseType* canonical = inner ? inner->canonical() : nullptr;
        if (canonical != nullptr && canonical->kind() == BaseTypeKind::Pointer) {
            diagnoser.error(refValue).with_code("SAFE-PROV-001")
                << "creating a reference by dereferencing a raw pointer requires unsafe";
        }
    }
}

void SymResLinkBody::VisitArrayValue(ArrayValue* arrValue) {
    // load the expected type before visiting sub values
    const auto exp_type = expected_type;
    auto& values = arrValue->values;
    auto& elemType = arrValue->known_elem_type();
    if(elemType) {
        visit(elemType);
    }
    if(exp_type && exp_type->kind() == BaseTypeKind::Array) {
        const auto arr_type = (ArrayType*) exp_type;
        if(elemType == nullptr) {
            elemType = arr_type->elem_type.copy(getAstAllocator());
        }
        const auto valType = arrValue->getType();
        if(valType->has_array_size() && arr_type->has_no_array_size()) {
            arr_type->set_array_size(valType->get_array_size());
        } else if(valType->has_no_array_size() && arr_type->has_array_size()) {
            valType->set_array_size(arr_type->get_array_size());
        }
    }
    if(elemType) {
        const auto def = elemType->get_direct_linked_struct();
        if(def) {
            unsigned i = 0;
            while (i < values.size()) {
                auto& val_ptr = values[i];
                const auto value = val_ptr;
                visit(value, elemType);
                const auto implicit = def->implicit_constructor_func(value);
                if(implicit) {
                    link_with_implicit_constructor(*this, implicit, value);
                }
                i++;
            }
            return;
        }
    }
    auto& known_elem_type = elemType;
    unsigned i = 0;
    for(auto& value : values) {
        visit(value);
        if(i == 0 && !known_elem_type) {
            known_elem_type = TypeLoc(value->getType(), known_elem_type.getLocation());
        }
        i++;
    }
    if(known_elem_type == nullptr) {
        known_elem_type = TypeLoc(getErroredType(), arrValue->encoded_location());
        diagnoser.error("couldn't determine element type for array", arrValue);
    }
}

static bool enum_contains_value(EnumDeclaration* decl, uint64_t value,
                                ASTAllocator& allocator, TypeBuilder& typeBuilder) {
    if (decl == nullptr) return false;
    for (const auto& entry : decl->members) {
        EnumMember* member = entry.second;
        if (member == nullptr) continue;
        if (member->init_value != nullptr) {
            Value* evaluated = member->evaluate(allocator, typeBuilder,
                                                member->encoded_location());
            auto number = evaluated ? evaluated->get_number() : std::nullopt;
            if (number.has_value() && number.value() == value) return true;
        } else if (static_cast<uint64_t>(member->get_index_dirty()) == value) {
            return true;
        }
    }
    if (auto* inherited = decl->get_inherited_enum_decl()) {
        return enum_contains_value(inherited, value, allocator, typeBuilder);
    }
    return false;
}

void SymResLinkBody::VisitCastedValue(CastedValue* cValue) {
    const auto type = cValue->getType();
    const auto value = cValue->value;
    auto typeLoc = TypeLoc(type, cValue->type_location);
    visit(typeLoc);
    visit(value, type);

    // a cast can only reinterpret machine representations of types. A struct, variant or
    // union value cannot be read as a primitive (and a primitive cannot become one),
    // reporting it here avoids the backend rejecting the generated code instead
    const auto source_type = value->getType();
    if(source_type == nullptr || type == nullptr) {
        return;
    }
    BaseType* const dst = type->canonical();
    BaseType* const src = source_type->canonical();
    // `bool` has exactly two valid representations. C/LLVM normalize an
    // integer-to-bool conversion today, but a backend is free to preserve the
    // extra bits (and an invalid bool is undefined when passed through FFI), so
    // make the conversion explicit and checked at the source.
    if (safe_context && dst != nullptr && src != nullptr &&
        dst->kind() == BaseTypeKind::Bool && src->kind() != BaseTypeKind::Bool &&
        src->get_members_container() == nullptr) {
        diagnoser.error(cValue).with_code("SAFE-VALID-002")
            << "conversion to bool from a non-bool type requires an explicit comparison "
               "(`value != 0`) or an unsafe cast";
        return;
    }
    // Integer literals cast to an enum must name a declared member. Runtime
    // integer-to-enum values need a checked conversion; until that lowering
    // exists, reject the compile-time-invalid case instead of accepting a tag
    // that a switch/tag-aware optimization may assume unreachable.
    if (safe_context && dst != nullptr && src != nullptr &&
        src->kind() == BaseTypeKind::IntN) {
        if (auto* enumDecl = dst->get_direct_linked_enum()) {
            auto number = value->get_number();
            if (number.has_value()) {
                if (!enum_contains_value(enumDecl, number.value(), getAllocator(),
                                         const_cast<TypeBuilder&>(getTypeBuilder()))) {
                    diagnoser.error(cValue).with_code("SAFE-VALID-003")
                        << "integer value is not a declared member of enum '"
                        << enumDecl->name_view() << "'";
                    return;
                }
            }
            // Runtime integer-to-enum casts are accepted and MIR lowering
            // emits a validity check against every declared member (M5.2b).
            // Invalid tags abort through the panic runtime.
        }
    }
    // Creating a reference from a raw pointer (or an integer/null) is a
    // provenance-establishing operation and requires unsafe (S4.8).
    {
        BaseType* dst = type->canonical();
        BaseType* src = source_type->canonical();
        if (safe_context && dst != nullptr && src != nullptr &&
            dst->kind() == BaseTypeKind::Reference &&
            (src->kind() == BaseTypeKind::Pointer ||
             src->kind() == BaseTypeKind::IntN ||
             src->kind() == BaseTypeKind::NullPtr)) {
            diagnoser.error(cValue).with_code("SAFE-PROV-001")
                << "creating a reference from a raw pointer requires unsafe";
        }
    }
    const auto source_is_aggregate = source_type->canonical()->get_members_container() != nullptr;
    if(!source_is_aggregate) {
        // the opposite direction: a primitive value cannot be reinterpreted as a struct,
        // variant or union (the generated C would be an invalid aggregate cast)
        if(type->canonical()->get_members_container() != nullptr) {
            switch(source_type->canonical()->kind()) {
                case BaseTypeKind::IntN:
                case BaseTypeKind::Bool:
                case BaseTypeKind::Float:
                case BaseTypeKind::Double:
                case BaseTypeKind::Float128:
                case BaseTypeKind::LongDouble:
                case BaseTypeKind::Pointer:
                case BaseTypeKind::Reference:
                case BaseTypeKind::NullPtr:
                    diagnoser.error(cValue) << "a value of this type cannot be cast to the given type";
                    break;
                default:
                    break;
            }
        }
        return;
    }
    // only the direction with a concretely known target type is checked, as the source of
    // a cast is resolved later in some intrinsic driven cases
    switch(type->canonical()->kind()) {
        case BaseTypeKind::IntN:
        case BaseTypeKind::Bool:
        case BaseTypeKind::Float:
        case BaseTypeKind::Double:
        case BaseTypeKind::Float128:
        case BaseTypeKind::LongDouble:
        case BaseTypeKind::Pointer:
        case BaseTypeKind::Reference:
        case BaseTypeKind::NullPtr:
            diagnoser.error(cValue) << "a value of this type cannot be cast to the given type";
            break;
        default:
            break;
    }
}

void SymResLinkBody::VisitDereferenceValue(DereferenceValue* value) {
    visit(value->getValue());
    // Dereferencing a *reference* is the normal safe operation; only a raw
    // pointer dereference needs an unsafe context. Resolve the operand first:
    // its type may be linked during the visit.
    if (safe_context && value->getValue() != nullptr) {
        BaseType* inner = value->getValue()->getType();
        BaseType* canonical = inner ? inner->canonical() : nullptr;
        if (canonical != nullptr && canonical->kind() == BaseTypeKind::Pointer) {
            diagnoser.error(value).with_code("SAFE-UNSAFE-001")
                << "de-referencing a raw pointer in safe context requires unsafe";
        }
    }
    auto& typeBuilder = getTypeBuilder();
    if(!value->determine_type(typeBuilder)) {
        diagnoser.error("couldn't determine type for de-referencing", value);
    }
}

void SymResLinkBody::VisitExpression(Expression* value) {
    visit(value->firstValue, nullptr);
    visit(value->secondValue, nullptr);
    // a receiver supplied by a dormant generic impl (operators included) must be
    // instantiated before the operator lookup below
    if(value->firstValue) {
        instantiate_generic_impls_for(
            generic_instantiator, value->firstValue, nullptr,
            chem::string_view(), value->encoded_location()
        );
    }
    // `p + n` / `p - n` scale by the pointee size and therefore dereference the
    // pointer's provenance. Do this before operator-overload lookup: a raw
    // pointer has no overload, but the check must apply even when the result is
    // immediately discarded or compared.
    if (value->operation == Operation::Addition || value->operation == Operation::Subtraction) {
        auto* first_type = value->firstValue ? value->firstValue->getType() : nullptr;
        auto* first_canon = first_type ? first_type->canonical() : nullptr;
        if (first_canon != nullptr && first_canon->kind() == BaseTypeKind::Pointer) {
            check_raw_pointer_access(
                value->firstValue, value,
                "pointer arithmetic on a raw pointer requires an unsafe boundary"
            );
        } else {
            auto* second_type = value->secondValue ? value->secondValue->getType() : nullptr;
            auto* second_canon = second_type ? second_type->canonical() : nullptr;
            if (second_canon != nullptr && second_canon->kind() == BaseTypeKind::Pointer) {
                check_raw_pointer_access(
                    value->secondValue, value,
                    "pointer arithmetic on a raw pointer requires an unsafe boundary"
                );
            }
        }
    }
    value->determine_type(
        getTypeBuilder(),
        getCoreNodes(),
        getImplsIndex(),
        diagnoser,
        getTargetData()
    );
}

void SymResLinkBody::VisitIndexOperator(IndexOperator* indexOp) {

    // visiting stuff
    visit(indexOp->parent_val);
    visit(indexOp->idx);

    // `p[i]` is an implicit raw-pointer dereference even though the source does
    // not contain `*p`. The pointer may come from a safe API such as
    // `vector.data()`, so gate the indexing operation itself.
    check_raw_pointer_access(
        indexOp->parent_val, indexOp,
        "indexing a raw pointer requires an unsafe boundary"
    );

    // determining the type for this index operator
    if(indexOp->parent_val) {
        instantiate_generic_impls_for(
            generic_instantiator, indexOp->parent_val, nullptr,
            chem::string_view(), indexOp->encoded_location()
        );
    }
    auto& typeBuilder = getTypeBuilder();
    indexOp->determine_type(typeBuilder, getCoreNodes(), getImplsIndex(), diagnoser);

}

void SymResLinkBody::VisitIsValue(IsValue* isValue) {
    const auto value = isValue->value;
    auto& type = isValue->type;
    visit(value);
    visit(type);
}

void SymResLinkBody::VisitInValue(InValue* value) {
    visit(value->value);
    for(const auto val : value->values) {
        visit(val);
    }
}

BaseType* find_return_type(std::vector<ASTNode*>& nodes) {
    for(const auto node : nodes) {
        if(node->kind() == ASTNodeKind::ReturnStmt) {
            auto returnStmt = node->as_return_unsafe();
            if(returnStmt->value) {
                return returnStmt->value->getType();
            } else {
                return nullptr;
            }
        } else {
            const auto loop_ast = node->as_loop_ast();
            if(loop_ast) {
                auto found = find_return_type(node->as_loop_ast()->body.nodes);
                if (found != nullptr) {
                    return found;
                }
            }
        }
    }
    return nullptr;
}

bool link_params_and_caps(LambdaFunction* fn, SymResLinkBody& visitor) {
    for(const auto cap : fn->captureList) {
        visitor.visit(cap);
    }
    bool result = true;
    for (const auto param : fn->params) {
        link_param(visitor, param);
        visitor.visit(param);
    }
    return result;
}

void link_lambda_body(unsigned long scope_index, LambdaFunction* fn, SymResLinkBody& visitor) {
    auto scope = visitor.table.get_scope_at_index(scope_index);
    auto scope_start_index = scope->start;

    auto prev_in_lamb_scope = visitor.in_lambda_scope;
    visitor.in_lambda_scope = true;

    auto prev_scope_start = visitor.lambda_scope_start;
    visitor.lambda_scope_start = scope_start_index;
    link_seq(visitor, fn->scope);

    visitor.in_lambda_scope = prev_in_lamb_scope;
    visitor.lambda_scope_start = prev_scope_start;
}

bool link_full(LambdaFunction* fn, SymResLinkBody& visitor) {
    auto scope_index = visitor.table.scope_start_index();
    const auto result = link_params_and_caps(fn, visitor);
    // parameters with no types, set to void types
    // otherwise we crash on nullptr, after resolving parameters
    for (const auto param : fn->params) {
        if (!param->type) {
            param->type = TypeLoc(visitor.getTypeBuilder().getVoidType(), param->encoded_location());
        }
    }
    link_lambda_body(scope_index, fn, visitor);
    visitor.table.scope_end();
    return result;
}

void copy_func_params_types(
        const TypeBuilder& tyBuilder,
        const std::vector<FunctionParam*>& from_params,
        std::vector<FunctionParam*>& to_params,
        ASTAllocator& allocator,
        ASTDiagnoser& diagnoser,
        Value* debug_value
) {
    // if user gives way too many parameters in lambda function, more than the actual function type
    // we set excessive parameters' type to void
    if(to_params.size() > from_params.size()) {
        diagnoser.error(debug_value) << "Lambda function type expects " << std::to_string(from_params.size()) << " parameters however given " << std::to_string(to_params.size());
        // set rest of the parameters of lambda function to void type
        // we've already given error, this avoids crashing on nullptr in this visitor
        auto s = from_params.size();
        const auto total = to_params.size();
        while (s < total) {
            to_params[s]->type = TypeLoc(tyBuilder.getVoidType(), to_params[s]->encoded_location());
            s++;
        }
        // continue on, so rest of the parameters, get their type
        // this is important, because if type remains null, we crash on it
    }
    auto total = from_params.size();
    auto start = 0;
    while(start < total) {
        const auto from_param = from_params[start];
        bool verify_type = true;
        if(start >= to_params.size()) {
            // copying since user didn't include the parameter
            to_params.emplace_back(from_param->copy(allocator));
            verify_type = false;
        }
        const auto to_param = to_params[start];
        if(!to_param || !to_param->type || to_param->is_implicit() || from_param->is_implicit()) {
            const auto copied = to_param;
            if(!to_param->type) {
                to_param->type = from_param->type;
            }
            if(!to_param->defValue && from_param->defValue) {
                to_param->defValue = from_param->defValue;
            }
            to_param->attrs = from_param->attrs;
            // TODO: assigning a name to a parameter may not have asked for
            //  this would cause a symbol in the scope that user doesn't know about
            //  we should keep this name empty or make an attribute for unused parameter
            copied->name = to_param->name;
        } else if(verify_type) {
            // user gave the type. A still-generic expected type is checked
            // again after instantiation, where the concrete argument is known;
            // rejecting it here would reject every lambda passed to a generic
            // callback signature (`func <T> f(cb : (x : &mut T) => void)`).
            assert(to_param->type != nullptr);
            if(!from_param->type->is_same(to_param->type) &&
               !type_mentions_generic_param(from_param->type)) {
                diagnoser.error("Lambda function parameter type mismatch", to_param);
            }
        }
        start++;
    }
}

bool link_lambda(
        const TypeBuilder& tyBuilder,
        LambdaFunction* func,
        ASTAllocator& allocator,
        ASTDiagnoser& diagnoser,
        FunctionType* func_type
) {
    auto& params = func->params;
    auto& returnType = func->returnType;
    copy_func_params_types(tyBuilder, func_type->params, params, allocator, diagnoser, func);
    if(!returnType) {
        returnType = func_type->returnType;
    } else if(!returnType->is_same(func_type->returnType) &&
              !type_mentions_generic_param(func_type->returnType)) {
        diagnoser.error((Value*) func) << "Lambda function type expected return type to be " << func_type->returnType->representation() << " but got lambda with return type " << returnType->representation();
    }
    func->setIsCapturing(func_type->isCapturing());
    return true;
}

FunctionType* get_func_type_from_exp_type(BaseType* type) {
    switch(type->kind()) {
        case BaseTypeKind::Function:
            return (FunctionType*) type;
        case BaseTypeKind::CapturingFunction:
            return type->as_capturing_func_type_unsafe()->func_type->as_function_type();
        case BaseTypeKind::Reference:
            return get_func_type_from_exp_type(type->as_reference_type_unsafe()->type);
        default:
            return nullptr;
    }
}

// Build the type-level capture environment for a lambda. The runtime closure
// struct is still generated by MIR lowering; this witness mirrors its fields so
// auto traits and `'static` bounds can reason about what the closure captures.
static void build_lambda_capture_env(LambdaFunction* lambda, ASTAllocator& allocator) {
    if (lambda == nullptr || lambda->capture_env) return;
    auto* env = new (allocator.allocate<StructDefinition>()) StructDefinition(
        chem::string_view(), lambda->get_parent(), lambda->encoded_location());
    for (CapturedVariable* cap : lambda->captureList) {
        if (cap == nullptr || cap->known_type() == nullptr) continue;
        auto* field = new (allocator.allocate<StructMember>()) StructMember(
            cap->name, {cap->known_type(), cap->encoded_location()}, nullptr,
            env, cap->encoded_location());
        env->insert_variable_no_check(field);
    }
    lambda->capture_env = TypeLoc(env->known_type(), lambda->encoded_location());
}

static bool async_lambda_backend_lowers(SymbolResolver& linker) {
    if (linker.comptime_scope.backend_context == nullptr) return false;
    const auto name = linker.comptime_scope.backend_context->name();
    return name == "C" || name == "LLVM";
}

static bool async_lambda_protocol_in_scope(SymbolResolver& linker) {
    return linker.find(chem::string_view("core")) != nullptr
        || linker.find(chem::string_view("async")) != nullptr;
}

static bool lambda_lifetime_is_static(chem::string_view name) {
    return name == "static" || name == "'static";
}

// Does a type carry a non-'static reference directly, through a generic
// lifetime argument, or through an aggregate field? Mirrors the async
// declaration lifetime rule so an async closure with a borrowed capture cannot
// be mis-typed as an owning `FutureHandle<'static, T>`.
static bool lambda_type_carries_borrow(
        BaseType* type,
        std::unordered_set<MembersContainer*>& visiting,
        unsigned depth = 0) {
    if (type == nullptr || depth > 8) return false;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr) canonical = type;
    switch (canonical->kind()) {
        case BaseTypeKind::Reference: {
            const auto lt = canonical->as_reference_type_unsafe()->lifetime;
            return lt.empty() || !lambda_lifetime_is_static(lt);
        }
        case BaseTypeKind::Pointer:
            return false;
        case BaseTypeKind::Array:
            return lambda_type_carries_borrow(
                const_cast<BaseType*>(
                    canonical->as_array_type_unsafe()->elem_type.getType()),
                visiting, depth + 1);
        case BaseTypeKind::CapturingFunction:
            return true;
        case BaseTypeKind::Generic: {
            auto* gen = canonical->as_generic_type_unsafe();
            for (chem::string_view lt : gen->lifetime_args) {
                if (!lt.empty() && !lambda_lifetime_is_static(lt)) return true;
            }
            for (auto& arg : gen->types) {
                if (lambda_type_carries_borrow(
                        const_cast<BaseType*>(arg.getType()), visiting,
                        depth + 1)) {
                    return true;
                }
            }
            auto* container = canonical->get_members_container();
            if (container != nullptr && gen->lifetime_args.empty()) {
                if (container->generic_parent != nullptr) {
                    if (!container->generic_parent->lifetime_params.empty()) {
                        return true;
                    }
                } else if (container->kind() == ASTNodeKind::StructDecl &&
                           !container->as_struct_def_unsafe()->lifetime_params.empty()) {
                    return true;
                }
            }
            break;
        }
        default:
            break;
    }
    auto* container = canonical->get_members_container();
    if (container == nullptr || !visiting.insert(container).second) return false;
    if (container->kind() == ASTNodeKind::StructDecl &&
        !container->as_struct_def_unsafe()->lifetime_params.empty()) {
        return true;
    }
    if (container->generic_parent != nullptr &&
        !container->generic_parent->lifetime_params.empty()) {
        return true;
    }
    for (BaseDefMember* member : container->variables()) {
        if (member == nullptr || member->kind() != ASTNodeKind::StructMember) continue;
        auto* field = member->as_struct_member_unsafe();
        if (field != nullptr && lambda_type_carries_borrow(
                const_cast<BaseType*>(field->type.getType()), visiting,
                depth + 1)) {
            return true;
        }
    }
    return false;
}

static chem::string_view async_lambda_future_lifetime(LambdaFunction* lambda,
                                                      BaseType* inner) {
    std::unordered_set<MembersContainer*> visiting;
    if (lambda_type_carries_borrow(inner, visiting)) {
        return chem::string_view("elided");
    }
    for (FunctionParam* param : lambda->params) {
        if (param != nullptr && lambda_type_carries_borrow(
                const_cast<BaseType*>(param->type.getType()), visiting)) {
            return chem::string_view("elided");
        }
    }
    for (CapturedVariable* cap : lambda->captureList) {
        if (cap == nullptr) continue;
        if (cap->capture_by_ref) return chem::string_view("elided");
        if (lambda_type_carries_borrow(
                const_cast<BaseType*>(cap->known_type()), visiting)) {
            return chem::string_view("elided");
        }
    }
    return chem::string_view("static");
}

static bool is_future_handle_ast_type(BaseType* type) {
    if (type == nullptr) return false;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr || canonical->kind() != BaseTypeKind::Generic) return false;
    auto* gen = canonical->as_generic_type_unsafe();
    ASTNode* linked = gen->referenced != nullptr ? gen->referenced->linked : nullptr;
    return linked != nullptr && linked->kind() == ASTNodeKind::StructDecl &&
           linked->as_extendable_members_container_unsafe()->name_view() ==
               chem::string_view("FutureHandle");
}

/**
 * Rewrite an async closure's source return type `T` into `FutureHandle<'a, T>`
 * exactly like `visit_func_decl` does for a named async function. The lambda
 * body keeps producing the inner `T`; all return checks use
 * `FunctionTypeBody::inner_return_type`.
 */
static void wrap_async_lambda_return(LambdaFunction* lambda,
                                     SymbolResolver& linker,
                                     ASTAllocator& allocator,
                                     ASTDiagnoser& diagnoser) {
    if (lambda == nullptr || !lambda->isAsync()) return;
    if (!async_lambda_backend_lowers(linker)) return;
    if (!async_lambda_protocol_in_scope(linker)) return;
    if (linker.find(chem::string_view("async")) == nullptr) {
        diagnoser.error(lambda)
            << "async closures require the `async` library; add `import async` to this module";
        return;
    }
    auto& future_handle = linker.coreNodes.async.future_handle;
    if (future_handle == nullptr || !lambda->returnType) return;
    BaseType* current = const_cast<BaseType*>(lambda->returnType.getType());
    if (is_future_handle_ast_type(current)) {
        if (!lambda->async_future_lifetime_checked) {
            lambda->async_future_lifetime_checked = true;
            auto* gen = current->canonical()->as_generic_type_unsafe();
            BaseType* inner = gen != nullptr && !gen->types.empty()
                ? const_cast<BaseType*>(gen->types[0].getType()) : nullptr;
            const chem::string_view required =
                async_lambda_future_lifetime(lambda, inner);
            bool static_target = true;
            if (gen != nullptr) {
                for (chem::string_view lt : gen->lifetime_args) {
                    if (!lt.empty() && !lambda_lifetime_is_static(lt)) {
                        static_target = false;
                        break;
                    }
                }
            }
            if (required == "elided" && static_target) {
                diagnoser.error(lambda).with_code("SAFE-LIFE-004")
                    << "an async closure whose captures borrow non-'static storage "
                       "cannot produce FutureHandle<'static, T>; use an elided "
                       "lifetime target";
            }
        }
        return;
    }

    const auto loc = lambda->returnType.getLocation();
    auto inner = lambda->returnType;
    if (current != nullptr && current->canonical()->kind() == BaseTypeKind::Void &&
        linker.coreNodes.async.unit != nullptr) {
        auto unit_linked = new (allocator.allocate<LinkedType>())
            LinkedType(linker.coreNodes.async.unit);
        inner = TypeLoc(unit_linked, loc);
    }
    auto linked = new (allocator.allocate<LinkedType>()) LinkedType(future_handle);
    std::vector<TypeLoc> args;
    args.emplace_back(inner);
    std::vector<chem::string_view> lifetime_args;
    lifetime_args.push_back(async_lambda_future_lifetime(
        lambda, const_cast<BaseType*>(inner.getType())));
    auto generic = new (allocator.allocate<GenericType>())
        GenericType(linked, std::move(args), std::move(lifetime_args));
    lambda->returnType = TypeLoc(generic, loc);
    lambda->data.is_async = true;
    lambda->setIsAsync(true);
}

static bool capturing_target_is_async(CapturingFunctionType* cap) {
    if (cap == nullptr || cap->call_kind_value() != CaptureCallKind::FnOnce) {
        return false;
    }
    FunctionType* ft = cap->get_func_type();
    return ft != nullptr && ft->returnType &&
           is_future_handle_ast_type(
               const_cast<BaseType*>(ft->returnType.getType()));
}

void SymResLinkBody::VisitLambdaFunction(LambdaFunction* lambVal) {

    auto& scope = lambVal->scope;
    auto& returnType = lambVal->returnType;
    auto& data = lambVal->data;
    auto& params = lambVal->params;
    auto& captureList = lambVal->captureList;

    // set the current function type
    auto prev_func_type = current_func_type;
    current_func_type = lambVal;

    const auto canonical_exp = expected_type ? expected_type->canonical() : nullptr;
    auto func_type = canonical_exp ? get_func_type_from_exp_type(canonical_exp) : nullptr;

    if(!func_type) {

        // linking params and their types
        auto result = link_full(lambVal, *this);

        if (lambVal->returnType == nullptr) {
#ifdef DEBUG
            diagnoser.info("deducing lambda function type by visiting body", (Value*) lambVal);
#endif

            // finding return type
            auto retType = find_return_type(scope.nodes);

            auto& typeBuilder = getTypeBuilder();
            returnType = {retType ? retType : typeBuilder.getVoidType(), lambVal->get_location()};
        }

        if(result) {
            data.signature_resolved = true;
        }

    } else {

        if(!params.empty()) {
            auto& param = params[0];
            if((param->name == "self" || param->name == "this") && (!param->type || param->type->kind() == BaseTypeKind::Void)) {
                param->type = func_type->params[0]->type;
            }
        }

        // start the scope
        auto scope_index = table.scope_start_index();

        // link parameter and captured variables (only the ones user gave)
        const auto result = link_params_and_caps(lambVal, *this);
        if(result) {
            data.signature_resolved = true;
        }

        // An explicit callable target spells the async call result
        // (`... => FutureHandle<T>`). Wrap the lambda's source `T` before
        // `link_lambda` compares the signatures; the body still returns `T`
        // because every return check unwraps the handle.
        if (lambVal->isAsync() && func_type->returnType &&
            is_future_handle_ast_type(
                const_cast<BaseType*>(func_type->returnType.getType()))) {
            wrap_async_lambda_return(lambVal, linker, getAstAllocator(), diagnoser);
            if (lambVal->returnType) visit(lambVal->returnType);
        }

        // will also create parameters that don't exist, assign types to parameters not given
        // assigned types won't be visited (assumed linked)
        link_lambda(getTypeBuilder(), lambVal, getAstAllocator(), diagnoser, func_type);

        // link the body
        link_lambda_body(scope_index, lambVal, *this);

        // end the scope, which drops both (parameters and any symbols in lambda body)
        table.scope_end();

    }

    // The lambda body has been linked against the source result type. Turn an
    // async closure's declared return into the `FutureHandle<T>` call result
    // before building its callable/capture type and the MIR ramp.
    if (lambVal->isAsync()) {
        wrap_async_lambda_return(lambVal, linker, getAstAllocator(), diagnoser);
        if (lambVal->returnType) visit(lambVal->returnType);
    }

    if(captureList.empty()) {

        if(canonical_exp) {
            const auto capFunc = canonical_exp->get_cap_func_type();
            if(capFunc) {
                if (lambVal->isAsync() &&
                    capFunc->call_kind_value() != CaptureCallKind::FnOnce) {
                    diagnoser.error(lambVal)
                        << "an async closure must be called through FnOnce";
                }
                if (lambVal->isAsync()) {
                    const_cast<CapturingFunctionType*>(capFunc)->async_closure = true;
                }
                if (!lambVal->isAsync() && !captureList.empty() &&
                    capturing_target_is_async(const_cast<CapturingFunctionType*>(capFunc))) {
                    diagnoser.error(lambVal)
                        << "a synchronous capturing closure cannot satisfy an async FnOnce target";
                }
                lambVal->setIsCapturing(true);
                if (capFunc->instance_type) {
                    lambVal->capture_instance_type =
                        const_cast<BaseType*>(capFunc->instance_type.getType());
                }
            }
        }

    } else {

        if(canonical_exp) {
            const auto capFunc = canonical_exp->get_cap_func_type();
            if(capFunc == nullptr) {
                diagnoser.error("the lambda function type is not capturing", lambVal);
            } else {
                if (lambVal->isAsync() &&
                    capFunc->call_kind_value() != CaptureCallKind::FnOnce) {
                    diagnoser.error(lambVal)
                        << "a capturing async closure owns its capture environment and must be called through FnOnce";
                }
                if (lambVal->isAsync()) {
                    const_cast<CapturingFunctionType*>(capFunc)->async_closure = true;
                }
                if (!lambVal->isAsync() && !captureList.empty() &&
                    capturing_target_is_async(const_cast<CapturingFunctionType*>(capFunc))) {
                    diagnoser.error(lambVal)
                        << "a synchronous capturing closure cannot satisfy an async FnOnce target";
                }
                if (capFunc->instance_type) {
                    lambVal->capture_instance_type =
                        const_cast<BaseType*>(capFunc->instance_type.getType());
                }
            }
        }

        for (const auto captured: captureList) {
            if (captured->capture_by_ref) {
                continue;
            }
            // we have to allocate an identifier to mark it moved
            // maybe design for this should change a little
            // TODO: this identifier doesn't allow us to check if value has been moved prior
            // because is_moved is used to check
            const auto identifier = new(getAstAllocator().allocate<VariableIdentifier>()) VariableIdentifier(
                    captured->name, captured->encoded_location(), false
            );
            identifier->linked = captured->linked;
            identifier->setType(captured->linked->known_type());
        }

        lambVal->setIsCapturing(true);

    }

    build_lambda_capture_env(lambVal, getAstAllocator());

    // A capturing lambda passed to a generic `Fn`/`FnMut`/`FnOnce` bound gets
    // the concrete callable type (default instance + capture witness), so the
    // generic argument `F` is not just the raw function pointer.
    if (!captureList.empty() && canonical_exp != nullptr &&
        canonical_exp->kind() == BaseTypeKind::CapturingFunction) {
        auto* expected_cap = canonical_exp->as_capturing_func_type_unsafe();
        if (expected_cap->from_generic_bound) {
            BaseType* instance = expected_cap->instance_type
                ? const_cast<BaseType*>(expected_cap->instance_type.getType())
                : default_function_instance_type(linker);
            if (instance != nullptr) {
                const CaptureCallKind kind = lambVal->isAsync()
                    ? CaptureCallKind::FnOnce
                    : expected_cap->call_kind_value();
                auto* inferred = new (getAstAllocator().allocate<CapturingFunctionType>())
                    CapturingFunctionType(expected_cap->func_type,
                                          TypeLoc(instance, lambVal->encoded_location()),
                                          lambVal->capture_env,
                                          kind);
                inferred->async_closure = lambVal->isAsync();
                lambVal->setType(inferred);
                lambVal->capture_instance_type = instance;
                if (kind == CaptureCallKind::FnOnce) {
                    lambVal->inferred_capture_target = true;
                    lambVal->capture_target_once = true;
                }
            }
        }
    }

    // verify has return against the async body result, not the rewritten
    // FutureHandle<T> call result
    BaseType* check_ret = lambVal->isAsync()
        ? lambVal->inner_return_type() : const_cast<BaseType*>(returnType.getType());
    bool needs_return = check_ret != nullptr;
    if (needs_return) {
        const auto check_canon = check_ret->canonical();
        if (check_canon->kind() == BaseTypeKind::Void) {
            needs_return = false;
        } else {
            const auto linked = check_ret->linked_node();
            if (linked != nullptr && linked->kind() == ASTNodeKind::StructDecl &&
                linked->as_struct_def_unsafe()->name_view() == chem::string_view("Unit")) {
                needs_return = false;
            }
        }
    }
    if (needs_return) {
        verify_has_return(diagnoser, lambVal->scope, lambVal->encoded_location());
    }

    // restore the previous function type
    current_func_type = prev_func_type;

}

void SymResLinkBody::VisitNegativeValue(NegativeValue* negValue) {
    visit(negValue->getValue());
    if(negValue->getValue()) {
        instantiate_generic_impls_for(
            generic_instantiator, negValue->getValue(), nullptr,
            chem::string_view(), negValue->encoded_location()
        );
    }
    // determine type for negative value
    negValue->determine_type(getTypeBuilder(), getCoreNodes(), getImplsIndex(), diagnoser);
}

void SymResLinkBody::VisitUnsafeValue(UnsafeValue* value) {
    const auto prev = safe_context;
    safe_context = false;
    visit(value->getValue(), expected_type);
    safe_context = prev;
    value->setType(value->getValue()->getType());
}

void SymResLinkBody::VisitAwaitExpression(AwaitExpression* value) {
    visit(value->getInner(), expected_type);
    auto inner_type = value->getInner()->getType();
    if(inner_type == nullptr) {
        value->setAwaitResultType(getTypeBuilder().getVoidType());
        return;
    }
    // Lazy protocol: when the operand is a compiler-generated `FutureHandle<T>`
    // (an async call on a lowering backend), `await e` resolves to the inner
    // `T` rather than the handle (design Section 4.4 / 16.6). Otherwise `await`
    // is the eager/bootstrap transparent wrapper and yields the operand itself.
    if(inner_type->kind() == BaseTypeKind::Generic) {
        auto gen = inner_type->as_generic_type_unsafe();
        auto linked = gen->referenced != nullptr ? gen->referenced->linked : nullptr;
        if(linked != nullptr && linked->kind() == ASTNodeKind::StructDecl
           && linked->as_extendable_members_container_unsafe()->name_view() == "FutureHandle"
           && !gen->types.empty()) {
            value->setAwaitResultType(const_cast<BaseType*>(gen->types[0].getType()));
            return;
        }
    }
    value->setAwaitResultType(inner_type);
}

void SymResLinkBody::VisitNewValue(NewValue* value) {
    visit(value->value);
    // type determined at symbol resolution must be set
    value->ptr_type.type = value->value->getType();
}

void SymResLinkBody::VisitTypeInsideValue(TypeInsideValue* value) {
    // TODO: we do not need to visit type inside value
    // because its created on demand by the generic instantiator
    visit(value->type, value->encoded_location());
}

void SymResLinkBody::VisitNewTypedValue(NewTypedValue* value) {
    visit(value->type);
}

void SymResLinkBody::VisitPlacementNewValue(PlacementNewValue* value) {
    visit(value->pointer);
    visit(value->value);
    // `new (p) T` constructs into caller-supplied raw storage; the pointer must
    // be valid, aligned and large enough for T.
    check_raw_pointer_access(
        value->pointer, value,
        "placement new through a raw pointer requires an unsafe boundary"
    );
    // type of the value determined at symbol resolution must be set
    value->ptr_type.type = value->value->getType();
}


void SymResLinkBody::VisitNotValue(NotValue* value) {
    visit(value->getValue());
    if(value->getValue()) {
        instantiate_generic_impls_for(
            generic_instantiator, value->getValue(), nullptr,
            chem::string_view(), value->encoded_location()
        );
    }
    // determine the type of not value
    value->determine_type(diagnoser, getCoreNodes(), getImplsIndex());
}

void SymResLinkBody::VisitBitwiseNot(BitwiseNot* value) {
    visit(value->getValue());
    if(value->getValue()) {
        instantiate_generic_impls_for(
            generic_instantiator, value->getValue(), nullptr,
            chem::string_view(), value->encoded_location()
        );
    }
    // determine the type of bitwise not value
    value->determine_type(diagnoser, getCoreNodes(), getImplsIndex());
}

void SymResLinkBody::VisitPatternMatchExpr(PatternMatchExpr* expr) {
    // currently we emplace a void type
    // as expression is only used as a statement
    auto& typeBuilder = getTypeBuilder();
    expr->setType(typeBuilder.getVoidType());
    // linking pattern match expression
    const auto expression = expr->expression;
    auto& elseExpression = expr->elseExpression;
    if (elseExpression.kind == PatternElseExprKind::Unreachable &&
        safe_context && !elseExpression.is_unsafe) {
        diagnoser.error(expr).with_code("SAFE-UNSAFE-002")
            << "unreachable in a pattern else requires 'unsafe'";
    }
    auto& param_names = expr->param_names;
    // we use a reference to void type here, because user can dereference a pointer in the expression
    // we shouldn't error out when de-referencing a destructible struct (which we do)
    // NOTE: heap-allocated: it may be stored as a value's expected type during
    // linking and must outlive this stack frame
    auto* dummy_ref = new ReferenceType(typeBuilder.getVoidType(), !expr->is_const);
    if(expr->is_tuple) {
        visit(expression, nullptr);
        if(expression == nullptr) {
            diagnoser.error("tuple pattern has no value expression", expr);
            return;
        }
        BaseType* value_type = expression->getType();
        if(value_type != nullptr) value_type = value_type->canonical();
        VariablesContainerBase* tuple_container = nullptr;
        if(value_type != nullptr && value_type->kind() == BaseTypeKind::Struct) {
            auto* tuple_type = value_type->as_struct_type_unsafe();
            if(tuple_type->is_tuple) tuple_container = tuple_type;
        } else if(value_type != nullptr) {
            ASTNode* linked = value_type->get_direct_linked_canonical_node();
            if(linked != nullptr && linked->kind() == ASTNodeKind::StructDecl) {
                auto* tuple_struct = linked->as_struct_def_unsafe();
                if(tuple_struct->is_tuple_struct()) tuple_container = tuple_struct;
            }
        }
        if(tuple_container == nullptr) {
            diagnoser.error(expr) << "tuple destructuring requires a tuple value, found '"
                                  << (value_type != nullptr ? value_type->representation()
                                                            : std::string("unknown"))
                                  << "'";
            return;
        }
        auto tuple_container_of_type = [](BaseType* type) -> VariablesContainerBase* {
            if(type == nullptr) return nullptr;
            type = type->canonical();
            if(type != nullptr && type->kind() == BaseTypeKind::Struct) {
                auto* tuple_type = type->as_struct_type_unsafe();
                return tuple_type->is_tuple ? (VariablesContainerBase*) tuple_type : nullptr;
            }
            ASTNode* linked = type != nullptr ? type->get_direct_linked_canonical_node() : nullptr;
            if(linked != nullptr && linked->kind() == ASTNodeKind::StructDecl) {
                auto* tuple_struct = linked->as_struct_def_unsafe();
                if(tuple_struct->is_tuple_struct()) return tuple_struct;
            }
            return nullptr;
        };
        std::map<std::vector<uint32_t>, VariablesContainerBase*> tuple_levels;
        std::map<std::vector<uint32_t>, std::set<uint32_t>> tuple_level_indices;
        tuple_levels[{}] = tuple_container;
        bool all_flat = true;
        for(const auto nameId : param_names) {
            std::vector<uint32_t> path = nameId->tuple_path;
            if(path.empty()) path.push_back(nameId->tuple_index);
            if(path.size() != 1) all_flat = false;
            nameId->tuple_path = path;
            nameId->tuple_path_types.clear();
            VariablesContainerBase* container = tuple_container;
            std::vector<uint32_t> prefix;
            BaseType* leaf_type = nullptr;
            bool resolved = true;
            for(size_t depth = 0; depth < path.size(); ++depth) {
                const uint32_t index = path[depth];
                auto& elements = container->variables();
                if(index >= elements.size() || elements[index] == nullptr) {
                    diagnoser.error(nameId) << "tuple pattern has no element at index "
                                            << std::to_string(index);
                    resolved = false;
                    break;
                }
                auto* member = elements[index]->as_struct_member_unsafe();
                if(member == nullptr) {
                    diagnoser.error(nameId) << "tuple element " << std::to_string(index)
                                            << " is not a struct-like member";
                    resolved = false;
                    break;
                }
                leaf_type = const_cast<BaseType*>(member->type.getType());
                nameId->tuple_path_types.push_back(leaf_type);
                tuple_level_indices[prefix].insert(index);
                if(depth + 1 < path.size()) {
                    auto* nested = tuple_container_of_type(leaf_type);
                    if(nested == nullptr) {
                        diagnoser.error(nameId)
                            << "nested tuple pattern element is not a tuple";
                        resolved = false;
                        break;
                    }
                    prefix.push_back(index);
                    tuple_levels[prefix] = nested;
                    container = nested;
                }
            }
            if(!resolved) continue;
            nameId->bound_type = leaf_type;
            nameId->tuple_index = path.back();
            if(!nameId->is_wildcard) {
                declare_no_shadow(nameId->identifier, nameId);
            }
        }
        for(auto& [prefix, indices] : tuple_level_indices) {
            auto found = tuple_levels.find(prefix);
            if(found == tuple_levels.end()) continue;
            const auto expected = found->second->variables().size();
            if(indices.size() == expected) continue;
            if(prefix.empty() && all_flat) {
                diagnoser.error(expr) << "tuple pattern has "
                                      << std::to_string(indices.size())
                                      << " names but the value has "
                                      << std::to_string(expected) << " elements";
            } else {
                diagnoser.error(expr) << "tuple pattern arity does not match at a nested level";
            }
        }
        return;
    }
    if(expr->is_array_pattern) {
        visit(expression, nullptr);
        if(expression == nullptr) {
            diagnoser.error("array pattern has no value expression", expr);
            return;
        }
        BaseType* value_type = expression->getType();
        if(value_type != nullptr) value_type = value_type->canonical();
        if(value_type == nullptr) {
            diagnoser.error("array pattern has no value type", expr);
            return;
        }
        BaseType* element_type = nullptr;
        bool slice_view = false;
        uint64_t array_size = 0;
        if(value_type->kind() == BaseTypeKind::Array) {
            auto* array_type = value_type->as_array_type_unsafe();
            if(!array_type->has_array_size() || array_type->elem_type == nullptr) {
                diagnoser.error("array pattern requires a fixed-size array with a known element type", expr);
                return;
            }
            array_size = array_type->get_array_size();
            element_type = array_type->elem_type;
        } else {
            ASTNode* linked = value_type->get_direct_linked_canonical_node();
            if(linked != nullptr && linked->kind() == ASTNodeKind::StructDecl) {
                auto* view = linked->as_struct_def_unsafe();
                const auto name = view->name_view();
                if(name == chem::string_view("span") ||
                   name == chem::string_view("mut_span") ||
                   name == chem::string_view("boxed_slice")) {
                    slice_view = true;
                    if(value_type->kind() == BaseTypeKind::Generic) {
                        auto* generic = value_type->as_generic_type_unsafe();
                        if(!generic->types.empty()) {
                            element_type = const_cast<BaseType*>(generic->types.front().getType());
                        }
                    }
                    if(element_type == nullptr) {
                        auto* data = view->direct_variable(chem::string_view("_data"));
                        BaseType* data_type = data != nullptr ? data->known_type() : nullptr;
                        if(data_type != nullptr) data_type = data_type->canonical();
                        if(data_type != nullptr && data_type->kind() == BaseTypeKind::Pointer) {
                            element_type = data_type->as_pointer_type_unsafe()->type;
                        }
                    }
                }
            }
        }
        if(slice_view) {
            diagnoser.error(expr) << "REMOVED-004: slice patterns are not supported; "
                                     "check view.size() and use get(i)/subview";
            return;
        }
        if(element_type == nullptr) {
            diagnoser.error(expr) << "array patterns require a fixed-size array, found '"
                                  << value_type->representation() << "'";
            return;
        }
        const size_t name_count = param_names.size();
        const int32_t rest = expr->array_rest_index;
        bool has_nested = false;
        for(const auto nameId : param_names) {
            if(nameId->array_path.size() > 1) has_nested = true;
        }
        if(has_nested) {
            if(slice_view) {
                diagnoser.error(expr) << "nested array patterns require a fixed-size array";
                return;
            }
            if(rest >= 0) {
                diagnoser.error(expr) << "rest patterns in nested array patterns are not supported yet";
                return;
            }
            if(value_type->kind() != BaseTypeKind::Array) {
                diagnoser.error(expr) << "nested array patterns require a fixed-size array";
                return;
            }
            auto* root_array = value_type->as_array_type_unsafe();
            std::map<std::vector<uint32_t>, ArrayType*> array_levels;
            std::map<std::vector<uint32_t>, std::set<uint32_t>> array_level_indices;
            array_levels[{}] = root_array;
            for(const auto nameId : param_names) {
                std::vector<uint32_t> path = nameId->array_path;
                if(path.empty()) path.push_back(nameId->array_index);
                nameId->array_path = path;
                nameId->array_path_types.clear();
                auto* current = root_array;
                std::vector<uint32_t> prefix;
                BaseType* leaf_type = nullptr;
                bool resolved = true;
                for(size_t depth = 0; depth < path.size(); ++depth) {
                    const uint32_t index = path[depth];
                    if(!current->has_array_size() || index >= current->get_array_size()) {
                        diagnoser.error(nameId) << "array pattern has no element at index "
                                                << std::to_string(index);
                        resolved = false;
                        break;
                    }
                    BaseType* element = current->elem_type;
                    nameId->array_path_types.push_back(element);
                    array_level_indices[prefix].insert(index);
                    if(depth + 1 < path.size()) {
                        BaseType* canonical = element != nullptr ? element->canonical() : nullptr;
                        if(canonical == nullptr || canonical->kind() != BaseTypeKind::Array ||
                           !canonical->as_array_type_unsafe()->has_array_size()) {
                            diagnoser.error(nameId)
                                << "nested array pattern element is not a fixed-size array";
                            resolved = false;
                            break;
                        }
                        prefix.push_back(index);
                        current = canonical->as_array_type_unsafe();
                        array_levels[prefix] = current;
                    } else {
                        leaf_type = element;
                    }
                }
                if(!resolved) continue;
                nameId->bound_type = leaf_type;
                nameId->array_index = path.back();
                nameId->array_index_from_end = false;
                if(!nameId->is_wildcard) {
                    declare_no_shadow(nameId->identifier, nameId);
                }
            }
            for(auto& [prefix, indices] : array_level_indices) {
                auto found = array_levels.find(prefix);
                if(found == array_levels.end() || !found->second->has_array_size()) continue;
                const auto expected = found->second->get_array_size();
                if(indices.size() == expected) continue;
                diagnoser.error(expr) << "array pattern arity does not match at a nested level";
            }
            return;
        }
        if(slice_view) {
            if(rest >= 0 && static_cast<size_t>(rest) > name_count) {
                diagnoser.error("array pattern has an invalid '..' position", expr);
                return;
            }
            for(size_t i = 0; i < name_count; ++i) {
                const auto nameId = param_names[i];
                nameId->bound_type = element_type;
                if(rest >= 0 && i >= static_cast<size_t>(rest)) {
                    // A slice length is only known at runtime. The pattern
                    // condition checks `size >= name_count`, so the trailing
                    // names can be addressed as `size - offset`.
                    nameId->array_index = static_cast<uint32_t>(name_count - i);
                    nameId->array_index_from_end = true;
                } else {
                    nameId->array_index = static_cast<uint32_t>(i);
                    nameId->array_index_from_end = false;
                }
                if(!nameId->is_wildcard) {
                    declare_no_shadow(nameId->identifier, nameId);
                }
            }
            return;
        }
        if(rest < 0) {
            if(array_size != name_count) {
                diagnoser.error(expr) << "array pattern has "
                                      << std::to_string(name_count)
                                      << " names but the value has "
                                      << std::to_string(array_size) << " elements";
                return;
            }
        } else {
            if(static_cast<size_t>(rest) > name_count) {
                diagnoser.error("array pattern has an invalid '..' position", expr);
                return;
            }
            if(array_size < name_count) {
                diagnoser.error(expr) << "array pattern needs at least "
                                      << std::to_string(name_count)
                                      << " elements but the value has "
                                      << std::to_string(array_size);
                return;
            }
        }
        for(size_t i = 0; i < name_count; ++i) {
            size_t source_index = i;
            if(rest >= 0 && i >= static_cast<size_t>(rest)) {
                source_index = static_cast<size_t>(array_size) - (name_count - i);
            }
            const auto nameId = param_names[i];
            nameId->bound_type = element_type;
            nameId->array_index = static_cast<uint32_t>(source_index);
            if(!nameId->is_wildcard) {
                declare_no_shadow(nameId->identifier, nameId);
            }
        }
        return;
    }
    visit(expression, dummy_ref);
    if (expression != nullptr) {
        // A `GenericType` payload in a generic body may not be materialized yet
        // (a field's declared type is materialized when its declaration is
        // visited, which can be later than this pattern). Materialize it when
        // its arguments are already concrete; otherwise `var Some(v) = opt`
        // binds the declaration's own parameter (`T`) instead of the argument.
        BaseType* t = expression->getType();
        if (t != nullptr && t->kind() == BaseTypeKind::Generic) {
            auto* gen = t->as_generic_type_unsafe();
            ASTNode* gen_linked = gen->referenced != nullptr ? gen->referenced->linked : nullptr;
            if (gen_linked != nullptr && gen_linked->kind() == ASTNodeKind::GenericVariantDecl) {
                bool concrete = true;
                for (const auto& arg : gen->types) {
                    if (type_mentions_generic_param(arg.getType())) {
                        concrete = false;
                        break;
                    }
                }
                if (concrete) {
                    gen->instantiate(generic_instantiator, expr->encoded_location(),
                                     InstantiationRequirement::SignatureFinalization);
                }
            }
        }
    }
    const auto child_member = expr->find_member_from_expr(getAstAllocator(), diagnoser);
    if(!child_member) {
        return;
    }
    // set the member, so we don't need to resolve it again
    expr->member = child_member;
    auto& params = child_member->values;
    if(elseExpression.kind == PatternElseExprKind::DefValue && param_names.size() != 1) {
        diagnoser.error("must destructure one member for default value to work", expr);
        return;
    }
    if(expr->destructure_by_name) {
        for (const auto nameId: param_names) {
            auto found = params.find(nameId->identifier);
            if (found == params.end()) {
                diagnoser.error("couldn't find parameter in variant member", nameId);
            } else {
                nameId->member_param = found->second;
                // we declare this id, so anyone can link with it
                declare_no_shadow(nameId->identifier, nameId);
            }
        }
    } else {
        auto begin = params.begin();
        auto end = params.end();
        for (const auto nameId: param_names) {
            if(begin == end) {
                diagnoser.error("couldn't resolve the parameter by index", nameId);
                continue;
            } else {
                nameId->member_param = begin->second;
                // we declare this id, so anyone can link with it
                declare_no_shadow(nameId->identifier, nameId);
            }
            begin++;
        }
    }
    auto& elseVal = elseExpression.value;
    if (elseVal) {
        visit(elseVal);
        return;
    }
}

void SymResLinkBody::VisitSizeOfValue(SizeOfValue* value) {
    visit(value->for_type);
    // `void` is incomplete: it has no size at all. Without this check `sizeof(void)` silently
    // produced a bogus number (the C backend emits a bare `sizeof(void)`, which is a GNU
    // extension that evaluates to 1)
    if(value->for_type->canonical()->kind() == BaseTypeKind::Void) {
        diagnoser.error("cannot take the size of the void type, it has no size", value->for_type.encoded_location());
    }
}

void SymResLinkBody::VisitAlignOfValue(AlignOfValue* value) {
    visit(value->for_type);
    if(value->for_type->canonical()->kind() == BaseTypeKind::Void) {
        diagnoser.error("cannot take the alignment of the void type, it has no alignment", value->for_type.encoded_location());
    }
}

void SymResLinkBody::VisitOffsetOfValue(OffsetOfValue* value) {
    visit(value->for_type);
}

// the value node produced by a scope, which for a value scope is the value of its
// last statement (a nested if statement in the else position is followed down)
static Value* scope_value_node(Scope& scope) {
    if(scope.nodes.empty()) {
        return nullptr;
    }
    return Value::get_first_value_from_value_node(scope.nodes.back());
}

void SymResLinkBody::VisitIfValue(IfValue* value) {
    VisitIfStmt(&value->stmt);

    // we never reach this point if the statement is compile time
    // maybe type emplacement should also take place above
    auto last_val = value->stmt.get_value_node();
    if(last_val) {
        value->setType(last_val->getType());
    } else {
        diagnoser.error("expected a single value node for the if value", value);
        return;
    }

    // every branch of an `if` used as a value must produce a value of the same type,
    // otherwise the branches are joined into a result type that doesn't represent any
    // of them
    const auto branch_type = last_val->getType();
    if(branch_type == nullptr) {
        return;
    }
    const auto check_branch = [this, branch_type](Value* branch_val) {
        if(branch_val == nullptr || branch_val->getType() == nullptr) {
            return;
        }
        const auto branch_value_type = branch_val->getType();
        if(branch_value_type->is_same(branch_type)) {
            return;
        }
        // an implicit conversion (or an implicit constructor) into the branch type is
        // allowed, the same way it would be for a variable declaration
        if(branch_type->satisfies(branch_val, false) || branch_type->implicit_constructor_for(branch_val) != nullptr) {
            return;
        }
        diagnoser.error("all branches of an if expression must produce a value of the same type", branch_val);
    };
    check_branch(scope_value_node(value->stmt.ifBody));
    for(auto& elif : value->stmt.elseIfs) {
        check_branch(scope_value_node(elif.second));
    }
    if(value->stmt.elseBody.has_value()) {
        check_branch(scope_value_node(value->stmt.elseBody.value()));
    }

}

void SymResLinkBody::VisitSwitchValue(SwitchValue* value) {
    VisitSwitchStmt(&value->stmt);

    // setting types for the given switch
    const auto node = value->stmt.get_value_node();
    if(node) {
        value->setType(node->getType());
    } else {
        value->setType(getErroredType());
        diagnoser.error("expected a single value node for the switch value", value);
        return;
    }

    if(!value->stmt.attrs.operating_on_closed_value && !value->stmt.has_default_case()) {
        // we can check for closed enums and allow it some day
        diagnoser.error("switch value must always have a default case", value);
    }


}

void SymResLinkBody::VisitLoopValue(LoopValue* value) {
    VisitLoopBlock(&value->stmt);
    // determine type of loop value
    const auto first = value->stmt.get_first_broken();
    if(first) {
        value->setType(first->getType());
    } else {
        value->setType(getErroredType());
    }
}

void SymResLinkBody::VisitStringValue(StringValue* strValue) {
    const auto type = expected_type;
    if (type && type->kind() == BaseTypeKind::Array) {
        strValue->is_array = true;
        auto arrayType = (ArrayType*) (type);
        if (arrayType->get_array_size() >= strValue->value.size()) {
            // array is large enough to hold the literal; an exact fit means the
            // literal has no trailing null terminator (valid, like C char[N]="...")
            strValue->length = (unsigned int) arrayType->get_array_size();
        } else if (arrayType->has_no_array_size()) {
            strValue->length = strValue->value.size() + 1; // adding 1 for the last /0
        } else {
            // fixed-size array is too small to hold the string literal; report it
            // as a diagnostic instead of throwing (which crashes the compiler)
            const auto literal_len = strValue->value.size();
            const auto array_len = arrayType->get_array_size();
            diagnoser.error(strValue)
                << "string literal of length " << std::to_string(literal_len).c_str()
                << " does not fit in a fixed-size array of length " << std::to_string(array_len).c_str()
                << " (literal: \""
                << chem::string_view(strValue->value.data(), strValue->value.size()) << "\")";
            strValue->length = (unsigned int) literal_len + 1;
        }
    }
}

// An unsafe function is an explicit boundary and may establish a type
// invariant that private fields protect. Generic free functions are represented
// by a GenericFuncDecl whose master implementation carries `unsafe`.
static bool is_unsafe_current_function(FunctionTypeBody* fn_type) {
    if (fn_type == nullptr) return false;
    if (auto* fn = fn_type->as_function()) return fn->is_unsafe();
    ASTNode* parent = fn_type->get_parent();
    if (parent != nullptr && parent->kind() == ASTNodeKind::GenericFuncDecl) {
        return parent->as_gen_func_decl_unsafe()->master_impl->is_unsafe();
    }
    return false;
}

bool isParentMethodOf(FunctionDeclaration* decl, StructValue* structVal) {
    // if(!decl->is_constructor_fn()) return false;
    const auto p = decl->parent();
    const auto other_p = structVal->linked_extendable();
    switch(p->kind()) {
        case ASTNodeKind::GenericStructDecl:
            return p->as_gen_struct_def_unsafe()->master_impl == other_p;
        case ASTNodeKind::GenericVariantDecl:
            return p->as_gen_variant_decl_unsafe()->master_impl == other_p;
        case ASTNodeKind::GenericUnionDecl:
            return p->as_gen_union_decl_unsafe()->master_impl == other_p;
        default:
            return p == other_p;
    }
}

void SymResLinkBody::VisitStructValue(StructValue* structValue) {
    // load the expected type before hand
    const auto exp_type = expected_type;
    const auto refType = structValue->getRefType();
    if(refType) {
        visit(refType, structValue->encoded_location());
    } else {
        if(!exp_type) {
            diagnoser.error("unnamed struct value cannot link without a type", structValue);
            structValue->setType(new (getAstAllocator().allocate<StructType>()) StructType("", nullptr, structValue->encoded_location()));
            return;
        }
        const auto canon = exp_type->canonical();
        if(canon->kind() == BaseTypeKind::Reference) {
            structValue->setType(canon->as_reference_type_unsafe()->type);
        } else {
            structValue->setType(exp_type);
        }
    }
    if(!structValue->resolve_container(diagnoser)) {
        return;
    }
    // A tuple literal is represented as an inline struct with `_0`, `_1`, ...
    // members. Its element types are known only after the element expressions
    // are linked, so seed them here before the member/initializer checks run.
    if(auto* tuple_type = structValue->getRefType()->as_struct_type()) {
        if(tuple_type->is_tuple) {
            for(auto* member : tuple_type->variables()) {
                if(member == nullptr) continue;
                auto found = structValue->values.find(member->name);
                if(found == structValue->values.end() || found->second.value == nullptr) continue;
                visit(found->second.value, nullptr);
                auto* element_type = found->second.value->getType();
                if(element_type != nullptr) {
                    member->as_struct_member_unsafe()->type =
                        TypeLoc(element_type, member->encoded_location());
                }
            }
        }
    }
    if (!generic_context && !structValue->ensure_specialized_container(generic_instantiator, diagnoser, InstantiationRequirement::SignatureFinalization)) {
        return;
    }
    structValue->diagnose_missing_members_for_init(diagnoser);
    if(!structValue->allows_direct_init()) {
        const auto curr_func = current_func_type->as_function();
        if(curr_func == nullptr || !isParentMethodOf(curr_func, structValue)) {
            diagnoser.error(structValue) << "struct with name '" << structValue->linked_extendable()->name_view() << "' has a constructor, use @direct_init to allow direct initialization";
        }
    }
    // A private field is part of the type's invariant. Direct initialization
    // from outside the type (or one of its methods) would bypass the
    // constructor that establishes it.
    for (auto& entry : structValue->values) {
        ASTNode* member = structValue->linked_member_or_struct_of(entry.first);
        if (member == nullptr || member->kind() != ASTNodeKind::StructMember) continue;
        auto* struct_member = member->as_struct_member_unsafe();
        const AccessSpecifier spec = struct_member->specifier();
        if (spec == AccessSpecifier::Public) continue;
        auto* curr_func = current_func_type ? current_func_type->as_function() : nullptr;
        const bool inside_type = curr_func != nullptr && curr_func->parent() != nullptr &&
                                 isParentMethodOf(curr_func, structValue);
        if (inside_type || is_unsafe_current_function(current_func_type)) continue;
        if (spec == AccessSpecifier::Private) {
            diagnoser.error(entry.second.value).with_code("SAFE-VIS-001")
                << "cannot initialize private member '" << entry.first
                << "' from outside its type; use a constructor";
            continue;
        }
        // Internal fields belong to the implementation module. A user module
        // must use the type's public API instead of forging its storage.
        if (spec == AccessSpecifier::Internal) {
            ModuleScope* member_scope = struct_member->get_mod_scope();
            ModuleScope* current_scope = (curr_func != nullptr && curr_func->parent() != nullptr)
                                             ? curr_func->parent()->get_mod_scope()
                                             : nullptr;
            if (member_scope != nullptr && current_scope != nullptr &&
                member_scope != current_scope) {
                diagnoser.error(entry.second.value).with_code("SAFE-VIS-001")
                    << "cannot initialize internal member '" << entry.first
                    << "' outside its implementation module; use a constructor";
            }
        }
    }
    auto refTypeKind = structValue->getRefType()->kind();
    if(refTypeKind == BaseTypeKind::Generic) {
        for (auto& arg: structValue->generic_list()) {
            visit(arg);
        }
    }
    // linking values
    for (auto &val: structValue->values) {
        auto& val_ptr = val.second.value;
        const auto value = val_ptr;
        auto child_node = structValue->linked_member_or_struct_of(val.first);
        if(!child_node) {
            diagnoser.error(value) << "unresolved child '" << val.first << "' in struct declaration";
            continue;
        }
        auto child_type = child_node->known_type();
        visit(val_ptr, child_type);
        const auto member = structValue->direct_variable(val.first);
        if(member) {
            const auto mem_type = member->known_type();
            auto implicit = mem_type->implicit_constructor_for(val_ptr);
            if(implicit) {
                link_with_implicit_constructor(*this, implicit, val_ptr);
            }
        }
    }
}

void SymResLinkBody::VisitExpressiveString(ExpressiveString* value) {
    for(auto& val : value->values) {
        visit(val);
    }
}

static bool zeroed_contains_reference(BaseType* type, int depth = 0) {
    if (type == nullptr || depth > 6) return false;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr) return false;
    if (canonical->kind() == BaseTypeKind::Reference) return true;
    if (canonical->kind() == BaseTypeKind::Array) {
        return zeroed_contains_reference(
            const_cast<BaseType*>(
                canonical->as_array_type_unsafe()->elem_type.getType()),
            depth + 1);
    }
    // Generic arguments are not storage: `PhantomData<&T>` is zeroable even
    // though it names a reference. Only concrete fields matter, so look
    // through the (specialized) members container.
    MembersContainer* container = canonical->get_members_container();
    if (container == nullptr) return false;
    for (ASTNode* member : container->variables()) {
        switch (member->kind()) {
            case ASTNodeKind::StructMember: {
                auto* field = (StructMember*) member;
                if (zeroed_contains_reference(
                        const_cast<BaseType*>(field->type.getType()), depth + 1)) {
                    return true;
                }
                break;
            }
            case ASTNodeKind::VariantMember: {
                auto* variant = (VariantMember*) member;
                for (auto& entry : variant->values) {
                    auto* param = entry.second;
                    if (param != nullptr &&
                        zeroed_contains_reference(
                            const_cast<BaseType*>(param->type.getType()),
                            depth + 1)) {
                        return true;
                    }
                }
                break;
            }
            default:
                break;
        }
    }
    return false;
}

void SymResLinkBody::VisitZeroedValue(ZeroedValue* value) {

    auto type = value->getType();
    if(type == nullptr) {
        if(expected_type == nullptr) {
            diagnoser.error(value) << "couldn't infer type for zeroed value";
            value->setType(getTypeBuilder().getVoidType());
            return;
        }
        type = expected_type;
    }

    visit(type, value->type_location);

    // typechecking code (better move there)
    if(value->is_unsafe) return;
    if (zeroed_contains_reference(type)) {
        diagnoser.error(value).with_code("SAFE-VALID-001")
            << "zero-initialization would create a null reference; use MaybeUninit or an explicit constructor";
        return;
    }
    const auto can_type = type->canonical();
    // Zeroed storage has an all-zero tag. For an integer-backed enum that is
    // only valid when the enum actually declares a member with value 0.
    if (auto* enumDecl = can_type->get_direct_linked_enum()) {
        if (!enum_contains_value(enumDecl, 0, getAllocator(),
                                 const_cast<TypeBuilder&>(getTypeBuilder()))) {
            diagnoser.error(value).with_code("SAFE-VALID-004")
                << "zero-initialization would create an invalid value of enum '"
                << enumDecl->name_view() << "' (no member has value 0)";
            return;
        }
    }
}

void SymResLinkBody::VisitDynamicValue(DynamicValue* value) {
    visit(value->getType());
    visit(value->value);
    // checking if the interface can be used with dynamic value
    const auto node = value->getType()->referenced->get_direct_linked_canonical_node();
    if(node->kind() == ASTNodeKind::InterfaceDecl) {
        const auto interface = node->as_interface_def_unsafe();
        if(interface->is_non_dynamic()) {
            diagnoser.error(value) << "interface with name '" << interface->name_view() << "' is set to non-dynamic explicitly, it cannot be used dynamically";
            diagnoser.warn(interface) << "non dynamic interface being used with dynamic value";
        }
        if(!interface->is_object_safe()) {
            diagnoser.error(value) << "interface with name '" << interface->name_view() << "' is not object safe and therefore cannot be used with dynamic value";
            diagnoser.warn(interface) << "non object-safe interface being used with dynamic value";
        }
        // TODO: must verify that an implementation exists
    }

}

// -----------------------------------------
// ------------ Movement API ---------------
// -----------------------------------------

// first chain is contained in other chain
// other chain's value size is bigger or equal to first chain
bool is_func_call(Value* value) {
    switch(value->kind()) {
        case ValueKind::FunctionCall:
            return true;
        case ValueKind::AccessChain:
            return is_func_call(value->as_access_chain_unsafe()->values.back());
        default:
            return false;
    }
}

bool is_generic_instantiation(ASTNode* gen_node, ASTNode* inst_node) {
    // checking if inst node is one of its instantiations
    switch(gen_node->kind()) {
        case ASTNodeKind::GenericStructDecl: {
            const auto gen_decl = gen_node->as_gen_struct_def_unsafe();
            for (const auto inst: gen_decl->instantiations) {
                if (inst == inst_node) {
                    return true;
                }
            }
            break;
        }
        case ASTNodeKind::GenericUnionDecl: {
            const auto gen_decl = gen_node->as_gen_union_decl_unsafe();
            for (const auto inst: gen_decl->instantiations) {
                if (inst == inst_node) {
                    return true;
                }
            }
            break;
        }
        case ASTNodeKind::GenericVariantDecl: {
            const auto gen_decl = gen_node->as_gen_variant_decl_unsafe();
            for (const auto inst: gen_decl->instantiations) {
                if (inst == inst_node) {
                    return true;
                }
            }
            break;
        }
        default:
            return false;
    }
    return false;
}

// Returns true when `a` and `b` are two distinct instantiations of the same
// generic struct/union/variant (sharing a non-null `generic_parent`). This
// happens when a generic function's parameter is written `H<T>` and the call
// passes an `H<int>`: both sides resolve to *different* StructDefinition nodes
// that are instantiations of the same generic parent. The move is still valid.
bool is_same_generic_family(ASTNode* a, ASTNode* b) {
    if (a == b) return true;
    if (a == nullptr || b == nullptr) return false;
    if (!ASTNode::isMembersContainer(a->kind()) || !ASTNode::isMembersContainer(b->kind())) {
        return false;
    }
    const auto a_container = a->as_members_container_unsafe();
    const auto b_container = b->as_members_container_unsafe();
    return a_container->generic_parent != nullptr
        && a_container->generic_parent == b_container->generic_parent;
}

