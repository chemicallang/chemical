// Copyright (c) Chemical Language Foundation 2026.
//
// A1.26 layout facts + solver unit tests. Invoked from mir_tests.cpp's main via
// run_mir_layout_facts_tests(g_checks).

#include "compiler/mir/MIR.h"
#include "compiler/mir/MIRLayout.h"
#include "compiler/mir/MIRLayoutFacts.h"

#include <cstdint>
#include <cstring>
#include <iostream>
#include <string>
#include <vector>

using namespace mir;

namespace {

int g_layout_checks = 0;

#define CHECK(x)                                                               \
    do {                                                                       \
        ++g_layout_checks;                                                     \
        if (!(x)) {                                                           \
            std::cerr << "LAYOUT FAILED: " << #x << " (" << __FILE__ << ":"    \
                      << __LINE__ << ")\n";                                    \
            return false;                                                      \
        }                                                                      \
    } while (0)

struct FieldSpec {
    const char* name;
    TypeId type;
    uint32_t align = 0;
    MIRFieldKind kind = MIRFieldKind::Direct;
    uint8_t flags = MFF_NONE;
};

struct LayoutEnv {
    MIRModule module;
    TypeId void_t = MIR_INVALID_ID;
    TypeId bool_t = MIR_INVALID_ID;
    TypeId u8 = MIR_INVALID_ID;
    TypeId i8 = MIR_INVALID_ID;
    TypeId char_t = MIR_INVALID_ID;
    TypeId u16 = MIR_INVALID_ID;
    TypeId i16 = MIR_INVALID_ID;
    TypeId i32 = MIR_INVALID_ID;
    TypeId u32 = MIR_INVALID_ID;
    TypeId i64 = MIR_INVALID_ID;
    TypeId u64 = MIR_INVALID_ID;
    TypeId f64 = MIR_INVALID_ID;
    TypeId opaque = MIR_INVALID_ID;
    TypeId ptr_i32 = MIR_INVALID_ID;
    TypeId ref_i32 = MIR_INVALID_ID;
    TypeId ref_i32_mut = MIR_INVALID_ID;
    TypeId range_i32 = MIR_INVALID_ID;

    TypeId make_int(bool is_unsigned, uint32_t bits, MIRIntKind ik,
                    bool distinct = false) {
        MIRTypeRecord r;
        r.kind = MIRTypeKind::Int;
        r.flags = static_cast<uint8_t>(is_unsigned ? 0 : TF_SIGNED);
        r.size = bits / 8;
        r.alignment = r.size;
        r.decl = is_unsigned ? 1u : 0u;
        r.element = bits;
        r.int_kind = static_cast<uint8_t>(ik);
        if (distinct) {
            r.decl = 0x1234u;
            r.element = MIR_INVALID_ID;
        }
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
                    const std::vector<FieldSpec>& fields,
                    uint32_t explicit_align = 0, bool packed = false,
                    bool transparent = false) {
        MIRTypeRecord r;
        r.kind = kind;
        r.explicit_alignment = explicit_align;
        r.packed = packed;
        r.transparent = transparent;
        r.data_count = static_cast<uint32_t>(fields.size());
        std::vector<MIRFieldInfo> fs;
        fs.reserve(fields.size());
        for (const FieldSpec& f : fields) {
            MIRFieldInfo fi;
            fi.type = f.type;
            fi.kind = static_cast<uint8_t>(f.kind);
            fi.flags = f.flags;
            fi.align = f.align;
            fi.index = static_cast<uint32_t>(fs.size());
            fi.name_length = static_cast<uint32_t>(std::strlen(f.name));
            fi.name_offset =
                module.types.append_field_name(f.name, fi.name_length);
            fs.push_back(fi);
        }
        r.field_index =
            fs.empty() ? MIR_INVALID_ID : module.types.append_fields(fs);
        const TypeId id = module.types.push(r);
        if (name != nullptr && name[0] != '\0') {
            module.types.set_name(id, name,
                                  static_cast<uint32_t>(std::strlen(name)));
        }
        compute_aggregate_layout(module.types, id, explicit_align);
        return id;
    }

    TypeId make_option_variant(const char* name, TypeId payload) {
        const TypeId case_some =
            make_agg(nullptr, MIRTypeKind::Struct,
                     {{"value", payload, 0, MIRFieldKind::VariantParam}});
        const TypeId case_none =
            make_agg(nullptr, MIRTypeKind::Struct, {});
        return make_agg(name, MIRTypeKind::Variant,
                        {{"__chx__vt_621827", i32, 0,
                          MIRFieldKind::VariantTag},
                         {"Some", case_some, 0, MIRFieldKind::VariantCase},
                         {"None", case_none, 0, MIRFieldKind::VariantCase}});
    }

    LayoutEnv() {
        MIRTypeRecord vr;
        vr.kind = MIRTypeKind::Void;
        vr.size = 0;
        vr.alignment = 1;
        void_t = module.types.intern(vr);
        MIRTypeRecord br;
        br.kind = MIRTypeKind::Bool;
        br.size = 1;
        br.alignment = 1;
        bool_t = module.types.intern(br);
        u8 = make_int(true, 8, IK_U8);
        i8 = make_int(false, 8, IK_I8);
        char_t = make_int(false, 8, IK_CHAR, true);
        u16 = make_int(true, 16, IK_U16);
        i16 = make_int(false, 16, IK_I16);
        i32 = make_int(false, 32, IK_I32);
        u32 = make_int(true, 32, IK_U32);
        i64 = make_int(false, 64, IK_I64);
        u64 = make_int(true, 64, IK_U64);
        MIRTypeRecord fr;
        fr.kind = MIRTypeKind::Float;
        fr.size = 8;
        fr.alignment = 8;
        f64 = module.types.intern(fr);
        MIRTypeRecord orr;
        orr.kind = MIRTypeKind::Opaque;
        orr.size = 0;
        orr.alignment = 1;
        opaque = module.types.intern(orr);
        ptr_i32 = make_ptr_like(MIRTypeKind::Pointer, i32, true);
        ref_i32 = make_ptr_like(MIRTypeKind::Reference, i32, false);
        ref_i32_mut = make_ptr_like(MIRTypeKind::Reference, i32, true);
        range_i32 = make_int(false, 32, IK_INT, true);
    }
};

bool test_primitives_and_niches(LayoutEnv& env) {
    // bool: 0/1 valid, 2..255 invalid.
    MIRLayoutFacts bf;
    CHECK(compute_layout_facts(env.module, env.bool_t, bf));
    CHECK(bf.complete && bf.size_known && bf.alignment_known);
    CHECK(bf.size == 1 && bf.alignment == 1);
    CHECK(bf.niche.validity_kind == MIRValidityKind::Bool);
    CHECK(bf.niche.has_valid_range && bf.niche.valid_range.bits == 8 &&
          bf.niche.valid_range.is_unsigned &&
          bf.niche.valid_range.unsigned_lo == 0 &&
          bf.niche.valid_range.unsigned_hi == 1);
    CHECK(bf.niche.valid_value_count == 2);
    CHECK(bf.niche.kind == MIRNicheKind::BoolInvalidValues);
    CHECK(bf.niche.niche_count == 254);
    CHECK(bf.niche.has_niche_value && bf.niche.niche_value_bits == 2);
    CHECK(bf.has_niche());

    // i32: full range, no niche.
    MIRLayoutFacts i32f;
    CHECK(compute_layout_facts(env.module, env.i32, i32f));
    CHECK(i32f.size == 4 && i32f.alignment == 4);
    CHECK(i32f.niche.validity_kind == MIRValidityKind::IntegerRange);
    CHECK(i32f.niche.has_valid_range);
    CHECK(i32f.niche.valid_range.signed_lo == INT32_MIN &&
          i32f.niche.valid_range.signed_hi == INT32_MAX);
    CHECK(i32f.niche.valid_value_count == 4294967296ull);
    CHECK(i32f.niche.kind == MIRNicheKind::None && i32f.niche.niche_count == 0);
    CHECK(!i32f.has_niche());

    // unsigned full range too.
    MIRLayoutFacts u8f;
    CHECK(compute_layout_facts(env.module, env.u8, u8f));
    CHECK(u8f.niche.validity_kind == MIRValidityKind::IntegerRange);
    CHECK(u8f.niche.valid_range.is_unsigned &&
          u8f.niche.valid_range.unsigned_hi == 255);
    CHECK(u8f.niche.valid_value_count == 256);
    CHECK(u8f.niche.kind == MIRNicheKind::None);

    // float / raw pointer / function / opaque / void have no niche.
    MIRLayoutFacts ff;
    CHECK(compute_layout_facts(env.module, env.f64, ff));
    CHECK(ff.size == 8 && !ff.has_niche());
    MIRLayoutFacts pf;
    CHECK(compute_layout_facts(env.module, env.ptr_i32, pf));
    CHECK(pf.size == 8 && !pf.has_niche());
    CHECK(pf.niche.validity_kind == MIRValidityKind::Unknown);
    MIRLayoutFacts of;
    CHECK(!compute_layout_facts(env.module, env.opaque, of));
    CHECK(!of.complete && !of.size_known && !of.alignment_known);
    CHECK(!of.has_niche());
    MIRLayoutFacts vf;
    CHECK(compute_layout_facts(env.module, env.void_t, vf));
    CHECK(vf.complete && vf.size == 0 && !vf.has_niche());

    // non-null references carry a 1-pattern niche.
    MIRLayoutFacts rf;
    CHECK(compute_layout_facts(env.module, env.ref_i32, rf));
    CHECK(rf.size == 8 && rf.alignment == 8);
    CHECK(rf.niche.validity_kind == MIRValidityKind::NonNullPointer);
    CHECK(rf.niche.kind == MIRNicheKind::NonNullReference);
    CHECK(rf.niche.niche_count == 1 && rf.niche.has_niche_value &&
          rf.niche.niche_value_bits == 0);
    MIRLayoutFacts rmf;
    CHECK(compute_layout_facts(env.module, env.ref_i32_mut, rmf));
    CHECK(rmf.niche.kind == MIRNicheKind::NonNullReference);
    CHECK(!rmf.freeze); // mutable reference is not freeze

    // invalid type id is conservatively incomplete.
    MIRLayoutFacts badf;
    CHECK(!compute_layout_facts(env.module, 99999u, badf));
    CHECK(!badf.complete && !badf.size_known && !badf.has_niche());
    return true;
}

bool test_range_and_enum_hints(LayoutEnv& env) {
    // finite enum hint with dense member count 4 on a signed i32-like enum.
    MIRLayoutAnalysisOptions opts;
    MIRLayoutHint eh;
    eh.type = env.range_i32;
    eh.finite_enum = true;
    eh.enum_member_count = 4;
    opts.hints.push_back(eh);

    MIRLayoutFacts ef;
    CHECK(compute_layout_facts(env.module, env.range_i32, ef, &opts));
    CHECK(ef.niche.validity_kind == MIRValidityKind::FiniteEnum);
    CHECK(ef.niche.has_valid_range && ef.niche.valid_range.bits == 32 &&
          !ef.niche.valid_range.is_unsigned &&
          ef.niche.valid_range.signed_lo == 0 &&
          ef.niche.valid_range.signed_hi == 3);
    CHECK(ef.niche.valid_value_count == 4);
    CHECK(ef.niche.kind == MIRNicheKind::FiniteEnum);
    CHECK(ef.niche.niche_count == 4294967292ull);
    CHECK(ef.niche.has_niche_value && ef.niche.niche_value_bits == 4);

    // default facts (no hint) for the same type has no niche.
    MIRLayoutFacts ef_default;
    CHECK(compute_layout_facts(env.module, env.range_i32, ef_default));
    CHECK(ef_default.niche.kind == MIRNicheKind::None);

    // explicit range hint on u8: [0, 9] leaves 246 invalid patterns.
    MIRLayoutAnalysisOptions ropts;
    MIRLayoutHint rh;
    rh.type = env.u8;
    rh.has_valid_range = true;
    rh.valid_range.known = true;
    rh.valid_range.bits = 8;
    rh.valid_range.is_unsigned = true;
    rh.valid_range.unsigned_lo = 0;
    rh.valid_range.unsigned_hi = 9;
    ropts.hints.push_back(rh);
    MIRLayoutFacts u8r;
    CHECK(compute_layout_facts(env.module, env.u8, u8r, &ropts));
    CHECK(u8r.niche.validity_kind == MIRValidityKind::IntegerRange);
    CHECK(u8r.niche.kind == MIRNicheKind::IntegerRange);
    CHECK(u8r.niche.valid_value_count == 10);
    CHECK(u8r.niche.niche_count == 246);
    CHECK(u8r.niche.has_niche_value && u8r.niche.niche_value_bits == 10);

    // signed range [-2, 2] on i8: 5 valid, 251 invalid, niche = 3.
    MIRLayoutAnalysisOptions sopts;
    MIRLayoutHint sh;
    sh.type = env.i8;
    sh.has_valid_range = true;
    sh.valid_range.known = true;
    sh.valid_range.bits = 8;
    sh.valid_range.is_unsigned = false;
    sh.valid_range.signed_lo = -2;
    sh.valid_range.signed_hi = 2;
    sopts.hints.push_back(sh);
    MIRLayoutFacts i8r;
    CHECK(compute_layout_facts(env.module, env.i8, i8r, &sopts));
    CHECK(i8r.niche.valid_value_count == 5);
    CHECK(i8r.niche.niche_count == 251);
    CHECK(i8r.niche.has_niche_value && i8r.niche.niche_value_bits == 3);

    // mismatched hint (wrong width/signedness) is ignored conservatively.
    MIRLayoutAnalysisOptions badopts;
    MIRLayoutHint bh;
    bh.type = env.u8;
    bh.has_valid_range = true;
    bh.valid_range.known = true;
    bh.valid_range.bits = 16; // mismatch
    bh.valid_range.is_unsigned = true;
    bh.valid_range.unsigned_hi = 9;
    badopts.hints.push_back(bh);
    MIRLayoutFacts badh;
    CHECK(compute_layout_facts(env.module, env.u8, badh, &badopts));
    CHECK(badh.niche.kind == MIRNicheKind::None);
    CHECK(badh.niche.valid_value_count == 256);

    // full finite-enum hint yields no niche.
    MIRLayoutAnalysisOptions fullopts;
    MIRLayoutHint fh;
    fh.type = env.u8;
    fh.finite_enum = true;
    fh.enum_member_count = 256;
    fullopts.hints.push_back(fh);
    MIRLayoutFacts fullf;
    CHECK(compute_layout_facts(env.module, env.u8, fullf, &fullopts));
    CHECK(fullf.niche.kind == MIRNicheKind::None && fullf.niche.niche_count == 0);
    return true;
}

bool test_aggregate_facts(LayoutEnv& env) {
    const TypeId u64_arr3 = env.make_array(env.u64, 3);
    const TypeId plain =
        env.make_agg("Plain", MIRTypeKind::Struct,
                     {{"a", env.char_t}, {"b", env.i32}, {"c", env.char_t}});
    const TypeId packed =
        env.make_agg("Packed", MIRTypeKind::Struct,
                     {{"a", env.char_t}, {"b", env.i32}, {"c", env.char_t}},
                     0, true, false);
    const TypeId transparent =
        env.make_agg("Transparent", MIRTypeKind::Struct, {{"value", env.i32}},
                     0, false, true);
    const TypeId over_aligned =
        env.make_agg("OverAligned", MIRTypeKind::Struct, {{"value", env.i32}},
                     64);
    const TypeId union_t = env.make_agg(
        "UPlain", MIRTypeKind::Union, {{"a", env.char_t}, {"b", env.i32}});

    MIRLayoutFacts f;
    CHECK(compute_layout_facts(env.module, plain, f));
    CHECK(f.complete && f.size == 12 && f.alignment == 4);
    CHECK(f.field_count == 3 && f.fields.size() == 3);
    CHECK(f.padding_bytes == 6);
    CHECK(f.fields[0].name == "a" && f.fields[0].offset == 0 &&
          f.fields[0].size == 1 && f.fields[0].padding_before == 0);
    CHECK(f.fields[1].name == "b" && f.fields[1].offset == 4 &&
          f.fields[1].size == 4 && f.fields[1].padding_before == 3);
    CHECK(f.fields[2].name == "c" && f.fields[2].offset == 8 &&
          f.fields[2].size == 1 && f.fields[2].padding_before == 0);
    CHECK(f.repr == MIRLayoutReprKind::Default && !f.packed && !f.transparent);
    CHECK(f.freeze && !f.interior_mutability && !f.recursive);
    CHECK(!f.has_niche());

    MIRLayoutFacts pf;
    CHECK(compute_layout_facts(env.module, packed, pf));
    CHECK(pf.size == 6 && pf.alignment == 1);
    CHECK(pf.packed && pf.repr == MIRLayoutReprKind::Packed);
    CHECK(pf.fields[0].offset == 0 && pf.fields[1].offset == 1 &&
          pf.fields[2].offset == 5);
    CHECK(pf.fields[1].alignment == 1 && pf.fields[1].natural_alignment == 4);
    CHECK(pf.padding_bytes == 0);
    CHECK(!pf.has_niche());

    MIRLayoutFacts tf;
    CHECK(compute_layout_facts(env.module, transparent, tf));
    CHECK(tf.size == 4 && tf.alignment == 4 && tf.transparent);
    CHECK(tf.repr == MIRLayoutReprKind::Transparent);
    CHECK(tf.field_count == 1 && tf.fields[0].offset == 0);
    CHECK(!tf.has_niche());

    MIRLayoutFacts oaf;
    CHECK(compute_layout_facts(env.module, over_aligned, oaf));
    CHECK(oaf.size == 64 && oaf.alignment == 64 &&
          oaf.explicit_alignment == 64);
    CHECK(oaf.padding_bytes == 60);

    MIRLayoutFacts uf;
    CHECK(compute_layout_facts(env.module, union_t, uf));
    CHECK(uf.size == 4 && uf.alignment == 4 && uf.field_count == 2);
    CHECK(uf.fields[0].offset == 0 && uf.fields[1].offset == 0);
    CHECK(uf.padding_bytes == 0);
    CHECK(!uf.has_niche());

    // Array stride facts.
    MIRLayoutFacts af;
    CHECK(compute_layout_facts(env.module, u64_arr3, af));
    CHECK(af.complete && af.is_array && af.size == 24 && af.alignment == 8);
    CHECK(af.element_type == env.u64 && af.array_length == 3);
    CHECK(af.element_size == 8 && af.element_alignment == 8);
    CHECK(af.array_stride == 8);
    CHECK(!af.has_niche());

    // Box / NonNull-like wrappers get the non-null pointer niche.
    const TypeId box = env.make_agg("std_stdBox__cgs__i32",
                                    MIRTypeKind::Struct,
                                    {{"ptr", env.ptr_i32}});
    MIRLayoutFacts boxf;
    CHECK(compute_layout_facts(env.module, box, boxf));
    CHECK(boxf.size == 8 && boxf.alignment == 8);
    CHECK(boxf.niche.validity_kind == MIRValidityKind::NonNullPointer);
    CHECK(boxf.niche.kind == MIRNicheKind::NonNullBox);
    CHECK(boxf.niche.niche_count == 1 && boxf.niche.niche_value_bits == 0);
    CHECK(!boxf.interior_mutability);

    const TypeId nonnull = env.make_agg("std_stdNonNull__cgs__i32",
                                        MIRTypeKind::Struct,
                                        {{"ptr", env.ptr_i32}});
    MIRLayoutFacts nnf;
    CHECK(compute_layout_facts(env.module, nonnull, nnf));
    CHECK(nnf.niche.kind == MIRNicheKind::NonNullBox);

    // A custom single-pointer wrapper is only non-null when explicitly opted.
    const TypeId custom = env.make_agg("MyHandle", MIRTypeKind::Struct,
                                       {{"ptr", env.ptr_i32}});
    MIRLayoutFacts cf;
    CHECK(compute_layout_facts(env.module, custom, cf));
    CHECK(!cf.has_niche());
    MIRLayoutAnalysisOptions copt;
    copt.nonnull_wrappers.push_back(custom);
    MIRLayoutFacts cf2;
    CHECK(compute_layout_facts(env.module, custom, cf2, &copt));
    CHECK(cf2.niche.kind == MIRNicheKind::NonNullBox);

    // interior-mutable wrappers never get a niche.
    const TypeId unsafe_cell = env.make_agg(
        "std_stdUnsafeCell__cgs__i32", MIRTypeKind::Struct,
        {{"value", env.i32}});
    const TypeId ref_cell = env.make_agg(
        "std_stdRefCell__cgs__i32", MIRTypeKind::Struct,
        {{"state", env.i32}, {"value", unsafe_cell}});
    MIRLayoutFacts ucf;
    CHECK(compute_layout_facts(env.module, unsafe_cell, ucf));
    CHECK(ucf.interior_mutability && !ucf.has_niche());
    MIRLayoutFacts rcf;
    CHECK(compute_layout_facts(env.module, ref_cell, rcf));
    CHECK(rcf.size == 8 && rcf.alignment == 4);
    CHECK(rcf.interior_mutability && !rcf.has_niche());

    // volatile field marks the aggregate conservatively (and gets no niche).
    const TypeId volt = env.make_agg(
        "VolatileHolder", MIRTypeKind::Struct,
        {{"v", env.i32, 0, MIRFieldKind::Direct, MFF_VOLATILE}});
    MIRLayoutFacts vf;
    CHECK(compute_layout_facts(env.module, volt, vf));
    CHECK(vf.volatile_field && vf.fields.size() == 1 &&
          vf.fields[0].volatile_field);
    CHECK(!vf.has_niche());

    // Recursive struct: terminates, marks recursive, no niche.
    MIRTypeRecord nr;
    nr.kind = MIRTypeKind::Struct;
    nr.size = 0;
    nr.alignment = 1;
    const TypeId node = env.module.types.push(nr);
    env.module.types.set_name(node, "Node", 4);
    const TypeId node_ref =
        env.make_ptr_like(MIRTypeKind::Reference, node, false);
    std::vector<MIRFieldInfo> nfs;
    MIRFieldInfo nfi;
    nfi.type = node_ref;
    nfi.name_length = 4;
    nfi.name_offset = env.module.types.append_field_name("next", 4);
    nfs.push_back(nfi);
    const uint32_t nfi_idx = env.module.types.append_fields(nfs);
    env.module.types.update(node, [&](MIRTypeRecord& r) {
        r.data_count = 1;
        r.field_index = nfi_idx;
    });
    compute_aggregate_layout(env.module.types, node);
    MIRLayoutFacts recf;
    CHECK(compute_layout_facts(env.module, node, recf));
    CHECK(recf.complete && recf.size == 8 && recf.alignment == 8);
    CHECK(recf.recursive && !recf.has_niche());
    CHECK(!recf.freeze);

    // Deep nesting respects max_depth and terminates conservatively.
    TypeId deep = env.bool_t;
    for (int i = 0; i < 40; ++i) {
        const std::string n = "Deep" + std::to_string(i);
        deep = env.make_agg(n.c_str(), MIRTypeKind::Struct, {{"x", deep}});
    }
    MIRLayoutAnalysisOptions dopts;
    dopts.max_depth = 8;
    MIRLayoutFacts df;
    CHECK(compute_layout_facts(env.module, deep, df, &dopts));
    CHECK(df.complete && df.depth_capped && !df.has_niche());
    return true;
}

bool test_option_layouts_default_and_niche(LayoutEnv& env) {
    const TypeId box = env.make_agg("std_stdBox__cgs__i32",
                                    MIRTypeKind::Struct,
                                    {{"ptr", env.ptr_i32}});
    const TypeId string_like = env.make_agg(
        "std_stdstring__fake", MIRTypeKind::Struct,
        {{"storage", env.make_array(env.u64, 3)}, {"state", env.char_t}});
    const TypeId vector_like = env.make_agg(
        "std_stdvector__fake", MIRTypeKind::Struct,
        {{"ptr", env.ptr_i32}, {"size", env.u64}, {"cap", env.u64}});
    const TypeId char_arr32 = env.make_array(env.char_t, 32);
    const TypeId function_like = env.make_agg(
        "std_stdfunction__fake", MIRTypeKind::Struct,
        {{"fn_ptr", env.ptr_i32},
         {"data_ptr", env.ptr_i32},
         {"buffer", char_arr32},
         {"dtor", env.ptr_i32},
         {"is_heap", env.char_t},
         {"alloc_base", env.ptr_i32}},
        16);
    const TypeId unsafe_cell = env.make_agg(
        "std_stdUnsafeCell__cgs__i32", MIRTypeKind::Struct,
        {{"value", env.i32}});
    const TypeId ref_cell = env.make_agg(
        "std_stdRefCell__cgs__i32", MIRTypeKind::Struct,
        {{"state", env.i32}, {"value", unsafe_cell}});
    const TypeId packed = env.make_agg(
        "Packed", MIRTypeKind::Struct,
        {{"a", env.char_t}, {"b", env.i32}, {"c", env.char_t}}, 0, true);
    const TypeId transparent = env.make_agg(
        "Transparent", MIRTypeKind::Struct, {{"value", env.i32}}, 0, false,
        true);
    const TypeId plain =
        env.make_agg("Plain", MIRTypeKind::Struct,
                     {{"a", env.char_t}, {"b", env.i32}, {"c", env.char_t}});

    MIRLayoutFacts slf, vlf, flf, rcf, pf, tf, plf;
    CHECK(compute_layout_facts(env.module, string_like, slf));
    CHECK(slf.size == 32 && slf.alignment == 8);
    CHECK(compute_layout_facts(env.module, vector_like, vlf));
    CHECK(vlf.size == 24 && vlf.alignment == 8);
    CHECK(compute_layout_facts(env.module, function_like, flf));
    CHECK(flf.size == 80 && flf.alignment == 16 && flf.explicit_alignment == 16);
    CHECK(compute_layout_facts(env.module, ref_cell, rcf));
    CHECK(compute_layout_facts(env.module, packed, pf));
    CHECK(compute_layout_facts(env.module, transparent, tf));
    CHECK(compute_layout_facts(env.module, plain, plf));

    MIRLayoutSolverOptions defaults;
    MIRLayoutPlan plan;

    // Defaults are byte-identical to constructing the real MIR variant.
    struct Case {
        TypeId payload;
        const char* name;
    };
    const Case cases[] = {
        {env.bool_t, "bool"},       {env.i32, "i32"},
        {env.ref_i32, "ref"},       {box, "box"},
        {string_like, "string"},    {function_like, "function"},
        {ref_cell, "refcell"},      {env.char_t, "char"},
    };
    for (const Case& c : cases) {
        const TypeId actual = env.make_option_variant(c.name, c.payload);
        const MIRTypeRecord& ar = env.module.types.get(actual);
        MIRLayoutFacts af;
        CHECK(compute_layout_facts(env.module, actual, af));
        CHECK(af.kind == MIRTypeKind::Variant);
        CHECK(af.has_variant_tag && af.variant_tag_offset == 0 &&
              af.variant_tag_size == 4 && af.variant_tag_type == env.i32);
        CHECK(af.variant_case_count == 2);
        CHECK(af.fields.size() == 3);
        CHECK(af.fields[0].kind == static_cast<uint8_t>(MIRFieldKind::VariantTag));
        CHECK(af.fields[1].kind == static_cast<uint8_t>(MIRFieldKind::VariantCase));
        CHECK(af.fields[2].kind == static_cast<uint8_t>(MIRFieldKind::VariantCase));
        CHECK(!af.has_niche());

        CHECK(solve_option_layout(env.module, c.payload, defaults, plan));
        CHECK(!plan.declined && plan.complete && plan.size_known &&
              plan.alignment_known);
        CHECK(plan.option_like && plan.tagged && !plan.uses_niche);
        CHECK(plan.size == ar.size && plan.alignment == ar.alignment);
        CHECK(plan.payload_offset == af.fields[1].offset);
        CHECK(plan.tag_offset == 0 && plan.tag_size == 4 &&
              plan.tag_alignment == 4);
        CHECK(plan.niche_count == 0 && plan.niche_kind == MIRNicheKind::None);

        // solve_type_layout reports the existing variant layout unchanged.
        MIRLayoutPlan tplan;
        CHECK(solve_type_layout(env.module, actual, defaults, tplan));
        CHECK(!tplan.declined && tplan.complete && !tplan.option_like);
        CHECK(tplan.size == ar.size && tplan.alignment == ar.alignment);
        CHECK(!tplan.uses_niche && !tplan.tagged);
    }

    // Exact P0.6 snapshot values for Option-like wrappers (LP64).
    struct Snap {
        TypeId payload;
        uint32_t size;
        uint32_t align;
        uint32_t payload_off;
    };
    const Snap snaps[] = {
        {env.ref_i32, 16, 8, 8},
        {env.ref_i32_mut, 16, 8, 8},
        {env.ptr_i32, 16, 8, 8},
        {box, 16, 8, 8},
        {string_like, 40, 8, 8},
        {function_like, 96, 16, 16},
        {vector_like, 32, 8, 8},
        {env.i32, 8, 4, 4},
        {env.u8, 8, 4, 4},
        {env.bool_t, 8, 4, 4},
        {env.char_t, 8, 4, 4},
        {ref_cell, 12, 4, 4},
        {plain, 16, 4, 4},
        {packed, 12, 4, 4},
        {transparent, 8, 4, 4},
    };
    for (const Snap& s : snaps) {
        CHECK(solve_option_layout(env.module, s.payload, defaults, plan));
        CHECK(plan.size == s.size && plan.alignment == s.align &&
              plan.payload_offset == s.payload_off);
        CHECK(plan.tagged && !plan.uses_niche);
    }

    // Niches enabled: bool / Box become tagless; reference stays tagged
    // unless the non-null reference ABI opt-in is also set.
    MIRLayoutSolverOptions niches;
    niches.enable_niches = true;
    CHECK(solve_option_layout(env.module, env.bool_t, niches, plan));
    CHECK(plan.tagged == false && plan.uses_niche);
    CHECK(plan.size == 1 && plan.alignment == 1);
    CHECK(plan.niche_kind == MIRNicheKind::BoolInvalidValues);
    CHECK(plan.niche_count == 254 && plan.niche_value_known &&
          plan.niche_value_bits == 2);
    CHECK(plan.payload_offset == 0);

    CHECK(solve_option_layout(env.module, box, niches, plan));
    CHECK(!plan.tagged && plan.uses_niche);
    CHECK(plan.size == 8 && plan.alignment == 8 && plan.payload_offset == 0);
    CHECK(plan.niche_kind == MIRNicheKind::NonNullBox &&
          plan.niche_count == 1 && plan.niche_value_bits == 0);

    // Reference niche requires enable_reference_nonnull_abi.
    CHECK(solve_option_layout(env.module, env.ref_i32, niches, plan));
    CHECK(plan.tagged && !plan.uses_niche);
    CHECK(plan.size == 16 && plan.alignment == 8 && plan.payload_offset == 8);

    MIRLayoutSolverOptions ref_niche;
    ref_niche.enable_niches = true;
    ref_niche.enable_reference_nonnull_abi = true;
    CHECK(solve_option_layout(env.module, env.ref_i32, ref_niche, plan));
    CHECK(!plan.tagged && plan.uses_niche);
    CHECK(plan.size == 8 && plan.alignment == 8 && plan.payload_offset == 0);
    CHECK(plan.niche_kind == MIRNicheKind::NonNullReference &&
          plan.niche_count == 1 && plan.niche_value_bits == 0);
    CHECK(solve_option_layout(env.module, env.ref_i32_mut, ref_niche, plan));
    CHECK(!plan.tagged && plan.uses_niche && plan.size == 8 &&
          plan.alignment == 8);

    // No niche: unchanged even with both flags enabled.
    const TypeId no_niche_payloads[] = {
        env.i32,   env.ptr_i32,  string_like, function_like,
        ref_cell,  packed,       transparent, plain,
    };
    for (TypeId p : no_niche_payloads) {
        MIRLayoutSolverOptions o = ref_niche;
        CHECK(solve_option_layout(env.module, p, o, plan));
        MIRLayoutSolverOptions d;
        MIRLayoutPlan dplan;
        CHECK(solve_option_layout(env.module, p, d, dplan));
        CHECK(plan.size == dplan.size && plan.alignment == dplan.alignment &&
              plan.payload_offset == dplan.payload_offset);
        CHECK(plan.tagged && !plan.uses_niche);
    }
    CHECK(solve_option_layout(env.module, ref_cell, ref_niche, plan));
    CHECK(plan.size == 12 && plan.alignment == 4 && plan.tagged);
    CHECK(solve_option_layout(env.module, string_like, ref_niche, plan));
    CHECK(plan.size == 40 && plan.alignment == 8 && plan.tagged);
    CHECK(solve_option_layout(env.module, function_like, ref_niche, plan));
    CHECK(plan.size == 96 && plan.alignment == 16 && plan.tagged);

    // Finite-enum hint + niche yields tagless 4/4 Option-like layout.
    MIRLayoutSolverOptions enum_opts;
    enum_opts.enable_niches = true;
    MIRLayoutHint eh;
    eh.type = env.range_i32;
    eh.finite_enum = true;
    eh.enum_member_count = 4;
    enum_opts.hints.push_back(eh);
    CHECK(solve_option_layout(env.module, env.range_i32, enum_opts, plan));
    CHECK(!plan.tagged && plan.uses_niche);
    CHECK(plan.size == 4 && plan.alignment == 4);
    CHECK(plan.niche_kind == MIRNicheKind::FiniteEnum);
    CHECK(plan.niche_count == 4294967292ull);
    CHECK(plan.niche_value_known && plan.niche_value_bits == 4);

    MIRLayoutSolverOptions range_opts;
    range_opts.enable_niches = true;
    MIRLayoutHint rh;
    rh.type = env.u8;
    rh.has_valid_range = true;
    rh.valid_range.known = true;
    rh.valid_range.bits = 8;
    rh.valid_range.is_unsigned = true;
    rh.valid_range.unsigned_lo = 0;
    rh.valid_range.unsigned_hi = 9;
    range_opts.hints.push_back(rh);
    CHECK(solve_option_layout(env.module, env.u8, range_opts, plan));
    CHECK(!plan.tagged && plan.uses_niche && plan.size == 1 &&
          plan.alignment == 1);
    CHECK(plan.niche_kind == MIRNicheKind::IntegerRange &&
          plan.niche_count == 246 && plan.niche_value_bits == 10);

    // Custom wrapper only gets the niche via explicit opt-in list.
    const TypeId custom = env.make_agg("MyHandle", MIRTypeKind::Struct,
                                       {{"ptr", env.ptr_i32}});
    CHECK(solve_option_layout(env.module, custom, ref_niche, plan));
    CHECK(plan.tagged && !plan.uses_niche && plan.size == 16);
    MIRLayoutSolverOptions custom_opts = ref_niche;
    custom_opts.nonnull_wrappers.push_back(custom);
    CHECK(solve_option_layout(env.module, custom, custom_opts, plan));
    CHECK(!plan.tagged && plan.uses_niche && plan.size == 8 &&
          plan.alignment == 8 && plan.niche_kind == MIRNicheKind::NonNullBox);

    // Opaque/unknown payloads are conservatively declined.
    CHECK(!solve_option_layout(env.module, env.opaque, ref_niche, plan));
    CHECK(plan.declined && !plan.complete && !plan.size_known);
    MIRLayoutPlan opaque_plan;
    CHECK(!solve_type_layout(env.module, env.opaque, ref_niche, opaque_plan));
    CHECK(opaque_plan.declined && !opaque_plan.complete);

    // Recursive / depth-capped payloads terminate and stay at current layout.
    MIRTypeRecord nr;
    nr.kind = MIRTypeKind::Struct;
    nr.size = 0;
    nr.alignment = 1;
    const TypeId rec = env.module.types.push(nr);
    env.module.types.set_name(rec, "RecNode", 7);
    const TypeId rec_ref = env.make_ptr_like(MIRTypeKind::Reference, rec, false);
    std::vector<MIRFieldInfo> rfs;
    MIRFieldInfo rfi;
    rfi.type = rec_ref;
    rfi.name_length = 4;
    rfi.name_offset = env.module.types.append_field_name("next", 4);
    rfs.push_back(rfi);
    const uint32_t rfi_idx = env.module.types.append_fields(rfs);
    env.module.types.update(rec, [&](MIRTypeRecord& r) {
        r.data_count = 1;
        r.field_index = rfi_idx;
    });
    compute_aggregate_layout(env.module.types, rec);
    CHECK(solve_option_layout(env.module, rec, ref_niche, plan));
    CHECK(plan.tagged && !plan.uses_niche && plan.size == 16 &&
          plan.alignment == 8);

    MIRLayoutSolverOptions shallow = ref_niche;
    shallow.max_depth = 1;
    CHECK(solve_option_layout(env.module, rec, shallow, plan));
    CHECK(plan.size == 16 && plan.alignment == 8);
    MIRLayoutSolverOptions zero_depth = ref_niche;
    zero_depth.max_depth = 0; // clamped
    CHECK(solve_option_layout(env.module, rec, zero_depth, plan));
    CHECK(plan.size == 16 && plan.alignment == 8);

    // Solver must not mutate existing records.
    CHECK(env.module.types.get(box).size == 8);
    CHECK(env.module.types.get(env.ref_i32).size == 8);
    CHECK(env.module.types.get(env.i32).size == 4);
    const TypeId actual_box_opt = env.make_option_variant("opt_box", box);
    const uint32_t actual_box_opt_size = env.module.types.get(actual_box_opt).size;
    MIRLayoutPlan existing;
    CHECK(solve_type_layout(env.module, actual_box_opt, ref_niche, existing));
    CHECK(existing.size == 16 && existing.alignment == 8 &&
          !existing.uses_niche && !existing.tagged);
    CHECK(env.module.types.get(actual_box_opt).size == actual_box_opt_size);
    return true;
}

bool test_container_snapshot_and_holder(LayoutEnv& env) {
    const TypeId opt_ref = env.make_option_variant("opt_ref", env.ref_i32);
    const TypeId box = env.make_agg("std_stdBox__cgs__i32",
                                    MIRTypeKind::Struct,
                                    {{"ptr", env.ptr_i32}});
    const TypeId opt_box = env.make_option_variant("opt_box", box);
    const TypeId string_like = env.make_agg(
        "std_stdstring__fake", MIRTypeKind::Struct,
        {{"storage", env.make_array(env.u64, 3)}, {"state", env.char_t}});
    const TypeId opt_string = env.make_option_variant("opt_string", string_like);
    const TypeId vector_like = env.make_agg(
        "std_stdvector__fake", MIRTypeKind::Struct,
        {{"ptr", env.ptr_i32}, {"size", env.u64}, {"cap", env.u64}});
    const TypeId opt_function = env.make_option_variant("opt_function",
        env.make_agg("std_stdfunction__fake", MIRTypeKind::Struct,
                     {{"fn_ptr", env.ptr_i32},
                      {"data_ptr", env.ptr_i32},
                      {"buffer", env.make_array(env.char_t, 32)},
                      {"dtor", env.ptr_i32},
                      {"is_heap", env.char_t},
                      {"alloc_base", env.ptr_i32}},
                     16));
    const TypeId holder = env.make_agg(
        "Holder", MIRTypeKind::Struct,
        {{"a", opt_ref}, {"b", opt_box}, {"c", vector_like}, {"d", string_like}});

    MIRLayoutFacts hf;
    CHECK(compute_layout_facts(env.module, holder, hf));
    CHECK(hf.complete && hf.size == 88 && hf.alignment == 8);
    CHECK(hf.field_count == 4);
    CHECK(hf.fields[0].offset == 0 && hf.fields[1].offset == 16 &&
          hf.fields[2].offset == 32 && hf.fields[3].offset == 56);
    CHECK(hf.padding_bytes == 0);

    MIRLayoutFacts f;
    CHECK(compute_layout_facts(env.module, opt_ref, f));
    CHECK(f.size == 16 && f.alignment == 8 && f.padding_bytes == 4);
    CHECK(f.fields[0].offset == 0 && f.fields[1].offset == 8 &&
          f.fields[1].padding_before == 4 && f.fields[2].offset == 8);
    CHECK(compute_layout_facts(env.module, opt_box, f));
    CHECK(f.size == 16 && f.alignment == 8);
    CHECK(compute_layout_facts(env.module, opt_string, f));
    CHECK(f.size == 40 && f.alignment == 8);
    CHECK(compute_layout_facts(env.module, opt_function, f));
    CHECK(f.size == 96 && f.alignment == 16);
    CHECK(f.fields[1].offset == 16 && f.fields[1].padding_before == 12);

    // Stable module-wide snapshot is explicit and deterministic.
    MIRModuleLayoutFacts m1, m2;
    compute_module_layout_facts(env.module, m1);
    compute_module_layout_facts(env.module, m2);
    CHECK(m1.types.size() == env.module.types.size());
    CHECK(m1.content_hash() == m2.content_hash());
    CHECK(m1.serialize() == m2.serialize());
    CHECK(m1.serialize().find("module-layout-facts v=1") != std::string::npos);
    return true;
}

bool test_hash_serialization_and_determinism(LayoutEnv& env) {
    const TypeId plain =
        env.make_agg("DetPlain", MIRTypeKind::Struct,
                     {{"a", env.char_t}, {"b", env.i32}});
    MIRLayoutFacts a, b;
    MIRLayoutAnalysisOptions opts;
    MIRLayoutHint hint;
    hint.type = env.u8;
    hint.finite_enum = true;
    hint.enum_member_count = 16;
    opts.hints.push_back(hint);
    CHECK(compute_layout_facts(env.module, plain, a, &opts));
    CHECK(compute_layout_facts(env.module, plain, b, &opts));
    CHECK(a == b);
    CHECK(a.content_hash() == b.content_hash());
    CHECK(a.serialize() == b.serialize());
    CHECK(a.serialize().find("layout-facts v=1") != std::string::npos);
    CHECK(a.serialize().find("name=DetPlain") != std::string::npos);
    CHECK(a.serialize().find("field[0] name=a") != std::string::npos);
    CHECK(a.serialize().find("repr=default") != std::string::npos);
    CHECK(a.serialize().find("niche=none") != std::string::npos);
    CHECK(a.serialize().find("0x") == std::string::npos);

    MIRLayoutFacts changed = a;
    changed.size += 1;
    CHECK(changed != a);
    CHECK(changed.content_hash() != a.content_hash());
    changed = a;
    changed.fields[1].offset += 1;
    CHECK(changed.content_hash() != a.content_hash());
    changed = a;
    changed.niche.kind = MIRNicheKind::IntegerRange;
    changed.niche.niche_count = 1;
    CHECK(changed.content_hash() != a.content_hash());
    changed = a;
    changed.version = 2;
    CHECK(changed.content_hash() != a.content_hash());

    // bool niche serialization is deterministic and exposes validity/count.
    MIRLayoutFacts bf;
    CHECK(compute_layout_facts(env.module, env.bool_t, bf));
    const std::string bs = bf.serialize();
    CHECK(bs.find("validity=bool") != std::string::npos);
    CHECK(bs.find("range=u8[0,1]") != std::string::npos);
    CHECK(bs.find("niche=bool;niche_count=254") != std::string::npos);
    CHECK(bs.find("niche_value=2") != std::string::npos);

    // Plan determinism / hash sensitivity.
    MIRLayoutSolverOptions o;
    o.enable_niches = true;
    o.enable_reference_nonnull_abi = true;
    MIRLayoutPlan p1, p2;
    CHECK(solve_option_layout(env.module, env.ref_i32, o, p1));
    CHECK(solve_option_layout(env.module, env.ref_i32, o, p2));
    CHECK(p1 == p2);
    CHECK(p1.content_hash() == p2.content_hash());
    CHECK(p1.serialize() == p2.serialize());
    CHECK(p1.serialize().find("layout-plan v=1") != std::string::npos);
    CHECK(p1.serialize().find("option_like=1") != std::string::npos);
    CHECK(p1.serialize().find("uses_niche=1") != std::string::npos);
    CHECK(p1.serialize().find("niche=nonnull_reference") != std::string::npos);
    MIRLayoutPlan changed_plan = p1;
    changed_plan.size += 1;
    CHECK(changed_plan != p1);
    CHECK(changed_plan.content_hash() != p1.content_hash());
    changed_plan = p1;
    changed_plan.uses_niche = false;
    CHECK(changed_plan.content_hash() != p1.content_hash());
    return true;
}

} // namespace

int run_mir_layout_facts_tests(int& checks) {
    LayoutEnv env;
    bool ok = true;
    ok = test_primitives_and_niches(env) && ok;
    ok = test_range_and_enum_hints(env) && ok;
    ok = test_aggregate_facts(env) && ok;
    ok = test_option_layouts_default_and_niche(env) && ok;
    ok = test_container_snapshot_and_holder(env) && ok;
    ok = test_hash_serialization_and_determinism(env) && ok;
    checks += g_layout_checks;
    return ok ? 0 : 1;
}
