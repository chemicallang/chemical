// Copyright (c) Chemical Language Foundation 2026.

#pragma once

#include "ContentHash.h"
#include "compiler/lab/TargetData.h"

#include <cstdint>
#include <string>
#include <utility>
#include <vector>

namespace chem::cache {

/** Identity of the compiler executable + build flavor/version. */
struct CompilerIdentityInput {
    std::string version;
    std::string flavor;      // tcc/llvm + debug/release + lsp
    std::string build_stamp; // __DATE__ __TIME__
    std::string exe_path;
    uint64_t file_size = 0;
    uint64_t mtime_ns = 0;
    uint64_t ctime_ns = 0;
    uint64_t dev = 0;
    uint64_t ino = 0;
    Hash256 exe_fingerprint{}; // first/last page + size fingerprint (cheap)
};

struct CompilerIdentity {
    bool ok = false;
    Hash256 hash{};
    Hash256 exe_fingerprint{};
    std::string version;
    std::string flavor;
    std::string build_stamp;
    std::string exe_path;
};

CompilerIdentityInput makeCompilerIdentityInput(const std::string& exe_path);
Hash256 computeCompilerIdentityHash(const CompilerIdentityInput& input);
CompilerIdentity computeCompilerIdentity(const std::string& exe_path);

/** Explicit target / job policy fields (never raw struct bytes). */
struct TargetPolicyInput {
    std::string target_triple;
    bool is64Bit = false;
    int32_t job_type = 0;
    int32_t job_mode = 0;
    int32_t out_mode = 0;
    int32_t def_out_mode = 0;
    TargetData target_data{};

    bool debug_info = false;
    bool overflow_checks = false;
    bool minify_c = false;
    bool emit_c = false;
    bool emit_js = false;
    bool web_build = false;
    bool keep_main_mangled = false;
    bool is_testing_env = false;
    bool safety_report = false;
    bool safety_report_json = false;
    bool bce_report = false;
    bool check_report = false;
    bool stop_on_file_error = true;
    bool ignore_errors = false;
    bool verbose = false;
    bool benchmark = false;
    bool benchmark_files = false;
    bool benchmark_modules = false;
    bool use_c = false;
    bool use_tcc = false;
    bool use_mod_obj_format = false;
    bool translate_to_single_file = true;
    bool force_recompile_plugins = false;
    bool verbose_link = false;
    bool debug_ir = false;
    bool def_lto_on = false;
    bool def_assertions_on = false;
    bool def_profile_on = false;
    bool def_static_on = false;
    uint32_t sanitizers = 0;
    int32_t web_side = 0;
    std::string emit_js_dir;
    std::string resources_path;

    // COMPILER_BUILD-only options are still hashed as fields so a mixed
    // cache directory never reuses across compiler flavors.
    bool no_pie = false;
    bool use_lld = false;
    bool wasm_export_all = false;
    bool out_ll_all = false;
    bool out_asm_all = false;
    bool fno_unwind_tables = false;
    bool fno_asynchronous_unwind_tables = false;
    std::vector<std::string> wasm_exports;

    std::vector<std::string> definitions;                    // sorted "name=1"
    std::vector<std::pair<std::string, std::string>> build_args; // sorted
    std::vector<std::string> link_libs;                      // sorted
    std::vector<std::string> lib_search_paths;               // sorted
    std::vector<std::string> ship_files;                     // sorted
    std::vector<std::pair<std::string, std::string>> env_toggles; // sorted
};

Hash256 computeTargetPolicyHash(const TargetPolicyInput& input);

/** Sorted semantic environment toggles (CHEM_*, MIR_*, CHX_*, FILE_ORDER_SEED, ...). */
std::vector<std::pair<std::string, std::string>> collectEnvironmentToggles();

struct ModuleFileInput {
    std::string path;
    uint64_t size = 0;
    Hash256 raw_hash{};
    bool canonical_ok = false;
    Hash256 canonical_hash{};
};

struct ModuleEdgeInput {
    std::string target_id;
    std::string alias;
    std::vector<std::string> symbols; // "a.b:alias", sorted
};

struct ModuleKeyInput {
    std::string id; // scope:name:type:module_paths
    int32_t type = 0;
    int32_t package_kind = 0;
    bool types_only = false;
    bool is_remote = false;
    std::string stack_protector;
    int32_t optimization_level = 0;
    int32_t host = 0;
    int32_t no_panic = 0;
    int32_t no_alloc = 0;
    int32_t no_unsafe = 0;
    int32_t no_blocking = 0;
    int32_t pure = 0;
    uint32_t capabilities = 0;
    bool capabilities_declared = false;
    std::vector<std::string> headers;
    std::vector<std::string> include_dirs;
    std::vector<std::string> paths;
    std::vector<std::string> indexers;
    std::vector<std::string> compiler_interfaces;
    std::vector<ModuleFileInput> files;       // sorted by path
    std::vector<ModuleEdgeInput> edges;       // sorted by target_id
};

Hash256 computeBuildScriptContentHash(
        const std::vector<std::pair<std::string, Hash256>>& files);
Hash256 computeModuleKeyHash(const ModuleKeyInput& module,
                             const Hash256& compiler_id,
                             const Hash256& target_policy,
                             const Hash256& build_script_hash);

/** Merkle digest of a module's full content plus its dependencies' full content. */
Hash256 computeModuleContentMerkle(
        const Hash256& module_fingerprint,
        const std::vector<std::pair<std::string, Hash256>>& dep_content_merkls);

/** Interface digest: own interface + dependency interfaces; risky modules
 *  also fold in dependency full content (compile-time evaluation safety). */
Hash256 computeModuleInterfaceHash(
        const Hash256& own_interface_digest,
        bool compile_time_risk,
        const std::vector<std::pair<std::string, Hash256>>& dep_interfaces,
        const std::vector<std::pair<std::string, Hash256>>& dep_content_merkls);

/**
 * Per-module check cache key. Includes the module's full content/metadata/
 * edges fingerprint (domain module-check-v1) plus its dependency interface
 * Merkle map, so body edits invalidate only this module (when its interface
 * is unchanged) and interface edits invalidate dependents.
 */
Hash256 computeModuleCheckKey(
        const ModuleKeyInput& module,
        const std::vector<std::pair<std::string, Hash256>>& dep_interfaces,
        bool compile_time_risk,
        const std::vector<std::pair<std::string, Hash256>>& dep_content_merkls,
        const Hash256& compiler_id,
        const Hash256& target_policy,
        const Hash256& build_script_hash);

Hash256 computeJobKeyHash(const std::vector<ModuleKeyInput>& modules);

struct JobKeyInput {
    Hash256 compiler_id{};
    Hash256 target_policy{};
    Hash256 build_script_hash{};
    std::vector<std::string> module_order; // flattened topological order
    std::vector<ModuleKeyInput> modules;   // any order; sorted internally
    std::vector<std::string> remote_import_descriptions; // sorted
    std::vector<std::pair<std::string, std::string>> build_args; // sorted
    std::vector<std::string> definitions; // sorted
    std::string job_name;
    int32_t job_type = 0;
    int32_t module_count = 0;
};

Hash256 computeJobKey(const JobKeyInput& input);

/** Build.lab / build-script object cache key (identity + script content). */
Hash256 computeBuildLabKey(const Hash256& compiler_id,
                           const Hash256& target_policy,
                           const Hash256& script_content_hash,
                           const std::string& root_script_path);

} // namespace chem::cache
