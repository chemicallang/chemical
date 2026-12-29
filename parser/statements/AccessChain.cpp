// Copyright (c) Chemical Language Foundation 2025.

//
// Created by Waqas Tahir on 26/02/2024.
//

#include "parser/Parser.h"
#include "ast/base/TypeBuilder.h"
#include "ast/values/BoolValue.h"
#include "ast/values/NullValue.h"
#include "ast/values/VariableIdentifier.h"
#include "ast/values/GenericInstIdentifier.h"
#include "ast/values/FunctionCall.h"
#include "ast/values/IndexOperator.h"
#include "ast/values/IntNumValue.h"
#include "ast/types/LinkedType.h"
#include "ast/types/GenericType.h"
#include "ast/values/StructValue.h"
#include "ast/types/LinkedValueType.h"
#include "ast/values/AccessChain.h"

#include "ast/values/AddrOfValue.h"
#include "ast/values/AwaitExpression.h"
#include "ast/values/ReferenceOfValue.h"
#include "ast/values/DereferenceValue.h"
#include "ast/values/SizeOfValue.h"

namespace {

/**
 * `move` is not a keyword token and `mut` is; both are accepted as ordinary
 * identifiers by consumeIdentifierOrKeyword in non-call contexts. Call-mode
 * markers are therefore recognised strictly contextually at the start of a
 * call argument.
 */
bool isCallModeMarkerToken(const Token* token) {
    if (!token) return false;
    return token->type == TokenType::MutKw ||
           (token->type == TokenType::Identifier &&
            token->value == chem::string_view("move"));
}

Token* skipCallModeNewLines(Token* token) {
    while (token && token->type == TokenType::NewLine) token++;
    return token;
}

/**
 * Token types that can begin an unambiguous marker operand. Postfix and
 * binary continuations (`.`, `::`, `[`, `(`, `{`, `<`, arithmetic/bitwise
 * operators, `as`/`is`/`in`, ...) are deliberately excluded so ordinary
 * expressions using identifiers named `move`/`mut` keep parsing unchanged.
 */
bool isCallModeOperandStart(TokenType type) {
    switch (type) {
        case TokenType::Identifier:
        case TokenType::TrueKw:
        case TokenType::FalseKw:
        case TokenType::NullKw:
        case TokenType::SelfKw:
        case TokenType::ThisKw:
        case TokenType::Number:
        case TokenType::Char:
        case TokenType::String:
        case TokenType::MultilineString:
        case TokenType::BacktickString:
        case TokenType::StringExprStart:
        case TokenType::UnsafeKw:
        case TokenType::ComptimeKw:
        case TokenType::SizeOfKw:
        case TokenType::AlignOfKw:
        case TokenType::OffsetOfKw:
        case TokenType::ZeroedKw:
        case TokenType::NewKw:
        case TokenType::AwaitKw:
        case TokenType::AsyncKw:
        case TokenType::MutKw:
        case TokenType::NotSym:
        case TokenType::BitNotSym:
            return true;
        default:
            return false;
    }
}

bool isCallModeMissingExpressionToken(TokenType type) {
    switch (type) {
        case TokenType::SemiColonSym:
        case TokenType::ColonSym:
        case TokenType::EqualSym:
        case TokenType::LambdaSym:
            return true;
        default:
            return false;
    }
}

bool isCallModeReferenceStart(Token* next) {
    if (!next || next->type != TokenType::AmpersandSym) return false;
    Token* after = next + 1;
    return after->type == TokenType::MutKw || after->type == TokenType::RawKw;
}

/**
 * Same-line lookahead for a marker-like sequence surviving into ordinary
 * value parsing. Newlines are not skipped because outside a call argument a
 * newline terminates the expression (`var move = 1` followed by `x` on the
 * next line is two statements, not a marker).
 */
bool isUnexpectedCallModeMarker(Token* token) {
    if (!isCallModeMarkerToken(token)) return false;
    Token* next = token + 1;
    if (isCallModeMarkerToken(next)) return true;
    if (isCallModeOperandStart(next->type)) return true;
    return isCallModeReferenceStart(next);
}

/**
 * Accepted call-mode targets are place expressions only: identifiers, field
 * access chains, indexing and dereferences. Literals, references, calls,
 * struct/array literals and compound expressions are rejected.
 */
bool isCallModePlaceTarget(Value* value) {
    if (!value) return false;
    switch (value->val_kind()) {
        case ValueKind::Identifier:
        case ValueKind::GenericInstIdentifier:
            return true;
        case ValueKind::AccessChain: {
            auto* chain = value->as_access_chain_unsafe();
            if (chain->values.empty()) return false;
            for (auto* item : chain->values) {
                if (!item) return false;
                const auto kind = item->val_kind();
                if (kind == ValueKind::Identifier || kind == ValueKind::GenericInstIdentifier) {
                    continue;
                }
                if (kind == ValueKind::IndexOperator || kind == ValueKind::DereferenceValue) {
                    if (!isCallModePlaceTarget(item)) return false;
                    continue;
                }
                // A function call or literal constructor in the chain is a
                // temporary/call result, not an existing place.
                return false;
            }
            return true;
        }
        case ValueKind::IndexOperator: {
            auto* op = value->as_index_op();
            return op && isCallModePlaceTarget(op->parent_val);
        }
        case ValueKind::DereferenceValue: {
            auto* deref = value->as_deref_value();
            return deref && isCallModePlaceTarget(deref->getValue());
        }
        default:
            return false;
    }
}

} // namespace

void Parser::reportCallModeError(Token* at, const char* code, const char* message) {
    if (suppress_errors) return;
    error(loc_single(at)).with_code(code) << message;
}

Value* Parser::parseCallArgumentValue(ASTAllocator& allocator) {
    consumeNewLines();
    if (isCallModeMarkerToken(token)) {
        Token* marker = token;
        Token* next = skipCallModeNewLines(marker + 1);

        // `mut *p` is lexically ambiguous with multiplication by an ordinary
        // identifier named `mut`; reject the marker attempt with a clear
        // diagnostic instead of guessing. `move *p` remains an ordinary
        // expression because `move` is a normal identifier.
        if (marker->type == TokenType::MutKw && next->type == TokenType::MultiplySym) {
            reportCallModeError(marker, "SAFE-CALLMODE-004",
                "ambiguous call-mode marker 'mut' before '*': could be "
                "multiplication by an identifier named 'mut'; write the "
                "expression without the marker or use a named place target");
            token = next;
            return parseExpressionOrArrayOrStruct(allocator);
        }

        const bool referenceTarget = isCallModeReferenceStart(next);
        if (isCallModeOperandStart(next->type) || referenceTarget) {
            if (isCallModeMarkerToken(next)) {
                reportCallModeError(marker, "SAFE-CALLMODE-003",
                    "duplicate or combined call-mode markers ('move mut', "
                    "'mut move', 'move move', 'mut mut') are not allowed; "
                    "use a single marker");
                token = next;
                while (isCallModeMarkerToken(token)) {
                    token++;
                    consumeNewLines();
                }
                if (isCallModeOperandStart(token->type) ||
                    token->type == TokenType::AmpersandSym) {
                    return parseExpressionOrArrayOrStruct(allocator);
                }
                return nullptr;
            }

            token++;
            consumeNewLines();
            auto expr = parseExpressionOrArrayOrStruct(allocator);
            if (!expr) {
                reportCallModeError(marker, "SAFE-CALLMODE-002",
                    "expected an expression after the call-mode marker "
                    "('move' or 'mut')");
                return nullptr;
            }
            if (!isCallModePlaceTarget(expr)) {
                reportCallModeError(marker, "SAFE-CALLMODE-004",
                    "call-mode marker ('move' or 'mut') requires a simple place "
                    "target (variable, field, index, or dereference); literals, "
                    "constants, references, call results and compound "
                    "expressions are not supported");
            }
            return expr;
        }

        if (isCallModeMissingExpressionToken(next->type)) {
            reportCallModeError(marker, "SAFE-CALLMODE-002",
                "expected an expression after the call-mode marker "
                "('move' or 'mut')");
            token++;
            consumeNewLines();
            return nullptr;
        }
    }
    return parseExpressionOrArrayOrStruct(allocator);
}

Value* Parser::parseAccessChainOrKwValue(ASTAllocator& allocator, bool parseStruct) {
    switch(token->type) {
        case TokenType::NullKw: {
            const auto t = token;
            token++;
            return new(allocator.allocate<NullValue>()) NullValue(typeBuilder.getNullPtrType(), loc_single(t));
        }
        case TokenType::TrueKw: {
            const auto t = token;
            token++;
            return new(allocator.allocate<BoolValue>()) BoolValue(true, typeBuilder.getBoolType(), loc_single(t));
        }
        case TokenType::FalseKw: {
            const auto t = token;
            token++;
            return new(allocator.allocate<BoolValue>()) BoolValue(false, typeBuilder.getBoolType(), loc_single(t));
        }
        default:
            return parseAccessChain(allocator, parseStruct);
    }
}

void Parser::parseAccessChain(ASTAllocator& allocator, std::vector<Value*>& values) {

    if (isUnexpectedCallModeMarker(token)) {
        Token* marker = token;
        reportCallModeError(marker, "SAFE-CALLMODE-001",
            "call-mode marker ('move' or 'mut') is only allowed at the start "
            "of a call argument expression");
        token++;
        while (isCallModeMarkerToken(token)) {
            reportCallModeError(token, "SAFE-CALLMODE-003",
                "duplicate or combined call-mode markers ('move mut', "
                "'mut move', 'move move', 'mut mut') are not allowed; use a "
                "single marker");
            token++;
        }
    }

    auto id = consumeIdentifierOrKeyword();
    if(id == nullptr) {
        return;
    }

    auto identifier = new (allocator.allocate<VariableIdentifier>()) VariableIdentifier(allocate_view(allocator, id->value), loc_single(id));
    values.emplace_back(identifier);

#ifdef LSP_BUILD
    id->linked = identifier;
#endif

    // ignore the returned struct value
    parseAccessChainAfterId(allocator, values, id->position);

}

Value* Parser::singlify_chain(AccessChain* chain) {
    if(chain->values.size() == 1) {
        return chain->values.back();
    } else {
        return chain;
    }
}

Value* Parser::parseAccessChain(ASTAllocator& allocator, bool parseStruct) {

    if (isUnexpectedCallModeMarker(token)) {
        Token* marker = token;
        reportCallModeError(marker, "SAFE-CALLMODE-001",
            "call-mode marker ('move' or 'mut') is only allowed at the start "
            "of a call argument expression");
        token++;
        while (isCallModeMarkerToken(token)) {
            reportCallModeError(token, "SAFE-CALLMODE-003",
                "duplicate or combined call-mode markers ('move mut', "
                "'mut move', 'move move', 'mut mut') are not allowed; use a "
                "single marker");
            token++;
        }
        return parseAccessChain(allocator, parseStruct);
    }

    auto id = consumeIdentifierOrKeyword();
    if(id == nullptr) {
        return nullptr;
    }

    auto chain = new (allocator.allocate<AccessChain>()) AccessChain(loc_single(id));
    auto identifier = new (allocator.allocate<VariableIdentifier>()) VariableIdentifier(allocate_view(allocator, id->value), loc_single(id));
    chain->values.emplace_back(identifier);

#ifdef LSP_BUILD
    id->linked = identifier;
#endif

    const auto structVal = parseAccessChainAfterId(allocator, chain->values, id->position, parseStruct);

    // TODO: use singlify chain here, this causes a bug in the c translation
    //  that bug must be fixed, so C output is same with and without access chain wrap
    return structVal ? structVal : chain;

}

Value* Parser::parseReferenceOfValue(ASTAllocator& allocator) {
    auto token1 = consumeOfType(TokenType::AmpersandSym);
    if (token1) {
        const auto is_raw = consumeToken(TokenType::RawKw);
        const auto is_mutable = consumeToken(TokenType::MutKw);
        // TODO: this further allows parsing addr of, we shouldn't do that
        //  syntax like && would become possible
        auto chain = parseAccessChainOrValueNoAfter(allocator, true);
        if (chain) {
            if (is_raw) {
                const auto ptrType = new (allocator.allocate<PointerType>()) PointerType(nullptr, is_mutable);
                return new(allocator.allocate<AddrOfValue>()) AddrOfValue(chain, is_mutable, ptrType, loc_single(token1));
            }
            const auto refType = new (allocator.allocate<ReferenceType>()) ReferenceType(nullptr, is_mutable);
            return new(allocator.allocate<ReferenceOfValue>()) ReferenceOfValue(chain, is_mutable, refType, loc_single(token1));
        } else {
            unexpected_error("expected a value after '&' for reference of");
            return nullptr;
        }
    } else {
        return nullptr;
    }
}

DereferenceValue* Parser::parseDereferenceValue(ASTAllocator& allocator) {
    auto token2 = consumeOfType(TokenType::MultiplySym);
    if (token2) {
        auto chain = parseAccessChainOrAddrOf(allocator, false);
        if (chain) {
            return new(allocator.allocate<DereferenceValue>()) DereferenceValue(chain, loc_single(token2));
        } else {
            const auto expr = parseParenExpression(allocator);
            if(expr) {
                return new(allocator.allocate<DereferenceValue>()) DereferenceValue(expr, loc_single(token2));
            } else {
                unexpected_error("expected a value after '*' for dereference");
                return nullptr;
            }
        }
    } else {
        return nullptr;
    }
}

Value* Parser::parseLhsValue(ASTAllocator& allocator) {
    switch (token->type) {
        case TokenType::MultiplySym:
            return (Value*) parseDereferenceValue(allocator);
        case TokenType::NullKw: {
            const auto t = token;
            token++;
            return new(allocator.allocate<NullValue>()) NullValue(typeBuilder.getNullPtrType(), loc_single(t));
        }
        case TokenType::TrueKw: {
            const auto t = token;
            token++;
            return new(allocator.allocate<BoolValue>()) BoolValue(true, typeBuilder.getBoolType(), loc_single(t));
        }
        case TokenType::FalseKw: {
            const auto t = token;
            token++;
            return new(allocator.allocate<BoolValue>()) BoolValue(false, typeBuilder.getBoolType(), loc_single(t));
        }
        case TokenType::UnsafeKw: {
            token++;
            return parseUnsafeValue(allocator);
        }
        case TokenType::ComptimeKw: {
            token++;
            return parseComptimeValue(allocator);
        }
        case TokenType::AwaitKw: {
            error("cannot assign to an await expression");
            return nullptr;
        }
        default:
            return nullptr;
    }
}

Value* Parser::parseAccessChainOrAddrOf(ASTAllocator& allocator, bool parseStruct) {
    switch (token->type) {
        case TokenType::AmpersandSym:
            return parseReferenceOfValue(allocator);
        case TokenType::MultiplySym:
            return (Value*) parseDereferenceValue(allocator);
        case TokenType::DoublePlusSym:
            return parsePreIncDecValue(allocator, true);
        case TokenType::DoubleMinusSym:
            return parsePreIncDecValue(allocator, false);
        case TokenType::NullKw: {
            const auto t = token;
            token++;
            return new(allocator.allocate<NullValue>()) NullValue(typeBuilder.getNullPtrType(), loc_single(t));
        }
        case TokenType::TrueKw: {
            const auto t = token;
            token++;
            return new(allocator.allocate<BoolValue>()) BoolValue(true, typeBuilder.getBoolType(), loc_single(t));
        }
        case TokenType::FalseKw: {
            const auto t = token;
            token++;
            return new(allocator.allocate<BoolValue>()) BoolValue(false, typeBuilder.getBoolType(), loc_single(t));
        }
        case TokenType::UnsafeKw: {
            token++;
            return parseUnsafeValue(allocator);
        }
        case TokenType::ComptimeKw: {
            token++;
            return parseComptimeValue(allocator);
        }
        case TokenType::SizeOfKw: {
            token++;
            return parseSizeOfValue(allocator);
        }
        case TokenType::AlignOfKw: {
            token++;
            return parseAlignOfValue(allocator);
        }
        case TokenType::OffsetOfKw: {
            token++;
            return parseOffsetOfValue(allocator);
        }
        case TokenType::DynKw: {
            token++;
            return parseDynamicValue(allocator);
        }
        case TokenType::ZeroedKw: {
            token++;
            return parseZeroedValue(allocator);
        }
        case TokenType::AwaitKw:
        case TokenType::AsyncKw:
            // `async::` / `await::` are namespace-qualified names
            if((token + 1)->type == TokenType::DoubleColonSym) {
                return (Value*) parseAccessChain(allocator, parseStruct);
            }
            if(token->type == TokenType::AwaitKw) {
                return (Value*) parseAwaitValue(allocator);
            }
            return (Value*) parseAsyncClosureValue(allocator);
        case TokenType::StructKw: {
            auto& t = *token;
            token++;
            const auto value = (Value*) parseStructValue(allocator, nullptr, t.position);
            if(!value) {
                unexpected_error("expected '{' after the struct keyword for unnamed struct value");
            }
#ifdef LSP_BUILD
            t.linked = value;
#endif
            return value;
        }
        default:
            return (Value*) parseAccessChain(allocator, parseStruct);
    }
}

Value* Parser::parseAccessChainRecursive(ASTAllocator& allocator, std::vector<Value*>& values, Position& start, bool parseStruct) {
    auto id = parseVariableIdentifier(allocator);
    if(id) {
        values.emplace_back(id);
    } else {
        return nullptr;
    }
    return parseAccessChainAfterId(allocator, values, start, parseStruct);
}

Value* take_parent(ASTAllocator& allocator, std::vector<Value*>& values, SourceLocation location) {
    if(values.size() == 1) {
        const auto parent_val = values.back();
        values.pop_back();
        return parent_val;
    } else {
        return new (allocator.allocate<AccessChain>()) AccessChain(std::move(values), location);
    }
}

FunctionCall* Parser::parseFunctionCall(ASTAllocator& allocator, std::vector<Value*>& values) {
    auto& lParenTok = *token;
    if(lParenTok.type == TokenType::LParen) {
        const auto location = loc_single(lParenTok);
        auto call = new (allocator.allocate<FunctionCall>()) FunctionCall(take_parent(allocator, values, location), location);
        token++;
        do {
            consumeNewLines();
            auto expr = parseCallArgumentValue(allocator);
            if(expr) {
                call->values.emplace_back(expr);
            } else {
                break;
            }
        } while (consumeToken(TokenType::CommaSym));
        consumeNewLines();
        if (!consumeToken(TokenType::RParen)) {
            unexpected_error("expected a ')' for a function call, after starting '('");
            return call;
        }
        return call;
    } else {
        return nullptr;
    }
}
void Parser::parseGenericArgsListNoStart(std::vector<TypeLoc>& outArgs, ASTAllocator& allocator, std::vector<chem::string_view>* lifetime_args) {
    do {
        if (token->type == TokenType::Lifetime) {
            reject_legacy_lifetime(token, "generic lifetime argument");
            if (lifetime_args != nullptr) {
                lifetime_args->emplace_back(allocate_view(allocator, token->value));
            }
            token++;
            continue;
        }
        auto type = parseTypeLoc(allocator);
        if (type) {
            outArgs.emplace_back(type);
        } else {
            break;
        }
    } while(consumeToken(TokenType::CommaSym));
    if (!consumeGenericClose()) {
        unexpected_error("expected a '>' for generic list in function call");
    }
}

LinkedType* Parser::ref_type_from(ASTAllocator& allocator, std::vector<Value*>& values) {
    if(values.size() == 1 && values.back()->kind() == ValueKind::Identifier) {
        auto val = values.back()->as_identifier_unsafe();
        return new (allocator.allocate<NamedLinkedType>()) NamedLinkedType(allocate_view(allocator, val->value));
    } else {
        const auto loc = values.front()->encoded_location();
        const auto chain = new (allocator.allocate<AccessChain>()) AccessChain(std::move(values), loc);
        return new (allocator.allocate<LinkedValueType>()) LinkedValueType(chain);
    }
}

Value* Parser::parseAccessChainAfterId(ASTAllocator& allocator, std::vector<Value*>& values, Position& start, bool parseStruct, bool parseGenList) {

    // consume access chain values
    while(true) {

        switch(token->type) {
            case TokenType::DoubleColonSym: {
                // set previous identifier is_ns
                auto lastId = values.back();
                auto last_id = lastId->as_identifier();
                if (last_id) {
                    last_id->is_ns = true;
                } else {
                    error("double colon '::' after unknown value");
                }
                break;
            }
            case TokenType::DotSym:
                break;
            default:
                goto end_loop;

        }

        const bool was_dot = token->type == TokenType::DotSym;
        token++;

        if(was_dot && token->type == TokenType::Number) {
            auto* number = token;
            token++;
            std::string field_name = "_";
            field_name.append(number->value.data(), number->value.size());
            const auto name = allocate_view(allocator,
                chem::string_view(field_name.data(), field_name.size()));
            values.emplace_back(
                new (allocator.allocate<VariableIdentifier>()) VariableIdentifier(name, loc_single(number))
            );
            continue;
        }

        auto next_id = consumeIdentifierOrKeyword();
        if(next_id) {
            values.emplace_back(
                    new (allocator.allocate<VariableIdentifier>()) VariableIdentifier(allocate_view(allocator, next_id->value), loc_single(next_id))
            );
        } else {
            error("expected an identifier after '.' or '::'");
            break;
        }

    }

    end_loop:

    // generic list -> struct/call
    // struct
    // index op -> recursive chain
    // function call -> recursive chain
    switch(token->type) {
        case TokenType::LBrace:
            if(parseStruct) {
                return parseStructValue(allocator, ref_type_from(allocator, values), start);
            } else {
                error("unexpected l-brace, struct value not expected");
            }
            break;
        case TokenType::LBracket: {
            const auto location = loc_single(token);
            token++;

            // `view[start..end]` is parsed as `view.subview(start, end)`.
            // The range is only meaningful for slice/string views; ordinary
            // containers use the normal index path below.
            Value* index_expr = nullptr;
            if(token->type == TokenType::DotDotSym) {
                error("REMOVED-006: range slicing syntax is not supported; use "
                      "view.subview(start, end)");
                index_expr = new (allocator.allocate<IntNumValue>()) IntNumValue(
                    0, typeBuilder.getUIntType(), location);
            } else {
                index_expr = parseExpression(allocator);
                if (!index_expr) {
                    error("expected an expression in indexing operators for access chain");
                    return nullptr;
                }
            }
            if(token->type == TokenType::DotDotSym) {
                error("REMOVED-006: range slicing syntax is not supported; use "
                      "view.subview(start, end)");
                token++;
                Value* end_expr = nullptr;
                if(token->type == TokenType::RBracket) {
                    // `view[start..]` / `view[..]`: end is `view.size()`.
                    std::vector<Value*> size_chain = values;
                    size_chain.emplace_back(new (allocator.allocate<VariableIdentifier>())
                        VariableIdentifier(allocate_view(allocator, chem::string_view("size")), location));
                    auto* size_receiver = take_parent(allocator, size_chain, location);
                    end_expr = new (allocator.allocate<FunctionCall>()) FunctionCall(size_receiver, location);
                } else {
                    end_expr = parseExpression(allocator);
                }
                if (!end_expr) {
                    error("expected an end expression after '..' in slice range");
                    return nullptr;
                }
                std::vector<Value*> subview_chain = values;
                subview_chain.emplace_back(new (allocator.allocate<VariableIdentifier>())
                    VariableIdentifier(allocate_view(allocator, chem::string_view("subview")), location));
                auto* receiver = take_parent(allocator, subview_chain, location);
                auto* call = new (allocator.allocate<FunctionCall>()) FunctionCall(receiver, location);
                call->values.push_back(index_expr);
                call->values.push_back(end_expr);
                if (!consumeToken(TokenType::RBracket)) {
                    error("expected a closing bracket ] after slice range");
                    return nullptr;
                }
                values.clear();
                values.push_back(call);
                return parseAccessChainAfterId(allocator, values, start, false, false);
            }

            auto indexOp = new(allocator.allocate<IndexOperator>()) IndexOperator(take_parent(allocator, values, location), location);
            values.emplace_back(indexOp);
            indexOp->idx = index_expr;
            if (!consumeToken(TokenType::RBracket)) {
                error("expected a closing bracket ] in access chain");
                return nullptr;
            }
            // parse recursive access chain
            return parseAccessChainAfterId(allocator, values, start, false, false);
        }
        case TokenType::LParen: {
            auto call = parseFunctionCall(allocator, values);
            values.emplace_back(call);
            // parse access chain recursive
            return parseAccessChainAfterId(allocator, values, start, false, false);
        }
        case TokenType::LessThanSym:
            if(parseGenList && isGenericEndAhead()) {
                // generic list detected
                std::vector<TypeLoc> genArgs;
                std::vector<chem::string_view> genLifetimes;
                consumeAny(); // consume the less than symbol
                parseGenericArgsListNoStart(genArgs, allocator, &genLifetimes);
                // generic list -> struct/call
                switch(token->type) {
                    case TokenType::LBrace:
                        if(parseStruct) {
                            const auto ref_type = ref_type_from(allocator, values);
                            const auto gen_type = new (allocator.allocate<GenericType>()) GenericType(ref_type, std::move(genArgs), std::move(genLifetimes));
                            return parseStructValue(allocator, gen_type, start);
                        } else {
                            error("unexpected l-brace, struct value not expected");
                        }
                        break;
                    case TokenType::LParen: {
                        auto call = parseFunctionCall(allocator, values);
                        call->generic_list = std::move(genArgs);
                        values.emplace_back(call);
                        return parseAccessChainAfterId(allocator, values, start, false, false);
                    }
                    default:
                        // `ident<...>` used as a value (not a call or struct value): the
                        // generic arguments belong to the last identifier, which becomes a
                        // reference to a generic function instantiation `ident<int>`.
                        // the identifier is rebuilt as a GenericInstIdentifier, which only
                        // adds the arguments on top of the identifier state, so plain
                        // identifiers don't carry a vector around
                        if(!values.empty() && values.back()->kind() == ValueKind::Identifier) {
                            const auto last_id = values.back()->as_identifier_unsafe();
                            values.back() = new (allocator.allocate<GenericInstIdentifier>()) GenericInstIdentifier(
                                last_id->value,
                                last_id->getType(),
                                last_id->encoded_location(),
                                last_id->is_ns,
                                std::move(genArgs)
                            );
                            // `Type<Args>.member(...)` / `Type<Args>::member`: the
                            // arguments apply to the container, and the chain
                            // continues with the member. Without continuing here the
                            // `.member` part was never parsed (parser error), and a
                            // bare `Type<Args>` value could not be a static target.
                            return parseAccessChainAfterId(allocator, values, start, false, false);
                        } else {
                            error("generic arguments are only supported on a function reference or call");
                        }
                        break;
                }
            } else {
                // less than operator x::y.z < 123
                break;
            }
        default:
            break;
    }

    return nullptr;

}