using namespace std;

func maybe(v : int) : Option<int> {
    if(v > 0) { return Option.Some(v * 2) }
    return Option.None()
}

func fetch(v : int) : Result<int, int> {
    if(v > 0) { return Result.Ok(v + 1) }
    return Result.Err(-v)
}

func opt_value(o : Option<int>) : int {
    switch(o) {
        Some(x) => { return x }
        None => { return -1 }
    }
}

func res_value(r : Result<int, int>) : int {
    switch(r) {
        Ok(v) => { return v }
        Err(e) => { return -100 + e }
    }
}

public func main() : int {
    var o = maybe(21)
    if(!o.is_some() || opt_value(o) != 42) { return 1 }
    var n = maybe(0)
    if(!n.is_none() || opt_value(n) != -1) { return 2 }
    var r = fetch(5)
    if(!r.is_ok() || res_value(r) != 6) { return 3 }
    var e = fetch(-3)
    if(!e.is_err() || res_value(e) != -97) { return 4 }
    var v = vector<int>()
    var i = 0
    while(i < 5) {
        v.push(i * i)
        i = i + 1
    }
    if(v.size() != 5 || v.at(4) != 16 || v.at(0) != 0) { return 5 }
    v.set(2, 99)
    if(v.at(2) != 99) { return 6 }
    var last = v.pop()
    if(last is Option.None) { return 7 }
    var Some(lv) = last else unsafe { unreachable }
    if(lv != 16 || v.size() != 4) { return 8 }
    v.remove(0)
    if(v.size() != 3 || v.at(0) != 1) { return 9 }
    var a = 3
    var b = 8
    std::swap(&mut a, &mut b)
    if(a != 8 || b != 3) { return 10 }
    println(`option=${opt_value(o)},${opt_value(n)} result=${res_value(r)},${res_value(e)} vector=${v.size()} swap=${a},${b}`)
    return 0
}
