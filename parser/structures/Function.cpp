// Copyright (c) Chemical Language Foundation 2025.

//
// Created by Waqas Tahir on 26/02/2024.
//

#include "parser/Parser.h"
#include "ast/structures/FunctionParam.h"
#include "ast/types/LinkedType.h"
#include "ast/types/ReferenceType.h"
#include "ast/types/VoidType.h"
#include "ast/structures/GenericTypeParameter.h"
#include "ast/structures/FunctionDeclaration.h"
#include "ast/structures/UnsafeBlock.h"
#include "ast/structures/GenericFuncDecl.h"
#include "ast/statements/Return.h"
#include "ast/statements/InlineAsmStmt.h"
#include "ast/statements/DestructStmt.h"
#include "ast/values/NullValue.h"
#include "ast/base/TypeBuilder.h"
#include "compiler/frontend/AnnotationController.h"

ReturnStatement* Parser::parseReturnStatement(ASTAllocator& allocator) {
    auto& tok = *token;
    if(tok.type == TokenType::ReturnKw) {
        token++;
        auto stmt = new (allocator.allocate<ReturnStatement>()) ReturnStatement(nullptr, parent_node, loc_single(tok));
        switch (token->type) {
            case TokenType::SemiColonSym:
            case TokenType::NewLine:
            case TokenType::RBrace:
            case TokenType::EndOfFile:
                break;
            default: {
                auto expr = parseExpressionOrArrayOrStruct(allocator);
                if(expr) {
                    stmt->value = expr;
                }
            }
        }
        return stmt;
    } else {
        return nullptr;
    }
}

InlineAsmStatement* Parser::parseInlineAsmStatement(ASTAllocator& allocator) {
    auto& tok = *token;
    if(tok.type != TokenType::AsmKw) {
        return nullptr;
    }
    token++;
    if(token->type != TokenType::LParen) {
        error("expected '(' after 'asm'");
        return nullptr;
    }
    token++;
    if(token->type != TokenType::String) {
        error("expected string literal for asm template");
        return nullptr;
    }
    auto template_str = allocate_view(allocator, token->value);
    token++;
    consumeNewLines();
    auto stmt = new (allocator.allocate<InlineAsmStatement>()) InlineAsmStatement(template_str, parent_node, loc_single(tok));
    if(token->type == TokenType::RParen) {
        token++;
        return stmt;
    }
    // must see a colon or :: to enter extended form
    if(token->type != TokenType::ColonSym && token->type != TokenType::DoubleColonSym) {
        error("expected ':' or ')' in asm statement");
        return nullptr;
    }
    // Consume the first section separator
    // :: = skip outputs, : = start outputs
    bool skip_next = false;
    if(token->type == TokenType::DoubleColonSym) {
        skip_next = true; // :: = skip outputs AND skip to inputs
    }
    token++;
    consumeNewLines();

    auto consume_section_colon = [&]() {
        consumeNewLines();
        if(token->type == TokenType::DoubleColonSym) {
            skip_next = true;
            token++;
        } else if(token->type == TokenType::ColonSym) {
            token++;
        }
        consumeNewLines();
    };

    // Parse outputs (unless skipped by ::)
    if(!skip_next && token->type != TokenType::RParen) {
        while(true) {
            consumeNewLines();
            if(token->type != TokenType::String) {
                error("expected constraint string for asm operand");
                return nullptr;
            }
            auto constraint = token->value;
            token++;
            consumeNewLines();
            if(token->type != TokenType::LParen) {
                error("expected '(' after asm operand constraint");
                return nullptr;
            }
            token++;
            consumeNewLines();
            auto expr = parseExpression(allocator);
            if(!expr) {
                error("expected expression for asm operand");
                return nullptr;
            }
            consumeNewLines();
            if(token->type != TokenType::RParen) {
                error("expected ')' after asm operand expression");
                return nullptr;
            }
            token++;
            stmt->output_operands.emplace_back(allocate_view(allocator, constraint), expr);
            consumeNewLines();
            if(token->type == TokenType::CommaSym) {
                token++;
                consumeNewLines();
                continue;
            }
            break;
        }
    }

    // Consume colon before inputs (if not already skipped)
    consumeNewLines();
    // Special case: if skip_next is true (outputs skipped via ::) and the next
    // token is ':' followed by a bare string (no '('), this is clobber-only asm.
    // Handle: asm("" ::: "memory") where ::: = DoubleColonSym + ColonSym
    if(skip_next && token->type == TokenType::ColonSym) {
        auto* peek = token + 1;
        if(peek->type == TokenType::String) {
            auto* peek2 = peek + 1;
            if(peek2->type != TokenType::LParen) {
                // This is clobber-only: consume all colons, parse clobbers, skip inputs
                while(token->type == TokenType::ColonSym) token++;
                skip_next = false;
                goto parse_clobbers;
            }
        }
    }
    skip_next = false;
    if(!skip_next && token->type != TokenType::RParen) {
        consume_section_colon();
    }

    // Parse inputs (unless skipped)
    if(!skip_next && token->type != TokenType::RParen) {
        // Handle empty inputs: if we see a ':' instead of a constraint string,
        // it means inputs are empty and this ':' separates inputs from clobbers
        consumeNewLines();
        if(token->type == TokenType::ColonSym) {
            token++; // consume the ':' before clobbers
        } else {
        while(true) {
            consumeNewLines();
            if(token->type != TokenType::String) {
                error("expected constraint string for asm operand");
                return nullptr;
            }
            auto constraint = token->value;
            token++;
            consumeNewLines();
            if(token->type != TokenType::LParen) {
                error("expected '(' after asm operand constraint");
                return nullptr;
            }
            token++;
            consumeNewLines();
            auto expr = parseExpression(allocator);
            if(!expr) {
                error("expected expression for asm operand");
                return nullptr;
            }
            consumeNewLines();
            if(token->type != TokenType::RParen) {
                error("expected ')' after asm operand expression");
                return nullptr;
            }
            token++;
            stmt->input_operands.emplace_back(allocate_view(allocator, constraint), expr);
            consumeNewLines();
            if(token->type == TokenType::CommaSym) {
                token++;
                consumeNewLines();
                continue;
            }
            break;
        }
        }
    }

    // Consume colon before clobbers (if not already skipped)
    skip_next = false;
    consumeNewLines();
    if(!skip_next && token->type == TokenType::ColonSym) {
        token++;
    }

    // Parse clobbers
    parse_clobbers:
    consumeNewLines();
    if(!skip_next && token->type != TokenType::RParen && token->type != TokenType::ColonSym) {
        while(true) {
            consumeNewLines();
            if(token->type != TokenType::String) {
                error("expected clobber string");
                return nullptr;
            }
            stmt->clobbers.emplace_back(allocate_view(allocator, token->value));
            token++;
            consumeNewLines();
            if(token->type == TokenType::CommaSym) {
                token++;
                consumeNewLines();
                continue;
            }
            break;
        }
    }

    consumeNewLines();
    if(token->type != TokenType::RParen) {
        error("expected ')' after asm statement");
        return nullptr;
    }
    token++;
    return stmt;
}

UnsafeBlock* Parser::parseUnsafeBlock(ASTAllocator& allocator) {
    auto& tok = *token;
    if(tok.type == TokenType::UnsafeKw) {
        token++;
        auto unsafe = new (allocator.allocate<UnsafeBlock>()) UnsafeBlock(parent_node, loc_single(tok));
        // Named unsafe flags (for example `unsafe "no_lifetime_check"`) are
        // not supported: unsafe is only a boundary marker, never a semantic
        // escape.
        if(token->type == TokenType::String) {
            error("named unsafe flags are not supported");
            token++;
        }
        auto block = parseBraceBlock("unsafe_block", unsafe, allocator);
        if(block.has_value()) {
            unsafe->scope = std::move(block.value());
        } else {
            unexpected_error("expected a braced block after 'unsafe' keyword");
            return nullptr;
        }
        return unsafe;
    } else {
        return nullptr;
    }
}

DestructStmt* fix_destruct(Parser* parser, ASTAllocator& allocator, DestructStmt* stmt) {
    if(!stmt->identifier) {
        stmt->identifier = parser->getErroredValue(allocator);
    }
    return stmt;
}

DestructStmt* Parser::parseDestructStatement(ASTAllocator& allocator) {
    auto& tok = *token;
    const auto is_delete_kw = tok.type == TokenType::DeleteKw;
    if(is_delete_kw || tok.type == TokenType::DestructKw) {
        token++;
        auto stmt = new (allocator.allocate<DestructStmt>()) DestructStmt(nullptr, nullptr, false, is_delete_kw, parent_node, loc_single(tok));
        if(consumeToken(TokenType::LBracket)) {
            stmt->is_array = true;
            auto value = parseAccessChainOrValue(allocator);
            if(value) {
                stmt->array_value = value;
            }
            if(!consumeToken(TokenType::RBracket)) {
                unexpected_error("expected a ']' after the access chain value");
                return fix_destruct(this, allocator, stmt);
            }
        }
        auto value = parseAccessChainOrValue(allocator);
        if(value) {
            stmt->identifier = value;
        } else {
            unexpected_error("expected a pointer value for the destruct statement");
            return fix_destruct(this, allocator, stmt);
        }
        return stmt;
    } else {
        return nullptr;
    }
}

bool Parser::parseParameterList(
        ASTAllocator& allocator,
        std::vector<FunctionParam*>& parameters,
        bool optionalTypes,
        bool defValues,
        bool lexImplicitParams,
        bool variadicParam
) {
    unsigned int index = parameters.size();
    do {
        consumeNewLines();
        // Contextual `distinct` parameter modifier (A1.17). Only recognized
        // when `distinct` is followed on the same line by a parameter name and
        // `:`, so `func f(distinct : int)` / `func f(distinct, b : int)` keep
        // parsing `distinct` as the parameter name.
        bool is_distinct_param = false;
        if(token->type == TokenType::Identifier && token->value == chem::string_view("distinct")) {
            Token* n1 = token + 1;
            Token* n2 = token + 2;
            if(n1->position.line == token->position.line &&
               Token::isKeywordOrId(n1->type) &&
               n2->position.line == token->position.line &&
               n2->type == TokenType::ColonSym) {
                is_distinct_param = true;
                token++;
            }
        }
        if(lexImplicitParams) {
            auto& t = *token;
            if(t.type == TokenType::SelfKw) {
                token++;
                const auto loc = loc_single(t);
                auto param = new (allocator.allocate<FunctionParam>()) FunctionParam(allocate_view(allocator, t.value), TypeLoc(typeBuilder.getVoidType(), loc), index, nullptr, true, parent_node, loc);
                if(is_distinct_param) param->set_is_distinct(true);
#ifdef LSP_BUILD
                t.linked = param;
#endif
                parameters.emplace_back(param);
                index++;
                continue;
            } else if(t.type == TokenType::AmpersandSym) {
                token++;
                auto ampersand = &t;
                // an explicit lifetime may follow the '&' (`func f(&'a self)`)
                chem::string_view lifetime;
                if(token->type == TokenType::Lifetime) {
                    reject_legacy_lifetime(token, "self reference type");
                    lifetime = allocate_view(allocator, token->value);
                    token++;
                }
                auto is_mutable = consumeToken(TokenType::MutKw); // optional mut keyword
                if(lifetime.empty() && token->type == TokenType::Lifetime) {
                    // also accept `&mut 'a self`
                    reject_legacy_lifetime(token, "self reference type");
                    lifetime = allocate_view(allocator, token->value);
                    token++;
                }
                auto id = consumeIdentifierOrKeyword();
                if (id) {
                    BaseType* child_type;
                    if(id->type == TokenType::SelfKw) {
                        // will be replaced during symbol resolution
                        child_type = typeBuilder.getVoidType();
                    } else {
                        // implicit parameter
                        child_type = new (allocator.allocate<NamedLinkedType>()) NamedLinkedType(allocate_view(allocator, id->value), nullptr);
                    }
                    const auto ref_to_linked  = new (allocator.allocate<ReferenceType>()) ReferenceType(child_type, is_mutable, lifetime);
                    auto param = new (allocator.allocate<FunctionParam>()) FunctionParam(allocate_view(allocator, id->value), TypeLoc(ref_to_linked, loc_single(id)), index, nullptr, true, parent_node, loc(ampersand, id));
                    if(is_distinct_param) param->set_is_distinct(true);
#ifdef LSP_BUILD
                    id->linked = param;
#endif
                    parameters.emplace_back(param);
                    index++;
                    continue;
                } else {
                    unexpected_error("expected a identifier right after '&' in the first function parameter as a 'self' parameter");
                    return false;
                }
            }
        }
        auto id = consumeIdentifierOrKeyword();
        if(id) {
            if(consumeToken(TokenType::ColonSym)) {
                const auto typeLoc = parseTypeLoc(allocator);
                auto type = typeLoc.getType();
                if(type) {
                    if(variadicParam && consumeToken(TokenType::TripleDotSym)) {
                        auto param = new (allocator.allocate<FunctionParam>()) FunctionParam(allocate_view(allocator, id->value), typeLoc, index, nullptr, false, parent_node, loc_single(id));
                        if(is_distinct_param) param->set_is_distinct(true);
                        parameters.emplace_back(param);
#ifdef LSP_BUILD
                        id->linked = param;
#endif
                        return true;
                    }
                    Value* defValue = nullptr;
                    if(defValues) {
                        if (consumeToken(TokenType::EqualSym)) {
                            auto expr = parseExpression(allocator);
                            if(expr) {
                                defValue = expr;
                            } else {
                                unexpected_error("expected value after '=' for default value for the parameter");
                                break;
                            }
                        }
                    }
                    auto param = new (allocator.allocate<FunctionParam>()) FunctionParam(allocate_view(allocator, id->value), typeLoc, index, defValue, false, parent_node, loc_single(id));
                    if(is_distinct_param) param->set_is_distinct(true);
                    parameters.emplace_back(param);
#ifdef LSP_BUILD
                    id->linked = param;
#endif
                } else {
                    unexpected_error("missing a type token for the function parameter, expected type after the colon");
                    return false;
                }
            } else {
                if(optionalTypes) {
                    auto param = new (allocator.allocate<FunctionParam>()) FunctionParam(allocate_view(allocator, id->value), nullptr, index, nullptr, false, parent_node, loc_single(id));
                    if(is_distinct_param) param->set_is_distinct(true);
                    parameters.emplace_back(param);
#ifdef LSP_BUILD
                    id->linked = param;
#endif
                } else {
                    error("expected colon ':' in function parameter list after the parameter name ");
                    return false;
                }
            }
        }
        index++;
    } while(consumeToken(TokenType::CommaSym));
    return false;
}

bool Parser::parseGenericParametersList(ASTAllocator& allocator, std::vector<GenericTypeParameter*>& params, std::vector<chem::string_view>* lifetime_params) {
    if(consumeToken(TokenType::LessThanSym)) {
        unsigned int param_index = 0;
        while(true) {
            if(token->type == TokenType::Lifetime) {
                const auto lifetime_tok = token;
                reject_legacy_lifetime(lifetime_tok, "generic lifetime binder");
                token++;
                if(lifetime_params != nullptr) {
                    const auto name = allocate_view(allocator, lifetime_tok->value);
                    bool duplicate = false;
                    for(const auto existing : *lifetime_params) {
                        if(existing == name) { duplicate = true; break; }
                    }
                    if(duplicate) {
                        error() << "duplicate lifetime parameter '" << name << "'";
                    } else {
                        lifetime_params->emplace_back(name);
                    }
                }
                if(!consumeToken(TokenType::CommaSym)) {
                    break;
                }
                continue;
            }
            auto id = consumeIdentifierOrKeyword();
            if(!id) {
                break;
            }
            auto parameter = new (allocator.allocate<GenericTypeParameter>()) GenericTypeParameter(allocate_view(allocator, id->value), nullptr, parent_node, param_index, loc_single(id));
            params.emplace_back(parameter);
            param_index++;

#ifdef LSP_BUILD
            id->linked = parameter;
#endif

            if(consumeToken(TokenType::ColonSym)) {
                do {
                    auto type = parseTypeLoc(allocator);
                    if(type) {
                        parameter->traits.emplace_back(type);
                    } else {
                        break;
                    }
                } while(consumeToken(TokenType::PlusSym));
                if(parameter->traits.empty()) {
                    error("expected a type after ':' in generic parameter list");
                    return true;
                }
            }
            if(consumeToken(TokenType::EqualSym)) {
                auto type = parseTypeLoc(allocator);
                if(type) {
                    parameter->def_type = type;
                } else {
                    error("expected a default type after '=' in generic parameter list");
                    return true;
                }
            }
            if(!consumeToken(TokenType::CommaSym)) {
                break;
            }
        }
        if(!consumeGenericClose()) {
            error("expected a '>' for ending the generic parameters list");
            return true;
        }
        return true;
    } else {
        return false;
    }
}

ASTNode* Parser::parseFunctionStructureTokens(ASTAllocator& allocator, ASTAllocator& body_allocator, AccessSpecifier specifier, bool allow_extensions, bool is_comptime) {

    const bool is_async = consumeToken(TokenType::AsyncKw);

    if(!consumeToken(TokenType::FuncKw)) {
        if(is_async) {
            error("expected 'func' after the 'async' keyword");
        }
        return nullptr;
    }

    const auto decl = new (allocator.allocate<FunctionDeclaration>()) FunctionDeclaration("", { typeBuilder.getVoidType(), ZERO_LOC }, false, parent_node, 0, specifier, false);

    if(is_comptime) {
        decl->set_comptime(true);
    }

    if(is_async) {
        decl->set_async(true);
        decl->data.is_async = true;
    }

    // annotations are applied after the comptime/async modifiers so a handler
    // can validate against them (e.g. `@expand` requires a comptime function)
    annotate(decl);

    ASTNode* final_node = decl;

    if(token->type == TokenType::LessThanSym) {

        std::vector<GenericTypeParameter*> gen_params;
        std::vector<chem::string_view> gen_lifetimes;

        parseGenericParametersList(allocator, gen_params, &gen_lifetimes);

        for(auto param : gen_params) {
            param->set_parent(decl);
        }

        if(!gen_params.empty() || !gen_lifetimes.empty()) {

            const auto gen_decl = new (allocator.allocate<GenericFuncDecl>()) GenericFuncDecl(decl, parent_node, 0);

            gen_decl->generic_params = std::move(gen_params);
            gen_decl->lifetime_params = std::move(gen_lifetimes);

            decl->generic_parent = gen_decl;

            final_node = gen_decl;

        }

    }

    if(allow_extensions && consumeToken(TokenType::LParen)) {

        const auto receiverParam = new (allocator.allocate<FunctionParam>()) FunctionParam("", nullptr, 0, nullptr, false, decl, loc_single(token));

        auto id = consumeIdentifierOrKeyword();
        if(id) {
            receiverParam->name = allocate_view(allocator, id->value);
#ifdef LSP_BUILD
            id->linked = receiverParam;
#endif
        } else {
            error("expected identifier for receiver in extension function after '('");
            return decl;
        }
        if(!consumeToken(TokenType::ColonSym)) {
            error("expected ':' in extension function after identifier for receiver");
            return decl;
        }
        const auto typeLoc = parseTypeLoc(allocator);
        auto type = typeLoc.getType();
        if(type) {
            receiverParam->type = typeLoc;
            decl->params.emplace_back(receiverParam);
            // set the function is extension
            decl->setIsExtension(true);
        } else {
            error("expected type after ':' in extension function for receiver");
            return decl;
        }
        if(!consumeToken(TokenType::RParen)) {
            error("expected ')' in extension function after receiver");
            return decl;
        }
    }

    auto name = consumeIdentifierOrKeyword();

    if(!name) {
        error("function name is missing after the keyword 'func'");
        return decl;
    }

#ifdef LSP_BUILD
    name->linked = (ASTNode*) decl;
#endif

    const auto location = loc_single(name);
    decl->set_encoded_location(location);
    decl->set_identifier(loc_id(allocator, name));
    if(decl->generic_parent) {
        decl->generic_parent->set_encoded_location(location);
    }

    if(!consumeToken(TokenType::LParen)) {
        error("expected a starting parenthesis ( in a function signature");
        return final_node;
    }

    // inside the block allow return statements
    auto prev_parent_node = parent_node;
    parent_node = decl;

    auto isVariadic = parseParameterList(allocator, decl->params);
    decl->setIsVariadic(isVariadic);

    consumeNewLines();

    if(!consumeToken(TokenType::RParen)) {
        error("expected a closing parenthesis ) when ending a function signature");
        return final_node;
    }

    auto& tok = *token;
    if(tok.type == TokenType::ColonSym) {
        token++;
        // check for lifetime annotation before return type, e.g. ': 'self string_view'
        consumeNewLines();
        if(token->type == TokenType::Lifetime) {
            reject_legacy_lifetime(token, "return lifetime prefix");
            decl->return_lifetime = allocate_view(allocator, token->value);
            token++;
        }
        auto type = parseTypeLoc(allocator);
        if(type) {
            decl->returnType = type;
        } else {
            error("expected a return type for function after ':'");
            return final_node;
        }
    } else {
        decl->returnType = { typeBuilder.getVoidType(), location };
    }

    // parsing the where clause if present
    if(token->type == TokenType::WhereKw) {
        token++;
        std::vector<WhereConstraint> constraints;
        std::vector<LifetimeBound> lifetime_bounds;
        do {
            consumeNewLines();
            if(token->type == TokenType::Lifetime) {
                reject_legacy_lifetime(token, "where outlives constraint");
                const auto param = allocate_view(allocator, token->value);
                token++;
                if(!consumeToken(TokenType::ColonSym)) {
                    error("expected ':' after the lifetime parameter name in where clause");
                    break;
                }
                std::vector<chem::string_view> bounds;
                do {
                    consumeNewLines();
                    if(token->type != TokenType::Lifetime) {
                        error("expected a lifetime bound after ':' in where clause");
                        break;
                    }
                    reject_legacy_lifetime(token, "where lifetime bound");
                    bounds.emplace_back(allocate_view(allocator, token->value));
                    token++;
                } while(consumeToken(TokenType::PlusSym));
                lifetime_bounds.emplace_back(param, std::move(bounds));
            } else {
                auto param_id = consumeIdentifierOrKeyword();
                if(!param_id) {
                    error("expected a generic type parameter name or lifetime after 'where'");
                    break;
                }
                if(!consumeToken(TokenType::ColonSym)) {
                    error("expected ':' after the generic type parameter name in where clause");
                    break;
                }
                std::vector<TypeLoc> trait_types;
                std::vector<chem::string_view> lifetime_constraints;
                do {
                    consumeNewLines();
                    if(token->type == TokenType::Lifetime) {
                        reject_legacy_lifetime(token, "where type lifetime bound");
                        lifetime_constraints.emplace_back(allocate_view(allocator, token->value));
                        token++;
                        continue;
                    }
                    auto type = parseTypeLoc(allocator);
                    if(type) {
                        trait_types.emplace_back(type);
                    } else {
                        error("expected a trait/interface type or lifetime in where clause");
                        break;
                    }
                } while(consumeToken(TokenType::PlusSym));
                constraints.emplace_back(
                    allocate_view(allocator, param_id->value),
                    std::move(trait_types),
                    std::move(lifetime_constraints)
                );
            }
        } while(consumeToken(TokenType::CommaSym));
        decl->where_clause = new (allocator.allocate<WhereClause>()) WhereClause(std::move(constraints), std::move(lifetime_bounds));
    }

    // Effect restrictions/declarations. v1 implements the panic effect; Phase 3
    // adds alloc/unsafe/blocking restrictions plus the `[pure]` combination.
    // Unknown effect names are rejected rather than silently ignored.
    if (token->type == TokenType::LBracket) {
        token++;
        bool first_effect = true;
        while (true) {
            consumeNewLines();
            if (!first_effect && token->type == TokenType::RBracket) break;
            auto effect = consumeIdentifierOrKeyword();
            if (effect == nullptr) {
                error("expected an effect name inside '[...]'");
                break;
            }
            if (effect->value == chem::string_view("no_panic")) {
                decl->attrs.forbids_panic = true;
            } else if (effect->value == chem::string_view("panic")) {
                decl->attrs.declares_panic = true;
            } else if (effect->value == chem::string_view("no_alloc")) {
                decl->attrs.forbids_alloc = true;
            } else if (effect->value == chem::string_view("alloc")) {
                decl->attrs.declares_alloc = true;
            } else if (effect->value == chem::string_view("no_unsafe")) {
                decl->attrs.forbids_unsafe = true;
            } else if (effect->value == chem::string_view("unsafe")) {
                decl->attrs.declares_unsafe = true;
            } else if (effect->value == chem::string_view("no_blocking")) {
                decl->attrs.forbids_blocking = true;
            } else if (effect->value == chem::string_view("blocking")) {
                decl->attrs.declares_blocking = true;
            } else if (effect->value == chem::string_view("pure")) {
                decl->attrs.forbids_pure = true;
                decl->attrs.forbids_panic = true;
                decl->attrs.forbids_alloc = true;
                decl->attrs.forbids_unsafe = true;
                decl->attrs.forbids_blocking = true;
            } else if (effect->value == chem::string_view("noreturn")) {
                decl->attrs.noreturn = true;
            } else {
                std::string message("unsupported function effect '");
                message.append(effect->value.data(), effect->value.size());
                message += "' (supported: panic, no_panic, alloc, no_alloc, unsafe, no_unsafe, blocking, no_blocking, pure, noreturn)";
                error(chem::string_view(message.data(), message.size()));
            }
            if (decl->attrs.forbids_panic && decl->attrs.declares_panic) {
                error("a function cannot declare both [panic] and [no_panic]");
            }
            if (decl->attrs.forbids_alloc && decl->attrs.declares_alloc) {
                error("a function cannot declare both [alloc] and [no_alloc]");
            }
            if (decl->attrs.forbids_unsafe && decl->attrs.declares_unsafe) {
                error("a function cannot declare both [unsafe] and [no_unsafe]");
            }
            if (decl->attrs.forbids_blocking && decl->attrs.declares_blocking) {
                error("a function cannot declare both [blocking] and [no_blocking]");
            }
            if (decl->attrs.forbids_pure &&
                (decl->attrs.declares_panic || decl->attrs.declares_alloc ||
                 decl->attrs.declares_unsafe || decl->attrs.declares_blocking)) {
                error("[pure] cannot be combined with a positive effect declaration");
            }
            first_effect = false;
            consumeNewLines();
            if (consumeToken(TokenType::CommaSym)) continue;
            break;
        }
        if (!consumeToken(TokenType::RBracket)) {
            error("expected ']' after function effects");
        }
    }

    // Optional trailing metadata immediately after the return/where/effects
    // signature on the same line, e.g. `func f(x : &int) : &int @from(x) {`.
    // The leading `@from(x)` before `func` remains the canonical placement;
    // requiring the trailing form to be same-line avoids stealing a leading
    // annotation from the next declaration when the body is omitted.
    while (token->type == TokenType::Annotation) {
        if(!parseAnnotation(allocator)) {
            break;
        }
        annotate(decl);
    }

    // `@from(...)` and wrapper annotations are stored raw because annotations
    // are applied before the parameter list is parsed; resolve them now that
    // params and their types exist, and record explicit-lifetime syntax on the
    // metadata.
    resolve_function_origin_metadata(this, decl);
    resolve_function_wrapper_metadata(this, decl);

    // HARD_RULE:
    // the body of a comptime function and generic function is allocated on the job allocator
    // other than that every other function allocates their bodies on the module allocator
    // unless user explicitly specifies to retain the function for calling it in comptime functions
    bool use_allocator = false;
    if (decl->is_body_retained()) {
        use_allocator = true;
    } else if (is_comptime || final_node->kind() == ASTNodeKind::GenericFuncDecl) {
        decl->set_is_body_retained(true);
        use_allocator = true;
    } else if (&body_allocator == &allocator) {
        decl->set_is_body_retained(true);
        use_allocator = true;
    }
    auto& body_allocator_final = use_allocator ? allocator : body_allocator;

    // parsing body
    auto block = parseBraceBlock("function", decl, body_allocator_final);
    if(block.has_value()) {
        decl->body.emplace(block->parent(), block->encoded_location());
        decl->body->nodes = std::move(block->nodes);
    } else {
        if (decl->is_extern()) {
            decl->set_is_body_retained(true);
        }
    }
    parent_node = prev_parent_node;

    return final_node;

}