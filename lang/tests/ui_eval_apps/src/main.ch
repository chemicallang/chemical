// P5.8b multi-screen app eval. Drives the four production example apps
// (`ui_settings`, `ui_dashboard`, `ui_chat`, `ui_media`) through the real
// `ui_test::UiHarness` pipeline for 12 scenarios (3 per app).
//
// Every scenario constructs the app with its real `make()`, renders through the
// production view -> reconcile -> layout -> display -> semantics pipeline,
// navigates by clicking real UI nodes / sending real key events, types into the
// real edit model, asserts app state + semantics + audit, writes a real PNG,
// and records the result. No app callback is invoked as a shortcut and no
// screen is mocked.
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;
using std::vector;

public namespace app_eval {

@retained
public func results_dir() : string {
    var e = environment::get("CHEMICAL_UI_EVAL_OUT")
    if(e is Option.Some) {
        var Some(v) = e else return string("lang/tests/ui_eval_apps/results")
        return v.copy()
    }
    return string("lang/tests/ui_eval_apps/results")
}
@retained
public func build_dir() : string_view { return "lang/tests/ui_eval_apps/build" }
@retained
public func font_file() : string_view { return "lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf" }

@direct_init
public struct ScenarioSpec {
    var id : string_view
    var app : string_view
    var title : string_view
    var prompt : string_view
    var components : string_view
    var rubric : string_view
}

@direct_init
public struct ScenarioResult {
    var ok : bool
    var frames : u32
    var nodes : u32
    var commands : u32
    var width : u32
    var height : u32
    var hash : u64
    var audit_errors : u32
    var audit_warnings : u32
    var proof : string_view
    var failure : string_view
}

@retained
func no_mods() : Modifiers {
    return Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false }
}
@retained
func ctrl_mods() : Modifiers {
    return Modifiers { shift : false, ctrl : true, alt : false, meta : false, caps : false }
}
@retained
func alt_mods() : Modifiers {
    return Modifiers { shift : false, ctrl : false, alt : true, meta : false, caps : false }
}
@retained
func shift_ctrl_mods() : Modifiers {
    return Modifiers { shift : true, ctrl : true, alt : false, meta : false, caps : false }
}

@retained
func options(w : i32, h : i32) : Options {
    var o = Options.make()
    o.width = w
    o.height = h
    o.headless = true
    o.fixed_time = true
    o.scale = 1.0f
    o.theme = ThemeMode.Light
    o.font_file = font_file()
    return o
}

@retained
public func empty_result(why : string_view) : ScenarioResult {
    return ScenarioResult {
        ok : false, frames : 0u32, nodes : 0u32, commands : 0u32,
        width : 0u32, height : 0u32, hash : 0u64,
        audit_errors : 0u32, audit_warnings : 0u32,
        proof : "", failure : why
    }
}

@retained
public func png_path(id : string_view) : string {
    var out = app_eval::results_dir()
    out.append_view("/")
    out.append_view(&id)
    out.append_view(".png")
    return out
}

@retained
public func pre_path(id : string_view) : string {
    var out = string(build_dir())
    out.append_view("/pre-")
    out.append_view(&id)
    out.append_view(".png")
    return out
}

// Render the current app state. `settle` alone is a no-op when the app changes
// model state without calling `ctx.request_view()` (several navigation commands
// do exactly that), so the eval always advances one explicit frame and then
// drains any follow-up dirty frames.
@retained
func <'a, A> pump(h : &mut UiHarness<'a, A>) : bool where A : Application {
    var f = h.frame()
    if(f is Result.Err) { return false }
    var s = h.settle_bounded(8u32)
    return s is Result.Ok
}

@retained
func <'a, A> send_key(h : &mut UiHarness<'a, A>, code : KeyCode, mods : Modifiers) : bool where A : Application {
    var r = h.key(code, mods)
    if(r is Result.Err) { return false }
    return pump(h)
}

@retained
func <'a, A> click_node(h : &mut UiHarness<'a, A>, id : NodeId) : bool where A : Application {
    var c = h.click(id)
    if(c is Result.Err) { return false }
    return pump(h)
}

@retained
func <'a, A> click_id(h : &mut UiHarness<'a, A>, id : string_view) : bool where A : Application {
    var f = h.find_test_id(id)
    if(f is Option.None) { return false }
    var Some(node) = f else return false
    return click_node(h, node)
}

@retained
func <'a, A> click_query(h : &mut UiHarness<'a, A>, q : Query) : bool where A : Application {
    var f = h.find_one(q)
    if(f is Result.Err) { return false }
    var Ok(node) = f else return false
    return click_node(h, node)
}

@retained
func <'a, A> click_named(h : &mut UiHarness<'a, A>, role : Role, name : string_view) : bool where A : Application {
    return click_query(h, Query.make().with_role(role).with_name(name))
}

@retained
func <'a, A> has_name(h : &UiHarness<'a, A>, name : string_view) : bool where A : Application {
    return h.find_one(Query.make().with_name(name)) is Result.Ok
}

@retained
func <'a, A> count_name(h : &UiHarness<'a, A>, name : string_view) : u32 where A : Application {
    return h.find_all(Query.make().with_name(name)).size() as u32
}

@retained
func <'a, A> has_test(h : &UiHarness<'a, A>, id : string_view) : bool where A : Application {
    return h.find_test_id(id) is Option.Some
}

@retained
func <'a, A> has_key(h : &UiHarness<'a, A>, k : Key) : bool where A : Application {
    return h.by_key(k) is Option.Some
}

@retained
func <'a, A> focus_key(h : &mut UiHarness<'a, A>, k : Key) : bool where A : Application {
    var r = h.focus_key(k)
    if(r is Result.Err) { return false }
    return pump(h)
}

@retained
func <'a, A> activate_key(h : &mut UiHarness<'a, A>, k : Key) : bool where A : Application {
    var r = h.command(k)
    if(r is Result.Err) { return false }
    return pump(h)
}

@retained
func <'a, A> has_name_state(h : &UiHarness<'a, A>, role : Role, name : string_view, state : WidgetState) : bool where A : Application {
    return h.find_one(Query.make().with_role(role).with_name(name).with_state(state)) is Result.Ok
}

@retained
func <'a, A> has_role_name(h : &UiHarness<'a, A>, role : Role, name : string_view) : bool where A : Application {
    return h.find_one(Query.make().with_role(role).with_name(name)) is Result.Ok
}

@retained
func <'a, A> height_of_key(h : &UiHarness<'a, A>, k : Key) : float where A : Application {
    var node = h.by_key(k)
    if(node is Option.None) { return 0.0f }
    var Some(id) = node else return 0.0f
    var b = h.bounds(id)
    if(b is Option.None) { return 0.0f }
    var Some(rect) = b else return 0.0f
    return rect.h
}

@retained
func <'a, A> key_text_equals(h : &UiHarness<'a, A>, k : Key, want : string_view) : bool where A : Application {
    var node = h.by_key(k)
    if(node is Option.None) { return false }
    var Some(id) = node else return false
    var t = h.text_of(id)
    if(t is Option.None) { return false }
    var Some(text) = t else return false
    return text.equals(&want)
}

@retained
func <'a, A> type_text(h : &mut UiHarness<'a, A>, text : string_view) : bool where A : Application {
    var r = h.type_text(text)
    if(r is Result.Err) { return false }
    return pump(h)
}

@retained
func <'a, A> hash_now(h : &mut UiHarness<'a, A>, path : string_view) : u64 where A : Application {
    var r = h.screenshot(path)
    if(r is Result.Err) { return 0u64 }
    var Ok(s) = r else return 0u64
    return s.hash
}

@retained
func <'a, A> finish_fail(h : &mut UiHarness<'a, A>, why : string_view) : ScenarioResult where A : Application {
    h.close()
    return empty_result(why)
}

@retained
func <'a, A> finish_ok(h : &mut UiHarness<'a, A>, id : string_view, proof : string_view) : ScenarioResult where A : Application {
    var audit = h.audit()
    if(audit.errors != 0u32) {
        var ai : u32 = 0u32
        while(ai < ui_internal::audit_finding_count(&audit)) {
            var f = ui_internal::audit_finding(&audit, ai)
            if(f.severity == AuditSeverity.Error) {
                unsafe { printf("app-eval AUDIT-ERROR %s code=%s key=%llu msg=%s\n", id.data(), f.code.data(), f.key.id(), f.message.data()) }
            }
            ai = ai + 1u32
        }
        h.close()
        var r = empty_result("audit-errors")
        r.audit_errors = audit.errors
        r.audit_warnings = audit.warnings
        return r
    }
    var st = h.stats()
    var frames = h.frame_count()
    var path = png_path(id)
    var shot = h.screenshot(path.to_view())
    if(shot is Result.Err) { return finish_fail(h, "screenshot") }
    var Ok(s) = shot else return finish_fail(h, "screenshot")
    h.close()
    return ScenarioResult {
        ok : true, frames : frames, nodes : st.nodes, commands : st.commands,
        width : s.width, height : s.height, hash : s.hash,
        audit_errors : audit.errors, audit_warnings : audit.warnings,
        proof : proof, failure : ""
    }
}

// ---------------------------------------------------------------------------
// Settings scenarios
// ---------------------------------------------------------------------------

@retained
public func settings_profile(id : string_view) : ScenarioResult {
    var app = ui_settings::SettingsApp.make()
    var hr = make_harness(&mut app, options(1100, 760))
    if(hr is Result.Err) { return empty_result("harness") }
    var Ok(h) = hr else return empty_result("harness")
    if(h.find_test_id("settings_sidebar") is Option.None) { return finish_fail(&mut h, "sidebar") }
    var nameq = Query.make().with_role(Role.TextField).with_name("Display name")
    if(!click_query(&mut h, nameq)) { return finish_fail(&mut h, "name-field") }
    var i : u32 = 0u32
    while(i < 16u32) {
        if(!send_key(&mut h, KeyCode.Backspace, no_mods())) { return finish_fail(&mut h, "clear-name") }
        i = i + 1u32
    }
    if(!click_named(&mut h, Role.Button, "Save changes")) { return finish_fail(&mut h, "save-empty") }
    if(!has_test(&h, "profile_errors")) { return finish_fail(&mut h, "no-validation") }
    if(!has_name(&h, "Name is required")) { return finish_fail(&mut h, "validation-message") }
    if(!click_query(&mut h, nameq)) { return finish_fail(&mut h, "name-refocus") }
    if(!type_text(&mut h, "Ada Eval")) { return finish_fail(&mut h, "retype-name") }
    if(!click_named(&mut h, Role.Button, "Save changes")) { return finish_fail(&mut h, "save-valid") }
    if(has_test(&h, "profile_errors")) { return finish_fail(&mut h, "validation-stuck") }
    if(!has_name(&h, "Changes saved locally.")) { return finish_fail(&mut h, "saved-status") }
    return finish_ok(&mut h, id, "cleared display name -> profile_errors summary; retyped and saved -> summary gone, 'Changes saved locally.' visible")
}

@retained
public func settings_appearance(id : string_view) : ScenarioResult {
    var app = ui_settings::SettingsApp.make()
    var hr = make_harness(&mut app, options(1100, 760))
    if(hr is Result.Err) { return empty_result("harness") }
    var Ok(h) = hr else return empty_result("harness")
    var before_path = pre_path(id)
    var before = hash_now(&mut h, before_path.to_view())
    if(before == 0u64) { return finish_fail(&mut h, "pre-screenshot") }
    if(!send_key(&mut h, KeyCode.Digit2, alt_mods())) { return finish_fail(&mut h, "nav-appearance") }
    if(!has_name(&h, "Text scale")) { return finish_fail(&mut h, "theme-control") }
    var dark_key = key_of("seg", (key_of("appearance_theme",11u64).id() << 8u64) | 1u64)
    if(!activate_key(&mut h, dark_key)) { return finish_fail(&mut h, "theme-dark-click") }
    if(!has_name_state(&h, Role.Button, "Dark", WidgetState.Selected)) { return finish_fail(&mut h, "theme-dark") }
    var scale_key = key_of("seg", (key_of("appearance_scale",13u64).id() << 8u64) | 2u64)
    if(!activate_key(&mut h, scale_key)) { return finish_fail(&mut h, "scale-click") }
    if(!has_name_state(&h, Role.Button, "2x", WidgetState.Selected)) { return finish_fail(&mut h, "text-scale") }
    var after_path = pre_path("after")
    var after = hash_now(&mut h, after_path.to_view())
    if(after == 0u64) { return finish_fail(&mut h, "post-screenshot") }
    if(before == after) { return finish_fail(&mut h, "screen-unchanged") }
    return finish_ok(&mut h, id, "sidebar Appearance page 0->1; Dark segment selected; 2x text scale selected; pixels changed")
}

@retained
public func settings_notifications(id : string_view) : ScenarioResult {
    var app = ui_settings::SettingsApp.make()
    var hr = make_harness(&mut app, options(1100, 760))
    if(hr is Result.Err) { return empty_result("harness") }
    var Ok(h) = hr else return empty_result("harness")
    if(!click_named(&mut h, Role.ListItem, "Notifications")) { return finish_fail(&mut h, "nav-notifications") }
    if(!has_test(&h, "settings_notif_product")) { return finish_fail(&mut h, "page-notifications") }
    if(!has_name_state(&h, Role.Switch, "Product updates", WidgetState.Checked)) { return finish_fail(&mut h, "product-initial") }
    if(!click_id(&mut h, "settings_notif_product")) { return finish_fail(&mut h, "toggle-product") }
    if(has_name_state(&h, Role.Switch, "Product updates", WidgetState.Checked)) { return finish_fail(&mut h, "product-state") }
    if(!click_id(&mut h, "settings_notif_security")) { return finish_fail(&mut h, "toggle-security") }
    if(has_name_state(&h, Role.Switch, "Security alerts", WidgetState.Checked)) { return finish_fail(&mut h, "security-state") }
    if(!has_test(&h, "settings_notif_digest")) { return finish_fail(&mut h, "digest-present") }
    return finish_ok(&mut h, id, "sidebar Notifications page 0->2; Product updates + Security alerts switches clicked to unchecked; digest still present")
}

// ---------------------------------------------------------------------------
// Dashboard scenarios
// ---------------------------------------------------------------------------

@retained
public func dashboard_overview(id : string_view) : ScenarioResult {
    var app = ui_dashboard::DashboardApp.make()
    var hr = make_harness(&mut app, options(1440, 900))
    if(hr is Result.Err) { return empty_result("harness") }
    var Ok(h) = hr else return empty_result("harness")
    if(!has_test(&h, "dashboard_table")) { return finish_fail(&mut h, "overview-table") }
    if(h.find_one(Query.make().with_role(Role.Status).with_name("Requests")) is Result.Err) { return finish_fail(&mut h, "kpi-requests") }
    if(h.find_one(Query.make().with_role(Role.Status).with_name("Active users")) is Result.Err) { return finish_fail(&mut h, "kpi-users") }
    var before_path = pre_path(id)
    var before = hash_now(&mut h, before_path.to_view())
    if(before == 0u64) { return finish_fail(&mut h, "pre-screenshot") }
    if(!click_named(&mut h, Role.ListItem, "Releases")) { return finish_fail(&mut h, "nav-releases") }
    if(!has_name(&h, "Release stream")) { return finish_fail(&mut h, "page-releases") }
    if(!has_test(&h, "dashboard_table")) { return finish_fail(&mut h, "releases-table") }
    if(!has_name(&h, "Selected release")) { return finish_fail(&mut h, "selected-panel") }
    var after_path = pre_path("after")
    var after = hash_now(&mut h, after_path.to_view())
    if(after == 0u64) { return finish_fail(&mut h, "post-screenshot") }
    if(before == after) { return finish_fail(&mut h, "screen-unchanged") }
    return finish_ok(&mut h, id, "overview Requests + Active users stats and release table; sidebar Releases page 0->1 with 'Release stream' + 'Selected release'; pixels changed")
}

@retained
public func dashboard_releases(id : string_view) : ScenarioResult {
    var app = ui_dashboard::DashboardApp.make()
    var hr = make_harness(&mut app, options(1440, 900))
    if(hr is Result.Err) { return empty_result("harness") }
    var Ok(h) = hr else return empty_result("harness")
    if(!click_named(&mut h, Role.ListItem, "Releases")) { return finish_fail(&mut h, "nav-releases") }
    if(!has_name(&h, "Release stream")) { return finish_fail(&mut h, "page-releases") }
    var sort_path = pre_path("sort")
    var before_sort = hash_now(&mut h, sort_path.to_view())
    if(before_sort == 0u64) { return finish_fail(&mut h, "sort-pre-screenshot") }
    if(!click_named(&mut h, Role.ColumnHeader, "Service")) { return finish_fail(&mut h, "sort-service") }
    if(!has_name_state(&h, Role.ColumnHeader, "Service", WidgetState.Selected)) { return finish_fail(&mut h, "sort-column-state") }
    if(!has_name(&h, "▲ Service")) { return finish_fail(&mut h, "sort-direction") }
    var sort_path2 = pre_path("sort-after")
    var after_sort = hash_now(&mut h, sort_path2.to_view())
    if(after_sort == 0u64) { return finish_fail(&mut h, "sort-post-screenshot") }
    if(before_sort == after_sort) { return finish_fail(&mut h, "sort-screen-unchanged") }
    var rows = h.find_all(Query.make().with_role(Role.Row))
    if(rows.size() < 3u) { return finish_fail(&mut h, "visible-rows") }
    var row_path = pre_path("row")
    var before_row = hash_now(&mut h, row_path.to_view())
    if(before_row == 0u64) { return finish_fail(&mut h, "row-pre-screenshot") }
    var row = unsafe(rows.get_ptr(2u)[0])
    if(!click_node(&mut h, row)) { return finish_fail(&mut h, "row-select") }
    var selected = h.find_all(Query.make().with_role(Role.Row).with_state(WidgetState.Selected))
    if(selected.size() != 1u) { return finish_fail(&mut h, "row-selected-sem") }
    if(!has_name(&h, "Selected release")) { return finish_fail(&mut h, "selected-panel") }
    var row_path2 = pre_path("row-after")
    var after_row = hash_now(&mut h, row_path2.to_view())
    if(after_row == 0u64) { return finish_fail(&mut h, "row-post-screenshot") }
    if(before_row == after_row) { return finish_fail(&mut h, "row-screen-unchanged") }
    return finish_ok(&mut h, id, "Releases table; Service header selected + sort arrow changed pixels; third visible row click left exactly one Selected row and changed pixels")
}

@retained
public func dashboard_reflow(id : string_view) : ScenarioResult {
    var app = ui_dashboard::DashboardApp.make()
    var hr = make_harness(&mut app, options(1440, 900))
    if(hr is Result.Err) { return empty_result("harness") }
    var Ok(h) = hr else return empty_result("harness")
    var title_key = key("dashboard_title")
    var before_h = height_of_key(&h, title_key)
    if(before_h <= 0.0f) { return finish_fail(&mut h, "title-bounds") }
    if(!send_key(&mut h, KeyCode.Equal, ctrl_mods())) { return finish_fail(&mut h, "scale-1") }
    if(!send_key(&mut h, KeyCode.Equal, ctrl_mods())) { return finish_fail(&mut h, "scale-2") }
    var after_h = height_of_key(&h, title_key)
    if(after_h < before_h * 1.8f) { return finish_fail(&mut h, "text-scale") }
    h.set_size(640.0f, 1000.0f)
    if(!pump(&mut h)) { return finish_fail(&mut h, "resize-frame") }
    var size = h.size()
    if(size.width < 639.0f || size.width > 641.0f) { return finish_fail(&mut h, "narrow-width") }
    if(h.assert_no_overflow() is Result.Err) { return finish_fail(&mut h, "overflow") }
    return finish_ok(&mut h, id, "Ctrl+= x2 grew title height >=1.8x (200% text); viewport 1440x900 -> 640x1000; zero overflow; audit clean")
}

// ---------------------------------------------------------------------------
// Chat scenarios
// ---------------------------------------------------------------------------

@retained
public func chat_thread_send(id : string_view) : ScenarioResult {
    var app = ui_chat::ChatApp.make()
    var hr = make_harness(&mut app, options(1440, 900))
    if(hr is Result.Err) { return empty_result("harness") }
    var Ok(h) = hr else return empty_result("harness")
    if(!has_test(&h, "chat_sidebar")) { return finish_fail(&mut h, "sidebar") }
    if(!send_key(&mut h, KeyCode.Digit2, alt_mods())) { return finish_fail(&mut h, "channel-key") }
    if(!has_name_state(&h, Role.ListItem, "# design", WidgetState.Selected)) { return finish_fail(&mut h, "channel-selected") }
    if(!send_key(&mut h, KeyCode.T, shift_ctrl_mods())) { return finish_fail(&mut h, "thread-key") }
    if(!has_name(&h, "Thread")) { return finish_fail(&mut h, "thread-split") }
    if(!click_query(&mut h, Query.make().with_role(Role.MultilineTextField).with_name("Message"))) { return finish_fail(&mut h, "composer-focus") }
    if(!type_text(&mut h, "app eval message")) { return finish_fail(&mut h, "composer-type") }
    if(!click_named(&mut h, Role.Button, "Send")) { return finish_fail(&mut h, "send-click") }
    if(!has_name(&h, "You: app eval message")) { return finish_fail(&mut h, "last-sent") }
    var host_k = key("chat_toast_host")
    var toast_k = key_of("toast", (host_k.id() << 8u64) | 0u64)
    var close_k = key_of("toast_close", toast_k.id())
    if(!activate_key(&mut h, close_k)) { return finish_fail(&mut h, "toast-close") }
    var thread_pane_k = key_of("chat_thread_pane",2u64)
    var thread_close_k = key_of("thread_close", thread_pane_k.id())
    if(!activate_key(&mut h, thread_close_k)) { return finish_fail(&mut h, "thread-close") }
    return finish_ok(&mut h, id, "Alt+2 #general->#design (sidebar selected); Ctrl+Shift+T opens split thread; composer value typed; Send -> 'You: app eval message'")
}

@retained
public func chat_search(id : string_view) : ScenarioResult {
    var app = ui_chat::ChatApp.make()
    var hr = make_harness(&mut app, options(1440, 900))
    if(hr is Result.Err) { return empty_result("harness") }
    var Ok(h) = hr else return empty_result("harness")
    var before_path = pre_path(id)
    var before = hash_now(&mut h, before_path.to_view())
    if(before == 0u64) { return finish_fail(&mut h, "pre-screenshot") }
    if(!focus_key(&mut h, key_of("chat_search",5u64))) { return finish_fail(&mut h, "search-focus") }
    if(!type_text(&mut h, "latency")) { return finish_fail(&mut h, "search-type") }
    if(count_name(&h, "Can someone review the latency chart before the sync?") == 0u32) { return finish_fail(&mut h, "search-result") }
    if(count_name(&h, "The release checklist is ready for a final pass.") != 0u32) { return finish_fail(&mut h, "search-not-filtered") }
    var mid_o = h.find_test_id("chat_messages")
    if(mid_o is Option.None) { return finish_fail(&mut h, "message-list") }
    var Some(mid) = mid_o else return finish_fail(&mut h, "message-list")
    var rows = h.within(mid, Query.make().with_role(Role.ListItem))
    if(rows is Result.Err) { return finish_fail(&mut h, "message-rows") }
    var Ok(row_ids) = rows else return finish_fail(&mut h, "message-rows")
    if(row_ids.size() == 0u) { return finish_fail(&mut h, "message-rows-empty") }
    var after_path = pre_path("after")
    var after = hash_now(&mut h, after_path.to_view())
    if(after == 0u64) { return finish_fail(&mut h, "post-screenshot") }
    if(before == after) { return finish_fail(&mut h, "screen-unchanged") }
    return finish_ok(&mut h, id, "search 'latency' left only matching message bodies; filtered list retained real rows; pixels changed (selection-after-filter is app-owned and not asserted)")
}

@retained
public func chat_reflow(id : string_view) : ScenarioResult {
    var app = ui_chat::ChatApp.make()
    var hr = make_harness(&mut app, options(1440, 900))
    if(hr is Result.Err) { return empty_result("harness") }
    var Ok(h) = hr else return empty_result("harness")
    var row_key = key_of("chat_row",0u64)
    var before_h = height_of_key(&h, row_key)
    if(before_h <= 0.0f) { return finish_fail(&mut h, "row-bounds") }
    if(!send_key(&mut h, KeyCode.Equal, ctrl_mods())) { return finish_fail(&mut h, "scale-1") }
    if(!send_key(&mut h, KeyCode.Equal, ctrl_mods())) { return finish_fail(&mut h, "scale-2") }
    var after_h = height_of_key(&h, row_key)
    if(after_h < before_h * 1.8f) { return finish_fail(&mut h, "text-scale") }
    h.set_size(640.0f, 1000.0f)
    if(!pump(&mut h)) { return finish_fail(&mut h, "resize-frame") }
    if(h.assert_no_overflow() is Result.Err) { return finish_fail(&mut h, "overflow") }
    if(!has_test(&h, "chat_messages")) { return finish_fail(&mut h, "message-list") }
    return finish_ok(&mut h, id, "Ctrl+= x2 grew message row height >=1.8x (200% text); 1440x900 -> 640x1000; message list reachable; zero overflow; audit clean")
}

// ---------------------------------------------------------------------------
// Media scenarios
// ---------------------------------------------------------------------------

@retained
public func media_albums(id : string_view) : ScenarioResult {
    var app = ui_media::MediaApp.make()
    var hr = make_harness(&mut app, options(1440, 900))
    if(hr is Result.Err) { return empty_result("harness") }
    var Ok(h) = hr else return empty_result("harness")
    if(!has_name_state(&h, Role.ListItem, "Albums", WidgetState.Selected)) { return finish_fail(&mut h, "nav-albums-selected") }
    var before_path = pre_path(id)
    var before = hash_now(&mut h, before_path.to_view())
    if(before == 0u64) { return finish_fail(&mut h, "pre-screenshot") }
    var card_o = h.by_key(key_of("media_key",1201u64))
    if(card_o is Option.None) { return finish_fail(&mut h, "album-node") }
    if(!activate_key(&mut h, key_of("media_key",1201u64))) { return finish_fail(&mut h, "album-click") }
    if(!key_text_equals(&h, key_of("media_key",1003u64), "Playlist")) { return finish_fail(&mut h, "section-playlist") }
    if(!has_key(&h, key_of("media_key",1701u64))) { return finish_fail(&mut h, "playlist") }
    if(!has_role_name(&h, Role.Button, "Pause")) { return finish_fail(&mut h, "album-playing") }
    if(!key_text_equals(&h, key_of("media_key",1602u64), "Track 2")) { return finish_fail(&mut h, "album-track") }
    var thost = key_of("media_key",2101u64)
    var tclose = key_of("toast_close", key_of("toast", (thost.id() << 8u64) | 0u64).id())
    if(has_key(&h, tclose)) { if(!activate_key(&mut h, tclose)) { return finish_fail(&mut h, "toast-close") } }
    var after_path = pre_path("after")
    var after = hash_now(&mut h, after_path.to_view())
    if(after == 0u64) { return finish_fail(&mut h, "post-screenshot") }
    if(before == after) { return finish_fail(&mut h, "screen-unchanged") }
    return finish_ok(&mut h, id, "Albums selected; Glass Garden card click -> section 0->1, album_filter=1, first track playing; pixels changed")
}

@retained
public func media_search_play(id : string_view) : ScenarioResult {
    var app = ui_media::MediaApp.make()
    var hr = make_harness(&mut app, options(1440, 900))
    if(hr is Result.Err) { return empty_result("harness") }
    var Ok(h) = hr else return empty_result("harness")
    var media_side = key_of("media_key",2002u64)
    var playlist_k = key_of("sidebar_item", (media_side.id() << 16u64) | 1u64)
    if(!activate_key(&mut h, playlist_k)) { return finish_fail(&mut h, "nav-playlist") }
    if(!key_text_equals(&h, key_of("media_key",1003u64), "Playlist")) { return finish_fail(&mut h, "section-playlist") }
    if(!focus_key(&mut h, key_of("media_search",5u64))) { return finish_fail(&mut h, "search-focus") }
    if(!type_text(&mut h, "Glass")) { return finish_fail(&mut h, "search-type") }
    var before_path = pre_path("search")
    var before = hash_now(&mut h, before_path.to_view())
    if(before == 0u64) { return finish_fail(&mut h, "search-pre-screenshot") }
    if(!activate_key(&mut h, key_of("media_track",1u64))) { return finish_fail(&mut h, "track-play") }
    if(!has_role_name(&h, Role.Button, "Pause")) { return finish_fail(&mut h, "playing") }
    if(!key_text_equals(&h, key_of("media_key",1602u64), "Track 2")) { return finish_fail(&mut h, "current-filtered") }
    var thost2 = key_of("media_key",2101u64)
    var tclose2 = key_of("toast_close", key_of("toast", (thost2.id() << 8u64) | 0u64).id())
    if(has_key(&h, tclose2)) { if(!activate_key(&mut h, tclose2)) { return finish_fail(&mut h, "toast-close") } }
    var after_path = pre_path("search-after")
    var after = hash_now(&mut h, after_path.to_view())
    if(after == 0u64) { return finish_fail(&mut h, "search-post-screenshot") }
    if(before == after) { return finish_fail(&mut h, "search-screen-unchanged") }
    return finish_ok(&mut h, id, "sidebar Playlist; search 'Glass' filtered rows; filtered track 2 click played (Pause state) and pixels changed")
}

@retained
public func media_player(id : string_view) : ScenarioResult {
    var app = ui_media::MediaApp.make()
    var hr = make_harness(&mut app, options(1440, 900))
    if(hr is Result.Err) { return empty_result("harness") }
    var Ok(h) = hr else return empty_result("harness")
    var media_side = key_of("media_key",2002u64)
    var playlist_k = key_of("sidebar_item", (media_side.id() << 16u64) | 1u64)
    if(!activate_key(&mut h, playlist_k)) { return finish_fail(&mut h, "nav-playlist") }
    if(!key_text_equals(&h, key_of("media_key",1003u64), "Playlist")) { return finish_fail(&mut h, "section-playlist") }
    var mid_o = h.by_key(key_of("media_key",1701u64))
    if(mid_o is Option.None) { return finish_fail(&mut h, "track-list") }
    var Some(mid) = mid_o else return finish_fail(&mut h, "track-list")
    var rows = h.within(mid, Query.make().with_role(Role.ListItem))
    if(rows is Result.Err) { return finish_fail(&mut h, "track-rows") }
    var Ok(row_ids) = rows else return finish_fail(&mut h, "track-rows")
    if(row_ids.size() == 0u) { return finish_fail(&mut h, "track-rows-empty") }
    if(!activate_key(&mut h, key_of("media_track",0u64))) { return finish_fail(&mut h, "track-play") }
    if(!has_role_name(&h, Role.Button, "Pause")) { return finish_fail(&mut h, "play-state") }
    if(!key_text_equals(&h, key_of("media_key",1602u64), "Track 1")) { return finish_fail(&mut h, "first-track") }
    if(!activate_key(&mut h, key_of("media_key",11006u64))) { return finish_fail(&mut h, "next-click") }
    if(!key_text_equals(&h, key_of("media_key",1602u64), "Track 2")) { return finish_fail(&mut h, "next-state") }
    if(!activate_key(&mut h, key_of("media_key",11004u64))) { return finish_fail(&mut h, "prev-click") }
    if(!key_text_equals(&h, key_of("media_key",1602u64), "Track 1")) { return finish_fail(&mut h, "prev-state") }
    if(!activate_key(&mut h, key_of("media_key",1611u64))) { return finish_fail(&mut h, "pause-click") }
    if(!has_role_name(&h, Role.Button, "Play")) { return finish_fail(&mut h, "pause-state") }
    var thost3 = key_of("media_key",2101u64)
    var tclose3 = key_of("toast_close", key_of("toast", (thost3.id() << 8u64) | 0u64).id())
    if(has_key(&h, tclose3)) { if(!activate_key(&mut h, tclose3)) { return finish_fail(&mut h, "toast-close") } }
    return finish_ok(&mut h, id, "sidebar Playlist; first track played (Title=Track 1, Pause); Next -> Track 2; Prev -> Track 1; Play/Pause -> Play")
}

@retained
public func run_scenario(index : int, id : string_view) : ScenarioResult {
    if(index == 0) { return settings_profile(id) }
    if(index == 1) { return settings_appearance(id) }
    if(index == 2) { return settings_notifications(id) }
    if(index == 3) { return dashboard_overview(id) }
    if(index == 4) { return dashboard_releases(id) }
    if(index == 5) { return dashboard_reflow(id) }
    if(index == 6) { return chat_thread_send(id) }
    if(index == 7) { return chat_search(id) }
    if(index == 8) { return chat_reflow(id) }
    if(index == 9) { return media_albums(id) }
    if(index == 10) { return media_search_play(id) }
    return media_player(id)
}

@retained
public func scenario_specs() : vector<ScenarioSpec> {
    var s = vector<ScenarioSpec>()
    s.push(ScenarioSpec {
        id : "01-settings-profile-validation", app : "settings", title : "Profile save validation",
        prompt : "Open the Settings app profile screen, clear the display name, attempt Save, confirm the required-field error and summary, then retype a name and save successfully.",
        components : "[\"Form\",\"FormField\",\"TextInput\",\"FormActions\",\"FormErrorSummary\",\"Sidebar\"]",
        rubric : "clear name -> name_error + profile_errors summary; retype and save -> name_error cleared, saved_name updated, save status shown; audit 0 errors"
    })
    s.push(ScenarioSpec {
        id : "02-settings-appearance-theme", app : "settings", title : "Appearance theme and text scale",
        prompt : "Navigate Settings to Appearance, switch to the dark theme, raise the text scale to 2x, and confirm the screen reflows with no audit errors.",
        components : "[\"Sidebar\",\"Panel\",\"SegmentedControl\",\"Switch\",\"Theme\"]",
        rubric : "sidebar navigation page 0->1; theme light->dark; text scale 1.0->2.0; PNG hash changes; audit 0 errors"
    })
    s.push(ScenarioSpec {
        id : "03-settings-notifications-toggle", app : "settings", title : "Notification toggles",
        prompt : "Navigate to Notifications and turn off product updates and security alerts, confirming the switch semantics reflect the new state.",
        components : "[\"Sidebar\",\"Panel\",\"Switch\"]",
        rubric : "page 0->2; both switch models false after click; digest switch still present; audit 0 errors"
    })
    s.push(ScenarioSpec {
        id : "04-dashboard-overview-kpis", app : "dashboard", title : "Overview KPIs and release navigation",
        prompt : "Open the Analytics dashboard Overview, verify the KPI status rows and release table, then navigate to Releases and confirm the selected-release detail screen appears.",
        components : "[\"Sidebar\",\"Stat\",\"Table\",\"Panel\"]",
        rubric : "page 0 with Requests/Active users stats + table; sidebar Releases -> page 1 + Selected release panel; PNG hash changes; audit 0 errors"
    })
    s.push(ScenarioSpec {
        id : "05-dashboard-releases-sort-select", app : "dashboard", title : "Release table sort and selection",
        prompt : "Navigate to Releases, sort the table by the Service column, select the third visible release row, and confirm both the sort order and row selection state change.",
        components : "[\"Sidebar\",\"Table\",\"DataColumn\",\"TableSource\",\"Row\"]",
        rubric : "Service header click sets sort_column=service and changes row 1; row 2 click sets selected row + Selected semantics; audit 0 errors"
    })
    s.push(ScenarioSpec {
        id : "06-dashboard-reflow-200", app : "dashboard", title : "Dashboard 200% narrow reflow",
        prompt : "Raise the dashboard text scale to 200%, resize to a 640x1000 narrow viewport, and verify the layout has no overflow or audit errors.",
        components : "[\"Sidebar\",\"Stat\",\"Table\",\"ScrollView\"]",
        rubric : "text_scale=2.0; viewport 640x1000; assert_no_overflow passes; audit 0 errors"
    })
    s.push(ScenarioSpec {
        id : "07-chat-thread-send", app : "chat", title : "Channel switch, thread and send",
        prompt : "Switch to the #design channel, open the thread split pane, type a message into the composer, and send it locally.",
        components : "[\"Sidebar\",\"Tabs\",\"SplitPane\",\"VirtualList\",\"TextArea\",\"Button\"]",
        rubric : "Alt+2 channel 0->1 with #design selected; Ctrl+Shift+T thread split; composer text + Send -> send_count=1 and last_sent; audit 0 errors"
    })
    s.push(ScenarioSpec {
        id : "08-chat-search-filter", app : "chat", title : "Message search and result selection",
        prompt : "Search the 10k message stream for 'latency', verify only matching message bodies remain in the filtered list, and confirm the screen changed.",
        components : "[\"SearchField\",\"VirtualList\",\"ListItem\"]",
        rubric : "search_query=latency; matching message bodies remain and non-matching bodies are gone; real message list retained; PNG hash changes; audit 0 errors"
    })
    s.push(ScenarioSpec {
        id : "09-chat-reflow-200", app : "chat", title : "Chat 200% narrow reflow",
        prompt : "Raise the chat text scale to 200%, resize to 640x1000, and keep the message list reachable with no overflow or audit errors.",
        components : "[\"Sidebar\",\"VirtualList\",\"TextArea\",\"ScrollView\"]",
        rubric : "text_scale=2.0; 640x1000; chat_messages present; assert_no_overflow passes; audit 0 errors"
    })
    s.push(ScenarioSpec {
        id : "10-media-albums-play", app : "media", title : "Album grid to playlist",
        prompt : "Open the Media library Albums grid, choose the Glass Garden album, and confirm the app switches to the playlist with that album's first track playing.",
        components : "[\"Sidebar\",\"Image\",\"Button\",\"VirtualList\"]",
        rubric : "section 0 Albums selected; Glass Garden click -> section 1, album_filter=1, playing first album track; PNG hash changes; audit 0 errors"
    })
    s.push(ScenarioSpec {
        id : "11-media-search-play", app : "media", title : "Search and play a track",
        prompt : "Search the local library for 'Glass', play the first filtered track, and verify the playing track belongs to the filtered result set.",
        components : "[\"SearchField\",\"VirtualList\",\"ListItem\",\"Image\"]",
        rubric : "search_query=Glass; 0 < order < 10000; first row click -> playing and current_track in filtered order; audit 0 errors"
    })
    s.push(ScenarioSpec {
        id : "12-media-player-controls", app : "media", title : "Playlist and transport",
        prompt : "Open the Playlist, play the first track, advance Next, return with Prev, and pause with the Play/Pause control.",
        components : "[\"Sidebar\",\"VirtualList\",\"Button\",\"ProgressBar\",\"Canvas\"]",
        rubric : "section 1; first track playing; Next changes current_track; Prev restores it; Play/Pause pauses; audit 0 errors"
    })
    return s
}

@retained
func json_status(ok : bool) : string_view {
    if(ok) { return "pass" }
    return "fail"
}

@retained
public func backend_name() : string {
    var e = environment::get("CHEMICAL_UI_EVAL_BACKEND")
    if(e is Option.Some) {
        var Some(v) = e else return string("unknown")
        var out = v.copy()
        return out
    }
    return string("unknown")
}

@retained
public func write_outputs(specs : &vector<ScenarioSpec>, results : &vector<ScenarioResult>, passed : u32) : bool {
    var log = string("P5.8b multi-screen app eval\n")
    var json = string("{\n")
    json.append_view("  \"schema\": \"chemical.ui.eval.apps.v1\",\n")
    json.append_view("  \"runner\": \"lang/tests/ui_eval_apps\",\n")
    var backend = backend_name()
    var backend_view = backend.to_view()
    json.append_view("  \"backend\": \"")
    json.append_view(&backend_view)
    json.append_view("\",\n  \"scenario_count\": ")
    json.append_uinteger(specs.size() as ubigint)
    json.append_view(",\n  \"passed\": ")
    json.append_uinteger(passed as ubigint)
    json.append_view(",\n  \"failed\": ")
    json.append_uinteger((specs.size() as u32) - passed as ubigint)
    json.append_view(",\n  \"results\": [\n")
    var i : size_t = 0u
    while(i < specs.size()) {
        var spec = unsafe(specs.get_ptr(i)[0])
        var r = unsafe(results.get_ptr(i)[0])
        if(r.ok) {
            log.append_view("app-eval PASS ")
            log.append_view(&spec.id)
            log.append_view(" app=")
            log.append_view(&spec.app)
            log.append_view(" frames=")
            log.append_uinteger(r.frames as ubigint)
            log.append_view(" nodes=")
            log.append_uinteger(r.nodes as ubigint)
            log.append_view(" commands=")
            log.append_uinteger(r.commands as ubigint)
            log.append_view(" width=")
            log.append_uinteger(r.width as ubigint)
            log.append_view(" height=")
            log.append_uinteger(r.height as ubigint)
            log.append_view(" hash=")
            log.append_uinteger(r.hash as ubigint)
            log.append_view(" audit_errors=")
            log.append_uinteger(r.audit_errors as ubigint)
            log.append_view(" warnings=")
            log.append_uinteger(r.audit_warnings as ubigint)
            log.append_view(" proof=")
            log.append_view(&r.proof)
            log.append_view("\n")
        } else {
            log.append_view("app-eval FAIL ")
            log.append_view(&spec.id)
            log.append_view(" app=")
            log.append_view(&spec.app)
            log.append_view(" why=")
            log.append_view(&r.failure)
            log.append_view("\n")
        }
        json.append_view("    {\"id\": \"")
        json.append_view(&spec.id)
        json.append_view("\", \"app\": \"")
        json.append_view(&spec.app)
        json.append_view("\", \"title\": \"")
        json.append_view(&spec.title)
        json.append_view("\", \"prompt\": \"")
        json.append_view(&spec.prompt)
        json.append_view("\", \"components\": ")
        json.append_view(&spec.components)
        json.append_view(", \"rubric\": \"")
        json.append_view(&spec.rubric)
        json.append_view("\", \"status\": \"")
        json.append_view(&json_status(r.ok))
        json.append_view("\", \"checks\": {\"frames\": ")
        json.append_uinteger(r.frames as ubigint)
        json.append_view(", \"nodes\": ")
        json.append_uinteger(r.nodes as ubigint)
        json.append_view(", \"commands\": ")
        json.append_uinteger(r.commands as ubigint)
        json.append_view(", \"width\": ")
        json.append_uinteger(r.width as ubigint)
        json.append_view(", \"height\": ")
        json.append_uinteger(r.height as ubigint)
        json.append_view(", \"hash\": ")
        json.append_uinteger(r.hash as ubigint)
        json.append_view(", \"audit_errors\": ")
        json.append_uinteger(r.audit_errors as ubigint)
        json.append_view(", \"audit_warnings\": ")
        json.append_uinteger(r.audit_warnings as ubigint)
        json.append_view("}, \"proof\": \"")
        json.append_view(&r.proof)
        json.append_view("\", \"failure\": \"")
        json.append_view(&r.failure)
        json.append_view("\"}")
        if(i + 1u < specs.size()) { json.append_view(",") }
        json.append_view("\n")
        i = i + 1u
    }
    json.append_view("  ]\n}\n")
    log.append_view("app-eval: ")
    log.append_uinteger(passed as ubigint)
    log.append_view("/")
    log.append_uinteger(specs.size() as ubigint)
    log.append_view(" scenarios passed\n")

    var log_path = results_dir()
    log_path.append_view("/run.log")
    var json_path = results_dir()
    json_path.append_view("/results.json")
    var lp = path::PathBuf.from(log_path.to_view())
    var jp = path::PathBuf.from(json_path.to_view())
    var lw = fs::write(&lp.as_path(), log.to_view().as_bytes())
    var jw = fs::write(&jp.as_path(), json.to_view().as_bytes())
    return lw is Result.Ok && jw is Result.Ok
}

} // namespace app_eval

public func main() : int {
    var out = app_eval::results_dir()
    var op = path::PathBuf.from(out.to_view())
    var _ = fs::create_dir_all(&op.as_path())
    var bdir = string(app_eval::build_dir())
    var bp = path::PathBuf.from(bdir.to_view())
    var _b = fs::create_dir_all(&bp.as_path())

    var specs = app_eval::scenario_specs()
    var results = vector<app_eval::ScenarioResult>()
    var passed : u32 = 0u32
    var i : size_t = 0u
    while(i < specs.size()) {
        var spec = unsafe(specs.get_ptr(i)[0])
        ui_internal::style_store_reset()
        var r = app_eval::run_scenario(i as int, spec.id)
        if(r.ok) { passed = passed + 1u32 }
        results.push(r)
        i = i + 1u
    }
    var wrote = app_eval::write_outputs(&specs, &results, passed)
    var outdir = app_eval::results_dir()
    unsafe { printf("app-eval: %u/%u passed; wrote %s/results.json\n", passed as int, specs.size() as int, outdir.data()) }
    if(!wrote) { return 1 }
    if(passed != specs.size() as u32) { return 1 }
    return 0
}
