@trusted_wrapper
@noescape(x)
func escape_wrapper(x : &int) : &int {
    return x
}

public func main() : int { return 0 }
