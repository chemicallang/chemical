// Copyright (c) Chemical Language Foundation 2026.
//
// A1.17 static independence / `distinct` checker and check-free proof helpers.
// This pass is read-only over the resolved AST and fails closed: every shape it
// cannot prove independent is rejected with a stable SAFE-PAR-* diagnostic.

#include "MIRParallel.h"

#include <algorithm>
#include <cstdint>
#include <set>
#include <unordered_map>
#include <unordered_set>
#include <vector>

#include "ast/base/BaseType.h"
#include "ast/base/TypeLoc.h"
#include "ast/structures/ForInLoop.h"
#include "ast/structures/ForLoop.h"
#include "ast/structures/ForExecKind.h"
#include "ast/structures/FunctionDeclaration.h"
#include "ast/structures/FunctionParam.h"
#include "ast/structures/If.h"
#include "ast/structures/Scope.h"
#include "ast/structures/BlockScope.h"
#include "ast/structures/WhileLoop.h"
#include "ast/structures/DoWhileLoop.h"
#include "ast/structures/LoopBlock.h"
#include "ast/structures/UnsafeBlock.h"
#include "ast/statements/SwitchStatement.h"
#include "ast/structures/GenericFuncDecl.h"
#include "ast/structures/StructDefinition.h"
#include "ast/structures/UnionDef.h"
#include "ast/structures/VariantDefinition.h"
#include "ast/structures/InterfaceDefinition.h"
#include "ast/structures/ImplDefinition.h"
#include "ast/structures/MembersContainer.h"
#include "ast/structures/Namespace.h"
#include "ast/structures/ComptimeBlock.h"
#include "ast/types/ArrayType.h"
#include "ast/types/ReferenceType.h"
#include "ast/types/PointerType.h"
#include "ast/types/GenericType.h"
#include "ast/types/IntNType.h"
#include "ast/types/FunctionType.h"
#include "ast/values/VariableIdentifier.h"
#include "ast/values/IndexOperator.h"
#include "ast/values/AccessChain.h"
#include "ast/values/FunctionCall.h"
#include "ast/values/Expression.h"
#include "ast/values/CastedValue.h"
#include "ast/values/Negative.h"
#include "ast/values/NotValue.h"
#include "ast/values/BitwiseNot.h"
#include "ast/values/DereferenceValue.h"
#include "ast/values/ReferenceOfValue.h"
#include "ast/values/AddrOfValue.h"
#include "ast/values/IntNumValue.h"
#include "ast/values/ArrayValue.h"
#include "ast/values/StructValue.h"
#include "ast/values/LambdaFunction.h"
#include "ast/values/UnsafeValue.h"
#include "ast/values/AwaitExpression.h"
#include "ast/values/BlockValue.h"
#include "ast/values/IfValue.h"
#include "ast/values/SwitchValue.h"
#include "ast/values/LoopValue.h"
#include "ast/values/IncDecValue.h"
#include "ast/values/PatternMatchExpr.h"
#include "ast/values/InValue.h"
#include "ast/values/IsValue.h"
#include "ast/values/ExpressiveString.h"
#include "ast/values/DynamicValue.h"
#include "ast/values/NewValue.h"
#include "ast/values/NewTypedValue.h"
#include "ast/values/PlacementNewValue.h"
#include "ast/values/ComptimeValue.h"
#include "ast/values/ExtractionValue.h"
#include "ast/values/ValueNode.h"
#include "ast/statements/VarInit.h"
#include "ast/statements/Assignment.h"
#include "ast/statements/Return.h"
#include "ast/statements/Break.h"
#include "ast/statements/Continue.h"
#include "ast/statements/ThrowStatement.h"
#include "ast/statements/Unreachable.h"
#include "ast/statements/IncDecNode.h"
#include "ast/statements/ValueWrapperNode.h"
#include "ast/statements/AccessChainNode.h"
#include "ast/statements/PatternMatchExprNode.h"
#include "ast/statements/InlineAsmStmt.h"
#include "ast/statements/DeallocStmt.h"
#include "ast/statements/DestructStmt.h"
#include "ast/statements/PlacementNewNode.h"
#include "ast/structures/TryCatch.h"
#include "ast/statements/AliasStmt.h"
#include "ast/statements/UsingStmt.h"
#include "compiler/ASTDiagnoser.h"
#include "compiler/symres/CoreNodes.h"
#include "compiler/symres/ImplementationsIndex.h"
#include "compiler/safety/AutoTraits.h"
#include "compiler/lab/TargetData.h"

namespace mir {

namespace {

static Value* strip_single_chain(Value* v) {
    for (int i = 0; i < 12 && v; ++i) {
        if (v->val_kind() == ValueKind::AccessChain) {
            auto* c = v->as_access_chain_unsafe();
            if (c->values.size() == 1) { v = c->values[0]; continue; }
        }
        break;
    }
    return v;
}

static Value* strip_casts(Value* v) {
    for (int i = 0; i < 12 && v; ++i) {
        v = strip_single_chain(v);
        if (v && v->val_kind() == ValueKind::CastedValue) {
            v = v->as_casted_value_unsafe()->value;
            continue;
        }
        break;
    }
    return v;
}

static bool int_constant(Value* v, uint64_t& out) {
    v = strip_casts(v);
    if (!v || v->val_kind() != ValueKind::IntN) return false;
    auto* n = v->as_int_num_value_unsafe();
    out = n->value;
    return true;
}

static bool is_unsigned_int_type(BaseType* t) {
    if (!t) return false;
    BaseType* c = t->canonical();
    if (!c || c->kind() != BaseTypeKind::IntN) return false;
    return c->as_intn_type_unsafe()->is_unsigned();
}

static bool is_pointer_like_type(BaseType* t) {
    if (!t) return false;
    BaseType* c = t->canonical();
    if (!c) return false;
    if (c->kind() == BaseTypeKind::Reference || c->kind() == BaseTypeKind::Pointer)
        return true;
    if (c->kind() == BaseTypeKind::Generic) {
        ASTNode* n = c->get_direct_linked_canonical_node();
        if (n) {
            chem::string_view nm;
            if (n->kind() == ASTNodeKind::StructDecl)
                nm = n->as_struct_def_unsafe()->name_view();
            if (nm == "span" || nm == "mut_span") return true;
        }
    }
    return false;
}

static bool is_distinct_allowed_type(BaseType* t) {
    return is_pointer_like_type(t);
}

enum class ContainerKind { None, Array, Vector, Span, MutSpan };

struct ContainerInfo {
    ContainerKind kind = ContainerKind::None;
    BaseType* elem = nullptr;
    uint64_t array_len = 0;
    bool ref_mutable = true;
    bool saw_immutable_ref = false;
    bool valid = false;
};

static ContainerInfo container_from_type(BaseType* t) {
    ContainerInfo info;
    if (!t) return info;
    BaseType* c = t;
    // unwrap references/pointers and track mutability
    for (int i = 0; i < 8 && c; ++i) {
        BaseType* cc = c->canonical();
        if (!cc) break;
        if (cc->kind() == BaseTypeKind::Reference) {
            auto* rt = cc->as_reference_type_unsafe();
            if (!rt->is_mutable) info.saw_immutable_ref = true;
            c = rt->type;
            continue;
        }
        if (cc->kind() == BaseTypeKind::Pointer) {
            // raw pointers are not accepted as safe parallel containers
            return info;
        }
        c = cc;
        break;
    }
    BaseType* canon = c ? c->canonical() : nullptr;
    if (!canon) return info;
    if (canon->kind() == BaseTypeKind::Array) {
        auto* at = canon->as_array_type_unsafe();
        info.kind = ContainerKind::Array;
        info.elem = const_cast<BaseType*>(at->elem_type.getType());
        info.array_len = at->get_array_size();
        info.valid = info.array_len != 0 && info.elem != nullptr;
        return info;
    }
    if (canon->kind() == BaseTypeKind::Generic) {
        auto* gt = canon->as_generic_type_unsafe();
        ASTNode* node = canon->get_direct_linked_canonical_node();
        chem::string_view nm;
        if (node && node->kind() == ASTNodeKind::StructDecl)
            nm = node->as_struct_def_unsafe()->name_view();
        if (nm == "vector") info.kind = ContainerKind::Vector;
        else if (nm == "span") info.kind = ContainerKind::Span;
        else if (nm == "mut_span") info.kind = ContainerKind::MutSpan;
        if (info.kind != ContainerKind::None && !gt->types.empty())
            info.elem = const_cast<BaseType*>(gt->types[0].getType());
        info.valid = info.kind != ContainerKind::None && info.elem != nullptr;
        return info;
    }
    if (canon->kind() == BaseTypeKind::Linked) {
        ASTNode* node = canon->get_direct_linked_canonical_node();
        if (node && node->kind() == ASTNodeKind::StructDecl) {
            auto* sd = node->as_struct_def_unsafe();
            chem::string_view nm = sd->name_view();
            if (nm == "span") info.kind = ContainerKind::Span;
            else if (nm == "mut_span") info.kind = ContainerKind::MutSpan;
            else if (nm == "vector") info.kind = ContainerKind::Vector;
            if (info.kind != ContainerKind::None) {
                auto& variables = sd->variables();
                if (!variables.empty() && variables.front() &&
                    variables.front()->known_type()) {
                    // Unknown field element type would be unsafe to guess.
                    info.elem = nullptr;
                }
            }
        }
    }
    return info;
}

static bool container_allows_mutation(const ContainerInfo& ci) {
    if (!ci.valid) return false;
    if (ci.kind == ContainerKind::Span) return false;
    return !ci.saw_immutable_ref;
}

static ASTNode* linked_binding(Value* v) {
    v = strip_casts(v);
    if (!v) return nullptr;
    if (v->val_kind() == ValueKind::Identifier) {
        return v->as_identifier_unsafe()->linked;
    }
    return nullptr;
}

static bool same_binding(Value* v, ASTNode* binding) {
    if (!binding) return false;
    ASTNode* b = linked_binding(v);
    return b == binding;
}

static BaseType* binding_type(ASTNode* n) {
    if (!n) return nullptr;
    switch (n->kind()) {
        case ASTNodeKind::VarInitStmt:
            return const_cast<BaseType*>(n->as_var_init_unsafe()->known_type());
        case ASTNodeKind::FunctionParam:
            return const_cast<BaseType*>(n->as_func_param_unsafe()->type.getType());
        case ASTNodeKind::ForInLoopStmt: {
            auto* fl = n->as_for_in_loop_unsafe();
            return fl->getIterationElementActualType();
        }
        default:
            return nullptr;
    }
}

static bool binding_is_global(ASTNode* n) {
    if (!n) return false;
    if (n->kind() != ASTNodeKind::VarInitStmt) return false;
    return n->as_var_init_unsafe()->is_top_level();
}

static bool binding_is_const(ASTNode* n) {
    if (!n) return false;
    if (n->kind() == ASTNodeKind::VarInitStmt)
        return n->as_var_init_unsafe()->is_const();
    return false;
}

static bool binding_is_mutable_lvalue(ASTNode* n) {
    if (!n) return false;
    if (n->kind() == ASTNodeKind::VarInitStmt) {
        auto* vi = n->as_var_init_unsafe();
        if (vi->is_const()) return false;
        BaseType* t = vi->known_type();
        if (!t && vi->value) t = vi->value->getType();
        if (t) {
            BaseType* c = t->canonical();
            if (c && c->kind() == BaseTypeKind::Reference) {
                if (!c->as_reference_type_unsafe()->is_mutable) return false;
            }
            if (c && c->kind() == BaseTypeKind::Pointer) return false;
        }
        return true;
    }
    if (n->kind() == ASTNodeKind::FunctionParam) {
        auto* p = n->as_func_param_unsafe();
        BaseType* t = const_cast<BaseType*>(p->type.getType());
        if (!t) return false;
        BaseType* c = t->canonical();
        if (!c) return false;
        if (c->kind() == BaseTypeKind::Pointer) return false;
        if (c->kind() == BaseTypeKind::Reference)
            return c->as_reference_type_unsafe()->is_mutable;
        return true;
    }
    return false;
}

struct PathStep {
    enum Kind { Field, Index, Deref } kind = Field;
    chem::string_view field;
    Value* index = nullptr;
    BaseType* type = nullptr;
};

struct AccessPath {
    ASTNode* base = nullptr;
    std::vector<PathStep> steps;
    bool valid = false;
};

static bool extract_path(Value* v, AccessPath& p, int depth = 0) {
    if (!v || depth > 32) return false;
    if (v->val_kind() == ValueKind::AccessChain) {
        auto* chain = v->as_access_chain_unsafe();
        if (chain->values.empty()) return false;
        if (chain->values.size() == 1)
            return extract_path(chain->values[0], p, depth + 1);
        if (!extract_path(chain->values[0], p, depth + 1)) return false;
        for (size_t i = 1; i < chain->values.size(); ++i) {
            Value* ev = chain->values[i];
            if (!ev) return false;
            if (ev->val_kind() == ValueKind::Identifier) {
                PathStep s;
                s.kind = PathStep::Field;
                s.field = ev->as_identifier_unsafe()->value;
                s.type = ev->getType();
                p.steps.push_back(s);
            } else {
                return false;
            }
        }
        p.valid = true;
        return true;
    }
    switch (v->val_kind()) {
        case ValueKind::Identifier: {
            ASTNode* b = v->as_identifier_unsafe()->linked;
            if (!b) return false;
            p.base = b;
            p.valid = true;
            return true;
        }
        case ValueKind::CastedValue:
            return extract_path(v->as_casted_value_unsafe()->value, p, depth + 1);
        case ValueKind::DereferenceValue: {
            if (!extract_path(v->as_dereference_value_unsafe()->getValue(), p, depth + 1))
                return false;
            PathStep s;
            s.kind = PathStep::Deref;
            p.steps.push_back(s);
            p.valid = true;
            return true;
        }
        case ValueKind::IndexOperator: {
            auto* io = static_cast<IndexOperator*>(v);
            if (!extract_path(io->parent_val, p, depth + 1)) return false;
            PathStep s;
            s.kind = PathStep::Index;
            s.index = io->idx;
            s.type = io->getType();
            p.steps.push_back(s);
            p.valid = true;
            return true;
        }
        default:
            return false;
    }
}

static bool path_crosses_reference_field(const AccessPath& p) {
    for (const auto& st : p.steps) {
        if (st.kind == PathStep::Field && st.type) {
            BaseType* c = st.type->canonical();
            if (c && (c->kind() == BaseTypeKind::Pointer ||
                      c->kind() == BaseTypeKind::Reference)) {
                return true;
            }
        }
    }
    return false;
}

static bool path_has_prefix_field(const AccessPath& p, const std::vector<chem::string_view>& fields) {
    if (p.steps.size() < fields.size()) return false;
    for (size_t i = 0; i < fields.size(); ++i) {
        if (p.steps[i].kind != PathStep::Field || p.steps[i].field != fields[i])
            return false;
    }
    return true;
}

static bool root_is_union_type(ASTNode* root) {
    BaseType* t = binding_type(root);
    if (!t) return false;
    BaseType* c = t->canonical();
    if (!c) return false;
    if (c->kind() == BaseTypeKind::Union) return true;
    ASTNode* n = c->get_direct_linked_canonical_node();
    return n && (n->kind() == ASTNodeKind::UnionDecl ||
                 n->kind() == ASTNodeKind::UnnamedUnion);
}

struct LoopCtx {
    ForExecKind exec = ForExecKind::Sequential;
    ForInLoop* fil = nullptr;
    ForLoop* fl = nullptr;
    ASTNode* iter_root = nullptr;
    ContainerInfo container;
    ASTNode* index_binding = nullptr;
    bool elem_mutable = false;
    bool chunk_pattern = false;
    uint64_t chunk_width = 0;
    ASTNode* chunk_root = nullptr;
    bool bound_is_const = false;
    uint64_t bound_const = 0;
    ASTNode* bound_root = nullptr;
    std::set<ASTNode*> chunk_locals;
    std::set<ASTNode*> iteration_locals;
};

struct WalkEnv {
    LoopCtx* loop = nullptr;
    bool disallowed = false;
};

enum class BoundKind { Invalid, Constant, SizeOfRoot, ChunkCount, Runtime };

struct BoundInfo {
    BoundKind kind = BoundKind::Invalid;
    uint64_t constant = 0;
    ASTNode* root = nullptr;
    uint64_t width = 0;
};

static bool method_call_parts(FunctionCall* call, chem::string_view& name,
                              Value*& receiver) {
    if (!call || !call->parent_val) return false;
    Value* pv = call->parent_val;
    if (pv->val_kind() == ValueKind::AccessChain) {
        auto* ch = pv->as_access_chain_unsafe();
        if (ch->values.size() < 2) return false;
        Value* last = ch->values.back();
        if (!last || last->val_kind() != ValueKind::Identifier) return false;
        name = last->as_identifier_unsafe()->value;
        if (ch->values.size() == 2) {
            receiver = ch->values[0];
        } else {
            receiver = nullptr;
        }
        return true;
    }
    return false;
}

static bool classify_bound(Value* bound, BoundInfo& info) {
    bound = strip_casts(bound);
    if (!bound) return false;
    uint64_t c = 0;
    if (int_constant(bound, c)) {
        info.kind = BoundKind::Constant;
        info.constant = c;
        return true;
    }
    if (bound->val_kind() == ValueKind::FunctionCall) {
        auto* call = bound->as_func_call_unsafe();
        chem::string_view nm;
        Value* recv = nullptr;
        if (!method_call_parts(call, nm, recv)) return false;
        if (nm == "size" || nm == "len") {
            if (!call->values.empty() || !recv) return false;
            ASTNode* r = linked_binding(recv);
            if (!r) return false;
            info.kind = BoundKind::SizeOfRoot;
            info.root = r;
            return true;
        }
        if (nm == "chunk_count") {
            if (call->values.size() != 1 || !recv) return false;
            uint64_t w = 0;
            if (!int_constant(call->values[0], w) || w == 0) return false;
            ASTNode* r = linked_binding(recv);
            if (!r) return false;
            info.kind = BoundKind::ChunkCount;
            info.root = r;
            info.width = w;
            return true;
        }
        return false;
    }
    // A scalar parameter/local/arithmetic expression is an ordinary runtime bound.
    info.kind = BoundKind::Runtime;
    return true;
}

static bool validate_bound_expression(Value* v, int depth = 0) {
    if (!v || depth > 24) return false;
    v = strip_single_chain(v);
    if (!v) return false;
    switch (v->val_kind()) {
        case ValueKind::IntN:
        case ValueKind::Identifier:
            return true;
        case ValueKind::CastedValue:
            return validate_bound_expression(v->as_casted_value_unsafe()->value, depth + 1);
        case ValueKind::Expression: {
            auto* e = v->as_expression_unsafe();
            return validate_bound_expression(e->firstValue, depth + 1) &&
                   validate_bound_expression(e->secondValue, depth + 1);
        }
        case ValueKind::NegativeValue:
            return validate_bound_expression(v->as_negative_value_unsafe()->getValue(), depth + 1);
        case ValueKind::NotValue:
            return validate_bound_expression(v->as_not_value_unsafe()->getValue(), depth + 1);
        case ValueKind::BitwiseNot:
            return validate_bound_expression(v->as_bitwise_not_unsafe()->getValue(), depth + 1);
        case ValueKind::FunctionCall: {
            auto* call = v->as_func_call_unsafe();
            chem::string_view nm;
            Value* recv = nullptr;
            if (!method_call_parts(call, nm, recv) || !recv) return false;
            if (nm == "size" || nm == "len") return call->values.empty();
            if (nm == "chunk_count") {
                if (call->values.size() != 1) return false;
                uint64_t w = 0;
                return int_constant(call->values[0], w) && w != 0;
            }
            return false;
        }
        default:
            return false;
    }
}

// ── distinct argument extents ─────────────────────────────────────────────

struct ArgExtent {
    enum RootKind { Unknown, Local, Param, Global, Fresh } kind = Unknown;
    ASTNode* root = nullptr;
    const void* fresh_id = nullptr;
    bool pointer_like = false;
    bool unknown = false;
    bool whole = true;
    std::vector<chem::string_view> fields;
    bool range_known = false;
    uint64_t lo = 0, hi = 0;
};

class ParallelChecker {
public:
    ParallelChecker(ImplementationsIndex& impls, CoreNodes& core,
                    ASTDiagnoser& diag, const TargetData& target,
                    bool check_loops, bool check_distinct)
        : impls_(impls), core_(core), diag_(diag), target_(target),
          check_loops_(check_loops), check_distinct_(check_distinct) {}

    void run(std::span<ASTNode*> nodes) {
        for (ASTNode* n : nodes) check_top(n);
    }

private:
    ImplementationsIndex& impls_;
    CoreNodes& core_;
    ASTDiagnoser& diag_;
    const TargetData& target_;
    bool check_loops_;
    bool check_distinct_;
    FunctionDeclaration* current_fn_ = nullptr;
    bool current_fn_generic_ = false;
    std::unordered_map<VarInitStatement*, ArgExtent> extent_cache_;
    std::unordered_set<VarInitStatement*> extent_in_progress_;

    void report(ASTNode* n, const char* code, const char* msg) {
        if (n) diag_.error(n).with_code(code) << msg;
    }
    void report(Value* v, const char* code, const char* msg) {
        if (v) diag_.error(v).with_code(code) << msg;
    }

    void check_top(ASTNode* n) {
        if (!n) return;
        switch (n->kind()) {
            case ASTNodeKind::FunctionDecl:
                check_function(n->as_function_unsafe(), false);
                break;
            case ASTNodeKind::GenericFuncDecl: {
                auto* gf = n->as_gen_func_decl_unsafe();
                if (gf->master_impl) check_function(gf->master_impl, true);
                break;
            }
            case ASTNodeKind::StructDecl:
                check_container(n->as_struct_def_unsafe());
                break;
            case ASTNodeKind::UnionDecl:
                check_container(n->as_union_def_unsafe());
                break;
            case ASTNodeKind::VariantDecl:
                check_container(n->as_variant_def_unsafe());
                break;
            case ASTNodeKind::InterfaceDecl:
                check_container(n->as_interface_def_unsafe());
                break;
            case ASTNodeKind::ImplDecl:
                check_container(n->as_impl_def_unsafe());
                break;
            case ASTNodeKind::NamespaceDecl: {
                auto* ns = n->as_namespace_unsafe();
                for (auto* c : ns->nodes) check_top(c);
                break;
            }
            case ASTNodeKind::ModuleScope:
            case ASTNodeKind::FileScope:
                break;
            case ASTNodeKind::VarInitStmt: {
                auto* vi = n->as_var_init_unsafe();
                if (vi->value && check_distinct_) check_distinct_value(vi->value);
                break;
            }
            default:
                break;
        }
    }

    void check_container(MembersContainer* c) {
        if (!c) return;
        for (ASTNode* child : c->evaluated_nodes()) {
            if (!child) continue;
            if (child->kind() == ASTNodeKind::FunctionDecl)
                check_function(child->as_function_unsafe(), false);
            else if (child->kind() == ASTNodeKind::GenericFuncDecl) {
                auto* gf = child->as_gen_func_decl_unsafe();
                if (gf->master_impl) check_function(gf->master_impl, true);
            } else if (child->kind() == ASTNodeKind::VarInitStmt) {
                auto* vi = child->as_var_init_unsafe();
                if (vi->value && check_distinct_) check_distinct_value(vi->value);
            }
        }
    }

    void validate_distinct_params(FunctionDeclaration* fn, bool is_generic) {
        if (!check_loops_ && !check_distinct_) return;
        if (!fn) return;
        FunctionParam* self = fn->get_self_param();
        for (FunctionParam* p : fn->params) {
            if (!p || !p->is_distinct()) continue;
            if (is_generic || fn->generic_parent != nullptr) {
                diag_.error(p).with_code("SAFE-PAR-DIST-003")
                    << "distinct parameter modifier is not supported on a generic function declaration";
                continue;
            }
            if (p == self || p->is_implicit() ||
                (fn->isExtensionFn() && p->index == 0)) {
                diag_.error(p).with_code("SAFE-PAR-DIST-003")
                    << "distinct modifier is not allowed on a method receiver or implicit self parameter";
                continue;
            }
            BaseType* t = const_cast<BaseType*>(p->type.getType());
            if (!is_distinct_allowed_type(t)) {
                diag_.error(p).with_code("SAFE-PAR-DIST-003")
                    << "distinct parameter must have a reference, pointer, span or mut_span type";
            }
        }
    }

    void check_function(FunctionDeclaration* fn, bool is_generic) {
        if (!fn) return;
        FunctionDeclaration* prev_fn = current_fn_;
        bool prev_generic = current_fn_generic_;
        current_fn_ = fn;
        current_fn_generic_ = is_generic || fn->generic_parent != nullptr;
        extent_cache_.clear();
        extent_in_progress_.clear();

        if (check_distinct_)
            validate_distinct_params(fn, is_generic);

        WalkEnv env;
        env.disallowed = current_fn_generic_ || fn->is_comptime() || fn->is_async();
        if (fn->body.has_value()) {
            walk_scope(fn->body.value(), env);
        }

        current_fn_ = prev_fn;
        current_fn_generic_ = prev_generic;
    }

    void walk_scope(Scope& scope, WalkEnv env) {
        for (ASTNode* n : scope.nodes) walk_stmt(n, env);
    }

    void walk_scope_ref(Scope& scope, WalkEnv env) { walk_scope(scope, env); }

    void walk_stmt(ASTNode* node, WalkEnv env) {
        if (!node) return;
        switch (node->kind()) {
            case ASTNodeKind::VarInitStmt: {
                auto* vi = node->as_var_init_unsafe();
                if (env.loop && check_loops_) {
                    BaseType* t = vi->known_type();
                    if (!t && vi->value) t = vi->value->getType();
                    if (t && (t->requires_destructor() || t->get_destructor() != nullptr)) {
                        report(vi, "SAFE-PAR-005",
                               "a parallel loop body local with a non-trivial destructor is not supported");
                    }
                    if (vi->value && env.loop->chunk_pattern) {
                        // `var c = a.chunk(i, W)` owns one disjoint chunk.
                        if (try_mark_chunk_local(vi, env.loop)) {
                            env.loop->iteration_locals.insert(vi);
                            return;
                        }
                    }
                    if (is_pointer_like_type(t)) {
                        report(vi, "SAFE-PAR-004",
                               "alias/reference local inside a parallel loop body is not allowed");
                    }
                    env.loop->iteration_locals.insert(vi);
                }
                if (vi->value) walk_value(vi->value, env);
                else if (check_distinct_ && vi->known_type()) {}
                break;
            }
            case ASTNodeKind::AssignmentStmt: {
                auto* as = node->as_assignment_unsafe();
                if (env.loop && check_loops_) {
                    check_write(as->lhs, env.loop);
                    walk_value(as->value, env);
                } else {
                    walk_value(as->lhs, env);
                    walk_value(as->value, env);
                }
                break;
            }
            case ASTNodeKind::IncDecNode: {
                auto* nd = node->as_inc_dec_node_unsafe();
                if (env.loop && check_loops_) {
                    check_write(nd->value.getValue(), env.loop);
                } else {
                    walk_value(nd->value.getValue(), env);
                }
                break;
            }
            case ASTNodeKind::ValueNode: {
                auto* vn = node->as_value_node_unsafe();
                walk_value(vn->value, env);
                break;
            }
            case ASTNodeKind::ValueWrapper: {
                auto* vw = static_cast<ValueWrapperNode*>(node);
                walk_value(vw->value, env);
                break;
            }
            case ASTNodeKind::AccessChainNode: {
                auto* ac = static_cast<AccessChainNode*>(node);
                walk_value(&ac->chain, env);
                break;
            }
            case ASTNodeKind::ForInLoopStmt: {
                auto* loop = node->as_for_in_loop_unsafe();
                if (loop->exec_kind() != ForExecKind::Sequential) {
                    if (!check_loops_) break;
                    if (env.disallowed) {
                        report(loop, "SAFE-PAR-001",
                               "par/simd loops are not supported in generic, comptime, async or lambda bodies");
                        break;
                    }
                    if (env.loop) {
                        report(loop, "SAFE-PAR-001",
                               "nested par/simd loops are not supported");
                        break;
                    }
                    LoopCtx ctx;
                    if (!validate_for_in(loop, ctx)) break;
                    WalkEnv inner;
                    inner.loop = &ctx;
                    walk_scope(loop->body, inner);
                } else {
                    if (env.loop && check_loops_) {
                        // nested sequential loop: its bindings are iteration-local
                        if (loop->index_init) env.loop->iteration_locals.insert(loop->index_init);
                        env.loop->iteration_locals.insert(loop);
                    }
                    walk_value(loop->expr, env);
                    walk_scope(loop->body, env);
                }
                break;
            }
            case ASTNodeKind::ForLoopStmt: {
                auto* loop = node->as_for_loop_unsafe();
                if (loop->exec_kind != ForExecKind::Sequential) {
                    if (!check_loops_) break;
                    if (env.disallowed) {
                        report(loop, "SAFE-PAR-001",
                               "par/simd loops are not supported in generic, comptime, async or lambda bodies");
                        break;
                    }
                    if (env.loop) {
                        report(loop, "SAFE-PAR-001",
                               "nested par/simd loops are not supported");
                        break;
                    }
                    LoopCtx ctx;
                    if (!validate_counted(loop, ctx)) break;
                    WalkEnv inner;
                    inner.loop = &ctx;
                    // The incrementer/index is owned by the loop header, not the
                    // body. Only walk the body under the parallel context.
                    walk_scope(loop->body, inner);
                } else {
                    if (env.loop && check_loops_) {
                        if (loop->initializer &&
                            loop->initializer->kind() == ASTNodeKind::VarInitStmt)
                            env.loop->iteration_locals.insert(loop->initializer);
                    }
                    walk_stmt(loop->initializer, env);
                    walk_value(loop->conditionExpr, env);
                    walk_stmt(loop->incrementerExpr, env);
                    walk_scope(loop->body, env);
                }
                break;
            }
            case ASTNodeKind::IfStmt: {
                auto* ifs = node->as_if_stmt_unsafe();
                walk_value(ifs->condition, env);
                if (ifs->computed_scope.has_value()) {
                    if (ifs->computed_scope.value())
                        walk_scope(*ifs->computed_scope.value(), env);
                } else {
                    walk_scope(ifs->ifBody, env);
                    for (auto& elif : ifs->elseIfs) {
                        walk_value(elif.first, env);
                        walk_scope(elif.second, env);
                    }
                    if (ifs->elseBody.has_value())
                        walk_scope(ifs->elseBody.value(), env);
                }
                break;
            }
            case ASTNodeKind::WhileLoopStmt: {
                auto* w = static_cast<WhileLoop*>(node);
                walk_value(w->condition, env);
                walk_scope(w->body, env);
                break;
            }
            case ASTNodeKind::DoWhileLoopStmt: {
                auto* d = static_cast<DoWhileLoop*>(node);
                walk_scope(d->body, env);
                walk_value(d->condition, env);
                break;
            }
            case ASTNodeKind::LoopBlock: {
                auto* lb = static_cast<LoopBlock*>(node);
                walk_scope(lb->body, env);
                break;
            }
            case ASTNodeKind::Scope: {
                walk_scope(*node->as_scope_unsafe(), env);
                break;
            }
            case ASTNodeKind::Block: {
                auto* bs = node->as_block_scope_unsafe();
                for (ASTNode* c : bs->nodes) walk_stmt(c, env);
                break;
            }
            case ASTNodeKind::UnsafeBlock: {
                auto* ub = node->as_unsafe_block_unsafe();
                if (env.loop && check_loops_)
                    report(ub, "SAFE-PAR-005", "unsafe blocks are not allowed in a parallel loop body");
                walk_scope(ub->scope, env);
                break;
            }
            case ASTNodeKind::SwitchStmt: {
                auto* sw = static_cast<SwitchStatement*>(node);
                walk_value(sw->expression, env);
                for (auto& c : sw->cases) walk_value(c.first, env);
                for (auto& s : sw->scopes) walk_scope(s, env);
                break;
            }
            case ASTNodeKind::ContinueStmt:
                if (env.loop && check_loops_ && false) {}
                break;
            case ASTNodeKind::BreakStmt: {
                auto* br = static_cast<BreakStatement*>(node);
                if (env.loop && check_loops_)
                    report(br, "SAFE-PAR-006", "break is not allowed in a parallel loop body");
                if (br->value) walk_value(br->value, env);
                break;
            }
            case ASTNodeKind::ReturnStmt: {
                auto* ret = static_cast<ReturnStatement*>(node);
                if (env.loop && check_loops_)
                    report(ret, "SAFE-PAR-006", "return is not allowed in a parallel loop body");
                if (ret->value) walk_value(ret->value, env);
                break;
            }
            case ASTNodeKind::ThrowStmt: {
                auto* th = static_cast<ThrowStatement*>(node);
                if (env.loop && check_loops_)
                    report(th, "SAFE-PAR-006", "throw is not allowed in a parallel loop body");
                if (th->value) walk_value(th->value, env);
                break;
            }
            case ASTNodeKind::UnreachableStmt:
                if (env.loop && check_loops_)
                    report(node, "SAFE-PAR-006", "unreachable is not allowed in a parallel loop body");
                break;
            case ASTNodeKind::InlineAsmStmt:
                if (env.loop && check_loops_)
                    report(node, "SAFE-PAR-005", "inline asm is not allowed in a parallel loop body");
                break;
            case ASTNodeKind::DeleteStmt:
            case ASTNodeKind::DeallocStmt:
            case ASTNodeKind::PlacementNewNode: {
                if (env.loop && check_loops_)
                    report(node, "SAFE-PAR-005", "explicit destruction/allocation is not allowed in a parallel loop body");
                break;
            }
            case ASTNodeKind::TryStmt: {
                auto* tc = static_cast<TryCatch*>(node);
                if (env.loop && check_loops_)
                    report(tc, "SAFE-PAR-006", "try/catch is not allowed in a parallel loop body");
                if (tc->tryCall) walk_value(tc->tryCall, env);
                if (tc->catchScope.has_value()) walk_scope(tc->catchScope.value(), env);
                break;
            }
            case ASTNodeKind::ComptimeBlock: {
                auto* cb = static_cast<ComptimeBlock*>(node);
                WalkEnv sub = env;
                sub.disallowed = true;
                sub.loop = nullptr;
                walk_scope(cb->body, sub);
                break;
            }
            case ASTNodeKind::PatternMatchExprNode: {
                auto* pm = static_cast<PatternMatchExprNode*>(node);
                if (env.loop && check_loops_)
                    report(node, "SAFE-PAR-005", "pattern destructuring is not supported in a parallel loop body");
                walk_value(&pm->value, env);
                break;
            }
            case ASTNodeKind::AliasStmt: {
                auto* al = static_cast<AliasStmt*>(node);
                walk_value(al->value, env);
                break;
            }
            default:
                break;
        }
    }

    bool validate_for_in(ForInLoop* loop, LoopCtx& ctx) {
        ctx.exec = loop->exec_kind();
        ctx.fil = loop;
        if (loop->is_reversed()) {
            report(loop, "SAFE-PAR-001", "reversed is not supported on par/simd for loops");
            return false;
        }
        if (loop->iteration_kind != ForInLoopIterationKind::Array &&
            loop->iteration_kind != ForInLoopIterationKind::Linear) {
            report(loop, "SAFE-PAR-001",
                   "par/simd for-in supports only fixed arrays, vector, span and mut_span containers");
            return false;
        }
        Value* expr = strip_casts(loop->expr);
        ASTNode* root = linked_binding(expr);
        if (!root || (root->kind() != ASTNodeKind::VarInitStmt &&
                      root->kind() != ASTNodeKind::FunctionParam)) {
            report(loop, "SAFE-PAR-001",
                   "par/simd for-in requires a local or parameter container expression");
            return false;
        }
        if (binding_is_global(root)) {
            report(loop, "SAFE-PAR-001",
                   "par/simd for-in does not allow a global container root");
            return false;
        }
        ContainerInfo ci = container_from_type(binding_type(root));
        if (!ci.valid) {
            report(loop, "SAFE-PAR-001",
                   "par/simd for-in requires a fixed array, vector, span or mut_span");
            return false;
        }
        if (loop->iteration_kind == ForInLoopIterationKind::Array &&
            ci.kind != ContainerKind::Array) {
            report(loop, "SAFE-PAR-001", "array for-in container type mismatch");
            return false;
        }
        if (loop->iteration_kind == ForInLoopIterationKind::Linear &&
            ci.kind == ContainerKind::Array) {
            report(loop, "SAFE-PAR-001", "linear for-in container type mismatch");
            return false;
        }
        ctx.iter_root = root;
        ctx.container = ci;
        ctx.index_binding = loop->index_init;
        const bool mut_binding = loop->is_mut_reference_binding();
        ctx.elem_mutable = mut_binding;
        if (mut_binding) {
            if (!container_allows_mutation(ci) || !binding_is_mutable_lvalue(root)) {
                report(loop, "SAFE-PAR-001",
                       "&mut element binding requires a mutable array/vector/mut_span source");
                return false;
            }
        }
        // Send/Sync gate for real parallel execution (M2 is same-thread
        // sequential, but the static contract is enforced for M3 parity).
        if (check_loops_ && for_exec_is_parallel(ctx.exec)) {
            BaseType* elem = loop->getIterationElementActualType();
            std::unordered_set<MembersContainer*> visiting;
            const AutoTraitKind kind = mut_binding ? AutoTraitKind::Send
                                                   : AutoTraitKind::Sync;
            if (!type_satisfies_auto_trait(elem, kind, visiting, &impls_,
                                           (ASTNode*) core_.send_interface,
                                           (ASTNode*) core_.sync_interface,
                                           nullptr)) {
                report(loop, "SAFE-PAR-003",
                       mut_binding
                           ? "par for &mut element type does not satisfy Send"
                           : "par for read-only element type does not satisfy Sync");
                return false;
            }
        }
        return true;
    }

    bool validate_counted(ForLoop* loop, LoopCtx& ctx) {
        ctx.exec = loop->exec_kind;
        ctx.fl = loop;
        if (!loop->initializer ||
            loop->initializer->kind() != ASTNodeKind::VarInitStmt) {
            report(loop, "SAFE-PAR-001",
                   "counted par/simd loop requires `var i : u32|u64 = 0` initializer");
            return false;
        }
        auto* init = loop->initializer->as_var_init_unsafe();
        if (init->is_const() || !init->known_type() ||
            !is_unsigned_int_type(init->known_type())) {
            report(loop, "SAFE-PAR-001",
                   "counted par/simd loop index must be an unsigned integer variable");
            return false;
        }
        uint64_t initv = 0;
        if (!init->value || !int_constant(init->value, initv) || initv != 0) {
            report(loop, "SAFE-PAR-001",
                   "counted par/simd loop index must be initialized to 0");
            return false;
        }
        ctx.index_binding = init;
        Value* cond = strip_single_chain(loop->conditionExpr);
        if (!cond || cond->val_kind() != ValueKind::Expression) {
            report(loop, "SAFE-PAR-001",
                   "counted par/simd loop condition must be `i < BOUND`");
            return false;
        }
        auto* ex = cond->as_expression_unsafe();
        if (ex->operation != Operation::LessThan ||
            !same_binding(ex->firstValue, init)) {
            report(loop, "SAFE-PAR-001",
                   "counted par/simd loop condition must have the canonical form `i < BOUND`");
            return false;
        }
        Value* bound = ex->secondValue;
        BaseType* bt = bound ? bound->getType() : nullptr;
        if (bt && bt->canonical() && bt->canonical()->kind() == BaseTypeKind::IntN &&
            !is_unsigned_int_type(bt)) {
            report(loop, "SAFE-PAR-001",
                   "counted par/simd loop bound must be unsigned");
            return false;
        }
        if (!validate_bound_expression(bound)) {
            report(loop, "SAFE-PAR-001",
                   "unsupported expression in counted par/simd loop bound");
            return false;
        }
        // Incrementer: `i++` / `++i` (canonical step 1).
        bool step_ok = false;
        if (loop->incrementerExpr) {
            if (loop->incrementerExpr->kind() == ASTNodeKind::IncDecNode) {
                auto* inc = loop->incrementerExpr->as_inc_dec_node_unsafe();
                step_ok = inc->value.increment && same_binding(inc->value.getValue(), init);
            } else if (loop->incrementerExpr->kind() == ASTNodeKind::AssignmentStmt) {
                auto* as = loop->incrementerExpr->as_assignment_unsafe();
                uint64_t one = 0;
                step_ok = as->assOp == Operation::Addition &&
                          same_binding(as->lhs, init) &&
                          int_constant(as->value, one) && one == 1;
            }
        }
        if (!step_ok) {
            report(loop, "SAFE-PAR-001",
                   "counted par/simd loop incrementer must be `i++` (step 1)");
            return false;
        }
        BoundInfo bi;
        if (!classify_bound(bound, bi)) {
            report(loop, "SAFE-PAR-001",
                   "unsupported counted par/simd loop bound (expected constant, size()/len() or chunk_count(W))");
            return false;
        }
        switch (bi.kind) {
            case BoundKind::Constant:
                ctx.bound_is_const = true;
                ctx.bound_const = bi.constant;
                break;
            case BoundKind::SizeOfRoot:
                ctx.bound_root = bi.root;
                break;
            case BoundKind::ChunkCount: {
                ctx.chunk_pattern = true;
                ctx.chunk_width = bi.width;
                ctx.chunk_root = bi.root;
                ContainerInfo cci = container_from_type(binding_type(bi.root));
                if (!cci.valid || cci.kind == ContainerKind::Span ||
                    !binding_is_mutable_lvalue(bi.root)) {
                    report(loop, "SAFE-PAR-001",
                           "chunk pattern requires a mutable vector or mut_span root");
                    return false;
                }
                break;
            }
            case BoundKind::Runtime:
                break;
            default:
                report(loop, "SAFE-PAR-001", "invalid counted par/simd loop bound");
                return false;
        }
        return true;
    }

    bool try_mark_chunk_local(VarInitStatement* vi, LoopCtx* ctx) {
        if (!ctx || !ctx->chunk_pattern || !vi || !vi->value) return false;
        Value* v = strip_single_chain(vi->value);
        if (!v || v->val_kind() != ValueKind::FunctionCall) return false;
        auto* call = v->as_func_call_unsafe();
        chem::string_view nm;
        Value* recv = nullptr;
        if (!method_call_parts(call, nm, recv) || !recv || nm != "chunk") return false;
        if (call->values.size() != 2) return false;
        ASTNode* rroot = linked_binding(recv);
        if (!rroot || rroot != ctx->chunk_root) {
            report(call, "SAFE-PAR-002",
                   "chunk must be derived from the loop's chunked container root");
            return true;
        }
        if (!same_binding(call->values[0], ctx->index_binding)) {
            report(call, "SAFE-PAR-002",
                   "chunk ordinal must be the loop index");
            return true;
        }
        uint64_t w = 0;
        if (!int_constant(call->values[1], w) || w == 0) {
            report(call, "SAFE-PAR-001", "chunk width must be a positive constant");
            return true;
        }
        if (w != ctx->chunk_width) {
            report(call, "SAFE-PAR-001", "chunk width must match chunk_count(W)");
            return true;
        }
        ctx->chunk_locals.insert(vi);
        return true;
    }

    bool is_loop_owned_root(LoopCtx* ctx, ASTNode* base) {
        if (!ctx || !base) return false;
        if (base == ctx->iter_root || base == ctx->index_binding ||
            base == ctx->chunk_root)
            return true;
        if (ctx->fil && base == ctx->fil) return true;
        if (ctx->iteration_locals.count(base)) return true;
        if (ctx->chunk_locals.count(base)) return true;
        return false;
    }

    void check_capture_read(ASTNode* base, Value* at, LoopCtx* ctx) {
        if (!ctx || !base) return;
        if (is_loop_owned_root(ctx, base)) return;
        BaseType* t = binding_type(base);
        if (!t) {
            report(at, "SAFE-PAR-003",
                   "parallel loop reads a value with unknown storage/type");
            return;
        }
        BaseType* c = t->canonical();
        if (c && c->kind() == BaseTypeKind::Pointer) {
            report(at, "SAFE-PAR-003",
                   "parallel loop cannot use a captured raw pointer");
            return;
        }
        if (c && c->kind() == BaseTypeKind::Reference &&
            c->as_reference_type_unsafe()->is_mutable) {
            report(at, "SAFE-PAR-003",
                   "parallel loop cannot use a captured mutable reference");
            return;
        }
        if (for_exec_is_parallel(ctx->exec)) {
            std::unordered_set<MembersContainer*> visiting;
            if (!type_satisfies_auto_trait(t, AutoTraitKind::Sync, visiting, &impls_,
                                           (ASTNode*) core_.send_interface,
                                           (ASTNode*) core_.sync_interface,
                                           nullptr)) {
                report(at, "SAFE-PAR-003",
                       "captured value read by a par loop is not Sync");
            }
        }
    }

    void check_read_path(AccessPath& p, Value* source, LoopCtx* ctx) {
        if (!p.valid || !p.base || !ctx) return;
        if (p.base == ctx->fil) {
            // loop element binding, read-only or &mut
            return;
        }
        if (p.base == ctx->index_binding) return;
        if (ctx->iteration_locals.count(p.base)) return;
        if (ctx->chunk_locals.count(p.base)) return;
        if (ctx->iter_root && p.base == ctx->iter_root) {
            if (ctx->fil) {
                report(source, "SAFE-PAR-002",
                       "cannot access the iterated container root directly in a par/simd for-in body");
                return;
            }
            if (ctx->chunk_pattern) {
                report(source, "SAFE-PAR-002",
                       "cannot access the chunked container root directly; use the owned chunk");
                return;
            }
        }
        // Any container root in a counted loop is a partition candidate: only
        // `root[i]` at the loop index is safe to read in the body.
        ContainerInfo ci = container_from_type(binding_type(p.base));
        if (ctx->fl) {
            if (ci.valid) {
                bool at_index = !p.steps.empty() &&
                                p.steps[0].kind == PathStep::Index &&
                                same_binding(p.steps[0].index, ctx->index_binding);
                if (!at_index) {
                    report(source, "SAFE-PAR-002",
                           "counted par/simd loop may only access a container at the loop index");
                    return;
                }
                if (ci.kind == ContainerKind::Array && ctx->bound_is_const &&
                    ctx->bound_const > ci.array_len) {
                    report(source, "SAFE-PAR-001",
                           "counted par/simd loop constant bound exceeds the fixed array length");
                    return;
                }
                // A mutable mut_span partition root is exclusively indexed per
                // iteration; only the element Send requirement applies for par.
                if (ci.kind == ContainerKind::MutSpan &&
                    binding_is_mutable_lvalue(p.base)) {
                    if (for_exec_is_parallel(ctx->exec) && ci.elem) {
                        std::unordered_set<MembersContainer*> visiting;
                        if (!type_satisfies_auto_trait(ci.elem, AutoTraitKind::Send,
                                                       visiting, &impls_,
                                                       (ASTNode*) core_.send_interface,
                                                       (ASTNode*) core_.sync_interface,
                                                       nullptr)) {
                            report(source, "SAFE-PAR-003",
                                   "counted par loop element type is not Send");
                        }
                    }
                    return;
                }
                // Reading a[i] in the same iteration is safe; par still needs
                // the captured container type to be Sync.
                if (for_exec_is_parallel(ctx->exec)) {
                    std::unordered_set<MembersContainer*> visiting;
                    if (!type_satisfies_auto_trait(binding_type(p.base),
                                                   AutoTraitKind::Sync, visiting,
                                                   &impls_,
                                                   (ASTNode*) core_.send_interface,
                                                   (ASTNode*) core_.sync_interface,
                                                   nullptr)) {
                        report(source, "SAFE-PAR-003",
                               "captured container read by a par loop is not Sync");
                    }
                }
                return;
            }
        }
        check_capture_read(p.base, source, ctx);
    }

    void check_write(Value* lhs, LoopCtx* ctx) {
        if (!lhs) return;
        if (lhs->val_kind() == ValueKind::UnsafeValue ||
            lhs->val_kind() == ValueKind::ReferenceOfValue ||
            lhs->val_kind() == ValueKind::AddrOfValue) {
            report(lhs, "SAFE-PAR-004", "alias/address-taking write is not allowed in a parallel loop");
            return;
        }
        AccessPath p;
        if (!extract_path(lhs, p)) {
            report(lhs, "SAFE-PAR-002",
                   "write target in a parallel loop is not a recognized owned place");
            return;
        }
        // Walk index expressions (they may contain calls/unsafe/reads).
        for (auto& st : p.steps) {
            if (st.kind == PathStep::Index && st.index) {
                WalkEnv env;
                env.loop = ctx;
                walk_value(st.index, env);
            }
        }
        if (path_crosses_reference_field(p)) {
            report(lhs, "SAFE-PAR-004",
                   "write through a stored reference/pointer field is not allowed in a parallel loop");
            return;
        }
        ASTNode* base = p.base;
        if (!base) {
            report(lhs, "SAFE-PAR-002", "write target has no resolvable root");
            return;
        }
        if (ctx->fil && base == ctx->fil) {
            if (!ctx->elem_mutable) {
                report(lhs, "SAFE-PAR-002",
                       "write to a read-only loop element (use `&mut` binding)");
                return;
            }
            if (p.steps.empty()) {
                report(lhs, "SAFE-PAR-002",
                       "cannot reassign the loop element binding itself");
                return;
            }
            // `*x` / `x.field` / inline nested access is owned by this iteration.
            return;
        }
        if (base == ctx->index_binding) {
            report(lhs, "SAFE-PAR-002", "cannot write the loop index in a parallel loop");
            return;
        }
        if (ctx->iteration_locals.count(base)) {
            return;
        }
        if (ctx->chunk_locals.count(base)) {
            if (p.steps.empty()) {
                report(lhs, "SAFE-PAR-002", "cannot reassign the owned chunk binding");
                return;
            }
            return;
        }
        // A captured local reference/pointer alias is never an owned place,
        // even if its pointee is an array (only direct params, owned locals and
        // mut_span lvalues are partition roots).
        if (base->kind() == ASTNodeKind::VarInitStmt && !binding_is_global(base)) {
            BaseType* bt = binding_type(base);
            BaseType* bc = bt ? bt->canonical() : nullptr;
            if (bc && (bc->kind() == BaseTypeKind::Reference ||
                       bc->kind() == BaseTypeKind::Pointer)) {
                report(lhs, "SAFE-PAR-004",
                       "write through a captured reference/pointer alias is not allowed in a parallel loop");
                return;
            }
        }
        if (ctx->chunk_pattern) {
            if (base == ctx->chunk_root || binding_is_constant_or_global(base)) {
                report(lhs, "SAFE-PAR-002",
                       "direct write to the chunked container root is not allowed; write through the owned chunk");
                return;
            }
        }
        // Counted-loop partitioned index write: a[i] at the loop index.
        if (ctx->fl) {
            ContainerInfo ci = container_from_type(binding_type(base));
            if (ci.valid) {
                if (!binding_is_mutable_lvalue(base)) {
                    report(lhs, "SAFE-PAR-002",
                           "indexed par/simd write requires a mutable container lvalue");
                    return;
                }
                if (ci.kind == ContainerKind::Span) {
                    report(lhs, "SAFE-PAR-002",
                           "cannot write through an immutable span in a parallel loop");
                    return;
                }
                if (ci.kind == ContainerKind::Vector) {
                    report(lhs, "SAFE-PAR-002",
                           "vector does not support indexed writes in a par/simd loop; use `&mut x in v` or `as_mut_span()`");
                    return;
                }
                bool first_is_loop_index = !p.steps.empty() &&
                    p.steps[0].kind == PathStep::Index &&
                    same_binding(p.steps[0].index, ctx->index_binding);
                if (!first_is_loop_index) {
                    report(lhs, "SAFE-PAR-002",
                           "par/simd counted write must index the container with the loop index (a[i])");
                    return;
                }
                if (ci.kind == ContainerKind::Array && ctx->bound_is_const &&
                    ctx->bound_const > ci.array_len) {
                    report(lhs, "SAFE-PAR-001",
                           "counted par/simd loop constant bound exceeds the fixed array length");
                    return;
                }
                if (for_exec_is_parallel(ctx->exec) && ci.elem) {
                    std::unordered_set<MembersContainer*> visiting;
                    if (!type_satisfies_auto_trait(ci.elem, AutoTraitKind::Send,
                                                   visiting, &impls_,
                                                   (ASTNode*) core_.send_interface,
                                                   (ASTNode*) core_.sync_interface,
                                                   nullptr)) {
                        report(lhs, "SAFE-PAR-003",
                               "counted par loop element type is not Send");
                        return;
                    }
                }
                // Further inline field/index steps stay inside the owned element.
                return;
            }
        }
        if (binding_is_constant_or_global(base) || !is_loop_owned_root(ctx, base)) {
            report(lhs, "SAFE-PAR-003",
                   "captured value is mutated inside a parallel loop (reductions are not accepted)");
            return;
        }
        report(lhs, "SAFE-PAR-002",
               "write target is not owned by this parallel loop iteration");
    }

    bool binding_is_constant_or_global(ASTNode* base) {
        return binding_is_const(base) || binding_is_global(base);
    }

    bool check_parallel_intrinsic_call(FunctionCall* call, LoopCtx* ctx, WalkEnv env) {
        chem::string_view nm;
        Value* recv = nullptr;
        if (!method_call_parts(call, nm, recv) || !recv) return false;
        ASTNode* rroot = linked_binding(recv);
        if (nm == "chunk" && ctx->chunk_pattern) {
            if (call->values.size() != 2 || rroot != ctx->chunk_root) return false;
            if (!same_binding(call->values[0], ctx->index_binding)) {
                report(call, "SAFE-PAR-002", "chunk ordinal must be the loop index");
                return true;
            }
            uint64_t w = 0;
            if (!int_constant(call->values[1], w) || w == 0 ||
                w != ctx->chunk_width) {
                report(call, "SAFE-PAR-001",
                       "chunk width must be the same positive constant as chunk_count(W)");
                return true;
            }
            return true;
        }
        if ((nm == "size" || nm == "len") && call->values.empty() &&
            ctx->chunk_locals.count(rroot)) {
            // Reading the length of the iteration-owned chunk is safe.
            return true;
        }
        if (nm == "chunk_count" && ctx->chunk_pattern) {
            // Only the header may call chunk_count; body use is rejected as a call.
            report(call, "SAFE-PAR-005",
                   "calls other than the recognized chunk(i, W) pattern are not allowed in a parallel loop body");
            return true;
        }
        (void)env;
        return false;
    }

    void walk_value(Value* value, WalkEnv env) {
        if (!value) return;
        if (value->val_kind() == ValueKind::AccessChain) {
            auto* ch = value->as_access_chain_unsafe();
            if (ch->values.size() == 1) {
                walk_value(ch->values[0], env);
                return;
            }
        }
        switch (value->val_kind()) {
            case ValueKind::Identifier: {
                auto* id = value->as_identifier_unsafe();
                if (env.loop && check_loops_) {
                    AccessPath p;
                    p.base = id->linked;
                    p.valid = id->linked != nullptr;
                    check_read_path(p, value, env.loop);
                }
                break;
            }
            case ValueKind::AccessChain: {
                WalkEnv e = env;
                if (e.loop && check_loops_) {
                    AccessPath p;
                    if (extract_path(value, p)) {
                        for (auto& st : p.steps) {
                            if (st.kind == PathStep::Index && st.index)
                                walk_value(st.index, e);
                        }
                        check_read_path(p, value, e.loop);
                        break;
                    }
                }
                auto* ch = value->as_access_chain_unsafe();
                for (Value* v : ch->values) walk_value(v, e);
                break;
            }
            case ValueKind::IndexOperator: {
                auto* io = value->as_index_op_unsafe();
                if (env.loop && check_loops_) {
                    AccessPath p;
                    if (extract_path(value, p)) {
                        for (auto& st : p.steps) {
                            if (st.kind == PathStep::Index && st.index)
                                walk_value(st.index, env);
                        }
                        check_read_path(p, value, env.loop);
                        return;
                    }
                }
                walk_value(io->parent_val, env);
                walk_value(io->idx, env);
                break;
            }
            case ValueKind::DereferenceValue: {
                auto* d = value->as_dereference_value_unsafe();
                if (env.loop && check_loops_) {
                    AccessPath p;
                    if (extract_path(value, p)) {
                        check_read_path(p, value, env.loop);
                        break;
                    }
                }
                walk_value(d->getValue(), env);
                break;
            }
            case ValueKind::Expression: {
                auto* e = value->as_expression_unsafe();
                walk_value(e->firstValue, env);
                walk_value(e->secondValue, env);
                break;
            }
            case ValueKind::CastedValue:
                walk_value(value->as_casted_value_unsafe()->value, env);
                break;
            case ValueKind::NegativeValue:
                walk_value(value->as_negative_value_unsafe()->getValue(), env);
                break;
            case ValueKind::NotValue:
                walk_value(value->as_not_value_unsafe()->getValue(), env);
                break;
            case ValueKind::BitwiseNot:
                walk_value(value->as_bitwise_not_unsafe()->getValue(), env);
                break;
            case ValueKind::IncDecValue: {
                auto* inc = value->as_inc_dec_value_unsafe();
                if (env.loop && check_loops_)
                    check_write(inc->getValue(), env.loop);
                else
                    walk_value(inc->getValue(), env);
                break;
            }
            case ValueKind::FunctionCall: {
                auto* call = value->as_func_call_unsafe();
                if (env.loop && check_loops_) {
                    if (check_parallel_intrinsic_call(call, env.loop, env)) break;
                    report(call, "SAFE-PAR-005",
                           "calls in a parallel loop body cannot be verified (inline simple arithmetic or use the chunk pattern)");
                    break;
                }
                if (check_distinct_)
                    check_distinct_call(call);
                walk_value(call->parent_val, env);
                for (Value* arg : call->values) walk_value(arg, env);
                break;
            }
            case ValueKind::ReferenceOfValue: {
                auto* r = value->as_reference_of_value_unsafe();
                if (env.loop && check_loops_) {
                    report(value, "SAFE-PAR-004",
                           "taking a reference/borrow inside a parallel loop body is not allowed");
                    break;
                }
                walk_value(r->value, env);
                break;
            }
            case ValueKind::AddrOfValue: {
                auto* a = value->as_addr_of_value_unsafe();
                if (env.loop && check_loops_) {
                    report(value, "SAFE-PAR-004",
                           "taking an address/raw pointer inside a parallel loop body is not allowed");
                    break;
                }
                walk_value(a->value, env);
                break;
            }
            case ValueKind::UnsafeValue: {
                auto* u = static_cast<UnsafeValue*>(value);
                if (env.loop && check_loops_)
                    report(value, "SAFE-PAR-005", "unsafe expressions are not allowed in a parallel loop body");
                walk_value(u->getValue(), env);
                break;
            }
            case ValueKind::ArrayValue: {
                auto* av = static_cast<ArrayValue*>(value);
                for (Value* e : av->values) walk_value(e, env);
                break;
            }
            case ValueKind::StructValue: {
                auto* sv = static_cast<StructValue*>(value);
                for (auto& entry : sv->values) walk_value(entry.second.value, env);
                break;
            }
            case ValueKind::LambdaFunc: {
                auto* lf = static_cast<LambdaFunction*>(value);
                if (env.loop && check_loops_)
                    report(value, "SAFE-PAR-005", "closures inside a parallel loop body are not allowed");
                WalkEnv sub;
                sub.disallowed = true;
                sub.loop = nullptr;
                walk_scope(lf->scope, sub);
                break;
            }
            case ValueKind::AwaitExpr: {
                auto* aw = value->as_await_expression_unsafe();
                if (env.loop && check_loops_)
                    report(value, "SAFE-PAR-006", "await is not allowed in a parallel loop body");
                walk_value(aw->getInner(), env);
                break;
            }
            case ValueKind::DynamicValue: {
                auto* dv = static_cast<DynamicValue*>(value);
                if (env.loop && check_loops_)
                    report(value, "SAFE-PAR-005", "dynamic values/calls are not verifiable in a parallel loop body");
                walk_value(dv->value, env);
                break;
            }
            case ValueKind::NewValue: {
                auto* nv = static_cast<NewValue*>(value);
                if (env.loop && check_loops_)
                    report(value, "SAFE-PAR-005", "allocation/new is not allowed in a parallel loop body");
                walk_value(nv->value, env);
                break;
            }
            case ValueKind::NewTypedValue: {
                if (env.loop && check_loops_)
                    report(value, "SAFE-PAR-005", "allocation/new is not allowed in a parallel loop body");
                break;
            }
            case ValueKind::PlacementNewValue: {
                auto* pn = static_cast<PlacementNewValue*>(value);
                if (env.loop && check_loops_)
                    report(value, "SAFE-PAR-005", "placement new is not allowed in a parallel loop body");
                walk_value(pn->pointer, env);
                walk_value(pn->value, env);
                break;
            }
            case ValueKind::BlockValue: {
                auto* bv = static_cast<BlockValue*>(value);
                if (env.loop && check_loops_)
                    report(value, "SAFE-PAR-005", "block expressions are not supported in a parallel loop body");
                walk_scope(bv->scope, env);
                break;
            }
            case ValueKind::IfValue: {
                auto* iv = static_cast<IfValue*>(value);
                if (env.loop && check_loops_)
                    report(value, "SAFE-PAR-006", "if-expressions are not supported in a parallel loop body");
                walk_stmt(&iv->stmt, env);
                break;
            }
            case ValueKind::SwitchValue: {
                auto* sv = static_cast<SwitchValue*>(value);
                if (env.loop && check_loops_)
                    report(value, "SAFE-PAR-005", "switch-expressions are not supported in a parallel loop body");
                walk_stmt(&sv->stmt, env);
                break;
            }
            case ValueKind::LoopValue: {
                auto* lv = static_cast<LoopValue*>(value);
                if (env.loop && check_loops_)
                    report(value, "SAFE-PAR-006", "loop-expressions are not supported in a parallel loop body");
                walk_scope(lv->stmt.body, env);
                break;
            }
            case ValueKind::ComptimeValue: {
                auto* cv = static_cast<ComptimeValue*>(value);
                if (env.loop && check_loops_)
                    report(value, "SAFE-PAR-005", "comptime values are not allowed in a parallel loop body");
                walk_value(cv->getValue(), env);
                break;
            }
            case ValueKind::IsValue: {
                auto* isv = static_cast<IsValue*>(value);
                walk_value(isv->value, env);
                break;
            }
            case ValueKind::InValue: {
                auto* inv = static_cast<InValue*>(value);
                walk_value(inv->value, env);
                for (Value* c : inv->values) walk_value(c, env);
                break;
            }
            case ValueKind::ExtractionValue: {
                auto* ev = static_cast<ExtractionValue*>(value);
                walk_value(ev->value, env);
                break;
            }
            case ValueKind::PatternMatchExpr: {
                auto* pm = static_cast<PatternMatchExpr*>(value);
                if (env.loop && check_loops_)
                    report(value, "SAFE-PAR-005", "pattern matching is not supported in a parallel loop body");
                walk_value(pm->expression, env);
                break;
            }
            case ValueKind::ExpressiveString: {
                auto* es = static_cast<ExpressiveString*>(value);
                for (Value* c : es->values) walk_value(c, env);
                break;
            }
            default:
                break;
        }
    }

    // ── distinct call-site checking ───────────────────────────────────────

    void check_distinct_value(Value* v) {
        if (!v) return;
        WalkEnv env;
        // For top-level initializers, only recurse into calls; no loop context.
        walk_value(v, env);
    }

    Value* receiver_from_parent(Value* parent) {
        if (!parent) return nullptr;
        if (parent->val_kind() == ValueKind::AccessChain) {
            auto* ch = parent->as_access_chain_unsafe();
            if (ch->values.size() >= 2) {
                if (ch->values.size() == 2) return ch->values[0];
                return nullptr;
            }
        }
        return nullptr;
    }

    ArgExtent classify_value(Value* v, int depth = 0) {
        ArgExtent out;
        if (!v || depth > 24) { out.unknown = true; return out; }
        v = strip_single_chain(v);
        if (!v) { out.unknown = true; return out; }
        if (v->val_kind() == ValueKind::UnsafeValue) {
            auto* u = static_cast<UnsafeValue*>(v);
            if (u->getValue()) v = strip_single_chain(u->getValue());
        }
        if (is_pointer_like_type(v->getType())) out.pointer_like = true;
        switch (v->val_kind()) {
            case ValueKind::ReferenceOfValue: {
                auto* r = v->as_reference_of_value_unsafe();
                out = classify_value(r->value, depth + 1);
                out.pointer_like = true;
                return out;
            }
            case ValueKind::AddrOfValue: {
                auto* a = v->as_addr_of_value_unsafe();
                out = classify_value(a->value, depth + 1);
                out.pointer_like = true;
                return out;
            }
            case ValueKind::CastedValue:
                return classify_value(v->as_casted_value_unsafe()->value, depth + 1);
            case ValueKind::Identifier: {
                auto* id = v->as_identifier_unsafe();
                ASTNode* b = id->linked;
                if (!b) { out.unknown = true; return out; }
                if (b->kind() == ASTNodeKind::FunctionParam) {
                    auto* p = b->as_func_param_unsafe();
                    out.kind = ArgExtent::Param;
                    out.root = b;
                    out.pointer_like = out.pointer_like || is_pointer_like_type(const_cast<BaseType*>(p->type.getType()));
                    return out;
                }
                if (b->kind() == ASTNodeKind::VarInitStmt) {
                    auto* vi = b->as_var_init_unsafe();
                    // Follow simple alias/view initializers for pointer-like locals.
                    if (out.pointer_like && vi->value && depth < 20) {
                        if (extent_in_progress_.insert(vi).second) {
                            ArgExtent inner = classify_value(vi->value, depth + 1);
                            extent_in_progress_.erase(vi);
                            if (!inner.unknown) {
                                inner.pointer_like = inner.pointer_like || out.pointer_like;
                                return inner;
                            }
                        }
                    }
                    if (vi->is_top_level()) {
                        out.kind = ArgExtent::Global;
                        out.root = vi;
                        out.pointer_like = out.pointer_like || is_pointer_like_type(vi->known_type());
                        if (out.pointer_like) out.unknown = true;
                        return out;
                    }
                    out.kind = ArgExtent::Local;
                    out.root = vi;
                    out.pointer_like = out.pointer_like || is_pointer_like_type(vi->known_type());
                    if (out.pointer_like) {
                        out.unknown = true;
                    }
                    return out;
                }
                if (b->kind() == ASTNodeKind::ForInLoopStmt) {
                    out.kind = ArgExtent::Unknown;
                    out.root = b;
                    out.unknown = true;
                    return out;
                }
                out.unknown = true;
                return out;
            }
            case ValueKind::IndexOperator: {
                auto* io = static_cast<IndexOperator*>(v);
                out = classify_value(io->parent_val, depth + 1);
                uint64_t c = 0;
                if (int_constant(io->idx, c)) {
                    // Indexing a pointer-like view gives one element; for a raw
                    // array passed by index the resulting reference is one slot.
                    out.whole = false;
                    out.range_known = true;
                    out.lo = c;
                    out.hi = c + 1;
                } else {
                    out.whole = false;
                    out.range_known = false;
                    out.unknown = true;
                }
                out.pointer_like = true;
                return out;
            }
            case ValueKind::AccessChain: {
                auto* ch = v->as_access_chain_unsafe();
                if (ch->values.size() < 2) { out.unknown = true; return out; }
                out = classify_value(ch->values[0], depth + 1);
                for (size_t i = 1; i < ch->values.size(); ++i) {
                    Value* f = ch->values[i];
                    if (!f || f->val_kind() != ValueKind::Identifier) {
                        out.unknown = true;
                        return out;
                    }
                    out.fields.push_back(f->as_identifier_unsafe()->value);
                }
                out.whole = false;
                return out;
            }
            case ValueKind::FunctionCall: {
                auto* call = v->as_func_call_unsafe();
                chem::string_view nm;
                Value* recv = nullptr;
                if (method_call_parts(call, nm, recv) && recv) {
                    if (nm == "as_span" || nm == "as_mut_span") {
                        out = classify_value(recv, depth + 1);
                        out.pointer_like = true;
                        return out;
                    }
                    if (nm == "subview") {
                        out = classify_value(recv, depth + 1);
                        out.pointer_like = true;
                        out.whole = false;
                        uint64_t lo = 0, hi = 0;
                        if (call->values.size() == 2 &&
                            int_constant(call->values[0], lo) &&
                            int_constant(call->values[1], hi) && hi >= lo) {
                            out.range_known = true;
                            out.lo = lo;
                            out.hi = hi;
                        } else {
                            out.range_known = false;
                            out.unknown = true;
                        }
                        return out;
                    }
                    if (nm == "get_mut" || nm == "at_mut" || nm == "get_ptr" ||
                        nm == "at" || nm == "at_ref") {
                        out = classify_value(recv, depth + 1);
                        out.pointer_like = true;
                        out.whole = false;
                        uint64_t c = 0;
                        if (call->values.size() == 1 && int_constant(call->values[0], c)) {
                            out.range_known = true;
                            out.lo = c;
                            out.hi = c + 1;
                        } else {
                            out.range_known = false;
                            out.unknown = true;
                        }
                        return out;
                    }
                    if (nm == "chunk") {
                        out = classify_value(recv, depth + 1);
                        out.pointer_like = true;
                        out.whole = false;
                        uint64_t w = 0;
                        if (call->values.size() == 2 &&
                            int_constant(call->values[0], out.lo) &&
                            int_constant(call->values[1], w) && w > 0) {
                            // ordinal * width; actual end is clamped by length,
                            // distinct ordinals are still disjoint ranges.
                            out.lo *= w;
                            out.hi = out.lo + w;
                            out.range_known = true;
                        } else {
                            out.range_known = false;
                            out.unknown = true;
                        }
                        return out;
                    }
                }
                if (out.pointer_like) {
                    out.unknown = true;
                    return out;
                }
                out.kind = ArgExtent::Fresh;
                out.fresh_id = call;
                out.whole = false;
                return out;
            }
            case ValueKind::ArrayValue:
            case ValueKind::StructValue:
            case ValueKind::NewValue:
            case ValueKind::NewTypedValue: {
                out.kind = ArgExtent::Fresh;
                out.fresh_id = v;
                out.whole = false;
                return out;
            }
            default:
                if (out.pointer_like) {
                    out.kind = ArgExtent::Unknown;
                    out.unknown = true;
                } else {
                    out.kind = ArgExtent::Fresh;
                    out.fresh_id = v;
                    out.whole = false;
                }
                return out;
        }
    }

    // true = provably disjoint; false = cannot prove; sets overlap for a
    // provable overlap (DIST-001) vs unknown (DIST-002).
    bool extents_disjoint(const ArgExtent& a, const ArgExtent& b, bool& overlap) {
        overlap = false;
        if (a.kind == ArgExtent::Fresh && b.kind == ArgExtent::Fresh) {
            if (a.fresh_id && b.fresh_id) {
                if (a.fresh_id == b.fresh_id) { overlap = true; return false; }
                return true;
            }
            return false;
        }
        if (a.kind == ArgExtent::Fresh || b.kind == ArgExtent::Fresh) return true;
        if (!a.root || !b.root) return false;
        if (a.unknown || b.unknown) return false;
        if (a.root != b.root) {
            if (a.kind == ArgExtent::Param && b.kind == ArgExtent::Param) {
                auto* pa = static_cast<FunctionParam*>(a.root);
                auto* pb = static_cast<FunctionParam*>(b.root);
                if ((pa && pa->is_distinct()) || (pb && pb->is_distinct()))
                    return true;
                return false;
            }
            if ((a.kind == ArgExtent::Unknown || b.kind == ArgExtent::Unknown))
                return false;
            return true;
        }
        // Same root: compare field paths first (prefix overlaps).
        bool fields_conflict = false;
        const size_t n = a.fields.size() < b.fields.size() ? a.fields.size() : b.fields.size();
        for (size_t i = 0; i < n; ++i) {
            if (a.fields[i] != b.fields[i]) { fields_conflict = true; break; }
        }
        if (fields_conflict) {
            if (root_is_union_type(a.root)) {
                overlap = true;
                return false;
            }
            return true;
        }
        // Same field path or one is a subobject of the other. If both select
        // the same field path and neither has a disjoint constant range, they
        // overlap.
        if (a.fields.size() != b.fields.size()) {
            overlap = true;
            return false;
        }
        if (a.whole || b.whole) {
            overlap = true;
            return false;
        }
        if (a.range_known && b.range_known) {
            if (a.hi <= b.lo || b.hi <= a.lo) return true;
            overlap = true;
            return false;
        }
        // Same field path (or same root with no element range): overlap.
        overlap = true;
        return false;
    }

    void check_distinct_call(FunctionCall* call) {
        if (!call || !current_fn_ && false) return;
        FunctionDeclaration* fd = call->safe_linked_func();
        if (!fd) return;
        bool has_distinct = false;
        for (FunctionParam* p : fd->params) {
            if (p && p->is_distinct()) { has_distinct = true; break; }
        }
        if (!has_distinct) return;

        struct Actual {
            FunctionParam* param = nullptr;
            Value* value = nullptr;
            ArgExtent extent;
            bool pointerish = false;
        };
        std::vector<Actual> actuals;
        FunctionParam* self = fd->get_self_param();
        if (self) {
            Value* recv = receiver_from_parent(call->parent_val);
            Actual a;
            a.param = self;
            a.value = recv;
            if (recv) {
                a.extent = classify_value(recv);
                a.pointerish = a.extent.pointer_like || is_pointer_like_type(recv->getType());
            } else {
                a.extent.unknown = true;
                a.extent.pointer_like = true;
                a.pointerish = true;
            }
            actuals.push_back(std::move(a));
        }
        for (size_t i = 0; i < call->values.size(); ++i) {
            FunctionParam* p = fd->func_param_for_arg_at((unsigned) i);
            Actual a;
            a.param = p;
            a.value = call->values[i];
            if (a.value) {
                a.extent = classify_value(a.value);
                a.pointerish = a.extent.pointer_like ||
                               is_pointer_like_type(a.value->getType());
            }
            actuals.push_back(std::move(a));
        }
        for (size_t i = 0; i < actuals.size(); ++i) {
            bool marked = actuals[i].param && actuals[i].param->is_distinct();
            if (marked && !actuals[i].pointerish &&
                actuals[i].param && is_distinct_allowed_type(const_cast<BaseType*>(actuals[i].param->type.getType()))) {
                report(call, "SAFE-PAR-DIST-002",
                       "distinct contract argument cannot be proven pointer-like/disjoint");
            }
            for (size_t j = i + 1; j < actuals.size(); ++j) {
                if (!marked &&
                    !(actuals[j].param && actuals[j].param->is_distinct()))
                    continue;
                if (!actuals[i].pointerish || !actuals[j].pointerish) continue;
                bool overlap = false;
                bool disjoint = extents_disjoint(actuals[i].extent,
                                                 actuals[j].extent, overlap);
                if (disjoint) continue;
                if (overlap) {
                    report(call, "SAFE-PAR-DIST-001",
                           "distinct call arguments overlap the same storage range");
                } else {
                    report(call, "SAFE-PAR-DIST-002",
                           "distinct call arguments cannot be proven disjoint");
                }
            }
        }
    }
};

} // namespace

// ── check-free proof helper used by MIR lowering ──────────────────────────

static bool counted_loop_proof_shape(const ForLoop* loop,
                                     ASTNode*& index_binding,
                                     uint64_t& bound_const,
                                     bool& bound_is_const) {
    if (!loop || loop->exec_kind == ForExecKind::Sequential) return false;
    if (!loop->initializer ||
        loop->initializer->kind() != ASTNodeKind::VarInitStmt)
        return false;
    auto* init = loop->initializer->as_var_init_unsafe();
    if (init->is_const() || !init->known_type() ||
        !is_unsigned_int_type(init->known_type()))
        return false;
    uint64_t zero = 0;
    if (!init->value || !int_constant(init->value, zero) || zero != 0)
        return false;
    Value* cond = strip_single_chain(loop->conditionExpr);
    if (!cond || cond->val_kind() != ValueKind::Expression) return false;
    auto* ex = cond->as_expression_unsafe();
    if (ex->operation != Operation::LessThan ||
        !same_binding(ex->firstValue, init))
        return false;
    bool step_ok = false;
    if (loop->incrementerExpr &&
        loop->incrementerExpr->kind() == ASTNodeKind::IncDecNode) {
        auto* inc = loop->incrementerExpr->as_inc_dec_node_unsafe();
        step_ok = inc->value.increment && same_binding(inc->value.getValue(), init);
    } else if (loop->incrementerExpr &&
               loop->incrementerExpr->kind() == ASTNodeKind::AssignmentStmt) {
        auto* as = loop->incrementerExpr->as_assignment_unsafe();
        uint64_t one = 0;
        step_ok = as->assOp == Operation::Addition &&
                  same_binding(as->lhs, init) &&
                  int_constant(as->value, one) && one == 1;
    }
    if (!step_ok) return false;
    index_binding = init;
    BoundInfo bi;
    if (!classify_bound(ex->secondValue, bi)) return false;
    if (bi.kind == BoundKind::Constant) {
        bound_is_const = true;
        bound_const = bi.constant;
    } else {
        bound_is_const = false;
        bound_const = 0;
    }
    return true;
}

bool parallel_counted_access_checkfree(const ForLoop* loop, Value* base,
                                       Value* index) {
    ASTNode* idx_binding = nullptr;
    uint64_t bound = 0;
    bool bound_const = false;
    if (!counted_loop_proof_shape(loop, idx_binding, bound, bound_const))
        return false;
    if (!bound_const) return false;
    if (!same_binding(index, idx_binding)) return false;
    Value* b = strip_single_chain(base);
    ASTNode* root = linked_binding(b);
    if (!root) return false;
    if (root->kind() != ASTNodeKind::VarInitStmt &&
        root->kind() != ASTNodeKind::FunctionParam)
        return false;
    ContainerInfo ci = container_from_type(binding_type(root));
    if (!ci.valid || ci.kind != ContainerKind::Array) return false;
    if (!binding_is_mutable_lvalue(root)) return false;
    return bound <= ci.array_len;
}

void check_parallel_loops(ImplementationsIndex& impls,
                          CoreNodes& core,
                          ASTDiagnoser& diagnoser,
                          const TargetData& target,
                          std::span<ASTNode*> nodes) {
    ParallelChecker checker(impls, core, diagnoser, target, true, false);
    checker.run(nodes);
}

void check_distinct_call_sites(ImplementationsIndex& impls,
                               CoreNodes& core,
                               ASTDiagnoser& diagnoser,
                               const TargetData& target,
                               std::span<ASTNode*> nodes) {
    ParallelChecker checker(impls, core, diagnoser, target, false, true);
    checker.run(nodes);
}

} // namespace mir
