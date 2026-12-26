using namespace std;

var compact_drops : int = 0;
var compact_drop_sum : int = 0;

struct CompactDropCounted {
    var id : int

    @delete
    func delete(&mut self) {
        unsafe {
            compact_drops = compact_drops + 1
            compact_drop_sum = compact_drop_sum + self.id
        }
    }
}

struct CompactPoint {
    var x : int
    var y : int
}

struct CompactWire {
    var a : int
    var b : int
}

func compact_reset_drops() {
    unsafe {
        compact_drops = 0
        compact_drop_sum = 0
    }
}

func compact_expect_invalid_view(env : &mut TestEnv, view : std::string_view) {
    if(VarString.try_from_view(view) is Result.Ok) {
        env.error("invalid UTF-8 accepted by try_from_view")
        return
    }
    var s = VarString.from_view("ok")
    if(s.try_push_view(view)) {
        env.error("invalid UTF-8 accepted by try_push_view")
        return
    }
    if(!s.equals_view(&std::string_view("ok"))) {
        env.error("failed invalid view append mutated the string")
    }
    if(s.try_append(view)) {
        env.error("invalid UTF-8 accepted by try_append")
    }
    if(s.size() != 2u) {
        env.error("string length changed after rejected invalid view")
    }
}

func compact_expect_valid_view(env : &mut TestEnv, view : std::string_view, expected_size : size_t) {
    var parsed = VarString.try_from_view(view)
    if(parsed is Result.Err) {
        env.error("valid UTF-8 boundary sequence rejected")
        return
    }
    var Ok(value) = parsed else unsafe { unreachable }
    if(value.size() != expected_size) {
        env.error("valid UTF-8 boundary sequence size mismatch")
    }
    if(!value.equals_view(&view)) {
        env.error("valid UTF-8 boundary sequence round-trip mismatch")
    }
}

// ---- Layout contract -------------------------------------------------------

@test
public func compact_layout_contract(env : &mut TestEnv) {
    if(sizeof(CompactVec<int>) != 16) {
        env.error("CompactVec<int> must be 16 bytes")
    }
    if(alignof(CompactVec<int>) != 8) {
        env.error("CompactVec<int> must be align 8")
    }
    if(sizeof(CompactVec<u64>) != 16 || alignof(CompactVec<u64>) != 8) {
        env.error("CompactVec<u64> header must stay 16 bytes / align 8")
    }
    if(sizeof(CompactVec<char>) != 16 || alignof(CompactVec<char>) != 8) {
        env.error("CompactVec<char> header must stay 16 bytes / align 8")
    }
    if(sizeof(CompactVec<CompactPoint>) != 16 || alignof(CompactVec<CompactPoint>) != 8) {
        env.error("CompactVec payload must not change header layout")
    }
    if(sizeof(CompactVec<CompactDropCounted>) != 16 || alignof(CompactVec<CompactDropCounted>) != 8) {
        env.error("CompactVec destructor payload must not change header layout")
    }
    if(sizeof(CompactVec<CompactVec<int>>) != 16 || alignof(CompactVec<CompactVec<int>>) != 8) {
        env.error("CompactVec<CompactVec<int>> must stay 16 bytes / align 8")
    }
    if(sizeof(VarString) != 16 || alignof(VarString) != 8) {
        env.error("VarString must be 16 bytes / align 8")
    }

    // Existing std container layouts are frozen and unchanged by this task.
    if(sizeof(vector<int>) != 24 || alignof(vector<int>) != 8) {
        env.error("std::vector<int> must remain 24 bytes / align 8")
    }
    if(sizeof(std::string) != 32 || alignof(std::string) != 8) {
        env.error("std::string must remain 32 bytes / align 8")
    }
    if(sizeof(CompactVec<int>) >= sizeof(vector<int>)) {
        env.error("CompactVec header must be smaller than vector header")
    }
    if(sizeof(VarString) >= sizeof(std::string)) {
        env.error("VarString header must be smaller than string header")
    }
}

// ---- CompactVec basic parity -----------------------------------------------

@test
public func compact_vec_basic_parity(env : &mut TestEnv) {
    var v = CompactVec<int>()
    if(!v.is_empty() || !v.empty() || v.size() != 0u || v.len() != 0u || v.capacity() != 0u) {
        env.error("fresh CompactVec state")
    }
    if(v.get(0u) is Option.Some) {
        env.error("empty CompactVec get must be None")
    }
    if(v.get_copy(0u) is Option.Some) {
        env.error("empty CompactVec get_copy must be None")
    }
    if(v.get_mut(0u) is compact_mut.Present) {
        env.error("empty CompactVec get_mut must be Absent")
    }
    if(v.pop() is Option.Some) {
        env.error("empty CompactVec pop must be None")
    }

    var reserved = CompactVec<int>.with_capacity(8u)
    if(reserved.capacity() < 8u || !reserved.is_empty()) {
        env.error("CompactVec with_capacity")
    }
    var zero_cap = CompactVec<int>.try_with_capacity(0u)
    if(zero_cap is Result.Err) {
        env.error("try_with_capacity(0) must succeed")
    }

    // Push many values and mirror against std::vector.
    var mirror = vector<int>()
    for(var i : int = 0; i < 300; i++) {
        v.push(i)
        mirror.push(i)
        if(v.size() != (mirror.size())) {
            env.error("CompactVec push size parity")
            return
        }
    }
    if(v.size() != 300u || v.capacity() < 300u) {
        env.error("CompactVec growth size/capacity")
    }
    for(var i : size_t = 0u; i < 300u; i++) {
        var got = v.get(i)
        if(got is Option.None) { env.error("CompactVec get in range"); return }
        var Some(gv) = got else unsafe { unreachable }
        if(*gv != mirror.at(i)) {
            env.error("CompactVec push parity mismatch")
            return
        }
        if(v.get_copy(i) is Option.None) {
            env.error("CompactVec get_copy in range")
            return
        }
    }
    if(v.get(300u) is Option.Some || v.get_mut(300u) is compact_mut.Present) {
        env.error("CompactVec out-of-bounds get/get_mut")
    }
    if(!v.try_set(0u, 1000) || v.at(0u) != 1000) {
        env.error("CompactVec try_set in range")
    }
    if(v.try_set(300u, 7)) {
        env.error("CompactVec try_set out of range must fail")
    }

    // Keep the std::vector mirror in sync with the direct writes above.
    mirror.set(0u, 1000)
    mirror.set(5u, 555)
    mirror.set(10u, 777)

    // Direct-reference mutable accessor retains mutability/exclusivity.
    var gm = v.get_mut(5u)
    if(gm is compact_mut.Absent) { env.error("CompactVec get_mut in range"); return }
    if(!gm.is_present() || gm.is_absent()) {
        env.error("compact_mut predicates")
    }
    var Present(mp) = gm else unsafe { unreachable }
    *mp = 555
    if(v.at(5u) != 555) {
        env.error("CompactVec get_mut write")
    }

    // set replaces the old element and keeps size stable.
    v.set(10u, 777)
    if(v.size() != 300u || v.at(10u) != 777) {
        env.error("CompactVec set")
    }

    // insert at front/middle/end and remove symmetric positions.
    v.insert(0u, -1)
    if(v.size() != 301u || v.at(0u) != -1 || v.at(1u) != 1000 || v.at(11u) != 777) {
        env.error("CompactVec insert front parity")
        return
    }
    v.insert(150u, -2)
    if(v.size() != 302u || v.at(150u) != -2 || v.at(151u) != mirror.at(149u)) {
        env.error("CompactVec insert middle parity")
        return
    }
    v.insert(v.size(), -3)
    if(v.size() != 303u || v.at(302u) != -3 || v.at(301u) != mirror.at(299u)) {
        env.error("CompactVec insert end parity")
        return
    }
    v.remove(v.size() - 1u)
    v.remove(150u)
    v.remove(0u)
    if(v.size() != mirror.size()) {
        env.error("CompactVec remove size parity")
    }
    for(var i : size_t = 0u; i < v.size(); i++) {
        if(v.at(i) != mirror.at(i)) {
            env.error("CompactVec insert/remove parity")
            return
        }
    }

    // pop compares against std::vector::pop for a prefix of elements.
    for(var i : int = 0; i < 40; i++) {
        var popped = v.pop()
        if(popped is Option.None) { env.error("CompactVec pop in range"); return }
        var Some(pv) = popped else unsafe { unreachable }
        if(pv != mirror.at(mirror.size() - 1u)) {
            env.error("CompactVec pop parity")
            return
        }
        mirror.pop()
    }
    if(v.size() != mirror.size()) {
        env.error("CompactVec pop size parity")
    }

    // Span / to_view adapters expose the same live elements.
    var span_view = v.as_span()
    if(span_view.size() != v.size()) {
        env.error("CompactVec as_span size")
    }
    var sgot = span_view.get(0u)
    if(sgot is Option.None) { env.error("CompactVec as_span get"); return }
    var Some(sv) = sgot else unsafe { unreachable }
    if(*sv != mirror.at(0u)) {
        env.error("CompactVec as_span value")
    }
    if(v.to_view().size() != v.size()) {
        env.error("CompactVec to_view size")
    }
    var mspan = v.as_mut_span()
    mspan.set(0u, 4321)
    if(v.at(0u) != 4321) {
        env.error("CompactVec as_mut_span write")
    }

    // Reserve/shrink/clear/reuse.
    var before_cap = v.capacity()
    v.reserve(1024u)
    if(v.capacity() < 1024u || v.size() != mirror.size()) {
        env.error("CompactVec reserve")
    }
    v.push_back(99)
    if(v.at(v.size() - 1u) != 99) {
        env.error("CompactVec push_back")
    }
    v.pop_back()
    if(v.size() != mirror.size()) {
        env.error("CompactVec pop_back size")
    }
    v.shrink_to_fit()
    if(v.capacity() != v.size() || v.at(0u) != 4321) {
        env.error("CompactVec shrink_to_fit")
    }
    var cap_before_clear = v.capacity()
    v.clear()
    if(!v.is_empty() || v.size() != 0u) {
        env.error("CompactVec clear emptiness")
    }
    if(v.capacity() != cap_before_clear) {
        env.error("CompactVec clear retains capacity")
    }
    v.push(42)
    if(v.size() != 1u || v.at(0u) != 42) {
        env.error("CompactVec reuse after clear")
    }
    v.clear()
    v.shrink_to_fit()
    if(v.capacity() != 0u || !v.is_empty()) {
        env.error("CompactVec empty shrink_to_fit")
    }
    if(before_cap == 0u) {
        env.error("CompactVec grew from zero capacity")
    }

    // Clone parity via core::ops::Clone.
    var src = CompactVec<int>()
    src.push(3)
    src.push(4)
    var cloned = src.clone()
    cloned.push(5)
    if(src.size() != 2u || cloned.size() != 3u || cloned.at(2u) != 5) {
        env.error("CompactVec clone independence")
    }
}

// ---- Nested / aggregate element types --------------------------------------

@test
public func compact_vec_nested_and_aggregate(env : &mut TestEnv) {
    var points = CompactVec<CompactPoint>()
    points.push(CompactPoint { x : 1, y : 2 })
    points.push(CompactPoint { x : 3, y : 4 })
    var first = points.get(0u)
    if(first is Option.None) { env.error("CompactPoint get"); return }
    var Some(fp) = first else unsafe { unreachable }
    if(fp.x != 1 || fp.y != 2) {
        env.error("CompactPoint access")
    }
    var gm = points.get_mut(1u)
    if(gm is compact_mut.Absent) { env.error("CompactPoint get_mut"); return }
    var Present(pm) = gm else unsafe { unreachable }
    pm.x = 30
    pm.y = 40
    if(points.at_ref(1u).x != 30 || points.at_ref(1u).y != 40) {
        env.error("CompactPoint get_mut write")
    }

    var grid = CompactVec<CompactVec<int>>()
    var row0 = CompactVec<int>()
    row0.push(1)
    row0.push(2)
    var row1 = CompactVec<int>()
    row1.push(3)
    row1.push(4)
    row1.push(5)
    grid.push(row0)
    grid.push(row1)
    if(grid.size() != 2u || grid.at_ref(0u).size() != 2u || grid.at_ref(1u).size() != 3u) {
        env.error("nested CompactVec dimensions")
    }
    var r0 = grid.get(0u)
    if(r0 is Option.None) { env.error("nested CompactVec get"); return }
    var Some(r0ref) = r0 else unsafe { unreachable }
    if(r0ref.at(1u) != 2) {
        env.error("nested CompactVec value")
    }
    var rgm = grid.get_mut(1u)
    if(rgm is compact_mut.Absent) { env.error("nested CompactVec get_mut"); return }
    var Present(rm) = rgm else unsafe { unreachable }
    rm.push(6)
    if(grid.at_ref(1u).size() != 4u || grid.at_ref(1u).at(3u) != 6) {
        env.error("nested CompactVec inner mutation")
    }
    var deep = grid.clone()
    deep.at_mut(0u).set(0u, 11)
    if(grid.at_ref(0u).at(0u) != 1 || deep.at_ref(0u).at(0u) != 11) {
        env.error("nested CompactVec clone independence")
    }
}

// ---- CompactVec destructor exactness ---------------------------------------

@test
public func compact_vec_destructors_exact_once(env : &mut TestEnv) {
    // Scope drop.
    compact_reset_drops()
    {
        var v = CompactVec<CompactDropCounted>()
        v.push(CompactDropCounted { id : 1 })
        v.push(CompactDropCounted { id : 2 })
        v.push(CompactDropCounted { id : 3 })
        if(unsafe(compact_drops) != 0) {
            env.error("CompactVec push must not drop moved elements")
        }
    }
    if(unsafe(compact_drops) != 3 || unsafe(compact_drop_sum) != 6) {
        env.error("CompactVec scope drop exact-once")
    }

    // clear then reuse.
    compact_reset_drops()
    {
        var v = CompactVec<CompactDropCounted>()
        v.push(CompactDropCounted { id : 10 })
        v.push(CompactDropCounted { id : 20 })
        v.clear()
        if(unsafe(compact_drops) != 2 || unsafe(compact_drop_sum) != 30) {
            env.error("CompactVec clear drops exactly live elements")
        }
        if(!v.is_empty() || v.size() != 0u) {
            env.error("CompactVec clear length")
        }
        v.push(CompactDropCounted { id : 5 })
    }
    if(unsafe(compact_drops) != 3 || unsafe(compact_drop_sum) != 35) {
        env.error("CompactVec clear/reuse drop parity")
    }

    // set replaces and drops the old element exactly once.
    compact_reset_drops()
    {
        var v = CompactVec<CompactDropCounted>()
        v.push(CompactDropCounted { id : 7 })
        v.set(0u, CompactDropCounted { id : 8 })
        if(unsafe(compact_drops) != 1 || unsafe(compact_drop_sum) != 7) {
            env.error("CompactVec set must drop old value once")
        }
        if(v.at_ref(0u).id != 8) {
            env.error("CompactVec set new value")
        }
    }
    if(unsafe(compact_drops) != 2 || unsafe(compact_drop_sum) != 15) {
        env.error("CompactVec set final drop parity")
    }

    // remove / insert / remove_last.
    compact_reset_drops()
    {
        var v = CompactVec<CompactDropCounted>()
        v.push(CompactDropCounted { id : 1 })
        v.push(CompactDropCounted { id : 2 })
        v.push(CompactDropCounted { id : 3 })
        v.remove(1u)
        if(unsafe(compact_drops) != 1 || unsafe(compact_drop_sum) != 2) {
            env.error("CompactVec remove drops removed element once")
        }
        if(v.size() != 2u || v.at_ref(0u).id != 1 || v.at_ref(1u).id != 3) {
            env.error("CompactVec remove shift")
        }
        v.insert(1u, CompactDropCounted { id : 9 })
        if(unsafe(compact_drops) != 1 || v.size() != 3u) {
            env.error("CompactVec insert moves without dropping")
        }
        if(v.at_ref(0u).id != 1 || v.at_ref(1u).id != 9 || v.at_ref(2u).id != 3) {
            env.error("CompactVec insert contents")
        }
        v.remove_last()
        if(unsafe(compact_drops) != 2 || unsafe(compact_drop_sum) != 5) {
            env.error("CompactVec remove_last drop")
        }
        if(v.size() != 2u) {
            env.error("CompactVec remove_last size")
        }
    }
    if(unsafe(compact_drops) != 4 || unsafe(compact_drop_sum) != 15) {
        env.error("CompactVec remove/insert/reuse drop parity")
    }

    // Growth/reserve preserve values without drops or copies.
    compact_reset_drops()
    {
        var v = CompactVec<CompactDropCounted>()
        var i : int = 0
        while(i < 100) {
            v.push(CompactDropCounted { id : i + 1 })
            i = i + 1
        }
        if(unsafe(compact_drops) != 0) {
            env.error("CompactVec growth dropped a live element")
        }
        v.reserve(512u)
        if(unsafe(compact_drops) != 0) {
            env.error("CompactVec reserve dropped a live element")
        }
        v.shrink_to_fit()
        if(unsafe(compact_drops) != 0) {
            env.error("CompactVec shrink dropped a live element")
        }
        if(v.size() != 100u || v.at_ref(0u).id != 1 || v.at_ref(99u).id != 100) {
            env.error("CompactVec growth content preservation")
        }
    }
    if(unsafe(compact_drops) != 100 || unsafe(compact_drop_sum) != 5050) {
        env.error("CompactVec growth drop parity")
    }

    // pop transfers ownership to the returned Option.
    compact_reset_drops()
    {
        var v = CompactVec<CompactDropCounted>()
        v.push(CompactDropCounted { id : 4 })
        v.push(CompactDropCounted { id : 5 })
        var popped = v.pop()
        if(popped is Option.None) {
            env.error("CompactVec destructor pop returned None")
        }
        if(unsafe(compact_drops) != 0) {
            env.error("CompactVec pop must not drop moved value")
        }
        if(v.size() != 1u) {
            env.error("CompactVec pop decrements size")
        }
    }
    if(unsafe(compact_drops) != 2 || unsafe(compact_drop_sum) != 9) {
        env.error("CompactVec pop final drop parity")
    }

    // release drops live elements immediately and allows reuse.
    compact_reset_drops()
    {
        var v = CompactVec<CompactDropCounted>()
        v.push(CompactDropCounted { id : 11 })
        v.push(CompactDropCounted { id : 12 })
        v.release()
        if(unsafe(compact_drops) != 2 || unsafe(compact_drop_sum) != 23) {
            env.error("CompactVec release drop parity")
        }
        if(!v.is_empty() || v.capacity() != 0u) {
            env.error("CompactVec release reset state")
        }
        v.push(CompactDropCounted { id : 13 })
        if(v.size() != 1u) {
            env.error("CompactVec reuse after release")
        }
    }
    if(unsafe(compact_drops) != 3 || unsafe(compact_drop_sum) != 36) {
        env.error("CompactVec release/reuse final drops")
    }

    // Nested element destructors recurse exactly once.
    compact_reset_drops()
    {
        var outer = CompactVec<CompactVec<CompactDropCounted>>()
        var inner = CompactVec<CompactDropCounted>()
        inner.push(CompactDropCounted { id : 100 })
        inner.push(CompactDropCounted { id : 200 })
        outer.push(inner)
        if(unsafe(compact_drops) != 0) {
            env.error("nested CompactVec push dropped element early")
        }
        outer.clear()
        if(unsafe(compact_drops) != 2 || unsafe(compact_drop_sum) != 300) {
            env.error("nested CompactVec clear drops inner elements")
        }
    }
    if(unsafe(compact_drops) != 2 || unsafe(compact_drop_sum) != 300) {
        env.error("nested CompactVec final drops")
    }

    compact_reset_drops()
    {
        var outer = CompactVec<CompactVec<CompactDropCounted>>()
        var inner = CompactVec<CompactDropCounted>()
        inner.push(CompactDropCounted { id : 7 })
        outer.push(inner)
    }
    if(unsafe(compact_drops) != 1 || unsafe(compact_drop_sum) != 7) {
        env.error("nested CompactVec scope drop recursion")
    }
}

// ---- Capacity / overflow / alignment boundary checks -----------------------

@test
public func compact_vec_capacity_limits(env : &mut TestEnv) {
    var over : size_t = (0xFFFFFFFFu64 as size_t) + 1u64
    var empty = CompactVec<int>()
    if(empty.try_reserve(over)) {
        env.error("CompactVec try_reserve must reject capacity > u32::MAX")
    }
    if(empty.capacity() != 0u || !empty.is_empty()) {
        env.error("CompactVec failed try_reserve mutated state")
    }
    if(CompactVec<int>.try_with_capacity(over) is Result.Ok) {
        env.error("CompactVec try_with_capacity must reject capacity > u32::MAX")
    }

    var v = CompactVec<int>.with_capacity(4u)
    v.push(10)
    if(v.try_reserve(over)) {
        env.error("CompactVec try_reserve on non-empty must fail without mutation")
    }
    if(v.size() != 1u || v.at(0u) != 10) {
        env.error("CompactVec failed try_reserve preserved contents")
    }

    // try_push succeeds normally and capacity grows within the u32 bound.
    if(!v.try_push(20) || v.size() != 2u || v.at(1u) != 20) {
        env.error("CompactVec try_push happy path")
    }

    // Empty shrink/clear/has operations are safe.
    var z = CompactVec<int>()
    z.clear()
    z.shrink_to_fit()
    if(!z.is_empty() || z.capacity() != 0u) {
        env.error("CompactVec empty clear/shrink")
    }
}

// ---- VarString UTF-8 / parity ----------------------------------------------

@test
public func varstring_utf8_roundtrip_and_parity(env : &mut TestEnv) {
    var empty = VarString()
    if(!empty.is_empty() || !empty.empty() || empty.size() != 0u || empty.len() != 0u || empty.byte_len() != 0u) {
        env.error("fresh VarString state")
    }
    if(empty.capacity() != 0u || empty.get(0u) is Option.Some) {
        env.error("fresh VarString capacity/index")
    }
    if(empty.data() == null) {
        env.error("VarString data() must be non-null (empty literal)")
    }

    var text = std::string_view("héllo 水 😀")
    var s = VarString.from_view(text)
    if(s.size() != 15u || s.len() != 15u || s.byte_len() != 15u || s.is_empty()) {
        env.error("VarString UTF-8 byte length")
    }
    if(s.capacity() < 15u) {
        env.error("VarString capacity covers length")
    }
    if(s.get(0u) is Option.None || s.at(0u) != 'h') {
        env.error("VarString first byte")
    }
    if(s.get(s.size()) is Option.Some) {
        env.error("VarString get out of range must be None")
    }
    if(!s.equals_view(&std::string_view("héllo 水 😀"))) {
        env.error("VarString equals_view UTF-8")
    }
    if(!s.starts_with(&std::string_view("hé")) || s.starts_with(&std::string_view("zz"))) {
        env.error("VarString starts_with")
    }

    // Round-trip through std::string and std::string_view.
    var std_copy = s.to_string()
    if(std_copy.size() != s.size()) {
        env.error("VarString to_string length parity")
    }
    var from_std = VarString.from_view(std_copy.to_view())
    if(!from_std.equals(&s)) {
        env.error("VarString to_string/from_view round-trip")
    }
    var from_string_obj = VarString.from_string(&std_copy)
    if(!from_string_obj.equals(&s) || from_string_obj.size() != 15u) {
        env.error("VarString from_string parity")
    }
    var view_obj = s.to_view()
    if(!view_obj.equals(&std_copy.to_view())) {
        env.error("VarString to_view/string_view parity")
    }
    if(s.as_view().size() != s.size()) {
        env.error("VarString as_view size")
    }
    var as_str_val = s.as_str()
    if(as_str_val.size() != s.size()) {
        env.error("VarString as_str size")
    }
    var from_str_val = VarString.from_str(&as_str_val)
    if(!from_str_val.equals(&s)) {
        env.error("VarString from_str/as_str round-trip")
    }
    if(s.as_bytes().size() != s.size()) {
        env.error("VarString as_bytes size")
    }

    // Append APIs build the same bytes and preserve UTF-8 boundaries.
    var built = VarString.from_view("ab")
    built.push_view(std::string_view("cd"))
    built.push_str(std::string_view("é"))
    built.append(std::string_view("水"))
    built.push_char('!')
    if(!built.try_push_codepoint(0x1F600u32)) {
        env.error("VarString try_push_codepoint emoji")
    }
    built.append_codepoint(0x41u32)
    if(built.size() != 15u) {
        env.error("VarString append byte count")
    }
    if(!built.equals_view(&std::string_view("abcdé水!😀A"))) {
        env.error("VarString append parity")
    }
    var char_ok = built.try_push_char('Z')
    if(!char_ok || built.at(built.size() - 1u) != 'Z') {
        env.error("VarString try_push_char ASCII")
    }

    // Reserve / shrink / clone / clear / reuse.
    var before_cap = built.capacity()
    built.reserve(128u)
    if(built.capacity() < 128u || built.size() != 16u) {
        env.error("VarString reserve")
    }
    if(!built.equals_view(&std::string_view("abcdé水!😀AZ"))) {
        env.error("VarString reserve content preservation")
    }
    built.shrink_to_fit()
    if(built.capacity() != built.size() || built.at(0u) != 'a') {
        env.error("VarString shrink_to_fit")
    }
    if(built.capacity() > before_cap + 128u) {
        env.error("VarString capacity sanity")
    }
    var clone = built.clone()
    clone.append(std::string_view("!"))
    if(built.size() != 16u || clone.size() != 17u || !built.equals_view(&std::string_view("abcdé水!😀AZ"))) {
        env.error("VarString clone independence")
    }
    var kept_cap = built.capacity()
    built.clear()
    if(!built.is_empty() || built.size() != 0u || built.capacity() != kept_cap) {
        env.error("VarString clear retains capacity")
    }
    built.append(std::string_view("reuse"))
    if(!built.equals_view(&std::string_view("reuse")) || built.size() != 5u) {
        env.error("VarString reuse after clear")
    }
    built.clear()
    built.shrink_to_fit()
    if(built.capacity() != 0u || !built.is_empty()) {
        env.error("VarString empty shrink_to_fit")
    }

    // Embedded NUL bytes are preserved and tracked by explicit length.
    var nul = VarString.from_view("a")
    nul.push_char('\0')
    nul.push_view(std::string_view("b"))
    if(nul.size() != 3u || nul.get(1u) is Option.None) {
        env.error("VarString embedded NUL length")
    }
    var nul_view = nul.to_view()
    if(nul_view.size() != 3u || nul_view.at(1u) != '\0' || nul_view.at(2u) != 'b') {
        env.error("VarString embedded NUL view")
    }
    var nul_std = nul.to_string()
    if(nul_std.size() != 3u || nul_std.to_view().at(1u) != '\0') {
        env.error("VarString embedded NUL to_string")
    }
    var nul_back = VarString.from_string(&nul_std)
    if(nul_back.size() != 3u || !nul_back.equals(&nul)) {
        env.error("VarString embedded NUL round-trip")
    }

    // Capacity overflow rejection leaves the string unchanged.
    var over : size_t = (0xFFFFFFFEu64 as size_t) + 2u64
    if(nul.try_reserve(over)) {
        env.error("VarString try_reserve must reject capacity above limit")
    }
    var nul_after = nul.to_view()
    if(nul.size() != 3u || nul_after.size() != 3u || nul_after.at(0u) != 'a' || nul_after.at(1u) != '\0' || nul_after.at(2u) != 'b') {
        env.error("VarString failed try_reserve mutated content")
    }
}

// ---- VarString invalid UTF-8 / truncation boundaries -----------------------

@test
public func varstring_invalid_utf8_rejection(env : &mut TestEnv) {
    var invalid_ff : [1]char = [0xFF as char]
    compact_expect_invalid_view(env, unsafe(std::string_view(&raw mut invalid_ff[0], 1u)))
    var lone_cont : [1]char = [0x80 as char]
    compact_expect_invalid_view(env, unsafe(std::string_view(&raw mut lone_cont[0], 1u)))
    var trunc2 : [1]char = [0xC3 as char]
    compact_expect_invalid_view(env, unsafe(std::string_view(&raw mut trunc2[0], 1u)))
    var bad_cont2 : [2]char = [0xC3 as char, 0x28 as char]
    compact_expect_invalid_view(env, unsafe(std::string_view(&raw mut bad_cont2[0], 2u)))
    var overlong2 : [2]char = [0xC0 as char, 0xAF as char]
    compact_expect_invalid_view(env, unsafe(std::string_view(&raw mut overlong2[0], 2u)))
    var trunc3 : [2]char = [0xE2 as char, 0x82 as char]
    compact_expect_invalid_view(env, unsafe(std::string_view(&raw mut trunc3[0], 2u)))
    var overlong3 : [3]char = [0xE0 as char, 0x80 as char, 0xAF as char]
    compact_expect_invalid_view(env, unsafe(std::string_view(&raw mut overlong3[0], 3u)))
    var surrogate : [3]char = [0xED as char, 0xA0 as char, 0x80 as char]
    compact_expect_invalid_view(env, unsafe(std::string_view(&raw mut surrogate[0], 3u)))
    var surrogate2 : [3]char = [0xED as char, 0xBF as char, 0xBF as char]
    compact_expect_invalid_view(env, unsafe(std::string_view(&raw mut surrogate2[0], 3u)))
    var trunc4 : [3]char = [0xF0 as char, 0x9F as char, 0x98 as char]
    compact_expect_invalid_view(env, unsafe(std::string_view(&raw mut trunc4[0], 3u)))
    var too_high : [4]char = [0xF4 as char, 0x90 as char, 0x80 as char, 0x80 as char]
    compact_expect_invalid_view(env, unsafe(std::string_view(&raw mut too_high[0], 4u)))
    var above_max_lead : [4]char = [0xF5 as char, 0x80 as char, 0x80 as char, 0x80 as char]
    compact_expect_invalid_view(env, unsafe(std::string_view(&raw mut above_max_lead[0], 4u)))

    // Valid UTF-8 boundary sequences are accepted and round-trip.
    var min2 : [2]char = [0xC2 as char, 0x80 as char]
    compact_expect_valid_view(env, unsafe(std::string_view(&raw mut min2[0], 2u)), 2u)
    var max2 : [2]char = [0xDF as char, 0xBF as char]
    compact_expect_valid_view(env, unsafe(std::string_view(&raw mut max2[0], 2u)), 2u)
    var min3 : [3]char = [0xE0 as char, 0xA0 as char, 0x80 as char]
    compact_expect_valid_view(env, unsafe(std::string_view(&raw mut min3[0], 3u)), 3u)
    var max_before_surrogate : [3]char = [0xED as char, 0x9F as char, 0xBF as char]
    compact_expect_valid_view(env, unsafe(std::string_view(&raw mut max_before_surrogate[0], 3u)), 3u)
    var after_surrogate : [3]char = [0xEE as char, 0x80 as char, 0x80 as char]
    compact_expect_valid_view(env, unsafe(std::string_view(&raw mut after_surrogate[0], 3u)), 3u)
    var min4 : [4]char = [0xF0 as char, 0x90 as char, 0x80 as char, 0x80 as char]
    compact_expect_valid_view(env, unsafe(std::string_view(&raw mut min4[0], 4u)), 4u)
    var max4 : [4]char = [0xF4 as char, 0x8F as char, 0xBF as char, 0xBF as char]
    compact_expect_valid_view(env, unsafe(std::string_view(&raw mut max4[0], 4u)), 4u)

    // Single-byte push rejects non-ASCII standalone bytes.
    var one = VarString.from_view("ok")
    if(one.try_push_char(0xFF as char)) {
        env.error("VarString try_push_char accepted 0xFF")
    }
    if(one.try_push_char(0xC3 as char)) {
        env.error("VarString try_push_char accepted UTF-8 lead byte")
    }
    if(one.size() != 2u || !one.equals_view(&std::string_view("ok"))) {
        env.error("VarString rejected push_char mutated string")
    }
    if(!one.try_push_char('!') || one.at(2u) != '!') {
        env.error("VarString try_push_char ASCII after rejection")
    }

    // Codepoint encoding boundaries and invalid scalar rejection.
    var cp = VarString()
    var bad_d800 : u32 = 0xD800u32
    var bad_dfff : u32 = 0xDFFFu32
    var bad_110000 : u32 = 0x110000u32
    var bad_max : u32 = 0xFFFFFFFFu32
    if(cp.try_push_codepoint(bad_d800)) { env.error("surrogate D800 accepted") }
    if(cp.try_push_codepoint(bad_dfff)) { env.error("surrogate DFFF accepted") }
    if(cp.try_push_codepoint(bad_110000)) { env.error("codepoint >10FFFF accepted") }
    if(cp.try_push_codepoint(bad_max)) { env.error("codepoint u32::MAX accepted") }
    if(!cp.is_empty()) { env.error("invalid codepoint mutated string") }
    if(!cp.try_push_codepoint(0x7Fu32) || cp.size() != 1u) { env.error("U+007F encoding") }
    if(!cp.try_push_codepoint(0x80u32) || cp.size() != 3u) { env.error("U+0080 encoding") }
    if(!cp.try_push_codepoint(0x7FFu32) || cp.size() != 5u) { env.error("U+07FF encoding") }
    if(!cp.try_push_codepoint(0x800u32) || cp.size() != 8u) { env.error("U+0800 encoding") }
    if(!cp.try_push_codepoint(0xFFFFu32) || cp.size() != 11u) { env.error("U+FFFF encoding") }
    if(!cp.try_push_codepoint(0x10000u32) || cp.size() != 15u) { env.error("U+10000 encoding") }
    if(!cp.try_push_codepoint(0x10FFFFu32) || cp.size() != 19u) { env.error("U+10FFFF encoding") }
    var cp_std = cp.to_string()
    if(cp_std.size() != cp.size()) {
        env.error("codepoint encoded bytes invalid UTF-8 per std::string length")
    }
    var cp_parsed = std::str.make_view(cp.to_view())
    if(cp_parsed.size() != cp.size()) {
        env.error("codepoint encoded bytes must validate as std::str")
    }
}
