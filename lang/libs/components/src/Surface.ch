// Typed props (Phase 2). Most of this file is structural slots that only accept
// `children` and the implicit class/aria/DOM attributes, so they take the shared
// `SlotProps` (declared in Input.ch). The stateful surfaces (Popover, Dialog,
// Tooltip, Dropdown) declare their real prop surface: every field is `@optional`
// because absence is meaningful here — a controlled/uncontrolled axis prop
// (`open`, `visible`), an absent label, or a value the component substitutes with
// its own default in the body (`props.variant || "default"`). A default would be
// injected into the SSR attributes and the client payload, and these components
// spread `{...props}` onto DOM elements, so a default would also leak a
// non-DOM attribute into the markup.

public #universal Paper(props : SlotProps) {
    var paper = style {
        background: linear-gradient(180deg, rgba(255, 255, 255, 0.03), transparent 55%), hsl(var(--background));
        border: 1px solid hsl(var(--border));
        border-radius: var(--radius);
        box-shadow: var(--shadow);
        padding: 1.25rem;
    }
    return <section {...props} class={paper}>{props.children}</section>
}

public #universal AppBar(props : SlotProps) {
    var appbar = style {
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: 1rem;
        padding: 0.9rem 1.15rem;
        border-radius: 18px;
        border: 1px solid hsl(var(--border));
        background: rgba(15, 23, 42, 0.04);
        box-shadow: var(--shadow-sm);
    }
    return <header {...props} class={appbar}>{props.children}</header>
}

public #universal Drawer(props : SlotProps) {
    var drawer = style {
        width: 280px;
        max-width: 100%;
        display: grid;
        gap: 0.85rem;
        padding: 1.1rem;
        border: 1px solid hsl(var(--border));
        border-radius: var(--radius);
        background: hsl(var(--background));
        box-shadow: var(--shadow);
    }
    return <aside {...props} class={drawer}>{props.children}</aside>
}

public #universal Menu(props : SlotProps) {
    // Portaled into document.body and positioned fixed by $__uni_floating;
    // visibility is driven by data-open (inline style would wipe positioning).
    var menu = style {
        min-width: 220px;
        position: fixed;
        top: 0;
        left: 0;
        z-index: 20;
        display: none;
        gap: 0.35rem;
        padding: 0.55rem;
        border: 1px solid hsl(var(--border));
        border-radius: 14px;
        background: hsl(var(--background));
        box-shadow: var(--shadow);
        &[data-open="true"] {
            display: grid;
        }
    }
    return <div {...props} role="menu" class={menu}>{props.children}</div>
}

public #universal MenuItem(props : SlotProps) {
    var menu_item = style {
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: 0.75rem;
        padding: 0.7rem 0.85rem;
        border-radius: 10px;
        color: hsl(var(--foreground));
        text-decoration: none;
        transition: background 0.18s ease, color 0.18s ease;
        &:hover {
            background: hsl(var(--muted));
        }
    }
    return <a {...props} role="menuitem" tabindex={0} class={menu_item}>{props.children}</a>
}

// Shadcn-style Popover with trigger + content composition.
// Modes:
// 1. Trigger mode: <Popover trigger="Open"><PopoverHeader>...</PopoverHeader></Popover>
// 2. Simple mode: <Popover>content here</Popover>
// Props: `trigger` (text; a JSX trigger is not SSR-serialized), `open`/`defaultOpen`
// (the controlled/uncontrolled axis), the implicit `onClose`, and class.
public struct PopoverProps {
    // uncontrolled initial open state
    @optional var defaultOpen : bool
    // controlled open state; absent means the component owns it
    @optional var open : bool
    // the clickable trigger (text); children render inside the panel
    @optional var trigger : std::string_view
}

public #universal Popover(props : PopoverProps) {
    var popover = style {
        width: 280px;
        max-width: 100%;
        display: grid;
        gap: 0.55rem;
        padding: 0.9rem 1rem;
        border: 1px solid hsl(var(--border));
        border-radius: 14px;
        background: hsl(var(--background));
        box-shadow: var(--shadow);
        z-index: 50;
        animation: chx-slide-down 0.15s var(--ease);
    }
    state open = props.defaultOpen ? true : false
    // Controlled when `open` is passed; internal state can still force the
    // panel open when the parent provides no toggle callback (see toggle).
    var isOpen = props.open != null ? (props.open || open) : open
    const triggerRef = useRef(null)
    const contentRef = useRef(null)
    var close = () => {
        if(!isOpen) { return }
        open = false
        if(props.onClose) { props.onClose() }
    }
    var toggle = () => {
        if(props.open != null) {
            if(isOpen) {
                // Closing: onClose is the dismissal notification.
                open = false
                if(props.onClose) { props.onClose() }
            } else if(props.onToggle) {
                props.onToggle()
            } else if(props.onOpenChange) {
                props.onOpenChange(true)
            } else {
                // No way for the parent to open it: fall back to internal state.
                open = true
            }
        } else {
            open = !open
        }
    }
    useEffect(() => {
        const handler = (e) => { if(e.key === "Escape") { close() } }
        document.addEventListener("keydown", handler)
        return () => document.removeEventListener("keydown", handler)
    }, [])
    // Position the popover under the trigger using floating UI
    useEffect(() => {
        if(!isOpen || !triggerRef.current || !contentRef.current) { return () => {} }
        return window.$__uni_floating(triggerRef.current, contentRef.current, { gap: 8 })
    }, [isOpen])
    // Click outside to close
    useEffect(() => {
        if(!isOpen) { return () => {} }
        const handler = (e) => {
            if(contentRef.current && !contentRef.current.contains(e.target) && triggerRef.current && !triggerRef.current.contains(e.target)) {
                close()
            }
        }
        document.addEventListener("mousedown", handler)
        return () => document.removeEventListener("mousedown", handler)
    }, [isOpen])
    var classes = (props.className || props.class) || ""
    // Trigger mode
    if(props.trigger) {
        return <div style="position:relative;display:inline-block;">
            <button type="button" ref={triggerRef} onClick={toggle} onKeyDown={(e) => { if(e.key == "Enter") { e.preventDefault(); toggle() } }} style="font:inherit;background:none;border:none;padding:0;cursor:pointer;color:inherit;" aria-haspopup="dialog" aria-expanded={isOpen ? "true" : "false"}>{props.trigger}</button>
            {createPortal(
                <div ref={contentRef} class={popover} class={classes} style={isOpen ? "" : "display:none;"} role="dialog" aria-label={props.ariaLabel}>
                    {props.children}
                </div>
            )}
        </div>
    }
    // Simple mode (backward compat)
    return <div {...props} class={popover} class={classes}>{props.children}</div>
}

public #universal PopoverTrigger(props : SlotProps) {
    return <button {...props} type="button">{props.children}</button>
}

public #universal PopoverContent(props : SlotProps) {
    var popover = style {
        width: 280px;
        max-width: 100%;
        display: grid;
        gap: 0.55rem;
        padding: 0.9rem 1rem;
        border: 1px solid hsl(var(--border));
        border-radius: 14px;
        background: hsl(var(--background));
        box-shadow: var(--shadow);
        z-index: 50;
        animation: chx-slide-down 0.15s var(--ease);
    }
    return <div {...props} class={popover}>{props.children}</div>
}

public #universal PopoverHeader(props : SlotProps) {
    var popover_header = style {
        display: grid;
        gap: 0.125rem;
    }
    return <div {...props} class={popover_header}>{props.children}</div>
}

public #universal PopoverTitle(props : SlotProps) {
    var popover_title = style {
        font-size: 0.875rem;
        font-weight: 600;
        line-height: 1.25rem;
        color: hsl(var(--foreground));
        margin: 0;
    }
    return <h3 {...props} class={popover_title}>{props.children}</h3>
}

public #universal PopoverDescription(props : SlotProps) {
    var popover_desc = style {
        font-size: 0.8125rem;
        color: hsl(var(--muted-foreground));
        margin: 0;
    }
    return <p {...props} class={popover_desc}>{props.children}</p>
}

// Modal dialog in two modes (shadcn-style `open`/`onOpenChange`):
// - Controlled: pass `open={...}` + `onClose`; visibility tracks the prop
//   reactively, so parent state drives show/hide.
// - Uncontrolled: `defaultOpen` sets the initial (and SSR) state; backdrop
//   click and the Escape key dismiss via internal state.
// Both modes fire `props.onClose` on dismissal.
public struct DialogProps {
    // uncontrolled initial open state
    @optional var defaultOpen : bool
    // controlled open state; absent means the component owns it
    @optional var open : bool
    // forwarded to DialogContent: false hides the panel's close button
    @optional var showCloseButton : bool
    // inline style forwarded to DialogContent's panel
    @optional var contentStyle : std::string_view
}

public #universal Dialog(props : DialogProps) {
    var dialog_overlay = style {
        position: fixed;
        inset: 0;
        display: flex;
        align-items: center;
        justify-content: center;
        padding: 1.5rem;
        z-index: 50;
    }
    state open = props.defaultOpen ? true : false
    var isOpen = props.open != null ? props.open : open
    const contentRef = useRef(null)
    var close = () => {
        if(!isOpen) { return }
        open = false
        if(props.onClose) {
            props.onClose()
        }
    }
    // Escape dismisses only the topmost open dialog: each open dialog pushes
    // itself onto a document stack and only the stack top reacts.
    const dialogEntryRef = useRef(null)
    useEffect(() => {
        if(!isOpen) {
            return () => {}
        }
        if(!window.$__uni_dialog_stack) { window.$__uni_dialog_stack = [] }
        const entry = { close: close }
        dialogEntryRef.current = entry
        window.$__uni_dialog_stack.push(entry)
        const handler = (e) => {
            if(e.key === "Escape") {
                const stack = window.$__uni_dialog_stack
                if(stack.length > 0 && stack[stack.length - 1] === dialogEntryRef.current) {
                    close()
                }
            }
        }
        document.addEventListener("keydown", handler)
        return () => {
            document.removeEventListener("keydown", handler)
            const stack = window.$__uni_dialog_stack
            const at = stack.indexOf(entry)
            if(at >= 0) { stack.splice(at, 1) }
        }
    }, [isOpen])
    // Focus management (WAI-ARIA dialog pattern): on open, remember the
    // trigger, move focus to the first focusable element inside the dialog and
    // trap Tab/Shift+Tab within it. On close, restore focus to the trigger.
    useEffect(() => {
        if(!isOpen) {
            return () => {}
        }
        const dialogEl = contentRef.current
        if(!dialogEl) {
            return () => {}
        }
        const previouslyFocused = document.activeElement
        const focusables = () => {
            const all = dialogEl.querySelectorAll('button:not([disabled]), a[href], input:not([disabled]), select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])')
            var list = []
            for(var fi = 0; fi < all.length; fi++) {
                if(!all[fi].hasAttribute("data-uni-close")) { list.push(all[fi]) }
            }
            if(list.length == 0) { return all }
            return list
        }
        const firstEl = () => {
            const list = focusables()
            return list.length > 0 ? list[0] : null
        }
        const lastEl = () => {
            const list = focusables()
            return list.length > 0 ? list[list.length - 1] : null
        }
        const focusFirst = () => {
            const el = firstEl()
            if(el) { el.focus() }
        }
        const onKeyDown = (e) => {
            if(e.key !== "Tab") {
                return
            }
            const list = focusables()
            if(list.length === 0) {
                e.preventDefault()
                return
            }
            const active = document.activeElement
            if(e.shiftKey) {
                if(active === firstEl() || !dialogEl.contains(active)) {
                    e.preventDefault()
                    const last = lastEl()
                    if(last) { last.focus() }
                }
            } else {
                if(active === lastEl() || !dialogEl.contains(active)) {
                    e.preventDefault()
                    const first = firstEl()
                    if(first) { first.focus() }
                }
            }
        }
        document.addEventListener("keydown", onKeyDown)
        focusFirst()
        return () => {
            document.removeEventListener("keydown", onKeyDown)
            if(previouslyFocused && previouslyFocused.focus) {
                previouslyFocused.focus()
            }
        }
    }, [isOpen])
    // WAI-ARIA modal pattern: while the dialog is open the background becomes
    // inert (not focusable/clickable for AT and keyboard users). The modal flag
    // marks this portal as a modal overlay for the inert manager; the effect
    // re-scans on open/close (the overlay hides via display:none when closed).
    useEffect(() => {
        window.$__uni_inert_scan();
        return () => window.$__uni_inert_scan();
    }, [isOpen])
    // Expose the active dialog's dismiss handler so the built-in close button in
    // DialogContent (which is not passed onClose directly) can close the dialog.
    useEffect(() => {
        if(isOpen) {
            window.$__uni_dialog_close = close
            return () => { if(window.$__uni_dialog_close === close) { window.$__uni_dialog_close = null } }
        }
        return () => {}
    }, [isOpen])
    // The overlay renders into document.body via createPortal so position: fixed
    // is viewport-relative even inside transform/overflow ancestors (shadcn does
    // the same). SSR renders it inline; hydration moves it to body.
    return createPortal(
        <div {...props} class={dialog_overlay} style={isOpen ? "" : "display:none;"}>
            <DialogBackdrop onClick={close}></DialogBackdrop>
            <DialogContent ref={contentRef} role="dialog" aria-modal="true" aria-label={props.ariaLabel} showCloseButton={props.showCloseButton} style={props.contentStyle}>{props.children}</DialogContent>
        </div>,
        { modal: true }
    )
}

public #universal DialogBackdrop(props : SlotProps) {
    var dialog_backdrop = style {
        position: absolute;
        inset: 0;
        background: rgba(2, 6, 23, 0.62);
        backdrop-filter: blur(6px);
    }
    return <div {...props} class={dialog_backdrop}></div>
}

// DialogContent/Body split: `size` picks the panel width preset, `scrollable`
// keeps the panel's overflow hidden so an inner DialogBody scrolls.
public struct DialogContentProps {
    // "sm" | "default" | "lg"
    var size : std::string_view = "default"
    var scrollable : bool = false
    // the panel's own close button; false hides it for confirm-style dialogs
    var showCloseButton : bool = true
    // the close button calls props.onClose (an implicit `on*` prop) or
    // window.$__uni_dialog_close, whichever exists
}

public #universal DialogContent(props : DialogContentProps) {
    var dialog_content = style {
        width: 420px;
        max-width: 100%;
        max-height: calc(100vh - 3rem);
        position: relative;
        z-index: 1;
        border: 1px solid hsl(var(--border));
        border-radius: 20px;
        padding: 1.5rem;
        background: hsl(var(--background));
        box-shadow: var(--shadow-lg);
        color: hsl(var(--foreground));
        display: flex;
        flex-direction: column;
        &[data-size="sm"] { width: 360px; padding: 1.25rem; }
        &[data-size="lg"] { width: 540px; }
        &[data-scrollable="true"] {
            overflow: hidden;
        }
    }
    var dialog_close = style {
        position: absolute;
        top: 1rem;
        right: 1rem;
        display: inline-flex;
        align-items: center;
        justify-content: center;
        width: 1.5rem;
        height: 1.5rem;
        border-radius: 9999px;
        border: 0;
        background: transparent;
        color: hsl(var(--muted-foreground));
        cursor: pointer;
        padding: 0;
        transition: color 0.15s ease, background 0.15s ease;
        z-index: 1;
        &:hover {
            color: hsl(var(--foreground));
            background: hsl(var(--muted));
        }
        &:focus-visible {
            outline: 2px solid hsl(var(--ring));
            outline-offset: 2px;
        }
    }
    var showClose = props.showCloseButton != null ? props.showCloseButton : true
    var scrollable = props.scrollable || false
    var size = props.size || "default"
    var classes = (props.className || props.class) || ""
    return <div {...props} class={dialog_content} class={classes} data-size={size} data-scrollable={scrollable ? "true" : "false"}>
        {showClose ? <button type="button" data-uni-close="true" class={dialog_close} onClick={() => { if(window.$__uni_dialog_close) { window.$__uni_dialog_close() } else if(props.onClose) { props.onClose() } }} aria-label="Close"><svg width="15" height="15" viewBox="0 0 15 15" fill="none" xmlns="http://www.w3.org/2000/svg"><path d="M11.7816 4.03157C12.0062 3.80702 12.0062 3.44295 11.7816 3.2184C11.5571 2.99385 11.193 2.99385 10.9685 3.2184L7.50005 6.68682L4.03164 3.2184C3.80708 2.99385 3.44301 2.99385 3.21846 3.2184C2.99391 3.44295 2.99391 3.80702 3.21846 4.03157L6.68688 7.49999L3.21846 10.9684C2.99391 11.193 2.99391 11.557 3.21846 11.7816C3.44301 12.0061 3.80708 12.0061 4.03164 11.7816L7.50005 8.31316L10.9685 11.7816C11.193 12.0061 11.5571 12.0061 11.7816 11.7816C12.0062 11.557 12.0062 11.193 11.7816 10.9684L8.31322 7.49999L11.7816 4.03157Z" fill="currentColor" fill-rule="evenodd" clip-rule="evenodd"></path></svg></button> : null}
        {props.children}
    </div>
}

public #universal DialogHeader(props : SlotProps) {
    var dialog_header = style {
        display: grid;
        gap: 0.375rem;
        text-align: left;
        flex-shrink: 0;
    }
    return <div {...props} class={dialog_header}>{props.children}</div>
}

public #universal DialogTitle(props : SlotProps) {
    var dialog_title = style {
        font-size: 1.125rem;
        font-weight: 600;
        line-height: 1.5rem;
        margin: 0;
        color: hsl(var(--foreground));
    }
    var classes = (props.className || props.class) || ""
    return <h2 {...props} class={dialog_title} class={classes}>{props.children}</h2>
}

public #universal DialogDescription(props : SlotProps) {
    var dialog_desc = style {
        font-size: 0.875rem;
        color: hsl(var(--muted-foreground));
        margin: 0;
    }
    var classes = (props.className || props.class) || ""
    return <p {...props} class={dialog_desc} class={classes}>{props.children}</p>
}

public #universal DialogBody(props : SlotProps) {
    var dialog_body = style {
        overflow-y: auto;
        flex: 1;
        min-height: 0;
        padding: 1rem 0;
    }
    return <div {...props} class={dialog_body}>{props.children}</div>
}

public #universal DialogFooter(props : SlotProps) {
    var dialog_footer = style {
        display: flex;
        align-items: center;
        justify-content: flex-end;
        gap: 0.5rem;
        flex-shrink: 0;
        padding-top: 1rem;
    }
    var classes = (props.className || props.class) || ""
    return <div {...props} class={dialog_footer} class={classes}>{props.children}</div>
}

// Legacy alias
public #universal DialogActions(props : SlotProps) {
    return <DialogFooter {...props}>{props.children}</DialogFooter>
}

public #universal Snackbar(props : SlotProps) {
    var snackbar = style {
        display: inline-flex;
        align-items: center;
        gap: 0.8rem;
        padding: 0.85rem 1rem;
        border-radius: 999px;
        border: 1px solid hsl(var(--border));
        background: hsl(var(--background));
        color: hsl(var(--foreground));
        box-shadow: var(--shadow);
    }
    return <div {...props} role="status" class={snackbar}>{props.children}</div>
}

// Shadcn-style Tooltip: shows a tooltip bubble on hover/focus.
// Props:
//   content   the tooltip text (shadcn uses children on TooltipContent)
//   label     alias for content (backward compat)
//   side      "top" (default) | "bottom" | "left" | "right"
//   delay     hover delay in ms (default 200)
//   className merged with the generated style class
//   children  the trigger element
//
// TooltipProvider is not needed — each Tooltip manages its own timing.
// 
// Usage:
//   <Tooltip content="Add to library"><Button>Hover</Button></Tooltip>
//   <Tooltip label="Save" side="right"><IconButton /></Tooltip>
public struct TooltipProps {
    // the tooltip body (text); `label` is the older spelling of the same thing
    @optional var content : std::string_view
    @optional var label : std::string_view
    // "top" (default) | "bottom" | "left" | "right"; `position` is the alias
    @optional var side : std::string_view
    @optional var position : std::string_view
    // hover delay in ms (200 when absent)
    @optional var delay : int
}

public #universal Tooltip(props : TooltipProps) {
    var tooltip = style {
        display: inline-flex;
        align-items: center;
        padding: 0.375rem 0.625rem;
        border-radius: calc(var(--radius) - 2px);
        background: hsl(var(--primary));
        color: hsl(var(--primary-foreground));
        font-size: 0.75rem;
        font-weight: 500;
        line-height: 1.4;
        box-shadow: var(--shadow-md);
        pointer-events: none;
        white-space: nowrap;
        z-index: 50;
        animation: chx-fade-in 0.1s ease;
    }
    state visible = false
    state hoverTimeout = null
    state leaveTimeout = null
    var tipContent = props.content || props.label || ""
    var side = props.side || props.position || "top"
    var delay = props.delay || 200
    var classes = (props.className || props.class) || ""

    if(tipContent != "") {
        var show = () => {
            if(leaveTimeout) { clearTimeout(leaveTimeout); leaveTimeout = null }
            hoverTimeout = setTimeout(() => { visible = true }, delay)
        }
        var hide = () => {
            if(hoverTimeout) { clearTimeout(hoverTimeout); hoverTimeout = null }
            visible = false
        }
        // Position the tooltip relative to the trigger using CSS transforms.
        // The base positioning is static; the opacity is folded into the JSX
        // style expression so the universal macro can make it reactive to
        // `visible` (bare reads in the render body are not tracked).
        var tipBase = "position:absolute;z-index:50;pointer-events:none;white-space:nowrap;"
        if(side == "bottom") {
            tipBase = tipBase + "top:calc(100% + 8px);left:50%;transform:translateX(-50%);"
        } else if(side == "left") {
            tipBase = tipBase + "right:calc(100% + 8px);top:50%;transform:translateY(-50%);"
        } else if(side == "right") {
            tipBase = tipBase + "left:calc(100% + 8px);top:50%;transform:translateY(-50%);"
        } else {
            tipBase = tipBase + "bottom:calc(100% + 8px);left:50%;transform:translateX(-50%);"
        }
        return <span style="position:relative;display:inline-flex;" onMouseEnter={show} onMouseLeave={hide} onFocusIn={show} onFocusOut={hide}>
            {props.children}
            <span role="tooltip" class={tooltip + " " + classes} style={tipBase + (visible ? "opacity:1;" : "opacity:0;")}>{tipContent}</span>
        </span>
    }
    return <span {...props} class={tooltip + " " + classes}>{props.children}</span>
}

// TooltipProvider: wraps the app to configure global tooltip behavior.
// delay: global hover delay override (ms)
public #universal TooltipProvider(props : SlotProps) {
    return <span {...props}>{props.children}</span>
}

// TooltipContent: wraps tooltip text content (shadcn API compatibility)
public #universal TooltipContent(props : SlotProps) {
    return <span {...props}>{props.children}</span>
}

// TooltipTrigger: wraps the trigger element (shadcn API compatibility)
public #universal TooltipTrigger(props : SlotProps) {
    return <span {...props}>{props.children}</span>
}

public #universal Icon(props : SlotProps) {
    var icon = style {
        display: inline-flex;
        align-items: center;
        justify-content: center;
        width: 2rem;
        height: 2rem;
        border-radius: 999px;
        background: hsl(var(--muted));
        border: 1px solid hsl(var(--border));
        color: hsl(var(--foreground));
        font-weight: 700;
        line-height: 1;
        font-family: ui-monospace, "SFMono-Regular", monospace;
    }
    return <span {...props} class={icon}>{props.children}</span>
}

public #universal BottomBar(props : SlotProps) {
    var bottom_bar = style {
        width: 100%;
        max-width: 420px;
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: 0.75rem;
        padding: 0.85rem 1rem;
        border: 1px solid hsl(var(--border));
        border-radius: 999px;
        background: rgba(255, 255, 255, 0.85);
        box-shadow: var(--shadow-lg);
        backdrop-filter: blur(18px);
    }
    return <nav {...props} class={bottom_bar}>{props.children}</nav>
}

public #universal EmptyState(props : SlotProps) {
    var empty_state = style {
        display: grid;
        gap: 0.75rem;
        justify-items: start;
        padding: 1.3rem;
        border: 1px dashed hsl(var(--border));
        border-radius: var(--radius);
        background: linear-gradient(180deg, rgba(59, 130, 246, 0.04), transparent 60%), hsl(var(--background));
    }
    return <section {...props} class={empty_state}>{props.children}</section>
}

public #universal StatCard(props : SlotProps) {
    var stat_card = style {
        display: grid;
        gap: 0.5rem;
        padding: 1.15rem;
        border: 1px solid hsl(var(--border));
        border-radius: 18px;
        background: hsl(var(--background));
        box-shadow: var(--shadow-sm);
    }
    return <section {...props} class={stat_card}>{props.children}</section>
}

// Dropdown menu in two modes (shadcn-style `open`/`onOpenChange`):
// - Controlled: pass `open={...}` + `onClose`; visibility tracks the prop
//   reactively (parent state drives open/close).
// - Uncontrolled: `defaultOpen` sets the initial (and SSR) state; the
//   trigger toggles it.
// A fixed overlay behind the menu closes it on outside click; the Escape key
// dismisses too. `props.trigger` is the trigger button's text (a JSX trigger is not
// SSR-serialized); children are the menu items.
// `props.menuStyle`/`props.itemClassName` allow per-use styling tweaks.
public struct DropdownProps {
    // uncontrolled initial open state
    @optional var defaultOpen : bool
    // controlled open state; absent means the component owns it
    @optional var open : bool
    // the trigger button's label (text); children are the menu items
    @optional var trigger : std::string_view
    // per-use styling of the portaled menu
    @optional var menuStyle : std::string_view
    @optional var itemClassName : std::string_view
}

public #universal Dropdown(props : DropdownProps) {
    state open = props.defaultOpen ? true : false
    var isOpen = props.open != null ? props.open : open
    const triggerRef = useRef(null)
    const menuRef = useRef(null)
    var close = () => {
        if(!isOpen) { return }
        open = false
        if(props.onClose) {
            props.onClose()
        }
    }
    var toggle = () => {
        if(props.open != null) {
            if(props.onToggle) {
                props.onToggle()
            }
        } else {
            open = !open
        }
    }
    // Menu keyboard pattern: ArrowDown on the trigger opens the menu and
    // moves focus to the first item.
    var handleTriggerKeyDown = (e) => {
        if(e.key == "ArrowDown") {
            e.preventDefault()
            if(!isOpen) { toggle() }
            setTimeout(() => {
                if(menuRef.current) {
                    var first = menuRef.current.querySelector("[role=menuitem],[role=menuitemcheckbox],button,a[tabindex]")
                    if(first) { first.focus() }
                }
            }, 0)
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
    // Portaled into document.body and anchored under the trigger by
    // $__uni_floating, so the menu escapes overflow/transform clipping.
    useEffect(() => {
        if(!isOpen || !triggerRef.current || !menuRef.current) {
            return () => {}
        }
        return window.$__uni_floating(triggerRef.current, menuRef.current, { gap: 8 })
    }, [isOpen])
    var menuStyle = ""
    if(props.menuStyle) {
        menuStyle = props.menuStyle
    }
    return <div style="position:relative;display:inline-block;">
        <div onClick={close} style={isOpen ? "position:fixed;inset:0;z-index:5;" : "display:none;"}></div>
        <Button ref={triggerRef} onClick={toggle} onKeyDown={handleTriggerKeyDown} aria-haspopup="menu" aria-expanded={isOpen ? "true" : "false"}>{props.trigger}</Button>
        {createPortal(
            <Menu ref={menuRef} data-open={isOpen ? "true" : "false"} style={menuStyle}>
                {props.children}
            </Menu>
        )}
    </div>
}

public #universal DropdownItem(props : SlotProps) {
    return <MenuItem {...props}>{props.children}</MenuItem>
}

// Shadcn-style DropdownMenu: composition pattern with Trigger, Content, Item, etc.
// Usage:
//   <DropdownMenu>
//       <DropdownMenuTrigger render={<Button />}>Open</DropdownMenuTrigger>
//       <DropdownMenuContent>
//           <DropdownMenuItem>Profile</DropdownMenuItem>
//           <DropdownMenuSeparator />
//           <DropdownMenuItem>Logout</DropdownMenuItem>
//       </DropdownMenuContent>
//   </DropdownMenu>
public #universal DropdownMenu(props : SlotProps) {
    // Composition state: the menu owns open state and Trigger/Content
    // resolve it from context (instance-scoped, like ToggleGroup).
    state open = false
    const ctx = createContext("ddmenu-" + (props.name || "default"), false)
    ctx.value = open
    ctx.write = (v) => { open = v }
    if(props.children && props.children.map) {
        props.children = props.children.map((c) => {
            if(c && c.p && c.p.props) {
                c.p.props.__ddName = props.name || "default"
            }
            return c
        })
    }
    return <span {...props}>{props.children}</span>
}

public #universal DropdownMenuTrigger(props : SlotProps) {
    const ctx = useContext("ddmenu-" + (props.__ddName || "default"))
    var handleClick = (e) => {
        if(props.onClick) { props.onClick(e) }
        if(ctx.write) { ctx.write(!ctx.value) }
    }
    return <span {...props} onClick={handleClick}>{props.children}</span>
}

public #universal DropdownMenuContent(props : SlotProps) {
    var dropdown_content = style {
        min-width: 220px;
        position: fixed;
        top: 0;
        left: 0;
        z-index: 50;
        display: none;
        gap: 0.25rem;
        padding: 0.375rem;
        border: 1px solid hsl(var(--border));
        border-radius: calc(var(--radius) - 2px);
        background: hsl(var(--popover));
        color: hsl(var(--popover-foreground));
        box-shadow: var(--shadow-md);
        animation: chx-slide-down 0.15s var(--ease);
        &[data-open="true"] {
            display: grid;
        }
    }
    const ctx = useContext("ddmenu-" + (props.__ddName || "default"))
    var menuOpen = ctx.write ? ctx.value : true
    return <div {...props} class={dropdown_content} role="menu" data-open={menuOpen ? "true" : "false"}>{props.children}</div>
}

public struct DropdownMenuItemProps {
    var disabled : bool = false
}

public #universal DropdownMenuItem(props : DropdownMenuItemProps) {
    var dropdown_item = style {
        display: flex;
        align-items: center;
        gap: 0.5rem;
        width: 100%;
        padding: 0.375rem 0.5rem;
        border-radius: calc(var(--radius) - 2px);
        border: none;
        background: transparent;
        color: hsl(var(--popover-foreground));
        font-size: 0.875rem;
        text-align: left;
        cursor: pointer;
        user-select: none;
        transition: background-color 0.1s ease;
        outline: none;
        &:hover, &[data-highlighted="true"] {
            background: hsl(var(--accent));
            color: hsl(var(--accent-foreground));
        }
        &[data-disabled="true"] {
            opacity: 0.5;
            pointer-events: none;
        }
        svg { flex-shrink: 0; opacity: 0.6; }
    }
    var disabled = props.disabled || false
    var classes = (props.className || props.class) || ""
    return <button type="button" role="menuitem" data-disabled={disabled ? "true" : "false"} class={classes + " " + dropdown_item} onClick={props.onClick} disabled={disabled}>{props.children}</button>
}

public #universal DropdownMenuSeparator(props : SlotProps) {
    var dropdown_separator = style {
        height: 1px;
        background: hsl(var(--border));
        margin: 0.25rem -0.25rem;
    }
    return <div role="separator" class={dropdown_separator}></div>
}

public #universal DropdownMenuLabel(props : SlotProps) {
    var dropdown_label = style {
        padding: 0.375rem 0.5rem;
        font-size: 0.75rem;
        font-weight: 600;
        color: hsl(var(--foreground));
    }
    return <div class={dropdown_label}>{props.children}</div>
}

public #universal DropdownMenuShortcut(props : SlotProps) {
    var dropdown_shortcut = style {
        margin-left: auto;
        font-size: 0.75rem;
        letter-spacing: 0.05em;
        color: hsl(var(--muted-foreground));
    }
    return <span class={dropdown_shortcut}>{props.children}</span>
}

public struct DropdownMenuCheckboxItemProps {
    var checked : bool = false
    var disabled : bool = false
}

public #universal DropdownMenuCheckboxItem(props : DropdownMenuCheckboxItemProps) {
    var dropdown_item = style {
        display: flex;
        align-items: center;
        gap: 0.5rem;
        width: 100%;
        padding: 0.375rem 0.5rem;
        border-radius: calc(var(--radius) - 2px);
        border: none;
        background: transparent;
        color: hsl(var(--popover-foreground));
        font-size: 0.875rem;
        text-align: left;
        cursor: pointer;
        user-select: none;
        transition: background-color 0.1s ease;
        outline: none;
        &:hover, &[data-highlighted="true"] {
            background: hsl(var(--accent));
            color: hsl(var(--accent-foreground));
        }
        &[data-disabled="true"] {
            opacity: 0.5;
            pointer-events: none;
        }
        svg { flex-shrink: 0; opacity: 0.6; }
    }
    var dropdown_check = style {
        width: 1rem;
        height: 1rem;
        flex-shrink: 0;
    }
    var checked = props.checked || false
    var disabled = props.disabled || false
    var classes = (props.className || props.class) || ""
    return <button type="button" role="menuitemcheckbox" aria-checked={checked ? "true" : "false"} data-disabled={disabled ? "true" : "false"} class={classes + " " + dropdown_item} onClick={props.onClick} disabled={disabled}>
        <span class={dropdown_check}>{checked ? "✓" : ""}</span>
        {props.children}
    </button>
}

