// Copyright (c) Chemical Language Foundation 2026.
//
// A1.10 alias / access facts: per-function, per-parameter and per-value facts
// published from MIR for the C and LLVM emitters.  This is analysis only and
// deliberately conservative:
//
//   * noalias / readonly only for safe `&mut T` / `&T` references whose
//     pointee is a freeze type (no UnsafeCell/Cell/RefCell/Mutex/atomic/raw
//     pointer/interior pointer anywhere in the type) and whose body is fully
//     inspected: no unknown calls, inline asm, atomics, async, raw pointer
//     operations, address-taking, pointer escapes or writes through other
//     pointers.  A shared `&T` never gets noalias.
//   * named aggregates (struct/union/variant) are not emitted for pointer
//     facts because MIR does not record `@repr("C")` (which is accepted by the
//     front end as a marker but erased into the default C layout), could be a
//     packed/C-ABI type, and may hide interior mutability.  `is_freeze` still
//     inspects their fields recursively for the query API and for tests.
//   * raw pointers, opaque/unknown types, extern/FFI/C-ABI symbols, weak
//     stubs, async frames, variadic functions and functions without a symbol
//     or body never receive facts.
//   * range and alignment facts from A1.3 are accepted only as optional input
//     and are revalidated against the value's MIR type and bailout status.
//
// `CHEM_DISABLE_ALIAS_FACTS=1` is the rollback toggle: computation emits no
// facts and both emitters emit no attributes/metadata.

#pragma once

#include "MIRModule.h"
#include "MIRRangeAnalysis.h"

#include <cstdint>
#include <string>
#include <vector>

namespace mir {

/** Per-value / per-parameter alias fact set. Missing/default fields are false. */
struct MIRAliasValueFact {
    TypeId type = MIR_INVALID_ID;
    /** True when the parameter/value type was eligible for alias analysis. */
    bool eligible = false;
    /** No interior mutability in the type/pointee (freeze). */
    bool freeze = false;
    bool noalias = false;
    bool readonly = false;
    bool nonnull = false;
    bool dereferenceable = false;
    uint32_t dereferenceable_bytes = 0;
    uint32_t alignment = 0; // power of two, 0 = no claim
    bool noundef = false;
    bool has_range = false;
    MIRIntRange range;

    bool operator==(const MIRAliasValueFact& other) const;
    bool operator!=(const MIRAliasValueFact& other) const { return !(*this == other); }
};

/** Per-function published facts. */
struct MIRAliasFacts {
    bool computed = false;
    bool disabled = false;
    /** ABI/function-level preconditions passed (symbol/body/FFI/variadic/async). */
    bool abi_safe = false;
    /** Body memory effects were fully inspected and allowed for alias facts. */
    bool body_alias_safe = false;
    bool has_range_facts = false;
    bool range_bailed_out = false;
    /**
     * By MIR function-type parameter index (matching Param instruction order;
     * includes the hidden sret pointer first when present, which has no facts).
     */
    std::vector<MIRAliasValueFact> params;
    /** By `ValueId`. */
    std::vector<MIRAliasValueFact> values;
    /** Joined facts of all explicit Return operands (no facts when absent). */
    MIRAliasValueFact return_fact;

    /** Deterministic FNV-1a hash over every fact/flag (no timing). */
    uint64_t content_hash() const;
};

/** True when `CHEM_DISABLE_ALIAS_FACTS=1` (rollback toggle). */
bool miri_alias_facts_disabled();

/** True when a MIR type contains no interior-mutable type/pointer recursively. */
bool miri_type_is_freeze(const MIRTypeTable& types, TypeId type);

/**
 * True when `type` is an eligible alias-analysis value/referent type:
 * Bool, Int, Float and arrays of those (sized, natural alignment, no named
 * aggregates/pointers/references). Sets `freeze` conservatively.
 */
bool miri_type_is_alias_eligible(const MIRModule& module, TypeId type, bool& freeze);

/**
 * Compute facts for `function` (which belongs to `module`). `range_facts` is
 * optional A1.3 input; when null/default/bailed no range facts are published.
 * `out` is reused (vectors keep capacity).
 */
void compute_alias_facts(const MIRModule& module, const MIRFunction& function,
                         MIRAliasFacts& out,
                         const MIRRangeFacts* range_facts = nullptr);

/** Query helpers; false when index/value absent or facts disabled. */
bool alias_fact_for_param(const MIRAliasFacts& facts, uint32_t param_index,
                          MIRAliasValueFact& out);
bool alias_fact_for_value(const MIRAliasFacts& facts, ValueId value,
                          MIRAliasValueFact& out);

/**
 * Deterministic compact report (one line per header/param/value fact) used by
 * tests and the optional `CHEM_ALIAS_REPORT=1` development hook. No addresses
 * or timing are included.
 */
std::string alias_facts_report(const MIRModule& module, const MIRFunction& function,
                               const MIRAliasFacts& facts);

} // namespace mir
