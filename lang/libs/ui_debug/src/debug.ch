// P5.1 local debug server: TCP NDJSON JSON-RPC 2.0, token auth, discovery file,
// and a mutex-protected copy of the host-published semantic tree.
//
// The server thread never reads the live view/layout/semantics tree. ui_native
// (the UI thread) builds a DebugSnapshot after each frame and publishes it; the
// server thread only reads that snapshot and serializes a response. This keeps
// all layout/atoms on the UI thread and avoids blocking the GTK main loop on
// request handling.
//
// P5.1 scope: one client at a time, native TCP only, no WebSocket/WASM relay.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;

public namespace ui_debug {

func protocol_name() : string_view { return string_view("ui.debug.v1") }
const PROTOCOL_VERSION : u32 = 1u32
const MAX_LINE_BYTES : size_t = 1048576u
const MAX_JSON_DEPTH : u32 = 64u32
const READ_TIMEOUT_MS : u64 = 100u

// JSON-RPC error codes used by this server.
const ERR_PARSE : int = -32700
const ERR_INVALID_REQUEST : int = -32600
const ERR_METHOD_NOT_FOUND : int = -32601
const ERR_INVALID_PARAMS : int = -32602
const ERR_UNAUTHORIZED : int = -32001
const ERR_NOT_FOUND : int = -32002
const ERR_UNSUPPORTED : int = -32004
const ERR_TOO_LARGE : int = -32005
const ERR_INTERNAL : int = -32603

const ACT_PRESS : u32 = 1u32
const ACT_FOCUS : u32 = 2u32
const ACT_SET_VALUE : u32 = 4u32
const ACT_SCROLL_INTO_VIEW : u32 = 8u32
const ACT_EXPAND : u32 = 16u32
const ACT_COLLAPSE : u32 = 32u32
const ACT_INCREMENT : u32 = 64u32
const ACT_DECREMENT : u32 = 128u32

// P5.6 bounded host rings. Capacities are part of the protocol contract.
const PERF_RING_CAP : u32 = 120u32
const LOG_RING_CAP : u32 = 256u32
const EVENT_RING_CAP : u32 = 256u32
const LOG_DEFAULT_LIMIT : u32 = 50u32
const LOG_MAX_LIMIT : u32 = 256u32

const LEVEL_TRACE : u8 = 0u8
const LEVEL_DEBUG : u8 = 1u8
const LEVEL_INFO : u8 = 2u8
const LEVEL_WARN : u8 = 3u8
const LEVEL_ERROR : u8 = 4u8

const EV_FRAME : u32 = 1u32
const EV_ERROR : u32 = 2u32
const EV_WINDOW : u32 = 4u32
const EV_A11Y : u32 = 8u32
const EV_LOG : u32 = 16u32
const EV_ALL : u32 = 31u32

@direct_init
public struct PerfSample {
    var frame : u64
    var build_us : double
    var layout_us : double
    var paint_us : double
    var present_us : double
    var commands : u32
    var layout_nodes : u32
    var nodes : u32
    var damaged_pixels : u64
    var full_present : bool
    var partial_present : bool
}

@direct_init
public struct DebugLogRecord {
    var seq : u64
    var ts_ms : i64
    var level : u8
    var code : string
    var message : string
    var frame : u64
    var has_frame : bool
    var node_index : u32
    var node_gen : u32
    var has_node : bool
}

@direct_init
public struct DebugEventRecord {
    var seq : u64
    var kind : u32
    var frame : u64
    var code : string
    var message : string
    var node_index : u32
    var node_gen : u32
    var has_node : bool
    var a : double
    var b : double
    var c : double
    var d : double
    var u0 : u64
    var i0 : u32
    var i1 : u32
    var i2 : u32
    var flags : u32
}

@direct_init
public struct DebugNode {
    var index : u32
    var generation : u32
    var key_hash : u64
    var key_tag : u64
    var key_id : u64
    var parent : i32
    var depth : u32
    var role : Role
    var label : string
    var description : string
    var value : string
    var alt : string
    var test_id : string
    var level : u8
    var bounds : Rect
    var device_bounds : Rect
    var clip : Rect
    var has_clip : bool
    var in_scroll : bool
    var focusable : bool
    var focused : bool
    var disabled : bool
    var checked : bool
    var selected : bool
    var expanded : bool
    var secure : bool
    var clipped : bool
    var actions : u32
    var scroll_x : float
    var scroll_y : float
    var foreground : Color
    var background : Color
    var text_size : float
    var text_bold : bool
}

@direct_init
public struct DebugSnapshot {
    var nodes : vector<DebugNode>
    var viewport : Size
    var frame : u64
    var frame_count : u32
    var scale : float
    var host : HostInfo
    var stats : FrameStats
    var title : string
}

// ---------------------------------------------------------------------------
// Snapshot publishing
// ---------------------------------------------------------------------------

func dbg_copy(v : string_view) : string {
    var out = string()
    out.append_view(&v)
    return out
}

public func snapshot_from_tree(tree : &ui_internal::SemanticsTree, viewport : Size,
                               frame : u64, frame_count : u32, scale : float,
                               host : HostInfo, stats : FrameStats,
                               title : string_view) : DebugSnapshot {
    var out = DebugSnapshot {
        nodes : vector<DebugNode>(),
        viewport : viewport,
        frame : frame,
        frame_count : frame_count,
        scale : scale,
        host : host,
        stats : stats,
        title : dbg_copy(title)
    }
    var count = tree.nodes.size()
    var reserved = out.nodes.try_reserve(count)
    if(!reserved) { return out }
    var i : size_t = 0u
    while(i < count) {
        var n = ui_internal::semantics_node_at(tree, i as u32)
        var actions : u32 = 0u32
        if(n.semantics.actions.press) { actions = actions | ACT_PRESS }
        if(n.semantics.actions.focus) { actions = actions | ACT_FOCUS }
        if(n.semantics.actions.set_value) { actions = actions | ACT_SET_VALUE }
        if(n.semantics.actions.scroll_into_view) { actions = actions | ACT_SCROLL_INTO_VIEW }
        if(n.semantics.actions.expand) { actions = actions | ACT_EXPAND }
        if(n.semantics.actions.collapse) { actions = actions | ACT_COLLAPSE }
        if(n.semantics.actions.increment) { actions = actions | ACT_INCREMENT }
        if(n.semantics.actions.decrement) { actions = actions | ACT_DECREMENT }
        var state = n.semantics.states
        out.nodes.push(DebugNode {
            index : n.id.index(),
            generation : n.id.generation(),
            key_hash : n.key.hash(),
            key_tag : n.key.tag(),
            key_id : n.key.id(),
            parent : n.parent,
            depth : n.depth,
            role : n.semantics.role,
            label : dbg_copy(n.semantics.label),
            description : dbg_copy(n.semantics.description),
            value : dbg_copy(n.semantics.value),
            alt : dbg_copy(n.semantics.alt),
            test_id : dbg_copy(n.test_id),
            level : n.semantics.level,
            bounds : n.bounds,
            device_bounds : n.device_bounds,
            clip : n.clip,
            has_clip : n.has_clip,
            in_scroll : n.in_scroll,
            focusable : state.focusable,
            focused : state.focused,
            disabled : state.disabled,
            checked : state.checked,
            selected : state.selected,
            expanded : state.expanded,
            secure : n.semantics.secure,
            clipped : n.clipped,
            actions : actions,
            scroll_x : n.scroll_offset.x,
            scroll_y : n.scroll_offset.y,
            foreground : n.foreground,
            background : n.background,
            text_size : n.text_size,
            text_bold : n.text_bold
        })
        i = i + 1u
    }
    return out
}

// Rebuild the published tree into the core semantics representation on the
// server thread, then call the real ui_internal::semantics_audit. This keeps
// P5.6 from duplicating rule logic or fabricating findings.
func audit_copy(tree : &mut ui_internal::SemanticsTree, v : string_view) : string_view {
    if(v.size() == 0u) { return string_view("") }
    var p = tree.text_arena.alloc(v.size(), 1u)
    if(p is Result.Err) { return string_view("") }
    var Ok(dst) = p else return string_view("")
    unsafe { memcpy(dst as *mut void, v.data() as *mut void, v.size()) }
    return unsafe(std::string_view(dst as *char, v.size()))
}

func snapshot_semantics_tree(snap : &DebugSnapshot) : ui_internal::SemanticsTree {
    var tree = ui_internal::SemanticsTree.new()
    tree.viewport = snap.viewport
    tree.focused_key = Option.None<Key>()
    var i : size_t = 0u
    while(i < snap.nodes.size()) {
        unsafe {
            var np = snap.nodes.get_ptr(i)
            var sem = ui_internal::semantics_empty()
            sem.role = np.role
            sem.label = audit_copy(&mut tree, np.label.to_view())
            sem.description = audit_copy(&mut tree, np.description.to_view())
            sem.value = audit_copy(&mut tree, np.value.to_view())
            sem.alt = audit_copy(&mut tree, np.alt.to_view())
            sem.level = np.level
            sem.secure = np.secure
            sem.states.focusable = np.focusable
            sem.states.focused = np.focused
            sem.states.disabled = np.disabled
            sem.states.checked = np.checked
            sem.states.selected = np.selected
            sem.states.expanded = np.expanded
            if((np.actions & ACT_PRESS) != 0u32) { sem.actions.press = true }
            if((np.actions & ACT_FOCUS) != 0u32) { sem.actions.focus = true }
            if((np.actions & ACT_SET_VALUE) != 0u32) { sem.actions.set_value = true }
            if((np.actions & ACT_SCROLL_INTO_VIEW) != 0u32) { sem.actions.scroll_into_view = true }
            if((np.actions & ACT_EXPAND) != 0u32) { sem.actions.expand = true }
            if((np.actions & ACT_COLLAPSE) != 0u32) { sem.actions.collapse = true }
            if((np.actions & ACT_INCREMENT) != 0u32) { sem.actions.increment = true }
            if((np.actions & ACT_DECREMENT) != 0u32) { sem.actions.decrement = true }
            tree.nodes.push(ui_internal::SemanticsNode {
                id : node_id_make(np.index, np.generation),
                key : ui_internal::key_with_hash(np.key_hash, np.key_tag, np.key_id),
                parent : np.parent, depth : np.depth, order : i as u32,
                bounds : np.bounds, device_bounds : np.device_bounds,
                semantics : sem, test_id : audit_copy(&mut tree, np.test_id.to_view()),
                clipped : np.clipped, focusable : np.focusable,
                scroll_offset : Point { x : np.scroll_x, y : np.scroll_y },
                foreground : np.foreground, background : np.background,
                text_size : np.text_size, text_bold : np.text_bold,
                clip : np.clip, has_clip : np.has_clip, in_scroll : np.in_scroll
            })
        }
        i = i + 1u
    }
    return tree
}

func audit_severity_name(s : AuditSeverity) : string_view {
    switch(s) {
        AuditSeverity.Error => return "error"
        AuditSeverity.Warning => return "warning"
        default => return "info"
    }
}

func make_audit_run(snap : &DebugSnapshot, params : &vector<JsonField>, ok : &mut bool) : string {
    var opts = AuditOptions.make()
    var min_at = jd_find(params, string_view("min_target"))
    if(min_at >= 0) {
        var v : double = 0.0
        if(!jd_number(params, min_at, &mut v) || v <= 0.0 || v != v) { *ok = false; return string() }
        opts.min_target = v as float
    }
    var pref_at = jd_find(params, string_view("preferred_target"))
    if(pref_at >= 0) {
        var v : double = 0.0
        if(!jd_number(params, pref_at, &mut v) || v <= 0.0 || v != v) { *ok = false; return string() }
        opts.preferred_target = v as float
    }
    var contrast_at = jd_find(params, string_view("contrast"))
    if(contrast_at >= 0) {
        var b : bool = true
        if(!jd_bool(params, contrast_at, &mut b)) { *ok = false; return string() }
        opts.audit_contrast = b
    }
    var headings_at = jd_find(params, string_view("headings"))
    if(headings_at >= 0) {
        var b : bool = true
        if(!jd_bool(params, headings_at, &mut b)) { *ok = false; return string() }
        opts.audit_headings = b
    }
    var tree = snapshot_semantics_tree(snap)
    var report = ui_internal::semantics_audit(&tree, opts)
    var out = string()
    out.append_view(&string_view("{\"passed\":")); json_bool(&mut out, report.passed)
    out.append_view(&string_view(",\"errors\":")); out.append_uinteger(report.errors as ubigint)
    out.append_view(&string_view(",\"warnings\":")); out.append_uinteger(report.warnings as ubigint)
    out.append_view(&string_view(",\"infos\":")); out.append_uinteger(report.infos as ubigint)
    out.append_view(&string_view(",\"count\":"))
    out.append_uinteger(report.findings.size() as ubigint)
    out.append_view(&string_view(",\"options\":{\"min_target\":"))
    out.append_float(opts.min_target, 3)
    out.append_view(&string_view(",\"preferred_target\":"))
    out.append_float(opts.preferred_target, 3)
    out.append_view(&string_view(",\"contrast\":")); json_bool(&mut out, opts.audit_contrast)
    out.append_view(&string_view(",\"headings\":")); json_bool(&mut out, opts.audit_headings)
    out.append_view(&string_view("},\"findings\":["))
    var i : size_t = 0u
    while(i < report.findings.size()) {
        var f = unsafe(report.findings.get_ptr(i)[0])
        if(i > 0u) { out.append(',') }
        out.append_view(&string_view("{\"code\":"))
        json_escape(&mut out, f.code)
        out.append_view(&string_view(",\"severity\":"))
        json_escape(&mut out, audit_severity_name(f.severity))
        out.append_view(&string_view(",\"node\":"))
        json_node_id(&mut out, f.node.index(), f.node.generation())
        out.append_view(&string_view(",\"key\":{\"tag\":"))
        out.append_uinteger(f.key.tag() as ubigint)
        out.append_view(&string_view(",\"id\":"))
        out.append_uinteger(f.key.id() as ubigint)
        out.append_view(&string_view("},\"test_id\":"))
        var idx = snapshot_find_index(snap, f.node.index(), f.node.generation())
        if(idx >= 0) {
            unsafe {
                var dn = snap.nodes.get_ptr(idx as size_t)
                json_escape(&mut out, dn.test_id.to_view())
            }
        } else {
            json_escape(&mut out, string_view(""))
        }
        out.append_view(&string_view(",\"message\":"))
        json_escape(&mut out, f.message)
        out.append_view(&string_view(",\"fix\":"))
        json_escape(&mut out, f.fix)
        out.append('}')
        i = i + 1u
    }
    out.append_view(&string_view("]}"))
    return out
}

func debug_node_id_string(out : &mut string, index : u32, generation : u32) {
    out.append_view(&string_view("n"))
    out.append_uinteger(index as ubigint)
    out.append_view(&string_view(":"))
    out.append_uinteger(generation as ubigint)
}

func json_node_id(out : &mut string, index : u32, generation : u32) {
    out.append('"')
    debug_node_id_string(out, index, generation)
    out.append('"')
}

func json_bool(out : &mut string, v : bool) {
    if(v) { out.append_view(&string_view("true")) } else { out.append_view(&string_view("false")) }
}

func json_color(out : &mut string, c : Color) {
    out.append('[')
    out.append_uinteger(c.r as ubigint); out.append(',')
    out.append_uinteger(c.g as ubigint); out.append(',')
    out.append_uinteger(c.b as ubigint); out.append(',')
    out.append_uinteger(c.a as ubigint)
    out.append(']')
}

func json_rect(out : &mut string, r : Rect) {
    out.append_view(&string_view("{\"x\":"))
    out.append_float(r.x, 2)
    out.append_view(&string_view(",\"y\":"))
    out.append_float(r.y, 2)
    out.append_view(&string_view(",\"w\":"))
    out.append_float(r.w, 2)
    out.append_view(&string_view(",\"h\":"))
    out.append_float(r.h, 2)
    out.append('}')
}

func json_size(out : &mut string, s : Size) {
    out.append_view(&string_view("{\"w\":"))
    out.append_float(s.width, 2)
    out.append_view(&string_view(",\"h\":"))
    out.append_float(s.height, 2)
    out.append('}')
}

func json_escape(out : &mut string, v : string_view) {
    out.append('"')
    var i : size_t = 0u
    while(i < v.size()) {
        var c = unsafe(v.data()[i]) as u8
        if(c == 34u8) { out.append_view(&string_view("\\\"")) }
        else if(c == 92u8) { out.append_view(&string_view("\\\\")) }
        else if(c == 10u8) { out.append_view(&string_view("\\n")) }
        else if(c == 13u8) { out.append_view(&string_view("\\r")) }
        else if(c == 9u8) { out.append_view(&string_view("\\t")) }
        else if(c == 8u8) { out.append_view(&string_view("\\b")) }
        else if(c == 12u8) { out.append_view(&string_view("\\f")) }
        else if(c < 32u8) {
            out.append_view(&string_view("\\u00"))
            out.append(hex_digit(c >> 4u8))
            out.append(hex_digit(c & 15u8))
        } else {
            out.append(c as char)
        }
        i = i + 1u
    }
    out.append('"')
}

func json_actions(out : &mut string, actions : u32) {
    out.append('[')
    var first = true
    if((actions & ACT_PRESS) != 0u32) { action_sep(out, &mut first); out.append_view(&string_view("\"press\"")) }
    if((actions & ACT_FOCUS) != 0u32) { action_sep(out, &mut first); out.append_view(&string_view("\"focus\"")) }
    if((actions & ACT_SET_VALUE) != 0u32) { action_sep(out, &mut first); out.append_view(&string_view("\"set_value\"")) }
    if((actions & ACT_SCROLL_INTO_VIEW) != 0u32) { action_sep(out, &mut first); out.append_view(&string_view("\"scroll_into_view\"")) }
    if((actions & ACT_EXPAND) != 0u32) { action_sep(out, &mut first); out.append_view(&string_view("\"expand\"")) }
    if((actions & ACT_COLLAPSE) != 0u32) { action_sep(out, &mut first); out.append_view(&string_view("\"collapse\"")) }
    if((actions & ACT_INCREMENT) != 0u32) { action_sep(out, &mut first); out.append_view(&string_view("\"increment\"")) }
    if((actions & ACT_DECREMENT) != 0u32) { action_sep(out, &mut first); out.append_view(&string_view("\"decrement\"")) }
    out.append(']')
}

func action_sep(out : &mut string, first : &mut bool) {
    if(!*first) { out.append(',') }
    *first = false
}

func json_node_full(out : &mut string, n : &DebugNode) {
    out.append_view(&string_view("{\"id\":"))
    json_node_id(out, n.index, n.generation)
    out.append_view(&string_view(",\"key\":{\"tag\":"))
    out.append_uinteger(n.key_tag as ubigint)
    out.append_view(&string_view(",\"id\":"))
    out.append_uinteger(n.key_id as ubigint)
    out.append_view(&string_view("},\"parent\":"))
    out.append_integer(n.parent as bigint)
    out.append_view(&string_view(",\"depth\":"))
    out.append_uinteger(n.depth as ubigint)
    out.append_view(&string_view(",\"role\":"))
    json_escape(out, ui_internal::semantics_role_name(n.role))
    out.append_view(&string_view(",\"label\":"))
    json_escape(out, n.label.to_view())
    out.append_view(&string_view(",\"description\":"))
    json_escape(out, n.description.to_view())
    out.append_view(&string_view(",\"value\":"))
    json_escape(out, n.value.to_view())
    out.append_view(&string_view(",\"alt\":"))
    json_escape(out, n.alt.to_view())
    out.append_view(&string_view(",\"test_id\":"))
    json_escape(out, n.test_id.to_view())
    out.append_view(&string_view(",\"level\":"))
    out.append_uinteger(n.level as ubigint)
    out.append_view(&string_view(",\"bounds\":"))
    json_rect(out, n.bounds)
    out.append_view(&string_view(",\"device_bounds\":"))
    json_rect(out, n.device_bounds)
    out.append_view(&string_view(",\"clip\":"))
    json_rect(out, n.clip)
    out.append_view(&string_view(",\"has_clip\":")); json_bool(out, n.has_clip)
    out.append_view(&string_view(",\"in_scroll\":")); json_bool(out, n.in_scroll)
    out.append_view(&string_view(",\"focusable\":")); json_bool(out, n.focusable)
    out.append_view(&string_view(",\"focused\":")); json_bool(out, n.focused)
    out.append_view(&string_view(",\"disabled\":")); json_bool(out, n.disabled)
    out.append_view(&string_view(",\"checked\":")); json_bool(out, n.checked)
    out.append_view(&string_view(",\"selected\":")); json_bool(out, n.selected)
    out.append_view(&string_view(",\"expanded\":")); json_bool(out, n.expanded)
    out.append_view(&string_view(",\"secure\":")); json_bool(out, n.secure)
    out.append_view(&string_view(",\"clipped\":")); json_bool(out, n.clipped)
    out.append_view(&string_view(",\"actions\":")); json_actions(out, n.actions)
    out.append_view(&string_view(",\"scroll\":{\"x\":"))
    out.append_float(n.scroll_x, 2)
    out.append_view(&string_view(",\"y\":"))
    out.append_float(n.scroll_y, 2)
    out.append_view(&string_view("},\"fg\":"))
    json_color(out, n.foreground)
    out.append_view(&string_view(",\"bg\":"))
    json_color(out, n.background)
    out.append_view(&string_view(",\"text_size\":"))
    out.append_float(n.text_size, 2)
    out.append_view(&string_view(",\"text_bold\":")); json_bool(out, n.text_bold)
    out.append('}')
}

func json_node_min(out : &mut string, n : &DebugNode) {
    out.append_view(&string_view("{\"id\":"))
    json_node_id(out, n.index, n.generation)
    out.append_view(&string_view(",\"role\":"))
    json_escape(out, ui_internal::semantics_role_name(n.role))
    out.append_view(&string_view(",\"name\":"))
    json_escape(out, n.label.to_view())
    out.append_view(&string_view(",\"test_id\":"))
    json_escape(out, n.test_id.to_view())
    out.append_view(&string_view(",\"bounds\":"))
    json_rect(out, n.bounds)
    out.append('}')
}

public func snapshot_json(snap : &DebugSnapshot) : string {
    var out = string()
    out.append_view(&string_view("{\"frame\":"))
    out.append_uinteger(snap.frame as ubigint)
    out.append_view(&string_view(",\"frame_count\":"))
    out.append_uinteger(snap.frame_count as ubigint)
    out.append_view(&string_view(",\"viewport\":"))
    json_size(&mut out, snap.viewport)
    out.append_view(&string_view(",\"scale\":"))
    out.append_float(snap.scale, 3)
    out.append_view(&string_view(",\"nodes\":["))
    var i : size_t = 0u
    while(i < snap.nodes.size()) {
        if(i > 0u) { out.append(',') }
        var n = unsafe(snap.nodes.get_ptr(i))
        json_node_full(&mut out, unsafe(&*n))
        i = i + 1u
    }
    out.append_view(&string_view("]}"))
    return out
}

func json_caps(out : &mut string, c : HostCaps) {
    out.append_view(&string_view("{\"partial_present\":")); json_bool(out, c.partial_present)
    out.append_view(&string_view(",\"vsync\":")); json_bool(out, c.vsync)
    out.append_view(&string_view(",\"multi_window\":")); json_bool(out, c.multi_window)
    out.append_view(&string_view(",\"ime\":")); json_bool(out, c.ime)
    out.append_view(&string_view(",\"clipboard_images\":")); json_bool(out, c.clipboard_images)
    out.append_view(&string_view(",\"drop_files\":")); json_bool(out, c.drop_files)
    out.append_view(&string_view(",\"native_menus\":")); json_bool(out, c.native_menus)
    out.append_view(&string_view(",\"notifications\":")); json_bool(out, c.notifications)
    out.append_view(&string_view(",\"a11y\":")); json_bool(out, c.a11y)
    out.append('}')
}

func json_host(out : &mut string, h : &HostInfo) {
    out.append_view(&string_view("{\"backend\":"))
    json_escape(out, h.backend.to_view())
    out.append_view(&string_view(",\"scale\":"))
    out.append_float(h.scale, 3)
    out.append_view(&string_view(",\"monitors\":"))
    out.append_uinteger(h.monitors as ubigint)
    out.append_view(&string_view(",\"caps\":"))
    json_caps(out, h.caps)
    out.append('}')
}

func json_frame_stats(out : &mut string, s : &FrameStats) {
    out.append_view(&string_view("{\"frame\":")); out.append_uinteger(s.frame as ubigint)
    out.append_view(&string_view(",\"build_us\":")); out.append_float(s.build_us as float, 3)
    out.append_view(&string_view(",\"layout_us\":")); out.append_float(s.layout_us as float, 3)
    out.append_view(&string_view(",\"paint_us\":")); out.append_float(s.paint_us as float, 3)
    out.append_view(&string_view(",\"gpu_us\":")); out.append_float(s.gpu_us as float, 3)
    out.append_view(&string_view(",\"present_us\":")); out.append_float(s.present_us as float, 3)
    out.append_view(&string_view(",\"nodes\":")); out.append_uinteger(s.nodes as ubigint)
    out.append_view(&string_view(",\"visited\":")); out.append_uinteger(s.visited as ubigint)
    out.append_view(&string_view(",\"relaid_out\":")); out.append_uinteger(s.relaid_out as ubigint)
    out.append_view(&string_view(",\"layout_nodes\":")); out.append_uinteger(s.layout_nodes as ubigint)
    out.append_view(&string_view(",\"commands\":")); out.append_uinteger(s.commands as ubigint)
    out.append_view(&string_view(",\"glyphs\":")); out.append_uinteger(s.glyphs as ubigint)
    out.append_view(&string_view(",\"tiles_painted\":")); out.append_uinteger(s.tiles_painted as ubigint)
    out.append_view(&string_view(",\"full_repaints\":")); out.append_uinteger(s.full_repaints as ubigint)
    out.append_view(&string_view(",\"paint_bytes\":")); out.append_uinteger(s.paint_bytes as ubigint)
    out.append_view(&string_view(",\"scroll_blit_bytes\":")); out.append_uinteger(s.scroll_blit_bytes as ubigint)
    out.append_view(&string_view(",\"settle_frames\":")); out.append_uinteger(s.settle_frames as ubigint)
    out.append_view(&string_view(",\"gpu_upload_bytes\":")); out.append_uinteger(s.gpu_upload_bytes as ubigint)
    out.append_view(&string_view(",\"gpu_draw_calls\":")); out.append_uinteger(s.gpu_draw_calls as ubigint)
    out.append('}')
}

func snapshot_focus_id(snap : &DebugSnapshot) : i32 {
    var i : size_t = 0u
    while(i < snap.nodes.size()) {
        unsafe {
            var n = snap.nodes.get_ptr(i)
            if(n.focused) { return i as i32 }
        }
        i = i + 1u
    }
    return -1i32
}

func snapshot_find_index(snap : &DebugSnapshot, index : u32, generation : u32) : i32 {
    var i : size_t = 0u
    while(i < snap.nodes.size()) {
        unsafe {
            var n = snap.nodes.get_ptr(i)
            if(n.index == index && n.generation == generation) { return i as i32 }
        }
        i = i + 1u
    }
    return -1i32
}

// ---------------------------------------------------------------------------
// Minimal JSON request parser. It is deliberately a closed parser: no eval, no
// arbitrary objects, depth-limited, and only flat string params are interpreted.
// ---------------------------------------------------------------------------

@direct_init
struct JsonField {
    var key : string
    var raw_text : string
    var text : string
    var is_string : bool
}

func hex_digit(v : u8) : char {
    if(v < 10u8) { return (48u8 + v) as char }
    return (87u8 + v) as char
}

func hex_value(c : u8) : i32 {
    if(c >= 48u8 && c <= 57u8) { return (c - 48u8) as i32 }
    if(c >= 65u8 && c <= 70u8) { return (c - 55u8) as i32 }
    if(c >= 97u8 && c <= 102u8) { return (c - 87u8) as i32 }
    return -1
}

func jd_is_ws(c : u8) : bool {
    return c == 32u8 || c == 9u8 || c == 10u8 || c == 13u8
}

func jd_skip_ws(s : string_view, pos : &mut size_t) {
    while(*pos < s.size()) {
        var c = unsafe(s.data()[*pos]) as u8
        if(!jd_is_ws(c)) { return }
        *pos = *pos + 1u
    }
}

func jd_append_cp(out : &mut string, cp : u32) {
    if(cp < 0x80u32) {
        out.append(cp as char)
    } else if(cp < 0x800u32) {
        out.append(((cp >> 6u32) | 0xC0u32) as char)
        out.append(((cp & 0x3Fu32) | 0x80u32) as char)
    } else if(cp < 0x10000u32) {
        out.append(((cp >> 12u32) | 0xE0u32) as char)
        out.append((((cp >> 6u32) & 0x3Fu32) | 0x80u32) as char)
        out.append(((cp & 0x3Fu32) | 0x80u32) as char)
    } else {
        out.append(((cp >> 18u32) | 0xF0u32) as char)
        out.append((((cp >> 12u32) & 0x3Fu32) | 0x80u32) as char)
        out.append((((cp >> 6u32) & 0x3Fu32) | 0x80u32) as char)
        out.append(((cp & 0x3Fu32) | 0x80u32) as char)
    }
}

func jd_parse_string(s : string_view, pos : &mut size_t, out : &mut string) : bool {
    if(*pos >= s.size()) { return false }
    if((unsafe(s.data()[*pos]) as u8) != 34u8) { return false }
    *pos = *pos + 1u
    while(*pos < s.size()) {
        var c = unsafe(s.data()[*pos]) as u8
        if(c == 34u8) {
            *pos = *pos + 1u
            return true
        }
        if(c == 92u8) {
            *pos = *pos + 1u
            if(*pos >= s.size()) { return false }
            var e = unsafe(s.data()[*pos]) as u8
            *pos = *pos + 1u
            if(e == 34u8) { out.append('"') }
            else if(e == 92u8) { out.append('\\') }
            else if(e == 47u8) { out.append('/') }
            else if(e == 98u8) { out.append(8 as char) }
            else if(e == 102u8) { out.append(12 as char) }
            else if(e == 110u8) { out.append(10 as char) }
            else if(e == 114u8) { out.append(13 as char) }
            else if(e == 116u8) { out.append(9 as char) }
            else if(e == 117u8) {
                if(s.size() - *pos < 4u) { return false }
                var v : u32 = 0u32
                var k = 0
                while(k < 4) {
                    var hx = hex_value(unsafe(s.data()[*pos]) as u8)
                    if(hx < 0) { return false }
                    v = (v << 4u32) | (hx as u32)
                    *pos = *pos + 1u
                    k = k + 1
                }
                if(v >= 0xD800u32 && v <= 0xDFFFu32) { return false }
                jd_append_cp(out, v)
            } else {
                return false
            }
        } else {
            if(c < 32u8) { return false }
            out.append(c as char)
            *pos = *pos + 1u
        }
    }
    return false
}

func jd_skip_string(s : string_view, pos : &mut size_t) : bool {
    var scratch = string()
    return jd_parse_string(s, pos, &mut scratch)
}

func jd_skip_value(s : string_view, pos : &mut size_t, depth : u32) : bool {
    if(depth > MAX_JSON_DEPTH) { return false }
    jd_skip_ws(s, pos)
    if(*pos >= s.size()) { return false }
    var c = unsafe(s.data()[*pos]) as u8
    if(c == 34u8) { return jd_skip_string(s, pos) }
    if(c == 123u8) {
        *pos = *pos + 1u
        jd_skip_ws(s, pos)
        if(*pos < s.size() && (unsafe(s.data()[*pos]) as u8) == 125u8) { *pos = *pos + 1u; return true }
        while(true) {
            jd_skip_ws(s, pos)
            if(!jd_skip_string(s, pos)) { return false }
            jd_skip_ws(s, pos)
            if(*pos >= s.size() || (unsafe(s.data()[*pos]) as u8) != 58u8) { return false }
            *pos = *pos + 1u
            if(!jd_skip_value(s, pos, depth + 1u32)) { return false }
            jd_skip_ws(s, pos)
            if(*pos >= s.size()) { return false }
            var d = unsafe(s.data()[*pos]) as u8
            *pos = *pos + 1u
            if(d == 125u8) { return true }
            if(d != 44u8) { return false }
        }
    }
    if(c == 91u8) {
        *pos = *pos + 1u
        jd_skip_ws(s, pos)
        if(*pos < s.size() && (unsafe(s.data()[*pos]) as u8) == 93u8) { *pos = *pos + 1u; return true }
        while(true) {
            if(!jd_skip_value(s, pos, depth + 1u32)) { return false }
            jd_skip_ws(s, pos)
            if(*pos >= s.size()) { return false }
            var d = unsafe(s.data()[*pos]) as u8
            *pos = *pos + 1u
            if(d == 93u8) { return true }
            if(d != 44u8) { return false }
        }
    }
    if(c == 116u8) { return jd_literal(s, pos, "true") }
    if(c == 102u8) { return jd_literal(s, pos, "false") }
    if(c == 110u8) { return jd_literal(s, pos, "null") }
    if(c == 45u8 || (c >= 48u8 && c <= 57u8)) { return jd_skip_number(s, pos) }
    return false
}

func jd_literal(s : string_view, pos : &mut size_t, lit : string_view) : bool {
    if(s.size() - *pos < lit.size()) { return false }
    var i : size_t = 0u
    while(i < lit.size()) {
        if((unsafe(s.data()[*pos + i]) as u8) != (unsafe(lit.data()[i]) as u8)) { return false }
        i = i + 1u
    }
    *pos = *pos + lit.size()
    return true
}

func jd_digit(c : u8) : bool { return c >= 48u8 && c <= 57u8 }

func jd_skip_number(s : string_view, pos : &mut size_t) : bool {
    if(*pos < s.size() && (unsafe(s.data()[*pos]) as u8) == 45u8) { *pos = *pos + 1u }
    if(*pos >= s.size() || !jd_digit(unsafe(s.data()[*pos]) as u8)) { return false }
    if((unsafe(s.data()[*pos]) as u8) == 48u8) {
        *pos = *pos + 1u
    } else {
        while(*pos < s.size() && jd_digit(unsafe(s.data()[*pos]) as u8)) { *pos = *pos + 1u }
    }
    if(*pos < s.size() && (unsafe(s.data()[*pos]) as u8) == 46u8) {
        *pos = *pos + 1u
        if(*pos >= s.size() || !jd_digit(unsafe(s.data()[*pos]) as u8)) { return false }
        while(*pos < s.size() && jd_digit(unsafe(s.data()[*pos]) as u8)) { *pos = *pos + 1u }
    }
    if(*pos < s.size()) {
        var e = unsafe(s.data()[*pos]) as u8
        if(e == 101u8 || e == 69u8) {
            *pos = *pos + 1u
            if(*pos < s.size()) {
                var sg = unsafe(s.data()[*pos]) as u8
                if(sg == 43u8 || sg == 45u8) { *pos = *pos + 1u }
            }
            if(*pos >= s.size() || !jd_digit(unsafe(s.data()[*pos]) as u8)) { return false }
            while(*pos < s.size() && jd_digit(unsafe(s.data()[*pos]) as u8)) { *pos = *pos + 1u }
        }
    }
    return true
}

func jd_slice(s : string_view, start : size_t, end : size_t) : string {
    var out = string()
    if(end <= start || end > s.size()) { return out }
    out.append_view(&s.subview(start, end))
    return out
}

func jd_parse_object_fields(s : string_view, pos : &mut size_t, out : &mut vector<JsonField>) : bool {
    jd_skip_ws(s, pos)
    if(*pos >= s.size() || (unsafe(s.data()[*pos]) as u8) != 123u8) { return false }
    *pos = *pos + 1u
    jd_skip_ws(s, pos)
    if(*pos < s.size() && (unsafe(s.data()[*pos]) as u8) == 125u8) {
        *pos = *pos + 1u
        return true
    }
    while(true) {
        jd_skip_ws(s, pos)
        var key = string()
        if(!jd_parse_string(s, pos, &mut key)) { return false }
        jd_skip_ws(s, pos)
        if(*pos >= s.size() || (unsafe(s.data()[*pos]) as u8) != 58u8) { return false }
        *pos = *pos + 1u
        jd_skip_ws(s, pos)
        var start = *pos
        var text = string()
        var is_string = false
        if(*pos < s.size() && (unsafe(s.data()[*pos]) as u8) == 34u8) {
            is_string = true
            if(!jd_parse_string(s, pos, &mut text)) { return false }
        } else {
            if(!jd_skip_value(s, pos, 0u32)) { return false }
        }
        out.push(JsonField {
            key : key,
            raw_text : jd_slice(s, start, *pos),
            text : text,
            is_string : is_string
        })
        jd_skip_ws(s, pos)
        if(*pos >= s.size()) { return false }
        var d = unsafe(s.data()[*pos]) as u8
        *pos = *pos + 1u
        if(d == 125u8) { return true }
        if(d != 44u8) { return false }
    }
    return false
}

func jd_parse_fields(s : string_view, out : &mut vector<JsonField>) : bool {
    var pos : size_t = 0u
    if(!jd_parse_object_fields(s, &mut pos, out)) { return false }
    jd_skip_ws(s, &mut pos)
    return pos == s.size()
}

func jd_find(fields : &vector<JsonField>, key : string_view) : i32 {
    var i : size_t = 0u
    while(i < fields.size()) {
        unsafe {
            var f = fields.get_ptr(i)
            if(f.key.to_view().equals(&key)) { return i as i32 }
        }
        i = i + 1u
    }
    return -1i32
}

func jd_string(fields : &vector<JsonField>, idx : i32, out : &mut string) : bool {
    if(idx < 0) { return false }
    unsafe {
        var f = fields.get_ptr(idx as size_t)
        if(!f.is_string) { return false }
        out.append_string(&f.text)
    }
    return true
}

func jd_raw(fields : &vector<JsonField>, idx : i32, out : &mut string) : bool {
    if(idx < 0) { return false }
    unsafe {
        var f = fields.get_ptr(idx as size_t)
        out.append_string(&f.raw_text)
    }
    return true
}

func jd_number(fields : &vector<JsonField>, idx : i32, out : &mut double) : bool {
    if(idx < 0) { return false }
    unsafe {
        var f = fields.get_ptr(idx as size_t)
        if(f.is_string) { return false }
        var parsed = f.raw_text.to_view().to_double()
        if(parsed is Result.Err) { return false }
        var Ok(v) = parsed else return false
        *out = v
        return true
    }
}

func jd_bool(fields : &vector<JsonField>, idx : i32, out : &mut bool) : bool {
    if(idx < 0) { return false }
    unsafe {
        var f = fields.get_ptr(idx as size_t)
        if(f.is_string) { return false }
        var v = f.raw_text.to_view()
        if(v.equals(&string_view("true"))) { *out = true; return true }
        if(v.equals(&string_view("false"))) { *out = false; return true }
    }
    return false
}

func jd_u64(fields : &vector<JsonField>, idx : i32, out : &mut u64) : bool {
    if(idx < 0) { return false }
    unsafe {
        var f = fields.get_ptr(idx as size_t)
        if(f.is_string) { return false }
        var v = f.raw_text.to_view()
        var acc : u64 = 0u64
        var have = false
        var i : size_t = 0u
        while(i < v.size()) {
            var c = unsafe(v.data()[i]) as u8
            if(!jd_digit(c)) { return false }
            acc = acc * 10u64 + (c - 48u8) as u64
            have = true
            i = i + 1u
        }
        if(!have) { return false }
        *out = acc
        return true
    }
}

func kind_mask(name : string_view) : u32 {
    if(name.equals(&string_view("frame"))) { return EV_FRAME }
    if(name.equals(&string_view("error"))) { return EV_ERROR }
    if(name.equals(&string_view("window"))) { return EV_WINDOW }
    if(name.equals(&string_view("a11y"))) { return EV_A11Y }
    if(name.equals(&string_view("log"))) { return EV_LOG }
    return 0u32
}

// Params carry a JSON array (the closed request parser keeps it as raw text).
func jd_kinds(fields : &vector<JsonField>, out : &mut u32) : bool {
    var idx = jd_find(fields, string_view("kinds"))
    if(idx < 0) { *out = EV_ALL; return true }
    var raw = string()
    var _ = jd_raw(fields, idx, &mut raw)
    var s = raw.to_view()
    var pos : size_t = 0u
    jd_skip_ws(s, &mut pos)
    if(pos >= s.size() || (unsafe(s.data()[pos]) as u8) != 91u8) { return false }
    pos = pos + 1u
    var mask : u32 = 0u32
    jd_skip_ws(s, &mut pos)
    if(pos < s.size() && (unsafe(s.data()[pos]) as u8) == 93u8) { return false }
    while(true) {
        jd_skip_ws(s, &mut pos)
        var item = string()
        if(!jd_parse_string(s, &mut pos, &mut item)) { return false }
        var m = kind_mask(item.to_view())
        if(m == 0u32) { return false }
        mask = mask | m
        jd_skip_ws(s, &mut pos)
        if(pos >= s.size()) { return false }
        var d = unsafe(s.data()[pos]) as u8
        pos = pos + 1u
        if(d == 93u8) { break }
        if(d != 44u8) { return false }
    }
    jd_skip_ws(s, &mut pos)
    if(pos != s.size() || mask == 0u32) { return false }
    *out = mask
    return true
}

func kinds_json(out : &mut string, mask : u32) {
    out.append('[')
    var first = true
    if((mask & EV_FRAME) != 0u32) { action_sep(out, &mut first); out.append_view(&string_view("\"frame\"")) }
    if((mask & EV_ERROR) != 0u32) { action_sep(out, &mut first); out.append_view(&string_view("\"error\"")) }
    if((mask & EV_WINDOW) != 0u32) { action_sep(out, &mut first); out.append_view(&string_view("\"window\"")) }
    if((mask & EV_A11Y) != 0u32) { action_sep(out, &mut first); out.append_view(&string_view("\"a11y\"")) }
    if((mask & EV_LOG) != 0u32) { action_sep(out, &mut first); out.append_view(&string_view("\"log\"")) }
    out.append(']')
}

func token_equal(a : string_view, b : string_view) : bool {
    if(a.size() != b.size()) { return false }
    var diff : u8 = 0u8
    var i : size_t = 0u
    while(i < a.size()) {
        diff = diff | ((unsafe(a.data()[i]) as u8) ^ (unsafe(b.data()[i]) as u8))
        i = i + 1u
    }
    return diff == 0u8
}

func ascii_lower(c : u8) : u8 {
    if(c >= 65u8 && c <= 90u8) { return c + 32u8 }
    return c
}

func contains_ci(hay : string_view, needle : string_view) : bool {
    if(needle.size() == 0u) { return true }
    if(hay.size() < needle.size()) { return false }
    var i : size_t = 0u
    while(i + needle.size() <= hay.size()) {
        var same = true
        var j : size_t = 0u
        while(j < needle.size()) {
            if(ascii_lower(unsafe(hay.data()[i + j]) as u8) != ascii_lower(unsafe(needle.data()[j]) as u8)) {
                same = false
                j = needle.size()
            } else {
                j = j + 1u
            }
        }
        if(same) { return true }
        i = i + 1u
    }
    return false
}

func role_matches(role : Role, name : string_view) : bool {
    return contains_ci(ui_internal::semantics_role_name(role), name)
}

@direct_init
struct NodeRef {
    var valid : bool
    var index : u32
    var generation : u32
}

func parse_node_id(v : string_view) : NodeRef {
    var out = NodeRef { valid : false, index : 0u32, generation : 0u32 }
    var i : size_t = 0u
    if(v.size() > 0u && (unsafe(v.data()[0]) as u8) == 110u8) { i = 1u }
    var have_index = false
    while(i < v.size()) {
        var c = unsafe(v.data()[i]) as u8
        if(!jd_digit(c)) { break }
        out.index = out.index * 10u32 + (c - 48u8) as u32
        have_index = true
        i = i + 1u
    }
    if(!have_index || i >= v.size() || (unsafe(v.data()[i]) as u8) != 58u8) { return out }
    i = i + 1u
    var have_gen = false
    while(i < v.size()) {
        var c = unsafe(v.data()[i]) as u8
        if(!jd_digit(c)) { return out }
        out.generation = out.generation * 10u32 + (c - 48u8) as u32
        have_gen = true
        i = i + 1u
    }
    out.valid = have_gen
    return out
}

// ---------------------------------------------------------------------------
// Server state and transport
// ---------------------------------------------------------------------------

@direct_init
struct SnapshotBox {
    var data : DebugSnapshot
    var refs : u32
}

@direct_init
public struct DebugShared {
    // Address of a SnapshotBox; zero means no frame has been published.
    var current : usize
    var running : bool
    var quit_requested : bool
    // P5.2a: the server queues an action by stable mirror index; the UI thread
    // consumes it and dispatches through the normal host hit-test/command path.
    var pending_action_index : u32
    var pending_action_serial : u64
    var last_action_serial : u64
    var actions_dispatched : u64
    // P5.6: bounded real host history. All access is under this mutex; the
    // server copies records into a response/notification without touching the
    // live UI tree.
    var perf : vector<PerfSample>
    var logs : vector<DebugLogRecord>
    var events : vector<DebugEventRecord>
    var log_seq : u64
    var event_seq : u64
    var log_dropped : u64
    var event_dropped : u64
}

public func error_code_name(code : ErrorCode) : string_view {
    switch(code) {
        ErrorCode.Platform => return "Platform"
        ErrorCode.Surface => return "Surface"
        ErrorCode.Font => return "Font"
        ErrorCode.Image => return "Image"
        ErrorCode.Layout => return "Layout"
        ErrorCode.InvalidKey => return "InvalidKey"
        ErrorCode.StaleNode => return "StaleNode"
        ErrorCode.OutOfMemory => return "OutOfMemory"
        ErrorCode.Protocol => return "Protocol"
        ErrorCode.Io => return "Io"
        ErrorCode.Timeout => return "Timeout"
        ErrorCode.NotImplemented => return "NotImplemented"
        ErrorCode.Unsupported => return "Unsupported"
        ErrorCode.NotFound => return "NotFound"
        ErrorCode.PermissionDenied => return "PermissionDenied"
        ErrorCode.InvalidArgument => return "InvalidArgument"
        ErrorCode.Decode => return "Decode"
        ErrorCode.ResourceExhausted => return "ResourceExhausted"
        ErrorCode.Cancelled => return "Cancelled"
        ErrorCode.Busy => return "Busy"
        ErrorCode.WouldBlock => return "WouldBlock"
        ErrorCode.DuplicateKey => return "DuplicateKey"
        ErrorCode.StaleKey => return "StaleKey"
        ErrorCode.ThreadAffinity => return "ThreadAffinity"
        ErrorCode.DeviceLost => return "DeviceLost"
        ErrorCode.Internal => return "Internal"
        default => return "Other"
    }
}

func level_name(level : u8) : string_view {
    switch(level) {
        LEVEL_TRACE => return "trace"
        LEVEL_DEBUG => return "debug"
        LEVEL_INFO => return "info"
        LEVEL_WARN => return "warn"
        LEVEL_ERROR => return "error"
        default => return "debug"
    }
}

func event_kind_name(kind : u32) : string_view {
    if(kind == EV_FRAME) { return "frame" }
    if(kind == EV_ERROR) { return "error" }
    if(kind == EV_WINDOW) { return "window" }
    if(kind == EV_A11Y) { return "a11y" }
    return "log"
}

func shared_log(shared : &mut DebugShared, level : u8, code : string_view, message : string_view,
                frame : u64, has_frame : bool, node_index : u32, node_gen : u32, has_node : bool) {
    if(shared.logs.size() >= LOG_RING_CAP as size_t) {
        shared.logs.erase(0u)
        shared.log_dropped = shared.log_dropped + 1u64
    }
    shared.log_seq = shared.log_seq + 1u64
    shared.logs.push(DebugLogRecord {
        seq : shared.log_seq, ts_ms : now_ms(), level : level,
        code : dbg_copy(code), message : dbg_copy(message),
        frame : frame, has_frame : has_frame,
        node_index : node_index, node_gen : node_gen, has_node : has_node
    })
}

func shared_event(shared : &mut DebugShared, kind : u32, frame : u64, code : string_view,
                  message : string_view, node_index : u32, node_gen : u32, has_node : bool,
                  a : double, b : double, c : double, d : double, u0 : u64,
                  i0 : u32, i1 : u32, i2 : u32, flags : u32) {
    if(shared.events.size() >= EVENT_RING_CAP as size_t) {
        shared.events.erase(0u)
        shared.event_dropped = shared.event_dropped + 1u64
    }
    shared.event_seq = shared.event_seq + 1u64
    shared.events.push(DebugEventRecord {
        seq : shared.event_seq, kind : kind, frame : frame,
        code : dbg_copy(code), message : dbg_copy(message),
        node_index : node_index, node_gen : node_gen, has_node : has_node,
        a : a, b : b, c : c, d : d, u0 : u0, i0 : i0, i1 : i1, i2 : i2, flags : flags
    })
}

@direct_init
public struct DebugServer {
    internal var shared : std::Arc<std::Mutex<DebugShared>>
    internal var thread_handle : usize
    internal var discovery_path : string
    internal var running : bool
    internal var port : u16
    internal var token : string
    internal var pid : int

    @delete
    func delete(&mut self) {
        self.stop()
    }

    public func stop(&mut self) {
        if(!self.running) { return }
        self.running = false
        {
            var g = self.shared.get().lock()
            g.get().running = false
        }
        if(self.thread_handle != (0 as usize)) {
            unsafe { var _ = pthread_join(self.thread_handle, null) }
            self.thread_handle = 0 as usize
        }
        {
            var g = self.shared.get().lock()
            var addr = g.get().current
            if(addr != (0 as usize)) {
                g.get().current = 0 as usize
                unsafe { delete (addr as *mut SnapshotBox) }
            }
        }
        remove_discovery(self.discovery_path.to_view())
    }

    public func publish(&mut self, snapshot : DebugSnapshot) {
        if(!self.running) { return }
        var stats = snapshot.stats
        var damaged = stats.paint_bytes / 4u64
        var full = stats.full_repaints > 0u32
        var partial = !full && stats.paint_bytes > 0u64
        var sample = PerfSample {
            frame : snapshot.frame,
            build_us : stats.build_us, layout_us : stats.layout_us,
            paint_us : stats.paint_us, present_us : stats.present_us,
            commands : stats.commands, layout_nodes : stats.layout_nodes,
            nodes : stats.nodes, damaged_pixels : damaged,
            full_present : full, partial_present : partial
        }
        var boxp = unsafe(malloc(sizeof(SnapshotBox))) as *mut SnapshotBox
        if(boxp == null) { return }
        unsafe { new(boxp) SnapshotBox { data : snapshot, refs : 1u32 } }
        var g = self.shared.get().lock()
        var old = g.get().current
        g.get().current = boxp as usize
        if(old != (0 as usize)) {
            unsafe {
                var oldp = old as *mut SnapshotBox
                oldp.refs = oldp.refs - 1u32
                if(oldp.refs == 0u32) { delete oldp }
            }
        }
        if(g.get().perf.size() >= PERF_RING_CAP as size_t) {
            g.get().perf.erase(0u)
        }
        g.get().perf.push(sample)
        shared_log(g.get(), LEVEL_DEBUG, string_view("frame.present"), string_view("frame presented"),
            sample.frame, true, 0u32, 0u32, false)
        var flags : u32 = 0u32
        if(full) { flags = flags | 1u32 }
        if(partial) { flags = flags | 2u32 }
        shared_event(g.get(), EV_FRAME, sample.frame, string_view("frame.present"), string_view(""),
            0u32, 0u32, false, sample.build_us, sample.layout_us, sample.paint_us, sample.present_us,
            damaged, sample.commands, sample.layout_nodes, sample.nodes, flags)
    }

    public func quit_requested(&self) : bool {
        var g = self.shared.get().lock()
        return g.get_ref().quit_requested
    }

    public func request_action(&self, index : u32) : bool {
        if(index == 0u32) { return false }
        var g = self.shared.get().lock()
        g.get().pending_action_index = index
        g.get().pending_action_serial = g.get_ref().pending_action_serial + 1u64
        return true
    }

    public func take_action(&self) : Option<u32> {
        var g = self.shared.get().lock()
        if(g.get_ref().pending_action_serial == g.get_ref().last_action_serial) {
            return Option.None<u32>()
        }
        g.get().last_action_serial = g.get_ref().pending_action_serial
        return Option.Some<u32>(g.get_ref().pending_action_index)
    }

    public func action_done(&self) {
        var g = self.shared.get().lock()
        g.get().actions_dispatched = g.get_ref().actions_dispatched + 1u64
    }

    public func actions_dispatched(&self) : u64 {
        var g = self.shared.get().lock()
        return g.get_ref().actions_dispatched
    }

    // ---------------------------------------------------------------------
    // P5.6 host-side structured events. Called on the UI thread only; each
    // call takes the shared mutex briefly and appends to bounded rings.
    // ---------------------------------------------------------------------

    public func note_error(&self, code : string_view, message : string_view,
                           frame : u64, node_index : u32, node_gen : u32) {
        if(!self.running) { return }
        var g = self.shared.get().lock()
        shared_log(g.get(), LEVEL_ERROR, code, message, frame, true, node_index, node_gen, node_index != 0u32)
        shared_event(g.get(), EV_ERROR, frame, code, message, node_index, node_gen, node_index != 0u32,
            0.0, 0.0, 0.0, 0.0, 0u64, 0u32, 0u32, 0u32, 0u32)
    }

    public func note_window(&self, code : string_view, message : string_view, frame : u64) {
        if(!self.running) { return }
        var g = self.shared.get().lock()
        shared_log(g.get(), LEVEL_INFO, code, message, frame, true, 0u32, 0u32, false)
        shared_event(g.get(), EV_WINDOW, frame, code, message, 0u32, 0u32, false,
            0.0, 0.0, 0.0, 0.0, 0u64, 0u32, 0u32, 0u32, 0u32)
    }

    public func note_a11y(&self, code : string_view, message : string_view, frame : u64,
                          mirrored : u32, total : u32) {
        if(!self.running) { return }
        var g = self.shared.get().lock()
        shared_log(g.get(), LEVEL_DEBUG, code, message, frame, true, 0u32, 0u32, false)
        shared_event(g.get(), EV_A11Y, frame, code, message, 0u32, 0u32, false,
            0.0, 0.0, 0.0, 0.0, 0u64, mirrored, total, 0u32, 0u32)
    }

    public func note_log(&self, level : u8, code : string_view, message : string_view, frame : u64) {
        if(!self.running) { return }
        var g = self.shared.get().lock()
        shared_log(g.get(), level, code, message, frame, true, 0u32, 0u32, false)
        shared_event(g.get(), EV_LOG, frame, code, message, 0u32, 0u32, false,
            0.0, 0.0, 0.0, 0.0, 0u64, level as u32, 0u32, 0u32, 0u32)
    }

    public func note_debug(&self, code : string_view, message : string_view, frame : u64) {
        if(!self.running) { return }
        var g = self.shared.get().lock()
        shared_log(g.get(), LEVEL_INFO, code, message, frame, frame != 0u64, 0u32, 0u32, false)
        shared_event(g.get(), EV_LOG, frame, code, message, 0u32, 0u32, false,
            0.0, 0.0, 0.0, 0.0, 0u64, LEVEL_INFO as u32, 0u32, 0u32, 0u32)
    }

    public func bound_port(&self) : u16 { return self.port }
    public func auth_token(&self) : string_view { return self.token.to_view() }
    public func discovery_file(&self) : string_view { return self.discovery_path.to_view() }
}

@direct_init
struct ServerContext {
    var shared : std::Arc<std::Mutex<DebugShared>>
    var listen_fd : usize
    var token : string
    var pid : int
    var port : u16
}

if(def.windows) {
    @extern public unsafe func GetCurrentProcessId() : u32
} else {
    @extern public unsafe func getpid() : int
    @extern public unsafe func pthread_create(thread_out:*usize,attr:*void,start_routine:*void,arg:*void):int
    @extern public unsafe func pthread_join(thread : usize, retval : *mut *void) : int
    @extern public unsafe func chmod(path : *char, mode : u32) : int
}

func current_pid() : int {
    comptime if(def.windows) {
        return unsafe(GetCurrentProcessId()) as int
    } else {
        return unsafe(getpid())
    }
}

func now_ms() : i64 {
    return std::chrono::SystemTime.now().as_unix_epoch_nanos() / 1000000i64
}

func random_token() : Result<string, UiError> {
    var bytes = zeroed<[16]u8>()
    var rc = unsafe(osrand.raw::random_fill(&raw mut bytes[0], 16u))
    if(rc < 0) {
        return Result.Err<string,UiError>(UiError.make(ErrorCode.Io, "debug token entropy unavailable"))
    }
    var out = string()
    var i : size_t = 0u
    while(i < 16u) {
        var b = unsafe(bytes[i])
        out.append(hex_digit(b >> 4u8))
        out.append(hex_digit(b & 15u8))
        i = i + 1u
    }
    return Result.Ok<string,UiError>(out)
}

func runtime_dir() : string {
    var out = string()
    var key = string_view("XDG_RUNTIME_DIR")
    var got = std::get_env(&key)
    switch(got) {
        Some(v) => { if(v.size() > 0u) { out.append_string(&v) } }
        None() => { }
    }
    if(out.size() == 0u) { out.append_view(&string_view("/tmp")) }
    return out
}

func discovery_path_for(pid : int) : string {
    var dir = runtime_dir()
    var out = string()
    out.append_string(&dir)
    var last = dir.size()
    if(last > 0u && (unsafe(dir.data()[last - 1u]) as u8) != 47u8) {
        out.append('/')
    }
    out.append_view(&string_view("chemical-ui-"))
    out.append_integer(pid as bigint)
    out.append_view(&string_view(".json"))
    return out
}

func remove_discovery(discovery : string_view) {
    var writable = dbg_copy(discovery)
    var pb = path::PathBuf.from(writable.to_view())
    var _ = fs::remove_file(&pb.as_path())
}

func write_discovery(discovery : string_view, pid : int, port : u16, token : string_view) : Result<std::Unit,UiError> {
    var body = string()
    body.append_view(&string_view("{\"pid\":"))
    body.append_integer(pid as bigint)
    body.append_view(&string_view(",\"port\":"))
    body.append_uinteger(port as ubigint)
    body.append_view(&string_view(",\"token\":"))
    json_escape(&mut body, token)
    body.append_view(&string_view(",\"protocol\":"))
    json_escape(&mut body, protocol_name())
    body.append_view(&string_view(",\"protocol_version\":"))
    body.append_uinteger(PROTOCOL_VERSION as ubigint)
    body.append_view(&string_view(",\"started_ms\":"))
    body.append_integer(now_ms() as bigint)
    body.append_view(&string_view("}\n"))
    var writable = dbg_copy(discovery)
    var pb = path::PathBuf.from(writable.to_view())
    var w = fs::write(&pb.as_path(), body.as_bytes())
    if(w is Result.Err) {
        return Result.Err<std::Unit,UiError>(UiError.make(ErrorCode.Io, "debug discovery write failed"))
    }
    comptime if(!def.windows) {
        var made = std::cstring_make(std::str.make_view(writable.to_view()))
        switch(made) {
            Ok(cs) => { unsafe { var _ = chmod(unsafe(cs.as_ptr()), 384u) } }
            Err(e) => { }
        }
    }
    return Result.Ok<std::Unit,UiError>(std::Unit{})
}

func server_running(ctx : &ServerContext) : bool {
    var g = ctx.shared.get().lock()
    return g.get_ref().running
}

func server_request_action(ctx : &ServerContext, index : u32) : bool {
    if(index == 0u32) { return false }
    var g = ctx.shared.get().lock()
    g.get().pending_action_index = index
    g.get().pending_action_serial = g.get_ref().pending_action_serial + 1u64
    return true
}

func server_actions_dispatched(ctx : &ServerContext) : u64 {
    var g = ctx.shared.get().lock()
    return g.get_ref().actions_dispatched
}

func acquire_snapshot(ctx : &ServerContext) : *mut SnapshotBox {
    var g = ctx.shared.get().lock()
    var addr = g.get().current
    if(addr == (0 as usize)) { return null }
    unsafe {
        var boxp = addr as *mut SnapshotBox
        boxp.refs = boxp.refs + 1u32
        return boxp
    }
}

func release_snapshot(ctx : &ServerContext, boxp : *mut SnapshotBox) {
    if(boxp == null) { return }
    var g = ctx.shared.get().lock()
    unsafe {
        boxp.refs = boxp.refs - 1u32
        if(boxp.refs == 0u32 && (g.get().current as *mut SnapshotBox) != boxp) {
            delete boxp
        }
    }
}

func request_quit(ctx : &ServerContext) {
    var g = ctx.shared.get().lock()
    g.get().quit_requested = true
}

func write_out(fd : usize, text : string_view) : bool {
    var n = unsafe(net::raw::send_all(fd, text.data(), text.size() as int))
    return n >= 0
}

func write_error(fd : usize, id_raw : string_view, code : int,
                 message : string_view, ui_code : string_view, detail : string_view) {
    var out = string()
    out.append_view(&string_view("{\"jsonrpc\":\"2.0\",\"id\":"))
    out.append_view(&id_raw)
    out.append_view(&string_view(",\"error\":{\"code\":"))
    out.append_integer(code as bigint)
    out.append_view(&string_view(",\"message\":"))
    json_escape(&mut out, message)
    out.append_view(&string_view(",\"data\":{\"ui_code\":"))
    json_escape(&mut out, ui_code)
    out.append_view(&string_view(",\"detail\":"))
    json_escape(&mut out, detail)
    out.append_view(&string_view("}}}\n"))
    var _ = write_out(fd, out.to_view())
}

func write_result(fd : usize, id_raw : string_view, result : string_view) {
    var out = string()
    out.append_view(&string_view("{\"jsonrpc\":\"2.0\",\"id\":"))
    out.append_view(&id_raw)
    out.append_view(&string_view(",\"result\":"))
    out.append_view(&result)
    out.append_view(&string_view("}\n"))
    var _ = write_out(fd, out.to_view())
}

func make_hello(snap : &DebugSnapshot) : string {
    var out = string()
    out.append_view(&string_view("{\"protocol\":"))
    json_escape(&mut out, protocol_name())
    out.append_view(&string_view(",\"protocol_version\":"))
    out.append_uinteger(PROTOCOL_VERSION as ubigint)
    out.append_view(&string_view(",\"pid\":"))
    out.append_integer(current_pid() as bigint)
    out.append_view(&string_view(",\"backend\":"))
    json_escape(&mut out, snap.host.backend.to_view())
    out.append_view(&string_view(",\"frame\":"))
    out.append_uinteger(snap.frame as ubigint)
    out.append_view(&string_view(",\"capabilities\":"))
    json_caps(&mut out, snap.host.caps)
    out.append('}')
    return out
}

func make_app_info(snap : &DebugSnapshot) : string {
    var out = string()
    out.append_view(&string_view("{\"host\":"))
    json_host(&mut out, &snap.host)
    out.append_view(&string_view(",\"viewport\":"))
    json_size(&mut out, snap.viewport)
    out.append_view(&string_view(",\"scale\":"))
    out.append_float(snap.scale, 3)
    out.append_view(&string_view(",\"frame\":"))
    out.append_uinteger(snap.frame as ubigint)
    out.append_view(&string_view(",\"frame_count\":"))
    out.append_uinteger(snap.frame_count as ubigint)
    out.append_view(&string_view(",\"focus\":"))
    var fi = snapshot_focus_id(snap)
    if(fi < 0) {
        out.append_view(&string_view("null"))
    } else {
        unsafe {
            var fn = snap.nodes.get_ptr(fi as size_t)
            json_node_id(&mut out, fn.index, fn.generation)
        }
    }
    out.append_view(&string_view(",\"window\":{\"id\":\"w1:1\",\"title\":"))
    json_escape(&mut out, snap.title.to_view())
    out.append_view(&string_view(",\"focused\":true}}"))
    return out
}

func percentile(values : &mut vector<double>, p : u32) : float {
    var n = values.size()
    if(n == 0u) { return 0.0f }
    var i : size_t = 1u
    while(i < n) {
        var v = unsafe(values.get_ptr(i)[0])
        var j = i
        while(j > 0u && unsafe(values.get_ptr(j - 1u)[0]) > v) {
            unsafe { values.get_ptr(j)[0] = values.get_ptr(j - 1u)[0] }
            j = j - 1u
        }
        unsafe { values.get_ptr(j)[0] = v }
        i = i + 1u
    }
    var idx = ((p as size_t) * (n - 1u) + 50u) / 100u
    if(idx >= n) { idx = n - 1u }
    return unsafe(values.get_ptr(idx)[0]) as float
}

func json_pct(out : &mut string, name : string_view, values : &mut vector<double>) {
    out.append_view(&string_view(",\""));
    out.append_view(&name)
    out.append_view(&string_view("\":{\"p50\":"));
    out.append_float(percentile(values, 50u32), 3)
    out.append_view(&string_view(",\"p95\":"));
    out.append_float(percentile(values, 95u32), 3)
    out.append_view(&string_view(",\"p99\":"));
    out.append_float(percentile(values, 99u32), 3)
    out.append('}')
}

func make_perf_stats(snap : &DebugSnapshot, ctx : &ServerContext, params : &vector<JsonField>,
                     ok : &mut bool) : string {
    var window : u64 = PERF_RING_CAP as u64
    var win_at = jd_find(params, string_view("window"))
    if(win_at >= 0) {
        if(!jd_u64(params, win_at, &mut window) || window == 0u64 || window > PERF_RING_CAP as u64) {
            *ok = false
            return string()
        }
    }
    var samples = vector<PerfSample>()
    {
        var g = ctx.shared.get().lock()
        var ring = &g.get().perf
        var total = ring.size()
        var take = window as size_t
        if(take > total) { take = total }
        var start = total - take
        var i = start
        while(i < total) {
            samples.push(unsafe(ring.get_ptr(i)[0]))
            i = i + 1u
        }
    }
    var render_values = vector<double>()
    var frame_values = vector<double>()
    var present_values = vector<double>()
    var layout_values = vector<double>()
    var command_values = vector<double>()
    var damage_values = vector<double>()
    var i : size_t = 0u
    while(i < samples.size()) {
        var s = unsafe(samples.get_ptr(i)[0])
        var render = s.build_us + s.layout_us + s.paint_us
        render_values.push(render)
        frame_values.push(render + s.present_us)
        present_values.push(s.present_us)
        layout_values.push(s.layout_us)
        command_values.push(s.commands as double)
        damage_values.push(s.damaged_pixels as double)
        i = i + 1u
    }
    var out = string()
    out.append_view(&string_view("{\"frame\":"))
    out.append_uinteger(snap.frame as ubigint)
    out.append_view(&string_view(",\"frame_count\":"))
    out.append_uinteger(snap.frame_count as ubigint)
    out.append_view(&string_view(",\"window\":"))
    out.append_uinteger(window)
    out.append_view(&string_view(",\"capacity\":"))
    out.append_uinteger(PERF_RING_CAP as ubigint)
    out.append_view(&string_view(",\"count\":"))
    out.append_uinteger(samples.size() as ubigint)
    out.append_view(&string_view(",\"latest\":"))
    json_frame_stats(&mut out, &snap.stats)
    out.append_view(&string_view(",\"stats\":"))
    json_frame_stats(&mut out, &snap.stats)
    out.append_view(&string_view(",\"host\":"))
    json_host(&mut out, &snap.host)
    out.append_view(&string_view(",\"summary\":{"))
    // json_pct prepends a comma; emit the first key manually.
    out.append_view(&string_view("\"frame_us\":{\"p50\":"))
    out.append_float(percentile(&mut frame_values, 50u32), 3)
    out.append_view(&string_view(",\"p95\":"))
    out.append_float(percentile(&mut frame_values, 95u32), 3)
    out.append_view(&string_view(",\"p99\":"))
    out.append_float(percentile(&mut frame_values, 99u32), 3)
    out.append('}')
    json_pct(&mut out, string_view("render_us"), &mut render_values)
    json_pct(&mut out, string_view("present_us"), &mut present_values)
    json_pct(&mut out, string_view("layout_us"), &mut layout_values)
    json_pct(&mut out, string_view("commands"), &mut command_values)
    json_pct(&mut out, string_view("damaged_pixels"), &mut damage_values)
    out.append_view(&string_view("},\"samples\":["))
    i = 0u
    while(i < samples.size()) {
        var s = unsafe(samples.get_ptr(i)[0])
        if(i > 0u) { out.append(',') }
        out.append_view(&string_view("{\"frame\":")); out.append_uinteger(s.frame as ubigint)
        out.append_view(&string_view(",\"build_us\":")); out.append_float(s.build_us as float, 3)
        out.append_view(&string_view(",\"layout_us\":")); out.append_float(s.layout_us as float, 3)
        out.append_view(&string_view(",\"paint_us\":")); out.append_float(s.paint_us as float, 3)
        out.append_view(&string_view(",\"present_us\":")); out.append_float(s.present_us as float, 3)
        out.append_view(&string_view(",\"render_us\":")); out.append_float((s.build_us + s.layout_us + s.paint_us) as float, 3)
        out.append_view(&string_view(",\"frame_us\":")); out.append_float((s.build_us + s.layout_us + s.paint_us + s.present_us) as float, 3)
        out.append_view(&string_view(",\"commands\":")); out.append_uinteger(s.commands as ubigint)
        out.append_view(&string_view(",\"layout_nodes\":")); out.append_uinteger(s.layout_nodes as ubigint)
        out.append_view(&string_view(",\"nodes\":")); out.append_uinteger(s.nodes as ubigint)
        out.append_view(&string_view(",\"damaged_pixels\":")); out.append_uinteger(s.damaged_pixels as ubigint)
        out.append_view(&string_view(",\"full_present\":")); json_bool(&mut out, s.full_present)
        out.append_view(&string_view(",\"partial_present\":")); json_bool(&mut out, s.partial_present)
        out.append('}')
        i = i + 1u
    }
    out.append_view(&string_view("]}"))
    return out
}

func make_log_tail(ctx : &ServerContext, params : &vector<JsonField>, ok : &mut bool) : string {
    var limit : u64 = LOG_DEFAULT_LIMIT as u64
    var lim_at = jd_find(params, string_view("limit"))
    if(lim_at >= 0) {
        if(!jd_u64(params, lim_at, &mut limit) || limit == 0u64 || limit > LOG_MAX_LIMIT as u64) {
            *ok = false
            return string()
        }
    }
    var since : u64 = 0u64
    var since_at = jd_find(params, string_view("since"))
    if(since_at >= 0) {
        if(!jd_u64(params, since_at, &mut since)) { *ok = false; return string() }
    }
    var out = string()
    {
        var g = ctx.shared.get().lock()
        var ring = &g.get().logs
        var matching : size_t = 0u
        var i : size_t = 0u
        while(i < ring.size()) {
            unsafe {
                var rp = ring.get_ptr(i)
                if(rp.seq > since) { matching = matching + 1u }
            }
            i = i + 1u
        }
        var have = matching
        if(have > limit as size_t) { have = limit as size_t }
        var skip = matching - have
        out.append_view(&string_view("{\"count\":"))
        out.append_uinteger(have as ubigint)
        out.append_view(&string_view(",\"capacity\":"))
        out.append_uinteger(LOG_RING_CAP as ubigint)
        out.append_view(&string_view(",\"dropped\":"))
        out.append_uinteger(g.get_ref().log_dropped as ubigint)
        out.append_view(&string_view(",\"latest_seq\":"))
        out.append_uinteger(g.get_ref().log_seq as ubigint)
        out.append_view(&string_view(",\"records\":["))
        var first = true
        i = 0u
        while(i < ring.size()) {
            unsafe {
                var rp = ring.get_ptr(i)
                if(rp.seq > since) {
                    if(skip > 0u) {
                        skip = skip - 1u
                    } else {
                        if(!first) { out.append(',') }
                        first = false
                        out.append_view(&string_view("{\"seq\":")); out.append_uinteger(rp.seq as ubigint)
                        out.append_view(&string_view(",\"ts_ms\":")); out.append_integer(rp.ts_ms as bigint)
                        out.append_view(&string_view(",\"level\":")); json_escape(&mut out, level_name(rp.level))
                        out.append_view(&string_view(",\"code\":")); json_escape(&mut out, rp.code.to_view())
                        out.append_view(&string_view(",\"message\":")); json_escape(&mut out, rp.message.to_view())
                        if(rp.has_frame) {
                            out.append_view(&string_view(",\"frame\":")); out.append_uinteger(rp.frame as ubigint)
                        }
                        if(rp.has_node) {
                            out.append_view(&string_view(",\"node\":"))
                            json_node_id(&mut out, rp.node_index, rp.node_gen)
                        }
                        out.append('}')
                    }
                }
            }
            i = i + 1u
        }
        out.append_view(&string_view("]}"))
    }
    return out
}

func make_find(snap : &DebugSnapshot, params : &vector<JsonField>, ok : &mut bool) : string {
    var role_text = string()
    var name_text = string()
    var label_text = string()
    var test_text = string()
    var has_role = jd_string(params, jd_find(params, string_view("role")), &mut role_text)
    var has_name = jd_string(params, jd_find(params, string_view("name")), &mut name_text)
    var has_label = jd_string(params, jd_find(params, string_view("label")), &mut label_text)
    var has_test = jd_string(params, jd_find(params, string_view("test_id")), &mut test_text)
    if(!has_role && !has_name && !has_label && !has_test) {
        *ok = false
        return string()
    }
    var test_view = test_text.to_view()
    var role_view = role_text.to_view()
    var name_view = name_text.to_view()
    var label_view = label_text.to_view()
    var out = string()
    out.append_view(&string_view("{\"count\":"))
    var count : u32 = 0u32
    var i : size_t = 0u
    var body = string()
    while(i < snap.nodes.size()) {
        unsafe {
            var n = snap.nodes.get_ptr(i)
            var ok_match = true
            if(has_role && !role_matches(n.role, role_view)) { ok_match = false }
            if(has_name && !contains_ci(n.label.to_view(), name_view)) { ok_match = false }
            if(has_label && !contains_ci(n.label.to_view(), label_view)) { ok_match = false }
            if(has_test && !n.test_id.to_view().equals(&test_view)) { ok_match = false }
            if(ok_match) {
                if(count > 0u32) { body.append(',') }
                json_node_min(&mut body, &*n)
                count = count + 1u32
            }
        }
        i = i + 1u
    }
    out.append_uinteger(count as ubigint)
    out.append_view(&string_view(",\"nodes\":["))
    out.append_view(&body.to_view())
    out.append_view(&string_view("]}"))
    return out
}

func make_inspect(snap : &DebugSnapshot, params : &vector<JsonField>, ok : &mut bool) : string {
    var id_text = string()
    if(!jd_string(params, jd_find(params, string_view("node_id")), &mut id_text)) {
        *ok = false
        return string()
    }
    var nref = parse_node_id(id_text.to_view())
    var idx = -1i32
    if(nref.valid) { idx = snapshot_find_index(snap, nref.index, nref.generation) }
    if(idx < 0) {
        *ok = false
        return string()
    }
    unsafe {
        var n = snap.nodes.get_ptr(idx as size_t)
        var out = string()
        json_node_full(&mut out, &*n)
        // Replace the closing brace with parent/children fields.
        if(out.size() > 0u) {
            out.resize(out.size() - 1u)
        }
        out.append_view(&string_view(",\"parent_id\":"))
        if(n.parent < 0) {
            out.append_view(&string_view("null"))
        } else {
            var pi = n.parent as size_t
            if(pi < snap.nodes.size()) {
                var pn = snap.nodes.get_ptr(pi)
                json_node_id(&mut out, pn.index, pn.generation)
            } else {
                out.append_view(&string_view("null"))
            }
        }
        out.append_view(&string_view(",\"children\":["))
        var first = true
        var i : size_t = 0u
        while(i < snap.nodes.size()) {
            var c = snap.nodes.get_ptr(i)
            if(c.parent == idx as i32) {
                if(!first) { out.append(',') }
                first = false
                json_node_id(&mut out, c.index, c.generation)
            }
            i = i + 1u
        }
        out.append_view(&string_view("]}"))
        return out
    }
}

@direct_init
struct EventSubscription {
    var active : bool
    var mask : u32
    var next_seq : u64
    var delivered : u64
}

func event_notification(e : &DebugEventRecord, out : &mut string) {
    out.append_view(&string_view("{\"jsonrpc\":\"2.0\",\"method\":\"events.event\",\"params\":{\"seq\":"))
    out.append_uinteger(e.seq as ubigint)
    out.append_view(&string_view(",\"kind\":"))
    json_escape(out, event_kind_name(e.kind))
    out.append_view(&string_view(",\"frame\":"))
    out.append_uinteger(e.frame as ubigint)
    if(e.code.size() > 0u) {
        out.append_view(&string_view(",\"code\":"))
        json_escape(out, e.code.to_view())
    }
    if(e.message.size() > 0u) {
        out.append_view(&string_view(",\"message\":"))
        json_escape(out, e.message.to_view())
    }
    if(e.has_node) {
        out.append_view(&string_view(",\"node\":"))
        json_node_id(out, e.node_index, e.node_gen)
    }
    if(e.kind == EV_FRAME) {
        out.append_view(&string_view(",\"build_us\":")); out.append_float(e.a as float, 3)
        out.append_view(&string_view(",\"layout_us\":")); out.append_float(e.b as float, 3)
        out.append_view(&string_view(",\"paint_us\":")); out.append_float(e.c as float, 3)
        out.append_view(&string_view(",\"present_us\":")); out.append_float(e.d as float, 3)
        out.append_view(&string_view(",\"render_us\":")); out.append_float((e.a + e.b + e.c) as float, 3)
        out.append_view(&string_view(",\"frame_us\":")); out.append_float((e.a + e.b + e.c + e.d) as float, 3)
        out.append_view(&string_view(",\"commands\":")); out.append_uinteger(e.i0 as ubigint)
        out.append_view(&string_view(",\"layout_nodes\":")); out.append_uinteger(e.i1 as ubigint)
        out.append_view(&string_view(",\"nodes\":")); out.append_uinteger(e.i2 as ubigint)
        out.append_view(&string_view(",\"damaged_pixels\":")); out.append_uinteger(e.u0 as ubigint)
        out.append_view(&string_view(",\"full_present\":")); json_bool(out, (e.flags & 1u32) != 0u32)
        out.append_view(&string_view(",\"partial_present\":")); json_bool(out, (e.flags & 2u32) != 0u32)
    } else if(e.kind == EV_A11Y) {
        out.append_view(&string_view(",\"mirrored\":")); out.append_uinteger(e.i0 as ubigint)
        out.append_view(&string_view(",\"total\":")); out.append_uinteger(e.i1 as ubigint)
    } else if(e.kind == EV_LOG) {
        out.append_view(&string_view(",\"level\":"))
        json_escape(out, level_name(e.i0 as u8))
    }
    out.append_view(&string_view("}}\n"))
}

// Send pending matching events. Called only from the server socket thread so
// a slow client can never block the GTK loop. Returns false on a broken socket.
func flush_events(ctx : &ServerContext, sub : &mut EventSubscription, fd : usize) : bool {
    if(!sub.active) { return true }
    var out = string()
    var wrote_gap = false
    {
        var g = ctx.shared.get().lock()
        var ring = &g.get().events
        var i : size_t = 0u
        while(i < ring.size()) {
            unsafe {
                var ep = ring.get_ptr(i)
                if(ep.seq < sub.next_seq) {
                    i = i + 1u
                } else {
                    if(ep.seq > sub.next_seq && !wrote_gap) {
                        var missing = ep.seq - sub.next_seq
                        out.append_view(&string_view("{\"jsonrpc\":\"2.0\",\"method\":\"events.dropped\",\"params\":{\"count\":"))
                        out.append_uinteger(missing as ubigint)
                        out.append_view(&string_view(",\"next_seq\":"))
                        out.append_uinteger(ep.seq as ubigint)
                        out.append_view(&string_view("}}\n"))
                        wrote_gap = true
                    }
                    sub.next_seq = ep.seq + 1u64
                    if((ep.kind & sub.mask) != 0u32) {
                        event_notification(&*ep, &mut out)
                        sub.delivered = sub.delivered + 1u64
                    }
                    i = i + 1u
                }
            }
        }
    }
    if(out.size() == 0u) { return true }
    return write_out(fd, out.to_view())
}

func handle_request(ctx : &ServerContext, line : string_view, fd : usize,
                    sub : &mut EventSubscription) : bool {
    var fields = vector<JsonField>()
    if(!jd_parse_fields(line, &mut fields)) {
        write_error(fd, string_view("null"), ERR_PARSE, string_view("parse error"),
                    string_view("ParseError"), string_view("request is not valid JSON"))
        return false
    }
    var id_raw = string()
    var id_idx = jd_find(&fields, string_view("id"))
    if(id_idx < 0) {
        id_raw.append_view(&string_view("null"))
    } else {
        var _ = jd_raw(&fields, id_idx, &mut id_raw)
        if(id_raw.size() == 0u) { id_raw.append_view(&string_view("null")) }
    }
    var method = string()
    if(!jd_string(&fields, jd_find(&fields, string_view("method")), &mut method)) {
        write_error(fd, id_raw.to_view(), ERR_INVALID_REQUEST, string_view("invalid request"),
                    string_view("InvalidRequest"), string_view("missing method"))
        return false
    }
    var token = string()
    var token_ok = jd_string(&fields, jd_find(&fields, string_view("token")), &mut token)
    if(!token_ok || !token_equal(token.to_view(), ctx.token.to_view())) {
        write_error(fd, id_raw.to_view(), ERR_UNAUTHORIZED, string_view("unauthorized"),
                    string_view("Unauthorized"), string_view("missing or invalid token"))
        return false
    }
    var params = vector<JsonField>()
    var params_idx = jd_find(&fields, string_view("params"))
    if(params_idx >= 0) {
        var raw_text = string()
        var _ = jd_raw(&fields, params_idx, &mut raw_text)
        if(raw_text.size() > 0u && !(raw_text.to_view().equals(&string_view("null")))) {
            if(!jd_parse_fields(raw_text.to_view(), &mut params)) {
                write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                            string_view("InvalidArgument"), string_view("params must be a JSON object"))
                return false
            }
        }
    }
    var snap_box = acquire_snapshot(ctx)
    if(snap_box == null) {
        write_error(fd, id_raw.to_view(), ERR_INTERNAL, string_view("snapshot not ready"),
                    string_view("Internal"), string_view("no frame has been published yet"))
        return false
    }
    var snap = unsafe(&snap_box.data)

    if(method.to_view().equals(&string_view("hello"))) {
        var result = make_hello(snap)
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }
    if(method.to_view().equals(&string_view("app.info"))) {
        var result = make_app_info(snap)
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }
    if(method.to_view().equals(&string_view("tree.snapshot"))) {
        var result = snapshot_json(snap)
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }
    if(method.to_view().equals(&string_view("tree.find"))) {
        var ok = true
        var result = make_find(snap, &params, &mut ok)
        if(!ok) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                        string_view("InvalidArgument"), string_view("tree.find needs role, name, label or test_id"))
            return false
        }
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }
    if(method.to_view().equals(&string_view("node.inspect"))) {
        var ok = true
        var result = make_inspect(snap, &params, &mut ok)
        if(!ok) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_NOT_FOUND, string_view("node not found"),
                        string_view("NotFound"), string_view("node.inspect needs a live node_id"))
            return false
        }
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }
    if(method.to_view().equals(&string_view("perf.stats"))) {
        var ok = true
        var result = make_perf_stats(snap, ctx, &params, &mut ok)
        if(!ok) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                        string_view("InvalidArgument"), string_view("window must be 1..120"))
            return false
        }
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }
    if(method.to_view().equals(&string_view("audit.run"))) {
        var ok = true
        var result = make_audit_run(snap, &params, &mut ok)
        if(!ok) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                        string_view("InvalidArgument"), string_view("audit.run needs positive numeric targets and boolean contrast/headings"))
            return false
        }
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }
    if(method.to_view().equals(&string_view("log.tail"))) {
        var ok = true
        var result = make_log_tail(ctx, &params, &mut ok)
        if(!ok) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                        string_view("InvalidArgument"), string_view("limit must be 1..256 and since a sequence number"))
            return false
        }
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }
    if(method.to_view().equals(&string_view("events.subscribe"))) {
        var mask : u32 = EV_ALL
        if(!jd_kinds(&params, &mut mask)) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                        string_view("InvalidArgument"), string_view("kinds must be a non-empty array of frame|error|window|a11y|log"))
            return false
        }
        var head : u64 = 0u64
        {
            var g = ctx.shared.get().lock()
            head = g.get_ref().event_seq
        }
        sub.active = true
        sub.mask = mask
        sub.next_seq = head
        if(head == 0u64) { sub.next_seq = 1u64 }
        sub.delivered = 0u64
        var result = string()
        result.append_view(&string_view("{\"subscribed\":true,\"kinds\":"))
        kinds_json(&mut result, mask)
        result.append_view(&string_view(",\"since\":"))
        result.append_uinteger(sub.next_seq as ubigint)
        result.append('}')
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }
    if(method.to_view().equals(&string_view("events.unsubscribe")) ||
       method.to_view().equals(&string_view("events.close"))) {
        var was = sub.active
        var delivered = sub.delivered
        sub.active = false
        var result = string()
        result.append_view(&string_view("{\"subscribed\":false,\"was_subscribed\":"))
        json_bool(&mut result, was)
        result.append_view(&string_view(",\"delivered\":"))
        result.append_uinteger(delivered as ubigint)
        result.append('}')
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }
    if(method.to_view().equals(&string_view("action.invoke"))) {
        var id_text = string()
        var id_at = jd_find(&params, string_view("node_id"))
        if(id_at < 0) { id_at = jd_find(&params, string_view("id")) }
        var _ = jd_string(&params, id_at, &mut id_text)
        var nref = parse_node_id(id_text.to_view())
        var idx = -1i32
        if(nref.valid) { idx = snapshot_find_index(snap, nref.index, nref.generation) }
        if(idx < 0) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_NOT_FOUND, string_view("node not found"),
                        string_view("NotFound"), string_view("action.invoke needs a live node_id"))
            return false
        }
        var n = unsafe(&*snap.nodes.get_ptr(idx as size_t))
        if((n.actions & ACT_PRESS) == 0u32) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_UNSUPPORTED, string_view("unsupported"),
                        string_view("Unsupported"), string_view("node has no press action"))
            return false
        }
        if(!server_request_action(ctx, n.index)) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                        string_view("InvalidArgument"), string_view("action.invoke needs a nonzero node index"))
            return false
        }
        var result = string()
        result.append_view(&string_view("{\"queued\":true,\"id\":"))
        json_node_id(&mut result, n.index, n.generation)
        result.append('}')
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }
    if(method.to_view().equals(&string_view("node.highlight"))) {
        release_snapshot(ctx, snap_box)
        write_error(fd, id_raw.to_view(), ERR_UNSUPPORTED, string_view("unsupported"),
                    string_view("Unsupported"), string_view("node.highlight is not wired on this host"))
        return false
    }
    if(method.to_view().equals(&string_view("shutdown"))) {
        var result = dbg_copy(string_view("{}"))
        write_result(fd, id_raw.to_view(), result.to_view())
        return true
    }
    release_snapshot(ctx, snap_box)
    write_error(fd, id_raw.to_view(), ERR_METHOD_NOT_FOUND, string_view("method not found"),
                string_view("MethodNotFound"), string_view("unknown debug method"))
    return false
}

func serve_client(ctx : &ServerContext, fd : usize) {
    net::raw::set_recv_timeout(fd, 0 as long, (READ_TIMEOUT_MS * 1000u) as long)
    var line = string()
    var too_long = false
    var one : [1]u8
    var sub = EventSubscription { active : false, mask : EV_ALL, next_seq : 1u64, delivered : 0u64 }
    while(true) {
        if(!server_running(ctx)) { return }
        if(!flush_events(ctx, &mut sub, fd)) { return }
        var n = unsafe(net::raw::recv_all(fd, &raw mut one[0], 1u))
        if(n < 0) {
            if(!server_running(ctx)) { return }
            // Read timeout: loop so shutdown/subscriptions can make progress.
            continue
        }
        if(n == 0) { return }
        var c = one[0]
        if(c == 10u8) {
            if(too_long) {
                write_error(fd, string_view("null"), ERR_TOO_LARGE, string_view("request too large"),
                            string_view("ResourceExhausted"), string_view("line exceeds 1 MiB"))
                line.clear()
                too_long = false
                continue
            }
            if(line.size() > 0u) {
                var quit = handle_request(ctx, line.to_view(), fd, &mut sub)
                line.clear()
                if(quit) {
                    request_quit(ctx)
                    return
                }
            } else {
                line.clear()
            }
        } else if(c != 13u8) {
            if(line.size() >= MAX_LINE_BYTES) {
                too_long = true
            } else {
                line.append(c as char)
            }
        }
    }
}

func server_loop(ctx : &mut ServerContext) {
    while(server_running(ctx)) {
        var accepted = net::raw::accept_socket(ctx.listen_fd)
        if(accepted == 0u) {
            std::concurrent.sleep_ms(5u)
            continue
        }
        net::raw::set_blocking(accepted)
        serve_client(ctx, accepted)
        net::raw::close_socket(accepted)
    }
    net::raw::close_socket(ctx.listen_fd)
    ctx.listen_fd = 0u
}

@retained
func server_entry(arg : *void) : *void {
    unsafe {
        var ctxp = arg as *mut ServerContext
        if(ctxp == null) { return null }
        server_loop(&mut *ctxp)
        delete ctxp
    }
    return null
}

public func start(port : u16, host : HostInfo, out : &mut *mut DebugServer) : Result<std::Unit, UiError> {
    comptime if(def.windows) {
        return Result.Err<std::Unit,UiError>(UiError.make(ErrorCode.Unsupported, "debug server is POSIX-only in P5.1"))
    }
    if(port == 0u) {
        return Result.Err<std::Unit,UiError>(UiError.make(ErrorCode.InvalidArgument, "debug port is zero"))
    }
    var listen_fd = unsafe(net::raw::try_listen_addr("127.0.0.1\0" as *char, port as uint))
    if(listen_fd == 0u) {
        return Result.Err<std::Unit,UiError>(UiError.make(ErrorCode.Io, "debug bind failed"))
    }
    net::raw::set_nonblocking(listen_fd)
    var actual_port = port
    var token = string()
    var env_token = std::get_env(&string_view("CHEMICAL_UI_DEBUG_TOKEN"))
    switch(env_token) {
        Some(env_value) => {
            if(env_value.size() > 0u) { token.append_string(&env_value) }
        }
        None() => { }
    }
    if(token.size() == 0u) {
        var generated = random_token()
        switch(generated) {
            Ok(tok) => { token.append_string(&tok) }
            Err(e) => {
                net::raw::close_socket(listen_fd)
                return Result.Err<std::Unit,UiError>(UiError.make(ErrorCode.Io, "debug token generation failed"))
            }
        }
    }
    var pid = current_pid()
    var path = discovery_path_for(pid)
    var wrote = write_discovery(path.to_view(), pid, actual_port, token.to_view())
    if(wrote is Result.Err) {
        net::raw::close_socket(listen_fd)
        return Result.Err<std::Unit,UiError>(UiError.make(ErrorCode.Io, "debug discovery write failed"))
    }
    var shared = std::arc(std::new_mutex(DebugShared {
        current : (0 as usize),
        running : true,
        quit_requested : false,
        pending_action_index : 0u32,
        pending_action_serial : 0u64,
        last_action_serial : 0u64,
        actions_dispatched : 0u64,
        perf : vector<PerfSample>(),
        logs : vector<DebugLogRecord>(),
        events : vector<DebugEventRecord>(),
        log_seq : 0u64,
        event_seq : 0u64,
        log_dropped : 0u64,
        event_dropped : 0u64
    }))
    var server_shared = shared.clone()
    var own_token = token.copy()
    var own_path = path.copy()
    var ctxp = unsafe(malloc(sizeof(ServerContext))) as *mut ServerContext
    if(ctxp == null) {
        net::raw::close_socket(listen_fd)
        remove_discovery(path.to_view())
        return Result.Err<std::Unit,UiError>(UiError.make(ErrorCode.OutOfMemory, "debug server context allocation failed"))
    }
    unsafe {
        new(ctxp) ServerContext {
            shared : server_shared,
            listen_fd : listen_fd,
            token : token,
            pid : pid,
            port : actual_port
        }
    }
    var handle : usize = 0 as usize
    var rc = unsafe(pthread_create(&raw mut handle, null, server_entry as *mut void, ctxp as *void))
    if(rc != 0) {
        net::raw::close_socket(listen_fd)
        unsafe { delete ctxp }
        remove_discovery(path.to_view())
        return Result.Err<std::Unit,UiError>(UiError.make(ErrorCode.Platform, "debug server thread start failed"))
    }
    var serverp = unsafe(malloc(sizeof(DebugServer))) as *mut DebugServer
    if(serverp == null) {
        {
            var g = shared.get().lock()
            g.get().running = false
        }
        unsafe { var _ = pthread_join(handle, null) }
        remove_discovery(own_path.to_view())
        return Result.Err<std::Unit,UiError>(UiError.make(ErrorCode.OutOfMemory, "debug server allocation failed"))
    }
    unsafe {
        new(serverp) DebugServer {
            shared : shared,
            thread_handle : handle,
            discovery_path : own_path,
            running : true,
            port : actual_port,
            token : own_token,
            pid : pid
        }
    }
    unsafe { serverp.note_debug(string_view("debug.started"), string_view("debug server started"), 0u64) }
    *out = serverp
    return Result.Ok<std::Unit,UiError>(std::Unit{})
}

} // namespace ui_debug
