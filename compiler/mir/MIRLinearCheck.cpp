// Copyright (c) Chemical Language Foundation 2026.
//
// A1.22: opt-in linear type must-consume / move discipline over MIR.
//
// This pass is backend-independent and only runs when a function actually
// mentions a type marked `linear` (or a type that owns one). It tracks one
// obligation state per MIR move-path node:
//
//   Absent    - no live linear value at this path (uninitialized, or a
//               non-linear variant case such as Option.None)
//   Live      - a linear value is currently owned here and must be consumed
//   Consumed  - consumed/moved/destroyed
//   Maybe     - represented naturally by bitwise joins of the above bits
//
// A linear value must be consumed exactly once on every normal exiting path:
// returning, falling out of a lexical scope (StorageDead), or being implicitly
// dropped (Drop/Destroy). Diverging paths (Unreachable, a call to a symbol
// marked `[noreturn]` / `@no_return` such as panic) do not return normally and
// are not required to consume; this is documented in the A1.22 report.
//
// Variant payloads (notably `Option<linear T>`) are tracked with the variant
// tag. `Option.None()` has no obligation; `Option.Some(payload)` is Live until
// the payload or the whole option is consumed. Branch conditions comparing a
// variant tag against a constant refine the possible-tag mask on each edge.

#include "MIRLinearCheck.h"
#include "MIRMovePath.h"

#include <algorithm>
#include <cstdint>
#include <deque>
#include <string>
#include <string_view>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace mir {

namespace {

constexpr uint8_t LIN_ABSENT = 1;
constexpr uint8_t LIN_LIVE = 2;
constexpr uint8_t LIN_CONSUMED = 4;

constexpr const char* kLinearNotConsumed = "SAFE-LINEAR-001";
constexpr const char* kLinearDoubleConsume = "SAFE-LINEAR-002";
constexpr const char* kTagFieldName = "__chx__vt_621827";

enum class OblKind : uint8_t {
    None = 0,
    Direct,
    CondVariant,
};

struct VariantInfo {
    bool valid = false;
    uint32_t case_count = 0;
    uint64_t all_mask = 0;
    uint64_t linear_mask = 0;
};

struct PathInfo {
    OblKind kind = OblKind::None;
    TypeId type = MIR_INVALID_ID;
};

struct LinState {
    std::vector<uint8_t> lin;
    std::vector<uint64_t> tag;
};

struct TagCondition {
    uint32_t path = MIR_INVALID_ID;
    uint64_t tag_value = 0;
    bool has_tag = false;
    MIRBinaryOp op = MIRBinaryOp::Eq;
};

bool is_descendant(const MIRFunction& fn, uint32_t path, uint32_t ancestor) {
    if (path == MIR_INVALID_ID || ancestor == MIR_INVALID_ID) return false;
    uint32_t p = path;
    for (uint32_t guard = 0; guard < 1024 && p != MIR_INVALID_ID &&
                             p < fn.move_paths.size();
         ++guard) {
        if (p == ancestor) return true;
        p = fn.move_paths[p].parent_path;
    }
    return false;
}

uint32_t child_field_path(const MIRFunction& fn, uint32_t path, uint32_t field_index) {
    if (path == MIR_INVALID_ID || path >= fn.move_paths.size()) return MIR_INVALID_ID;
    uint32_t child = fn.move_paths[path].first_child;
    for (uint32_t guard = 0; guard < 4096 && child != MIR_INVALID_ID &&
                             child < fn.move_paths.size();
         ++guard) {
        if (fn.move_paths[child].field_index == field_index) return child;
        child = fn.move_paths[child].next_sibling;
    }
    return MIR_INVALID_ID;
}

uint32_t child_array_path(const MIRFunction& fn, uint32_t path, uint32_t array_index) {
    if (path == MIR_INVALID_ID || path >= fn.move_paths.size()) return MIR_INVALID_ID;
    uint32_t child = fn.move_paths[path].first_child;
    for (uint32_t guard = 0; guard < 4096 && child != MIR_INVALID_ID &&
                             child < fn.move_paths.size();
         ++guard) {
        if (fn.move_paths[child].array_index == array_index) return child;
        child = fn.move_paths[child].next_sibling;
    }
    return MIR_INVALID_ID;
}

std::string_view constant_string(const MIRModule& module, ConstantId id) {
    if (id == MIR_INVALID_ID || id >= module.constants.size()) return {};
    const MIRConstant& c = module.constants.get(id);
    if (c.kind != MIRConstantKind::String) return {};
    const std::string& s = module.constants.data.text(c.data_offset);
    return std::string_view(s.data(), s.size());
}

bool constant_int(const MIRModule& module, ConstantId id, uint64_t& out) {
    if (id == MIR_INVALID_ID || id >= module.constants.size()) return false;
    const MIRConstant& c = module.constants.get(id);
    if (c.kind != MIRConstantKind::Int) return false;
    out = c.bits;
    return true;
}

uint32_t field_index_by_name(const MIRTypeTable& types, TypeId aggregate,
                             std::string_view name) {
    if (aggregate == MIR_INVALID_ID || aggregate >= types.types.size()) return MIR_INVALID_ID;
    const MIRTypeRecord& rec = types.types[aggregate];
    for (uint32_t i = 0; i < rec.data_count; ++i) {
        const MIRFieldInfo* f = types.field_of(aggregate, i);
        if (f != nullptr && types.field_name_view(*f) == name) return i;
    }
    return MIR_INVALID_ID;
}

class LinearAnalyzer {
public:
    LinearAnalyzer(const MIRModule& module, const MIRFunction& fn, uint32_t function_index)
        : module_(module), fn_(fn), types_(module.types), function_index_(function_index) {}

    MIRLinearCheckResult run();

private:
    const MIRModule& module_;
    const MIRFunction& fn_;
    const MIRTypeTable& types_;
    uint32_t function_index_ = MIR_INVALID_ID;
    MIRLinearCheckResult result_;

    std::vector<PathInfo> path_info_;
    std::vector<uint32_t> obligations_;
    std::unordered_map<TypeId, VariantInfo> variant_info_;
    std::unordered_map<ValueId, uint64_t> const_ints_;
    std::unordered_map<ValueId, uint32_t> address_paths_;
    std::unordered_set<ValueId> borrow_values_;
    std::unordered_set<ValueId> address_is_derived_field_;
    std::unordered_map<ValueId, uint32_t> tag_load_paths_;
    std::unordered_map<ValueId, TagCondition> tag_conditions_;
    std::unordered_set<ValueId> addr_of_consumed_;
    std::unordered_map<SymbolId, const MIRFunction*> func_by_symbol_;
    std::unordered_map<SymbolId, std::vector<TypeId>> callee_param_cache_;
    std::unordered_set<SymbolId> callee_param_built_;
    std::unordered_set<std::string> reported_;

    bool has_linear() const { return !obligations_.empty(); }

    const VariantInfo& variant_info(TypeId type) {
        auto it = variant_info_.find(type);
        if (it != variant_info_.end()) return it->second;
        VariantInfo info;
        if (type != MIR_INVALID_ID && type < types_.types.size()) {
            const MIRTypeRecord& rec = types_.types[type];
            if (rec.kind == MIRTypeKind::Variant) {
                info.valid = true;
                uint32_t case_index = 0;
                for (uint32_t i = 0; i < rec.data_count; ++i) {
                    const MIRFieldInfo* f = types_.field_of(type, i);
                    if (!f || f->kind != static_cast<uint8_t>(MIRFieldKind::VariantCase)) {
                        continue;
                    }
                    if (case_index < 63) {
                        info.all_mask |= (uint64_t(1) << case_index);
                        if (mir_type_contains_linear(types_, f->type)) {
                            info.linear_mask |= (uint64_t(1) << case_index);
                        }
                    } else if (case_index < 64) {
                        info.all_mask |= (uint64_t(1) << case_index);
                        if (mir_type_contains_linear(types_, f->type)) {
                            info.linear_mask |= (uint64_t(1) << case_index);
                        }
                    } else {
                        // More than 64 cases: conservatively treat tags as
                        // unknown; linear_mask covers all bits when any case is
                        // linear so no conditional acceptance is possible.
                        info.all_mask = UINT64_MAX;
                        if (mir_type_contains_linear(types_, f->type)) {
                            info.linear_mask = UINT64_MAX;
                        }
                    }
                    ++case_index;
                }
                info.case_count = case_index;
                if (case_index == 0) {
                    info.all_mask = UINT64_MAX;
                    if (rec.contains_linear) info.linear_mask = UINT64_MAX;
                }
            }
        }
        auto inserted = variant_info_.emplace(type, info);
        return inserted.first->second;
    }

    bool variant_case_index(TypeId type, std::string_view name, uint64_t& out) const {
        if (type == MIR_INVALID_ID || type >= types_.types.size()) return false;
        const MIRTypeRecord& rec = types_.types[type];
        if (rec.kind != MIRTypeKind::Variant) return false;
        uint32_t case_index = 0;
        for (uint32_t i = 0; i < rec.data_count; ++i) {
            const MIRFieldInfo* f = types_.field_of(type, i);
            if (!f || f->kind != static_cast<uint8_t>(MIRFieldKind::VariantCase)) continue;
            if (types_.field_name_view(*f) == name) {
                out = case_index;
                return true;
            }
            ++case_index;
        }
        return false;
    }

    uint8_t state_for_tag(TypeId type, uint64_t mask) const {
        if (mask == 0) return LIN_ABSENT;
        const MIRTypeRecord& rec = types_.types[type];
        if (rec.is_linear) return LIN_LIVE;
        VariantInfo info;
        auto it = variant_info_.find(type);
        if (it != variant_info_.end()) info = it->second;
        else {
            // Compute a minimal mask if not cached yet (condition is rare here).
            info = const_cast<LinearAnalyzer*>(this)->variant_info(type);
            it = variant_info_.find(type);
            if (it != variant_info_.end()) info = it->second;
        }
        const uint64_t all = info.all_mask ? info.all_mask : UINT64_MAX;
        const uint64_t lin = info.linear_mask;
        uint8_t bits = 0;
        if ((mask & lin) != 0) bits |= LIN_LIVE;
        if ((mask & (~lin & all)) != 0) bits |= LIN_ABSENT;
        if (bits == 0) bits = LIN_ABSENT;
        return bits;
    }

    void report(uint32_t block, uint32_t inst, uint32_t path, const char* code,
                std::string message) {
        std::string key = std::to_string(block) + ":" + std::to_string(inst) + ":" +
                          (code ? code : "") + ":" + std::to_string(path) + ":" + message;
        if (!reported_.insert(key).second) return;
        MIRLinearDiagnostic d;
        d.function_index = function_index_;
        d.block_index = block;
        d.inst_index = inst;
        d.path = path;
        d.code = code;
        d.message = std::move(message);
        if (inst < fn_.instructions.size()) {
            const uint32_t src = fn_.instructions[inst].source_index;
            if (src != MIR_NO_SOURCE && src < fn_.sources.size()) {
                d.loc = fn_.sources[src];
                d.has_loc = true;
            }
        }
        result_.diagnostics.push_back(std::move(d));
        if (result_.diagnostics.size() > 64) {
            // Enough diagnostics to fail the compile; avoid runaway output on
            // heavily repeated loops. The first diagnostic is what ASTProcessor
            // reports.
        }
    }

    std::string type_label(TypeId type) const {
        if (type == MIR_INVALID_ID || type >= types_.types.size()) return "?";
        std::string name = types_.name_of(type);
        if (name.empty()) {
            const MIRTypeRecord& r = types_.types[type];
            switch (r.kind) {
                case MIRTypeKind::Struct: name = "struct"; break;
                case MIRTypeKind::Variant: name = "variant"; break;
                case MIRTypeKind::Union: name = "union"; break;
                case MIRTypeKind::Array: name = "array"; break;
                default: name = "linear"; break;
            }
        }
        return name;
    }

    std::vector<uint32_t> sub_obligations(uint32_t target) const {
        std::vector<uint32_t> out;
        if (target == MIR_INVALID_ID) return out;
        for (uint32_t p : obligations_) {
            if (is_descendant(fn_, p, target)) out.push_back(p);
        }
        return out;
    }

    OblKind kind_of_path(uint32_t path) const {
        if (path == MIR_INVALID_ID || path >= path_info_.size()) return OblKind::None;
        return path_info_[path].kind;
    }

    uint32_t root_place_of_path(uint32_t path) const {
        if (path == MIR_INVALID_ID || path >= fn_.move_paths.size()) return MIR_INVALID_ID;
        return fn_.move_paths[path].root_place;
    }

    bool path_is_parameter(uint32_t path) const {
        const PlaceId place = root_place_of_path(path);
        if (place == MIR_INVALID_ID || place >= fn_.places.size()) return false;
        const auto sc = static_cast<MIRStorageClass>(fn_.places[place].storage_class);
        return sc == MIRStorageClass::Parameter || sc == MIRStorageClass::Global;
    }

    void initialize_entry_state(LinState& st) const {
        st.lin.assign(fn_.move_paths.size(), 0);
        st.tag.assign(fn_.move_paths.size(), 0);
        for (uint32_t p : obligations_) st.lin[p] = LIN_ABSENT;
        for (const MIRPlaceDef& place : fn_.places) {
            const auto sc = static_cast<MIRStorageClass>(place.storage_class);
            if (sc != MIRStorageClass::Parameter && sc != MIRStorageClass::Global) continue;
            if (place.move_path_id == MIR_INVALID_ID) continue;
            initialize_unknown(st, place.move_path_id);
        }
    }

    void initialize_unknown(LinState& st, uint32_t path) const {
        for (uint32_t p : sub_obligations(path)) {
            if (path_info_[p].kind == OblKind::Direct) {
                st.lin[p] = LIN_LIVE;
            } else if (path_info_[p].kind == OblKind::CondVariant) {
                VariantInfo info = const_cast<LinearAnalyzer*>(this)->variant_info(path_info_[p].type);
                if (info.all_mask == 0) info.all_mask = UINT64_MAX;
                st.tag[p] = info.all_mask;
                st.lin[p] = state_for_tag(path_info_[p].type, info.all_mask);
                if ((st.lin[p] & LIN_LIVE) == 0) st.lin[p] |= LIN_LIVE;
                st.lin[p] |= LIN_ABSENT;
            }
        }
    }

    void reset_obligations(LinState& st, uint32_t path) const {
        for (uint32_t p : sub_obligations(path)) {
            st.lin[p] = LIN_ABSENT;
            st.tag[p] = 0;
        }
    }

    bool merge_state(LinState& dest, const LinState& src) const {
        bool changed = false;
        for (uint32_t p : obligations_) {
            const uint8_t joined = dest.lin[p] | src.lin[p];
            if (joined != dest.lin[p]) {
                dest.lin[p] = joined;
                changed = true;
            }
            const uint64_t tj = dest.tag[p] | src.tag[p];
            if (tj != dest.tag[p]) {
                dest.tag[p] = tj;
                changed = true;
            }
        }
        return changed;
    }

    bool check_dest_overwrite(LinState& st, uint32_t path, uint32_t block,
                              uint32_t inst, const char* what) {
        bool ok = true;
        for (uint32_t p : sub_obligations(path)) {
            if ((st.lin[p] & LIN_LIVE) != 0) {
                report(block, inst, p, kLinearNotConsumed,
                       std::string("linear_not_consumed: ") + what +
                           " overwrites an unconsumed linear value of type '" +
                           type_label(path_info_[p].type) + "'");
                ok = false;
            }
        }
        return ok;
    }

    // Consume every obligation under `path` as a whole-value move. Direct
    // obligations require a definitely-live value; conditional variant
    // obligations allow an absent (None) value.
    bool consume_subtree(LinState& st, uint32_t path, uint32_t block, uint32_t inst,
                         const char* what, bool payload_only,
                         std::unordered_set<uint32_t>* pending = nullptr) {
        bool ok = true;
        const auto list = sub_obligations(path);
        for (uint32_t p : list) {
            const OblKind k = path_info_[p].kind;
            const uint8_t state = st.lin[p];
            if (k == OblKind::Direct) {
                if ((state & LIN_CONSUMED) != 0) {
                    report(block, inst, p, kLinearDoubleConsume,
                           std::string("linear_double_consume: ") + what +
                               " consumes an already consumed linear value of type '" +
                               type_label(path_info_[p].type) + "'");
                    ok = false;
                    continue;
                }
                if ((state & LIN_LIVE) == 0 || state != LIN_LIVE) {
                    report(block, inst, p, kLinearNotConsumed,
                           std::string("linear_not_consumed: ") + what +
                               " consumes an uninitialized or conditionally consumed "
                               "linear value of type '" +
                               type_label(path_info_[p].type) + "'");
                    ok = false;
                    continue;
                }
                st.lin[p] = LIN_CONSUMED;
            } else if (k == OblKind::CondVariant) {
                if ((state & LIN_CONSUMED) != 0) {
                    report(block, inst, p, kLinearDoubleConsume,
                           std::string("linear_double_consume: ") + what +
                               " consumes an already consumed variant value of type '" +
                               type_label(path_info_[p].type) + "'");
                    ok = false;
                    continue;
                }
                if (payload_only) {
                    const VariantInfo info = variant_info(path_info_[p].type);
                    const uint64_t mask = st.tag[p];
                    if (mask == 0 || (mask & ~info.linear_mask) != 0) {
                        report(block, inst, p, kLinearDoubleConsume,
                               std::string("linear_use_after_consume: ") + what +
                                   " consumes a linear variant payload without proving "
                                   "the active case is the linear case (type '" +
                                   type_label(path_info_[p].type) + "')");
                        ok = false;
                        continue;
                    }
                    if ((state & LIN_LIVE) == 0) {
                        report(block, inst, p, kLinearNotConsumed,
                               std::string("linear_not_consumed: ") + what +
                                   " consumes an uninitialized linear variant payload (type '" +
                                   type_label(path_info_[p].type) + "')");
                        ok = false;
                        continue;
                    }
                }
                st.lin[p] = LIN_CONSUMED;
            }
            if (pending != nullptr) pending->insert(p);
        }
        return ok;
    }

    // Move a complete value from `src` to `dst`: the source obligations are
    // consumed and the destination receives fresh obligations (preserving a
    // conditional variant's tag mask, e.g. Option.None stays None).
    bool transfer_whole(LinState& st, uint32_t src, uint32_t dst, uint32_t block,
                        uint32_t inst, const char* what,
                        std::unordered_set<uint32_t>* pending = nullptr) {
        if (src == MIR_INVALID_ID || dst == MIR_INVALID_ID) return true;
        const auto src_list = sub_obligations(src);
        const auto dst_list = sub_obligations(dst);
        if (src_list.empty() && dst_list.empty()) return true;
        if (!check_dest_overwrite(st, dst, block, inst, what)) {
            // Still consume the source so follow-up uses do not repeat the same
            // leak/double diagnosis.
        }
        struct Captured {
            uint8_t state = 0;
            uint64_t tag = 0;
            TypeId type = MIR_INVALID_ID;
        };
        std::vector<Captured> captured;
        captured.reserve(src_list.size());
        for (uint32_t p : src_list) {
            captured.push_back({st.lin[p], st.tag[p], path_info_[p].type});
        }
        bool ok = consume_subtree(st, src, block, inst, what, false, pending);
        // Reset the destination to a clean state before applying the source.
        for (uint32_t p : dst_list) {
            st.lin[p] = LIN_ABSENT;
            st.tag[p] = 0;
        }
        const size_t n = std::min(dst_list.size(), captured.size());
        for (size_t i = 0; i < n; ++i) {
            uint32_t dp = dst_list[i];
            const Captured& c = captured[i];
            if (path_info_[dp].kind == OblKind::Direct) {
                if ((c.state & LIN_LIVE) == 0) {
                    // Moving a value whose linear part was absent/uninitialized
                    // is not a valid source for a direct obligation.
                    report(block, inst, dp, kLinearNotConsumed,
                           std::string("linear_not_consumed: ") + what +
                               " moves an uninitialized linear value of type '" +
                               type_label(path_info_[dp].type) + "'");
                    st.lin[dp] = LIN_ABSENT;
                    ok = false;
                } else {
                    st.lin[dp] = LIN_LIVE;
                }
            } else if (path_info_[dp].kind == OblKind::CondVariant) {
                uint64_t mask = c.tag;
                if (mask == 0) {
                    VariantInfo info = variant_info(path_info_[dp].type);
                    mask = info.all_mask ? info.all_mask : UINT64_MAX;
                }
                st.tag[dp] = mask;
                st.lin[dp] = state_for_tag(path_info_[dp].type, mask);
            }
        }
        // If the destination has more obligations than the source captured
        // (type mismatch or partially tracked), initialize conservatively.
        for (size_t i = n; i < dst_list.size(); ++i) {
            uint32_t dp = dst_list[i];
            if (path_info_[dp].kind == OblKind::Direct) {
                st.lin[dp] = LIN_LIVE;
            } else if (path_info_[dp].kind == OblKind::CondVariant) {
                VariantInfo info = variant_info(path_info_[dp].type);
                st.tag[dp] = info.all_mask ? info.all_mask : UINT64_MAX;
                st.lin[dp] = state_for_tag(path_info_[dp].type, st.tag[dp]) | LIN_LIVE |
                             LIN_ABSENT;
            }
        }
        return ok;
    }

    // Initialize a destination place from a non-linear/scalar source or an
    // unknown runtime result (e.g., an sret call). The caller has normally
    // checked for overwrite already.
    void init_unknown_checked(LinState& st, uint32_t dst, uint32_t block,
                              uint32_t inst, const char* what) {
        check_dest_overwrite(st, dst, block, inst, what);
        reset_obligations(st, dst);
        initialize_unknown(st, dst);
    }

    void init_direct_construction(LinState& st, uint32_t path) {
        if (path == MIR_INVALID_ID) return;
        if (kind_of_path(path) == OblKind::Direct) {
            const uint8_t state = st.lin[path];
            if ((state & LIN_CONSUMED) != 0) return; // will be diagnosed by caller
            if ((state & LIN_LIVE) == 0) st.lin[path] = LIN_LIVE;
        }
    }

    uint32_t project_field_path(uint32_t base_path, TypeId aggregate_type,
                                const MIROperand& projection) const {
        if (base_path == MIR_INVALID_ID) return MIR_INVALID_ID;
        if (projection.kind() == MIROperandKind::Constant) {
            const std::string_view name = constant_string(module_, projection.id);
            if (name.empty()) return base_path;
            const uint32_t field = field_index_by_name(types_, aggregate_type, name);
            if (field != MIR_INVALID_ID) {
                const uint32_t child = child_field_path(fn_, base_path, field);
                if (child != MIR_INVALID_ID) return child;
            }
            return base_path;
        }
        if (projection.kind() == MIROperandKind::Value) {
            auto it = const_ints_.find(projection.id);
            if (it != const_ints_.end()) {
                const uint32_t child =
                    child_array_path(fn_, base_path, static_cast<uint32_t>(it->second));
                if (child != MIR_INVALID_ID) return child;
            }
            return base_path;
        }
        return base_path;
    }

    uint32_t operand_path(const MIROperand& op) const {
        if (op.kind() == MIROperandKind::Place && op.id < fn_.places.size()) {
            const auto sc = static_cast<MIRStorageClass>(fn_.places[op.id].storage_class);
            if (sc == MIRStorageClass::FrameField || sc == MIRStorageClass::FramePtr) {
                return MIR_INVALID_ID;
            }
            return fn_.places[op.id].move_path_id;
        }
        if (op.kind() == MIROperandKind::Value) {
            auto it = address_paths_.find(op.id);
            if (it != address_paths_.end()) return it->second;
        }
        return MIR_INVALID_ID;
    }

    TypeId operand_aggregate_type(const MIROperand& op) const {
        if (op.kind() == MIROperandKind::Place && op.id < fn_.places.size()) {
            return fn_.places[op.id].type;
        }
        if (op.kind() == MIROperandKind::Value && op.id < fn_.values.size()) {
            return fn_.values[op.id].type;
        }
        return MIR_INVALID_ID;
    }

    TypeId operand_value_type(const MIROperand& op) const {
        if (op.kind() == MIROperandKind::Value && op.id < fn_.values.size()) {
            return fn_.values[op.id].type;
        }
        if (op.kind() == MIROperandKind::Place && op.id < fn_.places.size()) {
            return fn_.places[op.id].type;
        }
        return op.type();
    }

    const std::vector<TypeId>& callee_param_types(SymbolId sym) {
        auto built = callee_param_built_.find(sym);
        if (built != callee_param_built_.end()) {
            return callee_param_cache_[sym];
        }
        callee_param_built_.insert(sym);
        auto& out = callee_param_cache_[sym];
        auto it = func_by_symbol_.find(sym);
        if (it == func_by_symbol_.end() || it->second == nullptr) return out;
        const MIRFunction* callee = it->second;
        for (const MIRPlaceDef& p : callee->places) {
            if (static_cast<MIRStorageClass>(p.storage_class) != MIRStorageClass::Parameter) {
                continue;
            }
            out.push_back(p.type);
        }
        return out;
    }

    TypeId callee_param_type(SymbolId sym, uint32_t arg_index) {
        if (sym == MIR_INVALID_ID) return MIR_INVALID_ID;
        const auto& params = callee_param_types(sym);
        if (arg_index < params.size()) return params[arg_index];
        return MIR_INVALID_ID;
    }

    bool check_consumed_ancestor(LinState& st, uint32_t path, uint32_t block,
                                 uint32_t inst, const char* what) {
        uint32_t p = path;
        for (uint32_t guard = 0; guard < 1024 && p != MIR_INVALID_ID &&
                                 p < fn_.move_paths.size();
             ++guard) {
            if (kind_of_path(p) != OblKind::None &&
                (st.lin[p] & LIN_CONSUMED) != 0) {
                report(block, inst, p, kLinearDoubleConsume,
                       std::string("linear_use_after_consume: ") + what +
                           " uses an already consumed linear value of type '" +
                           type_label(path_info_[p].type) + "'");
                return false;
            }
            p = fn_.move_paths[p].parent_path;
        }
        return true;
    }

    void handle_store_tag(LinState& st, uint32_t path, const MIROperand& value,
                          uint32_t block, uint32_t inst) {
        if (path == MIR_INVALID_ID) return;
        const OblKind k = kind_of_path(path);
        if (k == OblKind::None) return;
        bool known = false;
        uint64_t tag_value = 0;
        if (value.kind() == MIROperandKind::Constant) {
            known = constant_int(module_, value.id, tag_value);
        } else if (value.kind() == MIROperandKind::Value) {
            auto it = const_ints_.find(value.id);
            if (it != const_ints_.end()) {
                known = true;
                tag_value = it->second;
            }
        }
        const uint64_t mask = known ? (uint64_t(1) << (tag_value & 63)) : UINT64_MAX;
        if (k == OblKind::Direct) {
            st.lin[path] = LIN_LIVE;
            return;
        }
        // Conditional variant construction/assignment.
        const uint8_t old = st.lin[path];
        if ((old & LIN_LIVE) != 0) {
            report(block, inst, path, kLinearNotConsumed,
                   "linear_not_consumed: assigning a new variant tag overwrites an "
                   "unconsumed linear variant of type '" + type_label(path_info_[path].type) +
                       "'");
        }
        st.tag[path] = mask;
        st.lin[path] = state_for_tag(path_info_[path].type, mask);
    }

    void apply_field_store(LinState& st, uint32_t block, uint32_t inst,
                           const MIROperand& base, const MIROperand& projection,
                           const MIROperand& value, std::unordered_set<uint32_t>& pending) {
        (void)pending;
        uint32_t base_path = operand_path(base);
        TypeId base_type = operand_aggregate_type(base);
        const bool base_is_variant_obligation =
            base_path != MIR_INVALID_ID &&
            kind_of_path(base_path) == OblKind::CondVariant;

        const bool is_tag = projection.kind() == MIROperandKind::Constant &&
                            constant_string(module_, projection.id) == kTagFieldName;
        if (is_tag && base_path != MIR_INVALID_ID && kind_of_path(base_path) != OblKind::None) {
            handle_store_tag(st, base_path, value, block, inst);
            // A tag store is usually accompanied by payload stores; no source
            // linear consumption is expected from the tag value itself.
            return;
        }

        uint32_t target_path = base_path;
        TypeId field_type = MIR_INVALID_ID;
        if (base_path != MIR_INVALID_ID && base_type != MIR_INVALID_ID &&
            base_type < types_.types.size()) {
            target_path = project_field_path(base_path, base_type, projection);
            if (projection.kind() == MIROperandKind::Constant) {
                const uint32_t field = field_index_by_name(
                    types_, base_type, constant_string(module_, projection.id));
                if (field != MIR_INVALID_ID) {
                    const MIRFieldInfo* fi = types_.field_of(base_type, field);
                    if (fi) field_type = fi->type;
                }
            } else if (projection.kind() == MIROperandKind::Value) {
                const MIRTypeRecord& rec = types_.types[base_type];
                if (rec.kind == MIRTypeKind::Array) field_type = rec.element;
            }
        }

        const bool value_is_place = value.kind() == MIROperandKind::Place;
        const uint32_t src_path = value_is_place ? operand_path(value) : MIR_INVALID_ID;
        const bool src_has_obligations = src_path != MIR_INVALID_ID &&
                                         !sub_obligations(src_path).empty();
        const TypeId value_type = operand_value_type(value);

        if (target_path != MIR_INVALID_ID) {
            const bool target_has_obligations = !sub_obligations(target_path).empty();
            const OblKind target_kind = kind_of_path(target_path);

            // Variant payload construction / field write under a conditional
            // variant. The variant tag was stored before its payload.
            if (base_is_variant_obligation && target_path == base_path &&
                kind_of_path(target_path) == OblKind::CondVariant) {
                if ((st.lin[target_path] & LIN_CONSUMED) != 0) {
                    report(block, inst, target_path, kLinearDoubleConsume,
                           "linear_use_after_consume: writing a payload field of an "
                           "already consumed linear variant '" +
                               type_label(path_info_[target_path].type) + "'");
                } else if (src_has_obligations) {
                    consume_subtree(st, src_path, block, inst, "field assignment", false,
                                    nullptr);
                }
                if ((st.lin[target_path] & LIN_CONSUMED) == 0) {
                    if (st.tag[target_path] == 0) {
                        VariantInfo info = variant_info(path_info_[target_path].type);
                        st.tag[target_path] = info.all_mask ? info.all_mask : UINT64_MAX;
                    }
                    st.lin[target_path] =
                        state_for_tag(path_info_[target_path].type, st.tag[target_path]);
                    if ((st.lin[target_path] & LIN_LIVE) == 0 &&
                        mir_type_contains_linear(types_, value_type)) {
                        st.lin[target_path] |= LIN_LIVE;
                    }
                }
                return;
            }

            if (src_has_obligations) {
                // Moving a linear value into a field/subobject destination.
                transfer_whole(st, src_path, target_path, block, inst, "field assignment",
                               nullptr);
                return;
            }

            if (value.kind() == MIROperandKind::Value &&
                mir_type_contains_linear(types_, value_type)) {
                // A linear aggregate carried as an SSA value would be a copy.
                report(block, inst, target_path, kLinearDoubleConsume,
                       "linear_copy_forbidden: storing a linear value of type '" +
                           type_label(value_type) +
                           "' by value copies it; move the value explicitly");
                return;
            }

            if (target_kind == OblKind::Direct) {
                const uint8_t state = st.lin[target_path];
                if ((state & LIN_CONSUMED) != 0) {
                    report(block, inst, target_path, kLinearDoubleConsume,
                           "linear_use_after_consume: writing a field of an already "
                           "consumed linear value of type '" +
                               type_label(path_info_[target_path].type) + "'");
                } else if ((state & LIN_LIVE) == 0) {
                    st.lin[target_path] = LIN_LIVE;
                }
                return;
            }

            // A field whose type itself owns linear values but whose projection
            // path had no dedicated child (conservative fallback: initialize
            // the target subtree).
            if (target_has_obligations && mir_type_contains_linear(types_, field_type)) {
                init_unknown_checked(st, target_path, block, inst, "field assignment");
                return;
            }

            if (target_has_obligations && target_kind == OblKind::None) {
                // Writing a non-linear field of a wrapper has no effect on its
                // linear children.
                return;
            }
        } else if (src_has_obligations) {
            // Destination is a raw pointer/sret field: moving a linear value
            // into it consumes the source.
            consume_subtree(st, src_path, block, inst, "field move", false, nullptr);
            return;
        }

        // A 3-op field store into an untracked destination can still move a
        // linear source into a returned aggregate field; handled above when
        // src_has_obligations. Otherwise no linear state changes.
        if (value.kind() == MIROperandKind::Value &&
            mir_type_contains_linear(types_, value_type) && base_path == MIR_INVALID_ID) {
            report(block, inst, MIR_INVALID_ID, kLinearDoubleConsume,
                   "linear_copy_forbidden: storing a linear value of type '" +
                       type_label(value_type) + "' by value copies it");
        }
    }

    void apply_store(LinState& st, const MIRInstruction& inst, uint32_t block,
                     uint32_t inst_index, const MIROperand* ops,
                     std::unordered_set<uint32_t>& pending) {
        if (ops == nullptr) return;
        if (inst.operand_count >= 3) {
            // Field/element projection store: base, field/index, value.
            apply_field_store(st, block, inst_index, ops[0], ops[1], ops[2], pending);
            return;
        }
        if (inst.operand_count < 2) return;
        const MIROperand& dst = ops[0];
        const MIROperand& src = ops[1];
        uint32_t dst_path = operand_path(dst);
        const bool src_is_place = src.kind() == MIROperandKind::Place;
        uint32_t src_path = src_is_place ? operand_path(src) : MIR_INVALID_ID;
        const TypeId src_type = operand_value_type(src);
        const TypeId dst_type = operand_value_type(dst);
        const bool src_has_obligations =
            src_path != MIR_INVALID_ID && !sub_obligations(src_path).empty();
        const bool dst_has_obligations =
            dst_path != MIR_INVALID_ID && !sub_obligations(dst_path).empty();

        if (dst_has_obligations) {
            if (src_is_place && src_has_obligations) {
                transfer_whole(st, src_path, dst_path, block, inst_index, "assignment",
                               nullptr);
                return;
            }
            if (src.kind() == MIROperandKind::Value &&
                mir_type_contains_linear(types_, src_type)) {
                if (addr_of_consumed_.count(src.id) != 0) {
                    check_consumed_ancestor(st, dst_path, block, inst_index,
                                            "assignment");
                }
                report(block, inst_index, dst_path, kLinearDoubleConsume,
                       "linear_copy_forbidden: assigning a linear value of type '" +
                           type_label(src_type) +
                           "' by value copies it; move the value explicitly");
                return;
            }
            if (src_is_place && !src_has_obligations) {
                // Scalar/aggregate construction into a linear destination.
                init_unknown_checked(st, dst_path, block, inst_index, "assignment");
                return;
            }
            if (src.kind() == MIROperandKind::Value &&
                addr_of_consumed_.count(src.id) != 0 &&
                (types_.get(dst_type).kind == MIRTypeKind::Pointer ||
                 types_.get(dst_type).kind == MIRTypeKind::Reference)) {
                report(block, inst_index, dst_path, kLinearDoubleConsume,
                       "linear_use_after_consume: taking a pointer to an already "
                       "consumed linear value");
                return;
            }
            // Any other Value initializer (constant/zeroed/etc.) constructs the
            // destination; old live values are overwrite errors.
            init_unknown_checked(st, dst_path, block, inst_index, "assignment");
            return;
        }

        // Untracked destination (raw pointer/sret destination or non-linear).
        if (src_is_place && src_has_obligations) {
            consume_subtree(st, src_path, block, inst_index, "move out", false, nullptr);
            return;
        }
        if (src.kind() == MIROperandKind::Value &&
            mir_type_contains_linear(types_, src_type)) {
            report(block, inst_index, MIR_INVALID_ID, kLinearDoubleConsume,
                   "linear_copy_forbidden: copying a linear value of type '" +
                       type_label(src_type) + "' through a raw destination");
        }
    }

    void apply_call(LinState& st, const MIRInstruction& inst, uint32_t block,
                    uint32_t inst_index, const MIROperand* ops,
                    std::unordered_set<uint32_t>& pending) {
        if (ops == nullptr || inst.operand_count == 0) return;
        const bool sret_result =
            inst.operand_count >= 2 && ops[1].kind() == MIROperandKind::Place &&
            inst.result_or_place != MIR_INVALID_ID &&
            ops[1].id == inst.result_or_place;
        uint32_t arg_start = 1;
        TypeId sret_dest_type = MIR_INVALID_ID;
        if (sret_result) {
            arg_start = 2;
            sret_dest_type = ops[1].type();
            if (ops[1].id < fn_.places.size()) {
                sret_dest_type = fn_.places[ops[1].id].type;
            }
        }
        SymbolId callee_sym = MIR_INVALID_ID;
        if (ops[0].kind() == MIROperandKind::Symbol) callee_sym = ops[0].id;

        for (uint32_t i = arg_start; i < inst.operand_count; ++i) {
            const MIROperand& arg = ops[i];
            const uint32_t arg_index = i - arg_start;
            const TypeId declared_param =
                callee_sym != MIR_INVALID_ID ? callee_param_type(callee_sym, arg_index)
                                             : MIR_INVALID_ID;
            bool param_by_value_linear = false;
            bool have_symbol_mask = false;
            if (callee_sym != MIR_INVALID_ID && callee_sym < module_.symbols.size()) {
                const MIRSymbolRecord& crec = module_.symbols.get(callee_sym);
                const uint64_t mask = crec.by_value_aggregate_mask;
                if (mask != 0 &&
                    crec.type != MIR_INVALID_ID && crec.type < types_.types.size()) {
                    have_symbol_mask = true;
                    const uint32_t abi_index =
                        arg_index + (sret_result ? 1u : 0u);
                    if (abi_index < 64 && ((mask >> abi_index) & 1u) != 0) {
                        const MIRTypeRecord& ft = types_.types[crec.type];
                        if (ft.kind == MIRTypeKind::Function &&
                            abi_index < ft.data_count) {
                            const TypeId abi_t = types_.data_at(ft.data_offset + abi_index);
                            if (abi_t != MIR_INVALID_ID && abi_t < types_.types.size()) {
                                const MIRTypeRecord& pr = types_.types[abi_t];
                                if (pr.kind == MIRTypeKind::Pointer ||
                                    pr.kind == MIRTypeKind::Reference) {
                                    param_by_value_linear =
                                        mir_type_contains_linear(types_, pr.element);
                                } else {
                                    param_by_value_linear =
                                        mir_type_contains_linear(types_, abi_t);
                                }
                            }
                        }
                    }
                }
            }
            if (!have_symbol_mask) {
                param_by_value_linear =
                    mir_type_contains_linear(types_, declared_param);
            }

            uint32_t path = MIR_INVALID_ID;
            bool is_borrow = false;
            bool derived_field = false;
            if (arg.kind() == MIROperandKind::Place) {
                path = operand_path(arg);
            } else if (arg.kind() == MIROperandKind::Value) {
                auto it = address_paths_.find(arg.id);
                if (it != address_paths_.end()) path = it->second;
                is_borrow = borrow_values_.count(arg.id) != 0;
                derived_field = address_is_derived_field_.count(arg.id) != 0;
                if (arg.id < fn_.values.size()) {
                    const uint32_t def = fn_.values[arg.id].def_inst;
                    if (def < fn_.instructions.size()) {
                        const MIROpcode op = fn_.instructions[def].opcode();
                        if (op == MIROpcode::Borrow || op == MIROpcode::BorrowMut) {
                            is_borrow = true;
                        }
                        if (op == MIROpcode::FieldAddr || op == MIROpcode::IndexAddr) {
                            derived_field = true;
                        }
                    }
                }
            }
            if (path == MIR_INVALID_ID) {
                // A direct SSA value copy of a linear aggregate is a copy, not a
                // move; reject rather than silently duplicating it.
                if (arg.kind() == MIROperandKind::Value &&
                    mir_type_contains_linear(types_, arg.type()) &&
                    !is_borrow) {
                    report(block, inst_index, MIR_INVALID_ID, kLinearDoubleConsume,
                           "linear_copy_forbidden: passing a linear value by value "
                           "through an untracked temporary copies it");
                }
                continue;
            }
            if (sub_obligations(path).empty()) continue;

            if (is_borrow) {
                check_consumed_ancestor(st, path, block, inst_index, "borrow");
                continue;
            }

            if (!param_by_value_linear) {
                if (arg.kind() == MIROperandKind::Place) {
                    // Passing a place directly without a by-value linear
                    // parameter lowers to a borrow/pointer use.
                    check_consumed_ancestor(st, path, block, inst_index,
                                            "pointer/reference argument");
                }
                // A pointer/reference argument may still be a raw-pointer
                // escape; leaving the obligation live means a later scope exit
                // rejects an unconsumed linear value. If the value was already
                // moved, the borrow-level check above caught it.
                continue;
            }

            // By-value linear parameter: the argument value is consumed.
            bool has_pending = false;
            for (uint32_t p : sub_obligations(path)) {
                if (pending.count(p) != 0) {
                    pending.erase(p);
                    has_pending = true;
                }
            }
            if (has_pending) {
                // The lowering emitted MoveOut immediately before this call.
                continue;
            }
            const bool payload = derived_field && kind_of_path(path) == OblKind::CondVariant;
            consume_subtree(st, path, block, inst_index, "by-value argument", payload,
                            nullptr);
        }

        if (sret_result) {
            uint32_t dst_path = operand_path(ops[1]);
            if (dst_path != MIR_INVALID_ID && !sub_obligations(dst_path).empty()) {
                init_unknown_checked(st, dst_path, block, inst_index, "call result");
            } else if (mir_type_contains_linear(types_, sret_dest_type)) {
                // Raw destination (e.g., construction into a caller frame):
                // nothing local to track.
            }
        }
    }

    void apply_init(LinState& st, const MIRInstruction& inst, uint32_t block,
                    uint32_t inst_index, const MIROperand* ops,
                    std::unordered_set<uint32_t>& pending) {
        (void)pending;
        if (ops == nullptr || inst.operand_count < 2) return;
        if (ops[0].kind() != MIROperandKind::Place) return;
        const uint32_t dst_path = operand_path(ops[0]);
        if (dst_path == MIR_INVALID_ID) return;
        const TypeId dst_type = operand_value_type(ops[0]);
        if (!mir_type_contains_linear(types_, dst_type)) return;
        // Constructor invocation writes the destination; its arguments were
        // already consumed by explicit moves when linear. Initialize the
        // destination conservatively.
        init_unknown_checked(st, dst_path, block, inst_index, "constructor");
    }

    bool apply_instruction(LinState& st, uint32_t block, uint32_t inst_index,
                           std::unordered_set<uint32_t>& pending, bool& diverged) {
        const MIRInstruction& inst = fn_.instructions[inst_index];
        const MIROperand* ops =
            inst.operand_count == 0 ? nullptr : &fn_.operands[inst.operand_offset];

        switch (inst.opcode()) {
            case MIROpcode::StorageLive: {
                if (ops != nullptr && ops[0].kind() == MIROperandKind::Place &&
                    ops[0].id < fn_.places.size()) {
                    const auto sc = static_cast<MIRStorageClass>(
                        fn_.places[ops[0].id].storage_class);
                    if (sc != MIRStorageClass::Parameter && sc != MIRStorageClass::Global) {
                        const uint32_t path = operand_path(ops[0]);
                        if (path != MIR_INVALID_ID) reset_obligations(st, path);
                    }
                }
                break;
            }
            case MIROpcode::StorageDead: {
                if (ops != nullptr && ops[0].kind() == MIROperandKind::Place &&
                    ops[0].id < fn_.places.size()) {
                    const auto sc = static_cast<MIRStorageClass>(
                        fn_.places[ops[0].id].storage_class);
                    if (sc != MIRStorageClass::Parameter && sc != MIRStorageClass::Global) {
                        const uint32_t path = operand_path(ops[0]);
                        if (path != MIR_INVALID_ID) {
                            for (uint32_t p : sub_obligations(path)) {
                                if ((st.lin[p] & LIN_LIVE) != 0) {
                                    report(block, inst_index, p, kLinearNotConsumed,
                                           "linear_not_consumed: linear value of type '" +
                                               type_label(path_info_[p].type) +
                                               "' reaches scope exit without being consumed");
                                }
                            }
                            reset_obligations(st, path);
                        }
                    }
                }
                break;
            }
            case MIROpcode::MemSet: {
                if (ops == nullptr) break;
                uint32_t path = operand_path(ops[0]);
                if (path == MIR_INVALID_ID) break;
                if (sub_obligations(path).empty()) break;
                bool ok = check_dest_overwrite(st, path, block, inst_index, "zero initialization");
                (void) ok;
                // A memset may start a new construction: reset descendants, and
                // mark a directly linear target live (it owns storage now).
                const bool self_direct = kind_of_path(path) == OblKind::Direct;
                reset_obligations(st, path);
                if (self_direct) st.lin[path] = LIN_LIVE;
                break;
            }
            case MIROpcode::MemCpy: {
                if (ops == nullptr || inst.operand_count < 2) break;
                const uint32_t dst_path = operand_path(ops[0]);
                const uint32_t src_path = operand_path(ops[1]);
                bool dst_lin = dst_path != MIR_INVALID_ID &&
                               !sub_obligations(dst_path).empty();
                bool src_lin = src_path != MIR_INVALID_ID &&
                               !sub_obligations(src_path).empty();
                if (!dst_lin && !src_lin) {
                    // The byte-copy destination/source may be derived through a
                    // typed pointer; check the operand types too.
                    dst_lin = mir_type_contains_linear(types_, operand_value_type(ops[0]));
                    src_lin = mir_type_contains_linear(types_, operand_value_type(ops[1]));
                }
                if (dst_lin || src_lin) {
                    const uint32_t p = dst_lin ? dst_path : src_path;
                    report(block, inst_index, p, kLinearDoubleConsume,
                           "linear_copy_forbidden: linear values cannot be copied with "
                           "memcpy/memmove");
                }
                break;
            }
            case MIROpcode::Store:
                apply_store(st, inst, block, inst_index, ops, pending);
                break;
            case MIROpcode::MoveInit: {
                if (ops == nullptr || inst.operand_count < 2) break;
                const uint32_t dst = operand_path(ops[0]);
                const uint32_t src = operand_path(ops[1]);
                const TypeId ty = inst.operand_count >= 3 ? ops[2].type()
                                                          : operand_value_type(ops[0]);
                if (!mir_type_contains_linear(types_, ty) &&
                    sub_obligations(dst).empty() && sub_obligations(src).empty()) {
                    break;
                }
                if (src == MIR_INVALID_ID || dst == MIR_INVALID_ID) break;
                transfer_whole(st, src, dst, block, inst_index, "move", nullptr);
                break;
            }
            case MIROpcode::CopyInit: {
                if (ops == nullptr) break;
                const TypeId ty = inst.operand_count >= 3 ? ops[2].type()
                                                          : operand_value_type(ops[0]);
                const uint32_t dst = operand_path(ops[0]);
                if (mir_type_contains_linear(types_, ty) ||
                    !sub_obligations(dst).empty()) {
                    report(block, inst_index, dst, kLinearDoubleConsume,
                           "linear_copy_forbidden: copying a linear value of type '" +
                               type_label(ty) + "' is not allowed");
                }
                break;
            }
            case MIROpcode::Assign: {
                if (ops == nullptr) break;
                const TypeId ty = inst.operand_count >= 3 ? ops[2].type()
                                                          : operand_value_type(ops[0]);
                const uint32_t dst = operand_path(ops[0]);
                if (mir_type_contains_linear(types_, ty) ||
                    !sub_obligations(dst).empty()) {
                    report(block, inst_index, dst, kLinearDoubleConsume,
                           "linear_copy_forbidden: assignment copies linear value of type '" +
                               type_label(ty) + "'");
                }
                break;
            }
            case MIROpcode::Init:
                apply_init(st, inst, block, inst_index, ops, pending);
                break;
            case MIROpcode::Call:
            case MIROpcode::CallIndirect:
            case MIROpcode::DynamicCall: {
                apply_call(st, inst, block, inst_index, ops, pending);
                if (inst.opcode() == MIROpcode::Call && ops != nullptr &&
                    inst.operand_count > 0 && ops[0].kind() == MIROperandKind::Symbol &&
                    ops[0].id < module_.symbols.size() &&
                    module_.symbols.get(ops[0].id).noreturn) {
                    diverged = true;
                }
                break;
            }
            case MIROpcode::MoveOut: {
                if (ops == nullptr || inst.operand_count < 1) break;
                uint32_t path = operand_path(ops[0]);
                if (path == MIR_INVALID_ID) break;
                if (sub_obligations(path).empty()) break;
                bool payload = false;
                if (ops[0].kind() == MIROperandKind::Value) {
                    auto dit = address_is_derived_field_.find(ops[0].id);
                    if (dit != address_is_derived_field_.end()) {
                        payload = true;
                    }
                }
                if (kind_of_path(path) == OblKind::CondVariant && payload) {
                    consume_subtree(st, path, block, inst_index, "move", true, &pending);
                } else {
                    consume_subtree(st, path, block, inst_index, "move", false, &pending);
                }
                break;
            }
            case MIROpcode::Drop:
            case MIROpcode::Destroy: {
                if (ops == nullptr || inst.operand_count < 1) break;
                const uint32_t path = operand_path(ops[0]);
                if (path == MIR_INVALID_ID) break;
                bool any_parameter_drop = true;
                bool reported_drop = false;
                for (uint32_t p : sub_obligations(path)) {
                    if ((st.lin[p] & LIN_LIVE) == 0) continue;
                    if (!path_is_parameter(p)) {
                        any_parameter_drop = false;
                        report(block, inst_index, p, kLinearNotConsumed,
                               "linear_not_consumed: linear value of type '" +
                                   type_label(path_info_[p].type) +
                                   "' would be dropped implicitly; consume it explicitly");
                        reported_drop = true;
                    }
                }
                if (!reported_drop || any_parameter_drop) {
                    // A by-value parameter's implicit destructor runs at the
                    // call-boundary-owned value's end; it is not a caller leak.
                    for (uint32_t p : sub_obligations(path)) {
                        if ((st.lin[p] & LIN_LIVE) != 0 && path_is_parameter(p)) {
                            st.lin[p] = LIN_CONSUMED;
                        }
                    }
                }
                break;
            }
            case MIROpcode::Load: {
                if (ops == nullptr) break;
                const uint32_t base_path = operand_path(ops[0]);
                uint32_t target_path = base_path;
                TypeId base_type = operand_aggregate_type(ops[0]);
                const uint32_t extra_count =
                    inst.operand_count > 1 &&
                            ops[inst.operand_count - 1].kind() == MIROperandKind::Type
                        ? inst.operand_count - 2
                        : 0;
                if (base_path != MIR_INVALID_ID && extra_count > 0 &&
                    base_type != MIR_INVALID_ID) {
                    target_path = project_field_path(base_path, base_type, ops[1]);
                }
                TypeId loaded_type = MIR_INVALID_ID;
                if (inst.result_or_place < fn_.values.size()) {
                    loaded_type = fn_.values[inst.result_or_place].type;
                }
                if (loaded_type == MIR_INVALID_ID && inst.operand_count > 0 &&
                    ops[inst.operand_count - 1].kind() == MIROperandKind::Type) {
                    loaded_type = ops[inst.operand_count - 1].type();
                }
                if (target_path != MIR_INVALID_ID) {
                    if (mir_type_contains_linear(types_, loaded_type)) {
                        report(block, inst_index, target_path, kLinearDoubleConsume,
                               "linear_copy_forbidden: loading linear value of type '" +
                                   type_label(loaded_type) + "' copies it");
                    }
                    check_consumed_ancestor(st, target_path, block, inst_index, "read");
                }
                break;
            }
            case MIROpcode::Borrow:
            case MIROpcode::BorrowMut: {
                if (ops == nullptr || inst.operand_count < 1) break;
                uint32_t path = operand_path(ops[0]);
                if (path != MIR_INVALID_ID) {
                    check_consumed_ancestor(st, path, block, inst_index, "borrow");
                }
                break;
            }
            case MIROpcode::AddressOf: {
                if (ops != nullptr && inst.operand_count > 0) {
                    const uint32_t path = operand_path(ops[0]);
                    if (path != MIR_INVALID_ID) {
                        bool consumed = false;
                        for (uint32_t p : sub_obligations(path)) {
                            if ((st.lin[p] & LIN_CONSUMED) != 0) consumed = true;
                        }
                        if (consumed) addr_of_consumed_.insert(inst.result_or_place);
                    }
                }
                break;
            }
            default:
                break;
        }
        return true;
    }

    void check_exit(const LinState& st, uint32_t block, uint32_t inst_index,
                    const char* what) {
        std::unordered_set<uint32_t> reported_roots;
        for (uint32_t p : obligations_) {
            if ((st.lin[p] & LIN_LIVE) == 0) continue;
            const uint32_t root = root_place_of_path(p);
            if (root != MIR_INVALID_ID && root < fn_.places.size()) {
                const auto sc = static_cast<MIRStorageClass>(fn_.places[root].storage_class);
                if (sc == MIRStorageClass::Parameter || sc == MIRStorageClass::Global) continue;
            }
            if (!reported_roots.insert(root).second) continue;
            report(block, inst_index, p, kLinearNotConsumed,
                   std::string("linear_not_consumed: linear value of type '") +
                       type_label(path_info_[p].type) + "' is not consumed before " + what);
        }
    }

    void refine_condition(LinState& st, ValueId cond, bool taken) const {
        auto it = tag_conditions_.find(cond);
        if (it == tag_conditions_.end()) return;
        const TagCondition& tc = it->second;
        if (!tc.has_tag || tc.path == MIR_INVALID_ID || tc.path >= st.tag.size()) return;
        if (tc.tag_value >= 63) return;
        uint64_t mask = st.tag[tc.path];
        if (mask == 0) return;
        const uint64_t bit = uint64_t(1) << tc.tag_value;
        bool want_eq = (tc.op == MIRBinaryOp::Eq);
        if (!taken) want_eq = !want_eq;
        mask = want_eq ? (mask & bit) : (mask & ~bit);
        const uint8_t old_state = st.lin[tc.path];
        if ((old_state & (LIN_LIVE | LIN_ABSENT)) == 0) return;
        st.tag[tc.path] = mask;
        if (mask == 0) {
            // Contradictory edge (statically unreachable); leave state as is.
            return;
        }
        st.lin[tc.path] = state_for_tag(path_info_[tc.path].type, mask);
    }

    void precompute();
};

MIRLinearCheckResult LinearAnalyzer::run() {
    MIRLinearCheckResult empty;
    const uint32_t path_count = static_cast<uint32_t>(fn_.move_paths.size());
    if (path_count == 0) return empty;

    // Fast path: no linear type anywhere in this function's places/paths.
    bool any_linear = false;
    for (const MIRMovePathNode& node : fn_.move_paths) {
        if (mir_type_contains_linear(types_, node.field_type)) {
            any_linear = true;
            break;
        }
    }
    if (!any_linear) {
        for (const MIRPlaceDef& place : fn_.places) {
            if (mir_type_contains_linear(types_, place.type)) {
                any_linear = true;
                break;
            }
        }
    }
    if (!any_linear) return empty;

    precompute();
    if (obligations_.empty()) return empty;

    const size_t block_count = fn_.blocks.size();
    std::vector<LinState> in(block_count);
    std::vector<bool> seen(block_count, false);
    std::deque<BlockId> work;

    initialize_entry_state(in[fn_.entry_block]);
    seen[fn_.entry_block] = true;
    work.push_back(fn_.entry_block);

    auto send = [&](BlockId succ, const LinState& st) {
        if (succ >= block_count) return;
        if (!seen[succ]) {
            in[succ] = st;
            seen[succ] = true;
            work.push_back(succ);
            return;
        }
        if (merge_state(in[succ], st)) work.push_back(succ);
    };

    while (!work.empty()) {
        const BlockId block_id = work.front();
        work.pop_front();
        if (block_id >= block_count) continue;
        const MIRBlock& block = fn_.blocks[block_id];
        if (block.inst_start == MIR_INVALID_ID) continue;

        LinState st = in[block_id];
        std::unordered_set<uint32_t> pending_move_out;
        bool diverged = false;
        for (uint32_t i = 0; i < block.inst_count; ++i) {
            const uint32_t inst_index = block.inst_start + i;
            if (inst_index >= fn_.instructions.size()) break;
            apply_instruction(st, block_id, inst_index, pending_move_out, diverged);
            if (diverged) break;
        }
        if (diverged) continue;

        const uint32_t term_index = block.inst_start + block.inst_count;
        if (term_index >= fn_.instructions.size()) continue;
        const MIRInstruction& term = fn_.instructions[term_index];
        const MIROperand* tops =
            term.operand_count == 0 ? nullptr : &fn_.operands[term.operand_offset];
        switch (term.opcode()) {
            case MIROpcode::Return:
            case MIROpcode::Throw:
                check_exit(st, block_id, term_index,
                           term.opcode() == MIROpcode::Return ? "return"
                                                              : "throw/error exit");
                break;
            case MIROpcode::Unreachable:
                // Diverging abort path: no normal exit to leak into.
                break;
            case MIROpcode::Br: {
                if (tops != nullptr && term.operand_count >= 1 &&
                    tops[0].kind() == MIROperandKind::Block) {
                    send(tops[0].id, st);
                }
                break;
            }
            case MIROpcode::CondBr: {
                if (tops == nullptr || term.operand_count < 3) break;
                const ValueId cond = tops[0].kind() == MIROperandKind::Value
                                         ? tops[0].id
                                         : MIR_INVALID_ID;
                BlockId then_b = MIR_INVALID_ID, else_b = MIR_INVALID_ID;
                for (uint16_t i = 1; i < term.operand_count; ++i) {
                    if (tops[i].kind() != MIROperandKind::Block) continue;
                    if (then_b == MIR_INVALID_ID) then_b = tops[i].id;
                    else if (else_b == MIR_INVALID_ID) else_b = tops[i].id;
                }
                if (then_b != MIR_INVALID_ID) {
                    LinState s = st;
                    refine_condition(s, cond, true);
                    auto tc = tag_conditions_.find(cond);
                    if (tc == tag_conditions_.end() || !tc->second.has_tag ||
                        tc->second.tag_value >= 63 || s.tag[tc->second.path] != 0) {
                        send(then_b, s);
                    }
                }
                if (else_b != MIR_INVALID_ID) {
                    LinState s = st;
                    refine_condition(s, cond, false);
                    auto tc = tag_conditions_.find(cond);
                    if (tc == tag_conditions_.end() || !tc->second.has_tag ||
                        tc->second.tag_value >= 63 || s.tag[tc->second.path] != 0) {
                        send(else_b, s);
                    }
                }
                break;
            }
            case MIROpcode::Switch: {
                if (tops == nullptr) break;
                for (uint16_t i = 1; i < term.operand_count; ++i) {
                    if (tops[i].kind() == MIROperandKind::Block) send(tops[i].id, st);
                }
                break;
            }
            default:
                break;
        }
    }

    return result_;
}

void LinearAnalyzer::precompute() {
    const uint32_t path_count = static_cast<uint32_t>(fn_.move_paths.size());
    path_info_.assign(path_count, PathInfo{});
    for (uint32_t p = 0; p < path_count; ++p) {
        const TypeId type = fn_.move_paths[p].field_type;
        path_info_[p].type = type;
        if (type == MIR_INVALID_ID || type >= types_.types.size()) continue;
        const MIRTypeRecord& rec = types_.types[type];
        if (rec.is_linear ||
            (rec.contains_linear && rec.kind == MIRTypeKind::Union)) {
            path_info_[p].kind = OblKind::Direct;
        } else if (rec.kind == MIRTypeKind::Variant && rec.contains_linear) {
            path_info_[p].kind = OblKind::CondVariant;
        }
        if (path_info_[p].kind != OblKind::None) obligations_.push_back(p);
    }

    for (const MIRFunction& f : module_.functions) {
        if (f.symbol != MIR_INVALID_ID) func_by_symbol_.emplace(f.symbol, &f);
    }

    // Constants and structural address/borrow/condition facts are independent
    // of the dataflow state, so compute them once in emission order.
    for (uint32_t i = 0; i < fn_.instructions.size(); ++i) {
        const MIRInstruction& inst = fn_.instructions[i];
        const MIROperand* ops =
            inst.operand_count == 0 ? nullptr : &fn_.operands[inst.operand_offset];
        switch (inst.opcode()) {
            case MIROpcode::ConstInt: {
                if (ops != nullptr && inst.operand_count >= 1 &&
                    ops[0].kind() == MIROperandKind::Constant) {
                    uint64_t v = 0;
                    if (constant_int(module_, ops[0].id, v)) const_ints_[inst.result_or_place] = v;
                }
                break;
            }
            case MIROpcode::AddressOf: {
                if (ops != nullptr && inst.operand_count > 0 &&
                    ops[0].kind() == MIROperandKind::Place &&
                    ops[0].id < fn_.places.size()) {
                    const uint32_t path = fn_.places[ops[0].id].move_path_id;
                    if (path != MIR_INVALID_ID) address_paths_[inst.result_or_place] = path;
                }
                break;
            }
            case MIROpcode::FieldAddr:
            case MIROpcode::IndexAddr: {
                if (ops == nullptr || inst.operand_count < 2) break;
                uint32_t base_path = MIR_INVALID_ID;
                TypeId base_type = MIR_INVALID_ID;
                if (ops[0].kind() == MIROperandKind::Place &&
                    ops[0].id < fn_.places.size()) {
                    const auto sc = static_cast<MIRStorageClass>(
                        fn_.places[ops[0].id].storage_class);
                    if (sc == MIRStorageClass::FrameField ||
                        sc == MIRStorageClass::FramePtr) {
                        break;
                    }
                    base_path = fn_.places[ops[0].id].move_path_id;
                    base_type = fn_.places[ops[0].id].type;
                } else if (ops[0].kind() == MIROperandKind::Value) {
                    auto it = address_paths_.find(ops[0].id);
                    if (it != address_paths_.end()) {
                        base_path = it->second;
                        base_type = fn_.values[ops[0].id].type;
                    }
                }
                if (base_path == MIR_INVALID_ID) break;
                const uint32_t projected =
                    project_field_path(base_path, base_type, ops[1]);
                if (projected != MIR_INVALID_ID) {
                    address_paths_[inst.result_or_place] = projected;
                    address_is_derived_field_.insert(inst.result_or_place);
                }
                break;
            }
            case MIROpcode::Cast:
            case MIROpcode::Gep: {
                if (ops == nullptr || inst.operand_count < 1) break;
                uint32_t path = MIR_INVALID_ID;
                bool borrow = false;
                if (ops[0].kind() == MIROperandKind::Value) {
                    auto it = address_paths_.find(ops[0].id);
                    if (it != address_paths_.end()) {
                        path = it->second;
                        borrow = borrow_values_.count(ops[0].id) != 0;
                    }
                } else if (ops[0].kind() == MIROperandKind::Place &&
                           ops[0].id < fn_.places.size()) {
                    path = fn_.places[ops[0].id].move_path_id;
                }
                if (path != MIR_INVALID_ID) address_paths_[inst.result_or_place] = path;
                if (borrow) borrow_values_.insert(inst.result_or_place);
                break;
            }
            case MIROpcode::Borrow:
            case MIROpcode::BorrowMut: {
                if (ops == nullptr || inst.operand_count < 1) break;
                uint32_t path = MIR_INVALID_ID;
                if (ops[0].kind() == MIROperandKind::Value) {
                    auto it = address_paths_.find(ops[0].id);
                    if (it != address_paths_.end()) path = it->second;
                } else if (ops[0].kind() == MIROperandKind::Place &&
                           ops[0].id < fn_.places.size()) {
                    path = fn_.places[ops[0].id].move_path_id;
                }
                if (path != MIR_INVALID_ID) address_paths_[inst.result_or_place] = path;
                borrow_values_.insert(inst.result_or_place);
                break;
            }
            case MIROpcode::Load: {
                if (ops == nullptr || inst.operand_count < 2) break;
                const MIROperand& field_op = ops[inst.operand_count - 2];
                if (field_op.kind() != MIROperandKind::Constant) break;
                if (constant_string(module_, field_op.id) != kTagFieldName) break;
                uint32_t base_path = MIR_INVALID_ID;
                if (ops[0].kind() == MIROperandKind::Place &&
                    ops[0].id < fn_.places.size()) {
                    base_path = fn_.places[ops[0].id].move_path_id;
                } else if (ops[0].kind() == MIROperandKind::Value) {
                    auto it = address_paths_.find(ops[0].id);
                    if (it != address_paths_.end()) base_path = it->second;
                }
                if (base_path != MIR_INVALID_ID) {
                    tag_load_paths_[inst.result_or_place] = base_path;
                }
                break;
            }
            case MIROpcode::Call:
            case MIROpcode::DynamicCall: {
                if (ops == nullptr) break;
                // Recognize the frozen std Option::is_some()/is_none() helpers as
                // tag tests so if/else branches refine the active case exactly.
                std::string_view callee_name;
                if (inst.opcode() == MIROpcode::Call &&
                    inst.operand_count > 0 &&
                    ops[0].kind() == MIROperandKind::Symbol &&
                    ops[0].id < module_.symbols.size()) {
                    callee_name = module_.symbols.mangled_view(module_.symbols.get(ops[0].id));
                }
                const bool is_some_call =
                    callee_name.find("is_some") != std::string_view::npos;
                const bool is_none_call =
                    callee_name.find("is_none") != std::string_view::npos;
                if ((!is_some_call && !is_none_call) ||
                    inst.operand_count < 2 || inst.result_or_place == MIR_INVALID_ID) {
                    break;
                }
                uint32_t path = MIR_INVALID_ID;
                if (ops[1].kind() == MIROperandKind::Value) {
                    auto it = address_paths_.find(ops[1].id);
                    if (it != address_paths_.end()) path = it->second;
                    if (path == MIR_INVALID_ID) {
                        const uint32_t def = ops[1].id < fn_.values.size()
                                                 ? fn_.values[ops[1].id].def_inst
                                                 : MIR_INVALID_ID;
                        if (def != MIR_INVALID_ID && def < fn_.instructions.size()) {
                            const MIRInstruction& di = fn_.instructions[def];
                            const MIROperand* dops = di.operand_count == 0
                                                         ? nullptr
                                                         : &fn_.operands[di.operand_offset];
                            if (dops != nullptr && di.operand_count >= 1) {
                                if (dops[0].kind() == MIROperandKind::Value) {
                                    auto pit = address_paths_.find(dops[0].id);
                                    if (pit != address_paths_.end()) path = pit->second;
                                } else if (dops[0].kind() == MIROperandKind::Place &&
                                           dops[0].id < fn_.places.size()) {
                                    path = fn_.places[dops[0].id].move_path_id;
                                }
                            }
                        }
                    }
                } else if (ops[1].kind() == MIROperandKind::Place &&
                           ops[1].id < fn_.places.size()) {
                    path = fn_.places[ops[1].id].move_path_id;
                }
                if (path == MIR_INVALID_ID || kind_of_path(path) != OblKind::CondVariant) {
                    break;
                }
                uint64_t case_index = 0;
                if (variant_case_index(path_info_[path].type,
                                       is_some_call ? "Some" : "None", case_index)) {
                    tag_conditions_[inst.result_or_place] =
                        TagCondition{path, case_index, true, MIRBinaryOp::Eq};
                }
                break;
            }
            case MIROpcode::Compare: {
                if (ops == nullptr || inst.operand_count < 3) break;
                if (ops[0].kind() != MIROperandKind::Value ||
                    ops[1].kind() != MIROperandKind::Value ||
                    ops[2].kind() != MIROperandKind::Constant) {
                    break;
                }
                uint64_t pred_bits = 0;
                if (!constant_int(module_, ops[2].id, pred_bits)) break;
                const MIRBinaryOp op = static_cast<MIRBinaryOp>(pred_bits);
                if (op != MIRBinaryOp::Eq && op != MIRBinaryOp::Ne) break;
                auto ltag = tag_load_paths_.find(ops[0].id);
                auto rconst = const_ints_.find(ops[1].id);
                if (ltag != tag_load_paths_.end() && rconst != const_ints_.end()) {
                    tag_conditions_[inst.result_or_place] = TagCondition{
                        ltag->second, rconst->second, true, op};
                } else {
                    auto rtag = tag_load_paths_.find(ops[1].id);
                    auto lconst = const_ints_.find(ops[0].id);
                    if (rtag != tag_load_paths_.end() && lconst != const_ints_.end()) {
                        tag_conditions_[inst.result_or_place] = TagCondition{
                            rtag->second, lconst->second, true, op};
                    }
                }
                break;
            }
            default:
                break;
        }
    }
}

} // namespace

static bool is_std_option_helper(const MIRModule& module, const MIRFunction& fn) {
    // A1.22 supports direct Option<linear T> construction and pattern matching.
    // The frozen std Option declaration also carries generic combinators
    // (take/take_unchecked/unwrap_or/...) whose bodies copy T in ways that are
    // not linear-aware. The compiler eagerly instantiates those methods for
    // Option<L>; skip linear-body validation for that frozen std file only so
    // direct Option<linear T> values compile. Calling an unsupported combinator
    // on a linear payload is outside A1.22 support; the upstream Option methods
    // still require a `&mut self` borrow and do not by themselves satisfy the
    // caller's must-consume obligation.
    auto check_file = [&](uint32_t file) -> bool {
        std::string path;
        if (!module.source_file_at(file, path)) return false;
        return path.find("/libs/std/src/option.ch") != std::string::npos;
    };
    if (fn.has_decl_loc && check_file(fn.decl_loc.file)) return true;
    for (const MIRSourceLoc& loc : fn.sources) {
        if (check_file(loc.file)) return true;
    }
    return false;
}

MIRLinearCheckResult check_function_linear(const MIRModule& module,
                                           const MIRFunction& function,
                                           uint32_t function_index) {
    if (is_std_option_helper(module, function)) return {};
    LinearAnalyzer analyzer(module, function, function_index);
    return analyzer.run();
}

MIRLinearCheckResult check_module_linear(const MIRModule& module) {
    if (module.functions.empty()) return {};
    bool any_linear_type = false;
    for (TypeId id = 0; id < module.types.size(); ++id) {
        if (module.types.get(id).is_linear || module.types.get(id).contains_linear) {
            any_linear_type = true;
            break;
        }
    }
    if (!any_linear_type) return {};
    MIRLinearCheckResult result;
    for (uint32_t f = 0; f < module.functions.size(); ++f) {
        MIRLinearCheckResult one =
            check_function_linear(module, module.functions[f], f);
        for (MIRLinearDiagnostic& d : one.diagnostics) {
            result.diagnostics.push_back(std::move(d));
        }
    }
    return result;
}

} // namespace mir
