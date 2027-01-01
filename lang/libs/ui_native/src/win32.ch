// P3.3 Windows Win32 native host for the shared UI pipeline.
//
// The render pipeline is identical to the GTK/headless path: HeadlessState,
// ViewBuilder/reconcile/layout/display/raster into the shared ColorBuffer.
// This file owns the real Win32 window integration: the window is created by
// the shared `window` library, its window procedure is subclassed only to add
// WM_PAINT/WM_ERASEBKGND/Unicode text/wheel/focus handling, and frames are
// presented through Win32Presenter's DIB section via GDI BitBlt.
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_native {

// ---------------------------------------------------------------------------
// Host callback shapes (same as the GTK host)
// ---------------------------------------------------------------------------

public type Win32StartFn = (app : *mut void, frame : *FrameInfo, ctx : *mut UiCtx) => Result<Unit,UiError>
public type Win32ViewFn = (app : *mut void, frame : *FrameInfo, b : *mut ViewBuilder) => Result<NodeId,UiError>
public type Win32UpdateFn = (app : *mut void, ev : *UiEvent, ctx : *mut UiCtx) => Result<Unit,UiError>
public type Win32DispatchFn = (app : *mut void, state : *mut HeadlessState, ctx : *mut UiCtx, ev : *UiEvent) => Result<Unit,UiError>
public type Win32CloseFn = (app : *mut void, frame : *FrameInfo, ctx : *mut UiCtx) => CloseAction
public type Win32CanvasPaintFn = (app : *mut void, state : *mut HeadlessState, scale : float, ui_before : u32) => Option<UiError>

// ---------------------------------------------------------------------------
// Win32 test plan / deterministic host driver
// ---------------------------------------------------------------------------

@direct_init
public struct Win32TestPlan {
    var quit_after_ms : u32
    var click_after_ms : u32
    var click_x : int
    var click_y : int
    var key_after_ms : u32
    var key_vk : int
    var key_char : u32
    var resize_after_ms : u32
    var resize_w : int
    var resize_h : int
    var close_after_ms : u32
}

@thread_local @never_destructed
var g_win32_plan : Win32TestPlan = zeroed<Win32TestPlan>()

public func set_win32_test_plan(plan : Win32TestPlan) { unsafe { g_win32_plan = plan } }
public func clear_win32_test_plan() {
    unsafe {
        g_win32_plan = Win32TestPlan {
            quit_after_ms : 0u32, click_after_ms : 0u32, click_x : 0, click_y : 0,
            key_after_ms : 0u32, key_vk : 0, key_char : 0u32,
            resize_after_ms : 0u32, resize_w : 0, resize_h : 0,
            close_after_ms : 0u32
        }
    }
}

@thread_local @never_destructed
var g_win32_host : *mut void = null

@direct_init
public struct Win32HostStats {
    var renders : u32
    var presents : u32
    var frames : u32
    var width : u32
    var height : u32
    var scale : float
    var focused : bool
    var close_seen : bool
    var quit_requested : bool
    var last_damage_count : u32
    var last_damage_bounds : Rect
    var full_repaints : u32
    var pixels_converted : u64
    var pixels_painted : u64
    var vsync_waits : u64
    var partial_presents : u64
    var full_presents : u64
}

@thread_local @never_destructed
var g_win32_last_stats : Win32HostStats = zeroed<Win32HostStats>()

public func win32_last_host_stats() : Win32HostStats { unsafe { return g_win32_last_stats } }

// ---------------------------------------------------------------------------
// Small shared helpers (kept local to the Windows host)
// ---------------------------------------------------------------------------

@retained
public func copy_view(v : string_view) : string {
    var out = string()
    out.append_view(&v)
    return out
}

func result_error_unit(r : Result<Unit,UiError>, fallback : UiError) : UiError {
    switch(r) { Err(e) => { return e } Ok(v) => { return fallback } }
    return fallback
}
func result_error_node(r : Result<NodeId,UiError>, fallback : UiError) : UiError {
    switch(r) { Err(e) => { return e } Ok(v) => { return fallback } }
    return fallback
}
func result_error_reconcile(r : Result<ui_internal::ReconcileStats,UiError>, fallback : UiError) : UiError {
    switch(r) { Err(e) => { return e } Ok(v) => { return fallback } }
    return fallback
}
func result_node(r : Result<NodeId,UiError>, fallback : NodeId) : NodeId {
    switch(r) { Err(e) => { return fallback } Ok(v) => { return v } }
    return fallback
}
@retained
public func option_event(o : Option<UiEvent>, fallback : UiEvent) : UiEvent {
    switch(o) { Some(v) => { return v } None() => { } }
    return fallback
}
func option_u64(o : Option<u64>, fallback : u64) : u64 {
    switch(o) { Some(v) => { return v } None() => { } }
    return fallback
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

public func backend_name() : string { return string("win32") }

// ---------------------------------------------------------------------------
// Win32 event mapping (pure, unit-testable)
// ---------------------------------------------------------------------------

public func map_vk(vk : int) : KeyCode {
    switch(vk) {
        0x08 => { return KeyCode.Backspace }
        0x09 => { return KeyCode.Tab }
        0x0D => { return KeyCode.Enter }
        0x1B => { return KeyCode.Escape }
        0x20 => { return KeyCode.Space }
        0x21 => { return KeyCode.PageUp }
        0x22 => { return KeyCode.PageDown }
        0x23 => { return KeyCode.End }
        0x24 => { return KeyCode.Home }
        0x25 => { return KeyCode.Left }
        0x26 => { return KeyCode.Up }
        0x27 => { return KeyCode.Right }
        0x28 => { return KeyCode.Down }
        0x2D => { return KeyCode.Insert }
        0x2E => { return KeyCode.Delete }
        0x2C => { return KeyCode.PrintScreen }
        0x91 => { return KeyCode.ScrollLock }
        0x13 => { return KeyCode.Pause }
        0x5D => { return KeyCode.ContextMenu }
        0xB3 => { return KeyCode.MediaPlayPause }
        0xB2 => { return KeyCode.MediaStop }
        0xB0 => { return KeyCode.MediaNext }
        0xB1 => { return KeyCode.MediaPrev }
        0xAF => { return KeyCode.VolumeUp }
        0xAE => { return KeyCode.VolumeDown }
        0xAD => { return KeyCode.VolumeMute }
        0xBD => { return KeyCode.Minus }
        0xBB => { return KeyCode.Equal }
        0xDB => { return KeyCode.LeftBracket }
        0xDD => { return KeyCode.RightBracket }
        0xDC => { return KeyCode.Backslash }
        0xBA => { return KeyCode.Semicolon }
        0xDE => { return KeyCode.Quote }
        0xBC => { return KeyCode.Comma }
        0xBE => { return KeyCode.Period }
        0xBF => { return KeyCode.Slash }
        0xC0 => { return KeyCode.Backquote }
        0xA0 => { return KeyCode.ShiftLeft }
        0xA1 => { return KeyCode.ShiftRight }
        0xA2 => { return KeyCode.ControlLeft }
        0xA3 => { return KeyCode.ControlRight }
        0xA4 => { return KeyCode.AltLeft }
        0xA5 => { return KeyCode.AltRight }
        0x5B => { return KeyCode.MetaLeft }
        0x5C => { return KeyCode.MetaRight }
        0x14 => { return KeyCode.CapsLock }
        0x6A => { return KeyCode.NumpadMultiply }
        0x6B => { return KeyCode.NumpadAdd }
        0x6D => { return KeyCode.NumpadSubtract }
        0x6E => { return KeyCode.NumpadDecimal }
        0x6F => { return KeyCode.NumpadDivide }
        default => { }
    }
    if(vk >= 0x30 && vk <= 0x39) { return (KeyCode.Digit0 as int + (vk - 0x30)) as KeyCode }
    if(vk >= 0x41 && vk <= 0x5A) { return (KeyCode.A as int + (vk - 0x41)) as KeyCode }
    if(vk >= 0x60 && vk <= 0x69) { return (KeyCode.Numpad0 as int + (vk - 0x60)) as KeyCode }
    if(vk >= 0x70 && vk <= 0x87) { return (KeyCode.F1 as int + (vk - 0x70)) as KeyCode }
    return KeyCode.Unknown
}

func win32_mods_from_event(ev : &window::Event) : Modifiers {
    return Modifiers {
        shift : (ev.modifiers & window::MOD_SHIFT) != 0,
        ctrl : (ev.modifiers & window::MOD_CTRL) != 0,
        alt : (ev.modifiers & window::MOD_ALT) != 0,
        meta : false, caps : false
    }
}

@retained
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
        payload : Payload.None(), modifiers : win32_mods_from_event(ev),
        local_x : ev.x as float / s, local_y : ev.y as float / s,
        timestamp_ms : 0.0, frame : 0u64,
        pointer_button : ev.button as u8,
        scroll_dx : 0.0f, scroll_dy : 0.0f,
        key_code : KeyCode.Unknown, key_repeat : false, text_value : ""
    }
    if(kind == EventKind.Scroll) { out.scroll_dx = ev.scroll_dx as float; out.scroll_dy = ev.scroll_dy as float }
    if(kind == EventKind.KeyDown || kind == EventKind.KeyUp) { out.key_code = map_vk(ev.key) }
    return Option.Some<UiEvent>(out)
}

// ---------------------------------------------------------------------------
// Host state
// ---------------------------------------------------------------------------

// Per-extra-window record (heap allocated; stable address for callbacks).
// Each extra owns its own tree/layout/display/ColorBuffer/DIB and shares the
// primary host's font faces through its layout context.
public struct Win32ExtraWindow {
    var host : *mut void               // host boundary: *mut Win32Host
    var id : WindowId
    var nw : *mut window::NativeWindow
    var hwnd : window::HWND
    var old_wndproc : LONG_PTR
    var subclassed : bool
    var mapped : bool
    var closing : bool
    var title : string
    var spec_w : float
    var spec_h : float
    var state : HeadlessState
    var state_ready : bool
    var tree : ui_internal::SemanticsTree
    var presenter : Win32Presenter
    var width : u32
    var height : u32
    var scale : float
    var frames : u32
    var renders : u32
    var presents : u32
    var damage : ui_internal::DamageState
    var present_damage : vector<Rect>
    var last_damage_count : u32
    var last_damage_bounds : Rect
    var last_scrolled : bool
    var force_full : bool
    var present_full : bool
    var edit_slot : HostEditSlot
    var cursor_value : Cursor
    var cursor_kind : int
    var cursor_applied : bool
    var pending_high_surrogate : u32
    var ime : Win32ImeBridge
}

public struct Win32Host {
    var app : *mut void
    var start_fn : Win32StartFn
    var view_fn : Win32ViewFn
    var dispatch_fn : Win32DispatchFn
    var close_fn : Win32CloseFn
    var canvas_paint_fn : Win32CanvasPaintFn
    var win : *mut window::Window
    var hwnd : window::HWND
    var old_wndproc : LONG_PTR
    var subclassed : bool
    var options : Options
    var state : HeadlessState
    var ctx : UiCtx
    var width : u32
    var height : u32
    var scale : float
    var started : bool
    var quit_requested : bool
    var quit_posted : bool
    var close_seen : bool
    var pending : vector<UiEvent>
    // Heap-owned UTF-8 chunks backing pending TextInput events. Each event's
    // string_view points into one of these objects, which stay at stable
    // addresses until the queue has been drained (no fixed ring/slot reuse).
    var pending_text : vector<string>
    var frames : u32
    var backend : string
    var native_scale : float
    var monitors : u32
    var focused : bool
    var renders : u32
    var presents : u32
    var damage : ui_internal::DamageState
    var present_damage : vector<Rect>
    var last_damage_count : u32
    var last_damage_bounds : Rect
    var last_scrolled : bool
    var force_full_present : bool
    var present_full : bool
    var repair_present : bool
    var clock_ms : double
    var clock_paused : bool
    var clock_rate : double
    var primary : WindowId
    var presenter : Win32Presenter
    var plan : Win32TestPlan
    var plan_start_ms : u64
    var plan_click_done : bool
    var plan_key_done : bool
    var plan_quit_done : bool
    var plan_resize_done : bool
    var plan_close_done : bool
    var quit_after_env_ms : u32
    var env_quit_done : bool
    var cursor_value : Cursor
    var cursor_kind : int
    var cursor_applied : bool
    var pending_high_surrogate : u32
    var timer_id : u32
    var start_ms : u64
    var first_present_ms : u64
    // P3.6a/c Windows multi-window state.
    var extras : vector<*mut Win32ExtraWindow>
    var multi_window : bool
    var extra_created : bool
    var extra_presents : u32
    var extra_destroyed : u32
    var windows_dirty : bool
    var tearing_down : bool
    // Non-zero while a native modal dialog runs its nested message loop; the
    // host timer must not mutate host/window state during that loop.
    var modal_depth : u32
    var ctx_edit_window : WindowId
    var primary_edit_slot : HostEditSlot
    var ime : Win32ImeBridge
    // P5.1/P5.2 debug server + live inspector state (Windows host).
    var tree : ui_internal::SemanticsTree
    var debug : *mut ui_debug::DebugServer
    var debug_error_logged : bool
    var inspector : ui_debug::InspectorHostState
    var inspector_revision : u64
}

// ---------------------------------------------------------------------------
// Host helpers
// ---------------------------------------------------------------------------

public unsafe func win32_host_modal_enter() {
    unsafe {
        var hp = win32_host_current()
        if(hp != null && hp.modal_depth < 0xFFFFFFFFu32) { hp.modal_depth = hp.modal_depth + 1u32 }
    }
}
public unsafe func win32_host_modal_leave() {
    unsafe {
        var hp = win32_host_current()
        if(hp != null && hp.modal_depth > 0u32) { hp.modal_depth = hp.modal_depth - 1u32 }
    }
}
public unsafe func win32_host_modal_active() : bool {
    unsafe {
        var hp = win32_host_current()
        return hp != null && hp.modal_depth > 0u32
    }
}

@retained
public func win32_host_current() : *mut Win32Host {
    unsafe { return g_win32_host as *mut Win32Host }
}

@retained
func win32_extra_at(hp : *mut Win32Host, index : u32) : *mut Win32ExtraWindow {
    unsafe {
        if(hp == null) { return null }
        if(index as size_t >= hp.extras.size()) { return null }
        return hp.extras.get_ptr(index as size_t)[0]
    }
}

@retained
func win32_extra_for(hp : *mut Win32Host, id : WindowId) : *mut Win32ExtraWindow {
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

@retained
func win32_extra_for_hwnd(hp : *mut Win32Host, hwnd : window::HWND) : *mut Win32ExtraWindow {
    unsafe {
        if(hp == null || hwnd == null) { return null }
        var i : size_t = 0u
        while(i < hp.extras.size()) {
            var ew = hp.extras.get_ptr(i)[0]
            if(ew != null && ew.hwnd == hwnd) { return ew }
            i = i + 1u
        }
        return null
    }
}

@retained
func win32_host_window_state(hp : *mut Win32Host, id : WindowId) : *mut HeadlessState {
    unsafe {
        if(hp == null) { return null }
        if(id.equals_window(hp.primary)) { return &raw mut hp.state }
        var ew = win32_extra_for(hp, id)
        if(ew == null || !ew.state_ready) { return null }
        return &raw mut ew.state
    }
}

// Move the active edit model between UiCtx and its owning window, matching the
// GTK host's per-window edit/IME ownership.
@retained
func win32_host_bind_edit(hp : *mut Win32Host, window_id : WindowId) {
    unsafe {
        if(hp == null) { return }
        if(hp.ctx_edit_window.equals_window(window_id)) { return }
        if(hp.ctx_edit_window.equals_window(hp.primary)) {
            ui_ctx_take_edit_into(&mut hp.ctx, &raw mut hp.primary_edit_slot)
        } else {
            var old = win32_extra_for(hp, hp.ctx_edit_window)
            if(old != null) { ui_ctx_take_edit_into(&mut hp.ctx, &raw mut old.edit_slot) }
        }
        if(window_id.equals_window(hp.primary)) {
            ui_ctx_put_edit_from(&mut hp.ctx, &raw mut hp.primary_edit_slot)
        } else {
            var ew = win32_extra_for(hp, window_id)
            if(ew != null) { ui_ctx_put_edit_from(&mut hp.ctx, &raw mut ew.edit_slot) }
        }
        hp.ctx_edit_window = window_id
    }
}

@retained
func win32_host_bind_ctx_window(hp : *mut Win32Host, st : *mut HeadlessState, window_id : WindowId) {
    unsafe {
        if(hp == null || st == null) { return }
        ui_ctx_bind_host_window(&mut hp.ctx, window_id, st.frame, st.viewport, st.stats, st.focus_key)
        win32_host_bind_edit(hp, window_id)
    }
}

@retained
func win32_host_store_ctx_window(hp : *mut Win32Host, st : *mut HeadlessState, window_id : WindowId) {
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

func win32_invalidate(host : *mut Win32Host) {
    unsafe {
        var hp = host
        if(hp == null || hp.hwnd == null) { return }
        var _r = InvalidateRect(hp.hwnd, null, 0)
    }
}

func win32_invalidate_window(host : *mut Win32Host, id : WindowId) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        if(id.equals_window(hp.primary)) { win32_invalidate(hp); return }
        var ew = win32_extra_for(hp, id)
        if(ew != null && ew.hwnd != null) {
            var _r = InvalidateRect(ew.hwnd, null, 0)
        }
    }
}

func win32_host_apply_cursor(host : *mut Win32Host, c : Cursor) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        var kind = win32_cursor_window_kind(c)
        if(hp.cursor_applied && hp.cursor_kind == kind) { return }
        if(hp.win != null) {
            var w = unsafe(&mut *hp.win)
            w.set_cursor(kind)
        }
        hp.presenter.set_cursor(c)
        hp.cursor_applied = true
        hp.cursor_kind = kind
        hp.cursor_value = c
    }
}

func win32_extra_apply_cursor(host : *mut Win32Host, ew : *mut Win32ExtraWindow, c : Cursor) {
    unsafe {
        if(host == null || ew == null) { return }
        var kind = win32_cursor_window_kind(c)
        if(ew.cursor_applied && ew.cursor_kind == kind) { return }
        if(ew.nw != null) { window::raw::window_set_cursor(ew.nw, kind) }
        ew.presenter.set_cursor(c)
        ew.cursor_applied = true
        ew.cursor_kind = kind
        ew.cursor_value = c
    }
}

func win32_host_update_pointer_cursor_window(host : *mut Win32Host, id : WindowId, local_x : float, local_y : float) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        var st = win32_host_window_state(hp, id)
        if(st == null) { return }
        var hit = headless_hit_current(&*st, Point { x : local_x, y : local_y })
        var c = ui_internal::hit_cursor(hit)
        if(id.equals_window(hp.primary)) {
            win32_host_apply_cursor(hp, c)
        } else {
            var ew = win32_extra_for(hp, id)
            if(ew != null) { win32_extra_apply_cursor(hp, ew, c) }
        }
    }
}

func win32_host_update_pointer_cursor(host : *mut Win32Host, local_x : float, local_y : float) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        win32_host_update_pointer_cursor_window(hp, hp.primary, local_x, local_y)
    }
}

@retained
func win32_host_reset(host : *mut Win32Host, w : u32, h : u32) : bool {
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
        hp.damage.reset()
        hp.present_damage.clear()
        hp.present_full = true
        hp.force_full_present = true
        hp.state.dirty = true
        var rr = hp.presenter.resize(w, h, hp.scale)
        return rr is Result.Ok
    }
}

@retained
public unsafe func win32_free_pending_text(hp : *mut Win32Host) {
    unsafe {
        if(hp == null) { return }
        hp.pending_text.clear()
    }
}

@retained
func win32_store_pending_text(hp : *mut Win32Host, view : string_view) : string_view {
    unsafe {
        var chunk = string()
        chunk.reserve(64u)
        chunk.append_view(&view)
        hp.pending_text.push(chunk)
        var last = hp.pending_text.size() - 1u
        var stored = hp.pending_text.get_ptr(last)
        return stored.to_view()
    }
}

@retained
public unsafe func win32_host_enqueue_text_window(host : *mut Win32Host, text : string_view, mods : Modifiers, window_id : WindowId) {
    unsafe {
        var hp = host
        if(hp == null || text.size() == 0u) { return }
        if(hp.debug != null) {
            var re = headless_event_base(EventKind.TextInput, 0.0f, 0.0f, mods)
            re.window = window_id
            re.text_value = text
            re.payload = Payload.Text(TextPayload { text : text })
            win32_debug_record_ui(hp, &re)
        }
        // Split long IME commits into bounded TextInput events, but never in
        // the middle of a UTF-8 multi-byte sequence. Chunks are heap-owned and
        // live until the pending queue is fully drained.
        var off : size_t = 0u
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
            var view = win32_store_pending_text(hp, sv)
            if(view.size() == 0u) { break }
            var e = headless_event_base(EventKind.TextInput, 0.0f, 0.0f, mods)
            e.window = window_id
            e.text_value = view
            e.payload = Payload.Text(TextPayload { text : view })
            hp.pending.push(e)
            off = off + n
        }
        var st = win32_host_window_state(hp, window_id)
        if(st != null) { st.dirty = true } else { hp.state.dirty = true }
        win32_invalidate_window(hp, window_id)
    }
}

func win32_host_enqueue_text(host : *mut Win32Host, text : string_view, mods : Modifiers) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        win32_host_enqueue_text_window(hp, text, mods, hp.primary)
    }
}

@retained
public unsafe func win32_host_enqueue_command_window(host : *mut Win32Host, command : CommandId, window_id : WindowId) {
    unsafe {
        var hp = host
        if(hp == null || !command.is_valid()) { return }
        var e = headless_event_base(EventKind.Command, 0.0f, 0.0f,
            Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false })
        e.window = window_id
        e.payload = Payload.Command(CommandPayload { id : command, value : 0.0f, has_value : false })
        win32_debug_record_ui(hp, &e)
        hp.pending.push(e)
        var st = win32_host_window_state(hp, window_id)
        if(st != null) { st.dirty = true } else { hp.state.dirty = true }
        win32_invalidate_window(hp, window_id)
    }
}

@retained
public unsafe func win32_host_enqueue_command(host : *mut Win32Host, command : CommandId) {
    unsafe {
        if(host == null) { return }
        win32_host_enqueue_command_window(host, command, host.primary)
    }
}

func win32_host_hwnd_for_command(hp : *mut Win32Host, window_id : WindowId) : window::HWND {
    unsafe {
        if(hp == null) { return null }
        if(window_id.equals_window(hp.primary)) { return hp.hwnd }
        var ew = win32_extra_for(hp, window_id)
        if(ew == null) { return null }
        return ew.hwnd
    }
}

public unsafe func win32_host_window_hwnd(host : *mut Win32Host, id : WindowId) : window::HWND {
    unsafe { return win32_host_hwnd_for_command(host, id) }
}

// HWND of the window currently bound to UiCtx while an app callback runs
// (primary outside callbacks, or the extra window that produced the event).
public unsafe func win32_host_active_window_hwnd(host : *mut Win32Host) : window::HWND {
    unsafe {
        if(host == null) { return null }
        var id = host.ctx.window()
        var h = win32_host_hwnd_for_command(host, id)
        if(h != null) { return h }
        return host.hwnd
    }
}

func win32_host_enqueue_text_for_window(host : *mut Win32Host, text : string_view, mods : Modifiers, window_id : WindowId) {
    unsafe { win32_host_enqueue_text_window(host, text, mods, window_id) }
}

@retained
func win32_host_enqueue_requested_frame(host : *mut Win32Host, st : *mut HeadlessState, window_id : WindowId) {
    unsafe {
        var hp = host
        if(hp == null || st == null || hp.quit_requested) { return }
        if(!st.frame_requested || st.frame_queued) { return }
        var mods = Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false }
        var fe = headless_event_base(EventKind.Frame, 0.0f, 0.0f, mods)
        fe.window = window_id
        fe.frame = st.frame.frame
        fe.timestamp_ms = st.frame.now_ms
        hp.pending.push(fe)
        st.frame_queued = true
        st.frame_requested = false
    }
}

@retained
public unsafe func win32_host_dispatch_pending(host : *mut Win32Host) {
    unsafe {
        var hp = host
        if(hp.pending.size() == 0u32) { return }
        var i : size_t = 0u
        while(i < hp.pending.size()) {
            var ev = unsafe(*hp.pending.get_ptr(i))
            var w = ev.window
            var st = win32_host_window_state(hp, w)
            if(st == null) { w = hp.primary; st = &raw mut hp.state; ev.window = w }
            if(ev.kind == EventKind.Frame) { st.frame_queued = false }
            win32_host_bind_ctx_window(hp, st, w)
            var r = hp.dispatch_fn(hp.app, st, &raw mut hp.ctx, &raw mut ev)
            win32_host_ime_sync_candidate(hp, w)
            win32_host_store_ctx_window(hp, st, w)
            if(ui_ctx_take_frame_request(&mut hp.ctx)) {
                if(!st.frame_queued) { st.frame_requested = true }
                st.dirty = true
                win32_invalidate_window(hp, w)
            }
            i = i + 1u
            if(r is Result.Err) {
                st.last_error = Option.Some<UiError>(result_error_unit(r, UiError.make(ErrorCode.Internal, "dispatch corrupt")))
                break
            }
        }
        // Remove only the consumed prefix (including the failed event). Events
        // queued while dispatching and events after an error stay pending for
        // the next drain instead of being dropped by an unconditional clear.
        if(i >= hp.pending.size()) {
            hp.pending.clear()
            win32_free_pending_text(hp)
        } else {
            var removed : size_t = 0u
            while(removed < i) { hp.pending.remove(0u); removed = removed + 1u }
        }
        win32_host_bind_ctx_window(hp, &raw mut hp.state, hp.primary)
        hp.windows_dirty = true
        var reported = ui_ctx_reported(&mut hp.ctx)
        if(reported.is_some()) { hp.state.last_error = reported }
        if(ui_ctx_quit(&hp.ctx)) { hp.quit_requested = true }
        hp.state.theme = ui_ctx_theme(&hp.ctx)
        hp.state.frame.text_scale = hp.ctx.text_scale()
        if(hp.state.error_active) { hp.state.focus_key = Option.Some<Key>(headless_error_retry_key()) }
        if(hp.state.dirty) { win32_invalidate(hp) }
    }
}

func win32_host_error_view(host : *mut Win32Host) {
    unsafe {
        var hp = host
        ui_internal::reset_view_builder(&mut hp.state.builder)
        var root = ui_internal::view_root(&hp.state.builder)
        hp.state.builder.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var card = hp.state.builder.column(key("__win32_error"), Style.new().width(Dim.Px(300.0f)).height(Dim.Px(120.0f)).background(ColorToken.SurfaceRaised).border(Border { width : 2.0f, color : ColorToken.Danger }).radius(Radius.MD))
        hp.state.builder.child(root, card)
    }
}

@retained
public unsafe func win32_host_render(host : *mut Win32Host) : bool {
    unsafe {
        var hp = host
        if(!hp.state.dirty) { return false }
        var _insp = win32_inspector_refresh(hp)
        var inspector_on = hp.debug != null && hp.inspector.enabled
        var rc : window::RECT
        if(GetClientRect(hp.hwnd, &raw mut rc)) {
            var nw = (rc.right - rc.left) as u32
            var nh = (rc.bottom - rc.top) as u32
            if(nw > 0u32 && nh > 0u32 && (nw != hp.width || nh != hp.height)) {
                var _r = win32_host_reset(hp, nw, nh)
            }
        }
        if(hp.width == 0u32 || hp.height == 0u32) { return false }
        var render_start = clock()
        hp.state.frame.window = hp.primary
        hp.state.frame.frame = hp.frames as u64
        hp.state.frame.viewport = hp.state.viewport
        hp.state.frame.focused = hp.focused
        if(hp.options.fixed_time) { hp.state.frame.now_ms = 0.0 } else { hp.state.frame.now_ms = hp.clock_ms }
        win32_host_bind_ctx_window(hp, &raw mut hp.state, hp.primary)
        var ctext = ui_internal::text_context_from_set(&raw mut hp.state.font_set)
        ctext.set_shaper(hp.options.shaper)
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
            hp.windows_dirty = true
        }
        win32_host_bind_ctx_window(hp, &raw mut hp.state, hp.primary)
        win32_host_dispatch_pending(hp)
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
            win32_host_error_view(hp)
        } else {
            var vr = hp.view_fn(hp.app, &hp.state.frame as *FrameInfo, &mut hp.state.builder as *mut ViewBuilder)
            if(vr is Result.Err) {
                hp.state.last_error = Option.Some<UiError>(result_error_node(vr, UiError.make(ErrorCode.Internal, "view corrupt")))
                win32_host_error_view(hp)
            } else {
                var root = result_node(vr, zeroed<NodeId>())
                if(root.is_valid() && hp.scale != 1.0f) { hp.state.builder.transform(root, Transform2D.scale(hp.scale, hp.scale)) }
                if(!root.is_valid() || ui_internal::view_diagnostic_count(&hp.state.builder) != 0u32) {
                    hp.state.last_error = Option.Some<UiError>(UiError.make(ErrorCode.Layout, "view rejected"))
                    win32_host_error_view(hp)
                } else {
                    var be = ui_internal::view_first_error(&hp.state.builder)
                    if(be.is_some()) {
                        hp.state.last_error = be
                        win32_host_error_view(hp)
                    }
                }
            }
        }
        var rec = ui_internal::reconcile(&mut hp.state.retained, &hp.state.builder)
        if(rec is Result.Err) {
            hp.state.last_error = Option.Some<UiError>(result_error_reconcile(rec, UiError.make(ErrorCode.Internal, "reconcile corrupt")))
            win32_host_error_view(hp)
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
            win32_host_error_view(hp)
            _ls = ui_internal::layout_run(&mut hp.state.layout, &hp.state.builder, &hp.state.layout_ctx, &hp.state.theme)
        }
        var layout_us = (clock() - layout_start) as double
        ui_internal::semantics_build_into(&mut hp.tree, &hp.state.builder, &hp.state.layout, &hp.state.theme, hp.state.viewport.size, hp.state.focus_key)
        var highlight_on = false
        if(hp.debug != null) { highlight_on = hp.debug.highlight_prepare(&hp.tree, hp.state.frame.frame) }
        var paint_start = clock()
        var _commands = ui_internal::display_build(&mut hp.state.display, &hp.state.builder, &hp.state.layout, &hp.state.theme, &hp.state.layout_ctx.text, Size.new(hp.width as float, hp.height as float))
        hp.ctx.render_edit_overlay(&raw mut hp.state.display, &hp.state.builder, &hp.state.layout, &hp.state.layout_ctx.text, &hp.state.theme, hp.state.frame.now_ms, hp.options.reduced_motion)
        var ui_before_cmds = hp.state.display.list.commands.size() as u32
        var paint_err = hp.canvas_paint_fn(hp.app, &raw mut hp.state, hp.scale, ui_before_cmds)
        if(paint_err.is_some()) {
            hp.state.last_error = paint_err
            win32_host_error_view(hp)
            var _ls2 = ui_internal::layout_run(&mut hp.state.layout, &hp.state.builder, &hp.state.layout_ctx, &hp.state.theme)
            var _c2 = ui_internal::display_build(&mut hp.state.display, &hp.state.builder, &hp.state.layout, &hp.state.theme, &hp.state.layout_ctx.text, Size.new(hp.width as float, hp.height as float))
            hp.ctx.render_edit_overlay(&raw mut hp.state.display, &hp.state.builder, &hp.state.layout, &hp.state.layout_ctx.text, &hp.state.theme, hp.state.frame.now_ms, hp.options.reduced_motion)
            hp.state.display.canvas_ranges.clear()
            hp.state.display.canvas_paint_keys.clear()
        }
        var force_full = hp.force_full_present || hp.repair_present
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
        hp.state.stats.paint_us = (clock() - paint_start) as double
        hp.state.stats.nodes = ui_internal::view_node_count(&hp.state.builder)
        hp.state.stats.visited = hp.state.stats.nodes
        hp.state.stats.layout_nodes = ui_internal::layout_node_count(&hp.state.layout)
        hp.state.stats.glyphs = ui_internal::display_glyph_count(&hp.state.display)
        if(inspector_on) {
            var live_us = build_us + layout_us + hp.state.stats.paint_us
            var live_fps = 0.0
            if(live_us > 0.0) { live_fps = 1000000.0 / live_us }
            var _drawn = hp.debug.render_live(&mut hp.state.buffer, &hp.tree, &hp.state.layout,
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
        var highlight_drawn = false
        if(hp.debug != null) {
            highlight_drawn = hp.debug.highlight_draw(&mut hp.state.buffer, &hp.tree,
                hp.scale, hp.state.frame.frame)
        }
        if(highlight_on || highlight_drawn) {
            hp.present_full = true
            hp.present_damage.clear()
            hp.present_damage.push(Rect.new(0.0f, 0.0f, hp.width as float, hp.height as float))
            hp.last_damage_bounds = Rect.new(0.0f, 0.0f, hp.width as float, hp.height as float)
            hp.last_damage_count = 1u32
        }
        hp.force_full_present = false
        hp.frames = hp.frames + 1u32
        hp.renders = hp.renders + 1u32
        if(!hp.options.fixed_time && !hp.clock_paused) {
            hp.clock_ms = hp.clock_ms + 16.0 * hp.clock_rate
        }
        if(ui_ctx_take_frame_request(&mut hp.ctx) && !hp.state.frame_queued) { hp.state.frame_requested = true }
        win32_host_enqueue_requested_frame(hp, &raw mut hp.state, hp.primary)
        hp.state.dirty = hp.state.frame_queued || hp.state.frame_requested || (hp.state.display.anim.active() && !hp.clock_paused)
        if(hp.state.frame_queued || hp.state.frame_requested) { win32_invalidate(hp) }
        return true
    }
}

@retained
public unsafe func win32_host_present_to(host : *mut Win32Host, hdc : window::HDC) : bool {
    unsafe {
        var hp = host
        if(hp == null || hp.presenter.is_closed()) { return false }
        var present_start = clock()
        var r = hp.presenter.present_to(hp.present_damage.as_span(), hdc)
        if(r is Result.Err) { return false }
        hp.presents = hp.presents + 1u32
        hp.last_damage_count = hp.presenter.damage_count()
        hp.last_damage_bounds = hp.presenter.damage_bounds()
        // The presenter may force a full-frame present even when the host
        // damage set was empty (no-change frame). Keep host frame accounting
        // and damage/tile stats consistent with the actual present.
        var was_full = hp.presenter.last_full_present()
        hp.present_full = was_full
        if(was_full) {
            hp.state.stats.full_repaints = 1u32
            hp.state.stats.tiles_painted = ((hp.width + 63u32) / 64u32) * ((hp.height + 63u32) / 64u32)
            hp.state.stats.paint_bytes = (hp.width as u64) * (hp.height as u64) * 4u64
        } else {
            hp.state.stats.full_repaints = 0u32
        }
        hp.state.stats.present_us = (clock() - present_start) as double
        if(hp.first_present_ms == 0u64) { hp.first_present_ms = win32_now_ms() }
        return true
    }
}

func win32_host_after_frame(host : *mut Win32Host) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        var should_quit = hp.quit_requested || (hp.options.max_frames > 0u32 && hp.frames >= hp.options.max_frames)
        if(should_quit && !hp.quit_posted) {
            hp.quit_posted = true
            window::raw::window_quit()
        }
    }
}

func win32_host_on_paint(host : *mut Win32Host, hdc : window::HDC) {
    unsafe {
        var hp = host
        if(hp == null || hdc == null) { return }
        var rendered = win32_host_render(hp)
        if(rendered) {
            var _p = win32_host_present_to(hp, hdc)
        } else {
            var _b = hp.presenter.blit_to(hdc)
        }
        if(hp.windows_dirty && !hp.tearing_down) {
            win32_host_sync_windows(hp)
            win32_host_bind_ctx_window(hp, &raw mut hp.state, hp.primary)
        }
        win32_debug_note_errors(hp)
        win32_debug_publish(hp)
        win32_host_after_frame(hp)
    }
}

func win32_host_on_timer(host : *mut Win32Host) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        if(hp.modal_depth > 0u32) { return }
        win32_debug_tick(hp)
        if(hp.windows_dirty && !hp.tearing_down) {
            win32_host_sync_windows(hp)
            win32_host_bind_ctx_window(hp, &raw mut hp.state, hp.primary)
        }
        var now = win32_now_ms()
        win32_plan_tick(hp, now)
        if(hp.quit_after_env_ms > 0u32 && !hp.env_quit_done) {
            var elapsed = win32_elapsed(now, hp.start_ms)
            if(elapsed >= hp.quit_after_env_ms as u64) { hp.env_quit_done = true; hp.quit_requested = true }
        }
        // Drain queued input (including extra-window events) here instead of
        // waiting for a primary repaint. Dispatch may mark the window registry
        // dirty; apply that after dispatch so windows are not mutated while the
        // pending queue is being walked.
        if(hp.pending.size() > 0u32) { win32_host_dispatch_pending(hp) }
        if(hp.windows_dirty && !hp.tearing_down) {
            win32_host_sync_windows(hp)
            win32_host_bind_ctx_window(hp, &raw mut hp.state, hp.primary)
        }
        if(hp.pending.size() > 0u32) { hp.state.dirty = true }
        var anim = hp.state.display.anim.active() && !hp.clock_paused
        if(hp.state.dirty || anim) { win32_invalidate(hp) }
        var extra_anim = false
        var i : size_t = 0u
        while(i < hp.extras.size()) {
            var ew = hp.extras.get_ptr(i)[0]
            if(ew != null && ew.state_ready && !ew.closing) {
                var eanim = ew.state.display.anim.active() && !hp.clock_paused
                if(eanim) { extra_anim = true }
                if((ew.state.dirty || eanim) && ew.hwnd != null) {
                    var _ir = InvalidateRect(ew.hwnd, null, 0)
                }
            }
            i = i + 1u
        }
        if(extra_anim && !hp.options.fixed_time && !hp.clock_paused && !anim) {
            hp.clock_ms = hp.clock_ms + 16.0 * hp.clock_rate
        }
        win32_host_after_frame(hp)
    }
}

@retained
func win32_timer_proc(hwnd : window::HWND, msg : UINT, timer_id : WPARAM, lp : LPARAM) {
    unsafe {
        var hp = g_win32_host as *mut Win32Host
        if(hp != null) { win32_host_on_timer(hp) }
    }
}

func win32_elapsed(now : u64, start : u64) : u64 {
    if(now >= start) { return now - start }
    return 0u64
}

func win32_make_lparam(x : int, y : int) : LPARAM {
    var lo = (x as u64) & 0xFFFFu64
    var hi = ((y as u64) & 0xFFFFu64) << 16u64
    return (lo | hi) as LPARAM
}

func win32_plan_tick(host : *mut Win32Host, now : u64) {
    unsafe {
        var hp = host
        if(hp == null || hp.hwnd == null) { return }
        var plan = hp.plan
        var elapsed = win32_elapsed(now, hp.plan_start_ms)
        if(plan.click_after_ms > 0u32 && !hp.plan_click_done && elapsed >= plan.click_after_ms as u64) {
            hp.plan_click_done = true
            var lp = win32_make_lparam(plan.click_x, plan.click_y)
            var _d = PostMessageW(hp.hwnd, 0x0201 as UINT, 1 as WPARAM, lp)
            var _u = PostMessageW(hp.hwnd, 0x0202 as UINT, 0 as WPARAM, lp)
        }
        if(plan.key_after_ms > 0u32 && !hp.plan_key_done && elapsed >= plan.key_after_ms as u64) {
            hp.plan_key_done = true
            if(plan.key_vk > 0) {
                var vk = plan.key_vk as WPARAM
                var _kd = PostMessageW(hp.hwnd, 0x0100 as UINT, vk, 0 as LPARAM)
                var _ku = PostMessageW(hp.hwnd, 0x0101 as UINT, vk, 0 as LPARAM)
            }
            if(plan.key_char > 0u32) {
                var _kc = PostMessageW(hp.hwnd, 0x0102 as UINT, plan.key_char as WPARAM, 1 as LPARAM)
            }
        }
        if(plan.resize_after_ms > 0u32 && !hp.plan_resize_done && elapsed >= plan.resize_after_ms as u64) {
            hp.plan_resize_done = true
            if(plan.resize_w > 0 && plan.resize_h > 0) {
                var _r = SetWindowPos(hp.hwnd, null, 0, 0, plan.resize_w, plan.resize_h, WIN32_SWP_NOMOVE | WIN32_SWP_NOZORDER)
            }
        }
        if(plan.quit_after_ms > 0u32 && !hp.plan_quit_done && elapsed >= plan.quit_after_ms as u64) {
            hp.plan_quit_done = true
            hp.quit_requested = true
        }
        if(plan.close_after_ms > 0u32 && !hp.plan_close_done && elapsed >= plan.close_after_ms as u64) {
            hp.plan_close_done = true
            var _c = PostMessageW(hp.hwnd, 0x0010 as UINT, 0 as WPARAM, 0 as LPARAM)
        }
    }
}

func win32_parse_u32(v : string_view) : u32 {
    var n : u32 = 0u32
    var i : size_t = 0u
    while(i < v.size()) {
        var c = unsafe(v.data()[i]) as u8
        if(c < 48u8 || c > 57u8) { return 0u32 }
        var next = n * 10u32 + (c as u32 - 48u32)
        if(next < n) { return 0u32 }
        n = next
        if(n > 600000u32) { return 0u32 }
        i = i + 1u
    }
    return n
}

public func win32_quit_after_env_ms() : u32 {
    var key = string_view("CHEMICAL_UI_QUIT_AFTER_MS")
    var got = std::get_env(&key)
    switch(got) {
        Some(v) => { if(v.size() > 0u) { return win32_parse_u32(v.to_view()) } }
        None() => { }
    }
    return 0u32
}

public unsafe func win32_host_on_resize(host : *mut Win32Host, w : int, h : int) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        if(w > 0 && h > 0) {
            var nw = w as u32
            var nh = h as u32
            if(nw != hp.width || nh != hp.height) { var _r = win32_host_reset(hp, nw, nh) }
            hp.state.dirty = true
            win32_invalidate(hp)
        }
    }
}

public unsafe func win32_host_on_close_request(host : *mut Win32Host) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        hp.close_seen = true
        hp.quit_requested = true
        // The shared window proc destroys the HWND immediately after this
        // callback; its WM_DESTROY handler posts the single WM_QUIT for the
        // running message loop. Posting a second WM_QUIT here would leave a
        // stale quit message for a later loop in the same process.
        hp.quit_posted = true
    }
}

@retained
public unsafe func win32_host_event_window(host : *mut Win32Host, ev : &window::Event, window_id : WindowId) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        // P5.5 pointer pick: while the inspector is enabled with pick on, a
        // primary click selects the live semantics node and is consumed.
        if(hp.debug != null && window_id.equals_window(hp.primary) &&
           (ev.kind == window::EVENT_MOUSE_DOWN || ev.kind == window::EVENT_MOUSE_UP)) {
            var _ir = win32_inspector_refresh(hp)
            if(hp.inspector.enabled && hp.inspector.pick) {
                if(ev.kind == window::EVENT_MOUSE_DOWN) {
                    var _picked = win32_inspector_pick_device(hp, ev.x as float, ev.y as float)
                    return
                }
                return
            }
        }
        if(ev.kind == window::EVENT_CHAR) {
            var ch = ev.key_char
            if(ch >= 32u8 && ch < 127u8) {
                var tmp : [2]char
                tmp[0] = ch as char
                tmp[1] = 0 as char
                var view = unsafe(string_view.make_no_len(&raw mut tmp[0]))
                win32_host_enqueue_text_window(hp, view, win32_mods_from_event(ev), window_id)
            }
            return
        }
        var st = win32_host_window_state(hp, window_id)
        var sc = hp.scale
        if(st != null) { sc = st.frame.scale }
        var mapped = map_window_event(ev, sc)
        if(mapped.is_some()) {
            var ue = option_event(mapped, UiEvent {
                window : zeroed<WindowId>(), key : zeroed<Key>(), kind : EventKind.Frame,
                payload : Payload.None(),
                modifiers : Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false },
                local_x : 0.0f, local_y : 0.0f, timestamp_ms : 0.0, frame : 0u64,
                pointer_button : 0u8, scroll_dx : 0.0f, scroll_dy : 0.0f,
                key_code : KeyCode.Unknown, key_repeat : false, text_value : ""
            })
            ue.window = window_id
            if(ue.kind == EventKind.PointerMove) {
                win32_host_update_pointer_cursor_window(hp, window_id, ue.local_x, ue.local_y)
            }
            win32_debug_record_ui(hp, &ue)
            hp.pending.push(ue)
            if(st != null) { st.dirty = true } else { hp.state.dirty = true }
            win32_invalidate_window(hp, window_id)
        }
    }
}

@retained
public unsafe func win32_host_event(host : *mut Win32Host, ev : &window::Event) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        win32_host_event_window(hp, ev, hp.primary)
    }
}

unsafe func win32_utf8_encode(cp : u32, out : *mut u8) : u32 {
    unsafe {
        if(cp < 0x80u32) {
            out[0] = cp as u8
            return 1u32
        }
        if(cp < 0x800u32) {
            out[0] = (0xC0u32 | (cp >> 6u32)) as u8
            out[1] = (0x80u32 | (cp & 0x3Fu32)) as u8
            return 2u32
        }
        if(cp < 0x10000u32) {
            out[0] = (0xE0u32 | (cp >> 12u32)) as u8
            out[1] = (0x80u32 | ((cp >> 6u32) & 0x3Fu32)) as u8
            out[2] = (0x80u32 | (cp & 0x3Fu32)) as u8
            return 3u32
        }
        out[0] = (0xF0u32 | (cp >> 18u32)) as u8
        out[1] = (0x80u32 | ((cp >> 12u32) & 0x3Fu32)) as u8
        out[2] = (0x80u32 | ((cp >> 6u32) & 0x3Fu32)) as u8
        out[3] = (0x80u32 | (cp & 0x3Fu32)) as u8
        return 4u32
    }
}

public unsafe func win32_host_on_char_window(host : *mut Win32Host, window_id : WindowId, cp : u32) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        var ew = win32_extra_for(hp, window_id)
        // An event for a destroyed/unknown extra window must not fall through
        // into the primary window's UTF-16 surrogate state.
        if(ew == null && !window_id.equals_window(hp.primary)) { return }
        var was_high = hp.pending_high_surrogate
        if(ew != null) { was_high = ew.pending_high_surrogate }
        var code = cp
        if(cp >= 0xD800u32 && cp <= 0xDBFFu32) {
            if(ew != null) { ew.pending_high_surrogate = cp } else { hp.pending_high_surrogate = cp }
            return
        }
        if(cp >= 0xDC00u32 && cp <= 0xDFFFu32) {
            if(was_high != 0u32) {
                code = 0x10000u32 + ((was_high - 0xD800u32) << 10u32) + (cp - 0xDC00u32)
            } else {
                return
            }
            if(ew != null) { ew.pending_high_surrogate = 0u32 } else { hp.pending_high_surrogate = 0u32 }
        } else {
            if(ew != null) { ew.pending_high_surrogate = 0u32 } else { hp.pending_high_surrogate = 0u32 }
        }
        if(code < 32u32 || code == 127u32) { return }
        var buf : [4]u8
        var n = win32_utf8_encode(code, &raw mut buf[0])
        var tmp : [5]char
        var i : u32 = 0u32
        while(i < n) { tmp[i as size_t] = buf[i as size_t] as char; i = i + 1u32 }
        tmp[n as size_t] = 0 as char
        var view = unsafe(string_view.make_no_len(&raw mut tmp[0]))
        win32_host_enqueue_text_window(hp, view, Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false }, window_id)
    }
}

func win32_host_on_char(host : *mut Win32Host, cp : u32) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        win32_host_on_char_window(hp, hp.primary, cp)
    }
}

func win32_host_on_wheel_window(host : *mut Win32Host, window_id : WindowId, hwnd : window::HWND, msg : UINT, wp : WPARAM, lp : LPARAM) {
    unsafe {
        var hp = host
        if(hp == null || hwnd == null) { return }
        var lpv = lp as i64
        var raw_x = lpv & 0xFFFF
        var raw_y = (lpv >> 16) & 0xFFFF
        if(raw_x >= 32768) { raw_x = raw_x - 65536 }
        if(raw_y >= 32768) { raw_y = raw_y - 65536 }
        var pt = window::POINT { x : raw_x as int32_t, y : raw_y as int32_t }
        var _ok = ScreenToClient(hwnd, &raw mut pt)
        var delta_u = ((wp as u64) >> 16u64) & 0xFFFFu64
        var delta : int = delta_u as int
        if(delta >= 32768) { delta = delta - 65536 }
        var ev = window::Event.make()
        ev.kind = window::EVENT_MOUSE_WHEEL
        ev.x = pt.x as int
        ev.y = pt.y as int
        var scrolled = (delta * 100) / 120
        if(msg == WIN32_WM_MOUSEHWHEEL) { ev.scroll_dx = scrolled } else { ev.scroll_dy = scrolled }
        var mods = 0
        if((window::GetKeyState(0x10) & 0x8000) != 0) { mods = mods | window::MOD_SHIFT }
        if((window::GetKeyState(0x11) & 0x8000) != 0) { mods = mods | window::MOD_CTRL }
        if((window::GetKeyState(0x12) & 0x8000) != 0) { mods = mods | window::MOD_ALT }
        ev.modifiers = mods
        win32_host_event_window(hp, &ev, window_id)
    }
}

func win32_host_on_wheel(host : *mut Win32Host, msg : UINT, wp : WPARAM, lp : LPARAM) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        win32_host_on_wheel_window(hp, hp.primary, hp.hwnd, msg, wp, lp)
    }
}

// ---------------------------------------------------------------------------
// P3.6a/c Windows multi-window: each non-primary WindowId owns a real Win32
// top-level window with its own HeadlessState/tree/layout/display/buffer/DIB.
// ---------------------------------------------------------------------------

func win32_extra_resize_cb(data : *mut void, w : int, h : int) {
    unsafe {
        var ew = data as *mut Win32ExtraWindow
        if(ew == null || ew.host == null) { return }
        var hp = ew.host as *mut Win32Host
        if(w > 0 && h > 0) {
            var nw = w as u32
            var nh = h as u32
            if(nw != ew.width || nh != ew.height) { var _r = win32_extra_reset(hp, ew, nw, nh) }
            if(ew.state_ready) { ew.state.dirty = true }
            if(ew.hwnd != null) { var _ir = InvalidateRect(ew.hwnd, null, 0) }
        }
    }
}

func win32_extra_close_cb(data : *mut void) {
    unsafe {
        var ew = data as *mut Win32ExtraWindow
        if(ew == null || ew.host == null) { return }
        var hp = ew.host as *mut Win32Host
        var _r = win32_host_request_extra_close(hp, ew)
    }
}

func win32_extra_focus_cb(data : *mut void, focused : bool) {
    unsafe {
        var ew = data as *mut Win32ExtraWindow
        if(ew == null || ew.host == null) { return }
        var hp = ew.host as *mut Win32Host
        win32_host_set_window_focus(hp, ew.id, focused)
    }
}

func win32_extra_event_cb(data : *mut void, ev : *mut window::Event) {
    unsafe {
        if(ev == null) { return }
        var ew = data as *mut Win32ExtraWindow
        if(ew == null || ew.host == null) { return }
        var hp = ew.host as *mut Win32Host
        var e = unsafe(*ev)
        win32_host_event_window(hp, &e, ew.id)
    }
}

@retained
func win32_extra_error_view(hp : *mut Win32Host, ew : *mut Win32ExtraWindow) {
    unsafe {
        if(hp == null || ew == null || !ew.state_ready) { return }
        var st = &raw mut ew.state
        ui_internal::reset_view_builder(&mut st.builder)
        var root = ui_internal::view_root(&st.builder)
        st.builder.style(root, Style.new().width(Dim.Fill()).height(Dim.Fill()).background(ColorToken.Surface))
        var card = st.builder.column(key("__win32_extra_error"), Style.new().width(Dim.Px(300.0f)).height(Dim.Px(120.0f)).background(ColorToken.SurfaceRaised).border(Border { width : 2.0f, color : ColorToken.Danger }).radius(Radius.MD))
        st.builder.child(root, card)
    }
}

@retained
func win32_extra_reset(hp : *mut Win32Host, ew : *mut Win32ExtraWindow, w : u32, h : u32) : bool {
    unsafe {
        if(hp == null || ew == null || !ew.state_ready) { return false }
        ew.width = w
        ew.height = h
        var lw = (w as float) / ew.scale
        var lh = (h as float) / ew.scale
        if(lw <= 0.0f) { lw = 1.0f }
        if(lh <= 0.0f) { lh = 1.0f }
        var vp = Viewport { size : Size.new(lw, lh), safe_area : Insets.zero(), breakpoint : headless_breakpoint(lw) }
        var st = &raw mut ew.state
        st.viewport = vp
        st.frame = headless_make_frame(&hp.options, vp, ew.scale, ew.frames as u64)
        st.frame.window = ew.id
        var capacity = hp.options.limits.max_view_nodes
        if(capacity == 0u32) { capacity = 8192u32 }
        var display_cap = hp.options.limits.max_display_commands
        if(display_cap == 0u32) { display_cap = 8192u32 }
        st.builder = ui_internal::new_view_builder(capacity, lw, lh)
        st.retained = ui_internal::new_retained_tree(capacity)
        st.layout = ui_internal::new_layout_state(capacity)
        st.layout_ctx = ui_internal::new_layout_context(ui_internal::text_context_from_set(&raw mut hp.state.font_set), lw, lh)
        st.layout_ctx.text.set_shaper(hp.options.shaper)
        st.display = ui_internal::DisplayState.new(display_cap)
        ew.damage.reset()
        ew.present_damage.clear()
        ew.last_damage_bounds = Rect.zero()
        ew.last_damage_count = 0u32
        ew.force_full = true
        ew.present_full = true
        st.dirty = true
        var rr = ew.presenter.resize(w, h, ew.scale)
        return rr is Result.Ok
    }
}

@retained
func win32_extra_state_init(hp : *mut Win32Host, ew : *mut Win32ExtraWindow, w : u32, h : u32) : bool {
    unsafe {
        if(hp == null || ew == null) { return false }
        var lw = (w as float) / ew.scale
        var lh = (h as float) / ew.scale
        if(lw <= 0.0f) { lw = 1.0f }
        if(lh <= 0.0f) { lh = 1.0f }
        var vp = Viewport { size : Size.new(lw, lh), safe_area : Insets.zero(), breakpoint : headless_breakpoint(lw) }
        var capacity = hp.options.limits.max_view_nodes
        if(capacity == 0u32) { capacity = 8192u32 }
        var display_cap = hp.options.limits.max_display_commands
        if(display_cap == 0u32) { display_cap = 8192u32 }
        ew.state = HeadlessState {
            options : hp.options,
            frame : headless_make_frame(&hp.options, vp, ew.scale, 0u64),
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
        ew.width = w
        ew.height = h
        ew.frames = 0u32
        ew.renders = 0u32
        ew.presents = 0u32
        ew.last_damage_bounds = Rect.zero()
        ew.last_damage_count = 0u32
        ew.force_full = true
        ew.present_full = true
        ew.state_ready = true
        return true
    }
}

@retained
func win32_extra_render(hp : *mut Win32Host, ew : *mut Win32ExtraWindow) : bool {
    unsafe {
        if(hp == null || ew == null || ew.hwnd == null || !ew.state_ready) { return false }
        var st = &raw mut ew.state
        if(!st.dirty) { return false }
        var rc : window::RECT
        if(GetClientRect(ew.hwnd, &raw mut rc)) {
            var nw = (rc.right - rc.left) as u32
            var nh = (rc.bottom - rc.top) as u32
            if(nw > 0u32 && nh > 0u32 && (nw != ew.width || nh != ew.height)) {
                var _r = win32_extra_reset(hp, ew, nw, nh)
            }
        }
        if(ew.width == 0u32 || ew.height == 0u32) { return false }
        var render_start = clock()
        win32_host_bind_ctx_window(hp, st, ew.id)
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
            win32_extra_error_view(hp, ew)
        } else {
            var vr = hp.view_fn(hp.app, &st.frame as *FrameInfo, &mut st.builder as *mut ViewBuilder)
            if(vr is Result.Err) {
                st.last_error = Option.Some<UiError>(result_error_node(vr, UiError.make(ErrorCode.Internal, "extra view corrupt")))
                win32_extra_error_view(hp, ew)
            } else {
                var root = result_node(vr, zeroed<NodeId>())
                if(root.is_valid() && ew.scale != 1.0f) { st.builder.transform(root, Transform2D.scale(ew.scale, ew.scale)) }
                if(!root.is_valid() || ui_internal::view_diagnostic_count(&st.builder) != 0u32) {
                    st.last_error = Option.Some<UiError>(UiError.make(ErrorCode.Layout, "extra view rejected"))
                    win32_extra_error_view(hp, ew)
                } else {
                    var be = ui_internal::view_first_error(&st.builder)
                    if(be.is_some()) {
                        st.last_error = be
                        win32_extra_error_view(hp, ew)
                    }
                }
            }
        }
        var rec = ui_internal::reconcile(&mut st.retained, &st.builder)
        if(rec is Result.Err) {
            st.last_error = Option.Some<UiError>(result_error_reconcile(rec, UiError.make(ErrorCode.Internal, "extra reconcile corrupt")))
            win32_extra_error_view(hp, ew)
            var rec2 = ui_internal::reconcile(&mut st.retained, &st.builder)
            if(rec2 is Result.Err) { win32_host_store_ctx_window(hp, st, ew.id); return false }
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
            win32_extra_error_view(hp, ew)
            _ls = ui_internal::layout_run(&mut st.layout, &st.builder, &st.layout_ctx, &st.theme)
        }
        var layout_us = (clock() - layout_start) as double
        ui_internal::semantics_build_into(&mut ew.tree, &st.builder, &st.layout, &st.theme, st.viewport.size, st.focus_key)
        var paint_start = clock()
        var _commands = ui_internal::display_build(&mut st.display, &st.builder, &st.layout, &st.theme, &st.layout_ctx.text, Size.new(ew.width as float, ew.height as float))
        hp.ctx.render_edit_overlay(&raw mut st.display, &st.builder, &st.layout, &st.layout_ctx.text, &st.theme, st.frame.now_ms, hp.options.reduced_motion)
        var ui_before_cmds = st.display.list.commands.size() as u32
        var paint_err = hp.canvas_paint_fn(hp.app, st, ew.scale, ui_before_cmds)
        if(paint_err.is_some()) {
            st.last_error = paint_err
            win32_extra_error_view(hp, ew)
            var _ls2 = ui_internal::layout_run(&mut st.layout, &st.builder, &st.layout_ctx, &st.theme)
            var _c2 = ui_internal::display_build(&mut st.display, &st.builder, &st.layout, &st.theme, &st.layout_ctx.text, Size.new(ew.width as float, ew.height as float))
            hp.ctx.render_edit_overlay(&raw mut st.display, &st.builder, &st.layout, &st.layout_ctx.text, &st.theme, st.frame.now_ms, hp.options.reduced_motion)
            st.display.canvas_ranges.clear()
            st.display.canvas_paint_keys.clear()
        }
        var force_full = ew.force_full
        var dn = ui_internal::damage_update(&mut st.display, &mut ew.damage,
            Size.new(ew.width as float, ew.height as float), st.frame.theme,
            st.frame.text_scale, force_full)
        ew.present_damage.clear()
        ew.last_damage_bounds = Rect.zero()
        var raster = ui_internal::Rasterizer.new_with_atlas_cache(&raw mut st.buffer, &raw mut st.display.atlas, &raw mut st.display.list.mask_cache)
        if(ui_internal::damage_is_full(&ew.damage)) {
            var _rs = raster.render(&st.display.list)
            ew.present_full = true
            ew.present_damage.push(Rect.new(0.0f, 0.0f, ew.width as float, ew.height as float))
            st.stats.tiles_painted = ((ew.width + 63u32) / 64u32) * ((ew.height + 63u32) / 64u32)
            st.stats.paint_bytes = (ew.width as u64) * (ew.height as u64) * 4u64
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
        ew.last_scrolled = ui_internal::damage_is_scrolled(&ew.damage)
        st.stats.commands = ui_internal::display_command_count(&st.display)
        var frep : u32 = 0u32
        if(ew.present_full) { frep = 1u32 }
        st.stats.full_repaints = frep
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
        win32_host_store_ctx_window(hp, st, ew.id)
        if(ui_ctx_take_frame_request(&mut hp.ctx) && !st.frame_queued) { st.frame_requested = true }
        win32_host_enqueue_requested_frame(hp, st, ew.id)
        st.dirty = st.frame_queued || st.frame_requested || (st.display.anim.active() && !hp.clock_paused)
        if((st.frame_queued || st.frame_requested) && ew.hwnd != null) { var _ir = InvalidateRect(ew.hwnd, null, 0) }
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
func win32_extra_present_to(hp : *mut Win32Host, ew : *mut Win32ExtraWindow, hdc : window::HDC) : bool {
    unsafe {
        if(hp == null || ew == null || ew.presenter.is_closed()) { return false }
        var present_start = clock()
        var r = ew.presenter.present_to(ew.present_damage.as_span(), hdc)
        if(r is Result.Err) { return false }
        ew.presents = ew.presents + 1u32
        hp.extra_presents = hp.extra_presents + 1u32
        ew.last_damage_count = ew.presenter.damage_count()
        ew.last_damage_bounds = ew.presenter.damage_bounds()
        var was_full = ew.presenter.last_full_present()
        ew.present_full = was_full
        if(was_full) {
            ew.state.stats.full_repaints = 1u32
            ew.state.stats.tiles_painted = ((ew.width + 63u32) / 64u32) * ((ew.height + 63u32) / 64u32)
            ew.state.stats.paint_bytes = (ew.width as u64) * (ew.height as u64) * 4u64
        } else {
            ew.state.stats.full_repaints = 0u32
        }
        ew.state.stats.present_us = (clock() - present_start) as double
        return true
    }
}

func win32_extra_on_paint(hp : *mut Win32Host, ew : *mut Win32ExtraWindow, hdc : window::HDC) {
    unsafe {
        if(hp == null || ew == null || hdc == null) { return }
        var rendered = win32_extra_render(hp, ew)
        if(rendered) {
            var _p = win32_extra_present_to(hp, ew, hdc)
        } else {
            var _b = ew.presenter.blit_to(hdc)
        }
        if(hp.debug != null && rendered) {
            // Refresh the primary published snapshot with this extra window's
            // updated semantics/layout on the next primary paint.
            hp.state.dirty = true
            win32_invalidate(hp)
        }
        // Extra rendering bound the shared UiCtx to this extra window; restore
        // the primary binding so primary paint/publish and timer debug
        // servicing (state snapshot/restore, edit/IME state) see primary state.
        win32_host_bind_ctx_window(hp, &raw mut hp.state, hp.primary)
    }
}

@retained
func win32_host_request_extra_close(hp : *mut Win32Host, ew : *mut Win32ExtraWindow) : bool {
    unsafe {
        if(hp == null || ew == null || ew.closing) { return false }
        ew.closing = true
        hp.ctx.close_window(ew.id)
        var ne = headless_event_base(EventKind.Frame, 0.0f, 0.0f,
            Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false })
        ne.window = hp.primary
        hp.pending.push(ne)
        hp.windows_dirty = true
        hp.state.dirty = true
        win32_invalidate(hp)
        return true
    }
}

@retained
func win32_extra_update(hp : *mut Win32Host, ew : *mut Win32ExtraWindow) {
    unsafe {
        if(hp == null || ew == null || ew.nw == null) { return }
        var size = hp.ctx.window_size(ew.id)
        if(size is Option.Some) {
            var Some(sz) = size else return
            if(sz.width != ew.spec_w || sz.height != ew.spec_h) {
                ew.spec_w = sz.width
                ew.spec_h = sz.height
                var wpx = sz.width as int
                var hpx = sz.height as int
                if(wpx <= 0) { wpx = 1 }
                if(hpx <= 0) { hpx = 1 }
                window::raw::window_set_size(ew.nw, wpx, hpx)
            }
        }
        var title = hp.ctx.window_title(ew.id)
        if(title is Option.Some) {
            var Some(tv) = title else return
            if(!ew.title.to_view().equals_with_len(tv.data(), tv.size())) {
                ew.title.clear()
                ew.title.append_view(&tv)
                window::raw::window_set_title(ew.nw, ew.title.data())
            }
        }
    }
}

@retained
func win32_extra_destroy(hp : *mut Win32Host, ew : *mut Win32ExtraWindow, remove : bool) {
    unsafe {
        if(hp == null || ew == null) { return }
        if(hp.ctx_edit_window.equals_window(ew.id)) {
            // The destroyed extra owned the live edit model; drop it with the
            // window and restore the primary's saved edit slot so the primary
            // edit/IME session survives the extra window closing.
            ui_ctx_take_edit_into(&mut hp.ctx, &raw mut ew.edit_slot)
            hp.ctx_edit_window = hp.primary
            ui_ctx_put_edit_from(&mut hp.ctx, &raw mut hp.primary_edit_slot)
        }
        ew.closing = true
        var gone_hwnd = ew.hwnd
        if(ew.hwnd != null) {
            if(ew.nw != null) {
                window::raw::window_destroy(ew.nw)
            } else {
                var _d = window::DestroyWindow(ew.hwnd)
            }
            ew.hwnd = null
        }
        win32_a11y_forget_window(gone_hwnd)
        ew.mapped = false
        ew.ime.close()
        ew.presenter.close()
        if(ew.state_ready) { ew.state.font_set.close() }
        if(ew.nw != null) {
            if(ew.nw.title.size() > 0u) { ew.nw.title.clear() }
            delete ew.nw
            ew.nw = null
        }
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
        delete ew
    }
}

@retained
public unsafe func win32_host_destroy_extras(hp : *mut Win32Host) {
    unsafe {
        if(hp == null) { return }
        if(hp.ctx_edit_window.equals_window(hp.primary) == false) {
            win32_host_bind_edit(hp, hp.primary)
        }
        while(hp.extras.size() > 0u) {
            var ew = hp.extras.get_ptr(0u)[0]
            win32_extra_destroy(hp, ew, true)
        }
        hp.windows_dirty = false
    }
}

@retained
func win32_extra_abort_create(hp : *mut Win32Host, ew : *mut Win32ExtraWindow, nw : *mut window::NativeWindow, state_ready : bool) {
    unsafe {
        if(hp == null || ew == null) { return }
        ew.closing = true
        ew.ime.close()
        ew.presenter.close()
        if(state_ready) { ew.state.font_set.close() }
        win32_a11y_forget_window(ew.hwnd)
        // The subclass is already installed and ew is registered in hp.extras,
        // so DestroyWindow's WM_DESTROY is intercepted and cannot post a spurious
        // WM_QUIT for the primary message loop.
        if(ew.nw != null) {
            window::raw::window_destroy(ew.nw)
            ew.nw = null
        }
        ew.hwnd = null
        var i : size_t = 0u
        while(i < hp.extras.size()) {
            if(hp.extras.get_ptr(i)[0] == ew) { hp.extras.remove(i); break }
            i = i + 1u
        }
        if(nw != null) { delete nw }
        delete ew
    }
}

@retained
func win32_extra_create(hp : *mut Win32Host, id : WindowId) : *mut Win32ExtraWindow {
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
        var ew = new Win32ExtraWindow
        if(ew == null) { hp.multi_window = false; return null }
        memset(ew as *mut void, 0, sizeof(Win32ExtraWindow))
        ew.host = hp as *mut void
        ew.id = id
        ew.nw = null
        ew.hwnd = null
        ew.old_wndproc = 0
        ew.subclassed = false
        ew.mapped = false
        ew.closing = false
        ew.title = string()
        ew.spec_w = sw
        ew.spec_h = sh
        ew.scale = hp.scale
        ew.tree = ui_internal::SemanticsTree.new()
        ew.state_ready = false
        ew.presenter = Win32Presenter.empty()
        ew.damage = ui_internal::DamageState.new()
        ew.present_damage = vector<Rect>()
        ew.last_damage_bounds = Rect.zero()
        ew.last_damage_count = 0u32
        ew.force_full = true
        ew.present_full = true
        ew.edit_slot = HostEditSlot { value : edit_empty_model(), active : false, key : zeroed<Key>() }
        ew.cursor_value = Cursor.Arrow
        ew.cursor_kind = window::CURSOR_ARROW
        ew.cursor_applied = false
        ew.pending_high_surrogate = 0u32
        ew.ime = Win32ImeBridge.empty()
        var title = hp.ctx.window_title(id)
        var title_set = false
        if(title is Option.Some) {
            var Some(tv) = title else return null
            if(tv.size() > 0u) { ew.title.append_view(&tv); title_set = true }
        }
        if(!title_set) { ew.title.append_view("Window") }
        var nw = new window::NativeWindow
        if(nw == null) { delete ew; hp.multi_window = false; return null }
        memset(nw as *mut void, 0, sizeof(window::NativeWindow))
        *nw = window::NativeWindow.make()
        nw.title = string()
        nw.title.append_view(ew.title.to_view())
        nw.width = sw as int
        nw.height = sh as int
        nw.user_data = ew as *mut void
        nw.resize_cb = win32_extra_resize_cb
        nw.close_cb = win32_extra_close_cb
        nw.focus_cb = win32_extra_focus_cb
        nw.event_cb = win32_extra_event_cb
        var created = window::raw::window_create(nw)
        if(created is Result.Err) {
            delete nw
            delete ew
            hp.multi_window = false
            return null
        }
        window::raw::window_set_size(nw, sw as int, sh as int)
        ew.nw = nw
        ew.hwnd = nw.hwnd
        ew.ime = Win32ImeBridge.new(ew.hwnd, ew.scale)
        if(ew.hwnd == null) {
            delete nw
            delete ew
            hp.multi_window = false
            return null
        }
        // Subclass before allocation so every later failure path can destroy
        // the half-built extra window without the shared WndProc posting
        // WM_QUIT for the primary loop.
        var oldp = GetWindowLongPtrW(ew.hwnd, WIN32_GWLP_WNDPROC)
        if(oldp == 0) {
            ew.nw = null
            window::raw::window_destroy(nw)
            delete nw
            delete ew
            hp.multi_window = false
            return null
        }
        ew.old_wndproc = oldp
        ew.subclassed = true
        var swl = SetWindowLongPtrW(ew.hwnd, WIN32_GWLP_WNDPROC, win32_subclass_proc as LONG_PTR)
        if(swl == 0) {
            ew.subclassed = false
            ew.old_wndproc = 0
            ew.nw = null
            window::raw::window_destroy(nw)
            delete nw
            delete ew
            hp.multi_window = false
            return null
        }
        hp.extras.push(ew)
        var rc : window::RECT
        var wpx : u32 = (sw * ew.scale) as u32
        var hpx : u32 = (sh * ew.scale) as u32
        if(GetClientRect(ew.hwnd, &raw mut rc)) {
            var cw = (rc.right - rc.left) as u32
            var ch = (rc.bottom - rc.top) as u32
            if(cw > 0u32 && ch > 0u32) { wpx = cw; hpx = ch }
        }
        if(wpx == 0u32) { wpx = 1u32 }
        if(hpx == 0u32) { hpx = 1u32 }
        if(!win32_extra_state_init(hp, ew, wpx, hpx)) {
            win32_extra_abort_create(hp, ew, nw, false)
            hp.multi_window = false
            return null
        }
        ew.presenter = Win32Presenter.new(&raw mut ew.state.buffer, ew.hwnd, ew.scale, hp.monitors)
        if(!ew.presenter.is_ready()) {
            win32_extra_abort_create(hp, ew, nw, true)
            hp.multi_window = false
            return null
        }
        hp.extra_created = true
        hp.multi_window = true
        // Publish window.open before showing the window: window_show can
        // deliver WM_SETFOCUS synchronously, and the focus event must follow
        // the open event that introduced the window id.
        if(hp.debug != null) {
            hp.debug.note_window(string_view("window.open"), ew.title.to_view(), hp.frames as u64)
            hp.debug.record_event(ui_debug::IN_WINDOW, 0.0f, 0.0f, 0u8, 0,
                string_view(""), 2u32, ew.id.index(), string_view(""), 0u32, 0u32,
                hp.state.frame.frame)
        }
        window::raw::window_show(ew.nw)
        ew.mapped = true
        return ew
    }
}

@retained
func win32_host_sync_windows(hp : *mut Win32Host) {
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
            win32_host_bind_ctx_window(hp, &raw mut hp.state, hp.primary)
            return
        }
        i = 0u
        while(i < ids.size()) {
            var id = unsafe(ids.data()[i])
            if(!id.equals_window(hp.primary)) {
                var ew = win32_extra_for(hp, id)
                if(ew == null) {
                    var _created = win32_extra_create(hp, id)
                } else if(!ew.closing) {
                    win32_extra_update(hp, ew)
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
            if(!keep || ew.closing) {
                win32_extra_destroy(hp, ew, true)
            } else {
                i = i + 1u
            }
        }
        hp.windows_dirty = false
        win32_host_bind_ctx_window(hp, &raw mut hp.state, hp.primary)
    }
}

func win32_note_focus_event(hp : *mut Win32Host, id : WindowId) {
    unsafe {
        if(hp == null || hp.debug == null) { return }
        var msg = string()
        msg.append_view(&string_view("w"))
        msg.append_uinteger(id.index() as ubigint)
        msg.append_view(&string_view(":"))
        msg.append_uinteger(id.generation() as ubigint)
        hp.debug.note_window(string_view("window.focus"), msg.to_view(), hp.frames as u64)
    }
}

@retained
public unsafe func win32_host_set_window_focus(host : *mut Win32Host, id : WindowId, focused : bool) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        var prev = hp.ctx.focused_window()
        if(focused) {
            var changed = hp.focused != true || !prev.equals_window(id)
            hp.focused = true
            hp.ctx.focus_window(id)
            var fb = win32_ime_bridge_for(hp, id)
            if(fb != null) { fb.focus_in() }
            var st = win32_host_window_state(hp, id)
            if(st != null) {
                st.dirty = true
            }
            if(id.equals_window(hp.primary)) { hp.force_full_present = true } else {
                var ew = win32_extra_for(hp, id)
                if(ew != null) { ew.force_full = true }
            }
            if(changed) {
                win32_note_focus_event(hp, id)
                var pst = win32_host_window_state(hp, prev)
                if(pst != null && !prev.equals_window(id)) { pst.dirty = true }
                hp.state.dirty = true
            }
            win32_invalidate(hp)
            win32_invalidate_window(hp, id)
            win32_invalidate_window(hp, prev)
        } else {
            if(!prev.equals_window(id)) { return }
            hp.focused = false
            var fb = win32_ime_bridge_for(hp, id)
            if(fb != null) { fb.focus_out() }
            var st = win32_host_window_state(hp, id)
            if(st != null) { st.dirty = true }
            hp.state.dirty = true
            win32_invalidate(hp)
            win32_invalidate_window(hp, id)
        }
    }
}

@retained
public unsafe func win32_host_set_focus(host : *mut Win32Host, focused : bool) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        win32_host_set_window_focus(hp, hp.primary, focused)
    }
}

@retained
public unsafe func win32_host_request_close_window(host : *mut Win32Host, id : WindowId) : bool {
    unsafe {
        var hp = host
        if(hp == null) { return false }
        if(id.equals_window(hp.primary)) {
            if(hp.hwnd == null) { return false }
            var _p = PostMessageW(hp.hwnd, 0x0010 as UINT, 0 as WPARAM, 0 as LPARAM)
            return _p != 0
        }
        var ew = win32_extra_for(hp, id)
        if(ew == null || ew.closing) { return false }
        if(ew.hwnd != null) {
            var _p = PostMessageW(ew.hwnd, 0x0010 as UINT, 0 as WPARAM, 0 as LPARAM)
            return _p != 0
        }
        return win32_host_request_extra_close(hp, ew)
    }
}

@retained
public unsafe func win32_host_focus_window(host : *mut Win32Host, id : WindowId) : bool {
    unsafe {
        var hp = host
        if(hp == null) { return false }
        var hwnd : window::HWND = null
        if(id.equals_window(hp.primary)) {
            hwnd = hp.hwnd
        } else {
            var ew = win32_extra_for(hp, id)
            if(ew == null || ew.hwnd == null) { return false }
            hwnd = ew.hwnd
        }
        if(hwnd == null) { return false }
        var _sh = window::ShowWindow(hwnd, window::SW_RESTORE)
        var _fg = window::SetForegroundWindow(hwnd)
        var _sf = window::SetFocus(hwnd)
        win32_host_set_window_focus(hp, id, true)
        hp.windows_dirty = true
        return true
    }
}

func win32_set_window_title_utf8(hwnd : window::HWND, title : string_view) {
    unsafe {
        if(hwnd == null) { return }
        var buf : [512]ushort
        var src = title.data()
        // Use the explicit view length: string_view is not guaranteed to be
        // NUL-terminated, and the buffer caps very long titles safely.
        var n = MultiByteToWideChar(65001u32, 0u32, src, title.size() as int, &raw mut buf[0], 511)
        if(n < 0) { n = 0 }
        buf[n as size_t] = 0u16
        var _r = window::SetWindowTextW(hwnd, &raw mut buf[0])
    }
}

@retained
public unsafe func win32_host_set_window_size(host : *mut Win32Host, id : WindowId, w : float, h : float) : bool {
    unsafe {
        var hp = host
        if(hp == null) { return false }
        if(w <= 0.0f || h <= 0.0f || w != w || h != h) { return false }
        if(id.equals_window(hp.primary)) {
            if(hp.win == null) { return false }
            hp.ctx.set_window_size(id, Size.new(w, h))
            var wnd = unsafe(&mut *hp.win)
            wnd.set_size(w as int, h as int)
            hp.state.dirty = true
            win32_invalidate(hp)
            return true
        }
        if(win32_extra_for(hp, id) == null) { return false }
        hp.ctx.set_window_size(id, Size.new(w, h))
        hp.windows_dirty = true
        hp.state.dirty = true
        win32_invalidate(hp)
        return true
    }
}

@retained
public unsafe func win32_host_set_window_title(host : *mut Win32Host, id : WindowId, title : string_view) : bool {
    unsafe {
        var hp = host
        if(hp == null) { return false }
        if(!id.equals_window(hp.primary) && win32_extra_for(hp, id) == null) { return false }
        hp.ctx.set_window_title(id, title)
        if(id.equals_window(hp.primary)) { win32_set_window_title_utf8(hp.hwnd, title) }
        hp.windows_dirty = true
        hp.state.dirty = true
        win32_invalidate(hp)
        return true
    }
}

// ---------------------------------------------------------------------------
// Window procedure subclass: adds paint/erase/unicode/wheel/focus on top of
// the shared window library's WndProc, which handles native window lifetime,
// resize/focus/close callbacks, key/mouse events and drag/drop.
// ---------------------------------------------------------------------------

func win32_subclass_proc(hwnd : window::HWND, msg : UINT, wp : WPARAM, lp : LPARAM) : LRESULT {
    unsafe {
        var hp = g_win32_host as *mut Win32Host
        if(hp == null) { return window::DefWindowProcW(hwnd, msg, wp, lp) }
        if(hp.hwnd == hwnd) {
            if(msg == WIN32_WM_NCDESTROY) {
                var old = hp.old_wndproc
                hp.subclassed = false
                hp.old_wndproc = 0
                if(old != 0) {
                    var _p = SetWindowLongPtrW(hwnd, WIN32_GWLP_WNDPROC, old)
                    return CallWindowProcW(old as window::WNDPROC, hwnd, msg, wp, lp)
                }
                return 0
            }
            if(msg == (0x003D as UINT)) { // WM_GETOBJECT (MSAA client)
                var a11y_lr = win32_a11y_wm_getobject(hwnd, wp, lp)
                if(a11y_lr != 0) { return a11y_lr }
            }
            if(msg == (0x0100 as UINT) && hp.debug != null) { // WM_KEYDOWN
                if(win32_inspector_raw_key(hp, wp as int)) { return 0 }
            }
            if(msg == WIN32_WM_PAINT) {
                var ps : PAINTSTRUCT
                var hdc = BeginPaint(hwnd, &raw mut ps)
                if(hdc != null) { win32_host_on_paint(hp, hdc) }
                var _e = EndPaint(hwnd, &raw mut ps)
                return 0
            }
            if(msg == WIN32_WM_ERASEBKGND) {
                return 1
            }
            if(msg == (0x0111 as UINT)) { // WM_COMMAND: menu/control command notification
                if((((wp as u32) >> 16u32) & 0xFFFFu32) == 0u32) {
                    var id = ((wp as u32) & 0xFFFFu32)
                    win32_host_enqueue_command_window(hp, CommandId.make(id), hp.primary)
                    return 0
                }
            }
            if(msg == WIN32_WM_CHAR) {
                win32_host_on_char(hp, wp as u32)
                return 0
            }
            if(msg == WIN32_WM_IME_CHAR) {
                win32_host_on_ime_char(hp, hp.primary, wp as u32)
                return 0
            }
            if(msg == WIN32_WM_IME_STARTCOMPOSITION) {
                win32_host_ime_start(hp, hp.primary)
                return 0
            }
            if(msg == WIN32_WM_IME_ENDCOMPOSITION) {
                win32_host_ime_end(hp, hp.primary)
                return 0
            }
            if(msg == WIN32_WM_IME_COMPOSITION) {
                win32_host_ime_composition(hp, hp.primary, hwnd, lp as u32)
                return 0
            }
            if(msg == WIN32_WM_MOUSEWHEEL || msg == WIN32_WM_MOUSEHWHEEL) {
                win32_host_on_wheel(hp, msg, wp, lp)
                return 0
            }
            if(msg == WIN32_WM_SETFOCUS) {
                win32_host_set_focus(hp, true)
                return 0
            }
            if(msg == WIN32_WM_KILLFOCUS) {
                win32_host_set_focus(hp, false)
                return 0
            }
            if(msg == WIN32_WM_DPICHANGED) {
                var old = hp.old_wndproc
                var res : LRESULT = 0
                if(old != 0) { res = CallWindowProcW(old as window::WNDPROC, hwnd, msg, wp, lp) }
                var dpi = window::GetDpiForWindow(hwnd) as float
                var ns = dpi / 96.0f
                if(hp.options.scale <= 0.0f && ns > 0.0f && ns != hp.scale) {
                    hp.scale = ns
                    hp.native_scale = ns
                    hp.ime.set_scale(ns)
                    hp.force_full_present = true
                    var rc : window::RECT
                    if(GetClientRect(hwnd, &raw mut rc)) {
                        var nw = (rc.right - rc.left) as u32
                        var nh = (rc.bottom - rc.top) as u32
                        if(nw > 0u32 && nh > 0u32) { var _r = win32_host_reset(hp, nw, nh) }
                    }
                    hp.state.dirty = true
                    win32_invalidate(hp)
                }
                return res
            }
            if(hp.old_wndproc != 0) {
                return CallWindowProcW(hp.old_wndproc as window::WNDPROC, hwnd, msg, wp, lp)
            }
            return window::DefWindowProcW(hwnd, msg, wp, lp)
        }
        var ew = win32_extra_for_hwnd(hp, hwnd)
        if(ew != null) {
            if(msg == WIN32_WM_NCDESTROY) {
                var old = ew.old_wndproc
                ew.subclassed = false
                ew.old_wndproc = 0
                ew.hwnd = null
                win32_a11y_forget_window(hwnd)
                if(old != 0) {
                    var _p = SetWindowLongPtrW(hwnd, WIN32_GWLP_WNDPROC, old)
                    return CallWindowProcW(old as window::WNDPROC, hwnd, msg, wp, lp)
                }
                return 0
            }
            if(msg == (0x003D as UINT)) { // WM_GETOBJECT (MSAA client)
                var a11y_lr = win32_a11y_wm_getobject(hwnd, wp, lp)
                if(a11y_lr != 0) { return a11y_lr }
            }
            if(msg == (0x0002 as UINT)) { // WM_DESTROY: suppress old proc's PostQuitMessage
                if(ew.nw != null) {
                    ew.nw.hwnd = null
                    ew.nw.created = false
                }
                return 0
            }
            if(msg == (0x0010 as UINT)) { // WM_CLOSE: app-visible close request, not loop quit
                var _c = win32_host_request_extra_close(hp, ew)
                return 0
            }
            if(msg == WIN32_WM_PAINT) {
                var ps : PAINTSTRUCT
                var hdc = BeginPaint(hwnd, &raw mut ps)
                if(hdc != null) { win32_extra_on_paint(hp, ew, hdc) }
                var _e = EndPaint(hwnd, &raw mut ps)
                return 0
            }
            if(msg == WIN32_WM_ERASEBKGND) {
                return 1
            }
            if(msg == (0x0111 as UINT)) { // WM_COMMAND on extra windows
                if((((wp as u32) >> 16u32) & 0xFFFFu32) == 0u32) {
                    var id = ((wp as u32) & 0xFFFFu32)
                    win32_host_enqueue_command_window(hp, CommandId.make(id), ew.id)
                    return 0
                }
            }
            if(msg == WIN32_WM_CHAR) {
                win32_host_on_char_window(hp, ew.id, wp as u32)
                return 0
            }
            if(msg == WIN32_WM_IME_CHAR) {
                win32_host_on_ime_char(hp, ew.id, wp as u32)
                return 0
            }
            if(msg == WIN32_WM_IME_STARTCOMPOSITION) {
                win32_host_ime_start(hp, ew.id)
                return 0
            }
            if(msg == WIN32_WM_IME_ENDCOMPOSITION) {
                win32_host_ime_end(hp, ew.id)
                return 0
            }
            if(msg == WIN32_WM_IME_COMPOSITION) {
                win32_host_ime_composition(hp, ew.id, hwnd, lp as u32)
                return 0
            }
            if(msg == WIN32_WM_MOUSEWHEEL || msg == WIN32_WM_MOUSEHWHEEL) {
                win32_host_on_wheel_window(hp, ew.id, ew.hwnd, msg, wp, lp)
                return 0
            }
            if(msg == WIN32_WM_SETFOCUS) {
                win32_host_set_window_focus(hp, ew.id, true)
                return 0
            }
            if(msg == WIN32_WM_KILLFOCUS) {
                win32_host_set_window_focus(hp, ew.id, false)
                return 0
            }
            if(msg == WIN32_WM_DPICHANGED) {
                var old = ew.old_wndproc
                var res : LRESULT = 0
                if(old != 0) { res = CallWindowProcW(old as window::WNDPROC, hwnd, msg, wp, lp) }
                var dpi = window::GetDpiForWindow(hwnd) as float
                var ns = dpi / 96.0f
                if(hp.options.scale <= 0.0f && ns > 0.0f && ns != ew.scale) {
                    ew.scale = ns
                    ew.ime.set_scale(ns)
                    ew.force_full = true
                    var rc : window::RECT
                    if(GetClientRect(hwnd, &raw mut rc)) {
                        var nw = (rc.right - rc.left) as u32
                        var nh = (rc.bottom - rc.top) as u32
                        if(nw > 0u32 && nh > 0u32) { var _r = win32_extra_reset(hp, ew, nw, nh) }
                    }
                    if(ew.state_ready) { ew.state.dirty = true }
                    if(ew.hwnd != null) { var _ir = InvalidateRect(ew.hwnd, null, 0) }
                }
                return res
            }
            if(ew.old_wndproc != 0) {
                return CallWindowProcW(ew.old_wndproc as window::WNDPROC, hwnd, msg, wp, lp)
            }
            return window::DefWindowProcW(hwnd, msg, wp, lp)
        }
        return window::DefWindowProcW(hwnd, msg, wp, lp)
    }
}

// ---------------------------------------------------------------------------
// Public observability / contract helpers
// ---------------------------------------------------------------------------

public unsafe func win32_host_info(host : *mut Win32Host) : HostInfo {
    unsafe {
        var hp = host
        if(hp == null) {
            return HostInfo { backend : string("win32"), scale : 1.0f, monitors : 1u32, caps : win32_host_caps() }
        }
        var caps = win32_host_caps()
        caps.ime = hp.ime.is_available()
        return HostInfo { backend : hp.backend.copy(), scale : hp.native_scale, monitors : hp.monitors, caps : caps }
    }
}

public unsafe func win32_host_renders(host : *mut Win32Host) : u32 { unsafe { if(host == null) { return 0u32 }; return host.renders } }
public unsafe func win32_host_presents(host : *mut Win32Host) : u32 { unsafe { if(host == null) { return 0u32 }; return host.presents } }
public unsafe func win32_host_frames(host : *mut Win32Host) : u32 { unsafe { if(host == null) { return 0u32 }; return host.frames } }
public unsafe func win32_host_size(host : *mut Win32Host) : Size { unsafe { if(host == null) { return Size.new(0.0f, 0.0f) }; return Size.new(host.width as float, host.height as float) } }
public unsafe func win32_host_scale(host : *mut Win32Host) : float { unsafe { if(host == null) { return 1.0f }; return host.scale } }
public unsafe func win32_host_damage_count(host : *mut Win32Host) : u32 { unsafe { if(host == null) { return 0u32 }; return host.last_damage_count } }
public unsafe func win32_host_damage_bounds(host : *mut Win32Host) : Rect { unsafe { if(host == null) { return Rect.zero() }; return host.last_damage_bounds } }
public unsafe func win32_host_cursor_value(host : *mut Win32Host) : Cursor { unsafe { if(host == null) { return Cursor.Arrow }; return host.cursor_value } }
public unsafe func win32_host_clipboard_set(host : *mut Win32Host, text : string_view) : bool {
    unsafe {
        var hp = host
        return window::raw::window_set_clipboard(text)
    }
}
public unsafe func win32_host_clipboard_get(host : *mut Win32Host) : Option<string> {
    unsafe {
        var hp = host
        return window::raw::window_get_clipboard()
    }
}
public func win32_host_clipboard() : Option<string> { return unsafe(window::raw::window_get_clipboard()) }

// P3.6a/c Windows multi-window observability / test helpers.
public unsafe func win32_host_primary_id(host : *mut Win32Host) : WindowId {
    unsafe { if(host == null) { return zeroed<WindowId>() }; return host.primary }
}
public unsafe func win32_host_focused_window(host : *mut Win32Host) : WindowId {
    unsafe { if(host == null) { return zeroed<WindowId>() }; return host.ctx.focused_window() }
}
public unsafe func win32_host_extra_count(host : *mut Win32Host) : u32 {
    unsafe { if(host == null) { return 0u32 }; return host.extras.size() as u32 }
}
public unsafe func win32_host_extra_presents(host : *mut Win32Host) : u32 {
    unsafe { if(host == null) { return 0u32 }; return host.extra_presents } }
public unsafe func win32_host_extra_destroyed(host : *mut Win32Host) : u32 {
    unsafe { if(host == null) { return 0u32 }; return host.extra_destroyed } }
public unsafe func win32_host_extra_id(host : *mut Win32Host, index : u32) : WindowId {
    unsafe {
        var ew = win32_extra_at(host, index)
        if(ew == null) { return zeroed<WindowId>() }
        return ew.id
    }
}
public unsafe func win32_host_extra_title(host : *mut Win32Host, index : u32) : string_view {
    unsafe {
        var ew = win32_extra_at(host, index)
        if(ew == null) { return string_view("") }
        return ew.title.to_view()
    }
}
public unsafe func win32_host_extra_mapped(host : *mut Win32Host, index : u32) : bool {
    unsafe {
        var ew = win32_extra_at(host, index)
        if(ew == null || ew.hwnd == null) { return false }
        return ew.mapped
    }
}
public unsafe func win32_host_extra_size(host : *mut Win32Host, index : u32) : Size {
    unsafe {
        var ew = win32_extra_at(host, index)
        if(ew == null) { return Size.new(0.0f, 0.0f) }
        return Size.new(ew.width as float, ew.height as float)
    }
}
public unsafe func win32_host_extra_renders(host : *mut Win32Host, index : u32) : u32 {
    unsafe { var ew = win32_extra_at(host, index); if(ew == null) { return 0u32 }; return ew.renders }
}
public unsafe func win32_host_extra_presents_at(host : *mut Win32Host, index : u32) : u32 {
    unsafe { var ew = win32_extra_at(host, index); if(ew == null) { return 0u32 }; return ew.presents }
}
public unsafe func win32_host_primary_pixel_hash(host : *mut Win32Host) : u64 {
    unsafe { if(host == null) { return 0u64 }; return headless_shot_hash(&host.state.buffer) }
}
public unsafe func win32_host_extra_pixel_hash(host : *mut Win32Host, index : u32) : u64 {
    unsafe {
        var ew = win32_extra_at(host, index)
        if(ew == null || !ew.state_ready) { return 0u64 }
        return headless_shot_hash(&ew.state.buffer)
    }
}
public unsafe func win32_host_extra_pixel(host : *mut Win32Host, index : u32, x : u32, y : u32) : Color {
    unsafe {
        var ew = win32_extra_at(host, index)
        if(ew == null || !ew.state_ready) { return Color.rgba(0u8, 0u8, 0u8, 0u8) }
        return ui_internal::raster_pixel(&ew.state.buffer, x, y)
    }
}
public unsafe func win32_host_primary_pixel(host : *mut Win32Host, x : u32, y : u32) : Color {
    unsafe {
        if(host == null) { return Color.rgba(0u8, 0u8, 0u8, 0u8) }
        return ui_internal::raster_pixel(&host.state.buffer, x, y)
    }
}
public unsafe func win32_host_extra_click(host : *mut Win32Host, index : u32, x : int, y : int) : bool {
    unsafe {
        var ew = win32_extra_at(host, index)
        if(ew == null || ew.hwnd == null) { return false }
        var lp = win32_make_lparam(x, y)
        var _d = PostMessageW(ew.hwnd, 0x0201 as UINT, 1 as WPARAM, lp)
        var _u = PostMessageW(ew.hwnd, 0x0202 as UINT, 0 as WPARAM, lp)
        return true
    }
}
public unsafe func win32_host_extra_key(host : *mut Win32Host, index : u32, vk : int, shift : bool) : bool {
    unsafe {
        var ew = win32_extra_at(host, index)
        if(ew == null || ew.hwnd == null) { return false }
        var _kd = PostMessageW(ew.hwnd, 0x0100 as UINT, vk as WPARAM, 0 as LPARAM)
        var _ku = PostMessageW(ew.hwnd, 0x0101 as UINT, vk as WPARAM, 0 as LPARAM)
        return true
    }
}
func win32_host_hwnd_for(hp : *mut Win32Host, id : WindowId) : window::HWND {
    unsafe {
        if(hp == null) { return null }
        if(id.equals_window(hp.primary)) { return hp.hwnd }
        var ew = win32_extra_for(hp, id)
        if(ew == null) { return null }
        return ew.hwnd
    }
}
public unsafe func win32_host_click(host : *mut Win32Host, id : WindowId, x : int, y : int) : bool {
    unsafe {
        var hwnd = win32_host_hwnd_for(host, id)
        if(hwnd == null) { return false }
        var lp = win32_make_lparam(x, y)
        var _d = PostMessageW(hwnd, 0x0201 as UINT, 1 as WPARAM, lp)
        var _u = PostMessageW(hwnd, 0x0202 as UINT, 0 as WPARAM, lp)
        return true
    }
}
public unsafe func win32_host_key(host : *mut Win32Host, id : WindowId, vk : int) : bool {
    unsafe {
        var hwnd = win32_host_hwnd_for(host, id)
        if(hwnd == null) { return false }
        var _kd = PostMessageW(hwnd, 0x0100 as UINT, vk as WPARAM, 0 as LPARAM)
        var _ku = PostMessageW(hwnd, 0x0101 as UINT, vk as WPARAM, 0 as LPARAM)
        return true
    }
}
public unsafe func win32_host_post_ime_start(host : *mut Win32Host, id : WindowId) : bool {
    unsafe {
        var hwnd = win32_host_hwnd_for(host, id)
        if(hwnd == null) { return false }
        var _p = PostMessageW(hwnd, WIN32_WM_IME_STARTCOMPOSITION, 0 as WPARAM, 0 as LPARAM)
        return true
    }
}
public unsafe func win32_host_post_ime_end(host : *mut Win32Host, id : WindowId) : bool {
    unsafe {
        var hwnd = win32_host_hwnd_for(host, id)
        if(hwnd == null) { return false }
        var _p = PostMessageW(hwnd, WIN32_WM_IME_ENDCOMPOSITION, 0 as WPARAM, 0 as LPARAM)
        return true
    }
}
public unsafe func win32_host_post_ime_composition(host : *mut Win32Host, id : WindowId, flags : u32) : bool {
    unsafe {
        var hwnd = win32_host_hwnd_for(host, id)
        if(hwnd == null) { return false }
        var _p = PostMessageW(hwnd, WIN32_WM_IME_COMPOSITION, 0 as WPARAM, flags as LPARAM)
        return true
    }
}
public unsafe func win32_host_post_ime_char(host : *mut Win32Host, id : WindowId, ch : u32) : bool {
    unsafe {
        var hwnd = win32_host_hwnd_for(host, id)
        if(hwnd == null) { return false }
        var _p = PostMessageW(hwnd, WIN32_WM_IME_CHAR, ch as WPARAM, 0 as LPARAM)
        return true
    }
}

// ---------------------------------------------------------------------------
// Entry points
// ---------------------------------------------------------------------------

@retained
public func <A> run_win32(app : &mut A, options : Options) : Result<Unit, UiError> where A : Application {
    var selection = ui_gpu::resolve(&options)
    return run_win32_selected(app, options, &selection)
}

@retained
public func <A> run_win32_selected(app : &mut A, options : Options, selection : &ui_gpu::GpuSelection) : Result<Unit, UiError> where A : Application {
    var run_start_ms = win32_now_ms()
    win32_a11y_init()
    var created = window::Window.new(options.title, options.width, options.height)
    if(created is Result.Err) { return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Platform, "Win32 window creation failed")) }
    var Ok(win) = created else return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Platform, "Win32 window result corrupt"))
    win.set_size(options.width, options.height)
    var handle = unsafe(win.native_handle())
    if(handle == null) {
        win.close()
        return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Platform, "Win32 window handle unavailable"))
    }
    var hwnd = handle as window::HWND
    var native_scale = win.scale_factor() as float
    if(native_scale <= 0.0f || native_scale != native_scale) { native_scale = 1.0f }
    var scale = options.scale
    if(scale <= 0.0f || scale != scale) { scale = native_scale }
    if(scale <= 0.0f || scale != scale) { scale = 1.0f }
    var cs = win.client_size()
    var physical_w = cs.width as u32
    var physical_h = cs.height as u32
    if(physical_w == 0u32 || physical_h == 0u32) {
        physical_w = (options.width as float * scale) as u32
        physical_h = (options.height as float * scale) as u32
    }
    if(physical_w == 0u32 || physical_h == 0u32) {
        win.close()
        return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument, "Win32 surface is empty"))
    }
    var logical_w = (physical_w as float) / scale
    var logical_h = (physical_h as float) / scale
    var monitors = win.monitor_count() as u32
    if(monitors == 0u32) { monitors = 1u32 }
    var capacity = options.limits.max_view_nodes
    if(capacity == 0u32) { capacity = 8192u32 }
    var display_cap = options.limits.max_display_commands
    if(display_cap == 0u32) { display_cap = 8192u32 }
    var plan = unsafe { g_win32_plan }
    var env_ms = win32_quit_after_env_ms()
    var hfont_set = ui_internal::text_font_set_new()
    if(!unsafe(headless_font_set_into(&raw mut hfont_set, &options))) {
        win.close()
        return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Font, "font set failed"))
    }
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
    // Publish the real initial window title in the host window registry
    // (window.list / state.windows / app.info.window.title) so it matches the
    // native toplevel title set above.
    ctx.set_window_title(primary_id, options.title)
    var host = Win32Host {
        app : app as *mut void, start_fn : app_start_wrapper<A>, view_fn : app_view_wrapper<A>,
        dispatch_fn : app_dispatch_wrapper<A>, close_fn : app_close_wrapper<A>,
        canvas_paint_fn : app_canvas_paint_wrapper<A>,
        win : &raw mut win, hwnd : hwnd, old_wndproc : 0, subclassed : false,
        options : options, state : state, ctx : ctx,
        width : physical_w, height : physical_h, scale : scale,
        started : false, quit_requested : false, quit_posted : false, close_seen : false,
        pending : vector<UiEvent>(), pending_text : vector<string>(), frames : 0u32, backend : string("win32"), native_scale : native_scale,
        monitors : monitors, focused : true, renders : 0u32, presents : 0u32,
        damage : ui_internal::DamageState.new(), present_damage : vector<Rect>(),
        last_damage_count : 0u32, last_damage_bounds : Rect.zero(), last_scrolled : false,
        force_full_present : true, present_full : true, repair_present : false,
        clock_ms : 0.0, clock_paused : false, clock_rate : 1.0,
        primary : primary_id, presenter : Win32Presenter.empty(),
        plan : plan, plan_start_ms : run_start_ms, plan_click_done : false, plan_key_done : false,
        plan_quit_done : false, plan_resize_done : false, plan_close_done : false,
        quit_after_env_ms : env_ms, env_quit_done : false,
        cursor_value : Cursor.Arrow, cursor_kind : window::CURSOR_ARROW, cursor_applied : false,
        pending_high_surrogate : 0u32, timer_id : 0u32, start_ms : run_start_ms, first_present_ms : 0u64,
        extras : vector<*mut Win32ExtraWindow>(), multi_window : true, extra_created : false,
        extra_presents : 0u32, extra_destroyed : 0u32, windows_dirty : false, tearing_down : false,
        modal_depth : 0u32,
        ctx_edit_window : primary_id,
        primary_edit_slot : HostEditSlot { value : edit_empty_model(), active : false, key : zeroed<Key>() },
        ime : Win32ImeBridge.empty(),
        tree : ui_internal::SemanticsTree.new(),
        debug : null, debug_error_logged : false,
        inspector : ui_debug::InspectorHostState {
            enabled : false, mask : 0u32, pick : false, panel : false, revision : 0u64,
            has_selection : false, sel_index : 0u32, sel_generation : 0u32,
            sel_key_hash : 0u64, sel_key_tag : 0u64, sel_key_id : 0u64,
            sel_test_id : string(), color : Color { r : 0u8, g : 220u8, b : 255u8, a : 255u8 }, alpha : 255u8
        },
        inspector_revision : 0u64
    }
    host.ime = Win32ImeBridge.new(hwnd, scale)
    host.presenter = unsafe(Win32Presenter.new(&raw mut host.state.buffer, hwnd, scale, monitors))
    if(!host.presenter.is_ready()) {
        host.presenter.close()
        host.state.font_set.close()
        win.close()
        return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Surface, "Win32 DIB creation failed"))
    }
    unsafe { g_win32_host = &raw mut host as *mut void }
    var old_proc = unsafe(GetWindowLongPtrW(hwnd, WIN32_GWLP_WNDPROC))
    if(old_proc == 0) {
        host.presenter.close()
        host.state.font_set.close()
        unsafe { g_win32_host = null }
        win.close()
        return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Platform, "Win32 window procedure unavailable"))
    }
    host.old_wndproc = old_proc
    host.subclassed = true
    var swl = unsafe(SetWindowLongPtrW(hwnd, WIN32_GWLP_WNDPROC, win32_subclass_proc as LONG_PTR))
    if(swl == 0) {
        host.subclassed = false
        host.old_wndproc = 0
        host.presenter.close()
        host.state.font_set.close()
        unsafe { g_win32_host = null }
        win.close()
        return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Platform, "Win32 window procedure subclass failed"))
    }
    win.on_event(||(ev : &window::Event) => {
        unsafe {
            var hp = g_win32_host as *mut Win32Host
            if(hp != null) { win32_host_event(hp, ev) }
        }
    })
    win.on_resize(||(width : int, height : int) => {
        unsafe {
            var hp = g_win32_host as *mut Win32Host
            if(hp != null) { win32_host_on_resize(hp, width, height) }
        }
    })
    win.on_focus(||(focused : bool) => {
        unsafe {
            var hp = g_win32_host as *mut Win32Host
            if(hp != null) { win32_host_set_focus(hp, focused) }
        }
    })
    win.on_close(||() => {
        unsafe {
            var hp = g_win32_host as *mut Win32Host
            if(hp != null) { win32_host_on_close_request(hp) } else { window::raw::window_quit() }
        }
    })
    unsafe(win32_debug_start(&raw mut host, options.debug_port))
    win.show()
    win.focus()
    if(host.renders == 0u32) {
        var rendered = unsafe(win32_host_render(&raw mut host))
        if(rendered) { var _p = unsafe(win32_host_present_to(&raw mut host, null)) }
    }
    var tid = unsafe(SetTimer(null, 0 as UINT, 16u32, win32_timer_proc as *mut void))
    host.timer_id = tid as u32
    unsafe { window::raw::window_run() }
    unsafe(win32_debug_stop(&raw mut host))
    if(host.timer_id != 0u32) {
        var _k = unsafe(KillTimer(null, host.timer_id as UINT))
        host.timer_id = 0u32
    }
    host.tearing_down = true
    unsafe(win32_host_destroy_extras(&raw mut host))
    if(host.subclassed && host.old_wndproc != 0 && win.is_open()) {
        var _r = unsafe(SetWindowLongPtrW(host.hwnd, WIN32_GWLP_WNDPROC, host.old_wndproc))
        host.subclassed = false
    }
    var stat_pixels_converted = host.presenter.converted_pixels()
    var stat_pixels_painted = host.presenter.painted_pixels()
    unsafe {
        g_win32_last_stats = Win32HostStats {
            renders : host.renders, presents : host.presents, frames : host.frames,
            width : host.width, height : host.height, scale : host.scale,
            focused : host.focused, close_seen : host.close_seen, quit_requested : host.quit_requested,
            last_damage_count : host.last_damage_count, last_damage_bounds : host.last_damage_bounds,
            full_repaints : host.state.stats.full_repaints,
            pixels_converted : stat_pixels_converted, pixels_painted : stat_pixels_painted,
            vsync_waits : host.presenter.vsync_wait_count(),
            partial_presents : host.presenter.partial_present_count(),
            full_presents : host.presenter.full_present_count()
        }
    }
    host.presenter.close()
    ui_ctx_update(&mut host.ctx, host.state.frame, host.state.viewport, unsafe(ui_internal::text_context_from_set(&raw mut host.state.font_set)), host.state.stats)
    var _close = host.close_fn(host.app, &host.state.frame as *FrameInfo, &mut host.ctx as *mut UiCtx)
    if(options.debug) {
        unsafe {
            printf("ui_native win32 frames=%u renders=%u presents=%u backend=win32 scale=%.2f monitors=%u\n",
                   host.frames, host.renders, host.presents, host.scale as double, host.monitors)
        }
    }
    // Tear down without re-entering the host close callback; the run is
    // already ending and WM_DESTROY must not leave a stale WM_QUIT.
    win.off_close()
    win.off_event()
    win.off_resize()
    win.off_focus()
    host.ime.close()
    unsafe { win32_free_pending_text(&raw mut host) }
    if(win.is_open()) { win.close() }
    win32_a11y_forget_window(host.hwnd)
    unsafe { g_win32_host = null }
    host.state.font_set.close()
    return Result.Ok<Unit,UiError>(Unit{})
}

} // namespace ui_native
