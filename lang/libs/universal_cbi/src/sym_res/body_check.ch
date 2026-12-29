// Component body check (Phase 2/3): the client/JS job resolves the component's
// `props` field reads and browser host names against the per-job index built
// from marked provider modules.
//
// Rules implemented here:
//   * WEB-BODY-008 — a closed host name (`document`, `window`, ...) has no
//     indexed provider. This is the Phase 2 rule and is unchanged.
//   * WEB-BODY-001 — `props.X` where `X` is not a declared field of the
//     component's props struct.
//   * WEB-BODY-002 — a *direct* member of an ambient root (`document.X`,
//     `window.X`, ...) that the indexed type does not declare.
//   * WEB-BODY-006 — a hook called conditionally or inside a handler/effect
//     lambda, so the call order can change between renders.
//   * WEB-BODY-009 — a bare JS call resolves to a top-level Chemical function.
//     The SSR side may fold it, but the emitted client JS calls an undefined
//     name and hydration replaces the section with the fallback.
//   * WEB-BODY-005 — counted, never an error in this phase: a member access
//     through a deeper chain or an unknown local/expression. `[body]
//     component=... untyped=N` is printed under CHEM_DEBUG_INDEX/CHEM_DEBUG_BODY.
//
// Only a direct member of an ambient root is an error, which keeps common
// corpus code (`document.body.classList`, `document.querySelector(...).x`)
// from being rejected before the Element surface exists. The ambient checks
// (008/001/002/006/005) run on the client/JS job and on any job with an indexed
// provider; the server job generates SSR and does not run them. WEB-BODY-009
// is independent of the ambient surface and runs on every job: a bare call to
// a Chemical top-level function is invalid in the client JS the body emits.

func bc_is_host_name(name : &std::string_view) : bool {
        unsafe {
        if(name.equals(std::string_view("document"))) return true
        if(name.equals(std::string_view("window"))) return true
        if(name.equals(std::string_view("localStorage"))) return true
        if(name.equals(std::string_view("sessionStorage"))) return true
        if(name.equals(std::string_view("navigator"))) return true
        if(name.equals(std::string_view("fetch"))) return true
        if(name.equals(std::string_view("location"))) return true
        if(name.equals(std::string_view("history"))) return true
        if(name.equals(std::string_view("WebSocket"))) return true
        return false

        }
}

// The ambient roots whose direct members are checked. `fetch` is in the closed
// host list but takes parameters, so it has no member surface.
func bc_is_ambient_root(name : &std::string_view) : bool {
        unsafe {
        if(name.equals(std::string_view("document"))) return true
        if(name.equals(std::string_view("window"))) return true
        if(name.equals(std::string_view("localStorage"))) return true
        if(name.equals(std::string_view("navigator"))) return true
        return false

        }
}

// The runtime's hooks. A hook call that is not unconditional is WEB-BODY-006.
func bc_is_hook_name(name : &std::string_view) : bool {
        unsafe {
        if(name.equals(std::string_view("useEffect"))) return true
        if(name.equals(std::string_view("useLayoutEffect"))) return true
        if(name.equals(std::string_view("useMemo"))) return true
        if(name.equals(std::string_view("useCallback"))) return true
        if(name.equals(std::string_view("useRef"))) return true
        if(name.equals(std::string_view("useState"))) return true
        if(name.equals(std::string_view("useReducer"))) return true
        if(name.equals(std::string_view("useContext"))) return true
        if(name.equals(std::string_view("useUnmount"))) return true
        if(name.equals(std::string_view("useErrorBoundary"))) return true
        return false

        }
}

// Framework internals and dynamic global slots are never part of the public
// Window surface; a member access on them is a counted edge, not an error.
// `$__uni_*` is runtime-internal, `__reportError` is the error hook, and any
// other `__*` name is the conventional dynamic-global escape hatch used by
// tests and app code to hang state off `window`. Checking those against the
// typed `Window` struct would reject real browser code.
func bc_is_framework_member(name : &std::string_view) : bool {
        unsafe {
        const is_framework = name.size() > 6 && name.at(0) == '$' && name.at(1) == '_' && name.at(2) == '_' && name.at(3) == 'u' && name.at(4) == 'n' && name.at(5) == 'i' && name.at(6) == '_'
        if(is_framework) {
            return true
        }
        if(name.size() >= 2 && name.at(0) == '_' && name.at(1) == '_') {
            return true
        }
        return false

        }
}

func bc_debug_enabled() : bool {
        unsafe {
        if(getenv("CHEM_DEBUG_INDEX\0" as *char) != null) return true
        if(getenv("CHEM_DEBUG_BODY\0" as *char) != null) return true
        return false

        }
}

// Counts one WEB-BODY-005 edge. With `CHEM_DEBUG_BODY` set the edge is
// printed with the reason and the name that could not be typed, which is what
// the strict-005 follow-ups are measured against (`kind` says which typing rule
// would retire it, `name` which member/identifier was unresolved).
func bc_untyped(ctx : &mut BcCtx, kind : &std::string_view, name : &std::string_view) {
        unsafe {
        ctx.untyped = ctx.untyped + 1
        if(bc_debug_enabled()) {
            printf("[body-edge] comp=%.*s kind=%.*s name=%.*s\n",
                ctx.comp.size() as int, ctx.comp.data(),
                kind.size() as int, kind.data(),
                name.size() as int, name.data())
        }

        }
}

func bc_list_has(list : &std::vector<std::string_view>, name : &std::string_view) : bool {
        unsafe {
        for(var i : uint = 0; i < list.size(); i++) {
            if(list.at(i).equals(name)) { return true }
        }
        return false

        }
}

func bc_list_push(list : &mut std::vector<std::string_view>, name : &std::string_view) {
        unsafe {
        if(name.size() == 0) { return }
        if(!bc_list_has(list, name)) {
            list.push(*name)
        }

        }
}

func bc_ptr_list_has(list : *mut std::vector<std::string_view>, name : &std::string_view) : bool {
        unsafe {
        for(var i : uint = 0; i < list.size(); i++) {
            if(list.at(i).equals(name)) { return true }
        }
        return false

        }
}

func bc_ptr_list_push(list : *mut std::vector<std::string_view>, name : &std::string_view) {
        unsafe {
        if(name.size() == 0) { return }
        if(!bc_ptr_list_has(list, name)) {
            list.push(*name)
        }

        }
}

func bc_key_seen(list : *mut std::vector<std::string>, key : &std::string) : bool {
        unsafe {
        for(var i : uint = 0; i < list.size(); i++) {
            const existing = list.get_ptr(i)
            if(existing.equals(key)) { return true }
        }
        return false

        }
}

// ── member lookup ──────────────────────────────────────────────────────────

// A struct field declared without an explicit specifier is `private` in the
// parser while still being initializable from a call site (`props.title`), so
// only `internal` is hidden. This is what keeps `Document.handle` out of the
// browser surface.
func bc_is_exposed(node : *mut ASTNode) : bool {
        unsafe {
        const spec = node.getAccessSpecifier()
        return spec != AccessSpecifier.Internal

        }
}

func bc_find_field(container : *mut StructDefinition, name : &std::string_view,
                   outType : *mut *mut BaseType) : bool {
        unsafe {
        if(container == null) return false
        const members = container.getMembers()
        if(members == null) return false
        for(var i : uint = 0; i < members.size(); i++) {
            const member = members.get(i)
            if(member == null) continue
            if(!bc_is_exposed(member as *mut ASTNode)) continue
            if(member.getName().equals(name)) {
                *outType = member.getType()
                return true
            }
        }
        return false

        }
}

// A member exists when it is a field or a method. Generated `init`/`drop`
// functions and non-public members are not part of the surface (`Document`'s
// `internal var handle`, for example).
func bc_find_member(container : *mut StructDefinition, name : &std::string_view,
                    outType : *mut *mut BaseType) : bool {
        unsafe {
        if(bc_find_field(container, name, outType)) return true
        if(container == null) return false
        const functions = container.getFunctions()
        if(functions == null) return false
        for(var i : uint = 0; i < functions.size(); i++) {
            const node = functions.get(i)
            if(node == null || node.getKind() != ASTNodeKind.FunctionDecl) continue
            if(!bc_is_exposed(node)) continue
            const fn = node as *mut FunctionDeclaration
            const attrs = fn.getAttributes()
            if(attrs.is_generated) continue
            const fnName = fn.getName()
            if(fnName.equals(std::string_view("init")) || fnName.equals(std::string_view("drop"))) continue
            if(fnName.equals(name)) {
                *outType = fn.getReturnType()
                return true
            }
        }
        return false

        }
}

// A named return type is a LinkedType whose linked node is the StructDecl. A
// type that is not linked to a struct is unknown: the caller counts the edge
// and never reports a missing member for it.
func bc_struct_of_type(type : *mut BaseType) : *mut StructDefinition {
        unsafe {
        if(type == null) return null
        if(type.getKind() != BaseTypeKind.Linked) return null
        const linked = type as *mut LinkedType
        const node = linked.getLinkedNode()
        if(node == null) return null
        if(node.getKind() != ASTNodeKind.StructDecl) return null
        return node as *mut StructDefinition

        }
}

// A local whose type the checker follows (strict-005 follow-ups c/d): a
// `var`/`const`/`state` binding inferred from its initializer, a JSX event
// handler's parameter (`dom::Event`), or a `ref` local (`ref={x}`: `x.current`
// is the attached `dom::Element`).
struct BcLocal {
    var name : std::string_view
    var type : *mut BaseType
    var is_ref : bool
    // A JS array built in the body (`var list = []`, `.filter(...)` results):
    // the JS array surface resolves on it without needing a Chemical type.
    var is_array : bool
    // An opaque object the runtime owns (`createContext`, `useContext`, memo/
    // callback results). Its members are the runtime's business, so they resolve
    // as dynamic instead of counting an edge.
    var is_dynamic : bool
    // The arrow/function node a local callable was bound to (`var handler =
    // (e) => ...`), so a call site that needs the callback's parameters can
    // type them from the callee's declared function parameter.
    var fn_node : *mut JsNode
}

struct BcCtx {
    var comp : std::string_view
    var propsName : std::string_view
    var propsStruct : *mut StructDefinition
    var locals : *mut std::vector<std::string_view>
    var typedLocals : *mut std::vector<BcLocal>
    var builder : *mut ASTBuilder
    var diag : *mut ASTDiagnoser
    var loc : ubigint
    var resolver : *mut SymbolResolver
    // The host/member/hook checks only run when the job has an ambient surface
    // (a client/JS job or an indexed provider). The Chemical-call rule does not
    // depend on that surface and runs for every `#universal` body.
    var checkAmbient : bool
    var reportedProps : *mut std::vector<std::string_view>
    var reportedMembers : *mut std::vector<std::string>
    var reportedHooks : *mut std::vector<std::string_view>
    var reportedCalls : *mut std::vector<std::string_view>
    var untyped : uint
}

// Runtime factories whose result is an opaque JS object (a context handle, a
// memoised value, a callback identity). The checker does not model their
// members; they resolve as dynamic.
func bc_is_dynamic_factory(name : &std::string_view) : bool {
        unsafe {
        if(name.equals(std::string_view("createContext"))) return true
        if(name.equals(std::string_view("useContext"))) return true
        if(name.equals(std::string_view("useMemo"))) return true
        if(name.equals(std::string_view("useCallback"))) return true
        if(name.equals(std::string_view("useReducer"))) return true
        if(name.equals(std::string_view("useId"))) return true
        // A constructed JS object (`new Date()`, `new Map()`) has the runtime's
        // shape, not a declared one.
        if(name.equals(std::string_view("Date"))) return true
        if(name.equals(std::string_view("Map"))) return true
        if(name.equals(std::string_view("Set"))) return true
        if(name.equals(std::string_view("URL"))) return true
        if(name.equals(std::string_view("URLSearchParams"))) return true
        if(name.equals(std::string_view("RegExp"))) return true
        return false
        }
}

// The JS array surface (strict-005 follow-up e): a local the body builds as an
// array (`var list = []`, `xs.filter(...)`) is a JS array, so its own members
// resolve even when the element type is not modelled.
func bc_is_js_array_member(name : &std::string_view) : bool {
        unsafe {
        if(name.equals(std::string_view("length"))) return true
        if(name.equals(std::string_view("push"))) return true
        if(name.equals(std::string_view("pop"))) return true
        if(name.equals(std::string_view("shift"))) return true
        if(name.equals(std::string_view("unshift"))) return true
        if(name.equals(std::string_view("splice"))) return true
        if(name.equals(std::string_view("slice"))) return true
        if(name.equals(std::string_view("concat"))) return true
        if(name.equals(std::string_view("join"))) return true
        if(name.equals(std::string_view("indexOf"))) return true
        if(name.equals(std::string_view("lastIndexOf"))) return true
        if(name.equals(std::string_view("includes"))) return true
        if(name.equals(std::string_view("find"))) return true
        if(name.equals(std::string_view("findIndex"))) return true
        if(name.equals(std::string_view("filter"))) return true
        if(name.equals(std::string_view("map"))) return true
        if(name.equals(std::string_view("forEach"))) return true
        if(name.equals(std::string_view("some"))) return true
        if(name.equals(std::string_view("every"))) return true
        if(name.equals(std::string_view("reduce"))) return true
        if(name.equals(std::string_view("sort"))) return true
        if(name.equals(std::string_view("reverse"))) return true
        if(name.equals(std::string_view("flat"))) return true
        if(name.equals(std::string_view("flatMap"))) return true
        if(name.equals(std::string_view("at"))) return true
        if(name.equals(std::string_view("fill"))) return true
        if(name.equals(std::string_view("keys"))) return true
        if(name.equals(std::string_view("values"))) return true
        if(name.equals(std::string_view("entries"))) return true
        return false
        }
}

// Whether a member chain is rooted at a local the checker treats as dynamic
// (a runtime object), so a deeper chain of its members is the runtime's shape,
// not an untyped edge.
func bc_chain_dynamic(ctx : &mut BcCtx, node : *mut JsNode) : bool {
        unsafe {
        var current = node
        var guard : int = 0
        while(current != null && guard < 16) {
            guard = guard + 1
            if(current.kind == JsNodeKind.Identifier) {
                const local = bc_local_find(ctx, &(current as *mut JsIdentifier).value)
                if(local != null && local.is_dynamic) { return true }
                return false
            }
            if(current.kind == JsNodeKind.MemberAccess) {
                current = (current as *mut JsMemberAccess).object
                continue
            }
            if(current.kind == JsNodeKind.FunctionCall) {
                current = (current as *mut JsFunctionCall).callee
                continue
            }
            if(current.kind == JsNodeKind.IndexAccess) {
                current = (current as *mut JsIndexAccess).object
                continue
            }
            if(current.kind == JsNodeKind.Paren) {
                current = (current as *mut JsParen).expression
                continue
            }
            return false
        }
        return false
        }
}

// The binding for `name`, or null. Later declarations shadow earlier ones, so
// the search runs backwards.
func bc_local_find(ctx : &mut BcCtx, name : &std::string_view) : *mut BcLocal {
        unsafe {
        if(ctx.typedLocals == null) return null
        var i = ctx.typedLocals.size()
        while(i > 0) {
            i = i - 1
            const local = ctx.typedLocals.get_ptr(i)
            if(local.name.equals(name)) { return local }
        }
        return null

        }
}

func bc_local_type(ctx : &mut BcCtx, name : &std::string_view) : *mut BaseType {
        unsafe {
        const local = bc_local_find(ctx, name)
        if(local == null) return null
        return local.type

        }
}

func bc_local_bind(ctx : &mut BcCtx, name : &std::string_view, type : *mut BaseType, is_ref : bool) {
        unsafe {
        bc_local_bind_fn(ctx, name, type, is_ref, null)

        }
}

func bc_local_bind_fn(ctx : &mut BcCtx, name : &std::string_view, type : *mut BaseType,
                      is_ref : bool, fn_node : *mut JsNode) {
        unsafe {
        bc_local_push(ctx, name, type, is_ref, false, false, fn_node)

        }
}

func bc_local_push(ctx : &mut BcCtx, name : &std::string_view, type : *mut BaseType,
                   is_ref : bool, is_array : bool, is_dynamic : bool, fn_node : *mut JsNode) {
        unsafe {
        if(ctx.typedLocals == null || name.size() == 0) return
        if(name.equals(&ctx.propsName)) return
        ctx.typedLocals.push(BcLocal {
            name : *name,
            type : type,
            is_ref : is_ref,
            is_array : is_array,
            is_dynamic : is_dynamic,
            fn_node : fn_node
        })

        }
}

// ── chain resolution (Phase 5b) ─────────────────────────────────────────────
//
// A component body is JS text, so a chain like
// `document.body.classList.contains("x")` reaches the checker as nested
// `JsMemberAccess` nodes. v1 stopped at a direct member of an ambient root. The
// helpers below follow one or more members, but only while the base type is
// known at every step: a member of a linked `dom` struct (5a) is checked, an
// array/vector element keeps the chain alive, and `Option<T>` unwraps to `T`.
// Anything else (an untyped local, an arrow parameter, a built-in) still counts
// a WEB-BODY-005 edge and is never an error.

// The declaration name of a generic type (`Option`, `vector`, ...). A generic
// type may be linked to its declaration wrapper (before instantiation) or to a
// concrete `StructDecl`/`VariantDecl` (after), so all four shapes are handled.
func bc_generic_name(type : *mut BaseType) : std::string_view {
        unsafe {
        if(type == null || type.getKind() != BaseTypeKind.Generic) return std::string_view()
        const gen = type as *mut GenericType
        const linked = gen.getLinkedType()
        if(linked == null) return std::string_view()
        const node = linked.getLinkedNode()
        if(node == null) return std::string_view()
        // Generic wrappers resolve to their master implementation's name.
        return node.getNodeIdentifier()

        }
    }

// Follow references/pointers and unwrap `Option<T>`. Bounded so a malformed
// self-referential type cannot spin the checker.
func bc_strip_wrappers(type : *mut BaseType) : *mut BaseType {
        unsafe {
        var t = type
        var guard : int = 0
        while(t != null && guard < 8) {
            const kind = t.getKind()
            if(kind == BaseTypeKind.Reference) {
                t = (t as *mut ReferenceType).getChildType()
                guard = guard + 1
                continue
            }
            if(kind == BaseTypeKind.Pointer) {
                t = (t as *mut PointerType).getChildType()
                guard = guard + 1
                continue
            }
            if(kind == BaseTypeKind.Literal) {
                t = (t as *mut LiteralType).getChildType()
                guard = guard + 1
                continue
            }
            if(kind == BaseTypeKind.Dynamic) {
                t = (t as *mut DynamicType).getChildType()
                guard = guard + 1
                continue
            }
            if(kind == BaseTypeKind.Generic && bc_generic_name(t).equals(std::string_view("Option"))) {
                const gen = t as *mut GenericType
                if(gen.getArgumentCount() >= 1) {
                    t = gen.getArgumentType(0)
                    guard = guard + 1
                    continue
                }
            }
            return t
        }
        return t

        }
    }

func bc_is_container(type : *mut BaseType) : bool {
        unsafe {
        const t = bc_strip_wrappers(type)
        if(t == null) return false
        if(t.getKind() == BaseTypeKind.Array) return true
        if(t.getKind() == BaseTypeKind.Generic && bc_generic_name(t).equals(std::string_view("vector"))) return true
        return false

        }
    }

// The element type of an array or `std::vector<T>`, or null when `type` is not
// a container.
func bc_container_element(type : *mut BaseType) : *mut BaseType {
        unsafe {
        const t = bc_strip_wrappers(type)
        if(t == null) return null
        if(t.getKind() == BaseTypeKind.Array) {
            return (t as *mut ArrayType).getElementType()
        }
        if(t.getKind() == BaseTypeKind.Generic && bc_generic_name(t).equals(std::string_view("vector"))) {
            const gen = t as *mut GenericType
            if(gen.getArgumentCount() >= 1) {
                return gen.getArgumentType(0)
            }
        }
        return null

        }
    }

// Container members the corpus uses. A method that is not modelled returns
// false, and the caller counts an untyped edge rather than reporting a missing
// member — an incomplete container model must never reject real JS.
func bc_container_member(type : *mut BaseType, name : &std::string_view,
                         outType : *mut *mut BaseType) : bool {
        unsafe {
        const element = bc_container_element(type)
        if(name.equals(std::string_view("length")) || name.equals(std::string_view("size"))) {
            *outType = null
            return true
        }
        if(name.equals(std::string_view("get"))) { *outType = element; return true }
        if(name.equals(std::string_view("at"))) { *outType = element; return true }
        if(name.equals(std::string_view("at_ref"))) { *outType = element; return true }
        if(name.equals(std::string_view("at_mut"))) { *outType = element; return true }
        if(name.equals(std::string_view("get_ptr"))) { *outType = element; return true }
        if(name.equals(std::string_view("data"))) { *outType = element; return true }
        if(name.equals(std::string_view("forEach")) || name.equals(std::string_view("map"))) {
            // The callable's return/parameter types are not modelled; the call
            // itself is a known container operation, so it is not an edge.
            *outType = null
            return true
        }
        if(name.equals(std::string_view("filter")) || name.equals(std::string_view("find"))) {
            *outType = null
            return true
        }
        if(name.equals(std::string_view("some")) || name.equals(std::string_view("every"))) {
            // The callable's return/parameter types are not modelled; the call
            // itself is a known container operation, so it is not an edge.
            *outType = null
            return true
        }
        // JS array surface on a Chemical array/vector (the body is JS, so
        // `props.tabs.indexOf(...)` / `.includes(...)` are valid JS calls).
        if(bc_is_js_array_member(name)) {
            *outType = null
            return true
        }
        return false

        }
    }

// The declaration name of a linked struct type (`string`, `Element`, ...), or
// an empty view when the type is not a linked struct.
func bc_struct_name(type : *mut BaseType) : std::string_view {
        unsafe {
        const container = bc_struct_of_type(bc_strip_wrappers(type))
        if(container == null) return std::string_view()
        return container.getName()

        }
}

// Browser DOM members the JS body may use on an `Element` that the Chemical
// `dom` slice does not model as methods (live collections, layout/visibility,
// mutation/query helpers). They are real DOM API, not arbitrary pass-through:
// the name still has to be on this small list, so a typo remains WEB-BODY-002.
func bc_is_js_dom_member(name : &std::string_view) : bool {
        unsafe {
        if(name.equals(std::string_view("children"))) return true
        if(name.equals(std::string_view("removeChild"))) return true
        if(name.equals(std::string_view("contains"))) return true
        if(name.equals(std::string_view("scrollIntoView"))) return true
        if(name.equals(std::string_view("disabled"))) return true
        return false
        }
}

// `Element.children` is a live collection the checker does not model; locals
// assigned from it behave as runtime values (like `props.children`).
func bc_is_js_dom_dynamic_member(name : &std::string_view) : bool {
        unsafe {
        return name.equals(std::string_view("children"))
        }
}

func bc_is_element_type(type : *mut BaseType) : bool {
        unsafe {
        const name = bc_struct_name(type)
        return name.equals(std::string_view("Element"))
        }
}

func bc_is_string_like(type : *mut BaseType) : bool {
        unsafe {
        const name = bc_struct_name(type)
        if(name.size() == 0) return false
        if(name.equals(std::string_view("string"))) return true
        if(name.equals(std::string_view("string_view"))) return true
        if(name.equals(std::string_view("str"))) return true
        return false

        }
}

// JS string members that return a string (`toLowerCase`, `slice`, ...).
func bc_is_js_string_same_member(name : &std::string_view) : bool {
        unsafe {
        if(name.equals(std::string_view("toLowerCase"))) return true
        if(name.equals(std::string_view("toUpperCase"))) return true
        if(name.equals(std::string_view("trim"))) return true
        if(name.equals(std::string_view("trimStart"))) return true
        if(name.equals(std::string_view("trimEnd"))) return true
        if(name.equals(std::string_view("slice"))) return true
        if(name.equals(std::string_view("substring"))) return true
        if(name.equals(std::string_view("substr"))) return true
        if(name.equals(std::string_view("replace"))) return true
        if(name.equals(std::string_view("replaceAll"))) return true
        if(name.equals(std::string_view("concat"))) return true
        if(name.equals(std::string_view("padStart"))) return true
        if(name.equals(std::string_view("padEnd"))) return true
        if(name.equals(std::string_view("repeat"))) return true
        if(name.equals(std::string_view("normalize"))) return true
        if(name.equals(std::string_view("charAt"))) return true
        if(name.equals(std::string_view("at"))) return true
        return false

        }
}

// JS string members whose result the checker does not model (number/bool).
// The member itself is resolved, which is what retires the edge.
func bc_is_js_string_scalar_member(name : &std::string_view) : bool {
        unsafe {
        if(name.equals(std::string_view("length"))) return true
        if(name.equals(std::string_view("indexOf"))) return true
        if(name.equals(std::string_view("lastIndexOf"))) return true
        if(name.equals(std::string_view("search"))) return true
        if(name.equals(std::string_view("charCodeAt"))) return true
        if(name.equals(std::string_view("localeCompare"))) return true
        if(name.equals(std::string_view("includes"))) return true
        if(name.equals(std::string_view("startsWith"))) return true
        if(name.equals(std::string_view("endsWith"))) return true
        if(name.equals(std::string_view("match"))) return true
        if(name.equals(std::string_view("test"))) return true
        return false

        }
}

// JS built-in members on a value the body sees as a JavaScript value even
// though its Chemical type is a linked struct (strict-005 follow-up e). A
// Chemical `string` field is a JS string in the body, so `props.title` must
// answer `toLowerCase`, `length`, `split`, ... instead of counting an edge.
// String-returning members return the base itself so a chain continues; a
// member with no modelled result (a number/bool) returns a null type, which is
// a resolved member and never an error.
func bc_js_string_member(base : *mut BaseType, name : &std::string_view,
                         outType : *mut *mut BaseType) : bool {
        unsafe {
        if(!bc_is_string_like(base)) return false
        const same = base
        if(bc_is_js_string_same_member(name)) {
            *outType = same
            return true
        }
        if(bc_is_js_string_scalar_member(name)) {
            *outType = null
            return true
        }
        return false

        }
}

// Globals a component body may call that are provided by the JS runtime rather
// than by an indexed gas provider (`$__uni_*`, React-style helpers, browser
// timer/encoding functions). They are known callables, so a call is not an
// untyped edge; their arity/types are WEB-BODY-003 (v1.1), not 005.
func bc_is_js_builtin_call(name : &std::string_view) : bool {
        unsafe {
        if(name.equals(std::string_view("setTimeout"))) return true
        if(name.equals(std::string_view("clearTimeout"))) return true
        if(name.equals(std::string_view("setInterval"))) return true
        if(name.equals(std::string_view("clearInterval"))) return true
        if(name.equals(std::string_view("requestAnimationFrame"))) return true
        if(name.equals(std::string_view("cancelAnimationFrame"))) return true
        if(name.equals(std::string_view("queueMicrotask"))) return true
        if(name.equals(std::string_view("structuredClone"))) return true
        if(name.equals(std::string_view("parseInt"))) return true
        if(name.equals(std::string_view("parseFloat"))) return true
        if(name.equals(std::string_view("isNaN"))) return true
        if(name.equals(std::string_view("encodeURIComponent"))) return true
        if(name.equals(std::string_view("decodeURIComponent"))) return true
        if(name.equals(std::string_view("createPortal"))) return true
        if(name.equals(std::string_view("useId"))) return true
        // ECMAScript globals/constructors a body may use directly (`new Date()`,
        // `new Map()`, `Promise.all`, ...). They are part of the JS language, not
        // of a provider, so a call to one is not an untyped edge.
        if(name.equals(std::string_view("Date"))) return true
        if(name.equals(std::string_view("Error"))) return true
        if(name.equals(std::string_view("TypeError"))) return true
        if(name.equals(std::string_view("RangeError"))) return true
        if(name.equals(std::string_view("Promise"))) return true
        if(name.equals(std::string_view("RegExp"))) return true
        if(name.equals(std::string_view("Map"))) return true
        if(name.equals(std::string_view("Set"))) return true
        if(name.equals(std::string_view("WeakMap"))) return true
        if(name.equals(std::string_view("WeakSet"))) return true
        if(name.equals(std::string_view("Object"))) return true
        if(name.equals(std::string_view("Array"))) return true
        if(name.equals(std::string_view("String"))) return true
        if(name.equals(std::string_view("Number"))) return true
        if(name.equals(std::string_view("Boolean"))) return true
        if(name.equals(std::string_view("JSON"))) return true
        if(name.equals(std::string_view("Math"))) return true
        if(name.equals(std::string_view("Symbol"))) return true
        if(name.equals(std::string_view("Intl"))) return true
        if(name.equals(std::string_view("URL"))) return true
        if(name.equals(std::string_view("URLSearchParams"))) return true
        if(name.equals(std::string_view("AbortController"))) return true
        if(name.equals(std::string_view("FormData"))) return true
        if(name.equals(std::string_view("Blob"))) return true
        if(name.equals(std::string_view("File"))) return true
        if(name.equals(std::string_view("FileReader"))) return true
        if(name.equals(std::string_view("Image"))) return true
        if(name.equals(std::string_view("MutationObserver"))) return true
        if(name.equals(std::string_view("ResizeObserver"))) return true
        if(name.equals(std::string_view("IntersectionObserver"))) return true
        if(name.equals(std::string_view("customElements"))) return true
        return false

        }
}

// Resolve `name` on a known base type. Returns true when the member exists
// (its type may still be null, e.g. `length`). When the base is a linked struct
// and the member is missing, `outContainer` is set so the caller can report
// WEB-BODY-002. `outContainer` is never set for a container.
func bc_member_type(base : *mut BaseType, name : &std::string_view,
                    outType : *mut *mut BaseType, outContainer : *mut *mut StructDefinition) : bool {
        unsafe {
        *outType = null
        *outContainer = null
        const t = bc_strip_wrappers(base)
        if(t == null) return false
        if(bc_is_container(t)) {
            return bc_container_member(t, name, outType)
        }
        if(bc_js_string_member(t, name, outType)) return true
        const container = bc_struct_of_type(t)
        if(container == null) return false
        *outContainer = container
        if(bc_find_member(container, name, outType)) return true
        if(bc_is_element_type(t) && bc_is_js_dom_member(name)) {
            *outType = null
            return true
        }
        return false

        }
    }

// The type of a JS expression, when it is statically known to the checker.
// Only identifier roots (ambient providers / `props` fields), member chains and
// calls/indexes into them are modelled. Everything else is null: the caller
// counts that edge and never reports a member error.
func bc_expr_type(ctx : &mut BcCtx, node : *mut JsNode) : *mut BaseType {
        unsafe {
        if(node == null) return null
        switch(node.kind) {
            JsNodeKind.Identifier => {
                const id = node as *mut JsIdentifier
                const localType = bc_local_type(ctx, &id.value)
                if(localType != null) { return localType }
                const entry = universal_index_lookup(&id.value)
                if(entry != null) { return entry.type }
                return null
            }
            JsNodeKind.MemberAccess => {
                const m = node as *mut JsMemberAccess
                if(m.object != null && m.object.kind == JsNodeKind.Identifier && (m.object as *mut JsIdentifier).value.equals(&ctx.propsName)) {
                    if(ctx.propsStruct == null) return null
                    var fieldType : *mut BaseType = null
                    if(bc_find_field(ctx.propsStruct, &m.property, &raw mut fieldType)) {
                        return fieldType
                    }
                    return null
                }
                if(m.object.kind == JsNodeKind.Identifier) {
                    const objId = m.object as *mut JsIdentifier
                    const refLocal = bc_local_find(ctx, &objId.value)
                    if(refLocal != null) {
                        if(refLocal.is_ref && m.property.equals(std::string_view("current"))) {
                            return refLocal.type
                        }
                    }
                }
                const base = bc_expr_type(ctx, m.object)
                if(base == null) return null
                var memberType : *mut BaseType = null
                var container : *mut StructDefinition = null
                if(bc_member_type(base, &m.property, &raw mut memberType, &raw mut container)) {
                    return memberType
                }
                return null
            }
            JsNodeKind.FunctionCall => {
                const c = node as *mut JsFunctionCall
                return bc_expr_type(ctx, c.callee)
            }
            JsNodeKind.IndexAccess => {
                const s = node as *mut JsIndexAccess
                const base = bc_expr_type(ctx, s.object)
                if(base == null) return null
                return bc_container_element(base)
            }
            JsNodeKind.Paren => {
                return bc_expr_type(ctx, (node as *mut JsParen).expression)
            }
            default => { }
        }
        return null

        }
    }

// Whether a JS expression denotes a runtime-dynamic value (a framework/global
// object, `props.children`, a context/memo factory result, or an unmodelled DOM
// collection). Dynamic values resolve their members without counting an edge
// and propagate through aliases, indexing, calls, parens and branch/logical
// expressions (`const ctx = ref.current || baseCtx`).
func bc_expr_is_dynamic(ctx : &mut BcCtx, node : *mut JsNode) : bool {
        unsafe {
        if(node == null) return false
        switch(node.kind) {
            JsNodeKind.Identifier => {
                const id = node as *mut JsIdentifier
                const local = bc_local_find(ctx, &id.value)
                if(local != null && local.is_dynamic) return true
                return false
            }
            JsNodeKind.MemberAccess => {
                const m = node as *mut JsMemberAccess
                if(m.object != null && m.object.kind == JsNodeKind.Identifier) {
                    const obj = m.object as *mut JsIdentifier
                    if(obj.value.equals(&ctx.propsName) && m.property.equals(std::string_view("children"))) {
                        return true
                    }
                    if(obj.value.equals(std::string_view("window")) || obj.value.equals(std::string_view("globalThis"))) {
                        if(bc_is_framework_member(&m.property)) return true
                    }
                }
                if(bc_expr_is_dynamic(ctx, m.object)) return true
                if(bc_is_js_dom_dynamic_member(&m.property)) {
                    const base = bc_expr_type(ctx, m.object)
                    if(base != null && bc_is_element_type(base)) return true
                }
                return false
            }
            JsNodeKind.FunctionCall => {
                const c = node as *mut JsFunctionCall
                if(c.callee != null && c.callee.kind == JsNodeKind.Identifier) {
                    const calleeName = (c.callee as *mut JsIdentifier).value
                    if(bc_is_dynamic_factory(&calleeName)) return true
                }
                return bc_expr_is_dynamic(ctx, c.callee)
            }
            JsNodeKind.IndexAccess => {
                return bc_expr_is_dynamic(ctx, (node as *mut JsIndexAccess).object)
            }
            JsNodeKind.Paren => {
                return bc_expr_is_dynamic(ctx, (node as *mut JsParen).expression)
            }
            JsNodeKind.BinaryOp => {
                const s = node as *mut JsBinaryOp
                return bc_expr_is_dynamic(ctx, s.left) || bc_expr_is_dynamic(ctx, s.right)
            }
            JsNodeKind.Ternary => {
                const t = node as *mut JsTernary
                return bc_expr_is_dynamic(ctx, t.condition) || bc_expr_is_dynamic(ctx, t.consequent) || bc_expr_is_dynamic(ctx, t.alternate)
            }
            JsNodeKind.UnaryOp => {
                return bc_expr_is_dynamic(ctx, (node as *mut JsUnaryOp).operand)
            }
            JsNodeKind.Spread => {
                return bc_expr_is_dynamic(ctx, (node as *mut JsSpread).argument)
            }
            default => { }
        }
        return false
        }
}

// Whether an expression is rooted at an indexed ambient provider. WEB-BODY-002
// is about the browser surface, so a deep chain is only an error when its root
// is one of those providers (`document.body.classList`). A chain through a
// props field or another linked type is counted instead: those types are
// Chemical values, and a JS body legitimately spells JavaScript string/array
// methods on them that the Chemical surface does not model.
func bc_rooted_in_ambient(ctx : &mut BcCtx, node : *mut JsNode) : bool {
        unsafe {
        if(node == null) return false
        switch(node.kind) {
            JsNodeKind.Identifier => {
                const id = node as *mut JsIdentifier
                return universal_index_lookup(&id.value) != null
            }
            JsNodeKind.MemberAccess => {
                return bc_rooted_in_ambient(ctx, (node as *mut JsMemberAccess).object)
            }
            JsNodeKind.FunctionCall => {
                return bc_rooted_in_ambient(ctx, (node as *mut JsFunctionCall).callee)
            }
            JsNodeKind.IndexAccess => {
                return bc_rooted_in_ambient(ctx, (node as *mut JsIndexAccess).object)
            }
            JsNodeKind.Paren => {
                return bc_rooted_in_ambient(ctx, (node as *mut JsParen).expression)
            }
            default => { }
        }
        return false

        }
    }

// One edit (substitution, insertion, deletion or adjacent transposition) —
// enough for `titel` -> `title` and the common typo class.
func bc_one_deleted(longer : &std::string_view, shorter : &std::string_view) : bool {
        unsafe {
        if(longer.size() != shorter.size() + 1) return false
        var i : uint = 0
        var j : uint = 0
        var skipped : bool = false
        while(i < longer.size() && j < shorter.size()) {
            if(longer.at(i) == shorter.at(j)) {
                i = i + 1
                j = j + 1
                continue
            }
            if(skipped) return false
            skipped = true
            i = i + 1
        }
        return true

        }
}

func bc_is_near_name(a : &std::string_view, b : &std::string_view) : bool {
        unsafe {
        if(a.equals(b)) return true
        if(a.size() == b.size()) {
            var first : int = -1
            var second : int = -1
            var diffs : uint = 0
            for(var i : uint = 0; i < a.size(); i++) {
                if(a.at(i) != b.at(i)) {
                    if(diffs == 0) { first = i as int }
                    else if(diffs == 1) { second = i as int }
                    diffs = diffs + 1
                }
            }
            if(diffs == 1) return true
            if(diffs == 2 && second == first + 1) {
                const fi = first as uint
                const si = second as uint
                if(a.at(fi) == b.at(si) && a.at(si) == b.at(fi)) return true
            }
            return false
        }
        if(a.size() + 1 == b.size()) return bc_one_deleted(b, a)
        if(b.size() + 1 == a.size()) return bc_one_deleted(a, b)
        return false

        }
}

func bc_suggest_member(container : *mut StructDefinition, name : &std::string_view) : std::string_view {
        unsafe {
        if(container == null) return std::string_view()
        const members = container.getMembers()
        if(members != null) {
            for(var i : uint = 0; i < members.size(); i++) {
                const member = members.get(i)
                if(member == null || !bc_is_exposed(member as *mut ASTNode)) continue
                const candidate = member.getName()
                if(bc_is_near_name(name, &candidate)) return candidate
            }
        }
        const functions = container.getFunctions()
        if(functions != null) {
            for(var i : uint = 0; i < functions.size(); i++) {
                const node = functions.get(i)
                if(node == null || node.getKind() != ASTNodeKind.FunctionDecl) continue
                if(!bc_is_exposed(node)) continue
                const fn = node as *mut FunctionDeclaration
                const attrs = fn.getAttributes()
                if(attrs.is_generated) continue
                const candidate = fn.getName()
                if(candidate.equals(std::string_view("init")) || candidate.equals(std::string_view("drop"))) continue
                if(bc_is_near_name(name, &candidate)) return candidate
            }
        }
        return std::string_view()

        }
}

func bc_append_members(msg : &mut std::string, container : *mut StructDefinition, limit : uint) {
        unsafe {
        if(container == null) return
        var shown : uint = 0
        const members = container.getMembers()
        if(members != null) {
            for(var i : uint = 0; i < members.size() && shown < limit; i++) {
                const member = members.get(i)
                if(member == null || !bc_is_exposed(member as *mut ASTNode)) continue
                if(shown > 0) { msg.append_view(", ") }
                const memberName = member.getName()
                msg.append_view(&memberName)
                shown = shown + 1
            }
        }
        const functions = container.getFunctions()
        if(functions != null) {
            for(var i : uint = 0; i < functions.size() && shown < limit; i++) {
                const node = functions.get(i)
                if(node == null || node.getKind() != ASTNodeKind.FunctionDecl) continue
                if(!bc_is_exposed(node)) continue
                const fn = node as *mut FunctionDeclaration
                const attrs = fn.getAttributes()
                if(attrs.is_generated) continue
                const fnName = fn.getName()
                if(fnName.equals(std::string_view("init")) || fnName.equals(std::string_view("drop"))) continue
                if(shown > 0) { msg.append_view(", ") }
                msg.append_view(&fnName)
                shown = shown + 1
            }
        }

        }
}

// ── diagnostics ────────────────────────────────────────────────────────────

func bc_report_missing(compName : &std::string_view, name : &std::string_view,
                       diag : *mut ASTDiagnoser, loc : ubigint) {
        unsafe {
        var msg = std::string("WEB-BODY-008: component '")
        msg.append_view(compName)
        msg.append_view("' uses '")
        msg.append_view(name)
        msg.append_view("', but no indexed module provides it; import a provider (e.g. dom)")
        diag.error(msg.to_view(), loc)

        }
}

func bc_report_conflict(compName : &std::string_view, name : &std::string_view,
                        conflict : *mut AmbientConflict, diag : *mut ASTDiagnoser, loc : ubigint) {
        unsafe {
        var msg = std::string("component '")
        msg.append_view(compName)
        msg.append_view("' resolves '")
        msg.append_view(name)
        msg.append_view("', but multiple indexed modules provide it: '")
        const first = conflict.first_provider.to_view()
        const second = conflict.second_provider.to_view()
        msg.append_view(&first)
        msg.append_view("' and '")
        msg.append_view(&second)
        msg.append_view("'; import only one provider or rename the declaration")
        diag.error(msg.to_view(), loc)

        }
}

func bc_report_unknown_prop(ctx : &mut BcCtx, prop : &std::string_view) {
        unsafe {
        if(bc_ptr_list_has(ctx.reportedProps, prop)) return
        bc_ptr_list_push(ctx.reportedProps, prop)

        var msg = std::string("WEB-BODY-001: component '")
        msg.append_view(&ctx.comp)
        msg.append_view("' reads '")
        msg.append_view(&ctx.propsName)
        msg.append_view(".")
        msg.append_view(prop)
        msg.append_view("', but '")
        msg.append_view(prop)
        msg.append_view("' is not a declared prop")
        if(ctx.propsStruct != null) {
            const members = ctx.propsStruct.getMembers()
            if(members != null && members.size() > 0) {
                msg.append_view("; declared props: ")
                var shown : uint = 0
                for(var i : uint = 0; i < members.size(); i++) {
                    const member = members.get(i)
                    if(member == null || !bc_is_exposed(member as *mut ASTNode)) continue
                    if(shown > 0) { msg.append_view(", ") }
                    const memberName = member.getName()
                    msg.append_view(&memberName)
                    shown = shown + 1
                }
            } else {
                msg.append_view("; declared props: (none)")
            }
        } else {
            msg.append_view("; the component has no typed props struct")
        }
        ctx.diag.error(msg.to_view(), ctx.loc)

        }
}

func bc_report_unknown_member(ctx : &mut BcCtx, rootName : &std::string_view,
                              memberName : &std::string_view, container : *mut StructDefinition) {
        unsafe {
        var key = std::string()
        key.append_view(rootName)
        key.append_view(".")
        key.append_view(memberName)
        if(bc_key_seen(ctx.reportedMembers, &key)) return
        ctx.reportedMembers.push(key)

        var msg = std::string("WEB-BODY-002: component '")
        msg.append_view(&ctx.comp)
        msg.append_view("' reads '")
        msg.append_view(rootName)
        msg.append_view(".")
        msg.append_view(memberName)
        msg.append_view("', but '")
        if(container != null) {
            const typeName = container.getName()
            msg.append_view(&typeName)
        } else {
            msg.append_view(rootName)
        }
        msg.append_view("' has no member '")
        msg.append_view(memberName)
        msg.append_view("'")

        const suggestion = bc_suggest_member(container, memberName)
        if(suggestion.size() > 0) {
            msg.append_view("; did you mean '")
            msg.append_view(&suggestion)
            msg.append_view("'?")
        } else {
            msg.append_view("; declared members: ")
            bc_append_members(&mut msg, container, 8)
        }
        ctx.diag.error(msg.to_view(), ctx.loc)

        }
}

func bc_report_chemical_call(ctx : &mut BcCtx, name : &std::string_view) {
        unsafe {
        if(bc_ptr_list_has(ctx.reportedCalls, name)) return
        bc_ptr_list_push(ctx.reportedCalls, name)

        var msg = std::string("WEB-BODY-009: component '")
        msg.append_view(&ctx.comp)
        msg.append_view("' calls Chemical function '")
        msg.append_view(name)
        msg.append_view("' from a #universal body; a component body runs as client JS and cannot call Chemical-side functions directly")
        ctx.diag.error(msg.to_view(), ctx.loc)

        }
}

// Whether a bare callee name resolves to a top-level Chemical function (or
// generic function declaration) in the module's symbol table. Host names, JS
// built-ins, hooks, locals and JSX component calls are filtered out before this
// is consulted, and names that do not resolve stay counted WEB-BODY-005 edges.
func bc_resolves_chemical_callable(resolver : *mut SymbolResolver, name : &std::string_view) : bool {
        unsafe {
        if(resolver == null) return false
        const node = resolver.resolve(name)
        if(node == null) return false
        const kind = node.getKind()
        return kind == ASTNodeKind.FunctionDecl || kind == ASTNodeKind.GenericFuncDecl

        }
}

func bc_report_hook(ctx : &mut BcCtx, hook : &std::string_view) {
        unsafe {
        if(bc_ptr_list_has(ctx.reportedHooks, hook)) return
        bc_ptr_list_push(ctx.reportedHooks, hook)

        var msg = std::string("WEB-BODY-006: component '")
        msg.append_view(&ctx.comp)
        msg.append_view("' calls hook '")
        msg.append_view(hook)
        msg.append_view("' conditionally or inside a handler/effect lambda; hooks must run unconditionally at the top level of the component")
        ctx.diag.error(msg.to_view(), ctx.loc)

        }
}

// ── local collection (shadowing + the Phase 2 host-name pass) ──────────────

func bc_collect_pattern(node : *mut JsNode, locals : &mut std::vector<std::string_view>) {
        unsafe {
        if(node == null) return
        if(node.kind == JsNodeKind.Identifier) {
            bc_list_push(locals, &(node as *mut JsIdentifier).value)
        } else if(node.kind == JsNodeKind.ArrayDestructuring || node.kind == JsNodeKind.ArrayLiteral) {
            const arr = node as *mut JsArrayLiteral
            for(var i : uint = 0; i < arr.elements.size(); i++) {
                bc_collect_pattern(arr.elements.at(i), locals)
            }
        }

        }
}

// Collects names in local position (var/function/parameter/catch bindings) so a
// host spelling or `props` shadowed by a local is never reported, and collects
// host-name uses so a single pass can report them afterwards.
func bc_collect(node : *mut JsNode, locals : &mut std::vector<std::string_view>,
                used : &mut std::vector<std::string_view>) {
        unsafe {
        if(node == null) return
        switch(node.kind) {
            JsNodeKind.Identifier => {
                const id = node as *mut JsIdentifier
                if(bc_is_host_name(&id.value)) {
                    bc_list_push(used, &id.value)
                }
            }
            JsNodeKind.MemberAccess => {
                const m = node as *mut JsMemberAccess
                bc_collect(m.object, locals, used)
            }
            JsNodeKind.FunctionCall => {
                const c = node as *mut JsFunctionCall
                bc_collect(c.callee, locals, used)
                for(var i : uint = 0; i < c.args.size(); i++) {
                    bc_collect(c.args.at(i), locals, used)
                }
            }
            JsNodeKind.ExpressionStatement => { bc_collect((node as *mut JsExpressionStatement).expression, locals, used) }
            JsNodeKind.Block => {
                const b = node as *mut JsBlock
                for(var i : uint = 0; i < b.statements.size(); i++) {
                    bc_collect(b.statements.at(i), locals, used)
                }
            }
            JsNodeKind.If => {
                const s = node as *mut JsIf
                bc_collect(s.condition, locals, used)
                bc_collect(s.thenBlock, locals, used)
                bc_collect(s.elseBlock, locals, used)
            }
            JsNodeKind.Return => { bc_collect((node as *mut JsReturn).value, locals, used) }
            JsNodeKind.VarDecl => {
                const v = node as *mut JsVarDecl
                if(v.name.size() > 0) {
                    bc_list_push(locals, &v.name)
                }
                bc_collect_pattern(v.pattern, locals)
                bc_collect(v.value, locals, used)
                bc_collect(v.next as *mut JsNode, locals, used)
            }
            // Lambdas are handler/effect position for hydration, but they are
            // still component body source: a browser global used in an event
            // handler must resolve to a provider too.
            JsNodeKind.ArrowFunction => {
                const f = node as *mut JsArrowFunction
                for(var i : uint = 0; i < f.params.size(); i++) {
                    bc_list_push(locals, &f.params.at(i).name)
                }
                bc_collect(f.body, locals, used)
            }
            JsNodeKind.FunctionDecl => {
                const f = node as *mut JsFunctionDecl
                bc_list_push(locals, &f.name)
                for(var i : uint = 0; i < f.params.size(); i++) {
                    bc_list_push(locals, &f.params.at(i).name)
                }
                bc_collect(f.body, locals, used)
            }
            JsNodeKind.ClassDecl => {
                const c = node as *mut JsClassDecl
                bc_list_push(locals, &c.name)
                for(var i : uint = 0; i < c.methods.size(); i++) {
                    const m = c.methods.get_ptr(i)
                    for(var j : uint = 0; j < m.params.size(); j++) {
                        bc_list_push(locals, &m.params.at(j).name)
                    }
                    bc_collect(m.body, locals, used)
                }
            }
            JsNodeKind.BinaryOp => {
                const s = node as *mut JsBinaryOp
                bc_collect(s.left, locals, used)
                bc_collect(s.right, locals, used)
            }
            JsNodeKind.Ternary => {
                const s = node as *mut JsTernary
                bc_collect(s.condition, locals, used)
                bc_collect(s.consequent, locals, used)
                bc_collect(s.alternate, locals, used)
            }
            JsNodeKind.UnaryOp => { bc_collect((node as *mut JsUnaryOp).operand, locals, used) }
            JsNodeKind.Paren => { bc_collect((node as *mut JsParen).expression, locals, used) }
            JsNodeKind.Spread => { bc_collect((node as *mut JsSpread).argument, locals, used) }
            JsNodeKind.ArrayLiteral => {
                const a = node as *mut JsArrayLiteral
                for(var i : uint = 0; i < a.elements.size(); i++) {
                    bc_collect(a.elements.at(i), locals, used)
                }
            }
            JsNodeKind.ArrayDestructuring => {
                bc_collect_pattern(node, locals)
            }
            JsNodeKind.ObjectLiteral => {
                const o = node as *mut JsObjectLiteral
                for(var i : uint = 0; i < o.properties.size(); i++) {
                    bc_collect(o.properties.at(i).value, locals, used)
                }
            }
            JsNodeKind.IndexAccess => {
                const s = node as *mut JsIndexAccess
                bc_collect(s.object, locals, used)
                bc_collect(s.index, locals, used)
            }
            JsNodeKind.JSXElement => {
                const el = node as *mut JsJSXElement
                for(var i : uint = 0; i < el.opening.attributes.size(); i++) {
                    bc_collect(el.opening.attributes.at(i), locals, used)
                }
                for(var i : uint = 0; i < el.children.size(); i++) {
                    bc_collect(el.children.at(i), locals, used)
                }
            }
            JsNodeKind.JSXExpressionContainer => { bc_collect((node as *mut JsJSXExpressionContainer).expression, locals, used) }
            JsNodeKind.JSXAttribute => { bc_collect((node as *mut JsJSXAttribute).value, locals, used) }
            JsNodeKind.JSXSpreadAttribute => { bc_collect((node as *mut JsJSXSpreadAttribute).argument, locals, used) }
            JsNodeKind.JSXFragment => {
                const f = node as *mut JsJSXFragment
                for(var i : uint = 0; i < f.children.size(); i++) {
                    bc_collect(f.children.at(i), locals, used)
                }
            }
            JsNodeKind.For => {
                const s = node as *mut JsFor
                bc_collect(s.init, locals, used)
                bc_collect(s.condition, locals, used)
                bc_collect(s.update, locals, used)
                bc_collect(s.body, locals, used)
            }
            JsNodeKind.ForIn => {
                const s = node as *mut JsForIn
                bc_collect(s.left, locals, used)
                bc_collect(s.right, locals, used)
                bc_collect(s.body, locals, used)
            }
            JsNodeKind.ForOf => {
                const s = node as *mut JsForOf
                bc_collect(s.left, locals, used)
                bc_collect(s.right, locals, used)
                bc_collect(s.body, locals, used)
            }
            JsNodeKind.While => {
                const s = node as *mut JsWhile
                bc_collect(s.condition, locals, used)
                bc_collect(s.body, locals, used)
            }
            JsNodeKind.DoWhile => {
                const s = node as *mut JsDoWhile
                bc_collect(s.body, locals, used)
                bc_collect(s.condition, locals, used)
            }
            JsNodeKind.Switch => {
                const s = node as *mut JsSwitch
                bc_collect(s.discriminant, locals, used)
                for(var i : uint = 0; i < s.cases.size(); i++) {
                    const c = s.cases.get_ptr(i)
                    bc_collect(c.test, locals, used)
                    for(var j : uint = 0; j < c.body.size(); j++) {
                        bc_collect(c.body.at(j), locals, used)
                    }
                }
            }
            JsNodeKind.TryCatch => {
                const s = node as *mut JsTryCatch
                bc_list_push(locals, &s.catchParam)
                bc_collect(s.tryBlock, locals, used)
                bc_collect(s.catchBlock, locals, used)
                bc_collect(s.finallyBlock, locals, used)
            }
            JsNodeKind.Throw => { bc_collect((node as *mut JsThrow).argument, locals, used) }
            JsNodeKind.Yield => { bc_collect((node as *mut JsYield).argument, locals, used) }
            JsNodeKind.Export => { bc_collect((node as *mut JsExport).declaration, locals, used) }
            default => { }
        }

        }
}

// ── local typing (strict-005 follow-ups b/c/d) ─────────────────────────────
//
// A local's type is inferred from its initializer with the same resolver the
// member checks use; a JSX `on*` handler's first parameter is the event, and a
// local passed to `ref={x}` holds the attached element. Anything `bc_expr_type`
// cannot resolve stays an untyped local and still counts a 005 edge, so this
// pass can only remove edges, never a check.

func bc_jsx_expr_value(node : *mut JsNode) : *mut JsNode {
        unsafe {
        if(node == null) return null
        if(node.kind == JsNodeKind.JSXExpressionContainer) {
            return (node as *mut JsJSXExpressionContainer).expression
        }
        return node

        }
}

// The job's provider type `name` (`Event`, `Element`, ...), built on demand from
// the declaration the index remembered. Null when the job's provider does not
// declare it.
func bc_ambient_type(ctx : &mut BcCtx, name : &std::string_view) : *mut BaseType {
        unsafe {
        if(ctx.builder == null) return null
        const def = universal_index_type_lookup(name)
        if(def == null) return null
        const linked = ctx.builder.make_linked_type(name, def as *mut ASTNode, ctx.loc)
        return linked as *mut BaseType

        }
}

// The arrow/function node a handler expression denotes: the node itself for an
// inline function, or the declaration a local callable was bound to.
func bc_callable_node(ctx : &mut BcCtx, node : *mut JsNode) : *mut JsNode {
        unsafe {
        if(node == null) return null
        if(node.kind == JsNodeKind.ArrowFunction || node.kind == JsNodeKind.FunctionDecl) {
            return node
        }
        if(node.kind == JsNodeKind.Identifier) {
            const local = bc_local_find(ctx, &(node as *mut JsIdentifier).value)
            if(local == null) return null
            return local.fn_node
        }
        return null

        }
}

// `ref={x}` makes `x` hold the attached element; `on*={handler}` makes the
// handler's first parameter the element's event.
func bc_seed_attribute(ctx : &mut BcCtx, node : *mut JsNode) {
        unsafe {
        if(node == null || node.kind != JsNodeKind.JSXAttribute) return
        const attr = node as *mut JsJSXAttribute
        const expr = bc_jsx_expr_value(attr.value)
        if(expr == null) return
        if(attr.name.equals(std::string_view("ref"))) {
            if(expr.kind != JsNodeKind.Identifier) return
            const id = expr as *mut JsIdentifier
            const elementType = bc_ambient_type(ctx, std::string_view("Element"))
            const local = bc_local_find(ctx, &id.value)
            if(local != null) {
                local.is_ref = true
                if(elementType != null) { local.type = elementType }
            } else if(elementType != null) {
                bc_local_bind(ctx, &id.value, elementType, true)
            }
            return
        }
        if(!attr.name.starts_with(std::string_view("on"))) return
        const eventType = bc_ambient_type(ctx, std::string_view("Event"))
        if(eventType == null) return
        bc_seed_event_handler(ctx, expr, eventType)

        }
}

// The handler may be inline (`onKeyDown={(e) => ...}`), a declared local
// passed by name (`onKeyDown={handleKeyDown}`), or selected by a conditional /
// logical expression (`onKeyDown={props.onClick ? handleKeyDown : null}`).
func bc_seed_event_handler(ctx : &mut BcCtx, expr : *mut JsNode, eventType : *mut BaseType) {
        unsafe {
        if(expr == null) return
        if(expr.kind == JsNodeKind.Paren) {
            bc_seed_event_handler(ctx, (expr as *mut JsParen).expression, eventType)
            return
        }
        if(expr.kind == JsNodeKind.Ternary) {
            const t = expr as *mut JsTernary
            bc_seed_event_handler(ctx, t.consequent, eventType)
            bc_seed_event_handler(ctx, t.alternate, eventType)
            return
        }
        if(expr.kind == JsNodeKind.BinaryOp) {
            const b = expr as *mut JsBinaryOp
            bc_seed_event_handler(ctx, b.left, eventType)
            bc_seed_event_handler(ctx, b.right, eventType)
            return
        }
        const handler = bc_callable_node(ctx, expr)
        if(handler == null) return
        if(handler.kind == JsNodeKind.ArrowFunction) {
            const fn = handler as *mut JsArrowFunction
            if(fn.params.size() > 0) {
                bc_local_bind(ctx, &fn.params.at(0).name, eventType, false)
            }
        } else if(handler.kind == JsNodeKind.FunctionDecl) {
            const fn = handler as *mut JsFunctionDecl
            if(fn.params.size() > 0) {
                bc_local_bind(ctx, &fn.params.at(0).name, eventType, false)
            }
        }

        }
}

// The declared function `name` of a struct: used to read a callee's parameter
// types (a `(e : &Event) => void` callback parameter, for example).
func bc_find_function(container : *mut StructDefinition, name : &std::string_view) : *mut FunctionDeclaration {
        unsafe {
        if(container == null) return null
        const functions = container.getFunctions()
        if(functions == null) return null
        for(var i : uint = 0; i < functions.size(); i++) {
            const node = functions.get(i)
            if(node == null || node.getKind() != ASTNodeKind.FunctionDecl) continue
            if(!bc_is_exposed(node)) continue
            const fn = node as *mut FunctionDeclaration
            if(fn.getAttributes().is_generated) continue
            if(fn.getName().equals(name)) { return fn }
        }
        return null

        }
}

// Binds a callback argument's parameters from the callee's declared parameter
// type: `document.addEventListener("keydown", handler)` declares
// `(e : &Event) => void`, so `handler`'s `e` is the event. This is what types
// the named handlers (`var handler = (e) => ...`) the corpus passes around.
func bc_seed_callback_params(ctx : &mut BcCtx, call : *mut JsFunctionCall) {
        unsafe {
        if(call.callee == null || call.callee.kind != JsNodeKind.MemberAccess) return
        const m = call.callee as *mut JsMemberAccess
        const base = bc_expr_type(ctx, m.object)
        if(base == null) return
        const container = bc_struct_of_type(bc_strip_wrappers(base))
        if(container == null) return
        const fn = bc_find_function(container, &m.property)
        if(fn == null) return
        const params = fn.get_params()
        if(params == null) return
        const count = params.size()
        // Method declarations include the implicit receiver (`&self`) as their
        // first parameter; call arguments do not pass it explicitly. Skip any
        // leading receiver so `addEventListener("keydown", handler)` lines up
        // `handler` with the declared callback parameter.
        var offset : uint = 0
        while(offset < count) {
            const pn = params.get(offset).getName()
            if(!pn.equals(std::string_view("self")) && !pn.equals(std::string_view("&self"))) break
            offset = offset + 1
        }
        for(var i : uint = 0; i < call.args.size(); i++) {
            const pi = i + offset
            if(pi >= count) break
            const paramType = params.get(pi).getType()
            if(paramType == null) continue
            const stripped = bc_strip_wrappers(paramType)
            if(stripped == null || stripped.getKind() != BaseTypeKind.Function) continue
            const callbackParams = (stripped as *mut FunctionType).get_params()
            if(callbackParams == null) continue
            const arg = call.args.at(i)
            var fnNode = arg
            if(arg.kind == JsNodeKind.Identifier) {
                const local = bc_local_find(ctx, &(arg as *mut JsIdentifier).value)
                if(local == null) continue
                fnNode = local.fn_node
            }
            if(fnNode == null) continue
            if(fnNode.kind == JsNodeKind.ArrowFunction) {
                const arrow = fnNode as *mut JsArrowFunction
                for(var j : uint = 0; j < arrow.params.size() && j < callbackParams.size(); j++) {
                    bc_local_bind(ctx, &arrow.params.at(j).name, callbackParams.get(j).getType(), false)
                }
            } else if(fnNode.kind == JsNodeKind.FunctionDecl) {
                const decl = fnNode as *mut JsFunctionDecl
                for(var j : uint = 0; j < decl.params.size() && j < callbackParams.size(); j++) {
                    bc_local_bind(ctx, &decl.params.at(j).name, callbackParams.get(j).getType(), false)
                }
            }
        }

        }
}

// Callback parameters of JS array methods (`.map((c, i) => ...)`, `.forEach`,
// `.filter`, ...) are runtime values: the callback transforms opaquely-typed
// JS entries. Bind them as dynamic so `c.p.props` style runtime accesses do not
// count as untyped edges.
func bc_is_js_callback_method(name : &std::string_view) : bool {
        unsafe {
        if(name.equals(std::string_view("map"))) return true
        if(name.equals(std::string_view("forEach"))) return true
        if(name.equals(std::string_view("filter"))) return true
        if(name.equals(std::string_view("find"))) return true
        if(name.equals(std::string_view("findIndex"))) return true
        if(name.equals(std::string_view("some"))) return true
        if(name.equals(std::string_view("every"))) return true
        if(name.equals(std::string_view("flatMap"))) return true
        if(name.equals(std::string_view("sort"))) return true
        return false
        }
}

func bc_seed_js_callback_params(ctx : &mut BcCtx, call : *mut JsFunctionCall) {
        unsafe {
        if(call.callee == null || call.callee.kind != JsNodeKind.MemberAccess) return
        if(call.args.size() == 0) return
        const name = (call.callee as *mut JsMemberAccess).property
        if(!bc_is_js_callback_method(&name)) return
        const arg = call.args.at(0)
        var fnNode : *mut JsNode = arg
        if(arg.kind == JsNodeKind.Identifier) {
            const local = bc_local_find(ctx, &(arg as *mut JsIdentifier).value)
            if(local == null) return
            fnNode = local.fn_node
        }
        if(fnNode == null) return
        if(fnNode.kind == JsNodeKind.ArrowFunction) {
            const arrow = fnNode as *mut JsArrowFunction
            for(var j : uint = 0; j < arrow.params.size(); j++) {
                bc_local_push(ctx, &arrow.params.at(j).name, null, false, false, true, null)
            }
        } else if(fnNode.kind == JsNodeKind.FunctionDecl) {
            const decl = fnNode as *mut JsFunctionDecl
            for(var j : uint = 0; j < decl.params.size(); j++) {
                bc_local_push(ctx, &decl.params.at(j).name, null, false, false, true, null)
            }
        }

        }
}

// The binding of a `for (x in y)` / `for (x of y)` left side: the name is known
// (so it shadows a host name) but its type is the container's element only when
// the right side is typed, which the corpus does not need yet.
func bc_seed_loop_binding(ctx : &mut BcCtx, node : *mut JsNode) {
        unsafe {
        if(node == null) return
        if(node.kind == JsNodeKind.Identifier) {
            bc_local_bind(ctx, &(node as *mut JsIdentifier).value, null, false)
            return
        }
        bc_seed(ctx, node)

        }
}

// JS array operations whose result is again an array.
func bc_call_returns_array(call : *mut JsFunctionCall) : bool {
        unsafe {
        if(call.callee == null || call.callee.kind != JsNodeKind.MemberAccess) return false
        const name = (call.callee as *mut JsMemberAccess).property
        if(name.equals(std::string_view("filter"))) return true
        if(name.equals(std::string_view("map"))) return true
        if(name.equals(std::string_view("slice"))) return true
        if(name.equals(std::string_view("concat"))) return true
        if(name.equals(std::string_view("sort"))) return true
        if(name.equals(std::string_view("reverse"))) return true
        if(name.equals(std::string_view("flat"))) return true
        if(name.equals(std::string_view("flatMap"))) return true
        if(name.equals(std::string_view("split"))) return true
        if(name.equals(std::string_view("splice"))) return true
        if(name.equals(std::string_view("keys"))) return true
        if(name.equals(std::string_view("values"))) return true
        if(name.equals(std::string_view("entries"))) return true
        return false

        }
}

func bc_seed(ctx : &mut BcCtx, node : *mut JsNode) {
        unsafe {
        if(node == null) return
        switch(node.kind) {
            JsNodeKind.VarDecl => {
                const v = node as *mut JsVarDecl
                bc_seed(ctx, v.value)
                var bound : *mut BaseType = null
                var is_ref = false
                var is_array = false
                var is_dynamic = false
                var priorRefType : *mut BaseType = null
                if(v.value != null && v.value.kind == JsNodeKind.ArrayLiteral) {
                    is_array = true
                }
                if(v.value != null && v.value.kind == JsNodeKind.FunctionCall) {
                    const call = v.value as *mut JsFunctionCall
                    if(call.callee != null && call.callee.kind == JsNodeKind.Identifier) {
                        const calleeName = (call.callee as *mut JsIdentifier).value
                        if(calleeName.equals(std::string_view("useRef"))) {
                            is_ref = true
                            // The first seeding pass finds `ref={x}` on JSX
                            // elements after the hook declaration; keep that
                            // element type when the next pass re-seeds the hook.
                            const existing = bc_local_find(ctx, &v.name)
                            if(existing != null && existing.is_ref && existing.type != null) {
                                priorRefType = existing.type
                            }
                        } else if(bc_is_dynamic_factory(&calleeName)) {
                            is_dynamic = true
                        }
                    } else if(bc_call_returns_array(call)) {
                        is_array = true
                    }
                }
                if(!is_ref && !is_dynamic && bc_expr_is_dynamic(ctx, v.value)) {
                    is_dynamic = true
                }
                if(is_ref) {
                    bound = priorRefType
                } else if(!is_dynamic) {
                    bound = bc_expr_type(ctx, v.value)
                }
                var fnNode : *mut JsNode = null
                if(v.value != null) {
                    if(v.value.kind == JsNodeKind.ArrowFunction || v.value.kind == JsNodeKind.FunctionDecl) {
                        fnNode = v.value
                    }
                }
                bc_local_push(ctx, &v.name, bound, is_ref, is_array, is_dynamic, fnNode)
                bc_seed(ctx, v.next as *mut JsNode)
            }
            JsNodeKind.Block => {
                const b = node as *mut JsBlock
                for(var i : uint = 0; i < b.statements.size(); i++) {
                    bc_seed(ctx, b.statements.at(i))
                }
            }
            JsNodeKind.ExpressionStatement => { bc_seed(ctx, (node as *mut JsExpressionStatement).expression) }
            JsNodeKind.If => {
                const s = node as *mut JsIf
                bc_seed(ctx, s.condition)
                bc_seed(ctx, s.thenBlock)
                bc_seed(ctx, s.elseBlock)
            }
            JsNodeKind.Return => { bc_seed(ctx, (node as *mut JsReturn).value) }
            JsNodeKind.ArrowFunction => {
                const f = node as *mut JsArrowFunction
                for(var i : uint = 0; i < f.params.size(); i++) {
                    const paramName = f.params.at(i).name
                    if(bc_local_find(ctx, &paramName) == null) {
                        bc_local_bind(ctx, &paramName, null, false)
                    }
                }
                bc_seed(ctx, f.body)
            }
            JsNodeKind.FunctionDecl => {
                const f = node as *mut JsFunctionDecl
                bc_local_bind(ctx, &f.name, null, false)
                for(var i : uint = 0; i < f.params.size(); i++) {
                    bc_local_bind(ctx, &f.params.at(i).name, null, false)
                }
                bc_seed(ctx, f.body)
            }
            JsNodeKind.ClassDecl => {
                const c = node as *mut JsClassDecl
                for(var i : uint = 0; i < c.methods.size(); i++) {
                    const m = c.methods.get_ptr(i)
                    for(var j : uint = 0; j < m.params.size(); j++) {
                        bc_local_bind(ctx, &m.params.at(j).name, null, false)
                    }
                    bc_seed(ctx, m.body)
                }
            }
            JsNodeKind.BinaryOp => {
                const s = node as *mut JsBinaryOp
                bc_seed(ctx, s.left)
                bc_seed(ctx, s.right)
            }
            JsNodeKind.Ternary => {
                const s = node as *mut JsTernary
                bc_seed(ctx, s.condition)
                bc_seed(ctx, s.consequent)
                bc_seed(ctx, s.alternate)
            }
            JsNodeKind.UnaryOp => { bc_seed(ctx, (node as *mut JsUnaryOp).operand) }
            JsNodeKind.Paren => { bc_seed(ctx, (node as *mut JsParen).expression) }
            JsNodeKind.Spread => { bc_seed(ctx, (node as *mut JsSpread).argument) }
            JsNodeKind.ArrayLiteral => {
                const a = node as *mut JsArrayLiteral
                for(var i : uint = 0; i < a.elements.size(); i++) {
                    bc_seed(ctx, a.elements.at(i))
                }
            }
            JsNodeKind.ObjectLiteral => {
                const o = node as *mut JsObjectLiteral
                for(var i : uint = 0; i < o.properties.size(); i++) {
                    bc_seed(ctx, o.properties.at(i).value)
                }
            }
            JsNodeKind.IndexAccess => {
                const s = node as *mut JsIndexAccess
                bc_seed(ctx, s.object)
                bc_seed(ctx, s.index)
            }
            JsNodeKind.FunctionCall => {
                const c = node as *mut JsFunctionCall
                bc_seed(ctx, c.callee)
                for(var i : uint = 0; i < c.args.size(); i++) {
                    bc_seed(ctx, c.args.at(i))
                }
                bc_seed_callback_params(ctx, c)
                bc_seed_js_callback_params(ctx, c)
            }
            JsNodeKind.JSXElement => {
                const el = node as *mut JsJSXElement
                for(var i : uint = 0; i < el.opening.attributes.size(); i++) {
                    const attr = el.opening.attributes.at(i)
                    bc_seed_attribute(ctx, attr)
                    if(attr.kind == JsNodeKind.JSXAttribute) {
                        bc_seed(ctx, bc_jsx_expr_value((attr as *mut JsJSXAttribute).value))
                    }
                }
                for(var i : uint = 0; i < el.children.size(); i++) {
                    bc_seed(ctx, el.children.at(i))
                }
            }
            JsNodeKind.JSXExpressionContainer => { bc_seed(ctx, (node as *mut JsJSXExpressionContainer).expression) }
            JsNodeKind.JSXAttribute => {
                bc_seed_attribute(ctx, node)
                bc_seed(ctx, bc_jsx_expr_value((node as *mut JsJSXAttribute).value))
            }
            JsNodeKind.JSXSpreadAttribute => { bc_seed(ctx, (node as *mut JsJSXSpreadAttribute).argument) }
            JsNodeKind.JSXFragment => {
                const f = node as *mut JsJSXFragment
                for(var i : uint = 0; i < f.children.size(); i++) {
                    bc_seed(ctx, f.children.at(i))
                }
            }
            JsNodeKind.For => {
                const s = node as *mut JsFor
                bc_seed(ctx, s.init)
                bc_seed(ctx, s.condition)
                bc_seed(ctx, s.update)
                bc_seed(ctx, s.body)
            }
            JsNodeKind.ForIn => {
                const s = node as *mut JsForIn
                bc_seed(ctx, s.right)
                bc_seed_loop_binding(ctx, s.left)
                bc_seed(ctx, s.body)
            }
            JsNodeKind.ForOf => {
                const s = node as *mut JsForOf
                bc_seed(ctx, s.right)
                bc_seed_loop_binding(ctx, s.left)
                bc_seed(ctx, s.body)
            }
            JsNodeKind.While => {
                const s = node as *mut JsWhile
                bc_seed(ctx, s.condition)
                bc_seed(ctx, s.body)
            }
            JsNodeKind.DoWhile => {
                const s = node as *mut JsDoWhile
                bc_seed(ctx, s.body)
                bc_seed(ctx, s.condition)
            }
            JsNodeKind.Switch => {
                const s = node as *mut JsSwitch
                bc_seed(ctx, s.discriminant)
                for(var i : uint = 0; i < s.cases.size(); i++) {
                    const c = s.cases.get_ptr(i)
                    bc_seed(ctx, c.test)
                    for(var j : uint = 0; j < c.body.size(); j++) {
                        bc_seed(ctx, c.body.at(j))
                    }
                }
            }
            JsNodeKind.TryCatch => {
                const s = node as *mut JsTryCatch
                bc_local_bind(ctx, &s.catchParam, null, false)
                bc_seed(ctx, s.tryBlock)
                bc_seed(ctx, s.catchBlock)
                bc_seed(ctx, s.finallyBlock)
            }
            JsNodeKind.Throw => { bc_seed(ctx, (node as *mut JsThrow).argument) }
            JsNodeKind.Yield => { bc_seed(ctx, (node as *mut JsYield).argument) }
            JsNodeKind.Export => { bc_seed(ctx, (node as *mut JsExport).declaration) }
            default => { }
        }

        }
}

// A callee nothing typed provides: not a host name, not the props object, not a
// runtime global, and not a name the body declares.
func bc_is_unknown_call_target(ctx : &mut BcCtx, name : &std::string_view) : bool {
        unsafe {
        if(bc_is_host_name(name)) return false
        if(name.equals(&ctx.propsName)) return false
        if(bc_is_js_builtin_call(name)) return false
        if(bc_is_dynamic_factory(name)) return false
        if(bc_ptr_list_has(ctx.locals, name)) return false
        return true

        }
}

// ── member / hook walk ─────────────────────────────────────────────────────

func bc_examine(ctx : &mut BcCtx, node : *mut JsNode, inLambda : bool, conditional : bool) {
        unsafe {
        if(node == null) return
        switch(node.kind) {
            JsNodeKind.Identifier => {
                const id = node as *mut JsIdentifier
                // A bare `props` read (spread, destructuring value) has no
                // modelled field set; count it, never error.
                // A bare `props` read (a spread, or passing the whole object on)
                // is the props struct by construction, so it is typed: the field
                // set is only interesting for `props.X`.
                if(id.value.equals(&ctx.propsName) && !bc_ptr_list_has(ctx.locals, &id.value)) {
                    return
                }
            }
            JsNodeKind.MemberAccess => {
                const m = node as *mut JsMemberAccess
                if(ctx.checkAmbient) {
                    bc_examine_member(ctx, m)
                }
                // Walk into a deeper base expression, but not into the plain
                // identifier we already analysed as this access's base.
                if(m.object != null && m.object.kind != JsNodeKind.Identifier) {
                    bc_examine(ctx, m.object, inLambda, conditional)
                }
            }
            JsNodeKind.FunctionCall => {
                const c = node as *mut JsFunctionCall
                if(c.callee != null && c.callee.kind == JsNodeKind.Identifier) {
                    const calleeName = (c.callee as *mut JsIdentifier).value
                    if(bc_is_hook_name(&calleeName)) {
                        if(ctx.checkAmbient && (inLambda || conditional)) {
                            bc_report_hook(ctx, &calleeName)
                        }
                    } else if(bc_is_unknown_call_target(ctx, &calleeName)) {
                        if(bc_resolves_chemical_callable(ctx.resolver, &calleeName)) {
                            // A Chemical-side helper cannot be called from the
                            // client JS body: report it instead of counting a
                            // silent undefined call.
                            bc_report_chemical_call(ctx, &calleeName)
                        } else if(ctx.checkAmbient) {
                            // A call to an undeclared name: nothing in the body or
                            // the runtime provides it, so it stays a counted edge.
                            // A declared local callable is a known call whose
                            // signature is WEB-BODY-003 (v1.1), not 005.
                            bc_untyped(ctx, &std::string_view("call"), &calleeName)
                        }
                    }
                }
                if(c.callee != null && c.callee.kind != JsNodeKind.Identifier) {
                    bc_examine(ctx, c.callee, inLambda, conditional)
                }
                for(var i : uint = 0; i < c.args.size(); i++) {
                    bc_examine(ctx, c.args.at(i), inLambda, conditional)
                }
            }
            JsNodeKind.ExpressionStatement => { bc_examine(ctx, (node as *mut JsExpressionStatement).expression, inLambda, conditional) }
            JsNodeKind.Block => {
                const b = node as *mut JsBlock
                for(var i : uint = 0; i < b.statements.size(); i++) {
                    bc_examine(ctx, b.statements.at(i), inLambda, conditional)
                }
            }
            JsNodeKind.If => {
                const s = node as *mut JsIf
                bc_examine(ctx, s.condition, inLambda, conditional)
                bc_examine(ctx, s.thenBlock, inLambda, true)
                bc_examine(ctx, s.elseBlock, inLambda, true)
            }
            JsNodeKind.Return => { bc_examine(ctx, (node as *mut JsReturn).value, inLambda, conditional) }
            JsNodeKind.VarDecl => {
                const v = node as *mut JsVarDecl
                bc_examine(ctx, v.value, inLambda, conditional)
                bc_examine(ctx, v.next as *mut JsNode, inLambda, conditional)
            }
            JsNodeKind.ArrowFunction => {
                const f = node as *mut JsArrowFunction
                for(var i : uint = 0; i < f.params.size(); i++) {
                    bc_examine(ctx, f.params.at(i).default_value, inLambda, conditional)
                }
                bc_examine(ctx, f.body, true, conditional)
            }
            JsNodeKind.FunctionDecl => {
                const f = node as *mut JsFunctionDecl
                for(var i : uint = 0; i < f.params.size(); i++) {
                    bc_examine(ctx, f.params.at(i).default_value, inLambda, conditional)
                }
                bc_examine(ctx, f.body, true, conditional)
            }
            JsNodeKind.ClassDecl => {
                const c = node as *mut JsClassDecl
                for(var i : uint = 0; i < c.methods.size(); i++) {
                    const m = c.methods.get_ptr(i)
                    bc_examine(ctx, m.body, true, conditional)
                }
            }
            JsNodeKind.BinaryOp => {
                const s = node as *mut JsBinaryOp
                bc_examine(ctx, s.left, inLambda, conditional)
                bc_examine(ctx, s.right, inLambda, conditional)
            }
            JsNodeKind.Ternary => {
                const s = node as *mut JsTernary
                bc_examine(ctx, s.condition, inLambda, conditional)
                bc_examine(ctx, s.consequent, inLambda, true)
                bc_examine(ctx, s.alternate, inLambda, true)
            }
            JsNodeKind.UnaryOp => { bc_examine(ctx, (node as *mut JsUnaryOp).operand, inLambda, conditional) }
            JsNodeKind.Paren => { bc_examine(ctx, (node as *mut JsParen).expression, inLambda, conditional) }
            JsNodeKind.Spread => { bc_examine(ctx, (node as *mut JsSpread).argument, inLambda, conditional) }
            JsNodeKind.ArrayLiteral => {
                const a = node as *mut JsArrayLiteral
                for(var i : uint = 0; i < a.elements.size(); i++) {
                    bc_examine(ctx, a.elements.at(i), inLambda, conditional)
                }
            }
            JsNodeKind.ArrayDestructuring => {
                const a = node as *mut JsArrayLiteral
                for(var i : uint = 0; i < a.elements.size(); i++) {
                    bc_examine(ctx, a.elements.at(i), inLambda, conditional)
                }
            }
            JsNodeKind.ObjectLiteral => {
                const o = node as *mut JsObjectLiteral
                for(var i : uint = 0; i < o.properties.size(); i++) {
                    bc_examine(ctx, o.properties.at(i).value, inLambda, conditional)
                }
            }
            JsNodeKind.IndexAccess => {
                const s = node as *mut JsIndexAccess
                bc_examine(ctx, s.object, inLambda, conditional)
                bc_examine(ctx, s.index, inLambda, conditional)
            }
            JsNodeKind.JSXElement => {
                const el = node as *mut JsJSXElement
                for(var i : uint = 0; i < el.opening.attributes.size(); i++) {
                    bc_examine(ctx, el.opening.attributes.at(i), inLambda, conditional)
                }
                for(var i : uint = 0; i < el.children.size(); i++) {
                    bc_examine(ctx, el.children.at(i), inLambda, conditional)
                }
            }
            JsNodeKind.JSXExpressionContainer => { bc_examine(ctx, (node as *mut JsJSXExpressionContainer).expression, inLambda, conditional) }
            JsNodeKind.JSXAttribute => { bc_examine(ctx, (node as *mut JsJSXAttribute).value, inLambda, conditional) }
            JsNodeKind.JSXSpreadAttribute => { bc_examine(ctx, (node as *mut JsJSXSpreadAttribute).argument, inLambda, conditional) }
            JsNodeKind.JSXFragment => {
                const f = node as *mut JsJSXFragment
                for(var i : uint = 0; i < f.children.size(); i++) {
                    bc_examine(ctx, f.children.at(i), inLambda, conditional)
                }
            }
            JsNodeKind.For => {
                const s = node as *mut JsFor
                bc_examine(ctx, s.init, inLambda, true)
                bc_examine(ctx, s.condition, inLambda, true)
                bc_examine(ctx, s.update, inLambda, true)
                bc_examine(ctx, s.body, inLambda, true)
            }
            JsNodeKind.ForIn => {
                const s = node as *mut JsForIn
                bc_examine(ctx, s.left, inLambda, true)
                bc_examine(ctx, s.right, inLambda, true)
                bc_examine(ctx, s.body, inLambda, true)
            }
            JsNodeKind.ForOf => {
                const s = node as *mut JsForOf
                bc_examine(ctx, s.left, inLambda, true)
                bc_examine(ctx, s.right, inLambda, true)
                bc_examine(ctx, s.body, inLambda, true)
            }
            JsNodeKind.While => {
                const s = node as *mut JsWhile
                bc_examine(ctx, s.condition, inLambda, true)
                bc_examine(ctx, s.body, inLambda, true)
            }
            JsNodeKind.DoWhile => {
                const s = node as *mut JsDoWhile
                bc_examine(ctx, s.body, inLambda, true)
                bc_examine(ctx, s.condition, inLambda, true)
            }
            JsNodeKind.Switch => {
                const s = node as *mut JsSwitch
                bc_examine(ctx, s.discriminant, inLambda, conditional)
                for(var i : uint = 0; i < s.cases.size(); i++) {
                    const c = s.cases.get_ptr(i)
                    bc_examine(ctx, c.test, inLambda, true)
                    for(var j : uint = 0; j < c.body.size(); j++) {
                        bc_examine(ctx, c.body.at(j), inLambda, true)
                    }
                }
            }
            JsNodeKind.TryCatch => {
                const s = node as *mut JsTryCatch
                bc_examine(ctx, s.tryBlock, inLambda, conditional)
                bc_examine(ctx, s.catchBlock, inLambda, conditional)
                bc_examine(ctx, s.finallyBlock, inLambda, conditional)
            }
            JsNodeKind.Throw => { bc_examine(ctx, (node as *mut JsThrow).argument, inLambda, conditional) }
            JsNodeKind.Yield => { bc_examine(ctx, (node as *mut JsYield).argument, inLambda, conditional) }
            JsNodeKind.Export => { bc_examine(ctx, (node as *mut JsExport).declaration, inLambda, conditional) }
            default => { }
        }

        }
}

func bc_examine_member(ctx : &mut BcCtx, m : *mut JsMemberAccess) {
        unsafe {
        if(m == null) return
        if(m.object == null) {
            bc_untyped(ctx, &std::string_view("no-base"), &m.property)
            return
        }
        if(m.object.kind != JsNodeKind.Identifier) {
            // A deeper chain (`document.body.classList`,
            // `document.querySelector(...).textContent`). Follow it only while
            // every step has a known type. A missing member on a known struct is
            // WEB-BODY-002; an unknown base or an unmodelled container member is
            // a counted WEB-BODY-005 edge, never an error.
            if(bc_is_framework_member(&m.property)) {
                // `$__uni_*` / `__*` are the framework's own dynamic members
                // (runtime state and the `__reportError` escape hatch). They are
                // resolved as dynamic, not checked and not counted.
                return
            }
            const base = bc_expr_type(ctx, m.object)
            if(base == null) {
                if(bc_chain_dynamic(ctx, m.object) || bc_expr_is_dynamic(ctx, m.object)) { return }
                bc_untyped(ctx, &std::string_view("chain-base"), &m.property)
                return
            }
            var memberType : *mut BaseType = null
            var container : *mut StructDefinition = null
            if(bc_member_type(base, &m.property, &raw mut memberType, &raw mut container)) {
                return
            }
            if(container != null && bc_rooted_in_ambient(ctx, m.object)) {
                const typeName = container.getName()
                bc_report_unknown_member(ctx, &typeName, &m.property, container)
                return
            }
            // A known base that is not a linked struct (a container method that
            // is not modelled, a string, a scalar, ...) is an untyped edge.
            bc_untyped(ctx, &std::string_view("chain-unmodelled"), &m.property)
            return
        }

        const id = m.object as *mut JsIdentifier

        // Component props. A local with the props name shadows the parameter,
        // so there is nothing to check against the props struct.
        if(id.value.equals(&ctx.propsName)) {
            if(bc_ptr_list_has(ctx.locals, &id.value)) {
                bc_untyped(ctx, &std::string_view("props-shadowed"), &m.property)
                return
            }
            if(ctx.propsStruct == null) {
                // An untyped component (`#universal X(props)`) has no declared
                // props surface, so there is nothing to check a field against
                // (WEB-BODY-001 cannot fire either). Not an untyped edge.
                return
            }
            if(is_implicit_jsx_prop_name(&m.property)) { return }
            var fieldType : *mut BaseType = null
            if(bc_find_field(ctx.propsStruct, &m.property, &raw mut fieldType)) { return }
            bc_report_unknown_prop(ctx, &m.property)
            return
        }

        // Browser roots. Only the direct member is checked; the provider entry
        // may have been indexed without a return type (parameterized function),
        // in which case the access is counted and not errors.
        if(bc_is_ambient_root(&id.value)) {
            if(bc_ptr_list_has(ctx.locals, &id.value)) {
                bc_untyped(ctx, &std::string_view("root-shadowed"), &m.property)
                return
            }
            if(bc_is_framework_member(&m.property)) {
                // See the deeper-chain case: the framework's dynamic members are
                // resolved as dynamic.
                return
            }
            const entry = universal_index_lookup(&id.value)
            if(entry == null) {
                // 008 is reported by the host-name pass; do not double-report.
                return
            }
            if(entry.type == null) {
                bc_untyped(ctx, &std::string_view("root-untyped"), &m.property)
                return
            }
            const container = bc_struct_of_type(bc_strip_wrappers(entry.type))
            if(container == null) {
                bc_untyped(ctx, &std::string_view("root-not-struct"), &m.property)
                return
            }
            var memberType : *mut BaseType = null
            if(bc_find_member(container, &m.property, &raw mut memberType)) { return }
            bc_report_unknown_member(ctx, &id.value, &m.property, container)
            return
        }

        // A typed local: a `var`/`const`/`state` binding inferred from its
        // initializer, an event handler parameter, or a JSX `ref`.
        const local = bc_local_find(ctx, &id.value)
        if(local != null) {
            if(local.is_ref && m.property.equals(std::string_view("current"))) { return }
            if(local.is_dynamic) { return }
            if(local.is_array && bc_is_js_array_member(&m.property)) { return }
            if(local.type != null) {
                var localMember : *mut BaseType = null
                var localContainer : *mut StructDefinition = null
                if(bc_member_type(local.type, &m.property, &raw mut localMember, &raw mut localContainer)) {
                    return
                }
            }
            var localKey = std::string()
            localKey.append_view(&id.value)
            localKey.append_view(".")
            localKey.append_view(&m.property)
            bc_untyped(ctx, &std::string_view("local"), &localKey.to_view())
            return
        }

        // An unknown local, built-in (`Math`, `console`) or expression base.
        bc_untyped(ctx, &std::string_view("base-unknown"), &id.value)

        }
}

// Entry point. The ambient checks run on the client/JS job, and on any other
// job whose per-job index has at least one ambient provider (a shared component
// compiled by the server pass with `import dom` on both sides, or a native
// consumer that imports the provider for its declarations). A job with no
// provider has nothing to resolve host names against, so those checks skip
// instead of producing a false 008, while WEB-BODY-009 still reports a bare
// Chemical helper call. Reports each missing host name (008), prop (001), root
// or known-chain member (002) and misplaced hook (006) once per component.
// Untyped edges (005) are only counted.
// Resolver-aware implementation used by the compiler's sym_res hook.
// Internal: external CBI/plugin callers keep the pre-A 7-argument public
// body_check wrapper below.
func body_check_with_resolver(body : *mut void, compName : &std::string_view, propsName : &std::string_view,
                              propsStruct : *mut StructDefinition, resolver : *mut SymbolResolver,
                              builder : *mut ASTBuilder, diag : *mut ASTDiagnoser, loc : ubigint) {
        unsafe {
        if(body == null || diag == null) return
        const checkAmbient = universal_is_client_job || universal_index.ambient.size() > 0

        var locals = std::vector<std::string_view>()
        var used = std::vector<std::string_view>()
        bc_collect(body as *mut JsNode, &mut locals, &mut used)

        // Phase 2: every closed host name must have an indexed provider. A name
        // shadowed by a local is not a global use. A job with no provider skips
        // this pass instead of reporting false 008s.
        if(checkAmbient) {
            for(var i : uint = 0; i < used.size(); i++) {
                const name = used.at(i)
                if(bc_list_has(&locals, &name)) { continue }

                if(universal_index_lookup(&name) == null) {
                    bc_report_missing(compName, &name, diag, loc)
                    continue
                }

                const conflict = universal_index_conflict(&name)
                if(conflict != null) {
                    bc_report_conflict(compName, &name, conflict, diag, loc)
                }
            }
        }

        var reportedProps = std::vector<std::string_view>()
        var reportedMembers = std::vector<std::string>()
        var reportedHooks = std::vector<std::string_view>()
        var reportedCalls = std::vector<std::string_view>()
        var typedLocals = std::vector<BcLocal>()
        var ctx = BcCtx {
            comp : *compName,
            propsName : *propsName,
            propsStruct : propsStruct,
            locals : &raw mut locals,
            typedLocals : &raw mut typedLocals,
            builder : builder,
            diag : diag,
            loc : loc,
            resolver : resolver,
            checkAmbient : checkAmbient,
            reportedProps : &raw mut reportedProps,
            reportedMembers : &raw mut reportedMembers,
            reportedHooks : &raw mut reportedHooks,
            reportedCalls : &raw mut reportedCalls,
            untyped : 0
        }

        // Two passes: the first discovers the non-local bindings (a JSX `on*`
        // handler's event, a `ref` target, a callback's declared parameters),
        // the second infers local types with that complete environment — a
        // `var all = e.currentTarget.querySelectorAll(...)` only has a type once
        // `e` is known.
        bc_seed(&mut ctx, body as *mut JsNode)
        bc_seed(&mut ctx, body as *mut JsNode)
        bc_examine(&mut ctx, body as *mut JsNode, false, false)

        if(bc_debug_enabled()) {
            printf("[body] component=%.*s untyped=%d\n",
                compName.size() as int, compName.data(), ctx.untyped as int)
        }

        }
}

// Pre-A public entry point: 7 required parameters, ambient checks only.
// Kept for source and C ABI compatibility. The compiler's WEB-BODY-009 path
// calls body_check_with_resolver() from sym_res.ch; a legacy caller without a
// resolver has no way to resolve Chemical callables, so this wrapper preserves
// the pre-A behavior (no WEB-BODY-009, early return when there is no ambient
// surface).
public unsafe func body_check(body : *mut void, compName : &std::string_view, propsName : &std::string_view,
                       propsStruct : *mut StructDefinition, builder : *mut ASTBuilder,
                       diag : *mut ASTDiagnoser, loc : ubigint) {
    unsafe {
        if(!universal_is_client_job && universal_index.ambient.size() == 0) return
        body_check_with_resolver(body, compName, propsName, propsStruct,
                                 null as *mut SymbolResolver, builder, diag, loc)
    }
}

// Compile-time source/ABI compatibility smoke for the pre-A 7-argument public
// body_check signature. Compiled with this module; a signature regression
// fails the build here. The public function is a Tier B CBI plugin entry point
// and is not exported to ordinary user modules.
func body_check_pre_a_signature_compile_guard(body : *mut void, compName : &std::string_view, propsName : &std::string_view,
                                              propsStruct : *mut StructDefinition, builder : *mut ASTBuilder,
                                              diag : *mut ASTDiagnoser, loc : ubigint) {
    const old_check : unsafe (body : *mut void, compName : &std::string_view, propsName : &std::string_view,
                       propsStruct : *mut StructDefinition, builder : *mut ASTBuilder,
                       diag : *mut ASTDiagnoser, loc : ubigint) => void = body_check
    unsafe { old_check(body, compName, propsName, propsStruct, builder, diag, loc) }
}
