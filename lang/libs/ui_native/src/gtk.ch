// P1.14 Linux walking skeleton — GTK3/Cairo host for the P1.10 UI pipeline.
//
// GTK3 and cairo are used through hand-written extern declarations because this
// environment has the runtime libraries but no development headers/pkg-config.
// GTK owns the window; the draw callback renders the same ColorBuffer the
// headless pipeline produces and presents it through an ARGB32 cairo surface.
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_native {

public type GtkWidget = window::GtkWidget
public type GtkWindow = window::GtkWindow
public type GdkWindow = window::GdkWindow
public type GdkCursor = window::GdkCursor
@no_init @extern public struct GtkContainer {}
@no_init @extern public struct AtkObject {}
@no_init @extern public struct GList {}
@no_init @extern public struct cairo_t {}
@no_init @extern public struct cairo_surface_t {}
@no_init @extern public struct cairo_pattern_t {}

// ---------------------------------------------------------------------------
// GTK3 / cairo externs used by this host. Only the symbols the host calls are
// declared; no GTK headers are included.
// ---------------------------------------------------------------------------

@extern public unsafe func gtk_init_check(argc : *mut int, argv : *mut *mut *char) : int
@extern public unsafe func gtk_drawing_area_new() : *mut GtkWidget
@extern public unsafe func gtk_overlay_new() : *mut GtkWidget
@extern public unsafe func gtk_overlay_add_overlay(overlay : *mut GtkWidget, child : *mut GtkWidget)
@extern public unsafe func gtk_overlay_set_overlay_pass_through(overlay : *mut GtkWidget, child : *mut GtkWidget, pass_through : int)
@extern public unsafe func gtk_fixed_new() : *mut GtkWidget
@extern public unsafe func gtk_fixed_put(fixed : *mut GtkWidget, child : *mut GtkWidget, x : int, y : int)
@extern public unsafe func gtk_fixed_move(fixed : *mut GtkWidget, child : *mut GtkWidget, x : int, y : int)
@extern public unsafe func gtk_scrolled_window_new(hadjustment : *mut void, vadjustment : *mut void) : *mut GtkWidget
@extern public unsafe func gtk_scrolled_window_set_policy(scrolled : *mut GtkWidget, hpolicy : int, vpolicy : int)
@extern public unsafe func gtk_scrolled_window_set_max_content_width(scrolled : *mut GtkWidget, width : int)
@extern public unsafe func gtk_scrolled_window_set_max_content_height(scrolled : *mut GtkWidget, height : int)
@extern public unsafe func gtk_label_set_text(widget : *mut GtkWidget, text : *char)
@extern public unsafe func gtk_button_set_label(widget : *mut GtkWidget, label : *char)
@extern public unsafe func gtk_widget_set_opacity(widget : *mut GtkWidget, opacity : double)
@extern public unsafe func gtk_widget_set_can_focus(widget : *mut GtkWidget, can_focus : int)
@extern public unsafe func gtk_widget_set_events(widget : *mut GtkWidget, events : int)
@extern public unsafe func gtk_widget_set_valign(widget : *mut GtkWidget, align : int)
@extern public unsafe func gtk_widget_set_size_request(widget : *mut GtkWidget, width : int, height : int)
@extern public unsafe func gtk_widget_show(widget : *mut GtkWidget)
@extern public unsafe func gtk_widget_destroy(widget : *mut GtkWidget)
@extern public unsafe func gtk_widget_get_accessible(widget : *mut GtkWidget) : *mut AtkObject
@extern public unsafe func gtk_widget_grab_focus(widget : *mut GtkWidget)
@extern public unsafe func gtk_widget_get_mapped(widget : *mut GtkWidget) : int
@extern public unsafe func gtk_window_list_toplevels() : *mut GList
@extern public unsafe func g_list_length(list : *mut GList) : u32
@extern public unsafe func g_list_nth_data(list : *mut GList, n : u32) : *mut void
@extern public unsafe func g_list_free(list : *mut GList)
@extern public unsafe func gtk_window_get_title(window : *mut GtkWindow) : *char
@extern public unsafe func gtk_button_new_with_label(label : *char) : *mut GtkWidget
@extern public unsafe func gtk_check_button_new_with_label(label : *char) : *mut GtkWidget
@extern public unsafe func gtk_toggle_button_set_active(widget : *mut GtkWidget, active : int)
@extern public unsafe func gtk_entry_new() : *mut GtkWidget
@extern public unsafe func gtk_entry_set_text(widget : *mut GtkWidget, text : *char)
@extern public unsafe func gtk_entry_get_text(widget : *mut GtkWidget) : *char
@extern public unsafe func gtk_editable_set_editable(widget : *mut GtkWidget, editable : int)
@extern public unsafe func atk_object_set_name(obj : *mut AtkObject, name : *char)
@extern public unsafe func atk_object_set_description(obj : *mut AtkObject, description : *char)
@extern public unsafe func atk_object_get_name(obj : *mut AtkObject) : *char
@extern public unsafe func atk_object_set_role(obj : *mut AtkObject, role : int)
@extern public unsafe func gtk_container_add(container : *mut GtkContainer, child : *mut GtkWidget)
@extern public unsafe func gtk_widget_set_hexpand(widget : *mut GtkWidget, expand : int)
@extern public unsafe func gtk_widget_set_vexpand(widget : *mut GtkWidget, expand : int)
@extern public unsafe func gtk_widget_queue_draw(widget : *mut GtkWidget)
@extern public unsafe func gtk_widget_get_allocated_width(widget : *mut GtkWidget) : int
@extern public unsafe func gtk_widget_get_allocated_height(widget : *mut GtkWidget) : int
@extern public unsafe func gtk_window_resize(window : *mut GtkWidget, width : int, height : int)
@extern public unsafe func gdk_test_simulate_button(window : *mut GdkWindow, x : int, y : int, button : u32, modifiers : u32, button_action : int) : int
@extern public unsafe func gdk_test_simulate_key(window : *mut GdkWindow, x : int, y : int, keyval : u32, modifiers : u32, key_action : int) : int
@extern public unsafe func gtk_main_do_event(event : *mut void)
@extern public unsafe func gtk_events_pending() : int
@extern public unsafe func gtk_main_iteration_do(blocking : int) : int
@extern public unsafe func gdk_seat_get_pointer(seat : *mut void) : *mut void
@extern public unsafe func gdk_window_get_cursor(window : *mut GdkWindow) : *mut GdkCursor
// P3.5 system IME injection. A bare stack GdkEventKey has no GdkEventPrivate,
// so a real engine (ibus) sees no device and either ignores the key or
// dereferences heap it does not own. Allocate through GDK, attach the seat
// keyboard, and let gdk_event_free release the event's window/string/device
// references.
@extern public unsafe func gdk_event_new(type_ : int) : *mut void
@extern public unsafe func gdk_event_free(event : *mut void)
@extern public unsafe func gdk_event_set_device(event : *mut void, device : *mut void)
@extern public unsafe func gdk_display_get_default_seat(display : *mut window::GdkDisplay) : *mut void
@extern public unsafe func gdk_seat_get_keyboard(seat : *mut void) : *mut void
@extern public unsafe func g_object_ref(obj : *mut void) : *mut void

@extern public unsafe func g_source_remove(source_id : u32) : int
@extern public unsafe func clock() : i64
@extern public unsafe func cairo_image_surface_create_for_data(data : *mut u8, format_ : int, width : int, height : int, stride : int) : *mut cairo_surface_t
@extern public unsafe func cairo_set_source_surface(cr : *mut cairo_t, surface : *mut cairo_surface_t, x : double, y : double)
@extern public unsafe func cairo_get_source(cr : *mut cairo_t) : *mut cairo_pattern_t
@extern public unsafe func cairo_pattern_set_filter(pattern : *mut cairo_pattern_t, filter : int)
@extern public unsafe func gdk_cairo_set_source_pixbuf(cr : *mut cairo_t, pixbuf : *mut void, x : double, y : double)
@extern public unsafe func g_object_unref(obj : *mut void)
@extern public unsafe func cairo_paint(cr : *mut cairo_t)
@extern public unsafe func cairo_reset_clip(cr : *mut cairo_t)
@extern public unsafe func cairo_rectangle(cr : *mut cairo_t, x : double, y : double, width : double, height : double)
@extern public unsafe func cairo_clip(cr : *mut cairo_t)
@extern public unsafe func cairo_save(cr : *mut cairo_t)
@extern public unsafe func cairo_restore(cr : *mut cairo_t)
@extern public unsafe func cairo_scale(cr : *mut cairo_t, sx : double, sy : double)
@extern public unsafe func cairo_surface_flush(surface : *mut cairo_surface_t)
@extern public unsafe func cairo_surface_destroy(surface : *mut cairo_surface_t)
@extern public unsafe func cairo_surface_write_to_png(surface : *mut cairo_surface_t, filename : *char) : int

// GTK3 has no gtk_widget_get_allocated_width on some very old builds; the
// runtime here is GTK 3.24 and exports both symbols.
comptime const CAIRO_FORMAT_ARGB32 : int = 0
comptime const CAIRO_FILTER_NEAREST : int = 3
comptime const GDK_MOTION_NOTIFY : int = 3
comptime const GDK_BUTTON_PRESS : int = 4
comptime const GDK_BUTTON_RELEASE : int = 7
comptime const GDK_KEY_PRESS : int = 8
comptime const GDK_KEY_RELEASE : int = 9
comptime const GDK_LEAVE_NOTIFY : int = 11
comptime const GDK_KEY_ESCAPE : int = 0xFF1B
comptime const GDK_KEY_TAB : int = 0xFF09
comptime const GDK_KEY_SPACE : int = 0x20
comptime const GDK_KEY_RETURN : int = 0xFF0D
comptime const GDK_SCROLL : int = 31
comptime const GDK_SCROLL_SMOOTH : int = 4
comptime const GDK_SCROLL_UP : int = 0
comptime const GDK_SCROLL_DOWN : int = 1
comptime const GDK_SCROLL_LEFT : int = 2
comptime const GDK_SCROLL_RIGHT : int = 3
// GTK3's Wayland smooth-scroll path maps one smooth delta unit to ~25px.
comptime const GDK_SMOOTH_SCROLL_SCALE : float = 25.0f

// ATK role values (atk/atkobject.h). AT-SPI exposes a different role enum;
// those names are what the probe checks.
comptime const ATK_ROLE_CHECK_BOX : int = 7
comptime const ATK_ROLE_FRAME : int = 22
comptime const ATK_ROLE_IMAGE : int = 27
comptime const ATK_ROLE_LABEL : int = 28
comptime const ATK_ROLE_LIST_ITEM : int = 31
comptime const ATK_ROLE_MENU_ITEM : int = 34
comptime const ATK_ROLE_PAGE_TAB : int = 36
comptime const ATK_ROLE_PANEL : int = 38
comptime const ATK_ROLE_PROGRESS_BAR : int = 41
comptime const ATK_ROLE_PUSH_BUTTON : int = 42
comptime const ATK_ROLE_RADIO_BUTTON : int = 43
comptime const ATK_ROLE_SEPARATOR : int = 49
comptime const ATK_ROLE_TEXT : int = 60
comptime const ATK_ROLE_ENTRY : int = 77
comptime const ATK_ROLE_HEADING : int = 81
comptime const ATK_ROLE_LINK : int = 86

comptime const A11Y_NODE_CAP : u32 = 512u32
comptime const A11Y_SKIP : int = 0
comptime const A11Y_BUTTON : int = 1
comptime const A11Y_CHECK : int = 2
comptime const A11Y_ENTRY : int = 3
comptime const A11Y_LABEL : int = 4
comptime const GTK_ALIGN_FILL : int = 0
comptime const GTK_WINDOW_TOPLEVEL_VALUE : int = 0

public type GtkStartFn = (app : *mut void, frame : *FrameInfo, ctx : *mut UiCtx) => Result<Unit,UiError>
public type GtkViewFn = (app : *mut void, frame : *FrameInfo, b : *mut ViewBuilder) => Result<NodeId,UiError>
public type GtkUpdateFn = (app : *mut void, ev : *UiEvent, ctx : *mut UiCtx) => Result<Unit,UiError>
public type GtkDispatchFn = (app : *mut void, state : *mut HeadlessState, ctx : *mut UiCtx, ev : *UiEvent) => Result<Unit,UiError>
public type GtkCloseFn = (app : *mut void, frame : *FrameInfo, ctx : *mut UiCtx) => CloseAction
public type GtkCanvasPaintFn = (app : *mut void, state : *mut HeadlessState, scale : float, ui_before : u32) => Option<UiError>

// ---------------------------------------------------------------------------
// Optional test driver. The host never schedules a periodic frame pump.
// ---------------------------------------------------------------------------
@direct_init
public struct GtkTestPlan {
    var click_after_ms : u32
    var click_x : int
    var click_y : int
    var direct_click : bool
    var key_after_ms : u32
    var key_keyval : int
    var key_shift : bool
    var key2_after_ms : u32
    var key2_keyval : int
    var key2_shift : bool
    var resize_after_ms : u32
    var resize_w : int
    var resize_h : int
    var quit_after_ms : u32
    var idle_ms : u32
    var first_png : string_view
    var click_png : string_view
    var resize_png : string_view
}

@thread_local @never_destructed
var g_gtk_plan : GtkTestPlan

@thread_local @never_destructed
var g_gtk_host : *mut void = null

// GDK key/button simulation results for plan-driven input. Tests report whether
// the event was delivered by GDK or injected through the host event path.
@thread_local @never_destructed
var g_gtk_key_gdk_ok : bool = false
@thread_local @never_destructed
var g_gtk_click_gdk_ok : bool = false
public func gtk_click_gdk_ok() : bool { unsafe { return g_gtk_click_gdk_ok } }
@thread_local @never_destructed
var g_gtk_scroll_gdk_ok : bool = false
public func gtk_scroll_gdk_ok() : bool { unsafe { return g_gtk_scroll_gdk_ok } }

// P3.9 test-only control: force the full-present fallback so a real GTK run can
// be compared byte-for-byte with the damage-only present path.
@thread_local @never_destructed
var g_gtk_force_full : bool = false
public func set_gtk_force_full_present(v : bool) { unsafe { g_gtk_force_full = v } }

@direct_init
public struct GtkHostStats {
    var renders : u32
    var presents : u32
    var partial_presents : u32
    var full_presents : u32
    var last_damage_count : u32
    var last_damage_bounds : Rect
    var pixels_converted : u64
    var pixels_painted : u64
    var last_full_present : bool
    var last_scrolled : bool
}
@thread_local @never_destructed
var g_gtk_last_stats : GtkHostStats = zeroed<GtkHostStats>()
public func gtk_last_host_stats() : GtkHostStats { unsafe { return g_gtk_last_stats } }
@thread_local @never_destructed
var g_gtk_a11y_rebuilds : u32 = 0u32
public func gtk_last_a11y_rebuilds() : u32 { unsafe { return g_gtk_a11y_rebuilds } }

public func gtk_key_gdk_ok() : bool { unsafe { return g_gtk_key_gdk_ok } }

public func set_gtk_test_plan(plan : GtkTestPlan) {
    unsafe { g_gtk_plan = plan }
}

public func clear_gtk_test_plan() {
    unsafe {
        g_gtk_plan = GtkTestPlan {
            click_after_ms : 0u32, click_x : 0, click_y : 0, direct_click : false,
            key_after_ms : 0u32, key_keyval : 0, key_shift : false,
            key2_after_ms : 0u32, key2_keyval : 0, key2_shift : false,
            resize_after_ms : 0u32, resize_w : 0, resize_h : 0,
            quit_after_ms : 0u32, idle_ms : 0u32,
            first_png : "", click_png : "", resize_png : ""
        }
    }
}

@retained
public func copy_view(v : string_view) : string {
    var out = string()
    out.append_view(&v)
    return out
}

func result_error_unit(r : Result<Unit,UiError>, fallback : UiError) : UiError {
    switch(r) { Err(e) => { return e } Ok(v) => { return fallback } }
}
func result_error_node(r : Result<NodeId,UiError>, fallback : UiError) : UiError {
    switch(r) { Err(e) => { return e } Ok(v) => { return fallback } }
}
func result_error_reconcile(r : Result<ui_internal::ReconcileStats,UiError>, fallback : UiError) : UiError {
    switch(r) { Err(e) => { return e } Ok(v) => { return fallback } }
}
func result_node(r : Result<NodeId,UiError>, fallback : NodeId) : NodeId {
    switch(r) { Err(e) => { return fallback } Ok(v) => { return v } }
}
func option_u64(o : Option<u64>, fallback : u64) : u64 {
    switch(o) { Some(v) => { return v } None() => { } }
    return fallback
}
func option_char(o : Option<char>, fallback : char) : char {
    switch(o) { Some(v) => { return v } None() => { } }
    return fallback
}
@retained
public func option_event(o : Option<UiEvent>, fallback : UiEvent) : UiEvent {
    switch(o) { Some(v) => { return v } None() => { } }
    return fallback
}
func key_from_gdk(keyval : int) : KeyCode {
    switch(keyval) {
        0xFF1B => return KeyCode.Escape
        0xFF09 => return KeyCode.Tab
        0xFF0D => return KeyCode.Enter
        0xFF08 => return KeyCode.Backspace
        0xFFFF => return KeyCode.Delete
        0xFF51 => return KeyCode.Left
        0xFF53 => return KeyCode.Right
        0xFF52 => return KeyCode.Up
        0xFF54 => return KeyCode.Down
        0x20 => return KeyCode.Space
        default => { }
    }
    if(keyval >= 97 && keyval <= 122) { return (KeyCode.A as int + (keyval - 97)) as KeyCode }
    if(keyval >= 65 && keyval <= 90) { return (KeyCode.A as int + (keyval - 65)) as KeyCode }
    if(keyval >= 48 && keyval <= 57) { return (KeyCode.Digit0 as int + (keyval - 48)) as KeyCode }
    return KeyCode.Unknown
}

func mods_from_event(ev : &window::Event) : Modifiers {
    return Modifiers {
        shift : (ev.modifiers & window::MOD_SHIFT) != 0,
        ctrl : (ev.modifiers & window::MOD_CTRL) != 0,
        alt : (ev.modifiers & window::MOD_ALT) != 0,
        meta : false, caps : false
    }
}

public func map_window_event(ev : &window::Event, scale : float) : Option<UiEvent> {
    var kind = EventKind.Frame
    switch(ev.kind) {
        window::EVENT_MOUSE_DOWN => { kind = EventKind.Press }
        window::EVENT_MOUSE_UP => { kind = EventKind.Release }
        window::EVENT_MOUSE_MOVE => { kind = EventKind.PointerMove }
        window::EVENT_MOUSE_WHEEL => { kind = EventKind.Scroll }
        window::EVENT_KEY_DOWN => { kind = EventKind.KeyDown }
        window::EVENT_KEY_UP => { kind = EventKind.KeyUp }
        default => { return Option.None<UiEvent>() }
    }
    var s = scale
    if(s <= 0.0f) { s = 1.0f }
    var out = UiEvent {
        window : zeroed<WindowId>(), key : zeroed<Key>(), kind : kind,
        payload : Payload.None(), modifiers : mods_from_event(ev),
        local_x : ev.x as float / s, local_y : ev.y as float / s,
        timestamp_ms : 0.0, frame : 0u64,
        pointer_button : ev.button as u8,
        scroll_dx : 0.0f, scroll_dy : 0.0f,
        key_code : KeyCode.Unknown, key_repeat : false, text_value : ""
    }
    if(kind == EventKind.Scroll) { out.scroll_dx = ev.scroll_dx; out.scroll_dy = ev.scroll_dy }
    if(kind == EventKind.KeyDown || kind == EventKind.KeyUp) { out.key_code = key_from_gdk(ev.key) }
    return Option.Some<UiEvent>(out)
}

func <A> app_start_wrapper(app : *mut void, frame : *FrameInfo, ctx : *mut UiCtx) : Result<Unit,UiError> where A : Application {
    unsafe {
        var ar : &mut A = unsafe(&mut *(app as *mut A))
        return ar.on_start(unsafe(&*frame), unsafe(&mut *ctx))
    }
}
func <A> app_view_wrapper(app : *mut void, frame : *FrameInfo, b : *mut ViewBuilder) : Result<NodeId,UiError> where A : Application {
    unsafe {
        var ar : &A = unsafe(&*(app as *mut A))
        var br : &mut ViewBuilder = unsafe(&mut *b)
        return ar.view(unsafe(&*frame), br)
    }
}
func <A> app_update_wrapper(app : *mut void, ev : *UiEvent, ctx : *mut UiCtx) : Result<Unit,UiError> where A : Application {
    unsafe {
        var ar : &mut A = unsafe(&mut *(app as *mut A))
        return ar.update(unsafe(&*ev), unsafe(&mut *ctx))
    }
}
func <A> app_dispatch_wrapper(app : *mut void, state : *mut HeadlessState, ctx : *mut UiCtx, ev : *UiEvent) : Result<Unit,UiError> where A : Application {
    unsafe {
        var ar : &mut A = unsafe(&mut *(app as *mut A))
        return headless_dispatch_event(ar, unsafe(&mut *state), unsafe(&mut *ctx), unsafe(&*ev))
    }
}
func <A> app_close_wrapper(app : *mut void, frame : *FrameInfo, ctx : *mut UiCtx) : CloseAction where A : Application {
    unsafe {
        var ar : &mut A = unsafe(&mut *(app as *mut A))
        return ar.on_close(unsafe(&*frame), unsafe(&mut *ctx))
    }
}
func <A> app_canvas_paint_wrapper(app : *mut void, state : *mut HeadlessState, scale : float, ui_before : u32) : Option<UiError> where A : Application {
    unsafe {
        var ar : &A = unsafe(&*(app as *mut A))
        return headless_paint_and_splice(ar, unsafe(&mut *state), scale, ui_before)
    }
}
// ---------------------------------------------------------------------------
// P3.8 native accessibility mirror.
//
// The semantic tree is the source of truth. A zero-opacity, pass-through
// GtkFixed overlay mirrors the supported roles into real GTK widgets so
// AT-SPI sees a semantic tree and button actions without a second routing
// path. The first stable bounds hit-test still dispatches the click.
// ---------------------------------------------------------------------------

@direct_init
public struct GtkA11yWidget {
    var node : NodeId
    var widget : *mut GtkWidget
    var bounds : Rect
    var role : Role
    // P6.6b: stable cross-frame key and whether this mirror participates in the
    // ATK focus chain. Only interactive roles are focusable.
    var key : Key
    var focusable : bool
    var focused : bool
    var disabled : bool
}

@direct_init
public struct GtkA11y {
    var overlay : *mut GtkWidget
    var fixed : *mut GtkWidget
    var tree : ui_internal::SemanticsTree
    var signature : string
    var widgets : vector<GtkA11yWidget>
    var active : bool
    // P6.6b: whether/when real GTK focus reflects the app's focused node.
    var focus_active : bool
    var focus_has : bool
    var focus_key : Key
    var truncated : bool
    var mirrored : u32
    var skipped_clipped : u32
    var skipped_role : u32
    var overflow : u32
}

@retained
func a11y_copy(v : string_view) : string {
    var out = string()
    out.append_view(&v)
    return out
}

func a11y_flag(v : bool) : char {
    if(v) { return '1' }
    return '0'
}

// Text actually carried by the node. Deliberately excludes the role-name
// fallback so empty grouping nodes are not mirrored as verbose labels.
func a11y_text(n : &ui_internal::SemanticsNode) : string_view {
    if(n.semantics.label.size() > 0u) { return n.semantics.label }
    if(n.semantics.value.size() > 0u) { return n.semantics.value }
    if(n.semantics.alt.size() > 0u) { return n.semantics.alt }
    if(n.semantics.description.size() > 0u) { return n.semantics.description }
    return ""
}

func a11y_name(n : &ui_internal::SemanticsNode) : string_view {
    var t = a11y_text(n)
    if(t.size() > 0u) { return t }
    if(n.test_id.size() > 0u) { return n.test_id }
    return ui_internal::semantics_role_name(n.semantics.role)
}

func a11y_description(n : &ui_internal::SemanticsNode) : string_view {
    if(n.semantics.description.size() > 0u) { return n.semantics.description }
    if(n.semantics.error.size() > 0u) { return n.semantics.error }
    if(n.semantics.placeholder.size() > 0u) { return n.semantics.placeholder }
    return ""
}

func a11y_is_button_role(r : Role) : bool {
    switch(r) {
        Role.Row, Role.MenuButton, Role.TreeItem => { return true }
        default => { }
    }
    switch(r) {
        Role.Button, Role.Link, Role.MenuItem, Role.Option, Role.Tab, Role.ListItem => { return true }
        default => { }
    }
    return false
}

func a11y_is_check_role(r : Role) : bool {
    switch(r) {
        Role.Checkbox, Role.Radio, Role.Switch => { return true }
        default => { }
    }
    return false
}

func a11y_is_entry_role(r : Role) : bool {
    switch(r) {
        Role.TextField, Role.MultilineTextField, Role.SearchBox, Role.Combobox, Role.Spinbutton => { return true }
        default => { }
    }
    return false
}

func a11y_is_label_role(r : Role) : bool {
    switch(r) {
        Role.Heading, Role.Text, Role.Label, Role.Status, Role.ProgressBar, Role.Separator,
        Role.Image, Role.Group, Role.Form, Role.Main, Role.Navigation, Role.Banner,
        Role.Toolbar, Role.MenuBar, Role.List, Role.Listbox, Role.Table, Role.Grid,
        Role.Row, Role.Cell, Role.ColumnHeader, Role.Tree, Role.TabList, Role.TabPanel,
        Role.Menu, Role.Dialog, Role.AlertDialog, Role.Alert, Role.Tooltip,
        Role.ScrollView, Role.Canvas, Role.Custom, Role.Unknown => { return true }
        default => { }
    }
    return false
}

func a11y_kind(n : &ui_internal::SemanticsNode) : int {
    if(a11y_is_check_role(n.semantics.role)) { return A11Y_CHECK }
    if(a11y_is_entry_role(n.semantics.role)) { return A11Y_ENTRY }
    if(a11y_is_button_role(n.semantics.role)) { return A11Y_BUTTON }
    if(a11y_is_label_role(n.semantics.role)) { return A11Y_LABEL }
    return A11Y_SKIP
}

// P10.5: nodes that the mirror actually keeps, matching the creation loop's
// skip rules exactly. -1 means skipped.
func a11y_mirror_kind_of(n : &ui_internal::SemanticsNode) : int {
    var kind = a11y_kind(n)
    if(kind == A11Y_SKIP) {
        if(n.focusable) { return A11Y_LABEL }
        return -1
    }
    if(kind == A11Y_LABEL && a11y_text(n).size() == 0u && !n.focusable &&
       n.semantics.role != Role.ProgressBar && n.semantics.role != Role.Separator) {
        return -1
    }
    return kind
}

func a11y_atk_role(role : Role, kind : int) : int {
    if(kind == A11Y_BUTTON) {
        switch(role) {
            Role.Link => { return ATK_ROLE_LINK }
            Role.MenuItem => { return ATK_ROLE_MENU_ITEM }
            Role.Tab => { return ATK_ROLE_PAGE_TAB }
            Role.Option, Role.ListItem, Role.Row, Role.TreeItem => { return ATK_ROLE_LIST_ITEM }
            default => { return ATK_ROLE_PUSH_BUTTON }
        }
    }
    if(kind == A11Y_CHECK) {
        if(role == Role.Radio) { return ATK_ROLE_RADIO_BUTTON }
        return ATK_ROLE_CHECK_BOX
    }
    if(kind == A11Y_ENTRY) { return ATK_ROLE_ENTRY }
    switch(role) {
        Role.Heading => { return ATK_ROLE_HEADING }
        Role.Text => { return ATK_ROLE_TEXT }
        Role.Label, Role.Status => { return ATK_ROLE_LABEL }
        Role.ProgressBar => { return ATK_ROLE_PROGRESS_BAR }
        Role.Separator => { return ATK_ROLE_SEPARATOR }
        Role.Image => { return ATK_ROLE_IMAGE }
        Role.Row, Role.Cell, Role.ColumnHeader, Role.TabPanel, Role.Dialog,
        Role.AlertDialog, Role.Tooltip => { return ATK_ROLE_FRAME }
        default => { return ATK_ROLE_PANEL }
    }
}

@retained
func a11y_signature(tree : &ui_internal::SemanticsTree) : string {
    // Structural identity only. Labels, values, bounds, focus and scroll
    // clipping are updated in place on existing GTK widgets; rebuilding the
    // whole mirror on every keystroke/scroll damaged focus and stalled input.
    var out = string()
    out.append_integer(tree.nodes.size() as int); out.append('|')
    var i : size_t = 0u
    while(i < tree.nodes.size()) {
        var n = ui_internal::semantics_node_at(tree, i as u32)
        var kind = a11y_mirror_kind_of(&n)
        if(kind >= 0) {
            out.append_integer(kind); out.append(',')
            out.append_view(ui_internal::semantics_role_name(n.semantics.role)); out.append(',')
            out.append(a11y_flag(n.focusable && !n.semantics.states.disabled)); out.append(';')
        }
        i = i + 1u
    }
    return out
}

func a11y_clamp(v : float, lo : int, hi : int) : int {
    if(v <= lo as float) { return lo }
    if(v >= hi as float) { return hi }
    return v as int
}

func a11y_clamp_size(v : float) : int {
    if(v <= 1.0f) { return 1 }
    if(v >= 8192.0f) { return 8192 }
    return v as int
}

func gtk_a11y_destroy_widgets(a : &mut GtkA11y) {
    unsafe {
        var i : size_t = 0u
        while(i < a.widgets.size()) {
            var rec = a.widgets.get_ptr(i)[0]
            if(rec.widget != null) { gtk_widget_destroy(rec.widget) }
            i = i + 1u
        }
    }
    a.widgets.clear()
    a.mirrored = 0u32
    a.truncated = false
    a.skipped_clipped = 0u32
    a.skipped_role = 0u32
    a.overflow = 0u32
}

@retained
public unsafe func gtk_a11y_clicked_cb(widget : *mut GtkWidget, data : *mut void) {
    unsafe {
        var hp = data as *mut GtkHost
        if(hp == null) { return }
        var i : size_t = 0u
        while(i < hp.a11y.widgets.size()) {
            var rec = hp.a11y.widgets.get_ptr(i)[0]
            if(rec.widget == widget) { gtk_host_activate_semantic(hp, rec.node); return }
            i = i + 1u
        }
    }
}

// P6.6b: an ATK-focusable mirror widget gets the real GTK keyboard focus so
// AT-SPI exposes STATE_FOCUSED for the app's focused semantic node. The
// toplevel's key-press handler has already dispatched the key to the app by the
// time this child handler runs, so consuming it here only stops GTK's default
// focus traversal/activation from double-handling Tab/Space/Enter.
@retained
public unsafe func gtk_a11y_key_cb(widget : *mut GtkWidget, event : *mut void, data : *mut void) : int {
    // The pressed key still reaches the toplevel window handler through GTK's
    // event chain; consume it here so the zero-opacity mirror GtkEntry/Button
    // cannot mutate its own shadow text or trigger its default action.
    return 1
}

// P6.6b: AT-SPI Component.grab_focus (or any focus source) moves real GTK focus
// onto a mirror widget. Unless the change came from our own app-focus sync,
// route it back into the app's focus model through the same headless event
// path a Tab/click uses.
@retained
public unsafe func gtk_a11y_focus_cb(widget : *mut GtkWidget, event : *mut void, data : *mut void) : int {
    unsafe {
        var hp = data as *mut GtkHost
        if(hp == null || hp.a11y_focus_sync) { return 0 }
        if(!hp.focused) { return 0 }
        var i : size_t = 0u
        while(i < hp.a11y.widgets.size()) {
            var rec = hp.a11y.widgets.get_ptr(i)[0]
            if(rec.widget == widget && rec.focusable) {
                var old = headless_option_key(hp.state.focus_key, zeroed<Key>())
                var have_old = hp.state.focus_key.is_some()
                if(have_old && old.equals_key(rec.key)) { return 0 }
                var mods = Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false }
                if(have_old) {
                    var be = headless_event_base(EventKind.Blur, 0.0f, 0.0f, mods)
                    be.key = old
                    be.payload = Payload.Focus(FocusPayload { focused : false })
                    var _br = hp.dispatch_fn(hp.app, &raw mut hp.state, &raw mut hp.ctx, &raw mut be)
                }
                hp.state.focus_key = Option.Some<Key>(rec.key)
                hp.ctx.focus(rec.key)
                var fe = headless_event_base(EventKind.Focus, 0.0f, 0.0f, mods)
                fe.key = rec.key
                fe.payload = Payload.Focus(FocusPayload { focused : true })
                var _fr = hp.dispatch_fn(hp.app, &raw mut hp.state, &raw mut hp.ctx, &raw mut fe)
                hp.state.dirty = true
                host_queue_draw(hp)
                return 0
            }
            i = i + 1u
        }
    }
    return 0
}

// P6.6b: focus is a live property, not a structure change. Update each mirror
// record's focused flag in place so Tab/arrow focus changes only move real GTK
// focus to the existing ATK object (no destroy/recreate churn).
@retained
func gtk_a11y_update_focus(hp : *mut GtkHost) {
    unsafe {
        if(hp == null) { return }
        var have = hp.state.focus_key.is_some()
        var fk = headless_option_key(hp.state.focus_key, zeroed<Key>())
        var i : size_t = 0u
        while(i < hp.a11y.widgets.size()) {
            var rec = hp.a11y.widgets.get_ptr(i)
            rec[0].focused = have && rec[0].key.equals_key(fk)
            i = i + 1u
        }
    }
}

// Move real GTK focus onto the mirrored widget for the app's focused semantic
// node. Guarded so the resulting focus-in signal is not routed back as an
// AT-SPI focus request (it already matches the app model).
@retained
func gtk_a11y_apply_focus(hp : *mut GtkHost) {
    unsafe {
        if(hp == null) { return }
        if(!hp.focused) { hp.a11y.focus_active = false; return }
        var i : size_t = 0u
        while(i < hp.a11y.widgets.size()) {
            var rec = hp.a11y.widgets.get_ptr(i)[0]
            if(rec.focused && rec.focusable && rec.widget != null) {
                if(!hp.a11y.focus_active || !hp.a11y.focus_has || !hp.a11y.focus_key.equals_key(rec.key)) {
                    hp.a11y_focus_sync = true
                    gtk_widget_grab_focus(rec.widget)
                    hp.a11y_focus_sync = false
                    hp.a11y.focus_key = rec.key
                    hp.a11y.focus_has = true
                }
                hp.a11y.focus_active = true
                return
            }
            i = i + 1u
        }
        hp.a11y.focus_active = false
    }
}

// P10.5: update labels, values, bounds and semantic identity on the existing
// mirror widgets. Structural signature stays stable across text/bounds/scroll
// changes, so focus and ATK objects survive keystrokes and scrolling.
@retained
func gtk_a11y_update_existing(hp : *mut GtkHost) {
    unsafe {
        if(hp == null || hp.a11y.fixed == null) { return }
        var wi : size_t = 0u
        var i : size_t = 0u
        while(i < hp.a11y.tree.nodes.size() && wi < hp.a11y.widgets.size()) {
            var n = ui_internal::semantics_node_at(&hp.a11y.tree, i as u32)
            i = i + 1u
            var kind = a11y_mirror_kind_of(&n)
            if(kind < 0) { continue }
            var rp = hp.a11y.widgets.get_ptr(wi)
            var old_focusable = rp[0].focusable
            var old_disabled = rp[0].disabled
            var old_bounds = rp[0].bounds
            var widget = rp[0].widget
            rp[0].node = n.id
            rp[0].bounds = n.bounds
            rp[0].role = n.semantics.role
            rp[0].key = n.key
            var focusable = n.focusable && !n.semantics.states.disabled
            rp[0].focusable = focusable
            rp[0].disabled = n.semantics.states.disabled
            if(widget != null) {
                var label = a11y_copy(a11y_name(&n))
                var is_button = kind == A11Y_BUTTON || kind == A11Y_CHECK || (kind == A11Y_LABEL && n.focusable)
                var value = a11y_copy(n.semantics.value)
                var need_label = true
                if(kind == A11Y_ENTRY) {
                    var cur = gtk_entry_get_text(widget)
                    if(cur != null) {
                        var cv = unsafe(string_view.make_no_len(cur))
                        if(cv.equals_with_len(value.data(), value.size())) { need_label = false }
                    }
                } else {
                    var acc0 = gtk_widget_get_accessible(widget)
                    if(acc0 != null) {
                        var cur = atk_object_get_name(acc0)
                        if(cur != null) {
                            var cv = unsafe(string_view.make_no_len(cur))
                            if(cv.equals_with_len(label.data(), label.size())) { need_label = false }
                        }
                    }
                }
                if(need_label) {
                    if(is_button) { gtk_button_set_label(widget, label.data()) }
                    else if(kind == A11Y_ENTRY) { gtk_entry_set_text(widget, value.data()) }
                    else { gtk_label_set_text(widget, label.data()) }
                    var acc = gtk_widget_get_accessible(widget)
                    if(acc != null) {
                        atk_object_set_name(acc, label.data())
                        var desc = a11y_copy(a11y_description(&n))
                        if(desc.size() > 0u) { atk_object_set_description(acc, desc.data()) }
                    }
                }
                if(focusable != old_focusable) { gtk_widget_set_can_focus(widget, focusable as int) }
                if(n.semantics.states.disabled != old_disabled) {
                    if(n.semantics.states.disabled) { gtk_widget_set_sensitive(widget, 0) }
                    else { gtk_widget_set_sensitive(widget, 1) }
                }
                if(old_bounds.x != n.bounds.x || old_bounds.y != n.bounds.y ||
                   old_bounds.w != n.bounds.w || old_bounds.h != n.bounds.h) {
                    var bx = a11y_clamp(n.bounds.x, 0, hp.width as int)
                    var by = a11y_clamp(n.bounds.y, 0, hp.height as int)
                    gtk_widget_set_size_request(widget, a11y_clamp_size(n.bounds.w), a11y_clamp_size(n.bounds.h))
                    gtk_fixed_move(hp.a11y.fixed, widget, bx, by)
                }
            }
            wi = wi + 1u
        }
    }
}

@retained
func gtk_a11y_sync(host : *mut GtkHost) {
    unsafe {
        var hp = host
        if(hp == null || hp.a11y.fixed == null) { return }
        var sig = a11y_signature(&hp.a11y.tree)
        if(hp.a11y.active && sig.equals(&hp.a11y.signature)) {
            gtk_a11y_update_existing(hp)
            gtk_a11y_update_focus(hp)
            gtk_a11y_apply_focus(hp)
            return
        }
        unsafe { g_gtk_a11y_rebuilds = g_gtk_a11y_rebuilds + 1u32 }
        hp.a11y.signature.clear()
        hp.a11y.signature.append_view(sig.to_view())
        hp.a11y_focus_sync = true
        hp.a11y.focus_active = false
        hp.a11y.focus_has = false
        gtk_a11y_destroy_widgets(&mut hp.a11y)
        var i : size_t = 0u
        while(i < hp.a11y.tree.nodes.size()) {
            var n = ui_internal::semantics_node_at(&hp.a11y.tree, i as u32)
            i = i + 1u
            // P6.6b: clipped nodes inside a scroll view are still part of the
            // document a screen reader must be able to read (flat review,
            // labels, headings). Mirror them; only empty/role-less nodes are
            // skipped below.
            if(n.clipped) { hp.a11y.skipped_clipped = hp.a11y.skipped_clipped + 1u32 }
            var kind = a11y_kind(&n)
            if(kind == A11Y_SKIP) {
                // A focusable node must remain in the ATK tree even if its role
                // has no dedicated mirror; expose it as a focusable panel.
                if(n.focusable) { kind = A11Y_LABEL }
                else {
                    hp.a11y.skipped_role = hp.a11y.skipped_role + 1u32
                    continue
                }
            }
            if(kind == A11Y_LABEL && a11y_text(&n).size() == 0u && !n.focusable && n.semantics.role != Role.ProgressBar && n.semantics.role != Role.Separator) {
                hp.a11y.skipped_role = hp.a11y.skipped_role + 1u32
                continue
            }
            if(hp.a11y.mirrored >= A11Y_NODE_CAP) {
                hp.a11y.truncated = true
                hp.a11y.overflow = (hp.a11y.tree.nodes.size() - i) as u32
                break
            }
            var label = a11y_copy(a11y_name(&n))
            var widget : *mut GtkWidget = null
            if(kind == A11Y_BUTTON) {
                widget = gtk_button_new_with_label(label.data())
                var _sig = window::g_signal_connect_data(widget as *mut void, "clicked\0" as *char,
                    gtk_a11y_clicked_cb as *mut void, host as *mut void, null, 0)
            } else if(kind == A11Y_CHECK) {
                widget = gtk_check_button_new_with_label(label.data())
                if(n.semantics.states.checked) { gtk_toggle_button_set_active(widget, 1) }
                var _sig = window::g_signal_connect_data(widget as *mut void, "clicked\0" as *char,
                    gtk_a11y_clicked_cb as *mut void, host as *mut void, null, 0)
            } else if(kind == A11Y_ENTRY) {
                widget = gtk_entry_new()
                var value = a11y_copy(n.semantics.value)
                gtk_entry_set_text(widget, value.data())
                // The mirror exposes the current value but cannot route edits
                // back into the UI model; make that read-only state explicit.
                gtk_editable_set_editable(widget, 0)
            } else if(n.focusable) {
                // P6.6b: focusable charts, headers and rows need a widget whose
                // ATK implementation reports STATE_FOCUSED. GTK labels/drawing
                // areas do not, while a focusable GtkButton does even with its
                // ATK role overridden to the semantic role.
                widget = gtk_button_new_with_label(label.data())
                if(n.semantics.actions.press) {
                    var _sig = window::g_signal_connect_data(widget as *mut void, "clicked\0" as *char,
                        gtk_a11y_clicked_cb as *mut void, host as *mut void, null, 0)
                }
            } else {
                widget = gtk_label_new(label.data())
                gtk_label_set_line_wrap(widget, 0)
            }
            if(widget == null) { continue }
            var bx = a11y_clamp(n.bounds.x, 0, hp.width as int)
            var by = a11y_clamp(n.bounds.y, 0, hp.height as int)
            gtk_widget_set_size_request(widget, a11y_clamp_size(n.bounds.w), a11y_clamp_size(n.bounds.h))
            // P6.6b: mirror every node the app marks focusable, not only
            // button/check/entry roles. Charts, table headers and rows are
            // focusable in the app and must expose ATK FOCUSED too.
            var focusable = n.focusable
            if(n.semantics.states.disabled) { focusable = false }
            gtk_widget_set_can_focus(widget, focusable as int)
            gtk_widget_set_events(widget, 0)
            if(n.semantics.states.disabled) { gtk_widget_set_sensitive(widget, 0) }
            gtk_fixed_put(hp.a11y.fixed, widget, bx, by)
            gtk_widget_show(widget)
            if(focusable) {
                var _kp = window::g_signal_connect_data(widget as *mut void, "key-press-event\0" as *char,
                    gtk_a11y_key_cb as *mut void, host as *mut void, null, 0)
                var _kr = window::g_signal_connect_data(widget as *mut void, "key-release-event\0" as *char,
                    gtk_a11y_key_cb as *mut void, host as *mut void, null, 0)
                var _fi = window::g_signal_connect_data(widget as *mut void, "focus-in-event\0" as *char,
                    gtk_a11y_focus_cb as *mut void, host as *mut void, null, 0)
            }
            var acc = gtk_widget_get_accessible(widget)
            if(acc != null) {
                atk_object_set_name(acc, label.data())
                var desc = a11y_copy(a11y_description(&n))
                if(desc.size() > 0u) { atk_object_set_description(acc, desc.data()) }
                atk_object_set_role(acc, a11y_atk_role(n.semantics.role, kind))
            }
            hp.a11y.widgets.push(GtkA11yWidget { node : n.id, widget : widget, bounds : n.bounds,
                role : n.semantics.role, key : n.key, focusable : focusable,
                focused : n.semantics.states.focused, disabled : n.semantics.states.disabled })
            hp.a11y.mirrored = hp.a11y.mirrored + 1u32
        }
        hp.a11y.active = hp.a11y.mirrored > 0u32
        hp.a11y_focus_sync = false
        gtk_a11y_apply_focus(hp)
        if(hp.debug != null) {
            hp.debug.note_a11y(string_view("a11y.mirror"), string_view("a11y mirror updated"),
                hp.state.frame.frame, hp.a11y.mirrored, hp.a11y.tree.nodes.size() as u32)
        }
        var dbg = environment::get("CHEMICAL_UI_A11Y_LOG")
        if(dbg.is_some()) {
            switch(dbg) {
                Some(v) => {
                    if(v.size() > 0u) {
                        printf("A11Y_MIRROR mirrored=%u total=%u clipped=%u roles=%u cap=%u truncated=%d overflow=%u active=%d\n",
                            hp.a11y.mirrored, hp.a11y.tree.nodes.size() as u32,
                            hp.a11y.skipped_clipped, hp.a11y.skipped_role,
                            A11Y_NODE_CAP, hp.a11y.truncated as int, hp.a11y.overflow,
                            hp.a11y.active as int)
                        var _flush = fflush(null)
                    }
                }
                None() => { }
            }
        }
    }
}

// ---------------------------------------------------------------------------
// P3.6c: per-extra-window AT-SPI mirror. Every real toplevel owns its own
// zero-opacity GtkFixed overlay, so accessibility focus and actions address the
// tree of that window, not the primary.
// ---------------------------------------------------------------------------
@retained
func gtk_extra_a11y_update_focus(ew : *mut GtkExtraWindow) {
    unsafe {
        if(ew == null) { return }
        var have = ew.state.focus_key.is_some()
        var fk = headless_option_key(ew.state.focus_key, zeroed<Key>())
        var i : size_t = 0u
        while(i < ew.a11y.widgets.size()) {
            var rec = ew.a11y.widgets.get_ptr(i)
            rec[0].focused = have && rec[0].key.equals_key(fk)
            i = i + 1u
        }
    }
}

@retained
func gtk_extra_a11y_apply_focus(hp : *mut GtkHost, ew : *mut GtkExtraWindow) {
    unsafe {
        if(hp == null || ew == null) { return }
        var window_focused = hp.focused && hp.ctx.focused_window().equals_window(ew.id)
        if(!window_focused) { ew.a11y.focus_active = false; return }
        var i : size_t = 0u
        while(i < ew.a11y.widgets.size()) {
            var rec = ew.a11y.widgets.get_ptr(i)[0]
            if(rec.focused && rec.focusable && rec.widget != null) {
                if(!ew.a11y.focus_active || !ew.a11y.focus_has || !ew.a11y.focus_key.equals_key(rec.key)) {
                    ew.a11y_focus_sync = true
                    gtk_widget_grab_focus(rec.widget)
                    ew.a11y_focus_sync = false
                    ew.a11y.focus_key = rec.key
                    ew.a11y.focus_has = true
                }
                ew.a11y.focus_active = true
                return
            }
            i = i + 1u
        }
        ew.a11y.focus_active = false
    }
}

// Activate a semantic node in an extra window at a logical point through the
// same headless press/release path the native pointer uses.
@retained
func host_activate_extra_at(hp : *mut GtkHost, ew : *mut GtkExtraWindow, cx : float, cy : float) {
    unsafe {
        if(hp == null || ew == null || !ew.state_ready) { return }
        host_bind_ctx_window(hp, &raw mut ew.state, ew.id)
        // Semantic bounds are logical; headless_dispatch_event converts the
        // local point to device space for hit testing.
        var dx = cx
        var dy = cy
        var mods = Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false }
        var down = headless_event_base(EventKind.Press, dx, dy, mods)
        down.window = ew.id
        down.pointer_button = 1u8
        down.payload = Payload.Pointer(PointerPayload {
            button : 1u8, press_count : 1u8, pointer_kind : 1u8,
            pressure : 1.0f, tilt_x : 0.0f, tilt_y : 0.0f
        })
        var _dr = hp.dispatch_fn(hp.app, &raw mut ew.state, &raw mut hp.ctx, &raw mut down)
        var up = headless_event_base(EventKind.Release, dx, dy, mods)
        up.window = ew.id
        up.pointer_button = 1u8
        up.payload = Payload.Pointer(PointerPayload {
            button : 1u8, press_count : 1u8, pointer_kind : 1u8,
            pressure : 1.0f, tilt_x : 0.0f, tilt_y : 0.0f
        })
        var _ur = hp.dispatch_fn(hp.app, &raw mut ew.state, &raw mut hp.ctx, &raw mut up)
        host_store_ctx_window(hp, &raw mut ew.state, ew.id)
        ew.state.dirty = true
        gtk_widget_queue_draw(ew.area)
    }
}

@retained
func host_activate_extra_semantic(hp : *mut GtkHost, ew : *mut GtkExtraWindow, node_id : NodeId) {
    unsafe {
        if(hp == null || ew == null || !ew.state_ready) { return }
        var i : size_t = 0u
        while(i < ew.a11y.widgets.size()) {
            var rec = ew.a11y.widgets.get_ptr(i)[0]
            if(rec.node.index() == node_id.index()) {
                var cx = rec.bounds.x + rec.bounds.w * 0.5f
                var cy = rec.bounds.y + rec.bounds.h * 0.5f
                host_activate_extra_at(hp, ew, cx, cy)
                return
            }
            i = i + 1u
        }
    }
}

@retained
public unsafe func gtk_extra_a11y_clicked_cb(widget : *mut GtkWidget, data : *mut void) {
    unsafe {
        var ew = data as *mut GtkExtraWindow
        if(ew == null || ew.host == null) { return }
        var hp = ew.host as *mut GtkHost
        var i : size_t = 0u
        while(i < ew.a11y.widgets.size()) {
            var rec = ew.a11y.widgets.get_ptr(i)[0]
            if(rec.widget == widget) { host_activate_extra_semantic(hp, ew, rec.node); return }
            i = i + 1u
        }
    }
}

@retained
public unsafe func gtk_extra_a11y_key_cb(widget : *mut GtkWidget, event : *mut void, data : *mut void) : int {
    return 1
}

@retained
public unsafe func gtk_extra_a11y_focus_cb(widget : *mut GtkWidget, event : *mut void, data : *mut void) : int {
    unsafe {
        var ew = data as *mut GtkExtraWindow
        if(ew == null || ew.host == null || ew.a11y_focus_sync) { return 0 }
        var hp = ew.host as *mut GtkHost
        // An AT-SPI Component.grab_focus on this toplevel's tree is an explicit
        // request to focus this window. Route it even when the compositor has
        // not yet delivered a toplevel focus-in (hidden test surfaces can be
        // mapped without keyboard focus).
        if(!hp.ctx.focused_window().equals_window(ew.id)) { hp.ctx.focus_window(ew.id) }
        var i : size_t = 0u
        while(i < ew.a11y.widgets.size()) {
            var rec = ew.a11y.widgets.get_ptr(i)[0]
            if(rec.widget == widget && rec.focusable) {
                host_bind_ctx_window(hp, &raw mut ew.state, ew.id)
                var old = headless_option_key(ew.state.focus_key, zeroed<Key>())
                var have_old = ew.state.focus_key.is_some()
                if(have_old && old.equals_key(rec.key)) { return 0 }
                var mods = Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false }
                if(have_old) {
                    var be = headless_event_base(EventKind.Blur, 0.0f, 0.0f, mods)
                    be.window = ew.id
                    be.key = old
                    be.payload = Payload.Focus(FocusPayload { focused : false })
                    var _br = hp.dispatch_fn(hp.app, &raw mut ew.state, &raw mut hp.ctx, &raw mut be)
                }
                ew.state.focus_key = Option.Some<Key>(rec.key)
                hp.ctx.focus(rec.key)
                var fe = headless_event_base(EventKind.Focus, 0.0f, 0.0f, mods)
                fe.window = ew.id
                fe.key = rec.key
                fe.payload = Payload.Focus(FocusPayload { focused : true })
                var _fr = hp.dispatch_fn(hp.app, &raw mut ew.state, &raw mut hp.ctx, &raw mut fe)
                host_store_ctx_window(hp, &raw mut ew.state, ew.id)
                ew.state.dirty = true
                gtk_widget_queue_draw(ew.area)
                return 0
            }
            i = i + 1u
        }
    }
    return 0
}

@retained
func gtk_extra_a11y_sync(hp : *mut GtkHost, ew : *mut GtkExtraWindow) {
    unsafe {
        if(hp == null || ew == null || ew.a11y.fixed == null) { return }
        var sig = a11y_signature(&ew.a11y.tree)
        if(ew.a11y.active && sig.equals(&ew.a11y.signature)) {
            gtk_extra_a11y_update_focus(ew)
            gtk_extra_a11y_apply_focus(hp, ew)
            return
        }
        ew.a11y.signature.clear()
        ew.a11y.signature.append_view(sig.to_view())
        ew.a11y_focus_sync = true
        ew.a11y.focus_active = false
        ew.a11y.focus_has = false
        gtk_a11y_destroy_widgets(&mut ew.a11y)
        var i : size_t = 0u
        while(i < ew.a11y.tree.nodes.size()) {
            var n = ui_internal::semantics_node_at(&ew.a11y.tree, i as u32)
            i = i + 1u
            if(n.clipped) { ew.a11y.skipped_clipped = ew.a11y.skipped_clipped + 1u32 }
            var kind = a11y_kind(&n)
            if(kind == A11Y_SKIP) {
                if(n.focusable) { kind = A11Y_LABEL }
                else {
                    ew.a11y.skipped_role = ew.a11y.skipped_role + 1u32
                    continue
                }
            }
            if(kind == A11Y_LABEL && a11y_text(&n).size() == 0u && !n.focusable && n.semantics.role != Role.ProgressBar && n.semantics.role != Role.Separator) {
                ew.a11y.skipped_role = ew.a11y.skipped_role + 1u32
                continue
            }
            if(ew.a11y.mirrored >= A11Y_NODE_CAP) {
                ew.a11y.truncated = true
                ew.a11y.overflow = (ew.a11y.tree.nodes.size() - i) as u32
                break
            }
            var label = a11y_copy(a11y_name(&n))
            var widget : *mut GtkWidget = null
            if(kind == A11Y_BUTTON) {
                widget = gtk_button_new_with_label(label.data())
                var _sig = window::g_signal_connect_data(widget as *mut void, "clicked\0" as *char,
                    gtk_extra_a11y_clicked_cb as *mut void, ew as *mut void, null, 0)
            } else if(kind == A11Y_CHECK) {
                widget = gtk_check_button_new_with_label(label.data())
                if(n.semantics.states.checked) { gtk_toggle_button_set_active(widget, 1) }
                var _sig = window::g_signal_connect_data(widget as *mut void, "clicked\0" as *char,
                    gtk_extra_a11y_clicked_cb as *mut void, ew as *mut void, null, 0)
            } else if(kind == A11Y_ENTRY) {
                widget = gtk_entry_new()
                var value = a11y_copy(n.semantics.value)
                gtk_entry_set_text(widget, value.data())
                gtk_editable_set_editable(widget, 0)
            } else if(n.focusable) {
                widget = gtk_button_new_with_label(label.data())
                if(n.semantics.actions.press) {
                    var _sig = window::g_signal_connect_data(widget as *mut void, "clicked\0" as *char,
                        gtk_extra_a11y_clicked_cb as *mut void, ew as *mut void, null, 0)
                }
            } else {
                widget = gtk_label_new(label.data())
                gtk_label_set_line_wrap(widget, 0)
            }
            if(widget == null) { continue }
            var bx = a11y_clamp(n.bounds.x, 0, ew.width as int)
            var by = a11y_clamp(n.bounds.y, 0, ew.height as int)
            gtk_widget_set_size_request(widget, a11y_clamp_size(n.bounds.w), a11y_clamp_size(n.bounds.h))
            var focusable = n.focusable
            if(n.semantics.states.disabled) { focusable = false }
            gtk_widget_set_can_focus(widget, focusable as int)
            gtk_widget_set_events(widget, 0)
            if(n.semantics.states.disabled) { gtk_widget_set_sensitive(widget, 0) }
            gtk_fixed_put(ew.a11y.fixed, widget, bx, by)
            gtk_widget_show(widget)
            if(focusable) {
                var _kp = window::g_signal_connect_data(widget as *mut void, "key-press-event\0" as *char,
                    gtk_extra_a11y_key_cb as *mut void, ew as *mut void, null, 0)
                var _kr = window::g_signal_connect_data(widget as *mut void, "key-release-event\0" as *char,
                    gtk_extra_a11y_key_cb as *mut void, ew as *mut void, null, 0)
                var _fi = window::g_signal_connect_data(widget as *mut void, "focus-in-event\0" as *char,
                    gtk_extra_a11y_focus_cb as *mut void, ew as *mut void, null, 0)
            }
            var acc = gtk_widget_get_accessible(widget)
            if(acc != null) {
                atk_object_set_name(acc, label.data())
                var desc = a11y_copy(a11y_description(&n))
                if(desc.size() > 0u) { atk_object_set_description(acc, desc.data()) }
                atk_object_set_role(acc, a11y_atk_role(n.semantics.role, kind))
            }
            ew.a11y.widgets.push(GtkA11yWidget { node : n.id, widget : widget, bounds : n.bounds,
                role : n.semantics.role, key : n.key, focusable : focusable,
                focused : n.semantics.states.focused, disabled : n.semantics.states.disabled })
            ew.a11y.mirrored = ew.a11y.mirrored + 1u32
        }
        ew.a11y.active = ew.a11y.mirrored > 0u32
        ew.a11y_focus_sync = false
        gtk_extra_a11y_apply_focus(hp, ew)
        var dbg = environment::get("CHEMICAL_UI_A11Y_LOG")
        if(dbg.is_some()) {
            switch(dbg) {
                Some(v) => {
                    if(v.size() > 0u) {
                        printf("A11Y_MIRROR window=%u mirrored=%u total=%u clipped=%u roles=%u cap=%u truncated=%d overflow=%u active=%d\n",
                            ew.id.index(), ew.a11y.mirrored, ew.a11y.tree.nodes.size() as u32,
                            ew.a11y.skipped_clipped, ew.a11y.skipped_role,
                            A11Y_NODE_CAP, ew.a11y.truncated as int, ew.a11y.overflow,
                            ew.a11y.active as int)
                        var _flush = fflush(null)
                    }
                }
                None() => { }
            }
        }
    }
}

// P5.3: capture input from the real host event path. Recording is a no-op
// unless a capture is active; it never changes dispatch or app state.
@retained
func gtk_debug_record_ui(hp : *mut GtkHost, ev : &UiEvent) {
    unsafe {
        if(hp == null || hp.debug == null) { return }
        var kind : u32 = 0u32
        switch(ev.kind) {
            EventKind.Press => { kind = ui_debug::IN_PRESS }
            EventKind.Release => { kind = ui_debug::IN_RELEASE }
            EventKind.PointerMove => { kind = ui_debug::IN_MOVE }
            EventKind.KeyDown => { kind = ui_debug::IN_KEY_DOWN }
            EventKind.KeyUp => { kind = ui_debug::IN_KEY_UP }
            EventKind.TextInput => { kind = ui_debug::IN_TEXT }
            EventKind.Command => { kind = ui_debug::IN_COMMAND }
            default => { return }
        }
        var command : u32 = 0u32
        if(ev.kind == EventKind.Command) {
            switch(ev.payload) {
                Command(cp) => { command = cp.id.raw() }
                default => { }
            }
        }
        hp.debug.record_event(kind, ev.local_x, ev.local_y, ev.pointer_button,
            ev.key_code as i32, ev.text_value, command, ev.window.index(),
            string_view(""), 0u32, 0u32, hp.state.frame.frame)
    }
}

// P5.1: the UI thread owns the only snapshot publication point. The debug
// server thread reads the published copy; it never touches the live tree.
@retained
public unsafe func gtk_debug_start(host : *mut GtkHost, port : u16) {
    unsafe {
        var hp = host
        if(hp == null || port == 0u) { return }
        var started = ui_debug::start(port, gtk_host_info(hp), &mut hp.debug)
        switch(started) {
            Ok(value) => {
                // P5.7: a 10 ms debug poll bounds state snapshot/restore latency
                // well under the 50 ms restore budget while debug is enabled.
                hp.debug_timer_id = window::raw::g_timeout_add(10u32, gtk_debug_tick as *mut void, hp as *mut void)
            }
            Err(e) => {
                var _ = printf("ui_debug error: failed to start local debug server\n")
            }
        }
    }
}

@retained
public unsafe func gtk_debug_publish(host : *mut GtkHost) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        if(hp.debug == null) { return }
        var info = gtk_host_info(hp)
        var snap = ui_debug::snapshot_from_tree(&hp.a11y.tree, hp.state.viewport.size,
            hp.state.frame.frame, hp.frames, hp.scale, info, hp.state.stats, hp.options.title)
        snap.now_ms = hp.state.frame.now_ms
        snap.surface_w = hp.width
        snap.surface_h = hp.height
        snap.fps = 0.0
        snap.theme = hp.ctx.theme_mode()
        snap.density = hp.ctx.density()
        snap.text_scale = hp.ctx.text_scale()
        snap.reduced_motion = hp.options.reduced_motion
        snap.app_implemented = hp.options.state_hook.is_available()
        snap.edit_active = hp.ctx.edit_active()
        if(snap.edit_active) {
            var ek = hp.ctx.edit_key()
            switch(ek) {
                Some(k) => {
                    snap.edit_key_hash = k.hash()
                    snap.edit_key_tag = k.tag()
                    snap.edit_key_id = k.id()
                }
                None() => { }
            }
        }
        var wcount = hp.ctx.window_entry_count()
        var wi : u32 = 0u32
        while(wi < wcount) {
            if(!hp.ctx.window_entry_closed(wi)) {
                var wid = hp.ctx.window_entry_id(wi)
                var title = string()
                title.append_view(&hp.ctx.window_entry_title(wi))
                var is_primary = wid.equals_window(hp.primary)
                var wsz = hp.ctx.window_entry_size(wi)
                if(is_primary) { wsz = hp.state.viewport.size }
                var mapped = true
                var dw : u32 = hp.width
                var dh : u32 = hp.height
                if(is_primary) {
                    mapped = hp.area == null || gtk_widget_get_mapped(hp.area) != 0
                } else {
                    var ew = host_extra_for(hp, wid)
                    if(ew != null && ew.area != null) {
                        mapped = gtk_widget_get_mapped(ew.area) != 0
                        var aw = gtk_widget_get_allocated_width(ew.area)
                        var ah = gtk_widget_get_allocated_height(ew.area)
                        if(aw > 0 && ah > 0) { dw = aw as u32; dh = ah as u32 }
                        else { dw = (wsz.width * hp.scale) as u32; dh = (wsz.height * hp.scale) as u32 }
                    } else {
                        mapped = false
                        dw = (wsz.width * hp.scale) as u32
                        dh = (wsz.height * hp.scale) as u32
                    }
                }
                snap.windows.push(ui_debug::DebugWindow {
                    index : wid.index(), generation : wid.generation(),
                    title : title,
                    size : wsz,
                    focused : hp.ctx.window_entry_focused(wi),
                    primary : is_primary,
                    mapped : mapped,
                    scale : hp.scale,
                    device_w : dw,
                    device_h : dh,
                    nodes : vector<ui_debug::DebugNode>(),
                    viewport : wsz,
                    layout : vector<ui_debug::DebugLayoutRect>()
                })
            }
            wi = wi + 1u32
        }
        // P3.6c: publish each extra toplevel's own semantics/layout snapshot.
        var wsi : size_t = 0u
        while(wsi < snap.windows.size()) {
            var dwp = snap.windows.get_ptr(wsi)
            if(!dwp.primary) {
                var ew = host_extra_for(hp, WindowId.make(dwp.index, dwp.generation))
                if(ew != null && ew.state_ready) {
                    var es = ui_debug::snapshot_from_tree(&ew.a11y.tree, ew.state.viewport.size,
                        ew.state.frame.frame, ew.frames, hp.scale, gtk_host_info(hp), ew.state.stats, hp.options.title)
                    dwp.nodes = es.nodes
                    dwp.viewport = ew.state.viewport.size
                    var eli : u32 = 0u32
                    var elc = ui_internal::layout_node_count(&ew.state.layout)
                    while(eli < elc) {
                        var elr = ui_internal::layout_rect_at(&ew.state.layout, eli)
                        if(elr.is_some()) {
                            var err = Rect.zero()
                            switch(elr) { Some(v) => { err = v } None() => { } }
                            var ebl = ui_internal::layout_baseline_at(&ew.state.layout, eli)
                            var ehas = ebl.is_some()
                            var ebv : float = 0.0f
                            if(ehas) { switch(ebl) { Some(v) => { ebv = v } None() => { } } }
                            dwp.layout.push(ui_debug::DebugLayoutRect { rect : err, baseline : ebv, has_baseline : ehas })
                        }
                        eli = eli + 1u32
                    }
                }
            }
            wsi = wsi + 1u
        }
        var frame_us = hp.state.stats.build_us + hp.state.stats.layout_us + hp.state.stats.paint_us + hp.state.stats.present_us
        if(frame_us > 0.0) { snap.fps = 1000000.0 / frame_us }
        var di : size_t = 0u
        while(di < hp.present_damage.size()) {
            snap.damage.push(unsafe(hp.present_damage.get_ptr(di)[0]))
            di = di + 1u
        }
        var li : u32 = 0u32
        var lcount = ui_internal::layout_node_count(&hp.state.layout)
        while(li < lcount) {
            var lr = ui_internal::layout_rect_at(&hp.state.layout, li)
            if(lr.is_some()) {
                var rr = Rect.zero()
                switch(lr) {
                    Some(v) => { rr = v }
                    None() => { }
                }
                var bl = ui_internal::layout_baseline_at(&hp.state.layout, li)
                var has_bl = bl.is_some()
                var bv : float = 0.0f
                if(has_bl) {
                    switch(bl) {
                        Some(v) => { bv = v }
                        None() => { }
                    }
                }
                snap.layout.push(ui_debug::DebugLayoutRect { rect : rr, baseline : bv, has_baseline : has_bl })
            }
            li = li + 1u32
        }
        hp.debug.publish(snap)
        gtk_debug_service_capture(hp)
        gtk_debug_service_grabs(hp)
        gtk_debug_latch(hp)
    }
}

// P5.6: publish a real host error once per error episode. Errors are already
// surfaced by host_error_view; this only mirrors that exact UiError into the
// bounded log/event rings (no synthetic errors).
@retained
func gtk_debug_note_errors(hp : *mut GtkHost) {
    unsafe {
        if(hp == null || hp.debug == null) { return }
        if(hp.state.last_error.is_some()) {
            if(!hp.debug_error_logged) {
                switch(hp.state.last_error) {
                    Some(e) => {
                        hp.debug.note_error(ui_debug::error_code_name(e.code()),
                            e.detail().message.to_view(), hp.state.frame.frame, 0u32, 0u32)
                    }
                    None() => { }
                }
                hp.debug_error_logged = true
            }
        } else {
            hp.debug_error_logged = false
        }
    }
}

@retained
public unsafe func gtk_debug_stop(host : *mut GtkHost) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        if(hp.debug_timer_id != 0u32) {
            var _rm = g_source_remove(hp.debug_timer_id)
            hp.debug_timer_id = 0u32
        }
        if(hp.debug == null) { return }
        hp.debug.note_debug(string_view("debug.stopped"), string_view("debug server stopping"), hp.frames as u64)
        hp.debug.stop()
        delete hp.debug
        hp.debug = null
    }
}

// P5.2: publish the host settle state for wait.idle/frame.step. Called on the
// UI thread after dispatch and after each present.
@retained
func gtk_debug_latch(hp : *mut GtkHost) {
    unsafe {
        if(hp == null || hp.debug == null) { return }
        var stats = hp.state.display.anim.stats()
        hp.debug.latch_host(hp.state.frame.frame, hp.frames, hp.state.frame.now_ms,
            hp.clock_paused, hp.clock_rate, hp.pending.size() as u32,
            hp.state.display.anim.active(), stats.entries, hp.state.dirty)
    }
}

// P5.5: apply a protocol-side inspector change on the UI thread. The revision
// is bumped by inspector.set and by F12/shortcuts; copying the small state here
// is the only allocation and only happens on a real change.
@retained
func gtk_inspector_refresh(hp : *mut GtkHost) : bool {
    unsafe {
        if(hp == null || hp.debug == null) { return false }
        var rev = hp.debug.inspector_revision()
        if(rev == hp.inspector_revision) { return false }
        hp.inspector = hp.debug.inspector_state()
        hp.inspector_revision = rev
        hp.state.dirty = true
        hp.force_full_present = true
        return true
    }
}

// P5.5 raw-key interception. F12 toggles the inspector and Escape closes it
// only while the inspector is enabled, so normal keys/app shortcuts are
// untouched when it is off. Returning true consumes the key before IME/app
// dispatch (the same contract P3.5 uses).
@retained
func gtk_inspector_raw_key(hp : *mut GtkHost, kind : int, raw : *mut void) : bool {
    unsafe {
        if(hp == null || hp.debug == null || raw == null) { return false }
        if(kind != window::EVENT_KEY_DOWN) { return false }
        var ev = raw as *mut window::GdkEventKey
        if(ev == null) { return false }
        var keyval = ev.keyval as int
        if(keyval == 0xFFC9) { // GDK_KEY_F12
            var _on = hp.debug.toggle_inspector()
            var _r = gtk_inspector_refresh(hp)
            host_queue_draw(hp)
            return true
        }
        if(keyval == 0xFF1B) { // GDK_KEY_Escape
            if(hp.inspector.enabled) {
                var _closed = hp.debug.close_inspector()
                var _r = gtk_inspector_refresh(hp)
                host_queue_draw(hp)
                return true
            }
        }
        return false
    }
}

func gtk_debug_no_mods() : Modifiers {
    return Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false }
}

// Resolve a queued target against the live semantics tree (never a stale
// server snapshot). test_id is rebuild-safe; the generation check is the fast
// path; explicit logical coordinates are the final fallback.
@retained
func gtk_debug_sem_point(hp : *mut GtkHost, cmd : &ui_debug::DebugInputCmd,
                         out_x : &mut float, out_y : &mut float) : bool {
    unsafe {
        var count = ui_internal::semantics_count(&hp.a11y.tree)
        if(cmd.test_id.size() > 0u) {
            var tv = cmd.test_id.to_view()
            var i : u32 = 0u32
            while(i < count) {
                var n = ui_internal::semantics_node_at(&hp.a11y.tree, i)
                if(n.test_id.equals(&tv)) {
                    *out_x = n.bounds.x + n.bounds.w * 0.5f
                    *out_y = n.bounds.y + n.bounds.h * 0.5f
                    return true
                }
                i = i + 1u32
            }
        }
        if(cmd.node_generation != 0u32 && cmd.node_index < count) {
            var n = ui_internal::semantics_node_at(&hp.a11y.tree, cmd.node_index)
            if(n.id.index() == cmd.node_index && n.id.generation() == cmd.node_generation) {
                *out_x = n.bounds.x + n.bounds.w * 0.5f
                *out_y = n.bounds.y + n.bounds.h * 0.5f
                return true
            }
        }
        if(cmd.has_coords) { *out_x = cmd.x; *out_y = cmd.y; return true }
        return false
    }
}

@retained
func gtk_debug_scale_point(hp : *mut GtkHost, lx : float, ly : float,
                           out_x : &mut float, out_y : &mut float) {
    unsafe {
        var s = hp.scale
        if(s <= 0.0f) { s = 1.0f }
        var x = lx * s
        var y = ly * s
        var maxx = hp.width as float - 1.0f
        var maxy = hp.height as float - 1.0f
        if(maxx < 0.0f) { maxx = 0.0f }
        if(maxy < 0.0f) { maxy = 0.0f }
        if(x < 0.0f) { x = 0.0f }
        if(y < 0.0f) { y = 0.0f }
        if(x > maxx) { x = maxx }
        if(y > maxy) { y = maxy }
        *out_x = x
        *out_y = y
    }
}
@retained
func gtk_debug_logical_point(hp : *mut GtkHost, lx : float, ly : float,
                             out_x : &mut float, out_y : &mut float) {
    unsafe {
        var s = hp.scale
        if(s <= 0.0f || s != s) { s = 1.0f }
        var x = lx
        var y = ly
        var maxx = (hp.width as float - 1.0f) / s
        var maxy = (hp.height as float - 1.0f) / s
        if(maxx < 0.0f) { maxx = 0.0f }
        if(maxy < 0.0f) { maxy = 0.0f }
        if(x < 0.0f) { x = 0.0f }
        if(y < 0.0f) { y = 0.0f }
        if(x > maxx) { x = maxx }
        if(y > maxy) { y = maxy }
        *out_x = x
        *out_y = y
    }
}

// P5.5: real pointer pick shared by the native GTK event path and debug
// input. Coordinates are device pixels (the same space GTK and damage use).
// Returns true when the inspector consumed the press.
@retained
func gtk_inspector_pick_device(hp : *mut GtkHost, dx : float, dy : float) : bool {
    unsafe {
        if(hp == null || hp.debug == null) { return false }
        if(!hp.inspector.enabled || !hp.inspector.pick) { return false }
        if(hp.debug.inspector_point_in_panel(dx, dy, hp.width, hp.height, hp.scale)) { return true }
        var lx = dx / hp.scale
        var ly = dy / hp.scale
        var _picked = hp.debug.pick_inspector_at(&hp.a11y.tree, lx, ly)
        var _r = gtk_inspector_refresh(hp)
        hp.state.dirty = true
        host_queue_draw(hp)
    }
    return true
}

@retained
func gtk_debug_send_pointer(hp : *mut GtkHost, kind : EventKind, x : float, y : float,
                            button : u8, press_count : u8, ts : double,
                            scroll_dx : float, scroll_dy : float, target : WindowId) : u32 {
    unsafe {
        var e = headless_event_base(kind, x, y, gtk_debug_no_mods())
        e.window = target
        e.timestamp_ms = ts
        e.pointer_button = button
        e.scroll_dx = scroll_dx
        e.scroll_dy = scroll_dy
        if(kind == EventKind.Scroll) {
            e.payload = Payload.Scroll(ScrollPayload { dx : scroll_dx, dy : scroll_dy, phase : 1u8 })
        } else {
            e.payload = Payload.Pointer(PointerPayload {
                button : button, press_count : press_count, pointer_kind : 1u8,
                pressure : 1.0f, tilt_x : 0.0f, tilt_y : 0.0f
            })
        }
        gtk_debug_record_ui(hp, &e)
        var st = host_window_state(hp, target)
        if(st == null) { st = &raw mut hp.state }
        host_bind_ctx_window(hp, st, target)
        var r = hp.dispatch_fn(hp.app, st, &raw mut hp.ctx, &raw mut e)
        host_store_ctx_window(hp, st, target)
        if(r is Result.Err) { return ui_debug::IR_INVALID }
        return ui_debug::IR_APPLIED
    }
}

@retained
func gtk_debug_send_text(hp : *mut GtkHost, text : string_view, mods : Modifiers,
                         target : WindowId) : u32 {
    unsafe {
        if(text.size() == 0u) { return ui_debug::IR_APPLIED }
        var e = headless_event_base(EventKind.TextInput, 0.0f, 0.0f, mods)
        e.window = target
        e.text_value = text
        e.payload = Payload.Text(TextPayload { text : text })
        gtk_debug_record_ui(hp, &e)
        var st = host_window_state(hp, target)
        if(st == null) { st = &raw mut hp.state }
        host_bind_ctx_window(hp, st, target)
        var r = hp.dispatch_fn(hp.app, st, &raw mut hp.ctx, &raw mut e)
        host_store_ctx_window(hp, st, target)
        if(r is Result.Err) { return ui_debug::IR_INVALID }
        return ui_debug::IR_APPLIED
    }
}

@retained
func gtk_debug_focus_click(hp : *mut GtkHost, x : float, y : float, button : u8,
                           target : WindowId) : u32 {
    unsafe {
        var ts = hp.state.last_click_ms + 500.0
        if(ts < hp.state.frame.now_ms) { ts = hp.state.frame.now_ms }
        var r = gtk_debug_send_pointer(hp, EventKind.Press, x, y, button, 1u8, ts, 0.0f, 0.0f, target)
        if(r != ui_debug::IR_APPLIED) { return r }
        return gtk_debug_send_pointer(hp, EventKind.Release, x, y, button, 1u8, ts, 0.0f, 0.0f, target)
    }
}

@retained
func gtk_debug_apply_ime(hp : *mut GtkHost, cmd : &ui_debug::DebugInputCmd,
                         target : WindowId) : u32 {
    unsafe {
        var ew : *mut GtkExtraWindow = null
        var st = &raw mut hp.state
        if(!target.equals_window(hp.primary)) {
            ew = host_extra_for(hp, target)
            if(ew == null) { return ui_debug::IR_NOT_FOUND }
            if(!ew.state_ready) { return ui_debug::IR_UNSUPPORTED }
            st = &raw mut ew.state
        }
        host_bind_ctx_window(hp, st, target)
        var changed = false
        if(cmd.kind == ui_debug::IC_IME_PREEDIT) {
            if(!hp.ctx.ime_is_active()) { return ui_debug::IR_UNSUPPORTED }
            var r = hp.ctx.ime_preedit_text(cmd.text.to_view(), cmd.caret)
            if(r is Result.Err) { return ui_debug::IR_INVALID }
            changed = true
        } else if(cmd.kind == ui_debug::IC_IME_COMMIT) {
            if(!hp.ctx.ime_is_active()) { return ui_debug::IR_UNSUPPORTED }
            var r = hp.ctx.ime_commit_text(cmd.text.to_view())
            if(r is Result.Err) { return ui_debug::IR_INVALID }
            changed = true
        } else if(cmd.kind == ui_debug::IC_IME_CANCEL) {
            if(!hp.ctx.ime_is_active()) { return ui_debug::IR_UNSUPPORTED }
            var r = hp.ctx.ime_cancel_text()
            if(r is Result.Err) { return ui_debug::IR_INVALID }
            changed = true
        } else if(cmd.kind == ui_debug::IC_IME_FOCUS) {
            if(ew != null) {
                if(!ew.ime_bridge.is_available()) { return ui_debug::IR_UNSUPPORTED }
                ew.ime_bridge.focus_in()
            } else {
                if(!hp.ime_bridge.is_available()) { return ui_debug::IR_UNSUPPORTED }
                hp.ime_bridge.focus_in()
            }
            changed = true
        } else if(cmd.kind == ui_debug::IC_IME_BLUR) {
            if(ew != null) {
                if(!ew.ime_bridge.is_available()) { return ui_debug::IR_UNSUPPORTED }
                ew.ime_bridge.focus_out()
            } else {
                if(!hp.ime_bridge.is_available()) { return ui_debug::IR_UNSUPPORTED }
                hp.ime_bridge.focus_out()
            }
            changed = true
        } else {
            return ui_debug::IR_INVALID
        }
        if(st != &raw mut hp.state) { host_store_ctx_window(hp, st, target) }
        if(changed) {
            // IME edits happen outside the normal event path; notify the app
            // once with a neutral Frame event for this window.
            var ne = headless_event_base(EventKind.Frame, 0.0f, 0.0f, gtk_debug_no_mods())
            ne.window = target
            hp.pending.push(ne)
            st.dirty = true
            if(ew != null && ew.area != null) { gtk_widget_queue_draw(ew.area) }
            else { host_queue_draw(hp) }
        }
        return ui_debug::IR_APPLIED
    }
}

@retained
func window_is_live(hp : *mut GtkHost, id : WindowId) : bool {
    unsafe {
        if(hp == null) { return false }
        if(id.equals_window(hp.primary)) { return true }
        return host_extra_for(hp, id) != null
    }
}

func gtk_debug_apply_input(hp : *mut GtkHost, cmd : &ui_debug::DebugInputCmd) : u32 {
    unsafe {
        var target = hp.primary
        if(cmd.window_set) {
            if(!window_is_live(hp, cmd.window)) { return ui_debug::IR_NOT_FOUND }
            target = cmd.window
        }
        if(cmd.kind == ui_debug::IC_IME_PREEDIT || cmd.kind == ui_debug::IC_IME_COMMIT ||
           cmd.kind == ui_debug::IC_IME_CANCEL || cmd.kind == ui_debug::IC_IME_FOCUS ||
           cmd.kind == ui_debug::IC_IME_BLUR) {
            return gtk_debug_apply_ime(hp, cmd, target)
        }
        var has_target = cmd.has_coords || cmd.node_index != 0u32 || cmd.test_id.size() > 0u
        var lx : float = 0.0f
        var ly : float = 0.0f
        var has_point = false
        if(cmd.kind == ui_debug::IC_TEXT || cmd.kind == ui_debug::IC_KEY) {
            if(has_target) { has_point = gtk_debug_sem_point(hp, cmd, &mut lx, &mut ly) }
        } else {
            has_point = gtk_debug_sem_point(hp, cmd, &mut lx, &mut ly)
            if(!has_point) { return ui_debug::IR_NOT_FOUND }
        }
        if(has_target && !has_point) { return ui_debug::IR_NOT_FOUND }
        // Inspector pick works in device pixels; dispatch works in logical
        // points (UiEvent.local_x/local_y), and headless_dispatch_event converts
        // the hit point to device space using the host scale.
        var dx : float = 0.0f
        var dy : float = 0.0f
        if(has_point) { gtk_debug_scale_point(hp, lx, ly, &mut dx, &mut dy) }
        var x : float = 0.0f
        var y : float = 0.0f
        if(has_point) { gtk_debug_logical_point(hp, lx, ly, &mut x, &mut y) }

        // P5.5: a pick-mode click selects the live semantics node and is
        // consumed (the app sees no click). Release is consumed so no half
        // gesture reaches the normal path.
        if(cmd.kind == ui_debug::IC_CLICK || cmd.kind == ui_debug::IC_PRESS || cmd.kind == ui_debug::IC_DOUBLE_CLICK) {
            if(gtk_inspector_pick_device(hp, dx, dy)) { return ui_debug::IR_APPLIED }
        }
        if(cmd.kind == ui_debug::IC_RELEASE && hp.inspector.enabled && hp.inspector.pick) {
            return ui_debug::IR_APPLIED
        }

        if(cmd.kind == ui_debug::IC_CLICK) {
            var r = gtk_debug_focus_click(hp, x, y, cmd.button, target)
            if(r != ui_debug::IR_APPLIED) { return r }
        } else if(cmd.kind == ui_debug::IC_DOUBLE_CLICK) {
            var ts = hp.state.last_click_ms + 500.0
            if(ts < hp.state.frame.now_ms) { ts = hp.state.frame.now_ms }
            var r = gtk_debug_send_pointer(hp, EventKind.Press, x, y, cmd.button, 1u8, ts, 0.0f, 0.0f, target)
            if(r != ui_debug::IR_APPLIED) { return r }
            r = gtk_debug_send_pointer(hp, EventKind.Release, x, y, cmd.button, 1u8, ts, 0.0f, 0.0f, target)
            if(r != ui_debug::IR_APPLIED) { return r }
            r = gtk_debug_send_pointer(hp, EventKind.Press, x, y, cmd.button, 2u8, ts + 120.0, 0.0f, 0.0f, target)
            if(r != ui_debug::IR_APPLIED) { return r }
            r = gtk_debug_send_pointer(hp, EventKind.Release, x, y, cmd.button, 2u8, ts + 120.0, 0.0f, 0.0f, target)
            if(r != ui_debug::IR_APPLIED) { return r }
        } else if(cmd.kind == ui_debug::IC_MOVE) {
            var r = gtk_debug_send_pointer(hp, EventKind.PointerMove, x, y, cmd.button, 1u8,
                hp.state.frame.now_ms, 0.0f, 0.0f, target)
            if(r != ui_debug::IR_APPLIED) { return r }
        } else if(cmd.kind == ui_debug::IC_PRESS) {
            var ts = hp.state.last_click_ms + 500.0
            if(ts < hp.state.frame.now_ms) { ts = hp.state.frame.now_ms }
            var r = gtk_debug_send_pointer(hp, EventKind.Press, x, y, cmd.button, 1u8,
                ts, 0.0f, 0.0f, target)
            if(r != ui_debug::IR_APPLIED) { return r }
        } else if(cmd.kind == ui_debug::IC_RELEASE) {
            var ts = hp.state.last_click_ms + 500.0
            if(ts < hp.state.frame.now_ms) { ts = hp.state.frame.now_ms }
            var r = gtk_debug_send_pointer(hp, EventKind.Release, x, y, cmd.button, 1u8,
                ts, 0.0f, 0.0f, target)
            if(r != ui_debug::IR_APPLIED) { return r }
        } else if(cmd.kind == ui_debug::IC_DRAG) {
            var ex : float = 0.0f
            var ey : float = 0.0f
            gtk_debug_logical_point(hp, cmd.ex, cmd.ey, &mut ex, &mut ey)
            var ts = hp.state.last_click_ms + 500.0
            if(ts < hp.state.frame.now_ms) { ts = hp.state.frame.now_ms }
            var r = gtk_debug_send_pointer(hp, EventKind.Press, x, y, cmd.button, 1u8,
                ts, 0.0f, 0.0f, target)
            if(r != ui_debug::IR_APPLIED) { return r }
            var i : u32 = 1u32
            while(i <= 4u32) {
                var t = (i as float) / 4.0f
                var mx = x + (ex - x) * t
                var my = y + (ey - y) * t
                r = gtk_debug_send_pointer(hp, EventKind.PointerMove, mx, my, cmd.button, 1u8,
                    ts, 0.0f, 0.0f, target)
                if(r != ui_debug::IR_APPLIED) { return r }
                i = i + 1u32
            }
            r = gtk_debug_send_pointer(hp, EventKind.Release, ex, ey, cmd.button, 1u8,
                ts, 0.0f, 0.0f, target)
            if(r != ui_debug::IR_APPLIED) { return r }
        } else if(cmd.kind == ui_debug::IC_SCROLL) {
            var r = gtk_debug_send_pointer(hp, EventKind.Scroll, x, y, cmd.button, 1u8,
                hp.state.frame.now_ms, cmd.scroll_dx, cmd.scroll_dy, target)
            if(r != ui_debug::IR_APPLIED) { return r }
        } else if(cmd.kind == ui_debug::IC_KEY) {
            // P5.5 F12/Escape use the same real inspector state transitions as
            // the raw GDK key filter; this makes the shortcut testable through
            // input.key without a fake GTK event. Other keys fall through.
            if(cmd.action != ui_debug::IK_UP && cmd.key_code == KeyCode.F12 as i32) {
                var _on = hp.debug.toggle_inspector()
                var _r = gtk_inspector_refresh(hp)
                hp.state.dirty = true
                host_queue_draw(hp)
                return ui_debug::IR_APPLIED
            }
            if(cmd.action != ui_debug::IK_UP && cmd.key_code == KeyCode.Escape as i32 && hp.inspector.enabled) {
                var _closed = hp.debug.close_inspector()
                var _r = gtk_inspector_refresh(hp)
                hp.state.dirty = true
                host_queue_draw(hp)
                return ui_debug::IR_APPLIED
            }
            if(has_target) {
                var r0 = gtk_debug_focus_click(hp, x, y, cmd.button, target)
                if(r0 != ui_debug::IR_APPLIED) { return r0 }
            }
            var mods = Modifiers {
                shift : (cmd.key_mods & ui_debug::IK_SHIFT) != 0u32,
                ctrl : (cmd.key_mods & ui_debug::IK_CTRL) != 0u32,
                alt : (cmd.key_mods & ui_debug::IK_ALT) != 0u32,
                meta : (cmd.key_mods & ui_debug::IK_META) != 0u32,
                caps : false
            }
            var text_opt = Option.None<string_view>()
            if(cmd.text.size() > 0u) { text_opt = Option.Some<string_view>(cmd.text.to_view()) }
            if(cmd.action != ui_debug::IK_UP) {
                var e = headless_event_base(EventKind.KeyDown, 0.0f, 0.0f, mods)
                e.window = target
                e.key_code = cmd.key_code as KeyCode
                e.key_repeat = false
                e.payload = Payload.Key(KeyPayload { code : cmd.key_code as KeyCode, repeat : false, text : text_opt })
                gtk_debug_record_ui(hp, &e)
                var st = host_window_state(hp, target)
                if(st == null) { st = &raw mut hp.state }
                host_bind_ctx_window(hp, st, target)
                var r = hp.dispatch_fn(hp.app, st, &raw mut hp.ctx, &raw mut e)
                host_store_ctx_window(hp, st, target)
                if(r is Result.Err) { return ui_debug::IR_INVALID }
                if(cmd.text.size() > 0u) {
                    var tr = gtk_debug_send_text(hp, cmd.text.to_view(), mods, target)
                    if(tr != ui_debug::IR_APPLIED) { return tr }
                }
            }
            if(cmd.action != ui_debug::IK_DOWN) {
                var u = headless_event_base(EventKind.KeyUp, 0.0f, 0.0f, mods)
                u.window = target
                u.key_code = cmd.key_code as KeyCode
                u.key_repeat = false
                u.payload = Payload.Key(KeyPayload { code : cmd.key_code as KeyCode, repeat : false, text : Option.None<string_view>() })
                gtk_debug_record_ui(hp, &u)
                var st2 = host_window_state(hp, target)
                if(st2 == null) { st2 = &raw mut hp.state }
                host_bind_ctx_window(hp, st2, target)
                var r2 = hp.dispatch_fn(hp.app, st2, &raw mut hp.ctx, &raw mut u)
                host_store_ctx_window(hp, st2, target)
                if(r2 is Result.Err) { return ui_debug::IR_INVALID }
            }
        } else if(cmd.kind == ui_debug::IC_TEXT) {
            if(has_target) {
                var r0 = gtk_debug_focus_click(hp, x, y, cmd.button, target)
                if(r0 != ui_debug::IR_APPLIED) { return r0 }
            }
            if(cmd.text.size() > 0u) {
                var r = gtk_debug_send_text(hp, cmd.text.to_view(), gtk_debug_no_mods(), target)
                if(r != ui_debug::IR_APPLIED) { return r }
            }
        } else {
            return ui_debug::IR_INVALID
        }
        // P6.6b: debug input dispatches directly (not through the pending
        // queue), so publish the UiCtx state the app just changed. Without
        // this, a runtime Ctrl+=/theme shortcut was overwritten by the next
        // frame's `ui_ctx_update` from the stale frame metadata.
        hp.state.theme = ui_ctx_theme(&hp.ctx)
        hp.state.frame.text_scale = hp.ctx.text_scale()
        var reported = ui_ctx_reported(&mut hp.ctx)
        if(reported.is_some()) { hp.state.last_error = reported }
        if(ui_ctx_quit(&hp.ctx)) { hp.quit_requested = true }
        hp.state.dirty = true
        host_queue_draw(hp)
        var ei : size_t = 0u
        while(ei < hp.extras.size()) {
            var ew = hp.extras.get_ptr(ei)[0]
            if(ew != null && ew.state.dirty && ew.area != null) { gtk_widget_queue_draw(ew.area) }
            ei = ei + 1u
        }
        return ui_debug::IR_APPLIED
    }
}

@retained
func gtk_debug_apply_clock(hp : *mut GtkHost, cmd : &ui_debug::DebugClockCmd) {
    unsafe {
        if(cmd.kind == ui_debug::CLK_PAUSE) {
            hp.clock_paused = true
        } else if(cmd.kind == ui_debug::CLK_RESUME) {
            hp.clock_paused = false
            hp.state.dirty = true
        } else if(cmd.kind == ui_debug::CLK_STEP) {
            hp.clock_ms = hp.clock_ms + cmd.value
            hp.state.dirty = true
        } else if(cmd.kind == ui_debug::CLK_SET) {
            hp.clock_ms = cmd.value
            hp.state.dirty = true
        }
        if(cmd.rate > 0.0) { hp.clock_rate = cmd.rate }
        hp.debug.clock_applied(cmd.seq)
        host_queue_draw(hp)
    }
}

@retained
func gtk_debug_apply_ui_cmd(hp : *mut GtkHost, cmd : &ui_debug::DebugUiCmd) {
    unsafe {
        if(cmd.kind == ui_debug::UC_THEME) {
            var mode = ThemeMode.Light
            var tv = cmd.text.to_view()
            if(tv.equals(&string_view("dark"))) { mode = ThemeMode.Dark }
            else if(tv.equals(&string_view("high_contrast"))) { mode = ThemeMode.HighContrast }
            else if(tv.equals(&string_view("system"))) { mode = ThemeMode.System }
            hp.ctx.set_theme_mode(mode)
            hp.options.theme = mode
            hp.state.options.theme = mode
            hp.state.frame.theme = mode
            hp.state.theme = ui_ctx_theme(&mut hp.ctx)
            hp.force_full_present = true
        } else if(cmd.kind == ui_debug::UC_DENSITY) {
            var d = Density.Comfortable
            if(cmd.text.to_view().equals(&string_view("compact"))) { d = Density.Compact }
            hp.ctx.set_density(d)
            hp.state.theme = ui_ctx_theme(&mut hp.ctx)
            hp.force_full_present = true
        } else if(cmd.kind == ui_debug::UC_SCALE) {
            var s = cmd.value as float
            hp.ctx.set_text_scale(s)
            hp.options.font_size_scale = s
            hp.state.options.font_size_scale = s
            hp.state.frame.text_scale = s
            hp.state.theme = ui_ctx_theme(&mut hp.ctx)
            hp.force_full_present = true
        }
        hp.state.dirty = true
        hp.debug.ui_cmd_done(cmd.seq)
        host_queue_draw(hp)
    }
}

@retained
// P5.7: serve state snapshot/restore requests on the UI thread. The socket
// thread never reads or writes live state; it only validates against the
// immutable published snapshot and waits for this completion.
func gtk_debug_service_state(hp : *mut GtkHost) {
    unsafe {
        if(hp == null || hp.debug == null) { return }
        var ss = hp.debug.take_state_snapshot()
        switch(ss) {
            Some(seq) => {
                var app_impl = hp.options.state_hook.is_available()
                var app_json = string()
                if(app_impl) { app_json = hp.options.state_hook.snapshot() }
                var st = ui_state_capture(&hp.ctx, &hp.a11y.tree, hp.state.frame.frame,
                                          app_json.to_view(), app_impl)
                var json = ui_debug::make_state_json(&st)
                hp.debug.state_snapshot_finish(seq, json.to_view())
            }
            None() => { }
        }
        var rs = hp.debug.take_state_restore()
        switch(rs) {
            Some(seq) => {
                var raw = string()
                hp.debug.state_restore_take_json(&mut raw)
                var code = string()
                var message = string()
                var status = ui_debug::state_apply_raw(raw.to_view(), &raw mut hp.state,
                    &raw mut hp.ctx, &raw mut hp.options, &raw mut code, &raw mut message)
                if(status != ui_debug::STATE_ST_OK) {
                    hp.debug.state_restore_finish(seq, status, code.to_view(), message.to_view())
                    return
                }
                hp.state.dirty = true
                hp.windows_dirty = true
                hp.force_full_present = true
                host_queue_draw(hp)
                hp.debug.state_restore_finish(seq, ui_debug::STATE_ST_OK,
                    string_view(""), string_view(""))
            }
            None() => { }
        }
    }
}

func gtk_debug_tick(data : *mut void) : int {
    unsafe {
        var hp = data as *mut GtkHost
        if(hp == null) { return 0 }
        if(hp.debug == null) { hp.debug_timer_id = 0u32; return 0 }
        gtk_debug_service_state(hp)
        if(gtk_inspector_refresh(hp)) { host_queue_draw(hp) }
        if(hp.debug.highlight_needs_render()) {
            hp.state.dirty = true
            hp.force_full_present = true
            host_queue_draw(hp)
        }
        var quit = hp.debug.quit_requested()
        if(quit) {
            hp.debug_timer_id = 0u32
            window::raw::window_quit()
            return 0
        }
        var act = hp.debug.take_action()
        switch(act) {
            Some(index) => {
                hp.state.dirty = true
                var i : size_t = 0u
                while(i < hp.a11y.widgets.size()) {
                    var rec = hp.a11y.widgets.get_ptr(i)[0]
                    if(rec.node.index() == index) {
                        // P5.3: record the debug action as a real replayable
                        // input before it goes through the normal host path.
                        var tid = string_view("")
                        var ti : size_t = 0u
                        while(ti < hp.a11y.tree.nodes.size()) {
                            var sn = ui_internal::semantics_node_at(&hp.a11y.tree, ti as u32)
                            if(sn.id.index() == rec.node.index()) {
                                tid = sn.test_id
                                break
                            }
                            ti = ti + 1u
                        }
                        hp.debug.record_event(ui_debug::IN_ACTION, 0.0f, 0.0f, 0u8, 0,
                            string_view(""), 0u32, hp.primary.index(),
                            tid, rec.node.index(), rec.node.generation(),
                            hp.state.frame.frame)
                        gtk_host_activate_semantic(hp, rec.node)
                        hp.debug.action_done()
                        break
                    }
                    i = i + 1u
                }
                host_queue_draw(hp)
            }
            None() => { }
        }
        // P5.2: drain clock commands (bounded per tick).
        var cbudget : u32 = 32u32
        while(cbudget > 0u32) {
            var cc = hp.debug.take_clock()
            var clock_handled = false
            switch(cc) {
                Some(c) => { gtk_debug_apply_clock(hp, &c); clock_handled = true }
                None() => { }
            }
            if(!clock_handled) { break }
            cbudget = cbudget - 1u32
        }
        // P5.7: drain host-owned theme/density/scale commands (bounded).
        var ubudget : u32 = 8u32
        while(ubudget > 0u32) {
            var uc = hp.debug.take_ui_cmd()
            var ui_handled = false
            switch(uc) {
                Some(c) => { gtk_debug_apply_ui_cmd(hp, &c); ui_handled = true }
                None() => { }
            }
            if(!ui_handled) { break }
            ubudget = ubudget - 1u32
        }
        // P5.2: one requested render+present.
        var fs = hp.debug.take_frame_step()
        switch(fs) {
            Some(seq) => {
                hp.state.dirty = true
                hp.force_full_present = true
                host_queue_draw(hp)
            }
            None() => { }
        }
        // P5.2: bounded input drain. Each gesture is dispatched in FIFO order
        // through headless_dispatch_event on this UI thread.
        var budget : u32 = 32u32
        while(budget > 0u32) {
            var io = hp.debug.take_input()
            var input_handled = false
            switch(io) {
                Some(cmd) => {
                    var status = gtk_debug_apply_input(hp, &cmd)
                    hp.debug.input_done(cmd.seq, status, hp.state.frame.frame, cmd.node_index, cmd.node_generation)
                    input_handled = true
                }
                None() => { }
            }
            if(!input_handled) { break }
            budget = budget - 1u32
        }
        gtk_debug_service_window_cmd(hp)
        gtk_debug_latch(hp)
        // P5.3: satisfy a pending pixel grab even when the app is idle, using
        // the last published frame buffer. This does not render or run layout.
        gtk_debug_service_grabs(hp)
        return 1
    }
}

@retained
public unsafe func gtk_a11y_clear(host : *mut GtkHost) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        gtk_a11y_destroy_widgets(&mut hp.a11y)
        if(hp.a11y.fixed != null) { gtk_widget_destroy(hp.a11y.fixed) }
        hp.a11y.fixed = null
        hp.a11y.overlay = null
        hp.a11y.active = false
        hp.a11y.signature.clear()
    }
}

// ---------------------------------------------------------------------------
// P3.6a extra top-level windows.
//
// Each extra WindowId in UiCtx gets one heap-allocated record so GTK signal
// user data has a stable address. The native window is a real GTK toplevel and
// the drawing area presents the live primary frame buffer scaled to the extra
// window's allocation (shared app tree/content for v1). No window is created
// per frame: host_sync_windows only reacts to registry changes.
// ---------------------------------------------------------------------------
@direct_init
public struct GtkExtraWindow {
    var host : *mut void               // host boundary: *mut GtkHost
    var id : WindowId
    var widget : *mut GtkWidget        // host boundary: GtkWindow
    var area : *mut GtkWidget          // host boundary: GtkDrawingArea
    var title : string
    var spec_w : float
    var spec_h : float
    var closing : bool
    // P3.6c: each mapped extra owns its own real view tree / layout / display
    // list / damage / frame buffer. The UiCtx registry and app object stay
    // shared; only active_window tells the app which tree it is building.
    var state : HeadlessState
    var state_ready : bool
    var width : u32
    var height : u32
    var bgra : vector<u8>
    var damage : ui_internal::DamageState
    var present_damage : vector<Rect>
    var last_damage_bounds : Rect
    var last_damage_count : u32
    var damage_rect : Rect
    var present_full : bool
    var bgra_ready : bool
    var force_full : bool
    var frames : u32
    var renders : u32
    var presents : u32
    var partial_presents : u32
    var full_presents : u32
    var anim_scheduled : bool
    var anim_timer_id : u32
    var a11y : GtkA11y
    var a11y_focus_sync : bool
    var ime_bridge : GtkImeBridge
    var ime_seen_preedit_events : u32
    var ime_preedits : u32
    var ime_committed : u32
    var ime_filtered : u32
    // Per-window active edit model. The model currently bound to UiCtx belongs
    // to the focused window; switching saves it here and loads the target.
    var edit_slot : HostEditSlot
    // P3.9c: last cursor actually applied to the GDK area window.
    var cursor_applied : bool
    var cursor_kind : int
    var cursor_value : Cursor
}

// ---------------------------------------------------------------------------
// Host state. One local host per run; the GTK callback user data points at it
// for the lifetime of the main loop.
// ---------------------------------------------------------------------------
public struct GtkHost {
    var app : *mut void
    var start_fn : GtkStartFn
    var view_fn : GtkViewFn
    var update_fn : GtkUpdateFn
    var dispatch_fn : GtkDispatchFn
    var close_fn : GtkCloseFn
    var canvas_paint_fn : GtkCanvasPaintFn
    var win : *mut window::Window
    var area : *mut GtkWidget
    var handle : *mut GtkWidget
    var options : Options
    var plan : GtkTestPlan
    var first_path : string
    var click_path : string
    var resize_path : string
    var state : HeadlessState
    var ctx : UiCtx
    var width : u32
    var height : u32
    var scale : float
    var started : bool
    var quit_requested : bool
    var pending : vector<UiEvent>
    // Heap-owned UTF-8 chunks backing pending TextInput events. Each event's
    // string_view points into one of these objects, which stay at stable
    // addresses until the queue has been drained.
    var pending_text : vector<string>
    var frames : u32
    var first_present_us : f64
    var first_present_clock : i64
    var first_pss_kb : u64
    var start_clock : i64
    var click_seen : bool
    var resize_seen : bool
    var saved_first : bool
    var saved_click : bool
    var saved_resize : bool
    var anim_scheduled : bool
    var anim_timer_id : u32
    var debug_timer_id : u32
    var click_timer_id : u32
    var key_timer_id : u32
    var key2_timer_id : u32
    var resize_timer_id : u32
    var quit_timer_id : u32
    var backend : string
    var native_scale : float
    var monitors : u32
    var focused : bool
    var renders : u32
    var presents : u32
    var bgra : vector<u8>
    var damage_rect : Rect
    var damage : ui_internal::DamageState
    var present_damage : vector<Rect>
    var last_damage_count : u32
    var last_damage_bounds : Rect
    var pixels_converted : u64
    var pixels_painted : u64
    var partial_presents : u32
    var full_presents : u32
    var last_full_present : bool
    var last_scrolled : bool
    var self_draw : bool
    var force_full_present : bool
    var present_full : bool
    var bgra_ready : bool
    var repair_present : bool
    var ime_bridge : GtkImeBridge
    var a11y : GtkA11y
    // P6.6b: set while the host itself moves GTK focus so the mirror's focus-in
    // signal is not mistaken for an AT-SPI focus request.
    var a11y_focus_sync : bool
    var debug : *mut ui_debug::DebugServer
    var debug_error_logged : bool
    // P5.5 live inspector: cached protocol state (copied only on revision
    // change) and the last seen revision. F12/pointer pick update the server
    // and this cache; rendering reads the cached values without locking.
    var inspector : ui_debug::InspectorHostState
    var inspector_revision : u64
    // P3.5 diagnostics / test observability.
    var ime_seen_preedit : u32
    var ime_seen_preedit_events : u32
    var ime_filtered : u32
    var ime_committed : u32
    var ime_preedits : u32
    // P3.6a multi-window state. `primary` is UiCtx's initial WindowId.
    var primary : WindowId
    var extras : vector<*mut GtkExtraWindow>
    var multi_window : bool
    var extra_created : bool
    var in_extra_draw : bool
    var windows_dirty : bool
    var extra_presents : u32
    var extra_destroyed : u32
    var tearing_down : bool
    var sync_scheduled : bool
    var sync_timer_id : u32
    // P3.6c: the window whose edit model is currently bound to `ctx`.
    var ctx_edit_window : WindowId
    var primary_edit_slot : HostEditSlot
    // P5.2: deterministic virtual clock. The host time advances 16ms per
    // rendered frame unless paused; clock.*/animation.* control this real
    // timeline (there is no wall-clock claim).
    var clock_ms : double
    var clock_paused : bool
    var clock_rate : double
    // P3.9c: last cursor actually applied to the primary GDK area window.
    var cursor_applied : bool
    var cursor_kind : int
    var cursor_value : Cursor
}

@retained
public func gtk_window_scale(w : &window::Window) : float { return w.scale_factor() as float }
@retained
public func gtk_window_monitors(w : &window::Window) : u32 { return w.monitor_count() as u32 }
public func gtk_cursor_kind(c : Cursor) : int { return cursor_window_kind(c) }

@retained
public func backend_name() : string {
    var w=environment::get("WAYLAND_DISPLAY")
    if(w.is_some()){switch(w){Some(v)=>{if(v.size()>0u){return string("wayland")}}None()=>{}}}
    var d=environment::get("DISPLAY")
    if(d.is_some()){switch(d){Some(v)=>{if(v.size()>0u){return string("x11")}}None()=>{}}}
    return string("unknown")
}
func cursor_window_kind(c : Cursor) : int {
    switch(c) {
        Cursor.Arrow=>{return window::CURSOR_ARROW}
        Cursor.IBeam=>{return window::CURSOR_IBEAM}
        Cursor.Hand=>{return window::CURSOR_HAND}
        Cursor.Wait=>{return window::CURSOR_WAIT}
        Cursor.Crosshair=>{return window::CURSOR_CROSS}
        Cursor.Move=>{return window::CURSOR_MOVE}
        Cursor.ResizeNS=>{return window::CURSOR_RESIZE_NS}
        Cursor.ResizeEW=>{return window::CURSOR_RESIZE_EW}
        Cursor.ResizeNESW=>{return window::CURSOR_RESIZE_NESW}
        Cursor.ResizeNWSE=>{return window::CURSOR_RESIZE_NWSE}
        Cursor.NotAllowed=>{return window::CURSOR_NO}
    }
    return window::CURSOR_ARROW
}
func cursor_gdk_name(c : Cursor) : *char {
    switch(c) {
        Cursor.IBeam=>{return "text"}
        Cursor.Wait=>{return "wait"}
        Cursor.Crosshair=>{return "crosshair"}
        Cursor.Hand=>{return "hand2"}
        Cursor.Move=>{return "move"}
        Cursor.ResizeNS=>{return "ns-resize"}
        Cursor.ResizeEW=>{return "ew-resize"}
        Cursor.ResizeNESW=>{return "nesw-resize"}
        Cursor.ResizeNWSE=>{return "nwse-resize"}
        Cursor.NotAllowed=>{return "no"}
        default=>{return "default"}
    }
}
// Apply a cursor to both the drawing area and its toplevel GdkWindows through
// the real GDK cursor API. Tracking the last applied kind avoids redundant GDK
// calls during pointer motion with an unchanged hit target.
@retained
func host_apply_cursor_windows(area : *mut GtkWidget, top : *mut GtkWidget, c : Cursor) : bool {
    unsafe {
        var gdkwin = window::gtk_widget_get_window(area)
        if(gdkwin == null) { gdkwin = window::gtk_widget_get_window(top) }
        if(gdkwin == null) { return false }
        var display = window::gdk_display_get_default()
        if(display == null) { return false }
        var cursor = window::gdk_cursor_new_from_name(display, cursor_gdk_name(c))
        if(cursor == null) { return false }
        window::gdk_window_set_cursor(gdkwin, cursor)
        var topwin = window::gtk_widget_get_window(top)
        if(topwin != null && topwin != gdkwin) { window::gdk_window_set_cursor(topwin, cursor) }
        g_object_unref(cursor as *mut void)
        return true
    }
}
@retained
func host_apply_cursor_primary(hp : *mut GtkHost, c : Cursor) {
    unsafe {
        if(hp == null) { return }
        var kind = cursor_window_kind(c)
        if(hp.cursor_applied && hp.cursor_kind == kind) { return }
        if(!host_apply_cursor_windows(hp.area, hp.handle, c)) { return }
        hp.cursor_applied = true
        hp.cursor_kind = kind
        hp.cursor_value = c
    }
}
@retained
func host_apply_cursor_extra(ew : *mut GtkExtraWindow, c : Cursor) {
    unsafe {
        if(ew == null) { return }
        var kind = cursor_window_kind(c)
        if(ew.cursor_applied && ew.cursor_kind == kind) { return }
        if(!host_apply_cursor_windows(ew.area, ew.widget, c)) { return }
        ew.cursor_applied = true
        ew.cursor_kind = kind
        ew.cursor_value = c
    }
}
@retained
func host_update_pointer_cursor(hp : *mut GtkHost, window_id : WindowId, local_x : float, local_y : float) {
    unsafe {
        if(hp == null) { return }
        var st = host_window_state(hp, window_id)
        if(st == null) { return }
        var hit = headless_hit_current(unsafe(&*st), Point { x : local_x, y : local_y })
        var c = ui_internal::hit_cursor(hit)
        if(window_id.equals_window(hp.primary)) {
            host_apply_cursor_primary(hp, c)
        } else {
            var ew = host_extra_for(hp, window_id)
            if(ew != null) { host_apply_cursor_extra(ew, c) }
        }
    }
}
@retained
func host_reset_pointer_cursor(hp : *mut GtkHost, window_id : WindowId) {
    unsafe {
        if(hp == null) { return }
        if(window_id.equals_window(hp.primary)) {
            host_apply_cursor_primary(hp, Cursor.Arrow)
        } else {
            var ew = host_extra_for(hp, window_id)
            if(ew != null) { host_apply_cursor_extra(ew, Cursor.Arrow) }
        }
    }
}
func host_options() : Options {
    return Options.make()
}

@retained
func host_reset(host : *mut GtkHost, w : u32, h : u32) {
    unsafe {
        var hp = host
        hp.width = w
        hp.height = h
        var lw = (w as float) / hp.scale
        var lh = (h as float) / hp.scale
        hp.state.viewport = Viewport { size : Size.new(lw, lh), safe_area : Insets.zero(), breakpoint : headless_breakpoint(lw) }
        hp.state.frame = headless_make_frame(&hp.options, hp.state.viewport, hp.scale, hp.frames as u64)
        var capacity = hp.options.limits.max_view_nodes
        if(capacity == 0u32) { capacity = 8192u32 }
        var display_cap = hp.options.limits.max_display_commands
        if(display_cap == 0u32) { display_cap = 8192u32 }
        hp.state.builder = ui_internal::new_view_builder(capacity, lw, lh)
        hp.state.retained = ui_internal::new_retained_tree(capacity)
        hp.state.layout = ui_internal::new_layout_state(capacity)
        hp.state.layout_ctx = ui_internal::new_layout_context(ui_internal::text_context_from_set(&raw mut hp.state.font_set), lw, lh)
        hp.state.layout_ctx.text.set_shaper(hp.options.shaper)
        hp.state.display = ui_internal::DisplayState.new(display_cap)
        hp.state.buffer = ui_internal::ColorBuffer.new(w, h)
        hp.bgra.resize((w as size_t) * (h as size_t) * 4u)
        hp.damage.reset()
        hp.present_damage.clear()
        hp.present_full = true
        hp.bgra_ready = false
        hp.state.dirty = true
    }
}


// A draw we asked for ourselves is different from an OS expose: if it produces
// no damage the framebuffer is already correct and no paint is needed.
@retained
public unsafe func host_queue_draw(hp : *mut GtkHost) {
    unsafe {
        var h = hp
        if(h == null) { return }
        h.self_draw = true
        gtk_widget_queue_draw(h.area)
    }
}

// ---------------------------------------------------------------------------
// P3.6a multi-window helpers.
// ---------------------------------------------------------------------------

@retained
func host_extra_at(hp : *mut GtkHost, index : u32) : *mut GtkExtraWindow {
    unsafe {
        if(hp == null) { return null }
        if(index as size_t >= hp.extras.size()) { return null }
        return hp.extras.get_ptr(index as size_t)[0]
    }
}

@retained
func host_extra_for(hp : *mut GtkHost, id : WindowId) : *mut GtkExtraWindow {
    unsafe {
        if(hp == null) { return null }
        var i : size_t = 0u
        while(i < hp.extras.size()) {
            var ew = hp.extras.get_ptr(i)[0]
            if(ew != null && ew.id.equals_window(id)) { return ew }
            i = i + 1u
        }
        return null
    }
}

// P3.6c: resolve the HeadlessState that owns a window's real view tree.
// Primary state stays in GtkHost; extras carry their own state in their record.
@retained
func host_window_state(hp : *mut GtkHost, id : WindowId) : *mut HeadlessState {
    unsafe {
        if(hp == null) { return null }
        if(id.equals_window(hp.primary)) { return &raw mut hp.state }
        var ew = host_extra_for(hp, id)
        if(ew == null || !ew.state_ready) { return null }
        return &raw mut ew.state
    }
}

// Move the active edit model between UiCtx and its owning window. UiCtx owns
// the model while a window is active; inactive windows keep it in their own
// record. This is what makes IME composition/preedit belong to one window.
@retained
func host_bind_edit(hp : *mut GtkHost, window : WindowId) {
    unsafe {
        if(hp == null) { return }
        if(hp.ctx_edit_window.equals_window(window)) { return }
        // Save the model of the window that was active.
        if(hp.ctx_edit_window.equals_window(hp.primary)) {
            ui_ctx_take_edit_into(&mut hp.ctx, &raw mut hp.primary_edit_slot)
        } else {
            var old = host_extra_for(hp, hp.ctx_edit_window)
            if(old != null) { ui_ctx_take_edit_into(&mut hp.ctx, &raw mut old.edit_slot) }
        }
        // Load the target window's model (the inactive record was not moved).
        if(window.equals_window(hp.primary)) {
            ui_ctx_put_edit_from(&mut hp.ctx, &raw mut hp.primary_edit_slot)
        } else {
            var ew = host_extra_for(hp, window)
            if(ew != null) {
                ui_ctx_put_edit_from(&mut hp.ctx, &raw mut ew.edit_slot)
            }
        }
        hp.ctx_edit_window = window
    }
}

// Bind UiCtx's transient per-window fields before calling the app (view /
// update / paint / IME). Scroll is applied back to that window's layout state
// by host_store_ctx_window, exactly like the headless driver does.
@retained
func host_bind_ctx_window(hp : *mut GtkHost, st : *mut HeadlessState, window : WindowId) {
    unsafe {
        if(hp == null || st == null) { return }
        ui_ctx_bind_host_window(&mut hp.ctx, window, st.frame, st.viewport, st.stats, st.focus_key)
        host_bind_edit(hp, window)
    }
}

@retained
func host_store_ctx_window(hp : *mut GtkHost, st : *mut HeadlessState, window : WindowId) {
    unsafe {
        if(hp == null || st == null) { return }
        st.focus_key = ui_ctx_focus(&hp.ctx)
        st.dirty = ui_ctx_dirty(&hp.ctx)
        st.theme = ui_ctx_theme(&hp.ctx)
        var f = ui_ctx_frame_info(&hp.ctx)
        st.frame.theme = f.theme
        st.frame.text_scale = f.text_scale
        var scroll = ui_ctx_take_scroll(&mut hp.ctx)
        if(scroll.has) {
            ui_internal::layout_set_scroll(&mut st.layout, scroll.key, scroll.point)
        }
    }
}

// Queue the one Frame event an app request is owed. This runs after the event
// batch (never re-entrantly from inside update), so the Frame is delivered on
// the next host iteration through the same dispatch path as any other event.
// `frame_queued` coalesces repeated requests into that single pending event.
@retained
func host_enqueue_requested_frame(hp : *mut GtkHost, st : *mut HeadlessState, window : WindowId) {
    unsafe {
        if(hp == null || st == null || hp.quit_requested) { return }
        if(!st.frame_requested || st.frame_queued) { return }
        var mods = Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false }
        var fe = headless_event_base(EventKind.Frame, 0.0f, 0.0f, mods)
        fe.window = window
        fe.frame = st.frame.frame
        fe.timestamp_ms = st.frame.now_ms
        hp.pending.push(fe)
        st.frame_queued = true
        st.frame_requested = false
    }
}

@retained
func host_extra_destroy(hp : *mut GtkHost, ew : *mut GtkExtraWindow, remove : bool) {
    // host boundary: destroys only records created by host_extra_create.
    unsafe {
        if(hp == null || ew == null) { return }
        ew.closing = true
        if(ew.anim_timer_id != 0u32) {
            var _rm = g_source_remove(ew.anim_timer_id)
            ew.anim_timer_id = 0u32
        }
        ew.anim_scheduled = false
        // Destroy mirrored children before their toplevel; GTK will finalize
        // the overlay/fixed with the window, so do not touch them afterwards.
        gtk_a11y_destroy_widgets(&mut ew.a11y)
        if(ew.ime_bridge.is_available()) { ew.ime_bridge.close() }
        if(ew.widget != null) { window::gtk_widget_destroy(ew.widget) }
        ew.widget = null
        ew.area = null
        if(remove) {
            var i : size_t = 0u
            while(i < hp.extras.size()) {
                if(hp.extras.get_ptr(i)[0] == ew) { hp.extras.remove(i); break }
                i = i + 1u
            }
        }
        hp.extra_destroyed = hp.extra_destroyed + 1u32
        if(hp.debug != null) {
            hp.debug.note_window(string_view("window.close"), string_view("window closed"), hp.frames as u64)
            hp.debug.record_event(ui_debug::IN_WINDOW, 0.0f, 0.0f, 0u8, 0,
                string_view(""), 1u32, ew.id.index(), string_view(""), 0u32, 0u32,
                hp.state.frame.frame)
        }
        if(ew.state_ready) { ew.state.font_set.close() }
        delete ew
    }
}

@retained
public unsafe func gtk_host_destroy_extras(hp : *mut GtkHost) {
    unsafe {
        if(hp == null) { return }
        while(hp.extras.size() > 0u) {
            var ew = hp.extras.get_ptr(0u)[0]
            host_extra_destroy(hp, ew, true)
        }
        hp.windows_dirty = false
    }
}

@retained
func host_extra_update(hp : *mut GtkHost, ew : *mut GtkExtraWindow) {
    unsafe {
        if(hp == null || ew == null || ew.widget == null) { return }
        var size = hp.ctx.window_size(ew.id)
        if(size is Option.Some) {
            var Some(sz) = size else return
            if(sz.width != ew.spec_w || sz.height != ew.spec_h) {
                ew.spec_w = sz.width
                ew.spec_h = sz.height
                // Context sizes are logical; GTK window sizes are logical too.
                var wlx = sz.width as int
                var hlx = sz.height as int
                if(wlx <= 0) { wlx = 1 }
                if(hlx <= 0) { hlx = 1 }
                gtk_window_resize(ew.widget, wlx, hlx)
            }
        }
        var title = hp.ctx.window_title(ew.id)
        if(title is Option.Some) {
            var Some(tv) = title else return
            if(!ew.title.to_view().equals_with_len(tv.data(), tv.size())) {
                ew.title.clear()
                ew.title.append_view(&tv)
                window::gtk_window_set_title(ew.widget as *mut window::GtkWindow, ew.title.data())
            }
        }
    }
}

// P3.6c: allocate the per-window render state. Fonts are loaded per window so
// text shaping caches are independent too; a closed window returns all of it.
@retained
func host_extra_state_init(hp : *mut GtkHost, ew : *mut GtkExtraWindow, w : u32, h : u32) : bool {
    unsafe {
        if(hp == null || ew == null) { return false }
        var lw = (w as float) / hp.scale
        var lh = (h as float) / hp.scale
        if(lw <= 0.0f) { lw = 1.0f }
        if(lh <= 0.0f) { lh = 1.0f }
        var vp = Viewport { size : Size.new(lw, lh), safe_area : Insets.zero(), breakpoint : headless_breakpoint(lw) }
        // Extra windows share the primary host's immutable font faces and the
        // single-threaded shaping cache. This keeps window creation cheap (no
        // per-extra font reload) while all view/layout/display state stays
        // per-window. The field is an empty owned set so close is harmless.
        var capacity = hp.options.limits.max_view_nodes
        if(capacity == 0u32) { capacity = 8192u32 }
        var display_cap = hp.options.limits.max_display_commands
        if(display_cap == 0u32) { display_cap = 8192u32 }
        ew.state = HeadlessState {
            options : hp.options,
            frame : headless_make_frame(&hp.options, vp, hp.scale, 0u64),
            viewport : vp,
            theme : hp.state.theme,
            layout_ctx : ui_internal::new_layout_context(ui_internal::text_context_from_set(&raw mut hp.state.font_set), lw, lh),
            font_set : ui_internal::text_font_set_new(),
            builder : ui_internal::new_view_builder(capacity, lw, lh),
            retained : ui_internal::new_retained_tree(capacity),
            layout : ui_internal::new_layout_state(capacity),
            display : ui_internal::DisplayState.new(display_cap),
            buffer : ui_internal::ColorBuffer.new(w, h),
            stats : headless_zero_stats(), focus_key : Option.None<Key>(),
            hover_key : Option.None<Key>(), pressed_key : Option.None<Key>(),
            capture_key : Option.None<Key>(), last_click_key : Option.None<Key>(),
            last_click_ms : 0.0, last_error : Option.None<UiError>(), error_active : false,
            error_retries : 0u32, focus_before_error : Option.None<Key>(),
            dirty : true, frame_requested : false, frame_queued : false, quit : false, frame_no : 0u64,
            frames_run : 0u32, view_calls : 0u32, buffer_ready : false
        }
        ew.state.frame.window = ew.id
        ew.state.layout_ctx.text = ui_internal::text_context_from_set(&raw mut hp.state.font_set)
        ew.state.layout_ctx.text.set_shaper(hp.options.shaper)
        ew.state_ready = true
        host_extra_reset(hp, ew, w, h)
        return true
    }
}

@retained
func host_extra_reset(hp : *mut GtkHost, ew : *mut GtkExtraWindow, w : u32, h : u32) {
    unsafe {
        if(hp == null || ew == null || !ew.state_ready) { return }
        ew.width = w
        ew.height = h
        var lw = (w as float) / hp.scale
        var lh = (h as float) / hp.scale
        if(lw <= 0.0f) { lw = 1.0f }
        if(lh <= 0.0f) { lh = 1.0f }
        var vp = Viewport { size : Size.new(lw, lh), safe_area : Insets.zero(), breakpoint : headless_breakpoint(lw) }
        ew.state.viewport = vp
        ew.state.frame = headless_make_frame(&hp.options, vp, hp.scale, ew.frames as u64)
        ew.state.frame.window = ew.id
        var capacity = hp.options.limits.max_view_nodes
        if(capacity == 0u32) { capacity = 8192u32 }
        var display_cap = hp.options.limits.max_display_commands
        if(display_cap == 0u32) { display_cap = 8192u32 }
        ew.state.builder = ui_internal::new_view_builder(capacity, lw, lh)
        ew.state.retained = ui_internal::new_retained_tree(capacity)
        ew.state.layout = ui_internal::new_layout_state(capacity)
        ew.state.layout_ctx = ui_internal::new_layout_context(ui_internal::text_context_from_set(&raw mut hp.state.font_set), lw, lh)
        ew.state.layout_ctx.text.set_shaper(hp.options.shaper)
        ew.state.display = ui_internal::DisplayState.new(display_cap)
        ew.state.buffer = ui_internal::ColorBuffer.new(w, h)
        ew.bgra.resize((w as size_t) * (h as size_t) * 4u)
        ew.damage = ui_internal::DamageState.new()
        ew.present_damage.clear()
        ew.last_damage_bounds = Rect.zero()
        ew.last_damage_count = 0u32
        ew.damage_rect = Rect.zero()
        ew.present_full = true
        ew.bgra_ready = false
        ew.force_full = true
        ew.state.dirty = true
    }
}

@retained
func host_extra_error_view(hp : *mut GtkHost, ew : *mut GtkExtraWindow) {
    unsafe {
        if(hp == null || ew == null || !ew.state_ready) { return }
        ui_internal::reset_view_builder(&mut ew.state.builder)
        var root = ui_internal::view_root(&ew.state.builder)
        ew.state.builder.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var card = ew.state.builder.column(key("__gtk_extra_error"), Style.new().width(Dim.Px(300.0f)).height(Dim.Px(120.0f)).background(ColorToken.SurfaceRaised).border(Border { width : 2.0f, color : ColorToken.Danger }).radius(Radius.MD))
        ew.state.builder.child(root, card)
        var msg = string("Window ")
        msg.append_integer(ew.id.index() as int)
        var text = ew.state.builder.text(key("__gtk_extra_error_text"), msg.to_view(), Style.new().text(TextRole.Body))
        ew.state.builder.child(card, text)
    }
}

// Render one extra window's own tree/layout/display list into its own buffer.
// This mirrors the primary host_render path but keeps every cache per window.
@retained
func host_extra_render(hp : *mut GtkHost, ew : *mut GtkExtraWindow) : bool {
    unsafe {
        if(hp == null || ew == null || ew.area == null || !ew.state_ready) { return false }
        if(!ew.state.dirty) { return false }
        var aw = gtk_widget_get_allocated_width(ew.area)
        var ah = gtk_widget_get_allocated_height(ew.area)
        if(aw <= 0 || ah <= 0) { return false }
        // GTK allocates widgets in logical pixels; the render buffer and
        // display commands are in physical pixels (logical * scale).
        var pscale = hp.scale
        if(pscale <= 0.0f || pscale != pscale) { pscale = 1.0f }
        var w = ((aw as float) * pscale + 0.5f) as u32
        var h = ((ah as float) * pscale + 0.5f) as u32
        if(w == 0u32) { w = 1u32 }
        if(h == 0u32) { h = 1u32 }
        if(w != ew.width || h != ew.height) { host_extra_reset(hp, ew, w, h) }
        var st = &raw mut ew.state
        host_bind_ctx_window(hp, st, ew.id)
        var render_start = clock()
        st.frame.frame = ew.frames as u64
        st.frame.viewport = st.viewport
        st.frame.window = ew.id
        st.frame.focused = hp.focused && hp.ctx.focused_window().equals_window(ew.id)
        if(hp.options.fixed_time) { st.frame.now_ms = 0.0 } else { st.frame.now_ms = hp.clock_ms }
        var ctext = ui_internal::text_context_from_set(&raw mut hp.state.font_set)
        ctext.set_shaper(hp.options.shaper)
        ui_ctx_update(&mut hp.ctx, st.frame, st.viewport, ctext, st.stats)
        var reported = ui_ctx_reported(&mut hp.ctx)
        if(reported.is_some()) { st.last_error = reported }
        if(ui_ctx_quit(&hp.ctx)) { hp.quit_requested = true }
        st.theme = ui_ctx_theme(&hp.ctx)
        st.frame.text_scale = hp.ctx.text_scale()
        st.builder.frame_data = st.frame
        st.builder.viewport_data = st.viewport
        st.builder.text_ctx = &raw mut st.layout_ctx.text
        ui_internal::reset_view_builder(&mut st.builder)
        if(st.last_error.is_some()) {
            host_extra_error_view(hp, ew)
        } else {
            var vr = hp.view_fn(hp.app, &st.frame as *FrameInfo, &mut st.builder as *mut ViewBuilder)
            if(vr is Result.Err) {
                st.last_error = Option.Some<UiError>(result_error_node(vr, UiError.make(ErrorCode.Internal, "extra view corrupt")))
                host_extra_error_view(hp, ew)
            } else {
                var root = result_node(vr, zeroed<NodeId>())
                if(root.is_valid() && hp.scale != 1.0f) { st.builder.transform(root, Transform2D.scale(hp.scale, hp.scale)) }
                if(!root.is_valid() || ui_internal::view_diagnostic_count(&st.builder) != 0u32) {
                    st.last_error = Option.Some<UiError>(UiError.make(ErrorCode.Layout, "extra view rejected"))
                    host_extra_error_view(hp, ew)
                } else {
                    var be = ui_internal::view_first_error(&st.builder)
                    if(be.is_some()) {
                        st.last_error = be
                        host_extra_error_view(hp, ew)
                    }
                }
            }
        }
        var rec = ui_internal::reconcile(&mut st.retained, &st.builder)
        if(rec is Result.Err) {
            st.last_error = Option.Some<UiError>(result_error_reconcile(rec, UiError.make(ErrorCode.Internal, "extra reconcile corrupt")))
            host_extra_error_view(hp, ew)
            var rec2 = ui_internal::reconcile(&mut st.retained, &st.builder)
            if(rec2 is Result.Err) { host_store_ctx_window(hp, st, ew.id); return false }
        }
        st.display.focus_key = st.focus_key
        st.display.hover_key = st.hover_key
        st.display.pressed_key = st.pressed_key
        st.display.anim_now = st.frame.now_ms
        st.display.anim_reduced = hp.options.reduced_motion
        st.display.theme_mode = st.frame.theme
        var build_us = (clock() - render_start) as double
        var layout_start = clock()
        ui_internal::animation_prepare_layout(&mut st.display.anim, &mut st.builder, &mut st.layout, &st.theme)
        var _ls = ui_internal::layout_run(&mut st.layout, &st.builder, &st.layout_ctx, &st.theme)
        if(ui_internal::layout_warning_count(&st.layout) != 0u32) {
            st.last_error = Option.Some<UiError>(UiError.make(ErrorCode.Layout, "extra layout warning"))
            host_extra_error_view(hp, ew)
            _ls = ui_internal::layout_run(&mut st.layout, &st.builder, &st.layout_ctx, &st.theme)
        }
        var layout_us = (clock() - layout_start) as double
        var paint_start = clock()
        ui_internal::semantics_build_into(&mut ew.a11y.tree, &st.builder, &st.layout,
            &st.theme, st.viewport.size, st.focus_key)
        gtk_extra_a11y_sync(hp, ew)
        var _commands = ui_internal::display_build(&mut st.display, &st.builder, &st.layout, &st.theme, &st.layout_ctx.text, Size.new(w as float, h as float))
        hp.ctx.render_edit_overlay(&raw mut st.display, &st.builder, &st.layout, &st.layout_ctx.text, &st.theme, st.frame.now_ms, hp.options.reduced_motion)
        var ui_before_cmds = st.display.list.commands.size() as u32
        var paint_err = hp.canvas_paint_fn(hp.app, st, hp.scale, ui_before_cmds)
        if(paint_err.is_some()) {
            st.last_error = paint_err
            host_extra_error_view(hp, ew)
            var _ls2 = ui_internal::layout_run(&mut st.layout, &st.builder, &st.layout_ctx, &st.theme)
            var _c2 = ui_internal::display_build(&mut st.display, &st.builder, &st.layout, &st.theme, &st.layout_ctx.text, Size.new(w as float, h as float))
            hp.ctx.render_edit_overlay(&raw mut st.display, &st.builder, &st.layout, &st.layout_ctx.text, &st.theme, st.frame.now_ms, hp.options.reduced_motion)
            st.display.canvas_ranges.clear()
            st.display.canvas_paint_keys.clear()
        }
        var force_full = ew.force_full || !ew.bgra_ready
        var dn = ui_internal::damage_update(&st.display, &mut ew.damage,
            Size.new(w as float, h as float), st.frame.theme,
            st.frame.text_scale, force_full)
        ew.present_damage.clear()
        ew.last_damage_bounds = Rect.zero()
        var raster = ui_internal::Rasterizer.new_with_atlas_cache(&raw mut st.buffer, &raw mut st.display.atlas, &raw mut st.display.list.mask_cache)
        if(ui_internal::damage_is_full(&ew.damage)) {
            var _rs = raster.render(&st.display.list)
            ew.present_full = true
            ew.present_damage.push(Rect.new(0.0f, 0.0f, w as float, h as float))
            st.stats.tiles_painted = ((w + 63u32) / 64u32) * ((h + 63u32) / 64u32)
            st.stats.paint_bytes = (w as u64) * (h as u64) * 4u64
            st.stats.scroll_blit_bytes = 0u64
        } else if(dn > 0u32) {
            if(ui_internal::damage_is_scrolled(&ew.damage)) {
                ui_internal::raster_scroll_blit(&raw mut st.buffer,
                    ui_internal::damage_scroll_region(&ew.damage),
                    ui_internal::damage_scroll_dx(&ew.damage),
                    ui_internal::damage_scroll_dy(&ew.damage))
            }
            var rl = vector<Rect>()
            var ri : u32 = 0u32
            while(ri < ui_internal::damage_raster_count(&ew.damage)) {
                rl.push(ui_internal::damage_raster_rect(&ew.damage, ri)); ri = ri + 1u32
            }
            var _rs = raster.render_damage(&st.display.list, rl.as_span(), 64u32)
            ew.present_full = false
            var pi : u32 = 0u32
            while(pi < ui_internal::damage_present_count(&ew.damage)) {
                var pr = ui_internal::damage_present_rect(&ew.damage, pi)
                ew.present_damage.push(pr)
                ew.last_damage_bounds = ew.last_damage_bounds.union(pr)
                pi = pi + 1u32
            }
            var tiles : u32 = 0u32
            var paint_bytes : u64 = 0u64
            var ti : size_t = 0u
            while(ti < rl.size()) {
                var tr = unsafe(rl.data()[ti])
                tiles = tiles + (((tr.w as u32) + 63u32) / 64u32) * (((tr.h as u32) + 63u32) / 64u32)
                paint_bytes = paint_bytes + (tr.w as u64) * (tr.h as u64) * 4u64
                ti = ti + 1u
            }
            st.stats.tiles_painted = tiles
            st.stats.paint_bytes = paint_bytes
        } else {
            ew.present_full = false
            st.stats.tiles_painted = 0u32
            st.stats.paint_bytes = 0u64
            st.stats.scroll_blit_bytes = 0u64
        }
        ew.last_damage_count = ew.present_damage.size() as u32
        ew.damage_rect = ew.last_damage_bounds
        st.stats.commands = ui_internal::display_command_count(&st.display)
        st.stats.frame = ew.frames as u64
        st.stats.renderer = st.frame.renderer
        st.stats.gpu_backend = st.frame.gpu_backend
        st.stats.build_us = build_us
        st.stats.layout_us = layout_us
        st.stats.paint_us = (clock() - paint_start) as double
        st.stats.nodes = ui_internal::view_node_count(&st.builder)
        st.stats.visited = st.stats.nodes
        st.stats.layout_nodes = ui_internal::layout_node_count(&st.layout)
        st.stats.glyphs = ui_internal::display_glyph_count(&st.display)
        ew.force_full = false
        ew.frames = ew.frames + 1u32
        ew.renders = ew.renders + 1u32
        host_store_ctx_window(hp, st, ew.id)
        // Same one-shot rule as the primary: a request queues one Frame for
        // the next iteration and keeps this window scheduled until it runs.
        if(ui_ctx_take_frame_request(&mut hp.ctx) && !st.frame_queued) { st.frame_requested = true }
        host_enqueue_requested_frame(hp, st, ew.id)
        st.dirty = st.frame_queued || st.frame_requested || (st.display.anim.active() && !hp.clock_paused)
        if((st.frame_queued || st.frame_requested) && ew.area != null) { gtk_widget_queue_draw(ew.area) }
        if(st.focus_key.is_some()) {
            var fk = headless_option_key(st.focus_key, zeroed<Key>())
            if(ui_internal::hit_focusable_by_key(&st.display, fk).is_none()) {
                st.focus_key = Option.None<Key>()
                st.dirty = true
            }
        }
        return true
    }
}

@retained
func host_extra_present(hp : *mut GtkHost, ew : *mut GtkExtraWindow, cr : *mut cairo_t) : int {
    unsafe {
        if(hp == null || ew == null || cr == null || ew.area == null || !ew.state_ready) { return 1 }
        if(ew.width == 0u32 || ew.height == 0u32) { return 1 }
        var aw = gtk_widget_get_allocated_width(ew.area)
        var ah = gtk_widget_get_allocated_height(ew.area)
        if(aw <= 0 || ah <= 0) { return 1 }
        // See host_present: GTK can clear the backing surface between draws,
        // so every visible extra window is presented as a complete frame.
        var full = true
        cairo_reset_clip(cr)
        var fa = vector<Rect>()
        fa.push(Rect.new(0.0f, 0.0f, ew.width as float, ew.height as float))
        var _c = ui_internal::raster_present_convert(&ew.state.buffer, ew.bgra.mutable_data() as *mut u8, ew.width * 4u32, fa.as_span())
        var surface = cairo_image_surface_create_for_data(ew.bgra.mutable_data() as *mut u8, CAIRO_FORMAT_ARGB32, ew.width as int, ew.height as int, (ew.width as int) * 4)
        if(surface == null) { return 1 }
        cairo_save(cr)
        cairo_scale(cr, (aw as double) / (ew.width as double), (ah as double) / (ew.height as double))
        cairo_set_source_surface(cr, surface, 0.0, 0.0)
        cairo_pattern_set_filter(cairo_get_source(cr), CAIRO_FILTER_NEAREST)
        cairo_paint(cr)
        cairo_restore(cr)
        cairo_surface_flush(surface)
        cairo_surface_destroy(surface)
        ew.presents = ew.presents + 1u32
        if(full) { ew.full_presents = ew.full_presents + 1u32 } else { ew.partial_presents = ew.partial_presents + 1u32 }
        ew.bgra_ready = true
        ew.present_full = false
        hp.extra_presents = hp.extra_presents + 1u32
        return 1
    }
}

@retained
func host_extra_create(hp : *mut GtkHost, id : WindowId) : *mut GtkExtraWindow {
    unsafe {
        if(hp == null) { return null }
        var sw : float = 640.0f
        var sh : float = 480.0f
        var size = hp.ctx.window_size(id)
        if(size is Option.Some) {
            var Some(sz) = size else return null
            sw = sz.width
            sh = sz.height
        }
        var ew = new GtkExtraWindow
        if(ew == null) { hp.multi_window = false; return null }
        memset(ew as *mut void, 0, sizeof(GtkExtraWindow))
        ew.host = hp as *mut void
        ew.id = id
        ew.title = string()
        ew.closing = false
        ew.spec_w = sw
        ew.spec_h = sh
        ew.bgra = vector<u8>()
        ew.damage = ui_internal::DamageState.new()
        ew.present_damage = vector<Rect>()
        ew.last_damage_bounds = Rect.zero()
        ew.damage_rect = Rect.zero()
        ew.present_full = true
        ew.bgra_ready = false
        ew.force_full = true
        ew.anim_scheduled = false
        ew.anim_timer_id = 0u32
        ew.a11y.overlay = null
        ew.a11y.fixed = null
        ew.a11y.tree = ui_internal::SemanticsTree.new()
        ew.a11y.signature = string()
        ew.a11y.widgets = vector<GtkA11yWidget>()
        ew.a11y.active = false
        ew.a11y.focus_active = false
        ew.a11y.focus_has = false
        ew.a11y.focus_key = zeroed<Key>()
        ew.a11y.truncated = false
        ew.a11y.mirrored = 0u32
        ew.a11y.skipped_clipped = 0u32
        ew.a11y.skipped_role = 0u32
        ew.a11y.overflow = 0u32
        ew.a11y_focus_sync = false
        ew.ime_bridge = GtkImeBridge.empty()
        ew.edit_slot = HostEditSlot { value : edit_empty_model(), active : false, key : zeroed<Key>() }
        ew.cursor_applied = false
        ew.cursor_kind = window::CURSOR_ARROW
        ew.cursor_value = Cursor.Arrow
        ew.state_ready = false
        var title = hp.ctx.window_title(id)
        var title_set = false
        if(title is Option.Some) {
            var Some(tv) = title else return null
            if(tv.size() > 0u) { ew.title.append_view(&tv); title_set = true }
        }
        if(!title_set) { ew.title.append_view("Window") }
        var widget = window::gtk_window_new(GTK_WINDOW_TOPLEVEL_VALUE)
        if(widget == null) { delete ew; hp.multi_window = false; return null }
        ew.widget = widget
        // Context window sizes are logical; GTK sizes the native window in
        // logical units and applies the monitor scale factor itself.
        var wlx = sw as int
        var hlx = sh as int
        if(wlx <= 0) { wlx = 1 }
        if(hlx <= 0) { hlx = 1 }
        var pw = ((sw * hp.scale) + 0.5f) as u32
        var ph = ((sh * hp.scale) + 0.5f) as u32
        if(pw == 0u32) { pw = 1u32 }
        if(ph == 0u32) { ph = 1u32 }
        window::gtk_window_set_title(widget as *mut window::GtkWindow, ew.title.data())
        window::gtk_window_set_default_size(widget as *mut window::GtkWindow, wlx, hlx)
        window::gtk_window_set_position(widget as *mut window::GtkWindow, 1)
        var area = gtk_drawing_area_new()
        if(area == null) { window::gtk_widget_destroy(widget); ew.widget = null; delete ew; hp.multi_window = false; return null }
        ew.area = area
        // P3.6c: each extra gets its own zero-opacity pass-through a11y overlay.
        var overlay = gtk_overlay_new()
        var fixed = gtk_fixed_new()
        if(overlay != null && fixed != null) {
            gtk_container_add(overlay as *mut GtkContainer, fixed)
            gtk_overlay_add_overlay(overlay, area)
            gtk_container_add(widget as *mut GtkContainer, overlay)
            gtk_widget_set_hexpand(area, 1)
            gtk_widget_set_vexpand(area, 1)
            gtk_widget_set_hexpand(fixed, 1)
            gtk_widget_set_vexpand(fixed, 1)
            gtk_widget_set_halign(fixed, GTK_ALIGN_FILL)
            gtk_widget_set_valign(fixed, GTK_ALIGN_FILL)
            gtk_widget_set_size_request(fixed, wlx, hlx)
            gtk_widget_set_opacity(fixed, 0.0)
            ew.a11y.overlay = overlay
            ew.a11y.fixed = fixed
        } else {
            if(fixed != null) { gtk_widget_destroy(fixed) }
            if(overlay != null) { gtk_widget_destroy(overlay) }
            gtk_container_add(widget as *mut GtkContainer, area)
            gtk_widget_set_hexpand(area, 1)
            gtk_widget_set_vexpand(area, 1)
        }
        gtk_widget_set_can_focus(area, 1)
        window::gtk_widget_add_events(area, window::GDK_BUTTON_PRESS_MASK | window::GDK_BUTTON_RELEASE_MASK | window::GDK_POINTER_MOTION_MASK | window::GDK_SCROLL_MASK | window::GDK_SMOOTH_SCROLL_MASK | window::GDK_KEY_PRESS_MASK | window::GDK_KEY_RELEASE_MASK | window::GDK_ENTER_NOTIFY_MASK | window::GDK_LEAVE_NOTIFY_MASK)
        var _draw = window::g_signal_connect_data(area as *mut void, "draw\0" as *char, gtk_extra_draw_cb as *mut void, ew as *mut void, null, 0)
        var _bp = window::g_signal_connect_data(area as *mut void, "button-press-event\0" as *char, gtk_extra_press_cb as *mut void, ew as *mut void, null, 0)
        var _br = window::g_signal_connect_data(area as *mut void, "button-release-event\0" as *char, gtk_extra_release_cb as *mut void, ew as *mut void, null, 0)
        var _mm = window::g_signal_connect_data(area as *mut void, "motion-notify-event\0" as *char, gtk_extra_motion_cb as *mut void, ew as *mut void, null, 0)
        var _lv = window::g_signal_connect_data(area as *mut void, "leave-notify-event\0" as *char, gtk_extra_leave_cb as *mut void, ew as *mut void, null, 0)
        var _sc = window::g_signal_connect_data(area as *mut void, "scroll-event\0" as *char, gtk_extra_scroll_cb as *mut void, ew as *mut void, null, 0)
        var _kp = window::g_signal_connect_data(area as *mut void, "key-press-event\0" as *char, gtk_extra_key_press_cb as *mut void, ew as *mut void, null, 0)
        var _kr = window::g_signal_connect_data(area as *mut void, "key-release-event\0" as *char, gtk_extra_key_release_cb as *mut void, ew as *mut void, null, 0)
        var _de = window::g_signal_connect_data(widget as *mut void, "delete-event\0" as *char, gtk_extra_delete_cb as *mut void, ew as *mut void, null, 0)
        var _fi = window::g_signal_connect_data(widget as *mut void, "focus-in-event\0" as *char, gtk_extra_focus_in_cb as *mut void, ew as *mut void, null, 0)
        var _fo = window::g_signal_connect_data(widget as *mut void, "focus-out-event\0" as *char, gtk_extra_focus_out_cb as *mut void, ew as *mut void, null, 0)
        var gdkwin = window::gtk_widget_get_window(area)
        ew.ime_bridge = GtkImeBridge.new(gdkwin as *mut void)
        if(ew.ime_bridge.is_available()) { ew.ime_bridge.connect_signals() }
        if(!host_extra_state_init(hp, ew, pw, ph)) {
            window::gtk_widget_destroy(widget)
            ew.widget = null
            delete ew
            hp.multi_window = false
            return null
        }
        hp.extras.push(ew)
        hp.extra_created = true
        hp.multi_window = true
        window::gtk_widget_show_all(widget)
        if(hp.debug != null) {
            hp.debug.note_window(string_view("window.open"), ew.title.to_view(), hp.frames as u64)
            hp.debug.record_event(ui_debug::IN_WINDOW, 0.0f, 0.0f, 0u8, 0,
                string_view(""), 2u32, ew.id.index(), string_view(""), 0u32, 0u32,
                hp.state.frame.frame)
        }
        return ew
    }
}

// Create one native window per live non-primary WindowId and destroy native
// windows whose WindowId left the registry. Idempotent; called only after app
// start/update (never per frame per window).
@retained
func host_sync_windows(hp : *mut GtkHost) {
    unsafe {
        if(hp == null || hp.tearing_down) { return }
        var ids = hp.ctx.windows()
        var primary_found = false
        var i : size_t = 0u
        while(i < ids.size()) {
            var rid = unsafe(ids.data()[i])
            if(rid.equals_window(hp.primary)) { primary_found = true }
            i = i + 1u
        }
        if(!primary_found) {
            // The app closed the primary window: primary/last close quits.
            hp.quit_requested = true
            hp.windows_dirty = false
            return
        }
        i = 0u
        while(i < ids.size()) {
            var id = unsafe(ids.data()[i])
            if(!id.equals_window(hp.primary)) {
                var ew = host_extra_for(hp, id)
                if(ew == null) {
                    var _created = host_extra_create(hp, id)
                } else {
                    host_extra_update(hp, ew)
                }
            }
            i = i + 1u
        }
        i = 0u
        while(i < hp.extras.size()) {
            var ew = hp.extras.get_ptr(i)[0]
            var keep = false
            var j : size_t = 0u
            while(j < ids.size()) {
                var rid = unsafe(ids.data()[j])
                if(rid.equals_window(ew.id)) { keep = true; break }
                j = j + 1u
            }
            if(!keep) {
                host_extra_destroy(hp, ew, true)
            } else {
                i = i + 1u
            }
        }
        hp.windows_dirty = false
    }
}

@retained
func gtk_multiwindow_sync_timer(data : *mut void) : int {
    unsafe {
        var hp = data as *mut GtkHost
        if(hp != null) {
            hp.sync_scheduled = false
            hp.sync_timer_id = 0u32
            host_sync_windows(hp)
        }
    }
    return 0
}

// Registry diffs are applied from a 0 ms timeout rather than synchronously
// inside a draw callback. Destroying a real toplevel while another widget's
// draw signal is on the stack leaves the GtkWindow in gtk_window_list_toplevels
// under GTK3/Wayland (verified with a standalone repro); the timeout path
// destroys cleanly.
@retained
func host_schedule_sync(hp : *mut GtkHost) {
    unsafe {
        if(hp == null || hp.tearing_down || hp.sync_scheduled) { return }
        hp.sync_scheduled = true
        hp.sync_timer_id = window::raw::g_timeout_add(0u32, gtk_multiwindow_sync_timer as *mut void, hp as *mut void)
        if(hp.sync_timer_id == 0u32) { hp.sync_scheduled = false }
    }
}

@retained
func host_request_extra_close(hp : *mut GtkHost, ew : *mut GtkExtraWindow) : bool {
    unsafe {
        if(hp == null || ew == null || ew.closing) { return false }
        // Native close is an app-visible close: remove it from the registry
        // through the public UiCtx path, then let host_sync_windows destroy the
        // GTK widget. The host never fabricates a different window state.
        ew.closing = true
        hp.ctx.close_window(ew.id)
        // Notify the app once through the normal update path so it can read
        // ctx.windows() and drop any per-window state it keeps.
        var ne = headless_event_base(EventKind.Frame, 0.0f, 0.0f,
            Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false })
        ne.window = hp.primary
        hp.pending.push(ne)
        hp.windows_dirty = true
        hp.state.dirty = true
        host_schedule_sync(hp)
        host_queue_draw(hp)
        return true
    }
}

@retained
func host_extra_map_point(hp : *mut GtkHost, ew : *mut GtkExtraWindow, ex : double, ey : double) : Point {
    var px = ex
    var py = ey
    unsafe {
        if(hp != null && ew != null) {
            // Event coordinates are logical GTK pixels; the extra state works
            // in physical pixels. Fall back to the host scale while the extra
            // allocation/state is not ready yet so early pointer events are
            // not left in undersized logical units.
            var sc = hp.scale as double
            if(sc <= 0.0 || sc != sc) { sc = 1.0 }
            px = ex * sc
            py = ey * sc
            if(ew.area != null && ew.state_ready) {
                var aw = gtk_widget_get_allocated_width(ew.area)
                var ah = gtk_widget_get_allocated_height(ew.area)
                if(aw > 0 && ah > 0) {
                    var expected_w = (ew.state.viewport.size.width * hp.scale) as double
                    var expected_h = (ew.state.viewport.size.height * hp.scale) as double
                    if(expected_w <= 0.0) { expected_w = aw as double * sc }
                    if(expected_h <= 0.0) { expected_h = ah as double * sc }
                    px = ex * expected_w / (aw as double)
                    py = ey * expected_h / (ah as double)
                }
            }
        }
    }
    return Point { x : px as float, y : py as float }
}

// P3.6c: legacy host_present_extra scaled the primary buffer into the extra
// allocation. Extras now own a real buffer, so this path is gone.

@retained
public unsafe func gtk_extra_draw_cb(widget : *mut GtkWidget, cr : *mut cairo_t, data : *mut void) : int {
    unsafe {
        var ew = data as *mut GtkExtraWindow
        if(ew == null || ew.host == null) { return 1 }
        var hp = ew.host as *mut GtkHost
        // Events queued by this or another window are dispatched before the
        // frame they affect, through each event's own HeadlessState.
        host_dispatch_pending(hp)
        var _r = host_extra_render(hp, ew)
        var _p = host_extra_present(hp, ew, cr)
        if(ew.state_ready && ew.state.display.anim.active() && !ew.anim_scheduled && !hp.clock_paused) {
            ew.anim_scheduled = true
            ew.anim_timer_id = window::raw::g_timeout_add(16u32, gtk_extra_anim_timer as *mut void, ew as *mut void)
            if(ew.anim_timer_id == 0u32) { ew.anim_scheduled = false }
        }
        // Registry changes made from an extra window are applied from the
        // primary draw/timeout, never by destroying the widget whose draw is
        // still on the stack.
        if(hp.windows_dirty) { host_schedule_sync(hp) }
        return 1
    }
}

@retained
func gtk_extra_button_cb(widget : *mut GtkWidget, event : *mut window::GdkEventButton, data : *mut void, kind : int) : int {
    unsafe {
        var ew = data as *mut GtkExtraWindow
        if(ew == null || event == null || ew.host == null) { return 0 }
        var hp = ew.host as *mut GtkHost
        var pt = host_extra_map_point(hp, ew, event.x, event.y)
        var ev = window::Event.make()
        ev.kind = kind
        ev.x = pt.x as int
        ev.y = pt.y as int
        ev.button = event.button as int
        ev.modifiers = 0
        if((event.state & 0x1u32) != 0u32) { ev.modifiers |= window::MOD_SHIFT }
        if((event.state & 0x4u32) != 0u32) { ev.modifiers |= window::MOD_CTRL }
        if((event.state & 0x8u32) != 0u32) { ev.modifiers |= window::MOD_ALT }
        gtk_host_event_window(hp, &ev, ew.id, false)
        gtk_widget_queue_draw(ew.area)
        return 1
    }
}
@retained
public unsafe func gtk_extra_press_cb(widget : *mut GtkWidget, event : *mut window::GdkEventButton, data : *mut void) : int { return gtk_extra_button_cb(widget, event, data, window::EVENT_MOUSE_DOWN) }
@retained
public unsafe func gtk_extra_release_cb(widget : *mut GtkWidget, event : *mut window::GdkEventButton, data : *mut void) : int { return gtk_extra_button_cb(widget, event, data, window::EVENT_MOUSE_UP) }

@retained
public unsafe func gtk_extra_motion_cb(widget : *mut GtkWidget, event : *mut window::GdkEventMotion, data : *mut void) : int {
    unsafe {
        var ew = data as *mut GtkExtraWindow
        if(ew == null || event == null || ew.host == null) { return 0 }
        var hp = ew.host as *mut GtkHost
        var pt = host_extra_map_point(hp, ew, event.x, event.y)
        var ev = window::Event.make()
        ev.kind = window::EVENT_MOUSE_MOVE
        ev.x = pt.x as int
        ev.y = pt.y as int
        ev.button = window::MOUSE_LEFT
        gtk_host_event_window(hp, &ev, ew.id, false)
        return 1
    }
}
@retained
public unsafe func gtk_extra_leave_cb(widget : *mut GtkWidget, event : *mut void, data : *mut void) : int {
    unsafe {
        var ew = data as *mut GtkExtraWindow
        if(ew == null || ew.host == null) { return 0 }
        host_reset_pointer_cursor(ew.host as *mut GtkHost, ew.id)
        return 1
    }
}

@retained
public unsafe func gtk_extra_scroll_cb(widget : *mut GtkWidget, event : *mut window::GdkEventScroll, data : *mut void) : int {
    unsafe {
        var ew = data as *mut GtkExtraWindow
        if(ew == null || event == null || ew.host == null) { return 0 }
        g_gtk_scroll_gdk_ok = true
        var hp = ew.host as *mut GtkHost
        var pt = host_extra_map_point(hp, ew, event.x, event.y)
        var ev = window::Event.make()
        ev.kind = window::EVENT_MOUSE_WHEEL
        ev.x = pt.x as int
        ev.y = pt.y as int
        // GTK3 mouse wheels on X11/Wayland commonly arrive as discrete
        // directions with zero smooth deltas; map direction as well as deltas.
        // GTK smooth deltas are positive for wheel-down/right; our UI scroll
        // convention is negative for wheel-down, so negate and convert to pixels.
        var sdx = (-(event.delta_x * GDK_SMOOTH_SCROLL_SCALE as double)) as float
        var sdy = (-(event.delta_y * GDK_SMOOTH_SCROLL_SCALE as double)) as float
        if(event.direction == GDK_SCROLL_UP) { sdy = 100.0f }
        else if(event.direction == GDK_SCROLL_DOWN) { sdy = -100.0f }
        else if(event.direction == GDK_SCROLL_LEFT) { sdx = -100.0f }
        else if(event.direction == GDK_SCROLL_RIGHT) { sdx = 100.0f }
        ev.scroll_dx = sdx
        ev.scroll_dy = sdy
        gtk_host_event_window(hp, &ev, ew.id, false)
        return 1
    }
}

@retained
func gtk_extra_key_cb(widget : *mut GtkWidget, event : *mut window::GdkEventKey, data : *mut void, kind : int) : int {
    unsafe {
        var ew = data as *mut GtkExtraWindow
        if(ew == null || event == null || ew.host == null) { return 0 }
        var hp = ew.host as *mut GtkHost
        // P3.6c: the extra window's own GtkIMContext filters keys before the
        // normal dispatch path, exactly like the primary host. Composition
        // state belongs to this window's edit model.
        if(ew.ime_bridge.is_available()) {
            host_bind_ctx_window(hp, &raw mut ew.state, ew.id)
            var cand = hp.ctx.ime_candidate_rect()
            if(cand is Option.Some) {
                var Some(cr) = cand else return 0
                ew.ime_bridge.set_cursor(cr)
            }
            var consumed = ew.ime_bridge.filter_key(event as *mut void)
            gtk_extra_drain_ime(hp, ew)
            if(consumed) {
                ew.ime_filtered = ew.ime_filtered + 1u32
                return 1
            }
        }
        var ev = window::Event.make()
        ev.kind = kind
        ev.key = event.keyval as int
        if((event.state & 0x1u32) != 0u32) { ev.modifiers |= window::MOD_SHIFT }
        if((event.state & 0x4u32) != 0u32) { ev.modifiers |= window::MOD_CTRL }
        if((event.state & 0x8u32) != 0u32) { ev.modifiers |= window::MOD_ALT }
        gtk_host_event_window(hp, &ev, ew.id, false)
        // Printable text goes through the same EVENT_CHAR path. A key already
        // consumed by the IMContext never reaches here.
        if(kind == window::EVENT_KEY_DOWN && event.keyval >= 32u32 && event.keyval < 127u32 && (event.state & 0x4u32) == 0u32) {
            var ch = window::Event.make()
            ch.kind = window::EVENT_CHAR
            ch.key_char = event.keyval as uchar
            if((event.state & 0x1u32) != 0u32) { ch.modifiers |= window::MOD_SHIFT }
            gtk_host_event_window(hp, &ch, ew.id, false)
        }
        return 0
    }
}
@retained
public unsafe func gtk_extra_key_press_cb(widget : *mut GtkWidget, event : *mut window::GdkEventKey, data : *mut void) : int { return gtk_extra_key_cb(widget, event, data, window::EVENT_KEY_DOWN) }
@retained
public unsafe func gtk_extra_key_release_cb(widget : *mut GtkWidget, event : *mut window::GdkEventKey, data : *mut void) : int { return gtk_extra_key_cb(widget, event, data, window::EVENT_KEY_UP) }

@retained
public unsafe func gtk_extra_delete_cb(widget : *mut GtkWidget, event : *mut void, data : *mut void) : int {
    unsafe {
        var ew = data as *mut GtkExtraWindow
        if(ew == null || ew.host == null) { return 1 }
        var hp = ew.host as *mut GtkHost
        var _closed = host_request_extra_close(hp, ew)
        // Stop GTK's default destroy; host_sync_windows will destroy the widget
        // after the registry has observed the close.
        return 1
    }
}

@retained
public unsafe func gtk_extra_focus_in_cb(widget : *mut GtkWidget, event : *mut void, data : *mut void) : int {
    unsafe {
        var ew = data as *mut GtkExtraWindow
        if(ew == null || ew.host == null) { return 0 }
        var hp = ew.host as *mut GtkHost
        hp.ctx.focus_window(ew.id)
        // Window switching is a real IME focus switch: the primary context and
        // every other extra leave composition, this one enters it.
        hp.ime_bridge.focus_out()
        var i : size_t = 0u
        while(i < hp.extras.size()) {
            var other = hp.extras.get_ptr(i)[0]
            if(other != null && other != ew && other.ime_bridge.is_available()) {
                other.ime_bridge.focus_out()
                gtk_extra_drain_ime(hp, other)
            }
            i = i + 1u
        }
        host_bind_ctx_window(hp, &raw mut ew.state, ew.id)
        if(ew.ime_bridge.is_available()) { ew.ime_bridge.focus_in() }
        gtk_extra_drain_ime(hp, ew)
        ew.state.frame.focused = true
        ew.state.dirty = true
        hp.windows_dirty = true
        hp.state.dirty = true
        host_queue_draw(hp)
        gtk_widget_queue_draw(ew.area)
        return 0
    }
}

@retained
public unsafe func gtk_extra_focus_out_cb(widget : *mut GtkWidget, event : *mut void, data : *mut void) : int {
    unsafe {
        var ew = data as *mut GtkExtraWindow
        if(ew == null || ew.host == null) { return 0 }
        var hp = ew.host as *mut GtkHost
        host_bind_ctx_window(hp, &raw mut ew.state, ew.id)
        if(ew.ime_bridge.is_available()) { ew.ime_bridge.focus_out() }
        gtk_extra_drain_ime(hp, ew)
        ew.state.frame.focused = false
        ew.state.dirty = true
        gtk_widget_queue_draw(ew.area)
        return 0
    }
}

// Per-window IME drain: commit/preedit apply to this window's active edit
// model, and no-edit commits become ordinary TextInput events for this window.
@retained
func gtk_extra_drain_ime(hp : *mut GtkHost, ew : *mut GtkExtraWindow) {
    unsafe {
        if(hp == null || ew == null || !ew.state_ready || !ew.ime_bridge.is_available()) { return }
        host_bind_ctx_window(hp, &raw mut ew.state, ew.id)
        var changed = false
        if(ew.ime_bridge.has_commit()) {
            var text = ew.ime_bridge.take_commit()
            if(text.size() > 0u) {
                if(hp.ctx.ime_is_active()) {
                    var r = hp.ctx.ime_commit_text(text.to_view())
                    if(r is Result.Ok) { changed = true }
                } else {
                    host_enqueue_text_window(hp, text.to_view(), Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false }, ew.id)
                    changed = true
                }
                ew.ime_committed = ew.ime_committed + 1u32
            }
        }
        var pe = ew.ime_bridge.preedit_events()
        if(pe != ew.ime_seen_preedit_events) {
            var delta = pe - ew.ime_seen_preedit_events
            ew.ime_seen_preedit_events = pe
            var pv = ew.ime_bridge.preedit()
            if(hp.ctx.ime_is_active()) {
                if(pv.size() > 0u) {
                    var r = hp.ctx.ime_preedit_text(pv, ew.ime_bridge.preedit_cursor())
                    if(r is Result.Ok) { changed = true }
                } else {
                    var _ = hp.ctx.ime_cancel_text()
                    changed = true
                }
                if(delta == 0u32) { delta = 1u32 }
                ew.ime_preedits = ew.ime_preedits + delta
            }
        }
        var cand = hp.ctx.ime_candidate_rect()
        if(cand is Option.Some) {
            var Some(cr) = cand else return
            ew.ime_bridge.set_cursor(cr)
        }
        if(changed) {
            if(hp.ctx.ime_is_active()) {
                var ne = headless_event_base(EventKind.TextInput, 0.0f, 0.0f, Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false })
                ne.window = ew.id
                hp.pending.push(ne)
            }
            ew.state.dirty = true
            gtk_widget_queue_draw(ew.area)
        }
    }
}

// Deterministic host path for the extra's real GtkIMContext. This is the same
// real GDK event construction the primary host uses in gtk_host_ime_inject.
@retained
public unsafe func gtk_host_extra_ime_inject(host : *mut GtkHost, index : u32, keyval : int, state : u32) : bool {
    unsafe {
        var hp = host
        var ew = host_extra_at(hp, index)
        if(ew == null || !ew.state_ready || !ew.ime_bridge.is_available()) { return false }
        var gdkwin = window::gtk_widget_get_window(ew.area)
        if(gdkwin == null) { gdkwin = window::gtk_widget_get_window(ew.widget) }
        host_bind_ctx_window(hp, &raw mut ew.state, ew.id)
        ew.ime_bridge.focus_in()
        var press_consumed : bool = false
        var pass : int = 0
        while(pass < 2) {
            var ev = gdk_event_new(GDK_KEY_PRESS)
            if(ev == null) { return press_consumed }
            var disp = window::gdk_display_get_default()
            if(disp != null) {
                var seat = gdk_display_get_default_seat(disp)
                if(seat != null) {
                    var dev = gdk_seat_get_keyboard(seat)
                    if(dev != null) { gdk_event_set_device(ev, dev) }
                }
            }
            var k = ev as *mut window::GdkEventKey
            if(gdkwin != null) {
                var _ref = g_object_ref(gdkwin as *mut void)
                k.window = gdkwin
            }
            if(pass == 0) { k.type_ = GDK_KEY_PRESS } else { k.type_ = GDK_KEY_RELEASE }
            k.send_event = 1i8
            k.time = 0u32
            k.state = state
            k.keyval = keyval as u32
            k.length = 0
            k.hardware_keycode = 0u16
            k.group = 0u8
            k.is_modifier = 0u32
            k.string = null
            var consumed = ew.ime_bridge.filter_key(ev)
            gtk_extra_drain_ime(hp, ew)
            if(consumed) { ew.ime_filtered = ew.ime_filtered + 1u32 }
            if(pass == 0) { press_consumed = consumed }
            gdk_event_free(ev)
            pass = pass + 1
        }
        return press_consumed
    }
}

public unsafe func gtk_host_extra_ime_committed(host : *mut GtkHost, index : u32) : u32 {
    unsafe { var ew = host_extra_at(host, index); if(ew == null) { return 0u32 }; return ew.ime_committed }
}
public unsafe func gtk_host_extra_ime_preedits(host : *mut GtkHost, index : u32) : u32 {
    unsafe { var ew = host_extra_at(host, index); if(ew == null) { return 0u32 }; return ew.ime_preedits }
}
public unsafe func gtk_host_extra_ime_filtered(host : *mut GtkHost, index : u32) : u32 {
    unsafe { var ew = host_extra_at(host, index); if(ew == null) { return 0u32 }; return ew.ime_filtered }
}
public unsafe func gtk_host_extra_ime_cursor(host : *mut GtkHost, index : u32) : Rect {
    unsafe { var ew = host_extra_at(host, index); if(ew == null) { return Rect.zero() }; return ew.ime_bridge.cursor_rect() }
}

// Test/automation input: try real GDK simulation on the extra window's
// GdkWindow; fall back to the same host event path the signal handlers use.
// Coordinates are in the extra drawing area's device pixels.
@retained
public unsafe func gtk_host_extra_click(host : *mut GtkHost, index : u32, x : int, y : int) : bool {
    unsafe {
        var hp = host
        var ew = host_extra_at(hp, index)
        if(ew == null || ew.area == null) { return false }
        // Deterministic automation input: use exactly the coordinate mapping and
        // dispatch path the native signal handlers use. GDK event simulation is
        // unreliable under this Wayland session (the primary host tests use the
        // same direct-injection path).
        host_dispatch_pending(hp)
        var _rd = host_extra_render(hp, ew)
        var pt = host_extra_map_point(hp, ew, x as double, y as double)
        var down = window::Event.make()
        down.kind = window::EVENT_MOUSE_DOWN
        down.x = pt.x as int
        down.y = pt.y as int
        down.button = window::MOUSE_LEFT
        gtk_host_event_window(hp, &down, ew.id, false)
        var up = window::Event.make()
        up.kind = window::EVENT_MOUSE_UP
        up.x = pt.x as int
        up.y = pt.y as int
        up.button = window::MOUSE_LEFT
        gtk_host_event_window(hp, &up, ew.id, false)
        host_queue_draw(hp)
        return true
    }
}

@retained
public unsafe func gtk_host_extra_key(host : *mut GtkHost, index : u32, keyval : int, shift : bool) : bool {
    unsafe {
        var hp = host
        var ew = host_extra_at(hp, index)
        if(ew == null || ew.area == null) { return false }
        host_dispatch_pending(hp)
        var _rd = host_extra_render(hp, ew)
        // Same deterministic host-path injection as the pointer helper above.
        var down = window::Event.make()
        down.kind = window::EVENT_KEY_DOWN
        down.key = keyval
        if(shift) { down.modifiers |= window::MOD_SHIFT }
        gtk_host_event_window(hp, &down, ew.id, false)
        if(keyval >= 32 && keyval < 127) {
            var ch = window::Event.make()
            ch.kind = window::EVENT_CHAR
            ch.key_char = keyval as uchar
            if(shift) { ch.modifiers |= window::MOD_SHIFT }
            gtk_host_event_window(hp, &ch, ew.id, false)
        }
        var up = window::Event.make()
        up.kind = window::EVENT_KEY_UP
        up.key = keyval
        if(shift) { up.modifiers |= window::MOD_SHIFT }
        gtk_host_event_window(hp, &up, ew.id, false)
        host_queue_draw(hp)
        return true
    }
}

public unsafe func gtk_host_extra_count(host : *mut GtkHost) : u32 {
    unsafe { if(host==null){return 0u32}; return host.extras.size() as u32 } // host boundary
}
public unsafe func gtk_host_extra_id(host : *mut GtkHost, index : u32) : WindowId {
    unsafe { var ew=host_extra_at(host,index); if(ew==null){return zeroed<WindowId>()}; return ew.id } // host boundary
}
public unsafe func gtk_host_extra_title(host : *mut GtkHost, index : u32) : string_view {
    unsafe { // host boundary
        var ew=host_extra_at(host,index)
        if(ew==null){return ""}
        var n=gtk_window_get_title(ew.widget as *mut window::GtkWindow)
        if(n==null){return ""}
        return unsafe(string_view.make_no_len(n))
    }
}
public unsafe func gtk_host_extra_mapped(host : *mut GtkHost, index : u32) : bool {
    unsafe { var ew=host_extra_at(host,index); if(ew==null||ew.area==null){return false}; return gtk_widget_get_mapped(ew.area) != 0 } // host boundary
}
public unsafe func gtk_host_extra_presents(host : *mut GtkHost) : u32 {
    unsafe { if(host==null){return 0u32}; return host.extra_presents } // host boundary
}
public unsafe func gtk_host_extra_destroyed(host : *mut GtkHost) : u32 {
    unsafe { if(host==null){return 0u32}; return host.extra_destroyed } // host boundary
}
// P3.6c per-window observability used by the real two-window tests. These read
// the extra's own caches/buffer, never the primary's.
public unsafe func gtk_host_extra_renders(host : *mut GtkHost, index : u32) : u32 {
    unsafe { var ew=host_extra_at(host,index); if(ew==null){return 0u32}; return ew.renders }
}
public unsafe func gtk_host_extra_presents_at(host : *mut GtkHost, index : u32) : u32 {
    unsafe { var ew=host_extra_at(host,index); if(ew==null){return 0u32}; return ew.presents }
}
public unsafe func gtk_host_extra_partial_presents(host : *mut GtkHost, index : u32) : u32 {
    unsafe { var ew=host_extra_at(host,index); if(ew==null){return 0u32}; return ew.partial_presents }
}
public unsafe func gtk_host_extra_full_presents(host : *mut GtkHost, index : u32) : u32 {
    unsafe { var ew=host_extra_at(host,index); if(ew==null){return 0u32}; return ew.full_presents }
}
public unsafe func gtk_host_extra_damage_count(host : *mut GtkHost, index : u32) : u32 {
    unsafe { var ew=host_extra_at(host,index); if(ew==null){return 0u32}; return ew.last_damage_count }
}
public unsafe func gtk_host_extra_damage_bounds(host : *mut GtkHost, index : u32) : Rect {
    unsafe { var ew=host_extra_at(host,index); if(ew==null){return Rect.zero()}; return ew.last_damage_bounds }
}
public unsafe func gtk_host_extra_a11y_mirrored(host : *mut GtkHost, index : u32) : u32 {
    unsafe { var ew=host_extra_at(host,index); if(ew==null){return 0u32}; return ew.a11y.mirrored }
}
// Count real ATK objects whose accessible name matches. This reads the mirrored
// widget's ATK name, not the app semantics tree.
public unsafe func gtk_host_extra_a11y_named(host : *mut GtkHost, index : u32, name : string_view) : u32 {
    unsafe {
        var ew = host_extra_at(host, index)
        if(ew == null) { return 0u32 }
        var n : u32 = 0u32
        var i : size_t = 0u
        while(i < ew.a11y.widgets.size()) {
            var rec = ew.a11y.widgets.get_ptr(i)[0]
            if(rec.widget != null) {
                var acc = gtk_widget_get_accessible(rec.widget)
                if(acc != null) {
                    var an = atk_object_get_name(acc)
                    if(an != null) {
                        var av = string_view.make_no_len(an)
                        if(av.equals_with_len(name.data(), name.size())) { n = n + 1u32 }
                    }
                }
            }
            i = i + 1u
        }
        return n
    }
}
public unsafe func gtk_host_primary_a11y_named(host : *mut GtkHost, name : string_view) : u32 {
    unsafe {
        if(host == null) { return 0u32 }
        var n : u32 = 0u32
        var i : size_t = 0u
        while(i < host.a11y.widgets.size()) {
            var rec = host.a11y.widgets.get_ptr(i)[0]
            if(rec.widget != null) {
                var acc = gtk_widget_get_accessible(rec.widget)
                if(acc != null) {
                    var an = atk_object_get_name(acc)
                    if(an != null) {
                        var av = string_view.make_no_len(an)
                        if(av.equals_with_len(name.data(), name.size())) { n = n + 1u32 }
                    }
                }
            }
            i = i + 1u
        }
        return n
    }
}
public unsafe func gtk_host_extra_pump(host : *mut GtkHost, index : u32) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        host_dispatch_pending(hp)
        var ew = host_extra_at(hp, index)
        if(ew != null) { var _r = host_extra_render(hp, ew) }
    }
}
// Present the pending per-extra damage through the production
// host_extra_present path to an offscreen cairo target. Tests use this to
// observe the partial-present counters without depending on a compositor
// expose of a zero-opacity hidden window.
public unsafe func gtk_host_extra_present_offscreen(host : *mut GtkHost, index : u32) : bool {
    unsafe {
        var hp = host
        var ew = host_extra_at(hp, index)
        if(ew == null || ew.width == 0u32 || ew.height == 0u32) { return false }
        var scratch = vector<u8>()
        scratch.resize((ew.width as size_t) * (ew.height as size_t) * 4u)
        var surface = cairo_image_surface_create_for_data(scratch.mutable_data() as *mut u8,
            CAIRO_FORMAT_ARGB32, ew.width as int, ew.height as int, (ew.width as int) * 4)
        if(surface == null) { return false }
        var cr = cairo_create(surface)
        if(cr == null) { cairo_surface_destroy(surface); return false }
        var r = host_extra_present(hp, ew, cr)
        cairo_destroy(cr)
        cairo_surface_destroy(surface)
        return r == 1
    }
}
public unsafe func gtk_host_extra_a11y_focus_key(host : *mut GtkHost, index : u32) : Key {
    unsafe {
        var ew = host_extra_at(host, index)
        if(ew == null) { return zeroed<Key>() }
        return headless_option_key(ew.state.focus_key, zeroed<Key>())
    }
}
// Visible per-window damage truth for tests/debug: sum of presented area.
public unsafe func gtk_host_extra_last_full_present(host : *mut GtkHost, index : u32) : bool {
    unsafe { var ew=host_extra_at(host,index); if(ew==null){return true}; return ew.present_full }
}
// Activate an extra-window semantic node by its stable test id. This is the
// same AT-SPI/mirror action path: it finds the real semantics node, then sends
// press/release through that window's state.
public unsafe func gtk_host_extra_activate_test_id(host : *mut GtkHost, index : u32, test_id : string_view) : bool {
    unsafe {
        var hp = host
        var ew = host_extra_at(hp, index)
        if(ew == null || !ew.state_ready) { return false }
        var i : size_t = 0u
        while(i < ew.a11y.tree.nodes.size()) {
            var n = ui_internal::semantics_node_at(&ew.a11y.tree, i as u32)
            if(n.test_id.equals_with_len(test_id.data(), test_id.size())) {
                var cx = n.bounds.x + n.bounds.w * 0.5f
                var cy = n.bounds.y + n.bounds.h * 0.5f
                host_activate_extra_at(hp, ew, cx, cy)
                return true
            }
            i = i + 1u
        }
        return false
    }
}
// Real scroll routed into the extra window's own tree/layout (for the
// per-window damage/partial-present test).
public unsafe func gtk_host_extra_scroll_test_id(host : *mut GtkHost, index : u32, test_id : string_view, dy : float) : bool {
    unsafe {
        var hp = host
        var ew = host_extra_at(hp, index)
        if(ew == null || !ew.state_ready) { return false }
        var i : size_t = 0u
        while(i < ew.a11y.tree.nodes.size()) {
            var n = ui_internal::semantics_node_at(&ew.a11y.tree, i as u32)
            if(n.test_id.equals_with_len(test_id.data(), test_id.size())) {
                host_bind_ctx_window(hp, &raw mut ew.state, ew.id)
                var cx = n.bounds.x + n.bounds.w * 0.5f
                var cy = n.bounds.y + n.bounds.h * 0.5f
                var e = headless_event_base(EventKind.Scroll, cx, cy,
                    Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false })
                e.window = ew.id
                e.scroll_dy = dy
                e.payload = Payload.Scroll(ScrollPayload { dx : 0.0f, dy : dy, phase : 1u8 })
                var r = hp.dispatch_fn(hp.app, &raw mut ew.state, &raw mut hp.ctx, &raw mut e)
                host_store_ctx_window(hp, &raw mut ew.state, ew.id)
                ew.state.dirty = true
                gtk_widget_queue_draw(ew.area)
                return r is Result.Ok
            }
            i = i + 1u
        }
        return false
    }
}
public unsafe func gtk_host_extra_a11y_has_test_id(host : *mut GtkHost, index : u32, test_id : string_view) : bool {
    unsafe {
        var ew = host_extra_at(host, index)
        if(ew == null || !ew.state_ready) { return false }
        var i : size_t = 0u
        while(i < ew.a11y.tree.nodes.size()) {
            var n = ui_internal::semantics_node_at(&ew.a11y.tree, i as u32)
            if(n.test_id.equals_with_len(test_id.data(), test_id.size())) { return true }
            i = i + 1u
        }
        return false
    }
}
// Real GTK toplevel count (GtkWindow objects in gtk_window_list_toplevels).
public func gtk_host_toplevel_count() : u32 {
    unsafe {
        var list = gtk_window_list_toplevels()
        if(list == null) { return 0u32 }
        var n = g_list_length(list)
        g_list_free(list)
        return n
    }
}
// Windows a user can actually see/map. Destroyed toplevels can linger in the
// GTK toplevel list briefly (GTK3/Wayland); mapped count is the honest frame
// count used by the P3.6a test.
public func gtk_host_mapped_toplevel_count() : u32 {
    unsafe {
        var list = gtk_window_list_toplevels()
        if(list == null) { return 0u32 }
        var n = g_list_length(list)
        var count : u32 = 0u32
        var i : u32 = 0u32
        while(i < n) {
            var w = g_list_nth_data(list, i)
            if(w != null && gtk_widget_get_mapped(w as *mut GtkWidget) != 0) { count = count + 1u32 }
            i = i + 1u32
        }
        g_list_free(list)
        return count
    }
}
public unsafe func gtk_host_extra_size(host : *mut GtkHost, index : u32) : Size {
    unsafe { // host boundary
        var ew=host_extra_at(host,index)
        if(ew==null || ew.area==null){return Size.new(0.0f,0.0f)}
        return Size.new(gtk_widget_get_allocated_width(ew.area) as float, gtk_widget_get_allocated_height(ew.area) as float)
    }
}
// P3.6c: compare the real per-window buffers without any screenshot protocol.
public unsafe func gtk_host_primary_pixel_hash(host : *mut GtkHost) : u64 {
    unsafe { if(host == null) { return 0u64 }; return headless_shot_hash(&host.state.buffer) }
}
public unsafe func gtk_host_extra_pixel_hash(host : *mut GtkHost, index : u32) : u64 {
    unsafe {
        var ew = host_extra_at(host, index)
        if(ew == null || !ew.state_ready) { return 0u64 }
        return headless_shot_hash(&ew.state.buffer)
    }
}
// App-owned resize path (same registry field the app would set).
public unsafe func gtk_host_set_window_size(host : *mut GtkHost, id : WindowId, w : float, h : float) : bool {
    unsafe {
        var hp = host
        if(hp == null) { return false }
        if(host_extra_for(hp, id) == null) { return false }
        hp.ctx.set_window_size(id, Size.new(w, h))
        hp.windows_dirty = true
        hp.state.dirty = true
        host_queue_draw(hp)
        return true
    }
}
// App path for a title change. Mutates the public registry entry; the native
// title is applied by the next host_sync_windows pass.
public unsafe func gtk_host_set_window_title(host : *mut GtkHost, id : WindowId, title : string_view) : bool {
    unsafe {
        var hp = host
        if(hp == null) { return false }
        if(host_extra_for(hp, id) == null) { return false }
        hp.ctx.set_window_title(id, title)
        hp.windows_dirty = true
        hp.state.dirty = true
        host_queue_draw(hp)
        return true
    }
}
// App path for a probe/automation close: exactly what the native delete-event
// handler does, without synthesizing a GTK event.
public unsafe func gtk_host_request_close_window(host : *mut GtkHost, id : WindowId) : bool {
    unsafe {
        var hp = host
        if(hp == null) { return false }
        var ew = host_extra_for(hp, id)
        if(ew == null) { return false }
        return host_request_extra_close(hp, ew)
    }
}

// P5.4c: real focus/raise for a live window. The registry focus flag changes
// through the same UiCtx path the native focus-in signal uses; extras are also
// presented (raised) through GTK.
public unsafe func gtk_host_focus_window(host : *mut GtkHost, id : WindowId) : bool {
    unsafe {
        var hp = host
        if(hp == null) { return false }
        if(id.equals_window(hp.primary)) {
            if(hp.handle != null) { window::gtk_window_present(hp.handle as *mut window::GtkWindow) }
            hp.ctx.focus_window(hp.primary)
            hp.focused = true
            hp.state.dirty = true
            hp.windows_dirty = true
            host_queue_draw(hp)
            return true
        }
        var ew = host_extra_for(hp, id)
        if(ew == null || ew.widget == null) { return false }
        window::gtk_window_present(ew.widget as *mut window::GtkWindow)
        hp.ime_bridge.focus_out()
        if(ew.ime_bridge.is_available()) { ew.ime_bridge.focus_in() }
        hp.ctx.focus_window(id)
        hp.focused = true
        hp.state.dirty = true
        hp.windows_dirty = true
        host_queue_draw(hp)
        return true
    }
}

@retained
func host_window_device_size(hp : *mut GtkHost, id : WindowId,
                             out_w : &mut u32, out_h : &mut u32) : bool {
    unsafe {
        if(hp == null) { return false }
        if(id.equals_window(hp.primary)) {
            *out_w = hp.width
            *out_h = hp.height
            return true
        }
        var ew = host_extra_for(hp, id)
        if(ew == null || ew.area == null) { return false }
        var aw = gtk_widget_get_allocated_width(ew.area)
        var ah = gtk_widget_get_allocated_height(ew.area)
        if(aw > 0 && ah > 0) {
            var s = hp.scale
            if(s <= 0.0f || s != s) { s = 1.0f }
            *out_w = ((aw as float) * s + 0.5f) as u32
            *out_h = ((ah as float) * s + 0.5f) as u32
            return true
        }
        var wsz = hp.ctx.window_size(id)
        if(wsz is Option.Some) {
            var Some(sz) = wsz else return false
            var s = hp.scale
            if(s <= 0.0f) { s = 1.0f }
            *out_w = (sz.width * s) as u32
            *out_h = (sz.height * s) as u32
            return *out_w > 0u32 && *out_h > 0u32
        }
        return false
    }
}

@retained
func gtk_debug_service_window_cmd(hp : *mut GtkHost) {
    unsafe {
        if(hp == null || hp.debug == null) { return }
        var cmd = hp.debug.take_window_cmd()
        switch(cmd) {
            Some(c) => {
                var id = WindowId.make(c.index, c.generation)
                if(c.kind == ui_debug::WIN_CMD_FOCUS) {
                    if(gtk_host_focus_window(hp, id)) {
                        hp.debug.window_cmd_done(c.seq, ui_debug::WIN_ST_OK, string_view(""), string_view(""))
                    } else {
                        hp.debug.window_cmd_done(c.seq, ui_debug::WIN_ST_NOT_FOUND,
                            string_view("NotFound"), string_view("window is not live"))
                    }
                } else if(c.kind == ui_debug::WIN_CMD_CLOSE) {
                    if(id.equals_window(hp.primary)) {
                        hp.debug.window_cmd_done(c.seq, ui_debug::WIN_ST_UNSUPPORTED,
                            string_view("Unsupported"), string_view("primary close quits the app"))
                    } else {
                        var ew = host_extra_for(hp, id)
                        if(ew != null && host_request_extra_close(hp, ew)) {
                            hp.debug.window_cmd_done(c.seq, ui_debug::WIN_ST_OK, string_view(""), string_view(""))
                        } else {
                            hp.debug.window_cmd_done(c.seq, ui_debug::WIN_ST_NOT_FOUND,
                                string_view("NotFound"), string_view("window is not live"))
                        }
                    }
                } else {
                    hp.debug.window_cmd_done(c.seq, ui_debug::WIN_ST_INVALID,
                        string_view("InvalidArgument"), string_view("unknown window command"))
                }
            }
            None() => { }
        }
    }
}

@retained
func gtk_debug_service_grabs(hp : *mut GtkHost) {
    unsafe {
        if(hp == null || hp.debug == null) { return }
        var target = zeroed<WindowId>()
        var has = hp.debug.grab_target_window(&mut target)
        if(!has || target.equals_window(hp.primary)) {
            hp.debug.service_grab(&hp.state.buffer, hp.state.frame.frame)
            return
        }
        var ew = host_extra_for(hp, target)
        if(ew == null || !ew.state_ready || !ew.state.buffer.valid()) {
            hp.debug.service_grab_error(ui_debug::ERR_NOT_FOUND, string_view("target window is not live"))
            return
        }
        // The extra buffer is already at its real device allocation, so this
        // copy is exact (no resampling of the primary frame).
        hp.debug.service_grab_window(&ew.state.buffer, ew.state.frame.frame, ew.width, ew.height)
    }
}

@retained
func gtk_debug_service_capture(hp : *mut GtkHost) {
    unsafe {
        if(hp == null || hp.debug == null) { return }
        var target = zeroed<WindowId>()
        var has = hp.debug.capture_target_window(&mut target)
        if(!has || target.equals_window(hp.primary)) {
            hp.debug.service_capture(&hp.state.buffer, hp.state.frame.frame)
            return
        }
        var ew = host_extra_for(hp, target)
        if(ew == null || !ew.state_ready || !ew.state.buffer.valid()) {
            hp.debug.capture_target_lost()
            return
        }
        hp.debug.service_capture_window(&ew.state.buffer, ew.state.frame.frame, ew.width, ew.height)
    }
}

// P3.6b: the native menu/dialog bridge needs the live per-run host without
// exposing the thread-local variable. Null outside run_gtk.
public func gtk_host_current() : *mut GtkHost {
    unsafe { return g_gtk_host as *mut GtkHost } // host boundary
}

public unsafe func gtk_host_area(host : *mut GtkHost) : *mut GtkWidget {
    unsafe { if(host==null){return null}; return host.area } // host boundary
}

// Top-level GtkWindow widget, for dialogs that expect a transient parent.
public unsafe func gtk_host_window(host : *mut GtkHost) : *mut GtkWidget {
    unsafe { if(host==null){return null}; return host.handle } // host boundary
}

// Enqueue an EventKind.Command exactly like the GTK input dispatch path. A
// native menu activation is a real command source; it is not a second widget
// routing path. The event is drained by host_dispatch_pending on the next draw.
@retained
public unsafe func gtk_host_enqueue_command(host : *mut GtkHost, command : CommandId) {
    unsafe {
        var hp = host
        if(hp == null || !command.is_valid()) { return }
        var e = headless_event_base(EventKind.Command, 0.0f, 0.0f,
            Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false })
        e.payload = Payload.Command(CommandPayload { id : command, value : 0.0f, has_value : false })
        gtk_debug_record_ui(hp, &e)
        hp.pending.push(e)
        hp.state.dirty = true
        host_queue_draw(hp)
    }
}

// P3.8: an AT-SPI action is a real input source. Find the mirrored node, inject
// a click at its center through the same host event queue, and let the normal
// press/release hit-test, focus and command dispatch run. No app callback is
// called directly and no command is fabricated.
@retained
public unsafe func gtk_host_activate_semantic(host : *mut GtkHost, node_id : NodeId) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        var i : size_t = 0u
        while(i < hp.a11y.widgets.size()) {
            var rec = hp.a11y.widgets.get_ptr(i)[0]
            // Node generations are reissued on each view rebuild; the arena
            // index is the stable positional identity for the mirror.
            if(rec.node.index() == node_id.index()) {
                var cx = rec.bounds.x + rec.bounds.w * 0.5f
                var cy = rec.bounds.y + rec.bounds.h * 0.5f
                // Dispatch at the logical semantic center through the same
                // headless event path; headless_dispatch_event converts the
                // local point to device space for hit testing.
                var dx = cx
                var dy = cy
                var mods = Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false }
                var down = headless_event_base(EventKind.Press, dx, dy, mods)
                down.pointer_button = 1u8
                down.payload = Payload.Pointer(PointerPayload {
                    button : 1u8, press_count : 1u8, pointer_kind : 1u8,
                    pressure : 1.0f, tilt_x : 0.0f, tilt_y : 0.0f
                })
                var _dr = hp.dispatch_fn(hp.app, &raw mut hp.state, &raw mut hp.ctx, &raw mut down)
                var up = headless_event_base(EventKind.Release, dx, dy, mods)
                up.pointer_button = 1u8
                up.payload = Payload.Pointer(PointerPayload {
                    button : 1u8, press_count : 1u8, pointer_kind : 1u8,
                    pressure : 1.0f, tilt_x : 0.0f, tilt_y : 0.0f
                })
                var _ur = hp.dispatch_fn(hp.app, &raw mut hp.state, &raw mut hp.ctx, &raw mut up)
                hp.state.dirty = true
                host_queue_draw(hp)
                return
            }
            i = i + 1u
        }
    }
}

func host_error_view(host : *mut GtkHost) {
    unsafe {
        var hp = host
        ui_internal::reset_view_builder(&mut hp.state.builder)
        var root = ui_internal::view_root(&hp.state.builder)
        hp.state.builder.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var card = hp.state.builder.column(key("__gtk_error"), Style.new().width(Dim.Px(300.0f)).height(Dim.Px(120.0f)).background(ColorToken.SurfaceRaised).border(Border { width : 2.0f, color : ColorToken.Danger }).radius(Radius.MD))
        hp.state.builder.child(root, card)
    }
}

@retained
func host_dispatch_pending(host : *mut GtkHost) {
    unsafe {
        var hp = host
        if(hp.pending.size() == 0u32) { return }
        var i : size_t = 0u
        while(i < hp.pending.size()) {
            var ev = unsafe(*hp.pending.get_ptr(i))
            var w = ev.window
            var st = host_window_state(hp, w)
            if(st == null) { w = hp.primary; st = &raw mut hp.state; ev.window = w }
            // This Frame is being delivered now; a request made during its
            // update is a new one, not a coalesce into itself.
            if(ev.kind == EventKind.Frame) { st.frame_queued = false }
            host_bind_ctx_window(hp, st, w)
            var r = hp.dispatch_fn(hp.app, st, &raw mut hp.ctx, &raw mut ev)
            host_store_ctx_window(hp, st, w)
            // A request made by this update survives the render's dirty
            // recomputation and keeps this window scheduled for one more
            // frame. Several requests before that frame coalesce.
            if(ui_ctx_take_frame_request(&mut hp.ctx)) {
                if(!st.frame_queued) { st.frame_requested = true }
                st.dirty = true
                if(w.equals_window(hp.primary)) { host_queue_draw(hp) }
                else {
                    var rew = host_extra_for(hp, w)
                    if(rew != null && rew.area != null) { gtk_widget_queue_draw(rew.area) }
                }
            }
            i = i + 1u
            if(r is Result.Err) {
                hp.state.last_error = Option.Some<UiError>(result_error_unit(r, UiError.make(ErrorCode.Internal, "dispatch corrupt")))
                break
            }
        }
        // Remove only the consumed prefix (including the failed event). Events
        // queued while dispatching and events after an error stay pending for
        // the next drain instead of being dropped by an unconditional clear.
        if(i >= hp.pending.size()) {
            hp.pending.clear()
            host_free_pending_text(hp)
        } else {
            var removed : size_t = 0u
            while(removed < i) { hp.pending.remove(0u); removed = removed + 1u }
        }
        // Leave the shared UiCtx bound to the primary between event batches.
        host_bind_ctx_window(hp, &raw mut hp.state, hp.primary)
        // Any update may have opened/closed/renamed/resized a WindowId. The
        // registry diff is applied once per rendered frame by host_sync_windows.
        hp.windows_dirty = true
        var reported = ui_ctx_reported(&mut hp.ctx)
        if(reported.is_some()) { hp.state.last_error = reported }
        if(ui_ctx_quit(&hp.ctx)) { hp.quit_requested = true }
        hp.state.theme = ui_ctx_theme(&hp.ctx)
        hp.state.frame.text_scale = hp.ctx.text_scale()
        if(hp.state.error_active) { hp.state.focus_key = Option.Some<Key>(headless_error_retry_key()) }
        if(hp.state.dirty) { host_queue_draw(hp) }
    }
}

@retained
func host_render(host : *mut GtkHost) : bool {
    unsafe {
        var hp = host
        if(!hp.state.dirty) { return false }
        var create_extras_after = false
        var _inspector_refresh = gtk_inspector_refresh(hp)
        var inspector_on = hp.debug != null && hp.inspector.enabled
        var render_start = clock()
        var aw = gtk_widget_get_allocated_width(hp.area)
        var ah = gtk_widget_get_allocated_height(hp.area)
        if(aw <= 0 || ah <= 0) { return false }
        // GTK allocates widgets in logical pixels; the render buffer and
        // display commands are in physical pixels (logical * scale).
        var pscale = hp.scale
        if(pscale <= 0.0f || pscale != pscale) { pscale = 1.0f }
        var w = ((aw as float) * pscale + 0.5f) as u32
        var h = ((ah as float) * pscale + 0.5f) as u32
        if(w == 0u32) { w = 1u32 }
        if(h == 0u32) { h = 1u32 }
        if(w != hp.width || h != hp.height) { host_reset(hp, w, h) }
        hp.state.frame.window = hp.primary
        hp.state.frame.frame = hp.frames as u64
        hp.state.frame.viewport = hp.state.viewport
        hp.state.frame.focused = hp.focused
        if(hp.options.fixed_time) { hp.state.frame.now_ms = 0.0 } else { hp.state.frame.now_ms = hp.clock_ms }
        host_bind_ctx_window(hp, &raw mut hp.state, hp.primary)
        var ctext=ui_internal::text_context_from_set(&raw mut hp.state.font_set); ctext.set_shaper(hp.options.shaper)
        ui_ctx_update(&mut hp.ctx, hp.state.frame, hp.state.viewport, ctext, hp.state.stats)
        if(!hp.started) {
            var sr = hp.start_fn(hp.app, &hp.state.frame as *FrameInfo, &mut hp.ctx as *mut UiCtx)
            if(sr is Result.Err) {
                hp.state.last_error = Option.Some<UiError>(result_error_unit(sr, UiError.make(ErrorCode.Internal, "on_start corrupt")))
            } else {
                hp.state.theme = ui_ctx_theme(&hp.ctx)
                hp.state.focus_key = ui_ctx_focus(&hp.ctx)
            }
            if(ui_ctx_take_frame_request(&mut hp.ctx)) { hp.state.frame_requested = true }
            hp.started = true
            // on_start may have opened extra WindowIds. Create their native
            // toplevels after this primary frame is fully built, but before the
            // frame is published, so a client waiting for the first frame sees
            // the complete live window set.
            hp.windows_dirty = true
            create_extras_after = true
        }
        if(hp.renders > 0u32) { host_dispatch_pending(hp) }
        // Pending input may have targeted an extra window; restore the primary
        // binding before reading the shared UiCtx back into this frame.
        host_bind_ctx_window(hp, &raw mut hp.state, hp.primary)
        var reported = ui_ctx_reported(&mut hp.ctx)
        if(reported.is_some()) { hp.state.last_error = reported }
        if(ui_ctx_quit(&hp.ctx)) { hp.quit_requested = true }
        hp.state.theme = ui_ctx_theme(&hp.ctx)
        hp.state.focus_key = ui_ctx_focus(&hp.ctx)
        hp.state.frame.text_scale = hp.ctx.text_scale()
        hp.state.builder.frame_data = hp.state.frame
        hp.state.builder.viewport_data = hp.state.viewport
        hp.state.builder.text_ctx = &raw mut hp.state.layout_ctx.text
        ui_internal::reset_view_builder(&mut hp.state.builder)
        if(hp.state.last_error.is_some()) {
            host_error_view(hp)
        } else {
            var vr = hp.view_fn(hp.app, &hp.state.frame as *FrameInfo, &mut hp.state.builder as *mut ViewBuilder)
            if(vr is Result.Err) {
                hp.state.last_error = Option.Some<UiError>(result_error_node(vr, UiError.make(ErrorCode.Internal, "view corrupt")))
                host_error_view(hp)
            } else {
                var root = result_node(vr, zeroed<NodeId>())
                if(root.is_valid() && hp.scale != 1.0f) { hp.state.builder.transform(root, Transform2D.scale(hp.scale,hp.scale)) }
                if(!root.is_valid() || ui_internal::view_diagnostic_count(&hp.state.builder) != 0u32) {
                    hp.state.last_error = Option.Some<UiError>(UiError.make(ErrorCode.Layout, "view rejected"))
                    host_error_view(hp)
                } else {
                    var be = ui_internal::view_first_error(&hp.state.builder)
                    if(be.is_some()) {
                        hp.state.last_error = be
                        host_error_view(hp)
                    }
                }
            }
        }
        var rec = ui_internal::reconcile(&mut hp.state.retained, &hp.state.builder)
        if(rec is Result.Err) {
            hp.state.last_error = Option.Some<UiError>(result_error_reconcile(rec, UiError.make(ErrorCode.Internal, "reconcile corrupt")))
            host_error_view(hp)
            var rec2 = ui_internal::reconcile(&mut hp.state.retained, &hp.state.builder)
            if(rec2 is Result.Err) { return false }
        }
        hp.state.display.focus_key = hp.state.focus_key
        hp.state.display.hover_key = hp.state.hover_key
        hp.state.display.pressed_key = hp.state.pressed_key
        hp.state.display.anim_now = hp.state.frame.now_ms
        hp.state.display.anim_reduced = hp.options.reduced_motion
        hp.state.display.theme_mode = hp.state.frame.theme
        var build_us = (clock() - render_start) as double
        var layout_start = clock()
        ui_internal::animation_prepare_layout(&mut hp.state.display.anim, &mut hp.state.builder, &hp.state.layout, &hp.state.theme)
        var _ls = ui_internal::layout_run(&mut hp.state.layout, &hp.state.builder, &hp.state.layout_ctx, &hp.state.theme)
        if(ui_internal::layout_warning_count(&hp.state.layout) != 0u32) {
            hp.state.last_error = Option.Some<UiError>(UiError.make(ErrorCode.Layout, "layout warning"))
            host_error_view(hp)
            _ls = ui_internal::layout_run(&mut hp.state.layout, &hp.state.builder, &hp.state.layout_ctx, &hp.state.theme)
        }
        var layout_us = (clock() - layout_start) as double
        var paint_start = clock()
        // P3.8: semantic tree is layout-derived; build it once per dirty frame
        // and mirror only when its signature changes.
        ui_internal::semantics_build_into(&mut hp.a11y.tree, &hp.state.builder, &hp.state.layout,
            &hp.state.theme, hp.state.viewport.size, hp.state.focus_key)
        gtk_a11y_sync(hp)
        // P5.1: consume a queued highlight against this frame's exact tree
        // before rasterisation, so the live frame and any screenshot agree.
        var highlight_on = false
        if(hp.debug != null) {
            highlight_on = hp.debug.highlight_prepare(&hp.a11y.tree, hp.state.frame.frame)
        }
        var _commands = ui_internal::display_build(&mut hp.state.display, &hp.state.builder, &hp.state.layout, &hp.state.theme, &hp.state.layout_ctx.text, Size.new(hp.width as float, hp.height as float))
        hp.ctx.render_edit_overlay(&raw mut hp.state.display, &hp.state.builder, &hp.state.layout, &hp.state.layout_ctx.text, &hp.state.theme, hp.state.frame.now_ms, hp.options.reduced_motion)
        var ui_before_cmds = hp.state.display.list.commands.size() as u32
        var paint_err = hp.canvas_paint_fn(hp.app, &raw mut hp.state, hp.scale, ui_before_cmds)
        if(paint_err.is_some()) {
            hp.state.last_error = paint_err
            host_error_view(hp)
            var _ls2 = ui_internal::layout_run(&mut hp.state.layout, &hp.state.builder, &hp.state.layout_ctx, &hp.state.theme)
            var _c2 = ui_internal::display_build(&mut hp.state.display, &hp.state.builder, &hp.state.layout, &hp.state.theme, &hp.state.layout_ctx.text, Size.new(hp.width as float, hp.height as float))
            hp.ctx.render_edit_overlay(&raw mut hp.state.display, &hp.state.builder, &hp.state.layout, &hp.state.layout_ctx.text, &hp.state.theme, hp.state.frame.now_ms, hp.options.reduced_motion)
            hp.state.display.canvas_ranges.clear()
            hp.state.display.canvas_paint_keys.clear()
        }
        // The live inspector is composited over a freshly rasterised underlay.
        // Force the full path while it is enabled so old overlay pixels cannot
        // ghost outside the damaged region; the overlay cost stays bounded by
        // the inspector layers themselves.
        var force_full = hp.force_full_present || unsafe(g_gtk_force_full) || !hp.bgra_ready || inspector_on || highlight_on
        var dn = ui_internal::damage_update(&hp.state.display, &mut hp.damage,
            Size.new(hp.width as float, hp.height as float), hp.state.frame.theme,
            hp.state.frame.text_scale, force_full)
        hp.present_damage.clear()
        hp.last_damage_bounds = Rect.zero()
        var raster = ui_internal::Rasterizer.new_with_atlas_cache(&raw mut hp.state.buffer, &raw mut hp.state.display.atlas, &raw mut hp.state.display.list.mask_cache)
        if(ui_internal::damage_is_full(&hp.damage)) {
            var _rs = raster.render(&hp.state.display.list)
            hp.present_full = true
            hp.present_damage.push(Rect.new(0.0f, 0.0f, hp.width as float, hp.height as float))
            hp.state.stats.tiles_painted = ((hp.width + 63u32) / 64u32) * ((hp.height + 63u32) / 64u32)
            hp.state.stats.paint_bytes = (hp.width as u64) * (hp.height as u64) * 4u64
            hp.state.stats.scroll_blit_bytes = 0u64
        } else if(dn > 0u32) {
            if(ui_internal::damage_is_scrolled(&hp.damage)) {
                ui_internal::raster_scroll_blit(&raw mut hp.state.buffer,
                    ui_internal::damage_scroll_region(&hp.damage),
                    ui_internal::damage_scroll_dx(&hp.damage),
                    ui_internal::damage_scroll_dy(&hp.damage))
            }
            var rl = vector<Rect>()
            var ri : u32 = 0u32
            while(ri < ui_internal::damage_raster_count(&hp.damage)) {
                rl.push(ui_internal::damage_raster_rect(&hp.damage, ri)); ri = ri + 1u32
            }
            var _rs = raster.render_damage(&hp.state.display.list, rl.as_span(), 64u32)
            hp.present_full = false
            var pi : u32 = 0u32
            while(pi < ui_internal::damage_present_count(&hp.damage)) {
                var pr = ui_internal::damage_present_rect(&hp.damage, pi)
                hp.present_damage.push(pr)
                hp.last_damage_bounds = hp.last_damage_bounds.union(pr)
                pi = pi + 1u32
            }
            var tiles : u32 = 0u32
            var paint_bytes : u64 = 0u64
            var ti : size_t = 0u
            while(ti < rl.size()) {
                var tr = unsafe(rl.data()[ti])
                tiles = tiles + (((tr.w as u32) + 63u32) / 64u32) * (((tr.h as u32) + 63u32) / 64u32)
                paint_bytes = paint_bytes + (tr.w as u64) * (tr.h as u64) * 4u64
                ti = ti + 1u
            }
            hp.state.stats.tiles_painted = tiles
            hp.state.stats.paint_bytes = paint_bytes
            var sblit : u64 = 0u64
            if(ui_internal::damage_is_scrolled(&hp.damage)) { sblit = (ui_internal::damage_scroll_region(&hp.damage).area() as u64) * 4u64 }
            hp.state.stats.scroll_blit_bytes = sblit
        } else {
            hp.present_full = false
            hp.state.stats.tiles_painted = 0u32
            hp.state.stats.paint_bytes = 0u64
            hp.state.stats.scroll_blit_bytes = 0u64
        }
        hp.last_damage_count = hp.present_damage.size() as u32
        hp.last_scrolled = ui_internal::damage_is_scrolled(&hp.damage)
        hp.state.stats.commands = ui_internal::display_command_count(&hp.state.display)
        var frep : u32 = 0u32
        if(hp.present_full) { frep = 1u32 }
        hp.state.stats.full_repaints = frep
        hp.state.stats.frame = hp.frames as u64
        hp.state.stats.renderer = hp.state.frame.renderer
        hp.state.stats.gpu_backend = hp.state.frame.gpu_backend
        hp.state.stats.build_us = build_us
        hp.state.stats.layout_us = layout_us
        if(inspector_on) {
            // Real achieved fps from this frame's measured build/layout/paint
            // work (the same numbers perf.stats exposes), and real layout /
            // semantics / damage data from the live frame.
            var live_us = build_us + layout_us + ((clock() - paint_start) as double)
            var live_fps = 0.0
            if(live_us > 0.0) { live_fps = 1000000.0 / live_us }
            var _drawn = hp.debug.render_live(&mut hp.state.buffer, &hp.a11y.tree, &hp.state.layout,
                &hp.state.theme, hp.present_damage.as_span(), hp.scale, hp.state.frame.frame,
                live_fps)
            if(_drawn) {
                hp.present_full = true
                hp.present_damage.clear()
                hp.present_damage.push(Rect.new(0.0f, 0.0f, hp.width as float, hp.height as float))
                hp.last_damage_bounds = Rect.new(0.0f, 0.0f, hp.width as float, hp.height as float)
                hp.last_damage_count = 1u32
            }
        }
        // P5.1: draw the real live highlight after the underlay (and inspector,
        // when enabled) so it is visible in the presented frame and screenshots.
        var highlight_drawn = false
        if(hp.debug != null) {
            highlight_drawn = hp.debug.highlight_draw(&mut hp.state.buffer, &hp.a11y.tree,
                hp.scale, hp.state.frame.frame)
        }
        if(highlight_on || highlight_drawn) {
            hp.present_full = true
            hp.present_damage.clear()
            hp.present_damage.push(Rect.new(0.0f, 0.0f, hp.width as float, hp.height as float))
            hp.last_damage_bounds = Rect.new(0.0f, 0.0f, hp.width as float, hp.height as float)
            hp.last_damage_count = 1u32
        }
        hp.state.stats.paint_us = (clock() - paint_start) as double
        hp.state.stats.nodes = ui_internal::view_node_count(&hp.state.builder)
        hp.state.stats.visited = hp.state.stats.nodes
        hp.state.stats.layout_nodes = ui_internal::layout_node_count(&hp.state.layout)
        hp.state.stats.glyphs = ui_internal::display_glyph_count(&hp.state.display)
        hp.last_full_present = hp.present_full
        hp.force_full_present = false
        hp.frames = hp.frames + 1u32
        hp.renders = hp.renders + 1u32
        if(!hp.options.fixed_time && !hp.clock_paused) {
            hp.clock_ms = hp.clock_ms + 16.0 * hp.clock_rate
        }
        if(hp.pending.size() > 0u32 && hp.renders == 1u32) { host_dispatch_pending(hp) }
        if(ui_ctx_take_frame_request(&mut hp.ctx) && !hp.state.frame_queued) { hp.state.frame_requested = true }
        host_enqueue_requested_frame(hp, &raw mut hp.state, hp.primary)
        hp.state.dirty = hp.state.frame_queued || hp.state.frame_requested || (hp.state.display.anim.active() && !hp.clock_paused)
        if(hp.state.frame_queued || hp.state.frame_requested) { host_queue_draw(hp) }
        hp.damage_rect = hp.last_damage_bounds
        // Apply registry changes from a timeout, never from this draw callback.
        if(create_extras_after && !hp.in_extra_draw) {
            // Initial on_start extras are created in this frame, after all
            // primary state/tree work, so the first published frame sees them.
            host_sync_windows(hp)
        } else if(!hp.in_extra_draw && hp.windows_dirty) {
            host_schedule_sync(hp)
        }
        return true
    }
}

@retained
func host_present(host : *mut GtkHost, cr : *mut cairo_t) : int {
    unsafe {
        var hp = host
        // GTK3/Wayland may give us a cleared back buffer for every draw.
        // Partial damage is still tracked for stats, but the visible window is
        // always presented as a complete frame so pointer motion cannot clear
        // everything outside a tiny damage rectangle.
        var full = true
        cairo_reset_clip(cr)
        // The framebuffer is physical pixels, while GTK's cairo context is in
        // logical widget coordinates. Scale the presentation so one buffer
        // pixel maps to one device pixel instead of being cropped/blurred.
        var paw = gtk_widget_get_allocated_width(hp.area)
        var pah = gtk_widget_get_allocated_height(hp.area)
        var sx = 1.0
        var sy = 1.0
        if(paw > 0 && pah > 0 && hp.width > 0u32 && hp.height > 0u32) {
            sx = (paw as double) / (hp.width as double)
            sy = (pah as double) / (hp.height as double)
        }
        cairo_save(cr)
        cairo_scale(cr, sx, sy)
        var present_start = clock()
        hp.last_full_present = full
        // Live GTK presentation can feed the RGBA framebuffer straight to
        // cairo through a GdkPixbuf. cairo converts it with optimized code and
        // avoids the per-pixel BGRA conversion loop in Chemical on every frame.
        var want_png = (!hp.saved_first && hp.plan.first_png.size() > 0u) ||
            (hp.click_seen && !hp.saved_click && hp.plan.click_png.size() > 0u) ||
            (hp.resize_seen && !hp.saved_resize && hp.plan.resize_png.size() > 0u)
        if(full && !want_png && hp.state.buffer.pixels.size() > 0u) {
            var pbuf = gdk_pixbuf_new_rgba(hp.state.buffer.pixels.mutable_data() as *mut u8,
                hp.width as int, hp.height as int, (hp.width as int) * 4)
            if(pbuf != null) {
                gdk_cairo_set_source_pixbuf(cr, pbuf, 0.0, 0.0)
                cairo_pattern_set_filter(cairo_get_source(cr), CAIRO_FILTER_NEAREST)
                cairo_paint(cr)
                cairo_restore(cr)
                g_object_unref(pbuf)
                hp.presents = hp.presents + 1u32
                hp.full_presents = hp.full_presents + 1u32
                hp.pixels_converted = (hp.width as u64) * (hp.height as u64)
                hp.pixels_painted = hp.pixels_converted
                hp.bgra_ready = true
                hp.present_full = false
                hp.repair_present = false
                hp.state.stats.present_us = (clock() - present_start) as double
                return 1
            }
        }
        var converted : u64 = 0u64
        var painted : u64 = 0u64
        if(full) {
            var fa = vector<Rect>()
            fa.push(Rect.new(0.0f, 0.0f, hp.width as float, hp.height as float))
            converted = ui_internal::raster_present_convert(&hp.state.buffer,
                hp.bgra.mutable_data() as *mut u8, hp.width * 4u32, fa.as_span())
            painted = (hp.width as u64) * (hp.height as u64)
        } else {
            converted = ui_internal::raster_present_convert(&hp.state.buffer,
                hp.bgra.mutable_data() as *mut u8, hp.width * 4u32, hp.present_damage.as_span())
            var pi : size_t = 0u
            while(pi < hp.present_damage.size()) {
                var dr = unsafe(hp.present_damage.data()[pi])
                painted = painted + (dr.w as u64) * (dr.h as u64)
                pi = pi + 1u
            }
        }
        var surface = cairo_image_surface_create_for_data(hp.bgra.mutable_data() as *mut u8, CAIRO_FORMAT_ARGB32, hp.width as int, hp.height as int, (hp.width as int) * 4)
        if(surface == null) { return 1 }
        cairo_set_source_surface(cr, surface, 0.0, 0.0)
        cairo_pattern_set_filter(cairo_get_source(cr), CAIRO_FILTER_NEAREST)
        if(full) {
            cairo_paint(cr)
        } else {
            cairo_save(cr)
            var ri : size_t = 0u
            while(ri < hp.present_damage.size()) {
                var dr = unsafe(hp.present_damage.data()[ri])
                cairo_rectangle(cr, dr.x as double, dr.y as double, dr.w as double, dr.h as double)
                ri = ri + 1u
            }
            cairo_clip(cr)
            cairo_paint(cr)
            cairo_restore(cr)
        }
        cairo_restore(cr)
        cairo_surface_flush(surface)
        if(!hp.saved_first && hp.plan.first_png.size() > 0u) {
            cairo_surface_write_to_png(surface, hp.first_path.data())
            hp.saved_first = true
        }
        if(hp.click_seen && !hp.saved_click && hp.plan.click_png.size() > 0u) {
            cairo_surface_write_to_png(surface, hp.click_path.data())
            hp.saved_click = true
        }
        if(hp.resize_seen && !hp.saved_resize && hp.plan.resize_png.size() > 0u) {
            cairo_surface_write_to_png(surface, hp.resize_path.data())
            hp.saved_resize = true
        }
        cairo_surface_destroy(surface)
        hp.presents = hp.presents + 1u32
        if(full) { hp.full_presents = hp.full_presents + 1u32 } else { hp.partial_presents = hp.partial_presents + 1u32 }
        hp.pixels_converted = converted
        hp.pixels_painted = painted
        hp.bgra_ready = true
        hp.present_full = false
        hp.repair_present = false
        hp.state.stats.present_us = (clock() - present_start) as double
        return 1
    }
}

@retained
public unsafe func gtk_draw_cb(widget : *mut GtkWidget, cr : *mut cairo_t, data : *mut void) : int where A : Application {
    unsafe {
        var host = data as *mut GtkHost
        if(host == null || cr == null) { return 1 }
        var hp = host
        var self_draw = hp.self_draw
        hp.self_draw = false
        var rendered = host_render(host)
        if(!rendered) { hp.present_damage.clear(); hp.last_damage_count = 0u32 }
        hp.repair_present = !self_draw
        if(hp.state.display.anim.active() && !hp.anim_scheduled && !hp.clock_paused) {
            hp.anim_scheduled = true
            hp.anim_timer_id = window::raw::g_timeout_add(16u32, gtk_anim_timer as *mut void, host as *mut void)
            if(hp.anim_timer_id == 0u32) { hp.anim_scheduled = false }
        }
        var _p = host_present(host, cr)
        gtk_debug_note_errors(hp)
        gtk_debug_publish(hp)
        if(hp.first_present_us == 0.0) {
            hp.first_present_us = (clock() - hp.start_clock) as double / 1000.0
            hp.first_present_clock = clock()
            hp.first_pss_kb = pss_kb()
        }
        if(hp.quit_requested) { window::raw::window_quit() }
        if(hp.options.max_frames > 0u32 && hp.frames >= hp.options.max_frames) { window::raw::window_quit() }
        return 1
    }
}

// P3.5: stable text storage for a dispatched TextInput. Each queued event
// keeps its heap-owned chunk alive until host_dispatch_pending drains it.
@retained
public unsafe func host_free_pending_text(hp : *mut GtkHost) {
    unsafe {
        if(hp == null) { return }
        hp.pending_text.clear()
    }
}

@retained
func host_store_pending_text_ptr(hp : *mut GtkHost, view : string_view) : *char {
    unsafe {
        var chunk = string()
        chunk.reserve(64u)
        chunk.append_view(&view)
        hp.pending_text.push(chunk)
        var last = hp.pending_text.size() - 1u
        var stored = hp.pending_text.get_ptr(last)
        return stored.data()
    }
}

@retained
func host_enqueue_text_window(host : *mut GtkHost, text : string_view, mods : Modifiers, window : WindowId) {
    unsafe {
        var hp = host
        if(hp == null || text.size() == 0u) { return }
        if(hp.debug != null) {
            var re = headless_event_base(EventKind.TextInput, 0.0f, 0.0f, mods)
            re.window = window
            re.text_value = text
            re.payload = Payload.Text(TextPayload { text : text })
            gtk_debug_record_ui(hp, &re)
        }
        // A committed IME string may exceed one chunk. Split it into ordered
        // TextInput events at UTF-8 code-point boundaries rather than cutting a
        // multi-byte sequence or reusing a fixed ring of slots.
        var off : size_t = 0u
        var text_chunks_need = hp.pending_text.size() + (text.size() / 64u) + 1u
        hp.pending_text.reserve(text_chunks_need)
        while(off < text.size()) {
            var n : size_t = 64u
            var remaining = text.size() - off
            if(n > remaining) { n = remaining }
            while(off + n < text.size() && n > 1u) {
                var next = unsafe(text.data()[off + n]) as u8
                if((next & 0xC0u8) != 0x80u8) { break }
                n = n - 1u
            }
            var sv = unsafe(string_view(text.data() + off, n))
            var stored_ptr = host_store_pending_text_ptr(hp, sv)
            if(stored_ptr == null) { break }
            var view = unsafe(string_view(stored_ptr, n))
            var e = headless_event_base(EventKind.TextInput, 0.0f, 0.0f, mods)
            e.window = window
            e.text_value = view
            e.payload = Payload.Text(TextPayload { text : view })
            hp.pending.push(e)
            off = off + n
        }
        var st = host_window_state(hp, window)
        if(st != null) { st.dirty = true } else { hp.state.dirty = true }
        if(window.equals_window(hp.primary)) { host_queue_draw(hp) }
        else {
            var ew = host_extra_for(hp, window)
            if(ew != null && ew.area != null) { gtk_widget_queue_draw(ew.area) }
        }
    }
}

func host_enqueue_text(host : *mut GtkHost, text : string_view, mods : Modifiers) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        host_enqueue_text_window(hp, text, mods, hp.primary)
    }
}

// Apply any pending commit and preedit state collected by the IMContext. Called
// after filter_key and at the start of every other host event so a commit is
// never dropped between key callbacks. Commit is applied before the preedit
// generation check: GTK emits preedit-changed/preedit-end before commit, and
// cancelling first would lose the composition's replace range.
@retained
public unsafe func gtk_host_drain_ime(host : *mut GtkHost) {
    unsafe {
        var hp = host
        if(hp == null || !hp.ime_bridge.is_available()) { return }
        var changed = false
        if(hp.ime_bridge.has_commit()) {
            var text = hp.ime_bridge.take_commit()
            if(text.size() > 0u) {
                if(hp.ctx.ime_is_active()) {
                    var r = hp.ctx.ime_commit_text(text.to_view())
                    if(r is Result.Ok) { changed = true }
                } else {
                    // No edit model: preserve ordinary text input by emitting
                    // the normal TextInput event instead of dropping the commit.
                    host_enqueue_text(hp, text.to_view(), Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false })
                    changed = true
                }
                hp.ime_committed = hp.ime_committed + 1u32
            }
        }
        // Count real preedit-changed signals, not just the final string. GTK can
        // emit preedit-end/commit before this drain point; generation alone then
        // looks empty and under-counts a composition that did happen.
        var pe = hp.ime_bridge.preedit_events()
        if(pe != hp.ime_seen_preedit_events) {
            var delta = pe - hp.ime_seen_preedit_events
            hp.ime_seen_preedit_events = pe
            hp.ime_seen_preedit = hp.ime_bridge.preedit_generation()
            var pv = hp.ime_bridge.preedit()
            if(hp.ctx.ime_is_active()) {
                if(pv.size() > 0u) {
                    var r = hp.ctx.ime_preedit_text(pv, hp.ime_bridge.preedit_cursor())
                    if(r is Result.Ok) { changed = true }
                } else {
                    var _ = hp.ctx.ime_cancel_text()
                    changed = true
                }
                if(delta == 0u32) { delta = 1u32 }
                hp.ime_preedits = hp.ime_preedits + delta
            }
        }
        // Candidate-window placement: only when the app provided a candidate
        // rect for the active composition. Caret-derived placement is P3.5
        // follow-up; we never invent a coordinate.
        var cand = hp.ctx.ime_candidate_rect()
        if(cand is Option.Some) {
            var Some(cr) = cand else return
            hp.ime_bridge.set_cursor(cr)
        }
        if(changed) {
            // IME mutations happen outside the normal event path. Notify the
            // app with an empty TextInput so its normal controlled-field sync
            // runs (cached text updates) without inserting a second copy.
            if(hp.ctx.ime_is_active()) {
                var ne = headless_event_base(EventKind.TextInput, 0.0f, 0.0f, Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false })
                hp.pending.push(ne)
            }
            hp.state.dirty = true; host_queue_draw(hp)
        }
    }
}

// Raw key entry used by the window callback and by deterministic host tests.
// The raw pointer is only valid for the duration of this function.
@retained
public unsafe func gtk_host_raw_key(host : *mut GtkHost, kind : int, raw : *mut void) : bool {
    unsafe {
        var hp = host
        if(hp == null || raw == null) { return false }
        if(gtk_inspector_raw_key(hp, kind, raw)) { return true }
        if(!hp.ime_bridge.is_available()) { return false }
        var cand = hp.ctx.ime_candidate_rect()
        if(cand is Option.Some) {
            var Some(cr) = cand else return false
            hp.ime_bridge.set_cursor(cr)
        }
        var events_before = hp.ime_bridge.event_count()
        var consumed = hp.ime_bridge.filter_key(raw)
        gtk_host_drain_ime(hp)
        // A healthy IM engine either emits preedit/commit signals or leaves the
        // key to normal dispatch. Some desktop configurations return true with
        // no bridge events for ordinary Latin keys; falling through preserves
        // typing instead of silently dropping every character.
        var ime_changed = hp.ime_bridge.event_count() != events_before || hp.ime_bridge.is_active() || hp.ime_bridge.has_commit()
        if(consumed && ime_changed) { hp.ime_filtered = hp.ime_filtered + 1u32; return true }
        return false
    }
}

// Build a synthetic GdkEventKey and feed it through the live host IME path.
// Tests use this to exercise filtering + commit without a system IM engine;
// it deliberately bypasses only the OS signal, not the host/IME/model code.
// The event is allocated by GDK (not on the stack) so a real system engine
// sees a real GdkEventPrivate + keyboard device.
@retained
public unsafe func gtk_host_ime_inject(host : *mut GtkHost, keyval : int, state : u32, text : string_view) : bool {
    unsafe {
        var hp = host
        if(hp == null) { return false }
        var gdkwin = window::gtk_widget_get_window(hp.area)
        if(gdkwin == null) { gdkwin = window::gtk_widget_get_window(hp.handle) }
        var press_consumed : bool = false
        // A real key is a press followed by a release. Deliver both: some
        // engines finalize a candidate on the release, and leaving the key
        // logically held makes the next space behave differently.
        var pass : int = 0
        while(pass < 2) {
            var ev = gdk_event_new(GDK_KEY_PRESS)
            if(ev == null) { return press_consumed }
            var disp = window::gdk_display_get_default()
            if(disp != null) {
                var seat = gdk_display_get_default_seat(disp)
                if(seat != null) {
                    var dev = gdk_seat_get_keyboard(seat)
                    if(dev != null) { gdk_event_set_device(ev, dev) }
                }
            }
            var k = ev as *mut window::GdkEventKey
            if(gdkwin != null) {
                var _ref = g_object_ref(gdkwin as *mut void)
                k.window = gdkwin
            }
            if(pass == 0) { k.type_ = GDK_KEY_PRESS } else { k.type_ = GDK_KEY_RELEASE }
            k.send_event = 1i8
            k.time = 0u32
            k.state = state
            k.keyval = keyval as u32
            k.length = 0
            k.hardware_keycode = 0u16
            k.group = 0u8
            k.is_modifier = 0u32
            // ibus derives text from keyval; a per-event string is not required
            // and keeping it null avoids the engine treating space as text.
            k.string = null
            var kind = window::EVENT_KEY_DOWN
            if(pass == 1) { kind = window::EVENT_KEY_UP }
            var consumed = gtk_host_raw_key(hp, kind, ev)
            if(pass == 0) { press_consumed = consumed }
            gdk_event_free(ev)
            pass = pass + 1
        }
        return press_consumed
    }
}

public unsafe func gtk_host_ime_filtered(host : *mut GtkHost) : u32 { unsafe { return host.ime_filtered } }
public unsafe func gtk_host_ime_committed(host : *mut GtkHost) : u32 { unsafe { return host.ime_committed } }
public unsafe func gtk_host_ime_preedits(host : *mut GtkHost) : u32 { unsafe { return host.ime_preedits } }
public unsafe func gtk_host_ime_cursor(host : *mut GtkHost) : Rect { unsafe { return host.ime_bridge.cursor_rect() } }
public unsafe func gtk_host_ime_engine(host : *mut GtkHost) : string_view { unsafe { return host.ime_bridge.engine_name() } }
public unsafe func gtk_host_ime_preedit(host : *mut GtkHost) : string_view { unsafe { return host.ime_bridge.preedit() } }
// Focus the IM context exactly as the production window focus path does. Used
// by the system-IME test because a zero-opacity test window may never receive
// compositor focus; it is still the real GTK context, not a mock.
public unsafe func gtk_host_ime_focus(host : *mut GtkHost, focused : bool) {
    unsafe {
        var hp = host
        if(hp == null || !hp.ime_bridge.is_available()) { return }
        if(focused) { hp.ime_bridge.focus_in() } else { hp.ime_bridge.focus_out() }
        gtk_host_drain_ime(hp)
    }
}
public unsafe func gtk_host_ime_set_candidate(host : *mut GtkHost, r : Rect) {
    unsafe { var hp = host; if(hp != null) { hp.ctx.ime_set_candidate(r) } }
}

// Shared event entry: the optional window id is the UI window that produced
// the native event (primary or a P3.6a extra). All input still goes through
// map_window_event + the pending queue + headless_dispatch_event.
@retained
func gtk_host_event_window(host : *mut GtkHost, ev : &window::Event, window_id : WindowId, drain_ime : bool) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        // P5.5 pointer pick. While the inspector is enabled and pick mode is
        // on, a primary click selects the live semantics node under the
        // pointer and is consumed; clicks on the panel are consumed without
        // changing selection. With the inspector off (or pick off) input is
        // untouched and follows the normal host path below.
        if(hp.debug != null && hp.inspector.enabled && hp.inspector.pick && window_id.equals_window(hp.primary) &&
           (ev.kind == window::EVENT_MOUSE_DOWN || ev.kind == window::EVENT_MOUSE_UP)) {
            if(ev.kind == window::EVENT_MOUSE_DOWN) {
                var _picked = gtk_inspector_pick_device(hp, ev.x as float, ev.y as float)
                return
            }
            // Consume the matching release so the app never sees a half click.
            return
        }
        if(drain_ime) { gtk_host_drain_ime(hp) }
        if(ev.kind == window::EVENT_CHAR) {
            var ch = ev.key_char
            if(ch >= 32u8 && ch < 127u8) {
                var tmp : [2]char
                tmp[0] = ch as char
                tmp[1] = 0 as char
                var view = unsafe(string_view.make_no_len(&raw mut tmp[0]))
                host_enqueue_text_window(hp, view, mods_from_event(ev), window_id)
            }
            return
        }
        var mapped = map_window_event(ev, hp.scale)
        if(mapped.is_some()) {
            var e = option_event(mapped, UiEvent { window : zeroed<WindowId>(), key : zeroed<Key>(), kind : EventKind.Frame, payload : Payload.None(), modifiers : Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false }, local_x : 0.0f, local_y : 0.0f, timestamp_ms : 0.0, frame : 0u64, pointer_button : 0u8, scroll_dx : 0.0f, scroll_dy : 0.0f, key_code : KeyCode.Unknown, key_repeat : false, text_value : "" })
            e.window = window_id
            if(e.kind == EventKind.PointerMove) {
                host_update_pointer_cursor(hp, window_id, e.local_x, e.local_y)
            }
            gtk_debug_record_ui(hp, &e)
            hp.pending.push(e)
            var st = host_window_state(hp, window_id)
            if(st != null) { st.dirty = true } else { hp.state.dirty = true }
            if(window_id.equals_window(hp.primary)) { host_queue_draw(hp) }
            else {
                var ew = host_extra_for(hp, window_id)
                if(ew != null && ew.area != null) { gtk_widget_queue_draw(ew.area) }
            }
        }
    }
}

@retained
public unsafe func gtk_host_event(host : *mut GtkHost, ev : &window::Event) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        gtk_host_event_window(hp, ev, hp.primary, true)
    }
}

@retained
public unsafe func gtk_host_resize(host : *mut GtkHost, w : int, h : int) {
    unsafe {
        var hp = host
        if(w > 0 && h > 0) { hp.state.dirty = true; host_queue_draw(hp) }
    }
}

@retained
func gtk_host_inject_click(host : *mut GtkHost, x : int, y : int) {
    unsafe {
        var hp = host
        var down = window::Event.make(); down.kind = window::EVENT_MOUSE_DOWN; down.x = x; down.y = y; down.button = window::MOUSE_LEFT
        gtk_host_event(hp, &down)
        var up = window::Event.make(); up.kind = window::EVENT_MOUSE_UP; up.x = x; up.y = y; up.button = window::MOUSE_LEFT
        gtk_host_event(hp, &up)
    }
}

@retained
public unsafe func gtk_area_button(widget : *mut GtkWidget, event : *mut window::GdkEventButton, data : *mut void, kind : int) : int {
    unsafe {
        var host = data as *mut GtkHost
        if(host == null || event == null) { return 0 }
        // GDK event coordinates are window (logical) pixels. window::Event and
        // the event mapper keep device pixels, so scale once here.
        var s = host.scale
        if(s <= 0.0f || s != s) { s = 1.0f }
        var ev = window::Event.make()
        ev.kind = kind
        ev.x = (event.x * s) as int
        ev.y = (event.y * s) as int
        ev.button = event.button as int
        ev.modifiers = 0
        if((event.state & 0x1u32) != 0u32) { ev.modifiers |= window::MOD_SHIFT }
        if((event.state & 0x4u32) != 0u32) { ev.modifiers |= window::MOD_CTRL }
        if((event.state & 0x8u32) != 0u32) { ev.modifiers |= window::MOD_ALT }
        gtk_host_event(host, &ev)
        return 1
    }
}
@retained
public unsafe func gtk_area_press(widget : *mut GtkWidget, event : *mut window::GdkEventButton, data : *mut void) : int { return unsafe(gtk_area_button(widget, event, data, window::EVENT_MOUSE_DOWN)) }
@retained
public unsafe func gtk_area_release(widget : *mut GtkWidget, event : *mut window::GdkEventButton, data : *mut void) : int { return unsafe(gtk_area_button(widget, event, data, window::EVENT_MOUSE_UP)) }
@retained
public unsafe func gtk_area_motion(widget : *mut GtkWidget, event : *mut window::GdkEventMotion, data : *mut void) : int {
    unsafe {
        var host = data as *mut GtkHost
        if(host == null || event == null) { return 0 }
        var s = host.scale
        if(s <= 0.0f || s != s) { s = 1.0f }
        var ev = window::Event.make(); ev.kind = window::EVENT_MOUSE_MOVE; ev.x = (event.x * s) as int; ev.y = (event.y * s) as int; ev.button = window::MOUSE_LEFT
        gtk_host_event(host, &ev); return 1
    }
}
@retained
public unsafe func gtk_area_leave(widget : *mut GtkWidget, event : *mut void, data : *mut void) : int {
    unsafe {
        var host = data as *mut GtkHost
        if(host == null) { return 0 }
        host_reset_pointer_cursor(host, host.primary)
        return 1
    }
}
@retained
public unsafe func gtk_area_scroll(widget : *mut GtkWidget, event : *mut window::GdkEventScroll, data : *mut void) : int {
    unsafe {
        var host = data as *mut GtkHost
        if(host == null || event == null) { return 0 }
        g_gtk_scroll_gdk_ok = true
        var s = host.scale
        if(s <= 0.0f || s != s) { s = 1.0f }
        var ev = window::Event.make(); ev.kind = window::EVENT_MOUSE_WHEEL; ev.x = (event.x * s) as int; ev.y = (event.y * s) as int
        var sdx = (-(event.delta_x * GDK_SMOOTH_SCROLL_SCALE as double)) as float
        var sdy = (-(event.delta_y * GDK_SMOOTH_SCROLL_SCALE as double)) as float
        if(event.direction == GDK_SCROLL_UP) { sdy = 100.0f }
        else if(event.direction == GDK_SCROLL_DOWN) { sdy = -100.0f }
        else if(event.direction == GDK_SCROLL_LEFT) { sdx = -100.0f }
        else if(event.direction == GDK_SCROLL_RIGHT) { sdx = 100.0f }
        ev.scroll_dx = sdx
        ev.scroll_dy = sdy
        gtk_host_event(host, &ev); return 1
    }
}

@retained
public unsafe func gtk_anim_timer(data : *mut void) : int {
    unsafe {
        var host = data as *mut GtkHost
        if(host == null) { return 0 }
        var hp = host
        hp.anim_timer_id = 0u32
        hp.anim_scheduled = false
        if(hp.clock_paused) { return 0 }
        if(hp.state.display.anim.active() && !hp.quit_requested) { hp.state.dirty = true; host_queue_draw(hp) }
        return 0
    }
}

@retained
public unsafe func gtk_extra_anim_timer(data : *mut void) : int {
    unsafe {
        var ew = data as *mut GtkExtraWindow
        if(ew == null) { return 0 }
        ew.anim_timer_id = 0u32
        ew.anim_scheduled = false
        if(ew.host == null) { return 0 }
        var hp = ew.host as *mut GtkHost
        if(hp.clock_paused || hp.quit_requested || !ew.state_ready) { return 0 }
        if(ew.state.display.anim.active()) {
            if(!hp.options.fixed_time) { hp.clock_ms = hp.clock_ms + 16.0 * hp.clock_rate }
            ew.state.dirty = true
            if(ew.area != null) { gtk_widget_queue_draw(ew.area) }
        }
        return 0
    }
}

@retained
public unsafe func gtk_click_timer(data : *mut void) : int {
    unsafe {
        if(g_gtk_host == null) { return 0 }
        var host = data as *mut GtkHost
        if(host == null) { return 0 }
        var hp = host
        hp.click_timer_id = 0u32
        hp.click_seen = true
        if(hp.plan.direct_click) {
            gtk_host_inject_click(hp, hp.plan.click_x, hp.plan.click_y)
            host_queue_draw(hp)
            return 0
        }
        var gdkwin = window::gtk_widget_get_window(hp.area)
        if(gdkwin != null) {
            // Plan coordinates are device pixels; GDK simulate expects logical.
            var sc = hp.scale
            if(sc <= 0.0f || sc != sc) { sc = 1.0f }
            var lx = (hp.plan.click_x as float) / sc
            var ly = (hp.plan.click_y as float) / sc
            var r1 = gdk_test_simulate_button(gdkwin, lx as int, ly as int, 1u32, 0u32, GDK_BUTTON_PRESS)
            var r2 = gdk_test_simulate_button(gdkwin, lx as int, ly as int, 1u32, 0u32, GDK_BUTTON_RELEASE)
            var top = window::gtk_widget_get_window(hp.handle)
            if(top != null) {
                var t1 = gdk_test_simulate_button(top, lx as int, ly as int, 1u32, 0u32, GDK_BUTTON_PRESS)
                var t2 = gdk_test_simulate_button(top, lx as int, ly as int, 1u32, 0u32, GDK_BUTTON_RELEASE)
            }
            g_gtk_click_gdk_ok = r1 != 0
            if(r1 == 0) {
                // GDK test simulation is unavailable under Wayland. Fall
                // through the same real GTK button signal path with a real
                // GdkEventButton at the same device coordinates.
                var _p = gtk_host_put_button(hp, hp.plan.click_x as float, hp.plan.click_y as float, true)
                var _r = gtk_host_put_button(hp, hp.plan.click_x as float, hp.plan.click_y as float, false)
            }
        } else {
            g_gtk_click_gdk_ok = false
            var _p = gtk_host_put_button(hp, hp.plan.click_x as float, hp.plan.click_y as float, true)
            var _r = gtk_host_put_button(hp, hp.plan.click_x as float, hp.plan.click_y as float, false)
        }
        host_queue_draw(hp)
        return 0
    }
}

@retained
func gtk_host_inject_key_mods(host : *mut GtkHost, keyval : int, shift : bool, ctrl : bool, alt : bool) {
    unsafe {
        var hp = host
        var gdkwin = window::gtk_widget_get_window(hp.area)
        var mods : u32 = 0u32
        if(shift) { mods = mods | 1u32 }
        if(ctrl) { mods = mods | 4u32 }
        if(alt) { mods = mods | 8u32 }
        var delivered = false
        if(gdkwin != null) {
            var r1 = gdk_test_simulate_key(gdkwin, 10, 10, keyval as u32, mods, GDK_KEY_PRESS)
            var r2 = gdk_test_simulate_key(gdkwin, 10, 10, keyval as u32, mods, GDK_KEY_RELEASE)
            if(r1 != 0) { delivered = true }
        }
        g_gtk_key_gdk_ok = delivered
        if(!delivered) {
            var down = window::Event.make()
            down.kind = window::EVENT_KEY_DOWN
            down.key = keyval
            if(shift) { down.modifiers |= window::MOD_SHIFT }
            if(ctrl) { down.modifiers |= window::MOD_CTRL }
            if(alt) { down.modifiers |= window::MOD_ALT }
            gtk_host_event(hp, &down)
            if(keyval >= 32 && keyval < 127 && !ctrl && !alt) {
                var ch = window::Event.make()
                ch.kind = window::EVENT_CHAR
                ch.key_char = keyval as uchar
                if(shift) { ch.modifiers |= window::MOD_SHIFT }
                gtk_host_event(hp, &ch)
            }
            var up = window::Event.make()
            up.kind = window::EVENT_KEY_UP
            up.key = keyval
            if(shift) { up.modifiers |= window::MOD_SHIFT }
            if(ctrl) { up.modifiers |= window::MOD_CTRL }
            if(alt) { up.modifiers |= window::MOD_ALT }
            gtk_host_event(hp, &up)
        }
        host_queue_draw(hp)
    }
}
@retained
func gtk_host_inject_key(host : *mut GtkHost, keyval : int, shift : bool) {
    gtk_host_inject_key_mods(host, keyval, shift, false, false)
}
// P10.1 public scripted-input helpers: dispatch through the real GTK/GDK
// signal path at device coordinates so app tests exercise the production
// press/release, motion, key and scroll handlers (not a side door).
// Test-only deterministic flush: drain real input pending on this host,
// rebuild/paint the frame synchronously so a scripted follow-up event hits the
// updated view (e.g. a clear button that appeared after typing).
@retained
public unsafe func gtk_host_test_flush(host : *mut GtkHost) : void {
    unsafe {
        if(host == null){return}
        host_dispatch_pending(host)
        if(host.state.dirty){var _=host_render(host)}
    }
}
@retained
public unsafe func gtk_host_test_click(host : *mut GtkHost, x : float, y : float) : bool {
    unsafe {
        var hp = host
        if(hp == null || hp.area == null) { return false }
        var gdkwin = window::gtk_widget_get_window(hp.area)
        var ok = false
        if(gdkwin != null) {
            // Callers pass device pixels; GDK simulate expects logical pixels.
            var sc = hp.scale
            if(sc <= 0.0f || sc != sc) { sc = 1.0f }
            var lx = x / sc
            var ly = y / sc
            var r1 = gdk_test_simulate_button(gdkwin, lx as int, ly as int, 1u32, 0u32, GDK_BUTTON_PRESS)
            var r2 = gdk_test_simulate_button(gdkwin, lx as int, ly as int, 1u32, 0u32, GDK_BUTTON_RELEASE)
            if(r1 != 0) { ok = true; g_gtk_click_gdk_ok = true }
        }
        if(!ok) {
            g_gtk_click_gdk_ok = false
            var p = gtk_host_put_button(hp, x, y, true)
            var r = gtk_host_put_button(hp, x, y, false)
            ok = p && r
        }
        host_queue_draw(hp)
        return ok
    }
}
@retained
public unsafe func gtk_host_test_key(host : *mut GtkHost, keyval : int, shift : bool, ctrl : bool, alt : bool) : bool {
    unsafe {
        if(host == null || host.area == null) { return false }
        gtk_host_inject_key_mods(host, keyval, shift, ctrl, alt)
        return true
    }
}
@retained
public unsafe func gtk_host_test_scroll(host : *mut GtkHost, x : float, y : float, dy : float) : bool {
    unsafe {
        var hp = host
        if(hp == null || hp.area == null) { return false }
        var gdkwin = window::gtk_widget_get_window(hp.area)
        if(gdkwin == null) { return false }
        g_gtk_scroll_gdk_ok = false
        var ev = gdk_event_new(GDK_SCROLL)
        if(ev == null) { return false }
        var disp = window::gdk_display_get_default()
        if(disp != null) {
            var seat = gdk_display_get_default_seat(disp)
            if(seat != null) {
                var dev = gdk_seat_get_pointer(seat)
                if(dev != null) { gdk_event_set_device(ev, dev) }
            }
        }
        var s = ev as *mut window::GdkEventScroll
        s.window = gdkwin
        var _ref = g_object_ref(gdkwin as *mut void)
        s.type_ = GDK_SCROLL
        s.send_event = 1i8
        s.time = 0u32
        var sc = hp.scale
        if(sc <= 0.0f || sc != sc) { sc = 1.0f }
        var lx = x / sc
        var ly = y / sc
        s.x = lx as double
        s.y = ly as double
        s.state = 0u32
        s.direction = GDK_SCROLL_SMOOTH
        s.x_root = lx as double
        s.y_root = ly as double
        s.delta_x = 0.0
        s.delta_y = (-(dy / GDK_SMOOTH_SCROLL_SCALE as double)) as double
        gtk_main_do_event(ev)
        gdk_event_free(ev)
        host_queue_draw(hp)
        return true
    }
}

func host_test_device_rect_for_key(hp : *mut GtkHost, k : Key) : Rect {
    unsafe {
        if(hp == null) { return Rect.zero() }
        var i : size_t = 0u
        while(i < hp.state.display.hits.size()) {
            var rec = hp.state.display.hits.get_ptr(i)[0]
            if(rec.key.equals_key(k)) { return rec.device_rect }
            i = i + 1u
        }
        // Non-interactive nodes have no hit record; fall back to layout-space rect.
        var r = ui_internal::layout_rect_for_key(&hp.state.layout, k)
        var lr = Rect.zero()
        switch(r) { Some(v) => { lr = v } None() => { return Rect.zero() } }
        if(lr.w <= 0.0f || lr.h <= 0.0f) { return Rect.zero() }
        var s = hp.scale
        if(s <= 0.0f || s != s) { s = 1.0f }
        return Rect.new(lr.x * s, lr.y * s, lr.w * s, lr.h * s)
    }
}
public unsafe func gtk_host_test_click_key(host : *mut GtkHost, k : Key) : bool {
    unsafe {
        var hp = host
        if(hp == null || hp.area == null) { return false }
        var rr = host_test_device_rect_for_key(hp, k)
        if(rr.w <= 0.0f || rr.h <= 0.0f) { return false }
        return gtk_host_test_click(hp, rr.x + rr.w * 0.5f, rr.y + rr.h * 0.5f)
    }
}
public unsafe func gtk_host_test_hover_key(host : *mut GtkHost, k : Key) : bool {
    unsafe {
        var hp = host
        if(hp == null || hp.area == null) { return false }
        var rr = host_test_device_rect_for_key(hp, k)
        if(rr.w <= 0.0f || rr.h <= 0.0f) { return false }
        return gtk_host_put_motion(hp, rr.x + rr.w * 0.5f, rr.y + rr.h * 0.5f)
    }
}
@retained
public unsafe func gtk_host_test_scroll_dir(host : *mut GtkHost, x : float, y : float, direction : int) : bool {
    unsafe {
        var hp = host
        if(hp == null || hp.area == null) { return false }
        var gdkwin = window::gtk_widget_get_window(hp.area)
        if(gdkwin == null) { return false }
        g_gtk_scroll_gdk_ok = false
        var ev = gdk_event_new(GDK_SCROLL)
        if(ev == null) { return false }
        var disp = window::gdk_display_get_default()
        if(disp != null) {
            var seat = gdk_display_get_default_seat(disp)
            if(seat != null) {
                var dev = gdk_seat_get_pointer(seat)
                if(dev != null) { gdk_event_set_device(ev, dev) }
            }
        }
        var s = ev as *mut window::GdkEventScroll
        s.window = gdkwin
        var _ref = g_object_ref(gdkwin as *mut void)
        s.type_ = GDK_SCROLL
        s.send_event = 1i8
        s.time = 0u32
        var sc = hp.scale
        if(sc <= 0.0f || sc != sc) { sc = 1.0f }
        var lx = x / sc
        var ly = y / sc
        s.x = lx as double
        s.y = ly as double
        s.state = 0u32
        s.direction = direction
        s.x_root = lx as double
        s.y_root = ly as double
        s.delta_x = 0.0
        s.delta_y = 0.0
        gtk_main_do_event(ev)
        gdk_event_free(ev)
        host_queue_draw(hp)
        return true
    }
}

@retained
public unsafe func gtk_host_test_scroll_dir_center(host : *mut GtkHost, direction : int) : bool {
    unsafe {
        var hp = host
        if(hp == null || hp.area == null) { return false }
        return gtk_host_test_scroll_dir(hp, (hp.width as float) * 0.5f, (hp.height as float) * 0.5f, direction)
    }
}
public unsafe func gtk_host_test_scroll_center(host : *mut GtkHost, dx : float, dy : float) : bool {
    unsafe {
        if(host == null || host.area == null) { return false }
        var hp = host
        return gtk_host_test_scroll(hp, (hp.width as float) * 0.5f, (hp.height as float) * 0.5f, dy)
    }
}
public unsafe func gtk_host_test_center_pixel(host : *mut GtkHost) : Color {
    unsafe {
        if(host == null) { return Color.rgba(0u8,0u8,0u8,0u8) }
        var hp = host
        if(hp.width == 0u32 || hp.height == 0u32) { return Color.rgba(0u8,0u8,0u8,0u8) }
        return ui_internal::raster_pixel(&hp.state.buffer, hp.width / 2u32, hp.height / 2u32)
    }
}

@retained
public unsafe func gtk_key_timer(data : *mut void) : int {
    unsafe {
        if(g_gtk_host == null) { return 0 }
        var host = data as *mut GtkHost
        if(host == null) { return 0 }
        host.key_timer_id = 0u32
        gtk_host_inject_key(host, host.plan.key_keyval, host.plan.key_shift)
        return 0
    }
}

@retained
public unsafe func gtk_key2_timer(data : *mut void) : int {
    unsafe {
        if(g_gtk_host == null) { return 0 }
        var host = data as *mut GtkHost
        if(host == null) { return 0 }
        host.key2_timer_id = 0u32
        gtk_host_inject_key(host, host.plan.key2_keyval, host.plan.key2_shift)
        return 0
    }
}

@retained
public unsafe func gtk_resize_timer(data : *mut void) : int {
    unsafe {
        if(g_gtk_host == null) { return 0 }
        var host = data as *mut GtkHost
        if(host == null) { return 0 }
        host.resize_timer_id = 0u32
        var hp = host
        hp.resize_seen = true
        gtk_window_resize(hp.handle, hp.plan.resize_w, hp.plan.resize_h)
        return 0
    }
}

@retained
public unsafe func gtk_quit_timer(data : *mut void) : int {
    unsafe {
        var host = data as *mut GtkHost
        if(host != null) { host.quit_timer_id = 0u32 }
        window::raw::window_quit()
    }
    return 0
}

@retained
func pss_parse(v : string_view) : u64 {
    var pos = v.find("VmRSS:")
    if(pos.is_none()) { return 0u64 }
    var at = option_u64(pos, 0u64)
    if(at == 0u64) { return 0u64 }
    var i = at + 6u
    var n : u64 = 0u64
    var any = false
    while(i < v.size()) {
        var oc = v.get(i)
        if(oc.is_none()) { break }
        var ch = option_char(oc, 0 as char)
        if(ch == 0 as char) { break }
        if(ch >= '0' && ch <= '9') { n = n * 10u64 + (ch as u64 - 48u64); any = true }
        else if(any) { break }
        i = i + 1u
    }
    return n
}
@retained
public func pss_kb() : u64 {
    var pp = path::PathBuf.from("/proc/self/status")
    var rd = fs::read_to_string(&pp.as_path())
    switch(rd) {
        Ok(t) => { return pss_parse(t.to_view()) }
        Err(e) => { return 0u64 }
    }
}

public unsafe func gtk_host_info(host : *mut GtkHost) : HostInfo {
    unsafe {
        var hp=host
        var caps=HostCaps{partial_present:false,vsync:true,multi_window:hp.multi_window,ime:hp.ime_bridge.is_available(),
            clipboard_images:false,drop_files:false,native_menus:true,notifications:true,a11y:hp.a11y.active}
        return HostInfo{backend:hp.backend.copy(),scale:hp.native_scale,monitors:hp.monitors,caps:caps}
    }
}
public unsafe func gtk_host_set_cursor(host : *mut GtkHost, c : Cursor) {
    unsafe {
        var hp=host
        if(hp==null){return}
        if(hp.area!=null){host_apply_cursor_primary(hp,c);return}
        if(hp.win!=null){var w=unsafe(&mut *hp.win);w.set_cursor(cursor_window_kind(c))}
    }
}
// P3.9c observability: the cursor actually applied through the GDK cursor API
// and the live cursor object GDK reports on the area window.
public unsafe func gtk_host_cursor_value(host : *mut GtkHost) : Cursor {
    unsafe { if(host==null){return Cursor.Arrow}; return host.cursor_value }
}
public unsafe func gtk_host_gdk_cursor(host : *mut GtkHost) : *mut GdkCursor {
    unsafe {
        if(host==null || host.area==null){return null}
        var gdkwin = window::gtk_widget_get_window(host.area)
        if(gdkwin==null){return null}
        return gdk_window_get_cursor(gdkwin)
    }
}
// Dispatch a real GdkEventMotion through GTK's main event path. Used by the
// live cursor test because GDK3 has no gdk_test_simulate_motion. Coordinates
// are device pixels of the drawing area; the production motion signal handler
// does the logical conversion and cursor resolution.
@retained
public unsafe func gtk_host_put_motion(host : *mut GtkHost, x : float, y : float) : bool {
    unsafe {
        var hp = host
        if(hp==null || hp.area==null){return false}
        var gdkwin = window::gtk_widget_get_window(hp.area)
        if(gdkwin==null){gdkwin=window::gtk_widget_get_window(hp.handle)}
        if(gdkwin==null){return false}
        var ev = gdk_event_new(GDK_MOTION_NOTIFY)
        if(ev==null){return false}
        var disp = window::gdk_display_get_default()
        if(disp!=null){
            var seat = gdk_display_get_default_seat(disp)
            if(seat!=null){
                var dev = gdk_seat_get_pointer(seat)
                if(dev!=null){gdk_event_set_device(ev,dev)}
            }
        }
        var m = ev as *mut window::GdkEventMotion
        m.window = gdkwin
        var _ref = g_object_ref(gdkwin as *mut void)
        m.type_ = GDK_MOTION_NOTIFY
        m.send_event = 1i8
        m.time = 0u32
        var sc = hp.scale
        if(sc <= 0.0f || sc != sc) { sc = 1.0f }
        var lx = x / sc
        var ly = y / sc
        m.x = lx as double
        m.y = ly as double
        m.state = 0u32
        m.is_hint = 0i16
        m.x_root = lx as double
        m.y_root = ly as double
        // GTK3 has no gdk_test_simulate_motion. Dispatch the real
        // GdkEventMotion through GTK's main event path so the production
        // motion-notify handler and cursor path see it synchronously.
        gtk_main_do_event(ev)
        gdk_event_free(ev)
        return true
    }
}
// Drain pending GDK/GTK events without blocking. The live cursor test uses
// this after gtk_host_put_motion/leave so the real signal path runs before it
// inspects the resulting GDK cursor.
public func gtk_host_pump_events() {
    unsafe {
        var n : u32 = 0u32
        while(n < 128u32) {
            var did = gtk_main_iteration_do(0)
            if(did == 0 && gtk_events_pending() == 0) { break }
            n = n + 1u32
        }
    }
}
@retained
public unsafe func gtk_host_put_button(host : *mut GtkHost, x : float, y : float, press : bool) : bool {
    unsafe {
        var hp = host
        if(hp==null || hp.area==null){return false}
        var gdkwin = window::gtk_widget_get_window(hp.area)
        if(gdkwin==null){gdkwin=window::gtk_widget_get_window(hp.handle)}
        if(gdkwin==null){return false}
        var ev = gdk_event_new(GDK_BUTTON_PRESS)
        if(ev==null){return false}
        var b = ev as *mut window::GdkEventButton
        b.window = gdkwin
        var _ref = g_object_ref(gdkwin as *mut void)
        if(press) { b.type_ = GDK_BUTTON_PRESS } else { b.type_ = GDK_BUTTON_RELEASE }
        b.send_event = 1i8
        b.time = 0u32
        var sc = hp.scale
        if(sc <= 0.0f || sc != sc) { sc = 1.0f }
        var lx = x / sc
        var ly = y / sc
        b.x = lx as double
        b.y = ly as double
        b.axes = null
        b.state = 0u32
        b.button = 1u32
        b.x_root = lx as double
        b.y_root = ly as double
        var disp = window::gdk_display_get_default()
        if(disp!=null){
            var seat = gdk_display_get_default_seat(disp)
            if(seat!=null){
                var dev = gdk_seat_get_pointer(seat)
                if(dev!=null){gdk_event_set_device(ev,dev)}
            }
        }
        gtk_main_do_event(ev)
        gdk_event_free(ev)
        return true
    }
}
@retained
public unsafe func gtk_host_put_leave(host : *mut GtkHost) : bool {
    unsafe {
        var hp = host
        if(hp==null || hp.area==null){return false}
        var gdkwin = window::gtk_widget_get_window(hp.area)
        if(gdkwin==null){gdkwin=window::gtk_widget_get_window(hp.handle)}
        if(gdkwin==null){return false}
        var ev = gdk_event_new(GDK_LEAVE_NOTIFY)
        if(ev==null){return false}
        var disp = window::gdk_display_get_default()
        if(disp!=null){
            var seat = gdk_display_get_default_seat(disp)
            if(seat!=null){
                var dev = gdk_seat_get_pointer(seat)
                if(dev!=null){gdk_event_set_device(ev,dev)}
            }
        }
        var m = ev as *mut window::GdkEventMotion
        m.window = gdkwin
        var _ref = g_object_ref(gdkwin as *mut void)
        m.type_ = GDK_LEAVE_NOTIFY
        m.send_event = 1i8
        m.time = 0u32
        m.x = 0.0
        m.y = 0.0
        gtk_main_do_event(ev)
        gdk_event_free(ev)
        return true
    }
}
public unsafe func gtk_host_clipboard_set(host : *mut GtkHost, text : string_view) : bool {
    unsafe {
        var hp=host
        return window::raw::window_set_clipboard(text)
    }
}
public unsafe func gtk_host_clipboard_get(host : *mut GtkHost) : Option<string> {
    unsafe {
        return window::raw::window_get_clipboard()
    }
}
public unsafe func gtk_host_renders(host : *mut GtkHost) : u32 { unsafe{return host.renders} }
public unsafe func gtk_host_presents(host : *mut GtkHost) : u32 { unsafe{return host.presents} }
public unsafe func gtk_host_damage(host : *mut GtkHost) : Rect { unsafe{return host.damage_rect} }
public unsafe func gtk_host_damage_count(host : *mut GtkHost) : u32 { unsafe{return host.last_damage_count} }
public unsafe func gtk_host_damage_bounds(host : *mut GtkHost) : Rect { unsafe{return host.last_damage_bounds} }
public unsafe func gtk_host_pixels_converted(host : *mut GtkHost) : u64 { unsafe{return host.pixels_converted} }
public unsafe func gtk_host_pixels_painted(host : *mut GtkHost) : u64 { unsafe{return host.pixels_painted} }
public unsafe func gtk_host_partial_presents(host : *mut GtkHost) : u32 { unsafe{return host.partial_presents} }
public unsafe func gtk_host_full_presents(host : *mut GtkHost) : u32 { unsafe{return host.full_presents} }
public unsafe func gtk_host_last_full_present(host : *mut GtkHost) : bool { unsafe{return host.last_full_present} }
public unsafe func gtk_host_last_scrolled(host : *mut GtkHost) : bool { unsafe{return host.last_scrolled} }

@retained
public func <A> run_gtk(app : &mut A, options : Options) : Result<Unit, UiError> where A : Application {
    var selection = ui_gpu::resolve(&options)
    return run_gtk_selected(app, options, &selection)
}

@retained
public func <A> run_gtk_selected(app : &mut A, options : Options, selection : &ui_gpu::GpuSelection) : Result<Unit, UiError> where A : Application {
    var run_start_clock = unsafe(clock())
    var argc : int = 0
    var ar = unsafe(gtk_init_check(&raw mut argc, null))
    if(ar == 0) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Platform, "GTK3 display unavailable")) }
    var created = window::Window.new(options.title, options.width, options.height)
    if(created is Result.Err) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Platform, "GTK3 window creation failed")) }
    var Ok(win) = created else return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Platform, "GTK3 window result corrupt"))
    var native_scale = gtk_window_scale(&win)
    var scale = options.scale
    if(scale <= 0.0f || scale != scale) { scale = native_scale }
    if(scale <= 0.0f || scale != scale) { scale = 1.0f }
    var backend = backend_name()
    var monitors = gtk_window_monitors(&win)
    if(monitors == 0u32) { monitors = 1u32 }
    var logical_w = options.width as float
    var logical_h = options.height as float
    var physical_w = (logical_w * scale) as u32
    var physical_h = (logical_h * scale) as u32
    if(physical_w == 0u32 || physical_h == 0u32) { win.close(); return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument, "GTK surface is empty")) }
    var capacity = options.limits.max_view_nodes
    if(capacity == 0u32) { capacity = 8192u32 }
    var display_cap = options.limits.max_display_commands
    if(display_cap == 0u32) { display_cap = 8192u32 }
    var plan = unsafe { g_gtk_plan }
    var hfont_set = ui_internal::text_font_set_new()
    if(!unsafe(headless_font_set_into(&raw mut hfont_set, &options))) { win.close(); return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Font,"font set failed")) }
    var viewport = Viewport { size : Size.new(logical_w, logical_h), safe_area : Insets.zero(), breakpoint : headless_breakpoint(logical_w) }
    var state = HeadlessState {
        options : options, frame : headless_make_frame(&options, viewport, scale, 0u64), viewport : viewport,
        theme : headless_theme(&options),
        layout_ctx : ui_internal::new_layout_context(unsafe(ui_internal::text_context_from_set(&raw mut hfont_set)), logical_w, logical_h),
        font_set : hfont_set,
        builder : ui_internal::new_view_builder(capacity, logical_w, logical_h),
        retained : ui_internal::new_retained_tree(capacity),
        layout : ui_internal::new_layout_state(capacity),
        display : ui_internal::DisplayState.new(display_cap),
        buffer : ui_internal::ColorBuffer.new(physical_w, physical_h),
        stats : headless_zero_stats(), focus_key : Option.None<Key>(),
        hover_key : Option.None<Key>(), pressed_key : Option.None<Key>(),
        capture_key : Option.None<Key>(), last_click_key : Option.None<Key>(),
        last_click_ms : 0.0, last_error : Option.None<UiError>(), error_active : false,
        error_retries : 0u32, focus_before_error : Option.None<Key>(),
        dirty : true, frame_requested : false, frame_queued : false, quit : false, frame_no : 0u64,
        frames_run : 0u32, view_calls : 0u32, buffer_ready : false
    }
    ui_gpu::apply_to_frame(selection, &mut state.frame)
    state.layout_ctx.text = unsafe(ui_internal::text_context_from_set(&raw mut state.font_set))
    state.layout_ctx.text.set_shaper(options.shaper)
    var ctx = ui_ctx_new(state.frame, state.viewport, state.theme, unsafe(ui_internal::text_context_from_set(&raw mut state.font_set)), state.stats, state.focus_key, state.frame.text_scale)
    var primary_id = ctx.window()
    var host = GtkHost {
        app : app as *mut void, start_fn : app_start_wrapper<A>, view_fn : app_view_wrapper<A>,
        update_fn : app_update_wrapper<A>, dispatch_fn : app_dispatch_wrapper<A>, close_fn : app_close_wrapper<A>,
        canvas_paint_fn : app_canvas_paint_wrapper<A>,
        win : &raw mut win, area : null, handle : null,
        options : options, plan : plan,
        first_path : copy_view(plan.first_png), click_path : copy_view(plan.click_png), resize_path : copy_view(plan.resize_png),
        state : state, ctx : ctx,
        width : physical_w, height : physical_h, scale : scale,
        started : false, quit_requested : false,
        pending : vector<UiEvent>(), pending_text : vector<string>(),
        frames : 0u32, first_present_us : 0.0, first_present_clock : 0, first_pss_kb : 0u64, start_clock : run_start_clock,
        click_seen : false, resize_seen : false,
        saved_first : false, saved_click : false, saved_resize : false,
        anim_scheduled : false, anim_timer_id : 0u32, debug_timer_id : 0u32,
        click_timer_id : 0u32, key_timer_id : 0u32, key2_timer_id : 0u32,
        resize_timer_id : 0u32, quit_timer_id : 0u32,
        backend : backend, native_scale : native_scale, monitors : monitors,
        focused : true, renders : 0u32, presents : 0u32, bgra : vector<u8>(),
        damage_rect : Rect.zero(), damage : ui_internal::DamageState.new(),
        present_damage : vector<Rect>(), last_damage_count : 0u32,
        last_damage_bounds : Rect.zero(), pixels_converted : 0u64,
        pixels_painted : 0u64, partial_presents : 0u32, full_presents : 0u32,
        last_full_present : false, last_scrolled : false, self_draw : false,
        force_full_present : true, present_full : true, bgra_ready : false, repair_present : false,
        ime_bridge : GtkImeBridge.empty(),
        a11y : GtkA11y { overlay : null, fixed : null, tree : ui_internal::SemanticsTree.new(),
            signature : string(), widgets : vector<GtkA11yWidget>(),
            active : false, focus_active : false, focus_has : false, focus_key : zeroed<Key>(),
            truncated : false, mirrored : 0u32,
            skipped_clipped : 0u32, skipped_role : 0u32, overflow : 0u32 },
        a11y_focus_sync : false,
        debug : null, debug_error_logged : false,
        inspector : ui_debug::InspectorHostState {
            enabled : false, mask : 0u32, pick : false, panel : false, revision : 0u64,
            has_selection : false, sel_index : 0u32, sel_generation : 0u32,
            sel_key_hash : 0u64, sel_key_tag : 0u64, sel_key_id : 0u64,
            sel_test_id : string(), color : Color { r : 0u8, g : 220u8, b : 255u8, a : 255u8 }, alpha : 255u8
        },
        inspector_revision : 0u64,
        ime_seen_preedit : 0u32, ime_seen_preedit_events : 0u32, ime_filtered : 0u32, ime_committed : 0u32, ime_preedits : 0u32,
        primary : primary_id, extras : vector<*mut GtkExtraWindow>(),
        multi_window : true, extra_created : false, in_extra_draw : false,
        windows_dirty : false, extra_presents : 0u32, extra_destroyed : 0u32,
        tearing_down : false, sync_scheduled : false, sync_timer_id : 0u32,
        ctx_edit_window : primary_id,
        primary_edit_slot : HostEditSlot { value : edit_empty_model(), active : false, key : zeroed<Key>() },
        clock_ms : 0.0, clock_paused : false, clock_rate : 1.0,
        cursor_applied : false, cursor_kind : window::CURSOR_ARROW, cursor_value : Cursor.Arrow
    }
    unsafe(gtk_debug_start(&raw mut host, options.debug_port))
    host.bgra.resize((physical_w as size_t) * (physical_h as size_t) * 4u)
    unsafe { g_gtk_host = &raw mut host as *mut void }
    win.on_event(||(ev : &window::Event) => {
        unsafe {
            var hp = g_gtk_host as *mut GtkHost
            if(hp != null) {
                // Mouse input is owned by the drawing-area handlers below
                // (they consume the event so GTK does not propagate a second
                // copy to the toplevel window adapter with logical/window
                // coordinates). Ignore any stray toplevel mouse copy here so
                // pointer input can never be delivered twice or at half scale.
                if(ev.kind == window::EVENT_MOUSE_DOWN || ev.kind == window::EVENT_MOUSE_UP ||
                   ev.kind == window::EVENT_MOUSE_MOVE || ev.kind == window::EVENT_MOUSE_WHEEL) {
                    return
                }
                gtk_host_event(hp, ev)
            }
        }
    })
    // P3.5: intercept the raw GdkEventKey before the window adapter normalizes
    // it. A consumed key is never delivered as KeyDown/KeyUp/EVENT_CHAR.
    win.on_raw_key(||(kind : int, raw : *mut void) : bool => {
        unsafe {
            var hp = g_gtk_host as *mut GtkHost
            if(hp == null) { return false }
            return gtk_host_raw_key(hp, kind, raw)
        }
    })
    win.on_resize(||(width : int, height : int) => {
        unsafe {
            var hp = g_gtk_host as *mut GtkHost
            if(hp != null) { gtk_host_resize(hp, width, height) }
        }
    })
    win.on_close(||() => {
        unsafe { window::raw::window_quit() }
    })
    win.on_focus(||(focused : bool) => {
        unsafe {
            var hp = g_gtk_host as *mut GtkHost
            if(hp != null) {
                var changed = hp.focused != focused
                hp.focused = focused
                if(focused) { hp.ctx.focus_window(hp.primary); hp.ime_bridge.focus_in() } else { hp.ime_bridge.focus_out() }
                gtk_host_drain_ime(hp)
                // The initial focus-in often arrives after the host already
                // started with focused=true; never force a redundant full
                // frame for an unchanged focus state (it doubled startup).
                if(changed) {
                    if(focused) { hp.force_full_present = true }
                    hp.state.dirty = true
                    host_queue_draw(hp)
                }
            }
        }
    })
    var handle = unsafe(win.native_handle())
    if(handle == null) {
        unsafe { g_gtk_host = null }
        unsafe(gtk_debug_stop(&raw mut host))
        host.state.font_set.close()
        win.close()
        return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Platform, "GTK window handle unavailable"))
    }
    host.handle = handle as *mut GtkWidget
    var area = unsafe(gtk_drawing_area_new())
    if(area == null) {
        unsafe { g_gtk_host = null }
        unsafe(gtk_debug_stop(&raw mut host))
        host.state.font_set.close()
        win.close()
        return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Platform, "GTK drawing area creation failed"))
    }
    host.area = area
    var gdkwin = unsafe(window::gtk_widget_get_window(area))
    host.ime_bridge = unsafe(GtkImeBridge.new(gdkwin as *mut void))
    if(host.ime_bridge.is_available()) {
        host.ime_bridge.connect_signals()
    }
    unsafe {
        var overlay = gtk_overlay_new()
        var fixed = gtk_fixed_new()
        var a11y_holder = gtk_scrolled_window_new(null, null)
        if(overlay != null && fixed != null && a11y_holder != null) {
            // Accessibility mirror below, live drawing area above. The
            // mirror stays mapped/focusable but can never cover the frame.
            // Keep its oversized GtkFixed child inside a NEVER-policy scrolled
            // window with capped natural size so off-screen/document nodes
            // cannot force the toplevel window taller/wider than requested.
            gtk_scrolled_window_set_policy(a11y_holder, 1, 1)
            gtk_scrolled_window_set_max_content_width(a11y_holder, logical_w as int)
            gtk_scrolled_window_set_max_content_height(a11y_holder, logical_h as int)
            gtk_widget_set_size_request(a11y_holder, logical_w as int, logical_h as int)
            gtk_container_add(a11y_holder as *mut GtkContainer, fixed)
            gtk_container_add(overlay as *mut GtkContainer, a11y_holder)
            gtk_overlay_add_overlay(overlay, area)
            gtk_container_add(handle as *mut GtkContainer, overlay)
            gtk_widget_set_hexpand(area, 1)
            gtk_widget_set_vexpand(area, 1)
            gtk_widget_set_hexpand(a11y_holder, 1)
            gtk_widget_set_vexpand(a11y_holder, 1)
            gtk_widget_set_hexpand(fixed, 1)
            gtk_widget_set_vexpand(fixed, 1)
            gtk_widget_set_halign(fixed, GTK_ALIGN_FILL)
            gtk_widget_set_valign(fixed, GTK_ALIGN_FILL)
            gtk_widget_set_size_request(fixed, logical_w as int, logical_h as int)
            gtk_widget_set_opacity(a11y_holder, 0.0)
            gtk_widget_set_opacity(fixed, 0.0)
            host.a11y.overlay = overlay
            host.a11y.fixed = fixed
        } else {
            if(a11y_holder != null) { gtk_widget_destroy(a11y_holder) }
            if(fixed != null) { gtk_widget_destroy(fixed) }
            if(overlay != null) { gtk_widget_destroy(overlay) }
            gtk_container_add(handle as *mut GtkContainer, area)
            gtk_widget_set_hexpand(area, 1)
            gtk_widget_set_vexpand(area, 1)
        }
        var _ = window::g_signal_connect_data(area as *mut void, "draw\0" as *char, gtk_draw_cb as *mut void, &raw mut host as *mut void, null, 0)
        window::gtk_widget_add_events(area, window::GDK_BUTTON_PRESS_MASK | window::GDK_BUTTON_RELEASE_MASK | window::GDK_POINTER_MOTION_MASK | window::GDK_SCROLL_MASK | window::GDK_SMOOTH_SCROLL_MASK | window::GDK_KEY_PRESS_MASK | window::GDK_KEY_RELEASE_MASK | window::GDK_ENTER_NOTIFY_MASK | window::GDK_LEAVE_NOTIFY_MASK)
        var _abp = window::g_signal_connect_data(area as *mut void, "button-press-event\0" as *char, gtk_area_press as *mut void, &raw mut host as *mut void, null, 0)
        var _abr = window::g_signal_connect_data(area as *mut void, "button-release-event\0" as *char, gtk_area_release as *mut void, &raw mut host as *mut void, null, 0)
        var _amm = window::g_signal_connect_data(area as *mut void, "motion-notify-event\0" as *char, gtk_area_motion as *mut void, &raw mut host as *mut void, null, 0)
        var _alv = window::g_signal_connect_data(area as *mut void, "leave-notify-event\0" as *char, gtk_area_leave as *mut void, &raw mut host as *mut void, null, 0)
        var _asc = window::g_signal_connect_data(area as *mut void, "scroll-event\0" as *char, gtk_area_scroll as *mut void, &raw mut host as *mut void, null, 0)
    }
    host.state.layout_ctx.text = unsafe(ui_internal::text_context_from_set(&raw mut host.state.font_set))
    unsafe { g_gtk_a11y_rebuilds = 0u32 }
    win.show()
    win.focus()
    if(plan.click_after_ms > 0u32) { unsafe { host.click_timer_id = window::raw::g_timeout_add(plan.click_after_ms, gtk_click_timer as *mut void, &raw mut host as *mut void) } }
    if(plan.key_after_ms > 0u32) { unsafe { host.key_timer_id = window::raw::g_timeout_add(plan.key_after_ms, gtk_key_timer as *mut void, &raw mut host as *mut void) } }
    if(plan.key2_after_ms > 0u32) { unsafe { host.key2_timer_id = window::raw::g_timeout_add(plan.key2_after_ms, gtk_key2_timer as *mut void, &raw mut host as *mut void) } }
    if(plan.resize_after_ms > 0u32) { unsafe { host.resize_timer_id = window::raw::g_timeout_add(plan.resize_after_ms, gtk_resize_timer as *mut void, &raw mut host as *mut void) } }
    if(plan.quit_after_ms > 0u32) { unsafe { host.quit_timer_id = window::raw::g_timeout_add(plan.quit_after_ms, gtk_quit_timer as *mut void, &raw mut host as *mut void) } }
    unsafe { window::raw::window_run() }
    unsafe(gtk_debug_stop(&raw mut host))
    // Real extra toplevels are destroyed before the primary teardown. They are
    // not reported to the app as user closes: the run is already ending.
    host.tearing_down = true
    if(host.anim_timer_id != 0u32) {
        var _rm_anim = unsafe(g_source_remove(host.anim_timer_id))
        host.anim_timer_id = 0u32
        host.anim_scheduled = false
    }
    if(host.click_timer_id != 0u32) { var _rc = unsafe(g_source_remove(host.click_timer_id)); host.click_timer_id = 0u32 }
    if(host.key_timer_id != 0u32) { var _rk = unsafe(g_source_remove(host.key_timer_id)); host.key_timer_id = 0u32 }
    if(host.key2_timer_id != 0u32) { var _rk2 = unsafe(g_source_remove(host.key2_timer_id)); host.key2_timer_id = 0u32 }
    if(host.resize_timer_id != 0u32) { var _rr = unsafe(g_source_remove(host.resize_timer_id)); host.resize_timer_id = 0u32 }
    if(host.quit_timer_id != 0u32) { var _rq = unsafe(g_source_remove(host.quit_timer_id)); host.quit_timer_id = 0u32 }
    if(host.sync_timer_id != 0u32) {
        var _removed = unsafe(g_source_remove(host.sync_timer_id))
        host.sync_timer_id = 0u32
        host.sync_scheduled = false
    }
    gdk_pixbuf_unload()
    unsafe(gtk_host_destroy_extras(&raw mut host))
    unsafe { g_gtk_last_stats = GtkHostStats { renders : host.renders, presents : host.presents,
        partial_presents : host.partial_presents, full_presents : host.full_presents,
        last_damage_count : host.last_damage_count, last_damage_bounds : host.last_damage_bounds,
        pixels_converted : host.pixels_converted, pixels_painted : host.pixels_painted,
        last_full_present : host.last_full_present, last_scrolled : host.last_scrolled } }
    unsafe { g_gtk_host = null }
    // Tear down the accessibility mirror while the window still exists; the
    // normal destroy path below must not see already-destroyed children. If the
    // user/program already destroyed the primary window, GTK finalized the
    // overlay children with it, so do not touch them again.
    if(unsafe(window::raw::window_quit_by_destroy()) == 0) { unsafe(gtk_a11y_clear(&raw mut host)) }
    var end_clock = unsafe(clock())
    ui_ctx_update(&mut host.ctx, host.state.frame, host.state.viewport, unsafe(ui_internal::text_context_from_set(&raw mut host.state.font_set)), host.state.stats)
    var _close = host.close_fn(host.app, &host.state.frame as *FrameInfo, &mut host.ctx as *mut UiCtx)
    if(options.debug) {
        unsafe {
            printf("ui_native gtk startup_us=%.0f pss_kb=%llu frames=%u idle_cpu_ms=%.3f backend=%s scale=%.2f monitors=%u\n",
                   host.first_present_us, host.first_pss_kb, host.frames,
                   ((end_clock - host.first_present_clock) as double) / 1000.0,
                   host.backend.data(), host.native_scale, host.monitors)
        }
    }
    if(unsafe(window::raw::window_quit_by_destroy()) == 0) { win.close() }
    host.ime_bridge.close()
    unsafe { host_free_pending_text(&raw mut host) }
    host.state.font_set.close()
    return Result.Ok<Unit,UiError>(Unit{})
}

} // namespace ui_native

// P2.5c optional runtime probe only; no HarfBuzz headers/build dependency.
@extern public unsafe func dlopen(filename : *char, flag : int) : *mut void
@extern public unsafe func dlclose(handle : *mut void) : int
@extern public unsafe func dlsym(handle : *mut void, symbol : *char) : *mut void

type GdkPixbufNewFromDataFn = unsafe (data : *mut u8, colorspace : int, has_alpha : int,
    bits_per_sample : int, width : int, height : int, rowstride : int,
    destroy_fn : *mut void, destroy_data : *mut void) => *mut void
@thread_local @never_destructed var g_pixbuf_lib : *mut void = null
@thread_local @never_destructed var g_pixbuf_new_fn : GdkPixbufNewFromDataFn = null

@retained
public func gdk_pixbuf_unload() {
    unsafe {
        if(g_pixbuf_lib != null) {
            var _c = dlclose(g_pixbuf_lib)
            g_pixbuf_lib = null
        }
        g_pixbuf_new_fn = null
    }
}

@retained
func gdk_pixbuf_new_rgba(data : *mut u8, w : int, h : int, rowstride : int) : *mut void {
    unsafe {
        if(g_pixbuf_new_fn == null && g_pixbuf_lib == null) {
            g_pixbuf_lib = dlopen("libgdk_pixbuf-2.0.so.0\0" as *char, 1)
        }
        if(g_pixbuf_new_fn == null && g_pixbuf_lib != null) {
            g_pixbuf_new_fn = dlsym(g_pixbuf_lib, "gdk_pixbuf_new_from_data\0" as *char) as GdkPixbufNewFromDataFn
        }
        if(g_pixbuf_new_fn == null) { return null }
        return g_pixbuf_new_fn(data, 0, 1, 8, w, h, rowstride, null, null)
    }
}

@retained
public func runtime_harfbuzz_available() : bool {
    unsafe {
        var h=dlopen("libharfbuzz.so.0\0" as *char,2)
        if(h==null){return false}
        var _=dlclose(h)
        return true
    }
}
