// UI-LIST-001: large non-virtualized list.
func view(b : &mut ViewBuilder) {
    var i : u32 = 0u32
    while(i < 1000u32) { b.child(b.row(key_of("row", i as u64), Style.new()), b.text(key_of("t", i as u64), "x", Style.new())); i = i + 1u32 }
}
