// A1.10 alias/access-facts runtime parity tests. Each program exercises safe
// reference/slice/mutable-reference patterns whose optimized IR gains alias
// metadata; TCC/LLVM must agree on the checksum/exit code.

using std::Option;
using std::string;

@test
func alias_facts_slice_read_write_parity(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "func sum8(a : &[8]i64) : i64 {\n    var s : i64 = 0\n    var i : u32 = 0u32\n    while(i < 8u32) { s = s + a[i]\n        i++ }\n    return s\n}\nfunc bump8(a : &mut [8]i64, x : i64) {\n    var i : u32 = 0u32\n    while(i < 8u32) { a[i] = a[i] + x\n        i++ }\n}\npublic func main() : int {\n    var arr : [8]i64 = [1, 2, 3, 4, 5, 6, 7, 8]\n    if(sum8(&arr) != 36i64) { return 1 }\n    bump8(&mut arr, 3i64)\n    if(sum8(&arr) != 60i64) { return 2 }\n    var i : u32 = 0u32\n    while(i < 8u32) {\n        if(arr[i] != (i as i64) + 4i64) { return 3 }\n        i++\n    }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "alias_facts_slice_parity", ch, &mut out)
    if(rc != 0) {
        env.error("slice read/write alias-facts parity program failed")
    }
}

@test
func alias_facts_scalar_refs_parity(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "func read_i(p : &int) : int { return *p }\nfunc bump_i(p : &mut int) { *p = *p + 1 }\nfunc swap_add(a : &mut int, b : &mut int) {\n    *a = *a + *b\n    *b = *b + 1\n}\npublic func main() : int {\n    var x : int = 10\n    var y : int = 20\n    if(read_i(&x) != 10) { return 1 }\n    bump_i(&mut x)\n    swap_add(&mut x, &mut y)\n    if(x != 31 || y != 21) { return 2 }\n    if(read_i(&x) + read_i(&y) != 52) { return 3 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "alias_facts_scalar_parity", ch, &mut out)
    if(rc != 0) {
        env.error("scalar reference alias-facts parity program failed")
    }
}

@test
func alias_facts_interior_mutable_and_c_repr_parity(env : &mut TestEnv) {
    safety_init_work_dir()
    // Named UnsafeCell/RefCell/Cell/C-struct/packed referents must not gain
    // readonly/noalias assumptions; runtime values must still match.
    var ch = "struct UnsafeCell { var value : int }\nstruct RefCell { var state : int; var value : int }\n@repr(\"C\") struct CRepr { var tag : int; var value : int }\n@packed struct Packed { var a : int; var b : int }\nfunc read_cell(c : &UnsafeCell) : int { return c.value }\nfunc read_refcell(c : &RefCell) : int { return c.value }\nfunc read_crepr(c : &CRepr) : int { return c.value }\nfunc read_packed(p : &Packed) : int { return p.a + p.b }\npublic func main() : int {\n    var c = UnsafeCell { value : 11 }\n    var r = RefCell { state : 0, value : 22 }\n    var cr = CRepr { tag : 1, value : 33 }\n    var pk = Packed { a : 44, b : 55 }\n    if(read_cell(&c) != 11) { return 1 }\n    if(read_refcell(&r) != 22) { return 2 }\n    if(read_crepr(&cr) != 33) { return 3 }\n    if(read_packed(&pk) != 99) { return 4 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "alias_facts_interior_parity", ch, &mut out)
    if(rc != 0) {
        env.error("interior-mutable/C-repr alias-facts parity program failed")
    }
}

@test
func alias_facts_nullable_option_ref_parity(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "using std::Option;\nfunc opt_read(o : Option<&int>) : int {\n    var Some(p) = o else return 0\n    return *p\n}\npublic func main() : int {\n    var x : int = 44\n    var some = Option.Some<&int>(&x)\n    var none = Option.None<&int>()\n    if(opt_read(some) != 44) { return 1 }\n    if(opt_read(none) != 0) { return 2 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "alias_facts_option_parity", ch, &mut out)
    if(rc != 0) {
        env.error("nullable Option<&T> alias-facts parity program failed")
    }
}
