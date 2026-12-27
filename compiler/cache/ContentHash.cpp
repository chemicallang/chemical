// Copyright (c) Chemical Language Foundation 2026.

#include "ContentHash.h"

#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <system_error>
#include <vector>

namespace chem::cache {

namespace {

inline uint32_t rotr(uint32_t x, uint32_t n) {
    return (x >> n) | (x << (32 - n));
}

inline uint32_t load_be32(const uint8_t* p) {
    return (static_cast<uint32_t>(p[0]) << 24) |
           (static_cast<uint32_t>(p[1]) << 16) |
           (static_cast<uint32_t>(p[2]) << 8) |
           static_cast<uint32_t>(p[3]);
}

inline void store_be32(uint8_t* p, uint32_t v) {
    p[0] = static_cast<uint8_t>(v >> 24);
    p[1] = static_cast<uint8_t>(v >> 16);
    p[2] = static_cast<uint8_t>(v >> 8);
    p[3] = static_cast<uint8_t>(v);
}

constexpr uint32_t kRoundConstants[64] = {
        0x428a2f98u, 0x71374491u, 0xb5c0fbcfu, 0xe9b5dba5u,
        0x3956c25bu, 0x59f111f1u, 0x923f82a4u, 0xab1c5ed5u,
        0xd807aa98u, 0x12835b01u, 0x243185beu, 0x550c7dc3u,
        0x72be5d74u, 0x80deb1feu, 0x9bdc06a7u, 0xc19bf174u,
        0xe49b69c1u, 0xefbe4786u, 0x0fc19dc6u, 0x240ca1ccu,
        0x2de92c6fu, 0x4a7484aau, 0x5cb0a9dcu, 0x76f988dau,
        0x983e5152u, 0xa831c66du, 0xb00327c8u, 0xbf597fc7u,
        0xc6e00bf3u, 0xd5a79147u, 0x06ca6351u, 0x14292967u,
        0x27b70a85u, 0x2e1b2138u, 0x4d2c6dfcu, 0x53380d13u,
        0x650a7354u, 0x766a0abbu, 0x81c2c92eu, 0x92722c85u,
        0xa2bfe8a1u, 0xa81a664bu, 0xc24b8b70u, 0xc76c51a3u,
        0xd192e819u, 0xd6990624u, 0xf40e3585u, 0x106aa070u,
        0x19a4c116u, 0x1e376c08u, 0x2748774cu, 0x34b0bcb5u,
        0x391c0cb3u, 0x4ed8aa4au, 0x5b9cca4fu, 0x682e6ff3u,
        0x748f82eeu, 0x78a5636fu, 0x84c87814u, 0x8cc70208u,
        0x90befffau, 0xa4506cebu, 0xbef9a3f7u, 0xc67178f2u,
};

} // namespace

Sha256::Sha256() {
    state_[0] = 0x6a09e667u;
    state_[1] = 0xbb67ae85u;
    state_[2] = 0x3c6ef372u;
    state_[3] = 0xa54ff53au;
    state_[4] = 0x510e527fu;
    state_[5] = 0x9b05688cu;
    state_[6] = 0x1f83d9abu;
    state_[7] = 0x5be0cd19u;
}

void Sha256::transform(const uint8_t block[64]) {
    uint32_t w[64];
    for (int i = 0; i < 16; ++i) {
        w[i] = load_be32(block + i * 4);
    }
    for (int i = 16; i < 64; ++i) {
        const uint32_t s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
        const uint32_t s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
        w[i] = w[i - 16] + s0 + w[i - 7] + s1;
    }

    uint32_t a = state_[0];
    uint32_t b = state_[1];
    uint32_t c = state_[2];
    uint32_t d = state_[3];
    uint32_t e = state_[4];
    uint32_t f = state_[5];
    uint32_t g = state_[6];
    uint32_t h = state_[7];

    for (int i = 0; i < 64; ++i) {
        const uint32_t S1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
        const uint32_t ch = (e & f) ^ (~e & g);
        const uint32_t temp1 = h + S1 + ch + kRoundConstants[i] + w[i];
        const uint32_t S0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
        const uint32_t maj = (a & b) ^ (a & c) ^ (b & c);
        const uint32_t temp2 = S0 + maj;

        h = g;
        g = f;
        f = e;
        e = d + temp1;
        d = c;
        c = b;
        b = a;
        a = temp1 + temp2;
    }

    state_[0] += a;
    state_[1] += b;
    state_[2] += c;
    state_[3] += d;
    state_[4] += e;
    state_[5] += f;
    state_[6] += g;
    state_[7] += h;
}

void Sha256::update(const void* data, std::size_t size) {
    const uint8_t* p = static_cast<const uint8_t*>(data);
    bit_len_ += static_cast<uint64_t>(size) * 8u;

    if (buffer_len_ != 0) {
        const std::size_t need = 64 - buffer_len_;
        const std::size_t take = size < need ? size : need;
        std::memcpy(buffer_ + buffer_len_, p, take);
        buffer_len_ += take;
        p += take;
        size -= take;
        if (buffer_len_ == 64) {
            transform(buffer_);
            buffer_len_ = 0;
        }
    }

    while (size >= 64) {
        transform(p);
        p += 64;
        size -= 64;
    }

    if (size != 0) {
        std::memcpy(buffer_, p, size);
        buffer_len_ = size;
    }
}

Hash256 Sha256::finish() {
    uint8_t pad[128];
    std::size_t pad_len = 0;
    pad[pad_len++] = 0x80;
    const std::size_t rem = buffer_len_;
    while ((rem + pad_len) % 64 != 56) {
        pad[pad_len++] = 0;
    }
    uint8_t len_be[8];
    for (int i = 0; i < 8; ++i) {
        len_be[7 - i] = static_cast<uint8_t>(bit_len_ >> (i * 8));
    }
    std::memcpy(pad + pad_len, len_be, 8);
    pad_len += 8;

    // update() would mutate bit_len_; write blocks directly.
    std::size_t off = 0;
    if (buffer_len_ != 0) {
        const std::size_t take = 64 - rem;
        std::memcpy(buffer_ + rem, pad, take);
        transform(buffer_);
        off = take;
    }
    while (off < pad_len) {
        transform(pad + off);
        off += 64;
    }

    Hash256 out;
    for (int i = 0; i < 8; ++i) {
        store_be32(out.bytes.data() + i * 4, state_[i]);
    }
    return out;
}

Hash256 Sha256::digest(std::string_view data) {
    Sha256 sha;
    sha.update(data.data(), data.size());
    return sha.finish();
}

Hash256 Hash256::of(std::string_view domain, std::string_view data) {
    Hasher h(domain);
    h.bytes(data);
    return h.finish();
}

std::string Hash256::hex() const {
    static const char* digits = "0123456789abcdef";
    std::string out;
    out.resize(64);
    for (int i = 0; i < 32; ++i) {
        out[i * 2] = digits[bytes[i] >> 4];
        out[i * 2 + 1] = digits[bytes[i] & 15];
    }
    return out;
}

std::string sha256Hex(std::string_view data) {
    return Sha256::digest(data).hex();
}

Hasher::Hasher(std::string_view domain) {
    // Domain separation: domain is length-prefixed and hashed first.
    u64(static_cast<uint64_t>(domain.size()));
    sha_.update(domain.data(), domain.size());
    // canonical schema tag
    u64(1);
}

void Hasher::u8(uint8_t v) {
    sha_.update(&v, 1);
}

void Hasher::u32(uint32_t v) {
    uint8_t b[4] = {
            static_cast<uint8_t>(v),
            static_cast<uint8_t>(v >> 8),
            static_cast<uint8_t>(v >> 16),
            static_cast<uint8_t>(v >> 24),
    };
    sha_.update(b, 4);
}

void Hasher::u64(uint64_t v) {
    uint8_t b[8];
    for (int i = 0; i < 8; ++i) {
        b[i] = static_cast<uint8_t>(v >> (i * 8));
    }
    sha_.update(b, 8);
}

void Hasher::str(std::string_view s) {
    u64(static_cast<uint64_t>(s.size()));
    if (!s.empty()) {
        sha_.update(s.data(), s.size());
    }
}

void Hasher::hash(const Hash256& h) {
    sha_.update(h.bytes.data(), h.bytes.size());
}

Hash256 Hasher::finish() {
    return sha_.finish();
}

Hash256 hashFile(const std::string& path, bool* ok) {
    std::ifstream in(path, std::ios::binary);
    if (!in.is_open()) {
        if (ok) *ok = false;
        return Hash256::zero();
    }
    Sha256 sha;
    char buffer[64 * 1024];
    while (in) {
        in.read(buffer, sizeof(buffer));
        const std::streamsize got = in.gcount();
        if (got > 0) {
            sha.update(buffer, static_cast<std::size_t>(got));
        }
    }
    if (in.bad()) {
        if (ok) *ok = false;
        return Hash256::zero();
    }
    if (ok) *ok = true;
    return sha.finish();
}

bool readFileBytes(const std::string& path, std::string& out) {
    std::ifstream in(path, std::ios::binary);
    if (!in.is_open()) return false;
    in.seekg(0, std::ios::end);
    const std::streamoff end = in.tellg();
    if (end < 0) {
        // Non-seekable fallback: stream it.
        out.assign(std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>());
        return !in.bad();
    }
    in.seekg(0, std::ios::beg);
    out.resize(static_cast<std::size_t>(end));
    if (!out.empty()) {
        in.read(out.data(), static_cast<std::streamsize>(out.size()));
        if (in.gcount() != static_cast<std::streamsize>(out.size())) {
            out.clear();
            return false;
        }
    }
    return true;
}

bool atomicWriteFile(const std::string& path, std::string_view data) {
    static std::atomic<uint64_t> counter{0};
    std::error_code ec;
    const std::filesystem::path target(path);
    if (target.has_parent_path()) {
        std::filesystem::create_directories(target.parent_path(), ec);
        if (ec) return false;
    }
    const uint64_t id = counter.fetch_add(1, std::memory_order_relaxed);
    const std::string tmp = path + ".tmp." + std::to_string(static_cast<long long>(nowNs())) +
                            "." + std::to_string(id);
    {
        std::ofstream out(tmp, std::ios::binary | std::ios::trunc);
        if (!out.is_open()) return false;
        if (!data.empty()) {
            out.write(data.data(), static_cast<std::streamsize>(data.size()));
        }
        out.flush();
        if (!out.good()) {
            out.close();
            std::filesystem::remove(tmp, ec);
            return false;
        }
    }
    std::filesystem::rename(tmp, target, ec);
    if (ec) {
        std::filesystem::remove(tmp, ec);
        return false;
    }
    return true;
}

uint64_t nowNs() {
    using namespace std::chrono;
    return static_cast<uint64_t>(
            duration_cast<nanoseconds>(system_clock::now().time_since_epoch()).count());
}

} // namespace chem::cache
