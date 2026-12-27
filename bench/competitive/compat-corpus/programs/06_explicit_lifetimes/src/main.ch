using namespace std;

func <'a> keep(x : &'a int) : &'a int {
    return x
}

func <'a, 'b> with_bound(x : &'a int, y : &'b int) : &'b int where 'a : 'b {
    return y
}

func <'a> slice_id(values : &'a [int]) : &'a [int] {
    return values
}

func <'a> str_id(value : &'a str) : &'a str {
    return value
}

struct Holder<'a> {
    var r : &'a int
}

func <'a> make_holder(x : &'a int) : Holder<'a> {
    return Holder<'a> { r : x }
}

func <'a> holder_ref(h : Holder<'a>) : &'a int {
    return h.r
}

func <'a> apply_keep(f : for<'b> (v : &'b int) => &'b int, x : &'a int) : &'a int {
    return f(x)
}

func plain_keep(x : &int) : &int {
    return x
}

public func main() : int {
    var a = 17
    var b = 29
    var r = keep(&a)
    if(*r != 17) { return 1 }
    var s = with_bound(&a, &b)
    if(*s != 29) { return 2 }
    var arr : [3]int = [4, 5, 6]
    var sp = slice_id(arr)
    if(sp.size() != 3 || sp[1] != 5) { return 3 }
    var text : &str = "hello"
    if(str_id(text).size() != 5) { return 4 }
    var h = make_holder(&a)
    if(*holder_ref(h) != 17) { return 5 }
    var k = apply_keep(plain_keep, &b)
    if(*k != 29) { return 6 }
    println(`lifetimes=${*r},${*s},${*k} slice=${sp[0]},${sp[1]},${sp[2]} str=${str_id(text).size()}`)
    return 0
}
