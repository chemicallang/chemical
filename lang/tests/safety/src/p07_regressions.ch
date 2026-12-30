using std::string;
using std::vector;

// P0.7 regression tests: fixed-array reference parameters, automatic recursive
// drop glue through `Option<Box<Node>>`, decimal float exponents, and
// top-level `const` arithmetic folding. Each test compiles and runs a small
// program with the active backend compiler so TCC/LLVM parity is exercised.

@test
func fixed_array_ref_read_write_and_nested_call(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "func sum_arr(a : &[5]int) : int {\n    return a[0] + a[1] + a[2] + a[3] + a[4]\n}\nfunc bump_arr(a : &mut [5]int) {\n    a[0] = a[0] + 10\n    a[1] = a[1] + 20\n    a[2] = a[2] + 30\n    a[3] = a[3] + 40\n    a[4] = a[4] + 50\n}\nfunc nested_sum(a : &[5]int) : int {\n    return sum_arr(a)\n}\nfunc get_at(a : &[5]int, i : int) : int {\n    return a[i]\n}\npublic func main() : int {\n    var arr : [5]int = [1, 2, 3, 4, 5]\n    if(sum_arr(&arr) != 15) { return 1 }\n    bump_arr(&mut arr)\n    if(arr[0] != 11 || arr[1] != 22 || arr[2] != 33 || arr[3] != 44 || arr[4] != 55) { return 2 }\n    if(nested_sum(&arr) != 165) { return 3 }\n    var i = 2\n    if(get_at(&arr, i) != 33) { return 4 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "p07_fixed_array_ref_rw", ch, &mut out)
    if(rc != 0) {
        env.error("fixed-array reference parameter read/write/nested call returned wrong result")
    }
}

@test
func fixed_array_ref_struct_elements(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "struct Point {\n    var x : int\n    var y : int\n}\nfunc sum_points(ps : &[3]Point) : int {\n    return ps[0].x + ps[1].x + ps[2].x\n}\nfunc set_x(ps : &mut [3]Point, i : int, v : int) {\n    ps[i].x = v\n}\npublic func main() : int {\n    var pts : [3]Point = [Point { x : 1, y : 2 }, Point { x : 3, y : 4 }, Point { x : 5, y : 6 }]\n    if(sum_points(&pts) != 9) { return 1 }\n    set_x(&mut pts, 1, 41)\n    if(pts[1].x != 41 || pts[1].y != 4) { return 2 }\n    if(sum_points(&pts) != 47) { return 3 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "p07_fixed_array_ref_structs", ch, &mut out)
    if(rc != 0) {
        env.error("fixed-array reference parameter struct element access failed")
    }
}

@test
func fixed_array_ref_out_of_bounds_panics(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "func get_at(a : &[5]int, i : int) : int {\n    return a[i]\n}\npublic func main() : int {\n    var arr : [5]int = [10, 20, 30, 40, 50]\n    return get_at(&arr, 5)\n}\n"
    expect_runtime_panic(env, "p07_fixed_array_ref_oob", ch)
}

@test
func recursive_option_box_drop_glue(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "using std::Box;\nusing std::Option;\n@thread_local var drops : int = 0\nstruct Payload {\n    var id : int\n    @delete func delete(&self) { drops = drops + 1 }\n}\nstruct Node {\n    var left : Option<Box<Node>>\n    var right : Option<Box<Node>>\n    var payload : Option<Payload>\n}\nfunc build(depth : int) : Box<Node> {\n    var n = Node {\n        left : Option.None<Box<Node>>(),\n        right : Option.None<Box<Node>>(),\n        payload : Option.Some<Payload>(Payload { id : depth })\n    }\n    var root = std::box(n)\n    if(depth > 0) {\n        root.get_mut().left = Option.Some<Box<Node>>(build(depth - 1))\n        root.get_mut().right = Option.Some<Box<Node>>(build(depth - 1))\n    }\n    return root\n}\nfunc consume() : int {\n    var tree = build(3)\n    return 0\n}\npublic func main() : int {\n    if(consume() != 0) { return 10 }\n    return drops\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "p07_recursive_option_box_drop", ch, &mut out)
    if(rc != 15) {
        env.error("recursive Option<Box<Node>> automatic drop glue did not drop every node exactly once")
    }
}

@test
func float_exponent_literals(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "public func main() : int {\n    var a : double = 4.84143144246472090e+00\n    var b : double = 1.66e-03\n    var c : float = 2.5E+2f\n    var d : double = 1e3\n    var e : double = 2E-1\n    var f : float = 1.5e2f\n    var g : double = 0.5e+2\n    var h : int = 0xFE\n    var i : double = 1.25E3\n    if(a < 4.84 || a > 4.85) { return 1 }\n    if(b < 0.00165 || b > 0.00167) { return 2 }\n    if(c != 250.0f) { return 3 }\n    if(d != 1000.0) { return 4 }\n    if(e != 0.2) { return 5 }\n    if(f != 150.0f) { return 6 }\n    if(g != 50.0) { return 7 }\n    if(h != 254) { return 8 }\n    if(i != 1250.0) { return 9 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "p07_float_exponents", ch, &mut out)
    if(rc != 0) {
        env.error("decimal float exponent literal parsed/evaluated incorrectly")
    }
}

@test
func top_level_const_arithmetic_folding(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "comptime const PI : double = 3.141592653589793\nconst SOLAR_MASS = 4.0 * PI * PI\nconst BASE : int = 2\nconst A = BASE + 3\nconst B = (BASE * 10 - 4) / 2\nconst C = -BASE\nconst D : bool = BASE < A && A == 5\nstruct Boxed { var mass : double; var count : int }\npublic func main() : int {\n    if(SOLAR_MASS < 39.4784 || SOLAR_MASS > 39.4785) { return 1 }\n    if(A != 5) { return 2 }\n    if(B != 8) { return 3 }\n    if(C != -2) { return 4 }\n    if(!D) { return 5 }\n    var v = Boxed { mass : SOLAR_MASS, count : A }\n    if(v.mass < 39.4784 || v.count != 5) { return 6 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "p07_const_arithmetic", ch, &mut out)
    if(rc != 0) {
        env.error("top-level const arithmetic initializer folded incorrectly")
    }
}

@test
func top_level_const_literal_cast_and_string_pointer(env : &mut TestEnv) {
    safety_init_work_dir()
    // Regression: `@thread_local const X = "..." as *char` (and null casts)
    // are literal casts accepted before expression folding; they must not be
    // mistaken for runtime expressions outside a function body.
    var ch = "@thread_local const CERT = \"hello\\n\" as *char\n@thread_local const NIL = null as *char\npublic func main() : int {\n    if(CERT == null || NIL != null) { return 1 }\n    if(unsafe(CERT[0]) != 'h') { return 2 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "p07_const_literal_cast_string", ch, &mut out)
    if(rc != 0) {
        env.error("global const string-literal cast / null cast initializer failed")
    }
}

@test
func variant_view_last_use_and_nonescape_ok(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "using std::string\nusing std::vector\nvariant Maybe { Some(v : std::string_view); None() }\nstruct S { var v : std::string_view }\nvariant SV { Some(s : S); None() }\nvariant VS { Some(x : std::mut_span<int>); None() }\npublic func main() : int {\n    var s = std::string(\"hello world this string is long enough to allocate\")\n    var m = Maybe.Some(s.to_view())\n    var n = 0\n    if(m is Maybe.Some) { var Some(v) = m else unsafe { unreachable }; n = v.size() as int }\n    s.append('x')\n    if(n != 50) { return 1 }\n    var t = std::string(\"short\")\n    var p = SV.Some(S { v : t.to_view() })\n    var sz = 0\n    if(p is SV.Some) { var Some(q) = p else unsafe { unreachable }; sz = q.v.size() as int }\n    t.append('y')\n    if(sz != 5) { return 2 }\n    var v = vector<int>()\n    v.push(1)\n    var sp = VS.Some(v.as_mut_span())\n    var len = 0\n    if(sp is VS.Some) { var Some(x) = sp else unsafe { unreachable }; len = x.size() as int }\n    v.push(2)\n    if(len != 1) { return 3 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "p07_variant_view_last_use", ch, &mut out)
    if(rc != 0) {
        env.error("variant-wrapped view last-use/non-escaping positive failed")
    }
}

@test
func variant_view_param_static_and_owned_ok(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "using std::string\nusing std::Result\nusing std::Option\nvariant Maybe { Some(v : std::string_view); None() }\nfunc wrap(v : std::string_view) : Maybe { return Maybe.Some(v) }\nfunc wrap_res(v : std::string_view) : Result<std::string_view, int> { return Result.Ok(v) }\nfunc owned_ok(ok : bool) : Result<int, int> {\n    if(ok) { return Result.Ok(41) }\n    return Result.Err(1)\n}\nfunc owned_opt(ok : bool) : Option<int> {\n    if(ok) { return Option.Some(7) }\n    return Option.None<int>()\n}\npublic func main() : int {\n    var s = std::string(\"hello world this string is long enough to allocate\")\n    var m = wrap(s.to_view())\n    var n = 0\n    if(m is Maybe.Some) { var Some(v) = m else unsafe { unreachable }; n = v.size() as int }\n    s.append('x')\n    if(n != 50) { return 1 }\n    var s2 = std::string(\"hello world this string is long enough to allocate\")\n    var r = wrap_res(s2.to_view())\n    var k = 0\n    if(r is Result.Ok) { var Ok(v) = r else unsafe { unreachable }; k = v.size() as int }\n    s2.append('y')\n    if(k != 50) { return 2 }\n    var ro = owned_ok(true)\n    if(ro is Result.Ok) { var Ok(x) = ro else unsafe { unreachable }; if(x != 41) { return 3 } } else { return 4 }\n    var opt = owned_opt(true)\n    if(opt is Option.Some) { var Some(y) = opt else unsafe { unreachable }; if(y != 7) { return 5 } } else { return 6 }\n    var st = Maybe.Some(std::string_view(\"hello static world\"))\n    if(st is Maybe.Some) { var Some(v) = st else unsafe { unreachable }; if(v.size() as int != 18) { return 7 } } else { return 8 }\n    var s3 = std::string(\"hello world\")\n    var ns = Maybe.Some(s3.to_view())\n    var z = 0\n    if(ns is Maybe.Some) { var Some(v) = ns else unsafe { unreachable }; z = v.size() as int }\n    if(z != 11) { return 9 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "p07_variant_view_param_static", ch, &mut out)
    if(rc != 0) {
        env.error("variant-wrapped param/static/owned positive failed")
    }
}
