using namespace std;

variant Shape {
    Circle(radius : int)
    Rect(w : int, h : int)
    Empty()

    func area(&self) : int {
        switch(self) {
            Circle(r) => { return r * r * 3 }
            Rect(w, h) => { return w * h }
            Empty => { return 0 }
        }
    }
}

func describe(s : Shape) : int {
    if(s is Shape.Empty) { return -1 }
    if(s is Shape.Circle) { return 100 }
    return 200
}

public func main() : int {
    var shapes : [3]Shape = [Shape.Circle(3), Shape.Rect(4, 5), Shape.Empty()]
    var sum = 0
    for(var i = 0; i < 3; i++) {
        sum = sum + shapes[i].area()
    }
    if(sum != 47) { return 1 }
    var sw = 0
    switch(shapes[1]) {
        Rect(w, h) => { sw = w * 10 + h }
        default => { sw = -1 }
    }
    if(sw != 45) { return 2 }
    if(describe(shapes[0]) != 100 || describe(shapes[1]) != 200 || describe(shapes[2]) != -1) {
        return 3
    }
    println(`total=${sum} sw=${sw} circle=${shapes[0].area()} rect=${shapes[1].area()}`)
    return 0
}
