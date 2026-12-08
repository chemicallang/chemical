// Kept for the P0.3a scaffold check in the main UI suite. The CLI library is a
// sibling of `ui` and does not import the whole UI stack, so it reports the
// shared API version directly.
public func __ui_scaffold_cli() : u32 {
    return 1u32
}
