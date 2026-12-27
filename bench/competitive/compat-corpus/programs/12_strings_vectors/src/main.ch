using namespace std;

public func main() : int {
    var s = string("hello")
    s.append(' ')
    s.append_view(string_view("world"))
    s.append_expr(` n=${3 + 4}`)
    var expected = string("hello world n=7")
    if(!s.equals(&expected)) { return 1 }
    if(s.size() != 15) { return 2 }
    var sv = string_view("abcdef")
    if(sv.size() != 6 || sv.at(0) != 'a' || sv.at(5) != 'f') { return 3 }
    var v = vector<int>()
    var i = 0
    while(i < 6) {
        v.push(i + 1)
        i = i + 1
    }
    var sum = 0
    for(var x in v) {
        sum = sum + x
    }
    if(sum != 21) { return 4 }
    v.remove_last()
    if(v.size() != 5 || v.at(4) != 5) { return 5 }
    var span = v.as_span()
    if(span.size() != 5 || unsafe(*span.at(2)) != 3) { return 6 }
    var sub = span.subview(1, 4)
    if(sub.size() != 3 || sub[0] != 2 || sub[2] != 4) { return 7 }
    println(`string=${s} size=${s.size()} sum=${sum} sub=${sub[0]},${sub[1]},${sub[2]}`)
    return 0
}
