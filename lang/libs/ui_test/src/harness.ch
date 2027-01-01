// P6.1 reusable headless harness. Drives a real `Application` through the
// production view -> reconcile -> layout -> display -> semantics pipeline and
// routes every input through the real `UiEvent`/`headless_dispatch_event`
// host path. No app callback shortcuts.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;
using std::Unit;

public const DEFAULT_SETTLE_FRAME_LIMIT : u32 = 120u32
public const DEFAULT_WAIT_TIMEOUT_MS : u32 = 1000u32
public const MAX_WAIT_FRAME_LIMIT : u32 = 2400u32
public const FRAME_STEP_MS : u32 = 16u32

@retained
public func frames_for_timeout(timeout_ms : u32) : u32 {
    var frames = (timeout_ms + (FRAME_STEP_MS - 1u32)) / FRAME_STEP_MS
    if(frames < 1u32) { frames = 1u32 }
    if(frames > MAX_WAIT_FRAME_LIMIT) { frames = MAX_WAIT_FRAME_LIMIT }
    return frames
}

@retained
protected func is_finite_float(x : float) : bool { return Size.new(x, 0.0f).is_finite() }
@retained
protected func is_finite_size(w : float, h : float) : bool { return Size.new(w, h).is_finite() }

// Exact harness clock semantics:
//   * `Options.fixed_time == true` (what deterministic tests use): `now_ms`
//     starts at 0 and only `advance(ms)` changes it. No clock is read and
//     nothing sleeps.
//   * `Options.fixed_time == false`: the harness records a monotonic
//     `std::chrono::Instant` at construction and, before every frame, sets
//     `now_ms` to the milliseconds elapsed since then. `advance(ms)` waits
//     (bounded by `ms`) until that much time has elapsed and then runs a
//     frame, so it never moves time backwards.
@retained
protected func clock_elapsed_ms(origin : &std::chrono::Instant) : double {
    var d = origin.elapsed()
    return (d.as_secs() as double) * 1000.0 + (d.subsec_nanos() as double) / 1000000.0
}

@retained
protected func ui_fail(err : UiError) : TestError { return TestError.UiFailure(err) }

@retained
protected func make_headless_state(options : &Options, viewport : Viewport, scale : float,
                         physical_w : u32, physical_h : u32) : Result<HeadlessState, UiError> {
    var capacity = options.limits.max_view_nodes
    if(capacity == 0u32) { capacity = 8192u32 }
    var display_cap = options.limits.max_display_commands
    if(display_cap == 0u32) { display_cap = 8192u32 }
    var font_set = ui_internal::text_font_set_new()
    if(!unsafe(headless_font_set_into(&raw mut font_set, options))) {
        return Result.Err<HeadlessState, UiError>(UiError.make(ErrorCode.Font, "font set failed"))
    }
    var logical_w = options.width as float
    var logical_h = options.height as float
    var state = HeadlessState {
        options : unsafe(*options), frame : headless_make_frame(options, viewport, scale, 0u64),
        viewport : viewport, theme : headless_theme(options),
        layout_ctx : ui_internal::new_layout_context(unsafe(ui_internal::text_context_from_set(&raw mut font_set)), logical_w, logical_h),
        font_set : font_set,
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
    state.layout_ctx.text = unsafe(ui_internal::text_context_from_set(&raw mut state.font_set))
    state.layout_ctx.text.set_shaper(options.shaper)
    return Result.Ok<HeadlessState, UiError>(state)
}

@retained
protected func make_pointer_event(kind : EventKind, x : float, y : float, button : u8,
                        now_ms : double, frame : u64) : UiEvent {
    return UiEvent {
        window : zeroed<WindowId>(), key : zeroed<Key>(), kind : kind,
        payload : Payload.Pointer(PointerPayload {
            button : button, press_count : 1u8, pointer_kind : 1u8,
            pressure : 1.0f, tilt_x : 0.0f, tilt_y : 0.0f
        }),
        modifiers : Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false },
        local_x : x, local_y : y, timestamp_ms : now_ms, frame : frame,
        pointer_button : button, scroll_dx : 0.0f, scroll_dy : 0.0f,
        key_code : KeyCode.Unknown, key_repeat : false, text_value : ""
    }
}

@retained
protected func make_touch_event(kind : EventKind, x : float, y : float, button : u8,
                                now_ms : double, frame : u64) : UiEvent {
    return UiEvent {
        window : zeroed<WindowId>(), key : zeroed<Key>(), kind : kind,
        payload : Payload.Pointer(PointerPayload {
            button : button, press_count : 1u8, pointer_kind : 2u8,
            pressure : 1.0f, tilt_x : 0.0f, tilt_y : 0.0f
        }),
        modifiers : Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false },
        local_x : x, local_y : y, timestamp_ms : now_ms, frame : frame,
        pointer_button : button, scroll_dx : 0.0f, scroll_dy : 0.0f,
        key_code : KeyCode.Unknown, key_repeat : false, text_value : ""
    }
}

@retained
protected func make_scroll_event(x : float, y : float, dx : float, dy : float,
                       now_ms : double, frame : u64) : UiEvent {
    return UiEvent {
        window : zeroed<WindowId>(), key : zeroed<Key>(), kind : EventKind.Scroll,
        payload : Payload.Scroll(ScrollPayload { dx : dx, dy : dy, phase : 1u8 }),
        modifiers : Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false },
        local_x : x, local_y : y, timestamp_ms : now_ms, frame : frame,
        pointer_button : 0u8, scroll_dx : dx, scroll_dy : dy,
        key_code : KeyCode.Unknown, key_repeat : false, text_value : ""
    }
}

@retained
protected func make_key_event(kind : EventKind, code : KeyCode, mods : Modifiers,
                    now_ms : double, frame : u64) : UiEvent {
    return UiEvent {
        window : zeroed<WindowId>(), key : zeroed<Key>(), kind : kind,
        payload : Payload.Key(KeyPayload { code : code, repeat : false, text : Option.None<string_view>() }),
        modifiers : mods, local_x : 0.0f, local_y : 0.0f, timestamp_ms : now_ms, frame : frame,
        pointer_button : 0u8, scroll_dx : 0.0f, scroll_dy : 0.0f,
        key_code : code, key_repeat : false, text_value : ""
    }
}

@retained
protected func make_text_event(text : string_view, now_ms : double, frame : u64) : UiEvent {
    return UiEvent {
        window : zeroed<WindowId>(), key : zeroed<Key>(), kind : EventKind.TextInput,
        payload : Payload.Text(TextPayload { text : text }),
        modifiers : Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false },
        local_x : 0.0f, local_y : 0.0f, timestamp_ms : now_ms, frame : frame,
        pointer_button : 0u8, scroll_dx : 0.0f, scroll_dy : 0.0f,
        key_code : KeyCode.Unknown, key_repeat : false, text_value : text
    }
}

@retained
protected func make_frame_event(now_ms : double, frame : u64) : UiEvent {
    return UiEvent {
        window : zeroed<WindowId>(), key : zeroed<Key>(), kind : EventKind.Frame,
        payload : Payload.None(),
        modifiers : Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false },
        local_x : 0.0f, local_y : 0.0f, timestamp_ms : now_ms, frame : frame,
        pointer_button : 0u8, scroll_dx : 0.0f, scroll_dy : 0.0f,
        key_code : KeyCode.Unknown, key_repeat : false, text_value : ""
    }
}

// A masked pixel is explicitly outside the compared region. Masks are in
// device-space pixels (the same space as the screenshot buffer), and a mask
// covers a pixel when the pixel centre lies in the half-open rectangle.
@retained
protected func golden_pixel_masked(masks : &[Rect], x : u32, y : u32) : bool {
    if(masks.size() == 0u) { return false }
    var px = (x as float) + 0.5f
    var py = (y as float) + 0.5f
    var i : size_t = 0u
    unsafe {
        while(i < masks.size()) {
            var r = masks.data()[i]
            if(px >= r.x && px < r.x2() && py >= r.y && py < r.y2()) { return true }
            i = i + 1u
        }
    }
    return false
}

// ---------------------------------------------------------------------------
// UiHarness
// ---------------------------------------------------------------------------

@retained
public struct UiHarness<A : Application> {
    internal var app_value : *mut A
    internal var options : Options
    internal var state_hook : AppStateHook
    internal var state : HeadlessState
    internal var ctx : UiCtx
    internal var tree : ui_internal::SemanticsTree
    internal var viewport : Viewport
    internal var scale : float
    internal var physical_w : u32
    internal var physical_h : u32
    internal var now_ms : double
    internal var real_clock : bool
    internal var clock_origin : std::chrono::Instant
    internal var has_frame : bool
    internal var snapshot_value : Snapshot

    // Frozen construction spelling from API.md §11. Delegates to the same real
    // construction path as the supported free factory `make_harness`.
    @retained
    public func new(app_ : &mut A, options_ : Options) : Result<UiHarness<A>, UiError> {
        return make_harness(app_, options_)
    }

    @retained
    public func app(&self) : &A { unsafe { return &*self.app_value } }
    @retained
    public func app_mut(&mut self) : &mut A { unsafe { return &mut *self.app_value } }
    @retained
    public func size(&self) : Size { return self.viewport.size }
    @retained
    public func frame_count(&self) : u32 { return self.state.frames_run }
    @retained
    public func pending_events(&self) : u32 { return headless_queue_size() }
    @retained
    public func dirty(&self) : bool { return self.state.dirty }
    @retained
    public func idle(&self) : bool { return !self.state.dirty && headless_queue_size() == 0u32 }
    @retained
    public func stats(&self) : FrameStats { return self.state.stats }
    @retained
    public func theme_mode(&self) : ThemeMode { return self.ctx.theme_mode() }
    @retained
    public func text_scale_value(&self) : float { return self.ctx.text_scale() }
    @retained
    public func reduced_motion(&self) : bool { return self.options.reduced_motion }
    @retained
    public func snapshot(&self) : &Snapshot { return &self.snapshot_value }
    @retained
    public func semantics_tree(&self) : &ui_internal::SemanticsTree { return &self.tree }

    @retained
    public func set_theme(&mut self, mode : ThemeMode) {
        self.options.theme = mode
        self.state.options.theme = mode
        self.state.theme = headless_theme(&self.options)
        self.state.frame.theme = headless_theme_mode(&self.options)
        self.state.dirty = true
    }
    @retained
    public func set_reduced_motion(&mut self, on : bool) {
        self.options.reduced_motion = on
        self.state.options.reduced_motion = on
        self.state.frame.reduced_motion = on
        self.state.dirty = true
    }
    @retained
    public func set_text_scale(&mut self, scale : float) {
        if(scale <= 0.0f || !(scale == scale) || !is_finite_float(scale)) { return }
        self.ctx.set_text_scale(scale)
        self.options.font_size_scale = scale
        self.state.options.font_size_scale = scale
        self.state.frame.text_scale = scale
        self.state.dirty = true
    }
    @retained
    public func set_scale(&mut self, scale : float) {
        if(scale <= 0.0f || !(scale == scale) || !is_finite_float(scale)) { return }
        self.scale = scale
        self.options.scale = scale
        self.state.options.scale = scale
        self.physical_w = (self.viewport.size.width * scale) as u32
        self.physical_h = (self.viewport.size.height * scale) as u32
        self.state.frame.scale = scale
        self.state.buffer = ui_internal::ColorBuffer.new(self.physical_w, self.physical_h)
        self.state.buffer_ready = false
        self.state.dirty = true
    }
    @retained
    public func set_size(&mut self, w : float, h : float) {
        if(w <= 0.0f || h <= 0.0f || !(w == w) || !(h == h) || !is_finite_size(w, h)) { return }
        self.options.width = w as i32
        self.options.height = h as i32
        self.state.options.width = w as i32
        self.state.options.height = h as i32
        self.viewport = Viewport { size : Size.new(w, h), safe_area : Insets.zero(), breakpoint : headless_breakpoint(w) }
        self.state.viewport = self.viewport
        self.state.layout_ctx = ui_internal::new_layout_context(unsafe(ui_internal::text_context_from_set(&raw mut self.state.font_set)), w, h)
        self.state.layout_ctx.text.set_shaper(self.options.shaper)
        self.state.builder.text_ctx = &raw mut self.state.layout_ctx.text
        self.physical_w = (w * self.scale) as u32
        self.physical_h = (h * self.scale) as u32
        self.state.buffer = ui_internal::ColorBuffer.new(self.physical_w, self.physical_h)
        self.state.buffer_ready = false
        self.state.dirty = true
    }

    // P5.7: real durable-state helpers. Focus routes through the production
    // focus transition; scroll is applied to the real layout state.
    @retained
    public func focus_key(&mut self, k : Key) : Result<Unit, UiError> {
        var r = headless_set_focus(unsafe(&mut *self.app_value), &mut self.state, &mut self.ctx, Option.Some<Key>(k))
        if(r is Result.Ok) { self.state.dirty = true }
        return r
    }
    @retained
    public func clear_focus(&mut self) : Result<Unit, UiError> {
        var r = headless_set_focus(unsafe(&mut *self.app_value), &mut self.state, &mut self.ctx, Option.None<Key>())
        if(r is Result.Ok) { self.state.dirty = true }
        return r
    }
    @retained
    public func set_scroll_key(&mut self, k : Key, p : Point) {
        self.ctx.set_scroll(k, p)
        ui_internal::layout_set_scroll(&mut self.state.layout, k, p)
        self.state.dirty = true
    }

    // Capture real host-owned state plus the opt-in app hook. An app that does
    // not register a StateHook contributes no app state.
    @retained
    public func capture_state(&mut self) : UiState {
        var implemented = self.state_hook.is_available()
        var app_json = string()
        if(implemented) { app_json = self.state_hook.snapshot() }
        return ui_state_capture(&self.ctx, &self.tree, self.state.frame_no, app_json.to_view(), implemented)
    }

    // Restore a validated snapshot through the same core used by the native
    // debug host. The app hook runs first (no partial host apply on rejection).
    @retained
    public func restore_state(&mut self, st : &UiState) : Result<Unit, UiError> {
        if(st.version != UI_STATE_VERSION) {
            return Result.Err<Unit, UiError>(UiError.make(ErrorCode.InvalidArgument, "unsupported state version"))
        }
        if(st.app_implemented) {
            var ar = self.state_hook.restore(st.app_json.to_view())
            if(ar is Result.Err) { return ar }
        }
        var r = unsafe(ui_state_apply(&raw mut self.state, &raw mut self.ctx, &raw mut self.options, st))
        if(r is Result.Err) { return r }
        self.state.dirty = true
        return Result.Ok<Unit, UiError>(Unit{})
    }

    @retained
    public func frame(&mut self) : Result<FrameStats, UiError> {
        if(self.real_clock) {
            self.now_ms = clock_elapsed_ms(&self.clock_origin)
        }
        var frame = self.state.frame
        frame.frame = self.state.frame_no
        frame.viewport = self.viewport
        frame.scale = self.scale
        frame.now_ms = self.now_ms
        frame.theme = headless_theme_mode(&self.options)
        self.state.frame = frame
        self.state.builder.frame_data = frame
        self.state.builder.viewport_data = self.viewport
        // Rebind the layout text context to this harness's own font set every
        // frame. `HeadlessState`/`UiHarness` are returned by value, so a text
        // context captured during construction can point at a moved-from stack
        // copy; TCC keeps that stale pointer and crashes in text shaping.
        self.state.layout_ctx.text = unsafe(ui_internal::text_context_from_set(&raw mut self.state.font_set))
        self.state.layout_ctx.text.set_shaper(self.options.shaper)
        self.state.builder.text_ctx = &raw mut self.state.layout_ctx.text

        ui_internal::reset_view_builder(&mut self.state.builder)
        var app_ref = unsafe(&mut *self.app_value)
        var vr = app_ref.view(&frame, &mut self.state.builder)
        if(vr is Result.Err) {
            var Err(ve) = vr else return Result.Err<FrameStats, UiError>(UiError.make(ErrorCode.Internal, "view corrupt"))
            return Result.Err<FrameStats, UiError>(ve)
        }
        var Ok(root) = vr else return Result.Err<FrameStats, UiError>(UiError.make(ErrorCode.Internal, "view corrupt"))
        if(!root.is_valid()) {
            return Result.Err<FrameStats, UiError>(UiError.make(ErrorCode.Layout, "application returned an invalid root"))
        }
        if(ui_internal::view_diagnostic_count(&self.state.builder) != 0u32) {
            var code = ui_internal::view_last_diagnostic(&self.state.builder)
            return Result.Err<FrameStats, UiError>(UiError.make(code, "view builder rejected a node"))
        }
        var builder_error = ui_internal::view_first_error(&self.state.builder)
        if(builder_error is Option.Some) {
            var Some(be) = builder_error else return Result.Err<FrameStats, UiError>(UiError.make(ErrorCode.Internal, "builder error corrupt"))
            return Result.Err<FrameStats, UiError>(be)
        }
        self.state.view_calls = self.state.view_calls + 1u32
        if(self.scale != 1.0f) {
            self.state.builder.transform(ui_internal::view_root(&self.state.builder), Transform2D.scale(self.scale, self.scale))
        }
        var rec = ui_internal::reconcile(&mut self.state.retained, &self.state.builder)
        if(rec is Result.Err) {
            var Err(re) = rec else return Result.Err<FrameStats, UiError>(UiError.make(ErrorCode.Internal, "reconcile corrupt"))
            return Result.Err<FrameStats, UiError>(re)
        }

        self.state.display.focus_key = self.state.focus_key
        self.state.display.hover_key = self.state.hover_key
        self.state.display.pressed_key = self.state.pressed_key
        self.state.display.anim_now = self.now_ms
        self.state.display.anim_reduced = self.options.reduced_motion
        self.state.display.theme_mode = self.state.frame.theme
        ui_internal::animation_prepare_layout(&mut self.state.display.anim, &mut self.state.builder, &self.state.layout, &self.state.theme)
        var layout_stats = ui_internal::layout_run(&mut self.state.layout, &self.state.builder, &self.state.layout_ctx, &self.state.theme)
        if(ui_internal::layout_warning_count(&self.state.layout) != 0u32) {
            return Result.Err<FrameStats, UiError>(UiError.make(ErrorCode.Layout, "layout produced warnings"))
        }
        var _commands = ui_internal::display_build(&mut self.state.display, &self.state.builder, &self.state.layout, &self.state.theme, &self.state.layout_ctx.text, Size.new(self.physical_w as float, self.physical_h as float))
        unsafe(self.ctx.render_edit_overlay(&raw mut self.state.display, &self.state.builder, &self.state.layout, &self.state.layout_ctx.text, &self.state.theme, self.state.frame.now_ms, self.state.options.reduced_motion))
        var ui_before_cmds = self.state.display.list.commands.size() as u32
        var paint_err = headless_paint_and_splice(unsafe(&mut *self.app_value), &mut self.state, self.scale, ui_before_cmds)
        if(paint_err.is_some()) {
            return Result.Err<FrameStats, UiError>(headless_option_error(paint_err, UiError.make(ErrorCode.Internal, "paint result corrupt")))
        }
        // The display list changed; the rasterized buffer no longer reflects it.
        self.state.buffer_ready = false
        ui_internal::semantics_build_into(&mut self.tree, &self.state.builder, &self.state.layout, &self.state.theme, self.viewport.size, self.state.focus_key)

        var st = headless_zero_stats()
        st.frame = self.state.frame_no
        st.nodes = ui_internal::view_node_count(&self.state.builder)
        st.visited = st.nodes
        st.relaid_out = layout_stats.visited
        st.layout_nodes = ui_internal::layout_node_count(&self.state.layout)
        st.commands = ui_internal::display_command_count(&self.state.display)
        st.glyphs = ui_internal::display_glyph_count(&self.state.display)
        st.paint_bytes = (self.physical_w as u64) * (self.physical_h as u64) * 4u64
        st.full_repaints = 1u32
        st.settle_frames = self.state.frames_run + 1u32
        self.state.stats = st
        self.state.frames_run = self.state.frames_run + 1u32
        self.state.frame_no = self.state.frame_no + 1u64
        self.state.dirty = false
        self.snapshot_value = capture(&self.tree, &self.state.layout)
        self.snapshot_value.frame = st.frame
        self.has_frame = true

        var textctx = unsafe(ui_internal::text_context_from_set(&raw mut self.state.font_set))
        ui_ctx_update(&mut self.ctx, self.state.frame, self.viewport, textctx, self.state.stats)
        ui_ctx_set_focus(&mut self.ctx, self.state.focus_key)
        ui_ctx_clear_dirty(&mut self.ctx)
        if(headless_queue_size() > 0u32) {
            var er = headless_dispatch_events(unsafe(&mut *self.app_value), &mut self.state, &mut self.ctx)
            if(er is Result.Err) {
                var Err(ee) = er else return Result.Err<FrameStats, UiError>(UiError.make(ErrorCode.Internal, "event corrupt"))
                return Result.Err<FrameStats, UiError>(ee)
            }
        } else {
            var tick = make_frame_event(self.state.frame.now_ms, self.state.frame_no - 1u64)
            var ur = headless_call_update(unsafe(&mut *self.app_value), &mut self.state, &mut self.ctx, &tick)
            if(ur is Result.Err) {
                var Err(ue) = ur else return Result.Err<FrameStats, UiError>(UiError.make(ErrorCode.Internal, "update corrupt"))
                return Result.Err<FrameStats, UiError>(ue)
            }
        }
        var frame_requested = ui_ctx_take_frame_request(&mut self.ctx)
        self.state.dirty = ui_ctx_dirty(&self.ctx) || frame_requested || self.state.error_active
        self.state.focus_key = ui_ctx_focus(&self.ctx)
        self.state.theme = ui_ctx_theme(&self.ctx)
        var fi = self.ctx.frame_info()
        self.state.frame.theme = fi.theme
        self.state.frame.text_scale = fi.text_scale
        return Result.Ok<FrameStats, UiError>(self.state.stats)
    }

    @retained
    public func advance(&mut self, ms : double) : Result<FrameStats, UiError> {
        if(self.real_clock) {
            if(ms > 0.0) {
                var target = self.now_ms + ms
                var current = clock_elapsed_ms(&self.clock_origin)
                if(current < target) {
                    var wait_ms = target - current
                    if(wait_ms > 0.0) {
                        std::concurrent.sleep_ms(wait_ms as ulong)
                    }
                }
            }
            return self.frame()
        }
        if(ms > 0.0) { self.now_ms = self.now_ms + ms }
        return self.frame()
    }

    @retained
    public func settle(&mut self) : Result<u32, UiError> {
        return self.settle_bounded(DEFAULT_SETTLE_FRAME_LIMIT)
    }

    // Bounded, deterministic settle: frame budget only, no sleeps.
    @retained
    public func settle_bounded(&mut self, frame_limit : u32) : Result<u32, UiError> {
        var frames = 0u32
        var first = !self.has_frame
        while(first || self.state.dirty) {
            if(frames >= frame_limit) {
                return Result.Err<u32, UiError>(UiError.make(ErrorCode.Timeout, "settle exceeded frame budget"))
            }
            var r = self.frame()
            if(r is Result.Err) {
                var Err(e) = r else return Result.Err<u32, UiError>(UiError.make(ErrorCode.Internal, "frame corrupt"))
                return Result.Err<u32, UiError>(e)
            }
            frames = frames + 1u32
            first = false
        }
        return Result.Ok<u32, UiError>(frames)
    }

    // App-state predicate. Evaluated before and after every deterministic frame.
    @retained
    public func wait_until(&mut self, pred : (x : &A) => bool, timeout_ms : u32) : Result<Unit, UiError> {
        var limit = frames_for_timeout(timeout_ms)
        var frames = 0u32
        if(pred(unsafe(&*self.app_value))) { return Result.Ok<Unit, UiError>(Unit{}) }
        while(frames < limit) {
            var r = self.frame()
            if(r is Result.Err) {
                var Err(e) = r else return Result.Err<Unit, UiError>(UiError.make(ErrorCode.Internal, "frame corrupt"))
                return Result.Err<Unit, UiError>(e)
            }
            frames = frames + 1u32
            if(pred(unsafe(&*self.app_value))) { return Result.Ok<Unit, UiError>(Unit{}) }
        }
        return Result.Err<Unit, UiError>(UiError.make(ErrorCode.Timeout, "wait_until exceeded frame budget"))
    }

    // Snapshot predicate (semantics/state conditions) with a deterministic
    // frame bound. Returns the number of frames advanced.
    @retained
    public func wait_for(&mut self, pred : (s : &Snapshot) => bool, timeout_ms : u32) : Result<u32, TestError> {
        var limit = frames_for_timeout(timeout_ms)
        var frames = 0u32
        if(pred(&self.snapshot_value)) { return Result.Ok<u32, TestError>(frames) }
        while(frames < limit) {
            var r = self.frame()
            if(r is Result.Err) {
                var Err(e) = r else return Result.Err<u32, TestError>(TestError.InvalidArgument("frame corrupt"))
                return Result.Err<u32, TestError>(TestError.UiFailure(e))
            }
            frames = frames + 1u32
            if(pred(&self.snapshot_value)) { return Result.Ok<u32, TestError>(frames) }
        }
        return Result.Err<u32, TestError>(TestError.Timeout(frames, timeout_ms))
    }

    @retained
    public func wait_for_query(&mut self, q : Query, timeout_ms : u32) : Result<NodeId, TestError> {
        var limit = frames_for_timeout(timeout_ms)
        var frames = 0u32
        while(frames <= limit) {
            var found = snapshot_find(&self.snapshot_value, &q)
            if(found is Result.Ok) {
                var Ok(id) = found else return Result.Err<NodeId, TestError>(TestError.InvalidArgument("find corrupt"))
                return Result.Ok<NodeId, TestError>(id)
            }
            if(frames == limit) { break }
            var r = self.frame()
            if(r is Result.Err) {
                var Err(e) = r else return Result.Err<NodeId, TestError>(TestError.InvalidArgument("frame corrupt"))
                return Result.Err<NodeId, TestError>(TestError.UiFailure(e))
            }
            frames = frames + 1u32
        }
        return Result.Err<NodeId, TestError>(TestError.Timeout(frames, timeout_ms))
    }

    @retained
    public func wait_idle(&mut self, timeout_ms : u32) : Result<u32, TestError> {
        var limit = frames_for_timeout(timeout_ms)
        var frames = 0u32
        while(frames <= limit) {
            if(self.idle()) { return Result.Ok<u32, TestError>(frames) }
            if(frames == limit) { break }
            var r = self.frame()
            if(r is Result.Err) {
                var Err(e) = r else return Result.Err<u32, TestError>(TestError.InvalidArgument("frame corrupt"))
                return Result.Err<u32, TestError>(TestError.UiFailure(e))
            }
            frames = frames + 1u32
        }
        return Result.Err<u32, TestError>(TestError.Timeout(frames, timeout_ms))
    }

    // -----------------------------------------------------------------------
    // Queries
    // -----------------------------------------------------------------------
    @retained
    public func find_role(&self, role : Role) : Option<NodeId> {
        var q = Query.make().with_role(role)
        var found = snapshot_find(&self.snapshot_value, &q)
        if(found is Result.Ok) { var Ok(id) = found else return Option.None<NodeId>(); return Option.Some<NodeId>(id) }
        return Option.None<NodeId>()
    }
    @retained
    public func find_name(&self, name : string_view) : Option<NodeId> {
        var q = Query.make().with_name(name)
        var found = snapshot_find(&self.snapshot_value, &q)
        if(found is Result.Ok) { var Ok(id) = found else return Option.None<NodeId>(); return Option.Some<NodeId>(id) }
        return Option.None<NodeId>()
    }
    @retained
    public func find_test_id(&self, id : string_view) : Option<NodeId> {
        var q = Query.make().with_test_id(id)
        var found = snapshot_find(&self.snapshot_value, &q)
        if(found is Result.Ok) { var Ok(fid) = found else return Option.None<NodeId>(); return Option.Some<NodeId>(fid) }
        return Option.None<NodeId>()
    }
    @retained
    public func find_one(&self, q : Query) : Result<NodeId, TestError> { return snapshot_find(&self.snapshot_value, &q) }
    @retained
    public func find_all(&self, q : Query) : vector<NodeId> { return snapshot_find_all(&self.snapshot_value, &q) }
    @retained
    public func within(&self, parent : NodeId, q : Query) : Result<vector<NodeId>, TestError> { return snapshot_within(&self.snapshot_value, parent, &q) }
    @retained
    public func focused(&self) : Option<NodeId> { return snapshot_focused(&self.snapshot_value) }
    @retained
    public func by_key(&self, key : Key) : Option<NodeId> { return snapshot_by_key(&self.snapshot_value, key) }
    @retained
    public func resolve(&self, id : NodeId) : Result<u32, TestError> { return snapshot_resolve(&self.snapshot_value, id) }
    @retained
    public func scroll_offset(&self, key : Key) : Point {
        return ui_internal::layout_scroll_offset(&self.state.layout, key)
    }
    @retained
    public func semantics(&self, id : NodeId) : Option<Semantics> {
        var r = snapshot_resolve(&self.snapshot_value, id)
        if(r is Result.Err) { return Option.None<Semantics>() }
        var Ok(ix) = r else return Option.None<Semantics>()
        return Option.Some<Semantics>(ui_internal::semantics_node_at(&self.tree, ix).semantics)
    }
    @retained
    public func bounds(&self, id : NodeId) : Option<Rect> {
        var r = snapshot_resolve(&self.snapshot_value, id)
        if(r is Result.Err) { return Option.None<Rect>() }
        var Ok(ix) = r else return Option.None<Rect>()
        return Option.Some<Rect>(snapshot_node_at(&self.snapshot_value, ix).bounds)
    }
    @retained
    public func text_of(&self, id : NodeId) : Option<string_view> {
        var r = snapshot_resolve(&self.snapshot_value, id)
        if(r is Result.Err) { return Option.None<string_view>() }
        var Ok(ix) = r else return Option.None<string_view>()
        var n = ui_internal::semantics_node_at(&self.tree, ix)
        return Option.Some<string_view>(n.semantics.label)
    }
    @retained
    public func tree_summary(&self) : string { return tree_summary_text(&self.snapshot_value) }

    // -----------------------------------------------------------------------
    // Assertions
    // -----------------------------------------------------------------------
    @retained
    public func assert_semantics(&self, expected : &ComponentSpec) : Result<Unit, TestError> {
        return assert_semantics_snapshot(&self.snapshot_value, expected)
    }
    @retained
    public func assert_page(&self, expected : &PageSpec) : Result<Unit, TestError> {
        var r = assert_page_snapshot(&self.snapshot_value, expected)
        if(r is Result.Err) { return r }
        if(expected.require_audit_clean) {
            var report = self.audit()
            var errors = ui_internal::audit_error_count(&report)
            if(errors != 0u32) {
                var msg = string("  - audit: expected 0 errors, got ")
                append_u32(&mut msg, errors)
                msg.append_view("\n")
                var tree = tree_summary_text(&self.snapshot_value)
                return Result.Err<Unit, TestError>(error_assertion("PAGE-AUDIT", msg.to_view(), tree.to_view()))
            }
        }
        return Result.Ok<Unit, TestError>(Unit{})
    }
    @retained
    public func assert_no_overflow(&self) : Result<Unit, TestError> {
        return assert_no_overflow_snapshot(&self.snapshot_value)
    }
    @retained
    public func overflow_findings(&self) : vector<OverflowFinding> { return overflow_findings_snapshot(&self.snapshot_value) }

    // -----------------------------------------------------------------------
    // Input — all events go through headless_dispatch_event (the host path).
    // -----------------------------------------------------------------------
    @retained
    protected func dispatch(&mut self, ev : &UiEvent) : Result<Unit, UiError> {
        return headless_dispatch_event(unsafe(&mut *self.app_value), &mut self.state, &mut self.ctx, ev)
    }

    @retained
    protected func center_of(&self, id : NodeId) : Result<Point, TestError> {
        var r = snapshot_resolve(&self.snapshot_value, id)
        if(r is Result.Err) {
            var Err(e) = r else return Result.Err<Point, TestError>(TestError.InvalidArgument("resolve corrupt"))
            return Result.Err<Point, TestError>(e)
        }
        var Ok(ix) = r else return Result.Err<Point, TestError>(TestError.InvalidArgument("resolve corrupt"))
        var b = snapshot_node_at(&self.snapshot_value, ix).bounds
        return Result.Ok<Point, TestError>(Point { x : b.x + b.w * 0.5f, y : b.y + b.h * 0.5f })
    }

    @retained
    protected func send_pointer(&mut self, kind : EventKind, x : float, y : float, button : u8) : Result<Unit, TestError> {
        var ev = make_pointer_event(kind, x, y, button, self.now_ms, self.state.frame_no)
        var r = self.dispatch(&ev)
        if(r is Result.Err) {
            var Err(e) = r else return Result.Err<Unit, TestError>(TestError.InvalidArgument("dispatch corrupt"))
            return Result.Err<Unit, TestError>(TestError.UiFailure(e))
        }
        return Result.Ok<Unit, TestError>(Unit{})
    }

    @retained
    public func pointer(&mut self, kind : EventKind, x : float, y : float) : Result<Unit, UiError> {
        var button : u8 = 0u8
        if(kind == EventKind.Press || kind == EventKind.Release || kind == EventKind.Click || kind == EventKind.DoubleClick) { button = 1u8 }
        var ev = make_pointer_event(kind, x, y, button, self.now_ms, self.state.frame_no)
        return self.dispatch(&ev)
    }

    @retained
    public func click(&mut self, id : NodeId) : Result<Unit, UiError> {
        var c = self.center_of(id)
        if(c is Result.Err) {
            var Err(e) = c else return Result.Err<Unit, UiError>(UiError.make(ErrorCode.InvalidArgument, "click center corrupt"))
            return Result.Err<Unit, UiError>(as_ui_error(e))
        }
        var Ok(p) = c else return Result.Err<Unit, UiError>(UiError.make(ErrorCode.InvalidArgument, "click center corrupt"))
        var mv = self.pointer(EventKind.PointerMove, p.x, p.y)
        if(mv is Result.Err) { return mv }
        var pr = self.pointer(EventKind.Press, p.x, p.y)
        if(pr is Result.Err) { return pr }
        return self.pointer(EventKind.Release, p.x, p.y)
    }

    @retained
    public func double_click(&mut self, id : NodeId) : Result<Unit, UiError> {
        var c = self.center_of(id)
        if(c is Result.Err) {
            var Err(e) = c else return Result.Err<Unit, UiError>(UiError.make(ErrorCode.InvalidArgument, "double click center corrupt"))
            return Result.Err<Unit, UiError>(as_ui_error(e))
        }
        var Ok(p) = c else return Result.Err<Unit, UiError>(UiError.make(ErrorCode.InvalidArgument, "double click center corrupt"))
        var mv = self.pointer(EventKind.PointerMove, p.x, p.y)
        if(mv is Result.Err) { return mv }
        var a = self.pointer(EventKind.Press, p.x, p.y)
        if(a is Result.Err) { return a }
        var b = self.pointer(EventKind.Release, p.x, p.y)
        if(b is Result.Err) { return b }
        var c2 = self.pointer(EventKind.Press, p.x, p.y)
        if(c2 is Result.Err) { return c2 }
        return self.pointer(EventKind.Release, p.x, p.y)
    }

    @retained
    public func hover(&mut self, id : NodeId) : Result<Unit, UiError> {
        var c = self.center_of(id)
        if(c is Result.Err) {
            var Err(e) = c else return Result.Err<Unit, UiError>(UiError.make(ErrorCode.InvalidArgument, "hover center corrupt"))
            return Result.Err<Unit, UiError>(as_ui_error(e))
        }
        var Ok(p) = c else return Result.Err<Unit, UiError>(UiError.make(ErrorCode.InvalidArgument, "hover center corrupt"))
        return self.pointer(EventKind.PointerMove, p.x, p.y)
    }

    @retained
    public func press(&mut self, id : NodeId) : Result<Unit, UiError> {
        var c = self.center_of(id)
        if(c is Result.Err) {
            var Err(e) = c else return Result.Err<Unit, UiError>(UiError.make(ErrorCode.InvalidArgument, "press center corrupt"))
            return Result.Err<Unit, UiError>(as_ui_error(e))
        }
        var Ok(p) = c else return Result.Err<Unit, UiError>(UiError.make(ErrorCode.InvalidArgument, "press center corrupt"))
        return self.pointer(EventKind.Press, p.x, p.y)
    }

    @retained
    public func release(&mut self, id : NodeId) : Result<Unit, UiError> {
        var c = self.center_of(id)
        if(c is Result.Err) {
            var Err(e) = c else return Result.Err<Unit, UiError>(UiError.make(ErrorCode.InvalidArgument, "release center corrupt"))
            return Result.Err<Unit, UiError>(as_ui_error(e))
        }
        var Ok(p) = c else return Result.Err<Unit, UiError>(UiError.make(ErrorCode.InvalidArgument, "release center corrupt"))
        return self.pointer(EventKind.Release, p.x, p.y)
    }

    @retained
    public func touch(&mut self, id : NodeId) : Result<Unit, UiError> {
        var c = self.center_of(id)
        if(c is Result.Err) {
            var Err(e) = c else return Result.Err<Unit, UiError>(UiError.make(ErrorCode.InvalidArgument, "touch center corrupt"))
            return Result.Err<Unit, UiError>(as_ui_error(e))
        }
        var Ok(p) = c else return Result.Err<Unit, UiError>(UiError.make(ErrorCode.InvalidArgument, "touch center corrupt"))
        var mv = make_touch_event(EventKind.PointerMove, p.x, p.y, 0u8, self.now_ms, self.state.frame_no)
        var r = self.dispatch(&mv)
        if(r is Result.Err) { return r }
        var pr = make_touch_event(EventKind.Press, p.x, p.y, 1u8, self.now_ms, self.state.frame_no)
        r = self.dispatch(&pr)
        if(r is Result.Err) { return r }
        var rl = make_touch_event(EventKind.Release, p.x, p.y, 1u8, self.now_ms, self.state.frame_no)
        return self.dispatch(&rl)
    }

    @retained
    public func drag(&mut self, from : NodeId, to : NodeId) : Result<Unit, UiError> {
        var a = self.center_of(from)
        if(a is Result.Err) {
            var Err(e) = a else return Result.Err<Unit, UiError>(UiError.make(ErrorCode.InvalidArgument, "drag start corrupt"))
            return Result.Err<Unit, UiError>(as_ui_error(e))
        }
        var b = self.center_of(to)
        if(b is Result.Err) {
            var Err(e) = b else return Result.Err<Unit, UiError>(UiError.make(ErrorCode.InvalidArgument, "drag end corrupt"))
            return Result.Err<Unit, UiError>(as_ui_error(e))
        }
        var Ok(p0) = a else return Result.Err<Unit, UiError>(UiError.make(ErrorCode.InvalidArgument, "drag start corrupt"))
        var Ok(p1) = b else return Result.Err<Unit, UiError>(UiError.make(ErrorCode.InvalidArgument, "drag end corrupt"))
        var mv = self.pointer(EventKind.PointerMove, p0.x, p0.y)
        if(mv is Result.Err) { return mv }
        var pr = self.pointer(EventKind.Press, p0.x, p0.y)
        if(pr is Result.Err) { return pr }
        var mid = self.pointer(EventKind.PointerMove, (p0.x + p1.x) * 0.5f, (p0.y + p1.y) * 0.5f)
        if(mid is Result.Err) { return mid }
        var over = self.pointer(EventKind.PointerMove, p1.x, p1.y)
        if(over is Result.Err) { return over }
        return self.pointer(EventKind.Release, p1.x, p1.y)
    }

    @retained
    public func scroll(&mut self, id : NodeId, dx : float, dy : float) : Result<Unit, UiError> {
        var c = self.center_of(id)
        if(c is Result.Err) {
            var Err(e) = c else return Result.Err<Unit, UiError>(UiError.make(ErrorCode.InvalidArgument, "scroll center corrupt"))
            return Result.Err<Unit, UiError>(as_ui_error(e))
        }
        var Ok(p) = c else return Result.Err<Unit, UiError>(UiError.make(ErrorCode.InvalidArgument, "scroll center corrupt"))
        var ev = make_scroll_event(p.x, p.y, dx, dy, self.now_ms, self.state.frame_no)
        return self.dispatch(&ev)
    }

    @retained
    public func key(&mut self, code : KeyCode, mods : Modifiers) : Result<Unit, UiError> {
        var down = make_key_event(EventKind.KeyDown, code, mods, self.now_ms, self.state.frame_no)
        var r = self.dispatch(&down)
        if(r is Result.Err) { return r }
        var up = make_key_event(EventKind.KeyUp, code, mods, self.now_ms, self.state.frame_no)
        return self.dispatch(&up)
    }

    // Emit the command bound to a real node key through the same host command
    // path as keyboard activation. Returns Ok without emitting when the key has
    // no enabled command (e.g. a command-less text node).
    @retained
    public func command(&mut self, k : Key) : Result<Unit, UiError> {
        var mods = Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false }
        var r = headless_dispatch_command(unsafe(&mut *self.app_value), &mut self.state, &mut self.ctx, k, mods)
        if(r is Result.Ok) { self.state.dirty = true }
        return r
    }

    @retained
    public func tab(&mut self, backwards : bool) : Result<Unit, UiError> {
        var mods = Modifiers { shift : backwards, ctrl : false, alt : false, meta : false, caps : false }
        return self.key(KeyCode.Tab, mods)
    }

    @retained
    public func type_text(&mut self, text : string_view) : Result<Unit, UiError> {
        var ev = make_text_event(text, self.now_ms, self.state.frame_no)
        return self.dispatch(&ev)
    }

    // IME applies to the active edit model through UiCtx (real edit path).
    @retained
    public func ime(&mut self, ev : ImeTestEvent) : Result<Unit, UiError> {
        var r = self.ctx.ime(ev)
        if(r is Result.Ok) { self.state.dirty = true }
        return r
    }
    @retained
    public func ime_preedit(&mut self, text : string_view, caret : u32) : Result<Unit, UiError> {
        var r = self.ctx.ime_preedit_text(text, caret)
        if(r is Result.Ok) { self.state.dirty = true }
        return r
    }
    @retained
    public func ime_commit(&mut self, text : string_view) : Result<Unit, UiError> {
        var r = self.ctx.ime_commit_text(text)
        if(r is Result.Ok) { self.state.dirty = true }
        return r
    }
    @retained
    public func ime_cancel(&mut self) : Result<Unit, UiError> {
        var r = self.ctx.ime_cancel_text()
        if(r is Result.Ok) { self.state.dirty = true }
        return r
    }

    // -----------------------------------------------------------------------
    // Snapshots / audit / screenshot / golden
    // -----------------------------------------------------------------------
    @retained
    public func geometry_snapshot(&self) : string {
        var out = string("[")
        var i = 0u32
        var first = true
        while(i < self.snapshot_value.nodes.size() as u32) {
            var n = snapshot_node_at(&self.snapshot_value, i)
            if(!first) { out.append_view(", ") }
            first = false
            out.append_view("{\"id\":")
            append_u32(&mut out, n.id.index())
            out.append_view(",\"key\":")
            append_u64(&mut out, n.key.id())
            if(n.test_id.size() > 0u) { out.append_view(",\"test_id\":\""); out.append_view(&n.test_id); out.append_view("\"") }
            out.append_view(",\"role\":\"")
            out.append_view(ui_internal::semantics_role_name(n.role))
            out.append_view("\",\"x\":"); out.append_float(n.bounds.x, 2)
            out.append_view(",\"y\":"); out.append_float(n.bounds.y, 2)
            out.append_view(",\"w\":"); out.append_float(n.bounds.w, 2)
            out.append_view(",\"h\":"); out.append_float(n.bounds.h, 2)
            out.append_view(",\"clipped\":"); out.append_view(bool_text(n.clipped))
            out.append_view(",\"in_scroll\":"); out.append_view(bool_text(n.in_scroll))
            out.append_view("}")
            i = i + 1u32
        }
        out.append_view("]")
        return out
    }
    @retained
    public func semantics_snapshot(&self) : string { return ui_internal::semantics_snapshot(&self.tree) }
    @retained
    public func audit(&self) : AuditReport { return ui_internal::semantics_audit(&self.tree, AuditOptions.make()) }

    // Rasterize the current display list into the pixel buffer. This is the
    // only mutation `screenshot`/`assert_golden` need; `assert_golden` must not
    // write the golden path just to materialize the buffer.
    @retained
    protected func rasterize(&mut self) {
        if(!self.state.buffer_ready) {
            var raster = unsafe(ui_internal::Rasterizer.new_with_atlas_cache(&raw mut self.state.buffer, &raw mut self.state.display.atlas, &raw mut self.state.display.list.mask_cache))
            var _stats = raster.render(&self.state.display.list)
            self.state.buffer_ready = true
        }
    }

    @retained
    @from(out_path)
    public func screenshot(&mut self, out_path : string_view) : Result<Screenshot, UiError> {
        self.rasterize()
        var p = path::PathBuf.from(out_path)
        var saved = ui_internal::raster_save_png(&self.state.buffer, &p.as_path())
        if(saved is Result.Err) {
            var Err(se) = saved else return Result.Err<Screenshot, UiError>(UiError.make(ErrorCode.Internal, "screenshot corrupt"))
            return Result.Err<Screenshot, UiError>(se)
        }
        var hash : u64 = 1469598103934665603u64
        var i : size_t = 0u
        while(i < self.state.buffer.pixels.size()) {
            hash = (hash ^ (unsafe(self.state.buffer.pixels.get_ptr(i)[0]) as u64)) * 1099511628211u64
            i = i + 1u
        }
        return Result.Ok<Screenshot, UiError>(Screenshot { path : out_path, width : self.state.buffer.width, height : self.state.buffer.height, hash : hash })
    }

    @retained
    public func assert_golden(&mut self, out_path : string_view, opts : GoldenOptions) : Result<GoldenResult, UiError> {
        self.rasterize()
        var p = path::PathBuf.from(out_path)
        var read = fs::read(&p.as_path())
        if(read is Result.Err) {
            return Result.Err<GoldenResult, UiError>(UiError.make(ErrorCode.Io, "golden read failed"))
        }
        var Ok(bytes) = read else return Result.Err<GoldenResult, UiError>(UiError.make(ErrorCode.Io, "golden read failed"))
        var decoded = image::Image.from_png(bytes.as_span())
        if(decoded is Result.Err) {
            return Result.Err<GoldenResult, UiError>(UiError.make(ErrorCode.Image, "golden decode failed"))
        }
        var Ok(want) = decoded else return Result.Err<GoldenResult, UiError>(UiError.make(ErrorCode.Image, "golden decode failed"))
        if((want.width() as u32) != self.state.buffer.width || (want.height() as u32) != self.state.buffer.height) {
            return Result.Err<GoldenResult, UiError>(UiError.make(ErrorCode.Image, "golden dimensions differ"))
        }
        var wp = want.pixels()
        var ap = &self.state.buffer.pixels
        var wpp = wp.data()
        var app_p = ap.data()
        var diff : u32 = 0u32
        var i : size_t = 0u
        var n = wp.size()
        if(n > ap.size()) { n = ap.size() }
        var width : size_t = self.state.buffer.width as size_t
        if(width == 0u) { width = 1u }
        while(i < n) {
            if(unsafe(wpp[i]) != unsafe(app_p[i])) {
                var pixel = i / 4u
                var px = (pixel % width) as u32
                var py = (pixel / width) as u32
                if(!golden_pixel_masked(opts.masks, px, py)) { diff = diff + 1u32 }
            }
            i = i + 1u
        }
        if(diff == 0u32 || diff <= opts.max_diff_pixels) {
            return Result.Ok<GoldenResult, UiError>(GoldenResult { passed : true, diff_path : "", new_path : "" })
        }
        var base = copy_view(out_path)
        var diff_path = base.copy(); diff_path.append_view(".diff.png")
        var new_path = base.copy(); new_path.append_view(".new.png")
        var shot2 = self.screenshot(new_path.to_view())
        if(shot2 is Result.Err) {
            var Err(se2) = shot2 else return Result.Err<GoldenResult, UiError>(UiError.make(ErrorCode.Internal, "screenshot corrupt"))
            return Result.Err<GoldenResult, UiError>(se2)
        }
        var dimg_r = image::Image.new_rgba(want.width(), want.height())
        if(dimg_r is Result.Ok) {
            var Ok(di) = dimg_r else return Result.Err<GoldenResult, UiError>(UiError.make(ErrorCode.Image, "diff alloc failed"))
            var dp = di.pixels_mut()
            var dpp = dp.data()
            var y : u32 = 0u32
            while((y as int) < want.height()) {
                var x : u32 = 0u32
                while((x as int) < want.width()) {
                    var o = ((y as size_t) * (want.width() as size_t) + (x as size_t)) * 4u
                    var same = unsafe(wpp[o]) == unsafe(app_p[o]) &&
                               unsafe(wpp[o + 1u]) == unsafe(app_p[o + 1u]) &&
                               unsafe(wpp[o + 2u]) == unsafe(app_p[o + 2u]) &&
                               unsafe(wpp[o + 3u]) == unsafe(app_p[o + 3u])
                    if(!same && golden_pixel_masked(opts.masks, x, y)) { same = true }
                    unsafe {
                    if(same) {
                        dpp[o] = 0u8; dpp[o + 1u] = 0u8; dpp[o + 2u] = 0u8; dpp[o + 3u] = 255u8
                    } else {
                        dpp[o] = 255u8; dpp[o + 1u] = 0u8; dpp[o + 2u] = 0u8; dpp[o + 3u] = 255u8
                    }
                    }
                    x = x + 1u32
                }
                y = y + 1u32
            }
            var enc = di.encode_png()
            if(enc is Result.Ok) {
                var Ok(eb) = enc else return Result.Err<GoldenResult, UiError>(UiError.make(ErrorCode.Image, "diff encode failed"))
                var dpath = path::PathBuf.from(diff_path.to_view())
                var _w = fs::write(&dpath.as_path(), eb.as_span())
            }
        }
        return Result.Err<GoldenResult, UiError>(UiError.make(ErrorCode.Image, "golden mismatch"))
    }

    @retained
    public func close(&mut self) {
        self.state.font_set.close()
        self.state.display.list.clear_paths()
        self.state.display.list.mask_cache.close()
    }
}

@retained
public func <A> make_harness(app : &mut A, options : Options) : Result<UiHarness<A>, UiError> where A : Application {
        return make_harness_ptr(unsafe(app as *mut A), options)
}

@retained
public func <A> make_harness_ptr(app_ptr : *mut A, options : Options) : Result<UiHarness<A>, UiError> where A : Application {
        var opts = options
        opts.headless = true
        var valid = headless_validate(&opts)
        if(valid is Result.Err) {
            var Err(e) = valid else return Result.Err<UiHarness<A>, UiError>(UiError.make(ErrorCode.Internal, "validate corrupt"))
            return Result.Err<UiHarness<A>, UiError>(e)
        }
        var scale = opts.scale
        if(scale == 0.0f) { scale = 1.0f }
        var logical_w = opts.width as float
        var logical_h = opts.height as float
        var physical_w = (logical_w * scale) as u32
        var physical_h = (logical_h * scale) as u32
        if(physical_w == 0u32 || physical_h == 0u32) {
            return Result.Err<UiHarness<A>, UiError>(UiError.make(ErrorCode.InvalidArgument, "empty surface"))
        }
        var viewport = Viewport { size : Size.new(logical_w, logical_h), safe_area : Insets.zero(), breakpoint : headless_breakpoint(logical_w) }
        var state_r = make_headless_state(&opts, viewport, scale, physical_w, physical_h)
        if(state_r is Result.Err) {
            var Err(e) = state_r else return Result.Err<UiHarness<A>, UiError>(UiError.make(ErrorCode.Internal, "state corrupt"))
            return Result.Err<UiHarness<A>, UiError>(e)
        }
        var Ok(hstate) = state_r else return Result.Err<UiHarness<A>, UiError>(UiError.make(ErrorCode.Internal, "state corrupt"))
        var ctx = ui_ctx_new(hstate.frame, hstate.viewport, hstate.theme,
                                 unsafe(ui_internal::text_context_from_set(&raw mut hstate.font_set)),
                                 hstate.stats, hstate.focus_key, hstate.frame.text_scale)
        var app_init = unsafe(&mut *app_ptr)
        var start = app_init.on_start(&hstate.frame, &mut ctx)
        if(start is Result.Err) {
            var Err(e) = start else return Result.Err<UiHarness<A>, UiError>(UiError.make(ErrorCode.Internal, "start corrupt"))
            hstate.font_set.close()
            return Result.Err<UiHarness<A>, UiError>(e)
        }
        var h = UiHarness<A> {
            app_value : app_ptr, options : opts, state_hook : opts.state_hook,
            state : hstate, ctx : ctx,
            tree : ui_internal::SemanticsTree.new(), viewport : viewport,
            scale : scale, physical_w : physical_w, physical_h : physical_h,
            now_ms : 0.0, real_clock : !opts.fixed_time,
            clock_origin : std::chrono::Instant.now(),
            has_frame : false, snapshot_value : snapshot_empty()
        }
        var first = h.frame()
        if(first is Result.Err) {
            var Err(fe) = first else return Result.Err<UiHarness<A>, UiError>(UiError.make(ErrorCode.Internal, "frame corrupt"))
            h.state.font_set.close()
            return Result.Err<UiHarness<A>, UiError>(fe)
        }
        return Result.Ok<UiHarness<A>, UiError>(h)
    }

@retained
protected func as_ui_error(e : TestError) : UiError {
    switch(e) {
        Timeout(frames, timeout_ms) => { return UiError.make(ErrorCode.Timeout, "test wait exceeded frame budget") }
        NotFound(selector) => { return UiError.make(ErrorCode.InvalidArgument, "test node not found") }
        Ambiguous(count, selector) => { return UiError.make(ErrorCode.InvalidArgument, "test node selector is ambiguous") }
        Stale(index, generation) => { return UiError.make(ErrorCode.StaleNode, "stale node id") }
        Forged(index, generation) => { return UiError.make(ErrorCode.StaleNode, "forged node id") }
        Assertion(code, message, tree) => { return UiError.make(ErrorCode.Internal, "semantic assertion failed") }
        InvalidArgument(message) => { return UiError.make(ErrorCode.InvalidArgument, "invalid test argument") }
        Io(message) => { return UiError.make(ErrorCode.Io, "test io failure") }
        UiFailure(err) => { return err }
    }
    return UiError.make(ErrorCode.Internal, "test error")
}
