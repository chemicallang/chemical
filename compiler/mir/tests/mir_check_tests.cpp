// Copyright (c) Chemical Language Foundation 2026.
//
// A1.4 check-elision / descriptor / report unit tests. Invoked from
// mir_tests.cpp's main via run_mir_check_tests(g_checks).

#include "compiler/mir/MIR.h"
#include "compiler/mir/MIRBuilder.h"
#include "compiler/mir/MIRCheckElision.h"
#include "compiler/mir/MIRRangeReport.h"
#include "compiler/mir/MIRVerifier.h"

#include <cstring>
#include <iostream>
#include <sstream>
#include <string>

using namespace mir;

namespace {

int g_check_checks = 0;

#define CHECK(x)                                                              \
    do {                                                                      \
        ++g_check_checks;                                                     \
        if (!(x)) {                                                           \
            std::cerr << "CHECK-ELISION FAILED: " << #x << " (" << __FILE__  \
                      << ":" << __LINE__ << ")\n";                            \
            return false;                                                     \
        }                                                                     \
    } while (0)

struct CheckEnv {
    MIRModule module;
    TypeId void_t, i32, u32, u64, bool_t;

    TypeId make_int(bool is_unsigned, uint32_t bits) {
        MIRTypeRecord r;
        r.kind = MIRTypeKind::Int;
        r.flags = static_cast<uint8_t>(is_unsigned ? 0 : TF_SIGNED);
        r.size = bits / 8;
        r.alignment = r.size;
        r.element = bits;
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

    CheckEnv() {
        MIRTypeRecord vr;
        vr.kind = MIRTypeKind::Void;
        vr.size = 0;
        vr.alignment = 1;
        void_t = module.types.intern(vr);
        i32 = make_int(false, 32);
        u32 = make_int(true, 32);
        u64 = make_int(true, 64);
        MIRTypeRecord br;
        br.kind = MIRTypeKind::Bool;
        br.size = 1;
        br.alignment = 1;
        bool_t = module.types.intern(br);
    }

    ConstantId binop(MIRBinaryOp op) {
        return module.constants.add_int(MIR_INVALID_ID, static_cast<uint64_t>(op));
    }
    ConstantId uconst(TypeId t, uint64_t v) {
        return module.constants.add_int(t, v);
    }
};

// Emit the same CondBr(ok, abort)+cold fail-call shape MIRLowerExpr emits,
// and return the descriptor.
static MIRCheckSite emit_check_shape(MIRBuilder& b, CheckEnv& env, ValueId cond,
                                     TypeId cond_type, MIRCheckProofKind proof,
                                     MIRCheckKind kind, ValueId lhs, ValueId rhs,
                                     ValueId result, TypeId op_type,
                                     BlockId ok_b, BlockId abort_b) {
    b.cond_br(cond, ok_b, abort_b);
    const uint32_t condbr_inst =
        static_cast<uint32_t>(b.function().instructions.size() - 1);
    b.set_block(abort_b);
    MIRSymbolRecord rec;
    rec.kind = MIRSymbolKind::Function;
    rec.linkage = MIRLinkage::External;
    const char* name = "__chc_bounds_fail";
    rec.type = env.function_type(env.void_t, {});
    const SymbolId sym = env.module.symbols.add(rec, name,
                                                static_cast<uint32_t>(std::strlen(name)),
                                                name,
                                                static_cast<uint32_t>(std::strlen(name)));
    b.call_scalar(sym, env.void_t, nullptr, 0);
    const uint32_t fail_call_inst =
        static_cast<uint32_t>(b.function().instructions.size() - 1);
    b.unreachable();
    b.set_block(ok_b);

    MIRCheckSite site;
    site.kind = kind;
    site.proof = proof;
    site.condbr_inst = condbr_inst;
    site.fail_call_inst = fail_call_inst;
    site.ok_block = ok_b;
    site.abort_block = abort_b;
    site.condition = cond;
    site.lhs = lhs;
    site.rhs = rhs;
    site.result = result;
    site.type = op_type;
    site.binop = MIRBinaryOp::Add;
    if (proof == MIRCheckProofKind::Bounds) { site.index = lhs; site.len = rhs; }
    if (result != MIR_INVALID_ID && result < b.function().values.size()) {
        site.arith_inst = b.function().values[result].def_inst;
    }
    b.function().check_sites.push_back(site);
    return site;
}

static void finish_ok(MIRBuilder& b) {
    b.ret_void();
}

static bool test_bounds_eliminated_and_kept(CheckEnv& env) {
    // Eliminated: constant index 2 < len 5.
    {
        MIRArena arena;
        MIRFunction fn;
        fn.function_type = env.function_type(env.void_t, {});
        MIRBuilder b(arena, env.module, fn);
        const BlockId entry = b.create_block();
        fn.entry_block = entry;
        b.set_block(entry);
        const ValueId idx = b.const_int(env.u64, env.uconst(env.u64, 2));
        const ValueId len = b.const_int(env.u64, env.uconst(env.u64, 5));
        const ValueId cmp = b.compare(idx, len, env.binop(MIRBinaryOp::Lt), env.bool_t);
        const BlockId ok_b = b.create_block();
        const BlockId abort_b = b.create_block();
        emit_check_shape(b, env, cmp, env.bool_t, MIRCheckProofKind::Bounds,
                         MIRCheckKind::Bounds, idx, len, MIR_INVALID_ID, env.u64,
                         ok_b, abort_b);
        finish_ok(b);

        MIRCheckElisionOptions opts;
        opts.collect_reports = true;
        const MIRCheckElisionResult r = elide_function_checks(env.module, fn, opts);
        CHECK(r.stats.total == 1);
        CHECK(r.stats.eliminated == 1);
        CHECK(r.stats.kept == 0);
        CHECK(fn.check_sites[0].status == MIRCheckStatus::Eliminated);
        CHECK(fn.check_sites[0].reason == MIRCheckReason::ProvenBounds);
        CHECK(fn.instructions[fn.check_sites[0].condbr_inst].opcode() == MIROpcode::Br);
        CHECK(fn.instructions[fn.check_sites[0].fail_call_inst].opcode() ==
              MIROpcode::StorageLive);
        CHECK(verify_function(fn).ok());

        MIRCheckReportCollector collector;
        collector.add_function(env.module, fn);
        std::ostringstream os;
        collector.emit(os, true, true);
        const std::string text = os.str();
        CHECK(text.find("check-report summary total=1 eliminated=1 kept=0") !=
              std::string::npos);
        CHECK(text.find("bce-report summary total=1 eliminated=1 kept=0") !=
              std::string::npos);
        CHECK(text.find("status=eliminated") != std::string::npos);
        CHECK(text.find("kind=bounds") != std::string::npos);
        CHECK(text.find("abstract_fact=") != std::string::npos);
    }
    // Kept: unknown parameter index cannot be proven in bounds.
    {
        MIRArena arena;
        MIRFunction fn;
        fn.function_type = env.function_type(env.void_t, {env.u64});
        MIRBuilder b(arena, env.module, fn);
        const BlockId entry = b.create_block();
        fn.entry_block = entry;
        b.set_block(entry);
        const ValueId idx = b.param(env.u64);
        const ValueId len = b.const_int(env.u64, env.uconst(env.u64, 5));
        const ValueId cmp = b.compare(idx, len, env.binop(MIRBinaryOp::Lt), env.bool_t);
        const BlockId ok_b = b.create_block();
        const BlockId abort_b = b.create_block();
        emit_check_shape(b, env, cmp, env.bool_t, MIRCheckProofKind::Bounds,
                         MIRCheckKind::Bounds, idx, len, MIR_INVALID_ID, env.u64,
                         ok_b, abort_b);
        finish_ok(b);

        MIRCheckElisionOptions opts;
        opts.collect_reports = true;
        const MIRCheckElisionResult r = elide_function_checks(env.module, fn, opts);
        CHECK(r.stats.kept == 1);
        CHECK(r.stats.eliminated == 0);
        CHECK(fn.check_sites[0].status == MIRCheckStatus::Kept);
        CHECK(fn.instructions[fn.check_sites[0].condbr_inst].opcode() ==
              MIROpcode::CondBr);
        CHECK(fn.instructions[fn.check_sites[0].fail_call_inst].opcode() ==
              MIROpcode::Call);
        CHECK(verify_function(fn).ok());
        const std::string err = checkfree_survivor_error(env.module, fn);
        CHECK(err.find("SAFE-CHECKFREE-003") != std::string::npos);
        CHECK(err.find("bounds=1") != std::string::npos);
        CHECK(err.find("kind=") == std::string::npos);
    }
    return true;
}

static bool test_overflow_neg_and_div_proofs(CheckEnv& env) {
    // Constant add no overflow; condition itself is an unrelated comparison.
    {
        MIRArena arena;
        MIRFunction fn;
        fn.function_type = env.function_type(env.void_t, {env.i32});
        MIRBuilder b(arena, env.module, fn);
        const BlockId entry = b.create_block();
        fn.entry_block = entry;
        b.set_block(entry);
        const ValueId x = b.param(env.i32);
        const ValueId a = b.const_int(env.i32, env.uconst(env.i32, 10));
        const ValueId c = b.const_int(env.i32, env.uconst(env.i32, 3));
        const ValueId add = b.binary(a, c, env.binop(MIRBinaryOp::Add), env.i32);
        const ValueId zero = b.const_int(env.i32, env.uconst(env.i32, 0));
        const ValueId cond = b.compare(x, zero, env.binop(MIRBinaryOp::Eq), env.bool_t);
        const BlockId ok_b = b.create_block();
        const BlockId abort_b = b.create_block();
        emit_check_shape(b, env, cond, env.bool_t,
                         MIRCheckProofKind::OverflowBinary, MIRCheckKind::Overflow,
                         a, c, add, env.i32, ok_b, abort_b);
        finish_ok(b);

        const MIRCheckElisionResult r = elide_function_checks(env.module, fn);
        CHECK(r.stats.eliminated == 1);
        CHECK(r.stats.kept == 0);
        CHECK(fn.check_sites[0].status == MIRCheckStatus::Eliminated);
        CHECK(fn.check_sites[0].reason == MIRCheckReason::ProvenOverflowAdd);
        CHECK(verify_function(fn).ok());
    }
    // Condition known true (ConstBool true).
    {
        MIRArena arena;
        MIRFunction fn;
        fn.function_type = env.function_type(env.void_t, {});
        MIRBuilder b(arena, env.module, fn);
        const BlockId entry = b.create_block();
        fn.entry_block = entry;
        b.set_block(entry);
        const ValueId cond = b.const_bool(env.bool_t, env.module.constants.add_bool(env.bool_t, true));
        const BlockId ok_b = b.create_block();
        const BlockId abort_b = b.create_block();
        emit_check_shape(b, env, cond, env.bool_t, MIRCheckProofKind::None,
                         MIRCheckKind::Bounds, MIR_INVALID_ID, MIR_INVALID_ID, MIR_INVALID_ID,
                         MIR_INVALID_ID, ok_b, abort_b);
        finish_ok(b);
        MIRCheckElisionOptions opts;
        opts.collect_reports = true;
        const MIRCheckElisionResult r = elide_function_checks(env.module, fn, opts);
        CHECK(r.stats.eliminated == 1);
        CHECK(fn.check_sites[0].status == MIRCheckStatus::Eliminated);
        CHECK(fn.check_sites[0].reason == MIRCheckReason::ProvenConditionKnownTrue);
        CHECK(fn.check_sites[0].abstract_fact.find("condition=[1,1]") !=
              std::string::npos);
    }
    // Disabled elision keeps the check.
    {
        MIRArena arena;
        MIRFunction fn;
        fn.function_type = env.function_type(env.void_t, {});
        MIRBuilder b(arena, env.module, fn);
        const BlockId entry = b.create_block();
        fn.entry_block = entry;
        b.set_block(entry);
        const ValueId cond = b.const_bool(env.bool_t, env.module.constants.add_bool(env.bool_t, true));
        const BlockId ok_b = b.create_block();
        const BlockId abort_b = b.create_block();
        emit_check_shape(b, env, cond, env.bool_t, MIRCheckProofKind::None,
                         MIRCheckKind::Bounds, MIR_INVALID_ID, MIR_INVALID_ID, MIR_INVALID_ID,
                         MIR_INVALID_ID, ok_b, abort_b);
        finish_ok(b);
        MIRCheckElisionOptions opts;
        opts.enabled = false;
        const MIRCheckElisionResult r = elide_function_checks(env.module, fn, opts);
        CHECK(r.stats.kept == 1);
        CHECK(fn.check_sites[0].reason == MIRCheckReason::KeptDisabled);
        CHECK(fn.instructions[fn.check_sites[0].condbr_inst].opcode() ==
              MIROpcode::CondBr);
        CHECK(fn.instructions[fn.check_sites[0].fail_call_inst].opcode() ==
              MIROpcode::Call);
    }
    // Analysis bailout keeps every check (fail closed for @checkfree).
    {
        MIRArena arena;
        MIRFunction fn;
        fn.function_type = env.function_type(env.void_t, {});
        MIRBuilder b(arena, env.module, fn);
        const BlockId entry = b.create_block();
        fn.entry_block = entry;
        b.set_block(entry);
        const ValueId cond =
            b.const_bool(env.bool_t, env.module.constants.add_bool(env.bool_t, true));
        const BlockId ok_b = b.create_block();
        const BlockId abort_b = b.create_block();
        emit_check_shape(b, env, cond, env.bool_t, MIRCheckProofKind::None,
                         MIRCheckKind::Bounds, MIR_INVALID_ID, MIR_INVALID_ID,
                         MIR_INVALID_ID, MIR_INVALID_ID, ok_b, abort_b);
        finish_ok(b);
        MIRCheckElisionOptions opts;
        opts.collect_reports = true;
        opts.range_options.max_pops = 0; // force conservative bailout
        const MIRCheckElisionResult r = elide_function_checks(env.module, fn, opts);
        CHECK(r.stats.analysis_bailed);
        CHECK(r.stats.kept == 1);
        CHECK(r.stats.eliminated == 0);
        CHECK(fn.check_sites[0].status == MIRCheckStatus::Kept);
        CHECK(fn.check_sites[0].reason == MIRCheckReason::KeptAnalysisBailed);
        CHECK(fn.check_sites[0].abstract_fact == "analysis=bailed");
        CHECK(fn.instructions[fn.check_sites[0].condbr_inst].opcode() ==
              MIROpcode::CondBr);
        CHECK(!checkfree_survivor_error(env.module, fn).empty());
    }
    return true;
}

static bool test_reports_dedup_and_wrap(CheckEnv& env) {
    MIRArena arena;
    MIRFunction fn;
    fn.function_type = env.function_type(env.void_t, {});
    MIRBuilder b(arena, env.module, fn);
    const BlockId entry = b.create_block();
    fn.entry_block = entry;
    b.set_block(entry);
    const ValueId idx = b.const_int(env.u64, env.uconst(env.u64, 1));
    const ValueId len = b.const_int(env.u64, env.uconst(env.u64, 5));
    const ValueId cmp = b.compare(idx, len, env.binop(MIRBinaryOp::Lt), env.bool_t);
    const BlockId ok_b = b.create_block();
    const BlockId abort_b = b.create_block();
    emit_check_shape(b, env, cmp, env.bool_t, MIRCheckProofKind::Bounds,
                     MIRCheckKind::Bounds, idx, len, MIR_INVALID_ID, env.u64,
                     ok_b, abort_b);
    finish_ok(b);
    fn.check_skipped_overflow_wrap = 2;
    elide_function_checks(env.module, fn);

    MIRCheckReportCollector collector;
    collector.add_function(env.module, fn);
    collector.add_function(env.module, fn); // dedup
    std::ostringstream check_os;
    collector.emit(check_os, false, true);
    const std::string check_text = check_os.str();
    const size_t first = check_text.find("check-report function=");
    CHECK(first != std::string::npos);
    CHECK(check_text.find("check-report function=", first + 1) == std::string::npos);
    CHECK(check_text.find("check-report policy") != std::string::npos);
    CHECK(check_text.find("skipped_overflow=2") != std::string::npos);
    CHECK(check_text.find("summary total=1 eliminated=1 kept=0") != std::string::npos);

    std::ostringstream bce_os;
    collector.emit(bce_os, true, false);
    const std::string bce_text = bce_os.str();
    CHECK(bce_text.find("bce-report function=") != std::string::npos);
    CHECK(bce_text.find("check-report function=") == std::string::npos);
    CHECK(bce_text.find("evidence=") != std::string::npos);
    CHECK(bce_text.find("summary total=1 eliminated=1 kept=0") != std::string::npos);

    std::ostringstream off_os;
    collector.emit(off_os, false, false);
    CHECK(off_os.str().empty());
    return true;
}

static bool test_names() {
    CHECK(std::string(mir_check_kind_name(MIRCheckKind::Bounds)) == "bounds");
    CHECK(std::string(mir_check_kind_name(MIRCheckKind::DivZero)) == "div-zero");
    CHECK(std::string(mir_check_kind_name(MIRCheckKind::DivOverflow)) == "div-overflow");
    CHECK(std::string(mir_check_reason_name(MIRCheckReason::ProvenBounds)) ==
          "proven-bounds");
    CHECK(std::string(mir_check_reason_name(MIRCheckReason::KeptNoProof)) ==
          "kept-no-proof");
    return true;
}

} // namespace

int run_mir_check_tests(int& g_checks) {
    g_check_checks = 0;
    CheckEnv env;
    bool ok = true;
    ok &= test_bounds_eliminated_and_kept(env);
    ok &= test_overflow_neg_and_div_proofs(env);
    ok &= test_reports_dedup_and_wrap(env);
    ok &= test_names();
    g_checks += g_check_checks;
    return ok ? 0 : 1;
}
