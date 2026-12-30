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

@test
func neg_scoped_capture_aliasing_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // A: duplicate mutable capture through two scoped workers.
    var dup_method = "public func main() : int {\n    var x = 0\n    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {\n        s.spawn(|&mut x|() => { *x = *x + 1 })\n        s.spawn(|&mut x|() => { *x = *x + 1 })\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_dup_mut_capture", dup_method, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)

    // B: worker mutable capture while the body mutates the same place.
    var body_mut = "public func main() : int {\n    var x = 0\n    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {\n        s.spawn(|&mut x|() => { *x = *x + 1 })\n        *x = *x + 1\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_body_mut_alias", body_mut, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)

    // Generic free capture-witness helper duplicate mutable capture.
    var generic_dup = "public func main() : int {\n    var x = 0\n    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {\n        std::concurrency.scoped_spawn_closure_in(s, |&mut x|() => { *x = *x + 1 })\n        std::concurrency.scoped_spawn_closure_in(s, |&mut x|() => { *x = *x + 1 })\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_generic_dup_mut", generic_dup, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)

    // Typed mutable helper worker aliases body mutation of the same value.
    var typed_mut_body = "public func main() : int {\n    var x = 0\n    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {\n        std::concurrency.scoped_spawn_closure_mut(s, ||(v : &mut int) => { *v = *v + 1 }, x)\n        *x = *x + 1\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_typed_mut_body_alias", typed_mut_body, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)

    // Typed mutable helper invoked twice on the same place by two workers.
    var typed_mut_dup = "public func main() : int {\n    var x = 0\n    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {\n        std::concurrency.scoped_spawn_closure_mut(s, ||(v : &mut int) => { *v = *v + 1 }, x)\n        std::concurrency.scoped_spawn_closure_mut(s, ||(v : &mut int) => { *v = *v + 1 }, x)\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_typed_mut_dup", typed_mut_dup, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)

    // Generic scoped_run_closure body aliases the old mixed shared/mutable shape.
    var generic_body = "public func main() : int {\n    var a = 0\n    var b = 0\n    std::concurrency.scoped_run_closure(|&mut a, &mut b|(s : &mut std::concurrency.Scope) => {\n        std::concurrency.scoped_spawn_closure_in(s, |&mut a|() => { *a = *a + 1 })\n        std::concurrency.scoped_spawn_closure_value(s, |&a, &mut b|(v : &int) => { *b = *v + *a }, a)\n        *a = *a + 100\n    })\n    return a + b\n}\n"
    expect_compile_error_with_mod(env, "scoped_generic_body_alias", generic_body, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)

    // Existing std::thread scoped-run form uses the same worker/body model.
    var thread_dup = "public func main() : int {\n    var x = 0\n    std::thread.scoped_run_closure(|&mut x|(s : &mut std::thread.ScopedClosureScope) => {\n        std::thread.scoped_spawn_closure_in(s, |&mut x|() => { *x = *x + 1 })\n        std::thread.scoped_spawn_closure_in(s, |&mut x|() => { *x = *x + 1 })\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_thread_dup_mut", thread_dup, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)

    var thread_body = "public func main() : int {\n    var x = 0\n    std::thread.scoped_run_closure(|&mut x|(s : &mut std::thread.ScopedClosureScope) => {\n        std::thread.scoped_spawn_closure_in_erased(s, |&mut x|() => { *x = *x + 1 })\n        *x = *x + 1\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_thread_body_alias", thread_body, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)
}

@test
func neg_scoped_worker_cannot_borrow_body_local(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var local_scope = "public func main() : int {\n    std::concurrency.scope(||(s : &mut std::concurrency.Scope) => {\n        var local = 0\n        s.spawn(|&mut local|() => { *local = *local + 1 })\n    })\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "scoped_borrow_body_local", local_scope, "SAFE-SCOPED-003", NEG_MOD_STD_CORE)

    var local_thread = "public func main() : int {\n    std::thread.scoped_run_closure(||(s : &mut std::thread.ScopedClosureScope) => {\n        var local = 0\n        std::thread.scoped_spawn_closure_in(s, |&mut local|() => { *local = *local + 1 })\n    })\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "scoped_borrow_body_local_thread", local_thread, "SAFE-SCOPED-003", NEG_MOD_STD_CORE)
}

@test
func neg_scoped_unknown_capture_provenance_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // An indirect callback variable is rejected instead of assuming its
    // capture list is harmless.
    var indirect = "public func main() : int {\n    var x = 0\n    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {\n        var f = |&mut x|() => { *x = *x + 1 }\n        s.spawn(f)\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_indirect_callback", indirect, "SAFE-SCOPED-004", NEG_MOD_STD_CORE)

    // Erased callback parameter forwarded into a single-call scoped spawn has
    // unknown capture provenance unless it is an audited @scoped_callback sink.
    var erased = "func spawn_it(f : std::send_function<() => void>) {\n    std::thread.scoped_spawn_closure(f)\n}\npublic func main() : int {\n    var n = 1\n    spawn_it(|n|() => { var v = n })\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "scoped_erased_callback_param", erased, "SAFE-SCOPED-004", NEG_MOD_STD_CORE)
}
