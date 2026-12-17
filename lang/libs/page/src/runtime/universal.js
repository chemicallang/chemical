// Public runtime globals stay `window.$__uni_*` / `window.$_*` (generated code
// and HTML dispatch look them up by name), but the runtime's own references go
// through the short `U`/`V` namespaces so the prefixes are not repeated at
// every call site. The namespaces are local to an IIFE: a top-level `U`/`V`
// would collide with any other script that declares `let U` (SyntaxError) or
// `var U` (silent clobber). Head and body are separate classic scripts, so each
// opens its own IIFE while sharing the same `window.$__uni` object.
(function() {
const U = window.$__uni = window.$__uni || {};
const V = {};
// Normalizes one class value to a trimmed string (falsy values contribute
// nothing instead of the literal "false"/"null").
U.class_part = ((v) => {
    const x = U.value(v);
    return (x == null || x === false) ? "" : ("" + x).trim();
})
// Merges two class bindings. When either side is a state/computed signal the
// result is a combined computed so the binding stays live after the spread
// merge (previously the values were unwrapped with $__uni_value, freezing the
// class to its initial value). A falsy later part no longer wipes an earlier
// one.
U.class_merge = ((a, b) => {
    if(U.is_state(a) || U.is_state(b)) {
        return V.ucs(() => {
            const as = U.class_part(a);
            const bs = U.class_part(b);
            if(as && bs) return as + " " + bs;
            return as || bs;
        });
    }
    const as = U.class_part(a);
    const bs = U.class_part(b);
    if(as && bs) return as + " " + bs;
    return as || bs;
})
V.um = ((...parts) => {
    const out = {};
    for(let i = 0; i < parts.length; i++) {
        const part = parts[i];
        if(!part) continue;
        for(const k in part) {
            const key = (k === "className" || k === "class") ? "class" : k;
            const raw = part[k];
            // Preserve state/signal values so reactive attribute bindings
            // (style, checked, value, ...) survive the merge and hydrate
            // subscribes to them. Unwrapping here froze the binding at mount.
            const v = U.is_state(raw) ? raw : U.value(raw);
            if(key === "class" && out[key] != null) {
                out[key] = U.class_merge(out[key], v);
            } else if(v !== undefined) {
                // An explicit `undefined` (an unset optional prop forwarded as
                // `onChange={props.onChange}` after a `{...props}` spread)
                // must not overwrite the spread's handler/value with nothing.
                // `null` remains the explicit clear spelling.
                out[key] = v;
            }
        }
    }
    return out;
})
// The spread half of a component's props object: `{...props}` on a DOM element
// forwards the implicit attributes (class/style/id/title/role/data-*/aria-*/on*)
// only, because the declared props are the component's API — it reads them and
// renders the ones it exposes itself. Filtering here (rather than at each
// component) keeps the props object intact for `props.x` reads.
U.props_rest = ((props, names) => {
    const src = U.value(props);
    if(!src) return {};
    const out = {};
    for(const k in src) {
        if(names.indexOf(k) < 0) out[k] = src[k];
    }
    return out;
})
// Per-instance DOM id source for components that need ids for aria wiring
// (tabs, listboxes). Ids are assigned *after mount*: SSR cannot hand out
// stable per-instance ids, so the server markup and the first client render
// carry none (no duplicates, no broken `aria-controls`), and this hands out
// one id per instance on the effect that follows.
U.uid = (() => {
    let n = 0;
    return (prefix) => (prefix || "chx") + "-" + (++n);
})()
V.ur = {
    Fragment: {},
    createElement: (t, p, ...c) => ({ t, p: p || {}, c })
}
U.register_resource = ((resource) => {
    const owner = U.render_instance;
    if(!owner || !resource) return;
    if(!owner._resources) owner._resources = [];
    owner._resources.push(resource);
})
// Portal containers are appended to document.body, outside the DOM subtree of
// the component that owns them, so subtree disposal cannot find them. Register
// the container with the rendering instance so $__uni_dispose can remove it
// (otherwise a portaled Dialog/Select leaves its container in <body> forever).
U.register_portal = ((container) => {
    const owner = U.render_instance || U.current_instance;
    if(!owner || !container) return;
    if(!owner._portals) owner._portals = [];
    owner._portals.push(container);
})
V.us = ((v) => {
    let val = v;
    const subs = [];
    const _inst = U.current_instance;
    const signal = {
        get value() {
            if(U.current_tracker) U.current_tracker(this);
            return val;
        },
        set value(n) {
            // Bail out when the value is unchanged (Object.is-ish, like React).
            // Without this a redundant write (e.g. `n = n` in an event handler)
            // still notified every subscriber, recomputing dependent slots and
            // rebuilding their DOM -- dropping focus/input state for no reason.
            if(n === val) return;
            val = n;
            const snapshot = subs.slice();
            // Isolate subscribers: one throwing computed must not stop the rest
            // of the graph from updating.
            for(let i = 0; i < snapshot.length; i++) {
                try { snapshot[i](val); } catch(err) { console.error("[universal] signal subscriber failed:", err); }
            }
            // Layout effects run synchronously before paint (like React useLayoutEffect)
            if(_inst && _inst.layoutEffects && _inst.layoutEffects.length) {
                U.run_effects(_inst, _inst.layoutEffects);
            }
            // During a batch, defer effect scheduling to batch end
            if(U.batch_depth > 0) {
                if(_inst && !_inst._pendingEffects) {
                    _inst._pendingEffects = true;
                    U.pending_instances.push(_inst);
                }
            } else if(_inst && !_inst._pendingEffects) {
                _inst._pendingEffects = true;
                Promise.resolve().then(() => {
                    _inst._pendingEffects = false;
                    if(_inst.effects && _inst.effects.length) U.run_effects(_inst, _inst.effects);
                });
            }
        },
        subscribe(fn) {
            // Deduplicate: if the same function is already subscribed, don't add it again
            if(subs.indexOf(fn) === -1) subs.push(fn);
            return () => {
                const idx = subs.indexOf(fn);
                if(idx >= 0) subs.splice(idx, 1);
            };
        },
        // Ownership-driven disposal: drop every subscriber so computeds/effects
        // bound to this signal can be garbage collected when the owning
        // component instance is unmounted.
        $_dispose() {
            subs.length = 0;
        }
    };
    U.register_resource(signal);
    return signal;
})
V.ucs = ((fn) => {
    let cached;
    const subs = [];
    let depUnsubs = [];
    let children = [];
    const emit = () => {
        const snapshot = subs.slice();
        for(let i = 0; i < snapshot.length; i++) {
            try { snapshot[i](cached); } catch(err) { console.error("[universal] computed subscriber failed:", err); }
        }
    };
    const dispose = () => {
        for(let i = 0; i < depUnsubs.length; i++) depUnsubs[i]();
        depUnsubs = [];
        for(let i = 0; i < children.length; i++) {
            if(children[i].$_uc_dispose) children[i].$_uc_dispose();
        }
        children = [];
    };
    const recompute = () => {
        for(let i = 0; i < children.length; i++) {
            if(children[i].$_uc_dispose) children[i].$_uc_dispose();
        }
        children = [];
        for(let i = 0; i < depUnsubs.length; i++) depUnsubs[i]();
        depUnsubs = [];
        const deps = [];
        U.push_ctx({
            tracker: (dep) => {
                if(dep && deps.indexOf(dep) < 0) deps.push(dep);
            },
            childTracker: (child) => {
                if(child && children.indexOf(child) < 0) children.push(child);
            }
        });
        // A computed body can throw (e.g. reading a property of undefined). The
        // context frame must be unwound, AND the deps collected so far must
        // still be re-subscribed -- otherwise the computed goes permanently dead
        // after one bad update and never reacts again. The error is re-thrown
        // afterwards so the failure is reported (the signal/emit subscriber
        // loops isolate it so the rest of the graph still updates).
        let next;
        let err = null;
        try {
            next = fn();
        } catch(e) {
            err = e;
        } finally {
            U.pop_ctx();
        }
        for(let i = 0; i < deps.length; i++) {
            const dep = deps[i];
            if(dep && typeof dep.subscribe === "function") {
                depUnsubs.push(dep.subscribe(() => recompute()));
            }
        }
        if(err) throw err;
        // Only notify when the value actually changed. Without this a computed
        // that recomputes to the same value (e.g. a derived string like a note's
        // type) still notified its subscribers, so a `{cond ? A : B}` reactive
        // slot re-evaluated, produced a fresh vnode and clear-and-rebuilt its
        // subtree -- dropping focus/input state on every unrelated update.
        const changed = next !== cached;
        cached = next;
        if(changed) emit();
    };
    recompute();
    const signal = {
        get value() {
            if(U.current_tracker) U.current_tracker(this);
            return cached;
        },
        subscribe(fn) {
            // Deduplicate: if the same function is already subscribed, don't add it again
            if(subs.indexOf(fn) === -1) subs.push(fn);
            return () => {
                const idx = subs.indexOf(fn);
                if(idx >= 0) subs.splice(idx, 1);
            };
        }
    };
    signal.$_uc_dispose = dispose;
    // A signal's own subscribers must also be dropped on disposal so that
    // effects/computeds holding it do not keep each other alive.
    signal.$_dispose = () => {
        subs.length = 0;
        dispose();
    };
    U.register_resource(signal);
    if(U.child_tracker) U.child_tracker(signal);
    return signal;
})
// Render context stack. The current instance / boundary / resource owner and
// the dependency trackers used to live in flat globals that every entry point
// saved and restored by hand. A stack makes push/pop atomic and re-entrant: a
// nested mount, dispatch, or effect run cannot leave a stale context behind
// (each frame captures all five values and restores exactly what it replaced).
U.current_instance = null;
U.current_boundary = null;
U.render_instance = null;
U.current_tracker = null;
U.child_tracker = null;
U.render_stack = [];
// Pushes a frame capturing the current render context, then applies any
// overrides (fields left undefined keep their current value). Returns nothing;
// call $__uni_pop_ctx to restore.
U.push_ctx = ((overrides) => {
    U.render_stack.push({
        instance: U.current_instance,
        boundary: U.current_boundary,
        renderInstance: U.render_instance,
        tracker: U.current_tracker,
        childTracker: U.child_tracker
    });
    if(overrides) {
        if(overrides.instance !== undefined) U.current_instance = overrides.instance;
        if(overrides.boundary !== undefined) U.current_boundary = overrides.boundary;
        if(overrides.renderInstance !== undefined) U.render_instance = overrides.renderInstance;
        if(overrides.tracker !== undefined) U.current_tracker = overrides.tracker;
        if(overrides.childTracker !== undefined) U.child_tracker = overrides.childTracker;
    }
})
U.pop_ctx = (() => {
    const frame = U.render_stack.pop();
    if(!frame) return;
    U.current_instance = frame.instance;
    U.current_boundary = frame.boundary;
    U.render_instance = frame.renderInstance;
    U.current_tracker = frame.tracker;
    U.child_tracker = frame.childTracker;
})
// The frame at the top of the stack (the values the enclosing context will be
// restored to). Used by $__uni_mount to drop the render owner/boundary after a
// component body runs while keeping current_instance set through hydration.
U.peek_ctx = (() => {
    return U.render_stack.length ? U.render_stack[U.render_stack.length - 1] : null;
})
U.ctx = {}
// Builds one context-scope entry. Each provider instance gets its own entry
// (see $_r.createContext) so two providers that share a name do not collide;
// consumers resolve the nearest provider by walking the instance parent chain.
U.ctx_entry = ((name, defaultValue) => {
    const sig = V.us(defaultValue);
    const entry = {
        name,
        get value() { return sig.value; },
        set value(n) {
            if(n && typeof n.subscribe === "function") {
                if(entry._unsub) entry._unsub();
                entry._unsub = n.subscribe((v) => { sig.value = v; });
                sig.value = n.value;
            } else {
                sig.value = n;
            }
        }
    };
    return entry;
})
// Nearest ancestor component instance for a host element. The server dispatches
// some children (e.g. ToggleGroup items) as independent top-level boundaries
// whose only nesting is in the DOM. Linking them to the nearest ancestor
// instance lets context resolve down the tree even without a mount-stack parent.
U.find_parent_instance = ((host) => {
    let el = host && host.parentElement ? host.parentElement : null;
    while(el) {
        if(el.$__uni_instance) return el.$__uni_instance;
        el = el.parentElement;
    }
    return null;
})
// Shallow equality check for memoization and effect deps
U.shallow_equal = ((a, b) => {
    if(a === b) return true;
    if(!a || !b || a.length !== b.length) return false;
    for(let i = 0; i < a.length; i++) {
        if(a[i] !== b[i]) return false;
    }
    return true;
})
// SVG/MathML namespace map
U.ns = {
    "svg": "http://www.w3.org/2000/svg",
    "math": "http://www.w3.org/1998/Math/MathML"
}
V.r = {
    useEffect: (fn, deps) => {
        const inst = U.current_instance;
        if(!inst) return;
        if(!inst.effects) inst.effects = [];
        const eff = { fn, deps, lastDeps: null, cleanup: null, depUnsubs: [] };
        inst.effects.push(eff);
        // Effects must re-run when a reactive dependency changes, not only when
        // the component's own state is assigned. Subscribe to every state /
        // computed in the deps array so controlled props (e.g. `open` passed
        // from a parent) still trigger the effect.
        if(deps) {
            for(let i = 0; i < deps.length; i++) {
                const d = deps[i];
                if(d && typeof d.subscribe === "function") {
                    eff.depUnsubs.push(d.subscribe(() => {
                        // During a batch, defer effect scheduling to batch end
                        if(U.batch_depth > 0) {
                            if(!inst._pendingEffects) {
                                inst._pendingEffects = true;
                                U.pending_instances.push(inst);
                            }
                        } else if(!inst._pendingEffects) {
                            inst._pendingEffects = true;
                            Promise.resolve().then(() => {
                                inst._pendingEffects = false;
                                // Layout effects run synchronously before regular effects
                                if(inst.layoutEffects && inst.layoutEffects.length) U.run_effects(inst, inst.layoutEffects);
                                if(inst.effects && inst.effects.length) U.run_effects(inst, inst.effects);
                            });
                        }
                    }));
                }
            }
        }
    },
    useLayoutEffect: (fn, deps) => {
        const inst = U.current_instance;
        if(!inst) return;
        if(!inst.layoutEffects) inst.layoutEffects = [];
        const eff = { fn, deps, lastDeps: null, cleanup: null, depUnsubs: [] };
        inst.layoutEffects.push(eff);
        // Like useEffect, subscribe to every state/computed in the deps array
        // so a layout effect whose dependency is a PARENT-controlled prop signal
        // still re-runs when the parent's state changes (the owning instance's
        // own writes drain layout effects synchronously in the $_us setter, but
        // a dependency owned by another instance has no such drain).
        if(deps) {
            for(let i = 0; i < deps.length; i++) {
                const d = deps[i];
                if(d && typeof d.subscribe === "function") {
                    eff.depUnsubs.push(d.subscribe(() => {
                        if(U.batch_depth > 0) {
                            if(!inst._pendingEffects) {
                                inst._pendingEffects = true;
                                U.pending_instances.push(inst);
                            }
                        } else if(!inst._pendingEffects) {
                            inst._pendingEffects = true;
                            Promise.resolve().then(() => {
                                inst._pendingEffects = false;
                                if(inst.layoutEffects && inst.layoutEffects.length) U.run_effects(inst, inst.layoutEffects);
                                if(inst.effects && inst.effects.length) U.run_effects(inst, inst.effects);
                            });
                        }
                    }));
                }
            }
        }
    },
    useState: (initial) => {
        const s = V.us(initial);
        // React-style functional updater: `setN(v => v + 1)`. Without this the
        // setter stored the function itself as the new state value.
        return [ s, (next) => { s.value = (typeof next === "function") ? next(s.value) : next; } ];
    },
    useRef: (initial) => ({ current: initial }),
    useMemo: (fn, deps) => {
        const inst = U.current_instance;
        if(!inst) return fn();
        if(!inst._memos) inst._memos = [];
        const idx = inst._memos.length;
        inst._memos.push({ fn, deps, value: undefined, initialized: false });
        const memo = inst._memos[idx];
        if(!memo.initialized || !U.shallow_equal(deps, memo.deps)) {
            memo.deps = deps ? deps.slice() : null;
            memo.value = fn();
            memo.initialized = true;
        }
        return memo.value;
    },
    useCallback: (fn, deps) => {
        const inst = U.current_instance;
        if(!inst || !deps) return fn;
        if(!inst._callbacks) inst._callbacks = [];
        const idx = inst._callbacks.length;
        inst._callbacks.push({ fn, deps, cached: fn, initialized: false });
        const cb = inst._callbacks[idx];
        if(!cb.initialized || !U.shallow_equal(deps, cb.deps)) {
            cb.deps = deps.slice();
            cb.cached = fn;
            cb.initialized = true;
        }
        return cb.cached;
    },
    useUnmount: (fn) => {
        const inst = U.current_instance;
        if(inst && inst._disposables) inst._disposables.push(fn);
    },
    useReducer: (reducer, initial) => {
        const state = V.us(initial);
        const dispatch = (action) => { state.value = reducer(state.value, action); };
        return [ state, dispatch ];
    },
    // Scoped context registry. A `createContext(name, default)` call in a
    // component body owns a provider scope for that component instance
    // (`inst._contexts[name]`), so two instances of the same provider - or two
    // providers that share a name - no longer collide. `useContext(name)` walks
    // the instance parent chain to the nearest provider. When no provider is in
    // scope it falls back to a process-wide default entry, preserving React's
    // `createContext(default)` semantics. Reading `.value` inside a $_ucs()
    // computed subscribes like any other signal; assigning a signal to `.value`
    // wires the scope to follow it (the provider publishes its state).
    createContext: (name, defaultValue) => {
        if(!U.ctx[name]) {
            U.ctx[name] = U.ctx_entry(name, defaultValue);
        }
        const inst = U.current_instance;
        if(inst) {
            if(!inst._contexts) inst._contexts = {};
            if(!inst._contexts[name]) inst._contexts[name] = U.ctx_entry(name, defaultValue);
            return inst._contexts[name];
        }
        return U.ctx[name];
    },
    useContext: (name) => {
        let inst = U.current_instance;
        while(inst) {
            if(inst._contexts && inst._contexts[name]) return inst._contexts[name];
            inst = inst.parent;
        }
        if(!U.ctx[name]) {
            U.ctx[name] = U.ctx_entry(name, undefined);
        }
        return U.ctx[name];
    },
    createPortal: (children, opts) => ({ t: "__uni_portal", p: opts || {}, c: Array.isArray(children) ? children : [ children ] }),
    useErrorBoundary: (fallback) => {
        const inst = U.current_instance;
        if(!inst) return;
        inst.errorFallback = typeof fallback === "function" ? fallback : null;
    }
}
// Memoization wrapper: wraps a component factory so it only re-renders
// when props change (shallow comparison). Usage:
//   U.memo((props) => $_ur.createElement(...), areEqual?)
U.memo = ((factory, areEqual) => {
    const check = areEqual || U.shallow_equal;
    const wrapped = (props) => factory(props);
    wrapped.__uni_memo = true;
    wrapped.__uni_are_equal = (prev, next) => {
        if(!prev || !next) return false;
        const prevKeys = Object.keys(prev);
        const nextKeys = Object.keys(next);
        if(prevKeys.length !== nextKeys.length) return false;
        for(let i = 0; i < prevKeys.length; i++) {
            const k = prevKeys[i];
            if(prev[k] !== next[k]) return false;
        }
        return true;
    };
    return wrapped;
})
// Default fallback UI rendered in place of a universal component whose render
// threw. Components can supply their own via useErrorBoundary(fallback).
U.default_fallback = ((props, err) => {
    const msg = (err && err.message) ? err.message : "component error";
    return V.ur.createElement("div", {
        "class": "chx-error-boundary",
        "role": "alert",
        "data-error": "true"
    }, "Something went wrong rendering this section.");
})
// Renders a component's registered error fallback, or the default UI. The
// fallback receives the same props the component would have received, plus the
// caught error.
U.render_fallback = ((inst, props, err) => {
    if(inst && inst.errorFallback) {
        try {
            const out = inst.errorFallback(props, err);
            if(out) return out;
        } catch(e2) {
            console.error("[universal] error boundary fallback itself failed", e2);
        }
    }
    return U.default_fallback(props, err);
})
// Positions a portaled menu/overlay relative to its trigger using the trigger's
// current viewport rect. Returns a cleanup that removes the scroll/resize
// listeners. Used by components that render into document.body via createPortal
// (Select menu, DropdownMenu, etc.) so they escape overflow/transform clipping.
U.floating = ((trigger, menu, opts = {}) => {
    const gap = opts.gap || 6;
    // Estimate the portaled content's height once it is visible. Falls back to
    // a viewport-relative guess (half the viewport) when it is hidden, so menus
    // near the bottom edge still flip above instead of opening off-screen.
    const measureHeight = () => {
        const style = window.getComputedStyle(menu);
        if(style.display !== "none" && menu.offsetHeight > 0) {
            return menu.offsetHeight;
        }
        return Math.round(window.innerHeight * 0.5);
    };
    const update = () => {
        if(!trigger || !trigger.isConnected) return;
        const r = trigger.getBoundingClientRect();
        const menuHeight = measureHeight();
        const spaceBelow = window.innerHeight - r.bottom;
        const spaceAbove = r.top;
        const placeAbove = spaceBelow < menuHeight + gap && spaceAbove > spaceBelow;
        menu.style.position = "fixed";
        menu.style.left = r.left + "px";
        menu.style.minWidth = (opts.minWidth || r.width) + "px";
        menu.style.margin = "0";
        if(placeAbove) {
            menu.style.top = "auto";
            menu.style.bottom = (window.innerHeight - r.top + gap) + "px";
            menu.style.maxHeight = (spaceAbove - gap) + "px";
        } else {
            menu.style.top = (r.bottom + gap) + "px";
            menu.style.bottom = "auto";
            menu.style.maxHeight = (spaceBelow - gap) + "px";
        }
    };
    update();
    window.addEventListener("scroll", update, true);
    window.addEventListener("resize", update);
    return () => {
        window.removeEventListener("scroll", update, true);
        window.removeEventListener("resize", update);
    };
})
// Tags a portal container so the inert manager can exempt it (and the modal
// manager can find it). `opts.modal` marks modal overlays (Dialog/Sheet) whose
// visibility locks the background.
U.tag_portal = ((container, opts = {}) => {
    container.setAttribute("data-uni-portal", "");
    if(opts && opts.modal) {
        container.setAttribute("data-uni-modal", "");
        // Recompute inert state whenever the modal's visibility toggles. The
        // open/close state is applied as a reactive `style` on the modal's
        // root element, so watching style mutations on the subtree is enough.
        // Doing this via MutationObserver (not a component effect) keeps it
        // robust: hydration can remount a component and dispose its effects,
        // but the DOM binding and this observer survive.
        if(typeof MutationObserver !== "undefined") {
            const mo = new MutationObserver(() => U.inert_scan());
            mo.observe(container, { attributes: true, subtree: true, attributeFilter: [ "style" ] });
            container.$__uni_inert_observer = mo;
        }
        U.inert_scan();
    }
})
// Modal overlay support (WAI-ARIA dialog pattern): while ANY modal portal is
// visible, everything in <body> except the portal containers becomes inert
// (not focusable, not clickable, hidden from the a11y tree). Non-modal portals
// (Select menu, DropdownMenu) stay interactive even inside an open modal.
// Components opt in via createPortal(children, { modal: true }) and call this
// from an effect keyed on their open state (open -> lock, close -> unlock).
U.inert_scan = (() => {
    const scan = () => {
        let active = false;
        const modals = document.querySelectorAll("[data-uni-modal]");
        for(let i = 0; i < modals.length; i++) {
            const first = modals[i].firstElementChild;
            if(!first) continue;
            const st = window.getComputedStyle(first);
            if(st.display !== "none" && st.visibility !== "hidden") {
                active = true;
                break;
            }
        }
        const kids = document.body.children;
        for(let i = 0; i < kids.length; i++) {
            const kid = kids[i];
            const isPortal = kid.hasAttribute("data-uni-portal");
            kid.inert = active && !isPortal;
        }
    };
    return scan;
})()
U.run_effects = ((inst, effects) => {
    if(!effects) return;
    // Run effects inside the owning instance's render context so error
    // boundaries resolve to it and any signals/hooks created inside an effect
    // are attributed to (and disposed with) the same instance.
    U.push_ctx({ instance : inst, boundary : inst, renderInstance : inst });
    for(let i = 0; i < effects.length; i++) {
        const eff = effects[i];
        // Resolve signal deps to their current values for comparison. Comparing
        // the raw deps array (signal objects) against the previous run's values
        // would always report "changed" and over-run every effect.
        const resolved = eff.deps ? eff.deps.map(U.value) : null;
        let changed = !eff.lastDeps;
        if(!changed && resolved) {
            changed = !U.shallow_equal(resolved, eff.lastDeps);
        }
        if(changed) {
            if(eff.cleanup) {
                try { eff.cleanup(); } catch(err) { console.error("[universal] effect cleanup failed:", err); }
            }
            try {
                eff.cleanup = eff.fn();
            } catch(err) {
                console.error("[universal] effect failed:", err);
                eff.cleanup = null;
            }
            eff.lastDeps = resolved || [];
            eff.ran = true;
        }
    }
    U.pop_ctx();
})
U.is_state = ((v) => !!(v && typeof v.subscribe === "function" && "value" in v))
// Development diagnostics toggle. Enabled by default for actionable developer
// feedback; a production build can set `U.prod = true` (or set
// `U.dev = false`) before the runtime loads to get single-shot,
// no-metadata warnings instead.
U.dev = U.prod ? false : (U.dev !== false);
U.dev_assert = ((cond, msg) => {
    if(U.dev && !cond) console.warn("[universal] assertion failed: " + msg);
    return !!cond;
})
U.warn_hydration = ((msg, expected, got) => {
    if(U.dev) {
        U.hydration_warn_count = (U.hydration_warn_count || 0) + 1;
        if(U.hydration_warn_count > 25) {
            if(U.hydration_warn_count === 26) {
                console.warn("[universal] further hydration warnings suppressed (dev build)");
            }
            return;
        }
        console.warn("[universal] hydration mismatch: " + msg, expected, got);
        return;
    }
    // Hydration mismatches are reported once in production but never crash the
    // page: the runtime self-corrects below. Guarded so a busy page does not
    // spam thousands of duplicate messages or leak expected/got values.
    if(U.hydration_warned) return;
    U.hydration_warned = true;
    console.warn("[universal] hydration mismatch: " + msg);
})
// Universal component vnode that references the client component function directly
// instead of a name + SSR HTML snapshot. This is the Phase 2 hydration boundary:
// the server-rendered DOM is located and hydrated in place, so no SSR markup is
// transported through the JavaScript bundle.
V.uc_c = ((comp, props) => ({ t: "__uni_uc", p: { comp, props } }))
U.value = ((v) => U.is_state(v) ? v.value : v)
U.html = ((html, count) => ({ __uni_html: html || "", __uni_count: count || 0 }))
// Resolves a hydration boundary id to either an element (the legacy
// `<span data-chx-i>` wrapper) or a comment marker (`<!--u{id}-->`). Comment
// boundaries are used inside table structure, where a wrapper element is
// invalid HTML and would be foster-parented by the parser. The marker index is
// built once; SSR markers are all present before the page JS runs.
U.boundary = ((id) => {
    const el = document.getElementById(id);
    if(el) return el;
    let map = U.boundary_map;
    if(!map) {
        map = Object.create(null);
        if(typeof document.createTreeWalker === "function") {
            const w = document.createTreeWalker(document.documentElement, 128 /* SHOW_COMMENT */);
            while(w.nextNode()) {
                const v = w.currentNode.nodeValue;
                if(v && v.charCodeAt(0) === 117 /* 'u' */) map[v] = w.currentNode;
            }
        }
        U.boundary_map = map;
    }
    return map[id] || null;
})
U.is_active_editable = ((el) => !!(el && el.isContentEditable && document.activeElement === el))
U.assign_ref = ((el, refValue) => {
    if(!el) return;
    if(refValue == null || refValue === false) return;
    if(typeof refValue === "function") {
        // Remember the callback on the element so it can be invoked with null
        // when the element is removed (React ref contract).
        el.$__uni_ref_fn = refValue;
        refValue(el);
        return;
    }
    if(typeof refValue === "object" && "current" in refValue) {
        el.$__uni_ref_obj = refValue;
        refValue.current = el;
    }
})
U.inner_html_value = ((v) => {
    if(v && typeof v === "object" && v.__html !== undefined) return v.__html == null ? "" : "" + v.__html;
    if(v == null || v === false) return "";
    return "" + v;
})
U.apply_inner_html = ((el, nextHtml) => {
    if(!el) return;
    if(el.innerHTML !== nextHtml) el.innerHTML = nextHtml;
    el.$__uni_last_inner_html = nextHtml;
})
U.flush_pending_inner_html = ((el) => {
    if(!el) return;
    const pending = el.$__uni_pending_inner_html;
    if(pending === undefined) return;
    delete el.$__uni_pending_inner_html;
    U.apply_inner_html(el, pending);
})
U.set_prop = ((el, key, value) => {
    if(!el) {
        U.error("cannot set property on missing element", "" + key);
    }
    const v = U.value(value);
    if(key === "children" || key === "key" || key == null) return;
    if(key === "ref") {
        el.$__uni_ref = v;
        return;
    }
    if(key === "dangerouslySetInnerHTML") {
        const nextHtml = U.inner_html_value(v);
        if(el.isContentEditable && !el.$__uni_inner_html_guard) {
            el.$__uni_inner_html_guard = true;
            el.addEventListener("blur", () => U.flush_pending_inner_html(el));
        }
        if(U.is_active_editable(el)) {
            el.$__uni_pending_inner_html = nextHtml;
            return;
        }
        if(el.$__uni_pending_inner_html !== undefined) delete el.$__uni_pending_inner_html;
        U.apply_inner_html(el, nextHtml);
        return;
    }
    if(key === "className" || key === "class") {
        // Trimmed, and dropped when blank: a component that builds
        // `user_class + " " + own_class` passes `" rC8G1vp"` when the user class
        // is unset. SSR trims the same way (`page::join_attr_parts`), so the
        // server markup and the hydrated DOM match.
        if(v == null || v === false) el.removeAttribute("class");
        else {
            const s = ("" + v).trim();
            if(s) el.setAttribute("class", s);
            else el.removeAttribute("class");
        }
        return;
    }
    if(key === "htmlFor" || key === "for") {
        if(v == null || v === false) el.removeAttribute("for");
        else el.setAttribute("for", "" + v);
        return;
    }
    if(key === "style") {
        if(v == null || v === false) {
            el.removeAttribute("style");
        } else if(typeof v === "string") {
            el.style.cssText = v;
        } else if(typeof v === "object") {
            el.removeAttribute("style");
            for(const sk in v) {
                const sv = U.value(v[sk]);
                if(sv == null || sv === false) continue;
                // CSS custom properties (`--foo`) are not camelCase JS style
                // properties: `el.style["--foo"] = v` is a silent no-op. They
                // must be set through setProperty (and keep their `--` name).
                if(sk.charCodeAt(0) === 45 /* '-' */) el.style.setProperty(sk, "" + sv);
                else el.style[sk] = sv;
            }
        } else {
            U.error("invalid style value", typeof v + " on <" + el.tagName.toLowerCase() + ">");
        }
        return;
    }
    if(key.length > 2 && key[0] === "o" && key[1] === "n") {
        let eventName = key.substring(2).toLowerCase();
        // React's `onDoubleClick` maps to the DOM `dblclick` event; lowercasing
        // the prop name produces "doubleclick", which never fires.
        if(eventName === "doubleclick") eventName = "dblclick";
        // React's `onChange` on an <input>/<textarea> is the DOM `input` event
        // (fires on every keystroke), not the native `change` event (which only
        // fires on blur/commit). <select> and everything else keep `change`.
        // Input/TextArea forward `onChange`, so the standard controlled-input
        // pattern was otherwise dead until the field lost focus.
        if(eventName === "change" && el.tagName) {
            const tag = el.tagName.toLowerCase();
            if(tag === "input" || tag === "textarea") eventName = "input";
        }
        if(!el.$__uni_events) el.$__uni_events = {};
        const prev = el.$__uni_events[eventName];
        if(prev) el.removeEventListener(eventName, prev);
        if(v == null || v === false) {
            delete el.$__uni_events[eventName];
            return;
        }
        if(typeof v !== "function") {
            U.error("event handler must be a function", key + " on <" + el.tagName.toLowerCase() + ">");
        }
        // Wrap handlers so a throwing handler is logged and contained instead
        // of taking down the whole page (error-boundary contract).
        // Also wrap in automatic batching so multiple state updates in one
        // event handler are coalesced into a single effect flush.
        const wrapped = (e) => {
            try {
                U.batch(() => v(e));
            } catch(err) {
                console.error("[universal] event handler failed:", err);
            }
        };
        el.$__uni_events[eventName] = wrapped;
        el.addEventListener(eventName, wrapped);
        return;
    }
    const propType = typeof el[key];
    if(v == null || v === false) {
        if(key in el && typeof el[key] !== "function") {
            if(propType === "boolean") el[key] = false;
            // `value` is exempt: assigning "" to a <select> clears its
            // selection to nothing (no matching option), and to an
            // uncontrolled <input> wipes typed text on re-render. Absent
            // value means "do not touch the current value".
            else if(key !== "value") el[key] = "";
        }
        el.removeAttribute(key);
        return;
    }
    // SVG elements expose most geometry/presentation attributes as read-only
    // accessor properties (`width`, `height`, `viewBox`, `x`, `cx`, `r`, ...),
    // so `el[key] = v` silently does nothing and the attribute is dropped --
    // icons then render at the SVG default 300x150. Always set SVG attributes
    // with `setAttribute` (case-sensitive, which `viewBox` requires).
    if(el.namespaceURI === "http://www.w3.org/2000/svg") {
        el.setAttribute(key, "" + v);
        return;
    }
    if(key in el && propType === "boolean") {
        el[key] = !!v;
        if(v) el.setAttribute(key, "");
        else el.removeAttribute(key);
        return;
    }
    if(key in el && key !== "list" && key !== "type") {
        try {
            el[key] = v;
            return;
        } catch(err) {
            // fall through to setAttribute below
        }
    }
    el.setAttribute(key, "" + v);
})
// A <select>'s `value` is resolved against its <option> children, so a value
// applied before the options exist is silently lost (and appending the options
// afterwards does not re-apply it). Re-apply it once the children are in place.
// This only matters for client-rendered selects; SSR/hydration already has the
// options present.
U.fix_select_value = ((el, props) => {
    if(!el || !props || props.value === undefined) return;
    if(el.tagName && ("" + el.tagName).toUpperCase() === "SELECT") {
        U.set_prop(el, "value", props.value);
    }
})
U.apply_prop = ((el, key, value) => {
    U.set_prop(el, key, value);
    if(!el) return;
    const had = el.$__uni_prop_subs ? el.$__uni_prop_subs[key] : null;
    if(U.is_state(value)) {
        if(!el.$__uni_prop_subs) el.$__uni_prop_subs = {};
        // Replace any previous subscription for this key, so re-applying a
        // reactive prop does not stack subscribers (and a stale element signal
        // binding is dropped when the prop becomes static).
        if(had) { try { had(); } catch(err) {} }
        el.$__uni_prop_subs[key] = value.subscribe((next) => U.set_prop(el, key, next));
    } else if(had) {
        try { had(); } catch(err) {}
        delete el.$__uni_prop_subs[key];
    }
})
// Remove and dispose every node in the comment-delimited range (start, end).
U.clear_range = ((start, end) => {
    while(start.nextSibling && start.nextSibling !== end) {
        const n = start.nextSibling;
        U.dispose_subtree(n);
        n.remove();
    }
})
// True when the element tag is a real DOM element (not a runtime pseudo-node
// such as "__uni_uc" / "__uni_portal", nor a Fragment/function component).
U.is_element_tag = ((t) => {
    return typeof t === "string" && t.charCodeAt(0) !== 95;
})
// Key of a vnode. Element and fragment vnodes carry it in `p.key`; component
// vnodes emitted by JSX (`$_uc_c` -> `{t:"__uni_uc", p:{comp, props}}`) carry
// it one level deeper, in `p.props.key`.
U.vnode_key = ((v) => {
    if(!v || typeof v !== "object" || !v.p) return null;
    if(v.p.key != null) return v.p.key;
    if(v.p.props && v.p.props.key != null) return v.p.props.key;
    return null;
})
// Persistent key -> {first,last} (inclusive) DOM range map for a keyed
// container. Stored on the comment `start` node (state arrays) or the parent
// element (children) so multi-node keyed items -- fragments and component
// vnodes whose root is a fragment -- move and are removed as a unit instead of
// being rebuilt.
U.key_ranges = ((owner) => {
    if(!owner.__uni_key_ranges) owner.__uni_key_ranges = new Map();
    return owner.__uni_key_ranges;
})
U.range_move = ((range, before) => {
    if(!range || !range.first || !before || before === range.first) return;
    const parent = before.parentNode;
    if(!parent) return;
    let n = range.first;
    while(n) {
        const next = n.nextSibling;
        parent.insertBefore(n, before);
        if(n === range.last) break;
        n = next;
    }
})
U.range_remove = ((range) => {
    if(!range || !range.first) return;
    let n = range.first;
    while(n) {
        const next = n.nextSibling;
        U.dispose_subtree(n);
        if(n.parentNode) n.parentNode.removeChild(n);
        if(n === range.last) break;
        n = next;
    }
})
// Two component vnodes are the "same item" when they render the same component
// factory with equal scalar props. `children`/`key`/`ref` are recreated on every
// render, so they are excluded. Used to keep a keyed component item's DOM and
// instance intact across reorders.
U.uc_props_equal = ((ov, nv) => {
    if(!ov || !nv || ov.t !== "__uni_uc" || nv.t !== "__uni_uc") return false;
    if(ov.p.comp !== nv.p.comp) return false;
    const a = ov.p.props || {};
    const b = nv.p.props || {};
    for(const k in a) {
        if(k === "children" || k === "key" || k === "ref") continue;
        if(a[k] !== b[k]) return false;
    }
    for(const k in b) {
        if(k === "children" || k === "key" || k === "ref") continue;
        if(a[k] !== b[k]) return false;
    }
    return true;
})
// Update an existing keyed range's content to `nv`. Returns the (possibly new)
// range. Patchable single-element/text items are patched in place; same-item
// component and fragment vnodes keep their range so the item can simply be
// moved; anything else is rebuilt within the range.
U.update_keyed_range = ((range, ov, nv) => {
    if(!range || !range.first) return range;
    const single = range.first === range.last;
    if(single) {
        const dom = range.first;
        if(ov && nv && ov.t === "__uni_uc" && nv.t === "__uni_uc") {
            // Same component with equal props: keep the DOM and instance so a
            // reorder moves rather than re-mounts it.
            if(U.uc_props_equal(ov, nv)) return range;
        } else if(dom.nodeType === 1 && nv && U.is_element_tag(nv.t)
                  && dom.tagName.toLowerCase() === ("" + nv.t).toLowerCase()) {
            U.patch_node(dom, ov, nv);
            return range;
        } else if(dom.nodeType === 3 && (typeof nv === "string" || typeof nv === "number")) {
            U.patch_node(dom, ov, nv);
            return range;
        }
    } else if(ov && nv && ov.t === "__uni_uc" && nv.t === "__uni_uc"
              && U.uc_props_equal(ov, nv)) {
        return range;
    } else if(ov && nv && ov.t === V.ur.Fragment && nv.t === V.ur.Fragment) {
        // Keyed fragment: keep the range so a reorder moves it intact.
        return range;
    }
    // Rebuild the range in place: render the new content before the old range,
    // then drop the old range.
    const parent = range.first.parentNode;
    const rendered = V.urn(nv);
    let first = null, last = null;
    if(rendered.nodeType === 11) { first = rendered.firstChild; last = rendered.lastChild; }
    else { first = last = rendered; }
    if(parent) {
        parent.insertBefore(rendered, range.first);
    } else if(first && !first.parentNode) {
        // No parent (detached list): fall back to returning the old range.
        return range;
    }
    U.range_remove(range);
    return first ? { first, last } : range;
})
// Patch one existing DOM node in place to match `newV` instead of destroying and
// re-creating it. This preserves node identity: input focus/value, scroll
// position, and child component instances survive list updates and re-orders.
// Falls back to a full rebuild (via $_urn + replaceChild) when the shape is not
// patchable (different tag, fragment, component vnode, state, primitive change).
// Returns the node now occupying the old position.
U.patch_node = ((dom, oldV, newV) => {
    if(dom && dom.nodeType === 3) {
        if(newV == null || newV === false || newV === true) {
            if(dom.nodeValue !== "") dom.nodeValue = "";
            return dom;
        }
        if(typeof newV === "string" || typeof newV === "number") {
            const s = "" + newV;
            if(dom.nodeValue !== s) dom.nodeValue = s;
            return dom;
        }
    } else if(dom && dom.nodeType === 1 && newV && U.is_element_tag(newV.t)
            && dom.tagName.toLowerCase() === newV.t.toLowerCase()) {
        const props = newV.p || {};
        for(const k in props) U.apply_prop(dom, k, props[k]);
        U.patch_children(dom, oldV ? oldV.c : null, newV.c || []);
        U.fix_select_value(dom, props);
        if(dom.$__uni_ref !== undefined) {
            U.assign_ref(dom, dom.$__uni_ref);
            delete dom.$__uni_ref;
        }
        return dom;
    }
    // Unpatchable: rebuild this single node and splice it in.
    const parent = dom ? dom.parentNode : null;
    const before = dom ? dom.previousSibling : null;
    const rendered = V.urn(newV);
    if(parent && dom) {
        parent.replaceChild(rendered, dom);
        const first = before ? before.nextSibling : parent.firstChild;
        return first;
    }
    return rendered;
})
// Patch a parent element's children against the previously rendered child vnode
// array. Keyed children are matched by `__uni_vnode_key` (O(n) map build);
// unkeyed children are patched positionally when the DOM shape is 1:1.
// Falls back to clearing and re-rendering when the shape cannot be reconciled.
U.patch_children = ((parent, oldChildren, newChildren) => {
    oldChildren = oldChildren || [];
    newChildren = newChildren || [];
    let anyKey = false;
    for(let i = 0; i < newChildren.length; i++) {
        if(U.vnode_key(newChildren[i]) != null) { anyKey = true; break; }
    }
    if(anyKey) {
        // Keyed reconciliation over persistent DOM ranges (see
        // $__uni_reconcile_list). Ranges are stored on the parent element so
        // multi-node items (fragments, component vnodes) are moved, not
        // rebuilt, and component instances survive reorders.
        const ranges = U.key_ranges(parent);
        const oldByKey = new Map();
        for(let i = 0; i < oldChildren.length; i++) {
            const k = U.vnode_key(oldChildren[i]);
            if(k != null) oldByKey.set(k, oldChildren[i]);
        }
        let anchor = null;
        const kept = new Set();
        for(let i = 0; i < newChildren.length; i++) {
            const nc = newChildren[i];
            const nk = U.vnode_key(nc);
            const target = anchor ? anchor.nextSibling : parent.firstChild;
            let range = nk != null ? ranges.get(nk) : null;
            if(nk != null && range && oldByKey.has(nk)) {
                const oc = oldByKey.get(nk);
                oldByKey.delete(nk);
                range = U.update_keyed_range(range, oc, nc);
                ranges.set(nk, range);
                if(range.first !== target) U.range_move(range, target);
                if(range.first && range.first.nodeType === 1) range.first.__uni_vnode_key = nk;
                kept.add(nk);
                anchor = range.last;
            } else {
                const rendered = V.urn(nc);
                let first = rendered, last = rendered;
                if(rendered.nodeType === 11) { first = rendered.firstChild; last = rendered.lastChild; }
                parent.insertBefore(rendered, target);
                if(nk != null && first) ranges.set(nk, { first, last });
                if(nk != null && first && first.nodeType === 1) first.__uni_vnode_key = nk;
                if(nk != null) kept.add(nk);
                if(last) anchor = last;
            }
        }
        const stale = [];
        ranges.forEach((r, k) => { if(!kept.has(k)) stale.push(k); });
        for(const k of stale) { U.range_remove(ranges.get(k)); ranges.delete(k); }
        return;
    }
    // Unkeyed positional reconciliation. When the previous render mapped each
    // vnode to exactly one DOM node (verified by comparing the live child count
    // to the previous vnode count), patch the common prefix in place, append the
    // new tail, and remove the stale tail. This preserves node identity, focus,
    // and input values across insertions and removals instead of rebuilding the
    // whole subtree. Shapes where a vnode rendered to multiple DOM nodes (a
    // fragment or state marker range) fail the 1:1 check and fall back.
    if(oldChildren.length === parent.childNodes.length && parent.childNodes.length > 0 && newChildren.length > 0) {
        const doms = [];
        let ch = parent.firstChild;
        while(ch) { doms.push(ch); ch = ch.nextSibling; }
        const common = Math.min(doms.length, newChildren.length);
        for(let i = 0; i < common; i++) U.patch_node(doms[i], oldChildren[i], newChildren[i]);
        for(let i = common; i < newChildren.length; i++) parent.appendChild(V.urn(newChildren[i]));
        for(let i = common; i < doms.length; i++) {
            U.dispose_subtree(doms[i]);
            doms[i].remove();
        }
        return;
    }
    while(parent.firstChild) {
        U.dispose_subtree(parent.firstChild);
        parent.removeChild(parent.firstChild);
    }
    for(let i = 0; i < newChildren.length; i++) parent.appendChild(V.urn(newChildren[i]));
})
// Reconcile a vnode array into the comment-delimited DOM range
// (start, end). Keyed arrays match old nodes by `__uni_vnode_key` and move them
// (preserving identity, focus, and input values); unkeyed arrays with a stable
// shape are patched in place, otherwise replaced.
// Returns the vnode array to track for the next reconcile. Shared by fresh
// renders ($_urn) and hydration adoption so both use identical semantics.
U.reconcile_list = ((start, end, next, oldVnodes) => {
    if(!Array.isArray(next)) {
        if(start.__uni_key_ranges) start.__uni_key_ranges.clear();
        U.clear_range(start, end);
        start.after(V.urn(next));
        return null;
    }
    let anyKey = false;
    for(let i = 0; i < next.length; i++) {
        if(U.vnode_key(next[i]) != null) { anyKey = true; break; }
    }
    if(!anyKey) {
        // Unkeyed: patch positionally when the previous render mapped each vnode
        // to exactly one DOM node (oldVnodes length === live node count), then
        // append the new tail / remove the stale tail. Preserves focus/inputs on
        // insert and remove; falls back to a rebuild for multi-node shapes.
        const doms = [];
        let n = start.nextSibling;
        while(n && n !== end) { doms.push(n); n = n.nextSibling; }
        if(Array.isArray(oldVnodes) && oldVnodes.length === doms.length) {
            const common = Math.min(doms.length, next.length);
            for(let i = 0; i < common; i++) U.patch_node(doms[i], oldVnodes[i], next[i]);
            for(let i = common; i < next.length; i++) end.parentNode.insertBefore(V.urn(next[i]), end);
            for(let i = common; i < doms.length; i++) {
                U.dispose_subtree(doms[i]);
                doms[i].remove();
            }
            return next;
        }
        if(start.__uni_key_ranges) start.__uni_key_ranges.clear();
        U.clear_range(start, end);
        start.after(V.urn(next));
        return next;
    }
    // Keyed: match by key against persistent DOM ranges (key -> {first,last}).
    // Ranges let multi-node items -- fragments and component vnodes whose root
    // is a fragment or several elements -- move and be removed as a unit, so
    // component instances, focus, and input values survive reorders instead of
    // being rebuilt. Ranges are seeded during hydration (see $__uni_hydrate_node)
    // and created here for fresh renders.
    const ranges = U.key_ranges(start);
    const oldByKey = new Map();
    if(Array.isArray(oldVnodes)) {
        for(let i = 0; i < oldVnodes.length; i++) {
            const k = U.vnode_key(oldVnodes[i]);
            if(k != null) oldByKey.set(k, oldVnodes[i]);
        }
        // Seed any missing ranges from the live DOM: computed-slot lists
        // hydrated through the fresh-render path never got their ranges
        // recorded, and without them every update appends duplicates
        // instead of reconciling (old nodes are never matched or removed).
        // Positional seeding is only sound when each old vnode owns exactly
        // one live element, so require the counts to line up exactly.
        if(oldVnodes.length > 0) {
            const doms = [];
            let n = start.nextSibling;
            while(n && n !== end) {
                if(n.nodeType === 1) doms.push(n);
                n = n.nextSibling;
            }
            if(doms.length === oldVnodes.length) {
                for(let i = 0; i < oldVnodes.length; i++) {
                    const k = U.vnode_key(oldVnodes[i]);
                    if(k != null && !ranges.has(k)) ranges.set(k, { first: doms[i], last: doms[i] });
                }
            }
        }
    }
    let anchor = start;
    const newVnodes = [];
    const kept = new Set();
    for(let i = 0; i < next.length; i++) {
        const nv = next[i];
        const nk = U.vnode_key(nv);
        const before = anchor.nextSibling ? anchor.nextSibling : end;
        let range = nk != null ? ranges.get(nk) : null;
        if(nk != null && range && oldByKey.has(nk)) {
            const ov = oldByKey.get(nk);
            oldByKey.delete(nk);
            range = U.update_keyed_range(range, ov, nv);
            ranges.set(nk, range);
            if(range.first !== before) U.range_move(range, before);
            if(range.first && range.first.nodeType === 1) range.first.__uni_vnode_key = nk;
            kept.add(nk);
            anchor = range.last;
        } else {
            const rendered = V.urn(nv);
            let first = rendered, last = rendered;
            if(rendered.nodeType === 11) { first = rendered.firstChild; last = rendered.lastChild; }
            start.parentNode.insertBefore(rendered, before);
            if(nk != null && first) ranges.set(nk, { first, last });
            if(nk != null && first && first.nodeType === 1) first.__uni_vnode_key = nk;
            if(nk != null) kept.add(nk);
            anchor = last || anchor;
        }
        newVnodes.push(nv);
    }
    const stale = [];
    ranges.forEach((r, k) => { if(!kept.has(k)) stale.push(k); });
    for(const k of stale) { U.range_remove(ranges.get(k)); ranges.delete(k); }
    return newVnodes;
})
V.urn = ((v, parentNs) => {
    if(v == null || v === false || v === true) return document.createTextNode("");
    if(U.is_state(v)) {
        const start = document.createComment("s");
        const end = document.createComment("e");
        const f = document.createDocumentFragment();
        f.appendChild(start);
        f.appendChild(end);
        let oldVnodes = null;
        v.subscribe((next) => {
            if(start.__uni_slot_inst) { U.dispose(start.__uni_slot_inst); start.__uni_slot_inst = null; }
            U.last_mount_instance = null;
            oldVnodes = U.reconcile_list(start, end, next, oldVnodes);
            if(U.last_mount_instance) start.__uni_slot_inst = U.last_mount_instance;
        });
        U.last_mount_instance = null;
        oldVnodes = U.reconcile_list(start, end, v.value, oldVnodes);
        if(U.last_mount_instance) start.__uni_slot_inst = U.last_mount_instance;
        return f;
    }
    if(v.nodeType) return v;
    if(Array.isArray(v)) {
        const f = document.createDocumentFragment();
        for(let i = 0; i < v.length; i++) f.appendChild(V.urn(v[i], parentNs));
        return f;
    }
    if(typeof v === "string" || typeof v === "number") return document.createTextNode("" + v);
    if(v && v.__uni_html !== undefined) {
        const tpl = document.createElement("template");
        tpl.innerHTML = v.__uni_html;
        return tpl.content.cloneNode(true);
    }
    if(v && v.t !== undefined) {
        if(v.t === "__uni_uc") {
            const { name, props, comp } = v.p;
            const container = document.createElement("div");
            if(comp) {
                U.mount(container, comp, props);
                const f = document.createDocumentFragment();
                while(container.firstChild) f.appendChild(container.firstChild);
                return f;
            }
            // Legacy name-dispatch vnode (no client function reference).
            U.dispatch(name, container, props);
            return container;
        }
        if(v.t === V.ur.Fragment) {
            const f = document.createDocumentFragment();
            for(let i = 0; i < (v.c || []).length; i++) f.appendChild(V.urn(v.c[i], parentNs));
            return f;
        }
        if(v.t === "__uni_outlet") {
            // A router layout's outlet: the nested route wrappers are not part of
            // this component's vnode tree (the nested router owns them), so a
            // fresh render contributes nothing here. Hydration adopts the SSR'd
            // wrappers (see $__uni_hydrate_node).
            return document.createComment("outlet");
        }
        if(v.t === "__uni_portal") {
            const container = document.createElement("div");
            document.body.appendChild(container);
            U.tag_portal(container, v.p);
            U.register_portal(container);
            const children = v.c || [];
            for(let i = 0; i < children.length; i++) container.appendChild(V.urn(children[i]));
            // Rescan after the children exist: tag_portal's scan ran while the
            // container was still empty, so a modal would never lock the page.
            U.inert_scan();
            return container;
        }
        if(typeof v.t === "function") {
            const nextProps = v.p ? { ...v.p } : {};
            if(v.c && v.c.length) nextProps.children = v.c.length === 1 ? v.c[0] : v.c;
            return V.urn(v.t(nextProps), parentNs);
        }
        // Inherit the SVG/MathML namespace from the parent when the tag is not
        // itself a namespace root, so `<svg><path/></svg>` creates the `path`
        // in the SVG namespace (otherwise it is an inert HTML element and the
        // icon renders blank).
        const ns = U.ns[v.t] || parentNs || null;
        const e = ns ? document.createElementNS(ns, v.t) : document.createElement(v.t);
        const props = v.p || {};
        for(const k in props) U.apply_prop(e, k, props[k]);
        const children = v.c || [];
        for(let i = 0; i < children.length; i++) e.appendChild(V.urn(children[i], ns));
        U.fix_select_value(e, props);
        if(e.$__uni_ref !== undefined) {
            U.assign_ref(e, e.$__uni_ref);
            delete e.$__uni_ref;
        }
        return e;
    }
    return document.createTextNode("" + v);
})
U.hydrate_children = ((parent, values) => {
    if(!parent) return;
    const list = Array.isArray(values) ? values : [ values ];
    let dom = parent.firstChild;
    for(let i = 0; i < list.length; i++) {
        dom = U.hydrate_node(parent, dom, list[i]);
    }
})
U.hydrate_node = ((parent, dom, v) => {
    if(v == null || v === false || v === true) return dom;
    if(Array.isArray(v)) {
        if(dom && dom.nodeType === 8 && dom.nodeValue === "s") {
            const start = dom;
            let cur = start.nextSibling;
            while(cur && (cur.nodeType !== 8 || cur.nodeValue !== "e")) cur = cur.nextSibling;
            const end = cur;
            cur = start.nextSibling;
            for(let i = 0; i < v.length; i++) {
                cur = U.hydrate_node(parent, cur, v[i]);
            }
            return end ? end.nextSibling : cur;
        }
        let cur = dom;
        if (!cur && parent) {
            parent.appendChild(V.urn(v));
            return null;
        }
        for(let i = 0; i < v.length; i++) {
            cur = U.hydrate_node(parent, cur, v[i]);
        }
        return cur;
    }
    if(U.is_state(v)) {
        if(dom && dom.nodeType === 8 && dom.nodeValue === "s") {
            const start = dom;
            let cur = start.nextSibling;
            while(cur && (cur.nodeType !== 8 || cur.nodeValue !== "e")) cur = cur.nextSibling;
            const end = cur;
            v.subscribe((next) => {
                U.clear_range(start, end);
                start.after(V.urn(next));
            });
            return end ? end.nextSibling : null;
        }
        const start = document.createComment("s");
        const end = document.createComment("e");
        const stateVal = v.value;
        // SSR'd vnode (universal child or plain element) rendered inline without
        // markers: adopt the existing nodes in place instead of appending a
        // duplicate copy. Wrap them in markers so later updates can swap them out.
        // A component/fragment value can render SEVERAL SSR nodes for one vnode,
        // so the end marker must close after the whole range -- hydrating first
        // and placing `end` at dom.nextSibling cut the range short and shifted
        // every following sibling onto the wrong node.
        const stateIsVnode = stateVal && typeof stateVal === "object" && stateVal.t !== undefined;
        const stateVnodeIsMulti = stateVal && (stateVal.t === "__uni_uc" || stateVal.t === V.ur.Fragment || typeof stateVal.t === "function");
        if(dom && stateIsVnode && (stateVnodeIsMulti || dom.nodeType === 1)) {
            if(parent) parent.insertBefore(start, dom);
            let after;
            if(stateVal.t === "__uni_uc") {
                if(stateVal.p.comp) {
                    after = U.mount(dom, stateVal.p.comp, stateVal.p.props, "root");
                    // Record the instance mounted for this slot value so replacing
                    // the slot can dispose it. A portal moves its DOM out of the
                    // range, so clear_range alone cannot reach (and unmount) it.
                    if(U.last_mount_instance) start.__uni_slot_inst = U.last_mount_instance;
                } else {
                    U.dispatch(stateVal.p.name, dom, stateVal.p.props, "root");
                }
            } else if(stateVal.t === V.ur.Fragment) {
                after = U.hydrate_node(parent, dom, stateVal.c || []);
            } else if(typeof stateVal.t === "function") {
                const nextProps = stateVal.p ? { ...stateVal.p } : {};
                if(stateVal.c && stateVal.c.length) nextProps.children = stateVal.c.length === 1 ? stateVal.c[0] : stateVal.c;
                after = U.hydrate_node(parent, dom, stateVal.t(nextProps));
            } else {
                const props = stateVal.p || {};
                for(const k in props) U.apply_prop(dom, k, props[k]);
                if(stateVal.c && stateVal.c.length) U.hydrate_children(dom, stateVal.c);
                // An element rendered through a reactive slot needs the same ref
                // handling as the generic element branch, otherwise a `ref`
                // callback on such an element is never invoked at hydration.
                if(dom.$__uni_ref !== undefined) {
                    U.assign_ref(dom, dom.$__uni_ref);
                    delete dom.$__uni_ref;
                }
                after = dom.nextSibling;
            }
            if(after === undefined) after = dom.nextSibling;
            if(parent) parent.insertBefore(end, after || null);
            v.subscribe((next) => {
                if(start.__uni_slot_inst) { U.dispose(start.__uni_slot_inst); start.__uni_slot_inst = null; }
                U.clear_range(start, end);
                U.last_mount_instance = null;
                start.after(V.urn(next));
                // Remember the instance mounted for the NEW value so the next
                // replacement can dispose it (a portal's DOM is not in the range).
                if(U.last_mount_instance) start.__uni_slot_inst = U.last_mount_instance;
            });
            return end.nextSibling;
        }
        // Reactive value that is an SSR children blob (`U.html`):
        // adopt the server-rendered nodes in place and wrap them in markers.
        // Fresh-rendering the blob (the generic path below) sets innerHTML from
        // the blob's template text, which replaces the real SSR DOM -- including
        // nested component boundary elements -- with literal template tags, so
        // the nested components' dispatches then find no target.
        if(stateVal && stateVal.__uni_html !== undefined && dom && dom.nodeType === 1) {
            if(parent) parent.insertBefore(start, dom);
            let cur = dom;
            let nblob = stateVal.__uni_count || 0;
            while(nblob > 0 && cur) { cur = cur.nextSibling; nblob--; }
            if(parent) parent.insertBefore(end, cur);
            v.subscribe((next) => {
                U.clear_range(start, end);
                start.after(V.urn(next));
            });
            return end.nextSibling;
        }
        // List state: adopt the SSR-rendered range in place instead of
        // re-rendering. Usually the first SSR node is an element; it can be a
        // text node when the first item is a component/fragment whose root starts
        // with text (leading whitespace). A list that SSR did not render at all
        // (e.g. a computed list the server could not fold) leaves only
        // whitespace there, so for plain-element items a text node means "no SSR
        // range" and must fall through to the fresh-render path. Empty lists
        // render nothing and must not consume the following sibling's node.
        const firstListItem = (stateVal && stateVal.length > 0) ? stateVal[0] : null;
        const firstItemCanStartWithText = firstListItem && typeof firstListItem === "object"
            && (firstListItem.t === "__uni_uc" || firstListItem.t === V.ur.Fragment || typeof firstListItem.t === "function");
        if(Array.isArray(stateVal) && stateVal.length > 0 && dom && (dom.nodeType === 1 || firstItemCanStartWithText)) {
            if(parent) parent.insertBefore(start, dom);
            let cur = dom;
            const adopted = [];
            // Record each keyed item's adopted DOM range so subsequent client
            // updates can move/patch items by key instead of rebuild.
            const ranges = U.key_ranges(start);
            for(let i = 0; i < stateVal.length; i++) {
                const nv = stateVal[i];
                const first = cur;
                const nk = U.vnode_key(nv);
                if(nk != null && first && first.nodeType === 1) {
                    first.__uni_vnode_key = nk;
                }
                cur = U.hydrate_node(parent, cur, nv);
                if(nk != null && first && first.parentNode === parent && cur !== first) {
                    const last = cur ? cur.previousSibling : parent.lastChild;
                    if(last && last !== start) ranges.set(nk, { first, last });
                }
                adopted.push(nv);
            }
            if(parent) parent.insertBefore(end, cur);
            let tracked = adopted;
            v.subscribe((next) => {
                if(start.__uni_slot_inst) { U.dispose(start.__uni_slot_inst); start.__uni_slot_inst = null; }
                U.last_mount_instance = null;
                tracked = U.reconcile_list(start, end, next, tracked);
                if(U.last_mount_instance) start.__uni_slot_inst = U.last_mount_instance;
            });
            return end.nextSibling;
        }
        // A reactive value that rendered nothing on the server (a null/false/true
        // conditional, or an empty list) owns no SSR node, so `dom` belongs to
        // the NEXT client vnode: place empty markers without consuming it.
        // Removing it here deleted the following whitespace/Field node and
        // shifted hydration onto the Button (the Field mounted into the
        // <button> root).
        const emptyVal = v.value == null || v.value === false || v.value === true || (Array.isArray(v.value) && v.value.length === 0);
        if(parent) {
            if(dom) { parent.insertBefore(end, dom); parent.insertBefore(start, end); }
            else { parent.appendChild(start); parent.appendChild(end); }
        }
        // An array that had no SSR range (e.g. a checklist empty at render) must
        // reconcile on update instead of clear-and-rebuild: rebuilding replaces
        // the DOM nodes, so an input inside the list loses focus on every
        // keystroke. Scalars keep the clear-and-rebuild path.
        let tracked = Array.isArray(v.value) ? v.value : null;
        v.subscribe((next) => {
            if(start.__uni_slot_inst) { U.dispose(start.__uni_slot_inst); start.__uni_slot_inst = null; }
            if(Array.isArray(next)) {
                U.last_mount_instance = null;
                tracked = U.reconcile_list(start, end, next, tracked);
                if(U.last_mount_instance) start.__uni_slot_inst = U.last_mount_instance;
            } else {
                U.clear_range(start, end);
                U.last_mount_instance = null;
                start.after(V.urn(next));
                if(U.last_mount_instance) start.__uni_slot_inst = U.last_mount_instance;
            }
        });
        if(!emptyVal) {
            U.last_mount_instance = null;
            start.after(V.urn(v.value));
            if(U.last_mount_instance) start.__uni_slot_inst = U.last_mount_instance;
            // Remove original SSR node that was replaced by state markers to
            // prevent text/element doubling when hydration re-renders the value.
            if(dom && dom.parentNode === parent) { U.dispose_subtree(dom); dom.remove(); }
        }
        return end.nextSibling;
    }
    if(typeof v === "string" || typeof v === "number") {
        const nextText = "" + v;
        if(dom && dom.nodeType === 3) {
            const got = dom.textContent;
            if(got === nextText) return dom.nextSibling;
            // The HTML parser merges adjacent server text nodes, so one server
            // text node can hold several client text vnodes' worth of text.
            // Consume only this vnode's prefix and leave the remainder for the
            // next vnode; overwriting here misaligned every following node
            // (source of the "text node differs" flood and div-vs-p mismatches).
            if(nextText.length > 0 && got.length > nextText.length && got.indexOf(nextText) === 0) {
                const rest = dom.nextSibling;
                dom.textContent = nextText;
                const remainder = document.createTextNode(got.slice(nextText.length));
                if(parent) parent.insertBefore(remainder, rest); else dom.after(remainder);
                return remainder;
            }
            // The opposite: this vnode's text spans more than the server node
            // (server kept them separate). Absorb following text siblings.
            if(nextText.length > got.length && nextText.indexOf(got) === 0) {
                let acc = got;
                let cur = dom.nextSibling;
                while(cur && cur.nodeType === 3 && acc.length < nextText.length) {
                    acc += cur.textContent;
                    const nx = cur.nextSibling;
                    cur.remove();
                    cur = nx;
                }
                if(acc === nextText) {
                    dom.textContent = nextText;
                    return dom.nextSibling;
                }
            }
            U.warn_hydration("text node differs from SSR", nextText, got);
            dom.textContent = nextText;
            return dom.nextSibling;
        }
        const n = document.createTextNode(nextText);
        if(parent) { if(dom) parent.insertBefore(n, dom); else parent.appendChild(n); }
        return dom;
    }
    if(v && v.__uni_html !== undefined) {
        // Adopt the server-rendered children blob. Advance past `__uni_count`
        // top-level nodes so following sibling vnodes stay aligned (previously
        // this returned the cursor unchanged, so the next sibling mis-adopted
        // the children's DOM — e.g. Tooltip lost its trigger button).
        let n = v.__uni_count || 0;
        let cur = dom;
        while(n > 0 && cur) { cur = cur.nextSibling; n--; }
        return cur;
    }
    if(v && v.t !== undefined) {
        if(v.t === "__uni_uc") {
            const { name, props, comp } = v.p;
            if(comp) {
                // Hydrate the component's whole SSR node range. `dom` may be a
                // text node when the component's root is a fragment/multi-node
                // (e.g. <>{a}{b}</>), so do not require it to be an element.
                if(dom) {
                    const next = U.mount(dom, comp, props, "root");
                    return next || dom.nextSibling;
                }
                const container = document.createElement("div");
                if(parent) parent.insertBefore(container, dom);
                U.mount(container, comp, props);
                return dom;
            }
            if(dom && dom.nodeType === 1) {
                U.dispatch(name, dom, props, "root");
                return dom.nextSibling;
            }
            const container = document.createElement("div");
            if(parent) parent.insertBefore(container, dom);
            U.dispatch(name, container, props);
            return dom;
        }
        if(v.t === "__uni_portal") {
            // SSR renders portal children inline (no body on the server). During
            // hydration the SSR'd nodes sit at `dom`; hydrate them in place, then
            // MOVE that range into a container appended to document.body so the
            // content escapes overflow/transform clipping by its ancestors.
            const container = document.createElement("div");
            document.body.appendChild(container);
            U.tag_portal(container, v.p);
            U.register_portal(container);
            const children = v.c || [];
            if(!dom) {
                for(let i = 0; i < children.length; i++) container.appendChild(V.urn(children[i]));
                U.inert_scan();
                return dom;
            }
            const startDom = dom;
            let cur = startDom;
            for(let i = 0; i < children.length; i++) {
                cur = U.hydrate_node(parent, cur, children[i]);
            }
            let node = startDom;
            while(node && node !== cur) {
                const next = node.nextSibling;
                if(U.moving_nodes) U.moving_nodes.add(node);
                container.appendChild(node);
                node = next;
            }
            // Rescan now that the moved modal content is in place (see $_urn).
            U.inert_scan();
            return cur;
        }
        if(v.t === V.ur.Fragment) return U.hydrate_node(parent, dom, v.c || []);
        if(v.t === "__uni_outlet") {
            // Consume the SSR'd nested-route wrappers at the outlet position so
            // the layout's hydration leaves them in place for the nested router.
            let cur = dom;
            while(cur && cur.nodeType === 1 && cur.classList && cur.classList.contains("chx-route")) {
                cur = cur.nextSibling;
            }
            return cur;
        }
        if(typeof v.t === "function") {
            const nextProps = v.p ? { ...v.p } : {};
            if(v.c && v.c.length) nextProps.children = v.c.length === 1 ? v.c[0] : v.c;
            return U.hydrate_node(parent, dom, v.t(nextProps));
        }
            if(!dom || dom.nodeType !== 1) {
                if(!dom && parent) {
                    const e = V.urn(v);
                    parent.appendChild(e);
                }
                return dom;
            }
            const e = dom;
        const expectedTag = typeof v.t === "string" ? v.t : null;
        if(expectedTag && e.tagName && e.tagName.toLowerCase() !== expectedTag) {
            U.warn_hydration("element tag differs from SSR (" + expectedTag + " vs " + e.tagName.toLowerCase() + ")", expectedTag, e.tagName.toLowerCase());
            // Self-correct: replace the wrong SSR element (and its subtree) with
            // a freshly rendered one so the DOM shape matches the client vnode.
            // Previously the vnode's props/children were applied to the wrong
            // tag, so a rich-text <div> stayed the SSR's "Add item" <button>.
            const fresh = V.urn(v);
            if(e.parentNode) {
                e.parentNode.replaceChild(fresh, e);
            }
            return fresh ? fresh.nextSibling : null;
        }
        const props = v.p || {};
        for(const k in props) U.apply_prop(e, k, props[k]);
        if(v.c && v.c.length) {
            U.hydrate_children(e, v.c);
        }
        U.fix_select_value(e, props);
        if(e.$__uni_ref !== undefined) {
            U.assign_ref(e, e.$__uni_ref);
            delete e.$__uni_ref;
        }
        return e.nextSibling;
    }
    return dom;
})
U.mount = ((host, comp, props, mode = "children") => {
    if(!host) {
        U.error("cannot mount universal component without a host");
    }
    if(typeof comp !== "function") {
        U.error("universal component factory is invalid", typeof comp);
    }
    // Set up instance tracking for effects. Prefer the mount-stack parent; when
    // a component is dispatched as an independent top-level boundary (no stack
    // parent), derive the parent from DOM ancestry so context and disposal still
    // follow the rendered tree.
    const prevInstance = U.current_instance;
    let parentInstance = prevInstance;
    if(!parentInstance && host && host.parentElement) {
        parentInstance = U.find_parent_instance(host);
    }
    // Ownership-driven remount: if this host already owns an instance (e.g. a
    // re-dispatch of the same boundary), dispose it first so effects and
    // subscriptions from the previous instance cannot leak. Exception: when the
    // existing owner IS the instance currently rendering us, the host element is
    // shared because this component's root is another component (root = InputGroup).
    // Disposing it would clear the parent's state-signal subscribers, freezing the
    // parent's DOM bindings after hydration.
    if(host.$__uni_instance && host.$__uni_instance !== parentInstance) {
        U.dispose(host.$__uni_instance);
        host.$__uni_instance = null;
    }
    const inst = { parent: parentInstance, children: [], _disposables: [], _resources: [], _contexts: {}, host: host };
    host.$__uni_instance = inst;
    if(parentInstance) parentInstance.children.push(inst);
    // Own the render context for the component body: current instance, error
    // boundary, and resource owner all become `inst`, saved atomically.
    U.push_ctx({ instance : inst, boundary : inst, renderInstance : inst });
    let out;
    try {
        out = comp(props || {});
    } catch(err) {
        // Use console.warn (not error) so the error boundary catch doesn't
        // trigger Playwright's pageerror listener -- the boundary handles it.
        console.warn("[universal] component render failed:", err.message || err);
        // Look for the nearest error boundary: start with this instance,
        // then walk up the parent chain
        let boundary = inst;
        while(boundary) {
            if(boundary.errorFallback) {
                out = U.render_fallback(boundary, props, err);
                break;
            }
            boundary = boundary.parent;
        }
        if(!out) {
            out = U.default_fallback(props, err);
        }
    }
    // The body has run: drop render ownership and boundary, but keep
    // current_instance = inst through hydration so child dispatches parent here.
    const frame = U.peek_ctx();
    U.render_instance = frame ? frame.renderInstance : null;
    U.current_boundary = frame ? frame.boundary : null;
    // Ref forwarding: if the parent passed a ref prop, forward it to the
    // component's root DOM element after hydration
    const refVal = props && props.ref ? props.ref : null;
    // Keep current_instance = inst during hydration so child components
    // dispatched via $_uni_dispatch correctly parent to this instance
    if(mode === "root") {
        const parent = host.parentNode;
        if(!parent) {
            U.error("cannot hydrate universal root without a parent element", host.tagName ? host.tagName.toLowerCase() : "unknown");
        }
        // Comment boundary (table-context components): the component's own root
        // element starts right after the marker. Text-node hosts (fragment /
        // multi-node root) and element hosts hydrate from the host itself.
        const isCommentHost = host.nodeType === 8;
        const startDom = isCommentHost ? host.nextSibling : host;
        // Keep current_instance = inst while hydrating the component's own
        // output so nested child components parent to this instance (needed for
        // scoped context and disposal). Restore afterwards.
        const next = U.hydrate_node(parent, startDom, out);
        U.pop_ctx();
        // `startDom` may be a text node when the component's SSR range starts
        // with text (a fragment / multi-node root). Track the first element
        // inside the hydrated range so disposal still works; fall back to the
        // parent.
        let trackedEl = startDom;
        if(!startDom || startDom.nodeType !== 1) {
            let scan = startDom;
            while(scan && scan !== next && scan.nodeType !== 1) scan = scan.nextSibling;
            trackedEl = (scan && scan !== next) ? scan : parent;
        }
        // Expose the instance on the tracked root element so descendant
        // components resolve their parent via DOM ancestry (context/disposal).
        if(trackedEl && trackedEl.nodeType === 1) trackedEl.$__uni_instance = inst;
        U.track_instance(trackedEl, inst);
        // Layout effects run synchronously before paint
        if(inst.layoutEffects && inst.layoutEffects.length) U.run_effects(inst, inst.layoutEffects);
        if(inst.effects && inst.effects.length) U.run_effects(inst, inst.effects);
        // Ref forwarding for root mode
        if(refVal) U.assign_ref(trackedEl, refVal);
        U.last_mount_instance = inst;
        return next;
    }
    U.hydrate_children(host, [ out ]);
    // Restore instance AFTER hydration -- child components dispatched during
    // hydration need $_uni_current_instance set to this inst for parent linking
    U.pop_ctx();
    // Track instance for unmount cleanup via MutationObserver.
    // During SSR hydration, prefer the [data-chx-i] boundary element.
    // During dynamic re-renders (via $_urn), `host` is a temporary container
    // that never enters the DOM -- track its first element child instead.
    let trackedEl = host;
    if(host.querySelector) {
        trackedEl = host.querySelector("[data-chx-i]");
    }
    if(!trackedEl || trackedEl === host) {
        // Dynamic component: find the first element child (the component root)
        let child = host.firstChild;
        while(child && child.nodeType !== 1) child = child.nextSibling;
        if(child) trackedEl = child;
    }
    U.track_instance(trackedEl, inst);
    // Layout effects run synchronously before paint
    if(inst.layoutEffects && inst.layoutEffects.length) U.run_effects(inst, inst.layoutEffects);
    if(inst.effects && inst.effects.length) U.run_effects(inst, inst.effects);
    // Ref forwarding: assign the ref prop to the component's root DOM element
    if(refVal && trackedEl && trackedEl !== host) {
        U.assign_ref(trackedEl, refVal);
    }
    U.last_mount_instance = inst;
})
// Owner tree cleanup: dispose all effects, subscriptions, and child instances
U.dispose = ((inst) => {
    if(!inst) return;
    // Guard against re-entrant/cyclic disposal: removing a portal container
    // disposes the instances inside it, which can point back at `inst`.
    if(inst._disposed) return;
    inst._disposed = true;
    // Dispose children first (depth-first)
    for(let i = 0; i < inst.children.length; i++) {
        U.dispose(inst.children[i]);
    }
    inst.children = [];
    // Run cleanup functions for effects
    if(inst.effects) {
        for(let i = 0; i < inst.effects.length; i++) {
            const eff = inst.effects[i];
            if(eff.cleanup) {
                try { eff.cleanup(); } catch(err) { console.error("[universal] effect cleanup failed:", err); }
            }
            // Unsubscribe from deps
            if(eff.depUnsubs) {
                for(let j = 0; j < eff.depUnsubs.length; j++) {
                    try { eff.depUnsubs[j](); } catch(err) {}
                }
            }
        }
        inst.effects = [];
    }
    if(inst.layoutEffects) {
        for(let i = 0; i < inst.layoutEffects.length; i++) {
            const eff = inst.layoutEffects[i];
            if(eff.cleanup) {
                try { eff.cleanup(); } catch(err) { console.error("[universal] layout effect cleanup failed:", err); }
            }
            if(eff.depUnsubs) {
                for(let j = 0; j < eff.depUnsubs.length; j++) {
                    try { eff.depUnsubs[j](); } catch(err) {}
                }
            }
        }
        inst.layoutEffects = [];
    }
    // Dispose custom disposables (registered via $_r.useUnmount or similar)
    if(inst._disposables) {
        for(let i = 0; i < inst._disposables.length; i++) {
            try { inst._disposables[i](); } catch(err) {}
        }
        inst._disposables = [];
    }
    // Remove portal containers owned by this component. They live in
    // document.body, so they are not part of the disposed DOM subtree.
    if(inst._portals) {
        let removedAny = false;
        for(let i = 0; i < inst._portals.length; i++) {
            const container = inst._portals[i];
            try {
                if(container) {
                    if(container.hasAttribute("data-uni-modal")) removedAny = true;
                    if(container.$__uni_inert_observer) { container.$__uni_inert_observer.disconnect(); container.$__uni_inert_observer = null; }
                    U.dispose_deep(container);
                    if(container.parentNode) container.parentNode.removeChild(container);
                }
            } catch(err) {}
        }
        inst._portals = [];
        // A removed modal container no longer reports as visible, but nothing
        // triggers a rescan by itself (the tag-portal observer watched the
        // container that just left the DOM). Recompute so the background does
        // not stay inert after the modal is gone.
        if(removedAny) U.inert_scan();
    }
    // Dispose render-scoped resources (state signals and computeds created by
    // this component). Dropping their subscribers lets the whole graph become
    // unreachable; without this, a long-lived signal would retain every
    // computed/effect ever bound to a removed component.
    if(inst._resources) {
        for(let i = 0; i < inst._resources.length; i++) {
            const res = inst._resources[i];
            try { if(res && res.$_dispose) res.$_dispose(); } catch(err) {}
        }
        inst._resources = [];
    }
    // Drop the cleanup-observer registration (keyed on the tracked host, which
    // may be a detached container the MutationObserver can never see).
    if(inst._has_tracked && U.cleanup_observer) {
        U.cleanup_observer.observed.delete(inst._tracked_el);
    }
    inst._has_tracked = false;
    inst._tracked_el = null;
    // Remove from parent
    if(inst.parent && inst.parent.children) {
        const idx = inst.parent.children.indexOf(inst);
        if(idx >= 0) inst.parent.children.splice(idx, 1);
    }
    inst.parent = null;
})
// Disposal driven by the reconciler: before the reconciler removes DOM it
// explicitly disposes every component instance in the affected subtree. This
// makes teardown deterministic (triggered by the operation that removes the
// nodes) instead of relying solely on the MutationObserver heuristic below.
// The observer remains as a safety net for removals that bypass the runtime.
// Disposes every component instance owned by `node`'s subtree. Instances are
// found via the `$__uni_instance` property (set on the hydration boundary or
// the component's root element), so this works for both the `<span data-chx-i>`
// wrapper and a comment/table boundary. Falls back to the observer map for
// instances whose host element is no longer reachable.
U.dispose_deep = ((node) => {
    const observed = U.cleanup_observer && U.cleanup_observer.observed;
    const walk = (el) => {
        if(!el || el.nodeType !== 1) return;
        if(el.$__uni_instance) {
            U.dispose(el.$__uni_instance);
            el.$__uni_instance = null;
        }
        if(observed) {
            const inst = observed.get(el);
            if(inst) { U.dispose(inst); observed.delete(el); }
        }
        // Release refs held by removed elements: a callback ref is invoked with
        // null (and an object ref's `.current` cleared), matching React.
        if(el.$__uni_ref_fn) {
            const refFn = el.$__uni_ref_fn;
            delete el.$__uni_ref_fn;
            try { refFn(null); } catch(err) { console.error("[universal] ref callback failed on unmount:", err); }
        }
        if(el.$__uni_ref_obj) {
            const refObj = el.$__uni_ref_obj;
            delete el.$__uni_ref_obj;
            try { refObj.current = null; } catch(err) {}
        }
        // Drop reactive prop subscriptions made by $__uni_apply_prop. Without
        // this, a removed element kept a live subscription to a (parent-owned)
        // signal and was patched forever after -- a subscriber leak that grows
        // with every mount/unmount cycle.
        if(el.$__uni_prop_subs) {
            const subs = el.$__uni_prop_subs;
            el.$__uni_prop_subs = null;
            for(const pk in subs) { try { subs[pk](); } catch(err) {} }
        }
        for(let c = el.firstChild; c; c = c.nextSibling) {
            if(c.nodeType === 1) walk(c);
        }
    };
    walk(node);
})
U.dispose_subtree = ((node) => {
    if(!node || node.nodeType !== 1) return;
    U.dispose_deep(node);
})
// MutationObserver to detect DOM removal and clean up owner trees
U.cleanup_observer = (() => {
    if(typeof MutationObserver === "undefined") return null;
    const observed = new Map();
    // Nodes that are being relocated on purpose (e.g. portal content moved
    // into a body-appended container during hydration). A move shows up as a
    // childList removal, which would otherwise be mistaken for an unmount and
    // dispose the freshly-hydrated owner instance.
    U.moving_nodes = new Set();
    const observer = new MutationObserver((mutations) => {
        for(let i = 0; i < mutations.length; i++) {
            const removed = mutations[i].removedNodes;
            for(let j = 0; j < removed.length; j++) {
                const node = removed[j];
                if(node.nodeType !== 1) continue;
                if(U.moving_nodes.has(node)) {
                    U.moving_nodes.delete(node);
                    continue;
                }
                // Dispose every component instance in the removed subtree
                // (wrapper spans and comment/table boundaries alike).
                U.dispose_deep(node);
            }
        }
    });
    // A bundle may be emitted in <head> (StaticSite/web::App) where
    // document.body is still null. Observing documentElement is equivalent
    // for subtree childList mutations and keeps the runtime defined; a guard
    // that returned early here would leave $__uni_track_instance undefined
    // and break every mount on the page.
    observer.observe(document.body || document.documentElement, { childList: true, subtree: true });
    return { observer, observed };
})()
U.track_instance = ((host, inst) => {
    // A component with no element in its mount container (portal/fragment-only
    // root) leaves `trackedEl` null; never key the observer map on null.
    if(host && U.cleanup_observer) {
        U.cleanup_observer.observed.set(host, inst);
    }
    // Record which host keyed this instance so disposal can drop it even when
    // the host never entered the document (the observer then never sees a
    // removal and the map entry would leak).
    if(inst) { inst._tracked_el = host; inst._has_tracked = true; }
})
V.uc = ((factory, props) => {
    if(typeof factory !== "function") {
        U.error("universal factory must be a function", typeof factory);
    }
    return V.urn(factory(props || {}));
})
window.$__universal_flush = function() {
    const q = U.hydration_queue;
    for(let i = 0; i < q.length; i++) {
        const obj = q[i];
        const fn = window[obj[0]];
        if(fn) {
            try {
                U.mount(obj[1], fn, obj[2], obj[3])
            } catch(err) {
                console.error("universal hydration failed for component", obj[0], err);
            }
        } else {
            // Component function not yet registered -- log and continue instead
            // of throwing, which would kill the entire flush loop.
            console.error("universal flush: missing component function", obj[0], "- dispatch was queued but fn was never registered");
        }
    }
};

// Public aliases: the namespace keys are the public suffixes, so one loop
// restores every entry point without spelling the long names again. These must
// be accessors, not copied values: current_instance, current_boundary,
// render_instance, current_tracker and batch_depth are reassigned constantly,
// and the old flat globals were the canonical storage every reader saw. A
// one-time copy froze the public names at their initial values. Accessors keep
// both directions live (generated code may read or write the public name).
const alias = (name, obj, key) => Object.defineProperty(window, name, {
    configurable: true,
    enumerable: true,
    get: () => obj[key],
    set: (value) => { obj[key] = value; }
});
for (const k in U) alias("$__uni_" + k, U, k);
for (const k in V) alias("$_" + k, V, k);
// Keys created lazily inside functions (after this loop has run) still need a
// live public alias, so declare those eagerly.
const lazy_keys = [ "boundary_map", "hydration_warn_count", "hydration_warned", "last_mount_instance" ];
for (const k of lazy_keys) alias("$__uni_" + k, U, k);
// Fail loudly if a namespace key ever lacks a live public name: generated code
// reads mutable state through these aliases, and a silent miss would freeze it.
for (const k in U) {
    const desc = Object.getOwnPropertyDescriptor(window, "$__uni_" + k);
    if(!desc || !desc.get || !desc.set) U.error("public alias is not live: $__uni_" + k);
}
for (const k of lazy_keys) {
    const desc = Object.getOwnPropertyDescriptor(window, "$__uni_" + k);
    if(!desc || !desc.get || !desc.set) U.error("public alias is not live: $__uni_" + k);
}
})();
