// Copyright (c) Chemical Language Foundation 2025.

#include "GenericUnionDecl.h"
#include "ast/utils/GenericUtils.h"
#include "compiler/generics/GenInstantiatorAPI.h"
#include "ast/structures/GenericFuncDecl.h"
#include "compiler/ASTDiagnoser.h"
#include "std/except.h"

void GenericUnionDecl::finalize_signature(ASTAllocator& allocator, UnionDef* inst) {

    // copying the inherited types
    for(auto& inh : inst->inherited) {
        inh.type = inh.type.copy(allocator);
    }

    // copying the variables
    inst->copy_variables_in_place(allocator, inst);

    // finalizing the signature of functions (and copying other nodes)
    for(auto& node_ptr : inst->mut_evaluated_nodes()) {
        const auto node = node_ptr;
        switch (node->kind()) {
            case ASTNodeKind::FunctionDecl:
                GenericFuncDecl::finalize_signature(allocator, node->as_function_unsafe());
                break;
            case ASTNodeKind::GenericFuncDecl:
                GenericFuncDecl::finalize_signature(allocator, node->as_gen_func_decl_unsafe()->master_impl);
                break;
            default:
                // copying other nodes
                node_ptr = node->copy(allocator);
                node_ptr->set_parent(inst);
                break;
        }
    }

}

void GenericUnionDecl::finalize_body(ASTAllocator& allocator, UnionDef* def) {

    for(const auto func : def->master_functions()) {
        GenericFuncDecl::finalize_body(allocator, func);
    }

}

UnionDef* GenericUnionDecl::register_generic_args(
    GenericInstantiatorAPI& instantiator,
    std::vector<TypeLoc>& generic_args,
    InstantiationRequirement requirement
) {

    auto& container = instantiator.getContainer();
    auto& allocator = instantiator.getAllocator();
    auto& diagnoser = instantiator.getDiagnoser();
    auto& reg_mutex = instantiator.getRegistrationMutex();

    // locking the mutex to check (and maybe register) for generic instantiation
    reg_mutex.lock();

    const auto itr = register_generic_usage(allocator, this, container, generic_args, ((std::vector<void*>&) instantiations));
    if(!itr.second) {
        const auto idx = itr.first;
        // reading the existing instantiation while the registration mutex is still held,
        // because another thread may be appending to `instantiations` right now, which
        // reallocates the vector. An unlocked read would be a use after free (handing out
        // a garbage instantiation pointer into the rest of the compilation)
        const auto existing = instantiations[idx];
        reg_mutex.unlock();
        // during body finalization, wait for the dependency's signature to be finalized
        if(requirement == InstantiationRequirement::SignatureFinalization) {
            instantiator.waitSignatureFinalized(this, idx);
        }
        return existing;
    }

    // A1.22: reject linear type arguments to containers that store T only
    // behind a pointer/reference instead of owning it inline.
    check_generic_container_linear_args(this, generic_args, diagnoser);

    const auto impl = master_impl->shallow_copy(allocator);

    if(itr.first != instantiations.size()) {
#ifdef DEBUG
        CHEM_THROW_RUNTIME("not the index we expected");
#endif
    }

    impl->generic_parent = this;
    impl->generic_instantiation = itr.first;
    // content-derived runtime name (see instantiation_mangle_hash), identical in
    // every module that reaches this instantiation and stable across builds; set
    // before signature finalization so a nested argument can read it
    impl->generic_mangle_hash = instantiation_mangle_hash(master_impl, generic_args);
    instantiations.emplace_back(impl);
    container.put_current_module_instantiation(impl);

    // set status to Building before unlocking
    const auto inst_idx = itr.first;
    {
        std::lock_guard<std::mutex> status_lock(container.getInstantiationStatusMutex());
        instantiation_statuses.push_back({ InstantiationStatus::Registered, std::this_thread::get_id() });
    }

    // Read body_linked under the registration lock: SymResLinkBody snapshots the
    // instantiations and publishes body_linked under the same lock, so this
    // instantiation is either in that snapshot or finalized here.
    const bool finalize_body_now = body_linked;

    // Keep the registration lock through signature finalization so another
    // thread cannot observe a half-built instantiation through the registry
    // (the mutex is recursive, so nested generic instantiations are safe).
    finalize_signature(allocator, impl);
    auto ptr = impl;
    const auto span = std::span<UnionDef*>(&ptr, 1);
    instantiator.FinalizeSignature(this, span);

    // mark signature as finalized and notify waiters
    instantiator.notifySignatureFinalized(this, inst_idx);

    // The instantiation is now fully signature-finalized, so other threads may
    // safely observe it.
    reg_mutex.unlock();


    // body finalization proceeds without the lock
    if(finalize_body_now) {
        finalize_body(allocator, impl);
        instantiator.FinalizeBody(this, span);
    }

    return impl;

}

UnionDef* GenericUnionDecl::instantiate_type(
    GenericInstantiatorAPI& instantiator,
    std::vector<TypeLoc>& types,
    SourceLocation location,
    InstantiationRequirement requirement
) {

    auto& diagnoser = instantiator.getDiagnoser();

    std::vector<TypeLoc> generic_args;

    // initialize the generic args
    const auto success = initialize_generic_args(diagnoser, generic_args, generic_params, types);
    if(!success) {
        return nullptr;
    }

    // check all types have been inferred
    const auto success2 = check_inferred_generic_args(diagnoser, generic_args, generic_params, location);
    if(!success2) {
        return nullptr;
    }

    return register_generic_args(instantiator, generic_args, requirement);

}
