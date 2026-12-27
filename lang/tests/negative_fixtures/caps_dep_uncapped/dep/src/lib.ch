public func caps_dep_use_fs() : int {
    var e = fs::io_error(fs::FsError.NotFound())
    return 0
}
