func <'a, 'b> pick_scalar(x : &'a int, n : int) : &'a int where 'a : 'b { return x }
func <T> keep_bound(x : T) : int where T : 'static { return 0 }
public func main() : int {
    var a = 12
    var r = pick_scalar(&a, 3)
    if(*r != 12) { return 1 }
    if(keep_bound<int>(1) != 0) { return 2 }
    return 0
}
