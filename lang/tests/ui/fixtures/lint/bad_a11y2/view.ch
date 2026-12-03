// UI-A11Y-002: interactive role without label.
public func bad_component(b : &mut ViewBuilder, key : Key) : NodeId {
    var s = Semantics { role : Role.Button }
    var n = b.row(key, Style.new()); b.semantics(n, s); return n
}
