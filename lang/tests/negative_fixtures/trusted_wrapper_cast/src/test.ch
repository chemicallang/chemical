@trusted_wrapper
@noescape(x)
func cast_wrapper(x : &mut int) {
    unsafe(x as *mut int)
}

public func main() : int { return 0 }
