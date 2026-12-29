// =============================================================================
// Regression: a shared sink must not swallow a component definition's hoist.
//
// With a `SharedAssets` sink attached, page-independent output — component
// definitions above all — is routed into the SINK's `js_data`, not into the
// page's `pageJs`. `get_js_pos` and `move_js_range` measured and moved `pageJs`.
// The offsets belonged to a different buffer, `move_js_range` bounds-checked
// them, returned silently, and the hoist became a no-op.
//
// The definition therefore stayed exactly where it was appended: inside the
// `createElement(...)` argument list of the component that used it. The rest of
// the argument list then followed with no comma, so the file was not JavaScript:
//
//     return $_ur.createElement("div", {"class": "outer"}, `
//         `, function SinkInner(props) { ... }
//     $_uc_c(SinkInner, {children: [...]}), `
//         `, $_ur.createElement("span", {"class": "sib"}, `after`), ...
//
// In Web/account that killed the whole signed-in shell at parse time — every
// route, every component — with a green test suite, because every other bundle
// test asserts on SUBSTRINGS and a bundle that cannot parse still contains every
// string anyone thought to look for. `shared_assets_dedupes_definitions_across_pages`
// in shared_assets.ch passed the whole time: the definition was present, just in
// the wrong place, and that test counts definitions rather than checking where
// they are.
//
// The trigger is the SINK, not the component shape. The same tree with no sink
// attached emits correctly, which is why a "component used as the first child"
// test — the obvious guess, and the one this file replaced — passes with the bug
// in place. Both cases are below: the sink case asserts the fix, the no-sink case
// is the control that proves the trigger really is the sink.
// =============================================================================

// A leaf, so the only thing under test is the PARENT's emission.
#universal SinkInner(props) {
    return <span class="sink-inner">{props.children}</span>
}

#universal SinkOuter(props) {
    return <div class="sink-outer">
        <SinkInner><b>hi</b></SinkInner>
        <span class="sink-sibling">after</span>
    </div>
}

// `#html` needs a variable called `page` in scope, so a page that is not named
// `page` goes through a helper. Same reason `shared_assets.ch` has
// `shared_build_greeting`.
func sink_hoist_render(page : &mut HtmlPage) {
    #html { <SinkOuter /> }
}

func sink_hoist_count_char(text : std::string_view, want : char) : i64 {
    var n = 0i64
    var i = 0u
    while(i < text.size()) {
        if(text.at(i) == want) { n = n + 1i64 }
        i = i + 1u
    }
    return n
}

// A hoisted definition is a top-level `function name(props) {`. A definition used
// as a call argument appears after `", function "`, which is the exact shape of
// the bug and needs no JavaScript parser to detect.
//
// The literal lives inside the function rather than at file scope: a file-scope
// `const x = std::string_view(...)` is a call at top level and does not resolve.
func sink_hoist_assert_no_inlined_definition(env : &mut TestEnv, label : &std::string_view, js : &std::string) : bool {
    const inlined_def = std::string_view(", function ")
    var view = js.to_view()
    if(view.contains(&inlined_def)) {
        env.error("a component definition was emitted inside a call argument list instead of being hoisted")
        unsafe(test_env::ffi::log_cstr(env, LogType.Information, label.data(), 0, 0))
        unsafe(test_env::ffi::log_cstr(env, LogType.Information, js.data(), 0, 0))
        return false
    }

    // Kept as well because it catches a different, also-real class — output
    // truncated mid-expression, which is what a failed emit looks like. It is
    // NOT the check that catches this bug: the broken bundle's parentheses and
    // braces were perfectly balanced. Counting does not understand strings, so a
    // bracket inside a string literal would make it complain; the fixtures here
    // have none.
    var opens = sink_hoist_count_char(view, '(')
    var closes = sink_hoist_count_char(view, ')')
    if(opens != closes) {
        env.error("unbalanced parentheses in the emitted JS")
        unsafe(test_env::ffi::log_cstr(env, LogType.Information, label.data(), 0, 0))
        return false
    }
    return true
}

@test
public func shared_sink_hoists_a_nested_component_definition(env : &mut TestEnv) {
        unsafe {
        var shared = shared_assets("sink_hoist")
        var page = HtmlPage()
        page.attach_shared(shared)
        page.defaultUniversalSetup()
        sink_hoist_render(&mut page)

        var bundle = std::string()
        bundle.append_view(shared.js())

        if(!sink_hoist_assert_no_inlined_definition(env, &std::string_view("with a shared sink attached"), &bundle)) {
            return
        }

        // And the leaf must actually be there as a hoisted definition, referenced
        // rather than inlined — an empty bundle must not pass this by having nothing
        // wrong with it.
        const sig = std::string_view("SinkInner(props)")
        if(!bundle.to_view().contains(&sig)) {
            env.error("the nested component emitted no definition into the sink")
            test_env::ffi::log_cstr(env, LogType.Information, bundle.data(), 0, 0)
            return
        }
        env.success("a nested component definition is hoisted out of the call it was emitted in")

        }
    }

@test
public func no_sink_hoists_a_nested_component_definition_too(env : &mut TestEnv) {
    // The control. Same tree, no sink: this passed before the fix and must keep
    // passing, which is what makes the test above meaningful — if this one ever
    // starts failing, the regression is not the sink path.
    var page = HtmlPage()
    page.defaultUniversalSetup()
    sink_hoist_render(&mut page)

    var js = std::string()
    js.append_view(page.getJs())

    if(!sink_hoist_assert_no_inlined_definition(env, &std::string_view("with no sink attached"), &js)) {
        return
    }
    env.success("the same tree emits correctly without a sink, so the sink is the trigger")
}

@test
public func shared_sink_hoist_survives_a_second_page_on_the_same_sink(env : &mut TestEnv) {
        unsafe {
        // The account warms the sink from one render and then every request page
        // attaches it, so the second page's definitions are appended to a sink that
        // already has content in it. That is the state in which the offsets were most
        // wrong, so it gets its own test.
        var shared = shared_assets("sink_hoist_two")

        var warm = HtmlPage()
        warm.attach_shared(shared)
        warm.defaultUniversalSetup()
        sink_hoist_render(&mut warm)

        var request = HtmlPage()
        request.attach_shared(shared)
        request.defaultUniversalSetup()
        sink_hoist_render(&mut request)

        var bundle = std::string()
        bundle.append_view(shared.js())

        if(!sink_hoist_assert_no_inlined_definition(env, &std::string_view("sink warmed then reused"), &bundle)) {
            return
        }
        env.success("definitions stay hoisted when a second page renders into an already-warm sink")

        }
    }

// -----------------------------------------------------------------------------
// Unit ranges across a nested component and the page that follows it.
//
// `shared_sink_hoist` above checks that a nested definition is HOISTED. This is
// the other half: the unit RANGES recorded while it is hoisted. In Web/manage a
// page component that nested another component produced a unit whose length was
// short by the hoisted definition, so the page's JS was cut mid-statement and
// the tail surfaced inside a later component: the bundle no longer parsed
// (`window.$__uni_c is not a function`) while every substring test stayed green.
//
// Two independent checks, because a truncated unit can still look "contained":
//   * every recorded unit must be self-contained (no second definition in it),
//   * every `function ...` in the bundle must close its braces.
// -----------------------------------------------------------------------------

#universal RangeInner(props) {
    return <span class="range-inner">{props.children}</span>
}

#universal RangeOuter(props) {
    return <div class="range-outer">
        <RangeInner><b>hi</b></RangeInner>
        <span class="range-sibling">after</span>
    </div>
}

#universal RangeNext(props) {
    return <div class="range-next">next</div>
}

func range_render(page : &mut HtmlPage) {
    #html { <RangeOuter /> }
    #html { <RangeNext /> }
}

// Every top-level `function ` must reach a closing brace at depth 0. A unit cut
// short by the range math fails here (its last brace belongs to the next
// function). Fixture strings contain no braces, so counting is exact.
func range_assert_functions_complete(env : &mut TestEnv, label : &std::string_view, js : &std::string) : bool {
    var view = js.to_view()
    var i = 0u
    const marker = std::string_view("function ")
    while(i < view.size()) {
        var found = view.subview(i, view.size()).find_or_npos(&marker)
        if(found == std::NPOS) { break }
        var start = i + found
        // Only top-level definition lines start with `function `. The embedded
        // universal runtime has comments that mention "function " mid-line, and
        // brace counting those comments is not a JS parse.
        if(start != 0u && view.at(start - 1u) != '\n') {
            i = start + marker.size()
            continue
        }
        var depth = 0
        var j = start
        var closed = false
        while(j < view.size()) {
            var c = view.at(j)
            if(c == '{') { depth = depth + 1 }
            else if(c == '}') {
                depth = depth - 1
                if(depth == 0) { closed = true; j = j + 1; break }
            }
            j = j + 1
        }
        if(!closed) {
            env.error("a function definition in the shared bundle never closes: its unit range was cut short")
            unsafe(test_env::ffi::log_cstr(env, LogType.Information, label.data(), 0, 0))
            unsafe(test_env::ffi::log_cstr(env, LogType.Information, js.data(), 0, 0))
            return false
        }
        i = j
    }
    return true
}

// A parent that nests a component, then a second page component rendered after
// it into the same sink. The definitions are hoisted between the two, which is
// what shifted the ranges.
//
// Regression: the outer unit used to be recorded from the pre-emit hoist
// position, so its range included the hoisted nested definition and cut the
// outer component mid-statement; its tail landed in a later component. In
// Web/manage that produced a bundle that no longer parsed while every
// substring assertion stayed green.
@test
public func shared_sink_unit_ranges_survive_a_nested_component(env : &mut TestEnv) {
    unsafe {
        var shared = shared_assets("range_units")
        var page = HtmlPage()
        page.attach_shared(shared)
        page.defaultUniversalSetup()
        range_render(&mut page)

        var n = shared.unit_count()
        var i : ubigint = 0
        while(i < n) {
            if(!shared.unit_is_self_contained(i)) {
                env.error("a recorded JS unit is not self-contained: its range holds another definition")
                test_env::ffi::log_cstr(env, LogType.Information, shared.unit_name(i).data(), 0, 0)
                return
            }
            i = i + 1
        }

        var bundle = std::string()
        bundle.append_view(shared.js())
        if(!range_assert_functions_complete(env, &std::string_view("nested component bundle"), &bundle)) {
            return
        }
        env.success("unit ranges stay intact around a nested component")
    }
}

