struct View {
    var p : &int
}
interface Getter {
    func get(&self) : &int
}
impl Getter for View {
    func get(&self) : &int { return self.p }
}
func make_view(x : &int) : View {
    return View { p : x }
}
func get_view(v : &View) : &int { return v.p }
public func main() : int {
    var a = 17
    var v = make_view(&a)
    var r = v.get()
    var s = get_view(&v)
    if(*r != 17 || *s != 17) { return 1 }
    return 0
}
