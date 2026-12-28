// Copyright (c) Chemical Language Foundation 2025.

#include "GenericTypeDecl.h"
#include "ast/structures/GenericTypeParameter.h"
#include "ast/utils/GenericUtils.h"
#include "compiler/ASTDiagnoser.h"
#include "std/except.h"

void GenericTypeDecl::finalize_signature(ASTAllocator& allocator, TypealiasStatement* inst) {
    inst->actual_type = inst->actual_type.copy(allocator);
}

TypealiasStatement* GenericTypeDecl::copy_master(ASTAllocator& allocator) {
    // create a shallow copy
    const auto impl = master_impl->shallow_copy(allocator);
    impl->generic_parent = this;
    return impl;
}

TypealiasStatement* GenericTypeDecl::register_generic_args(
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

    const auto impl = master_impl->shallow_copy(allocator);

    if(itr.first != instantiations.size()) {
#ifdef DEBUG
        CHEM_THROW_RUNTIME("not the index we expected");
#endif
    }

    impl->generic_parent = this;
    impl->generic_instantiation = itr.first;
    instantiations.emplace_back(impl);
    container.put_current_module_instantiation(impl);

    // set status to Building before unlocking
    const auto inst_idx = itr.first;
    {
        std::lock_guard<std::mutex> status_lock(container.getInstantiationStatusMutex());
        instantiation_statuses.push_back({ InstantiationStatus::Registered, std::this_thread::get_id() });
    }

    // Keep the registration lock through signature finalization so another
    // thread cannot observe a half-built instantiation through the registry
    // (the mutex is recursive, so nested generic instantiations are safe).
    finalize_signature(allocator, impl);
    auto ptr = impl;
    const auto span = std::span<TypealiasStatement*>(&ptr, 1);
    instantiator.FinalizeSignature(this, span);

    // mark signature as finalized and notify waiters
    instantiator.notifySignatureFinalized(this, inst_idx);

    // The instantiation is now fully signature-finalized, so other threads may
    // safely observe it.
    reg_mutex.unlock();

    return impl;

}

TypealiasStatement* GenericTypeDecl::instantiate_type(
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