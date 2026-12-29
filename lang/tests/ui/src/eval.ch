// P5.8 agent eval harness: 12 representative "build this screen" prompts,
// each rendered by the real ui_kit/ui pipeline and validated with ui_test.
// This is not a screenshot mock: every scene runs view -> reconcile -> layout
// -> display -> semantics, then asserts semantics + audit and writes a PNG.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::Unit;
using std::vector;

public namespace eval_tests {

// ---------------------------------------------------------------------------
// Deterministic table source used by the data-table prompt.
// ---------------------------------------------------------------------------
public struct EvalTable { var n : size_t }
impl TableSource for EvalTable {
    func count(&self) : size_t { return self.n }
    func row_key(&self, index : size_t) : Key { return key_of("eval_table_row", index as u64) }
    func row_extent(&self, index : size_t) : float { return 32.0f }
    func cell(&self, b : &mut ViewBuilder, row : size_t, col : string_view) : NodeId {
        var label = string()
        if(col.equals("name")) { label.append_view("Project ") }
        else if(col.equals("owner")) { label.append_view("Owner ") }
        else { label.append_view("Status ") }
        label.append_uinteger(row as ubigint)
        return b.text(key_of(col, row as u64), label.to_view(), Style.new().text(TextRole.Body))
    }
    func sort(&mut self, spec : SortSpec) { }
    func filter(&mut self, query : string_view) { }
}

public func eval_date(y : i32, m : u8, d : u8) : UiDate { return UiDate.make(y, m, d) }
public func eval_unset_date() : UiDate { return UiDate.make(0i32, 0u8, 0u8) }

func page_column(b : &mut ViewBuilder) : NodeId {
    var root = ui_internal::view_root(b)
    b.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
    var page = b.column(key_of("eval_page", 1u64), Style.new().width(Dim.Fill()).padding_all(Space.LG).gap(Space.MD))
    b.child(root, page)
    return page
}

func title(b : &mut ViewBuilder, page : NodeId, text : string_view) : NodeId {
    var n = heading(b, key_of("eval_title", 2u64), HeadingProps.make(text, 1u8, "eval-title"))
    b.child(page, n)
    return n
}

func subtitle(b : &mut ViewBuilder, page : NodeId, text : string_view) : NodeId {
    var n = kit_text(b, key_of("eval_sub", 3u64), TextProps.make(text, TextRole.Caption, ColorToken.OnSurfaceMuted))
    b.child(page, n)
    return n
}

// 00 — settings profile form.
func scene_profile_form(b : &mut ViewBuilder, page : NodeId) {
    var f = form(b, key_of("eval_profile_form", 4u64), FormProps.make("Profile", "Update your public details", true, false, false, "eval-profile-form"))
    b.child(page, f.root)
    var nf = form_field(b, key_of("eval_name", 5u64), FormFieldProps.make(
        TextInputProps.make("Display name", "Ada Chen", CommandId.make(1u32), CommandId.make(2u32),
            CommandId.make(0u32), "Your name", "Visible to teammates", "", "", "", 64u32,
            false, true, false, false, false, true, false, "eval-name"), false, true))
    b.child(f.body, nf.root)
    var ef = form_field(b, key_of("eval_email", 6u64), FormFieldProps.make(
        TextInputProps.make("Email", "ada@example.com", CommandId.make(3u32), CommandId.make(4u32),
            CommandId.make(0u32), "you@example.com", "", "", "", "", 96u32,
            false, false, false, false, false, true, false, "eval-email")))
    b.child(f.body, ef.root)
    b.child(f.body, form_actions(b, key_of("eval_profile_actions", 7u64), FormActionsProps.make(
        "Save profile", CommandId.make(10u32), CommandId.make(11u32), "Cancel")))
}

// 01 — dashboard KPIs.
func scene_dashboard(b : &mut ViewBuilder, page : NodeId) {
    var row = b.row(key_of("eval_kpis", 8u64), Style.new().width(Dim.Fill()).gap(Space.MD))
    b.child(page, row)
    var s1 = stat(b, key_of("eval_kpi_revenue", 9u64), StatProps.make("Revenue", "$42.8k", "+12%", StatDeltaTone.Positive, ControlSize.Md, "eval-kpi-revenue"))
    b.child(row, s1)
    var s2 = stat(b, key_of("eval_kpi_users", 10u64), StatProps.make("Active users", "12,480", "+4.1%", StatDeltaTone.Positive, ControlSize.Md, "eval-kpi-users"))
    b.child(row, s2)
    var s3 = stat(b, key_of("eval_kpi_churn", 11u64), StatProps.make("Churn", "2.4%", "+0.3%", StatDeltaTone.Negative, ControlSize.Md, "eval-kpi-churn"))
    b.child(row, s3)
    b.child(page, divider(b, key_of("eval_kpi_div", 12u64), DividerProps.make()))
    var p = progress_bar(b, key_of("eval_kpi_progress", 13u64), ProgressBarProps.make(68.0f, 100.0f, false, "Quarter target", "68%", true, FeedbackTone.Success, 8.0f, "eval-progress"))
    b.child(page, p)
    var c = callout(b, key_of("eval_kpi_note", 14u64), CalloutProps.make("On track", "Revenue is ahead of the quarterly target.", FeedbackTone.Success, FeedbackVariant.Soft, ControlSize.Md, "", "eval-kpi-note"))
    b.child(page, c)
}

// 02 — virtualized data table.
func scene_table(b : &mut ViewBuilder, page : NodeId) {
    var cols = vector<DataColumn>()
    cols.push(DataColumn.make("name", "Name", Dim.Fill(), TextAlign.Start, true, true))
    cols.push(DataColumn.make("owner", "Owner", Dim.Fill(), TextAlign.Start, false, false))
    cols.push(DataColumn.make("status", "Status", Dim.Px(120.0f), TextAlign.Start, false, false))
    var src = EvalTable { n : 100000u64 }
    var p = TableProps.make(cols.as_span(), CommandId.make(100u32), 32.0f, 32.0f, 280.0f,
        0.0f, 0.0f, 0u32, 2u32, SelectionMode.Single, "name", false, "", false, false, "", "eval-table")
    var t = table_view(b, key_of("eval_table", 15u64), &src, p)
    b.child(page, t)
    var foot = kit_text(b, key_of("eval_table_foot", 16u64), TextProps.make("Virtualized: only visible rows are built.", TextRole.Caption, ColorToken.OnSurfaceMuted))
    b.child(page, foot)
}

// 03 — empty state with recovery.
func scene_empty(b : &mut ViewBuilder, page : NodeId) {
    var e = empty_state(b, key_of("eval_empty", 17u64), EmptyStateProps.make("No projects yet", CommandId.make(200u32), "Create a project or import an existing repository.", "○", "New project", "eval-empty"))
    b.child(page, e)
    var c = callout(b, key_of("eval_empty_tip", 18u64), CalloutProps.make("Tip", "You can also press Ctrl+K to search commands.", FeedbackTone.Info, FeedbackVariant.Outline, ControlSize.Sm, "", "eval-empty-tip"))
    b.child(page, c)
}

// 04 — sign-in form.
func scene_login(b : &mut ViewBuilder, page : NodeId) {
    var f = form(b, key_of("eval_login", 19u64), FormProps.make("Sign in", "Use your workspace account", true, false, false, "eval-login"))
    b.child(page, f.root)
    var u = text_input(b, key_of("eval_login_user", 20u64), TextInputProps.make("Email", "", CommandId.make(300u32), CommandId.make(301u32), CommandId.make(0u32), "you@example.com", "", "", "", "", 96u32, false, false, false, false, false, true, false, "eval-login-user"))
    b.child(f.body, u)
    var p = password_field(b, key_of("eval_login_pw", 21u64), TextInputProps.make("Password", "", CommandId.make(302u32), CommandId.make(303u32), CommandId.make(0u32), "", "", "", "", "", 0u32, false, false, false, false, true, true, false, "eval-login-pw"))
    b.child(f.body, p)
    var remember = checkbox(b, key_of("eval_login_remember", 22u64), CheckboxProps.make("Remember me", CommandId.make(304u32), true, false, "eval-login-remember"))
    b.child(f.body, remember)
    var a = form_actions(b, key_of("eval_login_actions", 23u64), FormActionsProps.make("Sign in", CommandId.make(305u32), CommandId.make(306u32), "Cancel"))
    b.child(f.body, a)
}

// 05 — notification/status stack.
func scene_notifications(b : &mut ViewBuilder, page : NodeId) {
    var a = alert(b, key_of("eval_alert_ok", 24u64), AlertProps.make("Saved", CommandId.make(400u32), CommandId.make(0u32), "Your changes are live.", FeedbackTone.Success, FeedbackVariant.Soft, ControlSize.Md, "✓", "Undo", "eval-alert-ok"))
    b.child(page, a)
    var w = alert(b, key_of("eval_alert_warn", 25u64), AlertProps.make("Storage almost full", CommandId.make(402u32), CommandId.make(0u32), "You have used 92% of the plan.", FeedbackTone.Warning, FeedbackVariant.Outline, ControlSize.Md, "!", "Manage", "eval-alert-warn"))
    b.child(page, w)
    var p = progress_bar(b, key_of("eval_notify_progress", 26u64), ProgressBarProps.make(92.0f, 100.0f, false, "Storage", "92%", true, FeedbackTone.Warning, 8.0f, "eval-notify-progress"))
    b.child(page, p)
    var d = status_dot(b, key_of("eval_notify_dot", 27u64), StatusDotProps.make(FeedbackTone.Success, "All systems operational", false, "eval-status-dot"))
    b.child(page, d)
}

// 06 — profile card.
func scene_profile_card(b : &mut ViewBuilder, page : NodeId) {
    var card_node = card(b, key_of("eval_member_card", 28u64), CardProps.make("Member", Space.LG, Elevation.Low, "eval-member-card"))
    b.child(page, card_node)
    var row = b.row(key_of("eval_member_row", 29u64), Style.new().width(Dim.Fill()).gap(Space.MD).align_items(Align.Center))
    b.child(card_node, row)
    var av = avatar(b, key_of("eval_member_avatar", 30u64), AvatarProps.make(ImageSource.Placeholder(), "Ada Chen", 48.0f, "eval-avatar"))
    b.child(row, av)
    var col = b.column(key_of("eval_member_col", 31u64), Style.new().width(Dim.Fill()).gap(Space.XS))
    b.child(row, col)
    var nm = kit_text(b, key_of("eval_member_name", 32u64), TextProps.make("Ada Chen", TextRole.BodyStrong, ColorToken.OnSurface))
    b.child(col, nm)
    var role = kit_text(b, key_of("eval_member_role", 33u64), TextProps.make("Staff Engineer · Platform", TextRole.Caption, ColorToken.OnSurfaceMuted))
    b.child(col, role)
    var bdg = badge(b, key_of("eval_member_badge", 34u64), BadgeProps.make("Admin", BadgeTone.Primary, BadgeSize.Sm, "eval-badge"))
    b.child(card_node, bdg)
    var btn = button(b, key_of("eval_member_view", 35u64), ButtonProps.make("View profile", CommandId.make(500u32), ButtonVariant.Secondary, ControlSize.Md, 0u32, false, false, "eval-member-view"))
    b.child(card_node, btn)
}

// 07 — command palette / keyboard shortcuts.
func scene_palette(b : &mut ViewBuilder, page : NodeId) {
    var tools = vector<ToolbarItem>()
    tools.push(ToolbarItem.make("New file", CommandId.make(600u32)))
    tools.push(ToolbarItem.make("Search", CommandId.make(601u32)))
    tools.push(ToolbarItem.make("Settings", CommandId.make(602u32)))
    var bar = toolbar(b, key_of("eval_toolbar", 36u64), ToolbarProps.make(tools.as_span(), "eval-toolbar"))
    b.child(page, bar)
    var hint = b.row(key_of("eval_shortcut_hint", 37u64), Style.new().width(Dim.Fill()).gap(Space.XS).align_items(Align.Center))
    b.child(page, hint)
    b.child(hint, kit_text(b, key_of("eval_shortcut_text", 38u64), TextProps.make("Open the command palette with", TextRole.Caption, ColorToken.OnSurfaceMuted)))
    b.child(hint, kbd(b, key_of("eval_kbd", 39u64), KbdProps.make("Ctrl + K", "eval-kbd")))
    var commands = vector<PaletteCommand>()
    commands.push(PaletteCommand.make("New file", CommandId.make(610u32), "File", "Ctrl+N"))
    commands.push(PaletteCommand.make("Open settings", CommandId.make(611u32), "Navigation", "Ctrl+,"))
    commands.push(PaletteCommand.make("Toggle theme", CommandId.make(612u32), "Appearance", "Ctrl+Shift+L"))
    var anchor = key_of("eval_palette_anchor", 40u64)
    var anchor_btn = button(b, anchor, ButtonProps.make("Commands", CommandId.make(613u32), ButtonVariant.Primary, ControlSize.Md, 0u32, false, false, "eval-palette-anchor"))
    b.child(page, anchor_btn)
    var pal = command_palette(b, key_of("eval_palette", 41u64), CommandPaletteProps.make(true, "file", commands.as_span(), anchor_btn, 0u32, 380.0f, OverlayPlacement.BottomStart, "eval-palette"))
    if(pal.is_valid()) { b.child(page, pal) }
}

// 08 — tabs + navigation.
func scene_tabs(b : &mut ViewBuilder, page : NodeId) {
    var items = vector<TabItem>()
    items.push(TabItem.make("Overview", CommandId.make(700u32), "", false, "eval-tab-overview"))
    items.push(TabItem.make("Activity", CommandId.make(701u32), "12", false, "eval-tab-activity"))
    items.push(TabItem.make("Settings", CommandId.make(702u32), "", false, "eval-tab-settings"))
    b.child(page, tabs(b, key_of("eval_tabs", 42u64), TabsProps.make(0u32, items.as_span(), "eval-tabs")))
    b.child(page, divider(b, key_of("eval_tabs_div", 43u64), DividerProps.make()))
    var body = kit_text(b, key_of("eval_tabs_body", 44u64), TextProps.make("Overview content for the selected workspace.", TextRole.Body, ColorToken.OnSurface))
    b.child(page, body)
    var status = vector<StatusItem>()
    status.push(StatusItem.make("Connected", ColorToken.Success))
    status.push(StatusItem.make("3 synced items", ColorToken.OnSurfaceMuted))
    b.child(page, status_bar(b, key_of("eval_status", 45u64), StatusBarProps.make(status.as_span(), "eval-status-bar")))
}

// 09 — date picker form.
func scene_date(b : &mut ViewBuilder, page : NodeId) {
    var cal = calendar(b, key_of("eval_calendar", 46u64), CalendarProps.make(
        eval_date(2026i32, 12u8, 1u8), eval_date(2026i32, 12u8, 8u8),
        eval_date(2026i32, 12u8, 8u8), eval_unset_date(), eval_unset_date(),
        CommandId.make(800u32), CommandId.make(801u32), CommandId.make(802u32),
        true, false, false, "eval-calendar"))
    b.child(page, cal)
    var note = callout(b, key_of("eval_date_note", 47u64), CalloutProps.make("UTC civil date", "Dates are timezone-free; apply a fixed offset only when displaying time.", FeedbackTone.Info, FeedbackVariant.Soft, ControlSize.Sm, "", "eval-date-note"))
    b.child(page, note)
}

// 10 — pricing grid.
func scene_pricing(b : &mut ViewBuilder, page : NodeId) {
    var cols = vector<GridTrack>()
    cols.push(GridTrack.Fr(1.0f))
    cols.push(GridTrack.Fr(1.0f))
    var rows = vector<GridTrack>()
    rows.push(GridTrack.Auto())
    var g = layout_grid(b, key_of("eval_pricing_grid", 48u64), GridProps.make(cols.as_span(), rows.as_span(), Space.MD, "eval-pricing-grid"))
    b.child(page, g)
    var c1 = card(b, key_of("eval_plan_free", 49u64), CardProps.make("Starter", Space.LG, Elevation.Low, "eval-plan-free"))
    b.child(g, c1)
    b.child(c1, kit_text(b, key_of("eval_plan_free_price", 50u64), TextProps.make("$0 / month", TextRole.H2, ColorToken.OnSurface)))
    b.child(c1, kit_text(b, key_of("eval_plan_free_desc", 51u64), TextProps.make("For personal projects and evaluation.", TextRole.Body, ColorToken.OnSurfaceMuted)))
    b.child(c1, button(b, key_of("eval_plan_free_btn", 52u64), ButtonProps.make("Start free", CommandId.make(900u32), ButtonVariant.Secondary, ControlSize.Md, 0u32, false, false, "eval-plan-free-btn")))
    var c2 = card(b, key_of("eval_plan_pro", 53u64), CardProps.make("Team", Space.LG, Elevation.Medium, "eval-plan-pro"))
    b.child(g, c2)
    b.child(c2, kit_text(b, key_of("eval_plan_pro_price", 54u64), TextProps.make("$24 / seat", TextRole.H2, ColorToken.OnSurface)))
    b.child(c2, kit_text(b, key_of("eval_plan_pro_desc", 55u64), TextProps.make("Shared workspace, audit log and priority support.", TextRole.Body, ColorToken.OnSurfaceMuted)))
    b.child(c2, button(b, key_of("eval_plan_pro_btn", 56u64), ButtonProps.make("Choose Team", CommandId.make(901u32), ButtonVariant.Primary, ControlSize.Md, 0u32, false, false, "eval-plan-pro-btn")))
}

// 11 — error state + retry.
func scene_error(b : &mut ViewBuilder, page : NodeId) {
    var e = error_state(b, key_of("eval_error", 57u64), ErrorStateProps.make("Request failed", CommandId.make(1000u32), "Check your connection and try again.", "HTTP 503 · upstream timeout", "Retry", "eval-error"))
    b.child(page, e)
    var row = b.row(key_of("eval_error_hint", 58u64), Style.new().width(Dim.Fill()).gap(Space.XS).align_items(Align.Center))
    b.child(page, row)
    b.child(row, kit_text(b, key_of("eval_error_hint_text", 59u64), TextProps.make("Retry with", TextRole.Caption, ColorToken.OnSurfaceMuted)))
    b.child(row, kbd(b, key_of("eval_error_kbd", 60u64), KbdProps.make("R", "eval-error-kbd")))
}

func build_scene(screen : int, b : &mut ViewBuilder) : Result<NodeId, UiError> {
    var page = page_column(b)
    title(b, page, scene_title(screen))
    subtitle(b, page, scene_subtitle(screen))
    if(screen == 0) { scene_profile_form(b, page) }
    else if(screen == 1) { scene_dashboard(b, page) }
    else if(screen == 2) { scene_table(b, page) }
    else if(screen == 3) { scene_empty(b, page) }
    else if(screen == 4) { scene_login(b, page) }
    else if(screen == 5) { scene_notifications(b, page) }
    else if(screen == 6) { scene_profile_card(b, page) }
    else if(screen == 7) { scene_palette(b, page) }
    else if(screen == 8) { scene_tabs(b, page) }
    else if(screen == 9) { scene_date(b, page) }
    else if(screen == 10) { scene_pricing(b, page) }
    else if(screen == 11) { scene_error(b, page) }
    return Result.Ok<NodeId, UiError>(ui_internal::view_root(b))
}

func scene_title(screen : int) : string_view {
    if(screen == 0) { return "Profile settings" }
    if(screen == 1) { return "Workspace dashboard" }
    if(screen == 2) { return "All projects" }
    if(screen == 3) { return "Projects" }
    if(screen == 4) { return "Sign in" }
    if(screen == 5) { return "Notifications" }
    if(screen == 6) { return "Team member" }
    if(screen == 7) { return "Commands" }
    if(screen == 8) { return "Workspace" }
    if(screen == 9) { return "Pick a date" }
    if(screen == 10) { return "Plans" }
    return "Something went wrong"
}

func scene_subtitle(screen : int) : string_view {
    if(screen == 2) { return "100k-row virtualized table; only visible rows are built." }
    if(screen == 3) { return "Empty state with a recovery action." }
    if(screen == 7) { return "Searchable command palette with keyboard shortcuts." }
    if(screen == 10) { return "Two-plan comparison built from cards and a grid." }
    return "Representative screen built with ui_kit components."
}

@direct_init
public struct EvalSceneCheck {
    var need_button : bool
    var need_heading : bool
    var need_field : bool
    var need_table : bool
    var need_alert : bool
    var need_status : bool
    var test_id : string_view
}

func check_for(screen : int) : EvalSceneCheck {
    if(screen == 0) { return EvalSceneCheck { need_button : true, need_heading : true, need_field : true, need_table : false, need_alert : false, need_status : false, test_id : "eval-profile-form" } }
    if(screen == 1) { return EvalSceneCheck { need_button : false, need_heading : true, need_field : false, need_table : false, need_alert : false, need_status : false, test_id : "eval-kpi-revenue" } }
    if(screen == 2) { return EvalSceneCheck { need_button : false, need_heading : true, need_field : false, need_table : true, need_alert : false, need_status : false, test_id : "eval-table" } }
    if(screen == 3) { return EvalSceneCheck { need_button : true, need_heading : true, need_field : false, need_table : false, need_alert : false, need_status : false, test_id : "eval-empty" } }
    if(screen == 4) { return EvalSceneCheck { need_button : true, need_heading : true, need_field : true, need_table : false, need_alert : false, need_status : false, test_id : "eval-login" } }
    if(screen == 5) { return EvalSceneCheck { need_button : true, need_heading : true, need_field : false, need_table : false, need_alert : true, need_status : true, test_id : "eval-alert-ok" } }
    if(screen == 6) { return EvalSceneCheck { need_button : true, need_heading : true, need_field : false, need_table : false, need_alert : false, need_status : false, test_id : "eval-member-card" } }
    if(screen == 7) { return EvalSceneCheck { need_button : true, need_heading : true, need_field : false, need_table : false, need_alert : false, need_status : false, test_id : "eval-palette" } }
    if(screen == 8) { return EvalSceneCheck { need_button : false, need_heading : true, need_field : false, need_table : false, need_alert : false, need_status : true, test_id : "eval-status-bar" } }
    if(screen == 9) { return EvalSceneCheck { need_button : false, need_heading : true, need_field : false, need_table : false, need_alert : false, need_status : false, test_id : "eval-calendar" } }
    if(screen == 10) { return EvalSceneCheck { need_button : true, need_heading : true, need_field : false, need_table : false, need_alert : false, need_status : false, test_id : "eval-plan-pro" } }
    return EvalSceneCheck { need_button : true, need_heading : true, need_field : false, need_table : false, need_alert : true, need_status : false, test_id : "eval-error" }
}

func scene_options() : Options {
    var o = Options.make()
    o.width = 360
    o.height = 450
    o.headless = true
    o.fixed_time = true
    o.scale = 1.0f
    o.theme = ThemeMode.Light
    o.font_file = "lang/tests/ui/assets/fonts/LiberationSans-Regular.ttf"
    return o
}

func fail_scene(id : string_view, why : string_view) : bool {
    unsafe { printf("eval FAIL %s %s\n", id.data(), why.data()) }
    return false
}

func run_scene(screen : int, id : string_view) : bool {
    var check = check_for(screen)
    var o = scene_options()
    var vp = Viewport { size : Size.new(o.width as float, o.height as float), safe_area : Insets.zero(), breakpoint : headless_breakpoint(o.width as float) }
    var b = ui_internal::new_view_builder(4096u32, o.width as float, o.height as float)
    var fr = headless_make_frame(&o, vp, 1.0f, 0u64)
    b.frame_data = fr
    b.viewport_data = vp
    var vr = build_scene(screen, &mut b)
    if(vr is Result.Err) { return fail_scene(id, "view") }
    if(ui_internal::view_diagnostic_count(&b) != 0u32) { return fail_scene(id, "builder-diagnostic") }
    var be = ui_internal::view_first_error(&b)
    if(be is Option.Some) { return fail_scene(id, "builder-error") }

    var fs = ui_internal::text_font_set_new()
    if(!unsafe(ui_internal::text_font_set_add_path(&raw mut fs, o.font_file))) {
        return fail_scene(id, "font")
    }
    var lc = ui_internal::new_layout_context(unsafe(ui_internal::text_context_from_set(&raw mut fs)), o.width as float, o.height as float)
    var ls = ui_internal::new_layout_state(4096u32)
    var theme = Theme.light()
    var lr = ui_internal::layout_run(&mut ls, &b, &lc, &theme)
    var _lr = lr
    if(ui_internal::layout_warning_count(&ls) != 0u32) { return fail_scene(id, "layout-warning") }

    var tree = ui_internal::SemanticsTree.new()
    ui_internal::semantics_build_into(&mut tree, &b, &ls, &theme, vp.size, Option.None<Key>())
    if(ui_internal::semantics_find_role(&tree, Role.Heading) is Option.None) { return fail_scene(id, "heading") }
    if(check.need_button && ui_internal::semantics_find_role(&tree, Role.Button) is Option.None) { return fail_scene(id, "button") }
    if(check.need_field && ui_internal::semantics_find_role(&tree, Role.TextField) is Option.None) { return fail_scene(id, "text-field") }
    if(check.need_table && ui_internal::semantics_find_role(&tree, Role.Table) is Option.None) { return fail_scene(id, "table") }
    if(check.need_alert && ui_internal::semantics_find_role(&tree, Role.Alert) is Option.None) { return fail_scene(id, "alert") }
    if(check.need_status && ui_internal::semantics_find_role(&tree, Role.Status) is Option.None) { return fail_scene(id, "status") }
    if(ui_internal::semantics_find_test_id(&tree, check.test_id) is Option.None) { return fail_scene(id, "test-id") }
    // Contrast is covered by the design/theme suites; the eval gate enforces
    // structural audit errors (duplicate keys, secure leaks, min targets,
    // heading order, overflow) on the real semantic tree.
    var audit_opts = AuditOptions.make()
    audit_opts.audit_contrast = false
    var report = ui_internal::semantics_audit(&tree, audit_opts)
    if(report.errors != 0u32) {
        unsafe { printf("eval FAIL %s audit-errors=%u\n", id.data(), report.errors) }
        return false
    }

    var display = ui_internal::DisplayState.new(8192u32)
    var _cmds = ui_internal::display_build(&mut display, &b, &ls, &theme, &lc.text, Size.new(o.width as float, o.height as float))
    var buffer = ui_internal::ColorBuffer.new(o.width as u32, o.height as u32)
    var raster = unsafe(ui_internal::Rasterizer.new_with_atlas_cache(&raw mut buffer, &raw mut display.atlas, &raw mut display.list.mask_cache))
    var _r = raster.render(&display.list)
    var out = string("lang/tests/ui_eval/results/")
    out.append_view(&id)
    out.append_view(".png")
    var p = path::PathBuf.from(out.to_view())
    var saved = ui_internal::raster_save_png(&buffer, &p.as_path())
    if(saved is Result.Err) { return fail_scene(id, "png") }
    var hash : u64 = 1469598103934665603u64
    var i : size_t = 0u
    while(i < buffer.pixels.size()) {
        hash = (hash ^ (unsafe(buffer.pixels.get_ptr(i)[0]) as u64)) * 1099511628211u64
        i = i + 1u
    }
    unsafe {
        printf("eval PASS %s nodes=%u commands=%u width=%u height=%u hash=%llu warnings=%u\n",
            id.data(), ui_internal::view_node_count(&b), ui_internal::display_command_count(&display),
            buffer.width, buffer.height, hash, report.warnings)
    }
    return true
}

public func run() : bool {
    var ids = vector<string_view>()
    ids.push("01-profile-form")
    ids.push("02-dashboard-kpis")
    ids.push("03-data-table")
    ids.push("04-empty-recovery")
    ids.push("05-login-form")
    ids.push("06-notifications")
    ids.push("07-profile-card")
    ids.push("08-command-palette")
    ids.push("09-tabs-navigation")
    ids.push("10-date-picker")
    ids.push("11-pricing-grid")
    ids.push("12-error-retry")
    var passed = 0u32
    var i : size_t = 0u
    while(i < ids.size()) {
        if(run_scene(i as int, unsafe(ids.get_ptr(i)[0]))) { passed = passed + 1u32 }
        i = i + 1u
    }
    unsafe { printf("ui-eval: %u/%u passed\n", passed, ids.size() as u32) }
    return passed == ids.size() as u32
}


}
