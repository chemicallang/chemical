using namespace std;

@test
public func disjoint_vector_get_disjoint_mut(env : &mut TestEnv) {
    var v = vector<int>()
    v.push(1)
    v.push(2)
    v.push(3)
    v.push(4)

    var r = v.get_disjoint_mut(0u, 2u)
    if(r is mut_pair.Absent) { env.error("vector get_disjoint_mut in range"); return }
    if(!r.is_present() || r.is_absent()) { env.error("mut_pair Present predicates") }
    var Present(a, b) = r else unsafe { unreachable }
    *a = 10
    *b = 30
    if(v.at(0u) != 10 || v.at(2u) != 30) { env.error("vector get_disjoint_mut writes") }

    // Reverse order is distinct too.
    var rev = v.get_disjoint_mut(3u, 1u)
    if(rev is mut_pair.Absent) { env.error("vector get_disjoint_mut reverse"); return }
    var Present(ra, rb) = rev else unsafe { unreachable }
    *ra = 40
    *rb = 20
    if(v.at(3u) != 40 || v.at(1u) != 20) { env.error("vector get_disjoint_mut reverse writes") }

    // Equal indices and both out-of-bounds positions are rejected.
    if(v.get_disjoint_mut(1u, 1u) is mut_pair.Present) { env.error("vector get_disjoint_mut same index") }
    if(v.get_disjoint_mut(4u, 0u) is mut_pair.Present) { env.error("vector get_disjoint_mut oob i") }
    if(v.get_disjoint_mut(0u, 4u) is mut_pair.Present) { env.error("vector get_disjoint_mut oob j") }

    // Empty and single-element edges.
    var empty = vector<int>()
    if(empty.get_disjoint_mut(0u, 0u) is mut_pair.Present) { env.error("empty vector disjoint present") }
    if(empty.get_disjoint_mut(0u, 1u) is mut_pair.Present) { env.error("empty vector disjoint oob") }
    var one = vector<int>()
    one.push(7)
    if(one.get_disjoint_mut(0u, 0u) is mut_pair.Present) { env.error("single vector disjoint same") }
    if(one.get_disjoint_mut(0u, 1u) is mut_pair.Present) { env.error("single vector disjoint oob") }
}

@test
public func disjoint_vector_split_at_mut(env : &mut TestEnv) {
    var v = vector<int>()
    v.push(1)
    v.push(2)
    v.push(3)
    v.push(4)

    var split = v.split_at_mut(2u)
    if(split is Option.None) { env.error("vector split_at_mut in range"); return }
    var Some(parts) = split else unsafe { unreachable }
    if(parts.first.size() != 2 || parts.second.size() != 2) { env.error("vector split_at_mut sizes") }
    parts.first.set(0u, 11)
    parts.first.set(1u, 12)
    parts.second.set(0u, 31)
    parts.second.set(1u, 32)
    if(v.at(0u) != 11 || v.at(1u) != 12 || v.at(2u) != 31 || v.at(3u) != 32) {
        env.error("vector split_at_mut writes both halves")
    }

    var at_start = v.split_at_mut(0u)
    if(at_start is Option.None) { env.error("vector split_at_mut 0"); return }
    var Some(start_parts) = at_start else unsafe { unreachable }
    if(start_parts.first.size() != 0 || start_parts.second.size() != 4) {
        env.error("vector split_at_mut 0 sizes")
    }
    start_parts.second.set(3u, 44)
    if(v.at(3u) != 44) { env.error("vector split_at_mut 0 write") }

    var at_end = v.split_at_mut(4u)
    if(at_end is Option.None) { env.error("vector split_at_mut end"); return }
    var Some(end_parts) = at_end else unsafe { unreachable }
    if(end_parts.first.size() != 4 || end_parts.second.size() != 0) {
        env.error("vector split_at_mut end sizes")
    }
    end_parts.first.set(0u, 55)
    if(v.at(0u) != 55) { env.error("vector split_at_mut end write") }

    var oob = v.split_at_mut(5u)
    if(oob is Option.Some) { env.error("vector split_at_mut oob must be None") }

    var empty = vector<int>()
    var empty_split = empty.split_at_mut(0u)
    if(empty_split is Option.None) { env.error("empty vector split_at_mut 0"); return }
    var Some(empty_parts) = empty_split else unsafe { unreachable }
    if(empty_parts.first.size() != 0 || empty_parts.second.size() != 0) {
        env.error("empty vector split_at_mut sizes")
    }
}

@test
public func disjoint_mut_span_apis(env : &mut TestEnv) {
    var arr : [5]int = [1, 2, 3, 4, 5]
    var view : &mut [int] = &mut arr

    var r = view.get_disjoint_mut(1u, 4u)
    if(r is mut_pair.Absent) { env.error("mut_span get_disjoint_mut in range"); return }
    var Present(a, b) = r else unsafe { unreachable }
    *a = 20
    *b = 50
    if(arr[1] != 20 || arr[4] != 50) { env.error("mut_span get_disjoint_mut writes") }

    if(view.get_disjoint_mut(2u, 2u) is mut_pair.Present) { env.error("mut_span disjoint same index") }
    if(view.get_disjoint_mut(5u, 0u) is mut_pair.Present) { env.error("mut_span disjoint oob i") }
    if(view.get_disjoint_mut(0u, 5u) is mut_pair.Present) { env.error("mut_span disjoint oob j") }

    var split = view.split_at_mut(2u)
    if(split is Option.None) { env.error("mut_span split_at_mut in range"); return }
    var Some(parts) = split else unsafe { unreachable }
    if(parts.first.size() != 2 || parts.second.size() != 3) { env.error("mut_span split_at_mut sizes") }
    parts.first.set(0u, 10)
    parts.second.set(2u, 55)
    if(arr[0] != 10 || arr[4] != 55) { env.error("mut_span split_at_mut writes both halves") }

    if(view.split_at_mut(6u) is Option.Some) { env.error("mut_span split_at_mut oob") }

    // Existing panicking split_at remains available with its original result.
    var legacy = view.split_at(1u)
    legacy.first.set(0u, 9)
    if(arr[0] != 9) { env.error("mut_span legacy split_at") }

    var chunks = view.chunks_mut(2u)
    if(chunks.size() != 3 || chunks.empty()) { env.error("mut_span chunks_mut size") }
    var index = 0u
    while(true) {
        var next_chunk = chunks.next()
        if(next_chunk is Option.None) { break }
        var Some(chunk) = next_chunk else unsafe { unreachable }
        chunk.set(0u, 100 + (index as int))
        index += 1u
    }
    if(index != 3u || arr[0] != 100 || arr[2] != 101 || arr[4] != 102) {
        env.error("mut_span chunks_mut sequential writes")
    }
    if(chunks.next() is Option.Some) { env.error("mut_span chunks_mut exhausted") }

    var empty_vec = vector<int>()
    var empty_view : &mut [int] = &mut empty_vec
    var empty_chunks = empty_view.chunks_mut(2u)
    if(!empty_chunks.empty() || empty_chunks.next() is Option.Some) {
        env.error("mut_span chunks_mut empty")
    }
}

@test
public func disjoint_vector_chunks_mut(env : &mut TestEnv) {
    var v = vector<int>()
    v.push(1)
    v.push(2)
    v.push(3)
    v.push(4)
    v.push(5)

    var chunks = v.chunks_mut(2u)
    if(chunks.size() != 3 || !chunks.has_next()) { env.error("vector chunks_mut size") }
    var index = 0u
    while(true) {
        var next_chunk = chunks.next()
        if(next_chunk is Option.None) { break }
        var Some(chunk) = next_chunk else unsafe { unreachable }
        var j = 0u
        while(j < chunk.size()) {
            chunk.set(j, 100 + (index as int))
            j += 1u
        }
        index += 1u
    }
    if(index != 3u) { env.error("vector chunks_mut count") }
    if(v.at(0u) != 100 || v.at(1u) != 100 || v.at(4u) != 102) {
        env.error("vector chunks_mut writes")
    }
    if(chunks.next() is Option.Some) { env.error("vector chunks_mut exhausted") }

    var empty = vector<int>()
    var empty_chunks = empty.chunks_mut(3u)
    if(!empty_chunks.empty() || empty_chunks.next() is Option.Some) {
        env.error("vector chunks_mut empty")
    }
    var one = vector<int>()
    one.push(7)
    var one_chunks = one.chunks_mut(8u)
    if(one_chunks.size() != 1) { env.error("vector chunks_mut wide size") }
    var only = one_chunks.next()
    if(only is Option.None) { env.error("vector chunks_mut wide chunk") ; return }
    var Some(only_chunk) = only else unsafe { unreachable }
    if(only_chunk.size() != 1) { env.error("vector chunks_mut wide chunk size") }
    only_chunk.set(0u, 8)
    if(one.at(0u) != 8) { env.error("vector chunks_mut wide write") }
    if(one_chunks.next() is Option.Some) { env.error("vector chunks_mut wide exhausted") }
}

@test
public func disjoint_deque_apis(env : &mut TestEnv) {
    var d = deque<int>()
    for(var i : size_t = 0u; i < 8u; i++) { d.push(i as int) }

    var r = d.get_disjoint_mut(0u, 7u)
    if(r is mut_pair.Absent) { env.error("deque get_disjoint_mut in range"); return }
    var Present(a, b) = r else unsafe { unreachable }
    *a = 50
    *b = 100
    if(*d.get_ref(0u) != 50 || *d.get_ref(7u) != 100) { env.error("deque get_disjoint_mut writes") }

    // Across a block boundary (DEQUE_CHUNK_SIZE is 4).
    var cross = d.get_disjoint_mut(3u, 4u)
    if(cross is mut_pair.Absent) { env.error("deque get_disjoint_mut cross block"); return }
    var Present(ca, cb) = cross else unsafe { unreachable }
    *ca = 30
    *cb = 40
    if(*d.get_ref(3u) != 30 || *d.get_ref(4u) != 40) { env.error("deque cross block writes") }

    if(d.get_disjoint_mut(2u, 2u) is mut_pair.Present) { env.error("deque disjoint same index") }
    if(d.get_disjoint_mut(8u, 0u) is mut_pair.Present) { env.error("deque disjoint oob i") }
    if(d.get_disjoint_mut(0u, 8u) is mut_pair.Present) { env.error("deque disjoint oob j") }

    var empty = deque<int>()
    if(empty.get_disjoint_mut(0u, 0u) is mut_pair.Present) { env.error("empty deque disjoint present") }
    if(empty.get_disjoint_mut(0u, 1u) is mut_pair.Present) { env.error("empty deque disjoint oob") }
    var one = deque<int>()
    one.push(5)
    if(one.get_disjoint_mut(0u, 0u) is mut_pair.Present) { env.error("single deque disjoint same") }
    if(one.get_disjoint_mut(0u, 1u) is mut_pair.Present) { env.error("single deque disjoint oob") }
}

@test
public func disjoint_map_get_disjoint_mut(env : &mut TestEnv) {
    var m = unordered_map<int, int>()
    m.insert(1, 10)
    m.insert(2, 20)
    m.insert(3, 30)
    var k1 = 1
    var k2 = 2
    var k1_again = 1
    var missing = 9

    var r = m.get_disjoint_mut(&k1, &k2)
    if(r is mut_pair.Absent) { env.error("unordered_map get_disjoint_mut present"); return }
    if(!r.is_present() || r.is_absent()) { env.error("unordered_map mut_pair predicates") }
    var Present(a, b) = r else unsafe { unreachable }
    *a = 11
    *b = 22
    if(*m.at(&k1) != 11 || *m.at(&k2) != 22) { env.error("unordered_map get_disjoint_mut writes") }

    if(m.get_disjoint_mut(&k1, &k1_again) is mut_pair.Present) {
        env.error("unordered_map get_disjoint_mut equal keys")
    }
    if(m.get_disjoint_mut(&k1, &missing) is mut_pair.Present) {
        env.error("unordered_map get_disjoint_mut missing key")
    }
    if(m.get_disjoint_mut(&missing, &missing) is mut_pair.Present) {
        env.error("unordered_map get_disjoint_mut missing equal")
    }

    var o = ordered_map<int, int>()
    o.insert(1, 10)
    o.insert(2, 20)
    o.insert(3, 30)
    var orr = o.get_disjoint_mut(&k1, &k2)
    if(orr is mut_pair.Absent) { env.error("ordered_map get_disjoint_mut present"); return }
    var Present(oa, ob) = orr else unsafe { unreachable }
    *oa = 12
    *ob = 24
    if(*o.at(&k1) != 12 || *o.at(&k2) != 24) { env.error("ordered_map get_disjoint_mut writes") }
    if(o.get_disjoint_mut(&k1, &k1_again) is mut_pair.Present) {
        env.error("ordered_map get_disjoint_mut equal keys")
    }
    if(o.get_disjoint_mut(&k1, &missing) is mut_pair.Present) {
        env.error("ordered_map get_disjoint_mut missing key")
    }
}
