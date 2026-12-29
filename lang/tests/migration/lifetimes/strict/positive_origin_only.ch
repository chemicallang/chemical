@from(x)
func choose(x : &int, y : &int) : &int { return x }
func pick(x : &int, y : &int) : &int { return x }
func read_static(x : &'static int) : int { return *x }
func <T> static_bound(x : T) : int where T : 'static { return 0 }
public func main() : int {
    var a = 41
    var b = 7
    var r = choose(&a, &b)
    var p = pick(&a, &b)
    if(*r != 41 || *p != 41) { return 1 }
    if(static_bound<int>(2) != 0) { return 2 }
    return 0
}
