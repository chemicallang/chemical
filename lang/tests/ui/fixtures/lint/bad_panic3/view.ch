// UI-PANIC-003: a trap in a transitive UI dependency path with no whitelist proof.
func load_font(path : *char) {
    var value = maybe()
    unreachable
}
