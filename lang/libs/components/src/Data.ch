// Typed props (Phase 2). Slots take the shared `SlotProps` (Input.ch). The three
// array/trigger components are typed too: an inline array literal is a valid value
// for a `[]T` field (the literal is typed from context and each element is checked
// against the element type, exactly as in a struct literal), so `tabs`/`panels` are
// `[]std::string` and `pages` is `[]int`. Every field is `@optional` because these
// components substitute their own defaults in the body (`props.variant || "line"`,
// `props.value || ""`), and a declared default would be injected into the SSR
// attributes that `{...props}` spreads onto the DOM.

public struct ProgressProps {
    // 0..max; the bar width
    var value : int = 0
    var max : int = 100
    // rendered above the bar when non-empty
    var label : std::string_view = ""
    // prints "value/max" over the bar
    var showValue : bool = false
    // appended to that readout ("%", "MB", …)
    var suffix : std::string_view = ""
    // "default" | "success" | "destructive" | …
    var variant : std::string_view = "default"
    // "sm" | "md" | "lg"
    var size : std::string_view = "md"
}

public struct AccordionProps {
    // allow several sections open at once
    var multiple : bool = false
    // context key disambiguator (items resolve the nearest provider either way)
    @optional var name : std::string_view
}

public struct TabListProps {
    // "line" | "pills" | …
    var variant : std::string_view = "line"
    // "horizontal" | "vertical"
    var orientation : std::string_view = "horizontal"
    // internal: threaded from Tabs so Tab children find their context/index
    var __tabsName : std::string_view = ""
}

public struct TabProps {
    var disabled : bool = false
    // the currently shown tab (also read by TabActive)
    var selected : bool = false
    var variant : std::string_view = "line"
    var orientation : std::string_view = "horizontal"
    // internal: threaded from Tabs/TabList for context lookup and ordering
    var __tabsName : std::string_view = ""
    var __tabIndex : int = -1
}

public struct TabActiveProps {
    var variant : std::string_view = "line"
    var orientation : std::string_view = "horizontal"
}

// Shadcn-style Progress bar with optional label/value.
// Usage:
//   <Progress value={56} />
//   <Progress value={56}><ProgressLabel>Upload progress</ProgressLabel><ProgressValue /></Progress>
//   <Progress value={56} variant="success" size="lg" />
public #universal Progress(props : ProgressProps) {
    var progress = style {
        appearance: none;
        width: 100%;
        height: 8px;
        border-radius: 999px;
        background: hsl(var(--muted));
        border: 0;
        overflow: hidden;
        &::-webkit-progress-bar {
            border-radius: 999px;
            background: hsl(var(--muted));
        }
        &::-webkit-progress-value {
            border-radius: 999px;
            background: linear-gradient(90deg, hsl(var(--accent)), #6366f1);
            transition: width 0.3s ease;
        }
        &::-moz-progress-bar {
            border-radius: 999px;
            background: linear-gradient(90deg, hsl(var(--accent)), #6366f1);
        }
        &[data-variant="primary"]::-webkit-progress-value {
            background: hsl(var(--primary));
        }
        &[data-variant="primary"]::-moz-progress-bar {
            background: hsl(var(--primary));
        }
        &[data-variant="success"]::-webkit-progress-value {
            background: hsl(var(--success));
        }
        &[data-variant="success"]::-moz-progress-bar {
            background: hsl(var(--success));
        }
        &[data-variant="warning"]::-webkit-progress-value {
            background: hsl(var(--warning));
        }
        &[data-variant="warning"]::-moz-progress-bar {
            background: hsl(var(--warning));
        }
        &[data-variant="error"]::-webkit-progress-value {
            background: hsl(var(--destructive));
        }
        &[data-variant="error"]::-moz-progress-bar {
            background: hsl(var(--destructive));
        }
        &[data-variant="info"]::-webkit-progress-value {
            background: hsl(var(--info));
        }
        &[data-variant="info"]::-moz-progress-bar {
            background: hsl(var(--info));
        }
        &[data-size="sm"] {
            height: 4px;
        }
        &[data-size="lg"] {
            height: 12px;
        }
    }
    var progress_label = style {
        font-size: 0.8125rem;
        font-weight: 500;
        color: hsl(var(--foreground));
        margin-bottom: 0.25rem;
    }
    var progress_value = style {
        font-size: 0.8125rem;
        font-weight: 600;
        color: hsl(var(--foreground));
        margin-left: 0.5rem;
    }
    var variant = props.variant || "default"
    var size = props.size || "md"
    var max = props.max || 100
    var value = props.value || 0
    if(value < 0) { value = 0 }
    if(value > max) { value = max }
    return <div style="display:grid;gap:0.25rem;width:100%;">
        {props.label ? <span class={progress_label}>{props.label}</span> : null}
        <div style="display:flex;align-items:center;gap:0.5rem;">
            <progress {...props} max={max} value={value} data-variant={variant} data-size={size} class={progress}></progress>
            {props.showValue ? <span class={progress_value}>{value}{props.max ? "/" + max : ""}{props.suffix || ""}</span> : null}
        </div>
    </div>
}

public #universal ProgressLabel(props : SlotProps) {
    var progress_label = style {
        font-size: 0.8125rem;
        font-weight: 500;
        color: hsl(var(--foreground));
        margin-bottom: 0.25rem;
    }
    return <span class={progress_label}>{props.children}</span>
}

public #universal ProgressValue(props : SlotProps) {
    var progress_value = style {
        font-size: 0.8125rem;
        font-weight: 600;
        color: hsl(var(--foreground));
        margin-left: 0.5rem;
    }
    return <span class={progress_value}>{props.children}</span>
}


// Shadcn-style Accordion: manages open state for child AccordionItems.
// `defaultValue` is an array of item values open by default.
// `multiple` allows multiple items open at the same time.
// Accordion: styled wrapper for a group of AccordionItems.
// Passes through all props. Keyboard navigation: ArrowUp/Down move between
// triggers, Home/End jump to first/last trigger.
public #universal Accordion(props : AccordionProps) {
    var accordion = style {
        width: 100%;
    }
    var multiple = props.multiple || false

    // Group context (ToggleGroup pattern): in single mode the group owns
    // which item is open (`ctx.value` is the open item's key), so opening one
    // item closes its siblings; in multiple mode items own their state.
    const ctx = createContext("acc-" + (props.name || "default"), "")
    state openKey = ""
    ctx.mode = props.multiple ? "multiple" : "single"
    ctx.value = openKey
    ctx.write = (key) => { openKey = key }
    // Per-instance base id for trigger/panel aria wiring (Tabs pattern).
    state uid = ""
    useEffect(() => {
        if(uid == "") { uid = window.$__uni_uid("accordion") }
    }, [])
    var baseId = props.id ? props.id : uid
    ctx.baseId = baseId
    // Thread the group key and each item's index into its children.
    if(props.children && props.children.map) {
        props.children = props.children.map((c, i) => {
            if(c && c.p && c.p.props) {
                c.p.props.__accName = props.name || "default"
                c.p.props.__accIndex = i
            }
            return c
        })
    }
    var handleAccordionKeyDown = (e) => {
        var all = e.currentTarget.querySelectorAll("[data-accordion-trigger]")
        if(!all || all.length == 0) { return }
        // Collect non-disabled triggers
        var triggers = []
        for(var i = 0; i < all.length; i++) {
            if(!all[i].disabled) { triggers.push(all[i]) }
        }
        if(triggers.length == 0) { return }
        var current = document.activeElement
        var idx = -1
        for(var j = 0; j < triggers.length; j++) {
            if(triggers[j] == current) { idx = j; break }
        }
        if(idx == -1) { return }
        var next = -1
        if(e.key == "ArrowDown") {
            e.preventDefault()
            next = (idx + 1) % triggers.length
        } else if(e.key == "ArrowUp") {
            e.preventDefault()
            next = (idx - 1 + triggers.length) % triggers.length
        } else if(e.key == "Home") {
            e.preventDefault()
            next = 0
        } else if(e.key == "End") {
            e.preventDefault()
            next = triggers.length - 1
        } else {
            return
        }
        triggers[next].focus()
    }
    return <div {...props} class={accordion} data-accordion-root="true" data-multiple={multiple ? "true" : "false"} onKeyDown={handleAccordionKeyDown}>
        {props.children}
    </div>
}

// AccordionItem: self-contained item with trigger + content.
// Manages its own open/close state. Accepts:
//   trigger     - label text for the clickable header
//   defaultOpen - initial open state (default false)
//   disabled    - disables toggle
//   value       - identifier for external querying
//   children    - collapsible content
public struct AccordionItemProps {
    // identifier for external querying (empty when absent)
    @optional var value : std::string_view
    // the clickable header label (text); children are the collapsible content
    @optional var trigger : std::string_view
    // initial open state
    @optional var defaultOpen : bool
    // disables toggling
    @optional var disabled : bool
    // internal: set by Accordion so the item can find its group context and key
    var __accName : std::string_view = ""
    var __accIndex : int = -1
}

public #universal AccordionItem(props : AccordionItemProps) {
    var accordion_item = style {
        border-bottom: 1px solid hsl(var(--border));
    }
    var accordion_trigger = style {
        display: flex;
        align-items: center;
        justify-content: space-between;
        width: 100%;
        padding: 1rem 0;
        font-size: 0.9375rem;
        font-weight: 600;
        text-align: left;
        color: hsl(var(--foreground));
        background: transparent;
        border: 0;
        cursor: pointer;
        line-height: 1.5;
        transition: color 0.15s ease;
        &:hover {
            text-decoration: underline;
        }
        &:focus-visible {
            outline: 2px solid hsl(var(--ring));
            outline-offset: 2px;
            border-radius: var(--radius);
        }
        &[disabled] {
            cursor: not-allowed;
            opacity: 0.5;
            pointer-events: none;
        }
    }
    var accordion_icon = style {
        width: 1rem;
        height: 1rem;
        flex-shrink: 0;
        color: hsl(var(--muted-foreground));
        transition: transform 0.2s ease;
        transform: rotate(0deg);
    }
    var accordion_content = style {
        overflow: hidden;
        font-size: 0.875rem;
        color: hsl(var(--muted-foreground));
        [data-state="open"] & {
            animation: accordion-down 0.2s ease-out;
        }
        [data-state="closed"] & {
            animation: accordion-up 0.2s ease-out;
        }
    }
    var accordion_content_inner = style {
        padding: 0 0 1rem 0;
    }
    state open = props.defaultOpen ? true : false
    var disabled = props.disabled || false
    var itemValue = props.value || ""
    const ctx = useContext("acc-" + (props.__accName || "default"))
    var myKey = "" + props.__accIndex
    // Effective openness: single mode follows the group's key (an unset key
    // keeps this item's own defaultOpen), multiple mode owns its state.
    var isOpen = ctx.mode == "single" ? (ctx.value != "" && ctx.value != null ? ctx.value == myKey : open) : open
    var baseId = ctx.baseId || ""
    var triggerId = baseId != "" ? baseId + "-trigger-" + props.__accIndex : null
    var contentId = baseId != "" ? baseId + "-panel-" + props.__accIndex : null
    var toggle = () => {
        if(disabled) { return }
        if(ctx.mode == "single" && ctx.write) {
            if(isOpen) {
                ctx.write("")
                open = false
            } else {
                ctx.write(myKey)
                open = true
            }
        } else {
            open = !open
        }
    }
    var chevronSvg = '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="m6 9 6 6 6-6"/></svg>'
    return <div {...props} class={accordion_item} data-state={isOpen ? "open" : "closed"} data-value={itemValue} data-disabled={disabled ? "true" : "false"}>
        <button type="button" id={triggerId} aria-controls={contentId} class={"chx-accordion-trigger " + accordion_trigger} onClick={toggle} disabled={disabled} aria-expanded={isOpen ? "true" : "false"} data-accordion-trigger="true">
            <span>{props.trigger || ""}</span>
            <span class={"chx-accordion-icon " + accordion_icon} style={isOpen ? "transform:rotate(180deg)" : ""}>
                <svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="m6 9 6 6 6-6"/></svg>
            </span>
        </button>
        <div id={contentId} aria-labelledby={triggerId} class={accordion_content} style={isOpen ? "" : "display:none;"} data-accordion-content="true" role="region">
            <div class={accordion_content_inner}>{props.children}</div>
        </div>
    </div>
}

// Standalone AccordionTrigger: styled clickable header (no state).
// Use inside AccordionItem for composition, or standalone for custom layouts.
public #universal AccordionTrigger(props : SlotProps) {
    var accordion_trigger = style {
        display: flex;
        align-items: center;
        justify-content: space-between;
        width: 100%;
        padding: 1rem 0;
        font-size: 0.9375rem;
        font-weight: 600;
        text-align: left;
        color: hsl(var(--foreground));
        background: transparent;
        border: 0;
        cursor: pointer;
        line-height: 1.5;
        transition: color 0.15s ease;
        &:hover {
            text-decoration: underline;
        }
        &:focus-visible {
            outline: 2px solid hsl(var(--ring));
            outline-offset: 2px;
            border-radius: var(--radius);
        }
        &[disabled] {
            cursor: not-allowed;
            opacity: 0.5;
            pointer-events: none;
        }
    }
    var accordion_icon = style {
        width: 1rem;
        height: 1rem;
        flex-shrink: 0;
        color: hsl(var(--muted-foreground));
        transition: transform 0.2s ease;
        transform: rotate(0deg);
    }
    return <button type="button" class={"chx-accordion-trigger " + accordion_trigger} data-accordion-trigger="true">
        {props.children}
        <span class={"chx-accordion-icon " + accordion_icon}>
            <svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="m6 9 6 6 6-6"/></svg>
        </span>
    </button>
}

// Standalone AccordionContent: collapsible content panel (no state).
public #universal AccordionContent(props : SlotProps) {
    var accordion_content = style {
        overflow: hidden;
        font-size: 0.875rem;
        color: hsl(var(--muted-foreground));
        [data-state="open"] & {
            animation: accordion-down 0.2s ease-out;
        }
        [data-state="closed"] & {
            animation: accordion-up 0.2s ease-out;
        }
    }
    var accordion_content_inner = style {
        padding: 0 0 1rem 0;
    }
    return <div class={accordion_content} role="region">
        <div class={accordion_content_inner}>{props.children}</div>
    </div>
}

// Shadcn-style Tabs with variant/orientation support.
// Modes:
// 1. Declarative (shadcn): <Tabs defaultValue="acc"><TabList><Tab value="acc">...</Tab></TabList><TabContent value="acc">...</TabContent></Tabs>
// 2. Array mode: <Tabs tabs={[...]} panels={[...]} defaultIndex={0} />
// 3. Fallback: <Tabs><TabList>...</TabList><TabPanel>...</TabPanel></Tabs>
// Variant: "line" (default) | "pills"
// Orientation: "horizontal" (default) | "vertical"
public struct TabsProps {
    // array mode: tab labels and their panels, in display order. Absent in
    // children mode (`<Tabs><TabList>…</TabList><TabPanel>…</TabPanel></Tabs>`).
    @optional var tabs : []std::string
    @optional var panels : []std::string
    // initial active index (defaultIndex wins over defaultValue)
    @optional var defaultIndex : int
    // declarative-mode initial selection, by tab value
    @optional var defaultValue : std::string_view
    // "line" | "pills"
    @optional var variant : std::string_view
    // "horizontal" | "vertical"
    @optional var orientation : std::string_view
    @optional var disabled : bool
    // context key disambiguator for declarative Tab/TabPanel children
    @optional var name : std::string_view
}

public #universal Tabs(props : TabsProps) {
    var tabs = style {
        display: grid;
        gap: 1rem;
        &[data-orientation="vertical"] {
            grid-template-columns: auto 1fr;
            gap: 0;
        }
    }
    var tab_list = style {
        display: inline-flex;
        align-items: center;
        gap: 0;
        border-bottom: 1px solid hsl(var(--border));
        &[data-variant="line"] {
            border-bottom: 1px solid hsl(var(--border));
        }
        &[data-variant="pills"] {
            gap: 0.25rem;
            padding: 0.25rem;
            border: 1px solid hsl(var(--border));
            border-radius: 999px;
            background: hsl(var(--background));
            border-bottom: 1px solid hsl(var(--border));
        }
        &[data-orientation="vertical"] {
            flex-direction: column;
            border-bottom: none;
            border-right: 1px solid hsl(var(--border));
            align-items: stretch;
            &[data-variant="pills"] {
                border-right: none;
                border-bottom: none;
            }
        }
    }
    var tab = style {
        border: 0;
        padding: 0.65rem 1rem;
        background: transparent;
        color: hsl(var(--muted-foreground));
        font-weight: 500;
        font-size: 0.875rem;
        cursor: pointer;
        border-bottom: 2px solid transparent;
        margin-bottom: -1px;
        transition: color 0.15s ease, border-color 0.15s ease;
        white-space: nowrap;
        &:hover {
            color: hsl(var(--foreground));
        }
        &:focus-visible {
            outline: 2px solid hsl(var(--ring));
            outline-offset: -2px;
            border-radius: var(--radius) var(--radius) 0 0;
        }
        &[data-variant="pills"] {
            border-bottom: none;
            margin-bottom: 0;
            border-radius: 999px;
            padding: 0.5rem 0.9rem;
        }
        &[data-orientation="vertical"] {
            border-bottom: none;
            border-right: 2px solid transparent;
            margin-bottom: 0;
            margin-right: -1px;
            text-align: left;
            justify-content: flex-start;
            &[data-variant="pills"] {
                border-right: none;
                margin-right: 0;
            }
        }
        &[data-active="true"] {
            color: hsl(var(--foreground));
            border-bottom-color: hsl(var(--primary));
            font-weight: 600;
            &[data-variant="pills"] {
                background: hsl(var(--primary));
                color: hsl(var(--primary-foreground));
                border-bottom-color: transparent;
            }
            &[data-orientation="vertical"] {
                border-bottom-color: transparent;
                border-right-color: hsl(var(--primary));
                &[data-variant="pills"] {
                    border-right-color: transparent;
                }
            }
        }
        &[data-disabled="true"] {
            opacity: 0.5;
            cursor: not-allowed;
            pointer-events: none;
        }
    }
    var tab_panel = style {
        padding: 1rem 0;
        font-size: 0.875rem;
        line-height: 1.6;
        color: hsl(var(--foreground));
        &:focus-visible {
            outline: 2px solid hsl(var(--ring));
            outline-offset: 2px;
        }
    }
    state active = props.defaultIndex != null ? props.defaultIndex : 0
    // `defaultValue` names a tab: resolve it to its array position instead of
    // storing the string where an index is compared.
    if(props.defaultIndex == null && props.defaultValue != null && props.tabs) {
        var namedIndex = props.tabs.indexOf(props.defaultValue)
        if(namedIndex >= 0) { active = namedIndex }
    }
    var variant = props.variant || "line"
    var orientation = props.orientation || "horizontal"
    var disabled = props.disabled || false
    // A per-instance base id: two <Tabs> on one page used to share `tabs-tab-0`,
    // `tabs-panel-0`, … so every `aria-controls`/`aria-labelledby` pointed at the
    // first instance. Without an explicit `id`, the id is assigned after mount
    // (`$__uni_uid`) and the aria attributes are omitted until then — that keeps
    // SSR and the hydrating first render identical, and makes them unique.
    state uid = ""
    useEffect(() => {
        if(uid == "") { uid = window.$__uni_uid("tabs") }
    }, [])
    var baseId = props.id ? props.id : uid
    const tabListRef = useRef(null)

    var select = (val) => {
        if(disabled) { return }
        active = val
        if(props.onValueChange) { props.onValueChange(val) }
        if(props.onChange) { props.onChange(val) }
    }

    // Declarative children mode context: Tab/TabPanel resolve the selection
    // from here (instance-scoped, so unnamed Tabs instances never collide).
    const tabCtx = createContext("tabs-" + (props.name || "default"), 0)
    tabCtx.value = active
    tabCtx.write = (i) => { select(i) }
    // Root-dispatched Tab/TabPanel children may not link to this instance
    // through the mount stack; register the scoped entry process-wide so
    // their fallback lookup can find it (instance-chain wins where it links).
    useEffect(() => {
        window.$__uni_ctx["tabs-" + (props.name || "default")] = tabCtx
    }, [])
    if(!props.tabs && props.children && props.children.map) {
        var panelIndex = 0
        props.children = props.children.map((c) => {
            if(c && c.p && c.p.props) {
                c.p.props.__tabsName = props.name || "default"
                // Compare by function name: a component referenced as a value
                // keeps its source name only in the mangled JS function name
                // (`components_TabPanel`), not as a bare identifier. Match the
                // final name segment exactly so `TabPanelItem` is not a panel.
                const compName = c.p.comp && c.p.comp.name ? c.p.comp.name : ""
                const baseName = compName.split("__cgs__")[0].split("__cfg__")[0]
                if(baseName === "TabPanel" || baseName.endsWith("_TabPanel")) {
                    c.p.props.__tabIndex = panelIndex
                    panelIndex = panelIndex + 1
                }
            }
            return c
        })
    }

    // Keyboard navigation (WAI-ARIA tabs pattern)
    var handleTabKeyDown = (e) => {
        if(disabled) { return }
        if(!tabListRef.current) { return }
        const tabs = tabListRef.current.querySelectorAll("[role=tab]")
        if(tabs.length == 0) { return }
        var currentIndex = -1
        for(var t = 0; t < tabs.length; t++) {
            if(tabs[t] == document.activeElement) { currentIndex = t; break }
        }
        if(currentIndex < 0) { currentIndex = 0 }
        var next = currentIndex
        var isVertical = orientation == "vertical"
        var nextKey = isVertical ? "ArrowDown" : "ArrowRight"
        var prevKey = isVertical ? "ArrowUp" : "ArrowLeft"
        if(e.key == nextKey) {
            e.preventDefault()
            next = (currentIndex + 1) % tabs.length
        } else if(e.key == prevKey) {
            e.preventDefault()
            next = (currentIndex - 1 + tabs.length) % tabs.length
        } else if(e.key == "Home") {
            e.preventDefault()
            next = 0
        } else if(e.key == "End") {
            e.preventDefault()
            next = tabs.length - 1
        } else {
            return
        }
        tabs[next].focus()
        // Extract value from data-value attribute
        var tabValue = tabs[next].getAttribute("data-tab-value")
        if(tabValue != null) {
            select(tabValue)
        } else {
            select(next)
        }
    }

    // Array mode
    if(props.tabs) {
        return <div {...props} class={tabs} data-orientation={orientation}>
            <div ref={tabListRef} class={tab_list} data-variant={variant} data-orientation={orientation} role="tablist" aria-label={props.ariaLabel} aria-orientation={orientation} onKeyDown={handleTabKeyDown}>
                // The callback parameter must not be named `tab`: the tab button's
                // style class is the outer `var tab`, and a parameter of the same name
                // shadows it — the emitted `class={tab}` then used the *label*, so
                // every tab rendered as `class="Alpha"` and lost its styling.
                {props.tabs.map((label, i) => (
                    <button type="button" onClick={() => select(i)} disabled={disabled} data-tab-value={i} tabIndex={active == i ? 0 : -1} id={baseId != "" ? baseId + "-tab-" + i : null} aria-controls={baseId != "" ? baseId + "-panel-" + i : null} data-variant={variant} data-orientation={orientation} data-disabled={disabled ? "true" : "false"} data-active={active == i ? "true" : "false"} class={tab} role="tab" aria-selected={active == i ? "true" : "false"}>{label}</button>
                ))}
            </div>
            <div>
                {props.panels.map((panel, i) => (
                    <div role="tabpanel" id={baseId != "" ? baseId + "-panel-" + i : null} aria-labelledby={baseId != "" ? baseId + "-tab-" + i : null} class={tab_panel} style={active == i ? "" : "display:none;"} tabindex={0}>{panel}</div>
                ))}
            </div>
        </div>
    }

    // Fallback: plain wrapper
    return <div {...props} class={tabs} data-tabs-group={props.name || "default"} data-orientation={orientation}>{props.children}</div>
}

public #universal TabList(props : TabListProps) {
    var tab_list = style {
        display: inline-flex;
        align-items: center;
        gap: 0;
        border-bottom: 1px solid hsl(var(--border));
        &[data-variant="line"] {
            border-bottom: 1px solid hsl(var(--border));
        }
        &[data-variant="pills"] {
            gap: 0.25rem;
            padding: 0.25rem;
            border: 1px solid hsl(var(--border));
            border-radius: 999px;
            background: hsl(var(--background));
            border-bottom: 1px solid hsl(var(--border));
        }
        &[data-orientation="vertical"] {
            flex-direction: column;
            border-bottom: none;
            border-right: 1px solid hsl(var(--border));
            align-items: stretch;
            &[data-variant="pills"] {
                border-right: none;
                border-bottom: none;
            }
        }
    }
    var variant = props.variant || "line"
    var orientation = props.orientation || "horizontal"
    // Thread the Tabs context key and each Tab's index into the tab children.
    if(props.children && props.children.map) {
        props.children = props.children.map((c, i) => {
            if(c && c.p && c.p.props) {
                c.p.props.__tabsName = props.__tabsName || "default"
                c.p.props.__tabIndex = i
            }
            return c
        })
    }
    return <div {...props} data-variant={variant} data-orientation={orientation} class={tab_list} role="tablist" aria-orientation={orientation}>{props.children}</div>
}

public #universal Tab(props : TabProps) {
    var tab = style {
        border: 0;
        padding: 0.65rem 1rem;
        background: transparent;
        color: hsl(var(--muted-foreground));
        font-weight: 500;
        font-size: 0.875rem;
        cursor: pointer;
        border-bottom: 2px solid transparent;
        margin-bottom: -1px;
        transition: color 0.15s ease, border-color 0.15s ease;
        white-space: nowrap;
        &:hover {
            color: hsl(var(--foreground));
        }
        &:focus-visible {
            outline: 2px solid hsl(var(--ring));
            outline-offset: -2px;
            border-radius: var(--radius) var(--radius) 0 0;
        }
        &[data-variant="pills"] {
            border-bottom: none;
            margin-bottom: 0;
            border-radius: 999px;
            padding: 0.5rem 0.9rem;
        }
        &[data-orientation="vertical"] {
            border-bottom: none;
            border-right: 2px solid transparent;
            margin-bottom: 0;
            margin-right: -1px;
            text-align: left;
            justify-content: flex-start;
            &[data-variant="pills"] {
                border-right: none;
                margin-right: 0;
            }
        }
        &[data-active="true"] {
            color: hsl(var(--foreground));
            border-bottom-color: hsl(var(--primary));
            font-weight: 600;
            &[data-variant="pills"] {
                background: hsl(var(--primary));
                color: hsl(var(--primary-foreground));
                border-bottom-color: transparent;
            }
            &[data-orientation="vertical"] {
                border-bottom-color: transparent;
                border-right-color: hsl(var(--primary));
                &[data-variant="pills"] {
                    border-right-color: transparent;
                }
            }
        }
        &[data-disabled="true"] {
            opacity: 0.5;
            cursor: not-allowed;
            pointer-events: none;
        }
    }
    var disabled = props.disabled || false
    const tabRef = useRef(null)
    state groupName = ""
    state resolvedIndex = -1
    useEffect(() => {
        // Root-dispatched children never received the Tabs threading (they
        // arrive as an HTML blob): recover group key and index from the DOM.
        if(tabRef.current && tabRef.current.closest) {
            var g = tabRef.current.closest("[data-tabs-group]")
            if(g) {
                groupName = g.getAttribute("data-tabs-group")
                var tabs = g.querySelectorAll('[role="tab"]')
                for(var ti = 0; ti < tabs.length; ti++) {
                    if(tabs[ti] == tabRef.current) { resolvedIndex = ti }
                }
            }
        }
    }, [])
    const baseCtx = useContext("tabs-" + (props.__tabsName || groupName || "default"))
    // NOTE: the resolved entry lives in a ref, not state: `var ctx =
    // resolvedSignal || baseCtx` would become a computed signal and
    // `ctx.value` would then read the entry object itself. The tick state
    // only forces the re-render that picks the ref up.
    const resolvedCtxRef = useRef(null)
    state resolvedTick = 0
    const triesRef = useRef(0)
    useEffect(() => {
        if(resolvedCtxRef.current || baseCtx.write) { return }
        var attempt = () => {
            if(resolvedCtxRef.current) { return }
            var reg = window.$__uni_ctx["tabs-" + (props.__tabsName || groupName || "default")]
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
    var myIndex = props.__tabIndex >= 0 ? props.__tabIndex : resolvedIndex
    var selectedNow = resolvedTick >= 0 && ctx.write ? ctx.value == myIndex : props.selected
    var handleClick = () => {
        if(disabled) { return }
        var activeCtx = ctx.write ? ctx : window.$__uni_ctx["tabs-" + (props.__tabsName || groupName || "default")]
        var idx = myIndex
        if(idx < 0 && tabRef.current && tabRef.current.closest) {
            var g = tabRef.current.closest("[data-tabs-group]")
            if(g) {
                var tabs = g.querySelectorAll('[role="tab"]')
                for(var ti = 0; ti < tabs.length; ti++) {
                    if(tabs[ti] == tabRef.current) { idx = ti }
                }
            }
        }
        if(activeCtx && activeCtx.write && idx >= 0) { activeCtx.write(idx) }
    }
    return <button ref={tabRef} {...props} type="button" onClick={handleClick} data-disabled={disabled ? "true" : "false"} data-active={selectedNow ? "true" : "false"} data-variant={props.variant} data-orientation={props.orientation} class={tab} role="tab" aria-selected={selectedNow ? "true" : "false"} tabIndex={selectedNow ? 0 : -1} disabled={disabled}>{props.children}</button>
}

public #universal TabActive(props : TabActiveProps) {
    var tab = style {
        border: 0;
        padding: 0.65rem 1rem;
        background: transparent;
        color: hsl(var(--muted-foreground));
        font-weight: 500;
        font-size: 0.875rem;
        cursor: pointer;
        border-bottom: 2px solid transparent;
        margin-bottom: -1px;
        transition: color 0.15s ease, border-color 0.15s ease;
        white-space: nowrap;
        &:hover {
            color: hsl(var(--foreground));
        }
        &:focus-visible {
            outline: 2px solid hsl(var(--ring));
            outline-offset: -2px;
            border-radius: var(--radius) var(--radius) 0 0;
        }
        &[data-variant="pills"] {
            border-bottom: none;
            margin-bottom: 0;
            border-radius: 999px;
            padding: 0.5rem 0.9rem;
        }
        &[data-orientation="vertical"] {
            border-bottom: none;
            border-right: 2px solid transparent;
            margin-bottom: 0;
            margin-right: -1px;
            text-align: left;
            justify-content: flex-start;
            &[data-variant="pills"] {
                border-right: none;
                margin-right: 0;
            }
        }
        &[data-active="true"] {
            color: hsl(var(--foreground));
            border-bottom-color: hsl(var(--primary));
            font-weight: 600;
            &[data-variant="pills"] {
                background: hsl(var(--primary));
                color: hsl(var(--primary-foreground));
                border-bottom-color: transparent;
            }
            &[data-orientation="vertical"] {
                border-bottom-color: transparent;
                border-right-color: hsl(var(--primary));
                &[data-variant="pills"] {
                    border-right-color: transparent;
                }
            }
        }
        &[data-disabled="true"] {
            opacity: 0.5;
            cursor: not-allowed;
            pointer-events: none;
        }
    }
    return <button {...props} type="button" data-active="true" data-variant={props.variant} data-orientation={props.orientation} class={tab} role="tab" aria-selected="true" tabIndex={0}>{props.children}</button>
}

public #universal TabPanel(props : SlotProps) {
    var tab_panel = style {
        padding: 1rem 0;
        font-size: 0.875rem;
        line-height: 1.6;
        color: hsl(var(--foreground));
        &:focus-visible {
            outline: 2px solid hsl(var(--ring));
            outline-offset: 2px;
        }
    }
    const panelRef = useRef(null)
    state groupName = ""
    state resolvedIndex = -1
    useEffect(() => {
        if(panelRef.current && panelRef.current.closest) {
            var g = panelRef.current.closest("[data-tabs-group]")
            if(g) {
                groupName = g.getAttribute("data-tabs-group")
                var panels = g.querySelectorAll('[role="tabpanel"]')
                for(var pi = 0; pi < panels.length; pi++) {
                    if(panels[pi] == panelRef.current) { resolvedIndex = pi }
                }
            }
        }
    }, [])
    const baseCtx = useContext("tabs-" + (props.__tabsName || groupName || "default"))
    // Ref (not state) for the resolved entry: a state-derived `ctx` would
    // become a computed signal and `ctx.value` would read the entry itself.
    const resolvedCtxRef = useRef(null)
    state resolvedTick = 0
    const triesRef = useRef(0)
    useEffect(() => {
        if(resolvedCtxRef.current || baseCtx.write) { return }
        var attempt = () => {
            if(resolvedCtxRef.current) { return }
            var reg = window.$__uni_ctx["tabs-" + (props.__tabsName || groupName || "default")]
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
    var myPanelIndex = props.__tabIndex != null ? props.__tabIndex : resolvedIndex
    var panelVisible = resolvedTick >= 0 && ctx.write ? ctx.value == myPanelIndex : true
    return <div ref={panelRef} {...props} class={tab_panel} role="tabpanel" tabindex={0} style={panelVisible ? "" : "display:none;"}>{props.children}</div>
}

// Pagination in two modes:
// - `pages` array + optional `defaultPage`: the component owns the current
//   page state, renders prev/next controls and the page buttons. The boundary
//   arrows disable at the first/last page. `prevLabel`/`nextLabel` (default
//   "‹"/"›") override the arrows; `onChange` fires with the new page.
// - Otherwise it degrades to the plain styled wrapper for explicit
//   <PageItem>/<PageItemActive> children.
public struct PaginationProps {
    // the page numbers to render; absent renders children instead
    @optional var pages : []int
    // initial page (1 when absent)
    @optional var defaultPage : int
    // the prev/next button labels ("‹" / "›" when absent)
    @optional var prevLabel : std::string_view
    @optional var nextLabel : std::string_view
}

public #universal Pagination(props : PaginationProps) {
    var pagination = style {
        display: inline-flex;
        align-items: center;
        gap: 0.55rem;
        flex-wrap: wrap;
    }
    var pagination_item = style {
        min-width: 2.4rem;
        height: 2.4rem;
        display: inline-flex;
        align-items: center;
        justify-content: center;
        padding: 0 0.85rem;
        border-radius: 999px;
        border: 1px solid hsl(var(--border));
        background: hsl(var(--background));
        color: hsl(var(--foreground));
        text-decoration: none;
        font-weight: 600;
    }
    state current = props.defaultPage ? props.defaultPage : 1
    if(props.pages) {
        var prevLabel = props.prevLabel || "‹"
        var nextLabel = props.nextLabel || "›"
        // Navigation is by position in `pages`, not arithmetic on the page
        // number: sparse lists ([10, 20, 30]) move 10 -> 20 -> 30.
        var idxRaw = props.pages.indexOf(current)
        var idx = idxRaw < 0 ? 0 : idxRaw
        var goPrev = () => {
            if(idx > 0) {
                current = props.pages[idx - 1]
                if(props.onChange) { props.onChange(current) }
            }
        }
        var goNext = () => {
            if(idx >= 0 && idx < props.pages.length - 1) {
                current = props.pages[idx + 1]
                if(props.onChange) { props.onChange(current) }
            }
        }
        var goTo = (p) => {
            current = p
            if(props.onChange) { props.onChange(p) }
        }
        return <nav {...props} class={pagination}>
            <button type="button" onClick={goPrev} disabled={idx <= 0} class={pagination_item} aria-label="Previous page">{prevLabel}</button>
            {props.pages.map(p => (
                <button type="button" onClick={() => goTo(p)} class={pagination_item} style={current == p ? "background:hsl(var(--primary));color:hsl(var(--primary-foreground));border-color:transparent;" : ""} aria-current={current == p ? "page" : null}>{p}</button>
            ))}
            <button type="button" onClick={goNext} disabled={idx >= props.pages.length - 1} class={pagination_item} aria-label="Next page">{nextLabel}</button>
        </nav>
    }
    return <nav {...props} class={pagination}>{props.children}</nav>
}

public #universal PageItem(props : SlotProps) {
    var pagination_item = style {
        min-width: 2.4rem;
        height: 2.4rem;
        display: inline-flex;
        align-items: center;
        justify-content: center;
        padding: 0 0.85rem;
        border-radius: 999px;
        border: 1px solid hsl(var(--border));
        background: hsl(var(--background));
        color: hsl(var(--foreground));
        text-decoration: none;
        font-weight: 600;
    }
    return <a {...props} class={pagination_item}>{props.children}</a>
}

public #universal PageItemActive(props : SlotProps) {
    var pagination_active = style {
        background: hsl(var(--primary));
        color: hsl(var(--primary-foreground));
        border-color: transparent;
    }
    return <PageItem {...props} class={pagination_active}>{props.children}</PageItem>
}

public #universal List(props : SlotProps) {
    var list = style {
        margin: 0;
        padding: 0;
        list-style: none;
        display: grid;
        gap: 0.55rem;
    }
    return <ul {...props} class={list}>{props.children}</ul>
}

public #universal ListItem(props : SlotProps) {
    var list_item = style {
        padding: 0.85rem 1rem;
        border: 1px solid hsl(var(--border));
        border-radius: 12px;
        background: hsl(var(--background));
        color: hsl(var(--foreground));
    }
    return <li {...props} class={list_item}>{props.children}</li>
}

public #universal Table(props : SlotProps) {
    var table = style {
        width: 100%;
        border-collapse: separate;
        border-spacing: 0;
        overflow: hidden;
        border-radius: 14px;
        border: 1px solid hsl(var(--border));
        background: hsl(var(--background));
    }
    return <table {...props} class={table}>{props.children}</table>
}

public #universal TableHeadCell(props : SlotProps) {
    var table_head_cell = style {
        padding: 0.85rem 1rem;
        text-align: left;
        background: hsl(var(--muted));
        color: hsl(var(--foreground));
        font-size: 0.82rem;
        text-transform: uppercase;
        letter-spacing: 0.05em;
        border-bottom: 1px solid hsl(var(--border));
    }
    return <th {...props} class={table_head_cell}>{props.children}</th>
}

public #universal TableCell(props : SlotProps) {
    var table_cell = style {
        padding: 0.9rem 1rem;
        color: hsl(var(--foreground));
        border-bottom: 1px solid hsl(var(--border));
    }
    return <td {...props} class={table_cell}>{props.children}</td>
}
