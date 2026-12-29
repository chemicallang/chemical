func keep(x : &int) : &int { return x }
func <T> first(x : &T, n : int) : &T { return x }
public func main() : int {
    var a = 41
    var r = keep(&a)
    var f = first<int>(&a, 1)
    if(*r != 41 || *f != 41) { return 1 }
    return 0
}
