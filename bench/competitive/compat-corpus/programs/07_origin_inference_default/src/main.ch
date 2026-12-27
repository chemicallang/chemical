using namespace std;

func first(x : &int) : &int {
    return x
}

func pick(x : &int, y : &int) : &int {
    return x
}

func pick_second(x : &int, y : &int) : &int {
    return y
}

func shorten(xs : &[int]) : &[int] {
    return xs
}

struct BoxedInt {
    var value : int

    func get(&self) : &int {
        return &self.value
    }
}

public func main() : int {
    var a = 11
    var b = 22
    var r = first(&a)
    var p = pick(&a, &b)
    var q = pick_second(&a, &b)
    if(*r != 11 || *p != 11 || *q != 22) { return 1 }
    var arr : [3]int = [7, 8, 9]
    var s = shorten(arr)
    if(s.size() != 3 || s[0] != 7 || s[2] != 9) { return 2 }
    var box = BoxedInt { value : 33 }
    if(*box.get() != 33) { return 3 }
    println(`inferred=${*r},${*p},${*q} slice=${s[1]} box=${*box.get()}`)
    return 0
}
