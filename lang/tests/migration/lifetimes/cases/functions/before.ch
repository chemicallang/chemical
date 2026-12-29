func <'a> keep(x : &'a int) : &'a int { return x }
func <'a, T> first(x : &'a T, n : int) : &'a T { return x }
public func main() : int {
    var a = 41
    var r = keep(&a)
    var f = first<int>(&a, 1)
    if(*r != 41 || *f != 41) { return 1 }
    return 0
}
