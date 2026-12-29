#!/usr/bin/env python3
"""Fail-closed deletion readiness gate (execution plan §2.4 / A1.24).

Invoked through scripts/deletion-gate.sh.  A legacy language feature/default
may be removed only when ALL of the following pass:

  a. explicit owner approval is recorded in docs/memory-safety-owner-decisions.md
     for every mapped OD row, with a real date and non-empty evidence/rollback;
  b. a fresh mechanical usage audit (`scripts/feature-usage-audit.py`) reports
     zero uses on the current first-party tree (fixtures excluded as enumerated);
  c. the required migration evidence bundle exists in the evidence directory and
     is current (commit matches HEAD), passed (no pending/failed/skipped), and
     internally consistent; optional strict-mode evidence is verified;
  d. all checks pass -> READY (exit 0).  Any missing/failed check -> NOT READY
     (exit 1).  Tool/usage/config errors -> exit 2.

There is deliberately NO `--owner-decision`/environment bypass and no way to
skip a check.  `--dry-run` runs the exact same checks without changing the
checkout (it may write only an explicitly requested --report) and still exits
nonzero when NOT READY.
"""
from __future__ import annotations

import argparse
import datetime
import hashlib
import json
import os
import re
import subprocess
import sys
from pathlib import Path

SCHEMA_VERSION = "chemical-deletion-gate.result.v1"

# Feature -> required owner-decision ledger rows (all must be explicitly
# approved).  These mappings are reviewed policy; edit only with review.
FEATURE_DECISIONS = {
    "lifetimes": ["OD-19", "OD-20", "OD-21"],
    "call-modes": ["OD-19", "OD-20", "OD-03"],
    "linear-std": ["OD-19", "OD-20", "OD-05"],
    "closures": ["OD-19", "OD-20", "OD-06"],
    "caps": ["OD-19", "OD-20", "OD-09"],
    "std-api-removal": ["OD-19", "OD-20"],
}

# Compiler strict-mode evidence is mandated by plan §2.4 for these features.
STRICT_MODE_FEATURES = {"lifetimes": "--deny-legacy-lifetimes",
                         "call-modes": "--deny-legacy-modes"}

# Fail-closed allowlist of fixture paths that may intentionally retain legacy
# syntax in migration evidence.  Each entry is an exact directory or file path;
# arbitrary exclusions (production code, other tests, libraries) are rejected.
# Keeping this list hard-coded (no CLI/env override) preserves the no-bypass
# deletion-gate contract.
ALLOWED_FIXTURE_EXCLUSIONS = [
    # Intentional negative-test and migration golden-corpus fixtures.
    "lang/tests/negative",
    "lang/tests/migration",
    # Generated explicit-lifetime baseline for the origin-inference compile
    # microbenchmark: the explicit-vs-inferred comparison requires keeping the
    # explicit forms instead of migrating them.
    "bench/competitive/suites/micro/origin-inference/chemical-explicit/src/main.ch",
    # Frozen pre-A compatibility corpus program pinned to explicit lifetime
    # syntax to guard source compatibility while legacy remains accepted.
    "bench/competitive/compat-corpus/programs/06_explicit_lifetimes/src/main.ch",
]
REQUIRED_AREAS = [
    "lang/libs", "lang/examples", "lang/compiled", "lang/tests",
    "bench/competitive", "probes", "templates_docs",
]
REQUIRED_COMPILE_GROUPS = [
    "libs", "examples", "apps", "probes", "tests", "benches",
]

REQUIRED_EVIDENCE = [
    "migration-report.md",
    "migration-report.json",
    "compile-matrix.json",
    "migration-golden.json",
    "benchmark-parity.json",
    "probes.json",
    "usage-audit.json",
]

PLACEHOLDER_RE = re.compile(
    r"\b(?:TODO|TBD|FIXME|PLACEHOLDER|XXX|lorem\s+ipsum|fill\s+in|replace\s+me)\b",
    re.IGNORECASE,
)
DATE_RE = re.compile(r"^\d{4}-\d{2}-\d{2}$")
YES_NO = {True: True, False: False}


def is_placeholder(value):
    if not isinstance(value, str):
        return True
    s = value.strip()
    if not s:
        return True
    if s in {"—", "-", "–", "N/A", "n/a", "na", "...", "…"}:
        return True
    if PLACEHOLDER_RE.search(s):
        return True
    return False


def nonempty_text(value, min_len=3):
    return isinstance(value, str) and not is_placeholder(value) and len(value.strip()) >= min_len


def norm_cell(cell):
    return re.sub(r"[*_`]", "", cell).strip()


def is_commit_match(value, head):
    if not isinstance(value, str) or not head:
        return False
    v = value.strip().lower()
    h = head.strip().lower()
    if len(v) < 7 or len(v) > 64:
        return False
    if not re.fullmatch(r"[0-9a-f]+", v):
        return False
    return h == v or h.startswith(v)


# ---------------------------------------------------------------------------
# Owner approval ledger
# ---------------------------------------------------------------------------

def parse_ledger(text):
    rows = {}
    errors = []
    for lineno, line in enumerate(text.splitlines(), 1):
        if not line.strip().startswith("|"):
            continue
        raw = line.strip()
        if not raw.startswith("|"):
            continue
        cells = [c.strip() for c in raw.strip("|").split("|")]
        if not cells:
            continue
        ident = cells[0]
        if not re.fullmatch(r"OD-\d+", ident):
            continue
        if len(cells) != 7:
            errors.append(f"ledger line {lineno}: row {ident} has {len(cells)} columns, expected 7")
            continue
        rows[ident] = {
            "id": ident,
            "proposal": cells[1],
            "affected": cells[2],
            "evidence": cells[3],
            "decision": cells[4],
            "date": cells[5],
            "rollback": cells[6],
            "line": lineno,
        }
    return rows, errors


def check_owner_approval(feature, ledger_path):
    result = {
        "passed": False,
        "feature": feature,
        "ledger": str(ledger_path),
        "required_rows": list(FEATURE_DECISIONS[feature]),
        "rows": {},
        "reasons": [],
    }
    if not ledger_path.exists() or not ledger_path.is_file():
        result["reasons"].append(f"owner ledger not found: {ledger_path}")
        return result
    try:
        text = ledger_path.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError) as exc:
        result["reasons"].append(f"cannot read owner ledger: {exc}")
        return result
    rows, parse_errors = parse_ledger(text)
    for err in parse_errors:
        result["reasons"].append(err)
    if not rows:
        result["reasons"].append("owner ledger has no OD-* decision rows")
        return result

    all_ok = not parse_errors
    for od in FEATURE_DECISIONS[feature]:
        row = rows.get(od)
        row_errors = []
        info = {"present": row is not None}
        if row is None:
            row_errors.append(f"{od}: row missing from ledger")
            result["rows"][od] = {"present": False, "passed": False, "errors": row_errors}
            all_ok = False
            continue
        decision_norm = norm_cell(row["decision"]).lower()
        date_norm = norm_cell(row["date"])
        evidence_ok = nonempty_text(row["evidence"])
        rollback_ok = nonempty_text(row["rollback"])
        decision_ok = decision_norm == "approved"
        if not decision_ok:
            row_errors.append(
                f"{od}: decision is {row['decision']!r}, expected explicit 'approved' "
                "(pending/rejected/deferred/blank/silence is not approval)"
            )
        if not date_norm:
            row_errors.append(f"{od}: missing decision date (placeholder/blank rejected)")
        elif not DATE_RE.fullmatch(date_norm):
            row_errors.append(f"{od}: decision date {row['date']!r} is not a real YYYY-MM-DD date")
        else:
            try:
                datetime.date.fromisoformat(date_norm)
            except ValueError:
                row_errors.append(f"{od}: decision date {row['date']!r} is not a valid calendar date")
        if not evidence_ok:
            row_errors.append(f"{od}: evidence links cell is empty/placeholder")
        if not rollback_ok:
            row_errors.append(f"{od}: rollback cell is empty/placeholder")
        info.update({
            "passed": not row_errors,
            "decision": row["decision"],
            "date": row["date"],
            "evidence_present": evidence_ok,
            "rollback_present": rollback_ok,
            "errors": row_errors,
            "line": row["line"],
        })
        result["rows"][od] = info
        if row_errors:
            all_ok = False
            result["reasons"].extend(row_errors)
    result["passed"] = all_ok and not result["reasons"]
    return result


# ---------------------------------------------------------------------------
# Usage audit
# ---------------------------------------------------------------------------

def find_audit_script(chemical, helper_dir):
    p = chemical / "scripts" / "feature-usage-audit.py"
    if p.exists():
        return p
    p2 = helper_dir / "feature-usage-audit.py"
    if p2.exists():
        return p2
    return None


def canonical_audit_digest(audit_result):
    normalized = dict(audit_result)
    normalized["root"] = "."
    blob = json.dumps(normalized, sort_keys=True, separators=(",", ":"), ensure_ascii=False)
    return hashlib.sha256(blob.encode("utf-8")).hexdigest()


def run_usage_audit(feature, chemical, helper_dir):
    info = {
        "passed": False,
        "audit_script": None,
        "exit_code": None,
        "total_uses": None,
        "files_scanned": None,
        "files_with_uses": None,
        "uses_by_area": {},
        "uses_by_category": {},
        "fresh_digest": None,
        "reasons": [],
        "result": None,
    }
    script = find_audit_script(chemical, helper_dir)
    if script is None:
        info["reasons"].append("scripts/feature-usage-audit.py not found")
        return info
    info["audit_script"] = str(script)
    cmd = [sys.executable, str(script), "--feature", feature, "--root", str(chemical), "--json"]
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=300)
    except (OSError, subprocess.TimeoutExpired) as exc:
        info["reasons"].append(f"usage audit failed to run: {exc}")
        return info
    info["exit_code"] = proc.returncode
    if not proc.stdout.strip():
        info["reasons"].append(
            f"usage audit produced no JSON (exit {proc.returncode}): {proc.stderr.strip()[:300]}"
        )
        return info
    try:
        data = json.loads(proc.stdout)
    except json.JSONDecodeError as exc:
        info["reasons"].append(f"usage audit JSON invalid: {exc}")
        return info
    info["result"] = data
    info["fresh_digest"] = canonical_audit_digest(data)
    feats = data.get("features", {})
    feat = feats.get(feature)
    if feat is None:
        info["reasons"].append(f"usage audit JSON missing feature entry {feature!r}")
        return info
    info["total_uses"] = feat.get("total_uses")
    info["files_scanned"] = feat.get("files_scanned")
    info["files_with_uses"] = feat.get("files_with_uses")
    info["uses_by_area"] = feat.get("uses_by_area", {})
    info["uses_by_category"] = feat.get("uses_by_category", {})
    info["loc_lines"] = feat.get("loc_lines")
    info["matched_lines"] = feat.get("matched_lines")
    if proc.returncode == 2:
        info["reasons"].append(
            "usage audit errored/fails closed (detector unimplemented or scan error, exit 2): "
            + (proc.stderr.strip()[:500] or "no stderr")
        )
        return info
    if proc.returncode != 0:
        info["reasons"].append(
            f"legacy usage audit found {info['total_uses']} use(s) in "
            f"{info['files_with_uses']} file(s) (exit {proc.returncode})"
        )
        by_area = info["uses_by_area"]
        if by_area:
            info["reasons"].append(
                "uses by area: " + ", ".join(f"{k}={v}" for k, v in sorted(by_area.items()))
            )
        return info
    if info["total_uses"] != 0:
        info["reasons"].append(f"usage audit reported {info['total_uses']} use(s) despite exit 0")
        return info
    info["passed"] = True
    return info


# ---------------------------------------------------------------------------
# Evidence validation
# ---------------------------------------------------------------------------

def load_evidence_json(path, feature, head, result, expected_schema):
    errors = []
    if not path.exists():
        return None, [f"missing file: {path.name}"]
    if not path.is_file():
        return None, [f"not a file: {path.name}"]
    try:
        raw = path.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError) as exc:
        return None, [f"cannot read {path.name}: {exc}"]
    if not raw.strip():
        return None, [f"empty file: {path.name}"]
    if PLACEHOLDER_RE.search(raw):
        errors.append(f"{path.name}: contains placeholder marker")
    try:
        data = json.loads(raw)
    except json.JSONDecodeError as exc:
        return None, errors + [f"{path.name}: invalid JSON: {exc}"]
    if not isinstance(data, dict):
        return None, errors + [f"{path.name}: top-level JSON must be an object"]
    if data.get("schema") != expected_schema:
        errors.append(
            f"{path.name}: schema is {data.get('schema')!r}, expected {expected_schema!r}"
        )
    if data.get("feature") != feature:
        errors.append(f"{path.name}: feature is {data.get('feature')!r}, expected {feature!r}")
    if not is_commit_match(data.get("commit"), head):
        errors.append(
            f"{path.name}: commit {data.get('commit')!r} does not match current chemical HEAD {head!r}"
        )
    if data.get("status") != "passed":
        errors.append(f"{path.name}: status is {data.get('status')!r}, expected 'passed'")
    return data, errors


def check_rel_path(chemical, value, label, expect="exists", errors=None):
    if not isinstance(value, str) or is_placeholder(value):
        errors.append(f"{label}: path missing/placeholder")
        return None
    p = Path(value)
    if p.is_absolute():
        errors.append(f"{label}: path must be repo-relative, got absolute {value!r}")
        return None
    full = (chemical / p).resolve()
    try:
        full.relative_to(chemical.resolve())
    except ValueError:
        errors.append(f"{label}: path escapes chemical repo: {value!r}")
        return None
    if not full.exists():
        errors.append(f"{label}: referenced path does not exist: {value}")
        return None
    if expect == "file" and not full.is_file():
        errors.append(f"{label}: expected a file: {value}")
        return None
    if expect == "dir" and not full.is_dir():
        errors.append(f"{label}: expected a directory: {value}")
        return None
    return full


def validate_migration_report_md(path, feature):
    errors = []
    if not path.exists():
        return ["missing file: migration-report.md"]
    try:
        raw = path.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError) as exc:
        return [f"cannot read migration-report.md: {exc}"]
    if len(raw.strip()) < 20:
        errors.append("migration-report.md: empty or too short")
    if PLACEHOLDER_RE.search(raw):
        errors.append("migration-report.md: contains placeholder marker")
    if feature.lower() not in raw.lower():
        errors.append(f"migration-report.md: does not mention feature {feature!r}")
    return errors


def validate_migration_report_json(data, path_name, chemical):
    errors = []
    for key in ("unmigrated", "exclusions", "areas", "files_total", "files_migrated",
                "loc_migrated", "migration_tool"):
        if key not in data:
            errors.append(f"{path_name}: missing key {key!r}")
    if errors:
        return errors
    if data["unmigrated"] != []:
        errors.append(f"{path_name}: unmigrated list is not empty: {data['unmigrated']!r}")
    exclusions = data["exclusions"]
    if not isinstance(exclusions, list):
        errors.append(f"{path_name}: exclusions must be a list")
    else:
        for idx, ex in enumerate(exclusions):
            if not isinstance(ex, dict) or not isinstance(ex.get("path"), str):
                errors.append(f"{path_name}: exclusions[{idx}] needs string path/reason")
                continue
            rel = ex["path"].replace(os.sep, "/").strip().strip("/")
            allowed = any(
                rel == a or rel.startswith(a + "/") for a in ALLOWED_FIXTURE_EXCLUSIONS
            )
            if not allowed:
                errors.append(
                    f"{path_name}: exclusion {rel!r} is outside allowed fixtures "
                    f"{ALLOWED_FIXTURE_EXCLUSIONS}"
                )
            if not nonempty_text(ex.get("reason"), 3):
                errors.append(f"{path_name}: exclusions[{idx}] has missing/placeholder reason")
    areas = data["areas"]
    if not isinstance(areas, dict):
        errors.append(f"{path_name}: areas must be an object")
        areas = {}
    sum_total = 0
    for area in REQUIRED_AREAS:
        entry = areas.get(area)
        if not isinstance(entry, dict):
            errors.append(f"{path_name}: missing areas[{area!r}]")
            continue
        if entry.get("status") != "passed":
            errors.append(f"{path_name}: areas[{area!r}].status is {entry.get('status')!r}, expected 'passed'")
        total = entry.get("total")
        migrated = entry.get("migrated")
        if not isinstance(total, int) or isinstance(total, bool) or total < 0:
            errors.append(f"{path_name}: areas[{area!r}].total must be a non-negative int")
            continue
        if not isinstance(migrated, int) or isinstance(migrated, bool) or migrated != total:
            errors.append(
                f"{path_name}: areas[{area!r}] migrated={migrated!r} != total={total!r}"
            )
        sum_total += total
    files_total = data["files_total"]
    files_migrated = data["files_migrated"]
    if not isinstance(files_total, int) or isinstance(files_total, bool) or files_total <= 0:
        errors.append(f"{path_name}: files_total must be a positive int")
    elif sum_total != files_total:
        errors.append(
            f"{path_name}: areas total sum {sum_total} != files_total {files_total}"
        )
    if files_migrated != files_total:
        errors.append(f"{path_name}: files_migrated {files_migrated!r} != files_total {files_total!r}")
    loc = data["loc_migrated"]
    if not isinstance(loc, int) or isinstance(loc, bool) or loc <= 0:
        errors.append(f"{path_name}: loc_migrated must be a positive int")
    tool = data["migration_tool"]
    if not isinstance(tool, dict):
        errors.append(f"{path_name}: migration_tool must be an object")
    else:
        if not nonempty_text(tool.get("command")):
            errors.append(f"{path_name}: migration_tool.command missing/placeholder")
        for flag in ("idempotent", "golden_corpus_passed"):
            if tool.get(flag) is not True:
                errors.append(f"{path_name}: migration_tool.{flag} must be true")
    return errors


def validate_compile_matrix(data, path_name):
    errors = []
    matrix = data.get("matrix")
    if not isinstance(matrix, dict):
        return [f"{path_name}: missing/invalid 'matrix' object"]
    for group in REQUIRED_COMPILE_GROUPS:
        g = matrix.get(group)
        if not isinstance(g, dict):
            errors.append(f"{path_name}: missing matrix[{group!r}]")
            continue
        for backend in ("tcc", "llvm"):
            b = g.get(backend)
            if not isinstance(b, dict):
                errors.append(f"{path_name}: missing matrix[{group!r}].{backend}")
                continue
            if b.get("status") != "passed":
                errors.append(
                    f"{path_name}: {group}.{backend} status is {b.get('status')!r}, expected 'passed'"
                )
            total = b.get("total")
            compiled = b.get("compiled")
            failed = b.get("failed")
            if not isinstance(total, int) or isinstance(total, bool) or total <= 0:
                errors.append(f"{path_name}: {group}.{backend}.total must be a positive int")
            elif compiled != total:
                errors.append(
                    f"{path_name}: {group}.{backend} compiled {compiled!r} != total {total!r}"
                )
            if failed != 0:
                errors.append(f"{path_name}: {group}.{backend} failed={failed!r}, expected 0")
    failures = data.get("failures")
    if failures != []:
        errors.append(f"{path_name}: failures list must be present and empty")
    return errors


def validate_migration_golden(data, path_name, chemical):
    errors = []
    tool = data.get("tool")
    if not isinstance(tool, dict):
        errors.append(f"{path_name}: missing tool object")
    else:
        check_rel_path(chemical, tool.get("path"), f"{path_name}: tool.path", "file", errors)
        if not nonempty_text(tool.get("command")):
            errors.append(f"{path_name}: tool.command missing/placeholder")
        if tool.get("exit_code") != 0:
            errors.append(f"{path_name}: tool.exit_code is {tool.get('exit_code')!r}, expected 0")
    corpus = data.get("golden_corpus")
    if not isinstance(corpus, dict):
        errors.append(f"{path_name}: missing golden_corpus object")
    else:
        full = check_rel_path(chemical, corpus.get("path"), f"{path_name}: golden_corpus.path", "dir", errors)
        if full is not None:
            try:
                entries = [p for p in full.rglob("*") if p.is_file()]
            except OSError:
                entries = []
            if not entries:
                errors.append(f"{path_name}: golden_corpus path has no files: {corpus.get('path')}")
        cases = corpus.get("cases")
        passed = corpus.get("passed")
        failed = corpus.get("failed")
        if not isinstance(cases, int) or isinstance(cases, bool) or cases <= 0:
            errors.append(f"{path_name}: golden_corpus.cases must be a positive int")
        elif passed != cases:
            errors.append(f"{path_name}: golden_corpus passed {passed!r} != cases {cases!r}")
        if failed != 0:
            errors.append(f"{path_name}: golden_corpus failed={failed!r}, expected 0")
    for flag in ("idempotent", "compile_parity", "run_parity"):
        if data.get(flag) is not True:
            errors.append(f"{path_name}: {flag} must be true")
    return errors


def validate_benchmark_parity(data, path_name, chemical):
    errors = []
    max_pct = data.get("max_regression_pct")
    if not isinstance(max_pct, (int, float)) or isinstance(max_pct, bool) or max_pct > 5.0:
        errors.append(
            f"{path_name}: max_regression_pct must be a number <= 5.0, got {max_pct!r}"
        )
    receipts = data.get("receipts")
    if not isinstance(receipts, list) or not receipts:
        errors.append(f"{path_name}: receipts must be a non-empty list")
        return errors
    for idx, rec in enumerate(receipts):
        if not isinstance(rec, dict):
            errors.append(f"{path_name}: receipts[{idx}] must be an object")
            continue
        for key in ("suite", "workload"):
            if not nonempty_text(rec.get(key), 1):
                errors.append(f"{path_name}: receipts[{idx}].{key} missing/placeholder")
        check_rel_path(chemical, rec.get("path"), f"{path_name}: receipts[{idx}].path", "file", errors)
        if rec.get("status") != "passed":
            errors.append(f"{path_name}: receipts[{idx}].status is {rec.get('status')!r}, expected 'passed'")
        if rec.get("parity_ok") is not True:
            errors.append(f"{path_name}: receipts[{idx}].parity_ok must be true")
        reg = rec.get("regression_pct")
        if not isinstance(reg, (int, float)) or isinstance(reg, bool):
            errors.append(f"{path_name}: receipts[{idx}].regression_pct must be numeric")
            continue
        if reg > 5.0:
            if not nonempty_text(rec.get("explanation"), 3):
                errors.append(
                    f"{path_name}: receipts[{idx}] regression {reg}% > 5% has no explanation"
                )
    return errors


def validate_probes(data, path_name, chemical, feature, audit_script):
    errors = []
    all_paths = []
    for section in ("probes", "apps"):
        entries = data.get(section)
        if not isinstance(entries, list) or not entries:
            errors.append(f"{path_name}: {section} must be a non-empty list")
            continue
        for idx, entry in enumerate(entries):
            if not isinstance(entry, dict):
                errors.append(f"{path_name}: {section}[{idx}] must be an object")
                continue
            full = check_rel_path(chemical, entry.get("path"), f"{path_name}: {section}[{idx}].path", "file", errors)
            if full is not None:
                all_paths.append(entry["path"])
            if entry.get("uses_replacement") is not True:
                errors.append(f"{path_name}: {section}[{idx}].uses_replacement must be true")
            if entry.get("uses_legacy") is not False:
                errors.append(f"{path_name}: {section}[{idx}].uses_legacy must be false")
            for backend in ("tcc", "llvm"):
                if entry.get(backend) != "passed":
                    errors.append(
                        f"{path_name}: {section}[{idx}].{backend} is {entry.get(backend)!r}, expected 'passed'"
                    )
    sanitizers = data.get("sanitizers")
    if not isinstance(sanitizers, dict):
        errors.append(f"{path_name}: missing sanitizers object")
    else:
        for key in ("asan", "ubsan", "tsan"):
            val = sanitizers.get(key)
            if val not in ("passed", "not_applicable"):
                errors.append(
                    f"{path_name}: sanitizers.{key} is {val!r}, expected 'passed' or 'not_applicable'"
                )
            elif val == "not_applicable":
                if not nonempty_text(sanitizers.get(f"{key}_reason"), 3):
                    errors.append(
                        f"{path_name}: sanitizers.{key}=not_applicable requires {key}_reason"
                    )
    # Independently verify probes/apps that live inside default-excluded fixture
    # paths are actually free of legacy syntax (whole-tree audit skips them).
    if audit_script is not None and all_paths:
        direct_probe_paths = [
            p for p in all_paths
            if any(p.replace(os.sep, "/").lstrip("./").startswith(a + "/")
                   or p.replace(os.sep, "/").lstrip("./") == a
                   for a in ALLOWED_FIXTURE_EXCLUSIONS)
        ]
        if direct_probe_paths:
            cmd = [sys.executable, str(audit_script), "--feature", feature,
                   "--root", str(chemical), "--json", "--fixtures"]
            for p in direct_probe_paths:
                cmd += ["--include", p]
            try:
                proc = subprocess.run(cmd, capture_output=True, text=True, timeout=300)
                if proc.returncode != 0:
                    detail = proc.stderr.strip()[:300] or proc.stdout.strip()[:300]
                    errors.append(
                        "fixture probe/app files still contain legacy syntax or audit failed: "
                        + detail
                    )
            except (OSError, subprocess.TimeoutExpired) as exc:
                errors.append(f"could not verify fixture probe/app paths: {exc}")
    return errors


def validate_usage_audit_evidence(data, path_name, fresh):
    errors = []
    for key in ("exit_code", "total_uses", "files_scanned", "files_with_uses", "audit_digest"):
        if key not in data:
            errors.append(f"{path_name}: missing key {key!r}")
    if errors:
        return errors
    if data.get("exit_code") != 0:
        errors.append(f"{path_name}: exit_code is {data.get('exit_code')!r}, expected 0")
    if data.get("total_uses") != 0:
        errors.append(f"{path_name}: total_uses is {data.get('total_uses')!r}, expected 0")
    if data.get("files_with_uses") != 0:
        errors.append(f"{path_name}: files_with_uses is {data.get('files_with_uses')!r}, expected 0")
    if fresh.get("fresh_digest") is None:
        errors.append(f"{path_name}: cannot match because fresh usage audit did not produce JSON")
    else:
        if data.get("audit_digest") != fresh["fresh_digest"]:
            errors.append(
                f"{path_name}: audit_digest does not match fresh current usage audit "
                f"(evidence {data.get('audit_digest')!r}, fresh {fresh['fresh_digest']!r})"
            )
        if data.get("files_scanned") != fresh.get("files_scanned"):
            errors.append(
                f"{path_name}: files_scanned={data.get('files_scanned')!r} does not match "
                f"fresh audit {fresh.get('files_scanned')!r}"
            )
    return errors


def validate_strict_mode(path, feature, head, required):
    errors = []
    if not path.exists():
        if required:
            flag = STRICT_MODE_FEATURES.get(feature, "--deny-legacy-*")
            return [f"missing required strict-mode evidence: {path.name} ({flag})"]
        return errors
    if not path.is_file():
        return [f"not a file: {path.name}"]
    try:
        raw = path.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError) as exc:
        return [f"cannot read {path.name}: {exc}"]
    if not raw.strip():
        return [f"empty file: {path.name}"]
    if PLACEHOLDER_RE.search(raw):
        errors.append(f"{path.name}: contains placeholder marker")
    try:
        data = json.loads(raw)
    except json.JSONDecodeError as exc:
        return errors + [f"{path.name}: invalid JSON: {exc}"]
    if not isinstance(data, dict):
        return errors + [f"{path.name}: top-level JSON must be an object"]
    if data.get("schema") != "chemical-deletion-gate.strict-mode.v1":
        errors.append(f"{path.name}: wrong schema {data.get('schema')!r}")
    if data.get("feature") != feature:
        errors.append(f"{path.name}: feature {data.get('feature')!r} != {feature!r}")
    if not is_commit_match(data.get("commit"), head):
        errors.append(
            f"{path.name}: commit {data.get('commit')!r} does not match current HEAD {head!r}"
        )
    if data.get("status") != "passed":
        errors.append(f"{path.name}: status {data.get('status')!r}, expected 'passed'")
    if data.get("exit_code") != 0:
        errors.append(f"{path.name}: exit_code {data.get('exit_code')!r}, expected 0")
    if data.get("zero_legacy_uses") is not True:
        errors.append(f"{path.name}: zero_legacy_uses must be true")
    if not nonempty_text(data.get("command"), 3):
        errors.append(f"{path.name}: command missing/placeholder")
    log = data.get("log") or data.get("output_excerpt")
    if not nonempty_text(log, 1):
        errors.append(f"{path.name}: log/output_excerpt missing/placeholder")
    return errors


def check_evidence_bundle(feature, chemical, evidence_dir, head, fresh_audit):
    result = {
        "passed": False,
        "evidence_dir": str(evidence_dir),
        "files": {},
        "reasons": [],
    }
    if not evidence_dir.exists() or not evidence_dir.is_dir():
        result["reasons"].append(f"evidence directory not found: {evidence_dir}")
        return result
    artifact_errors = {}
    for name in REQUIRED_EVIDENCE:
        p = evidence_dir / name
        if not p.exists():
            artifact_errors[name] = [f"missing file: {name}"]
        elif not p.is_file():
            artifact_errors[name] = [f"not a file: {name}"]
        elif p.stat().st_size == 0:
            artifact_errors[name] = [f"empty file: {name}"]
        elif PLACEHOLDER_RE.search(p.read_text(encoding="utf-8", errors="replace")):
            artifact_errors[name] = [f"{name}: contains placeholder marker"]

    # migration-report.md
    md_errors = validate_migration_report_md(evidence_dir / "migration-report.md", feature)
    result["files"]["migration-report.md"] = {"passed": not md_errors, "errors": md_errors}

    # JSON files
    data = {}
    specs = {
        "migration-report.json": "chemical-deletion-gate.migration-report.v1",
        "compile-matrix.json": "chemical-deletion-gate.compile-matrix.v1",
        "migration-golden.json": "chemical-deletion-gate.migration-golden.v1",
        "benchmark-parity.json": "chemical-deletion-gate.benchmark-parity.v1",
        "probes.json": "chemical-deletion-gate.probes.v1",
        "usage-audit.json": "chemical-deletion-gate.usage-audit.v1",
    }
    for name, schema in specs.items():
        p = evidence_dir / name
        if name in artifact_errors and artifact_errors[name][0].startswith(("missing", "not a file", "empty")):
            result["files"][name] = {"passed": False, "errors": artifact_errors[name]}
            continue
        d, errs = load_evidence_json(p, feature, head, result, schema)
        if name in artifact_errors:
            errs = artifact_errors[name] + [e for e in errs if "placeholder" not in e]
        if d is not None:
            data[name] = d
            if name == "migration-report.json":
                errs += validate_migration_report_json(d, name, chemical)
            elif name == "compile-matrix.json":
                errs += validate_compile_matrix(d, name)
            elif name == "migration-golden.json":
                errs += validate_migration_golden(d, name, chemical)
            elif name == "benchmark-parity.json":
                errs += validate_benchmark_parity(d, name, chemical)
            elif name == "probes.json":
                errs += validate_probes(d, name, chemical, feature, fresh_audit.get("audit_script"))
            elif name == "usage-audit.json":
                errs += validate_usage_audit_evidence(d, name, fresh_audit)
        result["files"][name] = {"passed": not errs, "errors": errs}

    # strict-mode evidence
    strict_path = evidence_dir / "strict-mode.json"
    strict_required = feature in STRICT_MODE_FEATURES
    strict_errors = validate_strict_mode(strict_path, feature, head, strict_required)
    result["files"]["strict-mode.json"] = {
        "passed": not strict_errors,
        "required": strict_required,
        "errors": strict_errors,
    }

    for name, entry in result["files"].items():
        for err in entry["errors"]:
            result["reasons"].append(err)
    result["passed"] = all(entry["passed"] for entry in result["files"].values()) and not result["reasons"]
    return result


# ---------------------------------------------------------------------------
# Orchestration
# ---------------------------------------------------------------------------

def run_gate(args):
    helper_dir = Path(__file__).resolve().parent
    repo_root = helper_dir.parent
    workspace_root = Path(args.root).resolve() if args.root else repo_root.parent
    if args.chemical:
        chem_arg = Path(args.chemical)
        chemical = chem_arg.resolve() if chem_arg.is_absolute() else (workspace_root / chem_arg).resolve()
    else:
        default_chem = workspace_root / "chemical"
        chemical = default_chem if default_chem.exists() else repo_root
    if not chemical.exists() or not chemical.is_dir():
        raise ValueError(f"chemical repo does not exist: {chemical}")
    if not workspace_root.exists():
        raise ValueError(f"workspace root does not exist: {workspace_root}")

    ledger_arg = Path(args.owner_ledger) if args.owner_ledger else workspace_root / "docs" / "memory-safety-owner-decisions.md"
    ledger_path = ledger_arg if ledger_arg.is_absolute() else (workspace_root / ledger_arg)
    ev_arg = Path(args.evidence_dir) if args.evidence_dir else workspace_root / "docs" / "evidence" / "deletion-gate" / args.feature
    evidence_dir = ev_arg if ev_arg.is_absolute() else (workspace_root / ev_arg)

    head = None
    commit_error = None
    try:
        proc = subprocess.run(["git", "-C", str(chemical), "rev-parse", "HEAD"],
                              capture_output=True, text=True, timeout=30)
        if proc.returncode == 0 and proc.stdout.strip():
            head = proc.stdout.strip()
        else:
            commit_error = (proc.stderr.strip() or "git rev-parse HEAD failed")[:300]
    except (OSError, subprocess.TimeoutExpired) as exc:
        commit_error = str(exc)

    owner = check_owner_approval(args.feature, ledger_path)
    usage = run_usage_audit(args.feature, chemical, helper_dir)
    evidence = check_evidence_bundle(args.feature, chemical, evidence_dir, head, usage)

    reasons = []
    if commit_error:
        reasons.append(f"cannot determine current chemical commit: {commit_error}")
    reasons.extend(owner["reasons"])
    reasons.extend(usage["reasons"])
    reasons.extend(evidence["reasons"])
    if commit_error:
        # Evidence checks that need HEAD already report commit mismatch; keep
        # a clear top-level reason too.
        pass

    ready = (not commit_error) and owner["passed"] and usage["passed"] and evidence["passed"]
    missing = []
    if not owner["passed"]:
        missing.extend(owner["reasons"])
    if not usage["passed"]:
        missing.extend(usage["reasons"])
    if not evidence["passed"]:
        missing.extend(evidence["reasons"])
    if commit_error:
        missing.append(f"chemical commit unavailable: {commit_error}")

    result = {
        "schema": SCHEMA_VERSION,
        "feature": args.feature,
        "workspace_root": str(workspace_root),
        "chemical_repo": str(chemical),
        "chemical_commit": head,
        "owner_ledger": str(ledger_path),
        "evidence_dir": str(evidence_dir),
        "dry_run": bool(args.dry_run),
        "ready": bool(ready),
        "verdict": "READY" if ready else "NOT READY",
        "checks": {
            "owner_approval": owner,
            "zero_legacy_usage": usage,
            "evidence_bundle": evidence,
        },
        "summary": {
            "legacy_uses": usage.get("total_uses"),
            "files_scanned": usage.get("files_scanned"),
            "files_with_uses": usage.get("files_with_uses"),
            "uses_by_area": usage.get("uses_by_area", {}),
            "uses_by_category": usage.get("uses_by_category", {}),
            "loc_lines": usage.get("loc_lines"),
            "matched_lines": usage.get("matched_lines"),
            "required_od_rows": FEATURE_DECISIONS[args.feature],
            "evidence_files": sorted(evidence.get("files", {}).keys()),
        },
        "missing": missing,
        "reasons": reasons,
    }
    return result


def human_report(result):
    lines = []
    lines.append(f"DELETION READINESS GATE: feature={result['feature']}")
    lines.append(f"verdict: {result['verdict']}  (dry-run={result['dry_run']}; no removal is performed)")
    lines.append(f"workspace: {result['workspace_root']}")
    lines.append(f"chemical: {result['chemical_repo']}  commit={result['chemical_commit']}")
    lines.append(f"owner ledger: {result['owner_ledger']}")
    lines.append(f"evidence dir: {result['evidence_dir']}")
    lines.append("")
    checks = result["checks"]

    owner = checks["owner_approval"]
    lines.append(
        f"[{'PASS' if owner['passed'] else 'FAIL'}] owner approval "
        f"(required rows: {', '.join(owner['required_rows'])})"
    )
    for od in owner["required_rows"]:
        info = owner["rows"].get(od, {})
        if info.get("present"):
            state = "ok" if info.get("passed") else "FAIL"
            lines.append(
                f"  - {od}: {state}; decision={info.get('decision')!r} date={info.get('date')!r} "
                f"evidence={'yes' if info.get('evidence_present') else 'NO'} "
                f"rollback={'yes' if info.get('rollback_present') else 'NO'}"
            )
            for err in info.get("errors", []):
                lines.append(f"      {err}")
        else:
            lines.append(f"  - {od}: FAIL; row missing")

    usage = checks["zero_legacy_usage"]
    lines.append(
        f"[{'PASS' if usage['passed'] else 'FAIL'}] zero legacy usage "
        f"(fresh audit of current first-party tree; default fixtures excluded)"
    )
    if usage.get("total_uses") is not None:
        lines.append(
            f"  - uses={usage['total_uses']} files_with_uses={usage['files_with_uses']} "
            f"files_scanned={usage['files_scanned']} loc_lines={usage.get('loc_lines')} "
            f"matched_lines={usage.get('matched_lines')} exit={usage.get('exit_code')}"
        )
        lines.append(
            "  - by_area: " + json.dumps(usage.get("uses_by_area", {}), sort_keys=True)
        )
        lines.append(
            "  - by_category: " + json.dumps(usage.get("uses_by_category", {}), sort_keys=True)
        )
    for reason in usage["reasons"]:
        lines.append(f"  - {reason}")

    evidence = checks["evidence_bundle"]
    lines.append(f"[{'PASS' if evidence['passed'] else 'FAIL'}] migration evidence bundle")
    for name in sorted(evidence["files"]):
        entry = evidence["files"][name]
        req = "" if entry.get("required", True) else " (optional)"
        lines.append(f"  - {name}{req}: {'ok' if entry['passed'] else 'FAIL'}")
        for err in entry["errors"]:
            lines.append(f"      {err}")
    if not evidence["files"]:
        for reason in evidence["reasons"]:
            lines.append(f"  - {reason}")

    lines.append("")
    if result["ready"]:
        lines.append("RESULT: READY — all deletion-gate checks passed (owner approval + zero legacy use + evidence).")
    else:
        lines.append("RESULT: NOT READY — do not delete/remove the legacy feature or default.")
        lines.append("Missing/failed requirements:")
        seen = set()
        for reason in result["missing"]:
            if reason not in seen:
                seen.add(reason)
                lines.append(f"  - {reason}")
    if result["dry_run"]:
        lines.append("dry-run: no compiler/source/ledger/evidence files were modified; exit status still reflects readiness.")
    return "\n".join(lines)


def main(argv=None):
    ap = argparse.ArgumentParser(
        prog="deletion-gate.sh",
        description="Fail-closed deletion readiness gate (owner approval + zero usage + migration evidence).",
    )
    ap.add_argument("--feature", required=True,
                    help="lifetimes|call-modes|linear-std|closures|caps|std-api-removal")
    ap.add_argument("--root", help="workspace root (default: parent of chemical repo)")
    ap.add_argument("--chemical", help="chemical repo path (default: <root>/chemical)")
    ap.add_argument("--owner-ledger",
                    help="owner decision ledger path (default: <root>/docs/memory-safety-owner-decisions.md)")
    ap.add_argument("--evidence-dir",
                    help="evidence dir (default: <root>/docs/evidence/deletion-gate/<feature>)")
    ap.add_argument("--json", action="store_true", help="emit machine-readable JSON result")
    ap.add_argument("--report", help="write report to this path (report is still written when NOT READY)")
    ap.add_argument("--dry-run", action="store_true",
                    help="run all checks without modifying the checkout; still exits nonzero if NOT READY")
    args = ap.parse_args(argv)

    if args.feature not in FEATURE_DECISIONS:
        print(
            f"deletion-gate: error: unknown feature {args.feature!r}; expected one of "
            + ", ".join(sorted(FEATURE_DECISIONS)),
            file=sys.stderr,
        )
        return 2
    try:
        result = run_gate(args)
    except ValueError as exc:
        print(f"deletion-gate: error: {exc}", file=sys.stderr)
        return 2
    except Exception as exc:  # unexpected tool error: fail closed with exit 2
        print(f"deletion-gate: internal error: {exc}", file=sys.stderr)
        return 2

    if args.json:
        text = json.dumps(result, indent=2, sort_keys=False)
    else:
        text = human_report(result)
    print(text)

    if args.report:
        try:
            rp = Path(args.report)
            if rp.parent and not rp.parent.exists():
                rp.parent.mkdir(parents=True, exist_ok=True)
            rp.write_text(text + "\n", encoding="utf-8")
        except OSError as exc:
            print(f"deletion-gate: error: cannot write report: {exc}", file=sys.stderr)
            return 2
    return 0 if result["ready"] else 1


if __name__ == "__main__":
    sys.exit(main())
