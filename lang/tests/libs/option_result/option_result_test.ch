// A1.18 std extras: Option/Result additive combinator ownership and borrow
// tests. Runs in the libs suite on TCC and LLVM.

using namespace std;

@thread_local var or_drops : int = 0;
@thread_local var or_sum : int = 0;
@thread_local var or_cb_drops : int = 0;
@thread_local var or_calls : int = 0;

struct OrPayload {
    var id : int

    @delete
    func delete(&self) {
        unsafe {
            or_drops = or_drops + 1
            or_sum = or_sum + self.id
        }
    }
}

struct OrCapture {
    var id : int

    @delete
    func delete(&self) {
        unsafe {
            or_cb_drops = or_cb_drops + self.id
        }
    }
}

func or_reset() {
    unsafe {
        or_drops = 0
        or_sum = 0
        or_cb_drops = 0
        or_calls = 0
    }
}

func or_inc(x : int) : int {
    return x + 1
}

func or_mark_inc(x : int) : int {
    unsafe { or_calls = or_calls + 1 }
    return x + 10
}

func or_mark_and_some(x : int) : Option<int> {
    unsafe { or_calls = or_calls + 1 }
    return Option.Some<int>(x + 10)
}

func or_mark_payload(x : OrPayload) : OrPayload {
    unsafe { or_calls = or_calls + 1 }
    return x
}

func or_fallback_some() : Option<int> {
    unsafe { or_calls = or_calls + 1 }
    return Option.Some<int>(9)
}

func or_fallback_none() : Option<int> {
    unsafe { or_calls = or_calls + 1 }
    return Option.None<int>()
}

func or_result_and_then_mark(v : int) : Result<int, OrPayload> {
    unsafe { or_calls = or_calls + 1 }
    return Result.Ok<int, OrPayload>(v)
}

func or_result_or_else_mark(e : OrPayload) : Result<int, OrPayload> {
    unsafe { or_calls = or_calls + 1 }
    return Result.Ok<int, OrPayload>(e.id)
}

func or_identity_payload(x : OrPayload) : OrPayload {
    return x
}

@test
public func option_map_and_then_semantics(env : &mut TestEnv) {
    or_reset()

    var o = Option.Some<int>(4)
    var mapped = o.map<int>(or_inc)
    if(!(mapped is Option.Some) || o is Option.Some) {
        env.error("Option.map Some result or receiver reset failed")
        return
    }
    var Some(mv) = mapped else unsafe { unreachable }
    if(mv != 5) {
        env.error("Option.map Some value mismatch")
    }

    var empty = Option.None<int>()
    var none_mapped = empty.map<int>(or_inc)
    if(none_mapped is Option.Some || empty is Option.Some) {
        env.error("Option.map None must stay None")
    }

    var addend = 10
    var o2 = Option.Some<int>(7)
    var captured = o2.map<int>(|addend|(v : int) => {
        return v + addend
    })
    if(captured is Option.None) {
        env.error("Option.map capturing closure failed")
        return
    }
    var Some(cv) = captured else unsafe { unreachable }
    if(cv != 17) {
        env.error("Option.map capturing closure value mismatch")
    }

    var o3 = Option.Some<int>(3)
    var chained = o3.and_then<int>(||(v : int) => {
        return Option.Some<int>(v * 2)
    })
    if(chained is Option.None) {
        env.error("Option.and_then Some->Some failed")
        return
    }
    var Some(chv) = chained else unsafe { unreachable }
    if(chv != 6 || o3 is Option.Some) {
        env.error("Option.and_then Some->Some value/receiver mismatch")
    }

    var o4 = Option.Some<int>(3)
    var chained_none = o4.and_then<int>(||(v : int) => {
        return Option.None<int>()
    })
    if(chained_none is Option.Some) {
        env.error("Option.and_then Some->None must return None")
    }

    unsafe { or_calls = 0 }
    var o5 = Option.None<int>()
    var skipped = o5.and_then<int>(or_mark_and_some)
    if(skipped is Option.Some || unsafe(or_calls) != 0) {
        env.error("Option.and_then None must not invoke callback")
    }

    // Destructor payload moves through map and drops exactly once.
    or_reset()
    {
        var payload_opt = Option.Some<OrPayload>(OrPayload { id : 7 })
        var moved = payload_opt.map<OrPayload>(or_identity_payload)
        if(payload_opt is Option.Some) {
            env.error("Option.map payload receiver not left None")
        }
        if(moved is Option.None) {
            env.error("Option.map payload lost value")
            return
        }
        var Some(out) = moved else unsafe { unreachable }
        if(out.id != 7 || unsafe(or_drops) != 0) {
            env.error("Option.map moved payload dropped early or changed id")
        }
    }
    if(unsafe(or_drops) != 1 || unsafe(or_sum) != 7) {
        env.error("Option.map destructor payload must drop exactly once with id 7")
    }
}

@test
public func option_map_or_and_laziness(env : &mut TestEnv) {
    or_reset()
    {
        var default_payload = OrPayload { id : 2 }
        var some_payload = Option.Some<OrPayload>(OrPayload { id : 5 })
        var out = some_payload.map_or<OrPayload>(default_payload, or_identity_payload)
        if(some_payload is Option.Some || out.id != 5) {
            env.error("Option.map_or Some receiver/value mismatch")
        }
        if(unsafe(or_drops) != 1 || unsafe(or_sum) != 2) {
            env.error("Option.map_or Some must drop unused default exactly once")
        }
    }
    if(unsafe(or_drops) != 2 || unsafe(or_sum) != 7) {
        env.error("Option.map_or Some result payload must drop once")
    }

    or_reset()
    unsafe { or_calls = 0 }
    {
        var none_payload = Option.None<OrPayload>()
        var out = none_payload.map_or<OrPayload>(OrPayload { id : 9 }, or_mark_payload)
        if(out.id != 9 || unsafe(or_calls) != 0) {
            env.error("Option.map_or None must return default without calling mapper")
        }
        if(unsafe(or_drops) != 0) {
            env.error("Option.map_or None must not drop moved default early")
        }
    }
    if(unsafe(or_drops) != 1 || unsafe(or_sum) != 9) {
        env.error("Option.map_or None returned default must drop once")
    }

    or_reset()
    unsafe { or_calls = 0 }
    {
        var unused_fallback_capture = OrCapture { id : 4 }
        var unused_fallback = |unused_fallback_capture|() => {
            unsafe { or_calls = or_calls + 100 }
            return 99
        }
        var some_opt = Option.Some<int>(8)
        var out = some_opt.map_or_else<int>(unused_fallback, ||(v : int) => {
            unsafe { or_calls = or_calls + 1 }
            return v + 1
        })
        if(out != 9 || unsafe(or_calls) != 1) {
            env.error("Option.map_or_else Some laziness/value failed")
        }
        if(unsafe(or_cb_drops) != 4) {
            env.error("Option.map_or_else unused callback capture must drop once")
        }
    }

    or_reset()
    unsafe { or_calls = 0 }
    {
        var unused_map_capture = OrCapture { id : 5 }
        var unused_map = |unused_map_capture|(v : int) => {
            unsafe { or_calls = or_calls + 1000 }
            return v
        }
        var none_opt = Option.None<int>()
        var out = none_opt.map_or_else<int>(||() => {
            unsafe { or_calls = or_calls + 1 }
            return 42
        }, unused_map)
        if(out != 42 || unsafe(or_calls) != 1) {
            env.error("Option.map_or_else None laziness/value failed")
        }
        if(unsafe(or_cb_drops) != 5) {
            env.error("Option.map_or_else unused mapper capture must drop once")
        }
    }
}

@test
public func option_or_or_else_unwrap_else(env : &mut TestEnv) {
    or_reset()
    {
        var left = Option.Some<OrPayload>(OrPayload { id : 3 })
        var right = Option.Some<OrPayload>(OrPayload { id : 4 })
        var picked = left.or(right)
        if(picked is Option.None) {
            env.error("Option.or Some/Some must keep left")
        }
        if(unsafe(or_drops) != 1 || unsafe(or_sum) != 4) {
            env.error("Option.or Some must drop unused other payload once")
        }
        var Some(kept) = picked else unsafe { unreachable }
        if(kept.id != 3) {
            env.error("Option.or kept wrong payload id")
        }
    }
    if(unsafe(or_drops) != 2 || unsafe(or_sum) != 7) {
        env.error("Option.or kept payload must drop once")
    }

    or_reset()
    {
        var left = Option.None<OrPayload>()
        var right = Option.Some<OrPayload>(OrPayload { id : 4 })
        var picked = left.or(right)
        if(picked is Option.None) {
            env.error("Option.or None/Some must yield other")
        }
        var Some(kept) = picked else unsafe { unreachable }
        if(kept.id != 4 || unsafe(or_drops) != 0) {
            env.error("Option.or None moved other payload early")
        }
    }
    if(unsafe(or_drops) != 1 || unsafe(or_sum) != 4) {
        env.error("Option.or None/Some result payload must drop once")
    }

    or_reset()
    unsafe { or_calls = 0 }
    {
        var some = Option.Some<int>(4)
        var picked = some.or_else(or_fallback_some)
        if(picked is Option.None || unsafe(or_calls) != 0) {
            env.error("Option.or_else Some must not invoke fallback")
        }
        var Some(v) = picked else unsafe { unreachable }
        if(v != 4 || some is Option.Some) {
            env.error("Option.or_else Some value/receiver mismatch")
        }
    }

    or_reset()
    unsafe { or_calls = 0 }
    {
        var none = Option.None<int>()
        var picked = none.or_else(or_fallback_some)
        if(picked is Option.None || unsafe(or_calls) != 1) {
            env.error("Option.or_else None must invoke fallback")
        }
        var Some(v) = picked else unsafe { unreachable }
        if(v != 9) {
            env.error("Option.or_else None value mismatch")
        }
    }

    or_reset()
    unsafe { or_calls = 0 }
    {
        var none = Option.None<int>()
        var picked = none.or_else(or_fallback_none)
        if(picked is Option.Some || unsafe(or_calls) != 1) {
            env.error("Option.or_else None->None must invoke fallback")
        }
    }

    or_reset()
    unsafe { or_calls = 0 }
    {
        var unused_capture = OrCapture { id : 8 }
        var cb = |unused_capture|() => {
            unsafe { or_calls = or_calls + 100 }
            return 55
        }
        var some = Option.Some<int>(12)
        var v = some.unwrap_or_else(cb)
        if(v != 12 || unsafe(or_calls) != 0 || unsafe(or_cb_drops) != 8) {
            env.error("Option.unwrap_or_else Some value/laziness/capture drop failed")
        }
    }
    unsafe { or_calls = 0 }
    {
        var none = Option.None<int>()
        var v = none.unwrap_or_else(||() => {
            unsafe { or_calls = or_calls + 1 }
            return 21
        })
        if(v != 21 || unsafe(or_calls) != 1) {
            env.error("Option.unwrap_or_else None fallback failed")
        }
    }

    or_reset()
    {
        var some_payload = Option.Some<OrPayload>(OrPayload { id : 13 })
        var moved = some_payload.unwrap_or_else(||() => {
            return OrPayload { id : 99 }
        })
        if(moved.id != 13 || unsafe(or_drops) != 0) {
            env.error("Option.unwrap_or_else Some payload moved/dropped early")
        }
    }
    if(unsafe(or_drops) != 1 || unsafe(or_sum) != 13) {
        env.error("Option.unwrap_or_else Some payload must drop once")
    }

    or_reset()
    {
        var none_payload = Option.None<OrPayload>()
        var made = none_payload.unwrap_or_else(||() => {
            return OrPayload { id : 14 }
        })
        if(made.id != 14 || unsafe(or_drops) != 0) {
            env.error("Option.unwrap_or_else None fallback payload mismatch")
        }
    }
    if(unsafe(or_drops) != 1 || unsafe(or_sum) != 14) {
        env.error("Option.unwrap_or_else None result payload must drop once")
    }
}

@test
public func option_filter_and_inspection(env : &mut TestEnv) {
    or_reset()
    unsafe { or_calls = 0 }
    {
        var keep_opt = Option.Some<OrPayload>(OrPayload { id : 2 })
        var kept = keep_opt.filter(||(v : &OrPayload) => {
            return v.id == 2
        })
        if(keep_opt is Option.Some || kept is Option.None) {
            env.error("Option.filter keep receiver/result mismatch")
        }
        var Some(out) = kept else unsafe { unreachable }
        if(out.id != 2 || unsafe(or_drops) != 0) {
            env.error("Option.filter keep payload dropped early")
        }
    }
    if(unsafe(or_drops) != 1 || unsafe(or_sum) != 2) {
        env.error("Option.filter kept payload must drop once")
    }

    or_reset()
    {
        var drop_opt = Option.Some<OrPayload>(OrPayload { id : 3 })
        var rejected = drop_opt.filter(||(v : &OrPayload) => {
            return v.id == 999
        })
        if(drop_opt is Option.Some || rejected is Option.Some) {
            env.error("Option.filter reject receiver/result mismatch")
        }
        if(unsafe(or_drops) != 1 || unsafe(or_sum) != 3) {
            env.error("Option.filter rejected payload must drop once")
        }
    }

    or_reset()
    unsafe { or_calls = 0 }
    {
        var none = Option.None<int>()
        var filtered = none.filter(||(v : &int) => {
            unsafe { or_calls = or_calls + 1 }
            return true
        })
        if(filtered is Option.Some || unsafe(or_calls) != 0) {
            env.error("Option.filter None must not invoke predicate")
        }
    }

    or_reset()
    {
        var inspected = Option.Some<OrPayload>(OrPayload { id : 4 })
        if(!inspected.is_some_and(||(v : &OrPayload) => { return v.id == 4 })) {
            env.error("Option.is_some_and true failed")
        }
        if(inspected.is_some_and(||(v : &OrPayload) => { return v.id == 5 })) {
            env.error("Option.is_some_and false failed")
        }
        if(inspected is Option.None || unsafe(or_drops) != 0) {
            env.error("Option.is_some_and must be non-consuming")
        }
        if(!inspected.is_none_or(||(v : &OrPayload) => { return v.id == 4 })) {
            env.error("Option.is_none_or Some predicate true failed")
        }
        if(inspected.is_none_or(||(v : &OrPayload) => { return v.id == 5 })) {
            env.error("Option.is_none_or Some predicate false failed")
        }
        if(inspected is Option.None || unsafe(or_drops) != 0) {
            env.error("Option.is_none_or must be non-consuming")
        }
    }
    if(unsafe(or_drops) != 1 || unsafe(or_sum) != 4) {
        env.error("Option inspection payload must drop once at scope end")
    }

    or_reset()
    unsafe { or_calls = 0 }
    {
        var none = Option.None<int>()
        if(none.is_some_and(||(v : &int) => {
            unsafe { or_calls = or_calls + 1 }
            return true
        })) {
            env.error("Option.is_some_and None must return false")
        }
        if(!none.is_none_or(||(v : &int) => {
            unsafe { or_calls = or_calls + 1 }
            return false
        })) {
            env.error("Option.is_none_or None must return true")
        }
        if(unsafe(or_calls) != 0) {
            env.error("Option inspection predicates must not run on None")
        }
    }

    var x = 17
    var ref_opt = Option.Some<&int>(&x)
    var ref_mapped = ref_opt.map<int>(||(v : &int) => {
        return *v + 1
    })
    if(ref_opt is Option.Some || ref_mapped is Option.None) {
        env.error("Option<&T>.map receiver/result mismatch")
        return
    }
    var Some(ref_value) = ref_mapped else unsafe { unreachable }
    if(ref_value != 18) {
        env.error("Option<&T>.map value mismatch")
    }
}

@test
public func option_ok_or_and_zip(env : &mut TestEnv) {
    or_reset()
    {
        var present = Option.Some<OrPayload>(OrPayload { id : 2 })
        var res = present.ok_or<OrPayload>(OrPayload { id : 9 })
        if(present is Option.Some || !(res is Result.Ok)) {
            env.error("Option.ok_or Some result/receiver mismatch")
            return
        }
        if(unsafe(or_drops) != 1 || unsafe(or_sum) != 9) {
            env.error("Option.ok_or Some must drop unused error once")
        }
        var Ok(okv) = res else unsafe { unreachable }
        if(okv.id != 2 || unsafe(or_drops) != 1) {
            env.error("Option.ok_or Some payload mismatch or early drop")
        }
    }
    if(unsafe(or_drops) != 2 || unsafe(or_sum) != 11) {
        env.error("Option.ok_or Some payload must drop once")
    }

    or_reset()
    {
        var empty = Option.None<OrPayload>()
        var res = empty.ok_or<OrPayload>(OrPayload { id : 4 })
        if(!(res is Result.Err)) {
            env.error("Option.ok_or None must return Err")
            return
        }
        var Err(errv) = res else unsafe { unreachable }
        if(errv.id != 4 || unsafe(or_drops) != 0) {
            env.error("Option.ok_or None error payload moved/dropped early")
        }
    }
    if(unsafe(or_drops) != 1 || unsafe(or_sum) != 4) {
        env.error("Option.ok_or None error must drop once")
    }

    or_reset()
    {
        var present = Option.Some<int>(6)
        var unused_error_capture = OrCapture { id : 3 }
        var lazy_err = |unused_error_capture|() => {
            return OrPayload { id : 88 }
        }
        var res = present.ok_or_else<OrPayload>(lazy_err)
        if(!(res is Result.Ok) || unsafe(or_cb_drops) != 3) {
            env.error("Option.ok_or_else Some must drop unused error callback once")
            return
        }
    }

    or_reset()
    {
        var empty = Option.None<OrPayload>()
        var used_error_capture = OrCapture { id : 5 }
        var lazy_err = |used_error_capture|() => {
            return OrPayload { id : 11 }
        }
        var res = empty.ok_or_else<OrPayload>(lazy_err)
        if(!(res is Result.Err)) {
            env.error("Option.ok_or_else None must return Err")
            return
        }
        if(unsafe(or_cb_drops) != 5 || unsafe(or_drops) != 0) {
            env.error("Option.ok_or_else None callback drop or early error drop mismatch")
        }
        var Err(errv) = res else unsafe { unreachable }
        if(errv.id != 11) {
            env.error("Option.ok_or_else None error value mismatch")
        }
    }
    if(unsafe(or_drops) != 1 || unsafe(or_sum) != 11) {
        env.error("Option.ok_or_else None error payload must drop once")
    }

    or_reset()
    {
        var left = Option.Some<OrPayload>(OrPayload { id : 1 })
        var right = Option.Some<OrPayload>(OrPayload { id : 2 })
        var both = left.zip<OrPayload>(right)
        if(left is Option.Some || both is Option.None) {
            env.error("Option.zip Some/Some receiver/result mismatch")
            return
        }
        var Some(paired) = both else unsafe { unreachable }
        if(paired.first.id != 1 || paired.second.id != 2 || unsafe(or_drops) != 0) {
            env.error("Option.zip pair values or early drop mismatch")
        }
    }
    if(unsafe(or_drops) != 2 || unsafe(or_sum) != 3) {
        env.error("Option.zip Some/Some pair payloads must drop once")
    }

    or_reset()
    {
        var left = Option.Some<OrPayload>(OrPayload { id : 6 })
        var right = Option.None<OrPayload>()
        var none = left.zip<OrPayload>(right)
        if(left is Option.Some || none is Option.Some) {
            env.error("Option.zip Some/None mismatch")
        }
        if(unsafe(or_drops) != 1 || unsafe(or_sum) != 6) {
            env.error("Option.zip Some/None must drop present payload once")
        }
    }

    or_reset()
    {
        var left = Option.None<OrPayload>()
        var right = Option.Some<OrPayload>(OrPayload { id : 7 })
        var none = left.zip<OrPayload>(right)
        if(none is Option.Some) {
            env.error("Option.zip None/Some must return None")
        }
        if(unsafe(or_drops) != 1 || unsafe(or_sum) != 7) {
            env.error("Option.zip None/Some must drop present other payload once")
        }
    }
}

@test
public func result_methods_ownership(env : &mut TestEnv) {
    or_reset()
    {
        var ok_res = Result.Ok<OrPayload, OrPayload>(OrPayload { id : 1 })
        var o = ok_res.ok()
        if(o is Option.None) {
            env.error("Result.ok Ok branch returned None")
            return
        }
        var Some(okv) = o else unsafe { unreachable }
        if(okv.id != 1 || unsafe(or_drops) != 0) {
            env.error("Result.ok moved payload dropped early")
        }
    }
    if(unsafe(or_drops) != 1 || unsafe(or_sum) != 1) {
        env.error("Result.ok Ok payload must drop once")
    }

    or_reset()
    {
        var err_res = Result.Err<OrPayload, OrPayload>(OrPayload { id : 2 })
        var o = err_res.ok()
        if(o is Option.Some || unsafe(or_drops) != 1 || unsafe(or_sum) != 2) {
            env.error("Result.ok Err branch must drop error once and return None")
        }
    }

    or_reset()
    {
        var err_res = Result.Err<OrPayload, OrPayload>(OrPayload { id : 3 })
        var o = err_res.err()
        if(o is Option.None) {
            env.error("Result.err Err branch returned None")
            return
        }
        var Some(ev) = o else unsafe { unreachable }
        if(ev.id != 3 || unsafe(or_drops) != 0) {
            env.error("Result.err moved error payload dropped early")
        }
    }
    if(unsafe(or_drops) != 1 || unsafe(or_sum) != 3) {
        env.error("Result.err Err payload must drop once")
    }

    or_reset()
    {
        var ok_res = Result.Ok<OrPayload, OrPayload>(OrPayload { id : 4 })
        var o = ok_res.err()
        if(o is Option.Some || unsafe(or_drops) != 1 || unsafe(or_sum) != 4) {
            env.error("Result.err Ok branch must drop Ok payload once and return None")
        }
    }

    or_reset()
    {
        var ok_res = Result.Ok<OrPayload, OrPayload>(OrPayload { id : 5 })
        var u = ok_res.unwrap_or(OrPayload { id : 6 })
        if(u.id != 5 || unsafe(or_drops) != 1 || unsafe(or_sum) != 6) {
            env.error("Result.unwrap_or Ok must drop unused default once")
        }
    }
    if(unsafe(or_drops) != 2 || unsafe(or_sum) != 11) {
        env.error("Result.unwrap_or Ok payload must drop once")
    }

    or_reset()
    {
        var err_res = Result.Err<OrPayload, OrPayload>(OrPayload { id : 7 })
        var u = err_res.unwrap_or(OrPayload { id : 8 })
        if(u.id != 8 || unsafe(or_drops) != 1 || unsafe(or_sum) != 7) {
            env.error("Result.unwrap_or Err must drop error once and return default")
        }
    }
    if(unsafe(or_drops) != 2 || unsafe(or_sum) != 15) {
        env.error("Result.unwrap_or Err returned default must drop once")
    }

    or_reset()
    {
        var ok_res = Result.Ok<OrPayload, OrPayload>(OrPayload { id : 9 })
        var unused_capture = OrCapture { id : 2 }
        var unused_cb = |unused_capture|() => {
            return OrPayload { id : 100 }
        }
        var u = ok_res.unwrap_or_else(unused_cb)
        if(u.id != 9 || unsafe(or_cb_drops) != 2 || unsafe(or_drops) != 0) {
            env.error("Result.unwrap_or_else Ok callback drop or payload mismatch")
        }
    }
    if(unsafe(or_drops) != 1 || unsafe(or_sum) != 9) {
        env.error("Result.unwrap_or_else Ok payload must drop once")
    }

    or_reset()
    {
        var err_res = Result.Err<OrPayload, OrPayload>(OrPayload { id : 10 })
        var used_capture = OrCapture { id : 3 }
        var used_cb = |used_capture|() => {
            return OrPayload { id : 11 }
        }
        var u = err_res.unwrap_or_else(used_cb)
        if(u.id != 11 || unsafe(or_cb_drops) != 3 || unsafe(or_drops) != 1 || unsafe(or_sum) != 10) {
            env.error("Result.unwrap_or_else Err error drop/callback mismatch")
        }
    }
    if(unsafe(or_drops) != 2 || unsafe(or_sum) != 21) {
        env.error("Result.unwrap_or_else Err returned payload must drop once")
    }
}

@test
public func result_inspection_and_free_map(env : &mut TestEnv) {
    or_reset()
    unsafe { or_calls = 0 }
    {
        var ok_res = Result.Ok<OrPayload, OrPayload>(OrPayload { id : 4 })
        if(!ok_res.is_ok_and(||(v : &OrPayload) => { return v.id == 4 })) {
            env.error("Result.is_ok_and true failed")
        }
        if(ok_res.is_ok_and(||(v : &OrPayload) => { return v.id == 5 })) {
            env.error("Result.is_ok_and false failed")
        }
        if(ok_res.is_err_and(||(e : &OrPayload) => {
            unsafe { or_calls = or_calls + 1 }
            return true
        })) {
            env.error("Result.is_err_and on Ok must be false")
        }
        if(ok_res is Result.Err || unsafe(or_drops) != 0 || unsafe(or_calls) != 0) {
            env.error("Result.is_ok_and must not consume Ok payload")
        }
    }
    if(unsafe(or_drops) != 1 || unsafe(or_sum) != 4) {
        env.error("Result inspection Ok payload must drop once at scope end")
    }

    or_reset()
    unsafe { or_calls = 0 }
    {
        var err_res = Result.Err<OrPayload, OrPayload>(OrPayload { id : 5 })
        if(err_res.is_ok_and(||(v : &OrPayload) => {
            unsafe { or_calls = or_calls + 1 }
            return true
        })) {
            env.error("Result.is_ok_and on Err must be false")
        }
        if(!err_res.is_err_and(||(e : &OrPayload) => { return e.id == 5 })) {
            env.error("Result.is_err_and true failed")
        }
        if(err_res.is_ok_and(||(v : &OrPayload) => { return true })) {
            env.error("Result.is_ok_and on Err was true")
        }
        if(unsafe(or_drops) != 0 || unsafe(or_calls) != 0) {
            env.error("Result inspection Err must not consume payload or run wrong predicate")
        }
    }
    if(unsafe(or_drops) != 1 || unsafe(or_sum) != 5) {
        env.error("Result inspection Err payload must drop once at scope end")
    }

    or_reset()
    {
        var ok_res = Result.Ok<int, OrPayload>(5)
        var mapped = result_map<int, OrPayload, OrPayload>(ok_res, ||(v : int) => {
            return OrPayload { id : v + 10 }
        })
        if(!(mapped is Result.Ok)) {
            env.error("result_map Ok returned Err")
            return
        }
        var Ok(out) = mapped else unsafe { unreachable }
        if(out.id != 15 || unsafe(or_drops) != 0) {
            env.error("result_map Ok transformed payload mismatch or early drop")
        }
    }
    if(unsafe(or_drops) != 1 || unsafe(or_sum) != 15) {
        env.error("result_map Ok result payload must drop once")
    }

    or_reset()
    {
        var err_res = Result.Err<int, OrPayload>(OrPayload { id : 6 })
        var unused_capture = OrCapture { id : 2 }
        var unused_cb = |unused_capture|(v : int) => {
            return OrPayload { id : v }
        }
        var mapped = result_map<int, OrPayload, OrPayload>(err_res, unused_cb)
        if(!(mapped is Result.Err)) {
            env.error("result_map Err must preserve Err")
            return
        }
        if(unsafe(or_cb_drops) != 2 || unsafe(or_drops) != 0) {
            env.error("result_map Err unused callback drop or early error drop mismatch")
        }
        var Err(errv) = mapped else unsafe { unreachable }
        if(errv.id != 6) {
            env.error("result_map Err error payload changed")
        }
    }
    if(unsafe(or_drops) != 1 || unsafe(or_sum) != 6) {
        env.error("result_map Err preserved error must drop once")
    }

    or_reset()
    {
        var ok_res = Result.Ok<OrPayload, OrPayload>(OrPayload { id : 2 })
        var mapped = result_map<OrPayload, OrPayload, int>(ok_res, ||(v : OrPayload) => {
            return v.id * 3
        })
        if(!(mapped is Result.Ok)) {
            env.error("result_map destructor Ok returned Err")
            return
        }
        if(unsafe(or_drops) != 1 || unsafe(or_sum) != 2) {
            env.error("result_map destructor Ok must consume/drop input payload once")
        }
        var Ok(v) = mapped else unsafe { unreachable }
        if(v != 6) {
            env.error("result_map destructor Ok value mismatch")
        }
    }

    or_reset()
    {
        var err_res = Result.Err<int, OrPayload>(OrPayload { id : 4 })
        var mapped = result_map_err<int, OrPayload, OrPayload>(err_res, ||(e : OrPayload) => {
            return OrPayload { id : e.id + 1 }
        })
        if(!(mapped is Result.Err)) {
            env.error("result_map_err Err returned Ok")
            return
        }
        if(unsafe(or_drops) != 1 || unsafe(or_sum) != 4) {
            env.error("result_map_err Err must consume/drop input error once")
        }
        var Err(out) = mapped else unsafe { unreachable }
        if(out.id != 5) {
            env.error("result_map_err Err transformed value mismatch")
        }
    }
    if(unsafe(or_drops) != 2 || unsafe(or_sum) != 9) {
        env.error("result_map_err Err result payload must drop once")
    }

    or_reset()
    {
        var ok_res = Result.Ok<OrPayload, OrPayload>(OrPayload { id : 6 })
        var unused_capture = OrCapture { id : 4 }
        var unused_cb = |unused_capture|(e : OrPayload) => {
            return e.id
        }
        var mapped = result_map_err<OrPayload, OrPayload, int>(ok_res, unused_cb)
        if(!(mapped is Result.Ok)) {
            env.error("result_map_err Ok must preserve Ok")
            return
        }
        if(unsafe(or_cb_drops) != 4 || unsafe(or_drops) != 0) {
            env.error("result_map_err Ok unused callback drop or early payload drop mismatch")
        }
        var Ok(v) = mapped else unsafe { unreachable }
        if(v.id != 6) {
            env.error("result_map_err Ok payload value mismatch")
        }
    }
    if(unsafe(or_drops) != 1 || unsafe(or_sum) != 6) {
        env.error("result_map_err Ok preserved payload must drop once")
    }
}

@test
public func result_and_then_or_else_and_nested(env : &mut TestEnv) {
    or_reset()
    {
        var ok_res = Result.Ok<int, OrPayload>(3)
        var chained = result_and_then<int, OrPayload, OrPayload>(ok_res, ||(v : int) => {
            return Result.Ok<OrPayload, OrPayload>(OrPayload { id : v + 7 })
        })
        if(!(chained is Result.Ok)) {
            env.error("result_and_then Ok->Ok failed")
            return
        }
        var Ok(out) = chained else unsafe { unreachable }
        if(out.id != 10 || unsafe(or_drops) != 0) {
            env.error("result_and_then Ok->Ok payload mismatch/early drop")
        }
    }
    if(unsafe(or_drops) != 1 || unsafe(or_sum) != 10) {
        env.error("result_and_then Ok->Ok result payload must drop once")
    }

    or_reset()
    {
        var ok_res = Result.Ok<int, OrPayload>(4)
        var chained = result_and_then<int, OrPayload, int>(ok_res, ||(v : int) => {
            return Result.Err<int, OrPayload>(OrPayload { id : v })
        })
        if(!(chained is Result.Err)) {
            env.error("result_and_then Ok->Err must return Err")
            return
        }
        var Err(errv) = chained else unsafe { unreachable }
        if(errv.id != 4 || unsafe(or_drops) != 0) {
            env.error("result_and_then Ok->Err error mismatch/early drop")
        }
    }
    if(unsafe(or_drops) != 1 || unsafe(or_sum) != 4) {
        env.error("result_and_then Ok->Err error must drop once")
    }

    or_reset()
    unsafe { or_calls = 0 }
    {
        var err_res = Result.Err<int, OrPayload>(OrPayload { id : 5 })
        var chained = result_and_then<int, OrPayload, int>(err_res, or_result_and_then_mark)
        if(!(chained is Result.Err) || unsafe(or_calls) != 0 || unsafe(or_drops) != 0) {
            env.error("result_and_then Err preservation/callback-not-called mismatch")
            return
        }
        var Err(errv) = chained else unsafe { unreachable }
        if(errv.id != 5) {
            env.error("result_and_then Err error value mismatch")
        }
    }
    if(unsafe(or_drops) != 1 || unsafe(or_sum) != 5) {
        env.error("result_and_then Err payload must drop once")
    }

    or_reset()
    {
        var err_res = Result.Err<int, OrPayload>(OrPayload { id : 6 })
        var recovered = result_or_else<int, OrPayload, OrPayload>(err_res, ||(e : OrPayload) => {
            return Result.Ok<int, OrPayload>(e.id * 2)
        })
        if(!(recovered is Result.Ok)) {
            env.error("result_or_else Err recovered Ok")
            return
        }
        if(unsafe(or_drops) != 1 || unsafe(or_sum) != 6) {
            env.error("result_or_else Err must consume/drop input error once")
        }
        var Ok(v) = recovered else unsafe { unreachable }
        if(v != 12) {
            env.error("result_or_else Err recovered value mismatch")
        }
    }

    or_reset()
    unsafe { or_calls = 0 }
    {
        var ok_res = Result.Ok<int, OrPayload>(8)
        var preserved = result_or_else<int, OrPayload, OrPayload>(ok_res, or_result_or_else_mark)
        if(!(preserved is Result.Ok) || unsafe(or_calls) != 0) {
            env.error("result_or_else Ok preservation/callback-not-called mismatch")
            return
        }
        var Ok(v) = preserved else unsafe { unreachable }
        if(v != 8) {
            env.error("result_or_else Ok preserved value mismatch")
        }
    }

    or_reset()
    {
        var err_res = Result.Err<int, OrPayload>(OrPayload { id : 9 })
        var recovered_err = result_or_else<int, OrPayload, OrPayload>(err_res, ||(e : OrPayload) => {
            return Result.Err<int, OrPayload>(OrPayload { id : e.id + 1 })
        })
        if(!(recovered_err is Result.Err)) {
            env.error("result_or_else Err->Err failed")
            return
        }
        if(unsafe(or_drops) != 1 || unsafe(or_sum) != 9) {
            env.error("result_or_else Err->Err input error must drop once")
        }
        var Err(errv) = recovered_err else unsafe { unreachable }
        if(errv.id != 10) {
            env.error("result_or_else Err->Err new error mismatch")
        }
    }
    if(unsafe(or_drops) != 2 || unsafe(or_sum) != 19) {
        env.error("result_or_else Err->Err output error must drop once")
    }

    // Nested Option<Result<...>> drops the whole aggregate exactly once.
    or_reset()
    {
        var nested = Option.Some<Result<OrPayload, int>>(Result.Ok<OrPayload, int>(OrPayload { id : 21 }))
        var mapped = nested.map<Result<int, int>>(||(r : Result<OrPayload, int>) => {
            return result_map<OrPayload, int, int>(r, ||(v : OrPayload) => {
                return v.id + 1
            })
        })
        if(nested is Option.Some || mapped is Option.None) {
            env.error("nested Option<Result> map receiver/result mismatch")
            return
        }
        if(unsafe(or_drops) != 1 || unsafe(or_sum) != 21) {
            env.error("nested Option<Result> payload must drop once after map")
        }
    }
}

// B-18 regression: a lambda parameter whose type is a moved destructor-bearing
// aggregate must be materialized like an ordinary by-value aggregate parameter
// (the hidden ABI argument is a pointer, the bound place holds the value).
@test
public func option_result_lambda_moved_payload_params(env : &mut TestEnv) {
    or_reset()
    {
        var o = Option.Some<OrPayload>(OrPayload { id : 7 })
        var m = o.map<OrPayload>(||(x : OrPayload) => {
            return x
        })
        if(o is Option.Some || m is Option.None) {
            env.error("Option.map lambda identity receiver/result mismatch")
            return
        }
        var Some(v) = m else unsafe { unreachable }
        if(v.id != 7 || unsafe(or_drops) != 0 || unsafe(or_sum) != 0) {
            env.error("Option.map lambda identity payload/drop mismatch")
        }
    }
    if(unsafe(or_drops) != 1 || unsafe(or_sum) != 7) {
        env.error("Option.map lambda identity payload must drop once")
    }

    // Named identity control alongside the lambda shape.
    or_reset()
    {
        var o = Option.Some<OrPayload>(OrPayload { id : 5 })
        var m = o.map<OrPayload>(or_identity_payload)
        var Some(v) = m else unsafe { unreachable }
        if(v.id != 5 || o is Option.Some) {
            env.error("Option.map named identity control mismatch")
        }
    }
    if(unsafe(or_drops) != 1 || unsafe(or_sum) != 5) {
        env.error("Option.map named identity payload must drop once")
    }

    // Capturing lambda materializer with the same moved aggregate parameter.
    or_reset()
    {
        var bump = 0
        var o = Option.Some<OrPayload>(OrPayload { id : 9 })
        var m = o.map<OrPayload>(|bump|(x : OrPayload) => {
            return OrPayload { id : x.id + bump }
        })
        if(m is Option.None) {
            env.error("Option.map capturing lambda aggregate param failed")
            return
        }
        var Some(v) = m else unsafe { unreachable }
        // The capturing callback constructs a new payload, so the moved input
        // is consumed/dropped once during the call while the result stays live.
        if(v.id != 9 || unsafe(or_drops) != 1 || unsafe(or_sum) != 9) {
            env.error("Option.map capturing lambda payload mismatch")
        }
    }
    if(unsafe(or_drops) != 2 || unsafe(or_sum) != 18) {
        env.error("Option.map capturing lambda payload/result must each drop once")
    }

    or_reset()
    {
        var err_res = Result.Err<int, OrPayload>(OrPayload { id : 11 })
        var out = result_or_else<int, OrPayload, OrPayload>(err_res, ||(e : OrPayload) => {
            return Result.Err<int, OrPayload>(e)
        })
        if(!(out is Result.Err)) {
            env.error("result_or_else lambda identity must stay Err")
            return
        }
        var Err(e2) = out else unsafe { unreachable }
        if(e2.id != 11 || unsafe(or_drops) != 0) {
            env.error("result_or_else lambda identity payload mismatch")
        }
    }
    if(unsafe(or_drops) != 1 || unsafe(or_sum) != 11) {
        env.error("result_or_else lambda identity payload must drop once")
    }

    // Ok receiver: callback must not run, value preserved.
    or_reset()
    {
        var ok_res = Result.Ok<int, OrPayload>(42)
        var out = result_or_else<int, OrPayload, OrPayload>(ok_res, ||(e : OrPayload) => {
            return Result.Err<int, OrPayload>(e)
        })
        var Ok(v) = out else unsafe { unreachable }
        if(v != 42 || unsafe(or_drops) != 0) {
            env.error("result_or_else lambda Ok receiver mismatch")
        }
    }
}
