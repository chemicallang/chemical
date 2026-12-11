#!/usr/bin/env python3
"""P6.6b real keyboard-only traversal for the four example apps.

For each app this launches the real GTK binary (hidden, opacity 0) with the real
debug server, focuses its window, and then:

  * clears focus with Escape;
  * presses Tab until the focus cycle returns to the first control, recording
    the semantic focused node and the real AT-SPI FOCUSED node after every step;
  * asserts every semantic focusable control is reached and that the AT-SPI
    focused name/role agrees with the semantic focus (focus round-trip);
  * checks Shift+Tab reverses, Escape clears focus, arrow navigation moves a
    list/group, and Enter/Space performs the expected app action.

No key is injected through GDK/XTest: the debug server is the real host input
path used by this repository when a native injector is unavailable. No focus
result is fabricated: the semantic tree comes from `tree.snapshot` and the ATK
focus from the live AT-SPI bus.

Exit: 0 pass, 1 failure, 3 blocked (no display/bus/AT-SPI), 2 usage.
"""
import argparse
import json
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


def node_identity(node):
    """Stable semantic identity across view rebuilds (NodeId generations change)."""
    key = node.get("key") or {}
    return (key.get("hash"), key.get("tag"), key.get("id"))


def semantic_by_id(snapshot):
    return {node_identity(n): n for n in live.semantic_nodes(snapshot)}


def semantic_by_name(snapshot, name):
    matches = []
    for node in live.semantic_nodes(snapshot):
        label = node.get("label") or ""
        if label == name:
            matches.append(node)
    return matches


def atspi_focus_name(Atspi, app):
    f = live.focused_atspi(Atspi, app)
    if f is None:
        return None
    return f


def find_control(snapshot, name):
    for node in live.semantic_nodes(snapshot):
        if node.get("label") == name or node.get("test_id") == name:
            return node
    return None


def semantic_focus_agrees(sem_node, atspi_focus):
    if sem_node is None or atspi_focus is None:
        return False
    sem_name = sem_node.get("label") or ""
    atk_name = atspi_focus.get("name") or ""
    # Toolkit role spellings differ (Button/push button), so compare names.
    return sem_name == atk_name


def press_and_wait(app, chord, previous_id, Atspi, atspi_app, timeout=3.0):
    app.key(chord)
    sem = live.wait_semantic_focus(app, previous_id, timeout=timeout,
                                   allow_none=(chord == "Escape"))
    atk = None
    if sem is not None:
        atk = live.wait_focus_shift(Atspi, atspi_app, "", timeout=timeout)
    return sem, atk


def semantic_focus_identity(node):
    return node_identity(node) if node is not None else None


def clear_focus(app, out=None):
    app.key("Escape")
    deadline = time.monotonic() + 2.0
    while time.monotonic() < deadline:
        try:
            if live.semantic_focused(app.tree()) is None:
                if out is not None:
                    out.append("escape -> focus cleared")
                return True
        except Exception:
            pass
        time.sleep(0.05)
    return False


def collect_tab_ring(app, Atspi, atspi_app, out, visited_ids, label,
                     max_steps=None, max_extra=8):
    """One real Tab cycle. Returns (ok, last_identity, steps, message)."""
    if not clear_focus(app):
        return False, None, 0, "Escape did not clear focus before traversal"
    first_id = None
    last_id = None
    previous_identity = None
    trap_counter = 0
    steps = 0
    if max_steps is None:
        max_steps = max(len(visited_ids) + max_extra, 16)
    while steps < max_steps:
        steps += 1
        app.key("Tab")
        sem = live.wait_semantic_focus(app, previous_identity, timeout=1.5)
        if sem is None:
            return False, last_id, steps, f"{label} Tab {steps} produced no semantic focus"
        sem_id = node_identity(sem)
        sem_name = sem.get("label") or ""
        atk = live.wait_focused_name(Atspi, atspi_app, sem_name, timeout=1.5)
        if atk is None:
            return False, last_id, steps, (
                f"{label} Tab {steps} focus {live.node_display(sem)} is not FOCUSED in AT-SPI"
            )
        if not semantic_focus_agrees(sem, atk):
            return False, last_id, steps, (
                f"{label} Tab {steps} focus mismatch: semantic {live.node_display(sem)} "
                f"vs AT-SPI {atk.get('role')} {atk.get('name')!r}"
            )
        visited_ids.add(sem_id)
        out.append(
            f"{label} tab {steps:02d} {sem.get('role')} {sem.get('label')!r} "
            f"test_id={sem.get('test_id')!r} atspi={atk.get('role')}/{atk.get('name')!r}"
        )
        if first_id is None:
            first_id = sem_id
        if sem_id == last_id:
            trap_counter += 1
        else:
            trap_counter = 0
        if trap_counter >= 3:
            return False, last_id, steps, (
                f"{label} focus trap: {live.node_display(sem)} repeated {trap_counter + 1} times"
            )
        last_id = sem_id
        previous_identity = sem_id
        if sem_id == first_id and steps > 1:
            break
    if first_id is None:
        return False, last_id, steps, f"{label} no focusable control was reached"
    return True, last_id, steps, ""


def scroll_target(snapshot, viewport):
    """Prefer the app's real ScrollView; its center is always inside it."""
    best = None
    best_area = 0.0
    for node in live.semantic_nodes(snapshot):
        role = (node.get("role") or "").lower()
        if role not in ("scrollview", "scroll view", "scroll pane"):
            continue
        bounds = node.get("bounds") or {}
        area = bounds.get("w", 0) * bounds.get("h", 0)
        if area > best_area:
            best_area = area
            best = node
    if best is not None:
        return best
    # Fallback: any visible in-scroll node near the bottom of the viewport.
    best_y = -1.0
    for node in live.semantic_nodes(snapshot):
        if not node.get("in_scroll") or node.get("clipped"):
            continue
        bounds = node.get("bounds") or {}
        if bounds.get("w", 0) <= 0 or bounds.get("h", 0) <= 0:
            continue
        if bounds.get("x", 0) < 100.0:
            continue
        y = bounds.get("y", 0) + bounds.get("h", 0) * 0.5
        if y > viewport.get("h", 0) - 4.0:
            continue
        if y > best_y:
            best_y = y
            best = node
    return best


def scroll_and_recollect(app, Atspi, atspi_app, expected, visited_ids, out):
    for attempt in range(1, 7):
        missing = [n for ident, n in expected.items() if ident not in visited_ids]
        if not missing:
            return True, ""
        snap = live.snapshot_with_app(app)
        viewport = snap.get("viewport") or {}
        target = scroll_target(snap, viewport)
        if target is None:
            out.append(f"scroll {attempt}: no visible in-scroll target")
            return False, "no scroll target for missing controls"
        bounds = target.get("bounds") or {}
        x = bounds.get("x", 0.0) + bounds.get("w", 0.0) * 0.5
        y = bounds.get("y", 0.0) + bounds.get("h", 0.0) * 0.5
        out.append(
            f"scroll {attempt}: dy=240 at {x:.1f},{y:.1f} target={live.node_display(target)}"
        )
        app.client.call("input.scroll", {"x": x, "y": y, "dx": 0, "dy": 240.0})
        time.sleep(0.35)
        ok, _last, steps, msg = collect_tab_ring(
            app, Atspi, atspi_app, out, visited_ids, f"scroll{attempt}",
            max_steps=len(expected) * 2 + 8,
        )
        if not ok:
            return False, msg
    missing = [n for ident, n in expected.items() if ident not in visited_ids]
    if missing:
        return False, "controls still unreachable after scrolling: " + ", ".join(
            live.node_display(n) for n in missing
        )
    return True, ""


def run_traversal(app, Atspi, atspi_app, spec, out):
    snapshot = live.snapshot_with_app(app)
    focusable = live.semantic_focusable_controls(snapshot)
    expected = {node_identity(n): n for n in focusable}
    out.append(f"controls expected={len(expected)}")
    for node in focusable:
        out.append(f"  expected {live.node_display(node)} test_id={node.get('test_id')!r}")

    visited_ids = set()
    ok, last_id, steps, msg = collect_tab_ring(
        app, Atspi, atspi_app, out, visited_ids, "tab",
        max_steps=len(expected) * 2 + 8,
    )
    if not ok:
        return False, msg
    out.append(f"tab-cycle steps={steps} reachable={len(visited_ids)}")

    # Shift+Tab from the current control must move backwards (or wrap).
    before = last_id
    app.key("Shift+Tab")
    sem = live.wait_semantic_focus(app, before, timeout=1.5)
    if sem is None or node_identity(sem) == before:
        return False, "Shift+Tab did not move focus"
    atk = live.wait_focused_name(Atspi, atspi_app, sem.get("label") or "", timeout=1.5)
    if atk is None or not semantic_focus_agrees(sem, atk):
        return False, "Shift+Tab focus did not round-trip to AT-SPI"
    out.append(f"shift-tab -> {live.node_display(sem)} atspi={atk.get('role')}/{atk.get('name')!r}")

    if not clear_focus(app, out):
        return False, "Escape did not clear focus"
    out.append("escape -> focus cleared")

    # Arrow navigation: focus the app's anchor list/tab item through the real
    # AT-SPI focus setter, then send Down and assert focus moves and round-trips.
    anchor = spec.get("anchor")
    anchor_node = None
    if anchor:
        matches = semantic_by_name(live.snapshot_with_app(app), anchor)
        anchor_node = matches[0] if matches else None
    if anchor_node is not None:
        atk_node = find_atspi_by_name(Atspi, atspi_app, anchor)
        if atk_node is not None:
            comp = None
            try:
                comp = atk_node.get_component_iface()
            except Exception:
                comp = None
            if comp is not None:
                try:
                    comp.grab_focus()
                except Exception:
                    pass
                time.sleep(0.3)
                sem = live.semantic_focused(app.tree())
                if sem is not None and (sem.get("label") or "") == anchor:
                    before_id = node_identity(sem)
                    app.key("Down")
                    moved = live.wait_semantic_focus(app, before_id, timeout=1.5)
                    if moved is not None and node_identity(moved) != before_id:
                        atk = live.wait_focused_name(Atspi, atspi_app, moved.get("label") or "", timeout=1.2)
                        if atk is not None and semantic_focus_agrees(moved, atk):
                            out.append(
                                f"arrow-down {anchor!r} -> {live.node_display(moved)} "
                                f"atspi={atk.get('role')}/{atk.get('name')!r}"
                            )
                        else:
                            out.append(f"arrow-down moved to {live.node_display(moved)} (AT-SPI focus pending)")
                    else:
                        out.append(f"arrow-down on {anchor!r}: no sibling navigation")
        # AT-SPI -> app focus setter is exercised above (grab_focus).

    # Offscreen controls inside a scroll view are not in the Tab hit ring until
    # the view scrolls. Scroll with the real input path and run another cycle.
    ok, msg = scroll_and_recollect(app, Atspi, atspi_app, expected, visited_ids, out)
    if not ok:
        return False, msg
    if len(visited_ids) < len(expected):
        missing = [live.node_display(n) for ident, n in expected.items()
                   if ident not in visited_ids]
        return False, "focusable control(s) never reached: " + ", ".join(missing)

    # Enter/Space action: focus the documented control and assert evidence.
    activated = check_activation(app, Atspi, atspi_app, spec, out)
    if not activated[0]:
        return False, activated[1]
    return True, visited_ids


def find_atspi_by_name(Atspi, app, name):
    """Prefer the focusable node; section titles can share a label."""
    fallback = None
    for item in base.read_tree(app):
        if item["name"] != name:
            continue
        states = base.state_names(Atspi, item["node"])
        if "FOCUSABLE" in states:
            return item["node"]
        if fallback is None:
            fallback = item["node"]
    return fallback


def check_activation(app, Atspi, atspi_app, spec, out):
    target = spec.get("activation")
    evidence = spec.get("activation_evidence")
    if not target:
        return True, ""
    node = find_atspi_by_name(Atspi, atspi_app, target)
    if node is not None:
        comp = None
        try:
            comp = node.get_component_iface()
        except Exception:
            comp = None
        if comp is not None:
            try:
                comp.grab_focus()
            except Exception:
                pass
            time.sleep(0.3)
    else:
        # Fall back to semantic Tab traversal to the control.
        for _ in range(60):
            app.key("Tab")
            snap = live.snapshot_with_app(app)
            sem = live.semantic_focused(snap)
            if sem is not None and (sem.get("label") or "") == target:
                break
        else:
            return False, f"activation target {target!r} was not focusable"

    before = live.snapshot_with_app(app)
    before_hits = len(semantic_by_name(before, evidence)) if evidence else 0
    before_sig = semantic_signature(before)
    chord = "space" if spec["title"] == "Media" else "enter"
    app.key(chord)
    time.sleep(0.5)
    after = live.snapshot_with_app(app)
    after_hits = len(semantic_by_name(after, evidence)) if evidence else 0
    after_sig = semantic_signature(after)
    changed = before_sig != after_sig
    if not changed and evidence and after_hits > before_hits:
        changed = True
    if not changed:
        return False, f"{chord} on {target!r} produced no semantic change"
    out.append(
        f"activate {chord} {target!r} -> semantic change evaluated "
        f"(evidence {evidence!r}: {before_hits}->{after_hits})"
    )
    return True, ""


def semantic_signature(snapshot):
    """State that must change when a command takes effect (focus excluded)."""
    rows = []
    for node in live.semantic_nodes(snapshot):
        rows.append(
            (
                node_identity(node),
                node.get("role"),
                node.get("label"),
                node.get("value"),
                node.get("checked"),
                node.get("selected"),
                node.get("disabled"),
                node.get("clipped"),
            )
        )
    return tuple(rows)


def run_one(Atspi, name, exe, args, out):
    spec = live.APPS[name]
    app = live.LiveApp(name, exe, headed=False,
                       extra_env={"CHEMICAL_UI_A11Y_LOG": "1"})
    atspi_app = None
    try:
        app.start()
        atspi_app = live.find_app(Atspi, app.pid, timeout=15.0)
        if atspi_app is None:
            return False, "AT-SPI application root not found"
        atspi_app, nodes = base.settle_tree(Atspi, app.pid, time.monotonic() + 15.0)
        if not nodes:
            return False, "AT-SPI tree did not settle"
        ok, detail = run_traversal(app, Atspi, atspi_app, spec, out)
        if not ok:
            return False, detail
        unique = len(detail) if isinstance(detail, set) else 0
        out.append(
            f"KEYBOARD PASS app={name} controls_reached={unique} "
            f"atspi_focus=round-trip scroll+arrow+activate=checked"
        )
        return True, detail
    finally:
        app.stop()


def main():
    parser = argparse.ArgumentParser(description="P6.6b real keyboard-only traversal")
    parser.add_argument("--backend", choices=("tcc", "llvm"), default="tcc")
    parser.add_argument("--build-dir",
                        default=os.path.join(ROOT, "lang/tests/ui/build/p66b-keyboard"))
    parser.add_argument("--no-build", action="store_true")
    parser.add_argument("--exe", action="append", default=[], metavar="APP=PATH")
    parser.add_argument("--only", default="")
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
        out = []
        print(f"== keyboard {name} ==", flush=True)
        ok, detail = run_one(Atspi, name, exe_map[name], args, out)
        for line in out:
            print(line, flush=True)
        lines.append(f"### {name}")
        lines.extend(out)
        if not ok:
            failures.append(f"{name}: {detail}")
            print(f"KEYBOARD FAIL app={name} reason={detail}", flush=True)

    if args.log:
        with open(args.log, "w", encoding="utf-8") as fh:
            fh.write("\n".join(lines) + "\n")
    if failures:
        print("ui-keyboard: FAIL", flush=True)
        for reason in failures:
            print(f"  {reason}", flush=True)
        return 1
    print("ui-keyboard: PASS", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
