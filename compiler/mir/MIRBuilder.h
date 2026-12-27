// Copyright (c) Chemical Language Foundation 2025.
//
// Typed MIR construction API. The builder owns a per-function instruction
// stream and dense value/place tables, and makes invalid MIR hard to build.
// See mir-implementation-plan.md §4 Stage 2.
//
// Blocks are emitted in creation order: create the blocks you will emit, in the
// order you will emit them, then set_block() before adding instructions. This
// keeps each block's instruction range contiguous in the linear instruction
// stream.

#pragma once

#include "MIRTypes.h"
#include "MIRArena.h"
#include "MIRModule.h"
#include "MIRFunction.h"
#include "MIRInstruction.h"

#include <initializer_list>
#include <map>
#include <tuple>

// The place allocator is called `alloc_place`, not `alloca`: glibc (via
// <alloca.h> from <stdlib.h>) and MinGW (in <malloc.h>) both define `alloca` as
// a function-like macro, so a method of that name cannot be portably used. An
// `#undef alloca` here is not enough — a later include can define it again, and
// it did on MinGW, where `malloc.h` arrives after this header.

namespace mir {

class MIRBuilder {
public:
    MIRBuilder(MIRArena& arena, MIRModule& module, MIRFunction& function)
        : arena_(arena), module_(module), func_(function) {}

    // ── state ──────────────────────────────────────────────────────────────
    MIRArena& arena() { return arena_; }
    MIRModule& module() { return module_; }
    MIRFunction& function() { return func_; }
    bool ok() const { return ok_; }
    const char* error() const { return error_; }

    // ── source locations ───────────────────────────────────────────────────
    /**
     * Set the source location attached to subsequently emitted instructions.
     * `index` is an index into `function().sources` (see `add_source`), or
     * `MIR_NO_SOURCE` to clear. The core stays AST-free: the lowerer resolves an
     * AST node's encoded location to a `MIRSourceLoc` through a provider
     * callback and interns the file through `MIRModule::source_file`.
     */
    void set_source(uint32_t index) { current_source_ = index; }
    void clear_source() { current_source_ = MIR_NO_SOURCE; }
    /** Intern `loc` in the function's source table; returns its index. */
    uint32_t add_source(const MIRSourceLoc& loc);
    /** Record the function declaration's location (for a DISubprogram). */
    void set_function_source(const MIRSourceLoc& loc) {
        func_.decl_loc = loc;
        func_.has_decl_loc = true;
    }
    uint32_t current_source() const { return current_source_; }

    // ── blocks ─────────────────────────────────────────────────────────────
    /** Reserve a new block id. Emit it via set_block() in creation order. */
    BlockId create_block(uint16_t arg_count = 0);
    /** Make `block` current and set its instruction start if not set. */
    void set_block(BlockId block);
    BlockId current_block() const { return current_block_; }
    bool current_block_terminated() const { return terminated_; }

    // ── value / place creation ─────────────────────────────────────────────
    ValueId new_value(TypeId type, uint8_t flags = VF_NONE);
    PlaceId new_place(TypeId type, MIRStorageClass sc, uint32_t move_path_id = MIR_INVALID_ID);

    /** Append a move-path root node for an owned place; returns its path id. */
    uint32_t new_move_path(PlaceId place, TypeId type);

    /**
     * Attach the source identifier a place was allocated for (its debug name).
     * Debug builds only — the lowerer calls this from `bind_name` when
     * `options->debug_info` is on — so the LLVM emitter can emit a
     * `DILocalVariable` + `llvm.dbg.declare` for the place's alloca. No-op if the
     * place already has a name.
     */
    void set_place_debug_name(PlaceId place, const char* data, uint32_t len);

    // ── generic emit ───────────────────────────────────────────────────────
    /** Emit an instruction with explicit operands. Returns its stream index. */
    uint32_t emit(MIROpcode op, uint32_t result_or_place,
                  const MIROperand* operands, uint32_t count);
    uint32_t emit(MIROpcode op, uint32_t result_or_place,
                  std::initializer_list<MIROperand> operands);

    // ── constants ──────────────────────────────────────────────────────────
    ValueId const_int(TypeId type, ConstantId constant);
    ValueId const_bool(TypeId type, ConstantId constant);
    ValueId const_null(TypeId type, ConstantId constant);
    ValueId const_float(TypeId type, ConstantId constant);
    ValueId const_double(TypeId type, ConstantId constant);
    ValueId const_string(TypeId type, ConstantId constant);
    /** A function parameter, materialized as an SSA value. */
    ValueId param(TypeId type);

    // ── storage ────────────────────────────────────────────────────────────
    /** Store through a pointer: `*address = value`. */
    void store_indirect(ValueId address, ValueId value);
    /** Load through a pointer: `result = *address`. */
    ValueId load_indirect(ValueId address, TypeId type);
    /** Address of a module-level global: `&symbol`. */
    ValueId global_addr(SymbolId symbol, TypeId pointer_type);
    /** Address of a function (function pointer): `symbol`. */
    ValueId function_addr(SymbolId symbol, TypeId pointer_type);
    PlaceId alloc_place(TypeId type, MIRStorageClass sc = MIRStorageClass::Local);
    /** A parameter place whose storage is the pointee of `ptr` (no Alloca). */
    PlaceId alloc_alias_place(TypeId type, uint32_t c_arg_index, ValueId ptr);
    /** A coroutine frame field: `__chx__af-><field>`, declared by the frame struct. */
    PlaceId alloca_frame(TypeId type, ConstantId field_name);
    /** Allocate the coroutine frame; result is a `frame_type*`. */
    ValueId async_frame_alloc(TypeId frame_type, TypeId frame_ptr_type);
    ValueId load(PlaceId place, TypeId type);
    void store(PlaceId place, ValueId value);
    /** Load a struct field by name: `result = base.<field>`. */
    ValueId field_load(PlaceId base, ConstantId field_name, TypeId field_type);
    /** Load a field through a pointer: `result = base-><field>`. */
    ValueId field_load_ptr(ValueId base, ConstantId field_name, TypeId field_type);
    /** Store a field through a pointer: `base-><field> = value`. */
    void field_store_ptr(ValueId base, ConstantId field_name, ValueId value);
    /** Load through an index: `result = base[index]`. */
    ValueId index_load(ValueId base, ValueId index, TypeId element_type);
    /** Store through an index: `base[index] = value`. */
    void index_store(ValueId base, ValueId index, ValueId value);
    /** Load from a local array place: `result = base[index]`. */
    ValueId element_load(PlaceId base, ValueId index, TypeId element_type);
    /** Store to a local array place: `base[index] = value`. */
    void element_store(PlaceId base, ValueId index, ValueId value);
    /** Store a struct field by name: `base.<field> = value`. */
    void field_store(PlaceId base, ConstantId field_name, ValueId value);
    /** Move an aggregate into a struct field: `base.<field> = src`. */
    void field_store_place(PlaceId base, ConstantId field_name, PlaceId value);
    /** Move an aggregate into a local array element: `base[index] = src`. */
    void element_store_place(PlaceId base, ValueId index, PlaceId value);
    ValueId address_of(PlaceId place, TypeId pointer_type);
    /** Wrap an address value in an explicit reference borrow (S4.3). */
    ValueId borrow(ValueId address, ConstantId region, TypeId reference_type,
                   bool mutable_borrow);
    /** Lexical storage lifetime markers (S4.4c); no runtime effect. */
    void storage_live(PlaceId place);
    void storage_dead(PlaceId place);
    /** Address of a struct field; result value is typed as `field_type`. */
    ValueId field_addr(PlaceId base, ConstantId field_index, TypeId field_type);
    /** Address of a field through a pointer: `&base->field`. */
    ValueId field_addr_ptr(ValueId base, ConstantId field_name, TypeId field_type);
    /** Address of an array element; result value is typed as `element_type`. */
    ValueId index_addr(PlaceId base, ValueId index, TypeId element_type);
    /** Address of an element through a pointer: `&base[index]`. */
    ValueId index_addr_ptr(ValueId base, ValueId index, TypeId element_type);
    ValueId gep(ValueId base, TypeId result_type,
                std::initializer_list<ValueId> indices);
    /** `sizeof(type)` */
    ValueId size_of(TypeId for_type, TypeId result_type);
    /** `_Alignof(type)` */
    ValueId align_of(TypeId for_type, TypeId result_type);
    /** `offsetof(type, field)` */
    ValueId offset_of(TypeId for_type, ConstantId field, TypeId result_type);

    // ── arithmetic / conversion ────────────────────────────────────────────
    ValueId unary(ValueId operand, ConstantId op, TypeId result_type);
    ValueId binary(ValueId lhs, ValueId rhs, ConstantId op, TypeId result_type);
    ValueId compare(ValueId lhs, ValueId rhs, ConstantId predicate, TypeId result_type);
    ValueId cast(ValueId operand, TypeId result_type);
    ValueId select(ValueId cond, ValueId true_v, ValueId false_v, TypeId result_type);

    // ── calls ──────────────────────────────────────────────────────────────
    /** Scalar/void call producing an SSA value. */
    ValueId call_scalar(SymbolId callee, TypeId result_type,
                        const MIROperand* args, uint32_t count);
    /** Struct-return call: writes the result into `result_place`. */
    void call_sret(SymbolId callee, PlaceId result_place,
                   const MIROperand* args, uint32_t count);
    ValueId call_indirect(ValueId fn, TypeId result_type,
                          const MIROperand* args, uint32_t count);
    /** Struct-returning indirect call: writes the result into `result_place`. */
    void call_indirect_sret(ValueId fn, PlaceId result_place,
                            const MIROperand* args, uint32_t count);
    /** Dynamic interface dispatch: `((vt*) fat.second)->method(fat.first, args...)`. */
    ValueId dynamic_call(ValueId fatptr, TypeId fat_type, ConstantId vtable_type,
                         ConstantId method, const MIROperand* args, uint32_t count,
                         TypeId result_type);

    // ── lifetime ───────────────────────────────────────────────────────────
    void init(PlaceId dest, SymbolId ctor, const MIROperand* args, uint32_t count);
    /** Mark a place (and its move-path tree) initialized after a trusted write. */
    void mark_initialized(PlaceId place);
    void copy_init(PlaceId dest, ValueId src, TypeId type);
    void move_init(PlaceId dest, PlaceId src, TypeId type);
    void assign(PlaceId dest, ValueId src, TypeId type);
    void destroy(PlaceId place, SymbolId dtor);
    void drop(PlaceId place, SymbolId dtor, ValueId flag = MIR_INVALID_ID);
    void set_drop(PlaceId flag_place, bool value);
    void memcpy(PlaceId dest, PlaceId src, ValueId size);
    /** Copy bytes from a pointer into a place: `memcpy(&dest, src, sizeof(dest))`. */
    void copy_ptr_to_place(PlaceId dest, ValueId src_ptr);
    /** Copy `size` bytes from a pointer into a place. */
    void memcpy_size(PlaceId dest, ValueId src_ptr, ValueId size);
    void memset(PlaceId dest, ValueId byte, ValueId size);
    /** `memset(ptr, byte, size)` where the destination is an address value. */
    void memset_ptr(ValueId dest, ValueId byte, ValueId size);
    /** Zero the entire storage of `dest` (`memset(&dest, 0, sizeof(dest))`). */
    void zero_init(PlaceId dest);

    // ── terminators ────────────────────────────────────────────────────────
    void ret(ValueId value);
    void ret_void();
    void br(BlockId target);
    void cond_br(ValueId cond, BlockId true_block, BlockId false_block);
    void unreachable();

    // ── cleanup scopes ─────────────────────────────────────────────────────
    uint32_t push_cleanup_scope();
    uint32_t pop_cleanup_scope();
    void register_owned(PlaceId place);
    uint32_t current_cleanup_scope() const { return cleanup_sp_; }

    // ── lexical scopes (debug info only) ───────────────────────────────────
    /**
     * Open a source-level scope; it covers every instruction emitted until the
     * matching `pop_lexical_scope`. The lowerer wraps each statement body in
     * one, so the LLVM emitter can build a `DILexicalBlock` per scope from the
     * recorded instruction range. Cheap enough to call unconditionally (a push
     * is a vector append); the lowerer only does so for debug builds.
     */
    uint32_t push_lexical_scope(const MIRSourceLoc& loc, bool has_loc);
    /** Close the innermost lexical scope; returns its index. */
    uint32_t pop_lexical_scope();
    uint32_t current_lexical_scope() const { return lexical_sp_; }

private:
    void note_result_value(ValueId id, uint32_t inst_index);
    void note_value_uses(const MIROperand* operands, uint32_t count);
    uint32_t emit_impl(MIROpcode op, uint32_t result_or_place,
                       const MIROperand* operands, uint32_t count);

    MIRArena& arena_;
    MIRModule& module_;
    MIRFunction& func_;
    BlockId current_block_ = MIR_INVALID_ID; // MIR_INVALID_ID = no current block
    bool terminated_ = true; // no current block yet
    bool ok_ = true;
    const char* error_ = nullptr;
    uint32_t current_source_ = MIR_NO_SOURCE; // attached to emitted instructions
    // O(log n) source interning: expression-level spans would make the old
    // linear scan O(n^2).
    std::map<std::tuple<uint32_t, uint32_t, uint32_t>, uint32_t> source_lookup_;
    uint32_t cleanup_sp_ = MIR_INVALID_ID;
    uint32_t lexical_sp_ = MIR_INVALID_ID;
};

} // namespace mir
