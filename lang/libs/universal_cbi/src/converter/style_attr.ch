func append_style_js_node_text(node : *mut JsNode, out : &mut std::string) : bool {
        unsafe {
        if(node == null) return false;
        switch(node.kind) {
            JsNodeKind.Literal => {
                out.append_view(strip_js_string_quotes((node as *mut JsLiteral).value));
                return true;
            }
            JsNodeKind.Identifier => {
                out.append_view(&(node as *mut JsIdentifier).value);
                return true;
            }
            JsNodeKind.MemberAccess => {
                const mem = node as *mut JsMemberAccess;
                if(!append_js_node_text(mem.object, out)) return false;
                out.append('.');
                out.append_view(&mem.property);
                return true;
            }
            JsNodeKind.IndexAccess => {
                const idx = node as *mut JsIndexAccess;
                if(!append_js_node_text(idx.object, out)) return false;
                out.append('[');
                if(!append_js_node_text(idx.index, out)) return false;
                out.append(']');
                return true;
            }
            JsNodeKind.UnaryOp => {
                const unary = node as *mut JsUnaryOp;
                if(unary.prefix) {
                    out.append_view(&unary.operator);
                    if(unary.operator.size() > 2 && unsafe(isalpha(unary.operator.at(0) as int))) {
                        out.append(' ');
                    }
                    return append_js_node_text(unary.operand, out);
                }
                if(!append_js_node_text(unary.operand, out)) return false;
                out.append_view(&unary.operator);
                return true;
            }
            JsNodeKind.BinaryOp => {
                const bin = node as *mut JsBinaryOp;
                if(bin.left != null && bin.left.kind == JsNodeKind.Ternary) {
                    out.append('(');
                    if(!append_js_node_text(bin.left, out)) return false;
                    out.append(')');
                } else {
                    if(!append_js_node_text(bin.left, out)) return false;
                }
                out.append(' ');
                out.append_view(&bin.op);
                out.append(' ');
                if(bin.right != null && bin.right.kind == JsNodeKind.Ternary) {
                    out.append('(');
                    if(!append_js_node_text(bin.right, out)) return false;
                    out.append(')');
                    return true;
                }
                return append_js_node_text(bin.right, out);
            }
            JsNodeKind.Ternary => {
                 const tern = node as *mut JsTernary;
                 out.append('(');
                 if(!append_js_node_text(tern.condition, out)) return false;
                 out.append_view(" ? ");
                 if(!append_js_node_text(tern.consequent, out)) return false;
                 out.append_view(" : ");
                 const final = append_js_node_text(tern.alternate, out);
                 out.append(')');
                 return final;
            }
            JsNodeKind.Paren => {
                 out.append('(');
                 if(!append_js_node_text((node as *mut JsParen).expression, out)) return false;
                 out.append(')');
                 return true;
            }
            JsNodeKind.FunctionCall => {            const call = node as *mut JsFunctionCall;
                if(!append_js_node_text(call.callee, out)) return false;
                out.append('(');
                for(var i : uint = 0; i < call.args.size(); i++) {
                    if(i > 0) out.append_view(", ");
                    if(!append_js_node_text(call.args.at(i), out)) return false;
                }
                out.append(')');
                return true;
            }
            JsNodeKind.ArrayLiteral, JsNodeKind.ArrayDestructuring => {
                const arr = node as *mut JsArrayLiteral;
                out.append('[');
                for(var i : uint = 0; i < arr.elements.size(); i++) {
                    if(i > 0) out.append_view(", ");
                    const elem = arr.elements.at(i);
                    if(elem != null && !append_js_node_text(elem, out)) return false;
                }
                out.append(']');
                return true;
            }
            JsNodeKind.ObjectLiteral => {
                const obj = node as *mut JsObjectLiteral;
                out.append('{');
                for(var i : uint = 0; i < obj.properties.size(); i++) {
                    if(i > 0) out.append_view(", ");
                    const prop = obj.properties.at(i);
                    if(prop.value != null && prop.value.kind == JsNodeKind.Spread) {
                        if(!append_js_node_text(prop.value, out)) return false;
                    } else {
                        out.append_view(&prop.key);
                        out.append_view(": ");
                        if(!append_js_node_text(prop.value, out)) return false;
                    }
                }
                out.append('}');
                return true;
            }
            default => return false
        }

        }
    }

func append_kebab_case(input: std::string_view, out: &mut std::string) {
        unsafe {
        // Vendor-prefixed properties keep their leading dash in CSS:
        // `WebkitTransform` -> `-webkit-transform`, `MozBoxSizing` ->
        // `-moz-box-sizing`, `msTransform` -> `-ms-transform`, `OTransform`
        // -> `-o-transform`. React's rule: a leading capital gains a dash,
        // and a leading lowercase `ms` before a capital does too.
        if(input.size() >= 2 && input.at(0) == 'm' && input.at(1) == 's' &&
            input.size() >= 3 && input.at(2) >= 'A' && input.at(2) <= 'Z') {
            out.append('-');
        } else if(input.size() >= 1 && input.at(0) >= 'A' && input.at(0) <= 'Z') {
            out.append('-');
        }
        for (var i: uint = 0; i < input.size(); i++) {
            const c = input.at(i);
            if (c >= 'A' && c <= 'Z') {
                // Add a hyphen if it's not the very first character
                if (i > 0) {
                    out.append('-');
                }
                // Convert to lowercase (ASCII offset)
                out.append((c + 32) as char);
            } else {
                out.append(c);
            }
        }

        }
    }

// Builds the SSR `style` attribute text from a JSX style object literal. Only
// statically-known values are included: string/number literals. Props reads,
// state reads and expressions are skipped entirely — leaking raw JS source text
// (e.g. `background-color:props.bg`) into the HTML attribute would corrupt the
// style, and the client bundle re-evaluates those reactively on hydration.
func build_js_node_text_view_style_attr(builder : *mut ASTBuilder, obj : *mut JsObjectLiteral) : std::string_view {
        unsafe {
        var out = std::string();
        var wrote = false;
        for(var i : uint = 0; i < obj.properties.size(); i++) {
            const prop = obj.properties.at(i);
            if(prop.value == null || prop.value.kind == JsNodeKind.Spread) return view("");
            if(prop.value.kind != JsNodeKind.Literal) continue;
            if(wrote) out.append(';');
            wrote = true;
            const stripped = strip_js_string_quotes(prop.key);
            if(stripped.size() < prop.key.size()) {
                // quotes were stripped from property key
                out.append_view(&stripped);
            } else {
                // quotes weren't stripped from property key
                // must make sure borderRadius translates to border-radius
                append_kebab_case(prop.key, &mut out);
            }
            out.append(':');
            if(!append_style_js_node_text(prop.value, &mut out)) {
                out.clear();
                return std::string_view();
            }
        }
        return builder.allocate_view(out.to_view());

        }
    }
