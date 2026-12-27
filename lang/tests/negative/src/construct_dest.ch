// A1.11 negative regression: construct-in-destination must not accept a use
// after move of an existing destructor-bearing value.

@test
func neg_construct_dest_use_after_move(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct R {\n    var a : int\n    @delete func delete(&self) { }\n}\nfunc main() {\n    var r = R { a : 1 }\n    var moved = r\n    var bad = r.a\n}\n"
    expect_compile_error(env, "construct_dest_use_after_move", ch, "SAFE-MOVE-001")
}

// Direct construction of a reference-bearing aggregate into the sret destination
// must not bypass the borrow checker's returned-field escape check.
@test
func neg_construct_dest_direct_return_local_reference(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct Holder<'a> {\n    var r : &'a int\n}\nfunc <'a> bad() : Holder<'a> {\n    var a = 1\n    return Holder<'a> { r : &a }\n}\npublic func main() : int {\n    var h = bad()\n    return *h.r\n}\n"
    expect_compile_error(env, "construct_dest_direct_return_local_ref", ch, "SAFE-LIFE-001")
}
