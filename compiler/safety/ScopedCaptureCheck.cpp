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
#include "ast/structures/Scope.h"
#include "ast/structures/StructDefinition.h"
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
    ASTNode* root = nullptr;
    bool mutable_access = false;
    SourceLocation location = SourceLocation(0);
    std::string name;
    uint64_t order = 0;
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

struct LocalLifetime {
    uint64_t declare_order = 0;
    uint64_t end_order = 0;
    bool ended = false;
};

struct ScopeRegion;

struct TaskState {
    ScopeRegion* owner = nullptr;
    std::unique_ptr<Participant> worker;
    ASTNode* handle = nullptr;
    SourceLocation spawn_location = SourceLocation(0);
    uint64_t spawn_order = 0;
    uint64_t join_order = 0;
    uint64_t end_order = 0;
    bool joined = false;
    bool escaped = false;
    bool unjoinable = false;
    bool may_repeat = false;
};

struct ScopeRegion {
    LambdaFunction* body = nullptr;
    SourceLocation call_location = SourceLocation(0);
    uint64_t begin_order = 0;
    uint64_t end_order = 0;
    Participant body_part;
    std::vector<std::unique_ptr<TaskState>> tasks;
    std::unordered_map<ASTNode*, LocalLifetime> body_locals;
    std::unordered_map<ASTNode*, TaskState*> handles;
    std::unordered_map<Value*, TaskState*> spawn_calls;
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
    uint64_t next_order = 1;
    unsigned control_depth = 0;
    unsigned loop_depth = 0;
    std::vector<uint64_t> loop_starts;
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

    uint64_t bump_order() {
        return ++next_order;
    }

    void push_control(bool is_loop) {
        control_depth++;
        if (is_loop) {
            loop_depth++;
            loop_starts.push_back(bump_order());
        }
    }

    void pop_control(bool is_loop) {
        if (is_loop) {
            if (!loop_starts.empty()) loop_starts.pop_back();
            if (loop_depth > 0) loop_depth--;
        }
        if (control_depth > 0) control_depth--;
    }

    TaskState* find_handle_task(ASTNode* node) {
        if (node == nullptr) return nullptr;
        for (auto it = regions.rbegin(); it != regions.rend(); ++it) {
            auto found = (*it)->handles.find(node);
            if (found != (*it)->handles.end()) return found->second;
        }
        return nullptr;
    }

    void mark_task_escaped(TaskState* task) {
        if (task == nullptr || task->joined) return;
        task->escaped = true;
    }

    void add_access(Participant* participant, ASTNode* root, bool mutable_access,
                    SourceLocation location, const std::string& name) {
        if (participant == nullptr || root == nullptr || !is_tracked_root(root)) {
            return;
        }
        uint64_t order = bump_order();
        participant->accesses.push_back(
            AccessEvent{root, mutable_access, location, name, order});
    }

    void add_loan(Participant* participant, ASTNode* root, bool mutable_access,
                  bool borrowed, SourceLocation location, const std::string& name) {
        if (participant == nullptr || root == nullptr || !is_tracked_root(root)) {
            return;
        }
        participant->loans.push_back(
            Loan{root, mutable_access, borrowed, location, name});
        uint64_t order = bump_order();
        participant->accesses.push_back(
            AccessEvent{root, mutable_access, location, name, order});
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

    static void merge_participant(Participant& dst, const Participant& src) {
        dst.accesses.insert(dst.accesses.end(), src.accesses.begin(), src.accesses.end());
    }

    static void append_participant_at(Participant& dst, const Participant& src,
                                      uint64_t order) {
        for (const AccessEvent& event : src.accesses) {
            AccessEvent stamped = event;
            stamped.order = order;
            dst.accesses.push_back(std::move(stamped));
        }
    }

    void merge_region_into(ScopeRegion& region, Participant& dst) {
        merge_participant(dst, region.body_part);
        for (auto& task : region.tasks) {
            if (task && task->worker) {
                merge_participant(dst, *task->worker);
            }
        }
    }

    void check_region(ScopeRegion& region) {
        for (auto& task_ptr : region.tasks) {
            if (!task_ptr) continue;
            TaskState& task = *task_ptr;
            task.end_order = task.joined ? task.join_order : region.end_order;
        }

        // A borrowed capture of a local declared inside the body is only safe
        // if the task is definitely joined before that local's lexical
        // lifetime ends. If the task is never joined (or unjoinable/escaped),
        // the scope destructor joins it after the body's locals are gone.
        for (auto& task_ptr : region.tasks) {
            if (!task_ptr) continue;
            TaskState& task = *task_ptr;
            Participant& worker = *task.worker;
            for (const Loan& loan : worker.loans) {
                if (!loan.borrowed || loan.root == nullptr) continue;
                auto local_it = region.body_locals.find(loan.root);
                if (local_it == region.body_locals.end()) continue;
                const LocalLifetime& local = local_it->second;
                const bool safe = task.joined && !task.escaped && !task.unjoinable &&
                                  local.ended &&
                                  task.spawn_order > local.declare_order &&
                                  task.end_order < local.end_order;
                if (safe) continue;
                const std::string name = !loan.name.empty() ? loan.name
                                                           : node_name(loan.root);
                report(loan.location, "SAFE-SCOPED-003",
                       "a scoped worker cannot retain a borrow of '" + name +
                       "', which is declared inside the scope body, past that "
                       "local's lifetime; join the task before the local leaves "
                       "scope");
            }
        }

        // A mutable captured loan inside a loop-spawned task may overlap another
        // instance of the same worker (loop iterations are conservative).
        // Worker-local variables are per-instance and are not shared loans.
        for (auto& task_ptr : region.tasks) {
            if (!task_ptr) continue;
            TaskState& task = *task_ptr;
            if (!task.may_repeat) continue;
            for (const Loan& loan : task.worker->loans) {
                if (!loan.mutable_access) continue;
                const std::string name = !loan.name.empty() ? loan.name
                                                            : node_name(loan.root);
                report(task.spawn_location, "SAFE-SCOPED-002",
                       "a mutable capture of '" + name +
                       "' from a loop-spawned scoped worker may overlap another "
                       "instance of the worker; join the task before looping or "
                       "use synchronized shared state");
                break;
            }
        }

        std::vector<std::vector<CombinedAccess>> task_combined;
        task_combined.reserve(region.tasks.size());
        for (auto& task_ptr : region.tasks) {
            if (!task_ptr) {
                task_combined.emplace_back();
            } else {
                task_combined.push_back(
                    combine_accesses(task_ptr->worker->accesses));
            }
        }

        // Worker/worker overlap: live intervals are half-open
        // [spawn_order, end_order).
        const size_t task_count = region.tasks.size();
        for (size_t i = 0; i < task_count; ++i) {
            if (!region.tasks[i]) continue;
            const TaskState& a_task = *region.tasks[i];
            for (size_t j = i + 1; j < task_count; ++j) {
                if (!region.tasks[j]) continue;
                const TaskState& b_task = *region.tasks[j];
                const bool overlap =
                    a_task.spawn_order < b_task.end_order &&
                    b_task.spawn_order < a_task.end_order;
                if (!overlap) continue;
                for (const CombinedAccess& a : task_combined[i]) {
                    if (a.root == nullptr) continue;
                    for (const CombinedAccess& b : task_combined[j]) {
                        if (a.root != b.root) continue;
                        if (!a.mutable_access && !b.mutable_access) continue;
                        const std::string name = !b.name.empty() ? b.name
                                               : (!a.name.empty() ? a.name
                                                                  : node_name(a.root));
                        report(b.location, "SAFE-SCOPED-002",
                               "a mutable capture of '" + name +
                               "' aliases another live scoped worker in the same "
                               "scope; join the earlier task before spawning the "
                               "next or use disjoint values or synchronized shared "
                               "state");
                        break;
                    }
                }
            }
        }

        // Worker/body overlap: a body access at event order o conflicts with a
        // task iff spawn_order <= o < end_order.
        for (size_t i = 0; i < task_count; ++i) {
            if (!region.tasks[i]) continue;
            const TaskState& task = *region.tasks[i];
            std::unordered_map<ASTNode*, const CombinedAccess*> by_root;
            for (const CombinedAccess& access : task_combined[i]) {
                if (access.root != nullptr) by_root[access.root] = &access;
            }
            std::unordered_set<ASTNode*> reported_roots;
            for (const AccessEvent& body_event : region.body_part.accesses) {
                if (body_event.root == nullptr) continue;
                if (body_event.order < task.spawn_order ||
                    body_event.order >= task.end_order) {
                    continue;
                }
                auto found = by_root.find(body_event.root);
                if (found == by_root.end()) continue;
                const CombinedAccess& worker_access = *found->second;
                if (!body_event.mutable_access && !worker_access.mutable_access) {
                    continue;
                }
                if (!reported_roots.insert(body_event.root).second) continue;
                const std::string name = !worker_access.name.empty()
                    ? worker_access.name
                    : (!body_event.name.empty() ? body_event.name
                                                : node_name(body_event.root));
                const std::string message =
                    body_event.mutable_access
                        ? "a scope-body access to '" + name +
                          "' overlaps a live scoped task's capture; join the task "
                          "before accessing it or use disjoint values or "
                          "synchronized shared state"
                        : "a mutable capture of '" + name +
                          "' overlaps a live scope-body access in the same scope; "
                          "join the task before accessing it or use disjoint values "
                          "or synchronized shared state";
                report(body_event.mutable_access ? body_event.location
                                                 : worker_access.location,
                       "SAFE-SCOPED-002", message);
            }
        }
    }

    struct ContextSnapshot {
        Participant* participant = nullptr;
        bool collect_locals = false;
        bool in_nested_lambda = false;
        unsigned control_depth = 0;
        unsigned loop_depth = 0;
        std::vector<uint64_t> loop_starts;
    };

    ContextSnapshot save_context() const {
        return ContextSnapshot{current_participant, collect_body_locals,
                               in_nested_lambda, control_depth, loop_depth,
                               loop_starts};
    }

    void restore_context(const ContextSnapshot& saved) {
        current_participant = saved.participant;
        collect_body_locals = saved.collect_locals;
        in_nested_lambda = saved.in_nested_lambda;
        control_depth = saved.control_depth;
        loop_depth = saved.loop_depth;
        loop_starts = saved.loop_starts;
    }

    void analyze_scope_region(LambdaFunction* body, SourceLocation call_location) {
        if (body == nullptr) return;
        ContextSnapshot saved = save_context();
        ScopeRegion region;
        region.body = body;
        region.call_location = call_location;
        region.begin_order = bump_order();
        for (FunctionParam* param : body->params) {
            if (param != nullptr) {
                region.body_locals[param] =
                    LocalLifetime{region.begin_order, 0, false};
            }
        }
        regions.push_back(&region);
        current_participant = &region.body_part;
        collect_body_locals = true;
        in_nested_lambda = false;
        control_depth = 0;
        loop_depth = 0;
        loop_starts.clear();
        VisitScope(&body->scope);
        region.end_order = bump_order();
        for (auto& entry : region.body_locals) {
            if (!entry.second.ended) {
                entry.second.end_order = region.end_order;
                entry.second.ended = true;
            }
        }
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
        control_depth = 0;
        loop_depth = 0;
        loop_starts.clear();
        VisitScope(&lambda->scope);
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
        task->may_repeat = loop_depth > 0;
        if (loop_depth > 0) {
            task->spawn_order = loop_starts.empty() ? region->begin_order
                                                    : loop_starts.front();
            task->unjoinable = true;
        } else if (control_depth > 0) {
            task->spawn_order = bump_order();
            task->unjoinable = true;
        } else {
            task->spawn_order = bump_order();
            if (!returns_task) task->unjoinable = true;
        }
        TaskState* raw = task.get();
        region->tasks.push_back(std::move(task));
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
                        if (!loan.borrowed || loan.root == nullptr) continue;
                        for (ScopeRegion* region : regions) {
                            if (region->body_locals.find(loan.root) ==
                                region->body_locals.end()) {
                                continue;
                            }
                            const std::string name = !loan.name.empty()
                                ? loan.name : node_name(loan.root);
                            report(loan.location, "SAFE-SCOPED-003",
                                   "a scoped worker cannot retain a borrow of '" +
                                   name + "', which is declared inside the scope "
                                   "body, past that local's lifetime; join the task "
                                   "before the local leaves scope");
                        }
                    }
                }
                uint64_t call_order = bump_order();
                append_participant_at(*current_participant, *worker, call_order);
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
                    uint64_t call_order = bump_order();
                    append_participant_at(*current_participant, *worker, call_order);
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
        TaskState* task = nullptr;
        bool handled_receiver = false;
        if (recv_core != nullptr && recv_core->val_kind() == ValueKind::Identifier) {
            ASTNode* linked = recv_core->as_identifier_unsafe()->linked;
            task = find_handle_task(linked);
            if (task == nullptr) {
                ASTNode* root = resolve_root(linked);
                task = find_handle_task(root);
            }
            if (task != nullptr) {
                handled_receiver = true;
            }
        } else if (recv_core != nullptr &&
                   recv_core->val_kind() == ValueKind::FunctionCall) {
            FunctionCall* recv_call = recv_core->as_func_call_unsafe();
            visit_it(recv_call);
            if (!regions.empty()) {
                ScopeRegion* region = regions.back();
                auto found = region->spawn_calls.find(recv_call);
                if (found != region->spawn_calls.end()) task = found->second;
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
        if (task != nullptr && !task->escaped && !task->unjoinable &&
            !task->joined && control_depth == 0 && loop_depth == 0 &&
            !regions.empty() && task->owner == regions.back()) {
            task->joined = true;
            task->join_order = bump_order();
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
        ASTNode* linked = id->linked;
        ASTNode* root = resolve_root(linked);
        TaskState* handle_task = find_handle_task(linked);
        if (handle_task == nullptr && root != linked) {
            handle_task = find_handle_task(root);
        }
        if (handle_task != nullptr) {
            mark_task_escaped(handle_task);
            return;
        }
        if (current_participant != nullptr) {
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

    void mark_scope_frame_end() {
        uint64_t end = 0;
        const bool active = collect_body_locals && !in_nested_lambda &&
                            !regions.empty();
        if (active) end = bump_order();
        if (!local_frames.empty()) {
            if (active) {
                ScopeRegion* region = regions.back();
                for (ASTNode* local : local_frames.back()) {
                    auto found = region->body_locals.find(local);
                    if (found != region->body_locals.end() &&
                        !found->second.ended) {
                        found->second.end_order = end;
                        found->second.ended = true;
                    }
                }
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
        uint64_t declare_order = bump_order();
        if (collect_body_locals && !in_nested_lambda && !regions.empty()) {
            ScopeRegion* region = regions.back();
            region->body_locals[init] =
                LocalLifetime{declare_order, 0, false};
            if (!local_frames.empty()) local_frames.back().push_back(init);
        }
        if (init->type) {
            visit_it(init->type);
        }
        if (init->value) {
            visit_it(init->value);
        }
        TaskState* task = spawn_result_for_value(init->value);
        if (task != nullptr && !regions.empty() &&
            task->owner == regions.back() && task->handle == nullptr) {
            task->handle = init;
            regions.back()->handles[init] = task;
        }
    }

    void VisitLambdaFunction(LambdaFunction* lambda) {
        if (lambda == nullptr) return;
        if (current_participant != nullptr) {
            for (CapturedVariable* cap : lambda->captureList) {
                if (cap == nullptr) continue;
                ASTNode* root = resolve_root(cap->linked);
                if (find_handle_task(cap->linked) != nullptr ||
                    (root != nullptr && find_handle_task(root) != nullptr)) {
                    mark_task_escaped(find_handle_task(cap->linked) != nullptr
                        ? find_handle_task(cap->linked)
                        : find_handle_task(root));
                    continue;
                }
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
        control_depth = 0;
        loop_depth = 0;
        loop_starts.clear();
        VisitScope(&lambda->scope);
        restore_context(saved);
    }

    void VisitIfStmt(IfStatement* stmt) {
        if (stmt == nullptr) return;
        push_control(false);
        visit_it(stmt->condition);
        visit_it(stmt->ifBody);
        for (auto& elif : stmt->elseIfs) {
            visit_it(elif.first);
            visit_it(elif.second);
        }
        if (stmt->elseBody.has_value()) {
            visit_it(stmt->elseBody.value());
        }
        pop_control(false);
    }

    void VisitIfValue(IfValue* value) {
        if (value == nullptr) return;
        VisitIfStmt(&value->stmt);
    }

    void VisitSwitchStmt(SwitchStatement* stmt) {
        if (stmt == nullptr) return;
        push_control(false);
        visit_it(stmt->expression);
        for (auto& thing : stmt->cases) {
            visit_it(thing.first);
        }
        for (auto& scope : stmt->scopes) {
            visit_it(scope);
        }
        pop_control(false);
    }

    void VisitSwitchValue(SwitchValue* value) {
        if (value == nullptr) return;
        VisitSwitchStmt(&value->stmt);
    }

    void VisitWhileLoopStmt(WhileLoop* loop) {
        if (loop == nullptr) return;
        push_control(true);
        visit_it(loop->condition);
        visit_it(loop->body);
        pop_control(true);
    }

    void VisitDoWhileLoopStmt(DoWhileLoop* loop) {
        if (loop == nullptr) return;
        push_control(true);
        visit_it(loop->body);
        visit_it(loop->condition);
        pop_control(true);
    }

    void VisitForLoopStmt(ForLoop* loop) {
        if (loop == nullptr) return;
        push_control(true);
        visit_it(loop->initializer);
        visit_it(loop->conditionExpr);
        visit_it(loop->incrementerExpr);
        visit_it(loop->body);
        pop_control(true);
    }

    void VisitForInLoopStmt(ForInLoop* loop) {
        if (loop == nullptr) return;
        push_control(true);
        visit_it(loop->expr);
        visit_it(loop->body);
        pop_control(true);
    }

    void VisitLoopBlock(LoopBlock* node) {
        if (node == nullptr) return;
        push_control(true);
        visit_it(node->body);
        pop_control(true);
    }

    void VisitLoopValue(LoopValue* value) {
        if (value == nullptr) return;
        VisitLoopBlock(&value->stmt);
    }

    void VisitFunctionDecl(FunctionDeclaration* decl) {
        if (decl == nullptr) return;
        if (decl->is_generated_fn()) return;
        std::vector<ScopeRegion*> saved_regions = regions;
        Participant* saved_participant = current_participant;
        bool saved_collect = collect_body_locals;
        bool saved_nested = in_nested_lambda;
        bool saved_callback = current_scoped_callback;
        unsigned saved_control = control_depth;
        unsigned saved_loop = loop_depth;
        std::vector<uint64_t> saved_loop_starts = loop_starts;
        std::vector<std::vector<ASTNode*>> saved_frames = local_frames;
        regions.clear();
        current_participant = nullptr;
        collect_body_locals = false;
        in_nested_lambda = false;
        current_scoped_callback = decl->attrs.scoped_callback;
        control_depth = 0;
        loop_depth = 0;
        loop_starts.clear();
        local_frames.clear();
        RecursiveVisitor<Analyzer>::VisitFunctionDecl(decl);
        local_frames = saved_frames;
        loop_starts = saved_loop_starts;
        loop_depth = saved_loop;
        control_depth = saved_control;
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
