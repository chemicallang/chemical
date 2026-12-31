// Copyright (c) Chemical Language Foundation 2025.

#include "MIRBorrowCheck.h"
#include "MIRTraversal.h"

#include <algorithm>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace mir {

namespace {

struct LoanProjection {
    /** Constant field or array index, or MIR_INVALID_ID when it is dynamic. */
    uint32_t index = MIR_INVALID_ID;
    bool array = false;
};

struct LoanTarget {
    PlaceId root = MIR_INVALID_ID;
    uint32_t path = MIR_INVALID_ID;
    uint32_t param_index = MIR_INVALID_ID; // set for a parameter-rooted target
    bool known = false;
    /**
     * Constant projections from the root, used for borrow-overlap precision
     * (S4.5). The move-path tree only exists for owned aggregates, so an
     * array of `Copy` elements would otherwise make `a[0]` and `a[1]` the
     * same target.
     */
    std::vector<LoanProjection> projections;
};

struct Loan {
    LoanTarget target;
    bool mutable_loan = false;
    uint32_t start = MIR_INVALID_ID; // linear instruction index
    uint32_t end = MIR_INVALID_ID;
    uint32_t borrow_lin = MIR_INVALID_ID;
    bool escaped = false; // passed to a call: interprocedural escape is S4.5
    /**
     * A multi-borrow HRTB call may retain any of its arguments. Local
     * referents are kept live until the end of the function so storage-end,
     * move and alias checks conservatively cover a retained borrow.
     */
    bool pinned_live = false;
    /**
     * Declared region for a reference read out of an aggregate parameter's
     * field (S4.2b). `MIR_INVALID_ID` for ordinary source borrows, where the
     * parameter's own region is the right fallback.
     */
    MIRRegionId region = MIR_INVALID_ID;
    /**
     * A reference held in a coroutine frame field (S4.1). The borrow may have
     * been created before a suspension, so the poll function sees only the
     * frame field. While live, moving/dropping another frame field is a
     * use-after-move of the referent.
     */
    bool frame_loan = false;
    PlaceId frame_field_place = MIR_INVALID_ID;
};

struct InstRef {
    uint32_t block = MIR_INVALID_ID;
    uint32_t inst = MIR_INVALID_ID;
};

uint32_t field_index_for_constant(const MIRModule& module, const MIRTypeTable& types,
                                  TypeId aggregate, ConstantId constant) {
    if (aggregate == MIR_INVALID_ID || aggregate >= types.types.size()) {
        return MIR_INVALID_ID;
    }
    const MIRConstant& c = module.constants.get(constant);
    if (c.kind != MIRConstantKind::String) return MIR_INVALID_ID;
    const std::string& name = module.constants.data.text(c.data_offset);
    const MIRTypeRecord& rec = types.types[aggregate];
    for (uint32_t i = 0; i < rec.data_count; ++i) {
        const MIRFieldInfo* field = types.field_of(aggregate, i);
        if (field == nullptr) continue;
        if (types.field_name_view(*field) == name) return i;
    }
    return MIR_INVALID_ID;
}

uint32_t child_field_path(const MIRFunction& fn, uint32_t path, uint32_t field) {
    if (path == MIR_INVALID_ID || path >= fn.move_paths.size()) return MIR_INVALID_ID;
    for (uint32_t child = fn.move_paths[path].first_child;
         child != MIR_INVALID_ID && child < fn.move_paths.size();
         child = fn.move_paths[child].next_sibling) {
        if (fn.move_paths[child].field_index == field) return child;
    }
    return MIR_INVALID_ID;
}

uint32_t child_array_path(const MIRFunction& fn, uint32_t path, uint32_t index) {
    if (path == MIR_INVALID_ID || path >= fn.move_paths.size()) return MIR_INVALID_ID;
    for (uint32_t child = fn.move_paths[path].first_child;
         child != MIR_INVALID_ID && child < fn.move_paths.size();
         child = fn.move_paths[child].next_sibling) {
        if (fn.move_paths[child].array_index == index) return child;
    }
    return MIR_INVALID_ID;
}

bool constant_index(const MIRModule& module, ValueId value, const MIRFunction& fn,
                    uint64_t& out) {
    if (value == MIR_INVALID_ID || value >= fn.values.size()) return false;
    const MIRValueDef& def = fn.values[value];
    if (def.def_inst == MIR_INVALID_ID || def.def_inst >= fn.instructions.size()) {
        return false;
    }
    const MIRInstruction& inst = fn.instructions[def.def_inst];
    if (inst.opcode() != MIROpcode::ConstInt || inst.operand_count == 0) return false;
    const MIROperand& op = fn.operands[inst.operand_offset];
    if (op.kind() != MIROperandKind::Constant) return false;
    const MIRConstant& c = module.constants.get(op.id);
    if (c.kind != MIRConstantKind::Int) return false;
    out = c.bits;
    return true;
}

uint32_t project_path(const MIRModule& module, const MIRFunction& fn, uint32_t path,
                      TypeId aggregate, const MIROperand& projection) {
    if (path == MIR_INVALID_ID) return MIR_INVALID_ID;
    if (projection.kind() == MIROperandKind::Constant) {
        const uint32_t field = field_index_for_constant(
            module, module.types, aggregate, projection.id
        );
        if (field != MIR_INVALID_ID) {
            const uint32_t child = child_field_path(fn, path, field);
            if (child != MIR_INVALID_ID) return child;
        }
        return path;
    }
    if (projection.kind() == MIROperandKind::Value) {
        uint64_t index = 0;
        if (constant_index(module, projection.id, fn, index)) {
            const uint32_t child = child_array_path(fn, path, static_cast<uint32_t>(index));
            if (child != MIR_INVALID_ID) return child;
        }
        return path;
    }
    return path;
}

bool paths_overlap(const MIRFunction& fn, uint32_t a, uint32_t b) {
    if (a == b) return true;
    // An untracked subobject (a scalar field, a dynamic index) can overlap any
    // path below the same root.
    if (a == MIR_INVALID_ID || b == MIR_INVALID_ID) return true;
    uint32_t p = a;
    while (p != MIR_INVALID_ID && p < fn.move_paths.size()) {
        if (p == b) return true;
        p = fn.move_paths[p].parent_path;
    }
    p = b;
    while (p != MIR_INVALID_ID && p < fn.move_paths.size()) {
        if (p == a) return true;
        p = fn.move_paths[p].parent_path;
    }
    return false;
}

bool targets_overlap(const MIRFunction& fn, const LoanTarget& a, const LoanTarget& b) {
    if (!a.known || !b.known) return false;
    if (a.root != b.root) return false;
    return paths_overlap(fn, a.path, b.path);
}

/**
 * Borrow-overlap check using constant projections (S4.5). `a[0]` and `a[1]`
 * are disjoint even when the array element type has no move path; a dynamic
 * index is conservatively unknown and overlaps everything below its root.
 */
bool borrow_targets_overlap(const LoanTarget& a, const LoanTarget& b) {
    if (!a.known || !b.known) return false;
    if (a.root != b.root) return false;
    const size_t n = std::min(a.projections.size(), b.projections.size());
    for (size_t i = 0; i < n; ++i) {
        const LoanProjection& pa = a.projections[i];
        const LoanProjection& pb = b.projections[i];
        if (pa.index == MIR_INVALID_ID || pb.index == MIR_INVALID_ID) return true;
        if (pa.array != pb.array) return true;
        if (pa.index != pb.index) return false;
    }
    // One target is a prefix of (or equal to) the other: the prefix overlaps
    // the whole sub-place.
    return true;
}

/** Does this type (transitively, through variant/union payloads) hold a reference? */
bool contains_reference(const MIRModule& module, TypeId type, uint32_t depth = 0) {
    if (type == MIR_INVALID_ID || type >= module.types.types.size() ||
        depth > 6) {
        return false;
    }
    const MIRTypeRecord& rec = module.types.types[type];
    if (rec.kind == MIRTypeKind::Reference) return true;
    if (rec.kind != MIRTypeKind::Struct && rec.kind != MIRTypeKind::Union &&
        rec.kind != MIRTypeKind::Variant && rec.kind != MIRTypeKind::Array) {
        return false;
    }
    if (rec.kind == MIRTypeKind::Array) {
        return contains_reference(module, rec.element, depth + 1);
    }
    for (uint32_t i = 0; i < rec.data_count; ++i) {
        const MIRFieldInfo* field = module.types.field_of(type, i);
        if (field == nullptr) continue;
        if (contains_reference(module, field->type, depth + 1)) return true;
    }
    return false;
}

/** Struct/union/variant/array: a value that can carry a reference payload. */
bool is_aggregate_kind(const MIRModule& module, TypeId type) {
    if (type == MIR_INVALID_ID || type >= module.types.types.size()) {
        return false;
    }
    const MIRTypeKind kind = module.types.types[type].kind;
    return kind == MIRTypeKind::Struct || kind == MIRTypeKind::Union ||
           kind == MIRTypeKind::Variant || kind == MIRTypeKind::Array;
}

/** A destructor-bearing aggregate that stores a reference (dropck-relevant). */
bool observes_borrow(const MIRModule& module, TypeId type) {
    if (type == MIR_INVALID_ID || type >= module.types.types.size()) {
        return false;
    }
    const MIRTypeRecord& rec = module.types.types[type];
    const bool drop_glue =
        (rec.flags & (TF_HAS_DESTRUCTOR | TF_USER_DESTRUCTOR)) != 0;
    return drop_glue && contains_reference(module, type);
}

/**
 * A type that borrows storage through a raw pointer instead of a reference:
 * `std::string_view`, `std::span`, `std::Chunk`. These types deliberately do
 * not expose a reference field (they are C-compatible pointer+length pairs),
 * so the ordinary reference loan tracking would let them outlive their source.
 */
bool is_future_handle_type(const MIRModule& module, TypeId type) {
    if (type == MIR_INVALID_ID || type >= module.types.types.size()) {
        return false;
    }
    const MIRTypeRecord& rec = module.types.types[type];
    if (rec.kind != MIRTypeKind::Struct && rec.kind != MIRTypeKind::Union) {
        return false;
    }
    const std::string_view name = module.types.name_view(type);
    // `SendFutureHandle` is a distinct type (and contains the substring), so
    // exclude it here: only the erased local future needs borrow tracking.
    return !name.empty() &&
           name.find("FutureHandle") != std::string_view::npos &&
           name.find("SendFutureHandle") == std::string_view::npos;
}

/**
 * Does this type contain a `FutureHandle` in a field, payload, array element,
 * or safe reference? A wrapper that returns such an aggregate carries the
 * input future's frame borrow just like a direct handle return.
 */
bool contains_future_handle_type(const MIRModule& module, TypeId type,
                                 TypeId* path, uint32_t depth) {
    if (type == MIR_INVALID_ID || type >= module.types.types.size() ||
        depth > 8) {
        return false;
    }
    const MIRTypeRecord& rec = module.types.types[type];
    // Most operands are scalar/aggregate-free types: reject them before doing
    // any name lookup or cycle bookkeeping. This predicate runs per operand in
    // the CFG liveness passes, so a heap-allocated visited set here dominated
    // check-time allocations for ordinary arithmetic functions.
    if (rec.contains_future_handle) return true;
    const bool aggregate = rec.kind == MIRTypeKind::Struct ||
                           rec.kind == MIRTypeKind::Union ||
                           rec.kind == MIRTypeKind::Variant;
    const bool indirect = rec.kind == MIRTypeKind::Array ||
                          rec.kind == MIRTypeKind::Reference ||
                          rec.kind == MIRTypeKind::Pointer;
    if (!aggregate && !indirect) return false;
    if ((rec.kind == MIRTypeKind::Struct ||
         rec.kind == MIRTypeKind::Union) &&
        is_future_handle_type(module, type)) {
        return true;
    }
    // A fixed-depth recursion path (depth is capped at 8) detects cycles
    // without allocating a hash set on every query.
    for (uint32_t i = 0; i < depth; ++i) {
        if (path[i] == type) return false;
    }
    path[depth] = type;
    if (indirect) {
        return contains_future_handle_type(module, rec.element, path, depth + 1);
    }
    for (uint32_t i = 0; i < rec.data_count; ++i) {
        const MIRFieldInfo* field = module.types.field_of(type, i);
        if (field == nullptr) continue;
        if (contains_future_handle_type(module, field->type, path, depth + 1)) {
            return true;
        }
    }
    return false;
}

bool contains_future_handle_type(const MIRModule& module, TypeId type) {
    TypeId path[10];
    return contains_future_handle_type(module, type, path, 0);
}

bool is_direct_borrow_view_type(const MIRModule& module, TypeId type);

/** Direct borrowed-view struct/union name (or dynamic-view bit). */
bool is_named_borrow_view_type(const MIRModule& module, TypeId type) {
    if (type == MIR_INVALID_ID || type >= module.types.types.size()) {
        return false;
    }
    const MIRTypeRecord& rec = module.types.types[type];
    // Only structs/unions can carry a source name; primitive/pointer/reference
    // types can still inherit the dynamic-view bit from their element.
    if (rec.kind != MIRTypeKind::Struct && rec.kind != MIRTypeKind::Union) {
        return rec.contains_borrow_view;
    }
    const std::string_view name = module.types.name_view(type);
    // `DynBox<I>` stores a `dyn I` view but owns its heap referent through the
    // data/drop pair; it must not be treated as a borrowed view. `Box<dyn I>`
    // remains a boxed borrowed view.
    if (name.find("DynBox") != std::string_view::npos) return false;
    if (rec.contains_borrow_view) return true;
    if (name.empty()) return false;
    // MIR names are the emitted C names (`std_stdstring_view`,
    // `std_stdspan__cgs__0`), so match the type token as a substring.
    if (name == "std_stdstr") return true;
    if (name.find("slice_pair") != std::string_view::npos) return true;
    if (name.find("span_window") != std::string_view::npos) return true;
    if (name.find("span_chunk") != std::string_view::npos) return true;
    return name.find("string_view") != std::string_view::npos ||
           name.find("span") != std::string_view::npos ||
           name.find("Chunk") != std::string_view::npos ||
           // A future's frame stores the borrowed arguments until the future
           // is polled or dropped. The handle is a raw frame/vtable pair, so
           // the ordinary reference-field walk cannot see that borrow.
           is_future_handle_type(module, type);
}

bool contains_borrow_view_payload(const MIRModule& module, TypeId type,
                                  uint32_t depth = 0) {
    if (type == MIR_INVALID_ID || type >= module.types.types.size() ||
        depth > 8) {
        return false;
    }
    const MIRTypeRecord& rec = module.types.types[type];
    if (rec.contains_borrow_view) {
        if ((rec.kind == MIRTypeKind::Struct ||
             rec.kind == MIRTypeKind::Union) &&
            module.types.name_view(type).find("DynBox") !=
                std::string_view::npos) {
            return false;
        }
        return true;
    }
    if (is_named_borrow_view_type(module, type)) return true;
    if (rec.kind == MIRTypeKind::Array) {
        return contains_borrow_view_payload(module, rec.element, depth + 1);
    }
    // Variant payloads are part of the carrier's borrowed-view surface, like
    // struct fields and fixed-array elements. A `Reference` payload is not a
    // view: it stays on the ordinary reference-field loan path.
    if (rec.kind != MIRTypeKind::Struct && rec.kind != MIRTypeKind::Union &&
        rec.kind != MIRTypeKind::Variant) {
        return false;
    }
    for (uint32_t i = 0; i < rec.data_count; ++i) {
        const MIRFieldInfo* field = module.types.field_of(type, i);
        if (field == nullptr) continue;
        if (contains_borrow_view_payload(module, field->type, depth + 1)) {
            return true;
        }
    }
    return false;
}

bool is_borrow_view_type(const MIRModule& module, TypeId type) {
    return contains_borrow_view_payload(module, type);
}

bool is_borrow_view_carrier_type(const MIRModule& module, TypeId type) {
    return contains_borrow_view_payload(module, type);
}

/**
 * A direct by-value borrow view (`string_view`, `span`, `mut_span`, `Chunk`),
 * not a pointer/reference/container that merely contains one. Borrow-loan
 * liveness for place operands must not treat `*mut T` or an aggregate holding
 * a view field as if the wrapper itself were a view: those use ordinary
 * field/reference loans and doing so causes false conflicts.
 */
bool is_direct_borrow_view_type(const MIRModule& module, TypeId type) {
    if (type == MIR_INVALID_ID || type >= module.types.types.size()) {
        return false;
    }
    const MIRTypeRecord& rec = module.types.types[type];
    if (rec.kind != MIRTypeKind::Struct && rec.kind != MIRTypeKind::Union) {
        return false;
    }
    const std::string_view name = module.types.name_view(type);
    if (name.empty() || name.find("DynBox") != std::string_view::npos) {
        return false;
    }
    if (name == "std_stdstr") return true;
    if (name.find("slice_pair") != std::string_view::npos) return true;
    if (name.find("span_window") != std::string_view::npos) return true;
    if (name.find("span_chunk") != std::string_view::npos) return true;
    return name.find("string_view") != std::string_view::npos ||
           name.find("span") != std::string_view::npos ||
           name.find("Chunk") != std::string_view::npos;
}

/** True when `from` outlives `to` (identity, 'static, elided, or a where edge). */
bool region_outlives(const MIRRegionSignature& sig, MIRRegionId from,
                     MIRRegionId to) {
    if (from == MIR_INVALID_ID || from == to || from == MIR_REGION_STATIC) {
        return true;
    }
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

void report(std::vector<MIRBorrowDiagnostic>& out, const MIRFunction& fn,
            uint32_t function_index, const std::vector<InstRef>& order, uint32_t lin,
            const char* code, std::string message) {
    MIRBorrowDiagnostic d;
    d.function_index = function_index;
    d.code = code;
    d.message = std::move(message);
    if (lin < order.size()) {
        d.block_index = order[lin].block;
        d.inst_index = order[lin].inst;
        if (d.inst_index < fn.instructions.size()) {
            const uint32_t src = fn.instructions[d.inst_index].source_index;
            if (src != MIR_NO_SOURCE && src < fn.sources.size()) {
                d.loc = fn.sources[src];
                d.has_loc = true;
            }
        }
    }
    if (!d.has_loc && fn.has_decl_loc) {
        d.loc = fn.decl_loc;
        d.has_loc = true;
    }
    out.push_back(std::move(d));
}

} // namespace

MIRBorrowCheckResult check_function_borrows(const MIRModule& module,
                                            const MIRFunction& function,
                                            uint32_t function_index) {
    MIRBorrowCheckResult result;
    // No fast path: even a function with no explicit borrow can return a
    // reference parameter (the S4.6a outlives check), and a zero-loan CFG
    // liveness pass is trivial.

    const uint32_t nblocks = static_cast<uint32_t>(function.blocks.size());
    std::vector<std::vector<BlockId>> successors(nblocks);
    for (uint32_t b = 0; b < nblocks; ++b) {
        const MIRBlock& block = function.blocks[b];
        if (block.inst_start == MIR_INVALID_ID) continue;
        const uint32_t term = block.inst_start + block.inst_count;
        if (term >= function.instructions.size()) continue;
        const MIRInstruction& t = function.instructions[term];
        const MIROperand* ops = t.operand_count == 0
                                    ? nullptr
                                    : &function.operands[t.operand_offset];
        switch (t.opcode()) {
            case MIROpcode::Br:
                if (ops && t.operand_count >= 1 && ops[0].kind() == MIROperandKind::Block) {
                    successors[b].push_back(ops[0].id);
                }
                break;
            case MIROpcode::CondBr:
            case MIROpcode::Switch:
                if (ops) {
                    for (uint16_t i = 1; i < t.operand_count; ++i) {
                        if (ops[i].kind() == MIROperandKind::Block) {
                            successors[b].push_back(ops[i].id);
                        }
                    }
                }
                break;
            case MIROpcode::Throw:
                if (ops && t.operand_count >= 2 && ops[1].kind() == MIROperandKind::Block) {
                    successors[b].push_back(ops[1].id);
                }
                break;
            default:
                break;
        }
    }
    // Predecessors before successors (RPO), so branch writes are visited
    // before the merge-load that uses their conditional result.
    std::vector<BlockId> block_order;
    block_order.reserve(nblocks);
    {
        std::vector<uint8_t> state(nblocks, 0);
        struct DfsFrame { BlockId block; size_t next; };
        auto visit = [&](BlockId start) {
            std::vector<BlockId> post;
            std::vector<DfsFrame> stack;
            state[start] = 1;
            stack.push_back({start, 0});
            while (!stack.empty()) {
                DfsFrame& frame = stack.back();
                if (frame.next >= successors[frame.block].size()) {
                    state[frame.block] = 2;
                    post.push_back(frame.block);
                    stack.pop_back();
                    continue;
                }
                const BlockId succ = successors[frame.block][frame.next++];
                if (succ >= nblocks || state[succ] != 0) continue;
                state[succ] = 1;
                stack.push_back({succ, 0});
            }
            for (auto it = post.rbegin(); it != post.rend(); ++it) {
                block_order.push_back(*it);
            }
        };
        if (function.entry_block < nblocks &&
            function.blocks[function.entry_block].inst_start != MIR_INVALID_ID) {
            visit(function.entry_block);
        }
        for (uint32_t b = 0; b < nblocks; ++b) {
            if (state[b] == 0 &&
                function.blocks[b].inst_start != MIR_INVALID_ID) {
                visit(b);
            }
        }
    }
    // Linear order over non-terminator instructions and terminators.
    std::vector<InstRef> order;
    order.reserve(function.instructions.size());
    // Start of each block's contiguous span in `order`, so mapping a
    // (block, instruction) back to its linear index is O(1). The backward
    // conflict walk below queries this at every move/borrow; scanning `order`
    // linearly there was quadratic for large generated functions.
    std::vector<uint32_t> linear_base(function.blocks.size(), MIR_INVALID_ID);
    for (BlockId bid : block_order) {
        const MIRBlock& block = function.blocks[bid];
        if (block.inst_start == MIR_INVALID_ID) continue;
        linear_base[block.id] = static_cast<uint32_t>(order.size());
        for (uint32_t i = 0; i < block.inst_count; ++i) {
            order.push_back({block.id, block.inst_start + i});
        }
        const uint32_t term = block.inst_start + block.inst_count;
        if (term < function.instructions.size() &&
            is_terminator(function.instructions[term].opcode())) {
            order.push_back({block.id, term});
        }
    }
    auto linear_of = [&](uint32_t block, uint32_t inst) -> uint32_t {
        if (block >= function.blocks.size() ||
            linear_base[block] == MIR_INVALID_ID) {
            return MIR_INVALID_ID;
        }
        const MIRBlock& b = function.blocks[block];
        if (inst < b.inst_start) return MIR_INVALID_ID;
        return linear_base[block] + (inst - b.inst_start);
    };

    // End of each local/temporary's storage. A place with no explicit
    // StorageDead lives to the end of the function (caller-owned parameters
    // and globals are classified separately).
    std::vector<uint32_t> place_storage_end(
        function.places.size(), static_cast<uint32_t>(order.size()));
    for (uint32_t lin = 0; lin < order.size(); ++lin) {
        const MIRInstruction& inst = function.instructions[order[lin].inst];
        const MIROperand* ops = inst.operand_count == 0
                                    ? nullptr
                                    : &function.operands[inst.operand_offset];
        if (inst.opcode() == MIROpcode::StorageDead && ops != nullptr &&
            inst.operand_count >= 1 &&
            ops[0].kind() == MIROperandKind::Place &&
            ops[0].id < place_storage_end.size()) {
            place_storage_end[ops[0].id] = lin;
        }
    }

    std::unordered_map<ValueId, LoanTarget> address_targets;
    // Addresses/places that project into a packed aggregate. A safe reference
    // to one is rejected (SAFE-VALID-008): its ABI alignment is 1, so the
    // referent does not satisfy the reference type's alignment requirement.
    std::unordered_set<uint32_t> packed_places;
    std::unordered_set<uint32_t> packed_addresses;
    std::unordered_map<ValueId, uint32_t> value_loans;
    std::unordered_map<PlaceId, uint32_t> place_loans;
    // Ambiguous reference results may alias any of these loans.
    std::unordered_map<ValueId, std::vector<uint32_t>> value_aliases;
    std::unordered_map<PlaceId, std::vector<uint32_t>> place_aliases;
    // A1.1 additive origin masks carried by values/places (params, locals,
    // static globals, and call results mapped through callee return masks).
    std::unordered_map<ValueId, MIROriginMask> value_origin_masks;
    std::unordered_map<PlaceId, MIROriginMask> place_origin_masks;
    // Reference values/places that carry a parameter's region (return outlives).
    std::unordered_map<ValueId, uint32_t> value_params;
    std::unordered_map<PlaceId, uint32_t> place_params;
    // A reference stored in a struct field: key = (place << 32) | field constant.
    std::unordered_map<uint64_t, uint32_t> field_loans;
    // A reference field sourced from a parameter (return-outlives check).
    std::unordered_map<uint64_t, uint32_t> field_params;
    // A by-value aggregate copied into a field (`outer.view = inner`): the
    // field's source place owns the nested reference-field loans.
    std::unordered_map<uint64_t, PlaceId> field_place_sources;
    // A reference stored in a fixed-array element: key = (place << 32) | index.
    std::unordered_map<uint64_t, uint32_t> element_loans;
    std::unordered_map<uint64_t, uint32_t> element_params;
    // A large array of direct references: one loan covers every element, so
    // the region signature records a wildcard element step. The key is
    // (root place, direct field index) so a struct with two large array fields
    // keeps separate element loans; MIR_INVALID_ID means the top-level array.
    std::unordered_map<uint64_t, uint32_t> element_all_loans;
    std::unordered_map<uint64_t, uint32_t> element_all_params;
    // A by-value aggregate copied into an array element: the element's source
    // place owns the nested reference-field loans.
    std::unordered_map<uint64_t, PlaceId> element_place_sources;
    auto field_key = [](PlaceId base, ConstantId field) -> uint64_t {
        return (static_cast<uint64_t>(base) << 32) | static_cast<uint64_t>(field);
    };
    auto element_key = [](PlaceId base, uint32_t index) -> uint64_t {
        return (static_cast<uint64_t>(base) << 32) | static_cast<uint64_t>(index);
    };
    auto wildcard_key = [](PlaceId root, uint32_t field) -> uint64_t {
        const uint64_t encoded =
            field == MIR_INVALID_ID ? 0xFFFFFFFFull : static_cast<uint64_t>(field);
        return (static_cast<uint64_t>(root) << 32) | encoded;
    };
    std::vector<Loan> loans;
    // Loans created by view/aggregate result rewrites at a Call/Init are
    // defined at that instruction (like Borrow defines its value loan). They
    // must be killed in loan liveness so a loop-carried view creation does not
    // look live across the back edge at the referent's StorageDead.
    std::vector<uint32_t> loan_defines_inst(function.instructions.size(), MIR_INVALID_ID);
    // Path-scoped escape events (S4.5): a loan passed to an unmodeled call or
    // returned escapes only along paths that reach that instruction. The old
    // per-loan `escaped` bit was unioned globally, so a branch-local escape
    // disabled checks on every path in the function. Keep `Loan::escaped` for
    // caller-owned/foreign seeds and record call/return escapes as CFG events.
    struct EscapeEvent {
        uint32_t block = MIR_INVALID_ID;
        uint32_t inst = MIR_INVALID_ID;
        uint32_t loan = MIR_INVALID_ID;
    };
    std::vector<EscapeEvent> escape_events;
    uint32_t current_block = MIR_INVALID_ID;
    uint32_t current_inst = MIR_INVALID_ID;

    // S4.2b: an aggregate parameter's direct reference fields carry a declared
    // region from the parameter type's lifetime arguments. Seed them as
    // caller-owned loans so `return p.field` is checked against the function's
    // declared return lifetime. `escaped` keeps the local-storage checks from
    // treating caller-owned storage as a local.
    MIRRegionSignature fn_region_sig;
    const bool has_fn_region_sig =
        function.region_signature != MIR_INVALID_ID &&
        module.region_signature_at(function.region_signature, fn_region_sig);
    if (has_fn_region_sig) {
        const MIRRegionSignature& param_sig = fn_region_sig;
        for (uint32_t p = 0; p < function.places.size(); ++p) {
            const MIRPlaceDef& pd = function.places[p];
            if (pd.storage_class != static_cast<uint8_t>(MIRStorageClass::Parameter)) {
                continue;
            }
            if (pd.param_index == MIR_INVALID_ID ||
                pd.param_index >= param_sig.param_field_regions.size()) {
                continue;
            }
            for (const MIRParamFieldRegion& fr :
                 param_sig.param_field_regions[pd.param_index]) {
                ConstantId leaf_field = fr.field_name;
                uint32_t leaf_index = MIR_INVALID_ID;
                bool wildcard_element = false;
                if (!fr.path.empty()) {
                    const MIRParamPathStep& leaf = fr.path.back();
                    if (leaf.is_index) {
                        leaf_field = MIR_INVALID_ID;
                        leaf_index = leaf.index;
                        wildcard_element = leaf_index == MIR_INVALID_ID;
                    } else {
                        leaf_field = leaf.field;
                    }
                }
                if (leaf_field == MIR_INVALID_ID &&
                    leaf_index == MIR_INVALID_ID && !wildcard_element) {
                    continue;
                }
                uint64_t key = 0;
                if (wildcard_element) {
                    key = wildcard_key(p, fr.field_index);
                    if (element_all_loans.find(key) != element_all_loans.end()) {
                        continue;
                    }
                } else {
                    key = leaf_field != MIR_INVALID_ID
                              ? field_key(p, leaf_field)
                              : element_key(p, leaf_index);
                    if ((leaf_field != MIR_INVALID_ID &&
                         field_loans.find(key) != field_loans.end()) ||
                        (leaf_field == MIR_INVALID_ID &&
                         element_loans.find(key) != element_loans.end())) {
                        continue;
                    }
                }
                Loan loan;
                loan.target.root = p;
                loan.target.path = pd.move_path_id;
                loan.target.param_index = pd.param_index;
                loan.target.known = true;
                loan.start = 0;
                loan.end = 0;
                loan.escaped = true;
                loan.region = fr.region;
                const uint32_t idx = static_cast<uint32_t>(loans.size());
                loans.push_back(std::move(loan));
                if (wildcard_element) {
                    element_all_loans[key] = idx;
                    element_all_params[key] = pd.param_index;
                } else if (leaf_field != MIR_INVALID_ID) {
                    field_loans[key] = idx;
                    field_params[key] = pd.param_index;
                } else {
                    element_loans[key] = idx;
                    element_params[key] = pd.param_index;
                }
            }
        }
    }

    // A borrowing-view parameter (`string_view`, `span`, `Chunk`) borrows
    // caller storage. Seed a caller-owned loan so a local copy or a derived
    // view (`var p = path; p.subview(...)`) keeps the caller's provenance
    // instead of looking like a view of the parameter slot itself.
    for (uint32_t p = 0; p < function.places.size(); ++p) {
        const MIRPlaceDef& pd = function.places[p];
        if (pd.storage_class != static_cast<uint8_t>(MIRStorageClass::Parameter)) {
            continue;
        }
        if (!is_borrow_view_type(module, pd.type)) continue;
        if (place_loans.find(p) != place_loans.end()) continue;
        Loan loan;
        loan.target.root = p;
        loan.target.path = pd.move_path_id;
        loan.target.param_index = pd.param_index;
        loan.target.known = true;
        loan.escaped = true;
        const uint32_t idx = static_cast<uint32_t>(loans.size());
        loans.push_back(std::move(loan));
        place_loans[p] = idx;
        if (pd.param_index != MIR_INVALID_ID) {
            place_params[p] = pd.param_index;
        }
    }

    // A reference parameter is a caller-owned borrow. Seed it as a loan so
    // passing it through a wrapper/future call carries the caller's region
    // instead of looking like an unborrowed value. This is the call-site side
    // of lifetime inference for `fn wrap(x: &'a T) -> FutureHandle<'a, U>`.
    for (uint32_t p = 0; p < function.places.size(); ++p) {
        const MIRPlaceDef& pd = function.places[p];
        if (pd.storage_class != static_cast<uint8_t>(MIRStorageClass::Parameter)) {
            continue;
        }
        if (!has_fn_region_sig || !fn_region_sig.future_return) continue;
        if (pd.type == MIR_INVALID_ID || pd.type >= module.types.types.size()) {
            continue;
        }
        const MIRTypeRecord& tr = module.types.types[pd.type];
        // MIR lowers `&T` parameters to pointer slots. A pointer parameter is
        // a caller-owned reference only when its region signature names an
        // input region; raw-pointer parameters have no region and stay out.
        const bool reference_region =
            has_fn_region_sig && pd.param_index != MIR_INVALID_ID &&
            pd.param_index < fn_region_sig.param_regions.size() &&
            fn_region_sig.param_regions[pd.param_index] != MIR_INVALID_ID;
        if (tr.kind != MIRTypeKind::Reference &&
            !(tr.kind == MIRTypeKind::Pointer && reference_region)) {
            continue;
        }
        if (place_loans.find(p) != place_loans.end()) continue;
        Loan loan;
        loan.target.root = p;
        loan.target.path = pd.move_path_id;
        loan.target.param_index = pd.param_index;
        loan.target.known = true;
        loan.mutable_loan = (tr.flags & TF_MUTABLE) != 0;
        loan.start = 0;
        loan.end = 0;
        loan.escaped = true;
        if (has_fn_region_sig && pd.param_index != MIR_INVALID_ID &&
            pd.param_index < fn_region_sig.param_regions.size()) {
            loan.region = fn_region_sig.param_regions[pd.param_index];
        }
        const uint32_t idx = static_cast<uint32_t>(loans.size());
        loans.push_back(std::move(loan));
        place_loans[p] = idx;
        if (pd.param_index != MIR_INVALID_ID) {
            place_params[p] = pd.param_index;
        }
    }

    auto preserves_reference_parameter_loan = [&](PlaceId pid) -> bool {
        if (!has_fn_region_sig || !fn_region_sig.future_return) return false;
        if (pid == MIR_INVALID_ID || pid >= function.places.size()) return false;
        const MIRPlaceDef& pp = function.places[pid];
        if (pp.storage_class != static_cast<uint8_t>(MIRStorageClass::Parameter)) {
            return false;
        }
        if (pp.type == MIR_INVALID_ID || pp.type >= module.types.types.size()) {
            return false;
        }
        const MIRTypeRecord& tr = module.types.types[pp.type];
        if (tr.kind == MIRTypeKind::Reference) return true;
        return tr.kind == MIRTypeKind::Pointer && has_fn_region_sig &&
               pp.param_index != MIR_INVALID_ID &&
               pp.param_index < fn_region_sig.param_regions.size() &&
               fn_region_sig.param_regions[pp.param_index] != MIR_INVALID_ID;
    };

    auto ensure_reference_parameter_loan = [&](PlaceId pid) -> uint32_t {
        const auto existing = place_loans.find(pid);
        if (existing != place_loans.end()) return existing->second;
        if (!preserves_reference_parameter_loan(pid)) return MIR_INVALID_ID;
        const MIRPlaceDef& pp = function.places[pid];
        const MIRTypeRecord& tr = module.types.types[pp.type];
        Loan loan;
        loan.target.root = pid;
        loan.target.path = pp.move_path_id;
        loan.target.param_index = pp.param_index;
        loan.target.known = true;
        loan.mutable_loan = (tr.flags & TF_MUTABLE) != 0;
        loan.start = 0;
        loan.end = 0;
        loan.escaped = true;
        if (has_fn_region_sig && pp.param_index != MIR_INVALID_ID &&
            pp.param_index < fn_region_sig.param_regions.size()) {
            loan.region = fn_region_sig.param_regions[pp.param_index];
        }
        const uint32_t idx = static_cast<uint32_t>(loans.size());
        loans.push_back(std::move(loan));
        place_loans[pid] = idx;
        if (pp.param_index != MIR_INVALID_ID) {
            place_params[pid] = pp.param_index;
        }
        return idx;
    };

    // A coroutine poll/resume function receives references through frame
    // fields that were created before the suspension. Treat each reference
    // frame field as a live loan rooted at the frame pointer so a move/drop of
    // another frame field while it is live is rejected (S4.1).

    PlaceId frame_root = MIR_INVALID_ID;
    for (uint32_t p = 0; p < function.places.size(); ++p) {
        if (function.places[p].storage_class ==
            static_cast<uint8_t>(MIRStorageClass::FramePtr)) {
            frame_root = p;
            break;
        }
    }
    std::unordered_map<ConstantId, PlaceId> frame_field_places;
    if (frame_root != MIR_INVALID_ID) {
        for (uint32_t p = 0; p < function.places.size(); ++p) {
            const MIRPlaceDef& pd = function.places[p];
            if (pd.storage_class != static_cast<uint8_t>(MIRStorageClass::FrameField)) {
                continue;
            }
            if (pd.frame_field != MIR_INVALID_ID) {
                frame_field_places[pd.frame_field] = p;
            }
            if (pd.type >= module.types.types.size()) continue;
            const MIRTypeKind kind = module.types.types[pd.type].kind;
            if (kind != MIRTypeKind::Reference && kind != MIRTypeKind::Pointer) {
                continue;
            }
            Loan loan;
            loan.target.root = frame_root;
            loan.target.known = true;
            loan.frame_loan = true;
            loan.frame_field_place = p;
            const uint32_t idx = static_cast<uint32_t>(loans.size());
            loans.push_back(std::move(loan));
            place_loans[p] = idx;

        }
    }

    auto operands_of = [&](const MIRInstruction& inst) {
        return inst.operand_count == 0 ? static_cast<const MIROperand*>(nullptr)
                                       : &function.operands[inst.operand_offset];
    };
    auto mark_escape_at_current_point = [&](uint32_t loan) {
        if (loan >= loans.size()) return;
        if (current_block == MIR_INVALID_ID || current_inst == MIR_INVALID_ID) {
            // Defensive fallback for a use outside the traversal (seed setup):
            // keep the permanent exemption.
            loans[loan].escaped = true;
            return;
        }
        escape_events.push_back({current_block, current_inst, loan});
    };
    auto use_value = [&](const MIROperand& op, uint32_t lin, bool may_escape) {
        if (op.kind() != MIROperandKind::Value) return;
        const auto it = value_loans.find(op.id);
        if (it == value_loans.end()) return;
        Loan& loan = loans[it->second];
        loan.end = lin;
        if (may_escape) mark_escape_at_current_point(it->second);
        const auto aliases = value_aliases.find(op.id);
        if (aliases != value_aliases.end()) {
            for (uint32_t alias : aliases->second) {
                if (alias >= loans.size()) continue;
                loans[alias].end = lin;
                if (may_escape) mark_escape_at_current_point(alias);
            }
        }
    };
    // Follow a raw pointer value to the known call that produced it. A
    // pointer-returning method with one reference argument (`string.data()`,
    // `vector.get_ptr()`) aliases that argument, so a view built from the
    // pointer retains the argument's loan.
    auto pointer_value_source = [&](ValueId vid, uint32_t& loan_out,
                                    uint32_t& source_out) -> bool {
        uint32_t v = vid;
        for (uint32_t depth = 0; depth < 4; ++depth) {
            if (v >= function.values.size()) return false;
            const uint32_t di = function.values[v].def_inst;
            if (di >= function.instructions.size()) return false;
            const MIRInstruction& def = function.instructions[di];
            const MIROperand* dops = def.operand_count == 0
                                         ? nullptr
                                         : &function.operands[def.operand_offset];
            if (def.opcode() == MIROpcode::Cast && dops != nullptr &&
                dops[0].kind() == MIROperandKind::Value) {
                v = dops[0].id;
                continue;
            }
            if (def.opcode() != MIROpcode::Call || dops == nullptr ||
                def.operand_count < 2 || dops[0].kind() != MIROperandKind::Symbol) {
                return false;
            }
            // Only a pointer/reference-returning call can be a pointer
            // source. A scalar helper such as `s.size()` also takes a
            // reference argument, but its integer result cannot address the
            // string bytes.
            if (def.result_or_place == MIR_INVALID_ID ||
                def.result_or_place >= function.values.size()) {
                return false;
            }
            const TypeId result_type =
                function.values[def.result_or_place].type;
            if (result_type == MIR_INVALID_ID ||
                result_type >= module.types.types.size()) {
                return false;
            }
            const MIRTypeKind result_kind =
                module.types.types[result_type].kind;
            if (result_kind != MIRTypeKind::Pointer &&
                result_kind != MIRTypeKind::Reference &&
                !is_borrow_view_type(module, result_type)) {
                return false;
            }
            uint32_t found = MIR_INVALID_ID;
            for (uint16_t i = 1; i < def.operand_count; ++i) {
                if (dops[i].kind() != MIROperandKind::Value) continue;
                const auto it = value_loans.find(dops[i].id);
                if (it == value_loans.end() || it->second >= loans.size()) continue;
                if (found != MIR_INVALID_ID) return false; // ambiguous
                found = it->second;
                const auto vp = value_params.find(dops[i].id);
                source_out = vp != value_params.end()
                                 ? vp->second
                                 : loans[found].target.param_index;
            }
            if (found == MIR_INVALID_ID) return false;
            loan_out = found;
            return true;
        }
        return false;
    };
    auto target_of_address = [&](const MIROperand& op, LoanTarget& out) -> bool {
        if (op.kind() != MIROperandKind::Value) return false;
        const auto at = address_targets.find(op.id);
        if (at != address_targets.end()) {
            out = at->second;
            return out.known;
        }
        // `&*p` / a reborrow through a reference value: inherit the source loan.
        const auto lt = value_loans.find(op.id);
        if (lt != value_loans.end() && lt->second < loans.size()) {
            out = loans[lt->second].target;
            return out.known;
        }
        return false;
    };
    // Lift a borrowed-view/future loan carried by a place, a field/element
    // inside it, or a nested aggregate copied into it. Variant/struct/array
    // carriers are traversed through the same field/element/source maps as
    // direct view headers.
    auto lift_place_view_loan = [&](PlaceId pid, TypeId& type,
                                    uint32_t& loan, uint32_t& param) -> bool {
        loan = MIR_INVALID_ID;
        param = MIR_INVALID_ID;
        type = MIR_INVALID_ID;
        if (pid >= function.places.size()) return false;
        type = function.places[pid].type;
        if (!(contains_future_handle_type(module, type) ||
              is_borrow_view_type(module, type))) {
            return false;
        }
        PlaceId work[16];
        uint32_t work_count = 0;
        work[work_count++] = pid;
        for (uint32_t wi = 0; wi < work_count; ++wi) {
            const PlaceId cur = work[wi];
            const auto it = place_loans.find(cur);
            if (it != place_loans.end() && it->second < loans.size()) {
                loan = it->second;
                const auto pp = place_params.find(cur);
                if (pp != place_params.end()) param = pp->second;
                else param = loans[loan].target.param_index;
                return true;
            }
            for (const auto& fl : field_loans) {
                if (static_cast<PlaceId>(fl.first >> 32) != cur) continue;
                if (fl.second >= loans.size()) continue;
                loan = fl.second;
                const auto fp = field_params.find(fl.first);
                if (fp != field_params.end()) param = fp->second;
                else param = loans[loan].target.param_index;
                return true;
            }
            for (const auto& el : element_loans) {
                if (static_cast<PlaceId>(el.first >> 32) != cur) continue;
                if (el.second >= loans.size()) continue;
                loan = el.second;
                const auto ep = element_params.find(el.first);
                if (ep != element_params.end()) param = ep->second;
                else param = loans[loan].target.param_index;
                return true;
            }
            for (const auto& el : element_all_loans) {
                if (static_cast<PlaceId>(el.first >> 32) != cur) continue;
                if (el.second >= loans.size()) continue;
                loan = el.second;
                const auto ep = element_all_params.find(el.first);
                if (ep != element_all_params.end()) param = ep->second;
                else param = loans[loan].target.param_index;
                return true;
            }
            if (work_count + 2 <= 16) {
                for (const auto& fs : field_place_sources) {
                    if (static_cast<PlaceId>(fs.first >> 32) != cur) continue;
                    if (fs.second < function.places.size() &&
                        fs.second != cur) {
                        work[work_count++] = fs.second;
                    }
                }
                for (const auto& es : element_place_sources) {
                    if (static_cast<PlaceId>(es.first >> 32) != cur) continue;
                    if (es.second < function.places.size() &&
                        es.second != cur) {
                        work[work_count++] = es.second;
                    }
                }
            }
        }
        return false;
    };
    auto merge_source_aliases = [&](PlaceId source,
                                    std::vector<uint32_t>& out) {
        if (source >= function.places.size()) return;
        const auto pl = place_loans.find(source);
        if (pl != place_loans.end() && pl->second < loans.size() &&
            std::find(out.begin(), out.end(), pl->second) == out.end()) {
            out.push_back(pl->second);
        }
        const auto pa = place_aliases.find(source);
        if (pa != place_aliases.end()) {
            for (uint32_t l : pa->second) {
                if (l < loans.size() &&
                    std::find(out.begin(), out.end(), l) == out.end()) {
                    out.push_back(l);
                }
            }
        }
    };
    // Resolve a view/future loan carried either directly by a place or through
    // the address value the lowering uses for a by-value aggregate argument.
    auto operand_view_loan = [&](const MIROperand& op, TypeId& type,
                                 uint32_t& loan, uint32_t& param) -> bool {
        loan = MIR_INVALID_ID;
        param = MIR_INVALID_ID;
        type = MIR_INVALID_ID;
        if (op.kind() == MIROperandKind::Place && op.id < function.places.size()) {
            return lift_place_view_loan(op.id, type, loan, param);
        }
        if (op.kind() != MIROperandKind::Value) return false;
        // The address value for a by-value aggregate argument is emitted as
        // AddressOf. Use its original place type/loan even when AddressOf
        // retargets a borrowing-view temporary to the view's source.
        if (op.id < function.values.size()) {
            const uint32_t def = function.values[op.id].def_inst;
            if (def < function.instructions.size()) {
                const MIRInstruction& dinst = function.instructions[def];
                const MIROperand* dops = dinst.operand_count == 0
                                             ? nullptr
                                             : &function.operands[dinst.operand_offset];
                if (dinst.opcode() == MIROpcode::AddressOf && dops != nullptr &&
                    dops[0].kind() == MIROperandKind::Place &&
                    dops[0].id < function.places.size()) {
                    if (lift_place_view_loan(dops[0].id, type, loan, param)) {
                        return true;
                    }
                }
            }
        }
        const auto at = address_targets.find(op.id);
        if (at != address_targets.end() && at->second.known &&
            at->second.root < function.places.size()) {
            if (lift_place_view_loan(at->second.root, type, loan, param)) {
                return true;
            }
        }
        if (op.id < function.values.size()) type = function.values[op.id].type;
        const auto vit = value_loans.find(op.id);
        if (vit != value_loans.end()) loan = vit->second;
        const auto vp = value_params.find(op.id);
        if (vp != value_params.end()) param = vp->second;
        return loan != MIR_INVALID_ID;
    };

    // ── Origin-mask helpers (A1.1) ─────────────────────────────────────────
    uint32_t origin_param_count =
        has_fn_region_sig ? fn_region_sig.origin_param_count : 0;
    if (origin_param_count == 0) {
        for (const MIRPlaceDef& pd : function.places) {
            if (pd.storage_class ==
                    static_cast<uint8_t>(MIRStorageClass::Parameter) &&
                pd.param_index != MIR_INVALID_ID) {
                origin_param_count =
                    std::max(origin_param_count, pd.param_index + 1);
            }
        }
    }
    const auto origin_local_mask_for = [&](uint32_t local_index) {
        return MIROriginMask::for_bit(
            origin_local_bit(origin_param_count, local_index));
    };
    const auto mask_has_local_origin = [&](const MIROriginMask& mask) {
        const uint32_t local_base = origin_local_base(origin_param_count);
        const auto& words = mask.words();
        for (size_t wi = 0; wi < words.size(); ++wi) {
            uint64_t word = words[wi];
            const uint32_t word_base = static_cast<uint32_t>(wi * 64);
            if (word_base + 64 <= local_base) continue;
            if (word_base < local_base) {
                word &= (~0ull << (local_base - word_base));
            }
            if (word != 0) return true;
        }
        return false;
    };
    auto origin_mask_for_target = [&](const LoanTarget& target) -> MIROriginMask {
        MIROriginMask mask;
        if (target.param_index != MIR_INVALID_ID) {
            mask.set(origin_param_bit(target.param_index));
        }
        if (!target.known) return mask;
        if (target.root >= function.places.size()) {
            mask.set(MIR_ORIGIN_STATIC_BIT);
            return mask;
        }
        if (target.root < function.places.size()) {
            const MIRPlaceDef& pd = function.places[target.root];
            const auto sc = static_cast<MIRStorageClass>(pd.storage_class);
            if (sc == MIRStorageClass::Parameter) {
                if (pd.param_index != MIR_INVALID_ID) {
                    mask.set(origin_param_bit(pd.param_index));
                }
            } else if (sc == MIRStorageClass::Global) {
                mask.set(MIR_ORIGIN_STATIC_BIT);
            } else if (sc == MIRStorageClass::Local ||
                       sc == MIRStorageClass::Temporary ||
                       sc == MIRStorageClass::FrameField ||
                       sc == MIRStorageClass::FramePtr) {
                mask.unite(origin_local_mask_for(0));
            }
        }
        return mask;
    };
    auto origin_mask_for_loan = [&](uint32_t loan) -> MIROriginMask {
        if (loan >= loans.size()) return MIROriginMask();
        return origin_mask_for_target(loans[loan].target);
    };
    auto origin_mask_for_operand = [&](const MIROperand& op) -> MIROriginMask {
        MIROriginMask mask;
        if (op.kind() == MIROperandKind::Place) {
            const auto po = place_origin_masks.find(op.id);
            if (po != place_origin_masks.end()) mask.unite(po->second);
            const auto pp = place_params.find(op.id);
            if (pp != place_params.end()) {
                mask.set(origin_param_bit(pp->second));
            }
            const auto pl = place_loans.find(op.id);
            if (pl != place_loans.end()) {
                mask.unite(origin_mask_for_loan(pl->second));
            }
        } else if (op.kind() == MIROperandKind::Value) {
            const auto vo = value_origin_masks.find(op.id);
            if (vo != value_origin_masks.end()) mask.unite(vo->second);
            const auto vp = value_params.find(op.id);
            if (vp != value_params.end()) {
                mask.set(origin_param_bit(vp->second));
            }
            const auto vl = value_loans.find(op.id);
            if (vl != value_loans.end()) {
                mask.unite(origin_mask_for_loan(vl->second));
            }
            if (op.id < function.values.size()) {
                const uint32_t def = function.values[op.id].def_inst;
                if (def < function.instructions.size()) {
                    const MIROpcode dop =
                        function.instructions[def].opcode();
                    if (dop == MIROpcode::GlobalAddr ||
                        dop == MIROpcode::FunctionAddr ||
                        dop == MIROpcode::ConstString) {
                        mask.set(MIR_ORIGIN_STATIC_BIT);
                    }
                }
            }
            const auto at = address_targets.find(op.id);
            if (at != address_targets.end() && at->second.known) {
                mask.unite(origin_mask_for_target(at->second));
            }
        }
        return mask;
    };
    if (has_fn_region_sig &&
        fn_region_sig.origin_contract != MIROriginContract::None) {
        for (uint32_t p = 0; p < function.places.size(); ++p) {
            const MIRPlaceDef& pd = function.places[p];
            if (pd.storage_class !=
                    static_cast<uint8_t>(MIRStorageClass::Parameter) ||
                pd.param_index == MIR_INVALID_ID) {
                continue;
            }
            MIROriginMask mask;
            if (pd.param_index < fn_region_sig.param_origin_masks.size()) {
                mask = fn_region_sig.param_origin_masks[pd.param_index];
            }
            if (!mask.empty()) place_origin_masks[p] = mask;
        }
    }

    // A temporary/local written in more than one CFG block is a conditional
    // result: a merge load may observe any predecessor branch's loan.
    std::unordered_set<PlaceId> conditional_places;
    {
        std::unordered_map<PlaceId, BlockId> first_writer;
        for (uint32_t b = 0; b < nblocks; ++b) {
            const MIRBlock& block = function.blocks[b];
            if (block.inst_start == MIR_INVALID_ID) continue;
            const uint32_t end = block.inst_start + block.inst_count;
            for (uint32_t ii = block.inst_start; ii < end && ii < function.instructions.size(); ++ii) {
                const MIRInstruction& inst = function.instructions[ii];
                const MIROperand* ops = inst.operand_count == 0
                                            ? nullptr
                                            : &function.operands[inst.operand_offset];
                if (ops == nullptr || ops[0].kind() != MIROperandKind::Place) continue;
                bool writes_dest = false;
                if (inst.opcode() == MIROpcode::Store) {
                    writes_dest = inst.operand_count == 2;
                } else if (inst.opcode() == MIROpcode::Assign ||
                           inst.opcode() == MIROpcode::MoveInit ||
                           inst.opcode() == MIROpcode::CopyInit) {
                    writes_dest = true;
                }
                if (!writes_dest) continue;
                const auto ins = first_writer.emplace(ops[0].id, b);
                if (!ins.second && ins.first->second != b) {
                    conditional_places.insert(ops[0].id);
                }
            }
        }
    }

    for (uint32_t lin = 0; lin < order.size(); ++lin) {
        const InstRef ref = order[lin];
        current_block = ref.block;
        current_inst = ref.inst;
        if (ref.inst >= function.instructions.size()) continue;
        const MIRInstruction& inst = function.instructions[ref.inst];
        const MIROperand* ops = operands_of(inst);
        switch (inst.opcode()) {
            case MIROpcode::AddressOf: {
                if (ops == nullptr || ops[0].kind() != MIROperandKind::Place ||
                    ops[0].id >= function.places.size()) {
                    break;
                }
                if (contains_future_handle_type(
                        module, function.places[ops[0].id].type) ||
                    is_direct_borrow_view_type(
                        module, function.places[ops[0].id].type)) {
                    if (const auto pl = place_loans.find(ops[0].id);
                        pl != place_loans.end() && pl->second < loans.size()) {
                        loans[pl->second].end = lin;
                    }
                    if (const auto pa = place_aliases.find(ops[0].id);
                        pa != place_aliases.end()) {
                        for (uint32_t alias : pa->second) {
                            if (alias < loans.size()) loans[alias].end = lin;
                        }
                    }
                }
                LoanTarget t;
                const PlaceId address_place = ops[0].id;
                t.root = address_place;
                t.path = function.places[t.root].move_path_id;
                t.param_index = function.places[t.root].param_index;
                t.known = true;
                t.projections.clear();
                // A borrow of a borrowing-view temporary is transparent: the
                // temporary itself owns no storage, so the loan must target the
                // view's source (`to_view().trim()` returns the original
                // string's loan, not the temporary's).
                if ((is_direct_borrow_view_type(
                         module, function.places[t.root].type) ||
                     (function.places[t.root].type < module.types.types.size() &&
                      module.types.types[function.places[t.root].type]
                          .contains_borrow_view)) &&
                    !is_future_handle_type(module, function.places[t.root].type)) {
                    const auto view_loan = place_loans.find(address_place);
                    if (view_loan != place_loans.end() &&
                        view_loan->second < loans.size()) {
                        t = loans[view_loan->second].target;
                    }
                }
                if (inst.result_or_place != MIR_INVALID_ID) {
                    address_targets[inst.result_or_place] = t;
                    if (packed_places.count(address_place) != 0) {
                        packed_addresses.insert(inst.result_or_place);
                    }
                }
                break;
            }
            case MIROpcode::FieldAddr:
            case MIROpcode::IndexAddr: {
                if (ops == nullptr || inst.operand_count < 2) break;
                LoanTarget base;
                TypeId aggregate = MIR_INVALID_ID;
                if (ops[0].kind() == MIROperandKind::Place &&
                    ops[0].id < function.places.size()) {
                    base.root = ops[0].id;
                    base.path = function.places[base.root].move_path_id;
                    base.param_index = function.places[base.root].param_index;
                    base.known = true;
                    aggregate = function.places[base.root].type;
                } else if (ops[0].kind() == MIROperandKind::Value) {
                    const auto at = address_targets.find(ops[0].id);
                    if (at != address_targets.end()) {
                        base = at->second;
                    } else {
                        target_of_address(ops[0], base);
                    }
                    if (ops[0].id < function.values.size()) {
                        aggregate = function.values[ops[0].id].type;
                    }
                }
                if (!base.known) break;
                // A pointer/reference base addresses the pointee aggregate;
                // resolve field names and indices against the pointee type.
                if (aggregate != MIR_INVALID_ID && aggregate < module.types.types.size()) {
                    const MIRTypeRecord& ar = module.types.types[aggregate];
                    if (ar.kind == MIRTypeKind::Pointer ||
                        ar.kind == MIRTypeKind::Reference) {
                        aggregate = ar.element;
                    }
                }
                // The projection can arrive as a Place (a selected place)
                // or as an address-producing Value (FieldAddr/IndexAddr). Keep
                // both sets in sync: a packed array field reaches IndexAddr as
                // a Value, and its element reference must still be rejected.
                bool packed_projection =
                    packed_places.count(ops[0].id) != 0 ||
                    packed_addresses.count(ops[0].id) != 0;
                if (aggregate != MIR_INVALID_ID && aggregate < module.types.types.size() &&
                    module.types.types[aggregate].packed) {
                    packed_projection = true;
                }
                LoanTarget projected = base;
                projected.path = project_path(
                    module, function, base.path, aggregate, ops[1]
                );
                if (inst.opcode() == MIROpcode::FieldAddr) {
                    uint32_t field_index = MIR_INVALID_ID;
                    if (ops[1].kind() == MIROperandKind::Constant) {
                        field_index = field_index_for_constant(
                            module, module.types, aggregate, ops[1].id);
                    }
                    projected.projections.push_back({field_index, false});
                } else {
                    uint64_t index = 0;
                    if (ops[1].kind() == MIROperandKind::Value &&
                        constant_index(module, ops[1].id, function, index)) {
                        projected.projections.push_back(
                            {static_cast<uint32_t>(index), true});
                    } else {
                        projected.projections.push_back({MIR_INVALID_ID, true});
                    }
                }
                if (inst.result_or_place != MIR_INVALID_ID) {
                    address_targets[inst.result_or_place] = projected;
                    if (packed_projection) packed_places.insert(inst.result_or_place);
                    // A field address of a future-bearing aggregate carries the
                    // aggregate's whole-place loan when the field itself has no
                    // dedicated reference-field loan (the common `W { h: f }`
                    // case). This makes `block_on(w.h)` a use of the frame
                    // borrow so the referent cannot end first.
                    TypeId ft = MIR_INVALID_ID;
                    if (inst.result_or_place < function.values.size()) {
                        ft = function.values[inst.result_or_place].type;
                    } else if (inst.result_or_place < function.places.size()) {
                        ft = function.places[inst.result_or_place].type;
                    }
                    if (ft != MIR_INVALID_ID &&
                        contains_future_handle_type(module, ft) &&
                        value_loans.find(inst.result_or_place) == value_loans.end()) {
                        uint32_t fl = MIR_INVALID_ID;
                        if (ops[1].kind() == MIROperandKind::Constant) {
                            const auto lit = field_loans.find(
                                field_key(base.root, ops[1].id));
                            if (lit != field_loans.end()) fl = lit->second;
                        }
                        if (fl == MIR_INVALID_ID) {
                            const auto plt = place_loans.find(base.root);
                            if (plt != place_loans.end()) fl = plt->second;
                        }
                        if (fl != MIR_INVALID_ID && fl < loans.size()) {
                            value_loans[inst.result_or_place] = fl;
                            loans[fl].end = lin;
                            const auto pp = place_params.find(base.root);
                            if (pp != place_params.end()) {
                                value_params[inst.result_or_place] = pp->second;
                            }
                        }
                    }
                    // A field/element address of a view payload is a use of
                    // the stored view loan; carry it to the address value so a
                    // subsequent Borrow/Load keeps the source alive. Consult
                    // field/element loans, copied-aggregate source places and
                    // the base carrier's lifted loan.
                    if (ft != MIR_INVALID_ID &&
                        (is_borrow_view_type(module, ft) ||
                         contains_future_handle_type(module, ft)) &&
                        value_loans.find(inst.result_or_place) ==
                            value_loans.end()) {
                        uint32_t fl = MIR_INVALID_ID;
                        uint32_t fp = MIR_INVALID_ID;
                        PlaceId source_place = MIR_INVALID_ID;
                        if (inst.opcode() == MIROpcode::FieldAddr &&
                            ops[1].kind() == MIROperandKind::Constant) {
                            const uint64_t key =
                                field_key(base.root, ops[1].id);
                            const auto lit = field_loans.find(key);
                            if (lit != field_loans.end()) fl = lit->second;
                            const auto pit = field_params.find(key);
                            if (pit != field_params.end()) fp = pit->second;
                            if (fl == MIR_INVALID_ID) {
                                const auto src =
                                    field_place_sources.find(key);
                                if (src != field_place_sources.end()) {
                                    source_place = src->second;
                                }
                            }
                        } else if (inst.opcode() == MIROpcode::IndexAddr &&
                                   ops[1].kind() == MIROperandKind::Value) {
                            uint64_t index = 0;
                            if (constant_index(module, ops[1].id, function,
                                               index) &&
                                index <= 0xFFFFFFFFull) {
                                const uint64_t key = element_key(
                                    base.root, static_cast<uint32_t>(index));
                                const auto lit = element_loans.find(key);
                                if (lit != element_loans.end()) fl = lit->second;
                                const auto eit = element_params.find(key);
                                if (eit != element_params.end()) fp = eit->second;
                                if (fl == MIR_INVALID_ID) {
                                    const auto src =
                                        element_place_sources.find(key);
                                    if (src != element_place_sources.end()) {
                                        source_place = src->second;
                                    }
                                }
                            }
                        }
                        if (fl == MIR_INVALID_ID &&
                            source_place != MIR_INVALID_ID) {
                            TypeId st = MIR_INVALID_ID;
                            lift_place_view_loan(source_place, st, fl, fp);
                        }
                        if (fl == MIR_INVALID_ID) {
                            TypeId bt = MIR_INVALID_ID;
                            lift_place_view_loan(base.root, bt, fl, fp);
                        }
                        if (fl != MIR_INVALID_ID && fl < loans.size()) {
                            value_loans[inst.result_or_place] = fl;
                            loans[fl].end = lin;
                            std::vector<uint32_t> aliases;
                            merge_source_aliases(base.root, aliases);
                            if (source_place != MIR_INVALID_ID) {
                                merge_source_aliases(source_place, aliases);
                            }
                            if (aliases.size() > 1) {
                                value_aliases[inst.result_or_place] = aliases;
                            } else if (aliases.size() == 1 &&
                                       aliases[0] != fl) {
                                value_aliases[inst.result_or_place] = aliases;
                            }
                            if (fp != MIR_INVALID_ID) {
                                value_params[inst.result_or_place] = fp;
                            }
                        }
                    }
                }
                break;
            }
            case MIROpcode::Borrow:
            case MIROpcode::BorrowMut: {
                if (ops == nullptr || inst.operand_count == 0) break;
                const bool packed_borrow =
                    packed_addresses.count(ops[0].id) != 0 ||
                    packed_places.count(ops[0].id) != 0;
                if (packed_borrow) {
                    report(result.diagnostics, function, function_index, order, lin,
                           "SAFE-VALID-008",
                           "cannot create a reference to a field of a packed aggregate");
                }
                // The address operand is a use of any loan it reborrows.
                use_value(ops[0], lin, false);
                Loan loan;
                target_of_address(ops[0], loan.target);
                loan.mutable_loan = inst.opcode() == MIROpcode::BorrowMut;
                loan.start = lin;
                loan.end = lin;
                loan.borrow_lin = lin;
                // A borrow through a by-value view parameter targets the local
                // view header only as a provenance proxy; it does not borrow
                // the header's storage. Mark it caller-owned like the seed loan
                // for that parameter, otherwise dropping the header at function
                // exit is misreported as moving while borrowed.
                if (loan.target.known &&
                    loan.target.root < function.places.size() &&
                    is_direct_borrow_view_type(
                        module, function.places[loan.target.root].type)) {
                    loan.escaped = true;
                }
                const uint32_t idx = static_cast<uint32_t>(loans.size());
                loans.push_back(std::move(loan));
                if (inst.result_or_place != MIR_INVALID_ID) {
                    value_loans[inst.result_or_place] = idx;
                    value_aliases.erase(inst.result_or_place);
                }
                break;
            }
            case MIROpcode::Param: {
                if (frame_root != MIR_INVALID_ID &&
                    inst.result_or_place != MIR_INVALID_ID &&
                    inst.result_or_place < function.values.size() &&
                    frame_root < function.places.size() &&
                    function.values[inst.result_or_place].type ==
                        function.places[frame_root].type) {
                    LoanTarget t;
                    t.root = frame_root;
                    t.path = function.places[frame_root].move_path_id;
                    t.known = true;
                    address_targets[inst.result_or_place] = t;
                }
                break;
            }
            case MIROpcode::GlobalAddr:
            case MIROpcode::FunctionAddr: {
                if (inst.result_or_place != MIR_INVALID_ID) {
                    LoanTarget t;
                    // A global/function address has no frame place. Use the
                    // places-size sentinel so the multi-borrow contract can
                    // classify it as a static referent.
                    t.root = static_cast<PlaceId>(function.places.size());
                    t.known = true;
                    address_targets[inst.result_or_place] = t;
                }
                break;
            }
            case MIROpcode::Load: {
                if (ops == nullptr || inst.operand_count == 0) break;
                // A dereference through a reference/pointer value uses the loan.
                if (ops[0].kind() == MIROperandKind::Value) {
                    use_value(ops[0], lin, false);
                }
                // A loaded reference parameter (or a local holding one) carries
                // the parameter's region for the return-outlives check.
                if (ops[0].kind() == MIROperandKind::Place &&
                    ops[0].id < function.places.size() &&
                    inst.result_or_place != MIR_INVALID_ID) {
                    const MIRPlaceDef& pd = function.places[ops[0].id];
                    const bool is_frame_ptr =
                        pd.storage_class ==
                        static_cast<uint8_t>(MIRStorageClass::FramePtr);
                    uint32_t pidx = pd.param_index;
                    if (pidx == MIR_INVALID_ID) {
                        const auto pp = place_params.find(ops[0].id);
                        if (pp != place_params.end()) pidx = pp->second;
                    }
                    const bool is_ref_param =
                        pidx != MIR_INVALID_ID &&
                        pd.type < module.types.types.size() &&
                        (module.types.types[pd.type].kind == MIRTypeKind::Reference ||
                         module.types.types[pd.type].kind == MIRTypeKind::Pointer);
                    if (is_ref_param || is_frame_ptr) {
                        if (is_ref_param) {
                            value_params[inst.result_or_place] = pidx;
                        }
                        // The loaded value is the parameter's referent pointer.
                        // Remember which parameter place it came from so a
                        // field load through it (`self.field`) can resolve the
                        // S4.2b field facts. The coroutine frame pointer is
                        // tracked the same way for the S4.1 frame checks.
                        LoanTarget t;
                        t.root = ops[0].id;
                        t.path = pd.move_path_id;
                        t.param_index = pidx;
                        t.known = true;
                        address_targets[inst.result_or_place] = t;
                    }
                }
                // Loading a reference/view local yields another value carrying
                // its loan. A scalar field read out of a view-carrying variant
                // (for example the `i64` payload of `Result<i64, string_view>`)
                // does not inherit the carrier's view loan.
                if (ops[0].kind() == MIROperandKind::Place) {
                    if (ops[0].id < function.places.size()) {
                        ensure_reference_parameter_loan(ops[0].id);
                    }
                    bool load_carries_borrow = true;
                    if (inst.result_or_place != MIR_INVALID_ID &&
                        inst.result_or_place < function.values.size()) {
                        const TypeId rtype =
                            function.values[inst.result_or_place].type;
                        if (rtype < module.types.types.size() &&
                            module.types.types[rtype].kind !=
                                MIRTypeKind::Reference &&
                            !is_borrow_view_type(module, rtype) &&
                            !contains_future_handle_type(module, rtype) &&
                            !is_aggregate_kind(module, rtype)) {
                            load_carries_borrow = false;
                        }
                    }
                    const auto it = place_loans.find(ops[0].id);
                    if (it != place_loans.end() &&
                        inst.result_or_place != MIR_INVALID_ID &&
                        load_carries_borrow) {
                        value_loans[inst.result_or_place] = it->second;
                        loans[it->second].end = lin;
                    }
                    const auto pa = place_aliases.find(ops[0].id);
                    if (pa != place_aliases.end() &&
                        inst.result_or_place != MIR_INVALID_ID &&
                        load_carries_borrow) {
                        value_aliases[inst.result_or_place] = pa->second;
                        for (uint32_t alias : pa->second) {
                            if (alias < loans.size()) loans[alias].end = lin;
                        }
                    }
                }
                // A reference stored in a struct field, either through a place
                // base (`p.field`) or a pointer/reference base (`self.field`
                // after loading a reference parameter).
                if (inst.operand_count >= 2 &&
                    ops[1].kind() == MIROperandKind::Constant &&
                    inst.result_or_place != MIR_INVALID_ID) {
                    uint64_t fkey = 0;
                    bool have_key = false;
                    PlaceId fbase = MIR_INVALID_ID;
                    if (ops[0].kind() == MIROperandKind::Place) {
                        fbase = ops[0].id;
                        fkey = field_key(fbase, ops[1].id);
                        have_key = true;
                    } else if (ops[0].kind() == MIROperandKind::Value) {
                        const auto at = address_targets.find(ops[0].id);

                        if (at != address_targets.end() && at->second.known) {
                            fbase = at->second.root;
                            fkey = field_key(fbase, ops[1].id);
                            have_key = true;
                            if (at->second.root < function.places.size() &&
                                function.places[at->second.root].storage_class ==
                                    static_cast<uint8_t>(MIRStorageClass::FramePtr)) {

                                const auto fp = frame_field_places.find(ops[1].id);
                                if (fp != frame_field_places.end()) {
                                    const auto pl = place_loans.find(fp->second);
                                    if (pl != place_loans.end()) {
                                        value_loans[inst.result_or_place] = pl->second;
                                        loans[pl->second].end = lin;

                                    }
                                }
                            }
                        }
                    }
                    if (have_key) {
                        const auto fit = field_loans.find(fkey);
                        if (fit != field_loans.end()) {
                            value_loans[inst.result_or_place] = fit->second;
                            loans[fit->second].end = lin;
                        } else {
                            const auto src = field_place_sources.find(fkey);
                            if (src != field_place_sources.end()) {
                                TypeId st = MIR_INVALID_ID;
                                uint32_t sl = MIR_INVALID_ID;
                                uint32_t sp = MIR_INVALID_ID;
                                if (lift_place_view_loan(src->second, st, sl, sp)) {
                                    value_loans[inst.result_or_place] = sl;
                                    loans[sl].end = lin;
                                    if (sp != MIR_INVALID_ID) {
                                        value_params[inst.result_or_place] = sp;
                                    }
                                }
                            }
                        }
                        const auto fpi = field_params.find(fkey);
                        if (fpi != field_params.end()) {
                            value_params[inst.result_or_place] = fpi->second;
                        }
                    }
                }
                // A fixed-array element load: `<place>[const]`. Carry the
                // element's reference loan so `return v[0]` keeps its source
                // alive just like a direct reference field load.
                if (inst.operand_count >= 3 &&
                    ops[1].kind() == MIROperandKind::Value &&
                    inst.result_or_place != MIR_INVALID_ID) {
                    uint64_t index = 0;
                    if (constant_index(module, ops[1].id, function, index) &&
                        index <= 0xFFFFFFFFull) {
                        PlaceId base = MIR_INVALID_ID;
                        PlaceId wildcard_root = MIR_INVALID_ID;
                        uint32_t wildcard_field = MIR_INVALID_ID;
                        if (ops[0].kind() == MIROperandKind::Place) {
                            base = ops[0].id;
                            wildcard_root = base;
                            if (base < function.places.size()) {
                                const uint32_t path =
                                    function.places[base].move_path_id;
                                if (path != MIR_INVALID_ID &&
                                    path < function.move_paths.size()) {
                                    const MIRMovePathNode& node =
                                        function.move_paths[path];
                                    wildcard_field = node.field_index;
                                    if (node.root_place != MIR_INVALID_ID) {
                                        wildcard_root = node.root_place;
                                    }
                                }
                            }
                        } else if (ops[0].kind() == MIROperandKind::Value) {
                            const auto at = address_targets.find(ops[0].id);
                            if (at != address_targets.end() && at->second.known) {
                                base = at->second.root;
                                wildcard_root = at->second.root;
                                for (auto it =
                                         at->second.projections.rbegin();
                                     it != at->second.projections.rend(); ++it) {
                                    if (!it->array) {
                                        wildcard_field = it->index;
                                        break;
                                    }
                                }
                            }
                        }
                        if (base != MIR_INVALID_ID) {
                            const uint64_t key =
                                element_key(base, static_cast<uint32_t>(index));
                            const uint64_t all_key =
                                wildcard_key(wildcard_root, wildcard_field);
                            const auto lit = element_loans.find(key);
                            const auto all = element_all_loans.find(all_key);
                            uint32_t loan_id =
                                lit != element_loans.end()
                                    ? lit->second
                                    : (all != element_all_loans.end()
                                           ? all->second
                                           : MIR_INVALID_ID);
                            uint32_t loan_param = MIR_INVALID_ID;
                            if (loan_id == MIR_INVALID_ID) {
                                const auto src =
                                    element_place_sources.find(key);
                                if (src != element_place_sources.end()) {
                                    TypeId st = MIR_INVALID_ID;
                                    lift_place_view_loan(src->second, st,
                                                         loan_id, loan_param);
                                }
                            }
                            if (loan_id != MIR_INVALID_ID) {
                                value_loans[inst.result_or_place] = loan_id;
                                loans[loan_id].end = lin;
                            }
                            const auto lpi = element_params.find(key);
                            const auto lpa = element_all_params.find(all_key);
                            if (lpi != element_params.end()) {
                                value_params[inst.result_or_place] = lpi->second;
                            } else if (lpa != element_all_params.end()) {
                                value_params[inst.result_or_place] = lpa->second;
                            } else if (loan_param != MIR_INVALID_ID) {
                                value_params[inst.result_or_place] = loan_param;
                            }
                        }
                    }
                }
                // A carrier load (variant/struct/array holding a view) from an
                // address-projected field/element keeps the base carrier's
                // lifted loan even when the field key is nested.
                if (inst.result_or_place != MIR_INVALID_ID &&
                    value_loans.find(inst.result_or_place) ==
                        value_loans.end()) {
                    TypeId rtype = MIR_INVALID_ID;
                    if (inst.result_or_place < function.values.size()) {
                        rtype = function.values[inst.result_or_place].type;
                    }
                    const bool carrier_load =
                        rtype != MIR_INVALID_ID &&
                        (is_direct_borrow_view_type(module, rtype) ||
                         contains_future_handle_type(module, rtype) ||
                         (rtype < module.types.types.size() &&
                          module.types.types[rtype].kind ==
                              MIRTypeKind::Variant));
                    if (carrier_load) {
                        PlaceId base = MIR_INVALID_ID;
                        PlaceId source_place = MIR_INVALID_ID;
                        if (ops[0].kind() == MIROperandKind::Place &&
                            ops[0].id < function.places.size()) {
                            base = ops[0].id;
                            if (inst.operand_count >= 2 &&
                                ops[1].kind() == MIROperandKind::Constant) {
                                const auto src = field_place_sources.find(
                                    field_key(base, ops[1].id));
                                if (src != field_place_sources.end()) {
                                    source_place = src->second;
                                }
                            } else if (inst.operand_count >= 3 &&
                                       ops[1].kind() ==
                                           MIROperandKind::Value) {
                                uint64_t index = 0;
                                if (constant_index(module, ops[1].id,
                                                   function, index) &&
                                    index <= 0xFFFFFFFFull) {
                                    const auto src =
                                        element_place_sources.find(element_key(
                                            base,
                                            static_cast<uint32_t>(index)));
                                    if (src != element_place_sources.end()) {
                                        source_place = src->second;
                                    }
                                }
                            }
                        } else if (ops[0].kind() == MIROperandKind::Value) {
                            const auto at = address_targets.find(ops[0].id);
                            if (at != address_targets.end() &&
                                at->second.known) {
                                base = at->second.root;
                            }
                        }
                        uint32_t fl = MIR_INVALID_ID;
                        uint32_t fp = MIR_INVALID_ID;
                        TypeId bt = MIR_INVALID_ID;
                        if (source_place == MIR_INVALID_ID ||
                            !lift_place_view_loan(source_place, bt, fl, fp)) {
                            lift_place_view_loan(base, bt, fl, fp);
                        }
                        if (fl != MIR_INVALID_ID && fl < loans.size()) {
                            value_loans[inst.result_or_place] = fl;
                            loans[fl].end = lin;
                            std::vector<uint32_t> aliases;
                            merge_source_aliases(base, aliases);
                            if (source_place != MIR_INVALID_ID) {
                                merge_source_aliases(source_place, aliases);
                            }
                            if (aliases.size() > 1 ||
                                (aliases.size() == 1 && aliases[0] != fl)) {
                                value_aliases[inst.result_or_place] = aliases;
                            }
                            if (fp != MIR_INVALID_ID) {
                                value_params[inst.result_or_place] = fp;
                            }
                        }
                    }
                }
                if (inst.result_or_place != MIR_INVALID_ID) {
                    MIROriginMask loaded = origin_mask_for_operand(ops[0]);
                    if (inst.operand_count >= 2 &&
                        ops[0].kind() == MIROperandKind::Place &&
                        ops[1].kind() == MIROperandKind::Constant) {
                        const uint64_t key = field_key(ops[0].id, ops[1].id);
                        const auto fpi = field_params.find(key);
                        if (fpi != field_params.end()) {
                            loaded.set(origin_param_bit(fpi->second));
                        }
                        const auto fit = field_loans.find(key);
                        if (fit != field_loans.end()) {
                            loaded.unite(origin_mask_for_loan(fit->second));
                        }
                    }
                    if (!loaded.empty()) {
                        value_origin_masks[inst.result_or_place] = loaded;
                    }
                }
                break;
            }
            case MIROpcode::MoveOut: {
                if (ops == nullptr || inst.operand_count < 1 ||
                    ops[0].kind() != MIROperandKind::Place ||
                    ops[0].id >= function.places.size() ||
                    !(contains_future_handle_type(
                          module, function.places[ops[0].id].type) ||
                      is_direct_borrow_view_type(
                          module, function.places[ops[0].id].type))) {
                    break;
                }
                if (const auto pl = place_loans.find(ops[0].id);
                    pl != place_loans.end() && pl->second < loans.size()) {
                    loans[pl->second].end = lin;
                }
                if (const auto pa = place_aliases.find(ops[0].id);
                    pa != place_aliases.end()) {
                    for (uint32_t alias : pa->second) {
                        if (alias < loans.size()) loans[alias].end = lin;
                    }
                }
                break;
            }
            case MIROpcode::Store: {
                if (ops == nullptr || inst.operand_count < 2) break;
                const MIROperand& value = ops[inst.operand_count - 1];
                use_value(value, lin, false);
                // Storing a local/frame reference through a parameter-rooted
                // place (`*slot = &mut local`) writes a stack reference into
                // caller storage; it dangles as soon as this frame returns.
                {
                    LoanTarget dest;
                    bool have_dest = false;
                    if (ops[0].kind() == MIROperandKind::Value) {
                        const auto at = address_targets.find(ops[0].id);
                        if (at != address_targets.end() && at->second.known) {
                            dest = at->second;
                            have_dest = true;
                        } else {
                            const auto vl = value_loans.find(ops[0].id);
                            if (vl != value_loans.end() && vl->second < loans.size() &&
                                loans[vl->second].target.known) {
                                dest = loans[vl->second].target;
                                have_dest = true;
                            }
                        }
                    } else if (ops[0].kind() == MIROperandKind::Place &&
                               ops[0].id < function.places.size()) {
                        const auto at = address_targets.find(ops[0].id);
                        if (at != address_targets.end() && at->second.known) {
                            dest = at->second;
                            have_dest = true;
                        } else {
                            const MIRPlaceDef& dp = function.places[ops[0].id];
                            if (dp.storage_class ==
                                static_cast<uint8_t>(MIRStorageClass::Parameter)) {
                                dest.root = ops[0].id;
                                dest.path = dp.move_path_id;
                                dest.param_index = dp.param_index;
                                dest.known = true;
                                have_dest = true;
                            }
                        }
                    }
                    if (have_dest && dest.known &&
                        dest.root < function.places.size()) {
                        const MIRPlaceDef& dp = function.places[dest.root];
                        if (dp.storage_class ==
                            static_cast<uint8_t>(MIRStorageClass::Parameter)) {
                            const bool through_value =
                                ops[0].kind() == MIROperandKind::Value;
                            TypeId vtype = MIR_INVALID_ID;
                            if (value.kind() == MIROperandKind::Value &&
                                value.id < function.values.size()) {
                                vtype = function.values[value.id].type;
                            } else if (value.kind() == MIROperandKind::Place &&
                                       value.id < function.places.size()) {
                                vtype = function.places[value.id].type;
                            }
                            const bool value_is_reference =
                                vtype != MIR_INVALID_ID &&
                                vtype < module.types.types.size() &&
                                module.types.types[vtype].kind ==
                                    MIRTypeKind::Reference;
                            if (through_value && value_is_reference &&
                                mask_has_local_origin(
                                    origin_mask_for_operand(value))) {
                                report(result.diagnostics, function, function_index,
                                       order, lin, "SAFE-LIFE-001",
                                       "storing a reference to a local into caller storage escapes its lifetime");
                            }
                        }
                    }
                }
                if (ops[0].kind() == MIROperandKind::Place) {
                    const MIROriginMask stored = origin_mask_for_operand(value);
                    if (!stored.empty()) {
                        place_origin_masks[ops[0].id].unite(stored);
                    }
                }
                // The coroutine frame pointer is spilled to its FramePtr place
                // in the prologue; remember the SSA value so field loads through
                // it resolve to the frame (S4.1).
                if (ops[0].kind() == MIROperandKind::Place &&
                    value.kind() == MIROperandKind::Value &&
                    ops[0].id < function.places.size() &&
                    function.places[ops[0].id].storage_class ==
                        static_cast<uint8_t>(MIRStorageClass::FramePtr)) {
                    LoanTarget t;
                    t.root = ops[0].id;
                    t.path = function.places[ops[0].id].move_path_id;
                    t.known = true;
                    address_targets[value.id] = t;
                }
                // A field store of a reference value records a field loan.
                if (inst.operand_count >= 3 &&
                    ops[0].kind() == MIROperandKind::Place &&
                    ops[1].kind() == MIROperandKind::Constant) {
                    const uint64_t key = field_key(ops[0].id, ops[1].id);
                    if (value.kind() == MIROperandKind::Place &&
                        value.id < function.places.size()) {
                        field_place_sources[key] = value.id;
                    } else {
                        field_place_sources.erase(key);
                    }
                    uint32_t loan = MIR_INVALID_ID;
                    uint32_t param = MIR_INVALID_ID;
                    if (value.kind() == MIROperandKind::Value) {
                        const auto vit = value_loans.find(value.id);
                        if (vit != value_loans.end()) loan = vit->second;
                        const auto vp = value_params.find(value.id);
                        if (vp != value_params.end()) param = vp->second;
                        if (loan == MIR_INVALID_ID) {
                            // A reference loaded from a parameter/global has an
                            // address target, not a pre-existing value loan.
                            // Materialize the caller-owned loan now so storing
                            // it into an aggregate field is tracked.
                            const auto at = address_targets.find(value.id);
                            if (at != address_targets.end() && at->second.known) {
                                Loan source;
                                source.target = at->second;
                                source.start = lin;
                                source.end = lin;
                                source.escaped = true;
                                loan = static_cast<uint32_t>(loans.size());
                                loans.push_back(std::move(source));
                                if (param == MIR_INVALID_ID) {
                                    param = at->second.param_index;
                                }
                            }
                        }
                    } else if (value.kind() == MIROperandKind::Place) {
                        const auto vit = place_loans.find(value.id);
                        if (vit != place_loans.end()) loan = vit->second;
                        const auto pp = place_params.find(value.id);
                        if (pp != place_params.end()) param = pp->second;
                        if (loan == MIR_INVALID_ID &&
                            value.id < function.places.size()) {
                            TypeId vt = MIR_INVALID_ID;
                            uint32_t lifted = MIR_INVALID_ID;
                            uint32_t lifted_p = MIR_INVALID_ID;
                            if (lift_place_view_loan(value.id, vt, lifted,
                                                     lifted_p)) {
                                loan = lifted;
                                if (param == MIR_INVALID_ID) param = lifted_p;
                            }
                        }
                        if (loan == MIR_INVALID_ID && value.id < function.places.size()) {
                            const MIRPlaceDef& vp = function.places[value.id];
                            if ((vp.storage_class ==
                                     static_cast<uint8_t>(MIRStorageClass::Parameter) ||
                                 vp.storage_class ==
                                     static_cast<uint8_t>(MIRStorageClass::Global)) &&
                                vp.type < module.types.types.size() &&
                                (module.types.types[vp.type].kind ==
                                     MIRTypeKind::Reference ||
                                 module.types.types[vp.type].kind ==
                                     MIRTypeKind::Pointer)) {
                                Loan source;
                                source.target.root = value.id;
                                source.target.path = vp.move_path_id;
                                source.target.param_index = vp.param_index;
                                source.target.known = true;
                                source.start = lin;
                                source.end = lin;
                                source.escaped = true;
                                loan = static_cast<uint32_t>(loans.size());
                                loans.push_back(std::move(source));
                                if (param == MIR_INVALID_ID) param = vp.param_index;
                            }
                        }
                    }
                    if (loan != MIR_INVALID_ID) {
                        field_loans[key] = loan;
                        // A fat pointer / boxed-dyn aggregate stores its source
                        // in a raw field. Lift that field loan to the whole
                        // view place so a load of the view value (and a
                        // by-value call such as `box(view)`) carries it.
                        if (ops[0].id < function.places.size()) {
                            const TypeId dest_type =
                                function.places[ops[0].id].type;
                            const std::string_view dname =
                                module.types.name_view(dest_type);
                            const bool fat_pointer =
                                dname == "__chemical_fat_pointer__";
                            const std::string_view field_name =
                                constant_string_view(module, ops[1].id);
                            // Only a field that itself carries a borrowed view
                            // (direct view, aggregate, array, or variant
                            // payload) lifts its loan to the aggregate place.
                            bool field_is_view =
                                is_borrow_view_type(module, dest_type) ||
                                is_future_handle_type(module, dest_type);
                            const bool flagged_place =
                                dest_type != MIR_INVALID_ID &&
                                dest_type < module.types.types.size() &&
                                module.types.types[dest_type]
                                        .contains_borrow_view &&
                                is_borrow_view_type(module, dest_type);
                            const bool lift_field_to_place =
                                is_direct_borrow_view_type(module, dest_type) ||
                                is_future_handle_type(module, dest_type) ||
                                (dest_type != MIR_INVALID_ID &&
                                 dest_type < module.types.types.size() &&
                                 module.types.types[dest_type].kind ==
                                     MIRTypeKind::Variant) ||
                                flagged_place;
                            // Only the data word of a fat pointer carries the
                            // referent loan. The vtable word is a global
                            // address and must not overwrite it.
                            if (field_is_view && lift_field_to_place &&
                                (!fat_pointer || field_name == "first")) {
                                const auto prev = place_loans.find(ops[0].id);
                                if (prev != place_loans.end() &&
                                    prev->second != loan) {
                                    auto& aliases = place_aliases[ops[0].id];
                                    if (std::find(aliases.begin(), aliases.end(),
                                                  prev->second) == aliases.end()) {
                                        aliases.push_back(prev->second);
                                    }
                                    if (std::find(aliases.begin(), aliases.end(),
                                                  loan) == aliases.end()) {
                                        aliases.push_back(loan);
                                    }
                                }
                                if (value.kind() == MIROperandKind::Place) {
                                    std::vector<uint32_t> src_aliases;
                                    merge_source_aliases(value.id,
                                                         src_aliases);
                                    for (uint32_t a : src_aliases) {
                                        if (a >= loans.size() || a == loan) {
                                            continue;
                                        }
                                        auto& aliases =
                                            place_aliases[ops[0].id];
                                        if (std::find(aliases.begin(),
                                                      aliases.end(), a) ==
                                            aliases.end()) {
                                            aliases.push_back(a);
                                        }
                                    }
                                }
                                place_loans[ops[0].id] = loan;
                                loans[loan].end = lin;
                                // A view of a local is still live at the
                                // local's StorageDead; do not let the
                                // materialized field loan inherit the
                                // "interprocedural escape" exemption. A later
                                // unknown call can set it again.
                                if (loan < loans.size() &&
                                    loans[loan].target.known &&
                                    loans[loan].target.root <
                                        function.places.size()) {
                                    const auto sc = static_cast<MIRStorageClass>(
                                        function.places[loans[loan].target.root]
                                            .storage_class);
                                    if (sc == MIRStorageClass::Local ||
                                        sc == MIRStorageClass::Temporary ||
                                        sc == MIRStorageClass::FrameField ||
                                        sc == MIRStorageClass::FramePtr) {
                                        loans[loan].escaped = false;
                                    }
                                }
                                if (param != MIR_INVALID_ID) {
                                    place_params[ops[0].id] = param;
                                }
                            }
                        }
                    } else {
                        field_loans.erase(key);
                    }
                    if (param != MIR_INVALID_ID) {
                        field_params[key] = param;
                    } else {
                        field_params.erase(key);
                    }
                }
                // A fixed-array element store: `<place>[const] = value`. The
                // element is a real projection, so record its source place and
                // reference loan separately from field stores.
                if (inst.operand_count >= 3 &&
                    ops[0].kind() == MIROperandKind::Place &&
                    ops[1].kind() == MIROperandKind::Value) {
                    uint64_t index = 0;
                    if (constant_index(module, ops[1].id, function, index) &&
                        index <= 0xFFFFFFFFull) {
                        const uint64_t key =
                            element_key(ops[0].id, static_cast<uint32_t>(index));
                        if (value.kind() == MIROperandKind::Place &&
                            value.id < function.places.size()) {
                            element_place_sources[key] = value.id;
                        } else {
                            element_place_sources.erase(key);
                        }
                        uint32_t loan = MIR_INVALID_ID;
                        uint32_t param = MIR_INVALID_ID;
                        if (value.kind() == MIROperandKind::Value) {
                            const auto vit = value_loans.find(value.id);
                            if (vit != value_loans.end()) loan = vit->second;
                            const auto vp = value_params.find(value.id);
                            if (vp != value_params.end()) param = vp->second;
                            if (loan == MIR_INVALID_ID) {
                                const auto at = address_targets.find(value.id);
                                if (at != address_targets.end() && at->second.known) {
                                    Loan source;
                                    source.target = at->second;
                                    source.start = lin;
                                    source.end = lin;
                                    source.escaped = true;
                                    loan = static_cast<uint32_t>(loans.size());
                                    loans.push_back(std::move(source));
                                    if (param == MIR_INVALID_ID) {
                                        param = at->second.param_index;
                                    }
                                }
                            }
                        } else if (value.kind() == MIROperandKind::Place) {
                            const auto vit = place_loans.find(value.id);
                            if (vit != place_loans.end()) loan = vit->second;
                            const auto pp = place_params.find(value.id);
                            if (pp != place_params.end()) param = pp->second;
                            if (loan == MIR_INVALID_ID &&
                                value.id < function.places.size()) {
                                TypeId vt = MIR_INVALID_ID;
                                uint32_t lifted = MIR_INVALID_ID;
                                uint32_t lifted_p = MIR_INVALID_ID;
                                if (lift_place_view_loan(value.id, vt, lifted,
                                                         lifted_p)) {
                                    loan = lifted;
                                    if (param == MIR_INVALID_ID) {
                                        param = lifted_p;
                                    }
                                }
                            }
                        }
                        if (loan != MIR_INVALID_ID) {
                            element_loans[key] = loan;
                            if (param != MIR_INVALID_ID) {
                                element_params[key] = param;
                            } else {
                                element_params.erase(key);
                            }
                            bool element_is_view = false;
                            if (ops[0].id < function.places.size()) {
                                const TypeId at =
                                    function.places[ops[0].id].type;
                                if (at < module.types.types.size() &&
                                    module.types.types[at].kind ==
                                        MIRTypeKind::Array &&
                                    is_borrow_view_type(module, at)) {
                                    element_is_view = true;
                                }
                            }
                            if (element_is_view) {
                                const auto prev =
                                    place_loans.find(ops[0].id);
                                if (prev != place_loans.end() &&
                                    prev->second != loan) {
                                    auto& aliases = place_aliases[ops[0].id];
                                    if (std::find(aliases.begin(), aliases.end(),
                                                  prev->second) == aliases.end()) {
                                        aliases.push_back(prev->second);
                                    }
                                    if (std::find(aliases.begin(), aliases.end(),
                                                  loan) == aliases.end()) {
                                        aliases.push_back(loan);
                                    }
                                }
                                if (value.kind() == MIROperandKind::Place) {
                                    std::vector<uint32_t> src_aliases;
                                    merge_source_aliases(value.id,
                                                         src_aliases);
                                    for (uint32_t a : src_aliases) {
                                        if (a >= loans.size() || a == loan) {
                                            continue;
                                        }
                                        auto& aliases =
                                            place_aliases[ops[0].id];
                                        if (std::find(aliases.begin(),
                                                      aliases.end(), a) ==
                                            aliases.end()) {
                                            aliases.push_back(a);
                                        }
                                    }
                                }
                                place_loans[ops[0].id] = loan;
                                loans[loan].end = lin;
                                if (loan < loans.size() &&
                                    loans[loan].target.known &&
                                    loans[loan].target.root <
                                        function.places.size()) {
                                    const auto sc = static_cast<MIRStorageClass>(
                                        function.places[loans[loan].target.root]
                                            .storage_class);
                                    if (sc == MIRStorageClass::Local ||
                                        sc == MIRStorageClass::Temporary ||
                                        sc == MIRStorageClass::FrameField ||
                                        sc == MIRStorageClass::FramePtr) {
                                        loans[loan].escaped = false;
                                    }
                                }
                                if (param != MIR_INVALID_ID) {
                                    place_params[ops[0].id] = param;
                                }
                            }
                        } else {
                            element_loans.erase(key);
                            element_params.erase(key);
                        }
                    }
                }
                // Whole-place store of a reference value: the place now holds it.
                if (inst.operand_count == 2 && ops[0].kind() == MIROperandKind::Place) {
                    // A place source is a move: carry references stored in its
                    // fields to the destination.
                    if (ops[1].kind() == MIROperandKind::Place) {
                        // A whole-place source is a move: carry the reference
                        // loan/parameter facts to the destination.
                        {
                            const auto lit = place_loans.find(ops[1].id);
                            if (lit != place_loans.end()) {
                                place_loans[ops[0].id] = lit->second;
                                loans[lit->second].end = lin;
                                place_loans.erase(ops[1].id);
                            } else if (!preserves_reference_parameter_loan(ops[0].id)) {
                                place_loans.erase(ops[0].id);
                            }
                            const auto pit = place_params.find(ops[1].id);
                            if (pit != place_params.end()) {
                                place_params[ops[0].id] = pit->second;
                                place_params.erase(ops[1].id);
                            } else if (!preserves_reference_parameter_loan(ops[0].id)) {
                                place_params.erase(ops[0].id);
                            }
                            const auto pal = place_aliases.find(ops[1].id);
                            if (pal != place_aliases.end()) {
                                place_aliases[ops[0].id] = pal->second;
                                place_aliases.erase(ops[1].id);
                            } else {
                                place_aliases.erase(ops[0].id);
                            }
                        }
                        std::vector<std::pair<uint64_t, uint32_t>> moved;
                        std::vector<std::pair<uint64_t, uint32_t>> moved_params;
                        std::vector<std::pair<uint64_t, PlaceId>> moved_sources;
                        for (const auto& fl : field_loans) {
                            if (static_cast<PlaceId>(fl.first >> 32) != ops[1].id) continue;
                            const ConstantId field =
                                static_cast<ConstantId>(fl.first & 0xFFFFFFFFu);
                            moved.emplace_back(field_key(ops[0].id, field), fl.second);
                        }
                        for (const auto& fp : field_params) {
                            if (static_cast<PlaceId>(fp.first >> 32) != ops[1].id) continue;
                            const ConstantId field =
                                static_cast<ConstantId>(fp.first & 0xFFFFFFFFu);
                            moved_params.emplace_back(field_key(ops[0].id, field), fp.second);
                        }
                        for (const auto& fs : field_place_sources) {
                            if (static_cast<PlaceId>(fs.first >> 32) != ops[1].id) continue;
                            const ConstantId field =
                                static_cast<ConstantId>(fs.first & 0xFFFFFFFFu);
                            moved_sources.emplace_back(field_key(ops[0].id, field), fs.second);
                        }
                        for (auto it2 = field_loans.begin(); it2 != field_loans.end();) {
                            if (static_cast<PlaceId>(it2->first >> 32) == ops[0].id) {
                                it2 = field_loans.erase(it2);
                            } else {
                                ++it2;
                            }
                        }
                        for (auto it2 = field_params.begin(); it2 != field_params.end();) {
                            if (static_cast<PlaceId>(it2->first >> 32) == ops[0].id) {
                                it2 = field_params.erase(it2);
                            } else {
                                ++it2;
                            }
                        }
                        for (auto it2 = field_place_sources.begin(); it2 != field_place_sources.end();) {
                            if (static_cast<PlaceId>(it2->first >> 32) == ops[0].id) {
                                it2 = field_place_sources.erase(it2);
                            } else {
                                ++it2;
                            }
                        }
                        for (const auto& m : moved) {
                            field_loans[m.first] = m.second;
                            loans[m.second].end = lin;
                        }
                        for (const auto& m : moved_params) {
                            field_params[m.first] = m.second;
                        }
                        for (const auto& m : moved_sources) {
                            field_place_sources[m.first] = m.second;
                        }
                        for (auto it2 = field_loans.begin(); it2 != field_loans.end();) {
                            if (static_cast<PlaceId>(it2->first >> 32) == ops[1].id) {
                                it2 = field_loans.erase(it2);
                            } else {
                                ++it2;
                            }
                        }
                        for (auto it2 = field_params.begin(); it2 != field_params.end();) {
                            if (static_cast<PlaceId>(it2->first >> 32) == ops[1].id) {
                                it2 = field_params.erase(it2);
                            } else {
                                ++it2;
                            }
                        }
                        for (auto it2 = field_place_sources.begin(); it2 != field_place_sources.end();) {
                            if (static_cast<PlaceId>(it2->first >> 32) == ops[1].id) {
                                it2 = field_place_sources.erase(it2);
                            } else {
                                ++it2;
                            }
                        }
                        // Fixed arrays carry their element reference facts
                        // through a whole-place move exactly like fields.
                        std::vector<std::pair<uint64_t, uint32_t>> moved_elements;
                        std::vector<std::pair<uint64_t, uint32_t>> moved_element_params;
                        std::vector<std::pair<uint64_t, PlaceId>> moved_element_sources;
                        for (const auto& el : element_loans) {
                            if (static_cast<PlaceId>(el.first >> 32) != ops[1].id) continue;
                            const uint32_t index =
                                static_cast<uint32_t>(el.first & 0xFFFFFFFFu);
                            moved_elements.emplace_back(
                                element_key(ops[0].id, index), el.second);
                        }
                        for (const auto& ep : element_params) {
                            if (static_cast<PlaceId>(ep.first >> 32) != ops[1].id) continue;
                            const uint32_t index =
                                static_cast<uint32_t>(ep.first & 0xFFFFFFFFu);
                            moved_element_params.emplace_back(
                                element_key(ops[0].id, index), ep.second);
                        }
                        for (const auto& es : element_place_sources) {
                            if (static_cast<PlaceId>(es.first >> 32) != ops[1].id) continue;
                            const uint32_t index =
                                static_cast<uint32_t>(es.first & 0xFFFFFFFFu);
                            moved_element_sources.emplace_back(
                                element_key(ops[0].id, index), es.second);
                        }
                        for (auto it2 = element_loans.begin(); it2 != element_loans.end();) {
                            if (static_cast<PlaceId>(it2->first >> 32) == ops[0].id) {
                                it2 = element_loans.erase(it2);
                            } else {
                                ++it2;
                            }
                        }
                        for (auto it2 = element_params.begin(); it2 != element_params.end();) {
                            if (static_cast<PlaceId>(it2->first >> 32) == ops[0].id) {
                                it2 = element_params.erase(it2);
                            } else {
                                ++it2;
                            }
                        }
                        for (auto it2 = element_place_sources.begin();
                             it2 != element_place_sources.end();) {
                            if (static_cast<PlaceId>(it2->first >> 32) == ops[0].id) {
                                it2 = element_place_sources.erase(it2);
                            } else {
                                ++it2;
                            }
                        }
                        for (const auto& m : moved_elements) {
                            element_loans[m.first] = m.second;
                            loans[m.second].end = lin;
                        }
                        for (const auto& m : moved_element_params) {
                            element_params[m.first] = m.second;
                        }
                        for (const auto& m : moved_element_sources) {
                            element_place_sources[m.first] = m.second;
                        }
                        for (auto it2 = element_loans.begin(); it2 != element_loans.end();) {
                            if (static_cast<PlaceId>(it2->first >> 32) == ops[1].id) {
                                it2 = element_loans.erase(it2);
                            } else {
                                ++it2;
                            }
                        }
                        for (auto it2 = element_params.begin(); it2 != element_params.end();) {
                            if (static_cast<PlaceId>(it2->first >> 32) == ops[1].id) {
                                it2 = element_params.erase(it2);
                            } else {
                                ++it2;
                            }
                        }
                        for (auto it2 = element_place_sources.begin();
                             it2 != element_place_sources.end();) {
                            if (static_cast<PlaceId>(it2->first >> 32) == ops[1].id) {
                                it2 = element_place_sources.erase(it2);
                            } else {
                                ++it2;
                            }
                        }
                        if (place_loans.find(ops[0].id) == place_loans.end()) {
                            TypeId dt = MIR_INVALID_ID;
                            uint32_t fl = MIR_INVALID_ID;
                            uint32_t fp = MIR_INVALID_ID;
                            if (lift_place_view_loan(ops[0].id, dt, fl, fp)) {
                                place_loans[ops[0].id] = fl;
                                loans[fl].end = lin;
                                if (fp != MIR_INVALID_ID) {
                                    place_params[ops[0].id] = fp;
                                }
                            }
                        }
                    }
                    if (value.kind() == MIROperandKind::Value) {
                        const bool conditional =
                            conditional_places.count(ops[0].id) != 0;
                        const auto vp = value_params.find(value.id);
                        if (vp != value_params.end()) {
                            if (!conditional ||
                                place_params.find(ops[0].id) == place_params.end()) {
                                place_params[ops[0].id] = vp->second;
                            }
                        } else if (!conditional) {
                            place_params.erase(ops[0].id);
                        }
                        const auto it = value_loans.find(value.id);
                        const auto va = value_aliases.find(value.id);
                        if (conditional) {
                            std::vector<uint32_t> merged;
                            auto add_loan = [&](uint32_t loan) {
                                if (loan >= loans.size()) return;
                                if (std::find(merged.begin(), merged.end(), loan) ==
                                    merged.end()) {
                                    merged.push_back(loan);
                                }
                            };
                            const auto prev = place_loans.find(ops[0].id);
                            if (prev != place_loans.end()) add_loan(prev->second);
                            const auto prev_alias =
                                place_aliases.find(ops[0].id);
                            if (prev_alias != place_aliases.end()) {
                                for (uint32_t l : prev_alias->second) add_loan(l);
                            }
                            if (it != value_loans.end()) add_loan(it->second);
                            if (va != value_aliases.end()) {
                                for (uint32_t l : va->second) add_loan(l);
                            }
                            if (!merged.empty()) {
                                place_loans[ops[0].id] =
                                    it != value_loans.end() ? it->second
                                                            : merged.front();
                                place_aliases[ops[0].id] = merged;
                            }
                            break;
                        }
                        if (va != value_aliases.end()) {
                            place_aliases[ops[0].id] = va->second;
                        } else {
                            place_aliases.erase(ops[0].id);
                        }
                        if (it != value_loans.end()) {
                            place_loans[ops[0].id] = it->second;
                            break;
                        }
                        if (ops[0].id < function.places.size()) {
                            const TypeId pt = function.places[ops[0].id].type;
                            if (pt < module.types.types.size()) {
                                const MIRTypeRecord& rec = module.types.types[pt];
                                if (rec.kind == MIRTypeKind::Reference ||
                                    rec.kind == MIRTypeKind::Pointer) {
                                    place_loans.erase(ops[0].id);
                                }
                            }
                        }
                    }
                }
                break;
            }
            case MIROpcode::MoveInit:
            case MIROpcode::CopyInit: {
                if (ops == nullptr || inst.operand_count < 2) break;
                if (ops[0].kind() != MIROperandKind::Place ||
                    ops[1].kind() != MIROperandKind::Place) {
                    break;
                }
                const bool copying =
                    inst.opcode() == MIROpcode::CopyInit ||
                    (ops[1].id < function.places.size() &&
                     mir_type_is_copy(module.types, function.places[ops[1].id].type));
                {
                    const MIROriginMask moved_origin =
                        origin_mask_for_operand(ops[1]);
                    if (!moved_origin.empty()) {
                        place_origin_masks[ops[0].id].unite(moved_origin);
                    }
                }
                {
                    const auto pp = place_params.find(ops[1].id);
                    if (pp != place_params.end()) {
                        place_params[ops[0].id] = pp->second;
                        if (!copying) {
                            place_params.erase(ops[1].id);
                        }
                    } else if (!preserves_reference_parameter_loan(ops[0].id)) {
                        place_params.erase(ops[0].id);
                    }
                    const auto pa = place_aliases.find(ops[1].id);
                    if (pa != place_aliases.end()) {
                        place_aliases[ops[0].id] = pa->second;
                        if (!copying) {
                            place_aliases.erase(ops[1].id);
                        }
                    } else {
                        place_aliases.erase(ops[0].id);
                    }
                }
                const auto it = place_loans.find(ops[1].id);
                if (it != place_loans.end()) {
                    place_loans[ops[0].id] = it->second;
                    // A copy keeps the source loan live; a move transfers it.
                    if (!copying) {
                        loans[it->second].end = lin;
                        place_loans.erase(ops[1].id);
                    }
                }
                // Transfer references stored in fields of the moved/copied value.
                {
                    std::vector<std::pair<uint64_t, uint32_t>> moved;
                    std::vector<std::pair<uint64_t, uint32_t>> moved_params;
                    for (const auto& fl : field_loans) {
                        const PlaceId base = static_cast<PlaceId>(fl.first >> 32);
                        if (base != ops[1].id) continue;
                        const ConstantId field = static_cast<ConstantId>(fl.first & 0xFFFFFFFFu);
                        moved.emplace_back(field_key(ops[0].id, field), fl.second);
                    }
                    for (const auto& fp : field_params) {
                        const PlaceId base = static_cast<PlaceId>(fp.first >> 32);
                        if (base != ops[1].id) continue;
                        const ConstantId field = static_cast<ConstantId>(fp.first & 0xFFFFFFFFu);
                        moved_params.emplace_back(field_key(ops[0].id, field), fp.second);
                    }
                    // The destination is overwritten (or freshly constructed):
                    // drop its previous field facts instead of merging them.
                    for (auto it2 = field_loans.begin(); it2 != field_loans.end();) {
                        if (static_cast<PlaceId>(it2->first >> 32) == ops[0].id) {
                            it2 = field_loans.erase(it2);
                        } else {
                            ++it2;
                        }
                    }
                    for (auto it2 = field_params.begin(); it2 != field_params.end();) {
                        if (static_cast<PlaceId>(it2->first >> 32) == ops[0].id) {
                            it2 = field_params.erase(it2);
                        } else {
                            ++it2;
                        }
                    }
                    for (const auto& m : moved) {
                        field_loans[m.first] = m.second;
                        if (!copying) loans[m.second].end = lin;
                    }
                    for (const auto& m : moved_params) {
                        field_params[m.first] = m.second;
                    }
                    if (!copying) {
                        for (auto it2 = field_loans.begin(); it2 != field_loans.end();) {
                            if (static_cast<PlaceId>(it2->first >> 32) == ops[1].id) {
                                it2 = field_loans.erase(it2);
                            } else {
                                ++it2;
                            }
                        }
                        for (auto it2 = field_params.begin(); it2 != field_params.end();) {
                            if (static_cast<PlaceId>(it2->first >> 32) == ops[1].id) {
                                it2 = field_params.erase(it2);
                            } else {
                                ++it2;
                            }
                        }
                    }
                }
                // Transfer reference/view element facts of fixed arrays too.
                {
                    std::vector<std::pair<uint64_t, uint32_t>> moved;
                    std::vector<std::pair<uint64_t, uint32_t>> moved_params;
                    for (const auto& el : element_loans) {
                        if (static_cast<PlaceId>(el.first >> 32) != ops[1].id) continue;
                        const uint32_t index =
                            static_cast<uint32_t>(el.first & 0xFFFFFFFFu);
                        moved.emplace_back(element_key(ops[0].id, index), el.second);
                    }
                    for (const auto& ep : element_params) {
                        if (static_cast<PlaceId>(ep.first >> 32) != ops[1].id) continue;
                        const uint32_t index =
                            static_cast<uint32_t>(ep.first & 0xFFFFFFFFu);
                        moved_params.emplace_back(
                            element_key(ops[0].id, index), ep.second);
                    }
                    for (auto it2 = element_loans.begin(); it2 != element_loans.end();) {
                        if (static_cast<PlaceId>(it2->first >> 32) == ops[0].id) {
                            it2 = element_loans.erase(it2);
                        } else {
                            ++it2;
                        }
                    }
                    for (auto it2 = element_params.begin(); it2 != element_params.end();) {
                        if (static_cast<PlaceId>(it2->first >> 32) == ops[0].id) {
                            it2 = element_params.erase(it2);
                        } else {
                            ++it2;
                        }
                    }
                    for (const auto& m : moved) {
                        element_loans[m.first] = m.second;
                        if (!copying) loans[m.second].end = lin;
                    }
                    for (const auto& m : moved_params) {
                        element_params[m.first] = m.second;
                    }
                    if (!copying) {
                        for (auto it2 = element_loans.begin(); it2 != element_loans.end();) {
                            if (static_cast<PlaceId>(it2->first >> 32) == ops[1].id) {
                                it2 = element_loans.erase(it2);
                            } else {
                                ++it2;
                            }
                        }
                        for (auto it2 = element_params.begin(); it2 != element_params.end();) {
                            if (static_cast<PlaceId>(it2->first >> 32) == ops[1].id) {
                                it2 = element_params.erase(it2);
                            } else {
                                ++it2;
                            }
                        }
                    }
                }
                if (place_loans.find(ops[0].id) == place_loans.end()) {
                    TypeId dt = MIR_INVALID_ID;
                    uint32_t fl = MIR_INVALID_ID;
                    uint32_t fp = MIR_INVALID_ID;
                    if (lift_place_view_loan(ops[0].id, dt, fl, fp)) {
                        place_loans[ops[0].id] = fl;
                        if (!copying) loans[fl].end = lin;
                        if (fp != MIR_INVALID_ID) {
                            place_params[ops[0].id] = fp;
                        }
                    }
                }
                break;
            }
            case MIROpcode::Assign: {
                if (ops == nullptr || inst.operand_count < 2) break;
                use_value(ops[1], lin, false);
                if (ops[0].kind() == MIROperandKind::Place &&
                    ops[1].kind() == MIROperandKind::Value) {
                    const auto it = value_loans.find(ops[1].id);
                    if (it != value_loans.end()) place_loans[ops[0].id] = it->second;
                    const auto va = value_aliases.find(ops[1].id);
                    if (va != value_aliases.end()) {
                        place_aliases[ops[0].id] = va->second;
                    } else {
                        place_aliases.erase(ops[0].id);
                    }
                }
                if (ops[0].kind() == MIROperandKind::Place) {
                    const MIROriginMask assigned = origin_mask_for_operand(ops[1]);
                    if (!assigned.empty()) {
                        place_origin_masks[ops[0].id].unite(assigned);
                    }
                }
                break;
            }
            case MIROpcode::Copy: {
                if (ops == nullptr || inst.operand_count == 0) break;
                use_value(ops[0], lin, false);
                if (ops[0].kind() == MIROperandKind::Value &&
                    inst.result_or_place != MIR_INVALID_ID) {
                    const auto vp = value_params.find(ops[0].id);
                    if (vp != value_params.end()) {
                        value_params[inst.result_or_place] = vp->second;
                    }
                }
                if (ops[0].kind() == MIROperandKind::Place &&
                    inst.result_or_place != MIR_INVALID_ID) {
                    const auto it = place_loans.find(ops[0].id);
                    if (it != place_loans.end()) {
                        value_loans[inst.result_or_place] = it->second;
                        loans[it->second].end = lin;
                    }
                    const auto pa = place_aliases.find(ops[0].id);
                    if (pa != place_aliases.end()) {
                        value_aliases[inst.result_or_place] = pa->second;
                    }
                }
                if (ops[0].kind() == MIROperandKind::Value &&
                    inst.result_or_place != MIR_INVALID_ID) {
                    const auto va = value_aliases.find(ops[0].id);
                    if (va != value_aliases.end()) {
                        value_aliases[inst.result_or_place] = va->second;
                    }
                }
                if (inst.result_or_place != MIR_INVALID_ID) {
                    const MIROriginMask copied = origin_mask_for_operand(ops[0]);
                    if (!copied.empty()) {
                        value_origin_masks[inst.result_or_place].unite(copied);
                    }
                }
                break;
            }
            case MIROpcode::Cast: {
                if (ops == nullptr || inst.operand_count == 0) break;
                use_value(ops[0], lin, false);
                if (ops[0].kind() == MIROperandKind::Value &&
                    inst.result_or_place != MIR_INVALID_ID) {
                    const auto at = address_targets.find(ops[0].id);
                    if (at != address_targets.end()) {
                        address_targets[inst.result_or_place] = at->second;
                    }
                    const auto it = value_loans.find(ops[0].id);
                    if (it != value_loans.end()) {
                        value_loans[inst.result_or_place] = it->second;
                    }
                    const auto vp = value_params.find(ops[0].id);
                    if (vp != value_params.end()) {
                        value_params[inst.result_or_place] = vp->second;
                    }
                    const auto va = value_aliases.find(ops[0].id);
                    if (va != value_aliases.end()) {
                        value_aliases[inst.result_or_place] = va->second;
                    }
                    const MIROriginMask cast_origin =
                        origin_mask_for_operand(ops[0]);
                    if (!cast_origin.empty()) {
                        value_origin_masks[inst.result_or_place].unite(cast_origin);
                    }
                }
                break;
            }
            case MIROpcode::Init: {
                if (ops == nullptr || inst.operand_count < 2) break;
                if (ops[0].kind() != MIROperandKind::Place ||
                    ops[1].kind() != MIROperandKind::Symbol ||
                    ops[0].id >= function.places.size()) {
                    break;
                }
                const TypeId dest_type = function.places[ops[0].id].type;
                {
                    MIROriginMask init_origin;
                    for (uint16_t i = 2; i < inst.operand_count; ++i) {
                        init_origin.unite(origin_mask_for_operand(ops[i]));
                    }
                    if (!init_origin.empty()) {
                        place_origin_masks[ops[0].id].unite(init_origin);
                    }
                }
                if (!is_borrow_view_type(module, dest_type)) break;
                uint32_t view_loan = MIR_INVALID_ID;
                uint32_t view_source = MIR_INVALID_ID;
                std::vector<uint32_t> init_aliases;
                for (uint16_t i = 2; i < inst.operand_count; ++i) {
                    TypeId ot = MIR_INVALID_ID;
                    uint32_t ol = MIR_INVALID_ID;
                    uint32_t op = MIR_INVALID_ID;
                    if (!operand_view_loan(ops[i], ot, ol, op)) continue;
                    if (ol >= loans.size()) continue;
                    if (std::find(init_aliases.begin(), init_aliases.end(),
                                  ol) == init_aliases.end()) {
                        init_aliases.push_back(ol);
                    }
                    if (view_loan == MIR_INVALID_ID) {
                        view_loan = ol;
                        if (op != MIR_INVALID_ID) view_source = op;
                        else view_source = loans[ol].target.param_index;
                    }
                }
                if (view_loan == MIR_INVALID_ID) {
                    for (uint16_t i = 2; i < inst.operand_count; ++i) {
                        if (ops[i].kind() != MIROperandKind::Value) continue;
                        const auto at = address_targets.find(ops[i].id);
                        if (at != address_targets.end() && at->second.known) {
                            Loan source;
                            source.target = at->second;
                            source.start = lin;
                            source.end = lin;
                            view_loan = static_cast<uint32_t>(loans.size());
                            view_source = at->second.param_index;
                            loans.push_back(std::move(source));
                            loan_defines_inst[ref.inst] = view_loan;
                            break;
                        }
                        uint32_t source_loan = MIR_INVALID_ID;
                        uint32_t source_param = MIR_INVALID_ID;
                        if (pointer_value_source(ops[i].id, source_loan, source_param)) {
                            view_loan = source_loan;
                            view_source = source_param;
                            break;
                        }
                    }
                }
                if (view_loan != MIR_INVALID_ID) {
                    place_loans[ops[0].id] = view_loan;
                    loans[view_loan].end = lin;
                    if (!init_aliases.empty()) {
                        place_aliases[ops[0].id] = init_aliases;
                    }
                    if (view_source != MIR_INVALID_ID) {
                        place_params[ops[0].id] = view_source;
                    }
                }
                break;
            }
            case MIROpcode::Select: {
                if (ops == nullptr || inst.operand_count < 3) break;
                use_value(ops[0], lin, false);
                use_value(ops[1], lin, false);
                use_value(ops[2], lin, false);
                if (inst.result_or_place == MIR_INVALID_ID) break;
                std::vector<uint32_t> merged;
                auto add_loan = [&](uint32_t loan) {
                    if (loan >= loans.size()) return;
                    if (std::find(merged.begin(), merged.end(), loan) ==
                        merged.end()) {
                        merged.push_back(loan);
                    }
                };
                for (uint16_t i = 1; i <= 2; ++i) {
                    if (ops[i].kind() != MIROperandKind::Value) continue;
                    const auto vl = value_loans.find(ops[i].id);
                    if (vl != value_loans.end()) add_loan(vl->second);
                    const auto va = value_aliases.find(ops[i].id);
                    if (va != value_aliases.end()) {
                        for (uint32_t l : va->second) add_loan(l);
                    }
                }
                if (!merged.empty()) {
                    value_loans[inst.result_or_place] = merged.front();
                    if (merged.size() > 1) {
                        value_aliases[inst.result_or_place] = merged;
                    } else {
                        value_aliases.erase(inst.result_or_place);
                    }
                }
                uint32_t sel_param = MIR_INVALID_ID;
                bool param_conflict = false;
                for (uint16_t i = 1; i <= 2; ++i) {
                    if (ops[i].kind() != MIROperandKind::Value) continue;
                    const auto vp = value_params.find(ops[i].id);
                    if (vp == value_params.end()) continue;
                    if (sel_param == MIR_INVALID_ID) {
                        sel_param = vp->second;
                    } else if (sel_param != vp->second) {
                        param_conflict = true;
                    }
                }
                if (sel_param != MIR_INVALID_ID && !param_conflict) {
                    value_params[inst.result_or_place] = sel_param;
                }
                MIROriginMask sel_origin;
                sel_origin.unite(origin_mask_for_operand(ops[1]));
                sel_origin.unite(origin_mask_for_operand(ops[2]));
                if (!sel_origin.empty()) {
                    value_origin_masks[inst.result_or_place].unite(sel_origin);
                }
                break;
            }
            case MIROpcode::Call:
            case MIROpcode::CallIndirect: {
                if (ops == nullptr) break;
                bool has_callsite_sig = false;
                MIRRegionSignature callsite_sig;
                if (inst.opcode() == MIROpcode::CallIndirect) {
                    const uint32_t sid =
                        function.call_region_signature_at(ref.inst);
                    if (sid != MIR_INVALID_ID &&
                        module.region_signature_at(sid, callsite_sig)) {
                        has_callsite_sig = true;
                    }
                }
                // Start at operand 1; operand 1 may be the sret result place.
                // Distinguish ValueId (scalar return) from PlaceId (sret return):
                // the two id spaces overlap numerically.
                const bool sret_result =
                    ops[1].kind() == MIROperandKind::Place &&
                    inst.result_or_place != MIR_INVALID_ID &&
                    ops[1].id == inst.result_or_place;
                uint32_t first = sret_result ? 2 : 1;
                // Actual MIR result type of this call. Classification must use
                // the mapped result, not only the callee's declared function
                // type: indirect/extern/erased function types can omit the
                // reference spelling while the instruction result still has
                // MIRTypeKind::Reference.
                TypeId mapped_result_type = MIR_INVALID_ID;
                if (inst.result_or_place != MIR_INVALID_ID) {
                    if (sret_result && inst.result_or_place < function.places.size()) {
                        mapped_result_type = function.places[inst.result_or_place].type;
                    } else if (!sret_result &&
                               inst.result_or_place < function.values.size()) {
                        mapped_result_type = function.values[inst.result_or_place].type;
                    } else if (inst.result_or_place < function.places.size()) {
                        mapped_result_type = function.places[inst.result_or_place].type;
                    } else if (inst.result_or_place < function.values.size()) {
                        mapped_result_type = function.values[inst.result_or_place].type;
                    }
                }
                const bool future_result =
                    contains_future_handle_type(module, mapped_result_type);
                // A view or future handle passed/stored through a Place operand
                // keeps its source loan live through this call. Update the
                // forward last-use mark too: conflict filtering uses it to
                // suppress stale place-loan entries in acyclic functions.
                for (uint16_t i = 0; i < inst.operand_count; ++i) {
                    if (ops[i].kind() != MIROperandKind::Place ||
                        ops[i].id >= function.places.size()) {
                        continue;
                    }
                    const TypeId pt = function.places[ops[i].id].type;
                    if (!is_future_handle_type(module, pt) &&
                        !is_direct_borrow_view_type(module, pt)) {
                        continue;
                    }
                    if (const auto pl = place_loans.find(ops[i].id);
                        pl != place_loans.end() && pl->second < loans.size()) {
                        loans[pl->second].end = lin;
                    }
                    if (const auto pa = place_aliases.find(ops[i].id);
                        pa != place_aliases.end()) {
                        for (uint32_t alias : pa->second) {
                            if (alias < loans.size()) loans[alias].end = lin;
                        }
                    }
                }
                // S4.5: use the callee's signature. A known callee that does
                // not return a reference cannot retain it (its own checker
                // would reject an escape), so the loan ends at the call. A
                // reference-returning callee may return one of its reference
                // arguments; the result then carries that loan. Unknown
                // callees (indirect, extern, no body) keep the conservative
                // escape mark.
                bool known = false;
                bool callsite_hrtb = false;
                bool callsite_elided = false;
                bool returns_reference = false;
                bool returns_view = false;
                // An aggregate that *contains* a reference (`Option<&T>`,
                // `Result<&T, E>`, a struct with a reference field) returned
                // from a method carries the same receiver loan as a direct
                // `&T` result. Without this, `var r = v.get(0); v.push(..)`
                // left the shared loan unregistered and reading `*r` after the
                // reallocation was a use-after-free in safe code.
                bool returns_reference_aggregate = false;
                bool extern_like = false;
                if (inst.opcode() == MIROpcode::Call &&
                    ops[0].kind() == MIROperandKind::Symbol &&
                    ops[0].id < module.symbols.size()) {
                    const MIRSymbolRecord& rec = module.symbols.get(ops[0].id);
                    extern_like = !rec.has_body;
                    const TypeId ftype = rec.type;
                    if (!extern_like && ftype != MIR_INVALID_ID &&
                        ftype < module.types.types.size()) {
                        const MIRTypeRecord& fr = module.types.types[ftype];
                        if (fr.kind == MIRTypeKind::Function) {
                            known = true;
                            const TypeId ret = fr.element;
                            returns_reference =
                                (ret != MIR_INVALID_ID &&
                                 ret < module.types.types.size() &&
                                 module.types.types[ret].kind == MIRTypeKind::Reference) ||
                                (mapped_result_type != MIR_INVALID_ID &&
                                 mapped_result_type < module.types.types.size() &&
                                 module.types.types[mapped_result_type].kind ==
                                     MIRTypeKind::Reference);
                            // An sret aggregate return has a `void` function
                            // type; the view fact is on the result place/value.
                            const TypeId result_type =
                                mapped_result_type != MIR_INVALID_ID
                                    ? mapped_result_type
                                    : ret;
                            returns_view = is_borrow_view_type(module, result_type);
                            returns_reference_aggregate =
                                !returns_view && !returns_reference &&
                                is_aggregate_kind(module, result_type) &&
                                contains_reference(module, result_type);
                        }
                    }
                }
                if (has_callsite_sig) {
                    // The erased function-pointer type cannot carry lifetimes,
                    // but the lowering recorded the source function type's
                    // HRTB contract for this instruction. It is a callable
                    // contract, not a body: the region mapping below uses it to
                    // bind the result loan to the borrowed argument. Only a
                    // fully higher-ranked contract proves that the callee
                    // cannot retain a caller-lifetime borrow; a free lifetime
                    // contract is specialized to this call and must keep the
                    // conservative escape mark.
                    callsite_hrtb =
                        callsite_sig.lifetime_param_count != 0 &&
                        callsite_sig.hrtb_binders.size() ==
                            callsite_sig.lifetime_param_count;
                    // Elided function-pointer references have no named binder
                    // (the lowering now records their synthetic `elided`
                    // regions). They are universally quantified at each call
                    // just like an elided free function, so the call is a
                    // complete contract, not a retained free-lifetime alias.
                    callsite_elided =
                        callsite_sig.lifetime_param_count == 0 &&
                        (!callsite_sig.param_regions.empty() ||
                         callsite_sig.return_region != MIR_INVALID_ID);
                    known = callsite_hrtb || callsite_elided;
                    const TypeId result_type = mapped_result_type;
                    returns_reference =
                        result_type != MIR_INVALID_ID &&
                        result_type < module.types.types.size() &&
                        module.types.types[result_type].kind ==
                            MIRTypeKind::Reference;
                    returns_view = is_borrow_view_type(module, result_type);
                    returns_reference_aggregate =
                        !returns_view && !returns_reference &&
                        is_aggregate_kind(module, result_type) &&
                        contains_reference(module, result_type);
                }
                // Classify the result from the actual mapped MIR type for every
                // Call/CallIndirect, including unknown/extern/erased indirect
                // callees whose function type does not spell a reference.
                if (mapped_result_type != MIR_INVALID_ID &&
                    mapped_result_type < module.types.types.size()) {
                    if (!returns_reference &&
                        module.types.types[mapped_result_type].kind ==
                            MIRTypeKind::Reference) {
                        returns_reference = true;
                    }
                    if (!returns_view && !returns_reference &&
                        is_aggregate_kind(module, mapped_result_type) &&
                        contains_reference(module, mapped_result_type)) {
                        returns_reference_aggregate = true;
                    }
                }
                const bool result_may_borrow =
                    returns_reference || returns_view ||
                    returns_reference_aggregate || future_result;
                const bool callsite_contracted =
                    callsite_hrtb || callsite_elided;
                struct RefArg {
                    uint16_t op_index = 0;
                    uint32_t param_index = MIR_INVALID_ID;
                    uint32_t loan = MIR_INVALID_ID;
                    uint32_t source_param = MIR_INVALID_ID;
                    MIRRegionId region = MIR_INVALID_ID;
                    bool from_field = false;
                };
                std::vector<RefArg> ref_args;
                for (uint16_t i = first; i < inst.operand_count; ++i) {
                    uint32_t loan = MIR_INVALID_ID;
                    uint32_t source_param = MIR_INVALID_ID;
                    if (ops[i].kind() == MIROperandKind::Value) {
                        // `&global` / a function address is a static referent.
                        // Do not trust a pre-existing unknown-target value loan
                        // for it; materialize a known global-target loan.
                        bool global_addr = false;
                        if (ops[i].id < function.values.size()) {
                            const uint32_t def = function.values[ops[i].id].def_inst;
                            if (def < function.instructions.size()) {
                                const MIROpcode dop = function.instructions[def].opcode();
                                global_addr = dop == MIROpcode::GlobalAddr ||
                                              dop == MIROpcode::FunctionAddr;
                            }
                        }
                        if (global_addr && has_callsite_sig) {
                            Loan source;
                            source.target.root =
                                static_cast<PlaceId>(function.places.size());
                            source.target.known = true;
                            source.start = lin;
                            source.end = lin;
                            source.escaped = true;
                            loan = static_cast<uint32_t>(loans.size());
                            loans.push_back(std::move(source));
                        } else {
                            const auto at = address_targets.find(ops[i].id);
                            if (at != address_targets.end() && at->second.known &&
                                at->second.root >= function.places.size()) {
                                Loan source;
                                source.target = at->second;
                                source.start = lin;
                                source.end = lin;
                                source.escaped = true;
                                loan = static_cast<uint32_t>(loans.size());
                                loans.push_back(std::move(source));
                            } else {
                                const auto it = value_loans.find(ops[i].id);
                                if (it != value_loans.end() && it->second < loans.size()) {
                                    loan = it->second;
                                }
                                const auto vp = value_params.find(ops[i].id);
                                if (vp != value_params.end()) source_param = vp->second;
                            }
                        }
                    } else if (ops[i].kind() == MIROperandKind::Place &&
                               (has_callsite_sig ||
                                (known && preserves_reference_parameter_loan(
                                              ops[i].id)))) {
                        // Place-formed reference arguments are needed by the
                        // HRTB callsite contract and by ordinary calls that pass
                        // a reference parameter through (`fn wrap(x: &'a T)`).
                        // Other place operands keep the pre-existing behavior so
                        // moving a local by-value view still ends its loan.
                        const auto it = place_loans.find(ops[i].id);
                        if (it != place_loans.end() && it->second < loans.size()) {
                            loan = it->second;
                        }
                        const auto pp = place_params.find(ops[i].id);
                        if (pp != place_params.end()) source_param = pp->second;
                    }
                    if (loan == MIR_INVALID_ID && has_callsite_sig &&
                        ops[i].kind() == MIROperandKind::Value) {
                        // A direct reference parameter is loaded from its
                        // parameter slot; the load carries an address target
                        // rather than a pre-existing place loan. Materialize a
                        // caller-owned loan for the call contract.
                        const auto at = address_targets.find(ops[i].id);
                        if (at != address_targets.end() && at->second.known) {
                            Loan source;
                            source.target = at->second;
                            source.start = lin;
                            source.end = lin;
                            source.escaped = true;
                            loan = static_cast<uint32_t>(loans.size());
                            loans.push_back(std::move(source));
                            source_param = at->second.param_index;
                        } else if (ops[i].id < function.values.size()) {
                            // `&global` / a function address is a static
                            // referent. It has no frame root, so mark a known
                            // target beyond the place table; the multi-borrow
                            // check treats that as the global/static case.
                            const uint32_t def = function.values[ops[i].id].def_inst;
                            if (def < function.instructions.size()) {
                                const MIROpcode dop = function.instructions[def].opcode();
                                if (dop == MIROpcode::GlobalAddr ||
                                    dop == MIROpcode::FunctionAddr) {
                                    Loan source;
                                    source.target.root =
                                        static_cast<PlaceId>(function.places.size());
                                    source.target.known = true;
                                    source.start = lin;
                                    source.end = lin;
                                    source.escaped = true;
                                    loan = static_cast<uint32_t>(loans.size());
                                    loans.push_back(std::move(source));
                                }
                            }
                        }
                    }
                    if (loan == MIR_INVALID_ID) continue;
                    RefArg ra;
                    ra.op_index = i;
                    ra.param_index = static_cast<uint32_t>(i - first);
                    ra.loan = loan;
                    ra.source_param = source_param != MIR_INVALID_ID
                                          ? source_param
                                          : loans[loan].target.param_index;
                    ref_args.push_back(ra);
                }
                // A FutureHandle is a by-value frame/vtable pair whose frame
                // may retain a caller loan. Ordinary pass-through wrappers
                // (`identity(f)`, the executor's `spawn(f)`) must carry that
                // loan to their result even though the argument is not a
                // reference operand and has no region parameter.
                std::vector<RefArg> future_args;
                for (uint16_t i = first; i < inst.operand_count; ++i) {
                    TypeId arg_type = MIR_INVALID_ID;
                    uint32_t arg_loan = MIR_INVALID_ID;
                    uint32_t arg_param = MIR_INVALID_ID;
                    if (!operand_view_loan(ops[i], arg_type, arg_loan, arg_param)) {
                        continue;
                    }
                    // A by-value borrow view (`string_view`, `span`, `Chunk`)
                    // or a future-containing aggregate can be stored in the
                    // future's frame just like a direct `&T` parameter. Carry
                    // its source loan through the future result as well.
                    if ((!is_borrow_view_type(module, arg_type) &&
                         !contains_future_handle_type(module, arg_type)) ||
                        arg_loan >= loans.size()) {
                        continue;
                    }
                    RefArg ra;
                    ra.op_index = i;
                    ra.param_index = static_cast<uint32_t>(i - first);
                    ra.loan = arg_loan;
                    ra.source_param = arg_param != MIR_INVALID_ID
                                          ? arg_param
                                          : loans[arg_loan].target.param_index;
                    future_args.push_back(ra);
                }
                const MIRRegionSignature* callee_sig = nullptr;
                MIRRegionSignature callee_sig_copy;
                if (has_callsite_sig) {
                    callee_sig = &callsite_sig;
                } else if (known) {
                    const uint32_t sid =
                        module.symbol_region_signature(ops[0].id);
                    if (sid != MIR_INVALID_ID &&
                        module.region_signature_at(sid, callee_sig_copy)) {
                        callee_sig = &callee_sig_copy;
                    }
                }
                // `: 'static T` means the callee returns storage it owns (an
                // arena copy, a literal), so no argument loan is retained.
                const bool static_return =
                    callee_sig != nullptr &&
                    callee_sig->return_region == MIR_REGION_STATIC;

                // A by-value aggregate argument can carry direct reference
                // fields (S4.2b). The callee's contract names those fields;
                // translate each actual field loan into the same RefArg list so
                // multi-borrow pinning and result-loan mapping see them too.
                // This applies to known direct calls as well as indirect
                // callsite signatures when the result may carry a borrow.
                auto call_arg_field_base = [&](const MIROperand& arg) -> PlaceId {
                    if (arg.kind() == MIROperandKind::Place) {
                        return arg.id;
                    }
                    if (arg.kind() != MIROperandKind::Value) {
                        return MIR_INVALID_ID;
                    }
                    const auto at = address_targets.find(arg.id);
                    if (at != address_targets.end() && at->second.known) {
                        return at->second.root;
                    }
                    // A reference-to-aggregate argument is a Borrow value whose
                    // address target is the caller's aggregate place. Follow
                    // its loan target to that place so stored field/array
                    // element sources participate in the result mapping.
                    const auto vl = value_loans.find(arg.id);
                    if (vl != value_loans.end() && vl->second < loans.size()) {
                        const LoanTarget& target = loans[vl->second].target;
                        if (target.known) return target.root;
                    }
                    return MIR_INVALID_ID;
                };
                if (callee_sig != nullptr &&
                    (has_callsite_sig || result_may_borrow)) {
                    for (uint32_t pi = 0; pi < callee_sig->param_field_regions.size(); ++pi) {
                        const uint32_t op_index = first + pi;
                        if (op_index >= inst.operand_count) continue;
                        const MIROperand& arg = ops[op_index];
                        PlaceId field_base = call_arg_field_base(arg);
                        if (field_base == MIR_INVALID_ID) continue;
                        for (const MIRParamFieldRegion& fr : callee_sig->param_field_regions[pi]) {
                            std::vector<MIRParamPathStep> path = fr.path;
                            if (path.empty()) {
                                if (fr.field_name == MIR_INVALID_ID) continue;
                                MIRParamPathStep step;
                                step.field = fr.field_name;
                                path.push_back(step);
                            }
                            PlaceId current = field_base;
                            bool resolved = true;
                            bool leaf_is_index = false;
                            bool wildcard_element = false;
                            uint64_t leaf_key = 0;
                            for (size_t i = 0; i < path.size(); ++i) {
                                const MIRParamPathStep& step = path[i];
                                leaf_is_index = step.is_index;
                                // A direct struct field holding a large
                                // reference array is keyed by (root, field
                                // index); do not descend through a by-value
                                // field-copy source.
                                if (!step.is_index && i + 1 < path.size() &&
                                    path[i + 1].is_index &&
                                    path[i + 1].index == MIR_INVALID_ID) {
                                    wildcard_element = true;
                                    break;
                                }
                                if (step.is_index) {
                                    if (step.index == MIR_INVALID_ID) {
                                        wildcard_element = true;
                                        if (i + 1 == path.size()) break;
                                        resolved = false;
                                        break;
                                    }
                                    leaf_key = element_key(current, step.index);
                                } else {
                                    leaf_key = field_key(current, step.field);
                                }
                                if (i + 1 == path.size()) break;
                                if (step.is_index) {
                                    const auto src =
                                        element_place_sources.find(leaf_key);
                                    if (src == element_place_sources.end()) {
                                        resolved = false;
                                        break;
                                    }
                                    current = src->second;
                                } else {
                                    const auto src =
                                        field_place_sources.find(leaf_key);
                                    if (src == field_place_sources.end()) {
                                        resolved = false;
                                        break;
                                    }
                                    current = src->second;
                                }
                            }
                            if (!resolved) continue;
                            uint32_t loan = MIR_INVALID_ID;
                            uint32_t param = MIR_INVALID_ID;
                            if (wildcard_element) {
                                const uint64_t all_key =
                                    wildcard_key(current, fr.field_index);
                                const auto lit = element_all_loans.find(all_key);
                                if (lit != element_all_loans.end()) loan = lit->second;
                                const auto lpi = element_all_params.find(all_key);
                                if (lpi != element_all_params.end()) param = lpi->second;
                            } else if (leaf_is_index) {
                                const auto lit = element_loans.find(leaf_key);
                                if (lit != element_loans.end()) loan = lit->second;
                                const auto lpi = element_params.find(leaf_key);
                                if (lpi != element_params.end()) param = lpi->second;
                            } else {
                                const auto fit = field_loans.find(leaf_key);
                                if (fit != field_loans.end()) loan = fit->second;
                                const auto fpi = field_params.find(leaf_key);
                                if (fpi != field_params.end()) param = fpi->second;
                            }
                            if (loan == MIR_INVALID_ID || loan >= loans.size()) continue;
                            RefArg ra;
                            ra.op_index = static_cast<uint16_t>(op_index);
                            ra.param_index = pi;
                            ra.loan = loan;
                            ra.source_param = param != MIR_INVALID_ID
                                                  ? param
                                                  : loans[loan].target.param_index;
                            ra.region = fr.region;
                            ra.from_field = true;
                            ref_args.push_back(ra);
                        }
                    }
                }

                // A by-value aggregate can nest reference fields deeper than
                // the signature's single-level param_field_regions. Follow the
                // aggregate field-source chain and add every leaf loan under
                // the aggregate's declared region. This lets a nested borrowed
                // result keep all of its possible source loans alive.
                if (callee_sig != nullptr &&
                    (has_callsite_sig || result_may_borrow)) {
                    std::vector<std::pair<uint32_t, uint32_t>> nested;
                    auto collect_nested = [&](auto&& self, PlaceId base,
                                              uint32_t depth) -> void {
                        if (depth > 16) return;
                        for (const auto& fl : field_loans) {
                            if (static_cast<PlaceId>(fl.first >> 32) != base) continue;
                            if (fl.second >= loans.size()) continue;
                            uint32_t param = MIR_INVALID_ID;
                            const auto fp = field_params.find(fl.first);
                            if (fp != field_params.end()) param = fp->second;
                            nested.emplace_back(fl.second, param);
                        }
                        for (const auto& fs : field_place_sources) {
                            if (static_cast<PlaceId>(fs.first >> 32) != base) continue;
                            self(self, fs.second, depth + 1);
                        }
                    };
                    for (uint32_t pi = 0; pi < callee_sig->param_regions.size(); ++pi) {
                        const uint32_t op_index = first + pi;
                        if (op_index >= inst.operand_count) continue;
                        const MIROperand& arg = ops[op_index];
                        PlaceId field_base = call_arg_field_base(arg);
                        if (field_base == MIR_INVALID_ID ||
                            field_base >= function.places.size()) {
                            continue;
                        }
                        if (pi < callee_sig->param_field_regions.size() &&
                            !callee_sig->param_field_regions[pi].empty()) {
                            // Path-aware field records above already cover this
                            // aggregate; do not add a region-less fallback.
                            continue;
                        }
                        const TypeId pt = function.places[field_base].type;
                        if (pt == MIR_INVALID_ID || pt >= module.types.types.size()) {
                            continue;
                        }
                        const auto kind = module.types.types[pt].kind;
                        if (kind != MIRTypeKind::Struct &&
                            kind != MIRTypeKind::Union &&
                            kind != MIRTypeKind::Variant &&
                            kind != MIRTypeKind::Array) {
                            continue;
                        }
                        nested.clear();
                        collect_nested(collect_nested, field_base, 0);
                        for (const auto& entry : nested) {
                            const uint32_t loan = entry.first;
                            const uint32_t param = entry.second;
                            bool duplicate = false;
                            for (const RefArg& existing : ref_args) {
                                if (existing.loan == loan && existing.param_index == pi &&
                                    existing.from_field) {
                                    duplicate = true;
                                    break;
                                }
                            }
                            if (duplicate) continue;
                            RefArg ra;
                            ra.op_index = static_cast<uint16_t>(op_index);
                            ra.param_index = pi;
                            ra.loan = loan;
                            ra.source_param = param != MIR_INVALID_ID
                                                  ? param
                                                  : loans[loan].target.param_index;
                            ra.region = callee_sig->param_regions[pi];
                            ra.from_field = true;
                            ref_args.push_back(ra);
                        }
                    }
                }

                // A multi-borrow HRTB callback may store one argument borrow
                // into another. Full region inference is not available, so
                // accept only local/temporary referents and keep every loan
                // live until function exit. A parameter/global referent could
                // outlive the retained borrow in the caller, so it is rejected
                // rather than guessed safe.
                bool pinned_multi = false;
                if (callee_sig != nullptr) {
                    if (has_callsite_sig) {
                        // A by-value aggregate operand can also carry a
                        // whole-value loan from the direct value scan. It is not
                        // a direct reference parameter; the field scan below
                        // contributes its reference fields instead.
                        ref_args.erase(
                            std::remove_if(ref_args.begin(), ref_args.end(),
                                           [&](const RefArg& ra) {
                                               return !ra.from_field &&
                                                      (ra.param_index >=
                                                           callee_sig->param_regions.size() ||
                                                       callee_sig->param_regions[ra.param_index] ==
                                                           MIR_INVALID_ID);
                                           }),
                            ref_args.end());
                    }
                    // Region ids are needed by ordinary multi-reference calls
                    // too (result-loan mapping), not only HRTB calls.
                    for (RefArg& ra : ref_args) {
                        if (ra.region == MIR_INVALID_ID &&
                            ra.param_index < callee_sig->param_regions.size()) {
                            ra.region = callee_sig->param_regions[ra.param_index];
                        }
                    }
                }
                uint32_t hrtb_ref_params = 0;
                if (callee_sig != nullptr) {
                    for (MIRRegionId pr : callee_sig->param_regions) {
                        if (pr != MIR_INVALID_ID) ++hrtb_ref_params;
                    }
                    for (const auto& fields : callee_sig->param_field_regions) {
                        hrtb_ref_params += static_cast<uint32_t>(fields.size());
                    }
                }
                if (has_callsite_sig) {
                    hrtb_ref_params = std::max<uint32_t>(
                        hrtb_ref_params, static_cast<uint32_t>(ref_args.size()));
                }
                // A retaining parameter whose *own* storage is a local or a
                // by-value parameter copy can safely hold any argument borrow:
                // that storage dies with the call, so pinning the source loan to
                // function exit is sufficient even when the caller regions
                // differ. A reference parameter points at caller storage, so it
                // still needs the equal-region rule below.
                auto loan_is_local_storage = [&](uint32_t loan) -> bool {
                    if (loan >= loans.size()) return false;
                    const LoanTarget& target = loans[loan].target;
                    if (!target.known || target.root >= function.places.size()) {
                        return false;
                    }
                    const MIRPlaceDef& pd = function.places[target.root];
                    const auto storage = static_cast<MIRStorageClass>(
                        pd.storage_class);
                    if (storage == MIRStorageClass::Local ||
                        storage == MIRStorageClass::Temporary) {
                        return true;
                    }
                    if (storage != MIRStorageClass::Parameter) return false;
                    // A reference/pointer parameter addresses caller storage;
                    // any other parameter is a by-value copy owned by this
                    // frame.
                    if (pd.type < module.types.types.size()) {
                        const auto kind = module.types.types[pd.type].kind;
                        if (kind == MIRTypeKind::Reference ||
                            kind == MIRTypeKind::Pointer) {
                            return false;
                        }
                    }
                    return true;
                };
                // Caller-side region facts: a loan rooted at one of this
                // function's parameters carries that parameter's declared
                // region. Globals are effectively `'static`; locals have no
                // caller region and cannot satisfy a caller-owned slot.
                auto caller_region_of_loan = [&](uint32_t loan) -> MIRRegionId {
                    if (loan >= loans.size()) return MIR_INVALID_ID;
                    if (loans[loan].region != MIR_INVALID_ID) {
                        return loans[loan].region;
                    }
                    const LoanTarget& target = loans[loan].target;
                    if (!target.known) return MIR_INVALID_ID;
                    if (target.root >= function.places.size()) {
                        return MIR_REGION_STATIC;
                    }
                    if (!has_fn_region_sig) return MIR_INVALID_ID;
                    const MIRPlaceDef& pd = function.places[target.root];
                    if (pd.param_index == MIR_INVALID_ID ||
                        pd.param_index >= fn_region_sig.param_regions.size()) {
                        return MIR_INVALID_ID;
                    }
                    return fn_region_sig.param_regions[pd.param_index];
                };
                auto caller_region_outlives = [&](MIRRegionId longer,
                                                  MIRRegionId shorter) -> bool {
                    if (longer == MIR_INVALID_ID || shorter == MIR_INVALID_ID) {
                        return false;
                    }
                    if (longer == shorter || longer == MIR_REGION_STATIC) {
                        return true;
                    }
                    if (shorter == MIR_REGION_STATIC || !has_fn_region_sig) {
                        return false;
                    }
                    std::vector<MIRRegionId> work;
                    std::unordered_set<MIRRegionId> seen;
                    work.push_back(longer);
                    while (!work.empty()) {
                        const MIRRegionId current = work.back();
                        work.pop_back();
                        if (!seen.insert(current).second) continue;
                        for (const auto& edge : fn_region_sig.outlives) {
                            if (edge.first != current) continue;
                            if (edge.second == shorter) return true;
                            work.push_back(edge.second);
                        }
                    }
                    return false;
                };
                if (has_callsite_sig && callsite_hrtb && hrtb_ref_params > 1) {
                    bool callback_may_retain = true;
                    if (!callee_sig->param_may_retain.empty()) {
                        callback_may_retain = false;
                        for (uint8_t may_retain : callee_sig->param_may_retain) {
                            if (may_retain) { callback_may_retain = true; break; }
                        }
                    }
                    bool retain_storage_local = false;
                    if (callback_may_retain &&
                        !callee_sig->param_may_retain.empty()) {
                        retain_storage_local = true;
                        for (size_t rp = 0;
                             rp < callee_sig->param_may_retain.size(); ++rp) {
                            if (!callee_sig->param_may_retain[rp]) continue;
                            bool found = false;
                            for (const RefArg& ra : ref_args) {
                                if (ra.param_index != rp) continue;
                                found = true;
                                if (!loan_is_local_storage(ra.loan)) {
                                    retain_storage_local = false;
                                    break;
                                }
                            }
                            if (!found) retain_storage_local = false;
                            if (!retain_storage_local) break;
                        }
                    }
                    // A caller-owned retaining slot can be proven safe when
                    // every possible source outlives the declared region
                    // stored in the slot's pointee. The slot's outer borrow
                    // only has to cover the call itself: after it ends the
                    // caller can still read the stored reference, whose own
                    // declared region is checked against the source here.
                    bool retain_regions_proven = false;
                    if (callback_may_retain && !retain_storage_local &&
                        has_fn_region_sig &&
                        !callee_sig->param_may_retain.empty() &&
                        !callee_sig->param_retain_regions.empty()) {
                        retain_regions_proven = true;
                        for (size_t rp = 0;
                             rp < callee_sig->param_may_retain.size(); ++rp) {
                            if (!callee_sig->param_may_retain[rp]) continue;
                            bool found = false;
                            for (const RefArg& slot : ref_args) {
                                if (slot.param_index != rp) continue;
                                found = true;
                                if (loan_is_local_storage(slot.loan)) continue;
                                const MIRRegionId outer =
                                    caller_region_of_loan(slot.loan);
                                if (outer == MIR_INVALID_ID) {
                                    retain_regions_proven = false;
                                    break;
                                }
                                const LoanTarget& target = loans[slot.loan].target;
                                if (!target.known ||
                                    target.root >= function.places.size()) {
                                    retain_regions_proven = false;
                                    break;
                                }
                                const MIRPlaceDef& pd =
                                    function.places[target.root];
                                if (pd.param_index == MIR_INVALID_ID ||
                                    pd.param_index >=
                                        fn_region_sig.param_retain_regions.size() ||
                                    fn_region_sig
                                        .param_retain_regions[pd.param_index]
                                        .empty()) {
                                    retain_regions_proven = false;
                                    break;
                                }
                                for (MIRRegionId stored :
                                     fn_region_sig
                                         .param_retain_regions[pd.param_index]) {
                                    for (const RefArg& src : ref_args) {
                                        if (src.param_index == rp &&
                                            src.loan == slot.loan) {
                                            continue;
                                        }
                                        if (!caller_region_outlives(
                                                caller_region_of_loan(src.loan),
                                                stored)) {
                                            retain_regions_proven = false;
                                            break;
                                        }
                                    }
                                    if (!retain_regions_proven) break;
                                }
                                if (!retain_regions_proven) break;
                            }
                            if (!found) retain_regions_proven = false;
                            if (!retain_regions_proven) break;
                        }
                    }
                    // A read-only contract may mix local/non-local referents,
                    // but retaining storage owned by the caller must prove
                    // where it stores. Opaque storage with no named region is
                    // rejected: the callback can store through a generic or
                    // reference-capable type whose own lifetime is unrelated
                    // to the shared call region.
                    if (!callback_may_retain || retain_storage_local ||
                        retain_regions_proven) {
                        pinned_multi = true;
                        const uint32_t last =
                            order.empty() ? 0 : static_cast<uint32_t>(order.size() - 1);
                        for (const RefArg& ra : ref_args) {
                            if (ra.loan >= loans.size()) continue;
                            loans[ra.loan].pinned_live = true;
                            loans[ra.loan].end = last;
                        }
                    } else {
                        report(result.diagnostics, function, function_index, order, lin,
                               "SAFE-BORROW-099",
                               "a multi-borrow higher-ranked callback requires either all local referents or parameter/global referents sharing one region; full region inference is not implemented");
                    }
                }

                // Caller-side retaining-slot check for direct/known calls.
                // A callee whose parameter exposes retaining storage can store
                // another reference argument (or a reference leaf carried by
                // an aggregate argument) into that storage. When the source is
                // a local/temporary whose storage ends before the slot's
                // storage, the stored reference dangles. Existing HRTB
                // multi-borrow contracts are checked above; keep their
                // diagnostics unchanged.
                const MIRSymbolRecord* retain_callee_rec = nullptr;
                if (!has_callsite_sig &&
                    inst.opcode() == MIROpcode::Call &&
                    ops[0].kind() == MIROperandKind::Symbol &&
                    ops[0].id < module.symbols.size()) {
                    const MIRSymbolRecord& rec = module.symbols.get(ops[0].id);
                    if (rec.has_body) retain_callee_rec = &rec;
                }
                if (callee_sig != nullptr && retain_callee_rec != nullptr &&
                    !callee_sig->param_may_retain.empty()) {
                    const TypeId callee_ftype = retain_callee_rec->type;
                    const MIRTypeRecord* callee_ft =
                        callee_ftype < module.types.types.size() &&
                                module.types.types[callee_ftype].kind ==
                                    MIRTypeKind::Function
                            ? &module.types.types[callee_ftype]
                            : nullptr;
                    const uint32_t sret_offset = sret_result ? 1u : 0u;
                    auto callee_param_type = [&](uint32_t pi) -> TypeId {
                        if (callee_ft == nullptr) return MIR_INVALID_ID;
                        const uint32_t abi_index = sret_offset + pi;
                        if (abi_index >= callee_ft->data_count) {
                            return MIR_INVALID_ID;
                        }
                        const uint32_t data_index =
                            callee_ft->data_offset + abi_index;
                        if (data_index >= module.types.data_size()) {
                            return MIR_INVALID_ID;
                        }
                        const TypeId ptype = module.types.data_at(data_index);
                        if (ptype == MIR_INVALID_ID ||
                            ptype >= module.types.types.size()) {
                            return MIR_INVALID_ID;
                        }
                        return ptype;
                    };
                    auto param_is_retaining_slot = [&](uint32_t pi) -> bool {
                        if (pi >= callee_sig->param_may_retain.size() ||
                            !callee_sig->param_may_retain[pi]) {
                            return false;
                        }
                        const TypeId ptype = callee_param_type(pi);
                        if (ptype == MIR_INVALID_ID) return false;
                        const MIRTypeRecord& pt = module.types.types[ptype];
                        if (pt.kind == MIRTypeKind::Reference) {
                            return (pt.flags & TF_MUTABLE) != 0;
                        }
                        if (pt.kind == MIRTypeKind::Pointer) {
                            const uint32_t abi_index = sret_offset + pi;
                            return abi_index < 64 &&
                                   ((retain_callee_rec
                                         ->by_value_aggregate_mask >>
                                     abi_index) &
                                    1ull) != 0;
                        }
                        return false;
                    };
                    bool any_retain = false;
                    for (uint32_t pi = 0;
                         pi < callee_sig->param_may_retain.size(); ++pi) {
                        if (param_is_retaining_slot(pi)) {
                            any_retain = true;
                            break;
                        }
                    }
                    if (any_retain) {
                        struct RetainArg {
                            uint32_t param_index = MIR_INVALID_ID;
                            uint32_t loan = MIR_INVALID_ID;
                            LoanTarget target;
                            TypeId type = MIR_INVALID_ID;
                        };
                        std::vector<RetainArg> retain_args;
                        auto add_retain = [&](uint32_t pi, uint32_t loan_id,
                                              const LoanTarget& target,
                                              TypeId type) {
                            if (!target.known) return;
                            for (RetainArg& existing : retain_args) {
                                if (existing.param_index != pi) continue;
                                if (loan_id != MIR_INVALID_ID &&
                                    existing.loan == loan_id) {
                                    if (existing.type == MIR_INVALID_ID) {
                                        existing.type = type;
                                    }
                                    return;
                                }
                                if (existing.target.root == target.root &&
                                    existing.target.path == target.path &&
                                    existing.target.param_index ==
                                        target.param_index) {
                                    if (existing.type == MIR_INVALID_ID) {
                                        existing.type = type;
                                    }
                                    return;
                                }
                            }
                            RetainArg ra;
                            ra.param_index = pi;
                            ra.loan = loan_id;
                            ra.target = target;
                            ra.type = type;
                            retain_args.push_back(ra);
                        };
                        const uint32_t param_count =
                            static_cast<uint32_t>(
                                callee_sig->param_may_retain.size());
                        for (uint32_t pi = 0; pi < param_count; ++pi) {
                            const uint32_t op_index = first + pi;
                            if (op_index >= inst.operand_count) break;
                            const MIROperand& arg = ops[op_index];
                            bool skip_container_direct = false;
                            if (arg.kind() == MIROperandKind::Value &&
                                arg.id < function.values.size()) {
                                const uint32_t def =
                                    function.values[arg.id].def_inst;
                                if (def < function.instructions.size()) {
                                    const MIRInstruction& di =
                                        function.instructions[def];
                                    const MIROperand* dops =
                                        di.operand_count == 0
                                            ? nullptr
                                            : &function.operands[di.operand_offset];
                                    if (di.opcode() == MIROpcode::AddressOf &&
                                        dops != nullptr &&
                                        di.operand_count >= 1 &&
                                        dops[0].kind() ==
                                            MIROperandKind::Place &&
                                        dops[0].id < function.places.size()) {
                                        const TypeId dt =
                                            function.places[dops[0].id].type;
                                        if (dt < module.types.types.size()) {
                                            const MIRTypeKind dk =
                                                module.types.types[dt].kind;
                                            if (dk == MIRTypeKind::Struct ||
                                                dk == MIRTypeKind::Union ||
                                                dk == MIRTypeKind::Variant ||
                                                dk == MIRTypeKind::Array) {
                                                skip_container_direct = true;
                                            }
                                        }
                                    }
                                }
                            }
                            TypeId arg_type = MIR_INVALID_ID;
                            if (arg.kind() == MIROperandKind::Value &&
                                arg.id < function.values.size()) {
                                arg_type = function.values[arg.id].type;
                            } else if (arg.kind() == MIROperandKind::Place &&
                                       arg.id < function.places.size()) {
                                arg_type = function.places[arg.id].type;
                            }
                            const bool arg_is_reference =
                                arg_type != MIR_INVALID_ID &&
                                arg_type < module.types.types.size() &&
                                module.types.types[arg_type].kind ==
                                    MIRTypeKind::Reference;
                            LoanTarget direct;
                            bool has_direct = false;
                            if (arg.kind() == MIROperandKind::Value) {
                                const auto at = address_targets.find(arg.id);
                                if (at != address_targets.end() &&
                                    at->second.known) {
                                    direct = at->second;
                                    has_direct = true;
                                }
                                const auto vl = value_loans.find(arg.id);
                                if (vl != value_loans.end() &&
                                    vl->second < loans.size()) {
                                    direct = loans[vl->second].target;
                                    has_direct = direct.known;
                                }
                                if (!has_direct &&
                                    arg.id < function.values.size()) {
                                    uint32_t v = arg.id;
                                    for (uint32_t depth = 0;
                                         depth < 6 &&
                                         v < function.values.size();
                                         ++depth) {
                                        const uint32_t def =
                                            function.values[v].def_inst;
                                        if (def >=
                                            function.instructions.size()) {
                                            break;
                                        }
                                        const MIRInstruction& di =
                                            function.instructions[def];
                                        const MIROperand* dops =
                                            di.operand_count == 0
                                                ? nullptr
                                                : &function.operands[
                                                      di.operand_offset];
                                        const MIROpcode dop = di.opcode();
                                        if (dop == MIROpcode::GlobalAddr ||
                                            dop == MIROpcode::FunctionAddr) {
                                            direct.root =
                                                static_cast<PlaceId>(
                                                    function.places.size());
                                            direct.known = true;
                                            has_direct = true;
                                            break;
                                        }
                                        if (dops == nullptr ||
                                            di.operand_count < 1) break;
                                        if ((dop == MIROpcode::Borrow ||
                                             dop == MIROpcode::BorrowMut ||
                                             dop == MIROpcode::Cast ||
                                             dop == MIROpcode::Copy) &&
                                            dops[0].kind() ==
                                                MIROperandKind::Value) {
                                            v = dops[0].id;
                                            continue;
                                        }
                                        if (dop == MIROpcode::Load) {
                                            if (dops[0].kind() ==
                                                MIROperandKind::Value) {
                                                const auto at =
                                                    address_targets.find(
                                                        dops[0].id);
                                                if (at !=
                                                        address_targets.end() &&
                                                    at->second.known) {
                                                    direct = at->second;
                                                    has_direct = true;
                                                    break;
                                                }
                                                v = dops[0].id;
                                                continue;
                                            }
                                            if (dops[0].kind() ==
                                                    MIROperandKind::Place &&
                                                dops[0].id <
                                                    function.places.size()) {
                                                direct.root = dops[0].id;
                                                direct.path =
                                                    function.places[dops[0].id]
                                                        .move_path_id;
                                                direct.param_index =
                                                    function.places[dops[0].id]
                                                        .param_index;
                                                direct.known = true;
                                                has_direct = true;
                                                break;
                                            }
                                        }
                                        break;
                                    }
                                }
                            } else if (arg.kind() == MIROperandKind::Place &&
                                       arg.id < function.places.size()) {
                                const auto pl = place_loans.find(arg.id);
                                if (pl != place_loans.end() &&
                                    pl->second < loans.size()) {
                                    direct = loans[pl->second].target;
                                    has_direct = direct.known;
                                } else {
                                    const MIRPlaceDef& pd =
                                        function.places[arg.id];
                                    direct.root = arg.id;
                                    direct.path = pd.move_path_id;
                                    direct.param_index = pd.param_index;
                                    direct.known = true;
                                    has_direct = true;
                                }
                            }
                            if (has_direct && !skip_container_direct &&
                                arg_is_reference) {
                                add_retain(pi, MIR_INVALID_ID, direct,
                                           arg_type);
                            }
                            const PlaceId base = call_arg_field_base(arg);
                            if (base != MIR_INVALID_ID &&
                                base < function.places.size()) {
                                auto collect_leaves =
                                    [&](auto&& self, PlaceId b,
                                        uint32_t depth) -> void {
                                    if (depth > 16 ||
                                        b >= function.places.size()) return;
                                    const TypeId base_type =
                                        function.places[b].type;
                                    for (const auto& fl : field_loans) {
                                        if (static_cast<PlaceId>(fl.first >> 32) != b) continue;
                                        if (fl.second >= loans.size()) continue;
                                        TypeId ft = MIR_INVALID_ID;
                                        const ConstantId fc =
                                            static_cast<ConstantId>(
                                                fl.first & 0xFFFFFFFFu);
                                        const uint32_t fi =
                                            field_index_for_constant(
                                                module, module.types,
                                                base_type, fc);
                                        if (fi != MIR_INVALID_ID) {
                                            const MIRFieldInfo* info =
                                                module.types.field_of(
                                                    base_type, fi);
                                            if (info != nullptr) {
                                                ft = info->type;
                                            }
                                        }
                                        add_retain(pi, fl.second,
                                                   loans[fl.second].target,
                                                   ft);
                                    }
                                    TypeId elem_type = MIR_INVALID_ID;
                                    if (base_type < module.types.types.size() &&
                                        module.types.types[base_type].kind ==
                                            MIRTypeKind::Array) {
                                        elem_type =
                                            module.types.types[base_type]
                                                .element;
                                    }
                                    for (const auto& el : element_loans) {
                                        if (static_cast<PlaceId>(el.first >> 32) != b) continue;
                                        if (el.second >= loans.size()) continue;
                                        add_retain(pi, el.second,
                                                   loans[el.second].target,
                                                   elem_type);
                                    }
                                    for (const auto& al : element_all_loans) {
                                        if (static_cast<PlaceId>(al.first >> 32) != b) continue;
                                        if (al.second >= loans.size()) continue;
                                        add_retain(pi, al.second,
                                                   loans[al.second].target,
                                                   elem_type);
                                    }
                                    for (const auto& fs : field_place_sources) {
                                        if (static_cast<PlaceId>(fs.first >> 32) == b) {
                                            self(self, fs.second, depth + 1);
                                        }
                                    }
                                    for (const auto& es : element_place_sources) {
                                        if (static_cast<PlaceId>(es.first >> 32) == b) {
                                            self(self, es.second, depth + 1);
                                        }
                                    }
                                };
                                collect_leaves(collect_leaves, base, 0);
                            }
                        }
                        auto source_is_local = [&](const LoanTarget& t,
                                                   uint32_t& end_out) -> bool {
                            if (!t.known ||
                                t.root >= function.places.size()) {
                                return false;
                            }
                            const MIRPlaceDef& pd = function.places[t.root];
                            const auto sc =
                                static_cast<MIRStorageClass>(pd.storage_class);
                            if (sc != MIRStorageClass::Local &&
                                sc != MIRStorageClass::Temporary) {
                                return false;
                            }
                            end_out = place_storage_end[t.root];
                            return true;
                        };
                        auto slot_outlives = [&](const LoanTarget& slot_t,
                                                 uint32_t source_end) -> bool {
                            if (!slot_t.known ||
                                slot_t.root >= function.places.size()) {
                                return true;
                            }
                            const MIRPlaceDef& sp =
                                function.places[slot_t.root];
                            const auto sc =
                                static_cast<MIRStorageClass>(sp.storage_class);
                            if (sc != MIRStorageClass::Local &&
                                sc != MIRStorageClass::Temporary) {
                                return true;
                            }
                            const uint32_t slot_end =
                                place_storage_end[slot_t.root];
                            if (source_end >= slot_end) return false;
                            // Consecutive lifetime pseudo-instructions at one
                            // scope exit (reverse-order StorageDead in a block)
                            // share the same end, not an escaping slot.
                            for (uint32_t lin2 = source_end + 1;
                                 lin2 < slot_end && lin2 < order.size();
                                 ++lin2) {
                                const MIROpcode op =
                                    function.instructions[order[lin2].inst]
                                        .opcode();
                                if (op != MIROpcode::StorageLive &&
                                    op != MIROpcode::StorageDead) {
                                    return true;
                                }
                            }
                            return false;
                        };
                        bool reported = false;
                        for (uint32_t rp = 0;
                             rp < callee_sig->param_may_retain.size() &&
                             !reported;
                             ++rp) {
                            if (!param_is_retaining_slot(rp)) continue;
                            std::vector<TypeId> slot_types;
                            const TypeId slot_ptype =
                                callee_param_type(rp);
                            TypeId slot_storage = MIR_INVALID_ID;
                            if (slot_ptype != MIR_INVALID_ID) {
                                const MIRTypeRecord& pt =
                                    module.types.types[slot_ptype];
                                if (pt.kind == MIRTypeKind::Reference) {
                                    slot_storage = pt.element;
                                } else if (pt.kind == MIRTypeKind::Pointer) {
                                    const uint32_t abi_index =
                                        sret_offset + rp;
                                    if (abi_index < 64 &&
                                        ((retain_callee_rec
                                              ->by_value_aggregate_mask >>
                                          abi_index) &
                                         1ull) != 0) {
                                        slot_storage = pt.element;
                                    }
                                }
                            }
                            auto collect_slot_types =
                                [&](auto&& self, TypeId t,
                                    uint32_t depth) -> void {
                                if (t == MIR_INVALID_ID ||
                                    t >= module.types.types.size() ||
                                    depth > 8) {
                                    return;
                                }
                                const MIRTypeRecord& tr =
                                    module.types.types[t];
                                if (tr.kind == MIRTypeKind::Reference) {
                                    if (std::find(slot_types.begin(),
                                                  slot_types.end(),
                                                  t) == slot_types.end()) {
                                        slot_types.push_back(t);
                                    }
                                    self(self, tr.element, depth + 1);
                                    return;
                                }
                                if (tr.kind == MIRTypeKind::Array) {
                                    self(self, tr.element, depth + 1);
                                    return;
                                }
                                if (tr.kind != MIRTypeKind::Struct &&
                                    tr.kind != MIRTypeKind::Union &&
                                    tr.kind != MIRTypeKind::Variant) {
                                    return;
                                }
                                for (uint32_t fi = 0;
                                     fi < tr.data_count; ++fi) {
                                    const MIRFieldInfo* info =
                                        module.types.field_of(t, fi);
                                    if (info != nullptr) {
                                        self(self, info->type, depth + 1);
                                    }
                                }
                            };
                            if (slot_storage != MIR_INVALID_ID) {
                                collect_slot_types(collect_slot_types,
                                                   slot_storage, 0);
                            }
                            if (slot_types.empty()) continue;
                            for (const RetainArg& slot : retain_args) {
                                if (slot.param_index != rp) continue;
                                for (const RetainArg& src : retain_args) {
                                    if (src.loan != MIR_INVALID_ID &&
                                        src.loan == slot.loan) {
                                        continue;
                                    }
                                    if (src.target.root ==
                                            slot.target.root &&
                                        src.target.path ==
                                            slot.target.path &&
                                        src.target.param_index ==
                                            slot.target.param_index) {
                                        continue;
                                    }
                                    if (src.type != MIR_INVALID_ID &&
                                        std::find(slot_types.begin(),
                                                  slot_types.end(),
                                                  src.type) ==
                                            slot_types.end()) {
                                        continue;
                                    }
                                    uint32_t source_end = 0;
                                    if (!source_is_local(src.target,
                                                         source_end)) {
                                        continue;
                                    }
                                    if (!slot_outlives(slot.target,
                                                       source_end)) {
                                        continue;
                                    }
                                    report(result.diagnostics, function,
                                           function_index, order, lin,
                                           "SAFE-LIFE-001",
                                           "storing a reference to a local into caller storage escapes its lifetime");
                                    reported = true;
                                    break;
                                }
                                if (reported) break;
                            }
                        }
                    }
                }

                // A reference result aliases the argument whose declared
                // region is the return region (or the unique argument whose
                // region outlives it). This makes `pick(&mut a, &mut b)` keep
                // the correct loan alive instead of dropping both.
                uint32_t mapped_loan = MIR_INVALID_ID;
                uint32_t mapped_source = MIR_INVALID_ID;
                std::vector<uint32_t> ambiguous_loans;
                if (result_may_borrow &&
                    inst.result_or_place != MIR_INVALID_ID) {
                    if (callee_sig != nullptr &&
                        callee_sig->return_region != MIR_INVALID_ID) {
                        const MIRRegionId ret = callee_sig->return_region;
                        std::vector<const RefArg*> identity;
                        std::vector<const RefArg*> sources;
                        for (const RefArg& ra : ref_args) {
                            const MIRRegionId pr = ra.region;
                            if (pr == MIR_INVALID_ID) continue;
                            if (pr == ret) identity.push_back(&ra);
                            if (region_outlives(*callee_sig, pr, ret)) {
                                sources.push_back(&ra);
                            }
                        }
                        if (identity.size() == 1) {
                            mapped_loan = identity[0]->loan;
                            mapped_source = identity[0]->source_param;
                        } else if (identity.empty() && sources.size() == 1) {
                            mapped_loan = sources[0]->loan;
                            mapped_source = sources[0]->source_param;
                        } else if (!identity.empty() || !sources.empty()) {
                            // The result may alias any of these candidates.
                            const auto& candidates =
                                !identity.empty() ? identity : sources;
                            mapped_loan = candidates[0]->loan;
                            mapped_source = candidates[0]->source_param;
                            for (const RefArg* ra : candidates) {
                                ambiguous_loans.push_back(ra->loan);
                            }
                        } else if (!static_return && ref_args.size() == 1 &&
                                   !future_result) {
                            // Elided region: the single reference is the only
                            // possible source. A `'static` result owns its
                            // storage, so it retains no argument loan. A future
                            // handle needs the async declaration's synthetic
                            // return region; an ordinary constructor such as
                            // `spawn_blocking` is an unsafe, explicitly erased
                            // boundary and must not borrow through this fallback.
                            mapped_loan = ref_args[0].loan;
                            mapped_source = ref_args[0].source_param;
                        }
                    } else if (!static_return && !ref_args.empty()) {
                        // No usable return region: the result may alias any
                        // borrowed argument. With one candidate this is the
                        // exact source; with several keep all candidates live
                        // conservatively rather than dropping the loan.
                        mapped_loan = ref_args[0].loan;
                        mapped_source = ref_args[0].source_param;
                        if (ref_args.size() > 1) {
                            for (const RefArg& ra : ref_args) {
                                if (ra.loan == MIR_INVALID_ID) continue;
                                if (std::find(ambiguous_loans.begin(),
                                              ambiguous_loans.end(), ra.loan) ==
                                    ambiguous_loans.end()) {
                                    ambiguous_loans.push_back(ra.loan);
                                }
                            }
                        }
                    }
                }

                if (future_result && mapped_loan == MIR_INVALID_ID &&
                    !future_args.empty()) {
                    // No declared return region: preserve the input handle's
                    // loan through a by-value pass-through wrapper. If several
                    // input handles are present, keep every candidate alive
                    // rather than guessing which one the callee returns.
                    mapped_loan = future_args[0].loan;
                    mapped_source = future_args[0].source_param;
                    if (future_args.size() > 1) {
                        for (const RefArg& fa : future_args) {
                            ambiguous_loans.push_back(fa.loan);
                        }
                    }
                }

                // A1.1 origin-mask result mapping: when the callee carries an
                // origin summary, the parameter bits in its return mask select
                // exactly which caller argument loans the result keeps live.
                // Static bit alone retains no caller loan. For `@from(...)` the
                // mask is authoritative (narrowing must not widen back to the
                // legacy elided region set); elsewhere the legacy region result
                // is combined conservatively.
                MIROriginMask call_result_origin;
                if (callee_sig != nullptr && callee_sig->has_origin_masks()) {
                    const uint32_t callee_param_count =
                        callee_sig->origin_param_count;
                    std::vector<const RefArg*> origin_args;
                    std::vector<uint32_t> origin_loans;
                    auto add_origin_arg = [&](const RefArg& ra) {
                        if (ra.param_index >= callee_param_count) return;
                        if (!callee_sig->return_origin_mask.test(
                                origin_param_bit(ra.param_index))) {
                            return;
                        }
                        if (std::find(origin_loans.begin(), origin_loans.end(),
                                      ra.loan) == origin_loans.end()) {
                            origin_loans.push_back(ra.loan);
                            origin_args.push_back(&ra);
                        }
                    };
                    for (const RefArg& ra : ref_args) add_origin_arg(ra);
                    for (const RefArg& ra : future_args) add_origin_arg(ra);

                    // A selected callee parameter can be a caller reference
                    // parameter passed through a call whose legacy ref_args
                    // scan did not materialize a loan (for example `&self` on
                    // an ordinary method call). Materialize its target so the
                    // origin mask can select the true caller origin instead of
                    // falling through to an unrelated local view argument.
                    std::vector<RefArg> extra_origin_args;
                    extra_origin_args.reserve(callee_param_count);
                    for (uint32_t pi = 0; pi < callee_param_count; ++pi) {
                        if (!callee_sig->return_origin_mask.test(
                                origin_param_bit(pi))) {
                            continue;
                        }
                        bool has_arg = false;
                        for (const RefArg* ra : origin_args) {
                            if (ra->param_index == pi) {
                                has_arg = true;
                                break;
                            }
                        }
                        if (has_arg) continue;
                        const uint32_t op_index = first + pi;
                        if (op_index >= inst.operand_count) continue;
                        const MIROperand& arg = ops[op_index];
                        LoanTarget target;
                        bool have_target = false;
                        uint32_t loan = MIR_INVALID_ID;
                        uint32_t source_param = MIR_INVALID_ID;
                        if (arg.kind() == MIROperandKind::Value) {
                            const auto at = address_targets.find(arg.id);
                            if (at != address_targets.end() &&
                                at->second.known) {
                                target = at->second;
                                have_target = true;
                            }
                            const auto vl = value_loans.find(arg.id);
                            if (vl != value_loans.end()) loan = vl->second;
                            const auto vp = value_params.find(arg.id);
                            if (vp != value_params.end()) {
                                source_param = vp->second;
                            }
                        } else if (arg.kind() == MIROperandKind::Place &&
                                   arg.id < function.places.size()) {
                            const auto pl = place_loans.find(arg.id);
                            if (pl != place_loans.end()) {
                                loan = pl->second;
                            } else {
                                const MIRPlaceDef& pd = function.places[arg.id];
                                target.root = arg.id;
                                target.path = pd.move_path_id;
                                target.param_index = pd.param_index;
                                target.known = true;
                                have_target = true;
                            }
                            const auto pp = place_params.find(arg.id);
                            if (pp != place_params.end()) {
                                source_param = pp->second;
                            }
                        }
                        if (loan == MIR_INVALID_ID && have_target) {
                            Loan source;
                            source.target = target;
                            source.start = lin;
                            source.end = lin;
                            source.escaped = true;
                            loan = static_cast<uint32_t>(loans.size());
                            loans.push_back(std::move(source));
                            if (source_param == MIR_INVALID_ID) {
                                source_param = target.param_index;
                            }
                        }
                        if (loan == MIR_INVALID_ID) continue;
                        RefArg ra;
                        ra.op_index = static_cast<uint16_t>(op_index);
                        ra.param_index = pi;
                        ra.loan = loan;
                        ra.source_param = source_param != MIR_INVALID_ID
                                              ? source_param
                                              : loans[loan].target.param_index;
                        extra_origin_args.push_back(ra);
                        add_origin_arg(extra_origin_args.back());
                    }

                    // Translate selected callee parameter bits into caller
                    // origin bits for wrapper return-origin checks.
                    for (uint32_t pi = 0; pi < callee_param_count; ++pi) {
                        if (!callee_sig->return_origin_mask.test(
                                origin_param_bit(pi))) {
                            continue;
                        }
                        const uint32_t op_index = first + pi;
                        if (op_index < inst.operand_count) {
                            call_result_origin.unite(
                                origin_mask_for_operand(ops[op_index]));
                        }
                        for (const RefArg& ra : ref_args) {
                            if (ra.param_index == pi) {
                                call_result_origin.unite(
                                    origin_mask_for_loan(ra.loan));
                            }
                        }
                        for (const RefArg& ra : future_args) {
                            if (ra.param_index == pi) {
                                call_result_origin.unite(
                                    origin_mask_for_loan(ra.loan));
                            }
                        }
                    }
                    if (callee_sig->return_origin_mask.test(
                            MIR_ORIGIN_STATIC_BIT)) {
                        call_result_origin.set(MIR_ORIGIN_STATIC_BIT);
                    }

                    MIROriginMask return_param_bits =
                        callee_sig->return_origin_mask;
                    return_param_bits.clear(MIR_ORIGIN_STATIC_BIT);
                    const bool mask_has_param_bits =
                        !return_param_bits.empty();
                    const bool explicit_from =
                        callee_sig->origin_contract ==
                        MIROriginContract::ExplicitFrom;
                    auto source_for_loan = [&](uint32_t loan) -> uint32_t {
                        for (const RefArg* ra : origin_args) {
                            if (ra->loan == loan) return ra->source_param;
                        }
                        for (const RefArg& ra : ref_args) {
                            if (ra.loan == loan) return ra.source_param;
                        }
                        for (const RefArg& ra : future_args) {
                            if (ra.loan == loan) return ra.source_param;
                        }
                        if (loan < loans.size()) {
                            return loans[loan].target.param_index;
                        }
                        return MIR_INVALID_ID;
                    };
                    if (explicit_from) {
                        if (!mask_has_param_bits) {
                            // `@from(static)`: no caller loan is retained.
                            mapped_loan = MIR_INVALID_ID;
                            mapped_source = MIR_INVALID_ID;
                            ambiguous_loans.clear();
                        } else if (!origin_args.empty()) {
                            // Prefer a caller-owned (non-local) candidate as
                            // the primary result loan; every selected candidate
                            // still stays live through ambiguous_loans.
                            uint32_t primary = origin_loans.front();
                            for (uint32_t loan : origin_loans) {
                                if (!loan_is_local_storage(loan)) {
                                    primary = loan;
                                    break;
                                }
                            }
                            mapped_loan = primary;
                            mapped_source = source_for_loan(primary);
                            ambiguous_loans.clear();
                            if (origin_loans.size() > 1) {
                                ambiguous_loans = origin_loans;
                            }
                        }
                        // No matching ref arg for a listed parameter: keep the
                        // legacy region fallback (conservative).
                    } else if (!origin_args.empty()) {
                        // The origin summary selects the permitted source
                        // parameters. Use that set as the candidate list rather
                        // than letting a legacy region fallback re-introduce an
                        // unlisted argument (for example a `get(&self, key)`
                        // method returning `Option<&Value>` must borrow `self`,
                        // not the transient key).
                        std::vector<uint32_t> combined;
                        auto add_unique = [&](uint32_t loan) {
                            if (loan == MIR_INVALID_ID) return;
                            if (std::find(combined.begin(), combined.end(),
                                          loan) == combined.end()) {
                                combined.push_back(loan);
                            }
                        };
                        for (uint32_t loan : origin_loans) add_unique(loan);
                        if (!combined.empty()) {
                            uint32_t primary = combined.front();
                            if (loan_is_local_storage(primary)) {
                                for (uint32_t loan : combined) {
                                    if (!loan_is_local_storage(loan)) {
                                        primary = loan;
                                        break;
                                    }
                                }
                            }
                            mapped_source = source_for_loan(primary);
                            mapped_loan = primary;
                            ambiguous_loans.clear();
                            if (combined.size() > 1) {
                                ambiguous_loans = combined;
                            }
                        }
                    }
                }
                if (call_result_origin.empty()) {
                    if (mapped_loan != MIR_INVALID_ID) {
                        call_result_origin.unite(
                            origin_mask_for_loan(mapped_loan));
                    }
                    for (uint32_t loan : ambiguous_loans) {
                        call_result_origin.unite(origin_mask_for_loan(loan));
                    }
                }
                if (!call_result_origin.empty() &&
                    inst.result_or_place != MIR_INVALID_ID) {
                    if (returns_reference) {
                        value_origin_masks[inst.result_or_place].unite(
                            call_result_origin);
                    } else if (sret_result) {
                        place_origin_masks[inst.result_or_place].unite(
                            call_result_origin);
                    } else {
                        value_origin_masks[inst.result_or_place].unite(
                            call_result_origin);
                    }
                }

                // A destructor-bearing aggregate returned from a single
                // reference argument (a borrow guard) carries that loan in its
                // place, so drop order can be checked by SAFE-LIFE-002.
                if (known && ref_args.size() == 1 &&
                    sret_result &&
                    inst.result_or_place != MIR_INVALID_ID &&
                    inst.result_or_place < function.places.size()) {
                    const TypeId result_type =
                        function.places[inst.result_or_place].type;
                    if (observes_borrow(module, result_type)) {
                        const uint32_t loan = ref_args[0].loan;
                        place_loans[inst.result_or_place] = loan;
                        loans[loan].end = lin;
                        if (ref_args[0].source_param != MIR_INVALID_ID) {
                            place_params[inst.result_or_place] =
                                ref_args[0].source_param;
                        }
                    }
                }

                // A borrowing view (`string_view`, `span`, `Chunk`) carries its
                // source as a raw pointer, so it has no reference field for the
                // ordinary tracking. Attach the source loan to the result place:
                // a reference argument (the `&self` of `to_view`) or an
                // `&raw`/address target (`span(&raw mut a[0], 3)`).
                if ((known || has_callsite_sig) &&
                    (returns_view || future_result) && !static_return &&
                    sret_result &&
                    inst.result_or_place != MIR_INVALID_ID &&
                    inst.result_or_place < function.places.size()) {
                    uint32_t view_loan = mapped_loan;
                    uint32_t view_source = mapped_source;
                    if (view_loan == MIR_INVALID_ID && !future_args.empty() &&
                        ops[0].kind() == MIROperandKind::Symbol) {
                        // `box` copies a view into an owning box; the boxed
                        // view still borrows the same referent. Do not apply
                        // this to every view-returning callee: a function
                        // such as `get_owned_parameter(view)` may copy the
                        // bytes and return a view of its own storage.
                        const std::string_view callee =
                            symbol_name_view(module, ops[0].id);
                        if (callee.find("box") != std::string_view::npos) {
                            view_loan = future_args[0].loan;
                            view_source = future_args[0].source_param;
                        }
                    }
                    const bool direct_view_result =
                        is_direct_borrow_view_type(module, mapped_result_type);
                    const bool flagged_view_result =
                        mapped_result_type != MIR_INVALID_ID &&
                        mapped_result_type < module.types.types.size() &&
                        module.types.types[mapped_result_type].contains_borrow_view;
                    if (view_loan == MIR_INVALID_ID && !future_result &&
                        !direct_view_result && !flagged_view_result &&
                        !future_args.empty()) {
                        view_loan = future_args[0].loan;
                        view_source = future_args[0].source_param;
                        if (future_args.size() > 1) {
                            for (const RefArg& fa : future_args) {
                                if (fa.loan == MIR_INVALID_ID) continue;
                                if (std::find(ambiguous_loans.begin(),
                                              ambiguous_loans.end(),
                                              fa.loan) ==
                                    ambiguous_loans.end()) {
                                    ambiguous_loans.push_back(fa.loan);
                                }
                            }
                        }
                    }
                    if (view_loan == MIR_INVALID_ID && !future_result &&
                        (direct_view_result || flagged_view_result)) {
                        for (uint16_t i = first; i < inst.operand_count; ++i) {
                            if (ops[i].kind() != MIROperandKind::Value) continue;
                            const auto at = address_targets.find(ops[i].id);
                            if (at != address_targets.end() && at->second.known) {
                                const PlaceId root = at->second.root;
                                if (root < function.places.size() &&
                                    is_borrow_view_type(
                                        module, function.places[root].type)) {
                                    // A by-value view header is not its own
                                    // storage source. Follow any recorded source
                                    // loan chain; never invent a loan rooted at
                                    // the temporary header itself.
                                    uint32_t src = MIR_INVALID_ID;
                                    PlaceId src_root = root;
                                    for (uint32_t d = 0; d < 4; ++d) {
                                        const auto pl = place_loans.find(src_root);
                                        if (pl == place_loans.end() ||
                                            pl->second >= loans.size()) {
                                            src = MIR_INVALID_ID;
                                            break;
                                        }
                                        src = pl->second;
                                        const LoanTarget& st = loans[src].target;
                                        if (!st.known) {
                                            src = MIR_INVALID_ID;
                                            break;
                                        }
                                        src_root = st.root;
                                        if (src_root >= function.places.size() ||
                                            !is_borrow_view_type(
                                                module,
                                                function.places[src_root].type)) {
                                            break;
                                        }
                                    }
                                    if (src != MIR_INVALID_ID &&
                                        !(src_root < function.places.size() &&
                                          is_borrow_view_type(
                                              module,
                                              function.places[src_root].type))) {
                                        view_loan = src;
                                        view_source = at->second.param_index;
                                        break;
                                    }
                                    continue;
                                }
                                Loan source;
                                source.target = at->second;
                                source.start = lin;
                                source.end = lin;
                                view_loan = static_cast<uint32_t>(loans.size());
                                view_source = at->second.param_index;
                                loans.push_back(std::move(source));
                                loan_defines_inst[ref.inst] = view_loan;
                                break;
                            }
                            uint32_t source_loan = MIR_INVALID_ID;
                            uint32_t source_param = MIR_INVALID_ID;
                            if (pointer_value_source(ops[i].id, source_loan, source_param)) {
                                view_loan = source_loan;
                                view_source = source_param;
                                break;
                            }
                        }
                    }
                    if (view_loan != MIR_INVALID_ID) {
                        place_loans[inst.result_or_place] = view_loan;
                        loans[view_loan].end = lin;
                        if (view_source != MIR_INVALID_ID) {
                            place_params[inst.result_or_place] = view_source;
                        }
                        if (!ambiguous_loans.empty()) {
                            place_aliases[inst.result_or_place] = ambiguous_loans;
                        }
                    }
                }

                // An aggregate that contains a reference (`Option<&T>`,
                // `Result<&T, E>`, a reference-holding struct) returned from a
                // call keeps the source loan alive exactly like a direct `&T`
                // result. The loan must follow the aggregate into the caller's
                // local: otherwise `v.get(0)` ends its shared borrow at the
                // call, `v.push(..)` is accepted, and reading the payload after
                // the reallocation is a use-after-free in safe code.
                if ((known || has_callsite_sig) && returns_reference_aggregate &&
                    !static_return && mapped_loan != MIR_INVALID_ID &&
                    inst.result_or_place != MIR_INVALID_ID) {
                    const bool result_is_place = sret_result;
                    if (result_is_place) {
                        place_loans[inst.result_or_place] = mapped_loan;
                    } else {
                        value_loans[inst.result_or_place] = mapped_loan;
                    }
                    loans[mapped_loan].end = lin;
                    if (mapped_source != MIR_INVALID_ID) {
                        if (result_is_place) {
                            place_params[inst.result_or_place] = mapped_source;
                        } else {
                            value_params[inst.result_or_place] = mapped_source;
                        }
                    }
                    if (!ambiguous_loans.empty()) {
                        if (result_is_place) {
                            place_aliases[inst.result_or_place] = ambiguous_loans;
                        } else {
                            value_aliases[inst.result_or_place] = ambiguous_loans;
                        }
                    }
                }

                // A1.27 audit-gated wrapper escape summary. Only consulted when
                // the callee carries an accepted trusted-wrapper summary; every
                // unannotated/extern/indirect call takes the exact old path.
                // NoEscape suppresses the conservative "argument may escape"
                // mark for that parameter. ReturnsScope suppresses it only when
                // the A1.1 result-loan mapping actually selected that
                // parameter's loan; otherwise the conservative escape stays.
                const bool trusted_summary =
                    callee_sig != nullptr && callee_sig->has_wrapper_summary();
                auto summary_suppresses_escape = [&](uint16_t op_index) -> bool {
                    if (!trusted_summary) return false;
                    const uint32_t pi =
                        op_index >= first
                            ? static_cast<uint32_t>(op_index - first)
                            : MIR_INVALID_ID;
                    if (pi == MIR_INVALID_ID ||
                        pi >= callee_sig->wrapper_param_escape.size()) {
                        return false;
                    }
                    const auto kind = static_cast<MIRParamEscape>(
                        callee_sig->wrapper_param_escape[pi]);
                    if (kind == MIRParamEscape::NoEscape) return true;
                    if (kind == MIRParamEscape::ReturnsScope) {
                        if (mapped_loan == MIR_INVALID_ID) return false;
                        for (const RefArg& ra : ref_args) {
                            if (ra.param_index != pi) continue;
                            if (ra.loan == mapped_loan) return true;
                            if (std::find(ambiguous_loans.begin(),
                                          ambiguous_loans.end(), ra.loan) !=
                                ambiguous_loans.end()) {
                                return true;
                            }
                        }
                        return false;
                    }
                    return false;
                };

                if (mapped_loan != MIR_INVALID_ID && returns_reference) {
                    // A free-lifetime callback can retain an alias even while
                    // it also returns one argument; keep the conservative
                    // escape mark unless the contract is fully higher-ranked
                    // or an elided (universally quantified) function pointer.
                    const bool escaped =
                        has_callsite_sig && !callsite_contracted;
                    for (uint16_t i = first; i < inst.operand_count; ++i) {
                        use_value(ops[i], lin,
                                  escaped && !summary_suppresses_escape(i));
                    }
                    const uint32_t result_id = inst.result_or_place;
                    if (sret_result && result_id < function.places.size()) {
                        place_loans[result_id] = mapped_loan;
                        if (!ambiguous_loans.empty()) {
                            place_aliases[result_id] = ambiguous_loans;
                        } else {
                            place_aliases.erase(result_id);
                        }
                        if (mapped_source != MIR_INVALID_ID) {
                            place_params[result_id] = mapped_source;
                        }
                    } else if (result_id < function.values.size()) {
                        value_loans[result_id] = mapped_loan;
                        if (!ambiguous_loans.empty()) {
                            value_aliases[result_id] = ambiguous_loans;
                        } else {
                            value_aliases.erase(result_id);
                        }
                        if (mapped_source != MIR_INVALID_ID) {
                            value_params[result_id] = mapped_source;
                        }
                    }
                    loans[mapped_loan].end = lin;
                } else if ((mapped_loan != MIR_INVALID_ID ||
                            !ambiguous_loans.empty() || static_return) &&
                           (returns_reference || returns_view ||
                            returns_reference_aggregate || future_result)) {
                    // The result loan was attached to the result place/value
                    // above (direct reference, view, aggregate wrapper, or
                    // future handle). Arguments do not escape merely because a
                    // multi-reference inferred union keeps several caller
                    // loans live through the result. An uncontracted unknown
                    // callee keeps the conservative escape mark.
                    const bool may_escape = !known && !has_callsite_sig;
                    for (uint16_t i = first; i < inst.operand_count; ++i) {
                        use_value(ops[i], lin, may_escape);
                    }
                } else if (known && (ref_args.size() <= 1 || pinned_multi)) {
                    // Known callee with no retained reference, or a multi-borrow
                    // HRTB call whose local referents are pinned until function
                    // exit. The ordinary loan ends at the call.
                    for (uint16_t i = first; i < inst.operand_count; ++i) {
                        use_value(ops[i], lin, false);
                    }
                } else {
                    // Unknown/extern callee, or an ambiguous multi-reference
                    // result: interprocedural escape is not modeled yet.
                    // An audited wrapper summary suppresses the conservative
                    // escape mark only for parameters it classifies (NoEscape,
                    // or ReturnsScope selected by result-loan mapping above).
                    for (uint16_t i = first; i < inst.operand_count; ++i) {
                        use_value(ops[i], lin,
                                  !summary_suppresses_escape(i));
                    }
                }
                break;
            }
            case MIROpcode::DynamicCall: {
                if (ops == nullptr || inst.operand_count < 3) break;
                // Mark value operands used by the dynamic call so an argument
                // loan stays live through the dispatch itself.
                for (uint16_t i = 0; i < inst.operand_count; ++i) {
                    if (ops[i].kind() == MIROperandKind::Value) {
                        use_value(ops[i], lin, false);
                    }
                }
                if (inst.result_or_place == MIR_INVALID_ID) break;
                TypeId result_type = MIR_INVALID_ID;
                if (inst.result_or_place < function.values.size()) {
                    result_type = function.values[inst.result_or_place].type;
                } else if (inst.result_or_place < function.places.size()) {
                    result_type = function.places[inst.result_or_place].type;
                }
                if (result_type == MIR_INVALID_ID ||
                    result_type >= module.types.types.size()) {
                    break;
                }
                const bool returns_ref =
                    module.types.types[result_type].kind ==
                    MIRTypeKind::Reference;
                const bool returns_view =
                    is_borrow_view_type(module, result_type);
                const bool returns_agg =
                    !returns_ref && !returns_view &&
                    is_aggregate_kind(module, result_type) &&
                    contains_reference(module, result_type);
                if (!returns_ref && !returns_view && !returns_agg) break;

                std::vector<uint32_t> candidates;
                std::vector<PlaceId> work_places;
                std::unordered_set<PlaceId> seen_places;
                auto push_place = [&](PlaceId p) {
                    if (p < function.places.size() &&
                        seen_places.insert(p).second) {
                        work_places.push_back(p);
                    }
                };
                auto add_candidate = [&](uint32_t loan) {
                    if (loan >= loans.size()) return;
                    if (std::find(candidates.begin(), candidates.end(), loan) ==
                        candidates.end()) {
                        candidates.push_back(loan);
                    }
                    if (loans[loan].target.known &&
                        loans[loan].target.root < function.places.size()) {
                        push_place(loans[loan].target.root);
                    }
                };
                auto place_of_operand = [&](const MIROperand& op) -> PlaceId {
                    if (op.kind() == MIROperandKind::Place) return op.id;
                    if (op.kind() != MIROperandKind::Value) return MIR_INVALID_ID;
                    const auto at = address_targets.find(op.id);
                    if (at != address_targets.end() && at->second.known &&
                        at->second.root < function.places.size()) {
                        return at->second.root;
                    }
                    if (op.id < function.values.size()) {
                        const uint32_t def = function.values[op.id].def_inst;
                        if (def < function.instructions.size()) {
                            const MIRInstruction& di =
                                function.instructions[def];
                            const MIROperand* dops = di.operand_count == 0
                                                         ? nullptr
                                                         : &function.operands[di.operand_offset];
                            if (dops != nullptr && di.operand_count >= 1 &&
                                di.opcode() == MIROpcode::Load &&
                                dops[0].kind() == MIROperandKind::Place) {
                                return dops[0].id;
                            }
                        }
                    }
                    return MIR_INVALID_ID;
                };
                auto seed_operand = [&](const MIROperand& op) {
                    if (op.kind() == MIROperandKind::Value) {
                        const auto vl = value_loans.find(op.id);
                        if (vl != value_loans.end()) add_candidate(vl->second);
                        const auto va = value_aliases.find(op.id);
                        if (va != value_aliases.end()) {
                            for (uint32_t alias : va->second) {
                                add_candidate(alias);
                            }
                        }
                    } else if (op.kind() == MIROperandKind::Place) {
                        const auto pl = place_loans.find(op.id);
                        if (pl != place_loans.end()) add_candidate(pl->second);
                        const auto pa = place_aliases.find(op.id);
                        if (pa != place_aliases.end()) {
                            for (uint32_t alias : pa->second) {
                                add_candidate(alias);
                            }
                        }
                    }
                    push_place(place_of_operand(op));
                };

                const PlaceId receiver_place = place_of_operand(ops[0]);
                seed_operand(ops[0]);
                for (uint16_t i = 3; i < inst.operand_count; ++i) {
                    seed_operand(ops[i]);
                }

                // The dynamic receiver may itself be a local/parameter or may
                // point at a struct carrying reference fields. A dynamic method
                // returning a borrow can alias any of those reachable origins,
                // so keep the receiver root and every reachable field loan live.
                uint32_t receiver_loan = MIR_INVALID_ID;
                if (receiver_place != MIR_INVALID_ID &&
                    receiver_place < function.places.size()) {
                    if (ops[0].kind() == MIROperandKind::Place) {
                        const auto pl = place_loans.find(receiver_place);
                        if (pl != place_loans.end()) receiver_loan = pl->second;
                    } else if (ops[0].kind() == MIROperandKind::Value) {
                        const auto vl = value_loans.find(ops[0].id);
                        if (vl != value_loans.end()) receiver_loan = vl->second;
                    }
                    if (receiver_loan == MIR_INVALID_ID) {
                        bool have_target = false;
                        for (uint32_t c : candidates) {
                            if (c < loans.size() && loans[c].target.known &&
                                loans[c].target.root == receiver_place) {
                                receiver_loan = c;
                                have_target = true;
                                break;
                            }
                        }
                        if (!have_target) {
                            Loan source;
                            source.target.root = receiver_place;
                            source.target.path =
                                function.places[receiver_place].move_path_id;
                            source.target.param_index =
                                function.places[receiver_place].param_index;
                            source.target.known = true;
                            source.start = lin;
                            source.end = lin;
                            receiver_loan =
                                static_cast<uint32_t>(loans.size());
                            loans.push_back(std::move(source));
                            candidates.push_back(receiver_loan);
                        }
                    }
                }

                while (!work_places.empty()) {
                    const PlaceId root = work_places.back();
                    work_places.pop_back();
                    const auto pl = place_loans.find(root);
                    if (pl != place_loans.end()) add_candidate(pl->second);
                    const auto pa = place_aliases.find(root);
                    if (pa != place_aliases.end()) {
                        for (uint32_t alias : pa->second) {
                            add_candidate(alias);
                        }
                    }
                    for (const auto& fl : field_loans) {
                        if (static_cast<PlaceId>(fl.first >> 32) != root) {
                            continue;
                        }
                        add_candidate(fl.second);
                    }
                    for (const auto& fs : field_place_sources) {
                        if (static_cast<PlaceId>(fs.first >> 32) != root) {
                            continue;
                        }
                        push_place(fs.second);
                    }
                }

                if (candidates.empty()) break;
                uint32_t primary =
                    receiver_loan != MIR_INVALID_ID ? receiver_loan
                                                    : candidates.front();
                if (std::find(candidates.begin(), candidates.end(), primary) ==
                    candidates.end()) {
                    candidates.insert(candidates.begin(), primary);
                }
                value_loans[inst.result_or_place] = primary;
                if (candidates.size() > 1) {
                    value_aliases[inst.result_or_place] = candidates;
                } else {
                    value_aliases.erase(inst.result_or_place);
                }
                if (loans[primary].target.param_index != MIR_INVALID_ID) {
                    value_params[inst.result_or_place] =
                        loans[primary].target.param_index;
                }
                MIROriginMask dynamic_origin;
                dynamic_origin.unite(origin_mask_for_operand(ops[0]));
                for (uint32_t c : candidates) {
                    dynamic_origin.unite(origin_mask_for_loan(c));
                }
                if (!dynamic_origin.empty()) {
                    value_origin_masks[inst.result_or_place].unite(
                        dynamic_origin);
                }
                break;
            }
            case MIROpcode::Return: {
                uint32_t loan = MIR_INVALID_ID;
                uint32_t return_param = MIR_INVALID_ID;
                PlaceId returned_place = MIR_INVALID_ID;
                if (inst.operand_count > 0) {
                    use_value(ops[0], lin, true);
                    if (ops[0].kind() == MIROperandKind::Value) {
                        const auto it = value_loans.find(ops[0].id);
                        if (it != value_loans.end()) loan = it->second;
                        const auto vp = value_params.find(ops[0].id);
                        if (vp != value_params.end()) return_param = vp->second;
                    } else if (ops[0].kind() == MIROperandKind::Place) {
                        returned_place = ops[0].id;
                        const auto it = place_loans.find(ops[0].id);
                        if (it != place_loans.end()) loan = it->second;
                        if (ops[0].id < function.places.size()) {
                            return_param = function.places[ops[0].id].param_index;
                        }
                        if (return_param == MIR_INVALID_ID) {
                            const auto pp = place_params.find(ops[0].id);
                            if (pp != place_params.end()) return_param = pp->second;
                        }
                    }
                } else {
                    // Aggregate returns use a hidden sret pointer: the value is
                    // stored to it immediately before `return` (which has no
                    // operand). Recover the source aggregate so its reference
                    // fields are checked too. `MIRFunction::sret_pointer` names
                    // the parameter; capturing lambdas place it after their
                    // hidden capture-environment pointer.
                    auto is_sret_param = [&](ValueId value) -> bool {
                        if (function.sret_pointer != MIR_INVALID_ID) {
                            return value == function.sret_pointer;
                        }
                        if (value >= function.values.size()) return false;
                        const uint32_t def = function.values[value].def_inst;
                        if (def >= function.instructions.size()) return false;
                        if (function.instructions[def].opcode() != MIROpcode::Param) {
                            return false;
                        }
                        if (function.entry_block >= function.blocks.size()) {
                            return false;
                        }
                        return def == function.blocks[function.entry_block].inst_start;
                    };
                    for (uint32_t k = lin; k-- > 0;) {
                        const MIRInstruction& prev =
                            function.instructions[order[k].inst];
                        if (is_terminator(prev.opcode())) break;
                        if (prev.opcode() != MIROpcode::Store ||
                            prev.operand_count != 2) {
                            continue;
                        }
                        const MIROperand* pops = operands_of(prev);
                        if (pops != nullptr &&
                            pops[0].kind() == MIROperandKind::Value &&
                            pops[1].kind() == MIROperandKind::Place &&
                            is_sret_param(pops[0].id)) {
                            returned_place = pops[1].id;
                            break;
                        }
                    }
                }
                // A borrowing view returned through the sret pointer carries
                // its source loan on the returned place (S4.2b view tracking).
                if (returned_place != MIR_INVALID_ID) {
                    if (loan == MIR_INVALID_ID) {
                        const auto it = place_loans.find(returned_place);
                        if (it != place_loans.end()) loan = it->second;
                    }
                    if (return_param == MIR_INVALID_ID) {
                        const auto it = place_params.find(returned_place);
                        if (it != place_params.end()) return_param = it->second;
                    }
                }

                const MIRRegionSignature* sig = nullptr;
                if (has_fn_region_sig) {
                    sig = &fn_region_sig;
                }
                bool reported = false;
                auto check_region = [&](MIRRegionId from) -> bool {
                    if (sig == nullptr || sig->return_region == MIR_INVALID_ID ||
                        from == MIR_INVALID_ID) {
                        return true;
                    }
                    if (region_outlives(*sig, from, sig->return_region)) {
                        return true;
                    }
                    report(result.diagnostics, function, function_index, order, lin,
                           "SAFE-LIFE-003",
                           "returned reference does not outlive the declared return lifetime (add a where 'a: 'b bound)");
                    return false;
                };
                auto check_param_region = [&](uint32_t param_index) -> bool {
                    if (param_index == MIR_INVALID_ID || sig == nullptr ||
                        sig->return_region == MIR_INVALID_ID ||
                        param_index >= sig->param_regions.size()) {
                        return true;
                    }
                    return check_region(sig->param_regions[param_index]);
                };

                bool return_is_reference = false;
                if (ops != nullptr && inst.operand_count > 0) {
                    TypeId rt = MIR_INVALID_ID;
                    if (ops[0].kind() == MIROperandKind::Value &&
                        ops[0].id < function.values.size()) {
                        rt = function.values[ops[0].id].type;
                    } else if (ops[0].kind() == MIROperandKind::Place &&
                               ops[0].id < function.places.size()) {
                        rt = function.places[ops[0].id].type;
                    }
                    return_is_reference =
                        rt < module.types.types.size() &&
                        module.types.types[rt].kind == MIRTypeKind::Reference;
                }
                auto storage_is_local = [&](MIRStorageClass sc) {
                    return sc == MIRStorageClass::Local ||
                           sc == MIRStorageClass::Temporary ||
                           sc == MIRStorageClass::FrameField ||
                           sc == MIRStorageClass::FramePtr;
                };
                auto is_view_header_type = [&](TypeId t) {
                    if (is_direct_borrow_view_type(module, t)) return true;
                    if (!is_borrow_view_type(module, t)) return false;
                    return true;
                };
                auto is_variant_type = [&](TypeId t) {
                    return t != MIR_INVALID_ID &&
                           t < module.types.types.size() &&
                           module.types.types[t].kind == MIRTypeKind::Variant;
                };
                auto view_header_proxy_for = [&](uint32_t lid) -> bool {
                    if (return_is_reference || lid >= loans.size()) {
                        return false;
                    }
                    const LoanTarget& t = loans[lid].target;
                    if (!t.known || t.root >= function.places.size()) {
                        return false;
                    }
                    auto source_leads_out = [&](PlaceId start) -> bool {
                        bool local_leaf = false;
                        bool found_out = false;
                        bool header_proxy = false;
                        PlaceId work[16];
                        uint32_t work_count = 0;
                        work[work_count++] = start;
                        for (uint32_t wi = 0; wi < work_count; ++wi) {
                            const PlaceId cur = work[wi];
                            if (cur >= function.places.size()) {
                                found_out = true;
                                continue;
                            }
                            const TypeId ct = function.places[cur].type;
                            const auto sc = static_cast<MIRStorageClass>(
                                function.places[cur].storage_class);
                            if (!storage_is_local(sc)) {
                                found_out = true;
                                continue;
                            }
                            bool had_link = false;
                            auto follow_loan = [&](uint32_t src_loan) {
                                if (src_loan >= loans.size()) return;
                                const LoanTarget& st =
                                    loans[src_loan].target;
                                if (!st.known) return;
                                had_link = true;
                                if (st.root >=
                                    function.places.size()) {
                                    found_out = true;
                                    return;
                                }
                                if (st.root == cur) {
                                    local_leaf = true;
                                    return;
                                }
                                if (work_count < 16) {
                                    work[work_count++] = st.root;
                                } else {
                                    local_leaf = true;
                                }
                            };
                            const auto pl = place_loans.find(cur);
                            if (pl != place_loans.end() &&
                                pl->second != lid) {
                                follow_loan(pl->second);
                            }
                            for (const auto& fl : field_loans) {
                                if (static_cast<PlaceId>(fl.first >> 32) !=
                                    cur) continue;
                                follow_loan(fl.second);
                            }
                            for (const auto& el : element_loans) {
                                if (static_cast<PlaceId>(el.first >> 32) !=
                                    cur) continue;
                                follow_loan(el.second);
                            }
                            for (const auto& el : element_all_loans) {
                                if (static_cast<PlaceId>(el.first >> 32) !=
                                    cur) continue;
                                follow_loan(el.second);
                            }
                            for (const auto& fs : field_place_sources) {
                                if (static_cast<PlaceId>(fs.first >> 32) !=
                                    cur) continue;
                                if (fs.second < function.places.size() &&
                                    work_count < 16) {
                                    had_link = true;
                                    work[work_count++] = fs.second;
                                }
                            }
                            for (const auto& es : element_place_sources) {
                                if (static_cast<PlaceId>(es.first >> 32) !=
                                    cur) continue;
                                if (es.second < function.places.size() &&
                                    work_count < 16) {
                                    had_link = true;
                                    work[work_count++] = es.second;
                                }
                            }
                            if (had_link) continue;
                            if (is_view_header_type(ct) &&
                                !is_variant_type(ct)) {
                                header_proxy = true;
                            } else {
                                local_leaf = true;
                            }
                        }
                        if (local_leaf) return false;
                        return found_out || header_proxy;
                    };
                    return source_leads_out(t.root);
                };
                if (loan != MIR_INVALID_ID && loan < loans.size()) {
                    const LoanTarget& target = loans[loan].target;
                    if (target.known && target.root < function.places.size()) {
                        const auto sc = static_cast<MIRStorageClass>(
                            function.places[target.root].storage_class
                        );
                        const bool view_header_proxy =
                            view_header_proxy_for(loan);
                        if (!view_header_proxy &&
                            (sc == MIRStorageClass::Local ||
                             sc == MIRStorageClass::Temporary ||
                             sc == MIRStorageClass::FrameField ||
                             sc == MIRStorageClass::FramePtr)) {
                            report(result.diagnostics, function, function_index,
                                   order, lin, "SAFE-LIFE-001",
                                   "returning a reference to a local that does not outlive the function");
                            reported = true;
                        }
                        if (target.param_index != MIR_INVALID_ID) {
                            return_param = target.param_index;
                        }
                    }
                }
                // A reference read from an aggregate parameter's field has its
                // own declared region (S4.2b); prefer it over the parameter's
                // single region.
                const bool has_field_region =
                    loan != MIR_INVALID_ID && loan < loans.size() &&
                    loans[loan].region != MIR_INVALID_ID;
                if (!reported && has_field_region) {
                    if (!check_region(loans[loan].region)) {
                        reported = true;
                    }
                }
                if (!reported && !has_field_region &&
                    !check_param_region(return_param)) {
                    reported = true;
                }
                // An ambiguous result may come from any candidate argument.
                if (!reported && !has_field_region && ops != nullptr &&
                    inst.operand_count > 0 &&
                    ops[0].kind() == MIROperandKind::Value) {
                    const auto al = value_aliases.find(ops[0].id);
                    if (al != value_aliases.end()) {
                        for (uint32_t alias : al->second) {
                            if (alias >= loans.size()) continue;
                            const uint32_t alias_param =
                                loans[alias].target.param_index;
                            if (alias_param != MIR_INVALID_ID &&
                                !check_param_region(alias_param)) {
                                reported = true;
                                break;
                            }
                        }
                    }
                }
                // S4.6a: references and borrowed view payloads stored in
                // fields/elements of a returned aggregate escape with it.
                if (!reported && returned_place != MIR_INVALID_ID) {
                    auto loan_targets_local = [&](uint32_t l) -> bool {
                        if (l >= loans.size()) return false;
                        const LoanTarget& target = loans[l].target;
                        if (!target.known ||
                            target.root >= function.places.size()) {
                            return false;
                        }
                        const auto sc = static_cast<MIRStorageClass>(
                            function.places[target.root].storage_class);
                        if (view_header_proxy_for(l)) return false;
                        return sc == MIRStorageClass::Local ||
                               sc == MIRStorageClass::Temporary ||
                               sc == MIRStorageClass::FrameField ||
                               sc == MIRStorageClass::FramePtr;
                    };
                    auto scan_returned = [&](auto&& self, PlaceId base,
                                             uint32_t depth) -> bool {
                        if (depth > 16) return false;
                        const auto pl = place_loans.find(base);
                        if (pl != place_loans.end() &&
                            loan_targets_local(pl->second)) {
                            return true;
                        }
                        const auto pal = place_aliases.find(base);
                        if (pal != place_aliases.end()) {
                            for (uint32_t l : pal->second) {
                                if (loan_targets_local(l)) return true;
                            }
                        }
                        for (const auto& fl : field_loans) {
                            if (static_cast<PlaceId>(fl.first >> 32) != base) continue;
                            if (loan_targets_local(fl.second)) return true;
                        }
                        for (const auto& el : element_loans) {
                            if (static_cast<PlaceId>(el.first >> 32) != base) continue;
                            if (loan_targets_local(el.second)) return true;
                        }
                        for (const auto& al : element_all_loans) {
                            if (static_cast<PlaceId>(al.first >> 32) != base) continue;
                            if (loan_targets_local(al.second)) return true;
                        }
                        for (const auto& fs : field_place_sources) {
                            if (static_cast<PlaceId>(fs.first >> 32) != base) continue;
                            if (self(self, fs.second, depth + 1)) return true;
                        }
                        for (const auto& es : element_place_sources) {
                            if (static_cast<PlaceId>(es.first >> 32) != base) continue;
                            if (self(self, es.second, depth + 1)) return true;
                        }
                        return false;
                    };
                    if (scan_returned(scan_returned, returned_place, 0)) {
                        report(result.diagnostics, function, function_index,
                               order, lin, "SAFE-LIFE-001",
                               "returning a reference to a local that does not outlive the function");
                        reported = true;
                    }
                }
                if (!reported && returned_place != MIR_INVALID_ID) {
                    for (const auto& fp : field_params) {
                        if (static_cast<PlaceId>(fp.first >> 32) !=
                            returned_place) {
                            continue;
                        }
                        const auto lit = field_loans.find(fp.first);
                        if (lit != field_loans.end() && lit->second < loans.size() &&
                            loans[lit->second].region != MIR_INVALID_ID) {
                            if (!check_region(loans[lit->second].region)) {
                                reported = true;
                                break;
                            }
                            continue;
                        }
                        if (!check_param_region(fp.second)) {
                            reported = true;
                            break;
                        }
                    }
                }

                // A1.1 origin contract enforcement. Local-root origins are
                // always a SAFE-LIFE-001 escape; `@from(...)` / inferred-union
                // contracts must contain the returned origin.
                MIROriginMask returned_origin_mask;
                if (ops != nullptr && inst.operand_count > 0) {
                    returned_origin_mask.unite(origin_mask_for_operand(ops[0]));
                    if (ops[0].kind() == MIROperandKind::Value) {
                        const auto al = value_aliases.find(ops[0].id);
                        if (al != value_aliases.end()) {
                            for (uint32_t alias : al->second) {
                                returned_origin_mask.unite(
                                    origin_mask_for_loan(alias));
                            }
                        }
                    } else if (ops[0].kind() == MIROperandKind::Place) {
                        const auto al = place_aliases.find(ops[0].id);
                        if (al != place_aliases.end()) {
                            for (uint32_t alias : al->second) {
                                returned_origin_mask.unite(
                                    origin_mask_for_loan(alias));
                            }
                        }
                    }
                }
                if (loan != MIR_INVALID_ID) {
                    returned_origin_mask.unite(origin_mask_for_loan(loan));
                }
                if (return_param != MIR_INVALID_ID) {
                    returned_origin_mask.set(origin_param_bit(return_param));
                }
                if (returned_place != MIR_INVALID_ID) {
                    const auto po = place_origin_masks.find(returned_place);
                    if (po != place_origin_masks.end()) {
                        returned_origin_mask.unite(po->second);
                    }
                    const auto pl = place_loans.find(returned_place);
                    if (pl != place_loans.end()) {
                        returned_origin_mask.unite(origin_mask_for_loan(pl->second));
                    }
                    const auto pp = place_params.find(returned_place);
                    if (pp != place_params.end()) {
                        returned_origin_mask.set(origin_param_bit(pp->second));
                    }
                    for (const auto& fp : field_params) {
                        if (static_cast<PlaceId>(fp.first >> 32) !=
                            returned_place) {
                            continue;
                        }
                        returned_origin_mask.set(origin_param_bit(fp.second));
                    }
                    for (const auto& fl : field_loans) {
                        if (static_cast<PlaceId>(fl.first >> 32) !=
                            returned_place) {
                            continue;
                        }
                        returned_origin_mask.unite(
                            origin_mask_for_loan(fl.second));
                    }
                }
                if (has_fn_region_sig &&
                    fn_region_sig.origin_contract == MIROriginContract::ExplicitFrom &&
                    !returned_origin_mask.empty()) {
                    const uint32_t local_base =
                        origin_local_base(origin_param_count);
                    bool has_local_origin = false;
                    const auto& words = returned_origin_mask.words();
                    for (size_t wi = 0; wi < words.size(); ++wi) {
                        uint64_t word = words[wi];
                        const uint32_t word_base =
                            static_cast<uint32_t>(wi * 64);
                        if (word_base + 64 <= local_base) continue;
                        if (word_base < local_base) {
                            word &= (~0ull << (local_base - word_base));
                        }
                        if (word != 0) {
                            has_local_origin = true;
                            break;
                        }
                    }
                    // Local-root escapes are owned by the existing
                    // SAFE-LIFE-001 loan/field checks; only unlisted
                    // non-local origins violate the @from contract here.
                    if (!has_local_origin &&
                        !returned_origin_mask.subset_of(
                            fn_region_sig.return_origin_mask)) {
                        report(result.diagnostics, function, function_index,
                               order, lin, "SAFE-ORIGIN-009",
                               "returned reference origin is not permitted by the declared @from return-origin contract");
                        reported = true;
                    }
                }
                break;
            }
            default:
                break;
        }
    }

    // ── CFG liveness over loans (S4.4b) ────────────────────────────────────
    const uint32_t nloans = static_cast<uint32_t>(loans.size());
    // Dense word bitsets: a loan-liveness query used to be a fresh
    // vector<bool> per block per fixed-point iteration, which made large
    // straight-line functions (thousands of loans and blocks, e.g. a
    // generated caller) O(blocks * loans) with allocation churn. Keeping the
    // rows as 64-bit words makes the same exact dataflow cheap.
    const uint32_t loan_words = (nloans + 63u) / 64u;
    std::vector<std::vector<uint64_t>> block_use(
        nblocks, std::vector<uint64_t>(loan_words, 0)
    );
    std::vector<std::vector<uint64_t>> block_def(
        nblocks, std::vector<uint64_t>(loan_words, 0)
    );
    auto bit_set = [](std::vector<uint64_t>& row, uint32_t index) {
        row[index >> 6] |= (uint64_t{1} << (index & 63u));
    };
    auto inst_range_end = [&](const MIRBlock& block) -> uint32_t {
        uint32_t end = block.inst_start + block.inst_count;
        if (end < function.instructions.size() &&
            is_terminator(function.instructions[end].opcode())) {
            return end + 1;
        }
        return end;
    };
    for (uint32_t b = 0; b < nblocks; ++b) {
        const MIRBlock& block = function.blocks[b];
        if (block.inst_start == MIR_INVALID_ID) continue;
        const uint32_t end = inst_range_end(block);
        // Upward-exposed uses: a use only contributes to live-in when the loan
        // has not been defined earlier in this block (standard gen/kill). This
        // matters for loop bodies whose blocks define and use the same loan.
        std::vector<bool> defined_in_block(nloans, false);
        for (uint32_t ii = block.inst_start; ii < end && ii < function.instructions.size(); ++ii) {
            const MIRInstruction& inst = function.instructions[ii];
            const MIROperand* ops = inst.operand_count == 0
                                        ? nullptr
                                        : &function.operands[inst.operand_offset];
            for (uint16_t i = 0; ops != nullptr && i < inst.operand_count; ++i) {
                if (ops[i].kind() == MIROperandKind::Place &&
                    inst.opcode() == MIROpcode::Call &&
                    ops[i].id < function.places.size() &&
                    (is_future_handle_type(module,
                                           function.places[ops[i].id].type) ||
                     is_direct_borrow_view_type(
                         module, function.places[ops[i].id].type))) {
                    // A by-value call argument reads the view/future stored in
                    // that place. Without this, a borrowing view or FutureHandle
                    // local can be considered dead at its source's later use,
                    // allowing safe code to mutate the source and then read
                    // dangling view bytes. Restrict this to Call operands:
                    // treating every place operand as a use over-approximates
                    // ordinary borrows (and caused false SAFE-BORROW-001 hits in
                    // the test launcher).
                    const auto pit = place_loans.find(ops[i].id);
                    if (pit != place_loans.end() && pit->second < nloans &&
                        !defined_in_block[pit->second]) {
                        bit_set(block_use[b], pit->second);
                    }
                    const auto pal = place_aliases.find(ops[i].id);
                    if (pal != place_aliases.end()) {
                        for (uint32_t alias : pal->second) {
                            if (alias < nloans && !defined_in_block[alias]) {
                                bit_set(block_use[b], alias);
                            }
                        }
                    }
                }
                if (ops[i].kind() != MIROperandKind::Value) continue;
                const auto it = value_loans.find(ops[i].id);
                if (it != value_loans.end() && it->second < nloans &&
                    !defined_in_block[it->second]) {
                    bit_set(block_use[b], it->second);
                }
                const auto al = value_aliases.find(ops[i].id);
                if (al != value_aliases.end()) {
                    for (uint32_t alias : al->second) {
                        if (alias < nloans && !defined_in_block[alias]) {
                            bit_set(block_use[b], alias);
                        }
                    }
                }
            }
            // Reading a reference local is a use of its loan even when the
            // loaded value is discarded.
            if (inst.opcode() == MIROpcode::Load && ops != nullptr &&
                ops[0].kind() == MIROperandKind::Place) {
                const auto it = place_loans.find(ops[0].id);
                if (it != place_loans.end() && it->second < nloans &&
                    !defined_in_block[it->second]) {
                    bit_set(block_use[b], it->second);
                }
                const auto pal = place_aliases.find(ops[0].id);
                if (pal != place_aliases.end()) {
                    for (uint32_t alias : pal->second) {
                        if (alias < nloans && !defined_in_block[alias]) {
                            bit_set(block_use[b], alias);
                        }
                    }
                }
                if (inst.operand_count >= 2 && ops[1].kind() == MIROperandKind::Constant) {
                    const auto fit = field_loans.find(field_key(ops[0].id, ops[1].id));
                    if (fit != field_loans.end() && fit->second < nloans &&
                        !defined_in_block[fit->second]) {
                        bit_set(block_use[b], fit->second);
                    }
                }
                if (inst.operand_count >= 2 && ops[1].kind() == MIROperandKind::Value) {
                    uint64_t index = 0;
                    if (constant_index(module, ops[1].id, function, index) &&
                        index <= 0xFFFFFFFFull) {
                        const auto eit = element_loans.find(
                            element_key(ops[0].id, static_cast<uint32_t>(index)));
                        if (eit != element_loans.end() && eit->second < nloans &&
                            !defined_in_block[eit->second]) {
                            bit_set(block_use[b], eit->second);
                        }
                    }
                    for (const auto& al : element_all_loans) {
                        if (static_cast<PlaceId>(al.first >> 32) != ops[0].id) continue;
                        if (al.second < nloans && !defined_in_block[al.second]) {
                            bit_set(block_use[b], al.second);
                        }
                    }
                }
            }
            // Moving or taking the address of a local/aggregate that carries a
            // borrow (for example a FutureHandle passed to an executor or a
            // string_view/span passed to a method) keeps its origin loans live
            // through the use.
            if (ops != nullptr && inst.operand_count >= 1 &&
                ops[0].kind() == MIROperandKind::Place &&
                ops[0].id < function.places.size() &&
                (contains_future_handle_type(
                     module, function.places[ops[0].id].type) ||
                 is_direct_borrow_view_type(
                     module, function.places[ops[0].id].type)) &&
                (inst.opcode() == MIROpcode::AddressOf ||
                 inst.opcode() == MIROpcode::MoveOut)) {
                const auto it = place_loans.find(ops[0].id);
                if (it != place_loans.end() && it->second < nloans &&
                    !defined_in_block[it->second]) {
                    bit_set(block_use[b], it->second);
                }
                const auto pal = place_aliases.find(ops[0].id);
                if (pal != place_aliases.end()) {
                    for (uint32_t alias : pal->second) {
                        if (alias < nloans && !defined_in_block[alias]) {
                            bit_set(block_use[b], alias);
                        }
                    }
                }
            }
            // A field/element projection of a reference or borrowed-view
            // payload reads the loan stored in that field/element.
            if ((inst.opcode() == MIROpcode::FieldAddr ||
                 inst.opcode() == MIROpcode::IndexAddr) &&
                ops != nullptr && inst.operand_count >= 2) {
                PlaceId root = MIR_INVALID_ID;
                if (ops[0].kind() == MIROperandKind::Place) {
                    root = ops[0].id;
                } else if (ops[0].kind() == MIROperandKind::Value) {
                    const auto at = address_targets.find(ops[0].id);
                    if (at != address_targets.end() && at->second.known) {
                        root = at->second.root;
                    }
                }
                if (root != MIR_INVALID_ID) {
                    auto mark_use_loan = [&](uint32_t l) {
                        if (l < nloans && !defined_in_block[l]) {
                            bit_set(block_use[b], l);
                        }
                    };
                    if (inst.opcode() == MIROpcode::FieldAddr &&
                        ops[1].kind() == MIROperandKind::Constant) {
                        const auto fit =
                            field_loans.find(field_key(root, ops[1].id));
                        if (fit != field_loans.end()) mark_use_loan(fit->second);
                    } else if (inst.opcode() == MIROpcode::IndexAddr) {
                        uint64_t index = 0;
                        if (ops[1].kind() == MIROperandKind::Value &&
                            constant_index(module, ops[1].id, function,
                                           index) &&
                            index <= 0xFFFFFFFFull) {
                            const auto eit = element_loans.find(element_key(
                                root, static_cast<uint32_t>(index)));
                            if (eit != element_loans.end()) {
                                mark_use_loan(eit->second);
                            }
                        } else {
                            for (const auto& el : element_loans) {
                                if (static_cast<PlaceId>(el.first >> 32) == root) {
                                    mark_use_loan(el.second);
                                }
                            }
                        }
                    }
                    const auto pit = place_loans.find(root);
                    if (pit != place_loans.end()) mark_use_loan(pit->second);
                    const auto pal = place_aliases.find(root);
                    if (pal != place_aliases.end()) {
                        for (uint32_t alias : pal->second) {
                            mark_use_loan(alias);
                        }
                    }
                }
            }
            // Definitions kill liveness before them; record after the uses.
            if ((inst.opcode() == MIROpcode::Borrow ||
                 inst.opcode() == MIROpcode::BorrowMut) &&
                inst.result_or_place != MIR_INVALID_ID) {
                const auto it = value_loans.find(inst.result_or_place);
                if (it != value_loans.end() && it->second < nloans) {
                    bit_set(block_def[b], it->second);
                    defined_in_block[it->second] = true;
                }
            }
            const uint32_t defined_loan =
                ii < loan_defines_inst.size() ? loan_defines_inst[ii] : MIR_INVALID_ID;
            if (defined_loan < nloans) {
                bit_set(block_def[b], defined_loan);
                defined_in_block[defined_loan] = true;
            }
        }
    }

    // Path-scoped escape state (S4.5). Escape events are monotone along a
    // forward path: a loan passed to an unmodeled callee or returned in one
    // branch must not disable checks in a sibling branch. Forward dataflow
    // computes the escaped-loan set at each block entry; the backward walk
    // removes a block's first escape event as it crosses that instruction.
    std::vector<uint64_t> escaped_now;
    std::vector<std::vector<uint64_t>> escape_in;
    std::vector<std::vector<uint64_t>> escape_out;
    std::vector<std::vector<uint64_t>> block_event_escape;
    if (!escape_events.empty()) {
        block_event_escape.assign(
            nblocks, std::vector<uint64_t>(loan_words, 0));
        std::unordered_set<uint64_t> seen_event;
        for (const EscapeEvent& ev : escape_events) {
            if (ev.block >= nblocks || ev.loan >= nloans) continue;
            const uint64_t key =
                (static_cast<uint64_t>(ev.block) << 32) |
                static_cast<uint64_t>(ev.loan);
            if (!seen_event.insert(key).second) continue;
            bit_set(block_event_escape[ev.block], ev.loan);
        }
        std::vector<std::vector<BlockId>> predecessors(nblocks);
        for (uint32_t b = 0; b < nblocks; ++b) {
            for (BlockId succ : successors[b]) {
                if (succ < nblocks) predecessors[succ].push_back(b);
            }
        }
        escape_in.assign(nblocks, std::vector<uint64_t>(loan_words, 0));
        escape_out.assign(nblocks, std::vector<uint64_t>(loan_words, 0));
        bool escape_changed = true;
        while (escape_changed) {
            escape_changed = false;
            for (uint32_t b = 0; b < nblocks; ++b) {
                std::vector<uint64_t> new_in(loan_words, 0);
                for (BlockId pred : predecessors[b]) {
                    if (pred >= nblocks) continue;
                    const std::vector<uint64_t>& pred_out = escape_out[pred];
                    for (uint32_t w = 0; w < loan_words; ++w) {
                        new_in[w] |= pred_out[w];
                    }
                }
                std::vector<uint64_t> new_out(loan_words, 0);
                for (uint32_t w = 0; w < loan_words; ++w) {
                    new_out[w] =
                        new_in[w] | block_event_escape[b][w];
                }
                if (new_in != escape_in[b] || new_out != escape_out[b]) {
                    escape_in[b] = std::move(new_in);
                    escape_out[b] = std::move(new_out);
                    escape_changed = true;
                }
            }
        }
    }

    // Proper DFS back-edge detection (an edge to a block on the current DFS
    // stack). Block ids alone are not layout/topological order, so an
    // `edge to a lower id` test produces false loops at merge blocks.
    bool has_back_edge = false;
    {
        std::vector<uint8_t> color(nblocks, 0); // 0 unvisited, 1 on stack, 2 done
        struct DfsFrame { uint32_t node; size_t next; };
        std::vector<DfsFrame> stack;
        for (uint32_t start = 0; start < nblocks && !has_back_edge; ++start) {
            if (color[start] != 0) continue;
            color[start] = 1;
            stack.push_back({start, 0});
            while (!stack.empty()) {
                DfsFrame& f = stack.back();
                const std::vector<BlockId>& out = successors[f.node];
                if (f.next >= out.size()) {
                    color[f.node] = 2;
                    stack.pop_back();
                    continue;
                }
                const BlockId succ = out[f.next++];
                if (succ >= nblocks) continue;
                if (color[succ] == 1) {
                    has_back_edge = true;
                    break;
                }
                if (color[succ] == 0) {
                    color[succ] = 1;
                    stack.push_back({succ, 0});
                }
            }
        }
    }

    std::vector<std::vector<uint64_t>> live_in(
        nblocks, std::vector<uint64_t>(loan_words, 0)
    );
    std::vector<std::vector<uint64_t>> live_out(
        nblocks, std::vector<uint64_t>(loan_words, 0)
    );
    std::vector<uint64_t> out_bits(loan_words, 0);
    std::vector<uint64_t> in_bits(loan_words, 0);
    bool changed = true;
    while (changed) {
        changed = false;
        for (uint32_t b = 0; b < nblocks; ++b) {
            std::fill(out_bits.begin(), out_bits.end(), 0);
            for (BlockId succ : successors[b]) {
                if (succ >= nblocks) continue;
                const std::vector<uint64_t>& succ_in = live_in[succ];
                for (uint32_t w = 0; w < loan_words; ++w) {
                    out_bits[w] |= succ_in[w];
                }
            }
            const std::vector<uint64_t>& use = block_use[b];
            const std::vector<uint64_t>& def = block_def[b];
            for (uint32_t w = 0; w < loan_words; ++w) {
                in_bits[w] = use[w] | (out_bits[w] & ~def[w]);
            }
            if (in_bits != live_in[b] || out_bits != live_out[b]) {
                live_in[b] = in_bits;
                live_out[b] = out_bits;
                changed = true;
            }
        }
    }

    // A loan is a conflict/storage-dead candidate when its bit is live in the
    // current block or it was explicitly pinned live. Precompute the pinned
    // bitset once so the backward walk only visits set bits instead of
    // scanning every loan in the function at each StorageDead/move/borrow.
    std::vector<uint64_t> pinned_bits(loan_words, 0);
    for (uint32_t l = 0; l < nloans; ++l) {
        if (loans[l].pinned_live) {
            pinned_bits[l >> 6] |= (uint64_t{1} << (l & 63u));
        }
    }
    auto active_bits = [&](const std::vector<uint64_t>& live, uint32_t wi) {
        return live[wi] | pinned_bits[wi];
    };
    auto low_index = [](uint64_t bits) {
        uint32_t index = 0;
        while ((bits & uint64_t{1}) == 0) {
            bits >>= 1;
            ++index;
        }
        return index;
    };

    auto target_from_address = [&](const MIROperand& op, LoanTarget& out) -> bool {
        if (op.kind() != MIROperandKind::Value) return false;
        const auto at = address_targets.find(op.id);
        if (at != address_targets.end()) {
            out = at->second;
            return out.known;
        }
        const auto lt = value_loans.find(op.id);
        if (lt != value_loans.end() && lt->second < loans.size()) {
            out = loans[lt->second].target;
            return out.known;
        }
        return false;
    };

    // Walk each block backwards from live_out so a conflict/move is only
    // reported while a loan is actually live at that instruction.
    for (uint32_t b = 0; b < nblocks; ++b) {
        const MIRBlock& block = function.blocks[b];
        if (block.inst_start == MIR_INVALID_ID) continue;
        std::vector<uint64_t> live = live_out[b];
        auto live_set = [&](uint32_t index) {
            if (index < nloans) live[index >> 6] |= (uint64_t{1} << (index & 63u));
        };
        auto live_clear = [&](uint32_t index) {
            if (index < nloans) live[index >> 6] &= ~(uint64_t{1} << (index & 63u));
        };
        const bool block_has_escapes = !escape_events.empty();
        if (block_has_escapes) {
            // Per-block CFG escape state: includes escapes reaching this block
            // from predecessors and escapes occurring anywhere in this block.
            // Keeping the whole block in one state preserves the established
            // same-block call-argument behavior (e.g. `s.try_append(&s)`)
            // while preventing a branch-local escape from disabling checks in
            // sibling/join blocks.
            escaped_now.assign(loan_words, 0);
            for (uint32_t w = 0; w < loan_words; ++w) {
                escaped_now[w] =
                    escape_in[b][w] | block_event_escape[b][w];
            }
        }
        auto point_escaped = [&](uint32_t loan) -> bool {
            if (loan >= nloans) return false;
            if (loans[loan].escaped) return true;
            if (!block_has_escapes) return false;
            return ((escaped_now[loan >> 6] >> (loan & 63u)) & 1u) != 0;
        };
        // The terminator is the last element of the range; include its uses.
        uint32_t end = inst_range_end(block);
        for (uint32_t ii = end; ii-- > block.inst_start;) {
            if (ii >= function.instructions.size()) continue;
            const MIRInstruction& inst = function.instructions[ii];
            const MIROperand* ops = inst.operand_count == 0
                                        ? nullptr
                                        : &function.operands[inst.operand_offset];
            // A local's storage ends while a loan that refers to it is still
            // live: the reference outlives its referent (S4.4c).
            if (inst.opcode() == MIROpcode::StorageDead && ops != nullptr &&
                ops[0].kind() == MIROperandKind::Place) {
                bool reported_storage = false;
                for (uint32_t wi = 0; wi < loan_words && !reported_storage; ++wi) {
                    uint64_t bits = active_bits(live, wi);
                    while (bits != 0) {
                        const uint32_t l = wi * 64u + low_index(bits);
                        bits &= bits - 1;
                        if (l >= nloans || point_escaped(l) ||
                            !loans[l].target.known) continue;
                        if (loans[l].frame_loan) continue; // frame storage owns the view
                        if (loans[l].target.root != ops[0].id) continue;
                        report(result.diagnostics, function, function_index, order,
                               linear_of(b, ii), "SAFE-LIFE-002",
                               "a borrow is still live when the storage of the local it refers to ends");
                        reported_storage = true;
                        break;
                    }
                }
            }

            // Move/drop while a live loan targets an overlapping place.
            PlaceId moved_place = MIR_INVALID_ID;
            LoanTarget moved_target;
            bool have_moved_target = false;
            bool moved_is_store_overwrite = false;
            auto set_moved_value_target = [&](const MIROperand& op) {
                if (op.kind() != MIROperandKind::Value) return;
                const auto at = address_targets.find(op.id);
                if (at != address_targets.end() && at->second.known) {
                    moved_target = at->second;
                    have_moved_target = true;
                }
            };
            switch (inst.opcode()) {
                case MIROpcode::MoveInit:
                    if (inst.operand_count >= 2 && ops != nullptr &&
                        ops[1].kind() == MIROperandKind::Place) {
                        moved_place = ops[1].id;
                    }
                    break;
                case MIROpcode::MoveOut:
                    if (ops != nullptr && ops[0].kind() == MIROperandKind::Place &&
                        !(ops[0].id < function.places.size() &&
                          mir_type_is_copy(module.types,
                                           function.places[ops[0].id].type))) {
                        moved_place = ops[0].id;
                    } else if (ops != nullptr &&
                               ops[0].kind() == MIROperandKind::Value &&
                               !(ops[0].id < function.values.size() &&
                                 mir_type_is_copy(module.types,
                                                  function.values[ops[0].id].type))) {
                        set_moved_value_target(ops[0]);
                    }
                    break;
                case MIROpcode::Drop:
                case MIROpcode::Destroy:
                    if (ops != nullptr && ops[0].kind() == MIROperandKind::Place) {
                        moved_place = ops[0].id;
                    }
                    break;
                case MIROpcode::Store:
                    if (inst.operand_count == 2 &&
                        ops[1].kind() == MIROperandKind::Place) {
                        moved_place = ops[1].id;
                    } else if (ops != nullptr &&
                               inst.operand_count >= 3 &&
                               ops[0].kind() == MIROperandKind::Place &&
                               ops[0].id < function.places.size()) {
                        // Overwriting a non-copy field/element of an aggregate
                        // drops the previous value there; treat it as a move
                        // of that projected sub-place so an owner mutation
                        // while a variant/aggregate view payload is live is
                        // rejected.
                        LoanTarget overwritten;
                        overwritten.root = ops[0].id;
                        overwritten.path =
                            function.places[ops[0].id].move_path_id;
                        overwritten.known = true;
                        TypeId stored_type = MIR_INVALID_ID;
                        if (ops[1].kind() == MIROperandKind::Constant) {
                            const TypeId bt =
                                function.places[ops[0].id].type;
                            const uint32_t fi = field_index_for_constant(
                                module, module.types, bt, ops[1].id);
                            overwritten.projections.push_back({fi, false});
                            if (fi != MIR_INVALID_ID) {
                                const MIRFieldInfo* info =
                                    module.types.field_of(bt, fi);
                                if (info != nullptr) stored_type = info->type;
                            }
                        } else if (ops[1].kind() == MIROperandKind::Value) {
                            uint64_t index = 0;
                            if (constant_index(module, ops[1].id, function,
                                               index)) {
                                overwritten.projections.push_back(
                                    {static_cast<uint32_t>(index), true});
                            } else {
                                overwritten.projections.push_back(
                                    {MIR_INVALID_ID, true});
                            }
                            const TypeId bt =
                                function.places[ops[0].id].type;
                            if (bt != MIR_INVALID_ID &&
                                bt < module.types.types.size() &&
                                module.types.types[bt].kind ==
                                    MIRTypeKind::Array) {
                                stored_type = module.types.types[bt].element;
                            }
                        }
                        if (stored_type != MIR_INVALID_ID &&
                            !mir_type_is_copy(module.types, stored_type)) {
                            moved_target = overwritten;
                            have_moved_target = true;
                            moved_is_store_overwrite = true;
                        }
                    }
                    break;
                default:
                    break;
            }
            if (moved_place != MIR_INVALID_ID && moved_place < function.places.size()) {
                LoanTarget moved;
                moved.root = moved_place;
                moved.path = function.places[moved_place].move_path_id;
                moved.known = true;
                moved_target = moved;
                have_moved_target = true;
            }
            if (have_moved_target) {
                const uint32_t moved_linear = linear_of(b, ii);
                bool reported_move = false;
                for (uint32_t wi = 0; wi < loan_words && !reported_move; ++wi) {
                    uint64_t bits = active_bits(live, wi);
                    while (bits != 0) {
                        const uint32_t l = wi * 64u + low_index(bits);
                        bits &= bits - 1;
                        if (l >= nloans || point_escaped(l) ||
                            !loans[l].target.known) continue;
                        if (!has_back_edge && loans[l].end != MIR_INVALID_ID &&
                            loans[l].end < moved_linear) {
                            continue;
                        }
                        if (moved_is_store_overwrite &&
                            loans[l].start != MIR_INVALID_ID &&
                            loans[l].start > moved_linear) {
                            continue;
                        }

                        bool overlap = borrow_targets_overlap(loans[l].target, moved_target);
                        if (!overlap && loans[l].frame_loan &&
                            moved_place != MIR_INVALID_ID &&
                            moved_place < function.places.size()) {
                            const MIRPlaceDef& mp = function.places[moved_place];
                            if (mp.storage_class ==
                                    static_cast<uint8_t>(MIRStorageClass::FrameField) &&
                                moved_place != loans[l].frame_field_place) {
                                overlap = true;
                            }
                        }
                        if (!overlap) continue;
                        report(result.diagnostics, function, function_index, order,
                               linear_of(b, ii), "SAFE-BORROW-002",
                               "moving or dropping a place while a borrow of it is live");
                        reported_move = true;
                        break;
                    }
                }
            }

            // Uses in this instruction make their loans live before it.
            for (uint16_t i = 0; ops != nullptr && i < inst.operand_count; ++i) {
                if (ops[i].kind() == MIROperandKind::Place &&
                    inst.opcode() == MIROpcode::Call &&
                    ops[i].id < function.places.size() &&
                    (is_future_handle_type(module,
                                           function.places[ops[i].id].type) ||
                     is_direct_borrow_view_type(
                         module, function.places[ops[i].id].type))) {
                    const auto it = place_loans.find(ops[i].id);
                    if (it != place_loans.end() && it->second < nloans) {
                        live_set(it->second);
                    }
                    const auto al = place_aliases.find(ops[i].id);
                    if (al != place_aliases.end()) {
                        for (uint32_t alias : al->second) {
                            if (alias < nloans) live_set(alias);
                        }
                    }
                }
                if (ops[i].kind() != MIROperandKind::Value) continue;
                const auto it = value_loans.find(ops[i].id);
                if (it != value_loans.end() && it->second < nloans) {
                    live_set(it->second);
                }
                const auto al = value_aliases.find(ops[i].id);
                if (al != value_aliases.end()) {
                    for (uint32_t alias : al->second) {
                        if (alias < nloans) live_set(alias);
                    }
                }
            }
            if ((inst.opcode() == MIROpcode::Drop ||
                 inst.opcode() == MIROpcode::Destroy) &&
                ops != nullptr && ops[0].kind() == MIROperandKind::Place) {
                const auto it = place_loans.find(ops[0].id);
                if (it != place_loans.end() && it->second < nloans) {
                    live_set(it->second);
                }
            }
            if (inst.opcode() == MIROpcode::Load && ops != nullptr &&
                ops[0].kind() == MIROperandKind::Place) {
                const auto it = place_loans.find(ops[0].id);
                if (it != place_loans.end() && it->second < nloans) {
                    live_set(it->second);
                }
                const auto pal = place_aliases.find(ops[0].id);
                if (pal != place_aliases.end()) {
                    for (uint32_t alias : pal->second) {
                        if (alias < nloans) live_set(alias);
                    }
                }
                if (inst.operand_count >= 2 && ops[1].kind() == MIROperandKind::Constant) {
                    const auto fit = field_loans.find(field_key(ops[0].id, ops[1].id));
                    if (fit != field_loans.end() && fit->second < nloans) {
                        live_set(fit->second);
                    }
                }
                if (inst.operand_count >= 2 && ops[1].kind() == MIROperandKind::Value) {
                    uint64_t index = 0;
                    if (constant_index(module, ops[1].id, function, index) &&
                        index <= 0xFFFFFFFFull) {
                        const auto eit = element_loans.find(
                            element_key(ops[0].id, static_cast<uint32_t>(index)));
                        if (eit != element_loans.end() && eit->second < nloans) {
                            live_set(eit->second);
                        }
                    }
                    for (const auto& al : element_all_loans) {
                        if (static_cast<PlaceId>(al.first >> 32) != ops[0].id) continue;
                        if (al.second < nloans) live_set(al.second);
                    }
                }
            }
            if (ops != nullptr && inst.operand_count >= 1 &&
                ops[0].kind() == MIROperandKind::Place &&
                ops[0].id < function.places.size() &&
                (contains_future_handle_type(
                     module, function.places[ops[0].id].type) ||
                 is_direct_borrow_view_type(
                     module, function.places[ops[0].id].type)) &&
                (inst.opcode() == MIROpcode::AddressOf ||
                 inst.opcode() == MIROpcode::MoveOut)) {
                const auto it = place_loans.find(ops[0].id);
                if (it != place_loans.end() && it->second < nloans) {
                    live_set(it->second);
                }
                const auto pal = place_aliases.find(ops[0].id);
                if (pal != place_aliases.end()) {
                    for (uint32_t alias : pal->second) {
                        if (alias < nloans) live_set(alias);
                    }
                }
            }
            // A field/element projection of a reference or borrowed-view
            // payload is live from here.
            if ((inst.opcode() == MIROpcode::FieldAddr ||
                 inst.opcode() == MIROpcode::IndexAddr) &&
                ops != nullptr && inst.operand_count >= 2) {
                PlaceId root = MIR_INVALID_ID;
                if (ops[0].kind() == MIROperandKind::Place) {
                    root = ops[0].id;
                } else if (ops[0].kind() == MIROperandKind::Value) {
                    const auto at = address_targets.find(ops[0].id);
                    if (at != address_targets.end() && at->second.known) {
                        root = at->second.root;
                    }
                }
                if (root != MIR_INVALID_ID) {
                    auto set_loan = [&](uint32_t l) {
                        if (l < nloans) live_set(l);
                    };
                    if (inst.opcode() == MIROpcode::FieldAddr &&
                        ops[1].kind() == MIROperandKind::Constant) {
                        const auto fit =
                            field_loans.find(field_key(root, ops[1].id));
                        if (fit != field_loans.end()) set_loan(fit->second);
                    } else if (inst.opcode() == MIROpcode::IndexAddr) {
                        uint64_t index = 0;
                        if (ops[1].kind() == MIROperandKind::Value &&
                            constant_index(module, ops[1].id, function,
                                           index) &&
                            index <= 0xFFFFFFFFull) {
                            const auto eit = element_loans.find(element_key(
                                root, static_cast<uint32_t>(index)));
                            if (eit != element_loans.end()) {
                                set_loan(eit->second);
                            }
                        } else {
                            for (const auto& el : element_loans) {
                                if (static_cast<PlaceId>(el.first >> 32) == root) {
                                    set_loan(el.second);
                                }
                            }
                        }
                    }
                    const auto pit = place_loans.find(root);
                    if (pit != place_loans.end()) set_loan(pit->second);
                    const auto pal = place_aliases.find(root);
                    if (pal != place_aliases.end()) {
                        for (uint32_t alias : pal->second) set_loan(alias);
                    }
                }
            }

            // A borrow definition: check conflicts against the loans already
            // live at this point, then the new loan is not live before it.
            if ((inst.opcode() == MIROpcode::Borrow ||
                 inst.opcode() == MIROpcode::BorrowMut) &&
                inst.result_or_place != MIR_INVALID_ID) {
                const auto it = value_loans.find(inst.result_or_place);
                if (it != value_loans.end() && it->second < nloans) {
                    const uint32_t l = it->second;
                    Loan& loan = loans[l];
                    // An escaped loan's lifetime is unknown; do not report it
                    // as the *source* of a conflict either.
                    const uint32_t borrow_linear = linear_of(b, ii);
                    bool reported_borrow = false;
                    const bool borrow_escaped = point_escaped(l);
                    for (uint32_t wi = 0; wi < loan_words && !borrow_escaped &&
                                          !reported_borrow; ++wi) {
                        uint64_t bits = active_bits(live, wi);
                        while (bits != 0) {
                            const uint32_t other = wi * 64u + low_index(bits);
                            bits &= bits - 1;
                            if (other >= nloans || other == l) continue;
                            if (point_escaped(other) ||
                                !loans[other].target.known) continue;
                            // `live` is a CFG over-approximation; in an acyclic
                            // function a loan whose last use precedes this point is
                            // dead even if a stale `place_loans` entry marks it.
                            if (!has_back_edge && loans[other].end != MIR_INVALID_ID &&
                                loans[other].end < borrow_linear) {
                                continue;
                            }
                            // A loan defined later in the function (its
                            // defining instruction was not recorded as a
                            // liveness kill) cannot conflict with this borrow.
                            if (loans[other].start != MIR_INVALID_ID &&
                                loans[other].start > borrow_linear) {
                                continue;
                            }
                            if (!(loan.mutable_loan || loans[other].mutable_loan)) continue;
                            if (!borrow_targets_overlap(loan.target, loans[other].target)) {
                                continue;
                            }
                            // A borrow *through another reference value* is a
                            // reborrow; the source loan is frozen, not aliased the
                            // same way. A fresh `&mut x` address is not a reborrow
                            // even though it targets the same place.
                            bool source_is_reborrow = false;
                            LoanTarget source;
                            if (ops != nullptr && ops[0].kind() == MIROperandKind::Value) {
                                const auto st = value_loans.find(ops[0].id);
                                if (st != value_loans.end() && st->second < loans.size()) {
                                    source = loans[st->second].target;
                                    source_is_reborrow = source.known;
                                }
                                // `&view` lowers to AddressOf(view) -> Borrow. AddressOf
                                // retargets the view to its source, but the source view
                                // loan has no value_loans entry; recognize it as a
                                // reborrow so borrowing the same view again does not
                                // conflict with the view's own provenance loan.
                                if (!source_is_reborrow &&
                                    ops[0].id < function.values.size()) {
                                    const uint32_t def =
                                        function.values[ops[0].id].def_inst;
                                    if (def < function.instructions.size()) {
                                        const MIRInstruction& dinst =
                                            function.instructions[def];
                                        const MIROperand* dops =
                                            dinst.operand_count == 0 ? nullptr
                                                : &function.operands[dinst.operand_offset];
                                        if (dinst.opcode() == MIROpcode::AddressOf &&
                                            dops != nullptr &&
                                            dops[0].kind() == MIROperandKind::Place) {
                                            const auto pit = place_loans.find(dops[0].id);
                                            if (pit != place_loans.end() &&
                                                pit->second < loans.size()) {
                                                source = loans[pit->second].target;
                                                source_is_reborrow = source.known;
                                            }
                                        }
                                    }
                                }
                            }
                            if (source_is_reborrow && source.root == loans[other].target.root &&
                                source.path == loans[other].target.path) {
                                continue;
                            }
                            report(result.diagnostics, function, function_index, order,
                                   linear_of(b, ii), "SAFE-BORROW-001",
                                   "placing a mutable borrow here conflicts with another live borrow of the same place");
                            reported_borrow = true;
                            break;
                        }
                    }
                    live_clear(l);
                }
            }
            const uint32_t defined_loan =
                ii < loan_defines_inst.size() ? loan_defines_inst[ii] : MIR_INVALID_ID;
            if (defined_loan < nloans) {
                live_clear(defined_loan);
            }
        }
    }

    return result;
}

MIRBorrowCheckResult check_module_borrows(const MIRModule& module) {
    MIRBorrowCheckResult result;
    for (uint32_t f = 0; f < module.functions.size(); ++f) {
        MIRBorrowCheckResult one = check_function_borrows(module, module.functions[f], f);
        for (MIRBorrowDiagnostic& d : one.diagnostics) {
            result.diagnostics.push_back(std::move(d));
        }
    }
    return result;
}

} // namespace mir
