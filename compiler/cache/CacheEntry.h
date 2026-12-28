// Copyright (c) Chemical Language Foundation 2026.

#pragma once

#include "ContentHash.h"
#include "core/diag/Diagnostic.h"

#include <cstdint>
#include <string>
#include <string_view>
#include <vector>

namespace chem::cache {

inline constexpr uint32_t kCacheSchemaVersion = 1;

enum class CacheEntryKind : uint8_t {
    JobCheck = 1,
    ModuleCheck = 2,
    DiagBlob = 3,
};

/**
 * Structured, serializable diagnostic record. No AST pointers or source
 * offsets: locations are line/character pairs and paths are strings, so an
 * entry can be replayed in another process/root without touching allocators.
 */
struct StoredDiagnostic {
    std::string stream;  // "stdout" | "stderr"
    std::string path;
    std::string tag;
    std::string message;
    int32_t severity = -1;  // DiagSeverity value, -1 if absent
    bool has_code = false;
    std::string code;
    uint32_t start_line = 0;
    uint32_t start_char = 0;
    uint32_t end_line = 0;
    uint32_t end_char = 0;
    struct Related {
        std::string message;
        uint32_t line = 0;
        uint32_t character = 0;
    };
    std::vector<Related> related;
};

StoredDiagnostic storedDiagnosticFromDiag(const Diag& diag, const std::string& fallback_path,
                                          const std::string& tag);
Diag diagFromStoredDiagnostic(const StoredDiagnostic& stored);

/** Canonical binary encoding of structured diagnostics (deterministic order). */
std::string encodeDiagnosticsBlob(const std::vector<StoredDiagnostic>& diagnostics);
bool decodeDiagnosticsBlob(std::string_view bytes, std::vector<StoredDiagnostic>& out);

/** Whole-job --check result stored under the content-addressed job key. */
struct JobCheckResult {
    int32_t exit_code = 0;
    uint32_t diag_count = 0;
    Hash256 diag_sha{};
    std::string stdout_bytes;
    std::string stderr_bytes;
    // non-semantic debug metadata (also checksum-protected by payload hash)
    Hash256 compiler_hash{};
    Hash256 target_hash{};
    Hash256 build_script_hash{};
    uint32_t module_count = 0;
};

std::string encodeJobCheckPayload(const JobCheckResult& result);
bool decodeJobCheckPayload(std::string_view bytes, JobCheckResult& out);

/** Per-module zero-diagnostic check result (M1b). */
struct ModuleCheckRecord {
    Hash256 interface_hash{};
    bool can_materialize_decls = false;
};

std::string encodeModuleCheckPayload(const ModuleCheckRecord& record);
bool decodeModuleCheckPayload(std::string_view bytes, ModuleCheckRecord& out);

/**
 * Entry file format (little-endian, versioned):
 *   magic[8] = "CHMCINCR"
 *   u32 schema_version
 *   u8  entry_kind
 *   u8  reserved[3] = 0
 *   bytes key[32]
 *   u64 payload_len
 *   bytes payload_sha256[32]
 *   bytes payload[payload_len]
 */
std::string encodeCacheEntry(CacheEntryKind kind, const Hash256& key,
                             std::string_view payload);
bool decodeCacheEntry(std::string_view file_bytes, CacheEntryKind expected_kind,
                      const Hash256& expected_key, std::string& payload_out,
                      std::string& reason);

} // namespace chem::cache
