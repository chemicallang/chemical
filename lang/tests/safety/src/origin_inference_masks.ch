// A1.1 MIR origin-mask summaries and enforcement (positive/run tests).
// Exercises inferred-union call-site loan retention, `@from` narrowing,
// `@from(..., static)`, aggregate/field returns, explicit lifetime
// compatibility, and unlisted-argument mutation under `@from(x)`.

using std::string;

@test
func origin_mask_inferred_union_call_site(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "func pick(x : &int, y : &int) : &int { return x }\nfunc pick_second(x : &int, y : &int) : &int { return y }\npublic func main() : int {\n    var a = 11\n    var b = 22\n    var r = pick(&a, &b)\n    var s = pick_second(&a, &b)\n    // Reading both inputs while the union result is live is allowed.\n    if(*r != 11 || *s != 22 || a != 11 || b != 22) { return 1 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "origin_mask_inferred_union_site", ch, &mut out)
    if(rc != 0) {
        env.error("inferred-union call-site result test did not compile/run")
    }
}

@test
func origin_mask_inferred_slice_and_aggregate(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "using std::vector;\nfunc shorten(xs : &[int]) : &[int] { return xs }\nstruct Pair { var a : int; var b : int }\nfunc second_field(x : &Pair, y : &Pair) : &int { return &y.b }\npublic func main() : int {\n    var v = vector<int>()\n    v.push(7)\n    v.push(8)\n    var s = shorten(v.as_span())\n    if(s.size() != 2 || s[0] != 7 || s[1] != 8) { return 1 }\n    var p = Pair { a : 1, b : 2 }\n    var q = Pair { a : 3, b : 4 }\n    var r = second_field(&p, &q)\n    if(*r != 4) { return 2 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "origin_mask_slice_aggregate", ch, &mut out)
    if(rc != 0) {
        env.error("inferred slice/aggregate origin test did not compile/run")
    }
}

@test
func origin_mask_from_narrow_unlisted_mutation(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "@from(x)\nfunc keep(x : &mut int, y : &mut int) : &mut int { return x }\npublic func main() : int {\n    var a = 1\n    var b = 2\n    var r = keep(&mut a, &mut b)\n    var q = &mut b\n    *q = 9\n    *r = 7\n    if(a != 7 || b != 9) { return 1 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "origin_mask_from_narrow_mutation", ch, &mut out)
    if(rc != 0) {
        env.error("@from(x) should let unlisted y be mutated while result is live")
    }
}

@test
func origin_mask_from_static_and_mixed(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "@from(static)\nfunc literal_text() : &str { return \"hello\" }\n@from(x, static)\nfunc choose(x : &int, y : &int) : &int { return x }\npublic func main() : int {\n    var a = 5\n    var b = 6\n    var s = literal_text()\n    var r = choose(&a, &b)\n    if(s.size() != 5 || *r != 5) { return 1 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "origin_mask_static_mixed", ch, &mut out)
    if(rc != 0) {
        env.error("@from(static)/@from(x, static) origin test did not compile/run")
    }
}

@test
func origin_mask_from_pair_field_and_explicit(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "struct Pair { var a : int; var b : int }\n@from(x)\nfunc first_field(x : &Pair, y : &Pair) : &int { return &x.a }\nfunc <'a> keep_lifetime(x : &'a int, y : &int) : &'a int { return x }\npublic func main() : int {\n    var p = Pair { a : 3, b : 4 }\n    var q = Pair { a : 5, b : 6 }\n    var r = first_field(&p, &q)\n    var x = 40\n    var y = 50\n    var s = keep_lifetime(&x, &y)\n    if(*r != 3 || *s != 40) { return 1 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "origin_mask_pair_explicit", ch, &mut out)
    if(rc != 0) {
        env.error("@from pair field / explicit lifetime compatibility failed")
    }
}

@test
func origin_mask_from_pair_returning_x(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "struct Pair { var a : int; var b : int }\n@from(x)\nfunc pick_pair(x : &Pair, y : &Pair) : &Pair { return x }\npublic func main() : int {\n    var p = Pair { a : 7, b : 8 }\n    var q = Pair { a : 9, b : 10 }\n    var r = pick_pair(&p, &q)\n    if(r.a != 7 || r.b != 8) { return 1 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "origin_mask_pair_return_x", ch, &mut out)
    if(rc != 0) {
        env.error("@from(x) returning x from pair/aggregate failed")
    }
}

@test
func origin_mask_from_multi_union_return(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "@from(x, y)\nfunc either(x : &int, y : &int) : &int { if(*x != 0) { return x } return y }\npublic func main() : int {\n    var a = 12\n    var b = 13\n    var r = either(&a, &b)\n    if(*r != 12) { return 1 }\n    var c = 0\n    var s = either(&c, &b)\n    if(*s != 13) { return 2 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "origin_mask_multi_union", ch, &mut out)
    if(rc != 0) {
        env.error("@from(x, y) multi-origin union test did not compile/run")
    }
}

@test
func origin_mask_from_variant_payload_return(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "variant V { Present(r : &mut int); Absent() }\n@from(x)\nfunc pick(x : &mut int, y : &mut int) : V { return V.Present(x) }\npublic func main() : int {\n    var a = 41\n    var b = 42\n    var v = pick(&mut a, &mut b)\n    if(v is V.Present) {\n        var Present(r) = v else return 1\n        var q = &mut b\n        *q = 9\n        *r = 7\n        if(a != 7 || b != 9) { return 2 }\n    } else { return 3 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "origin_mask_variant_from_payload", ch, &mut out)
    if(rc != 0) {
        env.error("@from(x) variant payload return did not compile/run")
    }
}

@test
func origin_mask_inferred_variant_payload_return(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "variant V { Present(r : &mut int); Absent() }\nfunc pick(x : &mut int) : V { return V.Present(x) }\npublic func main() : int {\n    var a = 33\n    var v = pick(&mut a)\n    if(v is V.Present) {\n        var Present(r) = v else return 1\n        if(*r != 33) { return 2 }\n    } else { return 3 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "origin_mask_inferred_variant_payload", ch, &mut out)
    if(rc != 0) {
        env.error("inferred variant payload return did not compile/run")
    }
}

@test
func origin_mask_variant_legacy_lifetime(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "variant VLegacy<'a> { Present(r : &'a mut int); Absent() }\nfunc <'a> pick_legacy(x : &'a mut int, y : &'a mut int) : VLegacy<'a> { return VLegacy.Present(x) }\npublic func main() : int {\n    var c = 7\n    var d = 8\n    var lv = pick_legacy(&mut c, &mut d)\n    if(lv is VLegacy.Present) {\n        var Present(lr) = lv else return 1\n        if(*lr != 7) { return 2 }\n    } else { return 3 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "origin_mask_variant_legacy", ch, &mut out)
    if(rc != 0) {
        env.error("legacy lifetime variant return is no longer accepted")
    }
}


@test
func static_reference_not_borrow_origin(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "using std::Option\nusing std::Result\nusing std::Unit\nusing std::string_view\n@direct_init\nstruct SourceLocation { var file : &'static str; var line : u32; var col : u32 }\n@direct_init\nstruct UiError { var msg : &'static str; var source_value : Option<SourceLocation>\n    @make\n    func make(msg : &'static str) : UiError { return UiError { msg : msg, source_value : Option.None<SourceLocation>() } }\n}\nvariant ImeEvent { Preedit(text : string_view, caret : u32); Commit(text : string_view, rep : u32); Cancel() }\nstruct Ctx { var active : bool\n    @make\n    func make() : Ctx { return Ctx { active : true } }\n    func ime(&mut self, ev : ImeEvent) : Result<Unit,UiError> {\n        if(!self.active){return Result.Err<Unit,UiError>(UiError.make(\"no edit state\"))}\n        return Result.Ok<Unit,UiError>(Unit())\n    }\n    func cancel(&mut self) : Result<Unit,UiError> {\n        if(!self.active){return Result.Err<Unit,UiError>(UiError.make(\"no edit state\"))}\n        return self.ime(ImeEvent.Cancel())\n    }\n}\npublic func main() : int { var c = Ctx.make(); var r = c.cancel(); if(r is Result.Err) { return 1 } return 0 }\n"
    var out = string()
    var rc = safety_compile_and_run(env, "static_lifetime_view_wrapper", ch, &mut out)
    if(rc != 0) {
        env.error("static references inside a variant wrapper must not become dynamic borrow origins")
    }
}

@test
func variant_scalar_payload_load_does_not_inherit_view_loan(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "using std::string\nusing std::string_view\nusing std::Result\npublic variant JV { Number(s : string_view); Str(s : string_view) }\nfunc numtext(o : JV) : string {\n    if(!(o is JV.Number)) { return string() }\n    var Number(s) = o else return string()\n    return string(s)\n}\npublic func parse_num(k : string_view) : i64 {\n    var o = JV.Number(k)\n    var text = numtext(o)\n    if(text.size() == 0u) { return 0i64 }\n    var parsed = text.to_i64()\n    if(parsed is Result.Err) { return 0i64 }\n    var Ok(v) = parsed else return 0i64\n    return v\n}\npublic func main() : int { if(parse_num(\"42\") != 42i64) { return 1 } return 0 }\n"
    var out = string()
    var rc = safety_compile_and_run(env, "variant_scalar_payload_load", ch, &mut out)
    if(rc != 0) {
        env.error("loading a scalar payload from a view-carrying variant must not inherit the variant's view loan")
    }
}

@test
func view_carrier_mutable_methods_after_later_view_use(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "using std::string_view\n@direct_init\nstruct S { var name : string_view; var n : i32\n    @make func make() : S { return S { name : \"abc\", n : 1 } }\n    func set_n(&mut self, v : i32) { self.n = v }\n    func get_name(&self) : string_view { return self.name }\n}\npublic func main() : int {\n    var s = S.make()\n    s.set_n(2)\n    var a = s.get_name()\n    var alen = a.size()\n    s.set_n(3)\n    var b = s.get_name()\n    if(alen != 3u || b.size() != 3u || s.n != 3) { return 1 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "view_carrier_mut_methods", ch, &mut out)
    if(rc != 0) {
        env.error("mutable methods on a view-carrying aggregate must not conflict with a later view use")
    }
}
