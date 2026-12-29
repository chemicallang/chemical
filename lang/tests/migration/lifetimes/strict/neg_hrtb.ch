func id_fn(x : &int) : &int { return x }
var g : for<'a> (v : &'a int) => &'a int = id_fn
public func main() : int { return 0 }
