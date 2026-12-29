// P5.7 host-owned UI state capture/restore.
//
// This is the shared model used by the headless harness and the native debug
// host. It deliberately contains no JSON: the debug protocol owns the versioned
// wire schema and validation, while this module owns the real state values.
//
// Durable host-owned state:
//   focus key, theme mode, density, text scale, reduced motion, viewport,
//   window registry (id/title/size/focused), scroll offsets, the active edit
//   buffer (non-secure only), and selected/expanded flags for verification.
//
// App state is an explicit opt-in typed hook on `Application`
// (`state_snapshot`/`state_restore`). Its JSON is opaque and never invented by
// the host. When an app does not override the hook, `app_implemented` is false
// and the snapshot contains host-owned state only.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;
using std::Unit;

public const UI_STATE_VERSION : u32 = 1u32
public const UI_STATE_MAX_SCROLLS : u32 = 4096u32
public const UI_STATE_MAX_TEXTS : u32 = 64u32
public const UI_STATE_MAX_WINDOWS : u32 = 16u32
public const UI_STATE_MAX_SELECTIONS : u32 = 4096u32
public const UI_STATE_MAX_APP_BYTES : size_t = 262144u
public const UI_STATE_MAX_TEXT_BYTES : size_t = 65536u
public const UI_STATE_MAX_TITLE_BYTES : size_t = 1024u

@direct_init
public struct UiStateScroll {
    var key : Key
    var test_id : string
    var x : float
    var y : float
}

@direct_init
public struct UiStateText {
    var key : Key
    var test_id : string
    var text : string
    var anchor : u32
    var caret : u32
    var secure : bool
    var read_only : bool
    var max_len : u32
}

@direct_init
public struct UiStateWindow {
    var id : WindowId
    var title : string
    var size : Size
    var focused : bool
}

@direct_init
public struct UiStateSelection {
    var key : Key
    var test_id : string
    var selected : bool
    var expanded : bool
}

@direct_init
public struct UiState {
    var version : u32
    var frame : u64
    var focus : Option<Key>
    var focus_test_id : string
    var theme : ThemeMode
    var density : Density
    var text_scale : float
    var reduced_motion : bool
    var viewport : Size
    var windows : vector<UiStateWindow>
    var scrolls : vector<UiStateScroll>
    var texts : vector<UiStateText>
    var selections : vector<UiStateSelection>
    var app_json : string
    var app_implemented : bool
}

func ui_state_copy(v : string_view) : string {
    var s = string()
    s.append_view(&v)
    return s
}

func ui_state_find_node(tree : &ui_internal::SemanticsTree, k : Key) : i32 {
    var i : size_t = 0u
    while(i < tree.nodes.size()) {
        var n = ui_internal::semantics_node_at(tree, i as u32)
        if(n.key.equals_key(k)) { return i as i32 }
        i = i + 1u
    }
    return -1i32
}

func ui_state_test_id(tree : &ui_internal::SemanticsTree, k : Key) : string {
    var idx = ui_state_find_node(tree, k)
    if(idx < 0) { return string() }
    var n = ui_internal::semantics_node_at(tree, idx as u32)
    return ui_state_copy(n.test_id)
}

@retained
public func ui_state_capture(ctx : &UiCtx, tree : &ui_internal::SemanticsTree, frame : u64,
                             app_json : string_view, app_implemented : bool) : UiState {
    var st = UiState {
        version : UI_STATE_VERSION,
        frame : frame,
        focus : ctx.focused_key(),
        focus_test_id : string(),
        theme : ctx.theme_mode(),
        density : ctx.density(),
        text_scale : ctx.text_scale(),
        reduced_motion : ctx.frame_info().reduced_motion,
        viewport : ctx.viewport().size,
        windows : vector<UiStateWindow>(),
        scrolls : vector<UiStateScroll>(),
        texts : vector<UiStateText>(),
        selections : vector<UiStateSelection>(),
        app_json : string(),
        app_implemented : app_implemented
    }
    if(app_implemented) {
        if(app_json.size() > 0u && app_json.size() <= UI_STATE_MAX_APP_BYTES) {
            st.app_json.append_view(&app_json)
        }
    } else {
        st.app_implemented = false
    }
    if(app_implemented) {
        switch(st.focus) {
            Some(k) => { st.focus_test_id = ui_state_test_id(tree, k) }
            None() => { }
        }
    }

    // Window registry: every non-closed window, including the primary one.
    var wi : u32 = 0u32
    var wcount = ctx.window_entry_count()
    while(wi < wcount && st.windows.size() < UI_STATE_MAX_WINDOWS as size_t) {
        if(!ctx.window_entry_closed(wi)) {
            st.windows.push(UiStateWindow {
                id : ctx.window_entry_id(wi),
                title : ui_state_copy(ctx.window_entry_title(wi)),
                size : ctx.window_entry_size(wi),
                focused : ctx.window_entry_focused(wi)
            })
        }
        wi = wi + 1u32
    }

    // Scroll containers and selection/expanded state come from the real
    // layout-derived semantics tree.
    var i : size_t = 0u
    while(i < tree.nodes.size()) {
        var n = ui_internal::semantics_node_at(tree, i as u32)
        if(n.scrollable) {
            if(st.scrolls.size() < UI_STATE_MAX_SCROLLS as size_t) {
                st.scrolls.push(UiStateScroll {
                    key : n.key,
                    test_id : ui_state_copy(n.test_id),
                    x : n.scroll_offset.x,
                    y : n.scroll_offset.y
                })
            }
        }
        if((n.semantics.states.selected || n.semantics.states.expanded) &&
           st.selections.size() < UI_STATE_MAX_SELECTIONS as size_t) {
            st.selections.push(UiStateSelection {
                key : n.key,
                test_id : ui_state_copy(n.test_id),
                selected : n.semantics.states.selected,
                expanded : n.semantics.states.expanded
            })
        }
        i = i + 1u
    }

    // The active edit model is the only real text buffer the host owns. Secure
    // values are never captured.
    if(ctx.edit_active() && !ctx.edit_secure() && st.texts.size() < UI_STATE_MAX_TEXTS as size_t) {
        var ek = ctx.edit_key()
        switch(ek) {
            Some(k) => {
                var text = ctx.edit_text()
                if(text.size() <= UI_STATE_MAX_TEXT_BYTES) {
                    st.texts.push(UiStateText {
                        key : k,
                        test_id : ui_state_test_id(tree, k),
                        text : ui_state_copy(text),
                        anchor : ctx.edit_anchor(),
                        caret : ctx.edit_caret(),
                        secure : false,
                        read_only : ctx.edit_read_only(),
                        max_len : ctx.edit_max_len()
                    })
                }
            }
            None() => { }
        }
    }
    return st
}

// Apply a fully validated snapshot. The caller runs the opt-in app hook first
// (so a rejecting app leaves host state untouched); every host assignment
// below is infallible, so there is no partial host apply after that point.
@retained
public unsafe func ui_state_apply(state : *mut HeadlessState, ctx : *mut UiCtx,
                           options : *mut Options, st : &UiState) : Result<Unit,UiError> {
    // Version is validated by the protocol/parser and the harness before this
    // infallible host apply. Keeping this layer version-agnostic avoids a second
    // copy of the wire contract.

    // Validate every fallible condition before touching host state. The
    // protocol/harness already validate, but keeping this check makes the core
    // atomic even for a direct caller.
    if(!(st.text_scale > 0.0f && st.text_scale == st.text_scale) ||
       st.text_scale < 0.5f || st.text_scale > 4.0f) {
        return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument, "invalid text scale"))
    }
    if(st.texts.size() > 1u) {
        return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument, "only one edit buffer can be restored"))
    }
    var vi : size_t = 0u
    while(vi < st.windows.size()) {
        unsafe {
            var wv = st.windows.get_ptr(vi)
            if(!(wv.size.width > 0.0f && wv.size.height > 0.0f) ||
               wv.size.width != wv.size.width || wv.size.height != wv.size.height) {
                return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument, "invalid window size"))
            }
        }
        vi = vi + 1u
    }
    vi = 0u
    while(vi < st.scrolls.size()) {
        unsafe {
            var sv = st.scrolls.get_ptr(vi)
            if(sv.x != sv.x || sv.y != sv.y || sv.x < -10000000.0f || sv.x > 10000000.0f ||
               sv.y < -10000000.0f || sv.y > 10000000.0f) {
                return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument, "invalid scroll offset"))
            }
        }
        vi = vi + 1u
    }
    vi = 0u
    while(vi < st.texts.size()) {
        unsafe {
            var tv = st.texts.get_ptr(vi)
            if(tv.secure || !ui_state_text_valid(tv.text.to_view())) {
                return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument, "invalid edit buffer"))
            }
            if(tv.max_len > 0u32 && tv.text.size() > tv.max_len as size_t) {
                return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument, "edit buffer exceeds max_len"))
            }
            if(tv.anchor > tv.text.size() || tv.caret > tv.text.size()) {
                return Result.Err<Unit,UiError>(UiError.make(ErrorCode.InvalidArgument, "edit selection out of range"))
            }
        }
        vi = vi + 1u
    }

    // Theme/density/text scale/reduced motion. Keep Options, FrameInfo, UiCtx
    // and the resolved Theme consistent so the next view/layout/render sees the
    // same values the snapshot recorded.
    unsafe {
    options.theme = st.theme
    options.reduced_motion = st.reduced_motion
    options.font_size_scale = st.text_scale
    state.options.theme = st.theme
    state.options.reduced_motion = st.reduced_motion
    state.options.font_size_scale = st.text_scale
    ctx.set_theme_mode(st.theme)
    ctx.set_density(st.density)
    ctx.set_text_scale(st.text_scale)
    ctx.frame_value.theme = st.theme
    ctx.frame_value.text_scale = st.text_scale
    ctx.frame_value.reduced_motion = st.reduced_motion
    state.frame.theme = st.theme
    state.frame.text_scale = st.text_scale
    state.frame.reduced_motion = st.reduced_motion
    state.theme = ctx.theme_value
    state.display.anim_reduced = st.reduced_motion

    // Window registry: only existing ids are updated; the debug protocol
    // rejects unknown ids before this runs.
    var i : size_t = 0u
    while(i < st.windows.size()) {
        unsafe {
            var w = st.windows.get_ptr(i)
            ctx.set_window_size(w.id, w.size)
            ctx.set_window_title(w.id, w.title.to_view())
            if(w.focused) { ctx.focus_window(w.id) }
        }
        i = i + 1u
    }

    // Scroll offsets.
    i = 0u
    while(i < st.scrolls.size()) {
        unsafe {
            var s = st.scrolls.get_ptr(i)
            var p = Point { x : s.x, y : s.y }
            ctx.set_scroll(s.key, p)
            ui_internal::layout_set_scroll(&mut state.layout, s.key, p)
        }
        i = i + 1u
    }

    // The host owns one active edit model; restore it last among buffers.
    if(st.texts.size() > 0u) {
        unsafe {
            var t = st.texts.get_ptr(0u)
            var br = ctx.begin_edit(t.key, t.text.to_view(), t.secure, t.read_only, t.max_len)
            if(br is Result.Err) {
                var Err(be) = br else return Result.Err<Unit,UiError>(UiError.make(ErrorCode.Internal, "edit restore corrupt"))
                return Result.Err<Unit,UiError>(be)
            }
            ctx.set_selection(t.key, t.anchor, t.caret)
        }
    }

    // Focus last so it is the final observable transition.
    ctx.focus_value = st.focus
    state.focus_key = st.focus
    state.dirty = true
    ctx.dirty_value = true
    return Result.Ok<Unit,UiError>(Unit{})
    }
}

// Conservative UTF-8 check for pre-validating a forged restore buffer before
// it reaches the edit model. Mirrors the edit library's acceptance rule.
@retained
public func ui_state_text_valid(text : string_view) : bool {
    unsafe {
        var i : size_t = 0u
        var len = text.size()
        while(i < len) {
            var b0 = text.data()[i] as u8
            if(b0 < 0x80u8) { i = i + 1u; continue }
            var need : size_t = 0u
            if(b0 >= 0xC2u8 && b0 <= 0xDFu8) { need = 1u }
            else if(b0 >= 0xE0u8 && b0 <= 0xEFu8) { need = 2u }
            else if(b0 >= 0xF0u8 && b0 <= 0xF4u8) { need = 3u }
            else { return false }
            if(i + need >= len) { return false }
            var b1 = text.data()[i + 1u] as u8
            if((b1 & 0xC0u8) != 0x80u8) { return false }
            if(b0 == 0xE0u8 && b1 < 0xA0u8) { return false }
            if(b0 == 0xEDu8 && b1 >= 0xA0u8) { return false }
            if(b0 == 0xF0u8 && b1 < 0x90u8) { return false }
            if(b0 == 0xF4u8 && b1 >= 0x90u8) { return false }
            var k : size_t = 2u
            while(k <= need) {
                if((text.data()[i + k] as u8 & 0xC0u8) != 0x80u8) { return false }
                k = k + 1u
            }
            i = i + need + 1u
        }
    }
    return true
}
