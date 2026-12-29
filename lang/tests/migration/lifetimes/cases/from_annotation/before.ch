@from(x)
func <'a, 'b> choose(x : &'a int, y : &'b int) : &'a int where 'a : 'b { return x }
public func main() : int {
    var a = 6
    var b = 9
    var r = choose(&a, &b)
    if(*r != 6) { return 1 }
    return 0
}
