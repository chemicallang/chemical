// Chemical SPIR-V builder for the first-party ui_gpu shaders (P9.8b).
//
// The builder emits exactly the instruction stream glslc produced for the
// committed Vulkan 1.1 shader modules. Every opcode, operand, decoration,
// binding, location, type, and control-flow edge is written in Chemical with
// named SPIR-V constants and typed helper methods; there are no opaque shader
// blobs or external shader compilers in the normal workflow.
using std::string;
using std::string_view;
using std::vector;

// Header word values shared by every module.
public const SPV_MAGIC = 0x07230203u32
public const SPV_VERSION_1_3 = 0x00010300u32
public const SPV_GENERATOR_GLSLANG_SHADERC_10 = 0x000d000au32
public const SPV_SCHEMA = 0u32

// Opcodes used by the ui_gpu shader set.
public const OP_EXT_INST_IMPORT = 11u32
public const OP_EXT_INST = 12u32
public const OP_MEMORY_MODEL = 14u32
public const OP_ENTRY_POINT = 15u32
public const OP_EXECUTION_MODE = 16u32
public const OP_CAPABILITY = 17u32
public const OP_TYPE_VOID = 19u32
public const OP_TYPE_BOOL = 20u32
public const OP_TYPE_INT = 21u32
public const OP_TYPE_FLOAT = 22u32
public const OP_TYPE_VECTOR = 23u32
public const OP_TYPE_IMAGE = 25u32
public const OP_TYPE_SAMPLED_IMAGE = 27u32
public const OP_TYPE_ARRAY = 28u32
public const OP_TYPE_STRUCT = 30u32
public const OP_TYPE_POINTER = 32u32
public const OP_TYPE_FUNCTION = 33u32
public const OP_CONSTANT = 43u32
public const OP_CONSTANT_COMPOSITE = 44u32
public const OP_FUNCTION = 54u32
public const OP_FUNCTION_END = 56u32
public const OP_VARIABLE = 59u32
public const OP_LOAD = 61u32
public const OP_STORE = 62u32
public const OP_ACCESS_CHAIN = 65u32
public const OP_DECORATE = 71u32
public const OP_MEMBER_DECORATE = 72u32
public const OP_VECTOR_SHUFFLE = 79u32
public const OP_COMPOSITE_CONSTRUCT = 80u32
public const OP_COMPOSITE_EXTRACT = 81u32
public const OP_IMAGE_SAMPLE_IMPLICIT_LOD = 87u32
public const OP_CONVERT_STO_F = 111u32
public const OP_FNEGATE = 127u32
public const OP_FADD = 129u32
public const OP_FSUB = 131u32
public const OP_FMUL = 133u32
public const OP_FDIV = 136u32
public const OP_VECTOR_TIMES_SCALAR = 142u32
public const OP_LOGICAL_OR = 166u32
public const OP_LOGICAL_AND = 167u32
public const OP_LOGICAL_NOT = 168u32
public const OP_SELECT = 169u32
public const OP_FORD_LESS_THAN = 184u32
public const OP_FORD_GREATER_THAN = 186u32
public const OP_FORD_LESS_THAN_EQUAL = 188u32
public const OP_FORD_GREATER_THAN_EQUAL = 190u32
public const OP_SHIFT_LEFT_LOGICAL = 196u32
public const OP_BITWISE_AND = 199u32
public const OP_PHI = 245u32
public const OP_SELECTION_MERGE = 247u32
public const OP_LABEL = 248u32
public const OP_BRANCH = 249u32
public const OP_BRANCH_CONDITIONAL = 250u32
public const OP_RETURN = 253u32

// Capabilities, execution models, execution modes, memory model.
public const CAPABILITY_SHADER = 1u32
public const EXECUTION_MODEL_VERTEX = 0u32
public const EXECUTION_MODEL_FRAGMENT = 4u32
public const EXECUTION_MODE_ORIGIN_UPPER_LEFT = 7u32
public const ADDRESSING_MODEL_LOGICAL = 0u32
public const MEMORY_MODEL_GLSL450 = 1u32
public const FUNCTION_CONTROL_NONE = 0u32
public const SELECTION_CONTROL_NONE = 0u32

// Storage classes.
public const STORAGE_UNIFORM_CONSTANT = 0u32
public const STORAGE_INPUT = 1u32
public const STORAGE_OUTPUT = 3u32
public const STORAGE_PUSH_CONSTANT = 9u32

// Signedness operand for OpTypeInt.
public const INT_UNSIGNED = 0u32
public const INT_SIGNED = 1u32

// Decorations.
public const DECORATION_BLOCK = 2u32
public const DECORATION_BUILT_IN = 11u32
public const DECORATION_LOCATION = 30u32
public const DECORATION_BINDING = 33u32
public const DECORATION_DESCRIPTOR_SET = 34u32
public const DECORATION_OFFSET = 35u32

// BuiltIn values.
public const BUILTIN_POSITION = 0u32
public const BUILTIN_POINT_SIZE = 1u32
public const BUILTIN_CLIP_DISTANCE = 3u32
public const BUILTIN_CULL_DISTANCE = 4u32
public const BUILTIN_FRAG_COORD = 15u32
public const BUILTIN_VERTEX_INDEX = 42u32

// Dim / image format operands (OpTypeImage).
public const DIM_2D = 1u32
public const IMAGE_FORMAT_UNKNOWN = 0u32

// GLSL.std.450 extended instructions used by the shader set.
public const GLSL_EXT_INST_FABS = 4u32
public const GLSL_EXT_INST_FSQRT = 31u32
public const GLSL_EXT_INST_FMIN = 37u32
public const GLSL_EXT_INST_FMAX = 40u32
public const GLSL_EXT_INST_FCLAMP = 43u32
public const GLSL_EXT_INST_FMIX = 46u32
public const GLSL_EXT_INST_FMA = 50u32

// IEEE-754 single-precision bit patterns used by OpConstant.
public const F32_ZERO = 0x00000000u32
public const F32_HALF = 0x3f000000u32
public const F32_ONE = 0x3f800000u32
public const F32_TWO = 0x40000000u32
public const F32_NEG_ONE = 0xbf800000u32

public struct SpvModule {
    var words : vector<u32>

    @constructor
    func make(bound : u32) {
        var out = SpvModule { words : vector<u32>() }
        out.words.push(SPV_MAGIC)
        out.words.push(SPV_VERSION_1_3)
        out.words.push(SPV_GENERATOR_GLSLANG_SHADERC_10)
        out.words.push(bound)
        out.words.push(SPV_SCHEMA)
        return out
    }

    func word_count(&self) : size_t {
        return self.words.size()
    }

    func byte_count(&self) : size_t {
        return self.words.size() * 4u
    }

    func at(&self, index : size_t) : u32 {
        return self.words.at(index)
    }

    func emit(&mut self, opcode : u32, operands : &[u32]) {
        var count = (operands.size() as u32) + 1u32
        self.words.push((count << 16u32) | (opcode & 0xffffu32))
        var i : size_t = 0u
        while(i < operands.size()) {
            self.words.push(unsafe(operands.data()[i]))
            i = i + 1u
        }
    }

    func emit_empty(&mut self, opcode : u32) {
        self.words.push((1u32 << 16u32) | (opcode & 0xffffu32))
    }

    func emit_prefixed(&mut self, opcode : u32, first : u32, tail : &[u32]) {
        var count = (tail.size() as u32) + 2u32
        self.words.push((count << 16u32) | (opcode & 0xffffu32))
        self.words.push(first)
        var i : size_t = 0u
        while(i < tail.size()) {
            self.words.push(unsafe(tail.data()[i]))
            i = i + 1u
        }
    }

    func emit_three_then_tail(&mut self, opcode : u32, a : u32, b : u32, c : u32, tail : &[u32]) {
        var count = (tail.size() as u32) + 4u32
        self.words.push((count << 16u32) | (opcode & 0xffffu32))
        self.words.push(a)
        self.words.push(b)
        self.words.push(c)
        var i : size_t = 0u
        while(i < tail.size()) {
            self.words.push(unsafe(tail.data()[i]))
            i = i + 1u
        }
    }

    func emit_four_then_tail(&mut self, opcode : u32, a : u32, b : u32, c : u32, d : u32, tail : &[u32]) {
        var count = (tail.size() as u32) + 5u32
        self.words.push((count << 16u32) | (opcode & 0xffffu32))
        self.words.push(a)
        self.words.push(b)
        self.words.push(c)
        self.words.push(d)
        var i : size_t = 0u
        while(i < tail.size()) {
            self.words.push(unsafe(tail.data()[i]))
            i = i + 1u
        }
    }

    func push_literal_string(&mut self, text : string_view) {
        var i : size_t = 0u
        var word : u32 = 0u
        var shift : u32 = 0u
        while(i < text.size()) {
            var b = (unsafe(text.data()[i]) as u32) & 0xffu32
            word = word | (b << shift)
            shift = shift + 8u32
            if(shift == 32u32) {
                self.words.push(word)
                word = 0u
                shift = 0u
            }
            i = i + 1u
        }
        if(shift != 0u) {
            self.words.push(word)
        } else {
            self.words.push(0u)
        }
    }

    func literal_string_words(&self, text : string_view) : u32 {
        return ((text.size() as u32) / 4u32) + 1u32
    }

    func ext_inst_import(&mut self, result_id : u32, name : string_view) {
        var count = 2u32 + literal_string_words(name)
        self.words.push((count << 16u32) | OP_EXT_INST_IMPORT)
        self.words.push(result_id)
        self.push_literal_string(name)
    }

    func capability(&mut self, cap : u32) {
        self.emit(OP_CAPABILITY, [cap])
    }

    func memory_model(&mut self, addressing : u32, model : u32) {
        self.emit(OP_MEMORY_MODEL, [addressing, model])
    }

    func entry_point(&mut self, model : u32, function_id : u32, name : string_view, interfaces : &[u32]) {
        var count = 3u32 + literal_string_words(name) + (interfaces.size() as u32)
        self.words.push((count << 16u32) | OP_ENTRY_POINT)
        self.words.push(model)
        self.words.push(function_id)
        self.push_literal_string(name)
        var i : size_t = 0u
        while(i < interfaces.size()) {
            self.words.push(unsafe(interfaces.data()[i]))
            i = i + 1u
        }
    }

    func execution_mode(&mut self, entry_id : u32, mode : u32) {
        self.emit(OP_EXECUTION_MODE, [entry_id, mode])
    }

    func decorate(&mut self, target : u32, decoration : u32, value : u32) {
        self.emit(OP_DECORATE, [target, decoration, value])
    }

    func decorate_block(&mut self, target : u32) {
        self.emit(OP_DECORATE, [target, DECORATION_BLOCK])
    }

    func decorate_location(&mut self, target : u32, location : u32) {
        self.decorate(target, DECORATION_LOCATION, location)
    }

    func decorate_builtin(&mut self, target : u32, builtin : u32) {
        self.decorate(target, DECORATION_BUILT_IN, builtin)
    }

    func decorate_binding(&mut self, target : u32, binding : u32) {
        self.decorate(target, DECORATION_BINDING, binding)
    }

    func decorate_descriptor_set(&mut self, target : u32, set : u32) {
        self.decorate(target, DECORATION_DESCRIPTOR_SET, set)
    }

    func member_decorate(&mut self, target : u32, member : u32, decoration : u32, value : u32) {
        self.emit(OP_MEMBER_DECORATE, [target, member, decoration, value])
    }

    func member_decorate_offset(&mut self, target : u32, member : u32, offset : u32) {
        self.member_decorate(target, member, DECORATION_OFFSET, offset)
    }

    func member_decorate_builtin(&mut self, target : u32, member : u32, builtin : u32) {
        self.member_decorate(target, member, DECORATION_BUILT_IN, builtin)
    }

    func type_void(&mut self, id : u32) {
        self.emit(OP_TYPE_VOID, [id])
    }

    func type_bool(&mut self, id : u32) {
        self.emit(OP_TYPE_BOOL, [id])
    }

    func type_int(&mut self, id : u32, width : u32, signedness : u32) {
        self.emit(OP_TYPE_INT, [id, width, signedness])
    }

    func type_float(&mut self, id : u32, width : u32) {
        self.emit(OP_TYPE_FLOAT, [id, width])
    }

    func type_vector(&mut self, id : u32, component_type : u32, count : u32) {
        self.emit(OP_TYPE_VECTOR, [id, component_type, count])
    }

    func type_array(&mut self, id : u32, element_type : u32, length_id : u32) {
        self.emit(OP_TYPE_ARRAY, [id, element_type, length_id])
    }

    func type_struct(&mut self, id : u32, member_types : &[u32]) {
        self.emit_prefixed(OP_TYPE_STRUCT, id, member_types)
    }

    func type_image(&mut self, id : u32, sampled_type : u32, dim : u32, depth : u32,
                    arrayed : u32, multisampled : u32, sampled : u32, format : u32) {
        self.emit(OP_TYPE_IMAGE, [id, sampled_type, dim, depth, arrayed, multisampled, sampled, format])
    }

    func type_sampled_image(&mut self, id : u32, image_type : u32) {
        self.emit(OP_TYPE_SAMPLED_IMAGE, [id, image_type])
    }

    func type_pointer(&mut self, id : u32, storage_class : u32, pointee_type : u32) {
        self.emit(OP_TYPE_POINTER, [id, storage_class, pointee_type])
    }

    func type_function(&mut self, id : u32, return_type : u32) {
        self.emit(OP_TYPE_FUNCTION, [id, return_type])
    }

    func constant(&mut self, id : u32, result_type : u32, literal_word : u32) {
        self.emit(OP_CONSTANT, [result_type, id, literal_word])
    }

    func constant_composite(&mut self, id : u32, result_type : u32, constituents : &[u32]) {
        var count = 3u32 + (constituents.size() as u32)
        self.words.push((count << 16u32) | OP_CONSTANT_COMPOSITE)
        self.words.push(result_type)
        self.words.push(id)
        var i : size_t = 0u
        while(i < constituents.size()) {
            self.words.push(unsafe(constituents.data()[i]))
            i = i + 1u
        }
    }

    func function(&mut self, id : u32, return_type : u32, control : u32, function_type : u32) {
        self.emit(OP_FUNCTION, [return_type, id, control, function_type])
    }

    func label(&mut self, id : u32) {
        self.emit(OP_LABEL, [id])
    }

    func function_end(&mut self) {
        self.emit_empty(OP_FUNCTION_END)
    }

    func variable(&mut self, result_type : u32, id : u32, storage_class : u32) {
        self.emit(OP_VARIABLE, [result_type, id, storage_class])
    }

    func load(&mut self, result_type : u32, id : u32, pointer : u32) {
        self.emit(OP_LOAD, [result_type, id, pointer])
    }

    func store(&mut self, pointer : u32, object : u32) {
        self.emit(OP_STORE, [pointer, object])
    }

    func access_chain(&mut self, result_type : u32, id : u32, base : u32, indexes : &[u32]) {
        self.emit_three_then_tail(OP_ACCESS_CHAIN, result_type, id, base, indexes)
    }

    func vector_shuffle(&mut self, result_type : u32, id : u32, left : u32, right : u32, components : &[u32]) {
        self.emit_four_then_tail(OP_VECTOR_SHUFFLE, result_type, id, left, right, components)
    }

    func composite_construct(&mut self, result_type : u32, id : u32, constituents : &[u32]) {
        self.words.push((((constituents.size() as u32) + 3u32) << 16u32) | OP_COMPOSITE_CONSTRUCT)
        self.words.push(result_type)
        self.words.push(id)
        var i : size_t = 0u
        while(i < constituents.size()) {
            self.words.push(unsafe(constituents.data()[i]))
            i = i + 1u
        }
    }

    func composite_extract(&mut self, result_type : u32, id : u32, composite : u32, index : u32) {
        self.emit(OP_COMPOSITE_EXTRACT, [result_type, id, composite, index])
    }

    func image_sample_implicit_lod(&mut self, result_type : u32, id : u32, sampled_image : u32, coordinate : u32) {
        self.emit(OP_IMAGE_SAMPLE_IMPLICIT_LOD, [result_type, id, sampled_image, coordinate])
    }

    func convert_sto_f(&mut self, result_type : u32, id : u32, value : u32) {
        self.emit(OP_CONVERT_STO_F, [result_type, id, value])
    }

    func fadd(&mut self, result_type : u32, id : u32, a : u32, b : u32) {
        self.emit(OP_FADD, [result_type, id, a, b])
    }

    func fnegate(&mut self, result_type : u32, id : u32, operand : u32) {
        self.emit(OP_FNEGATE, [result_type, id, operand])
    }

    func fsub(&mut self, result_type : u32, id : u32, a : u32, b : u32) {
        self.emit(OP_FSUB, [result_type, id, a, b])
    }

    func fmul(&mut self, result_type : u32, id : u32, a : u32, b : u32) {
        self.emit(OP_FMUL, [result_type, id, a, b])
    }

    func fdiv(&mut self, result_type : u32, id : u32, a : u32, b : u32) {
        self.emit(OP_FDIV, [result_type, id, a, b])
    }

    func vector_times_scalar(&mut self, result_type : u32, id : u32, vec : u32, scalar : u32) {
        self.emit(OP_VECTOR_TIMES_SCALAR, [result_type, id, vec, scalar])
    }

    func select(&mut self, result_type : u32, id : u32, condition : u32, when_true : u32, when_false : u32) {
        self.emit(OP_SELECT, [result_type, id, condition, when_true, when_false])
    }

    func f_ord_less_than(&mut self, result_type : u32, id : u32, a : u32, b : u32) {
        self.emit(OP_FORD_LESS_THAN, [result_type, id, a, b])
    }

    func f_ord_greater_than(&mut self, result_type : u32, id : u32, a : u32, b : u32) {
        self.emit(OP_FORD_GREATER_THAN, [result_type, id, a, b])
    }

    func f_ord_less_than_equal(&mut self, result_type : u32, id : u32, a : u32, b : u32) {
        self.emit(OP_FORD_LESS_THAN_EQUAL, [result_type, id, a, b])
    }

    func f_ord_greater_than_equal(&mut self, result_type : u32, id : u32, a : u32, b : u32) {
        self.emit(OP_FORD_GREATER_THAN_EQUAL, [result_type, id, a, b])
    }

    func logical_and(&mut self, result_type : u32, id : u32, a : u32, b : u32) {
        self.emit(OP_LOGICAL_AND, [result_type, id, a, b])
    }

    func logical_or(&mut self, result_type : u32, id : u32, a : u32, b : u32) {
        self.emit(OP_LOGICAL_OR, [result_type, id, a, b])
    }

    func logical_not(&mut self, result_type : u32, id : u32, a : u32) {
        self.emit(OP_LOGICAL_NOT, [result_type, id, a])
    }

    func set_bound(&mut self, bound : u32) {
        unsafe { self.words.get_ptr(3u)[0] = bound }
    }

    func shift_left_logical(&mut self, result_type : u32, id : u32, base : u32, shift : u32) {
        self.emit(OP_SHIFT_LEFT_LOGICAL, [result_type, id, base, shift])
    }

    func bitwise_and(&mut self, result_type : u32, id : u32, a : u32, b : u32) {
        self.emit(OP_BITWISE_AND, [result_type, id, a, b])
    }

    func phi(&mut self, result_type : u32, id : u32, pairs : &[u32]) {
        var count = 3u32 + (pairs.size() as u32)
        self.words.push((count << 16u32) | OP_PHI)
        self.words.push(result_type)
        self.words.push(id)
        var i : size_t = 0u
        while(i < pairs.size()) {
            self.words.push(unsafe(pairs.data()[i]))
            i = i + 1u
        }
    }

    func selection_merge(&mut self, merge_block : u32, control : u32) {
        self.emit(OP_SELECTION_MERGE, [merge_block, control])
    }

    func branch(&mut self, target : u32) {
        self.emit(OP_BRANCH, [target])
    }

    func branch_conditional(&mut self, condition : u32, true_label : u32, false_label : u32) {
        self.emit(OP_BRANCH_CONDITIONAL, [condition, true_label, false_label])
    }

    func return_void(&mut self) {
        self.emit_empty(OP_RETURN)
    }

    func ext_inst(&mut self, result_type : u32, id : u32, set : u32, instruction : u32, operands : &[u32]) {
        self.emit_four_then_tail(OP_EXT_INST, result_type, id, set, instruction, operands)
    }

    func ext_fclamp(&mut self, result_type : u32, id : u32, set : u32, x : u32, lo : u32, hi : u32) {
        self.ext_inst(result_type, id, set, GLSL_EXT_INST_FCLAMP, [x, lo, hi])
    }

    func ext_fmix(&mut self, result_type : u32, id : u32, set : u32, x : u32, y : u32, a : u32) {
        self.ext_inst(result_type, id, set, GLSL_EXT_INST_FMIX, [x, y, a])
    }

    func ext_fma(&mut self, result_type : u32, id : u32, set : u32, a : u32, b : u32, c : u32) {
        self.ext_inst(result_type, id, set, GLSL_EXT_INST_FMA, [a, b, c])
    }

    func to_bytes(&self) : vector<u8> {
        var out = vector<u8>()
        out.reserve(self.words.size() * 4u)
        var i : size_t = 0u
        while(i < self.words.size()) {
            var w = self.words.at(i)
            out.push((w & 0xffu32) as u8)
            out.push(((w >> 8u32) & 0xffu32) as u8)
            out.push(((w >> 16u32) & 0xffu32) as u8)
            out.push(((w >> 24u32) & 0xffu32) as u8)
            i = i + 1u
        }
        return out
    }

    func fnv1a(&self) : u32 {
        var data = self.to_bytes()
        var h : u32 = 0x811c9dc5u32
        var i : size_t = 0u
        while(i < data.size()) {
            h = h ^ (data.at(i) as u32)
            h = h * 0x01000193u32
            i = i + 1u
        }
        return h
    }
}

public func sha256_hex(data : &[u8]) : string {
    var digest = crypto::sha256(data)
    var out = string()
    var hex = "0123456789abcdef" as *char
    var i : size_t = 0u
    while(i < 32u) {
        var b = digest[i]
        out.append(unsafe(hex[(b >> 4u8) as size_t]))
        out.append(unsafe(hex[(b & 15u8) as size_t]))
        i = i + 1u
    }
    return out
}

public func write_bytes(path : *char, data : &[u8]) : bool {
    var f = unsafe(fopen(path, "wb"))
    if(f == null) { return false }
    var written : size_t = 0u
    if(data.size() > 0u) {
        written = unsafe(fwrite(data.data() as *void, 1u, data.size(), f))
    }
    var closed = unsafe(fclose(f))
    return written == data.size() && closed == 0
}

public func append_hex8(out : &mut string, value : u32) {
    var buf : [16]char
    unsafe { sprintf(&raw mut buf[0], "0x%08x", value) }
    var view = unsafe(std::string_view.make_no_len(unsafe(&raw mut buf[0])))
    out.append_view(&view)
}
