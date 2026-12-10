// Typed props (Phase 2). `value` is `@optional` (controlled when passed) and
// `defaultValue` seeds the uncontrolled state; `RadioGroupItem` declares
// `__rgName`, the internal group key the parent injects into its children.

public struct RadioGroupProps {
    // controlled selection
    @optional var value : std::string_view
    // initial selection of an uncontrolled group
    @optional var defaultValue : std::string_view
    var name : std::string_view = ""
    var disabled : bool = false
    // "column" | "row" (the body falls back to "column")
    @optional var direction : std::string_view
    // internal: the group key its items look up in context
    var __rgName : std::string_view = ""
}

public struct RadioGroupItemProps {
    var name : std::string_view = ""
    var disabled : bool = false
    // this option's key inside the group
    var value : std::string_view = ""
    // internal: set by RadioGroup from its own name so the item can find its context
    var __rgName : std::string_view = ""
}

// Shadcn-style RadioGroup: a set of mutually-exclusive radio options built from
// children:
//
//      <RadioGroup name="plan" defaultValue="pro" onValueChange={(v) => ...}>
//          <RadioGroupItem value="free">Free</RadioGroupItem>
//          <RadioGroupItem value="pro">Pro</RadioGroupItem>
//      </RadioGroup>
//
// The group owns the selection via context (keyed by `name`, defaulting to
// "default"). `defaultValue` sets the initial selection; `value` switches to
// controlled mode (the write callback still updates the context so items stay
// in sync after clicks). `disabled` dims the whole group; `direction`
// ("row" | "column") lays out the items. Other props pass through via the
// spread.
//
// Context model (see universal skill, "Context system"): the group publishes
// its selection signal to the runtime registry under `rg-<name>`, items read
// it back reactively. The group threads its `name` into item vnodes so items
// resolve their key without repeating `name` on every item.

public #universal RadioGroup(props : RadioGroupProps) {
    var radio_group = style {
        display: flex;
        gap: 0.75rem 1.25rem;
        &[data-direction="column"] {
            flex-direction: column;
            align-items: flex-start;
        }
        &[data-direction="row"] {
            flex-direction: row;
            flex-wrap: wrap;
            align-items: center;
        }
        &[data-disabled="true"] {
            opacity: 0.55;
        }
    }
    state value = props.defaultValue || ""
    const ctx = createContext("rg-" + (props.name || "default"), "")
    var disabled = props.disabled || false
    var direction = props.direction || "column"
    // Thread the group name (and input name) into item children so items can
    // resolve their context key without repeating `name` on every item.
    if(props.children && props.children.map) {
        props.children = props.children.map((c) => {
            if(c && c.p && c.p.props) {
                c.p.props.__rgName = props.name || "default"
                if(props.name && !c.p.props.name) { c.p.props.name = props.name }
            }
            return c
        })
    }
    // Publish the selection to consumers: the controlled prop when present,
    // otherwise internal state — the same computed ToggleGroup publishes, so
    // external controlled changes reach the items. Writes also update the
    // context directly so clicks stay in sync before the parent re-renders.
    var current = props.value != null ? props.value : value
    ctx.value = current
    ctx.disabled = props.disabled || false
    ctx.write = (v) => {
        if(disabled) { return }
        ctx.value = v
        if(props.value != null) {
            if(props.onValueChange) { props.onValueChange(v) }
        } else {
            value = v
            if(props.onValueChange) { props.onValueChange(v) }
        }
    }
    // Items dispatched from the page root may not link to this instance
    // through the mount stack; registering the scoped entry process-wide
    // (last group with this name wins) lets their fallback lookup find it.
    // Instance-chain lookup still takes precedence where it links.
    useEffect(() => {
        window.$__uni_ctx["rg-" + (props.name || "default")] = ctx
    }, [])
    return <div role="radiogroup" {...props} class={radio_group} data-rg-group={props.name || "default"} data-direction={direction} data-disabled={disabled ? "true" : "false"}>{props.children}</div>
}

public #universal RadioGroupItem(props : RadioGroupItemProps) {
    var radio_item = style {
        display: inline-flex;
        align-items: center;
        gap: 0.5rem;
        font-size: 0.875rem;
        font-weight: 500;
        color: hsl(var(--foreground));
        cursor: pointer;
        user-select: none;
        position: relative;
        .chx-radio-box {
            width: 18px;
            height: 18px;
            border-radius: 999px;
            border: 1px solid hsl(var(--border));
            background: hsl(var(--card));
            display: inline-flex;
            align-items: center;
            justify-content: center;
            flex-shrink: 0;
            transition: border-color 0.18s ease, box-shadow 0.18s ease;
        }
        .chx-radio-dot {
            width: 8px;
            height: 8px;
            border-radius: 999px;
            background: hsl(var(--primary));
            transform: scale(0.4);
            opacity: 0;
            transition: opacity 0.18s ease, transform 0.18s ease;
        }
        .chx-radio-input {
            position: absolute;
            inset: 0;
            width: 100%;
            height: 100%;
            opacity: 0;
            margin: 0;
            cursor: pointer;
            z-index: 1;
            &:focus-visible + .chx-radio-box {
                box-shadow: 0 0 0 4px hsl(var(--ring) / 0.4);
            }
            &:checked + .chx-radio-box {
                border-color: hsl(var(--primary));
                box-shadow: 0 0 0 4px hsl(var(--ring) / 0.15);
            }
            &:checked + .chx-radio-box .chx-radio-dot {
                opacity: 1;
                transform: scale(1);
            }
        }
        &[data-disabled="true"] {
            opacity: 0.55;
            cursor: not-allowed;
        }
    }
    const labelRef = useRef(null)
    state groupName = ""
    useEffect(() => {
        // Blob-path children (dispatched from the page root) never received
        // the __rgName injection; recover the group key from the DOM instead.
        if(groupName == "" && labelRef.current && labelRef.current.closest) {
            var g = labelRef.current.closest("[data-rg-group]")
            if(g) { groupName = g.getAttribute("data-rg-group") }
        }
    }, [])
    const baseCtx = useContext("rg-" + (props.__rgName || groupName || props.name || "default"))
    // Root-dispatched items can mount before their group instance links
    // (parent resolution is DOM-order dependent), leaving useContext with
    // the process-wide default. The group registers its scoped entry
    // process-wide on mount; re-resolve from there (bounded retries) when
    // the chain lookup came up empty.
    // Ref (not state) for the resolved entry: a state-derived `ctx` would
    // become a computed signal and `ctx.value` would read the entry itself.
    const resolvedCtxRef = useRef(null)
    state resolvedTick = 0
    const triesRef = useRef(0)
    useEffect(() => {
        if(resolvedCtxRef.current || baseCtx.write) { return }
        var attempt = () => {
            if(resolvedCtxRef.current) { return }
            var reg = window.$__uni_ctx["rg-" + (props.__rgName || groupName || props.name || "default")]
            if(reg && reg.write && reg !== baseCtx) {
                resolvedCtxRef.current = reg
                resolvedTick = resolvedTick + 1
                return
            }
            triesRef.current = triesRef.current + 1
            if(triesRef.current < 10) { setTimeout(attempt, 10) }
        }
        setTimeout(attempt, 0)
    }, [groupName])
    var ctx = resolvedCtxRef.current || baseCtx
    var disabled = resolvedTick >= 0 && (props.disabled || (resolvedCtxRef.current || baseCtx).disabled || false)
    var classes = props.class || ""
    if(props.className) { classes = props.className }
    var onSelect = () => {
        if(disabled) { return }
        if(ctx.write) { ctx.write(props.value) }
    }
    return <label ref={labelRef} {...props} class={classes + " " + radio_item} data-disabled={disabled ? "true" : "false"}>
        <input type="radio" class="chx-radio-input" checked={ctx.value == props.value} disabled={disabled} name={props.name} value={props.value} onChange={onSelect} id={props.id} aria-label={props.ariaLabel} />
        <span class="chx-radio-box">
            <span class="chx-radio-dot"></span>
        </span>
        <span>{props.children}</span>
    </label>
}
