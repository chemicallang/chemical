#!/usr/bin/env python3
"""Real AT-SPI probe for the P3.8 ui_native accessibility mirror.

Launches a built Chemical UI application, finds the GTK frame by PID, walks the
AT-SPI tree, asserts the mirrored heading/text/entry and the "Accessible Save"
button, then invokes the button's AT-SPI click action. The application must
print A11Y_ACTIVATED from its normal command callback.

No mock: this talks to the live AT-SPI bus. On a host without a display or
AT-SPI it prints "a11y BLOCKED ..." and exits 3 instead of claiming success.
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


def blocked(msg):
    print(f"a11y BLOCKED {msg}")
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


def iter_tree(node, depth=0, budget=None):
    """Yield (node, depth) depth-first without following cycles."""
    if budget is None:
        budget = [6000]
    if node is None or budget[0] <= 0 or depth > 64:
        return
    budget[0] -= 1
    yield node, depth
    count = safe(node.get_child_count, 0) or 0
    for i in range(count):
        child = safe(lambda i=i: node.get_child_at_index(i))
        if child is not None:
            yield from iter_tree(child, depth + 1, budget)


def node_name(node):
    return (safe(node.get_name, "") or "").strip()


def node_role(node):
    return (safe(node.get_role_name, "") or "").strip().lower()


def find_frame(Atspi, pid, deadline):
    while time.monotonic() < deadline:
        try:
            desktop = Atspi.get_desktop(0)
        except Exception:
            desktop = None
        if desktop is not None:
            count = safe(desktop.get_child_count, 0) or 0
            for i in range(count):
                app = safe(lambda i=i: desktop.get_child_at_index(i))
                if app is None:
                    continue
                if safe(app.get_process_id, -1) != pid:
                    continue
                frames = []
                for node, depth in iter_tree(app, 0, [2000]):
                    if node_role(node) in ("frame", "window"):
                        frames.append(node)
                if frames:
                    # Prefer the ui_native window, but any frame from our PID is
                    # enough to scope the recursive search.
                    for frame in frames:
                        if "chemical" in node_name(frame).lower() or "ui_a11y" in node_name(frame).lower():
                            return frame
                    return frames[0]
        time.sleep(0.1)
    return None


def action_names(node):
    iface = safe(node.get_action_iface)
    if iface is None:
        return []
    count = safe(iface.get_n_actions, 0) or 0
    names = []
    for i in range(count):
        names.append((safe(lambda i=i: iface.get_action_name(i), "") or "").strip())
    return names


def find_button(frame, wanted):
    for node, _ in iter_tree(frame):
        if node_name(node) != wanted:
            continue
        if node_role(node) not in ("push button", "button", "toggle button"):
            continue
        names = action_names(node)
        if any(n.lower() == "click" for n in names):
            return node, names
    return None, []


def find_named(frame, wanted, roles):
    for node, _ in iter_tree(frame):
        if node_name(node) == wanted and node_role(node) in roles:
            return node
    return None


def find_entry(frame, wanted):
    for node, _ in iter_tree(frame):
        if node_name(node) != wanted:
            continue
        if node_role(node) not in ("entry", "password text"):
            continue
        if safe(node.is_text, False):
            return node
    return None


def entry_text(Atspi, node):
    # pyatspi's Accessible.get_text() override shadows the Text interface's
    # get_text(start, end); call the interface method explicitly.
    count = safe(lambda: Atspi.Text.get_character_count(node), 0) or 0
    return safe(lambda: Atspi.Text.get_text(node, 0, count))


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


def main():
    parser = argparse.ArgumentParser(description="Real AT-SPI probe for Chemical ui_native")
    parser.add_argument("--exe", required=True, help="built ui_a11y_app executable")
    parser.add_argument("--timeout", type=float, default=20.0, help="startup/action timeout seconds")
    parser.add_argument("--dump-tree", action="store_true", help="print the AT-SPI tree under the main frame")
    args = parser.parse_args()

    if not os.path.isfile(args.exe) or not os.access(args.exe, os.X_OK):
        print(f"a11y FAIL executable not found or not executable: {args.exe}", file=sys.stderr)
        return 1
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

    env = dict(os.environ)
    modules = env.get("GTK_MODULES", "")
    if "atk-bridge" not in modules:
        env["GTK_MODULES"] = (modules + ":gail:atk-bridge").strip(":")
    env["CHEMICAL_UI_A11Y_LOG"] = "1"
    env.pop("NO_AT_BRIDGE", None)

    try:
        proc = subprocess.Popen(
            [args.exe],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            bufsize=1,
            env=env,
        )
    except Exception as exc:
        print(f"a11y FAIL launch failed: {exc}", file=sys.stderr)
        return 1

    reader = Reader(proc.stdout)
    reader.start()
    deadline = time.monotonic() + args.timeout
    failures = []
    try:
        frame = find_frame(Atspi, proc.pid, deadline)
        if frame is None:
            failures.append("main frame not found on AT-SPI bus")
            return finish(proc, reader, failures)
        frame_name = node_name(frame)

        # The mirror rebuilds when its signature changes (the first GTK
        # allocation can settle into a second rebuild). Wait for the log to go
        # quiet, then re-resolve the button so we act on a live widget.
        if not wait_for_line(reader, "A11Y_MIRROR", deadline):
            failures.append("host did not log an accessibility mirror")
        elif not any("A11Y_MIRROR" in line and "active=1" in line for line in reader.snapshot()):
            failures.append("host reported an inactive accessibility mirror")
        last_count = -1
        stable = 0
        while time.monotonic() < deadline:
            count = sum(1 for line in reader.snapshot() if "A11Y_MIRROR" in line)
            if count == last_count and count > 0:
                stable += 1
                if stable >= 2:
                    break
            else:
                stable = 0
            last_count = count
            time.sleep(0.25)

        if args.dump_tree:
            for node, depth in iter_tree(frame):
                acts = action_names(node)
                suffix = f" actions={acts}" if acts else ""
                print(f"ATSPI {'  ' * depth}{node_role(node)} '{node_name(node)}'{suffix}", flush=True)

        button = None
        names = []
        while time.monotonic() < deadline:
            button, names = find_button(frame, "Accessible Save")
            if button is not None:
                break
            time.sleep(0.1)
        if button is None:
            failures.append("button 'Accessible Save' not found with a click action")
        else:
            role = node_role(button)
            if role not in ("push button", "button"):
                failures.append(f"button role is '{role}', expected push button")
            if not any(n.lower() == "click" for n in names):
                failures.append(f"button actions {names!r} do not include click")

        heading = find_named(frame, "Accessibility", ("heading",))
        if heading is None:
            failures.append("heading 'Accessibility' not exposed with heading role")
        body = find_named(frame, "Native GTK accessibility mirror", ("text", "label"))
        if body is None:
            failures.append("body text 'Native GTK accessibility mirror' not exposed")

        entry = find_entry(frame, "Name")
        if entry is None:
            failures.append("entry 'Name' not found")
        else:
            value = entry_text(Atspi, entry)
            if value != "Ada Lovelace":
                failures.append(f"entry value is {value!r}, expected 'Ada Lovelace'")

        if button is not None and not failures:
            idx = 0
            for i, name in enumerate(names):
                if name.lower() == "click":
                    idx = i
                    break
            try:
                button.do_action(idx)
            except Exception as exc:
                failures.append(f"do_action({idx}) failed: {exc}")
            if not wait_for_line(reader, "A11Y_ACTIVATED", time.monotonic() + 5.0):
                failures.append("stdout did not contain A11Y_ACTIVATED after AT-SPI click")

        return finish(proc, reader, failures, frame_name=frame_name, button=button)
    finally:
        if proc.poll() is None:
            proc.terminate()
            try:
                proc.wait(timeout=3)
            except Exception:
                proc.kill()


def finish(proc, reader, failures, frame_name="?", button=None):
    try:
        proc.wait(timeout=5)
    except Exception:
        proc.terminate()
    lines = reader.snapshot()
    if failures:
        print("a11y FAIL " + "; ".join(failures), file=sys.stderr)
        for line in lines[-40:]:
            print(f"  app: {line.rstrip()}", file=sys.stderr)
        return 1
    role = node_role(button) if button is not None else "?"
    print(f"a11y PASS frame='{frame_name}' button='Accessible Save' role='{role}' "
          f"entry='Name' value='Ada Lovelace' activated=1")
    for line in lines:
        if "A11Y_MIRROR" in line:
            print(f"  {line.rstrip()}")
            break
    return 0


if __name__ == "__main__":
    sys.exit(main())
