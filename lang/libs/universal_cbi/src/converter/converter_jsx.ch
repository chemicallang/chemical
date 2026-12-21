// Resolves a JSX element's attributes once into the shared component-IR model.
// Both the SSR builder (build_ssr_attributes) and the client prop emitters
// consume this, so classification and name normalization are single-sourced.
func (converter : &mut JsConverter) resolve_attributes(element : *mut JsJSXElement) : std::vector<ResolvedAttr> {
        unsafe {
        var out = std::vector<ResolvedAttr>()
        const attributes = &element.opening.attributes
        for(var i : uint = 0; i < attributes.size(); i++) {
            const attrNode = attributes.at(i)
            if(attrNode == null) continue
            if(attrNode.kind == JsNodeKind.JSXAttribute) {
                const attr = attrNode as *mut JsJSXAttribute
                out.push(ResolvedAttr {
                    kind : jsx_attr_kind(attr.name),
                    name : jsx_attr_normalized_name(attr.name),
                    original : attr,
                    spreadArgument : null
                })
            } else if(attrNode.kind == JsNodeKind.JSXSpreadAttribute) {
                out.push(ResolvedAttr {
                    kind : JsxAttrKind.Value,
                    name : std::string_view(""),
                    original : null,
                    spreadArgument : (attrNode as *mut JsJSXSpreadAttribute).argument
                })
            }
        }
        converter.append_default_props(element, &mut out)
        return out

        }
    }

// Declared props the call site omits, whose props-struct field has a default.
//
// This is the single place defaults enter the pipeline: the SSR attribute list and
// the client props payload are both built from `ResolvedAttr`, so the server and
// the browser see the same value by construction. A spread attribute disables the
// injection, because it may supply the prop at runtime.
func (converter : &mut JsConverter) append_default_props(element : *mut JsJSXElement, out : &mut std::vector<ResolvedAttr>) {
        unsafe {
        const signature = element.componentSignature
        if(signature == null) return
        const propsStruct = signature.propsStruct
        if(propsStruct == null) return
        const members = propsStruct.getMembers()
        if(members == null) return
        const count : uint = members.size()
        if(count == 0) return

        for(var i : uint = 0; i < element.opening.attributes.size(); i += 1) {
            const node = element.opening.attributes.at(i)
            if(node != null && node.kind == JsNodeKind.JSXSpreadAttribute) { return }
        }

        for(var j : uint = 0; j < count; j += 1) {
            const member = members.get(j)
            const defaultValue = member.getDefaultValue()
            if(defaultValue == null) continue
            // A **bool** default is rebuilt at the call site from its constant.
            // Reusing the member's own node here fed a `BoolValue` into the JS
            // payload's string escaping and crashed SSR (`append_js_escaped_char_ptr`);
            // string and numeric defaults do not go through that path.
            var callValue = defaultValue
            if(defaultValue.getKind() == ValueKind.Bool) {
                const bv = defaultValue as *mut BoolValue
                callValue = converter.builder.make_bool_value(bv.getValue(), intrinsics::get_raw_location()) as *mut Value
            }
            var present : bool = false
            for(var i : uint = 0; i < element.opening.attributes.size(); i += 1) {
                const node = element.opening.attributes.at(i)
                if(node == null || node.kind != JsNodeKind.JSXAttribute) continue
                if((node as *mut JsJSXAttribute).name.equals(&member.getName())) { present = true; break }
            }
            if(present) continue
            out.push(ResolvedAttr {
                kind : JsxAttrKind.Value,
                name : member.getName(),
                original : null,
                spreadArgument : null,
                defaultValue : callValue,
                defaultValueType : member.getType()
            })
        }

        }
    }

// Emits `"name": value, ...spread` entries for the shared resolved attributes.
// Shared by the component and native client emitters.
func (converter : &mut JsConverter) emit_js_props_from_resolved(attrs : &std::vector<ResolvedAttr>, first : &mut bool) {
        unsafe {
        for(var i : uint = 0; i < attrs.size(); i++) {
            const a = attrs.get_ptr(i)
            if(!*first) converter.str.append_view(", ")
            *first = false
            if(a.defaultValue != null) {
                // Omitted declared prop with a field default: emit the value the
                // struct declares, exactly as the SSR attribute list does.
                converter.str.append_view("\"")
                converter.str.append_view(&a.name)
                converter.str.append_view("\": ")
                const dvType = a.defaultValueType
                // The declared field type and the literal's own type differ in
                // usefulness: `string_view` is a struct, so the declared type alone
                // would not say "text" (the payload emitted `plain` unquoted). Check
                // both — the literal's type for text, the declared type for bool.
                const valType = a.defaultValue.getType()
                const isStr = (valType != null && (valType.getKind() == BaseTypeKind.String ||
                        valType.getKind() == BaseTypeKind.Pointer ||
                        valType.getKind() == BaseTypeKind.ExpressiveString)) ||
                    (dvType != null && (dvType.getKind() == BaseTypeKind.String ||
                        dvType.getKind() == BaseTypeKind.Pointer))
                if(isStr) {
                    converter.str.append('"')
                    converter.put_chain_in()
                    converter.put_chemical_value_in(a.defaultValue)
                    converter.str.append('"')
                } else if(dvType != null && dvType.getKind() == BaseTypeKind.Bool) {
                    // A bool is a JS literal, not a string: emitting it through the
                    // generic value path produced
                    // `append_js_escaped_char_ptr(page, false)` and crashed SSR.
                    const bv = a.defaultValue as *mut BoolValue
                    if(bv.getValue()) { converter.str.append_view("true") } else { converter.str.append_view("false") }
                } else {
                    converter.put_chain_in()
                    converter.put_chemical_value_in(a.defaultValue)
                }
            } else if(a.original != null) {
                converter.str.append_view("\"")
                converter.str.append_view(&a.original.name)
                converter.str.append_view("\": ")
                converter.convertAttributeValue(a.original)
            } else {
                converter.str.append_view("...")
                converter.convertJsNode(a.spreadArgument)
            }
        }

        }
    }

func (converter : &mut JsConverter) convertAttributeValue(attr : *mut JsJSXAttribute) {
        unsafe {
        if(attr.value != null) {
             if(attr.value.kind == JsNodeKind.JSXExpressionContainer) {
                 const container = attr.value as *mut JsJSXExpressionContainer
                 if(container.expression != null) {
                     if(container.expression.kind == JsNodeKind.ChemicalValue) {
                         const cv = container.expression as *mut JsChemicalValue;
                         const cvType = cv.value.getType();
                         const isStr = cvType != null && (cvType.getKind() == BaseTypeKind.String ||
                             (cvType.getKind() == BaseTypeKind.Pointer) ||
                             (cvType.getKind() == BaseTypeKind.ExpressiveString));
                         if(isStr) {
                             converter.str.append('"');
                             converter.put_chain_in();
                             converter.put_chemical_value_in(cv.value);
                             converter.str.append('"');
                             return;
                         }
                     }
                     if(container.expression.kind == JsNodeKind.Identifier) {
                         const id = container.expression as *mut JsIdentifier
                         if(converter.is_reactive_var(id.value)) {
                             converter.str.append_view(&id.value);
                             return;
                         }
                     } else if(container.expression.kind == JsNodeKind.MemberAccess) {
                         const mem = container.expression as *mut JsMemberAccess
                         if(mem.object != null && mem.object.kind == JsNodeKind.Identifier && mem.property.equals(view("value"))) {
                             const id = mem.object as *mut JsIdentifier
                             if(converter.is_reactive_var(id.value)) {
                                 converter.str.append_view(&id.value);
                                 return;
                             }
                         }
                     }
                    if(jsx_attr_kind(attr.name) != JsxAttrKind.Event) {
                        // Use convert_jsx_runtime_expr which handles reactivity correctly
                        converter.push_context();
                        converter.in_jsx_attribute = true;
                        converter.convert_jsx_runtime_expr(container.expression);
                        converter.pop_context();
                        return;
                    }
                 }
             }
             converter.convertJsNode(attr.value);
        } else {
             converter.str.append_view("true");
        }

        }
    }

func (converter : &mut JsConverter) convertJSXComponent(element : *mut JsJSXElement, tagName : std::string_view, tagNameNode : *mut JsNode) {
        unsafe {
        // Nested-router outlet (Phase 6): a `<Outlet />` inside a route that declares
        // nested routes expands in place into the nested router's wrappers.
        if(converter.target == BufferType.HTML && converter.router_outlet_routes.size() > 0 &&
           !converter.router_outlet_emitted && element.componentSignature != null &&
           element.componentSignature.name.equals(std::string_view("Outlet"))) {
            converter.emit_nested_routes()
            return
        }
        // Client side of a hydrated route layout: the outlet is an opaque boundary —
        // the nested route wrappers are SSR'd and owned by the nested router, so the
        // layout vnode tree emits a marker the hydration walker consumes.
        if(converter.target == BufferType.JavaScript && converter.router_outlet_routes.size() > 0 &&
           element.componentSignature != null &&
           element.componentSignature.name.equals(std::string_view("Outlet"))) {
            converter.put_chain_in()
            converter.str.append_view("$_ur.createElement(\"__uni_outlet\", null)")
            return
        }
        if(converter.target == BufferType.HTML) {
            if(element.componentSignature == null) {
                 return;
            }

            const signature = element.componentSignature;

            const hash = signature.functionNode.getEncodedLocation();

            var body = converter.vec

            var base = converter.builder.make_identifier(&signature.name, signature.functionNode, false, intrinsics::get_raw_location())
            var pageId = converter.builder.make_identifier(std::string_view("page"), converter.support.pageNode, false, intrinsics::get_raw_location())
            var call = converter.builder.make_function_call_node(base, converter.parent, intrinsics::get_raw_location())
            call.get_args().push(pageId)
        
            const attrs = converter.build_ssr_attributes(element);
            call.get_args().push(converter.builder.make_addr_of_value(attrs, true, intrinsics::get_raw_location()));

            const location = intrinsics::get_raw_location();
            const builder = converter.builder;

            // if the children is empty, we pass empty ssr text
            if(element.children.empty()) {
                // 4. Construct SsrText and pass as 3rd arg
                const ssrTextStructVal = converter.builder.make_struct_value(converter.support.ssrTextLinkedNode, location);
                ssrTextStructVal.add_value("data", builder.make_null_value(location));
                ssrTextStructVal.add_value("size", builder.make_ubigint_value(0, location));
                call.get_args().push(ssrTextStructVal);
                body.push(call)
                return;
            }

            // and now the children argument
            // we render the children into page
            // then take the page's html string and pass it to child component

            const getHtmlSizeId = builder.make_identifier(std::string_view("get_html_size"), converter.support.getHtmlSizeFn, false, location)
            var getSizeCall = builder.make_function_call_value(
                builder.make_access_chain(&std::span<*mut Value>([ pageId, getHtmlSizeId ]), location),
                location
            );
            var startIdxNameStr = std::string();
            startIdxNameStr.append_view("startIdx_");
            startIdxNameStr.append_uinteger(element.loc);
            // Unique per emission: the same JSX node is converted multiple times
            // when `.map()` children are unrolled at SSR compile time.
            startIdxNameStr.append_view("_");
            startIdxNameStr.append_uinteger(converter.id_counter as ubigint);
            converter.id_counter++
            var startIdxName = builder.allocate_view(startIdxNameStr.to_view());

            var startIdxVar = builder.make_varinit_stmt(false, false, &startIdxName, builder.get_u64_type(), getSizeCall, AccessSpecifier.Internal, converter.parent, location);
            body.push(startIdxVar);

            // 3. Extract range and truncate
            var pageId2 = builder.make_identifier(std::string_view("page"), converter.support.pageNode, false, location);
            const pageHtmlId = builder.make_identifier(std::string_view("pageHtml"), converter.support.pageHtmlNode, false, location)
            var pageHtmlAccess = builder.make_access_chain(&std::span<*mut Value>([ pageId2, pageHtmlId ]), location);

            var childrenHtmlNameStr = std::string();
            childrenHtmlNameStr.append_view("childrenHtml_");
            childrenHtmlNameStr.append_uinteger(element.loc);
            // Unique per emission (see startIdx_ above).
            childrenHtmlNameStr.append_view("_");
            childrenHtmlNameStr.append_uinteger(converter.id_counter as ubigint);
            converter.id_counter++
            var childrenHtmlName = builder.allocate_view(childrenHtmlNameStr.to_view());

            var childrenHtmlVar = builder.make_varinit_stmt(false, false, &childrenHtmlName, null,
                builder.make_function_call_value(builder.make_identifier(view("std::string"), converter.support.stringNodeMake, false, location), location),
                AccessSpecifier.Internal, converter.parent, location);
            body.push(childrenHtmlVar);

            // 2. Render children
            for(var i : uint = 0; i < element.children.size(); i++) {
                 converter.convertJsNode(element.children.at(i));
            }

            var childrenHtmlId = builder.make_identifier(&childrenHtmlName, childrenHtmlVar , false, location);
            const appendWithLenId = builder.make_identifier(view("append_with_len"), converter.support.appendWithLenFn, false, location)
            var appendCall = builder.make_function_call_node(
                builder.make_access_chain(&std::span<*mut Value>([ childrenHtmlId, appendWithLenId ]), location),
                converter.parent,
                location
            );
            var startIdxId = builder.make_identifier(&startIdxName, startIdxVar , false, location);
            const dataId = builder.make_identifier(view("data"), converter.support.dataFn, false, location)
            var dataCall = builder.make_function_call_value(
                builder.make_access_chain(&std::span<*mut Value>([ pageHtmlAccess as *mut Value, dataId ]), location),
                location
            );
            const sizeId = builder.make_identifier(view("size"), converter.support.sizeFn, false, location)
            var sizeCall = builder.make_function_call_value(
                builder.make_access_chain(&std::span<*mut Value>([ pageHtmlAccess as *mut Value, sizeId ]), location),
                location
            );
        
            appendCall.get_args().push(builder.make_expression_value(dataCall, startIdxId, Operation.Addition, dataCall.getType(), location));
            appendCall.get_args().push(builder.make_expression_value(sizeCall, startIdxId, Operation.Subtraction, sizeCall.getType(), location));
            body.push(appendCall);

            var pageId3 = builder.make_identifier(std::string_view("page"), converter.support.pageNode, false, location);
            const truncateHtmlId = builder.make_identifier(view("truncate_html"), converter.support.truncateHtmlFn, false, location)
            var truncateCall = builder.make_function_call_node(
                builder.make_access_chain(&std::span<*mut Value>([ pageId3, truncateHtmlId ]), location),
                converter.parent,
                location
            );
            truncateCall.get_args().push(builder.make_identifier(&startIdxName, startIdxVar , false, location));
            body.push(truncateCall );

            // 4. Construct SsrText and pass as 3rd arg
            const ssrTextStructVal = builder.make_struct_value(converter.support.ssrTextLinkedNode, location);

            var dataCall2 = builder.make_function_call_value(
                builder.make_access_chain(&std::span<*mut Value>([ childrenHtmlId, dataId ]), location),
                location
            );
            var sizeCall2 = builder.make_function_call_value(
                builder.make_access_chain(&std::span<*mut Value>([ childrenHtmlId, sizeId ]), location),
                location
            );
        
            ssrTextStructVal.add_value("data", dataCall2);
            ssrTextStructVal.add_value("size", sizeCall2);
        
            call.get_args().push(ssrTextStructVal);
        
            body.push(call )

            return;
        }

        if(element.componentSignature != null && converter.target == BufferType.JavaScript) {
            converter.put_chain_in();
            const signature = element.componentSignature;
            const location = intrinsics::get_raw_location();
            const builder = converter.builder;
            const support = converter.support;
            // Phase 2 hydration boundary: emit a component vnode that references the
            // client component function directly. The server-rendered DOM for this
            // component already lives in the page HTML, so the client locates and
            // hydrates it in place. The previous path embedded an SSR HTML snapshot
            // in the JS bundle and reparsed it, duplicating the markup in both the
            // HTML response and the JS.
            //
            // We still invoke the child's server function: its body contains the
            // `if(require_component(hash))` guard that emits the child's client JS.
            // That must happen even for components that only render on the client
            // (inside a runtime conditional). We set `page.render_js_only` around the
            // call so the child emits its client JS and skips SSR; the HTML pass
            // renders the SSR markup exactly once. Save/restore keeps the flag
            // correct while nested components emit their client JS.
            var pageId = builder.make_identifier(std::string_view("page"), support.pageNode, false, location);
            const renderJsOnlyId = builder.make_identifier(std::string_view("render_js_only"), support.renderJsOnlyNode, false, location);

            var prevNameStr = std::string("prevJsOnly_");
            prevNameStr.append_uinteger(element.loc);
            var prevName = builder.allocate_view(prevNameStr.to_view());
            var prevVar = builder.make_varinit_stmt(false, false, &prevName, builder.make_bool_type(),
                builder.make_access_chain(&std::span<*mut Value>([ pageId, renderJsOnlyId ]), location),
                AccessSpecifier.Internal, converter.parent, location);
            converter.vec.push(prevVar);

            converter.vec.push(builder.make_assignment_stmt(
                builder.make_access_chain(&std::span<*mut Value>([ pageId, renderJsOnlyId ]), location),
                builder.make_bool_value(true, location), Operation.Assignment, converter.parent, location));

            var base = builder.make_identifier(&signature.name, signature.functionNode, false, location);
            var call = builder.make_function_call_node(base, converter.parent, location);
            call.get_args().push(pageId);
            const attrs = converter.build_ssr_attributes(element);
            call.get_args().push(builder.make_addr_of_value(attrs, true, location));
            const ssrTextStructVal = builder.make_struct_value(support.ssrTextLinkedNode, location);
            ssrTextStructVal.add_value("data", builder.make_null_value(location));
            ssrTextStructVal.add_value("size", builder.make_ubigint_value(0, location));
            call.get_args().push(ssrTextStructVal);
            converter.vec.push(call);

            converter.vec.push(builder.make_assignment_stmt(
                builder.make_access_chain(&std::span<*mut Value>([ pageId, renderJsOnlyId ]), location),
                builder.make_identifier(&prevName, prevVar, false, location), Operation.Assignment, converter.parent, location));

            converter.str.append_view("$_uc_c(");
            get_module_scoped_name(signature.functionNode, signature.name, &mut converter.str);
            converter.str.append_view(", {");
            var attrFirst = true;
            const resolvedAttrs = converter.resolve_attributes(element);
            converter.emit_js_props_from_resolved(&resolvedAttrs, &mut attrFirst);
            if(!element.children.empty()) {
                if(!attrFirst) converter.str.append_view(", ");
                converter.str.append_view("children: [");
                converter.emit_jsx_children_js(&element.children, false);
                converter.str.append(']');
            }
            converter.str.append_view("})");
            return;
        }

        converter.str.append_view("$_ur.createElement(");
        if(tagNameNode.kind == JsNodeKind.Identifier) {
            if(element.componentSignature != null) get_module_scoped_name(element.componentSignature.functionNode, tagName, &mut converter.str);
            else converter.str.append_view(&tagName);
        } else converter.convertJsNode(tagNameNode);

        converter.str.append_view(", {");
        var attrFirst = true;
        const resolvedAttrs = converter.resolve_attributes(element);
        converter.emit_js_props_from_resolved(&resolvedAttrs, &mut attrFirst);
        converter.str.append_view("}");
        converter.emit_jsx_children_js(&element.children, true);
        converter.str.append_view(")");

        }
    }

func is_void_element(tag : &std::string_view) : bool {
    switch(fnv1_hash_view(tag)) {
        unsafe(comptime_fnv1_hash("area")), unsafe(comptime_fnv1_hash("base")), unsafe(comptime_fnv1_hash("br")), unsafe(comptime_fnv1_hash("col")),
        unsafe(comptime_fnv1_hash("embed")), unsafe(comptime_fnv1_hash("hr")), unsafe(comptime_fnv1_hash("img")), unsafe(comptime_fnv1_hash("input")),
        unsafe(comptime_fnv1_hash("link")), unsafe(comptime_fnv1_hash("meta")), unsafe(comptime_fnv1_hash("param")), unsafe(comptime_fnv1_hash("source")),
        unsafe(comptime_fnv1_hash("track")), unsafe(comptime_fnv1_hash("wbr")) => {
            return true;
        }
        default => {
            return false;
        }
    }
}

func (converter : &mut JsConverter) convertJSXNativeElement(element : *mut JsJSXElement, tagName : std::string_view) {
        unsafe {
        if(converter.target == BufferType.HTML) {

            converter.str.append('<');
            converter.str.append_view(&tagName);
            converter.put_chain_in();

            const builder = converter.builder;
            const location = intrinsics::get_raw_location();
            const support = converter.support;

            if(!element.opening.attributes.empty()) {
                // Use render.ch's build_ssr_attributes logic but adapted for this context
                // Actually, build_ssr_attributes should be a method on JsConverter
                const attrs = converter.build_ssr_attributes(element);
                var pageId = builder.make_identifier(std::string_view("page"), support.pageNode, false, location);
                var call = builder.make_function_call_node(builder.make_identifier(std::string_view("renderHtmlAttrs"), support.renderHtmlAttrs, false, location), converter.parent, location);
                call.get_args().push(pageId);
                call.get_args().push(attrs);
                converter.vec.push(call );
            }

            converter.str.append('>');
            converter.put_chain_in();

            // Void elements (input, br, img, ...) have no end tag: emitting
            // `</input>` is invalid HTML and confuses DOM round-tripping.
            if(is_void_element(&tagName)) { return; }

            for(var i : uint = 0; i < element.children.size(); i++) {
                converter.convertJsNode(element.children.at(i));
            }

            converter.str.append_view("</");
            converter.str.append_view(&tagName);
            converter.str.append('>');
            converter.put_chain_in();
            return;
        }

        converter.str.append_view("$_ur.createElement(\"");
        converter.str.append_view(&tagName);
        converter.str.append_view("\", ");

         const resolvedAttrs = converter.resolve_attributes(element);
         var hasSpread = false;
         var attrMap = std::vector<*mut JsJSXAttribute>();
         for(var i : uint = 0; i < resolvedAttrs.size(); i++) {
             const a = resolvedAttrs.get_ptr(i);
             if(a.original != null) attrMap.push(a.original);
             else hasSpread = true;
         }

         if(hasSpread) {
             // Use merge helper $_um
             converter.str.append_view("$_um(");
             var first = true;
             for(var i : uint = 0; i < resolvedAttrs.size(); i++) {
                 const a = resolvedAttrs.get_ptr(i);
                 if(a.original == null) {
                     if(!first) converter.str.append_view(", ");
                     // `{...props}` on a DOM element forwards the implicit attributes
                     // (class/style/id/title/role/data-*/aria-*/on*) — the component's
                     // declared props are its API, not DOM attributes, and leaking them
                     // painted `variant="default"`/`size=""` on the element.
                     if(converter.declared_prop_names.size() > 0 &&
                        a.spreadArgument != null && a.spreadArgument.kind == JsNodeKind.Identifier &&
                        converter.is_component_props_name((a.spreadArgument as *mut JsIdentifier).value)) {
                         converter.str.append_view("window.$__uni_props_rest(")
                         converter.convertJsNode(a.spreadArgument)
                         converter.str.append_view(", [")
                         for(var pk : uint = 0; pk < converter.declared_prop_names.size(); pk++) {
                             if(pk > 0) converter.str.append_view(", ")
                             converter.str.append('"')
                             converter.str.append_view(converter.declared_prop_names.at(pk))
                             converter.str.append('"')
                         }
                         converter.str.append_view("])")
                     } else {
                         converter.convertJsNode(a.spreadArgument);
                     }
                     first = false;
                 }
             }
             // Group static/named attributes into an object for merging
             if(!attrMap.empty()) {
                 if(!first) converter.str.append_view(", ");
                 converter.emit_js_attr_object(&attrMap);
             }
             converter.str.append_view(")");
         } else {
             converter.emit_js_attr_object(&attrMap);
         }

        converter.emit_jsx_children_js(&element.children, true);

        converter.str.append_view(")");

        }
    }

func (converter : &mut JsConverter) append_js_attr_entry(attr : *mut JsJSXAttribute, first : &mut bool) {
        unsafe {
        if(!*first) converter.str.append_view(", ");
        converter.str.append_view("\"");
        converter.str.append_view(&attr.name);
        converter.str.append_view("\": ");
        converter.convertAttributeValue(attr);
        *first = false;

        }
    }

// Emits a JS object literal for element attributes. Duplicate class/className
// attributes are merged into a single space-joined "class" key so the client
// output matches the SSR HTML (which merges class values). The merge unwraps
// reactive values and keeps the result reactive via $_ucs.
func (converter : &mut JsConverter) emit_js_attr_object(attrs : &std::vector<*mut JsJSXAttribute>) {
        unsafe {
        var classAttrs = std::vector<*mut JsJSXAttribute>();
        var otherAttrs = std::vector<*mut JsJSXAttribute>();
        for(var i : uint = 0; i < attrs.size(); i++) {
            const attr = attrs.at(i);
            if(jsx_attr_kind(attr.name) == JsxAttrKind.Class) {
                classAttrs.push(attr);
            } else {
                otherAttrs.push(attr);
            }
        }

        converter.str.append_view("{");
        var first = true;
        if(classAttrs.size() > 1) {
            converter.str.append_view("\"class\": $_ucs(() => [");
            for(var i : uint = 0; i < classAttrs.size(); i++) {
                if(i > 0) converter.str.append_view(", ");
                converter.convertAttributeValue(classAttrs.at(i));
            }
            converter.str.append_view("].map(w => window.$__uni_value(w)).filter(Boolean).join(\" \"))");
            first = false;
        } else if(classAttrs.size() == 1) {
            converter.append_js_attr_entry(classAttrs.at(0), &mut first);
        }
        for(var i : uint = 0; i < otherAttrs.size(); i++) {
            converter.append_js_attr_entry(otherAttrs.at(i), &mut first);
        }
        converter.str.append_view("}");

        }
    }

// Emits the JS `createElement` children for a JSX element/fragment. A child that
// is a bare `${...}` embed is a server-side Chemical expression: it has already
// run at compile/SSR time and written into the page buffer, so it must not leak
// into the client bundle (where it would reference compile-time-only names) and
// must not repeat that side effect. The server-rendered markup is adopted during
// hydration. `leading_comma` matches the call-site shape: true for
// `createElement(tag, props, child, ...)`, false for a `children: [ ... ]` array
// literal.
func (converter : &mut JsConverter) emit_jsx_children_js(children : &std::vector<*mut JsNode>, leading_comma : bool) {
        unsafe {
        var first = true
        for(var i : uint = 0; i < children.size(); i++) {
            const child = children.at(i)
            if(child == null) continue
            if(child.kind == JsNodeKind.ChemicalValue) continue
            if(leading_comma) {
                converter.str.append_view(", ")
            } else if(!first) {
                converter.str.append_view(", ")
            }
            first = false
            converter.convertJsNode(child)
        }

        }
    }

func (converter : &mut JsConverter) convertJSXElement(element : *mut JsJSXElement) {
        unsafe {
        // Remember where we are so expression diagnostics can point at this element
        // (JS nodes have no locations of their own).
        converter.current_element_loc = element.loc
        const tagNameNode = element.opening.tagName as *mut JsNode
        var isComponent = false
        var tagName = std::string_view()

        if(tagNameNode.kind == JsNodeKind.Identifier) {
            const jsId = tagNameNode as *mut JsIdentifier
            tagName = jsId.value
            if(element.componentSignature != null || (tagName.size() > 0 && tagName.at(0) >= 'A' && tagName.at(0) <= 'Z')) {
                isComponent = true
            }
        } else if(tagNameNode.kind == JsNodeKind.JSXExpressionContainer) {
            isComponent = true
        }

        if(isComponent) {
            converter.convertJSXComponent(element, tagName, tagNameNode)
        } else {
            converter.convertJSXNativeElement(element, tagName)
        }

        }
    }

func (converter : &mut JsConverter) convertJSXFragment(fragment : *mut JsJSXFragment) {
        unsafe {
        if(converter.target == BufferType.HTML) {
            for(var i : uint = 0; i < fragment.children.size(); i++) {
                 converter.convertJsNode(fragment.children.at(i));
            }
            return;
        }

        converter.str.append_view("$_ur.createElement($_ur.Fragment, null");

        converter.emit_jsx_children_js(&fragment.children, true);

        converter.str.append_view(")");

        }
    }
