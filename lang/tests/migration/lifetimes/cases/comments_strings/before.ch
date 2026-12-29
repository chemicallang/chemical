// Keep this comment: func <'a> fake(x : &'a int) : &'a int
/* Block comment: where 'a : 'b and for<'a> (v : &'a int) => &'a int */
func <'a> keep(x : &'a int) : &'a int { return x }
public func main() : int {
    var text = "&'a int where 'a : 'b for<'a>"
    var ch = 'a'
    var a = 5
    var r = keep(&a)
    if(ch != 'a') { return 1 }
    if(*r != 5) { return 3 }
    return 0
}
