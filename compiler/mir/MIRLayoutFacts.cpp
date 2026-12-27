// Copyright (c) Chemical Language Foundation 2026.
//
// A1.26 internal layout facts + opt-in solver. See MIRLayoutFacts.h for the
// contract and the analysis-only / no-ABI-change guarantee.

#include "MIRLayoutFacts.h"

#include "MIRAliasFacts.h"

#include <algorithm>
#include <cstdint>
#include <cstring>
#include <limits>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace mir {

namespace {

constexpr uint32_t kDefaultMaxDepth = 32;
constexpr uint32_t kHardMaxDepth = 64;

bool valid_type(const MIRTypeTable& types, TypeId id) {
    return id != MIR_INVALID_ID && id < types.size();
}

uint32_t clamp_depth(uint32_t max_depth) {
    if (max_depth == 0) return 1;
    if (max_depth > kHardMaxDepth) return kHardMaxDepth;
    return max_depth;
}

uint32_t field_kind_byte(MIRFieldKind k) {
    return static_cast<uint32_t>(k);
}

bool field_is_kind(const MIRFieldInfo& f, MIRFieldKind k) {
    return f.kind == field_kind_byte(k);
}

bool name_has_interior_mutability(std::string_view name) {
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

/** Recognise the known non-null single-pointer wrappers by their mangled or
 *  plain name. The structural checks in `recognized_nonnull_wrapper` are
 *  required as well, so this is only a conservative name gate. */
bool box_like_name(std::string_view name) {
    if (name.empty()) return false;
    static const char* const prefixes[] = {
        "std_stdBox", "std_stdNonNull", "std_stdUnique",
        "std_stdArc", "std_stdRc",
        "Box", "NonNull", "Unique", "Arc", "Rc",
    };
    for (const char* p : prefixes) {
        const size_t len = std::strlen(p);
        if (name.size() < len || name.substr(0, len) != p) continue;
        if (name.size() == len) return true;
        const char next = name[len];
        if (next == '_' || next == '<' || next == ' ') return true;
    }
    return false;
}

bool in_nonnull_wrappers(const MIRLayoutAnalysisOptions& opts, TypeId id) {
    for (TypeId w : opts.nonnull_wrappers) {
        if (w == id) return true;
    }
    return false;
}

// ── hashing / serialization helpers ─────────────────────────────────────────

uint64_t hash_start() { return 1469598103934665603ull; }

uint64_t hash_u64(uint64_t h, uint64_t v) {
    for (uint32_t i = 0; i < 8; ++i) {
        h ^= (v >> (i * 8)) & 0xffu;
        h *= 1099511628211ull;
    }
    return h;
}

uint64_t hash_str(uint64_t h, const std::string& s) {
    h = hash_u64(h, s.size());
    for (unsigned char c : s) {
        h ^= c;
        h *= 1099511628211ull;
    }
    return h;
}

uint64_t hash_range(uint64_t h, const MIRLayoutRange& r) {
    h = hash_u64(h, r.known ? 1u : 0u);
    h = hash_u64(h, r.bits);
    h = hash_u64(h, r.is_unsigned ? 1u : 0u);
    h = hash_u64(h, static_cast<uint64_t>(r.signed_lo));
    h = hash_u64(h, static_cast<uint64_t>(r.signed_hi));
    h = hash_u64(h, r.unsigned_lo);
    h = hash_u64(h, r.unsigned_hi);
    return h;
}

uint64_t hash_niche(uint64_t h, const MIRNicheFacts& n) {
    h = hash_u64(h, static_cast<uint64_t>(n.validity_kind));
    h = hash_u64(h, n.has_valid_range ? 1u : 0u);
    h = hash_range(h, n.valid_range);
    h = hash_u64(h, n.valid_value_count);
    h = hash_u64(h, static_cast<uint64_t>(n.kind));
    h = hash_u64(h, n.niche_count);
    h = hash_u64(h, n.has_niche_value ? 1u : 0u);
    h = hash_u64(h, n.niche_value_bits);
    return h;
}

void append_range(std::string& out, const MIRLayoutRange& r) {
    out += "range=";
    if (!r.known) {
        out += "unknown";
        return;
    }
    out += r.is_unsigned ? "u" : "i";
    out += std::to_string(r.bits);
    out += "[";
    if (r.is_unsigned) {
        out += std::to_string(r.unsigned_lo);
        out += ",";
        out += std::to_string(r.unsigned_hi);
    } else {
        out += std::to_string(r.signed_lo);
        out += ",";
        out += std::to_string(r.signed_hi);
    }
    out += "]";
}

void append_niche(std::string& out, const MIRNicheFacts& n) {
    out += "validity=";
    out += mir_validity_kind_name(n.validity_kind);
    out += ";";
    append_range(out, n.valid_range);
    out += ";valid_count=";
    out += std::to_string(n.valid_value_count);
    out += ";niche=";
    out += mir_niche_kind_name(n.kind);
    out += ";niche_count=";
    out += std::to_string(n.niche_count);
    if (n.has_niche_value) {
        out += ";niche_value=";
        out += std::to_string(n.niche_value_bits);
    }
}

// ── scalar validity / niche helpers ─────────────────────────────────────────

uint64_t mask_for_bits(uint32_t bits) {
    if (bits >= 64) return UINT64_MAX;
    return (uint64_t(1) << bits) - 1;
}

uint64_t unsigned_max(uint32_t bits) {
    if (bits >= 64) return UINT64_MAX;
    return (uint64_t(1) << bits) - 1;
}

void signed_min_max(uint32_t bits, int64_t& lo, int64_t& hi) {
    if (bits >= 64) {
        lo = INT64_MIN;
        hi = INT64_MAX;
    } else {
        lo = -(int64_t(1) << (bits - 1));
        hi = (int64_t(1) << (bits - 1)) - 1;
    }
}

/** Width/signedness for bool/int nibble analysis. Bool is one byte (8 bits of
 *  storage), ints up to 8 bytes; wider ints stay Unknown/no-niche. */
bool scalar_type_bits(const MIRTypeRecord& r, uint32_t& bits, bool& is_unsigned) {
    if (r.kind == MIRTypeKind::Bool) {
        if (r.size != 1) return false;
        bits = 8;
        is_unsigned = true;
        return true;
    }
    if (r.kind != MIRTypeKind::Int) return false;
    if (r.size == 0 || r.size > 8) return false;
    bits = r.size * 8u;
    is_unsigned = (r.flags & TF_SIGNED) == 0;
    return true;
}

MIRLayoutRange full_range(uint32_t bits, bool is_unsigned) {
    MIRLayoutRange r;
    r.known = true;
    r.bits = bits;
    r.is_unsigned = is_unsigned;
    if (is_unsigned) {
        r.unsigned_lo = 0;
        r.unsigned_hi = unsigned_max(bits);
    } else {
        signed_min_max(bits, r.signed_lo, r.signed_hi);
    }
    return r;
}

bool validate_range_for_type(const MIRTypeRecord& rec, const MIRLayoutRange& in,
                             MIRLayoutRange& out, uint32_t& bits,
                             bool& is_unsigned) {
    if (!in.known) return false;
    if (!scalar_type_bits(rec, bits, is_unsigned)) return false;
    if (in.bits != bits || in.is_unsigned != is_unsigned) return false;
    out = MIRLayoutRange{};
    out.known = true;
    out.bits = bits;
    out.is_unsigned = is_unsigned;
    if (is_unsigned) {
        out.unsigned_lo = in.unsigned_lo;
        out.unsigned_hi = in.unsigned_hi;
        if (out.unsigned_lo > out.unsigned_hi) return false;
        if (out.unsigned_hi > unsigned_max(bits)) return false;
    } else {
        int64_t min = 0, max = 0;
        signed_min_max(bits, min, max);
        out.signed_lo = in.signed_lo;
        out.signed_hi = in.signed_hi;
        if (out.signed_lo > out.signed_hi) return false;
        if (out.signed_lo < min || out.signed_hi > max) return false;
    }
    return true;
}

/** Dense enum member values 0..count-1 in the type's signedness. */
bool dense_enum_range(uint32_t count, uint32_t bits, bool is_unsigned,
                      MIRLayoutRange& out) {
    if (count == 0) return false;
    out = MIRLayoutRange{};
    out.known = true;
    out.bits = bits;
    out.is_unsigned = is_unsigned;
    if (is_unsigned) {
        const uint64_t max = unsigned_max(bits);
        if (static_cast<uint64_t>(count) > max) {
            if (static_cast<uint64_t>(count) == max + 1) {
                out.unsigned_lo = 0;
                out.unsigned_hi = max;
                return true;
            }
            return false;
        }
        out.unsigned_lo = 0;
        out.unsigned_hi = static_cast<uint64_t>(count) - 1;
        return true;
    }
    int64_t min = 0, max = 0;
    signed_min_max(bits, min, max);
    if (static_cast<int64_t>(count) - 1 > max) return false;
    out.signed_lo = 0;
    out.signed_hi = static_cast<int64_t>(count) - 1;
    return true;
}

struct RangeEval {
    uint64_t valid_count = 0;
    uint64_t niche_count = 0;
    bool has_niche_value = false;
    uint64_t niche_value_bits = 0;
};

RangeEval evaluate_valid_range(const MIRLayoutRange& r) {
    RangeEval e;
    if (!r.known || r.bits == 0 || r.bits > 64) return e;
    const uint32_t bits = r.bits;
    bool full = false;
    if (bits < 64) {
        const uint64_t total = uint64_t(1) << bits;
        uint64_t len = 0;
        if (r.is_unsigned) {
            len = r.unsigned_hi - r.unsigned_lo + 1;
        } else {
            len = static_cast<uint64_t>(r.signed_hi) -
                  static_cast<uint64_t>(r.signed_lo) + 1;
        }
        e.valid_count = len;
        if (len >= total) {
            full = true;
            e.niche_count = 0;
        } else {
            e.niche_count = total - len;
        }
    } else {
        if (r.is_unsigned) {
            full = (r.unsigned_lo == 0 && r.unsigned_hi == UINT64_MAX);
        } else {
            full = (r.signed_lo == INT64_MIN && r.signed_hi == INT64_MAX);
        }
        if (full) {
            // 2^64 valid values: saturate the count; no unused pattern.
            e.valid_count = UINT64_MAX;
            e.niche_count = 0;
        } else {
            uint64_t span = 0;
            if (r.is_unsigned) {
                span = r.unsigned_hi - r.unsigned_lo;
            } else {
                span = static_cast<uint64_t>(r.signed_hi) -
                       static_cast<uint64_t>(r.signed_lo);
            }
            const uint64_t len = span + 1;
            e.valid_count = len;
            e.niche_count = uint64_t(0) - len; // 2^64 - len
        }
    }
    if (full || e.niche_count == 0) return e;
    if (r.is_unsigned) {
        const uint64_t max = unsigned_max(bits);
        uint64_t v = 0;
        if (r.unsigned_hi < max) v = r.unsigned_hi + 1;
        else if (r.unsigned_lo > 0) v = r.unsigned_lo - 1;
        e.niche_value_bits = v & mask_for_bits(bits);
    } else {
        int64_t min = 0, max = 0;
        signed_min_max(bits, min, max);
        int64_t v = 0;
        if (r.signed_hi < max) v = r.signed_hi + 1;
        else if (r.signed_lo > min) v = r.signed_lo - 1;
        e.niche_value_bits = static_cast<uint64_t>(v) & mask_for_bits(bits);
    }
    e.has_niche_value = true;
    return e;
}

void analyze_bool_niche(const MIRTypeRecord& r, MIRNicheFacts& out) {
    out = MIRNicheFacts{};
    if (r.size != 1 || r.alignment != 1) return;
    out.validity_kind = MIRValidityKind::Bool;
    out.has_valid_range = true;
    out.valid_range.known = true;
    out.valid_range.bits = 8;
    out.valid_range.is_unsigned = true;
    out.valid_range.unsigned_lo = 0;
    out.valid_range.unsigned_hi = 1;
    out.valid_value_count = 2;
    out.kind = MIRNicheKind::BoolInvalidValues;
    out.niche_count = 254;
    out.has_niche_value = true;
    out.niche_value_bits = 2;
}

void analyze_int_niche(const MIRTypeRecord& r, const MIRLayoutHint* hint,
                       MIRNicheFacts& out) {
    out = MIRNicheFacts{};
    uint32_t bits = 0;
    bool is_unsigned = false;
    if (!scalar_type_bits(r, bits, is_unsigned)) return;

    MIRLayoutRange range;
    MIRValidityKind vkind = MIRValidityKind::IntegerRange;
    MIRNicheKind nkind = MIRNicheKind::IntegerRange;
    bool have_range = false;

    if (hint != nullptr && hint->finite_enum) {
        vkind = MIRValidityKind::FiniteEnum;
        nkind = MIRNicheKind::FiniteEnum;
        if (hint->has_valid_range) {
            have_range = validate_range_for_type(r, hint->valid_range, range, bits,
                                                 is_unsigned);
        } else if (hint->enum_member_count > 0) {
            have_range = dense_enum_range(hint->enum_member_count, bits,
                                          is_unsigned, range);
        }
    } else if (hint != nullptr && hint->has_valid_range) {
        have_range = validate_range_for_type(r, hint->valid_range, range, bits,
                                             is_unsigned);
    }

    if (!have_range) {
        // No usable hint (or an unmatched hint): the type's full range is
        // known from its width, and has no niche.
        range = full_range(bits, is_unsigned);
        vkind = MIRValidityKind::IntegerRange;
        nkind = MIRNicheKind::IntegerRange;
    }

    out.validity_kind = vkind;
    out.has_valid_range = true;
    out.valid_range = range;
    const RangeEval eval = evaluate_valid_range(range);
    out.valid_value_count = eval.valid_count;
    if (eval.niche_count > 0) {
        out.kind = nkind;
        out.niche_count = eval.niche_count;
        out.has_niche_value = eval.has_niche_value;
        out.niche_value_bits = eval.niche_value_bits;
    }
}

bool recognized_nonnull_wrapper(const MIRModule& module, TypeId id,
                                const MIRLayoutAnalysisOptions& opts) {
    if (!valid_type(module.types, id)) return false;
    const MIRTypeRecord& r = module.types.get(id);
    if (r.kind != MIRTypeKind::Struct) return false;
    if (r.packed || r.transparent) return false;
    if (r.data_count != 1) return false;
    const MIRFieldInfo* f = module.types.field_of(id, 0);
    if (!f) return false;
    if (!field_is_kind(*f, MIRFieldKind::Direct)) return false;
    if ((f->flags & MFF_VOLATILE) != 0) return false;
    if (!valid_type(module.types, f->type)) return false;
    const MIRTypeRecord& fr = module.types.get(f->type);
    if (fr.kind != MIRTypeKind::Pointer && fr.kind != MIRTypeKind::Reference) {
        return false;
    }
    if (r.explicit_alignment > fr.alignment) return false;
    if (r.size == 0 || r.size != fr.size) return false;
    if (r.alignment == 0 || r.alignment != fr.alignment) return false;
    if (f->offset != 0) return false;
    if (name_has_interior_mutability(module.types.name_view(id))) return false;
    if (in_nonnull_wrappers(opts, id)) return true;
    return box_like_name(module.types.name_view(id));
}

void compute_niche_impl(const MIRModule& module, TypeId id,
                        const MIRLayoutAnalysisOptions& opts,
                        TypeId* stack, uint32_t depth, uint32_t max_depth,
                        MIRNicheFacts& out, bool& guard_hit) {
    out = MIRNicheFacts{};
    if (!valid_type(module.types, id)) return;
    if (depth >= max_depth) {
        guard_hit = true;
        return;
    }
    for (uint32_t i = 0; i < depth; ++i) {
        if (stack[i] == id) {
            guard_hit = true;
            return;
        }
    }
    const MIRTypeRecord& r = module.types.get(id);
    switch (r.kind) {
        case MIRTypeKind::Bool:
            analyze_bool_niche(r, out);
            return;
        case MIRTypeKind::Int: {
            const MIRLayoutHint* hint = nullptr;
            for (const MIRLayoutHint& h : opts.hints) {
                if (h.type == id) {
                    hint = &h;
                    break;
                }
            }
            analyze_int_niche(r, hint, out);
            return;
        }
        case MIRTypeKind::Reference:
            if (r.size == 0 || r.alignment == 0) return;
            out.validity_kind = MIRValidityKind::NonNullPointer;
            out.kind = MIRNicheKind::NonNullReference;
            out.niche_count = 1;
            out.has_niche_value = true;
            out.niche_value_bits = 0;
            return;
        case MIRTypeKind::Struct:
            if (recognized_nonnull_wrapper(module, id, opts)) {
                out.validity_kind = MIRValidityKind::NonNullPointer;
                out.kind = MIRNicheKind::NonNullBox;
                out.niche_count = 1;
                out.has_niche_value = true;
                out.niche_value_bits = 0;
            }
            return;
        default:
            // Void, Float, Pointer (raw), Array, Union, Variant, Function,
            // Opaque/unknown: conservatively no niche.
            return;
    }
}

// ── recursive metadata scans (bounded, cycle-guarded) ───────────────────────

bool scan_recursive_volatile(const MIRTypeTable& types, TypeId id, TypeId* stack,
                             uint32_t depth, uint32_t max_depth, bool& capped,
                             bool& volatile_found) {
    if (!valid_type(types, id)) return false;
    if (depth >= max_depth) {
        capped = true;
        return false;
    }
    for (uint32_t i = 0; i < depth; ++i) {
        if (stack[i] == id) return true;
    }
    stack[depth] = id;
    const MIRTypeRecord& r = types.get(id);
    switch (r.kind) {
        case MIRTypeKind::Array:
        case MIRTypeKind::Reference:
        case MIRTypeKind::Pointer:
            return scan_recursive_volatile(types, r.element, stack, depth + 1,
                                           max_depth, capped, volatile_found);
        case MIRTypeKind::Function: {
            if (scan_recursive_volatile(types, r.element, stack, depth + 1,
                                        max_depth, capped, volatile_found))
                return true;
            const uint32_t n = r.data_count;
            if (r.data_offset + n <= types.data_size()) {
                for (uint32_t i = 0; i < n; ++i) {
                    if (scan_recursive_volatile(types, types.data_at(r.data_offset + i),
                                                stack, depth + 1, max_depth,
                                                capped, volatile_found))
                        return true;
                }
            }
            return false;
        }
        case MIRTypeKind::Struct:
        case MIRTypeKind::Union:
        case MIRTypeKind::Variant: {
            for (uint32_t i = 0; i < r.data_count; ++i) {
                const MIRFieldInfo* f = types.field_of(id, i);
                if (!f) continue;
                if ((f->flags & MFF_VOLATILE) != 0) volatile_found = true;
                if (scan_recursive_volatile(types, f->type, stack, depth + 1,
                                            max_depth, capped, volatile_found))
                    return true;
            }
            return false;
        }
        default:
            return false;
    }
}

bool scan_interior_mutability(const MIRTypeTable& types, TypeId id, TypeId* stack,
                              uint32_t depth, uint32_t max_depth, bool& capped) {
    if (!valid_type(types, id)) return false;
    if (depth >= max_depth) {
        capped = true;
        return true; // conservative unknown
    }
    for (uint32_t i = 0; i < depth; ++i) {
        if (stack[i] == id) return false; // plain cycle does not itself imply IM
    }
    if (name_has_interior_mutability(types.name_view(id))) return true;
    stack[depth] = id;
    const MIRTypeRecord& r = types.get(id);
    switch (r.kind) {
        case MIRTypeKind::Array:
        case MIRTypeKind::Reference:
        case MIRTypeKind::Pointer:
            return scan_interior_mutability(types, r.element, stack, depth + 1,
                                            max_depth, capped);
        case MIRTypeKind::Struct:
        case MIRTypeKind::Union:
        case MIRTypeKind::Variant:
            for (uint32_t i = 0; i < r.data_count; ++i) {
                const MIRFieldInfo* f = types.field_of(id, i);
                if (!f) continue;
                if (scan_interior_mutability(types, f->type, stack, depth + 1,
                                             max_depth, capped))
                    return true;
            }
            return false;
        default:
            return false;
    }
}

uint64_t align_up64(uint64_t value, uint64_t align) {
    if (align <= 1) return value;
    const uint64_t rem = value % align;
    if (rem == 0) return value;
    const uint64_t add = align - rem;
    if (value > UINT64_MAX - add) return UINT64_MAX;
    return value + add;
}

} // namespace

const char* mir_layout_repr_name(MIRLayoutReprKind kind) {
    switch (kind) {
        case MIRLayoutReprKind::Default: return "default";
        case MIRLayoutReprKind::Packed: return "packed";
        case MIRLayoutReprKind::Transparent: return "transparent";
    }
    return "default";
}

const char* mir_validity_kind_name(MIRValidityKind kind) {
    switch (kind) {
        case MIRValidityKind::Unknown: return "unknown";
        case MIRValidityKind::Bool: return "bool";
        case MIRValidityKind::IntegerRange: return "integer_range";
        case MIRValidityKind::FiniteEnum: return "finite_enum";
        case MIRValidityKind::NonNullPointer: return "nonnull_pointer";
    }
    return "unknown";
}

const char* mir_niche_kind_name(MIRNicheKind kind) {
    switch (kind) {
        case MIRNicheKind::None: return "none";
        case MIRNicheKind::BoolInvalidValues: return "bool";
        case MIRNicheKind::NonNullReference: return "nonnull_reference";
        case MIRNicheKind::NonNullBox: return "nonnull_box";
        case MIRNicheKind::FiniteEnum: return "finite_enum";
        case MIRNicheKind::IntegerRange: return "integer_range";
    }
    return "none";
}

// ── comparison / hashing / serialization ────────────────────────────────────

bool MIRLayoutRange::operator==(const MIRLayoutRange& o) const {
    return known == o.known && bits == o.bits && is_unsigned == o.is_unsigned &&
           signed_lo == o.signed_lo && signed_hi == o.signed_hi &&
           unsigned_lo == o.unsigned_lo && unsigned_hi == o.unsigned_hi;
}

bool MIRNicheFacts::operator==(const MIRNicheFacts& o) const {
    return validity_kind == o.validity_kind &&
           has_valid_range == o.has_valid_range && valid_range == o.valid_range &&
           valid_value_count == o.valid_value_count && kind == o.kind &&
           niche_count == o.niche_count && has_niche_value == o.has_niche_value &&
           niche_value_bits == o.niche_value_bits;
}

bool MIRLayoutFieldFact::operator==(const MIRLayoutFieldFact& o) const {
    return index == o.index && type == o.type && name == o.name &&
           kind == o.kind && flags == o.flags && offset == o.offset &&
           size == o.size && alignment == o.alignment &&
           natural_alignment == o.natural_alignment &&
           explicit_alignment == o.explicit_alignment &&
           padding_before == o.padding_before &&
           volatile_field == o.volatile_field;
}

bool MIRLayoutFacts::operator==(const MIRLayoutFacts& o) const {
    return version == o.version && type == o.type && type_name == o.type_name &&
           kind == o.kind && flags == o.flags && int_kind == o.int_kind &&
           is_signed == o.is_signed && complete == o.complete &&
           size_known == o.size_known && alignment_known == o.alignment_known &&
           size == o.size && alignment == o.alignment &&
           field_count == o.field_count && fields == o.fields &&
           padding_bytes == o.padding_bytes && repr == o.repr &&
           packed == o.packed && transparent == o.transparent &&
           explicit_alignment == o.explicit_alignment && copy == o.copy &&
           freeze == o.freeze && interior_mutability == o.interior_mutability &&
           volatile_field == o.volatile_field && recursive == o.recursive &&
           depth_capped == o.depth_capped && is_array == o.is_array &&
           element_type == o.element_type && array_length == o.array_length &&
           element_size == o.element_size &&
           element_alignment == o.element_alignment &&
           array_stride == o.array_stride && has_variant_tag == o.has_variant_tag &&
           variant_tag_type == o.variant_tag_type &&
           variant_tag_offset == o.variant_tag_offset &&
           variant_tag_size == o.variant_tag_size &&
           variant_tag_alignment == o.variant_tag_alignment &&
           variant_case_count == o.variant_case_count && niche == o.niche;
}

bool MIRLayoutPlan::operator==(const MIRLayoutPlan& o) const {
    return version == o.version && type == o.type &&
           payload_type == o.payload_type && option_like == o.option_like &&
           declined == o.declined && complete == o.complete &&
           size_known == o.size_known && alignment_known == o.alignment_known &&
           tagged == o.tagged && uses_niche == o.uses_niche &&
           niche_kind == o.niche_kind && niche_count == o.niche_count &&
           niche_value_known == o.niche_value_known &&
           niche_value_bits == o.niche_value_bits && size == o.size &&
           alignment == o.alignment && payload_offset == o.payload_offset &&
           payload_size == o.payload_size &&
           payload_alignment == o.payload_alignment &&
           tag_offset == o.tag_offset && tag_size == o.tag_size &&
           tag_alignment == o.tag_alignment && field_count == o.field_count;
}

uint64_t MIRLayoutFacts::content_hash() const {
    uint64_t h = hash_start();
    h = hash_u64(h, version);
    h = hash_u64(h, type);
    h = hash_str(h, type_name);
    h = hash_u64(h, static_cast<uint64_t>(kind));
    h = hash_u64(h, flags);
    h = hash_u64(h, int_kind);
    h = hash_u64(h, is_signed ? 1u : 0u);
    h = hash_u64(h, complete ? 1u : 0u);
    h = hash_u64(h, size_known ? 1u : 0u);
    h = hash_u64(h, alignment_known ? 1u : 0u);
    h = hash_u64(h, size);
    h = hash_u64(h, alignment);
    h = hash_u64(h, field_count);
    h = hash_u64(h, fields.size());
    for (const MIRLayoutFieldFact& f : fields) {
        h = hash_u64(h, f.index);
        h = hash_u64(h, f.type);
        h = hash_str(h, f.name);
        h = hash_u64(h, f.kind);
        h = hash_u64(h, f.flags);
        h = hash_u64(h, f.offset);
        h = hash_u64(h, f.size);
        h = hash_u64(h, f.alignment);
        h = hash_u64(h, f.natural_alignment);
        h = hash_u64(h, f.explicit_alignment);
        h = hash_u64(h, f.padding_before);
        h = hash_u64(h, f.volatile_field ? 1u : 0u);
    }
    h = hash_u64(h, padding_bytes);
    h = hash_u64(h, static_cast<uint64_t>(repr));
    h = hash_u64(h, packed ? 1u : 0u);
    h = hash_u64(h, transparent ? 1u : 0u);
    h = hash_u64(h, explicit_alignment);
    h = hash_u64(h, copy ? 1u : 0u);
    h = hash_u64(h, freeze ? 1u : 0u);
    h = hash_u64(h, interior_mutability ? 1u : 0u);
    h = hash_u64(h, volatile_field ? 1u : 0u);
    h = hash_u64(h, recursive ? 1u : 0u);
    h = hash_u64(h, depth_capped ? 1u : 0u);
    h = hash_u64(h, is_array ? 1u : 0u);
    h = hash_u64(h, element_type);
    h = hash_u64(h, array_length);
    h = hash_u64(h, element_size);
    h = hash_u64(h, element_alignment);
    h = hash_u64(h, array_stride);
    h = hash_u64(h, has_variant_tag ? 1u : 0u);
    h = hash_u64(h, variant_tag_type);
    h = hash_u64(h, variant_tag_offset);
    h = hash_u64(h, variant_tag_size);
    h = hash_u64(h, variant_tag_alignment);
    h = hash_u64(h, variant_case_count);
    h = hash_niche(h, niche);
    return h;
}

std::string MIRLayoutFacts::serialize() const {
    std::string out;
    out.reserve(256 + fields.size() * 80);
    out += "layout-facts v=";
    out += std::to_string(version);
    out += " type=";
    out += std::to_string(type);
    out += " name=";
    out += type_name;
    out += " kind=";
    out += std::to_string(static_cast<uint32_t>(kind));
    out += " flags=";
    out += std::to_string(flags);
    out += " int_kind=";
    out += std::to_string(int_kind);
    out += " signed=";
    out += is_signed ? "1" : "0";
    out += " complete=";
    out += complete ? "1" : "0";
    out += " size=";
    out += std::to_string(size);
    out += " align=";
    out += std::to_string(alignment);
    out += " fields=";
    out += std::to_string(field_count);
    out += " stored_fields=";
    out += std::to_string(fields.size());
    out += " padding=";
    out += std::to_string(padding_bytes);
    out += " repr=";
    out += mir_layout_repr_name(repr);
    out += " packed=";
    out += packed ? "1" : "0";
    out += " transparent=";
    out += transparent ? "1" : "0";
    out += " explicit_align=";
    out += std::to_string(explicit_alignment);
    out += " copy=";
    out += copy ? "1" : "0";
    out += " freeze=";
    out += freeze ? "1" : "0";
    out += " interior_mut=";
    out += interior_mutability ? "1" : "0";
    out += " volatile=";
    out += volatile_field ? "1" : "0";
    out += " recursive=";
    out += recursive ? "1" : "0";
    out += " depth_capped=";
    out += depth_capped ? "1" : "0";
    out += " array=";
    out += is_array ? "1" : "0";
    out += " element=";
    out += std::to_string(element_type);
    out += " array_len=";
    out += std::to_string(array_length);
    out += " elem_size=";
    out += std::to_string(element_size);
    out += " elem_align=";
    out += std::to_string(element_alignment);
    out += " stride=";
    out += std::to_string(array_stride);
    out += " variant_tag=";
    out += has_variant_tag ? "1" : "0";
    out += " tag_type=";
    out += std::to_string(variant_tag_type);
    out += " tag_off=";
    out += std::to_string(variant_tag_offset);
    out += " tag_size=";
    out += std::to_string(variant_tag_size);
    out += " tag_align=";
    out += std::to_string(variant_tag_alignment);
    out += " variant_cases=";
    out += std::to_string(variant_case_count);
    out += " ";
    append_niche(out, niche);
    for (const MIRLayoutFieldFact& f : fields) {
        out += "\nfield[";
        out += std::to_string(f.index);
        out += "] name=";
        out += f.name;
        out += " type=";
        out += std::to_string(f.type);
        out += " kind=";
        out += std::to_string(f.kind);
        out += " flags=";
        out += std::to_string(f.flags);
        out += " off=";
        out += std::to_string(f.offset);
        out += " size=";
        out += std::to_string(f.size);
        out += " align=";
        out += std::to_string(f.alignment);
        out += " nat_align=";
        out += std::to_string(f.natural_alignment);
        out += " explicit_align=";
        out += std::to_string(f.explicit_alignment);
        out += " pad_before=";
        out += std::to_string(f.padding_before);
        out += " volatile=";
        out += f.volatile_field ? "1" : "0";
    }
    return out;
}

uint64_t MIRModuleLayoutFacts::content_hash() const {
    uint64_t h = hash_start();
    h = hash_u64(h, version);
    h = hash_u64(h, types.size());
    for (const MIRLayoutFacts& t : types) h = hash_u64(h, t.content_hash());
    return h;
}

std::string MIRModuleLayoutFacts::serialize() const {
    std::string out;
    out += "module-layout-facts v=";
    out += std::to_string(version);
    out += " types=";
    out += std::to_string(types.size());
    out += "\n";
    for (const MIRLayoutFacts& t : types) {
        out += t.serialize();
        out += "\n";
    }
    return out;
}

uint64_t MIRLayoutPlan::content_hash() const {
    uint64_t h = hash_start();
    h = hash_u64(h, version);
    h = hash_u64(h, type);
    h = hash_u64(h, payload_type);
    h = hash_u64(h, option_like ? 1u : 0u);
    h = hash_u64(h, declined ? 1u : 0u);
    h = hash_u64(h, complete ? 1u : 0u);
    h = hash_u64(h, size_known ? 1u : 0u);
    h = hash_u64(h, alignment_known ? 1u : 0u);
    h = hash_u64(h, tagged ? 1u : 0u);
    h = hash_u64(h, uses_niche ? 1u : 0u);
    h = hash_u64(h, static_cast<uint64_t>(niche_kind));
    h = hash_u64(h, niche_count);
    h = hash_u64(h, niche_value_known ? 1u : 0u);
    h = hash_u64(h, niche_value_bits);
    h = hash_u64(h, size);
    h = hash_u64(h, alignment);
    h = hash_u64(h, payload_offset);
    h = hash_u64(h, payload_size);
    h = hash_u64(h, payload_alignment);
    h = hash_u64(h, tag_offset);
    h = hash_u64(h, tag_size);
    h = hash_u64(h, tag_alignment);
    h = hash_u64(h, field_count);
    return h;
}

std::string MIRLayoutPlan::serialize() const {
    std::string out;
    out += "layout-plan v=";
    out += std::to_string(version);
    out += " type=";
    out += std::to_string(type);
    out += " payload=";
    out += std::to_string(payload_type);
    out += " option_like=";
    out += option_like ? "1" : "0";
    out += " declined=";
    out += declined ? "1" : "0";
    out += " complete=";
    out += complete ? "1" : "0";
    out += " size_known=";
    out += size_known ? "1" : "0";
    out += " alignment_known=";
    out += alignment_known ? "1" : "0";
    out += " tagged=";
    out += tagged ? "1" : "0";
    out += " uses_niche=";
    out += uses_niche ? "1" : "0";
    out += " niche=";
    out += mir_niche_kind_name(niche_kind);
    out += " niche_count=";
    out += std::to_string(niche_count);
    out += " niche_value_known=";
    out += niche_value_known ? "1" : "0";
    out += " niche_value=";
    out += std::to_string(niche_value_bits);
    out += " size=";
    out += std::to_string(size);
    out += " align=";
    out += std::to_string(alignment);
    out += " payload_off=";
    out += std::to_string(payload_offset);
    out += " payload_size=";
    out += std::to_string(payload_size);
    out += " payload_align=";
    out += std::to_string(payload_alignment);
    out += " tag_off=";
    out += std::to_string(tag_offset);
    out += " tag_size=";
    out += std::to_string(tag_size);
    out += " tag_align=";
    out += std::to_string(tag_alignment);
    out += " fields=";
    out += std::to_string(field_count);
    return out;
}

// ── facts/computation ───────────────────────────────────────────────────────

bool compute_layout_facts(const MIRModule& module, TypeId type,
                          MIRLayoutFacts& out,
                          const MIRLayoutAnalysisOptions* options) {
    out = MIRLayoutFacts{};
    out.version = MIR_LAYOUT_FACTS_VERSION;
    out.type = type;
    if (!valid_type(module.types, type)) return false;

    const MIRTypeTable& types = module.types;
    const MIRTypeRecord& r = types.get(type);
    out.type_name = types.name_of(type);
    out.kind = r.kind;
    out.flags = r.flags;
    out.int_kind = r.int_kind;
    out.is_signed = (r.flags & TF_SIGNED) != 0;
    out.packed = r.packed;
    out.transparent = r.transparent;
    out.explicit_alignment = r.explicit_alignment;
    out.repr = r.transparent
                   ? MIRLayoutReprKind::Transparent
                   : (r.packed ? MIRLayoutReprKind::Packed
                               : MIRLayoutReprKind::Default);
    out.copy = mir_type_is_copy(types, type);
    out.freeze = miri_type_is_freeze(types, type);

    const bool known_kind = r.kind != MIRTypeKind::Opaque;
    out.complete = known_kind;
    out.size_known = known_kind;
    out.alignment_known = known_kind;
    out.size = known_kind ? r.size : 0;
    out.alignment = known_kind ? r.alignment : 0;

    if (r.kind == MIRTypeKind::Struct || r.kind == MIRTypeKind::Union ||
        r.kind == MIRTypeKind::Variant) {
        out.field_count = r.data_count;
        out.fields.reserve(r.data_count);
        std::vector<std::pair<uint64_t, uint64_t>> intervals;
        intervals.reserve(r.data_count);
        uint64_t cursor = 0;
        for (uint32_t i = 0; i < r.data_count; ++i) {
            const MIRFieldInfo* f = types.field_of(type, i);
            if (!f) {
                out.complete = false;
                continue;
            }
            MIRLayoutFieldFact ff;
            ff.index = i;
            ff.type = f->type;
            ff.name = types.field_name_of(*f);
            ff.kind = f->kind;
            ff.flags = f->flags;
            ff.offset = f->offset;
            ff.explicit_alignment = f->align;
            ff.volatile_field = (f->flags & MFF_VOLATILE) != 0;
            if (!valid_type(types, f->type)) {
                out.complete = false;
            } else {
                const MIRTypeRecord& fr = types.get(f->type);
                if (fr.kind == MIRTypeKind::Opaque) out.complete = false;
                ff.size = fr.kind == MIRTypeKind::Opaque ? 0 : fr.size;
                uint32_t nat = fr.alignment ? fr.alignment : 1;
                ff.natural_alignment = nat;
                ff.alignment = r.packed ? 1 : (f->align > nat ? f->align : nat);
            }
            if (f->offset > cursor) {
                ff.padding_before = static_cast<uint32_t>(f->offset - cursor);
            }
            const uint64_t end = static_cast<uint64_t>(f->offset) + ff.size;
            if (end > cursor) cursor = end;
            if (ff.size > 0) {
                if (end > out.size) out.complete = false;
                intervals.push_back({f->offset, end});
            }
            if (r.kind == MIRTypeKind::Variant) {
                if (field_is_kind(*f, MIRFieldKind::VariantTag)) {
                    out.has_variant_tag = true;
                    out.variant_tag_type = f->type;
                    out.variant_tag_offset = f->offset;
                    out.variant_tag_size = ff.size;
                    out.variant_tag_alignment = ff.alignment;
                } else if (field_is_kind(*f, MIRFieldKind::VariantCase)) {
                    out.variant_case_count++;
                }
            }
            out.fields.push_back(std::move(ff));
        }
        if (out.size_known) {
            uint64_t covered = 0;
            if (!intervals.empty()) {
                std::sort(intervals.begin(), intervals.end(),
                          [](const std::pair<uint64_t, uint64_t>& a,
                             const std::pair<uint64_t, uint64_t>& b) {
                              if (a.first != b.first) return a.first < b.first;
                              return a.second < b.second;
                          });
                uint64_t s = intervals[0].first;
                uint64_t e = intervals[0].second;
                for (size_t i = 1; i < intervals.size(); ++i) {
                    if (intervals[i].first > e) {
                        covered += e - s;
                        s = intervals[i].first;
                        e = intervals[i].second;
                    } else if (intervals[i].second > e) {
                        e = intervals[i].second;
                    }
                }
                covered += e - s;
            }
            if (covered > out.size) {
                out.complete = false;
                out.padding_bytes = 0;
            } else {
                out.padding_bytes = static_cast<uint32_t>(out.size - covered);
            }
        }
    }

    if (r.kind == MIRTypeKind::Array) {
        out.is_array = true;
        out.element_type = r.element;
        out.array_length = r.data_count;
        if (!valid_type(types, r.element) ||
            types.get(r.element).kind == MIRTypeKind::Opaque) {
            out.complete = false;
        } else {
            const MIRTypeRecord& er = types.get(r.element);
            out.element_size = er.size;
            out.element_alignment = er.alignment ? er.alignment : 1;
            const uint64_t stride = align_up64(er.size, out.element_alignment);
            if (stride > UINT32_MAX) {
                out.complete = false;
            } else {
                out.array_stride = static_cast<uint32_t>(stride);
            }
            const uint64_t total = static_cast<uint64_t>(er.size) * r.data_count;
            if (total > UINT32_MAX ||
                (out.size_known && out.size != static_cast<uint32_t>(total))) {
                out.complete = false;
            }
            if (out.alignment_known && out.alignment != out.element_alignment) {
                // MIR always records the element alignment for a fixed array.
                out.complete = false;
            }
        }
    }

    MIRLayoutAnalysisOptions default_opts;
    const MIRLayoutAnalysisOptions& opts = options ? *options : default_opts;
    const uint32_t max_depth = clamp_depth(opts.max_depth);

    TypeId stack[kHardMaxDepth + 1];
    bool recursive_capped = false;
    bool volatile_found = false;
    out.recursive = scan_recursive_volatile(types, type, stack, 0, max_depth,
                                             recursive_capped, volatile_found);
    out.volatile_field = volatile_found;
    out.depth_capped = recursive_capped;

    bool im_capped = false;
    out.interior_mutability = scan_interior_mutability(types, type, stack, 0,
                                                       max_depth, im_capped);
    if (im_capped) out.depth_capped = true;

    bool niche_guard = false;
    compute_niche_impl(module, type, opts, stack, 0, max_depth, out.niche,
                       niche_guard);
    if (niche_guard) out.depth_capped = true;

    return out.complete;
}

void compute_module_layout_facts(const MIRModule& module,
                                 MIRModuleLayoutFacts& out,
                                 const MIRLayoutAnalysisOptions* options) {
    out = MIRModuleLayoutFacts{};
    out.version = MIR_LAYOUT_FACTS_VERSION;
    const uint32_t n = module.types.size();
    out.types.reserve(n);
    for (TypeId id = 0; id < n; ++id) {
        MIRLayoutFacts f;
        compute_layout_facts(module, id, f, options);
        out.types.push_back(std::move(f));
    }
}

// ── solver ──────────────────────────────────────────────────────────────────

bool solve_type_layout(const MIRModule& module, TypeId type,
                       const MIRLayoutSolverOptions& options,
                       MIRLayoutPlan& out) {
    out = MIRLayoutPlan{};
    out.version = MIR_LAYOUT_FACTS_VERSION;
    out.type = type;
    out.payload_type = type;
    out.option_like = false;

    MIRLayoutAnalysisOptions aopts;
    aopts.max_depth = options.max_depth;
    aopts.hints = options.hints;
    aopts.nonnull_wrappers = options.nonnull_wrappers;

    MIRLayoutFacts facts;
    const bool complete = compute_layout_facts(module, type, facts, &aopts);
    out.complete = complete;
    out.size_known = facts.size_known;
    out.alignment_known = facts.alignment_known;
    out.field_count = facts.field_count;
    if (!complete || !facts.size_known || !facts.alignment_known) {
        out.declined = true;
        return false;
    }
    out.declined = false;
    out.size = facts.size;
    out.alignment = facts.alignment;
    out.payload_offset = 0;
    out.payload_size = facts.size;
    out.payload_alignment = facts.alignment;
    out.tagged = false;
    out.uses_niche = false;
    return true;
}

bool solve_option_layout(const MIRModule& module, TypeId payload_type,
                         const MIRLayoutSolverOptions& options,
                         MIRLayoutPlan& out) {
    out = MIRLayoutPlan{};
    out.version = MIR_LAYOUT_FACTS_VERSION;
    out.type = payload_type;
    out.payload_type = payload_type;
    out.option_like = true;

    MIRLayoutAnalysisOptions aopts;
    aopts.max_depth = options.max_depth;
    aopts.hints = options.hints;
    aopts.nonnull_wrappers = options.nonnull_wrappers;

    MIRLayoutFacts facts;
    const bool complete =
        compute_layout_facts(module, payload_type, facts, &aopts);
    out.complete = complete;
    if (!complete || !facts.size_known || !facts.alignment_known) {
        out.declined = true;
        out.size_known = false;
        out.alignment_known = false;
        return false;
    }

    const uint32_t ps = facts.size;
    const uint32_t pa = facts.alignment ? facts.alignment : 1;
    out.payload_size = ps;
    out.payload_alignment = facts.alignment;
    out.field_count = 2;

    bool niche_ok = options.enable_niches && facts.has_niche();
    if (niche_ok && facts.niche.kind == MIRNicheKind::NonNullReference &&
        !options.enable_reference_nonnull_abi) {
        niche_ok = false;
    }
    if (niche_ok && ps == 0) niche_ok = false;

    if (niche_ok) {
        out.declined = false;
        out.complete = true;
        out.size_known = true;
        out.alignment_known = true;
        out.tagged = false;
        out.uses_niche = true;
        out.niche_kind = facts.niche.kind;
        out.niche_count = facts.niche.niche_count;
        out.niche_value_known = facts.niche.has_niche_value;
        out.niche_value_bits = facts.niche.niche_value_bits;
        out.size = ps;
        out.alignment = pa;
        out.payload_offset = 0;
        out.tag_offset = 0;
        out.tag_size = 0;
        out.tag_alignment = 0;
        return true;
    }

    // Current layout: variant { i32 tag; union { payload T; unit } }.
    constexpr uint32_t kTagSize = 4;
    constexpr uint32_t kTagAlign = 4;
    const uint64_t aligned_payload = align_up64(ps, pa);
    const uint64_t region_off = align_up64(kTagSize, pa);
    if (aligned_payload == UINT64_MAX || region_off == UINT64_MAX) {
        out.declined = true;
        out.complete = false;
        out.size_known = false;
        out.alignment_known = false;
        return false;
    }
    const uint64_t total = region_off + aligned_payload;
    if (total < region_off) {
        out.declined = true;
        out.complete = false;
        out.size_known = false;
        out.alignment_known = false;
        return false;
    }
    const uint32_t max_align = std::max(kTagAlign, pa);
    const uint64_t size64 = align_up64(total, max_align);
    if (size64 == UINT64_MAX || size64 > UINT32_MAX) {
        out.declined = true;
        out.complete = false;
        out.size_known = false;
        out.alignment_known = false;
        return false;
    }

    out.declined = false;
    out.complete = true;
    out.size_known = true;
    out.alignment_known = true;
    out.tagged = true;
    out.uses_niche = false;
    out.niche_kind = MIRNicheKind::None;
    out.niche_count = 0;
    out.niche_value_known = false;
    out.niche_value_bits = 0;
    out.size = static_cast<uint32_t>(size64);
    out.alignment = max_align;
    out.payload_offset = static_cast<uint32_t>(region_off);
    out.tag_offset = 0;
    out.tag_size = kTagSize;
    out.tag_alignment = kTagAlign;
    return true;
}

} // namespace mir
