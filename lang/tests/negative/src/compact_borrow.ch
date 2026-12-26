// A1.8 compact library type borrow-checker and escape tests.
// Gets/get_mut on CompactVec and views returned by VarString keep the receiver
// loan, so mutation/reallocation/clear while a reference is still used must
// fail SAFE-BORROW-001. References/views also may not escape the function that
// owns the local compact container (SAFE-LIFE-001).

@test
func neg_compact_vec_borrow_loans(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var get_clear = "using namespace std;\npublic func main() : int {\n    var v = CompactVec<int>()\n    v.push(1)\n    var r = v.get(0u)\n    v.clear()\n    var out = 0\n    if(r is Option.Some) { var Some(x) = r else unsafe { unreachable }; out = *x }\n    return out\n}\n"
    expect_compile_error_with_mod(env, "compact_vec_get_clear", get_clear, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var get_push = "using namespace std;\npublic func main() : int {\n    var v = CompactVec<int>()\n    v.push(1)\n    var r = v.get(0u)\n    v.push(2)\n    var out = 0\n    if(r is Option.Some) { var Some(x) = r else unsafe { unreachable }; out = *x }\n    return out\n}\n"
    expect_compile_error_with_mod(env, "compact_vec_get_push", get_push, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var get_insert = "using namespace std;\npublic func main() : int {\n    var v = CompactVec<int>()\n    v.push(1)\n    var r = v.get(0u)\n    v.insert(0u, 2)\n    var out = 0\n    if(r is Option.Some) { var Some(x) = r else unsafe { unreachable }; out = *x }\n    return out\n}\n"
    expect_compile_error_with_mod(env, "compact_vec_get_insert", get_insert, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var get_remove = "using namespace std;\npublic func main() : int {\n    var v = CompactVec<int>()\n    v.push(1)\n    var r = v.get(0u)\n    v.remove(0u)\n    var out = 0\n    if(r is Option.Some) { var Some(x) = r else unsafe { unreachable }; out = *x }\n    return out\n}\n"
    expect_compile_error_with_mod(env, "compact_vec_get_remove", get_remove, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var get_set = "using namespace std;\npublic func main() : int {\n    var v = CompactVec<int>()\n    v.push(1)\n    var r = v.get(0u)\n    v.set(0u, 2)\n    var out = 0\n    if(r is Option.Some) { var Some(x) = r else unsafe { unreachable }; out = *x }\n    return out\n}\n"
    expect_compile_error_with_mod(env, "compact_vec_get_set", get_set, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var get_getmut = "using namespace std;\npublic func main() : int {\n    var v = CompactVec<int>()\n    v.push(1)\n    var r = v.get(0u)\n    var m = v.get_mut(0u)\n    var out = 0\n    if(r is Option.Some) { var Some(x) = r else unsafe { unreachable }; out = *x }\n    return out\n}\n"
    expect_compile_error_with_mod(env, "compact_vec_get_getmut", get_getmut, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var getmut_clear = "using namespace std;\npublic func main() : int {\n    var v = CompactVec<int>()\n    v.push(1)\n    var r = v.get_mut(0u)\n    if(r is compact_mut.Absent) { return 1 }\n    var Present(p) = r else unsafe { unreachable }\n    *p = 11\n    v.clear()\n    *p = 12\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "compact_vec_getmut_clear", getmut_clear, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var getmut_push = "using namespace std;\npublic func main() : int {\n    var v = CompactVec<int>()\n    v.push(1)\n    var r = v.get_mut(0u)\n    if(r is compact_mut.Absent) { return 1 }\n    var Present(p) = r else unsafe { unreachable }\n    v.push(2)\n    *p = 12\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "compact_vec_getmut_push", getmut_push, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var getmut_set = "using namespace std;\npublic func main() : int {\n    var v = CompactVec<int>()\n    v.push(1)\n    var r = v.get_mut(0u)\n    if(r is compact_mut.Absent) { return 1 }\n    var Present(p) = r else unsafe { unreachable }\n    v.set(0u, 5)\n    *p = 12\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "compact_vec_getmut_set", getmut_set, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var getmut_remove = "using namespace std;\npublic func main() : int {\n    var v = CompactVec<int>()\n    v.push(1)\n    var r = v.get_mut(0u)\n    if(r is compact_mut.Absent) { return 1 }\n    var Present(p) = r else unsafe { unreachable }\n    v.remove(0u)\n    *p = 12\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "compact_vec_getmut_remove", getmut_remove, "SAFE-BORROW-001", NEG_MOD_STD_CORE)

    var getmut_getmut = "using namespace std;\npublic func main() : int {\n    var v = CompactVec<int>()\n    v.push(1)\n    var r = v.get_mut(0u)\n    if(r is compact_mut.Absent) { return 1 }\n    var Present(p) = r else unsafe { unreachable }\n    var r2 = v.get_mut(0u)\n    *p = 12\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "compact_vec_getmut_getmut", getmut_getmut, "SAFE-BORROW-001", NEG_MOD_STD_CORE)
}

@test
func neg_compact_reference_escape(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var escape_get = "using namespace std;\nfunc bad() : Option<&int> {\n    var v = CompactVec<int>()\n    v.push(1)\n    return v.get(0u)\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "compact_vec_escape_get", escape_get, "SAFE-LIFE-001", NEG_MOD_STD_CORE)

    var escape_getmut = "using namespace std;\nfunc bad() : compact_mut<int> {\n    var v = CompactVec<int>()\n    v.push(1)\n    return v.get_mut(0u)\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "compact_vec_escape_getmut", escape_getmut, "SAFE-LIFE-001", NEG_MOD_STD_CORE)

    var escape_view = "using namespace std;\nfunc bad() : std::string_view {\n    var s = VarString.from_view(\"abc\")\n    return s.to_view()\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "varstring_escape_view", escape_view, "SAFE-LIFE-001", NEG_MOD_STD_CORE)
}
