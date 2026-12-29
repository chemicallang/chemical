# A1.23 lifetime migration fixtures

- `cases/<name>/{before,after}.ch`: legacy source (`before.ch`) and expected
  origin-only migrated source (`after.ch`). The automated test checks exact
  transform equality, idempotence, default-mode compile/run of `before.ch`, and
  `--deny-legacy-lifetimes` compile/run of `after.ch`.
- `manual_review/*.ch`: constructs the migration helper refuses to rewrite
  automatically and reports for manual `@from(...)`/function-type review.
- `strict/positive_origin_only.ch`: strict-mode positive (origin inference,
  `@from`, `'static` accepted).
- `strict/legacy_default_ok.ch`: legacy source accepted by default and rejected
  with `SAFE-LIFETIME-001` under `--deny-legacy-lifetimes`.
- `strict/neg_*.ch`: strict-mode negative shapes (binder, reference, outlives,
  type bound, HRTB, generic arg, `'_`, return prefix, struct space lifetime,
  impl where, self reference).

Run from the repository root (debug TCC compiler must exist):

```bash
python3 -m unittest discover -s scripts/tests -p 'test_migrate_lifetimes.py' -v
python3 scripts/migrate-lifetimes.py --diff lang/tests/migration/lifetimes/cases
```
