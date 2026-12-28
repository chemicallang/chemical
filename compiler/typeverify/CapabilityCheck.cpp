// Copyright (c) Chemical Language Foundation 2025.

#include "CapabilityCheck.h"
#include "compiler/ASTDiagnoser.h"
#include "compiler/lab/LabModule.h"
#include "compiler/lab/ModuleCapabilities.h"
#include "ast/structures/ModuleScope.h"
#include "preprocess/visitors/RecursiveVisitor.h"

#include "ast/structures/FunctionDeclaration.h"
#include "ast/structures/FunctionParam.h"
#include "ast/structures/GenericFuncDecl.h"
#include "ast/structures/GenericStructDecl.h"
#include "ast/structures/GenericUnionDecl.h"
#include "ast/structures/GenericVariantDecl.h"
#include "ast/structures/GenericInterfaceDecl.h"
#include "ast/structures/GenericImplDecl.h"
#include "ast/structures/GenericTypeDecl.h"
#include "ast/structures/ImplDefinition.h"
#include "ast/structures/InterfaceDefinition.h"
#include "ast/structures/MembersContainer.h"
#include "ast/structures/Namespace.h"
#include "ast/structures/StructDefinition.h"
#include "ast/structures/StructMember.h"
#include "ast/structures/UnionDef.h"
#include "ast/structures/UnsafeBlock.h"
#include "ast/structures/VariantDefinition.h"
#include "ast/structures/VariantMember.h"
#include "ast/structures/VariantMemberParam.h"
#include "ast/statements/AliasStmt.h"
#include "ast/statements/DeallocStmt.h"
#include "ast/statements/DestructStmt.h"
#include "ast/statements/EmbeddedNode.h"
#include "ast/statements/InlineAsmStmt.h"
#include "ast/statements/ThrowStatement.h"
#include "ast/statements/Typealias.h"
#include "ast/statements/Unreachable.h"
#include "ast/statements/VarInit.h"
#include "ast/types/ArrayType.h"
#include "ast/types/CapturingFunctionType.h"
#include "ast/types/DynamicType.h"
#include "ast/types/ExpressionType.h"
#include "ast/types/FunctionType.h"
#include "ast/types/GenericType.h"
#include "ast/types/IfType.h"
#include "ast/types/LinkedType.h"
#include "ast/types/LiteralType.h"
#include "ast/types/MaybeRuntimeType.h"
#include "ast/types/PointerType.h"
#include "ast/types/ReferenceType.h"
#include "ast/types/RuntimeType.h"
#include "ast/types/StructType.h"
#include "ast/types/UnionType.h"
#include "ast/values/AddrOfValue.h"
#include "ast/values/AlignOfValue.h"
#include "ast/values/CastedValue.h"
#include "ast/values/DynamicValue.h"
#include "ast/values/FunctionCall.h"
#include "ast/values/LambdaFunction.h"
#include "ast/values/NewTypedValue.h"
#include "ast/values/OffsetOfValue.h"
#include "ast/values/SizeOfValue.h"
#include "ast/values/TypeInsideValue.h"
#include "ast/values/UnsafeValue.h"
#include "ast/values/VariableIdentifier.h"
#include "ast/values/ZeroedValue.h"

#include <string>
#include <utility>
#include <vector>

namespace {

struct BuiltinServiceRule {
    const char* module_name;
    ModuleCapability capability;
    const char* code;
};

// Committed built-in service classification table. Only standard-library
// modules with an empty scope name match (a scoped user package is not a
// built-in service). A local unscoped package named e.g. `fs` is conservatively
// classified as `fs`, which can only reject in an opt-in capped module.
constexpr BuiltinServiceRule kBuiltinServices[] = {
    { "fs", ModuleCapability::Fs, "SAFE-CAP-001" },
    { "net", ModuleCapability::Net, "SAFE-CAP-002" },
    { "environment", ModuleCapability::Env, "SAFE-CAP-003" },
    { "process", ModuleCapability::Process, "SAFE-CAP-004" },
};

class CapabilityChecker : public RecursiveVisitor<CapabilityChecker> {
public:

    ASTDiagnoser& diagnoser;
    LabModule* active_module = nullptr;

    explicit CapabilityChecker(ASTDiagnoser& diagnoser) : diagnoser(diagnoser) {}

    bool policy_active() const {
        return active_module != nullptr && active_module->declares_capabilities();
    }

    bool has(ModuleCapability cap) const {
        return active_module != nullptr && active_module->has_capability(cap);
    }

    bool has_all() const {
        return active_module != nullptr && active_module->has_all_capabilities();
    }

    std::string module_label() const {
        if (!active_module) return std::string("module");
        return active_module->format(':');
    }

    struct Reported {
        SourceLocation location;
        const char* code;
    };
    std::vector<Reported> reported;
    bool suppress_function_reference = false;

    bool already_reported(SourceLocation location, const char* code) {
        for (const auto& r : reported) {
            if (r.location.encoded == location.encoded && r.code == code) return true;
        }
        reported.push_back({ location, code });
        return false;
    }

    void report_missing(ModuleCapability cap, const char* code, SourceLocation location,
                        const std::string& what) {
        if (!policy_active() || has(cap)) return;
        if (already_reported(location, code)) return;
        const auto name = capability_name(cap);
        auto& diag = diagnoser.error(location).with_code(code);
        diag << "module '" << module_label() << "' declares caps without '" << name
             << "', but " << what << "; add '" << name
             << "' to caps { ... } in chemical.mod";
    }

    void report_unsafe(SourceLocation location, const std::string& what) {
        report_missing(ModuleCapability::Unsafe, "SAFE-CAP-005", location, what);
    }

    void report_ffi(SourceLocation location, const std::string& what) {
        report_missing(ModuleCapability::Ffi, "SAFE-CAP-006", location, what);
    }

    void report_indirect(SourceLocation location, const std::string& what) {
        if (!policy_active() || has_all()) return;
        if (already_reported(location, "SAFE-CAP-007")) return;
        auto& diag = diagnoser.error(location).with_code("SAFE-CAP-007");
        diag << "module '" << module_label() << "' " << what
             << "; capability set cannot be proven; avoid indirect calls, or add all "
                "capabilities 'fs, net, env, process, unsafe, ffi' to caps { ... } in chemical.mod";
    }

    // ---- raw pointer type detection --------------------------------------

    bool type_has_raw_pointer(BaseType* type, int depth = 0) {
        if (type == nullptr || depth > 24) return false;
        switch (type->kind()) {
            case BaseTypeKind::Pointer:
                return true;
            case BaseTypeKind::Array:
                return type_has_raw_pointer(
                    const_cast<BaseType*>(type->as_array_type_unsafe()->elem_type.getType()), depth + 1);
            case BaseTypeKind::Function: {
                auto* fn = type->as_function_type_unsafe();
                if (type_has_raw_pointer(const_cast<BaseType*>(fn->returnType.getType()), depth + 1)) return true;
                for (auto* p : fn->params) {
                    if (p && type_has_raw_pointer(const_cast<BaseType*>(p->type.getType()), depth + 1)) return true;
                }
                return false;
            }
            case BaseTypeKind::CapturingFunction: {
                auto* fn = type->as_capturing_func_type_unsafe();
                return type_has_raw_pointer(const_cast<BaseType*>(fn->func_type.getType()), depth + 1) ||
                       type_has_raw_pointer(const_cast<BaseType*>(fn->instance_type.getType()), depth + 1);
            }
            case BaseTypeKind::Reference:
                return type_has_raw_pointer(
                    type->as_reference_type_unsafe()->type, depth + 1);
            case BaseTypeKind::Generic: {
                auto* gen = type->as_generic_type_unsafe();
                for (auto& arg : gen->types) {
                    if (type_has_raw_pointer(const_cast<BaseType*>(arg.getType()), depth + 1)) return true;
                }
                return false;
            }
            case BaseTypeKind::Linked: {
                ASTNode* linked = type->as_linked_type_unsafe()->linked;
                if (linked && linked->kind() == ASTNodeKind::TypealiasStmt) {
                    auto* alias = linked->as_typealias_unsafe();
                    if (alias && type_has_raw_pointer(const_cast<BaseType*>(alias->actual_type.getType()), depth + 1)) {
                        return true;
                    }
                }
                return false;
            }
            case BaseTypeKind::Struct: {
                auto* st = type->as_struct_type_unsafe();
                if (!st) return false;
                for (auto* v : st->variables()) {
                    if (v && v->getType() &&
                        type_has_raw_pointer(v->getType(), depth + 1)) return true;
                }
                return false;
            }
            case BaseTypeKind::Union: {
                auto* un = type->as_union_type_unsafe();
                if (!un) return false;
                for (auto* v : un->variables()) {
                    if (v && v->getType() &&
                        type_has_raw_pointer(v->getType(), depth + 1)) return true;
                }
                return false;
            }
            case BaseTypeKind::Literal:
                return type_has_raw_pointer(
                    type->as_literal_type_unsafe()->underlying, depth + 1);
            case BaseTypeKind::MaybeRuntime:
                return type_has_raw_pointer(
                    type->as_maybe_runtime_type_unsafe()->underlying, depth + 1);
            case BaseTypeKind::Runtime:
                return type_has_raw_pointer(
                    type->as_runtime_type_unsafe()->underlying, depth + 1);
            case BaseTypeKind::ExpressionType:
                return type_has_raw_pointer(
                           type->as_expr_type_unsafe()->firstType, depth + 1) ||
                       type_has_raw_pointer(
                           type->as_expr_type_unsafe()->secondType, depth + 1);
            case BaseTypeKind::IfType: {
                auto* it = type->as_if_type_unsafe();
                if (type_has_raw_pointer(const_cast<BaseType*>(it->thenType.getType()), depth + 1) ||
                    type_has_raw_pointer(const_cast<BaseType*>(it->elseType.getType()), depth + 1)) return true;
                for (auto& pair : it->elseIfs) {
                    if (type_has_raw_pointer(const_cast<BaseType*>(pair.second.getType()), depth + 1)) return true;
                }
                return false;
            }
            default:
                return false;
        }
    }

    void check_type(const TypeLoc& type_loc, SourceLocation fallback_location,
                    const char* what = "uses a raw pointer type") {
        if (!policy_active() || type_loc == nullptr) return;
        if (has(ModuleCapability::Unsafe)) return;
        if (!type_has_raw_pointer(const_cast<BaseType*>(type_loc.getType()))) return;
        const SourceLocation loc = type_loc.getLocation().isValid()
                ? type_loc.getLocation() : fallback_location;
        report_unsafe(loc, what);
    }

    // ---- service call classification -------------------------------------

    static LabModule* defining_module(ASTNode* node) {
        if (node == nullptr) return nullptr;
        auto* scope = node->get_mod_scope();
        return scope != nullptr ? scope->container : nullptr;
    }

    bool classify_service(FunctionDeclaration* decl, ModuleCapability& cap,
                          const char*& code, std::string& label) {
        if (decl == nullptr) return false;
        // `intrinsics::embed_file` performs a compile-time file read. Start
        // conservative under `fs` (see docs/capabilities.md).
        if (decl->is_compiler_decl() && decl->name_view() == "embed_file") {
            cap = ModuleCapability::Fs;
            code = "SAFE-CAP-001";
            label = "intrinsics::embed_file";
            return true;
        }
        LabModule* mod = defining_module(decl);
        if (mod == nullptr) return false;
        const auto scope = mod->scope_name.to_chem_view();
        const auto name = mod->name.to_chem_view();
        if (!scope.empty()) return false;
        // std::get_env (std/src/env.ch) is part of the environment surface.
        if (name == "std" && decl->name_view() == "get_env") {
            cap = ModuleCapability::Env;
            code = "SAFE-CAP-003";
            label = "std::get_env";
            return true;
        }
        for (const auto& rule : kBuiltinServices) {
            if (name == rule.module_name) {
                cap = rule.capability;
                code = rule.code;
                label = std::string(rule.module_name) + "::" ;
                label.append(decl->name_view().data(), decl->name_view().size());
                return true;
            }
        }
        return false;
    }

    void check_direct_call(FunctionDeclaration* decl, SourceLocation call_location) {
        if (decl == nullptr) return;
        ModuleCapability service_cap;
        const char* service_code = nullptr;
        std::string service_label;
        if (classify_service(decl, service_cap, service_code, service_label)) {
            report_missing(service_cap, service_code, call_location,
                           "calls '" + service_label + "'");
        }
        if (decl->is_unsafe()) {
            std::string what = "calls unsafe function '";
            what.append(decl->name_view().data(), decl->name_view().size());
            what += "'";
            report_unsafe(call_location, what);
        }
        if (decl->is_extern() || decl->is_dll_import() || decl->is_std_call()) {
            std::string what = "calls external function '";
            what.append(decl->name_view().data(), decl->name_view().size());
            what += "'";
            report_ffi(call_location, what);
        }
    }

    static FunctionDeclaration* unwrap_function(ASTNode* linked) {
        if (linked == nullptr) return nullptr;
        if (linked->kind() == ASTNodeKind::FunctionDecl) {
            return linked->as_function_unsafe();
        }
        if (linked->kind() == ASTNodeKind::GenericFuncDecl) {
            return linked->as_gen_func_decl_unsafe()->master_impl;
        }
        return nullptr;
    }

    static bool is_direct_constructor_node(ASTNode* linked) {
        if (linked == nullptr) return false;
        switch (linked->kind()) {
            case ASTNodeKind::StructDecl:
            case ASTNodeKind::VariantDecl:
            case ASTNodeKind::GenericStructDecl:
            case ASTNodeKind::GenericVariantDecl:
            case ASTNodeKind::VariantMember:
            case ASTNodeKind::EnumMember:
                return true;
            default:
                return false;
        }
    }

    // ---- visitors ---------------------------------------------------------

    void VisitStructMember(StructMember* member) {
        check_type(member->type, member->encoded_location());
        if (member->defValue) visit(member->defValue);
    }

    void VisitVariantMemberParam(VariantMemberParam* node) {
        check_type(node->type, node->encoded_location());
        if (node->def_value) visit(node->def_value);
    }

    void VisitVarInitStmt(VarInitStatement* init) {
        check_type(init->type, init->encoded_location());
        if (init->is_extern()) {
            std::string what = "declares external variable '";
            what.append(init->name_view().data(), init->name_view().size());
            what += "'";
            report_ffi(init->encoded_location(), what);
        }
        if (init->value) visit(init->value);
    }

    void VisitFunctionParam(FunctionParam* param) {
        auto* parent_fn = param->parent() && param->parent()->kind() == ASTNodeKind::FunctionDecl
                ? param->parent()->as_function_unsafe() : nullptr;
        if (parent_fn == nullptr || !parent_fn->is_generated_fn()) {
            check_type(param->type, param->encoded_location());
        }
        if (param->defValue) visit(param->defValue);
    }

    void VisitFunctionDecl(FunctionDeclaration* decl) {
        if (!policy_active()) return;
        if (decl->is_unsafe()) {
            std::string what = "declares unsafe function '";
            what.append(decl->name_view().data(), decl->name_view().size());
            what += "'";
            report_unsafe(decl->encoded_location(), what);
        }
        if (decl->is_extern() || decl->is_dll_import() || decl->is_std_call()) {
            std::string what = "declares '@extern' function '";
            what.append(decl->name_view().data(), decl->name_view().size());
            what += "'";
            report_ffi(decl->encoded_location(), what);
        }
        if (!decl->is_generated_fn()) {
            check_type(decl->returnType, decl->encoded_location());
        }
        for (auto* param : decl->params) {
            if (param) visit(param);
        }
        if (decl->body.has_value()) {
            VisitScope(&decl->body.value());
        }
    }

    void VisitLambdaFunction(LambdaFunction* func) {
        if (!policy_active()) return;
        check_type(func->returnType, func->encoded_location());
        for (auto* param : func->params) {
            if (param) visit(param);
        }
        RecursiveVisitor<CapabilityChecker>::VisitLambdaFunction(func);
    }

    void VisitTypealiasStmt(TypealiasStatement* node) {
        check_type(node->actual_type, node->encoded_location());
        if (node->is_std_call()) {
            std::string what = "declares '@stdcall' type '";
            what.append(node->name_view().data(), node->name_view().size());
            what += "'";
            report_ffi(node->encoded_location(), what);
        }
        RecursiveVisitor<CapabilityChecker>::VisitTypealiasStmt(node);
    }

    void VisitStructDecl(StructDefinition* def) {
        if (!policy_active()) return;
        if (def->is_extern()) {
            std::string what = "declares '@extern' struct '";
            what.append(def->name_view().data(), def->name_view().size());
            what += "'";
            report_ffi(def->encoded_location(), what);
        }
        for (auto* v : def->variables()) {
            if (v) visit(v);
        }
        for (auto* f : def->evaluated_nodes()) {
            if (f) visit(f);
        }
    }

    void VisitUnionDecl(UnionDef* def) {
        if (!policy_active()) return;
        for (auto* v : def->variables()) {
            if (v) visit(v);
        }
        for (auto* f : def->evaluated_nodes()) {
            if (f) visit(f);
        }
    }

    void VisitVariantDecl(VariantDefinition* def) {
        if (!policy_active()) return;
        for (auto* v : def->variables()) {
            if (v) visit(v);
        }
        for (auto* f : def->evaluated_nodes()) {
            if (f) visit(f);
        }
    }

    void VisitInterfaceDecl(InterfaceDefinition* def) {
        if (!policy_active()) return;
        if (def->is_extern()) {
            std::string what = "declares '@extern' interface '";
            what.append(def->name_view().data(), def->name_view().size());
            what += "'";
            report_ffi(def->encoded_location(), what);
        }
        for (auto* v : def->variables()) {
            if (v) visit(v);
        }
        for (auto* f : def->evaluated_nodes()) {
            if (f) visit(f);
        }
    }

    void VisitImplDecl(ImplDefinition* def) {
        if (!policy_active()) return;
        for (auto* f : def->evaluated_nodes()) {
            if (f) visit(f);
        }
    }

    void VisitEnumDecl(EnumDeclaration* node) {
        if (!policy_active()) return;
        check_type(node->underlying_type, node->encoded_location());
    }

    void VisitNamespaceDecl(Namespace* ns) {
        if (!policy_active()) return;
        for (auto* node : ns->nodes) {
            if (node) visit(node);
        }
    }

    void VisitUnnamedStruct(UnnamedStruct* def) {
        if (!policy_active()) return;
        for (auto* v : def->variables()) {
            if (v) visit(v);
        }
    }

    void VisitUnnamedUnion(UnnamedUnion* def) {
        if (!policy_active()) return;
        for (auto* v : def->variables()) {
            if (v) visit(v);
        }
    }

    // Generic masters are parsed AST in the defining module; instantiations
    // can acquire specialized pointer types, so scan both. Diagnostic
    // deduplication keeps a master/copy with the same source location quiet.
    void VisitGenericFuncDecl(GenericFuncDecl* node) {
        if (!policy_active()) return;
        if (node->master_impl) visit(node->master_impl);
        for (auto* inst : node->instantiations) {
            if (inst) visit(inst);
        }
    }

    void VisitGenericStructDecl(GenericStructDecl* node) {
        if (!policy_active()) return;
        if (node->master_impl) visit(node->master_impl);
        for (auto* inst : node->instantiations) {
            if (inst) visit(inst);
        }
    }

    void VisitGenericUnionDecl(GenericUnionDecl* node) {
        if (!policy_active()) return;
        if (node->master_impl) visit(node->master_impl);
        for (auto* inst : node->instantiations) {
            if (inst) visit(inst);
        }
    }

    void VisitGenericVariantDecl(GenericVariantDecl* node) {
        if (!policy_active()) return;
        if (node->master_impl) visit(node->master_impl);
        for (auto* inst : node->instantiations) {
            if (inst) visit(inst);
        }
    }

    void VisitGenericInterfaceDecl(GenericInterfaceDecl* node) {
        if (!policy_active()) return;
        if (node->master_impl) visit(node->master_impl);
        for (auto* inst : node->instantiations) {
            if (inst) visit(inst);
        }
    }

    void VisitGenericImplDecl(GenericImplDecl* node) {
        if (!policy_active()) return;
        if (node->master_impl) visit(node->master_impl);
        for (auto* inst : node->instantiations) {
            if (inst) visit(inst);
        }
    }

    void VisitGenericTypeDecl(GenericTypeDecl* node) {
        if (!policy_active()) return;
        if (node->master_impl) visit(node->master_impl);
        for (auto* inst : node->instantiations) {
            if (inst) visit(inst);
        }
    }

    void VisitEmbeddedNode(EmbeddedNode* node) {
        if (!policy_active()) return;
        RecursiveVisitor<CapabilityChecker>::VisitEmbeddedNode(node);
        if (node->replacement) visit(node->replacement);
    }

    void VisitUnsafeBlock(UnsafeBlock* block) {
        if (!policy_active()) return;
        report_unsafe(block->encoded_location(), "uses an unsafe block");
        RecursiveVisitor<CapabilityChecker>::VisitUnsafeBlock(block);
    }

    void VisitUnsafeValue(UnsafeValue* value) {
        if (!policy_active()) return;
        report_unsafe(value->encoded_location(), "uses an unsafe expression");
        RecursiveVisitor<CapabilityChecker>::VisitUnsafeValue(value);
    }

    void VisitInlineAsmStmt(InlineAsmStatement* stmt) {
        if (!policy_active()) return;
        report_unsafe(stmt->encoded_location(), "uses inline assembly");
        RecursiveVisitor<CapabilityChecker>::VisitInlineAsmStmt(stmt);
    }

    void VisitUnreachableStmt(UnreachableStmt* node) {
        if (!policy_active()) return;
        report_unsafe(node->encoded_location(), "uses 'unreachable'");
    }

    void VisitThrowStmt(ThrowStatement* node) {
        if (!policy_active()) return;
        report_unsafe(node->encoded_location(), "uses 'throw'");
    }

    void VisitDeleteStmt(DestructStmt* stmt) {
        if (!policy_active()) return;
        report_unsafe(stmt->encoded_location(), "uses explicit 'delete'");
        RecursiveVisitor<CapabilityChecker>::VisitDeleteStmt(stmt);
    }

    void VisitDeallocStmt(DeallocStmt* stmt) {
        if (!policy_active()) return;
        report_unsafe(stmt->encoded_location(), "uses explicit 'dealloc'");
        RecursiveVisitor<CapabilityChecker>::VisitDeallocStmt(stmt);
    }

    void VisitAddrOfValue(AddrOfValue* value) {
        if (!policy_active()) return;
        report_unsafe(value->encoded_location(), "uses '&raw'");
        RecursiveVisitor<CapabilityChecker>::VisitAddrOfValue(value);
    }

    void VisitCastedValue(CastedValue* casted) {
        if (!policy_active()) return;
        const TypeLoc loc(casted->getType(), casted->type_location);
        check_type(loc, casted->encoded_location(), "casts to a raw pointer type");
        RecursiveVisitor<CapabilityChecker>::VisitCastedValue(casted);
    }

    void VisitZeroedValue(ZeroedValue* value) {
        if (!policy_active()) return;
        const TypeLoc loc(value->getType(), value->type_location);
        check_type(loc, value->encoded_location());
        RecursiveVisitor<CapabilityChecker>::VisitZeroedValue(value);
    }

    void VisitSizeOfValue(SizeOfValue* value) {
        if (!policy_active()) return;
        check_type(value->for_type, value->encoded_location());
        RecursiveVisitor<CapabilityChecker>::VisitSizeOfValue(value);
    }

    void VisitAlignOfValue(AlignOfValue* value) {
        if (!policy_active()) return;
        check_type(value->for_type, value->encoded_location());
        RecursiveVisitor<CapabilityChecker>::VisitAlignOfValue(value);
    }

    void VisitOffsetOfValue(OffsetOfValue* value) {
        if (!policy_active()) return;
        check_type(value->for_type, value->encoded_location());
        RecursiveVisitor<CapabilityChecker>::VisitOffsetOfValue(value);
    }

    void VisitTypeInsideValue(TypeInsideValue* value) {
        if (!policy_active()) return;
        check_type(TypeLoc(value->type, value->encoded_location()), value->encoded_location());
        RecursiveVisitor<CapabilityChecker>::VisitTypeInsideValue(value);
    }

    void VisitNewTypedValue(NewTypedValue* value) {
        if (!policy_active()) return;
        check_type(value->type, value->encoded_location());
        RecursiveVisitor<CapabilityChecker>::VisitNewTypedValue(value);
    }

    void VisitDynamicValue(DynamicValue* value) {
        if (!policy_active()) return;
        report_indirect(value->encoded_location(), "uses dynamic/interface dispatch");
        RecursiveVisitor<CapabilityChecker>::VisitDynamicValue(value);
    }

    void VisitVariableIdentifier(VariableIdentifier* id) {
        if (!policy_active()) return;
        ASTNode* linked = id->linked;
        if (linked == nullptr) return;
        if (linked->kind() == ASTNodeKind::VarInitStmt) {
            auto* init = linked->as_var_init_unsafe();
            if (init->is_extern()) {
                std::string what = "references external variable '";
                what.append(init->name_view().data(), init->name_view().size());
                what += "'";
                report_ffi(id->encoded_location(), what);
            }
            return;
        }
        if (suppress_function_reference) return;
        FunctionDeclaration* fn = unwrap_function(linked);
        if (fn == nullptr) return;
        if (fn->is_extern() || fn->is_dll_import() || fn->is_std_call()) {
            std::string what = "references external function '";
            what.append(fn->name_view().data(), fn->name_view().size());
            what += "'";
            report_ffi(id->encoded_location(), what);
        }
        if (fn->is_unsafe()) {
            std::string what = "references unsafe function '";
            what.append(fn->name_view().data(), fn->name_view().size());
            what += "'";
            report_unsafe(id->encoded_location(), what);
        }
    }

    void VisitFunctionCall(FunctionCall* call) {
        if (!policy_active()) return;
        ASTNode* linked = call->parent_val ? call->parent_val->linked_node() : nullptr;
        FunctionDeclaration* direct = unwrap_function(linked);
        if (direct != nullptr) {
            check_direct_call(direct, call->encoded_location());
            // A call linked to an interface method declaration is dynamic /
            // virtual dispatch; fail closed unless all capabilities are granted.
            if (direct->parent() &&
                direct->parent()->kind() == ASTNodeKind::InterfaceDecl) {
                report_indirect(call->encoded_location(), "uses interface/dynamic dispatch");
            }
        } else if (!is_direct_constructor_node(linked)) {
            report_indirect(call->encoded_location(), "calls through a function pointer or unresolved callable");
        }
        if (call->parent_val) {
            const bool prev = suppress_function_reference;
            suppress_function_reference = true;
            visit(call->parent_val);
            suppress_function_reference = prev;
        }
        for (auto& arg : call->generic_list) {
            if (arg) visit(arg);
        }
        for (auto* val : call->values) {
            if (val) visit(val);
        }
    }
};

} // namespace

void capability_check(std::span<ASTNode*> nodes, LabModule* file_module,
                      ASTDiagnoser& diagnoser) {
    CapabilityChecker checker(diagnoser);
    for (ASTNode* node : nodes) {
        if (node == nullptr) continue;
        LabModule* mod = CapabilityChecker::defining_module(node);
        if (mod == nullptr) mod = file_module;
        if (mod == nullptr || !mod->declares_capabilities()) {
            // Absence is the fast path: no expression/member traversal.
            continue;
        }
        checker.active_module = mod;
        checker.visit(node);
    }
}
