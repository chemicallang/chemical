// Components library tests — SSR output and CSS registration for the
// shadcn-style components (Button, Badge, Alert, Card, Typography, Avatar,
// Toggle, Input, Utilities).

// Helper: assert `str` contains `needle`
public func contains_assert(env : &mut TestEnv, str : std::string_view, needle : std::string_view) {
    var needle_ref = needle
    var str_ref = str
    if(str_ref.contains(&needle_ref)) {
        return;
    }
    env.error("substring not found");
    var exp = std::string("needle :\"");
    exp.append_view(&needle_ref)
    exp.append('"');
    unsafe(test_env::ffi::log_cstr(env, LogType.Information, exp.data(), 0, 0))
    var got = std::string("in     :\"");
    got.append_view(&str_ref)
    got.append('"');
    unsafe(test_env::ffi::log_cstr(env, LogType.Information, got.data(), 0, 0))
}

public func contains_string_assert(env : &mut TestEnv, str : std::string_view, needle : std::string_view) {
    contains_assert(env, str, needle)
}

// Assert `str` does NOT contain `needle`
public func not_contains_string_assert(env : &mut TestEnv, str : std::string_view, needle : std::string_view) {
    var needle_ref = needle
    var str_ref = str
    if(!str_ref.contains(&needle_ref)) {
        return;
    }
    env.error("unexpected substring found");
    var exp = std::string("needle :\"");
    exp.append_view(&needle_ref)
    exp.append('"');
    unsafe(test_env::ffi::log_cstr(env, LogType.Information, exp.data(), 0, 0))
    var got = std::string("in     :\"");
    got.append_view(&str_ref)
    got.append('"');
    unsafe(test_env::ffi::log_cstr(env, LogType.Information, got.data(), 0, 0))
}

// ---------------------------------------------------------------------------
// Button: variant + size props drive data-variant / data-size attributes in SSR
// ---------------------------------------------------------------------------

@test
public func components_button_variant_default(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Button>Save</Button> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("<button"))
    contains_string_assert(env, html.to_view(), std::string_view("data-variant=\"default\""))
    contains_string_assert(env, html.to_view(), std::string_view("type=\"button\""))
    contains_string_assert(env, html.to_view(), std::string_view(">Save</button>"))
    // CSS registered with the page
    var css = std::string()
    css.append_view(page.getCss())
    contains_string_assert(env, css.to_view(), std::string_view("[data-variant=\"default\"]"))
}

@test
public func components_button_variant_destructive(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Button variant="destructive">Delete</Button> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("data-variant=\"destructive\""))
    contains_string_assert(env, html.to_view(), std::string_view(">Delete</button>"))
    var css = std::string()
    css.append_view(page.getCss())
    contains_string_assert(env, css.to_view(), std::string_view("[data-variant=\"destructive\"]"))
}

@test
public func components_button_size_sm(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Button size="sm">Small</Button> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("data-size=\"sm\""))
    contains_string_assert(env, html.to_view(), std::string_view(">Small</button>"))
    var css = std::string()
    css.append_view(page.getCss())
    contains_string_assert(env, css.to_view(), std::string_view("[data-size=\"sm\"]"))
}

@test
public func components_button_className_merge(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Button className="custom-class">Merged</Button> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("custom-class"))
    contains_string_assert(env, html.to_view(), std::string_view(">Merged</button>"))
}

@test
public func components_button_legacy_wrapper(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <ButtonDanger>Legacy</ButtonDanger> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("data-variant=\"destructive\""))
    contains_string_assert(env, html.to_view(), std::string_view(">Legacy</button>"))
}

@test
public func components_button_loading(env : &mut TestEnv) {
    // loading swaps children for "Loading...", disables and sets aria-busy.
    var page = HtmlPage()
    #html { <Button loading={true}>Save</Button> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view(">Loading...</button>"))
    contains_string_assert(env, html.to_view(), std::string_view("disabled=\"true\""))
    contains_string_assert(env, html.to_view(), std::string_view("aria-busy=\"true\""))
}

@test
public func components_button_style_passthrough(env : &mut TestEnv) {
    // Arbitrary native attrs (style, data-*) flow through the prop spread.
    var page = HtmlPage()
    #html { <Button style="color:red;" data-test-id="btn-1" title="T">Go</Button> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("style=\"color:red;\""))
    contains_string_assert(env, html.to_view(), std::string_view("data-test-id=\"btn-1\""))
    contains_string_assert(env, html.to_view(), std::string_view("title=\"T\""))
    contains_string_assert(env, html.to_view(), std::string_view(">Go</button>"))
}

// ---------------------------------------------------------------------------
// Badge: variants
// ---------------------------------------------------------------------------

@test
public func components_badge_variants(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Badge variant="success">Done</Badge> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("data-variant=\"success\""))
    contains_string_assert(env, html.to_view(), std::string_view(">Done</span>"))
    var css = std::string()
    css.append_view(page.getCss())
    contains_string_assert(env, css.to_view(), std::string_view("[data-variant=\"success\"]"))
}

@test
public func components_badge_legacy(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <BadgeAccent>New</BadgeAccent> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("data-variant=\"accent\""))
    contains_string_assert(env, html.to_view(), std::string_view(">New</span>"))
}

// ---------------------------------------------------------------------------
// Alert: variant + title/body
// ---------------------------------------------------------------------------

@test
public func components_alert_variant(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Alert variant="error">Something broke</Alert> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("role=\"alert\""))
    contains_string_assert(env, html.to_view(), std::string_view("data-variant=\"error\""))
    // Children render inside the alert (the multi-line JSX layout adds
    // whitespace text around the children).
    contains_string_assert(env, html.to_view(), std::string_view("Something broke"))
    var css = std::string()
    css.append_view(page.getCss())
    contains_string_assert(env, css.to_view(), std::string_view("[data-variant=\"error\"]"))
}

@test
public func components_alert_title_body(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Alert variant="success"><AlertTitle>Care online</AlertTitle><AlertBody>Same-day visits available.</AlertBody></Alert> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("data-variant=\"success\""))
    contains_string_assert(env, html.to_view(), std::string_view("<h5"))
    contains_string_assert(env, html.to_view(), std::string_view("Care online</h5>"))
    contains_string_assert(env, html.to_view(), std::string_view("<p"))
    contains_string_assert(env, html.to_view(), std::string_view("Same-day visits available.</p>"))
}

// ---------------------------------------------------------------------------
// Card composition
// ---------------------------------------------------------------------------

@test
public func components_card_composition(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Card><CardHeader><CardTitle>Title</CardTitle><CardDescription>Desc</CardDescription></CardHeader><CardBody>Body</CardBody><CardFooter>Footer</CardFooter></Card> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("Title"))
    contains_string_assert(env, html.to_view(), std::string_view("Desc"))
    contains_string_assert(env, html.to_view(), std::string_view("Body"))
    contains_string_assert(env, html.to_view(), std::string_view("Footer"))
}

// ---------------------------------------------------------------------------
// Typography
// ---------------------------------------------------------------------------

@test
public func components_typography_heading(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <H2>Big Title</H2> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("<h2"))
    contains_string_assert(env, html.to_view(), std::string_view("Big Title</h2>"))
}

@test
public func components_heading_level_dispatch(env : &mut TestEnv) {
    // Heading with level=2 must render <h2> (conditional-return dispatch in SSR).
    var page = HtmlPage()
    #html { <Heading level={2}>Mid Title</Heading> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("<h2"))
    contains_string_assert(env, html.to_view(), std::string_view("Mid Title</h2>"))
}

@test
public func components_heading_level_default(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Heading>Top Title</Heading> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("<h1"))
    contains_string_assert(env, html.to_view(), std::string_view("Top Title</h1>"))
}

@test
public func components_text_as_dispatch(env : &mut TestEnv) {
    // Text with as="span" must render <span> (conditional-return dispatch).
    var page = HtmlPage()
    #html { <Text as="span" muted={true}>Inline</Text> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("<span"))
    contains_string_assert(env, html.to_view(), std::string_view("data-muted=\"true\""))
    contains_string_assert(env, html.to_view(), std::string_view("Inline</span>"))
}

@test
public func components_link_attrs(env : &mut TestEnv) {
    // Link must render class/href/target/rel/id — previously the object-literal
    // spread ({...attrs}) dropped every attribute in SSR.
    var page = HtmlPage()
    #html { <Link href="/docs" target="_blank" rel="noopener" id="lnk1">Docs</Link> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("<a"))
    contains_string_assert(env, html.to_view(), std::string_view("href=\"/docs\""))
    contains_string_assert(env, html.to_view(), std::string_view("target=\"_blank\""))
    contains_string_assert(env, html.to_view(), std::string_view("rel=\"noopener\""))
    contains_string_assert(env, html.to_view(), std::string_view("id=\"lnk1\""))
    contains_string_assert(env, html.to_view(), std::string_view("Docs</a>"))
}

@test
public func components_typography_text_muted(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Text muted={true}>Muted text</Text> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("<p"))
    contains_string_assert(env, html.to_view(), std::string_view("data-muted=\"true\""))
    contains_string_assert(env, html.to_view(), std::string_view("Muted text</p>"))
}

@test
public func components_typography_caption(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Caption>Small caption</Caption> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("<p"))
    contains_string_assert(env, html.to_view(), std::string_view("Small caption</p>"))
}

// ---------------------------------------------------------------------------
// Avatar
// ---------------------------------------------------------------------------

@test
public func components_avatar_fallback(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Avatar fallback="JT" /> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("JT"))
    contains_string_assert(env, html.to_view(), std::string_view("</span>"))
}

@test
public func components_avatar_src(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Avatar src="https://example.com/a.png" alt="A" /> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("<img"))
    contains_string_assert(env, html.to_view(), std::string_view("https://example.com/a.png"))
}

// ---------------------------------------------------------------------------
// Toggle
// ---------------------------------------------------------------------------

@test
public func components_toggle_checkbox(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Checkbox>Accept terms</Checkbox> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("<label"))
    contains_string_assert(env, html.to_view(), std::string_view("type=\"checkbox\""))
    contains_string_assert(env, html.to_view(), std::string_view("Accept terms"))
}

@test
public func components_toggle_switch(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Switch>Enable</Switch> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("type=\"checkbox\""))
    contains_string_assert(env, html.to_view(), std::string_view("Enable"))
}

// ---------------------------------------------------------------------------
// Input
// ---------------------------------------------------------------------------

@test
public func components_input_renders(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Input placeholder="Email" /> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("<input"))
    contains_string_assert(env, html.to_view(), std::string_view("placeholder=\"Email\""))
}

@test
public func components_input_variant_filled(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <InputFilled placeholder="Search" /> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("data-variant=\"filled\""))
    contains_string_assert(env, html.to_view(), std::string_view("type=\"text\""))
    var css = std::string()
    css.append_view(page.getCss())
    contains_string_assert(env, css.to_view(), std::string_view("[data-variant=\"filled\"]"))
}

@test
public func components_textarea_renders(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <TextArea placeholder="Message" rows={4}>Body</TextArea> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("<textarea"))
    contains_string_assert(env, html.to_view(), std::string_view("placeholder=\"Message\""))
    contains_string_assert(env, html.to_view(), std::string_view("rows=\"4\""))
    contains_string_assert(env, html.to_view(), std::string_view(">Body</textarea>"))
}

@test
public func components_select_renders_children(env : &mut TestEnv) {
    // Custom Select renders a trigger button + listbox (not a native <select>)
    var page = HtmlPage()
    #html { <Select options={["One", "Two"]} /> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("role=\"listbox\""))
    contains_string_assert(env, html.to_view(), std::string_view("role=\"option\""))
    contains_string_assert(env, html.to_view(), std::string_view(">One</button>"))
    contains_string_assert(env, html.to_view(), std::string_view(">Two</button>"))
}

@test
public func components_field_renders_label_hint_error(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Field label="Name" hint="Enter your name" error="Too short"><Input placeholder="Name" /></Field> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("Name"))
    contains_string_assert(env, html.to_view(), std::string_view("Enter your name"))
    contains_string_assert(env, html.to_view(), std::string_view("role=\"alert\""))
    contains_string_assert(env, html.to_view(), std::string_view("Too short"))
}

@test
public func components_field_unlabeled_skips_label(env : &mut TestEnv) {
    // `props.label !== undefined` must evaluate false when the prop is unset
    // (SSR None == "undefined"), so no empty label span is rendered.
    var page = HtmlPage()
    #html { <Field><Input placeholder="Unlabeled" /></Field> }
    var html = std::string()
    html.append_view(page.getHtml())
    var hasEmptyLabel = html.contains(std::string_view("<span class=\"")) && html.contains(std::string_view(">\n        </span>"))
    if(hasEmptyLabel) {
        env.error("unlabeled Field rendered an empty label span")
        unsafe(test_env::ffi::log_cstr(env, LogType.Information, html.data(), 0, 0))
    } else {
        env.success("unlabeled Field skips label/hint/error spans")
    }
}

@test
public func components_toggle_radio(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Radio name="group1" checked={true}>Choice A</Radio> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("type=\"radio\""))
    contains_string_assert(env, html.to_view(), std::string_view("name=\"group1\""))
    contains_string_assert(env, html.to_view(), std::string_view("Choice A"))
}

// ---------------------------------------------------------------------------
// Utilities: Skeleton, Spinner, Divider, Kbd, Stack, Grid, Breadcrumbs
// ---------------------------------------------------------------------------

@test
public func components_utils_skeleton(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Skeleton width="80px" height="1rem" /> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("<span"))
    contains_string_assert(env, html.to_view(), std::string_view("width:80px;"))
    contains_string_assert(env, html.to_view(), std::string_view("height:1rem;"))
}

@test
public func components_utils_spinner(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Spinner size="sm" /> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("role=\"status\""))
    contains_string_assert(env, html.to_view(), std::string_view("width:1rem;"))
}

@test
public func components_utils_divider(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Divider /> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("<hr"))
}

@test
public func components_utils_kbd(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Kbd>Ctrl+C</Kbd> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("<kbd"))
    contains_string_assert(env, html.to_view(), std::string_view("Ctrl+C</kbd>"))
}

@test
public func components_utils_stack(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Stack direction="row" gap="sm"><span>A</span><span>B</span></Stack> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("<div"))
    contains_string_assert(env, html.to_view(), std::string_view("A"))
    contains_string_assert(env, html.to_view(), std::string_view("B"))
    var css = std::string()
    css.append_view(page.getCss())
    contains_string_assert(env, css.to_view(), std::string_view("display:flex"))
}

@test
public func components_utils_breadcrumbs(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Breadcrumbs><BreadcrumbItem><BreadcrumbLink href="/">Home</BreadcrumbLink><BreadcrumbSeparator /></BreadcrumbItem><BreadcrumbItem><BreadcrumbCurrent>Docs</BreadcrumbCurrent></BreadcrumbItem></Breadcrumbs> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("Breadcrumb"))
    contains_string_assert(env, html.to_view(), std::string_view("Home"))
    contains_string_assert(env, html.to_view(), std::string_view("href=\"/\""))
    contains_string_assert(env, html.to_view(), std::string_view("Docs"))
}

// ---------------------------------------------------------------------------
// theme: injectDefaultComponentsTheme registers tokens + keyframes
// ---------------------------------------------------------------------------

@test
public func components_theme_inject(env : &mut TestEnv) {
    var page = HtmlPage()
    page.injectDefaultComponentsTheme()
    var css = std::string()
    css.append_view(page.getCss())
    contains_string_assert(env, css.to_view(), std::string_view("--background"))
    contains_string_assert(env, css.to_view(), std::string_view("--primary"))
    // Previously-missing tokens now present (radius-lg, font-mono)
    contains_string_assert(env, css.to_view(), std::string_view("--radius-lg"))
    contains_string_assert(env, css.to_view(), std::string_view("--font-mono"))
    // No legacy --chx-* design tokens remain
    contains_string_assert(env, css.to_view(), std::string_view("chx-spinner-rotate"))
    // Legacy tokens are gone
    not_contains_string_assert(env, css.to_view(), std::string_view("--chx-surface"))
    not_contains_string_assert(env, css.to_view(), std::string_view("--chx-text-main"))
}

// ---------------------------------------------------------------------------
// array literal in #html attr (parser: parseExpressionOrArrayOrStruct CBI binding)
// ---------------------------------------------------------------------------

@test
public func components_array_literal_attr_parses(env : &mut TestEnv) {
    // Previously `{[1, 2]}` failed to parse in #html attributes. The CBI
    // binding now routes through parseExpressionOrArrayOrStruct.
    var page = HtmlPage()
    #html { <div data-arr={[1, 2]}></div> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("data-arr"))
}

#universal ArrayLiteralList(props) {
    return <ul>{props.items.map(item => <li>{item}</li>)}</ul>
}

@test
public func components_array_literal_prop_compiles(env : &mut TestEnv) {
    // Array literal passed as a universal component prop must parse and
    // produce a Multiple attribute value (not a broken UInteger initializer).
    var page = HtmlPage()
    #html { <ArrayLiteralList items={["One", "Two"]} /> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("<ul"))
    var js = std::string()
    js.append_view(page.getJs())
    // The dispatch props must serialize the array as a proper JS array literal
    // (previously garbage bytes / broken UInteger initializer).
    contains_string_assert(env, js.to_view(), std::string_view("\"items\":[\"One\",\"Two\"]"))
    // JS function receives the array and maps over it
    contains_string_assert(env, js.to_view(), std::string_view("window.$__uni_value(props.items).map"))
}

// ---------------------------------------------------------------------------
// Stateful components: Tabs, AccordionItem, Pagination, Dropdown, Dialog
// ---------------------------------------------------------------------------

@test
public func components_stateful_tabs_ssr(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Tabs defaultIndex={1} tabs={["One", "Two", "Three"]} panels={["Panel 1", "Panel 2", "Panel 3"]} /> }
    var html = std::string()
    html.append_view(page.getHtml())
    // Tab buttons render, the active one carries the primary style
    contains_string_assert(env, html.to_view(), std::string_view(">One</button>"))
    contains_string_assert(env, html.to_view(), std::string_view(">Two</button>"))
    contains_string_assert(env, html.to_view(), std::string_view(">Three</button>"))
    contains_string_assert(env, html.to_view(), std::string_view("data-variant="))
    contains_string_assert(env, html.to_view(), std::string_view("data-orientation="))
    // Only the active panel is visible
    contains_string_assert(env, html.to_view(), std::string_view(">Panel 2</div>"))
    // Panels 1 and 3 are hidden (display:none), matching the hydrated first render.
    // No `id`: the tab/panel ids are per instance and assigned after mount, so that
    // two <Tabs> on one page cannot share `tabs-panel-0` (see the universal WebView
    // test `tabs and selects get per-instance ids`).
    contains_string_assert(env, html.to_view(), std::string_view("style=\"display:none;\" role=\"tabpanel\" tabindex=\"0\"") )
    not_contains_string_assert(env, html.to_view(), std::string_view("tabs-panel-0"))
}

@test
public func components_stateful_tabs_js(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Tabs defaultIndex={2} tabs={["A", "B"]} panels={["PA", "PB"]} /> }
    var js = std::string()
    js.append_view(page.getJs())
    // Reactive active state + index-driven comparison in the emitted JS
    contains_string_assert(env, js.to_view(), std::string_view("$_us((window.$__uni_value(props.defaultIndex)"))
    contains_string_assert(env, js.to_view(), std::string_view("active.value = val"))
    // The map callback parameter is `label`, not `tab`: naming it `tab` shadowed the
    // tab button's style class (the outer `var tab`), so `class={tab}` emitted the
    // label and every tab rendered as `class="A"` with no styling.
    contains_string_assert(env, js.to_view(), std::string_view("window.$__uni_value(props.tabs).map((label, i)"))
}

@test
public func components_stateful_accordion_ssr(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Accordion><AccordionItem value="q1" trigger="Is it accessible?">Yes. It adheres to the WAI-ARIA design pattern.</AccordionItem></Accordion> }
    var html = std::string()
    html.append_view(page.getHtml())
    // Accordion root renders with data-accordion-root
    contains_string_assert(env, html.to_view(), std::string_view("data-accordion-root"))
    // Trigger renders as a button
    contains_string_assert(env, html.to_view(), std::string_view("chx-accordion-trigger"))
    contains_string_assert(env, html.to_view(), std::string_view("Is it accessible?"))
    // Content renders with role=region
    contains_string_assert(env, html.to_view(), std::string_view("role=\"region\""))
    contains_string_assert(env, html.to_view(), std::string_view("Yes. It adheres to the WAI-ARIA design pattern."))
}

@test
public func components_stateful_accordion_closed_ssr(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Accordion><AccordionItem value="q2" trigger="What is it?">Something.</AccordionItem></Accordion> }
    var html = std::string()
    html.append_view(page.getHtml())
    // Item renders with value attribute
    contains_string_assert(env, html.to_view(), std::string_view("data-value=\"q2\""))
    // Trigger has aria-expanded
    contains_string_assert(env, html.to_view(), std::string_view("aria-expanded"))
}

@test
public func components_stateful_pagination_ssr(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Pagination defaultPage={3} pages={[1, 2, 3, 4, 5]} /> }
    var html = std::string()
    html.append_view(page.getHtml())
    // All pages + prev/next arrows render
    contains_string_assert(env, html.to_view(), std::string_view(">1</button>"))
    contains_string_assert(env, html.to_view(), std::string_view(">5</button>"))
    contains_string_assert(env, html.to_view(), std::string_view("aria-label=\"Previous page\""))
    // JS keeps the current-page guard logic
    var js = std::string()
    js.append_view(page.getJs())
    contains_string_assert(env, js.to_view(), std::string_view("current.value = p"))
}

@test
public func components_stateful_dropdown_ssr(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Dropdown trigger="Actions"><DropdownItem>One</DropdownItem><DropdownItem>Two</DropdownItem></Dropdown> }
    var html = std::string()
    html.append_view(page.getHtml())
    // Closed by default: menu hidden (data-open visibility, portaled), no raw JS
    contains_string_assert(env, html.to_view(), std::string_view(">Actions</button>"))
    contains_string_assert(env, html.to_view(), std::string_view("data-open=\"false\""))
    contains_string_assert(env, html.to_view(), std::string_view(">One</a>"))
    contains_string_assert(env, html.to_view(), std::string_view(">Two</a>"))
    var js = std::string()
    js.append_view(page.getJs())
    // Stateful toggle instead of raw JS injection
    contains_string_assert(env, js.to_view(), std::string_view("open.value = !open.value"))
    var dead = std::string_view("dropdownInit")
    if(js.contains(&dead)) {
        env.error("dropdownInit raw JS should be gone")
    }
}

@test
public func components_stateful_dialog_ssr(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Dialog defaultOpen={true}><DialogContent>Hello</DialogContent></Dialog> }
    var html = std::string()
    html.append_view(page.getHtml())
    // Open by default: overlay visible (style=""), content present
    contains_string_assert(env, html.to_view(), std::string_view("Hello"))
    contains_string_assert(env, html.to_view(), std::string_view("role=\"dialog\""))
    contains_string_assert(env, html.to_view(), std::string_view("aria-modal=\"true\""))
    var js = std::string()
    js.append_view(page.getJs())
    // ESC handler via useEffect + onClose callback
    contains_string_assert(env, js.to_view(), std::string_view("$_r.useEffect"))
    contains_string_assert(env, js.to_view(), std::string_view("Escape"))
    contains_string_assert(env, js.to_view(), std::string_view("props.onClose"))
}

@test
public func components_stateful_dialog_closed_ssr(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Dialog><DialogContent>Hidden</DialogContent></Dialog> }
    var html = std::string()
    html.append_view(page.getHtml())
    // Closed by default: overlay hidden via display:none
    contains_string_assert(env, html.to_view(), std::string_view("style=\"display:none;\""))
}

// ---------------------------------------------------------------------------
// New shadcn-style tones/sizes (Button info/accent, Badge info + outline
// tones + xs, Alert composed title/description + dismissible, TextArea sizes)
// ---------------------------------------------------------------------------

@test
public func components_button_info_accent(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <div><Button variant="info">Info</Button><Button variant="accent">Accent</Button></div> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("data-variant=\"info\""))
    contains_string_assert(env, html.to_view(), std::string_view("data-variant=\"accent\""))
    var css = std::string()
    css.append_view(page.getCss())
    contains_string_assert(env, css.to_view(), std::string_view("[data-variant=\"info\"]"))
    contains_string_assert(env, css.to_view(), std::string_view("[data-variant=\"accent\"]"))
}

@test
public func components_badge_info_outline_sizes(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <div><Badge variant="info">I</Badge><Badge variant="outline-warning">W</Badge><Badge variant="outline-secondary">S</Badge><Badge size="xs">XS</Badge><Badge size="lg">LG</Badge></div> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("data-variant=\"info\""))
    contains_string_assert(env, html.to_view(), std::string_view("data-variant=\"outline-warning\""))
    contains_string_assert(env, html.to_view(), std::string_view("data-variant=\"outline-secondary\""))
    contains_string_assert(env, html.to_view(), std::string_view("data-size=\"xs\""))
    contains_string_assert(env, html.to_view(), std::string_view("data-size=\"lg\""))
    var css = std::string()
    css.append_view(page.getCss())
    contains_string_assert(env, css.to_view(), std::string_view("[data-variant=\"outline-info\"]"))
    contains_string_assert(env, css.to_view(), std::string_view("[data-size=\"xs\"]"))
}

@test
public func components_alert_composed_title_description(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Alert variant="warning" title="Heads up" description="Careful there." dismissible={true} /> }
    var html = std::string()
    html.append_view(page.getHtml())
    // Composed branch renders title + description and the dismiss button
    contains_string_assert(env, html.to_view(), std::string_view("Heads up"))
    contains_string_assert(env, html.to_view(), std::string_view("Careful there."))
    contains_string_assert(env, html.to_view(), std::string_view("Dismiss alert"))
    contains_string_assert(env, html.to_view(), std::string_view("data-variant=\"warning\""))
    var js = std::string()
    js.append_view(page.getJs())
    // Client side fires onDismiss from the close button
    contains_string_assert(env, js.to_view(), std::string_view("props.onDismiss"))
}

@test
public func components_alert_plain_children_no_dismiss(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Alert variant="info">Plain body</Alert> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("Plain body"))
    // dismissible defaults to false → no close button
    if(html.to_view().contains(std::string_view("Dismiss alert"))) {
        env.error("dismissible=false rendered a dismiss button")
    }
}

@test
public func components_alert_description_alias(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Alert><AlertDescription>Alias body</AlertDescription></Alert> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("Alias body"))
    contains_string_assert(env, html.to_view(), std::string_view("<p"))
}

@test
public func components_textarea_sizes(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <div><TextArea size="sm">S</TextArea><TextArea size="lg">L</TextArea></div> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("data-size=\"sm\""))
    contains_string_assert(env, html.to_view(), std::string_view("data-size=\"lg\""))
    var css = std::string()
    css.append_view(page.getCss())
    contains_string_assert(env, css.to_view(), std::string_view("[data-size=\"lg\"]"))
}

// ---------------------------------------------------------------------------
// Card composition (CardAction), Select placeholder, Progress variants/sizes
// ---------------------------------------------------------------------------

@test
public func components_card_action_composition(env : &mut TestEnv) {
    var page = HtmlPage()
    #html {
        <Card>
            <CardHeader>
                <CardAction><Button size="sm" variant="ghost">Edit</Button></CardAction>
                <CardTitle>Account</CardTitle>
                <CardDescription>Manage your settings</CardDescription>
            </CardHeader>
            <CardContent>Body</CardContent>
            <CardFooter><Button size="sm">Save</Button></CardFooter>
        </Card>
    }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("Account"))
    contains_string_assert(env, html.to_view(), std::string_view("Manage your settings"))
    contains_string_assert(env, html.to_view(), std::string_view(">Edit</button>"))
    contains_string_assert(env, html.to_view(), std::string_view(">Save</button>"))
    contains_string_assert(env, html.to_view(), std::string_view("Body"))
    var css = std::string()
    css.append_view(page.getCss())
    // CardAction pushes itself to the end of the header (hashed class, so
    // assert on a distinctive style property).
    contains_string_assert(env, css.to_view(), std::string_view("align-self:flex-end"))
}

@test
public func components_select_placeholder(env : &mut TestEnv) {
    var page = HtmlPage()
    #html {
        <Select placeholder="Pick an option" options={["A", "B"]} />
    }
    var html = std::string()
    html.append_view(page.getHtml())
    // placeholder text renders in the closed trigger
    contains_string_assert(env, html.to_view(), std::string_view("Pick an option"))
    // items render inside the (hidden) listbox
    contains_string_assert(env, html.to_view(), std::string_view(">A</button>"))
    contains_string_assert(env, html.to_view(), std::string_view(">B</button>"))
    // listbox hidden until opened (data-open visibility, portaled menu)
    contains_string_assert(env, html.to_view(), std::string_view("data-open=\"false\" role=\"listbox\""))
}

@test
public func components_select_no_placeholder(env : &mut TestEnv) {
    var page = HtmlPage()
    #html {
        <Select options={["A"]} />
    }
    var html = std::string()
    html.append_view(page.getHtml())
    // default placeholder text renders
    contains_string_assert(env, html.to_view(), std::string_view("Select..."))
    contains_string_assert(env, html.to_view(), std::string_view(">A</button>"))
}

@test
public func components_progress_variants_sizes(env : &mut TestEnv) {
    var page = HtmlPage()
    #html {
        <div>
            <Progress value={40} />
            <Progress value={80} variant="success" size="sm" />
            <Progress value={30} variant="warning" size="lg" max={200} />
            <Progress value={50} variant="error" />
            <Progress value={70} variant="info" />
            <Progress value={90} variant="primary" />
        </div>
    }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("value=\"40\""))
    contains_string_assert(env, html.to_view(), std::string_view("max=\"200\""))
    contains_string_assert(env, html.to_view(), std::string_view("data-variant=\"success\""))
    contains_string_assert(env, html.to_view(), std::string_view("data-variant=\"error\""))
    contains_string_assert(env, html.to_view(), std::string_view("data-variant=\"info\""))
    contains_string_assert(env, html.to_view(), std::string_view("data-variant=\"primary\""))
    contains_string_assert(env, html.to_view(), std::string_view("data-size=\"sm\""))
    contains_string_assert(env, html.to_view(), std::string_view("data-size=\"lg\""))
    var css = std::string()
    css.append_view(page.getCss())
    contains_string_assert(env, css.to_view(), std::string_view("[data-variant=\"error\"]::-webkit-progress-value"))
    contains_string_assert(env, css.to_view(), std::string_view("[data-size=\"lg\"]"))
}

// ---------------------------------------------------------------------------
// New shadcn components: Slider, Separator, Collapsible, Sheet, Toast,
// RadioGroup, ToggleGroup, custom Select
// ---------------------------------------------------------------------------

@test
public func components_slider_ssr(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Slider defaultValue={40} min={0} max={100} ariaLabel="Volume" /> }
    var html = std::string()
    html.append_view(page.getHtml())
    // role=slider with correct aria value at 40%
    contains_string_assert(env, html.to_view(), std::string_view("role=\"slider\""))
    contains_string_assert(env, html.to_view(), std::string_view("aria-valuenow=\"40\""))
    contains_string_assert(env, html.to_view(), std::string_view("aria-valuemin=\"0\""))
    contains_string_assert(env, html.to_view(), std::string_view("aria-valuemax=\"100\""))
    // thumb positioned via calc((current - min) / (max - min) * 100%)
    contains_string_assert(env, html.to_view(), std::string_view("calc((40 - 0) / (100 - 0) * 100%)"))
    var css = std::string()
    css.append_view(page.getCss())
    contains_string_assert(env, css.to_view(), std::string_view("chx-slider-track"))
}

@test
public func components_slider_min_max_step(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Slider defaultValue={10} min={5} max={15} step={5} /> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("aria-valuenow=\"10\""))
    contains_string_assert(env, html.to_view(), std::string_view("aria-valuemin=\"5\""))
    // 10 of [5,15] => 50%
    contains_string_assert(env, html.to_view(), std::string_view("calc((10 - 5) / (15 - 5) * 100%)"))
}

@test
public func components_slider_disabled(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Slider defaultValue={20} disabled={true} /> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("data-disabled=\"true\""))
}

// Typed head metadata (§3.17 #5): `Head` is one declaration for the document head,
// every field optional, and a later `set_head` replaces the earlier block (a layout
// default overridden by a page) instead of appending a second `<title>`.
@test
public func page_typed_head_emits_and_replaces(env : &mut TestEnv) {
    var page = HtmlPage()
    page.set_head(PageHead { title: "Default | Docs", noindex: true })
    page.set_head(PageHead { title: "Widgets <Docs>", description: "a \"quoted\" desc", canonical: "https://x.test/widgets" })
    var head = std::string()
    head.append_view(page.getHead())
    contains_string_assert(env, head.to_view(), std::string_view("<title>Widgets &lt;Docs&gt;</title>"))
    contains_string_assert(env, head.to_view(), std::string_view("content=\"a &quot;quoted&quot; desc\""))
    contains_string_assert(env, head.to_view(), std::string_view("<link rel=\"canonical\" href=\"https://x.test/widgets\">"))
    // the replaced block's noindex must be gone, and there is exactly one title
    if(!first_missing_and_single(head.to_view(), std::string_view("noindex"), std::string_view("<title>"))) {
        env.error("typed head: second set_head must replace the first block (one title, no leftover noindex)")
    }
}

// True when `gone` does not occur and `single` occurs exactly once.
func first_missing_and_single(hay : std::string_view, gone : std::string_view, single : std::string_view) : bool {
    if(hay.size() == 0 || gone.size() == 0 || single.size() == 0) return false
    var i : size_t = 0
    while(i + gone.size() <= hay.size()) {
        if(hay.subview(i, i + gone.size()).equals(&gone)) return false
        i++
    }
    var count : int = 0
    i = 0
    while(i + single.size() <= hay.size()) {
        if(hay.subview(i, i + single.size()).equals(&single)) count++
        i++
    }
    return count == 1
}

@test
public func components_separator_orientation(env : &mut TestEnv) {
    var page = HtmlPage()
    #html {
        <div>
            <Separator />
            <Separator orientation="vertical" />
        </div>
    }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("role=\"separator\""))
    contains_string_assert(env, html.to_view(), std::string_view("aria-orientation=\"horizontal\""))
    contains_string_assert(env, html.to_view(), std::string_view("aria-orientation=\"vertical\""))
}

@test
public func components_collapsible_ssr(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Collapsible trigger="Show details" defaultOpen={true}>Detail content</Collapsible> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("Show details"))
    contains_string_assert(env, html.to_view(), std::string_view("aria-expanded=\"true\""))
    // content visible when open
    contains_string_assert(env, html.to_view(), std::string_view("Detail content"))
}

@test
public func components_collapsible_closed(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Collapsible trigger="Show details">Hidden</Collapsible> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("aria-expanded=\"false\""))
    // content hidden
    contains_string_assert(env, html.to_view(), std::string_view("display:none;"))
    contains_string_assert(env, html.to_view(), std::string_view("Hidden"))
}

@test
public func components_sheet_ssr(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Sheet defaultOpen={true} title="Filters" side="left"><p>Body</p></Sheet> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("role=\"dialog\""))
    contains_string_assert(env, html.to_view(), std::string_view("aria-modal=\"true\""))
    contains_string_assert(env, html.to_view(), std::string_view("data-side=\"left\""))
    contains_string_assert(env, html.to_view(), std::string_view("Filters"))
    contains_string_assert(env, html.to_view(), std::string_view(">Body</p>"))
}

@test
public func components_sheet_closed(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Sheet title="Filters" side="right">Body</Sheet> }
    var html = std::string()
    html.append_view(page.getHtml())
    // hidden overlay when closed
    contains_string_assert(env, html.to_view(), std::string_view("display:none;\">"))
}

@test
public func components_toast_ssr(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <ToastViewport><Toast title="Saved" description="All good" variant="success" /></ToastViewport> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("role=\"status\""))
    contains_string_assert(env, html.to_view(), std::string_view("Saved"))
    contains_string_assert(env, html.to_view(), std::string_view("All good"))
    contains_string_assert(env, html.to_view(), std::string_view("data-variant=\"success\""))
    contains_string_assert(env, html.to_view(), std::string_view("aria-label=\"Close\""))
}

@test
public func components_toast_hidden(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Toast title="x" defaultVisible={false} /> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("display:none;"))
}

@test
public func components_radio_group_children(env : &mut TestEnv) {
    var page = HtmlPage()
    #html {
        <RadioGroup name="plan" defaultValue="pro">
            <RadioGroupItem value="free">Free</RadioGroupItem>
            <RadioGroupItem value="pro">Pro</RadioGroupItem>
        </RadioGroup>
    }
    var html = std::string()
    html.append_view(page.getHtml())
    // group renders its wrapper with the ARIA role and the items render inside
    contains_string_assert(env, html.to_view(), std::string_view("role=\"radiogroup\""))
    contains_string_assert(env, html.to_view(), std::string_view("type=\"radio\""))
    contains_string_assert(env, html.to_view(), std::string_view("Free"))
    contains_string_assert(env, html.to_view(), std::string_view("Pro"))
    contains_string_assert(env, html.to_view(), std::string_view("value=\"free\""))
}

// Children-mode context: the compiled JS must publish the group selection to a
// createContext registry entry and items must read it back through useContext
// inside a reactive computed (so clicks re-render every item).
@test
public func components_radio_group_context_js(env : &mut TestEnv) {
    var page = HtmlPage()
    #html {
        <RadioGroup name="plan" defaultValue="pro">
            <RadioGroupItem value="free">Free</RadioGroupItem>
            <RadioGroupItem value="pro">Pro</RadioGroupItem>
        </RadioGroup>
    }
    var js = std::string()
    js.append_view(page.getJs())
    // provider registers under "rg-" + name
    contains_string_assert(env, js.to_view(), std::string_view("createContext(\"rg-\" +"))
    // consumer resolves the same key from the threaded __rgName
    contains_string_assert(env, js.to_view(), std::string_view("useContext(\"rg-\" +"))
    contains_string_assert(env, js.to_view(), std::string_view("__rgName"))
    // checked state reads the context value reactively
    contains_string_assert(env, js.to_view(), std::string_view("ctx.value == window.$__uni_value(props.value)"))
    // group name is threaded into item vnodes before mount
    contains_string_assert(env, js.to_view(), std::string_view("c.p.props.__rgName"))
    // SSR renders items unchecked (children render before the provider's SSR
    // function runs, so checked state is applied at hydration)
    not_contains_string_assert(env, js.to_view(), std::string_view("checked=\"true\""))
}

@test
public func components_toggle_group_children(env : &mut TestEnv) {
    var page = HtmlPage()
    #html {
        <ToggleGroup name="tg" type="single" defaultValue="bold">
            <ToggleGroupItem value="bold">Bold</ToggleGroupItem>
            <ToggleGroupItem value="italic">Italic</ToggleGroupItem>
        </ToggleGroup>
    }
    var html = std::string()
    html.append_view(page.getHtml())
    // both items render; SSR shows them unpressed (no aria-pressed yet)
    contains_string_assert(env, html.to_view(), std::string_view(">Bold</button>"))
    contains_string_assert(env, html.to_view(), std::string_view(">Italic</button>"))
    not_contains_string_assert(env, html.to_view(), std::string_view("aria-pressed=\"true\""))
    var js = std::string()
    js.append_view(page.getJs())
    // context wiring: createContext + useContext under "tg-" + name
    contains_string_assert(env, js.to_view(), std::string_view("createContext(\"tg-\" +"))
    contains_string_assert(env, js.to_view(), std::string_view("useContext(\"tg-\" +"))
}

@test
public func components_toggle_group_multiple_js(env : &mut TestEnv) {
    var page = HtmlPage()
    #html {
        <ToggleGroup name="tg" type="multiple" defaultValue={["a"]}>
            <ToggleGroupItem value="a">A</ToggleGroupItem>
            <ToggleGroupItem value="b">B</ToggleGroupItem>
        </ToggleGroup>
    }
    var html = std::string()
    html.append_view(page.getHtml())
    // Both items render; SSR pressed state is refined at hydration.
    contains_string_assert(env, html.to_view(), std::string_view(">A</button>"))
    contains_string_assert(env, html.to_view(), std::string_view(">B</button>"))
    var js = std::string()
    js.append_view(page.getJs())
    // multiple-mode selection logic present (indexOf membership + filter removal)
    contains_string_assert(env, js.to_view(), std::string_view("indexOf"))
    contains_string_assert(env, js.to_view(), std::string_view("filter"))
    // items compare against the context value through the reactive computed
    contains_string_assert(env, js.to_view(), std::string_view("ctx.mode == \"multiple\""))
}

@test
public func components_select_options_mode(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Select options={["Red", "Green"]} defaultValue="Red" placeholder="Color" /> }
    var html = std::string()
    html.append_view(page.getHtml())
    // trigger shows current value, not placeholder
    contains_string_assert(env, html.to_view(), std::string_view("chx-select-value\">Red</span>"))
    contains_string_assert(env, html.to_view(), std::string_view("aria-haspopup=\"listbox\""))
    // items render in the hidden listbox
    contains_string_assert(env, html.to_view(), std::string_view("data-select-value=\"Green\""))
}

@test
public func components_select_children_mode(env : &mut TestEnv) {
    var page = HtmlPage()
    #html {
        <Select placeholder="Pick">
            <SelectItem value="a">Label A</SelectItem>
            <SelectItem value="b">Label B</SelectItem>
        </Select>
    }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("data-select-value=\"a\""))
    contains_string_assert(env, html.to_view(), std::string_view("Label A"))
    contains_string_assert(env, html.to_view(), std::string_view("Label B"))
    // listbox closed on first render (data-open visibility, portaled menu)
    contains_string_assert(env, html.to_view(), std::string_view("data-open=\"false\" role=\"listbox\""))
}

// ---------------------------------------------------------------------------
// Regression tests: props spread + reactive child props (found by E2E suite)
// ---------------------------------------------------------------------------

// Every component forwards {...props} to its root element, so data-testid /
// custom attributes land on the real DOM node (shadcn behavior). The E2E
// suite relies on this; the string assertions below pin it.
@test
public func components_props_spread_reaches_root(env : &mut TestEnv) {
    var page = HtmlPage()
    #html {
        <div>
            <Checkbox data-testid="cb-test">Enable</Checkbox>
            <Radio data-testid="radio-test">A</Radio>
            <Switch data-testid="sw-test">S</Switch>
            <Toast data-testid="toast-test" defaultVisible={false}>T</Toast>
        </div>
    }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("data-testid=\"cb-test\""))
    contains_string_assert(env, html.to_view(), std::string_view("data-testid=\"radio-test\""))
    contains_string_assert(env, html.to_view(), std::string_view("data-testid=\"sw-test\""))
    contains_string_assert(env, html.to_view(), std::string_view("data-testid=\"toast-test\""))
}

// Group item state must be reactive through context: the item's pressed/
// checked value reads the context entry inside a $_ucs() computed, so the
// runtime subscribes to the provider's signal and re-renders when the group
// selection changes (this is what the E2E group tests verify in the browser).
@test
public func components_toggle_group_item_reactive(env : &mut TestEnv) {
    var page = HtmlPage()
    #html {
        <ToggleGroup name="tg" type="single" defaultValue="bold">
            <ToggleGroupItem value="bold">Bold</ToggleGroupItem>
            <ToggleGroupItem value="italic">Italic</ToggleGroupItem>
        </ToggleGroup>
    }
    var js = std::string()
    js.append_view(page.getJs())
    // pressed is a computed that reads the context value reactively
    contains_string_assert(env, js.to_view(), std::string_view("$_ucs(() => (ctx.mode"))
    contains_string_assert(env, js.to_view(), std::string_view("ctx.value == window.$__uni_value(props.value)"))
    // writes go through the provider's ctx.write callback
    contains_string_assert(env, js.to_view(), std::string_view("ctx.write(window.$__uni_value(props.value))"))
}

@test
public func components_radio_group_item_reactive(env : &mut TestEnv) {
    var page = HtmlPage()
    #html {
        <RadioGroup name="plan" defaultValue="a">
            <RadioGroupItem value="a">A</RadioGroupItem>
            <RadioGroupItem value="b">B</RadioGroupItem>
        </RadioGroup>
    }
    var js = std::string()
    js.append_view(page.getJs())
    // checked reads the context value inside a reactive computed
    contains_string_assert(env, js.to_view(), std::string_view("\"checked\": $_ucs(() => ctx.value"))
    // provider publishes its state signal (raw, for the runtime wiring)
    contains_string_assert(env, js.to_view(), std::string_view("ctx.value = value;"))
    // writes go through ctx.write
    contains_string_assert(env, js.to_view(), std::string_view("ctx.write(window.$__uni_value(props.value))"))
}

// Tabs wire aria-controls / aria-labelledby so tabpanels have accessible
// names derived from their tabs (shadcn semantics; verified in the browser).
@test
public func components_tabs_aria_wiring(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Tabs id="demo" tabs={["Alpha", "Beta"]} panels={["Panel A", "Panel B"]} /> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("aria-controls=\"demo-panel-0\""))
    contains_string_assert(env, html.to_view(), std::string_view("aria-labelledby=\"demo-tab-1\""))
    contains_string_assert(env, html.to_view(), std::string_view("id=\"demo-tab-0\""))
    contains_string_assert(env, html.to_view(), std::string_view("id=\"demo-panel-1\""))
}

// Select implements the WAI-ARIA combobox/listbox pattern: the trigger is a
// button with aria-haspopup="listbox", the menu has role="listbox", options
// are role="option", and aria-activedescendant on the trigger tracks the
// highlighted option (reactive — verified in the browser with keyboard tests).
@test
public func components_select_listbox_pattern(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Select options={["a", "b"]} placeholder="Pick" /> }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("aria-haspopup=\"listbox\""))
    contains_string_assert(env, html.to_view(), std::string_view("aria-expanded=\"false\""))
    contains_string_assert(env, html.to_view(), std::string_view("role=\"listbox\""))
    contains_string_assert(env, html.to_view(), std::string_view("role=\"option\""))
    // Ids are per instance and assigned after mount (`$__uni_uid`), so the server
    // markup carries none: a hardcoded `chx-select-listbox`/`chx-select-opt-0`
    // collided as soon as a page had two selects. The universal WebView test
    // `tabs and selects get per-instance ids` asserts the mounted result.
    not_contains_string_assert(env, html.to_view(), std::string_view("chx-select-listbox"))
    not_contains_string_assert(env, html.to_view(), std::string_view("chx-select-opt-0"))
    var js = std::string()
    js.append_view(page.getJs())
    // the id base comes from the per-instance counter and the highlighted option id
    // must stay reactive (updates with keyboard nav)
    contains_string_assert(env, js.to_view(), std::string_view("$__uni_uid(\"chx-select\")"))
    contains_string_assert(env, js.to_view(), std::string_view("baseId.value + \"-opt-\" + highlight.value"))
}

// Dialog/Sheet expose a proper modal dialog: role="dialog", aria-modal, an
// accessible name from the title, and focus trapping (aria wiring + the
// focus trap effect compiled into the JS bundle).
@test
public func components_dialog_modal_aria(env : &mut TestEnv) {
    var page = HtmlPage()
    #html {
        <Dialog ariaLabel="Confirm" open={true}>
            <p>Body</p>
        </Dialog>
    }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("role=\"dialog\""))
    contains_string_assert(env, html.to_view(), std::string_view("aria-modal=\"true\""))
    contains_string_assert(env, html.to_view(), std::string_view("aria-label=\"Confirm\""))
    var js = std::string()
    js.append_view(page.getJs())
    // focus trap: the effect queries focusable elements inside the dialog
    contains_string_assert(env, js.to_view(), std::string_view("querySelectorAll"))
    contains_string_assert(env, js.to_view(), std::string_view("previouslyFocused"))
}

@test
public func components_sheet_modal_aria(env : &mut TestEnv) {
    var page = HtmlPage()
    #html {
        <Sheet title="Settings" open={true}>
            <p>Body</p>
        </Sheet>
    }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("role=\"dialog\""))
    contains_string_assert(env, html.to_view(), std::string_view("aria-modal=\"true\""))
    contains_string_assert(env, html.to_view(), std::string_view("aria-label=\"Settings\""))
}

// Select/Dialog/Sheet render overlays/menus through createPortal into
// document.body (shadcn pattern), so they escape overflow:hidden / transform
// ancestors. SSR still emits the content inline where the portal sits; the
// client moves it to body during hydration.
@test
public func components_portal_emission(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Select options={["a", "b"]} placeholder="Pick" /> }
    var js = std::string()
    js.append_view(page.getJs())
    // menu is created through the portal API on the client
    contains_string_assert(env, js.to_view(), std::string_view("$_r.createPortal"))
    // the menu keeps its data-open driven visibility (no inline style wipe)
    contains_string_assert(env, js.to_view(), std::string_view("\"data-open\": $_ucs"))
    // SSR still renders the menu inline (content must exist for no-JS + hydration).
    // Its id is per instance and assigned after mount, so it is not in the markup.
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("role=\"listbox\""))
    contains_string_assert(env, js.to_view(), std::string_view("$__uni_uid(\"chx-select\")"))
}

@test
public func components_dialog_portal_emission(env : &mut TestEnv) {
    var page = HtmlPage()
    #html {
        <Dialog ariaLabel="Confirm" open={true}>
            <p>Body</p>
        </Dialog>
    }
    var js = std::string()
    js.append_view(page.getJs())
    contains_string_assert(env, js.to_view(), std::string_view("$_r.createPortal"))
    var html = std::string()
    html.append_view(page.getHtml())
    // SSR keeps the dialog content inline
    contains_string_assert(env, html.to_view(), std::string_view("role=\"dialog\""))
    contains_string_assert(env, html.to_view(), std::string_view("aria-modal=\"true\""))
}

@test
public func components_sheet_portal_emission(env : &mut TestEnv) {
    var page = HtmlPage()
    #html {
        <Sheet title="Settings" open={true}>
            <p>Body</p>
        </Sheet>
    }
    var js = std::string()
    js.append_view(page.getJs())
    contains_string_assert(env, js.to_view(), std::string_view("$_r.createPortal"))
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("role=\"dialog\""))
    contains_string_assert(env, html.to_view(), std::string_view("aria-label=\"Settings\""))
}

// The runtime provides U.floating (public alias $__uni_floating) to anchor
// portaled menus to their trigger with fixed coordinates (re-measured on
// scroll/resize).
@test
public func components_floating_helper_present(env : &mut TestEnv) {
    var page = HtmlPage()
    page.defaultUniversalSetup()
    var js = std::string()
    js.append_view(page.getJs())
    contains_string_assert(env, js.to_view(), std::string_view("U.floating"))
    contains_string_assert(env, js.to_view(), std::string_view("getBoundingClientRect"))
}

// Tabs implement the WAI-ARIA tabs pattern: roving tabindex (only the active
// tab is in the tab order) + arrow-key navigation in the JS bundle.
@test
public func components_tabs_roving_tabindex(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Tabs id="demo" tabs={["Alpha", "Beta"]} panels={["Panel A", "Panel B"]} defaultIndex={0} /> }
    // roving tabindex is applied at hydration (SSR emits plain buttons); the
    // tablist owns the keyboard handling (verified in the browser E2E suite)
    var js = std::string()
    js.append_view(page.getJs())
    contains_string_assert(env, js.to_view(), std::string_view("tabIndex"))
    contains_string_assert(env, js.to_view(), std::string_view("ArrowRight"))
    contains_string_assert(env, js.to_view(), std::string_view("ArrowLeft"))
    contains_string_assert(env, js.to_view(), std::string_view("Home"))
    contains_string_assert(env, js.to_view(), std::string_view("End"))
}

// Dropdown menu is portaled and exposes menu/menuitem roles.
@test
public func components_dropdown_portal_and_roles(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Dropdown trigger="Actions"><DropdownItem>One</DropdownItem></Dropdown> }
    var js = std::string()
    js.append_view(page.getJs())
    contains_string_assert(env, js.to_view(), std::string_view("$_r.createPortal"))
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("role=\"menu\""))
    contains_string_assert(env, html.to_view(), std::string_view("role=\"menuitem\""))
}

// Error boundary: the runtime contains render errors (fallback UI instead of a
// dead page) and the components theme styles the fallback.
@test
public func components_error_boundary_runtime(env : &mut TestEnv) {
    var page = HtmlPage()
    page.defaultUniversalSetup()
    page.injectDefaultComponentsTheme()
    var js = std::string()
    js.append_view(page.getJs())
    contains_string_assert(env, js.to_view(), std::string_view("useErrorBoundary"))
    contains_string_assert(env, js.to_view(), std::string_view("U.render_fallback"))
    contains_string_assert(env, js.to_view(), std::string_view("chx-error-boundary"))
    contains_string_assert(env, js.to_view(), std::string_view("component render failed"))
}

// Accordion items expose arrow-key navigation between sibling items.
@test
public func components_accordion_arrow_nav(env : &mut TestEnv) {
    var page = HtmlPage()
    #html {
        <Accordion>
            <AccordionItem value="a" trigger="A">a</AccordionItem>
            <AccordionItem value="b" trigger="B">b</AccordionItem>
        </Accordion>
    }
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("data-accordion-root=\"true\""))
    // Each AccordionItem renders a trigger button with data-accordion-trigger
    contains_string_assert(env, html.to_view(), std::string_view("data-accordion-trigger=\"true\""))
    contains_string_assert(env, html.to_view(), std::string_view(">A</"))
    contains_string_assert(env, html.to_view(), std::string_view(">B</"))
}

// ---------------------------------------------------------------------------
// Event attribute filtering in hydration props (emit_universal_queue)
//
// Raw HTML event attributes (onclick="...", onmouseover="...") with text/number
// values must NOT appear in the JS hydration dispatch props. They are raw HTML
// attributes, not React-style function handlers. The SSR path (build_ssr_attrs)
// already skips them; the hydration path (emit_universal_queue) must be
// consistent.
// ---------------------------------------------------------------------------

@test
public func components_event_attr_text_skipped_from_hydration_js(env : &mut TestEnv) {
    // onclick="window.location.href='...'" is a raw HTML attribute with a text
    // value. It must NOT appear in the JS hydration dispatch props.
    var page = HtmlPage()
    #html { <Button onclick="window.location.href='/test'">Click</Button> }
    var js = std::string()
    js.append_view(page.getJs())
    not_contains_string_assert(env, js.to_view(), std::string_view("\"onclick\""))
    // The HTML side should still render the button (SSR skips the event attr)
    var html = std::string()
    html.append_view(page.getHtml())
    contains_string_assert(env, html.to_view(), std::string_view("<button"))
    contains_string_assert(env, html.to_view(), std::string_view(">Click</button>"))
}

@test
public func components_event_attr_null_skipped_from_hydration_js(env : &mut TestEnv) {
    // Bare onclick (no value) is null — must NOT appear in hydration props.
    var page = HtmlPage()
    #html { <Button onclick>Click</Button> }
    var js = std::string()
    js.append_view(page.getJs())
    not_contains_string_assert(env, js.to_view(), std::string_view("\"onclick\""))
}

@test
public func components_event_attr_number_skipped_from_hydration_js(env : &mut TestEnv) {
    // onclick={42} is a numeric value — must NOT appear in hydration props.
    var page = HtmlPage()
    #html { <Button onclick={42}>Click</Button> }
    var js = std::string()
    js.append_view(page.getJs())
    not_contains_string_assert(env, js.to_view(), std::string_view("\"onclick\""))
}

@test
public func components_event_attr_function_preserved_in_hydration_js(env : &mut TestEnv) {
    // onClick={handler} is a lambda/function — MUST appear in hydration props.
    var handler = () => { }
    var page = HtmlPage()
    #html { <Button onClick={handler}>Click</Button> }
    var js = std::string()
    js.append_view(page.getJs())
    contains_string_assert(env, js.to_view(), std::string_view("\"onClick\""))
}

@test
public func components_non_event_attr_not_skipped(env : &mut TestEnv) {
    // Non-event attributes (style, title, data-*) must still appear in hydration
    // props — only event attributes with text/number/null are filtered.
    var page = HtmlPage()
    #html { <Button style="color:red" title="T" data-x="1">Go</Button> }
    var js = std::string()
    js.append_view(page.getJs())
    contains_string_assert(env, js.to_view(), std::string_view("\"style\""))
    contains_string_assert(env, js.to_view(), std::string_view("\"title\""))
    contains_string_assert(env, js.to_view(), std::string_view("\"data-x\""))
}

@test
public func components_event_attr_skipped_comma_correctness(env : &mut TestEnv) {
    // When ALL attributes are event attrs with text values, the JS props object
    // must be empty (no trailing/leading commas). Regression: the old code used
    // i>0 for comma which broke when the first attr was skipped.
    var page = HtmlPage()
    #html { <Button onclick="doSomething()">Go</Button> }
    var js = std::string()
    js.append_view(page.getJs())
    // The dispatch props object must have no empty entry: `{,` / `,}` would both
    // come from the comma-placement bug. (It now carries declared-prop defaults
    // ahead of `children`, so the old `,``"children"`` probe is no longer valid.)
    not_contains_string_assert(env, js.to_view(), std::string_view("{,"))
    not_contains_string_assert(env, js.to_view(), std::string_view(",}"))
    // But children should still be present
    contains_string_assert(env, js.to_view(), std::string_view("children"))
}

// Test components for hydration child HTML recursion regression tests

#universal NestedTableComp(props) {
    return <div>{props.children}</div>
}

#universal SelfClosingChildComp(props) {
    return <div>{props.children}</div>
}

@test
public func components_hydration_child_html_recurses_nested_elements(env : &mut TestEnv) {
    // Phase 2: static children are emitted as client vnodes, not as an SSR HTML
    // blob in the JS bundle. The nested element structure must be represented and
    // the raw markup must not be transported through JS.
    var page = HtmlPage()
    #html { <NestedTableComp><table><tbody><tr><td>inner cell</td></tr></tbody></table></NestedTableComp> }
    var js = std::string()
    js.append_view(page.getJs())
    contains_string_assert(env, js.to_view(), std::string_view("$_ur.createElement(\"table\""))
    contains_string_assert(env, js.to_view(), std::string_view("$_ur.createElement(\"tbody\""))
    contains_string_assert(env, js.to_view(), std::string_view("$_ur.createElement(\"tr\""))
    contains_string_assert(env, js.to_view(), std::string_view("$_ur.createElement(\"td\""))
    contains_string_assert(env, js.to_view(), std::string_view("inner cell"))
    not_contains_string_assert(env, js.to_view(), std::string_view("<table>"))
}

@test
public func components_hydration_child_html_self_closing_elements(env : &mut TestEnv) {
    // Self-closing static children become vnodes without children.
    var page = HtmlPage()
    #html { <SelfClosingChildComp><div><br/><hr/></div></SelfClosingChildComp> }
    var js = std::string()
    js.append_view(page.getJs())
    contains_string_assert(env, js.to_view(), std::string_view("$_ur.createElement(\"br\""))
    contains_string_assert(env, js.to_view(), std::string_view("$_ur.createElement(\"hr\""))
    not_contains_string_assert(env, js.to_view(), std::string_view("<br/>"))
}

@test
public func components_event_attr_with_non_event_attr_mixed(env : &mut TestEnv) {
    // When a component has both a non-event attribute and an event attribute
    // with a text value, only the non-event attribute should appear in the
    // dispatch props. The event attr with text value must be skipped.
    var page = HtmlPage()
    #html { <Button data-variant="primary" onclick="handleClick()">Click</Button> }
    var js = std::string()
    js.append_view(page.getJs())
    // data-variant should be present (non-event, text value → emitted as prop)
    contains_string_assert(env, js.to_view(), std::string_view("\"data-variant\""))
    contains_string_assert(env, js.to_view(), std::string_view("primary"))
    // onclick with text value must NOT appear
    not_contains_string_assert(env, js.to_view(), std::string_view("onclick"))
}

// The default components theme must be emitted ONCE per page/bundle, however
// many times a product calls it — a Wiqis app calls `WiqisTheme` for the shell
// and again for every auth page. Emitting a fresh copy each call put the default
// tokens *after* the product's brand override, so the brand `--primary` lost and
// buttons rendered in the default colour.
@test
public func components_default_theme_is_emitted_once(env : &mut TestEnv) {
    var page = HtmlPage()
    page.injectDefaultComponentsTheme()
    page.injectDefaultComponentsTheme()

    var css = page.getCss()
    const needle = std::string_view("--primary:240 5.9% 10%")
    var count = 0
    var pos : size_t = 0u
    while(pos + needle.size() <= css.size()) {
        var rest = css.subview(pos, css.size())
        var found = rest.find_or_npos(&needle)
        if(found == std::NPOS) { break }
        count = count + 1
        pos = pos + found + needle.size()
    }
    if(count != 1) {
        var m = std::string("default --primary emitted ")
        m.append_integer(count as bigint)
        m.append_view(std::string_view(" times"))
        env.error("injectDefaultComponentsTheme must be idempotent (default --primary emitted once)")
        unsafe(test_env::ffi::log_cstr(env, LogType.Information, m.data(), 0, 0))
        return
    }
    env.success("default components theme emitted once across repeated calls")
}

// ---------------------------------------------------------------------------
// `{...props}` forwards implicit attributes only
// ---------------------------------------------------------------------------

// A declared prop is the component's API: the body reads `props.x` and renders
// what it exposes itself. The spread exists so callers can pass any implicit
// attribute (`id`, `title`, `style`, `data-*`, `aria-*`, `role`, `on*`) straight
// through. Spreading the declared names too painted `variant="ghost"`,
// `options="AppleBanana"` and `label="Pick"` onto the element as invalid
// attributes, made a component's `title` prop a native tooltip, and put a
// leading space in the class list.
public struct SpreadProbeProps {
    @optional var variant : std::string_view
    @optional var options : []std::string
    @optional var label : std::string_view
}

#universal SpreadProbe(props : SpreadProbeProps) {
    return <div {...props} data-variant={props.variant || "default"}>{props.label}</div>
}

@test
public func components_spread_forwards_implicit_attrs_only(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <SpreadProbe variant="ghost" options={["Apple", "Banana"]} label="Pick" id="probe-1" title="T" data-test-id="d1" /> }
    var html = std::string()
    html.append_view(page.getHtml())
    // declared props never reach the element...
    not_contains_string_assert(env, html.to_view(), std::string_view(" variant=\""))
    not_contains_string_assert(env, html.to_view(), std::string_view(" options=\""))
    not_contains_string_assert(env, html.to_view(), std::string_view(" label=\""))
    // ...but stay readable: the component renders them itself
    contains_string_assert(env, html.to_view(), std::string_view("data-variant=\"ghost\""))
    contains_string_assert(env, html.to_view(), std::string_view(">Pick</div>"))
    // implicit attributes still flow through the spread
    contains_string_assert(env, html.to_view(), std::string_view("id=\"probe-1\""))
    contains_string_assert(env, html.to_view(), std::string_view("title=\"T\""))
    contains_string_assert(env, html.to_view(), std::string_view("data-test-id=\"d1\""))
    // the client spread filters the same names
    var js = std::string()
    js.append_view(page.getJs())
    contains_string_assert(env, js.to_view(), std::string_view("$__uni_props_rest(window.$__uni_value(props)"))
}

// The same rule for a component from the library: a declared prop must not be
// rendered as an attribute by its root element's spread.
@test
public func components_library_root_spread_skips_declared_props(env : &mut TestEnv) {
    var page = HtmlPage()
    #html { <Button variant="destructive" size="sm" loading={false} title="T">Go</Button> }
    var html = std::string()
    html.append_view(page.getHtml())
    not_contains_string_assert(env, html.to_view(), std::string_view(" variant=\""))
    not_contains_string_assert(env, html.to_view(), std::string_view(" size=\""))
    not_contains_string_assert(env, html.to_view(), std::string_view(" loading=\""))
    not_contains_string_assert(env, html.to_view(), std::string_view(" disabled=\"false\""))
    contains_string_assert(env, html.to_view(), std::string_view("data-variant=\"destructive\""))
    contains_string_assert(env, html.to_view(), std::string_view("data-size=\"sm\""))
    contains_string_assert(env, html.to_view(), std::string_view("title=\"T\""))
}
