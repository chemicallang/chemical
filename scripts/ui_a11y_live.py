#!/usr/bin/env python3
"""Shared live-application helpers for the P6.6b accessibility probes.

This module drives the real example applications through their real debug
server (``--ui-debug-port``) and reads the real AT-SPI tree. It is deliberately
stdlib-only apart from PyGObject/AT-SPI, and it does not fake a debug server or
an accessibility tree.

Used by:
  * ``scripts/ui_keyboard_probe.py``  — keyboard-only traversal
  * ``scripts/ui_text200_live.py``    — runtime 200% reflow
  * ``scripts/ui_orca_probe.py``      — Orca walkthrough

Run those wrappers (they put the probe and the app on an isolated D-Bus session
so a developer's Orca/terminal cannot contaminate the run).
"""
import errno
import json
import os
import signal
import socket
import subprocess
import sys
import time

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(SCRIPT_DIR)
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

import ui_a11y_examples as base  # noqa: E402

BLOCKED = 3

# App metadata: module path, display name, expected focus/action anchors.
APPS = {
    "settings": {
        "module": "lang/examples/ui_settings/app/chemical.mod",
        "title": "Settings",
        # A known navigation control and a known text-entry control.
        "anchor": "Profile",
        "anchor_role": "list item",
        "entry": "Search",
        "activation": "Appearance",
        "activation_evidence": "Theme",
        "wide": (1440, 900),
        "narrow": (640, 1000),
        "orca_labels": ["Profile", "Appearance", "Search"],
        "orca_max_tabs": 10,
    },
    "dashboard": {
        "module": "lang/examples/ui_dashboard/app/chemical.mod",
        "title": "Dashboard",
        "anchor": "Analytics",
        "anchor_role": "text",
        "entry": "Search releases",
        "activation": "Releases",
        "activation_evidence": "Releases",
        "wide": (1440, 900),
        "narrow": (640, 1000),
        "orca_labels": ["Refresh", "Export"],
        "orca_max_tabs": 10,
    },
    "chat": {
        "module": "lang/examples/ui_chat/app/chemical.mod",
        "title": "Chat",
        "anchor": "Channels",
        "anchor_role": "text",
        "entry": "Search messages",
        "activation": "Send",
        "activation_evidence": "Send",
        "wide": (1440, 900),
        "narrow": (640, 1000),
        "orca_labels": ["# general", "Channel"],
        "orca_max_tabs": 18,
    },
    "media": {
        "module": "lang/examples/ui_media/app/chemical.mod",
        "title": "Media",
        "anchor": "Play",
        "anchor_role": "push button",
        "entry": "Search tracks",
        "activation": "Play",
        "activation_evidence": "Pause",
        "wide": (1440, 900),
        "narrow": (640, 1000),
        "orca_labels": ["Play", "Albums"],
        "orca_max_tabs": 12,
    },
}

# Roles that are not keyboard-focusable controls even when a toolkit marks them
# focusable (scroll containers are commonly focusable in GTK).
NON_CONTROL_ROLES = {
    "text",
    "label",
    "heading",
    "panel",
    "frame",
    "window",
    "application",
    "filler",
    "separator",
    "image",
    "scroll pane",
    "viewport",
    "document frame",
    "redundant object",
}


def log(msg):
    print(msg, flush=True)


def fail(msg):
    print(f"a11y-live FAIL {msg}", flush=True)
    return 1


def blocked(msg):
    print(f"a11y-live BLOCKED {msg}", flush=True)
    return BLOCKED


def free_port():
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    try:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]
    finally:
        s.close()


def runtime_dir():
    return os.environ.get("XDG_RUNTIME_DIR") or "/tmp"


def discovery_path(pid):
    return os.path.join(runtime_dir(), f"chemical-ui-{pid}.json")


class RpcError(RuntimeError):
    def __init__(self, method, error):
        self.method = method
        self.error = error
        super().__init__(f"{method}: {error}")


class LiveClient:
    """Minimal real NDJSON client for the Chemical UI debug server."""

    def __init__(self, port, token, timeout=15.0):
        self.port = int(port)
        self.token = token
        self.timeout = float(timeout)
        self.sock = socket.create_connection(("127.0.0.1", self.port), timeout=self.timeout)
        self.sock.settimeout(self.timeout)
        self.reader = self.sock.makefile("rb")
        self.next_id = 0

    def close(self):
        try:
            self.sock.close()
        except Exception:
            pass

    def call(self, method, params=None, timeout=None):
        self.next_id += 1
        req_id = self.next_id
        request = {
            "jsonrpc": "2.0",
            "id": req_id,
            "method": method,
            "params": params or {},
            "token": self.token,
        }
        deadline = time.monotonic() + (self.timeout if timeout is None else timeout)
        self.sock.sendall((json.dumps(request, separators=(",", ":")) + "\n").encode("utf-8"))
        while time.monotonic() < deadline:
            remaining = max(0.05, deadline - time.monotonic())
            self.sock.settimeout(remaining)
            try:
                line = self.reader.readline()
            except socket.timeout:
                continue
            if not line:
                raise RpcError(method, "connection closed")
            try:
                response = json.loads(line.decode("utf-8", "replace"))
            except Exception:
                continue
            if response.get("id") != req_id:
                # event notification / unrelated response
                continue
            if "error" in response:
                raise RpcError(method, response["error"])
            return response.get("result", {})
        raise RpcError(method, "timeout waiting for response")

    def wait_ready(self, deadline):
        last = None
        while time.monotonic() < deadline:
            try:
                return self.call("hello", {}, timeout=max(0.5, deadline - time.monotonic()))
            except RpcError as exc:
                last = exc
                code = (exc.error or {}).get("code") if isinstance(exc.error, dict) else None
                if code not in (-32603, None):
                    raise
                time.sleep(0.05)
        raise RpcError("hello", f"not ready: {last}")

    # --- typed helpers -------------------------------------------------
    def _retry(self, fn, attempts=40, delay=0.05):
        """Retry read-only calls while the UI thread is servicing a rebuild."""
        last = None
        for _ in range(attempts):
            try:
                return fn()
            except RpcError as exc:
                last = exc
                code = (exc.error or {}).get("code") if isinstance(exc.error, dict) else None
                if code not in (-32006, -32603, -32002, None):
                    raise
                time.sleep(delay)
        raise last

    def tree(self):
        return self._retry(lambda: self.call("tree.snapshot", {}))

    def state(self):
        return self._retry(lambda: self.call("state.snapshot", {}).get("state", {}))

    def windows(self):
        return self._retry(lambda: self.call("window.list", {}))

    def focus_primary(self):
        primary = self.windows().get("primary")
        if not primary:
            return False
        self.call("window.focus", {"window": primary})
        return True

    def key(self, chord, action="tap", wait=True):
        result = self.call("input.key", {"code": chord, "action": action})
        if wait and not result.get("completed", True):
            # The debug command was accepted but its completion frame has not
            # published yet. Tests poll real state instead of treating this as
            # a failure.
            return result
        return result

    def type_text(self, node_id, text):
        params = {"text": text}
        if node_id:
            params["node_id"] = node_id
        return self.call("input.text", params)

    def audit(self, **opts):
        params = {}
        for key in ("min_target", "preferred_target"):
            if key in opts and opts[key]:
                params[key] = opts[key]
        params["contrast"] = opts.get("contrast", True)
        params["headings"] = opts.get("headings", True)
        return self._retry(lambda: self.call("audit.run", params))

    def find(self, role=None, name=None, label=None, test_id=None, all_=False):
        params = {}
        if role:
            params["role"] = role
        if name:
            params["name"] = name
        if label:
            params["label"] = label
        if test_id:
            params["test_id"] = test_id
        if all_:
            params["all"] = True
        return self.call("tree.find", params)

    def action(self, node_id, index=0):
        return self.call("action.invoke", {"node_id": node_id})


class LiveApp:
    """Launch one real example app with the real debug server, hidden."""

    def __init__(self, name, exe, width=None, height=None, extra_env=None, headed=False):
        self.name = name
        self.exe = os.path.abspath(exe)
        self.width = width
        self.height = height
        self.extra_env = dict(extra_env or {})
        self.headed = headed
        self.proc = None
        self.client = None
        self.pid = None
        self.port = None
        self.stdout_path = None
        self._out = None

    def __enter__(self):
        self.start()
        return self

    def __exit__(self, exc_type, exc, tb):
        self.stop()
        return False

    def start(self):
        if not os.path.isfile(self.exe) or not os.access(self.exe, os.X_OK):
            raise RuntimeError(f"missing executable: {self.exe}")
        env = dict(os.environ)
        env.update(self.extra_env)
        if not self.headed:
            env["CHEMICAL_UI_TEST_HIDDEN"] = "1"
        env["CHEMICAL_UI_ASSETS_DEV"] = "1"
        env["CHEMICAL_UI_A11Y_LOG"] = "1"
        modules = env.get("GTK_MODULES", "")
        if "atk-bridge" not in modules:
            env["GTK_MODULES"] = (modules + ":gail:atk-bridge").strip(":")
        env.pop("NO_AT_BRIDGE", None)
        self.port = free_port()
        args = [self.exe, f"--ui-debug-port={self.port}"]
        if self.width:
            args.append(f"--ui-width={int(self.width)}")
        if self.height:
            args.append(f"--ui-height={int(self.height)}")
        self.stdout_path = os.path.join(
            "/tmp", f"chemical-ui-a11y-{self.name}-{os.getpid()}.log"
        )
        self._out = open(self.stdout_path, "wb")
        self.proc = subprocess.Popen(
            args,
            cwd=ROOT,
            stdout=self._out,
            stderr=subprocess.STDOUT,
            env=env,
            start_new_session=True,
        )
        self.pid = self.proc.pid
        deadline = time.monotonic() + 30.0
        disc = discovery_path(self.pid)
        while time.monotonic() < deadline:
            if os.path.isfile(disc):
                break
            if self.proc.poll() is not None:
                raise RuntimeError(
                    f"{self.name} exited before discovery (see {self.stdout_path})"
                )
            time.sleep(0.05)
        else:
            raise RuntimeError(f"{self.name}: no debug discovery at {disc}")
        with open(disc, "r", encoding="utf-8") as fh:
            record = json.load(fh)
        self.client = LiveClient(record["port"], record["token"])
        self.client.wait_ready(time.monotonic() + 20.0)
        self.client.focus_primary()
        # Wait for the real frame to publish the focus change.
        time.sleep(0.35)
        return self

    def stop(self):
        if self.client is not None:
            try:
                self.client.call("shutdown", {}, timeout=2.0)
            except Exception:
                pass
            self.client.close()
            self.client = None
        if self.proc is not None and self.proc.poll() is None:
            self.proc.terminate()
            try:
                self.proc.wait(timeout=3.0)
            except Exception:
                try:
                    self.proc.kill()
                except Exception:
                    pass
        if self._out is not None:
            try:
                self._out.close()
            except Exception:
                pass
        try:
            os.unlink(discovery_path(self.pid))
        except Exception:
            pass

    # convenience
    def state(self):
        return self.client.state()

    def tree(self):
        return self.client.tree()

    def key(self, chord, **kw):
        return self.client.key(chord, **kw)

    def audit(self, **kw):
        return self.client.audit(**kw)


# ---------------------------------------------------------------------------
# AT-SPI helpers (real tree, no mock)
# ---------------------------------------------------------------------------

def load_atspi_or_none():
    return base.load_atspi()


def find_app(Atspi, pid, timeout=15.0):
    return base.find_app(Atspi, pid, time.monotonic() + timeout)


def focused_atspi(Atspi, app):
    """Return (role, name, states) for the FOCUSED node in the app tree."""
    try:
        nodes = base.read_tree(app)
    except Exception:
        return None
    for item in nodes:
        node = item["node"]
        try:
            states = base.state_names(Atspi, node)
        except Exception:
            continue
        if "FOCUSED" in states:
            return {
                "role": item["role"],
                "name": item["name"],
                "states": sorted(states),
                "node": node,
            }
    return None


def wait_focused(Atspi, app, timeout=2.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        got = focused_atspi(Atspi, app)
        if got is not None:
            return got
        time.sleep(0.05)
    return None


def wait_focused_name(Atspi, app, name, timeout=1.5):
    """Wait for the AT-SPI FOCUSED node to match ``name`` (toolkit lag)."""
    deadline = time.monotonic() + timeout
    last = None
    while time.monotonic() < deadline:
        last = focused_atspi(Atspi, app)
        if last is not None and last.get("name") == name:
            return last
        time.sleep(0.03)
    return last


def wait_focus_shift(Atspi, app, previous_name, timeout=3.0):
    """Wait until the AT-SPI focused node name differs from ``previous_name``."""
    deadline = time.monotonic() + timeout
    last = None
    while time.monotonic() < deadline:
        last = focused_atspi(Atspi, app)
        if last is not None and last["name"] != previous_name:
            return last
        time.sleep(0.03)
    return last


def atspi_interactive(Atspi, app):
    """List focusable, named, interactive AT-SPI controls."""
    items = []
    for item in base.read_tree(app):
        role = item["role"]
        if role in NON_CONTROL_ROLES:
            continue
        states = base.state_names(Atspi, item["node"])
        if "FOCUSABLE" not in states:
            continue
        if "SENSITIVE" not in states:
            continue
        items.append(
            {
                "role": role,
                "name": item["name"],
                "focusable": True,
                "states": sorted(states),
            }
        )
    return items


def atspi_name_set(Atspi, app):
    return {item["name"] for item in atspi_interactive(Atspi, app) if item["name"]}


# ---------------------------------------------------------------------------
# Semantic-tree helpers
# ---------------------------------------------------------------------------

def semantic_nodes(snapshot):
    return snapshot.get("nodes", []) if isinstance(snapshot, dict) else []


def semantic_focused(snapshot):
    for node in semantic_nodes(snapshot):
        if node.get("focused"):
            return node
    return None


def semantic_focusable_controls(snapshot):
    out = []
    for node in semantic_nodes(snapshot):
        if not node.get("focusable") or node.get("disabled"):
            continue
        role = (node.get("role") or "").lower()
        if role in NON_CONTROL_ROLES:
            continue
        out.append(node)
    return out


def node_display(node):
    if node is None:
        return "<none>"
    name = node.get("label") or node.get("value") or node.get("test_id") or ""
    role = node.get("role") or "?"
    if name:
        return f"{role} {name!r}"
    return f"{role} ({node.get('id')})"


def semantic_identity(node):
    if node is None:
        return None
    key = node.get("key") or {}
    return (key.get("hash"), key.get("tag"), key.get("id"))


def wait_semantic_focus(app, previous_identity, timeout=3.0, allow_none=False):
    deadline = time.monotonic() + timeout
    last = None
    while time.monotonic() < deadline:
        try:
            snap = app.tree()
        except Exception:
            time.sleep(0.04)
            continue
        last = semantic_focused(snap)
        if allow_none and last is None:
            return None
        if last is not None and semantic_identity(last) != previous_identity:
            return last
        time.sleep(0.04)
    return last


def snapshot_with_app(app, tries=20):
    for _ in range(tries):
        try:
            return app.tree()
        except Exception:
            time.sleep(0.05)
    raise RuntimeError("tree.snapshot failed")


def audit_overflow_codes(report):
    codes = []
    for finding in report.get("findings", []):
        codes.append(finding.get("code") or "")
    return codes


def wait_text_scale(app, expected, timeout=6.0):
    deadline = time.monotonic() + timeout
    last = None
    while time.monotonic() < deadline:
        last = app.state().get("text_scale")
        if last is not None and abs(float(last) - expected) < 0.01:
            return float(last)
        time.sleep(0.05)
    return last


def desktop_ready(Atspi):
    try:
        return Atspi.get_desktop(0) is not None
    except Exception:
        return False


def cleanup_stale_discovery():
    """Remove discovery files whose pid is no longer alive."""
    directory = runtime_dir()
    try:
        names = os.listdir(directory)
    except Exception:
        return
    for name in names:
        if not name.startswith("chemical-ui-") or not name.endswith(".json"):
            continue
        path = os.path.join(directory, name)
        try:
            pid = int(name[len("chemical-ui-"):-len(".json")])
        except Exception:
            continue
        try:
            os.kill(pid, 0)
        except OSError as exc:
            if exc.errno == errno.ESRCH:
                try:
                    os.unlink(path)
                except Exception:
                    pass
