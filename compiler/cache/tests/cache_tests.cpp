// Copyright (c) Chemical Language Foundation 2026.
//
// Unit tests for A1.15 content-addressed incremental cache primitives:
//   ContentHash, CanonicalSource, CacheEntry, CacheKey, FileHashCache,
//   DiagnosticBuffer, IncrementalCache (atomic/corruption/GC/disable).
// Standalone target: cmake --build cmake-build-debug --target CacheTests

#include "compiler/cache/ContentHash.h"
#include "compiler/cache/CanonicalSource.h"
#include "compiler/cache/CacheEntry.h"
#include "compiler/cache/CacheKey.h"
#include "compiler/cache/FileHashCache.h"
#include "compiler/cache/DiagnosticBuffer.h"
#include "compiler/cache/IncrementalCache.h"

#include <chrono>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <string>
#include <thread>
#include <vector>
#include <atomic>
#include <unistd.h>

using namespace chem::cache;
namespace fs = std::filesystem;

static int g_checks = 0;
#define CHECK(x)                                                               \
    do {                                                                       \
        ++g_checks;                                                            \
        if (!(x)) {                                                            \
            std::cerr << "FAILED: " << #x << " (" << __FILE__ << ":"          \
                      << __LINE__ << ")\n";                                    \
            return false;                                                      \
        }                                                                      \
    } while (0)

static std::string g_tmp_root;

static fs::path testDir(const std::string& name) {
    fs::path p = fs::path(g_tmp_root) / name;
    std::error_code ec;
    fs::remove_all(p, ec);
    fs::create_directories(p, ec);
    return p;
}

static void writeFile(const fs::path& p, const std::string& content) {
    std::ofstream out(p, std::ios::binary | std::ios::trunc);
    out.write(content.data(), static_cast<std::streamsize>(content.size()));
}

static bool testSha256Vectors() {
    CHECK(Sha256::digest("").hex() ==
          "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855");
    CHECK(Sha256::digest("abc").hex() ==
          "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
    CHECK(Sha256::digest("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq").hex() ==
          "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1");
    // streaming update vs one shot
    Sha256 s;
    s.update("abcdbcdecdefdefgefghfghighij");
    s.update("hijkijkljklmklmnlmnomnopnopq");
    CHECK(s.finish().hex() ==
          "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1");
    // 1000 x 'a' (multi-block padding edge) known vector
    std::string a1000(1000, 'a');
    CHECK(Sha256::digest(a1000).hex() ==
          "41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3");
    return true;
}

static bool testHasherCanonicalEncoding() {
    // Length prefixes + domain separation make concatenation unambiguous.
    Hasher h1("dom");
    h1.str("ab");
    h1.str("c");
    Hasher h2("dom");
    h2.str("a");
    h2.str("bc");
    CHECK(h1.finish() != h2.finish());

    Hasher h3("ab");
    h3.str("c");
    Hasher h4("a");
    h4.str("bc");
    CHECK(h3.finish() != h4.finish());

    Hasher u1("dom");
    u1.u8(1);
    u1.u64(2);
    Hasher u2("dom");
    u2.u64(2);
    u2.u8(1);
    CHECK(u1.finish() != u2.finish());

    // stable across repeated construction
    Hasher a("key");
    a.u32(42);
    a.str("x");
    Hasher b("key");
    b.u32(42);
    b.str("x");
    CHECK(a.finish() == b.finish());
    return true;
}

static bool testCanonicalSourceHashing() {
    const std::string base = "public func foo(a : u64) : u64 {\n    return a + 1u64\n}\n";
    const std::string commented = "// header comment\npublic func foo(a : u64) : u64 {\n\n  /* c */ return a + 1u64\n}\n";
    const std::string spaced = "public   func foo ( a : u64 ) : u64 { return a + 1u64 }";
    const auto h_base = canonicalHashBytes(base);
    const auto h_comment = canonicalHashBytes(commented);
    const auto h_spaced = canonicalHashBytes(spaced);
    CHECK(h_base.canonical_ok);
    CHECK(h_comment.canonical_ok);
    CHECK(h_spaced.canonical_ok);
    CHECK(h_base.canonical_hash == h_comment.canonical_hash);
    CHECK(h_base.canonical_hash == h_spaced.canonical_hash);

    // token value change invalidates
    const auto h_value = canonicalHashBytes(
            "public func foo(a : u64) : u64 {\n    return a + 2u64\n}\n");
    CHECK(h_base.canonical_hash != h_value.canonical_hash);

    // string literal spelling/contents preserved even with whitespace inside
    const auto s1 = canonicalHashBytes("var s = \"a b\"\n");
    const auto s2 = canonicalHashBytes("var s = \"a  b\"\n");
    CHECK(s1.canonical_ok && s2.canonical_ok);
    CHECK(s1.canonical_hash != s2.canonical_hash);
    const auto s3 = canonicalHashBytes("var s = \"a b\" // c\n");
    CHECK(s3.canonical_ok && s3.canonical_hash == s1.canonical_hash);

    // comments between word tokens do not merge identifiers
    const auto c1 = canonicalHashBytes("foo/*c*/bar");
    const auto c2 = canonicalHashBytes("foobar");
    CHECK(c1.canonical_ok && c2.canonical_ok);
    CHECK(c1.canonical_hash != c2.canonical_hash);

    // multi-char operator spelling is preserved
    const auto o1 = canonicalHashBytes("x >> 1");
    const auto o2 = canonicalHashBytes("x > > 1");
    CHECK(o1.canonical_ok && o2.canonical_ok);
    CHECK(o1.canonical_hash != o2.canonical_hash);

    // lexical failure disables canonical hash
    const auto bad = canonicalHashBytes("func x() { /* unterminated");
    CHECK(!bad.canonical_ok);
    const auto bad_str = canonicalHashBytes("var s = \"unterminated\n");
    CHECK(!bad_str.canonical_ok);
    return true;
}

static bool testCacheEntryFormat() {
    const Hash256 key = Hash256::of("test-key", "abc");
    JobCheckResult in;
    in.exit_code = 1;
    in.diag_count = 2;
    in.diag_sha = Hash256::of("diag", "blob");
    in.stdout_bytes = "out\n";
    in.stderr_bytes = "err\n";
    in.compiler_hash = Hash256::of("c", "1");
    in.target_hash = Hash256::of("t", "1");
    in.build_script_hash = Hash256::of("b", "1");
    in.module_count = 7;
    const std::string payload = encodeJobCheckPayload(in);
    JobCheckResult out;
    CHECK(decodeJobCheckPayload(payload, out));
    CHECK(out.exit_code == 1);
    CHECK(out.diag_count == 2);
    CHECK(out.diag_sha == in.diag_sha);
    CHECK(out.stdout_bytes == "out\n");
    CHECK(out.stderr_bytes == "err\n");
    CHECK(out.compiler_hash == in.compiler_hash);
    CHECK(out.target_hash == in.target_hash);
    CHECK(out.build_script_hash == in.build_script_hash);
    CHECK(out.module_count == 7);

    const std::string entry = encodeCacheEntry(CacheEntryKind::JobCheck, key, payload);
    std::string decoded;
    std::string reason;
    CHECK(decodeCacheEntry(entry, CacheEntryKind::JobCheck, key, decoded, reason));
    CHECK(decoded == payload);

    // bad magic
    std::string bad = entry;
    bad[0] = 'X';
    CHECK(!decodeCacheEntry(bad, CacheEntryKind::JobCheck, key, decoded, reason));
    // wrong schema version
    bad = entry;
    bad[8] = 2;
    CHECK(!decodeCacheEntry(bad, CacheEntryKind::JobCheck, key, decoded, reason));
    // wrong entry kind
    bad = entry;
    bad[12] = static_cast<char>(CacheEntryKind::DiagBlob);
    CHECK(!decodeCacheEntry(bad, CacheEntryKind::JobCheck, key, decoded, reason));
    // wrong key in header
    bad = entry;
    bad[16] ^= 0xFF;
    CHECK(!decodeCacheEntry(bad, CacheEntryKind::JobCheck, key, decoded, reason));
    // payload checksum flip
    bad = entry;
    bad[bad.size() - 1] ^= 0xFF;
    CHECK(!decodeCacheEntry(bad, CacheEntryKind::JobCheck, key, decoded, reason));
    // truncated
    CHECK(!decodeCacheEntry(entry.substr(0, entry.size() - 1),
                            CacheEntryKind::JobCheck, key, decoded, reason));
    CHECK(!decodeCacheEntry(entry.substr(0, 10),
                            CacheEntryKind::JobCheck, key, decoded, reason));
    // calling with a different expected key
    CHECK(!decodeCacheEntry(entry, CacheEntryKind::JobCheck,
                            Hash256::of("other", "key"), decoded, reason));
    return true;
}

static bool testDiagnosticSerialization() {
    Diag d;
    d.range.start = Position{3, 4};
    d.range.end = Position{3, 9};
    d.severity = DiagSeverity::Error;
    d.path_url = "/tmp/a.ch";
    d.message = "bad thing";
    d.code = "SAFE-X-001";
    DiagRelatedInfo rel;
    rel.location = Position{1, 2};
    rel.message = "declared here";
    d.relatedInformation = std::vector<DiagRelatedInfo>{rel};

    const auto stored = storedDiagnosticFromDiag(d, "/fallback", "TypeCheck");
    CHECK(stored.stream == "stderr");
    CHECK(stored.path == "/tmp/a.ch");
    CHECK(stored.tag == "TypeCheck");
    CHECK(stored.start_line == 3 && stored.start_char == 4);
    CHECK(stored.severity == static_cast<int32_t>(DiagSeverity::Error));
    CHECK(stored.has_code && stored.code == "SAFE-X-001");
    CHECK(stored.related.size() == 1);

    const Diag round = diagFromStoredDiagnostic(stored);
    CHECK(round.range.start.line == 3 && round.range.start.character == 4);
    CHECK(round.message == "bad thing");
    CHECK(round.code.has_value() && round.code.value() == "SAFE-X-001");
    CHECK(round.path_url.has_value() && round.path_url.value() == "/tmp/a.ch");

    std::vector<StoredDiagnostic> diags{stored};
    Diag warn;
    warn.range.start = Position{0, 0};
    warn.range.end = Position{0, 0};
    warn.severity = DiagSeverity::Warning;
    warn.message = "warn";
    diags.push_back(storedDiagnosticFromDiag(warn, "p", "SymRes"));
    CHECK(diags[1].stream == "stdout");
    const std::string blob = encodeDiagnosticsBlob(diags);
    std::vector<StoredDiagnostic> decoded;
    CHECK(decodeDiagnosticsBlob(blob, decoded));
    CHECK(decoded.size() == 2);
    CHECK(decoded[0].message == "bad thing");
    CHECK(decoded[1].message == "warn");

    // content addressing dedup: identical diagnostics -> identical blob bytes
    const std::string blob2 = encodeDiagnosticsBlob(diags);
    CHECK(Sha256::digest(blob) == Sha256::digest(blob2));
    // corrupt blob rejected
    CHECK(!decodeDiagnosticsBlob("garbage", decoded));
    CHECK(!decodeDiagnosticsBlob(blob.substr(0, blob.size() - 3), decoded));
    return true;
}

static bool testCompilerIdentitySensitivity() {
    CompilerIdentityInput base;
    base.version = "0.6.10";
    base.flavor = "tcc-debug";
    base.build_stamp = "Dec 27 2026 12:00:00";
    base.exe_path = "/tmp/compiler";
    base.file_size = 1234;
    base.mtime_ns = 111;
    base.ctime_ns = 222;
    base.dev = 3;
    base.ino = 4;
    base.exe_fingerprint = Hash256::of("fp", "a");
    const Hash256 h = computeCompilerIdentityHash(base);

    auto changed = base;
    changed.version = "0.6.11";
    CHECK(computeCompilerIdentityHash(changed) != h);
    changed = base; changed.flavor = "llvm-release";
    CHECK(computeCompilerIdentityHash(changed) != h);
    changed = base; changed.build_stamp = "Dec 28 2026 12:00:00";
    CHECK(computeCompilerIdentityHash(changed) != h);
    changed = base; changed.exe_path = "/tmp/other";
    CHECK(computeCompilerIdentityHash(changed) != h);
    changed = base; changed.file_size++;
    CHECK(computeCompilerIdentityHash(changed) != h);
    changed = base; changed.mtime_ns++;
    CHECK(computeCompilerIdentityHash(changed) != h);
    changed = base; changed.ctime_ns++;
    CHECK(computeCompilerIdentityHash(changed) != h);
    changed = base; changed.dev++;
    CHECK(computeCompilerIdentityHash(changed) != h);
    changed = base; changed.ino++;
    CHECK(computeCompilerIdentityHash(changed) != h);
    changed = base; changed.exe_fingerprint = Hash256::of("fp", "b");
    CHECK(computeCompilerIdentityHash(changed) != h);
    return true;
}

static bool testTargetPolicySensitivity() {
    TargetPolicyInput base;
    base.target_triple = "x86_64-linux-gnu";
    base.env_toggles = {{"CHEM_DISABLE_ALIAS_FACTS", "0"}};
    base.build_args = {{"mode", "debug"}};
    base.definitions = {"test=0"};
    const Hash256 h = computeTargetPolicyHash(base);

    auto changed = base; changed.target_triple = "aarch64-linux-gnu";
    CHECK(computeTargetPolicyHash(changed) != h);
    changed = base; changed.is64Bit = true;
    CHECK(computeTargetPolicyHash(changed) != h);
    changed = base; changed.job_type++;
    CHECK(computeTargetPolicyHash(changed) != h);
    changed = base; changed.job_mode++;
    CHECK(computeTargetPolicyHash(changed) != h);
    changed = base; changed.out_mode++;
    CHECK(computeTargetPolicyHash(changed) != h);
    changed = base; changed.def_out_mode++;
    CHECK(computeTargetPolicyHash(changed) != h);

    // Every TargetData field must affect the key (explicit encoding).
    bool TargetData::* td_fields[] = {
            &TargetData::c, &TargetData::tcc, &TargetData::clang,
            &TargetData::cbi, &TargetData::lsp, &TargetData::test,
            &TargetData::debug, &TargetData::debug_quick, &TargetData::debug_complete,
            &TargetData::release, &TargetData::release_safe, &TargetData::release_small,
            &TargetData::release_fast, &TargetData::posix, &TargetData::gnu,
            &TargetData::is64Bit, &TargetData::little_endian, &TargetData::big_endian,
            &TargetData::windows, &TargetData::win32, &TargetData::win64,
            &TargetData::isLinux, &TargetData::macos, &TargetData::freebsd,
            &TargetData::isUnix, &TargetData::android, &TargetData::cygwin,
            &TargetData::mingw32, &TargetData::mingw64, &TargetData::emscripten,
            &TargetData::musl, &TargetData::x86_64, &TargetData::x86, &TargetData::i386,
            &TargetData::arm, &TargetData::aarch64, &TargetData::powerpc,
            &TargetData::powerpc64, &TargetData::riscv, &TargetData::riscv32,
            &TargetData::riscv64, &TargetData::s390x, &TargetData::wasm32,
            &TargetData::wasm64, &TargetData::hard_float, &TargetData::web,
            &TargetData::server, &TargetData::client, &TargetData::js,
    };
    static_assert(sizeof(td_fields) / sizeof(td_fields[0]) == 49);
    for (auto field : td_fields) {
        TargetPolicyInput in = base;
        in.target_data.*field = true;
        CHECK(computeTargetPolicyHash(in) != h);
    }

#define CHECK_POLICY_FLIP(field)                                               \
    do {                                                                       \
        auto in = base;                                                        \
        in.field = !in.field;                                                  \
        CHECK(computeTargetPolicyHash(in) != h);                               \
    } while (0)
    CHECK_POLICY_FLIP(debug_info);
    CHECK_POLICY_FLIP(overflow_checks);
    CHECK_POLICY_FLIP(minify_c);
    CHECK_POLICY_FLIP(emit_c);
    CHECK_POLICY_FLIP(emit_js);
    CHECK_POLICY_FLIP(web_build);
    CHECK_POLICY_FLIP(keep_main_mangled);
    CHECK_POLICY_FLIP(is_testing_env);
    CHECK_POLICY_FLIP(safety_report);
    CHECK_POLICY_FLIP(safety_report_json);
    CHECK_POLICY_FLIP(bce_report);
    CHECK_POLICY_FLIP(check_report);
    CHECK_POLICY_FLIP(stop_on_file_error);
    CHECK_POLICY_FLIP(ignore_errors);
    CHECK_POLICY_FLIP(verbose);
    CHECK_POLICY_FLIP(benchmark);
    CHECK_POLICY_FLIP(benchmark_files);
    CHECK_POLICY_FLIP(benchmark_modules);
    CHECK_POLICY_FLIP(use_c);
    CHECK_POLICY_FLIP(use_tcc);
    CHECK_POLICY_FLIP(use_mod_obj_format);
    CHECK_POLICY_FLIP(translate_to_single_file);
    CHECK_POLICY_FLIP(force_recompile_plugins);
    CHECK_POLICY_FLIP(verbose_link);
    CHECK_POLICY_FLIP(debug_ir);
    CHECK_POLICY_FLIP(def_lto_on);
    CHECK_POLICY_FLIP(def_assertions_on);
    CHECK_POLICY_FLIP(def_profile_on);
    CHECK_POLICY_FLIP(def_static_on);
    CHECK_POLICY_FLIP(no_pie);
    CHECK_POLICY_FLIP(use_lld);
    CHECK_POLICY_FLIP(wasm_export_all);
    CHECK_POLICY_FLIP(out_ll_all);
    CHECK_POLICY_FLIP(out_asm_all);
    CHECK_POLICY_FLIP(fno_unwind_tables);
    CHECK_POLICY_FLIP(fno_asynchronous_unwind_tables);
#undef CHECK_POLICY_FLIP

    changed = base; changed.sanitizers = 1;
    CHECK(computeTargetPolicyHash(changed) != h);
    changed = base; changed.web_side = 1;
    CHECK(computeTargetPolicyHash(changed) != h);
    changed = base; changed.emit_js_dir = "out";
    CHECK(computeTargetPolicyHash(changed) != h);
    changed = base; changed.resources_path = "/res";
    CHECK(computeTargetPolicyHash(changed) != h);
    changed = base; changed.wasm_exports = {"foo"};
    CHECK(computeTargetPolicyHash(changed) != h);
    changed = base; changed.env_toggles = {{"CHEM_DISABLE_ALIAS_FACTS", "1"}};
    CHECK(computeTargetPolicyHash(changed) != h);
    changed = base; changed.env_toggles.push_back({"CHEM_DISABLE_CHECK_ELISION", "1"});
    CHECK(computeTargetPolicyHash(changed) != h);
    changed = base; changed.build_args = {{"mode", "release_fast"}};
    CHECK(computeTargetPolicyHash(changed) != h);
    changed = base; changed.definitions = {"test=1"};
    CHECK(computeTargetPolicyHash(changed) != h);
    // order of env/build args sorted by key function
    TargetPolicyInput p1 = base, p2 = base;
    p1.env_toggles = {{"A", "1"}, {"B", "2"}};
    p2.env_toggles = {{"B", "2"}, {"A", "1"}};
    CHECK(computeTargetPolicyHash(p1) == computeTargetPolicyHash(p2));
    return true;
}

static bool testModuleAndJobKeySensitivity() {
    JobKeyInput base;
    base.compiler_id = Hash256::of("c", "1");
    base.target_policy = Hash256::of("t", "1");
    base.build_script_hash = Hash256::of("b", "1");
    base.job_name = "main";
    base.job_type = 0;
    base.module_count = 1;
    ModuleKeyInput m;
    m.id = "pkg:main@0|/src";
    m.type = 4;
    m.files.push_back({"a.ch", 10, Hash256::of("raw", "a"), true, Hash256::of("tok", "a")});
    m.edges.push_back({"pkg:dep@4|/dep", "dep", {"foo:bar"}});
    base.modules = {m};
    base.module_order = {m.id};
    base.build_args = {{"mode", "debug"}};
    base.definitions = {"test=0"};
    const Hash256 h = computeJobKey(base);

    auto changed = base; changed.compiler_id = Hash256::of("c", "2");
    CHECK(computeJobKey(changed) != h);
    changed = base; changed.target_policy = Hash256::of("t", "2");
    CHECK(computeJobKey(changed) != h);
    changed = base; changed.build_script_hash = Hash256::of("b", "2");
    CHECK(computeJobKey(changed) != h);
    changed = base; changed.job_name = "other";
    CHECK(computeJobKey(changed) != h);
    changed = base; changed.job_type = 1;
    CHECK(computeJobKey(changed) != h);
    changed = base; changed.build_args = {{"mode", "release_fast"}};
    CHECK(computeJobKey(changed) != h);
    changed = base; changed.definitions = {"test=1"};
    CHECK(computeJobKey(changed) != h);

    // per-module field mutation sensitivity
    auto mutate_module = [&](auto fn) {
        JobKeyInput in = base;
        fn(in.modules[0]);
        return computeJobKey(in) != h;
    };
    CHECK(mutate_module([](ModuleKeyInput& x) { x.id = "other"; }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.type++; }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.package_kind++; }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.types_only = true; }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.is_remote = true; }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.stack_protector = "all"; }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.optimization_level = 2; }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.host = 1; }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.no_panic = 1; }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.no_alloc = 1; }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.no_unsafe = 1; }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.no_blocking = 1; }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.pure = 1; }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.capabilities = 1; }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.capabilities_declared = true; }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.headers = {"h.h"}; }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.include_dirs = {"/inc"}; }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.paths = {"/other"}; }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.indexers = {"idx"}; }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.compiler_interfaces = {"iface"}; }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.files[0].path = "b.ch"; }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.files[0].size++; }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.files[0].raw_hash = Hash256::of("raw", "b"); }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.files[0].canonical_ok = false; }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.files[0].canonical_hash = Hash256::of("tok", "b"); }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.edges[0].target_id = "other"; }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.edges[0].alias = "alias"; }));
    CHECK(mutate_module([](ModuleKeyInput& x) { x.edges[0].symbols = {"foo:baz"}; }));

    // canonical comment/whitespace edit policy: raw hash changes, canonical stays
    // -> module key changes (M1 whole-job still invalidates; documented).
    JobKeyInput raw_changed = base;
    raw_changed.modules[0].files[0].raw_hash = Hash256::of("raw", "commented");
    CHECK(computeJobKey(raw_changed) != h);

    // module vector sorting is deterministic; topological order list matters.
    JobKeyInput reordered = base;
    reordered.modules = {base.modules[0]};
    CHECK(computeJobKey(reordered) == h);
    reordered = base;
    reordered.module_order = {"different"};
    CHECK(computeJobKey(reordered) != h);

    // dependency edge change changes module key / job key (interface Merkle hook)
    ModuleKeyInput dep = m;
    dep.id = "pkg:dep@4|/dep";
    dep.edges.clear();
    dep.files = {{"dep.ch", 5, Hash256::of("raw", "d"), true, Hash256::of("tok", "d")}};
    JobKeyInput two = base;
    two.modules.push_back(dep);
    const Hash256 two_h = computeJobKey(two);
    JobKeyInput two_changed = two;
    two_changed.modules[0].edges[0].symbols = {"foo:changed"};
    CHECK(computeJobKey(two_changed) != two_h);

    // build script / build.lab key sensitivity
    const Hash256 bid = computeBuildScriptContentHash({{"/a", Hash256::of("f", "1")}});
    const Hash256 bid2 = computeBuildScriptContentHash({{"/a", Hash256::of("f", "2")}});
    CHECK(bid != bid2);
    CHECK(computeBuildScriptContentHash({{"/a", Hash256::of("f", "1")},
                                         {"/b", Hash256::of("f", "2")}}) ==
          computeBuildScriptContentHash({{"/b", Hash256::of("f", "2")},
                                         {"/a", Hash256::of("f", "1")}}));
    const Hash256 bl = computeBuildLabKey(base.compiler_id, base.target_policy, bid, "/app/chemical.mod");
    CHECK(bl != computeBuildLabKey(base.compiler_id, base.target_policy, bid2, "/app/chemical.mod"));
    CHECK(bl != computeBuildLabKey(base.compiler_id, base.target_policy, bid, "/other/chemical.mod"));
    CHECK(bl != computeBuildLabKey(Hash256::of("c", "2"), base.target_policy, bid, "/app/chemical.mod"));
    CHECK(bl != computeBuildLabKey(base.compiler_id, Hash256::of("t", "2"), bid, "/app/chemical.mod"));
    return true;
}

static bool testEnvToggleCollection() {
    setenv("CHEM_TEST_TOGGLE_A", "1", 1);
    setenv("CHEM_INCREMENTAL_CACHE_REPORT", "/tmp/report.json", 1);
    setenv("CHEM_DISABLE_INCREMENTAL_CACHE", "0", 1);
    setenv("CHEM_DISABLE_CACHE_DECL_MATERIALIZATION", "1", 1);
    const auto toggles = collectEnvironmentToggles();
    bool found = false;
    bool sorted = true;
    std::string prev;
    for (const auto& kv : toggles) {
        if (kv.first == "CHEM_TEST_TOGGLE_A" && kv.second == "1") found = true;
        CHECK(kv.first != "CHEM_INCREMENTAL_CACHE_REPORT");
        CHECK(kv.first != "CHEM_DISABLE_CACHE_DECL_MATERIALIZATION");
        if (!prev.empty()) CHECK(prev <= kv.first);
        prev = kv.first;
    }
    CHECK(found);
    CHECK(sorted);
    unsetenv("CHEM_TEST_TOGGLE_A");
    unsetenv("CHEM_INCREMENTAL_CACHE_REPORT");
    unsetenv("CHEM_DISABLE_INCREMENTAL_CACHE");
    unsetenv("CHEM_DISABLE_CACHE_DECL_MATERIALIZATION");
    return true;
}

static bool testFileHashCache() {
    const auto dir = testDir("filehash");
    const auto f = dir / "a.ch";
    writeFile(f, "public func a() : u64 { return 1u64 }\n");
    // Make mtime old enough to satisfy the racy-clean rule immediately.
    const auto old_time = fs::file_time_type::clock::now() - std::chrono::hours(1);
    fs::last_write_time(f, old_time);

    FileHashCache cache(dir.string());
    const auto r1 = cache.getOrCompute(f.string());
    CHECK(r1.ok);
    CHECK(!r1.from_stat_cache);
    CHECK(r1.raw_hash == Sha256::digest("public func a() : u64 { return 1u64 }\n"));
    CHECK(r1.canonical_ok);
    CHECK(cache.recomputed() == 1);
    CHECK(cache.statReused() == 0);
    cache.flush();

    FileHashCache cache2(dir.string());
    const auto r2 = cache2.getOrCompute(f.string());
    CHECK(r2.ok);
    CHECK(r2.from_stat_cache);
    CHECK(r2.raw_hash == r1.raw_hash);
    CHECK(r2.canonical_hash == r1.canonical_hash);
    CHECK(cache2.statReused() == 1);
    CHECK(cache2.recomputed() == 0);

    // Same-size edit changes ctime (and content) -> recompute.
    writeFile(f, "public func a() : u64 { return 2u64 }\n");
    fs::last_write_time(f, old_time);
    const auto r3 = cache2.getOrCompute(f.string());
    CHECK(r3.ok);
    CHECK(!r3.from_stat_cache);
    CHECK(r3.raw_hash != r1.raw_hash);
    CHECK(cache2.recomputed() == 1);

    // Racy file (mtime at/after memo record time) recomputes next run.
    const auto f2 = dir / "racy.ch";
    writeFile(f2, "var x = 1\n");
    FileHashCache c3(dir.string());
    const auto rr1 = c3.getOrCompute(f2.string());
    CHECK(rr1.ok);
    // Force recorded_ns older than mtime by setting future mtime.
    fs::last_write_time(f2, fs::file_time_type::clock::now() + std::chrono::hours(1));
    const auto rr2 = c3.getOrCompute(f2.string());
    CHECK(rr2.ok);
    CHECK(!rr2.from_stat_cache);

    // Missing file fails safely.
    const auto missing = c3.getOrCompute((dir / "nope.ch").string());
    CHECK(!missing.ok);
    CHECK(c3.readErrors() == 1);
    return true;
}

static bool testIncrementalCacheBasic() {
    const auto dir = testDir("inccache");
    const auto exe = dir / "fake-compiler";
    writeFile(exe, "fake compiler bytes");
    const auto build = dir / "build";
    fs::create_directories(build);

    unsetenv("CHEM_DISABLE_INCREMENTAL_CACHE");
    {
        IncrementalCache cache(build.string(), exe.string());
        CHECK(cache.enabled());
        CHECK(cache.root() == (build / "incremental-cache" / "v1").string());
        const Hash256 key = Hash256::of("job", "one");
        JobCheckResult miss;
        CHECK(!cache.lookupJob(key, miss));

        JobCheckResult res;
        res.exit_code = 0;
        res.diag_count = 0;
        res.stdout_bytes = "progress\n";
        CHECK(cache.storeJob(key, res));
        CHECK(fs::exists(cache.entryPath(key)));

        JobCheckResult hit;
        CHECK(cache.lookupJob(key, hit));
        CHECK(hit.exit_code == 0);
        CHECK(hit.stdout_bytes == "progress\n");
        CHECK(hit.diag_count == 0);

        // failure + content-addressed diagnostics blob
        std::vector<StoredDiagnostic> diags;
        Diag d;
        d.range.start = Position{1, 2};
        d.range.end = Position{1, 5};
        d.severity = DiagSeverity::Error;
        d.message = "arity mismatch";
        diags.push_back(storedDiagnosticFromDiag(d, "/src/a.ch", "TypeCheck"));
        bool ok = false;
        const Hash256 dsha1 = cache.storeDiagBlob(diags, ok);
        CHECK(ok && !dsha1.isZero());
        CHECK(fs::exists(cache.diagPath(dsha1)));
        const Hash256 dsha2 = cache.storeDiagBlob(diags, ok);
        CHECK(ok && dsha2 == dsha1);
        CHECK(cache.validateDiagBlob(dsha1));

        const Hash256 fkey = Hash256::of("job", "fail");
        JobCheckResult fail;
        fail.exit_code = 1;
        fail.diag_count = 1;
        fail.diag_sha = dsha1;
        fail.stderr_bytes = "error\n";
        CHECK(cache.storeJob(fkey, fail));
        JobCheckResult fail_hit;
        CHECK(cache.lookupJob(fkey, fail_hit));
        CHECK(fail_hit.exit_code == 1);
        CHECK(fail_hit.diag_count == 1);
        CHECK(fail_hit.diag_sha == dsha1);
        CHECK(fail_hit.stderr_bytes == "error\n");

        // corrupt diag blob -> entry rejected and rebuilt path possible
        const std::string dpath = cache.diagPath(dsha1);
        writeFile(dpath, "corrupt diagnostic blob");
        JobCheckResult corrupt_hit;
        CHECK(!cache.lookupJob(fkey, corrupt_hit));
        CHECK(!fs::exists(cache.entryPath(fkey)));

        // re-store valid diag blob then corrupt entry bytes
        const Hash256 dsha3 = cache.storeDiagBlob(diags, ok);
        CHECK(ok && dsha3 == dsha1);
        fail.diag_sha = dsha1;
        CHECK(cache.storeJob(fkey, fail));
        {
            std::ofstream out(cache.entryPath(fkey), std::ios::binary | std::ios::trunc);
            out << "CHMCINCRgarbage";
        }
        CHECK(!cache.lookupJob(fkey, corrupt_hit));
        CHECK(!fs::exists(cache.entryPath(fkey)));

        // truncated entry
        CHECK(cache.storeJob(fkey, fail));
        {
            fs::path p = cache.entryPath(fkey);
            const auto sz = fs::file_size(p);
            fs::resize_file(p, sz / 2);
        }
        CHECK(!cache.lookupJob(fkey, corrupt_hit));
    }

    // disable toggle: no read/write, no directory creation
    const auto build2 = dir / "build-disabled";
    fs::create_directories(build2);
    setenv("CHEM_DISABLE_INCREMENTAL_CACHE", "1", 1);
    {
        IncrementalCache disabled(build2.string(), exe.string());
        CHECK(!disabled.enabled());
        const Hash256 key = Hash256::of("job", "disabled");
        JobCheckResult res;
        CHECK(!disabled.storeJob(key, res));
        CHECK(!fs::exists(build2 / "incremental-cache"));
    }
    unsetenv("CHEM_DISABLE_INCREMENTAL_CACHE");
    {
        setenv("CHEM_DISABLE_INCREMENTAL_CACHE", "0", 1);
        IncrementalCache enabled(build2.string(), exe.string());
        CHECK(enabled.enabled());
        unsetenv("CHEM_DISABLE_INCREMENTAL_CACHE");
    }

    // env override directory
    const auto override_dir = dir / "override-cache";
    setenv("CHEM_INCREMENTAL_CACHE_DIR", override_dir.string().c_str(), 1);
    {
        IncrementalCache overridden(build2.string(), exe.string());
        CHECK(overridden.root() == (override_dir / "v1").string());
        JobCheckResult res;
        CHECK(overridden.storeJob(Hash256::of("k", "v"), res));
        CHECK(fs::exists(override_dir / "v1" / "entries"));
    }
    unsetenv("CHEM_INCREMENTAL_CACHE_DIR");
    return true;
}

static bool testAtomicConcurrentWrites() {
    const auto dir = testDir("atomic");
    const auto exe = dir / "compiler";
    writeFile(exe, "x");
    IncrementalCache cache(dir.string() + "/build", exe.string());
    const Hash256 key = Hash256::of("job", "concurrent");
    JobCheckResult res;
    res.exit_code = 0;
    res.stdout_bytes = std::string(300000, 'z');

    std::atomic<bool> failed{false};
    std::vector<std::thread> threads;
    for (int i = 0; i < 4; ++i) {
        threads.emplace_back([&]() {
            for (int j = 0; j < 5; ++j) {
                cache.storeJob(key, res);
                JobCheckResult out;
                if (cache.lookupJob(key, out) && out.stdout_bytes != res.stdout_bytes) {
                    failed.store(true);
                }
            }
        });
    }
    for (auto& t : threads) t.join();
    CHECK(!failed.load());
    JobCheckResult final_hit;
    CHECK(cache.lookupJob(key, final_hit));
    CHECK(final_hit.stdout_bytes == res.stdout_bytes);
    return true;
}

static bool testGcBounds() {
    const auto dir = testDir("gc");
    const auto exe = dir / "compiler";
    writeFile(exe, "x");
    const auto build = dir / "build";
    fs::create_directories(build);
    // 1 MB cap; store entries whose payloads exceed it.
    setenv("CHEM_INCREMENTAL_CACHE_MAX_MB", "1", 1);
    IncrementalCache cache(build.string(), exe.string());
    unsetenv("CHEM_INCREMENTAL_CACHE_MAX_MB");
    CHECK(cache.maxCacheBytes() == 1024ull * 1024ull);

    // sentinel outside cache root must never be touched
    const auto sentinel = dir / "outside.txt";
    writeFile(sentinel, "keep me");

    std::string big(900 * 1024, 'a');
    for (int i = 0; i < 4; ++i) {
        JobCheckResult res;
        res.stdout_bytes = big + std::to_string(i);
        const Hash256 key = Hash256::of("gc", std::to_string(i));
        CHECK(cache.storeJob(key, res));
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
    }
    CHECK(fs::exists(sentinel));
    CHECK(fs::file_size(sentinel) == 7);
    // old entries should have been pruned; newest should survive
    uint64_t entry_files = 0;
    for (const auto& e : fs::recursive_directory_iterator(cache.root())) {
        if (e.is_regular_file() && e.path().string().find("/entries/") != std::string::npos) {
            entry_files++;
        }
    }
    CHECK(entry_files < 4);
    // Cache remains usable after GC (a subsequent store/lookup round-trips).
    JobCheckResult post;
    post.exit_code = 0;
    CHECK(cache.storeJob(Hash256::of("gc", "post"), post));
    JobCheckResult post_hit;
    CHECK(cache.lookupJob(Hash256::of("gc", "post"), post_hit));
    return true;
}

static bool testDiagnosticCaptureBuffer() {
    DiagnosticCapture cap;
    CHECK(!chem::cache::diagnosticCaptureActive());
    cap.begin();
    CHECK(chem::cache::diagnosticCaptureActive());
    Diag d1;
    d1.range.start = Position{0, 0};
    d1.range.end = Position{0, 1};
    d1.severity = DiagSeverity::Error;
    d1.message = "b error";
    std::vector<Diag> v1{d1};
    chem::cache::capturePrintDiagnostics(v1, chem::string_view("/a.ch"), chem::string_view("Parse"));
    Diag d2 = d1;
    d2.severity = DiagSeverity::Warning;
    d2.message = "a warn";
    std::vector<Diag> v2{d2};
    chem::cache::capturePrintDiagnostics(v2, chem::string_view("/a.ch"), chem::string_view("Parse"));
    auto records = cap.finish();
    CHECK(!chem::cache::diagnosticCaptureActive());
    CHECK(records.size() == 2);
    // deterministic sorted order: by path/line/char/tag/severity/message
    CHECK(records[0].message == "b error");
    CHECK(records[1].message == "a warn");
    CHECK(records[0].stream == "stderr");
    CHECK(records[1].stream == "stdout");
    // empty capture -> zero records, no formatting
    DiagnosticCapture empty;
    empty.begin();
    CHECK(empty.finish().empty());
    return true;
}


static bool testCanonicalElisionAndRisk() {
    auto spanForLine = [](const std::string& src, std::size_t line) {
        CanonicalBodySpan span;
        std::size_t cur = 0;
        for (std::size_t l = 0; l < line; ++l) {
            cur = src.find('\n', cur);
            if (cur == std::string::npos) return span;
            ++cur;
        }
        const std::size_t end = src.find('\n', cur);
        const std::size_t brace = src.find('{', cur);
        span.line = static_cast<uint32_t>(line);
        span.character = (brace == std::string::npos || (end != std::string::npos && brace > end))
                ? 0 : static_cast<uint32_t>(brace - cur);
        return span;
    };
    const std::string f1 =
            "public func f(a : u64) : u64 {\n"
            "    var x = a + 1u64\n"
            "    return x\n"
            "}\n"
            "public func g(b : u64) : u64 {\n"
            "    return b * 2u64\n"
            "}\n";
    const std::string f2 =
            "public func f(a : u64) : u64 {\n"
            "    var y = a + 9u64\n"
            "    return y * y\n"
            "}\n"
            "public func g(b : u64) : u64 {\n"
            "    return b * 2u64\n"
            "}\n";
    const std::string g2 =
            "public func f(a : u64) : u64 {\n"
            "    var x = a + 1u64\n"
            "    return x\n"
            "}\n"
            "public func g(b : u64) : u64 {\n"
            "    return b * 7u64\n"
            "}\n";
    const std::string sig2 =
            "public func f(a : u32) : u64 {\n"
            "    var x = a + 1u64\n"
            "    return x\n"
            "}\n"
            "public func g(b : u64) : u64 {\n"
            "    return b * 2u64\n"
            "}\n";
    const std::string commented = "// top comment\n" + f1;
    const std::vector<CanonicalBodySpan> both{spanForLine(f1, 0), spanForLine(f1, 4)};
    const auto base = canonicalHashWithElidedBodies(f1, both);
    CHECK(base.canonical_ok);
    const auto f2h = canonicalHashWithElidedBodies(f2, both);
    CHECK(f2h.canonical_ok && f2h.canonical_hash == base.canonical_hash);
    const auto g2h = canonicalHashWithElidedBodies(g2, both);
    CHECK(g2h.canonical_ok && g2h.canonical_hash == base.canonical_hash);
    const auto sig2h = canonicalHashWithElidedBodies(sig2, both);
    CHECK(sig2h.canonical_ok && sig2h.canonical_hash != base.canonical_hash);
    const std::vector<CanonicalBodySpan> both_comment{spanForLine(commented, 1), spanForLine(commented, 5)};
    const auto comment_h = canonicalHashWithElidedBodies(commented, both_comment);
    CHECK(comment_h.canonical_ok && comment_h.canonical_hash == base.canonical_hash);

    // Only elide f: editing g's body must change the interface hash.
    const std::vector<CanonicalBodySpan> only_f{spanForLine(f1, 0)};
    const auto only_f_base = canonicalHashWithElidedBodies(f1, only_f);
    const auto only_f_body = canonicalHashWithElidedBodies(f2, only_f);
    const auto only_f_g = canonicalHashWithElidedBodies(g2, only_f);
    CHECK(only_f_base.canonical_ok && only_f_body.canonical_ok && only_f_g.canonical_ok);
    CHECK(only_f_body.canonical_hash == only_f_base.canonical_hash);
    CHECK(only_f_g.canonical_hash != only_f_base.canonical_hash);

    // Multi-character operator tokens keep exact source spans/offsets.
    const std::string ops1 =
            "public func f(a : u64) : u64 {\n    return a >> 1u64\n}\n"
            "public func g(b : u64) : u64 {\n    return b << 1u64\n}\n";
    const std::string ops2 =
            "public func f(a : u64) : u64 {\n    return a >> 2u64\n}\n"
            "public func g(b : u64) : u64 {\n    return b << 1u64\n}\n";
    const auto ops_base = canonicalHashWithElidedBodies(ops1, {});
    const auto ops_changed = canonicalHashWithElidedBodies(ops2, {});
    CHECK(ops_base.canonical_ok && ops_changed.canonical_ok);
    CHECK(ops_base.canonical_hash != ops_changed.canonical_hash);
    const auto ops_elided1 = canonicalHashWithElidedBodies(
            ops1, {spanForLine(ops1, 0), spanForLine(ops1, 3)});
    CHECK(ops_elided1.canonical_ok && ops_elided1.canonical_hash != ops_base.canonical_hash);

    // Bad spans fail closed (caller falls back to full canonical hash).
    CanonicalBodySpan bad_span{0, 0};
    const auto bad = canonicalHashWithElidedBodies(f1, {bad_span});
    CHECK(!bad.canonical_ok);
    const auto dup = canonicalHashWithElidedBodies(f1, {only_f[0], only_f[0]});
    CHECK(!dup.canonical_ok);
    const auto unbalanced = canonicalHashWithElidedBodies(
            "public func f() : void {\n    var x = 1\n", {spanForLine("public func f() : void {\n    var x = 1\n", 0)});
    CHECK(!unbalanced.canonical_ok);

    // Compile-time construct detection (canonical tokens only; comments ignored).
    CHECK(canonicalHashBytes("comptime if(true) { }\n").has_compile_time_tokens);
    CHECK(canonicalHashBytes("public func f() : void { @comptime }").has_compile_time_tokens);
    CHECK(canonicalHashBytes("public func f() : void { @expand }").has_compile_time_tokens);
    CHECK(canonicalHashBytes("#html { }").has_compile_time_tokens);
    CHECK(canonicalHashBytes("var s = `x${a}`\n").has_compile_time_tokens);
    CHECK(!canonicalHashBytes("// comptime #macro `x`\npublic func f() : u64 { return 1u64 }\n")
                   .has_compile_time_tokens);
    return true;
}

static bool testModuleCheckRecordAndKeys() {
    ModuleCheckRecord in;
    in.interface_hash = Hash256::of("iface", "a");
    in.can_materialize_decls = true;
    const std::string payload = encodeModuleCheckPayload(in);
    ModuleCheckRecord out;
    CHECK(decodeModuleCheckPayload(payload, out));
    CHECK(out.interface_hash == in.interface_hash && out.can_materialize_decls);

    std::string bad = payload;
    bad[0] = 'X';
    CHECK(!decodeModuleCheckPayload(bad, out));
    bad = payload;
    bad[8 + 32] = 2;
    CHECK(!decodeModuleCheckPayload(bad, out));
    CHECK(!decodeModuleCheckPayload(payload.substr(0, payload.size() - 1), out));
    CHECK(!decodeModuleCheckPayload(payload + "x", out));

    const Hash256 fp = Hash256::of("fingerprint", "m");
    const Hash256 dep_a = Hash256::of("content", "a");
    const Hash256 dep_b = Hash256::of("content", "b");
    const auto merkle = computeModuleContentMerkle(fp, {{"a", dep_a}});
    CHECK(merkle == computeModuleContentMerkle(fp, {{"a", dep_a}}));
    CHECK(merkle != computeModuleContentMerkle(Hash256::of("fingerprint", "n"), {{"a", dep_a}}));
    CHECK(merkle != computeModuleContentMerkle(fp, {{"a", dep_b}}));
    CHECK(computeModuleContentMerkle(fp, {{"a", dep_a}, {"b", dep_b}}) ==
          computeModuleContentMerkle(fp, {{"b", dep_b}, {"a", dep_a}}));

    const Hash256 own = Hash256::of("own", "x");
    const auto iface = computeModuleInterfaceHash(own, false, {{"a", dep_a}}, {{"a", dep_b}});
    CHECK(iface == computeModuleInterfaceHash(own, false, {{"a", dep_a}}, {{"a", dep_b}}));
    CHECK(iface != computeModuleInterfaceHash(Hash256::of("own", "y"), false, {{"a", dep_a}}, {{"a", dep_b}}));
    CHECK(iface != computeModuleInterfaceHash(own, false, {{"a", dep_b}}, {{"a", dep_b}}));
    // Content merkle only participates for compile-time-risky modules.
    CHECK(iface == computeModuleInterfaceHash(own, false, {{"a", dep_a}}, {{"a", Hash256::of("x", "y")}}));
    CHECK(computeModuleInterfaceHash(own, true, {{"a", dep_a}}, {{"a", dep_b}}) !=
          computeModuleInterfaceHash(own, true, {{"a", dep_a}}, {{"a", Hash256::of("x", "y")}}));

    ModuleKeyInput m;
    m.id = "mod@1|/src";
    m.type = 4;
    m.files.push_back({"a.ch", 10, Hash256::of("raw", "a"), true, Hash256::of("tok", "a")});
    m.edges.push_back({"dep@1|/dep", "dep", {"f:g"}});
    const Hash256 cid = Hash256::of("c", "1");
    const Hash256 tgt = Hash256::of("t", "1");
    const Hash256 script = Hash256::of("s", "1");
    const auto mkey = computeModuleCheckKey(m, {{"dep", dep_a}}, false, {{"dep", dep_b}}, cid, tgt, script);
    CHECK(mkey == computeModuleCheckKey(m, {{"dep", dep_a}}, false, {{"dep", dep_b}}, cid, tgt, script));
    CHECK(mkey != computeModuleCheckKey(m, {{"dep", dep_b}}, false, {{"dep", dep_b}}, cid, tgt, script));
    // Risky module check key folds dependency full content.
    const auto risky_key = computeModuleCheckKey(m, {{"dep", dep_a}}, true, {{"dep", dep_b}}, cid, tgt, script);
    CHECK(risky_key != computeModuleCheckKey(m, {{"dep", dep_a}}, true,
                                             {{"dep", Hash256::of("content", "z")}}, cid, tgt, script));
    CHECK(mkey == computeModuleCheckKey(m, {{"dep", dep_a}}, false, {{"dep", Hash256::of("content", "z")}},
                                        cid, tgt, script));
    ModuleKeyInput changed = m;
    changed.files[0].raw_hash = Hash256::of("raw", "b");
    CHECK(mkey != computeModuleCheckKey(changed, {{"dep", dep_a}}, false, {{"dep", dep_b}}, cid, tgt, script));
    CHECK(mkey != computeModuleCheckKey(m, {{"dep", dep_a}}, false, {{"dep", dep_b}},
                                        Hash256::of("c", "2"), tgt, script));
    CHECK(mkey != computeModuleCheckKey(m, {{"dep", dep_a}}, false, {{"dep", dep_b}},
                                        cid, Hash256::of("t", "2"), script));
    CHECK(mkey != computeModuleCheckKey(m, {{"dep", dep_a}}, false, {{"dep", dep_b}},
                                        cid, tgt, Hash256::of("s", "2")));
    return true;
}

static bool testIncrementalCacheModuleEntries() {
    const auto dir = testDir("module-cache");
    const auto exe = dir / "compiler";
    writeFile(exe, "compiler bytes");
    const auto build = dir / "build";
    fs::create_directories(build);
    unsetenv("CHEM_DISABLE_INCREMENTAL_CACHE");
    IncrementalCache cache(build.string(), exe.string());
    CHECK(cache.enabled());
    const Hash256 key = Hash256::of("mod-check", "k1");
    ModuleCheckRecord rec;
    rec.interface_hash = Hash256::of("iface", "1");
    rec.can_materialize_decls = true;
    ModuleCheckRecord miss;
    CHECK(!cache.lookupModule(key, miss));
    CHECK(cache.storeModule(key, rec));
    ModuleCheckRecord hit;
    CHECK(cache.lookupModule(key, hit));
    CHECK(hit.interface_hash == rec.interface_hash && hit.can_materialize_decls);

    // zero interface hash and missing interface hash entries are rejected
    ModuleCheckRecord zero;
    CHECK(!cache.storeModule(Hash256::of("mod-check", "zero"), zero));
    // corrupt entry -> rejected/quarantined and corrupt counter increments
    const std::string path = cache.entryPath(key);
    std::string bytes;
    CHECK(readFileBytes(path, bytes));
    bytes[static_cast<std::size_t>(bytes.size() / 2)] ^= 0x5A;
    atomicWriteFile(path, bytes);
    ModuleCheckRecord corrupt;
    CHECK(!cache.lookupModule(key, corrupt));
    CHECK(!fs::exists(path));
    // re-store and serve again
    CHECK(cache.storeModule(key, rec));
    CHECK(cache.lookupModule(key, hit));
    // module entries coexist with job entries
    JobCheckResult job;
    CHECK(cache.storeJob(key, job));
    CHECK(cache.lookupJob(key, job));

    setenv("CHEM_DISABLE_CACHE_DECL_MATERIALIZATION", "1", 1);
    CHECK(declMaterializationDisabledByEnv());
    setenv("CHEM_DISABLE_CACHE_DECL_MATERIALIZATION", "0", 1);
    CHECK(!declMaterializationDisabledByEnv());
    unsetenv("CHEM_DISABLE_CACHE_DECL_MATERIALIZATION");
    return true;
}

static bool testQuietDiagnosticsAndMemoRisk() {
    beginQuietDiagnostics();
    CHECK(quietDiagnosticsActive());
    noteQuietDiagnostics(3);
    CHECK(endQuietDiagnostics() == 3);
    CHECK(!quietDiagnosticsActive());

    const auto dir = testDir("memo-risk");
    const auto f = dir / "r.ch";
    writeFile(f, "comptime if(true) { }\npublic func a() : u64 { return 1u64 }\n");
    const auto old_time = fs::file_time_type::clock::now() - std::chrono::hours(1);
    fs::last_write_time(f, old_time);
    {
        FileHashCache c(dir.string());
        const auto r = c.getOrCompute(f.string());
        CHECK(r.ok && r.has_compile_time_tokens);
        c.flush();
    }
    FileHashCache c2(dir.string());
    const auto r2 = c2.getOrCompute(f.string());
    CHECK(r2.ok && r2.from_stat_cache && r2.has_compile_time_tokens);
    return true;
}

int main() {
    const auto base = fs::temp_directory_path() /
                      ("chem-cache-tests-" + std::to_string(::getpid()));
    std::error_code ec;
    fs::remove_all(base, ec);
    fs::create_directories(base, ec);
    g_tmp_root = base.string();

    bool ok = true;
    ok &= testSha256Vectors();
    ok &= testHasherCanonicalEncoding();
    ok &= testCanonicalSourceHashing();
    ok &= testCacheEntryFormat();
    ok &= testDiagnosticSerialization();
    ok &= testCompilerIdentitySensitivity();
    ok &= testTargetPolicySensitivity();
    ok &= testModuleAndJobKeySensitivity();
    ok &= testEnvToggleCollection();
    ok &= testFileHashCache();
    ok &= testIncrementalCacheBasic();
    ok &= testAtomicConcurrentWrites();
    ok &= testGcBounds();
    ok &= testDiagnosticCaptureBuffer();
    ok &= testCanonicalElisionAndRisk();
    ok &= testModuleCheckRecordAndKeys();
    ok &= testIncrementalCacheModuleEntries();
    ok &= testQuietDiagnosticsAndMemoRisk();

    fs::remove_all(base, ec);
    if (!ok) {
        std::cerr << "cache_tests: FAILED after " << g_checks << " checks\n";
        return 1;
    }
    std::cout << "cache_tests: OK (" << g_checks << " checks)\n";
    return 0;
}
