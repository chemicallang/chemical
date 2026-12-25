// A1.6 arena / generational-arena borrow-checker and escape tests.
// Every live reference returned by get/get_mut/get_disjoint_mut keeps the
// arena loan, so mutation/clear/reset/remove/replace/set/alloc/insert while
// the reference is still used must fail SAFE-BORROW-001. References also may
// not escape the function that owns the local arena (SAFE-LIFE-001).

@test
func neg_gen_arena_borrow_loans(env : &mut TestEnv) {
    var get_clear = "using namespace std;\npublic func main() : int {\n    var a = GenArena<int>()\n    var h = a.insert(10)\n    var r = a.get(h)\n    a.clear()\n    var out = 0\n    if(r is Option.Some) { var Some(x) = r else unsafe { unreachable }; out = *x }\n    return out\n}\n"
    expect_compile_error_with_mod(env, "arena_gen_get_clear", get_clear, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var get_remove = "using namespace std;\npublic func main() : int {\n    var a = GenArena<int>()\n    var h = a.insert(10)\n    var r = a.get(h)\n    var rm = a.remove(h)\n    var out = 0\n    if(r is Option.Some) { var Some(x) = r else unsafe { unreachable }; out = *x }\n    return out\n}\n"
    expect_compile_error_with_mod(env, "arena_gen_get_remove", get_remove, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var get_insert = "using namespace std;\npublic func main() : int {\n    var a = GenArena<int>()\n    var h = a.insert(10)\n    var r = a.get(h)\n    a.insert(20)\n    var out = 0\n    if(r is Option.Some) { var Some(x) = r else unsafe { unreachable }; out = *x }\n    return out\n}\n"
    expect_compile_error_with_mod(env, "arena_gen_get_insert", get_insert, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var get_getmut = "using namespace std;\npublic func main() : int {\n    var a = GenArena<int>()\n    var h = a.insert(10)\n    var r = a.get(h)\n    var m = a.get_mut(h)\n    var out = 0\n    if(r is Option.Some) { var Some(x) = r else unsafe { unreachable }; out = *x }\n    return out\n}\n"
    expect_compile_error_with_mod(env, "arena_gen_get_getmut", get_getmut, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var getmut_clear = "using namespace std;\npublic func main() : int {\n    var a = GenArena<int>()\n    var h = a.insert(10)\n    var r = a.get_mut(h)\n    if(r is arena_mut.Absent) { return 1 }\n    var Present(v) = r else unsafe { unreachable }\n    *v = 11\n    a.clear()\n    *v = 12\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "arena_gen_getmut_clear", getmut_clear, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var getmut_remove = "using namespace std;\npublic func main() : int {\n    var a = GenArena<int>()\n    var h = a.insert(10)\n    var r = a.get_mut(h)\n    if(r is arena_mut.Absent) { return 1 }\n    var Present(v) = r else unsafe { unreachable }\n    var rm = a.remove(h)\n    *v = 12\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "arena_gen_getmut_remove", getmut_remove, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var getmut_insert = "using namespace std;\npublic func main() : int {\n    var a = GenArena<int>()\n    var h = a.insert(10)\n    var r = a.get_mut(h)\n    if(r is arena_mut.Absent) { return 1 }\n    var Present(v) = r else unsafe { unreachable }\n    a.insert(20)\n    *v = 12\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "arena_gen_getmut_insert", getmut_insert, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var getmut_getmut = "using namespace std;\npublic func main() : int {\n    var a = GenArena<int>()\n    var h = a.insert(10)\n    var r = a.get_mut(h)\n    if(r is arena_mut.Absent) { return 1 }\n    var Present(v) = r else unsafe { unreachable }\n    var r2 = a.get_mut(h)\n    *v = 12\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "arena_gen_getmut_getmut", getmut_getmut, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var disjoint_clear = "using namespace std;\npublic func main() : int {\n    var a = GenArena<int>()\n    var h1 = a.insert(10)\n    var h2 = a.insert(20)\n    var r = a.get_disjoint_mut(h1, h2)\n    if(r is mut_pair.Absent) { return 1 }\n    var Present(x, y) = r else unsafe { unreachable }\n    a.clear()\n    *x = 11\n    *y = 22\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "arena_gen_disjoint_clear", disjoint_clear, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var disjoint_remove = "using namespace std;\npublic func main() : int {\n    var a = GenArena<int>()\n    var h1 = a.insert(10)\n    var h2 = a.insert(20)\n    var r = a.get_disjoint_mut(h1, h2)\n    if(r is mut_pair.Absent) { return 1 }\n    var Present(x, y) = r else unsafe { unreachable }\n    var rm = a.remove(h1)\n    *x = 11\n    *y = 22\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "arena_gen_disjoint_remove", disjoint_remove, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var disjoint_insert = "using namespace std;\npublic func main() : int {\n    var a = GenArena<int>()\n    var h1 = a.insert(10)\n    var h2 = a.insert(20)\n    var r = a.get_disjoint_mut(h1, h2)\n    if(r is mut_pair.Absent) { return 1 }\n    var Present(x, y) = r else unsafe { unreachable }\n    a.insert(30)\n    *x = 11\n    *y = 22\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "arena_gen_disjoint_insert", disjoint_insert, "SAFE-BORROW-001", NEG_MOD_STD_CORE)
}

@test
func neg_arena_borrow_loans(env : &mut TestEnv) {
    var get_clear = "using namespace std;\npublic func main() : int {\n    var a = Arena<int>()\n    var i = a.alloc(10)\n    var r = a.get(i)\n    a.clear()\n    var out = 0\n    if(r is Option.Some) { var Some(x) = r else unsafe { unreachable }; out = *x }\n    return out\n}\n"
    expect_compile_error_with_mod(env, "arena_get_clear", get_clear, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var get_reset = "using namespace std;\npublic func main() : int {\n    var a = Arena<int>()\n    var i = a.alloc(10)\n    var r = a.get(i)\n    a.reset()\n    var out = 0\n    if(r is Option.Some) { var Some(x) = r else unsafe { unreachable }; out = *x }\n    return out\n}\n"
    expect_compile_error_with_mod(env, "arena_get_reset", get_reset, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var get_alloc = "using namespace std;\npublic func main() : int {\n    var a = Arena<int>()\n    var i = a.alloc(10)\n    var r = a.get(i)\n    a.alloc(20)\n    var out = 0\n    if(r is Option.Some) { var Some(x) = r else unsafe { unreachable }; out = *x }\n    return out\n}\n"
    expect_compile_error_with_mod(env, "arena_get_alloc", get_alloc, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var get_remove = "using namespace std;\npublic func main() : int {\n    var a = Arena<int>()\n    var i = a.alloc(10)\n    var r = a.get(i)\n    var rm = a.remove(i)\n    var out = 0\n    if(r is Option.Some) { var Some(x) = r else unsafe { unreachable }; out = *x }\n    return out\n}\n"
    expect_compile_error_with_mod(env, "arena_get_remove", get_remove, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var get_replace = "using namespace std;\npublic func main() : int {\n    var a = Arena<int>()\n    var i = a.alloc(10)\n    var r = a.get(i)\n    a.replace(i, 20)\n    var out = 0\n    if(r is Option.Some) { var Some(x) = r else unsafe { unreachable }; out = *x }\n    return out\n}\n"
    expect_compile_error_with_mod(env, "arena_get_replace", get_replace, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var get_set = "using namespace std;\npublic func main() : int {\n    var a = Arena<int>()\n    var i = a.alloc(10)\n    var r = a.get(i)\n    a.set(i, 20)\n    var out = 0\n    if(r is Option.Some) { var Some(x) = r else unsafe { unreachable }; out = *x }\n    return out\n}\n"
    expect_compile_error_with_mod(env, "arena_get_set", get_set, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var get_getmut = "using namespace std;\npublic func main() : int {\n    var a = Arena<int>()\n    var i = a.alloc(10)\n    var r = a.get(i)\n    var m = a.get_mut(i)\n    var out = 0\n    if(r is Option.Some) { var Some(x) = r else unsafe { unreachable }; out = *x }\n    return out\n}\n"
    expect_compile_error_with_mod(env, "arena_get_getmut", get_getmut, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var getmut_reset = "using namespace std;\npublic func main() : int {\n    var a = Arena<int>()\n    var i = a.alloc(10)\n    var r = a.get_mut(i)\n    if(r is arena_mut.Absent) { return 1 }\n    var Present(v) = r else unsafe { unreachable }\n    a.reset()\n    *v = 12\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "arena_getmut_reset", getmut_reset, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var getmut_clear = "using namespace std;\npublic func main() : int {\n    var a = Arena<int>()\n    var i = a.alloc(10)\n    var r = a.get_mut(i)\n    if(r is arena_mut.Absent) { return 1 }\n    var Present(v) = r else unsafe { unreachable }\n    a.clear()\n    *v = 12\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "arena_getmut_clear", getmut_clear, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var getmut_remove = "using namespace std;\npublic func main() : int {\n    var a = Arena<int>()\n    var i = a.alloc(10)\n    var r = a.get_mut(i)\n    if(r is arena_mut.Absent) { return 1 }\n    var Present(v) = r else unsafe { unreachable }\n    var rm = a.remove(i)\n    *v = 12\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "arena_getmut_remove", getmut_remove, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var getmut_alloc = "using namespace std;\npublic func main() : int {\n    var a = Arena<int>()\n    var i = a.alloc(10)\n    var r = a.get_mut(i)\n    if(r is arena_mut.Absent) { return 1 }\n    var Present(v) = r else unsafe { unreachable }\n    a.alloc(20)\n    *v = 12\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "arena_getmut_alloc", getmut_alloc, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var getmut_replace = "using namespace std;\npublic func main() : int {\n    var a = Arena<int>()\n    var i = a.alloc(10)\n    var r = a.get_mut(i)\n    if(r is arena_mut.Absent) { return 1 }\n    var Present(v) = r else unsafe { unreachable }\n    var old = a.replace(i, 20)\n    *v = 12\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "arena_getmut_replace", getmut_replace, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var getmut_set = "using namespace std;\npublic func main() : int {\n    var a = Arena<int>()\n    var i = a.alloc(10)\n    var r = a.get_mut(i)\n    if(r is arena_mut.Absent) { return 1 }\n    var Present(v) = r else unsafe { unreachable }\n    a.set(i, 20)\n    *v = 12\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "arena_getmut_set", getmut_set, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var getmut_getmut = "using namespace std;\npublic func main() : int {\n    var a = Arena<int>()\n    var i = a.alloc(10)\n    var r = a.get_mut(i)\n    if(r is arena_mut.Absent) { return 1 }\n    var Present(v) = r else unsafe { unreachable }\n    var r2 = a.get_mut(i)\n    *v = 12\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "arena_getmut_getmut", getmut_getmut, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var disjoint_reset = "using namespace std;\npublic func main() : int {\n    var a = Arena<int>()\n    var i1 = a.alloc(10)\n    var i2 = a.alloc(20)\n    var r = a.get_disjoint_mut(i1, i2)\n    if(r is mut_pair.Absent) { return 1 }\n    var Present(x, y) = r else unsafe { unreachable }\n    a.reset()\n    *x = 11\n    *y = 22\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "arena_disjoint_reset", disjoint_reset, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var disjoint_clear = "using namespace std;\npublic func main() : int {\n    var a = Arena<int>()\n    var i1 = a.alloc(10)\n    var i2 = a.alloc(20)\n    var r = a.get_disjoint_mut(i1, i2)\n    if(r is mut_pair.Absent) { return 1 }\n    var Present(x, y) = r else unsafe { unreachable }\n    a.clear()\n    *x = 11\n    *y = 22\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "arena_disjoint_clear", disjoint_clear, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var disjoint_alloc = "using namespace std;\npublic func main() : int {\n    var a = Arena<int>()\n    var i1 = a.alloc(10)\n    var i2 = a.alloc(20)\n    var r = a.get_disjoint_mut(i1, i2)\n    if(r is mut_pair.Absent) { return 1 }\n    var Present(x, y) = r else unsafe { unreachable }\n    a.alloc(30)\n    *x = 11\n    *y = 22\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "arena_disjoint_alloc", disjoint_alloc, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var disjoint_remove = "using namespace std;\npublic func main() : int {\n    var a = Arena<int>()\n    var i1 = a.alloc(10)\n    var i2 = a.alloc(20)\n    var r = a.get_disjoint_mut(i1, i2)\n    if(r is mut_pair.Absent) { return 1 }\n    var Present(x, y) = r else unsafe { unreachable }\n    var rm = a.remove(i1)\n    *x = 11\n    *y = 22\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "arena_disjoint_remove", disjoint_remove, "SAFE-BORROW-001", NEG_MOD_STD_CORE)
}

@test
func neg_arena_reference_escape(env : &mut TestEnv) {
    var escape_get = "using namespace std;\nfunc bad() : Option<&int> {\n    var a = Arena<int>()\n    var i = a.alloc(1)\n    return a.get(i)\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "arena_escape_get", escape_get, "SAFE-LIFE-001", NEG_MOD_STD_CORE)

    var escape_gen_get = "using namespace std;\nfunc bad() : Option<&int> {\n    var g = GenArena<int>()\n    var h = g.insert(1)\n    return g.get(h)\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "arena_gen_escape_get", escape_gen_get, "SAFE-LIFE-001", NEG_MOD_STD_CORE)

    var escape_getmut = "using namespace std;\nfunc bad() : arena_mut<int> {\n    var a = Arena<int>()\n    var i = a.alloc(1)\n    return a.get_mut(i)\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "arena_escape_getmut", escape_getmut, "SAFE-LIFE-001", NEG_MOD_STD_CORE)
}
