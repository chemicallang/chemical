// Copyright (c) Chemical Language Foundation 2025.

#pragma once

#include <utility>
#include <string>

#include "ast/structures/Scope.h"
#include "ASTProcessorOptions.h"
#include "ASTDiag.h"
#include <future>
#include "compiler/cbi/model/CompilerBinder.h"
#include "compiler/lab/LabModule.h"
#include "compiler/lab/LabBuildContext.h"
#include "utils/Benchmark.h"
#include "ast/base/ASTUnit.h"
#include "ast/base/ASTAllocator.h"
#include "compiler/cbi/bindings/CBI.h"
#include "core/diag/Diagnostic.h"
#include "core/source/LocationManager.h"
#include "compiler/symres/SymbolRange.h"
#include "compiler/processor/ASTFileResult.h"
#include "compiler/processor/ModuleDependencyRecord.h"
#include "compiler/processor/ModuleFileData.h"
#include "stream/InputSource.h"
#include "stream/FileInputSource.h"
#include "compiler/mir/MIREmissionRegistry.h"
#include <span>
#include <atomic>
#include <mutex>
#include <functional>

namespace mir {
struct MIRModule;
class MIRTypeBuilder;
struct MIRInterpProgram;
class MIREmissionRegistry;
}

#include "symres/LinkSignatureAPI.h"
#include "symres/SymResLinkBodyAPI.h"

class Parser;

class SymbolResolver;

class CTranslationContext;

class ImportPathHandler;

class TypeBuilder;

class InstantiationsContainer;

#ifdef COMPILER_BUILD

class CTranslator;

#endif

namespace ctpl {
    class thread_pool;
}

class AnnotationController;

struct ConcurrentParsingState {
    std::atomic<int> outstanding;
    std::promise<void> all_done_promise;
    std::atomic_bool has_errors;
    std::atomic_bool promise_fulfilled;
    void pushed_task() {
        outstanding.fetch_add(1, std::memory_order_relaxed);
    }
    void done_task() {
        // decrement outstanding and possibly set promise
        if (outstanding.fetch_sub(1, std::memory_order_acq_rel) == 1) {
            // set_value may only be called once, a second call throws
            if(!promise_fulfilled.exchange(true, std::memory_order_acq_rel)) {
                all_done_promise.set_value();
            }
        }
    }
    void set_has_errors() {
        has_errors.store(true, std::memory_order_relaxed);
    }
    bool get_has_errors() {
        return has_errors.load(std::memory_order_relaxed);
    }
    /**
     * waits for every pushed task to finish
     * NOTE : the thread that pushes tasks must count itself as a task ( pushed_task before
     * pushing, done_task after it pushed everything ). Without that, the counter drops to
     * zero while the pushing thread is still pushing - because tasks do run concurrently -
     * which fulfils the promise early and makes this wait return with tasks still running.
     * Those tasks would then keep using this state after its owner has left the scope, and
     * since the stack slot gets reused, they end up writing into unrelated locals.
     */
    void wait() {
        if(outstanding.load(std::memory_order_acquire) == 0) {
            return;
        }
        all_done_promise.get_future().wait();
    }
};

/**
 * this will be called ASTProcessor
 */
class ASTProcessor {
public:

    /**
     * annotation controller
     */
    AnnotationController& controller;

    /**
     * the location manager
     */
    LocationManager& loc_man;

    /**
     * processor options
     */
    ASTProcessorOptions* options;

    /**
     * import path handler, handles paths, '@' symbols in paths, determining their absolute paths
     */
    ImportPathHandler& path_handler;

    /**
     * module storage allows us to check which modules are present in compilation
     * so we can resolve import statements
     */
    ModuleStorage& mod_storage;

    /**
     * instantiations container
     */
    InstantiationsContainer& container;

    /**
     * import mutex is used to synchronize launching of multiple files
     */
    std::mutex import_mutex;

    /**
     * logs and results are printed using this mutex
     */
    std::mutex print_mutex;

    /** Parse/lex diagnostics buffered from parallel import tasks, flushed in
     *  deterministic path order once the batch is joined. */
    struct DeferredFilePrint {
        ASTFileResult* result = nullptr;
        std::string abs_path;
        bool benchmark = false;
    };
    std::vector<DeferredFilePrint> deferred_file_prints;

    /**
     * cache is where files parsed are stored, before parsing the
     * file we search for it in this cache
     */
    std::unordered_map<unsigned int, std::unique_ptr<ASTFileResult>> cache;

    /**
     * the compiler binder that will be used
     */
    CompilerBinder& binder;

    /**
     * the type builder allows to cache types
     */
    TypeBuilder& type_builder;

    /**
     * the symbol resolver that will resolve all the symbols
     */
    SymbolResolver* resolver;

    /**
     * Job (executable or dll) level allocator
     */
    ASTAllocator& job_allocator;

    /**
     * Module level allocator
     */
    ASTAllocator& mod_allocator;

    /**
     * File level allocator
     */
    ASTAllocator& file_allocator;

    /**
     * check if the result has empty diagnostics
     */
    static bool empty_diags(ASTFileResult& result);

    /**
     * print results for the given result
     */
    static void print_results(ASTFileResult& result, const chem::string_view& abs_path, bool benchmark);

    /**
     * constructor
     */
    ASTProcessor(
            ImportPathHandler& pathHandler,
            ASTProcessorOptions* options,
            ModuleStorage& mod_storage,
            AnnotationController& controller,
            LocationManager& loc_man,
            SymbolResolver* resolver,
            CompilerBinder& binder,
            TypeBuilder& typeBuilder,
            InstantiationsContainer& container,
            ASTAllocator& job_allocator,
            ASTAllocator& mod_allocator,
            ASTAllocator& file_allocator
    ) : loc_man(loc_man), options(options), resolver(resolver), path_handler(pathHandler), binder(binder), type_builder(typeBuilder),
        job_allocator(job_allocator), mod_allocator(mod_allocator), mod_storage(mod_storage), file_allocator(file_allocator),
        container(container), controller(controller)
    {

    }

    /**
     * make a file input source for given path and report error into the given result
     */
    static std::optional<FileInputSource> make_file_input_source(const char* abs_path, ASTFileResult& result);

    /**
     * prints the result to console
     */
    virtual void print_file_results(ASTFileResult& result, const chem::string_view& abs_path, bool benchmark);

    /** Print buffered parse/lex diagnostics in deterministic (path-sorted) order. */
    void flush_file_results();

    /**
     * this imports the given files in parallel using the given thread pool
     * this doesn't handle any import statements present inside the files
     * @return true if succeeding importing all files with continue_processing, false otherwise
     */
    bool import_chemical_files_direct(
            ctpl::thread_pool& pool,
            std::vector<ASTFileMetaData>& files
    );

    /**
     * imports given files in parallel and also retains tokens/comments if keep_comments is true
     */
    bool import_chemical_files_direct_with_tokens(
            ctpl::thread_pool& pool,
            std::vector<ASTFileMetaData>& files,
            std::unordered_map<unsigned int, std::vector<Token>>& token_map,
            bool keep_comments = false
    );

    /**
     * this imports the given files in parallel using the given thread pool
     * this also imports any files for which import statements are present in the given
     * files, it recursively handles import statements
     */
    void import_chemical_files_recursive(
            ctpl::thread_pool& pool,
            ConcurrentParsingState& state,
            std::vector<ASTFileMetaData>& files,
            bool use_job_allocator,
            bool in_task = false
    );

    /**
     * same as import_chemical_file, but it is also capable of returning tokens
     */
    bool import_chemical_file_with_tokens(
            ASTFileResult& result,
            unsigned int fileId,
            const std::string_view& abs_path,
            InputSource* inp_source,
            bool use_job_allocator,
            std::vector<Token>* out_tokens,
            bool keep_comments = false
    );

    /**
     * import chemical file with absolute path to it
     * @return true if success importing file, false otherwise
     */
    bool import_chemical_file_with_tokens(
            ASTFileResult& result,
            unsigned int fileId,
            const std::string_view& absolute_path,
            bool use_job_allocator,
            std::vector<Token>* out_tokens,
            bool keep_comments = false
    ) {
        auto inp_source = make_file_input_source(absolute_path.data(), result);
        if(inp_source.has_value()) {
            return import_chemical_file_with_tokens(result, fileId, absolute_path, &inp_source.value(), use_job_allocator, out_tokens, keep_comments);
        } else {
            return false;
        }
    }

    /**
     * determine the direct files in the module, for example if this is a directory module
     * we traverse the whole directory and it's nested folders to determine direct files
     * this doesn't take into account import statements that import files that aren't present
     * inside the module
     */
     static void determine_module_files(
             ImportPathHandler& handler,
             LocationManager& locMan,
             LabModule* module
     );

    /**
     * helper method to determine the direct files in the module
     */
    inline void determine_module_files(LabModule* module) {
        determine_module_files(path_handler, loc_man, module);
    }

    /**
     * imports files in a module, this just lexes and parses the file, no symbol resolution
     * the given 'files' are lexed and parsed into units which are put into 'out_files'
     */
    bool import_module_files_direct(
            ctpl::thread_pool& pool,
            std::vector<ASTFileMetaData>& files,
            LabModule* module
    );

    /**
     * figures out direct imports of the given file (fileData), the fileNodes are the nodes
     * that are contained inside the file
     * returns true on success
     */
    bool figure_out_direct_imports(
            ASTFileMetaData& fileData,
            std::vector<ASTNode*>& fileNodes,
            std::vector<ASTFileMetaData>& outImports
    );

    /**
     * imports the given mod file at path @param modFile into the @param result
     * this translates the mod file into a build.lab before importing it
     */
    bool import_mod_file_as_lab(
            ASTFileMetaData& meta,
            ASTFileResult& result,
            bool use_job_allocator,
            InputSource* inp_source
    );

    /**
     * imports the given mod file at path @param modFile into the @param result
     * this translates the mod file into a build.lab before importing it
     */
    bool import_mod_file_as_lab(
            ASTFileMetaData& meta,
            ASTFileResult& result,
            bool use_job_allocator
    ) {
        auto inp_source = make_file_input_source(meta.abs_path.data(), result);
        if(inp_source.has_value()) {
            return import_mod_file_as_lab(meta, result, use_job_allocator, &inp_source.value());
        } else {
            return false;
        }
    }

    /**
     * import a single file and all it's imports (in parallel) using the given thread pool
     * @return true if success importing this file and it's imports, false otherwise
     */
    bool import_chemical_file_recursive(
            ASTFileResult& result,
            ctpl::thread_pool& pool,
            ConcurrentParsingState& state,
            ASTFileMetaData& fileData,
            bool use_job_allocator,
            bool in_task = false
    );

    /**
     * parse a chemical file fast
     */
    static bool parse_chemical_file(
            ASTFileResult& result,
            unsigned int fileId,
            const std::string_view& abs_path,
            InputSource* source,
            LocationManager& loc_man,
            AnnotationController& controller,
            CompilerBinder& binder,
            TypeBuilder& typeBuilder,
            ASTAllocator& file_allocator,
            ASTAllocator& mod_allocator,
            ASTAllocator& job_allocator,
            bool use_job_allocator,
            bool is64Bit,
            bool benchmark = false,
            bool deny_legacy_lifetimes = false
    );

    /**
     * import chemical file with absolute path to it
     * @return true if success importing file, false otherwise
     */
    bool import_chemical_file(
            ASTFileResult& result,
            unsigned int fileId,
            const std::string_view& absolute_path,
            InputSource* source,
            bool use_job_allocator
    );

    /**
     * import chemical file with absolute path to it
     * @return true if success importing file, false otherwise
     */
    bool import_chemical_file(
            ASTFileResult& result,
            unsigned int fileId,
            const std::string_view& absolute_path,
            bool use_job_allocator
    ) {
        auto inp_source = make_file_input_source(absolute_path.data(), result);
        if(inp_source.has_value()) {
            return import_chemical_file(result, fileId, absolute_path, &inp_source.value(), use_job_allocator);
        } else {
            return false;
        }
    }

    /**
     * import chemical file with absolute path to it
     * @return true if success importing file, false otherwise
     */
    static bool import_chemical_mod_file(
            ASTAllocator& fileAllocator,
            ASTAllocator& modAllocator,
            LocationManager& loc_man,
            ModuleFileData& data,
            unsigned int fileId,
            const std::string_view& absolute_path
    );

    /**
     * import chemical file with absolute path to it
     * @return true if success importing file, false otherwise
     */
    static bool import_chemical_mod_file(
            ASTAllocator& fileAllocator,
            ASTAllocator& modAllocator,
            LocationManager& loc_man,
            ModuleFileData& data,
            unsigned int fileId,
            const std::string_view& abs_path,
            InputSource* inp_source
    );

    /**
     * it declares all the symbols inside the file and returns a scope index for the file
     */
    SymbolRange sym_res_tld_declare_file(
            Scope& scope,
            unsigned int fileId,
            const std::string& abs_path
    );

    /**
     * links the signature of the file
     */
    SymResSignatureResult sym_res_link_sig_file(
        Scope& scope,
        unsigned int fileId,
        const std::string& abs_path,
        const SymbolRange& range
    );

    /**
     * generic instantiation pass on the file (runs after link_signature, before after_link_sig)
     */
    void sym_res_generic_instantiation_file(
            Scope& scope,
            unsigned int fileId,
            const std::string& abs_path,
            const SymbolRange& range,
            SymResSignatureResult& result
    );

    /**
     * links the signature of the file
     */
    void sym_res_after_link_sig_file(
            Scope& scope,
            unsigned int fileId,
            const std::string& abs_path,
            const SymbolRange& range
    );

    /**
     * this function is used to resolve symbols inside the file, the scope_index is used to enable
     * the file's private symbols
     */
    SymResLinkBodyResult sym_res_link_file(
        Scope& scope,
        unsigned int fileId,
        const std::string& abs_path,
        const SymbolRange& range
    );

    /**
     * declare and link file in one shot, no symbols of the file will be retained
     */
    void sym_res_declare_and_link_file(
            Scope& scope,
            unsigned int fileId,
            const std::string& abs_path
    );

    /**
     * symbol resolves the module, creating the scope
     */
    int sym_res_module(LabModule* module, ctpl::thread_pool& pool, bool declarations_only = false);

    /**
     * this symbol resolves the module, however sequentially, which means
     * symbols between files aren't shared, unless imported using as_identifier explicitly
     * this prevents conflict between files when they are being compiled in a single
     * module but don't belong to it
     */
    int sym_res_module_seq(LabModule* module);

    /**
     * print given benchmark results
     */
    static void print_benchmarks(std::ostream& stream, const std::string_view& TAG, BenchmarkResults* results);

    /**
     * verifies the types of the module using parallel threads
     */
    bool type_verify_module_parallel(ctpl::thread_pool& pool, LabModule* module);

    /**
     * print given benchmark results with file path
     */
    static void print_benchmarks(std::ostream& stream, const std::string_view& TAG, const std::string_view& Name, BenchmarkResults* results);


    /**
     * declares the module in C (meaning no function bodies, only declarations)
     * it is used during caching when an object file is found and we just need declarations of a module
     */
    int declare_module(
        CTranslationContext& visitor,
        LabModule* module
    );

    /**
     * this is used to implement the function bodies of a dmoule
     */
    int implement_module(
        CTranslationContext& visitor,
        LabModule* module
    );

    /**
     * Emit the stub implementations of static interfaces that were declared but
     * never implemented (their default methods, as free functions). This must
     * run once, after every module has been implemented, so the set of
     * implemented interfaces is final.
     */
    int emit_static_interface_stubs(
        CTranslationContext& visitor
    );

    /**
     * prints the diagnostics collected while translating a file to C and tells whether
     * any of them was an error. Errors during translation mean the generated C cannot
     * be trusted, so the build must be stopped instead of continuing with bad code
     */
    bool print_translation_diagnostics(CTranslationContext& visitor, const std::string& abs_path);

    /**
     * same as above, for diagnostics that carry their own file path
     */
    bool print_translation_diagnostics(CTranslationContext& visitor);

    /**
     * this is the ultimate function, it declares and translates
     * translates the given module to C
     */
    inline int translate_module(
        CTranslationContext& visitor,
        LabModule* module
    ) {
        const auto dec_status = declare_module(visitor, module);
        if (dec_status != 0) return dec_status;
        return implement_module(visitor, module);
    }

    /**
     * When true, the MIR construction also *collects* every lowered function
     * into the MIR module (instead of discarding it per function), keeping the
     * lowering arena alive. Used by the MIR→LLVM backend; the C backend leaves
     * it false so it can reuse one arena per function.
     *
     * Declared unconditionally (it is plain data, free of LLVM types) because
     * `implement_module` lives in the shared sources and consults it for the C
     * backend too.
     */
    bool mir_llvm_collect = false;

    /**
     * Called at the end of `implement_module` (while the lowering arena is
     * still alive) when `mir_llvm_collect` is set, so the LLVM backend can emit
     * IR for the fully-populated MIR module.
     */
    std::function<void(mir::MIRTypeBuilder&, mir::MIRModule&)> mir_llvm_finish;

    /**
     * Mangled-name prefixes of declarations-only modules on this job, with the
     * reason to report. `implement_module` publishes them into the per-module
     * `MIRModule`; the C and LLVM emitters refuse a call/address into one of
     * them at the caller's site instead of leaving an undefined symbol for the
     * linker. Empty on a JS job (every host is implemented there).
     */
    std::vector<std::pair<std::string, std::string>> unavailable_symbols;

    /**
     * When set, `implement_module` uses this job-wide MIR program's tables
     * (module/types/task/mutex) instead of a fresh per-module module, so the
     * interpretation job accumulates every function's MIR and can later run it.
     * The C/LLVM paths leave it null.
     */
    mir::MIRInterpProgram* mir_interp_program = nullptr;

    /**
     * Job-wide ownership of the definitions this job has emitted (see
     * `compiler/mir/MIREmissionRegistry.h`).
     *
     * Every module instantiates its own copy of a generic it reaches, and those
     * copies are mangled from their *content*, so two modules spell one
     * instantiation identically — they must, because module B calls the copy
     * module A emitted. A definition can still only be written once (one C
     * translation unit, or one link of per-module objects), so the first module
     * to reach a name keeps the definition and the rest are skipped.
     */
    mir::MIREmissionRegistry mir_emission_registry;

    /**
     * Whether *type* definitions (aggregate bodies, typedefs, vtable types) are
     * deduplicated through `mir_emission_registry`. True for the C single-file
     * build, which writes every module into one translation unit; false for the
     * per-module C build (each module needs its own type definitions) and for
     * LLVM (types live inside each per-module LLVM module). Symbol definitions
     * (function bodies, globals, vtables) are always deduplicated.
     */
    bool mir_dedupe_type_definitions = false;

    /**
     * Declare + implement a module for the interpretation job: lowers every
     * function body into `*mir_interp_program` (collect mode) without emitting a
     * linkable object. Mirrors `mir_compile_module` minus the LLVM emission.
     */
    int interpret_module(
        CTranslationContext& visitor,
        LabModule* module
    );

#ifdef COMPILER_BUILD

    /**
     * Compile a module for the LLVM backend. Now a thin wrapper over
     * `mir_compile_module` (the AST-based lowering has been deleted).
     */
    int compile_module(
        Codegen& gen,
        LabModule* module
    );

    /**
     * MIR-driven compilation of a module for the LLVM backend. Drives the MIR
     * construction (the same one the C backend uses) and emits LLVM IR from the
     * accumulated MIR module. No AST virtual dispatch is used for codegen.
     * Returns 0 on success.
     */
    int mir_compile_module(
        Codegen& gen,
        LabModule* module
    );

#endif

};

void shallow_dedupe_sorted(std::vector<LabModule*>& outMods, std::vector<ModuleDependency>& deps);