// Copyright (c) Chemical Language Foundation 2026.
//
// A1.10 alias / access facts for MIR.  See MIRAliasFacts.h for the contract.

#include "MIRAliasFacts.h"

#include "MIRInstruction.h"
#include "MIRSymbolTable.h"
#include "MIRTraversal.h"
#include "MIRTypeTable.h"

#include <algorithm>
#include <cstdlib>
#include <cstring>
#include <string>
#include <string_view>
#include <vector>

namespace mir {

namespace {

bool is_power_of_two(uint32_t v) {
    return v != 0 && (v & (v - 1)) == 0;
}

bool type_kind(const MIRModule& m, TypeId t, MIRTypeKind& out) {
    if (t == MIR_INVALID_ID || t >= m.types.size()) return false;
    out = m.types.get(t).kind;
    return true;
}

bool ptr_like_kind(MIRTypeKind k) {
    return k == MIRTypeKind::Pointer || k == MIRTypeKind::Reference;
}

bool scalar_kind(MIRTypeKind k) {
    return k == MIRTypeKind::Bool || k == MIRTypeKind::Int || k == MIRTypeKind::Float;
}

bool frozen_name_interior(std::string_view name) {
    static const char* const needles[] = {
        "UnsafeCell", "SyncUnsafeCell", "RefCell", "Cell",
        "Mutex", "RwLock", "Atomic", "OnceCell", "OnceLock",
        "Condvar", "Semaphore",
    };
    for (const char* n : needles) {
        if (name.find(n) != std::string_view::npos) return true;
    }
    return false;
}

bool freeze_impl(const MIRTypeTable& types, TypeId id, TypeId* stack,
                 uint32_t depth) {
    if (id == MIR_INVALID_ID || id >= types.size()) return false;
    if (depth >= 16) return false;
    for (uint32_t i = 0; i < depth; ++i) {
        if (stack[i] == id) return false; // recursive/cyclic: conservative
    }
    const MIRTypeRecord& r = types.get(id);
    switch (r.kind) {
        case MIRTypeKind::Void:
        case MIRTypeKind::Bool:
        case MIRTypeKind::Int:
        case MIRTypeKind::Float:
            return true;
        case MIRTypeKind::Pointer:
            return false;
        case MIRTypeKind::Reference:
            if ((r.flags & TF_MUTABLE) != 0) return false;
            stack[depth] = id;
            return freeze_impl(types, r.element, stack, depth + 1);
        case MIRTypeKind::Array: {
            stack[depth] = id;
            return freeze_impl(types, r.element, stack, depth + 1);
        }
        case MIRTypeKind::Struct:
        case MIRTypeKind::Union:
        case MIRTypeKind::Variant: {
            const std::string_view name = types.name_view(id);
            if (!name.empty() && frozen_name_interior(name)) return false;
            if (r.contains_future_handle || r.contains_borrow_view) return false;
            if (r.data_count != 0 && r.field_index == MIR_INVALID_ID) return false;
            stack[depth] = id;
            for (uint32_t i = 0; i < r.data_count; ++i) {
                const MIRFieldInfo* f = types.field_of(id, i);
                if (!f) return false;
                if ((f->flags & MFF_VOLATILE) != 0) return false;
                if (!freeze_impl(types, f->type, stack, depth + 1)) return false;
            }
            return true;
        }
        case MIRTypeKind::Function:
        case MIRTypeKind::Opaque:
        default:
            return false;
    }
}

bool eligible_impl(const MIRModule& m, TypeId t, uint32_t* size_out,
                   uint32_t* align_out, uint32_t depth) {
    if (t == MIR_INVALID_ID || t >= m.types.size()) return false;
    if (depth >= 8) return false;
    const MIRTypeRecord& r = m.types.get(t);
    switch (r.kind) {
        case MIRTypeKind::Bool: {
            uint32_t sz = r.size ? r.size : 1;
            if (sz != 1) return false;
            if (size_out) *size_out = 1;
            if (align_out) *align_out = 1;
            return true;
        }
        case MIRTypeKind::Int: {
            // MIRIntTypeInfo has a 64-bit range domain; larger ints still get
            // noundef/dereferenceable/alignment, only their range stays Top.
            if (r.size == 0 || r.size > 16) return false;
            uint32_t sz = r.size;
            uint32_t al = r.alignment ? r.alignment : sz;
            if (!is_power_of_two(al) || al > sz) return false;
            if (size_out) *size_out = sz;
            if (align_out) *align_out = al;
            return true;
        }
        case MIRTypeKind::Float: {
            if (r.size != 4 && r.size != 8) return false;
            uint32_t al = r.alignment ? r.alignment : r.size;
            if (!is_power_of_two(al) || al > r.size) return false;
            if (size_out) *size_out = r.size;
            if (align_out) *align_out = al;
            return true;
        }
        case MIRTypeKind::Array: {
            if (r.data_count == 0) return false;
            uint32_t esize = 0, ealign = 0;
            if (!eligible_impl(m, r.element, &esize, &ealign, depth + 1)) return false;
            const uint64_t total = static_cast<uint64_t>(esize) * r.data_count;
            if (total == 0 || total > UINT32_MAX) return false;
            if (r.size != 0 && r.size != static_cast<uint32_t>(total)) return false;
            uint32_t al = r.alignment ? r.alignment : ealign;
            if (!is_power_of_two(al) || al != ealign) return false;
            if (size_out) *size_out = static_cast<uint32_t>(total);
            if (align_out) *align_out = al;
            return true;
        }
        default:
            return false;
    }
}

bool range_matches_type(const MIRModule& m, TypeId type, const MIRIntRange& r) {
    MIRIntTypeInfo info;
    if (!miri_int_type_info(m.types, type, info) || !info.known) return false;
    if (r.kind != MIRIntRange::Kind::Interval) return false;
    if (r.is_unsigned != info.is_unsigned) return false;
    if (r.bits != info.bits) return false;
    if (!info.is_bool && info.bits != 0 && info.bits > 64) return false;
    // The interval must be well-formed for the type: every endpoint fits.
    if (!r.is_unsigned) {
        const int64_t tmin = (info.bits >= 64)
                                 ? INT64_MIN
                                 : -(int64_t(1) << (info.bits - 1));
        const int64_t tmax = (info.bits >= 64)
                                 ? INT64_MAX
                                 : (int64_t(1) << (info.bits - 1)) - 1;
        int64_t lo = 0, hi = 0;
        if (!r.constant_i64(lo) || !r.constant_i64(hi)) {
            std::memcpy(&lo, &r.lo_bits, sizeof(lo));
            std::memcpy(&hi, &r.hi_bits, sizeof(hi));
        }
        if (lo < tmin || hi > tmax || lo > hi) return false;
    } else {
        const uint64_t tmax = (info.bits >= 64)
                                  ? UINT64_MAX
                                  : ((uint64_t(1) << info.bits) - 1);
        if (r.lo_bits > r.hi_bits || r.hi_bits > tmax) return false;
    }
    return true;
}

bool is_cold_helper_name(const MIRModule& m, SymbolId sym) {
    const std::string_view name = symbol_name_view(m, sym);
    return name.size() >= 6 && name.substr(0, 6) == "__chc_";
}

bool is_const_string_or_null_def(const MIRFunction& fn, ValueId v) {
    if (v >= fn.values.size()) return false;
    const uint32_t di = fn.values[v].def_inst;
    if (di == MIR_INVALID_ID || di >= fn.instructions.size()) return false;
    const MIROpcode op = fn.instructions[di].opcode();
    return op == MIROpcode::ConstString || op == MIROpcode::ConstNull;
}

struct Prov {
    uint64_t bits = 0;
    bool other = false;
    bool any() const { return bits != 0 || other; }
    bool operator==(const Prov& o) const { return bits == o.bits && other == o.other; }
    bool operator!=(const Prov& o) const { return !(*this == o); }
};

uint64_t fnv_mix(uint64_t h, uint64_t v) {
    for (uint32_t i = 0; i < 8; ++i) {
        h ^= (v >> (i * 8)) & 0xffu;
        h *= 1099511628211ull;
    }
    return h;
}

uint64_t fnv_mix_fact(uint64_t h, const MIRAliasValueFact& f) {
    h = fnv_mix(h, f.type);
    h = fnv_mix(h, (f.eligible ? 1u : 0u) | (f.freeze ? 2u : 0u) |
                     (f.noalias ? 4u : 0u) | (f.readonly ? 8u : 0u) |
                     (f.nonnull ? 16u : 0u) | (f.dereferenceable ? 32u : 0u) |
                     (f.noundef ? 64u : 0u) | (f.has_range ? 128u : 0u));
    h = fnv_mix(h, f.dereferenceable_bytes);
    h = fnv_mix(h, f.alignment);
    h = fnv_mix(h, static_cast<uint64_t>(f.range.kind));
    h = fnv_mix(h, (f.range.is_unsigned ? 1u : 0u) | (uint64_t(f.range.bits) << 8));
    h = fnv_mix(h, f.range.lo_bits);
    h = fnv_mix(h, f.range.hi_bits);
    return h;
}

std::string fact_flags(const MIRAliasValueFact& f) {
    std::string s;
    if (f.eligible) s += "eligible=true;";
    if (f.freeze) s += "freeze=true;";
    if (f.noalias) s += "noalias=true;";
    if (f.readonly) s += "readonly=true;";
    if (f.nonnull) s += "nonnull=true;";
    if (f.dereferenceable)
        s += "deref=" + std::to_string(f.dereferenceable_bytes) + ";";
    if (f.alignment) s += "align=" + std::to_string(f.alignment) + ";";
    if (f.noundef) s += "noundef=true;";
    if (f.has_range) {
        s += "range=";
        if (f.range.is_empty()) s += "empty";
        else if (f.range.is_top()) s += "top";
        else if (f.range.is_unsigned) {
            s += "u[" + std::to_string(f.range.lo_bits) + "," +
                 std::to_string(f.range.hi_bits) + "]";
        } else {
            int64_t lo = 0, hi = 0;
            std::memcpy(&lo, &f.range.lo_bits, sizeof(lo));
            std::memcpy(&hi, &f.range.hi_bits, sizeof(hi));
            s += "i[" + std::to_string(lo) + "," + std::to_string(hi) + "]";
        }
        s += ";";
    }
    if (s.empty()) s = "none;";
    return s;
}

} // namespace

bool MIRAliasValueFact::operator==(const MIRAliasValueFact& o) const {
    return type == o.type && eligible == o.eligible && freeze == o.freeze &&
           noalias == o.noalias && readonly == o.readonly &&
           nonnull == o.nonnull && dereferenceable == o.dereferenceable &&
           dereferenceable_bytes == o.dereferenceable_bytes &&
           alignment == o.alignment && noundef == o.noundef &&
           has_range == o.has_range && range == o.range;
}

uint64_t MIRAliasFacts::content_hash() const {
    uint64_t h = 0xcbf29ce484222325ull;
    h = fnv_mix(h, (computed ? 1u : 0u) | (disabled ? 2u : 0u) |
                     (abi_safe ? 4u : 0u) | (body_alias_safe ? 8u : 0u) |
                     (has_range_facts ? 16u : 0u) |
                     (range_bailed_out ? 32u : 0u));
    h = fnv_mix(h, params.size());
    for (const MIRAliasValueFact& p : params) h = fnv_mix_fact(h, p);
    h = fnv_mix(h, values.size());
    for (const MIRAliasValueFact& v : values) h = fnv_mix_fact(h, v);
    h = fnv_mix_fact(h, return_fact);
    return h;
}

bool miri_alias_facts_disabled() {
    const char* v = std::getenv("CHEM_DISABLE_ALIAS_FACTS");
    return v != nullptr && v[0] != '\0' && v[0] != '0';
}

bool miri_type_is_freeze(const MIRTypeTable& types, TypeId type) {
    TypeId stack[16];
    return freeze_impl(types, type, stack, 0);
}

bool miri_type_is_alias_eligible(const MIRModule& module, TypeId type, bool& freeze) {
    freeze = false;
    if (!eligible_impl(module, type, nullptr, nullptr, 0)) return false;
    freeze = miri_type_is_freeze(module.types, type);
    return freeze;
}

void compute_alias_facts(const MIRModule& m, const MIRFunction& fn,
                         MIRAliasFacts& out,
                         const MIRRangeFacts* range_facts) {
    const uint32_t nval = static_cast<uint32_t>(fn.values.size());
    const uint32_t nplace = static_cast<uint32_t>(fn.places.size());

    out.computed = true;
    out.disabled = miri_alias_facts_disabled();
    out.abi_safe = false;
    out.body_alias_safe = false;
    out.has_range_facts = false;
    out.range_bailed_out = false;
    out.return_fact = MIRAliasValueFact{};

    TypeId ftype = fn.function_type;
    const MIRTypeRecord* fr = nullptr;
    uint32_t nparams = 0;
    if (ftype != MIR_INVALID_ID && ftype < m.types.size() &&
        m.types.get(ftype).kind == MIRTypeKind::Function) {
        fr = &m.types.get(ftype);
        nparams = fr->data_count;
        if (fr->data_offset + fr->data_count > m.types.data_size()) fr = nullptr;
    }
    out.params.assign(nparams, MIRAliasValueFact{});
    out.values.assign(nval, MIRAliasValueFact{});
    if (fr == nullptr) {
        // Leave empty facts but a stable hash/type marker.
        return;
    }
    for (uint32_t i = 0; i < nparams; ++i) {
        out.params[i].type = m.types.data_at(fr->data_offset + i);
    }
    for (uint32_t v = 0; v < nval; ++v) {
        out.values[v].type = fn.values[v].type;
    }
    if (out.disabled) return;

    const MIRSymbolRecord* sym = nullptr;
    const bool has_sym = fn.symbol != MIR_INVALID_ID && fn.symbol < m.symbols.size();
    if (has_sym) sym = &m.symbols.get(fn.symbol);

    bool abi_safe = fr != nullptr && has_sym && sym != nullptr &&
                    sym->kind == MIRSymbolKind::Function && sym->has_body &&
                    sym->c_abi_type == MIR_INVALID_ID && !sym->stdcall &&
                    (fn.flags & MF_WEAK_STUB) == 0 && !fn.async_body &&
                    !fn.async_poll && (fr->flags & TF_VARIADIC) == 0 &&
                    fr->element != MIR_INVALID_ID && fr->element < m.types.size();

    // Function type return must be something we can reason about without an
    // implicit sret/raw pointer/aggregate ABI crossing.
    bool return_supported = false;
    bool return_alias_safe = false;
    if (abi_safe) {
        const MIRTypeKind rk = m.types.get(fr->element).kind;
        if (rk == MIRTypeKind::Void || scalar_kind(rk)) {
            return_supported = true;
            return_alias_safe = true;
        } else if (rk == MIRTypeKind::Reference) {
            bool fz = false;
            const MIRTypeRecord& rr = m.types.get(fr->element);
            return_supported = rr.element != MIR_INVALID_ID &&
                               miri_type_is_alias_eligible(m, rr.element, fz);
        }
    }

    bool all_params_ok = true;
    for (uint32_t i = 0; i < nparams; ++i) {
        MIRAliasValueFact& pf = out.params[i];
        const TypeId pt = pf.type;
        if (pt == MIR_INVALID_ID || pt >= m.types.size()) {
            all_params_ok = false;
            continue;
        }
        const MIRTypeRecord& pr = m.types.get(pt);
        if (pr.kind == MIRTypeKind::Reference) {
            bool fz = false;
            if (!miri_type_is_alias_eligible(m, pr.element, fz)) {
                all_params_ok = false;
                continue;
            }
            uint32_t psize = 0, palign = 0;
            if (!eligible_impl(m, pr.element, &psize, &palign, 0) || psize == 0) {
                all_params_ok = false;
                continue;
            }
            pf.eligible = true;
            pf.freeze = fz;
            pf.nonnull = true;
            pf.dereferenceable = true;
            pf.dereferenceable_bytes = psize;
            pf.alignment = palign;
            pf.noundef = true;
        } else {
            uint32_t psize = 0, palign = 0;
            bool fz = false;
            if (!scalar_kind(pr.kind) ||
                !miri_type_is_alias_eligible(m, pt, fz) ||
                !eligible_impl(m, pt, &psize, &palign, 0)) {
                all_params_ok = false;
                continue;
            }
            pf.eligible = true;
            pf.freeze = fz;
            pf.noundef = true;
            (void)psize;
            (void)palign;
        }
    }

    // Optional A1.3 range facts. Validate computed/not-bailed and per-value
    // type/shape before copying anything into the published facts.
    const bool use_ranges = range_facts != nullptr && range_facts->computed &&
                            !range_facts->bailed_out;
    out.has_range_facts = use_ranges;
    out.range_bailed_out = range_facts != nullptr && range_facts->bailed_out;
    if (range_facts != nullptr && range_facts->computed && !range_facts->bailed_out) {
        const uint32_t nr = static_cast<uint32_t>(range_facts->values.size());
        for (uint32_t v = 0; v < nval && v < nr; ++v) {
            const TypeId vt = out.values[v].type;
            if (vt == MIR_INVALID_ID || vt >= m.types.size()) continue;
            const MIRTypeKind vk = m.types.get(vt).kind;
            if (vk != MIRTypeKind::Int && vk != MIRTypeKind::Bool) continue;
            const MIRValueFact& rf = range_facts->values[v];
            if (!range_matches_type(m, vt, rf.range)) continue;
            out.values[v].has_range = true;
            out.values[v].range = rf.range;
        }
    }

    // value noundef from defining opcode / scalar type
    for (uint32_t v = 0; v < nval; ++v) {
        const TypeId vt = out.values[v].type;
        if (vt == MIR_INVALID_ID || vt >= m.types.size()) continue;
        const MIRTypeRecord& vr = m.types.get(vt);
        if (vr.kind == MIRTypeKind::Reference) {
            bool fz = false;
            if (abi_safe && all_params_ok &&
                miri_type_is_alias_eligible(m, vr.element, fz)) {
                uint32_t sz = 0, al = 0;
                if (eligible_impl(m, vr.element, &sz, &al, 0) && sz > 0) {
                    out.values[v].eligible = true;
                    out.values[v].freeze = fz;
                    out.values[v].nonnull = true;
                    out.values[v].dereferenceable = true;
                    out.values[v].dereferenceable_bytes = sz;
                    out.values[v].alignment = al;
                    out.values[v].noundef = true;
                }
            }
            continue;
        }
        if (!scalar_kind(vr.kind)) continue;
        bool fz = false;
        if (!miri_type_is_alias_eligible(m, vt, fz)) continue;
        out.values[v].eligible = true;
        out.values[v].freeze = fz;
        if (!abi_safe || !all_params_ok) continue;
        const uint32_t di = fn.values[v].def_inst;
        if (di == MIR_INVALID_ID || di >= fn.instructions.size()) continue;
        switch (fn.instructions[di].opcode()) {
            case MIROpcode::ConstInt:
            case MIROpcode::ConstBool:
            case MIROpcode::ConstFloat:
            case MIROpcode::ConstDouble:
            case MIROpcode::Param:
            case MIROpcode::Unary:
            case MIROpcode::Binary:
            case MIROpcode::Compare:
            case MIROpcode::Cast:
            case MIROpcode::Select:
            case MIROpcode::SizeOf:
            case MIROpcode::AlignOf:
            case MIROpcode::OffsetOf:
                out.values[v].noundef = true;
                break;
            default:
                break;
        }
    }

    if (!abi_safe || !all_params_ok || !return_supported) {
        // Unknown/ineligible ABI or signature kinds: publish no facts at all
        // (only the type ids and the safety flags are kept for diagnostics).
        out.abi_safe = false;
        for (MIRAliasValueFact& pf : out.params) {
            const TypeId pt = pf.type;
            pf = MIRAliasValueFact{};
            pf.type = pt;
        }
        for (MIRAliasValueFact& vf : out.values) {
            const TypeId vt = vf.type;
            vf = MIRAliasValueFact{};
            vf.type = vt;
        }
        return;
    }
    out.abi_safe = true;

    // ── parameter <-> Param instruction mapping ──────────────────────────
    std::vector<ValueId> param_value(nparams, MIR_INVALID_ID);
    std::vector<ValueId> param_value_by_index(nval, MIR_INVALID_ID);
    uint32_t param_seen = 0;
    bool param_mismatch = false;
    for (uint32_t ii = 0; ii < fn.instructions.size(); ++ii) {
        const MIRInstruction& inst = fn.instructions[ii];
        if (inst.opcode() != MIROpcode::Param) continue;
        const uint32_t v = inst.result_or_place;
        if (param_seen >= nparams) {
            param_mismatch = true;
            break;
        }
        if (v >= nval) {
            param_mismatch = true;
            break;
        }
        const TypeId expected = out.params[param_seen].type;
        if (fn.values[v].type != expected) {
            param_mismatch = true;
            break;
        }
        if (!param_value_by_index.empty() &&
            param_value_by_index[v] != MIR_INVALID_ID) {
            param_mismatch = true;
            break;
        }
        param_value[param_seen] = v;
        param_value_by_index[v] = param_seen;
        ++param_seen;
    }
    if (param_seen != nparams) param_mismatch = true;

    // Copy scalar/pointer range facts into parameter facts (via the Param SSA
    // value's definition fact; sender callers cannot constrain this at entry).
    for (uint32_t i = 0; i < nparams; ++i) {
        const ValueId pv = param_value[i];
        if (pv == MIR_INVALID_ID || pv >= nval) continue;
        if (out.values[pv].has_range) {
            out.params[i].has_range = true;
            out.params[i].range = out.values[pv].range;
        }
    }

    // ── body inspection ──────────────────────────────────────────────────
    // (params currently carry type-contract facts; if the body is not fully
    // inspectable / safe, all conditional facts are cleared below before
    // publishing, so unknown/raw/unsafe functions get an empty fact set.)
    bool raw_or_unsafe = false;
    bool unknown_call = false;
    bool bad_pointer_store = false;
    bool has_disallowed_mem = false;
    std::vector<PlaceId> param_spill(nparams, MIR_INVALID_ID);
    std::vector<ValueId> param_spill_value(nparams, MIR_INVALID_ID);
    std::vector<uint8_t> param_spill_dirty(nparams, 0);
    std::vector<Prov> places(nplace);
    std::vector<Prov> vals(nval);

    const uint64_t bit_limit = 64;
    auto param_bit = [&](uint32_t pi) -> Prov {
        Prov p;
        if (pi < bit_limit) p.bits = uint64_t(1) << pi;
        else p.other = true;
        return p;
    };

    // Raw pointer/opaque/function value/place type check (ignoring literal
    // strings / null constants that only name constant trap messages).
    for (uint32_t v = 0; v < nval; ++v) {
        const TypeId vt = fn.values[v].type;
        if (vt == MIR_INVALID_ID || vt >= m.types.size()) continue;
        const MIRTypeKind k = m.types.get(vt).kind;
        if (k == MIRTypeKind::Pointer || k == MIRTypeKind::Opaque ||
            k == MIRTypeKind::Function) {
            if (!is_const_string_or_null_def(fn, v)) raw_or_unsafe = true;
        }
    }
    for (uint32_t p = 0; p < nplace; ++p) {
        const TypeId pt = fn.places[p].type;
        if (pt == MIR_INVALID_ID || pt >= m.types.size()) continue;
        const MIRTypeKind k = m.types.get(pt).kind;
        if (k == MIRTypeKind::Pointer || k == MIRTypeKind::Opaque ||
            k == MIRTypeKind::Function) {
            raw_or_unsafe = true;
        }
    }

    // Structural opcode scan + parameter spills.
    for (uint32_t ii = 0; ii < fn.instructions.size(); ++ii) {
        const MIRInstruction& inst = fn.instructions[ii];
        const MIROpcode op = inst.opcode();
        switch (op) {
            case MIROpcode::InlineAsm:
            case MIROpcode::AtomicLoad:
            case MIROpcode::AtomicStore:
            case MIROpcode::AtomicCmpXchg:
            case MIROpcode::AtomicRMW:
            case MIROpcode::AtomicFence:
            case MIROpcode::AsyncAwait:
            case MIROpcode::AsyncFinish:
            case MIROpcode::AsyncRampFinish:
            case MIROpcode::AsyncFrameAlloc:
            case MIROpcode::Throw:
            case MIROpcode::CallIndirect:
            case MIROpcode::DynamicCall:
            case MIROpcode::Init:
            case MIROpcode::Drop:
            case MIROpcode::Destroy:
            case MIROpcode::MemCpy:
            case MIROpcode::MemSet:
            case MIROpcode::AddressOf:
            case MIROpcode::Gep:
            case MIROpcode::FieldAddr:
            case MIROpcode::IndexAddr:
                raw_or_unsafe = true;
                break;
            case MIROpcode::Call: {
                const MIROperand* s = operand_at(fn, inst, 0);
                if (!s || s->kind() != MIROperandKind::Symbol ||
                    !is_cold_helper_name(m, s->id)) {
                    unknown_call = true;
                } else {
                    for (uint32_t oi = 1; oi < inst.operand_count; ++oi) {
                        const MIROperand* o = operand_at(fn, inst, oi);
                        if (!o) continue;
                        if (o->kind() == MIROperandKind::Value &&
                            o->id < nval) {
                            // Only constant message/int args are expected;
                            // passing a parameter-derived pointer to the cold
                            // helper would make it an escape.
                            const uint32_t di = fn.values[o->id].def_inst;
                            const bool is_const =
                                di != MIR_INVALID_ID &&
                                di < fn.instructions.size() &&
                                (fn.instructions[di].opcode() == MIROpcode::ConstString ||
                                 fn.instructions[di].opcode() == MIROpcode::ConstNull ||
                                 fn.instructions[di].opcode() == MIROpcode::ConstInt);
                            if (!is_const) raw_or_unsafe = true;
                        } else if (o->kind() == MIROperandKind::Place &&
                                   o->id < nplace) {
                            const TypeId pt = fn.places[o->id].type;
                            if (pt < m.types.size() &&
                                ptr_like_kind(m.types.get(pt).kind))
                                raw_or_unsafe = true;
                        }
                    }
                }
                break;
            }
            case MIROpcode::Cast: {
                const MIROperand* a = operand_at(fn, inst, 0);
                const MIROperand* t = operand_at(fn, inst, 1);
                const TypeId vt = (inst.result_or_place < nval)
                                      ? fn.values[inst.result_or_place].type
                                      : MIR_INVALID_ID;
                const TypeId src_t = (a && a->kind() == MIROperandKind::Value &&
                                      a->id < nval)
                                         ? fn.values[a->id].type
                                         : (t ? t->type() : MIR_INVALID_ID);
                const TypeId dst_t = t ? t->type() : vt;
                MIRTypeKind sk = MIRTypeKind::Opaque, dk = MIRTypeKind::Opaque;
                const bool sok = type_kind(m, src_t, sk);
                const bool dok = type_kind(m, dst_t, dk);
                if (!sok || !dok) {
                    raw_or_unsafe = true;
                } else if (sk == MIRTypeKind::Reference &&
                           dk == MIRTypeKind::Reference) {
                    // reference-to-reference reborrow/cast: allowed
                } else if (scalar_kind(sk) && scalar_kind(dk)) {
                    // scalar conversion
                } else {
                    raw_or_unsafe = true;
                }
                break;
            }
            case MIROpcode::Assign:
            case MIROpcode::CopyInit:
            case MIROpcode::MoveInit: {
                const MIROperand* d = operand_at(fn, inst, 0);
                const MIROperand* s = operand_at(fn, inst, 1);
                auto operand_ptrlike = [&](const MIROperand* o) -> bool {
                    if (!o) return false;
                    if (o->kind() == MIROperandKind::Value && o->id < nval) {
                        MIRTypeKind k;
                        return type_kind(m, fn.values[o->id].type, k) &&
                               ptr_like_kind(k);
                    }
                    if (o->kind() == MIROperandKind::Place && o->id < nplace) {
                        MIRTypeKind k;
                        return type_kind(m, fn.places[o->id].type, k) &&
                               ptr_like_kind(k);
                    }
                    return false;
                };
                if (operand_ptrlike(d) || operand_ptrlike(s)) bad_pointer_store = true;
                break;
            }
            case MIROpcode::Store: {
                const MIROperand* d = operand_at(fn, inst, 0);
                const MIROperand* src =
                    inst.operand_count >= 2
                        ? operand_at(fn, inst, inst.operand_count - 1)
                        : nullptr;
                auto src_is_ptr = [&]() -> bool {
                    if (!src || src->kind() != MIROperandKind::Value ||
                        src->id >= nval)
                        return false;
                    MIRTypeKind k;
                    return type_kind(m, fn.values[src->id].type, k) &&
                           ptr_like_kind(k);
                };
                if (src_is_ptr()) {
                    const ValueId pv = src->id;
                    const uint32_t pi =
                        (pv < param_value_by_index.size())
                            ? param_value_by_index[pv]
                            : MIR_INVALID_ID;
                    bool allowed_spill = false;
                    if (pi != MIR_INVALID_ID && pi < nparams && d &&
                        d->kind() == MIROperandKind::Place && d->id < nplace &&
                        fn.places[d->id].storage_class ==
                            static_cast<uint8_t>(MIRStorageClass::Parameter)) {
                        if (param_spill[pi] == MIR_INVALID_ID) {
                            param_spill[pi] = d->id;
                            param_spill_value[pi] = pv;
                            allowed_spill = true;
                        } else if (param_spill[pi] == d->id &&
                                   param_spill_value[pi] == pv) {
                            // duplicate spill: dirty
                            param_spill_dirty[pi] = 1;
                        } else {
                            param_spill_dirty[pi] = 1;
                        }
                    }
                    if (!allowed_spill) bad_pointer_store = true;
                } else if (d && d->kind() == MIROperandKind::Place && d->id < nplace) {
                    const TypeId dt = fn.places[d->id].type;
                    MIRTypeKind dk;
                    if (type_kind(m, dt, dk) && ptr_like_kind(dk)) {
                        // Pointer-typed place written from a non-pointer value.
                        bad_pointer_store = true;
                    }
                }
                break;
            }
            default:
                break;
        }
    }

    // Parameter spill place provenance.
    for (uint32_t i = 0; i < nparams; ++i) {
        const ValueId pv = param_value[i];
        if (pv == MIR_INVALID_ID) continue;
        const TypeId pt = out.params[i].type;
        MIRTypeKind pk = MIRTypeKind::Opaque;
        if (!type_kind(m, pt, pk) || !ptr_like_kind(pk)) continue;
        vals[pv] = param_bit(i);
        if (param_spill[i] != MIR_INVALID_ID && param_spill[i] < nplace) {
            if (param_spill_dirty[i]) {
                places[param_spill[i]].other = true;
            } else {
                places[param_spill[i]] = param_bit(i);
            }
        }
    }

    // Propagate pointer provenance through reference copies (SSA values).
    auto value_type_is_ptrlike = [&](ValueId v) -> bool {
        if (v >= nval) return false;
        MIRTypeKind k;
        return type_kind(m, fn.values[v].type, k) && ptr_like_kind(k);
    };
    auto result_value_for = [&](const MIRInstruction& inst, uint32_t ii) -> ValueId {
        const uint32_t v = inst.result_or_place;
        if (v >= nval) return MIR_INVALID_ID;
        if (fn.values[v].def_inst != ii) return MIR_INVALID_ID;
        return v;
    };
    for (uint32_t pass = 0; pass < 3; ++pass) {
        bool changed = false;
        for (uint32_t ii = 0; ii < fn.instructions.size(); ++ii) {
            const MIRInstruction& inst = fn.instructions[ii];
            const MIROpcode op = inst.opcode();
            const ValueId v = result_value_for(inst, ii);
            if (v == MIR_INVALID_ID || !value_type_is_ptrlike(v)) continue;
            if (op == MIROpcode::ConstString || op == MIROpcode::ConstNull)
                continue; // literal constants are not aliases
            Prov np;
            const MIROperand* a = operand_at(fn, inst, 0);
            switch (inst.opcode()) {
                case MIROpcode::Param:
                    np = param_bit(param_value_by_index[v]);
                    if (param_value_by_index[v] == MIR_INVALID_ID) np.other = true;
                    break;
                case MIROpcode::Load:
                    if (a && a->kind() == MIROperandKind::Place && a->id < nplace)
                        np = places[a->id];
                    else
                        np.other = true;
                    break;
                case MIROpcode::Cast:
                case MIROpcode::Borrow:
                case MIROpcode::BorrowMut:
                case MIROpcode::Copy:
                case MIROpcode::Move:
                case MIROpcode::Gep:
                    if (a && a->kind() == MIROperandKind::Value && a->id < nval)
                        np = vals[a->id];
                    else if (a && a->kind() == MIROperandKind::Place &&
                             a->id < nplace)
                        np = places[a->id];
                    else
                        np.other = true;
                    break;
                case MIROpcode::Select: {
                    const MIROperand* b = operand_at(fn, inst, 1);
                    const MIROperand* c = operand_at(fn, inst, 2);
                    Prov pb, pc;
                    if (b && b->kind() == MIROperandKind::Value && b->id < nval)
                        pb = vals[b->id];
                    else
                        pb.other = true;
                    if (c && c->kind() == MIROperandKind::Value && c->id < nval)
                        pc = vals[c->id];
                    else
                        pc.other = true;
                    if (pb == pc && !pb.any()) np = pb;
                    else if (pb == pc && pb.bits != 0 && !pb.other) np = pb;
                    else np.other = true;
                    break;
                }
                default:
                    np.other = true;
                    break;
            }
            if (vals[v] != np) {
                vals[v] = np;
                changed = true;
            }
        }
        if (!changed) break;
    }

    // ── per-parameter memory access validation ───────────────────────────
    const bool function_body_ok =
        !param_mismatch && !raw_or_unsafe && !unknown_call && !bad_pointer_store &&
        !has_disallowed_mem;
    out.body_alias_safe = function_body_ok && return_alias_safe;
    if (!function_body_ok) {
        for (MIRAliasValueFact& pf : out.params) {
            const TypeId pt = pf.type;
            pf = MIRAliasValueFact{};
            pf.type = pt;
        }
        for (MIRAliasValueFact& vf : out.values) {
            const TypeId vt = vf.type;
            vf = MIRAliasValueFact{};
            vf.type = vt;
        }
        out.return_fact = MIRAliasValueFact{};
        if (fr->element != MIR_INVALID_ID) out.return_fact.type = fr->element;
        return;
    }

    bool candidate_body_ok[64] = {};
    bool candidate_writes[64] = {};
    bool candidate_reads[64] = {};
    uint64_t ref_param_mask = 0;
    const bool track_candidates = nparams <= bit_limit && function_body_ok &&
                                  return_alias_safe;
    if (track_candidates) {
        for (uint32_t i = 0; i < nparams; ++i) {
            candidate_body_ok[i] = true;
            MIRTypeKind k;
            if (type_kind(m, out.params[i].type, k) &&
                k == MIRTypeKind::Reference)
                ref_param_mask |= (uint64_t(1) << i);
        }
    }

    auto single_ref_param = [&](const Prov& p, uint32_t& pi) -> bool {
        if (p.other || p.bits == 0 || (p.bits & (p.bits - 1)) != 0) return false;
        if ((p.bits & ~ref_param_mask) != 0) return false;
        pi = 0;
        while (pi < 64 && (p.bits & (uint64_t(1) << pi)) == 0) ++pi;
        return pi < nparams;
    };
    auto prov_from_operand = [&](const MIROperand* o) -> Prov {
        Prov p;
        if (!o) return p;
        if (o->kind() == MIROperandKind::Value && o->id < nval) return vals[o->id];
        if (o->kind() == MIROperandKind::Place && o->id < nplace) return places[o->id];
        return p;
    };
    auto operand_type_for = [&](const MIROperand* o) -> TypeId {
        if (!o) return MIR_INVALID_ID;
        if (o->kind() == MIROperandKind::Value && o->id < nval)
            return fn.values[o->id].type;
        if (o->kind() == MIROperandKind::Place && o->id < nplace)
            return fn.places[o->id].type;
        return o->type();
    };

    if (track_candidates) {
        // Allowed parameter-spill store instruction indices.
        std::vector<uint32_t> spill_inst(nparams, MIR_INVALID_ID);
        for (uint32_t i = 0; i < nparams; ++i) {
            const ValueId pv = param_spill_value[i];
            if (pv == MIR_INVALID_ID || param_spill[i] == MIR_INVALID_ID) continue;
            for (uint32_t ii = 0; ii < fn.instructions.size(); ++ii) {
                const MIRInstruction& inst = fn.instructions[ii];
                if (inst.opcode() != MIROpcode::Store) continue;
                const MIROperand* d = operand_at(fn, inst, 0);
                const MIROperand* s = inst.operand_count >= 2
                                          ? operand_at(fn, inst, inst.operand_count - 1)
                                          : nullptr;
                if (d && d->kind() == MIROperandKind::Place &&
                    d->id == param_spill[i] && s &&
                    s->kind() == MIROperandKind::Value && s->id == pv) {
                    spill_inst[i] = ii;
                    break;
                }
            }
        }
        auto is_spill_inst = [&](uint32_t ii) -> bool {
            for (uint32_t i = 0; i < nparams; ++i)
                if (spill_inst[i] == ii) return true;
            return false;
        };

        for (uint32_t ii = 0; ii < fn.instructions.size(); ++ii) {
            if (is_spill_inst(ii)) continue;
            const MIRInstruction& inst = fn.instructions[ii];
            const MIROpcode op = inst.opcode();
            // Any derived pointer used in a non-memory opcode is an unknown
            // escape/use for the candidate.
            auto disqualify_all = [&]() {
                for (uint32_t i = 0; i < nparams; ++i) candidate_body_ok[i] = false;
            };
            auto check_nonmem_operands = [&]() {
                if (op == MIROpcode::Param || op == MIROpcode::Cast ||
                    op == MIROpcode::Borrow || op == MIROpcode::BorrowMut ||
                    op == MIROpcode::Copy || op == MIROpcode::Move ||
                    op == MIROpcode::Alloca || op == MIROpcode::Load ||
                    op == MIROpcode::Store || op == MIROpcode::Call)
                    return;
                for (uint32_t oi = 0; oi < inst.operand_count; ++oi) {
                    const MIROperand* o = operand_at(fn, inst, oi);
                    if (!o) continue;
                    const Prov pr = prov_from_operand(o);
                    if (pr.any()) {
                        disqualify_all();
                        return;
                    }
                    const TypeId ot = operand_type_for(o);
                    MIRTypeKind k;
                    if (ot != MIR_INVALID_ID && type_kind(m, ot, k) &&
                        ptr_like_kind(k)) {
                        // A pointer/reference operand in an unhandled opcode
                        // (compare/select/return/etc.) is conservatively an
                        // escape/observation for alias facts.
                        if (o->kind() == MIROperandKind::Value ||
                            o->kind() == MIROperandKind::Place) {
                            if (!is_const_string_or_null_def(
                                    fn, o->kind() == MIROperandKind::Value
                                            ? o->id
                                            : MIR_INVALID_ID)) {
                                disqualify_all();
                                return;
                            }
                        }
                    }
                }
            };

            switch (op) {
                case MIROpcode::Load: {
                    const MIROperand* base = operand_at(fn, inst, 0);
                    if (!base) break;
                    for (uint32_t oi = 1; oi < inst.operand_count; ++oi) {
                        const MIROperand* o = operand_at(fn, inst, oi);
                        if (!o || o->kind() != MIROperandKind::Value) continue;
                        const Prov pr = prov_from_operand(o);
                        if (pr.any()) disqualify_all();
                    }
                    if (base->kind() == MIROperandKind::Place) {
                        // Direct local/stack read; disjoint from a reference
                        // parameter's pointee.
                    } else if (base->kind() == MIROperandKind::Value) {
                        const Prov bp = prov_from_operand(base);
                        uint32_t ref_pi = 0;
                        if (!single_ref_param(bp, ref_pi)) {
                            for (uint32_t i = 0; i < nparams; ++i)
                                candidate_body_ok[i] = false;
                        } else if (ref_pi < nparams) {
                            candidate_reads[ref_pi] = true;
                        }
                        const TypeId rt = (inst.result_or_place < nval)
                                              ? fn.values[inst.result_or_place].type
                                              : MIR_INVALID_ID;
                        MIRTypeKind rk;
                        if (rt != MIR_INVALID_ID && type_kind(m, rt, rk) &&
                            ptr_like_kind(rk)) {
                            // Loading a pointer value out of memory is an
                            // untracked alias: disqualify.
                            disqualify_all();
                        }
                    } else {
                        disqualify_all();
                    }
                    break;
                }
                case MIROpcode::Store: {
                    const MIROperand* d = operand_at(fn, inst, 0);
                    if (!d) break;
                    const MIROperand* src =
                        inst.operand_count >= 2
                            ? operand_at(fn, inst, inst.operand_count - 1)
                            : nullptr;
                    if (d->kind() == MIROperandKind::Place) {
                        if (d->id < nplace) {
                            // Writing the parameter's pointer storage after
                            // the spill is not expected and disqualifies.
                            for (uint32_t i = 0; i < nparams; ++i) {
                                if (param_spill[i] == d->id) {
                                    candidate_body_ok[i] = false;
                                }
                            }
                        }
                    } else if (d->kind() == MIROperandKind::Value) {
                        const Prov dp = prov_from_operand(d);
                        uint32_t ref_pi = 0;
                        if (!single_ref_param(dp, ref_pi)) {
                            for (uint32_t i = 0; i < nparams; ++i)
                                candidate_body_ok[i] = false;
                        } else if (ref_pi < nparams) {
                            candidate_reads[ref_pi] = true;
                            candidate_writes[ref_pi] = true;
                        }
                    } else {
                        disqualify_all();
                    }
                    for (uint32_t oi = 1; oi < inst.operand_count; ++oi) {
                        const MIROperand* o = operand_at(fn, inst, oi);
                        if (!o) continue;
                        const bool is_src = (o == src);
                        if (is_src) {
                            const TypeId st = operand_type_for(o);
                            MIRTypeKind sk;
                            if (st != MIR_INVALID_ID && type_kind(m, st, sk) &&
                                ptr_like_kind(sk)) {
                                if (!(o->kind() == MIROperandKind::Value &&
                                      is_const_string_or_null_def(fn, o->id))) {
                                    disqualify_all();
                                }
                            }
                            continue;
                        }
                        const Prov pr = prov_from_operand(o);
                        if (pr.any()) disqualify_all();
                        const TypeId ot = operand_type_for(o);
                        MIRTypeKind ok;
                        if (ot != MIR_INVALID_ID && type_kind(m, ot, ok) &&
                            ptr_like_kind(ok)) {
                            disqualify_all();
                        }
                    }
                    break;
                }
                case MIROpcode::Call: {
                    for (uint32_t oi = 1; oi < inst.operand_count; ++oi) {
                        const MIROperand* o = operand_at(fn, inst, oi);
                        if (!o) continue;
                        const Prov pr = prov_from_operand(o);
                        if (pr.any()) disqualify_all();
                    }
                    break;
                }
                case MIROpcode::Cast: {
                    const MIROperand* a = operand_at(fn, inst, 0);
                    const Prov pr = prov_from_operand(a);
                    // ref->ref casts propagate; raw casts were structurally
                    // disallowed above. Ensure result type is ref for safety.
                    if (pr.any()) {
                        const TypeId rt = (inst.result_or_place < nval)
                                              ? fn.values[inst.result_or_place].type
                                              : MIR_INVALID_ID;
                        MIRTypeKind rk;
                        if (rt == MIR_INVALID_ID || !type_kind(m, rt, rk) ||
                            rk != MIRTypeKind::Reference)
                            disqualify_all();
                    }
                    break;
                }
                case MIROpcode::Borrow:
                case MIROpcode::BorrowMut:
                case MIROpcode::Copy:
                case MIROpcode::Move:
                    break;
                case MIROpcode::Assign:
                case MIROpcode::CopyInit:
                case MIROpcode::MoveInit: {
                    for (uint32_t oi = 0; oi < inst.operand_count; ++oi) {
                        const MIROperand* o = operand_at(fn, inst, oi);
                        const Prov pr = prov_from_operand(o);
                        if (pr.any()) disqualify_all();
                    }
                    break;
                }
                default:
                    check_nonmem_operands();
                    break;
            }
        }
    }

    // Apply per-parameter alias/readonly only when the full local proof holds.
    for (uint32_t i = 0; i < nparams; ++i) {
        if (!out.params[i].eligible) continue;
        const TypeId pt = out.params[i].type;
        const MIRTypeRecord& pr = m.types.get(pt);
        if (pr.kind != MIRTypeKind::Reference) continue;
        if (!out.params[i].freeze) continue;
        const bool mutable_ref = (pr.flags & TF_MUTABLE) != 0;
        if (!track_candidates || !candidate_body_ok[i]) continue;
        if (mutable_ref) {
            // noalias only on an exclusive mutable reference whose body proof
            // found no escapes/aliases/writes-through-other-pointers.  The
            // candidate must actually be accessed through its provenance (or
            // have no pointer memory effects at all).
            if (!candidate_writes[i] && !candidate_reads[i]) continue;
            out.params[i].noalias = true;
        } else {
            // Shared &T: no noalias (two shared references may alias); readonly
            // only when no write is observed through the parameter.
            if (candidate_writes[i]) continue;
            if (!candidate_reads[i] && !candidate_writes[i]) continue;
            out.params[i].readonly = true;
        }
    }

    // ── return fact (all explicit return operands joined) ────────────────
    {
        bool have_return = false;
        bool all_ok = true;
        MIRAliasValueFact ret;
        ret.type = fr->element;
        uint32_t return_count = 0;
        for (uint32_t ii = 0; ii < fn.instructions.size(); ++ii) {
            const MIRInstruction& inst = fn.instructions[ii];
            if (inst.opcode() != MIROpcode::Return) continue;
            ++return_count;
            if (inst.operand_count == 0) {
                all_ok = false;
                continue;
            }
            const MIROperand* r = operand_at(fn, inst, 0);
            if (!r || r->kind() != MIROperandKind::Value || r->id >= nval) {
                all_ok = false;
                continue;
            }
            const MIRAliasValueFact& vf = out.values[r->id];
            if (!have_return) {
                ret = vf;
                ret.type = fr->element;
                have_return = true;
            } else {
                // Conservative join: keep only common facts.
                ret.noundef = ret.noundef && vf.noundef;
                ret.nonnull = ret.nonnull && vf.nonnull;
                ret.freeze = ret.freeze && vf.freeze;
                ret.eligible = ret.eligible || vf.eligible;
                ret.has_range = ret.has_range && vf.has_range;
                if (ret.has_range)
                    ret.range = miri_range_join(ret.range, vf.range);
                ret.alignment = (ret.alignment == vf.alignment) ? ret.alignment : 0;
                ret.dereferenceable_bytes =
                    (ret.dereferenceable_bytes == vf.dereferenceable_bytes)
                        ? ret.dereferenceable_bytes
                        : 0;
                ret.dereferenceable = ret.dereferenceable_bytes != 0;
            }
        }
        if (return_count == 0 || !have_return || !all_ok) {
            // Void functions have no return value facts.
            if (m.types.get(fr->element).kind == MIRTypeKind::Void) {
                out.return_fact = MIRAliasValueFact{};
                out.return_fact.type = fr->element;
            }
        } else {
            // Return facts use the declared return type's type-level contract
            // for eligible scalars/references, joined with operand facts for
            // noundef/range.
            MIRAliasValueFact tf = ret;
            tf.type = fr->element;
            const MIRTypeRecord& rr = m.types.get(fr->element);
            if (rr.kind == MIRTypeKind::Reference) {
                bool fz = false;
                uint32_t sz = 0, al = 0;
                if (miri_type_is_alias_eligible(m, rr.element, fz) &&
                    eligible_impl(m, rr.element, &sz, &al, 0) && sz > 0) {
                    tf.eligible = true;
                    tf.freeze = fz;
                    tf.nonnull = true;
                    tf.dereferenceable = true;
                    tf.dereferenceable_bytes = sz;
                    tf.alignment = al;
                } else {
                    tf = MIRAliasValueFact{};
                    tf.type = fr->element;
                }
            } else if (scalar_kind(rr.kind)) {
                // `noundef`/range came from the joined operand facts; ensure
                // the type itself is eligible.
                bool fz = false;
                if (!miri_type_is_alias_eligible(m, fr->element, fz)) {
                    tf.noundef = false;
                    tf.has_range = false;
                    tf.range = MIRIntRange{};
                }
                tf.eligible = true;
                tf.freeze = fz;
            }
            out.return_fact = tf;
        }
    }
}

bool alias_fact_for_param(const MIRAliasFacts& facts, uint32_t index,
                          MIRAliasValueFact& out) {
    if (facts.disabled || !facts.computed || index >= facts.params.size()) return false;
    out = facts.params[index];
    return true;
}

bool alias_fact_for_value(const MIRAliasFacts& facts, ValueId value,
                          MIRAliasValueFact& out) {
    if (facts.disabled || !facts.computed || value >= facts.values.size()) return false;
    out = facts.values[value];
    return true;
}

std::string alias_facts_report(const MIRModule& m, const MIRFunction& fn,
                               const MIRAliasFacts& facts) {
    std::string fname;
    if (fn.symbol != MIR_INVALID_ID && fn.symbol < m.symbols.size()) {
        const MIRSymbolRecord& rec = m.symbols.get(fn.symbol);
        fname = m.symbols.mangled_name(rec);
    } else {
        fname = "__unknown_fn";
    }
    std::string out;
    out += "alias-facts function=" + fname;
    out += " computed=" + std::string(facts.computed ? "true" : "false");
    out += " disabled=" + std::string(facts.disabled ? "true" : "false");
    out += " abi_safe=" + std::string(facts.abi_safe ? "true" : "false");
    out += " body_alias_safe=" +
           std::string(facts.body_alias_safe ? "true" : "false");
    out += " has_range_facts=" +
           std::string(facts.has_range_facts ? "true" : "false");
    out += " range_bailed_out=" +
           std::string(facts.range_bailed_out ? "true" : "false");
    out += " hash=" + std::to_string(facts.content_hash());
    out += "\n";
    for (uint32_t i = 0; i < facts.params.size(); ++i) {
        out += "alias-param function=" + fname + " index=" + std::to_string(i) +
               " type=" + std::to_string(facts.params[i].type) + " flags=" +
               fact_flags(facts.params[i]) + "\n";
    }
    for (uint32_t v = 0; v < facts.values.size(); ++v) {
        out += "alias-value function=" + fname + " value=" + std::to_string(v) +
               " type=" + std::to_string(facts.values[v].type) + " flags=" +
               fact_flags(facts.values[v]) + "\n";
    }
    out += "alias-return function=" + fname + " type=" +
           std::to_string(facts.return_fact.type) + " flags=" +
           fact_flags(facts.return_fact) + "\n";
    return out;
}

} // namespace mir
