using namespace std;

@thread_local var drops : int = 0
@thread_local var drop_sum : int = 0

struct Token {
    var id : int

    @delete
    func delete(&self) {
        unsafe {
            drops = drops + 1
            drop_sum = drop_sum + self.id
        }
    }
}

func consume(t : Token) : int {
    return t.id * 2
}

func make_token(id : int) : Token {
    return Token { id : id }
}

func scope_one(id : int) : int {
    var t = Token { id : id }
    return t.id
}

public func main() : int {
    {
        var a = Token { id : 1 }
    }
    {
        var b = make_token(2)
    }
    var r = consume(Token { id : 3 })
    if(r != 6) { return 1 }
    var total = 0
    var i = 0
    while(i < 3) {
        var t = make_token(i + 10)
        total = total + t.id
        i = i + 1
    }
    if(total != 33) { return 2 }
    var s = scope_one(20)
    if(s != 20) { return 3 }
    var opt = Option.Some<Token>(Token { id : 30 })
    if(opt is Option.None) { return 4 }
    var Some(tv) = opt else unsafe { unreachable }
    var ov = consume(tv)
    if(ov != 60) { return 5 }
    if(drops <= 0) { return 6 }
    println(`drops=${drops} drop_sum=${drop_sum} total=${total} ov=${ov}`)
    return 0
}
