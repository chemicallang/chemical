// Small SSA helper layer for the effect shaders (rounded/border SDF, line,
// gradient, shadow). It owns id allocation, the shared 128-byte push-constant
// block (8 vec4 members, accessed as 32 floats), FragCoord input, color output
// and the basic float/bool/vec4 emit helpers used by the shader definitions.
using std::vector;

union FxUnion {
    var f : float
    var u : u32
}

func fx_f32_bits(value : float) : u32 {
    unsafe {
        var v : FxUnion
        v.f = value
        return v.u
    }
}

struct FxAsm {
    var m : SpvModule
    var next_id : u32
    var entry_fn : u32
    var void_t : u32
    var func_t : u32
    var f32 : u32
    var bool_t : u32
    var vec2 : u32
    var vec4 : u32
    var i32s : u32
    var pc_struct : u32
    var pc_ptr : u32
    var pc_var : u32
    var pc_f32_ptr : u32
    var mem_idx : [8]u32
    var comp_idx : [4]u32
    var frag_in : u32
    var out_var : u32
    var in_var : u32
    var ptr_in_vec4 : u32
    var ptr_out_vec4 : u32
    var ptr_in_vec2 : u32
    var out_struct : u32
    var ptr_out_struct : u32
    var fzero : u32
    var fhalf : u32
    var fone : u32
    var ftwo : u32
    var fneg_one : u32

    func id(&mut self) : u32 {
        var v = self.next_id
        self.next_id = v + 1u32
        return v
    }

    func const_f(&mut self, value : float) : u32 {
        var cid = self.id()
        self.m.constant(cid, self.f32, fx_f32_bits(value))
        return cid
    }

    func push_index_consts(&mut self) {
        self.i32s = self.id()
        self.m.type_int(self.i32s, 32u32, INT_SIGNED)
        var i : u32 = 0u32
        while(i < 8u32) {
            var cid = self.id()
            self.m.constant(cid, self.i32s, i)
            self.mem_idx[i as usize] = cid
            i = i + 1u32
        }
        i = 0u32
        while(i < 4u32) {
            var cid = self.id()
            self.m.constant(cid, self.i32s, i)
            self.comp_idx[i as usize] = cid
            i = i + 1u32
        }
    }

    func new_fragment() : FxAsm {
        var a = FxAsm {
            m : SpvModule.make(4096u32), next_id : 2u32,
            entry_fn : 0u32, void_t : 0u32, func_t : 0u32, f32 : 0u32,
            bool_t : 0u32, vec2 : 0u32, vec4 : 0u32, i32s : 0u32,
            pc_struct : 0u32, pc_ptr : 0u32, pc_var : 0u32, pc_f32_ptr : 0u32,
            mem_idx : zeroed<[8]u32>(), comp_idx : zeroed<[4]u32>(),
            frag_in : 0u32, out_var : 0u32, in_var : 0u32,
            ptr_in_vec4 : 0u32, ptr_out_vec4 : 0u32, ptr_in_vec2 : 0u32,
            out_struct : 0u32, ptr_out_struct : 0u32,
            fzero : 0u32, fhalf : 0u32, fone : 0u32, ftwo : 0u32, fneg_one : 0u32
        }
        a.entry_fn = a.id()
        a.void_t = a.id()
        a.func_t = a.id()
        a.f32 = a.id()
        a.bool_t = a.id()
        a.vec2 = a.id()
        a.vec4 = a.id()
        a.frag_in = a.id()
        a.out_var = a.id()
        a.ptr_in_vec4 = a.id()
        a.ptr_out_vec4 = a.id()
        a.pc_struct = a.id()
        a.pc_ptr = a.id()
        a.pc_var = a.id()
        a.pc_f32_ptr = a.id()

        a.m.capability(CAPABILITY_SHADER)
        a.m.ext_inst_import(1u32, "GLSL.std.450")
        a.m.memory_model(ADDRESSING_MODEL_LOGICAL, MEMORY_MODEL_GLSL450)
        a.m.entry_point(EXECUTION_MODEL_FRAGMENT, a.entry_fn, "main", [a.frag_in, a.out_var])
        a.m.execution_mode(a.entry_fn, EXECUTION_MODE_ORIGIN_UPPER_LEFT)
        a.m.decorate_builtin(a.frag_in, BUILTIN_FRAG_COORD)
        a.m.decorate_location(a.out_var, 0u32)
        // Push constant struct: 8 vec4 members = 128 bytes. All annotations
        // (including the block + member offsets) must precede type declarations
        // in SPIR-V logical layout.
        a.m.decorate_block(a.pc_struct)
        var i : u32 = 0u32
        while(i < 8u32) {
            a.m.member_decorate_offset(a.pc_struct, i, i * 16u32)
            i = i + 1u32
        }
        a.m.type_void(a.void_t)
        a.m.type_function(a.func_t, a.void_t)
        a.m.type_float(a.f32, 32u32)
        a.m.type_bool(a.bool_t)
        a.m.type_vector(a.vec2, a.f32, 2u32)
        a.m.type_vector(a.vec4, a.f32, 4u32)
        a.m.type_pointer(a.ptr_in_vec4, STORAGE_INPUT, a.vec4)
        a.m.variable(a.ptr_in_vec4, a.frag_in, STORAGE_INPUT)
        a.m.type_pointer(a.ptr_out_vec4, STORAGE_OUTPUT, a.vec4)
        a.m.variable(a.ptr_out_vec4, a.out_var, STORAGE_OUTPUT)
        a.m.type_struct(a.pc_struct, [a.vec4, a.vec4, a.vec4, a.vec4,
                                      a.vec4, a.vec4, a.vec4, a.vec4])
        a.m.type_pointer(a.pc_ptr, STORAGE_PUSH_CONSTANT, a.pc_struct)
        a.m.variable(a.pc_ptr, a.pc_var, STORAGE_PUSH_CONSTANT)
        a.m.type_pointer(a.pc_f32_ptr, STORAGE_PUSH_CONSTANT, a.f32)
        a.push_index_consts()
        a.fzero = a.const_f(0.0f)
        a.fhalf = a.const_f(0.5f)
        a.fone = a.const_f(1.0f)
        a.ftwo = a.const_f(2.0f)
        a.fneg_one = a.const_f(0.0f - 1.0f)
        return a
    }

    func new_vertex() : FxAsm {
        var a = FxAsm {
            m : SpvModule.make(4096u32), next_id : 2u32,
            entry_fn : 0u32, void_t : 0u32, func_t : 0u32, f32 : 0u32,
            bool_t : 0u32, vec2 : 0u32, vec4 : 0u32, i32s : 0u32,
            pc_struct : 0u32, pc_ptr : 0u32, pc_var : 0u32, pc_f32_ptr : 0u32,
            mem_idx : zeroed<[8]u32>(), comp_idx : zeroed<[4]u32>(),
            frag_in : 0u32, out_var : 0u32, in_var : 0u32,
            ptr_in_vec4 : 0u32, ptr_out_vec4 : 0u32, ptr_in_vec2 : 0u32,
            out_struct : 0u32, ptr_out_struct : 0u32,
            fzero : 0u32, fhalf : 0u32, fone : 0u32, ftwo : 0u32, fneg_one : 0u32
        }
        a.entry_fn = a.id()
        a.void_t = a.id()
        a.func_t = a.id()
        a.f32 = a.id()
        a.bool_t = a.id()
        a.vec2 = a.id()
        a.vec4 = a.id()
        a.in_var = a.id()
        a.out_var = a.id()
        a.ptr_in_vec2 = a.id()
        a.ptr_out_vec4 = a.id()
        a.out_struct = a.id()
        a.ptr_out_struct = a.id()
        a.pc_struct = a.id()
        a.pc_ptr = a.id()
        a.pc_var = a.id()
        a.pc_f32_ptr = a.id()

        a.m.capability(CAPABILITY_SHADER)
        a.m.ext_inst_import(1u32, "GLSL.std.450")
        a.m.memory_model(ADDRESSING_MODEL_LOGICAL, MEMORY_MODEL_GLSL450)
        a.m.entry_point(EXECUTION_MODEL_VERTEX, a.entry_fn, "main", [a.in_var, a.out_var])
        a.m.decorate_location(a.in_var, 0u32)
        a.m.member_decorate_builtin(a.out_struct, 0u32, BUILTIN_POSITION)
        a.m.member_decorate_builtin(a.out_struct, 1u32, BUILTIN_POINT_SIZE)
        a.m.member_decorate_builtin(a.out_struct, 2u32, BUILTIN_CLIP_DISTANCE)
        a.m.member_decorate_builtin(a.out_struct, 3u32, BUILTIN_CULL_DISTANCE)
        a.m.decorate_block(a.out_struct)
        // Push constant annotations must precede type declarations.
        a.m.decorate_block(a.pc_struct)
        var i : u32 = 0u32
        while(i < 8u32) {
            a.m.member_decorate_offset(a.pc_struct, i, i * 16u32)
            i = i + 1u32
        }
        a.m.type_void(a.void_t)
        a.m.type_function(a.func_t, a.void_t)
        a.m.type_float(a.f32, 32u32)
        a.m.type_bool(a.bool_t)
        a.m.type_vector(a.vec2, a.f32, 2u32)
        a.m.type_vector(a.vec4, a.f32, 4u32)
        a.m.type_pointer(a.ptr_in_vec2, STORAGE_INPUT, a.vec2)
        a.m.variable(a.ptr_in_vec2, a.in_var, STORAGE_INPUT)
        var arr_type = a.id()
        var arr_len = a.id()
        a.m.type_int(arr_type, 32u32, INT_UNSIGNED)
        a.m.constant(arr_len, arr_type, 1u32)
        var arr1 = a.id()
        a.m.type_array(arr1, a.f32, arr_len)
        a.m.type_struct(a.out_struct, [a.vec4, a.f32, arr1, arr1])
        a.m.type_pointer(a.ptr_out_struct, STORAGE_OUTPUT, a.out_struct)
        a.m.variable(a.ptr_out_struct, a.out_var, STORAGE_OUTPUT)
        a.m.type_pointer(a.ptr_out_vec4, STORAGE_OUTPUT, a.vec4)
        a.m.type_struct(a.pc_struct, [a.vec4, a.vec4, a.vec4, a.vec4,
                                      a.vec4, a.vec4, a.vec4, a.vec4])
        a.m.type_pointer(a.pc_ptr, STORAGE_PUSH_CONSTANT, a.pc_struct)
        a.m.variable(a.pc_ptr, a.pc_var, STORAGE_PUSH_CONSTANT)
        a.m.type_pointer(a.pc_f32_ptr, STORAGE_PUSH_CONSTANT, a.f32)
        a.push_index_consts()
        a.fzero = a.const_f(0.0f)
        a.fhalf = a.const_f(0.5f)
        a.fone = a.const_f(1.0f)
        a.ftwo = a.const_f(2.0f)
        a.fneg_one = a.const_f(0.0f - 1.0f)
        return a
    }

    func begin_function(&mut self) {
        var label_id = self.id()
        self.m.function(self.entry_fn, self.void_t, FUNCTION_CONTROL_NONE, self.func_t)
        self.m.label(label_id)
    }

    func finish(&mut self) {
        self.m.return_void()
        self.m.function_end()
        self.m.set_bound(self.next_id)
    }

    // ── push constant + IO helpers ──────────────────────────────────────────

    func push(&mut self, index : u32) : u32 {
        var member = index / 4u32
        var component = index - member * 4u32
        var ptr = self.id()
        self.m.access_chain(self.pc_f32_ptr, ptr, self.pc_var,
                            [self.mem_idx[member as usize], self.comp_idx[component as usize]])
        var v = self.id()
        self.m.load(self.f32, v, ptr)
        return v
    }

    func load_frag_vec4(&mut self) : u32 {
        var v = self.id()
        self.m.load(self.vec4, v, self.frag_in)
        return v
    }

    func extract(&mut self, composite : u32, index : u32) : u32 {
        var v = self.id()
        self.m.composite_extract(self.f32, v, composite, index)
        return v
    }

    func load_vertex_vec2(&mut self) : u32 {
        var v = self.id()
        self.m.load(self.vec2, v, self.in_var)
        return v
    }

    func store_out_vec4(&mut self, value : u32) {
        self.m.store(self.out_var, value)
    }

    func store_position(&mut self, value : u32) {
        var ptr = self.id()
        self.m.access_chain(self.ptr_out_vec4, ptr, self.out_var, [self.mem_idx[0u32 as usize]])
        self.m.store(ptr, value)
    }

    // ── scalar float helpers ────────────────────────────────────────────────

    func add(&mut self, a : u32, b : u32) : u32 {
        var r = self.id()
        self.m.fadd(self.f32, r, a, b)
        return r
    }
    func sub(&mut self, a : u32, b : u32) : u32 {
        var r = self.id()
        self.m.fsub(self.f32, r, a, b)
        return r
    }
    func mul(&mut self, a : u32, b : u32) : u32 {
        var r = self.id()
        self.m.fmul(self.f32, r, a, b)
        return r
    }
    func div(&mut self, a : u32, b : u32) : u32 {
        var r = self.id()
        self.m.fdiv(self.f32, r, a, b)
        return r
    }
    func neg(&mut self, a : u32) : u32 {
        var r = self.id()
        self.m.fnegate(self.f32, r, a)
        return r
    }
    func abs(&mut self, a : u32) : u32 {
        var r = self.id()
        self.m.ext_inst(self.f32, r, 1u32, GLSL_EXT_INST_FABS, [a])
        return r
    }
    func sqrt(&mut self, a : u32) : u32 {
        var r = self.id()
        self.m.ext_inst(self.f32, r, 1u32, GLSL_EXT_INST_FSQRT, [a])
        return r
    }
    func min(&mut self, a : u32, b : u32) : u32 {
        var r = self.id()
        self.m.ext_inst(self.f32, r, 1u32, GLSL_EXT_INST_FMIN, [a, b])
        return r
    }
    func max(&mut self, a : u32, b : u32) : u32 {
        var r = self.id()
        self.m.ext_inst(self.f32, r, 1u32, GLSL_EXT_INST_FMAX, [a, b])
        return r
    }
    func clamp(&mut self, x : u32, lo : u32, hi : u32) : u32 {
        var r = self.id()
        self.m.ext_fclamp(self.f32, r, 1u32, x, lo, hi)
        return r
    }
    func mix(&mut self, x : u32, y : u32, t : u32) : u32 {
        var r = self.id()
        self.m.ext_fmix(self.f32, r, 1u32, x, y, t)
        return r
    }
    func fma(&mut self, a : u32, b : u32, c : u32) : u32 {
        var r = self.id()
        self.m.ext_fma(self.f32, r, 1u32, a, b, c)
        return r
    }
    func sel(&mut self, cond : u32, t : u32, f : u32) : u32 {
        var r = self.id()
        self.m.select(self.f32, r, cond, t, f)
        return r
    }
    func sel_bool(&mut self, cond : u32, t : u32, f : u32) : u32 {
        var r = self.id()
        self.m.select(self.bool_t, r, cond, t, f)
        return r
    }

    // ── boolean helpers ─────────────────────────────────────────────────────

    func lt(&mut self, a : u32, b : u32) : u32 {
        var r = self.id()
        self.m.f_ord_less_than(self.bool_t, r, a, b)
        return r
    }
    func gt(&mut self, a : u32, b : u32) : u32 {
        var r = self.id()
        self.m.f_ord_greater_than(self.bool_t, r, a, b)
        return r
    }
    func le(&mut self, a : u32, b : u32) : u32 {
        var r = self.id()
        self.m.f_ord_less_than_equal(self.bool_t, r, a, b)
        return r
    }
    func ge(&mut self, a : u32, b : u32) : u32 {
        var r = self.id()
        self.m.f_ord_greater_than_equal(self.bool_t, r, a, b)
        return r
    }
    func land(&mut self, a : u32, b : u32) : u32 {
        var r = self.id()
        self.m.logical_and(self.bool_t, r, a, b)
        return r
    }
    func lor(&mut self, a : u32, b : u32) : u32 {
        var r = self.id()
        self.m.logical_or(self.bool_t, r, a, b)
        return r
    }
    func lnot(&mut self, a : u32) : u32 {
        var r = self.id()
        self.m.logical_not(self.bool_t, r, a)
        return r
    }

    // ── vec4 helpers ────────────────────────────────────────────────────────

    func vcompose(&mut self, x : u32, y : u32, z : u32, w : u32) : u32 {
        var r = self.id()
        self.m.composite_construct(self.vec4, r, [x, y, z, w])
        return r
    }
    func vscale(&mut self, v : u32, s : u32) : u32 {
        var r = self.id()
        self.m.vector_times_scalar(self.vec4, r, v, s)
        return r
    }
    func vmix(&mut self, a : u32, b : u32, t : u32) : u32 {
        var r = self.id()
        self.m.ext_inst(self.vec4, r, 1u32, GLSL_EXT_INST_FMIX, [a, b, t])
        return r
    }
    func vsel(&mut self, cond : u32, t : u32, f : u32) : u32 {
        // Component-wise scalar OpSelect: guarantees scalar condition/result
        // typing across Vulkan 1.1 drivers.
        var t0 = self.extract(t, 0u32)
        var t1 = self.extract(t, 1u32)
        var t2 = self.extract(t, 2u32)
        var t3 = self.extract(t, 3u32)
        var f0 = self.extract(f, 0u32)
        var f1 = self.extract(f, 1u32)
        var f2 = self.extract(f, 2u32)
        var f3 = self.extract(f, 3u32)
        var r0 = self.sel(cond, t0, f0)
        var r1 = self.sel(cond, t1, f1)
        var r2 = self.sel(cond, t2, f2)
        var r3 = self.sel(cond, t3, f3)
        return self.vcompose(r0, r1, r2, r3)
    }
}
