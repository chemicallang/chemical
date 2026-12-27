// Copyright (c) Chemical Language Foundation 2026.

public namespace std {

/**
 * Runs `callback` synchronously with a borrowed mutable view of `state`, then
 * returns `state`. The callback is not retained past the call; the returned
 * reference is tied to `state` by `@returns_scope(state)`.
 *
 * A1.27 audited wrapper: the raw pointer exists only inside this call and is
 * never stored or returned. The public signature has no raw pointers.
 */
@trusted_wrapper
@returns_scope(state)
@noescape(callback)
public func <T> with_borrowed_mut(
    state : &mut T,
    callback : (view : &mut T) => void
) : &mut T {
    unsafe {
        raw_invoke_mut<T>(state as *mut T, callback)
    }
    return state
}

/**
 * Internal audit-listed helper for `with_borrowed_mut`. The raw pointer is
 * valid only for the duration of the synchronous callback invocation and is
 * never retained; both parameters are classified `@noescape`.
 */
@retained
@trusted_wrapper
@noescape(ptr, callback)
func <T> raw_invoke_mut(
    ptr : *mut T,
    callback : (view : &mut T) => void
) {
    if(ptr != null) {
        unsafe {
            callback(&mut *ptr)
        }
    }
}

}
