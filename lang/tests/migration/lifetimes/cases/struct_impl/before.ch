struct View<'a> {
    var p : &'a int
}
interface Getter {
    func get(&self) : &int
}
impl<'a> Getter for View<'a> {
    func get(&self) : &int { return self.p }
}
func <'a> make_view(x : &'a int) : View<'a> {
    return View<'a> { p : x }
}
func <'a> get_view(v : &'a View<'a>) : &'a int { return v.p }
public func main() : int {
    var a = 17
    var v = make_view(&a)
    var r = v.get()
    var s = get_view(&v)
    if(*r != 17 || *s != 17) { return 1 }
    return 0
}
