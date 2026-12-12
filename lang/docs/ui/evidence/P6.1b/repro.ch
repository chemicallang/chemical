public struct Box<T> {
    var value : T
    public func pick(v : T) : int { return 7 }
}
public func main() : int {
    return Box.pick(3)
}
