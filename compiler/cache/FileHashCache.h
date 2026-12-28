// Copyright (c) Chemical Language Foundation 2026.

#pragma once

#include "ContentHash.h"

#include <cstdint>
#include <map>
#include <string>

namespace chem::cache {

struct FileStatKey {
    uint64_t size = 0;
    uint64_t mtime_ns = 0;
    uint64_t ctime_ns = 0;
    uint64_t dev = 0;
    uint64_t ino = 0;
};

bool statFileKey(const std::string& path, FileStatKey& out);

struct FileHashResult {
    bool ok = false;
    uint64_t size = 0;
    Hash256 raw_hash{};
    bool canonical_ok = false;
    Hash256 canonical_hash{};
    bool has_compile_time_tokens = false;
    bool from_stat_cache = false;
};

/**
 * Persistent stat-key memo for raw + canonical source hashes. A memo entry is
 * only reused when all of size/dev/ino/mtime_ns/ctime_ns match AND the file's
 * mtime is strictly older than the time the memo entry was recorded
 * (racy-clean rule). Anything else re-reads and re-hashes the file.
 */
class FileHashCache {
public:
    explicit FileHashCache(std::string cache_root);

    FileHashResult getOrCompute(const std::string& path);

    /** Persist updated memo (atomic); no-op when not dirty. Never throws. */
    void flush();

    uint64_t statReused() const { return stat_reused_; }
    uint64_t recomputed() const { return recomputed_; }
    uint64_t readErrors() const { return read_errors_; }

private:
    struct Entry {
        FileStatKey stat{};
        uint64_t recorded_ns = 0;
        Hash256 raw_hash{};
        bool canonical_ok = false;
        Hash256 canonical_hash{};
        bool has_compile_time_tokens = false;
    };

    void load();
    void maybeLoad();

    std::string memo_path_;
    std::map<std::string, Entry> entries_;
    bool loaded_ = false;
    bool dirty_ = false;
    uint64_t stat_reused_ = 0;
    uint64_t recomputed_ = 0;
    uint64_t read_errors_ = 0;
};

} // namespace chem::cache
