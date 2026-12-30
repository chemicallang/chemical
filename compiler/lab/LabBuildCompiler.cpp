// Copyright (c) Chemical Language Foundation 2025.

#include "rang.hpp"
#include "LabBuildCompiler.h"
#include "utils/FaultReporter.h"
#include "ast/types/LinkedType.h"
#include "ast/base/GlobalInterpretScope.h"
#include "ast/structures/FunctionDeclaration.h"
#include "ast/statements/Import.h"
#include "ast/structures/GenericStructDecl.h"
#include "ast/structures/GenericInterfaceDecl.h"
#include "ast/structures/GenericVariantDecl.h"
#include "ast/structures/GenericUnionDecl.h"
#include "ast/structures/GenericImplDecl.h"
#include "ast/structures/GenericTypeDecl.h"
#include "ast/structures/If.h"
#include "utils/Benchmark.h"
#include "ast/structures/ModuleScope.h"
#include "ast/values/IntNumValue.h"
#include "ast/values/NullValue.h"
#include "ast/types/IntNType.h"
#include "ast/types/NullPtrType.h"
#include "Utils.h"
#include "utils/ProcessUtils.h"
#include "utils/JoinedTasks.h"
#include "core/source/LocationManager.h"
#include <fstream>
#include <span>
#include "compiler/lab/mod_conv/ModToLabConverter.h"
#include "compiler/lab/timestamp/Timestamp.h"
#include "std/chem_string_view_fast.h"
#include "TargetConditionAPI.h"
#ifdef COMPILER_BUILD
#include "compiler/Codegen.h"
#endif
#include "parser/Parser.h"
#include "compiler/SymbolResolver.h"
#include "compiler/ASTProcessor.h"
#include "ast/structures/Namespace.h"
#include "preprocess/2c/TranslationContext.h"
#include "preprocess/2c/BufferedWriter.h"
#include "compiler/mir/MIRInterpProgram.h"
#include "compiler/mir/MIRInterpreter.h"
#include "compiler/mir/MIRModule.h"
#include "compiler/mir/MIRDump.h"
#include "compiler/mir/MIREmitterJs.h"
#include "compiler/lab/LabBuildContext.h"
#include "integration/libtcc/LibTccInteg.h"
#include "ctpl.h"
#include "compiler/InvokeUtils.h"
#include "utils/PathUtils.h"
#include "preprocess/RepresentationVisitor.h"
#include <sstream>
#include <cstdlib>
#include <filesystem>
#include <iostream>
#include <cstdlib>
#include <utility>
#include <functional>
#include "utils/FileUtils.h"
#include "compiler/backend/LLVMBackendContext.h"
#include "preprocess/2c/2cBackendContext.h"
#include "compiler/cbi/model/CompilerBinder.h"
#include "compiler/SelfInvocation.h"
#include "utils/CmdUtils.h"
#include "utils/CmdUtils.h"
#include "ast/base/TypeBuilder.h"
#include <mutex>
#include <future>
#include <atomic>
#include <algorithm>
#include <cctype>
#include <thread>
#include <chrono>
#include "compiler/lab/transformer/TransformerContext.h"
#include "compiler/ModuleOptionRegistry.h"
#include "compiler/cache/IncrementalCache.h"
#include "compiler/cache/DiagnosticBuffer.h"
#include "compiler/cache/CanonicalSource.h"
#include "compiler/cache/ModuleInterface.h"

#include <streambuf>
#include <cstdio>
#include <cstring>

#ifdef COMPILER_BUILD
#include "compiler/ctranslator/CTranslator.h"
#include "core/source/LocationManager.h"

#endif

std::ostream& operator<<(std::ostream& os, const LabModule& mod) {
    if(mod.scope_name.empty()) {
        os << mod.name;
    } else {
        os << mod.scope_name << ':' << mod.name;
    }
    return os;
}

void remove_non_public_nodes(ASTProcessor& processor, std::vector<ASTFileMetaData>& module_files);

namespace {

using chem::cache::Hash256;
using chem::cache::IncrementalCache;


struct IncrementalModulePlanEntry {
    LabModule* module = nullptr;
    std::string id;
    chem::cache::ModuleKeyInput key_input;
    std::vector<std::string> dep_ids;
    bool risky = false;
    Hash256 fingerprint{};
    Hash256 content_merkle{};
    Hash256 interface_hash{};
    Hash256 check_key{};
    bool interface_resolved = false;
    bool cache_eligible = false;
    bool has_record = false;
    chem::cache::ModuleCheckRecord record{};
    enum class State {
        Unresolved, CacheHit, Missing, FullChecked, DeclMaterialized, NonAst
    };
    State state = State::Unresolved;
    chem::cache::ModuleInterfacePackage package{};
    bool package_ready = false;
};

std::string moduleCacheId(LabModule* mod) {
    std::string id = mod->format(':');
    id += "@";
    id += std::to_string(static_cast<int>(mod->type));
    std::vector<std::string> paths;
    for (const auto& p : mod->paths) paths.emplace_back(p.data(), p.size());
    std::sort(paths.begin(), paths.end());
    for (const auto& p : paths) {
        id += "|";
        id += p;
    }
    return id;
}

chem::cache::TargetPolicyInput makeIncrementalTargetPolicy(
        LabBuildCompiler* compiler,
        LabJob* job,
        LabBuildContext& context) {
    chem::cache::TargetPolicyInput in;
    auto* opts = compiler->options;
    const std::string job_target = job->target_triple.to_std_string();
    const std::string opt_target = opts->target_triple;
    in.target_triple = job_target + "|" + opt_target;
    in.is64Bit = opts->is64Bit;
    in.job_type = static_cast<int32_t>(job->type);
    in.job_mode = static_cast<int32_t>(job->mode);
    in.out_mode = static_cast<int32_t>(opts->out_mode);
    in.def_out_mode = static_cast<int32_t>(opts->def_out_mode);
    in.target_data = job->target_data;
    in.debug_info = opts->debug_info;
    in.overflow_checks = opts->overflow_checks;
    in.minify_c = opts->minify_c;
    in.emit_c = opts->emit_c;
    in.emit_js = opts->emit_js;
    in.web_build = opts->web_build;
    in.keep_main_mangled = opts->keep_main_mangled;
    in.is_testing_env = opts->is_testing_env;
    in.safety_report = opts->safety_report;
    in.safety_report_json = opts->safety_report_json;
    in.bce_report = opts->bce_report;
    in.check_report = opts->check_report;
    in.stop_on_file_error = opts->stop_on_file_error;
    in.ignore_errors = opts->ignore_errors;
    in.verbose = opts->verbose;
    in.benchmark = opts->benchmark;
    in.benchmark_files = opts->benchmark_files;
    in.benchmark_modules = opts->benchmark_modules;
    in.use_c = opts->use_c;
    in.use_tcc = opts->use_tcc;
    in.use_mod_obj_format = opts->use_mod_obj_format;
    in.translate_to_single_file = opts->translate_to_single_file;
    in.force_recompile_plugins = opts->force_recompile_plugins;
    in.verbose_link = opts->verbose_link;
    in.debug_ir = opts->debug_ir;
    in.def_lto_on = opts->def_lto_on;
    in.def_assertions_on = opts->def_assertions_on;
    in.def_profile_on = opts->def_profile_on;
    in.def_static_on = opts->def_static_on;
    in.sanitizers = static_cast<uint32_t>(opts->sanitizers);
    in.web_side = static_cast<int32_t>(opts->web_side);
    in.emit_js_dir = opts->emit_js_dir;
    in.resources_path = opts->resources_path;
#ifdef COMPILER_BUILD
    in.no_pie = opts->no_pie;
    in.use_lld = opts->use_lld;
    in.wasm_export_all = opts->wasm_export_all;
    in.out_ll_all = opts->out_ll_all;
    in.out_asm_all = opts->out_asm_all;
    in.fno_unwind_tables = opts->fno_unwind_tables;
    in.fno_asynchronous_unwind_tables = opts->fno_asynchronous_unwind_tables;
    for (const auto& e : opts->wasm_exports) in.wasm_exports.emplace_back(e.data(), e.size());
#endif
    for (const auto& kv : job->definitions) {
        in.definitions.push_back(kv.first + "=" + (kv.second ? "1" : "0"));
    }
    std::sort(in.definitions.begin(), in.definitions.end());
    std::map<std::string, std::string> merged_build_args = compiler->incrementalBuildArgs();
    for (const auto& kv : context.build_args) {
        merged_build_args[kv.first] = kv.second;
    }
    for (const auto& kv : merged_build_args) {
        in.build_args.emplace_back(kv.first, kv.second);
    }
    std::sort(in.build_args.begin(), in.build_args.end());
    for (const auto& lib : job->link_libs) in.link_libs.emplace_back(lib.data(), lib.size());
    for (const auto& p : job->lib_search_paths) in.lib_search_paths.emplace_back(p.data(), p.size());
    for (const auto& p : job->ship_files) in.ship_files.emplace_back(p.data(), p.size());
    std::sort(in.link_libs.begin(), in.link_libs.end());
    std::sort(in.lib_search_paths.begin(), in.lib_search_paths.end());
    std::sort(in.ship_files.begin(), in.ship_files.end());
    in.env_toggles = chem::cache::collectEnvironmentToggles();
    return in;
}

struct BuiltJobKey {
    bool ok = false;
    std::string reason;
    Hash256 job_key{};
    Hash256 compiler_hash{};
    Hash256 target_hash{};
    Hash256 build_script_hash{};
    std::vector<std::string> module_names; // in flattened order
    std::vector<IncrementalModulePlanEntry> module_plan;
    uint32_t module_count = 0;
};

BuiltJobKey buildIncrementalJobKey(
        LabBuildCompiler* compiler,
        LabJob* job,
        std::vector<LabModule*>& dependencies,
        LabBuildContext& context,
        IncrementalCache& cache) {
    BuiltJobKey out;
    const auto& compiler_id = compiler->incrementalCompilerIdentity();
    if (!compiler_id.ok) {
        out.reason = "compiler-identity-unavailable";
        return out;
    }
    const auto target_policy = makeIncrementalTargetPolicy(compiler, job, context);
    const Hash256 target_hash = chem::cache::computeTargetPolicyHash(target_policy);

    std::unordered_map<const LabModule*, std::string> id_by_module;
    id_by_module.reserve(dependencies.size());
    for (auto* mod : dependencies) {
        id_by_module[mod] = moduleCacheId(mod);
    }

    std::vector<std::pair<std::string, Hash256>> script_files;
    script_files.reserve(compiler->incrementalBuildScriptHashes().size());
    for (const auto& kv : compiler->incrementalBuildScriptHashes()) {
        script_files.emplace_back(kv.first, kv.second);
    }
    const Hash256 script_hash = chem::cache::computeBuildScriptContentHash(script_files);

    chem::cache::JobKeyInput key_input;
    key_input.compiler_id = compiler_id.hash;
    key_input.target_policy = target_hash;
    key_input.build_script_hash = script_hash;
    key_input.job_name = job->name.to_std_string();
    key_input.job_type = static_cast<int32_t>(job->type);
    key_input.module_count = static_cast<uint32_t>(dependencies.size());
    key_input.build_args = target_policy.build_args;
    key_input.definitions = target_policy.definitions;

    for (auto* mod : dependencies) {
        chem::cache::ModuleKeyInput m;
        bool risky = false;
        m.id = id_by_module[mod];
        m.type = static_cast<int32_t>(mod->type);
        m.package_kind = static_cast<int32_t>(mod->package_kind);
        m.types_only = mod->types_only;
        m.is_remote = mod->is_remote;
        m.stack_protector = std::string(mod->options.stack_protector.data(), mod->options.stack_protector.size());
        m.optimization_level = mod->options.optimization_level;
        m.host = mod->options.host;
        m.no_panic = mod->options.no_panic;
        m.no_alloc = mod->options.no_alloc;
        m.no_unsafe = mod->options.no_unsafe;
        m.no_blocking = mod->options.no_blocking;
        m.pure = mod->options.pure;
        m.capabilities = mod->capabilities;
        m.capabilities_declared = mod->capabilities_declared;
        for (const auto& v : mod->headers) m.headers.emplace_back(v.data(), v.size());
        for (const auto& v : mod->include_dirs) m.include_dirs.emplace_back(v.data(), v.size());
        for (const auto& v : mod->paths) m.paths.emplace_back(v.data(), v.size());
        for (const auto& v : mod->indexers) m.indexers.emplace_back(v.data(), v.size());
        for (const auto& iface : mod->compiler_interfaces) {
            for (const auto& pair : iface) {
                m.compiler_interfaces.emplace_back(pair.first.data(), pair.first.size());
            }
        }
        std::sort(m.headers.begin(), m.headers.end());
        std::sort(m.include_dirs.begin(), m.include_dirs.end());
        std::sort(m.paths.begin(), m.paths.end());
        std::sort(m.indexers.begin(), m.indexers.end());
        std::sort(m.compiler_interfaces.begin(), m.compiler_interfaces.end());

        // Collect the exact set of source/input files for this module.
        std::vector<std::string> file_paths;
        for (const auto& f : mod->direct_files) {
            if (!f.abs_path.empty()) file_paths.push_back(f.abs_path);
        }
        if (mod->type == LabModuleType::CFile || mod->type == LabModuleType::CPPFile ||
            mod->type == LabModuleType::ObjFile) {
            for (const auto& p : mod->paths) {
                const std::string ps(p.data(), p.size());
                file_paths.push_back(ps);
            }
        } else if (file_paths.empty()) {
            for (const auto& p : mod->paths) {
                std::error_code ec;
                const std::string ps(p.data(), p.size());
                if (std::filesystem::is_regular_file(ps, ec)) {
                    file_paths.push_back(ps);
                }
            }
        }
        // Header contents affect LLVM check results (translated into the
        // module scope), so fold them into the module's content fingerprint.
        for (const auto& h : mod->headers) {
            if (h.empty()) continue;
            const std::string hs(h.data(), h.size());
            const std::string canonical_h = canonical_path(hs);
            file_paths.push_back(canonical_h.empty() ? hs : canonical_h);
        }
        std::sort(file_paths.begin(), file_paths.end());
        file_paths.erase(std::unique(file_paths.begin(), file_paths.end()), file_paths.end());
        for (const auto& path : file_paths) {
            const auto hashes = cache.fileHashes().getOrCompute(path);
            if (!hashes.ok) {
                out.reason = "unreadable-source-file:" + path;
                return out;
            }
            chem::cache::ModuleFileInput fi;
            fi.path = path;
            fi.size = hashes.size;
            fi.raw_hash = hashes.raw_hash;
            fi.canonical_ok = hashes.canonical_ok;
            fi.canonical_hash = hashes.canonical_hash;
            if (hashes.has_compile_time_tokens) risky = true;
            m.files.push_back(std::move(fi));
        }
        for (const auto& dep : mod->dependencies) {
            if (!dep.module) continue;
            chem::cache::ModuleEdgeInput e;
            auto found_id = id_by_module.find(dep.module);
            e.target_id = found_id != id_by_module.end() ? found_id->second : moduleCacheId(dep.module);
            if (dep.info) {
                e.alias.assign(dep.info->alias.data(), dep.info->alias.size());
                for (const auto& sym : dep.info->symbols) {
                    std::string s;
                    for (size_t i = 0; i < sym.parts.size(); ++i) {
                        if (i != 0) s += ".";
                        s.append(sym.parts[i].data(), sym.parts[i].size());
                    }
                    s += ":";
                    s.append(sym.alias.data(), sym.alias.size());
                    e.symbols.push_back(std::move(s));
                }
                std::sort(e.symbols.begin(), e.symbols.end());
            }
            m.edges.push_back(std::move(e));
        }
        IncrementalModulePlanEntry entry;
        entry.module = mod;
        entry.id = m.id;
        entry.risky = risky;
        entry.fingerprint = chem::cache::computeModuleKeyHash(
                m, compiler_id.hash, target_hash, script_hash);
        entry.key_input = m;
        for (const auto& dep : mod->dependencies) {
            if (!dep.module) continue;
            auto found_id = id_by_module.find(dep.module);
            entry.dep_ids.push_back(found_id != id_by_module.end()
                    ? found_id->second : moduleCacheId(dep.module));
        }
        std::sort(entry.dep_ids.begin(), entry.dep_ids.end());
        entry.dep_ids.erase(std::unique(entry.dep_ids.begin(), entry.dep_ids.end()),
                            entry.dep_ids.end());
        entry.cache_eligible = !mod->types_only &&
                (mod->type == LabModuleType::Directory || mod->type == LabModuleType::Files);
        out.module_plan.push_back(std::move(entry));
        key_input.module_order.push_back(m.id);
        key_input.modules.push_back(std::move(m));
        out.module_names.push_back(mod->format(':'));
    }

    out.job_key = chem::cache::computeJobKey(key_input);
    out.compiler_hash = compiler_id.hash;
    out.target_hash = target_hash;
    out.build_script_hash = script_hash;
    out.module_count = static_cast<uint32_t>(dependencies.size());
    out.ok = true;
    return out;
}

/** Tee std::cout / std::cerr while a cached check job misses, preserving
 *  exact fresh output and recording the bytes for byte-identical replay. */
class TeeStreambuf : public std::streambuf {
public:
    TeeStreambuf(std::streambuf* dest, std::mutex* mutex, std::string* buffer)
        : dest_(dest), mutex_(mutex), buffer_(buffer) {}

protected:
    int_type overflow(int_type ch) override {
        if (traits_type::eq_int_type(ch, traits_type::eof())) return traits_type::not_eof(ch);
        {
            std::lock_guard<std::mutex> lock(*mutex_);
            buffer_->push_back(traits_type::to_char_type(ch));
        }
        return dest_->sputc(traits_type::to_char_type(ch));
    }

    std::streamsize xsputn(const char* s, std::streamsize n) override {
        {
            std::lock_guard<std::mutex> lock(*mutex_);
            buffer_->append(s, static_cast<std::size_t>(n));
        }
        return dest_->sputn(s, n);
    }

    int sync() override {
        return dest_->pubsync();
    }

private:
    std::streambuf* dest_;
    std::mutex* mutex_;
    std::string* buffer_;
};

class StreamTeeCapture {
public:
    StreamTeeCapture()
        : out_buf_(std::cout.rdbuf(), &mutex_, &stdout_bytes),
          err_buf_(std::cerr.rdbuf(), &mutex_, &stderr_bytes) {
        std::cout.flush();
        std::cerr.flush();
        saved_out_ = std::cout.rdbuf(&out_buf_);
        saved_err_ = std::cerr.rdbuf(&err_buf_);
    }

    ~StreamTeeCapture() {
        if (!stopped_) stop();
    }

    void stop() {
        if (stopped_) return;
        stopped_ = true;
        std::cout.flush();
        std::cerr.flush();
        std::cout.rdbuf(saved_out_);
        std::cerr.rdbuf(saved_err_);
        std::cout.flush();
        std::cerr.flush();
    }

    std::string stdout_bytes;
    std::string stderr_bytes;

private:
    std::mutex mutex_;
    TeeStreambuf out_buf_;
    TeeStreambuf err_buf_;
    std::streambuf* saved_out_ = nullptr;
    std::streambuf* saved_err_ = nullptr;
    bool stopped_ = false;
};

bool shouldAttemptIncrementalCheckCache(
        LabBuildCompiler* compiler,
        LabJob* job,
        bool check_only) {
    if (!check_only) return false;
    auto* opts = compiler->options;
    if (!opts->is_caching_enabled) return false;
    if (chem::cache::incrementalCacheDisabledByEnv()) return false;
    if (job->type != LabJobType::Executable && job->type != LabJobType::Library &&
        job->type != LabJobType::ProcessingOnly) {
        return false;
    }
    if (opts->emit_c || opts->emit_js || opts->web_build ||
        opts->web_side != WebSide::None) {
        return false;
    }
    if (opts->safety_report || opts->safety_report_json ||
        opts->bce_report || opts->check_report) {
        return false;
    }
    if (opts->verbose || opts->benchmark || opts->benchmark_files ||
        opts->benchmark_modules) {
        return false;
    }
#ifdef COMPILER_BUILD
    if (opts->out_ll_all || opts->out_asm_all) return false;
#endif
    if (!job->remote_imports.empty()) return false;
    return true;
}

/**
 * Replay stored byte streams on a whole-job cache hit. No Diag::format /
 * Diag::ansi calls are made; diagnostics keep their recorded locations and
 * exact ANSI/stream bytes.
 */
void replayIncrementalJobHit(const chem::cache::JobCheckResult& result) {
    if (!result.stdout_bytes.empty()) {
        std::cout.write(result.stdout_bytes.data(),
                        static_cast<std::streamsize>(result.stdout_bytes.size()));
        std::cout.flush();
    }
    if (!result.stderr_bytes.empty()) {
        std::cerr.write(result.stderr_bytes.data(),
                        static_cast<std::streamsize>(result.stderr_bytes.size()));
        std::cerr.flush();
    }
}

/** Pending incremental job setup; shared by the TCC and LLVM --check paths. */
enum class IncrementalCheckStart {
    NotAttempted,
    JobHit,
    Miss,
};

IncrementalCheckStart beginIncrementalCheck(
        LabBuildCompiler* compiler,
        LabJob* job,
        std::vector<LabModule*>& dependencies,
        LabBuildContext& context,
        const std::string& build_dir,
        std::unique_ptr<IncrementalCache>& incremental_cache,
        std::unique_ptr<chem::cache::DiagnosticCapture>& incremental_diag_capture,
        std::unique_ptr<StreamTeeCapture>& incremental_stream_capture,
        BuiltJobKey& incremental_key,
        bool& incremental_active,
        bool& module_cache_active,
        std::unordered_map<LabModule*, size_t>& plan_by_module,
        std::unordered_map<std::string, size_t>& plan_by_id,
        chem::cache::JobCheckResult& hit_out) {
    incremental_active = false;
    module_cache_active = false;
    if (shouldAttemptIncrementalCheckCache(compiler, job, job->attrs.check_only)) {
        incremental_cache = std::make_unique<IncrementalCache>(
                build_dir, compiler->options->exe_path);
        if (incremental_cache->enabled()) {
            incremental_key = buildIncrementalJobKey(
                    compiler, job, dependencies, context, *incremental_cache);
            auto& stats = chem::cache::globalCacheStats();
            {
                std::lock_guard<std::mutex> lock(stats.meta_mutex);
                stats.enabled = true;
                stats.cache_used = true;
                stats.cache_dir = incremental_cache->root();
                stats.compiler_key = incremental_cache->compilerIdentity().hash.hex();
                stats.target_key = incremental_key.target_hash.hex();
                stats.job_key = incremental_key.job_key.hex();
                stats.modules_total.store(incremental_key.module_count);
                if (!incremental_key.ok) stats.reason = incremental_key.reason;
            }
            if (incremental_key.ok) {
                if (incremental_cache->lookupJob(incremental_key.job_key, hit_out)) {
                    stats.modules_cache_hit.fetch_add(incremental_key.module_count);
                    stats.diagnostics_count.store(hit_out.diag_count);
                    stats.hashes_stat_reused.store(incremental_cache->fileHashes().statReused());
                    stats.hashes_recomputed.store(incremental_cache->fileHashes().recomputed());
                    incremental_cache->flushFileHashes();
                    if (chem::cache::incrementalCacheDisabledByEnv() == false) {
                        const char* verbose_env = std::getenv("CHEM_INCREMENTAL_CACHE_VERBOSE");
                        if (verbose_env && verbose_env[0] != '\0' && verbose_env[0] != '0') {
                            std::cerr << "[cache] hit job=" << incremental_key.job_key.hex()
                                      << " exit=" << hit_out.exit_code
                                      << " diags=" << hit_out.diag_count << std::endl;
                        }
                    }
                    return IncrementalCheckStart::JobHit;
                }

                // Miss: capture fresh output/diagnostics and store the result.
                incremental_diag_capture = std::make_unique<chem::cache::DiagnosticCapture>();
                incremental_diag_capture->begin();
                incremental_stream_capture = std::make_unique<StreamTeeCapture>();
                incremental_active = true;
                if (incremental_key.module_plan.size() == dependencies.size()) {
                    plan_by_module.reserve(incremental_key.module_plan.size());
                    plan_by_id.reserve(incremental_key.module_plan.size());
                    for (size_t i = 0; i < incremental_key.module_plan.size(); ++i) {
                        auto& pe = incremental_key.module_plan[i];
                        plan_by_module[pe.module] = i;
                        plan_by_id[pe.id] = i;
                        if (pe.module->type == LabModuleType::CFile ||
                            pe.module->type == LabModuleType::CPPFile ||
                            pe.module->type == LabModuleType::ObjFile) {
                            pe.cache_eligible = false;
                            pe.state = IncrementalModulePlanEntry::State::NonAst;
                        }
                    }
                    for (size_t i = 0; i < incremental_key.module_plan.size(); ++i) {
                        auto& pe = incremental_key.module_plan[i];
                        std::vector<std::pair<std::string, Hash256>> dep_merkls;
                        bool missing_dep = false;
                        for (const auto& id : pe.dep_ids) {
                            auto it = plan_by_id.find(id);
                            if (it == plan_by_id.end() || it->second >= i) {
                                missing_dep = true;
                                dep_merkls.emplace_back(id, Hash256::zero());
                                continue;
                            }
                            dep_merkls.emplace_back(id, incremental_key.module_plan[it->second].content_merkle);
                        }
                        if (missing_dep) pe.cache_eligible = false;
                        pe.content_merkle = chem::cache::computeModuleContentMerkle(pe.fingerprint, dep_merkls);
                        if (!pe.cache_eligible) {
                            pe.interface_hash = pe.content_merkle;
                            pe.interface_resolved = true;
                        }
                    }
                    module_cache_active = true;
                }
            }
        }
    } else if (job->attrs.check_only) {
        auto& stats = chem::cache::globalCacheStats();
        std::lock_guard<std::mutex> lock(stats.meta_mutex);
        if (!stats.cache_used) {
            stats.enabled = false;
            if (stats.reason.empty()) {
                if (chem::cache::incrementalCacheDisabledByEnv()) stats.reason = "disabled-by-env";
                else if (!compiler->options->is_caching_enabled) stats.reason = "disabled-by-no-cache";
                else stats.reason = "not-eligible";
            }
        }
    }
    return incremental_active ? IncrementalCheckStart::Miss : IncrementalCheckStart::NotAttempted;
}

void finalizeIncrementalCheck(
        bool& incremental_active,
        std::unique_ptr<IncrementalCache>& incremental_cache,
        std::unique_ptr<chem::cache::DiagnosticCapture>& incremental_diag_capture,
        std::unique_ptr<StreamTeeCapture>& incremental_stream_capture,
        const BuiltJobKey& incremental_key,
        int exit_code,
        bool module_cache_active,
        size_t incremental_modules_processed,
        const std::vector<std::string>& incremental_checked_names) {
    if (!incremental_active || !incremental_cache) return;
    incremental_active = false;
    incremental_stream_capture->stop();
    auto diags = incremental_diag_capture->finish();
    bool diag_ok = true;
    Hash256 diag_sha{};
    if (!diags.empty()) {
        diag_sha = incremental_cache->storeDiagBlob(diags, diag_ok);
    }
    if (diag_ok) {
        chem::cache::JobCheckResult res;
        res.exit_code = exit_code;
        res.diag_count = static_cast<uint32_t>(diags.size());
        res.diag_sha = diag_sha;
        res.stdout_bytes = incremental_stream_capture->stdout_bytes;
        res.stderr_bytes = incremental_stream_capture->stderr_bytes;
        res.compiler_hash = incremental_key.compiler_hash;
        res.target_hash = incremental_key.target_hash;
        res.build_script_hash = incremental_key.build_script_hash;
        res.module_count = incremental_key.module_count;
        incremental_cache->storeJob(incremental_key.job_key, res);
    }
    incremental_cache->flushFileHashes();
    auto& stats = chem::cache::globalCacheStats();
    stats.modules_total.store(incremental_key.module_count);
    if (module_cache_active) {
        uint64_t full_count = 0, hit_count = 0, decl_count = 0;
        std::vector<std::string> full_names, decl_names, hit_names;
        for (const auto& pe : incremental_key.module_plan) {
            const std::string name = pe.module ? pe.module->format(':') : pe.id;
            switch (pe.state) {
                case IncrementalModulePlanEntry::State::FullChecked:
                    full_count++;
                    full_names.push_back(name);
                    break;
                case IncrementalModulePlanEntry::State::CacheHit:
                    hit_count++;
                    hit_names.push_back(name);
                    break;
                case IncrementalModulePlanEntry::State::DeclMaterialized:
                    hit_count++;
                    decl_count++;
                    hit_names.push_back(name);
                    decl_names.push_back(name);
                    break;
                default:
                    break;
            }
        }
        stats.modules_full_checked.store(full_count);
        stats.modules_cache_hit.store(hit_count);
        stats.modules_decl_materialized.store(decl_count);
        if (exit_code != 0) stats.modules_failed.store(full_count);
        stats.diagnostics_count.fetch_add(diags.size());
        stats.hashes_stat_reused.store(incremental_cache->fileHashes().statReused());
        stats.hashes_recomputed.store(incremental_cache->fileHashes().recomputed());
        std::lock_guard<std::mutex> lock(stats.meta_mutex);
        for (const auto& name : full_names) stats.full_checked_names.push_back(name);
        for (const auto& name : decl_names) stats.decl_materialized_names.push_back(name);
        for (const auto& name : hit_names) stats.cache_hit_names.push_back(name);
    } else {
        stats.modules_full_checked.fetch_add(incremental_modules_processed);
        if (exit_code != 0) {
            stats.modules_failed.store(stats.modules_full_checked.load());
        }
        stats.diagnostics_count.fetch_add(diags.size());
        stats.hashes_stat_reused.store(incremental_cache->fileHashes().statReused());
        stats.hashes_recomputed.store(incremental_cache->fileHashes().recomputed());
        std::lock_guard<std::mutex> lock(stats.meta_mutex);
        for (const auto& name : incremental_checked_names) {
            stats.full_checked_names.push_back(name);
        }
    }
}

/** The informational module-start line printed by process_module_gen. Kept in
 *  one place so cached module skips and zero-output module caching stay
 *  byte-compatible with a fresh run (including rang's tty color behaviour). */
std::string moduleGenBuildLinePlain(LabModule* mod, bool is_use_obj_format) {
    auto& mod_data_path = is_use_obj_format ? mod->object_path : mod->bitcode_path;
    if (mod_data_path.empty()) return {};
    std::ostringstream ss;
    ss << "[lab] " << "Building module ";
    if (!mod->name.empty()) {
        ss << '\'' << mod->name.data() << "' ";
    }
    ss << "at path '" << mod_data_path << '\'' << '\n';
    return ss.str();
}

void printModuleGenBuildLine(LabModule* mod, bool is_use_obj_format) {
    auto& mod_data_path = is_use_obj_format ? mod->object_path : mod->bitcode_path;
    if (mod_data_path.empty()) return;
    std::cout << rang::bg::gray << rang::fg::black << "[lab] " << "Building module ";
    if (!mod->name.empty()) {
        std::cout << '\'' << mod->name.data() << "' ";
    }
    std::cout << "at path '" << mod_data_path << '\'' << rang::bg::reset << rang::fg::reset << std::endl;
}

bool stdoutDeltaIsOnlyModuleLine(const StreamTeeCapture* capture, size_t before,
                                 std::string_view plain_line) {
    if (!capture || capture->stdout_bytes.size() < before) return false;
    std::string_view delta(capture->stdout_bytes.data() + before,
                           capture->stdout_bytes.size() - before);
    if (delta == plain_line) return true;
    if (!plain_line.empty() && plain_line.back() == '\n') {
        // rang writes bg::gray + fg::black before the text and resets after it
        // when stdout is a color terminal; accept that exact colored form too.
        std::string colored;
        colored.reserve(plain_line.size() + 20);
        colored += "\033[47m\033[30m";
        colored.append(plain_line.data(), plain_line.size() - 1);
        colored += "\033[49m\033[39m\n";
        if (delta == colored) return true;
    }
    return false;
}

class IncrementalModuleWalker {
public:
    IncrementalModuleWalker(
            BuiltJobKey& key,
            std::unordered_map<LabModule*, size_t>& plan_by_module,
            std::unordered_map<std::string, size_t>& plan_by_id,
            ASTProcessor& processor,
            ctpl::thread_pool& pool,
            ASTAllocator* file_allocator,
            ASTAllocator* mod_allocator,
            bool clear_module_allocator_on_materialize)
        : key_(key),
          plan_by_module_(plan_by_module),
          plan_by_id_(plan_by_id),
          processor_(processor),
          pool_(pool),
          file_allocator_(file_allocator),
          mod_allocator_(mod_allocator),
          clear_mod_allocator_(clear_module_allocator_on_materialize) {}

    void setFullCheck(std::function<int(LabModule*)> fn) {
        full_check_fn_ = std::move(fn);
    }

    IncrementalModulePlanEntry* findPlan(LabModule* m) {
        auto it = plan_by_module_.find(m);
        if (it == plan_by_module_.end()) return nullptr;
        return &key_.module_plan[it->second];
    }

    void collectDepHashes(LabModule* m,
                          std::vector<std::pair<std::string, Hash256>>& interfaces,
                          std::vector<std::pair<std::string, Hash256>>& merkls,
                          bool& missing) {
        missing = false;
        auto* pe = findPlan(m);
        if (!pe) {
            missing = true;
            return;
        }
        for (const auto& id : pe->dep_ids) {
            auto it = plan_by_id_.find(id);
            if (it == plan_by_id_.end() ||
                !key_.module_plan[it->second].interface_resolved) {
                missing = true;
                continue;
            }
            const auto& dep = key_.module_plan[it->second];
            interfaces.emplace_back(id, dep.interface_hash);
            merkls.emplace_back(id, dep.content_merkle);
        }
    }

    void resolvePlanEntry(IncrementalModulePlanEntry& pe, IncrementalCache& cache) {
        if (pe.state != IncrementalModulePlanEntry::State::Unresolved) return;
        if (pe.cache_eligible) {
            std::vector<std::pair<std::string, Hash256>> dep_ifaces, dep_merkls;
            bool missing = false;
            collectDepHashes(pe.module, dep_ifaces, dep_merkls, missing);
            if (!missing) {
                pe.check_key = chem::cache::computeModuleCheckKey(
                        pe.key_input, dep_ifaces, pe.risky, dep_merkls,
                        key_.compiler_hash, key_.target_hash, key_.build_script_hash);
                chem::cache::ModuleCheckRecord rec;
                if (cache.lookupModule(pe.check_key, rec)) {
                    pe.record = rec;
                    pe.has_record = true;
                    pe.interface_hash = rec.interface_hash;
                    pe.interface_resolved = true;
                    pe.state = IncrementalModulePlanEntry::State::CacheHit;
                } else {
                    pe.state = IncrementalModulePlanEntry::State::Missing;
                }
            } else {
                pe.cache_eligible = false;
                pe.state = IncrementalModulePlanEntry::State::Missing;
            }
        } else {
            pe.state = IncrementalModulePlanEntry::State::Missing;
        }
    }

    static bool entrySkipsFullCheck(const IncrementalModulePlanEntry& pe) {
        return pe.state == IncrementalModulePlanEntry::State::CacheHit ||
               pe.state == IncrementalModulePlanEntry::State::DeclMaterialized ||
               pe.state == IncrementalModulePlanEntry::State::FullChecked ||
               pe.state == IncrementalModulePlanEntry::State::NonAst;
    }

    void onChecked(LabModule* m, ASTProcessor& proc) {
        auto* pe = findPlan(m);
        if (!pe) return;
        std::vector<std::pair<std::string, Hash256>> interfaces, merkls;
        bool missing = false;
        collectDepHashes(m, interfaces, merkls, missing);
        if (missing) {
            pe->cache_eligible = false;
            pe->interface_hash = pe->content_merkle;
            pe->interface_resolved = true;
            pe->package_ready = false;
            return;
        }
        pe->package = chem::cache::analyzeModuleInterface(
                m, proc.loc_man, pe->key_input.files, pe->risky);
        pe->package_ready = true;
        pe->interface_hash = chem::cache::computeModuleInterfaceHash(
                pe->package.own_digest, pe->risky, interfaces, merkls);
        pe->interface_resolved = true;
        if (!pe->package.cacheable) pe->cache_eligible = false;
    }

    bool attemptMaterialize(IncrementalModulePlanEntry& pe) {
        LabModule* dep = pe.module;
        if (!dep) return false;
        chem::cache::beginQuietDiagnostics();
        const bool parse_ok = processor_.import_module_files_direct(pool_, dep->direct_files, dep);
        int sym_status = 1;
        if (parse_ok) sym_status = processor_.sym_res_module(dep, pool_, true);
        const uint64_t quiet_diags = chem::cache::endQuietDiagnostics();
        if (!parse_ok || sym_status != 0 || quiet_diags != 0) {
            for (auto& file_ptr : dep->direct_files) {
                if (file_ptr.result) {
                    processor_.cache.erase(file_ptr.file_id);
                    file_ptr.result = nullptr;
                }
            }
            dep->children = nullptr;
            processor_.container.clear_current_module_instantiations();
            if (processor_.resolver) processor_.resolver->reset_errors();
            if (file_allocator_) file_allocator_->clear();
            if (clear_mod_allocator_ && mod_allocator_) mod_allocator_->clear();
            return false;
        }
        auto& stats = chem::cache::globalCacheStats();
        stats.phases_modules_parsed.fetch_add(1, std::memory_order_relaxed);
        stats.phases_files_parsed.fetch_add(dep->direct_files.size(), std::memory_order_relaxed);
        remove_non_public_nodes(processor_, dep->direct_files);
        processor_.container.clear_current_module_instantiations();
        if (clear_mod_allocator_ && mod_allocator_) mod_allocator_->clear();
        return true;
    }

    bool ensureDecl(LabModule* dep) {
        if (!dep) return true;
        if (dep->type != LabModuleType::Directory && dep->type != LabModuleType::Files) {
            return true;
        }
        auto* pe = findPlan(dep);
        if (!pe) return true;
        if (pe->state == IncrementalModulePlanEntry::State::FullChecked ||
            pe->state == IncrementalModulePlanEntry::State::DeclMaterialized ||
            pe->state == IncrementalModulePlanEntry::State::NonAst) {
            return true;
        }
        if (pe->state != IncrementalModulePlanEntry::State::CacheHit) {
            return false;
        }
        const bool materialize_allowed =
                pe->has_record && pe->record.can_materialize_decls &&
                !chem::cache::declMaterializationDisabledByEnv() &&
                pe->interface_resolved;
        if (materialize_allowed) {
            bool ok = attemptMaterialize(*pe);
            if (!ok && materialize_stack_.insert(dep).second) {
                bool deps_ok = true;
                for (auto& md : dep->dependencies) {
                    if (md.module && !ensureDecl(md.module)) {
                        deps_ok = false;
                        break;
                    }
                }
                materialize_stack_.erase(dep);
                if (deps_ok) ok = attemptMaterialize(*pe);
            }
            if (ok) {
                pe->state = IncrementalModulePlanEntry::State::DeclMaterialized;
                return true;
            }
        }
        const int res = runFullCheckPlan(*pe);
        return res == 0;
    }

    int runFullCheckPlan(IncrementalModulePlanEntry& te) {
        LabModule* target = te.module;
        for (auto& md : target->dependencies) {
            if (md.module && !ensureDecl(md.module)) return 1;
        }
        const int res = full_check_fn_ ? full_check_fn_(target) : 1;
        if (res == 0) {
            if (!te.interface_resolved) {
                te.interface_hash = te.content_merkle;
                te.interface_resolved = true;
            }
        }
        te.state = IncrementalModulePlanEntry::State::FullChecked;
        return res;
    }

    void storeModuleResult(IncrementalModulePlanEntry* plan_entry, LabModule* mod,
                           IncrementalCache& cache, const StreamTeeCapture* capture,
                           size_t stdout_before, size_t stderr_before,
                           std::string_view expected_stdout_delta) {
        if (!plan_entry) return;
        if (plan_entry->state == IncrementalModulePlanEntry::State::Missing) {
            const bool zero_output = capture &&
                    stdoutDeltaIsOnlyModuleLine(capture, stdout_before, expected_stdout_delta) &&
                    capture->stderr_bytes.size() == stderr_before;
            if (zero_output && plan_entry->interface_resolved &&
                plan_entry->package_ready && plan_entry->package.cacheable &&
                plan_entry->cache_eligible && !mod->types_only) {
                chem::cache::ModuleCheckRecord rec;
                rec.interface_hash = plan_entry->interface_hash;
                rec.can_materialize_decls = plan_entry->package.can_materialize_decls;
                if (cache.storeModule(plan_entry->check_key, rec)) {
                    plan_entry->record = rec;
                    plan_entry->has_record = true;
                }
            }
            if (!plan_entry->interface_resolved) {
                plan_entry->interface_hash = plan_entry->content_merkle;
                plan_entry->interface_resolved = true;
            }
            plan_entry->state = IncrementalModulePlanEntry::State::FullChecked;
        } else if (plan_entry->state == IncrementalModulePlanEntry::State::Unresolved) {
            if (!plan_entry->interface_resolved) {
                plan_entry->interface_hash = plan_entry->content_merkle;
                plan_entry->interface_resolved = true;
            }
            plan_entry->state = IncrementalModulePlanEntry::State::FullChecked;
        }
    }

private:
    BuiltJobKey& key_;
    std::unordered_map<LabModule*, size_t>& plan_by_module_;
    std::unordered_map<std::string, size_t>& plan_by_id_;
    ASTProcessor& processor_;
    ctpl::thread_pool& pool_;
    ASTAllocator* file_allocator_;
    ASTAllocator* mod_allocator_;
    bool clear_mod_allocator_;
    std::function<int(LabModule*)> full_check_fn_;
    std::unordered_set<LabModule*> materialize_stack_;
};

/** Sidecar next to build.lab.o recording content key + object checksum. */
bool validateBuildLabObjectCache(const std::string& obj_path, const std::string& sidecar_path,
                                 const Hash256& expected_key) {
    std::string sidecar;
    if (!chem::cache::readFileBytes(sidecar_path, sidecar)) return false;
    std::string key_hex = sidecar;
    std::string obj_hex;
    const std::string prefix = "chem-buildlab-v1 key=";
    if (key_hex.rfind(prefix, 0) != 0) return false;
    key_hex = key_hex.substr(prefix.size());
    auto first_nl = key_hex.find('\n');
    if (first_nl == std::string::npos) return false;
    const std::string rest = key_hex.substr(first_nl + 1);
    key_hex = key_hex.substr(0, first_nl);
    const std::string obj_prefix = "obj_sha256=";
    if (rest.rfind(obj_prefix, 0) != 0) return false;
    obj_hex = rest.substr(obj_prefix.size());
    while (!obj_hex.empty() && (obj_hex.back() == '\n' || obj_hex.back() == '\r')) obj_hex.pop_back();
    if (key_hex != expected_key.hex()) return false;
    if (obj_hex.size() != 64) return false;
    bool ok = false;
    const Hash256 actual = chem::cache::hashFile(obj_path, &ok);
    if (!ok) return false;
    return actual.hex() == obj_hex;
}

bool writeBuildLabObjectCacheSidecar(const std::string& obj_path, const std::string& sidecar_path,
                                     const Hash256& key) {
    bool ok = false;
    const Hash256 obj_hash = chem::cache::hashFile(obj_path, &ok);
    if (!ok) return false;
    const std::string body = "chem-buildlab-v1 key=" + key.hex() + "\nobj_sha256=" + obj_hash.hex() + "\n";
    return chem::cache::atomicWriteFile(sidecar_path, body);
}

} // namespace

/**
 * TinyCC installs its own vectored exception handler when a JIT state is
 * prepared, and vectored handlers run last-installed-first. Re-register the
 * compiler's fault reporter right before calling into JIT-hosted code so a fault
 * is reported with a stack instead of exiting through TinyCC's handler. It is a
 * no-op unless the build enables CHEM_DEBUG_FAULT_REPORT (utils/FaultReporter.h).
 */
static void prepare_jit_fault_reporting() {
    chem::fault_reporter::refresh();
}

TCCMode to_tcc_mode(OutputMode mode, bool debug_info) {
    if(debug_info) {
        switch(mode) {
            case OutputMode::DebugComplete:
                return TCCMode::DebugComplete;
            default:
                return TCCMode::Debug;
        }
    }
    switch(mode) {
        case OutputMode::Debug:
        case OutputMode::DebugQuick:
            return TCCMode::Debug;
        case OutputMode::DebugComplete:
            return TCCMode::DebugComplete;
        case OutputMode::ReleaseFast:
        case OutputMode::ReleaseSmall:
        case OutputMode::ReleaseSafe:
            return TCCMode::None;
        default:
            return TCCMode::None;
    }
}

inline TCCMode to_tcc_mode(LabBuildCompilerOptions* options) {
    return to_tcc_mode(options->out_mode, options->debug_info);
}

static bool is_app_build_func(FunctionDeclaration* found) {
    if(found->returnType->kind() == BaseTypeKind::Pointer) {
        auto child_type = found->returnType->known_child_type();
        if(child_type->linked_name() == "LabJob") {
            return true;
        }
    }
    return false;
}

static bool verify_lib_build_func_type(FunctionDeclaration* found, const std::string& abs_path) {
    if(found->returnType->kind() == BaseTypeKind::Pointer) {
        auto child_type = found->returnType->known_child_type();
        if(child_type->linked_name() == "Module") {
            return true;
        }
    }
    std::cerr << "[lab] lab file at " << abs_path << " is a library, so it's build method's signature should return a Module*" << std::endl;
    return false;
}

static bool verify_app_build_func_type(FunctionDeclaration* found, const std::string& abs_path) {
    if(found->returnType->kind() != BaseTypeKind::Void) {
        std::cerr << "[lab] the root .lab file at " << abs_path << " provided to compiler should use a void return type in it's build method" << std::endl;
        return false;
    }
    return true;
}

void recursive_dedupe(LabModule* file, std::unordered_map<std::string, bool>& imported, std::vector<LabModule*>& flat_map) {
    for(auto& nested : file->get_dependencies()) {
        recursive_dedupe(nested.module, imported, flat_map);
    }
    // keyed by scope:name rather than by pointer: the same logical module can be
    // reachable through multiple LabModule instances (its chemical.mod and its
    // generated build.lab), and processing both parses every source twice and
    // produces duplicate generic instantiations with colliding mangled names.
    auto key = file->format(':');
    auto found = imported.find(key);
    if(found == imported.end()) {
        imported[key] = true;
        flat_map.emplace_back(file);
    }
}

/**
 * same as above, only it operates on multiple modules, it de-dupes the dependencies modules
 * of the given list of modules and also sorts them
 */
std::vector<LabModule*> flatten_dedupe_sorted(const std::vector<ModuleDependency>& dependencies) {
    std::vector<LabModule*> new_modules;
    std::unordered_map<std::string, bool> imported;
    for(auto& dep : dependencies) {
        recursive_dedupe(dep.module, imported, new_modules);
    }
    return new_modules;
}

/**
 * The mangled-name prefix every runtime symbol of a module starts with. It is
 * exactly the module scope the name mangler writes (`scope_name_` when a scope
 * is present, then `module_name_`). Derived from the record, never hardcoded.
 */
static std::string module_symbol_prefix(LabModule* mod) {
    std::string prefix = LabModule::format(mod->scope_name.to_chem_view(), mod->name.to_chem_view(), '_');
    prefix.push_back('_');
    return prefix;
}

/**
 * The diagnostic for a call into a declarations-only (client-only host) module.
 * It names the module and the module's `host`, so the caller knows both why the
 * symbol is unavailable and where the call belongs.
 */
static std::string declarations_only_reason(LabModule* mod) {
    std::string reason = "module '";
    reason += mod->format(':');
    reason += "' declares host '";
    // The module record stores the integer ABI; spell it for the diagnostic.
    reason += mod->options.host == 1 ? "js" : (mod->options.host == 2 ? "native" : "any");
    reason += "' and is declarations-only on this target (client-only); "
              "call it from a 'client' module, not from server/shared code";
    return reason;
}

/**
 * The identity of the types-only set, recorded next to the job's object file.
 * The set is part of the cache key: adding/removing a declarations-only module
 * must invalidate the cached job object, because the set decides which objects
 * are linked.
 */
static std::string types_only_identity(const std::vector<LabModule*>& modules) {
    std::vector<std::string> names;
    for (auto* mod : modules) {
        if (mod->types_only) names.push_back(mod->format(':'));
    }
    std::sort(names.begin(), names.end());
    std::string out;
    for (const auto& name : names) {
        out += name;
        out.push_back('\n');
    }
    return out;
}

static bool types_only_identity_matches(const std::string& path, const std::string& current) {
    std::ifstream in(path, std::ios::binary);
    if (!in.is_open()) return false;
    std::string existing((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
    return existing == current;
}

void LabBuildCompiler::mark_declaration_only_modules(LabJob* job) {
    auto dependencies = flatten_dedupe_sorted(job->dependencies);
    for (auto* mod : dependencies) {
        mod->types_only = false;
    }
    // A JS-backend job implements every host; a C/LLVM job implements only
    // native code. Do not key this on whether an indexer is registered: a plain
    // native build that imports a JavaScript host module must still work.
    if (job->target_data.js) {
        return;
    }
    for (auto* mod : dependencies) {
        if (mod->options.host == 1) {
            mod->types_only = true;
            if (options->verbose) {
                std::cout << "[lab] module '" << mod->format()
                          << "' declares host 'js' and is declarations-only on this job"
                          << std::endl;
            }
        }
    }
}

/**
 * Publish the declarations-only modules' mangled-name prefixes to MIR. Both
 * emitters refuse a call/function address/global address into one of them at
 * the caller's site, so the mistake is a translation diagnostic in the calling
 * module instead of an undefined symbol at link time.
 */
static void collect_declarations_only_symbols(const std::vector<LabModule*>& dependencies,
                                             ASTProcessor& processor) {
    for (auto* mod : dependencies) {
        if (!mod->types_only) continue;
        processor.unavailable_symbols.emplace_back(module_symbol_prefix(mod),
                                                   declarations_only_reason(mod));
    }
}

/**
 * this should be used in each job, so children of each module are calculated again
 */
void zero_out_cached_children(std::vector<LabModule*>& mods) {
    for(const auto mod : mods) {
        mod->children = nullptr;
    }
}

/**
 * constructor
 */
LabBuildCompiler::LabBuildCompiler(
    LocationManager& loc_man,
    CompilerBinder& binder,
    LabBuildCompilerOptions* options,
    int nThreads
) : path_handler(options->exe_path), loc_man(loc_man), binder(binder), options(options), pool(nThreads),
    global_allocator(100000 /** 100 kb**/), type_builder(global_allocator) {

}

LabBuildCompiler::LabBuildCompiler(
        LocationManager& loc_man,
        CompilerBinder& binder,
        LabBuildCompilerOptions *options
) : LabBuildCompiler(loc_man, binder, options, (int) std::thread::hardware_concurrency())
{

}

void LabBuildCompiler::clearBuildScriptHashes() {
    build_script_hashes_.clear();
}

void LabBuildCompiler::recordBuildScriptFile(const std::string& path) {
    if (path.empty() || build_script_hashes_.find(path) != build_script_hashes_.end()) {
        return;
    }
    bool ok = false;
    const Hash256 hash = chem::cache::hashFile(path, &ok);
    // Record failures as an explicit domain-separated marker so an
    // unreadable/changed build script still invalidates any cached object.
    build_script_hashes_[path] = ok ? hash : Hash256::of("build-script-missing", path);
}

const chem::cache::CompilerIdentity& LabBuildCompiler::incrementalCompilerIdentity() {
    if (!compiler_identity_valid_) {
        compiler_identity_ = chem::cache::computeCompilerIdentity(options->exe_path);
        compiler_identity_valid_ = true;
    }
    return compiler_identity_;
}

int LabBuildCompiler::do_job(LabJob* job) {

    // switch the mode to current job's mode
    auto previous_mode = options->out_mode;
    options->out_mode = job->mode;
    const bool previous_check_only = options->check_only;
    options->check_only = job->attrs.check_only;

    const auto bm = options->benchmark;
    current_job = job;

    // the core nodes (and the implementations index) may still point into an
    // allocator that has already been cleared - most notably the build.lab/chemical.mod
    // compilation performed before the user jobs run, which populates them while
    // compiling its own `core` dependency and frees that memory right after.
    // Linked nodes are always re-populated while this job processes its dependency
    // modules (the `core` module links them in sym_res_module), so clear them here
    // to avoid dereferencing dangling pointers on a fresh job.
    coreNodes.clear();
    implsIndex.clear();

    // ensure test resources are available in testing environment
    if(job->target_data.test) {
        controller.ensure_test_resources();
    }

    // benchmark
    BenchmarkResults bm_res;
    if(bm) {
        bm_res.benchmark_begin();
    }

    job->status = LabJobStatus::Launched;

    // JobBegin: let every loaded plugin reset its per-job state and record the
    // job's side before any module of the job is processed. A plugin that is not
    // loaded has no hook, so this is a no-op for it.
    for (auto& hook : binder.hooks_) {
        if (hook.first.type == CBIFunctionType::JobBegin) {
            reinterpret_cast<JobBeginFunc>(hook.second)(job);
        }
    }

    int return_int = 0;
    switch(job->type) {
        case LabJobType::Executable:
            return_int = do_executable_job(job);
            break;
        case LabJobType::JITExecutable:
            return_int = process_modules(job);
            break;
        case LabJobType::Library:
            return_int = do_library_job(job);
            break;
        case LabJobType::ToCTranslation:
        case LabJobType::ProcessingOnly:
        case LabJobType::Intermediate:
        case LabJobType::CBI:
            return_int = process_modules(job);
            break;
        case LabJobType::ToChemicalTranslation:
            return_int = do_to_chemical_job(job);
            break;
        case LabJobType::Interpretation:
            return_int = do_interpretation_job(job);
            break;
    }
    if(job->status == LabJobStatus::Launched) {
        if(return_int == 0) {
            job->status = LabJobStatus::Success;
        } else {
            job->status = LabJobStatus::Failure;
        }
    }

    // end and print the benchmark for module
    if(bm) {
        bm_res.benchmark_end();
        ASTProcessor::print_benchmarks(std::cout, "bm:job", job->name.to_view(), &bm_res);
    }

    // every job has its output mode
    // however we access output mode from options mostly
    options->out_mode = previous_mode;
    options->check_only = previous_check_only;

    // very important
    // annotation controller can collect top level nodes
    // the use has ended
    controller.clear_marked_or_collected();
    coreNodes.clear();
    implsIndex.clear();

    // finally return the status
    return return_int;
}

typedef void(*ImportCycleHandler)(void* data_ptr, std::vector<unsigned int>& parents, ASTFileResult* imported_file, ASTFileResult* parent, bool direct);

void check_imports_for_cycles(void* data_ptr, ASTFileResult* parent_file, std::vector<unsigned int>& parents, ImportCycleHandler handler) {
    auto end_size = parents.size();
    for(auto& importedFile : parent_file->imports) {
        const auto imported = importedFile.result;
        // checking for direct cyclic dependency a imports a
        if(imported->file_id == parent_file->file_id) {
            // found direct cyclic dependency
            handler(data_ptr, parents, imported, parent_file, true);
        } else {
            // clear the parents after end_itr so sibling import trees don't conflict
            parents.erase(parents.begin() + end_size, parents.end());
            // check file against all parents to find indirect cycling dependencies
            bool has_indirect_dep = false;
            for(const auto id : parents) {
                if(imported->file_id == id) {
                    // found cycling dependency
                    handler(data_ptr, parents, imported, parent_file, false);
                    has_indirect_dep = true;
                }
            }
            // add parent file so it get's checked in nested tree
            parents.emplace_back(parent_file->file_id);
            // cycle may exist in imports of this file
            if(!has_indirect_dep) {
                // only check in this file's imports if there's no cycle otherwise stackoverflow in this function
                check_imports_for_cycles(data_ptr, imported, parents, handler);
            }
        }
    }
}

void check_imports_for_cycles(void* data_ptr, const std::span<ASTFileResult*>& files, ImportCycleHandler handler) {
    std::vector<unsigned int> parents;
    parents.reserve(16);
    for(const auto file : files) {
        parents.clear();
        check_imports_for_cycles(data_ptr, file, parents, handler);
    }
}

struct ImportCycleCheckResult {

    bool has_cyclic_dependencies;

    LocationManager& loc_man;

};

void check_imports_for_cycles(ImportCycleCheckResult& out, const std::span<ASTFileResult*>& module_files) {
    check_imports_for_cycles(&out, module_files, [](void* data_ptr, std::vector<unsigned int>& parents, ASTFileResult* imported_file, ASTFileResult* parent_file, bool direct){
        const auto holder = (ImportCycleCheckResult*) data_ptr;
        auto& locMan = holder->loc_man;
        holder->has_cyclic_dependencies = true;
        const auto file_path = parent_file->abs_path;
        std::cerr << rang::fg::red << "Cyclic dependency detected, file '" << file_path << "' imported by '" << imported_file->abs_path << "'" << rang::fg::reset << std::endl;
        if(!direct) {
            int i = parents.size() - 1;
            while(i >= 0) {
                const auto next = locMan.getPathForFileId(parents[i]);
                std::cerr << rang::fg::red << "which is imported by '" << next << "'" << rang::fg::reset << std::endl;
                i--;
            }
        }
    });
}

// the ast file result
void flatten(std::vector<ASTFileResult*>& flat_out, std::unordered_map<ASTFileResult*, bool>& done_files, ASTFileResult* single_file) {
    for(auto& file : single_file->imports) {
        flatten(flat_out, done_files, file.result);
    }
    auto found = done_files.find(single_file);
    if(found == done_files.end()) {
        done_files[single_file] = true;
        flat_out.emplace_back(single_file);
    }
}

std::vector<ASTFileResult*> flatten(const std::span<ASTFileResult*>& files) {
    std::vector<ASTFileResult*> flat_out;
    std::unordered_map<ASTFileResult*, bool> done_files;
    for(auto file : files) {
        flatten(flat_out, done_files, file);
    }
    return flat_out;
}

namespace fs = std::filesystem;

bool determine_change_in_files(LabBuildCompiler* compiler, LabModule* mod, const std::string& mod_timestamp_file) {

    auto& direct_files = mod->direct_files;
    const auto verbose = compiler->options->verbose;
    const auto caching = compiler->options->is_caching_enabled;

    if(verbose) {
        std::cout << "[lab] " << "checking if module " << mod->scope_name << ':' << mod->name << " has changed" << std::endl;
    }

    if(mod->type == LabModuleType::CFile || mod->type == LabModuleType::CPPFile) {

        std::vector<std::string_view> paths;
        for(auto& path : mod->paths) {
            paths.emplace_back(path.to_view());
        }

        // let's check if module timestamp file exists and is valid (files haven't changed)
        if (compare_mod_timestamp(paths, mod_timestamp_file, compiler->options->out_mode)) {

            if (verbose) {

                std::cout << "[lab] " << "found valid module timestamp file at '" << mod_timestamp_file << "'" << std::endl;

            }

            return false;

        } else if (verbose) {

            std::cout << "[lab] " << "couldn't find module timestamp file at '" << mod_timestamp_file << "' or it's not valid since files have changed" << std::endl;

        }

    } else {

        // let's check if module timestamp file exists and is valid (files haven't changed)
        if (compare_mod_timestamp(direct_files, mod_timestamp_file, compiler->options->out_mode)) {

            if (verbose) {

                std::cout << "[lab] " << "found valid module timestamp file at '" << mod_timestamp_file << "'" << std::endl;

            }

            return false;

        } else if (verbose) {

            std::cout << "[lab] " << "couldn't find module timestamp file at '" << mod_timestamp_file << "' or it's not valid since files have changed" << std::endl;

        }

    }

    return true;

}

std::string get_mod_dir(LabJob* job, LabModule* mod) {
    auto dir = std::string("modules/");
    LabModule::format(dir, mod->scope_name.to_chem_view(), mod->name.to_chem_view(), '.');
    return resolve_rel_child_path_str(job->build_dir.to_view(), dir);
}

std::string get_mod_timestamp_path(const std::string_view& build_dir, LabModule* mod, bool use_tcc) {
    auto f = mod->format('.');
    f.append(use_tcc ? "/timestamp_tcc.dat" : "/timestamp.dat");
    return resolve_rel_child_path_str(build_dir, f);
}

std::string get_partial_c_path(const std::string_view& build_dir, LabModule* mod) {
    auto f = mod->format('.');
    f.append("/partial.2c.c");
    return resolve_rel_child_path_str(build_dir, f);
}

std::string get_partial_h_path(const std::string_view& build_dir, LabModule* mod) {
    auto f = mod->format('.');
    f.append("/partial.2h.c");
    return resolve_rel_child_path_str(build_dir, f);
}

std::string get_translated_c_path(const std::string_view& build_dir, LabModule* mod) {
    auto f = mod->format('.');
    f.append("/Translated.c");
    return resolve_rel_child_path_str(build_dir, f);
}

// ---------------------------------------------------------------------------
// instantiation-name records
// ---------------------------------------------------------------------------
// A module's cached translation (its partial C, or its per-module object) *owns*
// the definitions it wrote: which module emits `vector<u8>::push` is decided by
// the job-wide `mir::MIREmissionRegistry`. A module served from cache therefore
// has to re-claim the names it emitted last time, or a module translated in the
// same build writes a second definition of every instantiation both reach.
//
// The record lives next to the cached artifact. A cache entry without one is not
// usable (it predates content-derived instantiation names, or was written by a
// compiler that did not record them), so the module is translated once more —
// which is also how a cache from an older compiler is retired.

std::string get_module_names_path(const std::string_view& build_dir, LabModule* mod) {
    auto f = mod->format('.');
    f.append("/inst.names");
    return resolve_rel_child_path_str(build_dir, f);
}

bool write_module_names(const std::string& path, const std::vector<std::string>& types,
                        const std::vector<std::string>& symbols) {
    std::string text("chem-instantiation-names 1\n");
    for (const auto& name : types) {
        text += "T ";
        text += name;
        text += '\n';
    }
    for (const auto& name : symbols) {
        text += "S ";
        text += name;
        text += '\n';
    }
    writeToFile(path, text);
    return true;
}

/** Claim the names a cached module emitted. False when there is no usable record. */
bool load_module_names(const std::string& path, mir::MIREmissionRegistry& registry) {
    std::ifstream in(path);
    if (!in.is_open()) return false;
    std::string line;
    if (!std::getline(in, line) || line != "chem-instantiation-names 1") return false;
    while (std::getline(in, line)) {
        if (line.size() < 3 || line[1] != ' ') continue;
        const std::string_view name(line.data() + 2, line.size() - 2);
        if (line[0] == 'T') {
            registry.load_type(name);
        } else if (line[0] == 'S') {
            registry.load_symbol(name);
        }
    }
    return true;
}

/** Record the names this module just emitted (call once, after implementing it). */
void save_module_names(ASTProcessor& processor, const std::string_view& build_dir, LabModule* mod) {
    std::vector<std::string> types;
    std::vector<std::string> symbols;
    processor.mir_emission_registry.take_module_names(types, symbols);
    write_module_names(get_module_names_path(build_dir, mod), types, symbols);
}

bool has_module_changed_recursive(LabBuildCompiler* compiler, LabModule* module, const std::string& build_dir, bool use_tcc, bool is_single_file) {
    const auto verbose = compiler->options->verbose;
    if(use_tcc && module->type == LabModuleType::CPPFile) {
        // since cpp file modules are skipped in tiny cc build
        // so we will ignore and assume it hasn't changed
        return false;
    }
    if(use_tcc && module->type != LabModuleType::CFile && is_single_file) {
        // asked to check the partial c file
        auto partial_c = get_partial_c_path(build_dir, module);
        if(!fs::exists(partial_c)) {
            if (verbose) {
                std::cout << "[lab] " << "couldn't find partial c file at '" << partial_c << "' for module '" << *module << std::endl;
            }
            return true;
        } else {
            if(verbose) {
                std::cout << "[lab] " << "found cached partial c at '" << partial_c << "'" << std::endl;
            }
        }
    } else {
        // asked to check the object file
        if (!fs::exists(module->object_path.to_view())) {
            if (verbose) {
                std::cout << "[lab] " << "couldn't find cached object file at '" << module->object_path << "' for module '" << *module << std::endl;
            }
            return true;
        } else {
            if (verbose) {
                std::cout << "[lab] " << "found cached object file at '" << module->object_path << "'" << std::endl;
            }
        }
    }
    bool has_deps_changed = false;
    for(auto& dep : module->dependencies) {
        if(has_module_changed_recursive(compiler, dep.module, build_dir, use_tcc, is_single_file)) {
            has_deps_changed = true;
        }
    }
    if(has_deps_changed) {
        module->has_changed = true;
        return true;
    }
    if(module->has_changed.has_value()) {
        return module->has_changed.value();
    }
    auto mod_timestamp_file = get_mod_timestamp_path(build_dir, module, use_tcc);
    const auto has_changed = determine_change_in_files(compiler, module, mod_timestamp_file);
    module->has_changed = has_changed;
    return has_changed;
}

bool has_module_changed(LabBuildCompiler* compiler, LabModule* module, const std::string& build_dir, bool use_tcc, bool is_single_file) {
    const auto caching = compiler->options->is_caching_enabled;
    const auto verbose = compiler->options->verbose;
    if(!caching) {
        if(verbose) {
            std::cout << "[lab] " << "skipping cache use, caching disabled" << std::endl;
        }
        return true;
    }
    return has_module_changed_recursive(compiler, module, build_dir, use_tcc, is_single_file);
}

bool determine_if_files_have_changed(LabBuildCompiler* compiler, const std::vector<ASTFileResult*>& files, const std::string_view& object_path, const std::string& mod_timestamp_file) {

    const auto verbose = compiler->options->verbose;

    if(fs::exists(object_path)) {

        if (verbose) {
            std::cout << "[lab] " << "found cached object file '" << object_path << "'" << std::endl;
        }

        // let's check if module timestamp file exists and is valid (files haven't changed)
        if (compare_mod_timestamp(files, mod_timestamp_file, compiler->options->out_mode)) {

            if (verbose) {

                std::cout << "[lab] " << "found valid module timestamp file at '" << mod_timestamp_file << "'" << std::endl;

            }

            return false;

        } else if (verbose) {

            std::cout << "[lab] " << "couldn't find module timestamp file at '" << mod_timestamp_file << "' or it's not valid since files have changed" << std::endl;

        }

    } else if(verbose) {

        std::cout << "[lab] " << "couldn't find cached object file at '" << object_path << std::endl;

    }

    return true;

}

void set_defined_declarations(ASTNode* node) {
    switch(node->kind()) {
        case ASTNodeKind::NamespaceDecl:{
            const auto ns = node->as_namespace_unsafe();
            for(const auto child : ns->nodes) {
                set_defined_declarations(child);
            }
            break;
        }
        case ASTNodeKind::IfStmt: {
            const auto stmt = node->as_if_stmt_unsafe();
            if(stmt->computed_scope.has_value()) {
                const auto scope = stmt->computed_scope.value();
                if(scope) {
                    for(const auto child : scope->nodes) {
                        set_defined_declarations(child);
                    }
                }
            }
            break;
        }
        case ASTNodeKind::StructDecl:{
            const auto decl = node->as_struct_def_unsafe();
            decl->has_declared = true;
            break;
        }
        case ASTNodeKind::UnionDecl:{
            const auto decl = node->as_union_def_unsafe();
            decl->has_declared = true;
            break;
        }
        case ASTNodeKind::VariantDecl:{
            const auto decl = node->as_variant_def_unsafe();
            decl->has_declared = true;
            break;
        }
        case ASTNodeKind::InterfaceDecl: {
            const auto decl = node->as_interface_def_unsafe();
            decl->has_declared = true;
            break;
        }
        case ASTNodeKind::TypealiasStmt: {
            const auto decl = node->as_typealias_unsafe();
            decl->has_declared = true;
            break;
        }
        default:
            break;
    }
}


void set_generated_instantiations(ASTNode* node) {
    switch(node->kind()) {
        case ASTNodeKind::GenericFuncDecl: {
            const auto func = node->as_gen_func_decl_unsafe();
            func->total_bodied_instantiations = func->instantiations.size();
            break;
        }
        case ASTNodeKind::NamespaceDecl:{
            const auto ns = node->as_namespace_unsafe();
            for(const auto child : ns->nodes) {
                set_generated_instantiations(child);
            }
            break;
        }
        case ASTNodeKind::InterfaceDecl: {
            // interfaces generate vtables for structs
            const auto interface = node->as_interface_def_unsafe();
            // indicate vtables have been generated
            for(const auto user : interface->users) {
                interface->vtable_pointers[user] = true;
            }
            break;
        }
        case ASTNodeKind::IfStmt: {
            const auto stmt = node->as_if_stmt_unsafe();
            if(stmt->computed_scope.has_value()) {
                const auto scope = stmt->computed_scope.value();
                if(scope) {
                    for(const auto child : scope->nodes) {
                        set_generated_instantiations(child);
                    }
                }
            }
            break;
        }
        case ASTNodeKind::GenericStructDecl:{
            const auto decl = node->as_gen_struct_def_unsafe();
            const auto size = decl->instantiations.size();
            decl->total_declared_instantiations = size;
            decl->total_bodied_instantiations = size;
            break;
        }
        case ASTNodeKind::GenericUnionDecl:{
            const auto decl = node->as_gen_union_decl_unsafe();
            const auto size = decl->instantiations.size();
            decl->total_declared_instantiations = size;
            decl->total_bodied_instantiations = size;
            break;
        }
        case ASTNodeKind::GenericInterfaceDecl:{
            const auto decl = node->as_gen_interface_decl_unsafe();
            const auto size = decl->instantiations.size();
            for(const auto inst : decl->instantiations) {
                set_generated_instantiations(inst);
            }
            decl->total_declared_instantiations = size;
            decl->total_bodied_instantiations = size;
            break;
        }
        case ASTNodeKind::GenericVariantDecl:{
            const auto decl = node->as_gen_variant_decl_unsafe();
            const auto size = decl->instantiations.size();
            decl->total_declared_instantiations = size;
            decl->total_bodied_instantiations = size;
            break;
        }
        default:
            break;
    }
}

void process_cached_module(ASTProcessor& processor, std::vector<ASTFileMetaData>& files, bool is_tcc) {
    for(const auto& file : files) {
        auto& nodes = file.result->unit.scope.body.nodes;
        if(is_tcc) {
            for(const auto node : nodes) {
                set_generated_instantiations(node);
                set_defined_declarations(node);
            }
        } else {
            for(const auto node : nodes) {
                set_generated_instantiations(node);
            }
        }
    }
    if(is_tcc) {
        // the generic instantiations this module registered during symbol resolution
        // were emitted into the module's cached c (partial file). They don't belong to
        // any of the module's files, so the loop above never reaches them. Mark them
        // as generated/declared here, otherwise a dependent module that references one
        // of them re-emits the same struct/union/variant definition (which c rejects
        // with 'struct/union/enum already defined' in the concatenated translation unit).
        for(const auto node : processor.container.get_current_module_instantiations()) {
            set_generated_instantiations(node);
            set_defined_declarations(node);
        }
    }
}

void remove_non_public_nodes(ASTProcessor& processor, std::vector<ASTFileMetaData>& module_files) {
    // going over each file in the module, to remove non-public nodes
    // so when we declare the nodes in other module, we don't consider non-public nodes
    // because non-public nodes are only present in the module allocator which will be cleared
    for(const auto& file : module_files) {
        file.result->unit.scope.body.make_exportable();
    }
}

// this is the single function used for compilation of c
// it handles files or in memory c program
// it also can switch between clang and tiny cc based on user options
int compile_c_to_obj_w_opts(const std::string& out_c_path, const std::string_view& program, const std::string& obj_path, const std::string_view& target_triple, LabBuildCompilerOptions* options, bool use_clang, bool emit_c) {

#ifdef COMPILER_BUILD
    // check if user wants to compile the c code via clang compiler
    if (use_clang) {
        if (!emit_c) writeToFile(out_c_path, program);
        const auto compile_result = compile_c_file_to_object(out_c_path, obj_path, options->exe_path, options->resources_path, target_triple, {}, options->debug_info || is_debug_or_compl(options->out_mode));
        if (compile_result != 0) {
            std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "couldn't build c program using clang, written at " << out_c_path << std::endl;
            return compile_result;
        }
        return 0;
    }
#endif

    // The tcc backend writes no instrumentation: it compiles and links the
    // program itself, so a sanitizer flag here would produce a perfectly normal
    // binary that merely looks sanitized. A data race then goes unreported and
    // the build is read as "clean", which is worse than not offering the flag.
    // Fail instead of linking a false negative.
    if (options->sanitizers != SanitizerType::None) {
        std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset
                  << "--sanitize/--tsan are implemented only by the clang backend; "
                     "the tcc backend would instrument nothing and produce an "
                     "uninstrumented binary. Rebuild with --use-clang, or pass "
                     "--emit-c and compile the generated C with a system compiler "
                     "(-fsanitize=thread / -fsanitize=address)." << std::endl;
        return 1;
    }

    // compiling the entire C to a single object file
    int compile_c_result;
    if (emit_c) {
        compile_c_result = compile_adding_file(options->exe_path.data(), out_c_path.data(), obj_path.data(), false, options->benchmark, to_tcc_mode(options), {});
    } else {
        compile_c_result = compile_c_string(options->exe_path.data(), program.data(), obj_path, false, options->benchmark, to_tcc_mode(options));
    }
    if (compile_c_result != 0) {
        if (!emit_c) writeToFile(out_c_path, program);
        std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "couldn't build c program due to error in translation, written at " << out_c_path << std::endl;
        return compile_c_result;
    }

    return 0;
}

int LabBuildCompiler::process_module_tcc_bm(
        LabModule* mod,
        ASTProcessor& processor,
        CTranslationContext& c_visitor,
        LabJob* job,
        const std::string_view& build_dir,
        bool single_file,
        bool use_clang,
        bool emit_c
) {

    const auto bm_mod = options->benchmark_modules;

    // benchmark for the module compilation
    BenchmarkResults bm;

    if(bm_mod) {
        bm.benchmark_begin();
    }

    // the actual translation happens here
    const auto result = process_module_tcc(mod, processor, c_visitor, job, build_dir, single_file, use_clang, emit_c);
    if(result != 0) {
        return result;
    }

    // end and print the benchmark for module
    if(bm_mod) {
        bm.benchmark_end();
        // printing the benchmark
        ASTProcessor::print_benchmarks(std::cout, "bm:module", mod->format(), &bm);
    }

    return 0;

}

int LabBuildCompiler::process_module_tcc(
        LabModule* mod,
        ASTProcessor& processor,
        CTranslationContext& c_visitor,
        LabJob* job,
        const std::string_view& build_dir,
        bool single_file,
        bool use_clang,
        bool emit_c
) {

    // variables
    const auto caching = options->is_caching_enabled;
    const auto verbose = options->verbose;
    const bool is_use_obj_format = options->use_mod_obj_format;
    const auto target_triple = job->target_triple.to_view();

    auto& resolver = *processor.resolver;

    // direct files are stored inside the module
    auto& direct_files = mod->direct_files;

    if(verbose) {
        std::cout << "[lab] " << "parsing the module '" << *mod << '\'' << std::endl;
    }

    // this would import these direct files (lex and parse), into the module files
    // the module files will have imports, any file imported (from this module or external module will be included)
    const auto parse_success = processor.import_module_files_direct(pool, direct_files, mod);

    // return failure if parse failed
    if(!parse_success) {
        if(verbose) {
            std::cout << "[lab] " << "parsing failure in the module " << *mod << std::endl;
        }
        return 1;
    }
    if (incremental_module_context_ && incremental_module_context_->active) {
        auto& stats = chem::cache::globalCacheStats();
        stats.phases_modules_parsed.fetch_add(1, std::memory_order_relaxed);
        stats.phases_files_parsed.fetch_add(direct_files.size(), std::memory_order_relaxed);
    }

    if(verbose) {
        std::cout << "[lab] " << "resolving symbols in the module " << *mod << std::endl;
    }

    // symbol resolve all the files in the module
    const auto sym_res_status = processor.sym_res_module(mod, pool);
    if(sym_res_status != 0) {
        std::cout << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "failure during symbol resolution in the module " << *mod << std::endl;
        return sym_res_status;
    }
    if (incremental_module_context_ && incremental_module_context_->active) {
        chem::cache::globalCacheStats().phases_modules_symres.fetch_add(1, std::memory_order_relaxed);
    }

    // type verify the module
    if(!processor.type_verify_module_parallel(pool, mod)) {
        if(verbose) {
            std::cout << "[lab] " << "failure during type verification in the module " << *mod << std::endl;
        }
        return 1;
    }
    if (incremental_module_context_ && incremental_module_context_->active) {
        chem::cache::globalCacheStats().phases_modules_type_checked.fetch_add(1, std::memory_order_relaxed);
    }

    // check if module has not changed, and use cache appropriately
    // not changed means object file is also present (we make the check when setting the boolean)
    // A declarations-only module has no object of its own (its declarations are
    // emitted into the shared C translation unit), so the object cache must not
    // be consulted for it — a stale object from an earlier full build would
    // otherwise be linked.
    if(!mod->types_only && !processor.container.has_pending_module_instantiations()
       && mod->has_changed.has_value() && !mod->has_changed.value()) {

        bool cache_succeeded = false;

        // A cached translation is only reusable when the definitions it owns are
        // known: the record is written next to the artifact (see
        // `get_module_names_path`). Without it the module is translated again.
        const std::string names_path = get_module_names_path(build_dir, mod);

        // single file means 'are we translating into a single C file ?'
        if (single_file) {

            // append the partial c output to buffered writer
            auto partial_c_out = get_partial_c_path(build_dir, mod);
            if(fs::exists(partial_c_out) && load_module_names(names_path, processor.mir_emission_registry)) {

                if(verbose) {
                    std::cout << "[lab] " << "module " << *mod << " hasn't changed, found '" << partial_c_out << "', skipping compilation" << std::endl;
                }

                // reuse the partial c we generated earlier, since module hasn't changed
                c_visitor.writer.append_file(partial_c_out.c_str());

                // set the variable
                cache_succeeded = true;

            } else {
                if(verbose) {
                    std::cout << "[lab] " << "module " << *mod << " hasn't changed, couldn't reuse partial c '" << partial_c_out << "' (missing artifact or its instantiation-name record)" << std::endl;
                }
            }

        } else {

            // multi file output
            // each module has its own object file, lets locate that object file and use it for caching
            if(fs::exists(mod->object_path.to_view()) && load_module_names(names_path, processor.mir_emission_registry)) {

                if(verbose) {
                    std::cout << "[lab] " << "module " << *mod << " hasn't changed, found '" << mod->object_path << "', skipping compilation" << std::endl;
                }

                // assume it will be linked (process_job_tcc takes acare of that)
                cache_succeeded = true;

            } else {
                if(verbose) {
                    std::cout << "[lab] " << "module " << *mod << " hasn't changed, couldn't reuse object '" << mod->object_path << "' (missing artifact or its instantiation-name record)" << std::endl;
                }
            }

        }

        if (cache_succeeded) {

            if (!single_file) {

                // now we still need declarations of this module, so functions of other modules can be called
                // lets first check declaration file exists, if that exists, reuse that
                // otherwise we must declare the module ourselves
                auto partial_h_out = get_partial_h_path(build_dir, mod);
                if (fs::exists(partial_h_out)) {

                    if(verbose) {
                        std::cout << "[lab] " << "module " << *mod << " hasn't changed, found '" << partial_h_out << "', skipping declaration" << std::endl;
                    }

                    // reuse the partial h we generated earlier, since module hasn't changed
                    c_visitor.writer.append_file(partial_h_out.c_str());

                } else {

                    // declare it ourselves
                    processor.declare_module(c_visitor, mod);

                }

            }

            // this will set all the generic instantiations to generated
            // which means generic decls won't generate those instantiations again
            // it will also set all structs/variants as declared, so they won't be defined twice (in generated c)
            process_cached_module(processor, mod->direct_files, true);

            // clearing current generics (so they won't be generated in next (dependent) module)
            processor.container.clear_current_module_instantiations();

            // removing non public nodes, because these would be disposed when allocator clears
            remove_non_public_nodes(processor, mod->direct_files);

            // disposing data
            mod_allocator->clear();

            // the module hasn't changed
            return 0;
        }

    }

    // Declarations-only module: emit the C declaration section (struct
    // definitions, prototypes, extern declarations) so dependents' translation
    // units can name its types and signatures, but emit no bodies and no object.
    // This is what lets a native server job import a `host = "js"` module for
    // type checking without producing symbols nothing implements.
    if(mod->types_only) {
        if(verbose) {
            std::cout << "[lab] " << "declaring the types-only module '" << mod->format() << "'" << std::endl;
        }
        processor.mir_dedupe_type_definitions = single_file;
        processor.mir_emission_registry.begin_module();
        const auto dec_status = processor.declare_module(c_visitor, mod);
        if (dec_status != 0) {
            std::cout << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "failure during declaration of the types-only module " << *mod << std::endl;
            return dec_status;
        }
        // This module emits no body/object of its own, so instantiations it
        // registered have no owner here. Defer them to the next emitting module
        // instead of dropping them: later modules that reference the same
        // concrete specialization reuse the registered instantiation and would
        // otherwise link against methods nobody emitted.
        processor.container.suspend_current_module_instantiations();
        remove_non_public_nodes(processor, mod->direct_files);
        mod_allocator->clear();
        return 0;
    }

    if(verbose) {
        std::cout << "[lab] " << "compiling module files" << std::endl;
    }

    // the starting point where this module started translating
    const auto start = c_visitor.writer.getPosition();

    // A single C file means every module lands in one translation unit, where a
    // type definition may appear only once (`struct X { ... }` twice is a
    // redefinition). A per-module build gets its own copy in each translation
    // unit. Symbols are deduplicated either way.
    processor.mir_dedupe_type_definitions = single_file;

    // Start this module's ownership journal (also bounds its memory when nothing
    // is cached).
    processor.mir_emission_registry.begin_module();

    // declare the module
    const auto dec_status = processor.declare_module(c_visitor, mod);
    if (dec_status != 0) {
        std::cout << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "failure during translation to c in the module " << *mod << std::endl;
        return dec_status;
    }

    // Declarations-only modules already declared their suspended generic
    // instantiations (their declaration text stays in the shared writer), so
    // adopt them only for the implementation pass now that this module owns
    // their bodies.
    processor.container.adopt_pending_module_instantiations();

    // note starting position of implementation
    // the point where implementations began (the function bodies)
    const auto outImplStart = c_visitor.writer.getPosition();

    // implement the module
    const auto impl_status = processor.implement_module(c_visitor, mod);
    if (impl_status != 0) {
        std::cout << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "failure during translation to c in the module " << *mod << std::endl;
        return impl_status;
    }
    if (incremental_module_context_ && incremental_module_context_->active) {
        if (incremental_module_context_->on_checked) {
            incremental_module_context_->on_checked(mod, processor);
        }
        chem::cache::globalCacheStats().phases_modules_mir_lowered.fetch_add(1, std::memory_order_relaxed);
    }

    // saving assets related to caching
    if(caching) {
        if (single_file) {
            // saving all the c this module wrote in a partial file (for caching)
            // we save partial.2c.c file for caching, we read this next time we compile into a single file
            // if module hasn't changed, we'll just append contents of this file
            auto view = std::string_view(c_visitor.writer.data() + start, c_visitor.writer.size() - start);
            auto partial_c_out = get_partial_c_path(build_dir, mod);
            writeToFile(partial_c_out, view);
        } else {
            // saving only the declarations (no implementation) (for caching)
            // we save partial.2h.c file declarations (header) file, we read this next time we compile into multiple files
            // if module hasn't changed, we'll just append contents of this file
            auto view = std::string_view(c_visitor.writer.data() + start, outImplStart - start);
            auto partial_h_out = get_partial_h_path(build_dir, mod);
            writeToFile(partial_h_out, view);
        }
        // save a mod timestamp
        save_mod_timestamp(direct_files, get_mod_timestamp_path(build_dir, mod, true), options->out_mode);
        // and the names this module now owns, so a later build that reuses the
        // cached artifact can claim them instead of re-emitting the definitions
        save_module_names(processor, build_dir, mod);
    }

    // check if compiling object for each module
    if (!single_file) {
        // we must compile a object file for this module
        const auto c_out_path = get_translated_c_path(build_dir, mod);
        auto finalized = c_visitor.writer.finalized_std_view();
        if (emit_c) writeToFile(c_out_path, finalized);
        const auto compile_result = compile_c_to_obj_w_opts(c_out_path, finalized, mod->object_path.to_std_string(), target_triple, options, use_clang, emit_c);
        c_visitor.writer.un_finalize_unsafely();
        if (compile_result != 0) return compile_result;
        c_visitor.writer.setPositionUnsafely(outImplStart);
    }

    if(verbose) {
        std::cout << "[lab] " << "disposing non-public symbols in the module" << std::endl;
    }

    // removing non public nodes, because these would be disposed when allocator clears
    remove_non_public_nodes(processor, mod->direct_files);

    // disposing data
    mod_allocator->clear();

    return 0;

}

#ifdef COMPILER_BUILD

int LabBuildCompiler::process_module_gen_bm(
        LabModule* mod,
        ASTProcessor& processor,
        Codegen& gen,
        CTranslator& cTranslator,
        LabJob* job,
        const std::string_view& build_dir
) {

    const auto bm_mod = options->benchmark_modules;

    // benchmark for the module compilation
    BenchmarkResults bm;

    if(bm_mod) {
        bm.benchmark_begin();
    }

    // the actual translation happens here
    const auto result = process_module_gen(mod, processor, gen, cTranslator, job, build_dir);
    if(result != 0) {
        return result;
    }

    // end and print the benchmark for module
    if(bm_mod) {
        bm.benchmark_end();
        // printing the benchmark
        ASTProcessor::print_benchmarks(std::cout, "bm:module", mod->format(), &bm);
    }

    return 0;

}

int LabBuildCompiler::process_module_gen(
        LabModule* mod,
        ASTProcessor& processor,
        Codegen& gen,
        CTranslator& cTranslator,
        LabJob* job,
        const std::string_view& build_dir,
        bool print_start_line
) {

    // variables
    const auto caching = options->is_caching_enabled;
    const auto verbose = options->verbose;
    const bool is_use_obj_format = options->use_mod_obj_format;
    auto& resolver = *processor.resolver;
    auto& direct_files = mod->direct_files;

    // this would import these direct files (lex and parse), into the module files
    // the module files will have imports, any file imported (from this module or external module will be included)
    const auto parse_success = processor.import_module_files_direct(pool, direct_files, mod);

    // return failure if parse failed
    if(!parse_success) {
        return 1;
    }
    if (incremental_module_context_ && incremental_module_context_->active) {
        auto& stats = chem::cache::globalCacheStats();
        stats.phases_modules_parsed.fetch_add(1, std::memory_order_relaxed);
        stats.phases_files_parsed.fetch_add(direct_files.size(), std::memory_order_relaxed);
    }

    if (print_start_line) {
        printModuleGenBuildLine(mod, is_use_obj_format);
    }

    // let c translator know that a new module has begin
    // so it can re-declare imported c headers
    cTranslator.module_begin();

    // prepare for code generation of this module
    gen.module_init(mod->scope_name.to_chem_view(), mod->name.to_chem_view());

    // start a module scope in symbol resolver, that we can dispose later
    resolver.module_scope_start();

    // importing c headers of the module before processing files
    if(!mod->headers.empty()) {
        if(verbose) {
            std::cout << "[lab] " << "including c headers for module" << std::endl;
        }
        // args to clang
        std::vector<std::string> args;
        args.emplace_back(options->exe_path);
        for(auto& header: mod->headers) {
            args.emplace_back("-include");
            args.emplace_back(header.to_view());
        }
        args.emplace_back("-x");
        args.emplace_back("c");
#ifdef WIN32
        args.emplace_back("NUL");
#else
        args.emplace_back("/dev/null");
#endif
        // set checking for declarations to false, since this is a new module (so none have been included, we are also using a single invocation)
        // this will improve performance (since it hashes their locations), and reliability (since locations sometimes can't be found)
        auto prev_check = cTranslator.check_decls_across_invocations;
        cTranslator.check_decls_across_invocations = false;
        // translate
        cTranslator.translate(args, options->resources_path.c_str());
        cTranslator.check_decls_across_invocations = prev_check;
        auto& nodes = cTranslator.nodes;
        // symbol resolving c nodes, really fast -- just declaring their id's as less than public specifier
        resolver.import_file(nodes, mod->name.to_std_string() + ":headers", true);
        // The C-header declarations are declared from MIR on demand, exactly like
        // every other `@extern` symbol: when Chemical code references a header
        // function/type, `MIRTypeBuilder`/`intern_function` add it and
        // `mir_function`/`mir_type` emit the LLVM declaration. The legacy AST
        // codegen pass that eagerly declared every node (and the only reachable
        // use of the AST LLVM lowering) is gone. Note this path was LLVM-only and
        // unused in the repo; the C backend never consumed `mod->headers`.
    }

    if(verbose) {
        std::cout << "[lab] " << "resolving symbols in the module" << std::endl;
    }

    // symbol resolve all the files in the module
    const auto sym_res_status = processor.sym_res_module(mod, pool);
    if(sym_res_status != 0) {
        return 1;
    }
    if (incremental_module_context_ && incremental_module_context_->active) {
        chem::cache::globalCacheStats().phases_modules_symres.fetch_add(1, std::memory_order_relaxed);
    }

    // type verify the module
    if(!processor.type_verify_module_parallel(pool, mod)) {
        return 1;
    }
    if (incremental_module_context_ && incremental_module_context_->active) {
        chem::cache::globalCacheStats().phases_modules_type_checked.fetch_add(1, std::memory_order_relaxed);
    }

    // Declarations-only module on the LLVM path: parse, symbol resolve and type
    // check for dependents, but generate no LLVM module/object and therefore no
    // code. Unlike the C path there is no shared declaration writer; a dependent
    // names this module's types through MIR (the AST stays alive for the job).
    if(mod->types_only) {
        if(verbose) {
            std::cout << "[lab] " << "type-checking the types-only module '" << mod->format()
                      << "' (no LLVM emission)" << std::endl;
        }
        // No LLVM emission happens for this module, so generic instantiations
        // it registered have no owner here. Defer them to the next emitting
        // module (which declares and emits their bodies).
        processor.container.suspend_current_module_instantiations();
        pool.wait_idle();
        return 0;
    }

    // check if module has not changed, and use cache appropriately
    // not changed means object file is also present (currently
    // A cached object is only reusable when the definitions it owns are known,
    // so a module translated in this build does not emit a second definition of
    // an instantiation the cached module already owns (see
    // `get_module_names_path`).
    if(!mod->types_only && !processor.container.has_pending_module_instantiations()
       && mod->has_changed.has_value() && !mod->has_changed.value() && !job->attrs.check_only
       && load_module_names(get_module_names_path(build_dir, mod), processor.mir_emission_registry)) {

        if(verbose) {
            std::cout << "[lab] " << "module hasn't changed, processing cached module" << std::endl;
        }

        // this will set all the generic instantiations to generated
        // which means generic decls won't generate those instantiations
        process_cached_module(processor, mod->direct_files, false);
        for(auto& dep : mod->dependencies) {
            process_cached_module(processor, dep.module->direct_files, false);
        }

        // the module was served from cache, so the generic instantiations its symbol
        // resolution registered were already emitted into its object file. Drop them
        // here — otherwise they leak into the next (changed) module, which declares and
        // then generates their bodies. Those nodes are owned by the module allocator
        // that is cleared right below, so the next module ends up code generating freed
        // AST memory (LLVM crashes with an invalid memory access).
        processor.container.clear_current_module_instantiations();

        // removing non public nodes, because these would be disposed when allocator clears
        remove_non_public_nodes(processor, mod->direct_files);

        // Keep the module AST alive until the job allocator is destroyed. The
        // build pool may still have a deferred reader (symres/type-verify) and
        // clearing here turned that into a use-after-free under ASAN.
        pool.wait_idle();

        // the module hasn't changed
        return 0;

    }

    if(verbose) {
        std::cout << "[lab] " << "compiling module files" << std::endl;
    }

    // Start this module's ownership journal (see `save_module_names`).
    processor.mir_emission_registry.begin_module();

    // Adopt generic instantiations first registered by a declarations-only
    // module so this emitting module declares and emits their bodies. LLVM has
    // no shared declaration writer, so adoption happens before compilation.
    processor.container.adopt_pending_module_instantiations();

    // compile the whole module
    const auto compile_status = processor.compile_module(
            gen, mod
    );
    const bool codegen_had_errors = gen.has_errors();
    if (compile_status == 0 && !codegen_had_errors &&
        incremental_module_context_ && incremental_module_context_->active) {
        if (incremental_module_context_->on_checked) {
            incremental_module_context_->on_checked(mod, processor);
        }
        chem::cache::globalCacheStats().phases_modules_mir_lowered.fetch_add(1, std::memory_order_relaxed);
    }
    if(verbose) {
        std::cout << "[lab] " << "disposing non-public symbols in the module" << std::endl;
    }

    // removing non public nodes, because these would be disposed when allocator clears
    remove_non_public_nodes(processor, mod->direct_files);

    // A non-zero status is a translation-phase failure (the same diagnostics the
    // C path surfaces from declare_module/implement_module). The generated
    // module cannot be trusted then, so fail the build even though the AST
    // codegen diagnostics may be empty.
    if(compile_status != 0) {
        std::cerr << rang::fg::red << "error: " << rang::fg::reset << "failure during translation to c in the module " << *mod << std::endl;
        return compile_status;
    }

    if(codegen_had_errors) {
        std::cerr << rang::fg::red << "couldn't perform job due to errors during code generation" << rang::fg::reset << std::endl;
        return 1;
    }

    // Keep the module AST alive until the job allocator is destroyed. Deferred
    // symres/type-verify work (and other modules' references) may still point at
    // it; the per-module clear was a use-after-free under ASAN.
    pool.wait_idle();

    CodegenEmitterOptions emitter_options;
    // emitter options allow to configure type of build (debug or release)
    // configuring the emitter options
    configure_emitter_opts(options->out_mode, &emitter_options);
    if (options->def_lto_on) {
        emitter_options.lto = true;
    }
    if(options->debug_ir) {
        emitter_options.debug_ir = true;
    }
    if (options->def_assertions_on) {
        emitter_options.assertions_on = true;
    }
    if (has_sanitizer(options->sanitizers, SanitizerType::Thread)) {
        emitter_options.sanitizers |= SanitizerType::Thread;
    }

    // which files to emit
    if(!mod->llvm_ir_path.empty()) {
        if(options->debug_ir) {
            if(verbose) {
                std::cout << "[lab] saving debug llvm ir at path '" << mod->llvm_ir_path << '\'' << std::endl;
            }
            gen.save_to_ll_file_for_debugging(mod->llvm_ir_path.data());
        } else {
            emitter_options.ir_path = mod->llvm_ir_path.data();
        }
    }
    if(!mod->asm_path.empty()) {
        emitter_options.asm_path = mod->asm_path.data();
    }
    if(!mod->bitcode_path.empty()) {
        emitter_options.bitcode_path = mod->bitcode_path.data();
    }
    if(!mod->object_path.empty()) {
        emitter_options.obj_path = mod->object_path.data();
    }

    auto& gen_path = is_use_obj_format ? mod->object_path : mod->bitcode_path;
    if(verbose) {
        std::cout << "[lab] emitting the module '" << mod->name << "' at '" << gen_path << '\'' << std::endl;
    }

    // creating a object or bitcode file
    const bool save_result = gen.save_with_options(&emitter_options);
    if(save_result) {
        if(caching && !gen_path.empty()) {
            save_mod_timestamp(direct_files, get_mod_timestamp_path(build_dir, mod, false), options->out_mode);
            // the names this module's object defines, so a later build that reuses
            // the object claims them instead of re-emitting the definitions
            save_module_names(processor, build_dir, mod);
        }
    } else {
        std::cerr << "[lab] failed to emit file '" << gen_path << '\'' << std::endl;
        return 1;
    }

    return 0;

}

#endif

void begin_job_print(LabJob* job) {

    std::cout << rang::bg::blue << rang::fg::black << "[lab] ";
    switch(job->type) {
        case LabJobType::Executable:
            std::cout << "Building executable";
            break;
        case LabJobType::JITExecutable:
            std::cout << "Building JIT executable";
            break;
        case LabJobType::Library:
            std::cout << "Building library";
            break;
        case LabJobType::ToCTranslation:
            std::cout << "Translating to c";
            break;
        case LabJobType::ToChemicalTranslation:
            std::cout << "Translating to chemical";
            break;
        case LabJobType::Interpretation:
            std::cout << "Interpreting";
            break;
        case LabJobType::Intermediate:
            std::cout << "Building intermediate files";
            break;
        case LabJobType::ProcessingOnly:
            std::cout << "Building objects";
            break;
        case LabJobType::CBI:
            std::cout << "Building CBI";
            break;
    }
    if(!job->name.empty()) {
        std::cout << ' ' << '\'' << job->name.data() << '\'';
    }
    if(!job->abs_path.empty()) {
        std::cout << " at path '" << job->abs_path.data() << '\'';
    }
    std::cout << std::endl << rang::bg::reset << rang::fg::reset;

}

void create_or_rebind_container(LabBuildCompiler* compiler, GlobalInterpretScope& global, SymbolResolver& resolver, const TargetData& data) {
    const auto verbose = compiler->options->verbose;
    if(compiler->container) {
        if(verbose) {
            std::cout << "[lab] " << "rebinding comptime methods" << std::endl;
        }
        // bind global container that contains namespaces like std and compiler
        // reusing it, if we created it before
        global.rebind_container(resolver, compiler->container, data);
    } else {
        if(verbose) {
            std::cout << "[lab] " << "creating comptime methods" << std::endl;
        }
        // allow user the compiler (namespace) functions in @comptime
        // we create the new global container here once
        compiler->container = global.create_container(resolver, data);
        if(verbose) {
            std::cout << "[lab] " << "created the global container" << std::endl;
        }
    }
}

static void save_mod_timestamp_from_paths(LabModule* mod, const std::string& mod_timestamp_file, OutputMode mode) {
    std::vector<std::string_view> paths;
    for (auto& path: mod->paths) {
        paths.emplace_back(path.to_view());
    }
    save_mod_timestamp(paths, mod_timestamp_file, mode);
}

int compile_c_or_cpp_module(
    LabBuildCompiler* compiler,
    LabModule* mod,
    const std::string& mod_timestamp_file,
    const std::string_view& target_triple
) {
#ifndef COMPILER_BUILD
    if(mod->type == LabModuleType::CPPFile) {
        std::cerr << "[lab] " << rang::fg::yellow << "warning: " << rang::fg::reset << "skipping compilation of c++ module '" << *mod << '\'' << std::endl;
        return 2;
    }
#endif
    auto& options = *compiler->options;
    const auto is_use_obj_format = options.use_mod_obj_format;
    const auto caching = options.is_caching_enabled;
    if(mod->paths.empty()) {
        std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "non-existent path in a c/c++ module '" << *mod << '\'' << std::endl;
        return 1;
    }
    std::cout << rang::bg::gray << rang::fg::black << "[lab] ";
    if(mod->type == LabModuleType::CFile) {
        std::cout << "compiling c ";
    } else {
        std::cout << "compiling c++ ";
    }
    if (!mod->name.empty()) {
        std::cout << '\'' << mod->name.data() << "' ";
    }
    auto& gen_path = is_use_obj_format ? mod->object_path : mod->bitcode_path;
    std::cout << "at path '" << mod->paths[0] << '\'' << rang::bg::reset << rang::fg::reset << std::endl;
#ifdef COMPILER_BUILD
    if (!options.use_tcc) {
        const auto compile_result = compile_c_file_to_object(mod->paths[0].to_view(), gen_path.to_view(), options.exe_path, options.resources_path, target_triple, mod->include_dirs, options.debug_info || is_debug_or_compl(options.out_mode));
        if (compile_result != 0) {
            return compile_result;
        }
        if(caching) save_mod_timestamp_from_paths(mod, mod_timestamp_file, options.out_mode);
        return 0;
    }
#endif
    if(mod->type == LabModuleType::CPPFile) {
        std::cerr << rang::fg::yellow << "[lab] skipping compilation of C++ module '" << *mod << '\'' << rang::fg::reset << std::endl;
        return 1;
    }
    const auto compile_result = compile_adding_file(compiler->options->exe_path.data(), mod->paths[0].data(), mod->object_path.to_std_string(), false, false, to_tcc_mode(compiler->options), mod->include_dirs);
    if (compile_result != 0) {
        return compile_result;
    }
    if(caching) save_mod_timestamp_from_paths(mod, mod_timestamp_file, options.out_mode);
    return 0;
}

inline std::string get_mod_dir(const std::string_view& build_dir, LabModule* mod) {
    return resolve_rel_child_path_str(build_dir, mod->format('.'));
}

void create_mod_dir(LabBuildCompiler* compiler, LabJobType job_type, const std::string_view& build_dir, LabModule* mod) {
    const auto verbose = compiler->options->verbose;
    const auto use_c = compiler->use_c(job_type);
    const auto is_use_obj_format = use_c || compiler->options->use_mod_obj_format;
    // creating the module directory
    auto module_dir_path = resolve_rel_child_path_str(build_dir, mod->format('.'));
    auto mod_obj_path = resolve_rel_child_path_str(module_dir_path, (use_c ? "object_c.o" : (is_use_obj_format ? "object.o" : "object.bc")));
    if (!module_dir_path.empty() && job_type != LabJobType::ToCTranslation) {
        if (!exists_with_error(module_dir_path)) {
            if (verbose) {
                std::cout << "[lab] " << "creating module directory at path '" << module_dir_path << "'" << std::endl;
            }
            create_dir_no_check(module_dir_path);
        }
    }
    switch(job_type) {
        case LabJobType::Executable:
        case LabJobType::JITExecutable:
        case LabJobType::CBI:
        case LabJobType::ProcessingOnly:
        case LabJobType::Intermediate:
        case LabJobType::Library:
            if (is_use_obj_format) {
                mod->object_path.clear();
                mod->object_path.append(mod_obj_path);
            } else {
                mod->bitcode_path.clear();
                mod->bitcode_path.append(mod_obj_path);
            }
        default:
            break;
    }
}

void create_job_build_dir(bool verbose, const std::string& build_dir) {
    if(!build_dir.empty()) {
        if(verbose) {
            std::cout << "[lab] " << "creating build directory at '" << build_dir << "'" << std::endl;
        }
        create_dir(build_dir);
    }
}

const char* to_string(OutputMode mode) {
    switch(mode) {
        case OutputMode::Debug:
        default:
            return "debug";
        case OutputMode::DebugQuick:
            return "debug_quick";
        case OutputMode::DebugComplete:
            return "debug_complete";
        case OutputMode::ReleaseFast:
            return "release_fast";
        case OutputMode::ReleaseSmall:
            return "release_small";
        case OutputMode::ReleaseSafe:
            return "release_safe";
    }
}

int LabBuildCompiler::tcc_run_invocation(
    char* exe_path,
    std::vector<std::string_view>& obj_files,
    OutputMode mode,
    int argc,
    char** argv
) {

    const std::string empty_debug_name;
    const auto state = setup_tcc_state(exe_path, empty_debug_name, true, to_tcc_mode(mode, false));
    if(state == nullptr) {
        std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset;
        std::cerr << "couldn't create tcc state for jit" << std::endl;
        return 1;
    }

    // add object files to link
    for(const auto& dep : obj_files) {
        if(tcc_add_file(state, dep.data()) == -1) {
            std::cerr << "[lab] " << rang::fg::red <<  "error:" << rang::fg::reset << " failed to add object file '" << dep <<  "'" << std::endl;
            tcc_delete(state);
            return 1;
        }
    }

    // prepare for jit
    prepare_tcc_state_for_jit(state);

    // run the main method
    prepare_jit_fault_reporting();
    const auto status = tcc_run(state, argc, argv);

    // delete the tcc state
    tcc_delete(state);

    // return the status
    return status;

}

// Replaceable limit for maximum argv entries (exe + flags + linkables + sentinel)
constexpr size_t MAX_ARGS = 256;

int LabBuildCompiler::launch_tcc_jit_exe(LabJob* job, std::vector<LabModule*>& dependencies) {

    auto& compiler_exe_path = options->exe_path;

    // Build argv on stack (no heap allocations)
    // argv will contain pointers to NUL-terminated strings that must outlive exec/spawn call (they are on stack)
    // Use mutable char* array because spawn/exec signatures are not const-correct.
    char* argv[MAX_ARGS];
    size_t argi = 0;

    if (argi + 4 >= MAX_ARGS) return -1; // safety; should never happen here

    // exe_path.c_str() is valid; cast away const for exec/spawn API
    argv[argi++] = const_cast<char*>(compiler_exe_path.c_str());

    // mode flag and its numeric string stored in stack buffer
    argv[argi++] = const_cast<char*>("--mode");

    // output mode argument
    char modebuf[64];
    int written = snprintf(modebuf, sizeof(modebuf), "%s", to_string(options->out_mode));
    if (written <= 0) return -2;
    argv[argi++] = modebuf;

    // Add all linkables (these string_views must refer to stable storage)
    for (const auto &sv : job->objects) {
        if (argi + 2 >= MAX_ARGS) return -3; // too many args
        argv[argi++] = const_cast<char*>(sv.data());
    }

    // final literal arg
    argv[argi++] = const_cast<char*>("tcc-jit");

    // sentinel
    argv[argi] = nullptr;

    // TODO: support user arguments
    return launch_process_and_wait(compiler_exe_path.c_str(), argv, argi, true);

}

int LabBuildCompiler::link_cbi_job(LabJob* cbiJob, std::vector<LabModule*>& dependencies) {

    auto& job_name = cbiJob->name;
    auto cbiName = cbiJob->name.to_std_string();

    // plugin mode is used, reason its separate is because
    // tiny cc links in some functions when using -b, which is used in debug complete
    // when we use cache, we output object files with -b, now if user changes the mode to release
    // we still use the same cache for plugins and without recompilation, there are link errors
    const std::string empty_debug_name;
    const auto state = setup_tcc_state(options->exe_path.data(), empty_debug_name, true, to_tcc_mode(options));
    if(state == nullptr) {
        std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset;
        std::cerr << "couldn't create tcc state for jit of cbi '" << job_name << '\'' << std::endl;
        return 1;
    }

    // add object files to link
    for(const auto& dep : cbiJob->objects) {
        if(tcc_add_file(state, dep.data()) == -1) {
            std::cerr << "[lab] " << rang::fg::red <<  "error:" << rang::fg::reset << " failed to add object file '" << dep <<  "' in compilation of cbi '" << job_name << '\'' << std::endl;
            tcc_delete(state);
            return 1;
        }
    }

    // prepare for jit
    prepare_tcc_state_for_jit(state);

    // flattened dependencies
    auto& outModDependencies = dependencies;

    // import all compiler interfaces the modules require
    for(const auto mod : outModDependencies) {
        for(auto& interface : mod->compiler_interfaces) {
            CompilerBinder::import_compiler_interface(interface, state);
        }
    }

    // add all library search paths
    for(auto& libSearchPath : cbiJob->lib_search_paths) {
        if (tcc_add_library_path(state, libSearchPath.data()) == -1) {
            std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "couldn't add library search path '" << libSearchPath << "' for cbi '" << job_name << '\'' << std::endl;
        }
    }

    // add all the link libraries required
    for(auto& linkLib : cbiJob->link_libs) {
        if(tcc_add_library(state, linkLib.data()) == -1) {
            std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "couldn't link library '" << linkLib << "' for cbi '" << job_name << '\'' << std::endl;
        }
    }

    // relocate the code before calling
    if(tcc_relocate(state) == -1) {
        std::cerr << "[lab] " << rang::fg::red <<  "error: " << rang::fg::reset << "failed to relocate cbi '" << job_name << '\'' << std::endl;
        tcc_delete(state);
        return 1;
    }

    // we compile the entirety of this module and store it
    // here putting this module in cbi is what will delete it
    // this is very important, otherwise tcc_delete won't be called on it
    if (!binder.store_cbi(cbiName, state)) {
        tcc_delete(state);
        std::cerr << "[lab] " << rang::fg::red <<  "error: failed to store, " << rang::fg::reset << "cbi with name '" << job_name << "' already exists" << std::endl;
        return 1;
    }

    // error out if cbi types are empty
    if(cbiJob->indexes.empty()) {
        std::cerr << "[lab] " << rang::fg::red <<  "error: " << rang::fg::reset << "cbi job has no cbi types '" << job_name << '\'' << std::endl;
        return 1;
    }

    // preparing cbi types
    for(auto& index : cbiJob->indexes) {
        auto err = binder.index_function(index, state);
        if(err != nullptr) {
            std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << err << " when indexing cbi function '" << index.fn_name << "' with key '" << index.key << '\'' << std::endl;
            return 1;
        }
    }

    return 0;

}

 int LabBuildCompiler::process_job_tcc(LabJob* job) {

    const auto exe = job;
    const auto get_job_type = job->type;
    const auto job_type = exe->type;

    const auto is_job_cbi = get_job_type == LabJobType::CBI;
    const auto is_job_jit = get_job_type == LabJobType::JITExecutable;
    const auto is_job_intermediate = get_job_type == LabJobType::Intermediate;
    const auto is_single_file = options->translate_to_single_file || is_job_cbi || is_job_jit;
    // job caching means relink all if all objects are present
    const auto job_caching = !job->attrs.check_only && (is_job_cbi ? (options->force_recompile_plugins == false) : options->is_caching_enabled);
    const auto verbose = options->verbose;
    const auto bm_mod = options->benchmark_modules;

    begin_job_print(job);

    // configure output path
    const bool is_use_obj_format = options->use_mod_obj_format;

    if(verbose) {
        std::cout << "[lab] " << "flattening the module structure" << std::endl;
    }

    // process remote imports
    // TODO: new context being created to handle remote imports
    LabBuildContext context(*this, path_handler, mod_storage, binder);
    auto ri_res = process_remote_imports(context, job);
    if(ri_res != 0) return ri_res;

    // if user asked us to download remote imports only
    // we skip compilation
    if (job->attrs.download_only) {
        return 0;
    }

    // flatten the dependencies
    auto dependencies = flatten_dedupe_sorted(exe->dependencies);

    // zero out cached children, so they are calculated again during sym res
    zero_out_cached_children(dependencies);

    // allocating required variables before going into loop
    bool do_compile = job_type != LabJobType::ToCTranslation;

    // build dir
    auto build_dir = exe->build_dir.to_std_string();

    // creating the job build directory
    create_job_build_dir(verbose, build_dir);

    // we put all modules of a job in this directory
    auto mods_dir = resolve_rel_child_path_str(build_dir, "modules");

    // creating the modules direcotry
    create_dir(mods_dir);

    // outputting an object file
    auto job_obj_path = resolve_rel_child_path_str(build_dir, "object_tcc.o");

    // for each module, let's determine its files
    for (const auto mod: dependencies) {

        // determining module's direct files
        ASTProcessor::determine_module_files(path_handler, loc_man, mod);

        // we must recalculate whether module's files have changed
        mod->has_changed = std::nullopt;

        // creating the module directory and getting the timestamp file path
        create_mod_dir(this, exe->type, mods_dir, mod);

    }

    // The declarations-only set is part of the job cache identity: it decides
    // which module objects are linked, so adding/removing one invalidates a
    // cached job object even when every source file is unchanged.
    const std::string types_only_identity_path =
            resolve_rel_child_path_str(build_dir, "types_only.identity");
    const std::string current_types_only_identity = types_only_identity(dependencies);
    const bool types_only_identity_same =
            types_only_identity_matches(types_only_identity_path, current_types_only_identity);

    // ---- A1.15 content-addressed --check cache (M1a whole-job + M1b module) ----
    std::unique_ptr<IncrementalCache> incremental_cache;
    std::unique_ptr<chem::cache::DiagnosticCapture> incremental_diag_capture;
    std::unique_ptr<StreamTeeCapture> incremental_stream_capture;
    BuiltJobKey incremental_key;
    bool incremental_active = false;
    bool module_cache_active = false;
    std::unordered_map<LabModule*, size_t> plan_by_module;
    std::unordered_map<std::string, size_t> plan_by_id;
    size_t incremental_modules_processed = 0;
    std::vector<std::string> incremental_checked_names;
    auto finalize_incremental = [&](int exit_code) {
        finalizeIncrementalCheck(incremental_active, incremental_cache,
                incremental_diag_capture, incremental_stream_capture,
                incremental_key, exit_code, module_cache_active,
                incremental_modules_processed, incremental_checked_names);
    };

    chem::cache::JobCheckResult incremental_hit;
    switch (beginIncrementalCheck(this, job, dependencies, context, build_dir,
            incremental_cache, incremental_diag_capture, incremental_stream_capture,
            incremental_key, incremental_active, module_cache_active,
            plan_by_module, plan_by_id, incremental_hit)) {
        case IncrementalCheckStart::JobHit:
            replayIncrementalJobHit(incremental_hit);
            return incremental_hit.exit_code;
        case IncrementalCheckStart::Miss:
        case IncrementalCheckStart::NotAttempted:
            break;
    }

    // if caching is enabled, we check if none of the files have changed
    if(job_caching && do_compile) {

        // if not a single module has changed, we consider it true
        bool has_any_changed = !types_only_identity_same;

        // Record this build's set for the next run.
        writeToFile(types_only_identity_path, current_types_only_identity);

        const auto job_obj_exists = is_single_file && fs::exists(job_obj_path);

        // checking which modules have changed
        for (auto& dep: exe->dependencies) {
            auto has_changed = has_module_changed(this, dep.module, mods_dir, true, is_single_file);
            if (has_changed) {
                has_any_changed = true;
            }
        }

        if(verbose) {
            if(has_any_changed) {
                std::cout << "[lab] " << "one of dependencies of the job has changed" << std::endl;
            }
            if(!job_obj_exists) {
                std::cout << "[lab] " << "job object file at '" << job_obj_path << "' does not exist" << std::endl;
            }
        }

        if (job_obj_exists && !has_any_changed) {

            // NOTE: there exists not a single module (or file) that has changed
            // which means we can safely link the previous job object file again
            // we need to return early so modules won't be parsed at all
            if(verbose) {
                std::cout << "[lab] " << "successfully reusing job object file at '" << job_obj_path << "'" << std::endl;
            }

            // job object file that is already present
            job->objects.emplace_back(job_obj_path);
            // including any object files from C file modules
            for(const auto mod : dependencies) {
                if(mod->type == LabModuleType::CFile) {
                    job->objects.emplace_back(mod->object_path.to_chem_view());
                }
            }

            // for cbi/jit jobs, we need to link and run them
            if (get_job_type == LabJobType::CBI) {
                const auto cbiJob = job;
                const auto jobDone = link_cbi_job(cbiJob, dependencies);
                if (jobDone != 0) {
                    return jobDone;
                }
            } else if (get_job_type == LabJobType::JITExecutable) {
                const auto status = launch_tcc_jit_exe(job, dependencies);
                if (status != 0) {
                    return status;
                }
            }

            // cached job
            return 0;

        }

    }

    if(verbose) {
        std::cout << "[lab] " << "allocating instances objects required for building" << std::endl;
    }

    // job caching avoided
    // an interpretation scope for interpreting compile time function calls
    GlobalInterpretScope global(job->mode, job->target_data, nullptr, this, *job_allocator, type_builder, loc_man);

    // we hold the instantiated types inside this container
    InstantiationsContainer instContainer;

    // a new symbol resolver for every executable
    SymbolResolver resolver(binder, global, path_handler, controller, instContainer, coreNodes, implsIndex, options->is64Bit, *file_allocator, mod_allocator, job_allocator);

    // beginning
    CTranslationContext c_visitor(binder, global, mangler, *file_allocator, loc_man, coreNodes, implsIndex, options->debug_info, options->minify_c);
    ToCBackendContext c_context(&c_visitor);
    global.backend_context = (BackendContext*) &c_context;

    // the processor we use
    ASTProcessor processor(path_handler, options, mod_storage, controller, loc_man, &resolver, binder, type_builder, instContainer, *job_allocator, *mod_allocator, *file_allocator);
    collect_declarations_only_symbols(dependencies, processor);

    // create or rebind the global container (comptime functions like intrinsics namespace)
    create_or_rebind_container(this, global, resolver, job->target_data);

    // begin translation
    c_visitor.prepare_translate();

    // is c emitted for each module and the whole job ?
    const auto emit_c = is_job_intermediate || options->emit_c;

    // use clang for compilation of c
    const auto use_clang = use_embedded_clang(job);

    // if user only asked us to compile c files, we must not link the chemical object file
    auto did_compile_chemical = false;

    // should we check only
    const auto check_only = job->attrs.check_only;

    IncrementalModuleWalker module_walker(
            incremental_key, plan_by_module, plan_by_id, processor, pool,
            file_allocator, mod_allocator,
            /*clear_module_allocator_on_materialize=*/true);
    module_walker.setFullCheck([&](LabModule* target) -> int {
        return process_module_tcc(target, processor, c_visitor, job,
                                  mods_dir, is_single_file, use_clang, emit_c);
    });

    IncrementalModuleCheckContext module_check_ctx;
    module_check_ctx.active = module_cache_active;
    module_check_ctx.on_checked = [&](LabModule* m, ASTProcessor& proc) {
        module_walker.onChecked(m, proc);
    };
    incremental_module_context_ = &module_check_ctx;
    struct IncrementalHookRestore {
        IncrementalModuleCheckContext** slot;
        IncrementalModuleCheckContext* ctx;
        ~IncrementalHookRestore() {
            if (*slot == ctx) *slot = nullptr;
        }
    } incremental_hook_restore{&incremental_module_context_, &module_check_ctx};

    // compile dependencies modules for this executable
    const auto total_modules = dependencies.size();
    size_t mod_index = 0;
    for(auto mod : dependencies) {
        ++mod_index;

        if(verbose) {
            std::cout << "[lab] " << "processing module " << *mod << std::endl;
        }

        if(do_compile) {
            switch (mod->type) {
                case LabModuleType::CPPFile:
                case LabModuleType::CFile: {
                    if (check_only) {
                        // do not compile c or c++ files when in checking mode
                        continue;
                    }
                    if(!mod->has_changed.has_value() || mod->has_changed.value()) {
                        const auto c_res = compile_c_or_cpp_module(this, mod, get_mod_timestamp_path(mods_dir, mod, true), job->target_triple.to_std_string());
                        if (c_res == 0) {
                            job->objects.emplace_back(mod->object_path.copy());
                            continue;
                        } else if(c_res == 2) {
                            continue;
                        } else {
                            return 1;
                        }
                    } else {
                        job->objects.emplace_back(mod->object_path.copy());
                        continue;
                    }
                }
                case LabModuleType::ObjFile:
                    for(auto& path : mod->paths) {
                        exe->objects.emplace_back(path.copy());
                    }
                    continue;
                default:
                    break;
            }
        } else if (mod->type == LabModuleType::ObjFile
#ifdef COMPILER_BUILD
                || mod->type == LabModuleType::CFile
#endif
        ) {
            continue;
        }

        // building a module and printing progress
        std::cout << rang::bg::gray << rang::fg::black << "[lab] " << "Building module ";
        std::cout << *mod <<" (" << mod_index << " / " << total_modules << ")" << rang::bg::reset << rang::fg::reset << std::endl;

        IncrementalModulePlanEntry* plan_entry = module_cache_active ? module_walker.findPlan(mod) : nullptr;
        bool skip_full_check = false;
        if (plan_entry) {
            module_walker.resolvePlanEntry(*plan_entry, *incremental_cache);
            if (IncrementalModuleWalker::entrySkipsFullCheck(*plan_entry)) {
                skip_full_check = true;
            }
        }
        if (skip_full_check) {
            continue;
        }

        if (module_cache_active) {
            bool deps_ok = true;
            for (auto& md : mod->dependencies) {
                if (md.module && !module_walker.ensureDecl(md.module)) {
                    deps_ok = false;
                    break;
                }
            }
            if (!deps_ok) {
                if (plan_entry) plan_entry->state = IncrementalModulePlanEntry::State::FullChecked;
                finalize_incremental(1);
                return 1;
            }
        }

        if (incremental_active && !module_cache_active) {
            incremental_modules_processed++;
            incremental_checked_names.push_back(mod->format(':'));
        }

        size_t stdout_before = 0, stderr_before = 0;
        if (module_cache_active && incremental_stream_capture) {
            stdout_before = incremental_stream_capture->stdout_bytes.size();
            stderr_before = incremental_stream_capture->stderr_bytes.size();
        }

        // the actual translation happens here
        const auto result = process_module_tcc_bm(mod, processor, c_visitor, job, mods_dir, is_single_file, use_clang, emit_c);
        if(result != 0) {
            if (plan_entry) plan_entry->state = IncrementalModulePlanEntry::State::FullChecked;
            finalize_incremental(result);
            return result;
        }
        if (module_cache_active && plan_entry) {
            module_walker.storeModuleResult(plan_entry, mod, *incremental_cache,
                    incremental_stream_capture.get(), stdout_before, stderr_before, {});
        }

        // module's object file must be linked if not a single file compilation.
        // A declarations-only module has no object of its own.
        if (!is_single_file && !mod->types_only) {
            job->objects.emplace_back(mod->object_path.copy());
        }

        if(!did_compile_chemical) {
            did_compile_chemical = true;
        }

    }

    // add the job obj path to linkables
    // the job object file is still important
    // because end_translate generates some function definitions that must be linked
    // and we use did_compile_chemical because if modules are empty (not a single chemical source module)
    // we end up linking this
    if(did_compile_chemical) {
        job->objects.emplace_back(job_obj_path);
    }

    // emit stub implementations of static interfaces that were never
    // implemented (their default methods as free functions)
    if (processor.emit_static_interface_stubs(c_visitor) != 0) {
        finalize_incremental(1);
        return 1;
    }

    // end the translation (must be done)
    c_visitor.end_translate();

    auto program = c_visitor.writer.finalized_std_view();

    // user just wanted to output c
    if(job_type == LabJobType::ToCTranslation) {
        // skip compilation, only c translation required
        writeToFile(job->abs_path.to_std_string(), program);
        finalize_incremental(0);
        return 0;
    }

    // the path where translated c file will be emitted
    auto out_c_path = resolve_rel_child_path_str(build_dir, "Translated.c");

    // emitting the c file
    if(emit_c) {
        writeToFile(out_c_path, program);
    }

    if(is_job_intermediate || check_only) {
        // skip compilation, only intermediates required
        if (check_only) finalize_incremental(0);
        return 0;
    }

    // compile c to object at given object path
    const auto compile_result = compile_c_to_obj_w_opts(out_c_path, program, job_obj_path, job->target_triple.to_view(), options, use_clang, emit_c);
    if (compile_result != 0) return compile_result;

    // cbi and jit jobs are here
    if(get_job_type == LabJobType::CBI) {
        const auto cbiJob = job;
        const auto jobDone = link_cbi_job(cbiJob, dependencies);
        if(jobDone != 0) {
            return jobDone;
        }
    } else if(get_job_type == LabJobType::JITExecutable) {
        const auto status = launch_tcc_jit_exe(job, dependencies);
        if(status != 0) {
            return status;
        }
    }

    return 0;

}

#ifdef COMPILER_BUILD

int LabBuildCompiler::process_job_gen(LabJob* job) {

    const auto job_type = job->type;

    const auto is_job_cbi = job_type == LabJobType::CBI;
    // job caching means relink all if all objects are present
    const auto job_caching = !job->attrs.check_only && (is_job_cbi ? (options->force_recompile_plugins == false) : options->is_caching_enabled);
    const auto verbose = options->verbose;

    begin_job_print(job);

    // configure output path
    const bool is_use_obj_format = options->use_mod_obj_format;

    if(verbose) {
        std::cout << "[lab] " << "flattening the module structure" << std::endl;
    }

    // process remote imports
    // TODO: new context being created to handle remote imports
    LabBuildContext context(*this, path_handler, mod_storage, binder);
    auto ri_res = process_remote_imports(context, job);
    if(ri_res != 0) return ri_res;

    // if user asked us to download remote imports only
    // we skip checking and compilation
    if (job->attrs.download_only) {
        return 0;
    }

    // flatten the dependencies
    auto dependencies = flatten_dedupe_sorted(job->dependencies);

    // zero out cached children, so they are calculated again during sym res
    zero_out_cached_children(dependencies);

    // build dir
    auto build_dir = job->build_dir.to_std_string();

    // creating the job build directory
    create_job_build_dir(verbose, build_dir);

    // we put all modules of a job in this directory
    auto mods_dir = resolve_rel_child_path_str(build_dir, "modules");

    // creating the modules direcotry
    create_dir(mods_dir);

    // for each module, let's determine its files and whether it has changed
    for(const auto mod : dependencies) {

        // determining module's direct files
        ASTProcessor::determine_module_files(path_handler, loc_man, mod);

        // we must recalculate which files have changed
        mod->has_changed = std::nullopt;

        // creating the module directory and getting the timestamp file path
        create_mod_dir(this, job->type, mods_dir, mod);

    }

    // The declarations-only set is part of the job cache identity (see the C
    // path above): it decides which module objects are linked.
    const std::string types_only_identity_path =
            resolve_rel_child_path_str(build_dir, "types_only.identity");
    const std::string current_types_only_identity = types_only_identity(dependencies);
    const bool types_only_identity_same =
            types_only_identity_matches(types_only_identity_path, current_types_only_identity);

    // ---- A1.15 content-addressed --check cache (M1a whole-job + M1b module) ----
    std::unique_ptr<IncrementalCache> incremental_cache;
    std::unique_ptr<chem::cache::DiagnosticCapture> incremental_diag_capture;
    std::unique_ptr<StreamTeeCapture> incremental_stream_capture;
    BuiltJobKey incremental_key;
    bool incremental_active = false;
    bool module_cache_active = false;
    std::unordered_map<LabModule*, size_t> plan_by_module;
    std::unordered_map<std::string, size_t> plan_by_id;
    size_t incremental_modules_processed = 0;
    std::vector<std::string> incremental_checked_names;
    auto finalize_incremental = [&](int exit_code) {
        finalizeIncrementalCheck(incremental_active, incremental_cache,
                incremental_diag_capture, incremental_stream_capture,
                incremental_key, exit_code, module_cache_active,
                incremental_modules_processed, incremental_checked_names);
    };

    chem::cache::JobCheckResult incremental_hit;
    switch (beginIncrementalCheck(this, job, dependencies, context, build_dir,
            incremental_cache, incremental_diag_capture, incremental_stream_capture,
            incremental_key, incremental_active, module_cache_active,
            plan_by_module, plan_by_id, incremental_hit)) {
        case IncrementalCheckStart::JobHit:
            replayIncrementalJobHit(incremental_hit);
            return incremental_hit.exit_code;
        case IncrementalCheckStart::Miss:
        case IncrementalCheckStart::NotAttempted:
            break;
    }

    if(job_caching) {

        writeToFile(types_only_identity_path, current_types_only_identity);

        // if not a single module has changed, we consider it true
        bool has_any_changed = !types_only_identity_same;

        for(auto& dep : job->dependencies) {
            const auto changed = has_module_changed(this, dep.module, mods_dir, false, false);
            if(changed) {
                has_any_changed = true;
            }
        }

        if(!has_any_changed) {

            // NOTE: there exists not a single module that has changed
            // which means we can safely link the previous object files again
            // we need to return early so modules won't be parsed at all

            for (const auto mod: dependencies) {
                // a declarations-only module never contributes an object
                if(mod->types_only) continue;
                job->objects.emplace_back(mod->object_path.to_chem_view());
            }

            return 0;
        }

    }

    if(verbose) {
        std::cout << "[lab] " << "allocating instances objects required for building" << std::endl;
    }

    // an interpretation scope for interpreting compile time function calls
    GlobalInterpretScope global(job->mode, job->target_data, nullptr, this, *job_allocator, type_builder, loc_man);

    // generic instantiations types are stored here
    InstantiationsContainer instContainer;

    // a new symbol resolver for every executable
    SymbolResolver resolver(binder, global, path_handler, controller, instContainer, coreNodes, implsIndex, options->is64Bit, *file_allocator, mod_allocator, job_allocator);

    auto& job_alloc = *job_allocator;
    // a single c translator across this entire job
    CTranslator cTranslator(job_alloc, type_builder, options->is64Bit);
    ASTProcessor processor(path_handler, options, mod_storage, controller, loc_man, &resolver, binder, type_builder, instContainer, job_alloc, *mod_allocator, *file_allocator);
    collect_declarations_only_symbols(dependencies, processor);
    CodegenOptions code_gen_options;
    code_gen_options.fno_unwind_tables = options->fno_unwind_tables;
    code_gen_options.fno_asynchronous_unwind_tables = options->fno_asynchronous_unwind_tables;
    code_gen_options.no_pie = options->no_pie;
    Codegen gen(code_gen_options, binder, global, mangler, coreNodes, implsIndex, job->target_triple.to_std_string(), options->exe_path, options->debug_info, *file_allocator);
    LLVMBackendContext g_context;
    // set the context so compile time calls are sent to it
    global.backend_context = (BackendContext*) &g_context;

    create_or_rebind_container(this, global, resolver, job->target_data);

    // before compilation of the module, we prepare the target machine
    const auto machine = gen.setup_for_target(gen.target_triple, is_debug(options->out_mode));
    if(machine == nullptr) {
        std::cerr << "[lab] " << "failure to create target machine" << std::endl;
        finalize_incremental(1);
        return 1;
    }

    // check if user wants to generate llvm ir or assembly for every module
    // we do this for debugging sometimes, very convenient
    if(options->out_ll_all) {
        for(const auto mod : dependencies) {
            if(mod->llvm_ir_path.empty()) {
                auto mod_dir = get_mod_dir(mods_dir, mod);
                mod->llvm_ir_path.append(resolve_rel_child_path_str(mod_dir, "llvm_ir.ll"));
            }
        }
    }
    if(options->out_asm_all) {
        for(const auto mod : dependencies) {
            if(mod->asm_path.empty()) {
                auto mod_dir = get_mod_dir(mods_dir, mod);
                mod->asm_path.append(resolve_rel_child_path_str(mod_dir, "asm.s"));
            }
        }
    }

    // should we check only (and skip compilation)
    const auto check_only = job->attrs.check_only;

    IncrementalModuleWalker module_walker(
            incremental_key, plan_by_module, plan_by_id, processor, pool,
            file_allocator, mod_allocator,
            // LLVM keeps AST bodies alive until the job allocator is destroyed,
            // so materialization must not clear the shared module allocator.
            /*clear_module_allocator_on_materialize=*/false);
    module_walker.setFullCheck([&](LabModule* target) -> int {
        // The main loop already printed this module's start line (it was skipped
        // as a cache hit before a dependent forced a declaration fallback).
        return process_module_gen(target, processor, gen, cTranslator, job, mods_dir,
                                  /*print_start_line=*/false);
    });

    IncrementalModuleCheckContext module_check_ctx;
    module_check_ctx.active = module_cache_active;
    module_check_ctx.on_checked = [&](LabModule* m, ASTProcessor& proc) {
        module_walker.onChecked(m, proc);
    };
    incremental_module_context_ = &module_check_ctx;
    struct IncrementalHookRestore {
        IncrementalModuleCheckContext** slot;
        IncrementalModuleCheckContext* ctx;
        ~IncrementalHookRestore() {
            if (*slot == ctx) *slot = nullptr;
        }
    } incremental_hook_restore{&incremental_module_context_, &module_check_ctx};

    // compile dependent modules for this executable
    const auto total_modules = dependencies.size();
    size_t mod_index = 0;
    for(auto mod : dependencies) {
        ++mod_index;
        std::cout << "[lab] Compiling module " << mod_index << " of " << total_modules << " (" << mod->name << ")" << std::endl;

        if(verbose) {
            std::cout << "[lab] " << "processing module '" << mod->name << '\'' << std::endl;
        }

        // handle c and cpp file modules
        switch (mod->type) {
            case LabModuleType::CFile:
            case LabModuleType::CPPFile: {
                if (check_only) {
                    // do not compile c or c++ files when user asked to check only
                    continue;
                }
                if(!mod->has_changed.has_value() || mod->has_changed.value()) {
                    const auto c_res = compile_c_or_cpp_module(this, mod, get_mod_timestamp_path(mods_dir, mod, false), job->target_triple.to_view());
                    if(c_res == 0) {
                        if(is_use_obj_format) {
                            job->objects.emplace_back(mod->object_path.copy());
                        } else {
                            job->objects.emplace_back(mod->bitcode_path.copy());
                        }
                        continue;
                    } else {
                        return 1;
                    }
                } else {
                    job->objects.emplace_back(mod->object_path.copy());
                    continue;
                }
            }
            case LabModuleType::ObjFile:
                job->objects.emplace_back(mod->paths[0].copy());
                continue;
            default:
                break;
        }

        if(job_type == LabJobType::Intermediate) {
            // prevent generation of object / bitcode file
            mod->object_path.clear();
            mod->bitcode_path.clear();
        }

        IncrementalModulePlanEntry* plan_entry = module_cache_active ? module_walker.findPlan(mod) : nullptr;
        bool skip_full_check = false;
        if (plan_entry) {
            module_walker.resolvePlanEntry(*plan_entry, *incremental_cache);
            if (IncrementalModuleWalker::entrySkipsFullCheck(*plan_entry)) {
                skip_full_check = true;
            }
        }
        if (skip_full_check) {
            // process_module_gen prints this line after a successful parse; keep
            // a module-cache hit's stdout byte-identical to a full check.
            printModuleGenBuildLine(mod, is_use_obj_format);
            continue;
        }

        if (module_cache_active) {
            bool deps_ok = true;
            for (auto& md : mod->dependencies) {
                if (md.module && !module_walker.ensureDecl(md.module)) {
                    deps_ok = false;
                    break;
                }
            }
            if (!deps_ok) {
                if (plan_entry) plan_entry->state = IncrementalModulePlanEntry::State::FullChecked;
                finalize_incremental(1);
                return 1;
            }
        }

        if (incremental_active && !module_cache_active) {
            incremental_modules_processed++;
            incremental_checked_names.push_back(mod->format(':'));
        }

        size_t stdout_before = 0, stderr_before = 0;
        if (module_cache_active && incremental_stream_capture) {
            stdout_before = incremental_stream_capture->stdout_bytes.size();
            stderr_before = incremental_stream_capture->stderr_bytes.size();
        }

        const auto result = process_module_gen_bm(mod, processor, gen, cTranslator, job, mods_dir);
        if(result != 0) {
            if (plan_entry) plan_entry->state = IncrementalModulePlanEntry::State::FullChecked;
            finalize_incremental(result);
            return result;
        }
        if (module_cache_active && plan_entry) {
            const std::string expected_line = moduleGenBuildLinePlain(mod, is_use_obj_format);
            module_walker.storeModuleResult(plan_entry, mod, *incremental_cache,
                    incremental_stream_capture.get(), stdout_before, stderr_before,
                    expected_line);
        }

        // A declarations-only module emits no object/bitcode of its own.
        if(!mod->types_only) {
            if(is_use_obj_format) {
                job->objects.emplace_back(mod->object_path.copy());
            } else {
                job->objects.emplace_back(mod->bitcode_path.copy());
            }
        }

    }

    if (job->attrs.check_only) finalize_incremental(0);
    return 0;

}

#endif

void print_failed_to_link(std::vector<chem::string>& linkables, const std::string& output_path) {
    std::cerr << "Failed to link \n";
    for(auto& linkable : linkables) {
        std::cerr << '\t' << linkable << '\n';
    }
    std::cerr << "into " << output_path;
    std::cerr << std::endl;
}

int link_objects_tcc(
        const std::string& comp_exe_path,
        std::vector<chem::string>& objects,
        std::vector<chem::string>& link_libs,
        std::vector<chem::string>& lib_search_paths,
        const std::string& output_path,
        TCCMode mode
) {
    chem::string copy(comp_exe_path);
    const auto link_result = tcc_link_objects(copy.mutable_data(), output_path, objects, link_libs, lib_search_paths, mode);
    if(link_result != 0) {
        print_failed_to_link(objects, output_path);
    }
    return link_result;
}

int link_objects_now(
    bool use_tcc,
    LabBuildCompilerOptions* options,
    std::vector<chem::string>& objects,
    std::vector<chem::string>& link_libs,
    std::vector<chem::string>& lib_search_paths,
    const std::string& output_path,
    const std::string_view& target_triple
) {
    if(options->verbose) {
        std::cout << "[lab] linking objects ";
        for(auto& obj : objects) {
            std::cout << '\'' << obj.to_view() << '\'' << ' ';
        }
        std::cout << "into '" << output_path << '\'';
        std::cout << std::endl;
    }
#ifdef COMPILER_BUILD
    if(use_tcc) {
        return link_objects_tcc(options->exe_path, objects, link_libs, lib_search_paths, output_path, to_tcc_mode(options->out_mode, options->debug_info));
    } else {
        LinkFlags linkFlags;
        linkFlags.debug_info = options->debug_info || is_debug_or_compl(options->out_mode);
        linkFlags.verbose = options->verbose_link;
        linkFlags.no_pie = options->no_pie;
        linkFlags.sanitizers = options->sanitizers;
        linkFlags.wasm_export_all = options->wasm_export_all;
        linkFlags.wasm_exports = options->wasm_exports;
        int link_result;
        // WebAssembly must be linked by wasm-ld (the in-process LLD driver);
        // the host clang driver would pass ELF flags and cannot find a wasm
        // sysroot. Native targets keep their existing selection.
        const bool wasm_target = target_triple.rfind("wasm32", 0) == 0 ||
                                 target_triple.rfind("wasm64", 0) == 0;
        if(options->use_lld || wasm_target) {
            link_result = lld_link_objects(objects, output_path, options->exe_path, link_libs, lib_search_paths, target_triple, linkFlags);
        } else {
            link_result = clang_link_objects(objects, output_path, options->exe_path, link_libs, lib_search_paths, target_triple, linkFlags, options->resources_path);
        }
        if(link_result != 0) {
            print_failed_to_link(objects, output_path);
        }
        return link_result;
    }
#else
    return link_objects_tcc(options->exe_path, objects, link_libs, lib_search_paths, output_path, to_tcc_mode(options->out_mode, options->debug_info));
#endif
}

void ship_files_to_dir(LabBuildCompilerOptions* options, LabJob* job,
                       const std::filesystem::path& dest_dir) {
    if (job->ship_files.empty()) return;

    for (auto& ship_file_str : job->ship_files) {
        std::filesystem::path src_path(ship_file_str.to_std_string());
        if (!std::filesystem::exists(src_path)) {
            std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "ship file doesn't exist: '" << src_path.string() << "'" << std::endl;
            continue;
        }

        auto dest_path = dest_dir / src_path.filename();

        if (options->verbose) {
            std::cout << "[lab] shipping '" << src_path.string() << "' to '" << dest_path.string() << "'" << std::endl;
        }

        std::error_code ec;
        std::filesystem::copy(src_path, dest_path, std::filesystem::copy_options::recursive | std::filesystem::copy_options::overwrite_existing, ec);
        if (ec) {
            std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "failed to ship '" << src_path.string() << "'" << std::endl;
        }
    }
}

void ship_files_now(LabBuildCompilerOptions* options, LabJob* job) {
    std::filesystem::path exe_path(job->abs_path.to_std_string());
    ship_files_to_dir(options, job, exe_path.parent_path());
}

int LabBuildCompiler::do_executable_job(LabJob* job) {
    // `--emit-js`: same analysis, a different backend, no linking.
    if (options->emit_js) {
        return do_js_job(job);
    }
    auto result = process_modules(job);
    if(result != 0) {
        return result;
    }
    if (job->attrs.check_only || job->attrs.download_only) {
        // no linking required in this case
        return result;
    }
    // link will automatically detect the extension at the end
    const auto link_res = link_objects_now(!use_embedded_clang(job), options, job->objects, job->link_libs, job->lib_search_paths, job->abs_path.to_std_string(), job->target_triple.to_view());
    if (link_res == 0) {
        ship_files_now(options, job);
    }
    return link_res;
}

int LabBuildCompiler::do_library_job(LabJob* job) {
    // `--emit-js`: a JS library is a directory of ES modules, not a shared
    // object, so it is emitted by the JS backend rather than linked.
    if (options->emit_js) {
        return do_js_job(job, JsJobKind::Library);
    }
    auto result = process_modules(job);
    if(result != 0) {
        return result;
    }
    if (job->attrs.check_only || job->attrs.download_only) {
        // no linking required in this case
        return result;
    }
    // link will automatically detect the extension at the end
    const auto link_res = link_objects_now(!use_embedded_clang(job), options, job->objects, job->link_libs, job->lib_search_paths, job->abs_path.to_std_string(), job->target_triple.to_view());
    if (link_res == 0) {
        ship_files_now(options, job);
    }
    return link_res;
}

int LabBuildCompiler::do_to_chemical_job(LabJob* job) {
#ifdef COMPILER_BUILD
    std::ofstream output;
    output.open(job->abs_path.data());
    if(!output.is_open()) {
        std::cerr << rang::fg::red << "[lab] " << "couldn't open the file for writing translated chemical from c at '" << job->abs_path.data() << '\'' << rang::fg::reset << std::endl;
        return 1;
    }
    for(auto& dep : job->dependencies) {
        const auto mod = dep.module;
        RepresentationVisitor visitor(output);
        std::vector<std::string> args;
        args.emplace_back(options->exe_path);
        for(auto& header : mod->headers) {
            args.emplace_back("-include");
            args.emplace_back(header.to_view());
        }
        if(mod->paths.empty()) {
            args.emplace_back("-x");
            args.emplace_back("c");
#ifdef WIN32
            args.emplace_back("NUL");
#else
            args.emplace_back("/dev/null");
#endif
        } else {
            for (auto& path: mod->paths) {
                args.emplace_back(path.to_view());
            }
        }
        // the c translator we will use
        CTranslator cTranslator(*mod_allocator, type_builder, options->is64Bit);
        // we will only do a single invocation
        cTranslator.check_decls_across_invocations = false;
        cTranslator.translate(args, options->get_resources_path().c_str());
        // a failed clang parse leaves no nodes behind, so never report success
        if(!cTranslator.diagnostics.empty()) {
            Diagnoser::print_diagnostics(cTranslator.diagnostics, chem::string_view(job->abs_path.data(), job->abs_path.size()), chem::string_view("[C->Chemical]"));
            output.close();
            return 1;
        }
        // get the nodes
        auto& nodes = cTranslator.nodes;
        if(nodes.empty()) {
            std::cerr << rang::fg::red << "[lab] error: " << "translating C to Chemical produced no declarations for '" << job->abs_path.data() << '\'' << rang::fg::reset << std::endl;
            output.close();
            return 1;
        }
        visitor.translate(nodes);
    }
    output.close();
    return 0;
#else
    std::cerr << "Translating c files to chemical can only be done by the compiler executable, please check using intrinsics::is_clang() in build.lab" << std::endl;
    return 1;
#endif
}

LabModule* LabBuildCompiler::create_module_for_dependency(
        LabBuildContext& context,
        ModuleDependencyRecord& dependency,
        LabJob* job
) {
    auto& module_path = dependency.module_dir_path;
    auto buildLabPathNonCanonical = resolve_rel_child_path_str(module_path, "build.lab");
    if(std::filesystem::exists(buildLabPathNonCanonical)) {

        // canonical makes the path empty (if it doesn't exist)
        // so we check first
        auto buildLabPath = canonical_path(buildLabPathNonCanonical);

        // check if we have already parsed this build.lab (from another module's dependency)
        {
            std::lock_guard<std::mutex> lock(job->mutex);
            auto found = job->built_files.find(buildLabPath);
            if(found != job->built_files.end()) {
                return found->second;
            }
        }

        // build lab file into a tcc state
        // TODO verify the build method signature in the build.lab file
        const auto state = built_lab_file(context, buildLabPath, false);

        // emit a warning or error
        if(state == nullptr) {
            return nullptr;
        }

        // automatic destroy
        TCCDeletor auto_del(state);

        // get the build method
        auto build = (LabModule*(*)(LabBuildContext*, LabJob*)) tcc_get_symbol(state, "chemical_lab_build");
        if(!build) {
            std::cerr << rang::fg::red << "[lab] couldn't get build function symbol in build.lab" << rang::fg::reset << std::endl;
            return nullptr;
        }

        // call the root build.lab build's function
        prepare_jit_fault_reporting();
        const auto modPtr = build(&context, job);

        if (modPtr) {
            // store the mod pointer in cache, so we don't need to build this build.lab again
            std::lock_guard<std::mutex> lock(job->mutex);
            job->built_files.emplace(std::move(buildLabPath), modPtr);
        }

        return modPtr;

    } else {

        auto modFilePathNonCanonical = resolve_rel_child_path_str(module_path, "chemical.mod");
        if(std::filesystem::exists(modFilePathNonCanonical)) {

            // canonical makes the path empty (if it doesn't exist)
            // so we check first
            auto modFilePath = canonical(modFilePathNonCanonical);

            // check if we have already parsed this chemical.mod (from another module's dependency)
            {
                std::lock_guard<std::mutex> lock(job->mutex);
                auto found = job->built_files.find(modFilePath);
                if(found != job->built_files.end()) {
                    return found->second;
                }
            }

            // build the mod file
            const auto modPtr = build_module_from_mod_file(context, modFilePath, job);

            if (modPtr) {
                // store the module pointer in cache
                std::lock_guard<std::mutex> lock(job->mutex);
                job->built_files.emplace(std::move(modFilePath), modPtr);
            }

            return modPtr;

        } else {

            std::cerr << rang::fg::red << "error:" << rang::fg::reset << " directory at path '" << module_path << "' doesn't contain a 'build.lab' or 'chemical.mod' therefore cannot be imported" << std::endl;
            return nullptr;

        }


    }

}

int LabBuildCompiler::translate_mod_file_to_lab(
        const chem::string_view& modFilePath,
        const chem::string_view& outputPath
) {

    // lets construct variables that are being used
    LocationManager loc_man;
    ASTAllocator allocator(10000); // using 10kb batches

    // module file data
    auto filePathStr__ = modFilePath.str(); // two underscores at the end so hard to access (moved)
    auto modFileId = loc_man.encodeFile(filePathStr__);
    ASTFileMetaData meta(modFileId, nullptr, std::move(filePathStr__));
    ModuleFileData modFileData(meta);

    // import the file into result (lex and parse)
    const auto isModFileOk = ASTProcessor::import_chemical_mod_file(allocator, allocator, loc_man, modFileData, modFileId, modFilePath.view());

    // print the result
    Diagnoser::print_diagnostics(modFileData.lex_diagnostics, modFilePath, "Lexer");
    Diagnoser::print_diagnostics(modFileData.parse_diagnostics, modFilePath, "Parser");

    // check
    if(!isModFileOk) {
        return 1;
    }

    // opening the file
    std::ofstream stream;
    stream.open(outputPath.data());
    if(!stream.is_open()) {
        std::cerr << rang::fg::red << "error:" << rang::fg::reset << ' ' << "when opening file '" << outputPath << '\'' << std::endl;
        return 1;
    }

    // actual conversion
    convertToBuildLab(modFileData, stream);

    // closing the writing stream
    stream.close();
    return 0;


}

inline static void error_out(LocationManager& loc_man, SourceLocation loc, const chem::string_view& message) {
    std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << message << " at " << loc_man.formatLocation(loc) << std::endl;
}

/**
 * Applies parsed ModFileOption values to a LabModuleOptions struct.
 * Uses a switch on a FNV-1a hash of the key for fast dispatch, with
 * a full string comparison as a safety check against hash collisions.
 */
static void apply_module_options(LabModuleOptions& opts, const std::vector<ModFileOption>& options) {
    for (auto& opt : options) {
        auto& key = opt.key;
        auto& val = opt.value;

        constexpr auto hasher = std::hash<chem::string_view>();
        switch (hasher(key)) {
            case hasher("stack_protector"):
                if (key == "stack_protector" && val.kind == ModOptionValueKind::String) {
                    opts.stack_protector = val.str_val;
                }
                break;
            case hasher("optimization_level"):
                if (key == "optimization_level" && val.kind == ModOptionValueKind::Integer) {
                    opts.optimization_level = static_cast<int>(val.int_val);
                }
                break;
            case hasher("host"):
                if (key == "host" && val.kind == ModOptionValueKind::String) {
                    // chemical.mod keeps the string spelling; the module record
                    // and Chemical build.lab use the integer ABI (0/1/2).
                    if (val.str_val == "js") {
                        opts.host = 1;
                    } else if (val.str_val == "native") {
                        opts.host = 2;
                    } else {
                        opts.host = 0;
                    }
                }
                break;
            case hasher("no_panic"):
                if (key == "no_panic" && val.kind == ModOptionValueKind::Boolean) {
                    opts.no_panic = val.bool_val ? 1 : 0;
                }
                break;
            case hasher("no_alloc"):
                if (key == "no_alloc" && val.kind == ModOptionValueKind::Boolean) {
                    opts.no_alloc = val.bool_val ? 1 : 0;
                }
                break;
            case hasher("no_unsafe"):
                if (key == "no_unsafe" && val.kind == ModOptionValueKind::Boolean) {
                    opts.no_unsafe = val.bool_val ? 1 : 0;
                }
                break;
            case hasher("no_blocking"):
                if (key == "no_blocking" && val.kind == ModOptionValueKind::Boolean) {
                    opts.no_blocking = val.bool_val ? 1 : 0;
                }
                break;
            case hasher("pure"):
                if (key == "pure" && val.kind == ModOptionValueKind::Boolean) {
                    opts.pure = val.bool_val ? 1 : 0;
                }
                break;
            default:
                // Unknown keys are already rejected by the parser, so this is unreachable
                break;
        }
    }
}

namespace {

    /**
     * Prints the indexer names a module was declared with, so a shell gate can
     * observe the parsed `index_with` metadata under `-v`.
     */
    void print_module_indexers(const LabModule* module) {
        std::cout << "[lab] module '" << module->name << "' indexers: ";
        if(module->indexers.empty()) {
            std::cout << "(none)";
        } else {
            for(std::size_t i = 0; i < module->indexers.size(); i++) {
                if(i != 0) {
                    std::cout << ", ";
                }
                std::cout << module->indexers[i];
            }
        }
        std::cout << std::endl;
    }

}

LabModule* LabBuildCompiler::build_module_from_mod_file(
        LabBuildContext& context,
        const std::string_view& modFilePathView,
        LabJob* job
) {

    const auto verbose = options->verbose;

    if(verbose) {
        std::cout << "[lab] " << "parsing mod file '" << modFilePathView << '\'' << std::endl;
    }

    recordBuildScriptFile(std::string(modFilePathView));

    // module file data
    auto modFilePathChemView = chem::string_view(modFilePathView);
    std::string modFilePath__(modFilePathView); // two underscores at the end so hard to access (moved)
    auto modFileId = loc_man.encodeFile(modFilePath__);
    ASTFileMetaData meta(modFileId, nullptr, std::move(modFilePath__));
    ModuleFileData modFileData(meta);

    // import the file into result (lex and parse)
    const auto isModFileOk = ASTProcessor::import_chemical_mod_file(*file_allocator, *mod_allocator, loc_man, modFileData, modFileId, modFilePathView);

    // printing the diagnostics for the file
    Diagnoser::print_diagnostics(modFileData.lex_diagnostics, modFilePathChemView, "Lexer");
    Diagnoser::print_diagnostics(modFileData.parse_diagnostics, modFilePathChemView, "Parser");

    // error out if not ok
    if (!isModFileOk) {
        std::cout << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "couldn't parse the mod file at '" << modFilePathView << "' due to errors" << std::endl;
        return nullptr;
    }

    // create a new module
    const auto module = context.new_module(modFileData.scope_name, modFileData.module_name, modFileData.package_kind);

    // copy indexer names into the module record before the module allocator
    // (which backs the parsed views) is cleared
    for(auto& indexer : modFileData.indexers) {
        module->indexers.emplace_back(indexer);
    }

    // copy the optional capability policy into the module record (side-channel
    // metadata; LabModuleOptions / the CBI ModuleOptions layout are untouched)
    module->capabilities = modFileData.caps_mask;
    module->capabilities_declared = modFileData.caps_declared;

    // get all the sources
    for(auto& src : modFileData.sources_list) {
        auto resolved = resolve_target_condition_nullable(job->target_data, src.if_cond);
        if (resolved.has_value()) {
            if(resolved.value()) {
                module->paths.emplace_back(resolve_sibling(modFilePathView, src.path.view()));
            }
        } else {
            std::cout << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "couldn't resolve the if condition in '" << modFilePathView << '\'' << std::endl;
        }
    }

    // importing all compiler interfaces user requested inside the .mod file
    for(auto& interface : modFileData.compiler_interfaces) {
        auto found = binder.interface_maps.find(interface);
        if(found != binder.interface_maps.end()) {
            module->compiler_interfaces.emplace_back(found->second);
#ifdef LSP_BUILD
            module->compiler_interfaces_str.emplace_back(chem::string(interface));
#endif
        } else {
            std::cout << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "unknown compiler interface '" << interface << "' in mod file a '" << modFilePathView << "'" << std::endl;
            return nullptr;
        }
    }

    // handling c files
    unsigned int c_file_index = 0;
    for (auto& cfile : modFileData.c_files) {
        auto resolved = resolve_target_condition_nullable(job->target_data, cfile.if_cond);
        if (resolved.has_value()) {
            if (resolved.value()) {
                auto mod_name = std::string(module->name.to_view());
                mod_name += "_cfile_";
                mod_name += std::to_string(c_file_index);
                const auto cfile_mod = context.new_module(LabModuleType::CFile, module->scope_name.to_chem_view(), chem::string_view(mod_name));
                cfile_mod->paths.emplace_back(resolve_sibling(modFilePathView, cfile.path.view()));
                // add global include dirs (scoped only to c files in this chemical.mod file)
                for (auto& inc : modFileData.include_dirs) {
                    auto inc_resolved = resolve_target_condition_nullable(job->target_data, inc.if_cond);
                    if (inc_resolved.has_value()) {
                        if (inc_resolved.value()) {
                            cfile_mod->include_dirs.emplace_back(resolve_sibling(modFilePathView, inc.path.view()));
                        }
                    }
                }
                // add include dirs
                for (auto& inc : cfile.include_dirs) {
                    auto inc_resolved = resolve_target_condition_nullable(job->target_data, inc.if_cond);
                    if (inc_resolved.has_value()) {
                        if (inc_resolved.value()) {
                            cfile_mod->include_dirs.emplace_back(resolve_sibling(modFilePathView, inc.path.view()));
                        }
                    }
                }
                job->add_dependency(cfile_mod);
                c_file_index++;
            }
        }
    }

    // import any link libraries into the executable user requested for this module
    for(auto& linkLib : modFileData.link_libs) {
        auto resolved = resolve_target_condition_nullable(job->target_data, linkLib.if_cond);
        if(resolved.has_value()) {
            if(resolved.value()) {
                std::lock_guard<std::mutex> lock(job->mutex);
                switch(linkLib.kind) {
                    case ModFileLinkLibKind::Name:
                        job->link_libs.emplace_back(linkLib.name);
                        break;
                    case ModFileLinkLibKind::Path:
                        job->lib_search_paths.emplace_back(resolve_sibling(modFilePathView, linkLib.name.view()));
                        break;
                }
            }
        } else {
            std::cout << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "couldn't resolve the if condition in '" << modFilePathView << '\'' << std::endl;
        }
    }

    // handle shipping files for this module
    for(auto& ship_file : modFileData.ship_files) {
        auto resolved = resolve_target_condition_nullable(job->target_data, ship_file.if_cond);
        if(resolved.has_value()) {
            if(resolved.value()) {
                std::lock_guard<std::mutex> lock(job->mutex);
                job->ship_files.emplace_back(resolve_sibling(modFilePathView, ship_file.path.view()));
            }
        } else {
            std::cout << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "couldn't resolve the if condition in '" << modFilePathView << '\'' << std::endl;
        }
    }

    if (verbose) {
        std::cout << "[lab] " << "created module for '" << module->scope_name << ':' << module->name << "'" << std::endl;
        print_module_indexers(module);
    }

    // --- Apply module options ---
    // Parsed options have already been validated by the parser against
    // the global option registry. Apply them to the LabModuleOptions struct.
    apply_module_options(module->options, modFileData.options);

    // its very important we separate the process of determining dependencies
    // and then calling create_module_for_dependency
    // create_module_for_dependency can invalidate module allocator
    // which is where we store the parsed nodes
    std::vector<ModuleDependencyRecord> determined_dependencies;

    // pre-reserve, memory
    auto& import_nodes = modFileData.scope.body.nodes;
    determined_dependencies.reserve(import_nodes.size());

    // based on imports figures out which modules have been imported
    for(const auto node : import_nodes) {
        if(node->kind() != ASTNodeKind::ImportStmt) {
            break;
        }
        const auto stmt = node->as_import_stmt_unsafe();
        auto result = path_handler.resolve_mod_dep_import(context, job, module, stmt, job->target_data, modFilePathView);
        if(result.isSkipped()) {
            continue;
        }
        if(!result.error_message.empty()) {
            error_out(loc_man, node->encoded_location(), chem::string_view(result.error_message));
            return nullptr;
        }
        // put into determined dependencies
        determined_dependencies.emplace_back(std::move(result.directory_path));
    }

    // at last we call create_module_for_dependency
    // because it will most likely invalidate modFileData, we must do this carefully
    for(auto& dep : determined_dependencies) {
        // get the module pointer
        // we must build their build.lab or chemical.mod into a LabModule*
        const auto modDependency = create_module_for_dependency(context, dep, job);
        if(modDependency == nullptr) {
            return nullptr;
        }
        // setting result to import statement is not required
        // stmt->setResult(modDependency);
        // the modFileData is getting disposed
        module->add_dependency(modDependency);
    }

    // clear the allocators
    mod_allocator->clear();
    file_allocator->clear();

    // return the state
    return module;

}

FunctionDeclaration* find_lab_build_method(const std::string& abs_path, std::vector<ASTNode*>& nodes, bool error = true) {
    for(const auto node : nodes) {
        if(node->kind() == ASTNodeKind::FunctionDecl && node->as_function_unsafe()->name_view() == "build") {
            return node->as_function_unsafe();
        }
    }
    std::cerr << "[lab] " << rang::fg::red << "error:" << rang::fg::reset << " no build method found in the lab build file " << abs_path << std::endl;
    return nullptr;
}

TCCState* LabBuildCompiler::built_lab_file(
        LabBuildContext& context,
        const std::string_view& path_view,
        ASTProcessor& processor,
        CTranslationContext& c_visitor,
        bool mod_file_source,
        LabJob* job
) {

    auto& lab_processor = processor;
    auto& lab_resolver = *processor.resolver;
    const auto verbose = options->verbose;
    const auto caching = options->is_caching_enabled;

    if(verbose) {
        std::cout << "[lab] building lab file at '" << path_view << '\'' << std::endl;
    }

    LabModule chemical_lab_module(LabModuleType::Files, chem::string("chemical"), chem::string("lab"));
    std::string path(path_view);
    auto buildLabFileId = loc_man.encodeFile(path);
    ASTFileResult labFileResult(buildLabFileId, path, &chemical_lab_module.module_scope);
    ASTFileMetaData buildLabMetaData(buildLabFileId, &chemical_lab_module.module_scope, path, &labFileResult);

    // import the file into result (lex and parse)
    // NOTE: we import these files on job allocator, because a build.lab has dependencies on modules
    // that we need to compile, which will free the module allocator, so if we kept on module allocator
    // we will lose everything after processing dependencies
    if(mod_file_source) {
        lab_processor.import_mod_file_as_lab(buildLabMetaData, labFileResult, true);
    } else {
        lab_processor.import_chemical_file(labFileResult, buildLabMetaData.file_id, buildLabMetaData.abs_path, true);
    }

    // print the importing build.lab file results
    ASTProcessor::print_results(labFileResult, chem::string_view(path_view), options->benchmark_files);

    // probably an error during parsing
    if(!labFileResult.continue_processing) {
        if(verbose) {
            std::cout << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "couldn't import the 'build.lab' file at '" << path << "' due to errors" << std::endl;
        }
        return nullptr;
    }

    // figure out direct imported by this build.lab file
    auto& direct_files_in_lab = labFileResult.imports;
    auto direct_imports_success = lab_processor.figure_out_direct_imports(buildLabMetaData, labFileResult.unit.scope.body.nodes, direct_files_in_lab);
    if(!direct_imports_success) {
        return nullptr;
    }

    if(verbose) {
        std::cout << "[lab] figured out direct imports, importing files" << std::endl;
    }

    // if has imports, we import those files as well
    // it's required to build a proper import tree
    if(!direct_files_in_lab.empty()) {
        // create a concurrent parsing state
        ConcurrentParsingState state;
        // NOTE: we import these files on job allocator, because a build.lab has dependencies on modules
        // that we need to compile, which will free the module allocator, so if we kept on module allocator
        // we will lose everything after processing dependencies
        lab_processor.import_chemical_files_recursive(pool, state, direct_files_in_lab, true, false);
        // wait for all files to parse ( returns at once if nothing had to be pushed )
        state.wait();
        lab_processor.flush_file_results();

        // return failure if parse failed
        if(state.get_has_errors()) {
            if(verbose) {
                std::cout << "[lab] " << "parsing failure in lab file at '" << path_view << '\'' << std::endl;
            }
            return nullptr;
        }

    }

    ASTFileResult* files_to_flatten[] = { &labFileResult };

    if(verbose) {
        std::cout << "[lab] detecting import cycles in build.lab files" << std::endl;
    }

    // check module files for import cycles (direct or indirect)
    ImportCycleCheckResult importCycle { false, loc_man };
    check_imports_for_cycles(importCycle, files_to_flatten);
    if(importCycle.has_cyclic_dependencies) {
        if(verbose) {
            std::cout << "[lab] " << "failure due to cyclic dependencies in '" << path_view << '\'' << std::endl;
        }
        return nullptr;
    }

    // flatten the files to module files (in sorted order of independence)
    auto module_files = flatten(files_to_flatten);

    // we figure out all the files that belong to this build.lab module
    direct_files_in_lab.clear();
    for(const auto f : module_files) {
        f->result = f;
        direct_files_in_lab.emplace_back(*f);
    }

    // copy over the imported files metadata to chemical lab module
    // because its processed by the symbol resolver
    chemical_lab_module.direct_files = direct_files_in_lab;

    // A1.15: record raw content hashes of every build-script file involved in
    // this build and compute a content key for build.lab.o. The key covers
    // compiler identity, target/mode/flags/env and script content; the sidecar
    // also checksums the cached object so corruption is rebuilt.
    for (const auto* f : module_files) {
        recordBuildScriptFile(f->abs_path);
    }
    std::vector<std::pair<std::string, Hash256>> local_script_files;
    local_script_files.reserve(module_files.size());
    for (const auto* f : module_files) {
        auto found = build_script_hashes_.find(f->abs_path);
        if (found != build_script_hashes_.end()) {
            local_script_files.emplace_back(found->first, found->second);
        }
    }
    const Hash256 local_script_hash = chem::cache::computeBuildScriptContentHash(local_script_files);

    // the build lab object file (cached)
    const auto labDir = resolve_rel_child_path_str(options->build_dir, "lab");
    const auto labModDir = resolve_rel_child_path_str(labDir, "chemical.lab");

    // create required directories
    create_dir(labDir);
    create_dir(labModDir);

    // figure out where to store the build lab object and dat file
    const auto buildLabObj = resolve_rel_child_path_str(labModDir, "build.lab.o");
    const auto buildLabTimestamp = resolve_rel_child_path_str(labModDir, "build.lab.dat");
    const auto buildLabSidecar = resolve_rel_child_path_str(labModDir, "build.lab.key");

    // Rollback toggle: with CHEM_DISABLE_INCREMENTAL_CACHE=1 the build-script
    // cache behaves exactly like the legacy timestamp-only implementation and
    // writes no new sidecar files.
    const bool incremental_cache_enabled = !chem::cache::incrementalCacheDisabledByEnv();
    Hash256 buildLabKey{};
    if (caching && options->is_build_lab_caching_enabled && incremental_cache_enabled) {
        const auto& cid = incrementalCompilerIdentity();
        const auto policy = makeIncrementalTargetPolicy(this, job, context);
        const Hash256 target_hash = chem::cache::computeTargetPolicyHash(policy);
        buildLabKey = chem::cache::computeBuildLabKey(
                cid.hash, target_hash, local_script_hash, std::string(path_view));
    }

    if(verbose) {
        std::cout << "[lab] processing build files of module dependencies from imports" << std::endl;
    }

    // direct module dependencies (in no valid order)
    auto& mod_dependencies = chemical_lab_module.dependencies;

    // based on imports figures out which modules have been imported
    for(auto& file : direct_files_in_lab) {
        for(const auto node : file.result->unit.scope.body.nodes) {
            if(node->kind() != ASTNodeKind::ImportStmt) {
                break;
            }
            const auto stmt = node->as_import_stmt_unsafe();
            auto result = path_handler.resolve_mod_dep_import(context, job, &chemical_lab_module, stmt, job->target_data, path_view);
            if(result.isSkipped()) {
                continue;
            }
            if(!result.error_message.empty()) {
                error_out(loc_man, node->encoded_location(), chem::string_view(result.error_message));
                return nullptr;
            }
            // get the module pointer
            // we must build their build.lab or chemical.mod into a LabModule*
            auto record = ModuleDependencyRecord{std::move(result.directory_path)};
            const auto mod = create_module_for_dependency(context, record, job);
            if(mod == nullptr) {
                return nullptr;
            }
            stmt->setResult(mod);
            mod_dependencies.emplace_back(mod);
        }
    }

    if(verbose) {
        std::cout << "[lab] determining files that belong to each dependency module" << std::endl;
    }

    // including all (+nested) dependencies in a single vector
    // sorted in the order of least dependence (flattened with all the dependencies in one vector)
    auto outModDependencies = flatten_dedupe_sorted(mod_dependencies);

    // zero out cached children, so they are calculated again during sym res
    zero_out_cached_children(outModDependencies);

    // figure out path for lab modules directory
    const auto lab_mods_dir = resolve_rel_child_path_str(options->build_dir, "lab/modules");

    // for each module, let's determine its files and whether it has changed
    for(const auto mod : outModDependencies) {

        // determining module's direct files
        processor.determine_module_files(mod);

        // we must recalculate which files have changed
        mod->has_changed = std::nullopt;

        // create the module directory
        create_mod_dir(this, LabJobType::CBI, lab_mods_dir, mod);

    }

    // since caching, determine if any file has changed
    if(caching) {

        if(verbose) {
            std::cout << "[lab] " << "determining if files have changed of current module" << std::endl;
        }

        // determine if build lab has changed (verbose/timestamp path is kept
        // for compatibility; the authoritative reuse gate is the content key
        // + object checksum sidecar installed below)
        const auto has_buildLabChanged = determine_if_files_have_changed(this, module_files, buildLabObj, buildLabTimestamp);
        (void) has_buildLabChanged;

        // if not a single module has changed, we consider it true
        bool has_any_changed = false;

        // check which modules have changed
        for (auto& dep: mod_dependencies) {
            const auto changed = has_module_changed(this, dep.module, lab_mods_dir, true, true);
            if (changed) {
                has_any_changed = true;
            }
        }

        const bool build_lab_key_valid = incremental_cache_enabled
                ? (options->is_build_lab_caching_enabled && !buildLabKey.isZero() &&
                   validateBuildLabObjectCache(buildLabObj, buildLabSidecar, buildLabKey))
                : !has_buildLabChanged;

        if (!has_any_changed && build_lab_key_valid) {

            // NOTE: there exists not a single module (or file) that has changed
            // also not a single file in the build.lab has changed and its object file also exists
            // which means we can safely link the previous object files again
            if(verbose) {
                std::cout << "[lab] " << "successfully reusing build lab at '" <<  buildLabObj << "'" << std::endl;
            }

            const std::string empty_debug_name;
            const auto state = setup_tcc_state(options->exe_path.data(), empty_debug_name, true, to_tcc_mode(options));
            if (state == nullptr) {
                std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset;
                std::cerr << "couldn't create tcc state for jit of cached build.lab object file" << std::endl;
                return nullptr;
            }

            // add final object file (of the build.lab we cached earlier)
            if (tcc_add_file(state, buildLabObj.data()) == -1) {
                std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "failed to add file '" << buildLabObj << "' in compilation of cached 'build.lab'" << std::endl;
                tcc_delete(state);
                return nullptr;
            }

            // prepare for jit
            prepare_tcc_state_for_jit(state);

            // import all compiler interfaces the modules require
            for (const auto mod: outModDependencies) {
                for (auto& interface: mod->compiler_interfaces) {
                    CompilerBinder::import_compiler_interface(interface, state);
                }
            }

            // relocate the code before calling
            if (tcc_relocate(state) == -1) {
                std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "failed to relocate cached build.lab" << std::endl;
                tcc_delete(state);
                return nullptr;
            }

            return state;

        }

    }

    if(verbose) {
        std::cout << "[lab] translating each dependency module" << std::endl;
    }

    // preparing translation
    c_visitor.prepare_translate();

    // processing flattened dependencies
    for(const auto mod : outModDependencies) {

        if(verbose) {
            std::cout << "[lab] " << "processing dependency module '" << mod->format() << '\'' << std::endl;
        }

        // compile the module
        const auto module_result = process_module_tcc_bm(mod, processor, c_visitor, job, lab_mods_dir, true, false, false);
        if(module_result != 0) {
            return nullptr;
        }

    }

    if(verbose) {
        std::cout << "[lab] symbol resolving current module" << std::endl;
    }

    // symbol resolve all the files in the module
    const auto sym_res_status = lab_processor.sym_res_module_seq(&chemical_lab_module);
    if(sym_res_status != 0) {
        return nullptr;
    }

    // type verify the module
    if(!lab_processor.type_verify_module_parallel(pool, &chemical_lab_module)) {
        return nullptr;
    }

    // the last build.lab file index (it will always be at last, unless some design change is made)
    const auto last_file_index = module_files.size() - 1;

    // allocating a name buffer, which we will use for all files
    constexpr auto nameBufferSize = 50;
    char nameBuffer[nameBufferSize];


    // what we must do is check that each build.lab gets an as_identifier + build.lab index as scope_name
    // which will mangle it differently from other build.lab files, and stop conflicts
    int i = 0;
    for (const auto file_ptr : module_files) {

        auto& file = *file_ptr;

        auto& result = file;

        // the last build.lab file is whose build method is to be called
        bool is_last = i == last_file_index;
        if (is_last) {

            auto found = find_lab_build_method(file.abs_path, file.unit.scope.body.nodes);
            if (!found) {
                return nullptr;
            }

            // TODO: we cannot verify the app build.lab method, because it
            // maybe actually a library being imported (due to a call from another build.lab)

            // expose the last file's build method, so it's callable
            found->set_specifier_fast(AccessSpecifier::Public);

        } else if (file.abs_path.ends_with(".lab") || file.abs_path.ends_with("chemical.mod")) {

            chem::string_view as_identifier = "";
            if(file.stmt == nullptr) {
#ifdef DEBUG
                CHEM_THROW_RUNTIME("stmt is nullptr");
#endif
            } else {
                as_identifier = file.stmt->getTopLevelAlias();
            }

            if (as_identifier.empty()) {

                std::cerr << "[lab] " << rang::fg::red << "error:" << rang::fg::reset << " lab file cannot be imported without an 'as' identifier in import statement '" << file.abs_path << '\'' << std::endl;
                return nullptr;

            } else {

                auto found = find_lab_build_method(file.abs_path, file.unit.scope.body.nodes);
                if (!found) {
                    return nullptr;
                }
                if (!verify_lib_build_func_type(found, file.abs_path)) {
                    return nullptr;
                }

                // writing file index to the name buffer
                int total_written = snprintf(nameBuffer, nameBufferSize, "_%d", i);

                // debug safety check
#ifdef DEBUG
                if(total_written < 0 || total_written >= nameBufferSize) {
                    CHEM_THROW_RUNTIME("integer conversion truncated or failed.");
                }
#endif

                // building the name string, for the build.lab which will be as_identifier + '_' + file_index
                const auto name_size = as_identifier.size() + total_written;
                const auto name_str = job_allocator->allocate_released_size(name_size + 1, 1); // 1 for the null terminator
                std::memcpy(name_str, as_identifier.data(), as_identifier.size());
                std::memcpy(name_str + as_identifier.size(), nameBuffer, static_cast<size_t>(total_written));
                name_str[name_size] = '\0';

                // now we create a new module scope on the job allocator, we will set this scope as parent of this file
                // this way the mangler will think this file belongs to this module (fictionally external) and use its scope and module
                const auto new_scope = new (job_allocator->allocate_released<ModuleScope>()) ModuleScope("lab", chem::string_view(name_str, name_size), &chemical_lab_module);
                file.module = new_scope;
                file.unit.scope.set_parent(new_scope);

            }
        }

        i++;
    }

    if(verbose) {
        std::cout << "[lab] translating current module to C" << std::endl;
    }

    // translate the module (declare + implement)
    lab_processor.translate_module(c_visitor, &chemical_lab_module);

    // end the translation (no more modules to translate)
    c_visitor.end_translate();

    // compiling the c output from build.labs
    auto str = c_visitor.writer.finalized_std_view();

    // should emit c file for the build.lab
    const auto emit_c = options->emit_c && options->is_build_lab_caching_enabled;
    // the path to the c file
    const auto labOutCPath = resolve_rel_child_path_str(labModDir, "build.lab.c");

    if(emit_c) {
        writeToFile(labOutCPath, str);
    }

    if(verbose) {
        std::cout << "[lab] compiling current module to object file for caching" << std::endl;
    }

    // let's first create an object file for build.lab (for caching)
    if(options->is_build_lab_caching_enabled) {

        const auto objRes = compile_c_string(options->exe_path.data(), str.data(), buildLabObj, false, false, to_tcc_mode(options));
        if (objRes == -1) {

            // emit c if not, because error occurred
            if(!emit_c) writeToFile(labOutCPath, str);

            std::cerr << "[lab] " << rang::fg::red << "error:" << rang::fg::reset
                      << " failed to compile 'build.lab' at '" << path << "' to object file, written to '"
                      << labOutCPath << '\'' << std::endl;

            // object file compilation failed: remove any sidecar so a stale
            // object is never promoted on the next run
            std::error_code sidecar_ec;
            std::filesystem::remove(buildLabSidecar, sidecar_ec);
        } else if (!buildLabKey.isZero()) {
            // publish the content key + object checksum atomically alongside
            // the freshly compiled object
            writeBuildLabObjectCacheSidecar(buildLabObj, buildLabSidecar, buildLabKey);
        }

        // since object file compilation was successful, we should save a timestamp
        save_mod_timestamp(module_files, std::string_view(buildLabTimestamp), options->out_mode);
    }

    // creating a new tcc state
    const std::string empty_debug_name;
    const auto state = setup_tcc_state(options->exe_path.data(), empty_debug_name, true, to_tcc_mode(options));
    if(state == nullptr) {
        // emit c if not, because error occurred
        if(!emit_c) writeToFile(labOutCPath, str);
        std::cerr << "[lab] " << rang::fg::red << "error:" << rang::fg::reset << "couldn't create tcc state for 'build.lab' file at '" << path << "', written to '" << labOutCPath << '\'' << std::endl;
        return nullptr;
    }

    // compiling the program
    if(tcc_compile_string(state, str.data()) == -1) {
        // emit c if not, because error occurred
        if(!emit_c) writeToFile(labOutCPath, str);
        std::cerr << "[lab] " << rang::fg::red <<  "error:" << rang::fg::reset << " couldn't compile 'build.lab' at '" << path << "', written to '" << labOutCPath << '\'' << std::endl;
        tcc_delete(state);
        return nullptr;
    }

    // prepare for jit
    prepare_tcc_state_for_jit(state);

    // import all compiler interfaces the lab files import
    // import all compiler interfaces the modules require
    for(const auto mod : outModDependencies) {
        for(auto& interface : mod->compiler_interfaces) {
            CompilerBinder::import_compiler_interface(interface, state);
        }
    }

    // add all library search paths
    for(auto& libSearchPath : job->lib_search_paths) {
        if (tcc_add_library_path(state, libSearchPath.data()) == -1) {
            std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "couldn't add library search path '" << libSearchPath << "' for build.lab at '" << path << '\'' << std::endl;
        }
    }

    // add all the link link libraries required
    for(auto& linkLib : job->link_libs) {
        if(tcc_add_library(state, linkLib.data()) == -1) {
            std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "couldn't link library '" << linkLib << "' for build.lab at '" << path << '\'' << std::endl;
        }
    }

    // relocate the code before calling
    tcc_relocate(state);

    // clear the output ptr
    c_visitor.writer.clear();

    // clear the allocators
    mod_allocator->clear();
    file_allocator->clear();

    // return the state
    return state;

}

LabModule* LabBuildCompiler::built_mod_file(LabBuildContext& context, const std::string_view& path, LabJob* job) {

    // create a directory for lab processing and dependent modules
    // we'll call it 'lab' inside the build directory
    const auto lab_dir = resolve_rel_child_path_str(options->build_dir, "lab");
    const auto lab_mods_dir = resolve_rel_child_path_str(lab_dir, "modules");

    // create lab dir and modules dir inside lab dir (lab, lab/modules)
    create_dir(lab_dir);
    create_dir(lab_mods_dir);

    // call the function
    const auto result = build_module_from_mod_file(
            context, path, job
    );

    return result;

}

int LabBuildCompiler::do_allocating(void* data, int(*do_jobs)(LabBuildCompiler*, void*)) {

    // allocating ast allocators
    const auto job_mem_size = 100000; // 100 kb
    const auto mod_mem_size = 100000; // 100 kb
    const auto file_mem_size = 100000; // 100 kb
    ASTAllocator _job_allocator(job_mem_size);
    ASTAllocator _mod_allocator(mod_mem_size);
    ASTAllocator _file_allocator(file_mem_size);

    // we switch these back, just in case, we had allocators already
    auto prev_job_allocator = job_allocator;
    auto prev_mod_allocator = mod_allocator;
    auto prev_file_allocator = file_allocator;

    // the allocators that will be used for all jobs
    set_allocators(&_job_allocator, &_mod_allocator, &_file_allocator);

    // do the jobs
    const auto result = do_jobs(this, data);

    // set allocators back to previous
    set_allocators(prev_job_allocator, prev_mod_allocator, prev_file_allocator);

    return result;

}

int LabBuildCompiler::do_allocating(const std::function<int()>& fn) {

    // allocating ast allocators
    const auto job_mem_size = 100000; // 100 kb
    const auto mod_mem_size = 100000; // 100 kb
    const auto file_mem_size = 100000; // 100 kb
    ASTAllocator _job_allocator(job_mem_size);
    ASTAllocator _mod_allocator(mod_mem_size);
    ASTAllocator _file_allocator(file_mem_size);

    // we switch these back, just in case, we had allocators already
    auto prev_job_allocator = job_allocator;
    auto prev_mod_allocator = mod_allocator;
    auto prev_file_allocator = file_allocator;

    // the allocators that will be used for all jobs
    set_allocators(&_job_allocator, &_mod_allocator, &_file_allocator);

    // do the jobs
    const auto result = fn();

    // set allocators back to previous
    set_allocators(prev_job_allocator, prev_mod_allocator, prev_file_allocator);

    return result;
}

int LabBuildCompiler::do_job_allocating(LabJob* job) {

    return do_allocating((void*) job, [](LabBuildCompiler* compiler, void* data) {

        const auto job = (LabJob*) data;
        return compiler->do_job(job);

    });

}

TCCState* LabBuildCompiler::built_lab_file(
        LabBuildContext& context,
        const std::string_view& path,
        bool mod_file_source
) {

    // this is host target data
    // since we are generating code for the target system
    // compiler specific target data is fine, except that the generated C
    // for a build.lab/chemical.mod file is always consumed by tcc (the JIT),
    // so the C backend must see tcc=true (e.g. no __float128 emission)
    auto targetData = create_jit_target_data();

    // a global interpret scope required to evaluate compile time things
    // empty target triple, because we are targeting the current system
    GlobalInterpretScope global(options->out_mode, targetData, nullptr, this, *job_allocator, type_builder, loc_man);

    // instantiations container holds the types
    InstantiationsContainer instContainer;

    // creating symbol resolver for build.lab files only
    SymbolResolver lab_resolver(binder, global, path_handler, controller, instContainer, coreNodes, implsIndex, options->is64Bit, *file_allocator, mod_allocator, job_allocator);

    // the processor that does everything for build.lab files only
    ASTProcessor lab_processor(
            path_handler,
            options,
            mod_storage,
            controller,
            loc_man,
            &lab_resolver,
            binder,
            type_builder,
            instContainer,
            *job_allocator,
            *mod_allocator,
            *file_allocator
    );

    // creates or rebinds the global container
    // empty target triple (current system)
    create_or_rebind_container(this, global, lab_resolver, targetData);

    // compiler interfaces the lab files imports
    CTranslationContext c_visitor(binder, global, mangler, *file_allocator, loc_man, coreNodes, implsIndex, options->debug_info, options->minify_c);
    ToCBackendContext c_context(&c_visitor);

    // set the backend context
    global.backend_context = &c_context;

    // create a directory for lab processing and dependent modules
    // we'll call it 'lab' inside the build directory
    const auto lab_dir = resolve_rel_child_path_str(options->build_dir, "lab");
    const auto lab_mods_dir = resolve_rel_child_path_str(lab_dir, "modules");

    // create lab dir and modules dir inside lab dir (lab, lab/modules)
    create_dir(lab_dir);
    create_dir(lab_mods_dir);

    // lets create the job for jit of build.lab/chemical.mod file
    LabJob build_job(LabJobType::JITExecutable, chem::string("build"), chem::string(""), chem::string(options->build_dir), options->def_out_mode);
    // explicitly sending an empty target triple
    // because this job is basically for executing the build.lab
    // it should always match the host system
    LabBuildContext::initialize_job(&build_job, options, "");

    // get build lab file into a tcc state
    const auto state = built_lab_file(
            context, path, lab_processor, c_visitor, mod_file_source, &build_job
    );

    return state;

}

int LabBuildCompiler::build_lab_file_no_alloc(
    LabBuildContext& context,
    const std::string_view& path,
    const std::string_view& outputPath,
    LabJob*& out_run_job
) {

    // mkdir the build directory
    create_dir(options->build_dir);

    // new root build script: reset the per-invocation build-script hash set
    clearBuildScriptHashes();
    setIncrementalBuildArgs(context.build_args);

    // get build lab file into a tcc state
    const auto state = built_lab_file(context, path, false);
    if(!state) {
        out_run_job = nullptr;
        return 1;
    }

    // automatic destroy
    TCCDeletor auto_del(state);

    // allocators
    auto& _job_allocator = *job_allocator;
    auto& _mod_allocator = *mod_allocator;
    auto& _file_allocator = *file_allocator;

    // clear everything from allocators before proceeding
    _job_allocator.clear();
    _mod_allocator.clear();
    _file_allocator.clear();

    // get the build method
    auto build = (LabJob*(*)(LabBuildContext*)) tcc_get_symbol(state, "chemical_lab_build");
    if(!build) {
        std::cerr << rang::fg::red << "[lab] couldn't get build function symbol in build.lab" << rang::fg::reset << std::endl;
        out_run_job = nullptr;
        return 1;
    }

    // clear the module storage
    // these modules were created to facilitate the build.lab generation
    // if not cleared, these modules will interfere with modules created for executable
    context.storage.clear();

    // call the root build.lab build's function
    prepare_jit_fault_reporting();
    const auto out_job = build(&context);
    out_run_job = out_job;

    if (out_job != nullptr) {

        // we must set the -o to this job
        auto& job_abs_path = out_job->abs_path;
        if (outputPath.empty()) {
            if (job_abs_path.empty()) {
                job_abs_path.append(out_job->name.to_view());
#ifdef _WIN32
                job_abs_path.append(".exe");
#endif
            }
        } else {
            job_abs_path.clear();
            job_abs_path.append(outputPath);
        }

        // default job attributes will be applied to this job
        out_job->attrs = options->default_job_attrs;

    }

    // the status for the main job
    int job_result = 0;

    // generating outputs (executables)
    for(auto& exe : executables) {

        // do the job
        const auto result = do_job(exe.get());
        if(result != 0) {
            job_result = result;
        }

        // check if job is optional and we need to quit on failure
        if(result != 0 && !exe->optional_job) {
            std::cerr << rang::fg::red << "[lab] " << "error performing job '" << exe->name.data() << "', returned status code " << result << rang::fg::reset << std::endl;
            break;
        }

        // clearing all allocations done in all the allocators
        _job_allocator.clear();
        _mod_allocator.clear();
        _file_allocator.clear();

    }

    return job_result;

}

int LabBuildCompiler::build_module_build_file_no_alloc(
        LabBuildContext& context,
        const std::string_view& path,
        LabJob* final_job,
        bool mod_file_source,
        bool promote_to_app
) {

    // `--web`: one build script, two passes (client + server). Handled before
    // anything else because the whole build is repeated, not one job. `web_side`
    // is what keeps a pass from recursing into this branch.
    if (options->web_build && options->web_side == WebSide::None && mod_file_source) {
        return build_web_module_no_alloc(context, path, final_job, promote_to_app);
    }

    // mkdir the build directory
    create_dir(options->build_dir);

    // new root build script: reset the per-invocation build-script hash set
    clearBuildScriptHashes();
    setIncrementalBuildArgs(context.build_args);

    // get chemical.mod file into a tcc state
    const auto state = built_lab_file(context, path, mod_file_source);
    if(!state) {
        return 1;
    }

    // automatic destroy
    TCCDeletor auto_del(state);

    // allocators
    auto& _job_allocator = *job_allocator;
    auto& _mod_allocator = *mod_allocator;
    auto& _file_allocator = *file_allocator;

    // clear everything from allocators before proceeding
    _job_allocator.clear();
    _mod_allocator.clear();
    _file_allocator.clear();

    // get the build method
    auto build = (LabModule*(*)(LabBuildContext*, LabJob*)) tcc_get_symbol(state, "chemical_lab_build");
    if(!build) {
        std::cerr << rang::fg::red << "[lab] couldn't get build function symbol in build.lab" << rang::fg::reset << std::endl;
        return 1;
    }

    // since promoting to an app
    // its an app level chemical.mod/build.lab (its not a nested one)
    // which means we should clear the module storage so it doesn't conflict with
    // the modules created during the build call below it
    if (promote_to_app) {
        context.storage.clear();
    }

    // call the root chemical.mod build's function
    prepare_jit_fault_reporting();
    const auto main_module = build(&context, final_job);
    if(main_module == nullptr) {
        return 1;
    }

    if(options->verbose) {
        print_module_indexers(main_module);
    }

    // if running via 'chemical run', promote library module to application
    // so the main function becomes the entry point (no_mangle)
    if(promote_to_app && main_module && main_module->package_kind == PackageKind::Library) {
        if (options->emit_js && !options->web_build) {
            // An explicit `--emit-js` on a library package builds a JS library:
            // the job keeps the library shape (no `main`, no entry module) and
            // `do_library_job` emits the module directory. `--web` sets
            // `emit_js` for its client pass too, so it is excluded here.
            final_job->type = LabJobType::Library;
        } else {
            main_module->package_kind = PackageKind::Application;
        }
    }

    // just put main the module as this job's dependency
    final_job->add_dependency(main_module);

    // lets compile any cbi jobs user may have specified
    for(auto& job : executables) {
        // `--web` runs this builder once per side with the same compiler-level
        // job list. A CBI is process-global, so a plugin job that already
        // succeeded in the first pass must not be rebuilt (its module cache and
        // JIT state belong to that pass).
        if(job->type == LabJobType::CBI && job->status == LabJobStatus::Success) {
            continue;
        }
        if(job->type == LabJobType::CBI) {
            const auto job_result = do_job(job.get());
            if(job_result != 0) {
                return job_result;
            }
        }
    }

    const auto job_result = do_job(final_job);
    if(job_result != 0) {
        std::cerr << rang::fg::red << "[lab] " << "error emitting executable, returned status code 1" << rang::fg::reset << std::endl;
    }

    // clearing all allocations done in all the allocators
    _job_allocator.clear();
    _mod_allocator.clear();
    _file_allocator.clear();

    return job_result;

}

int LabBuildCompiler::build_web_module_no_alloc(
        LabBuildContext& context,
        const std::string_view& path,
        LabJob* final_job,
        bool promote_to_app
) {
    const auto verbose = options->verbose;

    // The application's own build directory (where `build.lab`'s JIT cache lives)
    // stays as the caller set it, so the second pass reuses the compiled build
    // script. Each side gets a build directory of its own, so the two passes share
    // no object files, no `inst.names` journal and no `built_files` cache: a
    // client-only edit never invalidates a server object, and vice versa.
    const std::string base_dir = final_job->build_dir.empty()
                                 ? options->build_dir
                                 : final_job->build_dir.to_std_string();
    const std::string client_dir = resolve_rel_child_path_str(base_dir, "web-client");
    const std::string server_dir = resolve_rel_child_path_str(base_dir, "web-server");
    // Where the client bundle lands. Its entry module is `<stem>.mjs`; `index.mjs`
    // re-exports it plus `$run()` / `$find(name)`.
    const std::string client_assets_dir = resolve_rel_child_path_str(client_dir, "assets");

    // Saved so both passes leave the options exactly as they found them.
    const bool saved_emit_js = options->emit_js;
    const std::string saved_emit_js_dir = options->emit_js_dir;
    const WebSide saved_side = options->web_side;
    const bool saved_keep_main_mangled = options->keep_main_mangled;

    auto restore_options = [&]() {
        options->emit_js = saved_emit_js;
        options->emit_js_dir = saved_emit_js_dir;
        options->web_side = saved_side;
        options->keep_main_mangled = saved_keep_main_mangled;
    };

    // ── client side ─────────────────────────────────────────────────────────
    // Client first: the server build will consume this bundle (an `assets.ch`
    // generated from it as soon as the chunk graph lands), so the order is fixed
    // now rather than flipped later.
    if (verbose) {
        std::cout << "[lab] web build: client side (" << path << ")" << std::endl;
    }
    LabJob client_job(LabJobType::Executable, chem::string("web-client"),
                      chem::string(resolve_rel_child_path_str(client_assets_dir, "client.mjs")),
                      chem::string(client_dir), options->out_mode);
    LabBuildContext::initialize_job(&client_job, options, "");
    client_job.attrs = final_job->attrs;
    client_job.target_data.web = true;
    client_job.target_data.server = false;
    client_job.target_data.client = true;
    client_job.target_data.js = true;

    options->web_side = WebSide::Client;
    options->emit_js = true;
    options->emit_js_dir = client_assets_dir;
    // The bundle's entry point is the `client` module's `main`, so it keeps its
    // module mangling and `index.mjs` names it explicitly.
    options->keep_main_mangled = true;

    auto result = build_module_build_file_no_alloc(context, path, &client_job, true, promote_to_app);
    if (result != 0) {
        restore_options();
        std::cerr << rang::fg::red << "[lab] error: " << rang::fg::reset
                  << "web build: the client side failed; the server side was not built"
                  << std::endl;
        return result;
    }

    // ── server side ─────────────────────────────────────────────────────────
    if (verbose) {
        std::cout << "[lab] web build: server side (" << path << ")" << std::endl;
    }
    options->web_side = WebSide::Server;
    options->emit_js = false;
    options->emit_js_dir.clear();
    // A native executable needs the symbol spelled `main`.
    options->keep_main_mangled = false;

    final_job->target_data.web = true;
    final_job->target_data.server = true;
    final_job->target_data.client = false;
    final_job->target_data.js = false;
    final_job->build_dir.clear();
    final_job->build_dir.append(server_dir.data(), server_dir.size());

    result = build_module_build_file_no_alloc(context, path, final_job, true, promote_to_app);
    restore_options();
    if (result != 0) {
        std::cerr << rang::fg::red << "[lab] error: " << rang::fg::reset
                  << "web build: the server side failed" << std::endl;
        return result;
    }

    std::cout << "[lab] web build complete" << std::endl;
    std::cout << "[lab]   server executable : " << final_job->abs_path.to_std_string() << std::endl;
    std::cout << "[lab]   client bundle     : " << client_assets_dir << std::endl;
    return 0;
}

std::string LabBuildCompiler::get_commands_cache_dir() {
    auto home = getUserHomeDirectory();
    if (home.empty()) return "";
    auto chemical_dir = resolve_rel_child_path_str(home, ".chemical");
    return resolve_rel_child_path_str(chemical_dir, "commands");
}

std::unordered_map<std::string_view, bool> get_native_map() {
    return std::unordered_map<std::string_view, bool> {
            { "docgen", true },
            { "server", true }
    };
}

int LabBuildCompiler::run_invocation(
    LabBuildCompilerOptions& compiler_opts,
    const std::string& compiler_exe_path,
    const std::string& target,
    const std::vector<std::string_view>& args,
    OutputMode mode
) {
    bool is64Bit = true; // assume 64 bit for now, should be passed from options if possible
#ifdef _WIN32
    #ifndef _WIN64
        is64Bit = false;
    #endif
#endif

    // For local projects, build in the current directory's build folder
    // For remote/transformers, we'll override this once we have the module name
    compiler_opts.out_mode = mode;
    compiler_opts.def_out_mode = mode;

    CompilerBinder binder;
    LocationManager loc_man;
    LabBuildCompiler compiler(loc_man, binder, &compiler_opts);

    LabBuildContext context(compiler, compiler.path_handler, compiler.mod_storage, compiler.binder);

    // 0. Built-in: `chemical run tests [extra args]`
    //    Downloads the hosted test script via curl to a temp file, then executes it
    //    with a proper argv array — no shell quoting issues, output goes to current terminal.
    if (target == "tests") {
        std::error_code fs_ec;
        const auto tmp_dir = fs::temp_directory_path(fs_ec);
        if (fs_ec) {
            std::cerr << rang::fg::red << "error: " << rang::fg::reset
                      << "could not determine temp directory: " << fs_ec.message() << std::endl;
            return 1;
        }

        // On Windows, detect Git Bash / MSYS via the MSYSTEM env var.
        // If MSYSTEM is set we are inside a POSIX-like shell and can use bash.
#ifdef _WIN32
        const char* msystem_env = std::getenv("MSYSTEM");
        const bool use_bash = (msystem_env != nullptr && msystem_env[0] != '\0');
#else
        constexpr bool use_bash = true;
#endif

        // Pick the right script URL and temp filename
        const std::string script_url = use_bash
            ? "https://chemicallang.com/test.sh"
            : "https://chemicallang.com/test.ps1";
        const std::string tmp_script = (tmp_dir / (use_bash ? "chemical_run_tests.sh"
                                                             : "chemical_run_tests.ps1")).string();

        // --- Step 1: Download with curl (proper argv, no quoting) ---
        {
            std::string curl_exe  = "curl";
            std::string curl_flag = "-sSL";
            std::string curl_o    = "-o";
            // tmp_script and script_url contain no shell-special chars, safe as raw argv
            std::vector<char*> dl_argv = {
                const_cast<char*>(curl_exe.c_str()),
                const_cast<char*>(curl_flag.c_str()),
                const_cast<char*>(script_url.c_str()),
                const_cast<char*>(curl_o.c_str()),
                const_cast<char*>(tmp_script.c_str()),
                nullptr
            };
            const int dl_ret = launch_process_and_wait(
                dl_argv[0], dl_argv.data(), dl_argv.size() - 1
            );
            if (dl_ret != 0) {
                std::cerr << rang::fg::red << "error: " << rang::fg::reset
                          << "failed to download test script (curl exited " << dl_ret << ")" << std::endl;
                return dl_ret;
            }
        }

        // --- Step 2: Execute via proper argv (zero quoting issues) ---
        {
            // Build the argv list using stable std::string storage
            std::vector<std::string> argv_storage;
            if (use_bash) {
                argv_storage.emplace_back("bash");
                argv_storage.emplace_back(tmp_script);
            } else {
                argv_storage.emplace_back("powershell.exe");
                argv_storage.emplace_back("-NoProfile");
                argv_storage.emplace_back("-ExecutionPolicy");
                argv_storage.emplace_back("Bypass");
                argv_storage.emplace_back("-File");
                argv_storage.emplace_back(tmp_script);
            }
            // Forward any extra args the user gave (e.g. --tag v0.0.32)
            for (const auto& a : args) {
                argv_storage.emplace_back(a);
            }

            std::vector<char*> run_argv;
            run_argv.reserve(argv_storage.size() + 1);
            for (auto& s : argv_storage) {
                run_argv.push_back(const_cast<char*>(s.c_str()));
            }
            run_argv.push_back(nullptr);

            const int run_ret = launch_process_and_wait(
                run_argv[0], run_argv.data(), run_argv.size() - 1
            );

            // Best-effort cleanup of the temp script
            fs::remove(tmp_script, fs_ec);

            return run_ret;
        }
    }

    // Detection logic
    // 1. Is it a transformer? (Multiple args, first is likely a module, second is a file)
    if (args.size() >= 1) {
        auto& first_arg = target;
        std::string second_arg(args[0]);

        bool first_is_file = first_arg.ends_with(".lab") || first_arg.ends_with(".mod");
        bool second_is_file = second_arg.ends_with(".lab") || second_arg.ends_with(".mod");

        if (!first_is_file && second_is_file) {
            // Probably a transformer
            std::vector<std::string_view> transformer_args;
            for(size_t i = 1; i < args.size(); ++i) transformer_args.push_back(args[i]);

            return compiler.do_allocating([&]() -> int {
                return compiler.run_transformer(first_arg, second_arg, transformer_args, context);
            });
        }
    }

    // 2. Is it a native module
    {
        auto native_map = get_native_map();
        if(native_map.contains(target)) {
            return compiler.do_allocating([&]() -> int {
                return compiler.run_native_module(target, args, context);
            });
        }
    }

    // 3. Is it a local project?
    if (target.ends_with(".lab") || target.ends_with(".mod")) {
        return compiler.do_allocating([&]() -> int {
            compiler_opts.build_dir = resolve_sibling(target, "build");
#ifdef _WIN32
            auto exe_path = resolve_rel_child_path_str(compiler_opts.build_dir, "run.exe");
#else
            auto exe_path = resolve_rel_child_path_str(compiler_opts.build_dir, "run");
#endif
            return compiler.run_local_project(target, chem::string(exe_path), args, context);
        });

    }

    // 4. It's a remote module run
    return compiler.do_allocating([&]() -> int {
        return compiler.run_remote_module(target, args, context);
    });
}

static int launch_process_and_wait(const char* exe_str, const std::vector<std::string_view>& args) {
    // Run the executable
    std::vector<char*> argv;
    argv.push_back(const_cast<char*>(exe_str));
    for (const auto& arg : args) {
        argv.push_back(const_cast<char*>(arg.data()));
    }
    argv.push_back(nullptr);
    return launch_process_and_wait(exe_str, argv.data(), argv.size() - 1);
}

bool is_lab_file_app_level(LabBuildCompiler* compiler, const std::string& target) {
    // quickly parsing it to determine if its a app level build.lab file
    ModuleScope modScope("", "", nullptr);
    ASTFileResult labFileResult(0, target, &modScope);
    const auto source = ASTProcessor::make_file_input_source(target.c_str(), labFileResult);
    if (!source.has_value()){
        return 1;
    }
    const auto result = ASTProcessor::parse_chemical_file(
        labFileResult,
        0,
        target,
        ((InputSource*) &source.value()),
        compiler->loc_man,
        compiler->controller,
        compiler->binder,
        compiler->type_builder,
        *compiler->file_allocator,
        *compiler->file_allocator,
        *compiler->file_allocator,
        false,
        true,
        compiler->options->deny_legacy_lifetimes
    );
    if (result != 0) {
        return result;
    }
    for (const auto node : labFileResult.unit.scope.body.nodes) {
        if (node->kind() == ASTNodeKind::FunctionDecl) {
            const auto decl = node->as_function_unsafe();
            if (decl->name_view()== "build" && is_app_build_func(decl)) {
                 return true;
            }
        }
    }
    return false;
}

int LabBuildCompiler::run_local_project(
        const std::string& target,
        chem::string outputPath,
        const std::vector<std::string_view>& args,
        LabBuildContext& context
) {

    const auto is_lab_file = target.ends_with(".lab");
    if(is_lab_file) {
        if (is_lab_file_app_level(this, target)) {
            LabJob* run_job;
            const auto result = build_lab_file_no_alloc(context, target, outputPath.to_view(), run_job);
            if (result != 0) {
                return result;
            }
            if (run_job == nullptr) {
                std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "build function must return a job to run";
                return result;
            } else {
                if (run_job->type == LabJobType::Executable) {
                    return launch_process_and_wait(run_job->abs_path.data(), args);
                } else {
                    std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "unknown type of job returned which cannot be ran";
                    return result;
                }
            }
        }
    }

    // running the module level build.lab or chemical.mod
    auto& opts = *options;
    LabJob final_job(LabJobType::Executable, chem::string("main"), std::move(outputPath), chem::string(opts.build_dir), opts.out_mode);
    // explicitly sending empty target triple
    // job will always run on the host system
    LabBuildContext::initialize_job(&final_job, &opts, "");
    const auto result = build_module_build_file_no_alloc(context, target, &final_job, !is_lab_file, true);
    if (result == 0) {
        // Run the executable
        return launch_process_and_wait(final_job.abs_path.data(), args);
    }
    return result;
}

static int parse_version_part(std::string_view& v) {
    int res = 0;
    while (!v.empty() && isdigit(v[0])) {
        res = res * 10 + (v[0] - '0');
        v.remove_prefix(1);
    }
    return res;
}

int LabBuildCompiler::compare_remote_versions(const chem::string_view& v1_raw, const chem::string_view& v2_raw) {
    if (v1_raw == v2_raw) return 0;
    if (v1_raw.empty()) return -1;
    if (v2_raw.empty()) return 1;

    auto v1 = v1_raw.view();
    auto v2 = v2_raw.view();

    // Skip 'v' prefix if present
    if (!v1.empty() && v1[0] == 'v') v1.remove_prefix(1);
    if (!v2.empty() && v2[0] == 'v') v2.remove_prefix(1);

    while (!v1.empty() || !v2.empty()) {
        if (!v1.empty() && !isdigit(v1[0]) && v1[0] != '.') return -2;
        if (!v2.empty() && !isdigit(v2[0]) && v2[0] != '.') return -2;

        int n1 = parse_version_part(v1);
        int n2 = parse_version_part(v2);

        if (n1 < n2) return -1;
        if (n1 > n2) return 1;

        if (!v1.empty() && v1[0] == '.') v1.remove_prefix(1);
        if (!v2.empty() && v2[0] == '.') v2.remove_prefix(1);

        if (v1.empty() && v2.empty()) break;
    }

    return 0;
}

bool LabBuildCompiler::parse_remote_import_from(RemoteImport& import, ASTAllocator& allocator) {
    if (!import.mod_scope.empty() && !import.mod_name.empty()) {
        if (import.origin.empty()) {
             import.origin = chem::string_view("github.com");
        }
        return true;
    }

    auto from_path_view = import.from.view();
    if (from_path_view.empty()) return false;

    auto last_slash = from_path_view.find_last_of('/');

    chem::string mod_scope, mod_name, origin;
    bool has_remote_origin = false;

    if (last_slash != std::string_view::npos) {
        mod_name.append(from_path_view.substr(last_slash + 1));
        auto parent = from_path_view.substr(0, last_slash);
        auto second_slash = parent.find_last_of('/');
        if (second_slash != std::string_view::npos) {
             has_remote_origin = true;
             mod_scope.append(parent.substr(second_slash + 1));
             origin.append(parent.substr(0, second_slash));
        } else {
             mod_scope.append(parent);
             origin.append("github.com");
        }
    } else {
        mod_name.append(from_path_view);
        origin.append("github.com");
    }

    if (import.mod_scope.empty())
        import.mod_scope = { allocator.allocate_str(mod_scope.data(), mod_scope.size()) };
    if (import.mod_name.empty())
        import.mod_name = { allocator.allocate_str(mod_name.data(), mod_name.size()) };
    if (import.origin.empty()) {
        import.origin = { allocator.allocate_str(origin.data(), origin.size()) };
    }

    return !import.mod_name.empty();
}

struct RemoteRepoInfo {
    std::string url_path;
    // std::string storage_path;
    std::string target_dir;
};

static RemoteRepoInfo get_remote_repo_info(const std::string& remote_mods_dir, const RemoteImport& import) {
    RemoteRepoInfo info;
    auto& path = info.url_path;
    path += import.origin.view();
    path += '/';
    path += import.mod_scope.view();
    path += '/';
    path += import.mod_name.view();
    auto storage_path = path;
    // specified orphan branches should get a different name
    if (!import.branch.empty() && import.orphan_branch) {
        storage_path += '@';
        storage_path += import.branch.view();
    }
    if (!import.version.empty()) {
        storage_path += '@';
        storage_path += import.version.view();
    }
    if (!import.commit.empty()) {
        storage_path += '@';
        storage_path += import.commit.view();
    }
    info.target_dir = resolve_rel_child_path_str(remote_mods_dir, storage_path);
    return info;
}

int LabBuildCompiler::run_job(LabJob& final_job, const std::vector<std::string_view>& args, LabBuildContext& context) {
    // disable caching, because it causes generation of .dat and partial 2c files
    // we don't want these files being generated in the cache build directory
    options->is_caching_enabled = false;
    // disable build lab caching, we don't want to generate its .dat and partial 2c files
    options->is_build_lab_caching_enabled = false;

    // if remote imports succeeded, it must have lead to a single module
    // the first one
    if (final_job.dependencies.empty()) return 1;
    auto mod = final_job.dependencies[0].module;

    // clearing the remote imports from the final job
    // we've downloaded them, we still use do_job
    // do_job will again process remote imports, when we can just skip that
    final_job.remote_imports.clear();

    // since we are running it
    // we should ensure its main function automatically gets no_mangle
    mod->package_kind = PackageKind::Application;

    // lets compile any cbi jobs user may have specified
    for(auto& job : executables) {
        if(job->type == LabJobType::CBI && job.get() != &final_job) {
            const auto job_result = do_job(job.get());
            if(job_result != 0) {
                return job_result;
            }
        }
    }

    // do the actual job
    const auto job_result = do_job(&final_job);
    if(job_result == 0) {
        // removes downloaded sources + intermediate objects
        fs::remove_all(final_job.build_dir.to_view());
    } else {
        std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "emitting executable, returned status code 1" << std::endl;
    }

    // get allocators
    auto& _job_allocator = *job_allocator;
    auto& _mod_allocator = *mod_allocator;
    auto& _file_allocator = *file_allocator;

    // clearing all allocations done in all the allocators
    _job_allocator.clear();
    _mod_allocator.clear();
    _file_allocator.clear();

    // end if compilation failed
    if(job_result != 0) {
        return job_result;
    }

    // Run the executable
    return launch_process_and_wait(final_job.abs_path.data(), args);
}

int LabBuildCompiler::run_native_module(const std::string& target, const std::vector<std::string_view>& args, LabBuildContext& context) {

    auto cache_dir = get_commands_cache_dir();
    if (cache_dir.empty()) {
        std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "couldn't determine home directory for caching" << std::endl;
        return 1;
    }

    // the target dir is where we should store executable
    // inside target dir, create a build dir, which we should use for the build
    std::string target_dir_rel = "chemicallang/";
    target_dir_rel += target;
    auto target_dir = resolve_rel_child_path_str(cache_dir, target_dir_rel);

    // determine output path of the executable
    auto outputPath = chem::string();
    outputPath.append(target_dir);
    outputPath.append("/");
#ifdef _WIN32
    outputPath.append("run.exe");
#else
    outputPath.append("run");
#endif

    // lets check if executable already exists and invoke it
    // without downloading it
    if(options->is_caching_enabled && fs::exists(outputPath.to_view())) {
        // executable already exists
        return launch_process_and_wait(outputPath.data(), args);
    }

    // we will delete the build dir, this contains everything (remote modules, intermediate objects)
    auto build_dir = resolve_rel_child_path_str(target_dir, "build");

    // Ensure cache dir exists
    fs::create_directories(build_dir);

    // creating a executable job
    LabJob final_job(LabJobType::Executable, chem::string("main"), options->out_mode);
    // explicitly sending empty target triple
    // job is for host system, must not allow changing target
    LabBuildContext::initialize_job(&final_job, options, "");

    // this is where 'remote' directory will be created by process_remote_imports
    // we use build_dir, since we want to delete the downloaded sources at the end
    final_job.build_dir = chem::string(build_dir);
    // setting the absolute path to the executable
    final_job.abs_path.append(outputPath.to_view());

    // building a path to module and creating LabModule* out of it
    auto resolved = path_handler.resolve_native_lib(chem::string_view(target));
#ifdef DEBUG
    if(!fs::exists(resolved)) {
        CHEM_THROW_RUNTIME("native module directory expected to exist");
    }
#endif
    ModuleDependencyRecord record(resolved);
    const auto mod = create_module_for_dependency(context, record, &final_job);
    if(mod == nullptr) {
        return 1;
    }

    // adding the dependency on the job
    final_job.add_dependency(mod, nullptr);

    // the actual running of the job
    return run_job(final_job, args, context);

}

int LabBuildCompiler::run_remote_module(const std::string& target, const std::vector<std::string_view>& args, LabBuildContext& context) {

    auto cache_dir = get_commands_cache_dir();
    if (cache_dir.empty()) {
        std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "couldn't determine home directory for caching" << std::endl;
        return 1;
    }

    // the target dir is where we should store executable
    // inside target dir, create a build dir, which we should use for the build
    RemoteImport import { .from = chem::string_view(target) };
    if(!parse_remote_import_from(import, global_allocator)) {
        std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "couldn't parse the remote module string" << std::endl;
        return 1;
    }
    auto info = get_remote_repo_info(cache_dir, import);

    // determine output path of the executable
    auto outputPath = chem::string();
    outputPath.append(info.target_dir);
    outputPath.append("/");
#ifdef _WIN32
    outputPath.append("run.exe");
#else
    outputPath.append("run");
#endif

    // lets check if executable already exists and invoke it
    // without downloading it
    if(options->is_caching_enabled && fs::exists(outputPath.to_view())) {
        // executable already exists
        return launch_process_and_wait(outputPath.data(), args);
    }

    // we will delete the build dir, this contains everything (remote modules, intermediate objects)
    auto build_dir = resolve_rel_child_path_str(info.target_dir, "build");

    // Ensure cache dir exists
    fs::create_directories(build_dir);

    // creating a executable job
    LabJob final_job(LabJobType::Executable, chem::string("main"), options->out_mode);
    // explicitly sending empty target triple
    // job will run executable on the host system, must not allow changing target
    LabBuildContext::initialize_job(&final_job, options, "");
    // this is where 'remote' directory will be created by process_remote_imports
    // we use build_dir, since we want to delete the downloaded sources at the end
    final_job.build_dir = chem::string(build_dir);
    // setting the absolute path to the executable
    final_job.abs_path.append(outputPath.to_view());

    // add the user's requested command module as a remote import to the job
    auto sym_info = (DependencySymbolInfo*) global_allocator.allocate_released_size(sizeof(DependencySymbolInfo), alignof(DependencySymbolInfo));
    *sym_info = { .location = 0 };
    import.requesters.push_back({ nullptr, sym_info });
    if (!add_remote_import(&final_job, import)) return 1;

    // this will process remote imports recursively, and add to the job
    if (process_remote_imports(context, &final_job) != 0) {
        return 1;
    }

    // run the actual job
    return run_job(final_job, args, context);

}

int LabBuildCompiler::local_or_remote_project_to_module(
        LabJob* job,
        const std::string& target,
        const std::string& cache_dir,
        LabBuildContext& context
) {
    const auto is_mod_transformer = target.ends_with(".mod");
    if (!is_mod_transformer && !target.ends_with(".lab")) {

        // the target dir is where we should store executable
        // inside target dir, create a build dir, which we should use for the build
        RemoteImport import { .from = chem::string_view(target) };
        if(!parse_remote_import_from(import, global_allocator)) {
            std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "couldn't parse the remote module string" << std::endl;
            return 1;
        }
        auto info = get_remote_repo_info(cache_dir, import);

        // we will delete the build dir, this contains everything (remote modules, intermediate objects)
        auto build_dir = resolve_rel_child_path_str(info.target_dir, "build");

        // Ensure cache dir exists
        fs::create_directories(build_dir);

        // this is where 'remote' directory will be created by process_remote_imports
        // we use build_dir, since we want to delete the downloaded sources at the end
        job->build_dir = chem::string(build_dir);

        // add the user's requested command module as a remote import to the job
        auto sym_info = (DependencySymbolInfo*) global_allocator.allocate_released_size(sizeof(DependencySymbolInfo), alignof(DependencySymbolInfo));
        *sym_info = { .location = 0 };
        import.requesters.push_back({ nullptr, sym_info });
        if (!add_remote_import(job, import)) return 1;

        // this will process remote imports recursively, and add to the job
        if (process_remote_imports(context, job) != 0) {
            return 1;
        }

        // disable caching, because it causes generation of .dat and partial 2c files
        // we don't want these files being generated in the cache build directory
        options->is_caching_enabled = false;
        // disable build lab caching, we don't want to generate its .dat and partial 2c files
        options->is_build_lab_caching_enabled = false;

        // clearing the remote imports from the final job
        // we've downloaded them, we still use do_job
        // do_job will again process remote imports, when we can just skip that
        job->remote_imports.clear();

    } else {

        // get chemical.mod/build.lab file into a tcc state
        const auto state = built_lab_file(context, target, is_mod_transformer);
        if(!state) {
            return 1;
        }

        // automatic destroy
        TCCDeletor auto_del(state);

        // get the build method
        auto build = (LabModule*(*)(LabBuildContext*, LabJob*)) tcc_get_symbol(state, "chemical_lab_build");
        if(!build) {
            std::cerr << rang::fg::red << "[lab] couldn't get build function symbol in build.lab" << rang::fg::reset << std::endl;
            return 1;
        }

        // clear the module storage
        // these modules were created to facilitate the build.lab generation
        // if not cleared, these modules will interfere with modules created for executable
        context.storage.clear();

        // call the root chemical.mod build's function
        prepare_jit_fault_reporting();
        const auto main_module = build(&context, job);
        if(main_module == nullptr) {
            return 1;
        }

        // just put main the module as this job's dependency
        job->add_dependency(main_module);

    }

    return 0;

}

std::string get_transformers_cache_dir() {
    auto home = getUserHomeDirectory();
    if (home.empty()) return "";
    auto chemical_dir = resolve_rel_child_path_str(home, ".chemical");
    return resolve_rel_child_path_str(chemical_dir, "transformers");
}


int LabBuildCompiler::run_transformer(const std::string& transformer, const std::string& target, const std::vector<std::string_view>& args, LabBuildContext& context) {

    // the cbi job for the transformer module
    // created so we can store remote imports here
    LabJob transformer_job(LabJobType::CBI, chem::string("main"), options->out_mode);
    // explicitly sending empty target triple
    // job is for host system, must not changing target triple
    LabBuildContext::initialize_job(&transformer_job, options, "");

    // It's a remote transformer, download it
    auto cache_dir = get_transformers_cache_dir();
    if (cache_dir.empty()) return 1;

    // create and set build directory
    auto build_dir_path = resolve_rel_child_path_str(cache_dir, transformer);
    fs::create_directories(build_dir_path);
    options->build_dir = build_dir_path;
    transformer_job.build_dir = chem::string(build_dir_path);

    // native transformer names
    bool is_native = false;
    if(transformer == "refgen") {
        is_native = true;
    }

    if(is_native) {
        auto native_path = path_handler.resolve_native_lib(chem::string_view(transformer));
        if(native_path.empty()) {
            std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "couldn't find native transformer '" << transformer << "'" << std::endl;
            return 1;
        }

        // search for a build file (chemical.mod or build.lab)
        bool is_mod_file_source = true;
        auto build_file_path = native_path + "/chemical.mod";
        if(!fs::exists(build_file_path)) {
            build_file_path = native_path + "/build.lab";
            if(fs::exists(build_file_path)) {
                is_mod_file_source = false;
            } else {
                std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "couldn't find a build file 'chemical.mod' or 'build.lab' for '" << transformer << "'" << std::endl;
                return 1;
            }
        }

        const auto status = local_or_remote_project_to_module(&transformer_job, build_file_path, cache_dir, context);
        if(status != 0) return status;

    } else {

        // compile transformer job to a module
        const auto status = local_or_remote_project_to_module(&transformer_job, transformer, cache_dir, context);
        if(status != 0) return status;

    }

    // first lets execute any cbi jobs, present before, except the final job (done explicitly)
    for(auto& job : executables) {
        if(job->type == LabJobType::CBI && job.get() != &transformer_job) {
            const auto job_result = do_job(job.get());
            if(job_result != 0) {
                return job_result;
            }
        }
    }

    // allocators
    auto& _job_allocator = *job_allocator;
    auto& _mod_allocator = *mod_allocator;
    auto& _file_allocator = *file_allocator;

    // clearing all allocations done in all the allocators
    _job_allocator.clear();
    _mod_allocator.clear();
    _file_allocator.clear();

    // do the actual job
    const auto result = do_job(&transformer_job);
    if(result != 0) {
        return result;
    }

    // clear everything, since now cbi has been built
    mod_storage.clear();
    // clearing all allocations done in all the allocators
    _job_allocator.clear();
    _mod_allocator.clear();
    _file_allocator.clear();

    // check other transformer contains at least a single module
    if(transformer_job.dependencies.empty()) {
        std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "couldn't find the transformer module" << std::endl;
        return 1;
    }

    // creating a job for the target
    LabJob other_job(LabJobType::ProcessingOnly, chem::string("target"), options->out_mode);
    LabBuildContext::initialize_job(&other_job, options);
    other_job.build_dir = chem::string(build_dir_path);

    // disable caching, we must always reparse for a transformation job
    options->is_caching_enabled = false;
    options->is_build_lab_caching_enabled = false;

    // compile the other module job to a module
    auto target_to_mod_status = local_or_remote_project_to_module(&other_job, target, cache_dir, context);
    if(target_to_mod_status != 0) {
        return target_to_mod_status;
    }

    // check other job contains at least a single module
    if(other_job.dependencies.empty()) {
        std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "couldn't find the target module" << std::endl;
        return 1;
    }

    // an interpretation scope for interpreting compile time function calls
    GlobalInterpretScope global(other_job.mode, other_job.target_data, nullptr, this, *job_allocator, type_builder, loc_man);

    // The libraries being analyzed (fs/net/http async wrappers) are written against
    // the async lowering, where an `async func`'s declared return type is rewritten
    // to `FutureHandle<T>`. Without a backend context, signature linking keeps the
    // source return type while type verification still expects consistency, so
    // analyzing e.g. `net/async.ch` fails. Give the analysis the same C backend
    // context a real build uses so signatures and bodies agree.
    CTranslationContext transformer_c_visitor(binder, global, mangler, *file_allocator, loc_man, coreNodes, implsIndex, options->debug_info, options->minify_c);
    ToCBackendContext transformer_c_context(&transformer_c_visitor);
    global.backend_context = (BackendContext*) &transformer_c_context;

    // we hold the instantiated types inside this container
    InstantiationsContainer instContainer;

    // a new symbol resolver for every executable
    SymbolResolver resolver(binder, global, path_handler, controller, instContainer, coreNodes, implsIndex, options->is64Bit, *file_allocator, mod_allocator, job_allocator);

    // creating a ast processor is required
    ASTProcessor processor(path_handler, options, mod_storage, controller, loc_man, &resolver, binder, type_builder, instContainer, *job_allocator, *mod_allocator, *file_allocator);

    // create or rebind the global container (comptime functions like intrinsics namespace)
    create_or_rebind_container(this, global, resolver, other_job.target_data);

    // flatten the modules of other job, which is going to be processed by transformer
    auto outMods = flatten_dedupe_sorted(other_job.dependencies);

    // figuring out direct files in each module
    // for each module, let's determine its files and whether it has changed
    for(const auto mod : outMods) {

        // determining module's direct files
        processor.determine_module_files(mod);

    }

    // the transformer context is passed
    TransformerContext transformer_context(&other_job, this, &processor, std::move(outMods));

    // lets see if the transformer init function is available
    const auto transformer_main_fn = binder.findHook("transformer_main", CBIFunctionType::TransformerMain);
    if(transformer_main_fn == nullptr) {
        std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "couldn't find function transformer_main" << std::endl;
        return 1;
    }

    // Invoke transformer_init
    std::vector<char*> argv;
    argv.push_back(const_cast<char*>(transformer.c_str()));
    for (const auto& arg : args) argv.push_back(const_cast<char*>(arg.data()));
    argv.push_back(nullptr);

    // transformer main
    const auto transformer_main = (int(*)(TransformerContext*, int, char**)) transformer_main_fn;

    // transformer context would automatically allow us to compile the module however we want
    return transformer_main(&transformer_context, (int)argv.size() - 1, argv.data());

}


LabBuildCompiler::~LabBuildCompiler() {
    GlobalInterpretScope::dispose_container(container);
}

bool LabBuildCompiler::add_remote_import(LabJob* job, RemoteImport& import, ConflictResolutionStrategy strategy) {
    if (!parse_remote_import_from(import, global_allocator)) {
        return false;
    }

    std::lock_guard<std::mutex> lock(job->mutex);

    std::string key;
    key.reserve(import.origin.size() + import.mod_scope.size() + import.mod_name.size() + 2);
    key.append(import.origin.view());
    key.append("/");
    key.append(import.mod_scope.view());
    key.append("/");
    key.append(import.mod_name.view());

    // orphan branches only conflict with themselves
    if (import.orphan_branch && !import.branch.empty()) {
        key.append("/");
        key.append(import.branch.view());
    }

    // subdirs don't conflict with each other unless same
    // so we add them into the key
    if (!import.subdir.empty()) {
        key.append("/");
        key.append(import.subdir.view());
    }

    auto it_idx = job->remote_import_index.find(key);
    if (it_idx != job->remote_import_index.end()) {
        auto& existing = *job->remote_imports[it_idx->second].get();
        bool keep_existing = true;
        int res = resolve_remote_import_conflict(strategy == ConflictResolutionStrategy::Default ? job->conflict_strategy : strategy, existing, import, keep_existing);
        if (res != 0) return false;

        const auto already_built = existing.built_module;
        if (already_built != nullptr) {
            // since its already built, we would not want to add it again
            for (auto& req : import.requesters) {
                req.requester->add_dependency(already_built, req.symbol_info);
            }
            return true;
        }

        // merge requesters
        std::vector<RemoteImportRequester> merged_requesters = std::move(existing.requesters);
        for(auto& req : import.requesters) {
            merged_requesters.push_back(req);
        }

        if (!keep_existing) {
            existing = std::move(import);
        }
        existing.requesters = std::move(merged_requesters);
        return true;
    }

    job->remote_import_index[key] = job->remote_imports.size();
    const auto heapRemoteImport = new RemoteImport{};
    *heapRemoteImport = std::move(import);
    job->remote_imports.emplace_back(heapRemoteImport);
    return true;
}

int LabBuildCompiler::resolve_remote_import_conflict(ConflictResolutionStrategy strategy, RemoteImport& existing, RemoteImport& current, bool& keep_existing) {
    if (strategy == ConflictResolutionStrategy::OverridePrevious) {
        keep_existing = false;
        return 0;
    }
    if (strategy == ConflictResolutionStrategy::KeepPrevious) {
        keep_existing = true;
        return 0;
    }

    // 1 - if the versions / commit hash / branch are same, this means its just a duplicate
    if (existing.version == current.version &&
        existing.branch == current.branch &&
        existing.commit == current.commit &&
        existing.subdir == current.subdir) {
        keep_existing = true;
        return 0;
    }

    if (strategy == ConflictResolutionStrategy::RaiseError) {
        std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset;
        std::cerr << "version conflict detected for remote import '" << existing.from << "'\n";
        std::cerr << "  first requested version: " << (existing.version.empty() ? (existing.commit.empty() ? existing.branch : existing.commit) : existing.version) << "\n";
        // for now just show the first requester's location
        if (!existing.requesters.empty())
            std::cerr << " at " << loc_man.formatLocation(existing.requesters[0].symbol_info->location) << '\n';
        std::cerr << "  second requested version: " << (current.version.empty() ? (current.commit.empty() ? current.branch : current.commit) : current.version) << "\n";
        if (!current.requesters.empty())
            std::cerr << " at " << loc_man.formatLocation(current.requesters[0].symbol_info->location) << '\n';
        return 1;
    }

    int cmp = compare_remote_versions(existing.version, current.version);
    if (cmp == -2) {
        // Fallback to RaiseError if versions are incomparable
        return resolve_remote_import_conflict(ConflictResolutionStrategy::RaiseError, existing, current, keep_existing);
    }

    if (strategy == ConflictResolutionStrategy::PreferNewerVersion) {
        keep_existing = (cmp >= 0);
    } else if (strategy == ConflictResolutionStrategy::PreferOlderVersion) {
        keep_existing = (cmp <= 0);
    } else {
        // Default (was hopefully resolved to a specific strategy above, but if not, prefer newer)
        keep_existing = (cmp >= 0);
    }

    return 0;
}

struct RemoteImportProgress {
    std::mutex mutex;
    std::atomic<int> total;
    std::atomic<int> completed{0};
    int last_width{0};
    bool is_first_time_printing = true;
    std::vector<std::string> errors;

    RemoteImportProgress(int total) : total(total) {}

    void add_to_total(int n) {
        total += n;
    }

    void add_error(std::string msg) {
        std::lock_guard<std::mutex> lock(mutex);
        errors.push_back(std::move(msg));
    }

    void update() {
        int done = ++completed;
        int current_total = total.load();
        if (current_total == 0) return;

        std::lock_guard<std::mutex> lock(mutex);

        float progress = (float)done / current_total;
        int bar_width = 30;
        int pos = (int)(bar_width * progress);

        std::string output;
        output.reserve(128);

        if (!is_first_time_printing)
            output += '\r';
        else
            is_first_time_printing = false;

        output += "[lab] downloading [";

        for (int i = 0; i < bar_width; ++i) {
            if (i < pos) output += '=';
            else if (i == pos) output += '>';
            else output += ' ';
        }

        output += "] ";
        output += std::to_string((int)(progress * 100));
        output += "% (";
        output += std::to_string(done);
        output += "/";
        output += std::to_string(current_total);
        output += ")";

        if (output.size() < last_width)
            output.append(last_width - output.size(), ' ');

        last_width = output.size();

        std::cout << output << std::flush;
    }

    void finish() {
        int current_total = total.load();
        int done = completed.load();

        {
            std::lock_guard<std::mutex> lock(mutex);
            if (done >= current_total && errors.empty() && current_total > 0) {
                // Keep the 100% status on screen and move to next line
                std::cout << std::endl;
            } else {
                // Clear the line if there were errors or if it was interrupted
                std::cout << "\r";
                for (int i = 0; i < last_width; ++i) std::cout << " ";
                std::cout << "\r" << std::flush;
            }

            if (!errors.empty()) {
                for (const auto& err : errors) {
                    std::cerr << err;
                }
                errors.clear();
            }
        }

        is_first_time_printing = true;
        last_width = 0;
    }
};

#ifdef _WIN32
#include <io.h>
#else
#include <unistd.h>
#endif

static int run_git_and_capture(const std::string& cmd, std::string& output) {
#ifdef _WIN32
    FILE* pipe = _popen(cmd.c_str(), "r");
#else
    FILE* pipe = popen(cmd.c_str(), "r");
#endif
    if (!pipe) return -1;
    char buffer[4096];
    int fd = fileno(pipe);
    while (true) {
#ifdef _WIN32
        int bytes_read = _read(fd, buffer, sizeof(buffer));
#else
        ssize_t bytes_read = read(fd, buffer, sizeof(buffer));
#endif
        if (bytes_read > 0) {
            output.append(buffer, (size_t)bytes_read);
        } else if (bytes_read == 0) {
            break;
        } else {
#ifndef _WIN32
            if (errno == EINTR) continue;
#endif
            break;
        }
    }
#ifdef _WIN32
    return _pclose(pipe);
#else
    return pclose(pipe);
#endif
}

static int download_remote_import(
    LabBuildContext& context,
    LabBuildCompiler* compiler,
    LabJob* job,
    RemoteImport* import,
    RemoteImportProgress& progress
) {
    const auto job_build_dir = job->build_dir.to_std_string();
    auto remote_mods_dir = resolve_rel_child_path_str(job_build_dir, "remote");

    auto info = get_remote_repo_info(remote_mods_dir, *import);
    auto target_dir = info.target_dir;

    {
        std::unique_lock<std::mutex> lock(compiler->download_mutex);
        compiler->download_cv.wait(lock, [&]() {
            return compiler->downloading_dirs.find(target_dir) == compiler->downloading_dirs.end();
        });
        compiler->downloading_dirs.insert(target_dir);
    }

    struct DownloadGuard {
        LabBuildCompiler* comp;
        std::string dir;
        DownloadGuard(LabBuildCompiler* c, std::string d) : comp(c), dir(std::move(d)) {}
        ~DownloadGuard() {
            std::lock_guard<std::mutex> lock(comp->download_mutex);
            comp->downloading_dirs.erase(dir);
            comp->download_cv.notify_all();
        }
    } guard(compiler, target_dir);

    if(!fs::exists(target_dir)) {
        fs::create_directories(fs::path(target_dir).parent_path());

        auto url = info.url_path;
        if (url.find("://") == std::string::npos && url.find("git@") != 0) {
            url = "https://" + url;
        }

#ifdef _WIN32
        std::string git_base = "git -c advice.detachedHead=false ";
        std::string null_dev = "NUL";
#else
        std::string git_base = "GIT_TERMINAL_PROMPT=0 GIT_ASKPASS=true SSH_ASKPASS=true git -c advice.detachedHead=false ";
        std::string null_dev = "/dev/null";
#endif
        std::vector<std::string> arg_list;

        if(!import->commit.empty()) {
             fs::create_directories(target_dir);
             auto commit_str = import->commit.str();
             arg_list.push_back("-C \"" + target_dir + "\" init --quiet");
             arg_list.push_back("-C \"" + target_dir + "\" remote add origin \"" + url + "\"");
             arg_list.push_back("-C \"" + target_dir + "\" fetch --quiet --depth 1 origin \"" + commit_str + "\"");
             arg_list.push_back("-C \"" + target_dir + "\" checkout --quiet FETCH_HEAD");
        } else {
            auto& version_or_branch = import->version.empty() ? import->branch : import->version;
            if(version_or_branch.empty()) {
                arg_list.push_back("clone --quiet --depth 1 \"" + url + "\" \"" + target_dir + "\"");
            } else {
                arg_list.push_back("clone --quiet --depth 1 --branch \"" + version_or_branch.str() + "\" \"" + url + "\" \"" + target_dir + "\"");
            }
        }

        for (const auto& args : arg_list) {
            std::string cmd = git_base + args + " < " + null_dev + " 2>&1";
            std::string output;
            int result = run_git_and_capture(cmd, output);
            if (result != 0) {
                std::stringstream ss;
                ss << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "failed to download remote import";
                ss << " from '" << import->from << "'\n";
                ss << "[git] " << output << "\n";
                progress.add_error(ss.str());
                return result;
            }
        }
    }

    ModuleDependencyRecord record{ "" };
    if (import->subdir.empty()) {
        record.module_dir_path = target_dir;
    } else {
        record.module_dir_path = resolve_rel_child_path_str(target_dir, import->subdir.view());
    }

    auto mod = compiler->create_module_for_dependency(context, record, job);

    if (mod == nullptr) {
        std::stringstream ss;
        ss << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "failed to initialize module after download from '" << import->from << "'\n";
        progress.add_error(ss.str());
        return 1;
    }

    if(mod->scope_name != import->mod_scope) {
        mod->scope_name.clear();
        mod->scope_name.append(import->mod_scope);
    }
    // this module came from a remote import: mark it so its tests are excluded
    // from test runs by default
    mod->is_remote = true;
    // if(mod->name != import->mod_name) {
    //     mod->name.clear();
    //     mod->name.append(import->mod_name);
    // }

    // quickly set it to built_module, so new requesters happen on this remote import
    import->built_module = mod;

    // set to all the requesters who requested for this module
    std::lock_guard<std::mutex> lock(job->mutex);
    for (auto& req_info : import->requesters) {
        if(req_info.requester) {
            req_info.requester->add_dependency(mod, req_info.symbol_info);
        } else {
            job->add_dependency(mod, req_info.symbol_info);
        }
    }
    return 0;

}

int LabBuildCompiler::process_remote_imports(LabBuildContext& context, LabJob* job) {
    if(job->remote_imports.empty()) {
        return 0;
    }

    RemoteImportProgress progress(0);
    size_t processed_count = 0;
    int final_status = 0;

    while (true) {
        std::vector<RemoteImport*> wave_ptrs;
        {
            std::lock_guard<std::mutex> lock(job->mutex);
            if (processed_count >= job->remote_imports.size()) {
                break;
            }
            for (size_t i = processed_count; i < job->remote_imports.size(); ++i) {
                wave_ptrs.push_back(job->remote_imports[i].get());
            }
            processed_count = job->remote_imports.size();
        }

        if (wave_ptrs.empty()) break;

        progress.add_to_total((int)wave_ptrs.size());
        std::cout << "[lab] processing " << wave_ptrs.size() << " remote imports (wave)" << std::endl;

        std::vector<std::future<int>> futures;
        futures.reserve(wave_ptrs.size());
        // safety net : no task pushed here may outlive this function. The loop below joins
        // every future with get(), but if one of them throws the remaining futures would be
        // destroyed without waiting, leaving tasks running against this compiler and the
        // context/job/progress they captured
        JoinedTasks<int> joined(futures);

        for(auto import : wave_ptrs) {
            futures.emplace_back(pool.push([this, &context, job, import, &progress](int id) {
                auto result = download_remote_import(context, this, job, import, progress);
                progress.update();
                return result;
            }));
        }

        for(auto& f : futures) {
            auto status = f.get();
            if(status != 0) {
                final_status = status;
            }
        }

        progress.finish();

        if (final_status != 0) break;
    }

    return final_status;
}

int LabBuildCompiler::do_interpretation_job(LabJob* job) {

    const auto verbose = options->verbose;
    begin_job_print(job);

    if(verbose) {
        std::cout << "[lab] " << "flattening the module structure" << std::endl;
    }

    // process remote imports
    LabBuildContext context(*this, path_handler, mod_storage, binder);
    auto ri_res = process_remote_imports(context, job);
    if(ri_res != 0) return ri_res;

    if (job->attrs.download_only) {
        return 0;
    }

    // flatten the dependencies
    auto dependencies = flatten_dedupe_sorted(job->dependencies);

    // zero out cached children, so they are calculated again during sym res
    zero_out_cached_children(dependencies);

    // build dir
    auto build_dir = job->build_dir.to_std_string();
    create_job_build_dir(verbose, build_dir);
    auto mods_dir = resolve_rel_child_path_str(build_dir, "modules");
    create_dir(mods_dir);

    // for each module, determine its files
    for (const auto mod : dependencies) {
        ASTProcessor::determine_module_files(path_handler, loc_man, mod);
        mod->has_changed = std::nullopt;
        create_mod_dir(this, job->type, mods_dir, mod);
    }

    if(verbose) {
        std::cout << "[lab] " << "allocating instances objects required for building" << std::endl;
    }

    // The interpretation job lowers every module to MIR and runs the MIR
    // interpreter. `interpretation_mode` is off so the tests take the compiled
    // (`printf`) branches: interpretation is the same semantics as the code
    // generators, executed by a different engine. See
    // lang/docs/mir-interpretation-plan.md.
    GlobalInterpretScope global(job->mode, job->target_data, nullptr, this, *job_allocator, type_builder, loc_man, false);

    // we hold the instantiated types inside this container
    InstantiationsContainer instContainer;

    // a new symbol resolver
    SymbolResolver resolver(binder, global, path_handler, controller, instContainer, coreNodes, implsIndex, options->is64Bit, *file_allocator, mod_allocator, job_allocator);

    // the processor we use
    ASTProcessor processor(path_handler, options, mod_storage, controller, loc_man, &resolver, binder, type_builder, instContainer, *job_allocator, *mod_allocator, *file_allocator);

    // create or rebind the global container (comptime functions like intrinsics namespace)
    create_or_rebind_container(this, global, resolver, job->target_data);

    // One shared MIR module/arena across all source modules, and a CVisitor the
    // lowering uses exactly as the compile paths do.
    mir::MIRInterpProgram mir_program;
    CTranslationContext mir_c_visitor(binder, global, mangler, *file_allocator, loc_man,
                                      coreNodes, implsIndex, options->debug_info,
                                      options->minify_c);
    ToCBackendContext mir_c_context(&mir_c_visitor);
    global.backend_context = &mir_c_context;
    processor.mir_interp_program = &mir_program;
    mir_c_visitor.prepare_translate();

    // process each module: parse, symres, typecheck (no C translation)
    const auto total_modules = dependencies.size();
    size_t mod_index = 0;
    for(auto mod : dependencies) {
        ++mod_index;
        std::cout << "[lab] Processing module " << mod_index << " of " << total_modules << " (" << *mod << ")" << std::endl;

        if(verbose) {
            std::cout << "[lab] " << "processing module '" << mod->name << "'" << std::endl;
        }

        // skip non-chemical modules
        switch (mod->type) {
            case LabModuleType::CFile:
            case LabModuleType::CPPFile:
            case LabModuleType::ObjFile:
                if(verbose) {
                    std::cout << "[lab] " << "skipping c/c++/obj module '" << *mod << "' in interpretation job" << std::endl;
                }
                continue;
            default:
                break;
        }

        // parse the module files
        const auto parse_success = processor.import_module_files_direct(pool, mod->direct_files, mod);
        if(!parse_success) {
            if(verbose) {
                std::cout << "[lab] " << "parsing failure in the module " << *mod << std::endl;
            }
            return 1;
        }

        // symbol resolve
        const auto sym_res_status = processor.sym_res_module(mod, pool);
        if(sym_res_status != 0) {
            std::cout << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "failure during symbol resolution in the module " << *mod << std::endl;
            return sym_res_status;
        }

        // type verify
        if(!processor.type_verify_module_parallel(pool, mod)) {
            if(verbose) {
                std::cout << "[lab] " << "failure during type verification in the module " << *mod << std::endl;
            }
            return 1;
        }

        // lower the module's function bodies and globals into the shared MIR
        // program (collect mode) so the interpreter can run them below
        {
            const int mir_status = processor.interpret_module(mir_c_visitor, mod);
            if (mir_status != 0) {
                std::cout << "[lab] " << rang::fg::red << "error: " << rang::fg::reset
                          << "failure lowering module " << *mod << " to MIR" << std::endl;
                return mir_status;
            }
        }
    }

    // find the main function by iterating over module's direct files
    FunctionDeclaration* main_fn = nullptr;
    for(auto mod : dependencies) {
        for(auto& file_meta : mod->direct_files) {
            auto& nodes = file_meta.result->unit.scope.body.nodes;
            for(const auto node : nodes) {
                if(node->kind() == ASTNodeKind::FunctionDecl) {
                    auto fn = node->as_function_unsafe();
                    if(fn->name_view() == "main") {
                        main_fn = fn;
                        break;
                    }
                }
            }
            if(main_fn) break;
        }
        if(main_fn) break;
    }

    if(!main_fn) {
        std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << "could not find main() function for interpretation job" << std::endl;
        return 1;
    }

    // Every module has been lowered, so recursive aggregate layouts can be
    // completed (a field may have been laid out while the aggregate it refers
    // to was still being filled; see `MIRTypeBuilder::finalize_layouts`).
    mir_program.types->finalize_layouts();

    // Debug hook for out-of-tree MIR consumers (the JS backend ABI spike in
    // scripts/js_abi_spike): dump the fully lowered, layout-finalized program.
    // An environment variable rather than a CLI flag because it is a tooling
    // hook, not a build mode; it changes no other behaviour.
    if (const char* mir_dump_path = std::getenv("CHX_DUMP_MIR")) {
        std::ofstream mir_out(mir_dump_path, std::ios::binary);
        if (mir_out) {
            mir::dump_module(mir_program.module, mir_out);
            std::cout << "[lab] wrote MIR dump to " << mir_dump_path << std::endl;
        } else {
            std::cerr << "[lab] could not open MIR dump path '" << mir_dump_path << "'" << std::endl;
        }
    }
    // Resolve main's mangled name exactly as the lowerer interned it.
    std::string main_mangled;
    {
        BufferedWriter mw(256);
        mangler.mangle(mw, main_fn);
        main_mangled.assign(mw.data(), mw.getPosition());
    }
    std::cout << "[lab] " << "Running main() through the MIR interpreter..." << std::endl;
    mir::MIRInterpreter interp(mir_program.module);
    long long rc = 0;
    std::string interp_error;
    const char* argv0[1] = {"chemical"};
    if (!interp.run(main_mangled, 0, argv0, rc, interp_error)) {
        std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset
                  << "MIR interpreter: " << interp_error << std::endl;
        return 1;
    }

    // remove non-public nodes
    for(auto mod : dependencies) {
        remove_non_public_nodes(processor, mod->direct_files);
    }

    return 0;
}

int LabBuildCompiler::do_js_job(LabJob* job, JsJobKind kind) {

    // A JS job runs the same front end as the interpretation job (parse, symbol
    // resolution, type verification, lowering to MIR) and swaps the back end:
    // each module's MIR is printed as one ES module instead of being executed or
    // linked. See lang/docs/web-stack-plan.md §3.9 and compiler/mir/MIREmitterJs.h.
    const bool library = kind == JsJobKind::Library;
    const auto verbose = options->verbose;
    begin_job_print(job);

    // `--check` for the JS target must still *lower*, because the rules that
    // decide "can this compile to JavaScript?" run over MIR. Nothing is written;
    // only the diagnostics differ from a real build.
    const bool check_only = job->attrs.check_only;
    const bool previous_check_only = options->check_only;
    options->check_only = false;

    if (verbose) {
        std::cout << "[lab] " << "JS backend: flattening the module structure" << std::endl;
    }

    LabBuildContext context(*this, path_handler, mod_storage, binder);
    auto ri_res = process_remote_imports(context, job);
    if (ri_res != 0) return ri_res;

    if (job->attrs.download_only) {
        return 0;
    }

    // A library's exported surface is the work of the modules the job directly
    // depends on. Imported modules (`std`, `cstd`, …) are reachable through
    // calls, but rooting their public functions would emit the whole standard
    // library into every JS library.
    std::vector<std::string> library_module_names;
    if (library) {
        for (const ModuleDependency& dep : job->dependencies) {
            if (dep.module == nullptr) continue;
            library_module_names.push_back(dep.module->name.to_std_string());
        }
    }

    auto dependencies = flatten_dedupe_sorted(job->dependencies);
    zero_out_cached_children(dependencies);

    auto build_dir = job->build_dir.to_std_string();
    create_job_build_dir(verbose, build_dir);
    auto mods_dir = resolve_rel_child_path_str(build_dir, "modules");
    create_dir(mods_dir);

    for (const auto mod : dependencies) {
        ASTProcessor::determine_module_files(path_handler, loc_man, mod);
        mod->has_changed = std::nullopt;
        create_mod_dir(this, job->type, mods_dir, mod);
    }

    // The bundle directory. Everything a runner needs lands here: one `.mjs`
    // per Chemical module, the runtime, and the `index.mjs` entry.
    const std::string out_dir = options->emit_js_dir;
    if (out_dir.empty() && !check_only) {
        std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset
                  << "JS backend: no output directory given" << std::endl;
        return 1;
    }
    if (!check_only) create_dir(out_dir);

    if (verbose) {
        std::cout << "[lab] " << "allocating instances objects required for building" << std::endl;
    }

    GlobalInterpretScope global(job->mode, job->target_data, nullptr, this, *job_allocator,
                                type_builder, loc_man, false);
    InstantiationsContainer instContainer;
    SymbolResolver resolver(binder, global, path_handler, controller, instContainer, coreNodes,
                            implsIndex, options->is64Bit, *file_allocator, mod_allocator,
                            job_allocator);
    ASTProcessor processor(path_handler, options, mod_storage, controller, loc_man, &resolver,
                           binder, type_builder, instContainer, *job_allocator, *mod_allocator,
                           *file_allocator);
    create_or_rebind_container(this, global, resolver, job->target_data);

    CTranslationContext mir_c_visitor(binder, global, mangler, *file_allocator, loc_man,
                                      coreNodes, implsIndex, options->debug_info,
                                      options->minify_c);
    ToCBackendContext mir_c_context(&mir_c_visitor);
    global.backend_context = &mir_c_context;
    mir_c_visitor.prepare_translate();

    // One shared MIR program for the whole job (exactly like the interpretation
    // job): a bundle is one program, so cross-module calls must resolve inside
    // it, and reachability must be computed over all modules at once.
    mir::MIRInterpProgram mir_program;
    processor.mir_interp_program = &mir_program;

    const auto total_modules = dependencies.size();
    size_t mod_index = 0;
    for (auto mod : dependencies) {
        ++mod_index;
        std::cout << "[lab] Processing module " << mod_index << " of " << total_modules << " ("
                  << *mod << ")" << std::endl;

        switch (mod->type) {
            case LabModuleType::CFile:
            case LabModuleType::CPPFile:
            case LabModuleType::ObjFile:
                if (verbose) {
                    std::cout << "[lab] " << "skipping c/c++/obj module '" << *mod
                              << "' in JS backend job" << std::endl;
                }
                continue;
            default:
                break;
        }

        const auto parse_success = processor.import_module_files_direct(pool, mod->direct_files, mod);
        if (!parse_success) {
            if (verbose) {
                std::cout << "[lab] " << "parsing failure in the module " << *mod << std::endl;
            }
            return 1;
        }

        const auto sym_res_status = processor.sym_res_module(mod, pool);
        if (sym_res_status != 0) {
            std::cout << "[lab] " << rang::fg::red << "error: " << rang::fg::reset
                      << "failure during symbol resolution in the module " << *mod << std::endl;
            return sym_res_status;
        }

        if (!processor.type_verify_module_parallel(pool, mod)) {
            if (verbose) {
                std::cout << "[lab] " << "failure during type verification in the module " << *mod
                          << std::endl;
            }
            return 1;
        }

        const int mir_status = processor.interpret_module(mir_c_visitor, mod);
        if (mir_status != 0) {
            std::cout << "[lab] " << rang::fg::red << "error: " << rang::fg::reset
                      << "failure lowering module " << *mod << " to MIR" << std::endl;
            return mir_status;
        }
    }

    // ── emit ────────────────────────────────────────────────────────────────
    // Every module is lowered, so recursive aggregate layouts can be completed
    // (see `MIRTypeBuilder::finalize_layouts`).
    mir_program.types->finalize_layouts();

    // Debugging hook shared with the interpretation job: the whole program's MIR.
    if (const char* mir_dump_path = std::getenv("CHX_DUMP_MIR")) {
        std::ofstream mir_out(mir_dump_path, std::ios::binary);
        if (mir_out) {
            mir::dump_module(mir_program.module, mir_out);
            std::cout << "[lab] wrote MIR dump to " << mir_dump_path << std::endl;
        }
    }

    // The entry point of a program: the source `main`, resolved to the name the
    // lowerer interned (same lookup the interpretation job does). A library has
    // no entry point; its roots are the public functions below.
    FunctionDeclaration* main_fn = nullptr;
    std::string main_mangled;
    bool async_entry = false;
    if (!library) {
        for (auto mod : dependencies) {
            for (auto& file_meta : mod->direct_files) {
                if (!file_meta.result) continue;
                for (const auto node : file_meta.result->unit.scope.body.nodes) {
                    if (node->kind() != ASTNodeKind::FunctionDecl) continue;
                    auto fn = node->as_function_unsafe();
                    // An async `main` is renamed before any prototype is emitted (its
                    // sync trampoline owns `main`), so both spellings are the entry.
                    if (fn->name_view() == "main" ||
                        fn->name_view() == mir::MIRLowerer::kAsyncMainInternalName) {
                        main_fn = fn;
                        break;
                    }
                }
                if (main_fn) break;
            }
            if (main_fn) break;
        }
        if (main_fn == nullptr) {
            std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset
                      << "JS backend: could not find main()" << std::endl;
            return 1;
        }

        {
            BufferedWriter mw(256);
            mangler.mangle(mw, main_fn);
            main_mangled.assign(mw.data(), mw.getPosition());
        }
        // `async func main` lowers to a ramp plus a trampoline that drives it with a
        // poll loop. A JS build has no use for the trampoline: the entry is the async
        // body (a promise), and `$run` awaits it.
        async_entry = main_fn->is_async();
    }

    // Only what the entry point (or the library's exported surface) can reach is
    // emitted. Without this the bundle would carry every function of every linked
    // module — including platform code the program never calls — and the backend
    // could not even emit `cstd`.
    std::vector<const mir::MIRFunction*> reachable;
    if (library) {
        const std::unordered_set<std::string> root_modules(library_module_names.begin(),
                                                           library_module_names.end());
        std::vector<std::string> roots;
        for (const mir::MIRFunction& fn : mir_program.module.functions) {
            if (fn.symbol == mir::MIR_INVALID_ID ||
                fn.symbol >= mir_program.module.symbols.size()) {
                continue;
            }
            if (fn.instructions.size() == 0) continue;
            const mir::MIRSymbolRecord& rec = mir_program.module.symbols.get(fn.symbol);
            if (rec.linkage != mir::MIRLinkage::External) continue;
            const std::string owner = mir_program.module.module_name_of(
                mir_program.module.module_of_symbol(fn.symbol));
            if (root_modules.find(std::string(owner)) == root_modules.end()) continue;
            roots.push_back(mir_program.module.symbols.mangled_name(rec));
        }
        reachable = mir::reachable_functions(mir_program.module, roots, library_module_names);
        if (reachable.empty()) {
            std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset
                      << "JS backend: library '" << job->name.to_std_string()
                      << "' has no public function to emit" << std::endl;
            return 1;
        }
        if (verbose) {
            std::cout << "[lab] JS backend: " << reachable.size() << " of "
                      << mir_program.module.functions.size()
                      << " lowered function(s) are reachable from the library'"
                         "s public surface ("
                      << roots.size() << " root(s))" << std::endl;
        }
    } else {
        reachable = mir::reachable_functions(mir_program.module, main_mangled);
        if (reachable.empty()) {
            std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset
                      << "JS backend: main() has no MIR body (was it excluded from lowering?)"
                      << std::endl;
            return 1;
        }
        if (verbose) {
            std::cout << "[lab] JS backend: " << reachable.size() << " of "
                      << mir_program.module.functions.size()
                      << " lowered function(s) are reachable from main" << std::endl;
        }
    }

    mir::MIREmitJsOptions js_options;
    js_options.module_name = job->name.to_std_string();
    // A release build ships compact modules; a debug build keeps the formatting
    // it needs to read (and the source map, which a minified file cannot have).
    js_options.minify = is_release(job->mode);
    // Local names too: `v1234` is MIR bookkeeping, and a shipped bundle is not the
    // place to read it. Exported symbols keep their names (see MIREmitJsOptions).
    js_options.mangle_names = js_options.minify;
    // Library mode also emits `$api` (external-linkage functions only); `$exports`
    // stays the full symbol table for internal imports and executable mode.
    js_options.library_mode = library;
    // One `.mjs` per Chemical module, so a browser caches each separately and a
    // change to one module invalidates only that file. The build-level module
    // split (shared/server/client) already decided *which* modules are in this
    // job; this splits the emitted program along the same lines.
    std::vector<mir::JsEmittedModule> js_files;
    std::string js_error;
    if (!mir::emit_modules_js(mir_program.module, reachable, js_files, js_error, js_options)) {
        // One diagnostic per line, each prefixed, so every unsupported site is
        // visible without scrolling past the first.
        size_t start = 0;
        while (start <= js_error.size()) {
            size_t nl = js_error.find('\n', start);
            const std::string line = js_error.substr(
                start, nl == std::string::npos ? std::string::npos : nl - start);
            std::cerr << "[lab] " << rang::fg::red << "error: " << rang::fg::reset << line
                      << std::endl;
            if (nl == std::string::npos) break;
            start = nl + 1;
        }
        return 1;
    }
    // Which emitted file holds the entry point: the entry module's `$exports`
    // table is the one `index.mjs` re-exports by name. A library has no entry.
    std::string entry_stem;
    if (!library) {
        entry_stem = js_files.front().stem;
        for (const auto* fnp : reachable) {
            if (fnp == nullptr) continue;
            if (mir_program.module.symbols.mangled_name(mir_program.module.symbols.get(fnp->symbol)) ==
                main_mangled) {
                entry_stem = mir::js_module_file_stem(
                    mir_program.module.module_name_of(
                        mir_program.module.module_of_symbol(fnp->symbol)));
                break;
            }
        }
    }
    if (check_only) {
        options->check_only = previous_check_only;
        if (library) {
            std::cout << "[lab] " << rang::fg::green
                      << "JS backend check passed: " << reachable.size()
                      << " function(s) reachable from the library's public surface, no "
                         "unsupported construct"
                      << rang::fg::reset << std::endl;
        } else {
            std::cout << "[lab] " << rang::fg::green
                      << "JS backend check passed: " << reachable.size()
                      << " function(s) reachable from main, no unsupported construct"
                      << rang::fg::reset << std::endl;
        }
        return 0;
    }
    size_t js_bytes = 0;
    for (const mir::JsEmittedModule& file : js_files) {
        const std::string path = resolve_rel_child_path_str(out_dir, file.stem + ".mjs");
        writeToFile(path, file.source);
        if (!file.source_map.empty()) {
            writeToFile(path + ".map", file.source_map);
        }
        js_bytes += file.source.size();
        if (verbose) {
            std::cout << "[lab] " << "emitted " << path << " (" << file.source.size()
                      << " bytes, module '" << file.module_name << "')" << std::endl;
        }
    }

    // ── the bundle's entry point (programs only) ────────────────────────────
    // A single importable module that knows every emitted module, so a driver
    // (or a page bundle) can find `main` without knowing generated identifiers.
    // A library has no entry point: consumers import the per-module `.mjs` files
    // directly, so no barrel is written (a barrel is a follow-up).
    if (!library) {
        std::string index;
        index += "// Generated by the Chemical compiler (JS backend). Do not edit.\n";
        index += "// Entry point of the emitted program: one ES module per Chemical module,\n";
        index += "// re-exported here so a driver finds the entry without knowing file stems.\n";
        index += "export * from \"./" + entry_stem + ".mjs\";\n";
        for (size_t i = 0; i < js_files.size(); ++i) {
            index += "import { $exports as $x" + std::to_string(i) + " } from \"./" +
                     js_files[i].stem + ".mjs\";\n";
        }
        index += "\n/** Every emitted symbol, merged across the bundle's modules. */\n";
        index += "export const $exports = {};\n";
        for (size_t i = 0; i < js_files.size(); ++i) {
            index += "Object.assign($exports, $x" + std::to_string(i) + ");\n";
        }
        index += R"JS(
/** Look up a function by its mangled Chemical name. */
export function $find(name) {
  return $exports[name];
}

/** The mangled name of the program's entry point (`main`, or a module's main). */
export const $entryName = ")JS";
        index += main_mangled;
        index += "\";\n";
        index += R"JS(

/** The program's entry point. */
export function $entry() {
  return $exports[$entryName];
}
)JS";
        if (async_entry) {
            // The entry is a promise-mode async body: it writes a promise token into
            // an sret handle and returns. A handle is two pointers, so the slot below
            // is ample for the token the runtime stores in it.
            index += R"JS(

/** Run the program; resolves to its exit code. */
export async function $run() {
  const main = $entry();
  if (!main) throw new Error("js backend: the program has no entry point (" + $entryName + ")");
  const $h = rt.malloc(64);
  main($h);
  const rc = await rt.promise_get(rt.ld($h, 8, 0));
  return typeof rc === "number" ? rc : 0;
}
)JS";
        } else {
            index += R"JS(

/** Run the program; resolves to its exit code. */
export async function $run() {
  const main = $entry();
  if (!main) throw new Error("js backend: the program has no entry point (" + $entryName + ")");
  const rc = main();
  return typeof rc === "number" ? rc : 0;
}
)JS";
        }
        if (async_entry) {
            // `rt` is only needed for the awaitable entry; a sync program's driver
            // stays free of the runtime import.
            const std::string import_rt = "import * as rt from \"./runtime.mjs\";\n";
            index.insert(index.find("\n") + 1, import_rt);
        }
        // The entry module ships too, so it is compacted by the same pass.
        if (js_options.minify) index = mir::minify_js_source(index);
        writeToFile(resolve_rel_child_path_str(out_dir, "index.mjs"), index);
    }

    // ── the runtime ─────────────────────────────────────────────────────────
    // The emitted modules import `./runtime.mjs`. A packaged compiler ships it
    // in its resources; from a source tree it lives in scripts/js_backend.
    {
        std::string runtime_source;
        std::vector<std::string> candidates;
        if (const char* env_runtime = std::getenv("CHX_JS_RUNTIME")) {
            candidates.emplace_back(env_runtime);
        }
        const std::string resources = options->get_resources_path();
        if (!resources.empty()) {
            candidates.push_back(resolve_rel_child_path_str(resources, "js/runtime.mjs"));
        }
        candidates.emplace_back("scripts/js_backend/runtime.mjs");
        for (const std::string& candidate : candidates) {
            std::ifstream input(candidate, std::ios::binary);
            if (!input.is_open()) continue;
            runtime_source.assign(std::istreambuf_iterator<char>(input),
                                  std::istreambuf_iterator<char>());
            break;
        }
        if (!runtime_source.empty()) {
            // The runtime is part of the shipped bundle, so a release build
            // compacts it with the same pass as the emitted modules. It has no
            // regex literals (checked when the pass was added), which is the one
            // construct a formatting minifier cannot scan safely.
            if (js_options.minify) runtime_source = mir::minify_js_source(runtime_source);
            writeToFile(resolve_rel_child_path_str(out_dir, "runtime.mjs"), runtime_source);
        } else {
            std::cerr << "[lab] " << rang::fg::yellow << "warning: " << rang::fg::reset
                      << "JS backend: could not locate runtime.mjs (set CHX_JS_RUNTIME, or keep "
                         "it next to the emitted modules)" << std::endl;
        }
    }

    // A JS library is a directory, so its data files land next to the modules
    // rather than beside a linked `.so` (the native library path).
    if (library) {
        ship_files_to_dir(options, job, std::filesystem::path(out_dir));
    }

    std::cout << "[lab] " << rang::fg::green << "emitted " << reachable.size()
              << " function(s) in " << js_files.size() << " module file(s), " << js_bytes
              << " bytes, to '" << out_dir << "'" << rang::fg::reset << std::endl;

    return 0;
}

