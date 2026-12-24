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

@thread_local @never_destructed
var g_win32_text_slots : [256][32]char = zeroed:unsafe<[256][32]char>()
@thread_local @never_destructed
var g_win32_text_slot : u32 = 0u32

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
    var pixels_converted : u64
    var pixels_painted : u64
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
}

// ---------------------------------------------------------------------------
// Host helpers
// ---------------------------------------------------------------------------

@retained
public func win32_host_current() : *mut Win32Host {
    unsafe { return g_win32_host as *mut Win32Host }
}

func win32_invalidate(host : *mut Win32Host) {
    unsafe {
        var hp = host
        if(hp == null || hp.hwnd == null) { return }
        var _r = InvalidateRect(hp.hwnd, null, 0)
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

func win32_host_update_pointer_cursor(host : *mut Win32Host, local_x : float, local_y : float) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        var hit = headless_hit_current(&hp.state, Point { x : local_x, y : local_y })
        var c = ui_internal::hit_cursor(hit)
        win32_host_apply_cursor(hp, c)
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
func win32_host_enqueue_text_window(host : *mut Win32Host, text : string_view, mods : Modifiers, window_id : WindowId) {
    unsafe {
        var hp = host
        if(hp == null || text.size() == 0u) { return }
        var off : size_t = 0u
        while(off < text.size()) {
            var slot = g_win32_text_slot % 256u32
            var p = &raw mut g_win32_text_slots[slot as size_t][0]
            var n : size_t = 0u
            while(off + n < text.size() && n < 31u) {
                p[n] = unsafe(text.data()[off + n]) as char
                n = n + 1u
            }
            p[n] = 0 as char
            g_win32_text_slot = slot + 1u32
            var view = unsafe(string_view.make_no_len(p))
            var e = headless_event_base(EventKind.TextInput, 0.0f, 0.0f, mods)
            e.window = window_id
            e.text_value = view
            e.payload = Payload.Text(TextPayload { text : view })
            hp.pending.push(e)
            off = off + n
        }
        hp.state.dirty = true
        win32_invalidate(hp)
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
func win32_host_dispatch_pending(host : *mut Win32Host) {
    unsafe {
        var hp = host
        if(hp.pending.size() == 0u32) { return }
        var i : size_t = 0u
        while(i < hp.pending.size()) {
            var ev = unsafe(*hp.pending.get_ptr(i))
            var w = ev.window
            if(!w.equals_window(hp.primary)) { w = hp.primary; ev.window = w }
            if(ev.kind == EventKind.Frame) { hp.state.frame_queued = false }
            ui_ctx_bind_host_window(&mut hp.ctx, w, hp.state.frame, hp.state.viewport, hp.state.stats, hp.state.focus_key)
            var r = hp.dispatch_fn(hp.app, &raw mut hp.state, &raw mut hp.ctx, &raw mut ev)
            hp.state.focus_key = ui_ctx_focus(&hp.ctx)
            hp.state.dirty = ui_ctx_dirty(&hp.ctx)
            hp.state.theme = ui_ctx_theme(&hp.ctx)
            var f = ui_ctx_frame_info(&hp.ctx)
            hp.state.frame.theme = f.theme
            hp.state.frame.text_scale = f.text_scale
            var scroll = ui_ctx_take_scroll(&mut hp.ctx)
            if(scroll.has) {
                ui_internal::layout_set_scroll(&mut hp.state.layout, scroll.key, scroll.point)
            }
            if(ui_ctx_take_frame_request(&mut hp.ctx)) {
                if(!hp.state.frame_queued) { hp.state.frame_requested = true }
                hp.state.dirty = true
                win32_invalidate(hp)
            }
            if(r is Result.Err) {
                hp.state.last_error = Option.Some<UiError>(result_error_unit(r, UiError.make(ErrorCode.Internal, "dispatch corrupt")))
                break
            }
            i = i + 1u
        }
        hp.pending.clear()
        ui_ctx_bind_host_window(&mut hp.ctx, hp.primary, hp.state.frame, hp.state.viewport, hp.state.stats, hp.state.focus_key)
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
public func win32_host_render(host : *mut Win32Host) : bool {
    unsafe {
        var hp = host
        if(!hp.state.dirty) { return false }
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
        ui_ctx_bind_host_window(&mut hp.ctx, hp.primary, hp.state.frame, hp.state.viewport, hp.state.stats, hp.state.focus_key)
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
        }
        if(hp.renders > 0u32) { win32_host_dispatch_pending(hp) }
        ui_ctx_bind_host_window(&mut hp.ctx, hp.primary, hp.state.frame, hp.state.viewport, hp.state.stats, hp.state.focus_key)
        var reported = ui_ctx_reported(&mut hp.ctx)
        if(reported.is_some()) { hp.state.last_error = reported }
        if(ui_ctx_quit(&hp.ctx)) { hp.quit_requested = true }
        hp.state.theme = ui_ctx_theme(&hp.ctx)
        hp.state.focus_key = ui_ctx_focus(&hp.ctx)
        hp.state.frame.text_scale = hp.ctx.text_scale()
        hp.state.builder.frame_data = hp.state.frame
        hp.state.builder.viewport_data = hp.state.viewport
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
        var force_full = true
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
        hp.force_full_present = false
        hp.frames = hp.frames + 1u32
        hp.renders = hp.renders + 1u32
        if(!hp.options.fixed_time && !hp.clock_paused) {
            hp.clock_ms = hp.clock_ms + 16.0 * hp.clock_rate
        }
        if(hp.pending.size() > 0u32 && hp.renders == 1u32) { win32_host_dispatch_pending(hp) }
        if(ui_ctx_take_frame_request(&mut hp.ctx) && !hp.state.frame_queued) { hp.state.frame_requested = true }
        win32_host_enqueue_requested_frame(hp, &raw mut hp.state, hp.primary)
        hp.state.dirty = hp.state.frame_queued || hp.state.frame_requested || (hp.state.display.anim.active() && !hp.clock_paused)
        if(hp.state.frame_queued || hp.state.frame_requested) { win32_invalidate(hp) }
        return true
    }
}

@retained
public func win32_host_present_to(host : *mut Win32Host, hdc : window::HDC) : bool {
    unsafe {
        var hp = host
        if(hp == null || hp.presenter.is_closed()) { return false }
        var present_start = clock()
        var r = hp.presenter.present_to(hp.present_damage.as_span(), hdc)
        if(r is Result.Err) { return false }
        hp.presents = hp.presents + 1u32
        hp.last_damage_count = hp.presenter.damage_count()
        hp.last_damage_bounds = hp.presenter.damage_bounds()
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
        win32_host_after_frame(hp)
    }
}

func win32_host_on_timer(host : *mut Win32Host) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        var now = win32_now_ms()
        win32_plan_tick(hp, now)
        if(hp.quit_after_env_ms > 0u32 && !hp.env_quit_done) {
            var elapsed = win32_elapsed(now, hp.start_ms)
            if(elapsed >= hp.quit_after_env_ms as u64) { hp.env_quit_done = true; hp.quit_requested = true }
        }
        if(hp.pending.size() > 0u32) { hp.state.dirty = true }
        var anim = hp.state.display.anim.active() && !hp.clock_paused
        if(hp.state.dirty || anim) { win32_invalidate(hp) }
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

public func win32_host_on_resize(host : *mut Win32Host, w : int, h : int) {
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

public func win32_host_set_focus(host : *mut Win32Host, focused : bool) {
    unsafe {
        var hp = host
        if(hp == null || hp.focused == focused) { return }
        hp.focused = focused
        if(focused) { hp.ctx.focus_window(hp.primary) }
        hp.force_full_present = true
        hp.state.dirty = true
        win32_invalidate(hp)
    }
}

public func win32_host_on_close_request(host : *mut Win32Host) {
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

public func win32_host_event(host : *mut Win32Host, ev : &window::Event) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        if(ev.kind == window::EVENT_CHAR) {
            var ch = ev.key_char
            if(ch >= 32u8 && ch < 127u8) {
                var tmp : [2]char
                tmp[0] = ch as char
                tmp[1] = 0 as char
                var view = unsafe(string_view.make_no_len(&raw mut tmp[0]))
                win32_host_enqueue_text(hp, view, win32_mods_from_event(ev))
            }
            return
        }
        var mapped = map_window_event(ev, hp.scale)
        if(mapped.is_some()) {
            var ue = option_event(mapped, UiEvent {
                window : zeroed<WindowId>(), key : zeroed<Key>(), kind : EventKind.Frame,
                payload : Payload.None(),
                modifiers : Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false },
                local_x : 0.0f, local_y : 0.0f, timestamp_ms : 0.0, frame : 0u64,
                pointer_button : 0u8, scroll_dx : 0.0f, scroll_dy : 0.0f,
                key_code : KeyCode.Unknown, key_repeat : false, text_value : ""
            })
            ue.window = hp.primary
            if(ue.kind == EventKind.PointerMove) {
                win32_host_update_pointer_cursor(hp, ue.local_x, ue.local_y)
            }
            hp.pending.push(ue)
            hp.state.dirty = true
            win32_invalidate(hp)
        }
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

func win32_host_on_char(host : *mut Win32Host, cp : u32) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        var code = cp
        if(cp >= 0xD800u32 && cp <= 0xDBFFu32) {
            hp.pending_high_surrogate = cp
            return
        }
        if(cp >= 0xDC00u32 && cp <= 0xDFFFu32) {
            if(hp.pending_high_surrogate != 0u32) {
                code = 0x10000u32 + ((hp.pending_high_surrogate - 0xD800u32) << 10u32) + (cp - 0xDC00u32)
            } else {
                return
            }
            hp.pending_high_surrogate = 0u32
        } else {
            hp.pending_high_surrogate = 0u32
        }
        if(code < 32u32 || code == 127u32) { return }
        var buf : [4]u8
        var n = win32_utf8_encode(code, &raw mut buf[0])
        var tmp : [5]char
        var i : u32 = 0u32
        while(i < n) { tmp[i as size_t] = buf[i as size_t] as char; i = i + 1u32 }
        tmp[n as size_t] = 0 as char
        var view = unsafe(string_view.make_no_len(&raw mut tmp[0]))
        win32_host_enqueue_text(hp, view, Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false })
    }
}

func win32_host_on_wheel(host : *mut Win32Host, msg : UINT, wp : WPARAM, lp : LPARAM) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        var lpv = lp as i64
        var raw_x = lpv & 0xFFFF
        var raw_y = (lpv >> 16) & 0xFFFF
        if(raw_x >= 32768) { raw_x = raw_x - 65536 }
        if(raw_y >= 32768) { raw_y = raw_y - 65536 }
        var pt = window::POINT { x : raw_x as int32_t, y : raw_y as int32_t }
        var _ok = ScreenToClient(hp.hwnd, &raw mut pt)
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
        win32_host_event(hp, &ev)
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
        var recognized = hp != null && hp.hwnd == hwnd
        if(recognized) {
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
            if(msg == WIN32_WM_CHAR) {
                win32_host_on_char(hp, wp as u32)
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
        }
        if(hp != null && hp.old_wndproc != 0) {
            return CallWindowProcW(hp.old_wndproc as window::WNDPROC, hwnd, msg, wp, lp)
        }
        return 0
    }
}

// ---------------------------------------------------------------------------
// Public observability / contract helpers
// ---------------------------------------------------------------------------

public func win32_host_info(host : *mut Win32Host) : HostInfo {
    unsafe {
        var hp = host
        if(hp == null) {
            return HostInfo { backend : string("win32"), scale : 1.0f, monitors : 1u32, caps : win32_host_caps() }
        }
        return HostInfo { backend : hp.backend.copy(), scale : hp.native_scale, monitors : hp.monitors, caps : win32_host_caps() }
    }
}

public func win32_host_renders(host : *mut Win32Host) : u32 { unsafe { if(host == null) { return 0u32 }; return host.renders } }
public func win32_host_presents(host : *mut Win32Host) : u32 { unsafe { if(host == null) { return 0u32 }; return host.presents } }
public func win32_host_frames(host : *mut Win32Host) : u32 { unsafe { if(host == null) { return 0u32 }; return host.frames } }
public func win32_host_size(host : *mut Win32Host) : Size { unsafe { if(host == null) { return Size.new(0.0f, 0.0f) }; return Size.new(host.width as float, host.height as float) } }
public func win32_host_scale(host : *mut Win32Host) : float { unsafe { if(host == null) { return 1.0f }; return host.scale } }
public func win32_host_damage_count(host : *mut Win32Host) : u32 { unsafe { if(host == null) { return 0u32 }; return host.last_damage_count } }
public func win32_host_damage_bounds(host : *mut Win32Host) : Rect { unsafe { if(host == null) { return Rect.zero() }; return host.last_damage_bounds } }
public func win32_host_cursor_value(host : *mut Win32Host) : Cursor { unsafe { if(host == null) { return Cursor.Arrow }; return host.cursor_value } }
public func win32_host_clipboard_set(host : *mut Win32Host, text : string_view) : bool {
    unsafe {
        var hp = host
        return window::raw::window_set_clipboard(text)
    }
}
public func win32_host_clipboard_get(host : *mut Win32Host) : Option<string> {
    unsafe {
        var hp = host
        return window::raw::window_get_clipboard()
    }
}
public func win32_host_clipboard() : Option<string> { return unsafe(window::raw::window_get_clipboard()) }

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
    if(!headless_font_set_into(&raw mut hfont_set, &options)) {
        win.close()
        return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Font, "font set failed"))
    }
    var viewport = Viewport { size : Size.new(logical_w, logical_h), safe_area : Insets.zero(), breakpoint : headless_breakpoint(logical_w) }
    var state = HeadlessState {
        options : options, frame : headless_make_frame(&options, viewport, scale, 0u64), viewport : viewport,
        theme : headless_theme(&options),
        layout_ctx : ui_internal::new_layout_context(ui_internal::text_context_from_set(&raw mut hfont_set), logical_w, logical_h),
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
    state.layout_ctx.text = ui_internal::text_context_from_set(&raw mut state.font_set)
    state.layout_ctx.text.set_shaper(options.shaper)
    var ctx = ui_ctx_new(state.frame, state.viewport, state.theme, ui_internal::text_context_from_set(&raw mut state.font_set), state.stats, state.focus_key, state.frame.text_scale)
    var primary_id = ctx.window()
    var host = Win32Host {
        app : app as *mut void, start_fn : app_start_wrapper<A>, view_fn : app_view_wrapper<A>,
        dispatch_fn : app_dispatch_wrapper<A>, close_fn : app_close_wrapper<A>,
        canvas_paint_fn : app_canvas_paint_wrapper<A>,
        win : &raw mut win, hwnd : hwnd, old_wndproc : 0, subclassed : false,
        options : options, state : state, ctx : ctx,
        width : physical_w, height : physical_h, scale : scale,
        started : false, quit_requested : false, quit_posted : false, close_seen : false,
        pending : vector<UiEvent>(), frames : 0u32, backend : string("win32"), native_scale : native_scale,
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
        pending_high_surrogate : 0u32, timer_id : 0u32, start_ms : run_start_ms, first_present_ms : 0u64
    }
    host.presenter = Win32Presenter.new(&raw mut host.state.buffer, hwnd, scale, monitors)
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
    win.show()
    win.focus()
    if(host.renders == 0u32) {
        var rendered = win32_host_render(&raw mut host)
        if(rendered) { var _p = win32_host_present_to(&raw mut host, null) }
    }
    var tid = unsafe(SetTimer(null, 0 as UINT, 16u32, win32_timer_proc as *mut void))
    host.timer_id = tid as u32
    unsafe { window::raw::window_run() }
    if(host.timer_id != 0u32) {
        var _k = unsafe(KillTimer(null, host.timer_id as UINT))
        host.timer_id = 0u32
    }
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
            pixels_converted : stat_pixels_converted, pixels_painted : stat_pixels_painted
        }
    }
    host.presenter.close()
    ui_ctx_update(&mut host.ctx, host.state.frame, host.state.viewport, ui_internal::text_context_from_set(&raw mut host.state.font_set), host.state.stats)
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
    if(win.is_open()) { win.close() }
    unsafe { g_win32_host = null }
    host.state.font_set.close()
    return Result.Ok<Unit,UiError>(Unit{})
}

} // namespace ui_native
