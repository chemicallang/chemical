// Copyright (c) Chemical Language Foundation 2026.

#include "CacheKey.h"
#include "CacheEntry.h"

#include "utils/Version.h"

#include <algorithm>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>

#if defined(_WIN32)
#include <windows.h>
#else
#include <sys/stat.h>
#include <ctime>
extern char** environ;
#endif

namespace chem::cache {

namespace {

inline uint64_t filetimeToNs(uint64_t ft) {
    // Windows FILETIME: 100ns intervals since 1601.
    return ft * 100ull;
}

std::string flavorString() {
    std::string f;
#ifdef TCC_BUILD
    f += "tcc";
#elif defined(COMPILER_BUILD)
    f += "llvm";
#else
    f += "generic";
#endif
#ifdef DEBUG
    f += "-debug";
#else
    f += "-release";
#endif
#ifdef LSP_BUILD
    f += "-lsp";
#endif
    return f;
}

Hash256 fingerprintExecutable(const std::string& path, bool& ok) {
    Hasher h("compiler-exe-fingerprint-v1");
    std::ifstream in(path, std::ios::binary);
    if (!in.is_open()) {
        ok = false;
        return Hash256::zero();
    }
    in.seekg(0, std::ios::end);
    const std::streamoff size = in.tellg();
    if (size < 0) {
        ok = false;
        return Hash256::zero();
    }
    h.u64(static_cast<uint64_t>(size));
    in.seekg(0, std::ios::beg);
    char buf[4096];
    in.read(buf, sizeof(buf));
    const std::streamsize head = in.gcount();
    if (head > 0) {
        h.str(std::string_view(buf, static_cast<std::size_t>(head)));
    }
    if (size > static_cast<std::streamoff>(head)) {
        const std::streamoff tail_off =
                std::max<std::streamoff>(head, size - static_cast<std::streamoff>(sizeof(buf)));
        in.clear();
        in.seekg(tail_off, std::ios::beg);
        in.read(buf, sizeof(buf));
        const std::streamsize tail = in.gcount();
        if (tail > 0) {
            h.str(std::string_view(buf, static_cast<std::size_t>(tail)));
        }
    }
    ok = !in.bad();
    return h.finish();
}

void hashTargetData(Hasher& h, const TargetData& d) {
    // Explicit fixed order mirroring compiler/lab/TargetData.h. Never hash raw
    // struct bytes: layout/padding could change without semantic changes.
    const bool fields[] = {
            d.c, d.tcc, d.clang,
            d.cbi, d.lsp, d.test,
            d.debug, d.debug_quick, d.debug_complete,
            d.release, d.release_safe, d.release_small, d.release_fast,
            d.posix, d.gnu,
            d.is64Bit, d.little_endian, d.big_endian,
            d.windows, d.win32, d.win64, d.isLinux, d.macos, d.freebsd, d.isUnix,
            d.android, d.cygwin, d.mingw32, d.mingw64, d.emscripten, d.musl,
            d.x86_64, d.x86, d.i386, d.arm, d.aarch64,
            d.powerpc, d.powerpc64, d.riscv, d.riscv32, d.riscv64, d.s390x,
            d.wasm32, d.wasm64, d.hard_float,
            d.web, d.server, d.client, d.js,
    };
    static_assert(sizeof(fields) / sizeof(fields[0]) == 49,
                  "TargetData field list drifted from struct definition");
    for (bool v : fields) h.flag(v);
}

void hashSortedStringList(Hasher& h, std::vector<std::string> values) {
    std::sort(values.begin(), values.end());
    h.u64(values.size());
    for (const auto& v : values) h.str(v);
}

void hashPathMap(Hasher& h, const std::vector<std::pair<std::string, std::string>>& values) {
    std::vector<std::pair<std::string, std::string>> sorted = values;
    std::sort(sorted.begin(), sorted.end());
    h.u64(sorted.size());
    for (const auto& kv : sorted) {
        h.str(kv.first);
        h.str(kv.second);
    }
}

void hashModuleInto(Hasher& h, const ModuleKeyInput& m) {
    h.str(m.id);
    h.i32(m.type);
    h.i32(m.package_kind);
    h.flag(m.types_only);
    h.flag(m.is_remote);
    h.str(m.stack_protector);
    h.i32(m.optimization_level);
    h.i32(m.host);
    h.i32(m.no_panic);
    h.i32(m.no_alloc);
    h.i32(m.no_unsafe);
    h.i32(m.no_blocking);
    h.i32(m.pure);
    h.u32(m.capabilities);
    h.flag(m.capabilities_declared);
    hashSortedStringList(h, m.headers);
    hashSortedStringList(h, m.include_dirs);
    hashSortedStringList(h, m.paths);
    hashSortedStringList(h, m.indexers);
    hashSortedStringList(h, m.compiler_interfaces);

    std::vector<ModuleFileInput> files = m.files;
    std::sort(files.begin(), files.end(), [](const ModuleFileInput& a, const ModuleFileInput& b) {
        return a.path < b.path;
    });
    h.u64(files.size());
    for (const auto& f : files) {
        h.str(f.path);
        h.u64(f.size);
        h.hash(f.raw_hash);
        h.flag(f.canonical_ok);
        if (f.canonical_ok) {
            h.hash(f.canonical_hash);
        }
    }

    std::vector<ModuleEdgeInput> edges = m.edges;
    std::sort(edges.begin(), edges.end(), [](const ModuleEdgeInput& a, const ModuleEdgeInput& b) {
        if (a.target_id != b.target_id) return a.target_id < b.target_id;
        return a.alias < b.alias;
    });
    h.u64(edges.size());
    for (const auto& e : edges) {
        h.str(e.target_id);
        h.str(e.alias);
        hashSortedStringList(h, e.symbols);
    }
}

} // namespace

CompilerIdentityInput makeCompilerIdentityInput(const std::string& exe_path) {
    CompilerIdentityInput input;
    input.version = VERSION_STRING;
    input.flavor = flavorString();
    input.build_stamp = std::string(__DATE__) + " " + __TIME__;
    input.exe_path = exe_path;

    std::error_code ec;
    const std::filesystem::path p(exe_path);
    input.file_size = std::filesystem::file_size(p, ec);
    if (ec) input.file_size = 0;

#if defined(_WIN32)
    WIN32_FILE_ATTRIBUTE_DATA data{};
    if (GetFileAttributesExA(exe_path.c_str(), GetFileExInfoStandard, &data)) {
        uint64_t mtime = (static_cast<uint64_t>(data.ftLastWriteTime.dwHighDateTime) << 32) |
                         data.ftLastWriteTime.dwLowDateTime;
        uint64_t ctime = (static_cast<uint64_t>(data.ftCreationTime.dwHighDateTime) << 32) |
                         data.ftCreationTime.dwLowDateTime;
        input.mtime_ns = filetimeToNs(mtime);
        input.ctime_ns = filetimeToNs(ctime);
    }
#else
    struct stat st{};
    if (::stat(exe_path.c_str(), &st) == 0) {
        input.file_size = static_cast<uint64_t>(st.st_size);
        input.dev = static_cast<uint64_t>(st.st_dev);
        input.ino = static_cast<uint64_t>(st.st_ino);
#if defined(__APPLE__)
        input.mtime_ns = static_cast<uint64_t>(st.st_mtimespec.tv_sec) * 1000000000ull +
                         static_cast<uint64_t>(st.st_mtimespec.tv_nsec);
        input.ctime_ns = static_cast<uint64_t>(st.st_ctimespec.tv_sec) * 1000000000ull +
                         static_cast<uint64_t>(st.st_ctimespec.tv_nsec);
#else
        input.mtime_ns = static_cast<uint64_t>(st.st_mtim.tv_sec) * 1000000000ull +
                         static_cast<uint64_t>(st.st_mtim.tv_nsec);
        input.ctime_ns = static_cast<uint64_t>(st.st_ctim.tv_sec) * 1000000000ull +
                         static_cast<uint64_t>(st.st_ctim.tv_nsec);
#endif
    }
#endif
    bool fp_ok = false;
    input.exe_fingerprint = fingerprintExecutable(exe_path, fp_ok);
    if (!fp_ok) input.exe_fingerprint = Hash256::zero();
    return input;
}

Hash256 computeCompilerIdentityHash(const CompilerIdentityInput& input) {
    Hasher h("compiler-v1");
    h.u32(kCacheSchemaVersion);
    h.str(input.version);
    h.str(input.flavor);
    h.str(input.build_stamp);
    h.str(input.exe_path);
    h.u64(input.file_size);
    h.u64(input.mtime_ns);
    h.u64(input.ctime_ns);
    h.u64(input.dev);
    h.u64(input.ino);
    h.hash(input.exe_fingerprint);
    return h.finish();
}

CompilerIdentity computeCompilerIdentity(const std::string& exe_path) {
    CompilerIdentity id;
    const auto input = makeCompilerIdentityInput(exe_path);
    id.ok = !exe_path.empty() && input.file_size != 0;
    id.hash = computeCompilerIdentityHash(input);
    id.exe_fingerprint = input.exe_fingerprint;
    id.version = input.version;
    id.flavor = input.flavor;
    id.build_stamp = input.build_stamp;
    id.exe_path = input.exe_path;
    return id;
}

Hash256 computeTargetPolicyHash(const TargetPolicyInput& input) {
    Hasher h("target-v1");
    h.u32(kCacheSchemaVersion);
    h.str(input.target_triple);
    h.flag(input.is64Bit);
    h.i32(input.job_type);
    h.i32(input.job_mode);
    h.i32(input.out_mode);
    h.i32(input.def_out_mode);
    hashTargetData(h, input.target_data);

    h.flag(input.debug_info);
    h.flag(input.overflow_checks);
    h.flag(input.minify_c);
    h.flag(input.emit_c);
    h.flag(input.emit_js);
    h.flag(input.web_build);
    h.flag(input.keep_main_mangled);
    h.flag(input.is_testing_env);
    h.flag(input.safety_report);
    h.flag(input.safety_report_json);
    h.flag(input.bce_report);
    h.flag(input.check_report);
    h.flag(input.stop_on_file_error);
    h.flag(input.ignore_errors);
    h.flag(input.verbose);
    h.flag(input.benchmark);
    h.flag(input.benchmark_files);
    h.flag(input.benchmark_modules);
    h.flag(input.use_c);
    h.flag(input.use_tcc);
    h.flag(input.use_mod_obj_format);
    h.flag(input.translate_to_single_file);
    h.flag(input.force_recompile_plugins);
    h.flag(input.verbose_link);
    h.flag(input.debug_ir);
    h.flag(input.def_lto_on);
    h.flag(input.def_assertions_on);
    h.flag(input.def_profile_on);
    h.flag(input.def_static_on);
    h.u32(input.sanitizers);
    h.i32(input.web_side);
    h.str(input.emit_js_dir);
    h.str(input.resources_path);
    h.flag(input.no_pie);
    h.flag(input.use_lld);
    h.flag(input.wasm_export_all);
    h.flag(input.out_ll_all);
    h.flag(input.out_asm_all);
    h.flag(input.fno_unwind_tables);
    h.flag(input.fno_asynchronous_unwind_tables);
    hashSortedStringList(h, input.wasm_exports);

    hashSortedStringList(h, input.definitions);
    hashPathMap(h, input.build_args);
    hashSortedStringList(h, input.link_libs);
    hashSortedStringList(h, input.lib_search_paths);
    hashSortedStringList(h, input.ship_files);
    hashPathMap(h, input.env_toggles);
    return h.finish();
}

std::vector<std::pair<std::string, std::string>> collectEnvironmentToggles() {
    std::vector<std::pair<std::string, std::string>> out;
#if defined(_WIN32)
    // Windows: _environ
    char** env = _environ;
#else
    char** env = environ;
#endif
    if (!env) return out;
    for (char** p = env; *p != nullptr; ++p) {
        const std::string entry(*p);
        const auto eq = entry.find('=');
        if (eq == std::string::npos) continue;
        const std::string name = entry.substr(0, eq);
        const std::string value = entry.substr(eq + 1);
        // Cache control knobs are not semantic inputs.
        if (name == "CHEM_DISABLE_INCREMENTAL_CACHE" ||
            name == "CHEM_INCREMENTAL_CACHE_DIR" ||
            name == "CHEM_INCREMENTAL_CACHE_REPORT" ||
            name == "CHEM_INCREMENTAL_CACHE_VERBOSE" ||
            name == "CHEM_INCREMENTAL_CACHE_MAX_MB" ||
            name == "CHEM_INCREMENTAL_CACHE_FULL_BINARY_HASH" ||
            name == "CHEM_DISABLE_CACHE_DECL_MATERIALIZATION") {
            continue;
        }
        const bool relevant =
                name.rfind("CHEM_", 0) == 0 ||
                name.rfind("MIR_", 0) == 0 ||
                name.rfind("CHX_", 0) == 0 ||
                name == "FILE_ORDER_SEED" ||
                name == "OBJECT_MODE" ||
                name == "CT_STAT";
        if (relevant) {
            out.emplace_back(name, value);
        }
    }
    std::sort(out.begin(), out.end());
    return out;
}

Hash256 computeBuildScriptContentHash(
        const std::vector<std::pair<std::string, Hash256>>& files) {
    Hasher h("build-script-v1");
    std::vector<std::pair<std::string, Hash256>> sorted = files;
    std::sort(sorted.begin(), sorted.end(), [](const auto& a, const auto& b) {
        return a.first < b.first;
    });
    h.u64(sorted.size());
    for (const auto& f : sorted) {
        h.str(f.first);
        h.hash(f.second);
    }
    return h.finish();
}

Hash256 computeModuleKeyHash(const ModuleKeyInput& module,
                             const Hash256& compiler_id,
                             const Hash256& target_policy,
                             const Hash256& build_script_hash) {
    Hasher h("module-check-v1");
    h.u32(kCacheSchemaVersion);
    h.hash(compiler_id);
    h.hash(target_policy);
    h.hash(build_script_hash);
    hashModuleInto(h, module);
    return h.finish();
}

Hash256 computeModuleContentMerkle(
        const Hash256& module_fingerprint,
        const std::vector<std::pair<std::string, Hash256>>& dep_content_merkls) {
    Hasher h("module-content-merkle-v1");
    h.u32(kCacheSchemaVersion);
    h.hash(module_fingerprint);
    std::vector<std::pair<std::string, Hash256>> sorted = dep_content_merkls;
    std::sort(sorted.begin(), sorted.end());
    h.u64(sorted.size());
    for (const auto& kv : sorted) {
        h.str(kv.first);
        h.hash(kv.second);
    }
    return h.finish();
}

Hash256 computeModuleInterfaceHash(
        const Hash256& own_interface_digest,
        bool compile_time_risk,
        const std::vector<std::pair<std::string, Hash256>>& dep_interfaces,
        const std::vector<std::pair<std::string, Hash256>>& dep_content_merkls) {
    Hasher h("module-interface-v1");
    h.u32(kCacheSchemaVersion);
    h.hash(own_interface_digest);
    h.flag(compile_time_risk);
    std::vector<std::pair<std::string, Hash256>> sorted = dep_interfaces;
    std::sort(sorted.begin(), sorted.end());
    h.u64(sorted.size());
    for (const auto& kv : sorted) {
        h.str(kv.first);
        h.hash(kv.second);
    }
    if (compile_time_risk) {
        std::vector<std::pair<std::string, Hash256>> full = dep_content_merkls;
        std::sort(full.begin(), full.end());
        h.u64(full.size());
        for (const auto& kv : full) {
            h.str(kv.first);
            h.hash(kv.second);
        }
    }
    return h.finish();
}

Hash256 computeModuleCheckKey(
        const ModuleKeyInput& module,
        const std::vector<std::pair<std::string, Hash256>>& dep_interfaces,
        bool compile_time_risk,
        const std::vector<std::pair<std::string, Hash256>>& dep_content_merkls,
        const Hash256& compiler_id,
        const Hash256& target_policy,
        const Hash256& build_script_hash) {
    Hasher h("module-check-key-v1");
    h.u32(kCacheSchemaVersion);
    h.hash(computeModuleKeyHash(module, compiler_id, target_policy, build_script_hash));
    h.flag(compile_time_risk);
    std::vector<std::pair<std::string, Hash256>> sorted = dep_interfaces;
    std::sort(sorted.begin(), sorted.end());
    h.u64(sorted.size());
    for (const auto& kv : sorted) {
        h.str(kv.first);
        h.hash(kv.second);
    }
    if (compile_time_risk) {
        std::vector<std::pair<std::string, Hash256>> full = dep_content_merkls;
        std::sort(full.begin(), full.end());
        h.u64(full.size());
        for (const auto& kv : full) {
            h.str(kv.first);
            h.hash(kv.second);
        }
    }
    return h.finish();
}

Hash256 computeJobKeyHash(const std::vector<ModuleKeyInput>& modules) {
    Hasher h("job-modules-v1");
    std::vector<const ModuleKeyInput*> sorted;
    sorted.reserve(modules.size());
    for (const auto& m : modules) sorted.push_back(&m);
    std::sort(sorted.begin(), sorted.end(), [](const ModuleKeyInput* a, const ModuleKeyInput* b) {
        if (a->id != b->id) return a->id < b->id;
        return a < b;
    });
    h.u64(sorted.size());
    for (const auto* m : sorted) {
        hashModuleInto(h, *m);
    }
    return h.finish();
}

Hash256 computeJobKey(const JobKeyInput& input) {
    Hasher h("job-check-v1");
    h.u32(kCacheSchemaVersion);
    h.hash(input.compiler_id);
    h.hash(input.target_policy);
    h.hash(input.build_script_hash);
    h.str(input.job_name);
    h.i32(input.job_type);
    h.u32(input.module_count);
    h.u32(static_cast<uint32_t>(input.modules.size()));

    h.u64(input.module_order.size());
    for (const auto& id : input.module_order) h.str(id);

    // Sorted module records + their content-addressed module keys.
    std::vector<ModuleKeyInput> sorted_modules = input.modules;
    std::sort(sorted_modules.begin(), sorted_modules.end(),
              [](const ModuleKeyInput& a, const ModuleKeyInput& b) { return a.id < b.id; });
    h.u64(sorted_modules.size());
    for (const auto& m : sorted_modules) {
        h.hash(computeModuleKeyHash(m, input.compiler_id, input.target_policy,
                                    input.build_script_hash));
    }

    hashSortedStringList(h, input.remote_import_descriptions);
    hashPathMap(h, input.build_args);
    hashSortedStringList(h, input.definitions);
    return h.finish();
}

Hash256 computeBuildLabKey(const Hash256& compiler_id,
                           const Hash256& target_policy,
                           const Hash256& script_content_hash,
                           const std::string& root_script_path) {
    Hasher h("build-lab-object-v1");
    h.u32(kCacheSchemaVersion);
    h.hash(compiler_id);
    h.hash(target_policy);
    h.hash(script_content_hash);
    h.str(root_script_path);
    return h.finish();
}

} // namespace chem::cache
