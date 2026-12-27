func sink(x : &int) {
}

@trusted_wrapper
@noescape(x)
func forward_bad(x : &int) {
    sink(x)
}

public func main() : int { return 0 }
