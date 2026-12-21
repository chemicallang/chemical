// Wrapper surfaces (Phase 2). A `ButtonSuccess`-style wrapper renders
// `<Button {...props} variant="success">`, so the only sound declared surface is the
// parent's: it accepts exactly the names the parent accepts (the pinned prop is just
// overridden). That still catches `<ButtonSucces>`-shaped typos and value errors on
// `size`/`disabled`/`type`, which the old untyped surface let through.

// Shadcn-style Button with variant/size props.
//
// The single `button_styles` block emits one hashed class that contains the
// base look plus every variant/size as `[data-variant=...]` / `[data-size=...]`
// attribute selectors. The component renders `data-variant={props.variant}` and
// `data-size={props.size}`, so the same CSS class drives every combination and
// both SSR HTML and the client bundle stay in sync.
// The flagship Button. Every prop is optional; unset variant/size resolve to
// the shadcn "default" look. className merges with the generated style class.
// Any other prop (style, data-*, aria-*, id, name, ...) passes through via the
// spread. `loading` swaps children for a "Loading..." label, disables the
// button and sets aria-busy.
// Typed props (Phase 2). The family keeps `{...props}` so callers can pass any
// universal HTML attribute (`role`, `aria-*`, `id`, `title`, `data-*`, …) straight
// through to the button; those names are implicit, so only a typo in a *declared*
// prop — `vardant=`, `disabeld=` — is a compile error.
public struct ButtonProps {
    // visual style: "default" | "secondary" | "destructive" | "outline" | "ghost"
    // | "link" | "success" | "info" | "accent"
    var variant : std::string_view = "default"
    // "sm" | "default" | "lg" | "icon" | "icon-lg"
    var size : std::string_view = ""
    // native button type; "button" unless the caller wants submit/reset
    var type : std::string_view = "button"
    var disabled : bool = false
    // shows "Loading..." and disables the button
    var loading : bool = false
}

public #universal Button(props : ButtonProps) {
    var button = style {
        display: inline-flex;
        align-items: center;
        justify-content: center;
        gap: 0.5rem;
        white-space: nowrap;
        border-radius: calc(var(--radius) - 2px);
        height: 2.5rem;
        padding: 0 1rem;
        font-family: inherit;
        font-size: 0.875rem;
        font-weight: 500;
        line-height: 1;
        background-color: hsl(var(--primary));
        color: hsl(var(--primary-foreground));
        border: 1px solid transparent;
        box-shadow: var(--shadow-sm);
        cursor: pointer;
        user-select: none;
        -webkit-user-select: none;
        transition: background-color 0.15s ease, color 0.15s ease, border-color 0.15s ease, box-shadow 0.15s ease, opacity 0.15s ease;
        &[data-variant="default"] {
            background-color: hsl(var(--primary));
            color: hsl(var(--primary-foreground));
            &:hover { background-color: hsl(var(--primary) / 0.9); }
        }
        &:hover {
            background-color: hsl(var(--primary) / 0.9);
        }
        &:focus-visible {
            outline: 2px solid hsl(var(--ring));
            outline-offset: 2px;
        }
        &:active {
            transform: translateY(0.5px);
        }
        &:disabled {
            opacity: 0.5;
            pointer-events: none;
        }

        &[data-variant="destructive"] {
            background-color: hsl(var(--destructive));
            color: hsl(var(--destructive-foreground));
            &:hover { background-color: hsl(var(--destructive) / 0.9); }
        }
        &[data-variant="outline"] {
            background-color: transparent;
            border-color: hsl(var(--border));
            color: hsl(var(--foreground));
            &:hover { background-color: hsl(var(--accent)); color: hsl(var(--accent-foreground)); }
        }
        &[data-variant="secondary"] {
            background-color: hsl(var(--secondary));
            color: hsl(var(--secondary-foreground));
            &:hover { background-color: hsl(var(--secondary) / 0.8); }
        }
        &[data-variant="ghost"] {
            background-color: transparent;
            color: hsl(var(--foreground));
            box-shadow: none;
            &:hover { background-color: hsl(var(--accent)); color: hsl(var(--accent-foreground)); }
        }
        &[data-variant="link"] {
            background-color: transparent;
            color: hsl(var(--primary));
            box-shadow: none;
            text-decoration: underline;
            text-underline-offset: 4px;
            &:hover { background-color: transparent; text-decoration: underline; }
        }
        &[data-variant="success"] {
            background-color: hsl(var(--success));
            color: hsl(var(--success-foreground));
            &:hover { background-color: hsl(var(--success) / 0.9); }
        }
        &[data-variant="warning"] {
            background-color: hsl(var(--warning));
            color: hsl(var(--warning-foreground));
            &:hover { background-color: hsl(var(--warning) / 0.9); }
        }
        &[data-variant="info"] {
            background-color: hsl(var(--info));
            color: hsl(var(--info-foreground));
            &:hover { background-color: hsl(var(--info) / 0.9); }
        }
        &[data-variant="accent"] {
            background-color: hsl(var(--accent));
            color: hsl(var(--accent-foreground));
            &:hover { background-color: hsl(var(--accent) / 0.8); }
        }

        &[data-size="sm"] {
            height: 2.25rem;
            padding: 0 0.75rem;
            font-size: 0.75rem;
            border-radius: calc(var(--radius) - 4px);
        }
        &[data-size="lg"] {
            height: 2.75rem;
            padding: 0 1.5rem;
            font-size: 0.9375rem;
            border-radius: calc(var(--radius) - 2px);
        }
        &[data-size="xs"] {
            height: 2rem;
            padding: 0 0.5rem;
            font-size: 0.6875rem;
            border-radius: calc(var(--radius) - 4px);
        }
        /* Icon sizes must be square: setting only `width` left them at the
           base 2.5rem height (e.g. icon-sm was 36x40). */
        &[data-size="icon"] {
            width: 2.5rem;
            height: 2.5rem;
            padding: 0;
        }
        &[data-size="icon-xs"] {
            width: 2rem;
            height: 2rem;
            padding: 0;
        }
        &[data-size="icon-sm"] {
            width: 2.25rem;
            height: 2.25rem;
            padding: 0;
        }
        &[data-size="icon-lg"] {
            width: 2.75rem;
            height: 2.75rem;
            padding: 0;
        }
    }
    var loading = props.loading || false
    var classes = props.className || props.class || ""
    // A single merged class attribute: emitting `class` twice is invalid HTML and
    // silently dropped one of the two class lists.
    var merged = classes + " " + button
    return <button
        {...props}
        class={merged}
        data-variant={props.variant || "default"}
        data-size={props.size ? props.size : null}
        type={props.type || "button"}
        disabled={props.disabled || loading}
        aria-disabled={(props.disabled || loading) ? "true" : null}
        aria-busy={loading ? "true" : null}
        onClick={props.onClick}
    >{loading ? "Loading..." : props.children}</button>
}

// Legacy wrappers — keep every previously-public name working.
public #universal ButtonPrimary(props : ButtonWrapperProps) {
    return <Button {...props}>{props.children}</Button>
}

public #universal ButtonGhost(props : ButtonWrapperProps) {
    return <Button {...props} variant="ghost">{props.children}</Button>
}

public #universal ButtonOutline(props : ButtonWrapperProps) {
    return <Button {...props} variant="outline">{props.children}</Button>
}

public #universal ButtonDanger(props : ButtonWrapperProps) {
    return <Button {...props} variant="destructive">{props.children}</Button>
}

public #universal ButtonSuccess(props : ButtonWrapperProps) {
    return <Button {...props} variant="success">{props.children}</Button>
}

public #universal ButtonInfo(props : ButtonWrapperProps) {
    return <Button {...props} variant="info">{props.children}</Button>
}

public #universal ButtonAccent(props : ButtonWrapperProps) {
    return <Button {...props} variant="accent">{props.children}</Button>
}

public #universal ButtonSm(props : ButtonWrapperProps) {
    return <Button {...props} size="sm">{props.children}</Button>
}

public #universal ButtonLg(props : ButtonWrapperProps) {
    return <Button {...props} size="lg">{props.children}</Button>
}

public #universal IconButton(props : ButtonWrapperProps) {
    return <Button {...props} size="icon">{props.children}</Button>
}

// Wrappers must not declare a default for the prop they pin. A wrapper renders
// `<Button {...props} variant="destructive">`, and a defaulted wrapper field is
// *injected at the wrapper's own call site* and then forwarded by `{...props}`,
// where it fights the pinned attribute (`ButtonDanger` rendered
// data-variant="default" until `variant` was dropped here). So the wrapper surface is
// the parent's props minus the pinned dimension.
public struct ButtonWrapperProps {
    var type : std::string_view = "button"
    var disabled : bool = false
    var loading : bool = false
}

// Fab is its own control: a round floating action button.
public struct FabProps {
    var disabled : bool = false
}

public #universal Fab(props : FabProps) {
    var fab = style {
        display: inline-flex;
        align-items: center;
        justify-content: center;
        gap: 0.5rem;
        height: 3.5rem;
        padding: 0 1.5rem;
        border-radius: calc(var(--radius) + 4px);
        border: none;
        background-color: hsl(var(--primary));
        color: hsl(var(--primary-foreground));
        font-weight: 600;
        box-shadow: var(--shadow-lg);
        cursor: pointer;
        transition: transform 0.15s ease, box-shadow 0.15s ease, background-color 0.15s ease;
        &:hover {
            transform: translateY(-1px);
            box-shadow: 0 16px 30px rgb(0 0 0 / 0.18);
        }
        &:active {
            transform: translateY(0);
        }
        &:disabled {
            opacity: 0.5;
            pointer-events: none;
        }
    }
    return <button
        {...props}
        type="button"
        class={fab}
        class={props.className}
        onClick={props.onClick}
        disabled={props.disabled}
        title={props.title}
        aria-label={props.ariaLabel}
    >{props.children}</button>
}
