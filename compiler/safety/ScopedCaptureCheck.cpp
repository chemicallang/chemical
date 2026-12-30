// Copyright (c) Chemical Language Foundation 2026.
//
// A1.14 scoped-closure capture-alias soundness check.
//
// MIR lowering erases captures into closure environments / raw pointers, and
// the intraprocedural MIR borrow checker does not know that a scoped worker's
// captured places stay borrowed until the enclosing scope exits. This AST pass
// recovers that information from LambdaFunction::captureList and models each
// scope entry as a caller-thread body plus concurrent spawned workers.
//
// Design is deliberately conservative: every spawned worker is treated as
// live until scope exit (no join-aware early release yet). The rules are:
//   SAFE-SCOPED-002  overlapping mutable/body access to the same capture root
//   SAFE-SCOPED-003  borrowed worker capture of a local declared in the body
//   SAFE-SCOPED-004  unknown/erased/indirect scoped callback provenance
//
// Disjoint locals, shared `&T` when the Send/Sync checks pass, and owned
// synchronization handles such as Arc<Mutex<T>> remain accepted.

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
#include "ast/structures/CapturedVariable.h"
#include "ast/structures/FunctionDeclaration.h"
#include "ast/structures/FunctionParam.h"
#include "ast/structures/Namespace.h"
#include "ast/structures/Scope.h"
#include "ast/structures/StructDefinition.h"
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
#include "ast/values/LambdaFunction.h"
#include "ast/values/ReferenceOfValue.h"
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

static ASTNode* root_of_place_value(Value* value, unsigned depth);

static ASTNode* resolve_root(ASTNode* node, unsigned depth = 0) {
    if (node == nullptr || depth > 16) return nullptr;
    if (node->kind() == ASTNodeKind::CapturedVariable) {
        auto* cap = node->as_captured_var_unsafe();
        // A by-reference capture aliases the outer place. An owned by-value
        // capture is a distinct closure field; accesses to it do not alias the
        // enclosing variable, so it has no outer place root.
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
        if (!aliases_outer) return nullptr;
        ASTNode* linked = cap->linked;
        if (linked == nullptr) return nullptr;
        return resolve_root(linked, depth + 1);
    }
    if (node->kind() == ASTNodeKind::UnresolvedDecl) return nullptr;
    if (node->kind() == ASTNodeKind::VarInitStmt) {
        auto* init = node->as_var_init_unsafe();
        BaseType* type = init->known_type();
        if (type != nullptr) {
            BaseType* canonical = type->canonical();
            if (canonical != nullptr &&
                (canonical->kind() == BaseTypeKind::Reference ||
                 canonical->kind() == BaseTypeKind::Pointer)) {
                ASTNode* alias = root_of_place_value(init->value, depth + 1);
                if (alias != nullptr && alias != node) {
                    ASTNode* resolved = resolve_root(alias, depth + 1);
                    if (resolved != nullptr) return resolved;
                }
            }
        }
        return node;
    }
    return node;
}

static ASTNode* root_of_place_value(Value* value, unsigned depth) {
    if (value == nullptr || depth > 16) return nullptr;
    value = unwrap_direct_value(value);
    if (value == nullptr) return nullptr;
    switch (value->val_kind()) {
        case ValueKind::Identifier: {
            auto* id = value->as_identifier_unsafe();
            return resolve_root(id->linked, depth + 1);
        }
        case ValueKind::DereferenceValue:
            return root_of_place_value(
                value->as_dereference_value_unsafe()->getValue(), depth + 1);
        case ValueKind::ReferenceOfValue:
            return root_of_place_value(
                value->as_reference_of_value_unsafe()->value, depth + 1);
        case ValueKind::AddrOfValue:
            return root_of_place_value(
                value->as_addr_of_value_unsafe()->value, depth + 1);
        case ValueKind::AccessChain: {
            auto* chain = value->as_access_chain_unsafe();
            if (chain->values.empty()) return nullptr;
            return root_of_place_value(chain->values[0], depth + 1);
        }
        case ValueKind::IndexOperator:
            return root_of_place_value(
                value->as_index_op_unsafe()->parent_val, depth + 1);
        default:
            return nullptr;
    }
}

static ASTNode* root_of_place_value(Value* value) {
    return root_of_place_value(value, 0);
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

enum class ScopedCallKind : uint8_t {
    None,
    ScopeEntry,
    Spawn,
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
            info.closure_arg = 0;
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
    ASTNode* root = nullptr;
    bool mutable_access = false;
    SourceLocation location = SourceLocation(0);
    std::string name;
};

struct Loan {
    ASTNode* root = nullptr;
    bool mutable_access = false;
    bool borrowed = false;
    SourceLocation location = SourceLocation(0);
    std::string name;
};

struct Participant {
    std::vector<AccessEvent> accesses;
    std::vector<Loan> loans;
};

struct ScopeRegion {
    LambdaFunction* body = nullptr;
    SourceLocation call_location = SourceLocation(0);
    Participant body_part;
    std::vector<std::unique_ptr<Participant>> workers;
    std::unordered_set<ASTNode*> body_locals;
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


    void add_access(Participant* participant, ASTNode* root, bool mutable_access,
                    SourceLocation location, const std::string& name) {
        if (participant == nullptr || root == nullptr || !is_tracked_root(root)) {
            return;
        }
        participant->accesses.push_back(
            AccessEvent{root, mutable_access, location, name});
    }

    void add_loan(Participant* participant, ASTNode* root, bool mutable_access,
                  bool borrowed, SourceLocation location, const std::string& name) {
        if (participant == nullptr || root == nullptr || !is_tracked_root(root)) {
            return;
        }
        participant->loans.push_back(
            Loan{root, mutable_access, borrowed, location, name});
        participant->accesses.push_back(
            AccessEvent{root, mutable_access, location, name});
    }

    void record_place_access(Value* value, bool force_mutable,
                             SourceLocation fallback_location) {
        ASTNode* root = root_of_place_value(value);
        if (root == nullptr) return;
        bool mutable_access = force_mutable;
        if (!mutable_access) {
            BaseType* type = value ? value->getType() : nullptr;
            mutable_access = is_mutable_reference_type(type);
        }
        std::string name = node_name(root);
        if (name.empty() && value != nullptr && value->val_kind() == ValueKind::Identifier) {
            const auto raw = value->as_identifier_unsafe()->value;
            name.assign(raw.data(), raw.size());
        }
        add_access(current_participant, root, mutable_access,
                   value ? value->encoded_location() : fallback_location, name);
    }

    struct CombinedAccess {
        ASTNode* root;
        bool mutable_access;
        SourceLocation location;
        std::string name;
    };

    static std::vector<CombinedAccess> combine_accesses(
            const std::vector<AccessEvent>& events) {
        std::vector<CombinedAccess> out;
        std::unordered_map<ASTNode*, size_t> index;
        for (const auto& event : events) {
            if (event.root == nullptr) continue;
            auto found = index.find(event.root);
            if (found == index.end()) {
                index[event.root] = out.size();
                out.push_back(CombinedAccess{
                    event.root, event.mutable_access, event.location, event.name});
            } else {
                out[found->second].mutable_access =
                    out[found->second].mutable_access || event.mutable_access;
            }
        }
        return out;
    }

    void check_internal_loans(Participant& worker) {
        for (size_t i = 0; i < worker.loans.size(); ++i) {
            for (size_t j = i + 1; j < worker.loans.size(); ++j) {
                const Loan& a = worker.loans[i];
                const Loan& b = worker.loans[j];
                if (a.root == nullptr || b.root == nullptr || a.root != b.root) {
                    continue;
                }
                if (!a.mutable_access && !b.mutable_access) continue;
                const std::string name = !b.name.empty() ? b.name
                                       : (!a.name.empty() ? a.name : node_name(a.root));
                report(b.location, "SAFE-SCOPED-002",
                       "a mutable capture of '" + name +
                       "' aliases another access in the same locked scope; "
                       "use disjoint values or synchronized shared state");
                return;
            }
        }
    }

    void check_region(ScopeRegion& region) {
        // A borrowed capture of a local declared inside the body dangles: the
        // body's frame is destroyed before the scope's destructor joins workers.
        for (auto& worker_ptr : region.workers) {
            Participant& worker = *worker_ptr;
            for (const Loan& loan : worker.loans) {
                if (!loan.borrowed || loan.root == nullptr) continue;
                if (region.body_locals.find(loan.root) == region.body_locals.end()) {
                    continue;
                }
                const std::string name = !loan.name.empty() ? loan.name
                                                           : node_name(loan.root);
                report(loan.location, "SAFE-SCOPED-003",
                       "a scoped worker cannot borrow '" + name +
                       "', which is declared inside the scope body; the body's "
                       "locals are destroyed before the scope joins its workers");
            }
        }

        std::vector<Participant*> participants;
        participants.push_back(&region.body_part);
        for (auto& worker : region.workers) participants.push_back(worker.get());
        std::vector<std::vector<CombinedAccess>> combined;
        combined.reserve(participants.size());
        for (Participant* participant : participants) {
            combined.push_back(combine_accesses(participant->accesses));
        }
        for (size_t i = 0; i < combined.size(); ++i) {
            for (size_t j = i + 1; j < combined.size(); ++j) {
                for (const CombinedAccess& a : combined[i]) {
                    for (const CombinedAccess& b : combined[j]) {
                        if (a.root == nullptr || a.root != b.root) continue;
                        if (!a.mutable_access && !b.mutable_access) continue;
                        const std::string name = !b.name.empty() ? b.name
                                               : (!a.name.empty() ? a.name
                                                                  : node_name(a.root));
                        report(b.location, "SAFE-SCOPED-002",
                               "a mutable capture of '" + name +
                               "' aliases another worker or scope-body access in "
                               "the same scope; use disjoint values or synchronized "
                               "shared state");
                        break;
                    }
                }
            }
        }
    }

    static void merge_participant(Participant& dst, const Participant& src) {
        dst.accesses.insert(dst.accesses.end(), src.accesses.begin(), src.accesses.end());
    }

    void merge_region_into(ScopeRegion& region, Participant& dst) {
        merge_participant(dst, region.body_part);
        for (auto& worker : region.workers) merge_participant(dst, *worker);
    }

    struct ContextSnapshot {
        Participant* participant = nullptr;
        bool collect_locals = false;
        bool in_nested_lambda = false;
    };

    ContextSnapshot save_context() const {
        return ContextSnapshot{current_participant, collect_body_locals, in_nested_lambda};
    }

    void restore_context(const ContextSnapshot& saved) {
        current_participant = saved.participant;
        collect_body_locals = saved.collect_locals;
        in_nested_lambda = saved.in_nested_lambda;
    }

    void analyze_scope_region(LambdaFunction* body, SourceLocation call_location) {
        if (body == nullptr) return;
        ContextSnapshot saved = save_context();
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
        RecursiveVisitor<Analyzer>::VisitScope(&body->scope);
        regions.pop_back();
        restore_context(saved);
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
            ASTNode* root = resolve_root(raw_linked);
            if (root == nullptr || !is_tracked_root(root)) {
                report(loc, "SAFE-SCOPED-004",
                       "cannot prove the capture provenance of this scoped callback; "
                       "pass a directly written lambda (erased/indirect callbacks are "
                       "rejected conservatively)");
                has_unknown = true;
                continue;
            }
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
            add_loan(worker.get(), root, mutable_access, borrowed, loc, cap_name);
        }

        if (value_arg != nullptr && value_mode != ValueArgMode::None) {
            ASTNode* value_root = root_of_place_value(value_arg);
            SourceLocation loc = value_arg->encoded_location();
            if (value_root == nullptr || !is_tracked_root(value_root)) {
                report(loc, "SAFE-SCOPED-004",
                       "cannot prove the capture provenance of this scoped helper "
                       "argument; pass a direct place expression so the aliased root "
                       "is known");
                has_unknown = true;
            } else {
                std::string name = node_name(value_root);
                add_loan(worker.get(), value_root,
                         value_mode == ValueArgMode::Mutable, true, loc, name);
            }
        }

        check_internal_loans(*worker);

        ContextSnapshot saved = save_context();
        current_participant = worker.get();
        collect_body_locals = false;
        in_nested_lambda = false;
        if (lambda->scope.nodes.empty()) {
            // no body statements
        }
        RecursiveVisitor<Analyzer>::VisitScope(&lambda->scope);
        restore_context(saved);
        return worker;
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
            ASTNode* value_root = root_of_place_value(value_arg);
            if (value_root == nullptr || !is_tracked_root(value_root)) {
                report(value_arg->encoded_location(), "SAFE-SCOPED-004",
                       "cannot prove the capture provenance of this scoped helper "
                       "argument; pass a direct place expression so the aliased root "
                       "is known");
                had_unknown = true;
            } else {
                std::string name = node_name(value_root);
                add_loan(worker.get(), value_root,
                         info.value_mode == ValueArgMode::Mutable, true,
                         value_arg->encoded_location(), name);
            }
            check_internal_loans(*worker);
        } else {
            worker = std::make_unique<Participant>();
        }

        ContextSnapshot saved = save_context();
        if (info.deferred) {
            if (regions.empty()) {
                report(closure_arg ? closure_arg->encoded_location()
                                   : call->encoded_location(),
                       "SAFE-SCOPED-004",
                       "a deferred scoped worker spawn must be inside a statically "
                       "modeled scope body; inline the spawn inside "
                       "std::concurrency.scope/scoped_run_closure");
            } else {
                regions.back()->workers.push_back(std::move(worker));
            }
        } else {
            // The single-call form joins before returning. It overlaps any
            // enclosing scope's persistent workers, so merge its accesses into
            // the current thread participant for those regions.
            if (current_participant != nullptr) {
                if (!regions.empty() && current_participant != &regions.back()->body_part) {
                    for (const Loan& loan : worker->loans) {
                        if (!loan.borrowed || loan.root == nullptr) continue;
                        for (ScopeRegion* region : regions) {
                            if (region->body_locals.find(loan.root) ==
                                region->body_locals.end()) {
                                continue;
                            }
                            const std::string name = !loan.name.empty()
                                ? loan.name : node_name(loan.root);
                            report(loan.location, "SAFE-SCOPED-003",
                                   "a scoped worker cannot borrow '" + name +
                                   "', which is declared inside the scope body; the "
                                   "body's locals are destroyed before the scope joins "
                                   "its workers");
                        }
                    }
                }
                merge_participant(*current_participant, *worker);
            }
        }

        visit_it(call->parent_val);
        for (size_t i = 0; i < call->values.size(); ++i) {
            if (i == info.closure_arg) continue;
            if (info.value_arg != 0 && i == info.value_arg) continue;
            visit_it(call->values[i]);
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
                        regions.back()->workers.push_back(std::move(worker));
                    }
                } else if (current_participant != nullptr) {
                    merge_participant(*current_participant, *worker);
                }
            }
        }
        visit_it(call->parent_val);
        for (size_t i = 0; i < call->values.size(); ++i) {
            if (!processed[i]) visit_it(call->values[i]);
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
        if (info.callee != nullptr &&
            (info.callee->attrs.scoped_callback ||
             function_has_scoped_marker_param(info.callee))) {
            handle_scoped_callback_helper(call, info.callee);
            return;
        }
        RecursiveVisitor<Analyzer>::VisitFunctionCall(call);
    }

    void VisitVariableIdentifier(VariableIdentifier* id) {
        if (id != nullptr && current_participant != nullptr) {
            ASTNode* root = resolve_root(id->linked);
            if (root != nullptr && is_tracked_root(root)) {
                bool mutable_access = is_mutable_reference_type(id->getType());
                std::string name = node_name(root);
                if (name.empty()) name.assign(id->value.data(), id->value.size());
                add_access(current_participant, root, mutable_access,
                           id->encoded_location(), name);
            }
        }
    }

    void VisitAssignmentStmt(AssignStatement* assign) {
        if (assign != nullptr && assign->lhs != nullptr) {
            record_place_access(assign->lhs, true, assign->encoded_location());
        }
        RecursiveVisitor<Analyzer>::VisitAssignmentStmt(assign);
    }

    void VisitIncDecNode(IncDecNode* node) {
        if (node != nullptr) {
            record_place_access(node->value.getValue(), true,
                                node->encoded_location());
        }
        RecursiveVisitor<Analyzer>::VisitIncDecNode(node);
    }

    void VisitIncDecValue(IncDecValue* value) {
        if (value != nullptr) {
            record_place_access(value->getValue(), true,
                                value->encoded_location());
        }
        RecursiveVisitor<Analyzer>::VisitIncDecValue(value);
    }

    void VisitReferenceOfValue(ReferenceOfValue* value) {
        if (value != nullptr) {
            record_place_access(value->value, value->is_mutable,
                                value->encoded_location());
        }
        RecursiveVisitor<Analyzer>::VisitReferenceOfValue(value);
    }

    void VisitAddrOfValue(AddrOfValue* value) {
        if (value != nullptr) {
            record_place_access(value->value, value->is_mutable,
                                value->encoded_location());
        }
        RecursiveVisitor<Analyzer>::VisitAddrOfValue(value);
    }

    void VisitVarInitStmt(VarInitStatement* init) {
        if (init != nullptr && collect_body_locals && !in_nested_lambda &&
            !regions.empty()) {
            regions.back()->body_locals.insert(init);
        }
        RecursiveVisitor<Analyzer>::VisitVarInitStmt(init);
    }

    void VisitLambdaFunction(LambdaFunction* lambda) {
        if (lambda == nullptr) return;
        if (current_participant != nullptr) {
            for (CapturedVariable* cap : lambda->captureList) {
                if (cap == nullptr) continue;
                ASTNode* root = resolve_root(cap->linked);
                if (root == nullptr || !is_tracked_root(root)) continue;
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
                add_access(current_participant, root, mutable_access,
                           cap->encoded_location(), cap_name);
            }
        }
        ContextSnapshot saved = save_context();
        collect_body_locals = false;
        in_nested_lambda = true;
        RecursiveVisitor<Analyzer>::VisitScope(&lambda->scope);
        restore_context(saved);
    }

    void VisitFunctionDecl(FunctionDeclaration* decl) {
        if (decl == nullptr) return;
        if (decl->is_generated_fn()) return;
        std::vector<ScopeRegion*> saved_regions = regions;
        Participant* saved_participant = current_participant;
        bool saved_collect = collect_body_locals;
        bool saved_nested = in_nested_lambda;
        bool saved_callback = current_scoped_callback;
        regions.clear();
        current_participant = nullptr;
        collect_body_locals = false;
        in_nested_lambda = false;
        current_scoped_callback = decl->attrs.scoped_callback;
        RecursiveVisitor<Analyzer>::VisitFunctionDecl(decl);
        current_scoped_callback = saved_callback;
        in_nested_lambda = saved_nested;
        collect_body_locals = saved_collect;
        current_participant = saved_participant;
        regions = saved_regions;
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
