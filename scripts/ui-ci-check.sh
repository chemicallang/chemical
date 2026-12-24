#!/usr/bin/env bash
# P6.5 cross-platform CI matrix checker.
#
#   scripts/ui-ci-check.sh --check        validate workflows + print the matrix
#   scripts/ui-ci-check.sh --matrix       print the implemented/blocked/not-applicable matrix
#   scripts/ui-ci-check.sh --json         machine-readable validation + matrix
#   scripts/ui-ci-check.sh --self-test    prove the checker rejects bad workflows
#
# This runs entirely locally. It never starts a display, a compiler, or a
# network request. It validates the YAML shape, job names, action pins, script
# paths, shell script flags (`--help`), PowerShell script flags (declared
# $Param variables, checked statically because pwsh may be absent), artifact
# retention, Windows static-check tools/triggers, and the flake policy. A
# missing target is reported as `blocked` or `not-applicable`, never as a pass.
#
# Exit codes: 0 checks pass, 1 validation failure, 2 usage, 3 blocked (PyYAML
# is required for local validation; install python3-yaml).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Prefer python3 (Linux CI); on Git Bash for Windows `python3` is often the
# broken Microsoft Store alias while the real Python 3 is `python`.
PY="${PYTHON:-}"
if [ -z "$PY" ]; then
  if command -v python3 >/dev/null 2>&1 && python3 -c 'import sys' >/dev/null 2>&1; then
    PY=python3
  elif command -v python >/dev/null 2>&1 && python -c 'import sys' >/dev/null 2>&1; then
    PY=python
  else
    PY=python3
  fi
fi
exec "$PY" - "$ROOT" "$@" <<'PY'
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

root = Path(sys.argv[1])
args = sys.argv[2:]

try:
    import yaml
except Exception as exc:  # pragma: no cover - environment gate
    print(
        "ui-ci-check: BLOCKED: PyYAML is required for workflow validation "
        f"({exc}); install python3-yaml or pip install pyyaml",
        file=sys.stderr,
    )
    sys.exit(3)

UI_WORKFLOW = root / ".github/workflows/ui.yml"
NIGHTLY_WORKFLOW = root / ".github/workflows/ui-bench-nightly.yml"
COMPARE_WORKFLOW = root / ".github/workflows/ui-compare.yml"
CI_DOC = root / "lang/docs/ui/CI.md"

# Jobs that must exist and must be hard gates (no continue-on-error).
REQUIRED_JOBS = [
    "contracts",
    "linux-headless",
    "linux-xvfb-gtk",
    "linux-wayland-headless",
    "linux-goldens",
    "contract-snippets",
    "bench-counters",
    "windows-native",
]

# Targets that must NOT be silently faked with a green job. Windows now has a
# real headless/device-independent job (windows-native); macOS still needs a
# real native host, GPU functional CI needs a real GPU UI renderer/runner, and
# WASM Playwright needs a WASM backend/bundle (P3.7/P3.13). They are reported
# blocked or not-applicable in the matrix instead.
FORBIDDEN_JOBS = [
    "windows-gpu", "macos", "macos-native",
    "wasm", "wasm-playwright", "gpu", "gpu-functional",
    "lavapipe", "swiftshader", "warp",
]

# Each implemented target must really contain the command/flag/dependency that
# makes it a gate. This catches a job that exists by name but was hollowed out.
JOB_MARKERS = {
    "contracts": [
        "ui-ci-check.sh --check", "ui-verify.sh --self-test",
        "ui-api-index.sh --check", "ui-bench.sh --self-test",
    ],
    "linux-headless": [
        "ui-test.sh --tcc --filter headless",
        "ui-test.sh --tcc --no-build --filter uitest",
        "--filter semantics", "--filter audit",
    ],
    "linux-xvfb-gtk": [
        "xvfb-run", "libgtk-3-dev", "LIBGL_ALWAYS_SOFTWARE",
        "--filter gtk", "--filter a11y", "dbus-run-session",
    ],
    "linux-wayland-headless": [
        "weston", "GDK_BACKEND", "--filter gtk",
    ],
    "linux-goldens": [
        "ui-goldens.sh --check",
    ],
    "contract-snippets": [
        "build.sh --llvm", "--filter contract",
        "ui-test.sh --llvm --filter headless",
        "ui-test.sh --llvm --no-build --filter uitest",
    ],
    "bench-counters": [
        "build.sh --llvm", "ui-bench.sh --all --both",
        "--compare",
    ],
    "windows-native": [
        "windows-latest",
        "scripts/setup.ps1 -WithLlvm",
        "scripts/build.ps1 -Jobs",
        "scripts/ui-ci-windows.ps1 -Compiler llvm",
        "actions/upload-artifact@v4",
        "retention-days",
    ],
}

# Pure-Python static checks that Windows CI must run and that must trigger the
# UI workflow when changed. Kept in sync with scripts/ui-ci-windows.ps1.
WINDOWS_STATIC_SCRIPTS = [
    "scripts/ui_catalog.py",
    "scripts/ui_gen_theme.py",
    "scripts/ui_gen_design.py",
    "scripts/ui_goldens.py",
    "scripts/ui_bench.py",
    "scripts/ui_lint.py",
    "scripts/ui_api_index.py",
    "scripts/ui_chemical_only.py",
]

WINDOWS_TOOL_MARKERS = {
    "scripts/ui-ci-windows.ps1": [
        "ui_catalog.py", "ui_gen_theme.py", "ui_goldens.py", "ui_bench.py",
        "ui_lint.py", "'--fixtures'", "ui_api_index.py",
        "ui_chemical_only.py", "--self-test",
    ],
    "scripts/ui-test.ps1": [
        "ui_lint.py", "filterName -eq 'lint'",
    ],
}

MATRIX = [
    ("linux-contracts", "implemented",
     "contracts: self-test, API index, P0.3a, bench self-test, CI policy"),
    ("linux-headless", "implemented",
     "linux-headless: headless, uitest, semantics, audit (TCC)"),
    ("linux-xvfb-gtk", "implemented",
     "linux-xvfb-gtk: Xvfb + GTK3 + llvmpipe; gtk, headless, a11y fixture"),
    ("linux-wayland-headless", "implemented",
     "linux-wayland-headless: weston headless + GTK; unverified on this host"),
    ("linux-goldens", "implemented",
     "linux-goldens: ui-goldens.sh --check (TCC)"),
    ("linux-llvm-headless", "implemented",
     "contract-snippets: LLVM contract + headless + uitest"),
    ("linux-bench-counters", "implemented",
     "bench-counters: deterministic counters, TCC + LLVM"),
    ("flake-policy", "implemented",
     "lang/docs/ui/CI.md + checker: no continue-on-error/retry without FLAKE-ID"),
    ("ui-comparison-matrix", "implemented",
     "ui-compare.yml: egui/iced/Qt/GTK/Flutter + Chemical reference; blocked with no pair"),
    ("windows-native", "implemented",
     "windows-native (windows-latest): setup.ps1 + build.ps1 build Compiler/TCCCompiler; Python static checks (catalog, theme, goldens, bench self-test, ui_lint.py + fixtures, ui_api_index.py --check, ui_chemical_only.py + self-test); LLVM contract + headless/device-independent suite (scaffold, headless, uitest, semantics, audit, windows); standalone ui_win32/ui_windows_text/ui_windows_gpu modules run when present (absent = explicit NOT PRESENT, never counted as pass); no interactive-GUI/GPU claim"),
    ("macos-native", "blocked",
     "no native macOS CI host/host implementation verified in this packet"),
    ("gpu-functional-lavapipe", "not-applicable",
     "P3.11a-e Vulkan primitives exercised by --filter gpu; no GPU display-list UI renderer or functional GPU UI render CI"),
    ("gpu-functional-swiftshader", "not-applicable",
     "no WebGPU/WebGL renderer or JS/WASM backend"),
    ("gpu-functional-warp", "not-applicable",
     "no D3D12 renderer and no functional GPU UI render CI claim (Windows job is headless/device-independent only)"),
    ("wasm-playwright", "not-applicable",
     "no WASM backend/bundle in this packet (P3.7/P3.13)"),
]

SCRIPT_RE = re.compile(r'(?<![\w./-])((?:\./)?scripts/[A-Za-z0-9_./-]+\.(?:sh|ps1))')
FLAG_RE = re.compile(r'(--[A-Za-z0-9][A-Za-z0-9_-]*)')
PS1_FLAG_RE = re.compile(r'(-[A-Za-z][A-Za-z0-9_-]*)')
HELP_CACHE = {}
PS1_TEXT_CACHE = {}
FILTERS = set()


def usage_error(msg):
    print(f"ui-ci-check: {msg}", file=sys.stderr)
    print("Usage: scripts/ui-ci-check.sh [--check|--matrix|--json|--self-test]", file=sys.stderr)
    sys.exit(2)


for arg in args:
    if arg in ("--check", "--matrix", "--json", "--self-test", "--help", "-h"):
        continue
    usage_error(f"unknown argument '{arg}'")

if "--help" in args or "-h" in args:
    print(
        "Usage: scripts/ui-ci-check.sh [--check] [--matrix] [--json] [--self-test]\n\n"
        "  --check      validate ui.yml, ui-bench-nightly.yml and the flake policy\n"
        "  --matrix     print implemented/blocked/not-applicable targets\n"
        "  --json       machine-readable result\n"
        "  --self-test  mutate a workflow and prove the checker rejects it\n"
    )
    sys.exit(0)

MODE = "check"
if "--matrix" in args:
    MODE = "matrix"
if "--self-test" in args:
    MODE = "self-test"
JSON_OUT = "--json" in args


def help_text(script):
    if script in HELP_CACHE:
        return HELP_CACHE[script]
    path = root / script
    commands = [[str(path), "--help"]]
    if os.name == "nt":
        # Git Bash scripts are not directly executable by CreateProcess on
        # Windows; run them through bash. Linux uses the shebang + exec bit.
        bash = shutil.which("bash")
        candidates = [bash] if bash else []
        candidates += [
            r"C:\Program Files\Git\bin\bash.exe",
            r"C:\Program Files\Git\usr\bin\bash.exe",
        ]
        commands = []
        for candidate in candidates:
            if candidate and Path(candidate).is_file():
                commands.append([
                    candidate, str(path).replace("\\", "/"), "--help"
                ])
    text = ""
    for cmd in commands:
        try:
            proc = subprocess.run(
                cmd, cwd=str(root), capture_output=True,
                text=True, timeout=30,
            )
            out = (proc.stdout or "") + "\n" + (proc.stderr or "")
            if out.strip():
                text = out
                break
        except Exception:
            continue
    HELP_CACHE[script] = text
    return text


def load_filters():
    global FILTERS
    text = help_text("scripts/ui-test.sh")
    m = re.search(r'--filter <tag\|glob>\s+([^\n]+)', text)
    if not m:
        return
    line = m.group(1).split("(default")[0]
    FILTERS = {x.strip() for x in line.split("|") if x.strip()}


load_filters()


def ps1_text(script):
    if script not in PS1_TEXT_CACHE:
        PS1_TEXT_CACHE[script] = (root / script).read_text(
            encoding="utf-8", errors="replace"
        )
    return PS1_TEXT_CACHE[script]


def check_run(run, where):
    errors = []
    for lineno, line in enumerate(run.splitlines(), 1):
        for m in SCRIPT_RE.finditer(line):
            script = m.group(1)
            if script.startswith("./"):
                script = script[2:]
            path = root / script
            label = f"{where}: line {lineno}: {script}"
            if not path.is_file():
                errors.append(f"{label}: script does not exist")
                continue
            tail = line[m.end():]
            if script.endswith(".ps1"):
                # PowerShell scripts have no exec bit on Windows and may be
                # checked on a host without pwsh. Validate parameters statically
                # against the declared `$Param` names in the script text.
                tail = re.split(r'(\||;|&&|\|\|)', tail, maxsplit=1)[0]
                text = ps1_text(script)
                for flag in sorted(set(PS1_FLAG_RE.findall(tail))):
                    bare = flag[1:].split(":", 1)[0]
                    if not re.search(r'(?i)\$' + re.escape(bare) + r'\b', text):
                        errors.append(
                            f"{label}: {flag} is not a declared parameter/variable "
                            f"in `{script}`"
                        )
                continue
            # Windows Python/stat has no POSIX execute bits; CI/Linux enforces it.
            if os.name != "nt" and not (path.stat().st_mode & 0o111):
                errors.append(f"{label}: script is not executable")
                continue
            # Stop at shell composition so flags of a later command are not
            # attributed to this script.
            tail = re.split(r'(\||;|&&|\|\|)', tail, maxsplit=1)[0]
            flags = set(FLAG_RE.findall(tail))
            help_out = help_text(script)
            for flag in sorted(flags):
                bare = flag.split("=", 1)[0]
                if bare not in help_out:
                    errors.append(
                        f"{label}: {flag} is not accepted by `{script} --help`"
                    )
            if script == "scripts/ui-test.sh":
                fm = re.search(r'--filter(?:=|\s+)([A-Za-z0-9_*-]+)', tail)
                if fm and FILTERS and fm.group(1) not in FILTERS:
                    errors.append(
                        f"{label}: unknown ui-test filter '{fm.group(1)}'"
                    )
    return errors


def check_workflow(doc, label, check_commands=True, check_jobs=True):
    errors = []
    if not isinstance(doc, dict):
        return [f"{label}: top level is not a mapping"]
    jobs = doc.get("jobs")
    if not isinstance(jobs, dict) or not jobs:
        return [f"{label}: missing or empty jobs mapping"]

    perms = doc.get("permissions")
    if not isinstance(perms, dict) or perms.get("contents") != "read":
        errors.append(f"{label}: permissions.contents must be read")

    if check_jobs:
        for req in REQUIRED_JOBS:
            if req not in jobs:
                errors.append(f"{label}: missing required job '{req}'")
        for bad in FORBIDDEN_JOBS:
            if bad in jobs:
                errors.append(
                    f"{label}: job '{bad}' is not a real target in this packet; "
                    "remove it or implement and validate it (no fake/continue-on-error)"
                )
        for job_name, markers in JOB_MARKERS.items():
            if job_name not in jobs:
                continue
            text = yaml.safe_dump(jobs[job_name], sort_keys=False)
            for marker in markers:
                if marker not in text:
                    errors.append(
                        f"{label}:{job_name}: missing required command/marker "
                        f"'{marker}' (hollowed-out job)"
                    )
        # PyYAML 1.1 parses the bare `on:` key as boolean True.
        triggers = doc.get("on")
        if triggers is None:
            triggers = doc.get(True)
        if isinstance(triggers, dict):
            for event in ("push", "pull_request"):
                cfg = triggers.get(event)
                paths = cfg.get("paths") if isinstance(cfg, dict) else None
                if not isinstance(paths, list):
                    errors.append(f"{label}: on.{event}.paths missing or not a list")
                    continue
                for script_path in WINDOWS_STATIC_SCRIPTS:
                    if script_path not in paths:
                        errors.append(
                            f"{label}: on.{event}.paths missing '{script_path}' "
                            "(Windows static check trigger)"
                        )

    for job_name, job in jobs.items():
        where = f"{label}:{job_name}"
        if not isinstance(job, dict):
            errors.append(f"{where}: job is not a mapping")
            continue
        if "runs-on" not in job:
            errors.append(f"{where}: missing runs-on")
        if not isinstance(job.get("steps"), list) or not job["steps"]:
            errors.append(f"{where}: missing steps")
            continue
        if "continue-on-error" in job:
            errors.append(
                f"{where}: continue-on-error is forbidden on a required UI job"
            )
        for idx, step in enumerate(job["steps"]):
            sw = f"{where}:step{idx + 1}"
            if not isinstance(step, dict):
                errors.append(f"{sw}: step is not a mapping")
                continue
            if "continue-on-error" in step:
                errors.append(
                    f"{sw}: continue-on-error is forbidden (no silent pass)"
                )
            cond = step.get("if")
            if isinstance(cond, bool) and cond is False:
                errors.append(f"{sw}: `if: false` silently skips the step")
            if isinstance(cond, str) and cond.strip().lower() in (
                "false", "${{ false }}", "${{false}}",
            ):
                errors.append(f"{sw}: `if: {cond}` silently skips the step")
            uses = step.get("uses")
            if uses:
                if not isinstance(uses, str):
                    errors.append(f"{sw}: uses is not a string")
                elif not uses.startswith("./") and not re.search(r"@v\d+$", uses):
                    errors.append(
                        f"{sw}: action '{uses}' is not pinned to a major version (@vN)"
                    )
                if uses.startswith("actions/upload-artifact"):
                    with_ = step.get("with") or {}
                    if "retention-days" not in with_:
                        errors.append(
                            f"{sw}: upload-artifact needs an explicit retention-days"
                        )
                    if "if-no-files-found" not in with_:
                        errors.append(
                            f"{sw}: upload-artifact needs if-no-files-found"
                        )
            run = step.get("run")
            if isinstance(run, str) and check_commands:
                errors.extend(check_run(run, sw))
    return errors


def load_yaml(path):
    try:
        return yaml.safe_load(path.read_text(encoding="utf-8")), None
    except Exception as exc:
        return None, f"{path}: YAML parse error: {exc}"


def validate_all(check_commands=True):
    errors = []
    if not UI_WORKFLOW.is_file():
        errors.append(f"missing {UI_WORKFLOW}")
    if not NIGHTLY_WORKFLOW.is_file():
        errors.append(f"missing {NIGHTLY_WORKFLOW}")
    if errors:
        return errors
    ui, err = load_yaml(UI_WORKFLOW)
    if err:
        errors.append(err)
    else:
        errors.extend(check_workflow(ui, "ui.yml", check_commands=check_commands))
    if not COMPARE_WORKFLOW.is_file():
        errors.append(f"missing {COMPARE_WORKFLOW}")
    else:
        compare, err = load_yaml(COMPARE_WORKFLOW)
        if err:
            errors.append(err)
        else:
            errors.extend(check_workflow(
                compare, "ui-compare.yml",
                check_commands=False, check_jobs=False,
            ))
            jobs = compare.get("jobs") or {}
            for required in ("compare", "chemical", "report"):
                if required not in jobs:
                    errors.append(f"ui-compare.yml: missing job '{required}'")
            matrix = (((jobs.get("compare") or {}).get("strategy") or {}).get("matrix") or {}).get("toolkit")
            expected = ["egui", "iced", "qt", "gtk", "flutter"]
            if matrix != expected:
                errors.append(
                    f"ui-compare.yml: compare matrix must be {expected}, got {matrix!r}"
                )
    nightly, err = load_yaml(NIGHTLY_WORKFLOW)
    if err:
        errors.append(err)
    else:
        errors.extend(check_workflow(
            nightly, "ui-bench-nightly.yml",
            check_commands=check_commands,
            check_jobs=False,
        ))
        if "nightly" not in (nightly.get("jobs") or {}):
            errors.append("ui-bench-nightly.yml: missing job 'nightly'")
    if not CI_DOC.is_file():
        errors.append("missing lang/docs/ui/CI.md (flake policy)")
    else:
        text = CI_DOC.read_text(encoding="utf-8").lower()
        for phrase in ("no silent skip", "flake-id", "retention", "not-applicable",
                       "windows-latest", "windows-native"):
            if phrase not in text:
                errors.append(f"lang/docs/ui/CI.md: missing policy phrase '{phrase}'")
    for script, markers in WINDOWS_TOOL_MARKERS.items():
        path = root / script
        if not path.is_file():
            errors.append(f"missing {script} (Windows UI CI tool)")
            continue
        text = path.read_text(encoding="utf-8", errors="replace")
        for marker in markers:
            if marker not in text:
                errors.append(
                    f"{script}: missing Windows static-check marker '{marker}'"
                )
    return errors


def matrix_rows():
    return [
        {"target": t, "status": s, "note": n}
        for t, s, n in MATRIX
    ]


def print_matrix():
    rows = matrix_rows()
    width = max(len(r["target"]) for r in rows) + 2
    print(f"{'TARGET':<{width}}{'STATUS':<16}NOTE")
    for r in rows:
        print(f"{r['target']:<{width}}{r['status']:<16}{r['note']}")
    return rows


def self_test():
    text = UI_WORKFLOW.read_text(encoding="utf-8")
    cases = []
    ok = True

    def add_case(name, mutation, check_commands=False):
        nonlocal ok
        if mutation == text:
            print(f"ui-ci-check: self-test FAIL: could not inject {name}", file=sys.stderr)
            ok = False
            return
        doc, err = load_yaml_from_text(mutation)
        cases.append((name, doc, err, True, check_commands))

    add_case(
        "continue-on-error",
        text.replace("  contracts:\n", "  contracts:\n    continue-on-error: true\n", 1),
    )
    add_case(
        "unpinned action",
        text.replace("actions/checkout@v4", "actions/checkout@main", 1),
    )
    add_case(
        "missing required job",
        text.replace("  linux-headless:\n", "  linux-headless-disabled:\n", 1),
    )
    add_case(
        "missing windows job",
        text.replace("  windows-native:\n", "  windows-native-disabled:\n", 1),
    )
    add_case(
        "hollow windows job (setup marker removed)",
        text.replace("scripts/setup.ps1 -WithLlvm", "scripts/setup.ps1", 1),
    )
    add_case(
        "bad PowerShell flag",
        text.replace(
            "scripts/ui-ci-windows.ps1 -Compiler llvm",
            "scripts/ui-ci-windows.ps1 -Compiler llvm -NotAFlag",
            1,
        ),
        check_commands=True,
    )
    add_case(
        "missing Windows static trigger path",
        text.replace("      - 'scripts/ui_lint.py'\n", "", 1),
    )

    for name, doc, err, expect_fail, check_commands in cases:
        if err:
            errs = [err]
        else:
            errs = check_workflow(
                doc, f"self-test:{name}", check_commands=check_commands
            )
        if expect_fail and not errs:
            print(f"ui-ci-check: self-test FAIL: {name} was accepted", file=sys.stderr)
            ok = False
        elif expect_fail:
            print(f"ui-ci-check: self-test PASS: rejected {name}", file=sys.stderr)
    if ok:
        print(
            "ui-ci-check: self-test PASS (continue-on-error, action pin, missing "
            "Linux/Windows job, hollow Windows job marker, bad PowerShell flag, "
            "missing Windows static trigger path rejected)",
            file=sys.stderr,
        )
        return 0
    return 1


def load_yaml_from_text(text):
    try:
        return yaml.safe_load(text), None
    except Exception as exc:
        return None, f"YAML parse error: {exc}"


if MODE == "self-test":
    sys.exit(self_test())

if MODE == "matrix":
    rows = print_matrix()
    if JSON_OUT:
        print(json.dumps({"schema": 1, "targets": rows}, indent=2))
    sys.exit(0)

errors = validate_all(check_commands=True)
rows = matrix_rows()
if JSON_OUT:
    print(json.dumps({
        "schema": 1,
        "ok": not errors,
        "errors": errors,
        "targets": rows,
    }, indent=2))
else:
    print("UI CI target matrix:")
    print_matrix()
    if errors:
        print("\nui-ci-check: FAIL", file=sys.stderr)
        for e in errors:
            print(f"  {e}", file=sys.stderr)
    else:
        print("\nui-ci-check: PASS (workflows, script paths/flags, PowerShell "
              "params, action pins, retention, no continue-on-error, flake policy)")
sys.exit(1 if errors else 0)
PY
