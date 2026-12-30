using namespace std;

// A1.14 structured concurrency: scoped threads/structured concurrency API.
// All borrowed stack values below are declared in the caller frame (outside
// the scope body), matching the join-before-scope-return contract.

@test
func scope_borrowed_locals_and_multiple_workers(env : &mut TestEnv) {
    var a = 1
    var b = 10
    var c = 0
    std::concurrency.scope(|&mut a, &mut b, &mut c|(s : &mut std::concurrency.Scope) => {
        s.spawn(|&mut a|() => { *a = *a + 1 })
        s.spawn(|&mut b|() => { *b = *b + 10 })
        std::concurrency.scoped_spawn_closure_mut(s, ||(v : &mut int) => {
            *v = *v + 7
        }, c)
    })
    if(a != 2 || b != 20 || c != 7) {
        env.error("scoped workers did not borrow/update caller stack locals")
    }
}

@test
func scope_zero_worker_and_nested_scopes(env : &mut TestEnv) {
    var ran = 0
    std::concurrency.scope(|&mut ran|(s : &mut std::concurrency.Scope) => {
        *ran = *ran + 1
    })
    if(ran != 1) {
        env.error("zero-worker scope body must still run exactly once")
    }
    var inner_value = 0
    var outer_value = 0
    std::concurrency.scope(|&mut inner_value, &mut outer_value|(outer : &mut std::concurrency.Scope) => {
        var outer_task = std::concurrency.scoped_spawn_closure_value_in(outer, ||() => {
            return 22
        })
        std::concurrency.scope(|&mut inner_value|(inner : &mut std::concurrency.Scope) => {
            var inner_task = std::concurrency.scoped_spawn_closure_value_in(inner, ||() => {
                return 20
            })
            *inner_value = inner_task.join()
        })
        *outer_value = outer_task.join() + *inner_value
    })
    if(outer_value != 42) {
        env.error("nested scopes did not join values before returning")
    }
}

@test
func scope_value_tasks_join_and_typed_helpers(env : &mut TestEnv) {
    var base = 41
    var seen = 0
    var total = 0
    std::concurrency.scope(|&base, &mut seen, &mut total|(s : &mut std::concurrency.Scope) => {
        // Shared typed helper: T: Sync; closure updates a separately captured
        // output slot while receiving the shared &T value.
        std::concurrency.scoped_spawn_closure_value(s, |&mut seen|(v : &int) => {
            *seen = *v + 1
        }, base)
        // Value-returning worker with borrowed capture; join yields T.
        var t = std::concurrency.scoped_spawn_closure_value_in(s, |&base|() => {
            return *base + 100
        })
        *total = t.join()
    })
    if(seen != 42 || total != 141) {
        env.error("scoped value/shared helpers did not join or update correctly")
    }
}

@test
func scope_method_spawn_and_owned_captures(env : &mut TestEnv) {
    var counter = 0
    std::concurrency.scope(|&mut counter|(s : &mut std::concurrency.Scope) => {
        var text = std::string("scoped")
        s.spawn(|text, &mut counter|() => {
            *counter = text.size() as int
        })
    })
    if(counter != 6) {
        env.error("method spawn did not join owned/borrowed captures")
    }
}

@test
func scope_multiple_workers_concurrent_shared_state(env : &mut TestEnv) {
    var shared = std::arc(std::new_mutex(0))
    var shared_for_scope = shared.clone()
    std::concurrency.scope(|shared_for_scope|(s : &mut std::concurrency.Scope) => {
        var i = 0
        while(i < 4) {
            var clone = shared_for_scope.clone()
            s.spawn(|clone|() => {
                var guard = clone.get().lock()
                var value = guard.get()
                *value = *value + 1
            })
            i = i + 1
        }
    })
    var guard = shared.get().lock()
    if(*guard.get() != 4) {
        env.error("multiple scoped workers did not all run before scope return")
    }
}

@test
func scope_generic_free_capture_forms(env : &mut TestEnv) {
    // Disjoint mutable captures across the two generic free helpers plus a
    // body-only result slot. (The old version aliased `a` between the two
    // workers and the body; that unsound shape is now a compile error covered
    // in lang/tests/negative/src/scoped_scope.ch.)
    var a = 0
    var b = 0
    var base = 10
    var result = 0
    std::concurrency.scoped_run_closure(|&mut a, &mut b, &base, &mut result|(s : &mut std::concurrency.Scope) => {
        std::concurrency.scoped_spawn_closure_in(s, |&mut a|() => {
            *a = *a + 1
        })
        std::concurrency.scoped_spawn_closure_value(s, |&mut b|(v : &int) => {
            *b = *v + 1
        }, base)
        var v = std::concurrency.scoped_spawn_closure_value_in(s, ||() => {
            return 9
        })
        *result = v.join()
    })
    if(a != 1 || b != 11 || result != 9) {
        env.error("generic capture-witness scope forms did not join disjoint updates")
    }
}

@test
func scope_shared_sync_reads_and_disjoint_mutable_workers(env : &mut TestEnv) {
    var base = 41
    var out1 = 0
    var out2 = 0
    var body_only = 0
    std::concurrency.scope(|&base, &mut out1, &mut out2, &mut body_only|(s : &mut std::concurrency.Scope) => {
        // Multiple shared `&T` captures are allowed when T: Sync.
        s.spawn(|&base, &mut out1|() => { *out1 = *base + 1 })
        s.spawn(|&base, &mut out2|() => { *out2 = *base + 2 })
        // Body mutation of a disjoint local that no worker touches is allowed.
        *body_only = 5
    })
    if(out1 != 42 || out2 != 43 || body_only != 5) {
        env.error("shared Sync reads or disjoint mutable body local regressed")
    }
}

var scope_drop_count : int = 0;
var scope_drop_sum : int = 0;

struct ScopeFieldPair {
    var a : int
    var b : int
}

struct ScopeNestedInner {
    var x : int
}

struct ScopeNestedOuter {
    var inner : ScopeNestedInner
    var other : int
}

struct ScopeMethodPair {
    var a : int
    var b : int
    func touch(&mut self) {
        self.a = self.a + 1
    }
}

struct ScopeDropTracked {
    var id : int
    @delete func delete(&mut self) {
        unsafe {
            scope_drop_count = scope_drop_count + 1
            scope_drop_sum = scope_drop_sum + self.id
        }
    }
}

@test
func scope_task_result_drop_semantics(env : &mut TestEnv) {
    unsafe {
        scope_drop_count = 0
        scope_drop_sum = 0
    }
    // A value task whose handle is never joined: the scope joins the worker
    // and drops the unconsumed result exactly once.
    std::concurrency.scope(||(s : &mut std::concurrency.Scope) => {
        std::concurrency.scoped_spawn_closure_value_in(s, ||() => {
            return ScopeDropTracked { id : 7 }
        })
    })
    if(unsafe(scope_drop_count) != 1 || unsafe(scope_drop_sum) != 7) {
        env.error("unconsumed scoped result must be joined/dropped exactly once")
    }

    // Bound handle dropped early: the scope still retains and joins the
    // worker and drops its unconsumed result exactly once.
    unsafe {
        scope_drop_count = 0
        scope_drop_sum = 0
    }
    std::concurrency.scope(||(s : &mut std::concurrency.Scope) => {
        var t = std::concurrency.scoped_spawn_closure_value_in(s, ||() => {
            return ScopeDropTracked { id : 11 }
        })
        var ignored = t
    })
    if(unsafe(scope_drop_count) != 1 || unsafe(scope_drop_sum) != 11) {
        env.error("dropped scoped task handle must leave scope owner join/drop intact")
    }

    // Joined result moves to the caller and is dropped once by the caller.
    unsafe {
        scope_drop_count = 0
        scope_drop_sum = 0
    }
    var got = std::Option.None<ScopeDropTracked>()
    std::concurrency.scope(|&mut got|(s : &mut std::concurrency.Scope) => {
        var t = std::concurrency.scoped_spawn_closure_value_in(s, ||() => {
            return ScopeDropTracked { id : 13 }
        })
        *got = std::Option.Some<ScopeDropTracked>(t.join())
    })
    if(unsafe(scope_drop_count) != 0) {
        env.error("joined result must not be dropped by scope cleanup")
    }
    if(got is std::Option.None) {
        env.error("joined result missing")
        return
    }
    var Some(result_value) = got else unsafe { unreachable }
    if(result_value.id != 13) {
        env.error("joined result value mismatch")
    }
}

@test
func scope_joins_before_return_even_when_handle_dropped(env : &mut TestEnv) {
    var done = 0
    std::concurrency.scope(|&mut done|(s : &mut std::concurrency.Scope) => {
        // Temporary handle dropped at end of statement; drop detaches the
        // handle only, so the scope must still join the worker before return.
        std::concurrency.scoped_spawn_closure_in(s, |&mut done|() => {
            std::concurrent.sleep_ms(10u)
            *done = 7
        })
    })
    if(done != 7) {
        env.error("scope returned before a detached task handle's worker was joined")
    }
}

@test
func scope_body_return_after_explicit_join(env : &mut TestEnv) {
    var value = 0
    std::concurrency.scope(|&mut value|(s : &mut std::concurrency.Scope) => {
        var t = std::concurrency.scoped_spawn_closure_value_in(s, ||() => {
            return 123
        })
        *value = t.join()
    })
    if(value != 123) {
        env.error("explicit join inside scope body did not return value")
    }
}

@test
func scope_spawn_mut_helper_updates_borrowed_value(env : &mut TestEnv) {
    var value = 5
    std::concurrency.scope(|&mut value|(s : &mut std::concurrency.Scope) => {
        std::concurrency.scoped_spawn_closure_mut(s, ||(v : &mut int) => {
            *v = *v * 2
        }, value)
    })
    if(value != 10) {
        env.error("spawn_mut typed helper did not update borrowed value before return")
    }
}

@test
func scope_method_spawn_join_releases_capture(env : &mut TestEnv) {
    var x = 0
    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {
        var t = s.spawn(|&mut x|() => { *x = *x + 1 })
        t.join()
        *x = *x + 10
    })
    if(x != 11) {
        env.error("method spawn/join did not release the worker capture before body mutation")
    }
    var y = 0
    std::concurrency.scope(|&mut y|(s : &mut std::concurrency.Scope) => {
        s.spawn(|&mut y|() => { *y = *y + 1 }).join()
        *y = *y + 10
    })
    if(y != 11) {
        env.error("temporary spawn/join chain did not release the worker capture")
    }
}

@test
func scope_typed_and_generic_join_releases_captures(env : &mut TestEnv) {
    var b = 0
    var result = 0
    std::concurrency.scope(|&mut b, &mut result|(s : &mut std::concurrency.Scope) => {
        var t = std::concurrency.scoped_spawn_closure_mut(s, ||(v : &mut int) => {
            *v = *v + 2
        }, b)
        t.join()
        *b = *b + 3
        *result = std::concurrency.scoped_spawn_closure_value_in(s, ||() => {
            return 9
        }).join()
        *result = *result + 1
    })
    if(b != 5 || result != 10) {
        env.error("typed/generic scoped helper join did not release captured values")
    }
}

@test
func scope_sequential_joined_tasks_reuse_mutable_root(env : &mut TestEnv) {
    var x = 0
    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {
        var t1 = std::concurrency.scoped_spawn_closure_mut(s, ||(v : &mut int) => {
            *v = *v + 1
        }, x)
        t1.join()
        var t2 = std::concurrency.scoped_spawn_closure_mut(s, ||(v : &mut int) => {
            *v = *v + 2
        }, x)
        t2.join()
        *x = *x + 3
    })
    if(x != 6) {
        env.error("sequentially joined tasks did not safely reuse the same mutable root")
    }
}

@test
func scope_shared_reader_join_then_body_mutates(env : &mut TestEnv) {
    var x = 5
    var got = 0
    std::concurrency.scope(|&mut x, &mut got|(s : &mut std::concurrency.Scope) => {
        var t = std::concurrency.scoped_spawn_closure_value(s, |&mut got|(v : &int) => {
            *got = *v
        }, x)
        t.join()
        *x = *x + 1
    })
    if(x != 6 || got != 5) {
        env.error("shared reader join did not release the root before body mutation")
    }
}

@test
func scope_nested_inner_task_join_before_outer_mutation(env : &mut TestEnv) {
    var value = 0
    std::concurrency.scope(|&mut value|(outer : &mut std::concurrency.Scope) => {
        std::concurrency.scope(|&mut value|(inner : &mut std::concurrency.Scope) => {
            var t = inner.spawn(|&mut value|() => { *value = *value + 1 })
            t.join()
            *value = *value + 2
        })
        *value = *value + 3
    })
    if(value != 6) {
        env.error("nested inner task join did not release its capture before outer mutation")
    }
}

@test
func scope_body_local_joined_before_lexical_exit(env : &mut TestEnv) {
    var result = 0
    std::concurrency.scope(|&mut result|(s : &mut std::concurrency.Scope) => {
        var local = 0
        var t = s.spawn(|&mut local|() => { *local = *local + 5 })
        t.join()
        local = local + 1
        *result = local
    })
    if(result != 6) {
        env.error("body-local captured by a joined worker was rejected or lost its value")
    }
}

@test
func scope_disjoint_fields_typed_helper(env : &mut TestEnv) {
    var pair = ScopeFieldPair { a : 1, b : 2 }
    std::concurrency.scope(|&mut pair|(s : &mut std::concurrency.Scope) => {
        std::concurrency.scoped_spawn_closure_mut(s, ||(v : &mut int) => {
            *v = *v + 1
        }, &mut pair.a)
        pair.b = pair.b + 2
    })
    if(pair.a != 2 || pair.b != 4) {
        env.error("disjoint mutable struct fields via typed helper conflicted or lost updates")
    }
}

@test
func scope_shared_field_worker_disjoint_mutable_sibling(env : &mut TestEnv) {
    var pair = ScopeFieldPair { a : 5, b : 0 }
    var seen = 0
    std::concurrency.scope(|&mut pair, &mut seen|(s : &mut std::concurrency.Scope) => {
        std::concurrency.scoped_spawn_closure_value(s, |&mut seen|(v : &int) => {
            *seen = *v
        }, &pair.a)
        pair.b = 7
    })
    if(pair.b != 7 || seen != 5) {
        env.error("shared field worker should not conflict with a mutable sibling field")
    }
}

@test
func scope_nested_field_disjoint_sibling(env : &mut TestEnv) {
    var outer = ScopeNestedOuter { inner : ScopeNestedInner { x : 10 }, other : 0 }
    std::concurrency.scope(|&mut outer|(s : &mut std::concurrency.Scope) => {
        std::concurrency.scoped_spawn_closure_mut(s, ||(v : &mut int) => {
            *v = *v + 3
        }, &mut outer.inner.x)
        outer.other = 9
    })
    if(outer.inner.x != 13 || outer.other != 9) {
        env.error("nested field access should remain disjoint from sibling field")
    }
}

@test
func scope_task_bare_handle_move_chains_release(env : &mut TestEnv) {
    var x = 0
    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {
        var t = std::concurrency.scoped_spawn_closure_value_in(s, |&mut x|() => {
            *x = *x + 1
            return 5
        })
        var u = t
        var v = u
        var got = v.join()
        *x = *x + 10
        if(got != 5) { *x = -1 }
    })
    if(x != 11) {
        env.error("bare handle move chain did not release the worker at v.join()")
    }

    var y = 0
    std::concurrency.scope(|&mut y|(s : &mut std::concurrency.Scope) => {
        var t = std::concurrency.scoped_spawn_closure_value_in(s, |&mut y|() => {
            *y = *y + 2
            return 6
        })
        var w : std::concurrency.ScopedTask<int>
        w = t
        var got = w.join()
        *y = *y + 20
        if(got != 6) { *y = -1 }
    })
    if(y != 22) {
        env.error("bare handle assignment move did not release the worker at w.join()")
    }
}

@test
func scope_primary_if_condition_join_releases(env : &mut TestEnv) {
    var x = 0
    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {
        var t = std::concurrency.scoped_spawn_closure_value_in(s, |&mut x|() => {
            *x = *x + 1
            return 4
        })
        if(t.join() == 4) {
            *x = *x + 10
        } else {
            *x = -1
        }
    })
    if(x != 11) {
        env.error("join in primary if condition should release the worker")
    }
}

func scope_branch_condition() : bool {
    return true
}

@test
func scope_branch_exclusive_spawns_without_conflict(env : &mut TestEnv) {
    var x = 0
    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {
        if(scope_branch_condition()) {
            s.spawn(|&mut x|() => { *x = *x + 1 })
        } else {
            s.spawn(|&mut x|() => { *x = *x + 2 })
        }
    })
    if(x != 1) {
        env.error("arm-exclusive scoped spawn did not join before scope return")
    }
}

@test
func scope_spawn_before_if_joined_in_all_arms(env : &mut TestEnv) {
    var x = 0
    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {
        var t = s.spawn(|&mut x|() => { *x = *x + 1 })
        if(scope_branch_condition()) {
            t.join()
        } else {
            t.join()
        }
        *x = *x + 10
    })
    if(x != 11) {
        env.error("join in all branches did not release before post-merge mutation")
    }
}

@test
func scope_spawn_join_inside_each_arm(env : &mut TestEnv) {
    var x = 0
    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {
        if(scope_branch_condition()) {
            var t = s.spawn(|&mut x|() => { *x = *x + 1 })
            t.join()
        } else {
            var t = s.spawn(|&mut x|() => { *x = *x + 1 })
            t.join()
        }
        *x = *x + 10
    })
    if(x != 11) {
        env.error("spawn/join wholly inside each branch did not release after merge")
    }
}

@test
func scope_handle_reassigned_per_arm_joined_after_merge(env : &mut TestEnv) {
    var x = 0
    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {
        var t = s.spawn(|&mut x|() => { *x = *x + 1 })
        if(scope_branch_condition()) {
            t.join()
            t = s.spawn(|&mut x|() => { *x = *x + 2 })
        } else {
            t.join()
            t = s.spawn(|&mut x|() => { *x = *x + 3 })
        }
        t.join()
        *x = *x + 10
    })
    if(x != 13) {
        env.error("branch-correlated handle reassignment did not release after merge")
    }
}

@test
func scope_body_local_worker_joined_before_all_returns(env : &mut TestEnv) {
    var result = 0
    std::concurrency.scope(|&mut result|(s : &mut std::concurrency.Scope) => {
        var local = 0
        var t = s.spawn(|&mut local|() => { *local = *local + 5 })
        if(scope_branch_condition()) {
            t.join()
            *result = local + 1
            return
        } else {
            t.join()
            *result = local + 2
            return
        }
    })
    if(result != 6) {
        env.error("body-local worker joined before return on all paths was rejected or lost")
    }
}

@test
func scope_loop_iteration_local_spawn_join(env : &mut TestEnv) {
    var x = 0
    std::concurrency.scope(|&mut x|(s : &mut std::concurrency.Scope) => {
        var i = 0
        while(i < 3) {
            var t = s.spawn(|&mut x|() => { *x = *x + 1 })
            t.join()
            *x = *x + 2
            i = i + 1
        }
    })
    if(x != 9) {
        env.error("iteration-local loop spawn/join with safe access did not update")
    }
}
