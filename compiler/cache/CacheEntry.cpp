// Copyright (c) Chemical Language Foundation 2026.

#include "CacheEntry.h"

#include <cstring>

namespace chem::cache {

namespace {

constexpr char kMagic[8] = {'C', 'H', 'M', 'C', 'I', 'N', 'C', 'R'};
constexpr std::size_t kHeaderSize = 8 + 4 + 1 + 3 + 32 + 8 + 32;
constexpr std::size_t kMaxPayloadSize = 64u * 1024u * 1024u;

struct Writer {
    std::string out;

    void raw(const void* data, std::size_t size) {
        out.append(static_cast<const char*>(data), size);
    }
    void u8(uint8_t v) { out.push_back(static_cast<char>(v)); }
    void u32(uint32_t v) {
        uint8_t b[4] = {
                static_cast<uint8_t>(v),
                static_cast<uint8_t>(v >> 8),
                static_cast<uint8_t>(v >> 16),
                static_cast<uint8_t>(v >> 24),
        };
        raw(b, 4);
    }
    void i32(int32_t v) { u32(static_cast<uint32_t>(v)); }
    void u64(uint64_t v) {
        uint8_t b[8];
        for (int i = 0; i < 8; ++i) b[i] = static_cast<uint8_t>(v >> (i * 8));
        raw(b, 8);
    }
    void str(std::string_view s) {
        u64(static_cast<uint64_t>(s.size()));
        if (!s.empty()) raw(s.data(), s.size());
    }
    void hash(const Hash256& h) { raw(h.bytes.data(), h.bytes.size()); }
};

struct Reader {
    std::string_view in;
    std::size_t pos = 0;

    bool u8(uint8_t& v) {
        if (in.size() - pos < 1) return false;
        v = static_cast<uint8_t>(in[pos++]);
        return true;
    }
    bool u32(uint32_t& v) {
        if (in.size() - pos < 4) return false;
        const auto* p = reinterpret_cast<const uint8_t*>(in.data() + pos);
        v = static_cast<uint32_t>(p[0]) |
            (static_cast<uint32_t>(p[1]) << 8) |
            (static_cast<uint32_t>(p[2]) << 16) |
            (static_cast<uint32_t>(p[3]) << 24);
        pos += 4;
        return true;
    }
    bool i32(int32_t& v) {
        uint32_t u = 0;
        if (!u32(u)) return false;
        v = static_cast<int32_t>(u);
        return true;
    }
    bool u64(uint64_t& v) {
        if (in.size() - pos < 8) return false;
        const auto* p = reinterpret_cast<const uint8_t*>(in.data() + pos);
        v = 0;
        for (int i = 0; i < 8; ++i) v |= static_cast<uint64_t>(p[i]) << (i * 8);
        pos += 8;
        return true;
    }
    bool str(std::string& s) {
        uint64_t len = 0;
        if (!u64(len)) return false;
        if (len > in.size() - pos) return false;
        s.assign(in.data() + pos, static_cast<std::size_t>(len));
        pos += static_cast<std::size_t>(len);
        return true;
    }
    bool hash(Hash256& h) {
        if (in.size() - pos < 32) return false;
        std::memcpy(h.bytes.data(), in.data() + pos, 32);
        pos += 32;
        return true;
    }
    bool done() const { return pos == in.size(); }
};

} // namespace

StoredDiagnostic storedDiagnosticFromDiag(const Diag& diag, const std::string& fallback_path,
                                          const std::string& tag) {
    StoredDiagnostic out;
    const bool is_error = diag.severity.has_value() &&
                          diag.severity.value() == DiagSeverity::Error;
    out.stream = is_error ? "stderr" : "stdout";
    out.path = diag.path_url.has_value() ? diag.path_url.value() : fallback_path;
    out.tag = tag;
    out.message = diag.message;
    if (diag.severity.has_value()) {
        out.severity = static_cast<int32_t>(diag.severity.value());
    }
    if (diag.code.has_value()) {
        out.has_code = true;
        out.code = diag.code.value();
    }
    out.start_line = diag.range.start.line;
    out.start_char = diag.range.start.character;
    out.end_line = diag.range.end.line;
    out.end_char = diag.range.end.character;
    if (diag.relatedInformation.has_value()) {
        for (const auto& rel : diag.relatedInformation.value()) {
            out.related.push_back({rel.message, rel.location.line, rel.location.character});
        }
    }
    return out;
}

Diag diagFromStoredDiagnostic(const StoredDiagnostic& stored) {
    Diag diag;
    diag.range.start = Position{stored.start_line, stored.start_char};
    diag.range.end = Position{stored.end_line, stored.end_char};
    if (stored.severity >= 0 && stored.severity <= 3) {
        diag.severity = static_cast<DiagSeverity>(stored.severity);
    } else {
        diag.severity = std::nullopt;
    }
    diag.path_url = stored.path;
    diag.message = stored.message;
    if (stored.has_code) diag.code = stored.code;
    if (!stored.related.empty()) {
        std::vector<DiagRelatedInfo> rel;
        rel.reserve(stored.related.size());
        for (const auto& r : stored.related) {
            DiagRelatedInfo info;
            info.location = Position{r.line, r.character};
            info.message = r.message;
            rel.push_back(std::move(info));
        }
        diag.relatedInformation = std::move(rel);
    }
    return diag;
}

std::string encodeDiagnosticsBlob(const std::vector<StoredDiagnostic>& diagnostics) {
    Writer w;
    w.raw("CHMDIAG1", 8);
    w.u32(static_cast<uint32_t>(diagnostics.size()));
    for (const auto& d : diagnostics) {
        w.str(d.stream);
        w.str(d.path);
        w.str(d.tag);
        w.str(d.message);
        w.i32(d.severity);
        w.u8(d.has_code ? 1 : 0);
        w.str(d.code);
        w.u32(d.start_line);
        w.u32(d.start_char);
        w.u32(d.end_line);
        w.u32(d.end_char);
        w.u32(static_cast<uint32_t>(d.related.size()));
        for (const auto& r : d.related) {
            w.str(r.message);
            w.u32(r.line);
            w.u32(r.character);
        }
    }
    return w.out;
}

bool decodeDiagnosticsBlob(std::string_view bytes, std::vector<StoredDiagnostic>& out) {
    out.clear();
    if (bytes.size() < 12 || bytes.substr(0, 8) != "CHMDIAG1") return false;
    Reader r{bytes, 8};
    uint32_t count = 0;
    if (!r.u32(count)) return false;
    if (count > 1000000u) return false;
    out.reserve(count);
    for (uint32_t i = 0; i < count; ++i) {
        StoredDiagnostic d;
        uint8_t has_code = 0;
        uint32_t related_count = 0;
        if (!r.str(d.stream) || !r.str(d.path) || !r.str(d.tag) ||
            !r.str(d.message) || !r.i32(d.severity) || !r.u8(has_code) ||
            !r.str(d.code) || !r.u32(d.start_line) || !r.u32(d.start_char) ||
            !r.u32(d.end_line) || !r.u32(d.end_char) ||
            !r.u32(related_count)) {
            return false;
        }
        if (related_count > 1000000u) return false;
        d.has_code = has_code != 0;
        d.related.reserve(related_count);
        for (uint32_t j = 0; j < related_count; ++j) {
            StoredDiagnostic::Related rel;
            if (!r.str(rel.message) || !r.u32(rel.line) || !r.u32(rel.character)) {
                return false;
            }
            d.related.push_back(std::move(rel));
        }
        out.push_back(std::move(d));
    }
    return r.done();
}

std::string encodeJobCheckPayload(const JobCheckResult& result) {
    Writer w;
    w.raw("CHMJOB01", 8);
    w.i32(result.exit_code);
    w.u32(result.diag_count);
    w.hash(result.diag_sha);
    w.hash(result.compiler_hash);
    w.hash(result.target_hash);
    w.hash(result.build_script_hash);
    w.u32(result.module_count);
    w.str(result.stdout_bytes);
    w.str(result.stderr_bytes);
    return w.out;
}

bool decodeJobCheckPayload(std::string_view bytes, JobCheckResult& out) {
    if (bytes.size() < 8 + 4 + 4 + 32 * 4 + 4 + 16) return false;
    if (bytes.substr(0, 8) != "CHMJOB01") return false;
    Reader r{bytes, 8};
    if (!r.i32(out.exit_code) || !r.u32(out.diag_count) ||
        !r.hash(out.diag_sha) || !r.hash(out.compiler_hash) ||
        !r.hash(out.target_hash) || !r.hash(out.build_script_hash) ||
        !r.u32(out.module_count) || !r.str(out.stdout_bytes) ||
        !r.str(out.stderr_bytes)) {
        return false;
    }
    return r.done();
}

std::string encodeModuleCheckPayload(const ModuleCheckRecord& record) {
    Writer w;
    w.raw("CHMMOD01", 8);
    w.hash(record.interface_hash);
    w.u8(record.can_materialize_decls ? 1 : 0);
    return w.out;
}

bool decodeModuleCheckPayload(std::string_view bytes, ModuleCheckRecord& out) {
    if (bytes.size() != 8 + 32 + 1) return false;
    if (bytes.substr(0, 8) != "CHMMOD01") return false;
    Reader r{bytes, 8};
    uint8_t flag = 0;
    if (!r.hash(out.interface_hash) || !r.u8(flag)) return false;
    if (flag > 1) return false;
    out.can_materialize_decls = flag != 0;
    return r.done();
}

std::string encodeCacheEntry(CacheEntryKind kind, const Hash256& key,
                             std::string_view payload) {
    Writer w;
    w.raw(kMagic, 8);
    w.u32(kCacheSchemaVersion);
    w.u8(static_cast<uint8_t>(kind));
    w.u8(0);
    w.u8(0);
    w.u8(0);
    w.hash(key);
    w.u64(static_cast<uint64_t>(payload.size()));
    const Hash256 payload_sha = Sha256::digest(payload);
    w.hash(payload_sha);
    w.raw(payload.data(), payload.size());
    return w.out;
}

bool decodeCacheEntry(std::string_view file_bytes, CacheEntryKind expected_kind,
                      const Hash256& expected_key, std::string& payload_out,
                      std::string& reason) {
    if (file_bytes.size() < kHeaderSize) {
        reason = "truncated header";
        return false;
    }
    if (std::memcmp(file_bytes.data(), kMagic, 8) != 0) {
        reason = "bad magic";
        return false;
    }
    Reader r{file_bytes, 8};
    uint32_t schema = 0;
    uint8_t kind = 0, r0 = 0, r1 = 0, r2 = 0;
    Hash256 key;
    uint64_t payload_len = 0;
    Hash256 payload_sha;
    if (!r.u32(schema) || !r.u8(kind) || !r.u8(r0) || !r.u8(r1) || !r.u8(r2) ||
        !r.hash(key) || !r.u64(payload_len) || !r.hash(payload_sha)) {
        reason = "malformed header";
        return false;
    }
    if (schema != kCacheSchemaVersion) {
        reason = "schema mismatch";
        return false;
    }
    if (kind != static_cast<uint8_t>(expected_kind)) {
        reason = "entry kind mismatch";
        return false;
    }
    if (r0 != 0 || r1 != 0 || r2 != 0) {
        reason = "reserved bytes non-zero";
        return false;
    }
    if (key != expected_key) {
        reason = "header key mismatch";
        return false;
    }
    if (payload_len > kMaxPayloadSize) {
        reason = "payload too large";
        return false;
    }
    if (file_bytes.size() - r.pos != payload_len) {
        reason = "payload length mismatch";
        return false;
    }
    const std::string_view payload = file_bytes.substr(r.pos, static_cast<std::size_t>(payload_len));
    if (Sha256::digest(payload) != payload_sha) {
        reason = "payload checksum mismatch";
        return false;
    }
    payload_out.assign(payload.data(), payload.size());
    reason.clear();
    return true;
}

} // namespace chem::cache
