// Structured scoped concurrency API (A1.14).
//
// `std::concurrency.scope(|captures|(s : &mut Scope) => { ... })` runs a body
// on the calling thread with the sole mutable handle to an owned scope. Every
// worker spawned through `s.spawn*` is an ordinary `std::concurrent.Thread`
// (pthread/CreateThread) recorded in the scope; the scope destructor joins all
// of them before the scope call returns. No scheduler/runtime is linked into
// programs that do not call these APIs.
//
// Borrowed captures work because the scope entry and spawn operations are
// checked join-before-return boundaries (using `std::scoped_send_function`
// capture markers for the ergonomic methods and `%capture<..., C>` with
// `C : Send` for the free capture-witness forms). A worker may borrow caller
// stack values; the captured environment is moved into the worker's heap data
// and the worker is joined before the scope returns. Non-Send captures are
// rejected by the type checker. Existing `std::thread` scoped APIs remain
// unchanged.
//
// This file intentionally holds both the scope and the new `ScopedTask<T>`
// handle (new additive type; existing `std::concurrent.Task` /
// `std::thread.JoinHandle` / `Future` are untouched); nested Chemical
// namespaces cannot be reopened across files, so one file is cleaner.
//
// Linear/`must-consume` enforcement for handles is deferred to A1.22/B4 (the
// `linear` type modifier does not exist yet); this type is an additive handle
// with join-before-scope-exit semantics, not a faked `linear` type.

public namespace std {

public namespace concurrency {

// Type-level lifetime witness for a scope handle. A task stores a shared
// borrow of the scope's witness so direct local-scope uses tie the task to the
// scope storage. The witness carries no runtime state.
@direct_init
public struct ScopedLifetime {
    internal var _token : u8
}

// Internal control block shared by the scope (which owns one reference) and
// the task handle (which owns one reference). Reference counting is owner-
// thread only: `Scope` and `ScopedTask` are deliberately `!Send`/`!Sync`.
// The worker only writes `result` before exiting; the owner reads it only
// after joining the worker thread.
@direct_init
public struct ScopedTaskState<T> {
    internal var thread : *mut std::concurrent.Thread
    internal var joined : bool
    internal var scope_alive : bool
    internal var refs : u32
    internal var result : std::Option<T>
}

@retained public func <T> scoped_state_new() : *mut ScopedTaskState<T> {
    var state = unsafe(malloc(sizeof(ScopedTaskState<T>))) as *mut ScopedTaskState<T>
    if(state == null) {
        unsafe(panic("failed to allocate scoped task state"))
    }
    unsafe {
        new(state) ScopedTaskState<T> {
            thread : null,
            joined : false,
            scope_alive : true,
            refs : 2u32,
            result : std::Option.None<T>()
        }
    }
    return state
}

@retained public unsafe func <T> scoped_state_set_thread(state : *mut ScopedTaskState<T>, thread : *mut std::concurrent.Thread) {
    unsafe {
        state.thread = thread
    }
}

@retained public unsafe func <T> scoped_state_join(state : *mut ScopedTaskState<T>) {
    unsafe {
        if(!state.joined) {
            if(state.thread == null) {
                panic("scoped task has no thread handle")
            }
            std::concurrent.join_thread(state.thread)
            state.joined = true
        }
    }
}

@retained public unsafe func <T> scoped_state_release(state : *mut ScopedTaskState<T>) {
    unsafe {
        if(state.refs == 0u32) {
            panic("scoped task state reference underflow")
        }
        state.refs = state.refs - 1u32
        if(state.refs == 0u32) {
            if(!state.joined) {
                panic("scoped task state released before its worker was joined")
            }
            if(state.thread != null) {
                dealloc state.thread
                state.thread = null
            }
            delete state
        }
    }
}

// Called by the owning scope's destructor: join the worker if needed, drop any
// unconsumed result while the caller's borrowed locals are still alive,
// invalidate later task joins, and release the scope's reference.
@retained func <T> scoped_state_finish_raw(raw : *mut void) {
    unsafe {
        var state = raw as *mut ScopedTaskState<T>
        if(state == null) {
            return
        }
        scoped_state_join<T>(state)
        var discarded = std::replace(&mut state.result, std::Option.None<T>())
        state.scope_alive = false
        scoped_state_release<T>(state)
    }
}

// Joinable handle for a worker owned by a `Scope`. `join` joins the worker and
// transfers its result out; a second join panics. Dropping the handle detaches
// only the handle: the scope still owns and joins the worker before returning,
// and any unconsumed result is dropped by scope cleanup. There is no cancel
// primitive (the std thread layer has none) and no detach/outlive path.
public struct ScopedTask<'scope, T> {
    internal var state : *mut ScopedTaskState<T>
    internal var _scope : &'scope ScopedLifetime

    public func join(&mut self) : T {
        if(self.state == null) {
            unsafe(panic("scoped task handle is empty"))
        }
        unsafe {
            var state = self.state
            if(!state.scope_alive) {
                panic("scoped task joined after its scope exited")
            }
            scoped_state_join<T>(state)
            if(state.result is std::Option.None) {
                panic("scoped task result has already been taken")
            }
            return state.result.take_unchecked()
        }
    }

    @delete
    func delete(&mut self) {
        if(self.state != null) {
            unsafe { scoped_state_release<T>(self.state) }
            self.state = null
        }
    }
}

@retained public unsafe func <'a, T> scoped_task_make(state : *mut ScopedTaskState<T>, marker : &'a ScopedLifetime) : ScopedTask<'a, T> {
    return ScopedTask<'a, T> {
        state : state,
        _scope : marker
    }
}

impl<'a, T> !Send for ScopedTask<'a, T> { }
impl<'a, T> !Sync for ScopedTask<'a, T> { }

// -- internal scope bookkeeping ----------------------------------------------

@direct_init
public struct ScopeJob {
    internal var state : *mut void
    internal var finish : (p : *mut void) => void
}

@direct_init
public struct ScopeState {
    internal var jobs : *mut ScopeJob
    internal var count : size_t
    internal var capacity : size_t
}

@retained public func scope_state_new() : *mut ScopeState {
    var st = unsafe(malloc(sizeof(ScopeState))) as *mut ScopeState
    if(st == null) {
        unsafe(panic("failed to allocate scoped scope state"))
    }
    unsafe {
        new(st) ScopeState {
            jobs : null,
            count : 0u,
            capacity : 0u
        }
    }
    return st
}

@retained public unsafe func scope_push_job(state : *mut ScopeState, task_state : *mut void, finish : (p : *mut void) => void) {
    unsafe {
        if(state == null) {
            panic("scoped scope state is empty")
        }
        if(state.count >= state.capacity) {
            var next_cap : size_t = 8u
            if(state.capacity > 0u) {
                if(state.capacity > (((0 as size_t) - 1u) / 2u)) {
                    panic("scoped scope job capacity overflow")
                }
                next_cap = state.capacity * 2u
            }
            if(next_cap > (((0 as size_t) - 1u) / sizeof(ScopeJob))) {
                panic("scoped scope job capacity overflow")
            }
            var grown = realloc(state.jobs as *mut void, sizeof(ScopeJob) * next_cap) as *mut ScopeJob
            if(grown == null) {
                panic("failed to grow scoped scope job list")
            }
            state.jobs = grown
            state.capacity = next_cap
        }
        state.jobs[state.count] = ScopeJob {
            state : task_state,
            finish : finish
        }
        state.count = state.count + 1u
    }
}

@retained public unsafe func scope_state_cleanup(state : *mut ScopeState) {
    unsafe {
        if(state == null) {
            return
        }
        var i : size_t = 0u
        while(i < state.count) {
            var job = state.jobs[i]
            if(job.state != null) {
                job.finish(job.state)
                state.jobs[i].state = null
            }
            i = i + 1u
        }
        state.count = 0u
        if(state.jobs != null) {
            free(state.jobs as *mut void)
            state.jobs = null
        }
        state.capacity = 0u
    }
}

@retained public func scope_thread_box(thread : std::concurrent.Thread) : *mut std::concurrent.Thread {
    var slot = unsafe(malloc(sizeof(std::concurrent.Thread))) as *mut std::concurrent.Thread
    if(slot == null) {
        unsafe(panic("failed to allocate scoped thread handle"))
    }
    unsafe {
        memcpy(slot, &raw thread, sizeof(std::concurrent.Thread))
    }
    return slot
}

// Public owning scope type. Users cannot construct or move it out of the
// `scope` body: fields are internal, and it has a destructor that joins every
// recorded worker when the library's scope entry exits.
public struct Scope {
    internal var state : *mut ScopeState
    internal var _marker : ScopedLifetime

    @delete
    func delete(&mut self) {
        if(self.state != null) {
            unsafe { scope_state_cleanup(self.state) }
            unsafe {
                delete self.state
            }
            self.state = null
        }
    }

    // Fire-and-join-able void worker. The returned handle may be dropped or
    // joined; either way the scope retains and joins the worker before return.
    @scoped_callback
    public func spawn(&self, f : std::scoped_send_function<() => void>) : ScopedTask<'self, std::Unit> {
        return std::concurrent.scoped_spawn_closure_in(self, f)
    }

}

impl !Send for Scope { }
impl !Sync for Scope { }

public namespace detail {

@direct_init
public struct ScopedVoidData {
    internal var f : std::function<() => void>
    internal var state : *mut ScopedTaskState<std::Unit>
}

@direct_init
public struct ScopedValueData<T> {
    internal var f : std::function<() => T>
    internal var state : *mut ScopedTaskState<T>
}

@direct_init
public struct ScopedSharedData<T> {
    internal var f : std::function<(value : &T) => void>
    internal var value : *T
    internal var state : *mut ScopedTaskState<std::Unit>
}

@direct_init
public struct ScopedMutData<T> {
    internal var f : std::function<(value : &mut T) => void>
    internal var value : *mut T
    internal var state : *mut ScopedTaskState<std::Unit>
}

@retained func scoped_void_entry(arg : *void) : *void {
    unsafe {
        var data = arg as *mut ScopedVoidData
        data.f()
        data.state.result = std::Option.Some<std::Unit>(std::Unit {})
        delete data
        return null
    }
}

@retained func <T> scoped_value_entry(arg : *void) : *void {
    unsafe {
        var data = arg as *mut ScopedValueData<T>
        var value = data.f()
        data.state.result = std::Option.Some<T>(value)
        delete data
        return null
    }
}

@retained func <T> scoped_shared_entry(arg : *void) : *void {
    unsafe {
        var data = arg as *mut ScopedSharedData<T>
        data.f(&*data.value)
        data.state.result = std::Option.Some<std::Unit>(std::Unit {})
        delete data
        return null
    }
}

@retained func <T> scoped_mut_entry(arg : *void) : *void {
    unsafe {
        var data = arg as *mut ScopedMutData<T>
        data.f(&mut *data.value)
        data.state.result = std::Option.Some<std::Unit>(std::Unit {})
        delete data
        return null
    }
}

// -- marker-capture implementations (called by @scoped_callback methods) -----

@retained public func <'a> scoped_spawn_closure_in(
    scope : &'a Scope,
    f : std::scoped_send_function<() => void>
) : ScopedTask<'a, std::Unit> {
    var state = scoped_state_new<std::Unit>()
    var data = unsafe(malloc(sizeof(ScopedVoidData))) as *mut ScopedVoidData
    if(data == null) {
        unsafe {
            scoped_state_release<std::Unit>(state)
            scoped_state_release<std::Unit>(state)
            panic("failed to allocate scoped void state")
        }
    }
    unsafe {
        new(data) ScopedVoidData {
            f : f,
            state : state
        }
    }
    var t = unsafe(std::concurrent.spawn(scoped_void_entry, data as *void))
    unsafe {
        scoped_state_set_thread<std::Unit>(state, scope_thread_box(t))
        scope_push_job(scope.state, state as *mut void, scoped_state_finish_raw<std::Unit>)
    }
    return unsafe(scoped_task_make<std::Unit>(state, &scope._marker))
}

@retained public func <'a, T> scoped_spawn_closure_value_in(
    scope : &'a Scope,
    f : std::scoped_send_function<() => T>
) : ScopedTask<'a, T> where T : Send {
    var state = scoped_state_new<T>()
    var data = unsafe(malloc(sizeof(ScopedValueData<T>))) as *mut ScopedValueData<T>
    if(data == null) {
        unsafe {
            scoped_state_release<T>(state)
            scoped_state_release<T>(state)
            panic("failed to allocate scoped value state")
        }
    }
    unsafe {
        new(data) ScopedValueData<T> {
            f : f,
            state : state
        }
    }
    var t = unsafe(std::concurrent.spawn(scoped_value_entry<T>, data as *void))
    unsafe {
        scoped_state_set_thread<T>(state, scope_thread_box(t))
        scope_push_job(scope.state, state as *mut void, scoped_state_finish_raw<T>)
    }
    return unsafe(scoped_task_make<T>(state, &scope._marker))
}

@retained public func <'a, T> scoped_spawn_closure_value(
    scope : &'a Scope,
    f : std::scoped_send_function<(value : &T) => void>,
    value : &T
) : ScopedTask<'a, std::Unit> where T : Sync {
    var state = scoped_state_new<std::Unit>()
    var data = unsafe(malloc(sizeof(ScopedSharedData<T>))) as *mut ScopedSharedData<T>
    if(data == null) {
        unsafe {
            scoped_state_release<std::Unit>(state)
            scoped_state_release<std::Unit>(state)
            panic("failed to allocate scoped shared state")
        }
    }
    unsafe {
        new(data) ScopedSharedData<T> {
            f : f,
            value : value as *T,
            state : state
        }
    }
    var t = unsafe(std::concurrent.spawn(scoped_shared_entry<T>, data as *void))
    unsafe {
        scoped_state_set_thread<std::Unit>(state, scope_thread_box(t))
        scope_push_job(scope.state, state as *mut void, scoped_state_finish_raw<std::Unit>)
    }
    return unsafe(scoped_task_make<std::Unit>(state, &scope._marker))
}

@retained public func <'a, T> scoped_spawn_closure_mut(
    scope : &'a Scope,
    f : std::scoped_send_function<(value : &mut T) => void>,
    value : &mut T
) : ScopedTask<'a, std::Unit> where T : Send {
    var state = scoped_state_new<std::Unit>()
    var data = unsafe(malloc(sizeof(ScopedMutData<T>))) as *mut ScopedMutData<T>
    if(data == null) {
        unsafe {
            scoped_state_release<std::Unit>(state)
            scoped_state_release<std::Unit>(state)
            panic("failed to allocate scoped mut state")
        }
    }
    unsafe {
        new(data) ScopedMutData<T> {
            f : f,
            value : value as *mut T,
            state : state
        }
    }
    var t = unsafe(std::concurrent.spawn(scoped_mut_entry<T>, data as *void))
    unsafe {
        scoped_state_set_thread<std::Unit>(state, scope_thread_box(t))
        scope_push_job(scope.state, state as *mut void, scoped_state_finish_raw<std::Unit>)
    }
    return unsafe(scoped_task_make<std::Unit>(state, &scope._marker))
}

// Creates the scope-local owned guard and runs the body on the calling thread.
// The scope destructor joins every worker before this returns.
@retained public func scoped_run_closure(body : std::scoped_send_function<(scope : &mut Scope) => void>) {
    var scope = Scope {
        state : scope_state_new(),
        _marker : ScopedLifetime { _token : 0u }
    }
    body(&mut scope)
}

}

// -- public scope entries ----------------------------------------------------

// Ergonomic scope entry. The body runs on the calling thread with the sole
// mutable handle to the scope and must not retain that handle beyond the call.
@scoped_callback
public func scope(body : std::scoped_send_function<(scope : &mut Scope) => void>) {
    std::concurrent.scoped_run_closure(body)
}

// Generic capture-witness form: allows a body that captures non-Send values
// because the body is never moved to a worker. It still joins all workers
// before returning.
@retained public func <B> scoped_run_closure(
    body : %capture<(scope : &mut Scope) => void, std::default_function_instance, B>
) where B : Send {
    var scope = scope_state_new()
    var owned = Scope {
        state : scope,
        _marker : ScopedLifetime { _token : 0u }
    }
    body(&mut owned)
}

// -- public generic spawn forms (capture witness C : Send) -------------------
//
// These mirror the existing `std::thread.scoped_spawn_closure_*` capture
// witness style and return the same scoped task handles. They are named after
// the compiler-recognized join-before-return scoped capture sinks so borrowed
// captures are allowed without an unsafe boundary.

@retained public func <'a, C> scoped_spawn_closure_in(
    scope : &'a Scope,
    f : %capture<() => void, std::default_function_instance, C>
) : ScopedTask<'a, std::Unit> where C : Send {
    var state = scoped_state_new<std::Unit>()
    var data = unsafe(malloc(sizeof(detail.ScopedVoidData))) as *mut detail.ScopedVoidData
    if(data == null) {
        unsafe {
            scoped_state_release<std::Unit>(state)
            scoped_state_release<std::Unit>(state)
            panic("failed to allocate scoped void state")
        }
    }
    unsafe {
        new(data) detail.ScopedVoidData {
            f : f,
            state : state
        }
    }
    var t = unsafe(std::concurrent.spawn(detail.scoped_void_entry, data as *void))
    unsafe {
        scoped_state_set_thread<std::Unit>(state, scope_thread_box(t))
        scope_push_job(scope.state, state as *mut void, scoped_state_finish_raw<std::Unit>)
    }
    return unsafe(scoped_task_make<std::Unit>(state, &scope._marker))
}

@retained public func <'a, T, C> scoped_spawn_closure_value_in(
    scope : &'a Scope,
    f : %capture<() => T, std::default_function_instance, C>
) : ScopedTask<'a, T> where C : Send, T : Send {
    var state = scoped_state_new<T>()
    var data = unsafe(malloc(sizeof(detail.ScopedValueData<T>))) as *mut detail.ScopedValueData<T>
    if(data == null) {
        unsafe {
            scoped_state_release<T>(state)
            scoped_state_release<T>(state)
            panic("failed to allocate scoped value state")
        }
    }
    unsafe {
        new(data) detail.ScopedValueData<T> {
            f : f,
            state : state
        }
    }
    var t = unsafe(std::concurrent.spawn(detail.scoped_value_entry<T>, data as *void))
    unsafe {
        scoped_state_set_thread<T>(state, scope_thread_box(t))
        scope_push_job(scope.state, state as *mut void, scoped_state_finish_raw<T>)
    }
    return unsafe(scoped_task_make<T>(state, &scope._marker))
}

@retained public func <'a, T, C> scoped_spawn_closure_value(
    scope : &'a Scope,
    f : %capture<(value : &T) => void, std::default_function_instance, C>,
    value : &T
) : ScopedTask<'a, std::Unit> where C : Send, T : Sync {
    var state = scoped_state_new<std::Unit>()
    var data = unsafe(malloc(sizeof(detail.ScopedSharedData<T>))) as *mut detail.ScopedSharedData<T>
    if(data == null) {
        unsafe {
            scoped_state_release<std::Unit>(state)
            scoped_state_release<std::Unit>(state)
            panic("failed to allocate scoped shared state")
        }
    }
    unsafe {
        new(data) detail.ScopedSharedData<T> {
            f : f,
            value : value as *T,
            state : state
        }
    }
    var t = unsafe(std::concurrent.spawn(detail.scoped_shared_entry<T>, data as *void))
    unsafe {
        scoped_state_set_thread<std::Unit>(state, scope_thread_box(t))
        scope_push_job(scope.state, state as *mut void, scoped_state_finish_raw<std::Unit>)
    }
    return unsafe(scoped_task_make<std::Unit>(state, &scope._marker))
}

@retained public func <'a, T, C> scoped_spawn_closure_mut(
    scope : &'a Scope,
    f : %capture<(value : &mut T) => void, std::default_function_instance, C>,
    value : &mut T
) : ScopedTask<'a, std::Unit> where C : Send, T : Send {
    var state = scoped_state_new<std::Unit>()
    var data = unsafe(malloc(sizeof(detail.ScopedMutData<T>))) as *mut detail.ScopedMutData<T>
    if(data == null) {
        unsafe {
            scoped_state_release<std::Unit>(state)
            scoped_state_release<std::Unit>(state)
            panic("failed to allocate scoped mut state")
        }
    }
    unsafe {
        new(data) detail.ScopedMutData<T> {
            f : f,
            value : value as *mut T,
            state : state
        }
    }
    var t = unsafe(std::concurrent.spawn(detail.scoped_mut_entry<T>, data as *void))
    unsafe {
        scoped_state_set_thread<std::Unit>(state, scope_thread_box(t))
        scope_push_job(scope.state, state as *mut void, scoped_state_finish_raw<std::Unit>)
    }
    return unsafe(scoped_task_make<std::Unit>(state, &scope._marker))
}

}

}
