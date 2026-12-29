func peek(x : &'a int) : int { return *x }
public func main() : int { var a = 1; return peek(&a) - 1 }
