// A1.17 additive parallel-loop syntax / static independence negative tests.
// Each case fails at compile time with the stable SAFE-PAR-* diagnostic.

@test
func neg_par_loop_shapes_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // reversed iteration is not accepted for par/simd
    var rev = "func f() : int {\n    var a : [4]int = [1, 2, 3, 4]\n    par for (&mut x in a reversed) { *x = 2 }\n    return 0\n}\npublic func main() : int { return f() }\n"
    expect_compile_error_with_mod(env, "par_reversed", rev, "SAFE-PAR-001", NEG_MOD_STD_CORE)

    // signed counted index
    var signed_i = "func f() : int {\n    var a : [4]int = [1, 2, 3, 4]\n    simd for (var i : int = 0; i < 4; i++) { a[i] = 1 }\n    return 0\n}\npublic func main() : int { return f() }\n"
    expect_compile_error_with_mod(env, "par_signed_index", signed_i, "SAFE-PAR-001", NEG_MOD_STD_CORE)

    // nested par/simd loops
    var nested = "func f() : int {\n    var a : [4]int = [1, 2, 3, 4]\n    par for (&mut x in a) {\n        simd for (&mut y in a) { *y = 1 }\n    }\n    return 0\n}\npublic func main() : int { return f() }\n"
    expect_compile_error_with_mod(env, "par_nested", nested, "SAFE-PAR-001", NEG_MOD_STD_CORE)

    // generic master is rejected (uninstantiated types)
    var gen = "func <T> f(a : [4]T) : int {\n    par for (x in a) { var y = x }\n    return 0\n}\npublic func main() : int { var a : [4]int = [1, 2, 3, 4]; return f<int>(a) }\n"
    expect_compile_error_with_mod(env, "par_generic", gen, "SAFE-PAR-001", NEG_MOD_STD_CORE)

    // custom Iterable (unordered_map) is not a supported partitionable container
    var map_it = "func f() : int {\n    var m = std::unordered_map<int, int>()\n    par for (x in m) { }\n    return 0\n}\npublic func main() : int { return f() }\n"
    expect_compile_error_with_mod(env, "par_iterable", map_it, "SAFE-PAR-001", NEG_MOD_STD_CORE)

    // &mut element binding on immutable span is rejected
    var span_mut = "func f() : int {\n    var v = std::vector<int>()\n    v.push(1)\n    var s = v.as_span()\n    par for (&mut x in s) { }\n    return 0\n}\npublic func main() : int { return f() }\n"
    expect_compile_error_with_mod(env, "par_span_mut", span_mut, "SAFE-PAR-001", NEG_MOD_STD_CORE)
}

@test
func neg_par_loop_unsafe_accesses_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // arbitrary index write (not the loop index)
    var arb = "func f() : int {\n    var a : [4]int = [1, 2, 3, 4]\n    var j : u64 = 1u64\n    simd for (var i : u64 = 0u64; i < 4u64; i++) { a[j] = 1 }\n    return a[0]\n}\npublic func main() : int { return f() }\n"
    expect_compile_error_with_mod(env, "par_arbitrary_index", arb, "SAFE-PAR-002", NEG_MOD_STD_CORE)

    // affine index write a[i + 1]
    var affine = "func f() : int {\n    var a : [4]int = [1, 2, 3, 4]\n    par for (var i : u64 = 0u64; i < 4u64; i++) { a[i + 1u64] = 1 }\n    return a[0]\n}\npublic func main() : int { return f() }\n"
    expect_compile_error_with_mod(env, "par_affine_index", affine, "SAFE-PAR-002", NEG_MOD_STD_CORE)

    // write through a read-only loop element
    var ro = "func f() : int {\n    var a : [4]int = [1, 2, 3, 4]\n    par for (var& x in a) { *x = 2 }\n    return a[0]\n}\npublic func main() : int { return f() }\n"
    expect_compile_error_with_mod(env, "par_readonly_elem", ro, "SAFE-PAR-002", NEG_MOD_STD_CORE)

    // direct access to the iterated container root in the body
    var root = "func f() : int {\n    var a : [4]int = [1, 2, 3, 4]\n    par for (&mut x in a) { a[0] = 2 }\n    return a[0]\n}\npublic func main() : int { return f() }\n"
    expect_compile_error_with_mod(env, "par_root_write", root, "SAFE-PAR-002", NEG_MOD_STD_CORE)

    // write through a captured reference alias
    var alias = "func f() : int {\n    var a : [4]int = [1, 2, 3, 4]\n    var r = &mut a\n    simd for (var i : u64 = 0u64; i < 4u64; i++) { r[i] = 1 }\n    return a[0]\n}\npublic func main() : int { return f() }\n"
    expect_compile_error_with_mod(env, "par_alias_write", alias, "SAFE-PAR-004", NEG_MOD_STD_CORE)

    // captured mutable scalar (reduction not accepted)
    var capture = "func f() : int {\n    var a : [4]int = [1, 2, 3, 4]\n    var sum = 0\n    par for (&mut x in a) { sum += 1 }\n    return sum\n}\npublic func main() : int { return f() }\n"
    expect_compile_error_with_mod(env, "par_captured_write", capture, "SAFE-PAR-003", NEG_MOD_STD_CORE)

    // taking an address/borrow inside the body
    var addr = "func f() : int {\n    var a : [4]int = [1, 2, 3, 4]\n    par for (&mut x in a) { var r = &mut *x; *r = 2 }\n    return a[0]\n}\npublic func main() : int { return f() }\n"
    expect_compile_error_with_mod(env, "par_addr_taken", addr, "SAFE-PAR-004", NEG_MOD_STD_CORE)

    // unverifiable call in body
    var call = "func g(x : int) : int { return x + 1 }\nfunc f() : int {\n    var a : [4]int = [1, 2, 3, 4]\n    par for (&mut x in a) { *x = g(*x) }\n    return a[0]\n}\npublic func main() : int { return f() }\n"
    expect_compile_error_with_mod(env, "par_body_call", call, "SAFE-PAR-005", NEG_MOD_STD_CORE)

    // unsafe expression in body
    var unsafe_body = "func f() : int {\n    var a : [4]int = [1, 2, 3, 4]\n    par for (&mut x in a) { *x = unsafe(*x) }\n    return a[0]\n}\npublic func main() : int { return f() }\n"
    expect_compile_error_with_mod(env, "par_body_unsafe", unsafe_body, "SAFE-PAR-005", NEG_MOD_STD_CORE)

    // control flow exit from parallel body
    var brk = "func f() : int {\n    var a : [4]int = [1, 2, 3, 4]\n    par for (&mut x in a) { break }\n    return 0\n}\npublic func main() : int { return f() }\n"
    expect_compile_error_with_mod(env, "par_body_break", brk, "SAFE-PAR-006", NEG_MOD_STD_CORE)

    // par element type must be Send (Rc is !Send)
    var nonsend = "func f() : int {\n    var v = std::vector<std::Rc<int>>()\n    par for (&mut x in v) { }\n    return 0\n}\npublic func main() : int { return f() }\n"
    expect_compile_error_with_mod(env, "par_non_send", nonsend, "SAFE-PAR-003", NEG_MOD_STD_CORE)

    // par read-only capture must be Sync (Cell is !Sync)
    var nonsync = "func f() : int {\n    var a : [4]int = [1, 2, 3, 4]\n    var c = std::cell(5)\n    par for (&mut x in a) { var y = c }\n    return 0\n}\npublic func main() : int { return f() }\n"
    expect_compile_error_with_mod(env, "par_non_sync_capture", nonsync, "SAFE-PAR-003", NEG_MOD_STD_CORE)
}

@test
func neg_par_loop_chunk_pattern_invalid(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var zero_w = "func f() : int {\n    var v = std::vector<int>()\n    v.push(1)\n    simd for (var i : u64 = 0u64; i < v.chunk_count(0 as size_t); i++) {\n        var c = v.chunk(i as size_t, 0 as size_t)\n        var x = c[0]\n        c[0] = x\n    }\n    return 0\n}\npublic func main() : int { return f() }\n"
    expect_compile_error_with_mod(env, "par_chunk_zero_width", zero_w, "SAFE-PAR-001", NEG_MOD_STD_CORE)

    var mismatch = "func f() : int {\n    var v = std::vector<int>()\n    v.push(1)\n    v.push(2)\n    simd for (var i : u64 = 0u64; i < v.chunk_count(2 as size_t); i++) {\n        var c = v.chunk(i as size_t, 1 as size_t)\n        var x = c[0]\n        c[0] = x\n    }\n    return 0\n}\npublic func main() : int { return f() }\n"
    expect_compile_error_with_mod(env, "par_chunk_width_mismatch", mismatch, "SAFE-PAR-001", NEG_MOD_STD_CORE)

    var ordinal = "func f() : int {\n    var v = std::vector<int>()\n    v.push(1)\n    v.push(2)\n    simd for (var i : u64 = 0u64; i < v.chunk_count(2 as size_t); i++) {\n        var c = v.chunk(0 as size_t, 2 as size_t)\n        var x = c[0]\n        c[0] = x\n    }\n    return 0\n}\npublic func main() : int { return f() }\n"
    expect_compile_error_with_mod(env, "par_chunk_ordinal", ordinal, "SAFE-PAR-002", NEG_MOD_STD_CORE)

    var root = "func f() : int {\n    var v = std::vector<int>()\n    v.push(1)\n    var ms = v.as_mut_span()\n    simd for (var i : u64 = 0u64; i < ms.chunk_count(2 as size_t); i++) {\n        var c = ms.chunk(i as size_t, 2 as size_t)\n        ms[0] = 1\n        var x = c[0]\n        c[0] = x\n    }\n    return 0\n}\npublic func main() : int { return f() }\n"
    expect_compile_error_with_mod(env, "par_chunk_root_access", root, "SAFE-PAR-002", NEG_MOD_STD_CORE)
}
