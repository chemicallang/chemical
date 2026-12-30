// Copyright (c) Chemical Language Foundation 2025.
//
// Standalone unit tests for the MIR core (PR 1): arena, instruction encoding,
// module tables, textual dump and structural verifier. Built as the `MIRTests`
// target; independent of the compiler pipeline. See
// mir-implementation-plan.md §9 Stage 1.

#include "compiler/mir/MIR.h"
#include "compiler/mir/MIRABI.h"
#include "compiler/mir/MIRBuilder.h"
#include "compiler/mir/MIRDeclPrinter.h"
#include "compiler/mir/MIREmitter.h"
#include "compiler/mir/MIRFacts.h"
#include "compiler/mir/MIRInterpreter.h"
#include "compiler/mir/MIRMoveCheck.h"
#include "compiler/mir/MIRLinearCheck.h"
#include "compiler/mir/MIRBorrowCheck.h"
#include "compiler/mir/MIRTraversal.h"

#include <cassert>
#include <cstddef>
#include <cstdint>
#include <iostream>
#include <string>
#include <thread>
#include <vector>

using namespace mir;

// Range/difference analysis tests live in mir_range_tests.cpp (A1.3).
int run_mir_range_tests(int& checks);
// Check-elision / descriptor / report tests live in mir_check_tests.cpp (A1.4).
int run_mir_check_tests(int& checks);
// Alias/access facts tests live in mir_alias_tests.cpp (A1.10).
int run_mir_alias_tests(int& checks);
// Layout facts / opt-in solver tests live in mir_layout_facts_tests.cpp (A1.26).
int run_mir_layout_facts_tests(int& checks);

static int g_checks = 0;
#define CHECK(x)                                                              \
    do {                                                                      \
        ++g_checks;                                                           \
        if (!(x)) {                                                           \
            std::cerr << "FAILED: " << #x << " (" << __FILE__ << ":"          \
                      << __LINE__ << ")\n";                                   \
            return false;                                                     \
        }                                                                     \
    } while (0)

// ── arena ──────────────────────────────────────────────────────────────────
static bool test_arena() {
    MIRArena arena(1024);
    void* a = arena.allocate(16);
    void* b = arena.allocate(64, 16);
    CHECK(a != nullptr);
    CHECK(b != nullptr);
    CHECK(reinterpret_cast<uintptr_t>(b) % 16 == 0);
    CHECK(arena.bytes_used() >= 80);
    CHECK(arena.capacity() == 1024);

    // many small allocations require several extra chunks
    for (int i = 0; i < 1000; ++i) {
        CHECK(arena.allocate(8) != nullptr);
    }
    size_t used = arena.bytes_used();
    const size_t used_before_reset = arena.bytes_used();
    CHECK(used_before_reset > 1024);
    const size_t grown_cap = arena.capacity();
    CHECK(grown_cap > 1024);
    arena.reset();
    CHECK(arena.bytes_used() == 0);
    // One extra chunk is retained for reuse; the others are freed.
    const size_t settled_cap = arena.capacity();
    CHECK(settled_cap > 1024);
    CHECK(settled_cap < grown_cap);
    CHECK(settled_cap <= 1024 + MIRArena::MAX_RETAINED_EXTRA_BYTES);
    // The first chunk is reused at the same address after reset.
    CHECK(arena.allocate(16) == a);
    arena.reset();
    CHECK(arena.capacity() == settled_cap);
    (void) used;

    // Every extra chunk beyond the single retained one must be freed: a burst
    // of growth shrinks back to inline + at most one retained chunk, and stays
    // fixed across repeated resets.
    {
        MIRArena many(4096);
        const size_t base = many.capacity();
        for (int i = 0; i < 400; ++i) {
            void* p = many.allocate(512, 16);
            CHECK(p != nullptr);
        }
        const size_t burst_cap = many.capacity();
        CHECK(burst_cap > base);
        many.reset();
        CHECK(many.bytes_used() == 0);
        const size_t retained = many.capacity();
        CHECK(retained >= base);
        CHECK(retained <= base + MIRArena::MAX_RETAINED_EXTRA_BYTES);
        CHECK(retained < burst_cap);
        for (int i = 0; i < 50; ++i) {
            many.reset();
            CHECK(many.capacity() == retained);
        }
    }

    // Many reset/regrow cycles across multiple inline chunk sizes with varied
    // allocations (including large chunks and alignment padding) must keep
    // capacity bounded to inline + one retained chunk and stop growing.
    const size_t inline_sizes[] = {256, 1024, 4096, 32 * 1024, 128 * 1024};
    for (size_t inline_bytes : inline_sizes) {
        MIRArena ar(inline_bytes);
        const size_t inline_cap = ar.capacity();
        CHECK(inline_cap == (inline_bytes < 1024 ? 1024 : inline_bytes));
        size_t last_cap = 0;
        int stable_rounds = 0;
        for (int round = 0; round < 100; ++round) {
            void* p0 = ar.allocate(64, 4096);
            CHECK(p0 != nullptr);
            CHECK(reinterpret_cast<uintptr_t>(p0) % 4096 == 0);
            static_cast<char*>(p0)[0] = 'p';
            static_cast<char*>(p0)[63] = 'q';
            for (int j = 0; j < 20; ++j) {
                void* p = ar.allocate(512, 16);
                CHECK(p != nullptr);
                CHECK(reinterpret_cast<uintptr_t>(p) % 16 == 0);
            }
            void* big = ar.allocate(256 * 1024, 64);
            CHECK(big != nullptr);
            CHECK(reinterpret_cast<uintptr_t>(big) % 64 == 0);
            static_cast<char*>(big)[0] = 'L';
            static_cast<char*>(big)[256 * 1024 - 1] = 'R';
            CHECK(static_cast<char*>(big)[0] == 'L');
            CHECK(static_cast<char*>(big)[256 * 1024 - 1] == 'R');
            const size_t before_reset = ar.capacity();
            CHECK(before_reset > inline_cap);
            ar.reset();
            CHECK(ar.bytes_used() == 0);
            const size_t after_reset = ar.capacity();
            CHECK(after_reset >= inline_cap);
            CHECK(after_reset <= inline_cap + MIRArena::MAX_RETAINED_EXTRA_BYTES);
            CHECK(after_reset <= before_reset);
            if (after_reset == last_cap) {
                ++stable_rounds;
            } else {
                last_cap = after_reset;
                stable_rounds = 0;
            }
        }
        CHECK(stable_rounds >= 60);
    }

    // A moderately large chunk is retained and reused, while a chunk above the
    // retention cap is freed on reset instead of being pinned by the arena.
    {
        MIRArena large(1024);
        const size_t base = large.capacity();
        void* p = large.allocate(256 * 1024, 64);
        CHECK(p != nullptr);
        CHECK(reinterpret_cast<uintptr_t>(p) % 64 == 0);
        static_cast<char*>(p)[0] = 'x';
        static_cast<char*>(p)[256 * 1024 - 1] = 'y';
        CHECK(static_cast<char*>(p)[0] == 'x');
        CHECK(static_cast<char*>(p)[256 * 1024 - 1] == 'y');
        large.reset();
        CHECK(large.bytes_used() == 0);
        const size_t retained_cap = large.capacity();
        CHECK(retained_cap > base);
        CHECK(retained_cap <= base + MIRArena::MAX_RETAINED_EXTRA_BYTES);
        void* p2 = large.allocate(256 * 1024, 64);
        CHECK(p2 == p); // the retained chunk is reused, not reallocated
        CHECK(reinterpret_cast<uintptr_t>(p2) % 64 == 0);
        large.reset();

        // Bigger than MAX_RETAINED_EXTRA_BYTES: succeeds, then reset releases
        // it (and any smaller retained spare) back to the inline capacity.
        void* huge = large.allocate(1u << 20, 64);
        CHECK(huge != nullptr);
        CHECK(reinterpret_cast<uintptr_t>(huge) % 64 == 0);
        CHECK(large.bytes_used() >= (1u << 20));
        CHECK(large.capacity() >= (1u << 20));
        large.reset();
        CHECK(large.bytes_used() == 0);
        CHECK(large.capacity() == base);
        void* again = large.allocate(1u << 20, 64);
        CHECK(again != nullptr);
        large.reset();
        CHECK(large.bytes_used() == 0);
        CHECK(large.capacity() == base);
    }

    // Large alignment padding works on a fresh chunk and across resets (the
    // retained chunk is re-aligned from its data base each time it is reused).
    {
        MIRArena aligned_arena(1024);
        for (int round = 0; round < 20; ++round) {
            void* aligned = aligned_arena.allocate(64, 4096);
            CHECK(aligned != nullptr);
            CHECK(reinterpret_cast<uintptr_t>(aligned) % 4096 == 0);
            static_cast<char*>(aligned)[0] = 'x';
            static_cast<char*>(aligned)[63] = 'y';
            CHECK(static_cast<char*>(aligned)[0] == 'x');
            CHECK(static_cast<char*>(aligned)[63] == 'y');
            aligned_arena.reset();
            CHECK(aligned_arena.bytes_used() == 0);
            CHECK(aligned_arena.capacity() <=
                  1024 + MIRArena::MAX_RETAINED_EXTRA_BYTES);
        }
    }
    return true;
}

// ── key map (the interning caches' hash map) ───────────────────────────────
static bool test_key_map() {
    MIRKeyMap m;
    CHECK(m.find(1) == MIRKeyMap::kNotFound);
    CHECK(m.size() == 0);

    m.set(1, 10);
    m.set(2, 20);
    m.set(3, 30);
    CHECK(m.find(1) == 10);
    CHECK(m.find(2) == 20);
    CHECK(m.find(3) == 30);
    CHECK(m.find(4) == MIRKeyMap::kNotFound);
    CHECK(m.size() == 3);

    // overwrite does not add an entry
    m.set(2, 22);
    CHECK(m.find(2) == 22);
    CHECK(m.size() == 3);

    // grow well past the initial capacity, then verify every entry survived the
    // rehashes (one check for the whole scan, not one per entry)
    for (uint32_t i = 0; i < 5000; ++i) m.set(1000u + i, i + 1u);
    bool all_present = m.size() == 5003;
    for (uint32_t i = 0; i < 5000 && all_present; ++i) {
        all_present = m.find(1000u + i) == i + 1u;
    }
    CHECK(all_present);
    CHECK(m.find(1) == 10);
    CHECK(m.find(4) == MIRKeyMap::kNotFound);

    // keys that hash to the same probe start still resolve (the map verifies the
    // full key, it does not trust the hash)
    const uint64_t base = 0x9E3779B97F4A7C15ull;
    m.set(base, 777);
    CHECK(m.find(base) == 777);

    m.clear();
    CHECK(m.size() == 0);
    CHECK(m.find(1) == MIRKeyMap::kNotFound);
    CHECK(m.find(1000) == MIRKeyMap::kNotFound);
    // reusable after clear
    m.set(5, 50);
    CHECK(m.find(5) == 50);
    CHECK(m.size() == 1);
    return true;
}

// ── instruction encoding ───────────────────────────────────────────────────
static bool test_instruction_encoding() {
    MIRInstruction inst = MIRInstruction::make(MIROpcode::Binary);
    CHECK(inst.opcode() == MIROpcode::Binary);
    CHECK((inst.flags() & OF_Pure) != 0);
    CHECK((inst.flags() & OF_Terminator) == 0);
    CHECK(!is_terminator(MIROpcode::Binary));
    CHECK(is_terminator(MIROpcode::Return));
    CHECK(opcode_flags(MIROpcode::Call) & OF_Call);
    CHECK(opcode_portability(MIROpcode::SizeOf) == MIRPortability::TargetLayoutDependent);

    MIROperand op = MIROperand::value(7, 3);
    CHECK(op.kind() == MIROperandKind::Value);
    CHECK(op.id == 7);
    CHECK(op.type() == 3);
    static_assert(sizeof(MIRInstruction) == 16, "MIRInstruction must stay 16 bytes");
    return true;
}

// ── build a tiny function by hand and verify + dump it ─────────────────────
static bool test_function_build_dump() {
    MIRModule module;

    MIRTypeRecord ir;
    ir.kind = MIRTypeKind::Int;
    ir.flags = TF_SIGNED;
    ir.size = 4;
    ir.alignment = 4;
    const TypeId i32 = module.types.intern(ir);
    CHECK(module.types.intern(ir) == i32); // canonical interning

    MIRArena arena;
    MIRFunction fn;
    fn.symbol = 0;
    fn.function_type = i32;

    // %v0 = const.int c0
    MIRValueDef vd;
    vd.type = i32;
    vd.def_inst = 0;
    vd.flags = VF_CONSTANT | VF_PURE;
    fn.values.push_back(vd);

    const ConstantId c0 = module.constants.add_int(i32, 42);
    const uint32_t op_off = static_cast<uint32_t>(fn.operands.size());
    CHECK(fn.operands.push(arena, MIROperand::constant(c0, i32)));

    MIRInstruction ci = MIRInstruction::make(MIROpcode::ConstInt);
    ci.result_or_place = 0;
    ci.operand_offset = op_off;
    ci.operand_count = 1;
    CHECK(fn.instructions.push(arena, ci));

    // return %v0
    const uint32_t ret_op = static_cast<uint32_t>(fn.operands.size());
    CHECK(fn.operands.push(arena, MIROperand::value(0, i32)));
    MIRInstruction ret = MIRInstruction::make(MIROpcode::Return);
    ret.operand_offset = ret_op;
    ret.operand_count = 1;
    CHECK(fn.instructions.push(arena, ret));

    MIRBlock blk;
    blk.id = 0;
    blk.inst_start = 0;
    blk.inst_count = 1; // the const; terminator follows at index 1
    CHECK(fn.blocks.push(arena, blk));
    fn.entry_block = 0;

    module.functions.push_back(fn);

    MIRVerifyResult res = verify_function(module.functions[0]);
    if (!res.ok()) {
        for (const auto& d : res.diagnostics) std::cerr << "  diag: " << d.message << "\n";
    }
    CHECK(res.ok());

    std::string dump = dump_function_str(module.functions[0], module);
    CHECK(dump.find("const.int") != std::string::npos);
    CHECK(dump.find("return") != std::string::npos);

    // an intentionally malformed function must be rejected
    MIRFunction bad = module.functions[0];
    bad.blocks[0].inst_count = 99;
    CHECK(!verify_function(bad).ok());
    return true;
}

// ── builder: control flow + storage + calls ────────────────────────────────
static bool test_builder() {
    MIRModule module;
    MIRTypeRecord ir;
    ir.kind = MIRTypeKind::Int;
    ir.flags = TF_SIGNED;
    ir.size = 4;
    ir.alignment = 4;
    const TypeId i32 = module.types.intern(ir);

    MIRTypeRecord br;
    br.kind = MIRTypeKind::Bool;
    br.size = 1;
    br.alignment = 1;
    const TypeId bool_t = module.types.intern(br);

    MIRArena arena;
    MIRFunction fn;
    fn.function_type = i32;
    MIRBuilder b(arena, module, fn);

    const BlockId entry = b.create_block();
    const BlockId then_b = b.create_block();
    const BlockId else_b = b.create_block();
    const BlockId join = b.create_block();
    fn.entry_block = entry;

    b.set_block(entry);
    const ValueId ten = b.const_int(i32, module.constants.add_int(i32, 10));
    const ValueId zero = b.const_int(i32, module.constants.add_int(i32, 0));
    const ValueId cond = b.compare(ten, zero, module.constants.add_int(i32, 1), bool_t);
    const PlaceId p = b.alloc_place(i32, MIRStorageClass::Local);
    b.cond_br(cond, then_b, else_b);

    b.set_block(then_b);
    b.store(p, ten);
    b.br(join);

    b.set_block(else_b);
    b.store(p, zero);
    b.br(join);

    b.set_block(join);
    const ValueId r = b.load(p, i32);
    b.ret(r);

    if (!b.ok()) std::cerr << "builder error: " << (b.error() ? b.error() : "?") << "\n";
    CHECK(b.ok());
    CHECK(fn.blocks.size() == 4);
    CHECK(fn.instructions.size() > 0);
    // ten is used by compare + store
    CHECK(fn.values[ten].use_count == 2);
    CHECK(fn.blocks[entry].inst_count >= 3);

    MIRVerifyResult res = verify_function(fn);
    if (!res.ok()) {
        for (const auto& d : res.diagnostics) std::cerr << "  diag: " << d.message << "\n";
    }
    CHECK(res.ok());

    std::string dump = dump_function_str(fn, module);
    CHECK(dump.find("cond_br") != std::string::npos);
    CHECK(dump.find("alloca") != std::string::npos);
    CHECK(dump.find("return") != std::string::npos);
    return true;
}

// ── emitter: straight-line function -> C ───────────────────────────────────
static bool test_emitter() {
    MIRModule module;
    MIRTypeRecord ir;
    ir.kind = MIRTypeKind::Int;
    ir.flags = TF_SIGNED;
    ir.size = 4;
    ir.alignment = 4;
    const TypeId i32 = module.types.intern(ir);

    TypeId params[2] = {i32, i32};
    MIRTypeRecord fr;
    fr.kind = MIRTypeKind::Function;
    fr.element = i32;
    fr.data_offset = module.types.append_data(params, 2);
    fr.data_count = 2;
    fr.size = 8;
    fr.alignment = 8;
    const TypeId ftype = module.types.intern(fr);

    MIRSymbolRecord srec;
    srec.kind = MIRSymbolKind::Function;
    srec.linkage = MIRLinkage::Internal;
    srec.type = ftype;
    const SymbolId sym = module.symbols.add(srec, "add", 3, "add", 3);

    MIRArena arena;
    MIRFunction fn;
    fn.symbol = sym;
    fn.function_type = ftype;
    MIRBuilder b(arena, module, fn);
    const BlockId entry = b.create_block();
    b.set_block(entry);
    fn.entry_block = entry;

    const ValueId pa = b.param(i32);
    const PlaceId ppa = b.alloc_place(i32, MIRStorageClass::Parameter);
    b.store(ppa, pa);
    const ValueId pb = b.param(i32);
    const PlaceId ppb = b.alloc_place(i32, MIRStorageClass::Parameter);
    b.store(ppb, pb);

    const ValueId la = b.load(ppa, i32);
    const ValueId lb = b.load(ppb, i32);
    const ConstantId addc = module.constants.add_int(MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Add));
    const ValueId sum = b.binary(la, lb, addc, i32);
    b.ret(sum);

    CHECK(b.ok());
    MIRVerifyResult vr = verify_function(fn);
    for (const auto& d : vr.diagnostics) std::cerr << "  emitter diag: " << d.message << "\n";
    CHECK(vr.ok());

    std::string out, err;
    CHECK(emit_function_c(fn, module, out, err));
    CHECK(out.find("add") != std::string::npos);
    CHECK(out.find("+") != std::string::npos);
    CHECK(out.find("return") != std::string::npos);
    CHECK(out.find("({") == std::string::npos); // no GNU statement expressions
    return true;
}

// ── construct-in-destination parameter alias place (A1.11) ─────────────────
static bool test_construct_dest_alias_place() {
    MIRModule module;
    MIRTypeRecord ir;
    ir.kind = MIRTypeKind::Int;
    ir.flags = TF_SIGNED;
    ir.size = 4;
    ir.alignment = 4;
    const TypeId i32 = module.types.intern(ir);
    MIRTypeRecord vr;
    vr.kind = MIRTypeKind::Void;
    const TypeId void_t = module.types.intern(vr);

    MIRTypeRecord sr;
    sr.kind = MIRTypeKind::Struct;
    sr.size = 4;
    sr.alignment = 4;
    sr.data_count = 1;
    MIRFieldInfo fx;
    fx.type = i32;
    fx.kind = static_cast<uint8_t>(MIRFieldKind::Direct);
    fx.index = 0;
    fx.name_offset = module.types.append_field_name("x", 1);
    fx.name_length = 1;
    std::vector<MIRFieldInfo> sfs{fx};
    sr.field_index = module.types.append_fields(sfs);
    const TypeId st = module.types.push(sr);
    module.types.set_name(st, "AliasStruct", 11);

    MIRTypeRecord pr;
    pr.kind = MIRTypeKind::Pointer;
    pr.element = st;
    pr.size = 8;
    pr.alignment = 8;
    const TypeId ptr_t = module.types.intern(pr);

    TypeId ptypes[1] = {ptr_t};
    MIRTypeRecord fr;
    fr.kind = MIRTypeKind::Function;
    fr.element = void_t;
    fr.data_offset = module.types.append_data(ptypes, 1);
    fr.data_count = 1;
    fr.size = 0;
    fr.alignment = 8;
    const TypeId ftype = module.types.intern(fr);

    MIRSymbolRecord sym_rec;
    sym_rec.kind = MIRSymbolKind::Function;
    sym_rec.type = ftype;
    const SymbolId sym = module.symbols.add(sym_rec, "cd_alias", 8, "cd_alias", 8);

    MIRArena arena;
    MIRFunction fn;
    fn.symbol = sym;
    fn.function_type = ftype;
    MIRBuilder b(arena, module, fn);
    const BlockId entry = b.create_block();
    fn.entry_block = entry;
    b.set_block(entry);
    const ValueId pv = b.param(ptr_t);
    const PlaceId p = b.alloc_alias_place(st, 0, pv);
    CHECK(p != MIR_INVALID_ID);
    CHECK(fn.places[p].alias_value == pv);
    CHECK(fn.places[p].alias_param_index == 0u);
    const ConstantId fx_c = module.constants.add_string(MIR_INVALID_ID, "x", 1);
    b.field_store(p, fx_c, b.const_int(i32, module.constants.add_int(i32, 5)));
    b.ret_void();
    CHECK(b.ok());
    CHECK(verify_function(fn).ok());
    CHECK(check_function_moves(module, fn, 0).ok());
    std::string out, err;
    CHECK(emit_function_c(fn, module, out, err));
    CHECK(out.find("__chx_a0") != std::string::npos);
    CHECK(out.find("(*__chx_a0).x") != std::string::npos);
    return true;
}

// ── borrow opcodes (S4.3) ──────────────────────────────────────────────────
static bool test_borrow_opcodes() {
    MIRModule module;
    MIRTypeRecord ir;
    ir.kind = MIRTypeKind::Int;
    ir.flags = TF_SIGNED;
    ir.size = 4;
    ir.alignment = 4;
    const TypeId i32 = module.types.intern(ir);

    MIRTypeRecord vr;
    vr.kind = MIRTypeKind::Void;
    const TypeId void_t = module.types.intern(vr);

    MIRTypeRecord pr;
    pr.kind = MIRTypeKind::Pointer;
    pr.element = i32;
    pr.size = 8;
    pr.alignment = 8;
    const TypeId ptr_t = module.types.intern(pr);

    MIRTypeRecord rr;
    rr.kind = MIRTypeKind::Reference;
    rr.element = i32;
    rr.size = 8;
    rr.alignment = 8;
    const TypeId ref_t = module.types.intern(rr);

    MIRTypeRecord fr;
    fr.kind = MIRTypeKind::Function;
    fr.element = void_t;
    fr.size = 8;
    fr.alignment = 8;
    const TypeId ftype = module.types.intern(fr);
    MIRSymbolRecord srec;
    srec.kind = MIRSymbolKind::Function;
    srec.type = ftype;
    const SymbolId sym = module.symbols.add(srec, "borrows", 7, "borrows", 7);

    MIRArena arena;
    MIRFunction fn;
    fn.symbol = sym;
    fn.function_type = ftype;
    MIRBuilder b(arena, module, fn);
    const BlockId entry = b.create_block();
    fn.entry_block = entry;
    b.set_block(entry);
    const PlaceId x = b.alloc_place(i32);
    b.store(x, b.const_int(i32, module.constants.add_int(i32, 7)));
    fn.places[x].init_state = static_cast<uint8_t>(MIRInitState::Initialized);
    const ValueId addr = b.address_of(x, ptr_t);
    const ConstantId region = module.constants.add_int(i32, 0);
    const ValueId shared = b.borrow(addr, region, ref_t, false);
    const ValueId mutable_borrow = b.borrow(addr, region, ref_t, true);
    b.ret_void();
    CHECK(b.ok());
    CHECK(verify_function(fn).ok());

    const std::string dump = dump_function_str(fn, module);
    CHECK(dump.find("borrow") != std::string::npos);
    CHECK(dump.find("borrow_mut") != std::string::npos);

    std::string out, err;
    CHECK(emit_function_c(fn, module, out, err));
    CHECK(out.find("&") != std::string::npos);
    CHECK(!out.empty());
    (void) shared;
    (void) mutable_borrow;
    return true;
}

// ── emitter: control flow (labels + gotos) ─────────────────────────────────
static bool test_control_flow_emitter() {
    MIRModule module;
    MIRTypeRecord ir;
    ir.kind = MIRTypeKind::Int;
    ir.flags = TF_SIGNED;
    ir.size = 4;
    ir.alignment = 4;
    const TypeId i32 = module.types.intern(ir);
    MIRTypeRecord br;
    br.kind = MIRTypeKind::Bool;
    br.size = 1;
    br.alignment = 1;
    const TypeId bool_t = module.types.intern(br);

    MIRTypeRecord fr;
    fr.kind = MIRTypeKind::Function;
    fr.element = i32;
    fr.size = 8;
    fr.alignment = 8;
    const TypeId ftype = module.types.intern(fr);

    MIRSymbolRecord srec;
    srec.kind = MIRSymbolKind::Function;
    srec.linkage = MIRLinkage::Internal;
    srec.type = ftype;
    const SymbolId sym = module.symbols.add(srec, "pick", 4, "pick", 4);

    MIRArena arena;
    MIRFunction fn;
    fn.symbol = sym;
    fn.function_type = ftype;
    MIRBuilder b(arena, module, fn);
    const BlockId entry = b.create_block();
    const BlockId then_b = b.create_block();
    const BlockId else_b = b.create_block();
    const BlockId join = b.create_block();
    b.set_block(entry);
    fn.entry_block = entry;
    const ValueId ten = b.const_int(i32, module.constants.add_int(i32, 10));
    const ValueId zero = b.const_int(i32, module.constants.add_int(i32, 0));
    const ValueId cond = b.compare(ten, zero, module.constants.add_int(MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)), bool_t);
    const PlaceId p = b.alloc_place(i32, MIRStorageClass::Local);
    b.cond_br(cond, then_b, else_b);
    b.set_block(then_b);
    b.store(p, ten);
    b.br(join);
    b.set_block(else_b);
    b.store(p, zero);
    b.br(join);
    b.set_block(join);
    b.ret(b.load(p, i32));

    CHECK(b.ok());
    std::string out, err;
    if (!emit_function_c(fn, module, out, err)) {
        std::cerr << "  cf emit error: " << err << "\n";
        return false;
    }
    CHECK(out.find("goto __chx_bb") != std::string::npos);
    CHECK(out.find("if (") != std::string::npos);
    // `then_b` (1) begins at the instruction right after the terminator, so the
    // true arm *falls through*: the emitter jumps only on the false arm, on the
    // negated condition, and emits no `else goto`.
    CHECK(out.find("if (!(") != std::string::npos);
    CHECK(out.find("else goto") == std::string::npos);
    // Every block a terminator really jumps to carries a label (`else_b` 2,
    // `join` 3) ...
    CHECK(out.find("__chx_bb2:;") != std::string::npos);
    CHECK(out.find("__chx_bb3:;") != std::string::npos);
    // ... and a block nothing jumps to carries none: a dead label is not emitted
    // (`emit_function_c`). That is the entry block, and now also `then_b`, whose
    // only reference was the fall-through arm above.
    CHECK(out.find("__chx_bb0:;") == std::string::npos);
    CHECK(out.find("__chx_bb1:;") == std::string::npos);
    // `join` is reached by exactly one jump: `then_b`'s `br` is not a
    // fall-through (the block after it is `else_b`), while `else_b`'s `br` jumps
    // to the block that immediately follows, so it emits no instruction at all.
    const std::size_t first_join = out.find("goto __chx_bb3;");
    CHECK(first_join != std::string::npos);
    CHECK(out.find("goto __chx_bb3;", first_join + 1) == std::string::npos);
    return true;
}

// ── emitter: named aggregate types ─────────────────────────────────────────
static bool test_type_names() {
    MIRModule module;
    MIRTypeRecord sr;
    sr.kind = MIRTypeKind::Struct;
    sr.size = 8;
    sr.alignment = 4;
    const TypeId s = module.types.intern(sr);
    module.types.set_name(s, "main_Point", 10);
    CHECK(c_type_of(module, s) == "struct main_Point");

    MIRTypeRecord pr;
    pr.kind = MIRTypeKind::Pointer;
    pr.flags = TF_MUTABLE;
    pr.size = 8;
    pr.alignment = 8;
    pr.element = s;
    const TypeId ptr = module.types.intern(pr);
    CHECK(c_type_of(module, ptr) == "struct main_Point*");

    MIRTypeRecord cpr;
    cpr.kind = MIRTypeKind::Pointer;
    cpr.size = 8;
    cpr.alignment = 8;
    cpr.element = s;
    const TypeId cptr = module.types.intern(cpr);
    CHECK(c_type_of(module, cptr) == "const struct main_Point*");
    return true;
}

// ── layout: MIR-computed aggregate layout vs. what a C compiler computes ────
//
// C mirrors of the aggregates built below. `CHECK_AGG`/`CHECK_FIELD` compare
// the MIR-computed size/alignment/offsets against the C compiler's
// `sizeof`/`offsetof`, so the layout pass is pinned to the real ABI it must
// agree with: the emitter writes the fields out and lets the C compiler lay
// them out, so MIR's numbers have to match. MIRTests is built by whatever C++
// compiler is configured, so the mirrors avoid anything with a non-obvious
// spelling (long double, empty aggregates, bitfields).
#if defined(_MSC_VER)
#define MIR_TEST_ALIGNED(n) __declspec(align(n))
#else
#define MIR_TEST_ALIGNED(n) __attribute__((aligned(n)))
#endif

/** The C compiler's alignment of `T`, derived from `offsetof` (portable across
 *  MSVC, whose C mode has no `_Alignof`). */
template <typename T> struct MirrorAlignProbe { char c; T t; };
template <typename T> static uint32_t mir_c_align() {
    return static_cast<uint32_t>(offsetof(MirrorAlignProbe<T>, t));
}

struct MirrorCharInt { char c; int i; };
struct MirrorIntChar { int i; char c; };
struct MirrorCharDoubleInt { char c; double d; int i; };
struct MirrorPtrChar { void* p; char c; };
struct MirrorIntArr3Char { int a[3]; char c; };
struct MirrorInner { int i; char c; };
struct MirrorOuter { char c; struct MirrorInner in; char d; };
union MirrorUnion { int i; char c; double d; };
struct MirrorVariantCaseA { char c; };
struct MirrorVariantCaseB { double d; int i; };
struct MirrorVariant {
    int __chx__vt_621827;
    union {
        struct MirrorVariantCaseA A;
        struct MirrorVariantCaseB B;
    };
};
struct MIR_TEST_ALIGNED(16) MirrorOverAligned { int i; };

#define CHECK_AGG(module, id, ctype)                                           \
    do {                                                                       \
        CHECK((module).types.get(id).size == sizeof(ctype));                    \
        CHECK((module).types.get(id).alignment == mir_c_align<ctype>());        \
    } while (0)
#define CHECK_FIELD(module, id, fname, expected)                               \
    CHECK(mir_field_offset_named(module, (id), (fname)) ==                     \
          static_cast<uint32_t>(expected))

/** `offset` of the field of `agg` named `name`, or MIR_INVALID_ID. */
static uint32_t mir_field_offset_named(const MIRModule& m, TypeId agg,
                                       const char* name) {
    const MIRTypeRecord& r = m.types.get(agg);
    for (uint32_t i = 0; i < r.data_count; ++i) {
        const MIRFieldInfo* f = m.types.field_of(agg, i);
        if (f && m.types.field_name_of(*f) == name) return f->offset;
    }
    return MIR_INVALID_ID;
}

struct FieldSpec {
    const char* name;
    TypeId type;
    uint32_t align = 0;
    MIRFieldKind kind = MIRFieldKind::Direct;
    uint8_t flags = MFF_NONE;
};

static TypeId mir_layout_int(MIRModule& m, uint32_t size, MIRIntKind ik) {
    MIRTypeRecord r;
    r.kind = MIRTypeKind::Int;
    r.flags = TF_SIGNED;
    r.size = size;
    r.alignment = size;
    r.int_kind = ik;
    return m.types.intern(r);
}

static TypeId mir_layout_float(MIRModule& m, uint32_t size) {
    MIRTypeRecord r;
    r.kind = MIRTypeKind::Float;
    r.size = size;
    r.alignment = size;
    return m.types.intern(r);
}

static TypeId mir_layout_ptr(MIRModule& m, TypeId pointee) {
    MIRTypeRecord r;
    r.kind = MIRTypeKind::Pointer;
    r.flags = TF_MUTABLE;
    r.size = 8;
    r.alignment = 8;
    r.element = pointee;
    return m.types.intern(r);
}

static TypeId mir_layout_array(MIRModule& m, TypeId elem, uint32_t count) {
    MIRTypeRecord r;
    r.kind = MIRTypeKind::Array;
    r.element = elem;
    r.data_count = count;
    r.size = m.types.get(elem).size * count;
    r.alignment = m.types.get(elem).alignment;
    return m.types.intern(r);
}

/** Build an aggregate record with fields, then lay it out (as the type
 *  builder does) and return its id. */
static TypeId mir_layout_agg(MIRModule& m, MIRTypeKind kind,
                             const std::vector<FieldSpec>& fields,
                             uint32_t explicit_align = 0) {
    MIRTypeRecord r;
    r.kind = kind;
    r.explicit_alignment = explicit_align;
    r.data_count = static_cast<uint32_t>(fields.size());
    std::vector<MIRFieldInfo> fs;
    for (const FieldSpec& f : fields) {
        MIRFieldInfo fi;
        fi.type = f.type;
        fi.kind = static_cast<uint8_t>(f.kind);
        fi.flags = f.flags;
        fi.align = f.align;
        fi.index = static_cast<uint32_t>(fs.size());
        fi.name_length = static_cast<uint32_t>(std::string(f.name).size());
        fi.name_offset = m.types.append_field_name(f.name, fi.name_length);
        fs.push_back(fi);
    }
    r.field_index = fs.empty() ? MIR_INVALID_ID : m.types.append_fields(fs);
    const TypeId id = static_cast<TypeId>(m.types.types.size());
    r.decl = id + 0x1000u; // distinct identity per aggregate
    m.types.types.push_back(r);
    compute_aggregate_layout(m.types, id, explicit_align);
    return id;
}

static bool test_aggregate_layout() {
    MIRModule m;
    const TypeId ch = mir_layout_int(m, 1, IK_CHAR);
    const TypeId i32 = mir_layout_int(m, 4, IK_INT);
    const TypeId i64 = mir_layout_int(m, 8, IK_I64);
    const TypeId dbl = mir_layout_float(m, 8);
    const TypeId ptr = mir_layout_ptr(m, ch);

    // {char, int}: the int needs 3 bytes of padding after the char
    {
        const TypeId t = mir_layout_agg(m, MIRTypeKind::Struct, {{"c", ch}, {"i", i32}});
        CHECK_AGG(m, t, MirrorCharInt);
        CHECK_FIELD(m, t, "c", offsetof(MirrorCharInt, c));
        CHECK_FIELD(m, t, "i", offsetof(MirrorCharInt, i));
    }
    // {int, char}: trailing padding to the alignment
    {
        const TypeId t = mir_layout_agg(m, MIRTypeKind::Struct, {{"i", i32}, {"c", ch}});
        CHECK_AGG(m, t, MirrorIntChar);
        CHECK_FIELD(m, t, "i", offsetof(MirrorIntChar, i));
        CHECK_FIELD(m, t, "c", offsetof(MirrorIntChar, c));
    }
    // {char, double, int}: 8-byte alignment, interior and trailing padding
    {
        const TypeId t = mir_layout_agg(m, MIRTypeKind::Struct,
                                        {{"c", ch}, {"d", dbl}, {"i", i32}});
        CHECK_AGG(m, t, MirrorCharDoubleInt);
        CHECK_FIELD(m, t, "c", offsetof(MirrorCharDoubleInt, c));
        CHECK_FIELD(m, t, "d", offsetof(MirrorCharDoubleInt, d));
        CHECK_FIELD(m, t, "i", offsetof(MirrorCharDoubleInt, i));
    }
    // {void*, char}
    {
        const TypeId t = mir_layout_agg(m, MIRTypeKind::Struct, {{"p", ptr}, {"c", ch}});
        CHECK_AGG(m, t, MirrorPtrChar);
        CHECK_FIELD(m, t, "p", offsetof(MirrorPtrChar, p));
        CHECK_FIELD(m, t, "c", offsetof(MirrorPtrChar, c));
    }
    // {int[3], char}: the array's stride and alignment come from its element
    {
        const TypeId arr = mir_layout_array(m, i32, 3);
        CHECK(m.types.get(arr).size == sizeof(((struct MirrorIntArr3Char*)0)->a));
        CHECK(m.types.get(arr).alignment == mir_c_align<int>());
        const TypeId t = mir_layout_agg(m, MIRTypeKind::Struct, {{"a", arr}, {"c", ch}});
        CHECK_AGG(m, t, MirrorIntArr3Char);
        CHECK_FIELD(m, t, "a", offsetof(MirrorIntArr3Char, a));
        CHECK_FIELD(m, t, "c", offsetof(MirrorIntArr3Char, c));
    }
    // nested aggregate by value
    {
        const TypeId inner = mir_layout_agg(m, MIRTypeKind::Struct, {{"i", i32}, {"c", ch}});
        CHECK_AGG(m, inner, MirrorInner);
        const TypeId outer = mir_layout_agg(m, MIRTypeKind::Struct,
                                            {{"c", ch}, {"in", inner}, {"d", ch}});
        CHECK_AGG(m, outer, MirrorOuter);
        CHECK_FIELD(m, outer, "c", offsetof(MirrorOuter, c));
        CHECK_FIELD(m, outer, "in", offsetof(MirrorOuter, in));
        CHECK_FIELD(m, outer, "d", offsetof(MirrorOuter, d));
        // a field that does not exist
        CHECK(mir_field_offset_named(m, outer, "nope") == MIR_INVALID_ID);
    }
    // union: every field at offset 0, sized by the largest member
    {
        const TypeId u = mir_layout_agg(m, MIRTypeKind::Union,
                                        {{"i", i32}, {"c", ch}, {"d", dbl}});
        CHECK_AGG(m, u, MirrorUnion);
        CHECK_FIELD(m, u, "i", offsetof(MirrorUnion, i));
        CHECK_FIELD(m, u, "c", offsetof(MirrorUnion, c));
        CHECK_FIELD(m, u, "d", offsetof(MirrorUnion, d));
    }
    // variant: bases, then the `int` tag, then a union of the case payloads
    {
        const TypeId case_a = mir_layout_agg(m, MIRTypeKind::Struct,
                                             {{{"c", ch}}});
        const TypeId case_b = mir_layout_agg(m, MIRTypeKind::Struct,
                                             {{"d", dbl}, {"i", i32}});
        CHECK_AGG(m, case_a, MirrorVariantCaseA);
        CHECK_AGG(m, case_b, MirrorVariantCaseB);
        const TypeId v = mir_layout_agg(m, MIRTypeKind::Variant,
                                        {{"__chx__vt_621827", i32, 0, MIRFieldKind::VariantTag},
                                         {"A", case_a, 0, MIRFieldKind::VariantCase},
                                         {"B", case_b, 0, MIRFieldKind::VariantCase}});
        CHECK_AGG(m, v, MirrorVariant);
        CHECK_FIELD(m, v, "__chx__vt_621827", offsetof(MirrorVariant, __chx__vt_621827));
        CHECK_FIELD(m, v, "A", offsetof(MirrorVariant, A));
        CHECK_FIELD(m, v, "B", offsetof(MirrorVariant, B));
    }
    // a variant with an inherited base: the base is laid out first
    {
        const TypeId base = mir_layout_agg(m, MIRTypeKind::Struct, {{"i", i32}});
        const TypeId case_a = mir_layout_agg(m, MIRTypeKind::Struct, {{"c", ch}});
        const TypeId v = mir_layout_agg(m, MIRTypeKind::Variant,
                                        {{"Base", base, 0, MIRFieldKind::Base},
                                         {"__chx__vt_621827", i32, 0, MIRFieldKind::VariantTag},
                                         {"A", case_a, 0, MIRFieldKind::VariantCase}});
        CHECK_FIELD(m, v, "Base", 0u);
        CHECK_FIELD(m, v, "__chx__vt_621827", 4u);
        CHECK_FIELD(m, v, "A", 8u);
        CHECK(m.types.get(v).size == 12u);
        CHECK(m.types.get(v).alignment == 4u);
    }
    // an explicit over-alignment (`__chx_align_struct(N)`) raises the alignment
    // and pads the size
    {
        const TypeId t = mir_layout_agg(m, MIRTypeKind::Struct, {{"i", i32}}, 16);
        CHECK_AGG(m, t, MirrorOverAligned);
        CHECK_FIELD(m, t, "i", offsetof(MirrorOverAligned, i));
    }
    // an explicit alignment on a member raises only that member's alignment
    {
        const TypeId t = mir_layout_agg(m, MIRTypeKind::Struct,
                                        {{"a", i64}, {"b", ch, 32}});
        CHECK_FIELD(m, t, "a", 0u);
        CHECK_FIELD(m, t, "b", 32u);
        CHECK(m.types.get(t).size == 64u);
        CHECK(m.types.get(t).alignment == 32u);
    }
    // an empty aggregate stays empty rather than gaining a phantom byte
    {
        const TypeId t = mir_layout_agg(m, MIRTypeKind::Struct, {});
        CHECK(m.types.get(t).size == 0u);
        CHECK(m.types.get(t).alignment == 1u);
    }
    return true;
}

// ── aggregate access plan (core service for backends that build the type) ──
// `compute_aggregate_plan` turns an aggregate's field/offset layout into the
// ordered element list a backend indexes with GEP — one element per padding run
// and one shared element per union/variant overlap group. It is a pure function
// of the type table, so it is pinned here; the LLVM backend (the only consumer
// today) reads it instead of re-deriving one, and a future JVM/JS backend gets
// the same sequence.
static bool test_aggregate_plan() {
    MIRModule m;
    const TypeId ch = mir_layout_int(m, 1, IK_CHAR);
    const TypeId i32 = mir_layout_int(m, 4, IK_INT);
    const TypeId i64 = mir_layout_int(m, 8, IK_I64);
    const TypeId dbl = mir_layout_float(m, 8);

    // a non-aggregate has no plan
    {
        MIRAggregatePlan p;
        CHECK(!compute_aggregate_plan(m.types, i32, p));
        CHECK(p.elements.empty());
    }
    // {char, int}: a padding element precedes the int
    {
        const TypeId t = mir_layout_agg(m, MIRTypeKind::Struct, {{"c", ch}, {"i", i32}});
        MIRAggregatePlan p;
        CHECK(compute_aggregate_plan(m.types, t, p));
        CHECK(p.size == m.types.get(t).size);
        CHECK(p.alignment == m.types.get(t).alignment);
        CHECK(p.elements.size() == 3u);
        CHECK(p.elements[0].first_field == 0u && p.elements[0].field_count == 1u &&
              p.elements[0].rep_type == ch);
        CHECK(p.elements[1].first_field == MIR_INVALID_ID && p.elements[1].pad_bytes == 3u);
        CHECK(p.elements[2].first_field == 1u && p.elements[2].field_count == 1u &&
              p.elements[2].rep_type == i32);
        CHECK(p.field_elem.size() == 2u);
        CHECK(p.field_elem[0] == 0u);
        CHECK(p.field_elem[1] == 2u);
    }
    // {int, char}: trailing padding, no interior padding
    {
        const TypeId t = mir_layout_agg(m, MIRTypeKind::Struct, {{"i", i32}, {"c", ch}});
        MIRAggregatePlan p;
        CHECK(compute_aggregate_plan(m.types, t, p));
        CHECK(p.elements.size() == 3u);
        CHECK(p.elements[0].rep_type == i32);
        CHECK(p.elements[1].rep_type == ch);
        CHECK(p.elements[2].first_field == MIR_INVALID_ID && p.elements[2].pad_bytes == 3u);
        CHECK(p.field_elem[0] == 0u && p.field_elem[1] == 1u);
    }
    // union: one shared element, represented by the largest aligned member
    {
        const TypeId u = mir_layout_agg(m, MIRTypeKind::Union,
                                        {{"i", i32}, {"c", ch}, {"d", dbl}});
        MIRAggregatePlan p;
        CHECK(compute_aggregate_plan(m.types, u, p));
        CHECK(p.elements.size() == 1u);
        CHECK(p.elements[0].first_field == 0u);
        CHECK(p.elements[0].field_count == 3u);
        CHECK(p.elements[0].rep_type == dbl);
        CHECK(p.field_elem.size() == 3u);
        CHECK(p.field_elem[0] == 0u && p.field_elem[1] == 0u && p.field_elem[2] == 0u);
    }
    // variant: tag, padding, then one shared element for the case payloads
    {
        const TypeId case_a = mir_layout_agg(m, MIRTypeKind::Struct, {{"c", ch}});
        const TypeId case_b = mir_layout_agg(m, MIRTypeKind::Struct, {{"d", dbl}, {"i", i32}});
        const TypeId v = mir_layout_agg(m, MIRTypeKind::Variant,
                                        {{"__chx__vt_621827", i32, 0, MIRFieldKind::VariantTag},
                                         {"A", case_a, 0, MIRFieldKind::VariantCase},
                                         {"B", case_b, 0, MIRFieldKind::VariantCase}});
        MIRAggregatePlan p;
        CHECK(compute_aggregate_plan(m.types, v, p));
        CHECK(p.elements.size() == 3u);
        CHECK(p.elements[0].rep_type == i32);               // tag
        CHECK(p.elements[1].first_field == MIR_INVALID_ID); // padding to the overlap
        CHECK(p.elements[1].pad_bytes == 4u);
        CHECK(p.elements[2].first_field == 1u);             // A and B share it
        CHECK(p.elements[2].field_count == 2u);
        CHECK(p.elements[2].rep_type == case_b);            // largest aligned case
        CHECK(p.field_elem[0] == 0u && p.field_elem[1] == 2u && p.field_elem[2] == 2u);
    }
    // over-alignment pads the tail
    {
        const TypeId t = mir_layout_agg(m, MIRTypeKind::Struct, {{"i", i32}}, 16);
        MIRAggregatePlan p;
        CHECK(compute_aggregate_plan(m.types, t, p));
        CHECK(p.elements.size() == 2u);
        CHECK(p.elements[0].rep_type == i32);
        CHECK(p.elements[1].pad_bytes == 12u);
    }
    // an explicitly aligned member creates interior padding
    {
        const TypeId t = mir_layout_agg(m, MIRTypeKind::Struct, {{"a", i64}, {"b", ch, 32}});
        MIRAggregatePlan p;
        CHECK(compute_aggregate_plan(m.types, t, p));
        CHECK(p.elements.size() == 4u);
        CHECK(p.elements[0].rep_type == i64);
        CHECK(p.elements[1].pad_bytes == 24u);
        CHECK(p.elements[2].rep_type == ch);
        CHECK(p.elements[3].pad_bytes == 31u);
        CHECK(p.field_elem[0] == 0u && p.field_elem[1] == 2u);
    }
    return true;
}

// ── per-function facts (action B) ──────────────────────────────────────────
// `compute_function_facts` is the analysis the C emitter used to run inline;
// these pin the answers both the emitter and any future backend read.
static bool test_function_facts() {
    MIRModule module;
    MIRTypeRecord ir;
    ir.kind = MIRTypeKind::Int;
    ir.flags = TF_SIGNED;
    ir.size = 4;
    ir.alignment = 4;
    const TypeId i32 = module.types.intern(ir);
    MIRTypeRecord br;
    br.kind = MIRTypeKind::Bool;
    br.size = 1;
    br.alignment = 1;
    const TypeId bool_t = module.types.intern(br);

    // a) a scalar parameter written once by its own spill is its argument
    {
        TypeId params[2] = {i32, i32};
        MIRTypeRecord fr;
        fr.kind = MIRTypeKind::Function;
        fr.element = i32;
        fr.data_offset = module.types.append_data(params, 2);
        fr.data_count = 2;
        fr.size = 8;
        fr.alignment = 8;
        const TypeId ftype = module.types.intern(fr);

        MIRArena arena;
        MIRFunction fn;
        fn.function_type = ftype;
        MIRBuilder b(arena, module, fn);
        const BlockId entry = b.create_block();
        b.set_block(entry);
        fn.entry_block = entry;

        const ValueId pa = b.param(i32);
        const PlaceId ppa = b.alloc_place(i32, MIRStorageClass::Parameter);
        b.store(ppa, pa);
        const ValueId pb = b.param(i32);
        const PlaceId ppb = b.alloc_place(i32, MIRStorageClass::Parameter);
        b.store(ppb, pb);
        const ValueId la = b.load(ppa, i32);
        const ValueId lb = b.load(ppb, i32);
        const ValueId sum = b.binary(
            la, lb, module.constants.add_int(MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Add)), i32);
        b.ret(sum);
        CHECK(b.ok());

        MIRFunctionFacts f;
        compute_function_facts(module, fn, f);
        // both parameter places are aliased to their argument, in order
        CHECK(f.param_alias.size() == fn.places.size());
        CHECK(f.param_alias[ppa] == 0u);
        CHECK(f.param_alias[ppb] == 1u);
        CHECK(f.place_writes[ppa] == 1u);
        CHECK(f.place_writes[ppb] == 1u);
        CHECK(f.place_addressed[ppa] == 0u);
        // every `Param` instruction carries its argument index
        uint32_t params_seen = 0;
        for (uint32_t ii = 0; ii < fn.instructions.size(); ++ii) {
            if (fn.instructions[ii].opcode() != MIROpcode::Param) continue;
            CHECK(f.param_index_at_inst[ii] == params_seen);
            ++params_seen;
        }
        CHECK(params_seen == 2u);
        // one block, nothing jumps to it, nothing falls through
        CHECK(f.block_start[entry] == 0u);
        CHECK(f.block_starts_inst[0] == 1u);
        CHECK(f.block_referenced[entry] == 0u);
        CHECK(f.label_at_inst[0] == MIR_INVALID_ID);
    }

    // b) a two-arm branch: the fall-through arm is not a reference and gets no
    //    label; the other arm does
    {
        MIRTypeRecord fr;
        fr.kind = MIRTypeKind::Function;
        fr.element = i32;
        fr.size = 8;
        fr.alignment = 8;
        const TypeId ftype = module.types.intern(fr);

        MIRArena arena;
        MIRFunction fn;
        fn.function_type = ftype;
        MIRBuilder b(arena, module, fn);
        const BlockId entry = b.create_block();
        const BlockId then_b = b.create_block();
        const BlockId else_b = b.create_block();
        const BlockId join = b.create_block();
        b.set_block(entry);
        fn.entry_block = entry;
        const ValueId ten = b.const_int(i32, module.constants.add_int(i32, 10));
        const ValueId zero = b.const_int(i32, module.constants.add_int(i32, 0));
        const ValueId cond = b.compare(
            ten, zero, module.constants.add_int(MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Eq)),
            bool_t);
        const PlaceId p = b.alloc_place(i32, MIRStorageClass::Local);
        b.cond_br(cond, then_b, else_b);
        b.set_block(then_b);
        b.store(p, ten);
        b.br(join);
        b.set_block(else_b);
        b.store(p, zero);
        b.br(join);
        b.set_block(join);
        b.ret(b.load(p, i32));
        CHECK(b.ok());

        MIRFunctionFacts f;
        compute_function_facts(module, fn, f);
        CHECK(f.block_start[entry] == 0u);
        // the arm that starts right after the terminator falls through: no
        // reference, hence no label
        const uint32_t then_start = f.block_start[then_b];
        CHECK(f.block_starts_inst[then_start] == 1u);
        CHECK(f.is_fallthrough_inst(fn, then_start - 1, then_b));
        CHECK(f.block_referenced[then_b] == 0u);
        CHECK(f.label_at_inst[then_start] == MIR_INVALID_ID);
        // the other arm and the join are jumped to and labelled
        const uint32_t else_start = f.block_start[else_b];
        const uint32_t join_start = f.block_start[join];
        CHECK(f.block_referenced[else_b] == 1u);
        CHECK(f.block_referenced[join] == 1u);
        CHECK(f.label_at_inst[else_start] == else_b);
        CHECK(f.label_at_inst[join_start] == join);
        // `then_b`'s branch to `join` is a real jump; `else_b`'s is a fall-through
        CHECK(!f.is_fallthrough_inst(fn, else_start - 1, join));
        CHECK(f.is_fallthrough_inst(fn, join_start - 1, join));
        // the local is written twice: never a parameter alias
        CHECK(f.place_writes[p] == 2u);
        CHECK(f.param_alias[p] == MIR_INVALID_ID);
    }

    // c) escape + last-write tracking over every place: a local named by its
    //    address escapes; a scalar local loaded then written has a later write
    {
        MIRTypeRecord fr;
        fr.kind = MIRTypeKind::Function;
        fr.element = i32;
        fr.size = 8;
        fr.alignment = 8;
        const TypeId ftype = module.types.intern(fr);
        MIRTypeRecord pr;
        pr.kind = MIRTypeKind::Pointer;
        pr.element = i32;
        pr.size = 8;
        pr.alignment = 8;
        const TypeId pi32 = module.types.intern(pr);

        MIRArena arena;
        MIRFunction fn;
        fn.function_type = ftype;
        MIRBuilder b(arena, module, fn);
        const BlockId entry = b.create_block();
        b.set_block(entry);
        fn.entry_block = entry;

        const ValueId ten = b.const_int(i32, module.constants.add_int(i32, 10));
        const PlaceId escaped = b.alloc_place(i32, MIRStorageClass::Local);
        const PlaceId plain = b.alloc_place(i32, MIRStorageClass::Local);
        b.store(plain, ten);
        const ValueId l = b.load(plain, i32);
        b.store(plain, l); // a write after the load
        const ValueId addr = b.address_of(escaped, pi32);
        (void)addr;
        b.ret(b.load(plain, i32));
        CHECK(b.ok());

        MIRFunctionFacts f;
        compute_function_facts(module, fn, f);
        // `escaped` is named by `AddressOf`: its address escapes
        CHECK(f.place_escaped[escaped] == 1u);
        // `plain` is only loaded/stored directly: it does not escape
        CHECK(f.place_escaped[plain] == 0u);
        // and it is written twice, with the last write *after* the load
        CHECK(f.place_writes[plain] == 2u);
        CHECK(f.place_last_write[plain] != MIR_INVALID_ID);
        CHECK(f.place_last_write[plain] > fn.values[l].def_inst);
        // an escaped place that is never written has no last write
        CHECK(f.place_last_write[escaped] == MIR_INVALID_ID);
    }
    return true;
}

// ── per-value facts (action B) ──────────────────────────────────────────────
// `MIRValueFacts` publishes the single-use / pure classification the C emitter's
// inline compaction and any other backend read, instead of each re-deriving it
// from `MIRValueDef::use_count` and the opcode flags.
static bool test_value_facts() {
    MIRModule module;
    MIRTypeRecord ir;
    ir.kind = MIRTypeKind::Int;
    ir.flags = TF_SIGNED;
    ir.size = 4;
    ir.alignment = 4;
    const TypeId i32 = module.types.intern(ir);

    TypeId params[1] = {i32};
    MIRTypeRecord fr;
    fr.kind = MIRTypeKind::Function;
    fr.element = i32;
    fr.data_offset = module.types.append_data(params, 1);
    fr.data_count = 1;
    fr.size = 8;
    fr.alignment = 8;
    const TypeId ftype = module.types.intern(fr);

    MIRArena arena;
    MIRFunction fn;
    fn.function_type = ftype;
    MIRBuilder b(arena, module, fn);
    const BlockId entry = b.create_block();
    b.set_block(entry);
    fn.entry_block = entry;

    const ValueId pa = b.param(i32);
    const PlaceId ppa = b.alloc_place(i32, MIRStorageClass::Parameter);
    b.store(ppa, pa);
    const ValueId la = b.load(ppa, i32);
    // `la` is read twice, so it is not a single-use candidate
    const ValueId sum = b.binary(
        la, la, module.constants.add_int(MIR_INVALID_ID, static_cast<uint64_t>(MIRBinaryOp::Add)), i32);
    b.ret(sum);
    CHECK(b.ok());

    MIRValueFacts vf;
    compute_value_facts(module, fn, vf);
    CHECK(vf.def_opcode.size() == fn.values.size());
    CHECK(vf.def_opcode[pa] == static_cast<uint16_t>(MIROpcode::Param));
    CHECK(vf.def_opcode[la] == static_cast<uint16_t>(MIROpcode::Load));
    CHECK(vf.def_opcode[sum] == static_cast<uint16_t>(MIROpcode::Binary));
    // a `Param` is used once and is pure
    CHECK(vf.single_use[pa] == 1u);
    CHECK(vf.single_use_pure[pa] == 1u);
    // a twice-read load is neither
    CHECK(vf.single_use[la] == 0u);
    CHECK(vf.single_use_pure[la] == 0u);
    // a single-use `Binary` is pure; a single-use `Load` would be single_use but
    // not single_use_pure (covered below)
    CHECK(vf.single_use[sum] == 1u);
    CHECK(vf.single_use_pure[sum] == 1u);

    // first / last use instruction: `la` is read twice by the same `Binary`,
    // so it has one use instruction; `sum` is used later by the return.
    CHECK(vf.first_use_inst[la] == fn.values[sum].def_inst);
    CHECK(vf.last_use_inst[la] == fn.values[sum].def_inst);
    CHECK(vf.first_use_inst[sum] != MIR_INVALID_ID);
    CHECK(vf.first_use_inst[sum] > fn.values[sum].def_inst);

    // a value with no defining instruction has the sentinel opcode
    MIRValueFacts empty;
    compute_value_facts(module, fn, empty);
    CHECK(empty.def_opcode.size() == vf.def_opcode.size());
    return true;
}

// ── traversal / operand-decode / naming (action B) ──────────────────────────
static bool test_traversal_helpers() {
    MIRModule module;
    MIRTypeRecord ir;
    ir.kind = MIRTypeKind::Int;
    ir.flags = TF_SIGNED;
    ir.size = 4;
    ir.alignment = 4;
    const TypeId i32 = module.types.intern(ir);

    // symbol naming: the mangled spelling wins, the plain name is the fallback
    MIRSymbolRecord rec;
    rec.kind = MIRSymbolKind::Function;
    rec.type = MIR_INVALID_ID;
    const SymbolId sym = module.symbols.add(rec, "plain", 5, "mangled", 7);
    CHECK(symbol_name_view(module, sym) == "mangled");
    const SymbolId sym2 = module.symbols.add(rec, "plain2", 6, "", 0);
    CHECK(symbol_name_view(module, sym2) == "plain2");
    CHECK(symbol_name_view(module, MIR_INVALID_ID).empty());

    // constant payload: only String constants carry text
    const ConstantId cid = module.constants.add_string(i32, "hello", 5);
    CHECK(constant_string_view(module, cid) == "hello");
    const ConstantId cid_int = module.constants.add_int(i32, 7);
    CHECK(constant_string_view(module, cid_int).empty());

    TypeId params[1] = {i32};
    MIRTypeRecord fr;
    fr.kind = MIRTypeKind::Function;
    fr.element = i32;
    fr.data_offset = module.types.append_data(params, 1);
    fr.data_count = 1;
    fr.size = 8;
    fr.alignment = 8;
    const TypeId ftype = module.types.intern(fr);

    MIRArena arena;
    MIRFunction fn;
    fn.function_type = ftype;
    MIRBuilder b(arena, module, fn);
    const BlockId entry = b.create_block();
    b.set_block(entry);
    fn.entry_block = entry;
    const PlaceId p = b.alloc_place(i32, MIRStorageClass::Local);
    const ValueId n = b.const_int(i32, module.constants.add_int(i32, 1));
    b.store(p, n);
    b.ret(b.load(p, i32));
    CHECK(b.ok());

    // block iteration covers both non-terminators and the terminator
    CHECK(fn.blocks.size() == 1u);
    const MIRBlockRange r = block_range(fn, fn.blocks[0]);
    CHECK(r.begin == 0u);
    CHECK(r.end == fn.instructions.size());

    uint32_t blocks_seen = 0;
    uint32_t insts_seen = 0;
    bool block_index_ok = true;
    for_each_block(fn, [&](uint32_t bi, const MIRBlock& blk) -> void {
        if (bi != 0u) block_index_ok = false;
        ++blocks_seen;
        for_each_block_inst(fn, blk,
                            [&](uint32_t, const MIRInstruction&) -> void { ++insts_seen; });
    });
    CHECK(block_index_ok);
    CHECK(blocks_seen == 1u);
    CHECK(insts_seen == fn.instructions.size());

    // operand decode through the one accessor
    const MIRInstruction& last = fn.instructions[fn.instructions.size() - 1];
    CHECK(operand_at(fn, last, 0) != nullptr);
    CHECK(operand_at(fn, last, last.operand_count) == nullptr);

    // a block with no valid start owns an empty range
    MIRBlock none;
    none.inst_start = MIR_INVALID_ID;
    const MIRBlockRange er = block_range(fn, none);
    CHECK(er.begin == er.end);
    return true;
}

// ── declaration printer (action A3) ────────────────────────────────────────
// The C text of a declaration is MIR's business (`MIRDeclPrinter`); these pin
// the exact spelling the AST-walking declaration emitter used to write, since
// the emitted C is compared against it byte for byte.
static bool test_decl_printer() {
    MIRModule m;
    const TypeId ch = mir_layout_int(m, 1, IK_CHAR);
    const TypeId i32 = mir_layout_int(m, 4, IK_INT);
    const TypeId dbl = mir_layout_float(m, 8);

    // struct
    {
        const TypeId s = mir_layout_agg(m, MIRTypeKind::Struct, {{"c", ch}, {"i", i32}});
        m.types.set_name(s, "S", 1);
        CHECK(aggregate_body_c(m, s) == "\nstruct S {\n\tchar c;\n\tint i;\n};");
        CHECK(inline_aggregate_c(m, s) == "struct S { char c; int i; };");
    }
    // struct with an explicit `__chx_align_struct(N)`
    {
        const TypeId s = mir_layout_agg(m, MIRTypeKind::Struct, {{"i", i32}}, 16);
        m.types.set_name(s, "Aligned", 7);
        CHECK(aggregate_body_c(m, s) ==
              "\n__chx_align_struct(16) Aligned {\n\tint i;\n};");
    }
    // union
    {
        const TypeId u = mir_layout_agg(m, MIRTypeKind::Union, {{"i", i32}, {"c", ch}});
        m.types.set_name(u, "U", 1);
        CHECK(aggregate_body_c(m, u) == "\nunion U {\n\tint i;\n\tchar c;\n};");
    }
    // variant: inherited base, tag, then an inline union of the case payloads
    {
        const TypeId base = mir_layout_agg(m, MIRTypeKind::Struct, {{"i", i32}});
        m.types.set_name(base, "Base", 4);
        const TypeId case_a =
            mir_layout_agg(m, MIRTypeKind::Struct,
                           {{"x", i32, 0, MIRFieldKind::VariantParam}});
        const TypeId case_b =
            mir_layout_agg(m, MIRTypeKind::Struct,
                           {{"c", ch, 0, MIRFieldKind::VariantParam},
                            {"d", dbl, 0, MIRFieldKind::VariantParam}});
        const TypeId v = mir_layout_agg(
            m, MIRTypeKind::Variant,
            {{"Base", base, 0, MIRFieldKind::Base},
             {"__chx__vt_621827", i32, 0, MIRFieldKind::VariantTag},
             {"A", case_a, 0, MIRFieldKind::VariantCase},
             {"B", case_b, 0, MIRFieldKind::VariantCase}});
        m.types.set_name(v, "V", 1);
        const std::string expected =
            "\nstruct V {\n\tstruct Base Base;\n\tint __chx__vt_621827;\n\tunion {"
            // two tabs on a case parameter: the walk this replaces wrote
            // `append("\n\t\t\t", 3)`, so the count cut the third tab off
            "\n\t\tstruct {\n\t\tint x;\n\t\t} A;"
            "\n\t\tstruct {\n\t\tchar c;\n\t\tdouble d;\n\t\t} B;"
            "\n\t};\n};";
        CHECK(aggregate_body_c(m, v) == expected);
        // a variant has no one-line form
        CHECK(inline_aggregate_c(m, v).empty());
    }
    // member spelling: alignment, volatile, capturing-function, anonymous form
    {
        const TypeId s = mir_layout_agg(
            m, MIRTypeKind::Struct,
            {{"a", ch, 8, MIRFieldKind::Direct},
             {"v", i32, 0, MIRFieldKind::Direct, MFF_VOLATILE},
             {"cb", i32, 0, MIRFieldKind::Direct, MFF_FAT_POINTER}});
        m.types.set_name(s, "M", 1);
        CHECK(aggregate_body_c(m, s) ==
              "\nstruct M {\n\t__chx_align(8) char a;\n\tvolatile int v;\n"
              "\t__chemical_fat_pointer__* cb;\n};");
    }
    // an anonymous member keeps its inline body, nested one level deeper
    {
        const TypeId inner = mir_layout_agg(m, MIRTypeKind::Struct, {{"i", i32}});
        const TypeId s = mir_layout_agg(
            m, MIRTypeKind::Struct,
            {{"u", inner, 0, MIRFieldKind::Direct, MFF_ANONYMOUS_UNION}});
        m.types.set_name(s, "Anon", 4);
        CHECK(aggregate_body_c(m, s) ==
              "\nstruct Anon {\n\tunion {\n\t\tint i;\n\t} u;\n};");
    }
    // unnamed / unsupported ids are reported as nothing rather than misprinted
    {
        const TypeId void_t = m.types.intern(MIRTypeRecord{});
        CHECK(aggregate_body_c(m, void_t).empty());
        CHECK(aggregate_body_c(m, MIR_INVALID_ID).empty());
        CHECK(inline_aggregate_c(m, MIR_INVALID_ID).empty());
    }
    return true;
}

// ── constant-expression printer (action A3) ─────────────────────────────────
// A global initializer is now a target-neutral MIR constant-expression tree
// (`MIRConstExpr.h`) that both backends render. These pin the C spelling
// `const_expr_c` produces, which replaces the AST-walking
// `MIRDeclEmitter::const_value_expr`.
static bool test_const_expr_printer() {
    MIRModule m;
    MIRConstExprTable& ce = m.const_exprs;
    const TypeId i32 = mir_layout_int(m, 4, IK_INT);
    const TypeId ch = mir_layout_int(m, 1, IK_CHAR);
    const TypeId ptr = mir_layout_ptr(m, ch);
    const TypeId arr = mir_layout_array(m, i32, 3);
    const TypeId s = mir_layout_agg(m, MIRTypeKind::Struct, {{"a", i32}, {"b", i32}});
    m.types.set_name(s, "S", 1);

    auto mk_child = [&](const char* n, ConstExprId e) {
        MIRConstChild c;
        c.expr = e;
        const std::string name(n);
        c.name_offset = ce.intern_name(name.data(), static_cast<uint32_t>(name.size()));
        c.name_length = static_cast<uint32_t>(name.size());
        return c;
    };

    // scalars
    CHECK(const_expr_c(m, ce.add_int(i32, 42)) == "42");
    CHECK(const_expr_c(m, ce.add_negate(i32, ce.add_int(i32, 5))) == "-5");
    CHECK(const_expr_c(m, ce.add_float(mir_layout_float(m, 4), 2.0f)) == "2.0f");
    CHECK(const_expr_c(m, ce.add_double(mir_layout_float(m, 8), 2.0)) == "2.0");
    CHECK(const_expr_c(m, ce.add_bool(i32, true)) == "1");
    CHECK(const_expr_c(m, ce.add_null(ptr)) == "NULL");
    CHECK(const_expr_c(m, ce.add_string(ptr, "hi", 2)) == "\"hi\"");
    CHECK(const_expr_c(m, MIR_INVALID_ID) == "0");
    CHECK(const_expr_c(m, ce.add_zero(i32)) == "0");
    // an unsigned literal prints without a sign
    {
        MIRTypeRecord ur;
        ur.kind = MIRTypeKind::Int;
        ur.size = 4;
        ur.alignment = 4;
        ur.int_kind = IK_UINT;
        const TypeId u32 = m.types.intern(ur);
        CHECK(const_expr_c(m, ce.add_int(u32, 4000000000u)) == "4000000000");
    }

    // array: positional elements, `{0}` when empty
    {
        std::vector<MIRConstChild> elems;
        MIRConstChild c0;
        c0.expr = ce.add_int(i32, 10);
        elems.push_back(c0);
        MIRConstChild c1;
        c1.expr = ce.add_int(i32, 20);
        elems.push_back(c1);
        CHECK(const_expr_c(m, ce.add_with_children(MIRConstKind::Aggregate, arr, elems)) ==
              "{10, 20}");
        CHECK(const_expr_c(m, ce.add_with_children(MIRConstKind::Aggregate, arr, {})) == "{0}");
    }

    // struct: designated initializers; a default construction keeps its cast
    {
        std::vector<MIRConstChild> kids;
        kids.push_back(mk_child("a", ce.add_int(i32, 1)));
        kids.push_back(mk_child("b", ce.add_int(i32, 2)));
        CHECK(const_expr_c(m, ce.add_with_children(MIRConstKind::Aggregate, s, kids)) ==
              "{.a = 1, .b = 2}");
        CHECK(const_expr_c(m, ce.add_with_children(MIRConstKind::Aggregate, s, kids, 0,
                                                   MCF_CAST_PREFIX)) ==
              "(struct S) {.a = 1, .b = 2}");
    }

    // variant: the tag plus the active case's payload (a dotted designator)
    {
        const TypeId case_a = mir_layout_agg(
            m, MIRTypeKind::Struct, {{"x", i32, 0, MIRFieldKind::VariantParam}});
        const TypeId v = mir_layout_agg(
            m, MIRTypeKind::Variant,
            {{"__chx__vt_621827", i32, 0, MIRFieldKind::VariantTag},
             {"A", case_a, 0, MIRFieldKind::VariantCase}});
        m.types.set_name(v, "V", 1);
        std::vector<MIRConstChild> kids;
        kids.push_back(mk_child("A.x", ce.add_int(i32, 7)));
        CHECK(const_expr_c(m, ce.add_with_children(MIRConstKind::Variant, v, kids, 0)) ==
              "(struct V) { .__chx__vt_621827 = 0, .A.x = 7 }");
    }

    // function reference: its mangled symbol name
    {
        MIRSymbolRecord rec;
        rec.kind = MIRSymbolKind::Function;
        const std::string fn = "main_f";
        const SymbolId sym = m.symbols.add(rec, fn.data(), static_cast<uint32_t>(fn.size()),
                                           fn.data(), static_cast<uint32_t>(fn.size()));
        CHECK(const_expr_c(m, ce.add_symbol(ptr, sym)) == "main_f");
    }
    return true;
}

// ── declaration-list printer (action A3) ───────────────────────────────────
// The C declaration pass now records an ordered `MIRDeclList` and this AST-free
// printer renders it; these pin the item spellings.
static bool test_decl_list_printer() {
    MIRModule m;
    const TypeId i32 = mir_layout_int(m, 4, IK_INT);
    const TypeId ch = mir_layout_int(m, 1, IK_CHAR);
    const TypeId s = mir_layout_agg(m, MIRTypeKind::Struct, {{"i", i32}});
    m.types.set_name(s, "S", 1);

    // an `int f(void)` function type for the prototype / vtable-slot items
    MIRTypeRecord fr;
    fr.kind = MIRTypeKind::Function;
    fr.element = i32;
    const TypeId ft = m.types.intern(fr);

    MIRDeclList list;
    auto push = [&](MIRDeclItem it) { list.items.push_back(std::move(it)); };

    MIRDeclItem fwd;
    fwd.kind = MIRDeclKind::ForwardStruct;
    fwd.name = "S";
    push(fwd);
    MIRDeclItem fwu;
    fwu.kind = MIRDeclKind::ForwardUnion;
    fwu.name = "U";
    push(fwu);
    MIRDeclItem ab;
    ab.kind = MIRDeclKind::AggregateBody;
    ab.type = s;
    ab.what = "struct";
    push(ab);
    MIRDeclItem td;
    td.kind = MIRDeclKind::Typedef;
    td.name = "Alias";
    td.type = i32;
    push(td);
    MIRDeclItem tda;
    tda.kind = MIRDeclKind::Typedef;
    tda.name = "Buf";
    tda.unsized_array = true;
    tda.elem = ch;
    push(tda);
    MIRDeclItem proto;
    proto.kind = MIRDeclKind::Prototype;
    proto.proto.name = "f";
    proto.proto.type = ft;
    proto.proto.flags = MPF_EXTERN;
    push(proto);
    MIRDeclItem g;
    g.kind = MIRDeclKind::Global;
    g.global.name = "g";
    g.global.type = i32;
    g.global.flags = MGD_STATIC;
    push(g);
    MIRDeclItem vt;
    vt.kind = MIRDeclKind::VtableType;
    vt.name = "__chx_I_vt_t";
    {
        MIRVtableSlot sl;
        sl.name = "go";
        sl.type = ft;
        vt.slots.push_back(sl);
    }
    push(vt);
    MIRDeclItem ve;
    ve.kind = MIRDeclKind::VtableExtern;
    ve.type_name = "__chx_I_vt_t";
    ve.name = "I_impl";
    push(ve);

    const std::string out = decl_list_c(m, list);
    CHECK(out.find("\nstruct S;") != std::string::npos);
    CHECK(out.find("\nunion U;") != std::string::npos);
    CHECK(out.find("\nstruct S {\n\tint i;\n};") != std::string::npos);
    CHECK(out.find("\ntypedef int Alias;") != std::string::npos);
    CHECK(out.find("\ntypedef char Buf[];") != std::string::npos);
    CHECK(out.find("\nextern int f(void);") != std::string::npos);
    CHECK(out.find("\nstatic int g;") != std::string::npos);
    CHECK(out.find("\ntypedef struct __chx_I_vt_t {") != std::string::npos);
    CHECK(out.find("\n} __chx_I_vt_t;") != std::string::npos);
    CHECK(out.find("\nextern const __chx_I_vt_t I_impl;") != std::string::npos);
    return true;
}

// ── vtable-definition printer (action A3) ──────────────────────────────────
// The C definition emitter no longer resolves vtable callees by hand: the shared
// `mir::build_vtable_def_record` resolves them and this AST-free printer renders
// the record. These pin the two spellings — a container impl casts each slot to
// its self-erased function type, a primitive impl does not and writes `0` for a
// slot with no overrider (an unresolved container slot falls back to
// `__chx_unresolved`).
static bool test_vtable_def_printer() {
    MIRModule m;
    const TypeId i32 = mir_layout_int(m, 4, IK_INT);
    MIRTypeRecord fr;
    fr.kind = MIRTypeKind::Function;
    fr.element = i32;
    const TypeId ft = m.types.intern(fr);

    MIRVtableRecord container;
    container.kind = 1;
    container.type_name = "__chx_I_vt_t";
    container.name = "I_C";
    {
        MIRVtableSlot s;
        s.name = "go";
        s.type = ft;
        s.target = "I_C_go";
        container.slots.push_back(std::move(s));
    }
    {
        MIRVtableSlot s;
        s.name = "gone";
        s.type = ft;
        container.slots.push_back(std::move(s));
    }
    const std::string c = vtable_def_c(m, container);
    CHECK(c.find("\nconst __chx_I_vt_t I_C = {\n(") != std::string::npos);
    CHECK(c.find(") I_C_go,\n") != std::string::npos);
    CHECK(c.find(") __chx_unresolved,\n") != std::string::npos);
    CHECK(c.rfind("\n};") == c.size() - 3);

    MIRVtableRecord prim;
    prim.kind = 2;
    prim.type_name = "__chx_I_vt_t";
    prim.name = "I_int";
    {
        MIRVtableSlot s;
        s.name = "go";
        s.type = ft;
        s.target = "I_int_go";
        prim.slots.push_back(std::move(s));
    }
    {
        MIRVtableSlot s;
        s.name = "gone";
        s.type = ft;
        prim.slots.push_back(std::move(s));
    }
    const std::string p = vtable_def_c(m, prim);
    CHECK(p.find("\nconst __chx_I_vt_t I_int = {\nI_int_go,\n0,\n};") != std::string::npos);
    CHECK(p.find('(') == std::string::npos); // a primitive impl adds no cast
    return true;
}

// ── E1: concurrent interning into the shared module tables ─────────────────
// Several lowering workers intern into one `MIRModule`; the type/constant pools
// must hand back the same id for the same content from any thread, and the
// symbol table must never lose or tear a record. See mir-migration-evaluation.md
// §2E (stage E1).
static bool test_table_thread_safety() {
    constexpr int kThreads = 8;
    constexpr int kPer = 200;

    // Types: content-based interning must be order-independent under contention.
    MIRTypeTable types;
    std::vector<TypeId> expect_type(kPer, MIR_INVALID_ID);
    for (int i = 0; i < kPer; ++i) {
        MIRTypeRecord r;
        r.kind = MIRTypeKind::Int;
        r.size = static_cast<uint32_t>(i + 1);
        r.alignment = 1;
        expect_type[i] = types.intern(r);
    }
    std::vector<std::thread> workers;
    std::vector<char> type_ok(kThreads, 0);
    for (int t = 0; t < kThreads; ++t) {
        workers.emplace_back([&types, &expect_type, &type_ok, t]() {
            bool ok = true;
            for (int i = 0; i < kPer; ++i) {
                const int j = (i * 7 + t) % kPer; // same set, different order
                MIRTypeRecord r;
                r.kind = MIRTypeKind::Int;
                r.size = static_cast<uint32_t>(j + 1);
                r.alignment = 1;
                if (types.intern(r) != expect_type[j]) ok = false;
            }
            type_ok[t] = ok ? 1 : 0;
        });
    }
    for (auto& w : workers) w.join();
    CHECK(types.size() == static_cast<uint32_t>(kPer));
    for (int t = 0; t < kThreads; ++t) CHECK(type_ok[t]);

    // Constants: `add_int` with equal content -> the same id from any thread.
    MIRTypeRecord i32r;
    i32r.kind = MIRTypeKind::Int;
    i32r.size = 4;
    i32r.alignment = 1; // matches expect_type[3], so interning adds no record
    const TypeId i32 = types.intern(i32r);
    CHECK(i32 == expect_type[3]);

    MIRConstantPool pool;
    std::vector<ConstantId> expect_const(kPer, MIR_INVALID_ID);
    for (int i = 0; i < kPer; ++i) {
        expect_const[i] = pool.add_int(i32, static_cast<uint64_t>(i));
    }
    workers.clear();
    std::vector<char> const_ok(kThreads, 0);
    for (int t = 0; t < kThreads; ++t) {
        workers.emplace_back([&pool, &expect_const, &const_ok, i32, t]() {
            bool ok = true;
            for (int i = 0; i < kPer; ++i) {
                const int j = (i * 13 + t) % kPer;
                if (pool.add_int(i32, static_cast<uint64_t>(j)) != expect_const[j]) ok = false;
            }
            const_ok[t] = ok ? 1 : 0;
        });
    }
    for (auto& w : workers) w.join();
    CHECK(pool.size() == static_cast<uint32_t>(kPer));
    for (int t = 0; t < kThreads; ++t) CHECK(const_ok[t]);

    // Symbols are deliberately NOT deduplicated (backends match by mangled name),
    // so assert the guard keeps every record whole and every id readable.
    MIRSymbolTable symbols;
    std::vector<SymbolId> ids(static_cast<size_t>(kThreads) * kPer, MIR_INVALID_ID);
    workers.clear();
    for (int t = 0; t < kThreads; ++t) {
        workers.emplace_back([&symbols, &ids, t]() {
            for (int i = 0; i < kPer; ++i) {
                const std::string nm = "fn_" + std::to_string(t) + "_" + std::to_string(i);
                MIRSymbolRecord rec;
                rec.kind = MIRSymbolKind::Function;
                ids[static_cast<size_t>(t) * kPer + i] =
                    symbols.add(rec, nm.data(), static_cast<uint32_t>(nm.size()),
                                nm.data(), static_cast<uint32_t>(nm.size()));
            }
        });
    }
    for (auto& w : workers) w.join();
    CHECK(symbols.size() == static_cast<uint32_t>(kThreads) * kPer);
    for (int t = 0; t < kThreads; ++t) {
        for (int i = 0; i < kPer; ++i) {
            const SymbolId id = ids[static_cast<size_t>(t) * kPer + i];
            CHECK(id < symbols.size());
            const std::string nm = "fn_" + std::to_string(t) + "_" + std::to_string(i);
            CHECK(symbols.mangled_name(symbols.get(id)) == nm);
        }
    }
    return true;
}

// ── interpreter round-trip: run a hand-built function ───────────────────────
static bool test_interpreter_roundtrip() {
    MIRModule module;

    MIRTypeRecord ir;
    ir.kind = MIRTypeKind::Int;
    ir.flags = TF_SIGNED;
    ir.size = 4;
    ir.alignment = 4;
    const TypeId i32 = module.types.intern(ir);

    MIRTypeRecord fr;
    fr.kind = MIRTypeKind::Function;
    fr.size = 8;
    fr.alignment = 8;
    fr.element = i32; // return type
    const TypeId fty = module.types.intern(fr);

    MIRSymbolRecord srec;
    srec.kind = MIRSymbolKind::Function;
    srec.linkage = MIRLinkage::External;
    srec.type = fty;
    const SymbolId sym = module.symbols.add(srec, "add", 3, "add", 3);

    MIRArena arena;
    MIRFunction fn;
    fn.symbol = sym;
    fn.function_type = fty;
    for (int i = 0; i < 3; ++i) {
        MIRValueDef vd;
        vd.type = i32;
        fn.values.push_back(vd);
    }

    auto emit_param = [&](ValueId v) -> bool {
        const uint32_t off = static_cast<uint32_t>(fn.operands.size());
        CHECK(fn.operands.push(arena, MIROperand::type(i32)));
        MIRInstruction p = MIRInstruction::make(MIROpcode::Param);
        p.result_or_place = v;
        p.operand_offset = off;
        p.operand_count = 1;
        CHECK(fn.instructions.push(arena, p));
        return true;
    };
    CHECK(emit_param(0));
    CHECK(emit_param(1));

    // %v2 = %v0 + %v1
    const ConstantId add_op =
        module.constants.add_int(i32, static_cast<uint64_t>(MIRBinaryOp::Add));
    {
        const uint32_t off = static_cast<uint32_t>(fn.operands.size());
        CHECK(fn.operands.push(arena, MIROperand::value(0, i32)));
        CHECK(fn.operands.push(arena, MIROperand::value(1, i32)));
        CHECK(fn.operands.push(arena, MIROperand::constant(add_op, MIR_INVALID_ID)));
        CHECK(fn.operands.push(arena, MIROperand::type(i32)));
        MIRInstruction b = MIRInstruction::make(MIROpcode::Binary);
        b.result_or_place = 2;
        b.operand_offset = off;
        b.operand_count = 4;
        CHECK(fn.instructions.push(arena, b));
    }

    // return %v2
    {
        const uint32_t off = static_cast<uint32_t>(fn.operands.size());
        CHECK(fn.operands.push(arena, MIROperand::value(2, i32)));
        MIRInstruction r = MIRInstruction::make(MIROpcode::Return);
        r.operand_offset = off;
        r.operand_count = 1;
        CHECK(fn.instructions.push(arena, r));
    }

    MIRBlock blk;
    blk.id = 0;
    blk.inst_start = 0;
    blk.inst_count = 3; // the two params + the binary; the return terminates
    CHECK(fn.blocks.push(arena, blk));
    fn.entry_block = 0;

    module.functions.push_back(fn);

    MIRInterpreter interp(module);
    CHECK(interp.has_function("add"));
    uint64_t args[2] = {40, 2};
    uint64_t result = 0;
    std::string err;
    CHECK(interp.call("add", args, 2, result, err));
    CHECK(result == 42);
    return true;
}

// ── move paths: owned fields and fixed-array elements ──────────────────────
static bool test_move_paths() {
    MIRModule module;

    MIRTypeRecord ir;
    ir.kind = MIRTypeKind::Int;
    ir.flags = TF_SIGNED;
    ir.size = 4;
    ir.alignment = 4;
    const TypeId i32 = module.types.intern(ir);
    CHECK(!type_needs_move_path(module.types, i32));

    // inner { a: int, b: int } with a destructor
    MIRTypeRecord inner;
    inner.kind = MIRTypeKind::Struct;
    inner.flags = TF_HAS_DESTRUCTOR;
    const TypeId inner_id = module.types.push(inner);
    std::vector<MIRFieldInfo> inner_fields(2);
    inner_fields[0].type = i32;
    inner_fields[1].type = i32;
    const uint32_t inner_field_index = module.types.append_fields(inner_fields);
    module.types.update(inner_id, [&](MIRTypeRecord& rec) {
        rec.data_count = 2;
        rec.field_index = inner_field_index;
    });
    CHECK(type_needs_move_path(module.types, inner_id));

    // [3]inner
    MIRTypeRecord arr;
    arr.kind = MIRTypeKind::Array;
    arr.element = inner_id;
    arr.data_count = 3;
    const TypeId arr_id = module.types.intern(arr);
    CHECK(type_needs_move_path(module.types, arr_id));

    // A union has no implicit active member: its owned fields are raw storage,
    // so it gets no move path (unless the union itself declares a destructor,
    // in which case only the whole union is tracked).
    MIRTypeRecord union_rec;
    union_rec.kind = MIRTypeKind::Union;
    const TypeId union_id = module.types.push(union_rec);
    std::vector<MIRFieldInfo> union_fields(2);
    union_fields[0].type = inner_id;
    union_fields[1].type = i32;
    const uint32_t union_field_index = module.types.append_fields(union_fields);
    module.types.update(union_id, [&](MIRTypeRecord& rec) {
        rec.data_count = 2;
        rec.field_index = union_field_index;
    });
    CHECK(!type_needs_move_path(module.types, union_id));

    MIRTypeRecord union_dtor_rec;
    union_dtor_rec.kind = MIRTypeKind::Union;
    union_dtor_rec.flags = TF_HAS_DESTRUCTOR;
    const TypeId union_dtor_id = module.types.push(union_dtor_rec);
    module.types.update(union_dtor_id, [&](MIRTypeRecord& rec) {
        rec.data_count = 2;
        rec.field_index = union_field_index;
    });
    CHECK(type_needs_move_path(module.types, union_dtor_id));

    {
        MIRArena union_arena;
        MIRFunction ufn;
        ufn.function_type = i32;
        MIRBuilder ub(union_arena, module, ufn);
        const BlockId uentry = ub.create_block();
        ufn.entry_block = uentry;
        ub.set_block(uentry);
        const PlaceId up = ub.alloc_place(union_dtor_id);
        CHECK(ufn.places[up].move_path_id != MIR_INVALID_ID);
        CHECK(ufn.move_paths[ufn.places[up].move_path_id].first_child ==
              MIR_INVALID_ID);
    }

    // A variant is one owned value: its tag-aware destructor owns the active
    // payload, so the variant gets a root path with no payload children.
    MIRTypeRecord variant_rec;
    variant_rec.kind = MIRTypeKind::Variant;
    variant_rec.flags = TF_HAS_DESTRUCTOR;
    const TypeId variant_id = module.types.push(variant_rec);
    std::vector<MIRFieldInfo> variant_fields(2);
    variant_fields[0].type = inner_id;
    variant_fields[1].type = inner_id;
    const uint32_t variant_field_index = module.types.append_fields(variant_fields);
    module.types.update(variant_id, [&](MIRTypeRecord& rec) {
        rec.data_count = 2;
        rec.field_index = variant_field_index;
    });
    CHECK(type_needs_move_path(module.types, variant_id));
    {
        MIRArena variant_arena;
        MIRFunction vfn;
        vfn.function_type = i32;
        MIRBuilder vb(variant_arena, module, vfn);
        const BlockId ventry = vb.create_block();
        vfn.entry_block = ventry;
        vb.set_block(ventry);
        const PlaceId vp = vb.alloc_place(variant_id);
        CHECK(vfn.places[vp].move_path_id != MIR_INVALID_ID);
        CHECK(vfn.move_paths[vfn.places[vp].move_path_id].first_child ==
              MIR_INVALID_ID);
    }

    // outer { owned: inner, count: int, items: [3]inner }
    MIRTypeRecord outer;
    outer.kind = MIRTypeKind::Struct;
    const TypeId outer_id = module.types.push(outer);
    std::vector<MIRFieldInfo> outer_fields(3);
    outer_fields[0].type = inner_id;
    outer_fields[1].type = i32;
    outer_fields[2].type = arr_id;
    const uint32_t outer_field_index = module.types.append_fields(outer_fields);
    module.types.update(outer_id, [&](MIRTypeRecord& rec) {
        rec.data_count = 3;
        rec.field_index = outer_field_index;
    });
    CHECK(type_needs_move_path(module.types, outer_id));

    MIRArena arena;
    MIRFunction fn;
    fn.function_type = i32;
    MIRBuilder b(arena, module, fn);
    const BlockId entry = b.create_block();
    fn.entry_block = entry;
    b.set_block(entry);

    const PlaceId src = b.alloc_place(outer_id);
    const PlaceId dst = b.alloc_place(outer_id);
    CHECK(fn.places[src].move_path_id != MIR_INVALID_ID);
    CHECK(fn.places[dst].move_path_id != MIR_INVALID_ID);
    // each place gets root + owned + array + three array elements
    CHECK(fn.move_paths.size() == 12);
    CHECK(fn.places[dst].move_path_id == fn.places[src].move_path_id + 6);

    const uint32_t root = fn.places[src].move_path_id;
    CHECK(fn.move_paths[root].root_place == src);
    CHECK(fn.move_paths[root].parent_path == MIR_INVALID_ID);
    CHECK(fn.move_paths[root].field_type == outer_id);
    CHECK(fn.move_paths[root].first_child != MIR_INVALID_ID);

    // first child is the owned field, its sibling is the array
    const uint32_t owned = fn.move_paths[root].first_child;
    CHECK(fn.move_paths[owned].field_index == 0);
    CHECK(fn.move_paths[owned].field_type == inner_id);
    const uint32_t items = fn.move_paths[owned].next_sibling;
    CHECK(fn.move_paths[items].field_index == 2);
    CHECK(fn.move_paths[items].field_type == arr_id);
    CHECK(fn.move_paths[items].first_child != MIR_INVALID_ID);

    // the array has three element children, each with the element type
    uint32_t elem = fn.move_paths[items].first_child;
    for (uint32_t i = 0; i < 3; ++i) {
        CHECK(elem != MIR_INVALID_ID);
        CHECK(fn.move_paths[elem].array_index == i);
        CHECK(fn.move_paths[elem].field_type == inner_id);
        elem = fn.move_paths[elem].next_sibling;
    }
    CHECK(elem == MIR_INVALID_ID);

    // a move initializes the destination tree and marks the source tree moved
    b.move_init(dst, src, outer_id);
    const uint32_t dst_root = fn.places[dst].move_path_id;
    CHECK(fn.move_paths[dst_root].init_state ==
          static_cast<uint8_t>(MIRInitState::Initialized));
    CHECK(fn.move_paths[fn.move_paths[dst_root].first_child].init_state ==
          static_cast<uint8_t>(MIRInitState::Initialized));
    CHECK(fn.move_paths[root].init_state == static_cast<uint8_t>(MIRInitState::Moved));
    CHECK(fn.move_paths[fn.move_paths[root].first_child].init_state ==
          static_cast<uint8_t>(MIRInitState::Moved));

    b.ret_void();
    CHECK(verify_function(fn).ok());
    return true;
}


// ── borrow check (S4.4a) ───────────────────────────────────────────────────
static bool test_borrow_check() {
    MIRModule module;
    MIRTypeRecord ir;
    ir.kind = MIRTypeKind::Int;
    ir.flags = TF_SIGNED;
    ir.size = 4;
    ir.alignment = 4;
    const TypeId i32 = module.types.intern(ir);
    MIRTypeRecord pr;
    pr.kind = MIRTypeKind::Pointer;
    pr.element = i32;
    pr.size = 8;
    pr.alignment = 8;
    const TypeId ptr_t = module.types.intern(pr);
    MIRTypeRecord rr;
    rr.kind = MIRTypeKind::Reference;
    rr.element = i32;
    rr.size = 8;
    rr.alignment = 8;
    const TypeId ref_t = module.types.intern(rr);
    MIRTypeRecord vr;
    vr.kind = MIRTypeKind::Void;
    const TypeId void_t = module.types.intern(vr);

    auto make_builder = [&](MIRFunction& fn, MIRArena& arena, auto&& body) {
        fn.function_type = void_t;
        MIRBuilder b(arena, module, fn);
        const BlockId entry = b.create_block();
        fn.entry_block = entry;
        b.set_block(entry);
        body(b);
        b.ret_void();
    };
    const ConstantId region = module.constants.add_int(i32, 0);

    {
        // Two mutable borrows, both used after the second one: conflict.
        MIRFunction fn;
        MIRArena arena;
        make_builder(fn, arena, [&](MIRBuilder& b) {
            const PlaceId x = b.alloc_place(i32);
            b.store(x, b.const_int(i32, module.constants.add_int(i32, 1)));
            const ValueId addr = b.address_of(x, ptr_t);
            const ValueId b1 = b.borrow(addr, region, ref_t, true);
            const PlaceId p1 = b.alloc_place(ref_t);
            b.store(p1, b1);
            const ValueId b2 = b.borrow(addr, region, ref_t, true);
            const PlaceId p2 = b.alloc_place(ref_t);
            b.store(p2, b2);
            (void) b.load(p1, ref_t);
            (void) b.load(p2, ref_t);
        });
        const MIRBorrowCheckResult r = check_function_borrows(module, fn);
        CHECK(!r.ok());
        CHECK(r.diagnostics[0].code != nullptr);
        CHECK(std::string(r.diagnostics[0].code) == "SAFE-BORROW-001");
    }

    {
        // Sequential mutable borrows: the first dies at its last use.
        MIRFunction fn;
        MIRArena arena;
        make_builder(fn, arena, [&](MIRBuilder& b) {
            const PlaceId x = b.alloc_place(i32);
            b.store(x, b.const_int(i32, module.constants.add_int(i32, 1)));
            const ValueId addr = b.address_of(x, ptr_t);
            const ValueId b1 = b.borrow(addr, region, ref_t, true);
            const PlaceId p1 = b.alloc_place(ref_t);
            b.store(p1, b1);
            (void) b.load(p1, ref_t);
            const ValueId b2 = b.borrow(addr, region, ref_t, true);
            const PlaceId p2 = b.alloc_place(ref_t);
            b.store(p2, b2);
            (void) b.load(p2, ref_t);
        });
        const MIRBorrowCheckResult r = check_function_borrows(module, fn);
        for (const auto& d : r.diagnostics) {
            std::cerr << "sequential borrow diag: " << d.code << " " << d.message << "\n";
        }
        CHECK(r.ok());
    }

    {
        // CFG liveness: loans in disjoint branches are never live together.
        MIRFunction fn;
        MIRArena arena;
        fn.function_type = void_t;
        MIRBuilder b(arena, module, fn);
        const BlockId entry = b.create_block();
        const BlockId then_b = b.create_block();
        const BlockId else_b = b.create_block();
        const BlockId merge = b.create_block();
        fn.entry_block = entry;
        b.set_block(entry);
        const PlaceId x = b.alloc_place(i32);
        b.store(x, b.const_int(i32, module.constants.add_int(i32, 1)));
        const ValueId addr = b.address_of(x, ptr_t);
        const ValueId cond = b.const_bool(
            module.types.intern([] { MIRTypeRecord r; r.kind = MIRTypeKind::Bool; r.size = 1; r.alignment = 1; return r; }()),
            module.constants.add_bool(MIR_INVALID_ID, true)
        );
        b.cond_br(cond, then_b, else_b);
        auto branch = [&](BlockId block) {
            b.set_block(block);
            const ValueId loan = b.borrow(addr, region, ref_t, true);
            const PlaceId p = b.alloc_place(ref_t);
            b.store(p, loan);
            (void) b.load(p, ref_t);
            b.br(merge);
        };
        branch(then_b);
        branch(else_b);
        b.set_block(merge);
        b.ret_void();
        CHECK(b.ok());
        const MIRBorrowCheckResult r = check_function_borrows(module, fn);
        for (const auto& d : r.diagnostics) {
            std::cerr << "branch borrow diag: " << d.code << " " << d.message << "\n";
        }
        CHECK(r.ok());
    }

    {
        // Two shared borrows are fine.
        MIRFunction fn;
        MIRArena arena;
        make_builder(fn, arena, [&](MIRBuilder& b) {
            const PlaceId x = b.alloc_place(i32);
            b.store(x, b.const_int(i32, module.constants.add_int(i32, 1)));
            const ValueId addr = b.address_of(x, ptr_t);
            const ValueId b1 = b.borrow(addr, region, ref_t, false);
            const PlaceId p1 = b.alloc_place(ref_t);
            b.store(p1, b1);
            const ValueId b2 = b.borrow(addr, region, ref_t, false);
            const PlaceId p2 = b.alloc_place(ref_t);
            b.store(p2, b2);
            (void) b.load(p1, ref_t);
            (void) b.load(p2, ref_t);
        });
        CHECK(check_function_borrows(module, fn).ok());
    }

    {
        // StorageDead while a loan is still live: the reference outlives the
        // local it refers to.
        MIRFunction fn;
        MIRArena arena;
        make_builder(fn, arena, [&](MIRBuilder& b) {
            const PlaceId x = b.alloc_place(i32);
            b.storage_live(x);
            b.store(x, b.const_int(i32, module.constants.add_int(i32, 1)));
            const ValueId addr = b.address_of(x, ptr_t);
            const ValueId loan = b.borrow(addr, region, ref_t, false);
            const PlaceId p = b.alloc_place(ref_t);
            b.store(p, loan);
            b.storage_dead(x);
            // A use after the storage ends keeps the loan live across the marker.
            (void) b.load(p, ref_t);
        });
        const MIRBorrowCheckResult r = check_function_borrows(module, fn);
        bool found = false;
        for (const auto& d : r.diagnostics) {
            if (d.code != nullptr && std::string(d.code) == "SAFE-LIFE-002") found = true;
        }
        CHECK(found);
    }

    {
        // S4.6a: a returned parameter reference must outlive the declared
        // return region (identity / 'static / a where bound).
        MIRFunction fn;
        MIRArena arena;
        MIRTypeRecord fr;
        fr.kind = MIRTypeKind::Function;
        fr.element = ref_t;
        fr.size = 8;
        fr.alignment = 8;
        const TypeId ftype = module.types.intern(fr);
        fn.function_type = ftype;
        fn.region_signature = module.add_region_signature(
            make_region_signature({"a", "b"}, {"a"}, "b", {})
        );
        MIRBuilder b(arena, module, fn);
        const BlockId entry = b.create_block();
        fn.entry_block = entry;
        b.set_block(entry);
        const PlaceId px = b.alloc_place(ref_t, MIRStorageClass::Parameter);
        fn.places[px].param_index = 0;
        const ValueId rx = b.load(px, ref_t);
        b.ret(rx);
        MIRBorrowCheckResult r = check_function_borrows(module, fn);
        CHECK(!r.ok());
        CHECK(std::string(r.diagnostics[0].code) == "SAFE-LIFE-003");

        MIRFunction ok;
        ok.function_type = ftype;
        ok.region_signature = module.add_region_signature(
            make_region_signature({"a", "b"}, {"a"}, "b", {{"a", "b"}})
        );
        MIRBuilder ob(arena, module, ok);
        const BlockId oentry = ob.create_block();
        ok.entry_block = oentry;
        ob.set_block(oentry);
        const PlaceId opx = ob.alloc_place(ref_t, MIRStorageClass::Parameter);
        ok.places[opx].param_index = 0;
        const ValueId orx = ob.load(opx, ref_t);
        ob.ret(orx);
        CHECK(check_function_borrows(module, ok).ok());
    }

    {
        // S4.5: with two reference arguments, the result loan is mapped to the
        // argument whose region is the declared return region. A later borrow
        // of an unrelated argument does not conflict; borrowing the mapped one
        // does.
        MIRTypeRecord cfr;
        cfr.kind = MIRTypeKind::Function;
        cfr.element = ref_t;
        cfr.size = 8;
        cfr.alignment = 8;
        const TypeId cftype = module.types.intern(cfr);
        MIRSymbolRecord rec;
        rec.kind = MIRSymbolKind::Function;
        rec.has_body = true;
        rec.type = cftype;
        const SymbolId callee = module.symbols.add(
            rec, "pick", 4, "pick", 4);

        MIRFunction fn;
        MIRArena arena;
        fn.function_type = void_t;
        MIRBuilder b(arena, module, fn);
        const BlockId entry = b.create_block();
        fn.entry_block = entry;
        b.set_block(entry);
        const PlaceId x = b.alloc_place(i32);
        const PlaceId y = b.alloc_place(i32);
        b.store(x, b.const_int(i32, module.constants.add_int(i32, 1)));
        b.store(y, b.const_int(i32, module.constants.add_int(i32, 2)));
        const ValueId ax = b.address_of(x, ptr_t);
        const ValueId bx = b.borrow(ax, region, ref_t, true);
        const ValueId ay = b.address_of(y, ptr_t);
        const ValueId by = b.borrow(ay, region, ref_t, true);
        MIROperand args[2] = {
            MIROperand::value(bx, ref_t),
            MIROperand::value(by, ref_t),
        };
        const ValueId res = b.call_scalar(callee, ref_t, args, 2);
        const ValueId ax2 = b.address_of(x, ptr_t);
        (void) b.borrow(ax2, region, ref_t, true);
        (void) b.load_indirect(res, i32);
        b.ret_void();

        // The callee returns its first argument ('a == 'a).
        MIRFunction callee_fn;
        callee_fn.function_type = cftype;
        callee_fn.region_signature = module.add_region_signature(
            make_region_signature({"a", "b"}, {"a", "b"}, "a", {})
        );
        module.set_symbol_region_signature(callee, callee_fn.region_signature);

        const MIRBorrowCheckResult r = check_function_borrows(module, fn);
        bool found = false;
        for (const auto& d : r.diagnostics) {
            if (d.code != nullptr && std::string(d.code) == "SAFE-BORROW-001") {
                found = true;
            }
        }
        CHECK(found);
    }

    {
        // S4.5: when several arguments share the return region, the result may
        // alias any of them. A later borrow of the second candidate conflicts.
        MIRTypeRecord afr;
        afr.kind = MIRTypeKind::Function;
        afr.element = ref_t;
        afr.size = 8;
        afr.alignment = 8;
        const TypeId aftype = module.types.intern(afr);
        MIRSymbolRecord arec;
        arec.kind = MIRSymbolKind::Function;
        arec.has_body = true;
        arec.type = aftype;
        const SymbolId acallee = module.symbols.add(
            arec, "pick_same", 9, "pick_same", 9);

        MIRFunction fn;
        MIRArena arena;
        fn.function_type = void_t;
        MIRBuilder b(arena, module, fn);
        const BlockId entry = b.create_block();
        fn.entry_block = entry;
        b.set_block(entry);
        const PlaceId x = b.alloc_place(i32);
        const PlaceId y = b.alloc_place(i32);
        b.store(x, b.const_int(i32, module.constants.add_int(i32, 1)));
        b.store(y, b.const_int(i32, module.constants.add_int(i32, 2)));
        const ValueId ax = b.address_of(x, ptr_t);
        const ValueId bx = b.borrow(ax, region, ref_t, true);
        const ValueId ay = b.address_of(y, ptr_t);
        const ValueId by = b.borrow(ay, region, ref_t, true);
        MIROperand args2[2] = {
            MIROperand::value(bx, ref_t),
            MIROperand::value(by, ref_t),
        };
        const ValueId res = b.call_scalar(acallee, ref_t, args2, 2);
        const ValueId ay2 = b.address_of(y, ptr_t);
        (void) b.borrow(ay2, region, ref_t, true);
        (void) b.load_indirect(res, i32);
        b.ret_void();

        MIRFunction acallee_fn;
        acallee_fn.function_type = aftype;
        acallee_fn.region_signature = module.add_region_signature(
            make_region_signature({"a"}, {"a", "a"}, "a", {})
        );
        module.set_symbol_region_signature(acallee, acallee_fn.region_signature);

        const MIRBorrowCheckResult r = check_function_borrows(module, fn);
        bool found = false;
        for (const auto& d : r.diagnostics) {
            if (d.code != nullptr && std::string(d.code) == "SAFE-BORROW-001") {
                found = true;
            }
        }
        CHECK(found);
    }

    {
        // S4.6a aggregate: a reference field of an sret-returned aggregate is
        // checked like a directly returned reference.
        MIRTypeRecord ar;
        ar.kind = MIRTypeKind::Struct;
        ar.size = 8;
        ar.alignment = 8;
        const TypeId agg_t = module.types.intern(ar);
        MIRTypeRecord sfr;
        sfr.kind = MIRTypeKind::Function;
        sfr.element = void_t;
        sfr.size = 8;
        sfr.alignment = 8;
        const TypeId sftype = module.types.intern(sfr);
        const ConstantId field = module.constants.add_int(i32, 7);

        MIRFunction fn;
        MIRArena arena;
        fn.function_type = sftype;
        fn.region_signature = module.add_region_signature(
            make_region_signature({"a", "b"}, {"a"}, "b", {})
        );
        MIRBuilder b(arena, module, fn);
        const BlockId entry = b.create_block();
        fn.entry_block = entry;
        b.set_block(entry);
        const ValueId sret = b.param(ptr_t);
        const PlaceId px = b.alloc_place(ref_t, MIRStorageClass::Parameter);
        fn.places[px].param_index = 0;
        const ValueId rv = b.load(px, ref_t);
        const PlaceId holder = b.alloc_place(agg_t);
        b.field_store(holder, field, rv);
        b.emit(MIROpcode::Store, MIR_NULL,
               {MIROperand::value(sret, ptr_t),
                MIROperand::place(holder, agg_t)});
        b.ret_void();
        MIRBorrowCheckResult r = check_function_borrows(module, fn);
        CHECK(!r.ok());
        CHECK(std::string(r.diagnostics[0].code) == "SAFE-LIFE-003");

        // With 'a: 'b the same aggregate return is accepted.
        MIRFunction ok;
        MIRArena oarena;
        ok.function_type = sftype;
        ok.region_signature = module.add_region_signature(
            make_region_signature({"a", "b"}, {"a"}, "b", {{"a", "b"}})
        );
        MIRBuilder ob(oarena, module, ok);
        const BlockId oentry = ob.create_block();
        ok.entry_block = oentry;
        ob.set_block(oentry);
        const ValueId osret = ob.param(ptr_t);
        const PlaceId opx = ob.alloc_place(ref_t, MIRStorageClass::Parameter);
        ok.places[opx].param_index = 0;
        const ValueId orv = ob.load(opx, ref_t);
        const PlaceId oholder = ob.alloc_place(agg_t);
        ob.field_store(oholder, field, orv);
        ob.emit(MIROpcode::Store, MIR_NULL,
                {MIROperand::value(osret, ptr_t),
                 MIROperand::place(oholder, agg_t)});
        ob.ret_void();
        CHECK(check_function_borrows(module, ok).ok());

        // A reference field built from a local is still a local escape.
        MIRFunction local;
        MIRArena larena;
        local.function_type = sftype;
        MIRBuilder lb(larena, module, local);
        const BlockId lentry = lb.create_block();
        local.entry_block = lentry;
        lb.set_block(lentry);
        const ValueId lsret = lb.param(ptr_t);
        const PlaceId lx = lb.alloc_place(i32);
        lb.store(lx, lb.const_int(i32, module.constants.add_int(i32, 1)));
        const ValueId laddr = lb.address_of(lx, ptr_t);
        const ValueId lloan = lb.borrow(laddr, region, ref_t, false);
        const PlaceId lholder = lb.alloc_place(agg_t);
        lb.field_store(lholder, field, lloan);
        lb.emit(MIROpcode::Store, MIR_NULL,
                {MIROperand::value(lsret, ptr_t),
                 MIROperand::place(lholder, agg_t)});
        lb.ret_void();
        MIRBorrowCheckResult lr = check_function_borrows(module, local);
        CHECK(!lr.ok());
        CHECK(std::string(lr.diagnostics[0].code) == "SAFE-LIFE-001");

        // Returning the reference field directly uses the same parameter map.
        MIRFunction direct;
        MIRArena darena;
        MIRTypeRecord dfr;
        dfr.kind = MIRTypeKind::Function;
        dfr.element = ref_t;
        dfr.size = 8;
        dfr.alignment = 8;
        direct.function_type = module.types.intern(dfr);
        direct.region_signature = module.add_region_signature(
            make_region_signature({"a", "b"}, {"a"}, "b", {})
        );
        MIRBuilder db(darena, module, direct);
        const BlockId dentry = db.create_block();
        direct.entry_block = dentry;
        db.set_block(dentry);
        const PlaceId dpx = db.alloc_place(ref_t, MIRStorageClass::Parameter);
        direct.places[dpx].param_index = 0;
        const ValueId drv = db.load(dpx, ref_t);
        const PlaceId dholder = db.alloc_place(agg_t);
        db.field_store(dholder, field, drv);
        const ValueId df = db.field_load(dholder, field, ref_t);
        db.ret(df);
        MIRBorrowCheckResult dr = check_function_borrows(module, direct);
        CHECK(!dr.ok());
        CHECK(std::string(dr.diagnostics[0].code) == "SAFE-LIFE-003");
    }

    {
        // Returning a reference to a local escapes its storage.
        MIRFunction fn;
        MIRArena arena;
        MIRTypeRecord fr;
        fr.kind = MIRTypeKind::Function;
        fr.element = ref_t;
        fr.size = 8;
        fr.alignment = 8;
        const TypeId ftype = module.types.intern(fr);
        fn.function_type = ftype;
        MIRBuilder b(arena, module, fn);
        const BlockId entry = b.create_block();
        fn.entry_block = entry;
        b.set_block(entry);
        const PlaceId x = b.alloc_place(i32);
        b.store(x, b.const_int(i32, module.constants.add_int(i32, 1)));
        const ValueId addr = b.address_of(x, ptr_t);
        const ValueId loan = b.borrow(addr, region, ref_t, false);
        b.ret(loan);
        const MIRBorrowCheckResult r = check_function_borrows(module, fn);
        CHECK(!r.ok());
        CHECK(std::string(r.diagnostics[0].code) == "SAFE-LIFE-001");
    }

    {
        // Type classification (future-handle / borrow-view) must terminate on
        // cyclic aggregates, traverse nested pointer/array/struct wrappers, and
        // classify primitive places without allocating.
        MIRTypeRecord future_rec;
        future_rec.kind = MIRTypeKind::Struct;
        future_rec.size = 8;
        future_rec.alignment = 8;
        future_rec.contains_future_handle = true;
        const TypeId future_id = module.types.push(future_rec);

        MIRTypeRecord future_ptr_rec;
        future_ptr_rec.kind = MIRTypeKind::Pointer;
        future_ptr_rec.element = future_id;
        future_ptr_rec.size = 8;
        future_ptr_rec.alignment = 8;
        const TypeId future_ptr = module.types.intern(future_ptr_rec);
        MIRTypeRecord future_arr_rec;
        future_arr_rec.kind = MIRTypeKind::Array;
        future_arr_rec.element = future_ptr;
        future_arr_rec.size = 8;
        future_arr_rec.alignment = 8;
        const TypeId future_arr = module.types.intern(future_arr_rec);

        MIRFieldInfo ff[2];
        ff[0].type = future_arr;
        ff[0].index = 0;
        ff[1].type = future_ptr;
        ff[1].index = 1;
        const uint32_t wrapper_fields = module.types.append_fields({ff[0], ff[1]});
        MIRTypeRecord wrapper_rec;
        wrapper_rec.kind = MIRTypeKind::Struct;
        wrapper_rec.size = 16;
        wrapper_rec.alignment = 8;
        wrapper_rec.field_index = wrapper_fields;
        wrapper_rec.data_count = 2;
        const TypeId wrapper_id = module.types.push(wrapper_rec);
        MIRTypeRecord wrapper_ptr_rec;
        wrapper_ptr_rec.kind = MIRTypeKind::Pointer;
        wrapper_ptr_rec.element = wrapper_id;
        wrapper_ptr_rec.size = 8;
        wrapper_ptr_rec.alignment = 8;
        const TypeId wrapper_ptr = module.types.intern(wrapper_ptr_rec);

        MIRTypeRecord node_rec;
        node_rec.kind = MIRTypeKind::Struct;
        node_rec.size = 16;
        node_rec.alignment = 8;
        const TypeId node_id = module.types.push(node_rec);
        MIRTypeRecord node_ptr_rec;
        node_ptr_rec.kind = MIRTypeKind::Pointer;
        node_ptr_rec.element = node_id;
        node_ptr_rec.size = 8;
        node_ptr_rec.alignment = 8;
        const TypeId node_ptr = module.types.intern(node_ptr_rec);
        MIRFieldInfo nf;
        nf.type = node_ptr;
        nf.index = 0;
        const uint32_t node_fields = module.types.append_fields({nf});
        module.types.update(node_id, [&](MIRTypeRecord& r) {
            r.field_index = node_fields;
            r.data_count = 1;
        });

        MIRFunction fn;
        MIRArena arena;
        make_builder(fn, arena, [&](MIRBuilder& b) {
            const PlaceId primitive = b.alloc_place(i32);
            b.store(primitive, b.const_int(i32, module.constants.add_int(i32, 3)));
            (void) b.address_of(primitive, ptr_t);
            const PlaceId wrapped = b.alloc_place(wrapper_id);
            (void) b.address_of(wrapped, wrapper_ptr);
            const PlaceId cyclic = b.alloc_place(node_id);
            (void) b.address_of(cyclic, node_ptr);
        });
        const MIRBorrowCheckResult r = check_function_borrows(module, fn);
        for (const auto& d : r.diagnostics) {
            std::cerr << "type-classification diag: " << d.code << " "
                      << d.message << "\n";
        }
        CHECK(r.ok());
    }

    return true;
}

// ── region signatures (S4.2) ───────────────────────────────────────────────
static bool test_region_signature() {
    using namespace mir;
    MIRRegionSignature sig = make_region_signature(
        {"a", "b"},
        {"a", "b", "", "elided", "static"},
        "a",
        {{"a", "b"}, {"a", "unknown"}, {"b", "static"}}
    );
    CHECK(sig.lifetime_param_count == 2);
    CHECK(sig.param_regions.size() == 5);
    CHECK(sig.param_regions[0] == 1);
    CHECK(sig.param_regions[1] == 2);
    CHECK(sig.param_regions[2] == MIR_INVALID_ID);
    CHECK(sig.param_regions[3] == MIR_REGION_ELIDED);
    CHECK(sig.param_regions[4] == MIR_REGION_STATIC);
    CHECK(sig.return_region == 1);
    CHECK(sig.outlives.size() == 2);
    CHECK(sig.outlives[0].first == 1 && sig.outlives[0].second == 2);
    CHECK(sig.outlives[1].first == 2 && sig.outlives[1].second == 0);
    CHECK(sig.param_field_regions.empty());
    // HRTB binders are encoded alongside the declared regions.
    sig.hrtb_binders.push_back(1);
    CHECK(sig.has_regions());
    CHECK(sig.hrtb_binders.size() == 1 && sig.hrtb_binders[0] == 1);
    // S4.2b: aggregate-parameter field regions are an ordinary appended fact.
    MIRRegionSignature field_sig;
    field_sig.param_field_regions.resize(1);
    MIRParamFieldRegion field_region;
    field_region.field_index = 3;
    field_region.field_name = 7;
    MIRParamPathStep field_step;
    field_step.field = 7;
    field_region.path = {field_step};
    field_region.region = 2;
    field_region.variance = MIRVariance::Covariant;
    field_sig.param_field_regions[0].push_back(field_region);
    CHECK(field_sig.has_regions());
    CHECK(field_sig.param_field_regions[0][0].field_index == 3);
    CHECK(field_sig.param_field_regions[0][0].region == 2);
    CHECK(region_id_for_lifetime({"a", "b"}, "b") == 2);
    CHECK(region_id_for_lifetime({"a", "b"}, "missing") == MIR_INVALID_ID);

    // The lexer stores lifetime names without the quote; both spellings map.
    MIRRegionSignature quoted = make_region_signature({"'x"}, {"'x"}, "'x", {});
    CHECK(quoted.param_regions.size() == 1);
    CHECK(quoted.param_regions[0] == 1);
    CHECK(quoted.return_region == 1);

    // The module side table links a function to its signature, and the dump
    // exposes it for golden tests/tooling.
    MIRModule module;
    const uint32_t id = module.add_region_signature(std::move(sig));
    CHECK(id == 0);
    MIRFunction fn;
    fn.region_signature = id;
    const std::string dump = dump_function_str(fn, module);
    CHECK(dump.find("; regions: decls=2 ret=1") != std::string::npos);
    CHECK(dump.find("params=[1,2,-,elided,static]") != std::string::npos);
    CHECK(dump.find("outlives=[1:2,2:0]") != std::string::npos);
    CHECK(dump.find("hrtb=[1]") != std::string::npos);
    // A higher-ranked function-pointer call carries its contract by instruction
    // index; an unrelated instruction has no contract.
    fn.call_region_signatures.push_back({7, id});
    CHECK(fn.call_region_signature_at(7) == id);
    CHECK(fn.call_region_signature_at(8) == MIR_INVALID_ID);
    return true;
}

// ── MIR init/move dataflow ─────────────────────────────────────────────────
static bool test_move_check() {
    MIRModule module;

    MIRTypeRecord ir;
    ir.kind = MIRTypeKind::Int;
    ir.flags = TF_SIGNED;
    ir.size = 4;
    ir.alignment = 4;
    const TypeId i32 = module.types.intern(ir);

    MIRTypeRecord br;
    br.kind = MIRTypeKind::Bool;
    br.size = 1;
    br.alignment = 1;
    const TypeId bool_t = module.types.intern(br);

    MIRTypeRecord owned;
    owned.kind = MIRTypeKind::Struct;
    owned.flags = TF_HAS_DESTRUCTOR;
    const TypeId owned_id = module.types.push(owned);

    MIRSymbolRecord drec;
    drec.kind = MIRSymbolKind::Function;
    const SymbolId dtor = module.symbols.add(drec, "drop_owned", 10,
                                             "drop_owned", 10);
    const SymbolId ctor = module.symbols.add(drec, "make_owned", 10,
                                             "make_owned", 10);

    // The arena backs `fn.blocks`/`fn.instructions` (MIRArray is a non-owning
    // arena-backed view), so it must outlive every function the test inspects:
    // a per-call arena here left the block table dangling, which reads back as
    // poison (0xDD on an MSVC debug heap) instead of the built blocks.
    MIRArena arena;

    auto build = [&](MIRFunction& fn, auto&& body) {
        fn.function_type = i32;
        MIRBuilder b(arena, module, fn);
        const BlockId entry = b.create_block();
        fn.entry_block = entry;
        b.set_block(entry);
        body(b);
        b.ret_void();
    };

    {
        MIRFunction fn;
        build(fn, [&](MIRBuilder& b) {
            const PlaceId a = b.alloc_place(owned_id);
            const PlaceId c = b.alloc_place(owned_id);
            b.init(a, ctor, nullptr, 0);
            b.move_init(c, a, owned_id);
        });
        MIRMoveCheckResult vr = check_function_moves(module, fn);
        if (!vr.ok()) {
            for (const auto& d : vr.diagnostics) {
                std::cerr << "valid-move diag: " << d.code << " " << d.message
                          << " path=" << d.path << " inst=" << d.inst_index << "\n";
            }
        }
        CHECK(vr.ok());
    }

    {
        MIRFunction fn;
        build(fn, [&](MIRBuilder& b) {
            const PlaceId a = b.alloc_place(owned_id);
            const PlaceId c = b.alloc_place(owned_id);
            const PlaceId d = b.alloc_place(owned_id);
            b.init(a, ctor, nullptr, 0);
            b.move_init(c, a, owned_id);
            b.move_init(d, a, owned_id);
        });
        MIRMoveCheckResult r = check_function_moves(module, fn);
        CHECK(!r.ok());
        CHECK(r.diagnostics[0].code != nullptr);
        CHECK(std::string(r.diagnostics[0].code) == "SAFE-MOVE-001");
    }

    {
        MIRFunction fn;
        build(fn, [&](MIRBuilder& b) {
            const PlaceId a = b.alloc_place(owned_id);
            b.drop(a, dtor);
        });
        MIRMoveCheckResult r = check_function_moves(module, fn);
        CHECK(!r.ok());
        CHECK(std::string(r.diagnostics[0].code) == "SAFE-INIT-001");
    }

    {
        MIRFunction fn;
        build(fn, [&](MIRBuilder& b) {
            const PlaceId a = b.alloc_place(owned_id);
            const PlaceId flag = b.alloc_place(bool_t);
            b.set_drop(flag, false);
            b.drop(a, dtor, b.load(flag, bool_t));
        });
        MIRMoveCheckResult cr = check_function_moves(module, fn);
        if (!cr.ok()) {
            for (const auto& d : cr.diagnostics) {
                std::cerr << "cond-drop diag: " << d.code << " " << d.message
                          << " path=" << d.path << " inst=" << d.inst_index << "\n";
            }
        }
        CHECK(cr.ok());
    }

    // ── partial initialization (S3.1c) ──────────────────────────────────────
    // outer2 { a: owned, b: owned }: a tracked aggregate with two owned fields.
    MIRTypeRecord outer2;
    outer2.kind = MIRTypeKind::Struct;
    const TypeId outer2_id = module.types.push(outer2);
    std::vector<MIRFieldInfo> outer2_fields(2);
    outer2_fields[0].type = owned_id;
    outer2_fields[0].name_offset = module.types.append_field_name("a", 1);
    outer2_fields[0].name_length = 1;
    outer2_fields[1].type = owned_id;
    outer2_fields[1].name_offset = module.types.append_field_name("b", 1);
    outer2_fields[1].name_length = 1;
    const uint32_t outer2_field_index = module.types.append_fields(outer2_fields);
    module.types.update(outer2_id, [&](MIRTypeRecord& rec) {
        rec.data_count = 2;
        rec.field_index = outer2_field_index;
    });
    const ConstantId fa = module.constants.add_string(MIR_INVALID_ID, "a", 1);
    const ConstantId fb = module.constants.add_string(MIR_INVALID_ID, "b", 1);

    {
        // A construction temporary may be written field by field on a fresh
        // alloca: the aggregate becomes initialized once every owned child is.
        MIRFunction fn;
        build(fn, [&](MIRBuilder& b) {
            const PlaceId src = b.alloc_place(owned_id);
            const PlaceId temp = b.alloc_place(outer2_id, MIRStorageClass::Temporary);
            const PlaceId dst = b.alloc_place(outer2_id);
            b.init(src, ctor, nullptr, 0);
            b.field_store(temp, fa, b.load(src, owned_id));
            b.field_store(temp, fb, b.load(src, owned_id));
            b.move_init(dst, temp, outer2_id);
        });
        MIRMoveCheckResult r = check_function_moves(module, fn);
        if (!r.ok()) {
            for (const auto& d : r.diagnostics) {
                std::cerr << "temp-construct diag: " << d.code << " " << d.message
                          << " path=" << d.path << " inst=" << d.inst_index << "\n";
            }
        }
        CHECK(r.ok());
    }

    {
        // A local of a struct with generated drop glue may be built field by
        // field; the aggregate only becomes movable/droppable as a whole once
        // every owned child is initialized.
        MIRFunction fn;
        build(fn, [&](MIRBuilder& b) {
            const PlaceId src = b.alloc_place(owned_id);
            const PlaceId local = b.alloc_place(outer2_id, MIRStorageClass::Local);
            const PlaceId dst = b.alloc_place(outer2_id);
            fn.places[local].field_wise_drop = true;
            b.init(src, ctor, nullptr, 0);
            b.field_store(local, fa, b.load(src, owned_id));
            b.ret_void();
        });
        CHECK(check_function_moves(module, fn).ok());

        MIRFunction partial_move;
        build(partial_move, [&](MIRBuilder& b) {
            const PlaceId src = b.alloc_place(owned_id);
            const PlaceId local = b.alloc_place(outer2_id, MIRStorageClass::Local);
            const PlaceId dst = b.alloc_place(outer2_id);
            partial_move.places[local].field_wise_drop = true;
            b.init(src, ctor, nullptr, 0);
            b.field_store(local, fa, b.load(src, owned_id));
            b.move_init(dst, local, outer2_id);
        });
        MIRMoveCheckResult partial = check_function_moves(module, partial_move);
        CHECK(!partial.ok());
        CHECK(std::string(partial.diagnostics[0].code) == "SAFE-INIT-001");
    }

    {
        // A user-written destructor local may be built field by field (the
        // hand-written constructor pattern); it is only unsafe to move it as a
        // whole before every owned child is initialized.
        MIRTypeRecord outer3;
        outer3.kind = MIRTypeKind::Struct;
        outer3.flags = TF_HAS_DESTRUCTOR | TF_USER_DESTRUCTOR;
        const TypeId outer3_id = module.types.push(outer3);
        std::vector<MIRFieldInfo> outer3_fields(2);
        outer3_fields[0].type = owned_id;
        outer3_fields[0].name_offset = module.types.append_field_name("a", 1);
        outer3_fields[0].name_length = 1;
        outer3_fields[1].type = owned_id;
        outer3_fields[1].name_offset = module.types.append_field_name("b", 1);
        outer3_fields[1].name_length = 1;
        const uint32_t outer3_field_index = module.types.append_fields(outer3_fields);
        module.types.update(outer3_id, [&](MIRTypeRecord& rec) {
            rec.data_count = 2;
            rec.field_index = outer3_field_index;
        });
        MIRFunction fn;
        build(fn, [&](MIRBuilder& b) {
            const PlaceId src = b.alloc_place(owned_id);
            const PlaceId local = b.alloc_place(outer3_id, MIRStorageClass::Local);
            b.init(src, ctor, nullptr, 0);
            b.field_store(local, fa, b.load(src, owned_id));
        });
        CHECK(check_function_moves(module, fn).ok());

        MIRFunction partial_move;
        build(partial_move, [&](MIRBuilder& b) {
            const PlaceId src = b.alloc_place(owned_id);
            const PlaceId local = b.alloc_place(outer3_id, MIRStorageClass::Local);
            const PlaceId dst = b.alloc_place(outer3_id);
            b.init(src, ctor, nullptr, 0);
            b.field_store(local, fa, b.load(src, owned_id));
            b.move_init(dst, local, outer3_id);
        });
        MIRMoveCheckResult r = check_function_moves(module, partial_move);
        CHECK(!r.ok());
        CHECK(std::string(r.diagnostics[0].code) == "SAFE-INIT-001");
    }

    // [2]owned
    MIRTypeRecord owned_arr;
    owned_arr.kind = MIRTypeKind::Array;
    owned_arr.element = owned_id;
    owned_arr.data_count = 2;
    const TypeId owned_arr_id = module.types.intern(owned_arr);
    const ConstantId ci0 = module.constants.add_int(i32, 0);
    const ConstantId ci1 = module.constants.add_int(i32, 1);

    {
        // A bare local fixed array with per-element flags may be filled by
        // constant index, but is only movable once every element is live.
        MIRFunction fn;
        build(fn, [&](MIRBuilder& b) {
            const PlaceId src = b.alloc_place(owned_id);
            const PlaceId arr = b.alloc_place(owned_arr_id, MIRStorageClass::Local);
            const PlaceId dst = b.alloc_place(owned_arr_id);
            fn.places[arr].field_wise_drop = true;
            b.init(src, ctor, nullptr, 0);
            b.element_store(arr, b.const_int(i32, ci0), b.load(src, owned_id));
            b.move_init(dst, arr, owned_arr_id);
        });
        MIRMoveCheckResult r = check_function_moves(module, fn);
        CHECK(!r.ok());
        CHECK(std::string(r.diagnostics[0].code) == "SAFE-INIT-001");
    }

    {
        MIRFunction fn;
        build(fn, [&](MIRBuilder& b) {
            const PlaceId src = b.alloc_place(owned_id);
            const PlaceId arr = b.alloc_place(owned_arr_id, MIRStorageClass::Local);
            const PlaceId dst = b.alloc_place(owned_arr_id);
            fn.places[arr].field_wise_drop = true;
            b.init(src, ctor, nullptr, 0);
            b.element_store(arr, b.const_int(i32, ci0), b.load(src, owned_id));
            b.element_store(arr, b.const_int(i32, ci1), b.load(src, owned_id));
            b.move_init(dst, arr, owned_arr_id);
        });
        MIRMoveCheckResult r = check_function_moves(module, fn);
        if (!r.ok()) {
            for (const auto& d : r.diagnostics) {
                std::cerr << "array-init diag: " << d.code << " " << d.message
                          << " path=" << d.path << " inst=" << d.inst_index << "\n";
            }
        }
        CHECK(r.ok());
    }

    {
        // Without the lowering's per-element flags, an array element write is
        // rejected (the whole array must be initialized first).
        MIRFunction fn;
        build(fn, [&](MIRBuilder& b) {
            const PlaceId src = b.alloc_place(owned_id);
            const PlaceId arr = b.alloc_place(owned_arr_id, MIRStorageClass::Local);
            b.init(src, ctor, nullptr, 0);
            b.element_store(arr, b.const_int(i32, ci0), b.load(src, owned_id));
        });
        CHECK(!check_function_moves(module, fn).ok());
    }

    {
        // Overwriting an initialized field of a fully initialized value is fine.
        MIRFunction fn;
        build(fn, [&](MIRBuilder& b) {
            const PlaceId src = b.alloc_place(owned_id);
            const PlaceId local = b.alloc_place(outer2_id);
            b.init(src, ctor, nullptr, 0);
            b.init(local, ctor, nullptr, 0);
            b.field_store(local, fa, b.load(src, owned_id));
        });
        CHECK(check_function_moves(module, fn).ok());
    }

    {
        // A destructor-bearing local with no owned children may still be
        // initialized by hand through an untracked scalar field; ownership has
        // nothing to prove, so the value becomes usable and drop is allowed.
        MIRFunction fn;
        build(fn, [&](MIRBuilder& b) {
            const PlaceId src = b.alloc_place(owned_id);
            const PlaceId local = b.alloc_place(owned_id, MIRStorageClass::Local);
            b.init(src, ctor, nullptr, 0);
            b.field_store(local, fa, b.load(src, owned_id));
            b.drop(local, dtor);
        });
        MIRMoveCheckResult r = check_function_moves(module, fn);
        if (!r.ok()) {
            for (const auto& d : r.diagnostics) {
                std::cerr << "scalar-init diag: " << d.code << " " << d.message
                          << " path=" << d.path << " inst=" << d.inst_index << "\n";
            }
        }
        CHECK(r.ok());
    }

    {
        // A field write into a moved value is a use-after-move.
        MIRFunction fn;
        build(fn, [&](MIRBuilder& b) {
            const PlaceId src = b.alloc_place(owned_id);
            const PlaceId local = b.alloc_place(outer2_id);
            const PlaceId dst = b.alloc_place(outer2_id);
            b.init(src, ctor, nullptr, 0);
            b.init(local, ctor, nullptr, 0);
            b.move_init(dst, local, outer2_id);
            b.field_store(local, fa, b.load(src, owned_id));
        });
        MIRMoveCheckResult r = check_function_moves(module, fn);
        CHECK(!r.ok());
        CHECK(std::string(r.diagnostics[0].code) == "SAFE-MOVE-001");
    }

    return true;
}

// ── A1.22 linear must-consume analysis ─────────────────────────────────────
static TypeId void_type_for_test(MIRModule& module) {
    MIRTypeRecord r;
    r.kind = MIRTypeKind::Void;
    r.size = 0;
    r.alignment = 1;
    return module.types.intern(r);
}

static bool test_linear_check() {
    MIRModule module;
    MIRTypeRecord ir;
    ir.kind = MIRTypeKind::Int;
    ir.flags = TF_SIGNED;
    ir.size = 4;
    ir.alignment = 4;
    const TypeId i32 = module.types.intern(ir);
    MIRTypeRecord br;
    br.kind = MIRTypeKind::Bool;
    br.size = 1;
    br.alignment = 1;
    const TypeId bool_t = module.types.intern(br);

    MIRTypeRecord rec;
    rec.kind = MIRTypeKind::Struct;
    rec.size = 4;
    rec.alignment = 4;
    rec.is_linear = true;
    rec.contains_linear = true;
    const TypeId linear_id = module.types.push(rec);
    CHECK(mir_type_is_linear(module.types, linear_id));
    CHECK(mir_type_contains_linear(module.types, linear_id));
    CHECK(!mir_type_is_copy(module.types, linear_id));
    CHECK(type_needs_move_path(module.types, linear_id));

    MIRSymbolRecord crec;
    crec.kind = MIRSymbolKind::Function;
    const SymbolId ctor = module.symbols.add(crec, "linear_ctor", 11,
                                             "linear_ctor", 11);

    MIRArena arena;
    auto build = [&](MIRFunction& fn, auto&& body) {
        fn.function_type = void_type_for_test(module);
        MIRBuilder b(arena, module, fn);
        const BlockId entry = b.create_block();
        fn.entry_block = entry;
        b.set_block(entry);
        body(b);
        if (!b.current_block_terminated()) b.ret_void();
    };

    {
        // A local linear value left live at return is rejected.
        MIRFunction fn;
        build(fn, [&](MIRBuilder& b) {
            const PlaceId a = b.alloc_place(linear_id, MIRStorageClass::Local);
            b.init(a, ctor, nullptr, 0);
        });
        const MIRLinearCheckResult r = check_function_linear(module, fn);
        CHECK(!r.ok());
        CHECK(r.diagnostics[0].code != nullptr);
        CHECK(std::string(r.diagnostics[0].code) == "SAFE-LINEAR-001");
    }

    {
        // Explicit move out consumes it exactly once.
        MIRFunction fn;
        build(fn, [&](MIRBuilder& b) {
            const PlaceId a = b.alloc_place(linear_id, MIRStorageClass::Local);
            b.init(a, ctor, nullptr, 0);
            b.emit(MIROpcode::MoveOut, MIR_NULL,
                   {MIROperand::place(a, linear_id)});
        });
        CHECK(check_function_linear(module, fn).ok());
    }

    {
        // Moving twice is a double consume.
        MIRFunction fn;
        build(fn, [&](MIRBuilder& b) {
            const PlaceId a = b.alloc_place(linear_id, MIRStorageClass::Local);
            b.init(a, ctor, nullptr, 0);
            b.emit(MIROpcode::MoveOut, MIR_NULL,
                   {MIROperand::place(a, linear_id)});
            b.emit(MIROpcode::MoveOut, MIR_NULL,
                   {MIROperand::place(a, linear_id)});
        });
        const MIRLinearCheckResult r = check_function_linear(module, fn);
        CHECK(!r.ok());
        CHECK(r.diagnostics[0].code != nullptr);
        CHECK(std::string(r.diagnostics[0].code) == "SAFE-LINEAR-002");
    }

    {
        // Branch-only consumption leaks on the other path.
        MIRFunction fn;
        build(fn, [&](MIRBuilder& b) {
            const PlaceId a = b.alloc_place(linear_id, MIRStorageClass::Local);
            b.init(a, ctor, nullptr, 0);
            const ValueId cond_v = b.param(bool_t);
            const BlockId then_b = b.create_block();
            const BlockId else_b = b.create_block();
            const BlockId merge_b = b.create_block();
            b.cond_br(cond_v, then_b, else_b);
            b.set_block(then_b);
            b.emit(MIROpcode::MoveOut, MIR_NULL,
                   {MIROperand::place(a, linear_id)});
            b.br(merge_b);
            b.set_block(else_b);
            b.br(merge_b);
            b.set_block(merge_b);
        });
        const MIRLinearCheckResult r = check_function_linear(module, fn);
        CHECK(!r.ok());
        CHECK(std::string(r.diagnostics[0].code) == "SAFE-LINEAR-001");
    }

    {
        // Both branches consuming is accepted.
        MIRFunction fn;
        build(fn, [&](MIRBuilder& b) {
            const PlaceId a = b.alloc_place(linear_id, MIRStorageClass::Local);
            b.init(a, ctor, nullptr, 0);
            const ValueId cond_v = b.param(bool_t);
            const BlockId then_b = b.create_block();
            const BlockId else_b = b.create_block();
            const BlockId merge_b = b.create_block();
            b.cond_br(cond_v, then_b, else_b);
            b.set_block(then_b);
            b.emit(MIROpcode::MoveOut, MIR_NULL,
                   {MIROperand::place(a, linear_id)});
            b.br(merge_b);
            b.set_block(else_b);
            b.emit(MIROpcode::MoveOut, MIR_NULL,
                   {MIROperand::place(a, linear_id)});
            b.br(merge_b);
            b.set_block(merge_b);
        });
        CHECK(check_function_linear(module, fn).ok());
    }

    // Conditional variant (Option-like): Some owns linear payload, None does not.
    MIRTypeRecord payload;
    payload.kind = MIRTypeKind::Struct;
    payload.size = 4;
    payload.alignment = 4;
    payload.contains_linear = true;
    const TypeId payload_id = module.types.push(payload);
    MIRTypeRecord none_payload;
    none_payload.kind = MIRTypeKind::Struct;
    none_payload.size = 0;
    none_payload.alignment = 1;
    const TypeId none_payload_id = module.types.push(none_payload);
    MIRTypeRecord opt;
    opt.kind = MIRTypeKind::Variant;
    opt.size = 8;
    opt.alignment = 4;
    opt.contains_linear = true;
    std::vector<MIRFieldInfo> opt_fields(3);
    opt_fields[0].type = i32;
    opt_fields[0].kind = static_cast<uint8_t>(MIRFieldKind::VariantTag);
    opt_fields[0].name_offset = module.types.append_field_name("__chx__vt_621827", 16);
    opt_fields[0].name_length = 16;
    opt_fields[1].type = payload_id;
    opt_fields[1].kind = static_cast<uint8_t>(MIRFieldKind::VariantCase);
    opt_fields[1].name_offset = module.types.append_field_name("Some", 4);
    opt_fields[1].name_length = 4;
    opt_fields[2].type = none_payload_id;
    opt_fields[2].kind = static_cast<uint8_t>(MIRFieldKind::VariantCase);
    opt_fields[2].name_offset = module.types.append_field_name("None", 4);
    opt_fields[2].name_length = 4;
    const uint32_t opt_field_index = module.types.append_fields(opt_fields);
    opt.data_count = 3;
    opt.field_index = opt_field_index;
    const TypeId opt_id = module.types.push(opt);
    const ConstantId tag_name = module.constants.add_string(
        MIR_INVALID_ID, "__chx__vt_621827", 16);
    const ConstantId tag_some = module.constants.add_int(i32, 0);
    const ConstantId tag_none = module.constants.add_int(i32, 1);

    auto build_opt = [&](MIRFunction& fn, uint64_t tag_value, bool consume) {
        build(fn, [&](MIRBuilder& b) {
            const PlaceId o = b.alloc_place(opt_id, MIRStorageClass::Local);
            b.zero_init(o);
            const ValueId tv = b.const_int(i32, tag_value == 0 ? tag_some : tag_none);
            b.field_store(o, tag_name, tv);
            if (consume) {
                b.emit(MIROpcode::MoveOut, MIR_NULL,
                       {MIROperand::place(o, opt_id)});
            }
        });
    };

    {
        MIRFunction fn;
        build_opt(fn, 0, true);
        CHECK(check_function_linear(module, fn).ok());
    }
    {
        MIRFunction fn;
        build_opt(fn, 1, false); // None needs no consumption.
        CHECK(check_function_linear(module, fn).ok());
    }
    {
        MIRFunction fn;
        build_opt(fn, 0, false); // Some payload unconsumed.
        const MIRLinearCheckResult r = check_function_linear(module, fn);
        CHECK(!r.ok());
        CHECK(std::string(r.diagnostics[0].code) == "SAFE-LINEAR-001");
    }
    {
        MIRFunction fn;
        build_opt(fn, 0, true);
        // Consume twice is rejected.
        MIRFunction fn2;
        fn2 = MIRFunction();
        build(fn2, [&](MIRBuilder& b) {
            const PlaceId o = b.alloc_place(opt_id, MIRStorageClass::Local);
            b.zero_init(o);
            const ValueId tv = b.const_int(i32, tag_some);
            b.field_store(o, tag_name, tv);
            b.emit(MIROpcode::MoveOut, MIR_NULL, {MIROperand::place(o, opt_id)});
            b.emit(MIROpcode::MoveOut, MIR_NULL, {MIROperand::place(o, opt_id)});
        });
        const MIRLinearCheckResult r = check_function_linear(module, fn2);
        CHECK(!r.ok());
        CHECK(std::string(r.diagnostics[0].code) == "SAFE-LINEAR-002");
    }

    return true;
}

// ── target-aware C aggregate ABI ───────────────────────────────────────────
static bool test_c_abi_classifier() {
    MIRModule m;
    const TypeId ch = mir_layout_int(m, 1, IK_CHAR);
    const TypeId i32 = mir_layout_int(m, 4, IK_INT);
    const TypeId f32 = mir_layout_float(m, 4);
    const TypeId f64 = mir_layout_float(m, 8);

    const TypeId pair = mir_layout_agg(m, MIRTypeKind::Struct,
                                       {{"a", i32}, {"b", i32}});
    const TypeId one_char = mir_layout_agg(m, MIRTypeKind::Struct, {{"c", ch}});
    const TypeId two_floats = mir_layout_agg(m, MIRTypeKind::Struct,
                                             {{"a", f32}, {"b", f32}});
    const TypeId two_doubles = mir_layout_agg(m, MIRTypeKind::Struct,
                                              {{"a", f64}, {"b", f64}});
    const TypeId mixed = mir_layout_agg(m, MIRTypeKind::Struct,
                                        {{"a", i32}, {"b", f32}});
    const TypeId big = mir_layout_agg(m, MIRTypeKind::Struct,
                                      {{"a", i32}, {"b", i32}, {"c", i32},
                                       {"d", i32}, {"e", i32}});
    const TypeId float3_array = mir_layout_array(m, f32, 3);
    const TypeId float3 = mir_layout_agg(m, MIRTypeKind::Struct,
                                          {{"a", float3_array}});
    const TypeId union_if = mir_layout_agg(m, MIRTypeKind::Union,
                                           {{"i", i32}, {"f", f32}});
    const TypeId union_ff = mir_layout_agg(m, MIRTypeKind::Union,
                                           {{"a", f32}, {"b", f32}});
    const TypeId four_doubles = mir_layout_agg(m, MIRTypeKind::Struct,
                                               {{"a", f64}, {"b", f64},
                                                {"c", f64}, {"d", f64}});
    const TypeId five_floats = mir_layout_agg(m, MIRTypeKind::Struct,
                                              {{"a", mir_layout_array(m, f32, 5)}});
    const TypeId three_chars = mir_layout_agg(m, MIRTypeKind::Struct,
                                              {{"a", ch}, {"b", ch}, {"c", ch}});
    const TypeId huge = mir_layout_agg(
        m, MIRTypeKind::Struct,
        {{"a", mir_layout_array(m, i32, 17)}});
    const TypeId char12 = mir_layout_agg(
        m, MIRTypeKind::Struct, {{"a", mir_layout_array(m, ch, 12)}});
    const TypeId char16 = mir_layout_agg(
        m, MIRTypeKind::Struct, {{"a", mir_layout_array(m, ch, 16)}});

    abi::MIRABIInfo info;

    // System V x86-64: the original eightbyte classification.
    m.layout.c_abi = MIRABIKind::SysVX86_64;
    CHECK(abi::classify_c_abi(m, pair, abi::MIRABIUse::Return, info));
    CHECK(!info.memory && info.parts.size() == 1 &&
          info.parts[0].size == 8 && info.parts[0].offset == 0 &&
          !info.parts[0].floating);
    CHECK(abi::classify_c_abi(m, one_char, abi::MIRABIUse::Return, info));
    CHECK(!info.memory && info.parts.size() == 1 &&
          info.parts[0].size == 1 && !info.parts[0].floating);
    CHECK(abi::classify_c_abi(m, two_floats, abi::MIRABIUse::Return, info));
    CHECK(!info.memory && info.parts.size() == 1 &&
          info.parts[0].floating);
    CHECK(abi::classify_c_abi(m, mixed, abi::MIRABIUse::Return, info));
    CHECK(!info.memory && info.parts.size() == 1 &&
          !info.parts[0].floating); // INTEGER dominates the eightbyte
    CHECK(abi::classify_c_abi(m, union_if, abi::MIRABIUse::Return, info));
    CHECK(!info.memory && info.parts.size() == 1 &&
          !info.parts[0].floating);
    CHECK(abi::classify_c_abi(m, big, abi::MIRABIUse::Return, info) && info.memory);

    // Windows x64: only 1/2/4/8-byte aggregates use an integer register.
    m.layout.c_abi = MIRABIKind::WindowsX64;
    CHECK(abi::classify_c_abi(m, pair, abi::MIRABIUse::Return, info));
    CHECK(!info.memory && info.parts.size() == 1 &&
          info.parts[0].size == 8 && !info.parts[0].floating);
    CHECK(abi::classify_c_abi(m, one_char, abi::MIRABIUse::Return, info));
    CHECK(!info.memory && info.parts.size() == 1 &&
          info.parts[0].size == 1 && !info.parts[0].floating);
    CHECK(abi::classify_c_abi(m, big, abi::MIRABIUse::Return, info) && info.memory);

    // AArch64 AAPCS64: HFAs in FP registers, other composites in x regs.
    m.layout.c_abi = MIRABIKind::AAPCS64;
    CHECK(abi::classify_c_abi(m, two_floats, abi::MIRABIUse::Return, info));
    CHECK(!info.memory && info.parts.size() == 2 &&
          info.parts[0].floating && info.parts[0].size == 4 &&
          info.parts[0].offset == 0 &&
          info.parts[1].floating && info.parts[1].size == 4 &&
          info.parts[1].offset == 4);
    CHECK(abi::classify_c_abi(m, two_doubles, abi::MIRABIUse::Return, info));
    CHECK(!info.memory && info.parts.size() == 2 &&
          info.parts[0].floating && info.parts[0].size == 8);
    CHECK(abi::classify_c_abi(m, float3, abi::MIRABIUse::Return, info));
    CHECK(!info.memory && info.parts.size() == 3 &&
          info.parts[0].floating && info.parts[2].size == 4);
    CHECK(abi::classify_c_abi(m, union_ff, abi::MIRABIUse::Return, info));
    CHECK(!info.memory && info.parts.size() == 1 &&
          info.parts[0].floating && info.parts[0].size == 4);
    CHECK(abi::classify_c_abi(m, four_doubles, abi::MIRABIUse::Return, info));
    CHECK(!info.memory && info.parts.size() == 4 &&
          info.parts[3].floating && info.parts[3].size == 8 &&
          info.parts[3].offset == 24);
    CHECK(abi::classify_c_abi(m, five_floats, abi::MIRABIUse::Return, info) && info.memory);
    CHECK(abi::classify_c_abi(m, pair, abi::MIRABIUse::Return, info));
    CHECK(!info.memory && info.parts.size() == 1 &&
          info.parts[0].size == 8 && !info.parts[0].floating);
    CHECK(abi::classify_c_abi(m, mixed, abi::MIRABIUse::Return, info));
    CHECK(!info.memory && info.parts.size() == 1 &&
          info.parts[0].size == 8 && !info.parts[0].floating);
    CHECK(abi::classify_c_abi(m, big, abi::MIRABIUse::Return, info) && info.memory);

    // i386 System V: every aggregate parameter and return is memory-class
    // (parameters byval, returns sret), including one-byte structs.
    m.layout.c_abi = MIRABIKind::SysVX86_32;
    CHECK(abi::classify_c_abi(m, pair, abi::MIRABIUse::Parameter, info) && info.memory);
    CHECK(abi::classify_c_abi(m, pair, abi::MIRABIUse::Return, info) && info.memory);
    CHECK(abi::classify_c_abi(m, one_char, abi::MIRABIUse::Return, info) && info.memory);
    CHECK(abi::c_abi_supported(m));

    // Windows i386: parameters are always byval, but 1/2/4/8-byte returns use
    // EAX/EDX. Three-byte and larger returns use sret.
    m.layout.c_abi = MIRABIKind::WindowsX86;
    CHECK(abi::classify_c_abi(m, pair, abi::MIRABIUse::Parameter, info) && info.memory);
    CHECK(abi::classify_c_abi(m, one_char, abi::MIRABIUse::Return, info));
    CHECK(!info.memory && info.parts.size() == 1 && info.parts[0].size == 1);
    CHECK(abi::classify_c_abi(m, pair, abi::MIRABIUse::Return, info));
    CHECK(!info.memory && info.parts.size() == 1 && info.parts[0].size == 8);
    CHECK(abi::classify_c_abi(m, three_chars, abi::MIRABIUse::Return, info) && info.memory);
    CHECK(abi::classify_c_abi(m, big, abi::MIRABIUse::Return, info) && info.memory);
    CHECK(abi::c_abi_supported(m));

    // ARM32 AAPCS (soft-float): composites are split into integer words (eight
    // bytes when the type needs eight-byte alignment); non-HFA returns larger
    // than four bytes use sret.
    m.layout.c_abi = MIRABIKind::AAPCS32;
    CHECK(abi::classify_c_abi(m, pair, abi::MIRABIUse::Parameter, info));
    CHECK(!info.memory && info.parts.size() == 2 &&
          info.parts[0].size == 4 && !info.parts[0].floating);
    CHECK(abi::classify_c_abi(m, two_floats, abi::MIRABIUse::Parameter, info));
    CHECK(!info.memory && info.parts.size() == 2 &&
          info.parts[0].size == 4 && !info.parts[0].floating);
    CHECK(abi::classify_c_abi(m, two_doubles, abi::MIRABIUse::Parameter, info));
    CHECK(!info.memory && info.parts.size() == 2 &&
          info.parts[0].size == 8 && !info.parts[0].floating);
    CHECK(abi::classify_c_abi(m, huge, abi::MIRABIUse::Parameter, info) && info.memory);
    CHECK(abi::classify_c_abi(m, one_char, abi::MIRABIUse::Return, info));
    CHECK(!info.memory && info.parts.size() == 1 && info.parts[0].size == 1);
    CHECK(abi::classify_c_abi(m, three_chars, abi::MIRABIUse::Return, info));
    CHECK(!info.memory && info.parts.size() == 1 && info.parts[0].size == 4);
    CHECK(abi::classify_c_abi(m, pair, abi::MIRABIUse::Return, info) && info.memory);
    CHECK(abi::classify_c_abi(m, two_floats, abi::MIRABIUse::Return, info) && info.memory);
    CHECK(abi::c_abi_supported(m));

    // ARM32 hard-float (AAPCS-VFP): homogeneous float aggregates travel in
    // s0-s15; non-HFA composites keep the integer-word/sret shape.
    m.layout.c_abi = MIRABIKind::AAPCS32HF;
    CHECK(abi::classify_c_abi(m, two_floats, abi::MIRABIUse::Parameter, info));
    CHECK(!info.memory && info.parts.size() == 2 &&
          info.parts[0].floating && info.parts[0].size == 4);
    CHECK(abi::classify_c_abi(m, two_floats, abi::MIRABIUse::Return, info));
    CHECK(!info.memory && info.parts.size() == 2 &&
          info.parts[1].floating && info.parts[1].offset == 4);
    CHECK(abi::classify_c_abi(m, two_doubles, abi::MIRABIUse::Parameter, info));
    CHECK(!info.memory && info.parts.size() == 2 &&
          info.parts[0].floating && info.parts[0].size == 8);
    CHECK(abi::classify_c_abi(m, two_doubles, abi::MIRABIUse::Return, info));
    CHECK(!info.memory && info.parts.size() == 2 &&
          info.parts[1].floating && info.parts[1].offset == 8);
    CHECK(abi::classify_c_abi(m, float3, abi::MIRABIUse::Parameter, info));
    CHECK(!info.memory && info.parts.size() == 3 && info.parts[2].floating);
    CHECK(abi::classify_c_abi(m, float3, abi::MIRABIUse::Return, info));
    CHECK(!info.memory && info.parts.size() == 3 && info.parts[2].offset == 8);
    CHECK(abi::classify_c_abi(m, pair, abi::MIRABIUse::Parameter, info));
    CHECK(!info.memory && info.parts.size() == 2 && !info.parts[0].floating);
    CHECK(abi::classify_c_abi(m, pair, abi::MIRABIUse::Return, info) && info.memory);
    CHECK(abi::classify_c_abi(m, five_floats, abi::MIRABIUse::Parameter, info));
    CHECK(!info.memory && info.parts.size() == 5 && !info.parts[0].floating);
    CHECK(abi::classify_c_abi(m, five_floats, abi::MIRABIUse::Return, info) && info.memory);
    CHECK(abi::classify_c_abi(m, huge, abi::MIRABIUse::Parameter, info) && info.memory);
    CHECK(abi::c_abi_supported(m));

    // Windows ARM64: HFAs use FP parts; non-HFA composites up to 16 bytes use
    // x0/x1 and larger ones use caller memory. Both parameters and returns use
    // the same register split, with exact integer widths for small returns.
    m.layout.c_abi = MIRABIKind::WindowsARM64;
    CHECK(abi::classify_c_abi(m, pair, abi::MIRABIUse::Parameter, info));
    CHECK(!info.memory && info.parts.size() == 1 &&
          info.parts[0].size == 8 && !info.parts[0].floating);
    CHECK(abi::classify_c_abi(m, three_chars, abi::MIRABIUse::Parameter, info));
    CHECK(!info.memory && info.parts.size() == 1 && info.parts[0].size == 3);
    CHECK(abi::classify_c_abi(m, char12, abi::MIRABIUse::Parameter, info));
    CHECK(!info.memory && info.parts.size() == 2 &&
          info.parts[0].size == 8 && info.parts[1].size == 4 &&
          info.parts[1].offset == 8);
    CHECK(abi::classify_c_abi(m, char16, abi::MIRABIUse::Parameter, info));
    CHECK(!info.memory && info.parts.size() == 2 &&
          info.parts[0].size == 8 && info.parts[1].size == 8);
    CHECK(abi::classify_c_abi(m, big, abi::MIRABIUse::Parameter, info) && info.memory);
    CHECK(abi::classify_c_abi(m, three_chars, abi::MIRABIUse::Return, info));
    CHECK(!info.memory && info.parts.size() == 1 && info.parts[0].size == 3);
    CHECK(abi::classify_c_abi(m, char12, abi::MIRABIUse::Return, info));
    CHECK(!info.memory && info.parts.size() == 2 &&
          info.parts[0].size == 8 && info.parts[1].size == 4);
    CHECK(abi::classify_c_abi(m, char16, abi::MIRABIUse::Return, info));
    CHECK(!info.memory && info.parts.size() == 2 &&
          info.parts[0].size == 8 && info.parts[1].size == 8);
    CHECK(abi::classify_c_abi(m, big, abi::MIRABIUse::Return, info) && info.memory);
    CHECK(abi::classify_c_abi(m, two_floats, abi::MIRABIUse::Parameter, info));
    CHECK(!info.memory && info.parts.size() == 2 && info.parts[0].floating);
    CHECK(abi::classify_c_abi(m, two_floats, abi::MIRABIUse::Return, info));
    CHECK(!info.memory && info.parts.size() == 2 && info.parts[1].floating);
    CHECK(abi::classify_c_abi(m, two_doubles, abi::MIRABIUse::Parameter, info));
    CHECK(!info.memory && info.parts.size() == 2 && info.parts[0].size == 8);
    CHECK(abi::c_abi_supported(m));

    // Unknown targets still reject by-value extern aggregates.
    m.layout.c_abi = MIRABIKind::Unknown;
    CHECK(abi::classify_c_abi(m, pair, abi::MIRABIUse::Return, info) && info.memory);
    CHECK(!abi::c_abi_supported(m));
    m.layout.c_abi = MIRABIKind::WindowsX64;
    CHECK(abi::c_abi_supported(m));
    m.layout.c_abi = MIRABIKind::AAPCS64;
    CHECK(abi::c_abi_supported(m));

    // Only C aggregates classify; a variant must stay an explicit FFI error.
    const TypeId variant = mir_layout_agg(m, MIRTypeKind::Variant,
                                          {{"a", i32}});
    CHECK(!abi::classify_c_abi(m, variant, abi::MIRABIUse::Return, info));
    return true;
}

// ── A1.1 origin mask summaries ─────────────────────────────────────────────
static bool test_origin_masks() {
    using namespace mir;

    // Mask algebra, dynamic words, out-of-range safety, >64-bit crossing.
    MIROriginMask empty;
    CHECK(empty.empty());
    CHECK(empty.word_count() == 0);
    CHECK(!empty.test(0));
    CHECK(!empty.test(100000));
    empty.clear(999);
    CHECK(empty.empty());
    CHECK(empty.hash() == MIROriginMask().hash());

    MIROriginMask wide = MIROriginMask::for_bit(0);
    wide.set(5);
    wide.set(63);
    wide.set(64);
    wide.set(130);
    wide.set(200);
    CHECK(wide.word_count() == 4);
    CHECK(wide.test(0) && wide.test(5) && wide.test(63));
    CHECK(wide.test(64) && wide.test(130) && wide.test(200));
    CHECK(!wide.test(62));
    CHECK(!wide.test(65));
    CHECK(!wide.test(129));
    CHECK(!wide.test(201));

    MIROriginMask subset = MIROriginMask::for_bit(5);
    subset.set(130);
    CHECK(subset.subset_of(wide));
    CHECK(wide.contains_bits(subset));
    CHECK(!wide.subset_of(subset));
    CHECK(wide.intersects(subset));
    CHECK(!subset.intersects(MIROriginMask::for_bit(62)));

    MIROriginMask unioned = wide;
    unioned.unite(MIROriginMask::for_bit(300));
    CHECK(unioned.test(300));
    CHECK(wide.test(300) == false);
    CHECK(!unioned.equal(wide));

    MIROriginMask intersected = wide;
    intersected.intersect(subset);
    CHECK(intersected.equal(subset));

    MIROriginMask bad_intersection = MIROriginMask::for_bit(130);
    bad_intersection.intersect(MIROriginMask::for_bit(63));
    CHECK(bad_intersection.empty());

    MIROriginMask cleared = wide;
    cleared.clear(0);
    cleared.clear(5);
    cleared.clear(63);
    cleared.clear(64);
    cleared.clear(130);
    cleared.clear(200);
    CHECK(cleared.empty());
    CHECK(cleared.word_count() == 0);
    cleared.clear(1000); // out-of-range clear is harmless
    CHECK(cleared.empty());

    const uint64_t wide_hash = wide.hash();
    CHECK(wide_hash == MIROriginMask::from_words(wide.words()).hash());
    CHECK(wide.hash() != subset.hash());
    std::vector<uint64_t> words_a;
    std::vector<uint64_t> words_b;
    wide.serialize_words(words_a);
    wide.serialize_words(words_b);
    CHECK(words_a == words_b);
    CHECK(words_a == wide.words());

    // Canonical bit numbering and local-root helpers.
    CHECK(MIR_ORIGIN_STATIC_BIT == 0);
    CHECK(MIR_ORIGIN_PARAM_BASE == 1);
    CHECK(origin_param_bit(0) == 1);
    CHECK(origin_param_bit(3) == 4);
    CHECK(origin_local_base(0) == 1);
    CHECK(origin_local_base(2) == 3);
    CHECK(origin_local_bit(2, 0) == 3);
    CHECK(origin_local_bit(2, 4) == 7);
    CHECK(origin_local_bit(63, 1) == 65);

    MIRRegionSignature local_sig;
    local_sig.origin_param_count = 2;
    CHECK(local_sig.is_static_origin_bit(0));
    CHECK(local_sig.is_param_origin_bit(1));
    CHECK(local_sig.is_param_origin_bit(2));
    CHECK(!local_sig.is_param_origin_bit(3));
    CHECK(local_sig.is_local_origin_bit(3));
    CHECK(local_sig.is_local_origin_bit(100));
    CHECK(local_sig.param_index_for_origin_bit(2) == 1);
    CHECK(local_sig.param_index_for_origin_bit(3) == MIR_INVALID_ID);
    CHECK(local_sig.param_origin_bit_mask(1).test(2));
    CHECK(local_sig.local_origin_bit_mask(4).test(7));
    CHECK(local_sig.static_origin_mask().test(MIR_ORIGIN_STATIC_BIT));

    // Legacy make_region_signature path is unchanged (no origin masks).
    MIRRegionSignature legacy = make_region_signature(
        {"a", "b"}, {"a", "b"}, "a", {});
    CHECK(legacy.origin_contract == MIROriginContract::None);
    CHECK(!legacy.has_origin_masks());
    CHECK(legacy.param_origin_masks.empty());
    CHECK(legacy.return_origin_mask.empty());
    CHECK(legacy.has_regions());

    // Inferred union: return mask is the union of listed reference params,
    // and never gains the static bit.
    MIRRegionSignature inferred = make_region_signature(
        {}, {"elided", "elided"}, "elided", {});
    MIRRegionOriginConfig inferred_cfg;
    inferred_cfg.contract = MIROriginContract::InferredUnion;
    inferred_cfg.param_count = 2;
    inferred_cfg.param_carries_borrow = {1, 1};
    inferred_cfg.source_param_indices = {0, 1};
    populate_origin_masks(inferred, inferred_cfg);
    CHECK(inferred.has_origin_masks());
    CHECK(inferred.has_regions());
    CHECK(inferred.origin_contract == MIROriginContract::InferredUnion);
    CHECK(inferred.origin_param_count == 2);
    CHECK(inferred.param_origin_masks.size() == 2);
    CHECK(inferred.param_origin_masks[0].test(origin_param_bit(0)));
    CHECK(inferred.param_origin_masks[1].test(origin_param_bit(1)));
    CHECK(inferred.return_origin_mask.test(origin_param_bit(0)));
    CHECK(inferred.return_origin_mask.test(origin_param_bit(1)));
    CHECK(!inferred.return_origin_mask.test(MIR_ORIGIN_STATIC_BIT));

    // Explicit @from(x): exactly param 0, never widened to param 1/static.
    MIRRegionSignature from_x = make_region_signature(
        {}, {"elided", "elided"}, "elided", {});
    MIRRegionOriginConfig from_cfg;
    from_cfg.contract = MIROriginContract::ExplicitFrom;
    from_cfg.param_count = 2;
    from_cfg.param_carries_borrow = {1, 1};
    from_cfg.source_param_indices = {0};
    from_cfg.includes_static = false;
    populate_origin_masks(from_x, from_cfg);
    CHECK(from_x.origin_contract == MIROriginContract::ExplicitFrom);
    CHECK(from_x.return_origin_mask.test(origin_param_bit(0)));
    CHECK(!from_x.return_origin_mask.test(origin_param_bit(1)));
    CHECK(!from_x.return_origin_mask.test(MIR_ORIGIN_STATIC_BIT));

    // @from(x, static): param 0 plus static bit.
    MIRRegionSignature from_x_static = make_region_signature(
        {}, {"elided", "elided"}, "elided", {});
    from_cfg.includes_static = true;
    populate_origin_masks(from_x_static, from_cfg);
    CHECK(from_x_static.return_origin_mask.test(origin_param_bit(0)));
    CHECK(from_x_static.return_origin_mask.test(MIR_ORIGIN_STATIC_BIT));
    CHECK(!from_x_static.return_origin_mask.test(origin_param_bit(1)));

    // @from(static): static bit only, no parameter origins.
    MIRRegionSignature from_static = make_region_signature(
        {}, {"elided"}, "static", {});
    MIRRegionOriginConfig static_cfg;
    static_cfg.contract = MIROriginContract::ExplicitFrom;
    static_cfg.param_count = 1;
    static_cfg.param_carries_borrow = {1};
    static_cfg.includes_static = true;
    populate_origin_masks(from_static, static_cfg);
    CHECK(from_static.return_origin_mask.equal(MIROriginMask::static_origin()));
    CHECK(from_static.param_origin_masks[0].test(origin_param_bit(0)));

    // ExistingLifetime static return: static bit only.
    MIRRegionSignature legacy_static = make_region_signature(
        {}, {""}, "static", {});
    MIRRegionOriginConfig legacy_cfg;
    legacy_cfg.contract = MIROriginContract::ExistingLifetime;
    legacy_cfg.param_count = 1;
    legacy_cfg.param_carries_borrow = {1};
    populate_origin_masks(legacy_static, legacy_cfg);
    CHECK(legacy_static.origin_contract == MIROriginContract::ExistingLifetime);
    CHECK(legacy_static.return_origin_mask.equal(MIROriginMask::static_origin()));

    MIRRegionOriginConfig legacy_two_cfg;
    legacy_two_cfg.contract = MIROriginContract::ExistingLifetime;
    legacy_two_cfg.param_count = 2;
    legacy_two_cfg.param_carries_borrow = {1, 1};

    // ExistingLifetime explicit regions/outlives/elided/field regions.
    MIRRegionSignature legacy_region = make_region_signature(
        {"a", "b"}, {"a", "b"}, "b", {});
    populate_origin_masks(legacy_region, legacy_two_cfg);
    CHECK(legacy_region.param_origin_masks[0].test(origin_param_bit(0)));
    CHECK(legacy_region.param_origin_masks[1].test(origin_param_bit(1)));
    CHECK(!legacy_region.return_origin_mask.test(origin_param_bit(0)));
    CHECK(legacy_region.return_origin_mask.test(origin_param_bit(1)));

    MIRRegionSignature legacy_outlives = make_region_signature(
        {"a", "b"}, {"a", "b"}, "b", {{"a", "b"}});
    populate_origin_masks(legacy_outlives, legacy_two_cfg);
    CHECK(legacy_outlives.return_origin_mask.test(origin_param_bit(0)));
    CHECK(legacy_outlives.return_origin_mask.test(origin_param_bit(1)));

    MIRRegionSignature legacy_elided = make_region_signature(
        {}, {"elided", "elided"}, "elided", {});
    populate_origin_masks(legacy_elided, legacy_two_cfg);
    CHECK(legacy_elided.return_origin_mask.test(origin_param_bit(0)));
    CHECK(legacy_elided.return_origin_mask.test(origin_param_bit(1)));

    MIRRegionSignature legacy_field = make_region_signature(
        {"a"}, {""}, "a", {});
    legacy_field.param_field_regions.resize(1);
    MIRParamFieldRegion field_region;
    field_region.field_index = 1;
    field_region.field_name = 2;
    field_region.region = 1;
    legacy_field.param_field_regions[0].push_back(field_region);
    MIRRegionOriginConfig field_cfg;
    field_cfg.contract = MIROriginContract::ExistingLifetime;
    field_cfg.param_count = 1;
    field_cfg.param_carries_borrow = {1};
    populate_origin_masks(legacy_field, field_cfg);
    CHECK(legacy_field.param_origin_masks[0].test(origin_param_bit(0)));
    CHECK(legacy_field.return_origin_mask.test(origin_param_bit(0)));

    // Aggregate/by-value param carry flag gives the param its origin bit;
    // non-borrow params stay empty.
    MIRRegionSignature mixed = make_region_signature(
        {}, {"", "elided"}, "elided", {});
    MIRRegionOriginConfig mixed_cfg;
    mixed_cfg.contract = MIROriginContract::InferredUnion;
    mixed_cfg.param_count = 2;
    mixed_cfg.param_carries_borrow = {0, 1};
    mixed_cfg.source_param_indices = {1};
    populate_origin_masks(mixed, mixed_cfg);
    CHECK(mixed.param_origin_masks[0].empty());
    CHECK(mixed.param_origin_masks[1].test(origin_param_bit(1)));
    CHECK(mixed.return_origin_mask.test(origin_param_bit(1)));
    CHECK(!mixed.return_origin_mask.test(origin_param_bit(0)));

    // Deterministic summary hash + origin word serialization.
    const uint64_t hash_a = from_x.summary_hash();
    const uint64_t hash_b = from_x.summary_hash();
    CHECK(hash_a == hash_b);
    MIRRegionSignature from_x_copy = from_x;
    CHECK(from_x_copy.summary_hash() == hash_a);
    CHECK(from_x.summary_hash() != from_x_static.summary_hash());
    CHECK(from_x.serialize_origin_words() == from_x_copy.serialize_origin_words());
    CHECK(from_x.serialize_origin_words() != inferred.serialize_origin_words());

    // Borrow-check return contract: @from(x) returning y is rejected, returning
    // x passes; @from(static) returning a parameter is rejected.
    MIRModule module;
    MIRTypeRecord ir;
    ir.kind = MIRTypeKind::Int;
    ir.flags = TF_SIGNED;
    ir.size = 4;
    ir.alignment = 4;
    const TypeId i32 = module.types.intern(ir);
    MIRTypeRecord rr;
    rr.kind = MIRTypeKind::Reference;
    rr.element = i32;
    rr.size = 8;
    rr.alignment = 8;
    const TypeId ref_t = module.types.intern(rr);
    MIRTypeRecord fr;
    fr.kind = MIRTypeKind::Function;
    fr.element = ref_t;
    fr.size = 8;
    fr.alignment = 8;
    const TypeId ref_fn_t = module.types.intern(fr);
    MIRTypeRecord vr;
    vr.kind = MIRTypeKind::Void;
    const TypeId void_t = module.types.intern(vr);

    auto make_origin_sig = [&](MIROriginContract contract,
                               std::vector<uint8_t> carries,
                               std::vector<uint32_t> sources,
                               bool includes_static) {
        MIRRegionSignature sig = make_region_signature(
            {}, std::vector<std::string_view>(carries.size(), "elided"),
            contract == MIROriginContract::ExplicitFrom && includes_static &&
                    sources.empty() ? "static" : "elided",
            {});
        MIRRegionOriginConfig cfg;
        cfg.contract = contract;
        cfg.param_count = static_cast<uint32_t>(carries.size());
        cfg.param_carries_borrow = std::move(carries);
        cfg.source_param_indices = std::move(sources);
        cfg.includes_static = includes_static;
        populate_origin_masks(sig, cfg);
        return sig;
    };

    {
        // @from(x) returning y (param index 1) must fail.
        MIRFunction fn;
        MIRArena arena;
        fn.function_type = ref_fn_t;
        fn.region_signature = module.add_region_signature(make_origin_sig(
            MIROriginContract::ExplicitFrom, {1, 1}, {0}, false));
        MIRBuilder b(arena, module, fn);
        const BlockId entry = b.create_block();
        fn.entry_block = entry;
        b.set_block(entry);
        const PlaceId py = b.alloc_place(ref_t, MIRStorageClass::Parameter);
        fn.places[py].param_index = 1;
        const ValueId ry = b.load(py, ref_t);
        b.ret(ry);
        const MIRBorrowCheckResult r = check_function_borrows(module, fn);
        bool found_origin = false;
        bool found_life = false;
        for (const auto& d : r.diagnostics) {
            if (d.code != nullptr && std::string(d.code) == "SAFE-ORIGIN-009") {
                found_origin = true;
            }
            if (d.code != nullptr && std::string(d.code) == "SAFE-LIFE-003") {
                found_life = true;
            }
        }
        CHECK(found_origin);
        CHECK(!found_life);
    }
    {
        // @from(x) returning x (param index 0) passes.
        MIRFunction fn;
        MIRArena arena;
        fn.function_type = ref_fn_t;
        fn.region_signature = module.add_region_signature(make_origin_sig(
            MIROriginContract::ExplicitFrom, {1, 1}, {0}, false));
        MIRBuilder b(arena, module, fn);
        const BlockId entry = b.create_block();
        fn.entry_block = entry;
        b.set_block(entry);
        const PlaceId px = b.alloc_place(ref_t, MIRStorageClass::Parameter);
        fn.places[px].param_index = 0;
        const ValueId rx = b.load(px, ref_t);
        b.ret(rx);
        CHECK(check_function_borrows(module, fn).ok());
    }
    {
        // @from(static) returning a parameter must fail the origin contract.
        MIRFunction fn;
        MIRArena arena;
        fn.function_type = ref_fn_t;
        fn.region_signature = module.add_region_signature(make_origin_sig(
            MIROriginContract::ExplicitFrom, {1}, {}, true));
        MIRBuilder b(arena, module, fn);
        const BlockId entry = b.create_block();
        fn.entry_block = entry;
        b.set_block(entry);
        const PlaceId px = b.alloc_place(ref_t, MIRStorageClass::Parameter);
        fn.places[px].param_index = 0;
        const ValueId rx = b.load(px, ref_t);
        b.ret(rx);
        const MIRBorrowCheckResult r = check_function_borrows(module, fn);
        bool found_origin = false;
        for (const auto& d : r.diagnostics) {
            if (d.code != nullptr && std::string(d.code) == "SAFE-ORIGIN-009") {
                found_origin = true;
            }
        }
        CHECK(found_origin);
    }

    // Call-site result-loan mapping: @from(x) narrow keeps only x borrowed,
    // while inferred union keeps both inputs borrowed.
    {
        MIRTypeRecord cfr;
        cfr.kind = MIRTypeKind::Function;
        cfr.element = ref_t;
        cfr.size = 8;
        cfr.alignment = 8;
        const TypeId cftype = module.types.intern(cfr);
        MIRSymbolRecord rec;
        rec.kind = MIRSymbolKind::Function;
        rec.has_body = true;
        rec.type = cftype;
        const SymbolId callee = module.symbols.add(
            rec, "origin_pick", 11, "origin_pick", 11);
        MIRFunction callee_fn;
        callee_fn.function_type = cftype;
        callee_fn.region_signature = module.add_region_signature(make_origin_sig(
            MIROriginContract::ExplicitFrom, {1, 1}, {0}, false));
        module.set_symbol_region_signature(callee, callee_fn.region_signature);
        const ConstantId region = module.constants.add_int(i32, 0);
        MIRTypeRecord pr;
        pr.kind = MIRTypeKind::Pointer;
        pr.element = i32;
        pr.size = 8;
        pr.alignment = 8;
        const TypeId ptr_t = module.types.intern(pr);

        auto build_caller = [&](MIRFunction& fn, MIRArena& arena,
                                bool borrow_unlisted) {
            fn.function_type = void_t;
            MIRBuilder b(arena, module, fn);
            const BlockId entry = b.create_block();
            fn.entry_block = entry;
            b.set_block(entry);
            const PlaceId x = b.alloc_place(i32);
            const PlaceId y = b.alloc_place(i32);
            b.store(x, b.const_int(i32, module.constants.add_int(i32, 1)));
            b.store(y, b.const_int(i32, module.constants.add_int(i32, 2)));
            const ValueId ax = b.address_of(x, ptr_t);
            const ValueId bx = b.borrow(ax, region, ref_t, true);
            const ValueId ay = b.address_of(y, ptr_t);
            const ValueId by = b.borrow(ay, region, ref_t, true);
            MIROperand args[2] = {
                MIROperand::value(bx, ref_t),
                MIROperand::value(by, ref_t),
            };
            const ValueId res = b.call_scalar(callee, ref_t, args, 2);
            if (borrow_unlisted) {
                const ValueId ay2 = b.address_of(y, ptr_t);
                (void) b.borrow(ay2, region, ref_t, true);
            }
            (void) b.load_indirect(res, i32);
            b.ret_void();
        };

        // Need ptr_t defined for the caller construction.
        MIRFunction caller_narrow;
        MIRArena narrow_arena;
        build_caller(caller_narrow, narrow_arena, true);
        CHECK(check_function_borrows(module, caller_narrow).ok());

        // Add a second symbol for the inferred-union case (both params kept).
        MIRSymbolRecord rec2;
        rec2.kind = MIRSymbolKind::Function;
        rec2.has_body = true;
        rec2.type = cftype;
        const SymbolId callee2 = module.symbols.add(
            rec2, "origin_union", 12, "origin_union", 12);
        MIRFunction callee2_fn;
        callee2_fn.function_type = cftype;
        callee2_fn.region_signature = module.add_region_signature(make_origin_sig(
            MIROriginContract::InferredUnion, {1, 1}, {0, 1}, false));
        module.set_symbol_region_signature(callee2, callee2_fn.region_signature);
        // Rebuild caller against callee2 by patching the call symbol is not
        // exposed on MIRBuilder; instead construct a fresh caller body.
        MIRFunction union_caller;
        MIRArena union_arena2;
        union_caller.function_type = void_t;
        {
            MIRBuilder b(union_arena2, module, union_caller);
            const BlockId entry = b.create_block();
            union_caller.entry_block = entry;
            b.set_block(entry);
            const PlaceId x = b.alloc_place(i32);
            const PlaceId y = b.alloc_place(i32);
            b.store(x, b.const_int(i32, module.constants.add_int(i32, 1)));
            b.store(y, b.const_int(i32, module.constants.add_int(i32, 2)));
            const ValueId ax = b.address_of(x, ptr_t);
            const ValueId bx = b.borrow(ax, region, ref_t, true);
            const ValueId ay = b.address_of(y, ptr_t);
            const ValueId by = b.borrow(ay, region, ref_t, true);
            MIROperand args[2] = {
                MIROperand::value(bx, ref_t),
                MIROperand::value(by, ref_t),
            };
            const ValueId res = b.call_scalar(callee2, ref_t, args, 2);
            const ValueId ay2 = b.address_of(y, ptr_t);
            (void) b.borrow(ay2, region, ref_t, true);
            (void) b.load_indirect(res, i32);
            b.ret_void();
        }
        const MIRBorrowCheckResult union_result =
            check_function_borrows(module, union_caller);
        bool conflict = false;
        for (const auto& d : union_result.diagnostics) {
            if (d.code != nullptr &&
                std::string(d.code) == "SAFE-BORROW-001") {
                conflict = true;
            }
        }
        CHECK(conflict);
    }

    (void)local_sig;
    return true;
}

// ── A1.27 wrapper escape summary ───────────────────────────────────────────
static bool test_wrapper_summary() {
    using namespace mir;

    MIRRegionSignature plain = make_region_signature(
        {}, {"elided", "elided"}, "", {});
    CHECK(!plain.trusted_wrapper);
    CHECK(plain.wrapper_param_escape.empty());
    CHECK(!plain.has_wrapper_summary());
    CHECK(!plain.param_is_noescape(0));
    CHECK(plain.serialize_wrapper_summary().empty());

    MIRRegionSignature wrapped = plain;
    wrapped.trusted_wrapper = true;
    wrapped.wrapper_param_escape = {
        static_cast<uint8_t>(MIRParamEscape::ReturnsScope),
        static_cast<uint8_t>(MIRParamEscape::NoEscape),
    };
    CHECK(wrapped.has_wrapper_summary());
    CHECK(wrapped.param_is_noescape(0));
    CHECK(wrapped.param_is_noescape(1));
    CHECK(!wrapped.param_is_noescape(2));
    CHECK(wrapped.has_regions());
    // The new fields are additive; origin-word bytes stay identical.
    CHECK(wrapped.serialize_origin_words() == plain.serialize_origin_words());
    CHECK(wrapped.summary_hash() != plain.summary_hash());
    CHECK(wrapped.serialize_wrapper_summary() !=
          plain.serialize_wrapper_summary());
    CHECK(wrapped.serialize_wrapper_summary().size() >= 4);

    MIRRegionSignature wrapped_copy = wrapped;
    CHECK(wrapped_copy.summary_hash() == wrapped.summary_hash());
    CHECK(wrapped_copy.serialize_wrapper_summary() ==
          wrapped.serialize_wrapper_summary());
    wrapped_copy.wrapper_param_escape[1] =
        static_cast<uint8_t>(MIRParamEscape::Unspecified);
    CHECK(wrapped_copy.summary_hash() != wrapped.summary_hash());
    CHECK(wrapped_copy.serialize_wrapper_summary() !=
          wrapped.serialize_wrapper_summary());

    // Call-site behavior: an unannotated multi-reference void callee keeps the
    // conservative escape mark; a summary with @noescape removes it so the
    // borrow conflict is observed; a @returns_scope parameter not selected by
    // result mapping stays conservative.
    auto has_borrow_conflict = [&](bool with_summary, uint8_t p0, uint8_t p1,
                                   bool new_borrow_x) -> bool {
        MIRModule module;
        MIRTypeRecord ir;
        ir.kind = MIRTypeKind::Int;
        ir.flags = TF_SIGNED;
        ir.size = 4;
        ir.alignment = 4;
        const TypeId i32 = module.types.intern(ir);
        MIRTypeRecord pr;
        pr.kind = MIRTypeKind::Pointer;
        pr.element = i32;
        pr.size = 8;
        pr.alignment = 8;
        const TypeId ptr_t = module.types.intern(pr);
        MIRTypeRecord rr;
        rr.kind = MIRTypeKind::Reference;
        rr.element = i32;
        rr.size = 8;
        rr.alignment = 8;
        const TypeId ref_t = module.types.intern(rr);
        MIRTypeRecord vr;
        vr.kind = MIRTypeKind::Void;
        const TypeId void_t = module.types.intern(vr);
        MIRTypeRecord ftr;
        ftr.kind = MIRTypeKind::Function;
        ftr.element = void_t;
        ftr.size = 8;
        ftr.alignment = 8;
        const TypeId ftype = module.types.intern(ftr);

        MIRSymbolRecord rec;
        rec.kind = MIRSymbolKind::Function;
        rec.has_body = true;
        rec.type = ftype;
        const SymbolId callee = module.symbols.add(
            rec, "wrapper_callee", 14, "wrapper_callee", 14);
        MIRRegionSignature callee_sig = make_region_signature(
            {}, {"elided", "elided"}, "", {});
        if (with_summary) {
            callee_sig.trusted_wrapper = true;
            callee_sig.wrapper_param_escape = {p0, p1};
        }
        module.set_symbol_region_signature(
            callee, module.add_region_signature(std::move(callee_sig)));

        MIRFunction caller;
        MIRArena arena;
        caller.function_type = void_t;
        MIRBuilder b(arena, module, caller);
        const BlockId entry = b.create_block();
        caller.entry_block = entry;
        b.set_block(entry);
        const PlaceId x = b.alloc_place(i32);
        const PlaceId y = b.alloc_place(i32);
        b.store(x, b.const_int(i32, module.constants.add_int(i32, 1)));
        b.store(y, b.const_int(i32, module.constants.add_int(i32, 2)));
        const ConstantId region = module.constants.add_int(i32, 0);
        const ValueId ax = b.address_of(x, ptr_t);
        const ValueId bx = b.borrow(ax, region, ref_t, true);
        const ValueId ay = b.address_of(y, ptr_t);
        const ValueId by = b.borrow(ay, region, ref_t, true);
        MIROperand args[2] = {
            MIROperand::value(bx, ref_t),
            MIROperand::value(by, ref_t),
        };
        (void) b.call_scalar(callee, void_t, args, 2);
        const PlaceId target = new_borrow_x ? x : y;
        const ValueId at = b.address_of(target, ptr_t);
        const ValueId fresh = b.borrow(at, region, ref_t, true);
        // Store the earlier borrow values after the fresh borrow so their
        // loans are live across it.
        const PlaceId keep_x = b.alloc_place(ref_t);
        const PlaceId keep_y = b.alloc_place(ref_t);
        b.store(keep_x, bx);
        b.store(keep_y, by);
        const PlaceId keep_fresh = b.alloc_place(ref_t);
        b.store(keep_fresh, fresh);
        b.ret_void();
        const MIRBorrowCheckResult r =
            check_function_borrows(module, caller);
        for (const auto& d : r.diagnostics) {
            if (d.code != nullptr &&
                std::string(d.code) == "SAFE-BORROW-001") {
                return true;
            }
        }
        return false;
    };

    // Unannotated: both argument loans are conservatively escaped.
    CHECK(!has_borrow_conflict(false, 0, 0, true));
    CHECK(!has_borrow_conflict(false, 0, 0, false));
    // @noescape on both parameters: neither loan escapes, so both fresh
    // mutable borrows conflict with the still-live argument loans.
    CHECK(has_borrow_conflict(true,
        static_cast<uint8_t>(MIRParamEscape::NoEscape),
        static_cast<uint8_t>(MIRParamEscape::NoEscape), true));
    CHECK(has_borrow_conflict(true,
        static_cast<uint8_t>(MIRParamEscape::NoEscape),
        static_cast<uint8_t>(MIRParamEscape::NoEscape), false));
    // @returns_scope on param 1 is conservative when the void call result did
    // not map it: param 0 (@noescape) conflicts, param 1 keeps the escape mark.
    CHECK(has_borrow_conflict(true,
        static_cast<uint8_t>(MIRParamEscape::NoEscape),
        static_cast<uint8_t>(MIRParamEscape::ReturnsScope), true));
    CHECK(!has_borrow_conflict(true,
        static_cast<uint8_t>(MIRParamEscape::NoEscape),
        static_cast<uint8_t>(MIRParamEscape::ReturnsScope), false));
    return true;
}

static bool test_parallel_loop_metadata() {
    MIRFunction fn;
    CHECK(fn.parallel_loops.empty());
    MIRParallelLoop pl;
    pl.header = 1;
    pl.latch = 2;
    pl.kind = MIRLoopExec::ParSimd;
    pl.checkfree_bulk = true;
    fn.parallel_loops.push_back(pl);
    CHECK(fn.parallel_loops.size() == 1);
    CHECK(fn.parallel_loops[0].latch == 2);
    CHECK(fn.parallel_loops[0].kind == MIRLoopExec::ParSimd);
    CHECK(fn.parallel_loops[0].checkfree_bulk);
    fn.clear();
    CHECK(fn.parallel_loops.empty());
    return true;
}

int main() {
    bool ok = true;
    ok &= test_arena();
    ok &= test_key_map();
    ok &= test_instruction_encoding();
    ok &= test_table_thread_safety();
    ok &= test_function_build_dump();
    ok &= test_builder();
    ok &= test_emitter();
    ok &= test_construct_dest_alias_place();
    ok &= test_interpreter_roundtrip();
    ok &= test_move_paths();
    ok &= test_move_check();
    ok &= test_linear_check();
    ok &= test_region_signature();
    ok &= test_origin_masks();
    ok &= test_wrapper_summary();
    ok &= test_borrow_opcodes();
    ok &= test_borrow_check();
    ok &= test_control_flow_emitter();
    ok &= test_type_names();
    ok &= test_aggregate_layout();
    ok &= test_c_abi_classifier();
    ok &= test_aggregate_plan();
    ok &= test_function_facts();
    ok &= test_value_facts();
    ok &= test_traversal_helpers();
    ok &= test_decl_printer();
    ok &= test_const_expr_printer();
    ok &= test_decl_list_printer();
    ok &= test_vtable_def_printer();
    ok &= test_parallel_loop_metadata();
    if (run_mir_range_tests(g_checks) != 0) ok = false;
    if (run_mir_check_tests(g_checks) != 0) ok = false;
    if (run_mir_alias_tests(g_checks) != 0) ok = false;
    if (run_mir_layout_facts_tests(g_checks) != 0) ok = false;
    if (!ok) {
        std::cerr << "mir_tests: FAILED\n";
        return 1;
    }
    std::cout << "mir_tests: OK (" << g_checks << " checks)\n";
    return 0;
}
