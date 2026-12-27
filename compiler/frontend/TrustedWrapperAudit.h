// Copyright (c) Chemical Language Foundation 2026.

#pragma once

#include <string_view>

/**
 * A1.27 committed audit allowlist for `@trusted_wrapper`.
 *
 * The annotation is fail-closed: a declaration is accepted only when its
 * module name, source path suffix and qualified function name match an entry
 * below. The list is compiled into the binary; there is no environment
 * variable, config file, CLI switch or generated fallback.
 *
 * The allowlist is an audit-of-record gate, not a sandbox against source that
 * already has unsafe access. Unsafe/raw-pointer rules and the raw-surface gate
 * remain the actual safety boundaries and are never changed by the marker.
 */
struct TrustedWrapperAuditEntry {
    std::string_view module;
    std::string_view path_suffix;
    std::string_view qualified_name;
};

inline constexpr TrustedWrapperAuditEntry kTrustedWrapperAudit[] = {
    // Audited std wrappers (A1.27).
    {"std", "lang/libs/std/src/borrow_bridge.ch", "std::with_borrowed_mut"},
    {"std", "lang/libs/std/src/borrow_bridge.ch", "std::raw_invoke_mut"},

    // TEST-ONLY negative fixtures. These tiny modules live under
    // lang/tests/negative_fixtures and are only compiled by the negative test
    // suite (from a checked-in path, outside the negative_tests module source
    // tree) to exercise the parser/body diagnostics that require a listed
    // wrapper. They are never linked into std or applications.
    {"tw_fixture_escape",
     "lang/tests/negative_fixtures/trusted_wrapper_escape/src/test.ch",
     "escape_wrapper"},
    {"tw_fixture_store",
     "lang/tests/negative_fixtures/trusted_wrapper_store/src/test.ch",
     "store_wrapper"},
    {"tw_fixture_cast",
     "lang/tests/negative_fixtures/trusted_wrapper_cast/src/test.ch",
     "cast_wrapper"},
    {"tw_fixture_untrusted_call",
     "lang/tests/negative_fixtures/trusted_wrapper_untrusted_call/src/test.ch",
     "forward_bad"},
    {"tw_fixture_public_raw",
     "lang/tests/negative_fixtures/trusted_wrapper_public_raw/src/test.ch",
     "public_raw_wrapper"},
    {"tw_fixture_bodyless",
     "lang/tests/negative_fixtures/trusted_wrapper_bodyless/src/test.ch",
     "bodyless_wrapper"},
    {"tw_fixture_unsafe",
     "lang/tests/negative_fixtures/trusted_wrapper_unsafe/src/test.ch",
     "unsafe_wrapper"},
};

inline bool trusted_wrapper_path_suffix_matches(std::string_view file_path,
                                                std::string_view suffix) {
    if (file_path.empty() || suffix.empty()) return false;
    // Normalize both views into small local strings so Windows separators and
    // exact component boundaries are handled identically.
    std::string normalized_path(file_path);
    std::string normalized_suffix(suffix);
    for (char& c : normalized_path) {
        if (c == '\\') c = '/';
    }
    for (char& c : normalized_suffix) {
        if (c == '\\') c = '/';
    }
    if (normalized_suffix.size() > normalized_path.size()) return false;
    const size_t offset = normalized_path.size() - normalized_suffix.size();
    if (normalized_path.compare(offset, normalized_suffix.size(),
                                normalized_suffix) != 0) {
        return false;
    }
    if (offset == 0) return true;
    const char before = normalized_path[offset - 1];
    return before == '/';
}

inline bool is_trusted_wrapper_listed(std::string_view module,
                                      std::string_view file_path,
                                      std::string_view qualified_name) {
    if (module.empty() || file_path.empty() || qualified_name.empty()) {
        return false;
    }
    for (const auto& entry : kTrustedWrapperAudit) {
        if (entry.module != module) continue;
        if (entry.qualified_name != qualified_name) continue;
        if (!trusted_wrapper_path_suffix_matches(file_path, entry.path_suffix)) {
            continue;
        }
        return true;
    }
    return false;
}
