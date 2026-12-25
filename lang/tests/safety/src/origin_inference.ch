// A1.2 additive origin inference and optional @from(...) metadata.
// These tests exercise the frontend surface (omitted lifetime binders,
// default union origin, explicit @from narrowing metadata, static origin,
// methods/self, and legacy explicit-lifetime compatibility) on the active
// backend compiler.

using std::string;

@test
func origin_inferred_single_param_return(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "func first(x : &int) : &int { return x }\npublic func main() : int {\n    var a = 41\n    var r = first(&a)\n    if(*r != 41) { return 1 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "origin_inferred_first", ch, &mut out)
    if(rc != 0) {
        env.error("omitted-binder single-parameter return did not compile/run")
    }
}

@test
func origin_inferred_multi_param_union(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "func pick(x : &int, y : &int) : &int { return x }\nfunc pick_second(x : &int, y : &int) : &int { return y }\npublic func main() : int {\n    var a = 11\n    var b = 22\n    var r = pick(&a, &b)\n    var s = pick_second(&a, &b)\n    if(*r != 11 || *s != 22) { return 1 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "origin_inferred_pick", ch, &mut out)
    if(rc != 0) {
        env.error("omitted-binder multi-parameter union return did not compile/run")
    }
}

@test
func origin_inferred_slice_shorten(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "using std::vector;\nfunc shorten(xs : &[int]) : &[int] { return xs }\npublic func main() : int {\n    var v = vector<int>()\n    v.push(7)\n    v.push(8)\n    var s = shorten(v.as_span())\n    if(s.size() != 2) { return 1 }\n    if(s[0] != 7 || s[1] != 8) { return 2 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "origin_inferred_shorten", ch, &mut out)
    if(rc != 0) {
        env.error("omitted-binder slice shorten did not compile/run")
    }
}

@test
func origin_explicit_lifetimes_still_compile(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "func <'a> keep(x : &'a int) : &'a int { return x }\nfunc <'a, 'b> with_bound(x : &'a int, y : &'b int) : &'b int where 'a : 'b { return y }\nfunc <T> keep_static(x : T) : int where T: 'static { return 0 }\npublic func main() : int {\n    var a = 9\n    var r = keep(&a)\n    var b = 12\n    var s = with_bound(&a, &b)\n    if(*r != 9 || *s != 12) { return 1 }\n    if(keep_static(1) != 0) { return 2 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "origin_explicit_lifetime_compat", ch, &mut out)
    if(rc != 0) {
        env.error("explicit lifetime syntax is no longer accepted")
    }
}

@test
func origin_from_narrow_api_leading_and_trailing(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "@from(x)\nfunc keep_first(x : &int, y : &int) : &int { return x }\nfunc keep_second(x : &int, y : &int) : &int @from(y) { return y }\n@from(\"x\")\nfunc quoted(x : &int, y : &int) : &int { return x }\npublic func main() : int {\n    var a = 31\n    var b = 32\n    var r = keep_first(&a, &b)\n    var s = keep_second(&a, &b)\n    var t = quoted(&a, &b)\n    if(*r != 31 || *s != 32 || *t != 31) { return 1 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "origin_from_narrow", ch, &mut out)
    if(rc != 0) {
        env.error("@from narrow origin metadata did not compile/run")
    }
}

@test
func origin_from_static_origin(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "@from(static)\nfunc literal_text() : &str { return \"hello\" }\nfunc static_text() : &'static str { return \"static\" }\npublic func main() : int {\n    var s = literal_text()\n    var t = static_text()\n    if(s.size() != 5 || t.size() != 6) { return 1 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "origin_from_static", ch, &mut out)
    if(rc != 0) {
        env.error("@from(static) static origin did not compile/run")
    }
}

@test
func origin_methods_and_self(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "struct Box {\n    var value : int\n    func get(&self) : &int { return &self.value }\n    @from(self)\n    func get_named(&self) : &int { return &self.value }\n}\npublic func main() : int {\n    var b = Box { value : 17 }\n    if(*b.get() != 17) { return 1 }\n    if(*b.get_named() != 17) { return 2 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "origin_method_self", ch, &mut out)
    if(rc != 0) {
        env.error("methods with &self and inferred/@from(self) origins failed")
    }
}

@test
func origin_generic_copy_preserves_metadata(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "@from(x)\nfunc <T> pick_g(x : &T, y : &T) : &T { return x }\nfunc <T> union_g(x : &T, y : &T) : &T { return y }\npublic func main() : int {\n    var a = 5\n    var b = 6\n    var r = pick_g<int>(&a, &b)\n    var s = union_g<int>(&a, &b)\n    if(*r != 5 || *s != 6) { return 1 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "origin_generic_metadata", ch, &mut out)
    if(rc != 0) {
        env.error("generic origin metadata was not preserved across instantiation")
    }
}
