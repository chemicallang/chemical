// Copyright (c) Chemical Language Foundation 2026.

#pragma once

#include <array>
#include <cstddef>
#include <cstdint>
#include <string>
#include <string_view>

namespace chem::cache {

/**
 * 256-bit content digest used for every persistent incremental-cache key and
 * checksum (A1.15). Deliberately not std::hash / 64-bit FNV: cache reuse must
 * be collision-safe.
 */
struct Hash256 {
    std::array<uint8_t, 32> bytes{};

    static Hash256 zero() noexcept { return Hash256{}; }

    static Hash256 of(std::string_view domain, std::string_view data);

    std::string hex() const;

    bool operator==(const Hash256& other) const noexcept = default;
    bool operator!=(const Hash256& other) const noexcept = default;
    bool operator<(const Hash256& other) const noexcept { return bytes < other.bytes; }

    bool isZero() const noexcept {
        for (auto b : bytes) {
            if (b != 0) return false;
        }
        return true;
    }
};

/**
 * Portable SHA-256 (FIPS 180-4), dependency-free.
 */
class Sha256 {
public:
    Sha256();

    void update(const void* data, std::size_t size);
    void update(std::string_view data) { update(data.data(), data.size()); }

    Hash256 finish();

    static Hash256 digest(std::string_view data);

private:
    void transform(const uint8_t block[64]);

    uint32_t state_[8];
    uint64_t bit_len_ = 0;
    uint8_t buffer_[64];
    std::size_t buffer_len_ = 0;
};

/**
 * Domain-separated, length-prefixed canonical encoder. Every scalar is
 * little-endian fixed width; every byte string is prefixed by its u64 length.
 * Collections must be sorted by the caller before feeding into the hasher.
 */
class Hasher {
public:
    explicit Hasher(std::string_view domain);

    void u8(uint8_t v);
    void u32(uint32_t v);
    void u64(uint64_t v);
    void i32(int32_t v) { u32(static_cast<uint32_t>(v)); }
    void flag(bool v) { u8(v ? 1 : 0); }
    void str(std::string_view s);  // u64 length + bytes
    void bytes(std::string_view s) { str(s); }
    void hash(const Hash256& h);

    Hash256 finish();

private:
    Sha256 sha_;
};

/** Hex SHA-256 of raw bytes. */
std::string sha256Hex(std::string_view data);

/** Hash a file by streaming its bytes. Returns zero hash and sets ok=false on failure. */
Hash256 hashFile(const std::string& path, bool* ok = nullptr);

/** Read an entire file into out (binary). Returns false on failure. */
bool readFileBytes(const std::string& path, std::string& out);

/** Atomic file write: temp file in the same directory, flush, rename. */
bool atomicWriteFile(const std::string& path, std::string_view data);

/** Current wall clock in nanoseconds (for racy-clean stat memo only; never hashed). */
uint64_t nowNs();

} // namespace chem::cache
