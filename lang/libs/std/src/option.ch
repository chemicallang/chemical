public namespace std {

public variant Option<T> {
    Some(value : T)
    None()

    func is_some(&self) : bool [no_panic] {
        return self is Option.Some
    }

    func is_none(&self) : bool [no_panic] {
        return self is Option.None
    }

    /// The payload, or `default` when empty. Moves the payload out, leaving
    /// the option empty (no `Clone` bound).
    func unwrap_or(&mut self, default : T) : T {
        if(self is Option.None) { return default }
        return self.take_unchecked()
    }

    func take_or_none(&mut self) : Option<T> {
        return take()
    }

    // Safe extraction: `None` remains `None` instead of panicking.
    func take(&mut self) : Option<T> {
        if(self is Option.None) {
            return Option.None<T>()
        }
        var value = self.take_unchecked()
        return Option.Some<T>(value)
    }

    // Explicit panicking form for callers that already checked `is_some`.
    func take_unchecked(&mut self) : T {
        if(self is Option.None) {
            unsafe(panic("cannot take on a option that's none"))
        }
        var Some(value) = self else unsafe { unreachable }
        var temp : T
        unsafe {
            memcpy(&raw mut temp, &raw value, sizeof(T))
            // initialize without destruction
            new(&raw self) Option.None<T>()
            return temp;
        }
    }

}

impl<T : core::ops::Clone> core::ops::Clone for Option<T> {
    public func clone(&self) : Option<T> {
        if(self is Option.Some) {
            var Some(value) = self else unsafe { unreachable }
            // TODO: remove the pointer cast when generic method dispatch can
            // call `value.clone()` directly on a variant pattern payload.
            return Option.Some<T>(unsafe(((&raw mut value) as *mut T).clone()))
        }
        return Option.None<T>()
    }
}


/// Internal helper for the additive Option combinators: move the payload into a
/// local and reset the receiver to `None` without using `&raw` on a reference
/// payload. Public + retained only because current Chemical requires retained
/// public callees inside public generic bodies; callers must check `is_some`
/// first (the combinators below do).
@retained public func <T> __option_move_out(opt : &mut Option<T>) : T {
    if(opt is Option.None) {
        unsafe(panic("cannot move out of a none option"))
    }
    var Some(value) = opt else unsafe { unreachable }
    var out = value
    unsafe {
        new(&raw opt) Option.None<T>()
    }
    return out
}

// Additive Option combinators. Type-changing forms are generic extension
// functions because current Chemical does not instantiate method-level generic
// parameters declared inside a generic variant; keeping every new combinator as
// an extension also avoids nested generic callback types in variant method
// signatures. Receivers use `&mut Option<T>` (same convention as existing
// Option methods): a present payload is moved out and the receiver is left
// `None`; `None` stays `None`. Callbacks use `std::function` so both function
// pointers and capturing closures work; each callback value is dropped exactly
// once (called or unused).
public func <U, T> (opt : &mut Option<T>) map(f : std::function<(value : T) => U>) : Option<U> {
    if(opt is Option.None) {
        return Option.None<U>()
    }
    var value = __option_move_out(opt)
    var out = f(value)
    return Option.Some<U>(out)
}

/// Apply `f` to the payload or return `default`. On `Some`, `default` is
/// dropped once; on `None`, it is moved into the result.
public func <U, T> (opt : &mut Option<T>) map_or(default : U, f : std::function<(value : T) => U>) : U {
    if(opt is Option.None) {
        return default
    }
    var value = __option_move_out(opt)
    var out = f(value)
    return out
}

/// Lazy `map_or`: exactly one of `fallback` (on `None`) or `f` (on `Some`) is
/// called; the unused callback is dropped once.
public func <U, T> (opt : &mut Option<T>) map_or_else(fallback : std::function<() => U>, f : std::function<(value : T) => U>) : U {
    if(opt is Option.None) {
        var out = fallback()
        return out
    }
    var value = __option_move_out(opt)
    var out = f(value)
    return out
}

/// Chain a fallible transform; on `None` the callback is not called. Uses a
/// function-pointer callback because nested generic returns in std::function
/// are not monomorphized by the current compiler (named functions and
/// non-capturing lambdas work; capturing closures are rejected cleanly).
public func <U, T> (opt : &mut Option<T>) and_then(f : (value : T) => Option<U>) : Option<U> {
    if(opt is Option.None) {
        return Option.None<U>()
    }
    var value = __option_move_out(opt)
    var out = f(value)
    return out
}

/// Consume the payload or return `other`. When `Some`, `other` is dropped
/// once; when `None`, `other` is moved into the result without dropping.
public func <T> (opt : &mut Option<T>) or(other : Option<T>) : Option<T> {
    if(opt is Option.None) {
        return other
    }
    var value = __option_move_out(opt)
    return Option.Some<T>(value)
}

/// Consume the payload or evaluate the alternative callback. The callback is
/// not called when the receiver is `Some`. Uses a function-pointer callback
/// (see `and_then` for the current nested-generic callback limitation).
public func <T> (opt : &mut Option<T>) or_else(other : () => Option<T>) : Option<T> {
    if(opt is Option.None) {
        var out = other()
        return out
    }
    var value = __option_move_out(opt)
    return Option.Some<T>(value)
}

/// Consume the payload or evaluate the default callback. The callback is
/// dropped exactly once, unused when the receiver is `Some`.
public func <T> (opt : &mut Option<T>) unwrap_or_else(f : std::function<() => T>) : T {
    if(opt is Option.None) {
        var out = f()
        return out
    }
    return __option_move_out(opt)
}

/// Keep `Some(value)` only when the borrowed predicate returns true. The
/// payload is moved out and dropped once on rejection; the receiver is left
/// `None` on either branch.
public func <T> (opt : &mut Option<T>) filter(predicate : std::function<(value : &T) => bool>) : Option<T> {
    if(opt is Option.None) {
        return Option.None<T>()
    }
    var value = __option_move_out(opt)
    var keep = predicate(&value)
    if(keep) {
        return Option.Some<T>(value)
    }
    return Option.None<T>()
}

/// Non-consuming inspection: `false` for `None`, otherwise borrows the
/// payload for the predicate without moving or dropping it.
public func <T> (opt : &Option<T>) is_some_and(predicate : std::function<(value : &T) => bool>) : bool {
    if(opt is Option.Some) {
        var Some(value) = opt else unsafe { unreachable }
        return predicate(&value)
    }
    return false
}

/// Non-consuming inspection: `true` for `None`, otherwise borrows the
/// payload for the predicate without moving or dropping it.
public func <T> (opt : &Option<T>) is_none_or(predicate : std::function<(value : &T) => bool>) : bool {
    if(opt is Option.None) {
        return true
    }
    var Some(value) = opt else unsafe { unreachable }
    return predicate(&value)
}

/// Convert to `Result<T, E>` with `error` on `None`; on `Some`, `error` is
/// dropped once and the payload moves into `Ok`.
public func <E, T> (opt : &mut Option<T>) ok_or(error : E) : Result<T, E> {
    if(opt is Option.None) {
        return Result.Err<T, E>(error)
    }
    var value = __option_move_out(opt)
    return Result.Ok<T, E>(value)
}

/// Lazy `ok_or`: `err` is called only on `None`; otherwise it is dropped
/// unused once.
public func <E, T> (opt : &mut Option<T>) ok_or_else(err : std::function<() => E>) : Result<T, E> {
    if(opt is Option.None) {
        var error = err()
        return Result.Err<T, E>(error)
    }
    var value = __option_move_out(opt)
    return Result.Ok<T, E>(value)
}

/// Combine two options into a pair when both are `Some`. The receiver is
/// always left `None`; every present payload is moved into the pair or dropped
/// exactly once.
public func <U, T> (opt : &mut Option<T>) zip(other : Option<U>) : Option<pair<T, U>> {
    if(opt is Option.None) {
        return Option.None<pair<T, U>>()
    }
    var first = __option_move_out(opt)
    if(other is Option.None) {
        return Option.None<pair<T, U>>()
    }
    var Some(second) = other else unsafe { unreachable }
    var paired = pair<T, U> { first : first, second : second }
    return Option.Some<pair<T, U>>(paired)
}

}