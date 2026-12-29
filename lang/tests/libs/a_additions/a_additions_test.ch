// A1.19 integration tests: exercise the additive Phase A std surface together
// (CompactVec/VarString, Arena/GenArena, disjoint mutable access, Option/Result
// combinators, and scoped concurrency). Runs on TCC and LLVM via the libs suite.
using namespace std;

@thread_local var a19_drops : int = 0;
@thread_local var a19_drop_sum : int = 0;

struct A19DropTracked {
    var id : int

    @delete
    func delete(&mut self) {
        unsafe {
            a19_drops = a19_drops + 1
            a19_drop_sum = a19_drop_sum + self.id
        }
    }
}

func a19_reset_drops() {
    unsafe {
        a19_drops = 0
        a19_drop_sum = 0
    }
}

func a19_inc(x : int) : int {
    return x + 1
}

func a19_identity_payload(v : A19DropTracked) : A19DropTracked {
    return v
}

// ---- Layout + CompactVec/VarString round-trip -----------------------------

@test
public func a_additions_layout_and_compact_roundtrip(env : &mut TestEnv) {
    if(sizeof(CompactVec<int>) != 16 || alignof(CompactVec<int>) != 8) {
        env.error("CompactVec<int> layout must remain 16 B / align 8")
    }
    if(sizeof(VarString) != 16 || alignof(VarString) != 8) {
        env.error("VarString layout must remain 16 B / align 8")
    }
    if(sizeof(vector<int>) != 24 || alignof(vector<int>) != 8) {
        env.error("std::vector layout must remain frozen at 24 B / align 8")
    }
    if(sizeof(std::string) != 32 || alignof(std::string) != 8) {
        env.error("std::string layout must remain frozen at 32 B / align 8")
    }
    if(sizeof(Handle<int>) != 8 || alignof(Handle<int>) != 4) {
        env.error("Handle<int> layout must remain 8 B / align 4")
    }
    if(sizeof(ArenaIndex) != 8 || alignof(ArenaIndex) != 4) {
        env.error("ArenaIndex layout must remain 8 B / align 4")
    }

    var cv = CompactVec<int>.with_capacity(4u)
    for(var i : int = 0; i < 12; i++) {
        cv.push(i * 3)
    }
    if(cv.size() != 12u || cv.at(0u) != 0 || cv.at(11u) != 33) {
        env.error("CompactVec push/at round-trip")
    }
    var gm = cv.get_mut(5u)
    if(gm is compact_mut.Absent) {
        env.error("CompactVec get_mut in range")
        return
    }
    if(!gm.is_present() || gm.is_absent()) {
        env.error("compact_mut predicates")
    }
    var Present(mp) = gm else unsafe { unreachable }
    *mp = 99
    if(cv.at(5u) != 99 || cv.get_copy(5u) is Option.None) {
        env.error("CompactVec get_mut write / get_copy")
    }
    var mspan = cv.as_mut_span()
    mspan.set(0u, 7)
    if(cv.at(0u) != 7 || cv.to_view().size() != cv.size()) {
        env.error("CompactVec span/view adapters")
    }
    var popped = cv.pop()
    if(popped is Option.None) {
        env.error("CompactVec pop in range")
        return
    }
    var Some(pv) = popped else unsafe { unreachable }
    if(pv != 33 || cv.size() != 11u) {
        env.error("CompactVec pop value/size")
    }
    cv.insert(0u, -5)
    if(cv.size() != 12u || cv.at(0u) != -5 || cv.at(1u) != 7) {
        env.error("CompactVec insert front")
    }
    cv.remove(0u)
    if(cv.size() != 11u || cv.at(0u) != 7) {
        env.error("CompactVec remove front")
    }

    var text = std::string_view("héllo 水 😀")
    var s = VarString.from_view(text)
    if(s.size() != 15u || !s.equals_view(&std::string_view("héllo 水 😀"))) {
        env.error("VarString UTF-8 round-trip")
    }
    if(!s.try_push_codepoint(0x1F600u32) || !s.try_push_char('A')) {
        env.error("VarString codepoint/ASCII append")
    }
    if(!s.equals_view(&std::string_view("héllo 水 😀😀A"))) {
        env.error("VarString append result")
    }
    var std_copy = s.to_string()
    var from_std = VarString.from_view(std_copy.to_view())
    if(!from_std.equals(&s) || from_std.as_bytes().size() != s.size()) {
        env.error("VarString/std::string round-trip")
    }
    var bad : [1]char = [0xFF as char]
    var bad_view = unsafe(std::string_view(&raw mut bad[0], 1u))
    if(VarString.try_from_view(bad_view) is Result.Ok) {
        env.error("VarString accepted invalid UTF-8")
    }
    if(VarString.from_view("ok").try_append(bad_view)) {
        env.error("VarString accepted invalid UTF-8 append")
    }
    var clone = s.clone()
    s.clear()
    if(!s.is_empty() || !clone.equals_view(&std::string_view("héllo 水 😀😀A"))) {
        env.error("VarString clear/clone independence")
    }
}

// ---- Arena / GenArena stale, reuse, epoch, disjoint ------------------------

@test
public func a_additions_arena_handle_epoch_disjoint(env : &mut TestEnv) {
    var g = GenArena<int>()
    var h0 = g.insert(11)
    var h1 = g.insert(22)
    var h2 = g.insert(33)
    if(g.len() != 3u || g.slot_count() != 3u || !g.contains(h0)) {
        env.error("GenArena insert/len/contains")
    }

    var gm = g.get_mut(h1)
    if(gm is arena_mut.Absent) {
        env.error("GenArena get_mut live")
        return
    }
    var Present(gmp) = gm else unsafe { unreachable }
    *gmp = 220

    var dp = g.get_disjoint_mut(h0, h2)
    if(dp is mut_pair.Absent) {
        env.error("GenArena get_disjoint_mut forward")
        return
    }
    if(!dp.is_present() || dp.is_absent()) {
        env.error("GenArena mut_pair predicates")
    }
    var Present(gda, gdb) = dp else unsafe { unreachable }
    *gda = 110
    *gdb = 330
    if(g.get_disjoint_mut(h0, h0) is mut_pair.Present) {
        env.error("GenArena equal handles must be Absent")
    }
    if(g.get_disjoint_mut(h0, Handle<int>.from_parts(99u32, 1u32)) is mut_pair.Present) {
        env.error("GenArena OOB handle must be Absent")
    }

    var removed = g.remove(h1)
    if(removed is Option.None) {
        env.error("GenArena remove live handle")
        return
    }
    var Some(rv) = removed else unsafe { unreachable }
    if(rv != 220 || g.remove(h1) is Option.Some || g.get(h1) is Option.Some) {
        env.error("GenArena remove/double-remove stale")
    }
    if(g.get_disjoint_mut(h1, h0) is mut_pair.Present) {
        env.error("GenArena stale handle disjoint must be Absent")
    }
    var h3 = g.insert(44)
    if(h3.index() != h1.index() || h3.generation() <= h1.generation()) {
        env.error("GenArena slot reuse advances generation")
    }
    if(g.get(h1) is Option.Some || g.get_disjoint_mut(h1, h3) is mut_pair.Present) {
        env.error("GenArena pre-reuse handle stays stale")
    }
    g.clear()
    if(!g.is_empty() || g.get(h0) is Option.Some || g.get(h3) is Option.Some) {
        env.error("GenArena clear invalidates handles")
    }
    var h4 = g.insert(55)
    if(g.get(h4) is Option.None) {
        env.error("GenArena insert after clear")
    }

    var a = Arena<int>()
    var i0 = a.alloc(1)
    var i1 = a.alloc(2)
    var i2 = a.alloc(3)
    if(a.len() != 3u || !a.contains(i1)) {
        env.error("Arena alloc/len/contains")
    }
    var am = a.get_mut(i1)
    if(am is arena_mut.Absent) {
        env.error("Arena get_mut live")
        return
    }
    var Present(amp) = am else unsafe { unreachable }
    *amp = 20
    var ad = a.get_disjoint_mut(i0, i2)
    if(ad is mut_pair.Absent) {
        env.error("Arena get_disjoint_mut forward")
        return
    }
    var Present(ada, adb) = ad else unsafe { unreachable }
    *ada = 10
    *adb = 30
    if(a.get_disjoint_mut(i1, i1) is mut_pair.Present) {
        env.error("Arena equal index must be Absent")
    }
    var old = a.replace(i0, 100)
    if(old is Option.None) {
        env.error("Arena replace live")
        return
    }
    var Some(oldv) = old else unsafe { unreachable }
    if(oldv != 10) {
        env.error("Arena replace returned wrong old value")
    }
    if(!a.set(i2, 300)) {
        env.error("Arena set live must succeed")
    }
    var set_check = a.get(i2)
    if(set_check is Option.None) {
        env.error("Arena set value missing")
    }
    var arem = a.remove(i1)
    if(arem is Option.None) {
        env.error("Arena remove live")
        return
    }
    var Some(arv) = arem else unsafe { unreachable }
    if(arv != 20 || a.get(i1) is Option.Some || a.remove(i1) is Option.Some) {
        env.error("Arena remove stale/double")
    }
    if(a.get_disjoint_mut(i1, i0) is mut_pair.Present) {
        env.error("Arena removed index disjoint must be Absent")
    }
    var epoch_before = a.epoch()
    a.reset()
    if(a.epoch() == epoch_before || a.len() != 0u || a.get(i0) is Option.Some) {
        env.error("Arena reset bumps epoch and invalidates old indices")
    }
    var n0 = a.alloc(7)
    var n1 = a.alloc(8)
    var nd = a.get_disjoint_mut(n0, n1)
    if(nd is mut_pair.Absent) {
        env.error("Arena disjoint after reset")
        return
    }
    var Present(na, nb) = nd else unsafe { unreachable }
    *na = 70
    *nb = 80
    if(a.get_disjoint_mut(i0, n0) is mut_pair.Present) {
        env.error("Arena pre-reset index remains stale")
    }
}

// ---- Disjoint mutable vector / span / deque APIs ---------------------------

@test
public func a_additions_disjoint_views_and_deques(env : &mut TestEnv) {
    var v = vector<int>()
    for(var i : int = 1; i <= 6; i++) {
        v.push(i)
    }
    var pair = v.get_disjoint_mut(1u, 4u)
    if(pair is mut_pair.Absent) {
        env.error("vector get_disjoint_mut live")
        return
    }
    var Present(pa, pb) = pair else unsafe { unreachable }
    *pa = 20
    *pb = 50
    if(v.at(1u) != 20 || v.at(4u) != 50) {
        env.error("vector get_disjoint_mut writes")
    }
    if(v.get_disjoint_mut(2u, 2u) is mut_pair.Present ||
       v.get_disjoint_mut(6u, 0u) is mut_pair.Present ||
       v.get_disjoint_mut(0u, 6u) is mut_pair.Present) {
        env.error("vector get_disjoint_mut rejects equal/OOB")
    }
    var split = v.split_at_mut(3u)
    if(split is Option.None) {
        env.error("vector split_at_mut live")
        return
    }
    var Some(parts) = split else unsafe { unreachable }
    if(parts.first.size() != 3u || parts.second.size() != 3u) {
        env.error("vector split_at_mut sizes")
    }
    parts.first.set(0u, 11)
    parts.second.set(2u, 66)
    if(v.at(0u) != 11 || v.at(5u) != 66) {
        env.error("vector split_at_mut writes both halves")
    }
    if(v.split_at_mut(7u) is Option.Some) {
        env.error("vector split_at_mut OOB must be None")
    }
    var chunks = v.chunks_mut(2u)
    if(chunks.size() != 3u || chunks.empty()) {
        env.error("vector chunks_mut size")
    }
    var chunk_index = 0u
    while(true) {
        var nxt = chunks.next()
        if(nxt is Option.None) { break }
        var Some(chunk) = nxt else unsafe { unreachable }
        chunk.set(0u, 100 + (chunk_index as int))
        chunk_index += 1u
    }
    if(chunk_index != 3u || v.at(0u) != 100 || v.at(2u) != 101 || v.at(4u) != 102) {
        env.error("vector chunks_mut sequential writes")
    }
    if(chunks.next() is Option.Some) {
        env.error("vector chunks_mut exhausted")
    }

    var arr : [5]int = [1, 2, 3, 4, 5]
    var view : &mut [int] = &mut arr
    var spair = view.get_disjoint_mut(0u, 3u)
    if(spair is mut_pair.Absent) {
        env.error("mut_span get_disjoint_mut live")
        return
    }
    var Present(sa, sb) = spair else unsafe { unreachable }
    *sa = 15
    *sb = 45
    if(view.get_disjoint_mut(2u, 2u) is mut_pair.Present ||
       view.get_disjoint_mut(5u, 0u) is mut_pair.Present) {
        env.error("mut_span disjoint rejections")
    }
    var ssplit = view.split_at_mut(2u)
    if(ssplit is Option.None) {
        env.error("mut_span split_at_mut live")
        return
    }
    var Some(sparts) = ssplit else unsafe { unreachable }
    sparts.first.set(1u, 22)
    sparts.second.set(1u, 44)
    if(arr[1] != 22 || arr[3] != 44 || arr[0] != 15) {
        env.error("mut_span split_at_mut writes")
    }
    var schunks = view.chunks_mut(2u)
    if(schunks.size() != 3u) {
        env.error("mut_span chunks_mut size")
    }
    var si = 0u
    while(true) {
        var snxt = schunks.next()
        if(snxt is Option.None) { break }
        var Some(schunk) = snxt else unsafe { unreachable }
        schunk.set(0u, 7 + (si as int))
        si += 1u
    }
    if(si != 3u || arr[0] != 7 || arr[2] != 8 || arr[4] != 9) {
        env.error("mut_span chunks_mut writes")
    }

    var d = deque<int>()
    for(var j : size_t = 0u; j < 8u; j++) {
        d.push(j as int)
    }
    var dpair = d.get_disjoint_mut(3u, 4u)
    if(dpair is mut_pair.Absent) {
        env.error("deque get_disjoint_mut cross block")
        return
    }
    var Present(da, db) = dpair else unsafe { unreachable }
    *da = 30
    *db = 40
    if(*d.get_ref(3u) != 30 || *d.get_ref(4u) != 40) {
        env.error("deque get_disjoint_mut writes")
    }
    if(d.get_disjoint_mut(2u, 2u) is mut_pair.Present ||
       d.get_disjoint_mut(8u, 0u) is mut_pair.Present ||
       d.get_disjoint_mut(0u, 8u) is mut_pair.Present) {
        env.error("deque get_disjoint_mut rejections")
    }
}

// ---- Option/Result combinators with moved destructor values ----------------

@test
public func a_additions_option_result_destructor_ownership(env : &mut TestEnv) {
    a19_reset_drops()
    {
        var opt = Option.Some<A19DropTracked>(A19DropTracked { id : 5 })
        var mapped = opt.map<A19DropTracked>(a19_identity_payload)
        if(opt is Option.Some || mapped is Option.None) {
            env.error("Option.map Some receiver/result")
        }
        var Some(mv) = mapped else unsafe { unreachable }
        if(mv.id != 5 || unsafe(a19_drops) != 0) {
            env.error("Option.map moved payload early drop")
        }
    }
    if(unsafe(a19_drops) != 1 || unsafe(a19_drop_sum) != 5) {
        env.error("Option.map payload must drop once")
    }

    var none = Option.None<int>()
    var chained_none = none.and_then<int>(||(v : int) => {
        return Option.Some<int>(v + 1)
    })
    if(chained_none is Option.Some) {
        env.error("Option.and_then None must stay None")
    }
    var some_int = Option.Some<int>(3)
    var chained = some_int.and_then<int>(||(v : int) => {
        return Option.Some<int>(v * 2)
    })
    if(some_int is Option.Some || chained is Option.None) {
        env.error("Option.and_then Some receiver/result")
    }
    var Some(cv) = chained else unsafe { unreachable }
    if(cv != 6) {
        env.error("Option.and_then Some value")
    }
    var fallback_none = Option.None<int>()
    var or_value = fallback_none.or(Option.Some<int>(9))
    if(or_value is Option.None) {
        env.error("Option.or None/Some")
    }
    var Some(ov) = or_value else unsafe { unreachable }
    if(ov != 9) {
        env.error("Option.or value")
    }

    a19_reset_drops()
    {
        var keep = Option.Some<A19DropTracked>(A19DropTracked { id : 2 })
        var kept = keep.filter(||(v : &A19DropTracked) => {
            return v.id == 2
        })
        if(keep is Option.Some || kept is Option.None) {
            env.error("Option.filter keep receiver/result")
        }
        var Some(kv) = kept else unsafe { unreachable }
        if(kv.id != 2 || unsafe(a19_drops) != 0) {
            env.error("Option.filter kept payload dropped early")
        }
    }
    if(unsafe(a19_drops) != 1 || unsafe(a19_drop_sum) != 2) {
        env.error("Option.filter kept payload drop count")
    }
    a19_reset_drops()
    {
        var reject = Option.Some<A19DropTracked>(A19DropTracked { id : 8 })
        var rejected = reject.filter(||(v : &A19DropTracked) => {
            return v.id == 999
        })
        if(reject is Option.Some || rejected is Option.Some ||
           unsafe(a19_drops) != 1 || unsafe(a19_drop_sum) != 8) {
            env.error("Option.filter rejected payload drop ownership")
        }
    }

    a19_reset_drops()
    {
        var present = Option.Some<A19DropTracked>(A19DropTracked { id : 4 })
        if(!present.is_some_and(||(v : &A19DropTracked) => { return v.id == 4 })) {
            env.error("Option.is_some_and true")
        }
        if(present.is_none_or(||(v : &A19DropTracked) => { return v.id == 999 })) {
            env.error("Option.is_none_or Some false")
        }
        if(present is Option.None || unsafe(a19_drops) != 0) {
            env.error("Option inspection must not consume")
        }
    }
    if(unsafe(a19_drops) != 1 || unsafe(a19_drop_sum) != 4) {
        env.error("Option inspection payload drop once")
    }

    a19_reset_drops()
    {
        var empty = Option.None<A19DropTracked>()
        var res = empty.ok_or<A19DropTracked>(A19DropTracked { id : 3 })
        if(!(res is Result.Err) || unsafe(a19_drops) != 0) {
            env.error("Option.ok_or None result/early drop")
        }
        var Err(errv) = res else unsafe { unreachable }
        if(errv.id != 3) {
            env.error("Option.ok_or error payload value")
        }
    }
    if(unsafe(a19_drops) != 1 || unsafe(a19_drop_sum) != 3) {
        env.error("Option.ok_or error must drop once")
    }

    a19_reset_drops()
    {
        var okres = Result.Ok<A19DropTracked, A19DropTracked>(A19DropTracked { id : 6 })
        var as_opt = okres.ok()
        if(as_opt is Option.None || unsafe(a19_drops) != 0) {
            env.error("Result.ok moved payload/early drop")
        }
        var Some(rv) = as_opt else unsafe { unreachable }
        if(rv.id != 6) {
            env.error("Result.ok value")
        }
    }
    if(unsafe(a19_drops) != 1 || unsafe(a19_drop_sum) != 6) {
        env.error("Result.ok payload drop once")
    }

    a19_reset_drops()
    {
        var errres = Result.Err<A19DropTracked, A19DropTracked>(A19DropTracked { id : 7 })
        var got = errres.err()
        if(got is Option.None || unsafe(a19_drops) != 0) {
            env.error("Result.err moved error/early drop")
        }
        var Some(ev) = got else unsafe { unreachable }
        if(ev.id != 7) {
            env.error("Result.err value")
        }
    }
    if(unsafe(a19_drops) != 1 || unsafe(a19_drop_sum) != 7) {
        env.error("Result.err payload drop once")
    }

    a19_reset_drops()
    {
        var okres = Result.Ok<A19DropTracked, A19DropTracked>(A19DropTracked { id : 9 })
        var mapped = result_map<A19DropTracked, A19DropTracked, int>(okres, ||(v : A19DropTracked) => {
            return v.id * 2
        })
        if(!(mapped is Result.Ok) || unsafe(a19_drops) != 1 || unsafe(a19_drop_sum) != 9) {
            env.error("result_map Ok must consume input payload once")
        }
        var Ok(mv) = mapped else unsafe { unreachable }
        if(mv != 18) {
            env.error("result_map Ok value")
        }
    }

    a19_reset_drops()
    {
        var okres = Result.Ok<int, A19DropTracked>(11)
        var chained_res = result_and_then<int, A19DropTracked, int>(okres, ||(v : int) => {
            return Result.Err<int, A19DropTracked>(A19DropTracked { id : v })
        })
        if(!(chained_res is Result.Err) || unsafe(a19_drops) != 0) {
            env.error("result_and_then Ok->Err result/early drop")
        }
        var Err(ce) = chained_res else unsafe { unreachable }
        if(ce.id != 11) {
            env.error("result_and_then error payload")
        }
    }
    if(unsafe(a19_drops) != 1 || unsafe(a19_drop_sum) != 11) {
        env.error("result_and_then result error drop once")
    }

    a19_reset_drops()
    {
        var errres = Result.Err<int, A19DropTracked>(A19DropTracked { id : 12 })
        var recovered = result_or_else<int, A19DropTracked, A19DropTracked>(errres, ||(e : A19DropTracked) => {
            return Result.Ok<int, A19DropTracked>(e.id + 1)
        })
        if(!(recovered is Result.Ok) || unsafe(a19_drops) != 1 || unsafe(a19_drop_sum) != 12) {
            env.error("result_or_else Err consumes error once")
        }
        var Ok(rv) = recovered else unsafe { unreachable }
        if(rv != 13) {
            env.error("result_or_else recovered value")
        }
    }
}

// ---- Scoped workers + task join --------------------------------------------

@test
public func a_additions_scoped_workers_and_task_join(env : &mut TestEnv) {
    var a = 1
    var detached = 0
    var result = 0
    var seeded = 10
    std::concurrency.scope(|&mut a, &mut detached, &mut result, &seeded|(s : &mut std::concurrency.Scope) => {
        s.spawn(|&mut a|() => {
            *a = *a + 1
        })
        // Temporary task handle dropped at end of statement; scope must still
        // retain and join the worker before returning.
        std::concurrency.scoped_spawn_closure_in(s, |&mut detached|() => {
            *detached = 7
        })
        var t = std::concurrency.scoped_spawn_closure_value_in(s, |&seeded|() => {
            return *seeded + 5
        })
        *result = t.join()
    })
    if(a != 2 || detached != 7 || result != 15) {
        env.error("scoped workers did not borrow/join before scope return")
    }
    var ran = 0
    std::concurrency.scope(|&mut ran|(s : &mut std::concurrency.Scope) => {
        *ran = *ran + 1
    })
    if(ran != 1) {
        env.error("zero-worker scope body must run once")
    }
}

// ---- Interchange: Option/Result + CompactVec/VarString + API smoke ---------

@test
public func a_additions_interchange_and_api_smoke(env : &mut TestEnv) {
    // Round-trip through Option/Result combinators and CompactVec/VarString.
    var cv = CompactVec<int>()
    cv.push(10)
    cv.push(20)
    cv.push(30)
    var popped = cv.pop()
    if(popped is Option.None) {
        env.error("CompactVec pop for Option interchange")
        return
    }
    var mapped = popped.map<int>(a19_inc)
    if(mapped is Option.None) {
        env.error("Option.map after CompactVec.pop")
        return
    }
    var Some(sum) = mapped else unsafe { unreachable }
    if(sum != 31) {
        env.error("Option/CompactVec interchange value")
    }
    var next = cv.pop()
    var converted = next.ok_or<int>(-1)
    if(!(converted is Result.Ok)) {
        env.error("Option.ok_or after CompactVec.pop")
    }
    var Ok(conv_v) = converted else unsafe { unreachable }
    if(conv_v != 20) {
        env.error("Option/Result/CompactVec interchange value")
    }

    var parsed = VarString.try_from_view(std::string_view("a19"))
    if(!(parsed is Result.Ok)) {
        env.error("VarString.try_from_view valid must be Ok")
    }
    var Ok(parsed_str) = parsed else unsafe { unreachable }
    if(parsed_str.size() != 3u || !parsed_str.equals_view(&std::string_view("a19"))) {
        env.error("VarString Result payload round-trip")
    }
    var missing = Result.Err<int, VarString>(VarString.from_view("bad"))
    var preserved = result_map<int, VarString, int>(missing, ||(v : int) => {
        return v + 1
    })
    if(!(preserved is Result.Err)) {
        env.error("result_map Err must preserve Err")
    }
    var err_opt = preserved.err()
    if(err_opt is Option.None) {
        env.error("Result/Err to Option interchange")
    }
    var Some(err_str) = err_opt else unsafe { unreachable }
    if(!err_str.equals_view(&std::string_view("bad"))) {
        env.error("Result Err VarString payload")
    }

    // Safe-surface naming/safety smoke: new APIs are callable without unsafe,
    // predicates have plain safe names, and token accessors are value-based.
    var h = Handle<int>.from_parts(0u32, 1u32)
    var idx = ArenaIndex.from_parts(0u32, 1u32)
    if(h.index() != 0u32 || h.generation() != 1u32 ||
       idx.index() != 0u32 || idx.epoch() != 1u32) {
        env.error("token accessors")
    }
    var safe_int = Option.Some<int>(5)
    if(!safe_int.is_some_and(||(v : &int) => { return *v == 5 })) {
        env.error("Option.is_some_and smoke")
    }
    if(safe_int.is_none_or(||(v : &int) => { return *v == 6 })) {
        env.error("Option.is_none_or Some must return predicate result")
    }
    var absent_int = Option.None<int>()
    if(!absent_int.is_none_or(||(v : &int) => { return false })) {
        env.error("Option.is_none_or None smoke")
    }
    var ok_res = Result.Ok<int, int>(5)
    if(!ok_res.is_ok_and(||(v : &int) => { return *v == 5 })) {
        env.error("Result.is_ok_and smoke")
    }
    if(!Result.Err<int, int>(9).is_err_and(||(e : &int) => { return *e == 9 })) {
        env.error("Result.is_err_and smoke")
    }
}

// B-18 regression (A19DropTracked): lambda moved aggregate parameter in the
// Option.map / result_or_else paths must preserve the payload and drop once.
@test
public func a_additions_lambda_moved_payload_params(env : &mut TestEnv) {
    a19_reset_drops()
    {
        var opt = Option.Some<A19DropTracked>(A19DropTracked { id : 7 })
        var mapped = opt.map<A19DropTracked>(||(v : A19DropTracked) => {
            return v
        })
        if(opt is Option.Some || mapped is Option.None) {
            env.error("lambda Option.map Some receiver/result")
            return
        }
        var Some(mv) = mapped else unsafe { unreachable }
        if(mv.id != 7 || unsafe(a19_drops) != 0 || unsafe(a19_drop_sum) != 0) {
            env.error("lambda Option.map moved payload mismatch")
        }
    }
    if(unsafe(a19_drops) != 1 || unsafe(a19_drop_sum) != 7) {
        env.error("lambda Option.map payload must drop once")
    }

    a19_reset_drops()
    {
        var bump = 0
        var opt = Option.Some<A19DropTracked>(A19DropTracked { id : 8 })
        var mapped = opt.map<A19DropTracked>(|bump|(v : A19DropTracked) => {
            return A19DropTracked { id : v.id + bump }
        })
        var Some(mv) = mapped else unsafe { unreachable }
        // New payload constructed by the callback: input payload is consumed
        // and dropped once while the result remains live.
        if(mv.id != 8 || unsafe(a19_drops) != 1 || unsafe(a19_drop_sum) != 8) {
            env.error("capturing lambda Option.map moved payload mismatch")
        }
    }
    if(unsafe(a19_drops) != 2 || unsafe(a19_drop_sum) != 16) {
        env.error("capturing lambda Option.map payload/result must each drop once")
    }

    a19_reset_drops()
    {
        var err_res = Result.Err<int, A19DropTracked>(A19DropTracked { id : 11 })
        var recovered = result_or_else<int, A19DropTracked, A19DropTracked>(err_res, ||(e : A19DropTracked) => {
            return Result.Err<int, A19DropTracked>(e)
        })
        if(!(recovered is Result.Err)) {
            env.error("lambda result_or_else moved error must stay Err")
            return
        }
        var Err(ev) = recovered else unsafe { unreachable }
        if(ev.id != 11 || unsafe(a19_drops) != 0) {
            env.error("lambda result_or_else moved error mismatch")
        }
    }
    if(unsafe(a19_drops) != 1 || unsafe(a19_drop_sum) != 11) {
        env.error("lambda result_or_else error payload must drop once")
    }
}

// B-22 regression: a local lambda-valued variable called directly must use the
// plain function-pointer ABI (no hidden `void*` data pointer) unless it is a
// capturing callable instance; aggregate-typed parameters keep the hidden
// pointer ABI while the bound parameter place holds the value.
@test
public func a_additions_lambda_local_variable_direct_call(env : &mut TestEnv) {
    var add_one = ||(x : int) => { return x + 1 }
    if(add_one(41) != 42) {
        env.error("direct local non-capturing lambda scalar call mismatch")
    }

    a19_reset_drops()
    {
        var identity = ||(x : A19DropTracked) => { return x }
        var moved = identity(A19DropTracked { id : 13 })
        if(moved.id != 13 || unsafe(a19_drops) != 0 || unsafe(a19_drop_sum) != 0) {
            env.error("direct local lambda aggregate identity payload mismatch")
        }
    }
    if(unsafe(a19_drops) != 1 || unsafe(a19_drop_sum) != 13) {
        env.error("direct local lambda aggregate identity must drop once")
    }

    a19_reset_drops()
    var id_of = ||(x : A19DropTracked) => { return x.id }
    if(id_of(A19DropTracked { id : 5 }) != 5) {
        env.error("direct local lambda aggregate parameter read mismatch")
    }
    if(unsafe(a19_drops) != 1 || unsafe(a19_drop_sum) != 5) {
        env.error("direct local lambda aggregate parameter must drop once")
    }

    a19_reset_drops()
    var bias = 4
    var capt = |bias|(x : A19DropTracked) => {
        return A19DropTracked { id : x.id + bias }
    }
    {
        var moved = capt(A19DropTracked { id : 9 })
        if(moved.id != 13 || unsafe(a19_drops) != 1 || unsafe(a19_drop_sum) != 9) {
            env.error("direct local capturing lambda aggregate payload mismatch")
        }
    }
    if(unsafe(a19_drops) != 2 || unsafe(a19_drop_sum) != 22) {
        env.error("direct local capturing lambda input/result must each drop once")
    }
}
