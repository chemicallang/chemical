// UI-DUP-KEY-001: the same literal key twice in one repeated brace block.
func view(b : &mut ViewBuilder) {
    var first = b.row(key("row"), Style.new())
    var second = b.row(key("row"), Style.new())
}
