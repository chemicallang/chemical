// Copyright (c) Chemical Language Foundation 2025.

#pragma once

#include <algorithm>
#include <span>
#include <unordered_map>
#include <vector>
#include <mutex>
#include <condition_variable>

#include <cassert>

class BaseType;
class ASTNode;

/**
 * each type inside this span is written for a generic instantiation
 * for example map<int, string> < -- here int, string types will be stored in the span
 */
using InstantiationType = std::span<BaseType*>;

struct RegistryPosition {
    unsigned int fileId;
    unsigned int index;
};

struct DeclInstantiations {
    // the types that caused the instantiation are stored in this
    // types vector
    std::vector<InstantiationType>       types;
    // this is a reference to the instantiations vector stored in generic declaration
    // present in the ast, since every generic declaration owns the vector for instantiations
    // which can contain different pointers we use reference to vec to void*
    std::vector<void*>&                  implData;
    // same length as 'types' and 'implData';
    // each entry tells you which slot in fileIdRegistry[fileId] owns that inst.
    std::vector<RegistryPosition>        registryPositions;
};

struct RegistryEntry {
    void*           key;
    unsigned int    typeIndex;  // index within DeclInstantiations.types
};

/**
 * why is instantiations container required ?
 * well, in IDE, files change, which means AST units pointing to those files
 * become invalid after every edit, instantiations caused by the file changes
 * also become invalid, we need to track every instantiation with the file id
 * to remove them so it doesn't cause freed pointers present in AST and types
 */
class InstantiationsContainer {
private:

    // key → its list of instantiations
    std::unordered_map<void*, DeclInstantiations> instantiations;
    // fileId → vector of "who to delete" records
    std::unordered_map<unsigned int, std::vector<RegistryEntry>> fileIdRegistry;

    // we track current module instantiations
    std::vector<ASTNode*> current_module_instantiations;

    // Instantiations first registered by a declarations-only (types-only)
    // module. That module emits declarations but no bodies/object, so these
    // instantiations must be adopted and emitted by the next emitting module:
    // a later module that references the same concrete specialization reuses
    // the registered record instead of registering it in its own current list.
    std::vector<ASTNode*> pending_module_instantiations;

    // mutex protecting instantiation status changes across all generic decls
    std::mutex inst_status_mutex;

    // single condition variable for all instantiation status waits
    std::condition_variable instantiation_cv;

public:

    /**
     * constructor
     */
    InstantiationsContainer(
            size_t expectedKeys = 1024,
            size_t expectedFiles = 16
    ) {
        instantiations.reserve(expectedKeys);
        fileIdRegistry.reserve(expectedFiles);
    }

    /**
     * Gets all the instantiations for the given key
     */
    std::span<InstantiationType> getInstantiationTypesFor(void* key) {
        auto it = instantiations.find(key);
        if (it == instantiations.end())
            return {};
        return it->second.types;
    }

    /**
     * Register a new instantiation under `key` coming from `fileId`.
     * - `types` is your span of BaseType*
     * - `instVec` is the external vector<void*>& you maintain for implData.
     */
    size_t registerInstantiation(
            void*                        key,
            InstantiationType            types,
            std::vector<void*>&          instVec,
            unsigned int current_file_id
    ) {
        // 1) Grab-or-create our DeclInstantiations
        auto [it, inserted] = instantiations.try_emplace(
                key,
                DeclInstantiations{ {}, instVec, {} }
        );
        auto& decl = it->second;

        // 2) Where in this file's registry will we land?
        auto& registry = fileIdRegistry[current_file_id];
        auto regPos = static_cast<unsigned int>(registry.size());

        // 3) Append new instantiation
        auto instIdx = static_cast<unsigned int>(decl.types.size());
        decl.types          .push_back(types);
        decl.registryPositions.push_back({ current_file_id, regPos });

        // 4) Remember to delete it later
        registry.push_back({ key, instIdx });
        return instIdx;
    }

    /**
     * this will remove instantiations for the given key
     */
    void removeInstantiationsFor(void* key) {
        auto found = instantiations.find(key);
        if (found == instantiations.end()) return;

        auto& decl = found->second;
        // Clean up from registries
        for (auto& pos : decl.registryPositions) {
            auto it = fileIdRegistry.find(pos.fileId);
            if (it == fileIdRegistry.end()) continue;

            auto& registry = it->second;
            if (pos.index < registry.size()) {
                unsigned int lastIdx = static_cast<unsigned int>(registry.size()) - 1;
                if (pos.index != lastIdx) {
                    std::swap(registry[pos.index], registry[lastIdx]);
                    auto& movedRec = registry[pos.index];
                    auto it2 = instantiations.find(movedRec.key);
                    if (it2 != instantiations.end()) {
                        it2->second.registryPositions[movedRec.typeIndex].index = pos.index;
                    }
                }
                registry.pop_back();
            }
        }
        instantiations.erase(found);
    }

    /**
     * Remove all instantiations that were registered from `fileId`.
     * This runs in O(1) per instantiation (no middle‑of‑vector erases).
     */
    void removeInstantiationsFor(unsigned int fileId) {
        auto fit = fileIdRegistry.find(fileId);
        if (fit == fileIdRegistry.end()) return;

        auto& registry = fit->second;
        // Process in reverse so that swap‑and‑pop on registry itself is O(1).
        for (int i = static_cast<int>(registry.size()) - 1; i >= 0; --i) {
            auto rec = registry[i];
            auto  kit = instantiations.find(rec.key);
            if(kit == instantiations.end()) {
                // instantiation doesn't exist, probably because file changed and
                // its declarations were removed instantiations of (using key)
                registry.pop_back();
                continue;
            }
            auto& decl = kit->second;

            unsigned int removeIdx = rec.typeIndex;
            unsigned int lastIdx   = static_cast<unsigned int>(decl.types.size()) - 1;

            if (removeIdx != lastIdx) {
                // 1) swap our vectors’ entries
                std::swap(decl.types[removeIdx],       decl.types[lastIdx]);
                std::swap(decl.implData[removeIdx],    decl.implData[lastIdx]);
                std::swap(decl.registryPositions[removeIdx], decl.registryPositions[lastIdx]);

                // 2) fix up the RegistryEntry that now points to 'lastIdx'
                auto otherPos = decl.registryPositions[removeIdx];
                auto oit = fileIdRegistry.find(otherPos.fileId);
                if (oit != fileIdRegistry.end()) {
                    auto& otherRegistry = oit->second;
                    if (otherPos.index < otherRegistry.size()) {
                        auto& otherRec = otherRegistry[otherPos.index];
                        otherRec.typeIndex = removeIdx;
                    }
                }
            }

            // pop our key’s data
            decl.types.pop_back();
            decl.implData.pop_back();
            decl.registryPositions.pop_back();

            // and pop our registry entry
            registry.pop_back();
        }

        // finally, drop the empty registry vector
        fileIdRegistry.erase(fileId);
    }

    /**
     * track a instantiation created in the current module
     */
    void put_current_module_instantiation(ASTNode* node) {
        current_module_instantiations.emplace_back(node);
    }

    /**
     * get all current module instantiations being tracked
     */
    const std::vector<ASTNode*>& get_current_module_instantiations() {
        return current_module_instantiations;
    }

    /**
     * Order current-module instantiations deterministically. Registration runs
     * under the generic registration mutex in parallel symres tasks, so its
     * push order depends on thread scheduling; emitted C must not.
     */
    template <typename Less>
    void sort_current_module_instantiations(Less&& less) {
        std::stable_sort(current_module_instantiations.begin(),
                         current_module_instantiations.end(),
                         std::forward<Less>(less));
    }

    /**
     * clear current module instantiations
     */
    void clear_current_module_instantiations() {
        current_module_instantiations.clear();
    }

    /**
     * A declarations-only module has no object of its own: move the
     * instantiations it registered into the job's pending list so the next
     * emitting module emits their bodies instead of losing them.
     */
    void suspend_current_module_instantiations() {
        pending_module_instantiations.insert(
            pending_module_instantiations.end(),
            current_module_instantiations.begin(),
            current_module_instantiations.end()
        );
        current_module_instantiations.clear();
    }

    bool has_pending_module_instantiations() const {
        return !pending_module_instantiations.empty();
    }

    /**
     * Transfer the pending instantiations to the current emitting module.
     * Call after its declaration pass (the declarations-only module already
     * declared them on the C path) and before its implementation pass.
     */
    void adopt_pending_module_instantiations() {
        if (pending_module_instantiations.empty()) return;
        current_module_instantiations.insert(
            current_module_instantiations.end(),
            pending_module_instantiations.begin(),
            pending_module_instantiations.end()
        );
        pending_module_instantiations.clear();
    }

    /**
     * get the mutex protecting instantiation statuses
     */
    std::mutex& getInstantiationStatusMutex() {
        return inst_status_mutex;
    }

    /**
     * get the single condition variable for instantiation status waits
     */
    std::condition_variable& getInstantiationCv() {
        return instantiation_cv;
    }

    /**
     * instantiations container can be cleared to be reused
     */
    void clear() {
        instantiations.clear();
        fileIdRegistry.clear();
        current_module_instantiations.clear();
        pending_module_instantiations.clear();
    }

};
