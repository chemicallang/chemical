// Copyright (c) Chemical Language Foundation 2025.

#include "MIRRegionSignature.h"

#include <algorithm>
#include <cstdint>

namespace mir {

namespace {

MIRRegionId map_lifetime(const std::vector<std::string_view>& lifetime_params,
                         std::string_view name) {
    if (name.empty()) return MIR_INVALID_ID;
    // The lexer stores the token without its leading quote, but accept both
    // spellings so callers cannot lose a region to a stray quote.
    if (!name.empty() && name.front() == '\'') name.remove_prefix(1);
    if (name == "static") return MIR_REGION_STATIC;
    if (name == "elided" || name == "self") return MIR_REGION_ELIDED;
    for (size_t i = 0; i < lifetime_params.size(); ++i) {
        std::string_view declared = lifetime_params[i];
        if (!declared.empty() && declared.front() == '\'') declared.remove_prefix(1);
        if (declared == name) return static_cast<MIRRegionId>(i + 1);
    }
    return MIR_INVALID_ID;
}

/** True when `from` outlives `to` (identity, static, elided, or outlives edges). */
bool region_outlives_in(const MIRRegionSignature& sig, MIRRegionId from,
                        MIRRegionId to) {
    if (from == MIR_INVALID_ID || to == MIR_INVALID_ID) return false;
    if (from == to || from == MIR_REGION_STATIC) return true;
    if (from == MIR_REGION_ELIDED && to == MIR_REGION_ELIDED) return true;
    std::vector<MIRRegionId> stack{from};
    std::vector<MIRRegionId> seen;
    while (!stack.empty()) {
        const MIRRegionId cur = stack.back();
        stack.pop_back();
        if (std::find(seen.begin(), seen.end(), cur) != seen.end()) continue;
        seen.push_back(cur);
        if (cur == to) return true;
        for (const auto& edge : sig.outlives) {
            if (edge.first == cur) stack.push_back(edge.second);
        }
    }
    return false;
}

constexpr uint64_t kFnvOffset = 14695981039346656037ull;
constexpr uint64_t kFnvPrime = 1099511628211ull;

void hash_mix_u64(uint64_t& hash, uint64_t value) {
    for (unsigned i = 0; i < 8; ++i) {
        hash ^= (value >> (i * 8)) & 0xFFull;
        hash *= kFnvPrime;
    }
}

void hash_mix_u32(uint64_t& hash, uint32_t value) {
    hash_mix_u64(hash, static_cast<uint64_t>(value));
}

void hash_mix_mask(uint64_t& hash, const MIROriginMask& mask) {
    hash_mix_u32(hash, mask.word_count());
    for (uint64_t word : mask.words()) hash_mix_u64(hash, word);
}

} // namespace

MIROriginMask MIROriginMask::for_bit(MIROriginBit bit) {
    MIROriginMask mask;
    mask.set(bit);
    return mask;
}

MIROriginMask MIROriginMask::from_words(const std::vector<uint64_t>& words) {
    MIROriginMask mask;
    mask.words_ = words;
    mask.trim();
    return mask;
}

void MIROriginMask::trim() {
    while (!words_.empty() && words_.back() == 0) words_.pop_back();
}

bool MIROriginMask::test(MIROriginBit bit) const {
    const size_t word = static_cast<size_t>(bit / 64);
    if (word >= words_.size()) return false;
    return (words_[word] & (1ull << (bit % 64))) != 0;
}

void MIROriginMask::set(MIROriginBit bit) {
    const size_t word = static_cast<size_t>(bit / 64);
    if (word >= words_.size()) words_.resize(word + 1, 0);
    words_[word] |= (1ull << (bit % 64));
}

void MIROriginMask::clear(MIROriginBit bit) {
    const size_t word = static_cast<size_t>(bit / 64);
    if (word >= words_.size()) return;
    words_[word] &= ~(1ull << (bit % 64));
    trim();
}

void MIROriginMask::unite(const MIROriginMask& other) {
    if (other.words_.size() > words_.size()) {
        words_.resize(other.words_.size(), 0);
    }
    for (size_t i = 0; i < other.words_.size(); ++i) {
        words_[i] |= other.words_[i];
    }
    trim();
}

void MIROriginMask::intersect(const MIROriginMask& other) {
    const size_t n = std::min(words_.size(), other.words_.size());
    words_.resize(n);
    for (size_t i = 0; i < n; ++i) words_[i] &= other.words_[i];
    trim();
}

bool MIROriginMask::contains_bits(const MIROriginMask& other) const {
    for (size_t i = 0; i < other.words_.size(); ++i) {
        if (other.words_[i] == 0) continue;
        if (i >= words_.size()) return false;
        if ((other.words_[i] & ~words_[i]) != 0) return false;
    }
    return true;
}

bool MIROriginMask::intersects(const MIROriginMask& other) const {
    const size_t n = std::min(words_.size(), other.words_.size());
    for (size_t i = 0; i < n; ++i) {
        if ((words_[i] & other.words_[i]) != 0) return true;
    }
    return false;
}

bool MIROriginMask::equal(const MIROriginMask& other) const {
    if (words_.size() != other.words_.size()) return false;
    for (size_t i = 0; i < words_.size(); ++i) {
        if (words_[i] != other.words_[i]) return false;
    }
    return true;
}

uint64_t MIROriginMask::hash() const {
    uint64_t hash = kFnvOffset;
    hash_mix_u32(hash, static_cast<uint32_t>(words_.size()));
    for (uint64_t word : words_) hash_mix_u64(hash, word);
    return hash;
}

void MIROriginMask::serialize_words(std::vector<uint64_t>& out) const {
    out.insert(out.end(), words_.begin(), words_.end());
}

void populate_origin_masks(MIRRegionSignature& sig,
                           const MIRRegionOriginConfig& config) {
    if (config.contract == MIROriginContract::None) return;

    uint32_t param_count = config.param_count;
    if (param_count == 0) {
        param_count = static_cast<uint32_t>(config.param_carries_borrow.size());
    }
    if (param_count == 0) {
        param_count = static_cast<uint32_t>(sig.param_regions.size());
    }
    if (param_count == 0) {
        param_count = static_cast<uint32_t>(sig.param_field_regions.size());
    }
    for (uint32_t index : config.source_param_indices) {
        if (index != MIR_INVALID_ID && index + 1 > param_count) {
            param_count = index + 1;
        }
    }

    sig.origin_contract = config.contract;
    sig.origin_param_count = param_count;
    sig.param_origin_masks.assign(param_count, MIROriginMask());

    for (uint32_t pi = 0; pi < param_count; ++pi) {
        bool carries = pi < config.param_carries_borrow.size() &&
                       config.param_carries_borrow[pi] != 0;
        if (pi < sig.param_regions.size() &&
            sig.param_regions[pi] != MIR_INVALID_ID) {
            carries = true;
        }
        if (pi < sig.param_field_regions.size() &&
            !sig.param_field_regions[pi].empty()) {
            carries = true;
        }
        if (pi < sig.param_may_retain.size() && sig.param_may_retain[pi] != 0) {
            carries = true;
        }
        if (carries) sig.param_origin_masks[pi].set(origin_param_bit(pi));
    }

    switch (config.contract) {
        case MIROriginContract::InferredUnion: {
            for (uint32_t index : config.source_param_indices) {
                if (index >= param_count) continue;
                // A listed source is authoritative even if the syntactic
                // carry flag was not set (the frontend validated it).
                sig.param_origin_masks[index].set(origin_param_bit(index));
                sig.return_origin_mask.unite(sig.param_origin_masks[index]);
            }
            // The default union never gains the static origin unless the
            // input explicitly listed it (A1.2 records includes_static=false).
            if (config.includes_static) {
                sig.return_origin_mask.set(MIR_ORIGIN_STATIC_BIT);
            }
            break;
        }
        case MIROriginContract::ExplicitFrom: {
            for (uint32_t index : config.source_param_indices) {
                if (index >= param_count) continue;
                sig.param_origin_masks[index].set(origin_param_bit(index));
                sig.return_origin_mask.unite(sig.param_origin_masks[index]);
            }
            if (config.includes_static) {
                sig.return_origin_mask.set(MIR_ORIGIN_STATIC_BIT);
            }
            // Exactly the listed origins; never widened to the default union.
            break;
        }
        case MIROriginContract::ExistingLifetime: {
            if (sig.return_region == MIR_INVALID_ID) {
                // No declared return region: masks stay summary-only.
                break;
            }
            if (sig.return_region == MIR_REGION_STATIC) {
                sig.return_origin_mask.set(MIR_ORIGIN_STATIC_BIT);
                break;
            }
            for (uint32_t pi = 0; pi < param_count; ++pi) {
                if (sig.param_origin_masks[pi].empty()) continue;
                bool allowed = false;
                if (pi < sig.param_regions.size()) {
                    const MIRRegionId region = sig.param_regions[pi];
                    if (region_outlives_in(sig, region, sig.return_region)) {
                        allowed = true;
                    }
                }
                if (!allowed && pi < sig.param_field_regions.size()) {
                    for (const MIRParamFieldRegion& fr : sig.param_field_regions[pi]) {
                        if (region_outlives_in(sig, fr.region, sig.return_region)) {
                            allowed = true;
                            break;
                        }
                    }
                }
                if (allowed) {
                    sig.return_origin_mask.set(origin_param_bit(pi));
                }
            }
            break;
        }
        case MIROriginContract::None:
        default:
            break;
    }
}

uint64_t MIRRegionSignature::summary_hash() const {
    uint64_t hash = kFnvOffset;
    auto mix = [&](uint64_t value) { hash_mix_u64(hash, value); };
    auto mix_u32 = [&](uint32_t value) { hash_mix_u32(hash, value); };
    auto mix_region = [&](MIRRegionId value) {
        mix_u32(value == MIR_INVALID_ID ? 0xFFFFFFFFu : value);
    };

    mix_u32(lifetime_param_count);
    mix_u32(static_cast<uint32_t>(param_regions.size()));
    for (MIRRegionId id : param_regions) mix_region(id);
    mix_region(return_region);
    mix_u32(static_cast<uint32_t>(outlives.size()));
    for (const auto& edge : outlives) {
        mix_region(edge.first);
        mix_region(edge.second);
    }
    mix_u32(static_cast<uint32_t>(param_field_regions.size()));
    for (const auto& fields : param_field_regions) {
        mix_u32(static_cast<uint32_t>(fields.size()));
        for (const MIRParamFieldRegion& fr : fields) {
            mix_u32(fr.field_index);
            mix_u32(fr.field_name);
            mix_u32(static_cast<uint32_t>(fr.path.size()));
            for (const MIRParamPathStep& step : fr.path) {
                mix_u32(step.field);
                mix_u32(step.index);
                mix(step.is_index ? 1ull : 0ull);
            }
            mix_region(fr.region);
            mix_u32(static_cast<uint32_t>(fr.variance));
        }
    }
    mix_u32(static_cast<uint32_t>(param_may_retain.size()));
    for (uint8_t byte : param_may_retain) mix(byte);
    mix_u32(static_cast<uint32_t>(param_retain_regions.size()));
    for (const auto& regions : param_retain_regions) {
        mix_u32(static_cast<uint32_t>(regions.size()));
        for (MIRRegionId id : regions) mix_region(id);
    }
    mix_u32(static_cast<uint32_t>(hrtb_binders.size()));
    for (MIRRegionId id : hrtb_binders) mix_region(id);
    mix(future_return ? 1ull : 0ull);

    mix_u32(static_cast<uint32_t>(origin_contract));
    mix_u32(origin_param_count);
    mix_u32(static_cast<uint32_t>(param_origin_masks.size()));
    for (const MIROriginMask& mask : param_origin_masks) hash_mix_mask(hash, mask);
    hash_mix_mask(hash, return_origin_mask);
    hash_mix_mask(hash, local_origin_mask);
    // A1.27: only mix the wrapper summary when present, so unannotated
    // signatures keep their exact pre-A1.27 summary hash.
    if (has_wrapper_summary()) {
        mix(0xA127575241505745ull);
        mix(trusted_wrapper ? 1ull : 0ull);
        mix_u32(static_cast<uint32_t>(wrapper_param_escape.size()));
        for (uint8_t byte : wrapper_param_escape) mix(byte);
    }
    return hash;
}

std::vector<uint64_t> MIRRegionSignature::serialize_origin_words() const {
    std::vector<uint64_t> words;
    // Header: version/contract/param_count/param_mask_count.
    words.push_back(1);
    words.push_back(static_cast<uint64_t>(origin_contract));
    words.push_back(static_cast<uint64_t>(origin_param_count));
    words.push_back(static_cast<uint64_t>(param_origin_masks.size()));
    for (const MIROriginMask& mask : param_origin_masks) {
        words.push_back(static_cast<uint64_t>(mask.word_count()));
        mask.serialize_words(words);
    }
    words.push_back(static_cast<uint64_t>(return_origin_mask.word_count()));
    return_origin_mask.serialize_words(words);
    words.push_back(static_cast<uint64_t>(local_origin_mask.word_count()));
    local_origin_mask.serialize_words(words);
    return words;
}

std::vector<uint64_t> MIRRegionSignature::serialize_wrapper_summary() const {
    std::vector<uint64_t> words;
    if (!has_wrapper_summary()) return words;
    // Header: version, trusted flag, per-param byte count, then bytes packed
    // in declaration order (one byte per parameter; padded to a word).
    words.push_back(1);
    words.push_back(trusted_wrapper ? 1ull : 0ull);
    words.push_back(static_cast<uint64_t>(wrapper_param_escape.size()));
    for (size_t i = 0; i < wrapper_param_escape.size(); i += 8) {
        uint64_t pack = 0;
        for (size_t j = 0; j < 8 && i + j < wrapper_param_escape.size(); ++j) {
            pack |= static_cast<uint64_t>(wrapper_param_escape[i + j]) << (j * 8);
        }
        words.push_back(pack);
    }
    return words;
}

MIRRegionId region_id_for_lifetime(
    const std::vector<std::string_view>& lifetime_params,
    std::string_view name) {
    return map_lifetime(lifetime_params, name);
}

MIRRegionSignature make_region_signature(
    const std::vector<std::string_view>& lifetime_params,
    const std::vector<std::string_view>& param_lifetimes,
    std::string_view return_lifetime,
    const std::vector<std::pair<std::string_view, std::string_view>>& outlives) {
    MIRRegionSignature sig;
    sig.lifetime_param_count = static_cast<uint32_t>(lifetime_params.size());
    sig.param_regions.reserve(param_lifetimes.size());
    for (std::string_view name : param_lifetimes) {
        sig.param_regions.push_back(map_lifetime(lifetime_params, name));
    }
    sig.return_region = map_lifetime(lifetime_params, return_lifetime);
    sig.outlives.reserve(outlives.size());
    for (const auto& bound : outlives) {
        const MIRRegionId from = map_lifetime(lifetime_params, bound.first);
        const MIRRegionId to = map_lifetime(lifetime_params, bound.second);
        if (from != MIR_INVALID_ID && to != MIR_INVALID_ID) {
            sig.outlives.emplace_back(from, to);
        }
    }
    return sig;
}

} // namespace mir
