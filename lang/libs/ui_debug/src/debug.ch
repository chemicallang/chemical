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

@direct_init
public struct DebugNode {
    var index : u32
    var generation : u32
    var key_tag : u64
    var key_id : u64
    var parent : i32
    var depth : u32
    var role : Role
    var label : string
    var description : string
    var value : string
    var test_id : string
    var bounds : Rect
    var device_bounds : Rect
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
            key_tag : n.key.tag(),
            key_id : n.key.id(),
            parent : n.parent,
            depth : n.depth,
            role : n.semantics.role,
            label : dbg_copy(n.semantics.label),
            description : dbg_copy(n.semantics.description),
            value : dbg_copy(n.semantics.value),
            test_id : dbg_copy(n.test_id),
            bounds : n.bounds,
            device_bounds : n.device_bounds,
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
            scroll_y : n.scroll_offset.y
        })
        i = i + 1u
    }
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
    out.append_view(&string_view(",\"test_id\":"))
    json_escape(out, n.test_id.to_view())
    out.append_view(&string_view(",\"bounds\":"))
    json_rect(out, n.bounds)
    out.append_view(&string_view(",\"device_bounds\":"))
    json_rect(out, n.device_bounds)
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
    out.append_view(&string_view("}}"))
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

func make_perf_stats(snap : &DebugSnapshot) : string {
    var out = string()
    out.append_view(&string_view("{\"frame\":"))
    out.append_uinteger(snap.frame as ubigint)
    out.append_view(&string_view(",\"frame_count\":"))
    out.append_uinteger(snap.frame_count as ubigint)
    out.append_view(&string_view(",\"stats\":"))
    json_frame_stats(&mut out, &snap.stats)
    out.append_view(&string_view(",\"host\":"))
    json_host(&mut out, &snap.host)
    out.append('}')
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

func handle_request(ctx : &ServerContext, line : string_view, fd : usize) : bool {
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
        var result = make_perf_stats(snap)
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
    while(true) {
        if(!server_running(ctx)) { return }
        var n = unsafe(net::raw::recv_all(fd, &raw mut one[0], 1u))
        if(n < 0) {
            if(!server_running(ctx)) { return }
            // Read timeout: loop so shutdown can stop an idle client.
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
                var quit = handle_request(ctx, line.to_view(), fd)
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
        actions_dispatched : 0u64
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
    *out = serverp
    return Result.Ok<std::Unit,UiError>(std::Unit{})
}

} // namespace ui_debug
