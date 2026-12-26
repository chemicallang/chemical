// A1.14 scoped structured concurrency negative rules.
//
// Compile-fail checks for forged handles, non-Send captures, unscoped-thread
// escapes, and uses of a scope handle that would let it outlive the scope call.

@test
func neg_scoped_handles_cannot_be_forged(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var scope_ch = "public func main() : int {\n    var s = std::concurrency.Scope { state : null, _marker : std::concurrency.ScopedLifetime { _token : 0 } }\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "scoped_scope_forge", scope_ch, "SAFE-VIS-001", NEG_MOD_STD_CORE)

    var task_ch = "public func main() : int {\n    var t = std::concurrency.ScopedTask<int> { state : null, _scope : null }\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "scoped_task_forge", task_ch, "SAFE-VIS-001", NEG_MOD_STD_CORE)
}

@test
func neg_scoped_non_send_captures_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // Method spawn marker rejects an Rc capture.
    var method_ch = "public func main() : int {\n    std::concurrency.scope(||(s : &mut std::concurrency.Scope) => {\n        var r = std::rc(5)\n        s.spawn(|r|() => { var x = *r.get() })\n    })\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "scoped_method_rc_capture", method_ch, "the values it captures are not Send", NEG_MOD_STD_CORE)

    // Generic capture-witness void spawn rejects Rc capture via C : Send.
    var generic_ch = "public func main() : int {\n    std::concurrency.scope(||(s : &mut std::concurrency.Scope) => {\n        var r = std::rc(5)\n        std::concurrency.scoped_spawn_closure_in(s, |r|() => { var x = *r.get() })\n    })\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "scoped_generic_rc_capture", generic_ch, "C : Send", NEG_MOD_STD_CORE)

    // Scope body capture is also Send-checked (body executes in-call).
    var body_ch = "public func main() : int {\n    var r = std::rc(5)\n    std::concurrency.scope(|r|(s : &mut std::concurrency.Scope) => { })\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "scoped_body_rc_capture", body_ch, "values it captures are not Send", NEG_MOD_STD_CORE)

    // Shared helper requires T : Sync; Cell<int> is !Sync.
    var shared_ch = "public func main() : int {\n    std::concurrency.scope(||(s : &mut std::concurrency.Scope) => {\n        var c = std::cell(5)\n        std::concurrency.scoped_spawn_closure_value(s, ||(v : &std::Cell<int>) => { var x = v.get() }, &c)\n    })\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "scoped_shared_not_sync", shared_ch, "is declared !Sync", NEG_MOD_STD_CORE)

    // Exclusive helper requires T : Send; Rc<int> is !Send.
    var mut_ch = "func run(scope : &mut std::concurrency.Scope, value : &mut std::Rc<int>) {\n    std::concurrency.scoped_spawn_closure_mut(scope, ||(v : &mut std::Rc<int>) => { }, value)\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error_with_mod(env, "scoped_mut_not_send", mut_ch, "is declared !Send", NEG_MOD_STD_CORE)
}

@test
func neg_scoped_borrowed_captures_cannot_escape_to_unscoped_threads(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // A borrowed capture passed to the unscoped thread API keeps needing
    // 'static (SAFE-LIFE-004) rather than the scoped join contract.
    var ch = "public func main() : int {\n    var x = 5\n    unsafe {\n        var h = std::thread.spawn_closure(|&x|() => { return *x })\n        return h.join()\n    }\n}\n"
    expect_compile_error_with_mod(env, "scoped_borrowed_unscoped_thread", ch, "SAFE-LIFE-004", NEG_MOD_STD_CORE)

    // A ScopedTask handle is !Send and non-'static, so it cannot be moved into
    // an unscoped thread that could outlive the scope.
    var task_ch = "func consume(t : std::concurrency.ScopedTask<int>) : int { return 0 }\npublic func main() : int {\n    std::concurrency.scope(||(s : &mut std::concurrency.Scope) => {\n        var t = std::concurrency.scoped_spawn_closure_value_in(s, ||() => { return 1 })\n        unsafe {\n            var h = std::thread.spawn<std::concurrency.ScopedTask<int>, int>(consume, t)\n            h.join()\n        }\n    })\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "scoped_task_unscoped_thread", task_ch, "is declared !Send", NEG_MOD_STD_CORE)
}

@test
func neg_scoped_handles_cannot_escape(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // Moving the owned Scope guard out of its body is rejected because the
    // guard is destructible and is passed by reference.
    var scope_escape = "public func main() : int {\n    var stolen : std::concurrency.Scope\n    std::concurrency.scope(|&mut stolen|(s : &mut std::concurrency.Scope) => {\n        *stolen = *s\n    })\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "scoped_scope_escape", scope_escape, "de-referencing a reference/pointer to destructible struct is not allowed", NEG_MOD_STD_CORE)

    // Storing a task handle into an outer local requires the scope body to
    // capture &mut Option<ScopedTask<T>>, which is !Send; rejected.
    var task_store = "public func main() : int {\n    var saved = std::Option.None<std::concurrency.ScopedTask<int>>()\n    std::concurrency.scope(|&mut saved|(s : &mut std::concurrency.Scope) => {\n        var t = std::concurrency.scoped_spawn_closure_value_in(s, ||() => { return 1 })\n        *saved = std::Option.Some<std::concurrency.ScopedTask<int>>(t)\n    })\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "scoped_task_store_escape", task_store, "values it captures are not Send", NEG_MOD_STD_CORE)

    // The generic free scope entry also requires a Send body capture, so the
    // same outer task store is rejected there too.
    var task_store_generic = "public func main() : int {\n    var saved : std::concurrency.ScopedTask<int>\n    std::concurrency.scoped_run_closure(|&mut saved|(s : &mut std::concurrency.Scope) => {\n        *saved = std::concurrency.scoped_spawn_closure_value_in(s, ||() => { return 1 })\n    })\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "scoped_task_store_escape_generic", task_store_generic, "B : Send", NEG_MOD_STD_CORE)
}
