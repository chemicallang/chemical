@no_mangle
public unsafe func universal_symResSigNode(visitor : *mut SymResLinkSignature, node : *mut EmbeddedNode) {
        unsafe {
        // no type or value is included in this node which requires resolution at link signature
        // other than HtmlPage type, however we are comfortable resolving that after

        }
    }

@no_mangle
public unsafe func universal_symResNode(visitor : *mut SymResLinkBody, node : *mut EmbeddedNode) {
        unsafe {
        const resolver = visitor.getSymbolResolver();
        const table = visitor.getSymbolTable();
        const diagnoser = visitor.getAstDiagnoser()
        const loc = node.getEncodedLocation();
        const root = node.getDataPtr() as *mut JsComponentDecl;

        root.htmlPageNode = resolver.resolve(std::string_view("HtmlPage"));
        if(root.htmlPageNode == null) {
            resolver.error(std::string_view("could not find HtmlPage"), loc);
        }

        // Hydration safety (§3.15b): a component that reads the clock, a random
        // number or browser-only state during render produces markup the client
        // cannot reproduce. Handlers and effects are exempt (lambdas).
        hydration_check_body_impl(root.signature.js_body, &root.signature.name, diagnoser, loc);

        // Typed props: resolve `#universal X(props : PropsStruct)` to the struct so
        // call sites can validate attribute names. A missing or non-struct type is
        // reported here, at the component, not at every call site.
        if(root.signature.propsTypeName.size() > 0) {
            var propsTypeName = root.signature.propsTypeName
            const propsNode = resolver.resolve(&propsTypeName);
            if(propsNode == null) {
                var msg = std::string("props type '");
                msg.append_view(&propsTypeName);
                msg.append_view("' of component '");
                msg.append_view(&root.signature.name);
                msg.append_view("' was not found");
                resolver.error(msg.to_view(), loc);
            } else if(propsNode.getKind() != ASTNodeKind.StructDecl) {
                var msg = std::string("props type '");
                msg.append_view(&propsTypeName);
                msg.append_view("' of component '");
                msg.append_view(&root.signature.name);
                msg.append_view("' must be a struct");
                resolver.error(msg.to_view(), loc);
            } else {
                root.signature.propsStruct = propsNode as *mut StructDefinition;
            }
        }

        // Browser-surface check (Phase 2): the client/JS job resolves host names
        // against the per-job ambient index. The server job returns immediately;
        // the index is built from marked provider modules before this component
        // is linked. Runs after props resolution so the later member checks can
        // use `propsStruct`.
        // The job builder is what turns an indexed provider type declaration
        // (`Event`, `Element`) into the linked type a handler parameter or a
        // `ref` local is bound to.
        var builder = resolver.getJobBuilder()
        body_check_with_resolver(root.signature.js_body, &root.signature.name, &root.signature.propsName,
                                 root.signature.propsStruct, resolver, &raw mut builder, diagnoser, loc);

        // creating the component function
        // func name(page : &mut HtmlPage, attrs : SsrAttributeList) : void
        const voidType = builder.make_void_type(loc);
        const funcDecl = builder.make_function(&root.signature.name, voidType, false, node.getParent(), loc);
        if(root.signature.access == AccessSpecifier.Public || root.signature.access == AccessSpecifier.Protected) {
            funcDecl.setAccessSpecifier(root.signature.access)
        }

        // the first param for the function, page : &mut HtmlPage
        const linked = builder.make_linked_type(std::string_view("HtmlPage"), root.htmlPageNode, loc);
        const ref = builder.make_reference_type(linked, true, loc);
        const params = funcDecl.get_params();
        const param = builder.make_function_param(std::string_view("page"), ref, 0, null, false, funcDecl, loc);
        params.push(param);

        // resolution of required types and functions for code generation
        root.support.pageNode = param ;
        resolve_page_children(resolver, &mut root.support, diagnoser, root.support.pageNode, loc);
        sym_res_support(resolver, &mut root.support, diagnoser, loc);

        // the second param for the function, attrs : SsrAttributeList
        const attrListNodeType = builder.make_linked_type(std::string_view("SsrAttributeList"), root.support.ssrAttributeListNode, loc);
        const attrListPtrType = builder.make_ptr_type(attrListNodeType as *mut BaseType, false, loc);
        const param2 = builder.make_function_param(std::string_view("attrs"), attrListPtrType as *mut BaseType, 1, null, false, funcDecl, loc);
        params.push(param2)
        // the third param for the function, children : SsrText
        const childrenType = builder.make_linked_type(std::string_view("SsrText"), root.support.ssrTextLinkedNode, loc);
        const param3 = builder.make_function_param(std::string_view("children"), childrenType as *mut BaseType, 2, null, false, funcDecl, loc);
        params.push(param3)
        root.support.childrenParamNode = param3 ;
        // add a body
        funcDecl.add_body();

        // set the function to signature, so we can actually access it later
        root.signature.functionNode = funcDecl;

        // start a scope to store symbols
        table.scope_start();

        // declare the page param
        table.declare(std::string_view("page"), param)

        // visit the body
        visitor.visitEmbeddedNode(node)

        // resolve components
        sym_res_components(&mut root.components, resolver, visitor.getAstDiagnoser())

        // end the scope
        table.scope_end();


        }
    }

@no_mangle
public unsafe func universal_symResDeclareNode(resolver : *mut SymbolResolver, node : *mut EmbeddedNode) {
        unsafe {
        const comp = node.getDataPtr() as *mut JsComponentDecl;
        resolver.declare_tld_default(&comp.signature.name, node);

        }
    }
