// P5 debug server + live inspector integration for the Win32 host.
//
// Mirrors the GTK host contract: the socket thread only reads an immutable
// DebugSnapshot/queues commands; all live tree, input dispatch, state, clock,
// window, pixel grab and capture work runs on the UI thread in the Win32
// timer/paint path. No GTK/POSIX-only APIs are used here.
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_native {

@retained
func win32_debug_no_mods() : Modifiers {
    return Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false }
}

// ---------------------------------------------------------------------------
// Snapshot input/capture recording (real host event producers only)
// ---------------------------------------------------------------------------

@retained
func win32_debug_record_ui(hp : *mut Win32Host, ev : &UiEvent) {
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

// ---------------------------------------------------------------------------
// Lifecycle
// ---------------------------------------------------------------------------

@retained
public unsafe func win32_debug_start(host : *mut Win32Host, port : u16) {
    unsafe {
        var hp = host
        if(hp == null || port == 0u16) { return }
        var started = ui_debug::start(port, win32_host_info(hp), &mut hp.debug)
        switch(started) {
            Ok(value) => {
                var _r = win32_inspector_refresh(hp)
                hp.state.dirty = true
                win32_invalidate(hp)
            }
            Err(e) => {
                var _ = printf("ui_debug error: failed to start local debug server\n")
            }
        }
    }
}

@retained
func win32_debug_note_errors(hp : *mut Win32Host) {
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
public unsafe func win32_debug_stop(host : *mut Win32Host) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        if(hp.debug == null) { return }
        hp.debug.note_debug(string_view("debug.stopped"), string_view("debug server stopping"), hp.frames as u64)
        hp.debug.stop()
        delete hp.debug
        hp.debug = null
    }
}

@retained
func win32_debug_latch(hp : *mut Win32Host) {
    unsafe {
        if(hp == null || hp.debug == null) { return }
        var stats = hp.state.display.anim.stats()
        hp.debug.latch_host(hp.state.frame.frame, hp.frames, hp.state.frame.now_ms,
            hp.clock_paused, hp.clock_rate, hp.pending.size() as u32,
            hp.state.display.anim.active(), stats.entries, hp.state.dirty)
    }
}

// ---------------------------------------------------------------------------
// Snapshot publication, pixels and capture (UI thread only)
// ---------------------------------------------------------------------------

@retained
func win32_debug_publish(host : *mut Win32Host) {
    unsafe {
        var hp = host
        if(hp == null || hp.debug == null) { return }
        var info = win32_host_info(hp)
        var snap = ui_debug::snapshot_from_tree(&hp.tree, hp.state.viewport.size,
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
                var mapped = false
                var dw : u32 = hp.width
                var dh : u32 = hp.height
                if(is_primary) {
                    mapped = hp.hwnd != null
                } else {
                    var ew = win32_extra_for(hp, wid)
                    if(ew != null && ew.state_ready) {
                        mapped = ew.mapped && ew.hwnd != null
                        dw = ew.width
                        dh = ew.height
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
        // Publish each extra toplevel's own semantics/layout snapshot.
        var wsi : size_t = 0u
        while(wsi < snap.windows.size()) {
            var dwp = snap.windows.get_ptr(wsi)
            if(!dwp.primary) {
                var ew = win32_extra_for(hp, WindowId.make(dwp.index, dwp.generation))
                if(ew != null && ew.state_ready) {
                    var escale = ew.scale
                    if(escale <= 0.0f) { escale = 1.0f }
                    var es = ui_debug::snapshot_from_tree(&ew.tree, ew.state.viewport.size,
                        ew.state.frame.frame, ew.frames, escale, win32_host_info(hp), ew.state.stats, hp.options.title)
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
        win32_debug_service_capture(hp)
        win32_debug_service_grabs(hp)
        win32_debug_latch(hp)
    }
}

@retained
func win32_debug_service_grabs(hp : *mut Win32Host) {
    unsafe {
        if(hp == null || hp.debug == null) { return }
        var target = zeroed<WindowId>()
        var has = hp.debug.grab_target_window(&mut target)
        if(!has || target.equals_window(hp.primary)) {
            hp.debug.service_grab(&hp.state.buffer, hp.state.frame.frame)
            return
        }
        var ew = win32_extra_for(hp, target)
        if(ew == null || !ew.state_ready || !ew.state.buffer.valid()) {
            hp.debug.service_grab_error(ui_debug::ERR_NOT_FOUND, string_view("target window is not live"))
            return
        }
        hp.debug.service_grab_window(&ew.state.buffer, ew.state.frame.frame, ew.width, ew.height)
    }
}

@retained
func win32_debug_service_capture(hp : *mut Win32Host) {
    unsafe {
        if(hp == null || hp.debug == null) { return }
        var target = zeroed<WindowId>()
        var has = hp.debug.capture_target_window(&mut target)
        if(!has || target.equals_window(hp.primary)) {
            hp.debug.service_capture(&hp.state.buffer, hp.state.frame.frame)
            return
        }
        var ew = win32_extra_for(hp, target)
        if(ew == null || !ew.state_ready || !ew.state.buffer.valid()) {
            hp.debug.capture_target_lost()
            return
        }
        hp.debug.service_capture_window(&ew.state.buffer, ew.state.frame.frame, ew.width, ew.height)
    }
}

// ---------------------------------------------------------------------------
// P5.5 live inspector host integration
// ---------------------------------------------------------------------------

@retained
func win32_inspector_refresh(hp : *mut Win32Host) : bool {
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

@retained
func win32_inspector_raw_key(hp : *mut Win32Host, vk : int) : bool {
    unsafe {
        if(hp == null || hp.debug == null) { return false }
        var _r = win32_inspector_refresh(hp)
        if(vk == 0x7B) { // VK_F12
            var _on = hp.debug.toggle_inspector()
            var _r2 = win32_inspector_refresh(hp)
            hp.state.dirty = true
            hp.force_full_present = true
            win32_invalidate(hp)
            return true
        }
        if(vk == 0x1B) { // VK_ESCAPE
            if(hp.inspector.enabled) {
                var _closed = hp.debug.close_inspector()
                var _r3 = win32_inspector_refresh(hp)
                hp.state.dirty = true
                hp.force_full_present = true
                win32_invalidate(hp)
                return true
            }
        }
        return false
    }
}

@retained
func win32_inspector_pick_device(hp : *mut Win32Host, dx : float, dy : float) : bool {
    unsafe {
        if(hp == null || hp.debug == null) { return false }
        if(!hp.inspector.enabled || !hp.inspector.pick) { return false }
        if(hp.debug.inspector_point_in_panel(dx, dy, hp.width, hp.height, hp.scale)) { return true }
        var s = hp.scale
        if(s <= 0.0f) { s = 1.0f }
        var lx = dx / s
        var ly = dy / s
        var _picked = hp.debug.pick_inspector_at(&hp.tree, lx, ly)
        var _r = win32_inspector_refresh(hp)
        hp.state.dirty = true
        win32_invalidate(hp)
    }
    return true
}

// ---------------------------------------------------------------------------
// Debug input dispatch (UI thread; mirrors the GTK host path)
// ---------------------------------------------------------------------------

@retained
func win32_debug_window_is_live(hp : *mut Win32Host, id : WindowId) : bool {
    unsafe {
        if(hp == null) { return false }
        if(id.equals_window(hp.primary)) { return true }
        return win32_extra_for(hp, id) != null
    }
}

@retained
func win32_debug_target_tree(hp : *mut Win32Host, target : WindowId) : *mut ui_internal::SemanticsTree {
    unsafe {
        if(hp == null) { return null }
        if(target.equals_window(hp.primary)) { return &raw mut hp.tree }
        var ew = win32_extra_for(hp, target)
        if(ew == null) { return null }
        return &raw mut ew.tree
    }
}

@retained
func win32_debug_target_scale(hp : *mut Win32Host, target : WindowId) : float {
    unsafe {
        if(hp == null) { return 1.0f }
        if(target.equals_window(hp.primary)) {
            var s = hp.scale
            if(s <= 0.0f) { s = 1.0f }
            return s
        }
        var ew = win32_extra_for(hp, target)
        if(ew == null) { return 1.0f }
        var s = ew.scale
        if(s <= 0.0f) { s = 1.0f }
        return s
    }
}

@retained
func win32_debug_target_dims(hp : *mut Win32Host, target : WindowId, out_w : &mut u32, out_h : &mut u32) {
    unsafe {
        *out_w = 0u32
        *out_h = 0u32
        if(hp == null) { return }
        if(target.equals_window(hp.primary)) {
            *out_w = hp.width
            *out_h = hp.height
            return
        }
        var ew = win32_extra_for(hp, target)
        if(ew != null) { *out_w = ew.width; *out_h = ew.height }
    }
}

@retained
func win32_debug_sem_point(hp : *mut Win32Host, target : WindowId, cmd : &ui_debug::DebugInputCmd,
                          out_x : &mut float, out_y : &mut float) : bool {
    unsafe {
        var tp = win32_debug_target_tree(hp, target)
        if(tp == null) { return false }
        var tree = unsafe(&*tp)
        var count = ui_internal::semantics_count(tree)
        if(cmd.test_id.size() > 0u) {
            var tv = cmd.test_id.to_view()
            var i : u32 = 0u32
            while(i < count) {
                var n = ui_internal::semantics_node_at(tree, i)
                if(n.test_id.equals(&tv)) {
                    *out_x = n.bounds.x + n.bounds.w * 0.5f
                    *out_y = n.bounds.y + n.bounds.h * 0.5f
                    return true
                }
                i = i + 1u32
            }
        }
        if(cmd.node_generation != 0u32 && cmd.node_index < count) {
            var n = ui_internal::semantics_node_at(tree, cmd.node_index)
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
func win32_debug_scale_point(s : float, dw : u32, dh : u32, lx : float, ly : float,
                             out_x : &mut float, out_y : &mut float) {
    var sc = s
    if(sc <= 0.0f) { sc = 1.0f }
    var x = lx * sc
    var y = ly * sc
    var maxx = dw as float - 1.0f
    var maxy = dh as float - 1.0f
    if(maxx < 0.0f) { maxx = 0.0f }
    if(maxy < 0.0f) { maxy = 0.0f }
    if(x < 0.0f) { x = 0.0f }
    if(y < 0.0f) { y = 0.0f }
    if(x > maxx) { x = maxx }
    if(y > maxy) { y = maxy }
    *out_x = x
    *out_y = y
}

@retained
func win32_debug_logical_point(s : float, dw : u32, dh : u32, lx : float, ly : float,
                               out_x : &mut float, out_y : &mut float) {
    var sc = s
    if(sc <= 0.0f || sc != sc) { sc = 1.0f }
    var x = lx
    var y = ly
    var maxx = (dw as float - 1.0f) / sc
    var maxy = (dh as float - 1.0f) / sc
    if(maxx < 0.0f) { maxx = 0.0f }
    if(maxy < 0.0f) { maxy = 0.0f }
    if(x < 0.0f) { x = 0.0f }
    if(y < 0.0f) { y = 0.0f }
    if(x > maxx) { x = maxx }
    if(y > maxy) { y = maxy }
    *out_x = x
    *out_y = y
}

@retained
func win32_debug_after_dispatch(hp : *mut Win32Host, st : *mut HeadlessState, target : WindowId) {
    unsafe {
        if(hp == null || st == null) { return }
        win32_host_store_ctx_window(hp, st, target)
        st.theme = ui_ctx_theme(&hp.ctx)
        st.frame.text_scale = hp.ctx.text_scale()
        var reported = ui_ctx_reported(&mut hp.ctx)
        if(reported.is_some()) { st.last_error = reported }
        if(ui_ctx_quit(&hp.ctx)) { hp.quit_requested = true }
        // Debug input bypasses win32_host_dispatch_pending; an app command can
        // still open/close a toplevel, so let the host sync native windows.
        hp.windows_dirty = true
        st.dirty = true
        win32_invalidate_window(hp, target)
    }
}

@retained
func win32_debug_send_pointer(hp : *mut Win32Host, kind : EventKind, x : float, y : float,
                              button : u8, press_count : u8, ts : double,
                              scroll_dx : float, scroll_dy : float, target : WindowId) : u32 {
    unsafe {
        var e = headless_event_base(kind, x, y, win32_debug_no_mods())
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
        win32_debug_record_ui(hp, &e)
        var st = win32_host_window_state(hp, target)
        if(st == null) { st = &raw mut hp.state }
        win32_host_bind_ctx_window(hp, st, target)
        var r = hp.dispatch_fn(hp.app, st, &raw mut hp.ctx, &raw mut e)
        win32_debug_after_dispatch(hp, st, target)
        if(r is Result.Err) { return ui_debug::IR_INVALID }
        return ui_debug::IR_APPLIED
    }
}

@retained
func win32_debug_send_text(hp : *mut Win32Host, text : string_view, mods : Modifiers,
                           target : WindowId) : u32 {
    unsafe {
        if(text.size() == 0u) { return ui_debug::IR_APPLIED }
        var e = headless_event_base(EventKind.TextInput, 0.0f, 0.0f, mods)
        e.window = target
        e.text_value = text
        e.payload = Payload.Text(TextPayload { text : text })
        win32_debug_record_ui(hp, &e)
        var st = win32_host_window_state(hp, target)
        if(st == null) { st = &raw mut hp.state }
        win32_host_bind_ctx_window(hp, st, target)
        var r = hp.dispatch_fn(hp.app, st, &raw mut hp.ctx, &raw mut e)
        win32_debug_after_dispatch(hp, st, target)
        if(r is Result.Err) { return ui_debug::IR_INVALID }
        return ui_debug::IR_APPLIED
    }
}

@retained
func win32_debug_focus_click(hp : *mut Win32Host, x : float, y : float, button : u8,
                             target : WindowId) : u32 {
    unsafe {
        var st = win32_host_window_state(hp, target)
        if(st == null) { st = &raw mut hp.state }
        var ts = st.last_click_ms + 500.0
        if(ts < st.frame.now_ms) { ts = st.frame.now_ms }
        var r = win32_debug_send_pointer(hp, EventKind.Press, x, y, button, 1u8, ts, 0.0f, 0.0f, target)
        if(r != ui_debug::IR_APPLIED) { return r }
        return win32_debug_send_pointer(hp, EventKind.Release, x, y, button, 1u8, ts, 0.0f, 0.0f, target)
    }
}

@retained
func win32_debug_apply_ime(hp : *mut Win32Host, cmd : &ui_debug::DebugInputCmd,
                           target : WindowId) : u32 {
    unsafe {
        var st = win32_host_window_state(hp, target)
        if(st == null) { return ui_debug::IR_NOT_FOUND }
        if(!target.equals_window(hp.primary)) {
            var ew = win32_extra_for(hp, target)
            if(ew == null) { return ui_debug::IR_NOT_FOUND }
            if(!ew.state_ready) { return ui_debug::IR_UNSUPPORTED }
        }
        var bridge = win32_ime_bridge_for(hp, target)
        if(bridge == null) { return ui_debug::IR_UNSUPPORTED }
        win32_host_bind_ctx_window(hp, st, target)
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
            if(!bridge.is_available()) { return ui_debug::IR_UNSUPPORTED }
            bridge.focus_in()
            changed = true
        } else if(cmd.kind == ui_debug::IC_IME_BLUR) {
            if(!bridge.is_available()) { return ui_debug::IR_UNSUPPORTED }
            bridge.focus_out()
            changed = true
        } else {
            return ui_debug::IR_INVALID
        }
        win32_host_store_ctx_window(hp, st, target)
        if(changed) {
            // IME edits happen outside the normal event path; notify the app
            // once with a neutral Frame event for this window.
            var ne = headless_event_base(EventKind.Frame, 0.0f, 0.0f, win32_debug_no_mods())
            ne.window = target
            hp.pending.push(ne)
            st.dirty = true
            win32_invalidate_window(hp, target)
        }
        return ui_debug::IR_APPLIED
    }
}

@retained
func win32_debug_apply_input(hp : *mut Win32Host, cmd : &ui_debug::DebugInputCmd) : u32 {
    unsafe {
        var target = hp.primary
        if(cmd.window_set) {
            if(!win32_debug_window_is_live(hp, cmd.window)) { return ui_debug::IR_NOT_FOUND }
            target = cmd.window
        }
        if(cmd.kind == ui_debug::IC_IME_PREEDIT || cmd.kind == ui_debug::IC_IME_COMMIT ||
           cmd.kind == ui_debug::IC_IME_CANCEL || cmd.kind == ui_debug::IC_IME_FOCUS ||
           cmd.kind == ui_debug::IC_IME_BLUR) {
            var ime_status = win32_debug_apply_ime(hp, cmd, target)
            if(!target.equals_window(hp.primary)) {
                win32_host_bind_ctx_window(hp, &raw mut hp.state, hp.primary)
            }
            return ime_status
        }
        var has_target = cmd.has_coords || cmd.node_index != 0u32 || cmd.test_id.size() > 0u
        var lx : float = 0.0f
        var ly : float = 0.0f
        var has_point = false
        if(cmd.kind == ui_debug::IC_TEXT || cmd.kind == ui_debug::IC_KEY) {
            if(has_target) { has_point = win32_debug_sem_point(hp, target, cmd, &mut lx, &mut ly) }
        } else {
            has_point = win32_debug_sem_point(hp, target, cmd, &mut lx, &mut ly)
            if(!has_point) { return ui_debug::IR_NOT_FOUND }
        }
        if(has_target && !has_point) { return ui_debug::IR_NOT_FOUND }
        var tscale = win32_debug_target_scale(hp, target)
        var tdw : u32 = 0u32
        var tdh : u32 = 0u32
        win32_debug_target_dims(hp, target, &mut tdw, &mut tdh)
        var dx : float = 0.0f
        var dy : float = 0.0f
        if(has_point) {
            win32_debug_scale_point(tscale, tdw, tdh, lx, ly, &mut dx, &mut dy)
        }
        var x : float = 0.0f
        var y : float = 0.0f
        if(has_point) {
            win32_debug_logical_point(tscale, tdw, tdh, lx, ly, &mut x, &mut y)
        }
        // P5.5 inspector pick mode consumes the primary pointer pick.
        if(target.equals_window(hp.primary) &&
           (cmd.kind == ui_debug::IC_CLICK || cmd.kind == ui_debug::IC_PRESS || cmd.kind == ui_debug::IC_DOUBLE_CLICK)) {
            if(win32_inspector_pick_device(hp, dx, dy)) { return ui_debug::IR_APPLIED }
        }
        if(target.equals_window(hp.primary) && cmd.kind == ui_debug::IC_RELEASE &&
           hp.inspector.enabled && hp.inspector.pick) {
            return ui_debug::IR_APPLIED
        }
        if(cmd.kind == ui_debug::IC_CLICK) {
            var r = win32_debug_focus_click(hp, x, y, cmd.button, target)
            if(r != ui_debug::IR_APPLIED) { return r }
        } else if(cmd.kind == ui_debug::IC_DOUBLE_CLICK) {
            var st = win32_host_window_state(hp, target)
            if(st == null) { st = &raw mut hp.state }
            var ts = st.last_click_ms + 500.0
            if(ts < st.frame.now_ms) { ts = st.frame.now_ms }
            var r = win32_debug_send_pointer(hp, EventKind.Press, x, y, cmd.button, 1u8, ts, 0.0f, 0.0f, target)
            if(r != ui_debug::IR_APPLIED) { return r }
            r = win32_debug_send_pointer(hp, EventKind.Release, x, y, cmd.button, 1u8, ts, 0.0f, 0.0f, target)
            if(r != ui_debug::IR_APPLIED) { return r }
            r = win32_debug_send_pointer(hp, EventKind.Press, x, y, cmd.button, 2u8, ts + 120.0, 0.0f, 0.0f, target)
            if(r != ui_debug::IR_APPLIED) { return r }
            r = win32_debug_send_pointer(hp, EventKind.Release, x, y, cmd.button, 2u8, ts + 120.0, 0.0f, 0.0f, target)
            if(r != ui_debug::IR_APPLIED) { return r }
        } else if(cmd.kind == ui_debug::IC_MOVE) {
            var now_ms = hp.state.frame.now_ms
            var st = win32_host_window_state(hp, target)
            if(st != null) { now_ms = st.frame.now_ms }
            var r = win32_debug_send_pointer(hp, EventKind.PointerMove, x, y, cmd.button, 1u8,
                now_ms, 0.0f, 0.0f, target)
            if(r != ui_debug::IR_APPLIED) { return r }
        } else if(cmd.kind == ui_debug::IC_PRESS) {
            var st = win32_host_window_state(hp, target)
            if(st == null) { st = &raw mut hp.state }
            var ts = st.last_click_ms + 500.0
            if(ts < st.frame.now_ms) { ts = st.frame.now_ms }
            var r = win32_debug_send_pointer(hp, EventKind.Press, x, y, cmd.button, 1u8, ts, 0.0f, 0.0f, target)
            if(r != ui_debug::IR_APPLIED) { return r }
        } else if(cmd.kind == ui_debug::IC_RELEASE) {
            var st = win32_host_window_state(hp, target)
            if(st == null) { st = &raw mut hp.state }
            var ts = st.last_click_ms + 500.0
            if(ts < st.frame.now_ms) { ts = st.frame.now_ms }
            var r = win32_debug_send_pointer(hp, EventKind.Release, x, y, cmd.button, 1u8, ts, 0.0f, 0.0f, target)
            if(r != ui_debug::IR_APPLIED) { return r }
        } else if(cmd.kind == ui_debug::IC_DRAG) {
            var ex : float = 0.0f
            var ey : float = 0.0f
            win32_debug_logical_point(tscale, tdw, tdh, cmd.ex, cmd.ey, &mut ex, &mut ey)
            var st = win32_host_window_state(hp, target)
            if(st == null) { st = &raw mut hp.state }
            var ts = st.last_click_ms + 500.0
            if(ts < st.frame.now_ms) { ts = st.frame.now_ms }
            var r = win32_debug_send_pointer(hp, EventKind.Press, x, y, cmd.button, 1u8, ts, 0.0f, 0.0f, target)
            if(r != ui_debug::IR_APPLIED) { return r }
            var i : u32 = 1u32
            while(i <= 4u32) {
                var t = (i as float) / 4.0f
                var mx = x + (ex - x) * t
                var my = y + (ey - y) * t
                r = win32_debug_send_pointer(hp, EventKind.PointerMove, mx, my, cmd.button, 1u8, ts, 0.0f, 0.0f, target)
                if(r != ui_debug::IR_APPLIED) { return r }
                i = i + 1u32
            }
            r = win32_debug_send_pointer(hp, EventKind.Release, ex, ey, cmd.button, 1u8, ts, 0.0f, 0.0f, target)
            if(r != ui_debug::IR_APPLIED) { return r }
        } else if(cmd.kind == ui_debug::IC_SCROLL) {
            var now_ms = hp.state.frame.now_ms
            var st = win32_host_window_state(hp, target)
            if(st != null) { now_ms = st.frame.now_ms }
            var r = win32_debug_send_pointer(hp, EventKind.Scroll, x, y, cmd.button, 1u8,
                now_ms, cmd.scroll_dx, cmd.scroll_dy, target)
            if(r != ui_debug::IR_APPLIED) { return r }
        } else if(cmd.kind == ui_debug::IC_KEY) {
            // P5.5 F12/Escape use the same inspector transitions as raw keys.
            if(cmd.action != ui_debug::IK_UP && cmd.key_code == KeyCode.F12 as i32) {
                var _on = hp.debug.toggle_inspector()
                var _r = win32_inspector_refresh(hp)
                hp.state.dirty = true
                hp.force_full_present = true
                win32_invalidate(hp)
                return ui_debug::IR_APPLIED
            }
            if(cmd.action != ui_debug::IK_UP && cmd.key_code == KeyCode.Escape as i32 && hp.inspector.enabled) {
                var _closed = hp.debug.close_inspector()
                var _r = win32_inspector_refresh(hp)
                hp.state.dirty = true
                hp.force_full_present = true
                win32_invalidate(hp)
                return ui_debug::IR_APPLIED
            }
            if(has_target) {
                var r0 = win32_debug_focus_click(hp, x, y, cmd.button, target)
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
                win32_debug_record_ui(hp, &e)
                var st = win32_host_window_state(hp, target)
                if(st == null) { st = &raw mut hp.state }
                win32_host_bind_ctx_window(hp, st, target)
                var r = hp.dispatch_fn(hp.app, st, &raw mut hp.ctx, &raw mut e)
                win32_debug_after_dispatch(hp, st, target)
                if(r is Result.Err) { return ui_debug::IR_INVALID }
                if(cmd.text.size() > 0u) {
                    var tr = win32_debug_send_text(hp, cmd.text.to_view(), mods, target)
                    if(tr != ui_debug::IR_APPLIED) { return tr }
                }
            }
            if(cmd.action != ui_debug::IK_DOWN) {
                var u = headless_event_base(EventKind.KeyUp, 0.0f, 0.0f, mods)
                u.window = target
                u.key_code = cmd.key_code as KeyCode
                u.key_repeat = false
                u.payload = Payload.Key(KeyPayload { code : cmd.key_code as KeyCode, repeat : false, text : Option.None<string_view>() })
                win32_debug_record_ui(hp, &u)
                var st2 = win32_host_window_state(hp, target)
                if(st2 == null) { st2 = &raw mut hp.state }
                win32_host_bind_ctx_window(hp, st2, target)
                var r2 = hp.dispatch_fn(hp.app, st2, &raw mut hp.ctx, &raw mut u)
                win32_debug_after_dispatch(hp, st2, target)
                if(r2 is Result.Err) { return ui_debug::IR_INVALID }
            }
        } else if(cmd.kind == ui_debug::IC_TEXT) {
            if(has_target) {
                var r0 = win32_debug_focus_click(hp, x, y, cmd.button, target)
                if(r0 != ui_debug::IR_APPLIED) { return r0 }
            }
            if(cmd.text.size() > 0u) {
                var r = win32_debug_send_text(hp, cmd.text.to_view(), win32_debug_no_mods(), target)
                if(r != ui_debug::IR_APPLIED) { return r }
            }
        } else {
            return ui_debug::IR_INVALID
        }
        // Leave the shared UiCtx bound to the primary window between input
        // commands (the per-window edit slot is saved by bind_edit).
        if(!target.equals_window(hp.primary)) {
            win32_host_bind_ctx_window(hp, &raw mut hp.state, hp.primary)
        }
        hp.state.theme = ui_ctx_theme(&hp.ctx)
        hp.state.frame.text_scale = hp.ctx.text_scale()
        var reported = ui_ctx_reported(&mut hp.ctx)
        if(reported.is_some()) { hp.state.last_error = reported }
        if(ui_ctx_quit(&hp.ctx)) { hp.quit_requested = true }
        hp.state.dirty = true
        win32_invalidate(hp)
        var ei : size_t = 0u
        while(ei < hp.extras.size()) {
            var ew = hp.extras.get_ptr(ei)[0]
            if(ew != null && ew.state_ready && ew.state.dirty && ew.hwnd != null) {
                var _ir = InvalidateRect(ew.hwnd, null, 0)
            }
            ei = ei + 1u
        }
        return ui_debug::IR_APPLIED
    }
}

@retained
func win32_debug_apply_clock(hp : *mut Win32Host, cmd : &ui_debug::DebugClockCmd) {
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
        win32_invalidate(hp)
    }
}

@retained
func win32_debug_apply_ui_cmd(hp : *mut Win32Host, cmd : &ui_debug::DebugUiCmd) {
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
            hp.state.theme = ui_ctx_theme(&hp.ctx)
            hp.force_full_present = true
        } else if(cmd.kind == ui_debug::UC_DENSITY) {
            var d = Density.Comfortable
            if(cmd.text.to_view().equals(&string_view("compact"))) { d = Density.Compact }
            hp.ctx.set_density(d)
            hp.state.theme = ui_ctx_theme(&hp.ctx)
            hp.force_full_present = true
        } else if(cmd.kind == ui_debug::UC_SCALE) {
            var s = cmd.value as float
            hp.ctx.set_text_scale(s)
            hp.options.font_size_scale = s
            hp.state.options.font_size_scale = s
            hp.state.frame.text_scale = s
            hp.state.theme = ui_ctx_theme(&hp.ctx)
            hp.force_full_present = true
        }
        hp.state.dirty = true
        hp.debug.ui_cmd_done(cmd.seq)
        win32_invalidate(hp)
    }
}

@retained
func win32_debug_service_state(hp : *mut Win32Host) {
    unsafe {
        if(hp == null || hp.debug == null) { return }
        var ss = hp.debug.take_state_snapshot()
        switch(ss) {
            Some(seq) => {
                var app_impl = hp.options.state_hook.is_available()
                var app_json = string()
                if(app_impl) { app_json = hp.options.state_hook.snapshot() }
                var st = ui_state_capture(&hp.ctx, &hp.tree, hp.state.frame.frame,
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
                win32_invalidate(hp)
                hp.debug.state_restore_finish(seq, ui_debug::STATE_ST_OK,
                    string_view(""), string_view(""))
            }
            None() => { }
        }
    }
}

@retained
func win32_debug_service_window_cmd(hp : *mut Win32Host) {
    unsafe {
        if(hp == null || hp.debug == null) { return }
        var cmd = hp.debug.take_window_cmd()
        switch(cmd) {
            Some(c) => {
                var id = WindowId.make(c.index, c.generation)
                if(c.kind == ui_debug::WIN_CMD_FOCUS) {
                    if(win32_host_focus_window(hp, id)) {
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
                        var ew = win32_extra_for(hp, id)
                        if(ew != null && !ew.closing && win32_host_request_extra_close(hp, ew)) {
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
func win32_debug_activate_action(hp : *mut Win32Host, index : u32) {
    unsafe {
        if(hp == null || hp.debug == null) { return }
        var count = ui_internal::semantics_count(&hp.tree)
        var found : i32 = -1i32
        var i : u32 = 0u32
        while(i < count) {
            var n = ui_internal::semantics_node_at(&hp.tree, i)
            if(n.id.index() == index) { found = i as i32; break }
            i = i + 1u32
        }
        hp.state.dirty = true
        if(found >= 0) {
            var n = ui_internal::semantics_node_at(&hp.tree, found as u32)
            hp.debug.record_event(ui_debug::IN_ACTION, 0.0f, 0.0f, 0u8, 0,
                string_view(""), 0u32, hp.primary.index(),
                n.test_id, n.id.index(), n.id.generation(),
                hp.state.frame.frame)
            var cx = n.bounds.x + n.bounds.w * 0.5f
            var cy = n.bounds.y + n.bounds.h * 0.5f
            var mods = win32_debug_no_mods()
            var down = headless_event_base(EventKind.Press, cx, cy, mods)
            down.window = hp.primary
            down.pointer_button = 1u8
            down.payload = Payload.Pointer(PointerPayload {
                button : 1u8, press_count : 1u8, pointer_kind : 1u8,
                pressure : 1.0f, tilt_x : 0.0f, tilt_y : 0.0f
            })
            win32_host_bind_ctx_window(hp, &raw mut hp.state, hp.primary)
            var _dr = hp.dispatch_fn(hp.app, &raw mut hp.state, &raw mut hp.ctx, &raw mut down)
            win32_host_store_ctx_window(hp, &raw mut hp.state, hp.primary)
            var up = headless_event_base(EventKind.Release, cx, cy, mods)
            up.window = hp.primary
            up.pointer_button = 1u8
            up.payload = Payload.Pointer(PointerPayload {
                button : 1u8, press_count : 1u8, pointer_kind : 1u8,
                pressure : 1.0f, tilt_x : 0.0f, tilt_y : 0.0f
            })
            var _ur = hp.dispatch_fn(hp.app, &raw mut hp.state, &raw mut hp.ctx, &raw mut up)
            win32_host_store_ctx_window(hp, &raw mut hp.state, hp.primary)
            var reported = ui_ctx_reported(&mut hp.ctx)
            if(reported.is_some()) { hp.state.last_error = reported }
            if(ui_ctx_quit(&hp.ctx)) { hp.quit_requested = true }
            hp.debug.action_done()
        }
        // Invoking a semantics action through the debug RPC can dispatch an
        // app command that opens/closes a window; sync native toplevels.
        hp.windows_dirty = true
        win32_invalidate(hp)
    }
}

@retained
func win32_debug_tick(host : *mut Win32Host) {
    unsafe {
        var hp = host
        if(hp == null || hp.debug == null) { return }
        // Every debug service below assumes the shared UiCtx is bound to the
        // primary window (extra-window paint restores primary too, but keep
        // the timer path self-contained).
        win32_host_bind_ctx_window(hp, &raw mut hp.state, hp.primary)
        win32_debug_service_state(hp)
        if(win32_inspector_refresh(hp)) { win32_invalidate(hp) }
        if(hp.debug.highlight_needs_render()) {
            hp.state.dirty = true
            hp.force_full_present = true
            win32_invalidate(hp)
        }
        var quit = hp.debug.quit_requested()
        if(quit) {
            hp.quit_requested = true
            window::raw::window_quit()
            return
        }
        var act = hp.debug.take_action()
        switch(act) {
            Some(index) => {
                win32_debug_activate_action(hp, index)
                win32_invalidate(hp)
            }
            None() => { }
        }
        var cbudget : u32 = 32u32
        while(cbudget > 0u32) {
            var cc = hp.debug.take_clock()
            var clock_handled = false
            switch(cc) {
                Some(c) => { win32_debug_apply_clock(hp, &c); clock_handled = true }
                None() => { }
            }
            if(!clock_handled) { break }
            cbudget = cbudget - 1u32
        }
        var ubudget : u32 = 8u32
        while(ubudget > 0u32) {
            var uc = hp.debug.take_ui_cmd()
            var ui_handled = false
            switch(uc) {
                Some(c) => { win32_debug_apply_ui_cmd(hp, &c); ui_handled = true }
                None() => { }
            }
            if(!ui_handled) { break }
            ubudget = ubudget - 1u32
        }
        var fs = hp.debug.take_frame_step()
        switch(fs) {
            Some(seq) => {
                hp.state.dirty = true
                hp.force_full_present = true
                win32_invalidate(hp)
            }
            None() => { }
        }
        var budget : u32 = 32u32
        while(budget > 0u32) {
            var io = hp.debug.take_input()
            var input_handled = false
            switch(io) {
                Some(cmd) => {
                    var status = win32_debug_apply_input(hp, &cmd)
                    hp.debug.input_done(cmd.seq, status, hp.state.frame.frame, cmd.node_index, cmd.node_generation)
                    input_handled = true
                }
                None() => { }
            }
            if(!input_handled) { break }
            budget = budget - 1u32
        }
        win32_debug_service_window_cmd(hp)
        win32_debug_latch(hp)
        win32_debug_service_grabs(hp)
    }
}

} // namespace ui_native
