using namespace std;

interface Score {
    func score(&self) : int
}

struct PairScore {
    var a : int
    var b : int
}

impl Score for PairScore {
    func score(&self) : int {
        return self.a * 10 + self.b
    }
}

struct Wrapper<T> {
    var value : T
}

impl<T> Score for Wrapper<T> where T: Score {
    func score(&self) : int {
        return self.value.score() + 1
    }
}

func <T> read_score(s : T) : int where T: Score {
    return s.score()
}

func <T> pick_first(a : T, b : T) : T {
    return a
}

func <T> identity(v : T) : T {
    return v
}

variant MaybeBox<T> {
    Has(value : T)
    Nothing()
}

public func main() : int {
    var ps = PairScore { a : 4, b : 2 }
    var w = Wrapper<PairScore> { value : ps }
    if(read_score(ps) != 42) { return 1 }
    if(read_score(w) != 43) { return 2 }
    if(pick_first<int>(7, 9) != 7) { return 3 }
    if(identity<PairScore>(ps).a != 4) { return 4 }
    var mb = MaybeBox.Has<PairScore>(ps)
    if(!(mb is MaybeBox.Has)) { return 5 }
    var Has(v) = mb else unsafe { unreachable }
    if(v.a != 4 || v.b != 2) { return 6 }
    println(`scores=${read_score(ps)},${read_score(w)} pick=${pick_first<int>(7, 9)} box=${v.a},${v.b}`)
    return 0
}
