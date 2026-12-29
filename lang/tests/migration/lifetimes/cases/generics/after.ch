struct Holder<T> {
    var value : &T
}
func <T> get_holder(h : Holder<T>) : &T { return h.value }
func <T> wrap(x : &T) : Holder<T> {
    return Holder<T> { value : x }
}
public func main() : int {
    var x = 23
    var h = wrap<int>(&x)
    var r = get_holder<int>(h)
    if(*r != 23) { return 1 }
    return 0
}
