// UI-ICON-001: icon-only node with no semantics/label/test_id/aria nearby.
func view(b : &mut ViewBuilder) {
    var n = b.icon(key("icon"), IconId.zero(), Style.new())
}
