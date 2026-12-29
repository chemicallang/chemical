// Determinism fixture module source file c.
using namespace std;

func c_fn16(x : int) : int {
    var v = vector<int>()
    v.push(x)
    v.push(x + 1)
    var total = 0
    for(var item in v) {
        total = total + item
    }
    var add = x % 7
    var o = Option.Some<int>(total)
    var m = o.map<int>(||(n : int) => {
        return n + 2
    })
    var Some(r1) = m else unsafe { unreachable }
    var o2 = Option.Some<int>(r1)
    var m2 = o2.map<int>(|add|(n : int) => {
        return n + add
    })
    var Some(r2) = m2 else unsafe { unreachable }
    var o3 = Option.Some<int>(r2)
    var m3 = o3.map<int>(named_add1)
    var Some(r3) = m3 else unsafe { unreachable }
    return r3
}
func c_fn17(x : int) : int {
    var v = vector<int>()
    v.push(x)
    v.push(x + 2)
    var total = 0
    for(var item in v) {
        total = total + item
    }
    var add = x % 7
    var o = Option.Some<int>(total)
    var m = o.map<int>(||(n : int) => {
        return n + 2
    })
    var Some(r1) = m else unsafe { unreachable }
    var o2 = Option.Some<int>(r1)
    var m2 = o2.map<int>(|add|(n : int) => {
        return n + add
    })
    var Some(r2) = m2 else unsafe { unreachable }
    var o3 = Option.Some<int>(r2)
    var m3 = o3.map<int>(named_add1)
    var Some(r3) = m3 else unsafe { unreachable }
    return r3
}
func c_fn18(x : int) : int {
    var v = vector<int>()
    v.push(x)
    v.push(x + 3)
    var total = 0
    for(var item in v) {
        total = total + item
    }
    var add = x % 7
    var o = Option.Some<int>(total)
    var m = o.map<int>(||(n : int) => {
        return n + 2
    })
    var Some(r1) = m else unsafe { unreachable }
    var o2 = Option.Some<int>(r1)
    var m2 = o2.map<int>(|add|(n : int) => {
        return n + add
    })
    var Some(r2) = m2 else unsafe { unreachable }
    var o3 = Option.Some<int>(r2)
    var m3 = o3.map<int>(named_add1)
    var Some(r3) = m3 else unsafe { unreachable }
    return r3
}
func c_fn19(x : int) : int {
    var v = vector<int>()
    v.push(x)
    v.push(x + 4)
    var total = 0
    for(var item in v) {
        total = total + item
    }
    var add = x % 7
    var o = Option.Some<int>(total)
    var m = o.map<int>(||(n : int) => {
        return n + 2
    })
    var Some(r1) = m else unsafe { unreachable }
    var o2 = Option.Some<int>(r1)
    var m2 = o2.map<int>(|add|(n : int) => {
        return n + add
    })
    var Some(r2) = m2 else unsafe { unreachable }
    var o3 = Option.Some<int>(r2)
    var m3 = o3.map<int>(named_add1)
    var Some(r3) = m3 else unsafe { unreachable }
    return r3
}
func c_fn20(x : int) : int {
    var v = vector<int>()
    v.push(x)
    v.push(x + 0)
    var total = 0
    for(var item in v) {
        total = total + item
    }
    var add = x % 7
    var o = Option.Some<int>(total)
    var m = o.map<int>(||(n : int) => {
        return n + 2
    })
    var Some(r1) = m else unsafe { unreachable }
    var o2 = Option.Some<int>(r1)
    var m2 = o2.map<int>(|add|(n : int) => {
        return n + add
    })
    var Some(r2) = m2 else unsafe { unreachable }
    var o3 = Option.Some<int>(r2)
    var m3 = o3.map<int>(named_add1)
    var Some(r3) = m3 else unsafe { unreachable }
    return r3
}
func c_fn21(x : int) : int {
    var v = vector<int>()
    v.push(x)
    v.push(x + 1)
    var total = 0
    for(var item in v) {
        total = total + item
    }
    var add = x % 7
    var o = Option.Some<int>(total)
    var m = o.map<int>(||(n : int) => {
        return n + 2
    })
    var Some(r1) = m else unsafe { unreachable }
    var o2 = Option.Some<int>(r1)
    var m2 = o2.map<int>(|add|(n : int) => {
        return n + add
    })
    var Some(r2) = m2 else unsafe { unreachable }
    var o3 = Option.Some<int>(r2)
    var m3 = o3.map<int>(named_add1)
    var Some(r3) = m3 else unsafe { unreachable }
    return r3
}
func c_fn22(x : int) : int {
    var v = vector<int>()
    v.push(x)
    v.push(x + 2)
    var total = 0
    for(var item in v) {
        total = total + item
    }
    var add = x % 7
    var o = Option.Some<int>(total)
    var m = o.map<int>(||(n : int) => {
        return n + 2
    })
    var Some(r1) = m else unsafe { unreachable }
    var o2 = Option.Some<int>(r1)
    var m2 = o2.map<int>(|add|(n : int) => {
        return n + add
    })
    var Some(r2) = m2 else unsafe { unreachable }
    var o3 = Option.Some<int>(r2)
    var m3 = o3.map<int>(named_add1)
    var Some(r3) = m3 else unsafe { unreachable }
    return r3
}
func c_fn23(x : int) : int {
    var v = vector<int>()
    v.push(x)
    v.push(x + 3)
    var total = 0
    for(var item in v) {
        total = total + item
    }
    var add = x % 7
    var o = Option.Some<int>(total)
    var m = o.map<int>(||(n : int) => {
        return n + 2
    })
    var Some(r1) = m else unsafe { unreachable }
    var o2 = Option.Some<int>(r1)
    var m2 = o2.map<int>(|add|(n : int) => {
        return n + add
    })
    var Some(r2) = m2 else unsafe { unreachable }
    var o3 = Option.Some<int>(r2)
    var m3 = o3.map<int>(named_add1)
    var Some(r3) = m3 else unsafe { unreachable }
    return r3
}
