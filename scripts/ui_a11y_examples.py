#!/usr/bin/env python3
"""Real AT-SPI automation for the four first-party UI example apps.

The script builds (or accepts) the Settings, Dashboard, Chat and Media example
executables, launches each as a normal GTK application, finds its frame by PID
on the live AT-SPI bus, walks the real accessibility tree, and asserts:

  * a non-empty tree with a per-app minimum node count,
  * at least one button and one entry (all four apps expose both),
  * non-empty accessible names on every interactive role,
  * exactly one non-empty frame for the PID (no duplicate/empty frame),
  * app-specific labels (accepted sets, not one brittle exact string),
  * one safe, idempotent navigation/tab/refresh action still leaves a live tree.

No mock and no hard-coded pass: the tree is read from AT-SPI. If there is no
display, session bus, or PyGObject AT-SPI binding, the script prints
``a11y-examples BLOCKED ...`` and exits 3.

``--keyboard`` additionally checks the P3.8 fixture app (roles/names/states).
Full keyboard-only traversal needs a native key injector; the script prints
``KEYBOARD-MANUAL`` for what it cannot prove instead of claiming a pass.
"""
import argparse
import os
import subprocess
import sys
import threading
import time
import warnings

warnings.filterwarnings("ignore", category=DeprecationWarning)

BLOCKED = 3
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

BUTTON_ROLES = {"push button", "button", "toggle button"}
ENTRY_ROLES = {"entry", "password text"}
TAB_ROLES = {"page tab", "tab"}
INTERACTIVE_ROLES = (
    BUTTON_ROLES
    | ENTRY_ROLES
    | TAB_ROLES
    | {
        "list item",
        "check box",
        "radio button",
        "switch",
        "slider",
        "combo box",
        "link",
        "menu item",
        "spin button",
        "tree item",
        "table row",
        "table cell",
        "menu",
    }
)

APPS = {
    "settings": {
        "dir": "lang/examples/ui_settings/app/chemical.mod",
        "min_nodes": 20,
        # Each group must match at least one accessible name (case-insensitive).
        "labels": [
            ("navigation: Appearance", ["appearance"]),
            ("navigation: Profile", ["profile"]),
            ("navigation: Notifications", ["notifications"]),
            ("navigation: Security", ["security"]),
        ],
        "action": {
            "name": "Appearance",
            "roles": {"list item", "button", "page tab"},
        },
    },
    "dashboard": {
        "dir": "lang/examples/ui_dashboard/app/chemical.mod",
        "min_nodes": 20,
        "labels": [
            ("heading: Analytics", ["analytics"]),
            ("action: Refresh", ["refresh"]),
            ("action: Export", ["export"]),
        ],
        "action": {
            "name": "Refresh",
            "roles": {"push button", "button", "toggle button"},
        },
    },
    "chat": {
        "dir": "lang/examples/ui_chat/app/chemical.mod",
        "min_nodes": 20,
        "labels": [
            ("sidebar: Channels", ["channels"]),
            ("composer: Send", ["send"]),
        ],
        "action": {
            "name": "Channel",
            "roles": {"page tab", "tab", "button"},
        },
    },
    "media": {
        "dir": "lang/examples/ui_media/app/chemical.mod",
        "min_nodes": 20,
        "labels": [
            ("now playing", ["now playing"]),
            ("transport: Play", ["play"]),
            ("library: track", ["track"]),
        ],
        # Play is a safe simulated transport toggle (there is no audio output).
        "action": {
            "name": "Play",
            "roles": {"push button", "button", "toggle button"},
        },
    },
}


def blocked(msg):
    print(f"a11y-examples BLOCKED {msg}")
    return BLOCKED


def safe(fn, default=None):
    try:
        return fn()
    except Exception:
        return default


def load_atspi():
    try:
        import gi

        gi.require_version("Atspi", "2.0")
        from gi.repository import Atspi
    except Exception as exc:  # pragma: no cover - environment gate
        return None, str(exc)
    return Atspi, None


def node_name(node):
    return (safe(node.get_name, "") or "").strip()


def node_role(node):
    return (safe(node.get_role_name, "") or "").strip().lower()


def node_pid(node):
    return safe(node.get_process_id, -1)


def state_names(Atspi, node):
    state_set = safe(node.get_state_set)
    if state_set is None:
        return set()
    raw = safe(state_set.get_states, []) or []
    names = set()
    for value in raw:
        if isinstance(value, str) and not value.isdigit():
            names.add(value.split(".")[-1].upper())
            continue
        try:
            ivalue = int(value)
        except Exception:
            continue
        for attr in dir(Atspi.StateType):
            if attr.startswith("_"):
                continue
            enum_value = getattr(Atspi.StateType, attr)
            if isinstance(enum_value, int) and enum_value == ivalue:
                names.add(attr.upper())
                break
        else:
            names.add(str(ivalue))
    return names


def action_names(node):
    iface = safe(node.get_action_iface)
    if iface is None:
        return []
    count = safe(iface.get_n_actions, 0) or 0
    names = []
    for i in range(count):
        names.append((safe(lambda i=i: iface.get_action_name(i), "") or "").strip())
    return names


def click_action_index(node):
    for i, name in enumerate(action_names(node)):
        if name.lower() == "click":
            return i
    return None


def text_value(Atspi, node):
    count = safe(lambda: Atspi.Text.get_character_count(node), 0) or 0
    return safe(lambda: Atspi.Text.get_text(node, 0, count)) or ""


def iter_tree(node, depth=0, budget=None):
    """Yield (node, depth) depth-first without following cycles."""
    if budget is None:
        budget = [9000]
    if node is None or budget[0] <= 0 or depth > 64:
        return
    budget[0] -= 1
    yield node, depth
    count = safe(node.get_child_count, 0) or 0
    for i in range(count):
        child = safe(lambda i=i: node.get_child_at_index(i))
        if child is not None:
            yield from iter_tree(child, depth + 1, budget)


def find_app_roots(Atspi, pid):
    roots = []
    try:
        desktop = Atspi.get_desktop(0)
    except Exception:
        desktop = None
    if desktop is None:
        return roots
    count = safe(desktop.get_child_count, 0) or 0
    for i in range(count):
        app = safe(lambda i=i: desktop.get_child_at_index(i))
        if app is not None and node_pid(app) == pid:
            roots.append(app)
    return roots


def find_app(Atspi, pid, deadline):
    while time.monotonic() < deadline:
        roots = find_app_roots(Atspi, pid)
        if roots:
            return roots[0]
        time.sleep(0.1)
    return None


def frames_in(app):
    """Return top-level window frames only.

    ATK also uses the FRAME role for embedded regions (for example table column
    headers). Those are legitimate descendants, not duplicate windows, so only
    the application root's direct frame children count for the window check.
    """
    frames = []
    count = safe(app.get_child_count, 0) or 0
    for i in range(count):
        child = safe(lambda i=i: app.get_child_at_index(i))
        if child is not None and node_role(child) in ("frame", "window"):
            frames.append(child)
    if not frames:
        # Be tolerant of a toolkit wrapper: accept the first frame depth.
        for node, depth in iter_tree(app):
            if depth <= 1 and node_role(node) in ("frame", "window"):
                frames.append(node)
    return frames


def read_tree(app):
    nodes = []
    for node, depth in iter_tree(app):
        nodes.append(
            {
                "node": node,
                "depth": depth,
                "role": node_role(node),
                "name": node_name(node),
            }
        )
    return nodes


def tree_signature(nodes):
    return (
        len(nodes),
        tuple((n["role"], n["name"]) for n in nodes),
    )


class Reader(threading.Thread):
    def __init__(self, pipe):
        super().__init__(daemon=True)
        self.pipe = pipe
        self.lines = []
        self.lock = threading.Lock()

    def run(self):
        for line in self.pipe:
            with self.lock:
                self.lines.append(line)

    def snapshot(self):
        with self.lock:
            return list(self.lines)

    def contains(self, needle):
        with self.lock:
            return any(needle in line for line in self.lines)


def wait_for_line(reader, needle, deadline):
    while time.monotonic() < deadline:
        if reader.contains(needle):
            return True
        time.sleep(0.05)
    return False


def dump_tree(nodes, header, stream=sys.stderr, limit=300):
    print(f"--- AT-SPI tree: {header} ---", file=stream)
    for item in nodes[:limit]:
        print(
            f"{'  ' * item['depth']}{item['role']} {item['name']!r}",
            file=stream,
        )
    if len(nodes) > limit:
        print(f"... {len(nodes) - limit} more nodes", file=stream)
    print("--- end AT-SPI tree ---", file=stream)


def settle_tree(Atspi, pid, deadline):
    """Wait for the mirror to finish rebuilding and return (app, nodes)."""
    app = find_app(Atspi, pid, deadline)
    if app is None:
        return None, []
    previous = None
    stable = 0
    nodes = read_tree(app)
    while time.monotonic() < deadline:
        signature = tree_signature(nodes)
        if signature == previous:
            stable += 1
            if stable >= 2:
                break
        else:
            stable = 0
        previous = signature
        time.sleep(0.2)
        app = find_app(Atspi, pid, deadline)
        if app is None:
            return None, []
        nodes = read_tree(app)
    return app, nodes


def launch(Atspi, exe, deadline, timeout):
    env = dict(os.environ)
    modules = env.get("GTK_MODULES", "")
    if "atk-bridge" not in modules:
        env["GTK_MODULES"] = (modules + ":gail:atk-bridge").strip(":")
    env["CHEMICAL_UI_A11Y_LOG"] = "1"
    env.pop("NO_AT_BRIDGE", None)
    try:
        proc = subprocess.Popen(
            [exe],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            bufsize=1,
            env=env,
        )
    except Exception as exc:
        return None, None, str(exc)
    reader = Reader(proc.stdout)
    reader.start()
    app = find_app(Atspi, proc.pid, deadline)
    if app is not None:
        wait_for_line(reader, "A11Y_MIRROR", deadline)
    return proc, reader, None


def stop_proc(proc):
    if proc is None:
        return None
    if proc.poll() is None:
        proc.terminate()
        try:
            return proc.wait(timeout=3)
        except Exception:
            proc.kill()
            try:
                return proc.wait(timeout=3)
            except Exception:
                return None
    return proc.returncode


def check_examples(Atspi, exe_map, args, failures, selected):
    results = {}
    for app_name, spec in selected.items():
        exe = exe_map.get(app_name)
        if not exe or not os.path.isfile(exe) or not os.access(exe, os.X_OK):
            failures.append(f"{app_name}: missing executable")
            print(f"a11y-examples FAIL app={app_name} reason=missing-executable")
            continue

        deadline = time.monotonic() + args.timeout
        proc = None
        reader = None
        app_failures = []
        nodes = []
        frame_name = "?"
        action_label = "-"
        try:
            proc, reader, launch_error = launch(Atspi, exe, deadline, args.timeout)
            if launch_error:
                app_failures.append(f"launch failed: {launch_error}")
            elif proc is None:
                app_failures.append("launch failed")
            else:
                roots = find_app_roots(Atspi, proc.pid)
                if len(roots) != 1:
                    app_failures.append(
                        f"expected exactly one AT-SPI application root for pid {proc.pid}, found {len(roots)}"
                    )
                app, nodes = settle_tree(Atspi, proc.pid, deadline)
                if app is None:
                    app_failures.append("main frame/application not found on AT-SPI bus")
                else:
                    frames = frames_in(app)
                    if len(frames) != 1:
                        app_failures.append(
                            f"expected exactly one non-empty frame, found {len(frames)}"
                        )
                    else:
                        frame_name = node_name(frames[0])
                        if not frame_name:
                            app_failures.append("frame accessible name is empty")
                    nodes = read_tree(app)

                    if len(nodes) < spec["min_nodes"]:
                        app_failures.append(
                            f"tree has {len(nodes)} nodes, expected >= {spec['min_nodes']}"
                        )

                    buttons = [n for n in nodes if n["role"] in BUTTON_ROLES]
                    entries = [n for n in nodes if n["role"] in ENTRY_ROLES]
                    if not buttons:
                        app_failures.append("no button role in accessibility tree")
                    if not entries:
                        app_failures.append("no entry role in accessibility tree")

                    empty_interactive = [
                        n for n in nodes if n["role"] in INTERACTIVE_ROLES and not n["name"]
                    ]
                    if empty_interactive:
                        app_failures.append(
                            f"{len(empty_interactive)} interactive node(s) have empty accessible names"
                        )

                    all_names = [n["name"].casefold() for n in nodes if n["name"]]
                    for label, accepted in spec["labels"]:
                        if not any(any(a.casefold() in name for name in all_names) for a in accepted):
                            app_failures.append(f"missing expected label: {label}")

                    action = spec.get("action")
                    if not app_failures and action:
                        action_node = None
                        action_index = None
                        for n in nodes:
                            if n["role"] not in action["roles"]:
                                continue
                            if n["name"] != action["name"]:
                                continue
                            idx = click_action_index(n["node"])
                            if idx is not None:
                                action_node = n["node"]
                                action_index = idx
                                break
                        if action_node is None:
                            app_failures.append(
                                f"safe action '{action['name']}' with a click action was not found"
                            )
                        else:
                            try:
                                action_node.do_action(action_index)
                                action_label = action["name"]
                            except Exception as exc:
                                app_failures.append(
                                    f"invoking safe action '{action['name']}' failed: {exc}"
                                )
                            if not app_failures:
                                # Re-resolve after the view rebuild; the mirror
                                # destroys/recreates widgets on a signature change.
                                after_deadline = time.monotonic() + min(6.0, args.timeout)
                                time.sleep(0.4)
                                after_app, after_nodes = settle_tree(
                                    Atspi, proc.pid, after_deadline
                                )
                                if after_app is None or not after_nodes:
                                    app_failures.append(
                                        f"tree did not remain alive after safe action '{action['name']}'"
                                    )
                                else:
                                    after_frames = frames_in(after_app)
                                    if len(after_frames) != 1 or not node_name(after_frames[0]):
                                        app_failures.append(
                                            "frame invalid after safe action"
                                        )
                                    after_interactive = [
                                        n
                                        for n in after_nodes
                                        if n["role"] in INTERACTIVE_ROLES and not n["name"]
                                    ]
                                    if after_interactive:
                                        app_failures.append(
                                            "interactive node(s) lost accessible names after safe action"
                                        )

                    if args.dump_tree and not app_failures:
                        dump_tree(nodes, app_name, stream=sys.stdout)

        finally:
            stop_proc(proc)

        if app_failures:
            failures.extend(f"{app_name}: {reason}" for reason in app_failures)
            print(
                "a11y-examples FAIL app="
                + app_name
                + " reason="
                + "; ".join(app_failures)
            )
            # Always dump the real tree on failure.
            if nodes:
                dump_tree(nodes, f"{app_name} failure")
            if reader is not None:
                lines = reader.snapshot()
                if lines:
                    print(f"--- {app_name} stdout/stderr tail ---", file=sys.stderr)
                    for line in lines[-40:]:
                        print(f"  {line.rstrip()}", file=sys.stderr)
            results[app_name] = "FAIL"
        else:
            buttons = sum(1 for n in nodes if n["role"] in BUTTON_ROLES)
            entries = sum(1 for n in nodes if n["role"] in ENTRY_ROLES)
            print(
                f"a11y-examples PASS app={app_name} nodes={len(nodes)} "
                f"buttons={buttons} entries={entries} frame={frame_name!r} "
                f"action={action_label}"
            )
            results[app_name] = "PASS"
    return results


def build_one(backend, app_name, spec, build_dir):
    compiler_name = "TCCCompiler" if backend == "tcc" else "Compiler"
    compiler = os.path.join(ROOT, "cmake-build-debug", compiler_name)
    if not os.path.isfile(compiler):
        return None, f"compiler not found: {compiler}"
    os.makedirs(build_dir, exist_ok=True)
    out = os.path.join(build_dir, f"ui_{app_name}_{backend}")
    log_path = os.path.join(build_dir, f"ui_{app_name}_{backend}.build.log")
    module = os.path.join(ROOT, spec["dir"])
    with open(log_path, "w", encoding="utf-8") as log:
        proc = subprocess.run(
            [compiler, module, "-o", out, "--mode", "debug_quick", "--no-cache"],
            cwd=ROOT,
            stdout=log,
            stderr=subprocess.STDOUT,
        )
    if proc.returncode != 0:
        return None, f"build failed (see {log_path})"
    return out, None


def build_fixture(backend, build_dir):
    compiler_name = "TCCCompiler" if backend == "tcc" else "Compiler"
    compiler = os.path.join(ROOT, "cmake-build-debug", compiler_name)
    if not os.path.isfile(compiler):
        return None, f"compiler not found: {compiler}"
    os.makedirs(build_dir, exist_ok=True)
    out = os.path.join(build_dir, f"ui_a11y_app_{backend}")
    log_path = os.path.join(build_dir, f"ui_a11y_app_{backend}.build.log")
    module = os.path.join(ROOT, "lang/tests/ui/a11y_app/chemical.mod")
    with open(log_path, "w", encoding="utf-8") as log:
        proc = subprocess.run(
            [compiler, module, "-o", out, "--mode", "debug_quick", "--no-cache"],
            cwd=ROOT,
            stdout=log,
            stderr=subprocess.STDOUT,
        )
    if proc.returncode != 0:
        return None, f"build failed (see {log_path})"
    return out, None


def keyboard_check(Atspi, exe, args):
    """Check the fixture tree for names/roles/states; report manual gaps."""
    deadline = time.monotonic() + args.timeout
    proc = None
    nodes = []
    failures = []
    try:
        proc, reader, launch_error = launch(Atspi, exe, deadline, args.timeout)
        if launch_error or proc is None:
            failures.append(f"fixture launch failed: {launch_error or 'unknown error'}")
            return False, failures
        app, nodes = settle_tree(Atspi, proc.pid, deadline)
        if app is None or not nodes:
            failures.append("fixture AT-SPI tree not found")
            return False, failures
        frames = frames_in(app)
        if len(frames) != 1 or not node_name(frames[0]):
            failures.append("fixture frame missing/duplicate/empty")
        interactive = [n for n in nodes if n["role"] in INTERACTIVE_ROLES]
        if not interactive:
            failures.append("fixture has no interactive nodes")
        empty = [n for n in interactive if not n["name"]]
        if empty:
            failures.append(
                f"{len(empty)} interactive fixture node(s) have empty accessible names"
            )
        named_roles = {n["role"] for n in interactive if n["name"]}
        if not (named_roles & BUTTON_ROLES):
            failures.append("fixture has no named button")
        if not (named_roles & ENTRY_ROLES):
            failures.append("fixture has no named entry")
        if failures:
            return False, failures

        state_sets = []
        focusable = []
        focused = []
        for n in interactive:
            states = state_names(Atspi, n["node"])
            state_sets.append(states)
            if "FOCUSABLE" in states:
                focusable.append(n)
            if "FOCUSED" in states:
                focused.append(n)
        if focusable or focused:
            print(
                "KEYBOARD-AUTO PASS focus-state-exposed "
                f"focusable={len(focusable)} focused={len(focused)}"
            )
        else:
            print(
                "KEYBOARD-MANUAL focus-state-not-exposed "
                "(the P3.8 GTK mirror is a semantic/action mirror; ATK focus "
                "round-trip is not implemented)"
            )
        print(
            "KEYBOARD-AUTO PASS names-roles "
            f"interactive={len(interactive)} buttons="
            f"{sum(1 for n in interactive if n['role'] in BUTTON_ROLES)} entries="
            f"{sum(1 for n in interactive if n['role'] in ENTRY_ROLES)}"
        )
        print(
            "KEYBOARD-MANUAL tab-focus-not-automated "
            "(no native key injector in this suite; full app traversal is a "
            "manual Orca checklist item)"
        )
        if args.dump_tree:
            dump_tree(nodes, "fixture", stream=sys.stdout)
        return True, []
    finally:
        stop_proc(proc)


def parse_exe_args(values):
    mapping = {}
    for value in values or []:
        if "=" not in value:
            raise SystemExit(f"--exe expects APP=PATH, got {value!r}")
        key, path = value.split("=", 1)
        if key not in APPS:
            raise SystemExit(f"--exe unknown app {key!r}")
        mapping[key] = os.path.abspath(path)
    return mapping


def main():
    parser = argparse.ArgumentParser(
        description="Real AT-SPI automation for the four Chemical UI examples"
    )
    parser.add_argument("--backend", choices=("tcc", "llvm"), default="tcc")
    parser.add_argument(
        "--build-dir",
        default=os.path.join(ROOT, "lang/tests/ui/build/a11y-examples"),
        help="cached example executables (default: lang/tests/ui/build/a11y-examples)",
    )
    parser.add_argument("--no-build", action="store_true", help="use cached executables")
    parser.add_argument(
        "--exe",
        action="append",
        default=[],
        metavar="APP=PATH",
        help="use a built example executable (settings=..., dashboard=..., chat=..., media=...)",
    )
    parser.add_argument(
        "--only",
        default="",
        help="comma-separated app subset: settings,dashboard,chat,media",
    )
    parser.add_argument("--timeout", type=float, default=30.0)
    parser.add_argument("--dump-tree", action="store_true", help="print a passing tree")
    parser.add_argument(
        "--keyboard",
        action="store_true",
        help="also run the fixture names/roles/state check",
    )
    parser.add_argument(
        "--keyboard-only",
        action="store_true",
        help="only run the fixture names/roles/state check",
    )
    parser.add_argument(
        "--fixture",
        default="",
        help="built ui_a11y_app executable for --keyboard (default: build it)",
    )
    args = parser.parse_args()

    if not (os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY")):
        return blocked("no DISPLAY/WAYLAND_DISPLAY")
    if not os.environ.get("DBUS_SESSION_BUS_ADDRESS"):
        return blocked("no DBUS_SESSION_BUS_ADDRESS")
    Atspi, err = load_atspi()
    if Atspi is None:
        return blocked(f"PyGObject AT-SPI unavailable: {err}")
    try:
        if not Atspi.is_initialized():
            Atspi.init()
    except Exception as exc:
        return blocked(f"AT-SPI init failed: {exc}")

    exe_map = parse_exe_args(args.exe)
    only = [name.strip() for name in args.only.split(",") if name.strip()]
    if only:
        unknown = [name for name in only if name not in APPS]
        if unknown:
            return blocked(f"unknown --only apps: {', '.join(unknown)}")
        selected = {name: APPS[name] for name in only}
    else:
        selected = dict(APPS)

    if not args.keyboard_only:
        for app_name, spec in selected.items():
            if app_name in exe_map:
                continue
            if args.no_build:
                candidate = os.path.join(args.build_dir, f"ui_{app_name}_{args.backend}")
                if os.path.isfile(candidate):
                    exe_map[app_name] = candidate
                else:
                    print(
                        f"a11y-examples FAIL app={app_name} reason=missing cached executable "
                        f"(omit --no-build or pass --exe {app_name}=PATH)",
                        file=sys.stderr,
                    )
                    return 1
            else:
                out, build_error = build_one(args.backend, app_name, spec, args.build_dir)
                if build_error:
                    print(
                        f"a11y-examples FAIL app={app_name} reason={build_error}",
                        file=sys.stderr,
                    )
                    return 1
                exe_map[app_name] = out

    failures = []
    if not args.keyboard_only:
        results = check_examples(Atspi, exe_map, args, failures, selected)
        failed = [name for name, status in results.items() if status != "PASS"]
        if failed:
            return 1
        if len(results) != len(selected):
            return 1

    if args.keyboard or args.keyboard_only:
        fixture = args.fixture
        if not fixture:
            fixture = os.path.join(args.build_dir, f"ui_a11y_app_{args.backend}")
            if not os.path.isfile(fixture):
                if args.no_build:
                    print(
                        "a11y-examples FAIL fixture missing for --keyboard "
                        f"({fixture}); omit --no-build or pass --fixture",
                        file=sys.stderr,
                    )
                    return 1
                out, build_error = build_fixture(args.backend, args.build_dir)
                if build_error:
                    print(f"a11y-examples FAIL fixture reason={build_error}", file=sys.stderr)
                    return 1
                fixture = out
        if not os.path.isfile(fixture) or not os.access(fixture, os.X_OK):
            print(f"a11y-examples FAIL fixture not executable: {fixture}", file=sys.stderr)
            return 1
        ok, keyboard_failures = keyboard_check(Atspi, fixture, args)
        if not ok:
            failures.extend(f"keyboard: {reason}" for reason in keyboard_failures)
            print("a11y-examples FAIL keyboard=" + "; ".join(keyboard_failures), file=sys.stderr)
            return 1

    if failures:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
