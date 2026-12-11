#!/usr/bin/env python3
"""P6.6b live runtime 200% reflow probe for all four example apps.

Runs the real GTK app (hidden, opacity 0), focuses its real window, presses the
real ``Ctrl+=`` shortcut twice through the debug input path, then asserts:

  * the host state reports text_scale 2.0;
  * the real semantics audit reports 0 errors and no UI-A11Y-013 overflow;
  * the app's key controls still have real non-zero bounds, and anything that
    is clipped is inside a scroll container (not clipped by the root);
  * keyboard focus still round-trips semantic focus -> AT-SPI FOCUSED.

Wide = the host's available logical viewport (HiDPI 2x on this host), narrow =
480x416. The exact viewport is recorded; the screen's DPR caps the maximum
logical size, so this is documented rather than silently reduced.

Exit: 0 pass, 1 failure, 3 blocked, 2 usage.
"""
import argparse
import os
import subprocess
import sys
import time

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(SCRIPT_DIR)
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

import ui_a11y_examples as base  # noqa: E402
import ui_a11y_live as live  # noqa: E402


def build_app(backend, name, build_dir):
    spec = live.APPS[name]
    compiler = os.path.join(ROOT, "cmake-build-debug",
                            "TCCCompiler" if backend == "tcc" else "Compiler")
    if not os.path.isfile(compiler):
        return None, f"compiler not found: {compiler}"
    os.makedirs(build_dir, exist_ok=True)
    out = os.path.join(build_dir, f"ui_{name}_{backend}")
    log_path = os.path.join(build_dir, f"ui_{name}_{backend}.build.log")
    with open(log_path, "w", encoding="utf-8") as log:
        proc = subprocess.run(
            [compiler, os.path.join(ROOT, spec["module"]), "-o", out,
             "--mode", "debug_quick", "--no-cache"],
            cwd=ROOT, stdout=log, stderr=subprocess.STDOUT,
        )
    if proc.returncode != 0:
        return None, f"build failed (see {log_path})"
    return out, None


def scale_to_200(app, out, timeout=8.0):
    expected = app.state().get("text_scale", 1.0)
    presses = 0
    # Ctrl+= cycles 1.0 -> 1.25 -> 2.0. Poll the real host state after each.
    while presses < 4 and float(app.state().get("text_scale") or 1.0) < 1.99:
        app.key("Ctrl+=", wait=False)
        presses += 1
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            now = float(app.state().get("text_scale") or 1.0)
            if now > float(expected):
                break
            time.sleep(0.05)
        expected = now
        out.append(f"  ctrl+= press {presses} -> text_scale={now:.2f}")
    final = float(app.state().get("text_scale") or 0.0)
    if abs(final - 2.0) > 0.01:
        return False, f"text_scale is {final}, expected 2.0 after {presses} press(es)"
    return True, ""


def check_audit(app, out):
    report = app.audit()
    errors = int(report.get("errors", 0))
    warnings = int(report.get("warnings", 0))
    codes = [f.get("code") or "" for f in report.get("findings", [])]
    overflow = [c for c in codes if c == "UI-A11Y-013"]
    clipped_interactive = [c for c in codes if c == "UI-A11Y-004"]
    out.append(
        f"  audit errors={errors} warnings={warnings} "
        f"overflow(013)={len(overflow)} clipped-interactive(004)={len(clipped_interactive)}"
    )
    if errors != 0:
        return False, f"audit reported {errors} error(s)"
    if overflow:
        return False, "audit reported UI-A11Y-013 overflow"
    return True, ""


def check_nodes(app, spec, out):
    snap = app.tree()
    nodes = live.semantic_nodes(snap)
    by_label = {}
    for node in nodes:
        label = node.get("label") or ""
        if label:
            by_label.setdefault(label, []).append(node)
    for wanted in (spec.get("anchor"), spec.get("entry"), spec.get("activation")):
        if not wanted:
            continue
        matches = by_label.get(wanted, [])
        if not matches:
            return False, f"key control {wanted!r} is missing from the semantics tree"
        for node in matches:
            bounds = node.get("bounds") or {}
            if bounds.get("w", 0) <= 0 or bounds.get("h", 0) <= 0:
                return False, f"key control {wanted!r} has zero bounds"
            if node.get("clipped") and not node.get("in_scroll") and not node.get("scrollable"):
                return False, f"key control {wanted!r} is clipped outside any scroll container"
    out.append(
        f"  key controls present anchor={spec.get('anchor')!r} "
        f"entry={spec.get('entry')!r} activation={spec.get('activation')!r}"
    )
    return True, ""


def theme_toggle(app, out, timeout=4.0):
    before = (app.state().get("theme") or "").lower()
    app.key("Ctrl+Shift+D", wait=False)
    deadline = time.monotonic() + timeout
    after = before
    while time.monotonic() < deadline:
        after = (app.state().get("theme") or "").lower()
        if after != before:
            break
        time.sleep(0.05)
    if after == before:
        return False, f"Ctrl+Shift+D did not change the theme (still {before})"
    out.append(f"  theme toggle: {before or '?'} -> {after}")
    return True, ""


def focus_roundtrip(app, Atspi, atspi_app, out):
    app.key("Escape")
    time.sleep(0.2)
    before = live.semantic_focused(app.tree())
    before_id = live.semantic_identity(before)
    app.key("Tab")
    sem = live.wait_semantic_focus(app, before_id, timeout=2.0)
    if sem is None:
        return False, "Tab produced no semantic focus at 200%"
    atk = live.wait_focused_name(Atspi, atspi_app, sem.get("label") or "", timeout=2.0)
    if atk is None or (atk.get("name") or "") != (sem.get("label") or ""):
        return False, (
            f"focus round-trip mismatch at 200%: semantic {live.node_display(sem)} "
            f"vs AT-SPI {atk.get('name') if atk else None!r}"
        )
    out.append(
        f"  focus round-trip: {sem.get('role')} {sem.get('label')!r} "
        f"-> AT-SPI {atk.get('role')} {atk.get('name')!r}"
    )
    return True, ""


def run_size(Atspi, name, exe, spec, size_label, width, height, out):
    app = live.LiveApp(name, exe, width=width, height=height, headed=False,
                       extra_env={"CHEMICAL_UI_A11Y_LOG": "1"})
    try:
        app.start()
        atspi_app = live.find_app(Atspi, app.pid, timeout=15.0)
        if atspi_app is None:
            return False, "AT-SPI application root not found"
        atspi_app, nodes = base.settle_tree(Atspi, app.pid, time.monotonic() + 15.0)
        if not nodes:
            return False, "AT-SPI tree did not settle"
        state = app.state()
        viewport = state.get("viewport") or {}
        out.append(
            f"  size={size_label} viewport={viewport.get('w')}x{viewport.get('h')} "
            f"requested={width or 'default'}x{height or 'default'} dpr_scale={app.tree().get('scale')}"
        )
        ok, msg = scale_to_200(app, out)
        if not ok:
            return False, msg
        ok, msg = check_audit(app, out)
        if not ok:
            return False, msg
        ok, msg = check_nodes(app, spec, out)
        if not ok:
            return False, msg
        ok, msg = theme_toggle(app, out)
        if not ok:
            return False, msg
        ok, msg = focus_roundtrip(app, Atspi, atspi_app, out)
        if not ok:
            return False, msg
        out.append(
            f"TEXT200 PASS app={name} size={size_label} text_scale=2.00 "
            f"audit_errors=0 overflow=0 theme_toggled=1 focus=round-trip"
        )
        return True, ""
    finally:
        app.stop()


def main():
    parser = argparse.ArgumentParser(description="P6.6b live runtime 200% reflow")
    parser.add_argument("--backend", choices=("tcc", "llvm"), default="tcc")
    parser.add_argument("--build-dir",
                        default=os.path.join(ROOT, "lang/tests/ui/build/p66b-text200"))
    parser.add_argument("--no-build", action="store_true")
    parser.add_argument("--exe", action="append", default=[], metavar="APP=PATH")
    parser.add_argument("--only", default="")
    parser.add_argument("--wide-width", type=int, default=0)
    parser.add_argument("--wide-height", type=int, default=0)
    parser.add_argument("--narrow-width", type=int, default=480)
    parser.add_argument("--narrow-height", type=int, default=416)
    parser.add_argument("--log", default="")
    args = parser.parse_args()

    if not (os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY")):
        return live.blocked("no DISPLAY/WAYLAND_DISPLAY")
    if not os.environ.get("DBUS_SESSION_BUS_ADDRESS"):
        return live.blocked("no DBUS_SESSION_BUS_ADDRESS")
    Atspi, err = live.load_atspi_or_none()
    if Atspi is None:
        return live.blocked(f"PyGObject AT-SPI unavailable: {err}")
    try:
        if not Atspi.is_initialized():
            Atspi.init()
    except Exception as exc:
        return live.blocked(f"AT-SPI init failed: {exc}")

    live.cleanup_stale_discovery()
    exe_map = {}
    for value in args.exe:
        if "=" not in value:
            return live.fail(f"--exe expects APP=PATH, got {value!r}")
        key, path = value.split("=", 1)
        exe_map[key] = os.path.abspath(path)
    only = [x.strip() for x in args.only.split(",") if x.strip()]
    selected = only or list(live.APPS.keys())
    unknown = [x for x in selected if x not in live.APPS]
    if unknown:
        return live.fail("unknown --only apps: " + ", ".join(unknown))

    failures = []
    lines = []
    for name in selected:
        if name not in exe_map:
            if args.no_build:
                candidate = os.path.join(args.build_dir, f"ui_{name}_{args.backend}")
                if not os.path.isfile(candidate):
                    failures.append(f"{name}: missing cached executable")
                    continue
                exe_map[name] = candidate
            else:
                exe, err = build_app(args.backend, name, args.build_dir)
                if err:
                    failures.append(f"{name}: {err}")
                    continue
                exe_map[name] = exe
        spec = live.APPS[name]
        for size_label, width, height in (
            ("wide", args.wide_width or None, args.wide_height or None),
            ("narrow", args.narrow_width, args.narrow_height),
        ):
            out = []
            print(f"== text200 {name} {size_label} ==", flush=True)
            ok, msg = run_size(Atspi, name, exe_map[name], spec, size_label,
                               width, height, out)
            for line in out:
                print(line, flush=True)
            lines.append(f"### {name} {size_label}")
            lines.extend(out)
            if not ok:
                failures.append(f"{name}/{size_label}: {msg}")
                print(f"TEXT200 FAIL app={name} size={size_label} reason={msg}", flush=True)

    if args.log:
        with open(args.log, "w", encoding="utf-8") as fh:
            fh.write("\n".join(lines) + "\n")
    if failures:
        print("ui-text200: FAIL", flush=True)
        for reason in failures:
            print(f"  {reason}", flush=True)
        return 1
    print("ui-text200: PASS", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
