// Stable safety diagnostic codes (S0.1).
//
// These tests pin the error[SAFE-*]/warn[SAFE-*] rendering independently of the
// human-readable message. Every safety rule added later must add a code test.

@test
func neg_uninit_diagnostic_has_code(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Container {\n    @delete func delete(&mut self) { }\n}\nfunc use(c : Container) { }\npublic func main() : int {\n    var c : Container\n    use(c)\n    return 0\n}\n"
    expect_compile_error(env, "uninit_diagnostic_code", ch, "SAFE-INIT-001")
}

@test
func neg_safety_option_removed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // There is no module-level safety opt-out anymore. The option registry
    // rejects the old key instead of silently disabling checks.
    var mod = "module neg_test\nsource \".\"\noption safety = false\n"
    expect_compile_error_with_mod(env, "safety_option_removed", "func main() {}", "unknown option 'safety'", mod)
}

@test
func lifetime_reference_syntax_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // S1.1a: `&'a T` is parsed and carried on ReferenceType. Lifetime
    // resolution/checking lands in the next stage.
    var ch = "func <'a> read_ref(x : &'a int) : int {\n    return *x\n}\nstruct View<'a> {\n    var p : &'a int\n}\nstruct Holder<'a> {\n    var view : View<'a>\n}\npublic func main() : int {\n    var x = 5\n    return read_ref(&x) - 5\n}\n"
    expect_compile_success(env, "lifetime_reference_syntax", ch)
}

@test
func lifetime_elision_method_and_single_input(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Box {\n    var value : int\n    func get(&self) : &int {\n        return &self.value\n    }\n}\nfunc identity(x : &int) : &int {\n    return x\n}\npublic func main() : int {\n    var b = Box { value : 7 }\n    return *b.get() - 7\n}\n"
    expect_compile_success(env, "lifetime_elision_ok", ch)
}

@test
func neg_lifetime_elision_ambiguous(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <'a, 'b> bad(x : &'a int, y : &'b int) : &int {\n    return x\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "lifetime_elision_ambiguous", ch, "missing lifetime specifier")
}

@test
func lifetime_where_outlives_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <'a, 'b> f(x : &'a int) : int where 'a: 'b {\n    return *x\n}\npublic func main() : int { return 0 }\n"
    expect_compile_success(env, "lifetime_where_ok", ch)
}

@test
func neg_lifetime_where_unknown(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <'a> f(x : &'a int) : int where 'a: 'c {\n    return *x\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "lifetime_where_unknown", ch, "unknown lifetime parameter 'c' in where clause")
}

@test
func lifetime_generic_impl_and_literal_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "interface Show {\n    func show(&self) : int\n}\nstruct View<'a> {\n    var p : &'a int\n}\nimpl<'a> Show for View<'a> {\n    func show(&self) : int {\n        return *self.p\n    }\n}\nfunc <'a> make(x : &'a int) : View<'a> {\n    return View<'a> { p : x }\n}\npublic func main() : int {\n    var x = 9\n    var v = make(&x)\n    return v.show() - 9\n}\n"
    expect_compile_success(env, "lifetime_generic_impl_ok", ch)
}

@test
func lifetime_generic_impl_with_type_param_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "interface Show {\n    func show(&self) : int\n}\nstruct View<'a, T> {\n    var p : &'a T\n    func get(&self) : &'a T {\n        return self.p\n    }\n}\nimpl<'a, T> Show for View<'a, T> {\n    func show(&self) : int {\n        return 1\n    }\n}\nfunc <'a, T> make(x : &'a T) : View<'a, T> {\n    return View<'a, T> { p : x }\n}\npublic func main() : int {\n    var x = 9\n    var v = make(&x)\n    return *v.get() + v.show() - 10\n}\n"
    expect_compile_success(env, "lifetime_generic_impl_type_param_ok", ch)
}

@test
func lifetime_static_and_type_bounds_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <'a, T> keep_static(x : T) : int where T: 'static {\n    return 0\n}\nfunc <'a, T> keep_a(x : T) : int where T: 'static + 'a {\n    return 0\n}\npublic func main() : int {\n    return keep_static(1) + keep_a(2) - 2\n}\n"
    expect_compile_success(env, "lifetime_static_bounds_ok", ch)
}

@test
func neg_lifetime_type_bound_unknown(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <'a, T> bad(x : T) : int where T: 'b {\n    return 0\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "lifetime_type_bound_unknown", ch, "unknown lifetime parameter 'b' in where clause")
}

@test
func neg_unknown_lifetime_parameter(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct View<'a> {\n    var p : &'b int\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "unknown_lifetime_param", ch, "unknown lifetime parameter 'b'")
}

@test
func neg_duplicate_lifetime_parameter(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <'a, 'a> bad(x : &'a int) : int { return *x }\nfunc main() {}\n"
    expect_compile_error(env, "duplicate_lifetime_param", ch, "duplicate lifetime parameter")
}

@test
func generic_negative_send_impl_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Wrapper<T> {\n    var value : T\n}\nimpl<T> !Send for Wrapper<T> {}\npublic func main() : int { return 0 }\n"
    expect_compile_output_not_contains(env, "generic_negative_send_impl", ch, "negative implementations", NEG_MOD_CORE)
}

@test
func neg_generic_negative_send_bound_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Send {\n        return 0\n    }\n}\nstruct Wrapper<T> {\n    var value : T\n}\nimpl<T> !Send for Wrapper<T> {}\npublic func main() : int {\n    var h = Holder<Wrapper<int>> { data = null }\n    return h.check()\n}\n"
    expect_compile_error_with_mod(env, "generic_negative_send_bound", ch, "is declared !Send", NEG_MOD_CORE)
}

@test
func neg_generic_negative_sync_bound_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Sync {\n        return 0\n    }\n}\nstruct Wrapper<T> {\n    var value : T\n}\nimpl<T> !Sync for Wrapper<T> {}\npublic func main() : int {\n    var h = Holder<Wrapper<int>> { data = null }\n    return h.check()\n}\n"
    expect_compile_error_with_mod(env, "generic_negative_sync_bound", ch, "is declared !Sync", NEG_MOD_CORE)
}

@test
func generic_negative_with_bound_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using core::ops::Clone;\nstruct Wrapper<T> {\n    var value : T\n}\nimpl<T: Clone> !Send for Wrapper<T> {}\npublic func main() : int { return 0 }\n"
    expect_compile_output_not_contains(env, "generic_negative_bound", ch, "negative implementations", NEG_MOD_STD_CORE)
}

@test
func neg_conditional_generic_negative_applies(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // int is Clone, so the conditional `impl<T: Clone> !Send` applies.
    var ch = "using core::ops::Clone;\nstruct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Send {\n        return 0\n    }\n}\nstruct Wrapper<T> {\n    var value : T\n}\nimpl<T: Clone> !Send for Wrapper<T> {}\npublic func main() : int {\n    var h = Holder<Wrapper<int>> { data = null }\n    return h.check()\n}\n"
    expect_compile_error_with_mod(env, "conditional_generic_negative", ch, "is declared !Send", NEG_MOD_STD_CORE)
}

@test
func conditional_generic_negative_does_not_apply(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // Plain is Send structurally but does not implement Clone, so the
    // conditional negative impl must not apply.
    var ch = "using core::ops::Clone;\nstruct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Send {\n        return 0\n    }\n}\nstruct Plain {\n    var x : int\n}\nstruct Wrapper<T> {\n    var value : T\n}\nimpl<T: Clone> !Send for Wrapper<T> {}\npublic func main() : int {\n    var h = Holder<Wrapper<Plain>> { data = null }\n    return h.check()\n}\n"
    expect_compile_output_not_contains(env, "conditional_generic_negative_skip", ch, "is declared !Send", NEG_MOD_STD_CORE)
}

@test
func negative_send_impl_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Safe {\n    var x : int\n}\nimpl !Send for Safe {}\npublic func main() : int { return 0 }\n"
    expect_compile_output_not_contains(env, "negative_send_impl", ch, "negative implementations", NEG_MOD_CORE)
}

@test
func neg_negative_send_bound_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Send {\n        return 0\n    }\n}\nstruct Safe {\n    var x : int\n}\nimpl !Send for Safe {}\npublic func main() : int {\n    var h = Holder<Safe> { data = null }\n    return h.check()\n}\n"
    expect_compile_error_with_mod(env, "negative_send_bound", ch, "is declared !Send", NEG_MOD_CORE)
}

@test
func neg_negative_sync_bound_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Sync {\n        return 0\n    }\n}\nstruct Safe {\n    var x : int\n}\nimpl !Sync for Safe {}\npublic func main() : int {\n    var h = Holder<Safe> { data = null }\n    return h.check()\n}\n"
    expect_compile_error_with_mod(env, "negative_sync_bound", ch, "is declared !Sync", NEG_MOD_CORE)
}

@test
func neg_negative_impl_only_auto_traits(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "interface Show {\n    func show(&self) : int\n}\nstruct Row {\n    var x : int\n}\nimpl !Show for Row {}\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "negative_impl_non_auto", ch, "SAFE-AUTO-002")
}

@test
func neg_negative_impl_conflicts_with_positive(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Safe {\n    var x : int\n}\nunsafe impl Send for Safe {}\nimpl !Send for Safe {}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "negative_impl_conflict", ch, "SAFE-AUTO-002", NEG_MOD_CORE)
}

@test
func unsafe_send_impl_allows_raw_pointer(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Send {\n        return 0\n    }\n}\nstruct Raw {\n    var p : *mut int\n}\nunsafe impl Send for Raw {}\npublic func main() : int {\n    var h = Holder<Raw> { data = null }\n    return h.check()\n}\n"
    expect_compile_output_not_contains(env, "unsafe_send_impl", ch, "does not satisfy where clause constraint", NEG_MOD_CORE)
}

@test
func unsafe_sync_impl_allows_raw_pointer(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Sync {\n        return 0\n    }\n}\nstruct Raw {\n    var p : *mut int\n}\nunsafe impl Sync for Raw {}\npublic func main() : int {\n    var h = Holder<Raw> { data = null }\n    return h.check()\n}\n"
    expect_compile_output_not_contains(env, "unsafe_sync_impl", ch, "does not satisfy where clause constraint", NEG_MOD_CORE)
}

@test
func neg_erased_std_function_is_not_send(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using namespace core;\nfunc <T> needs_send(v : T) : int where T : Send { return 0 }\nfunc erased(f : std::function<() => void>) : int {\n    return needs_send(f)\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "std_function_not_send", ch, "does not satisfy where clause constraint 'T : Send'", NEG_MOD_STD_CORE)
}

@test
func typed_capture_owned_is_send(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using namespace core;\nfunc <T> needs_send(v : T) : int where T : Send { return 0 }\npublic func main() : int {\n    var x = 1\n    var f : std::function<() => int> = |x|() => { return x }\n    return needs_send(f)\n}\n"
    expect_compile_success_with_mod(env, "typed_capture_send", ch, NEG_MOD_STD_CORE)
}

@test
func neg_spawn_closure_rc_capture_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var r = std::rc(5)\n    var h = std::thread.spawn_closure(|r|() => { return *r.get() })\n    return h.join()\n}\n"
    expect_compile_error_with_mod(env, "spawn_closure_rc", ch, "does not satisfy where clause constraint 'C : Send'", NEG_MOD_STD_CORE)
}

@test
func neg_tainted_callback_field_into_erased_api(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder {\n    var f : std::function<() => int>\n}\nfunc take(f : std::function<() => int>) : int { return f() }\npublic func main() : int {\n    var x = 1\n    var h : Holder\n    unsafe { h.f = |&x|() => { return *x } }\n    return take(h.f)\n}\n"
    expect_compile_error_with_mod(env, "tainted_callback_field_erased_api", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func neg_tainted_callback_wrapped_in_generic(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var x = 1\n    var f : std::function<() => int>\n    unsafe { f = |&x|() => { return *x } }\n    var o : std::Option<std::function<() => int>> = std::Option.Some(f)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "tainted_callback_generic", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func neg_tainted_callback_in_struct_into_erased_api(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder {\n    var f : std::function<() => int>\n}\nfunc take(h : Holder) : int { return h.f() }\npublic func main() : int {\n    var x = 1\n    var h : Holder\n    unsafe { h.f = |&x|() => { return *x } }\n    return take(h)\n}\n"
    expect_compile_error_with_mod(env, "tainted_callback_struct_erased_api", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func neg_tainted_callback_into_erased_api(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func take(f : std::function<() => int>) : int { return f() }\npublic func main() : int {\n    var x = 1\n    var f : std::function<() => int>\n    unsafe { f = |&x|() => { return *x } }\n    return take(f)\n}\n"
    expect_compile_error_with_mod(env, "tainted_callback_erased_api", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func neg_scoped_spawn_closure_rc_capture_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var r = std::rc(5)\n    std::thread.scoped_spawn_closure(|r|() => { var x = *r.get() })\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "scoped_closure_rc", ch, "does not satisfy where clause constraint 'C : Send'", NEG_MOD_STD_CORE)
}

@test
func neg_raw_future_handle_not_send(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work() : int {\n    var u = await async::yield_now()\n    return 1\n}\nfunc consume(h : core::async::FutureHandle<int>) : int {\n    return async::block_on<int>(h)\n}\npublic func main() : int {\n    var h = work()\n    var t = std::thread.spawn(consume, h)\n    return t.join()\n}\n"
    expect_compile_error_with_mod(env, "raw_future_not_send", ch, "does not satisfy where clause constraint 'T : Send'", NEG_MOD_ASYNC_STD)
}

@test
func neg_async_spawn_send_rc_frame_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work() : int {\n    var r = std::rc(5)\n    var u = await async::yield_now()\n    return *r.get()\n}\npublic func main() : int {\n    var h = async::spawn_send(work())\n    return async::block_on<int>(h)\n}\n"
    expect_compile_error_with_mod(env, "async_spawn_send_rc", ch, "SAFE-SEND-001", NEG_MOD_ASYNC_STD)
}

@test
func neg_async_spawn_send_borrowed_frame_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work() : int {\n    var n = 5\n    var r = &n\n    var u = await async::yield_now()\n    return *r\n}\npublic func main() : int {\n    var h = async::spawn_send(work())\n    return async::block_on<int>(h)\n}\n"
    expect_compile_error_with_mod(env, "async_spawn_send_borrow", ch, "SAFE-SEND-001", NEG_MOD_ASYNC_STD)
}

@test
func neg_async_spawn_send_borrowed_future_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\npublic func main() : int {\n    var s = std::string(\"A\")\n    var h = work(&s)\n    var h2 = async::spawn_send(h)\n    return async::block_on<int>(h2)\n}\n"
    expect_compile_error_with_mod(env, "async_spawn_send_borrowed", ch, "SAFE-LIFE-004", NEG_MOD_ASYNC_STD)
}

@test
func neg_async_spawn_send_stored_future_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work() : int {\n    var u = await async::yield_now()\n    return 1\n}\npublic func main() : int {\n    var h = work()\n    var h2 = async::spawn_send(h)\n    return async::block_on<int>(h2)\n}\n"
    expect_compile_error_with_mod(env, "async_spawn_send_stored", ch, "SAFE-SEND-001", NEG_MOD_ASYNC_STD)
}

@test
func neg_spawn_closure_borrowed_capture_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var x = 5\n    unsafe {\n        var h = std::thread.spawn_closure(|&x|() => { return *x })\n        return h.join()\n    }\n}\n"
    expect_compile_error_with_mod(env, "spawn_closure_borrow", ch, "SAFE-LIFE-004", NEG_MOD_STD_CORE)
}

@test
func neg_scoped_scope_cannot_be_forged(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var s = std::thread.ScopedScope<int> {\n        value : null,\n        threads : zeroed<[32]*mut std::concurrent.Thread>(),\n        count : 0\n    }\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "scoped_scope_forge", ch, "SAFE-VIS-001", NEG_MOD_STD_CORE)
}

@test
func neg_scoped_closure_scope_rc_capture_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    std::thread.scoped_run_closure(||(scope : &mut std::thread.ScopedClosureScope) => {\n        var r = std::rc(5)\n        std::thread.scoped_spawn_closure_in(scope, |r|() => { var x = *r.get() })\n    })\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "scoped_closure_scope_rc", ch, "does not satisfy where clause constraint 'C : Send'", NEG_MOD_STD_CORE)
}

@test
func neg_scoped_closure_scope_cannot_be_forged(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var s = std::thread.ScopedClosureScope {\n        threads : zeroed<[32]*mut std::concurrent.Thread>(),\n        count : 0\n    }\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "scoped_closure_scope_forge", ch, "SAFE-VIS-001", NEG_MOD_STD_CORE)
}

@test
func neg_send_function_rc_capture_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func take(f : std::send_function<() => int>) : int { return f() }\npublic func main() : int {\n    var r = std::rc(5)\n    return take(|r|() => { return *r.get() })\n}\n"
    expect_compile_error_with_mod(env, "send_function_rc", ch, "SAFE-SEND-002", NEG_MOD_STD_CORE)
}

@test
func neg_send_function_erased_capture_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func take(f : std::send_function<() => int>) : int { return f() }\nfunc pass(f : std::function<() => int>) : int { return take(f) }\npublic func main() : int { return pass(||() => { return 1 }) }\n"
    expect_compile_error_with_mod(env, "send_function_erased", ch, "SAFE-SEND-002", NEG_MOD_STD_CORE)
}

@test
func neg_send_function_borrowed_capture_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func take(f : std::send_function<() => int>) : int { return f() }\npublic func main() : int {\n    var x = 1\n    return take(|&x|() => { return *x })\n}\n"
    expect_compile_error_with_mod(env, "send_function_borrow", ch, "SAFE-SEND-002", NEG_MOD_STD_CORE)
}

@test
func neg_send_function_is_not_sync(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <T> needs_sync(v : T) : int where T : Sync { return 0 }\nfunc take(f : std::send_function<() => int>) : int { return needs_sync(f) }\npublic func main() : int { return take(||() => { return 1 }) }\n"
    expect_compile_error_with_mod(env, "send_function_not_sync", ch, "does not satisfy where clause constraint 'T : Sync'", NEG_MOD_STD_CORE)
}

// `std::send_sync_function<T>` is the stored-callback witness: Send + Sync +
// 'static. Unlike `send_function`, it can be shared across threads.
@test
func send_sync_function_is_sync_and_send(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // Pass the callback by reference twice: the point is the bound check, and a
    // by-value callback cannot be moved into two calls.
    var ch = "func <T> needs_sync(v : T) : int where T : Sync { return 0 }\nfunc <T> needs_send(v : T) : int where T : Send { return 0 }\nfunc take(f : std::send_sync_function<() => int>) : int {\n    var a = needs_sync(&f)\n    var b = needs_send(&f)\n    return a + b\n}\npublic func main() : int { return take(||() => { return 1 }) }\n"
    expect_compile_success_with_mod(env, "send_sync_function_sync", ch, NEG_MOD_STD_CORE)
}

@test
func neg_send_sync_function_non_sync_capture_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // `std::Cell` is Send but !Sync (interior mutability), so it can be moved to
    // another thread but not shared with one.
    var ch = "func take(f : std::send_sync_function<() => int>) : int { return f() }\npublic func main() : int {\n    var c = std::Cell.make(5)\n    return take(|c|() => { return c.get() })\n}\n"
    expect_compile_error_with_mod(env, "send_sync_function_cell", ch, "SAFE-SEND-002", NEG_MOD_STD_CORE)
}

@test
func neg_send_sync_function_rc_capture_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func take(f : std::send_sync_function<() => int>) : int { return f() }\npublic func main() : int {\n    var r = std::rc(5)\n    return take(|r|() => { return *r.get() })\n}\n"
    expect_compile_error_with_mod(env, "send_sync_function_rc", ch, "SAFE-SEND-002", NEG_MOD_STD_CORE)
}

@test
func neg_send_sync_function_borrowed_capture_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // A stored handler outlives the registration call, so it cannot borrow a
    // local; this is the shape the static file server used before the router
    // switched to a shared `Arc<FileServer>` capture.
    var ch = "func take(f : std::send_sync_function<() => int>) : int { return f() }\npublic func main() : int {\n    var x = 1\n    return take(|&x|() => { return *x })\n}\n"
    expect_compile_error_with_mod(env, "send_sync_function_borrow", ch, "SAFE-SEND-002", NEG_MOD_STD_CORE)
}

@test
func neg_send_sync_function_erased_capture_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func take(f : std::send_sync_function<() => int>) : int { return f() }\nfunc pass(f : std::function<() => int>) : int { return take(f) }\npublic func main() : int { return pass(||() => { return 1 }) }\n"
    expect_compile_error_with_mod(env, "send_sync_function_erased", ch, "SAFE-SEND-002", NEG_MOD_STD_CORE)
}

@test
func neg_scoped_send_function_needs_contract(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func run(f : std::scoped_send_function<() => void>) {\n    std::thread.scoped_spawn_closure_erased(f)\n}\npublic func main() : int {\n    var n = 1\n    run(|&mut n|() => { *n = *n + 1 })\n    return n\n}\n"
    expect_compile_error_with_mod(env, "scoped_send_no_contract", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func neg_scoped_send_function_is_not_send(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <T> needs_send(v : T) : int where T : Send { return 0 }\nfunc take(f : std::scoped_send_function<() => void>) : int { return needs_send(f) }\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "scoped_send_not_send", ch, "does not satisfy where clause constraint 'T : Send'", NEG_MOD_STD_CORE)
}

@test
func neg_nested_conditional_negative_send_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Wrapper<T> {\n    var value : T\n}\nimpl<T> !Send for Wrapper<T> where T: Copy { }\nstruct Outer {\n    var w : Wrapper<int>\n}\nfunc <T> needs_send(v : T) : int where T: Send { return 0 }\npublic func main() : int {\n    var w = Wrapper<int> { value : 1 }\n    var o = Outer { w : w }\n    return needs_send(o)\n}\n"
    expect_compile_error_with_mod(env, "nested_conditional_negative_send", ch, "does not satisfy", NEG_MOD_STD_CORE)
}

@test
func nested_conditional_positive_send_allowed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Wrapper<T> {\n    var p : *mut T\n}\nunsafe impl<T> Send for Wrapper<T> where T: Send { }\nstruct Outer {\n    var w : Wrapper<int>\n}\nfunc <T> needs_send(v : T) : int where T: Send { return 0 }\npublic func main() : int {\n    var w = Wrapper<int> { p : null }\n    var o = Outer { w : w }\n    return needs_send(o)\n}\n"
    expect_compile_output_not_contains(env, "nested_conditional_positive_send", ch, "does not satisfy", NEG_MOD_STD_CORE)
}

@test
func neg_nested_conditional_not_unpin_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Wrapper<T> {\n    var value : T\n}\nimpl<T> !core::Unpin for Wrapper<T> where T: core::Unpin { }\nstruct Outer {\n    var w : Wrapper<int>\n}\nfunc <T> needs_unpin(v : T) : int where T: core::Unpin { return 0 }\npublic func main() : int {\n    var w = Wrapper<int> { value : 1 }\n    var o = Outer { w : w }\n    return needs_unpin(o)\n}\n"
    expect_compile_error_with_mod(env, "nested_conditional_not_unpin", ch, "does not satisfy", NEG_MOD_STD_CORE)
}

@test
func nested_conditional_positive_unpin_allowed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Wrapper<T> {\n    var marker : core::PhantomPinned\n    var value : T\n}\nimpl<T> core::Unpin for Wrapper<T> where T : core::Unpin { }\nstruct Outer {\n    var w : Wrapper<int>\n}\nfunc <T> needs_unpin(v : T) : int where T : core::Unpin { return 0 }\npublic func main() : int {\n    var w = Wrapper<int> { marker : core::PhantomPinned {}, value : 1 }\n    var o = Outer { w : w }\n    return needs_unpin(o)\n}\n"
    expect_compile_success_with_mod(env, "nested_conditional_positive_unpin", ch, NEG_MOD_CORE)
}

@test
func nested_conditional_positive_unpin_generic_param_allowed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // The enclosing `T: Unpin` bound satisfies the generic Unpin impl while a
    // generic body is checked, even though the concrete argument is still T.
    var ch = "interface I { func get(&self) : int }\nstruct Wrapper<T> {\n    var marker : core::PhantomPinned\n    var value : T\n}\nimpl<T> core::Unpin for Wrapper<T> where T : core::Unpin { }\nstruct Outer<T> {\n    var w : Wrapper<T>\n}\nimpl<T> I for Outer<T> {\n    func get(&self) : int { return 0 }\n}\nfunc <T> make(v : Outer<T>) : int where T : core::Unpin {\n    var d : dyn I + Unpin = dyn<I + Unpin>(v)\n    return 0\n}\npublic func main() : int { return 0 }\n"
    expect_compile_success_with_mod(env, "nested_positive_unpin_generic_param", ch, NEG_MOD_CORE)
}

@test
func neg_nested_conditional_positive_unpin_generic_param_bounds(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // Without the enclosing `T: Unpin` bound the same body must stay rejected.
    var ch = "interface I { func get(&self) : int }\nstruct Wrapper<T> {\n    var marker : core::PhantomPinned\n    var value : T\n}\nimpl<T> core::Unpin for Wrapper<T> where T : core::Unpin { }\nstruct Outer<T> {\n    var w : Wrapper<T>\n}\nimpl<T> I for Outer<T> {\n    func get(&self) : int { return 0 }\n}\nfunc <T> make(v : Outer<T>) : int {\n    var d : dyn I + Unpin = dyn<I + Unpin>(v)\n    return 0\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "nested_positive_unpin_generic_param_missing", ch, "SAFE-SEND-003", NEG_MOD_CORE)
}

@test
func conditional_positive_unpin_nested_array_bound_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // The bound path must materialize the concrete Unpin impl for a generic
    // type nested inside an array argument, not only for a direct argument.
    var ch = "interface I { func get(&self) : int }\nstruct Wrapper<T> {\n    var marker : core::PhantomPinned\n    var value : T\n}\nimpl<T> core::Unpin for Wrapper<T> where T : core::Unpin { }\nstruct Holder<T> {\n    var value : T\n}\nimpl<T: core::Unpin> I for Holder<T> {\n    func get(&self) : int { return 1 }\n}\nfunc use(h : Holder<[1]Wrapper<int>>) : int {\n    return h.get()\n}\npublic func main() : int { return 0 }\n"
    expect_compile_success_with_mod(env, "unpin_nested_array_bound", ch, NEG_MOD_CORE)
}

@test
func neg_conditional_positive_unpin_nested_array_bound(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "interface I { func get(&self) : int }\nstruct Wrapper<T> {\n    var marker : core::PhantomPinned\n    var value : T\n}\nimpl<T> core::Unpin for Wrapper<T> where T : core::Unpin { }\nstruct Holder<T> {\n    var value : T\n}\nimpl<T: core::Unpin> I for Holder<T> {\n    func get(&self) : int { return 1 }\n}\nfunc use(h : Holder<[1]Wrapper<core::PhantomPinned>>) : int {\n    return h.get()\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "unpin_nested_array_bound_missing", ch,
                                  "does not satisfy bound 'Unpin'", NEG_MOD_CORE)
}

@test
func neg_nested_conditional_positive_unpin_bounds(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Wrapper<T> {\n    var marker : core::PhantomPinned\n    var value : T\n}\nimpl<T> core::Unpin for Wrapper<T> where T : core::Unpin { }\nstruct Outer {\n    var w : Wrapper<core::PhantomPinned>\n}\nfunc <T> needs_unpin(v : T) : int where T : core::Unpin { return 0 }\npublic func main() : int {\n    var w = Wrapper<core::PhantomPinned> { marker : core::PhantomPinned {}, value : core::PhantomPinned {} }\n    var o = Outer { w : w }\n    return needs_unpin(o)\n}\n"
    expect_compile_error_with_mod(env, "nested_conditional_positive_unpin_bounds", ch,
                                  "does not satisfy where clause constraint 'T : Unpin'",
                                  NEG_MOD_CORE)
}

@test
func neg_future_handle_in_struct_cannot_escape_to_retaining_api(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using std::Option\nstruct W { var h : core::async::FutureHandle<int> }\nasync func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\nfunc stash_w(w : W, slot : &mut Option<W>) {\n    *slot = Option.Some<W>(w)\n}\npublic func main() : int {\n    var slot = Option.None<W>()\n    {\n        var s = std::string(\"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA\")\n        var w = W { h : work(&s) }\n        stash_w(w, &mut slot)\n    }\n    var Some(w) = slot else unsafe { unreachable }\n    var r = async::block_on<int>(w.h)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "future_struct_escape_retaining_api", ch, "SAFE-LIFE-005", NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_consumer_namespace_spoof_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using std::Option\npublic namespace concurrent {\n    func spawn(f : core::async::FutureHandle<int>, slot : &mut Option<core::async::FutureHandle<int>>) {\n        *slot = Option.Some<core::async::FutureHandle<int>>(f)\n    }\n}\nasync func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\npublic func main() : int {\n    var slot = Option.None<core::async::FutureHandle<int>>()\n    {\n        var s = std::string(\"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA\")\n        var h = work(&s)\n        concurrent::spawn(h, &mut slot)\n    }\n    var Some(h) = slot else unsafe { unreachable }\n    var r = async::block_on<int>(h)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "future_consumer_namespace_spoof", ch, "SAFE-LIFE-005", NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_reference_cannot_escape_to_retaining_api(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@thread_local var SLOT : *mut void = null\nasync func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\nfunc stash_ref(r : &core::async::FutureHandle<int>) {\n    unsafe { SLOT = r as *mut void }\n}\npublic func main() : int {\n    var s = std::string(\"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA\")\n    var h = work(&s)\n    stash_ref(&h)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "future_reference_escape_retaining_api", ch, "SAFE-LIFE-005", NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_direct_callback_capture_cannot_escape(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\nstruct Carrier { var h : core::async::FutureHandle<int>; var tag : int }\nfunc stash_cb(cb : std::function<() => int>) {\n}\npublic func main() : int {\n    var s = std::string(\"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA\")\n    var c = Carrier { h : work(&s), tag : 1 }\n    stash_cb(|c|() => { return c.tag })\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "future_direct_callback_capture_retaining_api", ch, "SAFE-LIFE-005", NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_callback_field_capture_cannot_escape(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\nstruct Carrier { var h : core::async::FutureHandle<int>; var tag : int }\nstruct Holder { var cb : std::function<() => int> }\nfunc stash_cb(cb : std::function<() => int>) {\n}\npublic func main() : int {\n    var s = std::string(\"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA\")\n    var c = Carrier { h : work(&s), tag : 1 }\n    var holder = Holder { cb : |c|() => { return c.tag } }\n    stash_cb(holder.cb)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "future_callback_field_capture_retaining_api", ch, "SAFE-LIFE-005", NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_assigned_callback_capture_cannot_escape(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\nstruct Carrier { var h : core::async::FutureHandle<int>; var tag : int }\nfunc stash_cb(cb : std::function<() => int>) {\n}\npublic func main() : int {\n    var s = std::string(\"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA\")\n    var c = Carrier { h : work(&s), tag : 1 }\n    var cb : std::function<() => int>\n    cb = |c|() => { return c.tag }\n    stash_cb(cb)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "future_assigned_callback_capture_retaining_api", ch, "SAFE-LIFE-005", NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_cannot_escape_to_retaining_api(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using std::Option\nasync func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\nfunc stash(f : core::async::FutureHandle<int>, slot : &mut Option<core::async::FutureHandle<int>>) {\n    *slot = Option.Some<core::async::FutureHandle<int>>(f)\n}\npublic func main() : int {\n    var slot = Option.None<core::async::FutureHandle<int>>()\n    {\n        var s = std::string(\"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA\")\n        var h = work(&s)\n        stash(h, &mut slot)\n    }\n    var Some(h) = slot else unsafe { unreachable }\n    var r = async::block_on<int>(h)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "future_escape_retaining_api", ch, "SAFE-LIFE-005", NEG_MOD_ASYNC_STD)
}

@test
func neg_scoped_callback_cannot_store_parameter(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@scoped_callback\nfunc run(f : std::scoped_send_function<() => void>) {\n    var kept = f\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "scoped_callback_store", ch, "SAFE-SCOPED-001", NEG_MOD_STD_CORE)
}

@test
func neg_scoped_callback_cannot_return_parameter(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@scoped_callback\nfunc run(f : std::scoped_send_function<() => void>) : std::scoped_send_function<() => void> {\n    return f\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "scoped_callback_return", ch, "SAFE-SCOPED-001", NEG_MOD_STD_CORE)
}

@test
func scoped_callback_unannotated_forwarding_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // A custom sink is body-checked instead of requiring an annotation: this
    // one discards the callback and never stores or returns it.
    var ch = "func sink(f : std::scoped_send_function<() => void>) { }\n@scoped_callback\nfunc run(f : std::scoped_send_function<() => void>) {\n    sink(f)\n}\npublic func main() : int { return 0 }\n"
    expect_compile_success_with_mod(env, "scoped_callback_unannotated", ch, NEG_MOD_STD_CORE)
    // A custom sink may forward to a known join-before-return API.
    var nested = "func sink(f : std::scoped_send_function<() => void>) {\n    std::thread.scoped_spawn_closure_erased(f)\n}\n@scoped_callback\nfunc run(f : std::scoped_send_function<() => void>) {\n    sink(f)\n}\npublic func main() : int { return 0 }\n"
    expect_compile_success_with_mod(env, "scoped_callback_unannotated_nested", nested, NEG_MOD_STD_CORE)
}

@test
func neg_scoped_callback_unannotated_sink_cannot_store(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // The custom sink body is the proof; storing the callback there must fail.
    var ch = "func sink(f : std::scoped_send_function<() => void>) {\n    var kept = f\n}\n@scoped_callback\nfunc run(f : std::scoped_send_function<() => void>) {\n    sink(f)\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "scoped_callback_unannotated_store", ch, "SAFE-SCOPED-001", NEG_MOD_STD_CORE)
}

@test
func scoped_callback_forwarding_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@scoped_callback\nfunc run(f : std::scoped_send_function<() => void>) {\n    std::thread.scoped_spawn_closure_erased(f)\n}\npublic func main() : int { return 0 }\n"
    expect_compile_success_with_mod(env, "scoped_callback_forwarding", ch, NEG_MOD_STD_CORE)
}

@test
func neg_future_handle_cannot_return_local_borrow(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\nfunc make_future() : core::async::FutureHandle<int> {\n    var s = std::string(\"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA\")\n    return work(&s)\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "future_return_local_borrow", ch, "SAFE-LIFE-001", NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_non_lifetime_wrapper_cannot_return_local_borrow(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var alias = "type Alias = core::async::FutureHandle<int>\nasync func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\nfunc <'a> wrap(x : &'a std::string) : Alias {\n    return work(x)\n}\nfunc make() : Alias {\n    var s = std::string(\"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA\")\n    return wrap(&s)\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "future_alias_local_borrow", alias, "SAFE-LIFE-001", NEG_MOD_ASYNC_STD)
    var generic = "struct Holder<T> { var value : T }\nasync func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\nfunc <'a> erase(h : core::async::FutureHandle<'a, int>) : Holder<core::async::FutureHandle<int>> {\n    return Holder<core::async::FutureHandle<int>> { value : h }\n}\nfunc make() : Holder<core::async::FutureHandle<int>> {\n    var s = std::string(\"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA\")\n    return erase(work(&s))\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "future_non_lifetime_wrapper", generic, "SAFE-LIFE-001", NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_cannot_outlive_local_borrow(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\npublic func main() : int {\n    var h : core::async::FutureHandle<int>\n    {\n        var s = std::string(\"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA\")\n        h = work(&s)\n    }\n    var r = async::block_on<int>(h)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "future_outlives_local_borrow", ch, "SAFE-LIFE-002", NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_wrapper_cannot_return_local_borrow(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\nfunc identity(h : core::async::FutureHandle<int>) : core::async::FutureHandle<int> { return h }\nfunc make_future() : core::async::FutureHandle<int> {\n    var s = std::string(\"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA\")\n    return identity(work(&s))\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "future_wrapper_return_local_borrow", ch, "SAFE-LIFE-001", NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_free_wrapper_cannot_return_local_borrow(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\nfunc <'a> wrap(x : &'a std::string) : core::async::FutureHandle<'a, int> {\n    return work(x)\n}\nfunc make_future() : core::async::FutureHandle<int> {\n    var s = std::string(\"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA\")\n    return wrap(&s)\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "future_free_wrapper_local_borrow", ch, "SAFE-LIFE-001", NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_method_cannot_outlive_local_borrow(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Owner {\n    var s : std::string\n    func work_future(&self) : core::async::FutureHandle<'self, int> {\n        return work(&self.s)\n    }\n}\nasync func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\npublic func main() : int {\n    var h : core::async::FutureHandle<int>\n    {\n        var o = Owner { s : std::string(\"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA\") }\n        h = o.work_future()\n    }\n    var r = async::block_on<int>(h)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "future_method_local_borrow", ch, "SAFE-LIFE-002", NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_aggregate_wrapper_cannot_return_local_borrow(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct W { var h : core::async::FutureHandle<int> }\nasync func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\nfunc wrap(h : core::async::FutureHandle<int>) : W {\n    return W { h : h }\n}\nfunc make_w() : W {\n    var s = std::string(\"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA\")\n    return wrap(work(&s))\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "future_aggregate_wrapper_local_borrow", ch, "SAFE-LIFE-001", NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_cannot_return_local_view(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : std::string_view) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\nfunc make_future() : core::async::FutureHandle<int> {\n    var s = std::string(\"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA\")\n    return work(s.to_view())\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "future_return_local_view", ch, "SAFE-LIFE-001", NEG_MOD_ASYNC_STD)
}

@test
func future_handle_wrapper_same_scope_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\nfunc <'a> wrap(x : &'a std::string) : core::async::FutureHandle<'a, int> {\n    return work(x)\n}\npublic func main() : int {\n    var s = std::string(\"A\")\n    var h = wrap(&s)\n    var r = async::block_on<int>(h)\n    return r - 65\n}\n"
    expect_compile_success_with_mod(env, "future_wrapper_same_scope", ch, NEG_MOD_ASYNC_STD)
}

@test
func future_handle_aggregate_wrapper_same_scope_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct W { var h : core::async::FutureHandle<int> }\nasync func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\nfunc wrap(h : core::async::FutureHandle<int>) : W {\n    return W { h : h }\n}\npublic func main() : int {\n    var s = std::string(\"A\")\n    var w = wrap(work(&s))\n    return 0\n}\n"
    expect_compile_success_with_mod(env, "future_aggregate_wrapper_same_scope", ch, NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_unsafe_custom_consumer_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\nfunc unsafe_consumer(h : core::async::FutureHandle<int>) {\n    unsafe {\n        var f = async::raw::spawn(h)\n    }\n}\npublic func main() : int {\n    var s = std::string(\"A\")\n    var h = work(&s)\n    unsafe_consumer(h)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "future_unsafe_custom_consumer", ch, "SAFE-LIFE-005", NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_aggregate_field_borrow_escape(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct W { var h : core::async::FutureHandle<int> }\nasync func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\nfunc wrap(w : W) : W { return w }\npublic func main() : int {\n    var outer : W\n    {\n        var s = std::string(\"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA\")\n        var w = W { h : work(&s) }\n        outer = wrap(w)\n    }\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "future_aggregate_field_escape", ch, "SAFE-LIFE-002", NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_box_borrow_escape(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\npublic func main() : int {\n    var b : std::Box<core::async::FutureHandle<int>>\n    {\n        var s = std::string(\"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA\")\n        b = std::box(work(&s))\n    }\n    var h = b.into_inner()\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "future_box_escape", ch, "SAFE-LIFE-002", NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_option_take_escape(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\npublic func main() : int {\n    var out : core::async::FutureHandle<int>\n    {\n        var s = std::string(\"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA\")\n        var opt = std::Option.Some<core::async::FutureHandle<int>>(work(&s))\n        out = opt.take_unchecked()\n    }\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "future_option_take_escape", ch, "SAFE-LIFE-002", NEG_MOD_ASYNC_STD)
}

@test
func future_handle_custom_consumer_alias_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\nfunc consume(h : core::async::FutureHandle<int>) : int {\n    var local = h\n    return async::block_on<int>(local)\n}\npublic func main() : int {\n    var s = std::string(\"A\")\n    var h = work(&s)\n    return consume(h) - 65\n}\n"
    expect_compile_success_with_mod(env, "future_consumer_alias", ch, NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_custom_consumer_alias_escape(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\nfunc stash(h : core::async::FutureHandle<int>, slot : &mut std::Option<core::async::FutureHandle<int>>) {\n    var local = h\n    *slot = std::Option.Some<core::async::FutureHandle<int>>(local)\n}\npublic func main() : int {\n    var s = std::string(\"A\")\n    var h = work(&s)\n    var slot = std::Option.None<core::async::FutureHandle<int>>()\n    stash(h, &mut slot)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "future_consumer_alias_escape", ch, "SAFE-LIFE-005", NEG_MOD_ASYNC_STD)
}

@test
func future_handle_static_callback_capture_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work_owned() : int {\n    var u = await async::yield_now()\n    return 1\n}\nstruct Carrier { var h : core::async::FutureHandle<'static, int>; var tag : int }\nfunc stash_cb(cb : std::function<() => int>) {\n}\npublic func main() : int {\n    var c = Carrier { h : work_owned(), tag : 1 }\n    stash_cb(|c|() => { return c.tag })\n    return 0\n}\n"
    expect_compile_success_with_mod(env, "future_static_capture", ch, NEG_MOD_ASYNC_STD)
}

@test
func neg_move_field_out_of_user_destructor_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@thread_local var drops : int = 0\nstruct R {\n    var id : int\n    @delete func del(&self) { drops = drops + 1 }\n}\nstruct W {\n    var r : R\n    @delete func del(&self) { drops = drops + 1 }\n}\npublic func main() : int {\n    var w = W { r : R { id : 1 } }\n    var r = w.r\n    return r.id\n}\n"
    expect_compile_error_with_mod(env, "move_field_user_dtor", ch, "SAFE-MOVE-004", NEG_MOD)
}

@test
func move_field_from_temporary_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@thread_local var drops : int = 0\nstruct R {\n    var id : int\n    @delete func del(&self) { drops = drops + 1 }\n}\nstruct W { var r : R }\nfunc make() : W { return W { r : R { id : 1 } } }\npublic func main() : int {\n    var r = make().r\n    return r.id\n}\n"
    expect_compile_success_with_mod(env, "move_field_temporary", ch, NEG_MOD)
}

@test
func neg_move_field_from_user_destructor_temporary_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@thread_local var drops : int = 0\nstruct R {\n    var id : int\n    @delete func del(&self) { drops = drops + 1 }\n}\nstruct W {\n    var r : R\n    @delete func del(&self) { drops = drops + 1 }\n}\nfunc make() : W { return W { r : R { id : 1 } } }\npublic func main() : int {\n    var r = make().r\n    return r.id\n}\n"
    expect_compile_error_with_mod(env, "move_field_user_dtor_temporary", ch, "SAFE-MOVE-004", NEG_MOD)
}

@test
func async_frame_field_move_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@thread_local var drops : int = 0\nstruct R {\n    var id : int\n    @delete func del(&self) { drops = drops + 1 }\n}\nstruct W { var r : R }\nasync func f() : int {\n    var w = W { r : R { id : 1 } }\n    var r = w.r\n    return r.id\n}\npublic func main() : int { return 0 }\n"
    expect_compile_success_with_mod(env, "move_field_async_frame", ch, NEG_MOD_ASYNC_STD)
}

@test
func neg_move_field_through_reference_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@thread_local var drops : int = 0\nstruct R {\n    var id : int\n    @delete func del(&self) { drops = drops + 1 }\n}\nstruct W { var r : R }\nfunc steal(w : &W) : R {\n    return w.r\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "move_field_through_ref", ch, "SAFE-MOVE-004", NEG_MOD)
}

@test
func neg_use_parent_after_field_move_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@thread_local var drops : int = 0\nstruct R {\n    var id : int\n    @delete func del(&self) { drops = drops + 1 }\n}\nstruct W { var a : R; var b : R }\npublic func main() : int {\n    var w = W { a : R { id : 1 }, b : R { id : 2 } }\n    var r = w.a\n    var w2 = w\n    return r.id + w2.a.id\n}\n"
    expect_compile_error_with_mod(env, "use_parent_after_field_move", ch, "SAFE-MOVE-001", NEG_MOD)
}

@test
func future_handle_custom_consumer_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\nfunc consume_future(h : core::async::FutureHandle<int>) : int {\n    return async::block_on<int>(h)\n}\nfunc consume_outer(h : core::async::FutureHandle<int>) : int {\n    return consume_future(h)\n}\npublic func main() : int {\n    var s = std::string(\"A\")\n    var h = work(&s)\n    return consume_outer(h) - 65\n}\n"
    expect_compile_success_with_mod(env, "future_custom_consumer", ch, NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_wrong_return_region_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\nfunc <'a, 'b> bad(x : &'a std::string, y : &'b std::string) : core::async::FutureHandle<'b, int> {\n    return work(x)\n}\npublic func main() : int {\n    var y = std::string(\"A\")\n    var h : core::async::FutureHandle<int>\n    {\n        var x = std::string(\"B\")\n        h = bad(&x, &y)\n    }\n    var r = async::block_on<int>(h)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "future_wrong_return_region", ch, "SAFE-LIFE-003", NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_aggregate_wrapper_erased_lifetime_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct W { var h : core::async::FutureHandle<int> }\nasync func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\nfunc <'a> wrap(x : &'a std::string) : W {\n    return W { h : work(x) }\n}\nfunc make_w() : W {\n    var s = std::string(\"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA\")\n    return wrap(&s)\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "future_aggregate_wrapper_erased_lifetime", ch, "SAFE-LIFE-003", NEG_MOD_ASYNC_STD)
}

@test
func future_handle_two_lifetime_region_inference_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\nfunc <'a, 'b> choose(x : &'a std::string, y : &'b std::string) : core::async::FutureHandle<'a, int> {\n    return work(x)\n}\npublic func main() : int {\n    var x = std::string(\"A\")\n    var h : core::async::FutureHandle<int>\n    {\n        var y = std::string(\"B\")\n        h = choose(&x, &y)\n    }\n    var r = async::block_on<int>(h)\n    return r - 65\n}\n"
    expect_compile_success_with_mod(env, "future_two_lifetime_inference", ch, NEG_MOD_ASYNC_STD)
}

@test
func future_handle_method_same_scope_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Owner {\n    var s : std::string\n    func work_future(&self) : core::async::FutureHandle<'self, int> {\n        return work(&self.s)\n    }\n}\nasync func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\npublic func main() : int {\n    var o = Owner { s : std::string(\"A\") }\n    var h = o.work_future()\n    var r = async::block_on<int>(h)\n    return r - 65\n}\n"
    expect_compile_success_with_mod(env, "future_method_same_scope", ch, NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_free_callback_cannot_return_local_borrow(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // The callback type has a free lifetime (the enclosing function's `'a`),
    // not an explicit `for<'b>` binder. Its returned FutureHandle still has to
    // carry the caller's loan; a local temp must not satisfy it.
    var ch = "async func work(x : &int) : int {\n    var u = await async::yield_now()\n    return *x\n}\nfunc <'b> from_ref(x : &'b int) : core::async::FutureHandle<'b, int> {\n    return work(x)\n}\nfunc <'a> apply(f : (x : &'a int) => core::async::FutureHandle<'a, int>) : core::async::FutureHandle<'a, int> {\n    var x = 41\n    return f(&x)\n}\npublic func main() : int {\n    var s = 1\n    var h = apply(from_ref)\n    return async::block_on<int>(h) - 41\n}\n"
    expect_compile_error_with_mod(env, "future_free_callback_local_borrow", ch, "SAFE-LIFE-001", NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_callback_without_source_lifetime_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // A capture-owning callback has no reference/future parameter to tie the
    // result frame lifetime to. The future may borrow the callback's captured
    // storage, which dies when the callback is destroyed inside `apply`.
    var ch = "async func work(x : &int) : int {\n    var u = await async::yield_now()\n    return *x\n}\nfunc <'a> apply(f : std::function<() => core::async::FutureHandle<'a, int>>) : core::async::FutureHandle<'a, int> {\n    return f()\n}\npublic func main() : int {\n    var s = 41\n    var h = apply(|s|() => { return work(&s) })\n    return async::block_on<int>(h) - 41\n}\n"
    expect_compile_error_with_mod(env, "future_callback_no_source_lifetime", ch, "SAFE-BORROW-099", NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_capturing_callback_cannot_return_capture_future(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // std::function erases the capture environment. A free lifetime on the
    // callback result does not prove the future borrows the reference
    // parameter rather than the callback's own captured value.
    var ch = "async func work(x : &int) : int {\n    var u = await async::yield_now()\n    return *x\n}\nfunc <'a> apply(f : std::function<(x : &'a int) => core::async::FutureHandle<'a, int> >, x : &'a int) : core::async::FutureHandle<'a, int> {\n    return f(x)\n}\npublic func main() : int {\n    var s = 41\n    var x = 0\n    var h = apply(|s|(x : &int) => { return work(&s) }, &x)\n    return async::block_on<int>(h) - 41\n}\n"
    expect_compile_error_with_mod(env, "future_capturing_callback_capture_future", ch, "SAFE-BORROW-099", NEG_MOD_ASYNC_STD)
}

@test
func future_handle_hrtb_nested_aggregate_same_scope_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &int) : int {\n    var u = await async::yield_now()\n    return *x\n}\nstruct Inner<'a> { var h : core::async::FutureHandle<'a, int> }\nstruct Outer<'a> { var inner : Inner<'a> }\nfunc <'b> make_outer(x : &'b int) : Outer<'b> {\n    return Outer<'b> { inner : Inner<'b> { h : work(x) } }\n}\nfunc <'a> apply(f : for<'b> (x : &'b int) => Outer<'b>, x : &'a int) : Outer<'a> {\n    return f(x)\n}\npublic func main() : int {\n    var x = 41\n    var o = apply(make_outer, &x)\n    return async::block_on<int>(o.inner.h) - 41\n}\n"
    expect_compile_success_with_mod(env, "future_hrtb_nested_aggregate", ch, NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_hrtb_nested_aggregate_local_borrow(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &int) : int {\n    var u = await async::yield_now()\n    return *x\n}\nstruct Inner<'a> { var h : core::async::FutureHandle<'a, int> }\nstruct Outer<'a> { var inner : Inner<'a> }\nfunc <'b> make_outer(x : &'b int) : Outer<'b> {\n    return Outer<'b> { inner : Inner<'b> { h : work(x) } }\n}\nfunc <'a> apply(f : for<'b> (x : &'b int) => Outer<'b>) : Outer<'a> {\n    var x = 41\n    return f(&x)\n}\npublic func main() : int {\n    var o = apply(make_outer)\n    return async::block_on<int>(o.inner.h) - 41\n}\n"
    expect_compile_error_with_mod(env, "future_hrtb_nested_aggregate_local", ch, "SAFE-LIFE-001", NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_opaque_container_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // The generic container hides its element behind *mut void; a safe API
    // returning it could retain a future whose frame borrow is invisible to
    // MIR. The call site rejects the type-erased result.
    var ch = "async func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\nstruct Opaque<T> { var p : *mut void }\nfunc <'a> wrap(h : core::async::FutureHandle<'a, int>) : Opaque<core::async::FutureHandle<'a, int>> {\n    var o = Opaque<core::async::FutureHandle<'a, int>> { p : null }\n    unsafe { o.p = &raw mut h as *mut void }\n    return o\n}\npublic func main() : int {\n    var o : Opaque<core::async::FutureHandle<int>>\n    {\n        var s = std::string(\"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA\")\n        o = wrap(work(&s))\n    }\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "future_opaque_container", ch, "SAFE-LIFE-005", NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_hrtb_callback_cannot_return_local_borrow(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &int) : int {\n    var u = await async::yield_now()\n    return *x\n}\nfunc <'b> from_ref(x : &'b int) : core::async::FutureHandle<'b, int> {\n    return work(x)\n}\nfunc <'a> apply(f : for<'b> (x : &'b int) => core::async::FutureHandle<'b, int>) : core::async::FutureHandle<'a, int> {\n    var x = 41\n    return f(&x)\n}\npublic func main() : int {\n    var h = apply(from_ref)\n    return async::block_on<int>(h) - 41\n}\n"
    expect_compile_error_with_mod(env, "future_hrtb_callback_local_borrow", ch, "SAFE-LIFE-001", NEG_MOD_ASYNC_STD)
}

@test
func future_handle_callback_future_parameter_same_scope_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\nfunc <'b> keep(h : core::async::FutureHandle<'b, int>) : core::async::FutureHandle<'b, int> {\n    return h\n}\nfunc <'a> pass(f : (h : core::async::FutureHandle<'a, int>) => core::async::FutureHandle<'a, int>, h : core::async::FutureHandle<'a, int>) : core::async::FutureHandle<'a, int> {\n    return f(h)\n}\npublic func main() : int {\n    var s = std::string(\"A\")\n    var h = work(&s)\n    var h2 = pass(keep, h)\n    return async::block_on<int>(h2) - 65\n}\n"
    expect_compile_success_with_mod(env, "future_callback_future_param_same_scope", ch, NEG_MOD_ASYNC_STD)
}

@test
func neg_future_handle_callback_future_parameter_escape(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\nfunc <'b> keep(h : core::async::FutureHandle<'b, int>) : core::async::FutureHandle<'b, int> {\n    return h\n}\nfunc <'a> pass(f : (h : core::async::FutureHandle<'a, int>) => core::async::FutureHandle<'a, int>, h : core::async::FutureHandle<'a, int>) : core::async::FutureHandle<'a, int> {\n    return f(h)\n}\npublic func main() : int {\n    var h2 : core::async::FutureHandle<int>\n    {\n        var s = std::string(\"A\")\n        var h = work(&s)\n        h2 = pass(keep, h)\n    }\n    var r = async::block_on<int>(h2)\n    return r - 65\n}\n"
    expect_compile_error_with_mod(env, "future_callback_future_param_escape", ch, "SAFE-LIFE-002", NEG_MOD_ASYNC_STD)
}

@test
func future_handle_hrtb_callback_same_scope_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &int) : int {\n    var u = await async::yield_now()\n    return *x\n}\nfunc <'b> from_ref(x : &'b int) : core::async::FutureHandle<'b, int> {\n    return work(x)\n}\nfunc <'a> apply(f : for<'b> (x : &'b int) => core::async::FutureHandle<'b, int>, x : &'a int) : core::async::FutureHandle<'a, int> {\n    return f(x)\n}\npublic func main() : int {\n    var x = 41\n    var h = apply(from_ref, &x)\n    return async::block_on<int>(h) - 41\n}\n"
    expect_compile_success_with_mod(env, "future_hrtb_callback_same_scope", ch, NEG_MOD_ASYNC_STD)
}

@test
func future_handle_free_callback_same_scope_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &int) : int {\n    var u = await async::yield_now()\n    return *x\n}\nfunc <'b> from_ref(x : &'b int) : core::async::FutureHandle<'b, int> {\n    return work(x)\n}\nfunc <'a> apply(f : (x : &'a int) => core::async::FutureHandle<'a, int>, x : &'a int) : core::async::FutureHandle<'a, int> {\n    return f(x)\n}\npublic func main() : int {\n    var x = 41\n    var h = apply(from_ref, &x)\n    return async::block_on<int>(h) - 41\n}\n"
    expect_compile_success_with_mod(env, "future_free_callback_same_scope", ch, NEG_MOD_ASYNC_STD)
}

@test
func future_handle_same_scope_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "async func work(x : &std::string) : int {\n    var u = await async::yield_now()\n    return x.at(0) as int\n}\npublic func main() : int {\n    var s = std::string(\"A\")\n    var h = work(&s)\n    var r = async::block_on<int>(h)\n    return r - 65\n}\n"
    expect_compile_success_with_mod(env, "future_same_scope", ch, NEG_MOD_ASYNC_STD)
}

@test
func fn_bound_accepts_callable(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <F> accept(f : F) : int where F : core::ops::Fn<() => int> {\n    return 1\n}\npublic func main() : int {\n    return accept(||() => { return 1 }) - 1\n}\n"
    expect_compile_success_with_mod(env, "fn_bound_callable", ch, NEG_MOD_STD_CORE)
}

@test
func fn_bound_rejects_noncallable(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <F> accept(f : F) : int where F : core::ops::Fn<() => int> {\n    return 1\n}\npublic func main() : int {\n    return accept(1)\n}\n"
    expect_compile_error_with_mod(env, "fn_bound_noncallable", ch, "SAFE-MOVE-002", NEG_MOD_STD_CORE)
}

@test
func fn_bound_rejects_fn_once_as_fn(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <F> accept(f : F) : int where F : core::ops::Fn<() => int> {\n    return 1\n}\npublic func main() : int {\n    var f : std::FnOnce<() => int> = ||() => { return 1 }\n    return accept(f)\n}\n"
    expect_compile_error_with_mod(env, "fn_bound_once_as_fn", ch, "SAFE-MOVE-002", NEG_MOD_STD_CORE)
}

@test
func fn_bound_generic_call_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <F> call(f : F) : int where F : core::ops::Fn<() => int> {\n    return f()\n}\npublic func main() : int {\n    return call(||() => { return 1 }) - 1\n}\n"
    expect_compile_success_with_mod(env, "fn_bound_generic_call", ch, NEG_MOD_STD_CORE)
}

@test
func inferred_fn_once_double_call_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var s = std::string(\"hello\")\n    var f = |s|() => { return s }\n    var a = f()\n    var b = f()\n    return a.size() as int + b.size() as int - 10\n}\n"
    expect_compile_error_with_mod(env, "inferred_fn_once_double_call", ch, "FnOnce callback cannot be called after it was moved", NEG_MOD_STD_CORE)
}

@test
func fn_once_bound_generic_call_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <F> consume(f : F) : int where F : core::ops::FnOnce<() => int> {\n    return f()\n}\npublic func main() : int {\n    var s = 20\n    var f : std::FnOnce<() => int> = |s|() => { return s + 1 }\n    return consume(f) - 21\n}\n"
    expect_compile_success_with_mod(env, "fn_once_bound_generic_call", ch, NEG_MOD_STD_CORE)
}

@test
func fn_once_bound_double_call_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <F> consume(f : F) : int where F : core::ops::FnOnce<() => int> {\n    var a = f()\n    var b = f()\n    return a + b\n}\npublic func main() : int {\n    var s = 20\n    var f : std::FnOnce<() => int> = |s|() => { return s }\n    return consume(f)\n}\n"
    expect_compile_error_with_mod(env, "fn_once_bound_double_call", ch, "FnOnce callback cannot be called after it was moved", NEG_MOD_STD_CORE)
}

@test
func fn_mut_field_const_receiver_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder {\n    var f : std::FnMut<() => int>\n}\npublic func main() : int {\n    const h = Holder { f : ||() => { return 1 } }\n    return h.f()\n}\n"
    expect_compile_error_with_mod(env, "fn_mut_field_const_receiver", ch, "SAFE-MOVE-003", NEG_MOD_STD_CORE)
}

@test
func fn_once_capture_move_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var s = std::string(\"hello\")\n    var f : std::FnOnce<() => std::string> = |s|() => {\n        return s\n    }\n    var out = f()\n    return out.size() as int - 5\n}\n"
    expect_compile_success_with_mod(env, "fn_once_capture_move", ch, NEG_MOD_STD_CORE)
}

@test
func fn_reusable_capture_move_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var s = std::string(\"hello\")\n    var f : std::Fn<() => std::string> = |s|() => {\n        return s\n    }\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "fn_reusable_capture_move", ch, "SAFE-MOVE-002", NEG_MOD_STD_CORE)
}

@test
func fn_once_cannot_move_capture_twice(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var s = std::string(\"hello\")\n    var f : std::FnOnce<() => std::string> = |s|() => {\n        var a = s\n        var b = s\n        return a\n    }\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "fn_once_double_capture_move", ch, "SAFE-MOVE-002", NEG_MOD_STD_CORE)
}

@test
func fn_once_cannot_be_called_twice(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var f : std::FnOnce<() => int> = ||() => { return 1 }\n    var a = f()\n    var b = f()\n    return a + b\n}\n"
    expect_compile_error_with_mod(env, "fn_once_double_call", ch, "FnOnce callback cannot be called after it was moved", NEG_MOD_STD_CORE)
}

@test
func fn_once_single_call_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var f : std::FnOnce<() => int> = ||() => { return 1 }\n    return f()\n}\n"
    expect_compile_success_with_mod(env, "fn_once_single_call", ch, NEG_MOD_STD_CORE)
}

@test
func fn_mut_requires_mutable_receiver(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    const f : std::FnMut<() => int> = ||() => { return 1 }\n    return f()\n}\n"
    expect_compile_error_with_mod(env, "fn_mut_const_receiver", ch, "SAFE-MOVE-003", NEG_MOD_STD_CORE)
}

@test
func fn_mut_mutable_call_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var f : std::FnMut<() => int> = ||() => { return 1 }\n    return f()\n}\n"
    expect_compile_success_with_mod(env, "fn_mut_mutable_call", ch, NEG_MOD_STD_CORE)
}

@test
func neg_boxed_dyn_view_cannot_return_local(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "interface Show {\n    func show(&self) : int\n}\nstruct S { var n : int }\nimpl Show for S { func show(&self) : int { return n } }\nfunc make_boxed() : std::Box<dyn Show> {\n    var s = S { n : 7 }\n    return std::box<dyn Show>(dyn<Show>(s))\n}\npublic func main() : int {\n    var b = make_boxed()\n    return b.get().show() - 7\n}\n"
    expect_compile_error_with_mod(env, "boxed_dyn_local_return", ch, "SAFE-LIFE-001", NEG_MOD_STD_CORE)
}

@test
func neg_boxed_dyn_view_cannot_outlive_referent(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "interface Show {\n    func show(&self) : int\n}\nstruct S { var n : int }\nimpl Show for S { func show(&self) : int { return n } }\npublic func main() : int {\n    var b : std::Box<dyn Show>\n    {\n        var s = S { n : 7 }\n        b = std::box<dyn Show>(dyn<Show>(s))\n    }\n    return b.get().show() - 7\n}\n"
    expect_compile_error_with_mod(env, "boxed_dyn_scope_escape", ch, "SAFE-LIFE-002", NEG_MOD_STD_CORE)
}

@test
func neg_dyn_send_bound_requires_send_concrete_value(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "interface Show {\n    func show(&self) : int\n}\nstruct RcImpl { var r : std::Rc<int> }\nimpl Show for RcImpl { func show(&self) : int { return *self.r.get() } }\npublic func main() : int {\n    var v = RcImpl { r : std::rc(1) }\n    var d : dyn Show + Send = dyn<Show + Send>(v)\n    return d.show() - 1\n}\n"
    expect_compile_error_with_mod(env, "dyn_send_bound_requires_send", ch, "SAFE-SEND-003", NEG_MOD_STD_CORE)
}

@test
func neg_dyn_unpin_bound_rejects_phantom_pinned(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "interface Show {\n    func show(&self) : int\n}\nstruct PinnedImpl { var p : core::PhantomPinned }\nimpl Show for PinnedImpl { func show(&self) : int { return 1 } }\npublic func main() : int {\n    var v = PinnedImpl { p : core::PhantomPinned {} }\n    var d : dyn Show + Unpin = dyn<Show + Unpin>(v)\n    return d.show() - 1\n}\n"
    expect_compile_error_with_mod(env, "dyn_unpin_phantom_pinned", ch, "SAFE-SEND-003", NEG_MOD_STD_CORE)
}

@test
func neg_dyn_static_method_is_not_object_safe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "interface Factory {\n    func make() : int\n}\nstruct FactoryImpl { var n : int }\nimpl Factory for FactoryImpl {\n    func make() : int { return n }\n}\npublic func main() : int {\n    var s = FactoryImpl { n : 1 }\n    var d : dyn Factory = dyn<Factory>(s)\n    return d.make() - 1\n}\n"
    expect_compile_error_with_mod(env, "dyn_static_method_not_object_safe", ch, "not object safe", NEG_MOD_CORE)
}

@test
func neg_dyn_object_is_not_send(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "interface Show {\n    func show(&self) : int\n}\nstruct RcImpl {\n    var r : std::Rc<int>\n}\nimpl Show for RcImpl {\n    func show(&self) : int { return *self.r.get() }\n}\nfunc worker(x : dyn Show) : int { return x.show() }\npublic func main() : int {\n    var v = RcImpl { r : std::rc(1) }\n    var d : dyn Show = dyn<Show>(v)\n    var t = std::thread.spawn<dyn Show, int>(worker, d)\n    return t.join() - 1\n}\n"
    expect_compile_error_with_mod(env, "dyn_object_not_send", ch, "does not satisfy", NEG_MOD_STD_CORE)
}

@test
func neg_async_sender_forgery_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var s = async::Sender<int> { shared : null }\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "async_sender_forgery", ch, "SAFE-VIS-001", NEG_MOD_ASYNC_STD)
}

@test
func neg_immutable_global_declared_not_sync(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct X {\n    var v : int\n}\nimpl !Sync for X { }\nconst G : X = X { v : 1 }\npublic func main() : int {\n    return G.v - 1\n}\n"
    expect_compile_error_with_mod(env, "global_declared_not_sync", ch, "SAFE-GLOBAL-002", NEG_MOD_STD_CORE)
}

@test
func mutable_global_ref_escape_warns(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // A `&mut` handed out from an accessor is a `&mut` every caller holds at
    // once; `unsafe` (which SAFE-GLOBAL-001 requires) asserts the lock exists.
    // SAFE-GLOBAL-003 reports it, once per global.
    // a raw-pointer field makes the type structurally `!Sync` — the shape of the
    // site struct that was shared across request threads
    var ch = "public struct Site {\n    var p : *mut int\n}\n@never_destructed var site : Site\npublic func site_mut() : &mut Site {\n    return unsafe(&mut site)\n}\npublic func main() : int {\n    return 0\n}\n"
    expect_compile_warning_id(env, "mutable_global_ref_escape", ch, "SAFE-GLOBAL-003")
}

@test
func neg_safe_send_impl_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Raw {\n    var p : *mut int\n}\nimpl Send for Raw {}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "safe_send_impl", ch, "SAFE-AUTO-001", NEG_MOD_CORE)
}

@test
func generic_function_inferred_bound_checked(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Row {\n    var x : int\n}\nfunc <T> f(x : T) : int where T: Copy {\n    return 0\n}\npublic func main() : int {\n    var r = Row { x : 1 }\n    return f(r)\n}\n"
    expect_compile_error_with_mod(env, "generic_fn_inferred_bound", ch, "SAFE-COPY-001", NEG_MOD_CORE)
}

@test
func generic_function_explicit_bound_checked(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Row {\n    var x : int\n}\nfunc <T> f(x : T) : int where T: Copy {\n    return 0\n}\npublic func main() : int {\n    var r = Row { x : 1 }\n    return f<Row>(r)\n}\n"
    expect_compile_error_with_mod(env, "generic_fn_explicit_bound", ch, "SAFE-COPY-001", NEG_MOD_CORE)
}

@test
func generic_function_bound_ok(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Row {\n    var x : int\n}\nimpl Copy for Row {}\nfunc <T> f(x : T) : int where T: Copy {\n    return 0\n}\npublic func main() : int {\n    var r = Row { x : 1 }\n    return f(r) + f<Row>(r)\n}\n"
    expect_compile_output_not_contains(env, "generic_fn_bound_ok", ch, "SAFE-COPY", NEG_MOD_CORE)
}

@test
func send_bound_structural_ok(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Send {\n        return 0\n    }\n}\nstruct Safe {\n    var x : int\n    var r : &int\n}\npublic func main() : int {\n    var h = Holder<Safe> { data = null }\n    return h.check()\n}\n"
    expect_compile_output_not_contains(env, "send_structural_ok", ch, "does not satisfy where clause constraint", NEG_MOD_CORE)
}

@test
func sync_bound_structural_ok(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Sync {\n        return 0\n    }\n}\nstruct Safe {\n    var x : int\n    var r : &int\n}\npublic func main() : int {\n    var h = Holder<Safe> { data = null }\n    return h.check()\n}\n"
    expect_compile_output_not_contains(env, "sync_structural_ok", ch, "does not satisfy where clause constraint", NEG_MOD_CORE)
}

@test
func neg_send_raw_pointer_field(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Send {\n        return 0\n    }\n}\nstruct Unsafe {\n    var p : *mut int\n}\npublic func main() : int {\n    var h = Holder<Unsafe> { data = null }\n    return h.check()\n}\n"
    expect_compile_error_with_mod(env, "send_raw_pointer", ch, "does not satisfy where clause constraint 'T : Send'", NEG_MOD_CORE)
}

@test
func neg_send_phantom_raw_pointer(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Send {\n        return 0\n    }\n}\nstruct PhantomBad {\n    var marker : std::PhantomData<*mut int>\n}\npublic func main() : int {\n    var h = Holder<PhantomBad> { data = null }\n    return h.check()\n}\n"
    expect_compile_error_with_mod(env, "send_phantom_raw_pointer", ch, "does not satisfy where clause constraint 'T : Send'", NEG_MOD_STD_CORE)
}

@test
func clone_bound_copy_implies_clone(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using core::ops::Clone;\nstruct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Clone {\n        return 0\n    }\n}\nstruct Row {\n    var x : int\n}\nimpl Copy for Row {}\npublic func main() : int {\n    var h = Holder<Row> { data = null }\n    return h.check()\n}\n"
    expect_compile_output_not_contains(env, "clone_copy_implies", ch, "does not satisfy where clause constraint", NEG_MOD_CORE)
}

@test
func clone_bound_explicit_impl(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using core::ops::Clone;\nstruct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Clone {\n        return 0\n    }\n}\nstruct Row {\n    var x : int\n}\nimpl Clone for Row {\n    func clone(&self) : Row {\n        return Row { x : self.x }\n    }\n}\npublic func main() : int {\n    var h = Holder<Row> { data = null }\n    return h.check()\n}\n"
    expect_compile_output_not_contains(env, "clone_explicit_impl", ch, "does not satisfy where clause constraint", NEG_MOD_CORE)
}

@test
func neg_clone_bound_requires_impl(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using core::ops::Clone;\nstruct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Clone {\n        return 0\n    }\n}\nstruct Row {\n    var x : int\n}\npublic func main() : int {\n    var h = Holder<Row> { data = null }\n    return h.check()\n}\n"
    expect_compile_error_with_mod(env, "clone_bound_requires_impl", ch, "does not satisfy where clause constraint 'T : Clone'", NEG_MOD_CORE)
}

@test
func default_bound_uses_zero_arg_constructor(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using core::ops::Default;\nstruct D {\n    var x : int\n    @constructor\n    func make() : D {\n        return D { x : 0 }\n    }\n}\nfunc <T> f(x : T) : int where T: Default {\n    return 0\n}\npublic func main() : int {\n    var d = D()\n    return f<D>(d) + f<int>(1)\n}\n"
    expect_compile_output_not_contains(env, "default_bound_ok", ch, "does not satisfy where clause constraint", NEG_MOD_CORE)
}

@test
func generic_impl_where_clause_copy_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Wrapper<T> {\n    var value : T\n}\nimpl<T> Copy for Wrapper<T> where T: Copy {}\npublic func main() : int {\n    var w = Wrapper<int> { value : 3 }\n    return w.value - 3\n}\n"
    expect_compile_output_not_contains(env, "generic_impl_where_copy", ch, "SAFE-COPY", NEG_MOD_CORE)
}

@test
func neg_generic_impl_where_clause_canceled_by_missing_bound(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Wrapper<T> {\n    var value : T\n}\nimpl<T> Copy for Wrapper<T> {}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "generic_impl_where_missing", ch, "SAFE-COPY-003", NEG_MOD_CORE)
}

@test
func generic_impl_where_clause_bound_enforced(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "interface Show {\n    func show(&self) : int\n}\nstruct Wrapper<T> {\n    var value : T\n}\nimpl<T> Show for Wrapper<T> where T: Show {\n    func show(&self) : int {\n        return 0\n    }\n}\npublic func main() : int {\n    var w = Wrapper<int> { value : 3 }\n    return w.show()\n}\n"
    expect_compile_error(env, "generic_impl_where_bound", ch, "does not satisfy bound 'Show' required by this generic implementation")
}

@test
func generic_impl_where_clause_bound_ok(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "interface Show {\n    func show(&self) : int\n}\nstruct Row {\n    var x : int\n}\nimpl Show for Row {\n    func show(&self) : int {\n        return self.x\n    }\n}\nstruct Wrapper<T> {\n    var value : T\n}\nimpl<T> Show for Wrapper<T> where T: Show {\n    func show(&self) : int {\n        return 0\n    }\n}\npublic func main() : int {\n    var w = Wrapper<Row> { value : Row { x : 3 } }\n    return w.show()\n}\n"
    expect_compile_success(env, "generic_impl_where_bound_ok", ch)
}

@test
func destructor_valid_signatures_compile(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct A {\n    var x : int\n    @delete\n    func delete(&self) { }\n}\nstruct B {\n    var x : int\n    @delete\n    func delete(&mut self) { }\n}\npublic func main() : int { return 0 }\n"
    expect_compile_success(env, "destructor_valid_signatures", ch)
}

@test
func neg_destructor_value_self_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Bad {\n    var x : int\n    @delete\n    func delete(self) { }\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "destructor_value_self", ch, "SAFE-DROP-001")
}

@test
func neg_destructor_return_value_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Bad {\n    var x : int\n    @delete\n    func delete(&self) : int { return 1 }\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "destructor_return_value", ch, "SAFE-DROP-001")
}

@test
func neg_destructor_non_self_param_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Bad {\n    var x : int\n    @delete\n    func delete(x : int) { }\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "destructor_non_self_param", ch, "SAFE-DROP-001")
}

@test
func unsafe_deref_warning_has_code(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // Report-only rule: only raw pointers need unsafe; references do not.
    var ch = "public func main() : int {\n    var x : int = 1\n    var p = &raw x\n    return *p\n}\n"
    expect_compile_error(env, "unsafe_deref_warning_code", ch, "SAFE-UNSAFE-001")
}

@test
func reference_deref_is_safe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var x = 1\n    var r = &x\n    return *r\n}\n"
    expect_compile_success(env, "reference_deref_safe", ch)
}

@test
func raw_pointer_reborrow_warns(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var x = 1\n    var p = &raw mut x\n    var r = &*p\n    return *r\n}\n"
    expect_compile_error(env, "prov_raw_reborrow", ch, "SAFE-PROV-001")
}

@test
func raw_pointer_reference_cast_warns(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var x = 1\n    var p = &raw mut x\n    var r = p as &int\n    return *r\n}\n"
    expect_compile_error(env, "prov_raw_cast", ch, "SAFE-PROV-001")
}

@test
func raw_pointer_reborrow_in_unsafe_ok(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var x = 1\n    var p = &raw mut x\n    var r = unsafe(&*p)\n    return *r\n}\n"
    expect_compile_success(env, "prov_raw_reborrow_unsafe", ch)
}

@test
func neg_raw_pointer_field_projection(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct S { var x : int }\npublic func main() : int {\n    var p : *S = null\n    return p.x\n}\n"
    expect_compile_error(env, "raw_pointer_field_projection", ch, "SAFE-UNSAFE-001")
}

@test
func neg_raw_pointer_index(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var p : *int = null\n    return p[0]\n}\n"
    expect_compile_error(env, "raw_pointer_index", ch, "SAFE-UNSAFE-001")
}

@test
func neg_raw_pointer_arithmetic(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var p : *int = null\n    var q = p + 1\n    return 0\n}\n"
    expect_compile_error(env, "raw_pointer_arithmetic", ch, "SAFE-UNSAFE-001")
}

@test
func neg_raw_pointer_compound_arithmetic(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var p : *int = null\n    p += 1\n    return 0\n}\n"
    expect_compile_error(env, "raw_pointer_compound_arithmetic", ch, "SAFE-UNSAFE-001")
}

@test
func neg_raw_pointer_increment(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var p : *int = null\n    p++\n    return 0\n}\n"
    expect_compile_error(env, "raw_pointer_increment", ch, "SAFE-UNSAFE-001")
}

@test
func neg_raw_pointer_delete(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var p : *int = null\n    delete p\n    return 0\n}\n"
    expect_compile_error(env, "raw_pointer_delete", ch, "SAFE-UNSAFE-001")
}

@test
func neg_raw_pointer_dealloc(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var p : *int = null\n    dealloc p\n    return 0\n}\n"
    expect_compile_error(env, "raw_pointer_dealloc", ch, "SAFE-UNSAFE-001")
}

@test
func neg_vector_data_index_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using namespace std;\npublic func main() : int {\n    var v = vector<int>()\n    v.push(1)\n    return v.data()[0]\n}\n"
    expect_compile_error_with_mod(env, "vector_data_index", ch, "SAFE-UNSAFE-001", NEG_MOD_STD_CORE)
}

@test
func raw_pointer_projection_in_unsafe_ok(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct S { var x : int }\npublic func main() : int {\n    var s = S { x : 4 }\n    var p = &raw mut s\n    return unsafe(p.x)\n}\n"
    expect_compile_success(env, "raw_pointer_projection_unsafe", ch)
}

@test
func neg_placement_new_raw_pointer(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct S { var x : int }\npublic func main() : int {\n    var p : *S = null\n    new (p) S { x : 1 }\n    return 0\n}\n"
    expect_compile_error(env, "placement_new_raw_pointer", ch, "SAFE-UNSAFE-001")
}

@test
func neg_unsafe_func_pointer_call(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "unsafe func danger() : int { return 7 }\npublic func main() : int {\n    var f = danger\n    return f()\n}\n"
    expect_compile_error(env, "unsafe_func_pointer_call", ch, "SAFE-UNSAFE-002")
}

@test
func unsafe_func_pointer_call_in_unsafe_ok(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "unsafe func danger() : int { return 7 }\npublic func main() : int {\n    var f = danger\n    return unsafe(f())\n}\n"
    expect_compile_success(env, "unsafe_func_pointer_call_unsafe", ch)
}

@test
func unsafe_func_pointer_type_ok(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "unsafe func danger() : int { return 7 }\npublic func main() : int {\n    var f : unsafe () => int = danger\n    return unsafe(f())\n}\n"
    expect_compile_success(env, "unsafe_func_pointer_type", ch)
}

@test
func neg_extern_func_pointer_call(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@extern func getpid() : int\npublic func main() : int {\n    var f = getpid\n    return f()\n}\n"
    expect_compile_error(env, "extern_func_pointer_call", ch, "SAFE-UNSAFE-002")
}

@test
func neg_unsafe_func_pointer_coercion(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "unsafe func danger() : int { return 7 }\npublic func main() : int {\n    var f : () => int = danger\n    return 0\n}\n"
    expect_compile_error(env, "unsafe_func_pointer_coercion", ch, "SAFE-UNSAFE-002")
}

@test
func neg_unsafe_func_pointer_field_call(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "unsafe func danger() : int { return 7 }\nstruct Holder {\n    var f : unsafe () => int\n}\npublic func main() : int {\n    var h = Holder { f : danger }\n    return h.f()\n}\n"
    expect_compile_error(env, "unsafe_func_pointer_field_call", ch, "SAFE-UNSAFE-002")
}

@test
func neg_inline_asm_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    asm(\"nop\")\n    return 0\n}\n"
    expect_compile_error(env, "inline_asm_requires_unsafe", ch, "SAFE-UNSAFE-003")
}

@test
func inline_asm_in_unsafe_ok(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    unsafe { asm(\"nop\") }\n    return 0\n}\n"
    expect_compile_success(env, "inline_asm_unsafe", ch)
}

@test
func neg_mutable_global_access(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "var g : int = 3\npublic func main() : int {\n    return g\n}\n"
    expect_compile_error(env, "mutable_global_access", ch, "SAFE-GLOBAL-001")
}

@test
func mutable_global_access_in_unsafe_ok(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "var g : int = 3\npublic func main() : int {\n    return unsafe(g)\n}\n"
    expect_compile_success(env, "mutable_global_access_unsafe", ch)
}

@test
func neg_immutable_global_non_sync(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct S { var p : *int }\nconst g = S { p : null }\npublic func main() : int {\n    return 0\n}\n"
    expect_compile_error(env, "immutable_global_non_sync", ch, "SAFE-GLOBAL-002")
}

@test
func immutable_global_sync_ok(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "const g : int = 3\npublic func main() : int {\n    return g\n}\n"
    expect_compile_success(env, "immutable_global_sync", ch)
}

@test
func neg_extern_global_access(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@extern var errno : int\npublic func main() : int {\n    return errno\n}\n"
    expect_compile_error(env, "extern_global_access", ch, "SAFE-GLOBAL-001")
}

@test
func neg_named_unsafe_flag_removed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    unsafe \"no_lifetime_check\" { return 0 }\n}\n"
    expect_compile_error(env, "named_unsafe_flag_removed", ch, "named unsafe flags are not supported")
}

@test
func neg_conditional_where_generic_negative_applies(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using core::ops::Clone;\nstruct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Sync {\n        return 0\n    }\n}\nstruct Wrapper<T> {\n    var value : T\n}\nimpl<T> !Sync for Wrapper<T> where T: Clone {}\npublic func main() : int {\n    var h = Holder<Wrapper<int>> { data = null }\n    return h.check()\n}\n"
    expect_compile_error_with_mod(env, "conditional_where_generic_negative", ch, "is declared !Sync", NEG_MOD_STD_CORE)
}

@test
func neg_unsafe_cell_is_not_sync(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Sync {\n        return 0\n    }\n}\npublic func main() : int {\n    var h = Holder<std::UnsafeCell<int>> { data = null }\n    return h.check()\n}\n"
    expect_compile_error_with_mod(env, "unsafe_cell_not_sync", ch, "is declared !Sync", NEG_MOD_STD_CORE)
}

@test
func unsafe_cell_is_send(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Send {\n        return 0\n    }\n}\npublic func main() : int {\n    var h = Holder<std::UnsafeCell<int>> { data = null }\n    return h.check()\n}\n"
    expect_compile_output_not_contains(env, "unsafe_cell_send", ch, "does not satisfy", NEG_MOD_STD_CORE)
}

@test
func neg_vector_get_ref_is_immutable(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var v = std::vector<int>()\n    v.push(1)\n    var r = v.at_ref(0)\n    *r = 2\n    return v.get(0)\n}\n"
    expect_compile_error_with_mod(env, "vector_get_ref_immutable", ch, "cannot assign to a non mutable value", NEG_MOD_STD_CORE)
}

@test
func nested_unsafe_send_impl_is_honored(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // The raw-pointer field is not Send structurally, but the nested type's
    // explicit unsafe impl must make the containing aggregate Send too.
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Send {\n        return 0\n    }\n}\nstruct Raw {\n    var p : *mut int\n}\nunsafe impl Send for Raw {}\nstruct Nested {\n    var raw : Raw\n}\npublic func main() : int {\n    var h = Holder<Nested> { data = null }\n    return h.check()\n}\n"
    expect_compile_output_not_contains(env, "nested_unsafe_send", ch, "does not satisfy", NEG_MOD_CORE)
}

@test
func neg_nested_raw_without_send_impl(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Send {\n        return 0\n    }\n}\nstruct Raw {\n    var p : *mut int\n}\nstruct Nested {\n    var raw : Raw\n}\npublic func main() : int {\n    var h = Holder<Nested> { data = null }\n    return h.check()\n}\n"
    expect_compile_error_with_mod(env, "nested_raw_not_send", ch, "does not satisfy", NEG_MOD_CORE)
}

@test
func neg_non_null_is_not_send(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Send {\n        return 0\n    }\n}\npublic func main() : int {\n    var h = Holder<std::NonNull<int>> { data = null }\n    return h.check()\n}\n"
    expect_compile_error_with_mod(env, "non_null_not_send", ch, "does not satisfy", NEG_MOD_STD_CORE)
}

@test
func neg_non_null_is_not_sync(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Sync {\n        return 0\n    }\n}\npublic func main() : int {\n    var h = Holder<std::NonNull<int>> { data = null }\n    return h.check()\n}\n"
    expect_compile_error_with_mod(env, "non_null_not_sync", ch, "does not satisfy", NEG_MOD_STD_CORE)
}

@test
func neg_manually_drop_follows_inner_send(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Send {\n        return 0\n    }\n}\npublic func main() : int {\n    var d = std::manually_drop(unsafe(std::non_null_unchecked<int>(null)))\n    var h = Holder<std::ManuallyDrop<std::NonNull<int>>> { data = null }\n    return h.check()\n}\n"
    expect_compile_error_with_mod(env, "manually_drop_inner_send", ch, "does not satisfy", NEG_MOD_STD_CORE)
}

@test
func neg_maybe_uninit_follows_inner_send(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Send {\n        return 0\n    }\n}\npublic func main() : int {\n    var m = std::maybe_uninit<std::NonNull<int>>()\n    var h = Holder<std::MaybeUninit<std::NonNull<int>>> { data = null }\n    return h.check()\n}\n"
    expect_compile_error_with_mod(env, "maybe_uninit_inner_send", ch, "does not satisfy", NEG_MOD_STD_CORE)
}

@test
func neg_box_follows_inner_send(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Send {\n        return 0\n    }\n}\npublic func main() : int {\n    var b = std::box(unsafe(std::non_null_unchecked<int>(null)))\n    var h = Holder<std::Box<std::NonNull<int>>> { data = null }\n    return h.check()\n}\n"
    expect_compile_error_with_mod(env, "box_inner_send", ch, "does not satisfy", NEG_MOD_STD_CORE)
}

@test
func neg_box_follows_inner_sync(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Sync {\n        return 0\n    }\n}\npublic func main() : int {\n    var b = std::box(unsafe(std::non_null_unchecked<int>(null)))\n    var h = Holder<std::Box<std::NonNull<int>>> { data = null }\n    return h.check()\n}\n"
    expect_compile_error_with_mod(env, "box_inner_sync", ch, "does not satisfy", NEG_MOD_STD_CORE)
}

@test
func neg_rc_is_not_send(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Send {\n        return 0\n    }\n}\npublic func main() : int {\n    var r = std::rc(1)\n    var h = Holder<std::Rc<int>> { data = null }\n    return h.check()\n}\n"
    expect_compile_error_with_mod(env, "rc_not_send", ch, "is declared !Send", NEG_MOD_STD_CORE)
}

@test
func neg_rc_is_not_sync(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Sync {\n        return 0\n    }\n}\npublic func main() : int {\n    var r = std::rc(1)\n    var h = Holder<std::Rc<int>> { data = null }\n    return h.check()\n}\n"
    expect_compile_error_with_mod(env, "rc_not_sync", ch, "is declared !Sync", NEG_MOD_STD_CORE)
}

@test
func neg_unsafe_function_call_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "unsafe func danger() : int { return 1 }\npublic func main() : int {\n    var x = danger()\n    return x\n}\n"
    expect_compile_error(env, "unsafe_fn_call", ch, "SAFE-UNSAFE-002")
}

@test
func neg_unsafe_method_call_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Reader {\n    var value : int\n    unsafe func read(&self) : int { return self.value }\n}\npublic func main() : int {\n    var r = Reader { value : 1 }\n    return r.read()\n}\n"
    expect_compile_error(env, "unsafe_method_call", ch, "SAFE-UNSAFE-002")
}

@test
func neg_ref_cell_is_not_sync(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Sync {\n        return 0\n    }\n}\npublic func main() : int {\n    var c = std::ref_cell(1)\n    var h = Holder<std::RefCell<int>> { data = null }\n    return h.check()\n}\n"
    expect_compile_error_with_mod(env, "ref_cell_not_sync", ch, "is declared !Sync", NEG_MOD_STD_CORE)
}

@test
func ref_cell_is_send_when_inner_is_send(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Send {\n        return 0\n    }\n}\npublic func main() : int {\n    var c = std::ref_cell(1)\n    var h = Holder<std::RefCell<int>> { data = null }\n    return h.check()\n}\n"
    expect_compile_output_not_contains(env, "ref_cell_send", ch, "does not satisfy", NEG_MOD_STD_CORE)
}

@test
func mutex_is_sync_when_inner_is_send(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Sync {\n        return 0\n    }\n}\npublic func main() : int {\n    var m = std::new_mutex(1)\n    var h = Holder<std::Mutex<int>> { data = null }\n    return h.check()\n}\n"
    expect_compile_output_not_contains(env, "mutex_sync_send", ch, "does not satisfy", NEG_MOD_STD_CORE)
}

@test
func neg_mutex_not_sync_when_inner_is_not_send(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Sync {\n        return 0\n    }\n}\npublic func main() : int {\n    var m = std::new_mutex(unsafe(std::non_null_unchecked<int>(null)))\n    var h = Holder<std::Mutex<std::NonNull<int>>> { data = null }\n    return h.check()\n}\n"
    expect_compile_error_with_mod(env, "mutex_inner_not_send", ch, "does not satisfy", NEG_MOD_STD_CORE)
}

@test
func neg_deque_get_ref_is_immutable(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var d = std::deque<int>()\n    d.push(1)\n    *d.get_ref(0) = 2\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "deque_get_ref_immutable", ch, "cannot assign to a non mutable", NEG_MOD_STD_CORE)
}

@test
func deque_get_mut_is_allowed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var d = std::deque<int>()\n    d.push(1)\n    *d.get_mut(0) = 2\n    return *d.get_ref(0)\n}\n"
    expect_compile_success_with_mod(env, "deque_get_mut_allowed", ch, NEG_MOD_STD_CORE)
}

@test
func neg_unsafe_cell_get_ref_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var c = std::unsafe_cell(1)\n    var r = c.get_ref()\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "unsafe_cell_safe_get_ref", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func neg_maybe_uninit_assume_init_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var m = std::maybe_uninit<int>()\n    var x = m.assume_init()\n    return x\n}\n"
    expect_compile_error_with_mod(env, "maybe_uninit_safe_assume", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func neg_manually_drop_take_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var d = std::manually_drop(1)\n    var x = d.take()\n    return x\n}\n"
    expect_compile_error_with_mod(env, "manually_drop_safe_take", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func neg_vector_set_len_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var v = std::vector<int>()\n    v.push(1)\n    v.set_len(2)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "vector_set_len_requires_unsafe", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func vector_set_len_allowed_in_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var v = std::vector<int>()\n    v.push(1)\n    unsafe { v.set_len(1) }\n    return v.size() as int\n}\n"
    expect_compile_success_with_mod(env, "vector_set_len_unsafe_ok", ch, NEG_MOD_STD_CORE)
}

@test
func neg_function_instance_make2_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func dtor(obj : *mut void) { }\npublic func main() : int {\n    var f = std::default_function_instance.make2(null, null, dtor, 0, 0)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "function_instance_make2_requires_unsafe", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func neg_by_reference_callback_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var x = 1\n    var f : std::function<() => int> = |&x|() => { return *x }\n    return f()\n}\n"
    expect_compile_error_with_mod(env, "by_ref_callback_safe", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func neg_by_reference_callback_argument_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func take(f : std::function<() => int>) : int { return 0 }\npublic func main() : int {\n    var x = 1\n    return take(|&x|() => { return *x })\n}\n"
    expect_compile_error_with_mod(env, "by_ref_callback_arg_safe", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func neg_by_value_reference_capture_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var x = 1\n    var r = &x\n    var f : std::function<() => int> = |r|() => { return *r }\n    return f()\n}\n"
    expect_compile_error_with_mod(env, "by_value_reference_capture", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func by_reference_callback_in_unsafe_is_allowed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var x = 1\n    unsafe {\n        var f : std::function<() => int> = |&x|() => { return *x }\n        return f()\n    }\n}\n"
    expect_compile_output_not_contains(env, "by_ref_callback_unsafe", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func neg_returning_by_reference_capture_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func make() : std::function<() => int> {\n    var x = 1\n    return |&x|() => { return *x }\n}\npublic func main() : int { return make()() }\n"
    expect_compile_error_with_mod(env, "capture_escape_direct", ch, "SAFE-LIFE-001", NEG_MOD_STD_CORE)
}

@test
func neg_returning_tainted_capture_variable_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func make() : std::function<() => int> {\n    var x = 1\n    var f : std::function<() => int> = |&x|() => { return *x }\n    return f\n}\npublic func main() : int { return make()() }\n"
    expect_compile_error_with_mod(env, "capture_escape_variable", ch, "SAFE-LIFE-001", NEG_MOD_STD_CORE)
}

@test
func neg_returning_struct_with_by_reference_capture_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder {\n    var f : std::function<() => int>\n}\nfunc make() : Holder {\n    var x = 1\n    return Holder { f : |&x|() => { return *x } }\n}\npublic func main() : int { return make().f() }\n"
    expect_compile_error_with_mod(env, "capture_escape_struct", ch, "SAFE-LIFE-001", NEG_MOD_STD_CORE)
}

@test
func returning_by_value_capture_is_allowed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func make() : std::function<() => int> {\n    var x = 7\n    return |x|() => { return x }\n}\npublic func main() : int { return make()() }\n"
    expect_compile_output_not_contains(env, "capture_by_value_return", ch, "SAFE-LIFE-001", NEG_MOD_STD_CORE)
}

@test
func neg_function_instance_cannot_be_forged(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func dtor(obj : *mut void) { }\npublic func main() : int {\n    var f = std::default_function_instance {\n        fn_pointer : null,\n        fn_data_ptr : null,\n        buffer : zeroed<[32]char>(),\n        dtor : dtor,\n        is_heap : false\n    }\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "function_instance_forge", ch, "SAFE-VIS-001", NEG_MOD_STD_CORE)
}

@test
func neg_option_take_requires_mutable_receiver(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var o = std::Option.Some<int>(1)\n    const c = o\n    var x = c.take()\n    return x\n}\n"
    expect_compile_error_with_mod(env, "option_take_immutable", ch, "mutable implicit self", NEG_MOD_STD_CORE)
}

@test
func rwlock_is_send_and_sync_when_inner_qualifies(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Send + Sync {\n        return 0\n    }\n}\npublic func main() : int {\n    var rw = std::new_rwlock(1)\n    var h = Holder<std::RwLock<int>> { data = null }\n    return h.check()\n}\n"
    expect_compile_output_not_contains(env, "rwlock_send_sync", ch, "does not satisfy", NEG_MOD_STD_CORE)
}

@test
func rwlock_is_send_when_inner_is_send(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Send {\n        return 0\n    }\n}\npublic func main() : int {\n    var rw = std::new_rwlock(std::unsafe_cell(1))\n    var h = Holder<std::RwLock<std::UnsafeCell<int>>> { data = null }\n    return h.check()\n}\n"
    expect_compile_output_not_contains(env, "rwlock_send", ch, "does not satisfy", NEG_MOD_STD_CORE)
}

@test
func neg_rwlock_not_sync_when_inner_is_not_sync(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Sync {\n        return 0\n    }\n}\npublic func main() : int {\n    var rw = std::new_rwlock(std::unsafe_cell(1))\n    var h = Holder<std::RwLock<std::UnsafeCell<int>>> { data = null }\n    return h.check()\n}\n"
    expect_compile_error_with_mod(env, "rwlock_inner_not_sync", ch, "does not satisfy", NEG_MOD_STD_CORE)
}

@test
func arc_is_send_and_sync_when_inner_qualifies(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Send + Sync {\n        return 0\n    }\n}\npublic func main() : int {\n    var a = std::arc(1)\n    var h = Holder<std::Arc<int>> { data = null }\n    return h.check()\n}\n"
    expect_compile_output_not_contains(env, "arc_send_sync", ch, "does not satisfy", NEG_MOD_STD_CORE)
}

@test
func neg_arc_not_send_when_inner_is_not_send(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Send {\n        return 0\n    }\n}\npublic func main() : int {\n    var a = std::arc(unsafe(std::non_null_unchecked<int>(null)))\n    var h = Holder<std::Arc<std::NonNull<int>>> { data = null }\n    return h.check()\n}\n"
    expect_compile_error_with_mod(env, "arc_inner_not_send", ch, "does not satisfy", NEG_MOD_STD_CORE)
}

@test
func neg_option_clone_requires_clone(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var o = std::Option.Some<std::NonNull<int>>(unsafe(std::non_null_unchecked<int>(null)))\n    var c = o.clone()\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "option_clone_bound", ch, "Clone", NEG_MOD_STD_CORE)
}

@test
func neg_vector_clone_requires_clone(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var v = std::vector<std::NonNull<int>>()\n    var c = v.clone()\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "vector_clone_bound", ch, "Clone", NEG_MOD_STD_CORE)
}

@test
func waker_is_send_and_sync(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <T> needs_send(v : T) : int where T : Send { return 0 }\nfunc <T> needs_sync(v : T) : int where T : Sync { return 0 }\npublic func main() : int {\n    var w = core::async::Waker.empty()\n    var w2 = core::async::Waker.empty()\n    return needs_send(w) + needs_sync(w2)\n}\n"
    expect_compile_success_with_mod(env, "waker_send_sync", ch, NEG_MOD_CORE)
}

@test
func waker_private_fields_cannot_be_initialized_directly(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var w = core::async::Waker { data : null, vtbl : null }\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "waker_private_init", ch, "SAFE-VIS-001", NEG_MOD_CORE)
}

@test
func waker_from_raw_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var w = core::async::Waker.from_raw(null, null)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "waker_from_raw_safe", ch, "SAFE-UNSAFE-002", NEG_MOD_CORE)
}

@test
func waker_from_raw_unsafe_and_empty_are_usable(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var w = unsafe(core::async::Waker.from_raw(null, null))\n    var e = core::async::Waker.empty()\n    e.wake()\n    var e2 = e.clone()\n    e2.wake()\n    return 0\n}\n"
    expect_compile_success_with_mod(env, "waker_constructors", ch, NEG_MOD_CORE)
}

@test
func extern_call_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@extern func abs(v : int) : int\npublic func main() : int {\n    return abs(-1)\n}\n"
    expect_compile_error(env, "ffi_extern_call", ch, "SAFE-FFI-001")
}

@test
func extern_call_in_unsafe_ok(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@extern func abs(v : int) : int\npublic func main() : int {\n    return unsafe(abs(-1))\n}\n"
    expect_compile_success(env, "ffi_extern_call_unsafe", ch)
}

@test
func neg_generic_unsafe_function_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // Generic calls link to the GenericFuncDecl wrapper, not the concrete
    // FunctionDeclaration copy. The parser must put `unsafe` on its master.
    var ch = "unsafe func <T> danger(x : T) : T { return x }\npublic func main() : int {\n    var x = danger<int>(1)\n    return x\n}\n"
    expect_compile_error(env, "generic_unsafe_fn_call", ch, "SAFE-UNSAFE-002")
}

@test
func neg_thread_spawn_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // `spawn` moves a raw entry/argument pair to another thread; the compiler
    // cannot prove the pointee outlives the thread or that captures are Send.
    var ch = "func entry(arg : *void) : *void { return null }\npublic func main() : int {\n    var t = std::concurrent.spawn(entry, null)\n    t.join()\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "thread_spawn_requires_unsafe", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func neg_async_spawn_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // The future frame's captures are erased, so `spawn` cannot check
    // Send/'static; submitting it is an explicit unsafe boundary.
    var ch = "async func one() : int { return 1 }\npublic func main() : int {\n    var h = async::raw::spawn<int>(one())\n    return async::block_on<int>(h) - 1\n}\n"
    expect_compile_error_with_mod(env, "async_spawn_requires_unsafe", ch, "SAFE-UNSAFE-002", NEG_MOD_ASYNC_STD)
}

@test
func neg_thread_from_raw_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var t = std::concurrent.Thread.from_raw(0 as usize)\n    t.join()\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "thread_from_raw_requires_unsafe", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func neg_thread_handle_cannot_be_forged(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var t = std::concurrent.Thread { handle : 0 as usize }\n    t.join()\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "thread_handle_forged", ch, "SAFE-VIS-001", NEG_MOD_STD_CORE)
}

@test
func neg_by_value_extern_on_unsupported_target_rejected(env : &mut TestEnv) {
    // The target-aware C ABI/SAFE-FFI-003 gate is the LLVM backend; TCCCompiler
    // delegates aggregate layout to the host C compiler. RISC-V still has no
    // classifier, so it must remain fail-closed.
    if(intrinsics::get_backend_name() != "LLVM") { return }
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@extern struct Pair { var a : int; var b : int }\n@extern func pair_sum(p : Pair) : int\npublic func main() : int {\n    var p = Pair { a : 1, b : 2 }\n    return unsafe(pair_sum(p))\n}\n"
    expect_compile_error_with_target(env, "ffi_unsupported_target", ch, "SAFE-FFI-003", NEG_MOD, "riscv64-unknown-linux-gnu")
}

@test
func ffi_i386_and_arm32_by_value_extern_are_classified(env : &mut TestEnv) {
    // The C ABI gate must accept targets with a real classifier. The host may
    // still fail to link a cross-target executable; only SAFE-FFI-003 matters.
    if(intrinsics::get_backend_name() != "LLVM") { return }
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@extern struct Pair { var a : int; var b : int }\n@extern func pair_sum(p : Pair) : int\npublic func main() : int {\n    var p = Pair { a : 1, b : 2 }\n    return unsafe(pair_sum(p))\n}\n"
    expect_compile_target_no_diagnostic(env, "ffi_i386_sysv_target", ch, "SAFE-FFI-003", NEG_MOD, "i386-unknown-linux-gnu")
    expect_compile_target_no_diagnostic(env, "ffi_i386_windows_target", ch, "SAFE-FFI-003", NEG_MOD, "i386-pc-windows-msvc")
    expect_compile_target_no_diagnostic(env, "ffi_arm32_soft_target", ch, "SAFE-FFI-003", NEG_MOD, "armv7-unknown-linux-gnueabi")
    expect_compile_target_no_diagnostic(env, "ffi_arm32_hard_target", ch, "SAFE-FFI-003", NEG_MOD, "armv7-unknown-linux-gnueabihf")
    expect_compile_target_no_diagnostic(env, "ffi_arm64_windows_target", ch, "SAFE-FFI-003", NEG_MOD, "aarch64-pc-windows-msvc")
    var stdcall_src = "@extern @stdcall public func std_call_fn(x : int) : int\npublic func main() : int { return 0 }\n"
    expect_compile_target_no_diagnostic(env, "ffi_i386_windows_stdcall", stdcall_src, "SAFE-FFI-006", NEG_MOD, "i386-pc-windows-msvc")
}

@test
func neg_extern_callback_by_value_aggregate_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@extern struct Pair { var a : int; var b : int }\n@extern func register_cb(cb : (p : Pair) => int) : int\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "extern_callback_aggregate", ch, "SAFE-FFI-005")
}

@test
func neg_extern_callback_returning_aggregate_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@extern struct Pair { var a : int; var b : int }\n@extern func make_cb() : () => Pair\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "extern_callback_aggregate_return", ch, "SAFE-FFI-005")
}

@test
func extern_scalar_callback_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@extern func register_cb(cb : (x : int) => int) : int\npublic func main() : int { return 0 }\n"
    expect_compile_success(env, "extern_scalar_callback", ch)
}

@test
func extern_pointer_aggregate_callback_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@extern struct Pair { var a : int; var b : int }\n@extern func register_cb(cb : (p : *mut Pair) => int) : int\npublic func main() : int { return 0 }\n"
    expect_compile_success(env, "extern_pointer_aggregate_callback", ch)
}

@test
func extern_callback_conventions_on_i386_windows(env : &mut TestEnv) {
    if(intrinsics::get_backend_name() != "LLVM") { return }
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // The default C callback convention on 32-bit Windows is cdecl, which
    // matches the internal function ABI for scalar/pointer signatures.
    var cdecl = "@extern func register_cb(cb : (x : int) => int) : int\npublic func main() : int { return 0 }\n"
    expect_compile_target_no_diagnostic(env, "extern_cdecl_callback_i386_windows", cdecl, "SAFE-FFI-005", NEG_MOD, "i386-pc-windows-msvc")
    // An explicit stdcall callback type is represented on x86 32-bit.
    var stdcall = "@stdcall\ntype STDCALL_CB = (x : int) => int\n@extern func register_cb(cb : STDCALL_CB) : int\npublic func main() : int { return 0 }\n"
    expect_compile_target_no_diagnostic(env, "extern_stdcall_callback_i386_windows", stdcall, "SAFE-FFI-005", NEG_MOD, "i386-pc-windows-msvc")
    // A stdcall function declaration is not a cdecl callback value.
    var mismatch = "@stdcall\n@extern\nfunc std_cb(x : int) : int\n@extern func register_cb(cb : (x : int) => int) : int\npublic func main() : int {\n    unsafe { register_cb(std_cb) }\n    return 0\n}\n"
    expect_compile_error_with_target(env, "extern_stdcall_cdecl_mismatch", mismatch, "does not satisfy", NEG_MOD, "i386-pc-windows-msvc")
}

@test
func windows_i386_cstd_has_no_safety_diagnostics(env : &mut TestEnv) {
    if(intrinsics::get_backend_name() != "LLVM") { return }
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int { return 0 }\n"
    expect_check_target_no_diagnostic(env, "windows_i386_cstd_safety", ch, "SAFE-", NEG_MOD_CSTD, "i386-pc-windows-msvc")
    expect_check_target_no_diagnostic(env, "windows_i386_libs_safety", ch, "SAFE-", NEG_MOD_WIN_LIBS, "i386-pc-windows-msvc")
}

@test
func macos_target_libs_safety(env : &mut TestEnv) {
    unsafe {
        var ch = "public func main() : int { return 0 }\n"
        // POSIX builds include `async`, whose deliberately process-wide
        // executor/reactor globals emit the unrelated SAFE-GLOBAL-003 warning.
        // This test is about the target C ABI, so assert no SAFE-FFI diagnostic.
        expect_check_target_no_diagnostic(env, "macos_libs_safety", ch, "SAFE-FFI-", NEG_MOD_POSIX_LIBS, "x86_64-apple-darwin")
    }
}

@test
func freebsd_target_libs_safety(env : &mut TestEnv) {
    unsafe {
        var ch = "public func main() : int { return 0 }\n"
        // See the macOS case: SAFE-GLOBAL-003 on the async globals is not an
        // ABI diagnostic.
        expect_check_target_no_diagnostic(env, "freebsd_libs_safety", ch, "SAFE-FFI-", NEG_MOD_POSIX_LIBS, "x86_64-unknown-freebsd")
    }
}

@test
func neg_stdcall_unsupported_targets_rejected(env : &mut TestEnv) {
    if(intrinsics::get_backend_name() != "LLVM") { return }
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@extern @stdcall public func std_call_fn(x : int) : int\npublic func main() : int { return 0 }\n"
    // ARM32 has no stdcall convention.
    expect_compile_error_with_target(env, "stdcall_arm32", ch, "SAFE-FFI-006", NEG_MOD, "armv7-unknown-linux-gnueabi")
    // Variadic stdcall has no interoperable stack-cleanup rule.
    var variadic = "@extern @stdcall public func std_call_var(fmt : *char, _ : any...) : int\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_target(env, "stdcall_variadic", variadic, "SAFE-FFI-006", NEG_MOD, "i386-pc-windows-msvc")
}

@test
func neg_variadic_extern_aggregate_argument_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@extern struct Pair { var a : int; var b : int }\n@extern func take_ints(n : int, _ : any...) : int\npublic func main() : int {\n    var p = Pair { a : 1, b : 2 }\n    return unsafe(take_ints(1, p))\n}\n"
    expect_compile_error(env, "variadic_extern_aggregate", ch, "SAFE-FFI-004")
}

@test
func neg_extern_variant_by_value_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "variant Payload {\n    Value(n : int)\n}\n@extern func take(p : Payload) : int\npublic func main() : int {\n    var p = Payload.Value(1)\n    return unsafe(take(p))\n}\n"
    expect_compile_error(env, "extern_variant_by_value", ch, "SAFE-FFI-002")
}

@test
func neg_packed_field_shared_reference_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@packed struct Packed {\n    var tag : u8\n    var value : u32\n}\npublic func main() : int {\n    var p = Packed { tag : 1, value : 2 }\n    var r = &p.value\n    return 0\n}\n"
    expect_compile_error(env, "packed_field_shared_reference", ch, "SAFE-VALID-008")
}

@test
func neg_packed_field_mut_reference_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@repr(\"packed\") struct Packed {\n    var tag : u8\n    var value : u32\n}\npublic func main() : int {\n    var p = Packed { tag : 1, value : 2 }\n    var r = &mut p.value\n    return 0\n}\n"
    expect_compile_error(env, "packed_field_mut_reference", ch, "SAFE-VALID-008")
}

@test
func neg_nested_packed_field_reference_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@packed struct Inner { var x : int }\n@packed struct Outer { var inner : Inner }\npublic func main() : int {\n    var o = Outer { inner : Inner { x : 1 } }\n    var r = &o.inner.x\n    return 0\n}\n"
    expect_compile_error(env, "nested_packed_field_reference", ch, "SAFE-VALID-008")
}

@test
func neg_packed_array_element_reference_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@packed struct P { var xs : [4]int }\npublic func main() : int {\n    var p = P { xs : [1, 2, 3, 4] }\n    var r = &p.xs[1]\n    return 0\n}\n"
    expect_compile_error(env, "packed_array_element_reference", ch, "SAFE-VALID-008")
}

@test
func neg_transparent_requires_one_field(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@repr(\"transparent\")\nstruct Bad {\n    var a : int\n    var b : int\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "transparent_two_fields", ch, "SAFE-REPR-001")
}

@test
func neg_transparent_rejects_union(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@repr(\"transparent\")\nunion Bad {\n    var a : int\n    var b : uint\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "transparent_union", ch, "can only be applied to structs")
}

@test
func neg_transparent_rejects_packed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "@repr(\"transparent\")\n@packed\nstruct Bad { var a : int }\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "transparent_packed", ch, "cannot be combined")
}

@test
func neg_callback_cannot_move_noncopy_capture(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var s = std::string(\"a long captured value\")\n    var f : std::function<() => std::string> = |s|() => {\n        return s\n    }\n    return f().size() as int\n}\n"
    expect_compile_error_with_mod(env, "callback_move_noncopy_capture", ch, "SAFE-MOVE-002", NEG_MOD_STD_CORE)
}

@test
func neg_int_to_bool_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var b = 2 as bool\n    return b as int\n}\n"
    expect_compile_error(env, "int_to_bool_rejected", ch, "SAFE-VALID-002")
}

@test
func neg_invalid_enum_literal_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "enum Color : int {\n    Red,\n    Green\n}\npublic func main() : int {\n    var c = 99 as Color\n    return c as int\n}\n"
    expect_compile_error(env, "invalid_enum_literal", ch, "SAFE-VALID-003")
}

@test
func neg_zeroed_enum_without_zero_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "enum Color : int {\n    Red = 1,\n    Green = 2\n}\npublic func main() : int {\n    var c = zeroed<Color>()\n    return 0\n}\n"
    expect_compile_error(env, "zeroed_enum_without_zero", ch, "SAFE-VALID-004")
}

@test
func neg_comptime_heap_out_of_bounds_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    comptime {\n        var p = unsafe(malloc(4)) as *mut int\n        unsafe { p[1] = 1 }\n        unsafe(free(p))\n    }\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "comptime_heap_oob", ch, "out-of-bounds write", NEG_MOD_CSTD)
}

@test
func neg_comptime_heap_use_after_free_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    comptime {\n        var p = unsafe(malloc(4)) as *mut int\n        unsafe(free(p))\n        var x = unsafe(p[0])\n    }\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "comptime_heap_uaf", ch, "out-of-bounds read", NEG_MOD_CSTD)
}

@test
func neg_non_null_private_field_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var nn = std::NonNull<int> { ptr = null }\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "non_null_private_field", ch, "SAFE-VIS-001", NEG_MOD_STD_CORE)
}

@test
func neg_non_null_unchecked_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var nn = std::non_null_unchecked<int>(null)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "non_null_unchecked_safe", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func runtime_enum_cast_is_checked(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "enum E : int {\n    A = 1,\n    B = 2\n}\nfunc bad(n : int) : int {\n    var e = n as E\n    return 0\n}\npublic func main() : int {\n    return bad(1)\n}\n"
    expect_compile_success(env, "runtime_enum_cast_safe", ch)
}

@test
func neg_box_private_field_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var b = std::Box<int> { ptr = null }\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "box_private_field", ch, "SAFE-VIS-001", NEG_MOD_STD_CORE)
}

@test
func neg_box_unchecked_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var b = std::box_unchecked<int>(null)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "box_unchecked_safe", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func neg_rc_private_field_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var r = std::Rc<int> { ptr = null }\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "rc_private_field", ch, "SAFE-VIS-001", NEG_MOD_STD_CORE)
}

@test
func neg_weak_private_field_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var w = std::Weak<int> { ptr = null }\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "weak_private_field", ch, "SAFE-VIS-001", NEG_MOD_STD_CORE)
}

@test
func neg_arc_private_field_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var a = std::Arc<int> { ptr = null }\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "arc_private_field", ch, "SAFE-VIS-001", NEG_MOD_STD_CORE)
}

@test
func neg_arc_weak_private_field_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var w = std::ArcWeak<int> { ptr = null }\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "arc_weak_private_field", ch, "SAFE-VIS-001", NEG_MOD_STD_CORE)
}

@test
func neg_vector_internal_storage_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var v = std::vector<int>()\n    v.data_size = 5\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "vector_internal_size", ch, "cannot access internal member", NEG_MOD_STD_CORE)
}

@test
func neg_string_private_state_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var s = std::string()\n    s.state = '1'\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "string_private_state", ch, "cannot access private member", NEG_MOD_STD_CORE)
}

@test
func neg_refcell_internal_state_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var c = std::ref_cell(1)\n    c.state = 0\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "refcell_internal_state", ch, "cannot access internal member", NEG_MOD_STD_CORE)
}

@test
func neg_span_internal_size_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var s = std::span<int>()\n    s._size = 10\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "span_internal_size", ch, "cannot access internal member", NEG_MOD_STD_CORE)
}

@test
func neg_map_internal_size_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var m = std::unordered_map<int, int>()\n    m._size = 10\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "map_internal_size", ch, "cannot access internal member", NEG_MOD_STD_CORE)
}

@test
func neg_unordered_map_find_non_copy_value(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var map = std::unordered_map<int, std::string>()\n    var out = std::string(\"x\")\n    map.find(1, &mut out)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "unordered_map_find_non_copy_value", ch,
                                  "does not satisfy where clause constraint 'Value : Copy'",
                                  NEG_MOD_STD_CORE)
}

@test
func neg_ordered_map_find_non_copy_value(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var map = std::ordered_map<int, std::string>()\n    var out = std::string(\"x\")\n    map.find(1, &mut out)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "ordered_map_find_non_copy_value", ch,
                                  "does not satisfy where clause constraint 'Value : Copy'",
                                  NEG_MOD_STD_CORE)
}

@test
func neg_string_private_storage_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var s = std::string()\n    s.storage.sso.length = 0\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "string_private_storage", ch, "cannot access private member", NEG_MOD_STD_CORE)
}

@test
func neg_raw_mutex_internal_storage_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var m = std::mutex()\n    m.storage = []\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "raw_mutex_internal_storage", ch, "cannot access internal member", NEG_MOD_STD_CORE)
}

@test
func neg_pin_from_raw_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var p = core::Pin.from_raw<int>(null)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "pin_from_raw_safe", ch, "SAFE-UNSAFE-002", NEG_MOD_CORE)
}

@test
func pin_from_raw_call_generic_args_unsafe_usable(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var x = 1\n    var p = unsafe(core::Pin.from_raw<int>(null))\n    var q = unsafe(core::Pin.from_raw(&raw mut x))\n    return 0\n}\n"
    expect_compile_success_with_mod(env, "pin_from_raw_call_generic_args", ch, NEG_MOD_CORE)
}

@test
func neg_pin_internal_pointer_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var x = 1\n    var p = core::Pin<int> { ptr = &raw mut x }\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "pin_internal_ptr", ch, "SAFE-VIS-001", NEG_MOD_CORE)
}

@test
func neg_chunk_private_fields_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var c = core::iterable::Chunk<int> { ptr = null, len = 1 }\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "chunk_private_fields", ch, "SAFE-VIS-001", NEG_MOD_CORE)
}

@test
func neg_linear_safe_impl_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct BadLinear {\n    var data : [3]int\n}\nimpl core::iterable::Linear<int> for BadLinear {\n    func data(&self) : *int { return null }\n    func size(&self) : u64 { return 3 }\n}\npublic func main() : int {\n    var b = BadLinear { data : [1, 2, 3] }\n    var total = 0\n    for(var x in b) { total += x }\n    return total\n}\n"
    expect_compile_error_with_mod(env, "linear_safe_impl", ch, "SAFE-TRAIT-001", NEG_MOD_CORE)
}

@test
func neg_threadpool_future_constructor_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var f = std::concurrent.Future<int>(null)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "threadpool_future_ctor_unsafe", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func neg_u16_strlen_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    std::u16_strlen(null)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "u16_strlen_requires_unsafe", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func neg_unreachable_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    unreachable\n}\n"
    expect_compile_error_with_mod(env, "unreachable_requires_unsafe", ch,
                                  "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func unreachable_in_unsafe_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    unsafe {\n        unreachable\n    }\n}\n"
    expect_compile_success_with_mod(env, "unreachable_in_unsafe", ch, NEG_MOD_STD_CORE)
}

@test
func neg_pattern_else_unreachable_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using std::Option;\npublic func main() : int {\n    var o = Option.Some<int>(1)\n    var Some(x) = o else unreachable\n    return x\n}\n"
    expect_compile_error_with_mod(env, "pattern_else_unreachable_requires_unsafe", ch,
                                  "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func pattern_else_unreachable_in_unsafe_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using std::Option;\npublic func main() : int {\n    var o = Option.Some<int>(1)\n    var Some(x) = o else unsafe { unreachable }\n    return x\n}\n"
    expect_compile_success_with_mod(env, "pattern_else_unreachable_in_unsafe", ch, NEG_MOD_STD_CORE)
}

@test
func neg_split_views_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var s = std::string(\"a,b\")\n    var parts = s.split_views(',')\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "split_views_requires_unsafe", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func neg_dyn_box_fields_private(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "interface I { func value(&self) : int }\npublic func main() : int {\n    var b : std::DynBox<I>\n    b.data = null\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "dyn_box_private_fields", ch, "cannot access internal member", NEG_MOD_STD_CORE)
}

@test
func neg_dealloc_bytes_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    std::alloc::dealloc_bytes(null)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "dealloc_bytes_requires_unsafe", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func neg_global_allocator_debug_private(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var a = std::alloc::GlobalAllocator.make()\n    a._debug = null\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "allocator_debug_private", ch, "cannot access private member", NEG_MOD_STD_CORE)
}

@test
func neg_generic_safe_impl_of_unsafe_interface(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "unsafe interface BadIface {\n    func value(&self) : int\n}\nstruct G<T> {\n    var x : T\n}\nimpl <T> BadIface for G<T> {\n    func value(&self) : int { return 0 }\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "generic_safe_unsafe_iface", ch, "SAFE-TRAIT-001", NEG_MOD_CORE)
}

@test
func neg_string_view_raw_constructor_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var p : *char = null\n    var v = std::string_view(p, 1)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "string_view_raw_ctor", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func neg_span_raw_constructor_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var p : *int = null\n    var v = std::span<int>(p, 1)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "span_raw_ctor", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func neg_string_raw_constructor_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var p : *char = null\n    var v = std::string(p, 1)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "string_raw_ctor", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func neg_u16string_raw_constructor_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var p : *u16 = null\n    var v = std::u16string(p, 1)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "u16string_raw_ctor", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func neg_volatile_access_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    @volatile\n    var flag : u32 = 0\n    flag = 1\n    return flag as int\n}\n"
    expect_compile_error(env, "volatile_access_safe", ch, "SAFE-VALID-006")
}

@test
func neg_union_field_access_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "union U {\n    var a : int\n    var b : float\n}\npublic func main() : int {\n    var u = U { a : 1 }\n    return u.a\n}\n"
    expect_compile_error(env, "union_field_safe", ch, "SAFE-VALID-007")
}

@test
func neg_command_line_stream_raw_write_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using namespace std;\npublic func main() : int {\n    var s = CommandLineStream {}\n    s.writeStr(null, 0, 0u64)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "command_line_stream_raw_write", ch, "SAFE-UNSAFE-002", NEG_MOD_STD_CORE)
}

@test
func neg_static_mut_access(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "static mut g : int = 7\npublic func main() : int {\n    return g\n}\n"
    expect_compile_error(env, "static_mut_access", ch, "SAFE-GLOBAL-001")
}

@test
func static_immutable_access_ok(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "static g : int = 7\npublic func main() : int {\n    return g\n}\n"
    expect_compile_success(env, "static_immutable_access", ch)
}

@test
func neg_static_non_sync(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "static g : *int = null\npublic func main() : int {\n    return 0\n}\n"
    expect_compile_error(env, "static_non_sync", ch, "SAFE-GLOBAL-002")
}

@test
func neg_comptime_foreign_pointer_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    comptime {\n        var p = 0x1234 as *int\n        var x = unsafe(p[0])\n    }\n    return 0\n}\n"
    expect_compile_error(env, "comptime_foreign_pointer", ch, "out-of-bounds read")
}

@test
func neg_comptime_cross_frame_pointer_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "comptime func leak() : *int {\n    var x : int = 7\n    return unsafe(&raw mut x)\n}\npublic func main() : int {\n    comptime {\n        var p = leak()\n        var y = unsafe(p[0])\n    }\n    return 0\n}\n"
    expect_compile_error(env, "comptime_cross_frame_pointer", ch, "out-of-bounds read")
}

@test
func neg_comptime_printf_foreign_string_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    comptime {\n        printf(\"%s\", 0x1234 as *char)\n    }\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "comptime_printf_foreign_string", ch, "foreign", NEG_MOD_CSTD)
}


@test
func neg_thread_spawn_non_send_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func worker(x : std::Rc<int>) : int {\n    return x.strong_count() as int\n}\npublic func main() : int {\n    var h = std::thread.spawn<std::Rc<int>, int>(worker, std::rc(1))\n    return h.join() - 1\n}\n"
    expect_compile_error_with_mod(env, "thread_spawn_non_send", ch, "is declared !Send", NEG_MOD_STD_CORE)
}

@test
func neg_thread_spawn_non_static_reference_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func worker(x : &int) : int {\n    return *x\n}\npublic func main() : int {\n    var x = 1\n    var h = std::thread.spawn<&int, int>(worker, &x)\n    return h.join() - 1\n}\n"
    expect_compile_error_with_mod(env, "thread_spawn_non_static", ch, "SAFE-LIFE-004", NEG_MOD_STD_CORE)
}

@test
func neg_thread_spawn_void_non_static_reference_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func worker(x : &int) {\n}\npublic func main() : int {\n    var x = 1\n    var t = std::thread.spawn_void(worker, &x)\n    t.join()\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "thread_spawn_void_non_static", ch, "SAFE-LIFE-004", NEG_MOD_STD_CORE)
}

@test
func neg_thread_spawn_struct_with_non_static_reference_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder {\n    var r : &int\n}\nfunc worker(h : Holder) : int {\n    return *h.r\n}\npublic func main() : int {\n    var x = 1\n    var h = Holder { r : &x }\n    var t = std::thread.spawn<Holder, int>(worker, h)\n    return t.join() - 1\n}\n"
    expect_compile_error_with_mod(env, "thread_spawn_struct_non_static", ch, "SAFE-LIFE-004", NEG_MOD_STD_CORE)
}

@test
func neg_thread_spawn_vector_of_non_send_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func worker(v : std::vector<std::Rc<int> >) : int {\n    return v.size() as int\n}\npublic func main() : int {\n    var v = std::vector<std::Rc<int> >()\n    v.push(std::rc(1))\n    var t = std::thread.spawn<std::vector<std::Rc<int> >, int>(worker, v)\n    return t.join() - 1\n}\n"
    expect_compile_error_with_mod(env, "thread_spawn_vector_non_send", ch, "does not satisfy where clause constraint 'T : Send'", NEG_MOD_STD_CORE)
}

@test
func neg_thread_pool_future_of_rc_not_send(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <T> needs_send_type() : int where T : Send { return 0 }\npublic func main() : int {\n    return needs_send_type<std::concurrent.Future<std::Rc<int> > >()\n}\n"
    expect_compile_error_with_mod(env, "thread_pool_future_rc_not_send", ch,
                                  "does not satisfy where clause constraint 'T : Send'",
                                  NEG_MOD_STD_CORE)
}

@test
func neg_thread_spawn_mutex_guard_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func worker(g : std::MutexGuard<int>) : int {\n    return 0\n}\npublic func main() : int {\n    var m = std::new_mutex(1)\n    var g = m.lock()\n    var t = std::thread.spawn<std::MutexGuard<int>, int>(worker, g)\n    return t.join()\n}\n"
    expect_compile_error_with_mod(env, "thread_spawn_mutex_guard", ch, "is declared !Send", NEG_MOD_STD_CORE)
}

@test
func neg_shared_reference_to_explicit_not_sync_is_not_send(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <T> needs_send(v : T) : int where T : Send { return 0 }\nstruct NotSync {\n    var x : int\n}\nimpl !Sync for NotSync { }\npublic func main() : int {\n    var n = NotSync { x : 1 }\n    return needs_send(&n)\n}\n"
    expect_compile_error_with_mod(env, "shared_ref_not_sync_not_send", ch,
                                  "does not satisfy where clause constraint 'T : Send'",
                                  NEG_MOD_CORE)
}

@test
func neg_shared_reference_to_ref_cell_is_not_send(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <T> needs_send(v : T) : int where T : Send { return 0 }\npublic func main() : int {\n    var rc = std::ref_cell(1)\n    return needs_send(&rc)\n}\n"
    expect_compile_error_with_mod(env, "shared_ref_ref_cell_not_send", ch,
                                  "does not satisfy where clause constraint 'T : Send'",
                                  NEG_MOD_STD_CORE)
}

@test
func neg_generic_impl_bound_shared_ref_not_sync(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "interface Marker { }\nstruct Wrapper<T> {\n    var value : T\n}\nimpl<T> Marker for Wrapper<T> where T : Send { }\nfunc <T> needs_marker(v : T) : int where T : Marker { return 0 }\npublic func main() : int {\n    var rc = std::ref_cell(1)\n    var w = Wrapper<&std::RefCell<int>> { value : &rc }\n    return needs_marker(w)\n}\n"
    expect_compile_error_with_mod(env, "generic_impl_shared_ref_not_sync", ch,
                                  "does not satisfy where clause constraint 'T : Marker'",
                                  NEG_MOD_STD_CORE)
}

@test
func mutable_reference_to_send_not_sync_is_send(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <T> needs_send(v : T) : int where T : Send { return 0 }\nstruct NotSync {\n    var x : int\n}\nimpl !Sync for NotSync { }\npublic func main() : int {\n    var n = NotSync { x : 1 }\n    return needs_send(&mut n)\n}\n"
    expect_compile_success_with_mod(env, "mutable_ref_send_not_sync", ch, NEG_MOD_CORE)
}

@test
func neg_ref_cell_shared_is_not_sync(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <T> needs_sync(v : &T) : int where T : Sync { return 0 }\npublic func main() : int {\n    var rc = std::ref_cell(1)\n    return needs_sync(&rc)\n}\n"
    expect_compile_error_with_mod(env, "ref_cell_shared_not_sync", ch,
                                  "is declared !Sync", NEG_MOD_STD_CORE)
}

@test
func neg_rc_value_is_not_send(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <T> needs_send(v : T) : int where T : Send { return 0 }\npublic func main() : int {\n    var rc = std::rc(1)\n    return needs_send(rc)\n}\n"
    expect_compile_error_with_mod(env, "rc_value_not_send", ch,
                                  "is declared !Send",
                                  NEG_MOD_STD_CORE)
}

@test
func neg_mutex_guard_is_not_sync(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Sync {\n        return 0\n    }\n}\npublic func main() : int {\n    var m = std::new_mutex(1)\n    var g = m.lock()\n    var h = Holder<std::MutexGuard<int>> { data = null }\n    return h.check()\n}\n"
    expect_compile_error_with_mod(env, "mutex_guard_not_sync", ch, "is declared !Sync", NEG_MOD_STD_CORE)
}

@test
func neg_lock_guard_is_not_send(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <T> needs_send_type() : int where T : Send { return 0 }\npublic func main() : int {\n    return needs_send_type<std::lock_guard>()\n}\n"
    expect_compile_error_with_mod(env, "lock_guard_not_send", ch,
                                  "is declared !Send", NEG_MOD_STD_CORE)
}

@test
func neg_recursive_lock_guard_is_not_send(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <T> needs_send_type() : int where T : Send { return 0 }\npublic func main() : int {\n    return needs_send_type<std::recursive_lock_guard>()\n}\n"
    expect_compile_error_with_mod(env, "recursive_lock_guard_not_send", ch,
                                  "is declared !Send", NEG_MOD_STD_CORE)
}

@test
func neg_rwlock_read_guard_is_not_sync(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<T> {\n    var data : *mut T\n    func check(&self) : int where T: Sync {\n        return 0\n    }\n}\npublic func main() : int {\n    var m = std::new_rwlock(1)\n    var g = m.read()\n    var h = Holder<std::RwLockReadGuard<int>> { data = null }\n    return h.check()\n}\n"
    expect_compile_error_with_mod(env, "rwlock_read_guard_not_sync", ch, "is declared !Sync", NEG_MOD_STD_CORE)
}

@test
func neg_thread_spawn_rwlock_guard_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func worker(g : std::RwLockWriteGuard<int>) : int {\n    return 0\n}\npublic func main() : int {\n    var m = std::new_rwlock(1)\n    var g = m.write()\n    var t = std::thread.spawn<std::RwLockWriteGuard<int>, int>(worker, g)\n    return t.join()\n}\n"
    expect_compile_error_with_mod(env, "thread_spawn_rwlock_guard", ch, "is declared !Send", NEG_MOD_STD_CORE)
}

@test
func neg_slice_view_cannot_return_local_array(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func bad() : &[int] {\n    var a : [3]int = [1, 2, 3]\n    return a\n}\npublic func main() : int {\n    var s = bad()\n    return s[0] - 1\n}\n"
    expect_compile_error_with_mod(env, "slice_view_local_array", ch, "SAFE-LIFE-001", NEG_MOD_STD_CORE)
}

@test
func neg_str_view_cannot_return_local_string(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func bad() : &str {\n    var value = std::string(\"hello\")\n    var view : &str = &value\n    return view\n}\npublic func main() : int {\n    var s = bad()\n    return s.size() as int - 5\n}\n"
    expect_compile_error_with_mod(env, "str_view_local_string", ch, "SAFE-LIFE-001", NEG_MOD_STD_CORE)
}

@test
func neg_shared_slice_cannot_mutate(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var a : [3]int = [1, 2, 3]\n    var s : &[int] = a\n    s[0] = 9\n    return a[0]\n}\n"
    expect_compile_error_with_mod(env, "shared_slice_mutation", ch, "cannot assign through a shared slice view", NEG_MOD_STD_CORE)
}

@test
func neg_mutable_slice_requires_mutable_source(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var a : [3]int = [1, 2, 3]\n    var s : &mut [int] = a\n    s[0] = 9\n    return a[0]\n}\n"
    expect_compile_error_with_mod(env, "mutable_slice_from_array", ch, "does not satisfy type 'mut_span", NEG_MOD_STD_CORE)
}

@test
func neg_mutable_slice_view_cannot_return_local_vector(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func bad() : &mut [int] {\n    var values = std::vector<int>()\n    values.push(1)\n    var view : &mut [int] = &mut values\n    return view\n}\npublic func main() : int {\n    var v = bad()\n    return v.size() as int\n}\n"
    expect_compile_error_with_mod(env, "mutable_slice_view_local_vector", ch, "SAFE-LIFE-001", NEG_MOD_STD_CORE)
}

@test
func neg_mutable_slice_const_array_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    const a : [3]int = [1, 2, 3]\n    var s : &mut [int] = &mut a\n    s[0] = 9\n    return a[0]\n}\n"
    expect_compile_error_with_mod(env, "mutable_slice_const_array", ch, "taking mutable reference of a constant", NEG_MOD_STD_CORE)
}

@test
func neg_mutable_slice_array_view_cannot_escape(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func bad() : &mut [int] {\n    var a : [3]int = [1, 2, 3]\n    var s : &mut [int] = &mut a\n    return s\n}\npublic func main() : int {\n    var v = bad()\n    return v.size() as int\n}\n"
    expect_compile_error_with_mod(env, "mutable_slice_array_escape", ch, "SAFE-LIFE-001", NEG_MOD_STD_CORE)
}

// Async runtime raw state is internal: it must not become transferable just
// because a field representation changes, and raw-state entry points require
// an explicit unsafe boundary.
@test
func neg_async_executor_state_not_send(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func <T> needs_send_type() : int where T : Send { return 0 }\npublic func main() : int {\n    return needs_send_type<async::raw::Executor>()\n}\n"
    expect_compile_error_with_mod(env, "async_executor_not_send", ch,
                                  "is declared !Send", NEG_MOD_ASYNC_STD)
}

@test
func neg_async_executor_enqueue_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var e = async::raw::executor()\n    async::raw::exec_enqueue_task(e, null, null)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "async_executor_enqueue_unsafe", ch,
                                  "SAFE-UNSAFE-002", NEG_MOD_ASYNC_STD)
}

@test
func neg_async_executor_poll_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    async::raw::executor_poll_tasks(async::raw::executor(), 1u)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "async_executor_poll_unsafe", ch,
                                  "SAFE-UNSAFE-002", NEG_MOD_ASYNC_STD)
}

@test
func static_view_send_sync(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // A view whose source lifetime is explicitly `'static` is the only
    // transferable form: it is Send/Sync when its element type permits it.
    var ch = "func <T> need_static(value : T) where T : 'static { }\nfunc <T> need_send(value : T) where T : Send { }\nfunc <T> need_sync(value : T) where T : Sync { }\nfunc accept_text(text : &'static str) {\n    need_static(text)\n    need_send(text)\n    need_sync(text)\n}\nfunc accept_span(view : std::span<'static, int>) {\n    need_static(view)\n    need_send(view)\n    need_sync(view)\n}\nfunc accept_mut_span(view : std::mut_span<'static, int>) {\n    need_static(view)\n    need_send(view)\n    need_sync(view)\n}\nfunc accept_string_view(view : std::string_view<'static>) {\n    need_static(view)\n    need_send(view)\n    need_sync(view)\n}\npublic func main() : int { return 0 }\n"
    expect_compile_success_with_mod(env, "static_view_send_sync", ch, NEG_MOD_STD_CORE)
}

@test
func bare_view_is_not_send(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // Elided views have no lifetime argument. They may be used locally, but
    // must not satisfy Send/Sync or a `'static` slot.
    var ch = "func <T> need_send(value : T) where T : Send { }\nfunc bad_span(view : std::span<int>) {\n    need_send(view)\n}\nfunc bad_str(text : std::str) {\n    need_send(text)\n}\nfunc bad_view(text : std::string_view) {\n    need_send(text)\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "bare_view_not_send", ch,
                                  "does not satisfy where clause constraint 'T : Send'",
                                  NEG_MOD_STD_CORE)
}

@test
func static_span_element_borrow_not_static(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // A static view lifetime does not launder a non-static element type.
    var ch = "struct Borrowed { var value : &int }\nfunc <T> need_static(value : T) where T : 'static { }\nfunc reject(view : std::span<'static, Borrowed>) {\n    need_static(view)\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "static_span_element_borrow", ch,
                                  "does not satisfy where clause constraint 'T : 'static'",
                                  NEG_MOD_STD_CORE)
}
@test
func neg_print_raw_char_has_no_length(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using namespace std;\npublic func main() : int {\n    var v = string_view(\"hello\")\n    var p : *char = v.data()\n    println(`${p}`)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "print_raw_char_no_length", ch, "has no length", NEG_MOD_STD_CORE)
}

@test
func neg_print_unsupported_type(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using namespace std;\npublic func main() : int {\n    var v = vector<int>()\n    println(`${v}`)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "print_unsupported_type", ch, "cannot be formatted", NEG_MOD_STD_CORE)
}

@test
func neg_printf_spec_invalid_type(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using namespace std;\npublic func main() : int {\n    var n = 42\n    println(`${n:q}`)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "printf_spec_invalid_type", ch, "is not valid for an integer", NEG_MOD_STD_CORE)
}

@test
func neg_printf_spec_on_hook_without_spec_param(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using namespace std;\npublic struct P {\n    var x : int\n    func stream(&self, s : &mut StringStream) {\n        s.writeSigned(self.x as bigint, 0u64)\n    }\n}\npublic func main() : int {\n    var p = P { x : 1 }\n    println(`${p:>8}`)\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "printf_spec_hook_no_spec", ch, "does not accept a format spec", NEG_MOD_STD_CORE)
}
// A library `::raw` entry point takes a caller-owned pointer and a length it
// cannot validate, so calling one is an `unsafe` operation. This pins the rule
// for the whole raw surface: if a raw API is ever declared without `unsafe`,
// the property silently regresses and safe code can write out of bounds again.
@test
func neg_raw_api_requires_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var buf : [4]u8 = zeroed<[4]u8>()\n    var p = &raw mut buf[0]\n    var r = encoding::raw::hex_decode(\"41424344\", p, 64)\n    return 0\n}\n"
    var mod = "module neg_test\nsource \".\"\nimport std\nimport encoding\n"
    expect_compile_error_with_mod(env, "raw_api_requires_unsafe", ch, "SAFE-UNSAFE-002", mod)
}

@test
func neg_raw_api_allowed_inside_unsafe(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var buf : [4]u8 = zeroed<[4]u8>()\n    var p = &raw mut buf[0]\n    var r = unsafe(encoding::raw::hex_decode(\"41424344\", p, 64))\n    return 0\n}\n"
    var mod = "module neg_test\nsource \".\"\nimport std\nimport encoding\n"
    expect_compile_success_with_mod(env, "raw_api_allowed_inside_unsafe", ch, mod)
}
// P0.1a: a named function with the wrong signature must be rejected by the
// normal type check when assigned to std::function, not crash in lowering.
@test
func neg_named_function_signature_mismatch(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "func add(a : int, b : int) : int {\n    return a + b\n}\npublic func main() : int {\n    var f : std::function<(a : int) => int> = add\n    return f(1)\n}\n"
    expect_compile_error_with_mod(env, "named_fn_signature_mismatch", ch,
                                  "does not satisfy type", NEG_MOD_STD_CORE)
}
