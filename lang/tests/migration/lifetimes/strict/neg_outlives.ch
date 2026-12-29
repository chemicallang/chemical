func <'a, 'b> f(x : &'a int, y : &'b int) : &'a int where 'a : 'b { return x }
public func main() : int { var a = 1; var b = 2; return *f(&a, &b) - 1 }
