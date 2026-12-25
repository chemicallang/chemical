// Copyright (c) Chemical Language Foundation 2025.

#include "AnnotationController.h"
#include "compiler/cbi/model/CompilerBinder.h"
#include "parser/Parser.h"
#include "ast/structures/StructDefinition.h"
#include "ast/structures/StructMember.h"
#include "ast/structures/InterfaceDefinition.h"
#include "ast/structures/VariantDefinition.h"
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
#include <algorithm>
#include <unordered_set>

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
    return name == chem::string_view("span") ||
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
        case BaseTypeKind::Reference:
            return true;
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
            for (chem::string_view lifetime : gen->lifetime_args) {
                if (!lifetime.empty()) return true;
            }
            if (origin_borrow_view_name(generic_referenced_name(gen))) {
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
                        if (member != nullptr &&
                            member->kind() == ASTNodeKind::StructMember) {
                            auto* field = member->as_struct_member_unsafe();
                            if (field != nullptr &&
                                origin_type_carries_borrow_impl(
                                    const_cast<BaseType*>(field->type.getType()),
                                    types, containers, depth + 1)) {
                                return true;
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
                        if (member != nullptr &&
                            member->kind() == ASTNodeKind::StructMember) {
                            auto* field = member->as_struct_member_unsafe();
                            if (field != nullptr &&
                                origin_type_carries_borrow_impl(
                                    const_cast<BaseType*>(field->type.getType()),
                                    types, containers, depth + 1)) {
                                return true;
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
    if (!origin_type_carries_borrow(
            const_cast<BaseType*>(decl->returnType.getType()))) {
        parser->error(decl->get_location()).with_code("SAFE-ORIGIN-006")
            << "@from requires a function whose return type carries a "
               "reference or borrow origin";
        meta.raw_from_args.clear();
        return;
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
        if (!origin_type_carries_borrow(
                const_cast<BaseType*>(param->type.getType()))) {
            parser->error(decl->get_location()).with_code("SAFE-ORIGIN-007")
                << "@from parameter '" << raw
                << "' does not carry a reference or borrow origin";
            had_error = true;
            continue;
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