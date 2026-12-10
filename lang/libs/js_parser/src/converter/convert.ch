/**
 * Shared JS AST -> JS text conversion.
 *
 * This is the common conversion logic that walks a parsed JsRoot (or a single
 * JsNode) and produces JS source text. It is shared between:
 *
 *  - the compiler plugin (js_cbi) which implements JsNodeEmitter by emitting
 *    `page.append_js(...)` calls into the chemical AST, and
 *  - the runtime package (js) which implements JsNodeEmitter by appending
 *    text into a std::string.
 */

public func escape_append_hex(emitter : &mut JsNodeEmitter, val : uint) {
    const hex = "0123456789ABCDEF"
    if (val == 0) {
        emitter.emit_char('0');
        return;
    }
    var buf : [16]char;
    var bi = 0;
    while(val > 0) {
        buf[bi++] = hex[val & 0xF]
        val >>= 4;
    }
    while(bi > 0) {
        emitter.emit_char(buf[--bi])
    }
}

public func escape_js_text(text : std::string_view, emitter : &mut JsNodeEmitter) {
        unsafe {
        var i = 0u;
        while(i < text.size()) {
            const c1 = (text.data()[i] as uint) & 0xFF;
            if (c1 < 0x80) {
                if (c1 == '`' as uint) {
                    emitter.emit_text("\\`");
                } else {
                    emitter.emit_char(c1 as char);
                }
                i++;
            } else if ((c1 & 0xE0) == 0xC0) {
                if (i + 1 < text.size()) {
                    const c2 = (text.data()[i+1] as uint) & 0xFF;
                    const codepoint = ((c1 & (0x1F as uint)) << 6u) | (c2 & (0x3F as uint));
                    emitter.emit_text("\\u{");
                    escape_append_hex(emitter, codepoint);
                    emitter.emit_char('}');
                    i += 2;
                } else { i++; }
            } else if ((c1 & 0xF0) == 0xE0) {
                if (i + 2 < text.size()) {
                    const c2 = (text.data()[i+1] as uint) & 0xFF;
                    const c3 = (text.data()[i+2] as uint) & 0xFF;
                    const codepoint = ((c1 & (0x0F as uint)) << 12u) | ((c2 & (0x3F as uint)) << 6u) | (c3 & (0x3F as uint));
                    emitter.emit_text("\\u{");
                    escape_append_hex(emitter, codepoint);
                    emitter.emit_char('}');
                    i += 3;
                } else { i++; }
            } else if ((c1 & 0xF8) == 0xF0) {
                if (i + 3 < text.size()) {
                    const c2 = (text.data()[i+1] as uint) & 0xFF;
                    const c3 = (text.data()[i+2] as uint) & 0xFF;
                    const c4 = (text.data()[i+3] as uint) & 0xFF;
                    const codepoint = ((c1 & (0x07 as uint)) << 18u) | ((c2 & (0x3F as uint)) << 12u) | ((c3 & (0x3F as uint)) << 6u) | (c4 & (0x3F as uint));
                    emitter.emit_text("\\u{");
                    escape_append_hex(emitter, codepoint);
                    emitter.emit_char('}');
                    i += 4;
                } else { i++; }
            } else {
                i++;
            }
        }

        }
    }

// Emit the declarator list of a `var`/`const`/`let` statement (everything after
// the keyword): `a = 1, b, c = 3`. Handles chained declarators in `next`.
public unsafe func emit_js_var_decl_items(decl : *mut JsVarDecl, emitter : &mut JsNodeEmitter, universal_mode : bool) {
        unsafe {
        var d = decl
        while(d != null) {
            if(d != decl) { emitter.emit_text(", ") }
            if(d.pattern != null) {
                convert_js_node(d.pattern, emitter, universal_mode)
            } else {
                emitter.emit_text(&d.name)
            }
            if(d.value != null) {
                emitter.emit_text(" = ")
                convert_js_node(d.value, emitter, universal_mode)
            }
            d = d.next
        }

        }
    }

public unsafe func convert_js_node(node : *mut JsNode, emitter : &mut JsNodeEmitter, universal_mode : bool = false) {
        unsafe {
        switch(node.kind) {
            JsNodeKind.VarDecl => {
                var varDecl = node as *mut JsVarDecl
                if(varDecl.keyword.empty()) {
                    emitter.emit_text("var ")
                } else {
                    emitter.emit_text(&varDecl.keyword)
                    emitter.emit_text(" ")
                }
                emit_js_var_decl_items(varDecl, emitter, universal_mode)
                emitter.emit_text(";")
            }
            JsNodeKind.Literal => {
                var literal = node as *mut JsLiteral
                const val = literal.value
                if (val.size() >= 2 && (val.at(0) == '\'' || val.at(0) == '\"' || val.at(0) == '`')) {
                    emitter.emit_char(val.at(0));
                    if(universal_mode) {
                        // universal round-trips raw literal text
                        const innerText = unsafe(std::string_view(val.data() + 1, val.size() - 2))
                        emitter.emit_text(&innerText);
                    } else {
                        const escaped_view = unsafe(std::string_view(val.data() + 1, val.size() - 2))
                        escape_js_text(escaped_view, emitter);
                    }
                    emitter.emit_char(val.at(0));
                } else {
                    emitter.emit_text(&val)
                }
            }
            JsNodeKind.Identifier => {
                var id = node as *mut JsIdentifier
                emitter.emit_text(&id.value)
            }
            JsNodeKind.ChemicalValue => {
                var chem = node as *mut JsChemicalValue
                emitter.flush()
                emitter.emit_chemical_value(chem.value)
            }
            JsNodeKind.FunctionCall => {
                var call = node as *mut JsFunctionCall
                convert_js_node(call.callee, emitter, universal_mode)
                if(call.optional) { emitter.emit_text("?.(") } else { emitter.emit_text("(") }
                var i = 0u
                while(i < call.args.size()) {
                    if(i > 0) emitter.emit_text(", ")
                    convert_js_node(call.args.at(i), emitter)
                    i++
                }
                emitter.emit_text(")")
            }
            JsNodeKind.Block => {
                var block = node as *mut JsBlock
                emitter.emit_text("{")
                var i = 0u
                while(i < block.statements.size()) {
                    convert_js_node(block.statements.at(i), emitter)
                    i++
                }
                emitter.emit_text("}")
            }
            JsNodeKind.If => {
                var ifStmt = node as *mut JsIf
                emitter.emit_text("if(")
                convert_js_node(ifStmt.condition, emitter, universal_mode)
                emitter.emit_text(")")
                convert_js_node(ifStmt.thenBlock, emitter, universal_mode)
                if(ifStmt.elseBlock != null) {
                    emitter.emit_text(" else ")
                    convert_js_node(ifStmt.elseBlock, emitter, universal_mode)
                }
            }
            JsNodeKind.Return => {
                var ret = node as *mut JsReturn
                emitter.emit_text("return")
                if(ret.value != null) {
                    emitter.emit_text(" ")
                    convert_js_node(ret.value, emitter, universal_mode)
                } else if(!universal_mode && emitter.has_jsx_parent()) {
                    emitter.emit_text(" $c_root")
                }
                emitter.emit_text(";")
            }
            JsNodeKind.BinaryOp => {
                var binOp = node as *mut JsBinaryOp
                if(!universal_mode && binOp.left != null && binOp.left.kind == JsNodeKind.Ternary) {
                    emitter.emit_text("(")
                    convert_js_node(binOp.left, emitter, universal_mode)
                    emitter.emit_text(")")
                } else {
                    convert_js_node(binOp.left, emitter, universal_mode)
                }
                emitter.emit_text(" ")
                emitter.emit_text(&binOp.op)
                emitter.emit_text(" ")
                if(!universal_mode && binOp.right != null && binOp.right.kind == JsNodeKind.Ternary) {
                    emitter.emit_text("(")
                    convert_js_node(binOp.right, emitter, universal_mode)
                    emitter.emit_text(")")
                } else {
                    convert_js_node(binOp.right, emitter, universal_mode)
                }
            }
            JsNodeKind.FunctionDecl => {
                var func_decl = node as *mut JsFunctionDecl
                const is_anon = func_decl.name.empty()
                if(is_anon) emitter.emit_char('(');
                if(func_decl.is_async) emitter.emit_text("async ")
                emitter.emit_text("function")
                if(func_decl.is_generator) emitter.emit_text("*")
                if(!is_anon) {
                    emitter.emit_text(" ")
                    emitter.emit_text(&func_decl.name)
                }
                emitter.emit_text("(")
                var i = 0u
                while(i < func_decl.params.size()) {
                    if(i > 0) emitter.emit_text(", ")
                    var param = func_decl.params.get_ptr(i)
                    emitter.emit_text(&param.name)
                    if(param.default_value != null) {
                        emitter.emit_text(" = ")
                        convert_js_node(param.default_value, emitter, universal_mode)
                    }
                    i++
                }
                emitter.emit_text(")")
                convert_js_node(func_decl.body, emitter, universal_mode)
                if(is_anon) emitter.emit_char(')');
            }
            JsNodeKind.MemberAccess => {
                var access = node as *mut JsMemberAccess
                convert_js_node(access.object, emitter, universal_mode)
                if(access.optional) { emitter.emit_text("?.") } else { emitter.emit_text(".") }
                emitter.emit_text(&access.property)
            }
            JsNodeKind.ExpressionStatement => {
                var stmt = node as *mut JsExpressionStatement
                convert_js_node(stmt.expression, emitter, universal_mode)
                emitter.emit_text(";")
            }
            JsNodeKind.ArrowFunction => {
                var arrow = node as *mut JsArrowFunction
                if(arrow.is_async) emitter.emit_text("async ")
                emitter.emit_text("(")
                var i = 0u
                while(i < arrow.params.size()) {
                    if(i > 0) emitter.emit_text(", ")
                    var param = arrow.params.get_ptr(i)
                    emitter.emit_text(&param.name)
                    if(param.default_value != null) {
                        emitter.emit_text(" = ")
                        convert_js_node(param.default_value, emitter, universal_mode)
                    }
                    i++
                }
                emitter.emit_text(") => ")
            
                // Check if body is a block or expression
                if(arrow.body != null) {
                    var bodyNode = arrow.body as *mut JsNode
                    if(bodyNode.kind == JsNodeKind.Block) {
                        convert_js_node(arrow.body, emitter, universal_mode)
                    } else {
                        convert_js_node(arrow.body, emitter, universal_mode)
                    }
                }
            }
            JsNodeKind.ArrayLiteral => {
                var arr = node as *mut JsArrayLiteral
                emitter.emit_text("[")
                var i = 0u
                while(i < arr.elements.size()) {
                    if(i > 0) emitter.emit_text(", ")
                    var elem = arr.elements.at(i)
                    if(elem != null) {
                        convert_js_node(elem, emitter, universal_mode)
                    }
                    i++
                }
                emitter.emit_text("]")
            }
            JsNodeKind.ArrayDestructuring => {
                var arr = node as *mut JsArrayLiteral
                emitter.emit_text("[")
                var i = 0u
                while(i < arr.elements.size()) {
                    if(i > 0) emitter.emit_text(", ")
                    var elem = arr.elements.at(i)
                    if(elem != null) {
                        convert_js_node(elem, emitter, universal_mode)
                    }
                    i++
                }
                emitter.emit_text("]")
            }
            JsNodeKind.IndexAccess => {
                var access = node as *mut JsIndexAccess
                convert_js_node(access.object, emitter, universal_mode)
                if(access.optional) { emitter.emit_text("?[") } else { emitter.emit_text("[") }
                convert_js_node(access.index, emitter, universal_mode)
                emitter.emit_text("]")
            }
            JsNodeKind.ObjectLiteral => {
                var obj = node as *mut JsObjectLiteral
                emitter.emit_text("{ ")
                var i = 0u
                while(i < obj.properties.size()) {
                    if(i > 0) emitter.emit_text(", ")
                    var prop = obj.properties.at(i)
                    if(prop.value != null && prop.value.kind == JsNodeKind.Spread) {
                        convert_js_node(prop.value, emitter, universal_mode)
                    } else {
                        emitter.emit_text(&prop.key)
                        emitter.emit_text(": ")
                        convert_js_node(prop.value, emitter, universal_mode)
                    }
                    i++
                }
                emitter.emit_text(" }")
            }
            JsNodeKind.For => {
                var forStmt = node as *mut JsFor
                emitter.emit_text("for(")
                if(forStmt.init != null) {
                    // Init might be VarDecl or ExpressionStatement
                    // We need to output it without the trailing ; that statements add
                    var initNode = forStmt.init as *mut JsNode
                    if(initNode.kind == JsNodeKind.VarDecl) {
                        var decl = forStmt.init as *mut JsVarDecl
                        emitter.emit_text(&decl.keyword)
                        emitter.emit_text(" ")
                        emit_js_var_decl_items(decl, emitter, universal_mode)
                    } else if(initNode.kind == JsNodeKind.ExpressionStatement) {
                        var stmt = forStmt.init as *mut JsExpressionStatement
                        convert_js_node(stmt.expression, emitter, universal_mode)
                    } else {
                        convert_js_node(forStmt.init, emitter, universal_mode)
                    }
                }
                emitter.emit_text("; ")
                if(forStmt.condition != null) {
                    convert_js_node(forStmt.condition, emitter, universal_mode)
                }
                emitter.emit_text("; ")
                if(forStmt.update != null) {
                    convert_js_node(forStmt.update, emitter, universal_mode)
                }
                emitter.emit_text(")")
                convert_js_node(forStmt.body, emitter, universal_mode)
            }
            JsNodeKind.ForIn => {
                var forIn = node as *mut JsForIn
                emitter.emit_text("for(")
                // Special handling for VarDecl in loop header to avoid semicolon
                var initNode = forIn.left
                if(initNode.kind == JsNodeKind.VarDecl) {
                     var decl = initNode as *mut JsVarDecl
                     emitter.emit_text(&decl.keyword)
                     emitter.emit_text(" ")
                     if(decl.pattern != null) { convert_js_node(decl.pattern, emitter, universal_mode) } else { emitter.emit_text(&decl.name) }
                } else if(initNode.kind == JsNodeKind.ExpressionStatement) {
                     var stmt = initNode as *mut JsExpressionStatement
                     convert_js_node(stmt.expression, emitter, universal_mode)
                } else {
                     convert_js_node(initNode, emitter, universal_mode)
                }
                emitter.emit_text(" in ")
                convert_js_node(forIn.right, emitter, universal_mode)
                emitter.emit_text(")")
                convert_js_node(forIn.body, emitter, universal_mode)
            }
            JsNodeKind.ForOf => {
                var forOf = node as *mut JsForOf
                emitter.emit_text("for(")
                var initNode = forOf.left
                if(initNode.kind == JsNodeKind.VarDecl) {
                     var decl = initNode as *mut JsVarDecl
                     emitter.emit_text(&decl.keyword)
                     emitter.emit_text(" ")
                     if(decl.pattern != null) { convert_js_node(decl.pattern, emitter, universal_mode) } else { emitter.emit_text(&decl.name) }
                } else if(initNode.kind == JsNodeKind.ExpressionStatement) {
                     var stmt = initNode as *mut JsExpressionStatement
                     convert_js_node(stmt.expression, emitter, universal_mode)
                } else {
                     convert_js_node(initNode, emitter, universal_mode)
                }
                emitter.emit_text(" of ")
                convert_js_node(forOf.right, emitter, universal_mode)
                emitter.emit_text(")")
                convert_js_node(forOf.body, emitter, universal_mode)
            }
            JsNodeKind.While => {
                var whileStmt = node as *mut JsWhile
                emitter.emit_text("while(")
                convert_js_node(whileStmt.condition, emitter, universal_mode)
                emitter.emit_text(")")
                convert_js_node(whileStmt.body, emitter, universal_mode)
            }
            JsNodeKind.DoWhile => {
                var doWhile = node as *mut JsDoWhile
                emitter.emit_text("do ")
                convert_js_node(doWhile.body, emitter, universal_mode)
                emitter.emit_text(" while(")
                convert_js_node(doWhile.condition, emitter, universal_mode)
                emitter.emit_text(");")
            }
            JsNodeKind.Break => {
                emitter.emit_text("break;")
            }
            JsNodeKind.Continue => {
                emitter.emit_text("continue;")
            }
            JsNodeKind.Switch => {
                var switchStmt = node as *mut JsSwitch
                emitter.emit_text("switch(")
                convert_js_node(switchStmt.discriminant, emitter, universal_mode)
                emitter.emit_text(") {")
                var i = 0u
                while(i < switchStmt.cases.size()) {
                    var c = switchStmt.cases.get_ptr(i)
                    if(c.test == null) {
                        emitter.emit_text("default:")
                    } else {
                        emitter.emit_text("case ")
                        convert_js_node(c.test, emitter, universal_mode)
                        emitter.emit_text(":")
                    }
                    var j = 0u
                    while(j < c.body.size()) {
                        convert_js_node(c.body.at(j), emitter)
                        j++
                    }
                    i++
                }
                emitter.emit_text("}")
            }
            JsNodeKind.Throw => {
                var throwStmt = node as *mut JsThrow
                emitter.emit_text("throw ")
                convert_js_node(throwStmt.argument, emitter, universal_mode)
                emitter.emit_text(";")
            }
            JsNodeKind.TryCatch => {
                var tryCatch = node as *mut JsTryCatch
                emitter.emit_text("try ")
                convert_js_node(tryCatch.tryBlock, emitter, universal_mode)
                if(tryCatch.catchBlock != null) {
                    emitter.emit_text(" catch")
                    if(!tryCatch.catchParam.empty()) {
                        emitter.emit_text("(")
                        emitter.emit_text(&tryCatch.catchParam)
                        emitter.emit_text(")")
                    }
                    emitter.emit_text(" ")
                    convert_js_node(tryCatch.catchBlock, emitter, universal_mode)
                }
                if(tryCatch.finallyBlock != null) {
                    emitter.emit_text(" finally ")
                    convert_js_node(tryCatch.finallyBlock, emitter, universal_mode)
                }
            }
            JsNodeKind.Ternary => {
                var tern = node as *mut JsTernary
                emitter.emit_text("(");
                convert_js_node(tern.condition, emitter, universal_mode);
                emitter.emit_text(" ? ");
                convert_js_node(tern.consequent, emitter, universal_mode);
                emitter.emit_text(" : ");
                convert_js_node(tern.alternate, emitter, universal_mode);
                emitter.emit_text(")");
            }
            JsNodeKind.UnaryOp => {
                var unary = node as *mut JsUnaryOp
                if(unary.prefix) {
                    emitter.emit_text(&unary.operator)
                    // Check if operator needs a space (if it's a word)
                    if(unary.operator.size() > 2 && unsafe(isalpha(unary.operator.at(0) as int))) {
                         emitter.emit_text(" ")
                    }
                    convert_js_node(unary.operand, emitter, universal_mode)
                } else {
                    convert_js_node(unary.operand, emitter, universal_mode)
                    emitter.emit_text(&unary.operator)
                }
            }
            JsNodeKind.Spread => {
                var spread = node as *mut JsSpread
                emitter.emit_text("...")
                convert_js_node(spread.argument, emitter, universal_mode)
            }
            JsNodeKind.ClassDecl => {
                var cls = node as *mut JsClassDecl
                emitter.emit_text("class ")
                if(!cls.name.empty()) {
                    emitter.emit_text(&cls.name)
                    emitter.emit_text(" ")
                }
                if(!cls.superClass.empty()) {
                    emitter.emit_text("extends ")
                    emitter.emit_text(&cls.superClass)
                    emitter.emit_text(" ")
                }
                emitter.emit_text("{")
                var i = 0u
                while(i < cls.methods.size()) {
                    var method = cls.methods.get_ptr(i)
                    if(method.is_static) emitter.emit_text("static ")
                    emitter.emit_text(&method.name)
                    emitter.emit_text("(")
                    var j = 0u
                    while(j < method.params.size()) {
                        if(j > 0) emitter.emit_text(", ")
                        var param = method.params.get_ptr(j)
                        emitter.emit_text(&param.name)
                        if(param.default_value != null) {
                            emitter.emit_text(" = ")
                            convert_js_node(param.default_value, emitter, universal_mode)
                        }
                        j++
                    }
                    emitter.emit_text(") ")
                    convert_js_node(method.body, emitter, universal_mode)
                    i++
                }
                emitter.emit_text("}")
            }
            JsNodeKind.Debugger => {
                 emitter.emit_text("debugger;")
            }
            JsNodeKind.Import => {
                 var imp = node as *mut JsImport
                 emitter.emit_text("import ")
                 if(!imp.specifiers.empty()) {
                     if(imp.specifiers.at(0).imported.equals(std::string_view("default"))) {
                         emitter.emit_text(&imp.specifiers.at(0).local)
                         if(imp.specifiers.size() > 1) {
                             emitter.emit_text(", {")
                             var i = 1u
                             var found = false
                             while(i < imp.specifiers.size()) {
                                 if(found) emitter.emit_text(", ")
                                 var s = imp.specifiers.get_ptr(i)
                                 if(!s.imported.equals(std::string_view("*"))) {
                                      emitter.emit_text(&s.imported)
                                      if(!s.imported.equals(&s.local)) {
                                           emitter.emit_text(" as ")
                                           emitter.emit_text(&s.local)
                                      }
                                      found = true
                                 }
                                 i++
                             }
                             emitter.emit_text("}")
                         }
                     } else if(imp.specifiers.at(0).imported.equals(std::string_view("*"))) {
                         emitter.emit_text("* as ")
                         emitter.emit_text(&imp.specifiers.at(0).local)
                     } else {
                         emitter.emit_text("{")
                         var i = 0u
                         while(i < imp.specifiers.size()) {
                             if(i > 0) emitter.emit_text(", ")
                             var s = imp.specifiers.get_ptr(i)
                             emitter.emit_text(&s.imported)
                             if(!s.imported.equals(&s.local)) {
                                  emitter.emit_text(" as ")
                                  emitter.emit_text(&s.local)
                             }
                             i++
                         }
                         emitter.emit_text("}")
                     }
                     emitter.emit_text(" from ")
                 }
                 emitter.emit_text(&imp.source)
                 emitter.emit_text(";")
            }
            JsNodeKind.Export => {
                 var jsExp = node as *mut JsExport
                 emitter.emit_text("export ")
                 if(jsExp.is_default) emitter.emit_text("default ")
                 if(jsExp.declaration != null) {
                     convert_js_node(jsExp.declaration, emitter, universal_mode)
                     if(jsExp.is_default &&
                        jsExp.declaration.kind != JsNodeKind.FunctionDecl &&
                        jsExp.declaration.kind != JsNodeKind.ClassDecl) {
                         emitter.emit_text(";")
                     }
                 }
            }
            JsNodeKind.Yield => {
                 var yld = node as *mut JsYield
                 emitter.emit_text("yield")
                 if(yld.delegate) emitter.emit_text("*")
                 if(yld.argument != null) {
                     emitter.emit_text(" ")
                     convert_js_node(yld.argument, emitter, universal_mode)
                 }
            }
            JsNodeKind.JSXText => {
                var text = node as *mut JsJSXText
                emitter.emit_text(&text.value)
            }
            JsNodeKind.JSXExpressionContainer => {
                var container = node as *mut JsJSXExpressionContainer
                emitter.emit_char('{')
                if(container.expression != null) {
                    convert_js_node(container.expression, emitter, universal_mode)
                }
                emitter.emit_char('}')
            }
            JsNodeKind.JSXAttribute => {
                var attr = node as *mut JsJSXAttribute
                emitter.emit_text(&attr.name)
                if(attr.value != null) {
                    emitter.emit_char('=')
                    convert_js_node(attr.value, emitter, universal_mode)
                }
            }
            JsNodeKind.JSXSpreadAttribute => {
                var spread = node as *mut JsJSXSpreadAttribute
                emitter.emit_text("{...")
                convert_js_node(spread.argument, emitter, universal_mode)
                emitter.emit_char('}')
            }
            JsNodeKind.JSXElement => {
                var elem = node as *mut JsJSXElement
                emitter.emit_char('<')
                convert_js_node(elem.opening.tagName, emitter, universal_mode)
                var i = 0u
                while(i < elem.opening.attributes.size()) {
                    emitter.emit_char(' ')
                    convert_js_node(elem.opening.attributes.at(i), emitter)
                    i++
                }
                if(elem.opening.selfClosing) {
                    emitter.emit_text(" />")
                    return
                }
                emitter.emit_char('>')
                i = 0u
                while(i < elem.children.size()) {
                    convert_js_node(elem.children.at(i), emitter)
                    i++
                }
                emitter.emit_text("</")
                convert_js_node(elem.closing.tagName, emitter, universal_mode)
                emitter.emit_char('>')
            }
            JsNodeKind.JSXFragment => {
                var frag = node as *mut JsJSXFragment
                emitter.emit_text("<>")
                var i = 0u
                while(i < frag.children.size()) {
                    convert_js_node(frag.children.at(i), emitter)
                    i++
                }
                emitter.emit_text("</>")
            }
            JsNodeKind.Paren => {
                var paren = node as *mut JsParen
                emitter.emit_char('(')
                convert_js_node(paren.expression, emitter, universal_mode)
                emitter.emit_char(')')
            }
            default => {
                // Router declaration nodes (RouterDecl/RouteDecl/RouteHook) are
                // consumed by universal_cbi's dedicated router converter, never by
                // this generic printer.
            }
        }

        }
    }

public unsafe func convert_js_root(root : *mut JsRoot, emitter : &mut JsNodeEmitter) {
        unsafe {
        var i = 0u
        while(i < root.statements.size()) {
            convert_js_node(root.statements.at(i), emitter, false)
            i++
        }
        emitter.flush()

        }
    }
