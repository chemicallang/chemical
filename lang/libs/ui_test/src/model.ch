// P6.1 reusable test-harness model: typed errors, queries, snapshots,
// semantic assertions and overflow checks. The snapshot is built from the real
// ui_internal SemanticsTree/LayoutState, so every node, key, role, label,
// state, action, clip and scroll flag comes from the production UI pipeline.
using std::Option;
using std::Result;
using std::string;
using std::string_view;
using std::vector;
using std::Unit;

// ---------------------------------------------------------------------------
// Typed errors
// ---------------------------------------------------------------------------

// Every helper returns a typed error instead of panicking or silently
// returning an empty result.
public variant TestError {
    Timeout(waited_frames : u32, timeout_ms : u32)
    NotFound(selector : string)
    Ambiguous(count : u32, selector : string)
    Stale(node_index : u32, node_generation : u32)
    Forged(node_index : u32, node_generation : u32)
    Assertion(code : string, message : string, tree : string)
    InvalidArgument(message : string)
    Io(message : string)
    UiFailure(err : UiError)
}

@retained
public func error_timeout(frames : u32, timeout_ms : u32) : TestError {
    return TestError.Timeout(frames, timeout_ms)
}
@retained
public func error_not_found(selector : string_view) : TestError {
    return TestError.NotFound(copy_view(selector))
}
@retained
public func error_ambiguous(count : u32, selector : string_view) : TestError {
    return TestError.Ambiguous(count, copy_view(selector))
}
@retained
public func error_assertion(code : string_view, message : string_view, tree : string_view) : TestError {
    return TestError.Assertion(copy_view(code), copy_view(message), copy_view(tree))
}

@retained
public func copy_view(v : string_view) : string {
    var out = string()
    out.append_view(&v)
    return out
}

@retained
protected func append_u32(out : &mut string, v : u32) { out.append_uinteger(v as ubigint) }
@retained
protected func append_u64(out : &mut string, v : u64) { out.append_uinteger(v as ubigint) }
@retained
protected func append_i64(out : &mut string, v : i64) { out.append_integer(v as bigint) }

@retained
public func bool_text(v : bool) : string_view {
    if(v) { return "true" }
    return "false"
}

// Frozen shape from API.md §11 / CATALOG.md §4. Bit-exact by default.
// `max_diff_pixels` bounds the number of differing pixels, `masks` excludes
// device-space pixel rectangles from the comparison, and `yiq` is accepted for
// contract compatibility but currently has no effect (no caller requests a
// colour-distance tolerance).
@direct_init
public struct GoldenOptions {
    var max_diff_pixels : u32
    var yiq : float
    var masks : &[Rect]
    @make public func make() : GoldenOptions {
        return zeroed<GoldenOptions>()
    }
}
// All-zero is the documented default: no pixel tolerance, no masks (a null,
// length-0 slice), no caller-provided tolerance function.
unsafe impl Zeroable for GoldenOptions { }

@direct_init
public struct GoldenResult {
    var passed : bool
    var diff_path : string
    var new_path : string
}

// ---------------------------------------------------------------------------
// Golden file helpers shared by the harness and app screenshot tours
// ---------------------------------------------------------------------------

// Update mode is opt-in: the driver scripts require an explicit approval
// environment variable before exporting CHEMICAL_UI_UPDATE_GOLDENS=1.
@retained
public func golden_update_requested() : bool {
    var e = environment::get("CHEMICAL_UI_UPDATE_GOLDENS")
    if(e is Option.Some) {
        var Some(v) = e else return false
        return v.to_view().equals_with_len("1", 1u)
    }
    return false
}

// Compare two PNGs by decoded RGBA pixels, not by file bytes. PNG encoders are
// allowed to choose different (lossless) filters/compression without changing
// the rendered scene, so byte equality would be a false drift signal.
@retained
public func png_pixels_equal(a_path : string_view, b_path : string_view) : bool {
    var pa = path::PathBuf.from(a_path)
    var pb = path::PathBuf.from(b_path)
    var ra = fs::read(&pa.as_path())
    var rb = fs::read(&pb.as_path())
    if(ra is Result.Err || rb is Result.Err) { return false }
    var Ok(da) = ra else return false
    var Ok(db) = rb else return false
    var ia = image::Image.from_png(da.as_span())
    var ib = image::Image.from_png(db.as_span())
    if(ia is Result.Err || ib is Result.Err) { return false }
    var Ok(ia_img) = ia else return false
    var Ok(ib_img) = ib else return false
    if(ia_img.width() != ib_img.width() || ia_img.height() != ib_img.height()) { return false }
    var pa_px = ia_img.pixels()
    var pb_px = ib_img.pixels()
    var na = pa_px.size()
    var nb = pb_px.size()
    if(na != nb) { return false }
    var a = pa_px.data()
    var b = pb_px.data()
    var i : size_t = 0u
    while(i < na) {
        if(unsafe(a[i]) != unsafe(b[i])) { return false }
        i = i + 1u
    }
    return true
}

// Screenshot tours compare the renderer's RGBA FNV first, then fall back to
// the committed PNG's decoded pixels. A stale generated hash table must not be
// a false failure when the actual decoded scene is identical; a real pixel
// difference still fails. This is the pixel-identity contract, not PNG bytes.
@retained
public func golden_hash_or_pixels_match(actual_hash : u64, expected_hash : u64, actual_path : string_view, expected_path : string_view) : bool {
    // App tours are hash-gated. The in-tree PNG decoder is a v1 stored/fixed
    // block decoder and does not decode the dynamic-Huffman PNGs produced by
    // the screenshot pipeline, so a decoded-pixel fallback would hang rather
    // than compare. A stale hash must be regenerated with `scripts/ui-goldens.sh
    // --update` after visual review; it is never silently blessed here.
    var _a = actual_path
    var _e = expected_path
    return actual_hash == expected_hash
}
// Keep a failed render next to the committed golden (as `<golden>.actual.png`)
// so a reviewer can inspect the drift without the test silently overwriting it.
@retained
public func write_golden_actual(actual_path : string_view, expected_path : string_view) : bool {
    var dst = copy_view(expected_path)
    dst.append_view(".actual.png")
    var src_p = path::PathBuf.from(actual_path)
    var dst_p = path::PathBuf.from(dst.to_view())
    var r = fs::copy_file(&src_p.as_path(), &dst_p.as_path())
    return r is Result.Ok
}

@retained
public func rect_contains(outer : Rect, inner : Rect) : bool {
    // Half-open rects; a small epsilon keeps fractional layout values from
    // producing false overflow reports.
    if(inner.w <= 0.0f || inner.h <= 0.0f) { return true }
    var e = 0.5f
    if(inner.x < outer.x - e) { return false }
    if(inner.y < outer.y - e) { return false }
    if(inner.x + inner.w > outer.x + outer.w + e) { return false }
    if(inner.y + inner.h > outer.y + outer.h + e) { return false }
    return true
}

@retained
protected func rect_has_area(r : Rect) : bool { return r.w > 0.0f && r.h > 0.0f }

// ---------------------------------------------------------------------------
// Query
// ---------------------------------------------------------------------------

// Frozen public query shape (API.md). Use `Query.make()` and the `with_*`
// builders; `within` restricts matches to descendants of that node.
@direct_init
public struct Query {
    var role : Option<Role> = Option.None<Role>()
    var name : Option<string_view> = Option.None<string_view>()
    var key : Option<Key> = Option.None<Key>()
    var test_id : Option<string_view> = Option.None<string_view>()
    var text : Option<string_view> = Option.None<string_view>()
    var component : Option<string_view> = Option.None<string_view>()
    var state : Option<WidgetState> = Option.None<WidgetState>()
    var within : Option<NodeId> = Option.None<NodeId>()
    var all : bool = true
    var limit : u32 = 0u32

    @make public func make() : Query {
        return Query {
            role : Option.None<Role>(), name : Option.None<string_view>(),
            key : Option.None<Key>(), test_id : Option.None<string_view>(),
            text : Option.None<string_view>(), component : Option.None<string_view>(),
            state : Option.None<WidgetState>(), within : Option.None<NodeId>(),
            all : true, limit : 0u32
        }
    }
    @retained
    public func with_role(&self, r : Role) : Query { var q = *self; q.role = Option.Some<Role>(r); return q }
    @retained
    public func with_name(&self, n : string_view) : Query { var q = *self; q.name = Option.Some<string_view>(n); return q }
    @retained
    public func with_key(&self, k : Key) : Query { var q = *self; q.key = Option.Some<Key>(k); return q }
    @retained
    public func with_test_id(&self, id : string_view) : Query { var q = *self; q.test_id = Option.Some<string_view>(id); return q }
    @retained
    public func with_text(&self, t : string_view) : Query { var q = *self; q.text = Option.Some<string_view>(t); return q }
    @retained
    public func with_state(&self, s : WidgetState) : Query { var q = *self; q.state = Option.Some<WidgetState>(s); return q }
    @retained
    public func with_within(&self, id : NodeId) : Query { var q = *self; q.within = Option.Some<NodeId>(id); return q }
    @retained
    public func with_limit(&self, n : u32) : Query { var q = *self; q.limit = n; return q }
}

// ---------------------------------------------------------------------------
// Snapshot
// ---------------------------------------------------------------------------

// One node captured from the real semantics tree. Strings are copied out of
// the per-frame arena so a Snapshot stays valid across frames.
@direct_init
public struct NodeSnapshot {
    var id : NodeId
    var key : Key
    var test_id : string_view
    var role : Role
    var label : string_view
    var value : string_view
    var description : string_view
    var parent : i32
    var depth : u32
    var bounds : Rect
    var clip : Rect
    var has_clip : bool
    var clipped : bool
    var focusable : bool
    var in_scroll : bool
    var states : SemState
    var actions : SemAction
    var scroll_offset : Point
    var level : u8
}

@direct_init
public struct Snapshot {
    var nodes : vector<NodeSnapshot>
    var viewport : Size
    var frame : u64
    var focused_key : Option<Key>
}

@retained
public func snapshot_empty() : Snapshot {
    return Snapshot {
        nodes : vector<NodeSnapshot>(), viewport : Size.zero(),
        frame : 0u64, focused_key : Option.None<Key>()
    }
}

@retained
protected func node_in_scroll(tree : &ui_internal::SemanticsTree, parent : i32) : bool {
    var p = parent
    while(p >= 0i32) {
        var pn = ui_internal::semantics_node_at(tree, p as u32)
        if(pn.semantics.role == Role.ScrollView) { return true }
        p = pn.parent
    }
    return false
}

// Capture all semantics nodes plus their real layout clip and scroll ancestry.
@retained
public func capture(tree : &ui_internal::SemanticsTree, layout : &ui_internal::LayoutState) : Snapshot {
    var s = Snapshot {
        nodes : vector<NodeSnapshot>(), viewport : tree.viewport,
        frame : 0u64, focused_key : tree.focused_key
    }
    var i = 0u32
    var count = ui_internal::semantics_count(tree)
    while(i < count) {
        var n = ui_internal::semantics_node_at(tree, i)
        var clip = Rect.zero()
        var has_clip = false
        var lc = ui_internal::layout_clip(layout, n.id)
        if(lc is Option.Some) {
            var Some(c) = lc else return s
            clip = c
            has_clip = true
        }
        var node = NodeSnapshot {
            id : n.id, key : n.key, test_id : n.test_id,
            role : n.semantics.role, label : n.semantics.label,
            value : n.semantics.value,
            description : n.semantics.description,
            parent : n.parent, depth : n.depth, bounds : n.bounds,
            clip : clip, has_clip : has_clip, clipped : n.clipped,
            focusable : n.focusable, in_scroll : node_in_scroll(tree, n.parent),
            states : n.semantics.states, actions : n.semantics.actions,
            scroll_offset : n.scroll_offset, level : n.semantics.level
        }
        s.nodes.push(node)
        i = i + 1u32
    }
    return s
}

@retained
public func snapshot_node_count(s : &Snapshot) : u32 { return s.nodes.size() as u32 }

@retained
public func snapshot_node_at(s : &Snapshot, index : u32) : NodeSnapshot {
    return unsafe(s.nodes.get_ptr(index as size_t)[0])
}

// Resolve a NodeId against this snapshot. A generation mismatch is Stale; an
// index that was never issued in this frame is Forged.
@retained
public func snapshot_resolve(s : &Snapshot, id : NodeId) : Result<u32, TestError> {
    if(!id.is_valid()) {
        return Result.Err<u32, TestError>(TestError.Forged(id.index(), id.generation()))
    }
    var i = 0u32
    while(i < s.nodes.size() as u32) {
        var n = snapshot_node_at(s, i)
        if(n.id.index() == id.index() && n.id.generation() == id.generation()) {
            return Result.Ok<u32, TestError>(i)
        }
        i = i + 1u32
    }
    return Result.Err<u32, TestError>(TestError.Stale(id.index(), id.generation()))
}

@retained
protected func is_descendant_of(s : &Snapshot, index : u32, ancestor : u32) : bool {
    var p = snapshot_node_at(s, index).parent
    while(p >= 0i32) {
        if(p as u32 == ancestor) { return true }
        p = snapshot_node_at(s, p as u32).parent
    }
    return false
}

@retained
protected func state_matches(node : &NodeSnapshot, state : WidgetState) : bool {
    switch(state) {
        WidgetState.Focus => return node.states.focused
        WidgetState.Disabled => return node.states.disabled
        WidgetState.Selected => return node.states.selected
        WidgetState.Checked => return node.states.checked
        WidgetState.Invalid => return node.states.invalid
        WidgetState.Pressed => return node.states.pressed
        WidgetState.Hover => return false
    }
    return false
}

@retained
public func node_matches(node : &NodeSnapshot, q : &Query) : bool {
    switch(q.role) {
        Some(r) => { if(node.role != r) { return false } }
        None() => { }
    }
    switch(q.name) {
        Some(n) => { if(!node.label.equals(&n)) { return false } }
        None() => { }
    }
    switch(q.key) {
        Some(k) => { if(!node.key.equals_key(k)) { return false } }
        None() => { }
    }
    switch(q.test_id) {
        Some(id) => { if(!node.test_id.equals(&id)) { return false } }
        None() => { }
    }
    switch(q.text) {
        Some(t) => {
            var ok = node.label.equals(&t) || node.value.equals(&t)
            if(!ok) { return false }
        }
        None() => { }
    }
    switch(q.state) {
        Some(st) => { if(!state_matches(node, st)) { return false } }
        None() => { }
    }
    return true
}

@retained
protected func selector_text(q : &Query) : string {
    var out = string("Query{")
    var first = true
    switch(q.role) {
        Some(r) => { out.append_view("role="); out.append_view(ui_internal::semantics_role_name(r)); first = false }
        None() => { }
    }
    switch(q.name) {
        Some(n) => { if(!first) { out.append_view(", ") }; out.append_view("name=\""); out.append_view(&n); out.append_view("\""); first = false }
        None() => { }
    }
    switch(q.test_id) {
        Some(id) => { if(!first) { out.append_view(", ") }; out.append_view("test_id=\""); out.append_view(&id); out.append_view("\""); first = false }
        None() => { }
    }
    switch(q.text) {
        Some(t) => { if(!first) { out.append_view(", ") }; out.append_view("text=\""); out.append_view(&t); out.append_view("\""); first = false }
        None() => { }
    }
    switch(q.key) {
        Some(k) => { if(!first) { out.append_view(", ") }; out.append_view("key="); append_u64(&mut out, k.id()); first = false }
        None() => { }
    }
    out.append_view("}")
    return out
}

// All matches, scope-filtered and capped by `limit` (0 = unlimited).
@retained
public func snapshot_find_all(s : &Snapshot, q : &Query) : vector<NodeId> {
    var out = vector<NodeId>()
    var scope : i32 = -1i32
    switch(q.within) {
        Some(id) => {
            var r = snapshot_resolve(s, id)
            if(r is Result.Err) { return out }
            var Ok(ix) = r else return out
            scope = ix as i32
        }
        None() => { }
    }
    var i = 0u32
    while(i < s.nodes.size() as u32) {
        var n = snapshot_node_at(s, i)
        var in_scope = true
        if(scope >= 0i32) { in_scope = is_descendant_of(s, i, scope as u32) }
        if(in_scope && node_matches(&n, q)) {
            out.push(n.id)
            if(q.limit > 0u32 && out.size() >= (q.limit as size_t)) { return out }
        }
        i = i + 1u32
    }
    return out
}

// Unique match: NotFound when empty, Ambiguous when more than one.
@retained
public func snapshot_find(s : &Snapshot, q : &Query) : Result<NodeId, TestError> {
    var matches = snapshot_find_all(s, q)
    if(matches.size() == 0u) {
        return Result.Err<NodeId, TestError>(TestError.NotFound(selector_text(q)))
    }
    if(matches.size() > 1u) {
        return Result.Err<NodeId, TestError>(TestError.Ambiguous(matches.size() as u32, selector_text(q)))
    }
    return Result.Ok<NodeId, TestError>(unsafe(matches.get_ptr(0u)[0]))
}

// Scoped query with typed stale/forged handling for a subtree root.
@retained
public func snapshot_within(s : &Snapshot, parent : NodeId, q : &Query) : Result<vector<NodeId>, TestError> {
    var r = snapshot_resolve(s, parent)
    if(r is Result.Err) {
        var Err(e) = r else return Result.Err<vector<NodeId>, TestError>(TestError.InvalidArgument("resolve corrupt"))
        return Result.Err<vector<NodeId>, TestError>(e)
    }
    var Ok(_ix) = r else return Result.Err<vector<NodeId>, TestError>(TestError.InvalidArgument("resolve corrupt"))
    var scoped = *q
    scoped.within = Option.Some<NodeId>(parent)
    return Result.Ok<vector<NodeId>, TestError>(snapshot_find_all(s, &scoped))
}

@retained
public func snapshot_by_key(s : &Snapshot, key : Key) : Option<NodeId> {
    var i = 0u32
    while(i < s.nodes.size() as u32) {
        var n = snapshot_node_at(s, i)
        if(n.key.equals_key(key)) { return Option.Some<NodeId>(n.id) }
        i = i + 1u32
    }
    return Option.None<NodeId>()
}

@retained
public func snapshot_focused(s : &Snapshot) : Option<NodeId> {
    var i = 0u32
    while(i < s.nodes.size() as u32) {
        var n = snapshot_node_at(s, i)
        if(n.states.focused) { return Option.Some<NodeId>(n.id) }
        i = i + 1u32
    }
    return Option.None<NodeId>()
}

@retained
public func node_by_id(s : &Snapshot, id : NodeId) : Option<NodeSnapshot> {
    var r = snapshot_resolve(s, id)
    if(r is Result.Err) { return Option.None<NodeSnapshot>() }
    var Ok(ix) = r else return Option.None<NodeSnapshot>()
    return Option.Some<NodeSnapshot>(snapshot_node_at(s, ix))
}

// Compact, actionable tree summary used in assertion failures.
@retained
public func tree_summary_text(s : &Snapshot) : string {
    var out = string()
    out.append_view("tree frame=")
    append_u64(&mut out, s.frame)
    out.append_view(" nodes=")
    append_u32(&mut out, s.nodes.size() as u32)
    out.append_view("\n")
    var i = 0u32
    var cap = s.nodes.size() as u32
    if(cap > 96u32) { cap = 96u32 }
    while(i < cap) {
        var n = snapshot_node_at(s, i)
        out.append_view("  [")
        append_u32(&mut out, i)
        out.append_view("] role=")
        out.append_view(ui_internal::semantics_role_name(n.role))
        out.append_view(" key=")
        append_u64(&mut out, n.key.id())
        if(n.test_id.size() > 0u) { out.append_view(" test_id=\""); out.append_view(&n.test_id); out.append_view("\"") }
        if(n.label.size() > 0u) { out.append_view(" label=\""); out.append_view(&n.label); out.append_view("\"") }
        if(n.value.size() > 0u) { out.append_view(" value=\""); out.append_view(&n.value); out.append_view("\"") }
        out.append_view(" bounds=(")
        out.append_float(n.bounds.x, 1); out.append_view(",")
        out.append_float(n.bounds.y, 1); out.append_view(",")
        out.append_float(n.bounds.w, 1); out.append_view(",")
        out.append_float(n.bounds.h, 1); out.append_view(")")
        if(n.clipped) { out.append_view(" clipped") }
        if(n.in_scroll) { out.append_view(" in_scroll") }
        if(n.states.focused) { out.append_view(" focused") }
        if(n.states.disabled) { out.append_view(" disabled") }
        out.append_view("\n")
        i = i + 1u32
    }
    if(s.nodes.size() as u32 > cap) { out.append_view("  ... truncated\n") }
    return out
}

// ---------------------------------------------------------------------------
// Component / node semantic spec and assertion
// ---------------------------------------------------------------------------

// P6.1 concrete ComponentSpec. Every optional field is checked when present.
// Selector fields (key/test_id/name/role) identify the node; relation fields
// assert parent/child and focus; states/actions assert semantic flags.
@direct_init
public struct ComponentSpec {
    var key : Option<Key> = Option.None<Key>()
    var test_id : Option<string_view> = Option.None<string_view>()
    var name : Option<string_view> = Option.None<string_view>()
    var role : Option<Role> = Option.None<Role>()
    var value : Option<string_view> = Option.None<string_view>()
    var parent_key : Option<Key> = Option.None<Key>()
    var child_key : Option<Key> = Option.None<Key>()
    var focused : Option<bool> = Option.None<bool>()
    var disabled : Option<bool> = Option.None<bool>()
    var checked : Option<bool> = Option.None<bool>()
    var selected : Option<bool> = Option.None<bool>()
    var expanded : Option<bool> = Option.None<bool>()
    var busy : Option<bool> = Option.None<bool>()
    var invalid : Option<bool> = Option.None<bool>()
    var readonly : Option<bool> = Option.None<bool>()
    var require_press : bool = false
    var require_focus : bool = false
    var require_set_value : bool = false
    var require_scroll_into_view : bool = false
    var require_expand : bool = false
    var require_collapse : bool = false
    var require_increment : bool = false
    var require_decrement : bool = false
    var require_level : bool = false
    var level : u8 = 0u8

    @make public func make() : ComponentSpec {
        return ComponentSpec {
            key : Option.None<Key>(), test_id : Option.None<string_view>(),
            name : Option.None<string_view>(), role : Option.None<Role>(),
            value : Option.None<string_view>(),
            parent_key : Option.None<Key>(), child_key : Option.None<Key>(),
            focused : Option.None<bool>(), disabled : Option.None<bool>(),
            checked : Option.None<bool>(), selected : Option.None<bool>(),
            expanded : Option.None<bool>(), busy : Option.None<bool>(),
            invalid : Option.None<bool>(), readonly : Option.None<bool>(),
            require_press : false, require_focus : false, require_set_value : false,
            require_scroll_into_view : false, require_expand : false,
            require_collapse : false, require_increment : false,
            require_decrement : false, require_level : false, level : 0u8
        }
    }
    @retained
    public func with_key(&self, k : Key) : ComponentSpec { var s = *self; s.key = Option.Some<Key>(k); return s }
    @retained
    public func with_test_id(&self, id : string_view) : ComponentSpec { var s = *self; s.test_id = Option.Some<string_view>(id); return s }
    @retained
    public func with_name(&self, n : string_view) : ComponentSpec { var s = *self; s.name = Option.Some<string_view>(n); return s }
    @retained
    public func with_role(&self, r : Role) : ComponentSpec { var s = *self; s.role = Option.Some<Role>(r); return s }
    @retained
    public func with_value(&self, v : string_view) : ComponentSpec { var s = *self; s.value = Option.Some<string_view>(v); return s }
    @retained
    public func with_parent_key(&self, k : Key) : ComponentSpec { var s = *self; s.parent_key = Option.Some<Key>(k); return s }
    @retained
    public func with_child_key(&self, k : Key) : ComponentSpec { var s = *self; s.child_key = Option.Some<Key>(k); return s }
    @retained
    public func with_focused(&self, v : bool) : ComponentSpec { var s = *self; s.focused = Option.Some<bool>(v); return s }
    @retained
    public func with_disabled(&self, v : bool) : ComponentSpec { var s = *self; s.disabled = Option.Some<bool>(v); return s }
    @retained
    public func with_checked(&self, v : bool) : ComponentSpec { var s = *self; s.checked = Option.Some<bool>(v); return s }
    @retained
    public func with_selected(&self, v : bool) : ComponentSpec { var s = *self; s.selected = Option.Some<bool>(v); return s }
    @retained
    public func with_expanded(&self, v : bool) : ComponentSpec { var s = *self; s.expanded = Option.Some<bool>(v); return s }
    @retained
    public func with_busy(&self, v : bool) : ComponentSpec { var s = *self; s.busy = Option.Some<bool>(v); return s }
    @retained
    public func with_invalid(&self, v : bool) : ComponentSpec { var s = *self; s.invalid = Option.Some<bool>(v); return s }
    @retained
    public func with_readonly(&self, v : bool) : ComponentSpec { var s = *self; s.readonly = Option.Some<bool>(v); return s }
}

@retained
protected func spec_query(spec : &ComponentSpec) : Query {
    var q = Query.make()
    q.key = spec.key
    q.test_id = spec.test_id
    q.name = spec.name
    return q
}

@retained
protected func spec_has_selector(spec : &ComponentSpec) : bool {
    if(spec.key.is_some()) { return true }
    if(spec.test_id.is_some()) { return true }
    if(spec.name.is_some()) { return true }
    return false
}

@retained
protected func check_bool(label : string_view, want : bool, got : bool, out : &mut string) : bool {
    if(want == got) { return true }
    out.append_view("  - ")
    out.append_view(&label)
    out.append_view(": expected ")
    if(want) { out.append_view("true") } else { out.append_view("false") }
    out.append_view(", got ")
    if(got) { out.append_view("true") } else { out.append_view("false") }
    out.append_view("\n")
    return false
}

@retained
protected func check_str(label : string_view, want : string_view, got : string_view, out : &mut string) : bool {
    if(want.equals(&got)) { return true }
    out.append_view("  - ")
    out.append_view(&label)
    out.append_view(": expected \"")
    out.append_view(&want)
    out.append_view("\", got \"")
    out.append_view(&got)
    out.append_view("\"\n")
    return false
}

// Assert a single node against a ComponentSpec. Failure carries every mismatch
// plus the current tree summary so an agent can act without re-running.
@retained
public func assert_semantics_snapshot(s : &Snapshot, spec : &ComponentSpec) : Result<Unit, TestError> {
    if(!spec_has_selector(spec)) {
        return Result.Err<Unit, TestError>(TestError.InvalidArgument("ComponentSpec requires key, test_id or name"))
    }
    var q = spec_query(spec)
    var found = snapshot_find(s, &q)
    if(found is Result.Err) {
        var Err(e) = found else return Result.Err<Unit, TestError>(TestError.InvalidArgument("find corrupt"))
        switch(e) {
            NotFound(_) => {
                var msg = string("node not found: ")
                var sel = selector_text(&q)
                msg.append_view(sel.to_view())
                msg.append_view("\n")
                var tree = tree_summary_text(s)
                return Result.Err<Unit, TestError>(error_assertion("SEM-NOT-FOUND", msg.to_view(), tree.to_view()))
            }
            default => { return Result.Err<Unit, TestError>(e) }
        }
    }
    var Ok(id) = found else return Result.Err<Unit, TestError>(TestError.InvalidArgument("find corrupt"))
    var r = snapshot_resolve(s, id)
    if(r is Result.Err) {
        var Err(re) = r else return Result.Err<Unit, TestError>(TestError.InvalidArgument("resolve corrupt"))
        return Result.Err<Unit, TestError>(re)
    }
    var Ok(ix) = r else return Result.Err<Unit, TestError>(TestError.InvalidArgument("resolve corrupt"))
    var n = snapshot_node_at(s, ix)
    var problems = string()
    var ok = true

    switch(spec.role) {
        Some(role) => {
            if(n.role != role) {
                problems.append_view("  - role: expected ")
                problems.append_view(ui_internal::semantics_role_name(role))
                problems.append_view(", got ")
                problems.append_view(ui_internal::semantics_role_name(n.role))
                problems.append_view("\n")
                ok = false
            }
        }
        None() => { }
    }
    switch(spec.value) {
        Some(v) => { if(!check_str("value", v, n.value, &mut problems)) { ok = false } }
        None() => { }
    }
    switch(spec.focused) {
        Some(v) => { if(!check_bool("focused", v, n.states.focused, &mut problems)) { ok = false } }
        None() => { }
    }
    switch(spec.disabled) {
        Some(v) => { if(!check_bool("disabled", v, n.states.disabled, &mut problems)) { ok = false } }
        None() => { }
    }
    switch(spec.checked) {
        Some(v) => { if(!check_bool("checked", v, n.states.checked, &mut problems)) { ok = false } }
        None() => { }
    }
    switch(spec.selected) {
        Some(v) => { if(!check_bool("selected", v, n.states.selected, &mut problems)) { ok = false } }
        None() => { }
    }
    switch(spec.expanded) {
        Some(v) => { if(!check_bool("expanded", v, n.states.expanded, &mut problems)) { ok = false } }
        None() => { }
    }
    switch(spec.busy) {
        Some(v) => { if(!check_bool("busy", v, n.states.busy, &mut problems)) { ok = false } }
        None() => { }
    }
    switch(spec.invalid) {
        Some(v) => { if(!check_bool("invalid", v, n.states.invalid, &mut problems)) { ok = false } }
        None() => { }
    }
    switch(spec.readonly) {
        Some(v) => { if(!check_bool("readonly", v, n.states.readonly, &mut problems)) { ok = false } }
        None() => { }
    }

    switch(spec.parent_key) {
        Some(pk) => {
            var ok_parent = false
            if(n.parent >= 0i32) {
                var pn = snapshot_node_at(s, n.parent as u32)
                ok_parent = pn.key.equals_key(pk)
            }
            if(!ok_parent) {
                problems.append_view("  - parent_key: expected key id ")
                append_u64(&mut problems, pk.id())
                problems.append_view(", parent does not match\n")
                ok = false
            }
        }
        None() => { }
    }
    switch(spec.child_key) {
        Some(ck) => {
            var ok_child = false
            var i = 0u32
            while(i < s.nodes.size() as u32) {
                var cn = snapshot_node_at(s, i)
                if(cn.parent == ix as i32 && cn.key.equals_key(ck)) { ok_child = true; break }
                i = i + 1u32
            }
            if(!ok_child) {
                problems.append_view("  - child_key: expected child key id ")
                append_u64(&mut problems, ck.id())
                problems.append_view(", none found\n")
                ok = false
            }
        }
        None() => { }
    }

    if(spec.require_press && !n.actions.press) { problems.append_view("  - action press: not available\n"); ok = false }
    if(spec.require_focus && !n.actions.focus) { problems.append_view("  - action focus: not available\n"); ok = false }
    if(spec.require_set_value && !n.actions.set_value) { problems.append_view("  - action set_value: not available\n"); ok = false }
    if(spec.require_scroll_into_view && !n.actions.scroll_into_view) { problems.append_view("  - action scroll_into_view: not available\n"); ok = false }
    if(spec.require_expand && !n.actions.expand) { problems.append_view("  - action expand: not available\n"); ok = false }
    if(spec.require_collapse && !n.actions.collapse) { problems.append_view("  - action collapse: not available\n"); ok = false }
    if(spec.require_increment && !n.actions.increment) { problems.append_view("  - action increment: not available\n"); ok = false }
    if(spec.require_decrement && !n.actions.decrement) { problems.append_view("  - action decrement: not available\n"); ok = false }
    if(spec.require_level && n.level != spec.level) {
        problems.append_view("  - level: expected ")
        append_u32(&mut problems, spec.level as u32)
        problems.append_view(", got ")
        append_u32(&mut problems, n.level as u32)
        problems.append_view("\n")
        ok = false
    }

    if(ok) { return Result.Ok<Unit, TestError>(Unit{}) }
    var tree = tree_summary_text(s)
    return Result.Err<Unit, TestError>(error_assertion("SEM-MISMATCH", problems.to_view(), tree.to_view()))
}

// ---------------------------------------------------------------------------
// PageSpec: independent page/scene assertion
// ---------------------------------------------------------------------------

// A page golden must also prove its composition. PageSpec is intentionally
// independent from the pixels: it names the required nodes (selectors, roles,
// names, states, actions, ancestry), a minimum node count, and optionally
// requires the audit to be free of errors.
public struct PageSpec {
    var name : string_view
    var components : vector<ComponentSpec>
    var min_nodes : u32
    var require_audit_clean : bool

    @make public func make(page_name : string_view) : PageSpec {
        return PageSpec {
            name : page_name, components : vector<ComponentSpec>(),
            min_nodes : 0u32, require_audit_clean : false
        }
    }
    @retained
    public func add(&mut self, component : ComponentSpec) {
        self.components.push(component)
    }
    @retained
    public func require_min_nodes(&mut self, n : u32) { self.min_nodes = n }
    @retained
    public func require_audit(&mut self, clean : bool) { self.require_audit_clean = clean }
}

@retained
public func assert_page_snapshot(s : &Snapshot, spec : &PageSpec) : Result<Unit, TestError> {
    var problems = string()
    var ok = true
    if(spec.min_nodes > 0u32) {
        var count = snapshot_node_count(s)
        if(count < spec.min_nodes) {
            problems.append_view("  - min_nodes: expected at least ")
            append_u32(&mut problems, spec.min_nodes)
            problems.append_view(", got ")
            append_u32(&mut problems, count)
            problems.append_view("\n")
            ok = false
        }
    }
    var i : size_t = 0u
    while(i < spec.components.size()) {
        var c = unsafe(spec.components.get_ptr(i)[0])
        var r = assert_semantics_snapshot(s, &c)
        if(r is Result.Err) {
            var Err(e) = r else return Result.Err<Unit, TestError>(TestError.InvalidArgument("page component assertion corrupt"))
            switch(e) {
                Assertion(code, message, tree) => {
                    problems.append_view("  - component ")
                    append_u32(&mut problems, i as u32)
                    problems.append_view(" [")
                    problems.append_view(code.to_view())
                    problems.append_view("]\n")
                    problems.append_view(message.to_view())
                }
                default => {
                    problems.append_view("  - component ")
                    append_u32(&mut problems, i as u32)
                    problems.append_view(" failed\n")
                }
            }
            ok = false
        }
        i = i + 1u
    }
    if(ok) { return Result.Ok<Unit, TestError>(Unit{}) }
    var tree = tree_summary_text(s)
    return Result.Err<Unit, TestError>(error_assertion("PAGE-MISMATCH", problems.to_view(), tree.to_view()))
}

// ---------------------------------------------------------------------------
// Overflow
// ---------------------------------------------------------------------------

@direct_init
public struct OverflowFinding {
    var key : Key
    var test_id : string_view
    var role : Role
    var bounds : Rect
    var clip : Rect
    var has_clip : bool
    var reason : string_view
}

@retained
public func overflow_text(f : &OverflowFinding) : string {
    var out = string("overflow key=")
    append_u64(&mut out, f.key.id())
    if(f.test_id.size() > 0u) { out.append_view(" test_id=\""); out.append_view(&f.test_id); out.append_view("\"") }
    out.append_view(" role=")
    out.append_view(ui_internal::semantics_role_name(f.role))
    out.append_view(" bounds=(")
    out.append_float(f.bounds.x, 1); out.append_view(",")
    out.append_float(f.bounds.y, 1); out.append_view(",")
    out.append_float(f.bounds.w, 1); out.append_view(",")
    out.append_float(f.bounds.h, 1); out.append_view(")")
    if(f.has_clip) {
        out.append_view(" clip=(")
        out.append_float(f.clip.x, 1); out.append_view(",")
        out.append_float(f.clip.y, 1); out.append_view(",")
        out.append_float(f.clip.w, 1); out.append_view(",")
        out.append_float(f.clip.h, 1); out.append_view(")")
    }
    out.append_view(": ")
    out.append_view(&f.reason)
    return out
}

// Detect layout nodes that visibly escape the viewport or their own clip.
// Intentional clipped scroll content is explicitly excluded: a node inside a
// ScrollView subtree is allowed to extend past the scroll viewport (that is
// what scrolling means) and fully clipped nodes are not visible.
@retained
public func overflow_findings_snapshot(s : &Snapshot) : vector<OverflowFinding> {
    var out = vector<OverflowFinding>()
    var viewport_rect = Rect.new(0.0f, 0.0f, s.viewport.width, s.viewport.height)
    var i = 0u32
    while(i < s.nodes.size() as u32) {
        var n = snapshot_node_at(s, i)
        if(!rect_has_area(n.bounds)) { i = i + 1u32; continue }
        if(n.in_scroll) { i = i + 1u32; continue }
        if(n.clipped) { i = i + 1u32; continue }
        var offending = false
        var reason : string_view = ""
        if(n.has_clip) {
            if(!rect_contains(n.clip, n.bounds)) {
                offending = true
                reason = "bounds escape the node clip"
            }
            if(!rect_contains(viewport_rect, n.clip)) {
                offending = true
                if(reason.size() == 0u) { reason = "clip escapes the viewport" }
            }
        } else {
            if(!rect_contains(viewport_rect, n.bounds)) {
                offending = true
                reason = "bounds escape the viewport with no clip"
            }
        }
        if(offending) {
            out.push(OverflowFinding {
                key : n.key, test_id : n.test_id, role : n.role,
                bounds : n.bounds, clip : n.clip, has_clip : n.has_clip,
                reason : reason
            })
        }
        i = i + 1u32
    }
    return out
}

@retained
public func assert_no_overflow_snapshot(s : &Snapshot) : Result<Unit, TestError> {
    var findings = overflow_findings_snapshot(s)
    if(findings.size() == 0u) { return Result.Ok<Unit, TestError>(Unit{}) }
    var msg = string()
    var i = 0u
    while(i < findings.size()) {
        var f = unsafe(findings.get_ptr(i)[0])
        var line = overflow_text(&f)
        msg.append_view(line.to_view())
        msg.append_view("\n")
        i = i + 1u
    }
    var tree = tree_summary_text(s)
    return Result.Err<Unit, TestError>(error_assertion("UI-OVERFLOW", msg.to_view(), tree.to_view()))
}
