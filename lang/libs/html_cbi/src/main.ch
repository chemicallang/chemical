@no_mangle
public unsafe func html_symResNode(visitor : *mut SymResLinkBody, node : *mut EmbeddedNode) {
        unsafe {
        visitor.visitEmbeddedNode(node)
        const resolver = visitor.getSymbolResolver();
        const loc = node.getEncodedLocation();
        const root = node.getDataPtr() as *mut HtmlRoot;
        sym_res_root(root, visitor, loc)

        }
    }

@no_mangle
public unsafe func html_replacementNode(builder : *mut ASTBuilder, diagnoser : *mut ASTDiagnoser, value : *mut EmbeddedNode) : *ASTNode {
        unsafe {
        const loc = intrinsics::get_raw_location();
        const root = value.getDataPtr() as *mut HtmlRoot;
        var scope = builder.make_scope(root.parent, loc);
        var scope_nodes = scope.getNodes();
        var converter = ASTConverter {
            builder : builder,
            diagnoser : diagnoser,
            fallback_loc : value.getEncodedLocation(),
            support : &raw mut root.support,
            vec : scope_nodes,
            parent : root.parent
            str : std::string()
        }
        converter.convertHtmlRoot(root);
        return scope;

        }
    }

public unsafe func node_known_type_func(value : *EmbeddedNode) : *BaseType {
    return null;
}

public unsafe func node_child_res_func(value : *EmbeddedNode, name : &std::string_view) : *ASTNode {
    return null;
}

@no_mangle
public unsafe func html_symResValue(visitor : *mut SymResLinkBody, value : *mut EmbeddedValue) : bool {
        unsafe {
        visitor.visitEmbeddedValue(value)
        const resolver = visitor.getSymbolResolver();
        const loc = value.getEncodedLocation()
        const root = value.getDataPtr() as *mut HtmlRoot;
        sym_res_root(root, visitor, loc)
        return true;

        }
    }

@no_mangle
public unsafe func html_replacementValue(builder : *mut ASTBuilder, diagnoser : *mut ASTDiagnoser, value : *EmbeddedValue) : *Value {
        unsafe {
        const loc = intrinsics::get_raw_location();
        const root = value.getDataPtr() as *mut HtmlRoot;
        var block_val = builder.make_block_value(root.parent, loc)
        var scope_nodes = block_val.get_body()
        var converter = ASTConverter {
            builder : builder,
            diagnoser : diagnoser,
            fallback_loc : value.getEncodedLocation(),
            support : &raw mut root.support,
            vec : scope_nodes,
            parent : root.parent
            str : std::string()
        }
        converter.convertHtmlRoot(root);
        const view2 = builder.allocate_view(converter.str.to_view())
        const strValue = builder.make_string_value(&view2, loc)
        block_val.setCalculatedValue(strValue)
        return block_val;

        }
    }

@no_mangle
public unsafe func html_parseMacroValue(parser : *mut Parser, builder : *mut ASTBuilder) : *mut Value {
        unsafe {
        const tok = parser.getToken()
        const loc = parser.getEncodedLocation(tok)
        if(parser.increment_if(TokenType.LBrace as int)) {
            var root = parseHtmlRoot(parser, builder);
            const type = builder.make_string_type(loc)
            const value = builder.make_embedded_value(std::string_view("html"), root, type, unsafe(std::span<*mut ASTNode>(root.dyn_nodes.data(), root.dyn_nodes.size())), unsafe(std::span<*mut Value>(root.dyn_values.data(), root.dyn_values.size())), loc);
            if(!parser.increment_if(TokenType.RBrace as int)) {
                parser.error("expected a rbrace for ending the html macro");
            }
            return value;
        } else {
            parser.error("expected a lbrace");
        }
        return null;

        }
    }

@no_mangle
public unsafe func html_parseMacroNode(parser : *mut Parser, builder : *mut ASTBuilder) : *mut ASTNode {
        unsafe {
         const tok = parser.getToken()
         const loc = parser.getEncodedLocation(tok)
        if(parser.increment_if(TokenType.LBrace as int)) {
            var root = parseHtmlRoot(parser, builder);
            const nodes_arr : []*mut ASTNode = []
            const node = builder.make_embedded_node(AccessSpecifier.Internal, std::string_view("html"), root, node_known_type_func, node_child_res_func, unsafe(std::span<*mut ASTNode>(root.dyn_nodes.data(), root.dyn_nodes.size())), unsafe(std::span<*mut Value>(root.dyn_values.data(), root.dyn_values.size())), root.parent, loc);
            if(!parser.increment_if(TokenType.RBrace as int)) {
                parser.error("expected a rbrace for ending the html macro");
            }
            return node;
        } else {
            parser.error("expected a lbrace");
            return null;
        }

        }
    }

public func getNextToken(html : &mut HtmlLexer, lexer : &mut Lexer) : Token {
    if(html.other_mode) {
        if(html.chemical_mode) {
            var nested = lexer.getEmbeddedToken();
            if(nested.type == ChemicalTokenType.LBrace) {
                html.lb_count++;
            } else if(nested.type == ChemicalTokenType.RBrace) {
                html.lb_count--;
                if(!html.in_paren_expr && !html.in_paren_value &&
                    html.lb_count == html.chem_start_lb) {
                    // The !in_paren_value guard matters: an "@(expr)" region
                    // never incremented lb_count, so a '}' belonging to a
                    // struct or array literal inside the expression brings
                    // lb_count back to chem_start_lb. Without the guard that
                    // would be mistaken for the end of the region.
                    html.other_mode = false;
                    html.chemical_mode = false;
                    html.after_chem_expr = true;
                }
            } else if(nested.type == ChemicalTokenType.LParen) {
                html.paren_count++;
            } else if(nested.type == ChemicalTokenType.RParen) {
                html.paren_count--;
                if(html.in_paren_value && html.paren_count == 0) {
                    // this ')' closes an "@(expr)" value
                    html.in_paren_value = false;
                    html.other_mode = false;
                    html.chemical_mode = false;
                    html.after_chem_expr = true;
                } else if(html.in_paren_expr && html.paren_count == 0) {
                    html.other_mode = false;
                    html.chemical_mode = false;
                    html.in_paren_expr = false;
                    html.expecting_html_block = true;
                }
            }
            return nested;
        }
    }
    if(html.is_comment) {
        const provider = &lexer.provider
        const position = provider.getPosition();
        const data_ptr = provider.current_data()
        const has_end = provider.read_comment_text()
        if(has_end) {
            // comment has ended
            html.is_comment = false;
        }
        var end_offset = 0
        if(has_end) {
            end_offset = 3
        }
        return Token {
            type : TokenType.CommentText as int,
            value : unsafe(std::string_view(data_ptr, (provider.current_data() - end_offset) - data_ptr)),
            position : position
        }
    }
    const t = getNextToken2(html, lexer);
    // after_chem_expr only preserves the whitespace immediately following a
    // chemical expression; once any other token (text, tags, ...) is produced
    // the flag must be cleared, otherwise trailing whitespace before the
    // macro close (e.g. after "</div>" in "<div>{x}Text</div>") would leak
    // into the output.
    html.after_chem_expr = false;
    // printf("created token : %.*s with type %d\n", t.value.size(), t.value.data(), t.type);
    return t;
}

@no_mangle
public unsafe func html_initializeLexer(lexer : *mut Lexer) {
        unsafe {
        const file_allocator = lexer.getFileAllocator();
        const ptr = file_allocator.allocate_size(sizeof(HtmlLexer), alignof(HtmlLexer)) as *mut HtmlLexer;
        new (ptr) HtmlLexer {
            has_lt : false,
            lexed_tag_name : false,
            is_comment : false,
            other_mode : false,
            chemical_mode : false,
            lb_count : 0,
            paren_count : 0,
            chem_start_lb : 0,
            in_paren_expr : false,
            in_paren_value : false,
            expecting_html_block : false,
            last_token_was_if : false,
            after_chem_expr : false,
            pre_depth : 0,
            pre_brace_depth : 0,
            in_end_tag : false,
            last_tag_pre : false,
            preserve_whitespace : false,
            pending_script : false,
            pending_script_is_data : false,
            attr_name_is_type : false,
            in_script : false,
            pending_style : false,
            in_style : false
        }
        lexer.setUserLexer(ptr, getNextToken as UserLexerSubroutineType)

        }
    }

// ---------------------------------------------------------------------------
// #universal_test lexer
//
// `#universal_test("name", ...) { <fixture JSX/> <script> ...js... </script> }`
//
// The macro arguments are ordinary Chemical tokens (`(`, string, `,`,
// identifiers, `)`), and the body is HTML/JSX with one raw `<script>` element.
// This lexer therefore delegates to the base Chemical lexer until it consumes
// the body's opening `{`, then switches to the html lexer (with `lb_count`
// pre-set to 1 so the body's closing `}` resets and unsets the user lexer).
// ---------------------------------------------------------------------------

public struct UTLexer {
    var html : HtmlLexer
    var started : bool
}

func make_ut_html_lexer() : HtmlLexer {
    return HtmlLexer {
        has_lt : false,
        lexed_tag_name : false,
        is_comment : false,
        other_mode : false,
        chemical_mode : false,
        // the macro's opening `{` was consumed by the base lexer, so the body
        // starts one brace deep: the matching `}` must reset the lexer
        lb_count : 1,
        paren_count : 0,
        chem_start_lb : 0,
        in_paren_expr : false,
        in_paren_value : false,
        expecting_html_block : false,
        last_token_was_if : false,
        after_chem_expr : false,
        pre_depth : 0,
        pre_brace_depth : 0,
        in_end_tag : false,
        last_tag_pre : false,
        preserve_whitespace : false,
        pending_script : false,
        pending_script_is_data : false,
        attr_name_is_type : false,
        in_script : false,
        pending_style : false,
        in_style : false
    }
}

public func ut_getNextToken(ut : &mut UTLexer, lexer : &mut Lexer) : Token {
    if(!ut.started) {
        const t = lexer.getEmbeddedToken()
        if(t.type == ChemicalTokenType.LBrace as int) {
            ut.started = true
            ut.html = make_ut_html_lexer()
        }
        return t
    }
    return getNextToken(&mut ut.html, lexer)
}

@no_mangle
public unsafe func ut_initializeLexer(lexer : *mut Lexer) {
        unsafe {
        const file_allocator = lexer.getFileAllocator();
        const ptr = file_allocator.allocate_size(sizeof(UTLexer), alignof(UTLexer)) as *mut UTLexer;
        new (ptr) UTLexer {
            html : make_ut_html_lexer(),
            started : false
        }
        lexer.setUserLexer(ptr, ut_getNextToken as UserLexerSubroutineType)

        }
    }