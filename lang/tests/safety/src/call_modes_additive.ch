// A1.25 optional explicit call-site `move` / `mut` syntax acceptance.
// Positive runtime/compile tests: markers are accepted contextually in call
// argument positions and are parser-only no-ops (identical AST/MIR/C to the
// unmarked call), so results and destructor counts match plain calls.

using std::string;

@test
func call_modes_additive_markers_same_behavior(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "struct S {\n    var x : int\n    @delete func delete(&self) { drops = drops + 1 }\n}\n@thread_local var drops : int = 0\nstruct Holder { var s : S; var v : int }\nfunc one(x : int) : int { return x + 1 }\nfunc two(a : int, b : int) : int { return a * 10 + b }\nfunc add2(a : int, b : int) : int { return a + b }\nfunc <T> ident(v : T) : T { return v }\nfunc consume(s : S) : int { return s.x }\nfunc apply(f : (x : int) => int, v : int) : int { return f(v) }\nstruct Ops {\n    var base : int\n    func combine(&self, a : int, b : int) : int { return self.base + a + b }\n}\npublic func main() : int {\n    var x = 4\n    var y = 5\n    var arr : [2]int = [7, 8]\n    var h = Holder { s : S { x : 11 }, v : 3 }\n    if(one(x) != 5) { return 1 }\n    if(one(move x) != 5) { return 2 }\n    if(one(mut x) != 5) { return 3 }\n    if(two(move x, mut y) != 45) { return 4 }\n    if(two(move x,\n           /* comment */ mut y) != 45) { return 5 }\n    if(one(move\n           x) != 5) { return 6 }\n    if(add2(one(move x), two(mut y, move arr[0])) != 62) { return 7 }\n    if(ident<int>(move x) != 4) { return 8 }\n    if(ident<int>(mut y) != 5) { return 9 }\n    var fp : (x : int) => int = one\n    if(fp(move x) != 5) { return 10 }\n    if(fp(mut x) != 5) { return 11 }\n    if(apply(one, move x) != 5) { return 12 }\n    var ops = Ops { base : 100 }\n    if(ops.combine(move x, mut y) != 109) { return 13 }\n    if(one(move h.s.x) != 12) { return 14 }\n    if(one(move h.v) != 4) { return 15 }\n    if(consume(move h.s) != 11) { return 16 }\n    if(drops != 1) { return 17 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "call_modes_additive_markers", ch, &mut out)
    if(rc != 0) {
        env.error("call-mode markers changed behavior or failed to compile/run")
    }
}

@test
func call_modes_additive_plain_vs_marked_destructor_parity(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "@thread_local var drops : int = 0\nstruct S {\n    var id : int\n    @delete func delete(&self) { drops = drops + 1 }\n}\nfunc consume(s : S) : int { return s.id }\npublic func main() : int {\n    {\n        var a = S { id : 1 }\n        if(consume(a) != 1) { return 1 }\n    }\n    {\n        var b = S { id : 2 }\n        if(consume(move b) != 2) { return 2 }\n    }\n    return drops\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "call_modes_additive_drop_parity", ch, &mut out)
    if(rc != 2) {
        env.error("plain and marked moves must destroy each source exactly once")
    }
}

@test
func call_modes_additive_contextual_identifiers_preserved(env : &mut TestEnv) {
    safety_init_work_dir()
    var ch = "func pair(move : int, mut : int) : int { return move * 10 + mut }\nfunc take(v : int) : int { return v }\nfunc move(v : int) : int { return v + 100 }\nfunc call_move() : int { return move(4) }\nstruct Fields {\n    var move : int\n    var mut : int\n}\nstruct MethodMut {\n    var base : int\n    func mut(&self, v : int) : int { return self.base + v }\n}\nstruct MethodMove {\n    var base : int\n    func move(&self, v : int) : int { return self.base + v }\n}\npublic func main() : int {\n    var move = 2\n    var mut = 3\n    if(pair(move, mut) != 23) { return 1 }\n    if(pair(move, mut) != 23) { return 2 }\n    if(take(move) != 2) { return 3 }\n    if(take(mut) != 3) { return 4 }\n    if(take(move + mut) != 5) { return 5 }\n    if(take(move * mut) != 6) { return 6 }\n    if(call_move() != 104) { return 7 }\n    var fields = Fields { move : 7, mut : 8 }\n    if(fields.move + fields.mut != 15) { return 8 }\n    var mm = MethodMut { base : 7 }\n    if(mm.mut(4) != 11) { return 9 }\n    var mv = MethodMove { base : 5 }\n    if(mv.move(3) != 8) { return 10 }\n    return 0\n}\n"
    var out = string()
    var rc = safety_compile_and_run(env, "call_modes_additive_identifiers", ch, &mut out)
    if(rc != 0) {
        env.error("identifiers/functions/types/fields/methods named move/mut were misparsed")
    }
}
