// P3.5 Windows IME bridge: real Imm32 integration (dynamically loaded from
// imm32.dll so a missing API reports typed unavailable instead of failing the
// process load). Composition/preedit/commit state is applied through the same
// UiCtx edit/composition model as the GTK IMContext bridge.
using std::Option;
using std::Result;
using std::Unit;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_native {

// Win32 IME message ids and flags (imm.h / winuser.h).
public comptime const WIN32_WM_IME_STARTCOMPOSITION : UINT = 0x010D as UINT
public comptime const WIN32_WM_IME_ENDCOMPOSITION : UINT = 0x010E as UINT
public comptime const WIN32_WM_IME_COMPOSITION : UINT = 0x010F as UINT
public comptime const WIN32_WM_IME_CHAR : UINT = 0x0286 as UINT

comptime const WIN32_GCS_COMPSTR : u32 = 0x0008u32
comptime const WIN32_GCS_COMPATTR : u32 = 0x0010u32
comptime const WIN32_GCS_CURSORPOS : u32 = 0x0080u32
comptime const WIN32_GCS_RESULTSTR : u32 = 0x0800u32
comptime const WIN32_CFS_POINT : u32 = 0x0002u32
comptime const WIN32_CFS_CANDIDATEPOS : u32 = 0x0040u32
comptime const WIN32_NI_COMPOSITIONSTR : u32 = 0x0015u32
comptime const WIN32_CPS_CANCEL : u32 = 0x0004u32

@repr("C")
struct Win32ImePoint {
    var x : i32
    var y : i32
}

@repr("C")
struct Win32ImeRect {
    var left : i32
    var top : i32
    var right : i32
    var bottom : i32
}

@repr("C")
struct Win32CompositionForm {
    var dwStyle : u32
    var ptCurrentPos : Win32ImePoint
    var rcArea : Win32ImeRect
}

@repr("C")
struct Win32CandidateForm {
    var dwIndex : u32
    var dwStyle : u32
    var ptCurrentPos : Win32ImePoint
    var rcArea : Win32ImeRect
}

type ImmGetContextFn = (hwnd : window::HWND) => *mut void
type ImmReleaseContextFn = (hwnd : window::HWND, himc : *mut void) => int
type ImmSetCompositionWindowFn = (himc : *mut void, form : *mut Win32CompositionForm) => int
type ImmSetCandidateWindowFn = (himc : *mut void, form : *mut Win32CandidateForm) => int
type ImmNotifyIMEFn = (himc : *mut void, action : u32, index : u32, value : u32) => int
type ImmGetCompositionStringWFn = (himc : *mut void, index : u32, buf : *mut void, len : u32) => i32

@thread_local @never_destructed var g_imm_handle : HANDLE = null
@thread_local @never_destructed var g_imm_tried : bool = false
@thread_local @never_destructed var g_imm_available : bool = false
@thread_local @never_destructed var p_imm_get_context : ImmGetContextFn = null
@thread_local @never_destructed var p_imm_release_context : ImmReleaseContextFn = null
@thread_local @never_destructed var p_imm_set_composition_window : ImmSetCompositionWindowFn = null
@thread_local @never_destructed var p_imm_set_candidate_window : ImmSetCandidateWindowFn = null
@thread_local @never_destructed var p_imm_notify_ime : ImmNotifyIMEFn = null
@thread_local @never_destructed var p_imm_get_composition_string : ImmGetCompositionStringWFn = null

func win32_ime_ensure() : bool {
    unsafe {
        if(g_imm_tried) { return g_imm_available }
        g_imm_tried = true
        var h = LoadLibraryA("imm32.dll\0" as *char)
        if(h == null) { return false }
        g_imm_handle = h
        p_imm_get_context = GetProcAddress(h, "ImmGetContext\0" as *char) as ImmGetContextFn
        p_imm_release_context = GetProcAddress(h, "ImmReleaseContext\0" as *char) as ImmReleaseContextFn
        p_imm_set_composition_window = GetProcAddress(h, "ImmSetCompositionWindow\0" as *char) as ImmSetCompositionWindowFn
        p_imm_set_candidate_window = GetProcAddress(h, "ImmSetCandidateWindow\0" as *char) as ImmSetCandidateWindowFn
        p_imm_notify_ime = GetProcAddress(h, "ImmNotifyIME\0" as *char) as ImmNotifyIMEFn
        p_imm_get_composition_string = GetProcAddress(h, "ImmGetCompositionStringW\0" as *char) as ImmGetCompositionStringWFn
        if(p_imm_get_context == null || p_imm_release_context == null ||
           p_imm_set_composition_window == null || p_imm_set_candidate_window == null ||
           p_imm_notify_ime == null || p_imm_get_composition_string == null) {
            // Partial resolution failure: unload the module instead of leaking
            // its handle for the rest of the process.
            g_imm_handle = null
            g_imm_available = false
            var _free = FreeLibrary(h)
            return false
        }
        g_imm_available = true
        return true
    }
}

public func win32_ime_available() : bool {
    return win32_ime_ensure()
}

@retained
public struct Win32ImeBridge {
    var hwnd : window::HWND
    var available : bool
    var preedit_value : string
    var commit_value : string
    var has_commit_value : bool
    var active_value : bool
    var focused_value : bool
    var cursor : Rect
    var scale_value : float
    var cursor_value : u32
    var events : u32
    var preedit_generation_value : u32
    var preedit_events_value : u32
    var applied_preedit_events : u32
    var committed_count : u32
    var preedits_count : u32
    var filtered_count : u32
    var echo_utf16 : vector<u16>
    var echo_len : u32
    var echo_pos : u32
    var echo_pending : bool

    public func empty() : Win32ImeBridge {
        return Win32ImeBridge {
            hwnd : null, available : false, preedit_value : string(),
            commit_value : string(), has_commit_value : false, active_value : false,
            focused_value : false, cursor : Rect.zero(), scale_value : 1.0f, cursor_value : 0u32,
            events : 0u32, preedit_generation_value : 0u32, preedit_events_value : 0u32,
            applied_preedit_events : 0u32, committed_count : 0u32,
            preedits_count : 0u32, filtered_count : 0u32,
            echo_utf16 : vector<u16>(), echo_len : 0u32, echo_pos : 0u32,
            echo_pending : false
        }
    }

    public func new(hwnd : window::HWND, scale : float = 1.0f) : Win32ImeBridge {
        var b = Win32ImeBridge.empty()
        b.hwnd = hwnd
        b.available = win32_ime_ensure()
        if(scale > 0.0f && scale == scale) { b.scale_value = scale }
        return b
    }

    public func set_scale(&mut self, scale : float) {
        if(scale > 0.0f && scale == scale) {
            self.scale_value = scale
            self.apply_cursor()
        }
    }

    public func is_available(&self) : bool { return self.available }
    public func engine_name(&self) : string_view {
        if(!self.available) { return string_view("none") }
        return string_view("imm32")
    }
    public func preedit(&self) : string_view { return self.preedit_value.to_view() }
    public func preedit_cursor(&self) : u32 { return self.cursor_value }
    public func preedit_generation(&self) : u32 { return self.preedit_generation_value }
    public func preedit_events(&self) : u32 { return self.preedit_events_value }
    public func is_active(&self) : bool { return self.active_value }
    public func has_commit(&self) : bool { return self.has_commit_value }
    public func take_commit(&mut self) : string {
        var out = self.commit_value.copy()
        self.commit_value.clear()
        self.has_commit_value = false
        return out
    }
    public func cursor_rect(&self) : Rect { return self.cursor }
    public func event_count(&self) : u32 { return self.events }
    public func committed(&self) : u32 { return self.committed_count }
    public func preedits(&self) : u32 { return self.preedits_count }
    public func filtered(&self) : u32 { return self.filtered_count }

    public func focus_in(&mut self) {
        self.focused_value = true
        if(self.cursor.w > 0.0f || self.cursor.h > 0.0f) { self.set_cursor(self.cursor) }
    }

    public func focus_out(&mut self) {
        self.focused_value = false
    }

    func apply_cursor(&self) {
        unsafe {
            if(!self.available || self.hwnd == null) { return }
            if(p_imm_get_context == null || p_imm_release_context == null) { return }
            var himc = p_imm_get_context(self.hwnd)
            if(himc == null) { return }
            var r = self.cursor
            var sc = self.scale_value
            if(sc <= 0.0f || sc != sc) { sc = 1.0f }
            var x = (r.x * sc) as i32
            var y = (r.y * sc) as i32
            var form = Win32CompositionForm {
                dwStyle : WIN32_CFS_POINT,
                ptCurrentPos : Win32ImePoint { x : x, y : y },
                rcArea : Win32ImeRect { left : 0, top : 0, right : 0, bottom : 0 }
            }
            var _c = p_imm_set_composition_window(himc, &raw mut form)
            var cand = Win32CandidateForm {
                dwIndex : 0u32, dwStyle : WIN32_CFS_CANDIDATEPOS,
                ptCurrentPos : Win32ImePoint { x : x, y : y },
                rcArea : Win32ImeRect { left : 0, top : 0, right : 0, bottom : 0 }
            }
            var _k = p_imm_set_candidate_window(himc, &raw mut cand)
            var _r = p_imm_release_context(self.hwnd, himc)
        }
    }

    public func set_cursor(&mut self, r : Rect) {
        self.cursor = r
        self.apply_cursor()
    }

    public func on_start_composition(&mut self) {
        self.active_value = true
        self.events = self.events + 1u32
    }

    public func on_preedit(&mut self, text : string_view, caret : u32) {
        var had = self.preedit_value.size() > 0u
        self.preedit_value.clear()
        self.preedit_value.append_view(&text)
        self.cursor_value = caret
        self.active_value = self.preedit_value.size() > 0u
        if(self.preedit_value.size() > 0u || had) {
            self.preedit_events_value = self.preedit_events_value + 1u32
        }
        self.preedit_generation_value = self.preedit_generation_value + 1u32
        self.events = self.events + 1u32
    }

    public func on_cursor(&mut self, caret : u32) {
        if(self.cursor_value == caret) { return }
        self.cursor_value = caret
        if(self.preedit_value.size() > 0u) {
            self.preedit_events_value = self.preedit_events_value + 1u32
        }
        self.preedit_generation_value = self.preedit_generation_value + 1u32
        self.events = self.events + 1u32
    }

    public func on_preedit_end(&mut self) {
        var had = self.preedit_value.size() > 0u
        self.active_value = false
        self.preedit_value.clear()
        self.cursor_value = 0u32
        if(had) { self.preedit_events_value = self.preedit_events_value + 1u32 }
        self.preedit_generation_value = self.preedit_generation_value + 1u32
        self.events = self.events + 1u32
    }

    public func on_commit(&mut self, text : string_view) {
        self.commit_value.clear()
        self.commit_value.append_view(&text)
        self.has_commit_value = text.size() > 0u
        self.active_value = false
        self.preedit_value.clear()
        self.cursor_value = 0u32
        self.preedit_generation_value = self.preedit_generation_value + 1u32
        self.events = self.events + 1u32
        // Remember the committed UTF-16 code units so the Imm32 WM_IME_CHAR
        // echo of the same result is filtered once instead of doubled.
        self.echo_utf16.clear()
        self.echo_len = 0u32
        self.echo_pos = 0u32
        self.echo_pending = false
        unsafe {
            if(text.size() > 0u) {
                // Query the full UTF-16 length first; a fixed 64-unit buffer
                // would reject every longer commit and let its WM_IME_CHAR echo
                // insert the text a second time.
                var units = MultiByteToWideChar(65001u32, 0u32, text.data(), text.size() as int, null, 0)
                if(units > 0) {
                    self.echo_utf16.resize(units as size_t)
                    var n = MultiByteToWideChar(65001u32, 0u32, text.data(), text.size() as int,
                        self.echo_utf16.mutable_data() as *mut ushort, units)
                    if(n == units) {
                        self.echo_len = n as u32
                        self.echo_pos = 0u32
                        self.echo_pending = true
                    } else {
                        self.echo_utf16.clear()
                    }
                }
            }
        }
    }

    public func reset(&mut self) {
        self.preedit_value.clear()
        self.commit_value.clear()
        self.has_commit_value = false
        self.active_value = false
        self.cursor_value = 0u32
        self.echo_utf16.clear()
        self.echo_len = 0u32
        self.echo_pos = 0u32
        self.echo_pending = false
        // Reset the preedit-event accounting as well as the generation so a
        // cancelled composition cannot leave pending deltas behind.
        self.preedit_events_value = 0u32
        self.applied_preedit_events = 0u32
        if(self.preedit_generation_value < 0xFFFFFFFFu32) {
            self.preedit_generation_value = self.preedit_generation_value + 1u32
        }
        self.events = self.events + 1u32
        unsafe {
            if(self.available && self.hwnd != null && p_imm_get_context != null && p_imm_release_context != null && p_imm_notify_ime != null) {
                var himc = p_imm_get_context(self.hwnd)
                if(himc != null) {
                    var _n = p_imm_notify_ime(himc, WIN32_NI_COMPOSITIONSTR, WIN32_CPS_CANCEL, 0u32)
                    var _r = p_imm_release_context(self.hwnd, himc)
                }
            }
        }
    }

    public func close(&mut self) {
        self.reset()
        self.available = false
        self.hwnd = null
    }

    // Imm32 delivers WM_IME_CHAR for each UTF-16 code unit of a committed
    // result string after WM_IME_COMPOSITION(GCS_RESULTSTR). When the host has
    // already applied that result to the edit model, skip the matching echo
    // characters so committed text is not inserted twice; a non-matching
    // WM_IME_CHAR (direct IME output) is still delivered normally.
    public func consume_ime_char(&mut self, ch : u32) : bool {
        if(!self.echo_pending || self.echo_pos >= self.echo_len) {
            self.echo_len = 0u32
            self.echo_pos = 0u32
            self.echo_pending = false
            return false
        }
        var expected = unsafe(self.echo_utf16.get_ptr(self.echo_pos as size_t)[0]) as u32
        if(expected == (ch & 0xFFFFu32)) {
            self.echo_pos = self.echo_pos + 1u32
            if(self.echo_pos >= self.echo_len) {
                self.echo_len = 0u32
                self.echo_pos = 0u32
                self.echo_pending = false
            }
            self.filtered_count = self.filtered_count + 1u32
            return true
        }
        self.echo_len = 0u32
        self.echo_pos = 0u32
        self.echo_pending = false
        return false
    }
}

@retained
func win32_ime_bridge_for(hp : *mut Win32Host, window_id : WindowId) : *mut Win32ImeBridge {
    unsafe {
        if(hp == null) { return null }
        if(window_id.equals_window(hp.primary)) { return &raw mut hp.ime }
        var ew = win32_extra_for(hp, window_id)
        if(ew == null) { return null }
        return &raw mut ew.ime
    }
}

func win32_utf16_n_to_utf8(wide : *ushort, n_chars : i32, out : *mut char, cap : size_t) : size_t {
    unsafe {
        if(wide == null || out == null || cap == 0u) { return 0u }
        if(n_chars <= 0) { out[0] = 0 as char; return 0u }
        var n = WideCharToMultiByte(65001u32, 0u32, wide as *u16, n_chars, out, cap as int, null, null)
        if(n <= 0) { out[0] = 0 as char; return 0u }
        if((n as size_t) >= cap) { out[cap - 1u] = 0 as char; return cap - 1u }
        out[n as size_t] = 0 as char
        return n as size_t
    }
}

@retained
public unsafe func win32_host_drain_ime_window(host : *mut Win32Host, window_id : WindowId) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        var bridge = win32_ime_bridge_for(hp, window_id)
        if(bridge == null || !bridge.is_available()) { return }
        var st = win32_host_window_state(hp, window_id)
        if(st == null) { return }
        win32_host_bind_ctx_window(hp, st, window_id)
        var changed = false
        if(bridge.has_commit()) {
            var text = bridge.take_commit()
            if(text.size() > 0u) {
                if(hp.ctx.ime_is_active()) {
                    var r = hp.ctx.ime_commit_text(text.to_view())
                    if(r is Result.Ok) { changed = true }
                } else {
                    win32_host_enqueue_text_window(hp, text.to_view(),
                        Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false }, window_id)
                    changed = true
                }
                bridge.committed_count = bridge.committed_count + 1u32
            }
        }
        var pe = bridge.preedit_events()
        if(pe != bridge.applied_preedit_events) {
            var delta = pe - bridge.applied_preedit_events
            bridge.applied_preedit_events = pe
            var pv = bridge.preedit()
            if(hp.ctx.ime_is_active()) {
                if(pv.size() > 0u) {
                    var r = hp.ctx.ime_preedit_text(pv, bridge.preedit_cursor())
                    if(r is Result.Ok) { changed = true }
                } else {
                    var _ = hp.ctx.ime_cancel_text()
                    changed = true
                }
                bridge.preedits_count = bridge.preedits_count + delta
            }
        }
        var cand = hp.ctx.ime_candidate_rect()
        if(cand is Option.Some) {
            var Some(cr) = cand else return
            bridge.set_cursor(cr)
        }
        if(changed) {
            if(hp.ctx.ime_is_active()) {
                var ne = headless_event_base(EventKind.TextInput, 0.0f, 0.0f,
                    Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false })
                ne.window = window_id
                hp.pending.push(ne)
            }
            st.dirty = true
            win32_invalidate_window(hp, window_id)
        }
        win32_host_store_ctx_window(hp, st, window_id)
    }
}

@retained
public unsafe func win32_host_ime_start(host : *mut Win32Host, window_id : WindowId) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        var bridge = win32_ime_bridge_for(hp, window_id)
        if(bridge == null) { return }
        bridge.on_start_composition()
        win32_host_drain_ime_window(hp, window_id)
    }
}

@retained
public unsafe func win32_host_ime_end(host : *mut Win32Host, window_id : WindowId) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        var bridge = win32_ime_bridge_for(hp, window_id)
        if(bridge == null) { return }
        bridge.on_preedit_end()
        win32_host_drain_ime_window(hp, window_id)
    }
}

@retained
public unsafe func win32_host_ime_compose(host : *mut Win32Host, window_id : WindowId, text : string_view, caret : u32) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        var bridge = win32_ime_bridge_for(hp, window_id)
        if(bridge == null) { return }
        bridge.on_preedit(text, caret)
        win32_host_drain_ime_window(hp, window_id)
    }
}

@retained
public unsafe func win32_host_ime_commit(host : *mut Win32Host, window_id : WindowId, text : string_view) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        var bridge = win32_ime_bridge_for(hp, window_id)
        if(bridge == null) { return }
        bridge.on_commit(text)
        win32_host_drain_ime_window(hp, window_id)
    }
}

@retained
public unsafe func win32_host_ime_cancel(host : *mut Win32Host, window_id : WindowId) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        var bridge = win32_ime_bridge_for(hp, window_id)
        if(bridge == null) { return }
        bridge.reset()
        var st = win32_host_window_state(hp, window_id)
        if(st != null) {
            win32_host_bind_ctx_window(hp, st, window_id)
            if(hp.ctx.ime_is_active()) { var _ = hp.ctx.ime_cancel_text() }
            if(hp.ctx.ime_is_active()) {
                var ne = headless_event_base(EventKind.TextInput, 0.0f, 0.0f,
                    Modifiers { shift : false, ctrl : false, alt : false, meta : false, caps : false })
                ne.window = window_id
                hp.pending.push(ne)
            }
            st.dirty = true
            win32_invalidate_window(hp, window_id)
            win32_host_store_ctx_window(hp, st, window_id)
        }
    }
}

// Read one composition string into buf. Queries the required byte count first:
// ImmGetCompositionStringW does not copy a partial string when the buffer is
// too small, so the old single-call path could parse stale stack bytes for an
// oversized composition. Returns the UTF-16 code unit count (>= 0) or -1 when
// the API fails or the string exceeds the caller's bounded buffer.
func win32_ime_read_comp(himc : *mut void, index : u32, buf : *mut ushort, max_chars : u32) : i32 {
    unsafe {
        if(himc == null || buf == null || max_chars < 2u32 || p_imm_get_composition_string == null) { return -1i32 }
        var max_bytes = (max_chars - 1u32) * 2u32
        var need = p_imm_get_composition_string(himc, index, null, 0u32)
        if(need < 0i32) { return -1i32 }
        if(need == 0i32) {
            buf[0] = 0u16
            return 0i32
        }
        if((need as u32) > max_bytes) { return -1i32 }
        var got = p_imm_get_composition_string(himc, index, buf, max_bytes)
        if(got < 0i32) { return -1i32 }
        var chars = got / 2i32
        if(chars > (max_chars - 1u32) as i32) { chars = (max_chars - 1u32) as i32 }
        buf[chars as size_t] = 0u16
        return chars
    }
}

@retained
public unsafe func win32_host_ime_composition(host : *mut Win32Host, window_id : WindowId, hwnd : window::HWND, flags : u32) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        var bridge = win32_ime_bridge_for(hp, window_id)
        if(bridge == null || !bridge.is_available()) { return }
        if(hwnd == null || p_imm_get_context == null || p_imm_release_context == null || p_imm_get_composition_string == null) { return }
        var himc = p_imm_get_context(hwnd)
        if(himc == null) { return }
        var buf : [1024]ushort
        var out : [4096]char
        var had_result = false
        if((flags & WIN32_GCS_RESULTSTR) != 0u32) {
            var chars = win32_ime_read_comp(himc, WIN32_GCS_RESULTSTR, &raw mut buf[0], 1024u32)
            if(chars > 0i32) {
                var _n = win32_utf16_n_to_utf8(&raw mut buf[0], chars, &raw mut out[0], 4096u)
                var view = unsafe(string_view.make_no_len(&raw mut out[0]))
                bridge.on_commit(view)
                had_result = true
            }
        }
        if((flags & WIN32_GCS_COMPSTR) != 0u32) {
            var chars = win32_ime_read_comp(himc, WIN32_GCS_COMPSTR, &raw mut buf[0], 1024u32)
            if(chars >= 0i32) {
                var _n = win32_utf16_n_to_utf8(&raw mut buf[0], chars, &raw mut out[0], 4096u)
                var view = unsafe(string_view.make_no_len(&raw mut out[0]))
                var caret = p_imm_get_composition_string(himc, WIN32_GCS_CURSORPOS, null, 0u32)
                if(caret < 0i32) { caret = 0i32 }
                if(view.size() > 0u || !had_result) {
                    bridge.on_preedit(view, caret as u32)
                }
            }
        } else if((flags & WIN32_GCS_CURSORPOS) != 0u32) {
            // GCS_CURSORPOS can arrive without a new composition string when
            // only the caret moved; keep the preedit cursor in sync.
            var caret = p_imm_get_composition_string(himc, WIN32_GCS_CURSORPOS, null, 0u32)
            if(caret >= 0i32) { bridge.on_cursor(caret as u32) }
        }
        // GCS_COMPATTR carries per-clause styling for the composition string.
        // The shared edit model has no styled-preedit attributes, so it is not
        // consumed here; text and caret still come from COMPSTR/CURSORPOS.
        var _attrs = (flags & WIN32_GCS_COMPATTR) != 0u32
        var _r = p_imm_release_context(hwnd, himc)
        win32_host_drain_ime_window(hp, window_id)
    }
}

@retained
public unsafe func win32_host_on_ime_char(host : *mut Win32Host, window_id : WindowId, ch : u32) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        var bridge = win32_ime_bridge_for(hp, window_id)
        if(bridge != null && bridge.consume_ime_char(ch)) { return }
        win32_host_on_char_window(hp, window_id, ch)
    }
}

@retained
public unsafe func win32_host_ime_sync_candidate(host : *mut Win32Host, window_id : WindowId) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        var bridge = win32_ime_bridge_for(hp, window_id)
        if(bridge == null) { return }
        var cand = hp.ctx.ime_candidate_rect()
        if(cand is Option.Some) {
            var Some(cr) = cand else return
            bridge.set_cursor(cr)
        }
    }
}

// Public IME observability/test hooks. Synthetic compose/commit feeds the same
// Win32ImeBridge state and UiCtx drain path used by real WM_IME_COMPOSITION.
@retained
public unsafe func win32_host_ime_set_candidate(host : *mut Win32Host, window_id : WindowId, r : Rect) {
    unsafe {
        var hp = host
        if(hp == null) { return }
        var st = win32_host_window_state(hp, window_id)
        if(st == null) { return }
        win32_host_bind_ctx_window(hp, st, window_id)
        hp.ctx.ime_set_candidate(r)
        var bridge = win32_ime_bridge_for(hp, window_id)
        if(bridge != null) { bridge.set_cursor(r) }
        win32_host_store_ctx_window(hp, st, window_id)
    }
}

public unsafe func win32_host_ime_is_available(host : *mut Win32Host, window_id : WindowId) : bool {
    unsafe {
        var bridge = win32_ime_bridge_for(host, window_id)
        if(bridge == null) { return false }
        return bridge.is_available()
    }
}
public unsafe func win32_host_ime_active(host : *mut Win32Host, window_id : WindowId) : bool {
    unsafe { var b = win32_ime_bridge_for(host, window_id); if(b == null) { return false }; return b.is_active() }
}
public unsafe func win32_host_ime_preedit(host : *mut Win32Host, window_id : WindowId) : string_view {
    unsafe { var b = win32_ime_bridge_for(host, window_id); if(b == null) { return string_view("") }; return b.preedit() }
}
public unsafe func win32_host_ime_cursor(host : *mut Win32Host, window_id : WindowId) : Rect {
    unsafe { var b = win32_ime_bridge_for(host, window_id); if(b == null) { return Rect.zero() }; return b.cursor_rect() }
}
public unsafe func win32_host_ime_committed(host : *mut Win32Host, window_id : WindowId) : u32 {
    unsafe { var b = win32_ime_bridge_for(host, window_id); if(b == null) { return 0u32 }; return b.committed() }
}
public unsafe func win32_host_ime_preedits(host : *mut Win32Host, window_id : WindowId) : u32 {
    unsafe { var b = win32_ime_bridge_for(host, window_id); if(b == null) { return 0u32 }; return b.preedits() }
}
public unsafe func win32_host_ime_engine(host : *mut Win32Host, window_id : WindowId) : string_view {
    unsafe { var b = win32_ime_bridge_for(host, window_id); if(b == null) { return string_view("none") }; return b.engine_name() }
}
public unsafe func win32_host_ime_filtered(host : *mut Win32Host, window_id : WindowId) : u32 {
    unsafe { var b = win32_ime_bridge_for(host, window_id); if(b == null) { return 0u32 }; return b.filtered() }
}

} // namespace ui_native
