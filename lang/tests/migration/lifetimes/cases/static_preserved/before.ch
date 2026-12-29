func read_static(x : &'static int) : int { return *x }
func <T> static_bound(x : T) : int where T : 'static { return 0 }
public func main() : int {
    if(static_bound<int>(1) != 0) { return 1 }
    return 0
}
