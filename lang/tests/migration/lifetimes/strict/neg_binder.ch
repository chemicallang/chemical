func <'a> keep(x : &'a int) : &'a int { return x }
public func main() : int { var a = 1; return *keep(&a) - 1 }
