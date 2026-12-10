enum BufferType {
    JavaScript,
    HTML
}

struct JsStateInit {
    var name : std::string_view
    var init : std::string_view
}

// A local variable declared in a universal component body (e.g. `var variant =
// props.variant || "default"`). SSR emits these as Chemical var statements so
// JSX attributes that reference them ({variant}) resolve at SSR runtime.
struct JsSsrLocal {
    var name : std::string_view
    var varInit : *mut ASTNode
}

// A component-body variable's initializer source text, tracked so SSR can
// resolve derived expressions (e.g. `var visible = items.filter(...)` then
// `{visible.map(...)}`) via static evaluation.
struct JsVarInitText {
    var name : std::string_view
    var init : std::string_view
}

// A local variable bound to `createContext(name, default)` or `useContext(name)`
// in a universal component body (`const ctx = createContext("rg-" + props.name,
// "")`). The name/default expressions let consumers resolve the same registry
// entry as the provider, and let SSR resolve `ctx.value` to the static default
// (children render before their provider's SSR function, so a provider's
// published value is never observable at SSR time).
struct JsContextVar {
    var name : std::string_view
    var nameExpr : *mut JsNode
    var defaultExpr : *mut JsNode
}

// A component-body variable declared from a `.filter()` call that cannot be
// resolved statically (`var visible = props.items.filter(pred)`). The call node
// is kept so `.map()`/`.length` over `visible` can emit a runtime filter loop
// instead of rendering nothing.
struct JsFilteredLocal {
    var name : std::string_view
    var filterCall : *mut JsNode
}

// Explicit conversion context. These flags used to be mutated ad hoc during
// conversion; push_context()/pop_context() save and restore ALL of them
// atomically, so a nested conversion cannot clobber an enclosing one.
struct ConversionContext {
    var in_jsx_attribute : bool = false
    var skip_reactive_deref : bool = false
}

// One resolved JSX attribute: the shared component-IR unit consumed by both the
// SSR builder and the client emitter. `kind`/`name` are target-neutral; the
// value is emitted per target from `original` (named) or `spreadArgument`.
struct ResolvedAttr {
    var kind : JsxAttrKind
    var name : std::string_view
    var original : *mut JsJSXAttribute
    var spreadArgument : *mut JsNode
    // A declared prop the call site omitted, taken from the props struct's field
    // default (§3.15a). Both emitters consume this list, so the SSR attribute and
    // the client props payload get the same value from one place; injecting into
    // either alone would make hydration disagree with SSR.
    var defaultValue : *mut Value = null
    // Declared type of that field. The injected value may be a freshly built
    // literal with no attached type, and the attr-value converter must see the
    // declared type or it picks the wrong variant (a bool default reached the
    // char-pointer writer and crashed SSR).
    var defaultValueType : *mut BaseType = null
}

struct JsConverter {
    var builder : *mut ASTBuilder
    // Live codegen diagnoser (Codegen is an ASTDiagnoser) for reporting
    // constructs the converter cannot translate, instead of dropping them.
    var diagnoser : *mut ASTDiagnoser = null
    var support : *mut SymResSupport
    var vec : *mut VecRef<ASTNode>
    var parent : *mut ASTNode
    var str : std::string
    var jsx_parent : std::string_view
    var t_counter : int = 0
    var id_counter : int = 0
    var state_vars : std::vector<std::string_view>
    var computed_vars : std::vector<std::string_view>
    var state_inits : std::vector<JsStateInit>
    var target : BufferType = BufferType.JavaScript
    var current_func : *mut FunctionDeclaration = null
    // Chemical location of the JSX element being converted. JS AST nodes carry no
    // source location, so a diagnostic about an expression in render position is
    // reported at its enclosing element instead of at 1:1.
    var current_element_loc : ubigint = 0
    var component_props_name : std::string_view
    // Names declared by the current component's props struct. The client mirror of
    // the SSR `declared` marker: `{...props}` on a DOM element forwards only the
    // implicit attributes, so these are filtered out of the spread object.
    var declared_prop_names : std::vector<std::string_view>
    var in_jsx_attribute : bool = false
    var skip_reactive_deref : bool = false
    // While emitting a `for-in`/`for-of` head: the bound declaration there
    // takes no terminating `;` (`for(var v of xs)`, not `for(var v; of xs)`).
    var in_for_head : bool = false
    // Save/restore stack for the conversion context flags (see ConversionContext).
    var ctx_stack : std::vector<ConversionContext>
    var function_depth : int = 0
    // Local variables declared in the current universal component body, tracked
    // so JSX attribute/child expressions can reference them during SSR.
    var ssr_locals : std::vector<JsSsrLocal>
    // Body locals that alias the component's children (`var children =
    // props.children`). Reads of these render the children SsrText at SSR.
    var ssr_children_aliases : std::vector<std::string_view>
    // Context variables bound to createContext/useContext in the current body.
    var context_vars : std::vector<JsContextVar>

    // Temporary binding used while statically evaluating `.filter()` predicates
    // against the elements of a static (state/array-literal) source.
    var ssr_bound_param : std::string_view = ""
    var ssr_bound_param_valid : bool = false
    var ssr_bound_param_value : SsrJsExprEval

    // Second `.map()` callback parameter (`(item, index) => ...`) bound during
    // compile-time unrolling of static sources. The runtime loop path binds it
    // as an ordinary SSR local (see emit_ssr_map_children).
    var ssr_index_param : std::string_view = ""
    var ssr_index_param_valid : bool = false
    var ssr_index_param_value : SsrJsExprEval

    // Object element bound during compile-time unrolling of a static `.map()`
    // source: `[{id:"a", label:"Alpha"}].map(item => ...item.label...)`. The
    // scalar `SsrJsExprEval` cannot represent objects, so the element's literal
    // text is bound here and `item.<prop>` reads are resolved by parsing it.
    var ssr_bound_object_valid : bool = false
    var ssr_bound_object_text : std::string_view = ""

    // Names assigned to (`x = ...`, `x += ...`, `x++`) anywhere in the current
    // component body. A props-derived local that is reassigned (e.g. Stack's
    // accumulator `out = out + ...`) must NOT be wrapped in a computed, or the
    // reassignment targets a signal instead of a plain string.
    var assigned_names : std::vector<std::string_view>

    // Initializer source texts of component-body variables, for SSR resolution
    // of derived expressions.
    var var_init_texts : std::vector<JsVarInitText>

    // Derived locals originating from a runtime `.filter()` call (see
    // JsFilteredLocal). Resolved by emit_ssr_map_children / emit_ssr_array_count.
    var filtered_locals : std::vector<JsFilteredLocal>

    // Nested-router outlet context (Phase 6). While set, a `<Outlet />` in a
    // route body is expanded in place into the nested router's wrappers rather
    // than rendered as a component. `routes` holds the nested `JsRouteDecl`
    // nodes; `name`/`defaultId` identify the nested router registry.
    var router_outlet_routes : std::vector<*mut JsNode>
    var router_outlet_name : std::string_view = ""
    var router_outlet_default : std::string_view = ""
    var router_outlet_inherited : std::string_view = ""
    var router_outlet_emitted : bool = false
}

func (converter : &mut JsConverter) push_context() {
    converter.ctx_stack.push(ConversionContext {
        in_jsx_attribute : converter.in_jsx_attribute,
        skip_reactive_deref : converter.skip_reactive_deref
    })
}

func (converter : &mut JsConverter) pop_context() {
    if(converter.ctx_stack.empty()) return
    const ctx = converter.ctx_stack.pop_unchecked()
    converter.in_jsx_attribute = ctx.in_jsx_attribute
    converter.skip_reactive_deref = ctx.skip_reactive_deref
}
