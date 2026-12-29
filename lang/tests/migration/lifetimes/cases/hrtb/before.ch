func id_fn(x : &int) : &int { return x }
func apply(f : for<'a> (v : &'a int) => &'a int, x : &int) : &int {
    return f(x)
}
public func main() : int {
    var x = 8
    var r = apply(id_fn, &x)
    if(*r != 8) { return 1 }
    return 0
}
