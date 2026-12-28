// Copyright (c) Chemical Language Foundation 2026.

#pragma once

#include "CacheEntry.h"
#include "CacheKey.h"
#include "FileHashCache.h"

#include <atomic>
#include <cstdint>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

namespace chem::cache {

/** Process-wide counters, written as JSON when CHEM_INCREMENTAL_CACHE_REPORT is set. */
struct CacheStats {
    std::atomic<uint64_t> entries_hit{0};
    std::atomic<uint64_t> entries_miss{0};
    std::atomic<uint64_t> entries_corrupt{0};
    std::atomic<uint64_t> entries_written{0};
    std::atomic<uint64_t> entries_gc_deleted{0};
    std::atomic<uint64_t> entries_read_errors{0};
    std::atomic<uint64_t> diag_blobs_written{0};
    std::atomic<uint64_t> diag_blob_hits{0};

    std::atomic<uint64_t> module_entries_hit{0};
    std::atomic<uint64_t> module_entries_miss{0};
    std::atomic<uint64_t> module_entries_corrupt{0};
    std::atomic<uint64_t> module_entries_written{0};

    std::atomic<uint64_t> modules_total{0};
    std::atomic<uint64_t> modules_full_checked{0};
    std::atomic<uint64_t> modules_decl_materialized{0};
    std::atomic<uint64_t> modules_cache_hit{0};
    std::atomic<uint64_t> modules_skipped{0};
    std::atomic<uint64_t> modules_failed{0};

    std::atomic<uint64_t> phases_modules_parsed{0};
    std::atomic<uint64_t> phases_modules_symres{0};
    std::atomic<uint64_t> phases_modules_type_checked{0};
    std::atomic<uint64_t> phases_modules_mir_lowered{0};
    std::atomic<uint64_t> phases_files_parsed{0};

    std::atomic<uint64_t> diagnostics_count{0};
    std::atomic<uint64_t> diagnostics_formatted{0};

    std::atomic<uint64_t> hashes_stat_reused{0};
    std::atomic<uint64_t> hashes_recomputed{0};

    std::mutex meta_mutex;
    bool enabled = false;
    bool cache_used = false;
    std::string cache_dir;
    std::string job_key;
    std::string compiler_key;
    std::string target_key;
    std::vector<std::string> full_checked_names;
    std::vector<std::string> decl_materialized_names;
    std::vector<std::string> cache_hit_names;
    std::string reason;
};

CacheStats& globalCacheStats();

/** True when CHEM_DISABLE_INCREMENTAL_CACHE is set to a non-empty, non-"0" value. */
bool incrementalCacheDisabledByEnv();

/** True when CHEM_DISABLE_CACHE_DECL_MATERIALIZATION disables declaration-only reuse. */
bool declMaterializationDisabledByEnv();

/**
 * Persistent content-addressed cache rooted at
 *   <build_dir>/incremental-cache/v1      (default)
 * or $CHEM_INCREMENTAL_CACHE_DIR/v1       (tests only).
 * Every file is derived data and safe to delete; layout:
 *   entries/<2hex>/<64hex>.entry
 *   diag/<64hex>.diag
 *   file-hashes.dat
 *   tmp/ (atomic rename staging; actually temp files live next to targets)
 */
class IncrementalCache {
public:
    IncrementalCache(std::string build_dir, std::string exe_path);
    ~IncrementalCache();

    IncrementalCache(const IncrementalCache&) = delete;
    IncrementalCache& operator=(const IncrementalCache&) = delete;

    bool enabled() const { return enabled_; }
    const std::string& root() const { return root_; }
    const CompilerIdentity& compilerIdentity() const { return compiler_id_; }

    std::string entryPath(const Hash256& key) const;
    std::string diagPath(const Hash256& sha) const;

    /** Look up a whole-job check entry. Returns true on a valid hit. */
    bool lookupJob(const Hash256& key, JobCheckResult& out);

    /** Store a whole-job check entry atomically. */
    bool storeJob(const Hash256& key, const JobCheckResult& result);

    /** Look up a per-module zero-diagnostic check entry. */
    bool lookupModule(const Hash256& key, ModuleCheckRecord& out);

    /** Store a per-module check entry atomically. */
    bool storeModule(const Hash256& key, const ModuleCheckRecord& record);

    /**
     * Store structured diagnostics under diag/<sha>.diag, returning their
     * content-addressed SHA-256. Empty diagnostics produce zero hash and no file.
     */
    Hash256 storeDiagBlob(const std::vector<StoredDiagnostic>& diagnostics, bool& ok);

    /** Validate that diag blob exists and matches sha. */
    bool validateDiagBlob(const Hash256& sha);

    FileHashCache& fileHashes() { return file_hashes_; }
    void flushFileHashes() { file_hashes_.flush(); }

    /** Prune only files inside this cache root when over the size bound. */
    bool runGc();

    uint64_t maxCacheBytes() const { return max_bytes_; }

private:
    bool readEntryFile(const Hash256& key, std::string& out, bool& missing);
    void quarantineCorrupt(const std::string& path);

    std::string root_;
    bool enabled_ = true;
    CompilerIdentity compiler_id_;
    uint64_t max_bytes_ = 512ull * 1024ull * 1024ull;
    FileHashCache file_hashes_;
    std::once_flag gc_once_;
};

/** Write report JSON if CHEM_INCREMENTAL_CACHE_REPORT is set (called at exit + manually). */
void writeCacheReportIfRequested();
void resetGlobalCacheStatsForTests();

} // namespace chem::cache
