// clean fixture: keys, no panic, no raw pointers, no blocking IO in view/paint,
// no icon without a name, no raw colour, no unsafe in view code.
func view(b : &mut ViewBuilder, items : &[Item]) {
    for(var item, i in items) {
        var k = key_of("row", i as u64)
        var n = b.text(k, item.label, Style.new())
        b.semantics(n, Semantics { role : Role.Text, label : item.label })
    }
    var ic = b.icon(key("info_icon"), IconId.zero(), Style.new())
    b.semantics(ic, Semantics { role : Role.Image, label : "Information" })
}
func setup() {
    // IO is allowed in setup/update/controller code.
    var config = fs::read("settings.cfg")
}
