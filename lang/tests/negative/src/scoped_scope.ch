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

@test
func neg_scoped_join_ordering_and_control_flow_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }

    // A join in one branch is not definitely executed, so it does not release
    // the task before the later body mutation.
    var cond_join = "func read_flag() : bool { return false }\npublic func main() : int {\n    var x = 0\n    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {\n        var t = s.spawn(|&mut x|() => { *x = *x + 1 })\n        if(read_flag()) { t.join() } else { }\n        *x = *x + 1\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_cond_join_not_release", cond_join, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)

    // A join inside a loop is not a single unconditional release point.
    var loop_join = "public func main() : int {\n    var x = 0\n    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {\n        var t = s.spawn(|&mut x|() => { *x = *x + 1 })\n        var i = 0\n        while(i < 1) {\n            t.join()\n            i = i + 1\n        }\n        *x = *x + 1\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_loop_join_not_release", loop_join, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)

    // The conflicting body access is evaluated before the join in the same
    // statement, so the task is still live at that access.
    var order = "public func main() : int {\n    var x = 0\n    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {\n        var t = std::concurrency.scoped_spawn_closure_value_in(s, |&mut x|() => {\n            *x = *x + 1\n            return 5\n        })\n        *x = t.join()\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_join_after_access", order, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)
}

@test
func neg_scoped_live_worker_and_control_spawns_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }

    // Joining the first task does not release a second overlapping worker.
    var second_live = "public func main() : int {\n    var x = 0\n    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {\n        var t1 = s.spawn(|&mut x|() => { *x = *x + 1 })\n        var t2 = s.spawn(|&mut x|() => { *x = *x + 2 })\n        t1.join()\n        *x = *x + 3\n        t2.join()\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_second_live_worker", second_live, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)

    // A worker spawned in a loop may have multiple live instances on the same
    // mutable root.
    var loop_spawn = "public func main() : int {\n    var x = 0\n    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {\n        var i = 0\n        while(i < 2) {\n            s.spawn(|&mut x|() => { *x = *x + 1 })\n            i = i + 1\n        }\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_loop_spawn_unjoined", loop_spawn, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)

    // A worker spawned in a branch is conservatively live until scope exit.
    var if_spawn = "func read_flag() : bool { return false }\npublic func main() : int {\n    var x = 0\n    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {\n        if(read_flag()) {\n            s.spawn(|&mut x|() => { *x = *x + 1 })\n        } else { }\n        *x = *x + 1\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_if_spawn_unjoined", if_spawn, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)
}

@test
func neg_scoped_escaped_handles_and_body_local_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }

    // Moving/dropping the handle into another local leaves the worker live to
    // scope exit.
    var dropped = "public func main() : int {\n    var x = 0\n    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {\n        var t = s.spawn(|&mut x|() => { *x = *x + 1 })\n        var dropped_task = t\n        *x = *x + 1\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_dropped_handle", dropped, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)

    // Address-taking/aliasing the handle prevents direct join modeling.
    var aliased = "public func main() : int {\n    var x = 0\n    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {\n        var t = s.spawn(|&mut x|() => { *x = *x + 1 })\n        var u = &mut t\n        u.join()\n        *x = *x + 1\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_aliased_handle", aliased, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)

    // Storing the handle in another local aggregate keeps the task live.
    var stored = "public func main() : int {\n    var x = 0\n    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {\n        var t = s.spawn(|&mut x|() => { *x = *x + 1 })\n        var saved = std::Option.None<std::concurrency.ScopedTask<std::Unit>>()\n        saved = std::Option.Some<std::concurrency.ScopedTask<std::Unit>>(t)\n        *x = *x + 1\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_stored_handle", stored, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)

    // Joins inside helper functions are not modeled.
    var helper_join = "func join_it(t : &mut std::concurrency.ScopedTask<std::Unit>) {\n    t.join()\n}\npublic func main() : int {\n    var x = 0\n    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {\n        var t = s.spawn(|&mut x|() => { *x = *x + 1 })\n        join_it(&mut t)\n        *x = *x + 1\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_helper_join_not_modeled", helper_join, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)

    // Escaping a handle whose worker borrows a body local does not count as a
    // join before the local's lifetime ends.
    var local_escaped = "func join_it(t : &mut std::concurrency.ScopedTask<std::Unit>) {\n    t.join()\n}\npublic func main() : int {\n    var result = 0\n    std::concurrency.scope(|&mut result|(s : &mut std::concurrency.Scope) => {\n        var local = 0\n        var t = s.spawn(|&mut local|() => { *local = *local + 1 })\n        join_it(&mut t)\n        local = local + 1\n        *result = local\n    })\n    return result\n}\n"
    expect_compile_error_with_mod(env, "scoped_body_local_escaped", local_escaped, "SAFE-SCOPED-003", NEG_MOD_STD_CORE)

    // An unjoined worker borrowing a body local outlives that local.
    var local_unjoined = "public func main() : int {\n    var result = 0\n    std::concurrency.scope(|&mut result|(s : &mut std::concurrency.Scope) => {\n        var local = 0\n        var t = s.spawn(|&mut local|() => { *local = *local + 1 })\n        local = local + 1\n        *result = local\n    })\n    return result\n}\n"
    expect_compile_error_with_mod(env, "scoped_body_local_unjoined_handle", local_unjoined, "SAFE-SCOPED-003", NEG_MOD_STD_CORE)
}

@test
func neg_scoped_field_aliasing_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }

    // Whole &mut struct capture conflicts with a field access by the body.
    var whole_root = "struct Pair { var a : int; var b : int }\npublic func main() : int {\n    var st = Pair { a : 0, b : 0 }\n    std::concurrency.scope(|&mut st|(s : &mut std::concurrency.Scope) => {\n        s.spawn(|&mut st|() => { st.a = st.a + 1 })\n        st.a = st.a + 2\n    })\n    return st.a\n}\n"
    expect_compile_error_with_mod(env, "scoped_whole_vs_field", whole_root, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)

    // Parent field access conflicts with a nested child field access.
    var prefix_field = "struct Inner { var x : int }\nstruct Outer { var inner : Inner }\npublic func main() : int {\n    var st = Outer { inner : Inner { x : 0 } }\n    std::concurrency.scope(|&mut st|(s : &mut std::concurrency.Scope) => {\n        std::concurrency.scoped_spawn_closure_mut(s, ||(v : &mut int) => { *v = *v + 1 }, &mut st.inner.x)\n        st.inner = Inner { x : 3 }\n    })\n    return st.inner.x\n}\n"
    expect_compile_error_with_mod(env, "scoped_field_prefix_conflict", prefix_field, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)

    // Unknown array indices both wildcard the whole array root.
    var unknown_index = "public func main() : int {\n    var arr : [4]int = [0, 0, 0, 0]\n    std::concurrency.scope(|&mut arr|(s : &mut std::concurrency.Scope) => {\n        var i = 0\n        var j = 1\n        std::concurrency.scoped_spawn_closure_mut(s, ||(v : &mut int) => { *v = *v + 1 }, &mut arr[i])\n        arr[j] = arr[j] + 1\n    })\n    return arr[0]\n}\n"
    expect_compile_error_with_mod(env, "scoped_unknown_index_conflict", unknown_index, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)

    // Mutable field capture conflicts with a body read of that same field.
    var mut_vs_read = "struct Pair { var a : int; var b : int }\npublic func main() : int {\n    var st = Pair { a : 0, b : 0 }\n    std::concurrency.scope(|&mut st|(s : &mut std::concurrency.Scope) => {\n        std::concurrency.scoped_spawn_closure_mut(s, ||(v : &mut int) => { *v = *v + 1 }, &mut st.a)\n        var z = st.a\n        if(z < 0) { st.b = 1 }\n    })\n    return st.a\n}\n"
    expect_compile_error_with_mod(env, "scoped_mut_vs_read_field", mut_vs_read, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)

    // A method call on the receiver is an unknown side effect on its whole subtree.
    var method_call = "struct Pair {\n    var a : int\n    var b : int\n    func touch(&mut self) { self.a = self.a + 1 }\n}\npublic func main() : int {\n    var st = Pair { a : 0, b : 0 }\n    std::concurrency.scope(|&mut st|(s : &mut std::concurrency.Scope) => {\n        std::concurrency.scoped_spawn_closure_mut(s, ||(v : &mut int) => { *v = *v + 1 }, &mut st.a)\n        st.touch()\n    })\n    return st.a\n}\n"
    expect_compile_error_with_mod(env, "scoped_method_call_whole_receiver", method_call, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)
}

@test
func neg_scoped_handle_moves_keep_join_ordering(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }

    // A join on the stale moved-from source must not release the moved handle.
    var stale_join = "public func main() : int {\n    var x = 0\n    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {\n        var t = s.spawn(|&mut x|() => { *x = *x + 1 })\n        var u = t\n        t.join()\n        *x = *x + 1\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_stale_source_join", stale_join, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)

    // Copying a handle from a moved-from source must not permit a double join release.
    var double_copy = "public func main() : int {\n    var x = 0\n    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {\n        var t = s.spawn(|&mut x|() => { *x = *x + 1 })\n        var u = t\n        var v = t\n        u.join()\n        v.join()\n        *x = *x + 1\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_double_move_copy", double_copy, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)

    // Overwriting a live handle detaches the old task, which stays live.
    var overwrite_live = "public func main() : int {\n    var x = 0\n    var y = 0\n    std::concurrency.scope(|&mut x, &mut y|(s : &mut std::concurrency.Scope) => {\n        var t1 = s.spawn(|&mut x|() => { *x = *x + 1 })\n        var t2 = s.spawn(|&mut y|() => { *y = *y + 1 })\n        var u = t1\n        u = t2\n        u.join()\n        *x = *x + 1\n    })\n    return x + y\n}\n"
    expect_compile_error_with_mod(env, "scoped_overwrite_old_task_live", overwrite_live, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)

    // A join in the short-circuit part of an if condition is not definitely executed.
    var short_circuit = "func flag() : bool { return false }\npublic func main() : int {\n    var x = 0\n    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {\n        var t = std::concurrency.scoped_spawn_closure_value_in(s, |&mut x|() => { *x = *x + 1; return 3 })\n        if(t.join() == 3 && flag()) { } else { }\n        *x = *x + 1\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_short_circuit_join", short_circuit, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)
}

@test
func neg_scoped_path_sensitive_branch_flow_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }

    var arm_conflict = "func flag() : bool { return false }\npublic func main() : int {\n    var x = 0\n    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {\n        if(flag()) {\n            s.spawn(|&mut x|() => { *x = *x + 1 })\n        } else {\n            s.spawn(|&mut x|() => { *x = *x + 2 })\n        }\n        *x = *x + 1\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_arm_exclusive_post_conflict", arm_conflict, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)

    var reassign_live = "func flag() : bool { return false }\npublic func main() : int {\n    var x = 0\n    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {\n        var t = s.spawn(|&mut x|() => { *x = *x + 1 })\n        t = s.spawn(|&mut x|() => { *x = *x + 2 })\n        t.join()\n        *x = *x + 1\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_reassign_live_handle", reassign_live, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)
}

@test
func neg_scoped_path_sensitive_loop_and_exit_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }

    var loop_body_join = "public func main() : int {\n    var x = 0\n    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {\n        var t = s.spawn(|&mut x|() => { *x = *x + 1 })\n        var i = 0\n        while(i < 1) {\n            t.join()\n            *x = *x + 1\n            i = i + 1\n        }\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_loop_join_inside_never_releases", loop_body_join, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)

    var early_return = "func flag() : bool { return false }\npublic func main() : int {\n    std::concurrency.scope(||(s : &mut std::concurrency.Scope) => {\n        var local = 0\n        var t = s.spawn(|&mut local|() => { *local = *local + 1 })\n        if(flag()) {\n            return\n        }\n        t.join()\n        local = local + 1\n    })\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "scoped_early_return_skips_join", early_return, "SAFE-SCOPED-003", NEG_MOD_STD_CORE)

    var cont_bypass = "func flag() : bool { return false }\npublic func main() : int {\n    var x = 0\n    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {\n        var i = 0\n        while(i < 2) {\n            var t = s.spawn(|&mut x|() => { *x = *x + 1 })\n            if(flag()) { continue }\n            t.join()\n            i = i + 1\n        }\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_loop_continue_bypass_join", cont_bypass, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)

    var break_bypass = "func flag() : bool { return false }\npublic func main() : int {\n    var x = 0\n    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {\n        var i = 0\n        while(i < 2) {\n            var t = s.spawn(|&mut x|() => { *x = *x + 1 })\n            if(flag()) { break }\n            t.join()\n            i = i + 1\n        }\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_loop_break_bypass_join", break_bypass, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)

    var loop_carried = "public func main() : int {\n    var x = 0\n    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {\n        var t : std::concurrency.ScopedTask<std::Unit>\n        var i = 0\n        while(i < 2) {\n            t = s.spawn(|&mut x|() => { *x = *x + 1 })\n            t.join()\n            i = i + 1\n        }\n        *x = *x + 1\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_loop_carried_handle", loop_carried, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)
}

@test
func neg_scoped_variant_cap_fails_closed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // Many distinct arm-local spawns overflow the flow-variant cap; the
    // collapsed state keeps all possibly-spawned tasks live/unjoinable.
    var body = "func flag() : bool { return false }\npublic func main() : int {\n    var x = 0\n    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {\n        if(flag()) { s.spawn(|&x|() => { var z = *x }) } else { s.spawn(|&x|() => { var z = *x }) }\n        if(flag()) { s.spawn(|&x|() => { var z = *x }) } else { s.spawn(|&x|() => { var z = *x }) }\n        if(flag()) { s.spawn(|&x|() => { var z = *x }) } else { s.spawn(|&x|() => { var z = *x }) }\n        if(flag()) { s.spawn(|&x|() => { var z = *x }) } else { s.spawn(|&x|() => { var z = *x }) }\n        if(flag()) { s.spawn(|&x|() => { var z = *x }) } else { s.spawn(|&x|() => { var z = *x }) }\n        if(flag()) { s.spawn(|&x|() => { var z = *x }) } else { s.spawn(|&x|() => { var z = *x }) }\n        if(flag()) { s.spawn(|&x|() => { var z = *x }) } else { s.spawn(|&x|() => { var z = *x }) }\n        *x = *x + 1\n    })\n    return x\n}\n"
    expect_compile_error_with_mod(env, "scoped_variant_cap_fail_closed", body, "SAFE-SCOPED-002", NEG_MOD_STD_CORE)
}
