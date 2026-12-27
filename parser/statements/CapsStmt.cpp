// Copyright (c) Chemical Language Foundation 2025.

#include "parser/Parser.h"
#include "compiler/lab/ModuleCapabilities.h"

/**
 * Parses: caps { fs, net, env, process, unsafe, ffi } ;
 *
 * Top-level, order-independent and not repeatable. Commas, spaces and newlines
 * separate capability names; commas are optional and a trailing comma is
 * accepted. `caps {}` / `caps { }` is valid and declares an empty grant set
 * (`caps_declared = true`, `caps_mask = 0`). Unknown names, duplicates in the
 * same block, a second caps block and malformed syntax are diagnosed with
 * stable SAFE-CAP-010..013 codes at the offending token.
 */
bool BasicParser::parseCapsStmt(ASTAllocator& /*allocator*/, ModuleFileData& data) {
    if (token->type != TokenType::Identifier || token->value != "caps") {
        return false;
    }

    if (data.caps_declared) {
        error(loc_single(token)).with_code("SAFE-CAP-012")
            << "duplicate caps declaration; a module may declare caps at most once";
        return false;
    }

    const SourceLocation caps_location = loc_single(*token);
    token++;
    consumeNewLines();

    if (!consumeToken(TokenType::LBrace)) {
        error(loc_single(token)).with_code("SAFE-CAP-013")
            << "expected '{' after 'caps'";
        return false;
    }

    data.caps_declared = true;
    data.caps_location = caps_location;
    data.caps_mask = 0;

    bool had_error = false;
    while (true) {
        consumeNewLines();

        if (token->type == TokenType::EndOfFile) {
            error(loc_single(token)).with_code("SAFE-CAP-013")
                << "expected capability identifier or '}' in caps";
            return false;
        }

        if (token->type == TokenType::RBrace) {
            token++;
            break;
        }

        // Capability names are identifiers except `unsafe`, which the lexer
        // emits as the UnsafeKw keyword (a contextual keyword here). Accept any
        // keyword token as a name candidate so it gets the unknown/duplicate
        // capability diagnostics rather than a generic syntax error.
        const TokenType token_type = token->type;
        const bool is_name_token =
                token_type == TokenType::Identifier ||
                Token::isKeyword(token_type) ||
                token_type == TokenType::AsyncKw ||
                token_type == TokenType::AwaitKw;
        if (!is_name_token) {
            // includes string values, nested braces, leading/double commas and
            // any other stray token: reject as malformed syntax at its token.
            error(loc_single(token)).with_code("SAFE-CAP-013")
                << "expected capability identifier or '}' in caps";
            had_error = true;
            token++;
            continue;
        }

        Token* cap_token = token;
        ModuleCapability cap;
        if (!parse_capability_name(cap_token->value, cap)) {
            error(loc_single(*cap_token)).with_code("SAFE-CAP-010")
                << "unknown capability '" << cap_token->value
                << "' in caps; expected fs, net, env, process, unsafe, ffi";
            had_error = true;
        } else {
            const uint32_t bit = capability_bit(cap);
            if ((data.caps_mask & bit) != 0) {
                error(loc_single(*cap_token)).with_code("SAFE-CAP-011")
                    << "duplicate capability '" << cap_token->value << "' in caps";
                had_error = true;
            } else {
                data.caps_mask |= bit;
            }
        }
        token++;

        // An optional comma is a separator; trailing comma before '}' is valid.
        consumeNewLines();
        if (token->type == TokenType::CommaSym) {
            token++;
            consumeNewLines();
        }
    }

    return !had_error;
}
