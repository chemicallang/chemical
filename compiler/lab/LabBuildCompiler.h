// Copyright (c) Chemical Language Foundation 2025.

#pragma once

#include <string>
#include <mutex>
#include <condition_variable>
#include <unordered_set>
#include <map>
#include <functional>
#include "LabBuildCompilerOptions.h"
#include "LabJob.h"
#include "ctpl.h"
#include "compiler/cbi/model/CompilerBinder.h"
#include "core/source/LocationManager.h"
#include "preprocess/ImportPathHandler.h"
#include "compiler/mangler/NameMangler.h"
#include "compiler/symres/CoreNodes.h"
#include "compiler/symres/ImplementationsIndex.h"
#include "compiler/lab/ModuleStorage.h"
#include "compiler/processor/ModuleDependencyRecord.h"
#include "ast/base/TypeBuilder.h"
#include "compiler/frontend/AnnotationController.h"
#include "compiler/cache/ContentHash.h"
#include "compiler/cache/CacheKey.h"

class ASTAllocator;

class LabBuildContext;

class CTranslator;

struct GlobalContainer;

struct CmdOptions;

class CTranslationContext;
class ASTProcessor;

class TypeBuilder;

#ifdef COMPILER_BUILD
class Codegen;
#endif

/** Which program shape the JavaScript backend is emitting. */
enum class JsJobKind {
    /** A program: `main` is the root and an `index.mjs` entry is written. */
    Executable,
    /** A library: the job's public functions are the roots and no entry is written. */
    Library,
};

/**
 * Handles everything from building a .lab file or a .mod file.
 * Doing the jobs required by the user and building modules and linking
 * them together into executables or libraries
 */
class LabBuildCompiler
{
public:

    /**
    * all the executables created during the build process
    */
    std::vector<std::unique_ptr<LabJob>> executables;

    /**
     * the annotation controller handles annotations
     */
    AnnotationController controller;

    /**
     * a single mangler to rule them all
     */
    NameMangler mangler;

    /**
     * the path handler is used to resolve paths, store aliases during compilation
     */
    ImportPathHandler path_handler;

    /**
     * allows us to index and storage module pointers that can be retrieved really
     * fast
     */
    ModuleStorage mod_storage;

    /**
     * compiler binder is used to bind compiler functions with user source code
     */
    CompilerBinder& binder;

    /**
     * the location manager is used to track locations inside all the files
     * processed by this compiler
     */
    LocationManager& loc_man;

    /**
     * the core module provides declarations to help stuff like operator overloading...
     */
    CoreNodes coreNodes;

    /**
     * all 'impl' blocks are indexes in this class, so we can retrieve when user
     * uses operator overloading for example.
     */
    ImplementationsIndex implsIndex;

    /**
     * lab build compiler options
     */
    LabBuildCompilerOptions* options;

    /**
     * creating a thread pool for all our jobs in the lab build
     * Initialize thread pool with the number of available hardware threads
     */
    ctpl::thread_pool pool;

    /**
     * the global container contains namespaces like std and compiler
     */
    GlobalContainer* container = nullptr;

    /**
     * mutex to protect access to mod_storage
     */
    std::mutex mod_storage_mutex;

    /**
     * used to synchronize downloads to the same target directory
     */
    std::mutex download_mutex;
    std::unordered_set<std::string> downloading_dirs;
    std::condition_variable download_cv;

    /**
     * the current job being compiled
     */
    LabJob* current_job = nullptr;

    /**
     * used to resolve remote imports conflicts manually, via command line
     */
    std::unordered_map<std::string, std::string> resolved_remote_imports;

    /**
     * the global allocator is used for things allocated for multiple jobs
     * like inside type builder to allocate types once
     */
    ASTAllocator global_allocator;

    /**
     * the type cache is initialized once for executing multiple jobs
     */
    TypeBuilder type_builder;

    /**
     * job level allocator
     */
    ASTAllocator* job_allocator = nullptr;
    /**
     * module level allocator
     */
    ASTAllocator* mod_allocator = nullptr;
    /**
     * file level allocator
     */
    ASTAllocator* file_allocator = nullptr;

    /**
     * constructor
     */
    LabBuildCompiler(
        LocationManager& loc_man,
        CompilerBinder& binder,
        LabBuildCompilerOptions* options
    );

    /**
     * constructor
     */
    LabBuildCompiler(
            LocationManager& loc_man,
            CompilerBinder& binder,
            LabBuildCompilerOptions* options,
            int nThreads
    );

    /**
     * sets the following allocators
     */
    inline void set_allocators(
            ASTAllocator* const jobAllocator,
            ASTAllocator* const modAllocator,
            ASTAllocator* const fileAllocator
    ) {
        job_allocator = jobAllocator;
        mod_allocator = modAllocator;
        file_allocator = fileAllocator;
    }

    /**
     * the given module is processed
     */
    int process_module_tcc(
        LabModule* mod,
        ASTProcessor& processor,
        CTranslationContext& c_visitor,
        LabJob* job,
        const std::string_view& build_dir,
        bool single_file,
        bool use_clang,
        bool emit_c
    );

    /**
     * the given module is processed
     */
    int process_module_tcc_bm(
        LabModule* mod,
        ASTProcessor& processor,
        CTranslationContext& c_visitor,
        LabJob* job,
        const std::string_view& build_dir,
        bool single_file,
        bool use_clang,
        bool emit_c
    );

#ifdef COMPILER_BUILD

    /**
     * the given module is processed
     */
    int process_module_gen(
            LabModule* mod,
            ASTProcessor& processor,
            Codegen& gen,
            CTranslator& cTranslator,
            LabJob* job,
            const std::string_view& build_dir,
            bool print_start_line = true
    );

    /**
     * the given module is processed
     */
    int process_module_gen_bm(
            LabModule* mod,
            ASTProcessor& processor,
            Codegen& gen,
            CTranslator& cTranslator,
            LabJob* job,
            const std::string_view& build_dir
    );

#endif

    /**
     * this is called by our own compiler to link tiny cc object files to
     * run them using jit
     */
    static int tcc_run_invocation(
        char* exe_path,
        std::vector<std::string_view>& obj_files,
        OutputMode mode,
        int argc,
        char** argv
    );

    /**
     * launches a compiler instance to link and run the program in memory (jit)
     * using tcc without emitting an executable
     */
    int launch_tcc_jit_exe(LabJob* job, std::vector<LabModule*>& dependencies);

    /**
     * cbi job
     */
    int link_cbi_job(LabJob* job, std::vector<LabModule*>& dependencies);

    /**
     * use tcc to process the job
     */
    int process_job_tcc(LabJob* job);

#ifdef COMPILER_BUILD

    /**
     * process the job using gen
     */
    int process_job_gen(LabJob* job);

#endif

    static inline bool is_tcc_job(LabJobType type) {
        switch(type) {
        case LabJobType::CBI:
        case LabJobType::ToCTranslation:
        case LabJobType::JITExecutable:
            return true;
        default:
            return false;
        }
    }

    /**
     * should use tcc for this job type
     */
    inline bool use_c(LabJobType type) {
        return options->use_c || is_tcc_job(type);
    }

    /**
     * should use tcc for the job
     */
    inline bool use_c(LabJob* job) {
        return use_c(job->type);
    }


    /**
     * should use tcc for this job type
     */
    inline bool use_tcc(LabJobType type) {
        return options->use_tcc || is_tcc_job(type);
    }

    /**
     * should use tcc for the job
     */
    inline bool use_tcc(LabJob* job) {
        return use_tcc(job->type);
    }

    /**
     * should use clang for compilation and linking the objects
     */
    inline bool use_embedded_clang(LabJob* job) {
#ifdef COMPILER_BUILD
        // job requires jit or tiny cc
        if (is_tcc_job(job->type)) return false;
        // user forced using tiny cc
        if (options->use_tcc) return false;
        return true;
#else
        // clang is not available, must use tcc
        return false;
#endif
    }

    /**
     * processes modules, generates code, or all modules required for linking but doesn't link
     * it also calls appropriate method process job tcc or process job gen
     */
    int process_modules(LabJob* job) {
        // A module declaring a non-native host (e.g. "js") is included for its
        // declarations/types only on a job whose backend cannot implement it.
        // This is per job and independent of whether an indexer is registered.
        mark_declaration_only_modules(job);
#ifdef COMPILER_BUILD
        return use_c(job) ? (
            process_job_tcc(job)
        ) : (
            process_job_gen(job)
        );
#else
        return process_job_tcc(job);
#endif
    }

    /**
     * flags every dependency module whose `host` this job's backend cannot
     * implement as `types_only` (see LabModule::types_only). A host "js" module
     * has no C/LLVM implementation; the job still needs its types and
     * signatures for parsing, symbol resolution and type checking. The host
     * spelling is generic — no module name is special-cased here.
     */
    void mark_declaration_only_modules(LabJob* job);

    /**
     * does executable job (generates executable)
     */
    int do_executable_job(LabJob* job);

    /**
     * does library job (generates shared object or dll)
     */
    int do_library_job(LabJob* job);

    /**
     * does job to translate c to chemical
     */
    int do_to_chemical_job(LabJob* job);

    /**
     * does an interpretation job (parse, symres, typecheck, then interpret main())
     */
    int do_interpretation_job(LabJob* job);

    /**
     * does a JS backend job: parse, symres, typecheck, lower to MIR, then emit
     * one ES module per Chemical module into `options->emit_js_dir`.
     *
     * `Library` mode roots reachability at the job's public functions instead
     * of `main`, emits no `index.mjs`, and copies `ship_files` into the output
     * directory (a JS library is a directory of ES modules, not a `.so`).
     */
    int do_js_job(LabJob* job, JsJobKind kind = JsJobKind::Executable);

    /**
     * will perform the job returning result
     */
    int do_job(LabJob* job);

    /**
     * allocators will be set, memory will be allocated to call the given lambda
     */
    int do_allocating(void* data, int(*do_jobs)(LabBuildCompiler*, void*));

    /**
     * this function just takes a std::function and calls it setting the allocators
     */
    int do_allocating(const std::function<int()>& fn);

    /**
     * will perform the job, using appropriate allocators on stack
     */
    int do_job_allocating(LabJob* job);

    /**
     * we create a module for the following dependency, by importing and building
     * it's build.lab or chemical.mod file
     */
    LabModule* create_module_for_dependency(
            LabBuildContext& context,
            ModuleDependencyRecord& dependency,
            LabJob* job
    );

    /**
     * this translates a chemical.mod file into a build.lab file
     */
    static int translate_mod_file_to_lab(
        const chem::string_view& modFilePath,
        const chem::string_view& outputPath
    );

    /**
     * a chemical.mod file can be imported using this method into a LabModule*, the dependencies will include
     * all the modules this module depends on (the mod file states this, it recursively parses those modules)
     */
    LabModule* build_module_from_mod_file(
            LabBuildContext& context,
            const std::string_view& modFilePath,
            LabJob* job
    );

    /**
     * adds a remote import to the job, handles early parsing and conflict resolution
     * @returns true if added successfully, false on parsing or conflict error
     */
    bool add_remote_import(LabJob* job, RemoteImport& import, ConflictResolutionStrategy strategy = ConflictResolutionStrategy::Default);

    /**
     * parses the 'from' field of a remote import
     */
    static bool parse_remote_import_from(RemoteImport& import, ASTAllocator& allocator);

    /**
     * compares two remote versions
     * @returns -1 if v1 < v2, 0 if v1 == v2, 1 if v1 > v2, -2 if incomparable
     */
    static int compare_remote_versions(const chem::string_view& v1, const chem::string_view& v2);

    /**
     * processes remote imports for the job
     */
    int process_remote_imports(LabBuildContext& context, LabJob* job);

    /**
     * resolves a conflict between two remote imports
     */
    int resolve_remote_import_conflict(ConflictResolutionStrategy strategy, RemoteImport& existing, RemoteImport& current, bool& keep_existing);

    /**
     * will build the lab file and return the callable tcc state
     * however using the given resources
     */
    TCCState* built_lab_file(
            LabBuildContext& context,
            const std::string_view& path,
            ASTProcessor& processor,
            CTranslationContext& c_visitor,
            bool mod_file_source,
            LabJob* job
    );

    /**
     * create a module out of mod file
     */
    LabModule* built_mod_file(LabBuildContext& context, const std::string_view& path, LabJob* job);

    /**
     * create a module out of a build.lab file
     */
    TCCState* built_lab_file(
            LabBuildContext& context,
            const std::string_view& path,
            bool mod_file_source
    );

    /**
     * will build the lab file
     */
    int build_lab_file_no_alloc(
        LabBuildContext& context,
        const std::string_view& path,
        const std::string_view& outputPath,
        LabJob*& out_run_job
    );

    /**
     * will build the lab file
     */
    inline int build_lab_file(LabBuildContext& context, const std::string_view& path, const std::string_view& outputPath) {
        return do_allocating([&]() -> int {
            // we ignore the returned job
            LabJob* out_run_job;
            return build_lab_file_no_alloc(context, path, outputPath, out_run_job);
        });
    }

    /**
     * build the chemical.mod or build.lab file at path, with the given job
     * assuming the build.lab and chemical.mod will return a module pointer
     * this function doesn't create allocators
     */
    int build_module_build_file_no_alloc(
            LabBuildContext& context,
            const std::string_view& path,
            LabJob* final_job,
            bool mod_file_source,
            bool promote_to_app = false
    );

    /**
     * `--web`: run the build script twice over the same application — once for
     * the client side (shared + client modules, JS back end, bundle in
     * `<build>/web-client/assets`) and once for the server side (shared + server
     * modules, native executable). Each side has its own build directory, so the
     * two passes share no object files or caches.
     */
    int build_web_module_no_alloc(
            LabBuildContext& context,
            const std::string_view& path,
            LabJob* final_job,
            bool promote_to_app
    );

    /**
     * build the chemical.mod or build.lab file at path, with the given job
     * assuming the build.lab and chemical.mod will return a module pointer
     * this function creates allocators
     */
    inline int build_module_build_file(
            LabBuildContext& context,
            const std::string_view& path,
            LabJob* final_job,
            bool mod_file_source,
            bool promote_to_app = false
    ) {
        return do_allocating([&]() -> int {
            return build_module_build_file_no_alloc(context, path, final_job, mod_file_source, promote_to_app);
        });
    }

    /**
     * a module level build.lab file returns a module pointer
     * processing for building it in a job is different
     */
    inline int build_module_lab_file(LabBuildContext& context, const std::string_view& path, LabJob* final_job, bool promote_to_app = false) {
        return build_module_build_file(context, path, final_job, false, promote_to_app);
    }

    /**
     * build the mod file given at path, into an executable at outputPath
     */
    inline int build_mod_file(LabBuildContext& context, const std::string_view& path, LabJob* final_job, bool promote_to_app = false) {
        return build_module_build_file(context, path, final_job, true, promote_to_app);
    }

    /**
     * run invocation point, dispatches to local, remote or transformer run
     */
    static int run_invocation(
        LabBuildCompilerOptions& options,
        const std::string& exe_path,
        const std::string& target,
        const std::vector<std::string_view>& args,
        OutputMode mode
    );

    /**
     * the destructor
     */
    ~LabBuildCompiler();

private:

    /**
     * a job is required to put incoming remote imports, the target module
     * would probably at the first number in the job's dependencies
     */
    int local_or_remote_project_to_module(
        LabJob* job,
        const std::string& target,
        const std::string& cache_dir,
        LabBuildContext& context
    );

    /**
     * runs a local project (.lab or .mod)
     * the target is the file (.lab or .mod)
     */
    int run_local_project(
            const std::string& target,
            chem::string outputPath,
            const std::vector<std::string_view>& args,
            LabBuildContext& context
    );

    /**
     * it runs the job
     */
    int run_job(LabJob& final_job, const std::vector<std::string_view>& args, LabBuildContext& context);

    /**
     * run a native module, like docgen
     */
    int run_native_module(const std::string& target, const std::vector<std::string_view>& args, LabBuildContext& context);

    /**
     * runs a remote module
     */
    int run_remote_module(const std::string& target, const std::vector<std::string_view>& args, LabBuildContext& context);

    /**
     * runs a transformer
     */
    int run_transformer(const std::string& transformer, const std::string& target, const std::vector<std::string_view>& args, LabBuildContext& context);

    /**
     * gets the centralized cache directory for chemical commands
     */
    static std::string get_commands_cache_dir();

    // ---- A1.15 content-addressed incremental cache helpers ----

    /**
     * Raw content hashes of every build-script file (.mod / build.lab and
     * imported build scripts) consumed while constructing the current job
     * graph. Cleared at each root build-file invocation, included in the
     * whole-job check key and in the build.lab.o object cache key.
     */
    std::map<std::string, chem::cache::Hash256> build_script_hashes_;

    void clearBuildScriptHashes();
    void recordBuildScriptFile(const std::string& path);

    bool compiler_identity_valid_ = false;
    chem::cache::CompilerIdentity compiler_identity_;
    std::map<std::string, std::string> incremental_build_args_;

public:
    const chem::cache::CompilerIdentity& incrementalCompilerIdentity();
    const std::map<std::string, chem::cache::Hash256>& incrementalBuildScriptHashes() const {
        return build_script_hashes_;
    }
    const std::map<std::string, std::string>& incrementalBuildArgs() const {
        return incremental_build_args_;
    }
    void setIncrementalBuildArgs(const std::unordered_map<std::string, std::string>& args) {
        incremental_build_args_.clear();
        for (const auto& kv : args) incremental_build_args_[kv.first] = kv.second;
    }

    // M1b per-module cache hook (set only while the TCC --check job-miss
    // walk is active; null on every other compilation path).
    struct IncrementalModuleCheckContext {
        bool active = false;
        std::function<void(LabModule*, ASTProcessor&)> on_checked;
    };
    IncrementalModuleCheckContext* incremental_module_context_ = nullptr;

};
