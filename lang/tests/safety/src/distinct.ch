// A1.17 positive `distinct` call-site contract tests: disjoint locals,
// struct fields, constant subviews and forwarded distinct parameters.

using std::string;

@test
func distinct_disjoint_locals_fields_subviews_forwarding(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "using std::vector;\nusing std::span;\nstruct S { var x : int; var y : int }\nfunc two_ints(distinct x : &mut int, distinct y : &mut int) : int { return *x + *y }\nfunc two_slices(distinct a : span<int>, distinct b : span<int>) : int { return a.size() as int + b.size() as int }\nfunc forward(distinct a : span<int>, distinct b : span<int>) : int { return two_slices(a, b) }\npublic func main() : int {\n    var a : [4]int = [1, 2, 3, 4]\n    var b : [4]int = [5, 6, 7, 8]\n    if(two_ints(&mut a[0], &mut a[1]) != 3) { return 1 }\n    if(two_ints(&mut a[0], &mut b[0]) != 6) { return 2 }\n    var s = S { x : 2, y : 3 }\n    if(two_ints(&mut s.x, &mut s.y) != 5) { return 3 }\n    var v = vector<int>()\n    v.push(1); v.push(2); v.push(3); v.push(4)\n    var sp = v.as_span()\n    var left = sp.subview(0 as size_t, 2 as size_t)\n    var right = sp.subview(2 as size_t, 4 as size_t)\n    if(two_slices(left, right) != 4) { return 4 }\n    if(forward(left, right) != 4) { return 5 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "distinct_positive", ch, &mut out)
    if(rc != 0) {
        env.error("distinct positive call-site proof failed")
    }
}
