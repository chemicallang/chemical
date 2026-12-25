// Copyright (c) Chemical Language Foundation 2025.
//
// Range/difference-constraint analysis unit tests (A1.3). Invoked from
// mir_tests.cpp's main via run_mir_range_tests(g_checks).

#include "compiler/mir/MIR.h"
#include "compiler/mir/MIRBuilder.h"
#include "compiler/mir/MIRFacts.h"
#include "compiler/mir/MIRRangeAnalysis.h"

#include <chrono>
#include <cstring>
#include <cstdint>
#include <iostream>

using namespace mir;

namespace {

int g_range_checks = 0;

#define CHECK(x)                                                              \
    do {                                                                      \
        ++g_range_checks;                                                     \
        if (!(x)) {                                                           \
            std::cerr << "RANGE FAILED: " << #x << " (" << __FILE__ << ":"    \
                      << __LINE__ << ")\n";                                   \
            return false;                                                     \
        }                                                                     \
    } while (0)

static uint64_t i64_bits_helper(int64_t v) {
    uint64_t bits = 0;
    std::memcpy(&bits, &v, sizeof(bits));
    return bits;
}
static int64_t i64_helper(uint64_t bits) {
    int64_t v = 0;
    std::memcpy(&v, &bits, sizeof(v));
    return v;
}

struct RangeEnv {
    MIRModule module;
    TypeId void_t, i8, u8, i16, u16, i32, u32, i64, u64, bool_t;
    TypeId ptr_i32, ref_i32, ptr_u8, ref_i32_mut;

    TypeId make_int(bool is_unsigned, uint32_t bits) {
        MIRTypeRecord r;
        r.kind = MIRTypeKind::Int;
        r.flags = static_cast<uint8_t>(is_unsigned ? 0 : TF_SIGNED);
        r.size = bits / 8;
        r.alignment = r.size;
        r.decl = is_unsigned ? 1u : 0u;
        r.element = bits;
        return module.types.intern(r);
    }

    TypeId make_pointer(MIRTypeKind kind, TypeId elem, bool mut) {
        MIRTypeRecord r;
        r.kind = kind;
        r.flags = static_cast<uint8_t>(mut ? TF_MUTABLE : 0);
        r.size = 8;
        r.alignment = 8;
        r.element = elem;
        return module.types.intern(r);
    }

    TypeId function_type(TypeId ret, std::initializer_list<TypeId> params) {
        MIRTypeRecord r;
        r.kind = MIRTypeKind::Function;
        r.element = ret;
        r.size = 8;
        r.alignment = 8;
        if (params.size() > 0) {
            std::vector<TypeId> v(params);
            r.data_offset = module.types.append_data(v.data(),
                                                     static_cast<uint32_t>(v.size()));
            r.data_count = static_cast<uint32_t>(v.size());
        }
        return module.types.intern(r);
    }

    RangeEnv() {
        MIRTypeRecord vr;
        vr.kind = MIRTypeKind::Void;
        vr.size = 0;
        vr.alignment = 1;
        void_t = module.types.intern(vr);
        i8 = make_int(false, 8);
        u8 = make_int(true, 8);
        i16 = make_int(false, 16);
        u16 = make_int(true, 16);
        i32 = make_int(false, 32);
        u32 = make_int(true, 32);
        i64 = make_int(false, 64);
        u64 = make_int(true, 64);
        MIRTypeRecord br;
        br.kind = MIRTypeKind::Bool;
        br.size = 1;
        br.alignment = 1;
        bool_t = module.types.intern(br);
        ptr_i32 = make_pointer(MIRTypeKind::Pointer, i32, true);
        ref_i32 = make_pointer(MIRTypeKind::Reference, i32, false);
        ref_i32_mut = make_pointer(MIRTypeKind::Reference, i32, true);
        ptr_u8 = make_pointer(MIRTypeKind::Pointer, u8, true);
    }

    ConstantId binop(MIRBinaryOp op) {
        return module.constants.add_int(MIR_INVALID_ID, static_cast<uint64_t>(op));
    }
};


// ── constants, arithmetic, width boundaries, overflow ──────────────────────

static bool test_constants_and_arithmetic(RangeEnv& env) {
    MIRArena arena;
    MIRFunction fn;
    fn.function_type = env.function_type(env.i32, {env.i32, env.i32});
    MIRBuilder b(arena, env.module, fn);
    const BlockId entry = b.create_block();
    fn.entry_block = entry;
    b.set_block(entry);
    const ValueId px = b.param(env.i32);
    const ValueId py = b.param(env.i32);
    const ValueId c10 = b.const_int(env.i32, env.module.constants.add_int(env.i32, 10));
    const ValueId c3 = b.const_int(env.i32, env.module.constants.add_int(env.i32, 3));
    const ValueId c5 = b.const_int(env.i32, env.module.constants.add_int(env.i32, 5));
    const ValueId c2 = b.const_int(env.i32, env.module.constants.add_int(env.i32, 2));
    const ValueId add = b.binary(c10, c3, env.binop(MIRBinaryOp::Add), env.i32);
    const ValueId sub = b.binary(c10, c3, env.binop(MIRBinaryOp::Sub), env.i32);
    const ValueId mul = b.binary(c10, c5, env.binop(MIRBinaryOp::Mul), env.i32);
    const ValueId div = b.binary(c10, c3, env.binop(MIRBinaryOp::Div), env.i32);
    const ValueId rem = b.binary(c10, c3, env.binop(MIRBinaryOp::Rem), env.i32);
    const ValueId shl = b.binary(c5, c2, env.binop(MIRBinaryOp::Shl), env.i32);
    const ValueId shr = b.binary(add, c2, env.binop(MIRBinaryOp::Shr), env.i32);
    const ValueId neg = b.unary(c5, env.module.constants.add_int(
                                         MIR_INVALID_ID,
                                         static_cast<uint64_t>(MIRUnaryOp::Neg)),
                                env.i32);
    const ValueId add_x_c = b.binary(px, c3, env.binop(MIRBinaryOp::Add), env.i32);
    const uint32_t nop = b.emit(MIROpcode::Nop, MIR_NULL,
                                static_cast<const MIROperand*>(nullptr), 0);
    b.ret_void();
    CHECK(b.ok());

    MIRRangeFacts facts;
    compute_range_facts(env.module, fn, facts);
    CHECK(facts.computed && !facts.bailed_out);

    int64_t iv = 0;
    CHECK(facts.known_int_value(c10, iv) && iv == 10);
    CHECK(facts.known_int_value(add, iv) && iv == 13);
    CHECK(facts.known_int_value(sub, iv) && iv == 7);
    CHECK(facts.known_int_value(mul, iv) && iv == 50);
    CHECK(facts.known_int_value(div, iv) && iv == 3);
    CHECK(facts.known_int_value(rem, iv) && iv == 1);
    CHECK(facts.known_int_value(shl, iv) && iv == 20);
    CHECK(facts.known_int_value(shr, iv) && iv == 3);
    CHECK(facts.known_int_value(neg, iv) && iv == -5);
    CHECK(facts.proves_no_overflow_at(env.module, fn, b.function().values[add].def_inst));
    CHECK(facts.add_would_not_overflow_at(env.module, fn,
                                          fn.values[add].def_inst));
    CHECK(facts.mul_would_not_overflow_at(env.module, fn,
                                          fn.values[mul].def_inst));
    // x + 3 with an unknown i32 x may overflow.
    CHECK(!facts.add_would_not_overflow_at(env.module, fn,
                                           fn.values[add_x_c].def_inst));
    MIRIntRange xc;
    CHECK(facts.range_of(add_x_c, xc));
    CHECK(xc.is_full());
    // Signed/unsigned width boundaries.
    MIRIntRange u8r;
    MIRIntRange i8r;
    CHECK(facts.range_of(px, xc));
    CHECK(xc.is_full() && xc.bits == 32 && !xc.is_unsigned);
    // Param facts are flow-stable; queries before/at use are valid.
    CHECK(facts.facts_valid_at(nop));
    (void) u8r;
    (void) i8r;
    (void) py;
    return true;
}

// ── helper to build simple branch functions ────────────────────────────────

static ValueId emit_const_int(MIRBuilder& b, RangeEnv& env, TypeId t, uint64_t v) {
    return b.const_int(t, env.module.constants.add_int(t, v));
}

static uint32_t emit_nop(MIRBuilder& b) {
    return b.emit(MIROpcode::Nop, MIR_NULL,
                  static_cast<const MIROperand*>(nullptr), 0);
}

// ── comparisons/guards refine both edges ───────────────────────────────────

static bool test_guards_both_edges(RangeEnv& env) {
    MIRArena arena;
    MIRFunction fn;
    fn.function_type = env.function_type(env.i32, {env.i32, env.i32});
    MIRBuilder b(arena, env.module, fn);
    const BlockId entry = b.create_block();
    const BlockId then_b = b.create_block();
    const BlockId else_b = b.create_block();
    const BlockId join = b.create_block();
    fn.entry_block = entry;

    b.set_block(entry);
    const ValueId x = b.param(env.i32);
    const ValueId y = b.param(env.i32);
    const ValueId cmp_lt = b.compare(x, y, env.binop(MIRBinaryOp::Lt), env.bool_t);
    b.cond_br(cmp_lt, then_b, else_b);

    b.set_block(then_b);
    const uint32_t then_nop = emit_nop(b);
    b.br(join);

    b.set_block(else_b);
    const uint32_t else_nop = emit_nop(b);
    b.br(join);

    b.set_block(join);
    const uint32_t join_nop = emit_nop(b);
    b.ret_void();
    CHECK(b.ok());

    MIRRangeFacts facts;
    compute_range_facts(env.module, fn, facts);
    CHECK(facts.computed && !facts.bailed_out);
    // then edge: x < y
    CHECK(facts.relation_holds_at(env.module, fn, then_nop, x, y, MIRBinaryOp::Lt));
    CHECK(facts.relation_holds_at(env.module, fn, then_nop, x, y, MIRBinaryOp::Le));
    CHECK(!facts.relation_holds_at(env.module, fn, then_nop, y, x, MIRBinaryOp::Lt));
    // else edge: !(x < y) == x >= y == y <= x
    CHECK(facts.relation_holds_at(env.module, fn, else_nop, x, y, MIRBinaryOp::Ge));
    CHECK(facts.relation_holds_at(env.module, fn, else_nop, y, x, MIRBinaryOp::Le));
    CHECK(!facts.relation_holds_at(env.module, fn, else_nop, x, y, MIRBinaryOp::Lt));
    // not dominated at join
    CHECK(!facts.relation_holds_at(env.module, fn, join_nop, x, y, MIRBinaryOp::Lt));
    // pre-branch entry is unconstrained
    CHECK(!facts.relation_holds_at(env.module, fn, fn.values[cmp_lt].def_inst, x, y,
                                   MIRBinaryOp::Lt));

    // x < 5 / x >= 5 both edges refine ranges.
    MIRArena arena2;
    MIRFunction fn2;
    fn2.function_type = env.function_type(env.i32, {env.i32});
    MIRBuilder b2(arena2, env.module, fn2);
    const BlockId e2 = b2.create_block();
    const BlockId t2 = b2.create_block();
    const BlockId f2 = b2.create_block();
    const BlockId j2 = b2.create_block();
    fn2.entry_block = e2;
    b2.set_block(e2);
    const ValueId x2 = b2.param(env.i32);
    const ValueId c5 = emit_const_int(b2, env, env.i32, 5);
    const ValueId cmp2 = b2.compare(x2, c5, env.binop(MIRBinaryOp::Lt), env.bool_t);
    b2.cond_br(cmp2, t2, f2);
    b2.set_block(t2);
    const uint32_t t2_nop = emit_nop(b2);
    b2.br(j2);
    b2.set_block(f2);
    const uint32_t f2_nop = emit_nop(b2);
    b2.br(j2);
    b2.set_block(j2);
    b2.ret_void();
    CHECK(b2.ok());
    MIRRangeFacts facts2;
    compute_range_facts(env.module, fn2, facts2);
    MIRIntRange rt, rf;
    CHECK(facts2.range_of_at(env.module, fn2, t2_nop, x2, rt));
    CHECK(rt.is_interval() && rt.is_unsigned == false);
    CHECK(rt.lo_bits == i64_bits_helper(INT32_MIN));
    CHECK(rt.hi_bits == i64_bits_helper(4));
    CHECK(facts2.range_of_at(env.module, fn2, f2_nop, x2, rf));
    CHECK(rf.lo_bits == i64_bits_helper(5));
    CHECK(rf.hi_bits == i64_bits_helper(INT32_MAX));
    // equality guard x == 5
    MIRArena arena3;
    MIRFunction fn3;
    fn3.function_type = env.function_type(env.i32, {env.i32});
    MIRBuilder b3(arena3, env.module, fn3);
    const BlockId e3 = b3.create_block();
    const BlockId t3 = b3.create_block();
    const BlockId f3 = b3.create_block();
    const BlockId j3 = b3.create_block();
    fn3.entry_block = e3;
    b3.set_block(e3);
    const ValueId x3 = b3.param(env.i32);
    const ValueId c5b = emit_const_int(b3, env, env.i32, 5);
    const ValueId cmp3 = b3.compare(x3, c5b, env.binop(MIRBinaryOp::Eq), env.bool_t);
    b3.cond_br(cmp3, t3, f3);
    b3.set_block(t3);
    const uint32_t t3_nop = emit_nop(b3);
    b3.br(j3);
    b3.set_block(f3);
    const uint32_t f3_nop = emit_nop(b3);
    b3.br(j3);
    b3.set_block(j3);
    b3.ret_void();
    CHECK(b3.ok());
    MIRRangeFacts facts3;
    compute_range_facts(env.module, fn3, facts3);
    MIRIntRange r3t;
    CHECK(facts3.range_of_at(env.module, fn3, t3_nop, x3, r3t));
    int64_t r3v = 0;
    CHECK(r3t.is_constant() && r3t.constant_i64(r3v) && r3v == 5);
    CHECK(facts3.relation_holds_at(env.module, fn3, t3_nop, x3, c5b, MIRBinaryOp::Eq));
    // false edge of x == 5: x != 5; exclude endpoint (range 5 is interior so
    // the interval stays full, but relation_holds_at Ne is not claimed from an
    // interior hole -- only the guard's endpoint exclusion is required here).
    MIRIntRange r3f;
    CHECK(facts3.range_of_at(env.module, fn3, f3_nop, x3, r3f));
    CHECK(r3f.is_interval());
    // x != 0 true edge proves nonzero
    MIRArena arena4;
    MIRFunction fn4;
    fn4.function_type = env.function_type(env.i32, {env.i32});
    MIRBuilder b4(arena4, env.module, fn4);
    const BlockId e4 = b4.create_block();
    const BlockId t4 = b4.create_block();
    const BlockId f4 = b4.create_block();
    const BlockId j4 = b4.create_block();
    fn4.entry_block = e4;
    b4.set_block(e4);
    const ValueId x4 = b4.param(env.i32);
    const ValueId z4 = emit_const_int(b4, env, env.i32, 0);
    const ValueId cmp4 = b4.compare(x4, z4, env.binop(MIRBinaryOp::Ne), env.bool_t);
    b4.cond_br(cmp4, t4, f4);
    b4.set_block(t4);
    const uint32_t t4_nop = emit_nop(b4);
    b4.br(j4);
    b4.set_block(f4);
    const uint32_t f4_nop = emit_nop(b4);
    b4.br(j4);
    b4.set_block(j4);
    b4.ret_void();
    CHECK(b4.ok());
    MIRRangeFacts facts4;
    compute_range_facts(env.module, fn4, facts4);
    CHECK(facts4.proves_nonzero_at(env.module, fn4, t4_nop, x4));
    MIRIntRange r4f;
    CHECK(facts4.range_of_at(env.module, fn4, f4_nop, x4, r4f));
    int64_t r4v = 0;
    CHECK(r4f.is_constant() && r4f.constant_i64(r4v) && r4v == 0);
    return true;
}

// ── difference constraints with x + c ──────────────────────────────────────

static bool test_difference_constraints(RangeEnv& env) {
    MIRArena arena;
    MIRFunction fn;
    fn.function_type = env.function_type(env.void_t, {env.u64, env.u64});
    MIRBuilder b(arena, env.module, fn);
    const BlockId entry = b.create_block();
    const BlockId small_b = b.create_block();
    const BlockId small_join = b.create_block();
    const BlockId body_b = b.create_block();
    const BlockId exit_b = b.create_block();
    fn.entry_block = entry;

    b.set_block(entry);
    const ValueId x = b.param(env.u64);
    const ValueId len = b.param(env.u64);
    const ValueId max1000 = emit_const_int(b, env, env.u64, 1000);
    const ValueId cmp_small = b.compare(x, max1000, env.binop(MIRBinaryOp::Le), env.bool_t);
    b.cond_br(cmp_small, small_b, small_join);

    b.set_block(small_b);
    const ValueId c3 = emit_const_int(b, env, env.u64, 3);
    const ValueId t = b.binary(x, c3, env.binop(MIRBinaryOp::Add), env.u64);
    const ValueId cmp_b = b.compare(t, len, env.binop(MIRBinaryOp::Le), env.bool_t);
    b.cond_br(cmp_b, body_b, exit_b);

    b.set_block(body_b);
    const uint32_t body_nop = emit_nop(b);
    b.br(exit_b);

    b.set_block(exit_b);
    b.br(small_join); // unreachable edge? exit reached from both branches
    b.set_block(small_join);
    b.ret_void();
    CHECK(b.ok());

    MIRRangeFacts facts;
    compute_range_facts(env.module, fn, facts);
    CHECK(facts.computed && !facts.bailed_out);
    // x <= 1000 -> x + 3 no overflow; t <= len -> x < len and relation t-x==3.
    CHECK(facts.add_would_not_overflow_at(env.module, fn, fn.values[t].def_inst));
    CHECK(facts.relation_holds_at(env.module, fn, body_nop, t, len, MIRBinaryOp::Le));
    CHECK(facts.relation_holds_at(env.module, fn, body_nop, x, len, MIRBinaryOp::Lt));
    CHECK(facts.proves_in_bounds_at(env.module, fn, body_nop, x, len));
    CHECK(facts.relation_holds_at(env.module, fn, body_nop, x, t, MIRBinaryOp::Le));
    // len - x >= 3: x + 3 <= len implies x <= len - 3
    // (check via prove x < len and not proving x > len)
    CHECK(!facts.relation_holds_at(env.module, fn, body_nop, len, x, MIRBinaryOp::Lt));
    // before the guard (at the compare instruction) the relation is not known
    CHECK(!facts.proves_in_bounds_at(env.module, fn, fn.values[cmp_small].def_inst, x, len));

    // Simple unsigned guard index < len proves bounds; <= does not.
    MIRArena arena2;
    MIRFunction fn2;
    fn2.function_type = env.function_type(env.void_t, {env.u64, env.u64});
    MIRBuilder b2(arena2, env.module, fn2);
    const BlockId e2 = b2.create_block();
    const BlockId tb = b2.create_block();
    const BlockId eb = b2.create_block();
    const BlockId jb = b2.create_block();
    fn2.entry_block = e2;
    b2.set_block(e2);
    const ValueId idx = b2.param(env.u64);
    const ValueId len2 = b2.param(env.u64);
    const ValueId lt = b2.compare(idx, len2, env.binop(MIRBinaryOp::Lt), env.bool_t);
    b2.cond_br(lt, tb, eb);
    b2.set_block(tb);
    const uint32_t tb_nop = emit_nop(b2);
    b2.br(jb);
    b2.set_block(eb);
    const uint32_t eb_nop = emit_nop(b2);
    b2.br(jb);
    b2.set_block(jb);
    const uint32_t jb_nop = emit_nop(b2);
    b2.ret_void();
    CHECK(b2.ok());
    MIRRangeFacts facts2;
    compute_range_facts(env.module, fn2, facts2);
    CHECK(facts2.proves_in_bounds_at(env.module, fn2, tb_nop, idx, len2));
    CHECK(!facts2.proves_in_bounds_at(env.module, fn2, eb_nop, idx, len2));
    CHECK(!facts2.proves_in_bounds_at(env.module, fn2, jb_nop, idx, len2));
    CHECK(!facts2.proves_in_bounds_at(env.module, fn2, fn2.values[lt].def_inst, idx, len2));

    // index <= len does not prove in-bounds (index can equal len).
    MIRArena arena3;
    MIRFunction fn3;
    fn3.function_type = env.function_type(env.void_t, {env.u64, env.u64});
    MIRBuilder b3(arena3, env.module, fn3);
    const BlockId e3 = b3.create_block();
    const BlockId t3 = b3.create_block();
    const BlockId f3 = b3.create_block();
    const BlockId j3 = b3.create_block();
    fn3.entry_block = e3;
    b3.set_block(e3);
    const ValueId idx3 = b3.param(env.u64);
    const ValueId len3 = b3.param(env.u64);
    const ValueId le = b3.compare(idx3, len3, env.binop(MIRBinaryOp::Le), env.bool_t);
    b3.cond_br(le, t3, f3);
    b3.set_block(t3);
    const uint32_t t3_nop = emit_nop(b3);
    b3.br(j3);
    b3.set_block(f3);
    b3.br(j3);
    b3.set_block(j3);
    b3.ret_void();
    CHECK(b3.ok());
    MIRRangeFacts facts3;
    compute_range_facts(env.module, fn3, facts3);
    CHECK(!facts3.proves_in_bounds_at(env.module, fn3, t3_nop, idx3, len3));
    CHECK(facts3.relation_holds_at(env.module, fn3, t3_nop, idx3, len3, MIRBinaryOp::Le));
    return true;
}

// ── nonzero / nonnull / alignment ──────────────────────────────────────────

static bool test_nonnull_nonzero_alignment(RangeEnv& env) {
    MIRArena arena;
    MIRFunction fn;
    fn.function_type = env.function_type(env.void_t, {env.ref_i32, env.ptr_i32});
    MIRBuilder b(arena, env.module, fn);
    const BlockId entry = b.create_block();
    const BlockId nonnull_b = b.create_block();
    const BlockId null_b = b.create_block();
    const BlockId join = b.create_block();
    fn.entry_block = entry;

    b.set_block(entry);
    const ValueId refp = b.param(env.ref_i32);
    const ValueId rawp = b.param(env.ptr_i32);
    const PlaceId local = b.alloc_place(env.i32);
    const ValueId local_ptr = b.address_of(local, env.ptr_i32);
    const ValueId nullv = b.const_null(env.ptr_i32,
                                       env.module.constants.add_null(env.ptr_i32));
    const ValueId cmp = b.compare(rawp, nullv, env.binop(MIRBinaryOp::Eq), env.bool_t);
    b.cond_br(cmp, null_b, nonnull_b);

    b.set_block(nonnull_b);
    const uint32_t nonnull_nop = emit_nop(b);
    b.br(join);

    b.set_block(null_b);
    const uint32_t null_nop = emit_nop(b);
    b.br(join);

    b.set_block(join);
    const uint32_t join_nop = emit_nop(b);
    b.ret_void();
    CHECK(b.ok());
    (void) join_nop;

    MIRRangeFacts facts;
    compute_range_facts(env.module, fn, facts);
    CHECK(facts.computed);
    CHECK(facts.proves_nonnull(refp));
    CHECK(facts.proves_nonzero(refp));
    CHECK(!facts.proves_nonnull(rawp));
    CHECK(!facts.proves_nonzero(rawp));
    CHECK(facts.proves_nonnull(local_ptr));
    CHECK(facts.proves_nonzero(local_ptr));
    CHECK(facts.proves_aligned(local_ptr, 4));
    CHECK(facts.proves_aligned(local_ptr, 2));
    CHECK(!facts.proves_aligned(local_ptr, 8));
    CHECK(!facts.proves_aligned(local_ptr, 3)); // not a power of two
    // rawp == null true edge -> null (not nonnull); false edge -> nonnull.
    CHECK(!facts.proves_nonnull_at(env.module, fn, null_nop, rawp));
    CHECK(facts.proves_nonnull_at(env.module, fn, nonnull_nop, rawp));
    CHECK(facts.proves_nonzero_at(env.module, fn, nonnull_nop, rawp));
    // at join: path1 nonnull, path2 null => neither proven
    CHECK(!facts.proves_nonnull_at(env.module, fn, join_nop, rawp));
    CHECK(!facts.proves_nonnull_at(env.module, fn, fn.values[cmp].def_inst, rawp));

    // Integer | 1 proves nonzero.
    MIRArena arena2;
    MIRFunction fn2;
    fn2.function_type = env.function_type(env.u32, {env.u32});
    MIRBuilder b2(arena2, env.module, fn2);
    const BlockId e2 = b2.create_block();
    fn2.entry_block = e2;
    b2.set_block(e2);
    const ValueId x = b2.param(env.u32);
    const ValueId one = emit_const_int(b2, env, env.u32, 1);
    const ValueId xp = b2.binary(x, one, env.binop(MIRBinaryOp::BitOr), env.u32);
    const ValueId zero = emit_const_int(b2, env, env.u32, 0);
    const uint32_t end_nop = emit_nop(b2);
    (void) zero;
    b2.ret(xp);
    CHECK(b2.ok());
    MIRRangeFacts facts2;
    compute_range_facts(env.module, fn2, facts2);
    CHECK(facts2.proves_nonzero(xp));
    MIRIntRange xr;
    CHECK(facts2.range_of(xp, xr));
    CHECK(xr.lo_bits >= 1);
    CHECK(facts2.proves_nonzero_at(env.module, fn2, end_nop, xp));

    // Allocation address alignments: i64 place is 8-aligned; struct field too.
    MIRArena arena3;
    MIRFunction fn3;
    fn3.function_type = env.function_type(env.void_t, {});
    MIRBuilder b3(arena3, env.module, fn3);
    const BlockId e3 = b3.create_block();
    fn3.entry_block = e3;
    b3.set_block(e3);
    const PlaceId p64 = b3.alloc_place(env.i64);
    const ValueId ptr64 = b3.address_of(p64, env.ptr_i32);
    b3.ret_void();
    CHECK(b3.ok());
    MIRRangeFacts facts3;
    compute_range_facts(env.module, fn3, facts3);
    CHECK(facts3.proves_aligned(ptr64, 8));
    CHECK(facts3.proves_aligned(ptr64, 4));
    CHECK(!facts3.proves_aligned(ptr64, 16));
    return true;
}

// ── loops: affine induction, negative/unknown steps, cap ────────────────────

enum class LoopStepKind { PlusOne, MinusOne, Unknown };
enum class LoopType { Signed, Unsigned };

struct LoopFixture {
    MIRFunction fn;
    ValueId len = MIR_INVALID_ID;
    ValueId start_nop = MIR_INVALID_ID;
    uint32_t cond_load_inst = 0;
    uint32_t body_nop = 0;
    uint32_t body_load_inst = 0;
    uint32_t body_after_nop = 0;
    ValueId cond_val = MIR_INVALID_ID;
    ValueId body_val = MIR_INVALID_ID;
    ValueId len_val = MIR_INVALID_ID;
};

static bool build_induction_loop(RangeEnv& env, MIRArena& arena, LoopFixture& out,
                                 LoopType lt, LoopStepKind sk, TypeId extra_type = MIR_INVALID_ID) {
    TypeId t = lt == LoopType::Signed ? env.i64 : env.u64;
    (void) extra_type;
    out.fn = MIRFunction{};
    out.fn.function_type = env.function_type(env.void_t, {t});
    MIRBuilder b(arena, env.module, out.fn);
    const BlockId entry = b.create_block();
    const BlockId cond = b.create_block();
    const BlockId body = b.create_block();
    const BlockId exit = b.create_block();
    out.fn.entry_block = entry;

    b.set_block(entry);
    const PlaceId place = b.alloc_place(t);
    const ValueId zero = emit_const_int(b, env, t, 0);
    if (sk == LoopStepKind::MinusOne) {
        const ValueId ten = emit_const_int(b, env, t, 10);
        b.store(place, ten);
    } else {
        b.store(place, zero);
    }
    out.len_val = b.param(t);
    b.br(cond);

    b.set_block(cond);
    out.cond_val = b.load(place, t);
    out.cond_load_inst = out.fn.values[out.cond_val].def_inst;
    const ValueId cmp = b.compare(out.cond_val, out.len_val,
                                  env.binop(MIRBinaryOp::Lt), env.bool_t);
    b.cond_br(cmp, body, exit);

    b.set_block(body);
    out.body_nop = emit_nop(b);
    out.body_val = b.load(place, t);
    out.body_load_inst = out.fn.values[out.body_val].def_inst;
    out.body_after_nop = emit_nop(b);
    const ValueId one = emit_const_int(b, env, t, 1);
    ValueId step = one;
    if (sk == LoopStepKind::Unknown) {
        const ValueId other = b.param(t);
        step = other;
    }
    const MIRBinaryOp op = sk == LoopStepKind::MinusOne ? MIRBinaryOp::Sub
                                                        : MIRBinaryOp::Add;
    const ValueId inc = b.binary(out.body_val, step, env.binop(op), t);
    b.store(place, inc);
    b.br(cond);

    b.set_block(exit);
    b.ret_void();
    (void) out.start_nop;
    return b.ok();
}

static bool test_loops(RangeEnv& env) {
    // Unsigned induction: while (i < len) i++ proves 0 <= i < len (unsigned
    // lower bound is trivial, upper from the guard + difference relation).
    {
        MIRArena arena;
        LoopFixture lf;
        CHECK(build_induction_loop(env, arena, lf, LoopType::Unsigned,
                                   LoopStepKind::PlusOne));
        MIRRangeFacts facts;
        compute_range_facts(env.module, lf.fn, facts);
        CHECK(facts.computed && !facts.bailed_out);
        CHECK(facts.proves_in_bounds_at(env.module, lf.fn, lf.body_after_nop,
                                        lf.body_val, lf.len_val));
        CHECK(facts.proves_in_bounds_at(env.module, lf.fn, lf.body_nop,
                                        lf.cond_val, lf.len_val));
        // add i+1 no overflow in body (i < len <= umax => i <= umax-1)
        // find the binary add preceding the store by scanning body place store;
        // query directly on the body load's next value via relation.
        CHECK(facts.relation_holds_at(env.module, lf.fn, lf.body_after_nop,
                                      lf.body_val, lf.len_val, MIRBinaryOp::Lt));
        // stable across widening
        CHECK(facts.stats.widen_events > 0 || facts.stats.join_updates > 0);
        // determinism
        MIRRangeFacts facts_again;
        compute_range_facts(env.module, lf.fn, facts_again);
        CHECK(facts.content_hash() == facts_again.content_hash());
    }
    // Signed induction: 0 <= i (from start 0 + widening keeps lo 0) and i < len.
    {
        MIRArena arena;
        LoopFixture lf;
        CHECK(build_induction_loop(env, arena, lf, LoopType::Signed,
                                   LoopStepKind::PlusOne));
        MIRRangeFacts facts;
        compute_range_facts(env.module, lf.fn, facts);
        CHECK(facts.computed && !facts.bailed_out);
        MIRIntRange br;
        CHECK(facts.range_of_at(env.module, lf.fn, lf.body_after_nop, lf.body_val, br));
        CHECK(br.is_interval() && !br.is_unsigned);
        CHECK(i64_helper(br.lo_bits) >= 0);
        CHECK(facts.proves_in_bounds_at(env.module, lf.fn, lf.body_after_nop,
                                        lf.body_val, lf.len_val));
        // Find the add instruction and check no overflow is proven.
        bool found_add = false;
        for (uint32_t ii = 0; ii < lf.fn.instructions.size(); ++ii) {
            const MIRInstruction& ins = lf.fn.instructions[ii];
            if (ins.opcode() != MIROpcode::Binary) continue;
            const MIROperand* opc = operand_at(lf.fn, ins, 2);
            if (!opc || opc->kind() != MIROperandKind::Constant) continue;
            if (static_cast<MIRBinaryOp>(env.module.constants.get(opc->id).bits) ==
                MIRBinaryOp::Add) {
                CHECK(facts.add_would_not_overflow_at(env.module, lf.fn, ii));
                found_add = true;
            }
        }
        CHECK(found_add);
    }
    // Negative step (start 10, i--): i can go negative / wrap; must not prove
    // 0 <= i < len.
    {
        MIRArena arena;
        LoopFixture lf;
        CHECK(build_induction_loop(env, arena, lf, LoopType::Signed,
                                   LoopStepKind::MinusOne));
        MIRRangeFacts facts;
        compute_range_facts(env.module, lf.fn, facts);
        CHECK(facts.computed && !facts.bailed_out);
        CHECK(!facts.proves_in_bounds_at(env.module, lf.fn, lf.body_after_nop,
                                         lf.body_val, lf.len_val));
        MIRIntRange br;
        CHECK(facts.range_of_at(env.module, lf.fn, lf.body_after_nop, lf.body_val, br));
        CHECK(i64_helper(br.lo_bits) < 0);
    }
    // Unknown step: must not prove 0 <= i < len.
    {
        MIRArena arena;
        LoopFixture lf;
        CHECK(build_induction_loop(env, arena, lf, LoopType::Signed,
                                   LoopStepKind::Unknown));
        MIRRangeFacts facts;
        compute_range_facts(env.module, lf.fn, facts);
        CHECK(facts.computed && !facts.bailed_out);
        CHECK(!facts.proves_in_bounds_at(env.module, lf.fn, lf.body_after_nop,
                                         lf.body_val, lf.len_val));
    }
    // Cap/widen to Top: with a 1-update cap the signed header loses lo=0 and
    // must no longer prove the lower bound / in-bounds.
    {
        MIRArena arena;
        LoopFixture lf;
        CHECK(build_induction_loop(env, arena, lf, LoopType::Signed,
                                   LoopStepKind::PlusOne));
        MIRRangeAnalysisOptions opts;
        opts.join_threshold = 0;
        opts.max_block_updates = 1;
        MIRRangeFacts facts;
        compute_range_facts(env.module, lf.fn, facts, opts);
        CHECK(facts.computed && !facts.bailed_out);
        CHECK(facts.stats.capped_blocks > 0);
        CHECK(!facts.proves_in_bounds_at(env.module, lf.fn, lf.body_after_nop,
                                         lf.body_val, lf.len_val));
    }
    return true;
}

// ── joins, stores, calls, aliasing, casts, div/shift safety ────────────────

static bool test_joins_and_memory_conservatism(RangeEnv& env) {
    // Join ranges / alignment across two paths.
    MIRArena arena;
    MIRFunction fn;
    fn.function_type = env.function_type(env.void_t, {env.bool_t});
    MIRBuilder b(arena, env.module, fn);
    const BlockId entry = b.create_block();
    const BlockId tb = b.create_block();
    const BlockId fb = b.create_block();
    const BlockId join = b.create_block();
    fn.entry_block = entry;
    b.set_block(entry);
    const ValueId cond = b.param(env.bool_t);
    const PlaceId p_int = b.alloc_place(env.i32);
    const PlaceId p64 = b.alloc_place(env.i64);
    const ValueId p4 = b.address_of(p_int, env.ptr_i32);
    const ValueId p8 = b.address_of(p64, env.ptr_i32);
    const ValueId c10 = emit_const_int(b, env, env.i32, 10);
    const ValueId c20 = emit_const_int(b, env, env.i32, 20);
    b.cond_br(cond, tb, fb);

    b.set_block(tb);
    b.store(p_int, c10);
    const ValueId p_t = p4;
    b.br(join);

    b.set_block(fb);
    b.store(p_int, c20);
    const ValueId p_f = p8;
    b.br(join);

    b.set_block(join);
    (void) emit_nop(b);
    const ValueId vload = b.load(p_int, env.i32);
    const uint32_t after_load_nop = emit_nop(b);
    b.ret_void();
    CHECK(b.ok());
    (void) p_t;
    (void) p_f;

    MIRRangeFacts facts;
    compute_range_facts(env.module, fn, facts);
    CHECK(facts.computed);
    MIRIntRange r;
    CHECK(facts.range_of(vload, r));
    CHECK(r.lo_bits == i64_bits_helper(10) && r.hi_bits == i64_bits_helper(20));
    MIRIntRange rj;
    CHECK(facts.range_of_at(env.module, fn, after_load_nop, vload, rj));
    CHECK(rj.lo_bits == i64_bits_helper(10) && rj.hi_bits == i64_bits_helper(20));

    // Select/join of two non-null paths: alignment gcd = 4, nonnull stays.
    MIRArena arena2;
    MIRFunction fn2;
    fn2.function_type = env.function_type(env.ptr_i32, {env.bool_t});
    MIRBuilder b2(arena2, env.module, fn2);
    const BlockId e2 = b2.create_block();
    fn2.entry_block = e2;
    b2.set_block(e2);
    const ValueId c2 = b2.param(env.bool_t);
    const PlaceId a32 = b2.alloc_place(env.i32);
    const PlaceId a64 = b2.alloc_place(env.i64);
    const ValueId a32p = b2.address_of(a32, env.ptr_i32);
    const ValueId a64p = b2.address_of(a64, env.ptr_i32);
    const ValueId sel = b2.select(c2, a32p, a64p, env.ptr_i32);
    const uint32_t j2_nop = emit_nop(b2);
    b2.ret(sel);
    CHECK(b2.ok());
    MIRRangeFacts facts2;
    compute_range_facts(env.module, fn2, facts2);
    CHECK(facts2.proves_nonnull(sel));
    CHECK(facts2.proves_aligned(sel, 4));
    CHECK(!facts2.proves_aligned(sel, 8));
    (void) j2_nop;

    // Store/load invalidation and aliasing.
    MIRArena arena3;
    MIRFunction fn3;
    fn3.function_type = env.function_type(env.i32, {env.ptr_i32});
    MIRBuilder b3(arena3, env.module, fn3);
    const BlockId e3 = b3.create_block();
    fn3.entry_block = e3;
    b3.set_block(e3);
    const ValueId ptr = b3.param(env.ptr_i32);
    const PlaceId xp = b3.alloc_place(env.i32);
    const ValueId five = emit_const_int(b3, env, env.i32, 5);
    b3.store(xp, five);
    const ValueId v1 = b3.load(xp, env.i32);
    const ValueId nine = emit_const_int(b3, env, env.i32, 9);
    b3.store(xp, nine);
    const ValueId v2 = b3.load(xp, env.i32);
    // pointer store aliases the local: conservatively clear place facts
    const ValueId eleven = emit_const_int(b3, env, env.i32, 11);
    b3.store_indirect(ptr, eleven);
    const ValueId v3 = b3.load(xp, env.i32);
    // call between store and load clears places
    const ValueId twelve = emit_const_int(b3, env, env.i32, 12);
    b3.store(xp, twelve);
    MIRSymbolRecord screc;
    screc.kind = MIRSymbolKind::Function;
    screc.has_body = false;
    const TypeId callee_ft = env.function_type(env.void_t, {});
    screc.type = callee_ft;
    const SymbolId callee = env.module.symbols.add(screc, "unknown_call", 12,
                                                   "unknown_call", 12);
    const ValueId called = b3.call_scalar(callee, env.void_t, nullptr, 0);
    (void) called;
    const ValueId v4 = b3.load(xp, env.i32);
    const uint32_t end_nop = emit_nop(b3);
    b3.ret(v4);
    CHECK(b3.ok());
    MIRRangeFacts facts3;
    compute_range_facts(env.module, fn3, facts3);
    int64_t iv = 0;
    CHECK(facts3.known_int_value(v1, iv) && iv == 5);
    CHECK(facts3.known_int_value(v2, iv) && iv == 9);
    CHECK(!facts3.known_int_value(v3, iv));
    MIRIntRange v3r;
    CHECK(facts3.range_of(v3, v3r));
    CHECK(v3r.is_full());
    CHECK(!facts3.known_int_value(v4, iv));
    MIRIntRange v4r;
    CHECK(facts3.range_of(v4, v4r));
    CHECK(v4r.is_full());
    (void) end_nop;
    return true;
}

static bool test_casts_overflow_div_shift(RangeEnv& env) {
    // Casts: narrowing truncation is conservative; constant narrow wraps.
    MIRArena arena;
    MIRFunction fn;
    fn.function_type = env.function_type(env.i32, {env.i32, env.i32, env.i32});
    MIRBuilder b(arena, env.module, fn);
    const BlockId entry = b.create_block();
    fn.entry_block = entry;
    b.set_block(entry);
    const ValueId x = b.param(env.i32);
    const ValueId y = b.param(env.i32);
    const ValueId s = b.param(env.i32);
    const ValueId c256 = emit_const_int(b, env, env.i32, 256);
    const ValueId c_narrow_const = b.cast(c256, env.u8);
    const ValueId x_u8 = b.cast(x, env.u8); // unknown narrowing -> full u8
    const ValueId x_u64 = b.cast(x, env.u64); // unknown sign change -> full? (signed negative -> huge)
    const ValueId c5 = emit_const_int(b, env, env.i32, 5);
    const ValueId c_u64 = b.cast(c5, env.u64);
    const ValueId sh_const = emit_const_int(b, env, env.u32, 5);
    const ValueId one_u32 = emit_const_int(b, env, env.u32, 1);
    const ValueId sh32_bad = emit_const_int(b, env, env.u32, 32);
    const ValueId shift_ok = b.binary(one_u32, sh_const,
                                      env.binop(MIRBinaryOp::Shl), env.u32);
    const ValueId shift_bad = b.binary(one_u32, sh32_bad,
                                       env.binop(MIRBinaryOp::Shl), env.u32);
    const ValueId zero = emit_const_int(b, env, env.i32, 0);
    const ValueId div_zero = b.binary(x, zero, env.binop(MIRBinaryOp::Div), env.i32);
    const ValueId rem_zero = b.binary(x, zero, env.binop(MIRBinaryOp::Rem), env.i32);
    const ValueId div_unknown = b.binary(x, y, env.binop(MIRBinaryOp::Div), env.i32);
    const ValueId s_percent = b.cast(s, env.u32);
    (void) s_percent;
    const uint32_t end_nop = emit_nop(b);
    b.ret(div_unknown);
    CHECK(b.ok());
    (void) end_nop;

    MIRRangeFacts facts;
    compute_range_facts(env.module, fn, facts);
    CHECK(facts.computed);
    int64_t iv = 0;
    CHECK(facts.known_int_value(c_narrow_const, iv) && iv == 0); // 256 -> u8 0
    MIRIntRange ur;
    CHECK(facts.range_of(x_u8, ur));
    CHECK(ur.is_interval() && ur.bits == 8 && ur.is_unsigned);
    CHECK(ur.lo_bits == 0 && ur.hi_bits == 255);
    MIRIntRange u64r;
    CHECK(facts.range_of(x_u64, u64r));
    CHECK(!u64r.is_constant());
    MIRIntRange c5r;
    CHECK(facts.range_of(c_u64, c5r));
    CHECK(c5r.is_constant() && c5r.lo_bits == 5);
    CHECK(!facts.proves_div_safe_at(env.module, fn, fn.values[div_zero].def_inst));
    CHECK(!facts.proves_div_safe_at(env.module, fn, fn.values[rem_zero].def_inst));
    CHECK(!facts.proves_div_safe_at(env.module, fn, fn.values[div_unknown].def_inst));
    CHECK(facts.known_int_value(shift_ok, iv) && iv == 32);
    CHECK(facts.proves_shift_safe_at(env.module, fn, fn.values[shift_ok].def_inst));
    CHECK(!facts.proves_shift_safe_at(env.module, fn, fn.values[shift_bad].def_inst));
    MIRIntRange sbr;
    CHECK(facts.range_of(shift_bad, sbr));
    CHECK(sbr.is_full());

    // Guarded index: k > 0 => k >= 1, k % 2 safe; unsigned y != 0 => y >= 1.
    MIRArena arena2;
    MIRFunction fn2;
    fn2.function_type = env.function_type(env.u32, {env.i32, env.u32});
    MIRBuilder b2(arena2, env.module, fn2);
    const BlockId e2 = b2.create_block();
    const BlockId t2 = b2.create_block();
    const BlockId f2 = b2.create_block();
    const BlockId j2 = b2.create_block();
    fn2.entry_block = e2;
    b2.set_block(e2);
    const ValueId x2 = b2.param(env.i32);
    const ValueId d = b2.param(env.i32);
    const ValueId n = b2.param(env.u32);
    const ValueId z2 = emit_const_int(b2, env, env.i32, 0);
    const ValueId cmp = b2.compare(d, z2, env.binop(MIRBinaryOp::Gt), env.bool_t);
    b2.cond_br(cmp, t2, f2);
    b2.set_block(t2);
    const ValueId div_body = b2.binary(x2, d, env.binop(MIRBinaryOp::Div), env.i32);
    const ValueId rem_body = b2.binary(x2, d, env.binop(MIRBinaryOp::Rem), env.i32);
    const uint32_t body_nop = emit_nop(b2);
    (void) body_nop;
    (void) n;
    b2.br(j2);
    b2.set_block(f2);
    b2.br(j2);
    b2.set_block(j2);
    b2.ret(div_body);
    CHECK(b2.ok());
    MIRRangeFacts facts2;
    compute_range_facts(env.module, fn2, facts2);
    CHECK(facts2.proves_div_safe_at(env.module, fn2,
                                    fn2.values[div_body].def_inst));
    CHECK(facts2.proves_div_safe_at(env.module, fn2,
                                    fn2.values[rem_body].def_inst));
    // Unsigned divisor n != 0 via separate branch.
    MIRArena arena3;
    MIRFunction fn3;
    fn3.function_type = env.function_type(env.u32, {env.u32, env.u32});
    MIRBuilder b3(arena3, env.module, fn3);
    const BlockId e3 = b3.create_block();
    const BlockId t3 = b3.create_block();
    const BlockId f3 = b3.create_block();
    const BlockId j3 = b3.create_block();
    fn3.entry_block = e3;
    b3.set_block(e3);
    const ValueId num = b3.param(env.u32);
    const ValueId den = b3.param(env.u32);
    const ValueId z3 = emit_const_int(b3, env, env.u32, 0);
    const ValueId cmp3 = b3.compare(den, z3, env.binop(MIRBinaryOp::Ne), env.bool_t);
    b3.cond_br(cmp3, t3, f3);
    b3.set_block(t3);
    const ValueId q = b3.binary(num, den, env.binop(MIRBinaryOp::Div), env.u32);
    const ValueId t3_nop = emit_nop(b3);
    (void) t3_nop;
    b3.br(j3);
    b3.set_block(f3);
    b3.br(j3);
    b3.set_block(j3);
    b3.ret(q);
    CHECK(b3.ok());
    MIRRangeFacts facts3;
    compute_range_facts(env.module, fn3, facts3);
    CHECK(facts3.proves_div_safe_at(env.module, fn3, fn3.values[q].def_inst));
    CHECK(facts3.proves_nonzero_at(env.module, fn3, fn3.values[q].def_inst, den));
    return true;
}

// ── loop/CFG performance & determinism ──────────────────────────────────────

static bool test_large_perf_and_determinism(RangeEnv& env) {
    MIRArena arena;
    MIRFunction fn;
    fn.function_type = env.function_type(env.void_t, {env.u64});
    MIRBuilder b(arena, env.module, fn);
    const BlockId entry = b.create_block();
    const BlockId cond = b.create_block();
    const BlockId body = b.create_block();
    const BlockId exit = b.create_block();
    fn.entry_block = entry;

    b.set_block(entry);
    const ValueId n = b.param(env.u64);
    const PlaceId iplace = b.alloc_place(env.u64);
    const ValueId start = emit_const_int(b, env, env.u64, 0);
    b.store(iplace, start);
    const ValueId one = emit_const_int(b, env, env.u64, 1);
    // A chain of 64 add/sub operations in entry to exercise range propagation.
    ValueId acc = start;
    for (int k = 0; k < 64; ++k) {
        acc = b.binary(acc, one, env.binop(k % 2 ? MIRBinaryOp::Add : MIRBinaryOp::Add),
                       env.u64);
    }
    b.br(cond);

    b.set_block(cond);
    const ValueId iv = b.load(iplace, env.u64);
    const ValueId cmp = b.compare(iv, n, env.binop(MIRBinaryOp::Lt), env.bool_t);
    b.cond_br(cmp, body, exit);

    b.set_block(body);
    ValueId chain = iv;
    for (int k = 0; k < 128; ++k) {
        chain = b.binary(chain, one, env.binop(MIRBinaryOp::Add), env.u64);
    }
    const ValueId inc = b.binary(iv, one, env.binop(MIRBinaryOp::Add), env.u64);
    b.store(iplace, inc);
    const uint32_t body_nop = emit_nop(b);
    (void) body_nop;
    (void) chain;
    b.br(cond);

    b.set_block(exit);
    b.ret_void();
    CHECK(b.ok());

    const auto t0 = std::chrono::steady_clock::now();
    MIRRangeFacts facts;
    compute_range_facts(env.module, fn, facts);
    const auto t1 = std::chrono::steady_clock::now();
    const auto elapsed_us =
        std::chrono::duration_cast<std::chrono::microseconds>(t1 - t0).count();
    CHECK(facts.computed && !facts.bailed_out);
    CHECK(facts.stats.blocks == 4u);
    CHECK(facts.stats.worklist_pops < 10000u);
    CHECK(elapsed_us >= 0);
    CHECK(elapsed_us < 5000000); // sanity bound: must terminate quickly
    // Determinism: identical facts/hash across repeated analyses.
    MIRRangeFacts again;
    compute_range_facts(env.module, fn, again);
    CHECK(again.content_hash() == facts.content_hash());
    CHECK(again.stats.worklist_pops == facts.stats.worklist_pops);
    CHECK(again.stats.widen_events == facts.stats.widen_events);
    std::cout << "[mir_range_tests] large loop: " << elapsed_us
              << " us, pops=" << facts.stats.worklist_pops
              << ", widen=" << facts.stats.widen_events << "\n";
    return true;
}

static bool test_facts_extension(RangeEnv& env) {
    MIRArena arena;
    MIRFunction fn;
    fn.function_type = env.function_type(env.i32, {});
    MIRBuilder b(arena, env.module, fn);
    const BlockId e = b.create_block();
    fn.entry_block = e;
    b.set_block(e);
    const ValueId c = emit_const_int(b, env, env.i32, 7);
    b.ret(c);
    CHECK(b.ok());

    MIRFunctionFacts ff;
    compute_function_facts(env.module, fn, ff);
    CHECK(!ff.has_range_facts);
    CHECK(ff.range_facts.values.empty());
    // Existing facts fields still populated (block_start etc.).
    CHECK(ff.block_start.size() == 1u);
    compute_function_range_facts(env.module, fn, ff);
    CHECK(ff.has_range_facts);
    CHECK(ff.range_facts.computed);
    int64_t v = 0;
    CHECK(ff.range_facts.known_int_value(c, v) && v == 7);
    // preserves existing fields/value behavior
    CHECK(ff.block_start.size() == 1u);
    CHECK(ff.param_alias.size() == fn.places.size());
    return true;
}


// ── width boundaries, wrapped constants, signed/unsigned edge cases ────────

static bool test_width_boundaries_and_edge_cases(RangeEnv& env) {
    {
        MIRArena arena;
        MIRFunction fn;
        fn.function_type = env.function_type(env.void_t, {});
        MIRBuilder b(arena, env.module, fn);
        const BlockId e = b.create_block();
        fn.entry_block = e;
        b.set_block(e);
        const ValueId i8_100 = emit_const_int(b, env, env.i8, 100);
        const ValueId i8_20 = emit_const_int(b, env, env.i8, 20);
        const ValueId i8_ok = b.binary(i8_100, i8_20, env.binop(MIRBinaryOp::Add), env.i8);
        const ValueId i8_100b = emit_const_int(b, env, env.i8, 100);
        const ValueId i8_100c = emit_const_int(b, env, env.i8, 100);
        const ValueId i8_wrap = b.binary(i8_100b, i8_100c, env.binop(MIRBinaryOp::Add), env.i8);
        const ValueId u8_200 = emit_const_int(b, env, env.u8, 200);
        const ValueId u8_20 = emit_const_int(b, env, env.u8, 20);
        const ValueId u8_ok = b.binary(u8_200, u8_20, env.binop(MIRBinaryOp::Add), env.u8);
        const ValueId u8_255 = emit_const_int(b, env, env.u8, 255);
        const ValueId u8_1 = emit_const_int(b, env, env.u8, 1);
        const ValueId u8_wrap = b.binary(u8_255, u8_1, env.binop(MIRBinaryOp::Add), env.u8);
        const ValueId u8_0 = emit_const_int(b, env, env.u8, 0);
        const ValueId u8_1b = emit_const_int(b, env, env.u8, 1);
        const ValueId u8_sub = b.binary(u8_0, u8_1b, env.binop(MIRBinaryOp::Sub), env.u8);
        const ValueId i16_200 = emit_const_int(b, env, env.i16, 200);
        const ValueId i16_100 = emit_const_int(b, env, env.i16, 100);
        const ValueId i16_mul_ok = b.binary(i16_200, i16_100, env.binop(MIRBinaryOp::Mul), env.i16);
        const ValueId i16_200b = emit_const_int(b, env, env.i16, 200);
        const ValueId i16_200c = emit_const_int(b, env, env.i16, 200);
        const ValueId i16_mul_wrap = b.binary(i16_200b, i16_200c, env.binop(MIRBinaryOp::Mul), env.i16);
        const ValueId i32_max = emit_const_int(b, env, env.i32, 2147483647u);
        const ValueId i32_one = emit_const_int(b, env, env.i32, 1);
        const ValueId i32_wrap = b.binary(i32_max, i32_one, env.binop(MIRBinaryOp::Add), env.i32);
        const ValueId u64_max = emit_const_int(b, env, env.u64, UINT64_MAX);
        const ValueId u64_one = emit_const_int(b, env, env.u64, 1);
        const ValueId u64_wrap = b.binary(u64_max, u64_one, env.binop(MIRBinaryOp::Add), env.u64);
        const uint32_t end_nop = emit_nop(b);
        b.ret_void();
        CHECK(b.ok());
        MIRRangeFacts facts;
        compute_range_facts(env.module, fn, facts);
        CHECK(facts.computed);
        int64_t iv = 0;
        uint64_t uv = 0;
        CHECK(facts.known_int_value(i8_ok, iv) && iv == 120);
        CHECK(facts.add_would_not_overflow_at(env.module, fn, fn.values[i8_ok].def_inst));
        CHECK(facts.known_int_value(i8_wrap, iv) && iv == -56);
        CHECK(!facts.add_would_not_overflow_at(env.module, fn, fn.values[i8_wrap].def_inst));
        CHECK(facts.known_int_value(u8_ok, iv) && iv == 220);
        CHECK(facts.add_would_not_overflow_at(env.module, fn, fn.values[u8_ok].def_inst));
        CHECK(facts.known_uint_value(u8_wrap, uv) && uv == 0);
        CHECK(!facts.add_would_not_overflow_at(env.module, fn, fn.values[u8_wrap].def_inst));
        CHECK(facts.known_uint_value(u8_sub, uv) && uv == 255);
        CHECK(!facts.sub_would_not_overflow_at(env.module, fn, fn.values[u8_sub].def_inst));
        CHECK(facts.known_int_value(i16_mul_ok, iv) && iv == 20000);
        CHECK(facts.mul_would_not_overflow_at(env.module, fn, fn.values[i16_mul_ok].def_inst));
        CHECK(!facts.mul_would_not_overflow_at(env.module, fn, fn.values[i16_mul_wrap].def_inst));
        CHECK(facts.known_int_value(i32_wrap, iv) && iv == -2147483648LL);
        CHECK(!facts.add_would_not_overflow_at(env.module, fn, fn.values[i32_wrap].def_inst));
        CHECK(facts.known_uint_value(u64_wrap, uv) && uv == 0);
        CHECK(!facts.add_would_not_overflow_at(env.module, fn, fn.values[u64_wrap].def_inst));
        // full type bounds for u64/i64 params
        MIRArena arena2;
        MIRFunction fn2;
        fn2.function_type = env.function_type(env.u64, {env.u64, env.i64});
        MIRBuilder b2(arena2, env.module, fn2);
        const BlockId e2 = b2.create_block();
        fn2.entry_block = e2;
        b2.set_block(e2);
        const ValueId u = b2.param(env.u64);
        const ValueId si = b2.param(env.i64);
        const uint32_t n2 = emit_nop(b2);
        b2.ret(u);
        CHECK(b2.ok());
        MIRRangeFacts f2;
        compute_range_facts(env.module, fn2, f2);
        MIRIntRange ur, sr;
        CHECK(f2.range_of_at(env.module, fn2, n2, u, ur));
        CHECK(ur.is_unsigned && ur.bits == 64 && ur.lo_bits == 0 &&
              ur.hi_bits == UINT64_MAX && ur.is_full());
        CHECK(f2.range_of_at(env.module, fn2, n2, si, sr));
        CHECK(!sr.is_unsigned && sr.bits == 64 &&
              i64_helper(sr.lo_bits) == INT64_MIN &&
              i64_helper(sr.hi_bits) == INT64_MAX && sr.is_full());
        CHECK(!f2.proves_nonzero(u));
        CHECK(!f2.proves_nonzero(si));
        (void) end_nop;
    }
    // BitAnd with a range spanning negative values: -1 & 7 == 7, so the mask
    // bound (7), not the positive upper endpoint (4), is required.
    {
        MIRArena arena;
        MIRFunction fn;
        fn.function_type = env.function_type(env.void_t, {env.i32});
        MIRBuilder b(arena, env.module, fn);
        const BlockId e = b.create_block();
        const BlockId le4 = b.create_block();
        const BlockId ge_m1 = b.create_block();
        const BlockId exit = b.create_block();
        fn.entry_block = e;
        b.set_block(e);
        const ValueId x = b.param(env.i32);
        const ValueId c4 = emit_const_int(b, env, env.i32, 4);
        const ValueId cmp1 = b.compare(x, c4, env.binop(MIRBinaryOp::Le), env.bool_t);
        b.cond_br(cmp1, le4, exit);
        b.set_block(le4);
        const ValueId m1 = emit_const_int(b, env, env.i32, static_cast<uint64_t>(-1));
        const ValueId cmp2 = b.compare(x, m1, env.binop(MIRBinaryOp::Ge), env.bool_t);
        b.cond_br(cmp2, ge_m1, exit);
        b.set_block(ge_m1);
        const ValueId mask = emit_const_int(b, env, env.i32, 7);
        const ValueId masked = b.binary(x, mask, env.binop(MIRBinaryOp::BitAnd), env.i32);
        const uint32_t after_and_nop = emit_nop(b);
        b.br(exit);
        b.set_block(exit);
        b.ret_void();
        CHECK(b.ok());
        MIRRangeFacts facts;
        compute_range_facts(env.module, fn, facts);
        MIRIntRange mr;
        CHECK(facts.range_of_at(env.module, fn, after_and_nop, masked, mr));
        CHECK(i64_helper(mr.lo_bits) >= 0);
        CHECK(i64_helper(mr.hi_bits) == 7);
    }
    // i128/u128 are conservatively unknown (no invented bounds).
    {
        MIRTypeRecord ir;
        ir.kind = MIRTypeKind::Int;
        ir.flags = TF_SIGNED;
        ir.size = 16;
        ir.alignment = 16;
        const TypeId i128 = env.module.types.intern(ir);
        MIRArena arena;
        MIRFunction fn;
        fn.function_type = env.function_type(i128, {i128});
        MIRBuilder b(arena, env.module, fn);
        const BlockId e = b.create_block();
        fn.entry_block = e;
        b.set_block(e);
        const ValueId p = b.param(i128);
        const ValueId c = b.const_int(i128, env.module.constants.add_int(i128, 5));
        const ValueId add = b.binary(p, c, env.binop(MIRBinaryOp::Add), i128);
        const uint32_t n = emit_nop(b);
        b.ret(add);
        CHECK(b.ok());
        MIRRangeFacts facts;
        compute_range_facts(env.module, fn, facts);
        CHECK(facts.computed);
        MIRIntRange r;
        CHECK(!facts.range_of(p, r));
        CHECK(!facts.range_of(c, r));
        CHECK(!facts.range_of(add, r));
        CHECK(!facts.add_would_not_overflow_at(env.module, fn, fn.values[add].def_inst));
        MIRRangeState st;
        CHECK(facts.facts_at_inst(env.module, fn, n, st));
        const MIRValueFact* af = st.find_value(add);
        CHECK(af == nullptr || af->range.is_top());
    }
    return true;
}


// ── guarded cast / div / shift / nested loop ───────────────────────────────

static bool test_guarded_cast_div_shift_and_nested_loop(RangeEnv& env) {
    // Non-negative i32 -> u64 cast is value-preserving and its guard refines x.
    {
        MIRArena arena;
        MIRFunction fn;
        fn.function_type = env.function_type(env.void_t, {env.i32, env.u64});
        MIRBuilder b(arena, env.module, fn);
        const BlockId e = b.create_block();
        const BlockId ge = b.create_block();
        const BlockId body = b.create_block();
        const BlockId exit = b.create_block();
        fn.entry_block = e;
        b.set_block(e);
        const ValueId x = b.param(env.i32);
        const ValueId z = emit_const_int(b, env, env.i32, 0);
        const ValueId c0 = b.compare(x, z, env.binop(MIRBinaryOp::Ge), env.bool_t);
        b.cond_br(c0, ge, exit);
        b.set_block(ge);
        const ValueId xu = b.cast(x, env.u64);
        const ValueId c100 = emit_const_int(b, env, env.u64, 100);
        const ValueId clt = b.compare(xu, c100, env.binop(MIRBinaryOp::Lt), env.bool_t);
        b.cond_br(clt, body, exit);
        b.set_block(body);
        const uint32_t body_nop = emit_nop(b);
        b.br(exit);
        b.set_block(exit);
        b.ret_void();
        CHECK(b.ok());
        MIRRangeFacts facts;
        compute_range_facts(env.module, fn, facts);
        MIRIntRange xr;
        CHECK(facts.range_of_at(env.module, fn, body_nop, x, xr));
        CHECK(i64_helper(xr.lo_bits) == 0 && i64_helper(xr.hi_bits) == 99);
        MIRIntRange xur;
        CHECK(facts.range_of_at(env.module, fn, body_nop, xu, xur));
        CHECK(xur.is_unsigned && xur.hi_bits == 99);
    }
    // Narrowing cast of a guarded positive i32 to u8 can truncate to zero;
    // it must not preserve the source range or non-zero.
    {
        MIRArena arena;
        MIRFunction fn;
        fn.function_type = env.function_type(env.u8, {env.i32});
        MIRBuilder b(arena, env.module, fn);
        const BlockId e = b.create_block();
        const BlockId then_b = b.create_block();
        const BlockId else_b = b.create_block();
        const BlockId join = b.create_block();
        fn.entry_block = e;
        b.set_block(e);
        const ValueId x = b.param(env.i32);
        const ValueId z = emit_const_int(b, env, env.i32, 0);
        const ValueId cmp = b.compare(x, z, env.binop(MIRBinaryOp::Gt), env.bool_t);
        b.cond_br(cmp, then_b, else_b);
        b.set_block(then_b);
        const ValueId narrow = b.cast(x, env.u8);
        const uint32_t nop = emit_nop(b);
        b.br(join);
        b.set_block(else_b);
        b.br(join);
        b.set_block(join);
        b.ret(narrow);
        CHECK(b.ok());
        MIRRangeFacts facts;
        compute_range_facts(env.module, fn, facts);
        MIRIntRange nr;
        CHECK(facts.range_of_at(env.module, fn, nop, narrow, nr));
        CHECK(nr.is_unsigned && nr.bits == 8 && nr.lo_bits == 0 && nr.hi_bits == 255);
        CHECK(!facts.proves_nonzero_at(env.module, fn, nop, narrow));
        (void) nr;
    }
    // Shift amount guard: s < 32 => safe; s >= 32 => unsafe.
    {
        MIRArena arena;
        MIRFunction fn;
        fn.function_type = env.function_type(env.void_t, {env.u32, env.u32});
        MIRBuilder b(arena, env.module, fn);
        const BlockId e = b.create_block();
        const BlockId okb = b.create_block();
        const BlockId badb = b.create_block();
        const BlockId join = b.create_block();
        fn.entry_block = e;
        b.set_block(e);
        const ValueId lhs = b.param(env.u32);
        const ValueId s = b.param(env.u32);
        const ValueId c32 = emit_const_int(b, env, env.u32, 32);
        const ValueId cmp = b.compare(s, c32, env.binop(MIRBinaryOp::Lt), env.bool_t);
        b.cond_br(cmp, okb, badb);
        b.set_block(okb);
        const ValueId sh_ok = b.binary(lhs, s, env.binop(MIRBinaryOp::Shl), env.u32);
        b.br(join);
        b.set_block(badb);
        const ValueId sh_bad = b.binary(lhs, s, env.binop(MIRBinaryOp::Shl), env.u32);
        b.br(join);
        b.set_block(join);
        b.ret_void();
        CHECK(b.ok());
        MIRRangeFacts facts;
        compute_range_facts(env.module, fn, facts);
        CHECK(facts.proves_shift_safe_at(env.module, fn, fn.values[sh_ok].def_inst));
        CHECK(!facts.proves_shift_safe_at(env.module, fn, fn.values[sh_bad].def_inst));
        MIRIntRange shb;
        CHECK(facts.range_of(sh_bad, shb) && shb.is_full());
        (void) shb;
    }
    // Signed division: y != 0 alone still allows INT_MIN / -1; with numerator
    // proven non-negative the division is fully safe.
    {
        MIRArena arena;
        MIRFunction fn;
        fn.function_type = env.function_type(env.i32, {env.i32, env.i32});
        MIRBuilder b(arena, env.module, fn);
        const BlockId e = b.create_block();
        const BlockId t = b.create_block();
        const BlockId f = b.create_block();
        const BlockId j = b.create_block();
        fn.entry_block = e;
        b.set_block(e);
        const ValueId x = b.param(env.i32);
        const ValueId y = b.param(env.i32);
        const ValueId z = emit_const_int(b, env, env.i32, 0);
        const ValueId cmp = b.compare(y, z, env.binop(MIRBinaryOp::Ne), env.bool_t);
        b.cond_br(cmp, t, f);
        b.set_block(t);
        const ValueId d1 = b.binary(x, y, env.binop(MIRBinaryOp::Div), env.i32);
        b.br(j);
        b.set_block(f);
        b.br(j);
        b.set_block(j);
        b.ret(d1);
        CHECK(b.ok());
        MIRRangeFacts facts;
        compute_range_facts(env.module, fn, facts);
        CHECK(!facts.proves_div_safe_at(env.module, fn, fn.values[d1].def_inst));
        CHECK(facts.proves_nonzero_at(env.module, fn, fn.values[d1].def_inst, y));
    }
    {
        MIRArena arena;
        MIRFunction fn;
        fn.function_type = env.function_type(env.i32, {env.i32, env.i32});
        MIRBuilder b(arena, env.module, fn);
        const BlockId e = b.create_block();
        const BlockId gx = b.create_block();
        const BlockId gy = b.create_block();
        const BlockId body = b.create_block();
        const BlockId exit = b.create_block();
        fn.entry_block = e;
        b.set_block(e);
        const ValueId x = b.param(env.i32);
        const ValueId y = b.param(env.i32);
        const ValueId z = emit_const_int(b, env, env.i32, 0);
        const ValueId cx = b.compare(x, z, env.binop(MIRBinaryOp::Ge), env.bool_t);
        b.cond_br(cx, gx, exit);
        b.set_block(gx);
        const ValueId cy = b.compare(y, z, env.binop(MIRBinaryOp::Ne), env.bool_t);
        b.cond_br(cy, gy, exit);
        b.set_block(gy);
        const ValueId d = b.binary(x, y, env.binop(MIRBinaryOp::Div), env.i32);
        b.br(body);
        b.set_block(body);
        const uint32_t body_nop = emit_nop(b);
        (void) body_nop;
        b.br(exit);
        b.set_block(exit);
        b.ret(d);
        CHECK(b.ok());
        MIRRangeFacts facts;
        compute_range_facts(env.module, fn, facts);
        CHECK(facts.proves_div_safe_at(env.module, fn, fn.values[d].def_inst));
    }
    // Nested loops: both induction bounds stay proven inside the inner body.
    {
        MIRArena arena;
        MIRFunction fn;
        fn.function_type = env.function_type(env.void_t, {env.u64});
        MIRBuilder b(arena, env.module, fn);
        const BlockId e = b.create_block();
        const BlockId ocond = b.create_block();
        const BlockId obody = b.create_block();
        const BlockId icond = b.create_block();
        const BlockId ibody = b.create_block();
        const BlockId iexit = b.create_block();
        const BlockId oexit = b.create_block();
        fn.entry_block = e;
        b.set_block(e);
        const ValueId n = b.param(env.u64);
        const PlaceId ip = b.alloc_place(env.u64);
        const ValueId z = emit_const_int(b, env, env.u64, 0);
        b.store(ip, z);
        b.br(ocond);
        b.set_block(ocond);
        const ValueId iv = b.load(ip, env.u64);
        const ValueId ocmp = b.compare(iv, n, env.binop(MIRBinaryOp::Lt), env.bool_t);
        b.cond_br(ocmp, obody, oexit);
        b.set_block(obody);
        const PlaceId jp = b.alloc_place(env.u64);
        const ValueId z2 = emit_const_int(b, env, env.u64, 0);
        b.store(jp, z2);
        const uint32_t obody_nop = emit_nop(b);
        b.br(icond);
        b.set_block(icond);
        const ValueId jv = b.load(jp, env.u64);
        const ValueId icmp = b.compare(jv, n, env.binop(MIRBinaryOp::Lt), env.bool_t);
        b.cond_br(icmp, ibody, iexit);
        b.set_block(ibody);
        const ValueId jb = b.load(jp, env.u64);
        const uint32_t ibody_nop = emit_nop(b);
        const ValueId one = emit_const_int(b, env, env.u64, 1);
        const ValueId jinc = b.binary(jb, one, env.binop(MIRBinaryOp::Add), env.u64);
        b.store(jp, jinc);
        b.br(icond);
        b.set_block(iexit);
        const ValueId iv2 = b.load(ip, env.u64);
        const ValueId one2 = emit_const_int(b, env, env.u64, 1);
        const ValueId iinc = b.binary(iv2, one2, env.binop(MIRBinaryOp::Add), env.u64);
        b.store(ip, iinc);
        b.br(ocond);
        b.set_block(oexit);
        b.ret_void();
        CHECK(b.ok());
        MIRRangeFacts facts;
        compute_range_facts(env.module, fn, facts);
        CHECK(facts.computed && !facts.bailed_out);
        CHECK(facts.proves_in_bounds_at(env.module, fn, obody_nop, iv, n));
        CHECK(facts.proves_in_bounds_at(env.module, fn, ibody_nop, jb, n));
        CHECK(facts.proves_in_bounds_at(env.module, fn, ibody_nop, jv, n));
        MIRRangeFacts again;
        compute_range_facts(env.module, fn, again);
        CHECK(facts.content_hash() == again.content_hash());
    }
    return true;
}

bool run_all() {
    RangeEnv env;
    CHECK(test_constants_and_arithmetic(env));
    CHECK(test_guards_both_edges(env));
    CHECK(test_difference_constraints(env));
    CHECK(test_nonnull_nonzero_alignment(env));
    CHECK(test_loops(env));
    CHECK(test_joins_and_memory_conservatism(env));
    CHECK(test_casts_overflow_div_shift(env));
    CHECK(test_large_perf_and_determinism(env));
    CHECK(test_facts_extension(env));
    CHECK(test_width_boundaries_and_edge_cases(env));
    CHECK(test_guarded_cast_div_shift_and_nested_loop(env));
    return true;
}

} // namespace

int run_mir_range_tests(int& checks) {
    g_range_checks = 0;
    const bool ok = run_all();
    checks += g_range_checks;
    return ok ? 0 : 1;
}
