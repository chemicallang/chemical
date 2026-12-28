// Copyright (c) Chemical Language Foundation 2026.

#pragma once

#include "CacheKey.h"
#include "ContentHash.h"

#include <string>
#include <vector>

struct LabModule;
class LocationManager;

namespace chem::cache {

/**
 * Conservative per-module interface analysis (M1b).
 *
 * - own_digest is the canonical token digest of the module's source files.
 *   For modules without compile-time constructs, bodies of plain public
 *   top-level free functions are replaced by a marker so body edits do not
 *   invalidate dependents. Any uncertainty falls back to the full canonical
 *   digest (or raw digest when canonical lexing failed). source_mismatch is
 *   set if the file bytes changed between hashing and analysis; callers must
 *   not publish a module cache entry in that case.
 * - can_materialize_decls is true only for a narrow conservative whitelist:
 *   Chemical source modules with no compile-time/generic/impl/interface/
 *   macro/conditional/global constructs, so declaration-only materialization
 *   (parse + declare + link signature + automatic functions + after-sig) is
 *   sufficient and deterministic.
 */
struct ModuleInterfacePackage {
    Hash256 own_digest{};
    bool can_materialize_decls = false;
    bool source_mismatch = false;
    bool cacheable = false;
};

ModuleInterfacePackage analyzeModuleInterface(
        LabModule* module,
        LocationManager& loc_man,
        const std::vector<ModuleFileInput>& files,
        bool compile_time_risk);

} // namespace chem::cache
