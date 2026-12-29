struct Holder<'a, T> {
    var value : &'a T
}
func <'a, T> get_holder(h : Holder<'a, T>) : &'a T { return h.value }
func <'a, T> wrap(x : &'a T) : Holder<'a, T> {
    return Holder<'a, T> { value : x }
}
public func main() : int {
    var x = 23
    var h = wrap<int>(&x)
    var r = get_holder<int>(h)
    if(*r != 23) { return 1 }
    return 0
}
