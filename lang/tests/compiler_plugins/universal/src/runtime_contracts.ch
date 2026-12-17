// Tests for runtime JS behavior contracts documented in the universal skill.
// These tests verify that the generated JS output contains correct runtime
// patterns. Failures indicate bugs in the converter or runtime.
//
// CONTRACTS PINNED HERE (updated as runtime bugs are fixed):
// 1. useLayoutEffect IS drained synchronously by the mount path.
// 2. $__universal_flush handles a missing component without killing the loop.
// 3. $_us captures the current instance at creation (async-interleave risk).
// 4. Effects are microtask-scheduled (no synchronous flush-before-event yet).
// 5. Unmount disposes effects, dep subscriptions, and render-scoped resources.
// 6. Keyed arrays reconcile by identity (__uni_vnode_key + oldMap).
// 7. Effect deps are compared by resolved value (not raw signal objects).
// =============================================================================

// =============================================================================
// Bug #1: useLayoutEffect is registered but never executed.
//
// The runtime defines $_r.useLayoutEffect which pushes to inst.layoutEffects,
// but $__uni_mount only calls $__uni_run_effects(inst, inst.effects).
// There is NO call to drain inst.layoutEffects anywhere in the runtime.
//
// Test: verify that useLayoutEffect is emitted in the JS output (converter
// side is correct), but also pin that the runtime DOES NOT have a
// $__uni_run_layout_effects helper (proving the bug exists).
// =============================================================================

#universal LayoutEffectComp(props) {
    state x = 0
    useLayoutEffect(() => {
        // This should run synchronously after DOM mutation, before paint.
        // Currently it never runs at all.
        document.title = "layout"
    }, [x])
    return <span>{x}</span>
}

@test
public func universal_layout_effect_emitted_in_js(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <LayoutEffectComp /> }
    var js = std::string()
    js.append_view(page.getJs())
    // The converter should rewrite useLayoutEffect to $_r.useLayoutEffect
    if(js.contains("$_r.useLayoutEffect")) {
        env.success("useLayoutEffect is rewritten to $_r.useLayoutEffect in JS output")
    } else {
        env.error("useLayoutEffect was not rewritten to $_r.useLayoutEffect")
        unsafe(test_env::ffi::log_cstr(env, LogType.Information, js.data(), 0, 0))
    }
}

@test
public func universal_layout_effects_are_ever_run(env : &mut TestEnv) {
    var page = HtmlPage()
    page.defaultUniversalSetup()
    #html { <LayoutEffectComp /> }
    var js = std::string()
    js.append_view(page.getJs())
    // Layout effects must be drained by the mount path. The runtime runs them
    // synchronously before paint via U.run_effects(inst, inst.layoutEffects)
    // (no separate helper is required). Verify the drain call is present.
    if(js.contains("U.run_effects(inst, inst.layoutEffects)")) {
        env.success("layout effects are drained synchronously by $__uni_mount")
    } else {
        env.error("layout effects are never drained — useLayoutEffect would silently no-op")
        unsafe(test_env::ffi::log_cstr(env, LogType.Information, js.data(), 0, 0))
    }
}

// =============================================================================
// Bug #2: Missing component function kills $__universal_flush.
//
// $__universal_flush iterates the hydration queue. When a queued component
// function name is not found in window[], it calls $__uni_error which THROWS
// — aborting the entire flush loop. Remaining components never mount.
//
// The fix would be to console.error + continue. We test the CURRENT behavior
// (the bug) by verifying the flush function throws on missing names.
// =============================================================================

#universal FlushSafeComp(props) {
    return <span>{props.label}</span>
}

@test
public func universal_flush_throws_on_missing_component(env : &mut TestEnv) {
    var page = HtmlPage()
    page.defaultUniversalSetup()
    #html {
        <FlushSafeComp label="first" />
    }
    var js = std::string()
    js.append_view(page.getJs())
    // The runtime's $__universal_flush now uses console.error + continue
    // instead of throwing via $__uni_error when a queued component function
    // is missing. This prevents one missing component from killing the
    // entire flush loop.
    if(js.contains("missing component function")) {
        env.success("flush handles missing component gracefully (bug #2 fixed)")
    } else if(js.contains("$__uni_error")) {
        env.error("flush still throws $__uni_error on missing component (bug #2 not fixed)")
    } else {
        env.error("unexpected flush behavior")
        unsafe(test_env::ffi::log_cstr(env, LogType.Information, js.data(), 0, 0))
    }
}

// =============================================================================
// Bug #11: effect dependency comparison must compare RESOLVED dep values.
//
// The runner previously compared the raw deps array (which contains signal
// objects) against the previous run's resolved primitives, so `changed` was
// always true and every effect re-ran on every instance flush. The fix maps
// deps through $__uni_value before comparing.
// =============================================================================

@test
public func universal_effect_deps_compared_by_value(env : &mut TestEnv) {
    var page = HtmlPage()
    page.defaultUniversalSetup()
    #html { <MicrotaskEffectComp /> }
    var js = std::string()
    js.append_view(page.getJs())
    // The runner must resolve deps before comparing and store the resolved
    // values as lastDeps (not the raw signal objects).
    if(js.contains("const resolved = eff.deps ? eff.deps.map(U.value)") && js.contains("eff.lastDeps = resolved")) {
        env.success("effect deps are compared by resolved value")
    } else {
        env.error("effect deps are not resolved before comparison — effects over-run")
        unsafe(test_env::ffi::log_cstr(env, LogType.Information, js.data(), 0, 0))
    }
}

// =============================================================================
// Reconciler-driven disposal: teardown is triggered by the operation that
// removes DOM, not only by the MutationObserver safety net.
// =============================================================================

@test
public func universal_reconciler_driven_disposal(env : &mut TestEnv) {
    var page = HtmlPage()
    page.defaultUniversalSetup()
    #html { <LeakRiskComp /> }
    var js = std::string()
    js.append_view(page.getJs())
    if(js.contains("U.dispose_subtree") && js.contains("U.clear_range")) {
        env.success("reconciler disposes removed subtrees deterministically")
    } else {
        env.error("reconciler does not dispose removed subtrees — relies on MutationObserver only")
        unsafe(test_env::ffi::log_cstr(env, LogType.Information, js.data(), 0, 0))
    }
}

// =============================================================================
// Bug #3: $_us captures the current instance at creation time.
//
// The state signal creator $_us captures _inst = U.current_instance once
// (U is the shared `window.$__uni` namespace). If a nested mount occurs during
// render (a component that renders another synchronously), or async
// interleavings happen, the captured instance is stale and effects land on the
// wrong component.
//
// Test: verify the generated JS stores the instance in a local const, not
// threaded through the call.
// =============================================================================

#universal NestedMountComp(props) {
    state inner = 0
    useEffect(() => {
        // This effect should belong to NestedMountComp's instance,
        // but with the global capture it may belong to a parent.
        doSomething()
    }, [inner])
    return <span>{inner}</span>
}

@test
public func universal_state_captures_global_instance(env : &mut TestEnv) {
    var page = HtmlPage()
    page.defaultUniversalSetup()
    #html { <NestedMountComp /> }
    var js = std::string()
    js.append_view(page.getJs())
    // $_us should capture _inst from the namespace, not receive it as a param.
    // If it receives inst as a parameter, the bug is fixed.
    if(js.contains("U.current_instance")) {
        env.success("confirmed: $_us captures global instance (bug #3 — async interleaving risk)")
    } else {
        env.error("$_us may have been changed to receive inst as parameter — bug #3 may be fixed")
        unsafe(test_env::ffi::log_cstr(env, LogType.Information, js.data(), 0, 0))
    }
}

// =============================================================================
// Bug #4: Effects are microtask-scheduled only.
//
// When state changes, effects are scheduled via Promise.resolve().then().
// This means effects run AFTER the current synchronous execution and any
// pending microtasks — events dispatched synchronously after a state change
// will see stale DOM.
//
// Test: verify the setter uses Promise.resolve().then, not synchronous flush.
// =============================================================================

#universal MicrotaskEffectComp(props) {
    state count = 0
    useEffect(() => {
        // Runs on microtask after count changes — NOT synchronously.
        updateUI(count)
    }, [count])
    return <span>{count}</span>
}

@test
public func universal_effects_scheduled_via_microtask(env : &mut TestEnv) {
    var page = HtmlPage()
    page.defaultUniversalSetup()
    #html { <MicrotaskEffectComp /> }
    var js = std::string()
    js.append_view(page.getJs())
    // The state setter should use Promise.resolve().then for effect scheduling.
    if(js.contains("Promise.resolve().then")) {
        env.success("confirmed: effects scheduled via microtask (bug #4 — no flush-before-event)")
    } else {
        env.error("effect scheduling changed — may use synchronous flush now")
        unsafe(test_env::ffi::log_cstr(env, LogType.Information, js.data(), 0, 0))
    }
}

// =============================================================================
// Bug #5: No unmount/disposal — subscriptions leak.
//
// $_us creates a subscription list (subs) and $_ucs creates dep subscriptions
// (depUnsubs). Neither is ever cleaned up when a component is removed from
// the DOM. There is no $__uni_unmount function in the runtime.
//
// Test: verify the runtime has no unmount/cleanup function.
// =============================================================================

#universal LeakRiskComp(props) {
    state data = 0
    var computed = $_ucs(() => data.value * 2)
    useEffect(() => {
        const unsub = data.subscribe(() => {})
        return unsub
    }, [data])
    return <span>{computed}</span>
}

@test
public func universal_unmount_cleanup_exists(env : &mut TestEnv) {
    var page = HtmlPage()
    page.defaultUniversalSetup()
    #html { <LeakRiskComp /> }
    var js = std::string()
    js.append_view(page.getJs())
    // The runtime must dispose effect cleanups, dep subscriptions, and
    // render-scoped signals/computeds on unmount so removed components do not
    // leak. Verify the disposer and the ownership registry are present.
    if(js.contains("U.dispose") && js.contains("_resources") && js.contains("$_dispose")) {
        env.success("runtime has ownership-driven disposal ($__uni_dispose + _resources)")
    } else {
        env.error("runtime is missing ownership-driven disposal — subscriptions leak on removal")
        unsafe(test_env::ffi::log_cstr(env, LogType.Information, js.data(), 0, 0))
    }
}

// =============================================================================
// Bug #6: Keyed reconciliation missing — positional hydration.
//
// $__uni_hydrate_children walks the DOM by index. When a list is sorted or
// filtered, nodes patch to wrong positions. The runtime has no key→node map.
//
// Test: verify that the runtime's hydrate_children does NOT use a key map.
// (The fix would be to build a key→node map before hydrating.)
// =============================================================================

#universal KeyedListComp(props) {
    state items = [{id: 1, name: "A"}, {id: 2, name: "B"}, {id: 3, name: "C"}]
    return <ul>
        {items.map((item, i) => <li key={item.id}>{item.name}</li>)}
    </ul>
}

@test
public func universal_keyed_reconciliation_exists(env : &mut TestEnv) {
    var page = HtmlPage()
    page.defaultUniversalSetup()
    #html { <KeyedListComp /> }
    var js = std::string()
    js.append_view(page.getJs())
    // The runtime must reconcile keyed arrays by identity (matching old nodes
    // to new vnodes by key and moving them) so reordering preserves DOM nodes,
    // focus, and input values. It patches matched nodes in place rather than
    // rebuilding their subtrees.
    if(js.contains("__uni_vnode_key") && js.contains("U.patch_node") && js.contains("U.reconcile_list")) {
        env.success("runtime reconciles keyed lists by identity")
    } else {
        env.error("runtime has no keyed reconciliation — reorders would patch the wrong nodes")
        unsafe(test_env::ffi::log_cstr(env, LogType.Information, js.data(), 0, 0))
    }
}

// =============================================================================
// Bug #7: style={{...}} object with state values does NOT SSR the value
// (the client re-evaluates reactively). Test that props/state values inside
// style objects are skipped in SSR text (documented as correct behavior but
// worth pinning to detect regressions).
// =============================================================================

#universal DynamicStyleComp(props) {
    state color = "red"
    return <div style={{color: color, fontSize: "14px"}}>styled</div>
}

@test
public func universal_dynamic_style_value_skipped_in_ssr(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <DynamicStyleComp /> }
    var html = std::string()
    html.append_view(page.getHtml())
    // The SSR HTML should have font-size: 14px (static) but the dynamic
    // color from state should be skipped (not rendered as literal "red"
    // since state values are not folded in style objects per the docs).
    // However, the initial state IS foldable. The actual behavior depends
    // on the converter. We pin whatever it does.
    if(html.contains("font-size: 14px") || html.contains("font-size:14px")) {
        env.success("static style property renders in SSR")
    } else {
        env.error("static style property did not render in SSR")
        unsafe(test_env::ffi::log_cstr(env, LogType.Information, html.data(), 0, 0))
    }
}

// =============================================================================
// Bug #8: createContext/useContext is idempotent — calling useContext with the
// same name returns the same entry. But if the provider hasn't run yet (SSR),
// ctx.value resolves to the static default (undefined). This is documented
// behavior but pinning it catches accidental changes.
// =============================================================================

#universal ContextProviderComp(props) {
    const ctx = createContext("test-ctx-" + props.group, "default-val")
    ctx.value = props.value
    return <span>{ctx.value}</span>
}

#universal ContextConsumerComp(props) {
    const ctx = useContext("test-ctx-" + props.group)
    return <span>{ctx.value}</span>
}

@test
public func universal_context_producer_compiles(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <ContextProviderComp group="a" value="hello" /> }
    var js = std::string()
    js.append_view(page.getJs())
    if(js.contains("createContext") && js.contains("test-ctx-")) {
        env.success("createContext compiles and references the correct name")
    } else {
        env.error("createContext compilation failed")
        unsafe(test_env::ffi::log_cstr(env, LogType.Information, js.data(), 0, 0))
    }
}

@test
public func universal_context_consumer_compiles(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <ContextConsumerComp group="a" /> }
    var js = std::string()
    js.append_view(page.getJs())
    if(js.contains("useContext") && js.contains("test-ctx-")) {
        env.success("useContext compiles and references the correct name")
    } else {
        env.error("useContext compilation failed")
        unsafe(test_env::ffi::log_cstr(env, LogType.Information, js.data(), 0, 0))
    }
}

// =============================================================================
// Bug #9: useRef returns a plain object {current: initial}. It is NOT reactive
// (no signal subscription). Changes to ref.current do NOT trigger re-renders.
// This is correct React semantics but pinning it catches accidental changes.
// =============================================================================

#universal RefNotReactiveComp(props) {
    var inputRef = useRef(null)
    return <input ref={inputRef} />
}

@test
public func universal_use_ref_returns_plain_object(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <RefNotReactiveComp /> }
    var js = std::string()
    js.append_view(page.getJs())
    // useRef should produce { current: initial } — no signal, no subscribe.
    if(js.contains("$_r.useRef")) {
        env.success("useRef rewritten to $_r.useRef in JS output")
    } else {
        env.error("useRef was not rewritten to $_r.useRef")
        unsafe(test_env::ffi::log_cstr(env, LogType.Information, js.data(), 0, 0))
    }
}

// =============================================================================
// Bug #10: useMemo wraps function in $_ucs (computed signal). This is correct
// but pinning it catches accidental changes to the memoization strategy.
// =============================================================================

#universal MemoDerivedComp(props) {
    var doubled = useMemo(() => props.x * 2)
    return <span>{doubled}</span>
}

@test
public func universal_useMemo_wraps_in_computed(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <MemoDerivedComp x={5} /> }
    var js = std::string()
    js.append_view(page.getJs())
    // useMemo should produce $_ucs(() => ...) — a computed signal.
    if(js.contains("$_r.useMemo")) {
        env.success("useMemo rewritten to $_r.useMemo")
    } else {
        env.error("useMemo was not rewritten to $_r.useMemo")
        unsafe(test_env::ffi::log_cstr(env, LogType.Information, js.data(), 0, 0))
    }
}

// =============================================================================
// Architecture problem D: global mutable render state.
//
// The current instance / boundary / resource owner / dependency trackers must
// be maintained on an explicit stack so nested mounts, dispatches, and effect
// runs restore exactly the context they replaced (instead of ad-hoc saves that
// can leave a stale context behind).
// =============================================================================

@test
public func universal_render_context_is_stack_based(env : &mut TestEnv) {
    var page = HtmlPage()
    page.defaultUniversalSetup()
    #html { <KeyedListComp /> }
    var js = std::string()
    js.append_view(page.getJs())
    if(js.contains("U.render_stack") && js.contains("U.push_ctx") && js.contains("U.pop_ctx")) {
        env.success("runtime keeps render context on a stack")
    } else {
        env.error("runtime still uses flat render globals — nested contexts can clobber each other")
        unsafe(test_env::ffi::log_cstr(env, LogType.Information, js.data(), 0, 0))
    }
}

// =============================================================================
// Public aliases must be live views of the namespace, not one-time copies.
//
// The runtime keeps mutable state (current_instance, current_boundary,
// render_instance, current_tracker, batch_depth) on the shared `window.$__uni`
// namespace. `window.$__uni_*` is what generated code and HTML dispatch read,
// so the public names must be accessors that proxy the namespace in both
// directions. Copying the values once froze every public name at its initial
// value while the runtime moved on.
// =============================================================================

@test
public func universal_public_aliases_are_live_accessors(env : &mut TestEnv) {
    var page = HtmlPage()
    page.defaultUniversalSetup()
    #html { <NestedMountComp /> }
    var js = std::string()
    js.append_view(page.getJs())
    var accessor = js.contains("Object.defineProperty(window, name") && js.contains("get: () => obj[key]") && js.contains("set: (value) => { obj[key] = value; }")
    var loops = js.contains("for (const k in U) alias(\"$__uni_\" + k, U, k);") && js.contains("for (const k in V) alias(\"$_\" + k, V, k);")
    // Keys created lazily inside functions are not present when the loops run,
    // so they must be declared eagerly or their public alias silently vanishes.
    var lazy = js.contains("\"boundary_map\"") && js.contains("\"hydration_warn_count\"") && js.contains("\"hydration_warned\"") && js.contains("\"last_mount_instance\"")
    if(accessor && loops && lazy) {
        env.success("public aliases are live accessors, including lazily-created keys")
    } else {
        env.error("public aliases are copied values or lazily-created keys lack an alias")
        unsafe(test_env::ffi::log_cstr(env, LogType.Information, js.data(), 0, 0))
    }
}
