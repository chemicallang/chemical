@no_mangle
public unsafe func universal_replacementNodeDeclare(builder : *mut ASTBuilder, diagnoser : *mut ASTDiagnoser, value : *mut EmbeddedNode) : *ASTNode {
        unsafe {
        const root = value.getDataPtr() as *mut JsComponentDecl;
        return root.signature.functionNode ;

        }
    }

func make_require_component_call_static(builder : *mut ASTBuilder, support : &mut SymResSupport, hash : size_t, location : ubigint) : *mut FunctionCall {
        unsafe {
        var value = builder.make_ubigint_value(hash, location)
        var base = builder.make_identifier(std::string_view("page"), support.pageNode, false, location);
        var id = builder.make_identifier(std::string_view("require_component"), support.requireComponentFn, false, location);
        const chain = builder.make_access_chain(&std::span<*mut Value>([ base, id ]), location)
        var call = builder.make_function_call_value(chain, location)
        var args = call.get_args();
        args.push(value)
        return call;

        }
    }

func make_set_component_hash_call_static(builder : *mut ASTBuilder, support : &mut SymResSupport, hash : size_t, parent : *mut ASTNode, location : ubigint) : *mut FunctionCallNode {
        unsafe {
        var value = builder.make_ubigint_value(hash, location)
        var base = builder.make_identifier(std::string_view("page"), support.pageNode, false, location);
        var id = builder.make_identifier(std::string_view("set_component_hash"), support.setComponentHashFn, false, location);
        const chain = builder.make_access_chain(&std::span<*mut Value>([ base, id ]), location)
        var call = builder.make_function_call_node(chain, parent, location)
        var args = call.get_args();
        args.push(value)
        return call;

        }
    }

@no_mangle
public unsafe func universal_replacementNode(builder : *mut ASTBuilder, diagnoser : *mut ASTDiagnoser, value : *mut EmbeddedNode) : *ASTNode {
        unsafe {
        const root = value.getDataPtr() as *mut JsComponentDecl;
        const funcNode = root.signature.functionNode;
        const body = funcNode.add_body();

        var support = root.support

        var converter = JsConverter {
            builder : builder,
            diagnoser : diagnoser,
            support : &raw mut support,
            vec : body,
            parent : funcNode,
            str : std::string(),
            jsx_parent : view(""),
            t_counter : 0,
            state_vars : std::vector<std::string_view>(),
            state_inits : std::vector<JsStateInit>(),
            current_func : funcNode,
            component_props_name : root.signature.propsName,
            ssr_locals : std::vector<JsSsrLocal>(),
            context_vars : std::vector<JsContextVar>(),
            ssr_bound_param : std::string_view(),
            ssr_bound_param_valid : false,
            ssr_bound_param_value : ssr_js_eval_invalid(),
            ssr_index_param : std::string_view(),
            ssr_index_param_valid : false,
            ssr_index_param_value : ssr_js_eval_invalid(),
            router_outlet_routes : std::vector<*mut JsNode>(),
            declared_prop_names : std::vector<std::string_view>()
        }

        // The component's own props struct: `{...props}` on a DOM element forwards
        // the implicit attributes only, so these names are filtered out of the
        // client spread (SSR filters the same list via `SsrAttribute.declared`).
        const selfPropsStruct = root.signature.propsStruct
        if(selfPropsStruct != null) {
            const selfPropMembers = selfPropsStruct.getMembers()
            if(selfPropMembers != null) {
                for(var pi : uint = 0; pi < selfPropMembers.size(); pi++) {
                    converter.declared_prop_names.push(selfPropMembers.get(pi).getName())
                }
            }
        }

        const nodeLocation = value.getEncodedLocation()
        const location = intrinsics::get_raw_location()

        if(root.body != null && root.body.kind == JsNodeKind.Block) {
            const block = root.body as *mut JsBlock;
            const returned = find_returned_jsx(block);
            // R4: duplicate router names in one component body (diagnostic only).
            converter.router_validate_block(block);
            // A router-only component body (the canonical `#universal App() { router ... }`)
            // has no top-level `return`; it still needs the emission path so the
            // router wrappers/stubs are generated.
            if(returned != null || router_has_decl(block)) {

                // Each universal component is very simple
                // it generates this in C
                // if(required_component(hash)) { set_component_required(hash, false); append_to_js_buffer("function Component(...) {...}") }
                // append_to_html_buffer("<span>SSR HTML</span>")

                // the encoded location of the component used as a hash
                const selfHash = funcNode.getEncodedLocation() as size_t;

                // 0. Put Existing Chain in
                converter.put_chain_in();

                // 1. Put Component Js Function (if required)
                var idx_s = std::string("idx_")
                idx_s.append_uinteger(location)
                const indexName = builder.allocate_view(idx_s.to_view());
            
                var ph_s = std::string("ph_")
                ph_s.append_uinteger(location)
                const prevHoistName = builder.allocate_view(ph_s.to_view());
            
                var pageId = builder.make_identifier(std::string_view("page"), support.pageNode, false, location);

                var checkRequired = make_require_component_call_static(builder, &mut support, selfHash, location)
                var ifRequiredStmt = builder.make_if_stmt(checkRequired, converter.parent, location);
                const ifRequiredBody = ifRequiredStmt.get_body()
                ifRequiredBody.push(make_set_component_hash_call_static(builder, &mut support, selfHash, converter.parent, location))

                // Emitting the definition, recording its range, and hoisting it above
                // earlier dispatch lines all live inside the guard. When the component
                // is already present (e.g. in an attached shared sink) this costs one
                // `require_component` lookup and nothing else.
                converter.target = BufferType.JavaScript;
                const rootBody = converter.vec
                converter.vec = ifRequiredBody

                // Record index and prev_hoist
                var getJsPosId = builder.make_identifier(std::string_view("get_js_pos"), support.getJsPosFn, false, location)
                const getJsPosCall = builder.make_function_call_value(builder.make_access_chain(&std::span<*mut Value>([ pageId, getJsPosId ]), location), location);
                var indexVar = builder.make_varinit_stmt(false, false, &indexName, builder.get_u64_type(), getJsPosCall, AccessSpecifier.Internal, converter.parent, location);
                converter.vec.push(indexVar);

                var jsHoistPosId = builder.make_identifier(std::string_view("js_hoist_pos"), support.js_hoist_pos, false, location)
                const hoistPosAccess = builder.make_access_chain(&std::span<*mut Value>([ pageId, jsHoistPosId ]), location);
                var prevHoistVar = builder.make_varinit_stmt(false, false, &prevHoistName, builder.get_u64_type(), hoistPosAccess, AccessSpecifier.Internal, converter.parent, location);
                converter.vec.push(prevHoistVar);

                // generating the js into the if required body
                append_universal_component_js(&mut converter, root);
                converter.put_chain_in();

                // Perform hoisting logic
                const currentPosCall = builder.make_function_call_value(builder.make_access_chain(&std::span<*mut Value>([ pageId, getJsPosId ]), location), location);
            
                var fe_s = std::string("fe_")
                fe_s.append_uinteger(location)
                const fromEndName = builder.allocate_view(fe_s.to_view());
                var fromEndVar = builder.make_varinit_stmt(false, false, &fromEndName, builder.get_u64_type(), currentPosCall, AccessSpecifier.Internal, converter.parent, location);
                converter.vec.push(fromEndVar);

                // delta = page->js_hoist_pos - prev_hoist
                const currentHoistPos = builder.make_access_chain(&std::span<*mut Value>([ pageId, jsHoistPosId ]), location);
                const deltaVal = builder.make_expression_value(currentHoistPos, builder.make_identifier(&prevHoistName, prevHoistVar, false, location), Operation.Subtraction, builder.get_u64_type(), location);
            
                var dl_s = std::string("dl_")
                dl_s.append_uinteger(location)
                const deltaName = builder.allocate_view(dl_s.to_view());
                var deltaVar = builder.make_varinit_stmt(false, false, &deltaName, builder.get_u64_type(), deltaVal, AccessSpecifier.Internal, converter.parent, location);
                converter.vec.push(deltaVar);

                // updated_index = index + delta
                const updatedIndexVal = builder.make_expression_value(builder.make_identifier(&indexName, indexVar, false, location), builder.make_identifier(&deltaName, deltaVar, false, location), Operation.Addition, builder.get_u64_type(), location);
            
                var ui_s = std::string("ui_")
                ui_s.append_uinteger(location)
                const updatedIndexName = builder.allocate_view(ui_s.to_view());
                var updatedIndexVar = builder.make_varinit_stmt(false, false, &updatedIndexName, builder.get_u64_type(), updatedIndexVal, AccessSpecifier.Internal, converter.parent, location);
                converter.vec.push(updatedIndexVar);

                // Record the range this definition will occupy, for a build that
                // splits a shared bundle into per-route chunks: the hoist moves the
                // block to the CURRENT js_hoist_pos, so the unit is
                // [js_hoist_pos, js_hoist_pos + (fromEnd - updated_index)). Recording
                // it before the move keeps the numbers the caller can observe.
                //
                // `require_component` records *who* uses the component; this records
                // *where its bytes are*. Together they are the unit graph.
                var unitName = std::string()
                get_module_scoped_name(funcNode, root.signature.name, &mut unitName)
                var unitNameView = builder.allocate_view(unitName.to_view())

                var recordUnitId = builder.make_identifier(std::string_view("record_js_unit"), support.recordJsUnitFn, false, location)
                var recordUnitCall = builder.make_function_call_node(
                    builder.make_access_chain(&std::span<*mut Value>([ pageId as *mut Value, recordUnitId as *mut Value ]), location),
                    converter.parent,
                    location
                );
                var recordUnitArgs = recordUnitCall.get_args()
                recordUnitArgs.push(builder.make_ubigint_value(selfHash as ubigint, location) as *mut Value)
                recordUnitArgs.push(builder.make_string_value(&unitNameView, location) as *mut Value)
                // The unit starts at the CURRENT hoist position: nested child
                // components emitted above may already have advanced it and
                // shifted this definition right by their hoisted bytes. The old
                // pre-emit position (`prev_hoist`) would overlap the child range.
                recordUnitArgs.push(builder.make_access_chain(&std::span<*mut Value>([ pageId, jsHoistPosId ]), location) as *mut Value)
                const unitLenVal = builder.make_expression_value(builder.make_identifier(&fromEndName, fromEndVar, false, location), builder.make_identifier(&updatedIndexName, updatedIndexVar, false, location), Operation.Subtraction, builder.get_u64_type(), location);
                recordUnitArgs.push(unitLenVal as *mut Value)
                converter.vec.push(recordUnitCall)

                var moveJsRangeId = builder.make_identifier(std::string_view("move_js_range"), support.moveJsRangeFn, false, location)

                // move_js_range(updated_index, fromEnd, page->js_hoist_pos)
                var moveCall = builder.make_function_call_node(
                    builder.make_access_chain(&std::span<*mut Value>([ pageId, moveJsRangeId ]), location),
                    converter.parent,
                    location
                );
                moveCall.get_args().push(builder.make_identifier(&updatedIndexName, updatedIndexVar, false, location));
                moveCall.get_args().push(builder.make_identifier(&fromEndName, fromEndVar, false, location));
                moveCall.get_args().push(builder.make_access_chain(&std::span<*mut Value>([ pageId, jsHoistPosId ]), location));
                converter.vec.push(moveCall);

                // page->js_hoist_pos += (fromEnd - updated_index)
                const deltaLenVal = builder.make_expression_value(builder.make_identifier(&fromEndName, fromEndVar, false, location), builder.make_identifier(&updatedIndexName, updatedIndexVar, false, location), Operation.Subtraction, builder.get_u64_type(), location);
                const updateHoistPosVal = builder.make_expression_value(builder.make_access_chain(&std::span<*mut Value>([ pageId, jsHoistPosId ]), location), deltaLenVal, Operation.Addition, builder.get_u64_type(), location);
                converter.vec.push(builder.make_assignment_stmt(builder.make_access_chain(&std::span<*mut Value>([ pageId, jsHoistPosId ]), location), updateHoistPosVal, Operation.Assignment, converter.parent, location));

                converter.vec = rootBody

                // put the if statement
                converter.vec.push(ifRequiredStmt)

                // 3. HTML emission (skipped when this call exists only to emit the
                // component's client JS; see HtmlPage.render_js_only).
                //
                // The client-JS pass converts this component body with target
                // JavaScript and calls each child component's server function to emit
                // that child's client JS. Without this guard the child would also
                // render its whole SSR subtree here and then render it again in the
                // HTML pass below, making server rendering exponential in
                // component-tree depth.
                const renderJsOnlyId = builder.make_identifier(std::string_view("render_js_only"), support.renderJsOnlyNode, false, location);
                const renderJsOnlyAccess = builder.make_access_chain(&std::span<*mut Value>([ pageId, renderJsOnlyId ]), location)
                var ssrGuardIf = builder.make_if_stmt(renderJsOnlyAccess, converter.parent, location)
                const outerVec = converter.vec
                converter.vec = ssrGuardIf.add_else_body()
                converter.target = BufferType.HTML;
                // Emit component body statements (var decls, if/else chains, conditional
                // returns) first so locals referenced by the returned JSX ({variant})
                // exist at SSR time. The final return is skipped here — it is converted
                // below unless a conditional-return chain already rendered it.
                const finalRendered = converter.emit_ssr_body_statements(block, returned);
                if(!finalRendered && returned != null) {
                    converter.convertJsNode(returned);
                }
                converter.put_chain_in();
                converter.vec = outerVec
                converter.vec.push(ssrGuardIf)

            }
        }

        var scope = builder.make_scope(root.signature.functionNode.getParent(), location);
        var scope_nodes = scope.getNodes();
        scope_nodes.push(root.signature.functionNode );
        return scope;

        }
    }
