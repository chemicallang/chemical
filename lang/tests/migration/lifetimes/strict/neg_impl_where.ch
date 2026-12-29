interface Marker { func get(&self) : int }
struct V<T> { var x : T }
impl<T> Marker for V<T> where T : 'a {
    func get(&self) : int { return 0 }
}
public func main() : int { return 0 }
