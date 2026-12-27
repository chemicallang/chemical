@trusted_wrapper
@noescape(ptr)
unsafe func unsafe_wrapper(ptr : *mut int) {
    if(ptr != null) {
    }
}

public func main() : int {
    unsafe_wrapper(null)
    return 0
}
