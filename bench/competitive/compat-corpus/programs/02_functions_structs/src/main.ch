struct Point {
    var x : int
    var y : int

    func dot(&self, other : Point) : int {
        return self.x * other.x + self.y * other.y
    }

    func scale(&mut self, k : int) {
        self.x = self.x * k
        self.y = self.y * k
    }
}

struct Rect {
    var origin : Point
    var size : Point

    func area(&self) : int {
        return self.size.x * self.size.y
    }

    func corner_sum(&self) : int {
        return self.origin.x + self.origin.y + self.size.x + self.size.y
    }
}

func fact(n : int) : int {
    if(n <= 1) { return 1 }
    return n * fact(n - 1)
}

func fib(n : int) : int {
    if(n < 2) { return n }
    return fib(n - 1) + fib(n - 2)
}

func sum_point(p : Point) : int {
    return p.x + p.y
}

public func main() : int {
    var p = Point { x : 3, y : 4 }
    var q = Point { x : 2, y : -5 }
    var r = Rect { origin : p, size : Point { x : 6, y : 7 } }
    p.scale(2)
    if(p.x != 6 || p.y != 8) { return 1 }
    if(p.dot(q) != -28) { return 2 }
    if(r.area() != 42) { return 3 }
    if(r.corner_sum() != 20) { return 4 }
    if(fact(6) != 720) { return 5 }
    if(fib(12) != 144) { return 6 }
    if(sum_point(p) != 14) { return 7 }
    println(`point=${p.x},${p.y} dot=${p.dot(q)} area=${r.area()} fact=${fact(6)} fib=${fib(12)}`)
    return 0
}
