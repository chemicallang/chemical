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
// POSIX file creation for the discovery file and capture output: create with
// 0600 (never chmod-after) and reject a symlink at the final component. The
// O_NOFOLLOW value is architecture-specific: x86 uses 0o400000; the
// asm-generic arches (arm/aarch64/riscv) use 0o100000.
const O_NOFOLLOW_X86 : int = 0o400000
const O_NOFOLLOW_ASM_GENERIC : int = 0o100000
const O_EXCL_FLAG : int = 0o200
const PATH_MAX_CHARS : size_t = 4096u
// Windows path/file flags used by discovery/capture confinement (pure
// Chemical; no C shim). Backed by kernel32 through the cstd/fs declarations.
const WIN_PATH_MAX_CHARS : size_t = 4096u
const WIN_FILE_FLAG_BACKUP_SEMANTICS : u32 = 0x02000000u32
const WIN_FILE_FLAG_OPEN_REPARSE_POINT : u32 = 0x00200000u32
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
const ERR_NOT_READY : int = -32006
const ERR_BUSY : int = -32007
const ERR_INTERNAL : int = -32603

// P5.3 overlay layers. The values are the protocol bit mask.
const OV_BOXES : u32 = 1u32
const OV_LAYOUT : u32 = 2u32
const OV_TEXT : u32 = 4u32
const OV_FOCUS : u32 = 8u32
const OV_DAMAGE : u32 = 16u32
const OV_FPS : u32 = 32u32
const OV_SEMANTICS : u32 = 64u32
const OV_ALL : u32 = 127u32
// P5.5 live inspector layers. These are intentionally separate from the P5.3
// screenshot overlay mask (`OV_ALL` stays 127 so the screenshot contract does
// not change); the inspector mask is read by the host and composited into the
// real frame before present.
const OV_KEYS : u32 = 128u32
const OV_TOKENS : u32 = 256u32
const OV_CLIP : u32 = 512u32
const OV_PANEL : u32 = 1024u32
const OV_INSPECTOR_ALL : u32 = 2047u32
const INSPECTOR_LOG_LINES : u32 = 3u32
const INSPECTOR_FPS_SAMPLES : u32 = 60u32
// Per-layer draw caps. The full semantics/layout arrays remain available to
// the protocol; these only bound the live overlay's per-frame pixel work.
const INSPECTOR_NODE_CAP : u32 = 2048u32
const INSPECTOR_ID_CAP : u32 = 512u32

// P5.1 node.highlight. A request is resolved against the published snapshot,
// queued to the UI thread, and drawn into the real ColorBuffer before present.
// The duration is bounded so an agent cannot pin a live overlay indefinitely.
const HIGHLIGHT_DEFAULT_MS : u32 = 1500u32
const HIGHLIGHT_MIN_MS : u32 = 1u32
const HIGHLIGHT_MAX_MS : u32 = 60000u32
const HIGHLIGHT_WAIT_MS : u64 = 1500u64
const HIGHLIGHT_LAYER_OUTLINE : u32 = 1u32
const HIGHLIGHT_LAYER_FILL : u32 = 2u32
const HIGHLIGHT_LAYER_BOTH : u32 = 3u32
const HL_QUEUED : u32 = 0u32
const HL_APPLIED : u32 = 1u32
const HL_EXPIRED : u32 = 2u32
const HL_NOT_FOUND : u32 = 3u32
const HL_CLEARED : u32 = 4u32
const COMPONENT_STACK_MAX : u32 = 32u32

// P5.7 state snapshot/restore. The request payload is bounded and the UI
// thread owns all live-state reads/writes.
const STATE_WAIT_MS : u64 = 3000u64
const STATE_MAX_BYTES : size_t = 1048576u
const STATE_ST_PENDING : u32 = 0u32
const STATE_ST_OK : u32 = 1u32
const STATE_ST_NOT_FOUND : u32 = 2u32
const STATE_ST_INVALID : u32 = 3u32
const STATE_ST_UNSUPPORTED : u32 = 4u32
const STATE_ST_INTERNAL : u32 = 5u32
const STATE_MAX_SCROLL : double = 10000000.0
const STATE_MAX_WINDOWS : u32 = 16u32
const STATE_MAX_TEXTS : u32 = 64u32
const STATE_MAX_TITLE : size_t = 1024u
const STATE_MAX_APP : size_t = 262144u

// P5.4c window-targeted RPCs. The server validates a stable WindowId against
// the published host registry; the UI thread re-checks it before touching live
// state. `window.open` is typed Unsupported because only the app can supply a
// WindowSpec/content for a new toplevel.
const WIN_CMD_FOCUS : u32 = 1u32
const WIN_CMD_CLOSE : u32 = 2u32
const WIN_ST_OK : u32 = 0u32
const WIN_ST_NOT_FOUND : u32 = 1u32
const WIN_ST_UNSUPPORTED : u32 = 2u32
const WIN_ST_INVALID : u32 = 3u32
const WIN_WAIT_MS : u64 = 2000u64

// P5.3 input record kinds.
const IN_PRESS : u32 = 1u32
const IN_RELEASE : u32 = 2u32
const IN_MOVE : u32 = 4u32
const IN_KEY_DOWN : u32 = 8u32
const IN_KEY_UP : u32 = 16u32
const IN_TEXT : u32 = 32u32
const IN_COMMAND : u32 = 64u32
const IN_WINDOW : u32 = 128u32
const IN_ACTION : u32 = 256u32

// P5.3 bounds. A capture keeps real RGBA frames until either the frame count
// or the pixel-byte cap is reached; both are enforced on the UI thread.
const CAPTURE_MAX_FRAMES : u32 = 300u32
const CAPTURE_MAX_BYTES : u64 = 134217728u64
const CAPTURE_INPUT_CAP : u32 = 4096u32
const SCREENSHOT_MAX_SCALE : u32 = 4u32
const SCREENSHOT_MAX_B64 : size_t = 16777216u
const GRAB_WAIT_MS : u64 = 2500u64

const ACT_PRESS : u32 = 1u32const ACT_FOCUS : u32 = 2u32
const ACT_SET_VALUE : u32 = 4u32
const ACT_SCROLL_INTO_VIEW : u32 = 8u32
const ACT_EXPAND : u32 = 16u32
const ACT_COLLAPSE : u32 = 32u32
const ACT_INCREMENT : u32 = 64u32
const ACT_DECREMENT : u32 = 128u32

// P5.2 bounded input queue. The server validates and enqueues; the UI thread
// consumes in FIFO order and dispatches through headless_dispatch_event.
const INPUT_QUEUE_CAP : u32 = 256u32
const INPUT_RESULT_CAP : u32 = 64u32
const CLOCK_QUEUE_CAP : u32 = 32u32
const INPUT_TEXT_MAX : size_t = 4096u
const INPUT_WAIT_MS : u64 = 2000u64
const FRAME_WAIT_MS : u64 = 2000u64
const WAIT_IDLE_DEFAULT_MS : u64 = 5000u64
const WAIT_IDLE_MAX_MS : u64 = 10000u64

// Input command kinds.
const IC_CLICK : u32 = 1u32
const IC_DOUBLE_CLICK : u32 = 2u32
const IC_MOVE : u32 = 3u32
const IC_PRESS : u32 = 4u32
const IC_RELEASE : u32 = 5u32
const IC_DRAG : u32 = 6u32
const IC_SCROLL : u32 = 7u32
const IC_KEY : u32 = 8u32
const IC_TEXT : u32 = 9u32
const IC_IME_PREEDIT : u32 = 10u32
const IC_IME_COMMIT : u32 = 11u32
const IC_IME_CANCEL : u32 = 12u32
const IC_IME_FOCUS : u32 = 13u32
const IC_IME_BLUR : u32 = 14u32

// Input result codes (completed commands only).
const IR_APPLIED : u32 = 1u32
const IR_NOT_FOUND : u32 = 2u32
const IR_INVALID : u32 = 3u32
const IR_UNSUPPORTED : u32 = 4u32

// Key/action encodings for IC_KEY.
const IK_DOWN : u32 = 1u32
const IK_UP : u32 = 2u32
const IK_TAP : u32 = 3u32
const IK_SHIFT : u32 = 1u32
const IK_CTRL : u32 = 2u32
const IK_ALT : u32 = 4u32
const IK_META : u32 = 8u32

// Clock command kinds. The native host's time is the deterministic virtual
// frame clock (frames * 16ms unless fixed_time); these commands control it.
const CLK_PAUSE : u32 = 1u32
const CLK_RESUME : u32 = 2u32
const CLK_STEP : u32 = 3u32
const CLK_SET : u32 = 4u32

// P5.7 host-owned UI setters.
const UC_THEME : u32 = 1u32
const UC_DENSITY : u32 = 2u32
const UC_SCALE : u32 = 3u32
const UI_CMD_CAP : u32 = 16u32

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
    // Nearest enclosing component name and its real root NodeId. Both come
    // from ViewBuilder's component/slot metadata; source locations are not
    // tracked by the UI core and are therefore published as null.
    var component : string
    var component_root_index : u32
    var component_root_generation : u32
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
public struct DebugLayoutRect {
    var rect : Rect
    var baseline : float
    var has_baseline : bool
}

@direct_init
public struct DebugFramePixels {
    var serial : u64
    var frame : u64
    var width : u32
    var height : u32
    var pixels : vector<u8>
}

@direct_init
public struct DebugCaptureMeta {
    var seq : u32
    var frame : u64
    var ts_ms : i64
    var width : u32
    var height : u32
    var hash : u64
    var offset : u64
    var bytes : u64
}

@direct_init
public struct DebugInputRecord {
    var seq : u64
    var ts_ms : i64
    var frame : u64
    var kind : u32
    var x : float
    var y : float
    var button : u8
    var key_code : i32
    var command : u32
    var window : u32
    var text : string
    var test_id : string
    var node_index : u32
    var node_generation : u32
    var result_frame : u64
    var result_hash : u64
}

// P5.2: one queued input gesture. The server resolves the published node to a
// stable mirror index (and keeps its test_id as a rebuild-safe fallback); the
// UI thread resolves the live bounds before dispatching. No callback is ever
// called from the server thread.
@direct_init
public struct DebugInputCmd {
    var seq : u64
    var kind : u32
    var action : u32
    var node_index : u32
    var node_generation : u32
    var test_id : string
    var has_coords : bool
    var x : float
    var y : float
    var has_end : bool
    var ex : float
    var ey : float
    var button : u8
    var click_count : u8
    var scroll_dx : float
    var scroll_dy : float
    var key_code : i32
    var key_mods : u32
    var text : string
    var caret : u32
    // P5.4c: target window. `window_set=false` means the primary window.
    var window : WindowId
    var window_set : bool
}

@direct_init
public struct DebugWindowCmd {
    var seq : u64
    var kind : u32
    var index : u32
    var generation : u32
}

@direct_init
public struct DebugInputResult {
    var seq : u64
    var status : u32
    var frame : u64
    var node_index : u32
    var node_generation : u32
}

@direct_init
public struct DebugClockCmd {
    var seq : u64
    var kind : u32
    var value : double
    var rate : double
}

// P5.7 live theme/density/text-scale commands. These are host-owned state
// setters used by the state tests; the restoration path applies the same
// fields through `ui_state_apply`.
@direct_init
public struct DebugUiCmd {
    var seq : u64
    var kind : u32
    var text : string
    var value : double
}

// P5.1: one real highlight request. The server resolves the published node to
// a durable Key (plus the snapshot index as a fast path); the UI thread redraws
// the exact live node bounds into the next real frame.
@direct_init
public struct DebugHighlightCmd {
    var seq : u64
    var clear : bool
    var node_index : u32
    var node_generation : u32
    var key_hash : u64
    var key_tag : u64
    var key_id : u64
    var duration_ms : u32
    var color : Color
    var layer : u32
}

@direct_init
public struct DebugWindow {
    var index : u32
    var generation : u32
    var title : string
    var size : Size
    var focused : bool
    // P5.4c: real host registry facts. `device_*` are the window's actual
    // device-pixel allocation when the native host knows it (primary surface or
    // a mapped extra toplevel); size/scale remain the app's logical viewport.
    var primary : bool
    var mapped : bool
    var scale : float
    var device_w : u32
    var device_h : u32
    // P3.6c: each real toplevel publishes its own semantics/layout snapshot.
    // Empty on a host that has not filled them (the primary is also available
    // in DebugSnapshot.nodes for backward compatibility).
    var nodes : vector<DebugNode>
    var viewport : Size
    var layout : vector<DebugLayoutRect>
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
    var now_ms : double
    var fps : double
    var surface_w : u32
    var surface_h : u32
    var damage : vector<Rect>
    var layout : vector<DebugLayoutRect>
    // P5.7 host-owned durable state copied from UiCtx for snapshot validation.
    var theme : ThemeMode
    var density : Density
    var text_scale : float
    var reduced_motion : bool
    var windows : vector<DebugWindow>
    var app_implemented : bool
    var edit_active : bool
    var edit_key_hash : u64
    var edit_key_tag : u64
    var edit_key_id : u64
}

// P5.5: the host copies this once per inspector revision (not per frame) so it
// can decide whether F12/pointer pick must intercept input without allocating.
@direct_init
public struct InspectorHostState {
    var enabled : bool
    var mask : u32
    var pick : bool
    var panel : bool
    var revision : u64
    var has_selection : bool
    var sel_index : u32
    var sel_generation : u32
    var sel_key_hash : u64
    var sel_key_tag : u64
    var sel_key_id : u64
    var sel_test_id : string
    var color : Color
    var alpha : u8
}

// ---------------------------------------------------------------------------
// Snapshot publishing
// ---------------------------------------------------------------------------

func dbg_copy(v : string_view) : string {
    var out = string()
    out.append_view(&v)
    return out
}

// Real achieved frame rate from the host's measured frame clock. Zero when the
// host has not measured one yet; never a fabricated constant.
func frame_us_of(stats : FrameStats) : double {
    return stats.build_us + stats.layout_us + stats.paint_us + stats.present_us
}

func dbg_fps(stats : FrameStats) : double {
    var us = frame_us_of(stats)
    if(us <= 0.0) { return 0.0 }
    return 1000000.0 / us
}

func ov_floor(v : float) : i32 {
    var i = v as i32
    if((v as float) < (i as float)) { i = i - 1 }
    return i
}

func ov_ceil(v : float) : i32 {
    var i = v as i32
    if((v as float) > (i as float)) { i = i + 1 }
    return i
}

func hash_rgba(pixels : &vector<u8>, width : u32, height : u32, stride : u32) : u64 {
    // FNV-1a over RGBA8 pixels (row bytes only, stride-aware). Stable across
    // runs and independent of the PNG encoder.
    var h : u64 = 1469598103934665603u64
    var y : u32 = 0u32
    while(y < height) {
        var row = (y as size_t) * (stride as size_t)
        var x : size_t = 0u
        var row_bytes = (width as size_t) * 4u
        while(x < row_bytes) {
            var i = row + x
            if(i >= pixels.size()) { return h }
            h = h ^ (unsafe(pixels.data()[i]) as u64)
            h = h * 1099511628211u64
            x = x + 1u
        }
        y = y + 1u32
    }
    return h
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
        title : dbg_copy(title),
        now_ms : 0.0,
        fps : dbg_fps(stats),
        surface_w : 0u32,
        surface_h : 0u32,
        damage : vector<Rect>(),
        layout : vector<DebugLayoutRect>(),
        theme : ThemeMode.Light,
        density : Density.Comfortable,
        text_scale : 1.0f,
        reduced_motion : false,
        windows : vector<DebugWindow>(),
        app_implemented : false,
        edit_active : false,
        edit_key_hash : 0u64,
        edit_key_tag : 0u64,
        edit_key_id : 0u64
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
            component : dbg_copy(n.component),
            component_root_index : n.component_root.index(),
            component_root_generation : n.component_root.generation(),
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

func nodes_semantics_tree(nodes : &vector<DebugNode>, viewport : Size) : ui_internal::SemanticsTree {
    var tree = ui_internal::SemanticsTree.new()
    tree.viewport = viewport
    tree.focused_key = Option.None<Key>()
    var i : size_t = 0u
    while(i < nodes.size()) {
        unsafe {
            var np = nodes.get_ptr(i)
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
                component : audit_copy(&mut tree, np.component.to_view()),
                component_root : node_id_make(np.component_root_index, np.component_root_generation),
                clip : np.clip, has_clip : np.has_clip, in_scroll : np.in_scroll,
                scrollable : false
            })
        }
        i = i + 1u
    }
    return tree
}

func snapshot_semantics_tree(snap : &DebugSnapshot) : ui_internal::SemanticsTree {
    return nodes_semantics_tree(&snap.nodes, snap.viewport)
}

func audit_severity_name(s : AuditSeverity) : string_view {
    switch(s) {
        AuditSeverity.Error => return "error"
        AuditSeverity.Warning => return "warning"
        default => return "info"
    }
}

func make_audit_run(snap : &DebugSnapshot, params : &vector<JsonField>, ok : &mut bool,
                    target : WindowId, has_target : bool) : string {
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
    // P3.6c: an extra window has its own real semantics tree. Use it when the
    // caller targeted that window; the primary continues to use the published
    // top-level node list so old clients keep working.
    if(has_target) {
        var wi = snapshot_window_by_id(snap, target)
        if(wi >= 0) {
            var tw = unsafe(&*snap.windows.get_ptr(wi as size_t))
            if(tw.nodes.size() > 0u) {
                var wtree = nodes_semantics_tree(&tw.nodes, tw.viewport)
                var wreport = ui_internal::semantics_audit(&wtree, opts)
                return audit_report_json(&wreport, opts, &tw.nodes, snap, target, true)
            }
            var tree_shared = snapshot_semantics_tree(snap)
            unsafe { tree_shared.viewport = tw.size }
            var report2 = ui_internal::semantics_audit(&tree_shared, opts)
            return audit_report_json(&report2, opts, &snap.nodes, snap, target, true)
        }
    }
    var tree = snapshot_semantics_tree(snap)
    var report = ui_internal::semantics_audit(&tree, opts)
    return audit_report_json(&report, opts, &snap.nodes, snap, target, has_target)
}

func audit_report_json(report : &AuditReport, opts : AuditOptions, nodes : &vector<DebugNode>,
                       snap : &DebugSnapshot, target : WindowId, has_target : bool) : string {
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
    out.append_view(&string_view("},\"window\":"))
    if(has_target) {
        var wi = snapshot_window_by_id(snap, target)
        if(wi >= 0) {
            var tw = unsafe(&*snap.windows.get_ptr(wi as size_t))
            append_window_json(&mut out, tw, zeroed<WindowId>())
        } else { out.append_view(&string_view("null")) }
    } else {
        var wi = -1i32
        var si : size_t = 0u
        while(si < snap.windows.size()) {
            var sw = unsafe(&*snap.windows.get_ptr(si))
            if(sw.primary) { wi = si as i32; break }
            si = si + 1u
        }
        if(wi >= 0) {
            var tw = unsafe(&*snap.windows.get_ptr(wi as size_t))
            append_window_json(&mut out, tw, zeroed<WindowId>())
        } else { out.append_view(&string_view("null")) }
    }
    out.append_view(&string_view(",\"findings\":["))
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
        var idx = find_node_index(nodes, f.node.index(), f.node.generation())
        if(idx >= 0) {
            unsafe {
                var dn = nodes.get_ptr(idx as size_t)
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

func find_node_index(nodes : &vector<DebugNode>, index : u32, generation : u32) : i32 {
    var i : size_t = 0u
    while(i < nodes.size()) {
        unsafe {
            var n = nodes.get_ptr(i)
            if(n.index == index && n.generation == generation) { return i as i32 }
        }
        i = i + 1u
    }
    return -1i32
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
    out.append_view(&string_view(",\"hash\":\""))
    out.append_uinteger(n.key_hash as ubigint)
    out.append_view(&string_view("\"},\"parent\":"))
    out.append_integer(n.parent as bigint)
    out.append_view(&string_view(",\"depth\":"))
    out.append_uinteger(n.depth as ubigint)
    out.append_view(&string_view(",\"role\":"))
    json_escape(out, ui_internal::semantics_role_name(n.role))
    var label_v = n.label.to_view()
    var desc_v = n.description.to_view()
    var value_v = n.value.to_view()
    var alt_v = n.alt.to_view()
    if(n.secure) {
        label_v = string_view("[redacted]")
        desc_v = string_view("[redacted]")
        value_v = string_view("[redacted]")
        alt_v = string_view("[redacted]")
    }
    out.append_view(&string_view(",\"label\":"))
    json_escape(out, label_v)
    out.append_view(&string_view(",\"description\":"))
    json_escape(out, desc_v)
    out.append_view(&string_view(",\"value\":"))
    json_escape(out, value_v)
    out.append_view(&string_view(",\"alt\":"))
    json_escape(out, alt_v)
    out.append_view(&string_view(",\"test_id\":"))
    json_escape(out, n.test_id.to_view())
    // Real component metadata from ViewBuilder. `source` remains typed null:
    // the UI core does not carry compiler file/line/column into the node tree.
    out.append_view(&string_view(",\"component\":"))
    if(n.component.size() == 0u) { out.append_view(&string_view("null")) }
    else { json_escape(out, n.component.to_view()) }
    out.append_view(&string_view(",\"component_root\":"))
    if(n.component_root_index == 0u32 || n.component_root_generation == 0u32) {
        out.append_view(&string_view("null"))
    } else {
        json_node_id(out, n.component_root_index, n.component_root_generation)
    }
    out.append_view(&string_view(",\"source\":null"))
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
    if(n.secure) { json_escape(out, string_view("[redacted]")) } else { json_escape(out, n.label.to_view()) }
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
// P5.7 state.snapshot JSON (versioned) + restore parsing.
// ---------------------------------------------------------------------------

func state_fnv1a(v : string_view) : u64 {
    var h : u64 = 1469598103934665603u64
    var i : size_t = 0u
    while(i < v.size()) {
        h = h ^ (unsafe(v.data()[i]) as u64)
        h = h * 1099511628211u64
        i = i + 1u
    }
    return h
}

func state_theme_name(m : ThemeMode) : string_view {
    if(m == ThemeMode.Dark) { return string_view("dark") }
    if(m == ThemeMode.HighContrast) { return string_view("high_contrast") }
    if(m == ThemeMode.System) { return string_view("system") }
    return string_view("light")
}

func state_density_name(d : Density) : string_view {
    if(d == Density.Compact) { return string_view("compact") }
    return string_view("comfortable")
}

func state_key_json(out : &mut string, k : Key, test_id : string_view) {
    out.append_view(&string_view("{\"hash\":"))
    out.append_uinteger(k.hash() as ubigint)
    out.append_view(&string_view(",\"tag\":"))
    out.append_uinteger(k.tag() as ubigint)
    out.append_view(&string_view(",\"id\":"))
    out.append_uinteger(k.id() as ubigint)
    out.append_view(&string_view(",\"test_id\":"))
    json_escape(out, test_id)
    out.append('}')
}

func state_bool(out : &mut string, v : bool) {
    if(v) { out.append_view(&string_view("true")) } else { out.append_view(&string_view("false")) }
}

func state_float(out : &mut string, v : float) {
    out.append_float(v, 3)
}

public func make_state_json(st : &UiState) : string {
    var body = string()
    body.append_view(&string_view("{\"focus\":"))
    switch(st.focus) {
        Some(k) => { state_key_json(&mut body, k, st.focus_test_id.to_view()) }
        None() => { body.append_view(&string_view("null")) }
    }
    body.append_view(&string_view(",\"theme\":"))
    json_escape(&mut body, state_theme_name(st.theme))
    body.append_view(&string_view(",\"density\":"))
    json_escape(&mut body, state_density_name(st.density))
    body.append_view(&string_view(",\"text_scale\":"))
    state_float(&mut body, st.text_scale)
    body.append_view(&string_view(",\"reduced_motion\":"))
    state_bool(&mut body, st.reduced_motion)
    body.append_view(&string_view(",\"viewport\":{\"w\":"))
    state_float(&mut body, st.viewport.width)
    body.append_view(&string_view(",\"h\":"))
    state_float(&mut body, st.viewport.height)
    body.append('}')
    body.append_view(&string_view(",\"app_implemented\":"))
    state_bool(&mut body, st.app_implemented)

    body.append_view(&string_view(",\"windows\":["))
    var i : size_t = 0u
    while(i < st.windows.size()) {
        unsafe {
            var w = st.windows.get_ptr(i)
            if(i > 0u) { body.append(',') }
            body.append_view(&string_view("{\"index\":"))
            body.append_uinteger(w.id.index() as ubigint)
            body.append_view(&string_view(",\"generation\":"))
            body.append_uinteger(w.id.generation() as ubigint)
            body.append_view(&string_view(",\"title\":"))
            json_escape(&mut body, w.title.to_view())
            body.append_view(&string_view(",\"w\":"))
            state_float(&mut body, w.size.width)
            body.append_view(&string_view(",\"h\":"))
            state_float(&mut body, w.size.height)
            body.append_view(&string_view(",\"focused\":"))
            state_bool(&mut body, w.focused)
            body.append('}')
        }
        i = i + 1u
    }
    body.append(']')

    body.append_view(&string_view(",\"scroll\":["))
    i = 0u
    while(i < st.scrolls.size()) {
        unsafe {
            var s = st.scrolls.get_ptr(i)
            if(i > 0u) { body.append(',') }
            body.append_view(&string_view("{\"key\":"))
            state_key_json(&mut body, s.key, s.test_id.to_view())
            body.append_view(&string_view(",\"x\":"))
            state_float(&mut body, s.x)
            body.append_view(&string_view(",\"y\":"))
            state_float(&mut body, s.y)
            body.append('}')
        }
        i = i + 1u
    }
    body.append(']')

    body.append_view(&string_view(",\"texts\":["))
    i = 0u
    while(i < st.texts.size()) {
        unsafe {
            var t = st.texts.get_ptr(i)
            if(i > 0u) { body.append(',') }
            body.append_view(&string_view("{\"key\":"))
            state_key_json(&mut body, t.key, t.test_id.to_view())
            body.append_view(&string_view(",\"value\":"))
            json_escape(&mut body, t.text.to_view())
            body.append_view(&string_view(",\"anchor\":"))
            body.append_uinteger(t.anchor as ubigint)
            body.append_view(&string_view(",\"caret\":"))
            body.append_uinteger(t.caret as ubigint)
            body.append_view(&string_view(",\"secure\":"))
            state_bool(&mut body, t.secure)
            body.append_view(&string_view(",\"read_only\":"))
            state_bool(&mut body, t.read_only)
            body.append_view(&string_view(",\"max_len\":"))
            body.append_uinteger(t.max_len as ubigint)
            body.append('}')
        }
        i = i + 1u
    }
    body.append(']')

    body.append_view(&string_view(",\"selections\":["))
    i = 0u
    while(i < st.selections.size()) {
        unsafe {
            var s = st.selections.get_ptr(i)
            if(i > 0u) { body.append(',') }
            body.append_view(&string_view("{\"key\":"))
            state_key_json(&mut body, s.key, s.test_id.to_view())
            body.append_view(&string_view(",\"selected\":"))
            state_bool(&mut body, s.selected)
            body.append_view(&string_view(",\"expanded\":"))
            state_bool(&mut body, s.expanded)
            body.append('}')
        }
        i = i + 1u
    }
    body.append(']')

    body.append_view(&string_view(",\"app\":"))
    if(st.app_implemented && st.app_json.size() > 0u) {
        body.append_string(&st.app_json)
    } else {
        body.append_view(&string_view("null"))
    }
    body.append('}')

    var out = string()
    out.append_view(&string_view("{\"version\":"))
    out.append_uinteger(st.version as ubigint)
    out.append_view(&string_view(",\"frame\":"))
    out.append_uinteger(st.frame as ubigint)
    out.append_view(&string_view(",\"hash\":"))
    out.append_uinteger(state_fnv1a(body.to_view()) as ubigint)
    out.append_view(&string_view(",\"state\":"))
    out.append_string(&body)
    out.append('}')
    return out
}

// Parse a restore `state` object. The socket thread validates every field and
// every key against the published snapshot before queueing anything; this
// parser only materialises already-validated values for the UI thread.
func state_parse_key(fields : &vector<JsonField>, out : &mut Key, test_id : &mut string) : bool {
    var h : u64 = 0u64
    var t : u64 = 0u64
    var i : u64 = 0u64
    if(!jd_u64(fields, jd_find(fields, string_view("hash")), &mut h)) { return false }
    if(!jd_u64(fields, jd_find(fields, string_view("tag")), &mut t)) { return false }
    if(!jd_u64(fields, jd_find(fields, string_view("id")), &mut i)) { return false }
    *out = ui_internal::key_with_hash(h, t, i)
    var tid_at = jd_find(fields, string_view("test_id"))
    if(tid_at >= 0) { var _tid = jd_string(fields, tid_at, test_id) }
    return true
}

func state_parse_nested_key(fields : &vector<JsonField>, out : &mut Key, test_id : &mut string) : bool {
    var at = jd_find(fields, string_view("key"))
    if(at < 0) { return false }
    var raw = string()
    var _raw = jd_raw(fields, at, &mut raw)
    var kf = vector<JsonField>()
    if(!jd_parse_fields(raw.to_view(), &mut kf)) { return false }
    return state_parse_key(&kf, out, test_id)
}

func state_parse_array_objects(s : string_view, out : &mut vector<string>) : bool {
    var pos : size_t = 0u
    jd_skip_ws(s, &mut pos)
    if(pos >= s.size() || (unsafe(s.data()[pos]) as u8) != 91u8) { return false }
    pos = pos + 1u
    while(true) {
        jd_skip_ws(s, &mut pos)
        if(pos >= s.size()) { return false }
        if((unsafe(s.data()[pos]) as u8) == 93u8) { pos = pos + 1u; break }
        var start = pos
        if(!jd_skip_value(s, &mut pos, 0u32)) { return false }
        out.push(jd_slice(s, start, pos))
        jd_skip_ws(s, &mut pos)
        if(pos >= s.size()) { return false }
        var d = unsafe(s.data()[pos]) as u8
        pos = pos + 1u
        if(d == 93u8) { break }
        if(d != 44u8) { return false }
    }
    jd_skip_ws(s, &mut pos)
    return pos == s.size()
}

struct StateParseErr {
    var code : string
    var message : string
}

func state_parse_error(out : &mut StateParseErr, code : string_view, message : string_view) : bool {
    out.code.clear(); out.code.append_view(&code)
    out.message.clear(); out.message.append_view(&message)
    return false
}

// Returns true and fills `out` when the state object is structurally valid.
// Key existence and app-hook support are checked by the caller against the live
// DebugSnapshot.
func parse_state_object(raw : string_view, out : &mut UiState, err : &mut StateParseErr) : bool {
    var fields = vector<JsonField>()
    if(!jd_parse_fields(raw, &mut fields)) {
        return state_parse_error(err, string_view("InvalidArgument"), string_view("state is not an object"))
    }
    out.version = UI_STATE_VERSION
    out.frame = 0u64
    out.focus = Option.None<Key>()
    out.focus_test_id = string()
    out.theme = ThemeMode.Light
    out.density = Density.Comfortable
    out.text_scale = 1.0f
    out.reduced_motion = false
    out.viewport = Size.zero()
    out.windows = vector<UiStateWindow>()
    out.scrolls = vector<UiStateScroll>()
    out.texts = vector<UiStateText>()
    out.selections = vector<UiStateSelection>()
    out.app_json = string()
    out.app_implemented = false

    // A restore never silently defaults a missing durable field; partial
    // changes use theme.set/density.set/scale.set instead.
    if(jd_find(&fields, string_view("focus")) < 0) {
        return state_parse_error(err, string_view("InvalidArgument"), string_view("missing focus"))
    }
    if(jd_find(&fields, string_view("theme")) < 0 ||
       jd_find(&fields, string_view("density")) < 0 ||
       jd_find(&fields, string_view("text_scale")) < 0 ||
       jd_find(&fields, string_view("reduced_motion")) < 0) {
        return state_parse_error(err, string_view("InvalidArgument"), string_view("missing theme/density/scale/reduced_motion"))
    }
    if(jd_find(&fields, string_view("windows")) < 0 ||
       jd_find(&fields, string_view("scroll")) < 0 ||
       jd_find(&fields, string_view("texts")) < 0 ||
       jd_find(&fields, string_view("selections")) < 0 ||
       jd_find(&fields, string_view("app")) < 0 ||
       jd_find(&fields, string_view("app_implemented")) < 0) {
        return state_parse_error(err, string_view("InvalidArgument"), string_view("missing windows/scroll/texts/selections/app"))
    }

    var theme_at = jd_find(&fields, string_view("theme"))
    if(theme_at >= 0) {
        var name = string()
        if(!jd_string(&fields, theme_at, &mut name)) {
            return state_parse_error(err, string_view("InvalidArgument"), string_view("theme must be a string"))
        }
        var tv = name.to_view()
        if(tv.equals(&string_view("light"))) { out.theme = ThemeMode.Light }
        else if(tv.equals(&string_view("dark"))) { out.theme = ThemeMode.Dark }
        else if(tv.equals(&string_view("high_contrast"))) { out.theme = ThemeMode.HighContrast }
        else if(tv.equals(&string_view("system"))) { out.theme = ThemeMode.System }
        else { return state_parse_error(err, string_view("InvalidArgument"), string_view("unknown theme mode")) }
    }
    var density_at = jd_find(&fields, string_view("density"))
    if(density_at >= 0) {
        var name = string()
        if(!jd_string(&fields, density_at, &mut name)) {
            return state_parse_error(err, string_view("InvalidArgument"), string_view("density must be a string"))
        }
        var dv = name.to_view()
        if(dv.equals(&string_view("comfortable"))) { out.density = Density.Comfortable }
        else if(dv.equals(&string_view("compact"))) { out.density = Density.Compact }
        else { return state_parse_error(err, string_view("InvalidArgument"), string_view("unknown density")) }
    }
    var scale_at = jd_find(&fields, string_view("text_scale"))
    if(scale_at >= 0) {
        var v : double = 0.0
        if(!jd_number(&fields, scale_at, &mut v) || v != v || v < 0.5 || v > 4.0) {
            return state_parse_error(err, string_view("InvalidArgument"), string_view("text_scale must be 0.5..4"))
        }
        out.text_scale = v as float
    }
    var rm_at = jd_find(&fields, string_view("reduced_motion"))
    if(rm_at >= 0) {
        var rm : bool = false
        if(!jd_bool(&fields, rm_at, &mut rm)) {
            return state_parse_error(err, string_view("InvalidArgument"), string_view("reduced_motion must be a boolean"))
        }
        out.reduced_motion = rm
    }
    var app_at = jd_find(&fields, string_view("app"))
    if(app_at >= 0) {
        var app_raw = string()
        var _ = jd_raw(&fields, app_at, &mut app_raw)
        if(!app_raw.to_view().equals(&string_view("null"))) {
            if(app_raw.size() == 0u || app_raw.size() > STATE_MAX_APP) {
                return state_parse_error(err, string_view("InvalidArgument"), string_view("app state is too large"))
            }
            out.app_json.append_string(&app_raw)
            out.app_implemented = true
        }
    }

    var focus_at = jd_find(&fields, string_view("focus"))
    if(focus_at >= 0) {
        var fraw = string()
        var _ = jd_raw(&fields, focus_at, &mut fraw)
        if(!fraw.to_view().equals(&string_view("null"))) {
            var ff = vector<JsonField>()
            if(!jd_parse_fields(fraw.to_view(), &mut ff)) {
                return state_parse_error(err, string_view("InvalidArgument"), string_view("focus must be an object or null"))
            }
            var k = zeroed<Key>()
            var tid = string()
            if(!state_parse_key(&ff, &mut k, &mut tid)) {
                return state_parse_error(err, string_view("InvalidArgument"), string_view("focus key must contain hash/tag/id"))
            }
            out.focus = Option.Some<Key>(k)
            out.focus_test_id = tid
        }
    }

    var scroll_at = jd_find(&fields, string_view("scroll"))
    if(scroll_at >= 0) {
        var scroll_raw = string()
        var scroll_unused = jd_raw(&fields, scroll_at, &mut scroll_raw)
        var items = vector<string>()
        if(!state_parse_array_objects(scroll_raw.to_view(), &mut items)) {
            return state_parse_error(err, string_view("InvalidArgument"), string_view("scroll must be an array"))
        }
        if(items.size() > UI_STATE_MAX_SCROLLS as size_t) {
            return state_parse_error(err, string_view("InvalidArgument"), string_view("too many scroll entries"))
        }
        var i : size_t = 0u
        while(i < items.size()) {
            var ff = vector<JsonField>()
            var item_ok = false
            unsafe { var item_ptr = items.get_ptr(i); item_ok = jd_parse_fields(item_ptr.to_view(), &mut ff) }
            if(!item_ok) {
                return state_parse_error(err, string_view("InvalidArgument"), string_view("scroll entry must be an object"))
            }
            var k = zeroed<Key>()
            var tid = string()
            if(!state_parse_nested_key(&ff, &mut k, &mut tid)) {
                return state_parse_error(err, string_view("InvalidArgument"), string_view("scroll key must contain hash/tag/id"))
            }
            var x : double = 0.0
            var y : double = 0.0
            if(!jd_number(&ff, jd_find(&ff, string_view("x")), &mut x) ||
               !jd_number(&ff, jd_find(&ff, string_view("y")), &mut y) ||
               x != x || y != y || x < -STATE_MAX_SCROLL || x > STATE_MAX_SCROLL ||
               y < -STATE_MAX_SCROLL || y > STATE_MAX_SCROLL) {
                return state_parse_error(err, string_view("InvalidArgument"), string_view("scroll offset is invalid"))
            }
            out.scrolls.push(UiStateScroll { key : k, test_id : tid, x : x as float, y : y as float })
            i = i + 1u
        }
    }

    var texts_at = jd_find(&fields, string_view("texts"))
    if(texts_at >= 0) {
        var texts_raw = string()
        var texts_unused = jd_raw(&fields, texts_at, &mut texts_raw)
        var items = vector<string>()
        if(!state_parse_array_objects(texts_raw.to_view(), &mut items)) {
            return state_parse_error(err, string_view("InvalidArgument"), string_view("texts must be an array"))
        }
        if(items.size() > STATE_MAX_TEXTS as size_t) {
            return state_parse_error(err, string_view("InvalidArgument"), string_view("too many text entries"))
        }
        var i : size_t = 0u
        while(i < items.size()) {
            var ff = vector<JsonField>()
            var item_ok = false
            unsafe { var item_ptr = items.get_ptr(i); item_ok = jd_parse_fields(item_ptr.to_view(), &mut ff) }
            if(!item_ok) {
                return state_parse_error(err, string_view("InvalidArgument"), string_view("text entry must be an object"))
            }
            var k = zeroed<Key>()
            var tid = string()
            if(!state_parse_nested_key(&ff, &mut k, &mut tid)) {
                return state_parse_error(err, string_view("InvalidArgument"), string_view("text key must contain hash/tag/id"))
            }
            var value = string()
            var value_at = jd_find(&ff, string_view("value"))
            if(value_at >= 0) {
                if(!jd_string(&ff, value_at, &mut value)) {
                    return state_parse_error(err, string_view("InvalidArgument"), string_view("text value must be a string"))
                }
            }
            if(value.size() > UI_STATE_MAX_TEXT_BYTES) {
                return state_parse_error(err, string_view("InvalidArgument"), string_view("text value is too large"))
            }
            var anchor : u64 = 0u64
            var caret : u64 = 0u64
            var max_len : u64 = 0u64
            var anchor_unused = jd_u64(&ff, jd_find(&ff, string_view("anchor")), &mut anchor)
            var caret_unused = jd_u64(&ff, jd_find(&ff, string_view("caret")), &mut caret)
            var max_unused = jd_u64(&ff, jd_find(&ff, string_view("max_len")), &mut max_len)
            if(anchor > value.size() || caret > value.size()) {
                return state_parse_error(err, string_view("InvalidArgument"), string_view("text selection is out of range"))
            }
            var secure = false
            var read_only = false
            var secure_unused = jd_bool(&ff, jd_find(&ff, string_view("secure")), &mut secure)
            var ro_unused = jd_bool(&ff, jd_find(&ff, string_view("read_only")), &mut read_only)
            out.texts.push(UiStateText {
                key : k, test_id : tid, text : value.copy(), anchor : anchor as u32,
                caret : caret as u32, secure : secure, read_only : read_only,
                max_len : max_len as u32
            })
            i = i + 1u
        }
    }

    var windows_at = jd_find(&fields, string_view("windows"))
    if(windows_at >= 0) {
        var windows_raw = string()
        var windows_unused = jd_raw(&fields, windows_at, &mut windows_raw)
        var items = vector<string>()
        if(!state_parse_array_objects(windows_raw.to_view(), &mut items)) {
            return state_parse_error(err, string_view("InvalidArgument"), string_view("windows must be an array"))
        }
        if(items.size() > STATE_MAX_WINDOWS as size_t) {
            return state_parse_error(err, string_view("InvalidArgument"), string_view("too many window entries"))
        }
        var i : size_t = 0u
        while(i < items.size()) {
            var ff = vector<JsonField>()
            var item_ok = false
            unsafe { var item_ptr = items.get_ptr(i); item_ok = jd_parse_fields(item_ptr.to_view(), &mut ff) }
            if(!item_ok) {
                return state_parse_error(err, string_view("InvalidArgument"), string_view("window entry must be an object"))
            }
            var idx : u64 = 0u64
            var gen : u64 = 0u64
            if(!jd_u64(&ff, jd_find(&ff, string_view("index")), &mut idx) ||
               !jd_u64(&ff, jd_find(&ff, string_view("generation")), &mut gen)) {
                return state_parse_error(err, string_view("InvalidArgument"), string_view("window id is invalid"))
            }
            var title = string()
            var title_at = jd_find(&ff, string_view("title"))
            if(title_at >= 0 && !jd_string(&ff, title_at, &mut title)) {
                return state_parse_error(err, string_view("InvalidArgument"), string_view("window title must be a string"))
            }
            if(title.size() > STATE_MAX_TITLE) {
                return state_parse_error(err, string_view("InvalidArgument"), string_view("window title is too large"))
            }
            var w : double = 0.0
            var h : double = 0.0
            if(!jd_number(&ff, jd_find(&ff, string_view("w")), &mut w) ||
               !jd_number(&ff, jd_find(&ff, string_view("h")), &mut h) ||
               w != w || h != h || w <= 0.0 || h <= 0.0 || w > 100000.0 || h > 100000.0) {
                return state_parse_error(err, string_view("InvalidArgument"), string_view("window size is invalid"))
            }
            var focused = false
            var focused_unused = jd_bool(&ff, jd_find(&ff, string_view("focused")), &mut focused)
            out.windows.push(UiStateWindow {
                id : WindowId.make(idx as u32, gen as u32),
                title : title.copy(), size : Size.new(w as float, h as float), focused : focused
            })
            i = i + 1u
        }
    }
    return true
}

public unsafe func state_apply_raw(raw : string_view, state : *mut HeadlessState, ctx : *mut UiCtx,
                            options : *mut Options, code : *mut string, message : *mut string) : u32 {
    unsafe {
        var st = UiState {
            version : UI_STATE_VERSION, frame : 0u64, focus : Option.None<Key>(),
            focus_test_id : string(), theme : ThemeMode.Light, density : Density.Comfortable,
            text_scale : 1.0f, reduced_motion : false, viewport : Size.zero(),
            windows : vector<UiStateWindow>(), scrolls : vector<UiStateScroll>(),
            texts : vector<UiStateText>(), selections : vector<UiStateSelection>(),
            app_json : string(), app_implemented : false
        }
        var e = StateParseErr { code : string(), message : string() }
        if(!parse_state_object(raw, &mut st, &mut e)) {
            code.clear(); code.append_string(&e.code)
            message.clear(); message.append_string(&e.message)
            return STATE_ST_INVALID
        }
        // The app hook runs first so a rejecting app leaves host state alone.
        if(st.app_implemented) {
            if(!options.state_hook.is_available()) {
                code.clear(); code.append_view(string_view("Unsupported"))
                message.clear(); message.append_view(string_view("app state hook unavailable"))
                return STATE_ST_UNSUPPORTED
            }
            var hr = options.state_hook.restore(st.app_json.to_view())
            if(hr is Result.Err) {
                var Err(he) = hr else return STATE_ST_INTERNAL
                code.clear(); code.append_view(string_view("InvalidArgument"))
                message.clear(); message.append_view(he.detail().message.to_view())
                return STATE_ST_INVALID
            }
        }
        var ar = ui_state_apply(state, ctx, options, &st)
        if(ar is Result.Err) {
            var Err(ae) = ar else return STATE_ST_INTERNAL
            code.clear(); code.append_view(string_view("InvalidArgument"))
            message.clear(); message.append_view(ae.detail().message.to_view())
            return STATE_ST_INVALID
        }
        code.clear(); message.clear()
        return STATE_ST_OK
    }
}

func snapshot_has_key(snap : &DebugSnapshot, k : Key) : bool {
    var i : size_t = 0u
    while(i < snap.nodes.size()) {
        unsafe {
            var n = snap.nodes.get_ptr(i)
            if(n.key_hash == k.hash() && n.key_tag == k.tag() && n.key_id == k.id()) { return true }
        }
        i = i + 1u
    }
    return false
}

func snapshot_has_text_key(snap : &DebugSnapshot, k : Key) : bool {
    if(snap.edit_active && snap.edit_key_hash == k.hash() &&
       snap.edit_key_tag == k.tag() && snap.edit_key_id == k.id()) { return true }
    // A restore may legitimately target a field node before the app has begun
    // editing it again; the key must still exist in the live tree.
    return snapshot_has_key(snap, k)
}

func snapshot_has_window(snap : &DebugSnapshot, id : WindowId) : bool {
    var i : size_t = 0u
    while(i < snap.windows.size()) {
        unsafe {
            var w = snap.windows.get_ptr(i)
            if(w.index == id.index() && w.generation == id.generation()) { return true }
        }
        i = i + 1u
    }
    return false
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

func jd_number_array(fields : &vector<JsonField>, idx : i32, out : &mut vector<double>) : bool {
    if(idx < 0) { return false }
    var raw = string()
    var _ = jd_raw(fields, idx, &mut raw)
    var s = raw.to_view()
    var pos : size_t = 0u
    jd_skip_ws(s, &mut pos)
    if(pos >= s.size() || (unsafe(s.data()[pos]) as u8) != 91u8) { return false }
    pos = pos + 1u
    jd_skip_ws(s, &mut pos)
    if(pos < s.size() && (unsafe(s.data()[pos]) as u8) == 93u8) { return false }
    while(true) {
        jd_skip_ws(s, &mut pos)
        var start = pos
        if(!jd_skip_number(s, &mut pos)) { return false }
        var part = jd_slice(s, start, pos)
        var parsed = part.to_view().to_double()
        if(parsed is Result.Err) { return false }
        var Ok(v) = parsed else return false
        if(v != v) { return false }
        out.push(v)
        jd_skip_ws(s, &mut pos)
        if(pos >= s.size()) { return false }
        var d = unsafe(s.data()[pos]) as u8
        pos = pos + 1u
        if(d == 93u8) { break }
        if(d != 44u8) { return false }
    }
    jd_skip_ws(s, &mut pos)
    return pos == s.size()
}

func clamp_u8(v : double) : u8 {
    if(v <= 0.0) { return 0u8 }
    if(v >= 255.0) { return 255u8 }
    return (v + 0.5) as u8
}

func hex_byte_pair(v : string_view) : i32 {
    if(v.size() < 2u) { return -1 }
    var hi = hex_value(unsafe(v.data()[0]) as u8)
    var lo = hex_value(unsafe(v.data()[1]) as u8)
    if(hi < 0 || lo < 0) { return -1 }
    return hi * 16 + lo
}

func jd_color(fields : &vector<JsonField>, idx : i32, out : &mut Color, present : &mut bool) : bool {
    *present = false
    if(idx < 0) { return true }
    var raw = string()
    var _ = jd_raw(fields, idx, &mut raw)
    var s = raw.to_view()
    if(s.size() > 0u && (unsafe(s.data()[0]) as u8) == 34u8) {
        var text = string()
        if(!jd_string(fields, idx, &mut text)) { return false }
        var v = text.to_view()
        if(v.size() != 7u || (unsafe(v.data()[0]) as u8) != 35u8) { return false }
        var r = hex_byte_pair(v.subview(1u, 3u))
        var g = hex_byte_pair(v.subview(3u, 5u))
        var b = hex_byte_pair(v.subview(5u, 7u))
        if(r < 0 || g < 0 || b < 0) { return false }
        *out = Color { r : r as u8, g : g as u8, b : b as u8, a : 255u8 }
        *present = true
        return true
    }
    var nums = vector<double>()
    if(!jd_number_array(fields, idx, &mut nums)) { return false }
    if(nums.size() != 3u && nums.size() != 4u) { return false }
    var alpha : u8 = 255u8
    if(nums.size() == 4u) { alpha = clamp_u8(unsafe(nums.data()[3])) }
    *out = Color {
        r : clamp_u8(unsafe(nums.data()[0])),
        g : clamp_u8(unsafe(nums.data()[1])),
        b : clamp_u8(unsafe(nums.data()[2])),
        a : alpha
    }
    *present = true
    return true
}

func jd_rect(fields : &vector<JsonField>, idx : i32, out : &mut Rect, present : &mut bool) : bool {
    *present = false
    if(idx < 0) { return true }
    var raw = string()
    var _ = jd_raw(fields, idx, &mut raw)
    var s = raw.to_view()
    var pos : size_t = 0u
    jd_skip_ws(s, &mut pos)
    if(pos < s.size() && (unsafe(s.data()[pos]) as u8) == 91u8) {
        var nums = vector<double>()
        if(!jd_number_array(fields, idx, &mut nums) || nums.size() != 4u) { return false }
        *out = Rect.new(unsafe(nums.data()[0]) as float, unsafe(nums.data()[1]) as float,
            unsafe(nums.data()[2]) as float, unsafe(nums.data()[3]) as float)
        *present = true
        return true
    }
    var sub = vector<JsonField>()
    if(!jd_parse_fields(s, &mut sub)) { return false }
    var x : double = 0.0; var y : double = 0.0
    var w : double = 0.0; var h : double = 0.0
    if(!jd_number(&sub, jd_find(&sub, string_view("x")), &mut x)) { return false }
    if(!jd_number(&sub, jd_find(&sub, string_view("y")), &mut y)) { return false }
    if(!jd_number(&sub, jd_find(&sub, string_view("w")), &mut w)) { return false }
    if(!jd_number(&sub, jd_find(&sub, string_view("h")), &mut h)) { return false }
    if(x != x || y != y || w != w || h != h) { return false }
    *out = Rect.new(x as float, y as float, w as float, h as float)
    *present = true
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
// P5.4c stable WindowId parsing/validation against the published registry.
// Accepts "w1:2", "1:2" and an index-only "1"/"w1" (resolved to the live
// generation). Pure indices are unambiguous because a WindowId slot has one
// live entry; an explicit generation must match exactly.
// ---------------------------------------------------------------------------
@direct_init
struct WindowRef {
    var valid : bool
    var has_generation : bool
    var index : u32
    var generation : u32
}

func parse_window_ref_text(v : string_view) : WindowRef {
    var out = WindowRef { valid : false, has_generation : false, index : 0u32, generation : 0u32 }
    var i : size_t = 0u
    if(v.size() > 0u && ((unsafe(v.data()[0]) as u8) == 119u8)) { i = 1u }
    var have_index = false
    while(i < v.size()) {
        var c = unsafe(v.data()[i]) as u8
        if(!jd_digit(c)) { break }
        out.index = out.index * 10u32 + (c - 48u8) as u32
        have_index = true
        i = i + 1u
    }
    if(!have_index) { return out }
    if(i == v.size()) { out.valid = true; return out }
    if((unsafe(v.data()[i]) as u8) != 58u8) { return out }
    i = i + 1u
    var have_gen = false
    while(i < v.size()) {
        var c = unsafe(v.data()[i]) as u8
        if(!jd_digit(c)) { return out }
        out.generation = out.generation * 10u32 + (c - 48u8) as u32
        have_gen = true
        i = i + 1u
    }
    out.has_generation = have_gen
    out.valid = have_gen
    return out
}

func snapshot_window_index(snap : &DebugSnapshot, ref : WindowRef) : i32 {
    if(!ref.valid) { return -1i32 }
    var i : size_t = 0u
    while(i < snap.windows.size()) {
        unsafe {
            var w = snap.windows.get_ptr(i)
            if(w.index == ref.index && (!ref.has_generation || w.generation == ref.generation)) {
                return i as i32
            }
        }
        i = i + 1u
    }
    return -1i32
}

func snapshot_window_by_id(snap : &DebugSnapshot, id : WindowId) : i32 {
    var i : size_t = 0u
    while(i < snap.windows.size()) {
        unsafe {
            var w = snap.windows.get_ptr(i)
            if(w.index == id.index() && w.generation == id.generation()) { return i as i32 }
        }
        i = i + 1u
    }
    return -1i32
}

// Returns 0 = ok/omitted, 1 = invalid argument, 2 = stale/unknown window.
func parse_window_param(snap : &DebugSnapshot, params : &vector<JsonField>,
                        out : &mut WindowId, has : &mut bool) : u32 {
    *has = false
    var at = jd_find(params, string_view("window"))
    if(at < 0) { at = jd_find(params, string_view("window_id")) }
    if(at < 0) { return 0u32 }
    var ref = WindowRef { valid : false, has_generation : false, index : 0u32, generation : 0u32 }
    var text = string()
    if(jd_string(params, at, &mut text)) {
        ref = parse_window_ref_text(text.to_view())
    } else {
        var n : u64 = 0u64
        if(!jd_u64(params, at, &mut n) || n == 0u64 || n > 4294967295u64) { return 1u32 }
        ref = WindowRef { valid : true, has_generation : false, index : n as u32, generation : 0u32 }
    }
    if(!ref.valid) { return 1u32 }
    var idx = snapshot_window_index(snap, ref)
    if(idx < 0) { return 2u32 }
    unsafe {
        var w = snap.windows.get_ptr(idx as size_t)
        *out = WindowId.make(w.index, w.generation)
    }
    *has = true
    return 0u32
}

func json_window_id(out : &mut string, index : u32, generation : u32) {
    out.append('"')
    out.append('w')
    out.append_uinteger(index as ubigint)
    out.append(':')
    out.append_uinteger(generation as ubigint)
    out.append('"')
}

func append_window_json(out : &mut string, w : &DebugWindow, focused_id : WindowId) {
    out.append_view(&string_view("{\"id\":"))
    json_window_id(out, w.index, w.generation)
    out.append_view(&string_view(",\"index\":")); out.append_uinteger(w.index as ubigint)
    out.append_view(&string_view(",\"generation\":")); out.append_uinteger(w.generation as ubigint)
    out.append_view(&string_view(",\"title\":")); json_escape(out, w.title.to_view())
    out.append_view(&string_view(",\"primary\":")); json_bool(out, w.primary)
    out.append_view(&string_view(",\"mapped\":")); json_bool(out, w.mapped)
    out.append_view(&string_view(",\"focused\":"))
    json_bool(out, w.focused || (w.index == focused_id.index() && w.generation == focused_id.generation() && focused_id.is_valid()))
    out.append_view(&string_view(",\"scale\":")); out.append_float(w.scale, 3)
    out.append_view(&string_view(",\"bounds\":{\"x\":0,\"y\":0,\"w\":"))
    out.append_float(w.size.width, 2)
    out.append_view(&string_view(",\"h\":")); out.append_float(w.size.height, 2)
    out.append('}')
    out.append_view(&string_view(",\"device\":{\"w\":")); out.append_uinteger(w.device_w as ubigint)
    out.append_view(&string_view(",\"h\":")); out.append_uinteger(w.device_h as ubigint)
    out.append('}')
    out.append('}')
}

// ---------------------------------------------------------------------------
// P5.3 overlay / PNG / base64 / capture path helpers
// ---------------------------------------------------------------------------

func ov_blend(pix : &mut vector<u8>, w : u32, h : u32, x : i32, y : i32, c : Color, alpha : u8) {
    if(x < 0 || y < 0 || x >= w as i32 || y >= h as i32) { return }
    var o = ((y as size_t) * (w as size_t) + (x as size_t)) * 4u
    if(o + 3u >= pix.size()) { return }
    var a = (c.a as u32 * alpha as u32) / 255u32
    if(a == 0u32) { return }
    unsafe {
        var p = pix.mutable_data()
        p[o] = (((c.r as u32 * a) + (p[o] as u32 * (255u32 - a)) + 127u32) / 255u32) as u8
        p[o + 1u] = (((c.g as u32 * a) + (p[o + 1u] as u32 * (255u32 - a)) + 127u32) / 255u32) as u8
        p[o + 2u] = (((c.b as u32 * a) + (p[o + 2u] as u32 * (255u32 - a)) + 127u32) / 255u32) as u8
        p[o + 3u] = 255u8
    }
}

func ov_hline(pix : &mut vector<u8>, w : u32, h : u32, x0 : i32, x1 : i32, y : i32, c : Color, alpha : u8) {
    if(y < 0 || y >= h as i32) { return }
    var a = x0; var b = x1
    if(a > b) { var t = a; a = b; b = t }
    var x = a
    while(x <= b) {
        ov_blend(pix, w, h, x, y, c, alpha)
        x = x + 1
    }
}

func ov_vline(pix : &mut vector<u8>, w : u32, h : u32, x : i32, y0 : i32, y1 : i32, c : Color, alpha : u8) {
    if(x < 0 || x >= w as i32) { return }
    var a = y0; var b = y1
    if(a > b) { var t = a; a = b; b = t }
    var y = a
    while(y <= b) {
        ov_blend(pix, w, h, x, y, c, alpha)
        y = y + 1
    }
}

func ov_outline(pix : &mut vector<u8>, w : u32, h : u32, r : Rect, c : Color, alpha : u8, thick : i32) {
    var x0 = ov_floor(r.x) as i32
    var y0 = ov_floor(r.y) as i32
    var x1 = ov_ceil(r.x2()) as i32 - 1
    var y1 = ov_ceil(r.y2()) as i32 - 1
    if(x1 < 0 || y1 < 0 || x0 >= w as i32 || y0 >= h as i32) { return }
    var t : i32 = 0
    while(t < thick) {
        ov_hline(pix, w, h, x0, x1, y0 + t, c, alpha)
        ov_hline(pix, w, h, x0, x1, y1 - t, c, alpha)
        ov_vline(pix, w, h, x0 + t, y0, y1, c, alpha)
        ov_vline(pix, w, h, x1 - t, y0, y1, c, alpha)
        t = t + 1
    }
}

// Tight solid fill for the large panel background: one bounds check per row
// instead of a per-pixel blend call (the panel is ~1.2M device pixels at 2x).
func ov_fill_solid(pix : &mut vector<u8>, w : u32, h : u32, r : Rect, c : Color, alpha : u8) {
    var x0 = ov_floor(r.x) as i32
    var y0 = ov_floor(r.y) as i32
    var x1 = ov_ceil(r.x2()) as i32 - 1
    var y1 = ov_ceil(r.y2()) as i32 - 1
    if(x1 < 0 || y1 < 0 || x0 >= w as i32 || y0 >= h as i32) { return }
    if(x0 < 0) { x0 = 0 }
    if(y0 < 0) { y0 = 0 }
    if(x1 >= w as i32) { x1 = w as i32 - 1 }
    if(y1 >= h as i32) { y1 = h as i32 - 1 }
    var a = (c.a as u32 * alpha as u32) / 255u32
    var ia = 255u32 - a
    unsafe {
        var p = pix.mutable_data()
        var y = y0
        while(y <= y1) {
            var o = ((y as size_t) * (w as size_t) + (x0 as size_t)) * 4u
            var x = x0
            while(x <= x1) {
                if(o + 3u < pix.size()) {
                    p[o] = (((c.r as u32 * a) + (p[o] as u32 * ia) + 127u32) / 255u32) as u8
                    p[o + 1u] = (((c.g as u32 * a) + (p[o + 1u] as u32 * ia) + 127u32) / 255u32) as u8
                    p[o + 2u] = (((c.b as u32 * a) + (p[o + 2u] as u32 * ia) + 127u32) / 255u32) as u8
                    p[o + 3u] = 255u8
                }
                o = o + 4u
                x = x + 1
            }
            y = y + 1
        }
    }
}

func ov_fill(pix : &mut vector<u8>, w : u32, h : u32, r : Rect, c : Color, alpha : u8) {
    var x0 = ov_floor(r.x) as i32
    var y0 = ov_floor(r.y) as i32
    var x1 = ov_ceil(r.x2()) as i32 - 1
    var y1 = ov_ceil(r.y2()) as i32 - 1
    if(x1 < 0 || y1 < 0 || x0 >= w as i32 || y0 >= h as i32) { return }
    var y = y0
    while(y <= y1) {
        ov_hline(pix, w, h, x0, x1, y, c, alpha)
        y = y + 1
    }
}

// 3x5 bitmap glyphs, low 15 bits (row-major). Used for real semantics ids and
// the small fps/damage legend; no text rasterizer is involved.
func ov_glyph(ch : u8) : u32 {
    if(ch == 48u8) { return 0x7B6Fu32 } // 0
    if(ch == 49u8) { return 0x2C9Fu32 } // 1
    if(ch == 50u8) { return 0x73E7u32 } // 2
    if(ch == 51u8) { return 0x73CFu32 } // 3
    if(ch == 52u8) { return 0x5BC9u32 } // 4
    if(ch == 53u8) { return 0x79CFu32 } // 5
    if(ch == 54u8) { return 0x79EFu32 } // 6
    if(ch == 55u8) { return 0x7249u32 } // 7
    if(ch == 56u8) { return 0x7BEFu32 } // 8
    if(ch == 57u8) { return 0x7BCFu32 } // 9
    if(ch == 97u8 || ch == 65u8) { return 0x7B6Fu32 } // a/A
    if(ch == 98u8 || ch == 66u8) { return 0x6B6Fu32 } // b/B
    if(ch == 99u8 || ch == 67u8) { return 0x7927u32 } // c/C
    if(ch == 100u8 || ch == 68u8) { return 0x6B6Fu32 } // d/D
    if(ch == 101u8 || ch == 69u8) { return 0x73CFu32 } // e/E
    if(ch == 102u8 || ch == 70u8) { return 0x73C9u32 } // f/F
    if(ch == 110u8 || ch == 78u8) { return 0x5B6Fu32 } // n/N
    if(ch == 58u8) { return 0x0490u32 } // :
    if(ch == 46u8) { return 0x0208u32 } // .
    return 0u32
}

func ov_glyph_draw(pix : &mut vector<u8>, w : u32, h : u32, x : i32, y : i32,
                   ch : u8, c : Color, alpha : u8, scale : i32) {
    var bits = ov_glyph(ch)
    var row : i32 = 0
    while(row < 5) {
        var col : i32 = 0
        while(col < 3) {
            var bit = (bits >> ((4 - row) * 3 + (2 - col))) & 1u32
            if(bit != 0u32) {
                var yy : i32 = 0
                while(yy < scale) {
                    var xx : i32 = 0
                    while(xx < scale) {
                        ov_blend(pix, w, h, x + col * scale + xx, y + row * scale + yy, c, alpha)
                        xx = xx + 1
                    }
                    yy = yy + 1
                }
            }
            col = col + 1
        }
        row = row + 1
    }
}

func ov_hex_draw(pix : &mut vector<u8>, w : u32, h : u32, x : i32, y : i32,
                 v : u32, c : Color, alpha : u8, scale : i32) {
    var digits : [8]u8 = zeroed<[8]u8>()
    var n = 0
    var val = v
    if(val == 0u32) { digits[0] = 48u8; n = 1 }
    while(val > 0u32 && n < 8) {
        var d = val & 15u32
        var dc : u8 = (48u32 + d) as u8
        if(d >= 10u32) { dc = (55u32 + d) as u8 } // uppercase A..F
        digits[n] = dc
        val = val >> 4u32
        n = n + 1
    }
    var i = n - 1
    var cx = x
    while(i >= 0) {
        ov_glyph_draw(pix, w, h, cx, y, unsafe(digits[i]), c, alpha, scale)
        cx = cx + 4 * scale
        i = i - 1
    }
}

func overlay_render(snap : &DebugSnapshot, mask : u32, base : Color, alpha : u8,
                    w : u32, h : u32, pix : &mut vector<u8>) {
    if(mask == 0u32) { return }
    // Overlay boxes use semantic node bounds transformed to device space.
    var s = 1.0f
    if(snap.host.scale > 0.0f) { s = snap.host.scale }
    var i : size_t = 0u
    while(i < snap.nodes.size()) {
        unsafe {
            var n = snap.nodes.get_ptr(i)
            var dr = Rect.new(n.bounds.x * s, n.bounds.y * s, n.bounds.w * s, n.bounds.h * s)
            if((mask & OV_BOXES) != 0u32) {
                ov_outline(pix, w, h, dr, base, alpha, 1)
            }
            if((mask & OV_SEMANTICS) != 0u32) {
                var c = Color { r : base.r, g : base.g, b : base.b, a : base.a }
                ov_hex_draw(pix, w, h, ov_floor(dr.x) as i32 + 2, ov_floor(dr.y) as i32 + 2,
                    n.index, c, alpha, 2)
            }
            if((mask & OV_FOCUS) != 0u32) {
                if(n.focused) {
                    ov_outline(pix, w, h, dr, Color { r : 255u8, g : 220u8, b : 0u8, a : 255u8 }, alpha, 3)
                } else if(n.focusable) {
                    ov_fill(pix, w, h, Rect.new(dr.x, dr.y, 4.0f * s, 4.0f * s),
                        Color { r : 0u8, g : 200u8, b : 255u8, a : 255u8 }, alpha)
                }
            }
        }
        i = i + 1u
    }
    if((mask & OV_LAYOUT) != 0u32) {
        var li : size_t = 0u
        while(li < snap.layout.size()) {
            unsafe {
                var lr = snap.layout.get_ptr(li)[0].rect
                ov_outline(pix, w, h, Rect.new(lr.x * s, lr.y * s, lr.w * s, lr.h * s),
                    Color { r : 0u8, g : 255u8, b : 120u8, a : 255u8 }, alpha / 2u8, 1)
            }
            li = li + 1u
        }
    }
    if((mask & OV_TEXT) != 0u32) {
        var ti : size_t = 0u
        while(ti < snap.layout.size()) {
            unsafe {
                var lr = snap.layout.get_ptr(ti)[0]
                if(lr.has_baseline) {
                    var r = lr.rect
                    var by = ov_floor(lr.baseline * s) as i32
                    ov_hline(pix, w, h, ov_floor(r.x * s) as i32, ov_ceil(r.x2() * s) as i32 - 1, by,
                        Color { r : 255u8, g : 0u8, b : 255u8, a : 255u8 }, alpha)
                    ov_vline(pix, w, h, ov_floor(r.x * s) as i32, by - 2, by + 2,
                        Color { r : 255u8, g : 0u8, b : 255u8, a : 255u8 }, alpha)
                    ov_vline(pix, w, h, ov_ceil(r.x2() * s) as i32 - 1, by - 2, by + 2,
                        Color { r : 255u8, g : 0u8, b : 255u8, a : 255u8 }, alpha)
                }
            }
            ti = ti + 1u
        }
    }
    if((mask & OV_DAMAGE) != 0u32) {
        var di : size_t = 0u
        while(di < snap.damage.size()) {
            unsafe {
                var dr = snap.damage.get_ptr(di)[0]
                ov_fill(pix, w, h, Rect.new(dr.x * s, dr.y * s, dr.w * s, dr.h * s),
                    Color { r : 255u8, g : 96u8, b : 0u8, a : 255u8 }, 40u8)
            }
            di = di + 1u
        }
    }
    if((mask & OV_FPS) != 0u32) {
        // Real achieved fps bar, capped at 120fps, bottom-right.
        var fps = snap.fps
        if(fps < 0.0) { fps = 0.0 }
        if(fps > 120.0) { fps = 120.0 }
        var bar_w = (w as double * fps / 120.0) as u32
        if(bar_w > 0u32) {
            ov_fill(pix, w, h, Rect.new(0.0f, (h as float) - 6.0f, bar_w as float, 6.0f),
                Color { r : 0u8, g : 255u8, b : 0u8, a : 255u8 }, alpha)
        }
        ov_hex_draw(pix, w, h, 4, (h as i32) - 22, (fps as u32),
            Color { r : 255u8, g : 255u8, b : 255u8, a : 255u8 }, alpha, 2)
    }
}

// --- P5.5 live inspector font/panel ---------------------------------------
// A real 5x7 bitmap font drawn into the same RGBA frame buffer the app
// presents. The panel is not a GTK widget, so server screenshots and the live
// frame agree and the panel costs no extra window/event routing.
func ov_rows7(a : u64, b : u64, c : u64, d : u64, e : u64, f : u64, g : u64) : u64 {
    return (a << 30u64) | (b << 25u64) | (c << 20u64) | (d << 15u64) | (e << 10u64) | (f << 5u64) | g
}

func ov_glyph7(ch : u8) : u64 {
    if(ch == 65u8) { return ov_rows7(14u64,17u64,17u64,31u64,17u64,17u64,17u64) } // A
    if(ch == 66u8) { return ov_rows7(30u64,17u64,17u64,30u64,17u64,17u64,30u64) } // B
    if(ch == 67u8) { return ov_rows7(14u64,17u64,16u64,16u64,16u64,17u64,14u64) } // C
    if(ch == 68u8) { return ov_rows7(30u64,17u64,17u64,17u64,17u64,17u64,30u64) } // D
    if(ch == 69u8) { return ov_rows7(31u64,16u64,16u64,30u64,16u64,16u64,31u64) } // E
    if(ch == 70u8) { return ov_rows7(31u64,16u64,16u64,30u64,16u64,16u64,16u64) } // F
    if(ch == 71u8) { return ov_rows7(14u64,17u64,16u64,23u64,17u64,17u64,14u64) } // G
    if(ch == 72u8) { return ov_rows7(17u64,17u64,17u64,31u64,17u64,17u64,17u64) } // H
    if(ch == 73u8) { return ov_rows7(31u64,4u64,4u64,4u64,4u64,4u64,31u64) } // I
    if(ch == 74u8) { return ov_rows7(7u64,2u64,2u64,2u64,2u64,18u64,12u64) } // J
    if(ch == 75u8) { return ov_rows7(17u64,18u64,20u64,24u64,20u64,18u64,17u64) } // K
    if(ch == 76u8) { return ov_rows7(16u64,16u64,16u64,16u64,16u64,16u64,31u64) } // L
    if(ch == 77u8) { return ov_rows7(17u64,27u64,21u64,21u64,17u64,17u64,17u64) } // M
    if(ch == 78u8) { return ov_rows7(17u64,25u64,21u64,19u64,17u64,17u64,17u64) } // N
    if(ch == 79u8) { return ov_rows7(14u64,17u64,17u64,17u64,17u64,17u64,14u64) } // O
    if(ch == 80u8) { return ov_rows7(30u64,17u64,17u64,30u64,16u64,16u64,16u64) } // P
    if(ch == 81u8) { return ov_rows7(14u64,17u64,17u64,17u64,21u64,18u64,13u64) } // Q
    if(ch == 82u8) { return ov_rows7(30u64,17u64,17u64,30u64,20u64,18u64,17u64) } // R
    if(ch == 83u8) { return ov_rows7(15u64,16u64,16u64,14u64,1u64,1u64,30u64) } // S
    if(ch == 84u8) { return ov_rows7(31u64,4u64,4u64,4u64,4u64,4u64,4u64) } // T
    if(ch == 85u8) { return ov_rows7(17u64,17u64,17u64,17u64,17u64,17u64,14u64) } // U
    if(ch == 86u8) { return ov_rows7(17u64,17u64,17u64,17u64,17u64,10u64,4u64) } // V
    if(ch == 87u8) { return ov_rows7(17u64,17u64,17u64,21u64,21u64,21u64,10u64) } // W
    if(ch == 88u8) { return ov_rows7(17u64,17u64,10u64,4u64,10u64,17u64,17u64) } // X
    if(ch == 89u8) { return ov_rows7(17u64,17u64,10u64,4u64,4u64,4u64,4u64) } // Y
    if(ch == 90u8) { return ov_rows7(31u64,1u64,2u64,4u64,8u64,16u64,31u64) } // Z
    if(ch == 48u8) { return ov_rows7(14u64,17u64,19u64,21u64,25u64,17u64,14u64) } // 0
    if(ch == 49u8) { return ov_rows7(4u64,12u64,4u64,4u64,4u64,4u64,14u64) } // 1
    if(ch == 50u8) { return ov_rows7(14u64,17u64,1u64,2u64,4u64,8u64,31u64) } // 2
    if(ch == 51u8) { return ov_rows7(31u64,2u64,4u64,2u64,1u64,17u64,14u64) } // 3
    if(ch == 52u8) { return ov_rows7(2u64,6u64,10u64,18u64,31u64,2u64,2u64) } // 4
    if(ch == 53u8) { return ov_rows7(31u64,16u64,30u64,1u64,1u64,17u64,14u64) } // 5
    if(ch == 54u8) { return ov_rows7(6u64,8u64,16u64,30u64,17u64,17u64,14u64) } // 6
    if(ch == 55u8) { return ov_rows7(31u64,1u64,2u64,4u64,8u64,8u64,8u64) } // 7
    if(ch == 56u8) { return ov_rows7(14u64,17u64,17u64,14u64,17u64,17u64,14u64) } // 8
    if(ch == 57u8) { return ov_rows7(14u64,17u64,17u64,15u64,1u64,2u64,12u64) } // 9
    if(ch == 46u8) { return ov_rows7(0u64,0u64,0u64,0u64,0u64,6u64,6u64) } // .
    if(ch == 58u8) { return ov_rows7(0u64,6u64,6u64,0u64,6u64,6u64,0u64) } // :
    if(ch == 45u8) { return ov_rows7(0u64,0u64,0u64,31u64,0u64,0u64,0u64) } // -
    if(ch == 95u8) { return ov_rows7(0u64,0u64,0u64,0u64,0u64,0u64,31u64) } // _
    if(ch == 47u8) { return ov_rows7(1u64,2u64,2u64,4u64,8u64,8u64,16u64) } // /
    if(ch == 44u8) { return ov_rows7(0u64,0u64,0u64,0u64,6u64,6u64,8u64) } // ,
    if(ch == 40u8) { return ov_rows7(2u64,4u64,8u64,8u64,8u64,4u64,2u64) } // (
    if(ch == 41u8) { return ov_rows7(8u64,4u64,2u64,2u64,2u64,4u64,8u64) } // )
    if(ch == 91u8) { return ov_rows7(14u64,8u64,8u64,8u64,8u64,8u64,14u64) } // [
    if(ch == 93u8) { return ov_rows7(14u64,2u64,2u64,2u64,2u64,2u64,14u64) } // ]
    if(ch == 61u8) { return ov_rows7(0u64,0u64,31u64,0u64,31u64,0u64,0u64) } // =
    if(ch == 43u8) { return ov_rows7(0u64,4u64,4u64,31u64,4u64,4u64,0u64) } // +
    if(ch == 33u8) { return ov_rows7(4u64,4u64,4u64,4u64,4u64,0u64,4u64) } // !
    if(ch == 63u8) { return ov_rows7(14u64,17u64,1u64,2u64,4u64,0u64,4u64) } // ?
    if(ch == 35u8) { return ov_rows7(10u64,10u64,31u64,10u64,31u64,10u64,10u64) } // #
    if(ch == 42u8) { return ov_rows7(0u64,21u64,14u64,31u64,14u64,21u64,0u64) } // *
    if(ch == 60u8) { return ov_rows7(2u64,4u64,8u64,16u64,8u64,4u64,2u64) } // <
    if(ch == 62u8) { return ov_rows7(8u64,4u64,2u64,1u64,2u64,4u64,8u64) } // >
    return 0u64
}

func ov_glyph7_draw(pix : &mut vector<u8>, w : u32, h : u32, x : i32, y : i32,
                    ch : u8, c : Color, alpha : u8, scale : i32) {
    var bits = ov_glyph7(ch)
    if(bits == 0u64) { return }
    var row : i32 = 0
    while(row < 7) {
        var col : i32 = 0
        while(col < 5) {
            var bit = (bits >> (((6 - row) * 5 + (4 - col)) as u32)) & 1u64
            if(bit != 0u64) {
                var yy : i32 = 0
                while(yy < scale) {
                    var xx : i32 = 0
                    while(xx < scale) {
                        ov_blend(pix, w, h, x + col * scale + xx, y + row * scale + yy, c, alpha)
                        xx = xx + 1
                    }
                    yy = yy + 1
                }
            }
            col = col + 1
        }
        row = row + 1
    }
}

func ov_text_run(pix : &mut vector<u8>, w : u32, h : u32, x : i32, y : i32,
                 text : string_view, c : Color, alpha : u8, scale : i32) {
    var cx = x
    var i : size_t = 0u
    while(i < text.size()) {
        var ch = unsafe(text.data()[i]) as u8
        if(ch >= 97u8 && ch <= 122u8) { ch = ch - 32u8 }
        ov_glyph7_draw(pix, w, h, cx, y, ch, c, alpha, scale)
        cx = cx + 6 * scale
        i = i + 1u
    }
}

func ov_text_u32(pix : &mut vector<u8>, w : u32, h : u32, x : i32, y : i32,
                 value : u64, c : Color, alpha : u8, scale : i32) {
    var digits : [32]u8 = zeroed<[32]u8>()
    var n : i32 = 0
    var v = value
    if(v == 0u64) { digits[0] = 48u8; n = 1 }
    while(v > 0u64 && n < 32) {
        unsafe { digits[n] = (48u64 + (v % 10u64)) as u8 }
        v = v / 10u64
        n = n + 1
    }
    var cx = x
    var i = n - 1
    while(i >= 0) {
        ov_glyph7_draw(pix, w, h, cx, y, unsafe(digits[i]), c, alpha, scale)
        cx = cx + 6 * scale
        i = i - 1
    }
}

func ov_text_i32(pix : &mut vector<u8>, w : u32, h : u32, x : i32, y : i32,
                 value : i32, c : Color, alpha : u8, scale : i32) {
    if(value < 0) {
        ov_glyph7_draw(pix, w, h, x, y, 45u8, c, alpha, scale)
        ov_text_u32(pix, w, h, x + 6 * scale, y, (0i32 - value) as u64, c, alpha, scale)
    } else {
        ov_text_u32(pix, w, h, x, y, value as u64, c, alpha, scale)
    }
}

func ov_text_hex64(pix : &mut vector<u8>, w : u32, h : u32, x : i32, y : i32,
                   value : u64, c : Color, alpha : u8, scale : i32) {
    var cx = x
    var shift : u32 = 60u32
    var i : u32 = 0u32
    while(i < 16u32) {
        var d = ((value >> shift) & 15u64) as u8
        var ch : u8 = (48u32 + d as u32) as u8
        if(d >= 10u8) { ch = (55u32 + d as u32) as u8 } // uppercase A..F
        ov_glyph7_draw(pix, w, h, cx, y, ch, c, alpha, scale)
        cx = cx + 6 * scale
        if(shift == 0u32) { break }
        shift = shift - 4u32
        i = i + 1u32
    }
}

func if_i32_digits(v : u64) : i32 {
    if(v == 0u64) { return 1 }
    var n : i32 = 0
    var x = v
    while(x > 0u64) { x = x / 10u64; n = n + 1 }
    return n
}

// Character width of a signed integer including a leading '-'.
func ov_i32_chars(v : i32) : i32 {
    if(v < 0) {
        return if_i32_digits((0i32 - v) as u64) + 1
    }
    return if_i32_digits(v as u64)
}

func ov_device_rect(n : &ui_internal::SemanticsNode, scale : float) : Rect {
    if(n.device_bounds.w > 0.0f && n.device_bounds.h > 0.0f) { return n.device_bounds }
    return Rect.new(n.bounds.x * scale, n.bounds.y * scale, n.bounds.w * scale, n.bounds.h * scale)
}

func inspector_find_node(tree : &ui_internal::SemanticsTree, st : &InspectorHostState) : i32 {
    if(!st.has_selection) { return -1i32 }
    var tv = st.sel_test_id.to_view()
    var i : size_t = 0u
    var count = ui_internal::semantics_count(tree)
    while(i < count as size_t) {
        var n = ui_internal::semantics_node_at(tree, i as u32)
        if(n.key.hash() == st.sel_key_hash && n.key.tag() == st.sel_key_tag && n.key.id() == st.sel_key_id) {
            return i as i32
        }
        i = i + 1u
    }
    if(tv.size() > 0u) {
        i = 0u
        while(i < count as size_t) {
            var n = ui_internal::semantics_node_at(tree, i as u32)
            if(n.test_id.equals(&tv)) { return i as i32 }
            i = i + 1u
        }
    }
    return -1i32
}

// P5.1: resolve a queued highlight against the live tree. Durable Key identity
// is preferred so a rebuild between request and draw does not miss; the
// snapshot index/generation is the fallback for nodes with no usable key.
func highlight_find_index(tree : &ui_internal::SemanticsTree, index : u32, generation : u32,
                          key_hash : u64, key_tag : u64, key_id : u64) : i32 {
    var count = ui_internal::semantics_count(tree)
    var have_key = !(key_hash == 0u64 && key_tag == 0u64 && key_id == 0u64)
    var i : size_t = 0u
    while(i < count as size_t) {
        var n = ui_internal::semantics_node_at(tree, i as u32)
        if(have_key) {
            if(n.key.hash() == key_hash && n.key.tag() == key_tag && n.key.id() == key_id) {
                return i as i32
            }
        } else if(n.id.index() == index && n.id.generation() == generation) {
            return i as i32
        }
        i = i + 1u
    }
    if(have_key) {
        i = 0u
        while(i < count as size_t) {
            var n = ui_internal::semantics_node_at(tree, i as u32)
            if(n.id.index() == index && n.id.generation() == generation) { return i as i32 }
            i = i + 1u
        }
    }
    return -1i32
}

func inspector_draw_swatch(pix : &mut vector<u8>, w : u32, h : u32, x : i32, y : i32,
                           c : Color, alpha : u8, size : i32) {
    ov_fill(pix, w, h, Rect.new(x as float, y as float, size as float, size as float), c, alpha)
}

// Draw the live inspector. `st` is a copy taken under the debug mutex; the
// arrays below are fixed-size copies of the real rings, so rendering never
// touches the socket-thread state or allocates.
func inspector_draw_live(pix : &mut vector<u8>, w : u32, h : u32,
                         tree : &ui_internal::SemanticsTree, layout : &ui_internal::LayoutState,
                         theme : &Theme, damage : &[Rect], scale : float,
                         st : &InspectorHostState, logs : *char,
                         log_levels : *u8, log_count : u32,
                         fps_us : *float, fps_count : u32, frame : u64, fps : double) {
    if(!st.enabled || st.mask == 0u32) { return }
    var mask = st.mask
    var s = scale
    if(s <= 0.0f) { s = 1.0f }
    // Layer: layout boxes (semantic node bounds).
    if((mask & OV_BOXES) != 0u32) {
        var i : size_t = 0u
        var count = ui_internal::semantics_count(tree)
        while(i < count as size_t && i < INSPECTOR_NODE_CAP as size_t) {
            var n = ui_internal::semantics_node_at(tree, i as u32)
            ov_outline(pix, w, h, ov_device_rect(&n, s), st.color, st.alpha, 1)
            i = i + 1u
        }
    }
    // Layer: semantic ids and keys/test ids.
    if((mask & OV_SEMANTICS) != 0u32) {
        var i : size_t = 0u
        while(i < ui_internal::semantics_count(tree) as size_t && i < INSPECTOR_ID_CAP as size_t) {
            var n = ui_internal::semantics_node_at(tree, i as u32)
            var dr = ov_device_rect(&n, s)
            ov_text_hex64(pix, w, h, ov_floor(dr.x) as i32 + 2, ov_floor(dr.y) as i32 + 2,
                n.id.index() as u64, st.color, st.alpha, 1)
            i = i + 1u
        }
    }
    if((mask & OV_KEYS) != 0u32) {
        var shown : u32 = 0u32
        var i : size_t = 0u
        while(i < ui_internal::semantics_count(tree) as size_t) {
            var n = ui_internal::semantics_node_at(tree, i as u32)
            if(n.test_id.size() > 0u && shown < 64u32) {
                var dr = ov_device_rect(&n, s)
                ov_text_run(pix, w, h, ov_floor(dr.x) as i32 + 2, ov_floor(dr.y) as i32 + 14,
                    n.test_id, Color { r : 120u8, g : 255u8, b : 170u8, a : 255u8 }, st.alpha, 1)
                shown = shown + 1u32
            }
            if(st.has_selection && n.key.hash() == st.sel_key_hash &&
               n.key.tag() == st.sel_key_tag && n.key.id() == st.sel_key_id) {
                var dr = ov_device_rect(&n, s)
                ov_text_run(pix, w, h, ov_floor(dr.x) as i32 + 2, ov_floor(dr.y) as i32 + 24,
                    string_view("KEY"), Color { r : 255u8, g : 220u8, b : 0u8, a : 255u8 }, st.alpha, 1)
                ov_text_hex64(pix, w, h, ov_floor(dr.x) as i32 + 2 + 6 * 4, ov_floor(dr.y) as i32 + 24,
                    n.key.hash(), Color { r : 255u8, g : 220u8, b : 0u8, a : 255u8 }, st.alpha, 1)
            }
            i = i + 1u
        }
    }
    // Layer: focus + tab order.
    if((mask & OV_FOCUS) != 0u32) {
        var tab : u32 = 0u32
        var i : size_t = 0u
        while(i < ui_internal::semantics_count(tree) as size_t && i < INSPECTOR_NODE_CAP as size_t) {
            var n = ui_internal::semantics_node_at(tree, i as u32)
            var dr = ov_device_rect(&n, s)
            if(n.semantics.states.focused) {
                ov_outline(pix, w, h, dr, Color { r : 255u8, g : 220u8, b : 0u8, a : 255u8 }, st.alpha, 3)
            } else if(n.focusable) {
                ov_fill(pix, w, h, Rect.new(dr.x, dr.y, 4.0f * s, 4.0f * s),
                    Color { r : 0u8, g : 200u8, b : 255u8, a : 255u8 }, st.alpha)
            }
            if(n.focusable) {
                ov_text_u32(pix, w, h, ov_floor(dr.x) as i32 + 2, ov_floor(dr.y) as i32 + 24,
                    tab as u64, Color { r : 0u8, g : 200u8, b : 255u8, a : 255u8 }, st.alpha, 1)
                tab = tab + 1u32
            }
            i = i + 1u
        }
    }
    // Layer: layout rects and text baselines/metrics.
    if((mask & OV_LAYOUT) != 0u32) {
        var li : u32 = 0u32
        var lc = ui_internal::layout_node_count(layout)
        while(li < lc && li < INSPECTOR_NODE_CAP) {
            var lr = ui_internal::layout_rect_at(layout, li)
            if(lr.is_some()) {
                var rr = Rect.zero()
                switch(lr) { Some(v) => { rr = v } None() => { } }
                ov_outline(pix, w, h, Rect.new(rr.x * s, rr.y * s, rr.w * s, rr.h * s),
                    Color { r : 0u8, g : 255u8, b : 120u8, a : 255u8 }, st.alpha / 2u8, 1)
            }
            li = li + 1u32
        }
    }
    if((mask & OV_TEXT) != 0u32) {
        var li : u32 = 0u32
        var lc = ui_internal::layout_node_count(layout)
        while(li < lc && li < INSPECTOR_NODE_CAP) {
            var bl = ui_internal::layout_baseline_at(layout, li)
            if(bl.is_some()) {
                var bv : float = 0.0f
                switch(bl) { Some(v) => { bv = v } None() => { } }
                var lr = ui_internal::layout_rect_at(layout, li)
                if(lr.is_some()) {
                    var rr = Rect.zero()
                    switch(lr) { Some(v) => { rr = v } None() => { } }
                    var by = ov_floor(bv * s) as i32
                    ov_hline(pix, w, h, ov_floor(rr.x * s) as i32, ov_ceil(rr.x2() * s) as i32 - 1, by,
                        Color { r : 255u8, g : 0u8, b : 255u8, a : 255u8 }, st.alpha)
                    ov_vline(pix, w, h, ov_floor(rr.x * s) as i32, by - 2, by + 2,
                        Color { r : 255u8, g : 0u8, b : 255u8, a : 255u8 }, st.alpha)
                    ov_vline(pix, w, h, ov_ceil(rr.x2() * s) as i32 - 1, by - 2, by + 2,
                        Color { r : 255u8, g : 0u8, b : 255u8, a : 255u8 }, st.alpha)
                }
            }
            li = li + 1u32
        }
    }
    // Layer: real damage rects (device space, already presented this frame).
    if((mask & OV_DAMAGE) != 0u32) {
        // Outlines, not full fills: a full-frame damage rect would otherwise
        // blend every device pixel and dominate the overlay cost.
        var di : size_t = 0u
        while(di < damage.size()) {
            var dr = unsafe(damage.data()[di])
            ov_outline(pix, w, h, dr, Color { r : 255u8, g : 96u8, b : 0u8, a : 255u8 }, 60u8, 2)
            di = di + 1u
        }
    }
    // Layer: fps + frame graph legend.
    if((mask & OV_FPS) != 0u32) {
        var f = fps
        if(f < 0.0) { f = 0.0 }
        if(f > 120.0) { f = 120.0 }
        var bar_w = (w as double * f / 120.0) as u32
        if(bar_w > 0u32) {
            ov_fill(pix, w, h, Rect.new(0.0f, (h as float) - 6.0f, bar_w as float, 6.0f),
                Color { r : 0u8, g : 255u8, b : 0u8, a : 255u8 }, st.alpha)
        }
        ov_text_run(pix, w, h, 4, (h as i32) - 26, string_view("FPS"), st.color, st.alpha, 2)
        ov_text_u32(pix, w, h, 4 + 6 * 2 * 4, (h as i32) - 26, f as u64, st.color, st.alpha, 2)
    }
    // Layer: token/colour swatches. Theme tokens on the left; node fg/bg
    // swatches on each semantic box.
    if((mask & OV_TOKENS) != 0u32) {
        var tx : i32 = 6
        var ty : i32 = 6
        inspector_draw_swatch(pix, w, h, tx, ty, theme.color(ColorToken.Surface), st.alpha, 10)
        inspector_draw_swatch(pix, w, h, tx + 12, ty, theme.color(ColorToken.OnSurface), st.alpha, 10)
        inspector_draw_swatch(pix, w, h, tx + 24, ty, theme.color(ColorToken.Primary), st.alpha, 10)
        inspector_draw_swatch(pix, w, h, tx + 36, ty, theme.color(ColorToken.OnPrimary), st.alpha, 10)
        inspector_draw_swatch(pix, w, h, tx + 48, ty, theme.color(ColorToken.Danger), st.alpha, 10)
        inspector_draw_swatch(pix, w, h, tx + 60, ty, theme.color(ColorToken.Success), st.alpha, 10)
        var i : size_t = 0u
        while(i < ui_internal::semantics_count(tree) as size_t && i < INSPECTOR_ID_CAP as size_t) {
            var n = ui_internal::semantics_node_at(tree, i as u32)
            var dr = ov_device_rect(&n, s)
            inspector_draw_swatch(pix, w, h, ov_floor(dr.x2()) as i32 - 12, ov_floor(dr.y) as i32 + 2, n.foreground, st.alpha, 4)
            inspector_draw_swatch(pix, w, h, ov_floor(dr.x2()) as i32 - 6, ov_floor(dr.y) as i32 + 2, n.background, st.alpha, 4)
            i = i + 1u
        }
    }
    // Layer: clip/overflow. Outline inherited clip rects and mark clipped
    // nodes, whose pixels are actually absent from the real frame.
    if((mask & OV_CLIP) != 0u32) {
        var i : size_t = 0u
        while(i < ui_internal::semantics_count(tree) as size_t && i < INSPECTOR_NODE_CAP as size_t) {
            var n = ui_internal::semantics_node_at(tree, i as u32)
            if(n.has_clip) {
                ov_outline(pix, w, h, Rect.new(n.clip.x * s, n.clip.y * s, n.clip.w * s, n.clip.h * s),
                    Color { r : 255u8, g : 120u8, b : 0u8, a : 255u8 }, st.alpha / 2u8, 1)
            }
            if(n.clipped) {
                var dr = ov_device_rect(&n, s)
                ov_outline(pix, w, h, dr, Color { r : 255u8, g : 0u8, b : 0u8, a : 255u8 }, st.alpha, 2)
            }
            i = i + 1u
        }
    }

    // Selection highlight: always visible while the inspector is on, even if
    // the boxes layer is disabled.
    var sel = inspector_find_node(tree, st)
    if(sel >= 0) {
        var sn = ui_internal::semantics_node_at(tree, sel as u32)
        var sr = ov_device_rect(&sn, s)
        ov_outline(pix, w, h, sr, Color { r : 255u8, g : 64u8, b : 200u8, a : 255u8 }, 255u8, 2)
        ov_text_run(pix, w, h, ov_floor(sr.x) as i32 + 2, ov_floor(sr.y2()) as i32 + 4,
            string_view("SELECTED"), Color { r : 255u8, g : 64u8, b : 200u8, a : 255u8 }, 255u8, 2)
    }

    if((mask & OV_PANEL) == 0u32 || !st.panel) { return }

    // Panel: right side, dark translucent card. Text is the real selected
    // node/test id/role/name/bounds/states/actions/parent/children/path plus
    // the bounded event ring and the real frame-time graph.
    var fs : i32 = 3
    if(s < 1.5f) { fs = 2 }
    var pad : i32 = 8 * fs
    var pw : i32 = 340 * (s as i32)
    if(pw > (w as i32) - 16) { pw = (w as i32) - 16 }
    if(pw < 220) { pw = 220 }
    var px0 : i32 = (w as i32) - pw
    if(px0 < 0) { px0 = 0 }
    var py0 : i32 = 0
    var ph : i32 = h as i32
    ov_fill_solid(pix, w, h, Rect.new(px0 as float, py0 as float, pw as float, ph as float),
        Color { r : 12u8, g : 14u8, b : 18u8, a : 245u8 }, st.alpha)
    ov_outline(pix, w, h, Rect.new(px0 as float, py0 as float, pw as float, ph as float),
        Color { r : 0u8, g : 220u8, b : 255u8, a : 255u8 }, st.alpha, 1)
    var tx : i32 = px0 + pad
    var ty : i32 = py0 + pad
    var line : i32 = 9 * fs
    var white = Color { r : 235u8, g : 240u8, b : 245u8, a : 255u8 }
    var muted = Color { r : 160u8, g : 172u8, b : 184u8, a : 255u8 }
    var labelc = Color { r : 0u8, g : 220u8, b : 255u8, a : 255u8 }
    ov_text_run(pix, w, h, tx, ty, string_view("INSPECTOR"), labelc, st.alpha, fs); ty = ty + line
    ov_text_run(pix, w, h, tx, ty, string_view("F12 TOGGLE  ESC CLOSE"), muted, st.alpha, fs); ty = ty + line
    ov_text_run(pix, w, h, tx, ty, string_view("FRAME"), muted, st.alpha, fs)
    ov_text_u32(pix, w, h, tx + 6 * fs * 6, ty, frame, white, st.alpha, fs)
    ov_text_run(pix, w, h, tx + 6 * fs * 6 + 6 * fs * 7, ty, string_view("FPS"), muted, st.alpha, fs)
    ov_text_u32(pix, w, h, tx + 6 * fs * 6 + 6 * fs * 7 + 6 * fs * 4, ty, fps as u64, white, st.alpha, fs)
    ty = ty + line

    if(sel < 0) {
        ov_text_run(pix, w, h, tx, ty, string_view("PICK A NODE WITH POINTER"), muted, st.alpha, fs); ty = ty + line
    } else {
        var n = ui_internal::semantics_node_at(tree, sel as u32)
        ov_text_run(pix, w, h, tx, ty, string_view("KEY 0X"), labelc, st.alpha, fs)
        ov_text_hex64(pix, w, h, tx + 6 * fs * 6, ty, n.key.hash(), white, st.alpha, fs)
        ty = ty + line
        ov_text_run(pix, w, h, tx, ty, string_view("TAG"), muted, st.alpha, fs)
        ov_text_u32(pix, w, h, tx + 6 * fs * 4, ty, n.key.tag(), white, st.alpha, fs)
        ov_text_run(pix, w, h, tx + 6 * fs * 4 + 6 * fs * 8, ty, string_view("ID"), muted, st.alpha, fs)
        ov_text_u32(pix, w, h, tx + 6 * fs * 4 + 6 * fs * 10, ty, n.key.id(), white, st.alpha, fs)
        ty = ty + line
        ov_text_run(pix, w, h, tx, ty, string_view("TEST"), labelc, st.alpha, fs)
        if(n.test_id.size() > 0u) {
            ov_text_run(pix, w, h, tx + 6 * fs * 5, ty, n.test_id, white, st.alpha, fs)
        } else {
            ov_text_run(pix, w, h, tx + 6 * fs * 5, ty, string_view("-"), muted, st.alpha, fs)
        }
        ty = ty + line
        ov_text_run(pix, w, h, tx, ty, string_view("ROLE"), labelc, st.alpha, fs)
        ov_text_run(pix, w, h, tx + 6 * fs * 5, ty, ui_internal::semantics_role_name(n.semantics.role), white, st.alpha, fs)
        ty = ty + line
        ov_text_run(pix, w, h, tx, ty, string_view("NAME"), labelc, st.alpha, fs)
        var sec = n.semantics.secure
        var nm = n.semantics.label
        if(nm.size() == 0u) { nm = n.semantics.value }
        if(nm.size() == 0u) { nm = n.semantics.alt }
        if(nm.size() == 0u) { nm = n.semantics.description }
        if(sec && nm.size() > 0u) { nm = string_view("[REDACTED]") }
        if(nm.size() > 0u) { ov_text_run(pix, w, h, tx + 6 * fs * 5, ty, nm, white, st.alpha, fs) }
        ty = ty + line
        if(!sec && n.semantics.value.size() > 0u) {
            ov_text_run(pix, w, h, tx, ty, string_view("VALUE"), labelc, st.alpha, fs)
            ov_text_run(pix, w, h, tx + 6 * fs * 6, ty, n.semantics.value, white, st.alpha, fs)
            ty = ty + line
        }
        if(!sec && n.semantics.description.size() > 0u) {
            ov_text_run(pix, w, h, tx, ty, string_view("DESC"), labelc, st.alpha, fs)
            ov_text_run(pix, w, h, tx + 6 * fs * 5, ty, n.semantics.description, white, st.alpha, fs)
            ty = ty + line
        }
        ov_text_run(pix, w, h, tx, ty, string_view("BOUNDS"), labelc, st.alpha, fs)
        var bx = tx + 6 * fs * 7
        var bxx = n.bounds.x as i32
        var bxy = n.bounds.y as i32
        var bxw = n.bounds.w as i32
        var bxh = n.bounds.h as i32
        ov_text_i32(pix, w, h, bx, ty, bxx, white, st.alpha, fs)
        bx = bx + 6 * fs * (ov_i32_chars(bxx) + 2)
        ov_text_i32(pix, w, h, bx, ty, bxy, white, st.alpha, fs)
        bx = bx + 6 * fs * (ov_i32_chars(bxy) + 2)
        ov_text_i32(pix, w, h, bx, ty, bxw, white, st.alpha, fs)
        bx = bx + 6 * fs * (ov_i32_chars(bxw) + 2)
        ov_text_i32(pix, w, h, bx, ty, bxh, white, st.alpha, fs)
        ty = ty + line
        ov_text_run(pix, w, h, tx, ty, string_view("STATES"), labelc, st.alpha, fs)
        var sx = tx + 6 * fs * 7
        if(n.semantics.states.focusable) { ov_text_run(pix, w, h, sx, ty, string_view("FOC"), white, st.alpha, fs); sx = sx + 6 * fs * 4 }
        if(n.semantics.states.focused) { ov_text_run(pix, w, h, sx, ty, string_view("FCS"), white, st.alpha, fs); sx = sx + 6 * fs * 4 }
        if(n.semantics.states.disabled) { ov_text_run(pix, w, h, sx, ty, string_view("DIS"), white, st.alpha, fs); sx = sx + 6 * fs * 4 }
        if(n.semantics.states.checked) { ov_text_run(pix, w, h, sx, ty, string_view("CHK"), white, st.alpha, fs); sx = sx + 6 * fs * 4 }
        if(n.semantics.states.selected) { ov_text_run(pix, w, h, sx, ty, string_view("SEL"), white, st.alpha, fs); sx = sx + 6 * fs * 4 }
        if(n.semantics.states.expanded) { ov_text_run(pix, w, h, sx, ty, string_view("EXP"), white, st.alpha, fs); sx = sx + 6 * fs * 4 }
        if(n.clipped) { ov_text_run(pix, w, h, sx, ty, string_view("CLP"), white, st.alpha, fs) }
        ty = ty + line
        ov_text_run(pix, w, h, tx, ty, string_view("ACTIONS"), labelc, st.alpha, fs)
        var ax = tx + 6 * fs * 8
        if(n.semantics.actions.press) { ov_text_run(pix, w, h, ax, ty, string_view("PRS"), white, st.alpha, fs); ax = ax + 6 * fs * 4 }
        if(n.semantics.actions.focus) { ov_text_run(pix, w, h, ax, ty, string_view("FOC"), white, st.alpha, fs); ax = ax + 6 * fs * 4 }
        if(n.semantics.actions.set_value) { ov_text_run(pix, w, h, ax, ty, string_view("SET"), white, st.alpha, fs); ax = ax + 6 * fs * 4 }
        if(n.semantics.actions.scroll_into_view) { ov_text_run(pix, w, h, ax, ty, string_view("SCR"), white, st.alpha, fs); ax = ax + 6 * fs * 4 }
        ty = ty + line
        ov_text_run(pix, w, h, tx, ty, string_view("PARENT"), labelc, st.alpha, fs)
        ov_text_i32(pix, w, h, tx + 6 * fs * 7, ty, n.parent, white, st.alpha, fs)
        var child_count : u32 = 0u32
        var ci : size_t = 0u
        while(ci < ui_internal::semantics_count(tree) as size_t) {
            var cn = ui_internal::semantics_node_at(tree, ci as u32)
            if(cn.parent == sel as i32) { child_count = child_count + 1u32 }
            ci = ci + 1u
        }
        ov_text_run(pix, w, h, tx + 6 * fs * 16, ty, string_view("CHILDREN"), labelc, st.alpha, fs)
        ov_text_u32(pix, w, h, tx + 6 * fs * 25, ty, child_count as u64, white, st.alpha, fs)
        ty = ty + line
        ov_text_run(pix, w, h, tx, ty, string_view("PATH"), labelc, st.alpha, fs)
        var px = tx + 6 * fs * 5
        var cur = n.parent
        var steps : u32 = 0u32
        while(cur >= 0 && steps < 5u32) {
            ov_text_i32(pix, w, h, px, ty, cur, muted, st.alpha, fs)
            px = px + 6 * fs * 6
            var pn = ui_internal::semantics_node_at(tree, cur as u32)
            cur = pn.parent
            steps = steps + 1u32
        }
        ty = ty + line
        ov_text_run(pix, w, h, tx, ty, string_view("FOCUS"), labelc, st.alpha, fs)
        var focus_ix : i32 = -1i32
        var fxi : size_t = 0u
        while(fxi < ui_internal::semantics_count(tree) as size_t) {
            var fn = ui_internal::semantics_node_at(tree, fxi as u32)
            if(fn.semantics.states.focused) { focus_ix = fxi as i32; break }
            fxi = fxi + 1u
        }
        if(focus_ix >= 0) {
            ov_text_i32(pix, w, h, tx + 6 * fs * 6, ty, focus_ix, white, st.alpha, fs)
        } else {
            ov_text_run(pix, w, h, tx + 6 * fs * 6, ty, string_view("-"), muted, st.alpha, fs)
        }
        ty = ty + line
        ov_text_run(pix, w, h, tx, ty, string_view("FG/BG"), labelc, st.alpha, fs)
        inspector_draw_swatch(pix, w, h, tx + 6 * fs * 6, ty, n.foreground, st.alpha, 5 * fs)
        inspector_draw_swatch(pix, w, h, tx + 6 * fs * 6 + 6 * fs, ty, n.background, st.alpha, 5 * fs)
        ty = ty + line
    }

    // Recent real host log records (the same bounded ring log.tail reads).
    ov_text_run(pix, w, h, tx, ty, string_view("EVENTS"), labelc, st.alpha, fs); ty = ty + line
    var li : u32 = 0u32
    while(li < log_count && li < INSPECTOR_LOG_LINES) {
        var lv = unsafe(log_levels[li])
        var lc = white
        if(lv == LEVEL_ERROR) { lc = Color { r : 255u8, g : 96u8, b : 96u8, a : 255u8 } }
        else if(lv == LEVEL_WARN) { lc = Color { r : 255u8, g : 200u8, b : 80u8, a : 255u8 } }
        var lp = unsafe(logs + (li as size_t) * 96u)
        ov_text_run(pix, w, h, tx, ty, unsafe(string_view.make_no_len(lp)), lc, st.alpha, fs)
        ty = ty + line
        li = li + 1u32
    }

    // Real frame-time graph (last bounded perf samples), drawn from the same
    // numbers perf.stats percentiles use.
    ty = ty + line
    ov_text_run(pix, w, h, tx, ty, string_view("FRAME US GRAPH"), labelc, st.alpha, fs); ty = ty + line
    var graph_h : i32 = 40 * fs / 2
    var gx : i32 = tx
    var gw : i32 = px0 + pw - pad - tx
    if(gw > 8) {
        var maxv : float = 1.0f
        var gi : u32 = 0u32
        while(gi < fps_count) {
            var v = unsafe(fps_us[gi])
            if(v > maxv) { maxv = v }
            gi = gi + 1u32
        }
        var prev_x = gx
        var prev_y = ty + graph_h
        gi = 0u32
        while(gi < fps_count) {
            var v = unsafe(fps_us[gi])
            if(v < 0.0f) { v = 0.0f }
            var x = gx + ((gw * gi as i32) / (fps_count as i32))
            var y = ty + graph_h - ((v / maxv) * graph_h as float) as i32
            if(gi > 0u32) {
                ov_hline(pix, w, h, prev_x, x, prev_y, Color { r : 80u8, g : 220u8, b : 120u8, a : 255u8 }, st.alpha)
                ov_hline(pix, w, h, prev_x, x, y, Color { r : 80u8, g : 220u8, b : 120u8, a : 255u8 }, st.alpha)
            }
            ov_vline(pix, w, h, prev_x, prev_y, y, Color { r : 80u8, g : 220u8, b : 120u8, a : 255u8 }, st.alpha)
            prev_x = x; prev_y = y
            gi = gi + 1u32
        }
        ov_text_run(pix, w, h, gx, ty + graph_h + 2, string_view("MAX"), muted, st.alpha, fs)
        ov_text_u32(pix, w, h, gx + 6 * fs * 4, ty + graph_h + 2, maxv as u64, white, st.alpha, fs)
    }
}

func b64_char(v : u32) : char {
    if(v < 26u32) { return (65u32 + v) as char }
    if(v < 52u32) { return (97u32 + v - 26u32) as char }
    if(v < 62u32) { return (48u32 + v - 52u32) as char }
    if(v == 62u32) { return '+' }
    return '/'
}

func base64_encode(data : &[u8]) : string {
    var out = string()
    var n = data.size()
    unsafe {
        var i : size_t = 0u
        while(i + 3u <= n) {
            var v = ((data.data()[i] as u32) << 16u32) | ((data.data()[i + 1u] as u32) << 8u32) | (data.data()[i + 2u] as u32)
            out.append(b64_char((v >> 18u32) & 63u32))
            out.append(b64_char((v >> 12u32) & 63u32))
            out.append(b64_char((v >> 6u32) & 63u32))
            out.append(b64_char(v & 63u32))
            i = i + 3u
        }
        if(n - i == 1u) {
            var v = (data.data()[i] as u32) << 16u32
            out.append(b64_char((v >> 18u32) & 63u32))
            out.append(b64_char((v >> 12u32) & 63u32))
            out.append('=')
            out.append('=')
        } else if(n - i == 2u) {
            var v = ((data.data()[i] as u32) << 16u32) | ((data.data()[i + 1u] as u32) << 8u32)
            out.append(b64_char((v >> 18u32) & 63u32))
            out.append(b64_char((v >> 12u32) & 63u32))
            out.append(b64_char((v >> 6u32) & 63u32))
            out.append('=')
        }
    }
    return out
}

func png_from_rgba(width : u32, height : u32, pix : &vector<u8>) : Result<vector<u8>,UiError> {
    var made = image::Image.new_rgba(width as int, height as int)
    if(made is Result.Err) {
        return Result.Err<vector<u8>,UiError>(UiError.make(ErrorCode.Image, "png image allocation failed"))
    }
    var Ok(im) = made else return Result.Err<vector<u8>,UiError>(UiError.make(ErrorCode.Internal, "png image corrupt"))
    var need = (width as size_t) * (height as size_t) * 4u
    if(pix.size() < need) {
        return Result.Err<vector<u8>,UiError>(UiError.make(ErrorCode.Internal, "frame buffer too small"))
    }
    var dst = im.pixels_mut()
    unsafe { memcpy(dst.data() as *mut void, pix.data() as *mut void, need) }
    var enc = im.encode_png()
    if(enc is Result.Err) {
        return Result.Err<vector<u8>,UiError>(UiError.make(ErrorCode.Image, "png encode failed"))
    }
    var Ok(bytes) = enc else return Result.Err<vector<u8>,UiError>(UiError.make(ErrorCode.Internal, "png encode corrupt"))
    return Result.Ok<vector<u8>,UiError>(bytes)
}

func append_hash_hex(out : &mut string, h : u64) {
    var shift : u32 = 60u32
    var i : u32 = 0u32
    while(i < 16u32) {
        var d = ((h >> shift) & 15u64) as u8
        out.append(hex_digit(d))
        if(shift == 0u32) { break }
        shift = shift - 4u32
        i = i + 1u32
    }
}

func is_hex_id(v : string_view) : bool {
    if(v.size() == 0u) { return false }
    var i : size_t = 0u
    while(i < v.size()) {
        var c = unsafe(v.data()[i]) as u8
        if(!(c >= 48u8 && c <= 57u8) && !(c >= 97u8 && c <= 102u8) && !(c >= 65u8 && c <= 70u8)) { return false }
        i = i + 1u
    }
    return true
}

func path_is_sep(c : u8) : bool {
    if(c == 47u8) { return true }
    comptime if(def.windows) { if(c == 92u8) { return true } }
    return false
}

func path_has_dotdot(v : string_view) : bool {
    var start : size_t = 0u
    var i : size_t = 0u
    while(i <= v.size()) {
        var at_end = i == v.size()
        var c : u8 = 47u8
        if(!at_end) { c = unsafe(v.data()[i]) as u8 }
        if(path_is_sep(c)) {
            if(i - start == 2u && (unsafe(v.data()[start]) as u8) == 46u8 && (unsafe(v.data()[start + 1u]) as u8) == 46u8) {
                return true
            }
            start = i + 1u
        }
        i = i + 1u
    }
    return false
}

func path_has_bad_char(v : string_view) : bool {
    var i : size_t = 0u
    while(i < v.size()) {
        var c = unsafe(v.data()[i]) as u8
        if(c == 0u8 || c < 32u8) { return true }
        i = i + 1u
    }
    return false
}

func trim_trailing_slash(v : string_view) : string_view {
    var n = v.size()
    while(n > 1u) {
        var c = unsafe(v.data()[n - 1u]) as u8
        if(!path_is_sep(c)) { break }
        comptime if(def.windows) {
            // Keep a drive root ("C:/") intact.
            if(n == 3u) {
                var c0 = unsafe(v.data()[0]) as u8
                if(((c0 >= 65u8 && c0 <= 90u8) || (c0 >= 97u8 && c0 <= 122u8)) && (unsafe(v.data()[1]) as u8) == 58u8) { break }
            }
        }
        n = n - 1u
    }
    return v.subview(0u, n)
}

func win_is_letter(c : u8) : bool {
    return (c >= 65u8 && c <= 90u8) || (c >= 97u8 && c <= 122u8)
}

func win_upper_ascii(c : u8) : u8 {
    if(c >= 97u8 && c <= 122u8) { return c - 32u8 }
    return c
}

// Windows absolute path check (drive-letter or UNC), independent of the host.
func win_is_abs_path(v : string_view) : bool {
    if(v.size() >= 3u) {
        var c0 = unsafe(v.data()[0]) as u8
        var c1 = unsafe(v.data()[1]) as u8
        var c2 = unsafe(v.data()[2]) as u8
        if(win_is_letter(c0) && c1 == 58u8 && path_is_sep(c2)) { return true }
    }
    if(v.size() >= 2u) {
        var c0 = unsafe(v.data()[0]) as u8
        var c1 = unsafe(v.data()[1]) as u8
        if(path_is_sep(c0) && path_is_sep(c1)) { return true }
    }
    return false
}

// Pure-Chemical Windows lexical canonicalization: resolves separators, ".",
// and ".." components while preserving the drive/UNC root; returns empty when
// the path is not absolute or exceeds the bounded component stack.
func win_norm_path(v : string_view) : string {
    var out = string()
    comptime if(def.windows) {
        if(v.size() == 0u || v.size() > WIN_PATH_MAX_CHARS * 2u) { return out }
        if(!win_is_abs_path(v)) { return out }
        var data = v.data()
        var n = v.size()
        var prefix = string()
        var pos : size_t = 0u
        if(n >= 3u && win_is_letter(unsafe(data[0]) as u8) && (unsafe(data[1]) as u8) == 58u8) {
            prefix.append(win_upper_ascii(unsafe(data[0]) as u8) as char)
            prefix.append(':')
            prefix.append('/')
            pos = 3u
        } else {
            // UNC: server and share are the root components.
            pos = 2u
            var names : [2]string_view
            var got : u32 = 0u32
            while(pos < n && got < 2u32) {
                while(pos < n && path_is_sep(unsafe(data[pos]) as u8)) { pos = pos + 1u }
                if(pos >= n) { break }
                var start = pos
                while(pos < n && !path_is_sep(unsafe(data[pos]) as u8)) { pos = pos + 1u }
                var name_ptr = unsafe(data + start)
                names[got as size_t] = unsafe(string_view(name_ptr, pos - start))
                got = got + 1u32
            }
            if(got < 2u32) { return out }
            prefix.append_view(&string_view("//"))
            prefix.append_view(&names[0u])
            prefix.append('/')
            prefix.append_view(&names[1u])
            prefix.append('/')
        }
        var starts : [512]size_t
        var lens : [512]size_t
        var count : size_t = 0u
        while(pos < n) {
            while(pos < n && path_is_sep(unsafe(data[pos]) as u8)) { pos = pos + 1u }
            if(pos >= n) { break }
            var start = pos
            while(pos < n && !path_is_sep(unsafe(data[pos]) as u8)) { pos = pos + 1u }
            var clen = pos - start
            var skip = false
            if(clen == 1u && (unsafe(data[start]) as u8) == 46u8) { skip = true }
            if(clen == 2u && (unsafe(data[start]) as u8) == 46u8 && (unsafe(data[start + 1u]) as u8) == 46u8) {
                if(count > 0u) { count = count - 1u }
                skip = true
            }
            if(!skip) {
                if(count >= 512u) { return string() }
                starts[count] = start
                lens[count] = clen
                count = count + 1u
            }
        }
        out.append_string(&prefix)
        var ci : size_t = 0u
        while(ci < count) {
            if(ci > 0u) { out.append('/') }
            var comp = unsafe(string_view(data + starts[ci], lens[ci]))
            out.append_view(&comp)
            ci = ci + 1u
        }
    }
    return out
}

func confined_path(root : string_view, request : string_view, out : &mut string) : bool {
    if(root.size() == 0u || request.size() == 0u) { return false }
    if(path_has_bad_char(root) || path_has_bad_char(request)) { return false }
    if(path_has_dotdot(request)) { return false }
    comptime if(def.windows) {
        var r = win_norm_path(root)
        if(r.size() == 0u) { return false }
        var candidate = string()
        if(win_is_abs_path(request)) {
            candidate = win_norm_path(request)
        } else {
            var joined = string()
            joined.append_string(&r)
            joined.append('/')
            joined.append_view(&request)
            candidate = win_norm_path(joined.to_view())
        }
        if(candidate.size() == 0u) { return false }
        var ctrim = trim_trailing_slash(candidate.to_view())
        if(!path_starts_with(r.to_view(), ctrim)) { return false }
        out.append_view(&ctrim)
        return true
    } else {
        var r = trim_trailing_slash(root)
        if((unsafe(r.data()[0]) as u8) != 47u8) { return false }
        var candidate = string()
        if((unsafe(request.data()[0]) as u8) == 47u8) {
            candidate.append_view(&request)
        } else {
            candidate.append_view(&r)
            candidate.append('/')
            candidate.append_view(&request)
        }
        // Lexical containment: candidate must equal root or be root + '/' + tail.
        var cv = candidate.to_view()
        var ctrim = trim_trailing_slash(cv)
        if(ctrim.size() < r.size()) { return false }
        if(!ctrim.subview(0u, r.size()).equals(&r)) { return false }
        if(ctrim.size() > r.size() && (unsafe(ctrim.data()[r.size()]) as u8) != 47u8) { return false }
        out.append_view(&ctrim)
        return true
    }
}

func canonical_path(v : string_view) : string {
    // Lexical normalization: `.`/duplicate separators are collapsed and any
    // `..` was already rejected before this call. The capture root must be an
    // absolute path so prefix containment is meaningful.
    comptime if(def.windows) {
        return win_norm_path(v)
    } else {
        var pb = path::PathBuf.from_view(v)
        var norm = pb.normalize()
        if(norm is Result.Err) { return string() }
        var Ok(n) = norm else return string()
        var text = n.as_string()
        if(text.size() == 0u || (unsafe(text.data()[0]) as u8) != 47u8) { return string() }
        return text
    }
}

func path_starts_with(root : string_view, p : string_view) : bool {
    if(p.size() < root.size()) { return false }
    if(root.size() > 0u && path_is_sep(unsafe(root.data()[root.size() - 1u]) as u8)) {
        return p.subview(0u, root.size()).equals(&root)
    }
    if(!p.subview(0u, root.size()).equals(&root)) { return false }
    return p.size() == root.size() || path_is_sep(unsafe(p.data()[root.size()]) as u8)
}

func path_of(text : string_view) : path::PathBuf {
    return path::PathBuf.from_view(text)
}

func path_is_symlink(p : string_view) : bool {
    var pb = path_of(p)
    var m = fs::metadata(&pb.as_path())
    if(m is Result.Err) { return false }
    var Ok(md) = m else return false
    return md.is_symlink
}

func path_is_regular_file(p : string_view) : bool {
    var pb = path_of(p)
    var m = fs::metadata(&pb.as_path())
    if(m is Result.Err) { return false }
    var Ok(md) = m else return false
    return md.is_file && !md.is_symlink
}

func path_is_directory(p : string_view) : bool {
    var pb = path_of(p)
    var m = fs::metadata(&pb.as_path())
    if(m is Result.Err) { return false }
    var Ok(md) = m else return false
    return md.is_dir && !md.is_symlink
}

// An existing write destination is unsafe when it is a symlink or not a
// regular file. Absent paths are fine (they are created by the caller).
func existing_write_target_unsafe(p : string_view) : bool {
    var pb = path_of(p)
    var m = fs::metadata(&pb.as_path())
    if(m is Result.Err) { return false }
    var Ok(md) = m else return true
    return md.is_symlink || !md.is_file
}

// Windows UTF-8 <-> UTF-16 helpers (CP_UTF8, no C shim).
func win_utf8_to_wide(v : string_view, out : *mut u16, cap : size_t) : i32 {
    comptime if(def.windows) {
        if(v.size() == 0u || v.size() > 32766u || cap == 0u || out == null) { return -1 }
        var n = unsafe(MultiByteToWideChar(65001u32, 0u32, v.data(), v.size() as int, out as LPWSTR, cap as int))
        if(n <= 0 || (n as size_t) >= cap) { return -1 }
        unsafe { out[n as size_t] = 0u16 }
        return n
    } else {
        return -1
    }
}

func win_wide_to_utf8(wide : *u16, n_chars : i32) : string {
    var out = string()
    comptime if(def.windows) {
        if(wide == null || n_chars <= 0) { return out }
        var need = unsafe(WideCharToMultiByte(65001u32, 0u32, wide as LPCWCH, n_chars, null, 0, null, null))
        if(need <= 0) { return out }
        out.resize(need as size_t)
        var got = unsafe(WideCharToMultiByte(65001u32, 0u32, wide as LPCWCH, n_chars, out.mutable_data(), need, null, null))
        if(got <= 0) { out.resize(0); return out }
        out.resize(got as size_t)
    }
    return out
}

func win_env_utf8(name : string_view) : string {
    var out = string()
    comptime if(def.windows) {
        var wname : [128]u16
        var wn = win_utf8_to_wide(name, &raw mut wname[0], 128u)
        if(wn <= 0) { return out }
        var wbuf : [4096]u16
        var n = unsafe(GetEnvironmentVariableW(&raw mut wname[0] as LPCWSTR, &raw mut wbuf[0] as LPWSTR, 4096u32))
        if(n > 0u32 && n < 4096u32) {
            out = win_wide_to_utf8(&raw mut wbuf[0], n as i32)
        }
    }
    return out
}

func win_temp_dir() : string {
    var out = string()
    comptime if(def.windows) {
        out = win_env_utf8(string_view("TEMP"))
        if(out.size() == 0u) { out = win_env_utf8(string_view("TMP")) }
        if(out.size() == 0u) {
            var wbuf : [1024]u16
            var n = unsafe(fs::GetTempPathW(1024u32, &raw mut wbuf[0] as LPWSTR))
            if(n > 0u32 && n < 1024u32) { out = win_wide_to_utf8(&raw mut wbuf[0], n as i32) }
        }
    }
    return out
}

// Convert backslashes to forward slashes and uppercase the drive letter so
// discovery/capture comparisons are stable. Also strips trailing separators
// (except a drive root).
func win_slash_normalize(v : string_view) : string {
    var out = string()
    comptime if(def.windows) {
        var i : size_t = 0u
        while(i < v.size()) {
            var c = unsafe(v.data()[i]) as u8
            if(c == 92u8) { c = 47u8 }
            if(i == 0u && win_is_letter(c) && v.size() >= 2u && (unsafe(v.data()[1]) as u8) == 58u8) {
                c = win_upper_ascii(c)
            }
            var skip = false
            if(c == 47u8 && out.size() > 0u && (unsafe(out.data()[out.size() - 1u]) as u8) == 47u8) {
                // Preserve a leading UNC "//" but collapse later duplicates.
                if(!(out.size() == 1u && i == 1u)) { skip = true }
            }
            if(!skip) { out.append(c as char) }
            i = i + 1u
        }
        var t = trim_trailing_slash(out.to_view())
        var res = string()
        res.append_view(&t)
        out = res
    }
    return out
}

// Real (symlink-resolved) absolute path. Empty when the path does not exist or
// cannot be resolved. This is deliberately realpath(), not lexical
// normalization, so a symlink inside the capture root cannot escape it.
func real_path(v : string_view) : string {
    comptime if(def.windows) {
        if(v.size() == 0u || v.size() > 4000u) { return string() }
        var wbuf : [WIN_PATH_MAX_CHARS]u16
        var wn = win_utf8_to_wide(v, &raw mut wbuf[0], WIN_PATH_MAX_CHARS)
        if(wn <= 0) { return string() }
        var share : DWORD = FILE_SHARE_READ
        share = share | FILE_SHARE_WRITE
        share = share | FILE_SHARE_DELETE
        var flags : DWORD = WIN_FILE_FLAG_BACKUP_SEMANTICS as DWORD
        var h = unsafe(fs::CreateFileW(&raw mut wbuf[0] as LPCWSTR, 0u32, share, null, OPEN_EXISTING, flags, null))
        if(h == INVALID_HANDLE_VALUE) { return string() }
        var wout : [WIN_PATH_MAX_CHARS]u16
        var n = unsafe(fs::GetFinalPathNameByHandleW(h, &raw mut wout[0] as LPWSTR, WIN_PATH_MAX_CHARS as DWORD, 0u32))
        var _c = unsafe(CloseHandle(h))
        if(n == 0u32 || (n as size_t) >= WIN_PATH_MAX_CHARS) { return string() }
        var raw = win_wide_to_utf8(&raw mut wout[0], n as i32)
        if(raw.size() == 0u) { return string() }
        var rv = raw.to_view()
        var stripped = string()
        var unc_prefix = string_view("\\\\?\\UNC\\")
        var ext_prefix = string_view("\\\\?\\")
        if(rv.size() >= 8u && rv.subview(0u, 8u).equals(&unc_prefix)) {
            stripped.append_view(&string_view("//"))
            stripped.append_view(&rv.subview(8u, rv.size()))
        } else if(rv.size() >= 4u && rv.subview(0u, 4u).equals(&ext_prefix)) {
            stripped.append_view(&rv.subview(4u, rv.size()))
        } else {
            stripped.append_view(&rv)
        }
        var canonical = win_norm_path(stripped.to_view())
        if(canonical.size() == 0u) { return string() }
        return win_slash_normalize(canonical.to_view())
    } else {
        var buf = zeroed<[4096]char>()
        var made = std::cstring_make(std::str.make_view(v))
        switch(made) {
            Ok(cs) => {
                var r = unsafe(fs::realpath(unsafe(cs.as_ptr()), &raw mut buf[0]))
                if(r == null) { return string() }
                var out = string()
                var i : size_t = 0u
                while(i < PATH_MAX_CHARS - 1u) {
                    if(unsafe(buf[i]) == 0) { break }
                    out.append(unsafe(buf[i]))
                    i = i + 1u
                }
                return out
            }
            Err(e) => { return string() }
            default => { return string() }
        }
    }
}

// Reject any symlink (and any non-directory intermediate component) between the
// configured root and the requested capture subdirectory. `root` itself is
// canonicalized separately and is intentionally not checked here.
func has_symlink_component(root : string_view, candidate : string_view) : bool {
    var r = trim_trailing_slash(root)
    if(candidate.size() <= r.size()) { return false }
    var i : size_t = r.size()
    while(i < candidate.size()) {
        if((unsafe(candidate.data()[i]) as u8) == 47u8) {
            i = i + 1u
            continue
        }
        var start = i
        while(i < candidate.size() && (unsafe(candidate.data()[i]) as u8) != 47u8) {
            i = i + 1u
        }
        if(i > start) {
            var prefix = candidate.subview(0u, i)
            if(path_is_symlink(prefix)) { return true }
            if(i < candidate.size()) {
                var pb = path_of(prefix)
                var m = fs::metadata(&pb.as_path())
                if(m is Result.Ok) {
                    var Ok(md) = m else return true
                    if(!md.is_dir) { return true }
                }
            }
        }
    }
    return false
}

// Create/truncate a file with an atomic 0600 open. On Linux O_NOFOLLOW rejects
// a symlink planted at the final component; lstat before open rejects symlink
// and non-regular destinations on every host. `exclusive` uses O_EXCL for the
// /tmp discovery fallback so a pre-created path cannot be reused.
func write_private_file(p : string_view, data : &[u8], exclusive : bool) : bool {
    if(existing_write_target_unsafe(p)) { return false }
    comptime if(def.windows) {
        if(p.size() == 0u || p.size() > 4000u) { return false }
        var wbuf : [WIN_PATH_MAX_CHARS]u16
        var wn = win_utf8_to_wide(p, &raw mut wbuf[0], WIN_PATH_MAX_CHARS)
        if(wn <= 0) { return false }
        var disp : DWORD = CREATE_ALWAYS
        if(exclusive) { disp = CREATE_NEW }
        // FILE_FLAG_OPEN_REPARSE_POINT ensures a symlink/reparse point planted
        // at the final component is never followed; existing targets are also
        // rejected by existing_write_target_unsafe above.
        var flags : DWORD = FILE_ATTRIBUTE_NORMAL
        flags = flags | (WIN_FILE_FLAG_OPEN_REPARSE_POINT as DWORD)
        var share : DWORD = FILE_SHARE_READ
        share = share | FILE_SHARE_WRITE
        share = share | FILE_SHARE_DELETE
        var h = unsafe(fs::CreateFileW(&raw mut wbuf[0] as LPCWSTR, GENERIC_WRITE, share, null, disp, flags, null))
        if(h == INVALID_HANDLE_VALUE) { return false }
        var ok = true
        var off : size_t = 0u
        var n = data.size()
        while(off < n) {
            var chunk = n - off
            if(chunk > 65536u) { chunk = 65536u }
            var written : DWORD = 0u32
            var w = unsafe(WriteFile(h, unsafe(data.data() + off) as *void, chunk as DWORD, &raw mut written, null))
            if(w == 0 || written == 0u32) { ok = false; break }
            off = off + (written as size_t)
        }
        if(ok) { var _f = unsafe(fs::FlushFileBuffers(h)) }
        var close_ok = unsafe(CloseHandle(h))
        if(close_ok == 0) { ok = false }
        if(!ok && exclusive) {
            var pb = path_of(p)
            var _rm = fs::remove_file(&pb.as_path())
        }
        return ok
    } else {
        var made = std::cstring_make(std::str.make_view(p))
        switch(made) {
            Ok(cs) => {
                var flags : int = O_WRONLY | O_CREAT
                if(exclusive) {
                    flags = flags | O_EXCL_FLAG
                } else {
                    flags = flags | O_TRUNC
                }
                comptime if(def.linux) {
                    comptime if(def.x86_64 || def.i386) { flags = flags | O_NOFOLLOW_X86 }
                    comptime if(def.arm || def.aarch64 || def.riscv64) { flags = flags | O_NOFOLLOW_ASM_GENERIC }
                }
                var fd = unsafe(open(unsafe(cs.as_ptr()), flags, 0o600))
                if(fd < 0) { return false }
                var fchmod_rc = unsafe(fchmod(fd, 384u))
                var off : size_t = 0u
                var n = data.size()
                var ok = true
                while(off < n) {
                    var w = unsafe(write(fd, (data.data() + off) as *void, (n - off) as ulong))
                    if(w <= 0) { ok = false; break }
                    off = off + (w as size_t)
                }
                var close_rc = unsafe(close(fd))
                return ok
            }
            Err(e) => { return false }
            default => { return false }
        }
    }
}

func write_file_at(p : string_view, data : &[u8]) : bool {
    return write_private_file(p, data, false)
}

func make_dir_at(p : string_view) : bool {
    var pb = path_of(p)
    var r = fs::create_dir_all(&pb.as_path())
    return r is Result.Ok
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
    // P5.2 input/frame/clock queues and typed completion ring. The server
    // validates+enqueues under this mutex; the UI thread drains on its loop.
    var inputs : vector<DebugInputCmd>
    var input_seq : u64
    var input_completed_seq : u64
    var input_dropped : u64
    var input_results : vector<DebugInputResult>
    var clock_cmds : vector<DebugClockCmd>
    var clock_seq : u64
    var clock_done : u64
    var ui_cmds : vector<DebugUiCmd>
    var ui_seq : u64
    var ui_done : u64
    // P5.4c: one in-flight window.focus/close command. The UI thread applies
    // it and reports a typed status; the socket thread waits on window_done.
    var window_cmd : DebugWindowCmd
    var window_seq : u64
    var window_taken_seq : u64
    var window_done_seq : u64
    var window_status : u32
    var window_code : string
    var window_message : string
    var frame_seq : u64
    var frame_done : u64
    var frame_active : bool
    // Host-published settle state for wait.idle/frame.step. Written by the UI
    // thread only; read by the server thread under this mutex.
    var host_serial : u64
    var host_frame : u64
    var host_frames : u32
    var host_clock_ms : double
    var host_clock_paused : bool
    var host_clock_rate : double
    var host_pending : u32
    var host_anim_active : bool
    var host_anim_entries : u32
    var host_dirty : bool
    var cv : std::Condvar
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

    // P5.3: pixel grabs and capture. The UI thread is the only writer of the
    // pixel bytes; the server bumps grab_request/grab_target and waits for
    // grab_done. All fields are under the same mutex as the snapshot.
    var grab_request : u64
    var grab_done : u64
    var grab_target_frame : u64
    var grab_window_set : bool
    var grab_window_index : u32
    var grab_window_generation : u32
    var grab_error_code : int
    var grab_error_message : string
    var grab : DebugFramePixels
    var overlay_mask : u32
    var overlay_color : Color
    var overlay_alpha : u8

    // P5.5 live inspector. Written by the server thread under this mutex and
    // read by the UI thread; the UI thread never touches live GTK state from
    // the socket thread.
    var inspector_enabled : bool
    var inspector_mask : u32
    var inspector_pick : bool
    var inspector_panel : bool
    var inspector_revision : u64
    var inspector_color : Color
    var inspector_alpha : u8
    var inspector_has_selection : bool
    var inspector_sel_index : u32
    var inspector_sel_generation : u32
    var inspector_sel_key_hash : u64
    var inspector_sel_key_tag : u64
    var inspector_sel_key_id : u64
    var inspector_sel_test_id : string

    // P5.1 node.highlight: server-queued, UI-thread-resolved, and drawn into the
    // real frame buffer. `highlight_done_seq` is the completion signal the
    // socket thread waits on; statuses are always real UI-thread outcomes.
    var highlight_cmd : DebugHighlightCmd
    var highlight_seq : u64
    var highlight_processed_seq : u64
    var highlight_done_seq : u64
    var highlight_status : u32
    var highlight_active : bool
    var highlight_index : u32
    var highlight_generation : u32
    var highlight_key_hash : u64
    var highlight_key_tag : u64
    var highlight_key_id : u64
    var highlight_color : Color
    var highlight_layer : u32
    var highlight_expires_ms : i64
    var highlight_frame : u64
    var highlight_bounds : Rect
    var highlight_device_bounds : Rect

    // P5.7 state snapshot/restore request slots. All state is under the same
    // mutex; the UI thread is the only writer of live state.
    var state_snapshot_seq : u64
    var state_snapshot_ready : u64
    var state_snapshot_json : string
    var state_restore_seq : u64
    var state_restore_ready : u64
    var state_restore_json : string
    var state_restore_status : u32
    var state_restore_code : string
    var state_restore_message : string

    var capture_active : bool
    var capture_id : string
    var capture_dir : string
    var capture_root : string
    var capture_start_ms : i64
    var capture_last_ms : i64
    var capture_window_set : bool
    var capture_window_index : u32
    var capture_window_generation : u32
    var capture_fps : u32
    var capture_max_frames : u32
    var capture_include_input : bool
    var capture_include_screenshots : bool
    var capture_dropped : u64
    var capture_meta : vector<DebugCaptureMeta>
    var capture_pixels : vector<u8>
    var capture_bytes : u64
    var capture_inputs : vector<DebugInputRecord>
    var capture_input_dropped : u64
    var capture_seq : u64
    var last_capture_id : string
    var last_frame_numbers : vector<u64>
    var last_frame_hashes : vector<u64>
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

func copy_buffer_pixels(buffer : &ui_internal::ColorBuffer) : vector<u8> {
    var out = vector<u8>()
    var need = (buffer.height as size_t) * (buffer.stride as size_t)
    if(need == 0u) { return out }
    var have = buffer.pixels.size()
    if(have < need) { need = have }
    out.resize(need)
    if(need > 0u) {
        unsafe { memcpy(out.mutable_data() as *mut void, buffer.pixels.data() as *mut void, need) }
    }
    return out
}

// P5.4c: extra windows present the primary app frame scaled to their real
// toplevel allocation. Screenshots/captures of an extra window use the same
// pixels, resampled the same way, so the returned image is the window the user
// sees rather than the primary surface mislabelled as another window.
func scale_pixels_nearest(src : &vector<u8>, sw : u32, sh : u32,
                          dw : u32, dh : u32) : vector<u8> {
    var out = vector<u8>()
    if(sw == 0u32 || sh == 0u32 || dw == 0u32 || dh == 0u32) { return out }
    var need = (dw as size_t) * (dh as size_t) * 4u
    out.resize(need)
    var y : u32 = 0u32
    while(y < dh) {
        var sy = (y as u64 * sh as u64) / dh as u64
        var srow = (sy as size_t) * (sw as size_t) * 4u
        var drow = (y as size_t) * (dw as size_t) * 4u
        var x : u32 = 0u32
        while(x < dw) {
            var sx = (x as u64 * sw as u64) / dw as u64
            var si = srow + (sx as size_t) * 4u
            var di = drow + (x as size_t) * 4u
            if(si + 3u < src.size() && di + 3u < out.size() && si + 3u < src.size()) {
                unsafe {
                    out.mutable_data()[di] = src.data()[si]
                    out.mutable_data()[di + 1u] = src.data()[si + 1u]
                    out.mutable_data()[di + 2u] = src.data()[si + 2u]
                    out.mutable_data()[di + 3u] = src.data()[si + 3u]
                }
            }
            x = x + 1u32
        }
        y = y + 1u32
    }
    return out
}

func shared_store_grab(g : &mut DebugShared, frame : u64, width : u32, height : u32, pix : &vector<u8>) {
    g.grab.serial = g.grab_request
    g.grab.frame = frame
    g.grab.width = width
    g.grab.height = height
    g.grab.pixels.resize(pix.size())
    if(pix.size() > 0u) {
        unsafe { memcpy(g.grab.pixels.mutable_data() as *mut void, pix.data() as *mut void, pix.size()) }
    }
    g.grab_done = g.grab_request
}

func capture_push(g : &mut DebugShared, frame : u64, width : u32, height : u32, pix : &vector<u8>) {
    if(g.capture_meta.size() >= g.capture_max_frames as size_t) {
        g.capture_dropped = g.capture_dropped + 1u64
        g.capture_active = false
        return
    }
    var bytes = (width as u64) * (height as u64) * 4u64
    if(g.capture_bytes + bytes > CAPTURE_MAX_BYTES) {
        g.capture_dropped = g.capture_dropped + 1u64
        g.capture_active = false
        return
    }
    // fps gate: 0 means every published frame.
    if(g.capture_fps > 0u32) {
        var interval = 1000i64 / (g.capture_fps as i64)
        var ts = now_ms()
        if(g.capture_start_ms != 0i64 && (ts - g.capture_last_ms) < interval) { return }
        g.capture_last_ms = ts
    }
    var h = hash_rgba(pix, width, height, width * 4u32)
    var seq = g.capture_meta.size() as u32
    var off = g.capture_pixels.size() as u64
    var need = pix.size()
    g.capture_pixels.resize(off as size_t + need)
    if(need > 0u) {
        var dst = g.capture_pixels.get_ptr(off as size_t)
        unsafe { memcpy(dst as *mut void, pix.data() as *mut void, need) }
    }
    g.capture_meta.push(DebugCaptureMeta {
        seq : seq, frame : frame, ts_ms : now_ms(),
        width : width, height : height, hash : h, offset : off, bytes : bytes
    })
    g.capture_bytes = g.capture_bytes + bytes
    // Link the just-presented frame hash to every input recorded since the
    // previous frame. This is what replay compares against.
    var i : size_t = 0u
    while(i < g.capture_inputs.size()) {
        unsafe {
            var rp = g.capture_inputs.get_ptr(i)
            // The next *new* frame after the input is the result frame; an
            // input recorded during the current frame's dispatch must not be
            // credited with that frame's already-rendered pixels.
            if(rp.result_hash == 0u64 && rp.frame < frame) {
                rp.result_frame = frame
                rp.result_hash = h
            }
        }
        i = i + 1u
    }
    if(g.capture_meta.size() >= g.capture_max_frames as size_t) {
        g.capture_active = false
    }
}

func clone_input_cmd(c : &DebugInputCmd) : DebugInputCmd {
    return DebugInputCmd {
        seq : c.seq, kind : c.kind, action : c.action,
        node_index : c.node_index, node_generation : c.node_generation,
        test_id : c.test_id.copy(),
        has_coords : c.has_coords, x : c.x, y : c.y,
        has_end : c.has_end, ex : c.ex, ey : c.ey,
        button : c.button, click_count : c.click_count,
        scroll_dx : c.scroll_dx, scroll_dy : c.scroll_dy,
        key_code : c.key_code, key_mods : c.key_mods,
        text : c.text.copy(), caret : c.caret,
        window : c.window, window_set : c.window_set
    }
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
            g.get().cv.notify_all()
        }
        if(self.thread_handle != (0 as usize)) {
            debug_thread_join(self.thread_handle)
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
        // P5.2: a consumed frame.step is complete at the next real present.
        if(g.get_ref().frame_active) {
            g.get().frame_active = false
            g.get().frame_done = g.get_ref().frame_seq
        }
        g.get().cv.notify_all()
    }

    // Screenshot grab only. Called from the GTK timeout so an idle app can
    // still satisfy a screenshot without rendering again.
    public func service_grab(&mut self, buffer : &ui_internal::ColorBuffer, frame : u64) {
        if(!self.running) { return }
        if(!buffer.valid()) { return }
        var g = self.shared.get().lock()
        if(g.get_ref().grab_request <= g.get_ref().grab_done) { return }
        var pix = copy_buffer_pixels(buffer)
        shared_store_grab(g.get(), frame, buffer.width, buffer.height, &pix)
    }

    // Capture hook. Called once per real published frame, after present.
    public func service_capture(&mut self, buffer : &ui_internal::ColorBuffer, frame : u64) {
        if(!self.running) { return }
        if(!buffer.valid()) { return }
        var g = self.shared.get().lock()
        if(!g.get_ref().capture_active) { return }
        var pix = copy_buffer_pixels(buffer)
        capture_push(g.get(), frame, buffer.width, buffer.height, &pix)
    }

    // Real input producer hook. Only records while a capture is running.
    public func record_event(&self, kind : u32, x : float, y : float, button : u8,
                             key_code : i32, text : string_view, command : u32,
                             window : u32, test_id : string_view, node_index : u32,
                             node_generation : u32, frame : u64) {
        if(!self.running) { return }
        var g = self.shared.get().lock()
        if(!g.get_ref().capture_active) { return }
        if(!g.get_ref().capture_include_input) { return }
        if(g.get_ref().capture_inputs.size() >= CAPTURE_INPUT_CAP as size_t) {
            g.get().capture_input_dropped = g.get_ref().capture_input_dropped + 1u64
            return
        }
        g.get().capture_seq = g.get_ref().capture_seq + 1u64
        g.get().capture_inputs.push(DebugInputRecord {
            seq : g.get_ref().capture_seq,
            ts_ms : now_ms(), frame : frame, kind : kind,
            x : x, y : y, button : button, key_code : key_code,
            command : command, window : window,
            text : dbg_copy(text), test_id : dbg_copy(test_id),
            node_index : node_index, node_generation : node_generation,
            result_frame : 0u64, result_hash : 0u64
        })
    }

    // P5.5: copy the small inspector state. The host calls this only when the
    // revision changed; the revision is bumped by every protocol/F12 change.
    public func inspector_revision(&self) : u64 {
        var g = self.shared.get().lock()
        return g.get_ref().inspector_revision
    }

    public func inspector_state(&self) : InspectorHostState {
        var g = self.shared.get().lock()
        return InspectorHostState {
            enabled : g.get_ref().inspector_enabled,
            mask : g.get_ref().inspector_mask,
            pick : g.get_ref().inspector_pick,
            panel : g.get_ref().inspector_panel,
            revision : g.get_ref().inspector_revision,
            has_selection : g.get_ref().inspector_has_selection,
            sel_index : g.get_ref().inspector_sel_index,
            sel_generation : g.get_ref().inspector_sel_generation,
            sel_key_hash : g.get_ref().inspector_sel_key_hash,
            sel_key_tag : g.get_ref().inspector_sel_key_tag,
            sel_key_id : g.get_ref().inspector_sel_key_id,
            sel_test_id : dbg_copy(g.get_ref().inspector_sel_test_id.to_view()),
            color : g.get_ref().inspector_color,
            alpha : g.get_ref().inspector_alpha
        }
    }

    public func toggle_inspector(&self) : bool {
        var g = self.shared.get().lock()
        var on = !g.get_ref().inspector_enabled
        var rev = g.get_ref().inspector_revision
        var serial = g.get_ref().host_serial
        g.get().inspector_enabled = on
        if(on) {
            g.get().inspector_mask = OV_INSPECTOR_ALL
            g.get().inspector_pick = true
            g.get().inspector_panel = true
        } else {
            g.get().inspector_pick = false
        }
        g.get().inspector_revision = rev + 1u64
        g.get().host_dirty = true
        g.get().host_serial = serial + 1u64
        g.get().cv.notify_all()
        return on
    }

    public func close_inspector(&self) : bool {
        var g = self.shared.get().lock()
        if(!g.get_ref().inspector_enabled) { return false }
        var rev = g.get_ref().inspector_revision
        var serial = g.get_ref().host_serial
        g.get().inspector_enabled = false
        g.get().inspector_pick = false
        g.get().inspector_revision = rev + 1u64
        g.get().host_dirty = true
        g.get().host_serial = serial + 1u64
        g.get().cv.notify_all()
        return true
    }

    public func inspector_pick_enabled(&self) : bool {
        var g = self.shared.get().lock()
        return g.get_ref().inspector_enabled && g.get_ref().inspector_pick
    }

    public func clear_inspector_selection(&self) {
        var g = self.shared.get().lock()
        var rev = g.get_ref().inspector_revision
        var serial = g.get_ref().host_serial
        g.get().inspector_has_selection = false
        g.get().inspector_sel_index = 0u32
        g.get().inspector_sel_generation = 0u32
        g.get().inspector_sel_key_hash = 0u64
        g.get().inspector_sel_key_tag = 0u64
        g.get().inspector_sel_key_id = 0u64
        g.get().inspector_sel_test_id = string()
        g.get().inspector_revision = rev + 1u64
        g.get().host_dirty = true
        g.get().host_serial = serial + 1u64
        g.get().cv.notify_all()
    }

    public func select_inspector_node(&self, index : u32, generation : u32,
                                      key_hash : u64, key_tag : u64, key_id : u64,
                                      test_id : string_view) {
        var g = self.shared.get().lock()
        var rev = g.get_ref().inspector_revision
        var serial = g.get_ref().host_serial
        g.get().inspector_has_selection = true
        g.get().inspector_sel_index = index
        g.get().inspector_sel_generation = generation
        g.get().inspector_sel_key_hash = key_hash
        g.get().inspector_sel_key_tag = key_tag
        g.get().inspector_sel_key_id = key_id
        g.get().inspector_sel_test_id = dbg_copy(test_id)
        g.get().inspector_revision = rev + 1u64
        g.get().host_dirty = true
        g.get().host_serial = serial + 1u64
        g.get().cv.notify_all()
    }

    // Pointer pick against the live semantics tree. Bounds are logical;
    // callers pass logical coordinates. The last containing node wins (deepest
    // in preorder), matching the visible stacking order.
    public func pick_inspector_at(&self, tree : &ui_internal::SemanticsTree, x : float, y : float) : bool {
        var best : i32 = -1i32
        var i : size_t = 0u
        var count = ui_internal::semantics_count(tree)
        while(i < count as size_t) {
            var n = ui_internal::semantics_node_at(tree, i as u32)
            if(n.bounds.w > 0.0f && n.bounds.h > 0.0f && !n.clipped) {
                if(x >= n.bounds.x && y >= n.bounds.y && x <= n.bounds.x2() && y <= n.bounds.y2()) {
                    best = i as i32
                }
            }
            i = i + 1u
        }
        if(best < 0) { return false }
        var n = ui_internal::semantics_node_at(tree, best as u32)
        self.select_inspector_node(n.id.index(), n.id.generation(), n.key.hash(),
            n.key.tag(), n.key.id(), n.test_id)
        return true
    }

    // Panel hit test so pointer pick ignores the inspector card itself.
    public func inspector_point_in_panel(&self, x : float, y : float, surface_w : u32,
                                         surface_h : u32, scale : float) : bool {
        var g = self.shared.get().lock()
        if(!g.get_ref().inspector_enabled || !g.get_ref().inspector_panel) { return false }
        if((g.get_ref().inspector_mask & OV_PANEL) == 0u32) { return false }
        var s = scale
        if(s <= 0.0f) { s = 1.0f }
        var pw : float = 340.0f * s
        if(pw > (surface_w as float) - 16.0f * s) { pw = (surface_w as float) - 16.0f * s }
        if(pw < 220.0f) { pw = 220.0f }
        var px0 = (surface_w as float) - pw
        if(px0 < 0.0f) { px0 = 0.0f }
        return x >= px0 && x <= (surface_w as float) && y >= 0.0f && y <= (surface_h as float)
    }

    // P5.1: the UI tick asks whether a queued highlight or an expiry needs a
    // real render. No server-thread code renders; this only reads shared state.
    public func highlight_needs_render(&self) : bool {
        var g = self.shared.get().lock()
        if(g.get_ref().highlight_seq > g.get_ref().highlight_processed_seq) { return true }
        if(g.get_ref().highlight_active && now_ms() >= g.get_ref().highlight_expires_ms) { return true }
        return false
    }

    // Consume a queued highlight request and apply expiry. Called on the UI
    // thread with the freshly built semantics tree, before rasterisation, so
    // resolution uses this frame's exact live bounds. Returns true when the
    // frame needs a full present (drawing or clearing the highlight).
    public func highlight_prepare(&self, tree : &ui_internal::SemanticsTree, frame : u64) : bool {
        var g = self.shared.get().lock()
        var need = false
        if(g.get_ref().highlight_seq > g.get_ref().highlight_processed_seq) {
            var cmd = g.get_ref().highlight_cmd
            g.get().highlight_processed_seq = g.get_ref().highlight_seq
            if(cmd.clear) {
                g.get().highlight_active = false
                g.get().highlight_status = HL_CLEARED
                g.get().highlight_done_seq = cmd.seq
                g.get().highlight_frame = frame
                g.get().highlight_bounds = Rect.zero()
                g.get().highlight_device_bounds = Rect.zero()
                g.get().highlight_index = 0u32
                g.get().highlight_generation = 0u32
                need = true
                g.get().cv.notify_all()
            } else {
                var idx = highlight_find_index(tree, cmd.node_index, cmd.node_generation,
                    cmd.key_hash, cmd.key_tag, cmd.key_id)
                if(idx < 0) {
                    g.get().highlight_active = false
                    g.get().highlight_status = HL_NOT_FOUND
                    g.get().highlight_done_seq = cmd.seq
                    g.get().highlight_frame = frame
                    g.get().highlight_bounds = Rect.zero()
                    g.get().highlight_device_bounds = Rect.zero()
                    g.get().highlight_index = cmd.node_index
                    g.get().highlight_generation = cmd.node_generation
                    need = true
                    g.get().cv.notify_all()
                } else {
                    var n = ui_internal::semantics_node_at(tree, idx as u32)
                    g.get().highlight_active = true
                    g.get().highlight_index = cmd.node_index
                    g.get().highlight_generation = cmd.node_generation
                    g.get().highlight_key_hash = cmd.key_hash
                    g.get().highlight_key_tag = cmd.key_tag
                    g.get().highlight_key_id = cmd.key_id
                    g.get().highlight_color = cmd.color
                    g.get().highlight_layer = cmd.layer
                    g.get().highlight_expires_ms = now_ms() + (cmd.duration_ms as i64)
                    g.get().highlight_frame = frame
                    g.get().highlight_bounds = n.bounds
                    g.get().highlight_device_bounds = n.device_bounds
                    g.get().highlight_status = HL_QUEUED
                    need = true
                    g.get().cv.notify_all()
                }
            }
        }
        if(g.get_ref().highlight_active && now_ms() >= g.get_ref().highlight_expires_ms) {
            g.get().highlight_active = false
            g.get().highlight_status = HL_EXPIRED
            g.get().highlight_done_seq = g.get_ref().highlight_seq
            g.get().highlight_frame = frame
            g.get().highlight_bounds = Rect.zero()
            g.get().highlight_device_bounds = Rect.zero()
            need = true
            g.get().cv.notify_all()
        }
        return need
    }

    // Draw the active highlight into the real RGBA buffer. The node is resolved
    // again against this same tree so the published bounds are exact. Returns
    // true when pixels were drawn (or an active highlight vanished), which means
    // the host must full-present the frame.
    public func highlight_draw(&self, buffer : &mut ui_internal::ColorBuffer,
                               tree : &ui_internal::SemanticsTree, scale : float,
                               frame : u64) : bool {
        if(!buffer.valid()) { return false }
        var g = self.shared.get().lock()
        if(!g.get_ref().highlight_active) { return false }
        var idx = highlight_find_index(tree, g.get_ref().highlight_index,
            g.get_ref().highlight_generation, g.get_ref().highlight_key_hash,
            g.get_ref().highlight_key_tag, g.get_ref().highlight_key_id)
        if(idx < 0) {
            g.get().highlight_active = false
            g.get().highlight_status = HL_NOT_FOUND
            g.get().highlight_done_seq = g.get_ref().highlight_seq
            g.get().highlight_frame = frame
            g.get().cv.notify_all()
            return true
        }
        var n = ui_internal::semantics_node_at(tree, idx as u32)
        var s = scale
        if(s <= 0.0f) { s = 1.0f }
        var dr = n.device_bounds
        if(dr.w <= 0.0f || dr.h <= 0.0f) {
            dr = Rect.new(n.bounds.x * s, n.bounds.y * s, n.bounds.w * s, n.bounds.h * s)
        }
        var c = g.get_ref().highlight_color
        var layer = g.get_ref().highlight_layer
        var pix = &mut buffer.pixels
        if((layer & HIGHLIGHT_LAYER_FILL) != 0u32) {
            ov_fill(pix, buffer.width, buffer.height, dr, c, 70u8)
        }
        if((layer & HIGHLIGHT_LAYER_OUTLINE) != 0u32) {
            ov_outline(pix, buffer.width, buffer.height, dr, c, 255u8, 3)
        }
        g.get().highlight_bounds = n.bounds
        g.get().highlight_device_bounds = dr
        g.get().highlight_frame = frame
        g.get().highlight_status = HL_APPLIED
        g.get().highlight_done_seq = g.get_ref().highlight_seq
        g.get().cv.notify_all()
        return true
    }

    // Draw the live overlay directly into the real frame buffer. Called by the
    // UI thread after rasterisation and before present. Returns true when any
    // inspector pixels were drawn so the host can force a full present.
    public func render_live(&self, buffer : &mut ui_internal::ColorBuffer,
                            tree : &ui_internal::SemanticsTree,
                            layout : &ui_internal::LayoutState,
                            theme : &Theme, damage : &[Rect], scale : float,
                            frame : u64, fps : double) : bool {
        if(!buffer.valid()) { return false }
        var st = InspectorHostState {
            enabled : false, mask : 0u32, pick : false, panel : false, revision : 0u64,
            has_selection : false, sel_index : 0u32, sel_generation : 0u32,
            sel_key_hash : 0u64, sel_key_tag : 0u64, sel_key_id : 0u64,
            sel_test_id : string(), color : Color { r : 0u8, g : 0u8, b : 0u8, a : 0u8 }, alpha : 0u8
        }
        var logs : [288]char = zeroed<[288]char>()
        var levels : [3]u8 = zeroed<[3]u8>()
        var log_count : u32 = 0u32
        var perf : [60]float = zeroed<[60]float>()
        var perf_count : u32 = 0u32
        {
            var g = self.shared.get().lock()
            if(!g.get_ref().inspector_enabled || g.get_ref().inspector_mask == 0u32) { return false }
            st.enabled = g.get_ref().inspector_enabled
            st.mask = g.get_ref().inspector_mask
            st.pick = g.get_ref().inspector_pick
            st.panel = g.get_ref().inspector_panel
            st.revision = g.get_ref().inspector_revision
            st.has_selection = g.get_ref().inspector_has_selection
            st.sel_index = g.get_ref().inspector_sel_index
            st.sel_generation = g.get_ref().inspector_sel_generation
            st.sel_key_hash = g.get_ref().inspector_sel_key_hash
            st.sel_key_tag = g.get_ref().inspector_sel_key_tag
            st.sel_key_id = g.get_ref().inspector_sel_key_id
            // The live render resolves the durable key only; `inspector.get`
            // keeps the test-id fallback on the server side. This avoids one
            // string allocation per rendered frame.
            st.sel_test_id = string()
            st.color = g.get_ref().inspector_color
            st.alpha = g.get_ref().inspector_alpha
            var lc = g.get_ref().logs.size()
            var take = lc
            if(take > INSPECTOR_LOG_LINES as size_t) { take = INSPECTOR_LOG_LINES as size_t }
            var oi : size_t = 0u
            while(oi < take) {
                var rec = unsafe(g.get_ref().logs.get_ptr(lc - take + oi))
                var cp = unsafe(&raw mut logs[oi * 96u])
                var n : size_t = 0u
                var code_view = unsafe(rec.code.to_view())
                while(n < 95u && n < code_view.size()) { unsafe { cp[n] = code_view.data()[n] } ; n = n + 1u }
                unsafe { cp[n] = 0 as char }
                unsafe { levels[oi] = rec.level }
                log_count = log_count + 1u32
                oi = oi + 1u
            }
            var pc = g.get_ref().perf.size()
            var take_p = pc
            if(take_p > INSPECTOR_FPS_SAMPLES as size_t) { take_p = INSPECTOR_FPS_SAMPLES as size_t }
            var pi : size_t = 0u
            while(pi < take_p) {
                var rec = unsafe(g.get_ref().perf.get_ptr(pc - take_p + pi))
                unsafe { perf[pi] = (rec.build_us + rec.layout_us + rec.paint_us + rec.present_us) as float }
                pi = pi + 1u
                perf_count = perf_count + 1u32
            }
        }
        var logs_ptr = unsafe(&raw mut logs[0])
        var levels_ptr = unsafe(&raw mut levels[0])
        var perf_ptr = unsafe(&raw mut perf[0])
        inspector_draw_live(&mut buffer.pixels, buffer.width, buffer.height, tree, layout, theme,
            damage, scale, &st, logs_ptr, levels_ptr, log_count, perf_ptr, perf_count, frame, fps)
        return true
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
        g.get().host_dirty = true
        g.get().host_serial = g.get_ref().host_serial + 1u64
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
    // P5.2 UI-thread queue consumers. Each method takes the shared mutex only
    // for the copy/pop; dispatch itself runs on the UI thread.
    // ---------------------------------------------------------------------

    // P5.4c window command consumer/completion. One command is in flight at a
    // time; the socket thread is synchronous, so a new request cannot overwrite
    // a command that has not been taken yet.
    public func take_window_cmd(&self) : Option<DebugWindowCmd> {
        var g = self.shared.get().lock()
        if(g.get_ref().window_seq <= g.get_ref().window_taken_seq) { return Option.None<DebugWindowCmd>() }
        g.get().window_taken_seq = g.get_ref().window_seq
        return Option.Some<DebugWindowCmd>(g.get_ref().window_cmd)
    }

    public func window_cmd_done(&self, seq : u64, status : u32,
                                code : string_view, message : string_view) {
        var g = self.shared.get().lock()
        if(seq != g.get_ref().window_seq) { return }
        g.get().window_status = status
        g.get().window_code.clear()
        g.get().window_code.append_view(&code)
        g.get().window_message.clear()
        g.get().window_message.append_view(&message)
        g.get().window_done_seq = seq
        g.get().host_serial = g.get_ref().host_serial + 1u64
        g.get().cv.notify_all()
    }

    // The UI thread asks which window a pending screenshot/capture targets. An
    // absent target means the primary surface.
    public func grab_target_window(&self, out : &mut WindowId) : bool {
        var g = self.shared.get().lock()
        if(!g.get_ref().grab_window_set) { return false }
        *out = WindowId.make(g.get_ref().grab_window_index, g.get_ref().grab_window_generation)
        return true
    }

    public func service_grab_window(&mut self, buffer : &ui_internal::ColorBuffer, frame : u64,
                                    out_w : u32, out_h : u32) {
        if(!self.running) { return }
        if(!buffer.valid()) { return }
        var g = self.shared.get().lock()
        if(g.get_ref().grab_request <= g.get_ref().grab_done) { return }
        var pix = copy_buffer_pixels(buffer)
        if(out_w != buffer.width || out_h != buffer.height) {
            pix = scale_pixels_nearest(&pix, buffer.width, buffer.height, out_w, out_h)
        }
        shared_store_grab(g.get(), frame, out_w, out_h, &pix)
    }

    public func service_grab_error(&mut self, code : int, message : string_view) {
        if(!self.running) { return }
        var g = self.shared.get().lock()
        if(g.get_ref().grab_request <= g.get_ref().grab_done) { return }
        g.get().grab_error_code = code
        g.get().grab_error_message.clear()
        g.get().grab_error_message.append_view(&message)
        g.get().grab.pixels.clear()
        g.get().grab_done = g.get_ref().grab_request
        g.get().cv.notify_all()
    }

    public func grab_error(&self, code : &mut int, message : &mut string) : bool {
        var g = self.shared.get().lock()
        if(g.get_ref().grab_error_code == 0) { return false }
        *code = g.get_ref().grab_error_code
        message.clear()
        message.append_string(&g.get_ref().grab_error_message)
        return true
    }

    public func capture_target_window(&self, out : &mut WindowId) : bool {
        var g = self.shared.get().lock()
        if(!g.get_ref().capture_active || !g.get_ref().capture_window_set) { return false }
        *out = WindowId.make(g.get_ref().capture_window_index, g.get_ref().capture_window_generation)
        return true
    }

    public func service_capture_window(&mut self, buffer : &ui_internal::ColorBuffer, frame : u64,
                                       out_w : u32, out_h : u32) {
        if(!self.running) { return }
        if(!buffer.valid()) { return }
        var g = self.shared.get().lock()
        if(!g.get_ref().capture_active) { return }
        var pix = copy_buffer_pixels(buffer)
        if(out_w != buffer.width || out_h != buffer.height) {
            pix = scale_pixels_nearest(&pix, buffer.width, buffer.height, out_w, out_h)
        }
        capture_push(g.get(), frame, out_w, out_h, &pix)
    }

    public func capture_target_lost(&self) {
        var g = self.shared.get().lock()
        if(!g.get_ref().capture_active) { return }
        if(g.get_ref().capture_window_set) {
            g.get().capture_dropped = g.get_ref().capture_dropped + 1u64
            g.get().capture_active = false
            g.get().cv.notify_all()
        }
    }

    public func take_input(&self) : Option<DebugInputCmd> {
        var g = self.shared.get().lock()
        if(g.get_ref().inputs.size() == 0u) { return Option.None<DebugInputCmd>() }
        var front = unsafe(&*g.get_ref().inputs.get_ptr(0u))
        var out = clone_input_cmd(front)
        g.get().inputs.erase(0u)
        g.get().host_dirty = true
        g.get().host_serial = g.get_ref().host_serial + 1u64
        return Option.Some<DebugInputCmd>(out)
    }

    public func input_done(&self, seq : u64, status : u32, frame : u64,
                           node_index : u32, node_generation : u32) {
        var g = self.shared.get().lock()
        if(g.get_ref().input_results.size() >= INPUT_RESULT_CAP as size_t) {
            g.get().input_results.erase(0u)
        }
        g.get().input_results.push(DebugInputResult {
            seq : seq, status : status, frame : frame,
            node_index : node_index, node_generation : node_generation
        })
        if(seq > g.get_ref().input_completed_seq) { g.get().input_completed_seq = seq }
        g.get().host_serial = g.get_ref().host_serial + 1u64
        g.get().cv.notify_all()
    }

    public func take_clock(&self) : Option<DebugClockCmd> {
        var g = self.shared.get().lock()
        if(g.get_ref().clock_cmds.size() == 0u) { return Option.None<DebugClockCmd>() }
        var front = unsafe(g.get_ref().clock_cmds.get_ptr(0u)[0])
        var out = DebugClockCmd { seq : front.seq, kind : front.kind, value : front.value, rate : front.rate }
        g.get().clock_cmds.erase(0u)
        g.get().host_dirty = true
        g.get().host_serial = g.get_ref().host_serial + 1u64
        return Option.Some<DebugClockCmd>(out)
    }

    public func clock_applied(&self, seq : u64) {
        var g = self.shared.get().lock()
        if(seq > g.get_ref().clock_done) { g.get().clock_done = seq }
        g.get().host_serial = g.get_ref().host_serial + 1u64
        g.get().cv.notify_all()
    }

    public func take_ui_cmd(&self) : Option<DebugUiCmd> {
        var g = self.shared.get().lock()
        if(g.get_ref().ui_cmds.size() == 0u) { return Option.None<DebugUiCmd>() }
        var out = DebugUiCmd { seq : 0u64, kind : 0u32, text : string(), value : 0.0 }
        unsafe {
            var fp = g.get_ref().ui_cmds.get_ptr(0u)
            out.seq = fp.seq
            out.kind = fp.kind
            out.value = fp.value
            out.text.append_string(&fp.text)
        }
        g.get().ui_cmds.erase(0u)
        return Option.Some<DebugUiCmd>(out)
    }

    public func ui_cmd_done(&self, seq : u64) {
        var g = self.shared.get().lock()
        if(seq > g.get_ref().ui_done) { g.get().ui_done = seq }
        g.get().host_serial = g.get_ref().host_serial + 1u64
        g.get().cv.notify_all()
    }

    public func take_frame_step(&self) : Option<u64> {
        var g = self.shared.get().lock()
        if(g.get_ref().frame_active) { return Option.None<u64>() }
        if(g.get_ref().frame_done >= g.get_ref().frame_seq) { return Option.None<u64>() }
        g.get().frame_active = true
        g.get().host_dirty = true
        g.get().host_serial = g.get_ref().host_serial + 1u64
        return Option.Some<u64>(g.get_ref().frame_seq)
    }

    // P5.7: the UI thread takes a queued snapshot request, builds the real
    // versioned JSON, and reports completion. Nothing is built on the socket
    // thread.
    public func take_state_snapshot(&self) : Option<u64> {
        var g = self.shared.get().lock()
        if(g.get_ref().state_snapshot_ready >= g.get_ref().state_snapshot_seq) { return Option.None<u64>() }
        return Option.Some<u64>(g.get_ref().state_snapshot_seq)
    }

    public func state_snapshot_finish(&self, seq : u64, json : string_view) {
        var g = self.shared.get().lock()
        if(seq != g.get_ref().state_snapshot_seq) { return }
        g.get().state_snapshot_json.clear()
        g.get().state_snapshot_json.append_view(&json)
        g.get().state_snapshot_ready = seq
        g.get().host_serial = g.get_ref().host_serial + 1u64
        g.get().cv.notify_all()
    }

    public func take_state_restore(&self) : Option<u64> {
        var g = self.shared.get().lock()
        if(g.get_ref().state_restore_ready >= g.get_ref().state_restore_seq) { return Option.None<u64>() }
        return Option.Some<u64>(g.get_ref().state_restore_seq)
    }

    public func state_restore_take_json(&self, out : &mut string) {
        var g = self.shared.get().lock()
        out.clear()
        out.append_string(&g.get_ref().state_restore_json)
    }

    public func state_restore_finish(&self, seq : u64, status : u32,
                                     code : string_view, message : string_view) {
        var g = self.shared.get().lock()
        if(seq != g.get_ref().state_restore_seq) { return }
        g.get().state_restore_status = status
        g.get().state_restore_code.clear()
        g.get().state_restore_code.append_view(&code)
        g.get().state_restore_message.clear()
        g.get().state_restore_message.append_view(&message)
        g.get().state_restore_ready = seq
        g.get().host_serial = g.get_ref().host_serial + 1u64
        g.get().cv.notify_all()
    }

    public func latch_host(&self, frame : u64, frames : u32, clock_ms : double,
                           paused : bool, rate : double, pending_events : u32,
                           anim_active : bool, anim_entries : u32, dirty : bool) {
        var g = self.shared.get().lock()
        g.get().host_frame = frame
        g.get().host_frames = frames
        g.get().host_clock_ms = clock_ms
        g.get().host_clock_paused = paused
        g.get().host_clock_rate = rate
        g.get().host_pending = pending_events
        g.get().host_anim_active = anim_active
        g.get().host_anim_entries = anim_entries
        g.get().host_dirty = dirty
        g.get().host_serial = g.get_ref().host_serial + 1u64
        g.get().cv.notify_all()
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
    // GetCurrentProcessId (cstd), CreateThread (std), WaitForSingleObject and
    // CloseHandle (cstd) are already declared by the imported libraries.
    // UTF-8 environment lookup via the wide kernel32 API so non-ASCII user
    // profile paths (LOCALAPPDATA/TEMP) are preserved.
    @dllimport @stdcall @extern func GetEnvironmentVariableW(name : LPCWSTR, buf : LPWSTR, size : DWORD) : DWORD
} else {
    @extern public unsafe func getpid() : int
    @extern public unsafe func pthread_create(thread_out:*usize,attr:*void,start_routine:*void,arg:*void):int
    @extern public unsafe func pthread_join(thread : usize, retval : *mut *void) : int
    @extern public unsafe func chmod(path : *char, mode : u32) : int
    @extern public unsafe func fchmod(fd : int, mode : u32) : int
}

func current_pid() : int {
    comptime if(def.windows) {
        return unsafe(GetCurrentProcessId()) as int
    } else {
        return unsafe(getpid())
    }
}

// Portable thread start/join. The native debug server is POSIX-only today
// (start() returns Unsupported on Windows before reaching these), but the
// functions must still compile and link on Windows.
func debug_thread_start(entry : *void, arg : *void) : usize {
    comptime if(def.windows) {
        unsafe {
            var tid : ulong = 0u
            var h = CreateThread(null, 0u, entry, arg, 0u, &raw mut tid)
            return h as usize
        }
    } else {
        unsafe {
            var handle : usize = 0 as usize
            var rc = pthread_create(&raw mut handle, null, entry, arg)
            if(rc != 0) { return 0 as usize }
            return handle
        }
    }
}

func debug_thread_join(handle : usize) {
    if(handle == (0 as usize)) { return }
    comptime if(def.windows) {
        unsafe {
            WaitForSingleObject(handle as HANDLE, 0xFFFFFFFFu)
            CloseHandle(handle as HANDLE)
        }
    } else {
        unsafe { var _ = pthread_join(handle, null) }
    }
}

func now_ms() : i64 {
    return std::chrono::SystemTime.now().as_unix_epoch_nanos() / 1000000i64
}

// Explicit capture root. Set by the embedding app/probe; never defaults to the
// current directory, so a debug client cannot pick an arbitrary write target.
func capture_root_env() : string {
    comptime if(def.windows) {
        // Wide environment lookup so non-ASCII capture root directories
        // survive UTF-16 -> UTF-8 conversion (narrow get_env uses the ANSI
        // code page and would corrupt/miss them).
        var wide = win_env_utf8(string_view("CHEMICAL_UI_CAPTURE_ROOT"))
        if(wide.size() > 0u) { return wide }
        return string()
    } else {
        var v = std::get_env(&string_view("CHEMICAL_UI_CAPTURE_ROOT"))
        switch(v) {
            Some(s) => { if(s.size() > 0u) { return s.copy() } }
            None() => { }
        }
        return string()
    }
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
    comptime if(def.windows) {
        // Per-user LocalAppData is the Windows analog of XDG_RUNTIME_DIR; fall
        // back to the per-user TEMP directory when it is absent/empty.
        var local = win_env_utf8(string_view("LOCALAPPDATA"))
        if(local.size() > 0u) {
            return win_slash_normalize(local.to_view())
        }
        var temp = win_temp_dir()
        if(temp.size() > 0u) {
            return win_slash_normalize(temp.to_view())
        }
        return string("C:/Windows/Temp")
    } else {
        var key = string_view("XDG_RUNTIME_DIR")
        var got = std::get_env(&key)
        switch(got) {
            Some(v) => { if(v.size() > 0u) { out.append_string(&v) } }
            None() => { }
        }
        if(out.size() == 0u) { out.append_view(&string_view("/tmp")) }
        return out
    }
}

// True when discovery falls back to a shared temp dir (POSIX /tmp when
// XDG_RUNTIME_DIR is unset/empty; Windows %TEMP% when LOCALAPPDATA is absent).
// On Windows discovery is always created exclusively as well, so a pre-created
// symlink/file cannot redirect the token write.
func runtime_dir_is_fallback() : bool {
    comptime if(def.windows) {
        return win_env_utf8(string_view("LOCALAPPDATA")).size() == 0u
    } else {
        var key = string_view("XDG_RUNTIME_DIR")
        var got = std::get_env(&key)
        var fallback = true
        switch(got) {
            Some(v) => { if(v.size() == 0u) { fallback = true } else { fallback = false } }
            None() => { fallback = true }
        }
        return fallback
    }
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
    var fallback = runtime_dir_is_fallback()
    var exclusive = fallback
    comptime if(def.windows) {
        // Ensure the discovery directory exists and is a real directory (not a
        // symlink/reparse point) before creating the exclusive token file.
        var dir = runtime_dir()
        if(dir.size() == 0u) {
            return Result.Err<std::Unit,UiError>(UiError.make(ErrorCode.Io, "debug runtime directory unavailable"))
        }
        if(!path_is_directory(dir.to_view())) {
            if(!make_dir_at(dir.to_view())) {
                return Result.Err<std::Unit,UiError>(UiError.make(ErrorCode.Io, "debug runtime directory unavailable"))
            }
            if(!path_is_directory(dir.to_view())) {
                return Result.Err<std::Unit,UiError>(UiError.make(ErrorCode.Io, "debug runtime directory is not a directory"))
            }
        }
        exclusive = true
    }
    var wrote = write_private_file(discovery, body.as_bytes(), exclusive)
    if(!wrote && exclusive) {
        // A crashed same-user process can leave a stale regular discovery file.
        // Remove only a regular non-symlink file and retry the exclusive create
        // once; never follow or replace a symlink/non-regular path.
        if(path_is_regular_file(discovery)) {
            var writable = dbg_copy(discovery)
            var pb = path::PathBuf.from(writable.to_view())
            var _ = fs::remove_file(&pb.as_path())
        }
        wrote = write_private_file(discovery, body.as_bytes(), true)
    }
    if(!wrote) {
        return Result.Err<std::Unit,UiError>(UiError.make(ErrorCode.Io, "debug discovery write failed"))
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

// P5.4c: queue one real window focus/close for the UI thread. The published
// snapshot is only a validation cache; the host re-checks the live registry
// before mutating native state.
func server_request_window(ctx : &ServerContext, kind : u32, id : WindowId) : u64 {
    var g = ctx.shared.get().lock()
    g.get().window_seq = g.get_ref().window_seq + 1u64
    g.get().window_cmd = DebugWindowCmd {
        seq : g.get_ref().window_seq, kind : kind,
        index : id.index(), generation : id.generation()
    }
    g.get().window_status = WIN_ST_INVALID
    g.get().window_code.clear()
    g.get().window_message.clear()
    g.get().host_dirty = true
    g.get().host_serial = g.get_ref().host_serial + 1u64
    g.get().cv.notify_all()
    return g.get_ref().window_seq
}

func server_actions_dispatched(ctx : &ServerContext) : u64 {
    var g = ctx.shared.get().lock()
    return g.get_ref().actions_dispatched
}

func server_request_input(ctx : &ServerContext, cmd : DebugInputCmd) : u64 {
    var g = ctx.shared.get().lock()
    if(g.get_ref().inputs.size() >= INPUT_QUEUE_CAP as size_t) {
        g.get().input_dropped = g.get_ref().input_dropped + 1u64
        return 0u64
    }
    g.get().input_seq = g.get_ref().input_seq + 1u64
    var queued = clone_input_cmd(&cmd)
    queued.seq = g.get_ref().input_seq
    g.get().inputs.push(queued)
    return g.get_ref().input_seq
}

func server_request_frame_step(ctx : &ServerContext) : u64 {
    var g = ctx.shared.get().lock()
    g.get().frame_seq = g.get_ref().frame_seq + 1u64
    return g.get_ref().frame_seq
}

// P5.1: enqueue one highlight/clear request. The request is copied under the
// mutex; the UI thread resolves it against the live semantics tree and draws
// into the real frame. Nothing here touches GTK state.
func server_request_highlight(ctx : &ServerContext, cmd : DebugHighlightCmd) : u64 {
    var g = ctx.shared.get().lock()
    g.get().highlight_seq = g.get_ref().highlight_seq + 1u64
    var queued = cmd
    queued.seq = g.get_ref().highlight_seq
    g.get().highlight_cmd = queued
    g.get().host_dirty = true
    g.get().host_serial = g.get_ref().host_serial + 1u64
    g.get().cv.notify_all()
    return g.get_ref().highlight_seq
}

func server_request_ui_cmd(ctx : &ServerContext, kind : u32, text : string_view, value : double) : u64 {
    var g = ctx.shared.get().lock()
    if(g.get_ref().ui_cmds.size() >= UI_CMD_CAP as size_t) { return 0u64 }
    g.get().ui_seq = g.get_ref().ui_seq + 1u64
    g.get().ui_cmds.push(DebugUiCmd {
        seq : g.get_ref().ui_seq, kind : kind, text : dbg_copy(text), value : value
    })
    g.get().cv.notify_all()
    return g.get_ref().ui_seq
}

func server_request_state_snapshot(ctx : &ServerContext) : u64 {    var g = ctx.shared.get().lock()
    g.get().state_snapshot_seq = g.get_ref().state_snapshot_seq + 1u64
    g.get().host_dirty = true
    g.get().host_serial = g.get_ref().host_serial + 1u64
    g.get().cv.notify_all()
    return g.get_ref().state_snapshot_seq
}

func server_request_state_restore(ctx : &ServerContext, state_json : string_view) : u64 {
    var g = ctx.shared.get().lock()
    g.get().state_restore_seq = g.get_ref().state_restore_seq + 1u64
    g.get().state_restore_json.clear()
    g.get().state_restore_json.append_view(&state_json)
    g.get().state_restore_status = STATE_ST_PENDING
    g.get().host_dirty = true
    g.get().host_serial = g.get_ref().host_serial + 1u64
    g.get().cv.notify_all()
    return g.get_ref().state_restore_seq
}

func server_request_clock(ctx : &ServerContext, kind : u32, value : double, rate : double) : u64 {    var g = ctx.shared.get().lock()
    if(g.get_ref().clock_cmds.size() >= CLOCK_QUEUE_CAP as size_t) {
        return 0u64
    }
    g.get().clock_seq = g.get_ref().clock_seq + 1u64
    g.get().clock_cmds.push(DebugClockCmd {
        seq : g.get_ref().clock_seq, kind : kind, value : value, rate : rate
    })
    return g.get_ref().clock_seq
}

func shared_input_status(ctx : &ServerContext, seq : u64) : u32 {
    var g = ctx.shared.get().lock()
    var i : size_t = 0u
    while(i < g.get_ref().input_results.size()) {
        var r = unsafe(g.get_ref().input_results.get_ptr(i)[0])
        if(r.seq == seq) { return r.status }
        i = i + 1u
    }
    return 0u32
}

// Wait for one typed condition using the host condition variable. The UI
// thread notifies on every publish, input completion, and host latch, so this
// is event-driven rather than a busy sleep. `kind` 0=input, 1=frame, 2=settled.
func shared_wait(ctx : &ServerContext, kind : u32, seq : u64, timeout_ms : u64,
                 out_frame : &mut u64, out_pending : &mut u32) : bool {
    var deadline = now_ms() + timeout_ms as i64
    var g = ctx.shared.get().lock()
    while(true) {
        var done = false
        var frame : u64 = 0u64
        var pending : u32 = 0u32
        {
            var s = g.get_ref()
            frame = s.host_frame
            pending = s.inputs.size() as u32
            if(pending == 0u32) { pending = s.host_pending }
            if(kind == 0u32) {
                done = s.input_completed_seq >= seq
            } else if(kind == 1u32) {
                done = s.frame_done >= seq
            } else if(kind == 3u32) {
                done = s.clock_done >= seq
            } else if(kind == 4u32) {
                done = s.highlight_done_seq >= seq
            } else if(kind == 5u32) {
                done = s.state_snapshot_ready >= seq
            } else if(kind == 6u32) {
                done = s.state_restore_ready >= seq
            } else if(kind == 7u32) {
                done = s.ui_done >= seq
            } else if(kind == 8u32) {
                done = s.window_done_seq >= seq
            } else {
                var anim_wait = s.host_anim_active && !s.host_clock_paused
                var action_pending = s.pending_action_serial > s.last_action_serial
                done = s.inputs.size() == 0u && !action_pending && !anim_wait && !s.host_dirty && s.frame_done >= s.frame_seq
            }
        }
        *out_frame = frame
        *out_pending = pending
        if(done) { return true }
        // A server stop (app exit/shutdown) must not wait for the full request
        // timeout: wake pending RPC waits and let the thread join promptly.
        if(!g.get_ref().running) { return false }
        var remain = deadline - now_ms()
        if(remain <= 0i64) { return false }
        var wait_ms : ulong = 50u
        if(remain < 50i64) { wait_ms = remain as ulong }
        var cvp = unsafe(&raw mut g.get().cv)
        var _signalled = g.wait_timeout(unsafe(&*cvp), wait_ms)
    }
    return false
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
    var pi = primary_window_index(snap)
    out.append_view(&string_view(",\"window\":"))
    if(pi >= 0) {
        var w = unsafe(&*snap.windows.get_ptr(pi as size_t))
        append_window_json(&mut out, w, zeroed<WindowId>())
    } else {
        out.append_view(&string_view("{\"id\":\"w1:1\",\"title\":"))
        json_escape(&mut out, snap.title.to_view())
        out.append_view(&string_view(",\"primary\":true,\"focused\":true}"))
    }
    out.append('}')
    return out
}

func primary_window_index(snap : &DebugSnapshot) : i32 {
    var i : size_t = 0u
    while(i < snap.windows.size()) {
        var w = unsafe(&*snap.windows.get_ptr(i))
        if(w.primary) { return i as i32 }
        i = i + 1u
    }
    return -1i32
}

func make_window_list(snap : &DebugSnapshot) : string {
    var focused = zeroed<WindowId>()
    var i : size_t = 0u
    while(i < snap.windows.size()) {
        var w = unsafe(&*snap.windows.get_ptr(i))
        if(w.focused) { focused = WindowId.make(w.index, w.generation) }
        i = i + 1u
    }
    var out = string()
    out.append_view(&string_view("{\"windows\":["))
    i = 0u
    while(i < snap.windows.size()) {
        var w = unsafe(&*snap.windows.get_ptr(i))
        if(i > 0u) { out.append(',') }
        append_window_json(&mut out, w, focused)
        i = i + 1u
    }
    out.append_view(&string_view("],\"primary\":"))
    var pi = primary_window_index(snap)
    if(pi >= 0) {
        var w = unsafe(&*snap.windows.get_ptr(pi as size_t))
        json_window_id(&mut out, w.index, w.generation)
    } else { out.append_view(&string_view("null")) }
    out.append_view(&string_view(",\"focused\":"))
    if(focused.is_valid()) { json_window_id(&mut out, focused.index(), focused.generation()) }
    else { out.append_view(&string_view("null")) }
    out.append('}')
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
        out.append_view(&string_view("]"))
        // Real component stack: walk the published parent chain and emit the
        // distinct nearest-component names outermost-first. The UI core does
        // not carry compiler source locations, so `source` stays explicit null.
        out.append_view(&string_view(",\"component_stack\":["))
        var stack = vector<string_view>()
        var cur = idx
        var steps : u32 = 0u32
        while(cur >= 0 && steps < COMPONENT_STACK_MAX) {
            var cn = snap.nodes.get_ptr(cur as size_t)
            var cv = cn.component.to_view()
            if(cv.size() > 0u) {
                var dup = false
                if(stack.size() > 0u) {
                    var last = unsafe(stack.get_ptr(stack.size() - 1u)[0])
                    if(last.equals(&cv)) { dup = true }
                }
                if(!dup) { stack.push(cv) }
            }
            cur = cn.parent
            steps = steps + 1u32
        }
        var first_comp = true
        var si = stack.size()
        while(si > 0u) {
            si = si - 1u
            if(!first_comp) { out.append(',') }
            first_comp = false
            var name = unsafe(stack.get_ptr(si)[0])
            json_escape(&mut out, name)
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

// ---------------------------------------------------------------------------
// P5.3 real frame grab, screenshot, overlay, capture and replay
// ---------------------------------------------------------------------------

// Wait until two consecutive published snapshots agree on a nonzero device
// surface size. This avoids returning the pre-resize first frame of a window
// that is still being realized (the buffer has not been drawn into its final
// allocation yet).
func wait_stable_surface(ctx : &ServerContext, timeout_ms : u64) : bool {
    var start = now_ms()
    var last_w : u32 = 0u32
    var last_h : u32 = 0u32
    var last_f : u64 = 0u64
    var repeats : u32 = 0u32
    while(now_ms() - start <= timeout_ms as i64) {
        var w : u32 = 0u32
        var h : u32 = 0u32
        var f : u64 = 0u64
        var boxp = acquire_snapshot(ctx)
        if(boxp != null) {
            w = unsafe(boxp.data.surface_w)
            h = unsafe(boxp.data.surface_h)
            f = unsafe(boxp.data.frame)
            release_snapshot(ctx, boxp)
        }
        if(w > 0u32 && h > 0u32) {
            if(f == last_f && w == last_w && h == last_h) {
                repeats = repeats + 1u32
                // ~150ms of no frame/surface change: enough for a freshly
                // mapped GTK surface to settle after its configure event.
                if(repeats >= 15u32) { return true }
            } else {
                repeats = 0u32
            }
            last_w = w
            last_h = h
            last_f = f
        } else {
            repeats = 0u32
        }
        if(!server_running(ctx)) { return false }
        std::concurrent.sleep_ms(10u)
    }
    return false
}

func request_grab(ctx : &ServerContext, target_frame : u64) : u64 {
    var g = ctx.shared.get().lock()
    g.get().grab_request = g.get_ref().grab_request + 1u64
    g.get().grab_target_frame = target_frame
    g.get().grab_window_set = false
    g.get().grab_window_index = 0u32
    g.get().grab_window_generation = 0u32
    g.get().grab_error_code = 0
    g.get().grab_error_message.clear()
    return g.get_ref().grab_request
}

func request_grab_window(ctx : &ServerContext, target_frame : u64, id : WindowId) : u64 {
    var g = ctx.shared.get().lock()
    g.get().grab_request = g.get_ref().grab_request + 1u64
    g.get().grab_target_frame = target_frame
    g.get().grab_window_set = true
    g.get().grab_window_index = id.index()
    g.get().grab_window_generation = id.generation()
    g.get().grab_error_code = 0
    g.get().grab_error_message.clear()
    return g.get_ref().grab_request
}

func wait_grab(ctx : &ServerContext, serial : u64, timeout_ms : u64) : bool {
    var start = now_ms()
    while(now_ms() - start <= timeout_ms as i64) {
        {
            var g = ctx.shared.get().lock()
            if(g.get_ref().grab_done >= serial) { return true }
        }
        if(!server_running(ctx)) { return false }
        std::concurrent.sleep_ms(2u)
    }
    return false
}

func grab_error(ctx : &ServerContext, code : &mut int, message : &mut string) : bool {
    var g = ctx.shared.get().lock()
    if(g.get_ref().grab_error_code == 0) { return false }
    *code = g.get_ref().grab_error_code
    message.clear()
    message.append_string(&g.get_ref().grab_error_message)
    return true
}

func take_grab(ctx : &ServerContext, serial : u64, out : &mut DebugFramePixels) : bool {
    var g = ctx.shared.get().lock()
    if(g.get_ref().grab_done < serial || g.get_ref().grab.serial != serial) { return false }
    if(g.get_ref().grab.pixels.size() == 0u) { return false }
    out.serial = g.get_ref().grab.serial
    out.frame = g.get_ref().grab.frame
    out.width = g.get_ref().grab.width
    out.height = g.get_ref().grab.height
    out.pixels.resize(g.get_ref().grab.pixels.size())
    if(out.pixels.size() > 0u) {
        unsafe { memcpy(out.pixels.mutable_data() as *mut void, g.get_ref().grab.pixels.data() as *mut void, out.pixels.size()) }
    }
    return true
}

func snapshot_test_id_index(snap : &DebugSnapshot, test_id : string_view) : i32 {
    var i : size_t = 0u
    while(i < snap.nodes.size()) {
        unsafe {
            var n = snap.nodes.get_ptr(i)
            if(n.test_id.to_view().equals(&test_id)) { return i as i32 }
        }
        i = i + 1u
    }
    return -1i32
}

func current_frame(ctx : &ServerContext) : u64 {
    var boxp = acquire_snapshot(ctx)
    if(boxp == null) { return 0u64 }
    var f = unsafe(boxp.data.frame)
    release_snapshot(ctx, boxp)
    return f
}

func resample_region(src : &DebugFramePixels, region : Rect, have_region : bool,
                     scale : u32, background : Color, have_bg : bool,
                     outw : &mut u32, outh : &mut u32, out : &mut vector<u8>) : bool {
    var sx0 : i32 = 0
    var sy0 : i32 = 0
    var sx1 : i32 = src.width as i32
    var sy1 : i32 = src.height as i32
    if(have_region) {
        if(region.w <= 0.0f || region.h <= 0.0f) { return false }
        var rx0 = ov_floor(region.x) as i32
        var ry0 = ov_floor(region.y) as i32
        var rx1 = ov_ceil(region.x2()) as i32
        var ry1 = ov_ceil(region.y2()) as i32
        if(rx0 < 0) { rx0 = 0 }
        if(ry0 < 0) { ry0 = 0 }
        if(rx1 > src.width as i32) { rx1 = src.width as i32 }
        if(ry1 > src.height as i32) { ry1 = src.height as i32 }
        if(rx0 >= rx1 || ry0 >= ry1) { return false }
        sx0 = rx0; sy0 = ry0; sx1 = rx1; sy1 = ry1
    }
    var cw = (sx1 - sx0) as u32
    var ch = (sy1 - sy0) as u32
    var ow = cw * scale
    var oh = ch * scale
    if(ow == 0u32 || oh == 0u32) { return false }
    var need = (ow as size_t) * (oh as size_t) * 4u
    out.resize(need)
    var y : u32 = 0u32
    while(y < oh) {
        var sy = sy0 + (y / scale) as i32
        var src_row = (sy as size_t) * (src.width as size_t) * 4u
        var x : u32 = 0u32
        while(x < ow) {
            var sx = sx0 + (x / scale) as i32
            var si = src_row + (sx as size_t) * 4u
            var di = ((y as size_t) * (ow as size_t) + (x as size_t)) * 4u
            if(si + 3u < src.pixels.size() && di + 3u < out.size()) {
                unsafe {
                    var sr = src.pixels.data()[si] as u32
                    var sg = src.pixels.data()[si + 1u] as u32
                    var sb = src.pixels.data()[si + 2u] as u32
                    var sa = src.pixels.data()[si + 3u] as u32
                    if(have_bg) {
                        var br = background.r as u32
                        var bgc = background.g as u32
                        var bb = background.b as u32
                        sr = (sr * sa + br * (255u32 - sa) + 127u32) / 255u32
                        sg = (sg * sa + bgc * (255u32 - sa) + 127u32) / 255u32
                        sb = (sb * sa + bb * (255u32 - sa) + 127u32) / 255u32
                        sa = 255u32
                    }
                    out.mutable_data()[di] = sr as u8
                    out.mutable_data()[di + 1u] = sg as u8
                    out.mutable_data()[di + 2u] = sb as u8
                    out.mutable_data()[di + 3u] = sa as u8
                }
            }
            x = x + 1u32
        }
        y = y + 1u32
    }
    *outw = ow; *outh = oh
    return true
}

func make_screenshot(ctx : &ServerContext, snap : &DebugSnapshot, params : &vector<JsonField>,
                     ok : &mut bool, reason : &mut string_view, err_code : &mut int,
                     err_ui : &mut string_view) : string {
    *ok = false
    *err_code = ERR_INVALID_PARAMS
    *err_ui = string_view("InvalidArgument")
    var scale_num : double = 1.0
    var scale_at = jd_find(params, string_view("scale"))
    if(scale_at >= 0) {
        if(!jd_number(params, scale_at, &mut scale_num)) { *reason = string_view("scale must be a number"); return string() }
        if(scale_num != scale_num || scale_num < 1.0 || scale_num > 4.0) {
            *reason = string_view("scale must be an integer 1..4"); return string()
        }
        var rounded = (scale_num + 0.5) as u32
        var diff = scale_num - (rounded as double)
        if(diff < 0.0) { diff = -diff }
        if(diff > 0.001) { *reason = string_view("scale must be an integer 1..4"); return string() }
    }
    var scale : u32 = (scale_num + 0.5) as u32
    if(scale > SCREENSHOT_MAX_SCALE) { *reason = string_view("scale exceeds 4"); return string() }

    var region = Rect.zero()
    var have_region = false
    if(!jd_rect(params, jd_find(params, string_view("region")), &mut region, &mut have_region)) {
        *reason = string_view("region must be [x,y,w,h] or {x,y,w,h}"); return string()
    }
    var bg = Color { r : 0u8, g : 0u8, b : 0u8, a : 255u8 }
    var have_bg = false
    if(!jd_color(params, jd_find(params, string_view("background")), &mut bg, &mut have_bg)) {
        *reason = string_view("background must be [r,g,b(,a)] or #rrggbb"); return string()
    }
    var at_time = 0.0
    var have_at = jd_number(params, jd_find(params, string_view("at_time")), &mut at_time)
    if(jd_find(params, string_view("at_time")) >= 0) {
        if(!have_at) { *reason = string_view("at_time must be a number"); return string() }
        var delta = at_time - snap.now_ms
        if(delta < 0.0) { delta = -delta }
        if(snap.now_ms <= 0.0 || delta > 1.0) {
            *err_code = ERR_UNSUPPORTED
            *err_ui = string_view("Unsupported")
            *reason = string_view("historical at_time is not available; capture.replay compares recorded frames")
            return string()
        }
    }
    var include_overlay = false
    var ov_at = jd_find(params, string_view("include_overlay"))
    if(ov_at >= 0) {
        if(!jd_bool(params, ov_at, &mut include_overlay)) {
            *reason = string_view("include_overlay must be a boolean"); return string()
        }
    }

    // P5.4c: optional stable WindowId target. Omitted means the primary
    // window (unchanged legacy behavior).
    var target = zeroed<WindowId>()
    var has_target = false
    var wsel = parse_window_param(snap, params, &mut target, &mut has_target)
    if(wsel == 1u32) { *reason = string_view("window must be w<index>:<generation> or a live index"); return string() }
    if(wsel == 2u32) {
        *err_code = ERR_NOT_FOUND
        *err_ui = string_view("NotFound")
        *reason = string_view("window id is not in the live registry")
        return string()
    }
    var _stable = wait_stable_surface(ctx, 900u64)
    var serial : u64 = 0u64
    if(has_target) { serial = request_grab_window(ctx, snap.frame, target) }
    else { serial = request_grab(ctx, snap.frame) }
    if(!wait_grab(ctx, serial, GRAB_WAIT_MS)) {
        *err_code = ERR_NOT_READY
        *err_ui = string_view("NotReady")
        *reason = string_view("no published frame was available before the screenshot timeout")
        return string()
    }
    var gerr : int = 0
    var gmsg = string()
    if(grab_error(ctx, &mut gerr, &mut gmsg)) {
        *err_code = gerr
        *err_ui = string_view("NotFound")
        *reason = string_view("target window closed before the frame could be captured")
        return string()
    }
    var grabbed = DebugFramePixels { serial : 0u64, frame : 0u64, width : 0u32, height : 0u32, pixels : vector<u8>() }
    if(!take_grab(ctx, serial, &mut grabbed)) {
        *err_code = ERR_NOT_READY
        *err_ui = string_view("NotReady")
        *reason = string_view("frame pixels were released before they could be copied")
        return string()
    }
    var outw : u32 = 0u32
    var outh : u32 = 0u32
    var pix = vector<u8>()
    if(!resample_region(&grabbed, region, have_region, scale, bg, have_bg, &mut outw, &mut outh, &mut pix)) {
        *reason = string_view("region does not intersect the current surface")
        return string()
    }
    if((outw as u64) * (outh as u64) > 16777216u64) {
        *err_code = ERR_TOO_LARGE
        *err_ui = string_view("ResourceExhausted")
        *reason = string_view("screenshot exceeds max_screenshot_pixels")
        return string()
    }
    if(include_overlay) {
        var mask : u32 = 0u32
        var color = Color { r : 255u8, g : 32u8, b : 32u8, a : 255u8 }
        var alpha : u8 = 255u8
        {
            var g = ctx.shared.get().lock()
            mask = g.get_ref().overlay_mask
            color = g.get_ref().overlay_color
            alpha = g.get_ref().overlay_alpha
        }
        if(mask != 0u32) { overlay_render(snap, mask, color, alpha, outw, outh, &mut pix) }
    }
    var h = hash_rgba(&pix, outw, outh, outw * 4u32)
    var png = png_from_rgba(outw, outh, &pix)
    if(png is Result.Err) {
        *err_code = ERR_INTERNAL
        *err_ui = string_view("Internal")
        *reason = string_view("png encoding failed")
        return string()
    }
    var Ok(bytes) = png else return string()
    var b64 = base64_encode(bytes.as_span())
    if(b64.size() > SCREENSHOT_MAX_B64) {
        *err_code = ERR_TOO_LARGE
        *err_ui = string_view("ResourceExhausted")
        *reason = string_view("encoded screenshot exceeds the response bound")
        return string()
    }
    var out = string()
    out.append_view(&string_view("{\"png_base64\":"))
    json_escape(&mut out, b64.to_view())
    out.append_view(&string_view(",\"width\":")); out.append_uinteger(outw as ubigint)
    out.append_view(&string_view(",\"height\":")); out.append_uinteger(outh as ubigint)
    out.append_view(&string_view(",\"frame\":")); out.append_uinteger(grabbed.frame as ubigint)
    out.append_view(&string_view(",\"hash\":"))
    var hexh = string()
    append_hash_hex(&mut hexh, h)
    json_escape(&mut out, hexh.to_view())
    out.append_view(&string_view(",\"scale\":")); out.append_uinteger(scale as ubigint)
    out.append_view(&string_view(",\"overlay\":")); json_bool(&mut out, include_overlay)
    out.append_view(&string_view(",\"png_bytes\":")); out.append_uinteger(bytes.size() as ubigint)
    out.append_view(&string_view(",\"window\":"))
    if(has_target) {
        var wi = snapshot_window_by_id(snap, target)
        if(wi >= 0) {
            var w = unsafe(&*snap.windows.get_ptr(wi as size_t))
            append_window_json(&mut out, w, zeroed<WindowId>())
        } else { out.append_view(&string_view("null")) }
    } else {
        out.append_view(&string_view("\"primary\""))
    }
    out.append('}')
    *ok = true
    return out
}

func overlay_kind_mask(name : string_view) : u32 {
    if(name.equals(&string_view("boxes"))) { return OV_BOXES }
    if(name.equals(&string_view("layout"))) { return OV_LAYOUT }
    if(name.equals(&string_view("text"))) { return OV_TEXT }
    if(name.equals(&string_view("focus"))) { return OV_FOCUS }
    if(name.equals(&string_view("damage"))) { return OV_DAMAGE }
    if(name.equals(&string_view("fps"))) { return OV_FPS }
    if(name.equals(&string_view("semantics"))) { return OV_SEMANTICS }
    if(name.equals(&string_view("all"))) { return OV_ALL }
    return 0u32
}

func overlay_mask_json(out : &mut string, mask : u32) {
    out.append_view(&string_view("{\"boxes\":")); json_bool(out, (mask & OV_BOXES) != 0u32)
    out.append_view(&string_view(",\"layout\":")); json_bool(out, (mask & OV_LAYOUT) != 0u32)
    out.append_view(&string_view(",\"text\":")); json_bool(out, (mask & OV_TEXT) != 0u32)
    out.append_view(&string_view(",\"focus\":")); json_bool(out, (mask & OV_FOCUS) != 0u32)
    out.append_view(&string_view(",\"damage\":")); json_bool(out, (mask & OV_DAMAGE) != 0u32)
    out.append_view(&string_view(",\"fps\":")); json_bool(out, (mask & OV_FPS) != 0u32)
    out.append_view(&string_view(",\"semantics\":")); json_bool(out, (mask & OV_SEMANTICS) != 0u32)
    out.append('}')
}

func make_overlay_set(ctx : &ServerContext, params : &vector<JsonField>, ok : &mut bool,
                      reason : &mut string_view) : string {
    *ok = false
    var kind = string()
    if(!jd_string(params, jd_find(params, string_view("kind")), &mut kind)) {
        *reason = string_view("kind is required (boxes|layout|text|focus|damage|fps|semantics|all)")
        return string()
    }
    var enabled = true
    var en_at = jd_find(params, string_view("enabled"))
    if(en_at >= 0 && !jd_bool(params, en_at, &mut enabled)) {
        *reason = string_view("enabled must be a boolean"); return string()
    }
    var mask = overlay_kind_mask(kind.to_view())
    if(mask == 0u32) { *reason = string_view("unknown overlay kind"); return string() }
    var color = Color { r : 255u8, g : 32u8, b : 32u8, a : 255u8 }
    var have_color = false
    if(!jd_color(params, jd_find(params, string_view("color")), &mut color, &mut have_color)) {
        *reason = string_view("color must be [r,g,b(,a)] or #rrggbb"); return string()
    }
    var alpha_val : u32 = 255u32
    var alpha_at = jd_find(params, string_view("alpha"))
    if(alpha_at >= 0) {
        var a : double = 0.0
        if(!jd_number(params, alpha_at, &mut a) || a != a || a < 0.0 || a > 255.0) {
            *reason = string_view("alpha must be 0..255"); return string()
        }
        alpha_val = (a + 0.5) as u32
    }
    var result_mask : u32 = 0u32
    var result_color = color
    var result_alpha : u8 = 255u8
    {
        var g = ctx.shared.get().lock()
        if(enabled) { g.get().overlay_mask = g.get_ref().overlay_mask | mask }
        else { g.get().overlay_mask = g.get_ref().overlay_mask & (~mask) }
        if(have_color) {
            g.get().overlay_color = color
        } else if(alpha_at >= 0) {
            var c = g.get_ref().overlay_color
            c.a = alpha_val as u8
            g.get().overlay_color = c
        }
        if(alpha_at >= 0) { g.get().overlay_alpha = alpha_val as u8 }
        result_mask = g.get_ref().overlay_mask
        result_color = g.get_ref().overlay_color
        result_alpha = g.get_ref().overlay_alpha
    }
    var out = string()
    out.append_view(&string_view("{\"kind\":")); json_escape(&mut out, kind.to_view())
    out.append_view(&string_view(",\"enabled\":")); json_bool(&mut out, enabled)
    out.append_view(&string_view(",\"mask\":")); out.append_uinteger(result_mask as ubigint)
    out.append_view(&string_view(",\"layers\":")); overlay_mask_json(&mut out, result_mask)
    out.append_view(&string_view(",\"color\":["))
    out.append_uinteger(result_color.r as ubigint); out.append(',')
    out.append_uinteger(result_color.g as ubigint); out.append(',')
    out.append_uinteger(result_color.b as ubigint); out.append(',')
    out.append_uinteger(result_alpha as ubigint)
    out.append_view(&string_view("]}"))
    *ok = true
    return out
}

func make_overlay_get(ctx : &ServerContext) : string {
    var mask : u32 = 0u32
    var color = Color { r : 255u8, g : 32u8, b : 32u8, a : 255u8 }
    var alpha : u8 = 255u8
    {
        var g = ctx.shared.get().lock()
        mask = g.get_ref().overlay_mask
        color = g.get_ref().overlay_color
        alpha = g.get_ref().overlay_alpha
    }
    var out = string()
    out.append_view(&string_view("{\"mask\":")); out.append_uinteger(mask as ubigint)
    out.append_view(&string_view(",\"layers\":")); overlay_mask_json(&mut out, mask)
    out.append_view(&string_view(",\"color\":["))
    out.append_uinteger(color.r as ubigint); out.append(',')
    out.append_uinteger(color.g as ubigint); out.append(',')
    out.append_uinteger(color.b as ubigint); out.append(',')
    out.append_uinteger(alpha as ubigint)
    out.append_view(&string_view("]}"))
    return out
}

// ---- P5.1 node.highlight protocol ----------------------------------------

func highlight_status_name(status : u32) : string_view {
    if(status == HL_APPLIED) { return "applied" }
    if(status == HL_EXPIRED) { return "expired" }
    if(status == HL_NOT_FOUND) { return "not_found" }
    if(status == HL_CLEARED) { return "cleared" }
    return "queued"
}

func highlight_layer_name(layer : u32) : string_view {
    if(layer == HIGHLIGHT_LAYER_OUTLINE) { return "outline" }
    if(layer == HIGHLIGHT_LAYER_FILL) { return "fill" }
    return "both"
}

func highlight_layer_for(name : string_view) : u32 {
    if(name.equals(&string_view("outline"))) { return HIGHLIGHT_LAYER_OUTLINE }
    if(name.equals(&string_view("fill"))) { return HIGHLIGHT_LAYER_FILL }
    if(name.equals(&string_view("both"))) { return HIGHLIGHT_LAYER_BOTH }
    return 0u32
}

func make_highlight_result(ctx : &ServerContext, seq : u64, force_queued : bool) : string {
    var status = HL_QUEUED
    var index : u32 = 0u32
    var generation : u32 = 0u32
    var frame : u64 = 0u64
    var duration : u32 = HIGHLIGHT_DEFAULT_MS
    var layer : u32 = HIGHLIGHT_LAYER_BOTH
    var color = Color { r : 255u8, g : 64u8, b : 64u8, a : 255u8 }
    var active = false
    var bounds = Rect.zero()
    var device = Rect.zero()
    var expires_in : i64 = 0i64
    {
        var g = ctx.shared.get().lock()
        status = g.get_ref().highlight_status
        index = g.get_ref().highlight_index
        generation = g.get_ref().highlight_generation
        if(g.get_ref().highlight_active) { index = g.get_ref().highlight_index; generation = g.get_ref().highlight_generation }
        frame = g.get_ref().highlight_frame
        duration = g.get_ref().highlight_cmd.duration_ms
        layer = g.get_ref().highlight_layer
        color = g.get_ref().highlight_color
        active = g.get_ref().highlight_active
        bounds = g.get_ref().highlight_bounds
        device = g.get_ref().highlight_device_bounds
        var remain = g.get_ref().highlight_expires_ms - now_ms()
        if(remain > 0i64) { expires_in = remain }
        if(force_queued && !g.get_ref().highlight_cmd.clear) {
            index = g.get_ref().highlight_cmd.node_index
            generation = g.get_ref().highlight_cmd.node_generation
            bounds = Rect.zero()
            device = Rect.zero()
            expires_in = 0i64
        }
    }
    if(force_queued) { status = HL_QUEUED }
    var out = string()
    out.append_view(&string_view("{\"status\":"))
    json_escape(&mut out, highlight_status_name(status))
    out.append_view(&string_view(",\"seq\":")); out.append_uinteger(seq as ubigint)
    out.append_view(&string_view(",\"node_id\":"))
    if(index == 0u32 || generation == 0u32) { out.append_view(&string_view("null")) }
    else { json_node_id(&mut out, index, generation) }
    out.append_view(&string_view(",\"frame\":")); out.append_uinteger(frame as ubigint)
    out.append_view(&string_view(",\"bounds\":")); json_rect(&mut out, bounds)
    out.append_view(&string_view(",\"device_bounds\":")); json_rect(&mut out, device)
    out.append_view(&string_view(",\"duration_ms\":")); out.append_uinteger(duration as ubigint)
    out.append_view(&string_view(",\"expires_in_ms\":")); out.append_integer(expires_in as bigint)
    out.append_view(&string_view(",\"active\":")); json_bool(&mut out, active)
    out.append_view(&string_view(",\"layer\":")); json_escape(&mut out, highlight_layer_name(layer))
    out.append_view(&string_view(",\"color\":["))
    out.append_uinteger(color.r as ubigint); out.append(',')
    out.append_uinteger(color.g as ubigint); out.append(',')
    out.append_uinteger(color.b as ubigint); out.append(',')
    out.append_uinteger(color.a as ubigint)
    out.append_view(&string_view("]}"))
    return out
}

// ---- P5.5 inspector protocol ----------------------------------------------

func inspector_kind_mask(name : string_view) : u32 {
    if(name.equals(&string_view("boxes"))) { return OV_BOXES }
    if(name.equals(&string_view("layout"))) { return OV_LAYOUT }
    if(name.equals(&string_view("text"))) { return OV_TEXT }
    if(name.equals(&string_view("focus"))) { return OV_FOCUS }
    if(name.equals(&string_view("damage"))) { return OV_DAMAGE }
    if(name.equals(&string_view("fps"))) { return OV_FPS }
    if(name.equals(&string_view("semantics"))) { return OV_SEMANTICS }
    if(name.equals(&string_view("keys"))) { return OV_KEYS }
    if(name.equals(&string_view("tokens"))) { return OV_TOKENS }
    if(name.equals(&string_view("clip"))) { return OV_CLIP }
    if(name.equals(&string_view("panel"))) { return OV_PANEL }
    if(name.equals(&string_view("all"))) { return OV_INSPECTOR_ALL }
    return 0u32
}

func inspector_mask_json(out : &mut string, mask : u32) {
    out.append_view(&string_view("{\"boxes\":")); json_bool(out, (mask & OV_BOXES) != 0u32)
    out.append_view(&string_view(",\"layout\":")); json_bool(out, (mask & OV_LAYOUT) != 0u32)
    out.append_view(&string_view(",\"text\":")); json_bool(out, (mask & OV_TEXT) != 0u32)
    out.append_view(&string_view(",\"focus\":")); json_bool(out, (mask & OV_FOCUS) != 0u32)
    out.append_view(&string_view(",\"damage\":")); json_bool(out, (mask & OV_DAMAGE) != 0u32)
    out.append_view(&string_view(",\"fps\":")); json_bool(out, (mask & OV_FPS) != 0u32)
    out.append_view(&string_view(",\"semantics\":")); json_bool(out, (mask & OV_SEMANTICS) != 0u32)
    out.append_view(&string_view(",\"keys\":")); json_bool(out, (mask & OV_KEYS) != 0u32)
    out.append_view(&string_view(",\"tokens\":")); json_bool(out, (mask & OV_TOKENS) != 0u32)
    out.append_view(&string_view(",\"clip\":")); json_bool(out, (mask & OV_CLIP) != 0u32)
    out.append_view(&string_view(",\"panel\":")); json_bool(out, (mask & OV_PANEL) != 0u32)
    out.append('}')
}

func inspector_selection_json(out : &mut string, snap : &DebugSnapshot, idx : i32) {
    if(idx < 0) { out.append_view(&string_view("null")); return }
    unsafe {
        var n = snap.nodes.get_ptr(idx as size_t)
        json_node_full(out, &*n)
        // Extend the full node with the inspector-only fields: the live focus
        // path (parent chain) and the real child count.
        if(out.size() > 0u) { out.resize(out.size() - 1u) }
        out.append_view(&string_view(",\"key_hash_hex\":\""))
        var kh = string()
        append_hash_hex(&mut kh, n.key_hash)
        out.append_view(kh.to_view())
        out.append_view(&string_view("\",\"child_count\":"))
        var c : u32 = 0u32
        var i : size_t = 0u
        while(i < snap.nodes.size()) {
            var cn = unsafe(snap.nodes.get_ptr(i))
            if(cn.parent == idx) { c = c + 1u32 }
            i = i + 1u
        }
        out.append_uinteger(c as ubigint)
        out.append_view(&string_view(",\"focused\":")); json_bool(out, n.focused)
        out.append_view(&string_view(",\"focus_path\":["))
        var cur = n.parent
        var first = true
        var steps : u32 = 0u32
        while(cur >= 0 && steps < 32u32) {
            if(!first) { out.append(',') }
            first = false
            var pn = unsafe(snap.nodes.get_ptr(cur as size_t))
            json_node_id(out, cur as u32, unsafe(pn.generation))
            cur = unsafe(pn.parent)
            steps = steps + 1u32
        }
        // Real focused-node chain: the currently focused live node and its
        // ancestors (empty when nothing has focus in this frame).
        var focus_idx = -1i32
        var fi : size_t = 0u
        while(fi < snap.nodes.size()) {
            var fn = unsafe(snap.nodes.get_ptr(fi))
            if(fn.focused) { focus_idx = fi as i32; break }
            fi = fi + 1u
        }
        out.append_view(&string_view("],\"focus_chain\":["))
        var ff = true
        var fsteps : u32 = 0u32
        var fcur = focus_idx
        while(fcur >= 0 && fsteps < 32u32) {
            if(!ff) { out.append(',') }
            ff = false
            var pn = unsafe(snap.nodes.get_ptr(fcur as size_t))
            json_node_id(out, fcur as u32, unsafe(pn.generation))
            fcur = unsafe(pn.parent)
            fsteps = fsteps + 1u32
        }
        out.append_view(&string_view("]}"))
    }
}

func make_inspector_get(ctx : &ServerContext, snap : &DebugSnapshot) : string {
    var enabled = false
    var mask : u32 = 0u32
    var pick = false
    var panel = false
    var revision : u64 = 0u64
    var has_sel = false
    var sel_hash : u64 = 0u64
    var sel_tag : u64 = 0u64
    var sel_id : u64 = 0u64
    var sel_index : u32 = 0u32
    var sel_gen : u32 = 0u32
    var sel_test = string()
    {
        var g = ctx.shared.get().lock()
        enabled = g.get_ref().inspector_enabled
        mask = g.get_ref().inspector_mask
        pick = g.get_ref().inspector_pick
        panel = g.get_ref().inspector_panel
        revision = g.get_ref().inspector_revision
        has_sel = g.get_ref().inspector_has_selection
        sel_hash = g.get_ref().inspector_sel_key_hash
        sel_tag = g.get_ref().inspector_sel_key_tag
        sel_id = g.get_ref().inspector_sel_key_id
        sel_index = g.get_ref().inspector_sel_index
        sel_gen = g.get_ref().inspector_sel_generation
        sel_test = dbg_copy(g.get_ref().inspector_sel_test_id.to_view())
    }
    var idx = -1i32
    if(has_sel) {
        idx = snapshot_find_index(snap, sel_index, sel_gen)
        if(idx < 0) {
            // Rebuilds reissue generations; the key identity is the durable
            // selection, with test_id as the explicit author fallback.
            var i : size_t = 0u
            while(i < snap.nodes.size()) {
                var n = unsafe(snap.nodes.get_ptr(i))
                var kh = unsafe(n.key_hash)
                var kt = unsafe(n.key_tag)
                var ki = unsafe(n.key_id)
                if(kh == sel_hash && kt == sel_tag && ki == sel_id) { idx = i as i32; break }
                i = i + 1u
            }
        }
        if(idx < 0 && sel_test.size() > 0u) {
            var tv = sel_test.to_view()
            var i : size_t = 0u
            while(i < snap.nodes.size()) {
                var n = unsafe(snap.nodes.get_ptr(i))
                var ntv = unsafe(n.test_id.to_view())
                if(ntv.equals(&tv)) { idx = i as i32; break }
                i = i + 1u
            }
        }
    }
    var out = string()
    out.append_view(&string_view("{\"enabled\":")); json_bool(&mut out, enabled)
    out.append_view(&string_view(",\"mask\":")); out.append_uinteger(mask as ubigint)
    out.append_view(&string_view(",\"layers\":")); inspector_mask_json(&mut out, mask)
    out.append_view(&string_view(",\"pick\":")); json_bool(&mut out, pick)
    out.append_view(&string_view(",\"panel\":")); json_bool(&mut out, panel)
    out.append_view(&string_view(",\"revision\":")); out.append_uinteger(revision as ubigint)
    out.append_view(&string_view(",\"frame\":")); out.append_uinteger(snap.frame as ubigint)
    out.append_view(&string_view(",\"fps\":")); out.append_float(snap.fps as float, 2)
    out.append_view(&string_view(",\"selected\":"))
    inspector_selection_json(&mut out, snap, idx)
    out.append_view(&string_view(",\"key\":\""))
    if(idx >= 0) {
        var kh = string()
        var n = unsafe(snap.nodes.get_ptr(idx as size_t))
        append_hash_hex(&mut kh, unsafe(n.key_hash))
        out.append_view(kh.to_view())
    }
    out.append_view(&string_view("\",\"test_id\":"))
    if(idx >= 0) {
        var n = unsafe(snap.nodes.get_ptr(idx as size_t))
        json_escape(&mut out, unsafe(n.test_id.to_view()))
    } else {
        json_escape(&mut out, sel_test.to_view())
    }
    out.append_view(&string_view("}"))
    return out
}

func inspector_target_index(snap : &DebugSnapshot, target : string_view) : i32 {
    if(target.size() == 0u) { return -1i32 }
    if(target.equals(&string_view("none")) || target.equals(&string_view("null"))) { return -1i32 }
    var nref = parse_node_id(target)
    if(nref.valid) {
        var idx = snapshot_find_index(snap, nref.index, nref.generation)
        if(idx >= 0) { return idx }
    }
    var i : size_t = 0u
    while(i < snap.nodes.size()) {
        var n = unsafe(snap.nodes.get_ptr(i))
        var ntv = unsafe(n.test_id.to_view())
        if(ntv.equals(&target)) { return i as i32 }
        i = i + 1u
    }
    return -1i32
}

func make_inspector_set(ctx : &ServerContext, snap : &DebugSnapshot, params : &vector<JsonField>,
                        ok : &mut bool, reason : &mut string_view) : string {
    *ok = false
    var enabled = false
    var has_enabled = jd_bool(params, jd_find(params, string_view("enabled")), &mut enabled)
    var pick = false
    var has_pick = jd_bool(params, jd_find(params, string_view("pick")), &mut pick)
    var panel = false
    var has_panel = jd_bool(params, jd_find(params, string_view("panel")), &mut panel)
    var color = Color { r : 0u8, g : 220u8, b : 255u8, a : 255u8 }
    var have_color = false
    if(!jd_color(params, jd_find(params, string_view("color")), &mut color, &mut have_color)) {
        *reason = string_view("color must be [r,g,b(,a)] or #rrggbb"); return string()
    }
    var alpha_val : u32 = 255u32
    var alpha_at = jd_find(params, string_view("alpha"))
    if(alpha_at >= 0) {
        var a : double = 0.0
        if(!jd_number(params, alpha_at, &mut a) || a != a || a < 0.0 || a > 255.0) {
            *reason = string_view("alpha must be 0..255"); return string()
        }
        alpha_val = (a + 0.5) as u32
    }
    // Parse layer toggles (object) or an "all"/"none"/comma string.
    // `layers` is a replacement set: object booleans or a layer-name string.
    // Omitting it keeps the current mask (individual toggles still work by
    // sending the desired complete set).
    var set_mask : u32 = 0u32
    var has_layers = false
    var layers_at = jd_find(params, string_view("layers"))
    if(layers_at >= 0) {
        has_layers = true
        var raw = string()
        if(!jd_raw(params, layers_at, &mut raw)) { *reason = string_view("layers must be an object or string"); return string() }
        var lv = raw.to_view()
        if(lv.size() > 0u && (unsafe(lv.data()[0]) as u8) == 123u8) {
            var lf = vector<JsonField>()
            if(!jd_parse_fields(lv, &mut lf)) { *reason = string_view("layers object is invalid"); return string() }
            var li : size_t = 0u
            while(li < lf.size()) {
                var f = unsafe(lf.get_ptr(li))
                var bit = inspector_kind_mask(unsafe(f.key.to_view()))
                if(bit == 0u32) { *reason = string_view("unknown inspector layer"); return string() }
                var on = false
                if(!jd_bool(&lf, li as i32, &mut on)) { *reason = string_view("layer values must be booleans"); return string() }
                if(on) { set_mask = set_mask | bit }
                li = li + 1u
            }
        } else {
            var lname = string()
            if(!jd_string(params, layers_at, &mut lname)) { *reason = string_view("layers must be an object or string"); return string() }
            var lv2 = lname.to_view()
            if(lv2.equals(&string_view("none"))) { set_mask = 0u32 }
            else {
                var bit = inspector_kind_mask(lv2)
                if(bit == 0u32) { *reason = string_view("unknown inspector layer"); return string() }
                set_mask = bit
            }
        }
    }
    var target = string()
    var has_target = jd_string(params, jd_find(params, string_view("select")), &mut target)
    if(!has_target) { has_target = jd_string(params, jd_find(params, string_view("node_id")), &mut target) }
    var target_test = string()
    var has_target_test = jd_string(params, jd_find(params, string_view("select_test_id")), &mut target_test)
    var clear_sel = false
    var has_clear = jd_bool(params, jd_find(params, string_view("clear_selection")), &mut clear_sel)
    var sel_idx = -1i32
    if(has_target) { sel_idx = inspector_target_index(snap, target.to_view()) }
    if(sel_idx < 0 && has_target_test) { sel_idx = inspector_target_index(snap, target_test.to_view()) }
    if((has_target || has_target_test) && !has_clear && sel_idx < 0) {
        *reason = string_view("select target was not found in the live tree"); return string()
    }
    if(!has_enabled && !has_pick && !has_panel && !has_layers &&
       !have_color && alpha_at < 0 && !has_target && !has_target_test && !has_clear) {
        *reason = string_view("inspector.set needs enabled, layers, pick, panel, color, alpha, select or clear_selection")
        return string()
    }
    {
        var g = ctx.shared.get().lock()
        var cur_mask = g.get_ref().inspector_mask
        if(has_layers) { cur_mask = set_mask }
        var cur_rev = g.get_ref().inspector_revision
        var cur_serial = g.get_ref().host_serial
        var sel_has = g.get_ref().inspector_has_selection
        var sel_ix = g.get_ref().inspector_sel_index
        var sel_gen = g.get_ref().inspector_sel_generation
        var sel_kh = g.get_ref().inspector_sel_key_hash
        var sel_kt = g.get_ref().inspector_sel_key_tag
        var sel_ki = g.get_ref().inspector_sel_key_id
        var sel_tid = dbg_copy(g.get_ref().inspector_sel_test_id.to_view())
        if(has_clear && clear_sel) { sel_has = false; sel_tid = string() }
        if(sel_idx >= 0) {
            var n = unsafe(snap.nodes.get_ptr(sel_idx as size_t))
            sel_has = true
            sel_ix = unsafe(n.index)
            sel_gen = unsafe(n.generation)
            sel_kh = unsafe(n.key_hash)
            sel_kt = unsafe(n.key_tag)
            sel_ki = unsafe(n.key_id)
            var ntv = unsafe(n.test_id.to_view())
            sel_tid = dbg_copy(ntv)
        }
        if(has_enabled) { g.get().inspector_enabled = enabled }
        if(has_pick) { g.get().inspector_pick = pick }
        if(has_panel) { g.get().inspector_panel = panel }
        g.get().inspector_mask = cur_mask
        if(have_color) { g.get().inspector_color = color }
        if(alpha_at >= 0) { g.get().inspector_alpha = alpha_val as u8 }
        g.get().inspector_has_selection = sel_has
        g.get().inspector_sel_index = sel_ix
        g.get().inspector_sel_generation = sel_gen
        g.get().inspector_sel_key_hash = sel_kh
        g.get().inspector_sel_key_tag = sel_kt
        g.get().inspector_sel_key_id = sel_ki
        g.get().inspector_sel_test_id = sel_tid
        g.get().inspector_revision = cur_rev + 1u64
        g.get().host_dirty = true
        g.get().host_serial = cur_serial + 1u64
        g.get().cv.notify_all()
    }
    *ok = true
    return make_inspector_get(ctx, snap)
}

func make_capture_start(ctx : &ServerContext, params : &vector<JsonField>, ok : &mut bool,
                        reason : &mut string_view, err_code : &mut int, err_ui : &mut string_view,
                        target : WindowId, has_target : bool) : string {
    *ok = false
    *err_code = ERR_INVALID_PARAMS
    *err_ui = string_view("InvalidArgument")
    var req = string()
    if(!jd_string(params, jd_find(params, string_view("path")), &mut req) || req.size() == 0u) {
        *reason = string_view("path is required"); return string()
    }
    var fps_num : double = 0.0
    var fps_at = jd_find(params, string_view("fps"))
    if(fps_at >= 0) {
        if(!jd_number(params, fps_at, &mut fps_num) || fps_num != fps_num || fps_num < 0.0 || fps_num > 240.0) {
            *reason = string_view("fps must be 0..240"); return string()
        }
    }
    var max_frames : u32 = 16u32
    var mf_at = jd_find(params, string_view("max_frames"))
    if(mf_at >= 0) {
        var mf : u64 = 0u64
        if(!jd_u64(params, mf_at, &mut mf) || mf == 0u64 || mf > CAPTURE_MAX_FRAMES as u64) {
            *reason = string_view("max_frames must be 1..300"); return string()
        }
        max_frames = mf as u32
    }
    var include_input = true
    var ii_at = jd_find(params, string_view("include_input"))
    if(ii_at >= 0 && !jd_bool(params, ii_at, &mut include_input)) {
        *reason = string_view("include_input must be a boolean"); return string()
    }
    var include_shots = true
    var is_at = jd_find(params, string_view("include_screenshots"))
    if(is_at >= 0 && !jd_bool(params, is_at, &mut include_shots)) {
        *reason = string_view("include_screenshots must be a boolean"); return string()
    }
    var root = string()
    {
        var g = ctx.shared.get().lock()
        root = g.get_ref().capture_root.copy()
    }
    if(root.size() == 0u) {
        *err_code = ERR_UNAUTHORIZED
        *err_ui = string_view("PermissionDenied")
        *reason = string_view("CHEMICAL_UI_CAPTURE_ROOT is not configured")
        return string()
    }
    // Lexical root for path construction (must be absolute); then create it and
    // resolve symlinks. realpath() is what actually confines the capture: a
    // symlink inside the root that points elsewhere is rejected below instead of
    // being treated as a prefix match.
    var lex_root = canonical_path(root.to_view())
    if(lex_root.size() == 0u) {
        *err_code = ERR_INVALID_PARAMS
        *err_ui = string_view("InvalidArgument")
        *reason = string_view("capture root must be an absolute path")
        return string()
    }
    if(!make_dir_at(lex_root.to_view())) {
        *err_code = ERR_INTERNAL
        *err_ui = string_view("Io")
        *reason = string_view("capture root is not available")
        return string()
    }
    if(!path_is_directory(lex_root.to_view())) {
        *err_code = ERR_INVALID_PARAMS
        *err_ui = string_view("InvalidArgument")
        *reason = string_view("capture root is not a directory")
        return string()
    }
    var canon_root = real_path(lex_root.to_view())
    if(canon_root.size() == 0u) {
        *err_code = ERR_INTERNAL
        *err_ui = string_view("Io")
        *reason = string_view("capture root cannot be canonicalized")
        return string()
    }
    var candidate = string()
    if(!confined_path(lex_root.to_view(), req.to_view(), &mut candidate)) {
        *err_code = ERR_UNAUTHORIZED
        *err_ui = string_view("PermissionDenied")
        *reason = string_view("capture path escapes the configured capture root")
        return string()
    }
    if(has_symlink_component(lex_root.to_view(), candidate.to_view())) {
        *err_code = ERR_UNAUTHORIZED
        *err_ui = string_view("PermissionDenied")
        *reason = string_view("capture path contains a symlink component")
        return string()
    }
    if(!make_dir_at(candidate.to_view())) {
        *err_code = ERR_INTERNAL
        *err_ui = string_view("Io")
        *reason = string_view("capture directory could not be created")
        return string()
    }
    // create_dir_all treats any existing path as success (including a regular
    // file). Capture must not start on a non-directory final component.
    if(!path_is_directory(candidate.to_view())) {
        *err_code = ERR_INVALID_PARAMS
        *err_ui = string_view("InvalidArgument")
        *reason = string_view("capture path is not a directory")
        return string()
    }
    var canon_dir = real_path(candidate.to_view())
    if(canon_dir.size() == 0u || !path_starts_with(canon_root.to_view(), canon_dir.to_view())) {
        *err_code = ERR_UNAUTHORIZED
        *err_ui = string_view("PermissionDenied")
        *reason = string_view("capture directory resolves outside the configured capture root")
        return string()
    }
    var id = string()
    id.append_view(&string_view("cap-"))
    id.append_integer(current_pid() as bigint)
    id.append('-')
    id.append_integer(now_ms() as bigint)
    var result = string()
    {
        var g = ctx.shared.get().lock()
        if(g.get_ref().capture_active) {
            *err_code = ERR_BUSY
            *err_ui = string_view("Busy")
            *reason = string_view("a capture is already active")
            return string()
        }
        g.get().capture_active = true
        g.get().capture_id = id.copy()
        g.get().capture_dir = canon_dir.copy()
        g.get().capture_root = canon_root.copy()
        g.get().capture_start_ms = now_ms()
        g.get().capture_last_ms = 0i64
        g.get().capture_window_set = has_target
        g.get().capture_window_index = target.index()
        g.get().capture_window_generation = target.generation()
        g.get().capture_fps = (fps_num + 0.5) as u32
        g.get().capture_max_frames = max_frames
        g.get().capture_include_input = include_input
        g.get().capture_include_screenshots = include_shots
        g.get().capture_dropped = 0u64
        g.get().capture_meta.clear()
        g.get().capture_pixels.clear()
        g.get().capture_bytes = 0u64
        g.get().capture_inputs.clear()
        g.get().capture_input_dropped = 0u64
        g.get().capture_seq = 0u64
    }
    result.append_view(&string_view("{\"capture_id\":"))
    json_escape(&mut result, id.to_view())
    result.append_view(&string_view(",\"path\":"))
    json_escape(&mut result, canon_dir.to_view())
    result.append_view(&string_view(",\"fps\":")); result.append_uinteger(((fps_num + 0.5) as u32) as ubigint)
    result.append_view(&string_view(",\"max_frames\":")); result.append_uinteger(max_frames as ubigint)
    result.append_view(&string_view(",\"include_input\":")); json_bool(&mut result, include_input)
    result.append_view(&string_view(",\"include_screenshots\":")); json_bool(&mut result, include_shots)
    result.append_view(&string_view(",\"window\":"))
    if(has_target) { json_window_id(&mut result, target.index(), target.generation()) }
    else { result.append_view(&string_view("null")) }
    result.append('}')
    *ok = true
    return result
}

func input_kind_name(kind : u32) : string_view {
    if(kind == IN_PRESS) { return "press" }
    if(kind == IN_RELEASE) { return "release" }
    if(kind == IN_MOVE) { return "move" }
    if(kind == IN_KEY_DOWN) { return "key_down" }
    if(kind == IN_KEY_UP) { return "key_up" }
    if(kind == IN_TEXT) { return "text" }
    if(kind == IN_COMMAND) { return "command" }
    if(kind == IN_WINDOW) { return "window" }
    if(kind == IN_ACTION) { return "action" }
    return "unknown"
}

func append_input_json(out : &mut string, r : &DebugInputRecord) {
    out.append_view(&string_view("{\"seq\":")); out.append_uinteger(r.seq as ubigint)
    out.append_view(&string_view(",\"ts_ms\":")); out.append_integer(r.ts_ms as bigint)
    out.append_view(&string_view(",\"frame\":")); out.append_uinteger(r.frame as ubigint)
    out.append_view(&string_view(",\"kind\":")); json_escape(out, input_kind_name(r.kind))
    out.append_view(&string_view(",\"x\":")); out.append_float(r.x, 2)
    out.append_view(&string_view(",\"y\":")); out.append_float(r.y, 2)
    out.append_view(&string_view(",\"button\":")); out.append_uinteger(r.button as ubigint)
    out.append_view(&string_view(",\"key_code\":")); out.append_integer(r.key_code as bigint)
    out.append_view(&string_view(",\"command\":")); out.append_uinteger(r.command as ubigint)
    out.append_view(&string_view(",\"window\":")); out.append_uinteger(r.window as ubigint)
    out.append_view(&string_view(",\"text\":")); json_escape(out, r.text.to_view())
    out.append_view(&string_view(",\"test_id\":")); json_escape(out, r.test_id.to_view())
    out.append_view(&string_view(",\"node\":"))
    json_node_id(out, r.node_index, r.node_generation)
    out.append_view(&string_view(",\"result_frame\":")); out.append_uinteger(r.result_frame as ubigint)
    out.append_view(&string_view(",\"result_hash\":"))
    var hx = string(); append_hash_hex(&mut hx, r.result_hash); json_escape(out, hx.to_view())
    out.append('}')
}

func make_capture_stop(ctx : &ServerContext, params : &vector<JsonField>, ok : &mut bool,
                       reason : &mut string_view, err_code : &mut int, err_ui : &mut string_view) : string {
    *ok = false
    *err_code = ERR_INVALID_PARAMS
    *err_ui = string_view("InvalidArgument")
    var active = false
    var id = string()
    var dir = string()
    var include_input = true
    var include_shots = true
    var cap_window_set = false
    var cap_wi : u32 = 0u32
    var cap_wg : u32 = 0u32
    var dropped = 0u64
    var input_dropped = 0u64
    var metas = vector<DebugCaptureMeta>()
    var pixels = vector<u8>()
    {
        var g = ctx.shared.get().lock()
        active = g.get_ref().capture_active
        id = g.get_ref().capture_id.copy()
        dir = g.get_ref().capture_dir.copy()
        include_input = g.get_ref().capture_include_input
        include_shots = g.get_ref().capture_include_screenshots
        cap_window_set = g.get_ref().capture_window_set
        cap_wi = g.get_ref().capture_window_index
        cap_wg = g.get_ref().capture_window_generation
        dropped = g.get_ref().capture_dropped
        input_dropped = g.get_ref().capture_input_dropped
        var mi : size_t = 0u
        while(mi < g.get_ref().capture_meta.size()) {
            unsafe { metas.push(g.get_ref().capture_meta.get_ptr(mi)[0]) }
            mi = mi + 1u
        }
        var pn = g.get_ref().capture_pixels.size()
        pixels.resize(pn)
        if(pn > 0u) {
            unsafe { memcpy(pixels.mutable_data() as *mut void, g.get_ref().capture_pixels.data() as *mut void, pn) }
        }
        g.get().capture_active = false
        g.get().capture_meta.clear()
        g.get().capture_pixels.clear()
        g.get().capture_bytes = 0u64
    }
    var input_count : size_t = 0u
    {
        var g = ctx.shared.get().lock()
        input_count = g.get_ref().capture_inputs.size()
    }
    if(!active && metas.size() == 0u && input_count == 0u) {
        *reason = string_view("no capture is active"); return string()
    }
    if(dir.size() == 0u) {
        *err_code = ERR_INTERNAL
        *err_ui = string_view("Io")
        *reason = string_view("capture directory is missing")
        return string()
    }
    var frames_dir = dir.copy()
    frames_dir.append_view(&string_view("/frames"))
    var png_written : u32 = 0u32
    var manifest_frames = string()
    var i : size_t = 0u
    while(i < metas.size()) {
        unsafe {
            var mp = metas.get_ptr(i)
            if(include_shots) {
                var fv = vector<u8>()
                fv.resize(mp.bytes as size_t)
                if(mp.bytes > 0u) {
                    var src = pixels.get_ptr(mp.offset as size_t)
                    memcpy(fv.mutable_data() as *mut void, src as *mut void, mp.bytes as size_t)
                }
                var png = png_from_rgba(mp.width, mp.height, &fv)
                if(png is Result.Ok) {
                    var Ok(bytes) = png else return string()
                    if(has_symlink_component(dir.to_view(), frames_dir.to_view())) {
                        *err_code = ERR_UNAUTHORIZED
                        *err_ui = string_view("PermissionDenied")
                        *reason = string_view("capture frames path contains a symlink component")
                        return string()
                    }
                    if(!make_dir_at(frames_dir.to_view())) {
                        *err_code = ERR_INTERNAL
                        *err_ui = string_view("Io")
                        *reason = string_view("capture frames directory could not be created")
                        return string()
                    }
                    var canon_frames = real_path(frames_dir.to_view())
                    if(canon_frames.size() == 0u || !path_starts_with(dir.to_view(), canon_frames.to_view())) {
                        *err_code = ERR_UNAUTHORIZED
                        *err_ui = string_view("PermissionDenied")
                        *reason = string_view("capture frames directory resolves outside the capture directory")
                        return string()
                    }
                    var file = frames_dir.copy()
                    file.append_view(&string_view("/frame-"))
                    file.append_uinteger(mp.seq as ubigint)
                    file.append_view(&string_view(".png"))
                    if(!write_file_at(file.to_view(), bytes.as_span())) {
                        *err_code = ERR_INTERNAL
                        *err_ui = string_view("Io")
                        *reason = string_view("capture frame PNG could not be written")
                        return string()
                    }
                    png_written = png_written + 1u32
                }
            }
            if(i > 0u) { manifest_frames.append(',') }
            manifest_frames.append_view(&string_view("{\"seq\":")); manifest_frames.append_uinteger(mp.seq as ubigint)
            manifest_frames.append_view(&string_view(",\"frame\":")); manifest_frames.append_uinteger(mp.frame as ubigint)
            manifest_frames.append_view(&string_view(",\"ts_ms\":")); manifest_frames.append_integer(mp.ts_ms as bigint)
            manifest_frames.append_view(&string_view(",\"width\":")); manifest_frames.append_uinteger(mp.width as ubigint)
            manifest_frames.append_view(&string_view(",\"height\":")); manifest_frames.append_uinteger(mp.height as ubigint)
            manifest_frames.append_view(&string_view(",\"hash\":"))
            var hx = string(); append_hash_hex(&mut hx, mp.hash); json_escape(&mut manifest_frames, hx.to_view())
            manifest_frames.append_view(&string_view(",\"png\":"))
            var rel = string(); rel.append_view(&string_view("frames/frame-")); rel.append_uinteger(mp.seq as ubigint); rel.append_view(&string_view(".png"))
            if(include_shots) { json_escape(&mut manifest_frames, rel.to_view()) } else { manifest_frames.append_view(&string_view("null")) }
            manifest_frames.append('}')
        }
        i = i + 1u
    }
    var manifest_inputs = string()
    var inputs_text = string()
    {
        var g = ctx.shared.get().lock()
        var ii : size_t = 0u
        while(ii < g.get_ref().capture_inputs.size()) {
            unsafe {
                var r = g.get_ref().capture_inputs.get_ptr(ii)
                if(ii > 0u) { manifest_inputs.append(','); inputs_text.append('\n') }
                append_input_json(&mut manifest_inputs, &*r)
                append_input_json(&mut inputs_text, &*r)
            }
            ii = ii + 1u
        }
    }
    var manifest = string()
    manifest.append_view(&string_view("{\"capture_id\":")); json_escape(&mut manifest, id.to_view())
    manifest.append_view(&string_view(",\"protocol\":")); json_escape(&mut manifest, protocol_name())
    manifest.append_view(&string_view(",\"frames\":[")); manifest.append_view(&manifest_frames.to_view()); manifest.append(']')
    manifest.append_view(&string_view(",\"inputs\":[")); manifest.append_view(&manifest_inputs.to_view()); manifest.append(']')
    manifest.append_view(&string_view(",\"include_input\":")); json_bool(&mut manifest, include_input)
    manifest.append_view(&string_view(",\"include_screenshots\":")); json_bool(&mut manifest, include_shots)
    manifest.append_view(&string_view(",\"dropped\":")); manifest.append_uinteger(dropped as ubigint)
    manifest.append_view(&string_view(",\"input_dropped\":")); manifest.append_uinteger(input_dropped as ubigint)
    manifest.append_view(&string_view("}\n"))
    var manifest_path = dir.copy(); manifest_path.append_view(&string_view("/manifest.json"))
    var manifest_ok = write_file_at(manifest_path.to_view(), manifest.as_bytes())
    var inputs_path = dir.copy(); inputs_path.append_view(&string_view("/inputs.jsonl"))
    var inputs_ok = true
    if(include_input) {
        if(inputs_text.size() > 0u) { inputs_text.append('\n') }
        inputs_ok = write_file_at(inputs_path.to_view(), inputs_text.as_bytes())
    }
    // Keep a small summary for capture.replay (the frame pixels themselves are
    // released after the files are written).
    var nums = vector<u64>()
    var hashes = vector<u64>()
    i = 0u
    while(i < metas.size()) {
        unsafe {
            var f = metas.get_ptr(i)
            nums.push(f.frame)
            hashes.push(f.hash)
        }
        i = i + 1u
    }
    {
        var g = ctx.shared.get().lock()
        g.get().last_capture_id = id.copy()
        g.get().last_frame_numbers = nums
        g.get().last_frame_hashes = hashes
    }
    var out = string()
    out.append_view(&string_view("{\"capture_id\":")); json_escape(&mut out, id.to_view())
    out.append_view(&string_view(",\"stopped\":true,\"path\":")); json_escape(&mut out, dir.to_view())
    out.append_view(&string_view(",\"frames\":")); out.append_uinteger(metas.size() as ubigint)
    out.append_view(&string_view(",\"png_files\":")); out.append_uinteger(png_written as ubigint)
    out.append_view(&string_view(",\"inputs\":")); out.append_uinteger(input_count as ubigint)
    out.append_view(&string_view(",\"window\":"))
    if(cap_window_set) { json_window_id(&mut out, cap_wi, cap_wg) }
    else { out.append_view(&string_view("null")) }
    out.append_view(&string_view(",\"dropped\":")); out.append_uinteger(dropped as ubigint)
    out.append_view(&string_view(",\"input_dropped\":")); out.append_uinteger(input_dropped as ubigint)
    out.append_view(&string_view(",\"manifest\":")); json_bool(&mut out, manifest_ok)
    out.append_view(&string_view(",\"inputs_file\":")); json_bool(&mut out, inputs_ok)
    out.append('}')
    *ok = true
    return out
}

func wait_frame_after(ctx : &ServerContext, base : u64, timeout_ms : u64) : u64 {
    var start = now_ms()
    while(now_ms() - start <= timeout_ms as i64) {
        var f = current_frame(ctx)
        if(f > base) { return f }
        if(!server_running(ctx)) { return 0u64 }
        std::concurrent.sleep_ms(2u)
    }
    return 0u64
}

func make_capture_replay(ctx : &ServerContext, params : &vector<JsonField>, ok : &mut bool,
                         reason : &mut string_view, err_code : &mut int, err_ui : &mut string_view) : string {
    *ok = false
    *err_code = ERR_INVALID_PARAMS
    *err_ui = string_view("InvalidArgument")
    var want_id = string()
    var id_at = jd_find(params, string_view("capture_id"))
    if(id_at >= 0 && !jd_string(params, id_at, &mut want_id)) {
        *reason = string_view("capture_id must be a string"); return string()
    }
    var hashes = vector<u64>()
    var nums = vector<u64>()
    var last_id = string()
    var input_count : size_t = 0u
    {
        var g = ctx.shared.get().lock()
        last_id = g.get_ref().last_capture_id.copy()
        var hi : size_t = 0u
        while(hi < g.get_ref().last_frame_hashes.size()) {
            unsafe { hashes.push(g.get_ref().last_frame_hashes.get_ptr(hi)[0]) }
            hi = hi + 1u
        }
        var ni : size_t = 0u
        while(ni < g.get_ref().last_frame_numbers.size()) {
            unsafe { nums.push(g.get_ref().last_frame_numbers.get_ptr(ni)[0]) }
            ni = ni + 1u
        }
        input_count = g.get_ref().capture_inputs.size()
    }
    if(input_count == 0u) {
        *reason = string_view("no captured inputs are retained; capture first")
        return string()
    }
    if(want_id.size() > 0u && !want_id.to_view().equals(&last_id.to_view())) {
        *err_code = ERR_NOT_FOUND
        *err_ui = string_view("NotFound")
        *reason = string_view("capture_id is not the retained capture")
        return string()
    }
    var cases = string()
    var exact : u32 = 0u32
    var mismatched : u32 = 0u32
    var skipped : u32 = 0u32
    var i : size_t = 0u
    while(i < input_count) {
        var rseq : u64 = 0u64
        var rkind : u32 = 0u32
        var rtest : string = string()
        var rhash : u64 = 0u64
        {
            var g = ctx.shared.get().lock()
            unsafe {
                var r = g.get_ref().capture_inputs.get_ptr(i)
                rseq = r.seq
                rkind = r.kind
                rtest = r.test_id.copy()
                rhash = r.result_hash
            }
        }
        var replayable = (rkind == IN_ACTION || rkind == IN_PRESS) && rtest.size() > 0u && rhash != 0u64
        if(i > 0u) { cases.append(',') }
        cases.append_view(&string_view("{\"seq\":")); cases.append_uinteger(rseq as ubigint)
        cases.append_view(&string_view(",\"kind\":")); json_escape(&mut cases, input_kind_name(rkind))
        cases.append_view(&string_view(",\"test_id\":")); json_escape(&mut cases, rtest.to_view())
        if(!replayable) {
            skipped = skipped + 1u32
            cases.append_view(&string_view(",\"status\":\"skipped\",\"reason\":"))
            if(rhash == 0u64) { json_escape(&mut cases, string_view("no captured result frame")) }
            else { json_escape(&mut cases, string_view("input kind is not deterministic through action.invoke")) }
            cases.append('}')
        } else {
            var boxp = acquire_snapshot(ctx)
            var idx : i32 = -1
            var base_frame : u64 = 0u64
            if(boxp != null) {
                base_frame = unsafe(boxp.data.frame)
                idx = snapshot_test_id_index(unsafe(&boxp.data), rtest.to_view())
                release_snapshot(ctx, boxp)
            }
            if(idx < 0) {
                skipped = skipped + 1u32
                cases.append_view(&string_view(",\"status\":\"skipped\",\"reason\":\"stale test_id\"}"))
            } else {
                var before = server_actions_dispatched(ctx)
                var resolved = false
                var live_index : u32 = 0u32
                var box2 = acquire_snapshot(ctx)
                if(box2 != null) {
                    var ii2 = snapshot_test_id_index(unsafe(&box2.data), rtest.to_view())
                    if(ii2 >= 0) {
                        var nn = unsafe(box2.data.nodes.get_ptr(ii2 as size_t))
                        live_index = unsafe(nn.index)
                        resolved = true
                    }
                    release_snapshot(ctx, box2)
                }
                if(!resolved || !server_request_action(ctx, live_index)) {
                    skipped = skipped + 1u32
                    cases.append_view(&string_view(",\"status\":\"skipped\",\"reason\":\"action queue rejected the input\"}"))
                } else {
                    var dispatched = false
                    var wait_start = now_ms()
                    while(now_ms() - wait_start <= 2500i64) {
                        if(server_actions_dispatched(ctx) > before) { dispatched = true; break }
                        if(!server_running(ctx)) { break }
                        std::concurrent.sleep_ms(2u)
                    }
                    var got_frame = wait_frame_after(ctx, base_frame, 2500u64)
                    var got_hash : u64 = 0u64
                    var have_hash = false
                    if(dispatched && got_frame != 0u64) {
                        var serial = request_grab(ctx, got_frame)
                        if(wait_grab(ctx, serial, GRAB_WAIT_MS)) {
                            var gp = DebugFramePixels { serial : 0u64, frame : 0u64, width : 0u32, height : 0u32, pixels : vector<u8>() }
                            if(take_grab(ctx, serial, &mut gp)) {
                                got_hash = hash_rgba(&gp.pixels, gp.width, gp.height, gp.width * 4u32)
                                have_hash = true
                            }
                        }
                    }
                    if(!have_hash) {
                        skipped = skipped + 1u32
                        cases.append_view(&string_view(",\"status\":\"skipped\",\"reason\":\"no deterministic frame after replay\"}"))
                    } else {
                        var expected = rhash
                        cases.append_view(&string_view(",\"expected\":"))
                        var eh = string(); append_hash_hex(&mut eh, expected); json_escape(&mut cases, eh.to_view())
                        cases.append_view(&string_view(",\"actual\":"))
                        var ah = string(); append_hash_hex(&mut ah, got_hash); json_escape(&mut cases, ah.to_view())
                        cases.append_view(&string_view(",\"frame\":")); cases.append_uinteger(got_frame as ubigint)
                        if(got_hash == expected) {
                            exact = exact + 1u32
                            cases.append_view(&string_view(",\"status\":\"exact\"}"))
                        } else {
                            mismatched = mismatched + 1u32
                            cases.append_view(&string_view(",\"status\":\"mismatch\"}"))
                        }
                    }
                }
            }
        }
        i = i + 1u
    }
    var total = exact + mismatched + skipped
    var review = mismatched > 0u32 || skipped > 0u32 || exact == 0u32
    var out = string()
    out.append_view(&string_view("{\"capture_id\":")); json_escape(&mut out, last_id.to_view())
    out.append_view(&string_view(",\"replayed\":")); out.append_uinteger(total as ubigint)
    out.append_view(&string_view(",\"exact\":")); out.append_uinteger(exact as ubigint)
    out.append_view(&string_view(",\"mismatched\":")); out.append_uinteger(mismatched as ubigint)
    out.append_view(&string_view(",\"skipped\":")); out.append_uinteger(skipped as ubigint)
    out.append_view(&string_view(",\"deterministic_subset\":")); out.append_uinteger(exact as ubigint)
    out.append_view(&string_view(",\"review\":")); json_bool(&mut out, review)
    out.append_view(&string_view(",\"frames\":")); out.append_uinteger(nums.size() as ubigint)
    out.append_view(&string_view(",\"hashes\":")); out.append_uinteger(hashes.size() as ubigint)
    out.append_view(&string_view(",\"cases\":[")); out.append_view(cases.to_view()); out.append_view(&string_view("]}"))
    *ok = true
    return out
}

// ---------------------------------------------------------------------------
// P5.2 request parsing helpers
// ---------------------------------------------------------------------------

func eq_ci(a : string_view, b : string_view) : bool {
    if(a.size() != b.size()) { return false }
    var i : size_t = 0u
    while(i < a.size()) {
        if(ascii_lower(unsafe(a.data()[i]) as u8) != ascii_lower(unsafe(b.data()[i]) as u8)) { return false }
        i = i + 1u
    }
    return true
}

func key_code_from_name(v : string_view) : i32 {
    if(v.size() == 1u) {
        var c = unsafe(v.data()[0]) as u8
        if(c >= 97u8 && c <= 122u8) { return KeyCode.A as i32 + (c - 97u8) as i32 }
        if(c >= 65u8 && c <= 90u8) { return KeyCode.A as i32 + (c - 65u8) as i32 }
        if(c >= 48u8 && c <= 57u8) { return KeyCode.Digit0 as i32 + (c - 48u8) as i32 }
        if(c == 32u8) { return KeyCode.Space as i32 }
        if(c == 45u8) { return KeyCode.Minus as i32 }
        if(c == 61u8) { return KeyCode.Equal as i32 }
        if(c == 91u8) { return KeyCode.LeftBracket as i32 }
        if(c == 93u8) { return KeyCode.RightBracket as i32 }
        if(c == 92u8) { return KeyCode.Backslash as i32 }
        if(c == 59u8) { return KeyCode.Semicolon as i32 }
        if(c == 39u8) { return KeyCode.Quote as i32 }
        if(c == 44u8) { return KeyCode.Comma as i32 }
        if(c == 46u8) { return KeyCode.Period as i32 }
        if(c == 47u8) { return KeyCode.Slash as i32 }
        if(c == 96u8) { return KeyCode.Backquote as i32 }
        return -1i32
    }
    if(eq_ci(v, string_view("tab"))) { return KeyCode.Tab as i32 }
    if(eq_ci(v, string_view("enter")) || eq_ci(v, string_view("return"))) { return KeyCode.Enter as i32 }
    if(eq_ci(v, string_view("escape")) || eq_ci(v, string_view("esc"))) { return KeyCode.Escape as i32 }
    if(eq_ci(v, string_view("space"))) { return KeyCode.Space as i32 }
    if(eq_ci(v, string_view("backspace"))) { return KeyCode.Backspace as i32 }
    if(eq_ci(v, string_view("delete")) || eq_ci(v, string_view("del"))) { return KeyCode.Delete as i32 }
    if(eq_ci(v, string_view("insert"))) { return KeyCode.Insert as i32 }
    if(eq_ci(v, string_view("left")) || eq_ci(v, string_view("arrowleft"))) { return KeyCode.Left as i32 }
    if(eq_ci(v, string_view("right")) || eq_ci(v, string_view("arrowright"))) { return KeyCode.Right as i32 }
    if(eq_ci(v, string_view("up")) || eq_ci(v, string_view("arrowup"))) { return KeyCode.Up as i32 }
    if(eq_ci(v, string_view("down")) || eq_ci(v, string_view("arrowdown"))) { return KeyCode.Down as i32 }
    if(eq_ci(v, string_view("home"))) { return KeyCode.Home as i32 }
    if(eq_ci(v, string_view("end"))) { return KeyCode.End as i32 }
    if(eq_ci(v, string_view("pageup"))) { return KeyCode.PageUp as i32 }
    if(eq_ci(v, string_view("pagedown"))) { return KeyCode.PageDown as i32 }
    if(v.size() >= 2u && (unsafe(v.data()[0]) as u8) == 70u8) {
        var n : i32 = 0
        var i : size_t = 1u
        var any = false
        while(i < v.size()) {
            var c = unsafe(v.data()[i]) as u8
            if(c < 48u8 || c > 57u8) { return -1i32 }
            n = n * 10 + (c - 48u8) as i32
            any = true
            i = i + 1u
        }
        if(any && n >= 1 && n <= 24) { return KeyCode.F1 as i32 + (n - 1) }
    }
    return -1i32
}

func append_key_text(v : string_view, shift : bool, out : &mut string) {
    if(v.size() != 1u) { return }
    var c = unsafe(v.data()[0]) as u8
    if(c >= 97u8 && c <= 122u8) {
        if(shift) { out.append((c - 32u8) as char) } else { out.append(c as char) }
        return
    }
    if(c >= 65u8 && c <= 90u8) { out.append(c as char); return }
    if(c >= 32u8 && c < 127u8) { out.append(c as char) }
}

// "Ctrl+Shift+T" -> code/modifiers/text. Named keys have no text; a single
// printable character also emits real text for the edit model.
func parse_key_spec(v : string_view, out_code : &mut i32, out_mods : &mut u32, out_text : &mut string) : bool {
    *out_code = -1i32
    *out_mods = 0u32
    var start : size_t = 0u
    var i : size_t = 0u
    while(i <= v.size()) {
        var at_end = i == v.size()
        var sep = false
        if(!at_end) { sep = (unsafe(v.data()[i]) as u8) == 43u8 }
        if(at_end || sep) {
            var seg = v.subview(start, i)
            var is_last = at_end
            if(!is_last) {
                // A later segment exists; this must be a modifier.
                var next = v.subview(i + 1u, v.size())
                is_last = next.size() == 0u
            }
            if(is_last) {
                var code = key_code_from_name(seg)
                if(code < 0) { return false }
                *out_code = code
                append_key_text(seg, (*out_mods & IK_SHIFT) != 0u32, out_text)
            } else {
                if(eq_ci(seg, string_view("ctrl")) || eq_ci(seg, string_view("control"))) { *out_mods = *out_mods | IK_CTRL }
                else if(eq_ci(seg, string_view("shift"))) { *out_mods = *out_mods | IK_SHIFT }
                else if(eq_ci(seg, string_view("alt")) || eq_ci(seg, string_view("option"))) { *out_mods = *out_mods | IK_ALT }
                else if(eq_ci(seg, string_view("meta")) || eq_ci(seg, string_view("super")) || eq_ci(seg, string_view("cmd")) || eq_ci(seg, string_view("command"))) { *out_mods = *out_mods | IK_META }
                else { return false }
            }
            start = i + 1u
        }
        i = i + 1u
    }
    return *out_code >= 0
}

func finite_nonneg(v : double) : bool {
    if(v != v) { return false }
    if(v < 0.0) { return false }
    if(v > 1000000000.0) { return false }
    return true
}

// Fill the command's target. Returns 0 = node/coords target, 3 = no target,
// 1 = invalid params, 2 = node not found. Explicit x/y override the resolved
// node center but the resolved test_id/index is retained for capture/replay.
func parse_target(snap : &DebugSnapshot, params : &vector<JsonField>, cmd : &mut DebugInputCmd) : u32 {
    var id_at = jd_find(params, string_view("node_id"))
    if(id_at < 0) { id_at = jd_find(params, string_view("id")) }
    var tid_at = jd_find(params, string_view("test_id"))
    var key_at = jd_find(params, string_view("key"))
    var targeted = false
    if(id_at >= 0) {
        var id_text = string()
        if(!jd_string(params, id_at, &mut id_text)) { return 1u32 }
        var nref = parse_node_id(id_text.to_view())
        if(!nref.valid) { return 1u32 }
        var idx = snapshot_find_index(snap, nref.index, nref.generation)
        if(idx < 0) { return 2u32 }
        var n = unsafe(&*snap.nodes.get_ptr(idx as size_t))
        cmd.node_index = n.index
        cmd.node_generation = n.generation
        cmd.test_id = n.test_id.copy()
        cmd.has_coords = true
        cmd.x = n.bounds.x + n.bounds.w * 0.5f
        cmd.y = n.bounds.y + n.bounds.h * 0.5f
        targeted = true
    } else if(tid_at >= 0) {
        var tid = string()
        if(!jd_string(params, tid_at, &mut tid)) { return 1u32 }
        if(tid.size() == 0u) { return 1u32 }
        var i : size_t = 0u
        while(i < snap.nodes.size()) {
            var n = unsafe(&*snap.nodes.get_ptr(i))
            if(n.test_id.equals(&tid)) {
                cmd.node_index = n.index
                cmd.node_generation = n.generation
                cmd.test_id = n.test_id.copy()
                cmd.has_coords = true
                cmd.x = n.bounds.x + n.bounds.w * 0.5f
                cmd.y = n.bounds.y + n.bounds.h * 0.5f
                targeted = true
                break
            }
            i = i + 1u
        }
        if(!targeted) { return 2u32 }
    } else if(key_at >= 0) {
        // key is either a decimal identity hash (unique for key(label) nodes)
        // or "<tag>:<id>" for keyed instances.
        var key_text = string()
        if(!jd_string(params, key_at, &mut key_text)) { return 1u32 }
        var kv = key_text.to_view()
        var colon = kv.find_or_npos(&string_view(":"))
        var i : size_t = 0u
        if(colon == std::NPOS) {
            var kh = kv.to_u64()
            if(kh is Result.Err) { return 1u32 }
            var Ok(want) = kh else return 1u32
            while(i < snap.nodes.size()) {
                var n = unsafe(&*snap.nodes.get_ptr(i))
                if(n.key_hash == want) {
                    cmd.node_index = n.index
                    cmd.node_generation = n.generation
                    cmd.test_id = n.test_id.copy()
                    cmd.has_coords = true
                    cmd.x = n.bounds.x + n.bounds.w * 0.5f
                    cmd.y = n.bounds.y + n.bounds.h * 0.5f
                    targeted = true
                    break
                }
                i = i + 1u
            }
        } else {
            var tag_parsed = kv.subview(0u, colon).to_double()
            var id_parsed = kv.subview(colon + 1u, kv.size()).to_double()
            if(tag_parsed is Result.Err || id_parsed is Result.Err) { return 1u32 }
            var Ok(tagv) = tag_parsed else return 1u32
            var Ok(idv) = id_parsed else return 1u32
            if(!finite_nonneg(tagv) || !finite_nonneg(idv)) { return 1u32 }
            while(i < snap.nodes.size()) {
                var n = unsafe(&*snap.nodes.get_ptr(i))
                if((n.key_tag as double) == tagv && (n.key_id as double) == idv) {
                    cmd.node_index = n.index
                    cmd.node_generation = n.generation
                    cmd.test_id = n.test_id.copy()
                    cmd.has_coords = true
                    cmd.x = n.bounds.x + n.bounds.w * 0.5f
                    cmd.y = n.bounds.y + n.bounds.h * 0.5f
                    targeted = true
                    break
                }
                i = i + 1u
            }
        }
        if(!targeted) { return 2u32 }
    }
    var x_at = jd_find(params, string_view("x"))
    var y_at = jd_find(params, string_view("y"))
    if(x_at >= 0 || y_at >= 0) {
        if(x_at < 0 || y_at < 0) { return 1u32 }
        var xx : double = 0.0
        var yy : double = 0.0
        if(!jd_number(params, x_at, &mut xx) || !jd_number(params, y_at, &mut yy)) { return 1u32 }
        if(!finite_nonneg(xx) || !finite_nonneg(yy)) { return 1u32 }
        cmd.has_coords = true
        cmd.x = xx as float
        cmd.y = yy as float
        targeted = true
    }
    if(!targeted) { return 3u32 }
    return 0u32
}

func finite_value(v : double) : bool {
    if(v != v) { return false }
    if(v > 1000000000.0 || v < -1000000000.0) { return false }
    return true
}

func empty_input_cmd(kind : u32) : DebugInputCmd {
    return DebugInputCmd {
        seq : 0u64, kind : kind, action : 0u32,
        node_index : 0u32, node_generation : 0u32, test_id : string(),
        has_coords : false, x : 0.0f, y : 0.0f,
        has_end : false, ex : 0.0f, ey : 0.0f,
        button : 1u8, click_count : 1u8,
        scroll_dx : 0.0f, scroll_dy : 0.0f,
        key_code : -1i32, key_mods : 0u32, text : string(), caret : 0u32,
        window : zeroed<WindowId>(), window_set : false
    }
}

func parse_button(fields : &vector<JsonField>, cmd : &mut DebugInputCmd) : bool {
    var at = jd_find(fields, string_view("button"))
    if(at < 0) { return true }
    var v : u64 = 0u64
    if(!jd_u64(fields, at, &mut v)) { return false }
    if(v < 1u64 || v > 3u64) { return false }
    cmd.button = v as u8
    return true
}

func parse_scroll_delta(fields : &vector<JsonField>, cmd : &mut DebugInputCmd) : bool {
    var dx_at = jd_find(fields, string_view("dx"))
    var dy_at = jd_find(fields, string_view("dy"))
    var dx : double = 0.0
    var dy : double = 0.0
    if(dx_at >= 0 && !jd_number(fields, dx_at, &mut dx)) { return false }
    if(dy_at >= 0 && !jd_number(fields, dy_at, &mut dy)) { return false }
    if(!finite_value(dx) || !finite_value(dy)) { return false }
    cmd.scroll_dx = dx as float
    cmd.scroll_dy = dy as float
    return true
}

func parse_end_point(fields : &vector<JsonField>, cmd : &mut DebugInputCmd) : bool {
    var ax = jd_find(fields, string_view("to_x"))
    if(ax < 0) { ax = jd_find(fields, string_view("x2")) }
    var ay = jd_find(fields, string_view("to_y"))
    if(ay < 0) { ay = jd_find(fields, string_view("y2")) }
    if(ax < 0 || ay < 0) { return false }
    var dx : double = 0.0
    var dy : double = 0.0
    if(!jd_number(fields, ax, &mut dx) || !jd_number(fields, ay, &mut dy)) { return false }
    if(!finite_nonneg(dx) || !finite_nonneg(dy)) { return false }
    cmd.has_end = true
    cmd.ex = dx as float
    cmd.ey = dy as float
    return true
}

func parse_modifier_list(v : string_view, mods : &mut u32) : bool {
    var start : size_t = 0u
    var i : size_t = 0u
    while(i <= v.size()) {
        if(i == v.size() || (unsafe(v.data()[i]) as u8) == 43u8) {
            var seg = v.subview(start, i)
            if(seg.size() > 0u) {
                if(eq_ci(seg, string_view("ctrl")) || eq_ci(seg, string_view("control"))) { *mods = *mods | IK_CTRL }
                else if(eq_ci(seg, string_view("shift"))) { *mods = *mods | IK_SHIFT }
                else if(eq_ci(seg, string_view("alt")) || eq_ci(seg, string_view("option"))) { *mods = *mods | IK_ALT }
                else if(eq_ci(seg, string_view("meta")) || eq_ci(seg, string_view("super")) || eq_ci(seg, string_view("cmd")) || eq_ci(seg, string_view("command"))) { *mods = *mods | IK_META }
                else { return false }
            }
            start = i + 1u
        }
        i = i + 1u
    }
    return true
}

func parse_modifier_flags(fields : &vector<JsonField>, mods : &mut u32) : bool {
    var names = vector<string_view>()
    names.push(string_view("shift"))
    names.push(string_view("ctrl"))
    names.push(string_view("alt"))
    names.push(string_view("meta"))
    var i : size_t = 0u
    while(i < names.size()) {
        var at = jd_find(fields, unsafe(names.get_ptr(i)[0]))
        if(at >= 0) {
            var b = false
            if(!jd_bool(fields, at, &mut b)) { return false }
            if(b) {
                if(i == 0u) { *mods = *mods | IK_SHIFT }
                else if(i == 1u) { *mods = *mods | IK_CTRL }
                else if(i == 2u) { *mods = *mods | IK_ALT }
                else { *mods = *mods | IK_META }
            }
        }
        i = i + 1u
    }
    var list_at = jd_find(fields, string_view("modifiers"))
    if(list_at >= 0) {
        var text = string()
        if(!jd_string(fields, list_at, &mut text)) { return false }
        if(!parse_modifier_list(text.to_view(), mods)) { return false }
    }
    return true
}

// 0 = ready, 1 = invalid params, 2 = target not found, 4 = unsupported.
func build_input_cmd(snap : &DebugSnapshot, params : &vector<JsonField>, kind : u32,
                     cmd : &mut DebugInputCmd) : u32 {
    var target = zeroed<WindowId>()
    var has_target = false
    var wsel = parse_window_param(snap, params, &mut target, &mut has_target)
    if(wsel == 1u32) { return 1u32 }
    if(wsel == 2u32) { return 5u32 }
    cmd.window = target
    cmd.window_set = has_target
    var pointer_kind = kind == IC_CLICK || kind == IC_DOUBLE_CLICK || kind == IC_MOVE ||
        kind == IC_PRESS || kind == IC_RELEASE || kind == IC_DRAG || kind == IC_SCROLL
    if(pointer_kind) {
        var ts = parse_target(snap, params, cmd)
        if(ts == 2u32) { return 2u32 }
        if(ts == 1u32) { return 1u32 }
        if(ts == 3u32) { return 1u32 }
        if(!parse_button(params, cmd)) { return 1u32 }
        if(kind == IC_DOUBLE_CLICK) { cmd.click_count = 2u8 }
        if(kind == IC_SCROLL) {
            if(!parse_scroll_delta(params, cmd)) { return 1u32 }
        }
        if(kind == IC_DRAG) {
            if(!parse_end_point(params, cmd)) { return 1u32 }
        }
        return 0u32
    }
    if(kind == IC_KEY) {
        var ts = parse_target(snap, params, cmd)
        if(ts == 2u32) { return 2u32 }
        if(ts == 1u32) { return 1u32 }
        var code_at = jd_find(params, string_view("code"))
        if(code_at < 0) { code_at = jd_find(params, string_view("key_code")) }
        if(code_at < 0) { code_at = jd_find(params, string_view("keycode")) }
        if(code_at < 0) { code_at = jd_find(params, string_view("key")) }
        if(code_at < 0) { return 1u32 }
        var code_text = string()
        if(!jd_string(params, code_at, &mut code_text)) { return 1u32 }
        if(code_text.size() == 0u) { return 1u32 }
        var code : i32 = -1i32
        var mods : u32 = 0u32
        var text = string()
        if(!parse_key_spec(code_text.to_view(), &mut code, &mut mods, &mut text)) { return 1u32 }
        if(!parse_modifier_flags(params, &mut mods)) { return 1u32 }
        cmd.key_code = code
        cmd.key_mods = mods
        var text_at = jd_find(params, string_view("text"))
        if(text_at >= 0) {
            text.clear()
            if(!jd_string(params, text_at, &mut text)) { return 1u32 }
        }
        if(text.size() > INPUT_TEXT_MAX) { return 1u32 }
        cmd.text = text
        cmd.action = IK_TAP
        var action_at = jd_find(params, string_view("action"))
        if(action_at >= 0) {
            var action = string()
            if(!jd_string(params, action_at, &mut action)) { return 1u32 }
            if(eq_ci(action.to_view(), string_view("down"))) { cmd.action = IK_DOWN }
            else if(eq_ci(action.to_view(), string_view("up"))) { cmd.action = IK_UP }
            else if(eq_ci(action.to_view(), string_view("tap")) || eq_ci(action.to_view(), string_view("press"))) { cmd.action = IK_TAP }
            else { return 1u32 }
        }
        return 0u32
    }
    if(kind == IC_TEXT) {
        var ts = parse_target(snap, params, cmd)
        if(ts == 2u32) { return 2u32 }
        if(ts == 1u32) { return 1u32 }
        var text_at = jd_find(params, string_view("text"))
        if(text_at < 0) { return 1u32 }
        var text = string()
        if(!jd_string(params, text_at, &mut text)) { return 1u32 }
        if(text.size() > INPUT_TEXT_MAX) { return 1u32 }
        cmd.text = text
        return 0u32
    }
    if(kind == IC_IME_PREEDIT || kind == IC_IME_COMMIT || kind == IC_IME_CANCEL ||
       kind == IC_IME_FOCUS || kind == IC_IME_BLUR) {
        var text_at = jd_find(params, string_view("text"))
        if(text_at >= 0) {
            var text = string()
            if(!jd_string(params, text_at, &mut text)) { return 1u32 }
            if(text.size() > INPUT_TEXT_MAX) { return 1u32 }
            cmd.text = text
        }
        var caret_at = jd_find(params, string_view("caret"))
        if(caret_at >= 0) {
            var caret : u64 = 0u64
            if(!jd_u64(params, caret_at, &mut caret)) { return 1u32 }
            if(caret > INPUT_TEXT_MAX as u64) { return 1u32 }
            cmd.caret = caret as u32
        }
        if(kind == IC_IME_PREEDIT && cmd.text.size() == 0u) { return 1u32 }
        if(kind == IC_IME_COMMIT && cmd.text.size() == 0u) { return 1u32 }
        return 0u32
    }
    return 4u32
}

func input_status_name(status : u32) : string_view {
    if(status == IR_APPLIED) { return string_view("applied") }
    if(status == IR_NOT_FOUND) { return string_view("not_found") }
    if(status == IR_INVALID) { return string_view("invalid") }
    if(status == IR_UNSUPPORTED) { return string_view("unsupported") }
    return string_view("pending")
}

func make_input_result_json(seq : u64, completed : bool, status : u32,
                            frame : u64, waited_ms : i64) : string {
    var out = string()
    out.append_view(&string_view("{\"accepted\":true,\"queued\":true,\"completed\":"))
    json_bool(&mut out, completed)
    out.append_view(&string_view(",\"seq\":"))
    out.append_uinteger(seq as ubigint)
    out.append_view(&string_view(",\"frame\":"))
    out.append_uinteger(frame as ubigint)
    out.append_view(&string_view(",\"status\":"))
    json_escape(&mut out, input_status_name(status))
    out.append_view(&string_view(",\"waited_ms\":"))
    out.append_integer(waited_ms as bigint)
    out.append('}')
    return out
}

func make_clock_state_json(kind_label : string_view, time_ms : double, paused : bool,
                           rate : double, applied : bool, completed : bool,
                           frame : u64, seq : u64) : string {
    var out = string()
    out.append_view(&string_view("{\"source\":\"host-virtual-clock\",\"kind\":"))
    json_escape(&mut out, kind_label)
    out.append_view(&string_view(",\"time_ms\":"))
    out.append_float(time_ms as float, 3)
    out.append_view(&string_view(",\"paused\":"))
    json_bool(&mut out, paused)
    out.append_view(&string_view(",\"rate\":"))
    out.append_float(rate as float, 3)
    out.append_view(&string_view(",\"applied\":"))
    json_bool(&mut out, applied)
    out.append_view(&string_view(",\"completed\":"))
    json_bool(&mut out, completed)
    out.append_view(&string_view(",\"frame\":"))
    out.append_uinteger(frame as ubigint)
    out.append_view(&string_view(",\"seq\":"))
    out.append_uinteger(seq as ubigint)
    out.append('}')
    return out
}

func read_host_state(ctx : &ServerContext, out_time : &mut double, out_paused : &mut bool,
                     out_rate : &mut double, out_frame : &mut u64, out_anim : &mut bool,
                     out_entries : &mut u32, out_dirty : &mut bool) {
    var g = ctx.shared.get().lock()
    var s = g.get_ref()
    *out_time = s.host_clock_ms
    *out_paused = s.host_clock_paused
    *out_rate = s.host_clock_rate
    *out_frame = s.host_frame
    *out_anim = s.host_anim_active
    *out_entries = s.host_anim_entries
    *out_dirty = s.host_dirty
}

func make_animation_state_json(time_ms : double, paused : bool, rate : double,
                               active : bool, entries : u32, frame : u64) : string {
    var out = string()
    out.append_view(&string_view("{\"source\":\"host-virtual-clock\",\"time_ms\":"))
    out.append_float(time_ms as float, 3)
    out.append_view(&string_view(",\"paused\":"))
    json_bool(&mut out, paused)
    out.append_view(&string_view(",\"rate\":"))
    out.append_float(rate as float, 3)
    out.append_view(&string_view(",\"active\":"))
    json_bool(&mut out, active)
    out.append_view(&string_view(",\"entries\":"))
    out.append_uinteger(entries as ubigint)
    out.append_view(&string_view(",\"frame\":"))
    out.append_uinteger(frame as ubigint)
    out.append('}')
    return out
}

// Parse a positive millisecond count from `name`, with a default.
func parse_ms_param(params : &vector<JsonField>, name : string_view, def : double,
                    max : double, out : &mut double) : bool {
    *out = def
    var at = jd_find(params, name)
    if(at < 0) { return true }
    if(!jd_number(params, at, out)) { return false }
    if(!finite_nonneg(*out) || *out > max) { return false }
    return true
}

func pointer_kind_for(type_name : string_view) : u32 {
    if(eq_ci(type_name, string_view("down")) || eq_ci(type_name, string_view("press"))) { return IC_PRESS }
    if(eq_ci(type_name, string_view("up")) || eq_ci(type_name, string_view("release"))) { return IC_RELEASE }
    if(eq_ci(type_name, string_view("move")) || eq_ci(type_name, string_view("hover"))) { return IC_MOVE }
    if(eq_ci(type_name, string_view("click"))) { return IC_CLICK }
    if(eq_ci(type_name, string_view("double_click")) || eq_ci(type_name, string_view("doubleclick"))) { return IC_DOUBLE_CLICK }
    if(eq_ci(type_name, string_view("drag"))) { return IC_DRAG }
    if(eq_ci(type_name, string_view("scroll")) || eq_ci(type_name, string_view("wheel"))) { return IC_SCROLL }
    return 0u32
}

func clock_kind_for(method : string_view) : u32 {
    if(method.equals(&string_view("clock.pause"))) { return CLK_PAUSE }
    if(method.equals(&string_view("clock.resume"))) { return CLK_RESUME }
    if(method.equals(&string_view("clock.step"))) { return CLK_STEP }
    if(method.equals(&string_view("clock.set"))) { return CLK_SET }
    if(method.equals(&string_view("animation.pause"))) { return CLK_PAUSE }
    if(method.equals(&string_view("animation.resume"))) { return CLK_RESUME }
    if(method.equals(&string_view("animation.step"))) { return CLK_STEP }
    if(method.equals(&string_view("animation.seek"))) { return CLK_SET }
    return 0u32
}

func with_target_window(raw : string, snap : &DebugSnapshot, target : WindowId,
                        has_target : bool) : string {
    if(!has_target || raw.size() == 0u) { return raw }
    var out = string()
    out.append_view(raw.to_view().subview(0u, raw.size() - 1u))
    out.append_view(&string_view(",\"target_window\":"))
    var idx = snapshot_window_by_id(snap, target)
    if(idx >= 0) {
        var w = unsafe(&*snap.windows.get_ptr(idx as size_t))
        append_window_json(&mut out, w, zeroed<WindowId>())
    } else { out.append_view(&string_view("null")) }
    out.append('}')
    return out
}

func wait_window_present(ctx : &ServerContext, id : WindowId, present : bool,
                         timeout_ms : u64) : bool {
    var start = now_ms()
    while(now_ms() - start <= timeout_ms as i64) {
        var boxp = acquire_snapshot(ctx)
        if(boxp != null) {
            var has = snapshot_has_window(unsafe(&boxp.data), id)
            release_snapshot(ctx, boxp)
            if(has == present) { return true }
        }
        if(!server_running(ctx)) { return false }
        std::concurrent.sleep_ms(2u)
    }
    return false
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
    if(method.to_view().equals(&string_view("window.list"))) {
        var result = make_window_list(snap)
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }
    if(method.to_view().equals(&string_view("window.open"))) {
        release_snapshot(ctx, snap_box)
        write_error(fd, id_raw.to_view(), ERR_UNSUPPORTED, string_view("unsupported"),
                    string_view("Unsupported"),
                    string_view("window.open needs app-provided WindowSpec/content; this native host cannot create a window the app does not own"))
        return false
    }
    if(method.to_view().equals(&string_view("window.focus")) ||
       method.to_view().equals(&string_view("window.close"))) {
        var is_close = method.to_view().equals(&string_view("window.close"))
        var target = zeroed<WindowId>()
        var has_target = false
        var wsel = parse_window_param(snap, &params, &mut target, &mut has_target)
        if(wsel != 0u32) {
            release_snapshot(ctx, snap_box)
            if(wsel == 2u32) {
                write_error(fd, id_raw.to_view(), ERR_NOT_FOUND, string_view("window not found"),
                            string_view("NotFound"), string_view("window id is not in the live registry"))
            } else {
                write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                            string_view("InvalidArgument"), string_view("window must be w<index>:<generation> or a live index"))
            }
            return false
        }
        if(!has_target) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                        string_view("InvalidArgument"), string_view("window.focus/window.close needs a window id"))
            return false
        }
        var wi = snapshot_window_by_id(snap, target)
        var w = unsafe(&*snap.windows.get_ptr(wi as size_t))
        if(is_close && w.primary) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_UNSUPPORTED, string_view("unsupported"),
                        string_view("Unsupported"),
                        string_view("closing the primary window quits the app; use shutdown or the native close control"))
            return false
        }
        var cmd_kind = WIN_CMD_FOCUS
        if(is_close) { cmd_kind = WIN_CMD_CLOSE }
        release_snapshot(ctx, snap_box)
        var seq = server_request_window(ctx, cmd_kind, target)
        var frame : u64 = 0u64
        var pending : u32 = 0u32
        var done = shared_wait(ctx, 8u32, seq, WIN_WAIT_MS, &mut frame, &mut pending)
        if(!done) {
            write_error(fd, id_raw.to_view(), ERR_NOT_READY, string_view("window command timeout"),
                        string_view("Timeout"), string_view("host did not apply the window command"))
            return false
        }
        var status : u32 = WIN_ST_INVALID
        var wcode = string()
        var wmsg = string()
        {
            var g = ctx.shared.get().lock()
            status = g.get_ref().window_status
            wcode.append_view(g.get_ref().window_code.to_view())
            wmsg.append_view(g.get_ref().window_message.to_view())
        }
        if(status != WIN_ST_OK) {
            var ecode = ERR_INTERNAL
            if(status == WIN_ST_NOT_FOUND) { ecode = ERR_NOT_FOUND }
            else if(status == WIN_ST_UNSUPPORTED) { ecode = ERR_UNSUPPORTED }
            else if(status == WIN_ST_INVALID) { ecode = ERR_INVALID_PARAMS }
            if(wcode.size() == 0u) { wcode.append_view(string_view("InvalidArgument")) }
            if(wmsg.size() == 0u) { wmsg.append_view(string_view("window command failed")) }
            write_error(fd, id_raw.to_view(), ecode, wmsg.to_view(), wcode.to_view(), wmsg.to_view())
            return false
        }
        // Wait for the published registry to reflect the real native action so
        // the next RPC cannot observe the pre-command snapshot.
        if(is_close && !wait_window_present(ctx, target, false, WIN_WAIT_MS)) {
            write_error(fd, id_raw.to_view(), ERR_NOT_READY, string_view("window close not published"),
                        string_view("Timeout"), string_view("host closed the window but no snapshot reflected it"))
            return false
        }
        if(!is_close) {
            var okfocus = false
            var start = now_ms()
            while(now_ms() - start <= WIN_WAIT_MS as i64) {
                var boxp = acquire_snapshot(ctx)
                if(boxp != null) {
                    var s = unsafe(&boxp.data)
                    var idx = snapshot_window_by_id(s, target)
                    if(idx >= 0) {
                        var fw = unsafe(&*s.windows.get_ptr(idx as size_t))
                        if(fw.focused) { okfocus = true }
                    }
                    release_snapshot(ctx, boxp)
                    if(okfocus) { break }
                }
                if(!server_running(ctx)) { break }
                std::concurrent.sleep_ms(2u)
            }
            if(!okfocus) {
                write_error(fd, id_raw.to_view(), ERR_NOT_READY, string_view("window focus not published"),
                            string_view("Timeout"), string_view("host accepted focus but no snapshot shows it focused"))
                return false
            }
        }
        var result = string()
        result.append_view(&string_view("{\"applied\":true,\"window\":"))
        json_window_id(&mut result, target.index(), target.generation())
        result.append_view(&string_view(",\"focused\":"))
        json_bool(&mut result, !is_close)
        result.append_view(&string_view(",\"closed\":"))
        json_bool(&mut result, is_close)
        result.append('}')
        write_result(fd, id_raw.to_view(), result.to_view())
        return false
    }
    if(method.to_view().equals(&string_view("state.snapshot"))) {
        var wtarget = zeroed<WindowId>()
        var has_wtarget = false
        var wsel = parse_window_param(snap, &params, &mut wtarget, &mut has_wtarget)
        if(wsel != 0u32) {
            release_snapshot(ctx, snap_box)
            if(wsel == 2u32) {
                write_error(fd, id_raw.to_view(), ERR_NOT_FOUND, string_view("window not found"),
                            string_view("NotFound"), string_view("window id is not in the live registry"))
            } else {
                write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                            string_view("InvalidArgument"), string_view("window must be w<index>:<generation> or a live index"))
            }
            return false
        }
        release_snapshot(ctx, snap_box)
        var seq = server_request_state_snapshot(ctx)
        var frame : u64 = 0u64
        var pending : u32 = 0u32
        var done = shared_wait(ctx, 5u32, seq, STATE_WAIT_MS, &mut frame, &mut pending)
        if(!done) {
            write_error(fd, id_raw.to_view(), ERR_NOT_READY, string_view("state snapshot timeout"),
                        string_view("Timeout"), string_view("host did not produce a state snapshot"))
            return false
        }
        var result = string()
        {
            var g = ctx.shared.get().lock()
            result.append_string(&g.get_ref().state_snapshot_json)
        }
        if(result.size() == 0u || result.size() > STATE_MAX_BYTES) {
            write_error(fd, id_raw.to_view(), ERR_INTERNAL, string_view("state snapshot invalid"),
                        string_view("Internal"), string_view("host produced an empty or oversized snapshot"))
            return false
        }
        write_result(fd, id_raw.to_view(), result.to_view())
        return false
    }
    if(method.to_view().equals(&string_view("state.restore"))) {
        var ver_at = jd_find(&params, string_view("version"))
        var version : u64 = 0u64
        if(ver_at < 0 || !jd_u64(&params, ver_at, &mut version) || version != UI_STATE_VERSION as u64) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                        string_view("InvalidArgument"), string_view("state.restore needs version 1"))
            return false
        }
        var state_at = jd_find(&params, string_view("state"))
        if(state_at < 0) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                        string_view("InvalidArgument"), string_view("state.restore needs a state object"))
            return false
        }
        var state_raw = string()
        var _ = jd_raw(&params, state_at, &mut state_raw)
        if(state_raw.size() == 0u || state_raw.size() > STATE_MAX_BYTES) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                        string_view("InvalidArgument"), string_view("state object is empty or too large"))
            return false
        }
        var st = UiState {
            version : UI_STATE_VERSION, frame : 0u64, focus : Option.None<Key>(),
            focus_test_id : string(), theme : ThemeMode.Light, density : Density.Comfortable,
            text_scale : 1.0f, reduced_motion : false, viewport : Size.zero(),
            windows : vector<UiStateWindow>(), scrolls : vector<UiStateScroll>(),
            texts : vector<UiStateText>(), selections : vector<UiStateSelection>(),
            app_json : string(), app_implemented : false
        }
        var perr = StateParseErr { code : string(), message : string() }
        if(!parse_state_object(state_raw.to_view(), &mut st, &mut perr)) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                        perr.code.to_view(), perr.message.to_view())
            return false
        }
        // P5.4c: optional target window. State is process-global (the registry
        // itself is part of the snapshot), so this only validates that the
        // caller's target is live; it does not filter the restore.
        var wtarget = zeroed<WindowId>()
        var has_wtarget = false
        var wsel = parse_window_param(snap, &params, &mut wtarget, &mut has_wtarget)
        if(wsel != 0u32) {
            release_snapshot(ctx, snap_box)
            if(wsel == 2u32) {
                write_error(fd, id_raw.to_view(), ERR_NOT_FOUND, string_view("window not found"),
                            string_view("NotFound"), string_view("window id is not in the live registry"))
            } else {
                write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                            string_view("InvalidArgument"), string_view("window must be w<index>:<generation> or a live index"))
            }
            return false
        }
        // Validate every key/window against the live published state before
        // queueing anything. A stale/forged key is a typed NotFound.
        switch(st.focus) {
            Some(k) => {
                if(!snapshot_has_key(snap, k)) {
                    release_snapshot(ctx, snap_box)
                    write_error(fd, id_raw.to_view(), ERR_NOT_FOUND, string_view("focus key not found"),
                                string_view("NotFound"), string_view("focus key is not in the live tree"))
                    return false
                }
            }
            None() => { }
        }
        var vi : size_t = 0u
        while(vi < st.scrolls.size()) {
            unsafe {
                var s = st.scrolls.get_ptr(vi)
                if(!snapshot_has_key(snap, s.key)) {
                    release_snapshot(ctx, snap_box)
                    write_error(fd, id_raw.to_view(), ERR_NOT_FOUND, string_view("scroll key not found"),
                                string_view("NotFound"), string_view("scroll key is not in the live tree"))
                    return false
                }
            }
            vi = vi + 1u
        }
        if(st.texts.size() > 1u) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                        string_view("InvalidArgument"), string_view("only one active edit buffer can be restored"))
            return false
        }
        vi = 0u
        while(vi < st.texts.size()) {
            unsafe {
                var t = st.texts.get_ptr(vi)
                if(t.secure) {
                    release_snapshot(ctx, snap_box)
                    write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                                string_view("InvalidArgument"), string_view("secure text buffers are never snapshotted or restored"))
                    return false
                }
                if(!snapshot_has_text_key(snap, t.key)) {
                    release_snapshot(ctx, snap_box)
                    write_error(fd, id_raw.to_view(), ERR_NOT_FOUND, string_view("text key not found"),
                                string_view("NotFound"), string_view("text key is not in the live tree"))
                    return false
                }
                if(!ui_state_text_valid(t.text.to_view())) {
                    release_snapshot(ctx, snap_box)
                    write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                                string_view("InvalidArgument"), string_view("text buffer is not valid UTF-8"))
                    return false
                }
            }
            vi = vi + 1u
        }
        vi = 0u
        while(vi < st.windows.size()) {
            unsafe {
                var w = st.windows.get_ptr(vi)
                if(!snapshot_has_window(snap, w.id)) {
                    release_snapshot(ctx, snap_box)
                    write_error(fd, id_raw.to_view(), ERR_NOT_FOUND, string_view("window not found"),
                                string_view("NotFound"), string_view("window id is not in the live registry"))
                    return false
                }
            }
            vi = vi + 1u
        }
        if(st.app_implemented && !snap.app_implemented) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_UNSUPPORTED, string_view("app state hook unavailable"),
                        string_view("Unsupported"), string_view("this app does not implement the state hook"))
            return false
        }
        release_snapshot(ctx, snap_box)
        var seq = server_request_state_restore(ctx, state_raw.to_view())
        var frame : u64 = 0u64
        var pending : u32 = 0u32
        var done = shared_wait(ctx, 6u32, seq, STATE_WAIT_MS, &mut frame, &mut pending)
        if(!done) {
            write_error(fd, id_raw.to_view(), ERR_NOT_READY, string_view("state restore timeout"),
                        string_view("Timeout"), string_view("host did not apply the state snapshot"))
            return false
        }
        var status : u32 = STATE_ST_INTERNAL
        var code = string()
        var message = string()
        {
            var g = ctx.shared.get().lock()
            status = g.get_ref().state_restore_status
            code.append_view(g.get_ref().state_restore_code.to_view())
            message.append_view(g.get_ref().state_restore_message.to_view())
        }
        if(status == STATE_ST_OK) {
            write_result(fd, id_raw.to_view(), string_view("{}"))
            return false
        }
        if(code.size() == 0u) { code.append_view(string_view("Internal")) }
        if(message.size() == 0u) { message.append_view(string_view("state restore failed")) }
        var err_code = ERR_INTERNAL
        if(status == STATE_ST_NOT_FOUND) { err_code = ERR_NOT_FOUND }
        else if(status == STATE_ST_INVALID) { err_code = ERR_INVALID_PARAMS }
        else if(status == STATE_ST_UNSUPPORTED) { err_code = ERR_UNSUPPORTED }
        write_error(fd, id_raw.to_view(), err_code, message.to_view(), code.to_view(), message.to_view())
        return false
    }
    if(method.to_view().equals(&string_view("tree.snapshot"))) {
        var target = zeroed<WindowId>()
        var has_target = false
        var wsel = parse_window_param(snap, &params, &mut target, &mut has_target)
        if(wsel != 0u32) {
            release_snapshot(ctx, snap_box)
            if(wsel == 2u32) {
                write_error(fd, id_raw.to_view(), ERR_NOT_FOUND, string_view("window not found"),
                            string_view("NotFound"), string_view("window id is not in the live registry"))
            } else {
                write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                            string_view("InvalidArgument"), string_view("window must be w<index>:<generation> or a live index"))
            }
            return false
        }
        var result = with_target_window(snapshot_json(snap), snap, target, has_target)
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }
    if(method.to_view().equals(&string_view("tree.find"))) {
        var target = zeroed<WindowId>()
        var has_target = false
        var wsel = parse_window_param(snap, &params, &mut target, &mut has_target)
        if(wsel != 0u32) {
            release_snapshot(ctx, snap_box)
            if(wsel == 2u32) {
                write_error(fd, id_raw.to_view(), ERR_NOT_FOUND, string_view("window not found"),
                            string_view("NotFound"), string_view("window id is not in the live registry"))
            } else {
                write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                            string_view("InvalidArgument"), string_view("window must be w<index>:<generation> or a live index"))
            }
            return false
        }
        var ok = true
        var result = make_find(snap, &params, &mut ok)
        if(!ok) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                        string_view("InvalidArgument"), string_view("tree.find needs role, name, label or test_id"))
            return false
        }
        var annotated = with_target_window(result, snap, target, has_target)
        write_result(fd, id_raw.to_view(), annotated.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }
    if(method.to_view().equals(&string_view("node.inspect"))) {
        var target = zeroed<WindowId>()
        var has_target = false
        var wsel = parse_window_param(snap, &params, &mut target, &mut has_target)
        if(wsel != 0u32) {
            release_snapshot(ctx, snap_box)
            if(wsel == 2u32) {
                write_error(fd, id_raw.to_view(), ERR_NOT_FOUND, string_view("window not found"),
                            string_view("NotFound"), string_view("window id is not in the live registry"))
            } else {
                write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                            string_view("InvalidArgument"), string_view("window must be w<index>:<generation> or a live index"))
            }
            return false
        }
        var ok = true
        var result = make_inspect(snap, &params, &mut ok)
        if(!ok) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_NOT_FOUND, string_view("node not found"),
                        string_view("NotFound"), string_view("node.inspect needs a live node_id"))
            return false
        }
        var annotated = with_target_window(result, snap, target, has_target)
        write_result(fd, id_raw.to_view(), annotated.to_view())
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
        var target = zeroed<WindowId>()
        var has_target = false
        var wsel = parse_window_param(snap, &params, &mut target, &mut has_target)
        if(wsel != 0u32) {
            release_snapshot(ctx, snap_box)
            if(wsel == 2u32) {
                write_error(fd, id_raw.to_view(), ERR_NOT_FOUND, string_view("window not found"),
                            string_view("NotFound"), string_view("window id is not in the live registry"))
            } else {
                write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                            string_view("InvalidArgument"), string_view("window must be w<index>:<generation> or a live index"))
            }
            return false
        }
        var ok = true
        var result = make_audit_run(snap, &params, &mut ok, target, has_target)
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
    if(method.to_view().equals(&string_view("inspector.set"))) {
        var ok = true
        var reason = string_view("")
        var result = make_inspector_set(ctx, snap, &params, &mut ok, &mut reason)
        if(!ok) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                        string_view("InvalidArgument"), reason)
            return false
        }
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }
    if(method.to_view().equals(&string_view("inspector.get"))) {
        var result = make_inspector_get(ctx, snap)
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }
    if(method.to_view().equals(&string_view("screenshot"))) {
        var ok = true
        var reason = string_view("")
        var ecode = ERR_INVALID_PARAMS
        var eui = string_view("InvalidArgument")
        var result = make_screenshot(ctx, snap, &params, &mut ok, &mut reason, &mut ecode, &mut eui)
        if(!ok) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ecode, string_view("screenshot failed"), eui, reason)
            return false
        }
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }
    if(method.to_view().equals(&string_view("overlay.set"))) {
        var ok = true
        var reason = string_view("")
        var result = make_overlay_set(ctx, &params, &mut ok, &mut reason)
        if(!ok) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                        string_view("InvalidArgument"), reason)
            return false
        }
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }
    if(method.to_view().equals(&string_view("overlay.get"))) {
        var result = make_overlay_get(ctx)
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }
    if(method.to_view().equals(&string_view("capture.start"))) {
        var target = zeroed<WindowId>()
        var has_target = false
        var wsel = parse_window_param(snap, &params, &mut target, &mut has_target)
        if(wsel != 0u32) {
            release_snapshot(ctx, snap_box)
            if(wsel == 2u32) {
                write_error(fd, id_raw.to_view(), ERR_NOT_FOUND, string_view("window not found"),
                            string_view("NotFound"), string_view("window id is not in the live registry"))
            } else {
                write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                            string_view("InvalidArgument"), string_view("window must be w<index>:<generation> or a live index"))
            }
            return false
        }
        var ok = true
        var reason = string_view("")
        var ecode = ERR_INVALID_PARAMS
        var eui = string_view("InvalidArgument")
        var result = make_capture_start(ctx, &params, &mut ok, &mut reason, &mut ecode, &mut eui, target, has_target)
        if(!ok) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ecode, string_view("capture.start failed"), eui, reason)
            return false
        }
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }
    if(method.to_view().equals(&string_view("capture.stop"))) {
        var ok = true
        var reason = string_view("")
        var ecode = ERR_INVALID_PARAMS
        var eui = string_view("InvalidArgument")
        var result = make_capture_stop(ctx, &params, &mut ok, &mut reason, &mut ecode, &mut eui)
        if(!ok) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ecode, string_view("capture.stop failed"), eui, reason)
            return false
        }
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }
    if(method.to_view().equals(&string_view("capture.replay"))) {
        var ok = true
        var reason = string_view("")
        var ecode = ERR_INVALID_PARAMS
        var eui = string_view("InvalidArgument")
        var result = make_capture_replay(ctx, &params, &mut ok, &mut reason, &mut ecode, &mut eui)
        if(!ok) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ecode, string_view("capture.replay failed"), eui, reason)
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
    if(method.to_view().equals(&string_view("wait.idle"))) {
        var timeout : u64 = WAIT_IDLE_DEFAULT_MS
        var t_at = jd_find(&params, string_view("timeout_ms"))
        if(t_at >= 0) {
            if(!jd_u64(&params, t_at, &mut timeout) || timeout == 0u64 || timeout > WAIT_IDLE_MAX_MS) {
                release_snapshot(ctx, snap_box)
                write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                            string_view("InvalidArgument"), string_view("timeout_ms must be 1..10000"))
                return false
            }
        }
        var started = now_ms()
        var frame : u64 = 0u64
        var pending : u32 = 0u32
        var stable = shared_wait(ctx, 2u32, 0u64, timeout, &mut frame, &mut pending)
        var anim = false
        var dirty = false
        var ics : u64 = 0u64
        {
            var g = ctx.shared.get().lock()
            anim = g.get_ref().host_anim_active
            dirty = g.get_ref().host_dirty
            ics = g.get_ref().input_completed_seq
        }
        var result = string()
        result.append_view(&string_view("{\"frame\":"))
        result.append_uinteger(frame as ubigint)
        result.append_view(&string_view(",\"stable\":"))
        json_bool(&mut result, stable)
        result.append_view(&string_view(",\"pending\":"))
        result.append_uinteger(pending as ubigint)
        result.append_view(&string_view(",\"waited_ms\":"))
        result.append_integer((now_ms() - started) as bigint)
        result.append_view(&string_view(",\"anim_active\":"))
        json_bool(&mut result, anim)
        result.append_view(&string_view(",\"dirty\":"))
        json_bool(&mut result, dirty)
        result.append_view(&string_view(",\"input_completed_seq\":"))
        result.append_uinteger(ics as ubigint)
        result.append('}')
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }
    if(method.to_view().equals(&string_view("frame.step"))) {
        var seq = server_request_frame_step(ctx)
        if(seq == 0u64) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_BUSY, string_view("busy"),
                        string_view("Busy"), string_view("frame step could not be queued"))
            return false
        }
        var started = now_ms()
        var frame : u64 = 0u64
        var pending : u32 = 0u32
        var completed = shared_wait(ctx, 1u32, seq, FRAME_WAIT_MS, &mut frame, &mut pending)
        var result = string()
        result.append_view(&string_view("{\"accepted\":true,\"queued\":true,\"completed\":"))
        json_bool(&mut result, completed)
        result.append_view(&string_view(",\"seq\":"))
        result.append_uinteger(seq as ubigint)
        result.append_view(&string_view(",\"frame\":"))
        result.append_uinteger(frame as ubigint)
        result.append_view(&string_view(",\"waited_ms\":"))
        result.append_integer((now_ms() - started) as bigint)
        result.append('}')
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }
    if(method.to_view().equals(&string_view("input.status"))) {
        var seq : u64 = 0u64
        var s_at = jd_find(&params, string_view("seq"))
        if(s_at < 0 || !jd_u64(&params, s_at, &mut seq) || seq == 0u64) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                        string_view("InvalidArgument"), string_view("input.status needs a nonzero seq"))
            return false
        }
        var status : u32 = 0u32
        var completed = false
        var frame : u64 = 0u64
        {
            var g = ctx.shared.get().lock()
            frame = g.get_ref().host_frame
            completed = seq <= g.get_ref().input_completed_seq
            var i : size_t = 0u
            while(i < g.get_ref().input_results.size()) {
                var r = unsafe(g.get_ref().input_results.get_ptr(i)[0])
                if(r.seq == seq) { status = r.status; break }
                i = i + 1u
            }
        }
        var result = string()
        result.append_view(&string_view("{\"seq\":"))
        result.append_uinteger(seq as ubigint)
        result.append_view(&string_view(",\"completed\":"))
        json_bool(&mut result, completed)
        result.append_view(&string_view(",\"status\":"))
        json_escape(&mut result, input_status_name(status))
        result.append_view(&string_view(",\"frame\":"))
        result.append_uinteger(frame as ubigint)
        result.append('}')
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }

    var input_kind : u32 = 0u32
    if(method.to_view().equals(&string_view("input.pointer"))) {
        var ptype = string()
        if(!jd_string(&params, jd_find(&params, string_view("type")), &mut ptype)) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                        string_view("InvalidArgument"), string_view("input.pointer needs a string type"))
            return false
        }
        input_kind = pointer_kind_for(ptype.to_view())
        if(input_kind == 0u32) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                        string_view("InvalidArgument"), string_view("input.pointer type must be down|up|move|click|double_click|drag|scroll"))
            return false
        }
    }
    else if(method.to_view().equals(&string_view("input.click"))) { input_kind = IC_CLICK }
    else if(method.to_view().equals(&string_view("input.double_click")) || method.to_view().equals(&string_view("input.doubleclick"))) { input_kind = IC_DOUBLE_CLICK }
    else if(method.to_view().equals(&string_view("input.move")) || method.to_view().equals(&string_view("input.hover"))) { input_kind = IC_MOVE }
    else if(method.to_view().equals(&string_view("input.press"))) { input_kind = IC_PRESS }
    else if(method.to_view().equals(&string_view("input.release"))) { input_kind = IC_RELEASE }
    else if(method.to_view().equals(&string_view("input.drag"))) { input_kind = IC_DRAG }
    else if(method.to_view().equals(&string_view("input.scroll"))) { input_kind = IC_SCROLL }
    else if(method.to_view().equals(&string_view("input.key"))) { input_kind = IC_KEY }
    else if(method.to_view().equals(&string_view("input.text"))) { input_kind = IC_TEXT }
    else if(method.to_view().equals(&string_view("input.ime"))) {
        var action = string()
        if(!jd_string(&params, jd_find(&params, string_view("action")), &mut action)) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                        string_view("InvalidArgument"), string_view("input.ime needs an action"))
            return false
        }
        if(eq_ci(action.to_view(), string_view("preedit"))) { input_kind = IC_IME_PREEDIT }
        else if(eq_ci(action.to_view(), string_view("commit"))) { input_kind = IC_IME_COMMIT }
        else if(eq_ci(action.to_view(), string_view("cancel"))) { input_kind = IC_IME_CANCEL }
        else if(eq_ci(action.to_view(), string_view("focus"))) { input_kind = IC_IME_FOCUS }
        else if(eq_ci(action.to_view(), string_view("blur"))) { input_kind = IC_IME_BLUR }
        else {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                        string_view("InvalidArgument"), string_view("input.ime action must be preedit|commit|cancel|focus|blur"))
            return false
        }
    }
    else if(method.to_view().equals(&string_view("input.touch"))) {
        release_snapshot(ctx, snap_box)
        write_error(fd, id_raw.to_view(), ERR_UNSUPPORTED, string_view("unsupported"),
                    string_view("Unsupported"), string_view("this GTK host has no touch input source"))
        return false
    }
    if(input_kind != 0u32) {
        var cmd = empty_input_cmd(input_kind)
        var ps = build_input_cmd(snap, &params, input_kind, &mut cmd)
        if(ps == 2u32) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_NOT_FOUND, string_view("node not found"),
                        string_view("NotFound"), string_view("input target node is not live"))
            return false
        }
        if(ps == 4u32) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_UNSUPPORTED, string_view("unsupported"),
                        string_view("Unsupported"), string_view("input kind is not supported by this host"))
            return false
        }
        if(ps == 5u32) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_NOT_FOUND, string_view("window not found"),
                        string_view("NotFound"), string_view("window id is not in the live registry"))
            return false
        }
        if(ps != 0u32) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                        string_view("InvalidArgument"), string_view("input target, coordinates or kind are invalid"))
            return false
        }
        var seq = server_request_input(ctx, cmd)
        if(seq == 0u64) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_BUSY, string_view("busy"),
                        string_view("Busy"), string_view("input queue is full"))
            return false
        }
        var started = now_ms()
        var frame : u64 = 0u64
        var pending : u32 = 0u32
        var completed = shared_wait(ctx, 0u32, seq, INPUT_WAIT_MS, &mut frame, &mut pending)
        var status = shared_input_status(ctx, seq)
        if(status != 0u32) { completed = true }
        if(status == IR_NOT_FOUND) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_NOT_FOUND, string_view("node not found"),
                        string_view("NotFound"), string_view("input target is no longer live"))
            return false
        }
        if(status == IR_UNSUPPORTED) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_UNSUPPORTED, string_view("unsupported"),
                        string_view("Unsupported"), string_view("this host cannot drive that input source"))
            return false
        }
        if(status == IR_INVALID) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                        string_view("InvalidArgument"), string_view("input could not be dispatched"))
            return false
        }
        var result = make_input_result_json(seq, completed, status, frame, now_ms() - started)
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }

    if(method.to_view().equals(&string_view("theme.set")) ||
       method.to_view().equals(&string_view("density.set")) ||
       method.to_view().equals(&string_view("scale.set"))) {
        var kind : u32 = UC_THEME
        var text = string()
        var value : double = 0.0
        if(method.to_view().equals(&string_view("theme.set"))) {
            kind = UC_THEME
            if(!jd_string(&params, jd_find(&params, string_view("mode")), &mut text)) {
                release_snapshot(ctx, snap_box)
                write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                            string_view("InvalidArgument"), string_view("theme.set needs mode"))
                return false
            }
            var tv = text.to_view()
            if(!(tv.equals(&string_view("light")) || tv.equals(&string_view("dark")) ||
                 tv.equals(&string_view("high_contrast")) || tv.equals(&string_view("system")))) {
                release_snapshot(ctx, snap_box)
                write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                            string_view("InvalidArgument"), string_view("mode must be light|dark|high_contrast|system"))
                return false
            }
        } else if(method.to_view().equals(&string_view("density.set"))) {
            kind = UC_DENSITY
            if(!jd_string(&params, jd_find(&params, string_view("density")), &mut text)) {
                release_snapshot(ctx, snap_box)
                write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                            string_view("InvalidArgument"), string_view("density.set needs density"))
                return false
            }
            var dv = text.to_view()
            if(!(dv.equals(&string_view("comfortable")) || dv.equals(&string_view("compact")))) {
                release_snapshot(ctx, snap_box)
                write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                            string_view("InvalidArgument"), string_view("density must be comfortable|compact"))
                return false
            }
        } else {
            kind = UC_SCALE
            if(!jd_number(&params, jd_find(&params, string_view("scale")), &mut value) ||
               value != value || value < 0.5 || value > 4.0) {
                release_snapshot(ctx, snap_box)
                write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                            string_view("InvalidArgument"), string_view("scale must be 0.5..4"))
                return false
            }
        }
        release_snapshot(ctx, snap_box)
        var seq = server_request_ui_cmd(ctx, kind, text.to_view(), value)
        var frame : u64 = 0u64
        var pending : u32 = 0u32
        var done = shared_wait(ctx, 7u32, seq, STATE_WAIT_MS, &mut frame, &mut pending)
        if(!done) {
            write_error(fd, id_raw.to_view(), ERR_NOT_READY, string_view("host state timeout"),
                        string_view("Timeout"), string_view("host did not apply the state change"))
            return false
        }
        write_result(fd, id_raw.to_view(), string_view("{}"))
        return false
    }
    if(method.to_view().equals(&string_view("clock.get")) ||
       method.to_view().equals(&string_view("clock.state"))) {
        var time : double = 0.0
        var paused = false
        var rate : double = 1.0
        var frame : u64 = 0u64
        var anim = false
        var entries : u32 = 0u32
        var dirty = false
        read_host_state(ctx, &mut time, &mut paused, &mut rate, &mut frame, &mut anim, &mut entries, &mut dirty)
        var result = make_clock_state_json(method.to_view(), time, paused, rate, false, true, frame, 0u64)
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }
    if(method.to_view().equals(&string_view("animation.state"))) {
        var time : double = 0.0
        var paused = false
        var rate : double = 1.0
        var frame : u64 = 0u64
        var anim = false
        var entries : u32 = 0u32
        var dirty = false
        read_host_state(ctx, &mut time, &mut paused, &mut rate, &mut frame, &mut anim, &mut entries, &mut dirty)
        var result = make_animation_state_json(time, paused, rate, anim, entries, frame)
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }
    var clock_kind = clock_kind_for(method.to_view())
    if(clock_kind != 0u32) {
        var value : double = 0.0
        var rate : double = 0.0
        if(clock_kind == CLK_STEP) {
            if(!parse_ms_param(&params, string_view("advance_ms"), 16.0, 10000.0, &mut value)) {
                release_snapshot(ctx, snap_box)
                write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                            string_view("InvalidArgument"), string_view("advance_ms must be 0..10000"))
                return false
            }
        } else if(clock_kind == CLK_SET) {
            var at = jd_find(&params, string_view("time_ms"))
            if(at < 0 || !jd_number(&params, at, &mut value) || !finite_nonneg(value) || value > 86400000.0) {
                release_snapshot(ctx, snap_box)
                write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                            string_view("InvalidArgument"), string_view("time_ms must be 0..86400000"))
                return false
            }
        }
        var rate_at = jd_find(&params, string_view("rate"))
        if(rate_at >= 0) {
            if(!jd_number(&params, rate_at, &mut rate) || !(rate > 0.0) || rate > 16.0 || rate != rate) {
                release_snapshot(ctx, snap_box)
                write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                            string_view("InvalidArgument"), string_view("rate must be >0..16"))
                return false
            }
        }
        var seq = server_request_clock(ctx, clock_kind, value, rate)
        if(seq == 0u64) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_BUSY, string_view("busy"),
                        string_view("Busy"), string_view("clock queue is full"))
            return false
        }
        var frame : u64 = 0u64
        var pending : u32 = 0u32
        var applied = shared_wait(ctx, 3u32, seq, FRAME_WAIT_MS, &mut frame, &mut pending)
        var fseq = server_request_frame_step(ctx)
        var rendered = false
        if(fseq != 0u64) {
            rendered = shared_wait(ctx, 1u32, fseq, FRAME_WAIT_MS, &mut frame, &mut pending)
        }
        var time : double = 0.0
        var paused = false
        var cur_rate : double = 1.0
        var anim = false
        var entries : u32 = 0u32
        var dirty = false
        read_host_state(ctx, &mut time, &mut paused, &mut cur_rate, &mut frame, &mut anim, &mut entries, &mut dirty)
        var result = make_clock_state_json(method.to_view(), time, paused, cur_rate,
            applied, applied && rendered, frame, seq)
        write_result(fd, id_raw.to_view(), result.to_view())
        release_snapshot(ctx, snap_box)
        return false
    }
    if(method.to_view().equals(&string_view("node.highlight"))) {
        var clear = false
        var clear_at = jd_find(&params, string_view("clear"))
        if(clear_at >= 0 && !jd_bool(&params, clear_at, &mut clear)) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                        string_view("InvalidArgument"), string_view("clear must be a boolean"))
            return false
        }
        var id_text = string()
        var has_id = jd_string(&params, jd_find(&params, string_view("node_id")), &mut id_text)
        if(has_id) {
            var iv = id_text.to_view()
            if(iv.equals(&string_view("none")) || iv.equals(&string_view("null")) || iv.equals(&string_view("clear"))) { clear = true }
        }
        if(!clear && !has_id) {
            release_snapshot(ctx, snap_box)
            write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                        string_view("InvalidArgument"), string_view("node.highlight needs node_id or clear=true"))
            return false
        }
        var cmd = DebugHighlightCmd {
            seq : 0u64, clear : clear, node_index : 0u32, node_generation : 0u32,
            key_hash : 0u64, key_tag : 0u64, key_id : 0u64,
            duration_ms : HIGHLIGHT_DEFAULT_MS,
            color : Color { r : 255u8, g : 64u8, b : 64u8, a : 255u8 },
            layer : HIGHLIGHT_LAYER_BOTH
        }
        if(!clear) {
            var dur_at = jd_find(&params, string_view("duration_ms"))
            if(dur_at >= 0) {
                var dur : double = 0.0
                if(!jd_number(&params, dur_at, &mut dur) || dur != dur ||
                   dur < HIGHLIGHT_MIN_MS as double || dur > HIGHLIGHT_MAX_MS as double) {
                    release_snapshot(ctx, snap_box)
                    write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                                string_view("InvalidArgument"), string_view("duration_ms must be 1..60000"))
                    return false
                }
                cmd.duration_ms = (dur + 0.5) as u32
            }
            var layer_text = string()
            if(jd_string(&params, jd_find(&params, string_view("layer")), &mut layer_text)) {
                var lv = highlight_layer_for(layer_text.to_view())
                if(lv == 0u32) {
                    release_snapshot(ctx, snap_box)
                    write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                                string_view("InvalidArgument"), string_view("layer must be outline|fill|both"))
                    return false
                }
                cmd.layer = lv
            }
            var have_color = false
            if(!jd_color(&params, jd_find(&params, string_view("color")), &mut cmd.color, &mut have_color)) {
                release_snapshot(ctx, snap_box)
                write_error(fd, id_raw.to_view(), ERR_INVALID_PARAMS, string_view("invalid params"),
                            string_view("InvalidArgument"), string_view("color must be [r,g,b(,a)] or #rrggbb"))
                return false
            }
            var nref = parse_node_id(id_text.to_view())
            var idx = -1i32
            if(nref.valid) { idx = snapshot_find_index(snap, nref.index, nref.generation) }
            if(idx < 0) {
                release_snapshot(ctx, snap_box)
                write_error(fd, id_raw.to_view(), ERR_NOT_FOUND, string_view("node not found"),
                            string_view("NotFound"), string_view("node.highlight needs a live node_id"))
                return false
            }
            var n = unsafe(snap.nodes.get_ptr(idx as size_t))
            unsafe {
                cmd.node_index = n.index
                cmd.node_generation = n.generation
                cmd.key_hash = n.key_hash
                cmd.key_tag = n.key_tag
                cmd.key_id = n.key_id
            }
        }
        release_snapshot(ctx, snap_box)
        var seq = server_request_highlight(ctx, cmd)
        var fseq = server_request_frame_step(ctx)
        var frame : u64 = 0u64
        var pending : u32 = 0u32
        var done = shared_wait(ctx, 4u32, seq, HIGHLIGHT_WAIT_MS, &mut frame, &mut pending)
        if(!done) {
            var _f = shared_wait(ctx, 1u32, fseq, HIGHLIGHT_WAIT_MS, &mut frame, &mut pending)
            done = shared_wait(ctx, 4u32, seq, 200u64, &mut frame, &mut pending)
        }
        var result = make_highlight_result(ctx, seq, !done)
        write_result(fd, id_raw.to_view(), result.to_view())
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

public unsafe func start(port : u16, host : HostInfo, out : &mut *mut DebugServer) : Result<std::Unit, UiError> {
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
        inputs : vector<DebugInputCmd>(),
        input_seq : 0u64,
        input_completed_seq : 0u64,
        input_dropped : 0u64,
        input_results : vector<DebugInputResult>(),
        clock_cmds : vector<DebugClockCmd>(),
        clock_seq : 0u64,
        clock_done : 0u64,
        ui_cmds : vector<DebugUiCmd>(),
        ui_seq : 0u64,
        ui_done : 0u64,
        window_cmd : DebugWindowCmd { seq : 0u64, kind : 0u32, index : 0u32, generation : 0u32 },
        window_seq : 0u64,
        window_taken_seq : 0u64,
        window_done_seq : 0u64,
        window_status : WIN_ST_OK,
        window_code : string(),
        window_message : string(),
        frame_seq : 0u64,
        frame_done : 0u64,
        frame_active : false,
        host_serial : 0u64,
        host_frame : 0u64,
        host_frames : 0u32,
        host_clock_ms : 0.0,
        host_clock_paused : false,
        host_clock_rate : 1.0,
        host_pending : 0u32,
        host_anim_active : false,
        host_anim_entries : 0u32,
        host_dirty : true,
        cv : std::new_condvar(),
        perf : vector<PerfSample>(),
        logs : vector<DebugLogRecord>(),
        events : vector<DebugEventRecord>(),
        log_seq : 0u64,
        event_seq : 0u64,
        log_dropped : 0u64,
        event_dropped : 0u64,
        grab_request : 0u64,
        grab_done : 0u64,
        grab_target_frame : 0u64,
        grab_window_set : false,
        grab_window_index : 0u32,
        grab_window_generation : 0u32,
        grab_error_code : 0,
        grab_error_message : string(),
        grab : DebugFramePixels { serial : 0u64, frame : 0u64, width : 0u32, height : 0u32, pixels : vector<u8>() },
        overlay_mask : 0u32,
        overlay_color : Color { r : 255u8, g : 32u8, b : 32u8, a : 255u8 },
        overlay_alpha : 255u8,
        inspector_enabled : false,
        inspector_mask : OV_INSPECTOR_ALL,
        inspector_pick : true,
        inspector_panel : true,
        inspector_revision : 1u64,
        inspector_color : Color { r : 0u8, g : 220u8, b : 255u8, a : 255u8 },
        inspector_alpha : 255u8,
        inspector_has_selection : false,
        inspector_sel_index : 0u32,
        inspector_sel_generation : 0u32,
        inspector_sel_key_hash : 0u64,
        inspector_sel_key_tag : 0u64,
        inspector_sel_key_id : 0u64,
        inspector_sel_test_id : string(),
        highlight_cmd : DebugHighlightCmd {
            seq : 0u64, clear : false, node_index : 0u32, node_generation : 0u32,
            key_hash : 0u64, key_tag : 0u64, key_id : 0u64,
            duration_ms : HIGHLIGHT_DEFAULT_MS,
            color : Color { r : 255u8, g : 64u8, b : 64u8, a : 255u8 },
            layer : HIGHLIGHT_LAYER_BOTH
        },
        highlight_seq : 0u64,
        highlight_processed_seq : 0u64,
        highlight_done_seq : 0u64,
        highlight_status : HL_QUEUED,
        highlight_active : false,
        highlight_index : 0u32,
        highlight_generation : 0u32,
        highlight_key_hash : 0u64,
        highlight_key_tag : 0u64,
        highlight_key_id : 0u64,
        highlight_color : Color { r : 255u8, g : 64u8, b : 64u8, a : 255u8 },
        highlight_layer : HIGHLIGHT_LAYER_BOTH,
        highlight_expires_ms : 0i64,
        highlight_frame : 0u64,
        highlight_bounds : Rect.zero(),
        highlight_device_bounds : Rect.zero(),
        state_snapshot_seq : 0u64,
        state_snapshot_ready : 0u64,
        state_snapshot_json : string(),
        state_restore_seq : 0u64,
        state_restore_ready : 0u64,
        state_restore_json : string(),
        state_restore_status : STATE_ST_PENDING,
        state_restore_code : string(),
        state_restore_message : string(),
        capture_active : false,
        capture_id : string(),
        capture_dir : string(),
        capture_root : capture_root_env(),
        capture_start_ms : 0i64,
        capture_last_ms : 0i64,
        capture_window_set : false,
        capture_window_index : 0u32,
        capture_window_generation : 0u32,
        capture_fps : 0u32,
        capture_max_frames : 16u32,
        capture_include_input : true,
        capture_include_screenshots : true,
        capture_dropped : 0u64,
        capture_meta : vector<DebugCaptureMeta>(),
        capture_pixels : vector<u8>(),
        capture_bytes : 0u64,
        capture_inputs : vector<DebugInputRecord>(),
        capture_input_dropped : 0u64,
        capture_seq : 0u64,
        last_capture_id : string(),
        last_frame_numbers : vector<u64>(),
        last_frame_hashes : vector<u64>()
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
    var handle : usize = debug_thread_start(server_entry as *void, ctxp as *void)
    if(handle == (0 as usize)) {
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
        debug_thread_join(handle)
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
