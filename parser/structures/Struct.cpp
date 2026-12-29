// Copyright (c) Chemical Language Foundation 2025.

//
// Created by Waqas Tahir on 27/02/2024.
//

#include "parser/Parser.h"
#include "ast/structures/StructDefinition.h"
#include "ast/structures/GenericStructDecl.h"
#include "ast/structures/GenericVariantDecl.h"
#include "ast/structures/GenericUnionDecl.h"
#include "ast/structures/EnumDeclaration.h"
#include "ast/structures/GenericFuncDecl.h"
#include "ast/base/TypeBuilder.h"
#include "ast/structures/UnnamedUnion.h"
#include "ast/structures/UnnamedStruct.h"
#include "ast/structures/UnsafeBlock.h"
#include "ast/structures/If.h"
#include "ast/utils/GenericUtils.h"

StructMember* Parser::parseStructMember(ASTAllocator& allocator, AccessSpecifier specifier) {

    const auto is_const = consumeToken(TokenType::ConstKw);
    if(!is_const && !consumeToken(TokenType::VarKw)) {
        return nullptr;
    }

    auto identifier = consumeIdentifierOrKeyword();
    if(!identifier) {
        return nullptr;
    }

    // A bare underscore is the discard placeholder, not a name: it may be used
    // for a local (`var _ = expr`) but a struct/union field must be referable.
    if(identifier->value == "_") {
        error("expected an identifier for a struct member (a field cannot be named '_')");
        return nullptr;
    }

    auto member = new (allocator.allocate<StructMember>()) StructMember(allocate_view(allocator, identifier->value), { (BaseType*) typeBuilder.getVoidType(), ZERO_LOC }, nullptr, parent_node, loc_single(identifier), is_const, specifier);
    annotate(member);

#ifdef LSP_BUILD
    identifier->linked = member;
#endif

    if(!consumeToken(TokenType::ColonSym)) {
        unexpected_error("expected a colon symbol after the identifier");
    }

    auto type = parseTypeLoc(allocator);
    if(type) {
        member->type = type;
    }

    if(consumeToken(TokenType::EqualSym)) {
        auto value = parseExpression(allocator);
        if(value) {
            member->defValue = value;
        } else {
            error("expected a value after equal symbol for member initialization");
        }
    }

    return member;

}

UnnamedStruct* Parser::parseUnnamedStruct(ASTAllocator& allocator, AccessSpecifier specifier) {

    if(consumeToken(TokenType::StructKw)) {

        auto decl = new (allocator.allocate<UnnamedStruct>()) UnnamedStruct("", parent_node, loc_single(token), specifier);
        annotate(decl);

        if(!consumeToken(TokenType::LBrace)) {
            error("expected a '{' for struct block");
            return decl;
        }

        parseContainerMembersInto(decl, allocator, allocator, AccessSpecifier::Public, false);

        if(!consumeToken(TokenType::RBrace)) {
            error("expected a closing bracket '}' for struct block");
            return decl;
        }
        auto id = consumeIdentifierOrKeyword();
        if(id) {
#ifdef LSP_BUILD
            id->linked = decl;
#endif
            decl->name = allocate_view(allocator, id->value);
        }
        return decl;
    } else {
        return nullptr;
    }

}

IfStatement* parseMemberIfStatement(Parser& parser, ASTAllocator& allocator, ASTAllocator& body_allocator, AccessSpecifier specifier);

ASTNode* parseAccessSpecifiedMemberStmt(Parser& parser, ASTAllocator& allocator, ASTAllocator& body_allocator, AccessSpecifier specifier, bool comptime) {
    if(parser.token->type == TokenType::Identifier &&
       parser.token->value == chem::string_view("linear")) {
        return parser.parseLinearModifiedTypeDecl(allocator, specifier);
    }
    switch(parser.token->type) {
        case TokenType::VarKw:
        case TokenType::ConstKw:
            return (ASTNode*) parser.parseStructMember(allocator, specifier);
        case TokenType::ComptimeKw:
            if(comptime) {
                parser.error("already inside comptime context");
            }
            parser.token++;
            if(parser.token->type == TokenType::LBrace) {
                return (ASTNode*) parser.parseComptimeBlockNoKw(allocator);
            } else {
                return parseAccessSpecifiedMemberStmt(parser, allocator, body_allocator, specifier, true);
            }
        case TokenType::AliasKw:
            return (ASTNode*) parser.parseAliasStatement(allocator, specifier);
        case TokenType::TypeKw:
            return (ASTNode*) parser.parseTypealiasStatement(allocator, specifier);
        case TokenType::StructKw:
            return parser.parseUnnamedStruct(allocator, specifier);
        case TokenType::UnionKw:
            return parser.parseUnnamedUnion(allocator, specifier);
        case TokenType::UnsafeKw:
            if((parser.token + 1)->type == TokenType::FuncKw ||
               (parser.token + 1)->type == TokenType::AsyncKw) {
                parser.token++;
                const auto fn = parser.parseFunctionStructureTokens(
                    allocator, body_allocator, specifier, false, comptime
                );
                mark_parsed_function_unsafe(fn);
                return fn;
            }
            if((parser.token + 1)->type == TokenType::ImplKw) {
                parser.token++;
                return parser.parseImplTokens(allocator, body_allocator, specifier, true);
            }
            return nullptr;
        case TokenType::FuncKw:
        case TokenType::AsyncKw:
            return parser.parseFunctionStructureTokens(allocator, body_allocator, specifier, false, comptime);
        default:
            return nullptr;
    }
}

ASTNode* parseMemberStmt(Parser& parser, ASTAllocator& allocator, ASTAllocator& body_allocator, AccessSpecifier specifier, bool comptime) {
    const auto tokenType = parser.token->type;
    if(tokenType == TokenType::Identifier &&
       parser.token->value == chem::string_view("linear")) {
        return parser.parseLinearModifiedTypeDecl(allocator, specifier);
    }
    switch(tokenType) {
        case TokenType::VarKw:
        case TokenType::ConstKw:
            return (ASTNode*) parser.parseStructMember(allocator, specifier);
        case TokenType::ComptimeKw:
            if(comptime) {
                parser.error("already inside comptime context");
            }
            parser.token++;
            if(parser.token->type == TokenType::LBrace) {
                return (ASTNode*) parser.parseComptimeBlockNoKw(allocator);
            } else {
                return parseAccessSpecifiedMemberStmt(parser, allocator, body_allocator, specifier, true);
            }
        case TokenType::AliasKw:
            return (ASTNode*) parser.parseAliasStatement(allocator, specifier);
        case TokenType::HashMacro:
            return parser.parseMacroNodeTopLevel(allocator, specifier, CBIFunctionType::ParseMacroMemberNode);
        case TokenType::IfKw:
            return (ASTNode*) parseMemberIfStatement(parser, allocator, body_allocator, specifier);
        case TokenType::TypeKw:
            return (ASTNode*) parser.parseTypealiasStatement(allocator, specifier);
        case TokenType::StructKw:{
            return parser.parseUnnamedStruct(allocator, specifier);
        }
        case TokenType::UnionKw:{
            return parser.parseUnnamedUnion(allocator, specifier);
        }
        case TokenType::UnsafeKw:
            if((parser.token + 1)->type == TokenType::FuncKw ||
               (parser.token + 1)->type == TokenType::AsyncKw) {
                parser.token++;
                const auto fn = parser.parseFunctionStructureTokens(
                    allocator, body_allocator, specifier, false, comptime
                );
                mark_parsed_function_unsafe(fn);
                return fn;
            }
            if((parser.token + 1)->type == TokenType::ImplKw) {
                parser.token++;
                return parser.parseImplTokens(allocator, body_allocator, specifier, true);
            }
            return nullptr;
        case TokenType::FuncKw:
        case TokenType::AsyncKw: {
            return parser.parseFunctionStructureTokens(allocator, body_allocator, specifier, false, comptime);
        }
        default:
            return nullptr;
    }
}

void Parser::parseContainerMembersInto(VariablesContainerBase* decl, ASTAllocator& allocator, ASTAllocator& body_allocator, AccessSpecifier specifier, bool comptime, bool impl) {
    auto& nodes = decl->get_parsed_nodes_container();
    do {
        const auto tokenType = token->type;
        switch(tokenType) {
            case TokenType::NewLine:
                token++;
                continue;
            case TokenType::ImplKw: {
                const auto node = parseImplTokens(allocator, body_allocator, specifier);
                if (node) {
                    nodes.emplace_back(node);
                } else {
                    error("couldn't parse impl declaration");
                }
                continue;
            }
            case TokenType::PublicKw:
            case TokenType::InternalKw:
            case TokenType::ProtectedKw:
            case TokenType::PrivateKw:
                token++;
                if(token->type == TokenType::ColonSym) {
                    token++;
                    specifier = get_specifier_from(tokenType);
                    continue;
                } else {
                    const auto member = parseAccessSpecifiedMemberStmt(*this, allocator, body_allocator, get_specifier_from(tokenType), comptime);
                    if(member) {
                        nodes.emplace_back(member);
                        consumeToken(TokenType::SemiColonSym);
                        continue;
                    } else {
                        error("expected a member declaration after access specifier");
                        return;
                    }
                }
            default:
                break;
        }
        auto member = parseMemberStmt(*this, allocator, body_allocator, specifier, comptime);
        if(member) {
            nodes.emplace_back(member);
            consumeToken(TokenType::SemiColonSym);
        } else if(!parseAnnotation(allocator)) {
            return;
        }
    } while(token->type != TokenType::RBrace);
}

void parseMultipleMemberStmts(Parser& parser, ASTAllocator& allocator, ASTAllocator& body_allocator, std::vector<ASTNode*>& nodes, AccessSpecifier specifier, bool comptime) {
    while(true) {
        parser.consumeNewLines();
        auto stmt = parseMemberStmt(parser, allocator, body_allocator, specifier, comptime);
        if(stmt) {
            nodes.emplace_back(stmt);
        } else {
            if(!parser.parseAnnotation(allocator)) {
                break;
            }
        }
        parser.consumeToken(TokenType::SemiColonSym);
    }
}

std::optional<Scope> parseMemberBraceBlockOrValueNode(Parser& parser, ASTAllocator& allocator, ASTAllocator& body_allocator, const std::string_view& forThing, AccessSpecifier specifier) {

    // whitespace and new lines
    parser.consumeNewLines();

    // starting brace
    auto lb = parser.consumeOfType(TokenType::LBrace);
    if (!lb) {
        auto nested_stmt = parseMemberStmt(parser, allocator, body_allocator, specifier, false);
        if (nested_stmt) {
            parser.consumeNewLines();
            if (parser.consumeToken(TokenType::SemiColonSym)) {
                parser.consumeNewLines();
            }
            return Scope{{nested_stmt}, parser.parent_node, nested_stmt->encoded_location()};
        }
        return std::nullopt;
    }

    Scope scope(parser.parent_node, 0);

    // multiple statements
    parseMultipleMemberStmts(parser, allocator, body_allocator, scope.nodes, specifier, false);

    // ending brace
    auto rb = parser.consumeOfType(TokenType::RBrace);
    if (!rb) {
        parser.error() << "expected a closing brace '}' for [" << forThing << "]";
        return scope;
    }

    scope.set_encoded_location(parser.loc(lb->position, rb->position));

    return scope;

}

std::optional<std::pair<Value*, Scope>> parseMemberIfExprAndBlock(Parser& parser, ASTAllocator& allocator, ASTAllocator& body_allocator, AccessSpecifier specifier) {

    auto lp = parser.consumeOfType(TokenType::LParen);
    if (!lp) {
        parser.error("expected a starting parenthesis ( when lexing a if block");
        return std::nullopt;
    }

    auto expr = parser.parseExpression(allocator);
    if(!expr) {
        parser.error("expected a conditional expression when lexing a if block");
        return std::nullopt;
    }

    parser.consumeNewLines();

    if (!parser.consumeToken(TokenType::RParen)) {
        parser.error("expected a ending parenthesis ) when lexing a if block");
        return std::pair { expr, Scope { parser.parent_node, parser.loc_single(lp) } };
    }

    auto blk = parseMemberBraceBlockOrValueNode(parser, allocator, body_allocator, "if", specifier);
    if(blk.has_value()) {
        return std::pair { expr, std::move(blk.value()) };
    } else {
        parser.error("expected a brace block when lexing a brace block");
        return std::pair { expr, Scope { parser.parent_node, parser.loc_single(lp) } };
    }

}

IfStatement* parseMemberIfStatement(Parser& parser, ASTAllocator& allocator, ASTAllocator& body_allocator, AccessSpecifier specifier) {

    auto& first = *parser.token;
    if(first.type != TokenType::IfKw) {
        return nullptr;
    }

    parser.token++;

    auto statement = new (allocator.allocate<IfStatement>()) IfStatement(nullptr, parser.parent_node, parser.loc_single(first));

    auto exprBlock = parseMemberIfExprAndBlock(parser, allocator, body_allocator, specifier);
    if(exprBlock.has_value()) {
        auto& exprBlockValue = exprBlock.value();
        statement->condition = exprBlockValue.first;
        statement->ifBody = std::move(exprBlockValue.second);
    } else {
        return statement;
    }

    // lex whitespace
    parser.consumeNewLines();

    // keep lexing else if blocks until last else appears
    while (parser.consumeToken(TokenType::ElseKw)) {
        parser.consumeNewLines();
        if(parser.consumeToken(TokenType::IfKw)) {
            auto exprBlock2 = parseMemberIfExprAndBlock(parser, allocator, body_allocator, specifier);
            if(exprBlock2.has_value()) {
                statement->elseIfs.emplace_back(std::move(exprBlock2.value()));
            } else {
                return statement;
            }
        } else {
            auto block = parseMemberBraceBlockOrValueNode(parser, allocator, body_allocator, "else", specifier);
            if(block.has_value()) {
                statement->elseBody = std::move(block.value());
            } else {
                parser.error("expected a brace block after the else while lexing an if statement");
                return statement;
            }
            return statement;
        }
    }

    return statement;

}

void Parser::markParsedDeclarationLinear(ASTNode* node) {
    if (node == nullptr) return;
    bool marked = false;
    switch (node->kind()) {
        case ASTNodeKind::StructDecl:
            node->as_struct_def_unsafe()->set_linear(true);
            marked = true;
            break;
        case ASTNodeKind::VariantDecl:
            node->as_variant_def_unsafe()->set_linear(true);
            marked = true;
            break;
        case ASTNodeKind::UnionDecl:
            node->as_union_def_unsafe()->set_linear(true);
            marked = true;
            break;
        case ASTNodeKind::GenericStructDecl:
            if (auto* g = node->as_gen_struct_def_unsafe(); g && g->master_impl) {
                g->master_impl->set_linear(true);
                marked = true;
            }
            break;
        case ASTNodeKind::GenericVariantDecl:
            if (auto* g = node->as_gen_variant_decl_unsafe(); g && g->master_impl) {
                g->master_impl->set_linear(true);
                marked = true;
            }
            break;
        case ASTNodeKind::GenericUnionDecl:
            if (auto* g = node->as_gen_union_decl_unsafe(); g && g->master_impl) {
                g->master_impl->set_linear(true);
                marked = true;
            }
            break;
        default:
            break;
    }
    if (marked) note_parsed_linear_declaration();
}

ASTNode* Parser::parseLinearModifiedTypeDecl(ASTAllocator& allocator, AccessSpecifier specifier) {
    if (token->type != TokenType::Identifier ||
        token->value != chem::string_view("linear")) {
        return nullptr;
    }
    token++; // consume contextual `linear`
    consumeNewLines();
    while (token->type == TokenType::Annotation) {
        if (!parseAnnotation(allocator)) break;
        consumeNewLines();
    }
    ASTNode* decl = nullptr;
    switch (token->type) {
        case TokenType::StructKw:
            decl = parseStructStructureTokens(allocator, specifier);
            break;
        case TokenType::VariantKw:
            decl = parseVariantStructureTokens(allocator, specifier);
            break;
        case TokenType::UnionKw:
            decl = parseUnionStructureTokens(allocator, specifier);
            break;
        case TokenType::EnumKw: {
            // Enum values are scalar integers with copy semantics; linear
            // enums are not supported in A1.22. Parse the declaration so the
            // diagnostic is attached to the modifier and fail closed.
            decl = parseEnumStructureTokens(allocator, specifier);
            error("SAFE-LINEAR-003: 'linear' is not supported on enum declarations "
                  "(linear modifier supports struct, variant and union declarations)");
            return decl;
        }
        default:
            error("SAFE-LINEAR-003: 'linear' modifier can only be applied to a type "
                  "declaration (struct, variant, union, or enum)");
            return nullptr;
    }
    markParsedDeclarationLinear(decl);
    return decl;
}

ASTNode* Parser::parseStructStructureTokens(ASTAllocator& allocator, AccessSpecifier specifier) {
    if(consumeToken(TokenType::StructKw)) {

        auto identifier = consumeIdentifierOrKeyword();
        if (!identifier) {
            error("expected a identifier as struct name");
            return nullptr;
        }

        const auto decl = new (allocator.allocate<StructDefinition>()) StructDefinition(loc_id(allocator, identifier), parent_node, loc_single(identifier), specifier);
        annotate(decl);

#ifdef LSP_BUILD
        identifier->linked = decl;
#endif

        ASTNode* final_decl = decl;

        auto prev_parent_node = parent_node;

        if(token->type == TokenType::LessThanSym) {

            const auto gen_decl = new(allocator.allocate<GenericStructDecl>()) GenericStructDecl(
                    decl, prev_parent_node, loc_single(identifier)
            );

            parent_node = gen_decl;

            parseGenericParametersList(allocator, gen_decl->generic_params, &gen_decl->lifetime_params);

            decl->generic_parent = gen_decl;

            final_decl = gen_decl;

        } else {

            parent_node = decl;

        }

        // parsing lifetime parameters
        while(token->type == TokenType::Lifetime) {
            const auto lifetime_tok = token;
            reject_legacy_lifetime(lifetime_tok, "struct lifetime parameter");
            token++;
            if(!decl->lifetime_params.empty()) {
                // the lifetime system tracks a single lifetime dependency per type
                // (used by types like string_view), so a second one is not supported
                error("a type can only declare a single lifetime parameter");
                continue;
            }
            decl->lifetime_params.emplace_back(allocate_view(allocator, lifetime_tok->value));
        }

        // parsing the inheritance list
        if(consumeToken(TokenType::ColonSym)) {
            do {
                consumeNewLines();
                auto in_spec = parseAccessSpecifier(AccessSpecifier::Public);
                auto type = parseTypeLoc(allocator);
                if(!type) {
                    return final_decl;
                }
                decl->inherited.emplace_back(type, in_spec);
            } while(consumeToken(TokenType::CommaSym));
        }

        if(token->type == TokenType::LParen) {
            // Tuple struct: `struct Point(int, int)`. The fields are positional
            // `_0`, `_1`, ... and a matching constructor is generated so the
            // existing `Point(1, 2)` call resolution works.
            token++;
            std::vector<TypeLoc> field_types;
            while(true) {
                consumeNewLines();
                if(token->type == TokenType::RParen) break;
                auto field_type = parseTypeLoc(allocator);
                if(!field_type) {
                    error("expected a type in tuple struct field list");
                    break;
                }
                field_types.push_back(field_type);
                if(consumeToken(TokenType::CommaSym)) continue;
                break;
            }
            if(!consumeToken(TokenType::RParen)) {
                error("expected ')' after tuple struct field list");
            }
            for(size_t i = 0; i < field_types.size(); i++) {
                std::string field_name = "_" + std::to_string(i);
                const auto name = allocate_view(allocator,
                    chem::string_view(field_name.data(), field_name.size()));
                auto* member = new (allocator.allocate<StructMember>()) StructMember(
                    name, field_types[i], nullptr, decl, field_types[i].getLocation(),
                    false, AccessSpecifier::Public);
                decl->insert_variable_no_check(member);
            }
            decl->set_tuple_struct(true);
            decl->set_direct_init(true);
            decl->create_tuple_struct_constructor(allocator, specifier);
            if(consumeToken(TokenType::LBrace)) {
                bool use_allocator = decl->is_body_retained();
                if(!use_allocator && final_decl->kind() == ASTNodeKind::GenericStructDecl) {
                    use_allocator = true;
                    decl->set_is_body_retained(true);
                }
                auto& body_allocator = use_allocator ? allocator : mod_allocator;
                parseContainerMembersInto(decl, allocator, body_allocator,
                                          AccessSpecifier::Public, false, true);
                if(!consumeToken(TokenType::RBrace)) {
                    error("expected a closing bracket '}' for tuple struct block");
                }
            }
            parent_node = prev_parent_node;
            return final_decl;
        }

        if(!consumeToken(TokenType::LBrace)) {
            error("expected a '{' for struct block");
            return final_decl;
        }

        bool use_allocator = false;
        if (decl->is_body_retained()) {
            use_allocator = true;
        } else if (final_decl->kind() == ASTNodeKind::GenericStructDecl) {
            use_allocator = true;
            decl->set_is_body_retained(true);
        }

        // bodies of functions will be allocated on the passed allocator only if
        // containing is a generic struct, otherwise we can allocate on mod_allocator
        auto& body_allocator = use_allocator ? allocator : mod_allocator;

        parseContainerMembersInto(decl, allocator, body_allocator, AccessSpecifier::Public, false, true);

        if(!consumeToken(TokenType::RBrace)) {
            error("expected a closing bracket '}' for struct block");
            return final_decl;
        }

        parent_node = prev_parent_node;

        return final_decl;

    } else {
        return nullptr;
    }
}