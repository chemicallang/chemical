// Copyright (c) Chemical Language Foundation 2025.

#include "AnnotationController.h"
#include "compiler/cbi/model/CompilerBinder.h"
#include "parser/Parser.h"
#include "ast/structures/StructDefinition.h"
#include "ast/structures/StructMember.h"
#include "ast/structures/InterfaceDefinition.h"
#include "ast/structures/VariantDefinition.h"
#include "ast/structures/VariantMember.h"
#include "ast/structures/UnionDef.h"
#include "ast/statements/VarInit.h"
#include "ast/statements/Typealias.h"
#include "ast/statements/UsingStmt.h"
#include "ast/structures/GenericStructDecl.h"
#include "ast/structures/GenericTypeDecl.h"
#include "ast/structures/GenericUnionDecl.h"
#include "ast/structures/GenericVariantDecl.h"
#include "ast/values/IntNumValue.h"
#include "ast/values/StringValue.h"
#include "ast/values/VariableIdentifier.h"
#include "ast/values/AccessChain.h"
#include "ast/structures/FunctionDeclaration.h"
#include "ast/structures/FunctionParam.h"
#include "ast/structures/GenericFuncDecl.h"
#include "ast/structures/StructDefinition.h"
#include "ast/structures/StructMember.h"
#include "ast/statements/Typealias.h"
#include "ast/types/ReferenceType.h"
#include "ast/types/GenericType.h"
#include "ast/types/LinkedType.h"
#include "ast/types/LinkedValueType.h"
#include "ast/types/ArrayType.h"
#include "ast/types/PointerType.h"
#include "ast/types/DynamicType.h"
#include "ast/types/FunctionType.h"
#include "ast/types/CapturingFunctionType.h"
#include "ast/structures/Namespace.h"
#include "ast/structures/ModuleScope.h"
#include "ast/structures/FileScope.h"
#include "compiler/frontend/TrustedWrapperAudit.h"
#include <algorithm>
#include <unordered_set>
#include <string>

void annot_handler_inline(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    auto func = node->as_function();
    if(func) {
        func->attrs.inline_strategy = InlineStrategy::InlineHint;
    } else {
        parser->error("couldn't make the function inline");
    }
}

void annot_handler_inline_always(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    auto func = node->as_function();
    if(func) {
        func->attrs.inline_strategy = InlineStrategy::AlwaysInline;
    } else {
        parser->error("couldn't make the function inline always");
    }
}

void annot_handler_noinline(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    auto func = node->as_function();
    if(func) {
        func->attrs.inline_strategy = InlineStrategy::NoInline;
    } else {
        parser->error("couldn't make the function noinline");
    }
}

void annot_handler_compiler_inline(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    auto func = node->as_function();
    if(func) {
        func->attrs.inline_strategy = InlineStrategy::CompilerInline;
    } else {
        parser->error("couldn't make the function compiler inline");
    }
}

void annot_handler_size_opt(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    auto func = node->as_function();
    if(func) {
        func->attrs.inline_strategy = InlineStrategy::OptSize;
    } else {
        parser->error("couldn't make the function opt size");
    }
}

void annot_handler_size_min(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    auto func = node->as_function();
    if(func) {
        func->attrs.inline_strategy = InlineStrategy::MinSize;
    } else {
        parser->error("couldn't make the function min size");
    }
}

void annot_handler_compiler_interface(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    // we used to make these structs no_mangle by default
    // but now we don't, because now we put module name prefix
    // in the symbols we provide to the module using cbi
    if(node->kind() == ASTNodeKind::InterfaceDecl) {
        node->as_interface_def_unsafe()->set_extern(true);
        node->as_interface_def_unsafe()->set_is_static(true);
    }
}

void annot_handler_no_mangle(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    if(!node->set_no_mangle(true)) {
        parser->error("couldn't make the node no_mangle");
    }
}

void annot_handler_scoped_callback(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    auto* func = node->as_function();
    if(func) {
        func->attrs.scoped_callback = true;
    } else {
        parser->error("@scoped_callback may only be applied to a function");
    }
}

void annot_handler_constructor(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    const auto func = node->as_function();
    if(func) {
        func->set_constructor_fn(true);
    } else {
        parser->error("couldn't make the function constructor");
    }
}

void annot_handler_expand(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    if(!args.empty()) {
        parser->error("expand annotation doesn't accept arguments");
        return;
    }
    const auto func = node->as_function();
    if(!func) {
        parser->error("expand annotation may only be applied to a function");
        return;
    }
    if(!func->is_comptime()) {
        parser->error("expand annotation requires a comptime function");
        return;
    }
    func->set_expand(true);
}

void annot_handler_delete(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    const auto func = node->as_function();
    if(func) {
        func->set_delete_fn(true);
    } else {
        parser->error("couldn't make the function a delete function");
    }
}

void annot_handler_unsafe(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    const auto func = node->as_function();
    if(func) {
        func->set_unsafe(true);
    } else {
        parser->error("couldn't make the function unsafe");
    }
}

void annot_handler_stdcall(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    const auto func = node->as_function();
    if(func) {
        func->set_std_call(true);
        return;
    }
    if(node->kind() == ASTNodeKind::TypealiasStmt) {
        // The right-hand side is parsed after annotations are applied, so
        // record the request here and let the typealias parser attach it once
        // the function type exists.
        node->as_typealias_unsafe()->set_std_call(true);
        return;
    }
    parser->error("couldn't make the function or function-type alias stdcall");
}

void annot_handler_dllimport(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    const auto func = node->as_function();
    if(func) {
        func->set_dll_import(true);
    } else {
        parser->error("couldn't make the function dllimport");
    }
};

void annot_handler_dllexport(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    const auto func = node->as_function();
    if(func) {
        func->set_dll_export(true);
    } else {
        parser->error("couldn't make the function dllexport");
    }
}

void annot_handler_no_init(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    const auto def = node->as_struct_def();
    if(def) {
        def->set_no_init(true);
    } else {
        parser->error("couldn't make the struct def no_init");
    }
}

void annot_handler_anonymous(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    if(!node->set_anonymous(true)) {
        parser->error("couldn't make the declaration anonymous");
    }
}

void annot_handler_const(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    // TODO: not yet implemented
}

void annot_handler_retained(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    switch(node->kind()) {
        case ASTNodeKind::FunctionDecl:
            node->as_function_unsafe()->set_is_body_retained(true);
            return;
        case ASTNodeKind::StructDecl:
            node->as_struct_def_unsafe()->set_is_body_retained(true);
            return;
        case ASTNodeKind::UnionDecl:
            node->as_union_def_unsafe()->set_is_body_retained(true);
            return;
        case ASTNodeKind::VariantDecl:
            node->as_variant_def_unsafe()->set_is_body_retained(true);
            return;
        case ASTNodeKind::InterfaceDecl:
            node->as_interface_def_unsafe()->set_is_body_retained(true);
            return;
        default:
            parser->error("couldn't make the node 'retained'");
            return;
    }
}

static bool is_method_decl(ASTNode* node) {
    if (node == nullptr || node->kind() != ASTNodeKind::FunctionDecl) return false;
    ASTNode* parent = node->parent();
    return parent != nullptr && ASTNode::isMembersContainer(parent->kind());
}

void annot_handler_extern(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    // `@extern` on a top-level C function/global/struct means "use the C name
    // verbatim". A method is different: its C symbol must keep the owner prefix,
    // otherwise two structs with the same method name collide. An explicit
    // `@no_mangle` on a method still requests the bare name.
    if(!is_method_decl(node)) {
        if(!node->set_no_mangle(true)) {
            parser->error("couldn't make the node no_mangle");
        }
    }
    switch(node->kind()) {
        case ASTNodeKind::FunctionDecl:
            node->as_function_unsafe()->set_extern(true);
            return;
        case ASTNodeKind::StructDecl:
            node->as_struct_def_unsafe()->set_extern(true);
            return;
        case ASTNodeKind::InterfaceDecl:
            node->as_interface_def_unsafe()->set_extern(true);
            return;
        case ASTNodeKind::VarInitStmt:
            node->as_var_init_unsafe()->set_extern(true);
            return;
        default:
            return;
    }
}

void annot_handler_implicit(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    const auto func = node->as_function();
    if(func) {
        func->set_implicit(true);
    } else {
        parser->error("couldn't make the function implicit");
    }
}

void annot_handler_direct_init(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    const auto def = node->as_struct_def();
    if(def) {
        def->set_direct_init(true);
    } else {
        parser->error("couldn't make the struct direct init");
    }
}

void annot_handler_thread_local(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    if(node->kind() == ASTNodeKind::VarInitStmt && node->is_top_level()) {
        node->as_var_init_unsafe()->set_thread_local(true);
    } else {
        parser->error("cannot make the declaration thread local");
    }
}

void annot_handler_volatile(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    if(!args.empty()) {
        parser->error("@volatile does not take arguments");
        return;
    }
    if(node->kind() == ASTNodeKind::VarInitStmt) {
        auto* varInit = node->as_var_init_unsafe();
        if(varInit) {
            varInit->set_volatile(true);
        }
    } else if(node->kind() == ASTNodeKind::StructMember) {
        auto* member = node->as_struct_member_unsafe();
        if(member) {
            member->set_volatile(true);
        }
    } else {
        parser->error("@volatile can only be applied to variables or struct members");
    }
}

void annot_handler_maxalign(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    if(!args.empty()) {
        parser->error("@maxalign does not take arguments, use @align(N) to specify an explicit alignment");
        return;
    }
    // max alignment for the target, same as alignof(max_align_t)
    const uint32_t align = parser->is64Bit ? 16 : 8;
    if(node->kind() == ASTNodeKind::StructDecl) {
        node->as_struct_def_unsafe()->set_required_alignment(align);
    } else if(node->kind() == ASTNodeKind::StructMember) {
        node->as_struct_member_unsafe()->set_required_alignment(align);
    } else {
        parser->error("@maxalign can only be applied to structs or struct members");
    }
}

void annot_handler_no_return(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    const auto func = node->as_function();
    if(func) {
        func->set_noReturn(true);
    } else {
        parser->error("couldn't make the function no return");
    }
}

void annot_handler_cpp(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    const auto func = node->as_function();
    if(func) {
        func->set_cpp_mangle(true);
        // TODO since cpp mangle is not supported yet
        // we will set it to no mangle so C decl can be linked
        func->set_no_mangle(true);
    } else {
        parser->error("couldn't make the function cpp");
    }
}

void annot_handler_static(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    const auto interface = node->as_interface_def();
    if(interface) {
        interface->set_is_static(true);
    } else {
        parser->error("couldn't make the interface static");
    }
}

/**
 * marks a top level function as overriding a same named function declared
 * in a different module. this allows the two to coexist during symbol
 * resolution (they mangle to different runtime names combined with their
 * module scope), instead of reporting a duplicate symbol error.
 *
 * the annotation is only meaningful on top level functions. using it on a
 * function that has no collision is harmless (it simply has no effect).
 */
void annot_handler_override(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    const auto func = node->as_function();
    if(func) {
        func->set_override(true);
    } else {
        parser->error("@override can only be applied to a function");
    }
}

void annot_handler_deprecated(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    if(!node->set_deprecated(true)) {
        parser->error("couldn't make the declaration deprecated");
    }
}

void annot_handler_align(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    uint32_t align = 0;
    if(!args.empty()) {
        const auto arg = args[0];
        if(arg && arg->val_kind() == ValueKind::IntN) {
            align = (uint32_t) arg->as_int_num_value_unsafe()->get_num_value();
        }
    }
    if(align == 0) {
        parser->error("expected a constant integer argument for @align, e.g. @align(8)");
        return;
    }
    if(node->kind() == ASTNodeKind::StructDecl) {
        auto* def = node->as_struct_def_unsafe();
        if(def->is_packed() || def->is_transparent()) {
            parser->error("@align cannot be combined with @packed/@repr(\"packed\"/\"transparent\")");
            return;
        }
        def->set_required_alignment(align);
    } else if(node->kind() == ASTNodeKind::StructMember) {
        node->as_struct_member_unsafe()->set_required_alignment(align);
    } else {
        parser->error("@align can only be applied to structs or struct members");
    }
}

void annot_handler_packed(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    if(!args.empty()) {
        parser->error("@packed does not take arguments");
        return;
    }
    if(node->kind() == ASTNodeKind::StructDecl) {
        auto* def = node->as_struct_def_unsafe();
        if(def->get_required_alignment() != 0 || def->is_transparent()) {
            parser->error("@packed cannot be combined with @align/@maxalign or @repr(\"transparent\")");
            return;
        }
        def->set_packed(true);
    } else if(node->kind() == ASTNodeKind::UnionDecl) {
        node->as_union_def_unsafe()->set_packed(true);
    } else {
        parser->error("@packed can only be applied to structs or unions");
    }
}

void annot_handler_repr(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    if(args.size() != 1) {
        parser->error("expected one representation argument, e.g. @repr(\"C\") or @repr(\"packed\")");
        return;
    }
    auto* str = args[0] ? args[0]->as_string_value() : nullptr;
    if(str == nullptr) {
        parser->error("the @repr argument must be a string literal");
        return;
    }
    if(str->value == "packed") {
        if(node->kind() == ASTNodeKind::StructDecl) {
            auto* def = node->as_struct_def_unsafe();
            if(def->get_required_alignment() != 0 || def->is_transparent()) {
                parser->error("@repr(\"packed\") cannot be combined with @align/@maxalign or @repr(\"transparent\")");
                return;
            }
            def->set_packed(true);
        } else if(node->kind() == ASTNodeKind::UnionDecl) {
            node->as_union_def_unsafe()->set_packed(true);
        } else {
            parser->error("@repr(\"packed\") can only be applied to structs or unions");
        }
        return;
    }
    if(str->value == "C") {
        // Natural C layout is the default for structs and unions. Accept the
        // marker so a C-facing declaration can state its contract explicitly.
        if(node->kind() != ASTNodeKind::StructDecl && node->kind() != ASTNodeKind::UnionDecl) {
            parser->error("@repr(\"C\") can only be applied to structs or unions");
        }
        return;
    }
    if(str->value == "transparent") {
        if(node->kind() != ASTNodeKind::StructDecl) {
            parser->error("@repr(\"transparent\") can only be applied to structs");
            return;
        }
        auto* def = node->as_struct_def_unsafe();
        if(def->is_packed() || def->get_required_alignment() != 0) {
            parser->error("@repr(\"transparent\") cannot be combined with @packed/@align/@maxalign");
            return;
        }
        def->set_transparent(true);
        return;
    }
    parser->error("unsupported @repr argument (supported: \"C\", \"packed\")");
}

void annot_handler_overflow(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    auto* func = node ? node->as_function() : nullptr;
    if (func == nullptr) {
        parser->error("@overflow can only be applied to a function");
        return;
    }
    if (args.size() != 1 || args[0] == nullptr) {
        parser->error("@overflow expects exactly one argument: wrap or trap, e.g. @overflow(wrap)");
        return;
    }
    Value* arg = args[0];
    // A bare identifier (`@overflow(wrap)`) is parsed as a one-element access
    // chain; a quoted string (`@overflow("wrap")`) is a StringValue.
    if (arg != nullptr && arg->val_kind() == ValueKind::AccessChain) {
        auto* chain = arg->as_access_chain_unsafe();
        if (chain != nullptr && chain->values.size() == 1) arg = chain->values[0];
    }
    chem::string_view mode;
    if (arg != nullptr && arg->val_kind() == ValueKind::Identifier) {
        mode = arg->as_identifier_unsafe()->value;
    } else if (arg != nullptr && arg->val_kind() == ValueKind::String) {
        mode = arg->as_string_value()->value;
    } else {
        parser->error("@overflow expects 'wrap' or 'trap', e.g. @overflow(wrap)");
        return;
    }
    if (mode == "wrap") {
        func->set_overflow_policy(1);
    } else if (mode == "trap") {
        func->set_overflow_policy(2);
    } else {
        parser->error() << "@overflow expects 'wrap' or 'trap' (got '" << mode << "')";
    }
}


void annot_handler_checkfree(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    auto* func = node != nullptr ? node->as_function() : nullptr;
    if (func == nullptr) {
        parser->error().with_code("SAFE-CHECKFREE-001")
            << "@checkfree can only be applied to a function";
        return;
    }
    if (!args.empty()) {
        parser->error().with_code("SAFE-CHECKFREE-001")
            << "@checkfree does not take arguments";
        return;
    }
    func->attrs.checkfree = true;
}


// -------- A1.2 origin inference / @from metadata --------

static bool origin_borrow_view_name(chem::string_view name) {
    return name == chem::string_view("OriginBorrowMarker") ||
           name.ends_with("::OriginBorrowMarker") ||
           name == chem::string_view("span") ||
           name == chem::string_view("mut_span") ||
           name == chem::string_view("string_view") ||
           name == chem::string_view("str") ||
           name == chem::string_view("FutureHandle") ||
           name == chem::string_view("Chunk") ||
           name == chem::string_view("slice_pair");
}

static chem::string_view generic_referenced_name(GenericType* gen) {
    if (gen == nullptr || gen->referenced == nullptr) return {};
    LinkedType* ref = gen->referenced;
    if (ref->linked != nullptr) {
        return ref->linked->get_node_identifier();
    }
    if (ref->is_named()) {
        return static_cast<NamedLinkedType*>(ref)->debug_link_name();
    }
    if (ref->is_value()) {
        auto* value_type = static_cast<LinkedValueType*>(ref);
        Value* value = value_type->value;
        if (value != nullptr && value->val_kind() == ValueKind::AccessChain) {
            auto& parts = value->as_access_chain_unsafe()->values;
            if (!parts.empty() && parts.back() != nullptr &&
                parts.back()->val_kind() == ValueKind::Identifier) {
                return parts.back()->as_identifier_unsafe()->value;
            }
        }
        if (value != nullptr && value->val_kind() == ValueKind::Identifier) {
            return value->as_identifier_unsafe()->value;
        }
    }
    return {};
}

static bool origin_type_carries_borrow_impl(
        BaseType* type,
        std::unordered_set<BaseType*>& types,
        std::unordered_set<MembersContainer*>& containers,
        unsigned depth) {
    if (type == nullptr || depth > 16) return false;
    if (!types.insert(type).second) return false;
    switch (type->kind()) {
        case BaseTypeKind::Reference: {
            auto* ref = type->as_reference_type_unsafe();
            if (ref != nullptr &&
                (ref->lifetime == "static" || ref->lifetime == "'static")) {
                return false;
            }
            return true;
        }
        case BaseTypeKind::Pointer:
            return false;
        case BaseTypeKind::Array:
            return origin_type_carries_borrow_impl(
                const_cast<BaseType*>(type->as_array_type_unsafe()->elem_type.getType()),
                types, containers, depth + 1);
        case BaseTypeKind::Dynamic:
        case BaseTypeKind::CapturingFunction:
            return true;
        case BaseTypeKind::Generic: {
            auto* gen = type->as_generic_type_unsafe();
            bool has_lifetime_arg = false;
            bool only_static_lifetime = true;
            for (chem::string_view lifetime : gen->lifetime_args) {
                if (lifetime.empty()) continue;
                has_lifetime_arg = true;
                if (lifetime != "static" && lifetime != "'static") {
                    only_static_lifetime = false;
                }
            }
            if (has_lifetime_arg && !only_static_lifetime) {
                return true;
            }
            const chem::string_view ref_name = generic_referenced_name(gen);
            if (has_lifetime_arg && only_static_lifetime &&
                ref_name == "str") {
                return false;
            }
            if (origin_borrow_view_name(ref_name)) {
                return true;
            }
            for (auto& arg : gen->types) {
                if (origin_type_carries_borrow_impl(
                        const_cast<BaseType*>(arg.getType()), types,
                        containers, depth + 1)) {
                    return true;
                }
            }
            ASTNode* linked = gen->referenced != nullptr
                                  ? gen->referenced->linked
                                  : nullptr;
            if (linked != nullptr) {
                if (linked->kind() == ASTNodeKind::TypealiasStmt) {
                    return origin_type_carries_borrow_impl(
                        const_cast<BaseType*>(
                            linked->as_typealias_unsafe()->actual_type.getType()),
                        types, containers, depth + 1);
                }
                MembersContainer* container = linked->get_master_members_container();
                if (container != nullptr) {
                    if (!containers.insert(container).second) return false;
                    if (container->generic_parent != nullptr &&
                        !container->generic_parent->lifetime_params.empty()) {
                        return true;
                    }
                    if (container->kind() == ASTNodeKind::StructDecl &&
                        !container->as_struct_def_unsafe()->lifetime_params.empty()) {
                        return true;
                    }
                    for (BaseDefMember* member : container->variables()) {
                        if (member == nullptr) continue;
                        if (member->kind() == ASTNodeKind::StructMember) {
                            auto* field = member->as_struct_member_unsafe();
                            if (field != nullptr &&
                                origin_type_carries_borrow_impl(
                                    const_cast<BaseType*>(field->type.getType()),
                                    types, containers, depth + 1)) {
                                return true;
                            }
                        } else if (member->kind() == ASTNodeKind::VariantMember) {
                            auto* variant = member->as_variant_member_unsafe();
                            if (variant != nullptr) {
                                for (auto& entry : variant->values) {
                                    auto* param = entry.second;
                                    if (param != nullptr &&
                                        origin_type_carries_borrow_impl(
                                            const_cast<BaseType*>(
                                                param->type.getType()),
                                            types, containers, depth + 1)) {
                                        return true;
                                    }
                                }
                            }
                        }
                    }
                }
            }
            break;
        }
        case BaseTypeKind::Linked: {
            auto* linked_type = type->as_linked_type_unsafe();
            if (linked_type->linked == nullptr) {
                chem::string_view written_name;
                if (linked_type->is_named()) {
                    written_name = static_cast<NamedLinkedType*>(linked_type)->debug_link_name();
                } else if (linked_type->is_value()) {
                    auto* value_type = static_cast<LinkedValueType*>(linked_type);
                    Value* value = value_type->value;
                    if (value != nullptr && value->val_kind() == ValueKind::AccessChain) {
                        auto& parts = value->as_access_chain_unsafe()->values;
                        if (!parts.empty() && parts.back() != nullptr &&
                            parts.back()->val_kind() == ValueKind::Identifier) {
                            written_name = parts.back()->as_identifier_unsafe()->value;
                        }
                    } else if (value != nullptr &&
                               value->val_kind() == ValueKind::Identifier) {
                        written_name = value->as_identifier_unsafe()->value;
                    }
                }
                if (origin_borrow_view_name(written_name)) {
                    return true;
                }
            }
            ASTNode* linked = linked_type->linked;
            if (linked != nullptr &&
                origin_borrow_view_name(linked->get_node_identifier())) {
                return true;
            }
            if (linked != nullptr && linked->kind() == ASTNodeKind::TypealiasStmt) {
                return origin_type_carries_borrow_impl(
                    const_cast<BaseType*>(
                        linked->as_typealias_unsafe()->actual_type.getType()),
                    types, containers, depth + 1);
            }
            if (linked != nullptr) {
                MembersContainer* container = linked->get_master_members_container();
                if (container != nullptr) {
                    if (!containers.insert(container).second) return false;
                    if (container->generic_parent != nullptr &&
                        !container->generic_parent->lifetime_params.empty()) {
                        return true;
                    }
                    if (container->kind() == ASTNodeKind::StructDecl &&
                        !container->as_struct_def_unsafe()->lifetime_params.empty()) {
                        return true;
                    }
                    for (BaseDefMember* member : container->variables()) {
                        if (member == nullptr) continue;
                        if (member->kind() == ASTNodeKind::StructMember) {
                            auto* field = member->as_struct_member_unsafe();
                            if (field != nullptr &&
                                origin_type_carries_borrow_impl(
                                    const_cast<BaseType*>(field->type.getType()),
                                    types, containers, depth + 1)) {
                                return true;
                            }
                        } else if (member->kind() == ASTNodeKind::VariantMember) {
                            auto* variant = member->as_variant_member_unsafe();
                            if (variant != nullptr) {
                                for (auto& entry : variant->values) {
                                    auto* param = entry.second;
                                    if (param != nullptr &&
                                        origin_type_carries_borrow_impl(
                                            const_cast<BaseType*>(
                                                param->type.getType()),
                                            types, containers, depth + 1)) {
                                        return true;
                                    }
                                }
                            }
                        }
                    }
                }
            }
            BaseType* canonical = type->canonical();
            if (canonical != nullptr && canonical != type) {
                return origin_type_carries_borrow_impl(
                    canonical, types, containers, depth + 1);
            }
            break;
        }
        default: {
            BaseType* canonical = type->canonical();
            if (canonical != nullptr && canonical != type) {
                return origin_type_carries_borrow_impl(
                    canonical, types, containers, depth + 1);
            }
            break;
        }
    }
    return false;
}

bool origin_type_carries_borrow(BaseType* type) {
    std::unordered_set<BaseType*> types;
    std::unordered_set<MembersContainer*> containers;
    return origin_type_carries_borrow_impl(type, types, containers, 0);
}

static bool origin_type_has_written_lifetime_impl(
        BaseType* type,
        std::unordered_set<BaseType*>& types,
        unsigned depth) {
    if (type == nullptr || depth > 16) return false;
    if (!types.insert(type).second) return false;
    auto written = [](chem::string_view lifetime) {
        return !lifetime.empty() && lifetime != chem::string_view("elided");
    };
    switch (type->kind()) {
        case BaseTypeKind::Reference: {
            auto* ref = type->as_reference_type_unsafe();
            if (written(ref->lifetime)) return true;
            return origin_type_has_written_lifetime_impl(
                ref->type, types, depth + 1);
        }
        case BaseTypeKind::Pointer:
            return origin_type_has_written_lifetime_impl(
                type->as_pointer_type_unsafe()->type, types, depth + 1);
        case BaseTypeKind::Array:
            return origin_type_has_written_lifetime_impl(
                const_cast<BaseType*>(
                    type->as_array_type_unsafe()->elem_type.getType()),
                types, depth + 1);
        case BaseTypeKind::Generic: {
            auto* gen = type->as_generic_type_unsafe();
            for (chem::string_view lifetime : gen->lifetime_args) {
                if (written(lifetime)) return true;
            }
            for (auto& arg : gen->types) {
                if (origin_type_has_written_lifetime_impl(
                        const_cast<BaseType*>(arg.getType()), types,
                        depth + 1)) {
                    return true;
                }
            }
            return false;
        }
        case BaseTypeKind::Dynamic:
            return origin_type_has_written_lifetime_impl(
                type->as_dynamic_type_unsafe()->referenced, types, depth + 1);
        case BaseTypeKind::Function: {
            auto* fn = type->as_function_type_unsafe();
            for (auto* param : fn->params) {
                if (param != nullptr &&
                    origin_type_has_written_lifetime_impl(
                        const_cast<BaseType*>(param->type.getType()), types,
                        depth + 1)) {
                    return true;
                }
            }
            return origin_type_has_written_lifetime_impl(
                const_cast<BaseType*>(fn->returnType.getType()), types,
                depth + 1);
        }
        case BaseTypeKind::Linked: {
            ASTNode* linked = type->as_linked_type_unsafe()->linked;
            if (linked != nullptr && linked->kind() == ASTNodeKind::TypealiasStmt) {
                return origin_type_has_written_lifetime_impl(
                    const_cast<BaseType*>(
                        linked->as_typealias_unsafe()->actual_type.getType()),
                    types, depth + 1);
            }
            BaseType* canonical = type->canonical();
            if (canonical != nullptr && canonical != type) {
                return origin_type_has_written_lifetime_impl(
                    canonical, types, depth + 1);
            }
            return false;
        }
        default: {
            BaseType* canonical = type->canonical();
            if (canonical != nullptr && canonical != type) {
                return origin_type_has_written_lifetime_impl(
                    canonical, types, depth + 1);
            }
            return false;
        }
    }
}

bool origin_type_has_written_lifetime(BaseType* type) {
    std::unordered_set<BaseType*> types;
    return origin_type_has_written_lifetime_impl(type, types, 0);
}

// Parse-time type names are unresolved (`NamedLinkedType::linked == nullptr`)
// until symbol resolution. Return-origin validation for @from may therefore be
// indeterminate when a return or source-parameter type only names a user
// container whose borrow-carrying fields are not visible yet. In that case the
// frontend defers the type-carry check to TypeVerify after linking, where the
// same traversal (including variant payloads) can resolve the declaration.
// Primitives, pointers, and already-resolved types remain decided at parse.
static bool origin_type_has_unresolved_named_impl(
        BaseType* type,
        std::unordered_set<BaseType*>& types,
        unsigned depth) {
    if (type == nullptr || depth > 16) return false;
    if (!types.insert(type).second) return false;
    switch (type->kind()) {
        case BaseTypeKind::Reference:
        case BaseTypeKind::Pointer:
            return false;
        case BaseTypeKind::Array:
            return origin_type_has_unresolved_named_impl(
                    const_cast<BaseType*>(
                        type->as_array_type_unsafe()->elem_type.getType()),
                    types, depth + 1);
        case BaseTypeKind::Generic: {
            auto* gen = type->as_generic_type_unsafe();
            for (chem::string_view lifetime : gen->lifetime_args) {
                if (!lifetime.empty()) return false;
            }
            if (origin_borrow_view_name(gen->referenced != nullptr
                                            ? generic_referenced_name(gen)
                                            : chem::string_view())) {
                return false;
            }
            for (auto& arg : gen->types) {
                if (origin_type_has_unresolved_named_impl(
                        const_cast<BaseType*>(arg.getType()), types,
                        depth + 1)) {
                    return true;
                }
            }
            if (gen->referenced != nullptr &&
                gen->referenced->linked == nullptr) {
                return true;
            }
            return false;
        }
        case BaseTypeKind::Linked: {
            auto* linked_type = type->as_linked_type_unsafe();
            if (linked_type->linked != nullptr) return false;
            chem::string_view written_name;
            if (linked_type->is_named()) {
                written_name = static_cast<NamedLinkedType*>(linked_type)
                                   ->debug_link_name();
            } else if (linked_type->is_value()) {
                auto* value_type = static_cast<LinkedValueType*>(linked_type);
                Value* value = value_type->value;
                if (value != nullptr && value->val_kind() == ValueKind::AccessChain) {
                    auto& parts = value->as_access_chain_unsafe()->values;
                    if (!parts.empty() && parts.back() != nullptr &&
                        parts.back()->val_kind() == ValueKind::Identifier) {
                        written_name = parts.back()->as_identifier_unsafe()->value;
                    }
                } else if (value != nullptr &&
                           value->val_kind() == ValueKind::Identifier) {
                    written_name = value->as_identifier_unsafe()->value;
                }
            }
            if (origin_borrow_view_name(written_name)) return false;
            return true;
        }
        default:
            return false;
    }
}

static bool origin_type_has_unresolved_named(BaseType* type) {
    std::unordered_set<BaseType*> types;
    return origin_type_has_unresolved_named_impl(type, types, 0);
}

static bool extract_from_argument_name(Value* arg, chem::string_view& name) {
    if (arg == nullptr) return false;
    Value* value = arg;
    if (value->val_kind() == ValueKind::AccessChain) {
        auto* chain = value->as_access_chain_unsafe();
        if (chain == nullptr || chain->values.size() != 1) return false;
        value = chain->values[0];
    }
    if (value == nullptr) return false;
    if (value->val_kind() == ValueKind::Identifier) {
        name = value->as_identifier_unsafe()->value;
        return true;
    }
    if (value->val_kind() == ValueKind::String) {
        name = value->as_string_value()->value;
        return true;
    }
    return false;
}

void annot_handler_from(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    auto* func = node != nullptr ? node->as_function() : nullptr;
    if (func == nullptr) {
        parser->error().with_code("SAFE-ORIGIN-001")
            << "@from can only be applied to a function";
        return;
    }
    auto& meta = func->return_origin;
    if (meta.from_annotation) {
        parser->error().with_code("SAFE-ORIGIN-008")
            << "duplicate @from annotation on the same function";
        return;
    }
    meta.from_annotation = true;
    meta.kind = ReturnOriginKind::ExplicitFrom;
    for (Value* arg : args) {
        chem::string_view name;
        if (!extract_from_argument_name(arg, name)) {
            parser->error().with_code("SAFE-ORIGIN-002")
                << "@from arguments must be parameter names or 'static' "
                   "(for example @from(x, y) or @from(static))";
            meta.annotation_had_error = true;
            continue;
        }
        meta.raw_from_args.push_back(
            parser->allocate_view(parser->mod_allocator, name));
    }
}

void resolve_function_origin_metadata(Parser* parser, FunctionDeclaration* decl) {
    if (parser == nullptr || decl == nullptr) return;
    auto& meta = decl->return_origin;
    bool explicit_syntax = !decl->return_lifetime.empty() ||
        origin_type_has_written_lifetime(
            const_cast<BaseType*>(decl->returnType.getType()));
    if (!explicit_syntax) {
        for (FunctionParam* param : decl->params) {
            if (param != nullptr &&
                origin_type_has_written_lifetime(
                    const_cast<BaseType*>(param->type.getType()))) {
                explicit_syntax = true;
                break;
            }
        }
    }
    if (!explicit_syntax && decl->generic_parent != nullptr &&
        !decl->generic_parent->lifetime_params.empty()) {
        explicit_syntax = true;
    }
    meta.uses_explicit_lifetime_syntax = explicit_syntax;

    if (!meta.from_annotation || meta.resolved) {
        meta.raw_from_args.clear();
        return;
    }
    meta.resolved = true;
    if (meta.annotation_had_error) {
        meta.raw_from_args.clear();
        return;
    }
    bool deferred_type_check = false;
    BaseType* return_type =
        const_cast<BaseType*>(decl->returnType.getType());
    if (!origin_type_carries_borrow(return_type)) {
        if (origin_type_has_unresolved_named(return_type)) {
            deferred_type_check = true;
        } else {
            parser->error(decl->get_location()).with_code("SAFE-ORIGIN-006")
                << "@from requires a function whose return type carries a "
                   "reference or borrow origin";
            meta.raw_from_args.clear();
            return;
        }
    }

    bool had_error = false;
    std::vector<uint32_t> indices;
    for (chem::string_view raw : meta.raw_from_args) {
        if (raw == chem::string_view("static")) {
            if (meta.includes_static) {
                parser->error(decl->get_location()).with_code("SAFE-ORIGIN-004")
                    << "duplicate @from argument 'static'";
                had_error = true;
            } else {
                meta.includes_static = true;
            }
            continue;
        }
        int found = -1;
        for (size_t i = 0; i < decl->params.size(); ++i) {
            FunctionParam* param = decl->params[i];
            if (param != nullptr && param->name_view() == raw) {
                found = static_cast<int>(i);
                break;
            }
        }
        if (found < 0) {
            parser->error(decl->get_location()).with_code("SAFE-ORIGIN-003")
                << "unknown @from parameter '" << raw << "'";
            had_error = true;
            continue;
        }
        FunctionParam* param = decl->params[static_cast<size_t>(found)];
        BaseType* param_type =
            const_cast<BaseType*>(param->type.getType());
        if (!origin_type_carries_borrow(param_type)) {
            if (origin_type_has_unresolved_named(param_type)) {
                deferred_type_check = true;
            } else {
                parser->error(decl->get_location()).with_code("SAFE-ORIGIN-007")
                    << "@from parameter '" << raw
                    << "' does not carry a reference or borrow origin";
                had_error = true;
                continue;
            }
        }
        const uint32_t index = static_cast<uint32_t>(found);
        if (std::find(indices.begin(), indices.end(), index) != indices.end()) {
            parser->error(decl->get_location()).with_code("SAFE-ORIGIN-004")
                << "duplicate @from argument '" << raw << "'";
            had_error = true;
            continue;
        }
        indices.push_back(index);
    }
    std::sort(indices.begin(), indices.end());
    indices.erase(std::unique(indices.begin(), indices.end()), indices.end());
    meta.source_param_indices = std::move(indices);
    if (!had_error && meta.source_param_indices.empty() &&
        !meta.includes_static) {
        parser->error(decl->get_location()).with_code("SAFE-ORIGIN-005")
            << "@from requires at least one source parameter name or 'static'";
    }
    meta.raw_from_args.clear();
    if (deferred_type_check && !had_error) {
        // TypeVerify runs the resolved check (and sets resolved = true).
        meta.resolved = false;
    }
}

// -------- A1.27 trusted wrapper audit / escape summaries --------

static void annot_handler_trusted_wrapper(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    auto* func = node != nullptr ? node->as_function() : nullptr;
    if (func == nullptr) {
        parser->error().with_code("SAFE-TRUSTED-002")
            << "@trusted_wrapper can only be applied to a function";
        return;
    }
    auto& meta = func->wrapper_escape;
    if (meta.trusted_annotation) {
        parser->error().with_code("SAFE-TRUSTED-002")
            << "duplicate @trusted_wrapper annotation on the same function";
        meta.annotation_had_error = true;
        return;
    }
    meta.trusted_annotation = true;
    if (!args.empty()) {
        parser->error().with_code("SAFE-TRUSTED-002")
            << "@trusted_wrapper does not take arguments";
        meta.annotation_had_error = true;
    }
}

static void annot_handler_noescape(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    auto* func = node != nullptr ? node->as_function() : nullptr;
    if (func == nullptr) {
        parser->error().with_code("SAFE-TRUSTED-002")
            << "@noescape can only be applied to a function";
        return;
    }
    auto& meta = func->wrapper_escape;
    if (meta.noescape_annotation_seen) {
        parser->error().with_code("SAFE-TRUSTED-002")
            << "duplicate @noescape annotation on the same function";
        meta.annotation_had_error = true;
        return;
    }
    meta.noescape_annotation_seen = true;
    if (args.empty()) {
        parser->error().with_code("SAFE-TRUSTED-002")
            << "@noescape requires at least one parameter name";
        meta.annotation_had_error = true;
        return;
    }
    for (Value* arg : args) {
        chem::string_view name;
        if (!extract_from_argument_name(arg, name) || name.empty()) {
            parser->error().with_code("SAFE-TRUSTED-002")
                << "@noescape arguments must be parameter names "
                   "(for example @noescape(ptr) or @noescape(\"ptr\"))";
            meta.annotation_had_error = true;
            continue;
        }
        meta.raw_noescape.push_back(
            parser->allocate_view(parser->mod_allocator, name));
    }
}

static void annot_handler_returns_scope(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    auto* func = node != nullptr ? node->as_function() : nullptr;
    if (func == nullptr) {
        parser->error().with_code("SAFE-TRUSTED-002")
            << "@returns_scope can only be applied to a function";
        return;
    }
    auto& meta = func->wrapper_escape;
    if (meta.returns_scope_annotation_seen) {
        parser->error().with_code("SAFE-TRUSTED-002")
            << "duplicate @returns_scope annotation on the same function";
        meta.annotation_had_error = true;
        return;
    }
    meta.returns_scope_annotation_seen = true;
    if (args.empty()) {
        parser->error().with_code("SAFE-TRUSTED-002")
            << "@returns_scope requires at least one parameter name";
        meta.annotation_had_error = true;
        return;
    }
    for (Value* arg : args) {
        chem::string_view name;
        if (!extract_from_argument_name(arg, name) || name.empty()) {
            parser->error().with_code("SAFE-TRUSTED-002")
                << "@returns_scope arguments must be parameter names "
                   "(for example @returns_scope(state))";
            meta.annotation_had_error = true;
            continue;
        }
        meta.raw_returns_scope.push_back(
            parser->allocate_view(parser->mod_allocator, name));
    }
}

static bool wrapper_named_type_name(BaseType* type, chem::string_view& name) {
    if (type == nullptr || type->kind() != BaseTypeKind::Linked) return false;
    auto* linked = type->as_linked_type_unsafe();
    if (linked->linked != nullptr &&
        linked->linked->kind() == ASTNodeKind::GenericTypeParam) {
        name = linked->linked->as_generic_type_param_unsafe()->identifier;
        return true;
    }
    if (linked->is_named()) {
        name = static_cast<NamedLinkedType*>(linked)->debug_link_name();
        return true;
    }
    if (linked->is_value()) {
        auto* value_type = static_cast<LinkedValueType*>(linked);
        Value* value = value_type->value;
        if (value != nullptr && value->val_kind() == ValueKind::AccessChain) {
            auto& parts = value->as_access_chain_unsafe()->values;
            if (!parts.empty() && parts.back() != nullptr &&
                parts.back()->val_kind() == ValueKind::Identifier) {
                name = parts.back()->as_identifier_unsafe()->value;
                return true;
            }
        } else if (value != nullptr && value->val_kind() == ValueKind::Identifier) {
            name = value->as_identifier_unsafe()->value;
            return true;
        }
    }
    return false;
}

static bool wrapper_is_bare_generic_param(BaseType* type, FunctionDeclaration* decl) {
    if (type == nullptr || decl == nullptr || decl->generic_parent == nullptr) {
        return false;
    }
    chem::string_view written;
    if (!wrapper_named_type_name(type, written)) return false;
    for (GenericTypeParameter* gp : decl->generic_parent->generic_params) {
        if (gp != nullptr && gp->identifier == written) return true;
    }
    return false;
}

static bool wrapper_param_type_eligible(BaseType* type, FunctionDeclaration* decl) {
    if (type == nullptr) return false;
    switch (type->kind()) {
        case BaseTypeKind::Reference:
        case BaseTypeKind::Pointer:
        case BaseTypeKind::Function:
        case BaseTypeKind::CapturingFunction:
        case BaseTypeKind::Dynamic:
            return true;
        case BaseTypeKind::Linked: {
            if (wrapper_is_bare_generic_param(type, decl)) return true;
            if (origin_type_carries_borrow(type)) return true;
            auto* linked = type->as_linked_type_unsafe();
            if (linked->linked != nullptr &&
                linked->linked->kind() == ASTNodeKind::GenericTypeParam) {
                return true;
            }
            return false;
        }
        default:
            return origin_type_carries_borrow(type);
    }
}

static bool wrapper_type_contains_pointer_impl(
        BaseType* type,
        std::unordered_set<BaseType*>& seen,
        unsigned depth) {
    if (type == nullptr || depth > 16) return false;
    if (!seen.insert(type).second) return false;
    switch (type->kind()) {
        case BaseTypeKind::Pointer:
            return true;
        case BaseTypeKind::Reference:
            return wrapper_type_contains_pointer_impl(
                type->as_reference_type_unsafe()->type, seen, depth + 1);
        case BaseTypeKind::Array:
            return wrapper_type_contains_pointer_impl(
                const_cast<BaseType*>(
                    type->as_array_type_unsafe()->elem_type.getType()),
                seen, depth + 1);
        case BaseTypeKind::Generic: {
            auto* gen = type->as_generic_type_unsafe();
            for (auto& arg : gen->types) {
                if (wrapper_type_contains_pointer_impl(
                        const_cast<BaseType*>(arg.getType()), seen, depth + 1)) {
                    return true;
                }
            }
            return false;
        }
        case BaseTypeKind::Function: {
            auto* fn = type->as_function_type_unsafe();
            for (FunctionParam* param : fn->params) {
                if (param != nullptr &&
                    wrapper_type_contains_pointer_impl(
                        const_cast<BaseType*>(param->type.getType()), seen,
                        depth + 1)) {
                    return true;
                }
            }
            return wrapper_type_contains_pointer_impl(
                const_cast<BaseType*>(fn->returnType.getType()), seen,
                depth + 1);
        }
        case BaseTypeKind::CapturingFunction: {
            auto* fn = type->as_capturing_func_type_unsafe();
            if (wrapper_type_contains_pointer_impl(
                    const_cast<BaseType*>(fn->func_type.getType()), seen,
                    depth + 1)) {
                return true;
            }
            if (wrapper_type_contains_pointer_impl(
                    const_cast<BaseType*>(fn->instance_type.getType()), seen,
                    depth + 1)) {
                return true;
            }
            return fn->capture_env &&
                   wrapper_type_contains_pointer_impl(
                       const_cast<BaseType*>(fn->capture_env.getType()), seen,
                       depth + 1);
        }
        case BaseTypeKind::Dynamic:
            return wrapper_type_contains_pointer_impl(
                type->as_dynamic_type_unsafe()->referenced, seen, depth + 1);
        case BaseTypeKind::Linked: {
            auto* linked = type->as_linked_type_unsafe();
            if (linked->linked != nullptr &&
                linked->linked->kind() == ASTNodeKind::TypealiasStmt) {
                return wrapper_type_contains_pointer_impl(
                    const_cast<BaseType*>(
                        linked->linked->as_typealias_unsafe()->actual_type.getType()),
                    seen, depth + 1);
            }
            BaseType* canonical = type->canonical();
            if (canonical != nullptr && canonical != type) {
                return wrapper_type_contains_pointer_impl(canonical, seen,
                                                          depth + 1);
            }
            return false;
        }
        default: {
            BaseType* canonical = type->canonical();
            if (canonical != nullptr && canonical != type) {
                return wrapper_type_contains_pointer_impl(canonical, seen,
                                                          depth + 1);
            }
            return false;
        }
    }
}

static bool wrapper_signature_contains_raw_pointer(FunctionDeclaration* decl) {
    if (decl == nullptr) return false;
    std::unordered_set<BaseType*> seen;
    if (wrapper_type_contains_pointer_impl(
            const_cast<BaseType*>(decl->returnType.getType()), seen, 0)) {
        return true;
    }
    for (FunctionParam* param : decl->params) {
        if (param == nullptr) continue;
        if (wrapper_type_contains_pointer_impl(
                const_cast<BaseType*>(param->type.getType()), seen, 0)) {
            return true;
        }
    }
    return false;
}

static bool wrapper_type_supported_for_escape(BaseType* type, unsigned depth) {
    if (type == nullptr || depth > 16) return false;
    switch (type->kind()) {
        case BaseTypeKind::Reference:
            return wrapper_type_supported_for_escape(
                type->as_reference_type_unsafe()->type, depth + 1);
        case BaseTypeKind::Pointer:
            return wrapper_type_supported_for_escape(
                type->as_pointer_type_unsafe()->type, depth + 1);
        case BaseTypeKind::Array:
            return wrapper_type_supported_for_escape(
                const_cast<BaseType*>(
                    type->as_array_type_unsafe()->elem_type.getType()),
                depth + 1);
        case BaseTypeKind::Function: {
            auto* fn = type->as_function_type_unsafe();
            if (fn->isAsync() || fn->requiresUnsafe() || fn->isCapturing() ||
                fn->isVariadic()) {
                return false;
            }
            if (origin_type_carries_borrow(
                    const_cast<BaseType*>(fn->returnType.getType()))) {
                return false;
            }
            for (FunctionParam* param : fn->params) {
                if (param != nullptr &&
                    !wrapper_type_supported_for_escape(
                        const_cast<BaseType*>(param->type.getType()),
                        depth + 1)) {
                    return false;
                }
            }
            if (fn->returnType) {
                BaseType* ret = const_cast<BaseType*>(fn->returnType.getType());
                if (ret != nullptr && ret->kind() != BaseTypeKind::Void &&
                    !wrapper_type_supported_for_escape(ret, depth + 1)) {
                    return false;
                }
            }
            return true;
        }
        case BaseTypeKind::CapturingFunction:
        case BaseTypeKind::Dynamic:
            return false;
        case BaseTypeKind::Generic: {
            auto* gen = type->as_generic_type_unsafe();
            for (auto& arg : gen->types) {
                if (!wrapper_type_supported_for_escape(
                        const_cast<BaseType*>(arg.getType()), depth + 1)) {
                    return false;
                }
            }
            // Borrow views (`str`, `span`, `mut_span`, `string_view`) carry a
            // lifetime/borrow summary implicitly; their arguments are checked
            // above. Other generic types are allowed for pass-through wrappers.
            return true;
        }
        case BaseTypeKind::Linked: {
            auto* linked = type->as_linked_type_unsafe();
            if (linked->linked != nullptr &&
                linked->linked->kind() == ASTNodeKind::TypealiasStmt) {
                return wrapper_type_supported_for_escape(
                    const_cast<BaseType*>(
                        linked->linked->as_typealias_unsafe()->actual_type.getType()),
                    depth + 1);
            }
            return true;
        }
        default:
            return true;
    }
}

static bool wrapper_object_is_namespace_or_file(ASTNode* node) {
    ASTNode* current = node;
    while (current != nullptr) {
        switch (current->kind()) {
            case ASTNodeKind::NamespaceDecl:
                current = current->parent();
                continue;
            case ASTNodeKind::FileScope:
            case ASTNodeKind::ModuleScope:
                return true;
            default:
                return false;
        }
    }
    return false;
}

static bool wrapper_derive_qualified_name(FunctionDeclaration* decl, std::string& out) {
    if (decl == nullptr || decl->name_view().empty()) return false;
    std::vector<std::string> parts;
    ASTNode* current = decl->parent();
    while (current != nullptr) {
        switch (current->kind()) {
            case ASTNodeKind::NamespaceDecl: {
                auto* ns = current->as_namespace_unsafe();
                if (ns->identifier.empty()) return false;
                parts.emplace_back(ns->identifier.data(), ns->identifier.size());
                current = current->parent();
                continue;
            }
            case ASTNodeKind::FileScope:
            case ASTNodeKind::ModuleScope:
                current = nullptr;
                continue;
            default:
                return false;
        }
    }
    std::reverse(parts.begin(), parts.end());
    out.clear();
    for (const std::string& part : parts) {
        if (!out.empty()) out += "::";
        out += part;
    }
    if (!out.empty()) out += "::";
    out.append(decl->name_view().data(), decl->name_view().size());
    return true;
}

void resolve_function_wrapper_metadata(Parser* parser, FunctionDeclaration* decl) {
    if (parser == nullptr || decl == nullptr) return;
    auto& meta = decl->wrapper_escape;
    const bool annotated =
        meta.trusted_annotation || meta.noescape_annotation_seen ||
        meta.returns_scope_annotation_seen;
    if (!annotated) return;
    meta.resolved = true;
    meta.summary_annotation =
        meta.noescape_annotation_seen || meta.returns_scope_annotation_seen;
    if (meta.annotation_had_error) {
        meta.raw_noescape.clear();
        meta.raw_returns_scope.clear();
        return;
    }

    bool had_error = false;
    auto fail = [&](const chem::string_view& message) {
        parser->error(decl->get_location()).with_code("SAFE-TRUSTED-002")
            << message;
        had_error = true;
    };

    if (!meta.trusted_annotation && meta.summary_annotation) {
        fail("@noescape/@returns_scope require @trusted_wrapper on the same function");
    }
    if (decl->is_extern()) {
        fail("@trusted_wrapper wrapper declarations cannot be @extern/bodyless");
    }
    if (decl->isVariadic()) {
        fail("@trusted_wrapper wrapper declarations cannot be variadic");
    }
    if (decl->is_async()) {
        fail("@trusted_wrapper wrapper declarations cannot be async");
    }
    if (decl->return_origin.from_annotation) {
        fail("@trusted_wrapper cannot be combined with @from on the same function");
    }
    if (!decl->return_lifetime.empty() ||
        (decl->generic_parent != nullptr &&
         !decl->generic_parent->lifetime_params.empty())) {
        fail("@trusted_wrapper does not support declaration-level explicit lifetime parameters");
    }
    if (decl->isExtensionFn() || decl->has_self_param() ||
        !wrapper_object_is_namespace_or_file(decl->parent())) {
        fail("@trusted_wrapper is only supported on free functions in a file or namespace (not methods/containers)");
    }

    const size_t param_count = decl->params.size();
    std::vector<uint8_t> classification(param_count,
                                        static_cast<uint8_t>(WrapperParamEscape::Unspecified));
    std::vector<uint32_t> returns_scope_indices;

    auto apply_names = [&](const std::vector<chem::string_view>& raw,
                           WrapperParamEscape kind,
                           const char* annotation_name) {
        for (chem::string_view raw_name : raw) {
            int found = -1;
            for (size_t i = 0; i < decl->params.size(); ++i) {
                FunctionParam* param = decl->params[i];
                if (param != nullptr && param->name_view() == raw_name) {
                    found = static_cast<int>(i);
                    break;
                }
            }
            if (found < 0) {
                parser->error(decl->get_location())
                        .with_code("SAFE-TRUSTED-002")
                    << "unknown @" << annotation_name << " parameter '"
                    << raw_name << "'";
                had_error = true;
                continue;
            }
            const uint32_t index = static_cast<uint32_t>(found);
            const uint8_t byte = static_cast<uint8_t>(kind);
            if (classification[index] == byte) {
                parser->error(decl->get_location())
                        .with_code("SAFE-TRUSTED-002")
                    << "duplicate @" << annotation_name << " parameter '"
                    << raw_name << "'";
                had_error = true;
                continue;
            }
            if (classification[index] !=
                static_cast<uint8_t>(WrapperParamEscape::Unspecified)) {
                parser->error(decl->get_location())
                        .with_code("SAFE-TRUSTED-002")
                    << "parameter '" << raw_name
                    << "' cannot be both @noescape and @returns_scope";
                had_error = true;
                continue;
            }
            classification[index] = byte;
            if (kind == WrapperParamEscape::ReturnsScope) {
                returns_scope_indices.push_back(index);
            }
        }
    };
    apply_names(meta.raw_noescape, WrapperParamEscape::NoEscape, "noescape");
    apply_names(meta.raw_returns_scope, WrapperParamEscape::ReturnsScope,
                "returns_scope");

    for (size_t i = 0; i < decl->params.size(); ++i) {
        FunctionParam* param = decl->params[i];
        BaseType* type =
            param != nullptr && param->type
                ? const_cast<BaseType*>(param->type.getType())
                : nullptr;
        const bool eligible = wrapper_param_type_eligible(type, decl);
        const uint8_t cls = classification[i];
        if (cls == static_cast<uint8_t>(WrapperParamEscape::Unspecified)) {
            if ((meta.trusted_annotation || meta.summary_annotation) &&
                eligible) {
                parser->error(decl->get_location())
                        .with_code("SAFE-TRUSTED-002")
                    << "eligible parameter '"
                    << (param ? param->name_view() : chem::string_view())
                    << "' must be classified with @noescape or @returns_scope";
                had_error = true;
            }
            continue;
        }
        if (!eligible) {
            parser->error(decl->get_location())
                    .with_code("SAFE-TRUSTED-002")
                << "parameter '"
                << (param ? param->name_view() : chem::string_view())
                << "' is not a borrow/pointer/callback eligible parameter";
            had_error = true;
            continue;
        }
        if (!wrapper_type_supported_for_escape(type, 0)) {
            parser->error(decl->get_location())
                    .with_code("SAFE-TRUSTED-002")
                << "parameter '"
                << (param ? param->name_view() : chem::string_view())
                << "' uses an unsupported dynamic/closure/unsafe/async or "
                   "borrow-returning callback type for a trusted wrapper summary";
            had_error = true;
            continue;
        }
        if (cls == static_cast<uint8_t>(WrapperParamEscape::ReturnsScope) &&
            !origin_type_carries_borrow(type)) {
            parser->error(decl->get_location())
                    .with_code("SAFE-TRUSTED-002")
                << "@returns_scope parameter '"
                << (param ? param->name_view() : chem::string_view())
                << "' must carry a reference or borrow origin";
            had_error = true;
        }
    }

    if (!returns_scope_indices.empty() &&
        !origin_type_carries_borrow(
            const_cast<BaseType*>(decl->returnType.getType()))) {
        parser->error(decl->get_location()).with_code("SAFE-TRUSTED-002")
            << "@returns_scope requires a function whose return type carries "
               "a reference or borrow origin";
        had_error = true;
    }
    std::sort(returns_scope_indices.begin(), returns_scope_indices.end());
    returns_scope_indices.erase(
        std::unique(returns_scope_indices.begin(), returns_scope_indices.end()),
        returns_scope_indices.end());

    if (meta.trusted_annotation && decl->is_linkage_public() &&
        wrapper_signature_contains_raw_pointer(decl)) {
        parser->error(decl->get_location()).with_code("SAFE-TRUSTED-004")
            << "@trusted_wrapper cannot be applied to a public function whose "
               "signature contains a raw pointer";
        had_error = true;
    }

    if (meta.trusted_annotation) {
        ModuleScope* module_scope = decl->get_mod_scope();
        std::string module_name;
        if (module_scope != nullptr) {
            module_name.assign(module_scope->module_name.data(),
                               module_scope->module_name.size());
        }
        std::string qualified_name;
        const bool has_qualified =
            wrapper_derive_qualified_name(decl, qualified_name);
        const std::string_view file_path = parser->file_path();
        if (!has_qualified ||
            !is_trusted_wrapper_listed(module_name, file_path,
                                       qualified_name)) {
            parser->error(decl->get_location()).with_code("SAFE-TRUSTED-001")
                << "@trusted_wrapper declaration is not present in the "
                   "committed audit allowlist";
            had_error = true;
        }
    }

    meta.raw_noescape.clear();
    meta.raw_returns_scope.clear();
    if (had_error) {
        meta.trusted_accepted = false;
        meta.param_escape.clear();
        return;
    }

    meta.trusted_accepted = meta.trusted_annotation;
    meta.param_escape = std::move(classification);
    if (!returns_scope_indices.empty() ||
        origin_type_carries_borrow(
            const_cast<BaseType*>(decl->returnType.getType()))) {
        auto& origin = decl->return_origin;
        origin.kind = ReturnOriginKind::ExplicitFrom;
        origin.from_annotation = false;
        origin.resolved = true;
        origin.source_param_indices = std::move(returns_scope_indices);
        origin.includes_static = true;
    }
}

void annot_handler_no_drop(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    const auto container = node->get_master_members_container();
    if (container) {
        container->no_drop = true;
    } else {
        parser->error("attribute @no_drop can only be applied to structs, unions or variants");
    }
}

void annot_handler_non_dyn(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    if (node->kind() == ASTNodeKind::InterfaceDecl) {
        node->as_interface_def_unsafe()->set_non_dynamic(true);
    } else {
        parser->error("attribute @non_dyn can only be applied to interfaces");
    }
}

void annot_handler_partial_instantiate(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    if (node->kind() == ASTNodeKind::TypealiasStmt) {
        const auto alias = node->as_typealias_unsafe();
        const auto gen = alias->generic_parent;
        if (gen != nullptr) {
            gen->is_partial_instantiate = true;
            return;
        }
    }
    parser->error("attribute @partial_instantiate can only be applied to generic type aliases");
}

void annot_handler_never_destructed(Parser* parser, ASTNode* node, std::vector<Value*>& args) {
    if(node->kind() == ASTNodeKind::VarInitStmt) {
        node->as_var_init_unsafe()->set_never_destructed(true);
    } else {
        parser->error("@never_destructed only applies to top level variables or constants");
    }
}

void AnnotationController::initialize() {

    // initialize intrinsic annotations
    definitions = {
            { "inline", { annot_handler_inline, "inline", AnnotationDefType::Handler } },
            { "inline.always", { annot_handler_inline_always, "inline.always", AnnotationDefType::Handler } },
            { "noinline", { annot_handler_noinline, "noinline", AnnotationDefType::Handler } },
            { "inline.no", { annot_handler_noinline, "inline.no", AnnotationDefType::Handler } },
            { "compiler.inline", { annot_handler_compiler_inline, "compiler.inline", AnnotationDefType::Handler } },
            { "size:opt", { annot_handler_size_opt, "size:opt", AnnotationDefType::Handler } },
            { "size:min", { annot_handler_size_min, "size:min", AnnotationDefType::Handler } },
            { "compiler.interface", { annot_handler_compiler_interface, "compiler.interface", AnnotationDefType::Handler } },
            { "no_mangle", { annot_handler_no_mangle, "no_mangle", AnnotationDefType::Handler } },
            { "export", { annot_handler_no_mangle, "export", AnnotationDefType::Handler } },
            { "constructor", { annot_handler_constructor, "constructor", AnnotationDefType::Handler } },
            { "make", { annot_handler_constructor, "make", AnnotationDefType::Handler } },
            { "expand", { annot_handler_expand, "expand", AnnotationDefType::Handler } },
            { "delete", { annot_handler_delete, "delete", AnnotationDefType::Handler } },
            { "unsafe", { annot_handler_unsafe, "unsafe", AnnotationDefType::Handler } },
            { "scoped_callback", { annot_handler_scoped_callback, "scoped_callback", AnnotationDefType::Handler } },
            { "never_destructed", { annot_handler_never_destructed, "never_destructed", AnnotationDefType::Handler } },
            { "stdcall", { annot_handler_stdcall, "stdcall", AnnotationDefType::Handler } },
            { "dllimport", { annot_handler_dllimport, "dllimport", AnnotationDefType::Handler } },
            { "dllexport", { annot_handler_dllexport, "dllexport", AnnotationDefType::Handler } },
            { "no_init", { annot_handler_no_init, "no_init", AnnotationDefType::Handler } },
            { "anonymous", { annot_handler_anonymous, "anonymous", AnnotationDefType::Handler } },
            { "const", { annot_handler_const, "const", AnnotationDefType::Handler } },
            { "retained", { annot_handler_retained, "retained", AnnotationDefType::Handler } },
            { "extern", { annot_handler_extern, "extern", AnnotationDefType::Handler } },
            { "implicit", { annot_handler_implicit, "implicit", AnnotationDefType::Handler } },
            { "direct_init", { annot_handler_direct_init, "direct_init", AnnotationDefType::Handler } },
            { "thread_local", { annot_handler_thread_local, "thread_local", AnnotationDefType::Handler } },
            { "volatile", { annot_handler_volatile, "volatile", AnnotationDefType::Handler } },
            { "maxalign", { annot_handler_maxalign, "maxalign", AnnotationDefType::Handler } },
            { "no_return", { annot_handler_no_return, "no_return", AnnotationDefType::Handler } },
            { "cpp", { annot_handler_cpp, "cpp", AnnotationDefType::Handler } },
            { "static", { annot_handler_static, "static", AnnotationDefType::Handler } },
            { "override", { annot_handler_override, "override", AnnotationDefType::Handler } },
            { "deprecated", { annot_handler_deprecated, "deprecated", AnnotationDefType::Handler } },
            { "align", { annot_handler_align, "align", AnnotationDefType::Handler } },
            { "packed", { annot_handler_packed, "packed", AnnotationDefType::Handler } },
            { "repr", { annot_handler_repr, "repr", AnnotationDefType::Handler } },
            { "no_drop", { annot_handler_no_drop, "no_drop", AnnotationDefType::Handler } },
            { "overflow", { annot_handler_overflow, "overflow", AnnotationDefType::Handler } },
            { "checkfree", { annot_handler_checkfree, "checkfree", AnnotationDefType::Handler } },
            { "from", { annot_handler_from, "from", AnnotationDefType::Handler } },
            { "trusted_wrapper", { annot_handler_trusted_wrapper, "trusted_wrapper", AnnotationDefType::Handler } },
            { "noescape", { annot_handler_noescape, "noescape", AnnotationDefType::Handler } },
            { "returns_scope", { annot_handler_returns_scope, "returns_scope", AnnotationDefType::Handler } },
            // A marker for typed `#universal` props: the field is omitted from the client
            // payload and the SSR attributes when the caller does not pass it, so the body
            // sees the prop as absent (the runtime props object has no key) instead of a
            // fabricated default. Universe/HTML CBI reject nothing about it; the plugins
            // only stop requiring the field and stop injecting a value.
            { "optional", { nullptr, "optional", AnnotationDefType::Marker } },
            { "non_dyn", { annot_handler_non_dyn, "non_dyn", AnnotationDefType::Handler } },
            { "partial_instantiate", { annot_handler_partial_instantiate, "partial_instantiate", AnnotationDefType::Handler } },

            // single marker annotations
            {"test.before_each", { .policy = SingleMarkerMultiplePolicy::Override, .name = "test.before_each", .type = AnnotationDefType::SingleMarker }},
            {"test.after_each", { .policy = SingleMarkerMultiplePolicy::Override, .name = "test.after_each", .type = AnnotationDefType::SingleMarker }},

            // marker annotations
            { "test.id", { nullptr, "test.id", AnnotationDefType::Marker }},
            { "test.name", { nullptr, "test.name", AnnotationDefType::Marker }},
            { "test.group", { nullptr, "test.group", AnnotationDefType::Marker }},
            { "test.pass_on_crash", { nullptr, "test.pass_on_crash", AnnotationDefType::Marker }},
            { "test.ignore", { nullptr, "test.ignore", AnnotationDefType::Marker }},
            { "test.timeout", { nullptr, "test.timeout", AnnotationDefType::Marker }},
            { "test.retry", { nullptr, "test.retry", AnnotationDefType::Marker }},
            { "test.benchmark", { nullptr, "test.benchmark", AnnotationDefType::Marker }},

    };

    // reserving memory for faster operations
    definitions.reserve(128);
    collections.reserve(32);
    marked.reserve(128);
    single_marked.reserve(32);

}

void AnnotationController::ensure_test_resources() {
    collections.front().nodes.reserve(512);
}

bool AnnotationController::mark_single(ASTNode* node, AnnotationDefinition& definition, std::vector<Value*>& arguments) {
    std::lock_guard lock(single_marker_mutex);
    switch(definition.policy) {
        case SingleMarkerMultiplePolicy::Override:
            mark_single_emplace(node, definition, arguments);
            break;
        case SingleMarkerMultiplePolicy::Ignore:
            if(!single_marked.contains(definition.name)) {
                mark_single_emplace(node, definition, arguments);
            }
            break;
        case SingleMarkerMultiplePolicy::Error:
            if(single_marked.contains(definition.name)) {
                return true;
            } else {
                mark_single_emplace(node, definition, arguments);
            }
            break;
    }
    return false;
}

bool AnnotationController::handle_annotation(AnnotationDefinition& definition, Parser* parser, ASTNode* node, std::vector<Value*>& arguments) {
    switch(definition.type) {
        case AnnotationDefType::Handler:
            definition.handler(parser, node, arguments);
            return true;
        case AnnotationDefType::SingleMarker:
            if(mark_single(node, definition, arguments)) {
                parser->error() << "single annotation with name '" << definition.name << "' already marks an existing declaration";
            }
            return true;
        case AnnotationDefType::Marker:
            mark(node, definition, arguments);
            return true;
        case AnnotationDefType::Collector:
            collect(node, definition, arguments);
            return true;
        case AnnotationDefType::MarkerAndCollector:
            mark_and_collect(node, definition, arguments);
            return true;
        default:
            return false;
    }
}