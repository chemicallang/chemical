// Copyright (c) Chemical Language Foundation 2026.

#include "CanonicalSource.h"

#include <algorithm>

namespace chem::cache {

namespace {

inline bool isIdentStart(unsigned char c) {
    if (c >= 0x80) return true;
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_';
}

inline bool isIdentPart(unsigned char c) {
    if (c >= 0x80) return true;
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
           (c >= '0' && c <= '9') || c == '_';
}

inline bool isAsciiDigit(unsigned char c) {
    return c >= '0' && c <= '9';
}

// Longest-match punctuator length. The old implementation compared every
// punctuation token against a 30-entry string table; this switch on the first
// byte avoids that per-token scan while preserving the exact operator set:
// >>>= <<= >>= ... === !== :: -> => == != <= >= && || ++ -- << >> ** += -= *=
// /= %= &= |= ^= .. ?? ?.
inline std::size_t matchPunctLength(std::string_view src, std::size_t i) {
    const char c = src[i];
    const char n = i + 1 < src.size() ? src[i + 1] : '\0';
    const char n2 = i + 2 < src.size() ? src[i + 2] : '\0';
    const char n3 = i + 3 < src.size() ? src[i + 3] : '\0';
    switch (c) {
        case '>':
            if (n == '>' && n2 == '>' && n3 == '=') return 4;
            if (n == '>' && n2 == '=') return 3;
            if (n == '>' || n == '=') return 2;
            return 1;
        case '<':
            if (n == '<' && n2 == '=') return 3;
            if (n == '<' || n == '=') return 2;
            return 1;
        case '=':
            if (n == '=' && n2 == '=') return 3;
            if (n == '=' || n == '>') return 2;
            return 1;
        case '!':
            if (n == '=' && n2 == '=') return 3;
            if (n == '=') return 2;
            return 1;
        case '.':
            if (n == '.' && n2 == '.') return 3;
            if (n == '.') return 2;
            return 1;
        case ':':
            return n == ':' ? 2 : 1;
        case '-':
            if (n == '>' || n == '-' || n == '=') return 2;
            return 1;
        case '&':
            return (n == '&' || n == '=') ? 2 : 1;
        case '|':
            return (n == '|' || n == '=') ? 2 : 1;
        case '+':
            return (n == '+' || n == '=') ? 2 : 1;
        case '*':
            return (n == '*' || n == '=') ? 2 : 1;
        case '/':
            return n == '=' ? 2 : 1;
        case '%':
            return n == '=' ? 2 : 1;
        case '^':
            return n == '=' ? 2 : 1;
        case '?':
            return (n == '?' || n == '.') ? 2 : 1;
        default:
            return 1;
    }
}

constexpr uint8_t kTokWord = 1;
constexpr uint8_t kTokNumber = 2;
constexpr uint8_t kTokString = 3;
constexpr uint8_t kTokMultilineString = 4;
constexpr uint8_t kTokBacktick = 5;
constexpr uint8_t kTokChar = 6;
constexpr uint8_t kTokPunct = 7;

struct CanonicalTokenRecord {
    uint8_t tag = 0;
    uint32_t offset = 0;
    uint32_t length = 0;
};

struct CanonicalLexer {
    std::string_view src;
    std::string encoded; // canonical token stream, hashed once at the end
    std::size_t i = 0;
    bool has_compile_time_tokens = false;
    bool collect_records = false;
    bool build_encoded = true;
    std::vector<CanonicalTokenRecord> records;

    explicit CanonicalLexer(std::string_view s) : src(s) {
        if (src.size() >= 3 &&
            static_cast<unsigned char>(src[0]) == 0xEF &&
            static_cast<unsigned char>(src[1]) == 0xBB &&
            static_cast<unsigned char>(src[2]) == 0xBF) {
            i = 3;
        }
    }

    void emit(uint8_t tag, std::string_view text) {
        if (tag == kTokWord) {
            if (text == "comptime" || text == "@comptime" || text == "@expand" ||
                (!text.empty() && text[0] == '#')) {
                has_compile_time_tokens = true;
            }
        } else if (tag == kTokBacktick) {
            has_compile_time_tokens = true;
        }
        if (collect_records) {
            records.push_back({tag,
                               static_cast<uint32_t>(text.data() - src.data()),
                               static_cast<uint32_t>(text.size())});
        }
        if (!build_encoded) return;
        encoded.push_back(static_cast<char>(tag));
        const uint64_t len = static_cast<uint64_t>(text.size());
        for (int b = 0; b < 8; ++b) {
            encoded.push_back(static_cast<char>((len >> (b * 8)) & 0xFF));
        }
        encoded.append(text.data(), text.size());
    }

    bool scanString(char quote, bool multiline) {
        const std::size_t start = i;
        if (multiline) {
            i += 3;
        } else {
            i += 1;
        }
        while (i < src.size()) {
            const char c = src[i];
            if (c == '\\') {
                i += 2;
                if (i > src.size()) return false;
                continue;
            }
            if (multiline) {
                if (i + 2 < src.size() && src[i] == '"' && src[i + 1] == '"' && src[i + 2] == '"') {
                    i += 3;
                    emit(kTokMultilineString, src.substr(start, i - start));
                    return true;
                }
                i++;
            } else {
                if (c == quote) {
                    i++;
                    emit(kTokString, src.substr(start, i - start));
                    return true;
                }
                if (c == '\n' || c == '\r') {
                    return false;
                }
                i++;
            }
        }
        return false;
    }

    bool scanBacktick() {
        const std::size_t start = i;
        i += 1;
        while (i < src.size()) {
            const char c = src[i];
            if (c == '\\') {
                i += 2;
                if (i > src.size()) return false;
                continue;
            }
            if (c == '`') {
                i++;
                emit(kTokBacktick, src.substr(start, i - start));
                return true;
            }
            i++;
        }
        return false;
    }

    bool scanCharOrLifetime() {
        const std::size_t start = i;
        // 'x' or '\xNN' style character literal
        if (i + 2 < src.size() && src[i + 1] == '\\') {
            i += 2;
            // consume escape body until closing quote
            while (i < src.size() && src[i] != '\'' && src[i] != '\n') {
                i++;
            }
            if (i >= src.size() || src[i] != '\'') return false;
            i++;
            emit(kTokChar, src.substr(start, i - start));
            return true;
        }
        if (i + 2 < src.size() && src[i + 1] != '\'' && src[i + 2] == '\'') {
            i += 3;
            emit(kTokChar, src.substr(start, i - start));
            return true;
        }
        // lifetime: 'ident
        i += 1;
        if (i < src.size() && isIdentStart(static_cast<unsigned char>(src[i]))) {
            i += 1;
            while (i < src.size() && isIdentPart(static_cast<unsigned char>(src[i]))) {
                i += 1;
            }
        }
        emit(kTokWord, src.substr(start, i - start));
        return true;
    }

    bool scan() {
        while (i < src.size()) {
            const unsigned char c = static_cast<unsigned char>(src[i]);

            // whitespace
            if (c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f' || c == '\v') {
                i++;
                continue;
            }

            // comments
            if (c == '/' && i + 1 < src.size() && src[i + 1] == '/') {
                i += 2;
                while (i < src.size() && src[i] != '\n' && src[i] != '\r') i++;
                continue;
            }
            if (c == '/' && i + 1 < src.size() && src[i + 1] == '*') {
                i += 2;
                bool closed = false;
                while (i + 1 < src.size()) {
                    if (src[i] == '*' && src[i + 1] == '/') {
                        i += 2;
                        closed = true;
                        break;
                    }
                    i++;
                }
                if (!closed) return false;
                continue;
            }

            // strings / literals
            if (c == '"') {
                if (i + 2 < src.size() && src[i + 1] == '"' && src[i + 2] == '"') {
                    if (!scanString('"', true)) return false;
                } else {
                    if (!scanString('"', false)) return false;
                }
                continue;
            }
            if (c == '`') {
                if (!scanBacktick()) return false;
                continue;
            }
            if (c == '\'') {
                if (!scanCharOrLifetime()) return false;
                continue;
            }

            // identifiers / keywords / @annotations / #macros
            if (isIdentStart(c)) {
                const std::size_t start = i;
                i++;
                while (i < src.size() && isIdentPart(static_cast<unsigned char>(src[i]))) i++;
                emit(kTokWord, src.substr(start, i - start));
                continue;
            }
            if (c == '@' || c == '#') {
                const std::size_t start = i;
                i++;
                if (i < src.size() && isIdentStart(static_cast<unsigned char>(src[i]))) {
                    i++;
                    while (i < src.size() && isIdentPart(static_cast<unsigned char>(src[i]))) i++;
                }
                emit(kTokWord, src.substr(start, i - start));
                continue;
            }

            // numbers (keep exact spelling; includes decimals/exponents/type suffix)
            if (isAsciiDigit(c)) {
                const std::size_t start = i;
                i++;
                while (i < src.size()) {
                    const unsigned char n = static_cast<unsigned char>(src[i]);
                    if (std::isalnum(n) || n == '_' || n == '.' || n == '\'') {
                        i++;
                    } else if ((n == '+' || n == '-') && i > start &&
                               (src[i - 1] == 'e' || src[i - 1] == 'E' ||
                                src[i - 1] == 'p' || src[i - 1] == 'P')) {
                        i++;
                    } else {
                        break;
                    }
                }
                emit(kTokNumber, src.substr(start, i - start));
                continue;
            }

            // punctuators: longest known multi-char operator, else one char
            const std::size_t punct_len = matchPunctLength(src, i);
            emit(kTokPunct, src.substr(i, punct_len));
            i += punct_len;
        }
        return true;
    }
};

std::vector<uint32_t> lineStartsForSource(std::string_view src) {
    std::vector<uint32_t> line_starts;
    line_starts.reserve(256);
    std::size_t bom = 0;
    if (src.size() >= 3 &&
        static_cast<unsigned char>(src[0]) == 0xEF &&
        static_cast<unsigned char>(src[1]) == 0xBB &&
        static_cast<unsigned char>(src[2]) == 0xBF) {
        bom = 3;
    }
    line_starts.push_back(static_cast<uint32_t>(bom));
    for (std::size_t i = bom; i < src.size(); ++i) {
        const unsigned char c = static_cast<unsigned char>(src[i]);
        const bool newline = c == '\n' || c == '\f' ||
                (c == '\r' && (i + 1 >= src.size() ||
                                static_cast<unsigned char>(src[i + 1]) != '\n'));
        if (newline) line_starts.push_back(static_cast<uint32_t>(i + 1));
    }
    return line_starts;
}

} // namespace

CanonicalSourceResult canonicalHashBytes(std::string_view source) {
    CanonicalSourceResult result;
    CanonicalLexer lexer(source);
    lexer.encoded.reserve(source.size());
    if (!lexer.scan()) {
        result.canonical_ok = false;
        return result;
    }
    result.canonical_hash = Hash256::of("tokens-v1", lexer.encoded);
    result.canonical_ok = true;
    result.has_compile_time_tokens = lexer.has_compile_time_tokens;
    return result;
}

CanonicalSourceResult canonicalHashWithElidedBodies(
        std::string_view source,
        const std::vector<CanonicalBodySpan>& body_spans) {
    CanonicalSourceResult result;
    CanonicalLexer lexer(source);
    lexer.collect_records = true;
    lexer.build_encoded = false;
    if (!lexer.scan()) {
        result.canonical_ok = false;
        return result;
    }
    const auto line_starts = lineStartsForSource(source);
    const std::size_t n = lexer.records.size();
    std::vector<uint8_t> covered(n, 0);
    std::vector<uint8_t> marker(n, 0);
    for (const auto& span : body_spans) {
        if (span.line >= line_starts.size()) {
            result.canonical_ok = false;
            return result;
        }
        const uint64_t span_offset =
                static_cast<uint64_t>(line_starts[span.line]) + span.character;
        if (span_offset > source.size()) {
            result.canonical_ok = false;
            return result;
        }
        const uint32_t target = static_cast<uint32_t>(span_offset);
        const auto it = std::lower_bound(
                lexer.records.begin(), lexer.records.end(), target,
                [](const CanonicalTokenRecord& rec, uint32_t off) {
                    return rec.offset < off;
                });
        if (it == lexer.records.end() || it->offset != target) {
            result.canonical_ok = false;
            return result;
        }
        const std::size_t open =
                static_cast<std::size_t>(it - lexer.records.begin());
        if (it->tag != kTokPunct || it->length != 1 ||
            source[it->offset] != '{') {
            result.canonical_ok = false;
            return result;
        }
        int depth = 0;
        std::size_t close = n;
        for (std::size_t i = open; i < n; ++i) {
            const auto& rec = lexer.records[i];
            if (rec.tag != kTokPunct || rec.length != 1) continue;
            const char ch = source[rec.offset];
            if (ch == '{') {
                depth++;
            } else if (ch == '}') {
                depth--;
                if (depth == 0) {
                    close = i;
                    break;
                }
                if (depth < 0) {
                    result.canonical_ok = false;
                    return result;
                }
            }
        }
        if (close == n) {
            result.canonical_ok = false;
            return result;
        }
        for (std::size_t j = open; j <= close; ++j) {
            if (covered[j]) {
                result.canonical_ok = false;
                return result;
            }
            covered[j] = 1;
        }
        marker[open] = 1;
    }
    std::string encoded;
    encoded.reserve(source.size());
    for (std::size_t i = 0; i < n; ++i) {
        if (covered[i]) {
            if (marker[i]) {
                encoded.push_back(static_cast<char>(0xF2));
                encoded.append(8, '\0');
            }
            continue;
        }
        const auto& rec = lexer.records[i];
        encoded.push_back(static_cast<char>(rec.tag));
        const uint64_t len = rec.length;
        for (int b = 0; b < 8; ++b) {
            encoded.push_back(static_cast<char>((len >> (b * 8)) & 0xFF));
        }
        encoded.append(source.data() + rec.offset, rec.length);
    }
    result.canonical_hash = Hash256::of("tokens-elided-v1", encoded);
    result.canonical_ok = true;
    result.has_compile_time_tokens = lexer.has_compile_time_tokens;
    return result;
}

SourceHashes hashSourceFile(const std::string& path) {
    SourceHashes out;
    std::string bytes;
    if (!readFileBytes(path, bytes)) return out;

    out.raw_hash = Sha256::digest(bytes);
    const auto canonical = canonicalHashBytes(bytes);
    out.canonical_ok = canonical.canonical_ok;
    out.canonical_hash = canonical.canonical_hash;
    out.has_compile_time_tokens = canonical.has_compile_time_tokens;
    out.ok = true;
    return out;
}

} // namespace chem::cache
