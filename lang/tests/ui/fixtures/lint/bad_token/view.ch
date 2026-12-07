// UI-TOKEN-001: raw Color constructor and raw hex literal in view code.
func view(b : &mut ViewBuilder) {
    var s = Style.new().background(Color.new(10u8, 20u8, 30u8))
    var raw = "#ff0000"
}
