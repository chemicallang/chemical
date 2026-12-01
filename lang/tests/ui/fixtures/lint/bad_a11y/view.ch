// UI-A11Y-001: component text without semantics.
public func bad_component(b : &mut ViewBuilder, key : Key) : NodeId {
    return b.text(key, "Unlabelled", Style.new())
}
