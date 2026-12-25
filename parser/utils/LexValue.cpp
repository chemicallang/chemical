// Copyright (c) Chemical Language Foundation 2025.

//
// Created by Waqas Tahir on 24/02/2024.
//

#include "parser/Parser.h"
#include "ast/base/TypeBuilder.h"
#include "ast/values/IntNumValue.h"
#include "ast/values/StringValue.h"
#include <cstdlib>
#include "utils/StringHelpers.h"
#include "ast/values/NullValue.h"
#include "ast/values/BoolValue.h"
#include "ast/values/NewTypedValue.h"
#include "ast/values/NewValue.h"
#include "ast/values/PlacementNewValue.h"
#include "ast/statements/PlacementNewNode.h"
#include "ast/values/IncDecValue.h"
#include "ast/values/FloatValue.h"
#include "ast/values/DoubleValue.h"
#include "ast/values/VariableIdentifier.h"
#include "ast/values/DynamicValue.h"
#include "ast/values/ArrayValue.h"
#include "ast/values/LambdaFunction.h"
#include "ast/values/CastedValue.h"
#include "ast/values/IsValue.h"
#include "ast/values/ValueNode.h"
#include "ast/structures/If.h"
#include "ast/statements/SwitchStatement.h"
#include "ast/structures/LoopBlock.h"
#include "parse_num.h"
#include "ast/statements/IncDecNode.h"
#include "ast/values/ComptimeValue.h"
#include "ast/values/UnsafeValue.h"
#include "ast/values/AwaitExpression.h"
#include "ast/values/SizeOfValue.h"
#include "ast/values/AlignOfValue.h"
#include "ast/values/OffsetOfValue.h"
#include "ast/values/ZeroedValue.h"
#include "ast/values/InValue.h"
#include "ast/types/LinkedType.h"
#include "ast/types/GenericType.h"
#include "ast/types/LinkedValueType.h"
#include "ast/types/RuntimeType.h"
#include "ast/values/FunctionCall.h"
#include "ast/values/AccessChain.h"
#include "ast/values/AddrOfValue.h"
#include "preprocess/2c/BufferedWriter.h"
#include "ast/values/ExpressiveString.h"

bool is_escaped_self(char self) {
    switch(self) {
        case '\\':
        case '\'':
        case '"':
            return true;
        default:
            return false;
    }
}

static inline int hex_digit_to_int(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

static inline void append_utf8(BufferedWriter& str, uint32_t cp) {
    if (cp < 0x80) {
        str.append_char(static_cast<char>(cp));
    } else if (cp < 0x800) {
        str.append_char(static_cast<char>(0xC0 | (cp >> 6)));
        str.append_char(static_cast<char>(0x80 | (cp & 0x3F)));
    } else if (cp < 0x10000) {
        str.append_char(static_cast<char>(0xE0 | (cp >> 12)));
        str.append_char(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
        str.append_char(static_cast<char>(0x80 | (cp & 0x3F)));
    } else {
        str.append_char(static_cast<char>(0xF0 | (cp >> 18)));
        str.append_char(static_cast<char>(0x80 | ((cp >> 12) & 0x3F)));
        str.append_char(static_cast<char>(0x80 | ((cp >> 6) & 0x3F)));
        str.append_char(static_cast<char>(0x80 | (cp & 0x3F)));
    }
}

bool read_escapable_char(const char** currentPtrPtr, const char* end, ScratchString<128>& str) {

    // load the current character
    const auto currentPtr = *currentPtrPtr;
    const char current = *currentPtr;

    // set next to current character
    *currentPtrPtr = currentPtr + 1;

    if(current == 'x') {
        // load next
        auto nextPtr = currentPtr + 1;
        if(nextPtr == end) return false;
        const auto next = *nextPtr;

        // load next next
        auto nextNextPtr = nextPtr + 1;
        if(nextNextPtr == end) return false;

        const auto nextNext = *nextNextPtr;
        const int h1 = hex_digit_to_int(next);
        const int h2 = hex_digit_to_int(nextNext);

        if(h1 != -1 && h2 != -1) {
            // set current ptr next to \xNN|
            *currentPtrPtr = nextNextPtr + 1;
            str.append_char((char)((h1 << 4) | h2));
            return true;
        } else {
            str.append_char(current);
            return false;
        }
    } else if (current == 'u') {
        auto nextPtr = currentPtr + 1;
        if (nextPtr == end) return false;
        if (*nextPtr == '{') {
            nextPtr++;
            uint32_t codepoint = 0;
            bool found = false;
            while (nextPtr != end && *nextPtr != '}') {
                int h = hex_digit_to_int(*nextPtr);
                if (h == -1) break;
                codepoint = (codepoint << 4) | h;
                nextPtr++;
                found = true;
            }
            if (!found || nextPtr == end || *nextPtr != '}') return false;
            append_utf8(str, codepoint);
            *currentPtrPtr = nextPtr + 1;
            return true;
        } else {
            uint32_t codepoint = 0;
            for (int i = 0; i < 4; i++) {
                if (nextPtr == end) return false;
                int h = hex_digit_to_int(*nextPtr);
                if (h == -1) return false;
                codepoint = (codepoint << 4) | h;
                nextPtr++;
            }
            append_utf8(str, codepoint);
            *currentPtrPtr = nextPtr;
            return true;
        }
    } else {
        const auto next = escaped_char(current);
        str.append_char(next);
        return next != current || is_escaped_self(next);
    }
}

// returns whether the escape sequence is known or not
// if unknown reads it into the string without escaping it
chem::string_view escaped_view(ASTAllocator& allocator, BasicParser& parser, const chem::string_view& value) {
    ScratchString<128> str;

    // start and end
    auto currentPtr = value.data();
    auto end = value.data() + value.size();

    while(currentPtr != end) {
        const auto current = *currentPtr;
        if(current == '\\') {
            currentPtr++;
            if(currentPtr == end) {
                parser.error("no character after backslash for escape sequence");
                break;
            } else {
                if (!read_escapable_char(&currentPtr, end, str)) {
                    parser.error("invalid escape sequence");
                }
            }
        } else {
            str.append_char(current);
            currentPtr++;
        }
    }

    return parser.allocate_view(allocator, str.to_chem_view());

}

void parseStringExpr(Parser& parser, ASTAllocator& allocator, ExpressiveString* str) {
    while(true) {
        auto& t = *parser.token;
        if(t.type == TokenType::StringExprStart) {
            parser.token++;
            const auto expr = parser.parseExpression(allocator, true);
            chem::string_view spec;
            if(parser.token->type == TokenType::FormatSpec) {
                // token text points into the source buffer, which does not
                // outlive parsing: the spec is read again during lowering
                spec = parser.allocate_view(allocator, parser.token->value);
                parser.token++;
            }
            if(expr) {
                str->values.emplace_back(expr);
                str->specs.emplace_back(spec);
            } else {
                parser.error("expected expression between the braces");
            }
            if(parser.token->type == TokenType::StringExprEnd) {
                continue;
            } else {
                parser.error("expected '}' for ending the expression inside string");
            }
        } else if(t.type == TokenType::StringExprEnd) {
            if(t.value.size() > 1) {
                // skipping the first r-brace
                chem::string_view view(t.value.data() + 1, t.value.size() - 1);
                str->values.emplace_back(
                        new(allocator.allocate<StringValue>()) StringValue(escaped_view(allocator, parser, view), parser.typeBuilder.getStringType(), parser.loc_single(t))
                );
                str->specs.emplace_back(chem::string_view());
            }
        } else {
            break;
        }
        parser.token++;
    }
}

ExpressiveString* Parser::parseExpressiveString(ASTAllocator& allocator) {
    auto& parser = *this;
    auto& f = *parser.token;
    if(f.type == TokenType::BacktickString) {
        parser.token++;
        auto allocated = escaped_view(allocator, parser, f.value);
        auto& next = *parser.token;
        const auto str = new (allocator.allocate<ExpressiveString>()) ExpressiveString(parser.typeBuilder.getExprStrType(), parser.loc_single(f));
        str->values.emplace_back(
                new (allocator.allocate<StringValue>()) StringValue(allocated, parser.typeBuilder.getStringType(), parser.loc_single(f))
        );
        str->specs.emplace_back(chem::string_view());
        parseStringExpr(parser, allocator, str);
        return str;
    } else if(f.type == TokenType::StringExprStart) {
        const auto str = new (allocator.allocate<ExpressiveString>()) ExpressiveString(parser.typeBuilder.getExprStrType(), parser.loc_single(f));
        parseStringExpr(parser, allocator, str);
        return str;
    } else {
        return nullptr;
    }
}

Value* Parser::parseCharValue(ASTAllocator& allocator) {
    auto& t = *token;
    if(t.type == TokenType::Char) {
        // consume the token
        token++;
        // the value will contain single quotes around it
        auto escaped = escaped_view(allocator, *this, t.value);
        if (escaped.empty()) {
             return new (allocator.allocate<IntNumValue>()) IntNumValue('\0', typeBuilder.getCharType(), loc_single(t));
        }
        
        // decode first codepoint from escaped
        const unsigned char* p = reinterpret_cast<const unsigned char*>(escaped.data());
        uint32_t cp = 0;
        size_t len = 0;
        if (p[0] < 0x80) {
            cp = p[0];
            len = 1;
        } else if ((p[0] & 0xE0) == 0xC0 && escaped.size() >= 2) {
            cp = ((p[0] & 0x1F) << 6) | (p[1] & 0x3F);
            len = 2;
        } else if ((p[0] & 0xF0) == 0xE0 && escaped.size() >= 3) {
            cp = ((p[0] & 0x0F) << 12) | ((p[1] & 0x3F) << 6) | (p[2] & 0x3F);
            len = 3;
        } else if ((p[0] & 0xF8) == 0xF0 && escaped.size() >= 4) {
            cp = ((p[0] & 0x07) << 18) | ((p[1] & 0x3F) << 12) | ((p[2] & 0x3F) << 6) | (p[3] & 0x3F);
            len = 4;
        } else {
            cp = p[0];
            len = 1;
        }

        if (len != escaped.size()) {
            error("multi-character char literal is not allowed (unless it's a single UTF-8 codepoint)");
        }
        
        return new (allocator.allocate<IntNumValue>()) IntNumValue(cp, typeBuilder.getCharType(), loc_single(t));
    } else {
        return nullptr;
    }
}

std::optional<chem::string_view> BasicParser::parseString(ASTAllocator& allocator) {
    auto& t = *token;
    switch(t.type) {
        case TokenType::String:
            token++;
            return escaped_view(allocator, *this, t.value);
        case TokenType::MultilineString:
            token++;
            return allocate_view(allocator, t.value);
        default:
            return std::nullopt;
    }
}

StringValue* Parser::parseStringValue(ASTAllocator& allocator) {
    auto& t = *token;
    switch(t.type) {
        case TokenType::String:{
            auto& f = *token;
            token++;
            auto escaped = escaped_view(allocator, *this, f.value);
            auto& next = *token;
            return new (allocator.allocate<StringValue>()) StringValue(escaped, typeBuilder.getStringType(), loc_single(f));
        }
        case TokenType::MultilineString:
            token++;
            return new (allocator.allocate<StringValue>()) StringValue(allocate_view(allocator, t.value), typeBuilder.getStringType(), loc_single(t));
        default:
            return nullptr;
    }
}

Value* Parser::parseNumberValue(ASTAllocator& allocator) {
    if(token->type == TokenType::Number) {
        // we take the mutable value of the token
        // every change we make to the token's value, we revert that change back
        // to keep the token value legitimate
        auto& value = token->value;
        const auto result = convert_number_to_value(allocator, typeBuilder, const_cast<char*>(value.data()), value.size(), is64Bit, loc_single(token));
        if(!result.error.empty()) {
            error(chem::string_view(result.error), token->position);
        }
        token++;
        return result.result;
    } else {
        return nullptr;
    }
}

VariableIdentifier* Parser::parseVariableIdentifier(ASTAllocator& allocator) {
    auto id = consumeIdentifierOrKeyword();
    if(id) {
        const auto varId = new (allocator.allocate<VariableIdentifier>()) VariableIdentifier(allocate_view(allocator, id->value), loc_single(id));
#ifdef LSP_BUILD
        id->linked = varId;
#endif
        return varId;
    } else {
        return nullptr;
    }
}

Value* Parser::parseArrayInit(ASTAllocator& allocator) {
    auto token1 = consumeOfType(TokenType::LBracket);
    if(!token1){
        return nullptr;
    }
    auto arrayValue = new (allocator.allocate<ArrayValue>()) ArrayValue(nullptr, loc(token1, token), allocator);
    do {
        consumeNewLines();
        auto expr = parseExpressionOrArrayOrStruct(allocator);
        if(expr) {
            arrayValue->values.emplace_back(expr);
        } else {
            break;
        }
        consumeNewLines();
    } while (consumeToken(TokenType::CommaSym));
    if (!consumeToken(TokenType::RBracket)) {
        unexpected_error("expected a ']' for an array");
        return arrayValue;
    }
    arrayValue->getType()->set_array_size(arrayValue->array_size());
    return arrayValue;
}

inline NamedLinkedType* named_linked_type(Parser& parser, ASTAllocator& allocator, Token* id) {
    // type for the first identifier
    auto idType = new(allocator.allocate<NamedLinkedType>()) NamedLinkedType(parser.allocate_view(allocator, id->value));
#ifdef LSP_BUILD
    id->linked = idType;
#endif
    return idType;
}

/**
 * var x0 = new a <-- type
 * var x1 = new a<> <-- type
 * var x2 = new a<>() <-- value
 * var x3 = new a<>{} <-- struct value
 * var y = new a::b::c <-- type
 * var z = new a::b::c <int> <-- type
 * var a = new a::b::c <int> () <-- value
 * var b = new a::b::c () <-- value
 * var c = new a::b::c {} <-- value
 * var d = new a::b::c <int> {} <-- value
 */
void parseNewValueExpr(Parser& parser, ASTAllocator& allocator, Value*& outValue, TypeLoc& outTypeLoc) {

    auto id = parser.consumeIdentifier();
    if(id == nullptr) {
        // non identifier, probably new int
        outTypeLoc = parser.parseTypeLoc(allocator);
        return;
    }

    // allocated on stack, no allocation until push
    std::vector<Value*> values;

    switch(parser.token->type) {

        // still a type, user wrote Thing[] or Thing*
        case TokenType::LBracket:
        case TokenType::MultiplySym:
        case TokenType::AmpersandSym:
            parser.token--;
            outTypeLoc = parser.parseTypeLoc(allocator);
            return;

        // user is writing a function call
        case TokenType::LParen:
            values.emplace_back(
                    new (allocator.allocate<VariableIdentifier>()) VariableIdentifier(parser.allocate_view(allocator, id->value), parser.loc_single(id))
            );
            outValue = parser.parseFunctionCall(allocator, values);
            return;

            // user is writing a struct value
        case TokenType::LBrace:
            outValue = (Value*) parser.parseStructValue(allocator, named_linked_type(parser, allocator, id), id->position);
            return;

            // user is writing an access chain
        case TokenType::DoubleColonSym:
        case TokenType::DotSym: {

            const auto id_loc = parser.loc_single(id);

            // parse a single identifier
            values.emplace_back(
                    new (allocator.allocate<VariableIdentifier>()) VariableIdentifier(parser.allocate_view(allocator, id->value), id_loc)
            );

            // parse a dot chain
            while(true) {

                switch(parser.token->type) {
                    case TokenType::DoubleColonSym: {
                        // set previous identifier is_ns
                        auto lastId = values.back();
                        auto last_id = lastId->as_identifier();
                        if (last_id) {
                            last_id->is_ns = true;
                        } else {
                            parser.error("double colon '::' after unknown value");
                        }
                        break;
                    }
                    case TokenType::DotSym:
                        break;
                    default:
                        goto end_loop;

                }

                parser.token++;

                auto next_id = parser.consumeIdentifier();
                if(next_id) {
                    values.emplace_back(
                            new (allocator.allocate<VariableIdentifier>()) VariableIdentifier(parser.allocate_view(allocator, next_id->value), parser.loc_single(next_id))
                    );
                } else {
                    parser.error("expected an identifier after '.' or '::'");
                    break;
                }

            }
            end_loop:

            switch(parser.token->type) {
                case TokenType::LParen:
                    outValue = parser.parseFunctionCall(allocator, values);
                    return;
                case TokenType::LessThanSym: {

                    // we have a generic list
                    std::vector<TypeLoc> genArgs;
                    std::vector<chem::string_view> genLifetimes;
                    parser.parseGenericArgsList(genArgs, allocator, &genLifetimes);

                    switch (parser.token->type) {
                        case TokenType::LParen: {
                            const auto call = parser.parseFunctionCall(allocator, values);
                            call->generic_list = std::move(genArgs);
                            outValue = call;
                            return;
                        }
                        case TokenType::LBrace: {
                            const auto genType = new(allocator.allocate<GenericType>()) GenericType(parser.ref_type_from(allocator, values), std::move(genArgs), std::move(genLifetimes));
                            outValue = (Value*) parser.parseStructValue(allocator, genType, id->position);
                            return;
                        }
                        default:
                            // This is a type
                            outTypeLoc = {
                                    new(allocator.allocate<GenericType>()) GenericType(parser.ref_type_from(allocator, values), std::move(genArgs), std::move(genLifetimes)),
                                    parser.loc_single(id)
                            };
                            return;
                    }

                }
                default:
                    // This is a type
                    outTypeLoc = {
                            parser.ref_type_from(allocator, values),
                            parser.loc_single(id)
                    };
                    return;
            }

            // safe return
            return;
        }
            // a generic list is upcoming
        case TokenType::LessThanSym: {

            // we have a generic list
            std::vector<TypeLoc> genArgs;
            std::vector<chem::string_view> genLifetimes;
            parser.parseGenericArgsList(genArgs, allocator, &genLifetimes);

            switch (parser.token->type) {
                case TokenType::LParen: {
                    // parse a single identifier
                    values.emplace_back(
                            new (allocator.allocate<VariableIdentifier>()) VariableIdentifier(parser.allocate_view(allocator, id->value), parser.loc_single(id))
                    );
                    const auto call = parser.parseFunctionCall(allocator, values);
                    call->generic_list = std::move(genArgs);
                    outValue = call;
                    return;
                }
                case TokenType::LBrace: {
                    const auto genType = new(allocator.allocate<GenericType>()) GenericType(named_linked_type(parser, allocator, id), std::move(genArgs), std::move(genLifetimes));
                    outValue = (Value*) parser.parseStructValue(allocator, genType, id->position);
                    return;
                }
                default:
                    outTypeLoc = {
                            new(allocator.allocate<GenericType>()) GenericType(named_linked_type(parser, allocator, id), std::move(genArgs), std::move(genLifetimes)),
                            parser.loc_single(id)
                    };
                    return;
            }

            // safe return
            return;
        }
        default:
            outTypeLoc = {
                    named_linked_type(parser, allocator, id),
                    parser.loc_single(id)
            };
            return;
    }

}

/**
 * There are 4 types of new values
 * 1 : new int; (there's a type after the value) storage -> BaseType*
 * 2 : new thing { }; (allocate the struct on heap) storage -> Value*
 * 3 : new thing(); (allocate the struct on heap and call constructor on it) storage -> Value*
 * 4 : new (pointer) thing(); (just call the constructor with the given allocated pointer) storage -> Value*, Value*
 * 5 : new (pointer) thing { }; (just assign the values in the struct at the given pointer storage -> Value*, Value*
 * But we store them as three
 * a : NewTypedValue -> corresponds to case 1
 * b : NewValue -> corresponds to case 2 and 3
 * c : PlacementNewValue -> corresponds to case 4, 5
 */
Value* Parser::parseNewValue(ASTAllocator& allocator) {

    const auto new_tok = token;
    if(new_tok->type != TokenType::NewKw) {
        return nullptr;
    }
    token++;

    // placement new
    const auto t_type = token->type;
    if(t_type == TokenType::LParen) {
        auto new_value = new (allocator.allocate<PlacementNewValue>()) PlacementNewValue(nullptr, nullptr, loc_single(new_tok));
        token++;
        auto pointer_val = parseExpression(allocator);
        if(!pointer_val) {
            unexpected_error("expected a pointer value for placement new");
            new_value->pointer = getErroredValue(allocator);
            new_value->value = getErroredValue(allocator);
            return new_value;
        }
        new_value->pointer = pointer_val;
        if(token->type != TokenType::RParen) {
            unexpected_error("expected a ')' after the pointer value in new expression");
        }
        token++;
        auto value = parseExpression(allocator, true);
        if(!value) {
            new_value->value = getErroredValue(allocator);
            unexpected_error("expected a value for placement new expression");
            return nullptr;
        }
        new_value->value = value;
        return new_value;
    }

    Value* expr = nullptr;
    TypeLoc typeLoc(nullptr);

    parseNewValueExpr(*this, allocator, expr, typeLoc);

    if(expr == nullptr) {

        if(!typeLoc) {
            unexpected_error("expected type after new");
            return nullptr;
        }

        return new (allocator.allocate<NewTypedValue>()) NewTypedValue(typeLoc, loc_single(new_tok));

    } else {

        return new (allocator.allocate<NewValue>()) NewValue(expr, loc_single(new_tok));

    }

}

ASTNode* Parser::parsePlacementNewNode(ASTAllocator& allocator) {
    const auto new_tok = token;
    if(new_tok->type != TokenType::NewKw) {
        return nullptr;
    }
    token++;

    // placement new
    const auto t_type = token->type;
    if(t_type == TokenType::LParen) {
        auto new_value = new (allocator.allocate<PlacementNewNode>()) PlacementNewNode(nullptr, nullptr, loc_single(new_tok), parent_node);
        token++;
        auto pointer_val = parseExpression(allocator);
        if(!pointer_val) {
            new_value->value.pointer = getErroredValue(allocator);
            unexpected_error("expected a pointer value for placement new");
            return new_value;
        }
        new_value->value.pointer = pointer_val;
        if(token->type != TokenType::RParen) {
            unexpected_error("expected a ')' after the pointer value in new expression");
        }
        token++;
        auto value = parseExpression(allocator, true);
        if(!value) {
            new_value->value.value = getErroredValue(allocator);
            unexpected_error("expected a value for placement new expression");
            return new_value;
        }
        new_value->value.value = value;
        return new_value;
    }

    error("new value as a statement is not allowed, it can lead to memory leaks");
    return nullptr;

}

Value* Parser::parsePostIncDec(ASTAllocator& allocator, Value* value, Token* start_token) {
    switch(token->type) {
        case TokenType::DoublePlusSym: {
            token++;
            return new (allocator.allocate<IncDecValue>()) IncDecValue(value, true, true, loc_single(start_token));
        }
        case TokenType::DoubleMinusSym: {
            token++;
            return new (allocator.allocate<IncDecValue>()) IncDecValue(value, false, true, loc_single(start_token));
        }
        default:
            return value;
    }
}

Value* parseIsValue(Parser& parser, ASTAllocator& allocator, Value* value, bool is_negating) {
    parser.token++;
    auto type = parser.parseTypeLoc(allocator);
    auto isValue = new(allocator.allocate<IsValue>()) IsValue(value, type, is_negating, parser.typeBuilder.getBoolType(), value->encoded_location());
    if (!type) {
        isValue->type = { (BaseType*) parser.typeBuilder.getVoidType(), ZERO_LOC };
        parser.unexpected_error("expected a type after 'is' in expression");
    }
    return isValue;
}

Value* parseInValue(Parser& parser, ASTAllocator& allocator, Value* value, bool is_negating) {
    parser.token++;
    auto inValue = new(allocator.allocate<InValue>()) InValue(value, is_negating, parser.typeBuilder.getBoolType(), value->encoded_location());
    while(true) {
        const auto expr = parser.parseExpression(allocator, false, false);
        if(expr) {
            inValue->values.emplace_back(expr);
            if(!parser.consumeToken(TokenType::CommaSym)) {
                break;
            }
        } else {
            break;
        }
    }
    return inValue;
}

Value* Parser::parseAfterValue(ASTAllocator& allocator, Value* value) {
    switch(token->type) {
        case TokenType::DoublePlusSym: {
            token++;
            return new (allocator.allocate<IncDecValue>()) IncDecValue(value, true, true, value->encoded_location());
        }
        case TokenType::DoubleMinusSym: {
            token++;
            return new (allocator.allocate<IncDecValue>()) IncDecValue(value, false, true, value->encoded_location());
        }
        case TokenType::AsKw: {
            token++;
            const auto loc = value->encoded_location();
            auto type = parseTypeLocNoPostOps(allocator);
            if (!type) {
                type = TypeLoc((BaseType*) typeBuilder.getVoidType(), loc);
                unexpected_error("expected a type for casting after 'as' in expression");
            }
            return new(allocator.allocate<CastedValue>()) CastedValue(value, type, loc);
        }
        case TokenType::NotSym: {
            token++;
            switch(token->type) {
                case TokenType::IsKw:
                    return parseIsValue(*this, allocator, value, true);
                case TokenType::InKw:
                    return parseInValue(*this, allocator, value, true);
                default:
                    error("expected 'is' after the '!'");
                    return value;
            }
        }
        case TokenType::IsKw:
            return parseIsValue(*this, allocator, value, false);
        case TokenType::InKw:
            return parseInValue(*this, allocator, value, false);
        default:
            return value;
    }
}

IncDecNode* Parser::parsePreIncDecNode(ASTAllocator& allocator, bool increment) {
    auto& t = *token;
    if(t.type == (increment ? TokenType::DoublePlusSym : TokenType::DoubleMinusSym)) {
        token++;
    } else {
        return nullptr;
    }
    const auto expr = parseAccessChainOrAddrOf(allocator);
    if(!expr) {
        if(increment) {
            unexpected_error("expected an expression after the pre increment");
        } else {
            unexpected_error("expected an expression after the pre decrement");
        }
        return nullptr;
    }
    return new (allocator.allocate<IncDecNode>()) IncDecNode(expr, increment, false, loc_single(t), parent_node);
}

Value* Parser::parsePreIncDecValue(ASTAllocator& allocator, bool increment) {
    auto& t = *token;
    if(t.type == (increment ? TokenType::DoublePlusSym : TokenType::DoubleMinusSym)) {
        token++;
    } else {
        return nullptr;
    }
    const auto expr = parseAccessChainOrAddrOf(allocator);
    if(!expr) {
        if(increment) {
            unexpected_error("expected an expression after the pre increment");
        } else {
            unexpected_error("expected an expression after the pre decrement");
        }
        return nullptr;
    }
    return new (allocator.allocate<IncDecValue>()) IncDecValue(expr, increment, false, loc_single(t));
}

Value* Parser::parseMagicValue(ASTAllocator& allocator) {
    if (token->type != TokenType::ModSym) return nullptr;
    token++;
    const auto kid = consumeIdentifierOrKeyword();
    if (kid == nullptr) {
        unexpected_error("a keyword or identifier expected after symbol '%'");
        return nullptr;
    }
    error("unknown identifier after symbol '%', unrecognized magic value");
    return nullptr;
}

Value* Parser::parseAccessChainOrValueNoAfter(ASTAllocator& allocator, bool parseStruct) {
    const auto start_token = token;
    switch(start_token->type) {
        case TokenType::IfKw:
            return (Value*) parseIfValue(allocator, false);
        case TokenType::SwitchKw:
            return (Value*) parseSwitchValue(allocator);
        case TokenType::LoopKw:
            return (Value*) parseLoopValue(allocator);
        case TokenType::DoublePlusSym:
            return (Value*) parsePreIncDecValue(allocator, true);
        case TokenType::DoubleMinusSym:
            return (Value*) parsePreIncDecValue(allocator, false);
        case TokenType::NewKw:
            return parseNewValue(allocator);
        case TokenType::Char:
            return (Value*) parseCharValue(allocator);
        case TokenType::String:
        case TokenType::MultilineString:
            return (Value*) parseStringValue(allocator);
        case TokenType::BacktickString:
        case TokenType::StringExprStart:
            return (Value*) parseExpressiveString(allocator);
        case TokenType::LogicalOrSym:
        case TokenType::PipeSym:
            return parseLambdaValue(allocator);
        case TokenType::AsyncKw:
            // `async::path` is a namespace-qualified name, not a closure
            if((token + 1)->type == TokenType::DoubleColonSym) {
                return (Value*) parseAccessChainOrAddrOf(allocator, parseStruct);
            }
            return (Value*) parseAsyncClosureValue(allocator);
        case TokenType::Number:
            return (Value*) parseNumberValue(allocator);
        case TokenType::LParen:
            return parseParenExpressionNoAfterValue(allocator);
        case TokenType::ModSym:
            return parseMagicValue(allocator);
        case TokenType::NotSym:
            return (Value*) parseNotValue(allocator);
        case TokenType::BitNotSym:
            return (Value*) parseBitwiseNot(allocator);
        case TokenType::MinusSym:
            return (Value*) parseNegativeValue(allocator);
        case TokenType::HashMacro:
            return parseMacroValue(allocator);
        case TokenType::AwaitKw:
            return (Value*) parseAwaitValue(allocator);
        default:
            return parseAccessChainOrAddrOf(allocator, parseStruct);
    }
}

Value* Parser::parseAccessChainOrValue(ASTAllocator& allocator, bool parseStruct) {
    switch(token->type) {
        case TokenType::IfKw:
            return (Value*) parseIfValue(allocator, false);
        case TokenType::SwitchKw:
            return (Value*) parseSwitchValue(allocator);
        case TokenType::LoopKw:
            return (Value*) parseLoopValue(allocator);
        case TokenType::DoublePlusSym:
            return parseAfterValue(allocator, (Value*) parsePreIncDecValue(allocator, true));
        case TokenType::DoubleMinusSym:
            return parseAfterValue(allocator, (Value*) parsePreIncDecValue(allocator, false));
        case TokenType::NewKw:
            return parseNewValue(allocator);
        case TokenType::Char:
            return parseAfterValue(allocator, (Value*) parseCharValue(allocator));
        case TokenType::String:
        case TokenType::MultilineString:
            return parseAfterValue(allocator, (Value*) parseStringValue(allocator));
        case TokenType::BacktickString:
        case TokenType::StringExprStart:
            return parseAfterValue(allocator, (Value*) parseExpressiveString(allocator));
        case TokenType::LogicalOrSym:
        case TokenType::PipeSym:
            return parseLambdaValue(allocator);
        case TokenType::AsyncKw:
            if((token + 1)->type == TokenType::DoubleColonSym) {
                return parseAfterValue(allocator, (Value*) parseAccessChainOrAddrOf(allocator, parseStruct));
            }
            return parseAfterValue(allocator, (Value*) parseAsyncClosureValue(allocator));
        case TokenType::Number:
            return parseAfterValue(allocator, (Value*) parseNumberValue(allocator));
        case TokenType::LParen:
            return parseParenExpression(allocator);
        case TokenType::ModSym:
            return parseAfterValue(allocator, parseMagicValue(allocator));
        case TokenType::NotSym:
            return parseAfterValue(allocator, (Value*) parseNotValue(allocator));
        case TokenType::BitNotSym:
            return parseAfterValue(allocator, (Value*) parseBitwiseNot(allocator));
        case TokenType::MinusSym:
            return parseAfterValue(allocator, (Value*) parseNegativeValue(allocator));
        case TokenType::HashMacro:
            return parseAfterValue(allocator, parseMacroValue(allocator));
        case TokenType::AwaitKw:
            return parseAfterValue(allocator, (Value*) parseAwaitValue(allocator));
        default:
            auto ac = parseAccessChainOrAddrOf(allocator, parseStruct);
            if(ac) {
                return parseAfterValue(allocator, ac);
            } else {
                return nullptr;
            }
    }
}

unsigned char Parser::parseDynamicAutoTraitMask(ASTAllocator& allocator) {
    unsigned char mask = 0;
    while(consumeToken(TokenType::PlusSym)) {
        auto id = consumeIdentifierOrKeyword();
        if(id == nullptr) {
            error("expected Send or Sync after '+' in a dynamic type");
            break;
        }
        const auto name = allocate_view(allocator, id->value);
        if(name == chem::string_view("Send")) {
            mask |= DynamicType::AutoTraitSend;
        } else if(name == chem::string_view("Sync")) {
            mask |= DynamicType::AutoTraitSync;
        } else if(name == chem::string_view("Unpin")) {
            mask |= DynamicType::AutoTraitUnpin;
        } else {
            error() << "unsupported dynamic auto trait '" << name << "' (expected Send, Sync or Unpin)";
        }
    }
    return mask;
}

Value* Parser::parseDynamicValue(ASTAllocator& allocator) {

    const auto loc = loc_single(token);
    if(token->type == TokenType::LessThanSym) {
        token++;
    } else {
        unexpected_error("expected '<' for dynamic value");
        return nullptr;
    }

    auto type = parseTypeLoc(allocator);
    if(!type) {
        unexpected_error("expected a type in dynamic value");
        return nullptr;
    }

    const unsigned char auto_traits = parseDynamicAutoTraitMask(allocator);
    const auto dynType = new (allocator.allocate<DynamicType>()) DynamicType(type, auto_traits);
    auto value = new (allocator.allocate<DynamicValue>()) DynamicValue(nullptr, loc, dynType);

    if(!consumeGenericClose()) {
        unexpected_error("expected '>' after the type in dynamic value");
    }

    if(token->type == TokenType::LParen) {
        token++;
    } else {
        unexpected_error("expected '(' after the type in dynamic value");
    }

    const auto expr = parseExpression(allocator, true, false);
    if(expr) {
        value->value = expr;
    } else {
        value->value = getErroredValue(allocator);
        unexpected_error("expected a expression for dynamic value");
        return value;
    }

    if(token->type == TokenType::RParen) {
        token++;
    } else {
        unexpected_error("expected ')' after the expression in dynamic value");
    }

    return value;

}

Value* Parser::parseZeroedValue(ASTAllocator& allocator) {
    const auto loc = loc_single(token);
    bool is_unsafe = false;

    if (consumeToken(TokenType::ColonSym)) {
        if (consumeToken(TokenType::UnsafeKw)) {
            is_unsafe = true;
        } else {
            unexpected_error("expected 'unsafe' after ':' in zeroed value");
        }
    }

    TypeLoc type = {nullptr, loc};

    if (token->type == TokenType::LessThanSym) {
        token++;

        type = parseTypeLoc(allocator);
        if (!type) {
            unexpected_error("expected a type in zeroed value");
            return nullptr;
        }

        if (!consumeGenericClose()) {
            unexpected_error("expected '>' after the type in zeroed value");
        }

    }

    if (token->type == TokenType::LParen) {
        token++;
    } else {
        unexpected_error("expected '(' after the type in zeroed value");
    }

    if (token->type == TokenType::RParen) {
        token++;
    } else {
        unexpected_error("expected ')' after the '(' in zeroed value");
    }

    return new (allocator.allocate<ZeroedValue>()) ZeroedValue(type, loc, is_unsafe);
}

Value* Parser::parseSizeOfValue(ASTAllocator& allocator) {
    const auto tok = token;
    const auto first_type = tok->type;
    if(first_type == TokenType::LBrace || first_type == TokenType::LParen) {
        token++;
    } else {
        unexpected_error("expected '{' or '(' when parsing sizeof");
        return nullptr;
    }
    auto type = parseTypeLoc(allocator);
    if(type) {
        auto last = token;
        auto value = new (allocator.allocate<SizeOfValue>()) SizeOfValue(type, typeBuilder.getU64Type(), loc(tok, last));
        const auto last_type = last->type;
        if((first_type == TokenType::LBrace && last_type == TokenType::RBrace) || (first_type == TokenType::LParen && last_type == TokenType::RParen)) {
            token++;
        } else {
            unexpected_error("expected '}' or '}' after the type when parsing sizeof");
        }
        return value;
    } else {
        unexpected_error("expected a type in sizeof");
        return nullptr;
    }
}

Value* Parser::parseAlignOfValue(ASTAllocator& allocator) {
    auto tok = token;
    const auto first_type = tok->type;
    if(first_type == TokenType::LBrace || first_type == TokenType::LParen) {
        token++;
    } else {
        unexpected_error("expected '{' or '(' when parsing alignof");
        return nullptr;
    }
    auto type = parseTypeLoc(allocator);
    if(type) {
        auto last = token;
        auto value = new (allocator.allocate<AlignOfValue>()) AlignOfValue(type, typeBuilder.getU64Type(), loc(tok, last));
        const auto last_type = last->type;
        if((first_type == TokenType::LBrace && last_type == TokenType::RBrace) || (first_type == TokenType::LParen && last_type == TokenType::RParen)) {
            token++;
        } else {
            unexpected_error("expected '}' or '}' after the type when parsing sizeof");
        }
        return value;
    } else {
        error("expected a type in alignof");
        return nullptr;
    }
}

Value* Parser::parseOffsetOfValue(ASTAllocator& allocator) {
    const auto tok = token;
    const auto first_type = tok->type;
    if(first_type == TokenType::LBrace || first_type == TokenType::LParen) {
        token++;
    } else {
        unexpected_error("expected '{' or '(' when parsing offsetof");
        return nullptr;
    }
    auto type = parseTypeLoc(allocator);
    if(!type) {
        unexpected_error("expected a type in offsetof");
        return nullptr;
    }
    if(!consumeToken(TokenType::CommaSym)) {
        unexpected_error("expected a ',' after the type when parsing offsetof");
        return nullptr;
    }
    const auto member_id = consumeIdentifier();
    if(!member_id) {
        unexpected_error("expected a member name after the ',' when parsing offsetof");
        return nullptr;
    }
    auto last = token;
    auto value = new (allocator.allocate<OffsetOfValue>()) OffsetOfValue(
        type,
        allocate_view(allocator, member_id->value),
        typeBuilder.getU64Type(),
        loc(tok, last)
    );
    const auto last_type = last->type;
    if((first_type == TokenType::LBrace && last_type == TokenType::RBrace) || (first_type == TokenType::LParen && last_type == TokenType::RParen)) {
        token++;
    } else {
        unexpected_error("expected '}' or ')' after the member name when parsing offsetof");
    }
    return value;
}

Value* Parser::parseRawAddrOfValue(ASTAllocator& allocator, SourceLocation location) {
    const auto is_mutable = consumeToken(TokenType::MutKw);
    const auto has_lparen = consumeToken(TokenType::LParen);
    // TODO: this further allows parsing addr of, we shouldn't do that
    //  syntax like && would become possible
    auto chain = parseAccessChainOrAddrOf(allocator, true);
    if (chain) {
        if (has_lparen && !consumeToken(TokenType::RParen)) {
            unexpected_error("expected a closing right parenthesis ')'");
        }
        const auto ptrType = new (allocator.allocate<PointerType>()) PointerType(nullptr, is_mutable);
        return new(allocator.allocate<AddrOfValue>()) AddrOfValue(chain, is_mutable, ptrType, location);
    } else {
        unexpected_error("expected a value after '&' for address of");
        return nullptr;
    }
}

Value* Parser::parseUnsafeValue(ASTAllocator& allocator) {
    auto tok = token;
    const auto first_type = tok->type;
    if(first_type == TokenType::LBrace || first_type == TokenType::LParen) {
        token++;
    } else {
        unexpected_error("expected '{' or '(' when parsing comptime value");
        return nullptr;
    }
    auto expr = parseExpression(allocator);
    if(expr) {
        auto last = token;
        auto evaluated = new (allocator.allocate<UnsafeValue>()) UnsafeValue(&allocator, expr);
        const auto last_type = last->type;
        if((first_type == TokenType::LBrace && last_type == TokenType::RBrace) || (first_type == TokenType::LParen && last_type == TokenType::RParen)) {
            token++;
        } else {
            unexpected_error("expected '}' or '}' after the type when parsing comptime value");
        }
        return evaluated;
    } else {
        unexpected_error("expected a value in unsafe value");
        return nullptr;
    }
}

Value* Parser::parseComptimeValue(ASTAllocator& allocator) {
    auto tok = token;
    const auto first_type = tok->type;
    if(first_type == TokenType::LBrace || first_type == TokenType::LParen) {
        token++;
    } else {
        unexpected_error("expected '{' or '(' when parsing comptime value");
        return nullptr;
    }
    auto expr = parseExpression(allocator);
    if(expr) {
        auto last = token;
        auto evaluated = new (allocator.allocate<ComptimeValue>()) ComptimeValue(expr);
        const auto last_type = last->type;
        if((first_type == TokenType::LBrace && last_type == TokenType::RBrace) || (first_type == TokenType::LParen && last_type == TokenType::RParen)) {
            token++;
        } else {
            unexpected_error("expected '}' or '}' after the type when parsing comptime value");
        }
        return evaluated;
    } else {
        error("expected a value in #eval");
        return nullptr;
    }
}

ValueNode* Parser::parseValueNode(ASTAllocator& allocator) {
    auto acVal = parseExpression(allocator, true);
    if(acVal) {
        return new (allocator.allocate<ValueNode>()) ValueNode(acVal, parent_node, acVal->encoded_location());
    } else {
        return nullptr;
    }
}

const auto unk_bit_width_err = "unknown bit width given for a number";

Value* allocate_number_value(ASTAllocator& alloc, TypeBuilder& typeBuilder, uint64_t value, SourceLocation location) {
    if(value > INT_MAX) {
        if(value > LONG_MAX) {
            return new(alloc.allocate<IntNumValue>()) IntNumValue(value, typeBuilder.getU64Type(), location);
        } else {
            return new(alloc.allocate<IntNumValue>()) IntNumValue(value, typeBuilder.getLongType(), location);
        }
    } else {
        return new (alloc.allocate<IntNumValue>()) IntNumValue(value, typeBuilder.getIntType(), location);
    }
}

parse_num_result<Value*> convert_number_to_value(ASTAllocator& alloc, TypeBuilder& typeBuilder, const char* value, std::size_t value_size, bool is64Bit, SourceLocation location) {

    // considers bitwidths
    // i8, i16, i32, i64, i128
    // ui8, ui16, ui32, ui64, ui128
    // u8, u16, u32, u64, u128

    const auto last_char_index = value_size - 1;
    const auto last_char = value[last_char_index];

    bool is_unsigned = false;
    // suffix index is the index where the suffix begins u8, i8
    std::size_t suffix_index = value_size;
    // bitwidth index is the index where bitwidth begins 8, 32, 64 <-- exact number
    std::size_t bit_width_index = value_size;
    // bit width size
    uint8_t bit_width_size = 0;
    const auto is_suffix_digit = [](char c) {
        return c >= '0' && c <= '9';
    };

    if(value_size > 2) {
        const auto sec_last_index = value_size - 2;
        const auto sec_last = value[sec_last_index];
        // considering u8 or i8, or ui8
        if(sec_last == 'i' && is_suffix_digit(last_char)) {
            if(value_size > 3 && value[value_size - 3] == 'u') {
                // u before i, means ui8 unsigned int
                is_unsigned = true;
                bit_width_index = last_char_index;
                suffix_index = value_size - 3;
            } else {
                // at second last position i8 or u8 only 8 is valid bitwidth as a single character
                bit_width_index = last_char_index;
                suffix_index = sec_last_index;
            }
            bit_width_size = 1;
        } else if(sec_last == 'u' && is_suffix_digit(last_char)) {
            // at second last position i8 or u8 only 8 is valid as a single character
            is_unsigned = true;
            bit_width_index = last_char_index;
            suffix_index = sec_last_index;
            bit_width_size = 1;
        } else if(value_size > 3) {
            const auto third_last_index = value_size - 3;
            const auto third_last = value[third_last_index];
            // considering i16, i32, i64, u16, u32, u64, ui16, ui32, ui64
            if(third_last == 'i' && is_suffix_digit(sec_last) && is_suffix_digit(last_char)) {
                if(value_size > 4 && value[value_size - 4] == 'u') {
                    // u before i, means ui16, ui32 or ui64
                    is_unsigned = true;
                    bit_width_index = sec_last_index;
                    suffix_index = value_size - 4;
                } else {
                    bit_width_index = sec_last_index;
                    suffix_index = third_last_index;
                }
                bit_width_size = 2;
            } else if(third_last == 'u' && is_suffix_digit(sec_last) && is_suffix_digit(last_char)) {
                is_unsigned = true;
                bit_width_index = sec_last_index;
                suffix_index = third_last_index;
                bit_width_size = 2;
            } else if(value_size > 4) {
                // considering i128, u128, ui128
                const auto fourth_last_index = value_size - 4;
                const auto fourth_last = value[fourth_last_index];
                if(fourth_last == 'i' && is_suffix_digit(third_last) && is_suffix_digit(sec_last) && is_suffix_digit(last_char)) {
                    if(value_size > 5 && value[value_size - 5] == 'u') {
                        // u before i means ui128
                        is_unsigned = true;
                        bit_width_index = third_last_index;
                        suffix_index = value_size - 5;
                    } else {
                        suffix_index = fourth_last_index;
                        bit_width_index = third_last_index;
                    }
                    bit_width_size = 3;
                } else if(fourth_last == 'u' && is_suffix_digit(third_last) && is_suffix_digit(sec_last) && is_suffix_digit(last_char)) {
                    is_unsigned = true;
                    suffix_index = fourth_last_index;
                    bit_width_index = third_last_index;
                    bit_width_size = 3;
                }
            }
        }
    }

    std::string_view err;
    if(bit_width_size > 0) {
        const auto num = (int8_t) parse_num(value + bit_width_index, bit_width_size, strtol).result;
        // mut_value[suffix_index] = '\0';
        switch(num) {
            case 8:
                if(is_unsigned) {
                    const auto num_value = parse_num(value, suffix_index, strtoull);
                    // cast to unsigned char (not char) so the value is zero-extended;
                    // `(char) 170` would sign-extend to -86 and corrupt u8 literals
                    return { new (alloc.allocate<IntNumValue>()) IntNumValue((unsigned char) num_value.result, typeBuilder.getU8Type(), location), num_value.error };
                } else {
                    const auto num_value = parse_num(value, suffix_index, strtoll);
                    return { new (alloc.allocate<IntNumValue>()) IntNumValue((char) num_value.result, typeBuilder.getI8Type(), location), num_value.error };
                }
            case 16:
                if(is_unsigned) {
                    const auto num_val = parse_num(value, suffix_index, strtoull);
                    return { new (alloc.allocate<IntNumValue>()) IntNumValue((unsigned short) num_val.result, typeBuilder.getU16Type(), location), num_val.error };
                } else {
                    const auto num_value = parse_num(value, suffix_index, strtoll);
                    return { new (alloc.allocate<IntNumValue>()) IntNumValue((short) num_value.result, typeBuilder.getI16Type(), location), num_value.error };
                }
                break;
            case 32:
                if(is_unsigned) {
                    const auto num_val = parse_num(value, suffix_index, strtoull);
                    return { new (alloc.allocate<IntNumValue>()) IntNumValue((unsigned int) num_val.result, typeBuilder.getU32Type(), location), num_val.error };
                } else {
                    const auto num_val = parse_num(value, suffix_index, strtoll);
                    return { new (alloc.allocate<IntNumValue>()) IntNumValue((int) num_val.result, typeBuilder.getI32Type(), location), num_val.error };
                }
                break;
            case 64:
                if(is_unsigned) {
                    const auto num_val = parse_num(value, suffix_index, strtoull);
                    return { new (alloc.allocate<IntNumValue>()) IntNumValue((unsigned long long) num_val.result, typeBuilder.getU64Type(), location), num_val.error };
                } else {
                    // Use strtoull instead of strtoll so that 9223372036854775808
                    // (INT64_MIN's absolute value, which equals 2^63) is accepted.
                    // strtoll rejects it because it overflows signed long long,
                    // but the underlying IntNumValue stores uint64_t, and the
                    // value is later reinterpreted as signed at the codegen level.
                    const auto num_val = parse_num(value, suffix_index, strtoull);
                    return { new (alloc.allocate<IntNumValue>()) IntNumValue((long long) num_val.result, typeBuilder.getI64Type(), location), num_val.error };
                }
                break;
            case 128:
                if(is_unsigned) {
                    // TODO skipping as it requires converting two magnitudes
                    // TODO UInt128Value
                } else {
                    const auto is_negative = value[0] == '-';
                    const auto begin_index = is_negative ? 1 : 0;
                    const auto num_val = parse_num(value + begin_index, suffix_index, strtoull);
                    // TODO: is_negative ignored
                    return { new (alloc.allocate<IntNumValue>()) IntNumValue(num_val.result, typeBuilder.getInt128Type(), location), num_val.error };
                }
                break;
            default:
                err = unk_bit_width_err;
                break;
        }
    }

    // conversion
    switch(last_char) {
        case 'f':
        case 'F': {
            if(value[0] == '0' && (value[1] == 'x' || value[1] == 'X')) {
                // avoiding values like 0xFFFFFF
                goto final_block;
            } else {
                // mut_value[last_char_index] = '\0';
                const auto num_value = parse_num(value, last_char_index, strtof);
                // mut_value[last_char_index] = last_char;
                return {new(alloc.allocate<FloatValue>()) FloatValue(num_value.result, typeBuilder.getFloatType(), location), err.empty() ? num_value.error : err};
            }
        }
        case 'U':
        case 'u': {
            // mut_value[last_char_index] = '\0';
            const auto parse_size = suffix_index == value_size ? last_char_index : suffix_index;
            const auto num_val = parse_num(value, parse_size, strtoull);
            // mut_value[last_char_index] = last_char;
            return {new(alloc.allocate<IntNumValue>()) IntNumValue((unsigned int) num_val.result, typeBuilder.getUIntType(), location), num_val.error};
        }
        case 'i':
        case 'I': {
            // mut_value[last_char_index] = '\0';
            const auto parse_size = suffix_index == value_size ? last_char_index : suffix_index;
            const auto num_val = parse_num(value, parse_size, strtoll);
            // mut_value[last_char_index] = last_char;
            return {new(alloc.allocate<IntNumValue>()) IntNumValue((int) num_val.result, typeBuilder.getIntType(), location), num_val.error};
        }
        case 'l':
        case 'L': {
            if(value_size > 2) {
                const auto sec_last_index = value_size - 2;
                const auto sec_last = value[sec_last_index];
                if(sec_last == 'u' || sec_last == 'U') {
                    // mut_value[sec_last_index] = '\0';
                    const auto num_value = parse_num(value, sec_last_index, strtoull);
                    // mut_value[sec_last_index] = sec_last;
                    return { new (alloc.allocate<IntNumValue>()) IntNumValue(num_value.result, typeBuilder.getULongType(), location), err.empty() ? num_value.error : err };
                }
            }
            // mut_value[last_char_index] = '\0';
            const auto num_value = parse_num(value, last_char_index, strtoll);
            // mut_value[last_char_index] = last_char;
            return { new (alloc.allocate<IntNumValue>()) IntNumValue(num_value.result, typeBuilder.getLongType(), location), err.empty() ? num_value.error : err };
        }
        default:
        final_block: {
            const std::string_view number_text(value, value_size);
            const bool is_hex = value_size >= 2 && value[0] == '0' &&
                                (value[1] == 'x' || value[1] == 'X');
            // decimal exponent notation (`1e3`, `4.84e+00`, `1.66E-03`) is a
            // floating literal even without a decimal point. Hex digits cannot
            // contain a decimal `e` exponent (0xFE stays an integer).
            const bool has_exponent = !is_hex &&
                (number_text.find('e') != std::string_view::npos ||
                 number_text.find('E') != std::string_view::npos);
            if (number_text.find('.') != std::string_view::npos || has_exponent) {
                // TODO we should judge by the length of the string to give better value (support float128 on large doubles)
                const auto num_value = parse_num(value, value_size, strtod);
                return { new(alloc.allocate<DoubleValue>()) DoubleValue(num_value.result, typeBuilder.getDoubleType(), location), err.empty() ? num_value.error : err };
            } else {
                const auto num_value = parse_num(value, value_size, strtoull);
                return { allocate_number_value(alloc, typeBuilder, num_value.result, location), err.empty() ? num_value.error : err };
            }
        }
    }
}
