public namespace std {

public variant Result<T, E> {
    Ok(value : T)
    Err(error : E)

    func is_ok(&self) : bool [no_panic] {
        return self is Result.Ok
    }

    func is_err(&self) : bool [no_panic] {
        return self is Result.Err
    }

    /// Consume the `Result`, returning the `Ok` payload or `None`.
    func ok(self) : std::Option<T> {
        if(self is Result.Ok) {
            var Ok(v) = self else unsafe { unreachable }
            return std::Option.Some<T>(v)
        }
        return std::Option.None<T>()
    }

    /// Consume the `Result`, returning the `Err` payload or `None`.
    func err(self) : std::Option<E> {
        if(self is Result.Err) {
            var Err(e) = self else unsafe { unreachable }
            return std::Option.Some<E>(e)
        }
        return std::Option.None<E>()
    }

    /// Consume the `Result`: `Ok` payload, or `default` (the `Err` payload is
    /// dropped once when `default` is returned; `default` is dropped once when
    /// the payload is returned).
    func unwrap_or(self, default : T) : T {
        if(self is Result.Ok) {
            var Ok(v) = self else unsafe { unreachable }
            return v
        }
        return default
    }

    /// Consume the `Result`: `Ok` payload, or evaluate the fallback. The
    /// callback is dropped once and the unused `Err` payload is dropped once.
    func unwrap_or_else(self, f : std::function<() => T>) : T {
        if(self is Result.Ok) {
            var Ok(v) = self else unsafe { unreachable }
            return v
        }
        var out = f()
        return out
    }

    /// Non-consuming inspection of the `Ok` payload by reference.
    func is_ok_and(&self, predicate : std::function<(value : &T) => bool>) : bool {
        if(self is Result.Ok) {
            var Ok(v) = self else unsafe { unreachable }
            return predicate(&v)
        }
        return false
    }

    /// Non-consuming inspection of the `Err` payload by reference.
    func is_err_and(&self, predicate : std::function<(value : &E) => bool>) : bool {
        if(self is Result.Err) {
            var Err(e) = self else unsafe { unreachable }
            return predicate(&e)
        }
        return false
    }

}


// Type-changing Result combinators take the Result by value and return a new
// Result, so the consumed payload and the unused error/value are each dropped
// exactly once. They are free functions because current Chemical does not
// instantiate method-level generic parameters on generic variants/structs, and
// extension receivers must be references (which cannot move the payload out of
// a Result without an empty sentinel variant). Callers may write explicit type
// arguments (e.g. `std::result_map<T, E, U>(r, f)`). `result_map` and
// `result_map_err` callbacks use std::function (capturing closures work).
// `result_and_then` and `result_or_else` use function-pointer callbacks because
// the current compiler does not monomorphize nested generic returns inside
// std::function callback types; named functions and non-capturing lambdas
// work and capturing closures are rejected cleanly.
public func <T, E, U> result_map(r : Result<T, E>, f : std::function<(value : T) => U>) : Result<U, E> {
    if(r is Result.Ok) {
        var Ok(v) = r else unsafe { unreachable }
        var value = v
        var out = f(value)
        return Result.Ok<U, E>(out)
    }
    var Err(e) = r else unsafe { unreachable }
    var error = e
    return Result.Err<U, E>(error)
}

public func <T, E, F> result_map_err(r : Result<T, E>, f : std::function<(value : E) => F>) : Result<T, F> {
    if(r is Result.Err) {
        var Err(e) = r else unsafe { unreachable }
        var error = e
        var out = f(error)
        return Result.Err<T, F>(out)
    }
    var Ok(v) = r else unsafe { unreachable }
    var value = v
    return Result.Ok<T, F>(value)
}

public func <T, E, U> result_and_then(r : Result<T, E>, f : (value : T) => Result<U, E>) : Result<U, E> {
    if(r is Result.Ok) {
        var Ok(v) = r else unsafe { unreachable }
        var value = v
        var out = f(value)
        return out
    }
    var Err(e) = r else unsafe { unreachable }
    var error = e
    return Result.Err<U, E>(error)
}

public func <T, E, F> result_or_else(r : Result<T, E>, f : (value : E) => Result<T, F>) : Result<T, F> {
    if(r is Result.Err) {
        var Err(e) = r else unsafe { unreachable }
        var error = e
        var out = f(error)
        return out
    }
    var Ok(v) = r else unsafe { unreachable }
    var value = v
    return Result.Ok<T, F>(value)
}

}