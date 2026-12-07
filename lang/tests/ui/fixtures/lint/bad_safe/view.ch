// UI-SAFE-001: unsafe in a view body, outside an unsafe func or host boundary.
func view(b : &mut ViewBuilder) {
    var p = unsafe(&raw mut b)
}
