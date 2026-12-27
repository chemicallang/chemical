@trusted_wrapper
@noescape(x)
func store_wrapper(x : &int) {
    var local = x
}

public func main() : int { return 0 }
