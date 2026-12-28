// Copyright (c) Chemical Language Foundation 2026.

#include "IncrementalCache.h"

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <sstream>
#include <system_error>

namespace chem::cache {

namespace {

std::string envOrEmpty(const char* name) {
    const char* v = std::getenv(name);
    return v ? std::string(v) : std::string();
}

std::string jsonEscape(const std::string& in) {
    std::string out;
    out.reserve(in.size() + 8);
    for (unsigned char c : in) {
        switch (c) {
            case '"': out += "\\\""; break;
            case '\\': out += "\\\\"; break;
            case '\n': out += "\\n"; break;
            case '\r': out += "\\r"; break;
            case '\t': out += "\\t"; break;
            default:
                if (c < 0x20) {
                    char buf[8];
                    std::snprintf(buf, sizeof(buf), "\\u%04x", c);
                    out += buf;
                } else {
                    out.push_back(static_cast<char>(c));
                }
        }
    }
    return out;
}

std::string jsonArray(const std::vector<std::string>& items) {
    std::string out = "[";
    for (size_t i = 0; i < items.size(); ++i) {
        if (i != 0) out += ",";
        out += "\"";
        out += jsonEscape(items[i]);
        out += "\"";
    }
    out += "]";
    return out;
}

void writeReportTo(const std::string& path) {
    if (path.empty()) return;
    auto& s = globalCacheStats();
    std::lock_guard<std::mutex> lock(s.meta_mutex);
    std::ostringstream os;
    os << "{\n";
    os << "  \"schema\": \"chem-incremental-cache-report.v1\",\n";
    os << "  \"enabled\": " << (s.enabled ? "true" : "false") << ",\n";
    os << "  \"cache_used\": " << (s.cache_used ? "true" : "false") << ",\n";
    os << "  \"reason\": \"" << jsonEscape(s.reason) << "\",\n";
    os << "  \"cache_dir\": \"" << jsonEscape(s.cache_dir) << "\",\n";
    os << "  \"keys\": {\"job\": \"" << jsonEscape(s.job_key)
       << "\", \"compiler\": \"" << jsonEscape(s.compiler_key)
       << "\", \"target\": \"" << jsonEscape(s.target_key) << "\"},\n";
    os << "  \"entries\": {\"hit\": " << s.entries_hit.load()
       << ", \"miss\": " << s.entries_miss.load()
       << ", \"corrupt\": " << s.entries_corrupt.load()
       << ", \"written\": " << s.entries_written.load()
       << ", \"gc_deleted\": " << s.entries_gc_deleted.load()
       << ", \"read_errors\": " << s.entries_read_errors.load()
       << ", \"diag_blobs_written\": " << s.diag_blobs_written.load() << "},\n";
    os << "  \"module_entries\": {\"hit\": " << s.module_entries_hit.load()
       << ", \"miss\": " << s.module_entries_miss.load()
       << ", \"corrupt\": " << s.module_entries_corrupt.load()
       << ", \"written\": " << s.module_entries_written.load() << "},\n";
    os << "  \"modules\": {\"total\": " << s.modules_total.load()
       << ", \"full_checked\": " << s.modules_full_checked.load()
       << ", \"decl_materialized\": " << s.modules_decl_materialized.load()
       << ", \"cache_hit\": " << s.modules_cache_hit.load()
       << ", \"skipped\": " << s.modules_skipped.load()
       << ", \"failed\": " << s.modules_failed.load()
       << ", \"full_checked_names\": " << jsonArray(s.full_checked_names)
       << ", \"decl_materialized_names\": " << jsonArray(s.decl_materialized_names)
       << ", \"cache_hit_names\": " << jsonArray(s.cache_hit_names) << "},\n";
    os << "  \"phases\": {\"modules_parsed\": " << s.phases_modules_parsed.load()
       << ", \"modules_symres\": " << s.phases_modules_symres.load()
       << ", \"modules_type_checked\": " << s.phases_modules_type_checked.load()
       << ", \"modules_mir_lowered\": " << s.phases_modules_mir_lowered.load()
       << ", \"files_parsed\": " << s.phases_files_parsed.load() << "},\n";
    os << "  \"diagnostics\": {\"count\": " << s.diagnostics_count.load()
       << ", \"formatted\": " << s.diagnostics_formatted.load()
       << ", \"blob_hits\": " << s.diag_blob_hits.load() << "},\n";
    os << "  \"hashes\": {\"stat_reused\": " << s.hashes_stat_reused.load()
       << ", \"recomputed\": " << s.hashes_recomputed.load() << "}\n";
    os << "}\n";
    atomicWriteFile(path, os.str());
}

void writeReportFromEnv() {
    writeReportTo(envOrEmpty("CHEM_INCREMENTAL_CACHE_REPORT"));
}

std::once_flag g_report_once;

} // namespace

CacheStats& globalCacheStats() {
    static CacheStats stats;
    static bool registered = []() {
        std::call_once(g_report_once, []() {
            std::atexit(writeReportFromEnv);
        });
        return true;
    }();
    (void) registered;
    return stats;
}

void writeCacheReportIfRequested() {
    writeReportTo(envOrEmpty("CHEM_INCREMENTAL_CACHE_REPORT"));
}

void resetGlobalCacheStatsForTests() {
    auto& s = globalCacheStats();
    s.entries_hit = 0;
    s.entries_miss = 0;
    s.entries_corrupt = 0;
    s.entries_written = 0;
    s.entries_gc_deleted = 0;
    s.entries_read_errors = 0;
    s.diag_blobs_written = 0;
    s.diag_blob_hits = 0;
    s.module_entries_hit = 0;
    s.module_entries_miss = 0;
    s.module_entries_corrupt = 0;
    s.module_entries_written = 0;
    s.modules_total = 0;
    s.modules_full_checked = 0;
    s.modules_decl_materialized = 0;
    s.modules_cache_hit = 0;
    s.modules_skipped = 0;
    s.modules_failed = 0;
    s.phases_modules_parsed = 0;
    s.phases_modules_symres = 0;
    s.phases_modules_type_checked = 0;
    s.phases_modules_mir_lowered = 0;
    s.phases_files_parsed = 0;
    s.diagnostics_count = 0;
    s.diagnostics_formatted = 0;
    s.hashes_stat_reused = 0;
    s.hashes_recomputed = 0;
    std::lock_guard<std::mutex> lock(s.meta_mutex);
    s.enabled = false;
    s.cache_used = false;
    s.cache_dir.clear();
    s.job_key.clear();
    s.compiler_key.clear();
    s.target_key.clear();
    s.full_checked_names.clear();
    s.decl_materialized_names.clear();
    s.cache_hit_names.clear();
    s.reason.clear();
}

bool incrementalCacheDisabledByEnv() {
    const char* v = std::getenv("CHEM_DISABLE_INCREMENTAL_CACHE");
    if (!v || v[0] == '\0') return false;
    if (v[0] == '0' && v[1] == '\0') return false;
    return true;
}

bool declMaterializationDisabledByEnv() {
    const char* v = std::getenv("CHEM_DISABLE_CACHE_DECL_MATERIALIZATION");
    if (!v || v[0] == '\0') return false;
    if (v[0] == '0' && v[1] == '\0') return false;
    return true;
}

IncrementalCache::IncrementalCache(std::string build_dir, std::string exe_path)
    : file_hashes_("") {
    enabled_ = !incrementalCacheDisabledByEnv();
    std::string override_dir = envOrEmpty("CHEM_INCREMENTAL_CACHE_DIR");
    if (!override_dir.empty()) {
        root_ = override_dir + "/v1";
    } else if (!build_dir.empty()) {
        std::error_code ec;
        std::filesystem::path bd(build_dir);
        if (!bd.is_absolute()) {
            bd = std::filesystem::absolute(bd, ec);
        }
        root_ = (bd / "incremental-cache" / "v1").string();
    }
    // Rebind FileHashCache to the resolved root.
    file_hashes_ = FileHashCache(root_);

    const char* max_mb = std::getenv("CHEM_INCREMENTAL_CACHE_MAX_MB");
    if (max_mb && max_mb[0] != '\0') {
        char* end = nullptr;
        const unsigned long long value = std::strtoull(max_mb, &end, 10);
        if (end != max_mb && value > 0) {
            max_bytes_ = static_cast<uint64_t>(value) * 1024ull * 1024ull;
        }
    }

    compiler_id_ = computeCompilerIdentity(exe_path);
    if (compiler_id_.hash.isZero()) {
        // If we cannot stat/identify the executable never trust a cache.
        enabled_ = false;
    }

    auto& stats = globalCacheStats();
    std::lock_guard<std::mutex> lock(stats.meta_mutex);
    stats.enabled = enabled_;
    stats.cache_used = enabled_;
    stats.cache_dir = root_;
    stats.compiler_key = compiler_id_.hash.hex();
    if (!enabled_ && stats.reason.empty()) {
        stats.reason = incrementalCacheDisabledByEnv() ? "disabled-by-env" : "disabled";
    }
}

IncrementalCache::~IncrementalCache() {
    flushFileHashes();
}

std::string IncrementalCache::entryPath(const Hash256& key) const {
    const std::string hex = key.hex();
    return root_ + "/entries/" + hex.substr(0, 2) + "/" + hex + ".entry";
}

std::string IncrementalCache::diagPath(const Hash256& sha) const {
    return root_ + "/diag/" + sha.hex() + ".diag";
}

bool IncrementalCache::readEntryFile(const Hash256& key, std::string& out, bool& missing) {
    missing = false;
    const std::string path = entryPath(key);
    std::ifstream in(path, std::ios::binary);
    if (!in.is_open()) {
        std::error_code ec;
        if (!std::filesystem::exists(path, ec)) {
            missing = true;
        } else {
            globalCacheStats().entries_read_errors.fetch_add(1, std::memory_order_relaxed);
        }
        return false;
    }
    out.assign(std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>());
    if (in.bad()) {
        globalCacheStats().entries_read_errors.fetch_add(1, std::memory_order_relaxed);
        return false;
    }
    return true;
}

void IncrementalCache::quarantineCorrupt(const std::string& path) {
    // Only ever touch files inside our own cache tree.
    const std::string root_prefix = root_ + "/";
    if (path.rfind(root_prefix, 0) != 0) return;
    std::error_code ec;
    std::filesystem::remove(path, ec);
}

bool IncrementalCache::lookupJob(const Hash256& key, JobCheckResult& out) {
    if (!enabled_) {
        return false;
    }
    std::string file_bytes;
    bool missing = false;
    if (!readEntryFile(key, file_bytes, missing)) {
        if (missing) {
            globalCacheStats().entries_miss.fetch_add(1, std::memory_order_relaxed);
        } else {
            globalCacheStats().entries_corrupt.fetch_add(1, std::memory_order_relaxed);
        }
        return false;
    }
    std::string payload;
    std::string reason;
    if (!decodeCacheEntry(file_bytes, CacheEntryKind::JobCheck, key, payload, reason)) {
        globalCacheStats().entries_corrupt.fetch_add(1, std::memory_order_relaxed);
        quarantineCorrupt(entryPath(key));
        return false;
    }
    JobCheckResult result;
    if (!decodeJobCheckPayload(payload, result)) {
        globalCacheStats().entries_corrupt.fetch_add(1, std::memory_order_relaxed);
        quarantineCorrupt(entryPath(key));
        return false;
    }
    if (result.diag_count > 0) {
        if (result.diag_sha.isZero() || !validateDiagBlob(result.diag_sha)) {
            globalCacheStats().entries_corrupt.fetch_add(1, std::memory_order_relaxed);
            quarantineCorrupt(entryPath(key));
            return false;
        }
        globalCacheStats().diag_blob_hits.fetch_add(1, std::memory_order_relaxed);
    }
    out = std::move(result);
    globalCacheStats().entries_hit.fetch_add(1, std::memory_order_relaxed);
    return true;
}

bool IncrementalCache::lookupModule(const Hash256& key, ModuleCheckRecord& out) {
    if (!enabled_) return false;
    std::string file_bytes;
    bool missing = false;
    if (!readEntryFile(key, file_bytes, missing)) {
        if (missing) {
            globalCacheStats().module_entries_miss.fetch_add(1, std::memory_order_relaxed);
        } else {
            globalCacheStats().module_entries_corrupt.fetch_add(1, std::memory_order_relaxed);
        }
        return false;
    }
    std::string payload;
    std::string reason;
    if (!decodeCacheEntry(file_bytes, CacheEntryKind::ModuleCheck, key, payload, reason)) {
        globalCacheStats().module_entries_corrupt.fetch_add(1, std::memory_order_relaxed);
        quarantineCorrupt(entryPath(key));
        return false;
    }
    ModuleCheckRecord record;
    if (!decodeModuleCheckPayload(payload, record) || record.interface_hash.isZero()) {
        globalCacheStats().module_entries_corrupt.fetch_add(1, std::memory_order_relaxed);
        quarantineCorrupt(entryPath(key));
        return false;
    }
    out = record;
    globalCacheStats().module_entries_hit.fetch_add(1, std::memory_order_relaxed);
    return true;
}

bool IncrementalCache::storeModule(const Hash256& key, const ModuleCheckRecord& record) {
    if (!enabled_ || record.interface_hash.isZero()) return false;
    const std::string payload = encodeModuleCheckPayload(record);
    const std::string entry = encodeCacheEntry(CacheEntryKind::ModuleCheck, key, payload);
    if (!atomicWriteFile(entryPath(key), entry)) return false;
    globalCacheStats().module_entries_written.fetch_add(1, std::memory_order_relaxed);
    return true;
}

bool IncrementalCache::storeJob(const Hash256& key, const JobCheckResult& result) {
    if (!enabled_) return false;
    if (result.diag_count > 0 && (result.diag_sha.isZero() || !validateDiagBlob(result.diag_sha))) {
        // Never publish an entry referencing a missing/corrupt diag blob.
        return false;
    }
    const std::string payload = encodeJobCheckPayload(result);
    const std::string entry = encodeCacheEntry(CacheEntryKind::JobCheck, key, payload);
    if (!atomicWriteFile(entryPath(key), entry)) {
        return false;
    }
    globalCacheStats().entries_written.fetch_add(1, std::memory_order_relaxed);
    runGc();
    return true;
}

Hash256 IncrementalCache::storeDiagBlob(const std::vector<StoredDiagnostic>& diagnostics, bool& ok) {
    ok = false;
    if (!enabled_ || diagnostics.empty()) {
        ok = diagnostics.empty();
        return Hash256::zero();
    }
    const std::string blob = encodeDiagnosticsBlob(diagnostics);
    const Hash256 sha = Sha256::digest(blob);
    const std::string path = diagPath(sha);
    // Content-addressed: an existing valid blob can be shared.
    std::error_code ec;
    if (std::filesystem::exists(path, ec)) {
        std::string existing;
        if (readFileBytes(path, existing) && Sha256::digest(existing) == sha) {
            ok = true;
            return sha;
        }
    }
    if (!atomicWriteFile(path, blob)) {
        return Hash256::zero();
    }
    globalCacheStats().diag_blobs_written.fetch_add(1, std::memory_order_relaxed);
    ok = true;
    return sha;
}

bool IncrementalCache::validateDiagBlob(const Hash256& sha) {
    if (sha.isZero()) return false;
    const std::string path = diagPath(sha);
    std::string bytes;
    if (!readFileBytes(path, bytes)) {
        globalCacheStats().entries_corrupt.fetch_add(1, std::memory_order_relaxed);
        return false;
    }
    if (Sha256::digest(bytes) != sha) {
        globalCacheStats().entries_corrupt.fetch_add(1, std::memory_order_relaxed);
        quarantineCorrupt(path);
        return false;
    }
    std::vector<StoredDiagnostic> decoded;
    if (!decodeDiagnosticsBlob(bytes, decoded)) {
        globalCacheStats().entries_corrupt.fetch_add(1, std::memory_order_relaxed);
        quarantineCorrupt(path);
        return false;
    }
    return true;
}

bool IncrementalCache::runGc() {
    if (root_.empty()) return false;
    std::error_code ec;
    if (!std::filesystem::exists(root_, ec)) return false;

    struct FileInfo {
        std::string path;
        uint64_t size = 0;
        std::filesystem::file_time_type mtime{};
    };
    std::vector<FileInfo> candidates;
    uint64_t total = 0;
    for (auto it = std::filesystem::recursive_directory_iterator(root_, ec);
         !ec && it != std::filesystem::recursive_directory_iterator(); it.increment(ec)) {
        if (!it->is_regular_file(ec)) continue;
        const auto path = it->path().string();
        // Never touch anything outside our own subtree.
        if (path.rfind(root_ + "/", 0) != 0) continue;
        const uint64_t size = static_cast<uint64_t>(it->file_size(ec));
        total += size;
        if (path.find("/entries/") != std::string::npos ||
            path.find("/diag/") != std::string::npos) {
            candidates.push_back({path, size, it->last_write_time(ec)});
        }
    }
    if (ec || total <= max_bytes_) return false;
    std::sort(candidates.begin(), candidates.end(), [](const FileInfo& a, const FileInfo& b) {
        if (a.mtime != b.mtime) return a.mtime < b.mtime;
        return a.path < b.path;
    });
    uint64_t deleted = 0;
    const uint64_t target = max_bytes_ / 2;
    for (const auto& f : candidates) {
        if (total <= target) break;
        std::error_code rm_ec;
        if (std::filesystem::remove(f.path, rm_ec) && !rm_ec) {
            total -= std::min(total, f.size);
            deleted++;
        }
    }
    if (deleted != 0) {
        globalCacheStats().entries_gc_deleted.fetch_add(deleted, std::memory_order_relaxed);
    }
    return deleted != 0;
}

} // namespace chem::cache
