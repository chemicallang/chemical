// Typed props (Phase 2). `Select` used to stay untyped because `options` was an
// array and `value`/`defaultValue` are the controlled-vs-uncontrolled axis; an
// inline array literal is a valid `[]T` value, so `options` is `[]std::string` and
// the axis props are `@optional`. Only the "string or array" union in `ToggleGroup`
// is still out of reach.
//
// Every field is `@optional` on purpose: the root spreads `{...props}` onto its div,
// so a declared default would be injected into the SSR attributes and leak there
// (`size="default"`), and a default value would also make the prop look supplied in
// the client payload. The body's `props.x || fallback` is the single source of the
// default, on both SSR and the client.
public struct SelectProps {
    // options mode: the option labels, in display order. Absent in children mode
    // (`<Select><SelectItem/></Select>`), which is why it is `@optional`.
    @optional var options : []std::string
    @optional var placeholder : std::string_view
    // "sm" | "default" | "lg"
    @optional var size : std::string_view
    @optional var disabled : bool
    // uncontrolled initial selection
    @optional var defaultValue : std::string_view
    // controlled selection; absent means the component owns the state
    @optional var value : std::string_view
    @optional var ariaLabel : std::string_view
}

public struct SelectItemProps {
    var selected : bool = false
    // the value this option contributes to the select
    var value : std::string_view = ""
}

// Shadcn-style Select: a custom dropdown listbox (no native <select>).
//
// Two modes:
//
// 1. Options mode (stateful):
//      <Select options={["a", "b"]} defaultValue="a" onValueChange={...} placeholder="Pick one" />
//    The group owns selection + open state; `value` switches to controlled
//    mode, `onValueChange` fires with the selected string.
//
// 2. Children mode: wrap explicit <SelectItem value="...">Label</SelectItem>
//    children (or plain <option> elements). Selection is read from the clicked
//    item's `data-select-value` attribute, so custom labels work.
//
// The trigger button shows the current value (or `placeholder`); the listbox
// opens below, closes on outside click or Escape. `disabled` locks it,
// `size` mirrors the Input sizes, and `className` merges with the trigger.

public #universal Select(props : SelectProps) {
    var select_trigger = style {
        display: inline-flex;
        align-items: center;
        justify-content: space-between;
        gap: 0.5rem;
        width: 100%;
        height: 2.5rem;
        padding: 0 0.9rem;
        border-radius: calc(var(--radius) - 2px);
        border: 1px solid hsl(var(--input));
        background: hsl(var(--background));
        color: hsl(var(--foreground));
        font-size: 0.875rem;
        text-align: left;
        cursor: pointer;
        user-select: none;
        transition: border-color 0.15s ease, box-shadow 0.15s ease;
        &:hover {
            border-color: hsl(var(--input) / 0.8);
        }
        &:focus-visible,
        &[data-open="true"] {
            border-color: hsl(var(--ring));
            box-shadow: 0 0 0 3px hsl(var(--ring) / 0.22);
            outline: none;
        }
        &:disabled {
            opacity: 0.55;
            cursor: not-allowed;
        }
        &[data-size="sm"] {
            height: 2.25rem;
            padding: 0 0.75rem;
            font-size: 0.8125rem;
        }
        &[data-size="lg"] {
            height: 2.75rem;
            padding: 0 1rem;
            font-size: 1rem;
        }
        .chx-select-value {
            overflow: hidden;
            text-overflow: ellipsis;
            white-space: nowrap;
            flex: 1;
            min-width: 0;
        }
        .chx-select-placeholder {
            color: hsl(var(--muted-foreground));
        }
        .chx-select-chevron {
            color: hsl(var(--muted-foreground));
            font-size: 0.65rem;
            flex-shrink: 0;
            transition: transform 0.2s var(--ease);
        }
        &[data-open="true"] .chx-select-chevron {
            transform: rotate(180deg);
        }
    }
    // The menu is rendered through createPortal into document.body and positioned
    // by $__uni_floating (fixed coords from the trigger's rect), so it escapes
    // overflow: hidden / transform ancestors. Visibility is driven by the
    // data-open attribute (not inline style, which would wipe the positioning).
    var select_menu = style {
        position: fixed;
        top: 0;
        left: 0;
        min-width: 100%;
        z-index: 20;
        display: none;
        gap: 0.125rem;
        padding: 0.375rem;
        border-radius: var(--radius-md);
        border: 1px solid hsl(var(--border));
        background: hsl(var(--popover));
        color: hsl(var(--popover-foreground));
        box-shadow: var(--shadow-lg);
        max-height: 16rem;
        overflow-y: auto;
        animation: chx-slide-down 0.15s var(--ease);
        &[data-open="true"] {
            display: grid;
        }
    }
    var select_item = style {
        display: flex;
        align-items: center;
        gap: 0.5rem;
        width: 100%;
        padding: 0.5rem 0.65rem;
        border-radius: calc(var(--radius) - 4px);
        border: none;
        background: transparent;
        color: hsl(var(--popover-foreground));
        font-size: 0.875rem;
        text-align: left;
        cursor: pointer;
        user-select: none;
        transition: background-color 0.12s ease, color 0.12s ease;
        &:hover {
            background: hsl(var(--accent));
            color: hsl(var(--accent-foreground));
        }
        &[data-selected="true"] {
            background: hsl(var(--accent));
            color: hsl(var(--accent-foreground));
            font-weight: 600;
        }
        &[data-highlighted="true"] {
            background: hsl(var(--accent));
            color: hsl(var(--accent-foreground));
            outline: 2px solid hsl(var(--ring) / 0.6);
            outline-offset: -2px;
        }
        &:focus-visible {
            outline: 2px solid hsl(var(--ring));
            outline-offset: -2px;
        }
    }
    state open = false
    // Per-instance id base for the listbox wiring: a hardcoded `chx-select-listbox`
    // meant two <Select>s on one page shared it, so the second trigger's
    // `aria-controls`/`aria-activedescendant` pointed at the first menu's options.
    // Assigned after mount (`$__uni_uid`) — SSR emits no ids, the hydrating first
    // render matches it, then one id per instance is filled in.
    state uid = ""
    useEffect(() => {
        if(uid == "") { uid = window.$__uni_uid("chx-select") }
    }, [])
    state selected = props.defaultValue || ""
    // Children-mode label for the clicked/entered item (its value differs
    // from its text); empty in options mode, where value == label.
    state selectedLabel = ""
    state highlight = 0
    state typed = ""
    const triggerRef = useRef(null)
    const menuRef = useRef(null)
    const typeaheadRef = useRef(null)
    var current = props.value != null ? props.value : selected
    var disabled = props.disabled || false
    var size = props.size || "default"
    var select = (v) => {
        if(props.value != null) {
            if(props.onValueChange) { props.onValueChange(v) }
            if(props.onChange) { props.onChange(v) }
        } else {
            selected = v
            if(props.onValueChange) { props.onValueChange(v) }
            if(props.onChange) { props.onChange(v) }
        }
        open = false
    }
    var toggle = () => {
        if(disabled) {
            return
        }
        open = !open
        if(open) {
            // Opened: start highlight on the current value (or first option).
            highlight = 0
            if(props.options) {
                for(var i = 0; i < props.options.length; i++) {
                    if(props.options[i] == current) {
                        highlight = i
                        break
                    }
                }
            }
        }
    }
    var close = () => {
        open = false
        typed = ""
    }
    // Keyboard navigation (WAI-ARIA combobox/listbox pattern):
    // ArrowDown/ArrowUp move the highlight, Home/End jump to the ends,
    // Enter selects the highlighted option, printable keys typeahead-search.
    // When closed, ArrowDown/ArrowUp/Enter/Space open the listbox.
    // Option count in both modes: the options array, or the rendered
    // [data-select-value] items in children mode.
    var itemCount = () => {
        if(props.options) { return props.options.length }
        if(menuRef.current) { return menuRef.current.querySelectorAll("[data-select-value]").length }
        return 0
    }
    var moveHighlight = (delta) => {
        var count = itemCount()
        if(count == 0) {
            return
        }
        var next = highlight + delta
        if(next < 0) { next = count - 1 }
        if(next >= count) { next = 0 }
        highlight = next
    }
    var handleTriggerKeyDown = (e) => {
        if(disabled) {
            return
        }
        if(!open) {
            if(e.key == "ArrowDown" || e.key == "ArrowUp" || e.key == "Enter" || e.key == " " || e.key == "Spacebar") {
                e.preventDefault()
                toggle()
            }
            return
        }
        if(e.key == "ArrowDown") {
            e.preventDefault()
            moveHighlight(1)
        } else if(e.key == "ArrowUp") {
            e.preventDefault()
            moveHighlight(-1)
        } else if(e.key == "Home") {
            e.preventDefault()
            highlight = 0
        } else if(e.key == "End") {
            e.preventDefault()
            var endCount = itemCount()
            if(endCount > 0) { highlight = endCount - 1 }
        } else if(e.key == "Enter") {
            e.preventDefault()
            if(props.options && props.options[highlight] != null) {
                select(props.options[highlight])
            } else if(!props.options && menuRef.current) {
                var navItems = menuRef.current.querySelectorAll("[data-select-value]")
                if(navItems[highlight]) {
                    selectedLabel = navItems[highlight].textContent.trim()
                    select(navItems[highlight].getAttribute("data-select-value"))
                }
            }
        } else if(e.key == "Escape") {
            close()
        } else if(e.key.length == 1) {
            // Typeahead: accumulate printable chars, reset after 500ms.
            var newTyped = typed + e.key
            typed = newTyped
            if(typeaheadRef.current) {
                clearTimeout(typeaheadRef.current)
            }
            typeaheadRef.current = setTimeout(() => { typed = "" }, 500)
            if(props.options) {
                var lower = newTyped.toLowerCase()
                for(var j = 0; j < props.options.length; j++) {
                    if(props.options[j].toLowerCase().startsWith(lower)) {
                        highlight = j
                        break
                    }
                }
            } else if(menuRef.current) {
                var typeItems = menuRef.current.querySelectorAll("[data-select-value]")
                var lower2 = newTyped.toLowerCase()
                for(var j2 = 0; j2 < typeItems.length; j2++) {
                    if(typeItems[j2].textContent.trim().toLowerCase().startsWith(lower2)) {
                        highlight = j2
                        break
                    }
                }
            }
        }
    }
    useEffect(() => {
        const handler = (e) => {
            if(e.key === "Escape") {
                close()
            }
        }
        document.addEventListener("keydown", handler)
        return () => document.removeEventListener("keydown", handler)
    }, [])
    // The menu lives in document.body (createPortal). Position it under the
    // trigger with fixed coordinates, re-measured on scroll/resize, so it stays
    // anchored even inside overflow: hidden / transform ancestors.
    useEffect(() => {
        if(!open || !triggerRef.current || !menuRef.current) {
            return () => {}
        }
        return window.$__uni_floating(triggerRef.current, menuRef.current, { gap: 6 })
    }, [open])
    // Keep the highlighted option in view while navigating with the keyboard.
    useEffect(() => {
        if(!open || !menuRef.current) {
            return
        }
        const items = menuRef.current.querySelectorAll("[data-select-value]")
        if(highlight >= 0 && highlight < items.length) {
            items[highlight].scrollIntoView({ block: "nearest" })
        }
    }, [open, highlight])
    // Delegated selection: read the clicked item's data-select-value.
    var handleMenuClick = (e) => {
        var item = e.target.closest("[data-select-value]")
        if(item) {
            selectedLabel = item.textContent.trim()
            select(item.getAttribute("data-select-value"))
        }
    }
    var classes = props.class || ""
    if(props.className) { classes = props.className }
    var placeholder = props.placeholder || "Select..."
    // `props.id` (implicit) makes the wiring predictable for callers; otherwise the
    // post-mount uid is used.
    var baseId = props.id ? props.id : uid
    return <div {...props} class={classes} style="position:relative;display:inline-block;width:100%;">
        <div onClick={close} style={open ? "position:fixed;inset:0;z-index:10;" : "display:none;"}></div>
        <button ref={triggerRef} type="button" disabled={disabled} onClick={toggle} onKeyDown={handleTriggerKeyDown} data-open={open ? "true" : "false"} data-size={size} class={select_trigger} aria-haspopup="listbox" aria-expanded={open ? "true" : "false"} aria-controls={baseId != "" ? baseId + "-listbox" : null} aria-activedescendant={baseId != "" && open && props.options && props.options[highlight] != null ? baseId + "-opt-" + highlight : null} aria-label={props.ariaLabel || placeholder}>
            <span class={current != "" ? "chx-select-value" : "chx-select-value chx-select-placeholder"}>{current ? (selectedLabel || current) : placeholder}</span>
            <span class="chx-select-chevron">▾</span>
        </button>
        {createPortal(
            <div ref={menuRef} class={select_menu} data-open={open ? "true" : "false"} role="listbox" id={baseId != "" ? baseId + "-listbox" : null} onClick={handleMenuClick}>
                {props.options ? props.options.map((opt, i) => (
                    <button type="button" role="option" id={baseId != "" ? baseId + "-opt-" + i : null} aria-selected={current == opt ? "true" : "false"} data-select-value={opt} data-selected={current == opt ? "true" : "false"} data-highlighted={highlight == i ? "true" : "false"} class={select_item}>{opt}</button>
                )) : props.children}
            </div>
        )}
    </div>
}

public #universal SelectItem(props : SelectItemProps) {
    var select_item = style {
        display: flex;
        align-items: center;
        gap: 0.5rem;
        width: 100%;
        padding: 0.5rem 0.65rem;
        border-radius: calc(var(--radius) - 4px);
        border: none;
        background: transparent;
        color: hsl(var(--popover-foreground));
        font-size: 0.875rem;
        text-align: left;
        cursor: pointer;
        user-select: none;
        transition: background-color 0.12s ease, color 0.12s ease;
        &:hover {
            background: hsl(var(--accent));
            color: hsl(var(--accent-foreground));
        }
        &[data-selected="true"] {
            background: hsl(var(--accent));
            color: hsl(var(--accent-foreground));
            font-weight: 600;
        }
        &[data-highlighted="true"] {
            background: hsl(var(--accent));
            color: hsl(var(--accent-foreground));
            outline: 2px solid hsl(var(--ring) / 0.6);
            outline-offset: -2px;
        }
        &:focus-visible {
            outline: 2px solid hsl(var(--ring));
            outline-offset: -2px;
        }
    }
    var classes = props.class || ""
    if(props.className) { classes = props.className }
    var selected = props.selected || false
    return <button type="button" role="option" aria-selected={selected ? "true" : "false"} data-select-value={props.value} data-selected={selected ? "true" : "false"} class={classes + " " + select_item}>{props.children}</button>
}
