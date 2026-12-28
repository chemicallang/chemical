// Copyright (c) Chemical Language Foundation 2025.
//
// Maps resolved AST `BaseType`s to canonical MIR `TypeId`s. This is the one
// MIR component allowed to depend on AST types (it is the lowering boundary);
// the core MIR headers stay AST-free. See mir-implementation-plan.md §2.6 and
// §4 Stage 2.5.

#pragma once

#include "MIRModule.h"
#include "MIRKeyMap.h"

#include <atomic>
#include <map>
#include <functional>
#include <mutex>
#include <string>
#include <utility>

class BaseType;
class ASTNode;
class StructType;

namespace mir {

class MIRTypeBuilder {
public:
    explicit MIRTypeBuilder(MIRModule& module) : module_(module) {
        epoch_.store(next_epoch(), std::memory_order_relaxed);
    }

    /**
     * Resolver for the C-emittable name of a named aggregate declaration. Set
     * by the ASTProcessor so aggregates referenced from any file get a name
     * even when their declaration lives in a different file of the module.
     */
    void set_name_resolver(std::function<std::string(ASTNode*)> fn) {
        name_resolver_ = std::move(fn);
    }

    /** Resolve whether a source aggregate type has a checked `impl Copy`. */
    void set_copy_resolver(std::function<bool(BaseType*)> fn) {
        copy_resolver_ = std::move(fn);
    }

    /** Map an AST type to a canonical MIR type id. Never returns INVALID. */
    TypeId map(BaseType* type);

    /** Build a function type from a return type and parameter type ids. */
    TypeId function_signature(TypeId return_type, const std::vector<TypeId>& params,
                              bool variadic = false);

    /** Create an opaque named struct type (e.g. a coroutine frame). */
    TypeId named_struct(const std::string& name) {
        MIRTypeRecord r;
        r.kind = MIRTypeKind::Struct;
        r.size = 0;
        r.alignment = 1;
        const TypeId id = module_.types.push(r);
        module_.types.update(id, [&](MIRTypeRecord& rec) {
            rec.decl = id + 0x40000000u;
        });
        module_.types.set_name(id, name.data(), static_cast<uint32_t>(name.size()));
        return id;
    }

    /** Pointer to `pointee`. */
    TypeId pointer_type(TypeId pointee, bool is_mutable = false);

    /** An unsized array type (spelled `T[]`, e.g. a module-level `char[]`). */
    TypeId unsized_array_type(TypeId element) {
        MIRTypeRecord r;
        r.kind = MIRTypeKind::Array;
        r.element = element;
        r.data_count = 0;
        const MIRTypeRecord& elem = module_.types.get(element);
        r.size = 0;
        r.alignment = elem.alignment;
        return intern(r);
    }

    /** A sized array type `[count]element`. */
    TypeId sized_array_type(TypeId element, uint32_t count) {
        MIRTypeRecord r;
        r.kind = MIRTypeKind::Array;
        r.element = element;
        r.data_count = count;
        const MIRTypeRecord& elem = module_.types.get(element);
        r.size = static_cast<uint32_t>(elem.size * count);
        r.alignment = elem.alignment;
        return intern(r);
    }

    /** Unsigned 32-bit integer type (loop indices, array indices). */
    TypeId u32_type() { return int_type(false, 32); }

    /**
     * The C `int` type (`IK_INT`, so it is spelled `int` rather than
     * `int32_t`). Used for the synchronous `int main` entry point an
     * application's `async func main` gets (see
     * `MIRLowerer::lower_async_main_trampoline`).
     */
    TypeId int_c_type() {
        MIRTypeRecord r;
        r.kind = MIRTypeKind::Int;
        r.flags = TF_SIGNED;
        r.size = 4;
        r.alignment = 4;
        r.int_kind = IK_INT;
        return intern(r);
    }

    /** Unsigned 64-bit integer type (`size_t`-sized values). */
    TypeId u64_type() { return int_type(false, 64); }

    /**
     * The target's `size_t` spelling: pointer-sized, spelled like the C
     * typedef the AST declares (`ulong` on LP64 and 32-bit targets, `unsigned
     * long long` for 64-bit Windows' `ubigint`). `new T` / malloc use this so
     * their declaration matches the app's `malloc(size_t)` on every target
     * (a 64-bit size argument against a 32-bit wasm `malloc` is a link error).
     */
    TypeId usize_type() {
        MIRTypeRecord r;
        r.kind = MIRTypeKind::Int;
        r.flags = 0; // unsigned
        r.size = module_.layout.pointer_size;
        r.alignment = r.size;
        r.decl = 1u;
        r.element = r.size * 8u;
        r.int_kind = (module_.layout.windows && module_.layout.is64Bit)
                         ? IK_ULONGLONG
                         : IK_ULONG;
        return intern(r);
    }

    /** The C `char` type (string literals and `char` arithmetic). */
    TypeId char_type() {
        MIRTypeRecord r;
        r.kind = MIRTypeKind::Int;
        r.flags = TF_SIGNED;
        r.size = 1;
        r.alignment = 1;
        r.int_kind = IK_CHAR;
        return intern(r);
    }

    /** The dynamic-dispatch fat pointer type (`__chemical_fat_pointer__`). */
    TypeId fat_pointer_type() {
        // Lazily initialized by both `map` (under the builder lock) and the
        // lowerer's dynamic-value path (possibly outside it). Recursive lock:
        // `map` already holds it, and the order (builder lock before table
        // locks) matches the rest of the builder.
        std::unique_lock<std::recursive_mutex> lk(builder_mtx_, std::defer_lock);
        if (!module_.single_threaded()) lk.lock();
        if (fat_pointer_id_ != MIR_INVALID_ID) return fat_pointer_id_;
        MIRTypeRecord r;
        r.kind = MIRTypeKind::Struct;
        r.flags = TF_TYPEDEF;
        r.size = module_.layout.pointer_size * 2;
        r.alignment = module_.layout.pointer_alignment;
        fat_pointer_id_ = intern(r);
        module_.types.set_name(fat_pointer_id_, "__chemical_fat_pointer__", 24);
        // two pointer fields: `first` (object) and `second` (vtable)
        std::vector<MIRFieldInfo> fs;
        for (const char* n : {"first", "second"}) {
            const size_t nlen = std::strlen(n);
            MIRFieldInfo fi;
            fi.type = pointer_type(void_type(), true);
            fi.kind = static_cast<uint8_t>(MIRFieldKind::Direct);
            fi.index = static_cast<uint32_t>(fs.size());
            fi.name_offset = module_.types.append_field_name(n, static_cast<uint32_t>(nlen));
            fi.name_length = static_cast<uint32_t>(nlen);
            fs.push_back(fi);
        }
        const uint32_t fidx = module_.types.append_fields(fs);
        module_.types.update(fat_pointer_id_, [&](MIRTypeRecord& rec) {
            rec.data_count = 2;
            rec.field_index = fidx;
        });
        // The fat pointer is built by hand (not via `map`), so its field offsets
        // are not filled by the normal layout step; a MIR consumer that reads
        // offsets (the interpreter, the LLVM GEP path) needs them.
        compute_aggregate_layout(module_.types, fat_pointer_id_);
        return fat_pointer_id_;
    }

    /** The module type table this maps into. */
    MIRModule& module() { return module_; }

    TypeId void_type() { return intern_simple(MIRTypeKind::Void, 0, 1); }
    TypeId opaque_type() { return intern_simple(MIRTypeKind::Opaque, 0, 1); }
    TypeId bool_type() {
        MIRTypeRecord r;
        r.kind = MIRTypeKind::Bool;
        r.size = 1;
        r.alignment = 1;
        return intern(r);
    }

    /** The C `double` type (8-byte float), used by defined float→int casts. */
    TypeId double_type() { return intern_simple(MIRTypeKind::Float, 8, 8); }

    /** The C `float` type (4-byte float). */
    TypeId float_type() { return intern_simple(MIRTypeKind::Float, 4, 4); }

private:
    TypeId intern(const MIRTypeRecord& rec) { return module_.types.intern(rec); }

    TypeId intern_simple(MIRTypeKind kind, uint32_t size, uint32_t align) {
        MIRTypeRecord r;
        r.kind = kind;
        r.size = size;
        r.alignment = align;
        return intern(r);
    }

    TypeId int_type(bool is_unsigned, uint32_t bits);
    TypeId pointer_like(MIRTypeKind kind, TypeId child, bool is_mutable);
    TypeId aggregate_type(MIRTypeKind kind, const void* decl, BaseType* type);
    /** Intern a structural tuple aggregate by its element type ids. */
    TypeId tuple_type(StructType* type);
    TypeId function_type(BaseType* type);
    /** Give an inline (anonymous/locally-named) struct type a stable C name. */
    void ensure_inline_struct_name(TypeId id, BaseType* struct_type);
    /** Fill the ordered runtime fields (and size/alignment) of an aggregate. */
    void fill_aggregate_fields(TypeId id, MIRTypeKind kind, ASTNode* decl, BaseType* type);

public:
    /**
     * Recompute every aggregate/array layout to a fixpoint.
     *
     * `fill_aggregate_fields` lays an aggregate out as soon as its fields are
     * mapped. A pointer field is mapped eagerly to its pointee, so a recursive
     * type can reach the aggregate that is still being filled:
     * `JsonValue` → `ordered_map<string, JsonValue>` → `*mut node` → `node`
     * has a `JsonValue` field whose record exists but still has size 0 at that
     * moment. The node is then laid out as 56 bytes instead of 104, and
     * `sizeof` (MIR, used by the LLVM backend and the interpreter) disagrees
     * with the C backend's own `sizeof`.
     *
     * By-value cycles are not valid C, so sizes only grow. Recompute arrays
     * (their size is derived from the element) and aggregates until no size or
     * alignment changes; the longest by-value chain bounds the pass count.
     *
     * Call after every lowering worker has stopped (the table is mutated
     * without the write lock here; `compute_aggregate_layout` writes fields
     * directly).
     */
    void finalize_layouts();

    /**
     * Drop the `BaseType*`-keyed memo. The AST file allocator is reset between
     * files, so an address can be reused for a different type; a stale memo
     * would then return the wrong `TypeId`. Call this after each file.
     */
    void clear_memo() {
        std::unique_lock<std::recursive_mutex> lk(builder_mtx_, std::defer_lock);
        if (!module_.single_threaded()) lk.lock();
        memo_.clear();
        epoch_.store(next_epoch(), std::memory_order_relaxed);
    }

private:
    MIRModule& module_;
    /** `BaseType*` -> `TypeId` for every type `map` has already resolved. */
    MIRKeyMap memo_;
    /**
     * Aggregate declaration -> `TypeId`, one flat map per aggregate kind (the
     * kind used to be half of a `std::map` key; `MIRKeyMap` stores a single
     * 64-bit key, so the kind selects the map instead).
     */
    static constexpr uint32_t kDeclKindSlots = 16;
    static_assert(kDeclKindSlots > static_cast<uint32_t>(MIRTypeKind::Opaque),
                  "one decl map per MIRTypeKind (raise kDeclKindSlots when a kind is added)");
    MIRKeyMap decl_types_[kDeclKindSlots];
    /** The next `MIRTypeRecord::decl` id an aggregate is given, in creation order. */
    uint32_t next_decl_id_ = 0;
    std::function<std::string(ASTNode*)> name_resolver_;
    std::function<bool(BaseType*)> copy_resolver_;
    TypeId fat_pointer_id_ = MIR_INVALID_ID;
    std::map<std::vector<TypeId>, TypeId> tuple_types_;
    uint32_t inline_counter_ = 0;
    /**
     * Guards `memo_`, `decl_ids_`, `decl_types_`, `fat_pointer_id_` and
     * `inline_counter_` (action E3d): several lowering workers share one builder,
     * so its caches must not be raced. Recursive because `map` recurses.
     */
    mutable std::recursive_mutex builder_mtx_;

    // --- lock-free memo fast path (action E3d) ------------------------------
    /**
     * A per-thread copy of `memo_`. While several workers share one builder the
     * hot `map` (a `BaseType*` already mapped) is a pure read; routing every one
     * of the 401k calls through `builder_mtx_` serialized all workers on that
     * single recursive mutex — 12-way lowering inflated the summed per-function
     * span from 1.6s to 7s. A thread now keeps its own memo and only takes the
     * lock on a genuine miss, where the shared `memo_` stays the cross-worker
     * cache. This mirrors the invariant that interning is structural: two
     * workers computing the same type reach the same canonical `TypeId`.
     *
     * `epoch` makes the file-allocator address reuse `clear_memo` guards against
     * safe: a memo whose epoch differs from the builder's is discarded, so an id
     * for a `BaseType*` address a later file reused is never returned.
     */
    struct ThreadMemo {
        uint64_t epoch = 0;
        MIRKeyMap memo;
    };
    static ThreadMemo& thread_memo() {
        static thread_local ThreadMemo tm;
        return tm;
    }
    static uint64_t next_epoch() noexcept {
        static std::atomic<uint64_t> counter{1};
        return counter.fetch_add(1, std::memory_order_relaxed);
    }
    std::atomic<uint64_t> epoch_{0};
};

} // namespace mir
