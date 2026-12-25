# checked-overflow (placeholder)

This workload is intentionally a **placeholder** until task P0.5 implements an
opt-in checked-release profile and `@overflow(wrap)` without changing the legacy
release default semantics.

Running it writes a `status: "unavailable"` receipt with:

- no measured timings, RSS, or binary size (unavailable is never zero);
- `placeholder: true` and the prerequisites in `unavailable.minimum_install`;
- no claim (`claim.claimed=false`, exploratory tier).

Do not claim trap/overflow-check coverage from this file. It exists so the
micro suite, gate and report handle a not-yet-implemented workload honestly.
