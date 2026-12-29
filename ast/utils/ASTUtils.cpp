// Copyright (c) Chemical Language Foundation 2025.

#include "ast/statements/Return.h"
#include "ast/types/CapturingFunctionType.h"
#include "ast/values/LambdaFunction.h"
#include "ASTUtils.h"
#include "ast/values/AccessChain.h"
#include "ast/values/IndexOperator.h"
#include "ast/values/VariableIdentifier.h"
#include "ast/structures/FunctionDeclaration.h"
#include "ast/structures/StructDefinition.h"
#include "ast/structures/GenericStructDecl.h"
#include "ast/structures/GenericVariantDecl.h"
#include "ast/structures/GenericUnionDecl.h"
#include "ast/structures/GenericMembersDecl.h"
#include "ast/structures/VariantDefinition.h"
#include "ast/structures/VariantMember.h"
#include "ast/statements/Typealias.h"
#include "ast/values/FunctionCall.h"
#include "ast/types/GenericType.h"
#include "ast/types/PointerType.h"
#include "ast/types/ReferenceType.h"
#include "ast/types/ArrayType.h"
#include "ast/types/MaybeRuntimeType.h"
#include "ast/types/RuntimeType.h"
#include "ast/types/StructType.h"
#include "ast/types/UnionType.h"
#include "ast/types/DynamicType.h"
#include "ast/types/FunctionType.h"
#include "ast/types/IntNType.h"
#include "ast/structures/UnionDef.h"
#include "ast/structures/InterfaceDefinition.h"
#include "ast/structures/EnumDeclaration.h"
#include "compiler/mangler/NameMangler.h"
#include "preprocess/2c/BufferedWriter.h"
#include "GenericUtils.h"
#include "compiler/SymbolResolver.h"
#include <cstdint>
#include <atomic>

bool has_function_call_before(Value* value) {
    switch(value->val_kind()) {
        case ValueKind::Identifier:
            return false;
        case ValueKind::FunctionCall:
            return true;
        case ValueKind::IndexOperator:
            return has_function_call_before(value->as_index_op_unsafe()->parent_val);
        case ValueKind::AccessChain:
            for(const auto child : value->as_access_chain_unsafe()->values) {
                if(has_function_call_before(child)) {
                    return true;
                }
            }
            return false;
        default:
            return false;
    }
}

VariableIdentifier* get_first_chain_id(Value* value) {
    switch(value->val_kind()) {
        case ValueKind::Identifier:
            return value->as_identifier_unsafe();
        case ValueKind::AccessChain:{
            const auto chain = value->as_access_chain_unsafe();
            return get_first_chain_value(chain->values.front());
        }
        case ValueKind::FunctionCall:
            return get_first_chain_value(value->as_func_call_unsafe()->parent_val);
        case ValueKind::IndexOperator:
            return get_first_chain_value(value->as_index_op_unsafe()->parent_val);
        default:
            return nullptr;
    }
}

Value* get_parent_from(Value* value) {
    switch(value->val_kind()) {
        case ValueKind::Identifier:
            return nullptr;
        case ValueKind::AccessChain:{
            const auto chain = value->as_access_chain_unsafe();
            if(chain->values.size() > 1) {
                return chain->values[chain->values.size() - 2];
            } else {
                return nullptr;
            }
        }
        case ValueKind::FunctionCall:
            return value->as_func_call_unsafe()->parent_val;
        case ValueKind::IndexOperator:
            return value->as_index_op_unsafe()->parent_val;
        default:
            return nullptr;
    }
}

Value* get_grandpa_from(Value* value) {
    switch(value->val_kind()) {
        case ValueKind::Identifier:
            return nullptr;
        case ValueKind::AccessChain:{
            const auto chain = value->as_access_chain_unsafe();
            if(chain->values.size() > 2) {
                return chain->values[chain->values.size() - 3];
            } else {
                return nullptr;
            }
        }
        case ValueKind::FunctionCall:
            return get_parent_from(value->as_func_call_unsafe()->parent_val);
        case ValueKind::IndexOperator:
            return get_parent_from(value->as_index_op_unsafe()->parent_val);
        default:
            return nullptr;
    }
}

Value* build_parent_chain(std::vector<Value*>& values, ASTAllocator& allocator) {
    if(values.size() > 1) {
        if(values.size() == 2) {
            return values.front();
        } else {
            const auto first = values.front();
            const auto parent = new (allocator.allocate<AccessChain>()) AccessChain(first->encoded_location());
            unsigned i = 0;
            while(i < values.size() - 1) {
                parent->values.emplace_back(values[i]);
                i++;
            }
            parent->setType(parent->values.back()->getType());
            return parent;
        }
    } else {
        return nullptr;
    }
}

Value* build_parent_chain(Value* value, ASTAllocator& allocator) {
    switch(value->val_kind()) {
        case ValueKind::Identifier:
            return nullptr;
        case ValueKind::FunctionCall:
            return value->as_func_call_unsafe()->parent_val;
        case ValueKind::IndexOperator:
            return value->as_index_op_unsafe()->parent_val;
        case ValueKind::AccessChain:{
            const auto chain = value->as_access_chain_unsafe();
            return build_parent_chain(chain->values, allocator);
        }
        default:
            return nullptr;
    }
}

FunctionCall* call_with_arg(FunctionDeclaration* decl, Value* arg, BaseType* expected_type, ASTAllocator& allocator, ASTDiagnoser& diagnoser) {
    const auto location = arg->encoded_location();
    auto& id_view = decl->identifier;
    auto str = allocator.allocate_str(id_view.data(), id_view.size());
    auto id = new (allocator.allocate<VariableIdentifier>()) VariableIdentifier(chem::string_view(str, id_view.size()), location);
    id->linked = decl;
    id->setType(decl->known_type());
    auto imp_call = new (allocator.allocate<FunctionCall>()) FunctionCall(id, location);
    imp_call->parent_val = id;
    imp_call->values.emplace_back(arg);
    imp_call->setType(decl->returnType);
    return imp_call;
}

void infer_generic_args(
    ASTAllocator& allocator,
    std::vector<TypeLoc>& out_generic_args,
    std::vector<GenericTypeParameter*>& generic_params,
    FunctionCall* call,
    ASTDiagnoser& diagnoser,
    BaseType* expected_type
) {

    const auto total = generic_params.size();

    // infer args, if user gave less args than expected
    if(call->generic_list.size() != total) {
        call->infer_generic_args(allocator, diagnoser, out_generic_args);
    }

    if(expected_type) {
        call->infer_return_type(diagnoser, out_generic_args, expected_type);
    }

}

/**
 * canonicalize a type argument for comparing generic instantiations.
 *
 * `BaseType::canonical()` unwraps a `GenericType` to a `LinkedType` referring to
 * the generic's *master* declaration, dropping the type arguments. Using that as
 * the instantiation key makes `Foo<Result<int, E>>` and `Foo<Result<bool, E>>`
 * (or two aliases of the same generic) compare equal, so the second lookup
 * reuses the first instantiation and its mangled name. Here we unwrap type
 * aliases but keep (stop at) a `GenericType` so its arguments still take part in
 * the comparison.
 */
static BaseType* canonicalize_instantiation_arg(BaseType* type) {
    if(type == nullptr) {
        return nullptr;
    }
    if(type->kind() == BaseTypeKind::Generic) {
        return type;
    }
    const auto node = type->get_direct_linked_node();
    if(node != nullptr && node->kind() == ASTNodeKind::TypealiasStmt) {
        return canonicalize_instantiation_arg(
                const_cast<BaseType*>(node->as_typealias_unsafe()->actual_type.getType()));
    }
    const auto can = type->canonical();
    if(can->kind() == BaseTypeKind::Generic) {
        return can;
    }
    return can;
}

int16_t get_iteration_for(
        const std::span<std::span<BaseType*>>& instantiations,
        std::vector<TypeLoc>& generic_list
) {
    if(instantiations.empty()) return -1;
    int16_t i = 0;
    unsigned j;
    const auto total = instantiations.size();
    while(i < total) {
        bool all_params_found = true;
        auto& instantiation = instantiations[i];
        j = 0;
        for(const auto instType : instantiation) {
            const auto generic_arg_pure = generic_list[j];
            const auto this_arg = canonicalize_instantiation_arg(instType);
            const auto other_arg = generic_arg_pure
                    ? canonicalize_instantiation_arg(const_cast<BaseType*>(generic_arg_pure.getType()))
                    : nullptr;
            if(other_arg == nullptr || !this_arg->is_same(other_arg)) {
                all_params_found = false;
                break;
            }
            j++;
        }
        if(all_params_found) {
            break;
        }
        i++;
    }
    if(i == total) {
        return -1;
    }
    return i;
}

std::pair<int16_t, bool> register_generic_usage(
        ASTAllocator& astAllocator,
        void* key,
        InstantiationsContainer& container,
        std::vector<TypeLoc>& generic_list,
        std::vector<void*>& instVec
) {

    // check if previous instantiation already exists
    auto instantiations = container.getInstantiationTypesFor(key);
    auto i = get_iteration_for(instantiations, generic_list);
    if(i != -1) return { i, false};

    // allocate generic list vector on the allocator (so we can pass it around as a span)
    const auto initial = (BaseType**) astAllocator.allocate_released_size(sizeof(void*) * generic_list.size(), alignof(void*));
    auto vec = initial;
    for(auto& type : generic_list) {
        *vec = const_cast<BaseType*>(type.getType())->copy(astAllocator);
        vec++;
    }
    auto generic_list_allocated = std::span<BaseType*>(initial, generic_list.size());

    // register the instantiation
    // TODO: registering with file id
    const auto index = container.registerInstantiation(key, generic_list_allocated, instVec, 0);
    return { (int16_t) index, true };

}

bool is_node_parent_of(ASTNode* params_node, GenericTypeParameter* param) {
    if (params_node == nullptr || param == nullptr) {
        return false;
    }
    const auto parent = param->parent();
    if(parent == params_node) {
        return true;
    }
    if(parent->kind() == ASTNodeKind::FunctionDecl) {
        return parent->as_function_unsafe()->generic_parent == params_node;
    }
    // A container member's payload parameters are owned by the generic
    // declaration, while inference is handed the member itself (a variant
    // payload parameter is the case that needs this).
    ASTNode* container_node = nullptr;
    switch(params_node->kind()) {
        case ASTNodeKind::VariantMember:
        case ASTNodeKind::StructMember:
            container_node = params_node->parent();
            break;
        default:
            break;
    }
    if(container_node == nullptr) {
        return false;
    }
    auto* container = container_node->get_members_container();
    return container != nullptr && (ASTNode*) container->generic_parent == parent;
}

bool are_linked_same(ASTNode* param_node, ASTNode* arg_node) {
    if(param_node == arg_node) {
        return true;
    } else {
        switch(arg_node->kind()) {
            case ASTNodeKind::StructDecl:
                return ((ASTNode*) arg_node->as_struct_def_unsafe()->generic_parent) == param_node;
            case ASTNodeKind::VariantDecl:
                return ((ASTNode*) arg_node->as_variant_def_unsafe()->generic_parent) == param_node;
            default:
                return false;
        }
    }
}

TypeLoc get_param_def_type(BaseType* type) {
    const auto linked = type->get_direct_linked_node();
    if(linked && linked->kind() == ASTNodeKind::GenericTypeParam) {
        return linked->as_generic_type_param_unsafe()->def_type;
    } else {
        return nullptr;
    }
}

// A lambda argument is linked against a generic expected function type, so its
// declared `returnType` can still be the callee's return parameter (`U`). The
// body is already linked at this point; use the first returned expression's
// type to infer the concrete output type.
static BaseType* lambda_body_return_type(LambdaFunction* lambda) {
    if (lambda == nullptr) return nullptr;
    for (ASTNode* node : lambda->scope.nodes) {
        if (node != nullptr && node->kind() == ASTNodeKind::ReturnStmt) {
            auto* ret = node->as_return_unsafe();
            if (ret->value != nullptr && ret->value->getType() != nullptr) {
                return ret->value->getType();
            }
        }
    }
    return nullptr;
}

void infer_types_by_args(
        ASTDiagnoser& diagnoser,
        ASTNode* params_node,
        unsigned int generic_list_size,
        BaseType* param_type,
        TypeLoc arg_type,
        std::vector<TypeLoc>& inferred,
        Value* debug_value
) {
    BaseType* canonical_param = param_type->canonical();
    if (canonical_param != nullptr && canonical_param != param_type &&
        canonical_param->kind() == BaseTypeKind::CapturingFunction) {
        infer_types_by_args(diagnoser, params_node, generic_list_size,
                            canonical_param, arg_type, inferred, debug_value);
        return;
    }
    switch(param_type->kind()) {
        case BaseTypeKind::Linked:{
            const auto linked = param_type->linked_node();
            if (linked == nullptr) break;
            const auto linked_kind = linked->kind();
            if(linked_kind == ASTNodeKind::GenericTypeParam) {
                // directly linked generic param like func <T> add(param : T) or func add() : T
                // so we have param type T which is linked with a generic type parameter and arg type the inferred type
                const auto gen_param = linked->as_generic_type_param_unsafe();
                auto& inferred_type = inferred[gen_param->param_index];
                if(inferred_type == nullptr && is_node_parent_of(params_node, gen_param) && gen_param->param_index >= generic_list_size) {
                    // get the function argument for this arg_offset
                    inferred_type = arg_type;
                }
            } else if(linked_kind == ASTNodeKind::StructDecl) {
                // the arg type is a generic type like in a function return func copy() : MyVector<int> { return { 2 } }
                // however the param type is MyVector<T> and we must infer the types using the arg type
                const auto container = linked->as_members_container_unsafe();
                if(arg_type->kind() == BaseTypeKind::Generic) {
                    // TODO handle this case
                }
            }
            break;
        }
        case BaseTypeKind::Generic: {
            // not directly linked generic param like func <T> add(param : Thing<T>)
            const auto arg_type_gen = (GenericType*) arg_type.getType();
            const auto param_type_gen = (GenericType*) param_type;
            const auto arg_type_kind = arg_type->kind();
            if(arg_type_kind == BaseTypeKind::Generic && are_linked_same(param_type->get_direct_linked_canonical_node(), arg_type->get_direct_linked_canonical_node())) {
                const auto child_gen_size = param_type_gen->types.size();
                unsigned i = 0;
                while(i < child_gen_size) {
                    const auto param_type_child = param_type_gen->types[i];
                    const auto arg_type_child = i < arg_type_gen->types.size() ? arg_type_gen->types[i] : get_param_def_type(param_type_child);
                    if(arg_type_child) {
                        infer_types_by_args(diagnoser, params_node, generic_list_size, param_type_child, arg_type_child, inferred, debug_value);
                    } else {
                        diagnoser.error(debug_value) << "couldn't infer generic argument for " << param_type_gen->representation() << ", at index " << std::to_string(i);
                    }
                    i++;
                }
            }
            break;
        }
        case BaseTypeKind::Pointer: {
            if(arg_type->kind() == BaseTypeKind::Pointer) {
                infer_types_by_args(diagnoser, params_node, generic_list_size, param_type->as_pointer_type_unsafe()->type, {arg_type->as_pointer_type_unsafe()->type, arg_type.encoded_location()}, inferred, debug_value);
            }
            break;
        }
        case BaseTypeKind::Reference: {
            if(arg_type->kind() == BaseTypeKind::Reference) {
                infer_types_by_args(diagnoser, params_node, generic_list_size, param_type->as_reference_type_unsafe()->type, {arg_type->as_reference_type_unsafe()->type, arg_type.encoded_location()}, inferred, debug_value);
            } else {
                infer_types_by_args(diagnoser, params_node, generic_list_size, param_type->as_reference_type_unsafe()->type, arg_type, inferred, debug_value);
            }
            break;
        }
        case BaseTypeKind::Function: {
            if (arg_type->kind() != BaseTypeKind::Function) break;
            auto* param_fn = param_type->as_function_type_unsafe();
            auto* arg_fn = arg_type->as_function_type_unsafe();
            if (param_fn->params.size() != arg_fn->params.size()) break;
            for (size_t i = 0; i < param_fn->params.size(); ++i) {
                auto* pp = param_fn->params[i];
                auto* ap = arg_fn->params[i];
                if (pp && ap && pp->type && ap->type) {
                    infer_types_by_args(diagnoser, params_node, generic_list_size,
                                        pp->type, {ap->type, arg_type.encoded_location()},
                                        inferred, debug_value);
                }
            }
            if (param_fn->returnType) {
                BaseType* actual_return = arg_fn->returnType;
                if (auto* lambda = arg_fn->as_lambda()) {
                    if (auto* body_return = lambda_body_return_type(lambda)) {
                        actual_return = body_return;
                    }
                }
                if (actual_return) {
                    infer_types_by_args(diagnoser, params_node, generic_list_size,
                                        param_fn->returnType,
                                        {actual_return, arg_type.encoded_location()},
                                        inferred, debug_value);
                }
            }
            break;
        }
        case BaseTypeKind::CapturingFunction: {
            auto* param_cap = param_type->as_capturing_func_type_unsafe();
            BaseType* arg_canon = arg_type->canonical();
            if (arg_canon != nullptr && arg_canon->kind() == BaseTypeKind::CapturingFunction) {
                auto* arg_cap = arg_canon->as_capturing_func_type_unsafe();
                infer_types_by_args(diagnoser, params_node, generic_list_size,
                                    param_cap->func_type, arg_cap->func_type,
                                    inferred, debug_value);
                if (param_cap->capture_env && arg_cap->capture_env) {
                    infer_types_by_args(diagnoser, params_node, generic_list_size,
                                        param_cap->capture_env, arg_cap->capture_env,
                                        inferred, debug_value);
                }
            } else if (arg_canon != nullptr && arg_canon->kind() == BaseTypeKind::Function) {
                infer_types_by_args(diagnoser, params_node, generic_list_size,
                                    param_cap->func_type,
                                    {arg_canon, arg_type.encoded_location()},
                                    inferred, debug_value);
                auto* lambda = arg_canon->as_function_type_unsafe()->as_lambda();
                if (param_cap->capture_env && lambda && lambda->capture_env) {
                    infer_types_by_args(diagnoser, params_node, generic_list_size,
                                        param_cap->capture_env, lambda->capture_env,
                                        inferred, debug_value);
                }
            }
            break;
        }
        default:
            return;
    }
}

bool initialize_generic_args(
        ASTDiagnoser& diagnoser,
        std::vector<TypeLoc>& out_generic_args,
        std::vector<GenericTypeParameter*>& generic_params,
        std::vector<TypeLoc>& user_generic_list
) {
    // reserve the generic args
    const auto total = generic_params.size();

    // check if user gave way too many generic arguments
    const auto user_given = user_generic_list.size();
    if(user_given > total) {
        diagnoser.error(user_generic_list[total].encoded_location()) << "too many generic arguments given, expected " << std::to_string(total) << " given " << std::to_string(user_given);
        return false;
    }

    // set all to nullptr
    out_generic_args.reserve(total);
    unsigned i = 0;
    while(i < total) {
        out_generic_args.emplace_back(nullptr);
        i++;
    }

    // set given generic args to generic parameters
    i = 0;
    while(i < user_given) {
        out_generic_args[i] = user_generic_list[i];
        i++;
    }

    return true;
}

bool check_inferred_generic_args(
        ASTDiagnoser& diagnoser,
        std::vector<TypeLoc>& generic_args,
        std::vector<GenericTypeParameter*>& generic_params,
        SourceLocation location
) {
    unsigned i = 0;
    const auto total = generic_args.size();
    while(i < total) {
        auto& typeLoc = generic_args[i];
        if(typeLoc == nullptr) {
            auto param = generic_params[i];
            if(param->def_type != nullptr) {
                typeLoc = param->def_type;
                i++;
                continue;
            }
            diagnoser.error(location) << "couldn't infer type for generic parameter at index " << std::to_string(i) << ", no default type has been given";
            return false;
        }
        i++;
    }
    return true;
}

bool type_mentions_generic_param(const BaseType* type) {
    if(type == nullptr) {
        return false;
    }
    auto* t = const_cast<BaseType*>(type);
    switch(t->kind()) {
        case BaseTypeKind::Linked: {
            const auto linked = t->as_linked_type_unsafe()->linked;
            return linked != nullptr && linked->kind() == ASTNodeKind::GenericTypeParam;
        }
        case BaseTypeKind::Generic: {
            for(const auto& arg : t->as_generic_type_unsafe()->types) {
                if(type_mentions_generic_param(arg.getType())) {
                    return true;
                }
            }
            return false;
        }
        case BaseTypeKind::Pointer:
            return type_mentions_generic_param(t->as_pointer_type_unsafe()->type);
        case BaseTypeKind::Reference:
            return type_mentions_generic_param(t->as_reference_type_unsafe()->type);
        case BaseTypeKind::Array:
            return type_mentions_generic_param(t->as_array_type_unsafe()->elem_type);
        case BaseTypeKind::Function: {
            const auto* fn = t->as_function_type_unsafe();
            for(const auto param : fn->params) {
                if(type_mentions_generic_param(param->type.getType())) {
                    return true;
                }
            }
            return type_mentions_generic_param(fn->returnType);
        }
        case BaseTypeKind::CapturingFunction: {
            const auto* cf = t->as_capturing_func_type_unsafe();
            return type_mentions_generic_param(cf->func_type)
                || type_mentions_generic_param(cf->instance_type);
        }
        case BaseTypeKind::MaybeRuntime:
            return type_mentions_generic_param(t->as_maybe_runtime_type_unsafe()->underlying);
        case BaseTypeKind::Runtime:
            return type_mentions_generic_param(t->as_runtime_type_unsafe()->underlying);
        default:
            return false;
    }
}

// ---------------------------------------------------------------------------
// content-derived instantiation names (see GenericUtils.h)
// ---------------------------------------------------------------------------

namespace {

void write_type_identity(NameMangler& mangler, BufferedWriter& w, const BaseType* type);

void write_linked_identity(NameMangler& mangler, BufferedWriter& w, ASTNode* node) {
    if (node == nullptr) {
        w << '?';
        return;
    }
    mangler.mangle(w, node);
}

/**
 * Spell one type into `w` as a *module-independent* identity: every named type is
 * written by its mangled (module-qualified) name, and an instantiation writes its
 * own content hash, which is already set when it appears as an argument (a nested
 * instantiation is registered and hashed before the outer one finalizes its
 * signature). Never writes a pointer, an address or a source location, so two
 * builds of the same program produce the same bytes.
 */
void write_type_identity(NameMangler& mangler, BufferedWriter& w, const BaseType* type_in) {
    auto* type = const_cast<BaseType*>(type_in);
    if (type == nullptr) {
        w << 'x';
        return;
    }
    switch (type->kind()) {
        case BaseTypeKind::Any: w << 'a'; return;
        case BaseTypeKind::Bool: w << 'b'; return;
        case BaseTypeKind::Double: w << 'd'; return;
        case BaseTypeKind::Float: w << 'f'; return;
        case BaseTypeKind::LongDouble: w << 'D'; return;
        case BaseTypeKind::Float128: w << 'F'; return;
        case BaseTypeKind::Complex: w << 'z'; return;
        case BaseTypeKind::String: w << 's'; return;
        case BaseTypeKind::ExpressiveString: w << 'E'; return;
        case BaseTypeKind::Void: w << 'v'; return;
        case BaseTypeKind::NullPtr: w << 'n'; return;
        case BaseTypeKind::Literal: w << 'l'; return;
        case BaseTypeKind::ExpressionType: w << 'e'; return;
        case BaseTypeKind::IfType: w << 'i'; return;
        case BaseTypeKind::Unknown: w << 'u'; return;
        case BaseTypeKind::IntN:
            // the exact integer kind (`u8` and `char` are different types)
            w << 'I';
            w << static_cast<unsigned>(type->as_intn_type_unsafe()->IntNKind());
            return;
        case BaseTypeKind::Pointer: {
            auto* ptr = type->as_pointer_type_unsafe();
            if (ptr->is_mutable) {
                w << "pm";
            } else {
                w << "p";
            }
            write_type_identity(mangler, w, ptr->type);
            return;
        }
        case BaseTypeKind::Reference: {
            auto* ref = type->as_reference_type_unsafe();
            if (ref->is_mutable) {
                w << "rm";
            } else {
                w << "r";
            }
            write_type_identity(mangler, w, ref->type);
            return;
        }
        case BaseTypeKind::Array: {
            auto* arr = type->as_array_type_unsafe();
            w << 'A';
            if (arr->has_array_size()) {
                w << static_cast<unsigned long long>(arr->get_array_size());
            } else {
                w << '?';
            }
            w << ':';
            write_type_identity(mangler, w, arr->elem_type);
            return;
        }
        case BaseTypeKind::Linked: {
            ASTNode* linked = type->as_linked_type_unsafe()->linked;
            ASTNode* target = linked;
            BaseType* expanded = nullptr;
            ASTNode* seen[64];
            unsigned seen_count = 0;
            for (unsigned hops = 0;
                 target && target->kind() == ASTNodeKind::TypealiasStmt && hops < 256;
                 ++hops) {
                bool cycle = false;
                for (unsigned i = 0; i < seen_count; ++i) {
                    if (seen[i] == target) { cycle = true; break; }
                }
                if (cycle) break;
                if (seen_count < 64) seen[seen_count++] = target;
                BaseType* actual = target->as_typealias_unsafe()->actual_type;
                if (!actual) break;
                if (actual->kind() == BaseTypeKind::Linked) {
                    ASTNode* next = actual->as_linked_type_unsafe()->linked;
                    if (!next) break;
                    target = next;
                    continue;
                }
                expanded = actual;
                break;
            }
            if (expanded != nullptr) {
                // A type alias and its underlying type denote the same concrete
                // type. Hash both by the underlying identity: parallel symres may
                // register an instantiation through either spelling first, and
                // the content-derived name must not depend on which won.
                write_type_identity(mangler, w, expanded);
                return;
            }
            if (!target || target->kind() == ASTNodeKind::TypealiasStmt) target = linked;
            w << 'L';
            write_linked_identity(mangler, w, target);
            return;
        }
        case BaseTypeKind::Generic: {
            auto* gen = type->as_generic_type_unsafe();
            w << 'G';
            write_linked_identity(mangler, w, gen->referenced ? gen->referenced->linked : nullptr);
            w << '<';
            for (const auto& arg : gen->types) {
                write_type_identity(mangler, w, arg.getType());
                w << ',';
            }
            w << '>';
            return;
        }
        case BaseTypeKind::Dynamic: {
            auto* dyn = type->as_dynamic_type_unsafe();
            w << 'Y';
            write_type_identity(mangler, w, dyn->referenced);
            w << ':';
            w << static_cast<unsigned>(dyn->auto_traits);
            return;
        }
        case BaseTypeKind::Struct:
        case BaseTypeKind::Union: {
            const bool is_struct = type->kind() == BaseTypeKind::Struct;
            w << (is_struct ? 'S' : 'U');
            ASTNode* linked = type->get_direct_linked_node();
            if (linked != nullptr) {
                write_linked_identity(mangler, w, linked);
            } else if (is_struct) {
                w << type->as_struct_type_unsafe()->name;
            } else {
                w << type->as_union_type_unsafe()->name;
            }
            return;
        }
        case BaseTypeKind::Function: {
            auto* fn = type->as_function_type_unsafe();
            w << 'P';
            write_type_identity(mangler, w, fn->returnType);
            w << '(';
            for (auto* param : fn->params) {
                write_type_identity(mangler, w, param->type.getType());
                w << ',';
            }
            w << ')';
            if (fn->data.isVariadic) w << "...";
            if (fn->data.is_async) w << "async";
            return;
        }
        case BaseTypeKind::CapturingFunction: {
            // `CapturingFunction` is a *separate* class from `FunctionType`
            // (`as_func_type()` would be the wrong cast): its identity is the
            // callable type plus the erased `instance_type` struct it rides on.
            auto* cap = type->as_capturing_func_type_unsafe();
            w << 'C';
            write_type_identity(mangler, w, cap->func_type);
            w << '|';
            write_type_identity(mangler, w, cap->instance_type);
            return;
        }
        case BaseTypeKind::MaybeRuntime:
            w << 'M';
            write_type_identity(mangler, w, type->as_maybe_runtime_type_unsafe()->underlying);
            return;
        case BaseTypeKind::Runtime:
            w << 'R';
            write_type_identity(mangler, w, type->as_runtime_type_unsafe()->underlying);
            return;
        default:
            // No kind is expected to land here; the numeric tag keeps two
            // distinct unhandled kinds apart rather than collapsing them.
            w << '#';
            w << static_cast<unsigned>(type->kind());
            return;
    }
}

uint64_t fnv1a64(const char* data, size_t len) {
    uint64_t hash = 1469598103934665603ull;
    for (size_t i = 0; i < len; ++i) {
        hash ^= static_cast<unsigned char>(data[i]);
        hash *= 1099511628211ull;
    }
    return hash;
}

} // namespace

uint64_t instantiation_mangle_hash(ASTNode* owner, const std::vector<TypeLoc>& args) {
    BufferedWriter w(256);
    NameMangler mangler;
    // the owner's qualified name: the generic declaration, not the instantiation
    // (a bare container name is ambiguous — `std::span` and `common_tests::span`
    // share their arguments)
    if (owner != nullptr) {
        mangler.mangle(w, owner);
    }
    w << '|';
    for (const auto& arg : args) {
        write_type_identity(mangler, w, arg.getType());
        w << ',';
    }
    const uint64_t hash = fnv1a64(w.data(), w.getPosition());
    // 0 means "no content hash" to the mangler (it falls back to the position),
    // so a degenerate hash must not be spelled as one
    return hash == 0 ? 1 : hash;
}
// ── A1.22 opt-in linear type helpers ────────────────────────────────────────
namespace {

bool linear_decl_node(ASTNode* node) {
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
        case ASTNodeKind::GenericStructDecl:
            return node->as_gen_struct_def_unsafe()->master_impl &&
                   node->as_gen_struct_def_unsafe()->master_impl->is_linear();
        case ASTNodeKind::GenericVariantDecl:
            return node->as_gen_variant_decl_unsafe()->master_impl &&
                   node->as_gen_variant_decl_unsafe()->master_impl->is_linear();
        case ASTNodeKind::GenericUnionDecl:
            return node->as_gen_union_decl_unsafe()->master_impl &&
                   node->as_gen_union_decl_unsafe()->master_impl->is_linear();
        default:
            return false;
    }
}

GenericMembersDecl* generic_members_node(ASTNode* node) {
    if (node == nullptr) return nullptr;
    switch (node->kind()) {
        case ASTNodeKind::GenericStructDecl:
            return node->as_gen_struct_def_unsafe();
        case ASTNodeKind::GenericVariantDecl:
            return node->as_gen_variant_decl_unsafe();
        case ASTNodeKind::GenericUnionDecl:
            return node->as_gen_union_decl_unsafe();
        default:
            return nullptr;
    }
}

bool type_uses_param_inline(BaseType* type, GenericTypeParameter* param,
                            std::unordered_set<const BaseType*>& visiting, int depth);
bool generic_param_is_inline(GenericMembersDecl* gd, unsigned index,
                             std::unordered_set<const BaseType*>& visiting, int depth);

bool generic_param_is_inline(GenericMembersDecl* gd, unsigned index,
                             std::unordered_set<const BaseType*>& visiting, int depth) {
    if (gd == nullptr || depth > 16 || index >= gd->generic_params.size()) return false;
    GenericTypeParameter* param = gd->generic_params[index];
    if (param == nullptr) return false;
    ASTNode* master = nullptr;
    switch (gd->kind()) {
        case ASTNodeKind::GenericStructDecl:
            master = gd->as_gen_struct_def_unsafe()->master_impl;
            break;
        case ASTNodeKind::GenericVariantDecl:
            master = gd->as_gen_variant_decl_unsafe()->master_impl;
            break;
        case ASTNodeKind::GenericUnionDecl:
            master = gd->as_gen_union_decl_unsafe()->master_impl;
            break;
        default:
            return false;
    }
    if (master == nullptr) return false;
    if (master->kind() == ASTNodeKind::VariantDecl) {
        auto* vd = master->as_variant_def_unsafe();
        for (auto* var : vd->variables()) {
            if (var == nullptr) continue;
            auto* member = var->as_variant_member_unsafe();
            if (!member) continue;
            for (auto& entry : member->values) {
                VariantMemberParam* p = entry.second;
                if (p && p->type &&
                    type_uses_param_inline(const_cast<BaseType*>(p->type.getType()),
                                           param, visiting, depth + 1)) {
                    return true;
                }
            }
        }
        return false;
    }
    auto* vc = master->get_members_container();
    if (vc == nullptr) return false;
    for (auto* var : vc->variables()) {
        if (var == nullptr) continue;
        BaseType* ft = var->known_type();
        if (ft && type_uses_param_inline(ft, param, visiting, depth + 1)) return true;
    }
    for (auto& inh : vc->inherited) {
        if (inh.type && type_uses_param_inline(const_cast<BaseType*>(inh.type.getType()),
                                               param, visiting, depth + 1)) {
            return true;
        }
    }
    return false;
}

bool type_uses_param_inline(BaseType* type, GenericTypeParameter* param,
                            std::unordered_set<const BaseType*>& visiting, int depth) {
    if (type == nullptr || param == nullptr || depth > 16) return false;
    if (!visiting.insert(type).second) return false;
    const auto kind = type->kind();
    if (kind == BaseTypeKind::Pointer || kind == BaseTypeKind::Reference ||
        kind == BaseTypeKind::Function || kind == BaseTypeKind::CapturingFunction ||
        kind == BaseTypeKind::Dynamic || kind == BaseTypeKind::Runtime) {
        return false;
    }
    if (kind == BaseTypeKind::Array) {
        return type_uses_param_inline(
            const_cast<BaseType*>(type->as_array_type_unsafe()->elem_type.getType()),
            param, visiting, depth + 1);
    }
    if (kind == BaseTypeKind::Linked) {
        ASTNode* linked = type->as_linked_type_unsafe()->linked;
        if (linked && linked->kind() == ASTNodeKind::GenericTypeParam) {
            auto* tp = linked->as_generic_type_param_unsafe();
            return tp == param || tp->identifier == param->identifier;
        }
        return false;
    }
    if (kind == BaseTypeKind::Generic) {
        auto* gen = type->as_generic_type_unsafe();
        ASTNode* ref = gen && gen->referenced ? gen->referenced->linked : nullptr;
        GenericMembersDecl* inner = generic_members_node(ref);
        if (inner == nullptr) return false;
        if (linear_decl_node(ref)) {
            for (auto& arg : gen->types) {
                if (type_uses_param_inline(const_cast<BaseType*>(arg.getType()),
                                           param, visiting, depth + 1)) return true;
            }
            return false;
        }
        for (size_t i = 0; i < gen->types.size(); ++i) {
            if (type_uses_param_inline(const_cast<BaseType*>(gen->types[i].getType()),
                                       param, visiting, depth + 1) &&
                generic_param_is_inline(inner, static_cast<unsigned>(i), visiting, depth + 1)) {
                return true;
            }
        }
        return false;
    }
    return false;
}

bool decl_contains_linear(ASTNode* node, std::unordered_set<const BaseType*>& visiting) {
    if (node == nullptr) return false;
    if (linear_decl_node(node)) return true;
    if (node->kind() == ASTNodeKind::VariantDecl) {
        auto* vd = node->as_variant_def_unsafe();
        for (auto* var : vd->variables()) {
            if (!var) continue;
            auto* member = var->as_variant_member_unsafe();
            if (!member) continue;
            for (auto& entry : member->values) {
                VariantMemberParam* p = entry.second;
                if (p && p->type) {
                    BaseType* t = const_cast<BaseType*>(p->type.getType());
                    if (t->kind() == BaseTypeKind::Pointer ||
                        t->kind() == BaseTypeKind::Reference) continue;
                    if (decl_contains_linear(t->get_direct_linked_canonical_node(), visiting) ||
                        decl_contains_linear(t->get_direct_linked_node(), visiting)) return true;
                    // Generic payloads are checked by the generic branch.
                    if (t->kind() == BaseTypeKind::Generic) {
                        auto* gen = t->as_generic_type_unsafe();
                        ASTNode* ref = gen && gen->referenced ? gen->referenced->linked : nullptr;
                        if (linear_decl_node(ref)) return true;
                        for (auto& arg : gen->types) {
                            BaseType* at = const_cast<BaseType*>(arg.getType());
                            if ((at->kind() == BaseTypeKind::Pointer ||
                                 at->kind() == BaseTypeKind::Reference)) continue;
                            if (decl_contains_linear(at->get_direct_linked_canonical_node(), visiting) ||
                                decl_contains_linear(at->get_direct_linked_node(), visiting)) {
                                return true;
                            }
                        }
                    }
                }
            }
        }
        return false;
    }
    auto* vc = node->get_members_container();
    if (vc == nullptr) return false;
    for (auto* var : vc->variables()) {
        if (!var) continue;
        BaseType* t = var->known_type();
        if (!t) continue;
        if (t->kind() == BaseTypeKind::Pointer || t->kind() == BaseTypeKind::Reference) continue;
        if (t->kind() == BaseTypeKind::Generic) {
            auto* gen = t->as_generic_type_unsafe();
            ASTNode* ref = gen && gen->referenced ? gen->referenced->linked : nullptr;
            if (linear_decl_node(ref)) return true;
            for (auto& arg : gen->types) {
                BaseType* at = const_cast<BaseType*>(arg.getType());
                if (at->kind() == BaseTypeKind::Pointer ||
                    at->kind() == BaseTypeKind::Reference) continue;
                if (decl_contains_linear(at->get_direct_linked_canonical_node(), visiting) ||
                    decl_contains_linear(at->get_direct_linked_node(), visiting)) {
                    return true;
                }
            }
            continue;
        }
        if (decl_contains_linear(t->get_direct_linked_canonical_node(), visiting) ||
            decl_contains_linear(t->get_direct_linked_node(), visiting)) {
            return true;
        }
    }
    return false;
}

bool ast_type_contains_linear(BaseType* type, std::unordered_set<const BaseType*>& visiting) {
    if (type == nullptr) return false;
    if (!visiting.insert(type).second) return false;
    switch (type->kind()) {
        case BaseTypeKind::Pointer:
        case BaseTypeKind::Reference:
        case BaseTypeKind::Function:
        case BaseTypeKind::CapturingFunction:
        case BaseTypeKind::Dynamic:
        case BaseTypeKind::Runtime:
            return false;
        case BaseTypeKind::Array:
            return ast_type_contains_linear(
                const_cast<BaseType*>(type->as_array_type_unsafe()->elem_type.getType()),
                visiting);
        case BaseTypeKind::Generic: {
            auto* gen = type->as_generic_type_unsafe();
            ASTNode* ref = gen && gen->referenced ? gen->referenced->linked : nullptr;
            if (linear_decl_node(ref)) return true;
            GenericMembersDecl* gd = generic_members_node(ref);
            if (gd != nullptr) {
                for (size_t i = 0; i < gen->types.size(); ++i) {
                    BaseType* arg = const_cast<BaseType*>(gen->types[i].getType());
                    if (arg == nullptr) continue;
                    if (ast_type_contains_linear(arg, visiting) &&
                        generic_param_is_inline(gd, static_cast<unsigned>(i), visiting, 0)) {
                        return true;
                    }
                }
            }
            ASTNode* linked = type->get_direct_linked_node();
            if (linked != nullptr && decl_contains_linear(linked, visiting)) return true;
            return false;
        }
        default: {
            ASTNode* linked = type->get_direct_linked_node();
            if (linked != nullptr && decl_contains_linear(linked, visiting)) return true;
            ASTNode* canon = type->canonical() ? type->canonical()->get_direct_linked_node() : nullptr;
            if (canon != nullptr && decl_contains_linear(canon, visiting)) return true;
            return false;
        }
    }
}

} // namespace

static std::atomic<uint32_t> g_parsed_linear_declarations{0};

void note_parsed_linear_declaration() {
    g_parsed_linear_declarations.fetch_add(1, std::memory_order_relaxed);
}

bool any_parsed_linear_declaration() {
    return g_parsed_linear_declarations.load(std::memory_order_relaxed) != 0;
}

bool check_generic_container_linear_args(
        GenericMembersDecl* generic_decl,
        const std::vector<TypeLoc>& args,
        ASTDiagnoser& diagnoser
) {
    if (generic_decl == nullptr) return true;
    if (!any_parsed_linear_declaration()) return true;
    for (size_t i = 0; i < args.size(); ++i) {
        BaseType* arg = const_cast<BaseType*>(args[i].getType());
        if (arg == nullptr) continue;
        std::unordered_set<const BaseType*> visiting;
        if (!ast_type_contains_linear(arg, visiting)) continue;
        std::unordered_set<const BaseType*> pvisiting;
        if (generic_param_is_inline(generic_decl, static_cast<unsigned>(i), pvisiting, 0)) {
            continue;
        }
        ASTNode* owner = nullptr;
        switch (generic_decl->kind()) {
            case ASTNodeKind::GenericStructDecl:
                owner = generic_decl->as_gen_struct_def_unsafe()->master_impl; break;
            case ASTNodeKind::GenericVariantDecl:
                owner = generic_decl->as_gen_variant_decl_unsafe()->master_impl; break;
            case ASTNodeKind::GenericUnionDecl:
                owner = generic_decl->as_gen_union_decl_unsafe()->master_impl; break;
            default:
                owner = generic_decl;
                break;
        }
        std::string msg = "linear type '";
        msg += arg->representation();
        msg += "' cannot be used as a generic argument here because the container "
               "does not own the parameter inline (no linear-aware container API)";
        (void)owner;
        diagnoser.error(args[i].getLocation()).with_code("SAFE-LINEAR-003")
            << msg.c_str();
        return false;
    }
    return true;
}
