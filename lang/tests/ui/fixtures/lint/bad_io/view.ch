// UI-IO-001: blocking filesystem IO inside a view body.
func view(b : &mut ViewBuilder) {
    var config = fs::read("settings.cfg")
    var text = b.text(key("config"), "loaded", Style.new())
}
