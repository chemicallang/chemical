// Move Semantics Negative Tests
// Tests that the compiler correctly enforces move semantics.

@test
func neg_move_after_use(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct S {\n    var x : int\n    @delete\n    func delete(&mut self) { }\n}\nfunc main() {\n    var a = S { x : 1 }\n    var b = a\n    var c = a\n}\n"
    expect_compile_error(env, "move_after_use", ch, "SAFE-MOVE-001")
}

@test
func neg_move_non_struct_to_struct(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct S {\n    var x : int\n    @delete\n    func delete(&mut self) { }\n}\nfunc main() {\n    var a = 42\n    var b : S = a\n}\n"
    expect_compile_error(env, "move_non_struct_to_struct", ch, "does not satisfy")
}

@test
func neg_move_twice(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct S {\n    var x : int\n    @delete\n    func delete(&mut self) { }\n}\nfunc main() {\n    var a = S { x : 1 }\n    var b = a\n    var c = a\n}\n"
    expect_compile_error(env, "move_twice", ch, "SAFE-MOVE-001")
}

@test
func neg_use_after_move_has_code(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct S {\n    var x : int\n    @delete\n    func delete(&mut self) { }\n}\nfunc main() {\n    var a = S { x : 1 }\n    var b = a\n    var c = a.x\n}\n"
    expect_compile_error(env, "use_after_move_code", ch, "SAFE-MOVE-001")
}

@test
func neg_move_twice_has_code(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct S {\n    var x : int\n    @delete\n    func delete(&mut self) { }\n}\nfunc main() {\n    var a = S { x : 1 }\n    var b = a\n    var c = a\n}\n"
    expect_compile_error(env, "move_twice_code", ch, "SAFE-MOVE-001")
}

@test
func neg_zeroed_with_dtor(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct S {\n    var x : int\n    @delete\n    func delete(&mut self) { }\n}\nfunc main() {\n    var s = zeroed<S>()\n}\n"
    expect_compile_error(env, "zeroed_with_dtor", ch, "SAFE-ZERO-001")
}

@test
func neg_move_into_fun_twice(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct S {\n    var x : int\n    @delete\n    func delete(&mut self) { }\n}\nfunc consume(s : S) { }\nfunc main() {\n    var a = S { x : 1 }\n    consume(a)\n    consume(a)\n}\n"
    expect_compile_error(env, "move_into_fn_twice", ch, "SAFE-MOVE-001")
}

@test
func neg_deref_non_copy_generic(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // De-referencing a `*T` where `T` is a generic parameter that is not `Copy`
    // is rejected (the value would be copied out of borrowed memory).
    var ch = "struct NonCopy {\n    @delete\n    func delete(&mut self) { }\n}\nfunc <T> get_val(p : *T) : T {\n    return unsafe(*p)\n}\nfunc main() {\n    var n = NonCopy {}\n    var p = &raw n\n    var v = get_val(p)\n}\n"
    expect_compile_error(env, "deref_non_copy_generic", ch, "Copy")
}

@test
func neg_index_non_copy_generic(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // Indexing a `*T` where `T` is a generic parameter that is not `Copy` is rejected
    // (the element would be copied out of borrowed memory). Arrays of destructible
    // element types are supported, so this is the only restricted indexing form.
    var ch = "struct NonCopy {\n    @delete\n    func delete(&mut self) { }\n}\nfunc <T> get_at(p : *T) : T {\n    return unsafe(p[0])\n}\nfunc main() {\n    var n = NonCopy {}\n    var p = &raw n\n    var v = get_at(p)\n}\n"
    expect_compile_error(env, "index_non_copy_generic", ch, "Copy")
}

@test
func array_of_destructible_elements_allowed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // an array of a destructible element type is fine, each element is destroyed
    var ch = "struct DT {\n    var x : int\n    @delete\n    func delete(&mut self) { }\n}\npublic func main() : int {\n    var a = DT { x : 1 }\n    var b = DT { x : 2 }\n    var arr : [2]DT = [a, b]\n    return arr[0].x\n}\n"
    expect_compile_success(env, "array_of_destructible_elements_allowed", ch)
}

@test
func move_out_of_array_dynamic_index_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // A small array of directly destructible elements selects the scalar
    // element flag at runtime; the move is safe once the array is initialized.
    var ch = "struct DT {\n    var x : int\n    @delete\n    func delete(&mut self) { }\n}\npublic func main() : int {\n    var arr : [2]DT = [DT { x : 1 }, DT { x : 2 }]\n    var idx = 0\n    var moved = arr[idx]\n    return moved.x\n}\n"
    expect_compile_success(env, "move_out_of_array_dynamic", ch)
}

@test
func move_generated_glue_small_array_dynamic_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // A small array of generated-glue elements selects the element row at
    // runtime and clears all of its leaf flags.
    var ch = "using std::string\nstruct S {\n    var a : string\n    var b : string\n}\npublic func main() : int {\n    var arr : [2]S = [S { a : string(\"a\"), b : string(\"b\") }, S { a : string(\"c\"), b : string(\"d\") }]\n    var i = 0\n    var moved = arr[i]\n    return 0\n}\n"
    expect_compile_success_with_mod(env, "move_glue_small_array_dynamic", ch, NEG_MOD_STD_CORE)
}

@test
func partial_small_array_dynamic_read_is_allowed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct DT {\n    var x : int\n    @delete func delete(&mut self) { }\n}\npublic func main() : int {\n    unsafe {\n        var arr : [2]DT\n        var i = 0\n        arr[i] = DT { x : 1 }\n        return arr[i].x\n    }\n}\n"
    expect_compile_success(env, "read_partial_small_array_dynamic", ch)
}

@test
func neg_uninitialized_large_array_dynamic_move(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // A dynamic move requires a fully initialized large array; the move
    // checker cannot prove individual runtime elements live.
    var ch = "struct DT {\n    var x : int\n    @delete func delete(&mut self) { }\n}\npublic func main() : int {\n    unsafe {\n        var arr : [100]DT\n        var i = 0\n        var moved = arr[i]\n    }\n    return 0\n}\n"
    expect_compile_error(env, "uninit_large_array_dynamic_move", ch, "SAFE-INIT-001")
}

@test
func move_out_of_array_constant_index_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct DT {\n    var x : int\n    @delete\n    func delete(&mut self) { }\n}\npublic func main() : int {\n    var arr : [2]DT = [DT { x : 1 }, DT { x : 2 }]\n    var moved = arr[0]\n    return moved.x\n}\n"
    expect_compile_success(env, "move_out_of_array_constant", ch)
}

@test
func neg_move_out_of_const_array_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct DT {\n    var x : int\n    @delete\n    func delete(&mut self) { }\n}\npublic func main() : int {\n    const arr : [2]DT = [DT { x : 1 }, DT { x : 2 }]\n    var moved = arr[0]\n    return moved.x\n}\n"
    expect_compile_error(env, "move_out_of_const_array", ch, "SAFE-MOVE-001")
}

@test
func neg_move_out_of_global_array_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct DT {\n    var x : int\n    @delete\n    func delete(&mut self) { }\n}\n@thread_local var arr : [2]DT = [DT { x : 1 }, DT { x : 2 }]\npublic func main() : int {\n    var moved = arr[0]\n    return moved.x\n}\n"
    expect_compile_error(env, "move_out_of_global_array", ch, "SAFE-MOVE-001")
}

@test
func move_out_of_array_field_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct DT {\n    var x : int\n    @delete\n    func delete(&mut self) { }\n}\nstruct S { var arr : [2]DT }\npublic func main() : int {\n    var s = S { arr : [DT { x : 1 }, DT { x : 2 }] }\n    var moved = s.arr[0]\n    return moved.x\n}\n"
    expect_compile_success(env, "move_out_of_array_field", ch)
}

@test
func neg_move_out_of_const_array_field_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct DT {\n    var x : int\n    @delete\n    func delete(&mut self) { }\n}\nstruct S { var arr : [2]DT }\npublic func main() : int {\n    const s = S { arr : [DT { x : 1 }, DT { x : 2 }] }\n    var moved = s.arr[0]\n    return moved.x\n}\n"
    expect_compile_error(env, "move_out_of_const_array_field", ch, "SAFE-MOVE-001")
}

@test
func neg_move_out_of_array_field_through_reference_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct DT {\n    var x : int\n    @delete\n    func delete(&mut self) { }\n}\nstruct S { var arr : [2]DT }\nfunc steal(s : &S) : DT {\n    return s.arr[0]\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "move_out_of_array_field_ref", ch, "SAFE-MOVE-001")
}

@test
func neg_move_out_of_array_parameter_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct DT {\n    var x : int\n    @delete\n    func delete(&mut self) { }\n}\nfunc take(arr : [2]DT) : DT {\n    return arr[0]\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "move_out_of_array_parameter", ch, "SAFE-MOVE-001")
}

@test
func move_out_of_temporary_array_field_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct DT {\n    var x : int\n    @delete\n    func delete(&mut self) { }\n}\nstruct S { var arr : [2]DT }\nfunc make() : S { return S { arr : [DT { x : 1 }, DT { x : 2 }] } }\npublic func main() : int {\n    var moved = make().arr[0]\n    return moved.x\n}\n"
    expect_compile_success(env, "move_out_of_temporary_array_field", ch)
}

@test
func move_out_of_temporary_array_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct DT {\n    var x : int\n    @delete\n    func delete(&mut self) { }\n}\nfunc make() : [2]DT { return [DT { x : 1 }, DT { x : 2 }] }\npublic func main() : int {\n    var moved = make()[0]\n    return moved.x\n}\n"
    expect_compile_success(env, "move_out_of_temporary_array", ch)
}

@test
func array_index_copy_is_allowed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var arr : [2]int = [1, 2]\n    var idx = 0\n    var copied = arr[idx]\n    return copied\n}\n"
    expect_compile_success(env, "array_index_copy_allowed", ch)
}

@test
func neg_move_unknown_type(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct S {\n    var x : int\n    @delete\n    func delete(&mut self) { }\n}\nfunc main() {\n    var a = S { x : 1 }\n    var b = a\n    b = a\n}\n"
    expect_compile_error(env, "move_unknown", ch, "SAFE-MOVE-001")
}

@test
func neg_unsafe_does_not_disable_init(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // unsafe(...) is a marker for inherently unchecked operations. It must not
    // disable definite-assignment/ownership checking, so the MIR dataflow still
    // rejects moving the uninitialized destructor-bearing value.
    var ch = "struct S {\n    var x : int\n    @delete\n    func delete(&mut self) { }\n}\npublic func main() : int {\n    unsafe {\n        var a : S\n        var b = a\n        return b.x\n    }\n}\n"
    expect_compile_error(env, "unsafe_does_not_disable_init", ch, "SAFE-INIT-001")
}

@test
func neg_conditional_init_use_errors(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct S {\n    var x : int\n    @delete\n    func delete(&mut self) { }\n}\npublic func main() : int {\n    unsafe {\n        var cond = true\n        var s : S\n        if(cond) { s = S { x : 1 } }\n        return s.x\n    }\n}\n"
    expect_compile_error(env, "conditional_init_use", ch, "SAFE-MOVE-001")
}

@test
func conditional_init_without_use_is_allowed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct S {\n    var x : int\n    @delete\n    func delete(&mut self) { }\n}\npublic func main() : int {\n    unsafe {\n        var cond = true\n        var s : S\n        if(cond) { s = S { x : 1 } }\n        return 0\n    }\n}\n"
    expect_compile_success(env, "conditional_init_ok", ch)
}

@test
func neg_constant_array_index_out_of_bounds(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var a : [3]int\n    a[3] = 1\n    return 0\n}\n"
    expect_compile_error(env, "array_oob", ch, "SAFE-BOUNDS-001")
}

@test
func constant_array_index_in_bounds_is_allowed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "public func main() : int {\n    var a : [3]int\n    a[2] = 1\n    return a[2]\n}\n"
    expect_compile_success(env, "array_in_bounds", ch)
}

// â”€â”€ partial initialization (S3.1c) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

@test
func partial_owned_field_init_is_allowed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // A struct with generated drop glue can be built field by field: every
    // owned field carries its own drop flag, so only the initialized ones are
    // destroyed at scope exit.
    var ch = "using std::string\nstruct S {\n    var a : string\n    var b : string\n}\npublic func main() : int {\n    unsafe {\n        var s : S\n        s.a = string(\"x\")\n        s.b = string(\"y\")\n    }\n    return 0\n}\n"
    expect_compile_success_with_mod(env, "partial_owned_field_init_ok", ch, NEG_MOD_STD_CORE)
}

@test
func neg_move_partially_initialized_user_dtor(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // A user-destructor local may be built field by field (a constructor
    // pattern), but it must not be moved as a whole while an owned field is
    // still uninitialized.
    var ch = "using std::string\nstruct S {\n    var a : string\n    var b : string\n    @delete func delete(&mut self) { }\n}\nfunc take(s : S) { }\npublic func main() : int {\n    unsafe {\n        var s : S\n        s.a = string(\"x\")\n        take(s)\n    }\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "move_partial_user_dtor", ch, "SAFE-INIT-001", NEG_MOD_STD_CORE)
}

@test
func partial_init_user_dtor_constructor_ok(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // The hand-written constructor pattern: build a local field by field and
    // return it (moved as a whole) once every owned field is initialized.
    var ch = "using std::string\nstruct S {\n    var a : string\n    var b : string\n    @delete func delete(&mut self) { }\n}\nfunc make() : S {\n    unsafe {\n        var s : S\n        s.a = string(\"x\")\n        s.b = string(\"y\")\n        return s\n    }\n}\npublic func main() : int { return 0 }\n"
    expect_compile_success_with_mod(env, "user_dtor_constructor_ok", ch, NEG_MOD_STD_CORE)
}

@test
func partial_owned_field_init_after_whole_value_is_allowed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using std::string\nstruct S {\n    var a : string\n    var b : string\n}\npublic func main() : int {\n    var s = S { a : string(\"x\"), b : string(\"y\") }\n    s.a = string(\"z\")\n    return s.a.size() as int\n}\n"
    expect_compile_success_with_mod(env, "partial_after_whole_ok", ch, NEG_MOD_STD_CORE)
}

@test
func partial_array_element_init_is_allowed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // A bare fixed array of destructible elements can be filled by constant
    // index; each element has its own drop flag.
    var ch = "struct DT {\n    var x : int\n    @delete func delete(&mut self) { }\n}\npublic func main() : int {\n    unsafe {\n        var arr : [2]DT\n        arr[0] = DT { x : 1 }\n    }\n    return 0\n}\n"
    expect_compile_success(env, "partial_array_element_init_ok", ch)
}

@test
func partial_large_array_element_init_is_allowed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // Large arrays of directly destructible elements use a bool flag block,
    // so constant-index initialization keeps working past the old 64-element
    // scalar-flag limit.
    var ch = "struct DT {\n    var x : int\n    @delete func delete(&mut self) { }\n}\npublic func main() : int {\n    unsafe {\n        var arr : [100]DT\n        arr[0] = DT { x : 1 }\n        arr[99] = DT { x : 2 }\n    }\n    return 0\n}\n"
    expect_compile_success(env, "partial_large_array_init_ok", ch)
}

@test
func partial_large_array_dynamic_index_is_allowed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // A large array has per-element runtime flags, so a dynamic write may
    // initialize one element of an otherwise uninitialized array. The array
    // remains partially initialized for whole-array reads/moves.
    var ch = "struct DT {\n    var x : int\n    @delete func delete(&mut self) { }\n}\npublic func main() : int {\n    unsafe {\n        var arr : [100]DT\n        var i = 0\n        arr[i] = DT { x : 1 }\n    }\n    return 0\n}\n"
    expect_compile_success(env, "partial_large_array_dynamic_index", ch)
}

@test
func neg_move_partially_initialized_generated_glue_array(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // A generated-glue element owns several leaf flags, so a dynamic move from
    // a partially initialized array cannot prove the whole element live.
    var ch = "using std::string\nstruct S {\n    var a : string\n    var b : string\n}\npublic func main() : int {\n    unsafe {\n        var arr : [100]S\n        var i = 3\n        arr[i] = S { a : string(\"a\"), b : string(\"b\") }\n        var moved = arr[i]\n        return moved.a.size() as int\n    }\n}\n"
    expect_compile_error_with_mod(env, "move_partial_glue_array_dynamic", ch, "SAFE-MOVE-001", NEG_MOD_STD_CORE)
}

@test
func two_dynamic_indices_generated_glue_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // Small/small generated-glue elements use runtime row+leaf selection.
    var ch = "using std::string\nstruct S {\n    var a : string\n    var b : string\n}\npublic func main() : int {\n    unsafe {\n        var arr : [2][2]S\n        var i = 1\n        var j = 1\n        arr[i][j] = S { a : string(\"a\"), b : string(\"b\") }\n    }\n    return 0\n}\n"
    expect_compile_success_with_mod(env, "two_dynamic_glue", ch, NEG_MOD_STD_CORE)
}

@test
func dynamic_outer_constant_inner_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct DT {\n    var x : int\n    @delete func delete(&mut self) { }\n}\npublic func main() : int {\n    var arr : [2][2]DT\n    arr[0][0] = DT { x : 1 }\n    arr[0][1] = DT { x : 2 }\n    arr[1][0] = DT { x : 3 }\n    arr[1][1] = DT { x : 4 }\n    var i = 1\n    var moved = arr[i][0]\n    return moved.x\n}\n"
    expect_compile_success(env, "two_dynamic_constant_inner", ch)
}

@test
func neg_three_dimensional_dynamic_middle(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // A runtime index before a constant middle index and a runtime final index
    // is not represented by the two-dimensional selector.
    var ch = "struct DT {\n    var x : int\n    @delete func delete(&mut self) { }\n}\npublic func main() : int {\n    var arr : [2][2][2]DT\n    arr[1][0][1] = DT { x : 1 }\n    var i = 1\n    var moved = arr[i][0][1]\n    return moved.x\n}\n"
    expect_compile_error(env, "three_dynamic_middle", ch, "SAFE-MOVE-004")
}

@test
func dynamic_read_generated_glue_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // The runtime row/template check covers every leaf at runtime.
    var ch = "using std::string\nstruct S {\n    var a : string\n    var b : string\n}\npublic func main() : int {\n    unsafe {\n        var arr : [2]S\n        var i = 0\n        arr[i] = S { a : string(\"a\"), b : string(\"b\") }\n        var k = 1\n        return arr[k].a.size() as int\n    }\n}\n"
    expect_compile_success_with_mod(env, "dynamic_read_glue", ch, NEG_MOD_STD_CORE)
}

@test
func partial_large_array_dynamic_read_is_allowed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct DT {\n    var x : int\n    @delete func delete(&mut self) { }\n}\npublic func main() : int {\n    unsafe {\n        var arr : [100]DT\n        var i = 0\n        arr[i] = DT { x : 1 }\n        return arr[i].x\n    }\n}\n"
    expect_compile_success(env, "read_partial_large_array_dynamic", ch)
}

@test
func neg_move_partially_initialized_large_array_whole(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // A partially initialized array cannot be moved as a whole; the runtime
    // flags only describe individual elements.
    var ch = "struct DT {\n    var x : int\n    @delete func delete(&mut self) { }\n}\npublic func main() : int {\n    unsafe {\n        var arr : [100]DT\n        var i = 0\n        arr[i] = DT { x : 1 }\n        var whole = arr\n    }\n    return 0\n}\n"
    expect_compile_error(env, "move_partial_large_array_whole", ch, "SAFE-MOVE-001")
}

@test
func partial_large_array_nested_field_write_is_allowed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // A large generated-glue array keeps per-leaf flags. Initializing one leaf
    // of one element is allowed; only the initialized leaves are dropped, so
    // the uninitialized sibling is never destroyed.
    var ch = "struct DT {\n    var x : int\n    @delete func delete(&mut self) { }\n}\nstruct S {\n    var a : DT\n    var b : DT\n}\npublic func main() : int {\n    unsafe {\n        var arr : [100]S\n        arr[0].a = DT { x : 1 }\n    }\n    return 0\n}\n"
    expect_compile_success(env, "partial_large_array_nested_field", ch)
}

@test
func partial_small_array_dynamic_index_is_allowed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // A small array of directly destructible elements has one scalar flag per
    // element; the lowering selects the runtime flag, so a dynamic write may
    // initialize one element of an uninitialized array.
    var ch = "struct DT {\n    var x : int\n    @delete func delete(&mut self) { }\n}\npublic func main() : int {\n    unsafe {\n        var arr : [2]DT\n        var i = 0\n        arr[i] = DT { x : 1 }\n    }\n    return 0\n}\n"
    expect_compile_success(env, "partial_small_array_dynamic_index", ch)
}

@test
func partial_generated_glue_small_array_dynamic_is_allowed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // The runtime row selector arms every leaf flag of the written element.
    var ch = "using std::string\nstruct S {\n    var a : string\n    var b : string\n}\npublic func main() : int {\n    unsafe {\n        var arr : [2]S\n        var i = 0\n        arr[i] = S { a : string(\"a\"), b : string(\"b\") }\n    }\n    return 0\n}\n"
    expect_compile_success_with_mod(env, "partial_glue_small_array_dynamic", ch, NEG_MOD_STD_CORE)
}

@test
func neg_field_write_after_move(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using std::string\nstruct S {\n    var a : string\n    var b : string\n}\npublic func main() : int {\n    var s = S { a : string(\"x\"), b : string(\"y\") }\n    var t = s\n    s.a = string(\"z\")\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "field_write_after_move", ch, "SAFE-MOVE-001", NEG_MOD_STD_CORE)
}

@test
func neg_read_uninitialized_nested_field(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // A chained field read (`s.b.id`) goes through a derived field address;
    // the dataflow must still resolve it to the uninitialized `b` subobject.
    var ch = "struct T {\n    var id : int\n    @delete func delete(&mut self) { }\n}\nstruct S {\n    var a : T\n    var b : T\n}\npublic func main() : int {\n    unsafe {\n        var s : S\n        s.a = T { id : 1 }\n        return s.b.id\n    }\n}\n"
    expect_compile_error(env, "read_uninit_nested_field", ch, "SAFE-INIT-001")
}

@test
func neg_read_uninitialized_grandchild_field(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // A nested write through a derived field address must not initialize the
    // sibling leaf; reading the sibling is still an uninitialized read.
    var ch = "struct T {\n    var id : int\n    @delete func delete(&mut self) { }\n}\nstruct Inner {\n    var a : T\n    var b : T\n}\nstruct Outer {\n    var inner : Inner\n}\npublic func main() : int {\n    unsafe {\n        var o : Outer\n        o.inner.a = T { id : 1 }\n        return o.inner.b.id\n    }\n}\n"
    expect_compile_error(env, "read_uninit_grandchild", ch, "SAFE-INIT-001")
}

@test
func nested_field_init_is_allowed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct T {\n    var id : int\n    @delete func delete(&mut self) { }\n}\nstruct Inner {\n    var a : T\n    var b : T\n}\nstruct Outer {\n    var inner : Inner\n}\npublic func main() : int {\n    unsafe {\n        var o : Outer\n        o.inner.a = T { id : 1 }\n        o.inner.b = T { id : 2 }\n        return o.inner.b.id\n    }\n}\n"
    expect_compile_success(env, "nested_field_init_ok", ch)
}

@test
func neg_return_partially_initialized(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct T {\n    var id : int\n    @delete func delete(&mut self) { }\n}\nstruct S {\n    var a : T\n    var b : T\n}\nfunc make() : S {\n    unsafe {\n        var s : S\n        s.a = T { id : 1 }\n        return s\n    }\n}\npublic func main() : int { return 0 }\n"
    expect_compile_error(env, "return_partially_initialized", ch, "SAFE-INIT-001")
}

@test
func full_field_init_is_returnable(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct T {\n    var id : int\n    @delete func delete(&mut self) { }\n}\nstruct S {\n    var a : T\n    var b : T\n}\nfunc make() : S {\n    unsafe {\n        var s : S\n        s.a = T { id : 1 }\n        s.b = T { id : 2 }\n        return s\n    }\n}\npublic func main() : int { return make().b.id }\n"
    expect_compile_success(env, "full_field_init_returnable", ch)
}

@test
func scalar_field_init_of_owned_free_local_is_allowed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // A destructor-bearing type with no owned fields can still be initialized
    // by hand (the `var s : string; s.state = ...` pattern in std): ownership
    // has nothing to track, so the value is usable after a field write.
    var ch = "struct C {\n    var x : int\n    @delete func delete(&mut self) { }\n}\npublic func main() : int {\n    unsafe {\n        var c : C\n        c.x = 5\n        return c.x\n    }\n}\n"
    expect_compile_success(env, "scalar_field_init_ok", ch)
}


@test
func consuming_self_through_a_pointer_is_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // A by-value `self` is a move. Moving it out of a borrowed place would let
    // the pointee's owner destroy it later as well, so the shape is rejected
    // instead of double-dropping at runtime.
    var ch = "struct S {\n    var id : int\n    @delete func delete(&self) { }\n    func consume(self) : int { return self.id }\n}\npublic func main() : int {\n    unsafe {\n        var s = S { id : 1 }\n        var p = &raw mut s\n        return (*p).consume()\n    }\n}\n"
    expect_compile_error(env, "consuming_self_through_pointer", ch, "destructible struct")
}

@test
func consuming_self_by_value_binding_is_allowed(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "struct S {\n    var id : int\n    @delete func delete(&self) { }\n    func consume(self) : int { return self.id }\n}\npublic func main() : int {\n    unsafe {\n        var s = S { id : 1 }\n        return s.consume()\n    }\n}\n"
    expect_compile_success(env, "consuming_self_by_value_ok", ch)
}

@test
func move_field_out_of_a_pointer_field_is_rejected(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // Reading a destructor-bearing field out of a pointee would move it away
    // while the pointee's owner still destroys it; the drop flag cannot be
    // reached through the pointer, so the shape is rejected instead of being
    // lowered into a copy that frees the buffer twice. Moving a *local's* field
    // (reached through a place, not a pointer) is tracked and allowed.
    var ch = "using std::string\nstruct P {\n    var text : string\n}\npublic func main() : int {\n    var a = P { text : string(\"a\") }\n    var b = P { text : string(\"b\") }\n    var pa = &raw mut a\n    var pb = &raw mut b\n    unsafe { pa.text = pb.text }\n    return 0\n}\n"
    expect_compile_error_with_mod(env, "move_field_out_of_pointer_field", ch, "SAFE-MOVE-004", NEG_MOD_STD_CORE)
}

@test
func move_local_field_through_a_pointer_compiles(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    var ch = "using std::string\nstruct P {\n    var text : string\n}\npublic func main() : int {\n    var dst = P { text : string() }\n    var p = &raw mut dst\n    unsafe {\n        var local = P { text : string(\"abcdefghij\") }\n        p.text = local.text\n    }\n    return dst.text.size() as int\n}\n"
    expect_compile_success_with_mod(env, "move_local_field_through_pointer", ch, NEG_MOD_STD_CORE)
}

@test
func neg_move_destructured_payload_field_twice(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // A field moved out of a pattern-bound payload is tracked on the payload's
    // own move path; moving the same field again would transfer the same value
    // twice (a double free at scope exit).
    var ch = "struct Owned {\n    var x : int\n    @delete\n    func delete(&mut self) { }\n}\nstruct Payload {\n    var owned : Owned\n    var count : int\n}\nvariant Holder {\n    Full(p : Payload)\n    Empty()\n}\npublic func main() : int {\n    var b = Holder.Full(Payload { owned : Owned { x : 1 }, count : 2 })\n    var Full(h) = b else return 1\n    var a = h.owned\n    var c = h.owned\n    return a.x + c.x\n}\n"
    expect_compile_error(env, "move_payload_field_twice", ch, "SAFE-MOVE-001")
}

@test
func neg_move_field_of_nested_variant_payload(env : &mut TestEnv) {
    unsafe { mkdir(NEG_WORK_DIR, 0o777 as uint) }
    // Documented limitation: when the source variant is reached through another
    // aggregate's field (`wrapper.h`), the payload has no single owned-local
    // scope entry to belong to, so moving one of its fields is rejected with
    // SAFE-MOVE-004 instead of being lowered unsafely. Moving the variant into
    // a local first (`var v = wrapper.h`) is the supported shape.
    var ch = "struct Owned {\n    var x : int\n    @delete\n    func delete(&mut self) { }\n}\nstruct Payload {\n    var owned : Owned\n    var count : int\n}\nvariant Holder {\n    Full(p : Payload)\n    Empty()\n}\nstruct Wrapper {\n    var h : Holder\n}\npublic func main() : int {\n    var w = Wrapper { h : Holder.Full(Payload { owned : Owned { x : 1 }, count : 2 }) }\n    var Full(h) = w.h else return 1\n    var a = h.owned\n    return a.x\n}\n"
    expect_compile_error(env, "move_field_nested_variant_payload", ch, "SAFE-MOVE-004")
}
