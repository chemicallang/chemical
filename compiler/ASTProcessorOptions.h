// Copyright (c) Chemical Language Foundation 2025.

#pragma once

#include <string>

/**
 * processor options, anything that processes the AST
 * for compilation can use these options
 */
class ASTProcessorOptions {
public:

    /**
     * benchmark the entire compilation process
     */
    bool benchmark = false;

    /**
     * benchmark the compilation process of each file
     */
    bool benchmark_files = false;

    /**
     * benchmark the compilation process of each module
     */
    bool benchmark_modules = false;

    /**
     * verbose
     */
    bool verbose = false;

    /**
     * pass verbose to link
     */
    bool verbose_link = false;

    /**
     * allows to ignore errors during compilation
     */
    bool ignore_errors = false;

    /**
     * A1.23 strict migration mode (`--deny-legacy-lifetimes`): reject written
     * legacy lifetime syntax in the parser while keeping `'static`, origin
     * inference and `@from(...)` accepted. Off by default.
     */
    bool deny_legacy_lifetimes = false;

    /**
     * this is turned on when user supplies '-g' in the command line
     * so we should put debug info
     */
    bool debug_info = false;

    /**
     * Enable checked signed arithmetic (add/sub/mul/unary neg). Off by default
     * so release builds keep two's-complement wrapping. Set by
     * `--overflow-checks` or the opt-in `--checked-release` profile (which also
     * selects release_fast optimization). Per-function `@overflow(wrap)` /
     * `@overflow(trap)` annotations override only that function's body.
     */
    bool overflow_checks = false;

    /**
     * A1.4 check-elision reports (stderr, off by default).
     * `--check-report`: one line per emitted runtime check + summary totals.
     * `--bce-report`: one line per eliminated proof with range/difference
     * evidence + summary totals. Requesting either disables compilation cache
     * reuse so the report always reflects this compilation.
     */
    bool bce_report = false;
    bool check_report = false;

    /**
     * emit the translated c
     */
    bool emit_c = false;

    /**
     * stops if finds errors in a single file, printing less errors to console
     */
    bool stop_on_file_error = true;

    /**
     * read-only safety audit (--safety-report / --safety-report=json).
     * Collected after type checking, before codegen, so the AST is still valid.
     */
    bool safety_report = false;
    bool safety_report_json = false;

    /**
     * --check: lower MIR and run structural safety verification, but do not
     * emit or link. Set from the current job's check_only attribute.
     */
    bool check_only = false;

    /**
     * Do not unmangle an application module's `main`.
     *
     * A native executable needs the symbol spelled `main`. A JavaScript bundle
     * does not: its entry point is named explicitly (`$entryName` in the emitted
     * `index.mjs`), so leaving `main` mangled like any other function keeps the
     * bundle's entry independent of which module declares it — which is how the
     * client side of a web build uses `client`'s `main` as the bundle entry.
     */
    bool keep_main_mangled = false;

    /**
     * is target system 64Bit
     */
    bool is64Bit;

    /**
     * the target triple, which codegen is for
     */
    std::string target_triple;

    /**
     * path to resources, give only if import's c files
     */
    std::string resources_path;

    /**
     * path to the current compiler executable
     */
    std::string exe_path;

    /**
     * constructor
     */
    ASTProcessorOptions(
            std::string exe_path,
            std::string target_triple,
            bool is64Bit
    ) : exe_path(std::move(exe_path)), target_triple(std::move(target_triple)), is64Bit(is64Bit) {

    }

    std::string get_resources_path();

};