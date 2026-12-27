// A1.17 `distinct` parameter modifier + call-site disjointness negative tests.

@test
func neg_distinct_call_overlap_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // identical root/range passed twice
    var twice = "func f(distinct a : &mut [4]int, distinct b : &mut [4]int) : int { return a[0] + b[0] }\npublic func main() : int {\n    var a : [4]int = [1, 2, 3, 4]\n    return f(&mut a, &mut a)\n}\n"
    expect_compile_error_with_mod(env, "distinct_same_root", twice, "SAFE-PAR-DIST-001", NEG_MOD_STD_CORE)

    // one marked parameter vs unmarked alias reference
    var alias = "func f(distinct a : &mut [4]int, b : &mut [4]int) : int { return a[0] + b[0] }\npublic func main() : int {\n    var a : [4]int = [1, 2, 3, 4]\n    var r = &mut a\n    return f(&mut a, r)\n}\n"
    expect_compile_error_with_mod(env, "distinct_alias_param", alias, "SAFE-PAR-DIST-001", NEG_MOD_STD_CORE)

    // overlapping constant subviews
    var subviews = "func f(distinct a : std::span<int>, distinct b : std::span<int>) : int { return a.size() as int + b.size() as int }\npublic func main() : int {\n    var v = std::vector<int>()\n    v.push(1); v.push(2); v.push(3); v.push(4)\n    var s = v.as_span()\n    var x = s.subview(0 as size_t, 3 as size_t)\n    var y = s.subview(2 as size_t, 4 as size_t)\n    return f(x, y)\n}\n"
    expect_compile_error_with_mod(env, "distinct_overlap_subviews", subviews, "SAFE-PAR-DIST-001", NEG_MOD_STD_CORE)

    // same field passed twice
    var field = "struct S { var a : int; var b : int }\nfunc f(distinct x : &mut int, distinct y : &mut int) : int { return *x + *y }\npublic func main() : int {\n    var s = S { a : 1, b : 2 }\n    return f(&mut s.a, &mut s.a)\n}\n"
    expect_compile_error_with_mod(env, "distinct_same_field", field, "SAFE-PAR-DIST-001", NEG_MOD_STD_CORE)

    // union fields share storage
    var union_fields = "union U { var a : int; var b : int }\nfunc f(distinct x : &mut int, distinct y : &mut int) : int { return *x + *y }\npublic func main() : int {\n    var u : U\n    unsafe { u.a = 1; u.b = 2 }\n    var ra = unsafe(&mut u.a)\n    var rb = unsafe(&mut u.b)\n    return f(ra, rb)\n}\n"
    expect_compile_error_with_mod(env, "distinct_union_fields", union_fields, "SAFE-PAR-DIST-001", NEG_MOD_STD_CORE)
}

@test
func neg_distinct_unprovable_or_invalid_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // returned reference origin is unknown
    var unknown = "func f(distinct x : &mut int, distinct y : &mut int) : int { return *x + *y }\nfunc mk(p : &mut int) : &mut int { return p }\npublic func main() : int {\n    var a = 1\n    var b = 2\n    var r = mk(&mut a)\n    return f(&mut b, r)\n}\n"
    expect_compile_error_with_mod(env, "distinct_unknown_origin", unknown, "SAFE-PAR-DIST-002", NEG_MOD_STD_CORE)

    // two ordinary parameters cannot be proven disjoint without a distinct contract
    var forward = "func inner(distinct a : std::span<int>, distinct b : std::span<int>) : int { return 0 }\nfunc outer(a : std::span<int>, b : std::span<int>) : int { return inner(a, b) }\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "distinct_unproven_params", forward, "SAFE-PAR-DIST-002", NEG_MOD_STD_CORE)

    // distinct on a scalar parameter is meaningless
    var scalar = "func f(distinct x : int) : int { return x }\npublic func main() : int { return f(1) }\n"
    expect_compile_error_with_mod(env, "distinct_scalar", scalar, "SAFE-PAR-DIST-003", NEG_MOD_STD_CORE)

    // distinct in a generic master is not supported
    var generic = "func <T> f(distinct x : &mut T) : int { return 0 }\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "distinct_generic", generic, "SAFE-PAR-DIST-003", NEG_MOD_STD_CORE)
}
