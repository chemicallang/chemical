// Copyright (c) Chemical Language Foundation 2025.
//
// MIRRangeAnalysis — see MIRRangeAnalysis.h. AST-free, target-free transient
// interval + difference-constraint analysis. All arithmetic is wrapping-safe:
// endpoints are stored as canonical raw bits and signed math is performed with
// explicit overflow checks, never UB.

#include "MIRRangeAnalysis.h"
#include "MIRTraversal.h"

#include <algorithm>
#include <chrono>
#include <cstring>
#include <limits>
#include <numeric>
#include <string_view>

namespace mir {

namespace {

constexpr uint64_t kRawMask64 = ~uint64_t(0);

inline int64_t bits_to_i64(uint64_t bits) {
    int64_t v = 0;
    std::memcpy(&v, &bits, sizeof(v));
    return v;
}

inline uint64_t i64_to_bits(int64_t v) {
    uint64_t bits = 0;
    std::memcpy(&bits, &v, sizeof(bits));
    return bits;
}

inline uint64_t width_mask(uint8_t bits) {
    if (bits == 0) return 0;
    if (bits >= 64) return kRawMask64;
    return (uint64_t(1) << bits) - 1;
}

inline uint64_t normalize_raw(uint64_t raw, bool is_unsigned, uint8_t bits) {
    if (bits == 0) return raw;
    if (bits >= 64) return raw;
    const uint64_t mask = width_mask(bits);
    uint64_t v = raw & mask;
    if (!is_unsigned && (v & (uint64_t(1) << (bits - 1)))) v |= ~mask;
    return v;
}

inline uint64_t type_min_bits(bool is_unsigned, uint8_t bits) {
    if (bits == 0 || bits > 64) return 0;
    if (is_unsigned) return 0;
    if (bits == 64) return i64_to_bits(INT64_MIN);
    const int64_t v = -(int64_t(1) << (bits - 1));
    // sign-extend to 64 bits in the canonical representation
    return normalize_raw(i64_to_bits(v), false, bits);
}

inline uint64_t type_max_bits(bool is_unsigned, uint8_t bits) {
    if (bits == 0 || bits > 64) return 0;
    if (is_unsigned) return width_mask(bits);
    if (bits == 64) return i64_to_bits(INT64_MAX);
    const int64_t v = (int64_t(1) << (bits - 1)) - 1;
    return normalize_raw(i64_to_bits(v), false, bits);
}

inline int compare_endpoint(uint64_t a, uint64_t b, bool is_unsigned) {
    if (is_unsigned) return a < b ? -1 : (a > b ? 1 : 0);
    const int64_t sa = bits_to_i64(a);
    const int64_t sb = bits_to_i64(b);
    return sa < sb ? -1 : (sa > sb ? 1 : 0);
}

inline MIRIntRange make_signed_interval(int64_t lo, int64_t hi, uint8_t bits) {
    MIRIntRange r;
    r.kind = MIRIntRange::Kind::Interval;
    r.is_unsigned = false;
    r.bits = bits;
    r.lo_bits = normalize_raw(i64_to_bits(lo), false, bits);
    r.hi_bits = normalize_raw(i64_to_bits(hi), false, bits);
    return r;
}

inline MIRIntRange make_unsigned_interval(uint64_t lo, uint64_t hi, uint8_t bits) {
    MIRIntRange r;
    r.kind = MIRIntRange::Kind::Interval;
    r.is_unsigned = true;
    r.bits = bits;
    r.lo_bits = normalize_raw(lo, true, bits);
    r.hi_bits = normalize_raw(hi, true, bits);
    return r;
}

// ── checked 64-bit arithmetic (no UB) ──────────────────────────────────────

inline bool add_i64_checked(int64_t a, int64_t b, int64_t& out) {
    if ((b > 0 && a > INT64_MAX - b) || (b < 0 && a < INT64_MIN - b)) return false;
    out = a + b;
    return true;
}

inline bool sub_i64_checked(int64_t a, int64_t b, int64_t& out) {
    if ((b < 0 && a > INT64_MAX + b) || (b > 0 && a < INT64_MIN + b)) return false;
    out = a - b;
    return true;
}

inline bool add_u64_checked(uint64_t a, uint64_t b, uint64_t& out) {
    if (a > UINT64_MAX - b) return false;
    out = a + b;
    return true;
}

inline bool mul_u64_checked(uint64_t a, uint64_t b, uint64_t& out) {
    if (a != 0 && b > UINT64_MAX / a) return false;
    out = a * b;
    return true;
}

inline bool mul_i64_checked(int64_t a, int64_t b, int64_t& out) {
    if (a == 0 || b == 0) {
        out = 0;
        return true;
    }
    const bool neg = (a < 0) != (b < 0);
    const uint64_t ua = a < 0 ? (uint64_t(0) - static_cast<uint64_t>(a))
                              : static_cast<uint64_t>(a);
    const uint64_t ub = b < 0 ? (uint64_t(0) - static_cast<uint64_t>(b))
                              : static_cast<uint64_t>(b);
    uint64_t prod = 0;
    if (!mul_u64_checked(ua, ub, prod)) return false;
    if (neg) {
        if (prod > (uint64_t(1) << 63)) return false;
        if (prod == (uint64_t(1) << 63)) {
            out = INT64_MIN;
        } else {
            out = -static_cast<int64_t>(prod);
        }
        return true;
    }
    if (prod > static_cast<uint64_t>(INT64_MAX)) return false;
    out = static_cast<int64_t>(prod);
    return true;
}

inline bool trunc_div_i64_checked(int64_t a, int64_t b, int64_t& out) {
    if (b == 0) return false;
    if (a == INT64_MIN && b == -1) return false;
    out = a / b;
    return true;
}

inline int64_t sat_add(int64_t a, int64_t b) {
    if (a == INT64_MAX || b == INT64_MAX) return INT64_MAX;
    if (b > 0 && a > INT64_MAX - b) return INT64_MAX;
    if (b < 0 && a < INT64_MIN - b) return INT64_MIN;
    return a + b;
}

inline int64_t sat_add3(int64_t a, int64_t b, int64_t c) {
    return sat_add(sat_add(a, b), c);
}

inline uint32_t gcd_u32(uint32_t a, uint32_t b) {
    if (a == 0) return b;
    if (b == 0) return a;
    while (b) {
        const uint32_t t = a % b;
        a = b;
        b = t;
    }
    return a;
}

inline uint32_t lcm_u32(uint32_t a, uint32_t b) {
    if (a == 0) return b;
    if (b == 0) return a;
    const uint64_t g = gcd_u32(a, b);
    const uint64_t l = (static_cast<uint64_t>(a) / g) * static_cast<uint64_t>(b);
    return l > UINT32_MAX ? 0 : static_cast<uint32_t>(l);
}

bool is_power_of_two_u32(uint32_t v) {
    return v != 0 && (v & (v - 1)) == 0;
}

} // namespace

// ── MIRIntTypeInfo / MIRIntRange ───────────────────────────────────────────

bool miri_int_type_info(const MIRTypeTable& types, TypeId type, MIRIntTypeInfo& out) {
    out = {};
    if (type == MIR_INVALID_ID || type >= types.size()) return false;
    const MIRTypeRecord& rec = types.get(type);
    if (rec.kind == MIRTypeKind::Bool) {
        out.known = true;
        out.is_unsigned = true;
        out.bits = 1;
        out.is_bool = true;
        return true;
    }
    if (rec.kind != MIRTypeKind::Int) return false;
    uint32_t bits = 0;
    if (rec.size > 0 && rec.size <= 8) {
        bits = rec.size * 8u;
    } else {
        switch (rec.int_kind) {
            case IK_I8: case IK_U8: case IK_CHAR: case IK_UCHAR:
                bits = 8; break;
            case IK_I16: case IK_U16: case IK_SHORT: case IK_USHORT:
                bits = 16; break;
            case IK_I32: case IK_U32: case IK_INT: case IK_UINT:
                bits = 32; break;
            case IK_I64: case IK_U64: case IK_LONG: case IK_ULONG:
            case IK_LONGLONG: case IK_ULONGLONG:
                bits = 64; break;
            default:
                if (rec.element >= 1 && rec.element <= 64) bits = rec.element;
                break;
        }
    }
    if (bits == 0 || bits > 64) {
        // i128/u128 and unknown widths stay conservatively Top.
        out.bits = bits > 255 ? 0 : static_cast<uint8_t>(bits);
        return false;
    }
    out.known = true;
    out.is_unsigned = (rec.flags & TF_SIGNED) == 0;
    out.bits = static_cast<uint8_t>(bits);
    return true;
}

MIRIntRange MIRIntRange::top() {
    return MIRIntRange{};
}

MIRIntRange MIRIntRange::empty() {
    MIRIntRange r;
    r.kind = Kind::Empty;
    return r;
}

MIRIntRange MIRIntRange::full(bool is_unsigned, uint8_t bits) {
    if (bits == 0 || bits > 64) return top();
    MIRIntRange r;
    r.kind = Kind::Interval;
    r.is_unsigned = is_unsigned;
    r.bits = bits;
    r.lo_bits = type_min_bits(is_unsigned, bits);
    r.hi_bits = type_max_bits(is_unsigned, bits);
    return r;
}

MIRIntRange MIRIntRange::constant_raw(uint64_t raw_bits, bool is_unsigned, uint8_t bits) {
    if (bits == 0 || bits > 64) return top();
    MIRIntRange r;
    r.kind = Kind::Interval;
    r.is_unsigned = is_unsigned;
    r.bits = bits;
    const uint64_t raw = normalize_raw(raw_bits, is_unsigned, bits);
    r.lo_bits = raw;
    r.hi_bits = raw;
    return r;
}

MIRIntRange MIRIntRange::constant_u64(uint64_t value, bool is_unsigned, uint8_t bits) {
    if (bits == 0 || bits > 64) return top();
    if (is_unsigned) return constant_raw(value, true, bits);
    if (value > static_cast<uint64_t>(INT64_MAX)) return top();
    return constant_raw(i64_to_bits(static_cast<int64_t>(value)), false, bits);
}

MIRIntRange MIRIntRange::constant_i64(int64_t value, bool is_unsigned, uint8_t bits) {
    if (bits == 0 || bits > 64) return top();
    if (is_unsigned) {
        if (value < 0) return top();
        return constant_raw(static_cast<uint64_t>(value), true, bits);
    }
    return constant_raw(i64_to_bits(value), false, bits);
}

bool MIRIntRange::is_full() const {
    if (kind != Kind::Interval || bits == 0 || bits > 64) return false;
    return lo_bits == type_min_bits(is_unsigned, bits) &&
           hi_bits == type_max_bits(is_unsigned, bits);
}

bool MIRIntRange::is_constant() const {
    return kind == Kind::Interval && lo_bits == hi_bits;
}

bool MIRIntRange::constant_u64(uint64_t& out) const {
    if (!is_constant()) return false;
    if (is_unsigned) {
        out = lo_bits;
    } else {
        const int64_t sv = bits_to_i64(lo_bits);
        if (sv < 0) return false;
        out = static_cast<uint64_t>(sv);
    }
    return true;
}

bool MIRIntRange::constant_i64(int64_t& out) const {
    if (!is_constant()) return false;
    if (is_unsigned) {
        if (lo_bits > static_cast<uint64_t>(INT64_MAX)) return false;
        out = static_cast<int64_t>(lo_bits);
    } else {
        out = bits_to_i64(lo_bits);
    }
    return true;
}

bool MIRIntRange::contains_zero() const {
    if (kind == Kind::Empty) return false;
    if (kind == Kind::Top) return true;
    if (is_unsigned) return lo_bits == 0;
    return bits_to_i64(lo_bits) <= 0 && bits_to_i64(hi_bits) >= 0;
}

bool MIRIntRange::contains_unsigned(uint64_t v) const {
    if (kind == Kind::Empty) return false;
    if (kind == Kind::Top) return true;
    if (!is_unsigned) {
        if (v > static_cast<uint64_t>(INT64_MAX)) return false;
        return contains_signed(static_cast<int64_t>(v));
    }
    return v >= lo_bits && v <= hi_bits;
}

bool MIRIntRange::contains_signed(int64_t v) const {
    if (kind == Kind::Empty) return false;
    if (kind == Kind::Top) return true;
    if (is_unsigned) {
        if (v < 0) return false;
        return contains_unsigned(static_cast<uint64_t>(v));
    }
    return v >= bits_to_i64(lo_bits) && v <= bits_to_i64(hi_bits);
}

bool MIRIntRange::operator==(const MIRIntRange& other) const {
    return kind == other.kind && is_unsigned == other.is_unsigned &&
           bits == other.bits && lo_bits == other.lo_bits && hi_bits == other.hi_bits;
}

MIRIntRange miri_range_join(const MIRIntRange& a, const MIRIntRange& b) {
    if (a.kind == MIRIntRange::Kind::Empty) return b;
    if (b.kind == MIRIntRange::Kind::Empty) return a;
    if (a.kind == MIRIntRange::Kind::Top || b.kind == MIRIntRange::Kind::Top) {
        return MIRIntRange::top();
    }
    if (a.is_unsigned != b.is_unsigned || a.bits != b.bits) return MIRIntRange::top();
    MIRIntRange r;
    r.kind = MIRIntRange::Kind::Interval;
    r.is_unsigned = a.is_unsigned;
    r.bits = a.bits;
    r.lo_bits = compare_endpoint(a.lo_bits, b.lo_bits, a.is_unsigned) <= 0 ? a.lo_bits : b.lo_bits;
    r.hi_bits = compare_endpoint(a.hi_bits, b.hi_bits, a.is_unsigned) >= 0 ? a.hi_bits : b.hi_bits;
    return r;
}

MIRIntRange miri_range_intersect(const MIRIntRange& a, const MIRIntRange& b) {
    if (a.kind == MIRIntRange::Kind::Empty || b.kind == MIRIntRange::Kind::Empty) {
        return MIRIntRange::empty();
    }
    if (a.kind == MIRIntRange::Kind::Top) {
        // A Top without metadata cannot narrow the typed side; preserve type info.
        return b;
    }
    if (b.kind == MIRIntRange::Kind::Top) return a;
    if (a.is_unsigned != b.is_unsigned || a.bits != b.bits) return MIRIntRange::top();
    const uint64_t lo =
        compare_endpoint(a.lo_bits, b.lo_bits, a.is_unsigned) >= 0 ? a.lo_bits : b.lo_bits;
    const uint64_t hi =
        compare_endpoint(a.hi_bits, b.hi_bits, a.is_unsigned) <= 0 ? a.hi_bits : b.hi_bits;
    if (compare_endpoint(lo, hi, a.is_unsigned) > 0) return MIRIntRange::empty();
    MIRIntRange r;
    r.kind = MIRIntRange::Kind::Interval;
    r.is_unsigned = a.is_unsigned;
    r.bits = a.bits;
    r.lo_bits = lo;
    r.hi_bits = hi;
    return r;
}

// ── arithmetic proof helpers ───────────────────────────────────────────────

bool miri_add_would_not_overflow(const MIRIntRange& a, const MIRIntRange& b,
                                 const MIRIntTypeInfo& t) {
    if (!t.known || t.bits == 0 || t.bits > 64) return false;
    if (a.kind != MIRIntRange::Kind::Interval || b.kind != MIRIntRange::Kind::Interval) return false;
    if (a.is_unsigned != t.is_unsigned || b.is_unsigned != t.is_unsigned) return false;
    if (a.is_unsigned) {
        uint64_t l = 0, h = 0;
        if (!add_u64_checked(a.lo_bits, b.lo_bits, l)) return false;
        if (!add_u64_checked(a.hi_bits, b.hi_bits, h)) return false;
        return l <= type_max_bits(true, t.bits) && h <= type_max_bits(true, t.bits);
    }
    int64_t l = 0, h = 0;
    if (!add_i64_checked(bits_to_i64(a.lo_bits), bits_to_i64(b.lo_bits), l)) return false;
    if (!add_i64_checked(bits_to_i64(a.hi_bits), bits_to_i64(b.hi_bits), h)) return false;
    const int64_t tmin = bits_to_i64(type_min_bits(false, t.bits));
    const int64_t tmax = bits_to_i64(type_max_bits(false, t.bits));
    return l >= tmin && h <= tmax;
}

bool miri_sub_would_not_overflow(const MIRIntRange& a, const MIRIntRange& b,
                                 const MIRIntTypeInfo& t) {
    if (!t.known || t.bits == 0 || t.bits > 64) return false;
    if (a.kind != MIRIntRange::Kind::Interval || b.kind != MIRIntRange::Kind::Interval) return false;
    if (a.is_unsigned != t.is_unsigned || b.is_unsigned != t.is_unsigned) return false;
    if (a.is_unsigned) {
        if (a.lo_bits < b.hi_bits) return false;
        const uint64_t h = a.hi_bits - b.lo_bits;
        return h <= type_max_bits(true, t.bits);
    }
    int64_t l = 0, h = 0;
    if (!sub_i64_checked(bits_to_i64(a.lo_bits), bits_to_i64(b.hi_bits), l)) return false;
    if (!sub_i64_checked(bits_to_i64(a.hi_bits), bits_to_i64(b.lo_bits), h)) return false;
    const int64_t tmin = bits_to_i64(type_min_bits(false, t.bits));
    const int64_t tmax = bits_to_i64(type_max_bits(false, t.bits));
    return l >= tmin && h <= tmax;
}

bool miri_mul_would_not_overflow(const MIRIntRange& a, const MIRIntRange& b,
                                 const MIRIntTypeInfo& t) {
    if (!t.known || t.bits == 0 || t.bits > 64) return false;
    if (a.kind != MIRIntRange::Kind::Interval || b.kind != MIRIntRange::Kind::Interval) return false;
    if (a.is_unsigned != t.is_unsigned || b.is_unsigned != t.is_unsigned) return false;
    if (a.is_unsigned) {
        const uint64_t av[2] = {a.lo_bits, a.hi_bits};
        const uint64_t bv[2] = {b.lo_bits, b.hi_bits};
        uint64_t lo = 0, hi = 0;
        bool first = true;
        for (uint64_t x : av) {
            for (uint64_t y : bv) {
                uint64_t p = 0;
                if (!mul_u64_checked(x, y, p)) return false;
                if (first) {
                    lo = hi = p;
                    first = false;
                } else {
                    lo = std::min(lo, p);
                    hi = std::max(hi, p);
                }
            }
        }
        return hi <= type_max_bits(true, t.bits);
    }
    const int64_t av[2] = {bits_to_i64(a.lo_bits), bits_to_i64(a.hi_bits)};
    const int64_t bv[2] = {bits_to_i64(b.lo_bits), bits_to_i64(b.hi_bits)};
    int64_t lo = 0, hi = 0;
    bool first = true;
    for (int64_t x : av) {
        for (int64_t y : bv) {
            int64_t p = 0;
            if (!mul_i64_checked(x, y, p)) return false;
            if (first) {
                lo = hi = p;
                first = false;
            } else {
                lo = std::min(lo, p);
                hi = std::max(hi, p);
            }
        }
    }
    const int64_t tmin = bits_to_i64(type_min_bits(false, t.bits));
    const int64_t tmax = bits_to_i64(type_max_bits(false, t.bits));
    return lo >= tmin && hi <= tmax;
}

bool miri_neg_would_not_overflow(const MIRIntRange& a, const MIRIntTypeInfo& t) {
    if (!t.known || t.bits == 0 || t.bits > 64) return false;
    if (a.kind != MIRIntRange::Kind::Interval) return false;
    if (a.is_unsigned != t.is_unsigned) return false;
    if (a.is_unsigned) return a.lo_bits == 0 && a.hi_bits == 0;
    const int64_t lo = bits_to_i64(a.lo_bits);
    const int64_t hi = bits_to_i64(a.hi_bits);
    const int64_t tmin = bits_to_i64(type_min_bits(false, t.bits));
    if (lo == tmin) return false;
    int64_t neg_lo = 0, neg_hi = 0;
    if (!sub_i64_checked(0, hi, neg_lo)) return false;
    if (!sub_i64_checked(0, lo, neg_hi)) return false;
    const int64_t tmax = bits_to_i64(type_max_bits(false, t.bits));
    return neg_lo >= tmin && neg_hi <= tmax;
}

bool miri_division_safe(const MIRIntRange& numerator, const MIRIntRange& divisor,
                        const MIRIntTypeInfo& t) {
    if (!t.known || t.bits == 0 || t.bits > 64) return false;
    if (divisor.kind != MIRIntRange::Kind::Interval || divisor.contains_zero()) return false;
    if (divisor.is_unsigned != t.is_unsigned || numerator.is_unsigned != t.is_unsigned) return false;
    if (!t.is_unsigned) {
        const int64_t tmin = bits_to_i64(type_min_bits(false, t.bits));
        const int64_t dlo = bits_to_i64(divisor.lo_bits);
        const int64_t dhi = bits_to_i64(divisor.hi_bits);
        const bool could_m1 = dlo <= -1 && dhi >= -1;
        const bool could_min = numerator.kind == MIRIntRange::Kind::Interval
                                   ? numerator.contains_signed(tmin)
                                   : true;
        if (could_min && could_m1) return false;
    }
    return true;
}

bool miri_shift_amount_safe(const MIRIntRange& amount, const MIRIntTypeInfo& target) {
    if (!target.known || target.bits == 0 || target.bits > 64) return false;
    if (amount.kind != MIRIntRange::Kind::Interval) return false;
    if (amount.is_unsigned) {
        return amount.lo_bits <= amount.hi_bits && amount.hi_bits < target.bits;
    }
    const int64_t lo = bits_to_i64(amount.lo_bits);
    const int64_t hi = bits_to_i64(amount.hi_bits);
    return lo >= 0 && hi >= 0 && hi < static_cast<int64_t>(target.bits);
}

// ── shuffled/typed helpers ─────────────────────────────────────────────────

MIRValueFact MIRValueFact::unknown() {
    return MIRValueFact{};
}

bool MIRValueFact::operator==(const MIRValueFact& other) const {
    return range == other.range && nonzero == other.nonzero &&
           nonnull == other.nonnull && is_null == other.is_null &&
           alignment == other.alignment && known_constant == other.known_constant;
}

// ── MIRDiffState ────────────────────────────────────────────────────────────

MIRDiffState::MIRDiffState() {
    reset();
}

void MIRDiffState::reset() {
    nodes.assign(1, Zero);
    bounds.assign(1, 0);
}

uint32_t MIRDiffState::node_count() const {
    return static_cast<uint32_t>(nodes.size());
}

int MIRDiffState::find_node(ValueId v) const {
    const auto it = std::lower_bound(nodes.begin(), nodes.end(), v);
    if (it == nodes.end() || *it != v) return -1;
    return static_cast<int>(it - nodes.begin());
}

int64_t MIRDiffState::bound_at(int row, int col) const {
    const uint32_t n = node_count();
    if (row < 0 || col < 0 || row >= static_cast<int>(n) || col >= static_cast<int>(n)) {
        return Inf;
    }
    return bounds[static_cast<size_t>(row) * n + static_cast<size_t>(col)];
}

int64_t MIRDiffState::bound(ValueId a, ValueId b) const {
    const int ia = find_node(a);
    const int ib = find_node(b);
    if (ia < 0 || ib < 0) {
        // x - x <= 0 is always true even without a node.
        if (a == b) return 0;
        return Inf;
    }
    return bound_at(ia, ib);
}

bool MIRDiffState::proves_constraint(ValueId a, ValueId b, int64_t c) const {
    if (c == Inf) return true;
    if (a == b) return c >= 0;
    const int ia = find_node(a);
    const int ib = find_node(b);
    if (ia < 0 || ib < 0) return false;
    return bound_at(ia, ib) <= c;
}

bool MIRDiffState::ensure_node(ValueId v, uint32_t max_value_nodes) {
    if (find_node(v) >= 0) return true;
    const uint32_t value_nodes = node_count() - 1; // excluding Zero
    if (value_nodes >= max_value_nodes) return false;
    const auto pos = std::lower_bound(nodes.begin(), nodes.end(), v);
    const uint32_t idx = static_cast<uint32_t>(pos - nodes.begin());
    const uint32_t old_n = node_count();
    const uint32_t new_n = old_n + 1;
    std::vector<int64_t> nb(static_cast<size_t>(new_n) * new_n, Inf);
    auto map_idx = [idx](uint32_t i) { return i < idx ? i : i + 1; };
    for (uint32_t i = 0; i < new_n; ++i) nb[static_cast<size_t>(i) * new_n + i] = 0;
    for (uint32_t i = 0; i < old_n; ++i) {
        const uint32_t ni = map_idx(i);
        for (uint32_t j = 0; j < old_n; ++j) {
            const int64_t val = bounds[static_cast<size_t>(i) * old_n + j];
            if (val == Inf) continue;
            const uint32_t nj = map_idx(j);
            nb[static_cast<size_t>(ni) * new_n + nj] = val;
        }
    }
    nodes.insert(nodes.begin() + idx, v);
    bounds.swap(nb);
    return true;
}

bool MIRDiffState::close() {
    const uint32_t n = node_count();
    for (uint32_t k = 0; k < n; ++k) {
        for (uint32_t i = 0; i < n; ++i) {
            const int64_t ik = bounds[static_cast<size_t>(i) * n + k];
            if (ik == Inf) continue;
            for (uint32_t j = 0; j < n; ++j) {
                const int64_t kj = bounds[static_cast<size_t>(k) * n + j];
                if (kj == Inf) continue;
                const int64_t cand = sat_add(ik, kj);
                int64_t& cur = bounds[static_cast<size_t>(i) * n + j];
                if (cand < cur) cur = cand;
            }
        }
    }
    for (uint32_t i = 0; i < n; ++i) {
        if (bounds[static_cast<size_t>(i) * n + i] < 0) return false;
    }
    return true;
}

bool MIRDiffState::add_constraint(ValueId a, ValueId b, int64_t c) {
    if (c == Inf) return true;
    const int ia = find_node(a);
    const int ib = find_node(b);
    if (ia < 0 || ib < 0) return true; // node cap: silently drop (less precise, sound)
    const uint32_t n = node_count();
    const size_t idx = static_cast<size_t>(ia) * n + static_cast<size_t>(ib);
    if (bounds[idx] <= c) return true;
    const std::vector<int64_t> old = bounds;
    std::vector<int64_t> next = old;
    for (uint32_t x = 0; x < n; ++x) {
        const int64_t xa = old[static_cast<size_t>(x) * n + static_cast<size_t>(ia)];
        if (xa == Inf) continue;
        for (uint32_t y = 0; y < n; ++y) {
            const int64_t by = old[static_cast<size_t>(ib) * n + static_cast<size_t>(y)];
            if (by == Inf) continue;
            const int64_t cand = sat_add3(xa, c, by);
            int64_t& cur = next[static_cast<size_t>(x) * n + static_cast<size_t>(y)];
            if (cand < cur) cur = cand;
        }
    }
    // The new edge itself must be present even when ia/ib are the same or the
    // closure loop skipped it due to Inf on a path.
    if (c < next[idx]) next[idx] = c;
    for (uint32_t i = 0; i < n; ++i) {
        if (next[static_cast<size_t>(i) * n + i] < 0) return false;
    }
    bounds.swap(next);
    return true;
}

bool MIRDiffState::operator==(const MIRDiffState& other) const {
    return nodes == other.nodes && bounds == other.bounds;
}

// ── MIRRangeState ───────────────────────────────────────────────────────────

MIRRangeState::MIRRangeState() = default;

const MIRValueFact* MIRRangeState::find_value(ValueId v) const {
    const auto it = std::lower_bound(
        values.begin(), values.end(), v,
        [](const std::pair<ValueId, MIRValueFact>& e, ValueId key) { return e.first < key; });
    if (it == values.end() || it->first != v) return nullptr;
    return &it->second;
}

const MIRPlaceFact* MIRRangeState::find_place(PlaceId p) const {
    const auto it = std::lower_bound(
        places.begin(), places.end(), p,
        [](const std::pair<PlaceId, MIRPlaceFact>& e, PlaceId key) { return e.first < key; });
    if (it == places.end() || it->first != p) return nullptr;
    return &it->second;
}

bool MIRRangeState::diff_proves(ValueId a, ValueId b, int64_t c) const {
    return diff.proves_constraint(a, b, c);
}

bool MIRRangeState::operator==(const MIRRangeState& other) const {
    return infeasible == other.infeasible && values == other.values &&
           places == other.places && diff == other.diff;
}

// ── analysis context ────────────────────────────────────────────────────────

namespace {

struct RangeCtx {
    const MIRModule& module;
    const MIRFunction& function;
    const MIRRangeAnalysisOptions& opt;
    mutable MIRRangeAnalysisStats stats;

    RangeCtx(const MIRModule& m, const MIRFunction& f,
             const MIRRangeAnalysisOptions& o)
        : module(m), function(f), opt(o) {}

    TypeId value_type(ValueId v) const {
        return v < function.values.size() ? function.values[v].type : MIR_INVALID_ID;
    }

    TypeId place_type(PlaceId p) const {
        return p < function.places.size() ? function.places[p].type : MIR_INVALID_ID;
    }

    bool int_info(TypeId t, MIRIntTypeInfo& info) const {
        return miri_int_type_info(module.types, t, info);
    }

    MIRValueFact default_fact_for_type(TypeId t) const {
        MIRValueFact fact;
        MIRIntTypeInfo info;
        if (int_info(t, info)) {
            fact.range = MIRIntRange::full(info.is_unsigned, info.bits);
            fact.known_constant = false;
            return fact;
        }
        return fact;
    }

    MIRValueFact fact_for_param(TypeId t) const {
        MIRValueFact fact = default_fact_for_type(t);
        if (t != MIR_INVALID_ID && t < module.types.size()) {
            const MIRTypeRecord& rec = module.types.get(t);
            if (rec.kind == MIRTypeKind::Reference) {
                // A reference/borrow is non-null by its type contract.
                fact.nonnull = true;
                fact.nonzero = true;
            }
        }
        return fact;
    }

    MIRValueFact fact_for_value_at(const MIRRangeState& st, ValueId v) const {
        if (const MIRValueFact* f = st.find_value(v)) return *f;
        return default_fact_for_type(value_type(v));
    }

    MIRValueFact fact_for_place(const MIRRangeState& st, PlaceId p) const {
        if (const MIRPlaceFact* pf = st.find_place(p)) {
            if (pf->source_value != MIR_INVALID_ID) {
                if (const MIRValueFact* sf = st.find_value(pf->source_value)) return *sf;
            }
            return pf->fact;
        }
        return default_fact_for_type(place_type(p));
    }

    void set_value(MIRRangeState& st, ValueId v, const MIRValueFact& fact) const {
        auto it = std::lower_bound(
            st.values.begin(), st.values.end(), v,
            [](const std::pair<ValueId, MIRValueFact>& e, ValueId key) {
                return e.first < key;
            });
        if (it != st.values.end() && it->first == v) {
            it->second = fact;
        } else {
            st.values.insert(it, {v, fact});
        }
    }

    void erase_value(MIRRangeState& st, ValueId v) const {
        auto it = std::lower_bound(
            st.values.begin(), st.values.end(), v,
            [](const std::pair<ValueId, MIRValueFact>& e, ValueId key) {
                return e.first < key;
            });
        if (it != st.values.end() && it->first == v) st.values.erase(it);
    }

    void set_place(MIRRangeState& st, PlaceId p, const MIRValueFact& fact,
                   ValueId source) const {
        auto it = std::lower_bound(
            st.places.begin(), st.places.end(), p,
            [](const std::pair<PlaceId, MIRPlaceFact>& e, PlaceId key) {
                return e.first < key;
            });
        MIRPlaceFact pf;
        pf.fact = fact;
        pf.source_value = source;
        if (it != st.places.end() && it->first == p) {
            it->second = pf;
        } else {
            st.places.insert(it, {p, pf});
        }
    }

    void erase_place(MIRRangeState& st, PlaceId p) const {
        auto it = std::lower_bound(
            st.places.begin(), st.places.end(), p,
            [](const std::pair<PlaceId, MIRPlaceFact>& e, PlaceId key) {
                return e.first < key;
            });
        if (it != st.places.end() && it->first == p) st.places.erase(it);
    }

    bool sync_places_from_values(MIRRangeState& st) const {
        for (auto& entry : st.places) {
            MIRPlaceFact& pf = entry.second;
            if (pf.source_value == MIR_INVALID_ID) continue;
            if (const MIRValueFact* vf = st.find_value(pf.source_value)) {
                pf.fact = *vf;
            }
        }
        return true;
    }

    bool add_range_edges(MIRRangeState& st, ValueId v) const {
        const int idx = st.diff.find_node(v);
        if (idx < 0) return true;
        const MIRValueFact* vf = st.find_value(v);
        if (!vf) return true;
        MIRIntTypeInfo info;
        if (!int_info(value_type(v), info)) return true;
        const MIRIntRange& r = vf->range;
        if (r.kind != MIRIntRange::Kind::Interval) return true;
        if (r.is_unsigned != info.is_unsigned || r.bits != info.bits) return true;
        int64_t upper = 0;
        bool have_upper = false;
        int64_t lower_neg = 0;
        bool have_lower = false;
        if (info.is_unsigned) {
            if (r.hi_bits <= static_cast<uint64_t>(INT64_MAX)) {
                upper = static_cast<int64_t>(r.hi_bits);
                have_upper = true;
            }
            if (r.lo_bits <= static_cast<uint64_t>(INT64_MAX)) {
                lower_neg = -static_cast<int64_t>(r.lo_bits);
                have_lower = true;
            }
        } else {
            upper = bits_to_i64(r.hi_bits);
            have_upper = true;
            const int64_t lo = bits_to_i64(r.lo_bits);
            if (lo > INT64_MIN) {
                lower_neg = -lo;
                have_lower = true;
            }
        }
        if (have_upper) {
            if (!st.diff.add_constraint(v, MIRDiffState::Zero, upper)) return false;
        }
        if (have_lower) {
            if (!st.diff.add_constraint(MIRDiffState::Zero, v, lower_neg)) return false;
        }
        return true;
    }

    bool sync_diff_to_values(MIRRangeState& st) const {
        // Snapshot node list: we never add nodes here.
        const std::vector<ValueId> nodes = st.diff.nodes;
        for (ValueId v : nodes) {
            if (v == MIRDiffState::Zero || v >= function.values.size()) continue;
            MIRIntTypeInfo info;
            if (!int_info(value_type(v), info)) continue;
            const int idx = st.diff.find_node(v);
            if (idx < 0) continue;
            const int zidx = st.diff.find_node(MIRDiffState::Zero);
            if (zidx < 0) continue;
            const int64_t upper = st.diff.bound_at(idx, zidx);
            const int64_t neg_lower = st.diff.bound_at(zidx, idx);
            MIRValueFact fact = fact_for_value_at(st, v);
            bool changed = false;
            MIRIntRange r = fact.range;
            if (r.kind == MIRIntRange::Kind::Interval) {
                if (r.is_unsigned != info.is_unsigned || r.bits != info.bits) {
                    r = MIRIntRange::full(info.is_unsigned, info.bits);
                    changed = true;
                }
                if (upper != INT64_MAX) {
                    if (info.is_unsigned) {
                        if (upper < 0) {
                            st.infeasible = true;
                            return false;
                        }
                        const uint64_t ub = static_cast<uint64_t>(upper);
                        if (ub < r.hi_bits) {
                            r.hi_bits = ub;
                            changed = true;
                        }
                    } else {
                        const int64_t sb = upper;
                        if (sb < bits_to_i64(r.hi_bits)) {
                            r.hi_bits = i64_to_bits(sb);
                            changed = true;
                        }
                    }
                }
                if (neg_lower != INT64_MAX) {
                    if (info.is_unsigned) {
                        if (neg_lower < 0) {
                            uint64_t lb = 0;
                            if (neg_lower == INT64_MIN) {
                                lb = uint64_t(1) << 63;
                            } else {
                                lb = static_cast<uint64_t>(-neg_lower);
                            }
                            if (lb > r.lo_bits) {
                                r.lo_bits = lb;
                                changed = true;
                            }
                        }
                    } else {
                        if (neg_lower == INT64_MIN) {
                            // v >= 2^63 cannot hold for signed 64-bit values.
                            st.infeasible = true;
                            return false;
                        }
                        const int64_t lb = -neg_lower;
                        if (lb > bits_to_i64(r.lo_bits)) {
                            r.lo_bits = i64_to_bits(lb);
                            changed = true;
                        }
                    }
                }
                if (changed) {
                    if (compare_endpoint(r.lo_bits, r.hi_bits, r.is_unsigned) > 0) {
                        st.infeasible = true;
                        return false;
                    }
                    fact.range = r;
                    fact.known_constant = r.is_constant();
                    if (!r.contains_zero()) fact.nonzero = true;
                    if (r.is_constant() && r.contains_zero()) fact.nonzero = false;
                    set_value(st, v, fact);
                }
            }
        }
        sync_places_from_values(st);
        return true;
    }

    bool stabilize(MIRRangeState& st) const {
        if (st.infeasible) return false;
        const std::vector<ValueId> nodes = st.diff.nodes;
        for (ValueId v : nodes) {
            if (v == MIRDiffState::Zero) continue;
            if (!add_range_edges(st, v)) {
                st.infeasible = true;
                return false;
            }
        }
        if (!sync_diff_to_values(st)) return false;
        sync_places_from_values(st);
        return true;
    }

    bool ensure_diff_node(MIRRangeState& st, ValueId v) const {
        if (v == MIRDiffState::Zero) return true;
        if (st.diff.find_node(v) >= 0) return true;
        if (!st.diff.ensure_node(v, opt.max_diff_nodes)) {
            ++stats.diff_node_cap_hits;
            return false;
        }
        return true;
    }

    bool add_constraint_ensure(MIRRangeState& st, ValueId a, ValueId b, int64_t c,
                               bool mark_infeasible) const {
        const bool ha = ensure_diff_node(st, a);
        const bool hb = ensure_diff_node(st, b);
        if (!ha || !hb) return true; // capped: drop constraint, sound
        if (!st.diff.add_constraint(a, b, c)) {
            if (mark_infeasible) st.infeasible = true;
            return false;
        }
        return true;
    }

    bool relation_node_pair(const MIRRangeState& st, ValueId a, ValueId b) const {
        return st.diff.find_node(a) >= 0 && st.diff.find_node(b) >= 0;
    }

    MIRIntRange widen_range(const MIRIntRange& old_r, const MIRIntRange& joined) const {
        if (old_r.kind != MIRIntRange::Kind::Interval ||
            joined.kind != MIRIntRange::Kind::Interval) {
            return joined;
        }
        if (old_r.is_unsigned != joined.is_unsigned || old_r.bits != joined.bits) {
            return joined;
        }
        MIRIntRange r = joined;
        if (compare_endpoint(joined.lo_bits, old_r.lo_bits, old_r.is_unsigned) < 0) {
            r.lo_bits = type_min_bits(old_r.is_unsigned, old_r.bits);
        }
        if (compare_endpoint(joined.hi_bits, old_r.hi_bits, old_r.is_unsigned) > 0) {
            r.hi_bits = type_max_bits(old_r.is_unsigned, old_r.bits);
        }
        if (compare_endpoint(r.lo_bits, r.hi_bits, r.is_unsigned) > 0) {
            return MIRIntRange::full(old_r.is_unsigned, old_r.bits);
        }
        return r;
    }

    MIRValueFact join_fact(const MIRValueFact& a, const MIRValueFact& b) const {
        MIRValueFact f;
        f.range = miri_range_join(a.range, b.range);
        if (f.range.kind == MIRIntRange::Kind::Empty) f.range = MIRIntRange::top();
        f.nonzero = a.nonzero && b.nonzero;
        f.nonnull = a.nonnull && b.nonnull;
        f.is_null = a.is_null && b.is_null;
        f.alignment = (a.alignment != 0 && b.alignment != 0)
                          ? gcd_u32(a.alignment, b.alignment)
                          : 0;
        f.known_constant = f.range.is_constant() || f.is_null;
        return f;
    }

    MIRValueFact widen_fact(const MIRValueFact& old_f, const MIRValueFact& joined) const {
        MIRValueFact f = joined;
        f.range = widen_range(old_f.range, joined.range);
        f.known_constant = f.range.is_constant() || f.is_null;
        if (old_f.alignment != joined.alignment) f.alignment = 0;
        return f;
    }

    MIRRangeState top_state() const {
        MIRRangeState s;
        s.diff.reset();
        return s;
    }

    MIRRangeState join_states(const MIRRangeState& a, const MIRRangeState& b) const {
        if (a.infeasible) return b;
        if (b.infeasible) return a;
        MIRRangeState out;
        // Intersect key sets: a fact missing on one path means unknown there.
        size_t ia = 0, ib = 0;
        while (ia < a.values.size() && ib < b.values.size()) {
            if (a.values[ia].first < b.values[ib].first) {
                ++ia;
            } else if (a.values[ia].first > b.values[ib].first) {
                ++ib;
            } else {
                out.values.emplace_back(a.values[ia].first,
                                        join_fact(a.values[ia].second, b.values[ib].second));
                ++ia;
                ++ib;
            }
        }
        ia = 0;
        ib = 0;
        while (ia < a.places.size() && ib < b.places.size()) {
            if (a.places[ia].first < b.places[ib].first) {
                ++ia;
            } else if (a.places[ia].first > b.places[ib].first) {
                ++ib;
            } else {
                MIRPlaceFact pf;
                pf.fact = join_fact(a.places[ia].second.fact, b.places[ib].second.fact);
                pf.source_value =
                    (a.places[ia].second.source_value == b.places[ib].second.source_value)
                        ? a.places[ia].second.source_value
                        : MIR_INVALID_ID;
                out.places.emplace_back(a.places[ia].first, pf);
                ++ia;
                ++ib;
            }
        }
        // Diff constraints: common nodes, weaker (max) bound per pair.
        const size_t na = a.diff.nodes.size();
        for (size_t x = 0; x < na; ++x) {
            const ValueId v = a.diff.nodes[x];
            const int jb = b.diff.find_node(v);
            if (jb < 0) continue;
            out.diff.nodes.push_back(v);
        }
        if (out.diff.nodes.empty() || out.diff.nodes.back() != MIRDiffState::Zero) {
            // Zero is present in both; keep the invariant even for malformed input.
            out.diff.nodes.push_back(MIRDiffState::Zero);
        }
        std::sort(out.diff.nodes.begin(), out.diff.nodes.end());
        const uint32_t n = static_cast<uint32_t>(out.diff.nodes.size());
        out.diff.bounds.assign(static_cast<size_t>(n) * n, MIRDiffState::Inf);
        for (uint32_t i = 0; i < n; ++i) {
            out.diff.bounds[static_cast<size_t>(i) * n + i] = 0;
        }
        for (uint32_t i = 0; i < n; ++i) {
            const ValueId vi = out.diff.nodes[i];
            const int ai = a.diff.find_node(vi);
            const int bi = b.diff.find_node(vi);
            if (ai < 0 || bi < 0) continue;
            for (uint32_t j = 0; j < n; ++j) {
                const ValueId vj = out.diff.nodes[j];
                const int aj = a.diff.find_node(vj);
                const int bj = b.diff.find_node(vj);
                if (aj < 0 || bj < 0) continue;
                const int64_t wa = a.diff.bound_at(ai, aj);
                const int64_t wb = b.diff.bound_at(bi, bj);
                out.diff.bounds[static_cast<size_t>(i) * n + j] = std::max(wa, wb);
            }
        }
        if (!out.diff.close()) out.infeasible = true;
        return out;
    }

    MIRRangeState widen_state(const MIRRangeState& old_s, const MIRRangeState& joined) const {
        if (old_s.infeasible) return joined;
        MIRRangeState out = joined;
        // Value/place sets were intersected by join; widen the common keys.
        const MIRRangeState& o = old_s;
        for (auto& entry : out.values) {
            auto it = std::lower_bound(
                o.values.begin(), o.values.end(), entry.first,
                [](const std::pair<ValueId, MIRValueFact>& e, ValueId key) {
                    return e.first < key;
                });
            if (it != o.values.end() && it->first == entry.first) {
                entry.second = widen_fact(it->second, entry.second);
            }
        }
        for (auto& entry : out.places) {
            auto it = std::lower_bound(
                o.places.begin(), o.places.end(), entry.first,
                [](const std::pair<PlaceId, MIRPlaceFact>& e, PlaceId key) {
                    return e.first < key;
                });
            if (it != o.places.end() && it->first == entry.first) {
                const MIRValueFact wf = widen_fact(it->second.fact, entry.second.fact);
                entry.second.fact = wf;
                // source_value stays only when known on both paths; keep it so
                // widened facts still flow into places on the next iteration.
            } else {
                entry.second.fact = MIRValueFact::unknown();
                entry.second.source_value = MIR_INVALID_ID;
            }
        }
        // Forget all difference constraints on widening: this is the guaranteed
        // finite-height step (ranges are bounded by the type's min/max).
        out.diff.reset();
        return out;
    }

    bool fact_intersect_into(MIRValueFact& target, const MIRValueFact& add,
                             bool& infeasible) const {
        infeasible = false;
        if (add.range.kind != MIRIntRange::Kind::Top) {
            if (target.range.kind == MIRIntRange::Kind::Top) {
                target.range = add.range;
            } else {
                target.range = miri_range_intersect(target.range, add.range);
                if (target.range.kind == MIRIntRange::Kind::Empty) {
                    infeasible = true;
                    return false;
                }
            }
        }
        target.nonzero = target.nonzero || add.nonzero;
        target.nonnull = target.nonnull || add.nonnull;
        target.is_null = target.is_null || add.is_null;
        if (target.is_null && (target.nonnull || target.nonzero)) {
            infeasible = true;
            return false;
        }
        if (target.is_null && target.range.kind == MIRIntRange::Kind::Interval &&
            !target.range.contains_zero()) {
            infeasible = true;
            return false;
        }
        if (target.range.kind == MIRIntRange::Kind::Interval && target.range.is_constant()) {
            const bool zero = target.range.lo_bits == 0;
            if (zero && target.nonzero) {
                infeasible = true;
                return false;
            }
            target.known_constant = true;
        }
        if (!target.range.is_top() && !target.range.contains_zero() &&
            target.range.kind == MIRIntRange::Kind::Interval) {
            target.nonzero = true;
        }
        if (add.alignment != 0) {
            target.alignment = lcm_u32(target.alignment, add.alignment);
        }
        if (target.is_null) target.known_constant = true;
        return true;
    }

    bool refine_value_fact(MIRRangeState& st, ValueId v, const MIRValueFact& add) const {
        MIRValueFact cur = fact_for_value_at(st, v);
        bool infeasible = false;
        if (!fact_intersect_into(cur, add, infeasible)) {
            st.infeasible = true;
            return false;
        }
        set_value(st, v, cur);
        return true;
    }

    bool refine_value_range(MIRRangeState& st, ValueId v, const MIRIntRange& add) const {
        if (add.kind == MIRIntRange::Kind::Empty) {
            st.infeasible = true;
            return false;
        }
        MIRValueFact f;
        f.range = add;
        return refine_value_fact(st, v, f);
    }

    // ── type/pointer helpers ────────────────────────────────────────────────

    bool is_pointer_like(TypeId t) const {
        if (t == MIR_INVALID_ID || t >= module.types.size()) return false;
        const MIRTypeKind k = module.types.get(t).kind;
        return k == MIRTypeKind::Pointer || k == MIRTypeKind::Reference;
    }

    uint32_t type_alignment(TypeId t) const {
        if (t == MIR_INVALID_ID || t >= module.types.size()) return 0;
        const MIRTypeRecord& r = module.types.get(t);
        if (r.alignment > 0) return r.alignment;
        return 0;
    }

    bool value_known_constant(const MIRRangeState& st, ValueId v, uint64_t& raw_bits,
                              uint8_t& bits, bool& is_unsigned) const {
        const MIRValueFact& f = fact_for_value_at(st, v);
        MIRIntTypeInfo info;
        if (int_info(value_type(v), info) && f.range.kind == MIRIntRange::Kind::Interval &&
            f.range.is_constant()) {
            raw_bits = f.range.lo_bits;
            bits = f.range.bits;
            is_unsigned = f.range.is_unsigned;
            return true;
        }
        if (f.is_null) {
            raw_bits = 0;
            bits = 64;
            is_unsigned = true;
            return true;
        }
        return false;
    }

    bool value_is_constant_i64(const MIRRangeState& st, ValueId v, int64_t& out) const {
        const MIRValueFact& f = fact_for_value_at(st, v);
        MIRIntTypeInfo info;
        if (!int_info(value_type(v), info)) return false;
        if (f.range.kind != MIRIntRange::Kind::Interval || !f.range.is_constant()) return false;
        if (info.is_unsigned) {
            if (f.range.lo_bits > static_cast<uint64_t>(INT64_MAX)) return false;
            out = static_cast<int64_t>(f.range.lo_bits);
            return true;
        }
        out = bits_to_i64(f.range.lo_bits);
        return true;
    }

    bool value_is_zero(const MIRRangeState& st, ValueId v) const {
        const MIRValueFact& f = fact_for_value_at(st, v);
        if (f.is_null) return true;
        MIRIntTypeInfo info;
        if (int_info(value_type(v), info) && f.range.kind == MIRIntRange::Kind::Interval &&
            f.range.is_constant()) {
            return f.range.lo_bits == 0;
        }
        return false;
    }

    bool is_null_operand(const MIRRangeState& st, ValueId v) const {
        if (value_is_zero(st, v)) return true;
        if (v < function.values.size()) {
            const uint32_t di = function.values[v].def_inst;
            if (di < function.instructions.size() &&
                function.instructions[di].opcode() == MIROpcode::ConstNull) {
                return true;
            }
        }
        return fact_for_value_at(st, v).is_null;
    }

    // ── guard refinement ────────────────────────────────────────────────────

    int truth_of(const MIRRangeState& st, ValueId v) const {
        const MIRValueFact& f = fact_for_value_at(st, v);
        if (f.is_null) return 0;
        MIRIntTypeInfo info;
        if (int_info(value_type(v), info) && f.range.kind == MIRIntRange::Kind::Interval &&
            f.range.is_constant()) {
            return f.range.lo_bits == 0 ? 0 : 1;
        }
        if (f.nonnull && is_pointer_like(value_type(v))) return 1;
        if (f.nonzero && int_info(value_type(v), info) && info.is_bool) return 1;
        return -1;
    }

    bool refine_nonzero_cond(MIRRangeState& st, ValueId v, bool truth) const {
        const MIRValueFact& f = fact_for_value_at(st, v);
        if (truth) {
            if (f.is_null) {
                st.infeasible = true;
                return false;
            }
            if (is_pointer_like(value_type(v))) {
                MIRValueFact add;
                add.nonnull = true;
                add.nonzero = true;
                return refine_value_fact(st, v, add);
            }
            MIRIntTypeInfo info;
            if (!int_info(value_type(v), info)) return true;
            if (f.range.kind == MIRIntRange::Kind::Interval) {
                if (info.bits == 1) {
                    return refine_value_range(st, v, MIRIntRange::constant_u64(1, true, 1));
                }
                if (f.range.contains_zero()) {
                    if (info.is_unsigned) {
                        if (f.range.lo_bits == 0) {
                            MIRIntRange r = f.range;
                            r.lo_bits = 1;
                            if (compare_endpoint(r.lo_bits, r.hi_bits, true) > 0) {
                                st.infeasible = true;
                                return false;
                            }
                            if (!refine_value_range(st, v, r)) return false;
                        }
                    } else if (bits_to_i64(f.range.lo_bits) == 0) {
                        MIRIntRange r = f.range;
                        r.lo_bits = i64_to_bits(1);
                        if (!refine_value_range(st, v, r)) return false;
                    } else if (bits_to_i64(f.range.hi_bits) == 0) {
                        MIRIntRange r = f.range;
                        r.hi_bits = i64_to_bits(-1);
                        if (!refine_value_range(st, v, r)) return false;
                    }
                }
            }
            MIRValueFact add;
            add.nonzero = true;
            return refine_value_fact(st, v, add);
        }
        // false condition: zero / null
        if (f.nonnull || f.nonzero) {
            // A non-zero value is truthy; the false edge is unreachable.
            st.infeasible = true;
            return false;
        }
        if (is_pointer_like(value_type(v))) {
            MIRValueFact add;
            add.is_null = true;
            return refine_value_fact(st, v, add);
        }
        MIRIntTypeInfo info;
        if (int_info(value_type(v), info)) {
            return refine_value_range(st, v, MIRIntRange::constant_u64(0, info.is_unsigned, info.bits));
        }
        return true;
    }

    bool apply_compare_pred(MIRRangeState& st, ValueId lhs, ValueId rhs,
                            MIRBinaryOp pred, bool truth) const {
        if (!truth) {
            switch (pred) {
                case MIRBinaryOp::Eq: pred = MIRBinaryOp::Ne; break;
                case MIRBinaryOp::Ne: pred = MIRBinaryOp::Eq; break;
                case MIRBinaryOp::Lt: pred = MIRBinaryOp::Ge; break;
                case MIRBinaryOp::Le: pred = MIRBinaryOp::Gt; break;
                case MIRBinaryOp::Gt: pred = MIRBinaryOp::Le; break;
                case MIRBinaryOp::Ge: pred = MIRBinaryOp::Lt; break;
                default: return true;
            }
        }
        // Pointer/reference equality/inequality refinement against null.
        const bool lp = is_pointer_like(value_type(lhs));
        const bool rp = is_pointer_like(value_type(rhs));
        if (lp || rp) {
            if (pred != MIRBinaryOp::Eq && pred != MIRBinaryOp::Ne) return true;
            const bool eq = pred == MIRBinaryOp::Eq;
            if (lp && rp) {
                const bool lnull = is_null_operand(st, lhs);
                const bool rnull = is_null_operand(st, rhs);
                if (lnull && rnull) {
                    if (!eq) st.infeasible = true;
                    return !st.infeasible;
                }
                if (lnull || rnull) {
                    ValueId ptr = lnull ? rhs : lhs;
                    if (eq) {
                        const MIRValueFact& f = fact_for_value_at(st, ptr);
                        if (f.nonnull || f.nonzero) {
                            st.infeasible = true;
                            return false;
                        }
                        MIRValueFact add;
                        add.is_null = true;
                        if (!refine_value_fact(st, ptr, add)) return false;
                    } else {
                        MIRValueFact add;
                        add.nonnull = true;
                        add.nonzero = true;
                        if (!refine_value_fact(st, ptr, add)) return false;
                    }
                    return true;
                }
                if (eq) {
                    const MIRValueFact& lf = fact_for_value_at(st, lhs);
                    const MIRValueFact& rf = fact_for_value_at(st, rhs);
                    MIRValueFact add;
                    add.nonnull = lf.nonnull || rf.nonnull;
                    add.nonzero = lf.nonzero || rf.nonzero;
                    add.is_null = lf.is_null || rf.is_null;
                    add.alignment = lcm_u32(lf.alignment, rf.alignment);
                    if (add.nonnull && add.is_null) {
                        st.infeasible = true;
                        return false;
                    }
                    if (!refine_value_fact(st, lhs, add)) return false;
                    if (!refine_value_fact(st, rhs, add)) return false;
                }
                return true;
            }
            // one pointer-like operand, one integer operand: only a known zero
            // integer is the null pointer for refinement purposes.
            ValueId ptr = lp ? lhs : rhs;
            ValueId other = lp ? rhs : lhs;
            if (!value_is_zero(st, other)) return true;
            if (eq) {
                const MIRValueFact& f = fact_for_value_at(st, ptr);
                if (f.nonnull || f.nonzero) {
                    st.infeasible = true;
                    return false;
                }
                MIRValueFact add;
                add.is_null = true;
                if (!refine_value_fact(st, ptr, add)) return false;
            } else {
                MIRValueFact add;
                add.nonnull = true;
                add.nonzero = true;
                if (!refine_value_fact(st, ptr, add)) return false;
            }
            return true;
        }

        MIRIntTypeInfo li, ri;
        if (!int_info(value_type(lhs), li) || !int_info(value_type(rhs), ri)) return true;
        if (li.is_unsigned != ri.is_unsigned) {
            // Mixed signedness comparisons follow C's usual conversions; do not
            // translate them into mathematical difference constraints.
            return true;
        }
        // Normalize Gt/Ge by swapping operands (still same signedness).
        if (pred == MIRBinaryOp::Gt) {
            std::swap(lhs, rhs);
            pred = MIRBinaryOp::Lt;
        } else if (pred == MIRBinaryOp::Ge) {
            std::swap(lhs, rhs);
            pred = MIRBinaryOp::Le;
        }
        // Facts use each value's own type info; re-fetch after swap.
        const bool lhs_ok = int_info(value_type(lhs), li) && int_info(value_type(rhs), ri);
        if (!lhs_ok || li.is_unsigned != ri.is_unsigned) return true;
        const bool same_now = li.bits == ri.bits && li.is_unsigned == ri.is_unsigned;

        if (pred == MIRBinaryOp::Eq || pred == MIRBinaryOp::Ne) {
            int64_t cl = 0, cr = 0;
            const bool lc = value_is_constant_i64(st, lhs, cl);
            const bool rc = value_is_constant_i64(st, rhs, cr);
            if (pred == MIRBinaryOp::Eq) {
                if (lc && rc) {
                    if (cl != cr) {
                        st.infeasible = true;
                        return false;
                    }
                    return true;
                }
                if (lc || rc) {
                    ValueId var = lc ? rhs : lhs;
                    const int64_t c = lc ? cl : cr;
                    MIRIntTypeInfo vi;
                    if (!int_info(value_type(var), vi)) return true;
                    if (same_now) {
                        MIRIntRange cst = MIRIntRange::constant_i64(c, vi.is_unsigned, vi.bits);
                        if (cst.kind != MIRIntRange::Kind::Interval ||
                            !refine_value_range(st, var, cst)) {
                            return false;
                        }
                        MIRValueFact add;
                        add.nonzero = c != 0;
                        if (!refine_value_fact(st, var, add)) return false;
                    }
                    if (same_now) {
                        if (!add_constraint_ensure(st, lhs, rhs, 0, true)) return false;
                        if (!add_constraint_ensure(st, rhs, lhs, 0, true)) return false;
                    }
                    return true;
                }
                if (same_now) {
                    MIRValueFact lf = fact_for_value_at(st, lhs);
                    MIRValueFact rf = fact_for_value_at(st, rhs);
                    MIRValueFact common;
                    bool infeasible = false;
                    common = lf;
                    if (!fact_intersect_into(common, rf, infeasible)) {
                        st.infeasible = true;
                        return false;
                    }
                    if (!refine_value_fact(st, lhs, common)) return false;
                    if (!refine_value_fact(st, rhs, common)) return false;
                    if (!add_constraint_ensure(st, lhs, rhs, 0, true)) return false;
                    if (!add_constraint_ensure(st, rhs, lhs, 0, true)) return false;
                }
                return true;
            }
            // Ne
            if (lc && rc) {
                if (cl == cr) {
                    st.infeasible = true;
                    return false;
                }
                return true;
            }
            if (lc || rc) {
                ValueId var = lc ? rhs : lhs;
                const int64_t c = lc ? cl : cr;
                MIRIntTypeInfo vi;
                if (!int_info(value_type(var), vi)) return true;
                MIRValueFact f = fact_for_value_at(st, var);
                if (f.range.kind == MIRIntRange::Kind::Interval &&
                    f.range.is_constant()) {
                    int64_t vc = 0;
                    if (value_is_constant_i64(st, var, vc) && vc == c) {
                        st.infeasible = true;
                        return false;
                    }
                }
                if (same_now && f.range.kind == MIRIntRange::Kind::Interval) {
                    MIRIntRange r = f.range;
                    const int64_t vc = c;
                    if (vi.is_unsigned) {
                        if (vc < 0 || static_cast<uint64_t>(vc) > type_max_bits(true, vi.bits)) {
                            // constant not representable in var's type: inequality
                            // is always true.
                            return true;
                        }
                        const uint64_t uv = static_cast<uint64_t>(vc);
                        if (r.lo_bits == uv && r.hi_bits == uv) {
                            st.infeasible = true;
                            return false;
                        }
                        if (r.lo_bits == uv) {
                            r.lo_bits = uv + 1;
                        } else if (r.hi_bits == uv) {
                            r.hi_bits = uv - 1;
                        }
                    } else {
                        const int64_t tmin = bits_to_i64(type_min_bits(false, vi.bits));
                        const int64_t tmax = bits_to_i64(type_max_bits(false, vi.bits));
                        if (vc < tmin || vc > tmax) return true;
                        if (r.lo_bits == i64_to_bits(vc) && r.hi_bits == i64_to_bits(vc)) {
                            st.infeasible = true;
                            return false;
                        }
                        if (r.lo_bits == i64_to_bits(vc)) {
                            r.lo_bits = i64_to_bits(vc + 1);
                        } else if (r.hi_bits == i64_to_bits(vc)) {
                            r.hi_bits = i64_to_bits(vc - 1);
                        }
                    }
                    if (!refine_value_range(st, var, r)) return false;
                }
                MIRValueFact add;
                if (c == 0) add.nonzero = true;
                if (!refine_value_fact(st, var, add)) return false;
                return true;
            }
            return true;
        }

        // Relational: lhs < rhs or lhs <= rhs.
        const bool strict = pred == MIRBinaryOp::Lt;
        const int64_t c = strict ? -1 : 0;
        if (!add_constraint_ensure(st, lhs, rhs, c, true)) return false;

        if (same_now) {
            const MIRValueFact lf = fact_for_value_at(st, lhs);
            const MIRValueFact rf = fact_for_value_at(st, rhs);
            if (lf.range.kind == MIRIntRange::Kind::Interval &&
                rf.range.kind == MIRIntRange::Kind::Interval) {
                const bool uns = li.is_unsigned;
                if (compare_endpoint(lf.range.lo_bits, rf.range.hi_bits, uns) >= (strict ? 0 : 1)) {
                    // no lhs < rhs (or lhs <= rhs) can hold
                    st.infeasible = true;
                    return false;
                }
                MIRIntRange lr = lf.range;
                MIRIntRange rr = rf.range;
                if (strict) {
                    if (uns) {
                        if (rf.range.hi_bits == 0) {
                            st.infeasible = true;
                            return false;
                        }
                        const uint64_t new_hi = rf.range.hi_bits - 1;
                        if (new_hi < lr.hi_bits) lr.hi_bits = new_hi;
                        if (lf.range.lo_bits == type_max_bits(true, li.bits)) {
                            st.infeasible = true;
                            return false;
                        }
                        const uint64_t new_lo = lf.range.lo_bits + 1;
                        if (new_lo > rr.lo_bits) rr.lo_bits = new_lo;
                    } else {
                        const int64_t llo = bits_to_i64(lf.range.lo_bits);
                        const int64_t lhi = bits_to_i64(lf.range.hi_bits);
                        const int64_t rlo = bits_to_i64(rf.range.lo_bits);
                        const int64_t rhi = bits_to_i64(rf.range.hi_bits);
                        const int64_t tmin = bits_to_i64(type_min_bits(false, li.bits));
                        const int64_t tmax = bits_to_i64(type_max_bits(false, li.bits));
                        if (rhi == tmin) {
                            st.infeasible = true;
                            return false;
                        }
                        const int64_t new_lhi = std::min(lhi, rhi - 1);
                        if (llo == tmax) {
                            st.infeasible = true;
                            return false;
                        }
                        const int64_t new_rlo = std::max(rlo, llo + 1);
                        (void) tmax;
                        if (new_lhi < llo || new_rlo > rhi) {
                            st.infeasible = true;
                            return false;
                        }
                        lr.hi_bits = i64_to_bits(new_lhi);
                        rr.lo_bits = i64_to_bits(new_rlo);
                    }
                } else {
                    if (uns) {
                        const uint64_t new_hi = rf.range.hi_bits;
                        if (new_hi < lr.hi_bits) lr.hi_bits = new_hi;
                        const uint64_t new_lo = lf.range.lo_bits;
                        if (new_lo > rr.lo_bits) rr.lo_bits = new_lo;
                    } else {
                        const int64_t llo = bits_to_i64(lf.range.lo_bits);
                        const int64_t lhi = bits_to_i64(lf.range.hi_bits);
                        const int64_t rlo = bits_to_i64(rf.range.lo_bits);
                        const int64_t rhi = bits_to_i64(rf.range.hi_bits);
                        const int64_t new_lhi = std::min(lhi, rhi);
                        const int64_t new_rlo = std::max(rlo, llo);
                        if (new_lhi < llo || new_rlo > rhi) {
                            st.infeasible = true;
                            return false;
                        }
                        lr.hi_bits = i64_to_bits(new_lhi);
                        rr.lo_bits = i64_to_bits(new_rlo);
                    }
                }
                if (!refine_value_range(st, lhs, lr)) return false;
                if (!refine_value_range(st, rhs, rr)) return false;
            }
        }
        return true;
    }

    bool apply_condition(MIRRangeState& st, ValueId cond, bool truth) const {
        const int known = truth_of(st, cond);
        if (known >= 0 && known != (truth ? 1 : 0)) {
            st.infeasible = true;
            return false;
        }
        if (cond < function.values.size()) {
            const uint32_t di = function.values[cond].def_inst;
            if (di < function.instructions.size()) {
                const MIRInstruction& def = function.instructions[di];
                if (def.opcode() == MIROpcode::Unary && def.operand_count >= 2) {
                    const MIROperand* opc = operand_at(function, def, 1);
                    const MIROperand* a = operand_at(function, def, 0);
                    if (opc && opc->kind() == MIROperandKind::Constant &&
                        opc->id < module.constants.size() && a &&
                        a->kind() == MIROperandKind::Value) {
                        const auto uop = static_cast<MIRUnaryOp>(
                            module.constants.get(opc->id).bits);
                        if (uop == MIRUnaryOp::Not) {
                            return apply_condition(st, a->id, !truth);
                        }
                    }
                }
                if (def.opcode() == MIROpcode::Compare && def.operand_count >= 3) {
                    const MIROperand* a = operand_at(function, def, 0);
                    const MIROperand* b = operand_at(function, def, 1);
                    const MIROperand* pc = operand_at(function, def, 2);
                    if (a && b && pc && a->kind() == MIROperandKind::Value &&
                        b->kind() == MIROperandKind::Value &&
                        pc->kind() == MIROperandKind::Constant &&
                        pc->id < module.constants.size()) {
                        const auto pred = static_cast<MIRBinaryOp>(
                            module.constants.get(pc->id).bits);
                        if (!apply_compare_pred(st, a->id, b->id, pred, truth)) return false;
                        return stabilize(st);
                    }
                }
            }
        }
        if (!refine_nonzero_cond(st, cond, truth)) return false;
        return stabilize(st);
    }

    // ── arithmetic / cast transfer ──────────────────────────────────────────

    bool compute_add(const MIRIntRange& a, const MIRIntRange& b,
                     const MIRIntTypeInfo& t, MIRIntRange& out) const {
        if (!t.known || t.bits == 0 || t.bits > 64) return false;
        if (!miri_add_would_not_overflow(a, b, t)) return false;
        if (t.is_unsigned) {
            out = make_unsigned_interval(a.lo_bits + b.lo_bits, a.hi_bits + b.hi_bits, t.bits);
        } else {
            out = make_signed_interval(bits_to_i64(a.lo_bits) + bits_to_i64(b.lo_bits),
                                       bits_to_i64(a.hi_bits) + bits_to_i64(b.hi_bits),
                                       t.bits);
        }
        return true;
    }

    bool compute_sub(const MIRIntRange& a, const MIRIntRange& b,
                     const MIRIntTypeInfo& t, MIRIntRange& out) const {
        if (!t.known || t.bits == 0 || t.bits > 64) return false;
        if (!miri_sub_would_not_overflow(a, b, t)) return false;
        if (t.is_unsigned) {
            out = make_unsigned_interval(a.lo_bits - b.hi_bits, a.hi_bits - b.lo_bits, t.bits);
        } else {
            out = make_signed_interval(bits_to_i64(a.lo_bits) - bits_to_i64(b.hi_bits),
                                       bits_to_i64(a.hi_bits) - bits_to_i64(b.lo_bits),
                                       t.bits);
        }
        return true;
    }

    bool compute_mul(const MIRIntRange& a, const MIRIntRange& b,
                     const MIRIntTypeInfo& t, MIRIntRange& out) const {
        if (!t.known || t.bits == 0 || t.bits > 64) return false;
        if (!miri_mul_would_not_overflow(a, b, t)) return false;
        if (t.is_unsigned) {
            const uint64_t av[2] = {a.lo_bits, a.hi_bits};
            const uint64_t bv[2] = {b.lo_bits, b.hi_bits};
            uint64_t lo = 0, hi = 0;
            bool first = true;
            for (uint64_t x : av) {
                for (uint64_t y : bv) {
                    const uint64_t p = x * y;
                    if (first) { lo = hi = p; first = false; }
                    else { lo = std::min(lo, p); hi = std::max(hi, p); }
                }
            }
            out = make_unsigned_interval(lo, hi, t.bits);
        } else {
            const int64_t av[2] = {bits_to_i64(a.lo_bits), bits_to_i64(a.hi_bits)};
            const int64_t bv[2] = {bits_to_i64(b.lo_bits), bits_to_i64(b.hi_bits)};
            int64_t lo = 0, hi = 0;
            bool first = true;
            for (int64_t x : av) {
                for (int64_t y : bv) {
                    int64_t p = 0;
                    (void) mul_i64_checked(x, y, p);
                    if (first) { lo = hi = p; first = false; }
                    else { lo = std::min(lo, p); hi = std::max(hi, p); }
                }
            }
            out = make_signed_interval(lo, hi, t.bits);
        }
        return true;
    }

    bool compute_div(const MIRIntRange& a, const MIRIntRange& b,
                     const MIRIntTypeInfo& t, MIRIntRange& out) const {
        if (!t.known || t.bits == 0 || t.bits > 64) return false;
        if (!miri_division_safe(a, b, t)) return false;
        const MIRIntTypeInfo div_info = t;
        (void) div_info;
        if (a.is_unsigned != t.is_unsigned || b.is_unsigned != t.is_unsigned) return false;
        const int64_t ac = 0, bc = 0;
        (void) ac; (void) bc;
        if (a.is_constant() && b.is_constant()) {
            if (t.is_unsigned) {
                out = make_unsigned_interval(a.lo_bits / b.lo_bits, a.lo_bits / b.lo_bits, t.bits);
            } else {
                int64_t q = 0;
                if (!trunc_div_i64_checked(bits_to_i64(a.lo_bits), bits_to_i64(b.lo_bits), q)) {
                    return false;
                }
                out = make_signed_interval(q, q, t.bits);
            }
            return true;
        }
        if (t.is_unsigned) {
            const uint64_t dlo = b.lo_bits;
            const uint64_t dhi = b.hi_bits;
            if (dlo == 0) return false;
            const uint64_t qlo = a.lo_bits / dhi;
            const uint64_t qhi = a.hi_bits / dlo;
            out = make_unsigned_interval(qlo, qhi, t.bits);
            return true;
        }
        const int64_t alo = bits_to_i64(a.lo_bits);
        const int64_t ahi = bits_to_i64(a.hi_bits);
        const int64_t dlo = bits_to_i64(b.lo_bits);
        const int64_t dhi = bits_to_i64(b.hi_bits);
        if (dlo == 0 || dhi == 0) return false;
        if ((dlo > 0 && dhi < 0) || (dlo < 0 && dhi > 0)) return false;
        const int64_t av[2] = {alo, ahi};
        const int64_t dv[2] = {dlo, dhi};
        int64_t qlo = 0, qhi = 0;
        bool first = true;
        for (int64_t x : av) {
            for (int64_t y : dv) {
                int64_t q = 0;
                if (!trunc_div_i64_checked(x, y, q)) return false;
                if (first) { qlo = qhi = q; first = false; }
                else { qlo = std::min(qlo, q); qhi = std::max(qhi, q); }
            }
        }
        out = make_signed_interval(qlo, qhi, t.bits);
        return true;
    }

    bool compute_rem(const MIRIntRange& a, const MIRIntRange& b,
                     const MIRIntTypeInfo& t, MIRIntRange& out) const {
        if (!t.known || t.bits == 0 || t.bits > 64) return false;
        if (!miri_division_safe(a, b, t)) return false;
        if (a.is_constant() && b.is_constant()) {
            if (t.is_unsigned) {
                const uint64_t r = a.lo_bits % b.lo_bits;
                out = make_unsigned_interval(r, r, t.bits);
            } else {
                const int64_t x = bits_to_i64(a.lo_bits);
                const int64_t y = bits_to_i64(b.lo_bits);
                if (x == INT64_MIN && y == -1) return false;
                const int64_t r = x % y;
                out = make_signed_interval(r, r, t.bits);
            }
            return true;
        }
        if (t.is_unsigned) {
            if (b.lo_bits == 0) return false;
            const uint64_t max_r = std::min(a.hi_bits, b.hi_bits - 1);
            out = make_unsigned_interval(0, max_r, t.bits);
            return true;
        }
        const int64_t alo = bits_to_i64(a.lo_bits);
        const int64_t ahi = bits_to_i64(a.hi_bits);
        const int64_t dlo = bits_to_i64(b.lo_bits);
        const int64_t dhi = bits_to_i64(b.hi_bits);
        if (dlo == 0 || dhi == 0) return false;
        if ((dlo > 0 && dhi < 0) || (dlo < 0 && dhi > 0)) return false;
        uint64_t max_abs_d = 0;
        if (dlo > 0) {
            max_abs_d = static_cast<uint64_t>(dhi);
        } else {
            if (dlo == INT64_MIN) return false;
            max_abs_d = static_cast<uint64_t>(-dlo);
        }
        if (max_abs_d == 0 || max_abs_d - 1 > static_cast<uint64_t>(INT64_MAX)) return false;
        const int64_t bound = static_cast<int64_t>(max_abs_d - 1);
        if (alo >= 0) {
            out = make_signed_interval(0, std::min(ahi, bound), t.bits);
            return true;
        }
        if (ahi <= 0) {
            out = make_signed_interval(std::max(alo, -bound), 0, t.bits);
            return true;
        }
        return false;
    }

    bool compute_binary(MIRBinaryOp op, const MIRValueFact& af, const MIRValueFact& bf,
                        const MIRIntTypeInfo& t, uint8_t types_match,
                        MIRValueFact& out) const {
        out = MIRValueFact{};
        const bool ints = af.range.kind == MIRIntRange::Kind::Interval &&
                          bf.range.kind == MIRIntRange::Kind::Interval &&
                          af.range.bits == t.bits && bf.range.bits == t.bits &&
                          af.range.is_unsigned == t.is_unsigned &&
                          bf.range.is_unsigned == t.is_unsigned;
        if (!ints || !types_match) {
            if (t.known) out.range = MIRIntRange::full(t.is_unsigned, t.bits);
            return false;
        }
        const MIRIntRange& a = af.range;
        const MIRIntRange& b = bf.range;
        // Constant-fold exactly with wrapping arithmetic for wraparound ops.
        if (a.is_constant() && b.is_constant()) {
            const uint64_t ra = a.lo_bits;
            const uint64_t rb = b.lo_bits;
            switch (op) {
                case MIRBinaryOp::Add:
                    out.range = MIRIntRange::constant_raw(ra + rb, t.is_unsigned, t.bits);
                    break;
                case MIRBinaryOp::Sub:
                    out.range = MIRIntRange::constant_raw(ra - rb, t.is_unsigned, t.bits);
                    break;
                case MIRBinaryOp::Mul:
                    out.range = MIRIntRange::constant_raw(ra * rb, t.is_unsigned, t.bits);
                    break;
                case MIRBinaryOp::Div: {
                    MIRIntRange r;
                    if (!compute_div(a, b, t, r)) {
                        out.range = MIRIntRange::full(t.is_unsigned, t.bits);
                        return false;
                    }
                    out.range = r;
                    break;
                }
                case MIRBinaryOp::Rem: {
                    MIRIntRange r;
                    if (!compute_rem(a, b, t, r)) {
                        out.range = MIRIntRange::full(t.is_unsigned, t.bits);
                        return false;
                    }
                    out.range = r;
                    break;
                }
                case MIRBinaryOp::Shl:
                case MIRBinaryOp::Shr: {
                    if (t.is_unsigned) {
                        if (rb >= t.bits) {
                            out.range = MIRIntRange::full(t.is_unsigned, t.bits);
                            return false;
                        }
                        const uint64_t res = op == MIRBinaryOp::Shl
                                                 ? (ra << rb)
                                                 : (ra >> rb);
                        out.range = MIRIntRange::constant_raw(res, true, t.bits);
                    } else {
                        const int64_t sv = bits_to_i64(rb);
                        if (sv < 0 || sv >= static_cast<int64_t>(t.bits)) {
                            out.range = MIRIntRange::full(t.is_unsigned, t.bits);
                            return false;
                        }
                        const int64_t x = bits_to_i64(ra);
                        uint64_t res_bits = 0;
                        if (op == MIRBinaryOp::Shl) {
                            res_bits = i64_to_bits(x) << sv;
                        } else {
                            // arithmetic shift (implementation-defined only for
                            // negative; MIR/LLVM emits AShr and C targets assume
                            // arithmetic shift in practice). Conservatively use
                            // a raw logical shift for negative values? That could
                            // be unsound on targets with logical shift. Only fold
                            // non-negative signed right shifts exactly.
                            if (x < 0) {
                                out.range = MIRIntRange::full(t.is_unsigned, t.bits);
                                return false;
                            }
                            res_bits = i64_to_bits(x) >> sv;
                        }
                        out.range = MIRIntRange::constant_raw(res_bits, false, t.bits);
                    }
                    break;
                }
                case MIRBinaryOp::BitAnd:
                    out.range = MIRIntRange::constant_raw(ra & rb, t.is_unsigned, t.bits);
                    break;
                case MIRBinaryOp::BitOr:
                    out.range = MIRIntRange::constant_raw(ra | rb, t.is_unsigned, t.bits);
                    break;
                case MIRBinaryOp::BitXor:
                    out.range = MIRIntRange::constant_raw(ra ^ rb, t.is_unsigned, t.bits);
                    break;
                default:
                    out.range = MIRIntRange::full(t.is_unsigned, t.bits);
                    return false;
            }
            out.known_constant = out.range.is_constant();
            out.nonzero = out.range.is_constant() && !out.range.contains_zero();
            return true;
        }
        MIRIntRange r;
        bool ok = false;
        switch (op) {
            case MIRBinaryOp::Add:
                ok = compute_add(a, b, t, r);
                if (ok) {
                    out.range = r;
                    if (a.is_constant() && b.is_constant()) out.known_constant = true;
                }
                break;
            case MIRBinaryOp::Sub:
                ok = compute_sub(a, b, t, r);
                if (ok) out.range = r;
                break;
            case MIRBinaryOp::Mul:
                ok = compute_mul(a, b, t, r);
                if (ok) out.range = r;
                break;
            case MIRBinaryOp::Div:
                ok = compute_div(a, b, t, r);
                if (ok) out.range = r;
                break;
            case MIRBinaryOp::Rem:
                ok = compute_rem(a, b, t, r);
                if (ok) out.range = r;
                break;
            case MIRBinaryOp::Shl: {
                if (!miri_shift_amount_safe(b, t)) {
                    out.range = MIRIntRange::full(t.is_unsigned, t.bits);
                    return false;
                }
                if (!b.is_constant()) {
                    out.range = MIRIntRange::full(t.is_unsigned, t.bits);
                    return false;
                }
                const uint64_t sh = t.is_unsigned ? b.lo_bits
                                                  : static_cast<uint64_t>(bits_to_i64(b.lo_bits));
                if (sh >= t.bits) {
                    out.range = MIRIntRange::full(t.is_unsigned, t.bits);
                    return false;
                }
                if (t.is_unsigned) {
                    uint64_t hi = 0;
                    if (!mul_u64_checked(a.hi_bits, uint64_t(1) << sh, hi) ||
                        hi > type_max_bits(true, t.bits)) {
                        out.range = MIRIntRange::full(true, t.bits);
                        return false;
                    }
                    const uint64_t lo = a.lo_bits << sh;
                    out.range = make_unsigned_interval(lo, hi, t.bits);
                    ok = true;
                } else {
                    const int64_t alo = bits_to_i64(a.lo_bits);
                    const int64_t ahi = bits_to_i64(a.hi_bits);
                    if (alo < 0) {
                        out.range = MIRIntRange::full(false, t.bits);
                        return false;
                    }
                    int64_t lo = 0, hi = 0;
                    if (!mul_i64_checked(alo, int64_t(1) << sh, lo) ||
                        !mul_i64_checked(ahi, int64_t(1) << sh, hi) ||
                        hi > bits_to_i64(type_max_bits(false, t.bits))) {
                        out.range = MIRIntRange::full(false, t.bits);
                        return false;
                    }
                    out.range = make_signed_interval(lo, hi, t.bits);
                    ok = true;
                }
                break;
            }
            case MIRBinaryOp::Shr: {
                if (!miri_shift_amount_safe(b, t)) {
                    out.range = MIRIntRange::full(t.is_unsigned, t.bits);
                    return false;
                }
                if (!b.is_constant()) {
                    out.range = MIRIntRange::full(t.is_unsigned, t.bits);
                    return false;
                }
                const uint64_t sh = t.is_unsigned ? b.lo_bits
                                                  : static_cast<uint64_t>(bits_to_i64(b.lo_bits));
                if (sh >= t.bits) {
                    out.range = MIRIntRange::full(t.is_unsigned, t.bits);
                    return false;
                }
                if (t.is_unsigned) {
                    out.range = make_unsigned_interval(a.lo_bits >> sh, a.hi_bits >> sh, t.bits);
                    ok = true;
                } else {
                    const int64_t alo = bits_to_i64(a.lo_bits);
                    const int64_t ahi = bits_to_i64(a.hi_bits);
                    // Arithmetic right shift is monotonic; negative values in C
                    // are implementation-defined, so only shift non-negative
                    // ranges precisely here.
                    if (alo < 0) {
                        out.range = MIRIntRange::full(false, t.bits);
                        return false;
                    }
                    out.range = make_signed_interval(alo >> sh, ahi >> sh, t.bits);
                    ok = true;
                }
                break;
            }
            case MIRBinaryOp::BitAnd: {
                if (a.is_constant()) {
                    const uint64_t c = a.lo_bits;
                    if (t.is_unsigned) {
                        const uint64_t hi = std::min(b.hi_bits, c);
                        out.range = make_unsigned_interval(0, hi, t.bits);
                        ok = true;
                    } else if (bits_to_i64(c) >= 0) {
                        const int64_t cm = bits_to_i64(c);
                        const int64_t blo = bits_to_i64(b.lo_bits);
                        const int64_t bhi = bits_to_i64(b.hi_bits);
                        // Only a non-negative operand is also bounded by its
                        // upper endpoint; a negative operand can set any bit
                        // present in the mask (e.g. -1 & 7 == 7).
                        const int64_t hi = blo >= 0 ? std::min(bhi, cm) : cm;
                        out.range = make_signed_interval(0, std::max<int64_t>(0, hi), t.bits);
                        ok = true;
                    }
                } else if (b.is_constant()) {
                    if (t.is_unsigned) {
                        const uint64_t hi = std::min(a.hi_bits, b.lo_bits);
                        out.range = make_unsigned_interval(0, hi, t.bits);
                        ok = true;
                    } else if (bits_to_i64(b.lo_bits) >= 0) {
                        const int64_t cm = bits_to_i64(b.lo_bits);
                        const int64_t alo = bits_to_i64(a.lo_bits);
                        const int64_t ahi = bits_to_i64(a.hi_bits);
                        const int64_t hi = alo >= 0 ? std::min(ahi, cm) : cm;
                        out.range = make_signed_interval(0, std::max<int64_t>(0, hi), t.bits);
                        ok = true;
                    }
                } else {
                    const bool l_nonneg = t.is_unsigned || bits_to_i64(a.lo_bits) >= 0;
                    const bool r_nonneg = t.is_unsigned || bits_to_i64(b.lo_bits) >= 0;
                    if (l_nonneg && r_nonneg) {
                        if (t.is_unsigned) {
                            out.range = make_unsigned_interval(0, std::min(a.hi_bits, b.hi_bits),
                                                               t.bits);
                        } else {
                            out.range = make_signed_interval(
                                0, std::min(bits_to_i64(a.hi_bits), bits_to_i64(b.hi_bits)),
                                t.bits);
                        }
                        ok = true;
                    }
                }
                break;
            }
            case MIRBinaryOp::BitOr: {
                const bool l_nonneg = t.is_unsigned || bits_to_i64(a.lo_bits) >= 0;
                const bool r_nonneg = t.is_unsigned || bits_to_i64(b.lo_bits) >= 0;
                if (l_nonneg && r_nonneg) {
                    uint64_t hi_val = 0;
                    if (t.is_unsigned) {
                        const uint64_t m = std::max(a.hi_bits, b.hi_bits);
                        uint64_t bits = 1;
                        while (bits < 64 && (m >> bits) != 0) ++bits;
                        hi_val = bits >= t.bits ? width_mask(t.bits) : width_mask(static_cast<uint8_t>(bits));
                        if (hi_val > type_max_bits(true, t.bits)) hi_val = type_max_bits(true, t.bits);
                        const uint64_t lo = std::max(a.lo_bits, b.lo_bits);
                        out.range = make_unsigned_interval(lo, std::max(lo, hi_val), t.bits);
                    } else {
                        const int64_t m = std::max(bits_to_i64(a.hi_bits), bits_to_i64(b.hi_bits));
                        int64_t hi = 0;
                        if (m < 0) {
                            ok = false;
                            break;
                        }
                        uint64_t bits = 1;
                        while (bits < 64 && (static_cast<uint64_t>(m) >> bits) != 0) ++bits;
                        uint64_t mask_hi = bits >= t.bits ? type_max_bits(false, t.bits)
                                                          : width_mask(static_cast<uint8_t>(bits));
                        const int64_t tmax = bits_to_i64(type_max_bits(false, t.bits));
                        if (mask_hi > static_cast<uint64_t>(tmax)) mask_hi = static_cast<uint64_t>(tmax);
                        hi = static_cast<int64_t>(mask_hi);
                        if (hi < m) hi = m;
                        int64_t lo = std::max(bits_to_i64(a.lo_bits), bits_to_i64(b.lo_bits));
                        out.range = make_signed_interval(lo, std::max(lo, hi), t.bits);
                    }
                    ok = true;
                    if (af.nonzero || bf.nonzero) out.nonzero = true;
                    // x | odd is always non-zero; for a non-negative range we can
                    // also remove zero from the lower endpoint.
                    const bool odd_mask =
                        (a.is_constant() && (a.lo_bits & 1)) ||
                        (b.is_constant() && (b.lo_bits & 1));
                    if (odd_mask) {
                        out.nonzero = true;
                        if (t.is_unsigned) {
                            if (out.range.lo_bits == 0 && out.range.hi_bits >= 1) {
                                out.range.lo_bits = 1;
                            }
                        } else if (bits_to_i64(out.range.lo_bits) == 0 &&
                                   bits_to_i64(out.range.hi_bits) >= 1) {
                            out.range.lo_bits = i64_to_bits(1);
                        }
                    }
                } else {
                    if (af.nonzero || bf.nonzero) {
                        // OR of a non-zero value with anything is still non-zero
                        // (bitwise OR cannot clear bits).
                        out.nonzero = true;
                    }
                    out.range = MIRIntRange::full(t.is_unsigned, t.bits);
                    ok = false;
                }
                break;
            }
            case MIRBinaryOp::BitXor: {
                if (a.is_constant() && a.lo_bits == 0) {
                    out = bf;
                    ok = true;
                } else if (b.is_constant() && b.lo_bits == 0) {
                    out = af;
                    ok = true;
                } else {
                    const bool l_nonneg = t.is_unsigned || bits_to_i64(a.lo_bits) >= 0;
                    const bool r_nonneg = t.is_unsigned || bits_to_i64(b.lo_bits) >= 0;
                    if (l_nonneg && r_nonneg) {
                        if (t.is_unsigned) {
                            const uint64_t m = std::max(a.hi_bits, b.hi_bits);
                            uint64_t bits = 1;
                            while (bits < t.bits && (m >> bits) != 0) ++bits;
                            out.range = make_unsigned_interval(0, width_mask(static_cast<uint8_t>(bits)),
                                                               t.bits);
                            ok = true;
                        } else {
                            const int64_t m = std::max(bits_to_i64(a.hi_bits), bits_to_i64(b.hi_bits));
                            if (m >= 0) {
                                uint64_t bits = 1;
                                while (bits < 64 && (static_cast<uint64_t>(m) >> bits) != 0) ++bits;
                                uint64_t mask_hi = bits >= t.bits ? type_max_bits(false, t.bits)
                                                                  : width_mask(static_cast<uint8_t>(bits));
                                const int64_t tmax = bits_to_i64(type_max_bits(false, t.bits));
                                if (mask_hi > static_cast<uint64_t>(tmax)) mask_hi = static_cast<uint64_t>(tmax);
                                int64_t hi = static_cast<int64_t>(mask_hi);
                                if (hi < m) hi = m;
                                out.range = make_signed_interval(0, hi, t.bits);
                                ok = true;
                            }
                        }
                    }
                }
                break;
            }
            default:
                break;
        }
        if (!ok) {
            if (out.range.kind == MIRIntRange::Kind::Top) {
                out.range = MIRIntRange::full(t.is_unsigned, t.bits);
            }
            out.known_constant = false;
            // Preserve a proven nonzero from bit-or patterns.
        } else {
            out.known_constant = out.range.is_constant();
            if (out.range.kind == MIRIntRange::Kind::Interval && !out.range.contains_zero()) {
                out.nonzero = true;
            }
        }
        return ok;
    }

    MIRValueFact cast_fact(const MIRValueFact& src_fact, TypeId src_type, TypeId dst_type,
                           bool& value_preserving) const {
        value_preserving = false;
        const MIRTypeKind sk = (src_type < module.types.size()) ? module.types.get(src_type).kind
                                                                 : MIRTypeKind::Opaque;
        const MIRTypeKind dk = (dst_type < module.types.size()) ? module.types.get(dst_type).kind
                                                                 : MIRTypeKind::Opaque;
        const bool sptr = sk == MIRTypeKind::Pointer || sk == MIRTypeKind::Reference;
        const bool dptr = dk == MIRTypeKind::Pointer || dk == MIRTypeKind::Reference;
        MIRValueFact out;
        if (sptr && dptr) {
            out.nonnull = src_fact.nonnull;
            out.nonzero = src_fact.nonzero || src_fact.nonnull;
            out.is_null = src_fact.is_null;
            out.alignment = src_fact.alignment;
            return out;
        }
        if (sptr && !dptr) {
            MIRIntTypeInfo di;
            if (int_info(dst_type, di)) {
                out.range = MIRIntRange::full(di.is_unsigned, di.bits);
                if (src_fact.is_null) {
                    out.range = MIRIntRange::constant_u64(0, di.is_unsigned, di.bits);
                    out.known_constant = true;
                }
                // A non-null address converted to a narrower/signed integer is
                // not guaranteed to preserve a non-zero value (truncation can
                // drop all low bits; signed conversion is implementation-defined).
                out.alignment = src_fact.alignment;
            }
            return out;
        }
        if (!sptr && dptr) {
            MIRIntTypeInfo si;
            if (int_info(src_type, si) && src_fact.range.kind == MIRIntRange::Kind::Interval) {
                if (src_fact.range.is_constant() && src_fact.range.contains_zero()) {
                    out.is_null = true;
                    out.known_constant = true;
                }
            }
            return out;
        }
        MIRIntTypeInfo si, di;
        if (!int_info(src_type, si) || !int_info(dst_type, di)) return out;
        if (src_fact.range.kind != MIRIntRange::Kind::Interval) {
            out.range = MIRIntRange::full(di.is_unsigned, di.bits);
            return out;
        }
        const MIRIntRange& r = src_fact.range;
        if (di.is_bool) {
            // C/LLVM bool conversion is `value != 0`, not truncation.
            if (r.is_constant()) {
                const bool nz = !r.contains_zero();
                out.range = MIRIntRange::constant_u64(nz ? 1u : 0u, true, 1);
                out.known_constant = true;
                out.nonzero = nz;
            } else if (src_fact.nonzero || !r.contains_zero()) {
                out.range = MIRIntRange::constant_u64(1, true, 1);
                out.known_constant = true;
                out.nonzero = true;
            } else {
                out.range = MIRIntRange::full(true, 1);
            }
            return out;
        }
        if (r.is_constant()) {
            const uint64_t raw = normalize_raw(r.lo_bits, di.is_unsigned, di.bits);
            out.range = MIRIntRange::constant_raw(raw, di.is_unsigned, di.bits);
            out.known_constant = true;
            out.nonzero = !out.range.contains_zero();
            // mathematical value preserved?
            if (si.is_unsigned == di.is_unsigned) {
                value_preserving = raw == r.lo_bits;
            } else if (!si.is_unsigned && di.is_unsigned) {
                const int64_t sv = bits_to_i64(r.lo_bits);
                value_preserving = sv >= 0 && raw == static_cast<uint64_t>(sv);
            } else {
                const uint64_t uv = r.lo_bits;
                value_preserving = uv <= static_cast<uint64_t>(INT64_MAX) &&
                                   raw == i64_to_bits(static_cast<int64_t>(uv));
            }
            return out;
        }
        // Non-constant interval: preserve only when every value maps without a
        // sign/width change; narrowing truncation otherwise falls to full range.
        const uint64_t dst_max = type_max_bits(di.is_unsigned, di.bits);
        const int64_t dst_smin = bits_to_i64(type_min_bits(false, di.bits));
        const int64_t dst_smax = bits_to_i64(type_max_bits(false, di.bits));
        bool preserve = false;
        MIRIntRange mapped;
        if (di.is_unsigned) {
            if (si.is_unsigned) {
                if (r.hi_bits <= dst_max) {
                    mapped = make_unsigned_interval(r.lo_bits, r.hi_bits, di.bits);
                    preserve = true;
                }
            } else {
                const int64_t slo = bits_to_i64(r.lo_bits);
                const int64_t shi = bits_to_i64(r.hi_bits);
                if (slo >= 0 && static_cast<uint64_t>(shi) <= dst_max) {
                    mapped = make_unsigned_interval(static_cast<uint64_t>(slo),
                                                    static_cast<uint64_t>(shi), di.bits);
                    preserve = true;
                }
            }
        } else {
            if (!si.is_unsigned) {
                const int64_t slo = bits_to_i64(r.lo_bits);
                const int64_t shi = bits_to_i64(r.hi_bits);
                if (slo >= dst_smin && shi <= dst_smax) {
                    mapped = make_signed_interval(slo, shi, di.bits);
                    preserve = true;
                }
            } else {
                if (r.hi_bits <= static_cast<uint64_t>(INT64_MAX)) {
                    const int64_t slo = static_cast<int64_t>(r.lo_bits);
                    const int64_t shi = static_cast<int64_t>(r.hi_bits);
                    if (slo >= dst_smin && shi <= dst_smax) {
                        mapped = make_signed_interval(slo, shi, di.bits);
                        preserve = true;
                    }
                }
            }
        }
        if (preserve) {
            out.range = mapped;
            out.known_constant = mapped.is_constant();
            out.nonzero = src_fact.nonzero || !mapped.contains_zero();
            value_preserving = true;
        } else {
            out.range = MIRIntRange::full(di.is_unsigned, di.bits);
        }
        return out;
    }

    // ── instruction transfer ────────────────────────────────────────────────

    ValueId operand_value(const MIRInstruction& inst, uint32_t i) const {
        const MIROperand* op = operand_at(function, inst, i);
        if (!op || op->kind() != MIROperandKind::Value) return MIR_INVALID_ID;
        return op->id;
    }

    PlaceId operand_place(const MIRInstruction& inst, uint32_t i) const {
        const MIROperand* op = operand_at(function, inst, i);
        if (!op || op->kind() != MIROperandKind::Place) return MIR_INVALID_ID;
        return op->id;
    }

    bool operand_const_bits(const MIRInstruction& inst, uint32_t i, uint64_t& bits) const {
        const MIROperand* op = operand_at(function, inst, i);
        if (!op || op->kind() != MIROperandKind::Constant ||
            op->id >= module.constants.size()) {
            return false;
        }
        bits = module.constants.get(op->id).bits;
        return true;
    }

    bool result_is_value(uint32_t ii, ValueId& v) const {
        const MIRInstruction& inst = function.instructions[ii];
        v = inst.result_or_place;
        if (v >= function.values.size()) return false;
        return function.values[v].def_inst == ii;
    }

    void clear_places(MIRRangeState& st) const {
        st.places.clear();
    }

    void transfer_inst(MIRRangeState& st, uint32_t ii) const {
        if (st.infeasible) return;
        const MIRInstruction& inst = function.instructions[ii];
        const MIROpcode op = inst.opcode();
        ValueId res = MIR_INVALID_ID;
        const bool has_result = result_is_value(ii, res);
        switch (op) {
            case MIROpcode::Nop:
                break;
            case MIROpcode::Alloca: {
                const PlaceId p = inst.result_or_place;
                if (p < function.places.size()) {
                    set_place(st, p, default_fact_for_type(place_type(p)), MIR_INVALID_ID);
                }
                break;
            }
            case MIROpcode::ConstInt: {
                if (!has_result) break;
                uint64_t bits = 0;
                if (!operand_const_bits(inst, 0, bits)) {
                    set_value(st, res, default_fact_for_type(value_type(res)));
                    break;
                }
                MIRIntTypeInfo info;
                MIRValueFact f;
                if (int_info(value_type(res), info)) {
                    f.range = MIRIntRange::constant_raw(bits, info.is_unsigned, info.bits);
                    f.nonzero = !f.range.contains_zero();
                    f.known_constant = true;
                }
                set_value(st, res, f);
                break;
            }
            case MIROpcode::ConstBool: {
                if (!has_result) break;
                uint64_t bits = 0;
                operand_const_bits(inst, 0, bits);
                MIRIntTypeInfo info;
                MIRValueFact f;
                if (int_info(value_type(res), info)) {
                    f.range = MIRIntRange::constant_u64(bits != 0 ? 1 : 0,
                                                        info.is_unsigned, info.bits);
                } else {
                    f.range = MIRIntRange::constant_u64(bits != 0 ? 1 : 0, true, 1);
                }
                f.known_constant = true;
                f.nonzero = bits != 0;
                set_value(st, res, f);
                break;
            }
            case MIROpcode::ConstNull: {
                if (!has_result) break;
                MIRValueFact f;
                f.is_null = true;
                f.known_constant = true;
                set_value(st, res, f);
                break;
            }
            case MIROpcode::ConstString: {
                if (!has_result) break;
                MIRValueFact f;
                f.nonnull = true;
                f.nonzero = true;
                set_value(st, res, f);
                break;
            }
            case MIROpcode::ConstFloat:
            case MIROpcode::ConstDouble: {
                if (has_result) set_value(st, res, default_fact_for_type(value_type(res)));
                break;
            }
            case MIROpcode::GlobalAddr: {
                if (!has_result) break;
                MIRValueFact f;
                f.nonnull = true;
                f.nonzero = true;
                const MIROperand* sym = operand_at(function, inst, 0);
                if (sym && sym->kind() == MIROperandKind::Symbol &&
                    sym->id < module.symbols.size()) {
                    const MIRSymbolRecord rec = module.symbols.get(sym->id);
                    if (rec.type != MIR_INVALID_ID && rec.type < module.types.size()) {
                        const uint32_t a = module.types.get(rec.type).alignment;
                        if (a > 0 && is_power_of_two_u32(a)) f.alignment = a;
                    }
                }
                set_value(st, res, f);
                break;
            }
            case MIROpcode::FunctionAddr: {
                if (!has_result) break;
                MIRValueFact f;
                f.nonnull = true;
                f.nonzero = true;
                set_value(st, res, f);
                break;
            }
            case MIROpcode::Param: {
                if (!has_result) break;
                set_value(st, res, fact_for_param(value_type(res)));
                break;
            }
            case MIROpcode::Load: {
                if (!has_result) break;
                const MIROperand* base = operand_at(function, inst, 0);
                MIRValueFact f = default_fact_for_type(value_type(res));
                if (base && base->kind() == MIROperandKind::Place &&
                    inst.operand_count == 2) {
                    const PlaceId p = base->id;
                    if (p < function.places.size()) {
                        const MIRPlaceFact* pf = st.find_place(p);
                        const ValueId old_source =
                            pf ? pf->source_value : MIR_INVALID_ID;
                        f = fact_for_place(st, p);
                        set_value(st, res, f);
                        // The place now holds the freshly loaded value, so
                        // guard refinements of `res` flow back into the place.
                        set_place(st, p, f, res);
                        // Link a reload to the value the place held if the old
                        // value already participates in the constraint graph
                        // (e.g. a loop condition's guard value). Equality is a
                        // pair of zero-weight difference edges, so guards on
                        // either load refine the other and the place.
                        if (old_source != MIR_INVALID_ID && old_source != res &&
                            st.diff.find_node(old_source) >= 0) {
                            MIRIntTypeInfo oi, ri;
                            if (int_info(value_type(old_source), oi) &&
                                int_info(value_type(res), ri) &&
                                oi.is_unsigned == ri.is_unsigned && ensure_diff_node(st, res)) {
                                MIRDiffState snapshot = st.diff;
                                bool ok = st.diff.add_constraint(res, old_source, 0) &&
                                          st.diff.add_constraint(old_source, res, 0);
                                if (ok) ok = stabilize(st);
                                if (!ok) {
                                    st.diff = snapshot;
                                    st.infeasible = false;
                                }
                            }
                        }
                        break;
                    }
                }
                set_value(st, res, f);
                break;
            }
            case MIROpcode::Store: {
                const MIROperand* o0 = operand_at(function, inst, 0);
                if (!o0) break;
                if (inst.operand_count == 2 && o0->kind() == MIROperandKind::Place) {
                    const MIROperand* o1 = operand_at(function, inst, 1);
                    const PlaceId p = o0->id;
                    if (p < function.places.size()) {
                        MIRValueFact f;
                        ValueId src_val = MIR_INVALID_ID;
                        if (o1 && o1->kind() == MIROperandKind::Value) {
                            src_val = o1->id;
                            f = fact_for_value_at(st, src_val);
                        } else if (o1 && o1->kind() == MIROperandKind::Place) {
                            f = fact_for_place(st, o1->id);
                            const MIRPlaceFact* sp = st.find_place(o1->id);
                            if (sp) src_val = sp->source_value;
                        } else {
                            f = default_fact_for_type(place_type(p));
                        }
                        set_place(st, p, f, src_val);
                    }
                } else {
                    // field/element/indirect store may alias any place
                    clear_places(st);
                }
                break;
            }
            case MIROpcode::Assign:
            case MIROpcode::CopyInit:
            case MIROpcode::MoveInit: {
                const PlaceId p = operand_place(inst, 0);
                const MIROperand* src = operand_at(function, inst, 1);
                if (p != MIR_INVALID_ID && p < function.places.size() && src) {
                    MIRValueFact f = default_fact_for_type(place_type(p));
                    ValueId src_val = MIR_INVALID_ID;
                    if (src->kind() == MIROperandKind::Value) {
                        src_val = src->id;
                        f = fact_for_value_at(st, src_val);
                    } else if (src->kind() == MIROperandKind::Place) {
                        f = fact_for_place(st, src->id);
                        const MIRPlaceFact* sp = st.find_place(src->id);
                        if (sp) src_val = sp->source_value;
                    }
                    set_place(st, p, f, src_val);
                } else if (p != MIR_INVALID_ID) {
                    clear_places(st);
                }
                break;
            }
            case MIROpcode::Copy:
            case MIROpcode::Move: {
                if (!has_result) break;
                const MIROperand* src = operand_at(function, inst, 0);
                MIRValueFact f = default_fact_for_type(value_type(res));
                if (src && src->kind() == MIROperandKind::Value) {
                    f = fact_for_value_at(st, src->id);
                } else if (src && src->kind() == MIROperandKind::Place) {
                    f = fact_for_place(st, src->id);
                }
                set_value(st, res, f);
                if (op == MIROpcode::Move && src && src->kind() == MIROperandKind::Place) {
                    erase_place(st, src->id);
                }
                break;
            }
            case MIROpcode::Init:
            case MIROpcode::Drop:
            case MIROpcode::Destroy:
            case MIROpcode::MemCpy:
            case MIROpcode::MemSet:
                clear_places(st);
                break;
            case MIROpcode::SetDrop:
            case MIROpcode::MoveOut:
            case MIROpcode::StorageDead: {
                const PlaceId p = operand_place(inst, 0);
                if (p != MIR_INVALID_ID) erase_place(st, p);
                break;
            }
            case MIROpcode::StorageLive:
                break;
            case MIROpcode::Unary: {
                if (!has_result) break;
                const MIROperand* a = operand_at(function, inst, 0);
                uint64_t op_bits = 0;
                if (!a || a->kind() != MIROperandKind::Value ||
                    !operand_const_bits(inst, 1, op_bits)) {
                    set_value(st, res, default_fact_for_type(value_type(res)));
                    break;
                }
                const auto uop = static_cast<MIRUnaryOp>(op_bits);
                const MIRValueFact src = fact_for_value_at(st, a->id);
                MIRValueFact f;
                MIRIntTypeInfo tinfo;
                if (!int_info(value_type(res), tinfo)) {
                    set_value(st, res, f);
                    break;
                }
                if (uop == MIRUnaryOp::Plus) {
                    f = src;
                } else if (uop == MIRUnaryOp::Neg) {
                    if (!int_info(value_type(a->id), tinfo)) {
                        break;
                    }
                    tinfo = MIRIntTypeInfo{};
                    int_info(value_type(res), tinfo);
                    if (src.range.kind == MIRIntRange::Kind::Interval &&
                        src.range.is_constant()) {
                        f.range = MIRIntRange::constant_raw(
                            uint64_t(0) - src.range.lo_bits, tinfo.is_unsigned, tinfo.bits);
                        f.known_constant = true;
                        f.nonzero = !f.range.contains_zero();
                    } else if (miri_neg_would_not_overflow(src.range, tinfo)) {
                        if (tinfo.is_unsigned) {
                            f.range = make_unsigned_interval(0, 0, tinfo.bits);
                        } else {
                            const int64_t lo = bits_to_i64(src.range.lo_bits);
                            const int64_t hi = bits_to_i64(src.range.hi_bits);
                            f.range = make_signed_interval(-hi, -lo, tinfo.bits);
                        }
                        f.nonzero = src.nonzero;
                    } else {
                        f.range = MIRIntRange::full(tinfo.is_unsigned, tinfo.bits);
                    }
                } else if (uop == MIRUnaryOp::Not) {
                    // logical not yields 0/1
                    const int tr = truth_of(st, a->id);
                    uint64_t val = 0;
                    if (tr >= 0) val = tr == 0 ? 1 : 0;
                    if (int_info(value_type(res), tinfo)) {
                        f.range = MIRIntRange::constant_u64(val, tinfo.is_unsigned, tinfo.bits);
                    } else {
                        f.range = MIRIntRange::constant_u64(val, true, 1);
                    }
                    if (tr >= 0) f.known_constant = true;
                    f.nonzero = val != 0;
                } else if (uop == MIRUnaryOp::BitNot) {
                    if (src.range.kind == MIRIntRange::Kind::Interval) {
                        if (src.range.is_constant()) {
                            const uint64_t raw = ~src.range.lo_bits;
                            f.range = MIRIntRange::constant_raw(raw, tinfo.is_unsigned, tinfo.bits);
                            f.known_constant = true;
                        } else {
                            const uint64_t mask = width_mask(tinfo.bits);
                            if (tinfo.is_unsigned) {
                                const uint64_t lo = (~src.range.hi_bits) & mask;
                                const uint64_t hi = (~src.range.lo_bits) & mask;
                                f.range = make_unsigned_interval(lo, hi, tinfo.bits);
                            } else {
                                const int64_t slo = bits_to_i64(src.range.lo_bits);
                                const int64_t shi = bits_to_i64(src.range.hi_bits);
                                const int64_t tmin = bits_to_i64(type_min_bits(false, tinfo.bits));
                                const int64_t tmax = bits_to_i64(type_max_bits(false, tinfo.bits));
                                if (slo == tmin) {
                                    f.range = MIRIntRange::full(false, tinfo.bits);
                                } else {
                                    const int64_t lo = -shi - 1;
                                    const int64_t hi = -slo - 1;
                                    if (lo < tmin || hi > tmax) {
                                        f.range = MIRIntRange::full(false, tinfo.bits);
                                    } else {
                                        f.range = make_signed_interval(lo, hi, tinfo.bits);
                                    }
                                }
                            }
                            f.nonzero = !f.range.contains_zero();
                        }
                    } else {
                        f.range = MIRIntRange::full(tinfo.is_unsigned, tinfo.bits);
                    }
                }
                if (f.range.kind == MIRIntRange::Kind::Top && tinfo.known) {
                    f.range = MIRIntRange::full(tinfo.is_unsigned, tinfo.bits);
                }
                f.known_constant = f.range.is_constant();
                set_value(st, res, f);
                break;
            }
            case MIROpcode::Binary: {
                if (!has_result) break;
                const MIROperand* a = operand_at(function, inst, 0);
                const MIROperand* b = operand_at(function, inst, 1);
                uint64_t op_bits = 0;
                if (!a || !b || a->kind() != MIROperandKind::Value ||
                    b->kind() != MIROperandKind::Value ||
                    !operand_const_bits(inst, 2, op_bits)) {
                    set_value(st, res, default_fact_for_type(value_type(res)));
                    break;
                }
                const auto bop = static_cast<MIRBinaryOp>(op_bits);
                MIRIntTypeInfo rt;
                if (!int_info(value_type(res), rt)) {
                    // pointer arithmetic: only identity by a constant zero is
                    // propagated; otherwise unknown.
                    MIRValueFact f;
                    if (bop == MIRBinaryOp::Add || bop == MIRBinaryOp::Sub) {
                        const bool ap = is_pointer_like(value_type(a->id));
                        const bool bp = is_pointer_like(value_type(b->id));
                        if (ap && !bp) {
                            const MIRValueFact af = fact_for_value_at(st, a->id);
                            f.nonnull = af.nonnull;
                            f.nonzero = af.nonzero;
                            f.alignment = af.alignment;
                            f.is_null = af.is_null;
                        } else if (!ap && bp && bop == MIRBinaryOp::Add) {
                            const MIRValueFact bf = fact_for_value_at(st, b->id);
                            f.nonnull = bf.nonnull;
                            f.nonzero = bf.nonzero;
                            f.alignment = bf.alignment;
                            f.is_null = bf.is_null;
                        }
                    }
                    set_value(st, res, f);
                    break;
                }
                MIRIntTypeInfo at, bt;
                const bool at_ok = int_info(value_type(a->id), at);
                const bool bt_ok = int_info(value_type(b->id), bt);
                const bool types_match = at_ok && bt_ok &&
                                         at.bits == rt.bits && bt.bits == rt.bits &&
                                         at.is_unsigned == rt.is_unsigned &&
                                         bt.is_unsigned == rt.is_unsigned;
                const MIRValueFact af = fact_for_value_at(st, a->id);
                const MIRValueFact bf = fact_for_value_at(st, b->id);
                MIRValueFact f;
                compute_binary(bop, af, bf, rt, types_match ? 1 : 0, f);
                // If both operands are constants, the exact wrapped result was
                // folded even when the mathematical result overflows the type.
                if (bop == MIRBinaryOp::Add || bop == MIRBinaryOp::Sub ||
                    bop == MIRBinaryOp::Mul) {
                    if (af.range.is_constant() && bf.range.is_constant() &&
                        af.range.bits == rt.bits && bf.range.bits == rt.bits &&
                        at_ok && bt_ok) {
                        const uint64_t ra = af.range.lo_bits;
                        const uint64_t rb = bf.range.lo_bits;
                        uint64_t raw = 0;
                        if (bop == MIRBinaryOp::Add) raw = ra + rb;
                        else if (bop == MIRBinaryOp::Sub) raw = ra - rb;
                        else raw = ra * rb;
                        f.range = MIRIntRange::constant_raw(raw, rt.is_unsigned, rt.bits);
                        f.known_constant = true;
                        f.nonzero = !f.range.contains_zero();
                    }
                }
                // Link result to a base value when the operation is an affine
                // (no-overflow) add/sub of a constant: result - x == +/-c.
                if (types_match && (bop == MIRBinaryOp::Add || bop == MIRBinaryOp::Sub) &&
                    !(af.range.is_constant() && bf.range.is_constant())) {
                    int64_t c = 0;
                    ValueId base = MIR_INVALID_ID;
                    int64_t offset = 0;
                    bool relation = false;
                    if (bop == MIRBinaryOp::Add) {
                        if (value_is_constant_i64(st, b->id, c)) {
                            base = a->id;
                            offset = c;
                            relation = true;
                        } else if (value_is_constant_i64(st, a->id, c)) {
                            base = b->id;
                            offset = c;
                            relation = true;
                        }
                    } else if (value_is_constant_i64(st, b->id, c) && c != INT64_MIN) {
                        base = a->id;
                        offset = -c;
                        relation = true;
                    }
                    if (relation) {
                        const MIRIntRange& base_r =
                            (base == a->id ? af : bf).range;
                        MIRIntRange c_r = (base == a->id ? bf : af).range;
                        bool no_ov = false;
                        if (bop == MIRBinaryOp::Add) {
                            no_ov = miri_add_would_not_overflow(base_r, c_r, rt);
                        } else {
                            // for sub, the constant is the rhs; if base==a
                            // check the actual operand ranges
                            if (base == a->id) {
                                no_ov = miri_sub_would_not_overflow(af.range, bf.range, rt);
                            } else {
                                no_ov = false;
                            }
                        }
                        if (no_ov && offset >= INT64_MIN + 1) {
                            MIRDiffState snapshot = st.diff;
                            bool ok = ensure_diff_node(st, res);
                            if (ok) ok = ensure_diff_node(st, base);
                            if (ok) {
                                // res - base <= offset ; base - res <= -offset
                                ok = st.diff.add_constraint(res, base, offset);
                                if (ok && offset != INT64_MIN) {
                                    ok = st.diff.add_constraint(base, res, -offset);
                                }
                            }
                            if (!ok) st.diff = snapshot;
                        }
                    }
                }
                if (!types_match) {
                    const MIRIntRange full = MIRIntRange::full(rt.is_unsigned, rt.bits);
                    f.range = full;
                    f.nonzero = false;
                    f.known_constant = false;
                }
                if (f.range.kind == MIRIntRange::Kind::Top) {
                    f.range = MIRIntRange::full(rt.is_unsigned, rt.bits);
                }
                if (f.range.kind == MIRIntRange::Kind::Interval) {
                    f.known_constant = f.range.is_constant();
                    if (!f.range.contains_zero()) f.nonzero = true;
                }
                set_value(st, res, f);
                stabilize(st);
                break;
            }
            case MIROpcode::Compare: {
                if (!has_result) break;
                const MIROperand* a = operand_at(function, inst, 0);
                const MIROperand* b = operand_at(function, inst, 1);
                uint64_t pred_bits = 0;
                MIRIntTypeInfo rt;
                int_info(value_type(res), rt);
                MIRValueFact f;
                int known = -1;
                if (a && b && a->kind() == MIROperandKind::Value &&
                    b->kind() == MIROperandKind::Value &&
                    operand_const_bits(inst, 2, pred_bits)) {
                    const auto pred = static_cast<MIRBinaryOp>(pred_bits);
                    const MIRValueFact af = fact_for_value_at(st, a->id);
                    const MIRValueFact bf = fact_for_value_at(st, b->id);
                    MIRIntTypeInfo ai, bi;
                    const bool ai_ok = int_info(value_type(a->id), ai);
                    const bool bi_ok = int_info(value_type(b->id), bi);
                    if (ai_ok && bi_ok && af.range.is_constant() && bf.range.is_constant() &&
                        ai.is_unsigned == bi.is_unsigned &&
                        ai.bits == bi.bits) {
                        int cmpres = 0;
                        if (ai.is_unsigned) {
                            const uint64_t x = af.range.lo_bits;
                            const uint64_t y = bf.range.lo_bits;
                            cmpres = x < y ? -1 : (x > y ? 1 : 0);
                        } else {
                            const int64_t x = bits_to_i64(af.range.lo_bits);
                            const int64_t y = bits_to_i64(bf.range.lo_bits);
                            cmpres = x < y ? -1 : (x > y ? 1 : 0);
                        }
                        switch (pred) {
                            case MIRBinaryOp::Eq: known = cmpres == 0; break;
                            case MIRBinaryOp::Ne: known = cmpres != 0; break;
                            case MIRBinaryOp::Lt: known = cmpres < 0; break;
                            case MIRBinaryOp::Le: known = cmpres <= 0; break;
                            case MIRBinaryOp::Gt: known = cmpres > 0; break;
                            case MIRBinaryOp::Ge: known = cmpres >= 0; break;
                            default: break;
                        }
                    } else if (is_pointer_like(value_type(a->id)) ||
                               is_pointer_like(value_type(b->id))) {
                        const bool lnull = is_null_operand(st, a->id);
                        const bool rnull = is_null_operand(st, b->id);
                        if ((pred == MIRBinaryOp::Eq || pred == MIRBinaryOp::Ne) &&
                            (lnull || rnull)) {
                            if (lnull && rnull) {
                                known = pred == MIRBinaryOp::Eq ? 1 : 0;
                            } else {
                                ValueId pv = lnull ? b->id : a->id;
                                const MIRValueFact& pf = fact_for_value_at(st, pv);
                                if (pf.nonnull) {
                                    known = pred == MIRBinaryOp::Eq ? 0 : 1;
                                }
                            }
                        }
                    }
                }
                if (rt.known) {
                    if (known >= 0) {
                        f.range = MIRIntRange::constant_u64(known ? 1 : 0,
                                                            rt.is_unsigned, rt.bits);
                        f.known_constant = true;
                        f.nonzero = known == 1;
                    } else {
                        const uint64_t max_bool = 1;
                        MIRIntRange one = make_unsigned_interval(0, max_bool, rt.bits);
                        if (rt.is_unsigned) {
                            one = make_unsigned_interval(0, std::min<uint64_t>(1,
                                type_max_bits(true, rt.bits)), rt.bits);
                        } else {
                            one = make_signed_interval(0, 1, rt.bits);
                        }
                        f.range = one;
                    }
                } else {
                    f.range = MIRIntRange::constant_u64(known >= 0 ? (known ? 1 : 0) : 0,
                                                        true, 1);
                    if (known >= 0) f.known_constant = true;
                }
                set_value(st, res, f);
                break;
            }
            case MIROpcode::Cast: {
                if (!has_result) break;
                const MIROperand* a = operand_at(function, inst, 0);
                if (!a || a->kind() != MIROperandKind::Value) {
                    set_value(st, res, default_fact_for_type(value_type(res)));
                    break;
                }
                const MIRValueFact src = fact_for_value_at(st, a->id);
                bool value_preserving = false;
                MIRValueFact f = cast_fact(src, value_type(a->id), value_type(res),
                                           value_preserving);
                set_value(st, res, f);
                if (value_preserving && f.range.kind == MIRIntRange::Kind::Interval) {
                    MIRIntTypeInfo si, di;
                    if (int_info(value_type(a->id), si) && int_info(value_type(res), di)) {
                        MIRDiffState snapshot = st.diff;
                        bool ok = ensure_diff_node(st, res) && ensure_diff_node(st, a->id);
                        if (ok) ok = st.diff.add_constraint(res, a->id, 0);
                        if (ok) ok = st.diff.add_constraint(a->id, res, 0);
                        if (!ok) st.diff = snapshot;
                        else stabilize(st);
                    }
                }
                break;
            }
            case MIROpcode::Select: {
                if (!has_result) break;
                const MIROperand* c = operand_at(function, inst, 0);
                const MIROperand* t = operand_at(function, inst, 1);
                const MIROperand* e = operand_at(function, inst, 2);
                MIRValueFact f;
                if (c && t && e && c->kind() == MIROperandKind::Value &&
                    t->kind() == MIROperandKind::Value &&
                    e->kind() == MIROperandKind::Value) {
                    auto normalize_branch = [&](ValueId bid) -> MIRValueFact {
                        MIRValueFact bf = fact_for_value_at(st, bid);
                        MIRIntTypeInfo ri, bi;
                        if (int_info(value_type(res), ri) &&
                            int_info(value_type(bid), bi) &&
                            (ri.is_unsigned != bi.is_unsigned || ri.bits != bi.bits)) {
                            bool vp = false;
                            bf = cast_fact(bf, value_type(bid), value_type(res), vp);
                        } else if (is_pointer_like(value_type(res)) &&
                                   !is_pointer_like(value_type(bid))) {
                            bf = MIRValueFact{};
                        } else if (!is_pointer_like(value_type(res)) &&
                                   is_pointer_like(value_type(bid))) {
                            bf = default_fact_for_type(value_type(res));
                        }
                        return bf;
                    };
                    const int tr = truth_of(st, c->id);
                    if (tr == 1) {
                        f = normalize_branch(t->id);
                    } else if (tr == 0) {
                        f = normalize_branch(e->id);
                    } else {
                        const MIRValueFact tf = normalize_branch(t->id);
                        const MIRValueFact ef = normalize_branch(e->id);
                        f = join_fact(tf, ef);
                    }
                } else {
                    f = default_fact_for_type(value_type(res));
                }
                if (f.range.kind == MIRIntRange::Kind::Top) {
                    MIRIntTypeInfo ri;
                    if (int_info(value_type(res), ri)) {
                        f.range = MIRIntRange::full(ri.is_unsigned, ri.bits);
                    }
                }
                set_value(st, res, f);
                break;
            }
            case MIROpcode::SizeOf:
            case MIROpcode::AlignOf: {
                if (!has_result) break;
                const MIROperand* t = operand_at(function, inst, 0);
                MIRIntTypeInfo ri;
                MIRValueFact f;
                if (int_info(value_type(res), ri)) {
                    f.range = MIRIntRange::full(ri.is_unsigned, ri.bits);
                }
                if (t && t->type() != MIR_INVALID_ID && t->type() < module.types.size()) {
                    const MIRTypeRecord& rec = module.types.get(t->type());
                    const bool known = op == MIROpcode::SizeOf
                                           ? (rec.kind != MIRTypeKind::Opaque ||
                                              rec.size != 0)
                                           : (rec.alignment != 0);
                    if (known && ri.known) {
                        const uint64_t v = op == MIROpcode::SizeOf ? rec.size : rec.alignment;
                        f.range = MIRIntRange::constant_u64(v, ri.is_unsigned, ri.bits);
                        f.known_constant = true;
                        f.nonzero = v != 0;
                    }
                }
                set_value(st, res, f);
                break;
            }
            case MIROpcode::OffsetOf: {
                if (!has_result) break;
                const MIROperand* t = operand_at(function, inst, 0);
                const MIROperand* fld = operand_at(function, inst, 1);
                MIRIntTypeInfo ri;
                MIRValueFact f;
                if (int_info(value_type(res), ri)) {
                    f.range = MIRIntRange::full(ri.is_unsigned, ri.bits);
                }
                if (t && fld && fld->kind() == MIROperandKind::Constant &&
                    fld->id < module.constants.size() &&
                    t->type() != MIR_INVALID_ID && t->type() < module.types.size() &&
                    ri.known) {
                    const MIRTypeRecord& rec = module.types.get(t->type());
                    const MIRConstant& c = module.constants.get(fld->id);
                    if (c.kind == MIRConstantKind::String) {
                        const std::string_view fname = module.constants.data.text(c.data_offset);
                        for (uint32_t i = 0; i < rec.data_count; ++i) {
                            const MIRFieldInfo* fi = module.types.field_of(t->type(), i);
                            if (!fi) continue;
                            if (module.types.field_name_view(*fi) == fname) {
                                f.range = MIRIntRange::constant_u64(fi->offset,
                                                                    ri.is_unsigned, ri.bits);
                                f.known_constant = true;
                                f.nonzero = fi->offset != 0;
                                break;
                            }
                        }
                    }
                }
                set_value(st, res, f);
                break;
            }
            case MIROpcode::AddressOf: {
                if (!has_result) break;
                const PlaceId p = operand_place(inst, 0);
                MIRValueFact f;
                f.nonnull = true;
                f.nonzero = true;
                if (p != MIR_INVALID_ID && p < function.places.size()) {
                    const uint32_t a = type_alignment(place_type(p));
                    if (a > 0) f.alignment = a;
                }
                set_value(st, res, f);
                break;
            }
            case MIROpcode::Gep:
            case MIROpcode::IndexAddr: {
                if (!has_result) break;
                MIRValueFact f;
                const MIROperand* base = operand_at(function, inst, 0);
                bool index_all_zero = true;
                bool has_index = false;
                for (uint32_t i = 1; i < inst.operand_count; ++i) {
                    const MIROperand* idx = operand_at(function, inst, i);
                    if (!idx || idx->kind() != MIROperandKind::Value) continue;
                    has_index = true;
                    if (!value_is_zero(st, idx->id)) index_all_zero = false;
                }
                const uint32_t a_override =
                    (res < function.values.size()) ? function.values[res].alignment : 0;
                TypeId at = value_type(res);
                if (op == MIROpcode::Gep && is_pointer_like(at)) {
                    at = module.types.get(at).element;
                }
                const uint32_t elem_align = a_override != 0 ? a_override : type_alignment(at);
                if (base) {
                    if (base->kind() == MIROperandKind::Place) {
                        if (index_all_zero || op == MIROpcode::Gep) {
                            f.nonnull = true;
                            f.nonzero = true;
                        }
                        // A place-derived element address keeps the element
                        // alignment; a dynamic index on a local array is only
                        // claimed nonnull when known zero.
                        if (index_all_zero) {
                            const uint32_t pa = type_alignment(place_type(base->id));
                            f.alignment = a_override != 0 ? a_override
                                            : (pa != 0 ? gcd_u32(pa, elem_align != 0 ? elem_align : 1)
                                                       : 0);
                        } else if (op == MIROpcode::IndexAddr && elem_align != 0) {
                            // element addressing in an array/place: stride is a
                            // multiple of the element alignment
                            f.alignment = elem_align;
                        }
                    } else if (base->kind() == MIROperandKind::Value) {
                        const MIRValueFact bf = fact_for_value_at(st, base->id);
                        if (bf.nonnull && (!has_index || index_all_zero)) {
                            f.nonnull = true;
                            f.nonzero = true;
                        }
                        f.is_null = bf.is_null;
                        // Unknown pointer alignment cannot prove element
                        // alignment; arbitrary pointer arithmetic only keeps
                        // the base alignment for zero offsets.
                        if (bf.alignment != 0) {
                            f.alignment = index_all_zero
                                              ? bf.alignment
                                              : gcd_u32(bf.alignment,
                                                        elem_align != 0 ? elem_align : 1);
                        }
                    }
                }
                set_value(st, res, f);
                break;
            }
            case MIROpcode::FieldAddr: {
                if (!has_result) break;
                MIRValueFact f;
                const MIROperand* base = operand_at(function, inst, 0);
                const uint32_t a_override =
                    (res < function.values.size()) ? function.values[res].alignment : 0;
                const uint32_t field_align =
                    a_override != 0 ? a_override : type_alignment(value_type(res));
                if (base) {
                    if (base->kind() == MIROperandKind::Place) {
                        f.nonnull = true;
                        f.nonzero = true;
                        if (field_align != 0) f.alignment = field_align;
                    } else if (base->kind() == MIROperandKind::Value) {
                        const MIRValueFact bf = fact_for_value_at(st, base->id);
                        f.nonnull = bf.nonnull;
                        f.nonzero = bf.nonzero || bf.nonnull;
                        f.is_null = bf.is_null;
                        if (bf.alignment != 0 && field_align != 0) {
                            f.alignment = a_override != 0 ? 1 : gcd_u32(bf.alignment, field_align);
                        }
                    }
                }
                set_value(st, res, f);
                break;
            }
            case MIROpcode::Borrow:
            case MIROpcode::BorrowMut: {
                if (!has_result) break;
                const MIROperand* a = operand_at(function, inst, 0);
                MIRValueFact f;
                if (a && a->kind() == MIROperandKind::Value) {
                    f = fact_for_value_at(st, a->id);
                }
                if (is_pointer_like(value_type(res))) {
                    f.nonzero = f.nonzero || f.nonnull;
                }
                set_value(st, res, f);
                break;
            }
            case MIROpcode::Call:
            case MIROpcode::CallIndirect:
            case MIROpcode::DynamicCall:
            case MIROpcode::InlineAsm:
            case MIROpcode::AsyncAwait:
            case MIROpcode::AsyncFrameAlloc:
            case MIROpcode::AtomicLoad:
            case MIROpcode::AtomicStore:
            case MIROpcode::AtomicCmpXchg:
            case MIROpcode::AtomicRMW:
            case MIROpcode::AtomicFence: {
                clear_places(st);
                if (has_result) set_value(st, res, default_fact_for_type(value_type(res)));
                break;
            }
            case MIROpcode::AsyncFinish:
            case MIROpcode::AsyncRampFinish:
            case MIROpcode::Return:
            case MIROpcode::Unreachable:
            case MIROpcode::Throw:
            case MIROpcode::Br:
            case MIROpcode::CondBr:
            case MIROpcode::Switch:
            case MIROpcode::Count:
                break;
        }
    }

    uint32_t terminator_index(const MIRBlock& block) const {
        const uint32_t n = static_cast<uint32_t>(function.instructions.size());
        if (block.inst_start == MIR_INVALID_ID || block.inst_start >= n) return MIR_INVALID_ID;
        uint32_t end = block.inst_start + block.inst_count;
        if (end >= n) end = n - 1;
        if (end >= block.inst_start && is_terminator(function.instructions[end].opcode())) {
            return end;
        }
        // fallback: scan the non-empty range for a terminator
        const uint32_t scan_end = std::min<uint32_t>(n, block.inst_start + block.inst_count + 1);
        for (uint32_t ii = block.inst_start; ii < scan_end; ++ii) {
            if (is_terminator(function.instructions[ii].opcode())) return ii;
        }
        return MIR_INVALID_ID;
    }

    // Edge state for a condition truth, returns false if unreachable.
    bool edge_state(const MIRRangeState& in, ValueId cond, bool truth,
                    MIRRangeState& out) const {
        out = in;
        if (out.infeasible) return false;
        if (!apply_condition(out, cond, truth)) return false;
        return !out.infeasible;
    }
};

// ── hashing ─────────────────────────────────────────────────────────────────

inline void hash_mix(uint64_t& h, uint64_t v) {
    h ^= v;
    h *= 1099511628211ull;
}

uint64_t hash_fact(uint64_t h, const MIRValueFact& f) {
    hash_mix(h, static_cast<uint64_t>(f.range.kind));
    hash_mix(h, static_cast<uint64_t>(f.range.is_unsigned));
    hash_mix(h, f.range.bits);
    hash_mix(h, f.range.lo_bits);
    hash_mix(h, f.range.hi_bits);
    hash_mix(h, f.nonzero ? 1u : 0u);
    hash_mix(h, f.nonnull ? 1u : 0u);
    hash_mix(h, f.is_null ? 1u : 0u);
    hash_mix(h, f.alignment);
    hash_mix(h, f.known_constant ? 1u : 0u);
    return h;
}

uint64_t hash_state(uint64_t h, const MIRRangeState& st) {
    hash_mix(h, st.infeasible ? 1u : 0u);
    hash_mix(h, st.values.size());
    for (const auto& e : st.values) {
        hash_mix(h, e.first);
        h = hash_fact(h, e.second);
    }
    hash_mix(h, st.places.size());
    for (const auto& e : st.places) {
        hash_mix(h, e.first);
        hash_mix(h, e.second.source_value);
        h = hash_fact(h, e.second.fact);
    }
    hash_mix(h, st.diff.nodes.size());
    for (ValueId v : st.diff.nodes) hash_mix(h, v);
    hash_mix(h, st.diff.bounds.size());
    for (int64_t b : st.diff.bounds) hash_mix(h, static_cast<uint64_t>(b));
    return h;
}

} // namespace

// ── compute_range_facts ─────────────────────────────────────────────────────

void compute_range_facts(const MIRModule& module, const MIRFunction& function,
                         MIRRangeFacts& out,
                         const MIRRangeAnalysisOptions& options) {
    const auto start = std::chrono::steady_clock::now();
    out = MIRRangeFacts{};
    out.options = options;
    const uint32_t nblock = static_cast<uint32_t>(function.blocks.size());
    const uint32_t ninst = static_cast<uint32_t>(function.instructions.size());
    const uint32_t nval = static_cast<uint32_t>(function.values.size());
    out.values.assign(nval, MIRValueFact::unknown());
    out.blocks.assign(nblock, MIRRangeBlockInfo{});
    out.block_of_inst.assign(ninst, MIR_INVALID_ID);
    out.stats.blocks = nblock;
    out.stats.instructions = ninst;
    out.stats.values = nval;

    RangeCtx ctx(module, function, options);
    ctx.stats.blocks = nblock;
    ctx.stats.instructions = ninst;
    ctx.stats.values = nval;

    // map block id -> index (normally identical)
    std::vector<uint32_t> index_of_block(nblock, MIR_INVALID_ID);
    for (uint32_t bi = 0; bi < nblock; ++bi) {
        const BlockId id = function.blocks[bi].id;
        if (id < nblock) index_of_block[id] = bi;
        const MIRBlockRange r = block_range(function, function.blocks[bi]);
        for (uint32_t ii = r.begin; ii < r.end; ++ii) {
            if (ii < out.block_of_inst.size() && out.block_of_inst[ii] == MIR_INVALID_ID) {
                out.block_of_inst[ii] = bi;
            }
        }
    }

    uint32_t entry_index = MIR_INVALID_ID;
    if (function.entry_block < nblock) {
        entry_index = function.entry_block;
        if (index_of_block[entry_index] != MIR_INVALID_ID) {
            entry_index = index_of_block[entry_index];
        }
    }
    if (entry_index == MIR_INVALID_ID) {
        out.bailed_out = true;
        out.stats.elapsed_nanoseconds = static_cast<uint64_t>(
            std::chrono::duration_cast<std::chrono::nanoseconds>(
                std::chrono::steady_clock::now() - start).count());
        out.computed = true;
        return;
    }

    std::vector<MIRRangeState> block_entry(nblock);
    std::vector<MIRRangeState> block_exit(nblock);
    std::vector<uint8_t> has_entry(nblock, 0);
    std::vector<uint8_t> has_exit(nblock, 0);
    std::vector<uint32_t> update_count(nblock, 0);
    std::vector<uint32_t> queued(nblock, 0);
    std::vector<uint8_t> loop_header(nblock, 0);
    std::vector<uint32_t> worklist;
    worklist.reserve(nblock * 2 + 4);

    // Only loop headers (targets of DFS backedges) are widened/capped; other
    // blocks are acyclic per iteration and inherit the header's finite state.
    {
        std::vector<std::vector<uint32_t>> succ(nblock);
        for (uint32_t bi = 0; bi < nblock; ++bi) {
            const uint32_t term_ii = ctx.terminator_index(function.blocks[bi]);
            if (term_ii == MIR_INVALID_ID || term_ii >= ninst) continue;
            const MIRInstruction& term = function.instructions[term_ii];
            for (uint32_t oi = 0; oi < term.operand_count; ++oi) {
                const MIROperand* op = operand_at(function, term, oi);
                if (!op || op->kind() != MIROperandKind::Block) continue;
                uint32_t tbi = op->id < nblock ? index_of_block[op->id] : MIR_INVALID_ID;
                if (tbi == MIR_INVALID_ID) tbi = op->id < nblock ? op->id : MIR_INVALID_ID;
                if (tbi == MIR_INVALID_ID || tbi >= nblock) continue;
                if (std::find(succ[bi].begin(), succ[bi].end(), tbi) == succ[bi].end()) {
                    succ[bi].push_back(tbi);
                }
            }
        }
        std::vector<uint8_t> visit(nblock, 0);
        std::vector<std::pair<uint32_t, size_t>> stack;
        if (entry_index < nblock) {
            visit[entry_index] = 1;
            stack.emplace_back(entry_index, 0);
        }
        while (!stack.empty()) {
            auto& frame = stack.back();
            const uint32_t u = frame.first;
            if (frame.second < succ[u].size()) {
                const uint32_t v = succ[u][frame.second++];
                if (visit[v] == 0) {
                    visit[v] = 1;
                    stack.emplace_back(v, 0);
                } else if (visit[v] == 1) {
                    loop_header[v] = 1;
                }
            } else {
                visit[u] = 2;
                stack.pop_back();
            }
        }
    }

    auto enqueue = [&](uint32_t bi) {
        if (bi >= nblock || queued[bi]) return;
        queued[bi] = 1;
        worklist.push_back(bi);
    };

    // Start from a single empty state at the entry block.
    {
        MIRRangeState initial;
        initial.diff.reset();
        block_entry[entry_index] = initial;
        has_entry[entry_index] = 1;
        enqueue(entry_index);
    }

    size_t wl_head = 0;
    while (wl_head < worklist.size()) {
        if (++ctx.stats.worklist_pops > options.max_pops) {
            out.bailed_out = true;
            break;
        }
        const uint32_t bi = worklist[wl_head++];
        queued[bi] = 0;
        if (bi >= nblock || !has_entry[bi]) continue;
        if (block_entry[bi].infeasible) {
            block_exit[bi] = block_entry[bi];
            has_exit[bi] = 1;
            continue;
        }
        const MIRBlock& block = function.blocks[bi];
        const MIRBlockRange range = block_range(function, block);
        uint32_t term_ii = ctx.terminator_index(block);
        if (term_ii == MIR_INVALID_ID || term_ii >= ninst || term_ii < range.begin) {
            // malformed block: conservatively process only non-terminators and
            // stop propagation.
            MIRRangeState st = block_entry[bi];
            for (uint32_t ii = range.begin; ii < range.end && ii < ninst; ++ii) {
                if (is_terminator(function.instructions[ii].opcode())) break;
                ctx.transfer_inst(st, ii);
            }
            block_exit[bi] = st;
            has_exit[bi] = 1;
            continue;
        }
        MIRRangeState st = block_entry[bi];
        for (uint32_t ii = range.begin; ii < term_ii && ii < ninst; ++ii) {
            if (is_terminator(function.instructions[ii].opcode())) break;
            ctx.transfer_inst(st, ii);
            if (st.infeasible) break;
        }
        block_exit[bi] = st;
        has_exit[bi] = 1;
        if (st.infeasible) continue;

        const MIRInstruction& term = function.instructions[term_ii];

        auto propagate = [&](BlockId target_id, const MIRRangeState& incoming) {
            if (incoming.infeasible) return;
            if (target_id >= nblock) return;
            uint32_t tbi = index_of_block[target_id];
            if (tbi == MIR_INVALID_ID) tbi = target_id;
            if (tbi >= nblock) return;
            if (out.bailed_out) return;
            if (!has_entry[tbi]) {
                block_entry[tbi] = incoming;
                has_entry[tbi] = 1;
                ++update_count[tbi];
                ++ctx.stats.join_updates;
                enqueue(tbi);
                return;
            }
            MIRRangeState joined = ctx.join_states(block_entry[tbi], incoming);
            if (joined.infeasible) return;
            if (joined == block_entry[tbi]) return;
            ++update_count[tbi];
            const uint32_t uc = update_count[tbi];
            MIRRangeState next = joined;
            if (loop_header[tbi]) {
                if (uc > options.max_block_updates) {
                    next = ctx.top_state();
                    ++ctx.stats.capped_blocks;
                } else if (uc > options.join_threshold) {
                    next = ctx.widen_state(block_entry[tbi], joined);
                    ++ctx.stats.widen_events;
                    ++ctx.stats.widened_blocks;
                }
            }
            if (!(next == block_entry[tbi])) {
                block_entry[tbi] = std::move(next);
                ++ctx.stats.join_updates;
                enqueue(tbi);
            }
        };

        switch (term.opcode()) {
            case MIROpcode::Br: {
                const MIROperand* b = operand_at(function, term, 0);
                if (b && b->kind() == MIROperandKind::Block) propagate(b->id, st);
                break;
            }
            case MIROpcode::CondBr: {
                const MIROperand* c = operand_at(function, term, 0);
                const MIROperand* tb = operand_at(function, term, 1);
                const MIROperand* eb = operand_at(function, term, 2);
                if (!c || !tb || !eb || c->kind() != MIROperandKind::Value ||
                    tb->kind() != MIROperandKind::Block ||
                    eb->kind() != MIROperandKind::Block) {
                    break;
                }
                MIRRangeState ts, es;
                if (ctx.edge_state(st, c->id, true, ts)) propagate(tb->id, ts);
                if (ctx.edge_state(st, c->id, false, es)) propagate(eb->id, es);
                break;
            }
            case MIROpcode::Switch: {
                const MIROperand* scrut = operand_at(function, term, 0);
                // propagate conservatively to every block operand (except the
                // scrutinee itself); a constant scrutinee can prune to matching
                // constant cases only when case operands are values/constants.
                if (!scrut) break;
                for (uint32_t i = 1; i < term.operand_count; ++i) {
                    const MIROperand* op = operand_at(function, term, i);
                    if (op && op->kind() == MIROperandKind::Block) propagate(op->id, st);
                }
                break;
            }
            case MIROpcode::Throw: {
                const MIROperand* ub = operand_at(function, term, 1);
                if (ub && ub->kind() == MIROperandKind::Block) propagate(ub->id, st);
                break;
            }
            case MIROpcode::Return:
            case MIROpcode::Unreachable:
            case MIROpcode::AsyncFinish:
            case MIROpcode::AsyncRampFinish:
            case MIROpcode::Nop:
            case MIROpcode::Count:
            default:
                break;
        }
    }

    if (out.bailed_out) {
        ctx.stats.bailed_out = true;
        out.bailed_out = true;
        // Conservative: expose no facts at all.
        out.values.assign(nval, MIRValueFact::unknown());
        for (uint32_t bi = 0; bi < nblock; ++bi) {
            out.blocks[bi] = MIRRangeBlockInfo{};
        }
        out.stats = ctx.stats;
        out.stats.elapsed_nanoseconds = static_cast<uint64_t>(
            std::chrono::duration_cast<std::chrono::nanoseconds>(
                std::chrono::steady_clock::now() - start).count());
        out.computed = true;
        return;
    }

    // Publish block entry/exit facts.
    for (uint32_t bi = 0; bi < nblock; ++bi) {
        out.blocks[bi].reachable = has_entry[bi] && !block_entry[bi].infeasible;
        if (has_entry[bi]) out.blocks[bi].entry = block_entry[bi];
        if (has_exit[bi]) out.blocks[bi].exit = block_exit[bi];
        else if (has_entry[bi]) out.blocks[bi].exit = block_entry[bi];
    }

    // Replay each reachable block once from its fixpoint entry state to extract
    // the sound definition fact of every value. Do not mutate ctx.stats during
    // this replay (it is a deterministic read-only pass over the final state).
    const MIRRangeAnalysisStats saved_stats = ctx.stats;
    for (uint32_t bi = 0; bi < nblock; ++bi) {
        if (!out.blocks[bi].reachable) continue;
        MIRRangeState st = out.blocks[bi].entry;
        const MIRBlock& block = function.blocks[bi];
        const MIRBlockRange range = block_range(function, block);
        for (uint32_t ii = range.begin; ii < range.end && ii < ninst; ++ii) {
            const MIRInstruction& inst = function.instructions[ii];
            if (is_terminator(inst.opcode())) break;
            ctx.transfer_inst(st, ii);
            if (st.infeasible) break;
            if (inst.result_or_place < nval &&
                function.values[inst.result_or_place].def_inst == ii) {
                const MIRValueFact* f = st.find_value(inst.result_or_place);
                out.values[inst.result_or_place] =
                    f ? *f : MIRValueFact::unknown();
            }
        }
        // Recompute the exit fact deterministically from the final entry state.
        if (!st.infeasible) out.blocks[bi].exit = st;
    }
    ctx.stats = saved_stats;
    ctx.stats.bailed_out = false;
    out.stats = ctx.stats;
    out.stats.elapsed_nanoseconds = static_cast<uint64_t>(
        std::chrono::duration_cast<std::chrono::nanoseconds>(
            std::chrono::steady_clock::now() - start).count());
    out.computed = true;
}

// ── query helpers ───────────────────────────────────────────────────────────

const MIRValueFact& MIRRangeFacts::value_fact(ValueId v) const {
    static const MIRValueFact unknown = MIRValueFact::unknown();
    if (v >= values.size()) return unknown;
    return values[v];
}

bool MIRRangeFacts::range_of(ValueId v, MIRIntRange& out) const {
    if (v >= values.size()) return false;
    const MIRIntRange& r = values[v].range;
    if (r.kind != MIRIntRange::Kind::Interval) return false;
    out = r;
    return true;
}

bool MIRRangeFacts::known_int_value(ValueId v, int64_t& out) const {
    if (v >= values.size()) return false;
    return values[v].range.constant_i64(out);
}

bool MIRRangeFacts::known_uint_value(ValueId v, uint64_t& out) const {
    if (v >= values.size()) return false;
    return values[v].range.constant_u64(out);
}

bool MIRRangeFacts::proves_nonzero(ValueId v) const {
    if (v >= values.size()) return false;
    const MIRValueFact& f = values[v];
    if (f.nonzero) return true;
    if (f.nonnull) return true;
    if (f.range.kind == MIRIntRange::Kind::Interval && !f.range.contains_zero()) return true;
    return false;
}

bool MIRRangeFacts::proves_nonnull(ValueId v) const {
    if (v >= values.size()) return false;
    return values[v].nonnull;
}

bool MIRRangeFacts::proves_aligned(ValueId v, uint32_t alignment) const {
    if (v >= values.size()) return false;
    if (alignment == 0 || !is_power_of_two_u32(alignment)) return false;
    if (alignment == 1) {
        return values[v].range.kind == MIRIntRange::Kind::Interval ||
               values[v].nonnull || values[v].alignment != 0;
    }
    const MIRValueFact& f = values[v];
    if (f.alignment != 0 && f.alignment % alignment == 0) return true;
    if (f.range.kind == MIRIntRange::Kind::Interval && f.range.is_constant()) {
        if (f.range.is_unsigned) return (f.range.lo_bits % alignment) == 0;
        const int64_t sv = bits_to_i64(f.range.lo_bits);
        if (sv == INT64_MIN) return (static_cast<uint64_t>(1) << 63) % alignment == 0;
        const uint64_t mag = sv < 0 ? static_cast<uint64_t>(-sv)
                                    : static_cast<uint64_t>(sv);
        return (mag % alignment) == 0;
    }
    return false;
}

bool MIRRangeFacts::proves_in_bounds(ValueId index, ValueId len) const {
    if (index >= values.size() || len >= values.size()) return false;
    const MIRValueFact& fi = values[index];
    const MIRValueFact& fl = values[len];
    if (fi.range.kind != MIRIntRange::Kind::Interval ||
        fl.range.kind != MIRIntRange::Kind::Interval) {
        return false;
    }
    bool lower_ok = false;
    if (fi.range.is_unsigned) {
        lower_ok = true;
    } else {
        lower_ok = bits_to_i64(fi.range.lo_bits) >= 0;
    }
    if (!lower_ok) return false;
    // upper: index < len
    if (fl.range.is_constant()) {
        if (fi.range.is_unsigned == fl.range.is_unsigned &&
            fi.range.bits == fl.range.bits) {
            const uint64_t lenv = fl.range.lo_bits;
            if (lenv == 0) return false;
            if (fi.range.is_unsigned) return fi.range.hi_bits < lenv;
            const int64_t lv = bits_to_i64(lenv);
            if (lv <= 0) return false;
            return bits_to_i64(fi.range.hi_bits) < lv;
        }
    }
    if (fi.range.is_unsigned == fl.range.is_unsigned &&
        fi.range.bits == fl.range.bits) {
        // all values of index < all values of len
        return compare_endpoint(fi.range.hi_bits, fl.range.lo_bits,
                                fi.range.is_unsigned) < 0;
    }
    return false;
}

namespace {

MIRValueFact fact_at_or_default(const RangeCtx& ctx, const MIRRangeState& st,
                                ValueId v) {
    return ctx.fact_for_value_at(st, v);
}

bool state_relation(const RangeCtx& ctx, const MIRRangeState& st, ValueId a, ValueId b,
                    MIRBinaryOp pred) {
    if (a == b) {
        switch (pred) {
            case MIRBinaryOp::Eq:
            case MIRBinaryOp::Le:
            case MIRBinaryOp::Ge: return true;
            case MIRBinaryOp::Ne:
            case MIRBinaryOp::Lt:
            case MIRBinaryOp::Gt: return false;
            default: return false;
        }
    }
    MIRIntTypeInfo ai, bi;
    const bool ai_ok = ctx.int_info(ctx.value_type(a), ai);
    const bool bi_ok = ctx.int_info(ctx.value_type(b), bi);
    if (ai_ok && bi_ok && ai.is_unsigned == bi.is_unsigned) {
        const MIRValueFact af = fact_at_or_default(ctx, st, a);
        const MIRValueFact bf = fact_at_or_default(ctx, st, b);
        const MIRIntRange& ar = af.range;
        const MIRIntRange& br = bf.range;
        const bool a_int = ar.kind == MIRIntRange::Kind::Interval;
        const bool b_int = br.kind == MIRIntRange::Kind::Interval;
        const bool same_type = ai.bits == bi.bits && ai.is_unsigned == bi.is_unsigned;
        auto range_lt = [&]() -> bool {
            if (!a_int || !b_int || !same_type) return false;
            return compare_endpoint(ar.hi_bits, br.lo_bits, ar.is_unsigned) < 0;
        };
        auto range_le = [&]() -> bool {
            if (!a_int || !b_int || !same_type) return false;
            return compare_endpoint(ar.hi_bits, br.lo_bits, ar.is_unsigned) <= 0;
        };
        switch (pred) {
            case MIRBinaryOp::Eq: {
                if (a_int && b_int && ar.is_constant() && br.is_constant() &&
                    same_type && ar.lo_bits == br.lo_bits) return true;
                if (st.diff.proves_constraint(a, b, 0) &&
                    st.diff.proves_constraint(b, a, 0)) return true;
                return false;
            }
            case MIRBinaryOp::Ne: {
                if (a_int && b_int && ar.is_constant() && br.is_constant() &&
                    same_type && ar.lo_bits != br.lo_bits) return true;
                if (range_lt()) return true;
                if (range_le() && !(a_int && b_int && ar.is_constant() && br.is_constant() &&
                                    ar.lo_bits == br.lo_bits)) {
                    // all a <= all b and not proven equal: still could be equal
                    // at the boundary; only strict range separation proves Ne.
                }
                {
                    const bool blt = a_int && b_int && same_type &&
                                     compare_endpoint(br.hi_bits, ar.lo_bits, ar.is_unsigned) < 0;
                    if (blt) return true;
                }
                if (st.diff.proves_constraint(a, b, -1)) return true;
                if (st.diff.proves_constraint(b, a, -1)) return true;
                return false;
            }
            case MIRBinaryOp::Lt:
                return st.diff.proves_constraint(a, b, -1) || range_lt();
            case MIRBinaryOp::Le:
                return st.diff.proves_constraint(a, b, 0) || range_le() ||
                       (a_int && b_int && ar.is_constant() && br.is_constant() &&
                        same_type && ar.lo_bits == br.lo_bits);
            case MIRBinaryOp::Gt:
                return state_relation(ctx, st, b, a, MIRBinaryOp::Lt);
            case MIRBinaryOp::Ge:
                return state_relation(ctx, st, b, a, MIRBinaryOp::Le);
            default:
                return false;
        }
    }
    // Pointer equality/inequality with null / nonnull facts.
    if (pred == MIRBinaryOp::Eq || pred == MIRBinaryOp::Ne) {
        const MIRValueFact af = fact_at_or_default(ctx, st, a);
        const MIRValueFact bf = fact_at_or_default(ctx, st, b);
        if (pred == MIRBinaryOp::Ne) {
            if (af.nonzero && bf.is_null) return true;
            if (bf.nonzero && af.is_null) return true;
            if (af.nonnull && bf.is_null) return true;
            if (bf.nonnull && af.is_null) return true;
        } else {
            if (af.is_null && bf.is_null) return true;
            if (af.nonnull && bf.nonnull && a == b) return true;
        }
    }
    return false;
}


} // namespace

namespace {

bool replay_pre_state(const MIRModule& module, const MIRFunction& function,
                      const MIRRangeFacts& facts, uint32_t inst,
                      MIRRangeState& out) {
    if (!facts.computed || facts.bailed_out) return false;
    if (inst >= facts.block_of_inst.size()) return false;
    const uint32_t bi = facts.block_of_inst[inst];
    if (bi == MIR_INVALID_ID || bi >= facts.blocks.size()) return false;
    if (!facts.blocks[bi].reachable) return false;
    const MIRBlock& blk = function.blocks[bi];
    const MIRBlockRange range = block_range(function, blk);
    if (inst < range.begin || inst >= range.end) return false;
    out = facts.blocks[bi].entry;
    if (out.infeasible) return false;
    RangeCtx ctx(module, function, facts.options);
    for (uint32_t ii = range.begin; ii < inst; ++ii) {
        if (ii >= function.instructions.size()) break;
        if (is_terminator(function.instructions[ii].opcode())) break;
        ctx.transfer_inst(out, ii);
        if (out.infeasible) return false;
    }
    return true;
}

bool state_proves_nonzero(const RangeCtx& ctx, const MIRRangeState& st, ValueId v) {
    const MIRValueFact f = ctx.fact_for_value_at(st, v);
    if (f.nonzero || f.nonnull) return true;
    if (f.range.kind == MIRIntRange::Kind::Interval && !f.range.contains_zero()) return true;
    // Difference constraints can prove v <= -1 or v >= 1.
    if (st.diff.proves_constraint(v, MIRDiffState::Zero, -1)) return true;
    if (st.diff.proves_constraint(MIRDiffState::Zero, v, -1)) return true;
    return false;
}

bool state_proves_aligned(const RangeCtx& ctx, const MIRRangeState& st, ValueId v,
                          uint32_t alignment) {
    if (alignment == 0 || !is_power_of_two_u32(alignment)) return false;
    const MIRValueFact f = ctx.fact_for_value_at(st, v);
    if (alignment == 1) {
        return f.range.kind == MIRIntRange::Kind::Interval || f.nonnull ||
               f.alignment != 0;
    }
    if (f.alignment != 0 && f.alignment % alignment == 0) return true;
    if (f.range.kind == MIRIntRange::Kind::Interval && f.range.is_constant()) {
        if (f.range.is_unsigned) return (f.range.lo_bits % alignment) == 0;
        const int64_t sv = bits_to_i64(f.range.lo_bits);
        if (sv == INT64_MIN) return ((uint64_t(1) << 63) % alignment) == 0;
        const uint64_t mag = sv < 0 ? static_cast<uint64_t>(-sv)
                                    : static_cast<uint64_t>(sv);
        return (mag % alignment) == 0;
    }
    return false;
}

bool state_proves_in_bounds(const RangeCtx& ctx, const MIRRangeState& st,
                            ValueId index, ValueId len) {
    MIRIntTypeInfo ii, li;
    if (!ctx.int_info(ctx.value_type(index), ii) ||
        !ctx.int_info(ctx.value_type(len), li)) {
        return false;
    }
    const MIRValueFact inf = ctx.fact_for_value_at(st, index);
    bool lower_ok = false;
    if (ii.is_unsigned || ii.is_bool) {
        lower_ok = true; // every value of an unsigned type is >= 0
    } else if (inf.range.kind == MIRIntRange::Kind::Interval &&
               bits_to_i64(inf.range.lo_bits) >= 0) {
        lower_ok = true;
    } else if (st.diff.proves_constraint(MIRDiffState::Zero, index, 0)) {
        lower_ok = true; // 0 - index <= 0
    }
    if (!lower_ok) return false;
    return state_relation(ctx, st, index, len, MIRBinaryOp::Lt);
}

MIRIntTypeInfo inst_result_int_info(const RangeCtx& ctx, const MIRFunction& fn,
                                    uint32_t inst) {
    MIRIntTypeInfo info;
    if (inst >= fn.instructions.size()) return info;
    const MIRInstruction& ins = fn.instructions[inst];
    if (ins.result_or_place < fn.values.size()) {
        ctx.int_info(fn.values[ins.result_or_place].type, info);
    }
    return info;
}

bool operand_facts_same_int(const RangeCtx& ctx, const MIRRangeState& st,
                            const MIRFunction& fn, const MIRInstruction& ins,
                            MIRIntTypeInfo& type_info, MIRValueFact& af, MIRValueFact& bf) {
    if (ins.operand_count < 2) return false;
    const MIROperand* a = operand_at(fn, ins, 0);
    const MIROperand* b = operand_at(fn, ins, 1);
    if (!a || !b || a->kind() != MIROperandKind::Value ||
        b->kind() != MIROperandKind::Value) {
        return false;
    }
    MIRIntTypeInfo at, bt, rt;
    if (!ctx.int_info(ctx.value_type(a->id), at) ||
        !ctx.int_info(ctx.value_type(b->id), bt) ||
        !ctx.int_info(ctx.value_type(ins.result_or_place), rt)) {
        return false;
    }
    if (at.bits != rt.bits || bt.bits != rt.bits ||
        at.is_unsigned != rt.is_unsigned || bt.is_unsigned != rt.is_unsigned) {
        return false;
    }
    type_info = rt;
    af = ctx.fact_for_value_at(st, a->id);
    bf = ctx.fact_for_value_at(st, b->id);
    return true;
}

} // namespace

bool MIRRangeFacts::facts_at_inst(const MIRModule& module, const MIRFunction& function,
                                  uint32_t inst, MIRRangeState& out) const {
    return replay_pre_state(module, function, *this, inst, out);
}

bool MIRRangeFacts::facts_valid_at(uint32_t inst) const {
    if (!computed || bailed_out) return false;
    if (inst >= block_of_inst.size()) return false;
    const uint32_t bi = block_of_inst[inst];
    return bi != MIR_INVALID_ID && bi < blocks.size() && blocks[bi].reachable;
}

bool MIRRangeFacts::value_fact_at(const MIRModule& module, const MIRFunction& function,
                                  uint32_t inst, ValueId v, MIRValueFact& out) const {
    MIRRangeState st;
    if (!replay_pre_state(module, function, *this, inst, st)) return false;
    RangeCtx ctx(module, function, options);
    if (v >= function.values.size()) return false;
    out = ctx.fact_for_value_at(st, v);
    return true;
}

bool MIRRangeFacts::range_of_at(const MIRModule& module, const MIRFunction& function,
                                uint32_t inst, ValueId v, MIRIntRange& out) const {
    MIRValueFact f;
    if (!value_fact_at(module, function, inst, v, f)) return false;
    if (f.range.kind != MIRIntRange::Kind::Interval) return false;
    out = f.range;
    return true;
}

bool MIRRangeFacts::proves_nonzero_at(const MIRModule& module, const MIRFunction& function,
                                      uint32_t inst, ValueId v) const {
    MIRRangeState st;
    if (!replay_pre_state(module, function, *this, inst, st)) return false;
    RangeCtx ctx(module, function, options);
    if (v >= function.values.size()) return false;
    return state_proves_nonzero(ctx, st, v);
}

bool MIRRangeFacts::proves_nonnull_at(const MIRModule& module, const MIRFunction& function,
                                      uint32_t inst, ValueId v) const {
    MIRRangeState st;
    if (!replay_pre_state(module, function, *this, inst, st)) return false;
    RangeCtx ctx(module, function, options);
    if (v >= function.values.size()) return false;
    return ctx.fact_for_value_at(st, v).nonnull;
}

bool MIRRangeFacts::proves_aligned_at(const MIRModule& module, const MIRFunction& function,
                                      uint32_t inst, ValueId v, uint32_t alignment) const {
    MIRRangeState st;
    if (!replay_pre_state(module, function, *this, inst, st)) return false;
    RangeCtx ctx(module, function, options);
    if (v >= function.values.size()) return false;
    return state_proves_aligned(ctx, st, v, alignment);
}

bool MIRRangeFacts::relation_holds_at(const MIRModule& module, const MIRFunction& function,
                                      uint32_t inst, ValueId a, ValueId b,
                                      MIRBinaryOp pred) const {
    MIRRangeState st;
    if (!replay_pre_state(module, function, *this, inst, st)) return false;
    RangeCtx ctx(module, function, options);
    if (a >= function.values.size() || b >= function.values.size()) return false;
    return state_relation(ctx, st, a, b, pred);
}

bool MIRRangeFacts::proves_in_bounds_at(const MIRModule& module, const MIRFunction& function,
                                        uint32_t inst, ValueId index, ValueId len) const {
    MIRRangeState st;
    if (!replay_pre_state(module, function, *this, inst, st)) return false;
    RangeCtx ctx(module, function, options);
    if (index >= function.values.size() || len >= function.values.size()) return false;
    return state_proves_in_bounds(ctx, st, index, len);
}

bool MIRRangeFacts::add_would_not_overflow_at(const MIRModule& module,
                                              const MIRFunction& function,
                                              uint32_t inst) const {
    if (inst >= function.instructions.size()) return false;
    const MIRInstruction& ins = function.instructions[inst];
    if (ins.opcode() != MIROpcode::Binary) return false;
    const MIROperand* opc = operand_at(function, ins, 2);
    if (!opc || opc->kind() != MIROperandKind::Constant ||
        opc->id >= module.constants.size()) return false;
    if (static_cast<MIRBinaryOp>(module.constants.get(opc->id).bits) != MIRBinaryOp::Add) {
        return false;
    }
    MIRRangeState st;
    if (!replay_pre_state(module, function, *this, inst, st)) return false;
    RangeCtx ctx(module, function, options);
    MIRIntTypeInfo t;
    MIRValueFact af, bf;
    if (!operand_facts_same_int(ctx, st, function, ins, t, af, bf)) return false;
    return miri_add_would_not_overflow(af.range, bf.range, t);
}

bool MIRRangeFacts::sub_would_not_overflow_at(const MIRModule& module,
                                              const MIRFunction& function,
                                              uint32_t inst) const {
    if (inst >= function.instructions.size()) return false;
    const MIRInstruction& ins = function.instructions[inst];
    if (ins.opcode() != MIROpcode::Binary) return false;
    const MIROperand* opc = operand_at(function, ins, 2);
    if (!opc || opc->kind() != MIROperandKind::Constant ||
        opc->id >= module.constants.size()) return false;
    if (static_cast<MIRBinaryOp>(module.constants.get(opc->id).bits) != MIRBinaryOp::Sub) {
        return false;
    }
    MIRRangeState st;
    if (!replay_pre_state(module, function, *this, inst, st)) return false;
    RangeCtx ctx(module, function, options);
    MIRIntTypeInfo t;
    MIRValueFact af, bf;
    if (!operand_facts_same_int(ctx, st, function, ins, t, af, bf)) return false;
    return miri_sub_would_not_overflow(af.range, bf.range, t);
}

bool MIRRangeFacts::mul_would_not_overflow_at(const MIRModule& module,
                                              const MIRFunction& function,
                                              uint32_t inst) const {
    if (inst >= function.instructions.size()) return false;
    const MIRInstruction& ins = function.instructions[inst];
    if (ins.opcode() != MIROpcode::Binary) return false;
    const MIROperand* opc = operand_at(function, ins, 2);
    if (!opc || opc->kind() != MIROperandKind::Constant ||
        opc->id >= module.constants.size()) return false;
    if (static_cast<MIRBinaryOp>(module.constants.get(opc->id).bits) != MIRBinaryOp::Mul) {
        return false;
    }
    MIRRangeState st;
    if (!replay_pre_state(module, function, *this, inst, st)) return false;
    RangeCtx ctx(module, function, options);
    MIRIntTypeInfo t;
    MIRValueFact af, bf;
    if (!operand_facts_same_int(ctx, st, function, ins, t, af, bf)) return false;
    return miri_mul_would_not_overflow(af.range, bf.range, t);
}

bool MIRRangeFacts::neg_would_not_overflow_at(const MIRModule& module,
                                              const MIRFunction& function,
                                              uint32_t inst) const {
    if (inst >= function.instructions.size()) return false;
    const MIRInstruction& ins = function.instructions[inst];
    if (ins.opcode() != MIROpcode::Unary) return false;
    const MIROperand* opc = operand_at(function, ins, 1);
    if (!opc || opc->kind() != MIROperandKind::Constant ||
        opc->id >= module.constants.size()) return false;
    if (static_cast<MIRUnaryOp>(module.constants.get(opc->id).bits) != MIRUnaryOp::Neg) {
        return false;
    }
    MIRRangeState st;
    if (!replay_pre_state(module, function, *this, inst, st)) return false;
    const MIROperand* a = operand_at(function, ins, 0);
    if (!a || a->kind() != MIROperandKind::Value) return false;
    RangeCtx ctx(module, function, options);
    MIRIntTypeInfo at, rt;
    if (!ctx.int_info(ctx.value_type(a->id), at) ||
        !ctx.int_info(ctx.value_type(ins.result_or_place), rt)) {
        return false;
    }
    if (at.bits != rt.bits || at.is_unsigned != rt.is_unsigned) return false;
    const MIRValueFact af = ctx.fact_for_value_at(st, a->id);
    return miri_neg_would_not_overflow(af.range, rt);
}

bool MIRRangeFacts::proves_no_overflow_at(const MIRModule& module,
                                          const MIRFunction& function,
                                          uint32_t inst) const {
    if (inst >= function.instructions.size()) return false;
    const MIRInstruction& ins = function.instructions[inst];
    if (ins.opcode() == MIROpcode::Binary) {
        const MIROperand* opc = operand_at(function, ins, 2);
        if (!opc || opc->kind() != MIROperandKind::Constant ||
            opc->id >= module.constants.size()) {
            return false;
        }
        const auto bop = static_cast<MIRBinaryOp>(module.constants.get(opc->id).bits);
        switch (bop) {
            case MIRBinaryOp::Add: return add_would_not_overflow_at(module, function, inst);
            case MIRBinaryOp::Sub: return sub_would_not_overflow_at(module, function, inst);
            case MIRBinaryOp::Mul: return mul_would_not_overflow_at(module, function, inst);
            default: return false;
        }
    }
    if (ins.opcode() == MIROpcode::Unary) {
        return neg_would_not_overflow_at(module, function, inst);
    }
    return false;
}

bool MIRRangeFacts::proves_div_safe_at(const MIRModule& module, const MIRFunction& function,
                                       uint32_t inst) const {
    if (inst >= function.instructions.size()) return false;
    const MIRInstruction& ins = function.instructions[inst];
    if (ins.opcode() != MIROpcode::Binary) return false;
    const MIROperand* opc = operand_at(function, ins, 2);
    if (!opc || opc->kind() != MIROperandKind::Constant ||
        opc->id >= module.constants.size()) {
        return false;
    }
    const auto bop = static_cast<MIRBinaryOp>(module.constants.get(opc->id).bits);
    if (bop != MIRBinaryOp::Div && bop != MIRBinaryOp::Rem) return false;
    MIRRangeState st;
    if (!replay_pre_state(module, function, *this, inst, st)) return false;
    RangeCtx ctx(module, function, options);
    MIRIntTypeInfo t;
    MIRValueFact af, bf;
    if (!operand_facts_same_int(ctx, st, function, ins, t, af, bf)) return false;
    const MIROperand* rhs = operand_at(function, ins, 1);
    if (!rhs || rhs->kind() != MIROperandKind::Value) return false;
    // Div/rem by zero is ruled out either by a range that excludes zero or by
    // a proven non-zero fact (guards, `| 1`, ...).
    const bool denom_nonzero = state_proves_nonzero(ctx, st, rhs->id);
    if (!denom_nonzero) return false;
    if (!t.is_unsigned) {
        const int64_t tmin = bits_to_i64(type_min_bits(false, t.bits));
        const bool num_could_min = af.range.kind == MIRIntRange::Kind::Interval
                                       ? af.range.contains_signed(tmin)
                                       : true;
        const bool den_could_m1 = bf.range.kind == MIRIntRange::Kind::Interval
                                      ? bf.range.contains_signed(-1)
                                      : true;
        if (num_could_min && den_could_m1) return false;
    }
    return true;
}

bool MIRRangeFacts::proves_shift_safe_at(const MIRModule& module,
                                         const MIRFunction& function,
                                         uint32_t inst) const {
    if (inst >= function.instructions.size()) return false;
    const MIRInstruction& ins = function.instructions[inst];
    if (ins.opcode() != MIROpcode::Binary) return false;
    const MIROperand* opc = operand_at(function, ins, 2);
    if (!opc || opc->kind() != MIROperandKind::Constant ||
        opc->id >= module.constants.size()) {
        return false;
    }
    const auto bop = static_cast<MIRBinaryOp>(module.constants.get(opc->id).bits);
    if (bop != MIRBinaryOp::Shl && bop != MIRBinaryOp::Shr) return false;
    const MIROperand* rhs = operand_at(function, ins, 1);
    if (!rhs || rhs->kind() != MIROperandKind::Value) return false;
    MIRRangeState st;
    if (!replay_pre_state(module, function, *this, inst, st)) return false;
    RangeCtx ctx(module, function, options);
    MIRIntTypeInfo t;
    if (!inst_result_int_info(ctx, function, inst).known) return false;
    t = inst_result_int_info(ctx, function, inst);
    const MIROperand* lhs = operand_at(function, ins, 0);
    if (!lhs || lhs->kind() != MIROperandKind::Value) return false;
    MIRIntTypeInfo lt;
    if (!ctx.int_info(ctx.value_type(lhs->id), lt) ||
        lt.bits != t.bits || lt.is_unsigned != t.is_unsigned) {
        return false; // mixed-width shifts fall back to the full type range
    }
    const MIRValueFact bf = ctx.fact_for_value_at(st, rhs->id);
    return miri_shift_amount_safe(bf.range, t);
}

// ── content hash ────────────────────────────────────────────────────────────

uint64_t MIRRangeFacts::content_hash() const {
    uint64_t h = 1469598103934665603ull;
    hash_mix(h, computed ? 1u : 0u);
    hash_mix(h, bailed_out ? 1u : 0u);
    hash_mix(h, values.size());
    for (const MIRValueFact& f : values) h = hash_fact(h, f);
    hash_mix(h, blocks.size());
    for (const MIRRangeBlockInfo& b : blocks) {
        hash_mix(h, b.reachable ? 1u : 0u);
        h = hash_state(h, b.entry);
        h = hash_state(h, b.exit);
    }
    hash_mix(h, block_of_inst.size());
    for (uint32_t b : block_of_inst) hash_mix(h, b);
    hash_mix(h, stats.widen_events);
    hash_mix(h, stats.capped_blocks);
    hash_mix(h, stats.join_updates);
    hash_mix(h, stats.worklist_pops);
    return h;
}

} // namespace mir
