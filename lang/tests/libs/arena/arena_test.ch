using namespace std;

var arena_drops : int = 0;
var arena_drop_sum : int = 0;

struct ArenaDropCounted {
    var id : int

    @delete
    func delete(&mut self) {
        unsafe {
            arena_drops = arena_drops + 1
            arena_drop_sum = arena_drop_sum + self.id
        }
    }
}

// ---- Layout / token surface ------------------------------------------------

@test
func arena_handle_layout_and_token_api(env : &mut TestEnv) {
    if(sizeof(Handle<int>) != 8 || alignof(Handle<int>) != 4) {
        env.error("Handle<int> must be 8 bytes / align 4")
    }
    if(sizeof(Handle<ArenaDropCounted>) != 8 || alignof(Handle<ArenaDropCounted>) != 4) {
        env.error("Handle<T> layout must not depend on payload size/alignment")
    }
    if(sizeof(ArenaIndex) != 8 || alignof(ArenaIndex) != 4) {
        env.error("ArenaIndex must be 8 bytes / align 4")
    }
    var h = Handle<int>.from_parts(3u32, 7u32)
    if(h.index() != 3u32 || h.generation() != 7u32) {
        env.error("Handle accessors")
    }
    var h_copy = h
    if(h_copy.index() != h.index() || h_copy.generation() != h.generation()) {
        env.error("Handle is Copy")
    }
    var idx = ArenaIndex.from_parts(5u32, 9u32)
    if(idx.index() != 5u32 || idx.epoch() != 9u32) {
        env.error("ArenaIndex accessors")
    }
    var idx_copy = idx
    if(idx_copy.index() != idx.index() || idx_copy.epoch() != idx.epoch()) {
        env.error("ArenaIndex is Copy")
    }
}

// ---- GenArena positive / stale semantics -----------------------------------

@test
func arena_gen_insert_get_remove_reuse(env : &mut TestEnv) {
    var a = GenArena<int>()
    if(!a.is_empty() || a.len() != 0u || a.slot_count() != 0u) {
        env.error("fresh GenArena must be empty")
    }
    var cap_a = GenArena<int>.with_capacity(8u)
    if(cap_a.capacity() < 8u) {
        env.error("with_capacity reserves storage")
    }

    var h0 = a.insert(10)
    var h1 = a.insert(20)
    var h2 = a.insert(30)
    if(a.len() != 3u || a.is_empty() || a.slot_count() != 3u) {
        env.error("GenArena insert len/slot_count")
    }
    if(h0.index() != 0u || h1.index() != 1u || h2.index() != 2u) {
        env.error("GenArena sequential fresh indices")
    }
    if(h0.generation() != 1u32 || h1.generation() != 1u32) {
        env.error("GenArena fresh generation is 1")
    }
    if(!a.contains(h0) || a.contains(Handle<int>.from_parts(99u32, 1u32))) {
        env.error("GenArena contains")
    }

    var g0 = a.get(h0)
    if(g0 is Option.None) { env.error("get live h0"); return }
    var Some(v0) = g0 else unsafe { unreachable }
    if(*v0 != 10) { env.error("get live h0 value") }
    if(a.get(Handle<int>.from_parts(0u32, 2u32)) is Option.Some) {
        env.error("wrong generation returns None")
    }

    var gm0 = a.get_mut(h0)
    if(gm0 is arena_mut.Absent) { env.error("get_mut live h0"); return }
    if(!gm0.is_present() || gm0.is_absent()) { env.error("arena_mut predicates") }
    var Present(mv0) = gm0 else unsafe { unreachable }
    *mv0 = 11
    var g0b = a.get(h0)
    var Some(v0b) = g0b else unsafe { unreachable }
    if(*v0b != 11) { env.error("get_mut write") }

    var removed1 = a.remove(h1)
    if(removed1 is Option.None) { env.error("remove live h1"); return }
    var Some(rv1) = removed1 else unsafe { unreachable }
    if(rv1 != 20) { env.error("remove returned wrong value") }
    if(a.len() != 2u) { env.error("remove decrements len") }
    if(a.contains(h1) || a.get(h1) is Option.Some) { env.error("removed handle stale") }
    if(a.remove(h1) is Option.Some) { env.error("double remove returns None") }

    // Reuse the freed slot: same index, advanced generation, old handle stale.
    var h3 = a.insert(40)
    if(h3.index() != h1.index()) { env.error("insert reuses free slot") }
    if(h3.generation() <= h1.generation()) { env.error("reuse advances generation") }
    if(a.slot_count() != 3u || a.len() != 3u) { env.error("reuse keeps slot_count") }
    if(a.get(h1) is Option.Some) { env.error("pre-reuse handle stays stale") }
    if(a.remove(h1) is Option.Some) { env.error("stale remove after reuse returns None") }
    var g3 = a.get(h3)
    var Some(v3) = g3 else unsafe { unreachable }
    if(*v3 != 40) { env.error("reused slot value") }

    a.clear()
    if(a.len() != 0u || !a.is_empty()) { env.error("clear empties live count") }
    if(a.get(h0) is Option.Some || a.get(h2) is Option.Some || a.get(h3) is Option.Some) {
        env.error("clear invalidates all old handles")
    }
    var h4 = a.insert(50)
    var g4 = a.get(h4)
    if(g4 is Option.None) { env.error("insert after clear works") }
    if(h4.generation() == h3.generation() && h4.index() == h3.index()) {
        env.error("insert after clear cannot alias old handle")
    }
    a.reset()
    if(a.get(h4) is Option.Some || a.len() != 0u) {
        env.error("GenArena reset invalidates handles")
    }
}

@test
func arena_gen_disjoint_mut(env : &mut TestEnv) {
    var a = GenArena<int>()
    var h0 = a.insert(1)
    var h1 = a.insert(2)
    var h2 = a.insert(3)

    var d0 = a.get_disjoint_mut(h0, h2)
    if(d0 is mut_pair.Absent) { env.error("get_disjoint_mut forward"); return }
    if(!d0.is_present() || d0.is_absent()) { env.error("mut_pair predicates") }
    var Present(fa, fb) = d0 else unsafe { unreachable }
    *fa = 10
    *fb = 30

    var d1 = a.get_disjoint_mut(h2, h1)
    if(d1 is mut_pair.Absent) { env.error("get_disjoint_mut reverse"); return }
    var Present(ra, rb) = d1 else unsafe { unreachable }
    *ra = 300
    *rb = 200

    var g0 = a.get(h0)
    var Some(v0) = g0 else unsafe { unreachable }
    var g1 = a.get(h1)
    var Some(v1) = g1 else unsafe { unreachable }
    var g2 = a.get(h2)
    var Some(v2) = g2 else unsafe { unreachable }
    if(*v0 != 10 || *v1 != 200 || *v2 != 300) {
        env.error("get_disjoint_mut writes")
    }

    if(a.get_disjoint_mut(h0, h0) is mut_pair.Present) {
        env.error("same handle must be Absent")
    }
    if(a.get_disjoint_mut(h0, h0).is_present()) {
        env.error("same handle predicate")
    }
    if(a.get_disjoint_mut(h0, Handle<int>.from_parts(99u32, 1u32)) is mut_pair.Present) {
        env.error("OOB second handle must be Absent")
    }
    if(a.get_disjoint_mut(Handle<int>.from_parts(99u32, 1u32), h0) is mut_pair.Present) {
        env.error("OOB first handle must be Absent")
    }

    var removed = a.remove(h0)
    if(removed is Option.None) { env.error("remove for disjoint stale"); return }
    if(a.get_disjoint_mut(h0, h1) is mut_pair.Present) {
        env.error("stale first handle must be Absent")
    }
    if(a.get_disjoint_mut(h1, h0) is mut_pair.Present) {
        env.error("stale second handle must be Absent")
    }
    var h3 = a.insert(40)
    if(h3.index() != h0.index()) { env.error("reuse slot for disjoint test") }
    // Old h0 and new h3 share an index but differ in generation.
    if(a.get_disjoint_mut(h0, h3) is mut_pair.Present) {
        env.error("same slot distinct generations must be Absent")
    }
    if(a.get_disjoint_mut(h3, h0) is mut_pair.Present) {
        env.error("same slot distinct generations reverse must be Absent")
    }
    var d2 = a.get_disjoint_mut(h3, h1)
    if(d2 is mut_pair.Absent) { env.error("new generation disjoint works"); return }
    var Present(na, nb) = d2 else unsafe { unreachable }
    *na = 400
    *nb = 2000
    var g3 = a.get(h3)
    var Some(v3) = g3 else unsafe { unreachable }
    var g1b = a.get(h1)
    var Some(v1b) = g1b else unsafe { unreachable }
    if(*v3 != 400 || *v1b != 2000) {
        env.error("new generation disjoint writes")
    }

    var empty = GenArena<int>()
    if(empty.get_disjoint_mut(
        Handle<int>.from_parts(0u32, 1u32),
        Handle<int>.from_parts(1u32, 1u32)) is mut_pair.Present) {
        env.error("empty GenArena disjoint must be Absent")
    }
    var one = GenArena<int>()
    var only = one.insert(5)
    if(one.get_disjoint_mut(only, only) is mut_pair.Present) {
        env.error("single GenArena same handle must be Absent")
    }
    if(one.get_disjoint_mut(only, Handle<int>.from_parts(1u32, 1u32)) is mut_pair.Present) {
        env.error("single GenArena OOB must be Absent")
    }
    one.insert(6)
}

@test
func arena_gen_generation_wrap_retires_slot(env : &mut TestEnv) {
    var w = GenArena<int>()
    var wh0 = w.insert(1)
    var wr0 = w.remove(wh0)
    if(wr0 is Option.None) { env.error("wrap setup remove"); return }
    if(!w.debug_set_slot_generation(0u32, 0xFFFFFFFEu32)) {
        env.error("debug_set_slot_generation free slot")
    }
    if(w.debug_set_slot_generation(0u32, 0u32)) {
        env.error("debug_set_slot_generation rejects generation 0")
    }
    if(w.debug_set_slot_generation(9u32, 5u32)) {
        env.error("debug_set_slot_generation rejects OOB")
    }
    var wh1 = w.insert(2)
    if(wh1.generation() != 0xFFFFFFFEu32) {
        env.error("reuse starts from manipulated generation")
    }
    if(w.debug_set_slot_generation(wh1.index(), 7u32)) {
        env.error("debug_set_slot_generation rejects live slot")
    }
    var wr1 = w.remove(wh1)
    if(wr1 is Option.None) { env.error("remove generation MAX-1"); return }
    var wh2 = w.insert(3)
    if(wh2.generation() != 0xFFFFFFFFu32) {
        env.error("next generation is u32::MAX")
    }
    var wr2 = w.remove(wh2)
    if(wr2 is Option.None) { env.error("remove generation MAX"); return }
    if(w.contains(wh2) || w.get(wh2) is Option.Some) {
        env.error("retired slot handle is stale")
    }
    if(w.debug_set_slot_generation(wh2.index(), 5u32)) {
        env.error("debug_set_slot_generation rejects retired slot")
    }
    var wh3 = w.insert(4)
    if(wh3.index() == wh2.index()) {
        env.error("retired slot must never be reused")
    }
    w.clear()
    var wh4 = w.insert(5)
    if(wh4.index() == wh2.index()) {
        env.error("clear cannot revive a retired slot")
    }

    // clear() consumes generation MAX-1 -> retires instead of wrapping to 0.
    var c = GenArena<int>()
    var ch0 = c.insert(7)
    var cr0 = c.remove(ch0)
    if(cr0 is Option.None) { env.error("clear wrap setup"); return }
    if(!c.debug_set_slot_generation(ch0.index(), 0xFFFFFFFFu32)) {
        env.error("set free slot to MAX")
    }
    c.clear()
    var ch1 = c.insert(8)
    if(ch1.index() == ch0.index()) {
        env.error("clear retires slot at generation MAX")
    }
}

// ---- GenArena destructor parity -------------------------------------------

@test
func arena_gen_destructors_drop_once(env : &mut TestEnv) {
    unsafe { arena_drops = 0; arena_drop_sum = 0 }
    {
        var a = GenArena<ArenaDropCounted>()
        var d0 = a.insert(ArenaDropCounted { id : 1 })
        var d1 = a.insert(ArenaDropCounted { id : 2 })
        var d2 = a.insert(ArenaDropCounted { id : 3 })
        var rm = a.remove(d1)
        if(rm is Option.None) { env.error("drop remove") }
        if(unsafe(arena_drops) != 0) { env.error("remove moves value without dropping") }
        var d3 = a.insert(ArenaDropCounted { id : 4 })
    }
    if(unsafe(arena_drops) != 4) { env.error("GenArena scope drop count") }
    if(unsafe(arena_drop_sum) != 10) { env.error("GenArena scope drop sum") }

    unsafe { arena_drops = 0; arena_drop_sum = 0 }
    {
        var c = GenArena<ArenaDropCounted>()
        var c0 = c.insert(ArenaDropCounted { id : 10 })
        var c1 = c.insert(ArenaDropCounted { id : 20 })
        var c2 = c.insert(ArenaDropCounted { id : 30 })
        var crm = c.remove(c0)
        if(crm is Option.None) { env.error("drop clear remove") }
        c.clear()
        if(unsafe(arena_drops) != 2 || unsafe(arena_drop_sum) != 50) {
            env.error("GenArena clear drops only remaining live values")
        }
        var c3 = c.insert(ArenaDropCounted { id : 40 })
        c.reset()
        if(unsafe(arena_drops) != 3 || unsafe(arena_drop_sum) != 90) {
            env.error("GenArena reset drops remaining live value")
        }
        var c4 = c.insert(ArenaDropCounted { id : 50 })
    }
    if(unsafe(arena_drops) != 5 || unsafe(arena_drop_sum) != 150) {
        env.error("GenArena removed/cleared/tail destructor parity")
    }

    unsafe { arena_drops = 0; arena_drop_sum = 0 }
    {
        var x = GenArena<ArenaDropCounted>()
        var x0 = x.insert(ArenaDropCounted { id : 5 })
        var r1 = x.remove(x0)
        if(r1 is Option.None) { env.error("double remove first") }
        var r2 = x.remove(x0)
        if(r2 is Option.Some) { env.error("double remove second returns None") }
        var bad = Handle<ArenaDropCounted>.from_parts(50u32, 1u32)
        if(x.remove(bad) is Option.Some) { env.error("invalid remove must be None") }
        if(x.remove(bad) is Option.Some) { env.error("invalid remove repeated must be None") }
    }
    if(unsafe(arena_drops) != 1 || unsafe(arena_drop_sum) != 5) {
        env.error("double/invalid remove drops exactly once")
    }
}

// ---- GenArena graph / ECS-like pattern -------------------------------------

struct ArenaGraphNode {
    var value : int
    var next : Handle<ArenaGraphNode>
}

@test
func arena_gen_graph_stale_link_rejection(env : &mut TestEnv) {
    var g = GenArena<ArenaGraphNode>()
    var sentinel = Handle<ArenaGraphNode>.from_parts(0xFFFFFFFFu32, 0u32)
    var n0 = g.insert(ArenaGraphNode { value : 1, next : sentinel })
    var n1 = g.insert(ArenaGraphNode { value : 2, next : sentinel })
    var n2 = g.insert(ArenaGraphNode { value : 3, next : sentinel })

    var gm0 = g.get_mut(n0)
    if(gm0 is arena_mut.Absent) { env.error("graph get_mut n0"); return }
    var Present(p0) = gm0 else unsafe { unreachable }
    p0.value = 10
    p0.next = n1
    var gm1 = g.get_mut(n1)
    if(gm1 is arena_mut.Absent) { env.error("graph get_mut n1"); return }
    var Present(p1) = gm1 else unsafe { unreachable }
    p1.next = n2

    var cur = n0
    var count = 0
    var sum = 0
    while(true) {
        var got = g.get(cur)
        if(got is Option.None) { break }
        var Some(node_ref) = got else unsafe { unreachable }
        sum = sum + node_ref.value
        count = count + 1
        cur = node_ref.next
    }
    if(count != 3 || sum != 15) {
        env.error("graph traversal before removal")
    }

    var removed = g.remove(n1)
    if(removed is Option.None) { env.error("graph remove middle"); return }
    var cur2 = n0
    var count2 = 0
    var sum2 = 0
    while(true) {
        var got2 = g.get(cur2)
        if(got2 is Option.None) { break }
        var Some(node_ref2) = got2 else unsafe { unreachable }
        sum2 = sum2 + node_ref2.value
        count2 = count2 + 1
        cur2 = node_ref2.next
    }
    if(count2 != 1 || sum2 != 10) {
        env.error("stale graph link stops traversal")
    }

    // Reusing the slot with a new generation does not resurrect the old link.
    var nmid = g.insert(ArenaGraphNode { value : 99, next : sentinel })
    if(nmid.index() != n1.index() || nmid.generation() == n1.generation()) {
        env.error("graph slot reuse generation")
    }
    if(g.get(n1) is Option.Some) {
        env.error("old graph link handle stays stale after reuse")
    }
    var gm0b = g.get_mut(n0)
    if(gm0b is arena_mut.Absent) { env.error("graph relink get_mut"); return }
    var Present(p0b) = gm0b else unsafe { unreachable }
    p0b.next = nmid
    var cur3 = n0
    var sum3 = 0
    var count3 = 0
    while(true) {
        var got3 = g.get(cur3)
        if(got3 is Option.None) { break }
        var Some(node_ref3) = got3 else unsafe { unreachable }
        sum3 = sum3 + node_ref3.value
        count3 = count3 + 1
        cur3 = node_ref3.next
    }
    if(count3 != 2 || sum3 != 109) {
        env.error("graph relink traversal")
    }
}

// ---- Arena positive / index / epoch semantics ------------------------------

@test
func arena_index_alloc_get_remove_replace_set(env : &mut TestEnv) {
    var a = Arena<int>()
    if(!a.is_empty() || a.len() != 0u || a.epoch() != 1u32 || a.slot_count() != 0u) {
        env.error("fresh Arena state")
    }
    var cap_a = Arena<int>.with_capacity(8u)
    if(cap_a.capacity() < 8u) { env.error("Arena with_capacity") }

    var i0 = a.alloc(100)
    var i1 = a.alloc(200)
    if(a.len() != 2u || a.slot_count() != 2u || a.epoch() != 1u32) {
        env.error("Arena alloc len/slot_count/epoch")
    }
    if(i0.index() != 0u || i1.index() != 1u || i0.epoch() != 1u32) {
        env.error("Arena index fields")
    }
    if(!a.contains(i0) || a.contains(ArenaIndex.from_parts(99u32, 1u32))) {
        env.error("Arena contains")
    }
    if(a.contains(ArenaIndex.from_parts(0u32, 2u32))) {
        env.error("Arena wrong epoch rejected")
    }
    var g0 = a.get(i0)
    if(g0 is Option.None) { env.error("Arena get live"); return }
    var Some(v0) = g0 else unsafe { unreachable }
    if(*v0 != 100) { env.error("Arena get value") }

    var gm0 = a.get_mut(i0)
    if(gm0 is arena_mut.Absent) { env.error("Arena get_mut live"); return }
    var Present(mv0) = gm0 else unsafe { unreachable }
    *mv0 = 101
    var g0b = a.get(i0)
    var Some(v0b) = g0b else unsafe { unreachable }
    if(*v0b != 101) { env.error("Arena get_mut write") }

    var old = a.replace(i0, 150)
    if(old is Option.None) { env.error("Arena replace live"); return }
    var Some(oldv) = old else unsafe { unreachable }
    if(oldv != 101) { env.error("Arena replace returned old value") }
    var g0c = a.get(i0)
    var Some(v0c) = g0c else unsafe { unreachable }
    if(*v0c != 150) { env.error("Arena replace wrote new value") }

    if(!a.set(i1, 201)) { env.error("Arena set live") }
    var g1 = a.get(i1)
    var Some(v1) = g1 else unsafe { unreachable }
    if(*v1 != 201) { env.error("Arena set wrote value") }
    var bad = ArenaIndex.from_parts(99u32, 1u32)
    if(a.replace(bad, 5) is Option.Some) { env.error("Arena replace invalid None") }
    if(a.set(bad, 5)) { env.error("Arena set invalid false") }
    if(a.remove(bad) is Option.Some) { env.error("Arena remove invalid None") }
    if(a.get(bad) is Option.Some) { env.error("Arena get invalid None") }

    var removed = a.remove(i0)
    if(removed is Option.None) { env.error("Arena remove live"); return }
    var Some(rv) = removed else unsafe { unreachable }
    if(rv != 150) { env.error("Arena remove value") }
    if(a.len() != 1u || a.contains(i0)) { env.error("Arena remove updates len") }
    if(a.remove(i0) is Option.Some) { env.error("Arena double remove None") }

    // Append-only within an epoch: new allocation does not reuse removed index.
    var i2 = a.alloc(300)
    if(i2.index() != 2u || i2.epoch() != 1u32) {
        env.error("Arena append-only index")
    }
    if(a.get(i0) is Option.Some) { env.error("removed Arena index stays stale") }

    a.clear()
    if(a.len() != 0u || !a.is_empty() || a.slot_count() != 3u) {
        env.error("Arena clear state")
    }
    if(a.get(i1) is Option.Some || a.get(i2) is Option.Some) {
        env.error("Arena clear invalidates live indices")
    }
    var i3 = a.alloc(400)
    if(i3.index() != 3u || i3.epoch() != 1u32) {
        env.error("Arena alloc after clear appends same epoch")
    }
    if(a.get(i2) is Option.Some) { env.error("cleared index stays stale") }
}

@test
func arena_reset_epoch_invalidation(env : &mut TestEnv) {
    var a = Arena<int>()
    var i0 = a.alloc(10)
    var i1 = a.alloc(20)
    if(a.get(i0) is Option.None || a.get(i1) is Option.None) {
        env.error("reset setup")
    }
    a.reset()
    if(a.len() != 0u || a.slot_count() != 0u || a.epoch() != 2u32) {
        env.error("Arena reset epoch/state")
    }
    if(a.capacity() < 2u) { env.error("Arena reset retains capacity") }
    if(a.get(i0) is Option.Some || a.get(i1) is Option.Some || a.contains(i0)) {
        env.error("Arena reset invalidates old indices")
    }
    var i2 = a.alloc(30)
    if(i2.index() != 0u || i2.epoch() != 2u32) {
        env.error("Arena alloc after reset reuses index with new epoch")
    }
    if(a.get(i0) is Option.Some) {
        env.error("old epoch index must not alias new index 0")
    }
    var g2 = a.get(i2)
    if(g2 is Option.None) { env.error("new epoch index readable") }

    a.clear()
    if(a.epoch() != 2u32 || a.slot_count() != 1u) {
        env.error("Arena clear keeps epoch and slot storage")
    }
    var i3 = a.alloc(40)
    if(i3.index() != 1u || i3.epoch() != 2u32) {
        env.error("Arena alloc after clear appends")
    }
    if(a.get(i2) is Option.Some) { env.error("cleared index stays stale after alloc") }

    // Reset epoch exhaustion in both directions.
    var e = Arena<int>()
    var e0 = e.alloc(7)
    if(e.debug_set_epoch(1u32)) { env.error("debug_set_epoch rejects non-empty") }
    var e1 = Arena<int>()
    var eidx = e1.alloc(8)
    e1.reset()
    if(!e1.debug_set_epoch(0xFFFFFFFFu32)) {
        env.error("debug_set_epoch MAX on empty")
    }
    if(e1.debug_set_epoch(0u32)) { env.error("debug_set_epoch rejects 0") }
    var max_alloc = e1.alloc(9)
    if(max_alloc.epoch() != 0xFFFFFFFFu32) { env.error("MAX epoch alloc") }
    e1.reset()
    if(e1.epoch() != 0u32) { env.error("epoch wrap exhausted epoch 0") }
    if(e1.contains(max_alloc) || e1.get(max_alloc) is Option.Some) {
        env.error("exhausted Arena rejects indices")
    }
    if(e1.remove(max_alloc) is Option.Some) {
        env.error("exhausted Arena remove None")
    }
    if(e1.debug_set_epoch(3u32)) { env.error("exhausted Arena cannot unexhaust") }
}

@test
func arena_disjoint_mut(env : &mut TestEnv) {
    var a = Arena<int>()
    var i0 = a.alloc(1)
    var i1 = a.alloc(2)
    var i2 = a.alloc(3)

    var d0 = a.get_disjoint_mut(i0, i2)
    if(d0 is mut_pair.Absent) { env.error("Arena disjoint forward"); return }
    var Present(da, db) = d0 else unsafe { unreachable }
    *da = 11
    *db = 33
    var d1 = a.get_disjoint_mut(i1, i0)
    if(d1 is mut_pair.Absent) { env.error("Arena disjoint reverse"); return }
    var Present(ra, rb) = d1 else unsafe { unreachable }
    *ra = 22
    *rb = 111
    var g0 = a.get(i0)
    var Some(v0) = g0 else unsafe { unreachable }
    var g1 = a.get(i1)
    var Some(v1) = g1 else unsafe { unreachable }
    var g2 = a.get(i2)
    var Some(v2) = g2 else unsafe { unreachable }
    if(*v0 != 111 || *v1 != 22 || *v2 != 33) {
        env.error("Arena disjoint writes")
    }

    if(a.get_disjoint_mut(i0, i0) is mut_pair.Present) {
        env.error("Arena same index must be Absent")
    }
    if(a.get_disjoint_mut(i0, ArenaIndex.from_parts(i0.index(), i0.epoch() + 1u32)) is mut_pair.Present) {
        env.error("Arena same index different epoch must be Absent")
    }
    if(a.get_disjoint_mut(i0, ArenaIndex.from_parts(99u32, 1u32)) is mut_pair.Present) {
        env.error("Arena OOB second must be Absent")
    }
    if(a.get_disjoint_mut(ArenaIndex.from_parts(99u32, 1u32), i0) is mut_pair.Present) {
        env.error("Arena OOB first must be Absent")
    }
    var removed = a.remove(i0)
    if(removed is Option.None) { env.error("Arena remove for disjoint"); return }
    if(a.get_disjoint_mut(i0, i1) is mut_pair.Present) {
        env.error("Arena stale first must be Absent")
    }
    if(a.get_disjoint_mut(i1, i0) is mut_pair.Present) {
        env.error("Arena stale second must be Absent")
    }
    var empty = Arena<int>()
    if(empty.get_disjoint_mut(
        ArenaIndex.from_parts(0u32, 1u32),
        ArenaIndex.from_parts(1u32, 1u32)) is mut_pair.Present) {
        env.error("empty Arena disjoint must be Absent")
    }
    // Reset then new alloc uses same index but new epoch; old+new must reject.
    a.reset()
    var ni = a.alloc(44)
    if(a.get_disjoint_mut(i1, ni) is mut_pair.Present) {
        env.error("old epoch vs new epoch disjoint rejected")
    }
    if(a.get_disjoint_mut(ni, ni) is mut_pair.Present) {
        env.error("new single index same rejected")
    }
}

// ---- Arena destructor parity ----------------------------------------------

@test
func arena_destructors_drop_once(env : &mut TestEnv) {
    unsafe { arena_drops = 0; arena_drop_sum = 0 }
    {
        var a = Arena<ArenaDropCounted>()
        var d0 = a.alloc(ArenaDropCounted { id : 1 })
        var d1 = a.alloc(ArenaDropCounted { id : 2 })
        var d2 = a.alloc(ArenaDropCounted { id : 3 })
        var rm = a.remove(d1)
        if(rm is Option.None) { env.error("Arena drop remove") }
        if(unsafe(arena_drops) != 0) { env.error("Arena remove moves value") }
        var d3 = a.alloc(ArenaDropCounted { id : 4 })
        var old = a.replace(d0, ArenaDropCounted { id : 5 })
        if(old is Option.None) { env.error("Arena drop replace") }
        if(unsafe(arena_drops) != 0) { env.error("Arena replace returns old value") }
    }
    // Scope exit: rm(2) + old(1) + d0? replaced old held in old; arena itself
    // owns d0(5), d2(3), d3(4) => all five values 1..5 dropped once.
    if(unsafe(arena_drops) != 5 || unsafe(arena_drop_sum) != 15) {
        env.error("Arena scope drop parity")
    }

    unsafe { arena_drops = 0; arena_drop_sum = 0 }
    {
        var c = Arena<ArenaDropCounted>()
        var c0 = c.alloc(ArenaDropCounted { id : 10 })
        var c1 = c.alloc(ArenaDropCounted { id : 20 })
        var c2 = c.alloc(ArenaDropCounted { id : 30 })
        c.clear()
        if(unsafe(arena_drops) != 3 || unsafe(arena_drop_sum) != 60) {
            env.error("Arena clear drops all live exactly once")
        }
        if(c.len() != 0u) { env.error("Arena clear len") }
        var c3 = c.alloc(ArenaDropCounted { id : 40 })
        c.reset()
        if(unsafe(arena_drops) != 4 || unsafe(arena_drop_sum) != 100) {
            env.error("Arena reset drops live exactly once")
        }
        var c4 = c.alloc(ArenaDropCounted { id : 50 })
    }
    if(unsafe(arena_drops) != 5 || unsafe(arena_drop_sum) != 150) {
        env.error("Arena reset/tail drop parity")
    }

    unsafe { arena_drops = 0; arena_drop_sum = 0 }
    {
        var s = Arena<ArenaDropCounted>()
        var s0 = s.alloc(ArenaDropCounted { id : 6 })
        var bad = ArenaIndex.from_parts(99u32, 1u32)
        if(s.replace(bad, ArenaDropCounted { id : 7 }) is Option.Some) {
            env.error("invalid replace None")
        }
        if(s.set(bad, ArenaDropCounted { id : 8 })) {
            env.error("invalid set false")
        }
        if(unsafe(arena_drops) != 2 || unsafe(arena_drop_sum) != 15) {
            env.error("invalid replace/set drop passed value once")
        }
        if(!s.set(s0, ArenaDropCounted { id : 9 })) {
            env.error("valid set")
        }
        if(unsafe(arena_drops) != 3 || unsafe(arena_drop_sum) != 21) {
            env.error("valid set drops old value once")
        }
        var rv = s.remove(s0)
        if(rv is Option.None) { env.error("valid remove after set") }
    }
    if(unsafe(arena_drops) != 4 || unsafe(arena_drop_sum) != 30) {
        env.error("remove dropped value and removed set value once")
    }
}

// ---- Arena graph / ECS-like pattern ---------------------------------------

struct ArenaGraphNodeIndex {
    var value : int
    var next : ArenaIndex
}

@test
func arena_graph_stale_link_rejection(env : &mut TestEnv) {
    var a = Arena<ArenaGraphNodeIndex>()
    var sentinel = ArenaIndex.from_parts(0xFFFFFFFFu32, 0u32)
    var n0 = a.alloc(ArenaGraphNodeIndex { value : 1, next : sentinel })
    var n1 = a.alloc(ArenaGraphNodeIndex { value : 2, next : sentinel })
    var n2 = a.alloc(ArenaGraphNodeIndex { value : 3, next : sentinel })

    var gm0 = a.get_mut(n0)
    if(gm0 is arena_mut.Absent) { env.error("Arena graph get_mut n0"); return }
    var Present(p0) = gm0 else unsafe { unreachable }
    p0.value = 10
    p0.next = n1
    var gm1 = a.get_mut(n1)
    if(gm1 is arena_mut.Absent) { env.error("Arena graph get_mut n1"); return }
    var Present(p1) = gm1 else unsafe { unreachable }
    p1.next = n2

    var cur = n0
    var sum = 0
    var count = 0
    while(true) {
        var got = a.get(cur)
        if(got is Option.None) { break }
        var Some(nr) = got else unsafe { unreachable }
        sum = sum + nr.value
        count = count + 1
        cur = nr.next
    }
    if(sum != 15 || count != 3) { env.error("Arena graph traversal") }

    var removed = a.remove(n1)
    if(removed is Option.None) { env.error("Arena graph remove middle"); return }
    var cur2 = n0
    var sum2 = 0
    var count2 = 0
    while(true) {
        var got2 = a.get(cur2)
        if(got2 is Option.None) { break }
        var Some(nr2) = got2 else unsafe { unreachable }
        sum2 = sum2 + nr2.value
        count2 = count2 + 1
        cur2 = nr2.next
    }
    if(sum2 != 10 || count2 != 1) { env.error("Arena stale link stops traversal") }

    var nmid = a.alloc(ArenaGraphNodeIndex { value : 99, next : sentinel })
    if(nmid.index() != 3u || nmid.index() == n1.index()) {
        env.error("Arena append-only index after remove")
    }
    if(a.get(n1) is Option.Some) { env.error("old Arena graph index stale") }
    var gm0b = a.get_mut(n0)
    if(gm0b is arena_mut.Absent) { env.error("Arena graph relink"); return }
    var Present(p0b) = gm0b else unsafe { unreachable }
    p0b.next = nmid
    var cur3 = n0
    var sum3 = 0
    var count3 = 0
    while(true) {
        var got3 = a.get(cur3)
        if(got3 is Option.None) { break }
        var Some(nr3) = got3 else unsafe { unreachable }
        sum3 = sum3 + nr3.value
        count3 = count3 + 1
        cur3 = nr3.next
    }
    if(sum3 != 109 || count3 != 2) { env.error("Arena graph relink traversal") }

    a.reset()
    if(a.get(n0) is Option.Some || a.get(nmid) is Option.Some) {
        env.error("Arena reset invalidates graph indices")
    }
}

// ---- Large, empty, bounds, sequential borrows ------------------------------

@test
func arena_large_and_empty_bounds(env : &mut TestEnv) {
    var g = GenArena<int>()
    var hempty = g.get(Handle<int>.from_parts(0u32, 1u32))
    if(hempty is Option.Some) { env.error("empty GenArena get None") }
    if(g.contains(Handle<int>.from_parts(0u32, 1u32))) { env.error("empty GenArena contains false") }
    if(g.remove(Handle<int>.from_parts(0u32, 1u32)) is Option.Some) { env.error("empty GenArena remove None") }

    var handles = vector<Handle<int>>()
    var i = 0
    while(i < 1000) {
        var hh = g.insert(i)
        handles.push(hh)
        i = i + 1
    }
    if(g.len() != 1000u) { env.error("GenArena large len") }
    var sum = 0
    var j = 0
    while(j < 1000) {
        var hh2 = handles.at(j as size_t)
        var got = g.get(hh2)
        if(got is Option.None) { env.error("GenArena large get"); return }
        var Some(val) = got else unsafe { unreachable }
        sum = sum + *val
        j = j + 1
    }
    if(sum != 499500) { env.error("GenArena large sum") }
    var k = 0
    while(k < 500) {
        var hh3 = handles.at(k as size_t)
        if(g.remove(hh3) is Option.None) { env.error("GenArena large remove") }
        k = k + 1
    }
    if(g.len() != 500u) { env.error("GenArena half remove len") }
    g.clear()
    if(g.len() != 0u) { env.error("GenArena large clear") }

    var a = Arena<int>()
    var idxs = vector<ArenaIndex>()
    var p = 0
    while(p < 1000) {
        var ii = a.alloc(p)
        idxs.push(ii)
        p = p + 1
    }
    if(a.len() != 1000u) { env.error("Arena large len") }
    var sum_a = 0
    var q = 0
    while(q < 1000) {
        var ii2 = idxs.at(q as size_t)
        var got_a = a.get(ii2)
        if(got_a is Option.None) { env.error("Arena large get"); return }
        var Some(val_a) = got_a else unsafe { unreachable }
        sum_a = sum_a + *val_a
        q = q + 1
    }
    if(sum_a != 499500) { env.error("Arena large sum") }
    var r = 0
    while(r < 500) {
        var ii3 = idxs.at(r as size_t)
        if(a.remove(ii3) is Option.None) { env.error("Arena large remove") }
        r = r + 1
    }
    if(a.len() != 500u) { env.error("Arena half remove len") }
    a.reset()
    if(a.len() != 0u || a.slot_count() != 0u) { env.error("Arena large reset") }
}

@test
func arena_sequential_borrows_end_at_last_use(env : &mut TestEnv) {
    var g = GenArena<int>()
    var h = g.insert(7)
    var r = g.get(h)
    var observed = 0
    if(r is Option.Some) {
        var Some(view) = r else unsafe { unreachable }
        observed = *view
    }
    var gm = g.get_mut(h)
    if(gm is arena_mut.Present) {
        var Present(mut_view) = gm else unsafe { unreachable }
        *mut_view = 8
    }
    var r2 = g.get(h)
    var observed2 = 0
    if(r2 is Option.Some) {
        var Some(view2) = r2 else unsafe { unreachable }
        observed2 = *view2
    }
    g.clear()
    if(observed != 7 || observed2 != 8) { env.error("GenArena sequential borrows") }

    var a = Arena<int>()
    var idx = a.alloc(9)
    var ar = a.get(idx)
    var aval = 0
    if(ar is Option.Some) {
        var Some(aview) = ar else unsafe { unreachable }
        aval = *aview
    }
    var am = a.get_mut(idx)
    if(am is arena_mut.Present) {
        var Present(amut) = am else unsafe { unreachable }
        *amut = 10
    }
    var ar2 = a.get(idx)
    var aval2 = 0
    if(ar2 is Option.Some) {
        var Some(aview2) = ar2 else unsafe { unreachable }
        aval2 = *aview2
    }
    a.reset()
    if(aval != 9 || aval2 != 10) { env.error("Arena sequential borrows") }
}
