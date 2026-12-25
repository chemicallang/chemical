// A1.5 cross-feature origin-inference integration negatives.
// Stable diagnostics: SAFE-ORIGIN-009, SAFE-BORROW-001/002, SAFE-LIFE-001/004,
// SAFE-UNSAFE-002, and the preserved explicit-lifetime ambiguity error.

internal func oi_expect_xmod_error(env : &mut TestEnv, name : *char,
                                    provider_ch : *char, consumer_ch : *char,
                                    expected_sub : *char) {
    unsafe {
        var root : [512]char
        var provider : [512]char
        var provider_src : [512]char
        var root_src : [512]char
        unsafe { sprintf(unsafe(&raw mut root[0]), "%s/%s", NEG_WORK_DIR, name) }
        unsafe { sprintf(unsafe(&raw mut provider[0]), "%s/provider", unsafe(&raw root[0])) }
        unsafe { sprintf(unsafe(&raw mut provider_src[0]), "%s/provider/src", unsafe(&raw root[0])) }
        unsafe { sprintf(unsafe(&raw mut root_src[0]), "%s/src", unsafe(&raw root[0])) }
        fs::raw::mkdir(unsafe(&raw root[0]))
        fs::raw::mkdir(unsafe(&raw provider[0]))
        fs::raw::mkdir(unsafe(&raw provider_src[0]))
        fs::raw::mkdir(unsafe(&raw root_src[0]))

        var root_mod : [512]char
        var provider_mod : [512]char
        var provider_lib : [512]char
        var consumer_main : [512]char
        var out_path : [512]char
        unsafe { sprintf(unsafe(&raw mut root_mod[0]), "%s/chemical.mod", unsafe(&raw root[0])) }
        unsafe { sprintf(unsafe(&raw mut provider_mod[0]), "%s/provider/chemical.mod", unsafe(&raw root[0])) }
        unsafe { sprintf(unsafe(&raw mut provider_lib[0]), "%s/provider/src/lib.ch", unsafe(&raw root[0])) }
        unsafe { sprintf(unsafe(&raw mut consumer_main[0]), "%s/src/test.ch", unsafe(&raw root[0])) }
        unsafe { sprintf(unsafe(&raw mut out_path[0]), "%s/out.exe", unsafe(&raw root[0])) }
        write_file(unsafe(&raw mut root_mod[0]), "module neg_test\nsource \"src\"\nimport cstd\nimport std\nimport core\nimport \"./provider\"\n")
        write_file(unsafe(&raw mut provider_mod[0]), "module provider\nsource \"src\"\nimport core\n")
        write_file(unsafe(&raw mut provider_lib[0]), provider_ch)
        write_file(unsafe(&raw mut consumer_main[0]), consumer_ch)

        var rc = run_compiler_capture(unsafe(&raw mut root_mod[0]), unsafe(&raw mut out_path[0]),
                                      unsafe(&raw mut g_neg_capture_buf[0]),
                                      NEG_CAPTURE_BUF_SIZE)
        var out_view = unsafe(&raw g_neg_capture_buf[0])
        var has_error = string_contains(out_view, "error:") || string_contains(out_view, "error[")
        var has_sub = if(unsafe(strlen(expected_sub)) == 0) true
                      else string_contains(out_view, expected_sub)
        if(rc == 0) {
            env.error("expected cross-module compiler error but it succeeded")
            neg_debug_print(name, unsafe(&raw g_neg_capture_buf[0]))
        } else if(!has_error) {
            env.error("expected compiler error but did not find one")
            neg_debug_print(name, unsafe(&raw g_neg_capture_buf[0]))
        } else if(!has_sub) {
            env.error("expected error substring not found in output")
            neg_debug_print(name, unsafe(&raw g_neg_capture_buf[0]))
        }
        cleanup_test_dir(NEG_WORK_DIR, name)
    }
}

@test
func neg_origin_integration_xmod_union_mutation_first(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var provider = "public func pick_mod(x : &mut int, y : &mut int) : &mut int { return x }\n"
    var consumer = "public func main() : int {\n    var a = 1\n    var b = 2\n    var r = pick_mod(&mut a, &mut b)\n    var q = &mut a\n    *q = 9\n    return *r\n}\n"
    oi_expect_xmod_error(env, "oi_xmod_union_mut_first", provider, consumer, "SAFE-BORROW-001")
}

@test
func neg_origin_integration_xmod_union_mutation_second(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var provider = "public func pick_mod(x : &mut int, y : &mut int) : &mut int { return x }\n"
    var consumer = "public func main() : int {\n    var a = 1\n    var b = 2\n    var r = pick_mod(&mut a, &mut b)\n    var q = &mut b\n    *q = 9\n    return *r\n}\n"
    oi_expect_xmod_error(env, "oi_xmod_union_mut_second", provider, consumer, "SAFE-BORROW-001")
}

@test
func neg_origin_integration_xmod_from_unlisted(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var provider = "@from(x)\npublic func bad_mod(x : &int, y : &int) : &int { return y }\n"
    var consumer = "public func main() : int { var a = 1; var b = 2; return *bad_mod(&a, &b) }\n"
    oi_expect_xmod_error(env, "oi_xmod_from_unlisted", provider, consumer, "SAFE-ORIGIN-009")
}

@test
func neg_origin_integration_xmod_local_escape(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var provider = "public func bad_mod(x : &int) : &int {\n    var local = 5\n    return &local\n}\n"
    var consumer = "public func main() : int { return 0 }\n"
    oi_expect_xmod_error(env, "oi_xmod_local_escape", provider, consumer, "SAFE-LIFE-001")
}

@test
func neg_origin_integration_generic_union_mutation(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <T> pick_g(x : &T, y : &T) : &T { return x }\npublic func main() : int {\n    var a = 1\n    var b = 2\n    var r = pick_g<int>(&a, &b)\n    var q = &mut b\n    *q = 9\n    return *r\n}\n"
    expect_compile_error_with_mod(env, "oi_gen_union_mut", ch, "SAFE-BORROW-001", NEG_MOD_STD_CORE)
}

@test
func neg_origin_integration_generic_from_returns_unlisted(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@from(x)\nfunc <T> bad_g(x : &T, y : &T) : &T { return y }\npublic func main() : int { var a = 1; var b = 2; return *bad_g<int>(&a, &b) }\n"
    expect_compile_error_with_mod(env, "oi_gen_from_unlisted", ch, "SAFE-ORIGIN-009", NEG_MOD_STD_CORE)
}

@test
func neg_origin_integration_generic_local_escape(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <T> bad_g(ignored : &T) : &int {\n    var local = 5\n    return &local\n}\npublic func main() : int { var a = 1; return *bad_g<int>(&a) }\n"
    expect_compile_error_with_mod(env, "oi_gen_local_escape", ch, "SAFE-LIFE-001", NEG_MOD_STD_CORE)
}

@test
func neg_origin_integration_generic_method_union_mutation(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct G<T> {\n    var v : T\n    func pick(&self, y : &T) : &T { return &self.v }\n}\npublic func main() : int {\n    var g = G<int> { v : 5 }\n    var b = 6\n    var r = g.pick(&b)\n    var q = &mut b\n    *q = 9\n    return *r\n}\n"
    expect_compile_error_with_mod(env, "oi_gen_method_mut", ch, "SAFE-BORROW-001", NEG_MOD_STD_CORE)
}

@test
func neg_origin_integration_option_union_mutation(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using std::Option;\nfunc opt_first(x : &int, y : &int) : Option<&int> { return Option.Some(x) }\npublic func main() : int {\n    var a = 1\n    var b = 2\n    var o = opt_first(&a, &b)\n    var q = &mut b\n    *q = 9\n    var Some(r) = o else unsafe { unreachable }\n    return *r\n}\n"
    expect_compile_error_with_mod(env, "oi_option_union_mut", ch, "SAFE-BORROW-001", NEG_MOD_STD_CORE)
}

@test
func neg_origin_integration_option_from_returns_unlisted(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using std::Option;\n@from(x)\nfunc opt_bad(x : &int, y : &int) : Option<&int> { return Option.Some(y) }\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "oi_option_from_unlisted", ch, "SAFE-ORIGIN-009", NEG_MOD_STD_CORE)
}

@test
func neg_origin_integration_option_local_escape(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using std::Option;\nfunc opt_local(x : &int) : Option<&int> {\n    var local = 5\n    return Option.Some(&local)\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "oi_option_local_escape", ch, "SAFE-LIFE-001", NEG_MOD_STD_CORE)
}

@test
func neg_origin_integration_struct_wrapper_union_mutation(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct RefWrap { var r : &int }\nfunc pick_wrap(x : &int, y : &int) : RefWrap { return RefWrap { r : x } }\npublic func main() : int {\n    var a = 1\n    var b = 2\n    var z = pick_wrap(&a, &b)\n    var q = &mut b\n    *q = 9\n    return *z.r\n}\n"
    expect_compile_error_with_mod(env, "oi_struct_union_mut", ch, "SAFE-BORROW-001", NEG_MOD_STD_CORE)
}

@test
func neg_origin_integration_array_refs_union_mutation(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func pick_ref(x : &mut int, y : &mut int) : [2]&mut int { return [x, y] }\npublic func main() : int {\n    var a = 1\n    var b = 2\n    var arr = pick_ref(&mut a, &mut b)\n    var q = &mut b\n    *q = 9\n    return *arr[1]\n}\n"
    expect_compile_error_with_mod(env, "oi_array_union_mut", ch, "SAFE-BORROW-001", NEG_MOD_STD_CORE)
}

@test
func neg_origin_integration_dyn_local_escape(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "interface Getter { func get(&self) : &int }\nstruct Buf {\n    var v : int\n    func get(&self) : &int { return &self.v }\n}\nimpl Getter for Buf { func get(&self) : &int { return &self.v } }\nfunc bad() : &int {\n    var b = Buf { v : 7 }\n    var d : dyn Getter = dyn<Getter>(b)\n    return d.get()\n}\npublic func main() : int { return *bad() }\n"
    expect_compile_error_with_mod(env, "oi_dyn_local_escape", ch, "SAFE-LIFE-001", NEG_MOD_STD_CORE)
}

@test
func neg_origin_integration_dyn_borrowed_view_mutation(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "interface Getter { func get(&self) : &int }\nstruct View {\n    var p : &int\n    func get(&self) : &int { return self.p }\n}\nimpl Getter for View { func get(&self) : &int { return self.p } }\npublic func main() : int {\n    var x = 7\n    var v = View { p : &x }\n    var d : dyn Getter = dyn<Getter>(v)\n    var r = d.get()\n    var q = &mut x\n    *q = 9\n    return *r\n}\n"
    expect_compile_error_with_mod(env, "oi_dyn_view_mut", ch, "SAFE-BORROW-001", NEG_MOD_STD_CORE)
}

@test
func neg_origin_integration_dyn_stored_view_escape(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "interface Getter { func get(&self) : &int }\nstruct View {\n    var p : &int\n    func get(&self) : &int { return self.p }\n}\nimpl Getter for View { func get(&self) : &int { return self.p } }\nfunc bad() : dyn Getter {\n    var x = 7\n    return dyn<Getter>(View { p : &x })\n}\npublic func main() : int { var d = bad(); return *d.get() }\n"
    expect_compile_error_with_mod(env, "oi_dyn_view_escape", ch, "SAFE-LIFE-001", NEG_MOD_STD_CORE)
}

@test
func neg_origin_integration_async_borrow_mutation(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &int) : int {\n    var u = await async::yield_now()\n    return *x\n}\npublic func main() : int {\n    var a = 41\n    var h = work(&a)\n    var q = &mut a\n    *q = 9\n    return async::block_on<int>(h)\n}\n"
    expect_compile_error_with_mod(env, "oi_async_mut", ch, "SAFE-BORROW-001", NEG_MOD_ASYNC_STD)
}

@test
func neg_origin_integration_async_local_future_escape(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &int) : int {\n    var u = await async::yield_now()\n    return *x\n}\nfunc make() : core::async::FutureHandle<int> {\n    var local = 41\n    return work(&local)\n}\npublic func main() : int { var h = make(); return async::block_on<int>(h) }\n"
    expect_compile_error_with_mod(env, "oi_async_local_escape", ch, "SAFE-LIFE-001", NEG_MOD_ASYNC_STD)
}

@test
func neg_origin_integration_async_await_borrow_conflict(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func bad() : std::string {\n    var x = std::string(\"hello\")\n    var p = &mut x\n    var _ = await async::yield_now()\n    var y = x\n    p.append('!')\n    return y\n}\npublic func main() : int {\n    var r = async::block_on<std::string>(bad())\n    return r.size() as int\n}\n"
    expect_compile_error_with_mod(env, "oi_async_await_conflict", ch, "SAFE-BORROW-002", NEG_MOD_ASYNC_STD)
}

@test
func neg_origin_integration_closure_by_ref_safe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var x = 5\n    var f = |&x|() => { return *x + 1 }\n    return f()\n}\n"
    expect_compile_error_with_mod(env, "oi_closure_by_ref_safe", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func neg_origin_integration_closure_local_escape(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func make() : std::function<() => int> {\n    var x = 7\n    return |&x|() => { return *x }\n}\npublic func main() : int { return make()() }\n"
    expect_compile_error_with_mod(env, "oi_closure_local_escape", ch, "SAFE-LIFE-001", NEG_MOD_STD_CORE)
}

@test
func neg_origin_integration_from_static_local_escape(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@from(static)\nfunc bad() : &int {\n    var local = 5\n    return &local\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "oi_from_static_local", ch, "SAFE-LIFE-004", NEG_MOD_STD_CORE)
}

@test
func neg_origin_integration_from_static_param_mismatch(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@from(static)\nfunc bad(x : &int) : &int { return x }\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "oi_from_static_param", ch, "SAFE-LIFE-004", NEG_MOD_STD_CORE)
}

@test
func neg_origin_integration_from_x_returns_literal(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@from(x)\nfunc bad(x : &int) : &str { return \"lit\" }\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "oi_from_x_lit", ch, "SAFE-ORIGIN-009", NEG_MOD_STD_CORE)
}

@test
func neg_origin_integration_from_x_returns_unlisted(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@from(x)\nfunc bad(x : &int, y : &int) : &int { return y }\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "oi_from_x_unlisted", ch, "SAFE-ORIGIN-009", NEG_MOD_STD_CORE)
}

@test
func neg_origin_integration_from_mixed_returns_unlisted(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@from(x, static)\nfunc bad(x : &int, y : &int) : &int { return y }\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "oi_from_mixed_unlisted", ch, "SAFE-ORIGIN-009", NEG_MOD_STD_CORE)
}

@test
func neg_origin_integration_inferred_local_escape(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func bad(x : &int, y : &int) : &int {\n    var local = 5\n    return &local\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "oi_inferred_local_escape", ch, "SAFE-LIFE-001", NEG_MOD_STD_CORE)
}

@test
func neg_origin_integration_explicit_ambiguity_unchanged(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <'a, 'b> bad(x : &'a int, y : &'b int) : &int { return x }\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "oi_explicit_ambiguity", ch, "missing lifetime specifier", NEG_MOD_STD_CORE)
}
