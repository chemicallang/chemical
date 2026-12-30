// A1.1 MIR origin-mask enforcement negative/diagnostic tests.
// Stable codes: SAFE-ORIGIN-009 (return origin not permitted by @from),
// SAFE-LIFE-001/004 (local/static escapes), SAFE-BORROW-001 (union loans).

@test
func neg_origin_mask_from_returns_unlisted(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@from(x)\nfunc bad(x : &int, y : &int) : &int { return y }\npublic func main() : int { var a = 1; var b = 2; return *bad(&a, &b) }\n"
    expect_compile_error(env, "origin_mask_from_unlisted", ch, "error[SAFE-ORIGIN-009]")
}

@test
func neg_origin_mask_inferred_union_conflict(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func pick(x : &mut int, y : &mut int) : &mut int { return x }\npublic func main() : int {\n    var a = 1\n    var b = 2\n    var r = pick(&mut a, &mut b)\n    var q = &mut b\n    *q = 9\n    return *r\n}\n"
    expect_compile_error(env, "origin_mask_union_conflict", ch, "SAFE-BORROW-001")
}

@test
func origin_mask_from_narrow_unlisted_not_borrowed_ok(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@from(x)\nfunc keep(x : &mut int, y : &mut int) : &mut int { return x }\npublic func main() : int {\n    var a = 1\n    var b = 2\n    var r = keep(&mut a, &mut b)\n    var q = &mut b\n    *q = 9\n    *r = 7\n    return a + b - 16\n}\n"
    expect_compile_success(env, "origin_mask_narrow_mutation_ok", ch)
}

@test
func neg_origin_mask_from_local_escape(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@from(x)\nfunc bad(x : &int) : &int {\n    var local = 5\n    return &local\n}\npublic func main() : int { var a = 1; return *bad(&a) }\n"
    expect_compile_error(env, "origin_mask_from_local_escape", ch, "SAFE-LIFE-001")
}

@test
func neg_origin_mask_from_static_local_escape(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@from(static)\nfunc bad() : &int {\n    var local = 5\n    return &local\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "origin_mask_static_local_escape", ch, "SAFE-LIFE-004")
}

@test
func neg_origin_mask_from_mixed_returns_unlisted(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@from(x, static)\nfunc bad(x : &int, y : &int) : &int { return y }\npublic func main() : int { var a = 1; var b = 2; return *bad(&a, &b) }\n"
    expect_compile_error(env, "origin_mask_mixed_unlisted", ch, "error[SAFE-ORIGIN-009]")
}

@test
func neg_origin_mask_aggregate_field_mismatch(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Pair {\n    var x : &int\n}\n@from(x)\nfunc bad(x : &Pair, y : &Pair) : &int { return y.x }\npublic func main() : int {\n    var a = 1\n    var b = 2\n    var p = Pair { x : &a }\n    var q = Pair { x : &b }\n    return *bad(&p, &q)\n}\n"
    expect_compile_error(env, "origin_mask_aggregate_mismatch", ch, "error[SAFE-ORIGIN-009]")
}

@test
func neg_origin_mask_explicit_ambiguity_unchanged(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <'a, 'b> bad(x : &'a int, y : &'b int) : &int { return x }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "origin_mask_ambiguity_unchanged", ch, "missing lifetime specifier")
}

@test
func neg_origin_mask_variant_from_unlisted(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "variant V { Present(r : &mut int); Absent() }\n@from(x)\nfunc bad(x : &mut int, y : &mut int) : V { return V.Present(y) }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "origin_mask_variant_from_unlisted", ch, "error[SAFE-ORIGIN-009]")
}

@test
func neg_origin_mask_variant_from_local_escape(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "variant V { Present(r : &mut int); Absent() }\n@from(x)\nfunc bad(x : &mut int, y : &mut int) : V { var local = 5; return V.Present(&mut local) }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "origin_mask_variant_from_local_escape", ch, "SAFE-LIFE-001")
}

@test
func neg_origin_mask_inferred_variant_narrow_conflict(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "variant V { Present(r : &mut int); Absent() }\nstruct Holder {\n    var x : int\n    func wrap(&mut self, other : &mut int) : V { return V.Present(other) }\n}\npublic func main() : int {\n    var h = Holder { x : 1 }\n    var b = 2\n    var v = h.wrap(&mut b)\n    var q = &mut b\n    *q = 7\n    if(v is V.Present) { var Present(r) = v else return 1; return *r }\n    return 0\n}\n"
    expect_compile_error(env, "origin_mask_inferred_variant_conflict", ch, "SAFE-BORROW-001")
}

@test
func neg_origin_mask_named_non_borrow_return(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Plain { var value : int }\n@from(x)\nfunc bad(x : &int, y : &int) : Plain { return Plain { value : 0 } }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "origin_mask_named_non_borrow_return", ch, "SAFE-ORIGIN-006")
}
