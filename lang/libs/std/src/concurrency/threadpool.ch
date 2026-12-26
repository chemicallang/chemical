if(def.windows){

@dllimport @stdcall @extern public unsafe func CreateThread(lpThreadAttributes:*void,dwStackSize:ulong,lpStartAddress:*void,lpParameter:*void,dwCreationFlags:ulong,lpThreadId:*mut ulong):HANDLE;

export Sleep;

public struct SYSTEM_INFO {
    var dwOemId: u32
    var dwPageSize: u32
    var lpMinimumApplicationAddress: *void
    var lpMaximumApplicationAddress: *void
    var dwActiveProcessorMask: usize
    var dwNumberOfProcessors: u32
    var dwProcessorType: u32
    var dwAllocationGranularity: u32
    var wProcessorLevel: u16
    var wProcessorRevision: u16
}

@dllimport @stdcall @extern public unsafe func GetSystemInfo(lpSystemInfo: *SYSTEM_INFO): void

} else {

@extern public unsafe func pthread_create(thread_out:*usize,attr:*void,start_routine:*void,arg:*void):int;
@extern public unsafe func pthread_attr_init(attr:*mut u8):int;
@extern public unsafe func pthread_attr_setstacksize(attr:*mut u8,size:size_t):int;
@extern public unsafe func pthread_attr_destroy(attr:*mut u8):int;
@extern public unsafe func pthread_join(thread:usize,retval:*mut*void):int;
@extern public func pthread_self() : usize;
@extern public func usleep(usec:int):int

@extern public func sysconf(name: int): long
const _SC_NPROCESSORS_ONLN = 84 // Linux/macOS constant for online CPUs

// large enough for pthread_attr_t on glibc (56) and musl (4)
comptime const PTHREAD_ATTR_T_SIZE = 64

}

public namespace std {

    public namespace concurrent {

        public func hardware_threads() : usize {
            comptime if (def.windows) {
                var info = zeroed<SYSTEM_INFO>()
                unsafe { GetSystemInfo(&raw info) }
                return info.dwNumberOfProcessors as usize
            } else {
                var n = unsafe(sysconf(_SC_NPROCESSORS_ONLN))
                return if (n < 1) 1 as usize else n as usize
            }
        }
        public func sleep_ms(ms: ulong) {
            comptime if (def.windows) {
                unsafe { Sleep(ms as u32) }
            } else {
                unsafe { usleep((ms * 1000) as int) }
            }
        }

        unsafe func spawn_native(entry:(arg : *void) => *void,arg:*void) : usize {
            comptime if(def.windows){
                var tid:ulong=0u;
                return unsafe(CreateThread(null,0u,entry,arg,0u,&raw mut tid)) as usize
            } else {
                var th:usize=0u;
                // musl defaults to a 128KB thread stack when RLIMIT_STACK is
                // unlimited, which overflows with deep frames + posix_spawn's
                // 5KB buffer. Give workers an explicit 8MB stack like glibc.
                var attr_storage:[PTHREAD_ATTR_T_SIZE / 8]ulong
                const attr_ptr = &raw mut attr_storage[0] as *mut u8
                if(unsafe(pthread_attr_init(attr_ptr))!=0){
                    unsafe(panic("pthread_attr_init"))
                }
                unsafe { pthread_attr_setstacksize(attr_ptr, (8 * 1024 * 1024) as size_t) }
                if(unsafe(pthread_create(&raw mut th,attr_ptr,entry,arg))!=0){
                    unsafe(panic("pthread_create"))
                }
                unsafe { pthread_attr_destroy(attr_ptr) }
                return th
            }
        }
        func join_native(h:usize){
            comptime if(def.windows){
                unsafe {
                    WaitForSingleObject(h as HANDLE, 0xFFFFFFFFu);
                    CloseHandle(h as HANDLE);
                }
            } else {
                unsafe { pthread_join(h,null) }
            }
        }

        public struct Thread {
            // The native handle is unverified; safe code must not forge a
            // thread and call join on an arbitrary value.
            private var handle : usize
            private var valid : bool

            public unsafe func from_raw(h : usize) : Thread {
                return Thread { handle : h, valid : true }
            }

            public func join(&mut self) {
                if(!valid) {
                    unsafe(panic("thread handle is invalid or already joined"))
                }
                valid = false
                join_native(handle)
            }
        }

        // Joins through a raw handle. The pointer must name a live Thread; the
        // scoped implementation is the only in-tree caller and keeps it alive
        // until this returns.
        public unsafe func join_thread(thread : *mut Thread) {
            unsafe { (*thread).join() }
        }

        // Moving a raw entry/argument pair to another thread is only sound
        // when the caller has proved the pointee outlives the thread and that
        // the entry reaches no non-Send state. The compiler cannot check that
        // through `*void`, so thread creation is an explicit unsafe boundary
        // until scoped/Send-typed threads land (M6.3).
        public unsafe func spawn(entry:(arg : *void) => *void, arg:*void) : Thread {
            return unsafe(Thread.from_raw(unsafe(spawn_native(entry, arg))))
        }

        public struct Promise<T> {
            internal var ready:bool;
            // The result slot is initialized to `None` and only ever filled by
            // the worker. Storing an uninitialized `T` here would let the
            // assignment in `submit` run a destructor on garbage bytes.
            internal var val:std::Option<T>;
            internal var m:std.mutex;
            internal var cv:std.condvar;
            internal var future_dropped: bool;

            @constructor internal func constructor(){
                return Promise<T> {
                    ready=false;
                    future_dropped = false
                    val : std::Option.None<T>()
                    m=std.mutex()
                    cv=std.CondVar()
                }
            }

            func set(&mut self,x:T){
                m.lock();
                val=std::Option.Some<T>(x);
                ready=true;
                cv.notify_all();
                m.unlock()
            }
        }

        public struct Future<T>{
            // The promise pointer is the Future's ownership invariant; only
            // the pool submits a live promise.
            private var p:*mut Promise<T>
            @constructor unsafe func constructor(pp:*mut Promise<T>) {
                return Future<T> { p : pp }
            }
            func get(&mut self):T {
                if(p == null) {
                    unsafe(panic("Future is empty"))
                }
                unsafe {
                    p.m.lock();
                    while(!p.ready){ p.cv.wait(&mut p.m) }
                    // mark that consumer will free (so worker won't free)
                    p.future_dropped = true;
                    p.m.unlock();
                    var pp = p
                    // `ready` guarantees the slot is `Some`; `take` moves the
                    // result out and leaves `None` for the promise destructor.
                    var value = pp.val.take_unchecked()
                    delete p;
                    p=null;
                    return value
                }
            }
            @delete
            func delete(&mut self) {
                if (p != null) {
                    unsafe {
                        p.m.lock();
                        if (!p.ready) {
                            // promise not set yet: mark that future is dropped
                            p.future_dropped = true;
                            p.m.unlock();
                            // do not free now — worker will free after set
                        } else {
                            // promise already set — consumer can free it now
                            p.future_dropped = true;
                            p.m.unlock();
                            delete p;
                            p = null;
                        }
                    }
                }
            }
        }

        // A `Future<T>` owns the consumer side of one promise. Moving it to
        // another thread is safe when the result is Send: the promise state is
        // protected by its mutex/condvar, and `get` is the only operation that
        // transfers `T` out. The future is not `Sync` because it has no shared
        // (`&self`) access; only the owning thread may consume it.
        unsafe impl<T> Send for Future<T> where T : Send { }

        public struct Task{
            internal var f:std.function<() => void>
        }

        public struct WorkerArg {
            internal var pool : *mut PoolData
            internal var index : size_t
        }

        func current_thread_id() : usize {
            comptime if(def.windows) {
                return unsafe(GetCurrentThreadId()) as usize
            } else {
                return unsafe(pthread_self())
            }
        }

        func worker_main(arg:*void) : *void {
        unsafe {
                var worker_arg = arg as *mut WorkerArg
                var P = worker_arg.pool
                var worker_index = worker_arg.index
                delete worker_arg
                // Record this OS thread so a destructor can tell whether it
                // was invoked from one of this pool's workers. A shared
                // thread-local is not enough: TinyCC may not give every
                // backend true per-thread storage.
                P.m.lock()
                *P.worker_ids.get_ptr(worker_index) = current_thread_id()
                P.m.unlock()
                while(true){
                    var opt:std.Option<Task> = std.Option.None<Task>();
                    P.m.lock();
                    while(P.q.size()==0u && P.run) {
                        P.cv.wait(&mut P.m)
                    }
                    if(!P.run && P.q.size()==0u) {
                        P.m.unlock();
                        break
                    }
                    if(P.q.size()>0u){
                        var first_ele = P.q.get_ptr(0);
                        // move the task out by replacing it with a dummy, then remove
                        var t = std::replace(unsafe(&mut *first_ele), Task { f : ||() => {} });
                        P.q.remove(0);
                        opt = std.Option.Some<Task>(t)
                    }
                    P.m.unlock();
                    if(opt is std.Option.Some){
                        var Some(tt)=opt else unsafe { unreachable };
                        tt.f()
                    }
                }
                // The owner either joins every worker (and frees the pool after
                // join) or was itself a worker and deferred cleanup. Only the
                // last worker in the deferred case may free the shared block.
                P.m.lock();
                P.active_workers = P.active_workers - 1
                var last_worker = P.delete_requested && P.active_workers == 0 && !P.owner_frees
                P.m.unlock()
                if(last_worker) {
                    var i : size_t = 0
                    while(i < P.workers.size()) {
                        if(i != worker_index) {
                            join_native(*P.workers.get_ptr(i))
                        }
                        i = i + 1
                    }
                    P.workers.clear()
                    P.q.clear()
                    delete P
                }
                return null

        }
    }


        public struct PoolData {

            // Raw pool state is private to this module; safe code only sees
            // the owning `ThreadPool` handle and the public submission APIs.
            internal var m:std.mutex;
            internal var cv:std.condvar;
            internal var q:std.vector<Task>;
            internal var workers:std.vector<usize>;
            internal var run:bool
            internal var active_workers : size_t
            internal var delete_requested : bool
            internal var owner_frees : bool
            internal var worker_ids : std::vector<usize>

            public unsafe func <T> submit(&mut self, f:std.function<() => T>):Future<T>{
        unsafe {
                    var prom=unsafe(malloc(sizeof(Promise<T>))) as *mut Promise<T>;
                    if(prom == null) {
                        panic("failed to allocate thread pool promise")
                    }
                    new(prom)Promise<T>();
                    m.lock();
                    q.push_back(Task{ f:|f,prom|() => {
                            var r=f();
                            // set value under the Promise's synchronization
                            prom.m.lock();
                            prom.val = std::Option.Some<T>(r);
                            prom.ready = true;
                            prom.cv.notify_all();
                            var should_free = prom.future_dropped; // check under lock
                            prom.m.unlock();
                            if (should_free) {
                                // consumer already indicated it will not consume -> worker must free
                                delete prom;
                            }
                        }
                    });
                    cv.notify_one();
                    m.unlock();
                    return Future<T>(prom)

        }
    }

            public unsafe func submit_void(&mut self, f:std.function<() => void>){
                m.lock();
                q.push_back(Task{ f:f });
                cv.notify_one();
                m.unlock()
            }

            func is_current_worker(&mut self) : bool {
                var id = current_thread_id()
                var result = false
                unsafe {
                    m.lock()
                    var i : size_t = 0
                    while(i < worker_ids.size()) {
                        if(*worker_ids.get_ptr(i) == id) {
                            result = true
                            break
                        }
                        i = i + 1
                    }
                    m.unlock()
                }
                return result
            }

            // Called from an owner thread. Stop accepting work, wake and join
            // every worker, then let the caller free this block.
            func request_owner_cleanup(&mut self) { unsafe {
                m.lock();
                run=false;
                delete_requested=true;
                owner_frees=true;
                cv.notify_all();
                m.unlock();
                var i=0u;
                while(i<workers.size()){
                    join_native(*workers.get_ptr(i));
                    i=i+1u
                }
                workers.clear();
                q.clear()
            }}

            // Called when the last ThreadPool owner is one of this pool's own
            // workers. Do not join self; the last worker drains the queue and
            // frees the block after all workers have exited.
            func request_worker_cleanup(&mut self) { unsafe {
                m.lock();
                run=false;
                delete_requested=true;
                owner_frees=false;
                cv.notify_all();
                m.unlock()
            }}

            @delete
            func delete(&mut self) { unsafe {
                // Workers are already joined (owner path) or this is the last
                // deferred worker with an empty queue. Dropping the fields here
                // must not join or wait again.
                workers.clear();
                q.clear()
            }}

        }

        // just a wrapper around pool data that automatically
        // frees the thread pool
        public struct ThreadPool {

            private var data : *mut PoolData

            public unsafe func <T> submit(&self, f:std.function<() => T>):Future<T> {
                return unsafe(data.submit<T>(f))
            }

            public unsafe func submit_void(&self, f:std.function<() => void>) {
                unsafe { data.submit_void(f) }
            }

            // Safe submission of a non-capturing task. The wrapper captures
            // only the function pointer itself (which has no environment), so
            // the only cross-thread requirement is the result type.
            public func <U> submit_fn(&self, f : () => U) : Future<U> where U : Send {
                return unsafe(data.submit<U>(|f|() => f()))
            }

            public func submit_void_fn(&self, f : () => void) {
                unsafe { data.submit_void(|f|() => f()) }
            }

            // Explicit-generic forms used by the free safe wrappers below.
            // (A method call cannot infer both `U` and the capture witness `C`
            // from a lambda argument yet, so the inference-friendly entry points
            // are the free functions in `std::concurrent`.)
            public func <U, C> submit_closure_explicit(&self, f : %capture<() => U, std::default_function_instance, C>) : Future<U> where C : Send + 'static, U : Send {
                return unsafe(data.submit<U>(f))
            }

            @delete
            func delete(&mut self) {
                unsafe {
                    if(data == null) {
                        return
                    }
                    if(data.is_current_worker()) {
                        data.request_worker_cleanup()
                        return
                    }
                    data.request_owner_cleanup()
                    delete data
                }
            }

            // The pool owns the raw allocation; construction is unchecked.
            public unsafe func from_raw(data : *mut PoolData) : ThreadPool {
        unsafe {
                    return ThreadPool { data : data }

        }
    }

        }

        // The pool owns a heap `PoolData` reached through a private pointer.
        // Moving the handle is safe; sharing it is safe because every safe
        // submission path locks `PoolData.m`, and the safe closure entry point
        // requires the task's capture witness to be Send + 'static. The
        // unchecked `submit`/`submit_void` entry points remain unsafe.
        unsafe impl Send for ThreadPool { }
        unsafe impl Sync for ThreadPool { }

        // Safe capturing submission. The capture witness proves the environment
        // is Send and contains no borrowed stack storage; the task is owned by
        // the pool until it runs.
        public func <U, C> submit_closure(f : %capture<() => U, std::default_function_instance, C>, pool : &ThreadPool) : Future<U> where C : Send + 'static, U : Send {
            return pool.submit_closure_explicit<U, C>(f)
        }

        public func create_pool(n:uint) : ThreadPool {
        unsafe {
                if(n==0u){ panic("n==0") }
                var p=unsafe(malloc(sizeof(PoolData))) as *mut PoolData;
                if(p == null) {
                    panic("failed to allocate thread pool")
                }
                new(p) PoolData {
                    m:std.mutex(),
                    cv:std.CondVar(),
                    q:std.vector<Task>(),
                    workers:std.vector<usize>(),
                    run:true,
                    active_workers:n as size_t,
                    delete_requested:false,
                    owner_frees:false,
                    worker_ids:std.vector<usize>()
                };
                var id_slot:uint=0u;
                while(id_slot<n){
                    p.worker_ids.push_back(0 as usize);
                    id_slot=id_slot+1u
                }
                var i:uint=0u;
                while(i<n){
                    var worker_arg = new WorkerArg {
                        pool : p,
                        index : i as size_t
                    };
                    var h=unsafe(spawn_native(worker_main, worker_arg as *void));
                    p.workers.push_back(h);
                    i=i+1u
                }
                return unsafe(ThreadPool.from_raw(p))

        }
    }

    // Fallible construction for the allocation that owns the pool state.
    // Thread creation still uses the platform spawn primitive, which aborts on
    // failure; this reports the pool/queue allocation path without changing the
    // panicking `create_pool` convenience.
    public func try_create_pool(n:uint) : std::Result<ThreadPool, std::alloc::AllocError> {
        // SAFETY: zero workers is rejected, PoolData is null-checked before
        // placement, and every worker arg points at the live PoolData owned by
        // the returned handle.
        unsafe {
            if(n==0u){
                return std::Result.Err<ThreadPool, std::alloc::AllocError>(std::alloc::AllocError.InvalidLayout())
            }
            var p=unsafe(malloc(sizeof(PoolData))) as *mut PoolData;
            if(p == null) {
                return std::Result.Err<ThreadPool, std::alloc::AllocError>(std::alloc::AllocError.OutOfMemory())
            }
            new(p) PoolData {
                m:std.mutex(),
                cv:std.CondVar(),
                q:std.vector<Task>(),
                workers:std.vector<usize>(),
                run:true,
                active_workers:n as size_t,
                delete_requested:false,
                owner_frees:false,
                worker_ids:std.vector<usize>()
            };
            var id_slot:uint=0u;
            while(id_slot<n){
                p.worker_ids.push_back(0 as usize);
                id_slot=id_slot+1u
            }
            var i:uint=0u;
            while(i<n){
                var worker_arg = new WorkerArg {
                    pool : p,
                    index : i as size_t
                };
                var h=unsafe(spawn_native(worker_main, worker_arg as *void));
                p.workers.push_back(h);
                i=i+1u
            }
            return std::Result.Ok<ThreadPool, std::alloc::AllocError>(unsafe(ThreadPool.from_raw(p)))
        }
    }

        // A1.14 scoped structured-concurrency bridge entries. The actual
        // implementation lives in scope.ch (std::concurrency); these live in
        // the existing std::concurrent namespace so @scoped_callback
        // forwarding recognizes them as std join-before-return scope sinks.
        // Purely additive; existing signatures above are unchanged.
        @retained public func scoped_run_closure(
            body : std::scoped_send_function<(scope : &mut std::concurrency.Scope) => void>
        ) {
            std::concurrency.detail.scoped_run_closure(body)
        }

        @retained public func scoped_spawn_closure_in(
            scope : &std::concurrency.Scope,
            f : std::scoped_send_function<() => void>
        ) : std::concurrency.ScopedTask<std::Unit> {
            return std::concurrency.detail.scoped_spawn_closure_in(scope, f)
        }

    }

    public namespace thread {

        @direct_init
        public struct ResultCell<T> {
            internal var value : std::Option<T>
        }

        @direct_init
        public struct SpawnData<T, U> {
            internal var f : (value : T) => U
            internal var arg : std::ManuallyDrop<T>
            internal var result : *mut ResultCell<U>
        }

        @direct_init
        public struct VoidSpawnData<T> {
            internal var f : (value : T) => void
            internal var arg : std::ManuallyDrop<T>
        }

        // Capturing closure state. `C` is the capture-environment witness; it
        // is not stored separately because the erased instance already owns the
        // environment. The witness makes the `C: Send + 'static` bound at the
        // safe entry inspect the values the closure actually captured.
        @direct_init
        public struct ClosureSpawnData<U> {
            internal var f : %capture<() => U, std::default_function_instance>
            internal var result : *mut ResultCell<U>
        }

        @direct_init
        public struct VoidClosureSpawnData {
            internal var f : %capture<() => void, std::default_function_instance>
        }

        @direct_init
        public struct ScopedClosureSpawnData {
            internal var f : %capture<() => void, std::default_function_instance>
        }

        // A capturing scoped closure that also receives a borrowed value. The
        // capture witness stays on the call-site parameter; the stored field is
        // erased because the worker is joined before the scope returns.
        @direct_init
        public struct ScopedClosureValueData<T> {
            internal var f : %capture<(value : &T) => void, std::default_function_instance>
            internal var value : *T
        }

        @direct_init
        public struct ScopedClosureMutData<T> {
            internal var f : %capture<(value : &mut T) => void, std::default_function_instance>
            internal var value : *mut T
        }

        func <T, U> thread_entry(arg : *void) : *void {
            unsafe {
                var data = arg as *mut SpawnData<T, U>
                var value = data.arg.take()
                var result = data.f(value)
                data.result.value = std::Option.Some<U>(result)
                delete data
                return null
            }
        }

        func <T> void_thread_entry(arg : *void) : *void {
            unsafe {
                var data = arg as *mut VoidSpawnData<T>
                var value = data.arg.take()
                data.f(value)
                delete data
                return null
            }
        }

        func <U> closure_thread_entry(arg : *void) : *void {
            unsafe {
                var data = arg as *mut ClosureSpawnData<U>
                var result = data.f()
                data.result.value = std::Option.Some<U>(result)
                delete data
                return null
            }
        }

        func void_closure_thread_entry(arg : *void) : *void {
            unsafe {
                var data = arg as *mut VoidClosureSpawnData
                data.f()
                delete data
                return null
            }
        }

        func scoped_closure_thread_entry(arg : *void) : *void {
            unsafe {
                var data = arg as *mut ScopedClosureSpawnData
                data.f()
                delete data
                return null
            }
        }

        func <T> scoped_closure_value_entry(arg : *void) : *void {
            unsafe {
                var data = arg as *mut ScopedClosureValueData<T>
                data.f(&*data.value)
                delete data
                return null
            }
        }

        func <T> scoped_closure_mut_entry(arg : *void) : *void {
            unsafe {
                var data = arg as *mut ScopedClosureMutData<T>
                data.f(&mut *data.value)
                delete data
                return null
            }
        }

        public struct JoinHandle<T> {
            internal var thread : std::concurrent.Thread
            internal var result : *mut ResultCell<T>
            internal var joined : bool

            public func join(&mut self) : T {
                if(!joined) {
                    thread.join()
                    joined = true
                }
                if(result == null) {
                    unsafe(panic("thread result is already taken"))
                }
                var out = unsafe((*result).value.take_unchecked())
                unsafe { delete result }
                result = null
                return out
            }

            @delete
            func delete(&mut self) {
                if(!joined) {
                    thread.join()
                    joined = true
                }
                if(result != null) {
                    unsafe { delete result }
                    result = null
                }
            }
        }

        unsafe impl<T> Send for JoinHandle<T> where T: Send { }
        unsafe impl<T> Sync for JoinHandle<T> where T: Send { }

        // Both parameters are explicit until return-type inference from a
        // function pointer lands: `spawn<int, int>(worker, 41)`.
        public unsafe func <T, U> spawn(f : (value : T) => U, arg : T) : JoinHandle<U> where T : Send + 'static, U : Send + 'static {
            var cell = unsafe(malloc(sizeof(ResultCell<U>))) as *mut ResultCell<U>
            if(cell == null) {
                unsafe(panic("failed to allocate thread result"))
            }
            unsafe { new(cell) ResultCell<U> { value : std::Option.None<U>() } }
            var data = unsafe(malloc(sizeof(SpawnData<T, U>))) as *mut SpawnData<T, U>
            if(data == null) {
                unsafe { free(cell) }
                unsafe(panic("failed to allocate thread state"))
            }
            unsafe {
                new(data) SpawnData<T, U> {
                    f : f,
                    arg : std::ManuallyDrop<T> { value : arg },
                    result : cell
                }
            }
            var t = unsafe(std::concurrent.spawn(thread_entry<T, U>, data as *void))
            return JoinHandle<U> {
                thread : t,
                result : cell,
                joined : false
            }
        }

        public func <T> spawn_void(f : (value : T) => void, arg : T) : std::concurrent.Thread where T : Send + 'static {
            var data = unsafe(malloc(sizeof(VoidSpawnData<T>))) as *mut VoidSpawnData<T>
            if(data == null) {
                unsafe(panic("failed to allocate thread state"))
            }
            unsafe {
                new(data) VoidSpawnData<T> {
                    f : f,
                    arg : std::ManuallyDrop<T> { value : arg }
                }
            }
            return unsafe(std::concurrent.spawn(void_thread_entry<T>, data as *void))
        }

        // Safe capturing task with an owned capture environment. `C: Send + 'static`
        // means every captured value is transferable and contains no borrowed
        // stack storage; a by-reference or Rc capture is rejected here.
        public func <U, C> spawn_closure(f : %capture<() => U, std::default_function_instance, C>) : JoinHandle<U> where C : Send + 'static, U : Send + 'static {
            var cell = unsafe(malloc(sizeof(ResultCell<U>))) as *mut ResultCell<U>
            if(cell == null) {
                unsafe(panic("failed to allocate thread result"))
            }
            unsafe { new(cell) ResultCell<U> { value : std::Option.None<U>() } }
            var data = unsafe(malloc(sizeof(ClosureSpawnData<U>))) as *mut ClosureSpawnData<U>
            if(data == null) {
                unsafe { free(cell) }
                unsafe(panic("failed to allocate thread state"))
            }
            unsafe {
                new(data) ClosureSpawnData<U> {
                    f : f,
                    result : cell
                }
            }
            var t = unsafe(std::concurrent.spawn(closure_thread_entry<U>, data as *void))
            return JoinHandle<U> {
                thread : t,
                result : cell,
                joined : false
            }
        }

        public func <C> spawn_void_closure(f : %capture<() => void, std::default_function_instance, C>) : std::concurrent.Thread where C : Send + 'static {
            var data = unsafe(malloc(sizeof(VoidClosureSpawnData))) as *mut VoidClosureSpawnData
            if(data == null) {
                unsafe(panic("failed to allocate thread state"))
            }
            unsafe {
                new(data) VoidClosureSpawnData {
                    f : f
                }
            }
            return unsafe(std::concurrent.spawn(void_closure_thread_entry, data as *void))
        }

        // A capturing closure whose borrowed captures are confined to this
        // call: the worker is joined before returning. Construction is allowed
        // without `unsafe` only at this audited call boundary; the capture
        // witness must still be Send (so `&T` requires `T: Sync`), but it does
        // not need to be `'static` because the call never returns with the
        // worker alive.
        public func <C> scoped_spawn_closure(f : %capture<() => void, std::default_function_instance, C>) where C : Send {
            var data = unsafe(malloc(sizeof(ScopedClosureSpawnData))) as *mut ScopedClosureSpawnData
            if(data == null) {
                unsafe(panic("failed to allocate scoped closure state"))
            }
            unsafe {
                new(data) ScopedClosureSpawnData {
                    f : f
                }
            }
            var t = unsafe(std::concurrent.spawn(scoped_closure_thread_entry, data as *void))
            t.join()
        }

        // Value-passing form of the capturing scoped closure: the closure has
        // its own capture environment and also receives a shared borrowed
        // value. The worker is joined before returning, so the capture witness
        // only needs `Send` (not `'static`); `T: Sync` is what makes sharing
        // the value with the worker sound.
        public func <T, C> scoped_spawn_closure_value(
            f : %capture<(value : &T) => void, std::default_function_instance, C>,
            value : &T
        ) where C : Send, T : Sync {
            var data = unsafe(malloc(sizeof(ScopedClosureValueData<T>))) as *mut ScopedClosureValueData<T>
            if(data == null) {
                unsafe(panic("failed to allocate scoped closure state"))
            }
            unsafe {
                new(data) ScopedClosureValueData<T> {
                    f : f,
                    value : value as *T
                }
            }
            var t = unsafe(std::concurrent.spawn(scoped_closure_value_entry<T>, data as *void))
            t.join()
        }

        // Mutable value-passing form. `T: Send` permits transferring mutable
        // access to the worker; the join happens before the borrow ends.
        public func <T, C> scoped_spawn_closure_mut(
            f : %capture<(value : &mut T) => void, std::default_function_instance, C>,
            value : &mut T
        ) where C : Send, T : Send {
            var data = unsafe(malloc(sizeof(ScopedClosureMutData<T>))) as *mut ScopedClosureMutData<T>
            if(data == null) {
                unsafe(panic("failed to allocate scoped closure state"))
            }
            unsafe {
                new(data) ScopedClosureMutData<T> {
                    f : f,
                    value : value as *mut T
                }
            }
            var t = unsafe(std::concurrent.spawn(scoped_closure_mut_entry<T>, data as *void))
            t.join()
        }

        // Non-generic scoped entries for a parameter declared as
        // `std::scoped_send_function<T>`. The marker proves the capture
        // environment is Send but not 'static; the join below confines the
        // borrow to the caller's frame.
        public func scoped_spawn_closure_erased(
            f : std::scoped_send_function<() => void>
        ) {
            var data = unsafe(malloc(sizeof(ScopedClosureSpawnData))) as *mut ScopedClosureSpawnData
            if(data == null) {
                unsafe(panic("failed to allocate scoped closure state"))
            }
            unsafe {
                new(data) ScopedClosureSpawnData {
                    f : f
                }
            }
            var t = unsafe(std::concurrent.spawn(scoped_closure_thread_entry, data as *void))
            t.join()
        }

        public func <T> scoped_spawn_closure_value_erased(
            f : std::scoped_send_function<(value : &T) => void>,
            value : &T
        ) where T : Sync {
            var data = unsafe(malloc(sizeof(ScopedClosureValueData<T>))) as *mut ScopedClosureValueData<T>
            if(data == null) {
                unsafe(panic("failed to allocate scoped closure state"))
            }
            unsafe {
                new(data) ScopedClosureValueData<T> {
                    f : f,
                    value : value as *T
                }
            }
            var t = unsafe(std::concurrent.spawn(scoped_closure_value_entry<T>, data as *void))
            t.join()
        }

        public func <T> scoped_spawn_closure_mut_erased(
            f : std::scoped_send_function<(value : &mut T) => void>,
            value : &mut T
        ) where T : Send {
            var data = unsafe(malloc(sizeof(ScopedClosureMutData<T>))) as *mut ScopedClosureMutData<T>
            if(data == null) {
                unsafe(panic("failed to allocate scoped closure state"))
            }
            unsafe {
                new(data) ScopedClosureMutData<T> {
                    f : f,
                    value : value as *mut T
                }
            }
            var t = unsafe(std::concurrent.spawn(scoped_closure_mut_entry<T>, data as *void))
            t.join()
        }

        @direct_init
        public struct ScopedData<T : Sync> {
            internal var f : (value : &T) => void
            internal var value : *T
        }

        @direct_init
        public struct ScopedMutData<T : Send> {
            internal var f : (value : &mut T) => void
            internal var value : *mut T
        }

        func <T> scoped_entry(arg : *void) : *void {
            unsafe {
                var data = arg as *mut ScopedData<T>
                data.f(&*data.value)
                delete data
                return null
            }
        }

        func <T> scoped_mut_entry(arg : *void) : *void {
            unsafe {
                var data = arg as *mut ScopedMutData<T>
                data.f(&mut *data.value)
                delete data
                return null
            }
        }

        // A scoped thread that is joined before returning. The shared value
        // outlives the call by construction, and T: Sync makes sharing it with
        // the worker sound. The entry is still a non-capturing function pointer;
        // capturing scoped closures need the M6.5 erased-capture work.
        public func <T> scoped_spawn(f : (value : &T) => void, value : &T) where T : Sync {
            var data = unsafe(malloc(sizeof(ScopedData<T>))) as *mut ScopedData<T>
            if(data == null) {
                unsafe(panic("failed to allocate scoped thread state"))
            }
            unsafe {
                new(data) ScopedData<T> {
                    f : f,
                    value : value as *T
                }
            }
            var t = unsafe(std::concurrent.spawn(scoped_entry<T>, data as *void))
            t.join()
        }

        // Mutable scoped thread: the borrow is exclusive for the duration of
        // the call, and the thread is joined before it returns. T: Send is the
        // permission to transfer mutable access to the worker.
        public func <T> scoped_spawn_mut(f : (value : &mut T) => void, value : &mut T) where T : Send {
            var data = unsafe(malloc(sizeof(ScopedMutData<T>))) as *mut ScopedMutData<T>
            if(data == null) {
                unsafe(panic("failed to allocate scoped thread state"))
            }
            unsafe {
                new(data) ScopedMutData<T> {
                    f : f,
                    value : value as *mut T
                }
            }
            var t = unsafe(std::concurrent.spawn(scoped_mut_entry<T>, data as *void))
            t.join()
        }

        // A multi-handle scope over one shared borrowed value. The scope is
        // only constructible inside `scoped_run`; `spawn` accepts no reference
        // argument, so every worker borrows exactly the value whose lifetime is
        // the enclosing call. All handles are joined by the destructor, before
        // `scoped_run` returns. Capturing closures that need extra state still
        // use M6.5, but this covers concurrent shared scoped work without an
        // erased capture.
        @direct_init
        public struct ScopedScope<T : Sync> {
            // Fixed slots keep the scope type independent of the generic
            // vector implementation; 32 concurrent workers is enough for the
            // safe API, and exceeding it is a clear panic instead of silent
            // loss of a handle. The fields are internal so only this library
            // can construct a scope; the only safe entry is `scoped_run`.
            internal var value : *T
            internal var threads : [32]*mut std::concurrent.Thread
            internal var count : size_t

            public unsafe func spawn(&mut self, f : (value : &T) => void) {
                if(count >= 32) {
                    unsafe(panic("scoped thread limit exceeded"))
                }
                var data = unsafe(malloc(sizeof(ScopedData<T>))) as *mut ScopedData<T>
                if(data == null) {
                    unsafe(panic("failed to allocate scoped thread state"))
                }
                unsafe {
                    new(data) ScopedData<T> {
                        f : f,
                        value : self.value
                    }
                }
                var t = unsafe(std::concurrent.spawn(scoped_entry<T>, data as *void))
                var slot = unsafe(malloc(sizeof(std::concurrent.Thread))) as *mut std::concurrent.Thread
                if(slot == null) {
                    unsafe(panic("failed to allocate scoped thread handle"))
                }
                unsafe { memcpy(slot, &raw t, sizeof(std::concurrent.Thread)) }
                threads[count] = slot
                count = count + 1
            }

            @delete
            func delete(&mut self) {
                var i : size_t = 0
                while(i < count) {
                    var slot = threads[i]
                    unsafe {
                        std::concurrent.join_thread(slot)
                        dealloc slot
                    }
                    i = i + 1
                }
                count = 0
            }
        }

        // Runs the body with a scope whose workers all share `value`. The body
        // receives the only mutable handle to the scope; it cannot construct a
        // second one or extract the raw value pointer. The scope destructor
        // joins every worker before this call returns.
        public func <T> scoped_run(value : &T, body : (scope : &mut ScopedScope<T>) => void) where T : Sync {
            var scope = ScopedScope<T> {
                value : value as *T,
                threads : zeroed<[32]*mut std::concurrent.Thread>(),
                count : 0
            }
            body(&mut scope)
        }

        // A multi-handle scope for heterogeneous capturing closures. Each
        // worker may capture a different set of stack values; the scope joins
        // every worker in its destructor before `scoped_run_closure` returns.
        // The fields are internal and no method detaches a handle, so the
        // captured borrows cannot outlive the enclosing call.
        @direct_init
        public struct ScopedClosureScope {
            internal var threads : [32]*mut std::concurrent.Thread
            internal var count : size_t

            @delete
            func delete(&mut self) {
                var i : size_t = 0
                while(i < count) {
                    var slot = threads[i]
                    unsafe {
                        std::concurrent.join_thread(slot)
                        dealloc slot
                    }
                    i = i + 1
                }
                count = 0
            }
        }

        // Free-function forms are used because a generic method cannot infer
        // the capture witness `C` from a lambda argument yet. They are the only
        // way to add a worker to a `ScopedClosureScope`; the scope fields stay
        // internal and no detach operation exists.
        public func <C> scoped_spawn_closure_in(
            scope : &mut ScopedClosureScope,
            f : %capture<() => void, std::default_function_instance, C>
        ) where C : Send {
            if(scope.count >= 32) {
                unsafe(panic("scoped closure limit exceeded"))
            }
            var data = unsafe(malloc(sizeof(ScopedClosureSpawnData))) as *mut ScopedClosureSpawnData
            if(data == null) {
                unsafe(panic("failed to allocate scoped closure state"))
            }
            unsafe {
                new(data) ScopedClosureSpawnData {
                    f : f
                }
            }
            var t = unsafe(std::concurrent.spawn(scoped_closure_thread_entry, data as *void))
            var slot = unsafe(malloc(sizeof(std::concurrent.Thread))) as *mut std::concurrent.Thread
            if(slot == null) {
                unsafe(panic("failed to allocate scoped thread handle"))
            }
            unsafe { memcpy(slot, &raw t, sizeof(std::concurrent.Thread)) }
            scope.threads[scope.count] = slot
            scope.count = scope.count + 1
        }

        public func <T, C> scoped_spawn_closure_value_in(
            scope : &mut ScopedClosureScope,
            f : %capture<(value : &T) => void, std::default_function_instance, C>,
            value : &T
        ) where C : Send, T : Sync {
            if(scope.count >= 32) {
                unsafe(panic("scoped closure limit exceeded"))
            }
            var data = unsafe(malloc(sizeof(ScopedClosureValueData<T>))) as *mut ScopedClosureValueData<T>
            if(data == null) {
                unsafe(panic("failed to allocate scoped closure state"))
            }
            unsafe {
                new(data) ScopedClosureValueData<T> {
                    f : f,
                    value : value as *T
                }
            }
            var t = unsafe(std::concurrent.spawn(scoped_closure_value_entry<T>, data as *void))
            var slot = unsafe(malloc(sizeof(std::concurrent.Thread))) as *mut std::concurrent.Thread
            if(slot == null) {
                unsafe(panic("failed to allocate scoped thread handle"))
            }
            unsafe { memcpy(slot, &raw t, sizeof(std::concurrent.Thread)) }
            scope.threads[scope.count] = slot
            scope.count = scope.count + 1
        }

        public func <T, C> scoped_spawn_closure_mut_in(
            scope : &mut ScopedClosureScope,
            f : %capture<(value : &mut T) => void, std::default_function_instance, C>,
            value : &mut T
        ) where C : Send, T : Send {
            if(scope.count >= 32) {
                unsafe(panic("scoped closure limit exceeded"))
            }
            var data = unsafe(malloc(sizeof(ScopedClosureMutData<T>))) as *mut ScopedClosureMutData<T>
            if(data == null) {
                unsafe(panic("failed to allocate scoped closure state"))
            }
            unsafe {
                new(data) ScopedClosureMutData<T> {
                    f : f,
                    value : value as *mut T
                }
            }
            var t = unsafe(std::concurrent.spawn(scoped_closure_mut_entry<T>, data as *void))
            var slot = unsafe(malloc(sizeof(std::concurrent.Thread))) as *mut std::concurrent.Thread
            if(slot == null) {
                unsafe(panic("failed to allocate scoped thread handle"))
            }
            unsafe { memcpy(slot, &raw t, sizeof(std::concurrent.Thread)) }
            scope.threads[scope.count] = slot
            scope.count = scope.count + 1
        }

        // Marker forms for a heterogeneous scope. The marker is !Send, so it
        // cannot be submitted to an unscoped thread API; these entries only
        // live as long as the scope's join.
        public func scoped_spawn_closure_in_erased(
            scope : &mut ScopedClosureScope,
            f : std::scoped_send_function<() => void>
        ) {
            if(scope.count >= 32) {
                unsafe(panic("scoped closure limit exceeded"))
            }
            var data = unsafe(malloc(sizeof(ScopedClosureSpawnData))) as *mut ScopedClosureSpawnData
            if(data == null) {
                unsafe(panic("failed to allocate scoped closure state"))
            }
            unsafe {
                new(data) ScopedClosureSpawnData {
                    f : f
                }
            }
            var t = unsafe(std::concurrent.spawn(scoped_closure_thread_entry, data as *void))
            var slot = unsafe(malloc(sizeof(std::concurrent.Thread))) as *mut std::concurrent.Thread
            if(slot == null) {
                unsafe(panic("failed to allocate scoped thread handle"))
            }
            unsafe { memcpy(slot, &raw t, sizeof(std::concurrent.Thread)) }
            scope.threads[scope.count] = slot
            scope.count = scope.count + 1
        }

        public func <T> scoped_spawn_closure_value_in_erased(
            scope : &mut ScopedClosureScope,
            f : std::scoped_send_function<(value : &T) => void>,
            value : &T
        ) where T : Sync {
            if(scope.count >= 32) {
                unsafe(panic("scoped closure limit exceeded"))
            }
            var data = unsafe(malloc(sizeof(ScopedClosureValueData<T>))) as *mut ScopedClosureValueData<T>
            if(data == null) {
                unsafe(panic("failed to allocate scoped closure state"))
            }
            unsafe {
                new(data) ScopedClosureValueData<T> {
                    f : f,
                    value : value as *T
                }
            }
            var t = unsafe(std::concurrent.spawn(scoped_closure_value_entry<T>, data as *void))
            var slot = unsafe(malloc(sizeof(std::concurrent.Thread))) as *mut std::concurrent.Thread
            if(slot == null) {
                unsafe(panic("failed to allocate scoped thread handle"))
            }
            unsafe { memcpy(slot, &raw t, sizeof(std::concurrent.Thread)) }
            scope.threads[scope.count] = slot
            scope.count = scope.count + 1
        }

        public func <T> scoped_spawn_closure_mut_in_erased(
            scope : &mut ScopedClosureScope,
            f : std::scoped_send_function<(value : &mut T) => void>,
            value : &mut T
        ) where T : Send {
            if(scope.count >= 32) {
                unsafe(panic("scoped closure limit exceeded"))
            }
            var data = unsafe(malloc(sizeof(ScopedClosureMutData<T>))) as *mut ScopedClosureMutData<T>
            if(data == null) {
                unsafe(panic("failed to allocate scoped closure state"))
            }
            unsafe {
                new(data) ScopedClosureMutData<T> {
                    f : f,
                    value : value as *mut T
                }
            }
            var t = unsafe(std::concurrent.spawn(scoped_closure_mut_entry<T>, data as *void))
            var slot = unsafe(malloc(sizeof(std::concurrent.Thread))) as *mut std::concurrent.Thread
            if(slot == null) {
                unsafe(panic("failed to allocate scoped thread handle"))
            }
            unsafe { memcpy(slot, &raw t, sizeof(std::concurrent.Thread)) }
            scope.threads[scope.count] = slot
            scope.count = scope.count + 1
        }

        // Scoped execution with a heterogeneous closure scope. `body` runs on
        // the calling thread and receives the only mutable handle to the scope;
        // every worker spawned by the body is joined when the scope is dropped,
        // before this call returns. The body may capture caller storage because
        // it is not moved to a worker.
        public func <B> scoped_run_closure(
            body : %capture<(scope : &mut ScopedClosureScope) => void, std::default_function_instance, B>
        ) {
            var scope = ScopedClosureScope {
                threads : zeroed<[32]*mut std::concurrent.Thread>(),
                count : 0
            }
            body(&mut scope)
        }
    }

}