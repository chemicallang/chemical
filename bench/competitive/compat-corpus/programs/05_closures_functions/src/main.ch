using namespace std;

func apply(f : std::function<(x : int) => int>, v : int) : int {
    return f(v)
}

func make_adder(base : int) : std::function<(x : int) => int> {
    return |base|(x : int) => { return base + x }
}

func twice(f : (x : int) => int, v : int) : int {
    return f(f(v))
}

func inc(x : int) : int {
    return x + 1
}

struct FnHolder {
    var f : std::function<() => int>
}

public func main() : int {
    var x = 10
    var f = |x|() => { return x * 3 }
    if(f() != 30) { return 1 }
    var g = make_adder(5)
    if(g(7) != 12) { return 2 }
    if(apply(g, 8) != 13) { return 3 }
    if(twice(inc, 10) != 12) { return 4 }
    var h = FnHolder { f : |x|() => { return x + 1 } }
    if(h.f() != 11) { return 5 }
    var sum = 0
    var i = 0
    while(i < 4) {
        var k = i
        var c = |k|() => { return k * 2 }
        sum = sum + c()
        i = i + 1
    }
    if(sum != 12) { return 6 }
    println(`closure=${f()} adder=${g(7)} twice=${twice(inc, 10)} sum=${sum}`)
    return 0
}
