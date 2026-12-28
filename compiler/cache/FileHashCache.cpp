// Copyright (c) Chemical Language Foundation 2026.

#include "FileHashCache.h"
#include "CanonicalSource.h"

#include <cstring>
#include <filesystem>
#include <fstream>

#if defined(_WIN32)
#include <windows.h>
#else
#include <sys/stat.h>
#endif

namespace chem::cache {

bool statFileKey(const std::string& path, FileStatKey& out) {
#if defined(_WIN32)
    WIN32_FILE_ATTRIBUTE_DATA data{};
    if (!GetFileAttributesExA(path.c_str(), GetFileExInfoStandard, &data)) return false;
    uint64_t mtime = (static_cast<uint64_t>(data.ftLastWriteTime.dwHighDateTime) << 32) |
                     data.ftLastWriteTime.dwLowDateTime;
    uint64_t ctime = (static_cast<uint64_t>(data.ftCreationTime.dwHighDateTime) << 32) |
                     data.ftCreationTime.dwLowDateTime;
    out.size = (static_cast<uint64_t>(data.nFileSizeHigh) << 32) | data.nFileSizeLow;
    out.mtime_ns = mtime * 100ull;
    out.ctime_ns = ctime * 100ull;
    out.dev = 0;
    out.ino = 0;
    return true;
#else
    struct stat st{};
    if (::stat(path.c_str(), &st) != 0) return false;
    out.size = static_cast<uint64_t>(st.st_size);
    out.dev = static_cast<uint64_t>(st.st_dev);
    out.ino = static_cast<uint64_t>(st.st_ino);
#if defined(__APPLE__)
    out.mtime_ns = static_cast<uint64_t>(st.st_mtimespec.tv_sec) * 1000000000ull +
                   static_cast<uint64_t>(st.st_mtimespec.tv_nsec);
    out.ctime_ns = static_cast<uint64_t>(st.st_ctimespec.tv_sec) * 1000000000ull +
                   static_cast<uint64_t>(st.st_ctimespec.tv_nsec);
#else
    out.mtime_ns = static_cast<uint64_t>(st.st_mtim.tv_sec) * 1000000000ull +
                   static_cast<uint64_t>(st.st_mtim.tv_nsec);
    out.ctime_ns = static_cast<uint64_t>(st.st_ctim.tv_sec) * 1000000000ull +
                   static_cast<uint64_t>(st.st_ctim.tv_nsec);
#endif
    return true;
#endif
}

namespace {

constexpr char kMemoMagic[8] = {'C', 'H', 'M', 'F', 'H', '0', '0', '1'};
constexpr uint32_t kMemoSchema = 2;

struct Writer {
    std::string out;
    void raw(const void* p, size_t n) { out.append(static_cast<const char*>(p), n); }
    void u8(uint8_t v) { out.push_back(static_cast<char>(v)); }
    void u32(uint32_t v) {
        uint8_t b[4] = {uint8_t(v), uint8_t(v >> 8), uint8_t(v >> 16), uint8_t(v >> 24)};
        raw(b, 4);
    }
    void u64(uint64_t v) {
        uint8_t b[8];
        for (int i = 0; i < 8; ++i) b[i] = uint8_t(v >> (i * 8));
        raw(b, 8);
    }
    void str(const std::string& s) {
        u64(s.size());
        raw(s.data(), s.size());
    }
    void hash(const Hash256& h) { raw(h.bytes.data(), 32); }
};

struct Reader {
    const std::string& in;
    size_t pos = 0;
    bool raw(void* out, size_t n) {
        if (in.size() - pos < n) return false;
        std::memcpy(out, in.data() + pos, n);
        pos += n;
        return true;
    }
    bool u8(uint8_t& v) { return raw(&v, 1); }
    bool u32(uint32_t& v) {
        uint8_t b[4];
        if (!raw(b, 4)) return false;
        v = uint32_t(b[0]) | (uint32_t(b[1]) << 8) | (uint32_t(b[2]) << 16) | (uint32_t(b[3]) << 24);
        return true;
    }
    bool u64(uint64_t& v) {
        uint8_t b[8];
        if (!raw(b, 8)) return false;
        v = 0;
        for (int i = 0; i < 8; ++i) v |= uint64_t(b[i]) << (i * 8);
        return true;
    }
    bool str(std::string& s) {
        uint64_t len = 0;
        if (!u64(len)) return false;
        if (len > in.size() - pos) return false;
        s.assign(in.data() + pos, static_cast<size_t>(len));
        pos += static_cast<size_t>(len);
        return true;
    }
    bool hash(Hash256& h) { return raw(h.bytes.data(), 32); }
    bool done() const { return pos == in.size(); }
};

} // namespace

FileHashCache::FileHashCache(std::string cache_root)
    : memo_path_(std::move(cache_root) + "/file-hashes.dat") {}

void FileHashCache::load() {
    loaded_ = true;
    std::string bytes;
    std::ifstream in(memo_path_, std::ios::binary);
    if (!in.is_open()) return;
    bytes.assign(std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>());
    if (bytes.size() < 12 || std::memcmp(bytes.data(), kMemoMagic, 8) != 0) return;
    Reader r{bytes, 8};
    uint32_t schema = 0, count = 0;
    if (!r.u32(schema) || !r.u32(count)) return;
    if (schema != kMemoSchema || count > 2000000u) return;
    for (uint32_t i = 0; i < count; ++i) {
        std::string path;
        Entry e;
        uint8_t canonical_ok = 0;
        uint8_t compile_time_tokens = 0;
        if (!r.str(path) || !r.u64(e.stat.size) || !r.u64(e.stat.mtime_ns) ||
            !r.u64(e.stat.ctime_ns) || !r.u64(e.stat.dev) || !r.u64(e.stat.ino) ||
            !r.u64(e.recorded_ns) || !r.hash(e.raw_hash) || !r.u8(canonical_ok) ||
            !r.hash(e.canonical_hash) || !r.u8(compile_time_tokens)) {
            entries_.clear();
            return;
        }
        e.canonical_ok = canonical_ok != 0;
        e.has_compile_time_tokens = compile_time_tokens != 0;
        entries_[std::move(path)] = e;
    }
    if (!r.done()) entries_.clear();
}

void FileHashCache::maybeLoad() {
    if (!loaded_) load();
}

FileHashResult FileHashCache::getOrCompute(const std::string& path) {
    maybeLoad();
    FileHashResult out;
    FileStatKey st;
    if (!statFileKey(path, st)) {
        read_errors_++;
        return out;
    }
    auto it = entries_.find(path);
    if (it != entries_.end()) {
        const Entry& e = it->second;
        const bool stat_equal =
                e.stat.size == st.size && e.stat.mtime_ns == st.mtime_ns &&
                e.stat.ctime_ns == st.ctime_ns && e.stat.dev == st.dev &&
                e.stat.ino == st.ino;
        // Racy-clean: only trust when the file mtime is strictly older than
        // the recorded time (a same-second edit must recompute).
        if (stat_equal && st.mtime_ns < e.recorded_ns) {
            out.ok = true;
            out.size = e.stat.size;
            out.raw_hash = e.raw_hash;
            out.canonical_ok = e.canonical_ok;
            out.canonical_hash = e.canonical_hash;
            out.has_compile_time_tokens = e.has_compile_time_tokens;
            out.from_stat_cache = true;
            stat_reused_++;
            return out;
        }
    }

    const auto hashes = hashSourceFile(path);
    if (!hashes.ok) {
        read_errors_++;
        return out;
    }
    recomputed_++;
    out.ok = true;
    out.size = st.size;
    out.raw_hash = hashes.raw_hash;
    out.canonical_ok = hashes.canonical_ok;
    out.canonical_hash = hashes.canonical_hash;
    out.has_compile_time_tokens = hashes.has_compile_time_tokens;
    out.from_stat_cache = false;

    Entry e;
    e.stat = st;
    e.recorded_ns = nowNs();
    e.raw_hash = hashes.raw_hash;
    e.canonical_ok = hashes.canonical_ok;
    e.canonical_hash = hashes.canonical_hash;
    e.has_compile_time_tokens = hashes.has_compile_time_tokens;
    entries_[path] = e;
    dirty_ = true;
    return out;
}

void FileHashCache::flush() {
    if (!dirty_) return;
    Writer w;
    w.raw(kMemoMagic, 8);
    w.u32(kMemoSchema);
    w.u32(static_cast<uint32_t>(entries_.size()));
    for (const auto& kv : entries_) {
        w.str(kv.first);
        w.u64(kv.second.stat.size);
        w.u64(kv.second.stat.mtime_ns);
        w.u64(kv.second.stat.ctime_ns);
        w.u64(kv.second.stat.dev);
        w.u64(kv.second.stat.ino);
        w.u64(kv.second.recorded_ns);
        w.hash(kv.second.raw_hash);
        w.u8(kv.second.canonical_ok ? 1 : 0);
        w.hash(kv.second.canonical_hash);
        w.u8(kv.second.has_compile_time_tokens ? 1 : 0);
    }
    if (atomicWriteFile(memo_path_, w.out)) {
        dirty_ = false;
    }
}

} // namespace chem::cache
