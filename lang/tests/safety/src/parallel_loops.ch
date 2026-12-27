// A1.17 positive parity/safety tests for par for / simd for / par simd for.
// Accepted loops lower deterministically in sequence; plain for results must
// match bit-for-bit. No threads or runtime helpers are involved.

using std::string;

@test
func parallel_loops_parity_arrays_and_controls(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "struct Pair { var a : int; var b : int }\nfunc plain_counted() : int {\n    var a : [5]int = [1, 2, 3, 4, 5]\n    for (var i : u64 = 0u64; i < 5u64; i++) { a[i] = a[i] * 3 + 1 }\n    var total = 0\n    var i : u64 = 0u64\n    while(i < 5u64) { total += a[i]; i++ }\n    return total\n}\nfunc par_counted() : int {\n    var a : [5]int = [1, 2, 3, 4, 5]\n    par for (var i : u64 = 0u64; i < 5u64; i++) { a[i] = a[i] * 3 + 1 }\n    var total = 0\n    var i : u64 = 0u64\n    while(i < 5u64) { total += a[i]; i++ }\n    return total\n}\nfunc simd_counted() : int {\n    var a : [5]int = [1, 2, 3, 4, 5]\n    simd for (var i : u64 = 0u64; i < 5u64; i++) { a[i] = a[i] * 3 + 1 }\n    var total = 0\n    var i : u64 = 0u64\n    while(i < 5u64) { total += a[i]; i++ }\n    return total\n}\nfunc parsimd_counted() : int {\n    var a : [5]int = [1, 2, 3, 4, 5]\n    par simd for (var i : u64 = 0u64; i < 5u64; i++) { a[i] = a[i] * 3 + 1 }\n    var total = 0\n    var i : u64 = 0u64\n    while(i < 5u64) { total += a[i]; i++ }\n    return total\n}\nfunc plain_elem() : int {\n    var a : [4]Pair = [Pair{a:1,b:2}, Pair{a:3,b:4}, Pair{a:5,b:6}, Pair{a:7,b:8}]\n    for (var x, i in a) { a[i].a = x.a + x.b }\n    var total = 0\n    var i : u64 = 0u64\n    while(i < 4u64) { total += a[i].a; i++ }\n    return total\n}\nfunc par_elem() : int {\n    var a : [4]Pair = [Pair{a:1,b:2}, Pair{a:3,b:4}, Pair{a:5,b:6}, Pair{a:7,b:8}]\n    par for (&mut x, i in a) {\n        var y = x.a + x.b\n        if(i == 1u32) { x.a = y; continue }\n        x.a = y\n    }\n    var total = 0\n    var i : u64 = 0u64\n    while(i < 4u64) { total += a[i].a; i++ }\n    return total\n}\nfunc simd_elem() : int {\n    var a : [4]Pair = [Pair{a:1,b:2}, Pair{a:3,b:4}, Pair{a:5,b:6}, Pair{a:7,b:8}]\n    simd for (&mut x in a) { x.a = x.a + x.b }\n    var total = 0\n    var i : u64 = 0u64\n    while(i < 4u64) { total += a[i].a; i++ }\n    return total\n}\nfunc parsimd_elem() : int {\n    var a : [4]Pair = [Pair{a:1,b:2}, Pair{a:3,b:4}, Pair{a:5,b:6}, Pair{a:7,b:8}]\n    par simd for (&mut x, i in a) { x.a = x.a + x.b }\n    var total = 0\n    var i : u64 = 0u64\n    while(i < 4u64) { total += a[i].a; i++ }\n    return total\n}\nfunc edge_ranges() : int {\n    var one : [1]int = [7]\n    par for (&mut x in one) { *x = *x + 1 }\n    if(one[0] != 8) { return 1 }\n    var a : [3]int = [1, 2, 3]\n    simd for (var i : u64 = 0u64; i < 0u64; i++) { a[i] = 9 }\n    if(a[0] != 1 || a[2] != 3) { return 2 }\n    return 0\n}\npublic func main() : int {\n    var p = plain_counted()\n    if(par_counted() != p || simd_counted() != p || parsimd_counted() != p) { return 1 }\n    var e = plain_elem()\n    if(par_elem() != e || simd_elem() != e || parsimd_elem() != e) { return 2 }\n    if(edge_ranges() != 0) { return 3 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "parallel_loops_parity", ch, &mut out)
    if(rc != 0) {
        env.error("par/simd/par simd loop parity with plain for failed")
    }
}

@test
func parallel_loops_vectors_spans_and_captures(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "using std::vector;\nfunc vectors() : int {\n    var v = vector<int>()\n    v.push(1); v.push(2); v.push(3); v.push(4); v.push(5)\n    par for (&mut x in v) { *x = *x + 1 }\n    var ms = v.as_mut_span()\n    par for (var i : u64 = 0u64; i < ms.size(); i++) {\n        var t = ms[i]\n        ms[i] = t * 2\n    }\n    var scale = 1\n    var out : [5]int = [0, 0, 0, 0, 0]\n    var sp = v.as_span()\n    simd for (var i : u64 = 0u64; i < 5u64; i++) {\n        var s = sp[i]\n        out[i] = s * scale\n    }\n    var total = 0\n    var i : u64 = 0u64\n    while(i < 5u64) { total += out[i]; i++ }\n    return total\n}\nfunc read_only_capture() : int {\n    var a : [4]int = [1, 2, 3, 4]\n    var b : [4]int = [10, 20, 30, 40]\n    var extra = 1\n    par for (&mut x, i in a) { *x = b[i] + extra }\n    var total = 0\n    var i : u64 = 0u64\n    while(i < 4u64) { total += a[i]; i++ }\n    return total\n}\npublic func main() : int {\n    if(vectors() != 40) { return 1 }\n    if(read_only_capture() != 104) { return 2 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "parallel_loops_vectors", ch, &mut out)
    if(rc != 0) {
        env.error("vector/mut_span/span par/simd positive test failed")
    }
}

@test
func parallel_loops_contextual_identifiers_preserved(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "struct Holder { var par : int; var simd : int; var distinct : int }\nfunc par(par : int) : int { return par + 1 }\nfunc distinct(distinct : int) : int { return distinct + 2 }\nfunc locals() : int {\n    var par = 3\n    var simd = 4\n    var distinct = 5\n    return par + simd + distinct\n}\npublic func main() : int {\n    var h = Holder { par : 1, simd : 2, distinct : 3 }\n    if(par(1) != 2) { return 1 }\n    if(distinct(1) != 3) { return 2 }\n    if(h.par + h.simd + h.distinct != 6) { return 3 }\n    if(locals() != 12) { return 4 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "parallel_loops_contextual_ids", ch, &mut out)
    if(rc != 0) {
        env.error("contextual par/simd/distinct identifiers no longer parse as ordinary names")
    }
}
