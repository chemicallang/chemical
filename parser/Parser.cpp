// Copyright (c) Chemical Language Foundation 2025.

//
// Created by Waqas Tahir on 10/12/2023.
//

#include "Parser.h"
#include "ast/types/LinkedType.h"
#include "core/source/LocationManager.h"
#include "ast/values/SizeOfValue.h"
#include "ast/values/AlignOfValue.h"
#include "ast/base/AnnotableNode.h"
#include "ast/base/TypeBuilder.h"
#include "ast/values/NullValue.h"
#include "compiler/cbi/model/CompilerBinder.h"
#include "compiler/lab/ModuleCapabilities.h"

Parser::Parser(
        unsigned int file_id,
        std::string_view file_path,
        Token* start_token,
        LocationManager& loc_man,
        AnnotationController& controller,
        ASTAllocator& global_allocator,
        ASTAllocator& mod_allocator,
        TypeBuilder& typeBuilder,
        bool is64Bit,
        CompilerBinder* binder,
        bool deny_legacy_lifetimes
) : BasicParser(loc_man, file_id, start_token), stored_file_path(file_path),
    global_allocator(global_allocator), typeBuilder(typeBuilder), controller(controller),
    mod_allocator(mod_allocator), is64Bit(is64Bit), binder(binder)
{
    this->deny_legacy_lifetimes = deny_legacy_lifetimes;
    annotations.reserve(16);
}

void BasicParser::reject_legacy_lifetime(Token* token, const char* construct) {
    if (!deny_legacy_lifetimes || token == nullptr || token->type != TokenType::Lifetime) {
        return;
    }
    if (token->value == chem::string_view("static")) {
        return;
    }
    error(loc_single(token)).with_code("SAFE-LIFETIME-001")
            << "legacy lifetime '" << token->value << "' in " << construct
            << " is rejected by --deny-legacy-lifetimes; remove it and use origin inference, @from(...), or 'static";
}

std::string_view Parser::file_path() {
    return stored_file_path;
}

uint64_t BasicParser::loc(const Position& start, const Position& end) {
    return loc_man.addLocation(file_id, start.line, start.character, end.line, end.character);
}

Position Parser::end_pos(Token* token) {
    return { token->position.line, (unsigned int) (token->position.character + token->value.size()) };
}

chem::string_view Parser::loc_id(BatchAllocator& allocator, const chem::string_view& value, const Position& pos) {
    const auto value_size = value.size();
    auto allocated = allocator.allocate_str(value.data(), value_size);
    return { chem::string_view(allocated, value_size) };
}

uint64_t BasicParser::loc_single(Position& pos, unsigned int length) {
    return loc_man.addLocation(file_id, pos.line, pos.character, pos.line, pos.character + length);
}

void Parser::parseTopLevelMultipleImportStatements(ASTAllocator& allocator, std::vector<ASTNode*>& nodes) {
    while (true) {
        consumeNewLines();
        const auto node = parseImportStatement(allocator);
        if(node) {
            nodes.emplace_back((ASTNode*) node);
        } else {
            break;
        }
        consumeToken(TokenType::SemiColonSym);
    }
}

void Parser::parseTopLevelMultipleStatements(ASTAllocator& allocator, std::vector<ASTNode*>& nodes, bool break_at_no_stmt) {

    // lex whitespace and new lines to reach a statement
    // lex a statement and then optional whitespace, lex semicolon

    while (true) {
        consumeNewLines();
        auto stmt = parseTopLevelStatement(allocator, false);
        if(stmt) {
            nodes.emplace_back(stmt);
        } else if(!parseAnnotation(allocator)) {
            if (break_at_no_stmt || token->type == TokenType::EndOfFile) {
                break;
            } else {
                switch (token->type) {
                    case TokenType::RBrace:
                        // a closing brace that does not close a declaration used to be skipped silently,
                        // which let a file with unbalanced braces compile as if it were well formed
                        error("unexpected closing brace '}' at the top level");
                        token++;
                        continue;
                    case TokenType::SemiColonSym:
                        // user must have written multiple semicolons for no reason
                        // we probably should error out here
                        token++;
                        continue;
                    case TokenType::ReturnKw:
                        error("a return statement is only allowed inside a function body");
                        token++;
                        return;
                    case TokenType::AliasKw:
                        error("alias statement not supported as a top level declaration");
                        token++;
                        return;
                    default: {
                        // check if this is a parsable nested statement
                        const auto nestedStmt = parseNestedLevelStatementTokens(allocator, false, false);
                        if (nestedStmt) {
                            error("local statement at top level is not supported");
                        } else {
                            error("unexpected token at top level");
                        }
                        return;
                    }
                }
            }
        }
        consumeToken(TokenType::SemiColonSym);
    }
}

void Parser::parse(std::vector<ASTNode*>& nodes) {
    parseTopLevelMultipleStatements(global_allocator, nodes);
}

Value* Parser::getErroredValue(ASTAllocator& allocator) {
    return new (allocator.allocate<NullValue>()) NullValue(typeBuilder.getNullPtrType(), loc_single(token));
}

TypeLoc Parser::getErroredType(ASTAllocator& allocator) {
    return TypeLoc { typeBuilder.getNullPtrType(), loc_single(token) };
}

chem::string_view BasicParser::get_file_path() {
    return chem::string_view(loc_man.getPathForFileId(file_id));
}

void BasicParser::consumeNewLines() {
    while(true) {
        if(token->type == TokenType::NewLine) {
            token++;
        } else {
            return;
        }
    }
}

void BasicParser::parseModuleFile(ASTAllocator& allocator, ModuleFileData& data) {
    auto& nodes = data.scope.body.nodes;
    consumeNewLines();
    // module definition is stored on job allocator
    const auto pkg_def = parseModuleDefinition(allocator, data);
    if(pkg_def) {
        consumeToken(TokenType::SemiColonSym);
    } else {
        return;
    }
    while (true) {
        consumeNewLines();
        switch(token->type) {
            case TokenType::Identifier: {
                const auto hash_fn = std::hash<chem::string_view>();
                switch(hash_fn(token->value)) {
                    case hash_fn("source"):
                        // handling source like this
                        if(!parseSourceStmt(allocator, data)) {
                            error("couldn't parse a source statement");
                            goto loop_break;
                        }
                        break;
                    case hash_fn("link"):
                        if(!parseLinkStmt(allocator, data)) {
                            error("couldn't parse a link statement");
                            goto loop_break;
                        }
                        break;
                    case hash_fn("ship"):
                        if(!parseShipStmt(allocator, data)) {
                            error("couldn't parse a ship statement");
                            goto loop_break;
                        }
                        break;
                    case hash_fn("option"):
                        if(!parseOptionStmt(allocator, data)) {
                            error("couldn't parse an option statement");
                            goto loop_break;
                        }
                        break;
                    // Proposal 0005 module policy also accepts the bare
                    // `no_panic = true` form (without a leading `option`).
                    case hash_fn("no_panic"):
                    case hash_fn("no_alloc"):
                    case hash_fn("no_unsafe"):
                    case hash_fn("no_blocking"):
                    case hash_fn("pure"):
                        if(!parseOptionStmt(allocator, data)) {
                            error("couldn't parse an effect option statement");
                            goto loop_break;
                        }
                        break;
                    case hash_fn("index_with"):
                        if(!parseIndexWithStmt(allocator, data)) {
                            error("couldn't parse an index_with statement");
                            goto loop_break;
                        }
                        break;
                    case hash_fn("caps"):
                        if(!parseCapsStmt(allocator, data)) {
                            error("couldn't parse a caps statement");
                            goto loop_break;
                        }
                        break;
                    case hash_fn("include"): {
                        token++;
                        data.include_dirs.emplace_back();
                        auto& inc = data.include_dirs.back();
                        auto path = parseString(allocator);
                        if (path.has_value()) {
                            inc.path = path.value();
                        } else {
                            error("expected an include path");
                        }
                        if (consumeToken(TokenType::IfKw)) {
                            inc.if_cond = parseIffyConditional(allocator);
                        }
                        break;
                    }
                    default:
                        error("unknown identifier found in module file");
                        goto loop_break;
                }
                break;
            }
            case TokenType::ImportKw: {
                const auto stmt = parseImportStatement(allocator);
                if(stmt) {
                    nodes.emplace_back((ASTNode*) stmt);
                }
                break;
            }
            case TokenType::InterfaceKw: {
                token++;
                const auto id = consumeIdentifierOrKeyword();
                if(id) {
                    data.compiler_interfaces.emplace_back(allocate_view(allocator, id->value));
                    consumeToken(TokenType::SemiColonSym);
                }
                break;
            }
            case TokenType::NewLine:
                token++;
                continue;
            case TokenType::VarKw:
            case TokenType::ConstKw:
                // TODO handle these
            case TokenType::EndOfFile:
                goto loop_break;
            default: {
                // skip the current token
                error("skipped due to invalid syntax before it", token->position);
                token++;
                continue;
            }
        }
        consumeToken(TokenType::SemiColonSym);
    }
    loop_break:
        // Cross-field manifest validation: C source files are an FFI surface.
        // Validate once both `caps` and `link c` / `c_files` are known.
        if (!has_errors() && data.caps_declared &&
            (data.caps_mask & capability_bit(ModuleCapability::Ffi)) == 0 &&
            !data.c_files.empty()) {
            for (const auto& cfile : data.c_files) {
                const SourceLocation loc = cfile.location.isValid() ? cfile.location : data.caps_location;
                error(loc).with_code("SAFE-CAP-006")
                    << "module declares caps without 'ffi', but includes C source file '"
                    << cfile.path << "'; add 'ffi' to caps { ... } in chemical.mod";
            }
        }
        return;
}