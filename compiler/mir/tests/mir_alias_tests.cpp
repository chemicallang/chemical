// Copyright (c) Chemical Language Foundation 2026.
//
// A1.10 alias/access-facts unit tests. Invoked from mir_tests.cpp's main via
// run_mir_alias_tests(g_checks).

#include "compiler/mir/MIR.h"
#include "compiler/mir/MIRAliasFacts.h"
#include "compiler/mir/MIRBuilder.h"
#include "compiler/mir/MIREmitter.h"
#include "compiler/mir/MIRFacts.h"
#include "compiler/mir/MIRRangeAnalysis.h"

#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <iostream>
#include <string>
#include <vector>

using namespace mir;

namespace {

int g_alias_checks = 0;

#define CHECK(x)                                                              \
    do {                                                                      \
        ++g_alias_checks;                                                     \
        if (!(x)) {                                                           \
            std::cerr << "ALIAS FAILED: " << #x << " (" << __FILE__ << ":"    \
                      << __LINE__ << ")\n";                                   \
            return false;                                                     \
        }                                                                     \
    } while (0)

struct AliasEnv {
    MIRModule module;
    TypeId void_t = MIR_INVALID_ID;
    TypeId bool_t = MIR_INVALID_ID;
    TypeId i32 = MIR_INVALID_ID;
    TypeId u32 = MIR_INVALID_ID;
    TypeId i64 = MIR_INVALID_ID;
    TypeId u64 = MIR_INVALID_ID;
    TypeId ptr_i32 = MIR_INVALID_ID;
    TypeId ref_i32 = MIR_INVALID_ID;
    TypeId ref_i32_mut = MIR_INVALID_ID;
    TypeId ref_i64 = MIR_INVALID_ID;
    TypeId ref_i64_mut = MIR_INVALID_ID;
    TypeId arr8_i64 = MIR_INVALID_ID;
    TypeId ref_arr_shared = MIR_INVALID_ID;
    TypeId ref_arr_mut = MIR_INVALID_ID;
    TypeId plain_struct = MIR_INVALID_ID;
    TypeId packed_struct = MIR_INVALID_ID;
    TypeId unsafe_cell = MIR_INVALID_ID;
    TypeId ref_cell = MIR_INVALID_ID;
    TypeId cell = MIR_INVALID_ID;
    TypeId atomic_cell = MIR_INVALID_ID;
    TypeId struct_unsafe = MIR_INVALID_ID;
    TypeId struct_ptr = MIR_INVALID_ID;
    TypeId array_unsafe = MIR_INVALID_ID;
    TypeId recursive_struct = MIR_INVALID_ID;
    TypeId ref_unsafe = MIR_INVALID_ID;
    TypeId ref_struct = MIR_INVALID_ID;
    TypeId ref_recursive = MIR_INVALID_ID;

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

    TypeId make_ptr_like(MIRTypeKind kind, TypeId elem, bool mut) {
        MIRTypeRecord r;
        r.kind = kind;
        r.flags = static_cast<uint8_t>(mut ? TF_MUTABLE : 0);
        r.size = 8;
        r.alignment = 8;
        r.element = elem;
        return module.types.intern(r);
    }

    TypeId make_array(TypeId elem, uint32_t count) {
        MIRTypeRecord r;
        r.kind = MIRTypeKind::Array;
        r.element = elem;
        r.data_count = count;
        r.size = module.types.get(elem).size * count;
        r.alignment = module.types.get(elem).alignment;
        return module.types.intern(r);
    }

    TypeId make_agg(const char* name, MIRTypeKind kind,
                    std::initializer_list<TypeId> field_types) {
        std::vector<MIRFieldInfo> fields;
        uint32_t off = 0;
        for (TypeId ft : field_types) {
            MIRFieldInfo f;
            f.type = ft;
            f.offset = off;
            f.index = static_cast<uint32_t>(fields.size());
            const MIRTypeRecord& fr = module.types.get(ft);
            f.align = fr.alignment;
            fields.push_back(f);
            off += fr.size;
        }
        MIRTypeRecord r;
        r.kind = kind;
        r.data_count = static_cast<uint32_t>(fields.size());
        r.field_index = fields.empty() ? MIR_INVALID_ID
                                       : module.types.append_fields(fields);
        r.size = off;
        r.alignment = 8;
        TypeId id = module.types.push(r);
        module.types.set_name(id, name, static_cast<uint32_t>(std::strlen(name)));
        return id;
    }

    TypeId make_function(TypeId ret, std::initializer_list<TypeId> params) {
        MIRTypeRecord r;
        r.kind = MIRTypeKind::Function;
        r.element = ret;
        r.size = 8;
        r.alignment = 8;
        if (params.size() > 0) {
            std::vector<TypeId> v(params);
            r.data_offset = module.types.append_data(
                v.data(), static_cast<uint32_t>(v.size()));
            r.data_count = static_cast<uint32_t>(v.size());
        }
        return module.types.intern(r);
    }

    SymbolId add_symbol(const char* name, TypeId ftype, bool has_body = true,
                        MIRSymbolKind kind = MIRSymbolKind::Function,
                        MIRLinkage linkage = MIRLinkage::Internal,
                        TypeId c_abi = MIR_INVALID_ID) {
        MIRSymbolRecord rec;
        rec.kind = kind;
        rec.linkage = linkage;
        rec.has_body = has_body;
        rec.type = ftype;
        rec.c_abi_type = c_abi;
        const uint32_t n = static_cast<uint32_t>(std::strlen(name));
        return module.symbols.add(rec, name, n, name, n);
    }

    AliasEnv() {
        MIRTypeRecord vr;
        vr.kind = MIRTypeKind::Void;
        void_t = module.types.intern(vr);
        MIRTypeRecord br;
        br.kind = MIRTypeKind::Bool;
        br.size = 1;
        br.alignment = 1;
        bool_t = module.types.intern(br);
        i32 = make_int(false, 32);
        u32 = make_int(true, 32);
        i64 = make_int(false, 64);
        u64 = make_int(true, 64);
        ptr_i32 = make_ptr_like(MIRTypeKind::Pointer, i32, true);
        ref_i32 = make_ptr_like(MIRTypeKind::Reference, i32, false);
        ref_i32_mut = make_ptr_like(MIRTypeKind::Reference, i32, true);
        ref_i64 = make_ptr_like(MIRTypeKind::Reference, i64, false);
        ref_i64_mut = make_ptr_like(MIRTypeKind::Reference, i64, true);
        arr8_i64 = make_array(i64, 8);
        ref_arr_shared = make_ptr_like(MIRTypeKind::Reference, arr8_i64, false);
        ref_arr_mut = make_ptr_like(MIRTypeKind::Reference, arr8_i64, true);
        plain_struct = make_agg("Plain", MIRTypeKind::Struct, {i32});
        packed_struct = make_agg("Packed", MIRTypeKind::Struct, {i32});
        module.types.update(packed_struct,
                            [](MIRTypeRecord& r) { r.packed = true; });
        unsafe_cell = make_agg("std_stdUnsafeCell__cgs__int",
                               MIRTypeKind::Struct, {i32});
        ref_cell = make_agg("std_stdRefCell__cgs__int", MIRTypeKind::Struct,
                            {i32});
        cell = make_agg("std_stdCell__cgs__int", MIRTypeKind::Struct, {i32});
        atomic_cell = make_agg("std_stdAtomic__cgs__int", MIRTypeKind::Struct,
                               {i32});
        struct_unsafe = make_agg("HasUnsafe", MIRTypeKind::Struct, {unsafe_cell});
        struct_ptr = make_agg("HasPtr", MIRTypeKind::Struct, {ptr_i32});
        array_unsafe = make_array(unsafe_cell, 2);
        ref_unsafe = make_ptr_like(MIRTypeKind::Reference, unsafe_cell, false);
        ref_struct = make_ptr_like(MIRTypeKind::Reference, plain_struct, false);

        MIRTypeRecord nr;
        nr.kind = MIRTypeKind::Struct;
        nr.size = 8;
        nr.alignment = 8;
        recursive_struct = module.types.push(nr);
        module.types.set_name(recursive_struct, "Recursive", 9);
        TypeId self_ref = make_ptr_like(MIRTypeKind::Reference,
                                        recursive_struct, false);
        MIRFieldInfo rf;
        rf.type = self_ref;
        rf.index = 0;
        const uint32_t rf_idx = module.types.append_fields({rf});
        module.types.update(recursive_struct, [&](MIRTypeRecord& r) {
            r.data_count = 1;
            r.field_index = rf_idx;
        });
        ref_recursive = make_ptr_like(MIRTypeKind::Reference,
                                      recursive_struct, false);
    }
};

enum class RefBody { Read, Write, RawCast };

MIRAliasFacts compute_ref_body(AliasEnv& env, const char* name, TypeId ref_type,
                               TypeId value_type, RefBody body,
                               bool has_body = true,
                               MIRSymbolKind kind = MIRSymbolKind::Function,
                               TypeId c_abi = MIR_INVALID_ID,
                               std::string* c_out = nullptr) {
    const TypeId ret = body == RefBody::Read ? value_type : env.void_t;
    const TypeId ftype = env.make_function(ret, {ref_type});
    const SymbolId sym =
        env.add_symbol(name, ftype, has_body, kind, MIRLinkage::Internal, c_abi);
    MIRArena arena;
    MIRFunction fn;
    fn.symbol = sym;
    fn.function_type = ftype;
    MIRBuilder b(arena, env.module, fn);
    const BlockId entry = b.create_block();
    fn.entry_block = entry;
    b.set_block(entry);
    const ValueId p0 = b.param(ref_type);
    if (body == RefBody::Read) {
        const ValueId v = b.load_indirect(p0, value_type);
        b.ret(v);
    } else if (body == RefBody::Write) {
        const ValueId c = b.const_int(value_type,
                                      env.module.constants.add_int(value_type, 7));
        b.store_indirect(p0, c);
        b.ret_void();
    } else {
        const ValueId iv = b.const_int(env.i64, env.module.constants.add_int(env.i64, 0));
        const ValueId raw = b.cast(iv, env.ptr_i32);
        (void) raw;
        b.ret_void();
    }
    MIRAliasFacts facts;
    if (b.ok()) {
        compute_alias_facts(env.module, fn, facts);
        if (c_out != nullptr) {
            std::string err;
            emit_function_c(fn, env.module, *c_out, err);
        }
    }
    return facts;
}

bool test_freeze_and_eligibility(AliasEnv& env) {
    bool fz = true;
    CHECK(miri_type_is_freeze(env.module.types, env.i32));
    CHECK(miri_type_is_freeze(env.module.types, env.bool_t));
    CHECK(miri_type_is_freeze(env.module.types, env.i64));
    CHECK(miri_type_is_freeze(env.module.types, env.arr8_i64));
    CHECK(!miri_type_is_freeze(env.module.types, env.ptr_i32));
    CHECK(!miri_type_is_freeze(env.module.types, env.ref_i32_mut));
    CHECK(miri_type_is_freeze(env.module.types, env.ref_i32));
    CHECK(miri_type_is_freeze(env.module.types, env.plain_struct));
    CHECK(miri_type_is_freeze(env.module.types, env.packed_struct));
    CHECK(!miri_type_is_freeze(env.module.types, env.unsafe_cell));
    CHECK(!miri_type_is_freeze(env.module.types, env.ref_cell));
    CHECK(!miri_type_is_freeze(env.module.types, env.cell));
    CHECK(!miri_type_is_freeze(env.module.types, env.atomic_cell));
    CHECK(!miri_type_is_freeze(env.module.types, env.struct_unsafe));
    CHECK(!miri_type_is_freeze(env.module.types, env.struct_ptr));
    CHECK(!miri_type_is_freeze(env.module.types, env.array_unsafe));
    CHECK(!miri_type_is_freeze(env.module.types, env.ref_recursive));

    CHECK(miri_type_is_alias_eligible(env.module, env.i32, fz) && fz);
    CHECK(miri_type_is_alias_eligible(env.module, env.arr8_i64, fz) && fz);
    CHECK(!miri_type_is_alias_eligible(env.module, env.ref_i32, fz));
    CHECK(!miri_type_is_alias_eligible(env.module, env.plain_struct, fz));
    CHECK(!miri_type_is_alias_eligible(env.module, env.packed_struct, fz));
    CHECK(!miri_type_is_alias_eligible(env.module, env.ptr_i32, fz));
    CHECK(!miri_type_is_alias_eligible(env.module, env.unsafe_cell, fz));
    CHECK(!miri_type_is_alias_eligible(env.module, env.void_t, fz));
    return true;
}

bool test_positive_alias_facts(AliasEnv& env) {
    // shared &[8]i64 read: readonly/nonnull/deref/align/noundef, no noalias
    {
        MIRAliasFacts f = compute_ref_body(env, "read_slice", env.ref_arr_shared,
                                           env.i64, RefBody::Read);
        CHECK(f.computed && !f.disabled && f.abi_safe && f.body_alias_safe);
        CHECK(f.params.size() == 1);
        const MIRAliasValueFact& p = f.params[0];
        CHECK(p.eligible && p.freeze);
        CHECK(!p.noalias);
        CHECK(p.readonly);
        CHECK(p.nonnull);
        CHECK(p.dereferenceable && p.dereferenceable_bytes == 64);
        CHECK(p.alignment == 8);
        CHECK(p.noundef);
        CHECK(f.values.size() == 2);
        CHECK(f.values[0].eligible && f.values[0].nonnull &&
              f.values[0].dereferenceable_bytes == 64);
        MIRAliasValueFact q;
        CHECK(alias_fact_for_param(f, 0, q) && q.readonly);
        CHECK(!alias_fact_for_param(f, 1, q));
        CHECK(alias_fact_for_value(f, 0, q) && q.nonnull);
        CHECK(!alias_fact_for_value(f, 99, q));
    }
    // shared &i32 read
    {
        MIRAliasFacts f = compute_ref_body(env, "read_i32", env.ref_i32,
                                           env.i32, RefBody::Read);
        CHECK(f.abi_safe && f.body_alias_safe);
        CHECK(f.params[0].readonly && !f.params[0].noalias);
        CHECK(f.params[0].nonnull && f.params[0].dereferenceable_bytes == 4);
        CHECK(f.params[0].alignment == 4 && f.params[0].noundef);
    }
    // &mut [8]i64 write: noalias/nonnull/deref/align/noundef, no readonly
    {
        MIRAliasFacts f = compute_ref_body(env, "write_slice", env.ref_arr_mut,
                                           env.i64, RefBody::Write);
        CHECK(f.abi_safe && f.body_alias_safe);
        const MIRAliasValueFact& p = f.params[0];
        CHECK(p.noalias && !p.readonly);
        CHECK(p.nonnull && p.dereferenceable && p.dereferenceable_bytes == 64);
        CHECK(p.alignment == 8 && p.noundef);
    }
    // &mut i32 read-only still exclusive -> noalias, not shared readonly
    {
        MIRAliasFacts f = compute_ref_body(env, "read_mut_i32", env.ref_i32_mut,
                                           env.i32, RefBody::Read);
        CHECK(f.abi_safe && f.body_alias_safe);
        CHECK(f.params[0].noalias && !f.params[0].readonly);
        CHECK(f.params[0].nonnull && f.params[0].dereferenceable_bytes == 4);
    }
    // &mut i32 write
    {
        MIRAliasFacts f = compute_ref_body(env, "write_i32", env.ref_i64_mut,
                                           env.i64, RefBody::Write);
        CHECK(f.params[0].noalias && !f.params[0].readonly);
        CHECK(f.params[0].dereferenceable_bytes == 8);
    }
    return true;
}

bool test_negative_soundness(AliasEnv& env) {
    // Interior-mutable referents and named/packed aggregates get no facts.
    {
        MIRAliasFacts f = compute_ref_body(env, "read_unsafe_cell", env.ref_unsafe,
                                           env.i32, RefBody::Read);
        CHECK(!f.abi_safe);
        CHECK(!f.params[0].eligible);
        CHECK(!f.params[0].readonly && !f.params[0].noalias);
        CHECK(!f.params[0].nonnull && !f.params[0].noundef);
        CHECK(!f.params[0].dereferenceable);
    }
    {
        MIRAliasFacts f = compute_ref_body(env, "read_struct", env.ref_struct,
                                           env.i32, RefBody::Read);
        CHECK(!f.params[0].eligible);
        CHECK(!f.params[0].readonly && !f.params[0].noalias);
        CHECK(!f.params[0].nonnull && !f.params[0].noundef);
    }
    // Raw pointer parameter
    {
        MIRAliasFacts f = compute_ref_body(env, "raw_ptr", env.ptr_i32,
                                           env.i32, RefBody::Read);
        CHECK(!f.abi_safe);
        CHECK(!f.params[0].eligible && !f.params[0].nonnull &&
              !f.params[0].noalias && !f.params[0].readonly &&
              !f.params[0].noundef);
    }
    // Nullable Option<&T>-like aggregate parameter
    {
        const TypeId opt = env.make_agg("std_stdOption__cgs__i32",
                                        MIRTypeKind::Struct, {env.i32, env.bool_t});
        MIRAliasFacts f = compute_ref_body(env, "nullable_opt", opt, env.i32,
                                           RefBody::Read);
        CHECK(!f.abi_safe);
        CHECK(!f.params[0].eligible && !f.params[0].nonnull);
    }
    // Extern / no-body and C ABI symbols never get facts.
    {
        MIRAliasFacts f = compute_ref_body(env, "extern_decl", env.ref_arr_shared,
                                           env.i64, RefBody::Read, false);
        CHECK(!f.abi_safe);
        CHECK(!f.params[0].readonly && !f.params[0].nonnull &&
              !f.params[0].noundef);
    }
    {
        const TypeId ftype = env.make_function(env.void_t, {env.ref_arr_mut});
        MIRAliasFacts f = compute_ref_body(env, "c_abi_fn", env.ref_arr_mut,
                                           env.i64, RefBody::Write, true,
                                           MIRSymbolKind::Function, ftype);
        CHECK(!f.abi_safe);
        CHECK(!f.params[0].noalias && !f.params[0].nonnull);
    }
    {
        const TypeId ftype = env.make_function(env.void_t, {env.ref_arr_mut});
        MIRAliasFacts f = compute_ref_body(env, "external_kind", env.ref_arr_mut,
                                           env.i64, RefBody::Write, true,
                                           MIRSymbolKind::External, ftype);
        CHECK(!f.abi_safe);
        CHECK(!f.params[0].noalias);
    }
    // Raw pointer cast in the body clears all facts (unsafe operation scan).
    {
        MIRAliasFacts f = compute_ref_body(env, "raw_cast_body", env.ref_arr_mut,
                                           env.i64, RefBody::RawCast);
        CHECK(f.abi_safe && !f.body_alias_safe);
        CHECK(!f.params[0].noalias && !f.params[0].readonly &&
              !f.params[0].nonnull && !f.params[0].noundef &&
              !f.params[0].dereferenceable);
    }
    return true;
}

bool test_ranges_and_determinism(AliasEnv& env) {
    // Function returning constant 42, with/without A1.3 range input.
    const TypeId ftype = env.make_function(env.i32, {});
    const SymbolId sym = env.add_symbol("ret42", ftype);
    MIRArena arena;
    MIRFunction fn;
    fn.symbol = sym;
    fn.function_type = ftype;
    MIRBuilder b(arena, env.module, fn);
    const BlockId entry = b.create_block();
    fn.entry_block = entry;
    b.set_block(entry);
    const ValueId c = b.const_int(env.i32, env.module.constants.add_int(env.i32, 42));
    b.ret(c);
    CHECK(b.ok());

    MIRAliasFacts no_range;
    compute_alias_facts(env.module, fn, no_range);
    CHECK(no_range.computed && no_range.abi_safe);
    CHECK(!no_range.has_range_facts);
    CHECK(no_range.return_fact.noundef);
    CHECK(!no_range.return_fact.has_range);
    CHECK(no_range.return_fact.eligible);

    MIRRangeFacts ranges;
    compute_range_facts(env.module, fn, ranges);
    CHECK(ranges.computed && !ranges.bailed_out);
    MIRAliasFacts with_range;
    compute_alias_facts(env.module, fn, with_range, &ranges);
    CHECK(with_range.has_range_facts);
    CHECK(with_range.values[c].has_range);
    int64_t rv = 0;
    CHECK(with_range.values[c].range.constant_i64(rv) && rv == 42);
    CHECK(with_range.return_fact.has_range);
    int64_t rret = 0;
    CHECK(with_range.return_fact.range.constant_i64(rret) && rret == 42);

    // Mismatched range (wrong width) must be rejected.
    MIRRangeFacts bad = ranges;
    bad.values[c].range.bits = 16;
    MIRAliasFacts rejected;
    compute_alias_facts(env.module, fn, rejected, &bad);
    CHECK(!rejected.values[c].has_range);
    CHECK(!rejected.return_fact.has_range);

    // Bailed-out range analysis publishes no ranges.
    MIRRangeFacts bailed = ranges;
    bailed.bailed_out = true;
    MIRAliasFacts no_facts;
    compute_alias_facts(env.module, fn, no_facts, &bailed);
    CHECK(no_facts.range_bailed_out);
    CHECK(!no_facts.has_range_facts);
    CHECK(!no_facts.values[c].has_range);
    CHECK(!no_facts.return_fact.has_range);

    // Determinism / stable hash / report.
    MIRAliasFacts again;
    compute_alias_facts(env.module, fn, again, &ranges);
    CHECK(again.content_hash() == with_range.content_hash());
    MIRAliasFacts changed = with_range;
    changed.return_fact.noundef = false;
    CHECK(changed.content_hash() != with_range.content_hash());
    const std::string report = alias_facts_report(env.module, fn, with_range);
    CHECK(report.find("alias-facts function=ret42") != std::string::npos);
    CHECK(report.find("alias-return function=ret42") != std::string::npos);
    CHECK(report.find("range=i[42,42]") != std::string::npos);
    return true;
}

bool test_multi_refs_and_return_ref(AliasEnv& env) {
    // Returning &T disables noalias/readonly but keeps nonnull/deref/align/
    // noundef on the parameter and return.
    {
        const TypeId ftype = env.make_function(env.ref_i32, {env.ref_i32});
        const SymbolId sym = env.add_symbol("alias_id_ref", ftype);
        MIRArena arena;
        MIRFunction fn;
        fn.symbol = sym;
        fn.function_type = ftype;
        MIRBuilder b(arena, env.module, fn);
        const BlockId entry = b.create_block();
        fn.entry_block = entry;
        b.set_block(entry);
        const ValueId p0 = b.param(env.ref_i32);
        b.ret(p0);
        CHECK(b.ok());
        MIRAliasFacts f;
        compute_alias_facts(env.module, fn, f);
        CHECK(f.abi_safe && !f.body_alias_safe);
        CHECK(f.params[0].nonnull && f.params[0].dereferenceable_bytes == 4);
        CHECK(!f.params[0].readonly && !f.params[0].noalias);
        CHECK(f.return_fact.eligible && f.return_fact.nonnull);
    }
    // Two exclusive &mut parameters: each may be accessed; noalias on both.
    {
        const TypeId ftype =
            env.make_function(env.void_t, {env.ref_i32_mut, env.ref_i32_mut});
        const SymbolId sym = env.add_symbol("alias_two_mut", ftype);
        MIRArena arena;
        MIRFunction fn;
        fn.symbol = sym;
        fn.function_type = ftype;
        MIRBuilder b(arena, env.module, fn);
        const BlockId entry = b.create_block();
        fn.entry_block = entry;
        b.set_block(entry);
        const ValueId a = b.param(env.ref_i32_mut);
        const ValueId c = b.param(env.ref_i32_mut);
        const ValueId one = b.const_int(env.i32, env.module.constants.add_int(env.i32, 1));
        const ValueId two = b.const_int(env.i32, env.module.constants.add_int(env.i32, 2));
        const ValueId la = b.load_indirect(a, env.i32);
        (void) la;
        b.store_indirect(a, one);
        const ValueId lc = b.load_indirect(c, env.i32);
        (void) lc;
        b.store_indirect(c, two);
        b.ret_void();
        CHECK(b.ok());
        MIRAliasFacts f;
        compute_alias_facts(env.module, fn, f);
        CHECK(f.abi_safe && f.body_alias_safe);
        CHECK(f.params[0].noalias && f.params[1].noalias);
        CHECK(!f.params[0].readonly && !f.params[1].readonly);
    }
    return true;
}

bool test_c_emitter_and_rollback(AliasEnv& env) {
    std::string c_mut;
    MIRAliasFacts fm = compute_ref_body(env, "c_write_slice", env.ref_arr_mut,
                                        env.i64, RefBody::Write, true,
                                        MIRSymbolKind::Function, MIR_INVALID_ID,
                                        &c_mut);
    CHECK(fm.params[0].noalias);
    CHECK(c_mut.find("restrict") != std::string::npos);
    CHECK(c_mut.find("(*restrict __chx_a0)[8]") != std::string::npos);

    std::string c_shared;
    compute_ref_body(env, "c_read_slice", env.ref_arr_shared, env.i64,
                     RefBody::Read, true, MIRSymbolKind::Function,
                     MIR_INVALID_ID, &c_shared);
    CHECK(c_shared.find("restrict") == std::string::npos);

    std::string c_unsafe;
    compute_ref_body(env, "c_unsafe_cell", env.ref_unsafe, env.i32,
                     RefBody::Read, true, MIRSymbolKind::Function,
                     MIR_INVALID_ID, &c_unsafe);
    CHECK(c_unsafe.find("restrict") == std::string::npos);

    // Rollback toggle: disabled path publishes no facts and emits no restrict.
    setenv("CHEM_DISABLE_ALIAS_FACTS", "1", 1);
    CHECK(miri_alias_facts_disabled());
    std::string c_disabled;
    MIRAliasFacts fd = compute_ref_body(env, "c_disabled", env.ref_arr_mut,
                                        env.i64, RefBody::Write, true,
                                        MIRSymbolKind::Function, MIR_INVALID_ID,
                                        &c_disabled);
    CHECK(fd.disabled && !fd.params.empty());
    CHECK(!fd.params[0].noalias && !fd.params[0].nonnull &&
          !fd.params[0].noundef);
    MIRAliasValueFact q;
    CHECK(!alias_fact_for_param(fd, 0, q));
    CHECK(c_disabled.find("restrict") == std::string::npos);
    unsetenv("CHEM_DISABLE_ALIAS_FACTS");
    CHECK(!miri_alias_facts_disabled());
    return true;
}

} // namespace

int run_mir_alias_tests(int& checks) {
    AliasEnv env;
    bool ok = true;
    ok = test_freeze_and_eligibility(env) && ok;
    ok = test_positive_alias_facts(env) && ok;
    ok = test_negative_soundness(env) && ok;
    ok = test_ranges_and_determinism(env) && ok;
    ok = test_multi_refs_and_return_ref(env) && ok;
    ok = test_c_emitter_and_rollback(env) && ok;
    checks += g_alias_checks;
    return ok ? 0 : 1;
}
