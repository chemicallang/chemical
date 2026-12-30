
#include "TypeVerify.h"
#include "TypeVerifyAPI.h"
#include <algorithm>
#include <unordered_set>
#include "ast/values/FunctionCall.h"
#include "ast/values/IntNumValue.h"
#include "ast/types/ArrayType.h"
#include "ast/structures/FunctionDeclaration.h"
#include "ast/values/ArrayValue.h"
#include "ast/values/StructValue.h"
#include "ast/structures/Namespace.h"
#include "ast/structures/StructDefinition.h"
#include "ast/structures/ImplDefinition.h"
#include "ast/structures/InterfaceDefinition.h"
#include "ast/structures/MembersContainer.h"
#include "ast/structures/StructMember.h"
#include "ast/structures/GenericTypeParameter.h"
#include "ast/base/InterfaceBits.h"
#include "ast/utils/ASTUtils.h"
#include "compiler/symres/ImplementationsIndex.h"
#include "compiler/symres/SymbolResolver.h"
#include "compiler/symres/CoreNodes.h"
#include "compiler/safety/AutoTraits.h"
#include "compiler/lab/TargetData.h"
#include "core/source/LocationManager.h"
#include "ast/values/IndexOperator.h"
#include "ast/structures/WhereClause.h"
#include "ast/structures/GenericStructDecl.h"
#include "ast/structures/GenericFuncDecl.h"
#include "ast/structures/GenericImplDecl.h"
#include "ast/types/GenericType.h"
#include "ast/values/VariableIdentifier.h"
#include "ast/values/AccessChain.h"
#include "ast/values/AddrOfValue.h"
#include "ast/values/ReferenceOfValue.h"
#include "ast/values/UnsafeValue.h"
#include "ast/values/ZeroedValue.h"
#include "ast/values/DynamicValue.h"
#include "ast/types/DynamicType.h"
#include "ast/structures/EnumDeclaration.h"
#include "ast/structures/EnumMember.h"
#include "ast/values/AwaitExpression.h"
#include "ast/values/MultipleValue.h"
#include "ast/statements/VarInit.h"
#include "ast/statements/ValueWrapperNode.h"
#include "ast/statements/AccessChainNode.h"
#include "ast/structures/VariantDefinition.h"
#include "ast/statements/Assignment.h"
#include "ast/structures/Scope.h"
#include "ast/structures/BlockScope.h"
#include "ast/structures/If.h"
#include "ast/structures/WhileLoop.h"
#include "ast/structures/ForLoop.h"
#include "ast/structures/DoWhileLoop.h"
#include "ast/structures/UnsafeBlock.h"
#include "ast/statements/SwitchStatement.h"
#include "ast/base/BaseType.h"
#include "ast/types/FunctionType.h"
#include "ast/types/CapturingFunctionType.h"
#include "ast/values/LambdaFunction.h"
#include "ast/structures/CapturedVariable.h"

// -------- Definite Assignment helpers --------

static bool captures_function_local_storage(Value* value);
static bool captures_function_local_storage(
        Value* value, const std::unordered_set<VarInitStatement*>& tainted);
static bool moves_noncopy_capture(Value* value, LambdaFunction* lambda);
static bool allow_capture_move(Value* value, LambdaFunction* lambda);

bool TypeVerifier::da_type_has_destructor(VarInitStatement* v) {
    auto* t = v->known_type();
    if(!t) return false;
    t = t->canonical();
    return t->get_destructor() != nullptr;
}

// The top-level variable an access names, or null.
//
// The flow-sensitive local analysis lives in MIR (`MIRMoveCheck`); a module-scope
// declaration has no flow to analyse, so the rule is the declaration itself.
// `is_top_level()` is the AST's own answer for "inside a file or a namespace", so
// there is no parent walk here to keep in step with it.
VarInitStatement* TypeVerifier::da_root_module_var(Value* v) {
    if(!v) return nullptr;
    switch(v->val_kind()) {
        case ValueKind::Identifier: {
            auto* id = static_cast<VariableIdentifier*>(v);
            auto* linked = id->linked;
            if(linked && linked->kind() == ASTNodeKind::VarInitStmt) {
                auto* var = static_cast<VarInitStatement*>(linked);
                if(var->is_top_level()) return var;
            }
            return nullptr;
        }
        case ValueKind::AccessChain: {
            auto* chain = static_cast<AccessChain*>(v);
            if(!chain->values.empty()) return da_root_module_var(chain->values[0]);
            return nullptr;
        }
        default:
            return nullptr;
    }
}

void TypeVerifier::da_report_uninit(VarInitStatement* v, const char* action, SourceLocation loc) {
    std::string msg = "use of uninitialized variable '";
    msg.append(v->located_id.data(), v->located_id.size());
    msg += "' before it is initialized (";
    msg += action;
    msg += ")";
    diagnoser.error(loc).with_code("SAFE-INIT-001") << msg;
}

static GenericTypeParameter* get_generic_param(BaseType* type) {
    if(type->kind() == BaseTypeKind::Linked) {
        auto linked = type->as_linked_type_unsafe()->linked;
        if(linked && linked->kind() == ASTNodeKind::GenericTypeParam) {
            return linked->as_generic_type_param_unsafe();
        }
    }
    return nullptr;
}

void verify_container_inherited(TypeVerifier& verifier, MembersContainer* container) {
    auto& inherited = container->inherited;
    if (!inherited.empty()) {
        auto& diagnoser = verifier.diagnoser;
        // first type can be a struct or interface (shouldn't be variant)
        auto& first_node_type = inherited.front().type;
        const auto first_node = first_node_type->get_direct_linked_canonical_node();
        if (first_node == nullptr || (first_node->kind() != ASTNodeKind::StructDecl && first_node->kind() != ASTNodeKind::GenericStructDecl)) {
            diagnoser.error(first_node_type.encoded_location()) << "the type in inheritance list must be a struct";
        }
        if (inherited.size() > 1) {
            // all other types must be interfaces or empty struct types
            auto start = inherited.data() + 1;
            const auto end = inherited.data() + inherited.size();
            while (start != end) {
                const auto node = start->type->get_direct_linked_canonical_node();
                if (node == nullptr) {
                    diagnoser.error(start->type.encoded_location()) << "the type in inheritance list must be a struct";
                } else if (node->kind() == ASTNodeKind::StructDecl) {
                    // check if struct is empty, if empty, we allow it, otherwise error out
                    const auto structDecl = node->as_struct_def_unsafe();
                    if (!structDecl->is_sizeof_zero) {
                        diagnoser.error(start->type.encoded_location()) << "struct type is not empty (contains variables) being inherited (not in the first position) in inheritance list";
                    }
                } else if (node->kind() == ASTNodeKind::GenericStructDecl) {
                    // check if struct is empty, if empty, we allow it, otherwise error out
                    const auto structDecl = node->as_gen_struct_def_unsafe();
                    if (!structDecl->master_impl->is_sizeof_zero) {
                        diagnoser.error(start->type.encoded_location()) << "struct type is not empty (contains variables) being inherited (not in the first position) in inheritance list";
                    }
                } else {
                    diagnoser.error(start->type.encoded_location()) << "the type in inheritance list must be a struct";
                }
                start++;
            }
        }
    }
}

inline static bool is_mutable_ref_type(BaseType* type) {
    switch(type->kind()) {
        case BaseTypeKind::Reference:
            return type->as_reference_type_unsafe()->is_mutable;
        default:
            return false;
    }
}

void verify_mutation(TypeVerifier& verifier, Value* lhs) {
    // get the first value in chain, check if its a struct member
    // if it is, assignment to struct member requires mutable self reference
    const auto lhs_chain = lhs->as_chain_value();
    if(lhs_chain) {
        const auto first_chain_val = get_first_chain_id(lhs_chain);
        if (first_chain_val) {
            const auto linked = first_chain_val->linked;
            if(linked->kind() == ASTNodeKind::StructMember) {
                // check current function has a mutable self reference
                const auto curr_func = verifier.current_func_type;
                const auto decl = curr_func->as_function();
                if(decl && !decl->is_constructor_fn()) {
                    const auto self_param = decl->get_self_param();
                    if(self_param == nullptr || !is_mutable_ref_type(self_param->type)) {
                        verifier.diagnoser.error("mutating a struct member requires a mutable self reference", lhs);
                    }
                }
            }
        }
    }
}

/**
 * Returns the container that `type` stores *by value*, so that it is part of the composing
 * type's layout. Returns nullptr for anything that stores the value indirectly (pointers,
 * arrays, references), which is what makes `struct Node { var next : *Node }` legal.
 */
static MembersContainer* composed_container_of(BaseType* type) {
    if(type == nullptr) return nullptr;
    const auto linked = type->get_direct_linked_node();
    if(linked == nullptr) return nullptr;
    switch(linked->kind()) {
        case ASTNodeKind::StructDecl:
        case ASTNodeKind::UnionDecl:
        case ASTNodeKind::VariantDecl:
            return linked->as_members_container_unsafe();
        // a generic container composes whatever its instantiation would, so the master
        // implementation (whose members are the generic parameters) is the value we can inspect
        case ASTNodeKind::GenericStructDecl:
            return linked->as_gen_struct_def_unsafe()->master_impl;
        case ASTNodeKind::GenericUnionDecl:
            return linked->as_gen_union_decl_unsafe()->master_impl;
        case ASTNodeKind::GenericVariantDecl:
            return linked->as_gen_variant_decl_unsafe()->master_impl;
        default:
            return nullptr;
    }
}

/**
 * Pushes the containers composed by the value members of `def` into `out`. A variant's
 * members carry their payload types, a plain container's members are their own type.
 */
static void push_composed_containers(VariablesContainerBase* def, std::vector<MembersContainer*>& out) {
    for(const auto var : def->variables()) {
        if(var->kind() == ASTNodeKind::VariantMember) {
            for(auto& value : var->as_variant_member_unsafe()->values) {
                const auto composed = composed_container_of(value.second->type);
                if(composed != nullptr) out.push_back(composed);
            }
        } else {
            const auto composed = composed_container_of(var->known_type());
            if(composed != nullptr) out.push_back(composed);
        }
    }
}

/**
 * A struct, union or variant must never compose itself by value — directly
 * (`struct A { var a : A }`) or through a cycle (`struct A { var b : B }` together with
 * `struct B { var a : A }`) — because such a type would need infinite storage. It also used
 * to make every pass that walks members (the C translation's early declaration, layout
 * calculation) recurse until the stack overflowed.
 */
void verify_container_composition(TypeVerifier& verifier, MembersContainer* container) {
    std::vector<MembersContainer*> pending;
    std::vector<MembersContainer*> composed;
    std::unordered_set<MembersContainer*> visited;
    push_composed_containers(container, pending);
    while(!pending.empty()) {
        const auto current = pending.back();
        pending.pop_back();
        if(current == container) {
            verifier.diagnoser.error(container->encoded_location()) << "recursion in composition is not allowed";
            return;
        }
        if(!visited.insert(current).second) continue;
        composed.clear();
        push_composed_containers(current, composed);
        for(const auto sub : composed) pending.push_back(sub);
    }
}

void verify_container_field_types(TypeVerifier& verifier, MembersContainer* container) {
    for(const auto var : container->variables()) {
        if(var == nullptr) continue;
        const auto type = var->known_type();
        if(type == nullptr) continue;
        if(type->canonical()->kind() == BaseTypeKind::Void) {
            verifier.diagnoser.error(var) << "a container member cannot have type void";
        }
    }
}

/**
 * A fixed-array element may be moved by index when the array is a mutable
 * owned local (including an async-frame local). A constant index clears a
 * scalar/element flag; a dynamic index reaches the MIR lowerer, which accepts
 * it only where the owning element flag block/template can be selected at
 * runtime. Borrowed/slice views, globals, const bindings, and parameters remain
 * hard rejections because they cannot update the owning drop metadata.
 */
static bool owned_array_element_move(Value* index_value) {
    auto* index = index_value != nullptr &&
                          index_value->val_kind() == ValueKind::IndexOperator
                      ? index_value->as_index_op_unsafe()
                      : nullptr;
    if (index == nullptr || index->idx == nullptr ||
        index->parent_val == nullptr) {
        return false;
    }
    Value* base = index->parent_val;
    for (int guard = 0; guard < 4 && base; ++guard) {
        if (base->val_kind() == ValueKind::UnsafeValue) {
            base = static_cast<UnsafeValue*>(base)->getValue();
            continue;
        }
        if (base->val_kind() == ValueKind::AccessChain &&
            base->as_access_chain_unsafe()->values.size() == 1) {
            base = base->as_access_chain_unsafe()->values[0];
            continue;
        }
        break;
    }
    if (base == nullptr) return false;
    BaseType* base_type = base->getType();
    BaseType* canonical = base_type ? base_type->canonical() : nullptr;
    if (canonical == nullptr || canonical->kind() != BaseTypeKind::Array ||
        !canonical->as_array_type_unsafe()->has_array_size()) {
        return false;
    }
    Value* root = base;
    if (root->val_kind() == ValueKind::AccessChain) {
        root = root->as_access_chain_unsafe()->values[0];
        for (int guard = 0; guard < 4 && root; ++guard) {
            if (root->val_kind() == ValueKind::UnsafeValue) {
                root = static_cast<UnsafeValue*>(root)->getValue();
                continue;
            }
            if (root->val_kind() == ValueKind::AccessChain &&
                root->as_access_chain_unsafe()->values.size() == 1) {
                root = root->as_access_chain_unsafe()->values[0];
                continue;
            }
            break;
        }
    }
    if (root == nullptr) return false;
    // A constant index prefix (`arr[0][i]`) is still rooted in the owned array;
    // only the final runtime index needs the runtime flag selector.
    for (int guard = 0; guard < 8 && root; ++guard) {
        if (root->val_kind() == ValueKind::UnsafeValue) {
            root = static_cast<UnsafeValue*>(root)->getValue();
            continue;
        }
        if (root->val_kind() == ValueKind::AccessChain &&
            root->as_access_chain_unsafe()->values.size() == 1) {
            root = root->as_access_chain_unsafe()->values[0];
            continue;
        }
        if (root->val_kind() == ValueKind::IndexOperator) {
            auto* prefix = root->as_index_op_unsafe();
            if (prefix->idx == nullptr) return false;
            // A runtime prefix is resolved by the two-dimensional selector
            // (including a constant final index such as `arr[i][0]`).
            root = prefix->parent_val;
            continue;
        }
        break;
    }
    if (root == nullptr) return false;
    BaseType* root_type = root->getType();
    BaseType* root_canonical = root_type ? root_type->canonical() : nullptr;
    if (root_canonical == nullptr ||
        root_canonical->kind() == BaseTypeKind::Reference ||
        root_canonical->kind() == BaseTypeKind::Pointer) {
        return false;
    }
    if (root->val_kind() != ValueKind::Identifier) {
        // Temporary expression roots are materialized by the MIR lowerer and
        // registered as block-scope destructibles so their element/field flags
        // can be cleared. Pointer/reference roots were rejected above.
        return root->val_kind() == ValueKind::FunctionCall ||
               root->val_kind() == ValueKind::StructValue ||
               root->val_kind() == ValueKind::ArrayValue;
    }
    auto* id = root->as_identifier_unsafe();
    ASTNode* linked = id->linked;
    if (linked == nullptr) return false;
    // Array parameters are passed as a pointer to the caller's storage, so a
    // move would leave the caller's drop metadata armed. Only an owned local
    // (including an async-frame local) can transfer an element.
    if (linked->kind() == ASTNodeKind::VarInitStmt) {
        auto* init = linked->as_var_init_unsafe();
        return !init->is_const() && !init->is_top_level();
    }
    return false;
}

void TypeVerifier::check_index_move(Value* value) {
    if (!value) return;
    Value* t = value;
    for (int guard = 0; guard < 4 && t; ++guard) {
        if (t->val_kind() == ValueKind::UnsafeValue) {
            t = static_cast<UnsafeValue*>(t)->getValue();
            continue;
        }
        if (t->val_kind() == ValueKind::AccessChain &&
            t->as_access_chain_unsafe()->values.size() == 1) {
            t = t->as_access_chain_unsafe()->values[0];
            continue;
        }
        break;
    }
    Value* index = nullptr;
    if (t && t->val_kind() == ValueKind::IndexOperator) {
        index = t;
    } else if (t && t->val_kind() == ValueKind::AccessChain &&
               !t->as_access_chain_unsafe()->values.empty() &&
               t->as_access_chain_unsafe()->values.back()->val_kind() ==
                   ValueKind::IndexOperator) {
        index = t->as_access_chain_unsafe()->values.back();
    }
    if (!index) return;
    BaseType* et = index->getType();
    BaseType* c = et ? et->canonical() : nullptr;
    if (!c || !c->requires_destructor()) return;
    if (owned_array_element_move(index)) return;
    diagnoser.error(value).with_code("SAFE-MOVE-001")
        << "cannot move an element out of an array by index; only a constant "
           "index into an owned fixed-size array can be moved (use a Copy/Clone "
           "value or std::mem::replace otherwise)";
}

void TypeVerifier::VisitStructDecl(StructDefinition* def) {
    if (def != nullptr && def->is_transparent()) {
        if (!def->inherited.empty()) {
            diagnoser.error(def).with_code("SAFE-REPR-001")
                << "@repr(\"transparent\") structs cannot inherit bases";
        }
        if (def->variables().size() != 1) {
            diagnoser.error(def).with_code("SAFE-REPR-001")
                << "@repr(\"transparent\") requires exactly one field";
        }
    }
    const auto before = lifetime_scope.size();
    for(const auto lifetime : def->lifetime_params) lifetime_scope.push_back(lifetime);
    RecursiveVisitor::VisitStructDecl(def);
    lifetime_scope.resize(before);
    verify_container_inherited(*this, def);
    verify_container_composition(*this, def);
    verify_container_field_types(*this, def);
}

void TypeVerifier::VisitUnionDecl(UnionDef* def) {
    RecursiveVisitor::VisitUnionDecl(def);
    verify_container_inherited(*this, def);
    verify_container_composition(*this, def);
    verify_container_field_types(*this, def);
}

void TypeVerifier::VisitVariantDecl(VariantDefinition* def) {
    RecursiveVisitor::VisitVariantDecl(def);
    verify_container_inherited(*this, def);
    verify_container_composition(*this, def);
    verify_container_field_types(*this, def);
}

void TypeVerifier::VisitInterfaceDecl(InterfaceDefinition* interface) {
    RecursiveVisitor::VisitInterfaceDecl(interface);
    // ensure that every inherited type after the first inherited type is an interface
    // this makes the inheritance list predictable
    // if this is an interface decl, every inherited type must be an interface
    for(auto& inherits : interface->inherited) {
        const auto node = inherits.type->get_direct_linked_canonical_node();
        if (node == nullptr || (node->kind() != ASTNodeKind::InterfaceDecl && node->kind() != ASTNodeKind::GenericInterfaceDecl)) {
            diagnoser.error(inherits.type.encoded_location()) << "interfaces can only inherit interfaces";
        }
    }
}

static FunctionType* get_function_type_for_safety(BaseType* type) {
    if (type == nullptr) return nullptr;
    auto* canonical = type->canonical();
    if (canonical == nullptr) return nullptr;
    switch (canonical->kind()) {
        case BaseTypeKind::Function:
            return canonical->as_function_type();
        case BaseTypeKind::CapturingFunction:
            return canonical->as_capturing_func_type_unsafe()->get_func_type();
        default:
            return nullptr;
    }
}

static bool lifetime_name_is_static(chem::string_view name) {
    return name == "static" || name == "'static";
}

/** Does a `'static` target contain a lifetime argument the source cannot meet? */
static bool static_lifetime_mismatch(BaseType* target, BaseType* source) {
    if (target == nullptr || source == nullptr) return false;
    // Keep a written GenericType intact: canonicalizing a slice/str alias can
    // unwrap it to the linked struct and lose the lifetime argument.
    BaseType* t = target->kind() == BaseTypeKind::Generic ? target : target->canonical();
    BaseType* s = source->kind() == BaseTypeKind::Generic ? source : source->canonical();
    if (t == nullptr || s == nullptr || t->kind() != s->kind()) return false;
    switch (t->kind()) {
        case BaseTypeKind::Reference: {
            auto* tr = t->as_reference_type_unsafe();
            auto* sr = s->as_reference_type_unsafe();
            if (lifetime_name_is_static(tr->lifetime) &&
                !lifetime_name_is_static(sr->lifetime)) {
                return true;
            }
            return static_lifetime_mismatch(tr->type, sr->type);
        }
        case BaseTypeKind::Pointer:
            return static_lifetime_mismatch(
                t->as_pointer_type_unsafe()->type,
                s->as_pointer_type_unsafe()->type);
        case BaseTypeKind::Array:
            return static_lifetime_mismatch(
                t->as_array_type_unsafe()->elem_type,
                s->as_array_type_unsafe()->elem_type);
        case BaseTypeKind::Generic: {
            auto* tg = t->as_generic_type_unsafe();
            if (s->kind() != BaseTypeKind::Generic) {
                // The source lost its written lifetime argument (an elided
                // slice/str alias); it cannot satisfy a `'static` target.
                for (chem::string_view lifetime : tg->lifetime_args) {
                    if (lifetime_name_is_static(lifetime)) return true;
                }
                return false;
            }
            auto* sg = s->as_generic_type_unsafe();
            for (size_t i = 0; i < tg->lifetime_args.size(); ++i) {
                if (!lifetime_name_is_static(tg->lifetime_args[i])) continue;
                if (i >= sg->lifetime_args.size() ||
                    !lifetime_name_is_static(sg->lifetime_args[i])) {
                    return true;
                }
            }
            const size_t type_count = std::min(tg->types.size(), sg->types.size());
            for (size_t i = 0; i < type_count; ++i) {
                if (static_lifetime_mismatch(tg->types[i], sg->types[i])) {
                    return true;
                }
            }
            return false;
        }
        default:
            return false;
    }
}

void unsatisfied_type_err(ASTDiagnoser& diagnoser, Value* value, BaseType* type) {
    const auto val_type = value->getType();
    if(val_type) {
        auto* value_fn = get_function_type_for_safety(val_type);
        auto* expected_fn = get_function_type_for_safety(type);
        if (value_fn != nullptr && expected_fn != nullptr &&
            value_fn->requiresUnsafe() && !expected_fn->requiresUnsafe()) {
            diagnoser.error(value).with_code("SAFE-UNSAFE-002")
                << "cannot coerce an unsafe function pointer to a safe function type; "
                   "declare the target with an `unsafe (...)` function type or wrap "
                   "the operation in an unsafe boundary";
            return;
        }
        if (expected_fn != nullptr && !expected_fn->binder_lifetimes.empty()) {
            diagnoser.error(value).with_code("SAFE-BORROW-099")
                << "function value does not satisfy the higher-ranked lifetime contract of type '"
                << type->representation()
                << "'; an elided or generic lifetime is required, not a concrete one";
            return;
        }
        if (static_lifetime_mismatch(type, val_type)) {
            diagnoser.error(value).with_code("SAFE-LIFE-004")
                << "value with type '" << val_type->representation()
                << "' does not satisfy the 'static lifetime in type '"
                << type->representation()
                << "'; move the referent to static storage or use a shorter-lived owner";
            return;
        }
        diagnoser.error(value) << "value with type '" << val_type->representation() << "' does not satisfy type '" << type->representation() << "'";
    } else {
        diagnoser.error(value) << "value does not satisfy type '" << type->representation() << "'";
    }
}

void TypeVerifier::VisitArrayValue(ArrayValue* val) {
    for (auto* value : val->values) check_index_move(value);
    RecursiveVisitor<TypeVerifier>::VisitArrayValue(val);
    auto& elemType = val->known_elem_type();
    if (elemType) {
        if (elemType->kind() == BaseTypeKind::Void) {
            diagnoser.error("array element type cannot be void", val);
            return;
        }
        const auto def = elemType->get_direct_linked_struct();
        if(def) {
            unsigned i = 0;
            while (i < val->values.size()) {
                const auto value = val->values[i];
                visit(value);
                const auto implicit = def->implicit_constructor_func(value);
                if(implicit) {
                    // TODO: handle implicit constructor
                } else if(!elemType->satisfies(value, false)) {
                    unsatisfied_type_err(diagnoser, value, elemType);
                }
                i++;
            }
            return;
        }
        for(const auto value : val->values) {
            visit(value);
            if(!elemType->satisfies(value, false)) {
                unsatisfied_type_err(diagnoser, value, elemType);
            }
        }
    }
}

void verify_placement_new(ASTDiagnoser& linker, TypeLoc ptrType, Value* value) {
    switch(ptrType->kind()) {
        case BaseTypeKind::Pointer:{
            const auto child_type = ptrType->as_pointer_type_unsafe()->type;
            if (!child_type->satisfies(value, false)) {
                linker.error("value does not satisfy the pointer value type", value);
            }
            return;
        }
        case BaseTypeKind::Linked:{
            const auto linked = ptrType->as_linked_type_unsafe()->linked;
            if(linked->kind() == ASTNodeKind::TypealiasStmt) {
                verify_placement_new(linker, linked->as_typealias_unsafe()->actual_type, value);
                return;
            }
            break;
        }
        default:
            break;
    }
    linker.error("expected pointer value to be of pointer type", ptrType.encoded_location());
}

void TypeVerifier::VisitPlacementNewValue(PlacementNewValue *value) {
    RecursiveVisitor::VisitPlacementNewValue(value);
    // verify the type
    verify_placement_new(diagnoser, { value->pointer->getType(), value->pointer->encoded_location() }, value->value);
}

void TypeVerifier::VisitIncDecValue(IncDecValue* value) {
    RecursiveVisitor::VisitIncDecValue(value);
    // check if we can modify the value
    verify_mutation(*this, value);
}

void check_destructible_deref(TypeVerifier& verifier, DereferenceValue* value) {
    const auto valType = value->getType();
    const auto linked = valType->get_direct_linked_node();
    if (linked) {
        if (!verifier.is_unsafe && linked->kind() == ASTNodeKind::GenericTypeParam) {
            const auto param = linked->as_generic_type_param_unsafe();
            if (param->current_bits.has(InterfaceBits::COPY_BIT)) {
                return;
            }
            verifier.diagnoser.error(value) << "de-referencing a reference/pointer to generic type parameter that is not `Copy` is not allowed";
            return;
        }
        const auto container = linked->get_members_container();
        if(container && container->has_destructor()) {
            verifier.diagnoser.error(value) << "de-referencing a reference/pointer to destructible struct is not allowed";
        }
    }
}

inline void visit_dereference_value(TypeVerifier& verifier, DereferenceValue* value, bool disable_checking_destructible_deref) {
    verifier.RecursiveVisitor::VisitDereferenceValue(value);
    if (disable_checking_destructible_deref) return;
    check_destructible_deref(verifier, value);
}

void check_destructible_index(TypeVerifier& verifier, IndexOperator* value) {
    // skip check for array indexing (gives lvalue/reference, not copy)
    const auto parentType = value->parent_val->getType();
    if (parentType && parentType->kind() == BaseTypeKind::Array) return;
    const auto childType = value->getType();
    if (!childType) return;
    const auto linked = childType->get_direct_linked_node();
    if (linked) {
        if (!verifier.is_unsafe && linked->kind() == ASTNodeKind::GenericTypeParam) {
            const auto param = linked->as_generic_type_param_unsafe();
            if (param->current_bits.has(InterfaceBits::COPY_BIT)) {
                return;
            }
            verifier.diagnoser.error(value) << "index operator on a generic type parameter that is not `Copy` is not allowed, use `&raw` to take a pointer to the element instead";
            return;
        }
        const auto container = linked->get_members_container();
        if (container && container->has_destructor()) {
            verifier.diagnoser.error(value) << "index operator on a destructible type is not allowed, use `&raw` to take a pointer to the element instead";
        }
    }
}

void TypeVerifier::VisitIndexOperator(IndexOperator* value) {
    RecursiveVisitor::VisitIndexOperator(value);
    if (!disable_index_destructible_check) {
        check_destructible_index(*this, value);
    }
    // A constant index into a fixed-size array is checkable statically; do not
    // wait for a runtime bounds check (which is a separate milestone).
    BaseType* parent_type = value->parent_val ? value->parent_val->getType() : nullptr;
    if(parent_type != nullptr && parent_type->kind() == BaseTypeKind::Array &&
       value->idx != nullptr && value->idx->val_kind() == ValueKind::IntN) {
        auto* array_type = parent_type->as_array_type_unsafe();
        if(array_type->has_array_size()) {
            const uint64_t index = value->idx->as_int_num_value_unsafe()->get_num_value();
            if(index >= array_type->get_array_size()) {
                std::string message = "array index " + std::to_string(index) +
                    " is out of bounds for an array of length " +
                    std::to_string(array_type->get_array_size());
                diagnoser.error(value).with_code("SAFE-BOUNDS-001") << message;
            }
        }
    }
}

void TypeVerifier::VisitDereferenceValue(DereferenceValue* value) {
    visit_dereference_value(*this, value, false);
}

void TypeVerifier::VisitAddrOfValue(AddrOfValue* addrOfValue) {
    // when wrapping an index operator or access chain containing one, skip destructible check
    const auto prev_disable = disable_index_destructible_check;
    disable_index_destructible_check = true;
    RecursiveVisitor::VisitAddrOfValue(addrOfValue);
    disable_index_destructible_check = prev_disable;
    const auto value = addrOfValue->value;
    if (value->isValueRValueInFrontend() && value->getType()->isStructLikeType() == false) {
        diagnoser.error("cannot apply operator '&raw' to r-value", value);
    }
    check_mutable_global_ref(value, addrOfValue->encoded_location(), addrOfValue->is_mutable);
    const auto linked = value->get_chain_last_linked();
    if(linked) {
        switch (linked->kind()) {
            case ASTNodeKind::VarInitStmt: {
                const auto init = linked->as_var_init_unsafe();
                if (init->is_comptime()) {
                    diagnoser.error("taking address of a comptime variable is not allowed", addrOfValue);
                }
                if (init->is_const() && !init->is_top_level()) {
                    diagnoser.error("taking address of a constant is not allowed", addrOfValue);
                }
                break;
            }
            default:
                break;
        }
    }
}

void TypeVerifier::VisitReferenceOfValue(ReferenceOfValue* refValue) {
    check_mutable_global_ref(refValue->value, refValue->encoded_location(), refValue->is_mutable);
    if (refValue->value->kind() == ValueKind::DereferenceValue) {
        visit_dereference_value(*this, refValue->value->as_dereference_value_unsafe(), true);
    } else {
        // when wrapping an index operator or access chain containing one, skip destructible check
        const auto prev_disable = disable_index_destructible_check;
        disable_index_destructible_check = true;
        visit_it(refValue->value);
        disable_index_destructible_check = prev_disable;
    }
    const auto value = refValue->value;
    if (value->isValueRValueInFrontend() && value->getType()->isStructLikeType() == false) {
        diagnoser.error("cannot apply operator '&' to r-value", value);
    }
    const auto linked = value->get_chain_last_linked();
    if(linked) {
        switch (linked->kind()) {
            case ASTNodeKind::VarInitStmt: {
                const auto init = linked->as_var_init_unsafe();
                if (init->is_comptime()) {
                    diagnoser.error("taking reference of a comptime variable is not allowed", refValue);
                }
                if (init->is_const()) {
                    if (refValue->is_mutable) {
                        diagnoser.error("taking mutable reference of a constant is not allowed", refValue);
                    }
                    const auto ty = init->known_type();
                    if (!ty->isStructLikeType()) {
                        diagnoser.error("taking reference of a primitive constant is not allowed", refValue);
                    }
                }
                break;
            }
            default:
                break;
        }
    }
}

inline void visit_maybe_deref_val(TypeVerifier& verifier, Value* value, bool disable_checking_destructible_deref) {
    if (value->kind() == ValueKind::DereferenceValue) {
        visit_dereference_value(verifier, value->as_dereference_value_unsafe(), disable_checking_destructible_deref);
    } else {
        verifier.visit(value);
    }
}

void TypeVerifier::VisitPatternMatchExpr(PatternMatchExpr* expr) {
    visit_maybe_deref_val(*this, expr->expression, true);
    const auto elseVal = expr->elseExpression.value;
    if(elseVal) {
        visit_maybe_deref_val(*this, elseVal, true);
    }
}

constexpr auto NonPublicDeclCallError = "calling a non-public function in a public generic declaration is not allowed, please use public/protected";
constexpr auto NonPublicDeclError = "non-public decl is being called in a public generic context, please use public/protected";

constexpr auto NonRetainedDeclCallError = "calling a non-retained function in a public generic declaration is not allowed, please use @retained annotation";
constexpr auto NonRetainedDeclError = "non-retained decl is being called in a public generic context, please use @retained annotation";

constexpr auto NonRetainedDeclCallComptimeError = "calling a non-retained function in a public comptime declaration is not allowed, please use @retained annotation";
constexpr auto NonRetainedDeclComptimeError = "non-retained decl is being called in a public comptime context, please use @retained annotation";

static FunctionCall* get_only_call(Value* value) {
    switch (value->kind()) {
        case ValueKind::FunctionCall:
            return value->as_func_call_unsafe();
        case ValueKind::AccessChain: {
            const auto c = value->as_access_chain_unsafe();
            return c->values.size() == 1 && c->values.back()->kind() == ValueKind::FunctionCall ? c->values.back()->as_func_call_unsafe() : nullptr;
        }
        default:
            return nullptr;
    }
}

// a non borrowing type is for example an integer, which can never point to freed memory
// a struct can contain a reference, which can point to freed memory
// so a reference/pointer or anything that can contain it is borrowing type
// when the function returns true, the type is non borrowing
// when returns false, the type may be borrowing (not 100%)
bool isNonBorrowingType(BaseType* type) {
    switch (type->kind()) {
        case BaseTypeKind::Bool:
        case BaseTypeKind::IntN:
        case BaseTypeKind::Double:
        case BaseTypeKind::Float:
        case BaseTypeKind::Float128:
        case BaseTypeKind::Void:
        case BaseTypeKind::NullPtr:
        case BaseTypeKind::Literal:
        case BaseTypeKind::LongDouble:
            return true;
        default:
            return false;
    }
}

bool check_chain_mutability(TypeVerifier& verifier, const std::vector<Value*>& values, int end_index) {
    for (int i = end_index; i >= 0; --i) {
        auto val = values[i];

        BaseType* type = val->getType();
        if (type && type->kind() == BaseTypeKind::Reference) {
            // It's a reference, so it dictates mutability of the chain up to this point
            return type->as_reference_type_unsafe()->is_mutable;
        }

        if (type && type->kind() == BaseTypeKind::Pointer) {
            return true;
        }

        // It is a value (struct, field, etc.)
        // `assigning = true` here because the receiver is mutated through a
        // `&mut self` method, so a `const` local/field must be rejected as well.
        if (!val->check_is_mutable(true)) {
            return false;
        }

        // If this is the root of the chain (and not a reference/pointer),
        // effectively meaning we are accessing a member of 'self' explicitly or implicitly
        // or a local variable.
        // check_is_mutable handles local variables (if 'let' vs 'var').
        // But for StructMember, check_is_mutable just sees the member definition.
        // We need to check if we are accessing a member of 'self', and if 'self' is mutable.
        if (i == 0) {
            const auto linked = val->get_chain_last_linked();
            if (linked && linked->kind() == ASTNodeKind::StructMember) {
                // Must be implicit self access
                const auto curr_func_type = verifier.current_func_type;
                if (curr_func_type) {
                    const auto func_decl = curr_func_type->as_function();
                    if (func_decl && !func_decl->is_constructor_fn()) {
                        const auto self_param = func_decl->get_self_param();
                        // If self is present and NOT mutable, then implicit member access is immutable
                        if (self_param && !is_mutable_ref_type(self_param->type)) {
                            return false;
                        }
                    }
                }
            }
        }

        // Even if this value is mutable (e.g. a field that is not const),
        // its mutability depends on its parent (container).
        // So we continue to the next iteration (parent).
    }
    return true; // Reached root and it passed requirements (or was handled).
}

/**
 * A struct/union/variant passed or returned by value through an `@extern`
 * function. Chemical's internal prototype ABI (sret / pointer parameters) is
 * not the target C ABI for these types, so the call would corrupt memory. Until
 * target-aware C ABI classification lands, reject the call explicitly.
 */
static bool is_extern_by_value_aggregate(BaseType* type) {
    if (type == nullptr) return false;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr) return false;
    // Plain structs and unions now use the target C ABI. A Chemical variant is
    // a tag+payload aggregate with no C counterpart, so it stays an explicit
    // rejection rather than guessing a foreign layout.
    ASTNode* linked = canonical->get_direct_linked_canonical_node();
    return linked != nullptr && linked->kind() == ASTNodeKind::VariantDecl;
}

/**
 * A C callback is a plain function pointer. The internal Chemical function
 * ABI passes aggregates by pointer/sret, which is not the C callback ABI for a
 * by-value struct/union return or parameter. Capturing functions are not C
 * function pointers at all. Scalar/pointer callbacks, including explicit
 * stdcall function types on 32-bit x86, use the target C convention.
 */
struct CCallbackAudit {
    bool has_callback = false;
    bool bad_aggregate = false;
    bool capturing = false;
};

static bool is_c_by_value_aggregate_type(BaseType* type) {
    if (type == nullptr) return false;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr) return false;
    switch (canonical->kind()) {
        case BaseTypeKind::Struct:
        case BaseTypeKind::Union:
            return true;
        default:
            break;
    }
    ASTNode* linked = canonical->get_direct_linked_canonical_node();
    return linked != nullptr &&
           (linked->kind() == ASTNodeKind::StructDecl ||
            linked->kind() == ASTNodeKind::UnionDecl ||
            linked->kind() == ASTNodeKind::VariantDecl);
}

static void audit_ccallback_type(BaseType* type, CCallbackAudit& out, unsigned depth = 0) {
    if (type == nullptr || depth > 16) return;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr) return;
    switch (canonical->kind()) {
        case BaseTypeKind::Function: {
            out.has_callback = true;
            auto* ft = canonical->as_function_type_unsafe();
            if (ft == nullptr) break;
            if (is_c_by_value_aggregate_type(const_cast<BaseType*>(ft->returnType.getType()))) {
                out.bad_aggregate = true;
            }
            for (FunctionParam* param : ft->params) {
                if (param == nullptr || param->type == nullptr) continue;
                if (is_c_by_value_aggregate_type(param->type)) {
                    out.bad_aggregate = true;
                } else {
                    audit_ccallback_type(param->type, out, depth + 1);
                }
            }
            audit_ccallback_type(const_cast<BaseType*>(ft->returnType.getType()), out, depth + 1);
            break;
        }
        case BaseTypeKind::CapturingFunction:
            out.has_callback = true;
            out.capturing = true;
            break;
        case BaseTypeKind::Pointer:
            audit_ccallback_type(canonical->as_pointer_type_unsafe()->type, out, depth + 1);
            break;
        case BaseTypeKind::Reference:
            audit_ccallback_type(canonical->as_reference_type_unsafe()->type, out, depth + 1);
            break;
        case BaseTypeKind::Array:
            audit_ccallback_type(const_cast<BaseType*>(canonical->as_array_type_unsafe()->elem_type.getType()), out, depth + 1);
            break;
        default:
            break;
    }
}

void verify_call_mutability(TypeVerifier& verifier, FunctionCall* call) {
    auto& diagnoser = verifier.diagnoser;
    const auto parent_val = call->parent_val;
    const auto linked = parent_val->get_chain_last_linked();
    // enum member being used as a no value
    const auto linked_kind = linked ? linked->kind() : ASTNodeKind::EnumMember;
    // A call through an uninstantiated generic declaration links to the
    // GenericFuncDecl, not its FunctionDeclaration copy. Read the master's
    // `unsafe` flag; otherwise every `unsafe func <T> ...` is callable from
    // safe code (SAFE-UNSAFE-002 hole).
    FunctionDeclaration* func_decl = nullptr;
    if (linked_kind == ASTNodeKind::FunctionDecl) {
        func_decl = linked->as_function_unsafe();
    } else if (linked_kind == ASTNodeKind::GenericFuncDecl) {
        func_decl = linked->as_gen_func_decl_unsafe()->master_impl;
    }
    if (func_decl == nullptr) {
        // A function pointer carries its call-safety in its type. This covers
        // variables/fields/captured values typed as `unsafe func` or `@extern`
        // (the type checker cannot see a concrete FunctionDeclaration in that
        // case). A safe function-pointer type cannot be used to launder an
        // unsafe/extern callee.
        FunctionType* fn_type = call->function_type();
        if (fn_type != nullptr && fn_type->requiresUnsafe() && !verifier.is_unsafe) {
            diagnoser.error(call).with_code("SAFE-UNSAFE-002")
                << "calling an unsafe function pointer requires an unsafe block";
        }
    }
    if(func_decl) {
        if (func_decl->is_extern()) {
            bool bad_abi = is_extern_by_value_aggregate(
                const_cast<BaseType*>(func_decl->returnType.getType()));
            for (FunctionParam* p : func_decl->params) {
                if (p != nullptr && is_extern_by_value_aggregate(p->type)) {
                    bad_abi = true;
                    break;
                }
            }
            if (bad_abi) {
                diagnoser.error(call).with_code("SAFE-FFI-002")
                    << "extern function '" << func_decl->name_view()
                    << "' passes or returns a Chemical variant by value; "
                       "variants have no C ABI layout (pass a pointer or use a "
                       "struct/union with an explicit C layout)";
            }
        }
        if(func_decl->is_unsafe() && !verifier.is_unsafe) {
            diagnoser.error(call).with_code("SAFE-UNSAFE-002")
                << "calling an unsafe function requires an unsafe block";
        }
        const auto self_param = func_decl->get_self_param();
        if(self_param) {
            const auto grandpa = get_parent_from(parent_val);
            if(grandpa) {
                const auto grandpa_linked = grandpa->get_chain_last_linked();
                if(grandpa_linked) {
                    switch(grandpa_linked->kind()) {
                        case ASTNodeKind::StructDecl:
                        case ASTNodeKind::GenericStructDecl:
                        case ASTNodeKind::UnionDecl:
                        case ASTNodeKind::GenericUnionDecl:
                        case ASTNodeKind::VariantDecl:
                        case ASTNodeKind::GenericVariantDecl:
                        case ASTNodeKind::InterfaceDecl:
                        case ASTNodeKind::GenericInterfaceDecl:
                        case ASTNodeKind::EnumDecl:
                            diagnoser.error(call) << "method call requires a receiver, but the parent is a type declaration rather than a value";
                            return;
                        default:
                            break;
                    }
                }
                if(!self_param->type->is_mutable()) {
                    // if self param is immutable, we don't need to check anything
                } else {
                    bool is_mutable = true;
                    if(parent_val->kind() == ValueKind::AccessChain) {
                        auto chain = parent_val->as_access_chain_unsafe();
                        if(chain->values.size() >= 2) {
                            if(!check_chain_mutability(verifier, chain->values, (int)chain->values.size() - 2)) {
                                is_mutable = false;
                            }
                        } else {
                            // Should not happen if grandpa exists (implies at least 2 elements: obj.func)
                        }
                    } else {
                        const auto first_value = get_first_chain_value(parent_val);
                        // Here we should also use check_chain_mutability if possible, but get_first_chain_value returns one node.
                        // However, parent_val here IS get_grandpa_from(parent_val) effectively?
                        // Actually, if parent_val is NOT AccessChain, it must be Identifier (p).
                        // p is linked to member.
                        // We check if p is mutable (var p). It is.
                        // But we also need to check if SELF is mutable.
                        // Wait, if parent_val is Identifier p. It is linked to StructMember.
                        // check_is_mutable on StructMember 'p' returns true.
                        // So checking first_value->check_is_mutable is insufficient for implicit self.
                        // We must mimic check_chain_mutability logic here for single value.

                        if(first_value) {
                             if (!first_value->check_is_mutable(false)) {
                                 is_mutable = false;
                             } else {
                                const auto linked = first_value->get_chain_last_linked();
                                if (linked && linked->kind() == ASTNodeKind::StructMember) {
                                     // Implicit self check
                                    const auto curr_func_type = verifier.current_func_type;
                                    if (curr_func_type) {
                                        const auto func_decl = curr_func_type->as_function();
                                        if (func_decl && !func_decl->is_constructor_fn()) {
                                            const auto sp = func_decl->get_self_param();
                                            if (sp && !is_mutable_ref_type(sp->type)) {
                                                is_mutable = false;
                                            }
                                        }
                                    }
                                }
                             }
                        }
                    }

                    if(!is_mutable) {
                        diagnoser.error("call requires a mutable implicit self argument, however current self argument is not mutable", call);
                    }
                }
            } else {
                const auto curr_func_type = verifier.current_func_type;
                if (curr_func_type == nullptr) return;
                const auto arg_self = curr_func_type->get_self_param();
                if (!arg_self) {
                    diagnoser.error("cannot call function without an implicit self arg which is not present", call);
                } else if (self_param->type->is_mutable() && !arg_self->type->is_mutable()) {
                    diagnoser.error("call requires a mutable implicit self argument, however current self argument is not mutable", call);
                }
            }
        }
    }
}

Value* getNonComptimeValue(BaseType* type, Value* value);

bool isAnyRuntimeType(BaseType* type);

Value* getNonComptimeValueByKind(BaseType* type, Value* value) {
    switch(value->kind()) {
        case ValueKind::Identifier: {
            const auto linked = value->as_identifier_unsafe()->linked;
            switch (linked->kind()) {
                case ASTNodeKind::EnumMember:
                    return nullptr;
                case ASTNodeKind::FunctionParam: {
                    const auto p = linked->as_func_param_unsafe()->parent();
                    if(p->kind() == ASTNodeKind::FunctionDecl) {
                        return p->as_function_unsafe()->is_comptime() ? nullptr : value;
                    } else {
                        return value;
                    }
                }
                case ASTNodeKind::VarInitStmt: {
                    const auto init = linked->as_var_init_unsafe();
                    if(init->is_comptime()) {
                        return nullptr;
                    } else {
                        if(init->is_const()) {
                            const auto non_ct = getNonComptimeValueByKind(type, init->value);
                            if(non_ct) {
                                return value;
                            }
                            return nullptr;
                        } else {
                            return value;
                        }
                    }
                }
                default:
                    return value;
            }
        }
        case ValueKind::AccessChain:
            return getNonComptimeValueByKind(type, value->as_access_chain_unsafe()->values.back());
        case ValueKind::FunctionCall:{
            const auto call = value->as_func_call_unsafe();
            const auto linked = call->parent_val->get_chain_last_linked();
            if(linked->kind() == ASTNodeKind::FunctionDecl) {
                const auto func = linked->as_function_unsafe();
                if(!func->is_comptime()) {
                    return value;
                }
                switch(func->returnType->canonical()->kind()) {
                    case BaseTypeKind::Runtime:
                    case BaseTypeKind::MaybeRuntime:
                        return value;
                    default:
                        return nullptr;
                }
            } else {
                return value;
            }
        }
        case ValueKind::Bool:
        case ValueKind::Double:
        case ValueKind::IntN:
        case ValueKind::String:
        case ValueKind::SizeOfValue:
        case ValueKind::AlignOfValue:
        case ValueKind::OffsetOfValue:
        case ValueKind::NullValue:
            return nullptr;
        case ValueKind::NegativeValue:
            return getNonComptimeValue(type, value->as_negative_value_unsafe()->getValue());
        case ValueKind::NotValue:
            return getNonComptimeValue(type, value->as_negative_value_unsafe()->getValue());
        case ValueKind::BitwiseNot:
            return getNonComptimeValue(type, value->as_bitwise_not_unsafe()->getValue());
        case ValueKind::ArrayValue: {
            auto& values = value->as_array_value_unsafe()->values;
            if(values.empty()) {
                return nullptr;
            }
            const auto can_type = type->canonical();
            if(can_type->kind() == BaseTypeKind::Array) {
                const auto elem_type = can_type->as_array_type_unsafe()->known_child_type();
                if(isAnyRuntimeType(elem_type)) {
                    return nullptr;
                }
                for (const auto child_value: values) {
                    const auto child = getNonComptimeValue(elem_type, child_value);
                    if (child) {
                        return child;
                    }
                }
                return nullptr;
            } else {
                return value;
            }
        }
        case ValueKind::ExpressiveString: {
            return nullptr;
        }
        case ValueKind::CastedValue:
            return getNonComptimeValue(type, value->as_casted_value_unsafe()->value);
        default:
            return value;
    }
}

std::optional<bool> checkTypeIsComptime(BaseType* type) {
    switch(type->kind()) {
        case BaseTypeKind::Literal:
            return true;
        case BaseTypeKind::Runtime:
            return false;
        case BaseTypeKind::Linked: {
            const auto l = type->as_linked_type_unsafe()->linked;
            if (l->kind() == ASTNodeKind::TypealiasStmt) {
                return checkTypeIsComptime(l->as_typealias_unsafe()->actual_type);
            } else {
                return std::nullopt;
            }
        }
        default:
            return std::nullopt;
    }
}

Value* getNonComptimeValue(BaseType* type, Value* value) {
    auto comptime_satisfies = checkTypeIsComptime(value->getType());
    if(comptime_satisfies.has_value()) {
        return comptime_satisfies.value() ? nullptr : value;
    }
    // is value a given that is not a reference ?
    return getNonComptimeValueByKind(type, value);
}

bool isAnyRuntimeType(BaseType* type) {
    switch(type->kind()) {
        case BaseTypeKind::Runtime:
        case BaseTypeKind::MaybeRuntime:
            return true;
        case BaseTypeKind::Linked: {
            const auto l = type->as_linked_type_unsafe()->linked;
            if(l->kind() == ASTNodeKind::TypealiasStmt) {
                return isAnyRuntimeType(l->as_typealias_unsafe()->actual_type);
            } else {
                return false;
            }
        }
        default:
            return false;
    }
}

void verifyComptimeArgument(ASTDiagnoser& diagnoser, BaseType* type, Value* value) {
    if(isAnyRuntimeType(type)) {
        return;
    }
    const auto nonComptimeValue = getNonComptimeValue(type, value);
    if(nonComptimeValue) {
        diagnoser.error("comptime function expects argument that is known at compile time", nonComptimeValue);
    }
}

static void require_unsafe_for_capture(
        TypeVerifier& verifier, Value* value, BaseType* target_type, Value* location);

void verifyArgumentsAreComptime(ASTDiagnoser& diagnoser, FunctionCall* call, FunctionType* func_type) {
    if(!func_type || !func_type->data.signature_resolved) return;
    unsigned i = 0;
    while(i < call->values.size()) {
        const auto param = func_type->func_param_for_arg_at(i);
        if (param) {
            const auto value = call->values[i];
            auto implicit_constructor = param->type->implicit_constructor_for(value);
            if (implicit_constructor) {
                verifyComptimeArgument(diagnoser, implicit_constructor->params.front()->type, value);
            } else {
                verifyComptimeArgument(diagnoser, param->type, value);
            }
        }
        i++;
    }
}

void verifyArgumentNotRuntime(ASTDiagnoser& diagnoser, BaseType* type, Value* value) {
    if(isAnyRuntimeType(value->getType())) {
        diagnoser.error("comptime function expects argument that is known at compile time", value);
        return;
    }
}

void verifyArgumentsAreNotRuntime(ASTDiagnoser& diagnoser, FunctionCall* call, FunctionType* func_type) {
    if(!func_type || !func_type->data.signature_resolved) return;
    unsigned i = 0;
    while(i < call->values.size()) {
        const auto param = func_type->func_param_for_arg_at(i);
        if (param) {
            const auto value = call->values[i];
            auto implicit_constructor = param->type->implicit_constructor_for(value);
            if (implicit_constructor) {
                verifyArgumentNotRuntime(diagnoser, implicit_constructor->params.front()->type, value);
            } else {
                verifyArgumentNotRuntime(diagnoser, param->type, value);
            }
        }
        i++;
    }
}

void verifyArguments(FunctionCall* call, ASTDiagnoser& diagnoser, FunctionType* func_type, bool is_interpretation_mode) {
    if(is_interpretation_mode) return;
    const auto func = func_type->as_function();
    if(func) {
        if(func->is_comptime()) {
            // now if a compile time function is being called
            // we verify all the arguments are known at compile time
            const auto final_linked = call->parent_val->get_chain_last_linked();
            if (final_linked && final_linked->kind() == ASTNodeKind::FunctionDecl) {
                // TODO: verify arguments are not runtime
                // verifyArgumentsAreNotRuntime(resolver, call, final_linked->as_function_unsafe());
            }
        } else {
            // now if a compile time function is being called
            // we verify all the arguments are known at compile time
            const auto final_linked = call->parent_val->get_chain_last_linked();
            if (final_linked && final_linked->kind() == ASTNodeKind::FunctionDecl && final_linked->as_function_unsafe()->is_comptime()) {
                verifyArgumentsAreComptime(diagnoser, call, final_linked->as_function_unsafe());
            }
        }
    } else {
        // now if a compile time function is being called
        // we verify all the arguments are known at compile time
        const auto final_linked = call->parent_val->get_chain_last_linked();
        if (final_linked && final_linked->kind() == ASTNodeKind::FunctionDecl && final_linked->as_function_unsafe()->is_comptime()) {
            verifyArgumentsAreComptime(diagnoser, call, final_linked->as_function_unsafe());
        }
    }
}

// Recover the concrete type bound to a generic parameter from a call's
// argument types. This is used when the caller relies on inference instead of
// an explicit `f<T>(...)` list.
static bool infer_type_argument(
    BaseType* param_type,
    BaseType* arg_type,
    GenericTypeParameter* target,
    BaseType*& out
) {
    if(param_type == nullptr || arg_type == nullptr) return false;
    auto* linked = param_type->get_direct_linked_node();
    if(linked == target) {
        out = arg_type;
        return true;
    }
    switch(param_type->kind()) {
        case BaseTypeKind::Reference: {
            auto* param_ref = param_type->as_reference_type_unsafe();
            auto* arg_ref = arg_type->kind() == BaseTypeKind::Reference
                ? arg_type->as_reference_type_unsafe() : nullptr;
            return infer_type_argument(
                param_ref->type, arg_ref ? arg_ref->type : arg_type, target, out
            );
        }
        case BaseTypeKind::Pointer: {
            auto* param_ptr = param_type->as_pointer_type_unsafe();
            auto* arg_ptr = arg_type->kind() == BaseTypeKind::Pointer
                ? arg_type->as_pointer_type_unsafe() : nullptr;
            return infer_type_argument(
                param_ptr->type, arg_ptr ? arg_ptr->type : arg_type, target, out
            );
        }
        case BaseTypeKind::Array: {
            auto* param_arr = param_type->as_array_type_unsafe();
            auto* arg_arr = arg_type->kind() == BaseTypeKind::Array
                ? arg_type->as_array_type_unsafe() : nullptr;
            return infer_type_argument(
                const_cast<BaseType*>(param_arr->elem_type.getType()),
                arg_arr ? const_cast<BaseType*>(arg_arr->elem_type.getType()) : arg_type,
                target, out
            );
        }
        case BaseTypeKind::Generic: {
            auto* param_gen = param_type->as_generic_type_unsafe();
            auto* arg_gen = arg_type->kind() == BaseTypeKind::Generic
                ? arg_type->as_generic_type_unsafe() : nullptr;
            if(arg_gen == nullptr) return false;
            if(param_gen->referenced->linked != arg_gen->referenced->linked) return false;
            const auto count = param_gen->types.size() < arg_gen->types.size()
                ? param_gen->types.size() : arg_gen->types.size();
            for(size_t i = 0; i < count; i++) {
                if(infer_type_argument(
                    const_cast<BaseType*>(param_gen->types[i].getType()),
                    const_cast<BaseType*>(arg_gen->types[i].getType()),
                    target, out
                )) {
                    return true;
                }
            }
            return false;
        }
        default:
            return false;
    }
}

// The declared type of a variable can be refined after symbol resolution (a
// capture witness is attached to a `std::function` variable when its lambda
// initializer is checked). Identifier values still hold the type they were
// linked with, so generic inference must resolve the current VarInit type.
static BaseType* current_inference_type(Value* value) {
    Value* current = value;
    while (current != nullptr) {
        if (current->val_kind() == ValueKind::CastedValue) {
            current = current->as_casted_value_unsafe()->value;
        } else if (current->val_kind() == ValueKind::UnsafeValue) {
            current = static_cast<UnsafeValue*>(current)->getValue();
        } else if (current->val_kind() == ValueKind::AccessChain &&
                   current->as_access_chain_unsafe()->values.size() == 1) {
            current = current->as_access_chain_unsafe()->values[0];
        } else {
            break;
        }
    }
    if (current != nullptr && current->val_kind() == ValueKind::Identifier) {
        ASTNode* linked = current->as_identifier_unsafe()->linked;
        if (linked != nullptr && linked->kind() == ASTNodeKind::VarInitStmt) {
            return linked->as_var_init_unsafe()->known_type();
        }
    }
    return current ? current->getType() : nullptr;
}

static BaseType* infer_generic_arg_from_call(
    FunctionDeclaration* master,
    FunctionCall* call,
    GenericTypeParameter* target
) {
    if(master == nullptr) return nullptr;
    size_t arg_offset = 0;
    if(!master->params.empty() && master->params[0]->name_view() == "self") {
        arg_offset = 1;
    }
    for(size_t i = 0; i + arg_offset < master->params.size() &&
                      i < call->values.size(); i++) {
        auto* param_type = const_cast<BaseType*>(master->params[i + arg_offset]->type.getType());
        auto* arg_type = current_inference_type(call->values[i]);
        BaseType* found = nullptr;
        // Capture witnesses live next to a capturing function type, not in its
        // signature, so the ordinary type-argument walker cannot see them.
        BaseType* param_cap = param_type ? param_type->canonical() : nullptr;
        if (param_cap != nullptr && param_cap->kind() == BaseTypeKind::CapturingFunction) {
            auto* cap = param_cap->as_capturing_func_type_unsafe();
            BaseType* env_param = cap->capture_env ? cap->capture_env->canonical() : nullptr;
            if (env_param != nullptr && env_param->kind() == BaseTypeKind::Linked &&
                env_param->as_linked_type_unsafe()->linked == (ASTNode*) target) {
                Value* arg_value = call->values[i];
                Value* unwrapped = arg_value;
                while (unwrapped != nullptr) {
                    if (unwrapped->val_kind() == ValueKind::CastedValue) {
                        unwrapped = unwrapped->as_casted_value_unsafe()->value;
                    } else if (unwrapped->val_kind() == ValueKind::UnsafeValue) {
                        unwrapped = static_cast<UnsafeValue*>(unwrapped)->getValue();
                    } else if (unwrapped->val_kind() == ValueKind::AccessChain &&
                               unwrapped->as_access_chain_unsafe()->values.size() == 1) {
                        unwrapped = unwrapped->as_access_chain_unsafe()->values[0];
                    } else {
                        break;
                    }
                }
                if (unwrapped != nullptr && unwrapped->val_kind() == ValueKind::LambdaFunc) {
                    found = const_cast<BaseType*>(unwrapped->as_lambda_func_unsafe()->capture_env.getType());
                } else if (arg_type != nullptr && arg_type->canonical() != nullptr &&
                           arg_type->canonical()->kind() == BaseTypeKind::CapturingFunction) {
                    auto* arg_cap = arg_type->canonical()->as_capturing_func_type_unsafe();
                    found = arg_cap->capture_env ? const_cast<BaseType*>(arg_cap->capture_env.getType()) : nullptr;
                }
                if (found != nullptr) return found;
            }
        }
        if(infer_type_argument(param_type, arg_type, target, found)) {
            return found;
        }
    }
    return nullptr;
}

/**
 * Silent version of the where-clause trait test, used to decide whether a
 * conditional negative impl applies. It mirrors the checks in
 * `verify_where_clause` but never emits a diagnostic; an unknown or
 * still-generic concrete type is treated as unsatisfied so a negative impl is
 * not applied prematurely.
 */
static bool generic_negative_impl_applies(TypeVerifier& verifier,
                                          GenericImplDecl* impl,
                                          BaseType* concrete,
                                          AutoTraitContext* context = nullptr);

static bool enum_has_zero_member(EnumDeclaration* decl) {
    if (decl == nullptr) return false;
    for (auto& entry : decl->members) {
        auto* member = entry.second;
        if (member == nullptr) continue;
        if (member->init_value != nullptr) {
            auto number = member->init_value->get_number();
            if (number.has_value() && number.value() == 0) return true;
        } else if (member->get_index_dirty() == 0) {
            return true;
        }
    }
    if (auto* inherited = decl->get_inherited_enum_decl()) {
        return enum_has_zero_member(inherited);
    }
    return false;
}

static bool is_zeroable_interface(InterfaceDefinition* iface) {
    if (iface == nullptr) return false;
    return iface->interface_bits.has(InterfaceBits::ZEROABLE_BIT) ||
           iface->name_view() == chem::string_view("Zeroable");
}

static bool is_zeroable_trait(BaseType* trait_type) {
    if (trait_type == nullptr) return false;
    auto* node = trait_type->get_direct_linked_node();
    if (node == nullptr || node->kind() != ASTNodeKind::InterfaceDecl) return false;
    return is_zeroable_interface(node->as_interface_def_unsafe());
}

static bool generic_param_is_zeroable(GenericTypeParameter* param) {
    if (param == nullptr) return false;
    if (param->current_bits.has(InterfaceBits::ZEROABLE_BIT)) return true;
    for (auto& trait : param->traits) {
        if (is_zeroable_trait(const_cast<BaseType*>(trait.getType()))) return true;
    }
    return false;
}

static bool zeroable_type_satisfied(
    TypeVerifier& verifier,
    BaseType* type,
    InterfaceDefinition* zeroable_iface,
    std::unordered_set<MembersContainer*>& visiting
);

static bool zeroable_explicit_impl(
    TypeVerifier& verifier,
    MembersContainer* container,
    InterfaceDefinition* zeroable_iface,
    BaseType* concrete_type
) {
    if (container == nullptr || zeroable_iface == nullptr) return false;
    if (verifier.index.get_impl(zeroable_iface, container) != nullptr) return true;
    if (container->generic_parent == nullptr || concrete_type == nullptr ||
        concrete_type->kind() != BaseTypeKind::Generic) {
        return false;
    }
    for (auto* candidate : verifier.index.generic_impls_for(
             (ASTNode*) container->generic_parent)) {
        if (candidate == nullptr) continue;
        auto* candidate_iface = const_cast<BaseType*>(
            candidate->master_impl->interface_type.getType());
        auto* candidate_node = candidate_iface
            ? candidate_iface->get_direct_linked_node() : nullptr;
        if (candidate_node == nullptr || candidate_node->kind() != ASTNodeKind::InterfaceDecl ||
            !is_zeroable_interface(candidate_node->as_interface_def_unsafe())) {
            continue;
        }
        if (generic_negative_impl_applies(verifier, candidate, concrete_type)) {
            return true;
        }
    }
    return false;
}

/**
 * Zeroability of a member list (a struct/union body or an anonymous
 * struct/union member). Anonymous `struct { }` / `union { }` members are
 * storage, not values, so they are recursed into instead of being asked for a
 * type. Every other member must have a Zeroable type.
 */
static bool zeroable_members_satisfied(
    TypeVerifier& verifier,
    const std::vector<BaseDefMember*>& members,
    InterfaceDefinition* zeroable_iface,
    std::unordered_set<MembersContainer*>& visiting
) {
    for (BaseDefMember* member : members) {
        if (member == nullptr) continue;
        switch (member->kind()) {
            case ASTNodeKind::StructMember: {
                auto* field = member->as_struct_member_unsafe();
                BaseType* field_type = const_cast<BaseType*>(field->type.getType());
                std::unordered_set<MembersContainer*> nested = visiting;
                if (!zeroable_type_satisfied(verifier, field_type, zeroable_iface, nested)) {
                    return false;
                }
                break;
            }
            case ASTNodeKind::UnnamedStruct: {
                std::unordered_set<MembersContainer*> nested = visiting;
                if (!zeroable_members_satisfied(
                        verifier, member->as_unnamed_struct_unsafe()->variables(),
                        zeroable_iface, nested)) {
                    return false;
                }
                break;
            }
            case ASTNodeKind::UnnamedUnion: {
                std::unordered_set<MembersContainer*> nested = visiting;
                if (!zeroable_members_satisfied(
                        verifier, member->as_unnamed_union_unsafe()->variables(),
                        zeroable_iface, nested)) {
                    return false;
                }
                break;
            }
            default: {
                BaseType* member_type = member->known_type();
                std::unordered_set<MembersContainer*> nested = visiting;
                if (!zeroable_type_satisfied(verifier, member_type, zeroable_iface, nested)) {
                    return false;
                }
                break;
            }
        }
    }
    return true;
}

static bool zeroable_container_satisfied(
    TypeVerifier& verifier,
    MembersContainer* container,
    InterfaceDefinition* zeroable_iface,
    std::unordered_set<MembersContainer*>& visiting
) {
    if (container == nullptr) return false;
    if (zeroable_iface != nullptr && verifier.index.get_impl(zeroable_iface, container) != nullptr) {
        return true;
    }
    // Inventories with inherited storage or a user constructor/destructor need
    // an explicit audit; an all-zero image of them is not automatically valid.
    if (!container->inherited.empty()) return false;
    if (container->get_first_user_defined_constructor() != nullptr) return false;
    if (container->has_destructor()) return false;
    if (!visiting.insert(container).second) return true;
    const bool satisfied = zeroable_members_satisfied(
        verifier, container->variables(), zeroable_iface, visiting);
    visiting.erase(container);
    return satisfied;
}

static bool zeroable_type_satisfied(
    TypeVerifier& verifier,
    BaseType* type,
    InterfaceDefinition* zeroable_iface,
    std::unordered_set<MembersContainer*>& visiting
) {
    if (type == nullptr) return false;
    auto* linked = type->get_direct_linked_node();
    if (linked != nullptr && linked->kind() == ASTNodeKind::GenericTypeParam) {
        return generic_param_is_zeroable(linked->as_generic_type_param_unsafe());
    }
    auto* canonical = type->canonical();
    if (canonical == nullptr) return false;
    // Integer-backed enums are structurally zeroable only when the member set
    // contains zero; SymResLinkBody enforces that (SAFE-VALID-004), so the
    // trait check can use the same structural marker.
    if (auto* type_enum = type->get_direct_linked_enum()) {
        return enum_has_zero_member(type_enum);
    }
    if (auto* canonical_enum = canonical->get_direct_linked_enum()) {
        return enum_has_zero_member(canonical_enum);
    }
    switch (canonical->kind()) {
        case BaseTypeKind::Bool:
        case BaseTypeKind::IntN:
        case BaseTypeKind::Double:
        case BaseTypeKind::Float:
        case BaseTypeKind::LongDouble:
        case BaseTypeKind::Float128:
        case BaseTypeKind::Complex:
        case BaseTypeKind::Pointer:
            return true;
        case BaseTypeKind::Array: {
            auto* elem = const_cast<BaseType*>(
                canonical->as_array_type_unsafe()->elem_type.getType());
            return zeroable_type_satisfied(verifier, elem, zeroable_iface, visiting);
        }
        case BaseTypeKind::Struct:
        case BaseTypeKind::Union:
        case BaseTypeKind::Linked:
        case BaseTypeKind::Generic: {
            auto* container = canonical->get_members_container();
            if (zeroable_explicit_impl(verifier, container, zeroable_iface,
                                       type->kind() == BaseTypeKind::Generic ? type : canonical)) {
                return true;
            }
            return zeroable_container_satisfied(
                verifier, container, zeroable_iface, visiting);
        }
        default:
            return false;
    }
}

static bool trait_constraint_satisfied(TypeVerifier& verifier, BaseType* concrete,
                                       BaseType* trait_type,
                                       AutoTraitContext* context = nullptr) {
    if (concrete == nullptr || trait_type == nullptr) return false;
    auto* trait_node = trait_type->get_direct_linked_node();
    if (trait_node == nullptr || trait_node->kind() != ASTNodeKind::InterfaceDecl) {
        return false;
    }
    auto* iface = trait_node->as_interface_def_unsafe();

    if (is_zeroable_interface(iface)) {
        std::unordered_set<MembersContainer*> visiting;
        return zeroable_type_satisfied(verifier, concrete, iface, visiting);
    }

    auto tuple_members_satisfy = [&]() -> bool {
        if (concrete->kind() != BaseTypeKind::Struct) return false;
        auto* st = concrete->as_struct_type_unsafe();
        if (!st->is_tuple) return false;
        for (auto* member : st->variables()) {
            if (member == nullptr || member->known_type() == nullptr) return false;
            if (!trait_constraint_satisfied(verifier, member->known_type(),
                                            trait_type, context)) {
                return false;
            }
        }
        return true;
    };

    if (iface->interface_bits.has(InterfaceBits::COPY_BIT)) {
        if (concrete->kind() == BaseTypeKind::Array) {
            return trait_constraint_satisfied(
                verifier,
                const_cast<BaseType*>(concrete->as_array_type_unsafe()->elem_type.getType()),
                trait_type, context
            );
        }
        if (tuple_members_satisfy()) return true;
        auto* container = concrete->get_members_container();
        if (container == nullptr) return true;
        return verifier.index.get_impl(iface, container) != nullptr;
    }

    if (iface->interface_bits.has(InterfaceBits::SEND_BIT) ||
        iface->interface_bits.has(InterfaceBits::SYNC_BIT)) {
        auto* container = concrete->get_members_container();
        if (container != nullptr) {
            if (verifier.index.get_impl(iface, container) != nullptr) return true;
            if (container->generic_parent != nullptr &&
                !verifier.index.generic_impls_for((ASTNode*) container->generic_parent).empty()) {
                for (auto* candidate : verifier.index.generic_impls_for(
                         (ASTNode*) container->generic_parent)) {
                    auto* candidate_iface = const_cast<BaseType*>(
                        candidate->master_impl->interface_type.getType());
                    auto* candidate_node = candidate_iface
                        ? candidate_iface->get_direct_linked_node() : nullptr;
                    if (candidate_node != (ASTNode*) iface) continue;
                    if (generic_negative_impl_applies(verifier, candidate, concrete)) {
                        return true;
                    }
                }
            }
        }
        std::unordered_set<MembersContainer*> visiting;
        const auto kind = iface->interface_bits.has(InterfaceBits::SEND_BIT)
                              ? AutoTraitKind::Send : AutoTraitKind::Sync;
        // The nested walk must keep the real Send/Sync interfaces. Passing the
        // queried interface twice makes a `T: Send` check recurse into `&U`
        // with the Send interface as the Sync one, so an explicit `!Sync`
        // (for example `Cell`/`RefCell`) is missed and `&U` is accepted as
        // Send. That is a data race, not a false rejection.
        return type_satisfies_auto_trait(concrete, kind, visiting, &verifier.index,
                                         (ASTNode*) verifier.coreNodes.send_interface,
                                         (ASTNode*) verifier.coreNodes.sync_interface,
                                         context);
    }

    if (iface->interface_bits.has(InterfaceBits::UNPIN_BIT)) {
        std::unordered_set<MembersContainer*> visiting;
        return type_satisfies_unpin(concrete, visiting, &verifier.index,
                                    (ASTNode*) iface, context);
    }

    if (iface->interface_bits.has(InterfaceBits::CLONE_BIT)) {
        if (tuple_members_satisfy()) return true;
        auto* container = concrete->get_members_container();
        if (container == nullptr) return true;
        if (verifier.coreNodes.copy_interface != nullptr &&
            verifier.index.get_impl(verifier.coreNodes.copy_interface, container) != nullptr) {
            return true;
        }
        return verifier.index.get_impl(iface, container) != nullptr;
    }

    if (iface->interface_bits.has(InterfaceBits::DEFAULT_BIT)) {
        auto* container = concrete->get_members_container();
        return container == nullptr || container->default_constructor_func() != nullptr;
    }

    auto* container = concrete->get_members_container();
    if (container == nullptr) return true;
    return verifier.index.get_impl(iface, container) != nullptr;
}

/**
 * A generic negative impl applies only when every parameter/where-clause bound
 * holds for the concrete instantiation. With no bounds it applies
 * unconditionally.
 */
static bool generic_negative_impl_applies(TypeVerifier& verifier,
                                          GenericImplDecl* impl,
                                          BaseType* concrete,
                                          AutoTraitContext* context) {
    if (impl == nullptr) return false;
    auto* gen = concrete && concrete->kind() == BaseTypeKind::Generic
                    ? concrete->as_generic_type_unsafe() : nullptr;
    auto arg_for = [&](GenericTypeParameter* param) -> BaseType* {
        if (gen == nullptr || param == nullptr) return nullptr;
        if (param->param_index >= gen->types.size()) return nullptr;
        return const_cast<BaseType*>(gen->types[param->param_index].getType());
    };
    auto is_generic_param = [](BaseType* t) {
        auto* node = t ? t->get_direct_linked_node() : nullptr;
        return node != nullptr && node->kind() == ASTNodeKind::GenericTypeParam;
    };
    // A conditional impl also applies when the concrete argument is still a
    // generic parameter whose own bounds imply the impl's requirement. Without
    // this, `impl<T> Unpin for Wrapper<T> where T: Unpin` never applies while
    // checking a generic body, even though the enclosing `T: Unpin` proves it.
    auto generic_param_satisfies_trait = [](BaseType* arg, BaseType* trait_type) {
        auto* node = arg ? arg->get_direct_linked_node() : nullptr;
        if (node == nullptr || node->kind() != ASTNodeKind::GenericTypeParam) {
            return false;
        }
        auto* gp = node->as_generic_type_param_unsafe();
        auto* trait_node = trait_type ? trait_type->get_direct_linked_node() : nullptr;
        if (trait_node == nullptr || trait_node->kind() != ASTNodeKind::InterfaceDecl) {
            return false;
        }
        const auto bits = trait_node->as_interface_def_unsafe()->interface_bits.raw();
        // Only bit-backed built-in traits (Copy/Clone/Send/Sync/Unpin/Zeroable)
        // can be proven from the generic parameter's current bits.
        return bits != 0 && gp->current_bits.has(bits);
    };

    for (auto* param : impl->generic_params) {
        if (param == nullptr || param->traits.empty()) continue;
        BaseType* arg = arg_for(param);
        if (arg == nullptr) return false;
        const bool arg_is_param = is_generic_param(arg);
        for (auto& trait : param->traits) {
            BaseType* trait_type = const_cast<BaseType*>(trait.getType());
            if (arg_is_param) {
                if (!generic_param_satisfies_trait(arg, trait_type)) return false;
            } else if (!trait_constraint_satisfied(verifier, arg, trait_type, context)) {
                return false;
            }
        }
    }
    if (impl->where_clause != nullptr) {
        for (auto& constraint : impl->where_clause->constraints) {
            if (constraint.param == nullptr || constraint.constraints.empty()) continue;
            BaseType* arg = arg_for(constraint.param);
            if (arg == nullptr) return false;
            const bool arg_is_param = is_generic_param(arg);
            for (auto& trait : constraint.constraints) {
                BaseType* trait_type = const_cast<BaseType*>(trait.getType());
                if (arg_is_param) {
                    if (!generic_param_satisfies_trait(arg, trait_type)) return false;
                } else if (!trait_constraint_satisfied(verifier, arg, trait_type, context)) {
                    return false;
                }
            }
        }
    }
    return true;
}

/**
 * Type-checker implementation of the explicit auto-trait decision hook.
 *
 * It answers only for impls that are actually registered (concrete or
 * conditional generic), returning Unknown when the structural walk should
 * continue. This keeps the recursive structural derivation in AutoTraits.h
 * while honoring `impl<T> Send/Sync` bounds and negative impls for nested
 * generic fields.
 */
class TypeVerifierAutoTraitContext final : public AutoTraitContext {
public:
    explicit TypeVerifierAutoTraitContext(TypeVerifier& verifier) : verifier(verifier) {}

    Decision decide(BaseType* type, AutoTraitKind kind,
                    ASTNode* send_interface, ASTNode* sync_interface) override {
        ASTNode* iface = kind == AutoTraitKind::Send ? send_interface : sync_interface;
        return decide_for_interface(type, iface);
    }

    Decision decide_unpin(BaseType* type, ASTNode* unpin_interface) override {
        return decide_for_interface(type, unpin_interface);
    }

private:
    Decision decide_for_interface(BaseType* type, ASTNode* iface) {
        if (type == nullptr || iface == nullptr) return Decision::Unknown;
        auto* canonical = type->canonical();
        if (canonical == nullptr || !deciding.insert(canonical).second) {
            return Decision::Unknown;
        }
        auto finish = [&](Decision decision) {
            deciding.erase(canonical);
            return decision;
        };
        auto* container = canonical->get_members_container();
        auto* for_ = container != nullptr
            ? (ASTAny*) container : (ASTAny*) canonical;
        if (container != nullptr && verifier.index.has_negative_impl(iface, for_)) {
            return finish(Decision::Negative);
        }
        if (container != nullptr && verifier.index.get_impl(iface, container) != nullptr) {
            return finish(Decision::Positive);
        }
        if (container != nullptr && container->generic_parent != nullptr) {
            for (auto* candidate : verifier.index.generic_negative_impls_for(
                     (ASTNode*) container->generic_parent, iface)) {
                if (generic_negative_impl_applies(verifier, candidate, canonical, this)) {
                    return finish(Decision::Negative);
                }
            }
            for (auto* candidate : verifier.index.generic_impls_for(
                     (ASTNode*) container->generic_parent)) {
                if (candidate == nullptr || candidate->master_impl == nullptr) continue;
                auto* candidate_iface = const_cast<BaseType*>(
                    candidate->master_impl->interface_type.getType());
                auto* candidate_node = candidate_iface
                    ? candidate_iface->get_direct_linked_node() : nullptr;
                if (candidate_node != iface) continue;
                if (generic_negative_impl_applies(verifier, candidate, canonical, this)) {
                    return finish(Decision::Positive);
                }
            }
        }
        return finish(Decision::Unknown);
    }

    TypeVerifier& verifier;
    std::unordered_set<const BaseType*> deciding;
};

/**
 * SAFE-GLOBAL-003. `unsafe` is the only thing SAFE-GLOBAL-001 requires before a
 * mutable global may be read or written, and `unsafe` asserts everything at
 * once. A mutable reference is the strongest form of that access: it escapes
 * the accessor, so every caller holds a `&mut` to the same object and two
 * threads can write it concurrently — the shape of the shared-`StaticSite`
 * crash. Warned about rather than rejected because taking the reference under a
 * lock is the correct pattern and the compiler cannot see the lock. Reported
 * once per global: the fix belongs at the declaration, not at every accessor.
 *
 * A global whose type is `Sync` is exempt: it is meant to be shared (a mutex, an
 * atomic, a synchronized wrapper), and `&mut` to it is how a caller locks it.
 * Only a type that *cannot* be shared is reported wherever its `&mut` escapes —
 * which is the shape that crashed: a site struct holding raw pointers and
 * containers, handed to every request.
 */
void TypeVerifier::check_mutable_global_ref(Value* ref_target, SourceLocation at, bool is_mutable) {
    if (!is_mutable || ref_target == nullptr) return;
    const auto linked = ref_target->get_chain_last_linked();
    if (linked == nullptr || linked->kind() != ASTNodeKind::VarInitStmt) return;
    // thread-local and comptime storage has no cross-thread hazard, and an
    // immutable global is checked for `Sync` at its declaration (SAFE-GLOBAL-002)
    auto* global = linked->as_var_init_unsafe();
    if (!global->is_top_level() || global->is_const() ||
        global->is_thread_local() || global->is_comptime()) return;
    BaseType* global_type = global->known_type();
    if (global_type != nullptr) {
        std::unordered_set<MembersContainer*> visiting;
        TypeVerifierAutoTraitContext auto_trait_context(*this);
        if (type_satisfies_auto_trait(global_type, AutoTraitKind::Sync, visiting, &index,
                                      (ASTNode*) coreNodes.send_interface,
                                      (ASTNode*) coreNodes.sync_interface,
                                      &auto_trait_context)) {
            return;
        }
    }
    if (!reported_mutable_globals.insert(linked).second) return;
    diagnoser.warning(at).with_code("SAFE-GLOBAL-003")
        << "mutable reference to the global '" << global->name_view()
        << "' escapes into a caller: every caller gets a `&mut` to the same "
           "object, so two threads can write it at once. The unsafe boundary "
           "asserts they are synchronized — hold a lock across every access, "
           "or make the global thread-local";
}

void TypeVerifier::VisitDynamicValue(DynamicValue* value) {
    RecursiveVisitor<TypeVerifier>::VisitDynamicValue(value);
    if (value == nullptr || value->value == nullptr) return;
    DynamicType* dyn = value->getType();
    if (dyn == nullptr || dyn->auto_traits == DynamicType::AutoTraitNone) return;
    BaseType* concrete = value->value->getType();
    if (concrete == nullptr) return;
    TypeVerifierAutoTraitContext auto_trait_context(*this);
    auto check = [&](DynamicType::AutoTrait trait, AutoTraitKind kind,
                     const char* name) {
        std::unordered_set<MembersContainer*> visiting;
        if (!type_satisfies_auto_trait(
                concrete, kind, visiting, &index,
                (ASTNode*) coreNodes.send_interface,
                (ASTNode*) coreNodes.sync_interface,
                &auto_trait_context)) {
            diagnoser.error(value).with_code("SAFE-SEND-003")
                << "dynamic object construction promises '" << name
                << "', but the concrete value type '"
                << concrete->representation() << "' does not satisfy it";
        }
    };
    if (dyn->has_auto_trait(DynamicType::AutoTraitSend)) {
        check(DynamicType::AutoTraitSend, AutoTraitKind::Send, "Send");
    }
    if (dyn->has_auto_trait(DynamicType::AutoTraitSync)) {
        check(DynamicType::AutoTraitSync, AutoTraitKind::Sync, "Sync");
    }
    if (dyn->has_auto_trait(DynamicType::AutoTraitUnpin)) {
        std::unordered_set<MembersContainer*> visiting;
        if (!type_satisfies_unpin(concrete, visiting, &index,
                                  (ASTNode*) coreNodes.unpin_interface,
                                  &auto_trait_context)) {
            diagnoser.error(value).with_code("SAFE-SEND-003")
                << "dynamic object construction promises 'Unpin', but the concrete "
                   "value type '" << concrete->representation()
                << "' does not satisfy it";
        }
    }
}

/** `'static` is stored by the parser without the leading quote. */
static bool is_static_lifetime(chem::string_view lifetime) {
    return lifetime == "'static" || lifetime == "static";
}

/**
 * Borrowed std view types carry their source lifetime as a generic lifetime
 * argument (`&'a [T]` -> `span<'a, T>`, `&'a str` -> `str<'a>`). The view
 * structs themselves store raw pointer/length pairs, so their declared fields
 * cannot witness that lifetime. For auto-trait/'static purposes an empty
 * lifetime list means the elided form and is conservatively non-static; an
 * explicit `'static` argument is the only transferable form.
 */
static bool is_std_borrowed_view_type(BaseType* type) {
    if (type == nullptr) return false;
    auto* canonical = type->canonical();
    if (canonical == nullptr) canonical = type;
    ASTNode* linked = canonical->get_direct_linked_canonical_node();
    if (linked == nullptr || linked->kind() != ASTNodeKind::StructDecl) return false;
    const chem::string_view name = linked->as_struct_def_unsafe()->name_view();
    return name == chem::string_view("span") ||
           name == chem::string_view("mut_span") ||
           name == chem::string_view("str") ||
           name == chem::string_view("string_view");
}

static GenericType* std_borrowed_view_generic(BaseType* type) {
    if (type == nullptr) return nullptr;
    auto* canonical = type->canonical();
    if (canonical == nullptr) canonical = type;
    if (canonical->kind() != BaseTypeKind::Generic) return nullptr;
    return canonical->as_generic_type_unsafe();
}

/**
 * A `T: 'static` bound requires every reference reachable from T to be
 * explicitly `'static` (an elided or named lifetime is not enough for storage
 * that outlives the current stack frame). Generic instantiations also carry
 * their lifetime arguments after erasure, so recurse through them.
 */
static bool type_satisfies_static_bound(
        const BaseType* type,
        std::unordered_set<MembersContainer*>& visiting) {
    if (type == nullptr) return true;
    auto* mutable_type = const_cast<BaseType*>(type);
    if (is_std_borrowed_view_type(mutable_type)) {
        auto* view = std_borrowed_view_generic(mutable_type);
        if (view == nullptr || view->lifetime_args.empty()) return false;
        for (auto& lifetime : view->lifetime_args) {
            if (!is_static_lifetime(lifetime)) return false;
        }
        for (auto& argument : view->types) {
            if (!type_satisfies_static_bound(argument.getType(), visiting)) {
                return false;
            }
        }
        return true;
    }
    switch (mutable_type->kind()) {
        case BaseTypeKind::Reference:
            return is_static_lifetime(mutable_type->as_reference_type_unsafe()->lifetime);
        case BaseTypeKind::Array:
            return type_satisfies_static_bound(
                mutable_type->as_array_type_unsafe()->elem_type.getType(), visiting);
        case BaseTypeKind::Generic: {
            auto* generic = mutable_type->as_generic_type_unsafe();
            for (auto& lifetime : generic->lifetime_args) {
                if (!is_static_lifetime(lifetime)) return false;
            }
            for (auto& argument : generic->types) {
                if (!type_satisfies_static_bound(argument.getType(), visiting)) return false;
            }
            break;
        }
        default:
            break;
    }
    auto* container = mutable_type->get_members_container();
    if (container == nullptr) return true;
    if (!visiting.insert(container).second) return true;
    for (auto* member : container->variables()) {
        if (member->kind() == ASTNodeKind::StructMember) {
            auto* field = (StructMember*) member;
            if (!type_satisfies_static_bound(field->type.getType(), visiting)) {
                visiting.erase(container);
                return false;
            }
        } else if (member->kind() == ASTNodeKind::VariantMember) {
            auto* variant = (VariantMember*) member;
            for (auto& entry : variant->values) {
                auto* parameter = entry.second;
                if (parameter != nullptr &&
                    !type_satisfies_static_bound(parameter->type.getType(), visiting)) {
                    visiting.erase(container);
                    return false;
                }
            }
        }
    }
    visiting.erase(container);
    return true;
}

// Does this type carry a callback whose capture witness still borrows a
// non-'static referent? Such a value must not be returned from a safe function:
// the caller would receive a callback pointing into the returning frame. This
// covers callbacks reached through identifiers and aggregates, not only a
// lambda literal.
static bool contains_borrowed_capturing_function(
        BaseType* type,
        std::unordered_set<MembersContainer*>& visiting) {
    if (type == nullptr) return false;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr) return false;
    switch (canonical->kind()) {
        case BaseTypeKind::CapturingFunction: {
            auto* cap = canonical->as_capturing_func_type_unsafe();
            // Erased witnesses are handled at the direct return boundary; a
            // struct with an ordinary std::function field is not itself a
            // borrowed callback.
            if (!cap->capture_env) return false;
            std::unordered_set<MembersContainer*> static_visiting;
            return !type_satisfies_static_bound(cap->capture_env, static_visiting);
        }
        case BaseTypeKind::Array:
            return contains_borrowed_capturing_function(
                const_cast<BaseType*>(canonical->as_array_type_unsafe()->elem_type.getType()),
                visiting);
        case BaseTypeKind::Pointer:
            return contains_borrowed_capturing_function(
                const_cast<BaseType*>(canonical->as_pointer_type_unsafe()->type),
                visiting);
        case BaseTypeKind::Reference:
            return contains_borrowed_capturing_function(
                const_cast<BaseType*>(canonical->as_reference_type_unsafe()->type),
                visiting);
        case BaseTypeKind::Generic: {
            auto* gen = canonical->as_generic_type_unsafe();
            for (auto& arg : gen->types) {
                if (contains_borrowed_capturing_function(
                        const_cast<BaseType*>(arg.getType()), visiting)) return true;
            }
            break;
        }
        default:
            break;
    }
    auto* container = canonical->get_members_container();
    if (container == nullptr) return false;
    if (!visiting.insert(container).second) return false;
    for (auto* member : container->variables()) {
        if (member->kind() == ASTNodeKind::StructMember) {
            auto* field = member->as_struct_member_unsafe();
            if (contains_borrowed_capturing_function(
                    const_cast<BaseType*>(field->type.getType()), visiting)) {
                visiting.erase(container);
                return true;
            }
        } else if (member->kind() == ASTNodeKind::VariantMember) {
            auto* variant = member->as_variant_member_unsafe();
            for (auto& entry : variant->values) {
                if (entry.second && contains_borrowed_capturing_function(
                        const_cast<BaseType*>(entry.second->type.getType()), visiting)) {
                    visiting.erase(container);
                    return true;
                }
            }
        }
    }
    visiting.erase(container);
    return false;
}

// Does this type contain a callback whose capture witness has been erased by
// an alias or by-value parameter? A safe API with such a parameter cannot
// prove where the callback points, so a tainted (unsafe-created,
// frame-borrowing) callback must not cross into it.
static bool contains_erased_capturing_function(
        BaseType* type,
        std::unordered_set<MembersContainer*>& visiting) {
    if (type == nullptr) return false;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr) return false;
    switch (canonical->kind()) {
        case BaseTypeKind::CapturingFunction:
            return canonical->as_capturing_func_type_unsafe()->capture_env == nullptr;
        case BaseTypeKind::Array:
            return contains_erased_capturing_function(
                const_cast<BaseType*>(canonical->as_array_type_unsafe()->elem_type.getType()),
                visiting);
        case BaseTypeKind::Pointer:
            return contains_erased_capturing_function(
                const_cast<BaseType*>(canonical->as_pointer_type_unsafe()->type), visiting);
        case BaseTypeKind::Reference:
            return contains_erased_capturing_function(
                const_cast<BaseType*>(canonical->as_reference_type_unsafe()->type), visiting);
        case BaseTypeKind::Generic: {
            auto* gen = canonical->as_generic_type_unsafe();
            // An unresolved type parameter has no visible capture witness. A
            // safe generic API may store or erase the callback, so treat it as
            // an erased boundary for taint purposes.
            if (gen->referenced != nullptr && gen->referenced->linked != nullptr &&
                gen->referenced->linked->kind() == ASTNodeKind::GenericTypeParam) {
                return true;
            }
            for (auto& arg : gen->types) {
                if (contains_erased_capturing_function(
                        const_cast<BaseType*>(arg.getType()), visiting)) return true;
            }
            break;
        }
        default:
            break;
    }
    auto* container = canonical->get_members_container();
    if (container == nullptr) return false;
    if (!visiting.insert(container).second) return false;
    for (auto* member : container->variables()) {
        if (member->kind() == ASTNodeKind::StructMember) {
            if (contains_erased_capturing_function(
                    const_cast<BaseType*>(member->as_struct_member_unsafe()->type.getType()),
                    visiting)) {
                visiting.erase(container);
                return true;
            }
        }
    }
    visiting.erase(container);
    return false;
}

static void verify_where_clause(TypeVerifier& verifier, FunctionCall* call) {
    auto func = call->safe_linked_func();
    if (!func || !func->where_clause) return;

    auto& diagnoser = verifier.diagnoser;

    for (auto& constraint : func->where_clause->constraints) {
        if (!constraint.param) continue;

        // Find the concrete type for this generic parameter
        BaseType* concrete_type = nullptr;

        auto param_parent = constraint.param->parent();

        if (param_parent && (param_parent->kind() == ASTNodeKind::GenericStructDecl ||
                            param_parent->kind() == ASTNodeKind::GenericUnionDecl)) {
            // The constrained parameter is from the struct/union
            // Get the concrete type from the receiver type
            if (call->parent_val->kind() == ValueKind::AccessChain) {
                auto chain = call->parent_val->as_access_chain_unsafe();
                if (chain->values.size() > 1) {
                    auto receiver_type = chain->values[chain->values.size() - 2]->getType();
                    if (receiver_type && receiver_type->kind() == BaseTypeKind::Generic) {
                        auto gen_type = receiver_type->as_generic_type_unsafe();
                        auto param_index = constraint.param->param_index;
                        if (param_index < gen_type->types.size()) {
                            concrete_type = gen_type->types[param_index];
                        }
                    }
                }
            }
        } else if (param_parent && param_parent->kind() == ASTNodeKind::GenericFuncDecl) {
            // The constrained parameter is from the function
            // Get the concrete type from the function call's generic list
            auto param_index = constraint.param->param_index;
            if (param_index < call->generic_list.size()) {
                concrete_type = call->generic_list[param_index];
            }
        } else if (param_parent && param_parent->kind() == ASTNodeKind::FunctionDecl) {
            // Generic parameters of a function are parented to the
            // FunctionDeclaration (the GenericFuncDecl wraps it). Re-infer
            // from the current argument types first: a `std::function`
            // variable may have gained a capture witness during type checking
            // after the call's generic list was formed.
            auto* master = param_parent->as_function_unsafe();
            auto* gen_parent = master->generic_parent;
            if (gen_parent != nullptr && gen_parent->kind() == ASTNodeKind::GenericFuncDecl) {
                auto param_index = constraint.param->param_index;
                concrete_type = infer_generic_arg_from_call(master, call, constraint.param);
                if (concrete_type == nullptr && param_index < call->generic_list.size()) {
                    concrete_type = call->generic_list[param_index];
                }
            }
        }

        // If we couldn't find the concrete type, skip
        if (!concrete_type) continue;

        // Skip if concrete type is still a generic type parameter
        // (we're inside a generic context and T is not yet resolved)
        auto linked = concrete_type->get_direct_linked_node();
        if (linked && linked->kind() == ASTNodeKind::GenericTypeParam) {
            continue; // TODO: handle when T is still generic
        }

        // Lifetime bounds on a type parameter. `T: 'static` is the thread
        // submission boundary: a reference that can point into the caller's
        // stack cannot outlive the new thread.
        for (auto& lifetime_bound : constraint.lifetime_bounds) {
            std::unordered_set<MembersContainer*> static_visiting;
            if (is_static_lifetime(lifetime_bound) &&
                !type_satisfies_static_bound(concrete_type, static_visiting)) {
                diagnoser.error(call).with_code("SAFE-LIFE-004")
                    << "type '" << concrete_type->representation()
                    << "' does not satisfy where clause constraint '"
                    << constraint.param_name << " : 'static'";
            }
        }

        // Check each trait constraint
        for (auto& trait_type : constraint.constraints) {
            auto trait_node = trait_type->get_direct_linked_node();
            if (!trait_node ||
                (trait_node->kind() != ASTNodeKind::InterfaceDecl &&
                 trait_node->kind() != ASTNodeKind::GenericInterfaceDecl)) {
                continue;
            }

            auto interface_def = trait_node->kind() == ASTNodeKind::InterfaceDecl
                ? trait_node->as_interface_def_unsafe()
                : trait_node->as_gen_interface_decl_unsafe()->master_impl;
            if (interface_def == nullptr) continue;

            const auto early_name = interface_def->name_view();
            if (early_name == chem::string_view("Fn") ||
                early_name == chem::string_view("FnMut") ||
                early_name == chem::string_view("FnOnce")) {
                BaseType* source_canonical = concrete_type->canonical();
                CaptureCallKind source_kind = CaptureCallKind::Fn;
                if (source_canonical != nullptr &&
                    source_canonical->kind() == BaseTypeKind::CapturingFunction) {
                    source_kind = source_canonical->as_capturing_func_type_unsafe()->call_kind_value();
                }
                const bool callable =
                    source_canonical != nullptr &&
                    (source_canonical->kind() == BaseTypeKind::Function ||
                     source_canonical->kind() == BaseTypeKind::CapturingFunction);
                bool kind_ok = callable;
                if (callable) {
                    if (early_name == chem::string_view("Fn")) {
                        kind_ok = source_kind == CaptureCallKind::Fn;
                    } else if (early_name == chem::string_view("FnMut")) {
                        kind_ok = source_kind == CaptureCallKind::Fn ||
                                  source_kind == CaptureCallKind::FnMut;
                    }
                }
                if (!kind_ok) {
                    diagnoser.error(call).with_code("SAFE-MOVE-002")
                        << "type '" << concrete_type->representation()
                        << "' does not satisfy callable bound '"
                        << constraint.param_name << " : "
                        << trait_type->representation() << "'";
                }
                continue;
            }

            if (is_zeroable_interface(interface_def)) {
                std::unordered_set<MembersContainer*> visiting;
                if (!zeroable_type_satisfied(verifier, concrete_type, interface_def, visiting)) {
                    diagnoser.error(call).with_code("SAFE-ZERO-001")
                        << "type '" << concrete_type->representation()
                        << "' is not Zeroable (zero-initialization is not valid for it)";
                }
                continue;
            }

            // Copy is opt-in for user-defined types: a struct/union/variant
            // satisfies it only with an explicit `impl Copy`. Primitive types,
            // pointers, references and functions are built-in Copy, and arrays
            // are Copy when their element type is. Types with a destructor are
            // never Copy (the explicit impl is rejected elsewhere).
            if (interface_def->interface_bits.has(InterfaceBits::COPY_BIT)) {
                auto container = concrete_type->get_members_container();
                bool satisfied = true;
                bool has_destructor = container && container->has_destructor();
                if (container) {
                    satisfied = verifier.index.get_impl(interface_def, container) != nullptr;
                } else if (concrete_type->kind() == BaseTypeKind::Array) {
                    auto* element = const_cast<BaseType*>(concrete_type->as_array_type_unsafe()->elem_type.getType());
                    auto* element_container = element ? element->get_members_container() : nullptr;
                    if (element_container) {
                        satisfied = verifier.index.get_impl(interface_def, element_container) != nullptr;
                        has_destructor = element_container->has_destructor();
                    }
                }
                if (!satisfied) {
                    if (has_destructor) {
                        // A destructor-bearing value can never be trivially
                        // copied; this was already a hard error.
                        diagnoser.error(call) << "type '" << concrete_type->representation()
                            << "' does not satisfy where clause constraint '"
                            << constraint.param_name << " : "
                            << trait_type->representation() << "'";
                    } else {
                        // Copy is opt-in: a trivially copyable user type still
                        // has to declare it, so a later move/borrow checker can
                        // rely on the marker.
                        diagnoser.error(call).with_code("SAFE-COPY-001")
                            << "type '" << concrete_type->representation()
                            << "' is not declared Copy; add `impl Copy for "
                            << concrete_type->representation() << "`";
                    }
                }
                continue;
            }

            // Send/Sync are auto traits derived structurally from fields.
            // An explicit `unsafe impl Send/Sync` overrides the structural
            // derivation (the safety responsibility is on the impl author).
            if (interface_def->interface_bits.has(InterfaceBits::SEND_BIT) ||
                interface_def->interface_bits.has(InterfaceBits::SYNC_BIT)) {
                auto container = concrete_type->get_members_container();
                auto* for_ = container != nullptr
                    ? (ASTAny*) container : (ASTAny*) concrete_type->canonical();
                TypeVerifierAutoTraitContext auto_trait_context(verifier);
                if (container != nullptr && container->generic_parent != nullptr) {
                    bool negative = false;
                    for (auto* candidate : verifier.index.generic_negative_impls_for(
                             (ASTNode*) container->generic_parent,
                             (ASTNode*) interface_def)) {
                        if (generic_negative_impl_applies(verifier, candidate, concrete_type,
                                                          &auto_trait_context)) {
                            negative = true;
                            break;
                        }
                    }
                    if (negative) {
                        diagnoser.error(call) << "type '" << concrete_type->representation()
                            << "' is declared !"
                            << (interface_def->interface_bits.has(InterfaceBits::SEND_BIT) ? "Send" : "Sync");
                        continue;
                    }
                }
                if (verifier.index.has_negative_impl(interface_def, for_)) {
                    diagnoser.error(call) << "type '" << concrete_type->representation()
                        << "' is declared !"
                        << (interface_def->interface_bits.has(InterfaceBits::SEND_BIT) ? "Send" : "Sync");
                    continue;
                }
                if (container != nullptr &&
                    verifier.index.get_impl(interface_def, container) != nullptr) {
                    continue;
                }
                bool generic_positive = false;
                if (container != nullptr && container->generic_parent != nullptr) {
                    for (auto* candidate : verifier.index.generic_impls_for(
                             (ASTNode*) container->generic_parent)) {
                        auto* candidate_iface = const_cast<BaseType*>(
                            candidate->master_impl->interface_type.getType());
                        auto* candidate_node = candidate_iface
                            ? candidate_iface->get_direct_linked_node() : nullptr;
                        if (candidate_node != (ASTNode*) interface_def) continue;
                        if (generic_negative_impl_applies(verifier, candidate, concrete_type,
                                                          &auto_trait_context)) {
                            generic_positive = true;
                            break;
                        }
                    }
                }
                if (generic_positive) continue;
                std::unordered_set<MembersContainer*> visiting;
                const auto kind = interface_def->interface_bits.has(InterfaceBits::SEND_BIT)
                    ? AutoTraitKind::Send : AutoTraitKind::Sync;
                if (!type_satisfies_auto_trait(concrete_type, kind, visiting,
                                               &verifier.index,
                                               (ASTNode*) verifier.coreNodes.send_interface,
                                               (ASTNode*) verifier.coreNodes.sync_interface,
                                               &auto_trait_context)) {
                    diagnoser.error(call) << "type '" << concrete_type->representation()
                        << "' does not satisfy where clause constraint '"
                        << constraint.param_name << " : "
                        << trait_type->representation()
                        << "' (" << (kind == AutoTraitKind::Send ? "Send" : "Sync")
                        << " is derived from all fields; raw pointers are neither)";
                }
                continue;
            }

            if (interface_def->interface_bits.has(InterfaceBits::UNPIN_BIT)) {
                std::unordered_set<MembersContainer*> visiting;
                TypeVerifierAutoTraitContext auto_trait_context(verifier);
                if (!type_satisfies_unpin(concrete_type, visiting, &verifier.index,
                                          (ASTNode*) interface_def,
                                          &auto_trait_context)) {
                    diagnoser.error(call) << "type '" << concrete_type->representation()
                        << "' does not satisfy where clause constraint '"
                        << constraint.param_name << " : "
                        << trait_type->representation()
                        << "' (a PhantomPinned field makes it !Unpin)";
                }
                continue;
            }

            // Copy implies Clone: a Copy type is trivially cloneable even
            // without an explicit `impl Clone`.
            if (interface_def->interface_bits.has(InterfaceBits::CLONE_BIT)) {
                auto container = concrete_type->get_members_container();
                if (container != nullptr && verifier.coreNodes.copy_interface != nullptr &&
                   verifier.index.get_impl(verifier.coreNodes.copy_interface, container) != nullptr) {
                    continue;
                }
            }

            // Default is satisfied by a zero-argument constructor (`make`).
            // Primitive types are default-initialized trivially.
            if (interface_def->interface_bits.has(InterfaceBits::DEFAULT_BIT)) {
                auto container = concrete_type->get_members_container();
                if (container == nullptr || container->default_constructor_func() != nullptr) {
                    continue;
                }
            }

            const auto interface_name = interface_def->name_view();
            if (interface_name == chem::string_view("Fn") ||
                interface_name == chem::string_view("FnMut") ||
                interface_name == chem::string_view("FnOnce")) {
                BaseType* source_canonical = concrete_type->canonical();
                CaptureCallKind source_kind = CaptureCallKind::Fn;
                if (source_canonical != nullptr &&
                    source_canonical->kind() == BaseTypeKind::CapturingFunction) {
                    source_kind = source_canonical->as_capturing_func_type_unsafe()->call_kind_value();
                }
                const bool callable =
                    source_canonical != nullptr &&
                    (source_canonical->kind() == BaseTypeKind::Function ||
                     source_canonical->kind() == BaseTypeKind::CapturingFunction);
                bool kind_ok = callable;
                if (callable) {
                    if (interface_name == chem::string_view("Fn")) {
                        kind_ok = source_kind == CaptureCallKind::Fn;
                    } else if (interface_name == chem::string_view("FnMut")) {
                        kind_ok = source_kind == CaptureCallKind::Fn ||
                                  source_kind == CaptureCallKind::FnMut;
                    }
                }
                if (!kind_ok) {
                    diagnoser.error(call).with_code("SAFE-MOVE-002")
                        << "type '" << concrete_type->representation()
                        << "' does not satisfy callable bound '"
                        << constraint.param_name << " : "
                        << trait_type->representation() << "'";
                }
                continue;
            }

            // For other interface constraints: check implementations index
            auto container = concrete_type->get_members_container();
            if (!container) continue; // primitive types satisfy all traits

            auto impl = verifier.index.get_impl(interface_def, container);
            if (!impl) {
                diagnoser.error(call) << "type '" << concrete_type->representation()
                    << "' does not satisfy where clause constraint '"
                    << constraint.param_name << " : "
                    << trait_type->representation() << "'";
            }
        }
    }
}

// Collect every local declaration (and parameter) that may live in an async
// frame. Nested lambda/function bodies are separate frames; their captured
// values still appear in the enclosing local's type.
class AsyncFrameTypeCollector : public RecursiveVisitor<AsyncFrameTypeCollector> {
public:
    std::vector<BaseType*> types;

    void VisitVarInitStmt(VarInitStatement* init) {
        if (init != nullptr && init->known_type() != nullptr) {
            types.push_back(init->known_type());
        }
    }

    void VisitLambdaFunction(LambdaFunction*) {}
    void VisitFunctionDecl(FunctionDeclaration*) {}
};


static Value* unwrap_capture_value(Value* value);

static bool is_future_handle_ast_type(BaseType* type) {
    if (type == nullptr) return false;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr) return false;
    if (canonical->kind() == BaseTypeKind::Generic) {
        auto* gen = canonical->as_generic_type_unsafe();
        if (gen->referenced == nullptr || gen->referenced->linked == nullptr) {
            return false;
        }
        ASTNode* linked = gen->referenced->linked;
        if (linked->kind() == ASTNodeKind::GenericStructDecl) {
            auto* master = linked->as_gen_struct_def_unsafe()->master_impl;
            return master != nullptr &&
                   master->name_view() == chem::string_view("FutureHandle");
        }
        if (linked->kind() != ASTNodeKind::StructDecl) {
            return false;
        }
        return linked->as_struct_def_unsafe()->name_view() ==
               chem::string_view("FutureHandle");
    }
    auto* container = canonical->get_members_container();
    return container != nullptr && container->kind() == ASTNodeKind::StructDecl &&
           container->as_struct_def_unsafe()->name_view() ==
               chem::string_view("FutureHandle");
}

static GenericType* future_handle_generic(BaseType* type) {
    if (type == nullptr) return nullptr;
    BaseType* direct = type->kind() == BaseTypeKind::Generic
                           ? type
                           : type->canonical();
    if (direct == nullptr || direct->kind() != BaseTypeKind::Generic) return nullptr;
    auto* gen = direct->as_generic_type_unsafe();
    if (!is_future_handle_ast_type(direct)) return nullptr;
    return gen;
}

static bool future_handle_missing_lifetime(BaseType* type) {
    if (!is_future_handle_ast_type(type)) return false;
    auto* gen = future_handle_generic(type);
    // A linked/canonical FutureHandle has already lost its lifetime args; it
    // can only be the legacy spelling without a lifetime.
    return gen == nullptr || gen->lifetime_args.empty();
}

static bool future_handle_has_nonstatic_lifetime(BaseType* type) {
    if (!is_future_handle_ast_type(type)) return false;
    auto* gen = future_handle_generic(type);
    // Unknown/linked lifetime arguments are conservatively treated as borrows.
    if (gen == nullptr) return true;
    for (chem::string_view lifetime : gen->lifetime_args) {
        if (lifetime.empty()) continue;
        if (lifetime != "static" && lifetime != "'static") return true;
    }
    return false;
}

static bool contains_future_handle_ast_type(
        BaseType* type, std::unordered_set<BaseType*>& visiting, unsigned depth = 0) {
    if (type == nullptr || depth > 8) return false;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr || !visiting.insert(canonical).second) return false;
    if (is_future_handle_ast_type(canonical)) return true;
    if (canonical->kind() == BaseTypeKind::Reference) {
        // A safe reference to a borrowed future can be retained by a callee
        // just as easily as the handle itself. Raw pointers are deliberately
        // not followed: observing the pointee still requires `unsafe`.
        return contains_future_handle_ast_type(
            const_cast<BaseType*>(canonical->as_reference_type_unsafe()->type),
            visiting, depth + 1);
    }
    if (canonical->kind() == BaseTypeKind::Array) {
        return contains_future_handle_ast_type(
            const_cast<BaseType*>(canonical->as_array_type_unsafe()->elem_type.getType()),
            visiting, depth + 1);
    }
    if (canonical->kind() == BaseTypeKind::Generic) {
        auto* gen = canonical->as_generic_type_unsafe();
        for (auto& arg : gen->types) {
            if (contains_future_handle_ast_type(
                    const_cast<BaseType*>(arg.getType()), visiting, depth + 1)) {
                return true;
            }
        }
    }
    if (canonical->kind() == BaseTypeKind::CapturingFunction) {
        auto* cap = canonical->as_capturing_func_type_unsafe();
        if (cap->capture_env) {
            return contains_future_handle_ast_type(
                const_cast<BaseType*>(cap->capture_env.getType()), visiting, depth + 1);
        }
        return false;
    }
    auto* container = canonical->get_members_container();
    if (container == nullptr) return false;
    for (BaseDefMember* member : container->variables()) {
        if (member == nullptr) continue;
        if (member->kind() == ASTNodeKind::StructMember) {
            auto* field = member->as_struct_member_unsafe();
            if (field != nullptr && contains_future_handle_ast_type(
                    const_cast<BaseType*>(field->type.getType()), visiting, depth + 1)) {
                return true;
            }
        } else if (member->kind() == ASTNodeKind::VariantMember) {
            auto* variant = member->as_variant_member_unsafe();
            if (variant != nullptr) {
                for (auto& entry : variant->values) {
                    auto* param = entry.second;
                    if (param != nullptr && contains_future_handle_ast_type(
                            const_cast<BaseType*>(param->type.getType()),
                            visiting, depth + 1)) {
                        return true;
                    }
                }
            }
        }
    }
    return false;
}

static bool contains_future_handle_ast_type(BaseType* type) {
    std::unordered_set<BaseType*> visiting;
    return contains_future_handle_ast_type(type, visiting);
}

/**
 * Like `contains_future_handle_ast_type`, but only follows storage that a
 * value actually carries: fields, pointers, arrays and variant payloads. It
 * deliberately does not treat a generic argument as a stored future. This
 * distinguishes an inspectable `Holder<FutureHandle>` from an opaque
 * `Opaque<FutureHandle>` whose representation is a `*mut void`.
 */
static bool contains_future_handle_storage_ast_type(
        BaseType* type, std::unordered_set<BaseType*>& visiting,
        unsigned depth = 0) {
    if (type == nullptr || depth > 8) return false;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr || !visiting.insert(canonical).second) return false;
    if (is_future_handle_ast_type(canonical)) return true;
    switch (canonical->kind()) {
        case BaseTypeKind::Reference:
            return contains_future_handle_storage_ast_type(
                const_cast<BaseType*>(canonical->as_reference_type_unsafe()->type),
                visiting, depth + 1);
        case BaseTypeKind::Pointer:
            return contains_future_handle_storage_ast_type(
                const_cast<BaseType*>(canonical->as_pointer_type_unsafe()->type),
                visiting, depth + 1);
        case BaseTypeKind::Array:
            return contains_future_handle_storage_ast_type(
                const_cast<BaseType*>(canonical->as_array_type_unsafe()->elem_type.getType()),
                visiting, depth + 1);
        case BaseTypeKind::CapturingFunction: {
            auto* cap = canonical->as_capturing_func_type_unsafe();
            return cap->capture_env && contains_future_handle_storage_ast_type(
                const_cast<BaseType*>(cap->capture_env.getType()),
                visiting, depth + 1);
        }
        case BaseTypeKind::Function:
            return false;
        default:
            break;
    }
    auto* container = canonical->get_members_container();
    if (container == nullptr) return false;
    for (BaseDefMember* member : container->variables()) {
        if (member == nullptr) continue;
        if (member->kind() == ASTNodeKind::StructMember) {
            auto* field = member->as_struct_member_unsafe();
            if (field != nullptr && contains_future_handle_storage_ast_type(
                    const_cast<BaseType*>(field->type.getType()),
                    visiting, depth + 1)) {
                return true;
            }
        } else if (member->kind() == ASTNodeKind::VariantMember) {
            auto* variant = member->as_variant_member_unsafe();
            if (variant != nullptr) {
                for (auto& entry : variant->values) {
                    auto* param = entry.second;
                    if (param != nullptr && contains_future_handle_storage_ast_type(
                            const_cast<BaseType*>(param->type.getType()),
                            visiting, depth + 1)) {
                        return true;
                    }
                }
            }
        }
    }
    return false;
}

static bool contains_future_handle_storage_ast_type(BaseType* type) {
    std::unordered_set<BaseType*> visiting;
    return contains_future_handle_storage_ast_type(type, visiting);
}

/**
 * Like `contains_future_handle_ast_type`, but an owning `FutureHandle<'static,T>`
 * (or an aggregate containing only static handles) does not make a callback
 * capture borrow. This is used by the capture-escape check; call contracts keep
 * the conservative all-handles form above.
 */
static bool contains_nonstatic_future_ast_type(
        BaseType* type, std::unordered_set<BaseType*>& visiting,
        unsigned depth = 0) {
    if (type == nullptr || depth > 8) return false;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr || !visiting.insert(canonical).second) return false;
    if (is_future_handle_ast_type(canonical)) {
        // A missing/legacy lifetime is conservatively borrowed; only an
        // explicit `'static` argument proves ownership.
        return future_handle_missing_lifetime(canonical) ||
               future_handle_has_nonstatic_lifetime(canonical);
    }
    if (canonical->kind() == BaseTypeKind::Reference) {
        return contains_nonstatic_future_ast_type(
            const_cast<BaseType*>(canonical->as_reference_type_unsafe()->type),
            visiting, depth + 1);
    }
    if (canonical->kind() == BaseTypeKind::Array) {
        return contains_nonstatic_future_ast_type(
            const_cast<BaseType*>(canonical->as_array_type_unsafe()->elem_type.getType()),
            visiting, depth + 1);
    }
    if (canonical->kind() == BaseTypeKind::Generic) {
        auto* gen = canonical->as_generic_type_unsafe();
        for (auto& arg : gen->types) {
            if (contains_nonstatic_future_ast_type(
                    const_cast<BaseType*>(arg.getType()), visiting, depth + 1)) {
                return true;
            }
        }
    }
    if (canonical->kind() == BaseTypeKind::CapturingFunction) {
        auto* cap = canonical->as_capturing_func_type_unsafe();
        if (cap->capture_env) {
            return contains_nonstatic_future_ast_type(
                const_cast<BaseType*>(cap->capture_env.getType()), visiting,
                depth + 1);
        }
        return false;
    }
    auto* container = canonical->get_members_container();
    if (container == nullptr) return false;
    for (BaseDefMember* member : container->variables()) {
        if (member == nullptr) continue;
        if (member->kind() == ASTNodeKind::StructMember) {
            auto* field = member->as_struct_member_unsafe();
            if (field != nullptr && contains_nonstatic_future_ast_type(
                    const_cast<BaseType*>(field->type.getType()), visiting,
                    depth + 1)) {
                return true;
            }
        } else if (member->kind() == ASTNodeKind::VariantMember) {
            auto* variant = member->as_variant_member_unsafe();
            if (variant != nullptr) {
                for (auto& entry : variant->values) {
                    auto* param = entry.second;
                    if (param != nullptr && contains_nonstatic_future_ast_type(
                            const_cast<BaseType*>(param->type.getType()), visiting,
                            depth + 1)) {
                        return true;
                    }
                }
            }
        }
    }
    return false;
}

static bool contains_nonstatic_future_ast_type(BaseType* type) {
    std::unordered_set<BaseType*> visiting;
    return contains_nonstatic_future_ast_type(type, visiting);
}

// Resolve a value that names a struct literal through any number of variable
// initializers. Used to inspect erased callback fields (`holder.callback`) whose
// static type no longer carries the lambda's real capture witness.
static StructValue* resolve_future_capture_struct_value(
        Value* value, std::unordered_set<ASTNode*>& visiting, unsigned depth = 0) {
    if (value == nullptr || depth > 8) return nullptr;
    value = unwrap_capture_value(value);
    if (value->val_kind() == ValueKind::StructValue) {
        return value->as_struct_value_unsafe();
    }
    if (!Value::isIdentifier(value->val_kind())) return nullptr;
    ASTNode* linked = value->as_identifier_unsafe()->linked;
    if (linked == nullptr || linked->kind() != ASTNodeKind::VarInitStmt) {
        return nullptr;
    }
    if (!visiting.insert(linked).second) return nullptr;
    return resolve_future_capture_struct_value(
        linked->as_var_init_unsafe()->value, visiting, depth + 1);
}

/**
 * Whether a callback value carries a future in its real capture environment.
 *
 * `contains_future_handle_ast_type` covers the common inferred/typed callback
 * whose capture witness is still present. An erased `std::function` field or a
 * direct lambda argument can lose that witness in the static type, so follow the
 * lambda capture list and struct-literal initializers as well.
 */
static bool value_captures_future_handle(
        Value* value, std::unordered_set<ASTNode*>& visiting,
        const std::unordered_set<VarInitStatement*>* tainted,
        unsigned depth = 0) {
    if (value == nullptr || depth > 8) return false;
    value = unwrap_capture_value(value);
    switch (value->val_kind()) {
        case ValueKind::LambdaFunc: {
            auto* lambda = value->as_lambda_func_unsafe();
            if (lambda->capture_env &&
                contains_nonstatic_future_ast_type(
                    const_cast<BaseType*>(lambda->capture_env.getType()))) {
                return true;
            }
            for (CapturedVariable* cap : lambda->captureList) {
                if (cap == nullptr) continue;
                BaseType* type = cap->known_type();
                if (type != nullptr && contains_nonstatic_future_ast_type(type)) {
                    return true;
                }
                ASTNode* linked = cap->linked;
                if (linked == nullptr || !visiting.insert(linked).second) continue;
                if (linked->kind() == ASTNodeKind::VarInitStmt) {
                    auto* captured_var = linked->as_var_init_unsafe();
                    if (tainted != nullptr &&
                        tainted->count(captured_var) != 0) {
                        return true;
                    }
                    if (value_captures_future_handle(
                            captured_var->value, visiting, tainted,
                            depth + 1)) {
                        return true;
                    }
                }
            }
            return false;
        }
        case ValueKind::Identifier: {
            ASTNode* linked = value->as_identifier_unsafe()->linked;
            if (linked == nullptr || linked->kind() != ASTNodeKind::VarInitStmt ||
                !visiting.insert(linked).second) {
                return false;
            }
            auto* var = linked->as_var_init_unsafe();
            if (tainted != nullptr) {
                // Initializer/assignment taint is recorded by the enclosing
                // statement visit; do not re-follow the initializer here or a
                // later clean assignment could not clear it.
                return tainted->count(var) != 0;
            }
            return value_captures_future_handle(
                var->value, visiting, tainted, depth + 1);
        }
        case ValueKind::AccessChain: {
            auto* chain = value->as_access_chain_unsafe();
            if (chain->values.empty()) return false;
            Value* base = chain->values[0];
            if (Value::isIdentifier(base->val_kind())) {
                ASTNode* linked = base->as_identifier_unsafe()->linked;
                if (linked != nullptr && linked->kind() == ASTNodeKind::VarInitStmt &&
                    tainted != nullptr &&
                    tainted->count(linked->as_var_init_unsafe()) != 0) {
                    // The whole holder may carry a tainted callback in any
                    // field; reject rather than identifying the wrong member.
                    return true;
                }
            }
            for (size_t i = 1; i < chain->values.size(); ++i) {
                StructValue* container = resolve_future_capture_struct_value(
                    base, visiting, depth + 1);
                if (container == nullptr) return false;
                Value* part = chain->values[i];
                if (part == nullptr || !Value::isIdentifier(part->val_kind())) {
                    return false;
                }
                const chem::string_view name =
                    part->as_identifier_unsafe()->value;
                auto it = container->values.find(name);
                if (it == container->values.end() || it->second.value == nullptr) {
                    return false;
                }
                if (i + 1 == chain->values.size()) {
                    return value_captures_future_handle(
                        it->second.value, visiting, tainted, depth + 1);
                }
                base = it->second.value;
            }
            return false;
        }
        case ValueKind::StructValue: {
            auto* struct_value = value->as_struct_value_unsafe();
            for (auto& entry : struct_value->values) {
                if (value_captures_future_handle(
                        entry.second.value, visiting, tainted, depth + 1)) {
                    return true;
                }
            }
            return false;
        }
        default:
            return false;
    }
}

static chem::string_view hrtb_bare_lifetime(chem::string_view lifetime);
static bool hrtb_is_binder(chem::string_view lifetime,
                           const std::vector<chem::string_view>& binders);

/** Resolve a callback value through a local initializer to its lambda body. */
static LambdaFunction* resolve_future_callback_lambda(
        Value* value, std::unordered_set<ASTNode*>& visiting,
        unsigned depth = 0) {
    if (value == nullptr || depth > 8) return nullptr;
    value = unwrap_capture_value(value);
    if (value->val_kind() == ValueKind::LambdaFunc) {
        return value->as_lambda_func_unsafe();
    }
    if (!Value::isIdentifier(value->val_kind())) return nullptr;
    ASTNode* linked = value->as_identifier_unsafe()->linked;
    if (linked == nullptr || linked->kind() != ASTNodeKind::VarInitStmt ||
        !visiting.insert(linked).second) {
        return nullptr;
    }
    return resolve_future_callback_lambda(
        linked->as_var_init_unsafe()->value, visiting, depth + 1);
}

/**
 * A capture-owning callback whose result is a FutureHandle with a free
 * lifetime may return a future borrowing its own capture environment. The
 * callback object can die before the future, and MIR cannot inspect the
 * erased capture representation, so the call site rejects it.
 */
static bool callback_returns_unproven_future(LambdaFunction* lambda) {
    if (lambda == nullptr || lambda->captureList.empty()) return false;
    BaseType* ret = const_cast<BaseType*>(lambda->returnType.getType());
    if (!is_future_handle_ast_type(ret)) return false;
    if (future_handle_missing_lifetime(ret)) return true;
    if (GenericType* gen = future_handle_generic(ret)) {
        for (chem::string_view lifetime : gen->lifetime_args) {
            const auto bare = hrtb_bare_lifetime(lifetime);
            if (bare.empty() || bare == "static") continue;
            if (!hrtb_is_binder(lifetime, lambda->binder_lifetimes)) {
                return true;
            }
        }
    }
    return false;
}

static bool value_captures_future_handle(
        Value* value,
        const std::unordered_set<VarInitStatement*>* tainted = nullptr) {
    std::unordered_set<ASTNode*> visiting;
    return value_captures_future_handle(value, visiting, tainted);
}

static bool is_namespace_named(ASTNode* node, const char* expected) {
    return node != nullptr && node->kind() == ASTNodeKind::NamespaceDecl &&
           node->as_namespace_unsafe()->name_view() ==
               chem::string_view(expected, std::strlen(expected));
}

// Only the actual library entry points may be treated as future consumers.
// Checking the immediate parent chain (async::*, async::test::*, std::thread::*,
// std::concurrent::*) avoids accepting a user-defined `std::spawn` or
// `concurrent::spawn` merely because its namespace contains an allowed word.
static bool in_future_library_namespace(FunctionDeclaration* callee) {
    ASTNode* parent = callee ? callee->parent() : nullptr;
    if (parent == nullptr) return false;
    if (is_namespace_named(parent, "async")) return true;
    ASTNode* grandparent = parent->parent();
    if (is_namespace_named(parent, "test") &&
        is_namespace_named(grandparent, "async")) {
        return true;
    }
    if (is_namespace_named(parent, "thread") &&
        is_namespace_named(grandparent, "std")) {
        return true;
    }
    if (is_namespace_named(parent, "concurrent") &&
        is_namespace_named(grandparent, "std")) {
        return true;
    }
    return false;
}

static bool is_future_consumer_decl(FunctionDeclaration* callee) {
    if (callee == nullptr || !in_future_library_namespace(callee)) return false;
    chem::string_view name = callee->generic_parent != nullptr
                                 ? callee->generic_parent->name_view()
                                 : callee->name_view();
    std::string_view n(name.data(), name.size());
    for (const char* marker : {"__cfg_", "__cgs__"}) {
        const size_t at = n.find(marker);
        if (at != std::string_view::npos) n = n.substr(0, at);
    }
    return n == "block_on" || n == "block_on_send" || n == "block_on_timeout" ||
           n == "spawn" || n == "spawn_void" || n == "spawn_closure" ||
           n == "spawn_send" || n == "spawn_send_handle" ||
           n == "spawn_local";
}

static FunctionDeclaration* future_call_callee(FunctionCall* call) {
    if (call == nullptr || call->parent_val == nullptr) return nullptr;
    FunctionDeclaration* callee = call->safe_linked_func();
    if (callee != nullptr) return callee;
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

enum class ClosureCallKind : uint8_t { Fn, FnMut, FnOnce };

static bool closure_marker_named(CapturingFunctionType* cap, const char* name) {
    if (cap == nullptr || !cap->capture_env) return false;
    BaseType* env = cap->capture_env->canonical();
    if (env == nullptr) return false;
    auto* container = env->get_members_container();
    if (container == nullptr) {
        return env->representation().find(name) != std::string::npos;
    }
    if (container->kind() == ASTNodeKind::StructDecl) {
        return container->as_struct_def_unsafe()->name_view() ==
               chem::string_view(name, std::strlen(name));
    }
    if (container->kind() == ASTNodeKind::GenericStructDecl) {
        auto* master = container->as_gen_struct_def_unsafe()->master_impl;
        return master != nullptr &&
               master->name_view() == chem::string_view(name, std::strlen(name));
    }
    // A typealias instantiation can leave the marker as an unlinked named type.
    return env->representation().find(name) != std::string::npos;
}

static ClosureCallKind closure_call_kind(BaseType* type) {
    BaseType* canonical = type ? type->canonical() : nullptr;
    auto* cap = canonical ? canonical->get_cap_func_type() : nullptr;
    if (cap == nullptr) return ClosureCallKind::Fn;
    switch (cap->call_kind_value()) {
        case CaptureCallKind::FnOnce: return ClosureCallKind::FnOnce;
        case CaptureCallKind::FnMut: return ClosureCallKind::FnMut;
        default: return ClosureCallKind::Fn;
    }
}

static Value* unwrap_closure_receiver(Value* value) {
    while (value != nullptr) {
        if (value->val_kind() == ValueKind::UnsafeValue) {
            value = static_cast<UnsafeValue*>(value)->getValue();
        } else if (value->val_kind() == ValueKind::CastedValue) {
            value = value->as_casted_value_unsafe()->value;
        } else if (value->val_kind() == ValueKind::AccessChain &&
                   value->as_access_chain_unsafe()->values.size() == 1) {
            value = value->as_access_chain_unsafe()->values[0];
        } else {
            break;
        }
    }
    return value;
}

static void verify_closure_call_kind(TypeVerifier& verifier, FunctionCall* call) {
    if (call == nullptr || call->parent_val == nullptr || verifier.is_unsafe) return;
    const ClosureCallKind kind = closure_call_kind(call->parent_val->getType());
    if (kind == ClosureCallKind::Fn) return;
    BaseType* receiver_type = call->parent_val->getType();
    BaseType* receiver_canonical = receiver_type ? receiver_type->canonical() : nullptr;
    if (kind == ClosureCallKind::FnOnce) {
        if (receiver_canonical != nullptr &&
            receiver_canonical->kind() == BaseTypeKind::Reference) {
            verifier.diagnoser.error(call->parent_val).with_code("SAFE-MOVE-003")
                << "cannot call a FnOnce callback through a reference; move the callback into the call";
            return;
        }
        return;
    }
    // FnMut needs a mutable receiver. Check a direct local binding and a
    // receiver chain (for example `holder.callback()` or `self.callback()`),
    // because a `const`/immutable parent cannot provide mutable capture state.
    Value* receiver = unwrap_closure_receiver(call->parent_val);
    if (receiver != nullptr && receiver->val_kind() == ValueKind::Identifier) {
        ASTNode* linked = receiver->as_identifier_unsafe()->linked;
        if (linked != nullptr && linked->kind() == ASTNodeKind::VarInitStmt &&
            linked->as_var_init_unsafe()->is_const()) {
            verifier.diagnoser.error(call->parent_val).with_code("SAFE-MOVE-003")
                << "calling a FnMut callback requires a mutable receiver";
            return;
        }
    }
    if (call->parent_val->val_kind() == ValueKind::AccessChain) {
        auto* chain = call->parent_val->as_access_chain_unsafe();
        if (chain->values.size() >= 2 &&
            !check_chain_mutability(verifier, chain->values,
                                    (int)chain->values.size() - 2)) {
            verifier.diagnoser.error(call->parent_val).with_code("SAFE-MOVE-003")
                << "calling a FnMut callback requires a mutable receiver";
        }
    }
}

static LambdaFunction* lambda_value(Value* value) {
    while (value != nullptr) {
        if (value->val_kind() == ValueKind::UnsafeValue) {
            value = static_cast<UnsafeValue*>(value)->getValue();
        } else if (value->val_kind() == ValueKind::CastedValue) {
            value = value->as_casted_value_unsafe()->value;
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

static void mark_lambda_target(Value* value, BaseType* target) {
    LambdaFunction* lambda = lambda_value(value);
    if (lambda == nullptr || target == nullptr) return;
    if (lambda->inferred_capture_target) return;
    lambda->capture_target_once = closure_call_kind(target) == ClosureCallKind::FnOnce;
}

static bool is_safe_future_consumer(TypeVerifier& verifier,
                                    FunctionDeclaration* callee,
                                    unsigned depth = 0);

static Value* unwrap_future_consumer_argument(Value* value) {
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
    return value;
}

/**
 * Syntactic body check for a user-defined future consumer.
 *
 * A safe function with a FutureHandle parameter may be called when its body
 * only forwards that parameter to a known consumer (`block_on`/`spawn*`) or to
 * another function that passes this same check. Any other use could retain the
 * handle (return, field/global store, callback capture, unknown callee), so it
 * is rejected. This is deliberately conservative; it never accepts an
 * unproven storing wrapper.
 */
class FutureConsumerContract final : public RecursiveVisitor<FutureConsumerContract> {
public:
    TypeVerifier& verifier;
    const std::unordered_set<ASTNode*>& targets;
    std::unordered_set<Value*> allowed_arguments;
    /**
     * Local variables that provably hold the same future (or another alias of
     * it). They may be forwarded to a sink, but not returned, stored, or
     * captured. This accepts `var local = h; block_on(local)` without opening
     * the retaining-wrapper hole.
     */
    std::unordered_set<ASTNode*> aliases;
    bool ok = true;

    FutureConsumerContract(TypeVerifier& verifier,
                           const std::unordered_set<ASTNode*>& targets)
        : verifier(verifier), targets(targets) {}

    bool is_tracked_identifier(Value* value) const {
        value = unwrap_future_consumer_argument(value);
        if (value == nullptr || value->val_kind() != ValueKind::Identifier) {
            return false;
        }
        ASTNode* linked = value->as_identifier_unsafe()->linked;
        return targets.count(linked) != 0 || aliases.count(linked) != 0;
    }

    bool is_target_identifier(Value* value) const {
        return is_tracked_identifier(value);
    }

    bool mark_alias(Value* value, ASTNode* declaration) {
        if (declaration == nullptr) return false;
        Value* unwrapped = unwrap_future_consumer_argument(value);
        if (!is_tracked_identifier(unwrapped)) return false;
        if (unwrapped != nullptr && unwrapped->val_kind() == ValueKind::Identifier) {
            allowed_arguments.insert(unwrapped);
        }
        aliases.insert(declaration);
        return true;
    }

    void VisitVarInitStmt(VarInitStatement* init) {
        if (init != nullptr && init->value != nullptr) {
            mark_alias(init->value, init);
        }
        RecursiveVisitor<FutureConsumerContract>::VisitVarInitStmt(init);
    }

    void VisitAssignmentStmt(AssignStatement* assign) {
        if (assign != nullptr && assign->value != nullptr &&
            assign->assOp == Operation::Assignment && assign->lhs != nullptr) {
            Value* lhs = unwrap_future_consumer_argument(assign->lhs);
            if (lhs != nullptr && lhs->val_kind() == ValueKind::Identifier) {
                ASTNode* linked = lhs->as_identifier_unsafe()->linked;
                if (linked != nullptr && linked->kind() == ASTNodeKind::VarInitStmt) {
                    mark_alias(assign->value, linked);
                }
            }
        }
        RecursiveVisitor<FutureConsumerContract>::VisitAssignmentStmt(assign);
    }

    void VisitFunctionCall(FunctionCall* call) {
        if (call == nullptr) return;
        FunctionDeclaration* callee = call->safe_linked_func();
        const bool sink = callee != nullptr &&
            (is_future_consumer_decl(callee) ||
             is_safe_future_consumer(verifier, callee));
        for (Value* arg : call->values) {
            if (!is_target_identifier(arg)) continue;
            Value* unwrapped = unwrap_future_consumer_argument(arg);
            if (sink) {
                allowed_arguments.insert(unwrapped);
            } else {
                ok = false;
            }
        }
        RecursiveVisitor<FutureConsumerContract>::VisitFunctionCall(call);
    }

    void VisitVariableIdentifier(VariableIdentifier* id) {
        if (id != nullptr &&
            (targets.count(id->linked) != 0 || aliases.count(id->linked) != 0) &&
            allowed_arguments.find(id) == allowed_arguments.end()) {
            ok = false;
        }
        RecursiveVisitor<FutureConsumerContract>::VisitVariableIdentifier(id);
    }

    void VisitLambdaFunction(LambdaFunction* lambda) {
        if (lambda != nullptr) {
            for (CapturedVariable* cap : lambda->captureList) {
                if (cap != nullptr &&
                    (targets.count(cap->linked) != 0 ||
                     aliases.count(cap->linked) != 0)) {
                    ok = false;
                }
            }
        }
        RecursiveVisitor<FutureConsumerContract>::VisitLambdaFunction(lambda);
    }

    void VisitUnsafeBlock(UnsafeBlock* block) {
        // A safe consumer must not hide the future in an unsafe operation or
        // call an unsafe sink; the caller cannot see that boundary.
        ok = false;
        RecursiveVisitor<FutureConsumerContract>::VisitUnsafeBlock(block);
    }
};

static bool is_safe_future_consumer(TypeVerifier& verifier,
                                    FunctionDeclaration* callee,
                                    unsigned depth) {
    if (callee == nullptr || depth > 8 || !callee->body.has_value()) {
        return false;
    }
    const auto cached = verifier.future_consumer_cache.find(callee);
    if (cached != verifier.future_consumer_cache.end()) {
        return cached->second;
    }
    if (!verifier.future_consumer_checking.insert(callee).second) {
        // A forwarding cycle has no proven terminating consumer.
        return false;
    }
    std::unordered_set<ASTNode*> targets;
    for (FunctionParam* param : callee->params) {
        if (param == nullptr || param->type == nullptr) continue;
        if (contains_future_handle_ast_type(
                const_cast<BaseType*>(param->type.getType()))) {
            targets.insert(param);
        }
    }
    bool ok = false;
    if (!targets.empty()) {
        // A future-returning function already satisfies the caller contract;
        // it is not a terminal consumer. Requiring a non-future result keeps
        // this check focused on functions that must release the input.
        BaseType* result = const_cast<BaseType*>(callee->returnType.getType());
        if (!contains_future_handle_ast_type(result)) {
            FutureConsumerContract contract(verifier, targets);
            contract.VisitScope(&*callee->body);
            ok = contract.ok;
        }
    }
    verifier.future_consumer_checking.erase(callee);
    verifier.future_consumer_cache[callee] = ok;
    return ok;
}

static void verify_future_argument_contract(TypeVerifier& verifier,
                                            FunctionCall* call) {
    if (call == nullptr || call->values.empty() || verifier.is_unsafe) return;
    // Capture-owning callbacks can hide their environment behind std::function.
    // If such a callback returns a FutureHandle with a free lifetime, the result
    // may borrow the callback's captured storage, which dies with the callback.
    std::unordered_set<ASTNode*> callback_visiting;
    for (Value* arg : call->values) {
        LambdaFunction* lambda =
            resolve_future_callback_lambda(arg, callback_visiting);
        if (callback_returns_unproven_future(lambda)) {
            verifier.diagnoser.error(arg).with_code("SAFE-BORROW-099")
                << "a capturing callback returning FutureHandle must use 'static or a higher-ranked lifetime; its result may borrow the callback's captured storage";
            return;
        }
    }
    FunctionDeclaration* callee = future_call_callee(call);
    BaseType* result_type = const_cast<BaseType*>(call->getType());
    const bool result_carries = contains_future_handle_ast_type(result_type);
    if (result_carries && callee != nullptr && !callee->is_unsafe() &&
        !callee->is_async() && !is_future_consumer_decl(callee) &&
        !is_safe_future_consumer(verifier, callee) &&
        !contains_future_handle_storage_ast_type(result_type)) {
        verifier.diagnoser.error(call).with_code("SAFE-LIFE-005")
            << "a safe function returns a type-erased container that may hold a FutureHandle; expose the future in the container's fields or return it directly";
        return;
    }
    if (callee != nullptr && (callee->is_async() || callee->is_unsafe() ||
                              is_future_consumer_decl(callee) ||
                              is_safe_future_consumer(verifier, callee))) {
        return;
    }
    if (result_carries) return;
    for (Value* arg : call->values) {
        Value* value = unwrap_capture_value(arg);
        if (value == nullptr) continue;
        BaseType* type = const_cast<BaseType*>(value->getType());
        if (!contains_future_handle_ast_type(type) &&
            !value_captures_future_handle(value, &verifier.future_capture_locals)) {
            continue;
        }
        verifier.diagnoser.error(value).with_code("SAFE-LIFE-005")
            << "a FutureHandle cannot be passed to a safe function that may "
               "retain it; consume it with block_on/spawn or return it from the "
               "API";
        return;
    }
}

static void verify_async_send_frame(TypeVerifier& verifier, FunctionCall* call) {
    if (call == nullptr || call->values.empty()) return;
    Value* value = call->values[0];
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
    if (value == nullptr || value->val_kind() != ValueKind::FunctionCall) {
        verifier.diagnoser.error(call).with_code("SAFE-SEND-001")
            << "cannot prove this future's frame is Send; submit the result of a "
               "direct async function call (not a stored/erased future handle)";
        return;
    }
    auto* future_call = value->as_func_call_unsafe();
    FunctionDeclaration* future_fn = future_call->safe_linked_func();
    if (future_fn == nullptr || !future_fn->is_async() || !future_fn->body.has_value()) {
        verifier.diagnoser.error(call).with_code("SAFE-SEND-001")
            << "cannot prove this future's frame is Send; the operand is not a "
               "direct async function call with a visible body";
        return;
    }

    AsyncFrameTypeCollector collector;
    for (FunctionParam* param : future_fn->params) {
        if (param != nullptr && param->type != nullptr) {
            collector.types.push_back(const_cast<BaseType*>(param->type.getType()));
        }
    }
    collector.VisitScope(&future_fn->body.value());

    TypeVerifierAutoTraitContext auto_trait_context(verifier);
    for (BaseType* type : collector.types) {
        if (type == nullptr) continue;
        if (type->canonical()->kind() == BaseTypeKind::Void) continue;
        std::unordered_set<MembersContainer*> visiting;
        if (!type_satisfies_auto_trait(type, AutoTraitKind::Send, visiting,
                                       &verifier.index,
                                       (ASTNode*) verifier.coreNodes.send_interface,
                                       (ASTNode*) verifier.coreNodes.sync_interface,
                                       &auto_trait_context)) {
            verifier.diagnoser.error(call).with_code("SAFE-SEND-001")
                << "async frame value of type '" << type->representation()
                << "' is not Send; move it to a synchronized/owned type or keep "
                   "the future on the current thread";
            return;
        }
        std::unordered_set<MembersContainer*> static_visiting;
        if (!type_satisfies_static_bound(type, static_visiting)) {
            verifier.diagnoser.error(call).with_code("SAFE-SEND-001")
                << "async frame value of type '" << type->representation()
                << "' borrows non-'static storage; submit an async function that "
                   "owns all values it uses across an await";
            return;
        }
    }
}

bool is_scoped_capture_api_call(FunctionDeclaration* linked_call) {
    if (linked_call == nullptr) return false;
    return linked_call->attrs.scoped_callback ||
         linked_call->name_view() == chem::string_view("scoped_spawn_closure") ||
         linked_call->name_view() == chem::string_view("scoped_spawn_closure_value") ||
         linked_call->name_view() == chem::string_view("scoped_spawn_closure_mut") ||
         linked_call->name_view() == chem::string_view("scoped_spawn_closure_in") ||
         linked_call->name_view() == chem::string_view("scoped_spawn_closure_value_in") ||
         linked_call->name_view() == chem::string_view("scoped_spawn_closure_mut_in") ||
         linked_call->name_view() == chem::string_view("scoped_spawn_closure_erased") ||
         linked_call->name_view() == chem::string_view("scoped_spawn_closure_value_erased") ||
         linked_call->name_view() == chem::string_view("scoped_spawn_closure_mut_erased") ||
         linked_call->name_view() == chem::string_view("scoped_spawn_closure_in_erased") ||
         linked_call->name_view() == chem::string_view("scoped_spawn_closure_value_in_erased") ||
         linked_call->name_view() == chem::string_view("scoped_spawn_closure_mut_in_erased") ||
         linked_call->name_view() == chem::string_view("scoped_run_closure");
}

void TypeVerifier::VisitFunctionCall(FunctionCall* call) {
    for (auto* value : call->values) check_index_move(value);
    FunctionDeclaration* linked_call = call->safe_linked_func();
    // Scoped entry points join their workers before returning, so a borrowed
    // capture is sound without an unsafe boundary. The value-passing forms and
    // the heterogeneous-scope entries are the same contract. A top-level
    // `std::thread.spawn_closure` keeps requiring `'static` (and therefore an
    // unsafe marker for a borrowed capture).
    const bool scoped_capture_call = is_scoped_capture_api_call(linked_call);
    const bool prev_scoped_capture = allow_scoped_capture;
    if (scoped_capture_call) allow_scoped_capture = true;
    if (FunctionType* call_ft = call->function_type()) {
        for (size_t i = 0; i < call->values.size(); ++i) {
            FunctionParam* param = call_ft->func_param_for_arg_at(static_cast<unsigned>(i));
            if (param != nullptr) mark_lambda_target(call->values[i], param->type);
        }
    }
    RecursiveVisitor<TypeVerifier>::VisitFunctionCall(call);
    allow_scoped_capture = prev_scoped_capture;
    if (current_lambda != nullptr) {
        for (Value* arg : call->values) {
            if (moves_noncopy_capture(arg, current_lambda) &&
                !allow_capture_move(arg, current_lambda)) {
                diagnoser.error(arg).with_code("SAFE-MOVE-002")
                    << "cannot move a by-value callback capture out of a reusable "
                       "callback; capture it by reference or use an explicit "
                       "once-callback";
            }
        }
    }
    if (linked_call != nullptr && linked_call->name_view() == chem::string_view("spawn_send")) {
        verify_async_send_frame(*this, call);
    }
    // verifying the call mutability (self param is mutable and all that...)
    verify_call_mutability(*this, call);
    verify_closure_call_kind(*this, call);
    verify_future_argument_contract(*this, call);
    // this verifies comptimeness of arguments
    // TODO: this verifyArguments need to be moved to this .cpp file (make static)
    const auto curr_func_type = current_func_type;
    if(curr_func_type) {
        verifyArguments(call, diagnoser, curr_func_type, is_interpretation_mode);
    }
    // verify retention
    if (is_generic_public_context) {
        const auto last_linked = call->parent_val->get_chain_last_linked();
        if (last_linked) {
            switch (last_linked->kind()) {
                case ASTNodeKind::FunctionDecl: {
                    if (last_linked->as_function_unsafe()->is_comptime()) {
                        break;
                    }
                    if (!is_linkage_public(last_linked->as_function_unsafe()->specifier())) {
                        auto* callee_fn = last_linked->as_function_unsafe();
                        // A1.27: an audit-gated @retained internal wrapper
                        // helper is intentionally callable from an allowlisted
                        // public generic wrapper. The body is retained for
                        // instantiation and is checked by the trusted-wrapper
                        // body contract; every other non-public callee keeps
                        // the existing retention error.
                        if (callee_fn->is_body_retained() &&
                            callee_fn->wrapper_escape.resolved &&
                            callee_fn->wrapper_escape.trusted_accepted) {
                            break;
                        }
                        diagnoser.error(call) << NonRetainedDeclCallError;
                        diagnoser.info(last_linked) << NonRetainedDeclError;
                    }
                    break;
                }
                case ASTNodeKind::GenericFuncDecl: {
                    if (last_linked->as_gen_func_decl_unsafe()->master_impl->is_comptime()) {
                        break;
                    }
                    if (!is_linkage_public(last_linked->as_gen_func_decl_unsafe()->master_impl->specifier())) {
                        auto* callee_master =
                            last_linked->as_gen_func_decl_unsafe()->master_impl;
                        if (callee_master->is_body_retained() &&
                            callee_master->wrapper_escape.resolved &&
                            callee_master->wrapper_escape.trusted_accepted) {
                            break;
                        }
                        diagnoser.error(call) << NonRetainedDeclCallError;
                        diagnoser.info(last_linked) << NonRetainedDeclError;
                    }
                    break;
                }
                case ASTNodeKind::GenericStructDecl: {
                    if (!is_linkage_public(last_linked->as_gen_struct_def_unsafe()->master_impl->specifier())) {
                        diagnoser.error(call) << NonRetainedDeclCallError;
                        diagnoser.info(last_linked) << NonRetainedDeclError;
                    }
                    break;
                }
                case ASTNodeKind::GenericUnionDecl: {
                    if (!is_linkage_public(last_linked->as_gen_union_decl_unsafe()->master_impl->specifier())) {
                        diagnoser.error(call) << NonRetainedDeclCallError;
                        diagnoser.info(last_linked) << NonRetainedDeclError;
                    }
                    break;
                }
                case ASTNodeKind::GenericVariantDecl: {
                    if (!is_linkage_public(last_linked->as_gen_variant_decl_unsafe()->master_impl->specifier())) {
                        diagnoser.error(call) << NonRetainedDeclCallError;
                        diagnoser.info(last_linked) << NonRetainedDeclError;
                    }
                    break;
                }
                case ASTNodeKind::VariantMember: {
                    const auto p = last_linked->as_variant_member_unsafe()->parent();
                    if (p->generic_parent && !p->generic_parent->as_gen_variant_decl_unsafe()->master_impl->is_body_retained()) {
                        diagnoser.error(call) << NonRetainedDeclCallError;
                        diagnoser.info(p) << NonRetainedDeclError;
                    }
                    break;
                }
                default:
                    break;
            }
        }
    }
    if (is_public_comptime_context) {
        const auto last_linked = call->parent_val->get_chain_last_linked();
        if (last_linked) {
            switch (last_linked->kind()) {
                case ASTNodeKind::FunctionDecl: {
                    if (!last_linked->as_function_unsafe()->is_body_retained()) {
                        diagnoser.error(call) << NonRetainedDeclCallComptimeError;
                        diagnoser.info(last_linked) << NonRetainedDeclComptimeError;
                    }
                    break;
                }
                case ASTNodeKind::GenericFuncDecl: {
                    if (!last_linked->as_gen_func_decl_unsafe()->master_impl->is_body_retained()) {
                        diagnoser.error(call) << NonRetainedDeclCallComptimeError;
                        diagnoser.info(last_linked) << NonRetainedDeclComptimeError;
                    }
                    break;
                }
                case ASTNodeKind::GenericStructDecl: {
                    if (!last_linked->as_gen_struct_def_unsafe()->master_impl->is_body_retained()) {
                        diagnoser.error(call) << NonRetainedDeclCallComptimeError;
                        diagnoser.info(last_linked) << NonRetainedDeclComptimeError;
                    }
                    break;
                }
                case ASTNodeKind::GenericUnionDecl: {
                    if (!last_linked->as_gen_union_decl_unsafe()->master_impl->is_body_retained()) {
                        diagnoser.error(call) << NonRetainedDeclCallComptimeError;
                        diagnoser.info(last_linked) << NonRetainedDeclComptimeError;
                    }
                    break;
                }
                case ASTNodeKind::GenericVariantDecl: {
                    if (!last_linked->as_gen_variant_decl_unsafe()->master_impl->is_body_retained()) {
                        diagnoser.error(call) << NonRetainedDeclCallComptimeError;
                        diagnoser.info(last_linked) << NonRetainedDeclComptimeError;
                    }
                    break;
                }
                case ASTNodeKind::VariantMember: {
                    const auto p = last_linked->as_variant_member_unsafe()->parent();
                    if (p->generic_parent && !p->generic_parent->as_gen_variant_decl_unsafe()->master_impl->is_body_retained()) {
                        diagnoser.error(call) << NonRetainedDeclCallComptimeError;
                        diagnoser.info(p) << NonRetainedDeclComptimeError;
                    }
                    break;
                }
                default:
                    break;
            }
        }
    }

    auto func_type = call->function_type();

    // check its not a function on a temporary destructible struct
    // lifetime check
    if (call->parent_val->kind() == ValueKind::AccessChain) {
        const auto chain = call->parent_val->as_access_chain_unsafe();
        const auto total = chain->values.size();
        if (total > 1) {
            const auto grandparent = chain->values[total - 2];
            const auto gp_call = get_only_call(grandparent);
            if (gp_call) {
                const auto ty = gp_call->getType();
                const auto container = ty->get_members_container();
                if (container) {
                    const auto destr = container->destructor_func();
                    if (destr && func_type) {
                        // check if the return type's struct has lifetime params
                        // and the function has a return_lifetime annotation
                        const auto return_canon = func_type->returnType->canonical();
                        const auto return_container = return_canon->get_members_container();
                        bool has_lifetime = false;
                        if (return_container && return_container->kind() == ASTNodeKind::StructDecl) {
                            has_lifetime = !static_cast<StructDefinition*>(return_container)->lifetime_params.empty();
                        }
                        const auto linked_func = call->safe_linked_func();
                        const bool has_return_lifetime = linked_func && !linked_func->return_lifetime.empty();
                        if (has_lifetime && has_return_lifetime) {
                            diagnoser.error(call) << "function call on a temporary that is destroyed at expression end returns a struct with a lifetime dependency, please store the temporary in a variable";
                        }
                    }
                }
            }
        }
    }

    // verify where clause constraints
    verify_where_clause(*this, call);

    // type checking arguments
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
                    if (!is_unsafe && !scoped_capture_call &&
                        captures_function_local_storage(value_ptr, capture_escape_locals)) {
                        std::unordered_set<MembersContainer*> erased_visiting;
                        if (contains_erased_capturing_function(param->type, erased_visiting)) {
                            diagnoser.error(value_ptr).with_code("SAFE-UNSAFE-002")
                                << "cannot store a callback that borrows function-local "
                                   "storage in a safe generic/variant payload whose "
                                   "capture witness is erased; keep it scoped or use a "
                                   "typed callback payload";
                        }
                    }
                    if (implicit_constructor) {
                        // handle implicit constructor
                    } else if(!param->type->satisfies(value_ptr, false)) {
                        unsatisfied_type_err(diagnoser, value_ptr, param->type);
                    }
                }
                i++;
            }

            return;
        }
    }

    if(!func_type || !func_type->data.signature_resolved) {
        return;
    }
    unsigned i = 0;
    while(i < call->values.size()) {
        const auto param = func_type->func_param_for_arg_at(i);
        if (param) {
            const auto value = call->values[i];
            const bool prev_capture = allow_scoped_capture;
            allow_scoped_capture = allow_scoped_capture || scoped_capture_call;
            require_unsafe_for_capture(*this, value, param->type, value);
            if (!is_unsafe && !allow_scoped_capture &&
                captures_function_local_storage(value, capture_escape_locals)) {
                std::unordered_set<MembersContainer*> erased_visiting;
                if (contains_erased_capturing_function(param->type, erased_visiting)) {
                    diagnoser.error(value).with_code("SAFE-UNSAFE-002")
                        << "cannot pass a callback that borrows function-local storage "
                           "into a safe API whose parameter erases the capture witness; "
                           "keep it scoped or use a typed callback parameter";
                }
            }
            allow_scoped_capture = prev_capture;
            auto implicit_constructor = param->type->implicit_constructor_for(value);
            if (implicit_constructor) {
                // handle implicit constructor
            } else if(!param->type->satisfies(value, false)) {
                unsatisfied_type_err(diagnoser, allocator, value, param->type);
            }
        }
        i++;
    }
}

static bool struct_value_static_lifetime_mismatch(
        StructValue* struct_value,
        BaseType* declared_type,
        BaseType* value_type) {
    if (struct_value == nullptr || declared_type == nullptr) return false;
    BaseType* written = struct_value->getType();
    if (written == nullptr) return false;
    BaseType* written_canonical = written->canonical();
    if (written_canonical == nullptr ||
        written_canonical->kind() != BaseTypeKind::Generic) {
        return false;
    }
    auto* generic = written_canonical->as_generic_type_unsafe();
    auto bare_lifetime = [](chem::string_view name) -> chem::string_view {
        if (!name.empty() && name.front() == '\'') {
            return chem::string_view(name.data() + 1, name.size() - 1);
        }
        return name;
    };
    StructDefinition* definition = struct_value->linked_struct();
    if (definition == nullptr) return false;
    std::vector<chem::string_view> lifetime_params = definition->lifetime_params;
    if (lifetime_params.empty() && definition->generic_parent != nullptr) {
        lifetime_params = definition->generic_parent->lifetime_params;
    }
    if (lifetime_params.empty() ||
        lifetime_params.size() != generic->lifetime_args.size()) {
        return false;
    }
    BaseType* declared_canonical = declared_type->canonical();
    if (declared_canonical == nullptr ||
        declared_canonical->kind() != BaseTypeKind::Reference) {
        return false;
    }
    const auto field_lifetime = bare_lifetime(
        declared_canonical->as_reference_type_unsafe()->lifetime);
    for (size_t i = 0; i < lifetime_params.size(); ++i) {
        if (bare_lifetime(lifetime_params[i]) != field_lifetime) {
            continue;
        }
        if (!lifetime_name_is_static(generic->lifetime_args[i])) return false;
        BaseType* value_canonical = value_type ? value_type->canonical() : nullptr;
        return value_canonical != nullptr &&
               value_canonical->kind() == BaseTypeKind::Reference &&
               !lifetime_name_is_static(
                   value_canonical->as_reference_type_unsafe()->lifetime);
    }
    return false;
}

void TypeVerifier::VisitStructValue(StructValue* structValue) {
    for (auto& val : structValue->values) {
        check_index_move(val.second.value);
        const auto member = structValue->direct_variable(val.first);
        if (member != nullptr) {
            mark_lambda_target(val.second.value, member->known_type());
        }
    }
    RecursiveVisitor<TypeVerifier>::VisitStructValue(structValue);
    for (auto &val: structValue->values) {
        auto& val_ptr = val.second.value;
        const auto value = val_ptr;
        auto child_node = structValue->linked_member_or_struct_of(val.first);
        if(!child_node) {
            diagnoser.error(structValue) << "unresolved child '" << val.first << "' in struct declaration";
            continue;
        }
        const auto member = structValue->direct_variable(val.first);
        if(member) {
            const auto mem_type = member->known_type();
            require_unsafe_for_capture(*this, val_ptr, mem_type, value);
            auto implicit = mem_type->implicit_constructor_for(val_ptr);
            if (struct_value_static_lifetime_mismatch(
                    structValue, mem_type, value ? value->getType() : nullptr)) {
                diagnoser.error(value).with_code("SAFE-LIFE-004")
                    << "a struct instantiated with a 'static lifetime cannot be initialized from a shorter-lived reference";
            } else if(implicit) {
                // TODO handle implicit constructor
            } else if(!mem_type->satisfies(value, false)) {
                unsatisfied_type_err(diagnoser, allocator, value, mem_type);
            }
        }
    }
}

static bool is_empty_interface(ASTNode* node) {
    switch (node->kind()) {
        case ASTNodeKind::InterfaceDecl:
            if (node->as_interface_def_unsafe()->evaluated_nodes().empty()) return true;
            return false;
        case ASTNodeKind::GenericInterfaceDecl:
            if (node->as_gen_interface_decl_unsafe()->master_impl->evaluated_nodes().empty()) return true;
            return false;
        default:
            return false;
    }
}

// an implementation of an interface member must accept the same parameters the interface
// declares. parameters that carry a default value are not required of the caller, so they
// are not counted. the implicit (self) receiver is compared separately
static bool interface_member_signature_matches(FunctionDeclaration* impl, FunctionDeclaration* base) {
    if(impl == nullptr || base == nullptr) return false;
    const auto count_required_params = [](FunctionDeclaration* func) {
        size_t count = 0;
        for(const auto param : func->params) {
            if(param->defValue == nullptr) {
                count++;
            }
        }
        return count;
    };
    if(count_required_params(impl) != count_required_params(base)) {
        return false;
    }
    const auto& impl_params = impl->params;
    const auto& base_params = base->params;
    if(impl_params.size() != base_params.size()) {
        // the implementation may add extra parameters as long as they have a default value
        // (the required parameter count has already been checked above)
        return true;
    }
    for(size_t i = 0; i < base_params.size(); i++) {
        const auto base_param = base_params[i];
        const auto impl_param = impl_params[i];
        if(base_param->is_implicit() != impl_param->is_implicit()) {
            return false;
        }
        // NOTE: parameter types are not compared, because an interface parameter may refer
        // to `self`, which is substituted with the implementing type, so the two types are
        // not expected to be identical here
    }
    return true;
}

void verify_interface_implementation(TypeVerifier& verifier, ImplementationsIndex& index, ASTDiagnoser& diagnoser, ImplDefinition* implementor, InterfaceDefinition* interface_non_master) {

    // an implementation may have been constructed without a target type (through the
    // compiler API), in that case there is nothing to verify against
    if(implementor->struct_type == nullptr) {
        return;
    }

    // so why always select the master (template) interface
    // because we need to get the base function, which has been indexed, to look up
    // we need to use the function pointers present in the master (template) interface
    const auto interface = interface_non_master->generic_parent != nullptr ? interface_non_master->generic_parent->as_gen_interface_decl_unsafe()->master_impl : interface_non_master;

    if(interface->is_extern() && interface->is_static()) {
        // compiler interfaces are extern and static
        return;
    }

    // First, verify inherited interfaces
    if (!interface->inherited.empty()) {
        const auto container = implementor->struct_type->get_members_container();
        const auto for_ = container ? ((ASTAny*) container) : ((ASTAny*) implementor->struct_type.getType());
        for (auto& inh : interface->inherited) {
            const auto canonical_node = inh.type->get_direct_linked_canonical_node();
            if (canonical_node == nullptr) continue;
            const auto impl = index.get_impl(canonical_node, for_);
            if (impl == nullptr) {
                // if (is_empty_interface(canonical_node)) continue;
                diagnoser.error(implementor) << "no implementation of interface '" << inh.type->representation() << "' could be found for '" << implementor->struct_type->representation() << '\'';
            }
        }
    }

    for (auto& node : interface->evaluated_nodes()) {
        if (node->kind() == ASTNodeKind::FunctionDecl) {
            const auto func_node = node->as_function_unsafe();
            if(func_node->body.has_value()) {
                // default implementation available
                continue;
            }
            const auto found = implementor->implementation_of(func_node);
            if (found != nullptr) {
                // direct implementation present in impl, but it must match the
                // signature the interface declares
                if(interface_member_signature_matches(found, func_node)) {
                    continue;
                }
                diagnoser.error(implementor) << "type does not implement interface member '" << func_node->name_view() << "', the implementation's parameters do not match the interface";
                continue;
            }
            diagnoser.error(implementor) << "type does not implement interface member '" << func_node->name_view() << "'";
            diagnoser.warn(func_node) << "function hasn't been implemented in an impl below";
        } else if (node->kind() == ASTNodeKind::GenericFuncDecl) {
            const auto gen_func = node->as_gen_func_decl_unsafe();
            if (gen_func->master_impl->body.has_value()) {
                // default implementation available
                continue;
            }
            // this calls specific method (implementation_of)
            const auto found = implementor->implementation_of(gen_func);
            if (found != nullptr) {
                // direct implementation present in impl
                continue;
            }
            diagnoser.error(implementor) << "type does not implement interface member '" << gen_func->master_impl->name_view() << "'";
            diagnoser.warn(gen_func) << "function hasn't been implemented in an impl below";
        } else {
            continue;
        }
        // we will do this when (someday) we support overriding implementations in interfaces
        // check for secondary default implementation in inherited
        // const auto secondary_impl = root_interface->any_child_function(func_node->name_view());
        // if (secondary_impl && secondary_impl->is_override() && secondary_impl->body.has_value()) {
        //     // secondary implementation present in impl
        //     continue;
        // }
    }
}

static Value* unwrap_capture_value(Value* value) {
    while (value != nullptr) {
        if (value->val_kind() == ValueKind::CastedValue) {
            value = value->as_casted_value_unsafe()->value;
        } else if (value->val_kind() == ValueKind::UnsafeValue) {
            value = static_cast<UnsafeValue*>(value)->getValue();
        } else {
            break;
        }
    }
    return value;
}

static bool capture_value_has_unsafe_marker(Value* value) {
    while (value != nullptr) {
        if (value->val_kind() == ValueKind::UnsafeValue) return true;
        if (value->val_kind() == ValueKind::CastedValue) {
            value = value->as_casted_value_unsafe()->value;
        } else {
            break;
        }
    }
    return false;
}

static bool is_capturing_function_type(BaseType* type) {
    if (type == nullptr) return false;
    auto* canonical = type->canonical();
    return canonical != nullptr &&
           canonical->kind() == BaseTypeKind::CapturingFunction;
}

// `std::send_function<T>` uses an empty marker as its type-level capture
// witness. The marker itself is trivially Send + 'static; the guarantee comes
// from verifying the real capture environment when the value is created.
static bool is_capture_marker(BaseType* type, const char* marker_name) {
    if (type == nullptr) return false;
    auto* canonical = type->canonical();
    if (canonical == nullptr || canonical->kind() != BaseTypeKind::CapturingFunction) {
        return false;
    }
    auto* cap = canonical->as_capturing_func_type_unsafe();
    if (!cap->capture_env) return false;
    auto* env = cap->capture_env->canonical();
    if (env == nullptr) return false;
    auto* container = env->get_members_container();
    if (container != nullptr && container->kind() == ASTNodeKind::StructDecl &&
        container->as_struct_def_unsafe()->name_view() ==
            chem::string_view(marker_name, strlen(marker_name))) {
        return true;
    }
    // Generic typealias instantiation can leave the marker as an unlinked
    // named type; its spelling is the stable internal identity in that case.
    const std::string spelling = env->representation();
    return spelling.find(marker_name) != std::string::npos;
}

static bool is_send_static_capture_marker(BaseType* type) {
    return is_capture_marker(type, "SendStaticCapture");
}

// `std::send_sync_function<T>`: the stored-callback witness. It proves the
// capture environment is `Send + Sync + 'static`, so the callback may be stored
// in a shared table and invoked from several threads at once.
static bool is_send_sync_static_capture_marker(BaseType* type) {
    return is_capture_marker(type, "SendSyncStaticCapture");
}

bool is_scoped_send_capture_type(BaseType* type) {
    return is_capture_marker(type, "ScopedSendCapture");
}

static bool is_scoped_send_capture_marker(BaseType* type) {
    return is_scoped_send_capture_type(type);
}

// The real capture environment carried by a callback value, when it is still
// visible in the type system. Null means the witness was erased.
static TypeLoc capture_witness_of_value(Value* value) {
    value = unwrap_capture_value(value);
    if (value == nullptr) return nullptr;
    if (value->val_kind() == ValueKind::LambdaFunc) {
        return value->as_lambda_func_unsafe()->capture_env;
    }
    BaseType* type = value->getType();
    if (type == nullptr) return nullptr;
    auto* canonical = type->canonical();
    if (canonical != nullptr && canonical->kind() == BaseTypeKind::CapturingFunction) {
        return canonical->as_capturing_func_type_unsafe()->capture_env;
    }
    return nullptr;
}

static bool capture_type_borrows(
        BaseType* type,
        std::unordered_set<MembersContainer*>& visiting) {
    if (type == nullptr) return false;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr) return false;
    if (canonical->kind() == BaseTypeKind::Reference) {
        auto* ref = canonical->as_reference_type_unsafe();
        return !lifetime_name_is_static(ref->lifetime);
    }
    if (canonical->kind() == BaseTypeKind::Array) {
        return capture_type_borrows(
            const_cast<BaseType*>(canonical->as_array_type_unsafe()->elem_type.getType()),
            visiting);
    }
    if (canonical->kind() == BaseTypeKind::Generic) {
        auto* generic = canonical->as_generic_type_unsafe();
        for (auto& arg : generic->types) {
            if (capture_type_borrows(const_cast<BaseType*>(arg.getType()), visiting)) return true;
        }
    }
    if (is_std_borrowed_view_type(canonical)) {
        auto* view = std_borrowed_view_generic(canonical);
        if (view == nullptr || view->lifetime_args.empty()) return true;
        for (auto& lifetime : view->lifetime_args) {
            if (!is_static_lifetime(lifetime)) return true;
        }
        for (auto& argument : view->types) {
            if (capture_type_borrows(
                    const_cast<BaseType*>(argument.getType()), visiting)) {
                return true;
            }
        }
        return false;
    }
    auto* container = canonical->get_members_container();
    if (container == nullptr) return false;
    const std::string name = canonical->representation();
    if (name.find("Chunk") != std::string::npos) {
        return true;
    }
    if (!visiting.insert(container).second) return false;
    for (auto* member : container->variables()) {
        if (member->kind() == ASTNodeKind::StructMember) {
            auto* field = member->as_struct_member_unsafe();
            if (capture_type_borrows(const_cast<BaseType*>(field->type.getType()), visiting)) {
                visiting.erase(container);
                return true;
            }
        } else if (member->kind() == ASTNodeKind::VariantMember) {
            auto* variant = member->as_variant_member_unsafe();
            for (auto& entry : variant->values) {
                if (entry.second && capture_type_borrows(
                        const_cast<BaseType*>(entry.second->type.getType()), visiting)) {
                    visiting.erase(container);
                    return true;
                }
            }
        }
    }
    visiting.erase(container);
    return false;
}

static bool capture_type_borrows(BaseType* type) {
    std::unordered_set<MembersContainer*> visiting;
    return capture_type_borrows(type, visiting);
}

static bool captures_function_local_storage(Value* value) {
    value = unwrap_capture_value(value);
    if (value == nullptr) return false;
    if (value->val_kind() == ValueKind::StructValue) {
        auto* sv = value->as_struct_value_unsafe();
        for (auto& entry : sv->values) {
            if (captures_function_local_storage(entry.second.value)) return true;
        }
        return false;
    }
    if (value->val_kind() == ValueKind::ArrayValue) {
        auto* av = value->as_array_value_unsafe();
        for (Value* element : av->values) {
            if (captures_function_local_storage(element)) return true;
        }
        return false;
    }
    if (value->val_kind() != ValueKind::LambdaFunc) {
        return false;
    }
    auto* lambda = value->as_lambda_func_unsafe();
    for (CapturedVariable* cap : lambda->captureList) {
        if (cap == nullptr) continue;
        ASTNode* linked = cap->linked;
        if (linked == nullptr) continue;
        bool is_global = linked->kind() == ASTNodeKind::VarInitStmt &&
                         linked->as_var_init_unsafe()->is_top_level();
        if (is_global) continue;
        if (cap->capture_by_ref) {
            // The closure stores a pointer into the enclosing frame.
            return true;
        }
        // A by-value capture of a reference is the same dangling pointer once
        // the referent's frame dies; views and aggregates containing a
        // reference have the same problem. Owned values (including string,
        // vector, Box, Arc, Rc) contain no reference fields and stay safe.
        if (capture_type_borrows(cap->known_type())) {
            return true;
        }
    }
    return false;
}

static bool captures_function_local_storage(Value* value, const std::unordered_set<VarInitStatement*>& tainted) {
    value = unwrap_capture_value(value);
    if (captures_function_local_storage(value)) return true;
    if (value != nullptr && value->val_kind() == ValueKind::StructValue) {
        auto* sv = value->as_struct_value_unsafe();
        for (auto& entry : sv->values) {
            if (captures_function_local_storage(entry.second.value, tainted)) return true;
        }
    }
    if (value != nullptr && value->val_kind() == ValueKind::ArrayValue) {
        auto* av = value->as_array_value_unsafe();
        for (Value* element : av->values) {
            if (captures_function_local_storage(element, tainted)) return true;
        }
    }
    // Follow the root of an access chain/index expression: `h.f` or `arr[i]`
    // is tainted when the owning local was tainted by storing a borrowed
    // callback into it.
    Value* place = value;
    while (place != nullptr) {
        if (place->val_kind() == ValueKind::Identifier) {
            ASTNode* linked = place->as_identifier_unsafe()->linked;
            if (linked != nullptr && linked->kind() == ASTNodeKind::VarInitStmt &&
                tainted.count(linked->as_var_init_unsafe()) != 0) {
                return true;
            }
            break;
        }
        if (place->val_kind() == ValueKind::AccessChain) {
            auto* chain = place->as_access_chain_unsafe();
            if (chain->values.empty()) break;
            place = chain->values[0];
            continue;
        }
        if (place->val_kind() == ValueKind::IndexOperator) {
            place = place->as_index_op_unsafe()->parent_val;
            continue;
        }
        if (place->val_kind() == ValueKind::DereferenceValue) {
            place = place->as_dereference_value_unsafe()->getValue();
            continue;
        }
        break;
    }
    return false;
}

static void require_unsafe_for_capture(
        TypeVerifier& verifier,
        Value* value,
        BaseType* target_type,
        Value* location
) {
    if (!is_capturing_function_type(target_type)) return;

    // `std::send_function<T>` keeps a verified Send + 'static guarantee after
    // the concrete capture type is erased, and `std::send_sync_function<T>`
    // additionally a Sync one. Check the real witness whenever the value is
    // created/assigned, including outside an unsafe block: the marker is a safe
    // type and must not be forgeable by an unsafe-created callback.
    const bool send_static_marker = is_send_static_capture_marker(target_type);
    const bool scoped_marker = is_scoped_send_capture_marker(target_type);
    const bool send_sync_marker = is_send_sync_static_capture_marker(target_type);
    if (send_static_marker || scoped_marker || send_sync_marker) {
        const char* marker_name = send_sync_marker ? "std::send_sync_function"
                                                   : "std::send_function";
        TypeLoc witness = capture_witness_of_value(value);
        BaseType* witness_type = witness ? witness->canonical() : nullptr;
        if (witness_type == nullptr) {
            verifier.diagnoser.error(location).with_code("SAFE-SEND-002")
                << "cannot prove this callback is Send + 'static: its capture "
                   "witness was erased; pass a lambda or std::typed_function<F, C>";
            return;
        }
        std::unordered_set<MembersContainer*> send_visiting;
        TypeVerifierAutoTraitContext auto_trait_context(verifier);
        if (!type_satisfies_auto_trait(witness_type, AutoTraitKind::Send,
                                       send_visiting, &verifier.index,
                                       (ASTNode*) verifier.coreNodes.send_interface,
                                       (ASTNode*) verifier.coreNodes.sync_interface,
                                       &auto_trait_context)) {
            verifier.diagnoser.error(location).with_code("SAFE-SEND-002")
                << "cannot store this callback in " << marker_name << ": the values "
                   "it captures are not Send";
            return;
        }
        if (send_sync_marker) {
            std::unordered_set<MembersContainer*> sync_visiting;
            if (!type_satisfies_auto_trait(witness_type, AutoTraitKind::Sync,
                                           sync_visiting, &verifier.index,
                                           (ASTNode*) verifier.coreNodes.send_interface,
                                           (ASTNode*) verifier.coreNodes.sync_interface,
                                           &auto_trait_context)) {
                verifier.diagnoser.error(location).with_code("SAFE-SEND-002")
                    << "cannot store this callback in " << marker_name << ": the values "
                       "it captures are not Sync, so it cannot be shared between threads";
                return;
            }
        }
        if (send_static_marker || send_sync_marker) {
            std::unordered_set<MembersContainer*> static_visiting;
            if (!type_satisfies_static_bound(witness_type, static_visiting)) {
                verifier.diagnoser.error(location).with_code("SAFE-SEND-002")
                    << "cannot store this callback in " << marker_name << ": it captures "
                       "a non-'static borrow";
                return;
            }
        }
    }

    if (verifier.is_unsafe || verifier.allow_scoped_capture ||
        capture_value_has_unsafe_marker(value)) return;
    if (!captures_function_local_storage(value)) return;
    verifier.diagnoser.error(location)
        .with_code("SAFE-UNSAFE-002")
        << "creating a callback that captures function-local storage by "
           "reference requires an unsafe boundary until typed capture tracks "
           "the referent lifetime";
}

// A plain `std::function<F>` declaration has an erased capture witness. When
// it is initialized from a lambda (or from another typed callback), retain the
// actual capture environment on this variable's type. The runtime layout stays
// the same (the instance struct); only auto-trait/lifetime reasoning uses the
// witness. Erased declarations without such an initializer stay !Send.
static void specialize_capture_witness(
        TypeVerifier& verifier, VarInitStatement* stmt, Value* value) {
    if (stmt == nullptr || !stmt->type || value == nullptr) return;
    BaseType* target = stmt->type->canonical();
    if (target == nullptr || target->kind() != BaseTypeKind::CapturingFunction) return;
    auto* cap = target->as_capturing_func_type_unsafe();
    if (cap->capture_env) return;

    TypeLoc witness = nullptr;
    Value* unwrapped = unwrap_capture_value(value);
    if (unwrapped != nullptr && unwrapped->val_kind() == ValueKind::LambdaFunc) {
        witness = unwrapped->as_lambda_func_unsafe()->capture_env;
    } else if (unwrapped != nullptr && unwrapped->getType() != nullptr) {
        BaseType* source = unwrapped->getType()->canonical();
        if (source != nullptr && source->kind() == BaseTypeKind::CapturingFunction) {
            witness = source->as_capturing_func_type_unsafe()->capture_env;
        }
    }
    if (!witness) return;

    auto* specialized = new (verifier.allocator.allocate<CapturingFunctionType>())
        CapturingFunctionType(cap->func_type, cap->instance_type, witness,
                              cap->call_kind_value(), false, cap->async_closure);
    stmt->type = TypeLoc(specialized, stmt->type.getLocation());
}

void TypeVerifier::VisitVarInitStmt(VarInitStatement *stmt) {
    if(!stmt->attrs.signature_resolved) {
        return;
    }
    auto& type = stmt->type;
    const auto value = stmt->value;

    check_index_move(value);
    if(type) {
        visit(type);
    }
    if(type && value) {
        mark_lambda_target(value, type);
    }
    LambdaFunction* inferred_lambda = type == nullptr ? nullptr : lambda_value(value);
    if(value) {
        visit(value);
        if(current_lambda != nullptr && moves_noncopy_capture(value, current_lambda) &&
            !allow_capture_move(value, current_lambda)) {
            diagnoser.error(value).with_code("SAFE-MOVE-002")
                << "cannot move a by-value callback capture out of a reusable "
                   "callback; capture it by reference or use an explicit "
                   "once-callback";
        }
    }
    if (inferred_lambda != nullptr && inferred_lambda->inferred_capture_target &&
        inferred_lambda->capture_target_once && type) {
        BaseType* canonical = type->canonical();
        if (canonical != nullptr &&
            canonical->kind() == BaseTypeKind::CapturingFunction) {
            canonical->as_capturing_func_type_unsafe()->call_kind =
                CaptureCallKind::FnOnce;
        }
    }

    if(type && value) {
        specialize_capture_witness(*this, stmt, value);
        // an @implicit constructor converts the value to the variable's type,
        // so the value itself does not need to satisfy the type
        const auto implicit = stmt->type->implicit_constructor_for(value);
        if(implicit == nullptr && !stmt->type->satisfies(value, false)) {
            unsatisfied_type_err(diagnoser, allocator, value, type);
        }
    }
    if(value && captures_function_local_storage(value, capture_escape_locals)) {
        capture_escape_locals.insert(stmt);
    }
    if (value && value_captures_future_handle(value, &future_capture_locals)) {
        future_capture_locals.insert(stmt);
    }
    if(type && value) {
        require_unsafe_for_capture(*this, value, type, value);
    }
    if(stmt->known_type()->kind() == BaseTypeKind::Void) {
        diagnoser.error(stmt) << "variable with name '" << stmt->name_view() << "' type can't be of type void";
    }
    // `null` has the dedicated `nullptr` type, which is not a real type, so a variable
    // that stores it cannot exist. It only makes sense where a pointer type is expected,
    // which the annotation of the variable provides. Comptime and extern declarations are
    // exempt, as they never allocate storage of their own type
    if(stmt->known_type()->kind() == BaseTypeKind::NullPtr && !stmt->is_comptime() && !stmt->is_extern()) {
        diagnoser.error(stmt) << "variable with name '" << stmt->name_view() << "' cannot have the type of 'null', annotate it with the pointer type it should have";
    }
    if (stmt->is_top_level()) {
        // check var init is non-destructible type
        if(stmt->is_never_destructed() == false && stmt->known_type()->get_destructor() != nullptr) {
            diagnoser.error(stmt) << "top level variables or constants must be non-destructible, or must use @never_destructed annotation";
        }
        // An immutable global can be read from any thread, so its type must be
        // Sync. Mutable globals are separately gated at each access.
        if (stmt->is_const() && !stmt->is_comptime() && !stmt->is_extern() &&
            !stmt->is_thread_local()) {
            std::unordered_set<MembersContainer*> visiting;
            TypeVerifierAutoTraitContext auto_trait_context(*this);
            if (!type_satisfies_auto_trait(stmt->known_type(), AutoTraitKind::Sync,
                                           visiting, &index,
                                           (ASTNode*) coreNodes.send_interface,
                                           (ASTNode*) coreNodes.sync_interface,
                                           &auto_trait_context)) {
                diagnoser.error(stmt).with_code("SAFE-GLOBAL-002")
                    << "immutable global '" << stmt->name_view()
                    << "' has a non-Sync type; use a thread-local global, a "
                       "synchronized wrapper, or an explicit unsafe boundary";
            }
        }
    }
}

void type_verify(ImplementationsIndex& index, CoreNodes& coreNodes, ASTDiagnoser& diagnoser, ASTAllocator& allocator, const TargetData& target_data, std::span<ASTNode*> nodes) {
    TypeVerifier verifier(index, coreNodes, allocator, diagnoser, target_data);
    for(const auto node : nodes) {
        verifier.visit(node);
    }
}

// A1.22: an opt-in `linear` declaration/container is never Copy.
static bool linear_container(ASTNode* node) {
    if (node == nullptr) return false;
    switch (node->kind()) {
        case ASTNodeKind::StructDecl:
            return node->as_struct_def_unsafe()->is_linear();
        case ASTNodeKind::VariantDecl:
            return node->as_variant_def_unsafe()->is_linear();
        case ASTNodeKind::UnionDecl:
            return node->as_union_def_unsafe()->is_linear();
        case ASTNodeKind::EnumDecl:
            return node->as_enum_decl()->is_linear();
        default:
            return false;
    }
}

static bool linear_linked_type(BaseType* type) {
    if (type == nullptr) return false;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr) return false;
    switch (canonical->kind()) {
        case BaseTypeKind::Array:
            return linear_linked_type(
                const_cast<BaseType*>(canonical->as_array_type_unsafe()->elem_type.getType()));
        case BaseTypeKind::Pointer:
        case BaseTypeKind::Reference:
            return false;
        case BaseTypeKind::Generic: {
            auto* gen = canonical->as_generic_type_unsafe();
            if (gen && gen->referenced && gen->referenced->linked &&
                linear_container(gen->referenced->linked)) return true;
            return false;
        }
        default:
            break;
    }
    ASTNode* linked = type->get_direct_linked_canonical_node();
    if (linked != nullptr && linear_container(linked)) return true;
    return linear_container(canonical->get_direct_linked_canonical_node());
}

// A field is Copy when it is a scalar/pointer/reference/function, an array of
// Copy, or a user type that opted in with `impl Copy` and has no destructor.
static bool is_copy_field_type(
    BaseType* type,
    InterfaceDefinition* copy_interface,
    ImplementationsIndex& index,
    const std::unordered_set<chem::string_view>& copy_params,
    std::unordered_set<MembersContainer*>& visiting
) {
    if(type == nullptr) return true;
    switch(type->kind()) {
        case BaseTypeKind::Array:
            return is_copy_field_type(
                const_cast<BaseType*>(type->as_array_type_unsafe()->elem_type.getType()),
                copy_interface, index, copy_params, visiting
            );
        case BaseTypeKind::Pointer:
            return true;
        case BaseTypeKind::Reference:
            return true;
        case BaseTypeKind::Function:
        case BaseTypeKind::CapturingFunction:
            return true;
        default:
            break;
    }
    auto* linked = type->get_direct_linked_node();
    if(linked && linked->kind() == ASTNodeKind::GenericTypeParam) {
        // `impl<T> Copy for Wrapper<T>` is valid only when the impl header
        // promises `T: Copy` (inline or where clause).
        // The struct's `T` and the impl's `<T>` are distinct parameter nodes;
        // match them by name for the common `impl<T> ... for Wrapper<T>` form.
        return copy_params.count(linked->as_generic_type_param_unsafe()->identifier) != 0;
    }
    if (linear_linked_type(type)) return false;
    auto* container = type->get_members_container();
    if(container == nullptr) {
        // primitives and other non-container types
        return true;
    }
    if(linear_container(container)) return false;
    if(container->has_destructor() || container->any_member_has_destructor()) {
        return false;
    }
    // The marker is required even when every field is trivially copyable:
    // Copy is opt-in, and the impl itself is validated field-by-field in
    // verify_copy_impl.
    return index.get_impl(copy_interface, container) != nullptr;
}

static void verify_copy_impl(
    TypeVerifier& verifier,
    ImplDefinition* impl,
    InterfaceDefinition* interface
) {
    auto* target_type = impl->struct_type ? const_cast<BaseType*>(impl->struct_type.getType()) : nullptr;
    auto* container = target_type ? target_type->get_members_container() : nullptr;
    if(container == nullptr && target_type != nullptr && target_type->kind() == BaseTypeKind::Generic) {
        // The master impl targets the still-generic `Wrapper<T>`; its member
        // container lives on the generic struct declaration's master impl.
        ASTNode* linked = target_type->as_generic_type_unsafe()->referenced->linked;
        if(linked && linked->kind() == ASTNodeKind::GenericStructDecl) {
            container = linked->as_gen_struct_def_unsafe()->master_impl;
        }
    }
    if(container == nullptr) {
        // primitive/pointer targets are built-in Copy; nothing to validate
        return;
    }
    if (linear_container(container) ||
        (target_type != nullptr && linear_linked_type(target_type))) {
        verifier.diagnoser.error(impl).with_code("SAFE-LINEAR-003")
            << "linear type '" << target_type->representation()
            << "' cannot implement Copy; linear values must be consumed explicitly";
        return;
    }
    if(container->has_destructor() || container->any_member_has_destructor()) {
        verifier.diagnoser.error(impl).with_code("SAFE-COPY-002")
            << "type '" << target_type->representation()
            << "' has a destructor and cannot implement Copy";
        return;
    }
    std::unordered_set<chem::string_view> copy_params;
    auto add_copy_param_traits = [&](GenericTypeParameter* param, const std::vector<TypeLoc>& traits) {
        if(param == nullptr) return;
        for(auto& trait : traits) {
            auto* node = trait->get_direct_linked_canonical_node();
            if(node && node->kind() == ASTNodeKind::InterfaceDecl &&
               node->as_interface_def_unsafe()->interface_bits.has(InterfaceBits::COPY_BIT)) {
                copy_params.insert(param->identifier);
                return;
            }
        }
    };
    if(impl->generic_parent && impl->generic_parent->kind() == ASTNodeKind::GenericImplDecl) {
        auto* gen_impl = (GenericImplDecl*) impl->generic_parent;
        for(auto* param : gen_impl->generic_params) {
            add_copy_param_traits(param, param->traits);
        }
        if(gen_impl->where_clause) {
            for(auto& constraint : gen_impl->where_clause->constraints) {
                add_copy_param_traits(constraint.param, constraint.constraints);
            }
        }
    }
    std::unordered_set<MembersContainer*> visiting;
    for(auto* member : container->variables()) {
        if(member->kind() != ASTNodeKind::StructMember) continue;
        auto* field = (StructMember*) member;
        if(!is_copy_field_type(
            const_cast<BaseType*>(field->type.getType()),
            interface, verifier.index, copy_params, visiting
        )) {
            verifier.diagnoser.error(impl).with_code("SAFE-COPY-003")
                << "field '" << field->name_view() << "' of type '"
                << const_cast<BaseType*>(field->type.getType())->representation()
                << "' is not Copy; only Copy types can implement Copy";
        }
    }
}

void TypeVerifier::VisitImplDecl(ImplDefinition* implDecl) {
    RecursiveVisitor::VisitImplDecl(implDecl);
    if (implDecl->interface_type) {
        const auto interface_node = implDecl->interface_type->get_direct_linked_canonical_node();
        // the implemented interface may not be resolved (or may not be an interface at
        // all), in which case there is nothing to verify
        if (interface_node != nullptr && interface_node->kind() == ASTNodeKind::InterfaceDecl) {
            const auto interface = interface_node->as_interface_def_unsafe();
            if (implDecl->attrs.is_negative) {
                if (!(interface->interface_bits.has(InterfaceBits::SEND_BIT) ||
                      interface->interface_bits.has(InterfaceBits::SYNC_BIT) ||
                      interface->interface_bits.has(InterfaceBits::UNPIN_BIT) ||
                      interface->name_view() == "Unpin")) {
                    diagnoser.error(implDecl).with_code("SAFE-AUTO-002")
                        << "negative implementations are only supported for Send, Sync and Unpin";
                } else if (!implDecl->evaluated_nodes().empty()) {
                    diagnoser.error(implDecl).with_code("SAFE-AUTO-002")
                        << "a negative implementation cannot define members";
                }
                return;
            }
            verify_interface_implementation(*this, index, diagnoser, implDecl, interface);
            if ((interface->interface_bits.has(InterfaceBits::SEND_BIT) ||
                 interface->interface_bits.has(InterfaceBits::SYNC_BIT)) &&
                !implDecl->attrs.is_unsafe) {
                diagnoser.error(implDecl).with_code("SAFE-AUTO-001")
                    << "an implementation of "
                    << (interface->interface_bits.has(InterfaceBits::SEND_BIT) ? "Send" : "Sync")
                    << " must be declared `unsafe impl`";
            }
            if (interface->interface_bits.has(InterfaceBits::COPY_BIT)) {
                verify_copy_impl(*this, implDecl, interface);
            }
        }
    }
}

void TypeVerifier::VisitIfStmt(IfStatement *stmt) {
    // check for contract-based flag toggling in comptime if statements
    ContractFlag contract_flag = ContractFlag::None;
    bool contract_enable_value = false;
    bool has_contract = false;
    if (stmt->is_comptime()) {
        FunctionCall* cond_call = nullptr;
        if (stmt->condition->kind() == ValueKind::FunctionCall) {
            cond_call = stmt->condition->as_func_call_unsafe();
        } else if (stmt->condition->kind() == ValueKind::AccessChain) {
            const auto chain = stmt->condition->as_access_chain_unsafe();
            if (!chain->values.empty() && chain->values.back()->kind() == ValueKind::FunctionCall) {
                cond_call = chain->values.back()->as_func_call_unsafe();
            }
        }
        if (cond_call) {
            const auto func = cond_call->safe_linked_func();
            if (func && func->has_contract()) {
                contract_flag = static_cast<ContractFlag>(func->get_contract_flag());
                contract_enable_value = func->get_contract_enable_value();
                has_contract = true;
            }
        }
    }

    if (stmt->computed_scope.has_value()) {
        const auto scope = stmt->computed_scope.value();
        if (scope) {
            if (has_contract && contract_flag == ContractFlag::IsInterpretation) {
                const auto prev = is_interpretation_mode;
                is_interpretation_mode = (scope == &stmt->ifBody)
                    ? contract_enable_value
                    : !contract_enable_value;
                visit(scope);
                is_interpretation_mode = prev;
            } else {
                visit(scope);
            }
        }
        return;
    }

    if (has_contract && contract_flag == ContractFlag::IsInterpretation) {
        const auto prev = is_interpretation_mode;
        // visit condition
        visit_it(stmt->condition);
        // if-body corresponds to condition being true
        is_interpretation_mode = contract_enable_value;
        visit_it(stmt->ifBody);
        // else-ifs and else correspond to condition being false
        is_interpretation_mode = !contract_enable_value;
        for (auto& elif : stmt->elseIfs) {
            visit_it(elif.first);
            visit_it(elif.second);
        }
        if (stmt->elseBody.has_value()) {
            visit_it(stmt->elseBody.value());
        }
        is_interpretation_mode = prev;
        return;
    }

    RecursiveVisitor::VisitIfStmt(stmt);
}

bool is_assignable(Value* lhs) {
    switch(lhs->kind()) {
        case ValueKind::AddrOfValue:
        case ValueKind::ReferenceOfValue:
        case ValueKind::IsValue:
        case ValueKind::StructValue:
        case ValueKind::ArrayValue:
        case ValueKind::LambdaFunc:
        case ValueKind::SizeOfValue:
        case ValueKind::AlignOfValue:
        case ValueKind::OffsetOfValue:
        case ValueKind::String:
        case ValueKind::IntN:
        case ValueKind::IfValue:
        case ValueKind::SwitchValue:
        case ValueKind::LoopValue:
        case ValueKind::VariantCase:
        case ValueKind::Bool:
        case ValueKind::Float:
        case ValueKind::Double:
        case ValueKind::NullValue:
        case ValueKind::NotValue:
        case ValueKind::BitwiseNot:
        case ValueKind::NegativeValue:
        case ValueKind::NewValue:
        case ValueKind::NewTypedValue:
        case ValueKind::PlacementNewValue:
        case ValueKind::ComptimeValue:
        case ValueKind::CastedValue:
        case ValueKind::UnsafeValue:
        case ValueKind::Expression:
        case ValueKind::IncDecValue:
            return false;
        case ValueKind::AccessChain:
            return is_assignable(lhs->as_access_chain_unsafe()->values.back());
        case ValueKind::FunctionCall:
            return lhs->getType()->isReferenceCanonical();
        default:
            return true;
    }
}

static VarInitStatement* capture_root_var(Value* value) {
    if (value == nullptr) return nullptr;
    switch (value->val_kind()) {
        case ValueKind::Identifier: {
            ASTNode* linked = value->as_identifier_unsafe()->linked;
            if (linked != nullptr && linked->kind() == ASTNodeKind::VarInitStmt) {
                return linked->as_var_init_unsafe();
            }
            return nullptr;
        }
        case ValueKind::AccessChain: {
            auto* chain = value->as_access_chain_unsafe();
            if (!chain->values.empty()) return capture_root_var(chain->values[0]);
            return nullptr;
        }
        case ValueKind::IndexOperator:
            return capture_root_var(value->as_index_op_unsafe()->parent_val);
        case ValueKind::DereferenceValue:
            return capture_root_var(value->as_dereference_value_unsafe()->getValue());
        default:
            return nullptr;
    }
}

void TypeVerifier::VisitAssignmentStmt(AssignStatement *assign) {

    // we explicitly visit the lhs and value, because we need to switch toggles
    if (assign->lhs->kind() == ValueKind::DereferenceValue) {
        visit_dereference_value(*this, assign->lhs->as_dereference_value_unsafe(), true);
    } else if (assign->lhs->kind() == ValueKind::IndexOperator) {
        // IndexOperator on LHS is a write, skip destructible check
        const auto prev_disable = disable_index_destructible_check;
        disable_index_destructible_check = true;
        VisitIndexOperator(assign->lhs->as_index_op_unsafe());
        disable_index_destructible_check = prev_disable;
    } else {
        visit_it(assign->lhs);
    }
    check_index_move(assign->value);
    mark_lambda_target(assign->value, assign->lhs->getType());
    visit_it(assign->value);
    if (current_lambda != nullptr && moves_noncopy_capture(assign->value, current_lambda) &&
        !allow_capture_move(assign->value, current_lambda)) {
        diagnoser.error(assign->value).with_code("SAFE-MOVE-002")
            << "cannot move a by-value callback capture out of a reusable "
               "callback; capture it by reference or use an explicit "
               "once-callback";
    }

    if (auto* target = capture_root_var(assign->lhs)) {
        if (captures_function_local_storage(assign->value, capture_escape_locals)) {
            capture_escape_locals.insert(target);
        } else {
            capture_escape_locals.erase(target);
        }
        if (value_captures_future_handle(assign->value, &future_capture_locals)) {
            future_capture_locals.insert(target);
        } else {
            future_capture_locals.erase(target);
        }
    }

    const auto lhs = assign->lhs;
    const auto value = assign->value;
    const auto lhsType = lhs->getType();
    require_unsafe_for_capture(*this, value, lhsType, value);

    // check if expression is even assignable
    if(!is_assignable(lhs)) {
        diagnoser.error("Expression is not assignable", lhs);
    }

    // check if operator is overloaded
    if(assign->assOp != Operation::Assignment) {
        const auto can_node = lhsType->get_linked_canonical_node(true, false);
        if(can_node) {
            const auto container = can_node->get_members_container();
            if(container) {
                // operator is overloaded, currently no check is being performed here
                return;
            }
        }
    }

    // first we check if the value is mutable
    // immutable values cannot be used (even in operator overloading)
    if(!lhs->check_is_mutable(true)) {
        diagnoser.error("cannot assign to a non mutable value", lhs);
    }

    // check if we are assigning to a reference
    if(lhsType->isReferenceCanonical() && lhs->kind() != ValueKind::DereferenceValue) {
        diagnoser.error("assignment to reference is forbidden, please use dereference operator explicitly", lhs);
    }

    // get the first value in chain, check if its a struct member
    // if it is, assignment to struct member requires mutable self reference
    verify_mutation(*this, lhs);

    // check assignment satisfies the lhs type
    switch(assign->assOp){
        case Operation::Assignment:
            // an @implicit constructor converts the value to the lhs type,
            // so the value itself does not need to satisfy the type
            if (lhsType->implicit_constructor_for(value) == nullptr && !lhsType->satisfies(value, true)) {
                unsatisfied_type_err(diagnoser, value, lhsType);
            }
            break;
        case Operation::Addition:
        case Operation::Subtraction:
            if(lhsType->kind() == BaseTypeKind::Pointer) {
                const auto rhsType = value->getType()->canonical();
                if(rhsType->kind() != BaseTypeKind::IntN) {
                    unsatisfied_type_err(diagnoser, value, lhsType);
                }
            } else if (!lhsType->satisfies(value, true)) {
                unsatisfied_type_err(diagnoser, value, lhsType);
            }
            break;
        default:
            break;
    }

}

// A by-value capture is owned by the callable environment. Moving it out of
// the lambda body would leave the environment partially moved; because the
// same callable can be invoked again, that is unsound without an FnOnce-style
// receiver. Reject the direct move forms until the Fn traits land.
static CapturedVariable* by_value_capture_root(Value* value, LambdaFunction* lambda) {
    if (value == nullptr) return nullptr;
    switch (value->val_kind()) {
        case ValueKind::CastedValue:
            return by_value_capture_root(value->as_casted_value_unsafe()->value, lambda);
        case ValueKind::UnsafeValue:
            return by_value_capture_root(static_cast<UnsafeValue*>(value)->getValue(), lambda);
        case ValueKind::Identifier: {
            auto* id = value->as_identifier_unsafe();
            if (id->linked && id->linked->kind() == ASTNodeKind::CapturedVariable) {
                auto* cap = id->linked->as_captured_var_unsafe();
                return cap->capture_by_ref ? nullptr : cap;
            }
            if (lambda != nullptr) {
                for (CapturedVariable* cap : lambda->captureList) {
                    if (cap == nullptr || cap->capture_by_ref) continue;
                    if (cap->name != id->value) continue;
                    if (cap->linked != nullptr && id->linked != nullptr &&
                        cap->linked != id->linked) continue;
                    return cap;
                }
            }
            return nullptr;
        }
        case ValueKind::AccessChain: {
            auto* chain = value->as_access_chain_unsafe();
            if (!chain->values.empty()) return by_value_capture_root(chain->values[0], lambda);
            return nullptr;
        }
        default:
            return nullptr;
    }
}

static bool moves_noncopy_capture(Value* value, LambdaFunction* lambda) {
    if (value == nullptr) return false;
    auto* cap = by_value_capture_root(value, lambda);
    if (cap == nullptr) return false;
    BaseType* type = value->getType();
    if (type == nullptr) return false;
    type = type->canonical();
    if (type == nullptr || type->isReferenceCanonical()) return false;
    return type->requires_destructor();
}

static VariableIdentifier* capture_identifier(Value* value) {
    while (value != nullptr) {
        if (value->val_kind() == ValueKind::UnsafeValue) {
            value = static_cast<UnsafeValue*>(value)->getValue();
        } else if (value->val_kind() == ValueKind::CastedValue) {
            value = value->as_casted_value_unsafe()->value;
        } else if (value->val_kind() == ValueKind::AccessChain &&
                   value->as_access_chain_unsafe()->values.size() == 1) {
            value = value->as_access_chain_unsafe()->values[0];
        } else {
            break;
        }
    }
    if (value == nullptr || value->val_kind() != ValueKind::Identifier) return nullptr;
    auto* id = value->as_identifier_unsafe();
    if (id->linked != nullptr &&
        id->linked->kind() == ASTNodeKind::CapturedVariable) {
        return id;
    }
    return nullptr;
}

static bool allow_capture_move(Value* value, LambdaFunction* lambda) {
    if (lambda == nullptr) return false;
    if (!lambda->capture_target_once && !lambda->inferred_capture_target) return false;
    auto* id = capture_identifier(value);
    if (id == nullptr) return false;
    auto* cap = id->linked->as_captured_var_unsafe();
    if (cap->capture_by_ref || cap->moved_out) return false;
    if (lambda->inferred_capture_target) {
        lambda->capture_target_once = true;
    }
    cap->moved_out = true;
    id->capture_move = true;
    return true;
}

void TypeVerifier::VisitReturnStmt(ReturnStatement *node) {
    check_index_move(node->value);
    if (node->value != nullptr && current_func_type != nullptr) {
        mark_lambda_target(node->value, current_func_type->returnType);
    }
    RecursiveVisitor::VisitReturnStmt(node);
    auto& value = node->value;
        if(current_lambda != nullptr && moves_noncopy_capture(value, current_lambda) &&
            !allow_capture_move(value, current_lambda)) {
            diagnoser.error(value).with_code("SAFE-MOVE-002")
                << "cannot move a by-value callback capture out of a reusable "
                   "callback; capture it by reference or use an explicit "
                   "once-callback";
        }
    if (value && captures_function_local_storage(value, capture_escape_locals)) {
        diagnoser.error(value).with_code("SAFE-LIFE-001")
            << "cannot return a function value that borrows function-local "
               "storage by reference; capture by value, move the referent to "
               "the heap, or keep the callback call-scoped";
        return;
    }
    if (value) {
        const auto func_type = current_func_type;
        if(func_type->data.signature_resolved && func_type->returnType) {
            const auto func = func_type->as_function();
            if(func && func->is_constructor_fn()) {
                return;
            }
            // async functions/closures return FutureHandle<T>, but `return expr`
            // must produce the inner T (design Section 15).
            BaseType* expected_type = func_type->isAsync()
                ? func_type->inner_return_type()
                : (BaseType*) func_type->returnType;
            if (future_handle_missing_lifetime(expected_type) &&
                value != nullptr &&
                future_handle_has_nonstatic_lifetime(value->getType())) {
                diagnoser.error(value).with_code("SAFE-LIFE-001")
                    << "cannot return a FutureHandle whose frame borrows "
                       "function-local storage; declare the return lifetime "
                       "(for example FutureHandle<'a, T>) or use a 'static "
                       "handle";
                return;
            }
            require_unsafe_for_capture(*this, value, expected_type, value);
            if (value != nullptr && value->getType() != nullptr) {
                std::unordered_set<MembersContainer*> capture_visiting;
                if (contains_borrowed_capturing_function(value->getType(), capture_visiting)) {
                    diagnoser.error(value).with_code("SAFE-LIFE-001")
                        << "cannot return a callback whose capture environment borrows \
function-local storage; keep the callback call-scoped or move the referent to \
static/heap storage";
                }
            }
            const auto implicit = expected_type->implicit_constructor_for(value);
            if (implicit &&
                // this check means current function is not the implicit constructor we're trying to link for value
                // basically an implicit constructor can has a value returned of a type for which it's an implicit constructor of (in comptime)
                implicit != func_type &&
                // this check means current function's parent (if it's inside a struct) is not the same parent as the implicit constructor parent
                // meaning implicit constructor and the function that's going to use the implicit constructor can't be inside same container
                (func && func->parent() != implicit->parent())
            ) {
                // TODO: handle implicit constructor
                return;
            }
            if(!expected_type->satisfies(value, false)) {
                unsatisfied_type_err(diagnoser, value, expected_type);
            }
        }
    } else {
        const auto func_type = current_func_type;
        if(func_type->returnType && func_type->returnType->kind() != BaseTypeKind::Void) {
            const auto func = func_type->as_function();
            BaseType* expected_type = func_type->isAsync()
                ? func_type->inner_return_type()
                : (BaseType*) func_type->returnType;
            if(expected_type != nullptr && expected_type->kind() != BaseTypeKind::Void) {
                diagnoser.error(node) << "function expects a non void return of type '" << expected_type->representation() << "'";
            }
        }
    }

}

// -------- Client error policy (lang/docs/web-stack-plan.md §3.15d) --------

namespace {

    /**
     * `std::Result<T, E>`. Client code must consume it: a discarded Result is a
     * failure nobody handles, and the failure mode in a browser is a silently
     * broken tab (the JS target cannot unwind). Matched by declaration, not by
     * spelling, so a user type named `Result` elsewhere is unaffected.
     */
    bool is_std_result_type(BaseType* type) {
        if (type == nullptr) return false;
        VariantDefinition* variant = type->get_direct_linked_variant();
        if (variant == nullptr || variant->name_view() != "Result") return false;
        ASTNode* parent = variant->parent();
        if (parent == nullptr || parent->kind() != ASTNodeKind::NamespaceDecl) return false;
        return ((Namespace*) parent)->identifier == "std";
    }

}

void TypeVerifier::report_discarded_result(Value* value) {
    if (!target_data.client || value == nullptr) return;
    // A discarded call/chain statement does not always carry the chain's type,
    // so fall back to the type of the value it ends on.
    auto type = value->getType();
    if (type == nullptr && value->val_kind() == ValueKind::AccessChain) {
        auto chain = value->as_access_chain_unsafe();
        if (!chain->values.empty()) type = chain->values.back()->getType();
    }
    if (!is_std_result_type(type)) return;
    diagnoser.error(value).with_code("WEB-CLIENT-001")
        << "unhandled 'Result' in client code; a client module must consume the result "
           "(bind it, match on it, or discard it deliberately with 'var _ = ...')";
}

void TypeVerifier::VisitValueWrapper(ValueWrapperNode* node) {
    RecursiveVisitor::VisitValueWrapper(node);
    report_discarded_result(node->value);
}

void TypeVerifier::VisitAccessChainNode(AccessChainNode* node) {
    RecursiveVisitor::VisitAccessChainNode(node);
    // Only a `chain` used as a statement lands here; the same value nested in an
    // expression is never the child of an `AccessChainNode`.
    report_discarded_result(&node->chain);
}

void TypeVerifier::VisitDeleteStmt(DestructStmt* node) {
    auto type = node->identifier->getType()->canonical();
    if(!type->is_pointer_or_ref()) {
        diagnoser.error("destruct cannot be called on a value that isn't a pointer or reference", node->identifier);
    }
}

static void collect_reference_types(BaseType* type, std::vector<ReferenceType*>& refs,
                                    bool descend_functions = true) {
    if (type == nullptr) return;
    switch (type->kind()) {
        case BaseTypeKind::Reference: {
            auto* ref = type->as_reference_type_unsafe();
            refs.push_back(ref);
            collect_reference_types(ref->type, refs, descend_functions);
            break;
        }
        case BaseTypeKind::Pointer:
            collect_reference_types(type->as_pointer_type_unsafe()->type, refs, descend_functions);
            break;
        case BaseTypeKind::Array:
            collect_reference_types(type->as_array_type_unsafe()->elem_type, refs, descend_functions);
            break;
        case BaseTypeKind::Generic: {
            auto* gen = type->as_generic_type_unsafe();
            for (auto& arg : gen->types) collect_reference_types(arg, refs, descend_functions);
            break;
        }
        case BaseTypeKind::Function: {
            if (!descend_functions) break;
            auto* fn = type->as_function_type_unsafe();
            for (auto& param : fn->params) {
                if (param) collect_reference_types(param->type, refs, descend_functions);
            }
            collect_reference_types(fn->returnType, refs, descend_functions);
            break;
        }
        default:
            break;
    }
}

// Rust-style signature elision, limited to the cases we can represent now:
// - a method with a self reference ties elided outputs to 'self;
// - one input lifetime ties elided outputs to it;
// - one elided input + elided output get the internal 'elided name;
// - multiple distinct input lifetimes require an explicit output lifetime.
// A synthetic name is used instead of inventing a declaration, so ordinary
// declaration validation does not reject it.
static constexpr chem::string_view kElidedLifetime("elided");

/**
 * A concrete variant return that carries borrows in its payload gets the full
 * inferred parameter union (variant payloads can alias any input). Generic
 * wrapper variants such as `Option<&T>` whose master declaration stores only
 * a bare type parameter keep the legacy receiver-origin method elision rule;
 * a generic variant with a fixed reference payload still gets the union.
 */
static bool variant_decl_uses_full_inferred_origin(VariantDefinition* vd) {
    if (vd == nullptr) return false;
    if (vd->generic_parent == nullptr ||
        vd->generic_parent->kind() != ASTNodeKind::GenericVariantDecl) {
        return true;
    }
    VariantDefinition* body =
        vd->generic_parent->as_gen_variant_decl_unsafe()->master_impl;
    if (body == nullptr) body = vd;
    for (BaseDefMember* member : body->variables()) {
        if (member == nullptr ||
            member->kind() != ASTNodeKind::VariantMember) {
            continue;
        }
        auto* variant = member->as_variant_member_unsafe();
        if (variant == nullptr) continue;
        for (auto& entry : variant->values) {
            auto* param = entry.second;
            if (param != nullptr &&
                origin_type_carries_borrow(
                    const_cast<BaseType*>(param->type.getType()))) {
                return true;
            }
        }
    }
    return false;
}

void apply_signature_lifetime_elision(FunctionDeclaration* decl, ASTDiagnoser& diagnoser) {
    std::vector<ReferenceType*> params;
    for (auto* param : decl->params) {
        if (param) collect_reference_types(const_cast<BaseType*>(param->type.getType()), params, false);
    }
    std::vector<ReferenceType*> returns;
    collect_reference_types(const_cast<BaseType*>(decl->returnType.getType()), returns, false);

    BaseType* return_type = const_cast<BaseType*>(decl->returnType.getType());
    const bool return_carries_borrow = origin_type_carries_borrow(return_type);
    std::vector<uint32_t> borrow_param_indices;
    for (size_t i = 0; i < decl->params.size(); ++i) {
        FunctionParam* param = decl->params[i];
        if (param != nullptr &&
            origin_type_carries_borrow(const_cast<BaseType*>(param->type.getType()))) {
            borrow_param_indices.push_back(static_cast<uint32_t>(i));
        }
    }

    if (returns.empty() && !return_carries_borrow) return;

    const bool has_explicit_binders = decl->generic_parent != nullptr &&
        !decl->generic_parent->lifetime_params.empty();
    bool has_written_lifetimes = decl->return_origin.uses_explicit_lifetime_syntax;
    if (!has_written_lifetimes) {
        if (!decl->return_lifetime.empty() ||
            origin_type_has_written_lifetime(return_type)) {
            has_written_lifetimes = true;
        } else {
            for (FunctionParam* param : decl->params) {
                if (param != nullptr &&
                    origin_type_has_written_lifetime(
                        const_cast<BaseType*>(param->type.getType()))) {
                    has_written_lifetimes = true;
                    break;
                }
            }
        }
    }
    const bool explicit_lifetime_syntax =
        has_explicit_binders || has_written_lifetimes;

    bool has_self_ref = false;
    uint32_t self_ref_index = 0xFFFFFFFFu;
    for (size_t pi = 0; pi < decl->params.size(); ++pi) {
        auto* param = decl->params[pi];
        if (param && (param->name_view() == "self" ||
                      param->name_view() == "this")) {
            BaseType* pt = param->type
                               ? const_cast<BaseType*>(param->type.getType())
                               : nullptr;
            BaseType* ptc = pt ? pt->canonical() : nullptr;
            if ((pt != nullptr && pt->kind() == BaseTypeKind::Reference) ||
                (ptc != nullptr && ptc->kind() == BaseTypeKind::Reference)) {
                has_self_ref = true;
                self_ref_index = static_cast<uint32_t>(pi);
                break;
            }
        }
    }
    // Additive origin inference: functions with no lifetime binders and no
    // explicit lifetime syntax get the conservative union of every
    // reference/borrow-carrying parameter as their return origin. Legacy
    // explicit-lifetime declarations keep their existing region semantics.
    // Methods returning an aggregate wrapper (`Option<&T>`, a ref-holding
    // struct/array) use the receiver's origin when `&self` is present, matching
    // the legacy method elision rule; direct reference returns keep the union.
    if (!decl->return_origin.from_annotation &&
        decl->return_origin.kind == ReturnOriginKind::ExistingLifetime &&
        !explicit_lifetime_syntax && return_carries_borrow) {
        decl->return_origin.kind = ReturnOriginKind::InferredUnion;
        decl->return_origin.source_param_indices = borrow_param_indices;
        if (has_self_ref) {
            BaseType* rtc = return_type ? return_type->canonical() : nullptr;
            const bool direct_ref =
                (return_type != nullptr &&
                 return_type->kind() == BaseTypeKind::Reference) ||
                (rtc != nullptr && rtc->kind() == BaseTypeKind::Reference);
            // A variant payload can carry borrows from any parameter, not just
            // the receiver. Only ExplicitFrom enforces a return-mask subset at
            // MIR check time, so do not silently narrow an inferred variant
            // return to `&self`; keep the full conservative union instead.
            ASTNode* return_node =
                rtc != nullptr ? rtc->get_direct_linked_canonical_node()
                               : nullptr;
            const bool variant_return =
                return_node != nullptr &&
                return_node->kind() == ASTNodeKind::VariantDecl &&
                variant_decl_uses_full_inferred_origin(
                    return_node->as_variant_def_unsafe());
            if (!direct_ref && !variant_return) {
                decl->return_origin.source_param_indices.clear();
                if (std::find(borrow_param_indices.begin(),
                              borrow_param_indices.end(),
                              self_ref_index) != borrow_param_indices.end()) {
                    decl->return_origin.source_param_indices.push_back(
                        self_ref_index);
                }
            }
        }
        decl->return_origin.includes_static = false;
        decl->return_origin.resolved = true;
    }

    chem::string_view explicit_input;
    int explicit_count = 0;
    bool has_elided_input = false;
    for (auto* ref : params) {
        if (!ref->lifetime.empty() && ref->lifetime != kElidedLifetime) {
            if (explicit_count == 0) explicit_input = ref->lifetime;
            else if (explicit_input != ref->lifetime) explicit_count = 2;
            explicit_count = explicit_count == 0 ? 1 : explicit_count;
        } else {
            has_elided_input = true;
        }
    }

    const bool from_static_only =
        decl->return_origin.kind == ReturnOriginKind::ExplicitFrom &&
        decl->return_origin.includes_static &&
        decl->return_origin.source_param_indices.empty();

    chem::string_view chosen;
    if (from_static_only) {
        chosen = "static";
        for (auto* ref : params) {
            if (ref->lifetime.empty()) ref->lifetime = kElidedLifetime;
        }
    } else if (has_self_ref) {
        chosen = "self";
    } else if (explicit_count == 1) {
        chosen = explicit_input;
    } else if (params.size() == 1 && has_elided_input) {
        chosen = kElidedLifetime;
        if (params[0]->lifetime.empty()) params[0]->lifetime = kElidedLifetime;
    } else if (params.empty()) {
        // No input lifetime to infer from. Keep the existing permissive
        // behavior until the borrow checker rejects the escape in M4.
        chosen = kElidedLifetime;
    } else {
        bool any_elided_return = false;
        for (auto* ref : returns) {
            if (ref->lifetime.empty()) {
                any_elided_return = true;
                break;
            }
        }
        if (!any_elided_return) {
            return;
        }
        if (decl->return_origin.kind == ReturnOriginKind::ExplicitFrom &&
            explicit_count == 0 && !has_explicit_binders) {
            // `@from(...)` supplies the return origin explicitly. Use the
            // synthetic elided region for the current region engine; A1.1's
            // mask pass consumes source_param_indices / includes_static.
            chosen = kElidedLifetime;
            for (auto* ref : params) {
                if (ref->lifetime.empty()) ref->lifetime = kElidedLifetime;
            }
        } else if (explicit_count >= 2 || has_explicit_binders) {
            diagnoser.error(decl->get_location()) << "missing lifetime specifier: cannot infer the output lifetime from multiple input lifetimes";
            return;
        } else {
            // No explicit lifetime binders/syntax: default union origin over
            // all reference-carrying parameters. The synthetic elided region
            // keeps the current region checker conservative (all inputs may
            // alias the result).
            chosen = kElidedLifetime;
            for (auto* ref : params) {
                if (ref->lifetime.empty()) ref->lifetime = chosen;
            }
        }
    }

    for (auto* ref : returns) {
        if (ref->lifetime.empty()) ref->lifetime = chosen;
    }
}

namespace {

/**
 * Sequential pre-pass mirroring the declarations TypeVerifier visits: generic
 * declarations contribute only their master implementation (instantiations are
 * not type-checked here), so elision mutates each shared declaration once
 * before parallel per-file verification begins.
 */
struct LifetimeElisionPreparation : RecursiveVisitor<LifetimeElisionPreparation> {
    ASTDiagnoser& diagnoser;

    explicit LifetimeElisionPreparation(ASTDiagnoser& diagnoser) : diagnoser(diagnoser) {}

    void VisitFunctionDecl(FunctionDeclaration* node) {
        if (node == nullptr) return;
        apply_signature_lifetime_elision(node, diagnoser);
        RecursiveVisitor<LifetimeElisionPreparation>::VisitFunctionDecl(node);
    }

    void VisitGenericFuncDecl(GenericFuncDecl* node) {
        if (node != nullptr) visit(node->master_impl);
    }
    void VisitGenericTypeDecl(GenericTypeDecl* node) {
        if (node != nullptr) visit(node->master_impl);
    }
    void VisitGenericStructDecl(GenericStructDecl* node) {
        if (node != nullptr) visit(node->master_impl);
    }
    void VisitGenericUnionDecl(GenericUnionDecl* node) {
        if (node != nullptr) visit(node->master_impl);
    }
    void VisitGenericInterfaceDecl(GenericInterfaceDecl* node) {
        if (node != nullptr) visit(node->master_impl);
    }
    void VisitGenericVariantDecl(GenericVariantDecl* node) {
        if (node != nullptr) visit(node->master_impl);
    }
    void VisitGenericImplDecl(GenericImplDecl* node) {
        if (node != nullptr) visit(node->master_impl);
    }
};

} // namespace

void prepare_lifetime_elision(ASTDiagnoser& diagnoser, std::span<ASTNode*> nodes) {
    LifetimeElisionPreparation prep(diagnoser);
    for (auto* node : nodes) {
        if (node != nullptr) prep.visit(node);
    }
}

static bool is_lifetime_in_scope(const std::vector<chem::string_view>& scope, const chem::string_view& lifetime) {
    // Lexed lifetime values exclude the leading apostrophe (the lexer stores
    // `a` for `'a`), so the synthetic names use the same representation.
    if(lifetime == "static" || lifetime == "self" || lifetime == "elided") return true;
    if(lifetime == "'static" || lifetime == "'self" || lifetime == "'elided") return true;
    for(const auto declared : scope) {
        if(declared == lifetime) return true;
    }
    return false;
}

static chem::string_view hrtb_bare_lifetime(chem::string_view lifetime) {
    if (!lifetime.empty() && lifetime.front() == '\'') {
        return chem::string_view(lifetime.data() + 1, lifetime.size() - 1);
    }
    return lifetime;
}

static bool hrtb_is_binder(chem::string_view lifetime,
                           const std::vector<chem::string_view>& binders) {
    const auto bare = hrtb_bare_lifetime(lifetime);
    for (const auto binder : binders) {
        if (hrtb_bare_lifetime(binder) == bare) return true;
    }
    return false;
}

/** Does `type` mention a higher-ranked lifetime anywhere? */
static bool hrtb_type_mentions_lifetime(
        BaseType* type,
        const std::vector<chem::string_view>& binders) {
    if (type == nullptr) return false;
    switch (type->kind()) {
        case BaseTypeKind::Reference: {
            auto* ref = type->as_reference_type_unsafe();
            if (hrtb_is_binder(ref->lifetime, binders)) return true;
            return hrtb_type_mentions_lifetime(ref->type, binders);
        }
        case BaseTypeKind::Pointer:
            return hrtb_type_mentions_lifetime(
                type->as_pointer_type_unsafe()->type, binders);
        case BaseTypeKind::Array:
            return hrtb_type_mentions_lifetime(
                type->as_array_type_unsafe()->elem_type, binders);
        case BaseTypeKind::Generic: {
            auto* gen = type->as_generic_type_unsafe();
            for (const auto lt : gen->lifetime_args) {
                if (hrtb_is_binder(lt, binders)) return true;
            }
            for (auto& arg : gen->types) {
                if (hrtb_type_mentions_lifetime(arg, binders)) return true;
            }
            return false;
        }
        case BaseTypeKind::Function: {
            auto* fn = type->as_function_type_unsafe();
            for (auto* param : fn->params) {
                if (param && hrtb_type_mentions_lifetime(param->type, binders)) {
                    return true;
                }
            }
            return hrtb_type_mentions_lifetime(fn->returnType, binders);
        }
        default:
            return false;
    }
}

// A by-value aggregate can be a higher-ranked parameter when every mention
// of the binder lives in a reference leaf (struct field, variant payload, or
// fixed-array element). Such a leaf is the same call input as a direct
// `&'a T` parameter; the MIR region signature records its path so the
// call-site contract can bind the leaf's loan.
// Map a lifetime name written on an aggregate declaration field (`'a`) to the
// instantiation's actual lifetime argument (`'b`) before testing the binder.
static chem::string_view hrtb_map_field_lifetime(
        chem::string_view lifetime,
        const std::vector<chem::string_view>& decl_lifetimes,
        const std::vector<chem::string_view>& actual_lifetimes) {
    const auto bare = hrtb_bare_lifetime(lifetime);
    for (size_t i = 0; i < decl_lifetimes.size(); ++i) {
        if (hrtb_bare_lifetime(decl_lifetimes[i]) == bare) {
            return i < actual_lifetimes.size() ? actual_lifetimes[i] : lifetime;
        }
    }
    return lifetime;
}

// A generic declaration body spells a payload/field as its type parameter
// (`T` in `Option<T>`). Substitute a direct type-parameter reference from the
// concrete generic argument list before checking whether that payload carries
// a higher-ranked lifetime.
static BaseType* hrtb_substitute_type_param(BaseType* type, GenericType* actual) {
    if (type == nullptr || actual == nullptr) return type;
    ASTNode* linked = nullptr;
    if (type->kind() == BaseTypeKind::Generic) {
        auto* gen = type->as_generic_type_unsafe();
        if (!gen->types.empty()) return type;
        linked = gen->referenced ? gen->referenced->linked : nullptr;
    } else if (type->kind() == BaseTypeKind::Linked) {
        linked = type->as_linked_type_unsafe()->linked;
    } else {
        return type;
    }
    if (linked == nullptr || linked->kind() != ASTNodeKind::GenericTypeParam) {
        return type;
    }
    auto* param = linked->as_generic_type_param_unsafe();
    if (param == nullptr || param->param_index >= actual->types.size()) return type;
    BaseType* substituted =
        const_cast<BaseType*>(actual->types[param->param_index].getType());
    return substituted != nullptr ? substituted : type;
}

// A retaining pointee is safe to expose to a higher-ranked callback when every
// reference inside it uses a lifetime the call contract can name: one of the
// callback's binders, a `'static` reference, or a free lifetime carried by a
// source/direct field (for example `&'a mut &'a T`, `&'a mut &'b T`, or
// `&'a mut &'static T`). The call-site retaining rule checks every source
// against every stored region, so a free lifetime is accepted only when the
// contract can map it. Elided/self lifetimes stay rejected.
static bool hrtb_pointee_retains_lifetimes_impl(
        BaseType* type,
        const std::vector<chem::string_view>& allowed,
        const std::vector<chem::string_view>& decl_lifetimes,
        const std::vector<chem::string_view>& actual_lifetimes,
        std::unordered_set<BaseType*>& visiting) {
    if (type == nullptr) return true;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr) canonical = type;
    if (!visiting.insert(canonical).second) return true;
    switch (canonical->kind()) {
        case BaseTypeKind::Reference: {
            auto* ref = canonical->as_reference_type_unsafe();
            const chem::string_view actual = hrtb_map_field_lifetime(
                ref->lifetime, decl_lifetimes, actual_lifetimes);
            if (!hrtb_is_binder(actual, allowed)) {
                return false;
            }
            return hrtb_pointee_retains_lifetimes_impl(
                ref->type, allowed, decl_lifetimes, actual_lifetimes, visiting);
        }
        case BaseTypeKind::Array:
            return hrtb_pointee_retains_lifetimes_impl(
                const_cast<BaseType*>(canonical->as_array_type_unsafe()->elem_type.getType()),
                allowed, decl_lifetimes, actual_lifetimes, visiting);
        case BaseTypeKind::Pointer:
            // Storing through a raw pointer requires an unsafe boundary.
            return true;
        case BaseTypeKind::Function:
        case BaseTypeKind::CapturingFunction:
        case BaseTypeKind::Dynamic:
            return false;
        case BaseTypeKind::Generic: {
            auto* gen = canonical->as_generic_type_unsafe();
            for (chem::string_view lifetime : gen->lifetime_args) {
                const chem::string_view actual = hrtb_map_field_lifetime(
                    lifetime, decl_lifetimes, actual_lifetimes);
                if (!hrtb_is_binder(actual, allowed)) {
                    return false;
                }
            }
            for (auto& arg : gen->types) {
                if (!hrtb_pointee_retains_lifetimes_impl(
                        const_cast<BaseType*>(arg.getType()), allowed,
                        decl_lifetimes, actual_lifetimes, visiting)) {
                    return false;
                }
            }
            break;
        }
        default:
            break;
    }
    auto* container = canonical->get_members_container();
    if (container == nullptr) return true;
    for (BaseDefMember* member : container->variables()) {
        if (member == nullptr) continue;
        if (member->kind() == ASTNodeKind::StructMember) {
            auto* field = member->as_struct_member_unsafe();
            if (field != nullptr && !hrtb_pointee_retains_lifetimes_impl(
                    const_cast<BaseType*>(field->type.getType()), allowed,
                    decl_lifetimes, actual_lifetimes, visiting)) {
                return false;
            }
        } else if (member->kind() == ASTNodeKind::VariantMember) {
            auto* variant = member->as_variant_member_unsafe();
            if (variant != nullptr) {
                for (auto& entry : variant->values) {
                    auto* param = entry.second;
                    if (param != nullptr && !hrtb_pointee_retains_lifetimes_impl(
                            const_cast<BaseType*>(param->type.getType()), allowed,
                            decl_lifetimes, actual_lifetimes, visiting)) {
                        return false;
                    }
                }
            }
        }
    }
    return true;
}

static bool hrtb_pointee_retains_lifetimes(
        BaseType* type,
        const std::vector<chem::string_view>& allowed,
        const std::vector<chem::string_view>& decl_lifetimes = {},
        const std::vector<chem::string_view>& actual_lifetimes = {}) {
    std::unordered_set<BaseType*> visiting;
    return hrtb_pointee_retains_lifetimes_impl(
        type, allowed, decl_lifetimes, actual_lifetimes, visiting);
}

/** Binders plus mapped container lifetimes and `'static` are nameable. */
static std::vector<chem::string_view> hrtb_allowed_lifetimes(
        const std::vector<chem::string_view>& binders,
        const std::vector<chem::string_view>& extra = {}) {
    std::vector<chem::string_view> allowed = binders;
    auto add = [&](chem::string_view lifetime) {
        if (lifetime.empty()) return;
        const auto bare = hrtb_bare_lifetime(lifetime);
        if (bare.empty() || bare == "elided" || bare == "self") return;
        for (chem::string_view existing : allowed) {
            if (hrtb_bare_lifetime(existing) == bare) return;
        }
        allowed.push_back(lifetime);
    };
    add("static");
    for (chem::string_view lifetime : extra) add(lifetime);
    return allowed;
}

static bool hrtb_type_mentions_mapped_binder(
        BaseType* type,
        const std::vector<chem::string_view>& decl_lifetimes,
        const std::vector<chem::string_view>& actual_lifetimes,
        const std::vector<chem::string_view>& binders) {
    if (type == nullptr) return false;
    switch (type->kind()) {
        case BaseTypeKind::Reference: {
            auto* ref = type->as_reference_type_unsafe();
            const auto actual = hrtb_map_field_lifetime(
                ref->lifetime, decl_lifetimes, actual_lifetimes);
            if (hrtb_is_binder(actual, binders)) return true;
            return hrtb_type_mentions_mapped_binder(
                ref->type, decl_lifetimes, actual_lifetimes, binders);
        }
        case BaseTypeKind::Pointer:
            return hrtb_type_mentions_mapped_binder(
                type->as_pointer_type_unsafe()->type, decl_lifetimes,
                actual_lifetimes, binders);
        case BaseTypeKind::Array:
            return hrtb_type_mentions_mapped_binder(
                type->as_array_type_unsafe()->elem_type, decl_lifetimes,
                actual_lifetimes, binders);
        case BaseTypeKind::Generic: {
            auto* gen = type->as_generic_type_unsafe();
            for (const auto lt : gen->lifetime_args) {
                const auto actual = hrtb_map_field_lifetime(
                    lt, decl_lifetimes, actual_lifetimes);
                if (hrtb_is_binder(actual, binders)) return true;
            }
            for (auto& arg : gen->types) {
                if (hrtb_type_mentions_mapped_binder(
                        arg, decl_lifetimes, actual_lifetimes, binders)) {
                    return true;
                }
            }
            return false;
        }
        default:
            return false;
    }
}

static bool hrtb_aggregate_param_ok_impl(
        BaseType* type,
        const std::vector<chem::string_view>& binders,
        std::vector<chem::string_view>* field_lifetimes,
        bool allow_nested,
        bool allow_wide_array,
        int aggregate_depth,
        bool collect_lifetimes,
        std::unordered_set<BaseType*>& visiting,
        const std::vector<chem::string_view>& parent_decl_lifetimes = {},
        const std::vector<chem::string_view>& parent_actual_lifetimes = {}) {
    if (type == nullptr) return false;
    BaseType* canonical = type->canonical();
    if (canonical == nullptr) canonical = type;
    if (!visiting.insert(canonical).second) return true;
    if (canonical->kind() == BaseTypeKind::Reference) {
        auto* ref = canonical->as_reference_type_unsafe();
        const chem::string_view actual = hrtb_map_field_lifetime(
            ref->lifetime, parent_decl_lifetimes, parent_actual_lifetimes);
        if (hrtb_is_binder(actual, binders)) {
            const auto allowed = hrtb_allowed_lifetimes(
                binders, parent_actual_lifetimes);
            if (!hrtb_pointee_retains_lifetimes(
                    ref->type, allowed, parent_decl_lifetimes,
                    parent_actual_lifetimes)) {
                return false;
            }
            if (field_lifetimes != nullptr && collect_lifetimes) {
                field_lifetimes->push_back(actual);
            }
            return true;
        }
        return !hrtb_type_mentions_mapped_binder(
            ref->type, parent_decl_lifetimes, parent_actual_lifetimes, binders);
    }
    if (canonical->kind() == BaseTypeKind::Array) {
        auto* array = canonical->as_array_type_unsafe();
        BaseType* elem = const_cast<BaseType*>(array->elem_type.getType());
        // MIR records one leaf path per constant element, bounded to 64. A
        // larger array of direct references uses one wildcard leaf at any
        // aggregate depth; an unsized array still has no mappable element
        // source and keeps the conservative HRTB rejection.
        const uint64_t count = array->get_array_size();
        if (elem == nullptr) return false;
        if (count > 64 && allow_wide_array &&
            elem->canonical() != nullptr &&
            elem->canonical()->kind() == BaseTypeKind::Reference) {
            // A large array of direct references is tracked with one
            // element-loan region instead of one path per element. The MIR
            // call contract records the leaf field path, so this works at any
            // aggregate depth.
            return hrtb_aggregate_param_ok_impl(
                elem, binders, field_lifetimes, false, false, aggregate_depth,
                collect_lifetimes, visiting, parent_decl_lifetimes,
                parent_actual_lifetimes);
        }
        if (count == 0 || count > 64) {
            return !hrtb_type_mentions_mapped_binder(
                elem, parent_decl_lifetimes, parent_actual_lifetimes, binders);
        }
        // Propagate the wide-array allowance through array elements so a
        // large reference array nested inside an array-of-structs keeps the
        // same wildcard leaf contract as a direct field.
        return hrtb_aggregate_param_ok_impl(
            elem, binders, field_lifetimes, true, allow_wide_array,
            aggregate_depth + 2, collect_lifetimes, visiting,
            parent_decl_lifetimes, parent_actual_lifetimes);
    }
    ASTNode* canonical_node = canonical->get_direct_linked_canonical_node();
    if (canonical_node != nullptr &&
        canonical_node->kind() == ASTNodeKind::VariantDecl) {
        VariantDefinition* vd = canonical_node->as_variant_def_unsafe();
        if (vd == nullptr) return false;
        VariantDefinition* body = vd;
        if (vd->generic_parent != nullptr &&
            vd->generic_parent->kind() == ASTNodeKind::GenericVariantDecl) {
            VariantDefinition* master =
                vd->generic_parent->as_gen_variant_decl_unsafe()->master_impl;
            if (master != nullptr) body = master;
        }
        std::vector<chem::string_view> decl_lifetimes;
        if (body->generic_parent != nullptr) {
            decl_lifetimes = body->generic_parent->lifetime_params;
        }
        auto* gt = (canonical->kind() == BaseTypeKind::Generic)
                       ? canonical->as_generic_type_unsafe()
                       : (type->kind() == BaseTypeKind::Generic
                              ? type->as_generic_type_unsafe()
                              : nullptr);
        std::vector<chem::string_view> actual_lifetimes = decl_lifetimes;
        if (gt != nullptr && gt->lifetime_args.size() == decl_lifetimes.size()) {
            actual_lifetimes.clear();
            for (chem::string_view lifetime : gt->lifetime_args) {
                actual_lifetimes.push_back(hrtb_map_field_lifetime(
                    lifetime, parent_decl_lifetimes, parent_actual_lifetimes));
            }
        }
        for (BaseDefMember* member : body->variables()) {
            auto* vm = member ? member->as_variant_member() : nullptr;
            if (vm == nullptr) continue;
            for (auto& entry : vm->values) {
                auto* param = entry.second;
                if (param == nullptr) continue;
                BaseType* ft = hrtb_substitute_type_param(
                    const_cast<BaseType*>(param->type.getType()), gt);
                if (ft == nullptr) continue;
                BaseType* fc = ft->canonical();
                if (fc == nullptr) continue;
                if (fc->kind() == BaseTypeKind::Reference) {
                    auto* ref = fc->as_reference_type_unsafe();
                    const auto bare = hrtb_bare_lifetime(ref->lifetime);
                    chem::string_view actual = ref->lifetime;
                    for (size_t i = 0; i < decl_lifetimes.size(); ++i) {
                        if (hrtb_bare_lifetime(decl_lifetimes[i]) == bare) {
                            if (i < actual_lifetimes.size()) actual = actual_lifetimes[i];
                            break;
                        }
                    }
                    if (hrtb_is_binder(actual, binders)) {
                        const auto allowed =
                            hrtb_allowed_lifetimes(binders, actual_lifetimes);
                        if (!hrtb_pointee_retains_lifetimes(
                                ref->type, allowed, decl_lifetimes,
                                actual_lifetimes)) {
                            return false;
                        }
                        if (field_lifetimes != nullptr && collect_lifetimes) {
                            field_lifetimes->push_back(actual);
                        }
                        continue;
                    }
                }
                if (hrtb_type_mentions_mapped_binder(
                        ft, decl_lifetimes, actual_lifetimes, binders)) {
                    if (!allow_nested ||
                        !hrtb_aggregate_param_ok_impl(
                            ft, binders, field_lifetimes, true, false,
                            aggregate_depth + 1, collect_lifetimes, visiting,
                            decl_lifetimes, actual_lifetimes)) {
                        return false;
                    }
                }
            }
        }
        return true;
    }
    StructDefinition* sd = canonical->get_direct_linked_struct();
    if (sd == nullptr) {
        ASTNode* node = canonical->get_direct_linked_canonical_node();
        if (node != nullptr && node->kind() == ASTNodeKind::StructDecl) {
            sd = node->as_struct_def_unsafe();
        }
    }
    if (sd == nullptr) return false;
    StructDefinition* body = sd;
    if (sd->generic_parent != nullptr &&
        sd->generic_parent->kind() == ASTNodeKind::GenericStructDecl) {
        StructDefinition* master =
            sd->generic_parent->as_gen_struct_def_unsafe()->master_impl;
        if (master != nullptr) body = master;
    }
    std::vector<chem::string_view> decl_lifetimes = body->lifetime_params;
    if (decl_lifetimes.empty() && body->generic_parent != nullptr) {
        decl_lifetimes = body->generic_parent->lifetime_params;
    }
    auto* gt = (canonical->kind() == BaseTypeKind::Generic)
                   ? canonical->as_generic_type_unsafe()
                   : (type->kind() == BaseTypeKind::Generic
                          ? type->as_generic_type_unsafe()
                          : nullptr);
    std::vector<chem::string_view> actual_lifetimes = decl_lifetimes;
    if (gt != nullptr && gt->lifetime_args.size() == decl_lifetimes.size()) {
        actual_lifetimes.clear();
        for (chem::string_view lifetime : gt->lifetime_args) {
            actual_lifetimes.push_back(hrtb_map_field_lifetime(
                lifetime, parent_decl_lifetimes, parent_actual_lifetimes));
        }
    }
    for (BaseDefMember* member : body->variables()) {
        auto* sm = member ? member->as_struct_member() : nullptr;
        if (sm == nullptr) continue;
        BaseType* ft = hrtb_substitute_type_param(
            const_cast<BaseType*>(sm->type.getType()), gt);
        if (ft == nullptr) continue;
        BaseType* fc = ft->canonical();
        if (fc == nullptr) continue;
        if (fc->kind() == BaseTypeKind::Reference) {
            auto* ref = fc->as_reference_type_unsafe();
            const auto bare = hrtb_bare_lifetime(ref->lifetime);
            chem::string_view actual = ref->lifetime;
            for (size_t i = 0; i < decl_lifetimes.size(); ++i) {
                if (hrtb_bare_lifetime(decl_lifetimes[i]) == bare) {
                    if (i < actual_lifetimes.size()) actual = actual_lifetimes[i];
                    break;
                }
            }
            if (hrtb_is_binder(actual, binders)) {
                const auto allowed =
                    hrtb_allowed_lifetimes(binders, actual_lifetimes);
                if (!hrtb_pointee_retains_lifetimes(
                        ref->type, allowed, decl_lifetimes,
                        actual_lifetimes)) {
                    return false;
                }
                if (field_lifetimes != nullptr && collect_lifetimes) {
                    field_lifetimes->push_back(actual);
                }
                continue;
            }
        }
        if (hrtb_type_mentions_mapped_binder(
                ft, decl_lifetimes, actual_lifetimes, binders)) {
            // A nested aggregate may carry the binder in its own direct
            // reference fields. Validate it recursively and expose its leaf
            // lifetimes as result sources; MIR follows the aggregate's
            // field-source chain to keep those loans alive.
            if (!allow_nested ||
                !hrtb_aggregate_param_ok_impl(ft, binders, field_lifetimes, true,
                                             allow_wide_array,
                                             aggregate_depth + 1,
                                             collect_lifetimes, visiting,
                                             decl_lifetimes, actual_lifetimes)) {
                return false;
            }
        }
    }
    return true;
}

static bool hrtb_aggregate_param_ok(
        BaseType* type,
        const std::vector<chem::string_view>& binders,
        std::vector<chem::string_view>* field_lifetimes = nullptr,
        bool allow_nested = false) {
    std::unordered_set<BaseType*> visiting;
    BaseType* canonical = type ? type->canonical() : nullptr;
    const bool top_level =
        canonical != nullptr &&
        (canonical->kind() == BaseTypeKind::Array ||
         canonical->get_direct_linked_struct() != nullptr ||
         canonical->kind() == BaseTypeKind::Generic);
    return hrtb_aggregate_param_ok_impl(type, binders, field_lifetimes,
                                        allow_nested, top_level, 0, true,
                                        visiting);
}
/** Collect the single lifetime carried by a nested FutureHandle result. */
static void collect_future_lifetimes_ast(
        BaseType* type, std::vector<chem::string_view>& future_lifetimes,
        std::vector<chem::string_view>& aggregate_lifetimes,
        std::unordered_set<BaseType*>& visiting, unsigned depth = 0) {
    if (type == nullptr || depth > 8) return;
    auto add_unique = [](std::vector<chem::string_view>& out,
                         chem::string_view value) {
        if (value.empty() || value == "static" || value == "'static") return;
        const auto bare = hrtb_bare_lifetime(value);
        for (chem::string_view existing : out) {
            if (hrtb_bare_lifetime(existing) == bare) return;
        }
        out.push_back(value);
    };
    if (is_future_handle_ast_type(type)) {
        if (GenericType* gen = future_handle_generic(type)) {
            for (chem::string_view lt : gen->lifetime_args) {
                add_unique(future_lifetimes, lt);
            }
        }
        return;
    }
    if (depth == 0 && type->kind() == BaseTypeKind::Generic) {
        for (chem::string_view lt : type->as_generic_type_unsafe()->lifetime_args) {
            add_unique(aggregate_lifetimes, lt);
        }
    }
    BaseType* canonical = type->canonical();
    if (canonical == nullptr || !visiting.insert(canonical).second) return;
    if (is_future_handle_ast_type(canonical)) {
        if (GenericType* gen = future_handle_generic(canonical)) {
            for (chem::string_view lt : gen->lifetime_args) {
                add_unique(future_lifetimes, lt);
            }
        }
        return;
    }
    switch (canonical->kind()) {
        case BaseTypeKind::Reference:
            collect_future_lifetimes_ast(
                const_cast<BaseType*>(canonical->as_reference_type_unsafe()->type),
                future_lifetimes, aggregate_lifetimes, visiting, depth + 1);
            return;
        case BaseTypeKind::Array:
            collect_future_lifetimes_ast(
                const_cast<BaseType*>(canonical->as_array_type_unsafe()->elem_type.getType()),
                future_lifetimes, aggregate_lifetimes, visiting, depth + 1);
            return;
        case BaseTypeKind::Generic: {
            auto* gen = canonical->as_generic_type_unsafe();
            for (auto& arg : gen->types) {
                collect_future_lifetimes_ast(
                    const_cast<BaseType*>(arg.getType()), future_lifetimes,
                    aggregate_lifetimes, visiting, depth + 1);
            }
            break;
        }
        case BaseTypeKind::CapturingFunction: {
            auto* cap = canonical->as_capturing_func_type_unsafe();
            if (cap->capture_env) {
                collect_future_lifetimes_ast(
                    const_cast<BaseType*>(cap->capture_env.getType()),
                    future_lifetimes, aggregate_lifetimes, visiting, depth + 1);
            }
            return;
        }
        case BaseTypeKind::Function:
        case BaseTypeKind::Pointer:
            return;
        default:
            break;
    }
    auto* container = canonical->get_members_container();
    if (container == nullptr) return;
    for (BaseDefMember* member : container->variables()) {
        if (member == nullptr) continue;
        if (member->kind() == ASTNodeKind::StructMember) {
            auto* field = member->as_struct_member_unsafe();
            if (field != nullptr) {
                collect_future_lifetimes_ast(
                    const_cast<BaseType*>(field->type.getType()),
                    future_lifetimes, aggregate_lifetimes, visiting, depth + 1);
            }
        } else if (member->kind() == ASTNodeKind::VariantMember) {
            auto* variant = member->as_variant_member_unsafe();
            if (variant != nullptr) {
                for (auto& entry : variant->values) {
                    auto* param = entry.second;
                    if (param != nullptr) {
                        collect_future_lifetimes_ast(
                            const_cast<BaseType*>(param->type.getType()),
                            future_lifetimes, aggregate_lifetimes, visiting,
                            depth + 1);
                    }
                }
            }
        }
    }
}

/**
 * Source lifetimes a callback result may borrow from. A direct reference
 * parameter supplies its own lifetime; a FutureHandle parameter supplies its
 * frame lifetime; a single-level aggregate supplies its direct reference
 * fields. A `'static` result needs no source.
 */
static bool function_type_future_return_sources(
        FunctionType* type,
        const std::vector<chem::string_view>& return_lifetimes,
        std::vector<chem::string_view>& sources) {
    auto add_source = [&](chem::string_view lifetime) {
        if (lifetime.empty() || lifetime == "static" ||
            lifetime == "'static") {
            return;
        }
        const auto bare = hrtb_bare_lifetime(lifetime);
        for (chem::string_view existing : sources) {
            if (hrtb_bare_lifetime(existing) == bare) return;
        }
        sources.push_back(lifetime);
    };
    for (FunctionParam* param : type->params) {
        BaseType* pt = param ? param->type : nullptr;
        if (pt == nullptr) continue;
        BaseType* canonical = pt->canonical();
        if (canonical != nullptr && canonical->kind() == BaseTypeKind::Reference) {
            add_source(canonical->as_reference_type_unsafe()->lifetime);
            continue;
        }
        if (is_future_handle_ast_type(pt)) {
            if (GenericType* gen = future_handle_generic(pt)) {
                for (chem::string_view lifetime : gen->lifetime_args) {
                    add_source(lifetime);
                }
            }
            continue;
        }
        std::vector<chem::string_view> fields;
        if (!return_lifetimes.empty() &&
            hrtb_aggregate_param_ok(pt, return_lifetimes, &fields)) {
            for (chem::string_view lifetime : fields) add_source(lifetime);
        }
    }
    return !sources.empty();
}

void TypeVerifier::VisitCapturingFunctionType(CapturingFunctionType* type) {
    // The inner function type is visited with this flag set so `VisitFunctionType`
    // can apply the stricter capture rule even when the erased instance cannot
    // be resolved back to a FunctionType here.
    const bool saved = inside_capturing_function_type;
    inside_capturing_function_type = true;
    RecursiveVisitor<TypeVerifier>::VisitCapturingFunctionType(type);
    inside_capturing_function_type = saved;
}

void TypeVerifier::VisitFunctionType(FunctionType* type) {
    const auto before = lifetime_scope.size();
    if (type != nullptr) {
        for (const auto binder : type->binder_lifetimes) {
            lifetime_scope.push_back(binder);
        }
        if (!type->binder_lifetimes.empty()) {
            // Direct reference parameters are the call's region inputs. A
            // multi-borrow callback is accepted by the borrow checker only
            // when every referent is a local/temporary (the loans are pinned
            // until function exit); nested aggregates still need field-wise
            // region inference and are rejected below.
            std::vector<ReferenceType*> param_refs;
            for (auto* param : type->params) {
                if (param != nullptr) {
                    collect_reference_types(param->type, param_refs, false);
                }
            }
            std::vector<std::vector<chem::string_view>> aggregate_field_lifetimes;
            aggregate_field_lifetimes.resize(type->params.size());
            for (size_t pi = 0; pi < type->params.size(); ++pi) {
                auto* param = type->params[pi];
                BaseType* pt = param ? param->type : nullptr;
                if (pt != nullptr && pt->kind() != BaseTypeKind::Reference &&
                    hrtb_type_mentions_lifetime(pt, type->binder_lifetimes)) {
                    hrtb_aggregate_param_ok(pt, type->binder_lifetimes,
                                            &aggregate_field_lifetimes[pi], true);
                }
            }
            std::vector<chem::string_view> free_ref_lifetimes;
            for (auto* param : type->params) {
                BaseType* ptype = param ? param->type : nullptr;
                BaseType* pcanonical =
                    ptype != nullptr ? ptype->canonical() : nullptr;
                if (pcanonical != nullptr &&
                    pcanonical->kind() == BaseTypeKind::Reference) {
                    free_ref_lifetimes.push_back(
                        pcanonical->as_reference_type_unsafe()->lifetime);
                }
            }
            const auto allowed_param_lifetimes = hrtb_allowed_lifetimes(
                type->binder_lifetimes, free_ref_lifetimes);
            for (auto* param : type->params) {
                if (param == nullptr) continue;
                BaseType* pt = param->type;
                const bool direct_ref =
                    pt != nullptr && pt->kind() == BaseTypeKind::Reference;
                const bool direct_binder_ref =
                    direct_ref && hrtb_is_binder(
                        pt->as_reference_type_unsafe()->lifetime,
                        type->binder_lifetimes);
                if (direct_binder_ref &&
                    !hrtb_pointee_retains_lifetimes(
                        pt->as_reference_type_unsafe()->type,
                        allowed_param_lifetimes)) {
                    auto& d = diagnoser.error(current_func_type
                                                  ? current_func_type->get_location()
                                                  : SourceLocation(0));
                    d.with_code("SAFE-BORROW-099");
                    d << "a higher-ranked reference pointee may only contain references with a binder, a direct-reference source lifetime, or 'static";
                } else if (!direct_ref &&
                           hrtb_type_mentions_lifetime(pt, type->binder_lifetimes) &&
                           !hrtb_aggregate_param_ok(pt, type->binder_lifetimes,
                                                    nullptr, true)) {
                    auto& d = diagnoser.error(current_func_type
                                                  ? current_func_type->get_location()
                                                  : SourceLocation(0));
                    d.with_code("SAFE-BORROW-099");
                    d << "a higher-ranked parameter must be a direct reference or an aggregate of reference fields; reference-capable nested storage is not supported";
                }
            }

            // A higher-ranked result may borrow the one input. It must be a
            // direct reference at the same binder (or an independent
            // `'static` result); an aggregate carrying the binder, a different
            // binder, or an unbound outer lifetime cannot be mapped to the
            // caller's argument loan and is rejected.
            BaseType* return_type =
                const_cast<BaseType*>(type->returnType.getType());
            ReferenceType* return_ref = nullptr;
            if (return_type != nullptr &&
                return_type->kind() == BaseTypeKind::Reference) {
                return_ref = return_type->as_reference_type_unsafe();
            }
            if (return_ref != nullptr) {
                if (hrtb_type_mentions_lifetime(return_ref->type,
                                                type->binder_lifetimes)) {
                    auto& d = diagnoser.error(current_func_type
                                                  ? current_func_type->get_location()
                                                  : SourceLocation(0));
                    d.with_code("SAFE-BORROW-099");
                    d << "a higher-ranked reference result must not point at an aggregate carrying the same higher-ranked lifetime";
                }
                const auto return_name = hrtb_bare_lifetime(return_ref->lifetime);
                const bool return_elided = return_name.empty() ||
                                           return_name == "elided" ||
                                           return_name == "self";
                const bool return_static = return_name == "static";
                const bool return_binder = hrtb_is_binder(
                    return_name, type->binder_lifetimes);
                if (!return_elided && !return_static && !return_binder) {
                    auto& d = diagnoser.error(current_func_type
                                                  ? current_func_type->get_location()
                                                  : SourceLocation(0));
                    d.with_code("SAFE-BORROW-099");
                    d << "a higher-ranked borrowed result must use a binder or 'static; an outer lifetime cannot be mapped at the call site";
                }
                bool aggregate_source = false;
                for (const auto& fields : aggregate_field_lifetimes) {
                    for (const auto field : fields) {
                        if (return_elided && !field.empty()) {
                            aggregate_source = true;
                        } else if (return_binder &&
                                   hrtb_bare_lifetime(field) ==
                                       hrtb_bare_lifetime(return_name)) {
                            aggregate_source = true;
                        }
                    }
                }
                if ((return_elided || return_binder) && param_refs.empty() &&
                    !aggregate_source) {
                    auto& d = diagnoser.error(current_func_type
                                                  ? current_func_type->get_location()
                                                  : SourceLocation(0));
                    d.with_code("SAFE-BORROW-099");
                    d << "a higher-ranked borrowed result requires a reference parameter";
                }
                if (return_binder) {
                    bool matched_source = false;
                    for (auto* param_ref : param_refs) {
                        const auto param_name =
                            hrtb_bare_lifetime(param_ref->lifetime);
                        if (param_name.empty() || param_name == "elided" ||
                            param_name == "self") {
                            matched_source = true;
                            break;
                        }
                        if (hrtb_is_binder(param_name,
                                           type->binder_lifetimes) &&
                            hrtb_bare_lifetime(param_name) ==
                                hrtb_bare_lifetime(return_name)) {
                            matched_source = true;
                            break;
                        }
                    }
                    if (!matched_source) {
                        for (const auto& fields : aggregate_field_lifetimes) {
                            for (const auto field : fields) {
                                if (hrtb_bare_lifetime(field) ==
                                    hrtb_bare_lifetime(return_name)) {
                                    matched_source = true;
                                    break;
                                }
                            }
                            if (matched_source) break;
                        }
                    }
                    if (!matched_source) {
                        auto& d = diagnoser.error(current_func_type
                                                      ? current_func_type->get_location()
                                                      : SourceLocation(0));
                        d.with_code("SAFE-BORROW-099");
                        d << "the higher-ranked result lifetime must match a reference parameter lifetime";
                    }
                }
            } else if (!contains_future_handle_ast_type(return_type) &&
                       hrtb_type_mentions_lifetime(return_type,
                                                   type->binder_lifetimes)) {
                auto& d = diagnoser.error(current_func_type
                                              ? current_func_type->get_location()
                                              : SourceLocation(0));
                d.with_code("SAFE-BORROW-099");
                d << "a higher-ranked function type cannot return an aggregate carrying a higher-ranked borrow";
            }
        }
        // A FutureHandle callback result is a by-value borrow view. Unlike an
        // ordinary aggregate, the MIR region signature can map its result
        // lifetime to a reference/future parameter. Require such a source (or
        // `'static`) so a callback with a free lifetime cannot return a future
        // that borrows an opaque capture whose owner dies with the callback.
        BaseType* future_ret =
            const_cast<BaseType*>(type->returnType.getType());
        if (contains_future_handle_ast_type(future_ret)) {
            std::vector<chem::string_view> future_lifetimes;
            std::vector<chem::string_view> aggregate_lifetimes;
            std::unordered_set<BaseType*> lt_visiting;
            collect_future_lifetimes_ast(future_ret, future_lifetimes,
                                         aggregate_lifetimes, lt_visiting);
            std::vector<chem::string_view> return_lifetimes =
                aggregate_lifetimes.size() == 1 ? aggregate_lifetimes
                                                : future_lifetimes;
            std::vector<chem::string_view> sources;
            function_type_future_return_sources(type, return_lifetimes, sources);
            auto report_missing = [&]() {
                auto& d = diagnoser.error(current_func_type
                                              ? current_func_type->get_location()
                                              : SourceLocation(0));
                d.with_code("SAFE-BORROW-099");
                d << "a callback returning FutureHandle must tie its frame lifetime to a reference or future parameter (or use 'static)";
            };
            if (return_lifetimes.empty()) {
                // Legacy lifetime-less spelling is used by the C/TLS callback
                // ABI and by older APIs; it carries no named free lifetime to
                // prove or reject here. Capturing callbacks are handled by the
                // call-site capture check below.
            } else {
                for (chem::string_view lifetime : return_lifetimes) {
                    const auto bare = hrtb_bare_lifetime(lifetime);
                    if (bare.empty() || bare == "static") continue;
                    bool matched = false;
                    for (chem::string_view source : sources) {
                        if (hrtb_bare_lifetime(source) == bare) {
                            matched = true;
                            break;
                        }
                    }
                    if (!matched) {
                        report_missing();
                        break;
                    }
                }
            }
        }
        if (inside_capturing_function_type &&
            is_future_handle_ast_type(future_ret)) {
            bool unsafe_free = future_handle_missing_lifetime(future_ret);
            if (GenericType* gen = future_handle_generic(future_ret)) {
                for (chem::string_view lifetime : gen->lifetime_args) {
                    const auto bare = hrtb_bare_lifetime(lifetime);
                    if (bare.empty() || bare == "static") continue;
                    if (!hrtb_is_binder(lifetime, type->binder_lifetimes)) {
                        unsafe_free = true;
                        break;
                    }
                }
            }
            if (unsafe_free) {
                auto& d = diagnoser.error(current_func_type
                                              ? current_func_type->get_location()
                                              : SourceLocation(0));
                d.with_code("SAFE-BORROW-099");
                d << "a capturing callback returning FutureHandle must use 'static or a higher-ranked lifetime; a free lifetime could borrow the callback's capture environment";
            }
        }
    }
    RecursiveVisitor::VisitFunctionType(type);
    lifetime_scope.resize(before);
}

void TypeVerifier::VisitReferenceType(ReferenceType* type) {
    if(!type->lifetime.empty() && !is_lifetime_in_scope(lifetime_scope, type->lifetime)) {
        std::string msg = "unknown lifetime parameter '";
        msg.append(type->lifetime.data(), type->lifetime.size());
        msg += "'";
        const auto loc = current_func_type ? current_func_type->get_location() : SourceLocation(0);
        diagnoser.error(chem::string_view(msg.data(), msg.size()), loc);
    }
    RecursiveVisitor::VisitReferenceType(type);
}


static Value* unwrap_scoped_callback_argument(Value* value) {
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
    return value;
}

// `@scoped_callback` is a compiler-checked forwarding contract: the annotated
// function may only forward its `std::scoped_send_function` parameter to a
// join-before-return scoped submission. This visitor rejects the parameter being
// returned, stored, captured, or passed anywhere else. Allowing another
// annotated function is sound because that callee is itself checked by this rule.
class ScopedCallbackContract final : public RecursiveVisitor<ScopedCallbackContract> {
public:
    TypeVerifier& verifier;
    FunctionParam* target;
    std::unordered_set<Value*> allowed_arguments;
    bool reported = false;
    // Probe mode checks a candidate custom sink without emitting diagnostics
    // at the sink body; the caller reports one SAFE-SCOPED-001 at the call site.
    bool quiet = false;
    std::unordered_set<FunctionDeclaration*>* active = nullptr;

    ScopedCallbackContract(TypeVerifier& verifier, FunctionParam* target,
                           bool quiet = false,
                           std::unordered_set<FunctionDeclaration*>* active = nullptr)
        : verifier(verifier), target(target), quiet(quiet), active(active) {}

    static bool is_scoped_sink(FunctionDeclaration* callee) {
        if (callee == nullptr) return false;
        if (callee->attrs.scoped_callback) return true;
        if (!in_future_library_namespace(callee)) return false;
        const auto name = callee->name_view();
        return name == chem::string_view("scoped_spawn_closure") ||
               name == chem::string_view("scoped_spawn_closure_value") ||
               name == chem::string_view("scoped_spawn_closure_mut") ||
               name == chem::string_view("scoped_spawn_closure_in") ||
               name == chem::string_view("scoped_spawn_closure_value_in") ||
               name == chem::string_view("scoped_spawn_closure_mut_in") ||
               name == chem::string_view("scoped_spawn_closure_erased") ||
               name == chem::string_view("scoped_spawn_closure_value_erased") ||
               name == chem::string_view("scoped_spawn_closure_mut_erased") ||
               name == chem::string_view("scoped_spawn_closure_in_erased") ||
               name == chem::string_view("scoped_spawn_closure_value_in_erased") ||
               name == chem::string_view("scoped_spawn_closure_mut_in_erased") ||
               name == chem::string_view("scoped_run_closure");
    }

    bool is_sink_for_arg(FunctionDeclaration* callee, size_t arg_index) {
        if (callee == nullptr) return false;
        if (is_scoped_sink(callee)) return true;
        if (!callee->body.has_value()) return false;
        if (arg_index >= callee->params.size()) return false;
        FunctionParam* param = callee->params[arg_index];
        if (param == nullptr || param->type == nullptr) return false;
        if (!is_scoped_send_capture_marker(
                const_cast<BaseType*>(param->type.getType()))) {
            return false;
        }
        if (active == nullptr || active->find(callee) != active->end()) {
            // A cycle cannot be proven to join before returning.
            return false;
        }
        active->insert(callee);
        ScopedCallbackContract nested(verifier, param, true, active);
        nested.VisitScope(&*callee->body);
        active->erase(callee);
        return !nested.reported;
    }

    void VisitFunctionCall(FunctionCall* call) {
        if (call != nullptr) {
            FunctionDeclaration* callee = call->safe_linked_func();
            for (size_t i = 0; i < call->values.size(); ++i) {
                Value* unwrapped = unwrap_scoped_callback_argument(call->values[i]);
                if (unwrapped != nullptr &&
                    unwrapped->val_kind() == ValueKind::Identifier &&
                    unwrapped->as_identifier_unsafe()->linked == target &&
                    is_sink_for_arg(callee, i)) {
                    allowed_arguments.insert(unwrapped);
                }
            }
        }
        RecursiveVisitor<ScopedCallbackContract>::VisitFunctionCall(call);
    }

    void VisitVariableIdentifier(VariableIdentifier* id) {
        if (id != nullptr && id->linked == target &&
            allowed_arguments.find(id) == allowed_arguments.end() && !reported) {
            reported = true;
            if (!quiet) {
                verifier.diagnoser.error(id).with_code("SAFE-SCOPED-001")
                    << "a @scoped_callback parameter may only be forwarded to a "
                       "join-before-return scoped API; it cannot be returned, "
                       "stored, captured, or passed to another function";
            }
        }
    }
};

static void verify_scoped_callback_contract(TypeVerifier& verifier,
                                            FunctionDeclaration* decl) {
    if (decl == nullptr || !decl->attrs.scoped_callback) return;
    if (!decl->body.has_value()) {
        verifier.diagnoser.error(decl).with_code("SAFE-SCOPED-001")
            << "@scoped_callback requires a visible body so the compiler can "
               "verify that the scoped callback is only forwarded to a "
               "join-before-return API";
        return;
    }
    bool found = false;
    for (FunctionParam* param : decl->params) {
        if (param == nullptr || param->type == nullptr) continue;
        BaseType* type = const_cast<BaseType*>(param->type.getType());
        if (!is_scoped_send_capture_marker(type)) continue;
        found = true;
        std::unordered_set<FunctionDeclaration*> active;
        ScopedCallbackContract contract(verifier, param, false, &active);
        contract.VisitScope(&*decl->body);
    }
    if (!found) {
        verifier.diagnoser.error(decl).with_code("SAFE-SCOPED-001")
            << "@scoped_callback requires a std::scoped_send_function parameter";
    }
}

// -------- A1.27 trusted wrapper escape summary body contract --------

using WrapperEscapeMap =
    std::unordered_map<ASTNode*, WrapperParamEscape>;

static ASTNode* trusted_wrapper_follow_captures(ASTNode* node) {
    unsigned hops = 0;
    while (node != nullptr && node->kind() == ASTNodeKind::CapturedVariable &&
           hops < 4) {
        node = node->as_captured_var_unsafe()->linked;
        ++hops;
    }
    return node;
}

static FunctionParam* trusted_wrapper_linked_param(
        ASTNode* linked,
        const WrapperEscapeMap& classified) {
    linked = trusted_wrapper_follow_captures(linked);
    if (linked == nullptr || linked->kind() != ASTNodeKind::FunctionParam) {
        return nullptr;
    }
    if (classified.find(linked) == classified.end()) return nullptr;
    return linked->as_func_param_unsafe();
}

static Value* trusted_wrapper_unwrap_transparent(Value* value) {
    while (value != nullptr) {
        switch (value->val_kind()) {
            case ValueKind::UnsafeValue:
                value = static_cast<UnsafeValue*>(value)->getValue();
                continue;
            case ValueKind::ComptimeValue:
                value = static_cast<ComptimeValue*>(value)->getValue();
                continue;
            case ValueKind::AccessChain: {
                auto* chain = value->as_access_chain_unsafe();
                if (chain != nullptr && chain->values.size() == 1) {
                    value = chain->values[0];
                    continue;
                }
                return value;
            }
            default:
                return value;
        }
    }
    return nullptr;
}

static FunctionParam* trusted_wrapper_direct_param(
        Value* value,
        const WrapperEscapeMap& classified) {
    Value* unwrapped = trusted_wrapper_unwrap_transparent(value);
    if (unwrapped == nullptr) return nullptr;
    if (unwrapped->val_kind() != ValueKind::Identifier &&
        unwrapped->val_kind() != ValueKind::GenericInstIdentifier) {
        return nullptr;
    }
    auto* id = unwrapped->as_identifier_unsafe();
    return trusted_wrapper_linked_param(id ? id->linked : nullptr, classified);
}

static bool trusted_wrapper_mentions_impl(
        Value* value,
        const WrapperEscapeMap& classified,
        unsigned depth) {
    if (value == nullptr) return false;
    if (depth > 32) return true; // fail closed on pathological nesting
    if (trusted_wrapper_direct_param(value, classified) != nullptr) return true;
    switch (value->val_kind()) {
        // Leaf values: cannot mention a parameter.
        case ValueKind::IntN:
        case ValueKind::Float:
        case ValueKind::Double:
        case ValueKind::Bool:
        case ValueKind::String:
        case ValueKind::NullValue:
        case ValueKind::RawLiteral:
        case ValueKind::PointerValue:
        case ValueKind::RetStructParamValue:
        case ValueKind::SizeOfValue:
        case ValueKind::AlignOfValue:
        case ValueKind::OffsetOfValue:
        case ValueKind::TypeInsideValue:
        case ValueKind::NewTypedValue:
        case ValueKind::ZeroedValue:
        case ValueKind::VariantCase:
        case ValueKind::GenericInstIdentifier:
            return false;
        case ValueKind::Identifier:
            return false; // direct param handled above
        case ValueKind::Expression: {
            auto* e = value->as_expression_unsafe();
            return (e && trusted_wrapper_mentions_impl(e->firstValue, classified, depth + 1)) ||
                   (e && trusted_wrapper_mentions_impl(e->secondValue, classified, depth + 1));
        }
        case ValueKind::ArrayValue: {
            auto* arr = value->as_array_value_unsafe();
            if (!arr) return true;
            for (Value* element : arr->values) {
                if (trusted_wrapper_mentions_impl(element, classified, depth + 1)) return true;
            }
            return false;
        }
        case ValueKind::StructValue: {
            auto* sv = value->as_struct_value_unsafe();
            if (!sv) return true;
            for (auto& entry : sv->values) {
                if (trusted_wrapper_mentions_impl(entry.second.value, classified, depth + 1)) return true;
            }
            return false;
        }
        case ValueKind::LambdaFunc: {
            auto* lambda = value->as_lambda_func_unsafe();
            if (!lambda) return true;
            for (CapturedVariable* cap : lambda->captureList) {
                if (cap != nullptr &&
                    trusted_wrapper_linked_param(cap->linked, classified) != nullptr) {
                    return true;
                }
            }
            return false;
        }
        case ValueKind::AccessChain: {
            auto* chain = value->as_access_chain_unsafe();
            if (!chain) return true;
            for (Value* part : chain->values) {
                if (trusted_wrapper_mentions_impl(part, classified, depth + 1)) return true;
            }
            return false;
        }
        case ValueKind::CastedValue: {
            auto* casted = value->as_casted_value_unsafe();
            return !casted || trusted_wrapper_mentions_impl(casted->value, classified, depth + 1);
        }
        case ValueKind::IndexOperator: {
            auto* index = value->as_index_op_unsafe();
            return !index ||
                   trusted_wrapper_mentions_impl(index->parent_val, classified, depth + 1) ||
                   trusted_wrapper_mentions_impl(index->idx, classified, depth + 1);
        }
        case ValueKind::FunctionCall: {
            auto* call = value->as_func_call_unsafe();
            if (!call) return true;
            if (trusted_wrapper_mentions_impl(call->parent_val, classified, depth + 1)) return true;
            for (Value* arg : call->values) {
                if (trusted_wrapper_mentions_impl(arg, classified, depth + 1)) return true;
            }
            return false;
        }
        case ValueKind::DereferenceValue: {
            auto* deref = value->as_dereference_value_unsafe();
            return !deref || trusted_wrapper_mentions_impl(deref->getValue(), classified, depth + 1);
        }
        case ValueKind::AddrOfValue: {
            auto* addr = value->as_addr_of_value_unsafe();
            return !addr || trusted_wrapper_mentions_impl(addr->value, classified, depth + 1);
        }
        case ValueKind::ReferenceOfValue: {
            auto* ref = value->as_reference_of_value_unsafe();
            return !ref || trusted_wrapper_mentions_impl(ref->value, classified, depth + 1);
        }
        case ValueKind::UnsafeValue: {
            auto* unsafe_value = static_cast<UnsafeValue*>(value);
            return trusted_wrapper_mentions_impl(unsafe_value->getValue(), classified, depth + 1);
        }
        case ValueKind::ComptimeValue: {
            auto* comptime = static_cast<ComptimeValue*>(value);
            return trusted_wrapper_mentions_impl(comptime->getValue(), classified, depth + 1);
        }
        case ValueKind::NegativeValue:
            return trusted_wrapper_mentions_impl(
                static_cast<NegativeValue*>(value)->getValue(), classified, depth + 1);
        case ValueKind::NotValue:
            return trusted_wrapper_mentions_impl(
                static_cast<NotValue*>(value)->getValue(), classified, depth + 1);
        case ValueKind::BitwiseNot:
            return trusted_wrapper_mentions_impl(
                static_cast<BitwiseNot*>(value)->getValue(), classified, depth + 1);
        case ValueKind::IncDecValue:
            return trusted_wrapper_mentions_impl(
                static_cast<IncDecValue*>(value)->getValue(), classified, depth + 1);
        case ValueKind::NewValue:
            return trusted_wrapper_mentions_impl(
                static_cast<NewValue*>(value)->value, classified, depth + 1);
        case ValueKind::PlacementNewValue: {
            auto* pn = static_cast<PlacementNewValue*>(value);
            return trusted_wrapper_mentions_impl(pn->pointer, classified, depth + 1) ||
                   trusted_wrapper_mentions_impl(pn->value, classified, depth + 1);
        }
        case ValueKind::IsValue:
            return trusted_wrapper_mentions_impl(
                static_cast<IsValue*>(value)->value, classified, depth + 1);
        case ValueKind::InValue: {
            auto* in = static_cast<InValue*>(value);
            if (trusted_wrapper_mentions_impl(in->value, classified, depth + 1)) return true;
            for (Value* item : in->values) {
                if (trusted_wrapper_mentions_impl(item, classified, depth + 1)) return true;
            }
            return false;
        }
        case ValueKind::Multiple: {
            auto* multi = static_cast<MultipleValue*>(value);
            for (Value* item : multi->values) {
                if (trusted_wrapper_mentions_impl(item, classified, depth + 1)) return true;
            }
            return false;
        }
        case ValueKind::ExtractionValue: {
            auto* extraction = static_cast<ExtractionValue*>(value);
            return trusted_wrapper_mentions_impl(extraction->value, classified, depth + 1);
        }
        case ValueKind::ExpressiveString: {
            auto* expressive = static_cast<ExpressiveString*>(value);
            for (Value* item : expressive->values) {
                if (trusted_wrapper_mentions_impl(item, classified, depth + 1)) return true;
            }
            return false;
        }
        case ValueKind::DynamicValue: {
            auto* dyn = static_cast<DynamicValue*>(value);
            return trusted_wrapper_mentions_impl(dyn->value, classified, depth + 1);
        }
        case ValueKind::AwaitExpr: {
            auto* await = static_cast<AwaitExpression*>(value);
            return trusted_wrapper_mentions_impl(await->getInner(), classified, depth + 1);
        }
        case ValueKind::EmbeddedValue: {
            auto* embedded = static_cast<EmbeddedValue*>(value);
            for (Value* item : embedded->chemical_values) {
                if (trusted_wrapper_mentions_impl(item, classified, depth + 1)) return true;
            }
            return !embedded->chemical_nodes.empty();
        }
        // Control-flow/block expressions cannot be inspected reliably by this
        // bounded syntactic contract; treat them as tainted (fail closed).
        case ValueKind::IfValue:
        case ValueKind::SwitchValue:
        case ValueKind::LoopValue:
        case ValueKind::BlockValue:
        case ValueKind::PatternMatchExpr:
            return true;
        default:
            return true; // unknown expression shape: fail closed
    }
}

static bool trusted_wrapper_mentions(
        Value* value,
        const WrapperEscapeMap& classified) {
    return trusted_wrapper_mentions_impl(value, classified, 0);
}

// A forwarding expression may only derive from a classified parameter through
// reads/derefs/field/index/address-of/cast wrappers; it may not contain a call,
// closure, aggregate construction, control flow, etc.
static bool trusted_wrapper_forwardable_shape_impl(
        Value* value,
        const WrapperEscapeMap& classified,
        unsigned depth) {
    if (value == nullptr) return false;
    if (depth > 32) return false;
    if (trusted_wrapper_direct_param(value, classified) != nullptr) return true;
    switch (value->val_kind()) {
        case ValueKind::AccessChain: {
            auto* chain = value->as_access_chain_unsafe();
            if (!chain || chain->values.empty()) return false;
            for (Value* part : chain->values) {
                if (part == nullptr) return false;
                if (!trusted_wrapper_forwardable_shape_impl(part, classified, depth + 1)) {
                    // A member/field identifier in the chain is not itself
                    // tainted; allow plain identifiers that are not params.
                    if (part->val_kind() != ValueKind::Identifier &&
                        part->val_kind() != ValueKind::GenericInstIdentifier) {
                        return false;
                    }
                }
            }
            return true;
        }
        case ValueKind::CastedValue: {
            auto* casted = value->as_casted_value_unsafe();
            return casted &&
                   trusted_wrapper_forwardable_shape_impl(casted->value, classified, depth + 1);
        }
        case ValueKind::AddrOfValue: {
            auto* addr = value->as_addr_of_value_unsafe();
            return addr &&
                   trusted_wrapper_forwardable_shape_impl(addr->value, classified, depth + 1);
        }
        case ValueKind::ReferenceOfValue: {
            auto* ref = value->as_reference_of_value_unsafe();
            return ref &&
                   trusted_wrapper_forwardable_shape_impl(ref->value, classified, depth + 1);
        }
        case ValueKind::DereferenceValue: {
            auto* deref = value->as_dereference_value_unsafe();
            return deref &&
                   trusted_wrapper_forwardable_shape_impl(deref->getValue(), classified, depth + 1);
        }
        case ValueKind::IndexOperator: {
            auto* index = value->as_index_op_unsafe();
            return index &&
                   trusted_wrapper_forwardable_shape_impl(index->parent_val, classified, depth + 1) &&
                   !trusted_wrapper_mentions(index->idx, classified);
        }
        case ValueKind::UnsafeValue:
            return trusted_wrapper_forwardable_shape_impl(
                static_cast<UnsafeValue*>(value)->getValue(), classified, depth + 1);
        case ValueKind::ComptimeValue:
            return trusted_wrapper_forwardable_shape_impl(
                static_cast<ComptimeValue*>(value)->getValue(), classified, depth + 1);
        case ValueKind::Expression: {
            auto* e = value->as_expression_unsafe();
            if (!e) return false;
            // Pure arithmetic/offset expression rooted at classified params is
            // accepted only if both operands are forwardable/clean.
            const bool first_mentions =
                trusted_wrapper_mentions(e->firstValue, classified);
            const bool second_mentions =
                trusted_wrapper_mentions(e->secondValue, classified);
            if (!first_mentions && !second_mentions) return false;
            if (first_mentions &&
                !trusted_wrapper_forwardable_shape_impl(e->firstValue, classified, depth + 1)) {
                return false;
            }
            if (second_mentions &&
                !trusted_wrapper_forwardable_shape_impl(e->secondValue, classified, depth + 1)) {
                return false;
            }
            return true;
        }
        default:
            return false;
    }
}

static bool trusted_wrapper_forwardable_shape(
        Value* value,
        const WrapperEscapeMap& classified) {
    return trusted_wrapper_mentions(value, classified) &&
           trusted_wrapper_forwardable_shape_impl(value, classified, 0);
}

static FunctionDeclaration* trusted_wrapper_resolve_callee(FunctionCall* call) {
    if (call == nullptr) return nullptr;
    if (FunctionDeclaration* func = call->safe_linked_func()) return func;
    if (call->parent_val != nullptr) {
        ASTNode* linked = call->parent_val->linked_node();
        if (linked != nullptr) {
            if (linked->kind() == ASTNodeKind::FunctionDecl) {
                return linked->as_function_unsafe();
            }
            if (linked->kind() == ASTNodeKind::GenericFuncDecl) {
                return linked->as_gen_func_decl_unsafe()->master_impl;
            }
        }
    }
    return nullptr;
}

class TrustedWrapperContract final : public RecursiveVisitor<TrustedWrapperContract> {
public:
    TypeVerifier& verifier;
    FunctionDeclaration* decl;
    const WrapperEscapeMap& classified;
    bool reported = false;
    bool inside_lambda = false;

    TrustedWrapperContract(TypeVerifier& verifier, FunctionDeclaration* decl,
                           const WrapperEscapeMap& classified)
        : verifier(verifier), decl(decl), classified(classified) {}

    void report_node(ASTNode* node, const char* message) {
        if (reported) return;
        reported = true;
        verifier.diagnoser.error(node).with_code("SAFE-TRUSTED-003")
            << message;
    }

    void report_value(Value* value, const char* message) {
        if (reported) return;
        reported = true;
        verifier.diagnoser.error(value).with_code("SAFE-TRUSTED-003")
            << message;
    }

    FunctionParam* callback_callee(Value* callee_expr) {
        Value* unwrapped = trusted_wrapper_unwrap_transparent(callee_expr);
        return trusted_wrapper_direct_param(unwrapped, classified);
    }

    void VisitReturnStmt(ReturnStatement* stmt) {
        if (reported) return;
        if (stmt != nullptr && stmt->value != nullptr &&
            trusted_wrapper_mentions(stmt->value, classified)) {
            FunctionParam* direct =
                trusted_wrapper_direct_param(stmt->value, classified);
            const bool allowed_direct_scope =
                direct != nullptr &&
                classified.at(direct) == WrapperParamEscape::ReturnsScope;
            if (!allowed_direct_scope) {
                report_value(stmt->value,
                    "a @trusted_wrapper body may not return a @noescape or "
                    "undeclared-scope/derived classified parameter");
                return;
            }
        }
        RecursiveVisitor<TrustedWrapperContract>::VisitReturnStmt(stmt);
    }

    void VisitVarInitStmt(VarInitStatement* init) {
        if (reported) return;
        if (init != nullptr && init->value != nullptr &&
            trusted_wrapper_mentions(init->value, classified)) {
            report_value(init->value,
                "a @trusted_wrapper body may not store or alias a classified "
                "parameter into a variable");
            return;
        }
        RecursiveVisitor<TrustedWrapperContract>::VisitVarInitStmt(init);
    }

    void VisitAssignmentStmt(AssignStatement* assign) {
        if (reported) return;
        if (assign != nullptr) {
            if (assign->value != nullptr &&
                trusted_wrapper_mentions(assign->value, classified)) {
                report_value(assign->value,
                    "a @trusted_wrapper body may not store a classified "
                    "parameter through an assignment");
                return;
            }
            if (trusted_wrapper_direct_param(assign->lhs, classified) != nullptr) {
                report_value(assign->lhs,
                    "a @trusted_wrapper body may not assign to a classified "
                    "parameter binding");
                return;
            }
        }
        RecursiveVisitor<TrustedWrapperContract>::VisitAssignmentStmt(assign);
    }

    void VisitCastedValue(CastedValue* casted) {
        if (reported) return;
        if (casted != nullptr &&
            trusted_wrapper_mentions(casted->value, classified)) {
            report_value(casted,
                "a @trusted_wrapper body may not cast a classified parameter "
                "outside an allowed forwarding argument");
            return;
        }
        if (casted != nullptr) visit_it(casted->value);
    }

    void VisitAddrOfValue(AddrOfValue* value) {
        if (reported) return;
        if (value != nullptr &&
            trusted_wrapper_mentions(value->value, classified)) {
            report_value(value,
                "a @trusted_wrapper body may not take the address of a "
                "classified parameter outside an allowed forwarding/callback "
                "argument");
            return;
        }
        if (value != nullptr) visit_it(value->value);
    }

    void VisitReferenceOfValue(ReferenceOfValue* value) {
        if (reported) return;
        if (value != nullptr &&
            trusted_wrapper_mentions(value->value, classified)) {
            report_value(value,
                "a @trusted_wrapper body may not borrow a classified parameter "
                "outside an allowed forwarding/callback argument");
            return;
        }
        if (value != nullptr) visit_it(value->value);
    }

    void VisitNewValue(NewValue* value) {
        if (reported) return;
        if (value != nullptr &&
            trusted_wrapper_mentions(value->value, classified)) {
            report_value(value,
                "a @trusted_wrapper body may not store a classified parameter "
                "in a heap allocation");
            return;
        }
        if (value != nullptr) visit_it(value->value);
    }

    void VisitPlacementNewValue(PlacementNewValue* value) {
        if (reported) return;
        if (value != nullptr &&
            (trusted_wrapper_mentions(value->pointer, classified) ||
             trusted_wrapper_mentions(value->value, classified))) {
            report_value(value,
                "a @trusted_wrapper body may not store a classified parameter "
                "through placement new");
            return;
        }
        RecursiveVisitor<TrustedWrapperContract>::VisitPlacementNewValue(value);
    }

    void VisitInlineAsmStmt(InlineAsmStatement* stmt) {
        if (reported) return;
        if (stmt != nullptr) {
            for (auto& op : stmt->output_operands) {
                if (trusted_wrapper_mentions(op.expr, classified)) {
                    report_value(op.expr,
                        "a @trusted_wrapper body may not pass a classified "
                        "parameter to inline assembly");
                    return;
                }
            }
            for (auto& op : stmt->input_operands) {
                if (trusted_wrapper_mentions(op.expr, classified)) {
                    report_value(op.expr,
                        "a @trusted_wrapper body may not pass a classified "
                        "parameter to inline assembly");
                    return;
                }
            }
        }
    }

    void VisitLambdaFunction(LambdaFunction* lambda) {
        if (reported) return;
        const bool previous = inside_lambda;
        inside_lambda = true;
        RecursiveVisitor<TrustedWrapperContract>::VisitLambdaFunction(lambda);
        inside_lambda = previous;
    }

    void VisitCapturedVariable(CapturedVariable* var) {
        if (reported) return;
        if (inside_lambda && var != nullptr &&
            trusted_wrapper_linked_param(var->linked, classified) != nullptr) {
            report_node(var,
                "a @trusted_wrapper body may not capture a classified "
                "parameter in a closure");
        }
    }

    void VisitVariableIdentifier(VariableIdentifier* id) {
        if (reported) return;
        if (inside_lambda && id != nullptr &&
            trusted_wrapper_linked_param(id->linked, classified) != nullptr) {
            report_value(id,
                "a @trusted_wrapper body may not capture or reference a "
                "classified parameter inside a closure");
        }
    }

    void VisitFunctionCall(FunctionCall* call) {
        if (reported || call == nullptr) return;

        // Direct invocation of a classified callback parameter is allowed; its
        // arguments may derive from other classified noescape parameters only
        // through read/deref/address-of expressions.
        if (callback_callee(call->parent_val) != nullptr) {
            for (Value* arg : call->values) {
                if (arg == nullptr) continue;
                if (trusted_wrapper_mentions(arg, classified)) {
                    if (!trusted_wrapper_forwardable_shape(arg, classified)) {
                        report_value(arg,
                            "a classified callback parameter may only be "
                            "invoked with read/borrow-derived arguments");
                        return;
                    }
                    // allowed argument; do not recurse (casts/address-of here
                    // are the allowed synchronous-call forms)
                } else {
                    visit_it(arg);
                }
            }
            return;
        }

        // Method calls / call receivers derived from a classified parameter
        // are rejected in this bounded subset.
        if (call->parent_val != nullptr &&
            trusted_wrapper_mentions(call->parent_val, classified)) {
            report_value(call,
                "a @trusted_wrapper body may not call a method through a "
                "classified parameter receiver");
            return;
        }

        FunctionDeclaration* callee =
            trusted_wrapper_resolve_callee(call);
        const bool callee_has_summary =
            callee != nullptr && callee->wrapper_escape.resolved &&
            callee->wrapper_escape.trusted_accepted &&
            callee->wrapper_escape.summary_annotation &&
            !callee->wrapper_escape.param_escape.empty();
        for (size_t i = 0; i < call->values.size(); ++i) {
            Value* arg = call->values[i];
            if (arg == nullptr) continue;
            if (trusted_wrapper_mentions(arg, classified)) {
                const bool allowed_forward =
                    callee_has_summary &&
                    i < callee->wrapper_escape.param_escape.size() &&
                    callee->wrapper_escape.param_escape[i] ==
                        static_cast<uint8_t>(WrapperParamEscape::NoEscape) &&
                    trusted_wrapper_forwardable_shape(arg, classified);
                if (!allowed_forward) {
                    report_value(arg,
                        "a @trusted_wrapper body may only forward a classified "
                        "parameter to an audit-listed wrapper parameter marked "
                        "@noescape; storing, capturing, raw-casting, or "
                        "forwarding to an untrusted callee is rejected");
                    return;
                }
                // Allowed forwarding argument; do not recurse into the cast /
                // address-of expression itself.
            } else {
                visit_it(arg);
            }
        }
        if (call->parent_val != nullptr) visit_it(call->parent_val);
    }
};

static bool trusted_wrapper_type_contains_pointer(
        BaseType* type,
        std::unordered_set<BaseType*>& seen,
        unsigned depth) {
    if (type == nullptr || depth > 16) return false;
    if (!seen.insert(type).second) return false;
    switch (type->kind()) {
        case BaseTypeKind::Pointer:
            return true;
        case BaseTypeKind::Reference:
            return trusted_wrapper_type_contains_pointer(
                type->as_reference_type_unsafe()->type, seen, depth + 1);
        case BaseTypeKind::Array:
            return trusted_wrapper_type_contains_pointer(
                const_cast<BaseType*>(
                    type->as_array_type_unsafe()->elem_type.getType()),
                seen, depth + 1);
        case BaseTypeKind::Generic: {
            auto* gen = type->as_generic_type_unsafe();
            for (auto& arg : gen->types) {
                if (trusted_wrapper_type_contains_pointer(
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
                    trusted_wrapper_type_contains_pointer(
                        const_cast<BaseType*>(param->type.getType()), seen,
                        depth + 1)) {
                    return true;
                }
            }
            return trusted_wrapper_type_contains_pointer(
                const_cast<BaseType*>(fn->returnType.getType()), seen,
                depth + 1);
        }
        case BaseTypeKind::CapturingFunction: {
            auto* fn = type->as_capturing_func_type_unsafe();
            return trusted_wrapper_type_contains_pointer(
                       const_cast<BaseType*>(fn->func_type.getType()), seen,
                       depth + 1) ||
                   trusted_wrapper_type_contains_pointer(
                       const_cast<BaseType*>(fn->instance_type.getType()), seen,
                       depth + 1);
        }
        case BaseTypeKind::Dynamic:
            return trusted_wrapper_type_contains_pointer(
                type->as_dynamic_type_unsafe()->referenced, seen, depth + 1);
        case BaseTypeKind::Linked: {
            auto* linked = type->as_linked_type_unsafe();
            if (linked->linked != nullptr &&
                linked->linked->kind() == ASTNodeKind::TypealiasStmt) {
                return trusted_wrapper_type_contains_pointer(
                    const_cast<BaseType*>(
                        linked->linked->as_typealias_unsafe()->actual_type.getType()),
                    seen, depth + 1);
            }
            BaseType* canonical = type->canonical();
            if (canonical != nullptr && canonical != type) {
                return trusted_wrapper_type_contains_pointer(canonical, seen,
                                                             depth + 1);
            }
            return false;
        }
        default: {
            BaseType* canonical = type->canonical();
            if (canonical != nullptr && canonical != type) {
                return trusted_wrapper_type_contains_pointer(canonical, seen,
                                                             depth + 1);
            }
            return false;
        }
    }
}

static bool trusted_wrapper_signature_contains_pointer(FunctionDeclaration* decl) {
    if (decl == nullptr) return false;
    std::unordered_set<BaseType*> seen;
    if (trusted_wrapper_type_contains_pointer(
            const_cast<BaseType*>(decl->returnType.getType()), seen, 0)) {
        return true;
    }
    for (FunctionParam* param : decl->params) {
        if (param == nullptr) continue;
        if (trusted_wrapper_type_contains_pointer(
                const_cast<BaseType*>(param->type.getType()), seen, 0)) {
            return true;
        }
    }
    return false;
}

static void verify_trusted_wrapper_contract(TypeVerifier& verifier,
                                            FunctionDeclaration* decl) {
    if (decl == nullptr || !decl->wrapper_escape.resolved) return;
    auto& meta = decl->wrapper_escape;
    if (!meta.trusted_accepted) return; // parser/allowlist errors already reported
    if (!decl->body.has_value() || decl->is_extern() || decl->is_async() ||
        decl->isVariadic()) {
        verifier.diagnoser.error(decl).with_code("SAFE-TRUSTED-002")
            << "a @trusted_wrapper requires a visible, non-extern, non-async, "
               "non-variadic body";
        return;
    }
    if (meta.param_escape.size() != decl->params.size()) {
        verifier.diagnoser.error(decl).with_code("SAFE-TRUSTED-002")
            << "@trusted_wrapper escape classification does not match the "
               "function parameter list";
        return;
    }
    if (decl->is_linkage_public() &&
        trusted_wrapper_signature_contains_pointer(decl)) {
        verifier.diagnoser.error(decl).with_code("SAFE-TRUSTED-004")
            << "@trusted_wrapper cannot be applied to a public function whose "
               "signature contains a raw pointer";
        return;
    }
    WrapperEscapeMap classified;
    for (size_t i = 0; i < decl->params.size(); ++i) {
        FunctionParam* param = decl->params[i];
        if (param == nullptr) continue;
        const auto byte = meta.param_escape[i];
        if (byte == static_cast<uint8_t>(WrapperParamEscape::NoEscape)) {
            classified[param] = WrapperParamEscape::NoEscape;
        } else if (byte ==
                   static_cast<uint8_t>(WrapperParamEscape::ReturnsScope)) {
            classified[param] = WrapperParamEscape::ReturnsScope;
        }
    }
    if (classified.empty()) return;
    TrustedWrapperContract contract(verifier, decl, classified);
    contract.VisitScope(&*decl->body);
}

void TypeVerifier::VisitFunctionDecl(FunctionDeclaration *decl) {
    {
        // Parse-time @from validation deferred unresolved user container
        // names (their linked declaration is only available after symbol
        // resolution). Validate those carry checks now, including variant
        // payload traversal, before lifetime elision consumes the metadata.
        auto& origin = decl->return_origin;
        if (origin.from_annotation &&
            origin.kind == ReturnOriginKind::ExplicitFrom &&
            !origin.resolved) {
            BaseType* return_type = decl->returnType
                ? const_cast<BaseType*>(decl->returnType.getType())
                : nullptr;
            if (!origin_type_carries_borrow(return_type)) {
                diagnoser.error(decl->get_location())
                    .with_code("SAFE-ORIGIN-006")
                    << "@from requires a function whose return type carries a "
                       "reference or borrow origin";
                origin.source_param_indices.clear();
                origin.includes_static = false;
                origin.resolved = true;
            } else {
                for (uint32_t index : origin.source_param_indices) {
                    FunctionParam* param = index < decl->params.size()
                        ? decl->params[index] : nullptr;
                    BaseType* param_type = param && param->type
                        ? const_cast<BaseType*>(param->type.getType())
                        : nullptr;
                    if (param_type != nullptr &&
                        !origin_type_carries_borrow(param_type)) {
                        diagnoser.error(decl->get_location())
                            .with_code("SAFE-ORIGIN-007")
                            << "@from parameter '" << param->name_view()
                            << "' does not carry a reference or borrow origin";
                    }
                }
                origin.resolved = true;
            }
        }
    }
    apply_signature_lifetime_elision(decl, diagnoser);
    if(decl->where_clause) {
        for(const auto& bound : decl->where_clause->lifetime_bounds) {
            if(!is_lifetime_in_scope(lifetime_scope, bound.param_name)) {
                std::string msg = "unknown lifetime parameter '";
                msg.append(bound.param_name.data(), bound.param_name.size());
                msg += "' in where clause";
                diagnoser.error(chem::string_view(msg.data(), msg.size()), decl->get_location());
            }
            for(const auto target : bound.bounds) {
                if(!is_lifetime_in_scope(lifetime_scope, target)) {
                    std::string msg = "unknown lifetime parameter '";
                    msg.append(target.data(), target.size());
                    msg += "' in where clause";
                    diagnoser.error(chem::string_view(msg.data(), msg.size()), decl->get_location());
                }
            }
        }
        for(const auto& constraint : decl->where_clause->constraints) {
            for(const auto target : constraint.lifetime_bounds) {
                if(!is_lifetime_in_scope(lifetime_scope, target)) {
                    std::string msg = "unknown lifetime parameter '";
                    msg.append(target.data(), target.size());
                    msg += "' in where clause";
                    diagnoser.error(chem::string_view(msg.data(), msg.size()), decl->get_location());
                }
            }
        }
    }
    if(decl->attrs.is_extern && !decl->is_comptime() && decl->body.has_value()) {
        diagnoser.error(decl) << "an `@extern` function cannot have a body; remove the body or the `@extern` annotation";
    }
    if(decl->attrs.is_extern && !decl->is_comptime()) {
        CCallbackAudit callback_audit;
        audit_ccallback_type(const_cast<BaseType*>(decl->returnType.getType()),
                             callback_audit);
        for(FunctionParam* param : decl->params) {
            if(param != nullptr) {
                audit_ccallback_type(param->type, callback_audit);
            }
        }
        if(callback_audit.capturing) {
            diagnoser.error(decl).with_code("SAFE-FFI-005")
                << "extern function '" << decl->name_view()
                << "' uses a capturing function callback; a C callback must be "
                   "a plain function pointer";
        } else if(callback_audit.bad_aggregate) {
            diagnoser.error(decl).with_code("SAFE-FFI-005")
                << "extern function '" << decl->name_view()
                << "' has a callback with a by-value struct/union parameter or "
                   "return; the internal callback ABI differs from the C ABI "
                   "(use a pointer/scalar callback signature)";
        }
    }
    if(decl->attrs.is_delete_fn && !decl->is_generated_fn() &&
       decl->params.size() == 1 && decl->params[0]->name_view() == "self") {
        // The default constructor/destructor checks in FunctionDecl.cpp cover
        // the parameter count, name and void return. The remaining rule is
        // that the self parameter is a reference; a value `self` would run the
        // destructor on a copy.
        auto* param_type = decl->params[0]->type
            ? const_cast<BaseType*>(decl->params[0]->type.getType()) : nullptr;
        auto* ref = param_type ? param_type->as_reference_type() : nullptr;
        if(ref == nullptr) {
            diagnoser.error(decl).with_code("SAFE-DROP-001")
                << "a destructor must take `&self` or `&mut self`";
        }
    }
    if(decl->is_async()) {
        if(decl->attrs.is_delete_fn && !decl->is_generated_fn()) {
            diagnoser.error(decl).with_code("SAFE-DROP-001")
                << "an async function cannot be a destructor (suspension is forbidden in `@delete`)";
        }
        if(decl->attrs.is_constructor_fn) {
            diagnoser.error(decl) << "an async function cannot be a constructor";
        }
        if(decl->attrs.is_extern) {
            diagnoser.error(decl) << "an `@extern` function cannot be `async`; declare it with an explicit `FutureHandle<T>` ABI";
        }
    }
    // visiting the signature of the function
    for(auto param : decl->params) {
        // default values aren't verified during link signature
        // because they may not have been linked at that time
        if(param->defValue) {
            const auto imp_constructor = param->type->implicit_constructor_for(param->defValue);
            if(imp_constructor == nullptr && !param->type->satisfies(param->defValue, false)) {
                unsatisfied_type_err(diagnoser, param->defValue, param->type);
            }
        }
    }
    const auto prev_pub_comptime = is_public_comptime_context;
    is_public_comptime_context = prev_pub_comptime || (decl->is_comptime() && is_linkage_public(decl->specifier()));

    const auto prev = current_func_type;
    current_func_type = decl;

    RecursiveVisitor::VisitFunctionDecl(decl);

    current_func_type = prev;
    is_public_comptime_context = prev_pub_comptime;

    verify_scoped_callback_contract(*this, decl);
    verify_trusted_wrapper_contract(*this, decl);
}

void TypeVerifier::VisitLambdaFunction(LambdaFunction *func) {
    const auto prev = current_func_type;
    auto* prev_lambda = current_lambda;
    current_func_type = func;
    current_lambda = func;
    RecursiveVisitor::VisitLambdaFunction(func);
    current_lambda = prev_lambda;
    current_func_type = prev;
}

// -------- Module-scope initialization check --------
//
// The flow-sensitive local analysis now lives entirely in MIR (`MIRMoveCheck`),
// which sees the final places, drop flags and every control-flow edge. Only the
// module-scope rule stays here: a top-level `var` cannot be initialized by a
// function call (there is nowhere to run one), so a destructor-bearing global
// with no initializer and no assignment is a read of never-constructed memory.
void TypeVerifier::VisitVariableIdentifier(VariableIdentifier* id) {
    auto* g = da_root_module_var(id);
    if(g && !g->value && !g->attrs.has_assignment && da_type_has_destructor(g)) {
        da_report_uninit(g, "use of", id->encoded_location());
    }
}

void TypeVerifier::VisitUnsafeValue(UnsafeValue* value) {
    // `unsafe(expr)` is the expression form of an unsafe context, so calls to
    // unsafe functions inside it are allowed just like inside `unsafe { }`.
    const bool prev_unsafe = is_unsafe;
    is_unsafe = true;
    RecursiveVisitor<TypeVerifier>::VisitUnsafeValue(value);
    is_unsafe = prev_unsafe;
}

// The flow-sensitive definite-assignment analysis that used to live in these
// visitors is now `MIRMoveCheck` (it sees places, drop flags and every
// control-flow edge). The overrides stay as thin recursive delegates.
void TypeVerifier::VisitWhileLoopStmt(WhileLoop* loop) {
    RecursiveVisitor<TypeVerifier>::VisitWhileLoopStmt(loop);
}

void TypeVerifier::VisitDoWhileLoopStmt(DoWhileLoop* loop) {
    RecursiveVisitor<TypeVerifier>::VisitDoWhileLoopStmt(loop);
}

void TypeVerifier::VisitForLoopStmt(ForLoop* loop) {
    RecursiveVisitor<TypeVerifier>::VisitForLoopStmt(loop);
}

void TypeVerifier::VisitSwitchStmt(SwitchStatement* stmt) {
    RecursiveVisitor<TypeVerifier>::VisitSwitchStmt(stmt);
}

void TypeVerifier::VisitScope(Scope* scope) {
    RecursiveVisitor<TypeVerifier>::VisitScope(scope);
}

void TypeVerifier::VisitBlockScope(BlockScope* scope) {
    RecursiveVisitor<TypeVerifier>::VisitBlockScope(scope);
}

void TypeVerifier::VisitAwaitExpression(AwaitExpression* value) {
    // `await` is only legal inside an async function / closure / block.
    const bool in_async = current_func_type != nullptr && current_func_type->isAsync();
    if(!in_async) {
        diagnoser.error(value) << "`await` can only be used inside an `async` function, `async` closure, or `async` block";
    }
    RecursiveVisitor<TypeVerifier>::VisitAwaitExpression(value);
}


void TypeVerifier::VisitLinkedType(LinkedType* type) {
    if (is_generic_public_context) {
        // TODO: errors aren't being reported properly because linked types don't store location at the moment
        const auto errStr = std::string_view("using a non-public type in a public generic declaration is not allowed, please use public / protected");
        const auto infoStr = std::string_view("non-public declaration is being used in a public generic declaration");
        switch (type->linked->kind()) {
            case ASTNodeKind::GenericStructDecl:
                if (!is_linkage_public(type->linked->as_gen_struct_def_unsafe()->master_impl->specifier())) {
                    diagnoser.error(type->linked.load()) << errStr;
                    // diagnoser.info(type->linked) << infoStr;
                }
                break;
            case ASTNodeKind::GenericVariantDecl:
                if (!is_linkage_public(type->linked->as_gen_variant_decl_unsafe()->master_impl->specifier())) {
                    diagnoser.error(type->linked.load()) << errStr;
                    // diagnoser.info(type->linked) << infoStr;
                }
                break;
            case ASTNodeKind::GenericUnionDecl:
                if (!is_linkage_public(type->linked->as_gen_union_decl_unsafe()->master_impl->specifier())) {
                    diagnoser.error(type->linked.load()) << errStr;
                    // diagnoser.info(type->linked) << infoStr;
                }
                break;
            case ASTNodeKind::GenericInterfaceDecl:
                if (!is_linkage_public(type->linked->as_gen_interface_decl_unsafe()->master_impl->specifier())) {
                    diagnoser.error(type->linked.load()) << errStr;
                    // diagnoser.info(type->linked) << infoStr;
                }
                break;
            default:
                return;
        }
    }
}

void TypeVerifier::VisitGenericFuncDecl(GenericFuncDecl* node) {
    const auto prev_gen_public = is_generic_public_context;
    is_generic_public_context = node->master_impl->specifier() == AccessSpecifier::Public;
    const auto before = lifetime_scope.size();
    for(const auto lifetime : node->lifetime_params) lifetime_scope.push_back(lifetime);
    visit(node->master_impl);
    lifetime_scope.resize(before);
    is_generic_public_context = prev_gen_public;
}

void TypeVerifier::VisitGenericTypeDecl(GenericTypeDecl* node) {
    const auto prev_gen_public = is_generic_public_context;
    is_generic_public_context = node->master_impl->specifier() == AccessSpecifier::Public;
    visit(node->master_impl);
    is_generic_public_context = prev_gen_public;
}

void TypeVerifier::VisitGenericStructDecl(GenericStructDecl* node) {
    const auto prev_gen_public = is_generic_public_context;
    is_generic_public_context = node->master_impl->specifier() == AccessSpecifier::Public;
    const auto before = lifetime_scope.size();
    for(const auto lifetime : node->lifetime_params) lifetime_scope.push_back(lifetime);
    for(const auto lifetime : node->master_impl->lifetime_params) lifetime_scope.push_back(lifetime);
    visit(node->master_impl);
    lifetime_scope.resize(before);
    is_generic_public_context = prev_gen_public;
}

void TypeVerifier::VisitGenericUnionDecl(GenericUnionDecl* node) {
    const auto prev_gen_public = is_generic_public_context;
    is_generic_public_context = node->master_impl->specifier() == AccessSpecifier::Public;
    const auto before = lifetime_scope.size();
    for(const auto lifetime : node->lifetime_params) lifetime_scope.push_back(lifetime);
    visit(node->master_impl);
    lifetime_scope.resize(before);
    is_generic_public_context = prev_gen_public;
}

void TypeVerifier::VisitGenericInterfaceDecl(GenericInterfaceDecl* node) {
    const auto prev_gen_public = is_generic_public_context;
    is_generic_public_context = node->master_impl->specifier() == AccessSpecifier::Public;
    const auto before = lifetime_scope.size();
    for(const auto lifetime : node->lifetime_params) lifetime_scope.push_back(lifetime);
    visit(node->master_impl);
    lifetime_scope.resize(before);
    is_generic_public_context = prev_gen_public;
}

void TypeVerifier::VisitGenericVariantDecl(GenericVariantDecl* node) {
    const auto prev_gen_public = is_generic_public_context;
    is_generic_public_context = node->master_impl->specifier() == AccessSpecifier::Public;
    const auto before = lifetime_scope.size();
    for(const auto lifetime : node->lifetime_params) lifetime_scope.push_back(lifetime);
    visit(node->master_impl);
    lifetime_scope.resize(before);
    is_generic_public_context = prev_gen_public;
}

void TypeVerifier::VisitGenericImplDecl(GenericImplDecl* node) {
    const auto prev_gen_public = is_generic_public_context;
    is_generic_public_context = node->master_impl->specifier() == AccessSpecifier::Public;
    const auto before = lifetime_scope.size();
    for(const auto lifetime : node->lifetime_params) lifetime_scope.push_back(lifetime);
    visit(node->master_impl);
    lifetime_scope.resize(before);
    is_generic_public_context = prev_gen_public;
}

void TypeVerifier::VisitUnsafeBlock(UnsafeBlock* block) {
    const auto prev = is_unsafe;
    is_unsafe = true;
    RecursiveVisitor<TypeVerifier>::VisitUnsafeBlock(block);
    is_unsafe = prev;
}

void TypeVerifier::VisitZeroedValue(ZeroedValue* value) {
    RecursiveVisitor<TypeVerifier>::VisitZeroedValue(value);
    // `zeroed:unsafe<T>()` is retained temporarily as the explicit unchecked
    // escape for already-audited FFI/TLS storage; the safe form below must be
    // backed by `T: Zeroable`.
    if (value->is_unsafe) return;
    auto* type = value->getType();
    if (type == nullptr) return;
    std::unordered_set<MembersContainer*> visiting;
    if (!zeroable_type_satisfied(*this, type, coreNodes.zeroable_interface, visiting)) {
        diagnoser.error(value).with_code("SAFE-ZERO-001")
            << "type '" << type->representation()
            << "' is not Zeroable; use a type whose all-zero value is valid, "
               "add an audited `unsafe impl Zeroable`, or use the explicit "
               "unchecked zero-initialization boundary";
    }
}