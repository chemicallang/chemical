// Seeded bad app: trips UI-DUP-KEY-001, UI-ICON-001, UI-TOKEN-001 and UI-SAFE-001.
func view(b : &mut ViewBuilder) {
    var first = b.row(key("row"), Style.new())
    var second = b.row(key("row"), Style.new())
    var n = b.icon(key("icon"), IconId.zero(), Style.new())
    var s = Style.new().background(Color.new(10u8, 20u8, 30u8))
    var p = unsafe(&raw mut b)
}
