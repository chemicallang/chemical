
func (str : &std::string) view() : std::string_view {
    return unsafe(std::string_view(str.data(), str.size()));
}

// The lexer hands attribute values over with their delimiters still attached, so
// both attribute emission and the <script> type classification have to unquote
// them. One definition of that lives in html_parser so the two cannot drift.
func strip_js_string_quotes(value : std::string_view) : std::string_view {
    return html_unquote_attribute_value(value)
}

func html_named_entity_code(name : std::string_view) : int {
    if(name.equals(std::string_view("lt"))) { return 60; }
    if(name.equals(std::string_view("gt"))) { return 62; }
    if(name.equals(std::string_view("amp"))) { return 38; }
    if(name.equals(std::string_view("quot"))) { return 34; }
    if(name.equals(std::string_view("apos"))) { return 39; }
    if(name.equals(std::string_view("#39"))) { return 39; }
    if(name.equals(std::string_view("nbsp"))) { return 160; }
    return -1;
}

func html_entity_numeric_code(name : std::string_view) : int {
    if(name.size() < 2 || name.at(0) != '#') { return -1; }
    var hex = false;
    if(name.at(1) == 'x' || name.at(1) == 'X') { hex = true; }
    var start : size_t = 1;
    if(hex) { start = 2; }
    if(start >= name.size()) { return -1; }
    var value : int = 0;
    var i : size_t = start;
    while(i < name.size()) {
        const c = name.at(i);
        var d : int = -1;
        if(c >= '0' && c <= '9') { d = (c as int) - 48; }
        else if(hex && c >= 'a' && c <= 'f') { d = (c as int) - 87; }
        else if(hex && c >= 'A' && c <= 'F') { d = (c as int) - 55; }
        else { return -1; }
        var base : int = 10;
        if(hex) { base = 16; }
        value = value * base + d;
        i++;
    }
    return value;
}

func append_utf8_codepoint_html(str : &mut std::string, cp : int) {
    const c = cp as uint32_t;
    if(c < 0x80) {
        str.append(c as char);
    } else if(c < 0x800) {
        str.append((0xC0 | (c >> 6)) as char);
        str.append((0x80 | (c & 0x3F)) as char);
    } else if(c < 0x10000) {
        str.append((0xE0 | (c >> 12)) as char);
        str.append((0x80 | ((c >> 6) & 0x3F)) as char);
        str.append((0x80 | (c & 0x3F)) as char);
    } else {
        str.append((0xF0 | (c >> 18)) as char);
        str.append((0x80 | ((c >> 12) & 0x3F)) as char);
        str.append((0x80 | ((c >> 6) & 0x3F)) as char);
        str.append((0x80 | (c & 0x3F)) as char);
    }
}

// Decodes HTML character references in #html text/attribute source so that the
// emitted client vnode strings match what the browser renders from the SSR
// markup (e.g. "&lt;" -> "<", "&#8594;" -> "->"). A bare "&" and unknown
// references are preserved. Only known named and numeric forms are replaced.
func decode_html_entities(text : std::string_view) : std::string {
    var out = std::string();
    out.reserve(text.size());
    var i : size_t = 0;
    while(i < text.size()) {
        const ch = text.at(i);
        if(ch != '&') { out.append(ch); i++; continue; }
        var semi : size_t = i + 1;
        var maxi : size_t = i + 12;
        if(maxi > text.size()) { maxi = text.size(); }
        while(semi < maxi && text.at(semi) != ';') { semi++; }
        if(semi >= maxi) { out.append(ch); i++; continue; }
        const name = unsafe(std::string_view(text.data() + i + 1, semi - i - 1));
        var code = html_named_entity_code(name);
        if(code < 0) { code = html_entity_numeric_code(name); }
        if(code < 0) { out.append(ch); i++; continue; }
        append_utf8_codepoint_html(&mut out, code);
        i = semi + 1;
    }
    return out;
}

// Table-structure elements whose direct children must not be generic wrapper
// elements (a <span> inside <tr>/<table> is foster-parented and corrupts the
// table). Universal components directly inside one of these use a comment
// hydration boundary instead of a <span>.
func is_table_structure_element(name : std::string_view) : bool {
    if(name.equals(std::string_view("table"))) { return true; }
    if(name.equals(std::string_view("thead"))) { return true; }
    if(name.equals(std::string_view("tbody"))) { return true; }
    if(name.equals(std::string_view("tfoot"))) { return true; }
    if(name.equals(std::string_view("tr"))) { return true; }
    if(name.equals(std::string_view("colgroup"))) { return true; }
    return false;
}

func find_attribute(element : *mut HtmlElement, name : std::string_view) : *mut HtmlAttribute {
        unsafe {
        for(var i : uint = 0; i < element.attributes.size(); i++) {
            const attr = element.attributes.at(i);
            if(attr.name.equals(&name)) return attr;
        }
        return null;

        }
    }

func append_escaped_single_quoted(out : &mut std::string, value : std::string_view) {
    for(var i : uint = 0; i < value.size(); i++) {
        const c = value.at(i);
        switch(c) {
            '\\' => out.append_view("\\\\")
            '\'' => out.append_view("\\'")
            '\n' => out.append_view("\\n")
            '\r' => out.append_view("\\r")
            '\t' => out.append_view("\\t")
            default => out.append(c)
        }
    }
}

func (converter : &mut ASTConverter) resolve_and_put_prop(element : *mut HtmlElement, path : std::string_view) {
        unsafe {
        const builder = converter.builder
        const loc = intrinsics::get_raw_location()
    
        var dotPos : uint = 0;
        while(dotPos < path.size() && path.data()[dotPos] != '.') dotPos++;

        var attrName = if(dotPos == path.size()) path else unsafe(std::string_view(path.data(), dotPos));
    
        var attr = find_attribute(element, attrName);
        if(attr == null) return;
    
        if(attr.value == null) return;
    
        if(dotPos == path.size()) {
            switch(attr.value.kind) {
                AttributeValueKind.Text, AttributeValueKind.Number => {
                    const val = attr.value as *mut TextAttributeValue;
                    converter.str.append_view(strip_js_string_quotes(val.text));
                }
                AttributeValueKind.Chemical => {
                    const val = attr.value as *mut ChemicalAttributeValue;
                    converter.put_chemical_value_in(val.value);
                }
                AttributeValueKind.ChemicalValues => {
                    const val = attr.value as *mut ChemicalAttributeValues;
                    for(var i : uint = 0; i < val.values.size(); i++) {
                        converter.put_chemical_value_in(val.values.at(i));
                    }
                }
            }
        } else {
            if(attr.value.kind == AttributeValueKind.Chemical) {
                const val = attr.value as *mut ChemicalAttributeValue;
                var current : *mut Value = val.value;
            
                var remStart = dotPos + 1;
                while(remStart < path.size()) {
                    var nextDot = remStart;
                    while(nextDot < path.size() && path.data()[nextDot] != '.') nextDot++;
                
                    var part = unsafe(std::string_view(path.data() + remStart, nextDot - remStart));
                
                    var id = builder.make_identifier(&part, null, false, loc);
                    const chain = builder.make_access_chain(&std::span<*mut Value>([ current, id ]), loc)
                    current = chain as *mut Value;
                
                    if(nextDot == path.size()) break;
                    remStart = nextDot + 1;
                }
                converter.put_chemical_value_in(current);
            }
        }

        }
    }

func (converter : &mut ASTConverter) is_string_type(type : *mut BaseType) : bool {
        unsafe {
        const kind = type.getKind()
        if(kind == BaseTypeKind.String) return true;
        if(kind == BaseTypeKind.Pointer) {
            const ptrType = type as *PointerType;
            const child = ptrType.getChildType()
            if(child != null && child.getKind() == BaseTypeKind.IntN) {
                const intNType = child as *IntNType
                if(intNType.get_intn_type_kind() == IntNTypeKind.Char) {
                    return true
                }
            }
        }
        return false;

        }
    }

func generate_random_32bit() : uint32_t {
    return (unsafe(rand()) as uint32_t << 16) | unsafe(rand()) as uint32_t;
}

func (converter : &mut ASTConverter) escapeHtml(text : std::string_view) {
    html_escape_append(&mut converter.str, text);
}



func (converter : &mut ASTConverter) emit_append_html_call(value : *mut Value, len : size_t) {
        unsafe {
        const builder = converter.builder
        const location = intrinsics::get_raw_location()
        const support = converter.support
    
        var base = builder.make_identifier(std::string_view("page"), support.pageNode, false, location)
        var name = if (converter.in_head) std::string_view("append_head_raw") else std::string_view("append_html_raw")
        var fnPtr = if (converter.in_head) support.appendHeadFn else support.appendHtmlFn
        var id = builder.make_identifier(&name, fnPtr, false, location)
        const chain = builder.make_access_chain(&std::span<*mut Value>([ base, id ]), location)
        var call = builder.make_function_call_node(chain, converter.parent, location)
    
        var args = call.get_args()
        args.push(value)
        args.push(builder.make_ubigint_value(len, location))
    
        converter.vec.push(call as *mut ASTNode)

        }
    }

func (converter : &mut ASTConverter) emit_append_html_from_str(s : &mut std::string) {
        unsafe {
        if (s.empty()) return;
        const builder = converter.builder
        const location = intrinsics::get_raw_location()
        const size = s.size()
        const value = builder.make_string_value(builder.allocate_view(s.view()), location)
        s.clear()
        converter.emit_append_html_call(value, size)

        }
    }

// Recursively collect the static HTML representation of a child node into childHtml.
// Used by emit_universal_queue, which passes top-level component children to the
// client as `window.$__uni_html(...)`. That still transports child markup through
// JS; replacing it with boundary templates is part of the Phase 2 marker work.
func collect_child_html(ch : *mut HtmlChild, childHtml : *mut std::string) {
        unsafe {
        if(ch.kind == HtmlChildKind.Text) {
            const txt = ch as *mut HtmlText;
            childHtml.append_view(&txt.value);
        } else if(ch.kind == HtmlChildKind.Element) {
            const el = ch as *mut HtmlElement;
            childHtml.append('<');
            childHtml.append_view(&el.name);
            for(var ai : uint = 0; ai < el.attributes.size(); ai++) {
                const attr2 = el.attributes.at(ai);
                childHtml.append(' ');
                childHtml.append_view(&attr2.name);
                if(attr2.value != null && attr2.value.kind == AttributeValueKind.Text) {
                    const tv = attr2.value as *mut TextAttributeValue;
                    childHtml.append_view("=");
                    childHtml.append_view(&tv.text);
                }
            }
            if(el.isSelfClosing) {
                childHtml.append_view("/>");
            } else {
                childHtml.append('>');
                for(var ci : uint = 0; ci < el.children.size(); ci++) {
                    collect_child_html(el.children.at(ci), childHtml);
                }
                childHtml.append_view("</");
                childHtml.append_view(&el.name);
                childHtml.append('>');
            }
        } else if(ch.kind == HtmlChildKind.ChemicalValue) {
            childHtml.append_view("${}");
        } else if(ch.kind == HtmlChildKind.ChemicalNode) {
            childHtml.append_view("${}");
        }

        }
    }

// Counts the top-level DOM nodes a children list produces at SSR, so the client
// `$__uni_html` blob can advance past exactly those nodes during hydration.
// All text children count, including whitespace-only runs (which the html parser
// preserves inside <pre>).
func count_child_nodes(children : &std::vector<*mut HtmlChild>) : ubigint {
        unsafe {
        var n : ubigint = 0;
        for(var i : uint = 0; i < children.size(); i++) {
            const ch = children.at(i);
            if(ch.kind == HtmlChildKind.Element) n++;
            else if(ch.kind == HtmlChildKind.Text) n++;
        }
        return n;

        }
    }

// A Chemical value that can be emitted directly as a client vnode expression:
// `$_urn` accepts strings, numbers, booleans, arrays and vnodes at runtime. The
// value's JS serialization (put_js_value_in) covers exactly these primitive
// shapes; anything else (a state wrapper, a struct, an expressive string) still
// takes the legacy `$__uni_html` fallback.
//
// A Pointer is only a vnode when it is a C string (`*char`): the serializer
// writes every pointer with the char-pointer writer, so a `*int` would be
// emitted as a string. Lambdas and expressive strings are excluded explicitly
// even though their type kind might look scalar, because the serializer cannot
// reproduce them.
func child_value_can_be_vnode(value : *mut Value) : bool {
        unsafe {
        if(value == null) return false;
        const kind = value.getKind();
        if(kind == ValueKind.LambdaFunc || kind == ValueKind.ExpressiveString) return false;
        const type = value.getType();
        if(type == null) return false;
        switch(type.getKind()) {
            BaseTypeKind.IntN, BaseTypeKind.Float, BaseTypeKind.Double, BaseTypeKind.Bool,
            BaseTypeKind.String => return true;
            BaseTypeKind.Pointer => {
                const ptrType = type as *mut PointerType;
                const child = ptrType.getChildType();
                if(child == null || child.getKind() != BaseTypeKind.IntN) return false;
                const intNType = child as *mut IntNType;
                return intNType.get_intn_type_kind() == IntNTypeKind.Char;
            }
            BaseTypeKind.Array => return kind == ValueKind.ArrayValue;
            default => return false;
        }

        }
    }

func child_attr_can_be_vnode(attr : *mut HtmlAttribute) : bool {
        unsafe {
        if(attr.value == null) return true;
        if(attr.value.kind == AttributeValueKind.Text || attr.value.kind == AttributeValueKind.Number) return true;
        if(attr.value.kind == AttributeValueKind.Chemical) {
            const val = attr.value as *mut ChemicalAttributeValue;
            return child_value_can_be_vnode(val.value);
        }
        return false;

        }
    }

// Returns true when every child can be represented as a client vnode: text,
// comments, elements whose attributes are literal or JS-serializable Chemical
// values, universal component children, `{expr}` Chemical values with a
// supported type, and @if blocks whose branches are themselves representable.
// Chemical statements and non-universal (SSR-only) components still take the
// legacy `$__uni_html` fallback.
func children_are_static(children : &std::vector<*mut HtmlChild>) : bool {
        unsafe {
        for(var i : uint = 0; i < children.size(); i++) {
            const child = children.at(i);
            if(child.kind == HtmlChildKind.Text || child.kind == HtmlChildKind.Comment) continue;
            if(child.kind == HtmlChildKind.Element) {
                const element = child as *mut HtmlElement;
                // A nested component is only representable when it has a client
                // function to mount; SSR-only components (styled wrappers, plain
                // server components) have no vnode form.
                if(element.componentSignature != null &&
                   element.componentSignature.mountStrategy != MountStrategy.Universal) return false;
                if(element.name.equals(std::string_view("head"))) return false;
                for(var a : uint = 0; a < element.attributes.size(); a++) {
                    if(!child_attr_can_be_vnode(element.attributes.at(a))) return false;
                }
                if(!children_are_static(&element.children)) return false;
                continue;
            }
            if(child.kind == HtmlChildKind.ChemicalValue) {
                const v = child as *mut HtmlChemValueChild;
                // Raw values are markup, not vnodes: `$_urn` would escape them.
                if(!v.raw && child_value_can_be_vnode(v.value)) continue;
                return false;
            }
            if(child.kind == HtmlChildKind.IfStatement) {
                const stmt = child as *mut HtmlIfStatement;
                if(!children_are_static(&stmt.body)) return false;
                for(var e : uint = 0; e < stmt.else_ifs.size(); e++) {
                    if(!children_are_static(&stmt.else_ifs.at(e).body)) return false;
                }
                if(!children_are_static(&stmt.else_body)) return false;
                continue;
            }
            return false;
        }
        return true;

        }
    }

// True when the legacy `$__uni_html` blob reproduces these children faithfully
// on a fresh client render: plain text, comments, and non-component elements
// whose attributes and descendants are equally static. Anything else (Chemical
// values/statements, @if blocks, nested components, dynamic attributes) only
// exists as server-rendered markup in the blob: cloning it on a fresh render
// would show literal `${}` placeholders or leave nested component tags
// unmounted, so emit_universal_queue warns instead of failing silently.
func children_fallback_is_lossless(children : &std::vector<*mut HtmlChild>) : bool {
        unsafe {
        for(var i : uint = 0; i < children.size(); i++) {
            const child = children.at(i);
            if(child.kind == HtmlChildKind.Text || child.kind == HtmlChildKind.Comment) continue;
            if(child.kind == HtmlChildKind.Element) {
                const element = child as *mut HtmlElement;
                if(element.componentSignature != null) return false;
                for(var a : uint = 0; a < element.attributes.size(); a++) {
                    const attr = element.attributes.at(a);
                    if(attr.value != null && attr.value.kind != AttributeValueKind.Text && attr.value.kind != AttributeValueKind.Number) return false;
                }
                if(!children_fallback_is_lossless(&element.children)) return false;
                continue;
            }
            return false;
        }
        return true;

        }
    }

// Appends a JS string literal for `text` to `out`, escaping quotes, backslashes,
// control characters, and `</` (so the bundle cannot break out of a <script>).
func append_js_string_literal(out : &mut std::string, text : std::string_view) {
    out.append('"');
    var i : size_t = 0;
    while(i < text.size()) {
        const c = text.at(i);
        if(c == '"') out.append_view("\\\"");
        else if(c == '\\') out.append_view("\\\\");
        else if(c == '\n') out.append_view("\\n");
        else if(c == '\r') out.append_view("\\r");
        else if(c == '\t') out.append_view("\\t");
        else if(c == '<' && i + 1 < text.size() && text.at(i + 1) == '/') out.append_view("\\u003C");
        else out.append(c);
        i++;
    }
    out.append('"');
}

// Appends one attribute value to a JS props object being built in `out`.
// Literal values are written inline; Chemical values flush `out` and emit their
// JS serialization into the page JS stream (strings are quoted, everything else
// is a raw expression). Must only be called for attributes accepted by
// child_attr_can_be_vnode.
func (converter : &mut ASTConverter) append_vnode_attr_value(out : &mut std::string, attr : *mut HtmlAttribute) {
        unsafe {
        if(attr.value == null) {
            out.append_view("true");
            return;
        }
        if(attr.value.kind == AttributeValueKind.Text || attr.value.kind == AttributeValueKind.Number) {
            const tv = attr.value as *mut TextAttributeValue;
            var rawText = strip_js_string_quotes(tv.text);
            if(attr.value.kind == AttributeValueKind.Number) {
                out.append_view(&rawText);
            } else {
                const decodedAttr = decode_html_entities(rawText);
                append_js_string_literal(out, decodedAttr.to_view());
            }
            return;
        }
        const val = attr.value as *mut ChemicalAttributeValue;
        converter.emit_append_js_from_str(out);
        if(converter.is_string_type(val.value.getType())) {
            var quote = std::string("\"");
            converter.emit_append_js_from_str(&mut quote);
            converter.put_js_value_in(val.value);
            var quote2 = std::string("\"");
            converter.emit_append_js_from_str(&mut quote2);
        } else {
            converter.put_js_value_in(val.value);
        }

        }
    }

// Appends a Chemical value as a client vnode expression. `out` is flushed first
// because the value's serialization is emitted as page JS statements.
func (converter : &mut ASTConverter) append_vnode_value(out : &mut std::string, value : *mut Value) {
        unsafe {
        converter.emit_append_js_from_str(out);
        const type = value.getType();
        if(converter.is_string_type(type)) {
            var quote = std::string("\"");
            converter.emit_append_js_from_str(&mut quote);
            converter.put_js_value_in(value);
            var quote2 = std::string("\"");
            converter.emit_append_js_from_str(&mut quote2);
        } else if(type.getKind() == BaseTypeKind.Bool) {
            // A boolean child renders nothing when false (`$_urn(false)`), while
            // the JS serializer writes 0/1. Force a real boolean.
            var open = std::string("!!(");
            converter.emit_append_js_from_str(&mut open);
            converter.put_js_value_in(value);
            var close = std::string(")");
            converter.emit_append_js_from_str(&mut close);
        } else {
            converter.put_js_value_in(value);
        }

        }
    }

// Appends an @if block as one array-valued vnode element, so the surrounding
// comma-separated list stays valid whichever branch (or no branch) matches.
// Every branch emits a complete, balanced `[...]`; an implicit empty else keeps
// the element (an empty array renders nothing) so the surrounding commas stay
// aligned. The caller must have flushed any unconditional prefix into `out`
// first: nothing outside a branch may be flushed from inside one.
func (converter : &mut ASTConverter) append_vnode_if(out : &mut std::string, ifStmt : *mut HtmlIfStatement) {
        unsafe {
        const builder = converter.builder;
        const location = intrinsics::get_raw_location();
        var emit_if = builder.make_if_stmt(ifStmt.condition, converter.parent, location);

        const old_vec = converter.vec;

        converter.vec = emit_if.get_body();
        out.append('[');
        converter.append_static_child_vnodes(out, &ifStmt.body);
        out.append(']');
        converter.emit_append_js_from_str(out);

        for(var i : uint = 0; i < ifStmt.else_ifs.size(); i++) {
            const elseif = ifStmt.else_ifs.at(i);
            converter.vec = emit_if.add_else_if(elseif.condition);
            out.append('[');
            converter.append_static_child_vnodes(out, &elseif.body);
            out.append(']');
            converter.emit_append_js_from_str(out);
        }

        // Always emit an else, even when the source has none: a false @if with
        // no branch must still contribute an element so a preceding comma is
        // never left dangling.
        converter.vec = emit_if.add_else_body();
        out.append('[');
        if(!ifStmt.else_body.empty()) {
            converter.append_static_child_vnodes(out, &ifStmt.else_body);
        }
        out.append(']');
        converter.emit_append_js_from_str(out);

        converter.vec = old_vec;
        converter.vec.push(emit_if);

        }
    }

// Appends client vnodes for children accepted by children_are_static to `out`.
// `out` may be flushed mid-way (dynamic values and @if blocks emit statements),
// so callers must append to it only, never assume it still holds a prefix.
func (converter : &mut ASTConverter) append_static_child_vnodes(out : &mut std::string, children : &std::vector<*mut HtmlChild>) {
        unsafe {
        var first = true;
        for(var i : uint = 0; i < children.size(); i++) {
            const child = children.at(i);
            if(child.kind == HtmlChildKind.Comment) continue;
            if(child.kind == HtmlChildKind.Text) {
                if(!first) out.append(',');
                first = false;
                const text = child as *mut HtmlText;
                const decoded = decode_html_entities(text.value);
                append_js_string_literal(out, decoded.to_view());
            } else if(child.kind == HtmlChildKind.Element) {
                if(!first) out.append(',');
                first = false;
                const element = child as *mut HtmlElement;
                const isComponent = element.componentSignature != null;
                if(isComponent) {
                    // Nested component child: emit a component vnode the parent mounts,
                    // so hydration/context work like a normal parent/child tree.
                    out.append_view("$_uc_c(");
                    get_module_scoped_name(element.componentSignature.functionNode, element.componentSignature.name, out);
                    out.append_view(", {");
                } else {
                    out.append_view("$_ur.createElement(\"");
                    out.append_view(&element.name);
                    out.append_view("\", {");
                }
                var afirst = true;
                for(var a : uint = 0; a < element.attributes.size(); a++) {
                    const attr = element.attributes.at(a);
                    if(!afirst) out.append(',');
                    afirst = false;
                    out.append('"');
                    out.append_view(&attr.name);
                    out.append_view("\":");
                    converter.append_vnode_attr_value(out, attr);
                }
                if(isComponent) {
                    if(!element.children.empty()) {
                        if(!afirst) out.append(',');
                        out.append_view("children:[");
                        converter.append_static_child_vnodes(out, &element.children);
                        out.append(']');
                    }
                    out.append_view("})");
                } else {
                    out.append('}');
                    if(!element.isSelfClosing && !element.children.empty()) {
                        out.append(',');
                        converter.append_static_child_vnodes(out, &element.children);
                    }
                    out.append(')');
                }
            } else if(child.kind == HtmlChildKind.ChemicalValue) {
                if(!first) out.append(',');
                first = false;
                const v = child as *mut HtmlChemValueChild;
                converter.append_vnode_value(out, v.value);
            } else if(child.kind == HtmlChildKind.IfStatement) {
                if(!first) out.append(',');
                first = false;
                const stmt = child as *mut HtmlIfStatement;
                // Flush the prefix (and comma) outside the @if: if it stayed in
                // `out` it would be emitted into the first branch only.
                converter.emit_append_js_from_str(out);
                converter.append_vnode_if(out, stmt);
            }
        }

        }
    }

func (converter : &mut ASTConverter) emit_universal_queue(element : *mut HtmlElement, signature : *mut ComponentSignature, idValue : *mut Value, markerBoundary : bool = false) {
        unsafe {
        var js = std::string();
        // For a styled wrap over a universal component, hydration must target the
        // inner universal component (which owns the client JS); the styled
        // component's own `functionNode` is only used for SSR (to emit its CSS).
        var hydrateNode : *mut ASTNode;
        var hydrateName : std::string_view;
        if(signature.hydrateFunctionNode != null) {
            hydrateNode = signature.hydrateFunctionNode as *mut ASTNode;
            hydrateName = signature.hydrateName;
        } else {
            hydrateNode = signature.functionNode as *mut ASTNode;
            hydrateName = signature.name;
        }
        // Compact form: `window.$__uni_c(<id>, '<name>', {<props>}[, 1])`. The
        // runtime owns the element lookup and the mode string (see $__uni_c), so
        // the per-instance text is an id, a name and the props — the old form
        // repeated `document.getElementById('u' + ` for every instance.
        js.append_view("window.$__uni_c(");
        // Dispatch statements are page-specific: keep them on the page, never in
        // an attached shared JS sink (see HtmlPage.begin_local_js).
        converter.emit_page_stmt(std::string_view("begin_local_js"));
        converter.emit_append_js_from_str(&mut js);
        // The id is a render-time counter value, not a compile-time constant.
        converter.vec.push(converter.make_js_uinteger_value_call(idValue) as *mut ASTNode);
        js.append_view(",'");
        get_module_scoped_name(hydrateNode, hydrateName, &mut js);
        js.append_view("',{");
        // Flush immediately: the attribute/children emitters below reuse `js`, and
        // a component with no attributes never reaches their flush point.
        converter.emit_append_js_from_str(&mut js);

        const attrs = element.attributes.size();
        var emittedCount : uint = 0;
        for(var i : uint = 0; i < attrs; i++) {
            const attr = element.attributes.at(i);
            // Skip event attributes that are not function values.
            // has_non_ssr_attr_value returns true only for ValueKind.LambdaFunc
            // (the only valid event handler type in hydration JS).
            if(is_event_attribute_name(attr.name) && !has_non_ssr_attr_value(attr.value)) {
                continue;
            }
            var s = &mut js;
            if(emittedCount > 0) s.append_view(",");
            emittedCount++;
            s.append_view("\"");
            s.append_view(&attr.name);
            s.append_view("\":");
            if(attr.value != null && (attr.value.kind == AttributeValueKind.Text || attr.value.kind == AttributeValueKind.Number)) {
                const val = attr.value as *mut TextAttributeValue
                s.append_view(&val.text)
            } else if(attr.value != null && attr.value.kind == AttributeValueKind.Chemical) {
                const val = attr.value as *mut ChemicalAttributeValue
                const type = val.value.getType()
                const is_str = converter.is_string_type(type)
                if(is_str) {
                    s.append('"')
                    converter.emit_append_js_from_str(&mut *s)
                    converter.put_js_value_in(val.value)
                    s.append('"')
                } else {
                    converter.emit_append_js_from_str(&mut *s)
                    converter.put_js_value_in(val.value)
                }
            } else if(attr.value != null && attr.value.kind == AttributeValueKind.ChemicalValues) {
                converter.emit_append_js_from_str(&mut *s)
                const valuesNode = attr.value as *mut ChemicalAttributeValues
                var quote = std::string("\"");
                converter.emit_append_js_from_str(&mut quote)
                for(var j : uint = 0; j < valuesNode.values.size(); j++) {
                    if(j > 0) {
                        var space = std::string(" ");
                        converter.emit_append_js_from_str(&mut space)
                    }
                    converter.put_js_value_in(valuesNode.values.at(j))
                }
                var quote2 = std::string("\"");
                converter.emit_append_js_from_str(&mut quote2)
                continue;
            } else {
                s.append_view("true")
            }
            converter.emit_append_js_from_str(&mut *s)
        }

        var tail = std::string();
        if(!element.children.empty()) {
            if(emittedCount > 0) tail.append_view(",");
            if(children_are_static(&element.children)) {
                // Emit real client vnodes for representable children instead of
                // transporting their SSR HTML through the JS bundle. Nested
                // universal components become $_uc_c vnodes, Chemical values are
                // serialized inline, and @if blocks become array-valued elements.
                // Chemical statements and SSR-only components still fall back to
                // the legacy $__uni_html blob.
                tail.append_view("\"children\":[");
                converter.append_static_child_vnodes(&mut tail, &element.children);
                tail.append_view("]");
            } else {
                // The blob below is cloned verbatim on a fresh client render, so
                // dynamic children would silently become `${}` text or unmounted
                // tags. Say so at compile time instead of shipping wrong DOM.
                if(!children_fallback_is_lossless(&element.children) && converter.diagnoser != null) {
                    converter.diagnoser.warning("these component children fall back to server-rendered HTML; dynamic children will not update on a fresh client render", element.loc);
                }
                tail.append_view("\"children\":window.$__uni_html(\"");
                // Collect static text/element children directly into childHtml
                var childHtml = std::string();
                for(var ci : uint = 0; ci < element.children.size(); ci++) {
                    collect_child_html(element.children.at(ci), &raw mut childHtml);
                }
                // Escape childHtml for JS string: replace " -> \" and \ -> \\
                var ci2 : uint = 0;
                while(ci2 < childHtml.size()) {
                    const c = childHtml.data()[ci2];
                    if(c == '\"') { tail.append_view("\\\""); }
                    else if(c == '\\') { tail.append_view("\\\\"); }
                    else if(c == '\n') { tail.append_view("\\n"); }
                    else if(c == '\r') { tail.append_view("\\r"); }
                    else if(c == '\t') { tail.append_view("\\t"); }
                    else { tail.append(c); }
                    ci2++;
                }
                tail.append_view("\", ");
                tail.append_uinteger(count_child_nodes(&element.children));
                tail.append_view(")");
            }
        }
        if(markerBoundary) {
            // Root-mode hydration: the comment resolves to the component's own root
            // element, which is hydrated in place (no wrapper container).
            tail.append_view("},1);\n");
        } else {
            tail.append_view("});\n");
        }
        converter.emit_append_js_from_str(&mut tail);
        converter.emit_page_stmt(std::string_view("end_local_js"));

        }
    }

// Emits a no-argument call on the page object: `page.<method>()`. No-ops when
// the method is absent (e.g. an older page library), so this is safe to emit
// unconditionally.
func (converter : &mut ASTConverter) emit_page_stmt(method : std::string_view) {
        unsafe {
        const builder = converter.builder
        const location = intrinsics::get_raw_location()
        const fnNode = converter.support.pageNode.child(&method)
        if(fnNode == null) { return }
        var base = builder.make_identifier(std::string_view("page"), converter.support.pageNode, false, location)
        var id = builder.make_identifier(&method, fnNode, false, location)
        const chain = builder.make_access_chain(&std::span<*mut Value>([ base, id ]), location)
        const call = builder.make_function_call_node(chain, converter.parent, location)
        converter.vec.push(call as *mut ASTNode)

        }
    }

/// Like `emit_page_stmt`, but passes one value: `page.<method>(value)`.
/// Used where a value is produced at render time (e.g. a per-instance
/// hydration id) rather than known at conversion time.
func (converter : &mut ASTConverter) emit_page_stmt_with_value(method : std::string_view, value : *mut Value) {
        unsafe {
        const builder = converter.builder
        const location = intrinsics::get_raw_location()
        const fnNode = converter.support.pageNode.child(&method)
        if(fnNode == null) { return }
        var base = builder.make_identifier(std::string_view("page"), converter.support.pageNode, false, location)
        var id = builder.make_identifier(&method, fnNode, false, location)
        const chain = builder.make_access_chain(&std::span<*mut Value>([ base, id ]), location)
        const call = builder.make_function_call_node(chain, converter.parent, location)
        call.get_args().push(value)
        converter.vec.push(call as *mut ASTNode)

        }
    }

func (converter : &mut ASTConverter) convertChildren(element : *mut HtmlElement) {
        unsafe {
        var i : uint = 0;
        var s = element.children.size();
        while(i < s) {
            var nested_child = element.children.at(i)
            converter.convertHtmlChild(nested_child)
            i++;
        }

        }
    }

// True when this <script>'s body must be emitted verbatim, i.e. when its
// content really is script data (JS is not HTML, so it must be neither
// entity-escaped nor interpolated). A <script> whose `type` names a data block
// -- application/json, application/ld+json, text/template -- is NOT raw text:
// its content takes the ordinary text/interpolation path, exactly like every
// other element, so `{expr}` in it is a chemical value rather than literal
// source text.
//
// This must agree with the lexer's decision to enter raw-text mode for the same
// element; both call html_script_type_is_script_data. When the two disagreed the
// value was silently dropped: attributes on the element still interpolated,
// content did not.
func converter_script_body_is_raw(element : *mut HtmlElement) : bool {
        unsafe {
        var i : uint = 0
        const n = element.attributes.size()
        while(i < n) {
            const attr = element.attributes.at(i)
            if(attr != null && html_view_iequals(attr.name, std::string_view("type"))) {
                // A boolean `type` (no value) states no type at all, and a
                // computed one ({type}) cannot be known here; both leave the content
                // as script data.
                if(attr.value == null) { return true }
                if(attr.value.kind != AttributeValueKind.Text && attr.value.kind != AttributeValueKind.Number) { return true }
                const tv = attr.value as *mut TextAttributeValue
                return html_script_type_is_script_data(html_unquote_attribute_value(tv.text))
            }
            i = i + 1
        }
        // No `type` attribute at all: JavaScript.
        return true

        }
    }

// Elements whose content the HTML parser does **not** entity-decode: a value written
// inside one is script/style text, so `{expr}` must not escape it (a JSON payload in
// `<script type="application/json">` would otherwise stop being JSON).
func converter_raw_text_element(name : &std::string_view) : bool {
        return name.equals(std::string_view("script")) || name.equals(std::string_view("style"))
}

func (converter : &mut ASTConverter) convertHtmlChild(child : *mut HtmlChild) {
        unsafe {

        var str = &mut converter.str
        var builder = converter.builder
        var parent = converter.parent
        var vec = converter.vec

        switch(child.kind) {
            HtmlChildKind.Text => {
                var text = child as *mut HtmlText
                // Inside a raw-text element (`<script>`/`<style>`) the source text is
                // script/style data: the browser does not decode entities there, so
                // escaping it would change what runs or what the client parses.
                if(converter.raw_value) {
                    str.append_view(&text.value)
                } else {
                    converter.escapeHtml(text.value);
                }
            }
            HtmlChildKind.Element => {
                var element = child as *mut HtmlElement

                if(element.componentSignature != null) {
                    converter.convertHtmlComponent(element)
                    return
                }

                // <script> whose content is script data is a raw-text element: its content is
                // JavaScript, not HTML, so it must be emitted verbatim (no entity
                // escaping, no interpolation). A <script> with a data `type` takes
                // the ordinary path below instead.
                if(element.name.equals(std::string_view("script")) && converter_script_body_is_raw(element)) {
                    str.append('<')
                    str.append_view(&element.name)
                    var sa : uint = 0
                    var sattrs = element.attributes.size()
                    while(sa < sattrs) {
                        converter.convertHtmlAttribute(element.attributes.at(sa));
                        sa++
                    }
                    if(element.isSelfClosing) {
                        str.append('/');
                    }
                    str.append('>')
                    var sci : uint = 0
                    var scs = element.children.size()
                    // `{expr}` here is script text, not HTML: escape nothing.
                    const was_raw_script = converter.raw_value
                    converter.raw_value = true
                    while(sci < scs) {
                        const sc = element.children.at(sci);
                        if(sc.kind == HtmlChildKind.Text) {
                            const sct = sc as *mut HtmlText;
                            str.append_view(&sct.value);
                        } else {
                            converter.convertHtmlChild(sc);
                        }
                        sci++;
                    }
                    converter.raw_value = was_raw_script
                    if(!element.isSelfClosing) {
                        str.append_view("</");
                        str.append_view(&element.name);
                        str.append('>');
                    }
                    return;
                }

                if(element.name.equals(std::string_view("head"))) {
                    if(!str.empty()) {
                        converter.put_chain_in();
                    }
                    const old = converter.in_head
                    converter.in_head = true
                    var i : uint = 0;
                    var s = element.children.size();
                    while(i < s) {
                        var nested_child = element.children.at(i)
                        converter.convertHtmlChild(nested_child)
                        i++;
                    }
                    if(!str.empty()) {
                        converter.put_chain_in();
                    }
                    converter.in_head = old
                    return;
                }

                str.append('<')
                str.append_view(&element.name)

                // putting attributes
                var a : uint = 0;
                var attrs = element.attributes.size()
                while(a < attrs) {
                    var attr = element.attributes.at(a)
                    converter.convertHtmlAttribute(attr);
                    a++
                }

                if(element.isSelfClosing) {
                    str.append('/');
                }

                str.append('>')

                // doing children
                const prevInTable = converter.in_table_context;
                if(is_table_structure_element(element.name)) {
                    converter.in_table_context = true;
                }
                // A `<script>`'s (and a `<style>`'s) content is **raw text**: the
                // browser never entity-decodes it, so a JSON payload or a CSS value
                // must be written verbatim. Escaping one here would corrupt it
                // (`{&quot;a&quot;:1}` is not JSON), which is why the value sinks
                // leave raw-text elements alone regardless of `{expr}`.
                const prevRawText = converter.raw_value
                if(converter_raw_text_element(&element.name)) {
                    converter.raw_value = true;
                }
                converter.convertChildren(element);
                converter.raw_value = prevRawText;
                converter.in_table_context = prevInTable;

                if(!element.isSelfClosing) {
                    str.append('<')
                    str.append('/')
                    str.append_view(&element.name)
                    str.append('>')
                }

            }
            HtmlChildKind.Comment => {
                // we can just skip comments
                // TODO provide an option to write out comments
            }
            HtmlChildKind.ChemicalNode => {
                if(!str.empty()) {
                    converter.put_chain_in();
                }
                const chem_child = child as *mut HtmlChemNodeChild
                converter.vec.push(chem_child.node)
            }
            HtmlChildKind.ChemicalValue => {
                if(!str.empty()) {
                    converter.put_chain_in();
                }
                const chem_child = child as *mut HtmlChemValueChild
                // `{expr}` is text (escaped) and `{!expr}` is the raw form — except
                // inside a raw-text element, where the content is never HTML.
                const was_raw = converter.raw_value
                converter.raw_value = was_raw || chem_child.raw
                converter.put_chemical_value_in(chem_child.value)
                converter.raw_value = was_raw
            }
            HtmlChildKind.IfStatement => {
                if(!str.empty()) {
                    converter.put_chain_in();
                }
                const if_stmt = child as *mut HtmlIfStatement
                const loc = intrinsics::get_raw_location();
            
                var emit_if = converter.builder.make_if_stmt(if_stmt.condition, converter.parent, loc);
            
                // convert body
                const old_vec = converter.vec
                converter.vec = emit_if.get_body()
                var i : uint = 0;
                var s = if_stmt.body.size();
                while(i < s) {
                    converter.convertHtmlChild(if_stmt.body.at(i))
                    i++;
                }
                if(!converter.str.empty()) {
                    converter.put_chain_in();
                }

                // else ifs
                i = 0;
                s = if_stmt.else_ifs.size();
                while(i < s) {
                    const elseif = if_stmt.else_ifs.at(i);
                    converter.vec = emit_if.add_else_if(elseif.condition);
                    var j : uint = 0;
                    var sj = elseif.body.size();
                    while(j < sj) {
                        converter.convertHtmlChild(elseif.body.at(j))
                        j++;
                    }
                    if(!converter.str.empty()) {
                        converter.put_chain_in();
                    }
                    i++;
                }

                // else body
                if(!if_stmt.else_body.empty()) {
                    converter.vec = emit_if.add_else_body();
                    i = 0;
                    s = if_stmt.else_body.size();
                    while(i < s) {
                        converter.convertHtmlChild(if_stmt.else_body.at(i))
                        i++;
                    }
                    if(!converter.str.empty()) {
                        converter.put_chain_in();
                    }
                }

                converter.vec = old_vec
                converter.vec.push(emit_if)
            }
        }

        }
    }

func (converter : &mut ASTConverter) convertHtmlRoot(root : *mut HtmlRoot) {
        unsafe {
        if(!root.children.empty()) {
            var i = 0;
            const total = root.children.size();
            while(i < total) {
                const child = root.children.at(i as size_t)
                converter.convertHtmlChild(child);
                i++;
            }
            if(!converter.str.empty()) {
                converter.put_chain_in();
            }
        }

        }
    }
