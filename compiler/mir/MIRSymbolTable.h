// Copyright (c) Chemical Language Foundation 2025.
//
// Module-level symbol records (functions, globals, externals, intrinsics,
// types, aliases). Names are interned into a single byte pool.
// See mir-design.md §5 and mir-implementation-plan.md §2.5.

#pragma once

#include "MIRTypes.h"
#include "MIRBytePool.h"
#include "MIRStableArray.h"
#include "MIRTableLock.h"

#include <cstdint>
#include <mutex>
#include <shared_mutex>
#include <string>
#include <string_view>
#include <vector>

namespace mir {

enum class MIRSymbolKind : uint8_t {
    Function = 0,
    Global,
    External,
    Intrinsic,
    Type,
    Alias,
};

enum class MIRLinkage : uint8_t {
    Internal = 0,
    External,
    Weak,
    LinkOnce,
};

struct MIRSymbolRecord {
    MIRSymbolKind kind = MIRSymbolKind::Function;
    MIRLinkage linkage = MIRLinkage::Internal;
    /** A definition (body) exists; false for `@extern`/bodyless declarations. */
    bool has_body = false;
    /** The declaration carries `[no_panic]`; callers may trust its effect set. */
    bool panic_free = false;
    /** `[no_alloc]`: the callee performs no heap allocation, directly or transitively. */
    bool alloc_free = false;
    /** `[no_unsafe]`: the callee performs no unsafe operation, directly or transitively. */
    bool unsafe_free = false;
    /** `[no_blocking]`: the callee performs no blocking operation, directly or transitively. */
    bool blocking_free = false;
    /**
     * The callee never returns normally (`[noreturn]` or `@no_return`). Used by
     * the `[noreturn]` body check to prove a call diverges; it does not change
     * call-site codegen.
     */
    bool noreturn = false;
    /** The source declaration is `@stdcall`; codegen must honor it. */
    bool stdcall = false;
    TypeId type = MIR_INVALID_ID;
    /**
     * A1.22 metadata: bit i is set when the i-th function-type parameter
     * (including the hidden sret pointer at bit 0 when present) was declared as
     * a by-value aggregate in source. A by-value aggregate parameter uses the
     * pointer ABI internally, so this bit distinguishes consuming a linear
     * value from passing a raw pointer/reference to it.
     */
    uint64_t by_value_aggregate_mask = 0;
    // For an `@extern` function whose C ABI differs from the internal prototype
    // ABI (aggregate parameters/returns), the by-value C signature. Call
    // lowering still uses `type`; emitters use this only at the C boundary.
    TypeId c_abi_type = MIR_INVALID_ID;
    uint32_t name_offset = 0;
    uint32_t name_length = 0;
    uint32_t mangled_offset = 0;
    uint32_t mangled_length = 0;
    uint32_t decl = MIR_INVALID_ID; // source declaration id
};

struct MIRSymbolTable {
    /** Declare a single mutating thread (see MIRTableLock.h). */
    void set_single_threaded(bool v) noexcept {
        lock_policy_.set_single_threaded(v);
        names.set_single_threaded(v);
    }
    bool single_threaded() const noexcept { return lock_policy_.single_threaded(); }
    /** `names` is reference-stable on append (action E3, see MIRBytePool.h);
     * `symbols` is a stable append-only array so readers need no lock (action
     * E3d). */
    MIRStableArray<MIRSymbolRecord> symbols;
    MIRBytePool names;

    /** Lock-free read of the record (the symbols array is stable on append). */
    const MIRSymbolRecord& get(SymbolId id) const {
        return symbols[id];
    }
    uint32_t size() const {
        return symbols.size();
    }
    /** Set a symbol's type under the lock (the function-signature back-patch). */
    void set_type(SymbolId id, TypeId type) {
        MIRWriteLock lock(mtx_, single_threaded());
        if (id >= symbols.size()) return;
        symbols[id].type = type;
    }

    /**
     * Intern a symbol record.
     *
     * Thread-safety (action E1): `add` is the only mutator and it is
     * mutex-guarded, so several lowering workers can intern concurrently. The
     * ids/records are *not* deduplicated — the backends match symbols by mangled
     * name, not by id (see `mangled_name`), so duplicate ids for one name are
     * already tolerated. The stable array/byte pool (action E3d) keep a record a
     * reader already holds valid across a concurrent `add`.
     */
    SymbolId add(MIRSymbolRecord r,
                 const char* name, uint32_t name_len,
                 const char* mangled, uint32_t mangled_len) {
        MIRWriteLock lock(mtx_, single_threaded());
        r.name_offset = names.append(name, name_len);
        r.name_length = name_len;
        r.mangled_offset = names.append(mangled, mangled_len);
        r.mangled_length = mangled_len;
        symbols.push_back(r);
        return static_cast<SymbolId>(symbols.size() - 1);
    }

    /** Drop every record and name (used when a `MIRModule` is reused). */
    void clear() {
        MIRWriteLock lock(mtx_, single_threaded());
        symbols.clear();
        names.clear();
    }

    const char* name_data(const MIRSymbolRecord& r) const {
        return names.data_at(r.name_offset);
    }
    const char* mangled_data(const MIRSymbolRecord& r) const {
        return names.data_at(r.mangled_offset);
    }

    /**
     * The symbol's linker name (its mangled spelling, falling back to the plain
     * name). LLVM globals are name-unique while MIR symbol ids are not — the
     * lowerer may intern the same function twice — so name-based lookups are
     * the ones that match what the linker sees.
     */
    std::string mangled_name(const MIRSymbolRecord& r) const {
        return std::string(r.mangled_length ? mangled_data(r) : name_data(r),
                           r.mangled_length ? r.mangled_length : r.name_length);
    }

    /** `mangled_name` without the copy (stable pool bytes; append-only). */
    std::string_view mangled_view(const MIRSymbolRecord& r) const {
        if (r.mangled_length) return std::string_view(mangled_data(r), r.mangled_length);
        return std::string_view(name_data(r), r.name_length);
    }

private:
    MIRTableLockPolicy lock_policy_;
    /** Guards the mutators only (action E1/E3d): readers are lock-free against
     *  the stable array/byte pool, so the exclusive lock only serializes appends
     *  when more than one lowering worker runs. */
    mutable std::shared_mutex mtx_;
};

} // namespace mir
