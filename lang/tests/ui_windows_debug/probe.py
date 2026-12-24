#!/usr/bin/env python3
"""Real Windows debug-server probe for the Chemical Win32 native host.

Launches a built ui_windows_debug app with CHEMICAL_UI_DEBUG_TOKEN and
--ui-debug-port=N, discovers it through %LOCALAPPDATA%\\chemical-ui-<pid>.json
(or %TEMP% fallback), and drives the real TCP/NDJSON JSON-RPC endpoint with a
minimal localhost client. No mocks: every success requires a real socket reply
and/or file on disk. Linux-only paths are never used.
"""
import argparse
import base64
import ctypes
from ctypes import wintypes
import json
import os
import re
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import time
import zlib

NODE_ID = re.compile(r"^n[0-9]+:[0-9]+$")
WINDOW_ID = re.compile(r"^w[0-9]+:[0-9]+$")


def free_port():
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]
    s.close()
    return port


def makelparam(x, y):
    return ((int(y) & 0xFFFF) << 16) | (int(x) & 0xFFFF)


def find_window_hwnd(pid, title=None):
    """Find the primary chem_window HWND owned by pid (largest visible one)."""
    user32 = ctypes.windll.user32
    WNDENUMPROC = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    user32.GetWindowThreadProcessId.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.DWORD)]
    user32.GetWindowThreadProcessId.restype = wintypes.DWORD
    user32.GetWindowTextW.argtypes = [wintypes.HWND, wintypes.LPWSTR, ctypes.c_int]
    user32.GetWindowTextW.restype = ctypes.c_int
    user32.GetClassNameW.argtypes = [wintypes.HWND, wintypes.LPWSTR, ctypes.c_int]
    user32.GetClassNameW.restype = ctypes.c_int
    user32.IsWindowVisible.argtypes = [wintypes.HWND]
    user32.IsWindowVisible.restype = wintypes.BOOL
    user32.GetClientRect.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.RECT)]
    user32.GetClientRect.restype = wintypes.BOOL
    user32.EnumWindows.argtypes = [WNDENUMPROC, wintypes.LPARAM]
    user32.EnumWindows.restype = wintypes.BOOL

    candidates = []

    def _cb(hwnd, _lparam):
        wpid = wintypes.DWORD()
        user32.GetWindowThreadProcessId(hwnd, ctypes.byref(wpid))
        if wpid.value == pid and user32.IsWindowVisible(hwnd):
            cls = ctypes.create_unicode_buffer(64)
            user32.GetClassNameW(hwnd, cls, 64)
            if cls.value == "chem_window":
                buf = ctypes.create_unicode_buffer(256)
                user32.GetWindowTextW(hwnd, buf, 256)
                rc = wintypes.RECT()
                user32.GetClientRect(hwnd, ctypes.byref(rc))
                area = max(0, rc.right - rc.left) * max(0, rc.bottom - rc.top)
                candidates.append((area, buf.value, int(hwnd)))
        return True

    user32.EnumWindows(WNDENUMPROC(_cb), 0)
    if title is not None:
        for _area, text, hwnd in candidates:
            if text == title:
                return hwnd
    if candidates:
        candidates.sort(key=lambda item: item[0], reverse=True)
        return candidates[0][2]
    return None


def post_message(hwnd, msg, wp=0, lp=0):
    user32 = ctypes.windll.user32
    user32.PostMessageW.argtypes = [wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM]
    user32.PostMessageW.restype = wintypes.BOOL
    return bool(user32.PostMessageW(hwnd, msg, wp, lp))


def set_thread_dpi_awareness(context):
    """Set thread DPI context so PostMessage coordinates are not virtualized."""
    try:
        fn = getattr(ctypes.windll.user32, "SetThreadDpiAwarenessContext", None)
        if fn is None:
            return None
        fn.argtypes = [ctypes.c_void_p]
        fn.restype = ctypes.c_void_p
        return fn(ctypes.c_void_p(context))
    except Exception:
        return None


def restore_thread_dpi_awareness(old):
    if old is None:
        return
    try:
        fn = getattr(ctypes.windll.user32, "SetThreadDpiAwarenessContext", None)
        if fn is not None:
            fn.argtypes = [ctypes.c_void_p]
            fn.restype = ctypes.c_void_p
            fn(ctypes.c_void_p(old))
    except Exception:
        pass


class Rpc:
    def __init__(self, sock):
        self.sock = sock
        self.buf = b""
        self.next_id = 1
        self.notifications = []

    def send_raw(self, line):
        self.sock.sendall(line.encode("utf-8") + b"\n")

    def recv_line(self):
        while b"\n" not in self.buf:
            chunk = self.sock.recv(65536)
            if not chunk:
                raise RuntimeError("connection closed by server")
            self.buf += chunk
        line, self.buf = self.buf.split(b"\n", 1)
        return line.decode("utf-8")

    def recv_message(self):
        return json.loads(self.recv_line())

    def call(self, method, params=None, token=None):
        ident = self.next_id
        self.next_id += 1
        self.sock.settimeout(30.0)
        if method is None:
            self.send_raw(params)
            return {"raw": params}, self.recv_message()
        req = {"jsonrpc": "2.0", "id": ident, "method": method,
               "params": params or {}, "token": token}
        self.send_raw(json.dumps(req))
        while True:
            msg = self.recv_message()
            if msg.get("id") == ident:
                return ident, msg
            self.notifications.append(msg)

    def take_notification(self, kind):
        for i, msg in enumerate(self.notifications):
            if (msg.get("method") == "events.event" and
                    msg.get("params", {}).get("kind") == kind):
                return self.notifications.pop(i).get("params", {})
        return None

    def wait_notification(self, kind, timeout, match=None):
        deadline = time.monotonic() + timeout
        try:
            while time.monotonic() < deadline:
                for i, msg in enumerate(self.notifications):
                    if (msg.get("method") == "events.event" and
                            msg.get("params", {}).get("kind") == kind and
                            (match is None or match(msg.get("params", {})))):
                        return self.notifications.pop(i).get("params", {})
                remaining = max(0.05, min(0.25, deadline - time.monotonic()))
                self.sock.settimeout(remaining)
                try:
                    self.notifications.append(self.recv_message())
                except socket.timeout:
                    continue
            raise RuntimeError(f"no {kind} notification within {timeout:.1f}s")
        finally:
            self.sock.settimeout(30.0)


def decode_png_rgba(data):
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("not a PNG signature")
    pos = 8
    width = height = None
    idat = b""
    depth = color = None
    while pos + 8 <= len(data):
        length = struct.unpack(">I", data[pos:pos + 4])[0]
        ctype = data[pos + 4:pos + 8]
        body = data[pos + 8:pos + 8 + length]
        pos += 12 + length
        if ctype == b"IHDR":
            width, height, depth, color = struct.unpack(">IIBB", body[:10])
        elif ctype == b"IDAT":
            idat += body
        elif ctype == b"IEND":
            break
    if width is None or height is None or depth != 8 or color != 6:
        raise ValueError(f"unsupported PNG (w={width} h={height} depth={depth} color={color})")
    raw = zlib.decompress(idat)
    row = width * 4
    out = bytearray(height * row)
    for y in range(height):
        start = y * (row + 1)
        if raw[start] != 0:
            raise ValueError(f"unsupported PNG filter {raw[start]} on row {y}")
        out[y * row:(y + 1) * row] = raw[start + 1:start + 1 + row]
    return width, height, bytes(out)


def fnv1a64(data):
    h = 1469598103934665603
    for b in data:
        h ^= b
        h = (h * 1099511628211) & 0xFFFFFFFFFFFFFFFF
    return f"{h:016x}"


def find_node(nodes, test_id=None, role=None, name=None):
    for n in nodes:
        if test_id is not None and n.get("test_id") != test_id:
            continue
        if role is not None and n.get("role") != role:
            continue
        if name is not None and n.get("label") != name:
            continue
        return n
    return None


class Probe:
    def __init__(self, exe, artifact_dir=None):
        self.exe = exe
        self.artifact_dir = artifact_dir
        self.failures = []
        self.checks = 0
        self.base = tempfile.mkdtemp(prefix="chem-win-ui-debug-")
        # Deliberately leave LOCALAPPDATA's target absent: the host must create
        # the per-user directory (and never follow a reparse point) itself.
        self.lad = os.path.join(self.base, "lad", "nested")
        # Non-ASCII capture root: CHEMICAL_UI_CAPTURE_ROOT must be read through
        # the wide Windows environment API, not the ANSI code page.
        self.capture_root = os.path.join(self.base, "captures-ü")
        os.makedirs(self.capture_root, exist_ok=True)
        self.proc = None
        self.sock = None
        self.rpc = None
        self.disc = None
        self.token = "win-debug-probe-token-0123456789"
        self.port = free_port()
        self.info = {}

    def check(self, cond, msg):
        self.checks += 1
        if cond:
            print(f"  ok {self.checks}: {msg}")
        else:
            print(f"  FAIL: {msg}")
            self.failures.append(msg)
        return cond

    def ok(self, msg):
        return self.check(True, msg)

    def start_app(self, extra_args=None, localappdata=True):
        env = os.environ.copy()
        if localappdata:
            env["LOCALAPPDATA"] = self.lad
        else:
            env.pop("LOCALAPPDATA", None)
            env["TEMP"] = self.lad
            env["TMP"] = self.lad
        env["CHEMICAL_UI_DEBUG_TOKEN"] = self.token
        env["CHEMICAL_UI_CAPTURE_ROOT"] = self.capture_root
        env["CHEMICAL_UI_QUIT_AFTER_MS"] = "120000"
        args = [self.exe, f"--ui-debug-port={self.port}"] + (extra_args or [])
        self.proc = subprocess.Popen(args, env=env, stdout=subprocess.PIPE,
                                     stderr=subprocess.STDOUT, text=True)
        self.disc = os.path.join(self.lad, f"chemical-ui-{self.proc.pid}.json")
        deadline = time.monotonic() + 20.0
        while time.monotonic() < deadline and not os.path.exists(self.disc):
            if self.proc.poll() is not None:
                break
            time.sleep(0.05)
        if not os.path.exists(self.disc):
            out = ""
            try:
                out, _ = self.proc.communicate(timeout=2)
            except Exception:
                pass
            self.failures.append(f"discovery file missing: {self.disc}; output={out[-600:]!r}")
            return False
        return True

    def connect(self):
        deadline = time.monotonic() + 5.0
        raw = ""
        while time.monotonic() < deadline:
            try:
                raw = open(self.disc, encoding="utf-8").read()
                if raw.strip():
                    self.info = json.loads(raw)
                    break
            except (PermissionError, json.JSONDecodeError, OSError):
                pass
            time.sleep(0.02)
        if not self.info:
            self.failures.append(f"discovery file unreadable: {self.disc}")
            return False
        self.check(self.info.get("pid") == self.proc.pid, "discovery pid matches app pid")
        self.check(self.info.get("port") == self.port, "discovery port matches requested port")
        self.check(self.info.get("token") == self.token, "discovery token matches env token")
        self.check(self.info.get("protocol") == "ui.debug.v1", "discovery protocol ui.debug.v1")
        self.check(self.info.get("protocol_version") == 1, "discovery protocol_version 1")
        self.check(isinstance(self.info.get("started_ms"), int) and self.info["started_ms"] > 0,
                   "discovery started_ms is unix-ms")
        self.sock = socket.create_connection(("127.0.0.1", self.port), timeout=10)
        self.rpc = Rpc(self.sock)

    def call(self, method, params=None, token=None):
        tok = self.token if token is None else token
        _, resp = self.rpc.call(method, params, tok)
        return resp

    def ok_result(self, method, params=None, label=None):
        resp = self.call(method, params)
        if "error" in resp:
            self.failures.append(f"{label or method} failed: {resp['error']}")
            self.checks += 1
            print(f"  FAIL: {label or method} failed: {resp['error']}")
            return None
        self.checks += 1
        print(f"  ok {self.checks}: {label or method}")
        return resp.get("result")

    def wait_hello(self):
        deadline = time.monotonic() + 15
        last = None
        while time.monotonic() < deadline:
            resp = self.call("hello")
            last = resp
            if "result" in resp:
                return resp["result"]
            time.sleep(0.05)
        self.failures.append(f"hello never ready: {last}")
        return None

    def wait_idle(self, timeout=5000):
        return self.call("wait.idle", {"timeout_ms": timeout})

    def frame_step(self):
        resp = self.call("frame.step", {})
        return resp.get("result", {}) if "error" not in resp else resp

    def tree_nodes(self, window=None):
        params = {}
        if window:
            params["window"] = window
        res = self.call("tree.snapshot", params)
        if "error" in res:
            self.failures.append(f"tree.snapshot failed: {res['error']}")
            return []
        return res.get("result", {}).get("nodes", [])

    def screenshot(self, params=None):
        resp = self.call("screenshot", params or {})
        if "error" in resp:
            self.failures.append(f"screenshot {params} failed: {resp['error']}")
            return None
        return resp.get("result", {})

    def status_label(self):
        n = find_node(self.tree_nodes(), test_id="debug-status")
        return (n or {}).get("label", "")

    def counter(self, label, name):
        m = re.search(name + r"=([0-9]+)", label or "")
        return int(m.group(1)) if m else -1

    def input_call(self, method, params, label):
        resp = self.call(method, params)
        if "error" in resp:
            self.failures.append(f"{label} failed: {resp['error']}")
            self.checks += 1
            print(f"  FAIL: {label}: {resp['error']}")
            return None
        res = resp.get("result", {})
        ok = res.get("accepted") is True and res.get("queued") is True and res.get("completed") is True
        if not ok:
            self.failures.append(f"{label} did not complete: {resp}")
        self.check(ok, label)
        if not ok:
            return None
        self.wait_idle()
        return res

    def snapshot_state(self):
        resp = self.call("state.snapshot", {})
        if "error" in resp:
            self.failures.append(f"state.snapshot failed: {resp['error']}")
            return None
        return resp.get("result", {})

    def audit(self, window=None):
        params = {"min_target": 24, "preferred_target": 44, "contrast": True, "headings": True}
        if window:
            params["window"] = window
        return self.ok_result("audit.run", params, "audit.run" + (f" target={window}" if window else ""))

    def run(self):
        print(f"== Windows debug probe exe={self.exe} base={self.base} ==")
        # ---------- discovery + auth / hello ----------
        if not self.start_app(["--extra-window", "--audit-fixture"]):
            return 1
        self.connect()
        self.ok("discovery file exists and schema matches")
        ftime = os.path.getmtime(self.disc)
        self.check(abs(time.time() - ftime) < 30, "discovery file freshly written")

        wrong = self.call("hello", {}, token="wrong-token")
        self.check(wrong.get("error", {}).get("code") == -32001 and
                   wrong.get("error", {}).get("data", {}).get("ui_code") == "Unauthorized",
                   "wrong token is typed Unauthorized (-32001)")

        malformed = self.call(None, '{"jsonrpc":"2.0","id":99,')
        self.check(malformed.get("error", {}).get("code") == -32700,
                   "malformed JSON returns ParseError (-32700)")

        hello = self.wait_hello()
        if hello is None:
            return 1
        self.check(hello.get("protocol") == "ui.debug.v1" and hello.get("protocol_version") == 1,
                   "hello protocol/version")
        self.check(hello.get("pid") == self.proc.pid and hello.get("backend") == "win32",
                   "hello pid/backend=win32")
        caps = hello.get("capabilities") or {}
        self.check(caps.get("multi_window") is True and caps.get("a11y") is True,
                   "hello capabilities honest (multi_window true, a11y true MSAA)")
        unknown = self.call("does.not.exist")
        self.check(unknown.get("error", {}).get("code") == -32601,
                   "unknown method returns -32601")
        # Let the app's initial extra-window creation/presentation settle so
        # subsequent snapshots and node ids are from one stable frame.
        self.wait_idle()
        self.frame_step()
        self.wait_idle()

        # ---------- app.info / tree / inspect ----------
        ainfo = self.ok_result("app.info", label="app.info")
        if ainfo:
            self.check(ainfo.get("host", {}).get("backend") == "win32", "app.info host backend win32")
            self.check(float(ainfo.get("scale", 0)) == 1.0, "app.info scale 1.0")
            self.check(ainfo.get("window", {}).get("mapped") is True,
                       "app.info primary window mapped")
            self.check(ainfo.get("focus") is None, "app.info initial focus null")

        nodes = self.tree_nodes()
        self.check(len(nodes) >= 20, f"tree.snapshot has {len(nodes)} real nodes")
        for tid, role, name in [
            ("debug-heading", "Heading", "Debug Heading"),
            ("debug-action", "Button", "Debug Action"),
            ("debug-entry", "TextField", "Debug Field"),
            ("debug-gesture", "Button", "Gesture Pad"),
            ("debug-scroll", "ScrollView", None),
            ("debug-status", "Text", None),
            ("debug-error", "Button", "Report Error"),
        ]:
            n = find_node(nodes, test_id=tid)
            ok = n is not None and bool(NODE_ID.match(str(n.get("id", ""))))
            if role and n is not None:
                ok = ok and n.get("role") == role
            if name is not None and n is not None:
                ok = ok and n.get("label") == name
            if n is not None:
                b = n.get("bounds") or {}
                db = n.get("device_bounds") or {}
                ok = ok and float(b.get("w", 0)) > 0 and float(db.get("w", 0)) > 0
            self.check(ok, f"tree node {tid} role/name/id/bounds")

        heading = find_node(nodes, test_id="debug-heading")
        if heading:
            self.check(heading.get("source") is None, "tree node source is explicit null")
            self.check(heading.get("component") == "DebugPanel" or
                       any(n.get("component") == "DebugPanel" for n in nodes),
                       "tree publishes real DebugPanel component metadata")

        btn = find_node(nodes, test_id="debug-action")
        found = self.ok_result("tree.find", {"test_id": "debug-action"}, "tree.find test_id")
        if found and btn:
            fn = found.get("nodes", [])
            self.check(len(fn) == 1 and fn[0].get("id") == btn.get("id"),
                       "tree.find returns the same live node id")
        found_role = self.ok_result("tree.find", {"role": "Heading"}, "tree.find role")
        if found_role:
            self.check(found_role.get("count", 0) >= 1, "tree.find role finds Heading")
        if btn:
            insp = self.ok_result("node.inspect", {"node_id": btn.get("id")}, "node.inspect")
            if insp:
                self.check(insp.get("id") == btn.get("id") and
                           "parent_id" in insp and isinstance(insp.get("children"), list) and
                           len(insp.get("children", [])) >= 1,
                           f"node.inspect returns node + parent/children: id={insp.get('id')} "
                           f"parent_id={insp.get('parent_id')} children={insp.get('children')}")
                stack = insp.get("component_stack") or []
                self.check("DebugPanel" in stack, f"node.inspect component_stack={stack}")
                self.check(insp.get("source") is None, "node.inspect source null")
                acts = insp.get("actions") or []
                self.check("press" in acts and "focus" in acts, "node.inspect action verbs")
                self.check(bool(insp.get("key", {}).get("hash") or insp.get("key", {}).get("tag") is not None),
                           "node.inspect includes key identity")

        # ---------- perf ----------
        perf = self.ok_result("perf.stats", {"window": 10}, "perf.stats")
        if perf:
            self.check(perf.get("capacity") == 120 and perf.get("frame_count", 0) >= 1,
                       "perf.stats bounded ring with real frames")
            self.check(isinstance(perf.get("samples"), list) and len(perf.get("samples", [])) >= 1,
                       "perf.stats has real samples")
            self.check((perf.get("host") or {}).get("backend") == "win32", "perf.stats host win32")
            self.check("frame_us" in (perf.get("summary") or {}), "perf.stats p50/p95/p99 summary")
        bad_perf = self.call("perf.stats", {"window": 0})
        self.check(bad_perf.get("error", {}).get("code") == -32602, "perf.stats bad window -32602")

        # ---------- audit (real semantics) ----------
        audit = self.audit()
        if audit:
            self.check(audit.get("passed") is False and audit.get("errors", 0) >= 1,
                       "audit.run reports real fixture errors")
            codes = {f.get("code") for f in audit.get("findings", [])}
            tids = {f.get("test_id") for f in audit.get("findings", [])}
            self.check("UI-A11Y-007" in codes and "audit-low" in tids,
                       "audit.run detects low contrast on real semantics")
            self.check("UI-A11Y-005" in codes or "UI-A11Y-006" in codes,
                       "audit.run detects small target")
            self.check("UI-A11Y-001" in codes or "audit-missing-name" in tids or "audit-noname" in tids,
                       "audit.run detects missing accessible name")
            self.check("UI-A11Y-010" in codes or "audit-heading" in tids,
                       "audit.run detects skipped heading level")
            quiet = self.call("audit.run", {"contrast": False, "min_target": 8, "preferred_target": 8})
            qcodes = {f.get("code") for f in (quiet.get("result", {}).get("findings") or [])}
            self.check("UI-A11Y-007" not in qcodes and "UI-A11Y-005" not in qcodes,
                       "audit.run options disable contrast/min-target rules")

        # ---------- windows registry / targeting / extra ----------
        wlist_res = self.ok_result("window.list", {}, "window.list")
        wlist = (wlist_res or {}).get("windows", [])
        primary = next((w for w in wlist if w.get("primary")), None)
        extra = next((w for w in wlist if not w.get("primary")), None)
        self.check(len(wlist) == 2 and primary is not None and extra is not None,
                   "window.list shows primary + real extra Win32 window")
        extra_id = None
        if primary and extra:
            self.check(bool(WINDOW_ID.match(str(primary.get("id", "")))) and
                       bool(WINDOW_ID.match(str(extra.get("id", "")))) and
                       (wlist_res or {}).get("primary") == primary.get("id"),
                       "window ids stable w<idx>:<gen>, primary field set")
            self.check(extra.get("mapped") is True and extra.get("primary") is False,
                       "extra window mapped/non-primary")
            self.check(extra.get("title") == "Debug Extra", "extra window title")
            self.check(primary.get("title") == "Chemical Win32 Debug",
                       f"primary window title matches native title: {primary.get('title')!r}")
            extra_id = extra.get("id")
            # targeted tree/audit use the extra window's own semantics tree
            xaudit = self.audit(extra_id)
            if xaudit:
                xtids = {f.get("test_id") for f in xaudit.get("findings", [])}
                self.check("debug-extra-tiny" in xtids,
                           "window-targeted audit uses extra tree (debug-extra-tiny)")
            xt = self.call("tree.snapshot", {"window": extra_id})
            xres = xt.get("result", {})
            tw = xres.get("target_window") or {}
            self.check("error" not in xt and isinstance(tw, dict) and tw.get("id") == extra_id,
                       f"window-targeted tree.snapshot validated/annotated target_window: {tw}")
            # targeted input resolves against the shared published tree and
            # dispatches with the target WindowId (app counts extra commands)
            pre_st = self.snapshot_state()
            pre_extra = int(((pre_st or {}).get("state", {}).get("app") or {}).get("extra_commands", 0))
            resp = self.input_call("input.click", {"test_id": "debug-action", "window": extra_id},
                                   "input.click debug-action target=extra")
            if resp is not None:
                st = self.snapshot_state()
                app_state = (st or {}).get("state", {}).get("app") or {}
                self.check(int(app_state.get("extra_commands", -1)) > pre_extra,
                           f"window-targeted input reached extra window: {app_state}")
            # focus primary then extra
            fres_p = self.call("window.focus", {"window": primary.get("id")})
            self.check("error" not in fres_p and fres_p.get("result", {}).get("applied") is True,
                       "window.focus primary applied")
            self.wait_idle()
            self.frame_step()
            self.wait_idle()
            wl_p = (self.call("window.list", {}).get("result") or {})
            self.check(wl_p.get("focused") == primary.get("id"), "window.focus updated focused=primary")
            fres_e = self.call("window.focus", {"window": extra_id})
            self.check("error" not in fres_e and fres_e.get("result", {}).get("applied") is True,
                       "window.focus extra applied")
            self.wait_idle()
            self.frame_step()
            self.wait_idle()
            wl_e = (self.call("window.list", {}).get("result") or {})
            self.check(wl_e.get("focused") == extra_id, "window.focus updated focused=extra")
            # targeted screenshots: extra uses extra device allocation, distinct pixels
            pshot = self.screenshot({})
            xshot = self.screenshot({"window": extra_id})
            if pshot and xshot:
                pw, ph, prgba = decode_png_rgba(base64.b64decode(pshot["png_base64"]))
                xw, xh, xrgba = decode_png_rgba(base64.b64decode(xshot["png_base64"]))
                self.check((pw, ph) == (int(primary["device"]["w"]), int(primary["device"]["h"])),
                           "primary screenshot dimensions match window device")
                self.check((xw, xh) == (int(extra["device"]["w"]), int(extra["device"]["h"])),
                           "extra screenshot dimensions match extra device")
                self.check(fnv1a64(xrgba) == xshot.get("hash") and
                           ((xw, xh) != (pw, ph) or xrgba != prgba),
                           "extra screenshot hash verified and distinct from primary")
            # unsupported window.open + primary close
            wopen = self.call("window.open", {})
            self.check(wopen.get("error", {}).get("data", {}).get("ui_code") == "Unsupported",
                       "window.open is typed Unsupported")
            pclose = self.call("window.close", {"window": primary.get("id")})
            self.check(pclose.get("error", {}).get("data", {}).get("ui_code") == "Unsupported",
                       "primary window.close is typed Unsupported")

        # ---------- clock / frame.step ----------
        before_frame = (self.call("app.info", {}).get("result") or {}).get("frame", 0)
        fs = self.frame_step()
        self.check(fs.get("completed") is True and fs.get("frame", 0) > before_frame,
                   f"frame.step presented real frame {fs.get('frame')}")
        self.wait_idle()
        cg = self.ok_result("clock.get", {}, "clock.get")
        if cg:
            self.check(cg.get("source") == "host-virtual-clock", "clock.get virtual clock")
            t0 = float(cg.get("time_ms", 0.0))
            cp = self.ok_result("clock.pause", {}, "clock.pause")
            self.check((cp or {}).get("paused") is True, "clock.pause applied")
            cgp = self.ok_result("clock.get", {}, "clock.get paused")
            self.check((cgp or {}).get("paused") is True, "clock reports paused")
            cr = self.ok_result("clock.resume", {}, "clock.resume")
            self.check((cr or {}).get("paused") is False, "clock.resume applied")
            cs = self.ok_result("clock.step", {"advance_ms": 100}, "clock.step")
            self.check((cs or {}).get("applied") is True and float((cs or {}).get("time_ms", 0)) > t0,
                       "clock.step advanced virtual time")
            cset = self.ok_result("clock.set", {"time_ms": 2000}, "clock.set")
            self.check((cset or {}).get("applied") is True and float((cset or {}).get("time_ms", 0)) >= 2000,
                       "clock.set sought virtual time")
        an = self.ok_result("animation.state", {}, "animation.state")
        if an:
            self.check("active" in an and "entries" in an, "animation.state real host fields")
        ap = self.ok_result("animation.pause", {}, "animation.pause")
        self.check((ap or {}).get("paused") is True, "animation.pause applied")
        ar = self.ok_result("animation.resume", {}, "animation.resume")
        self.check((ar or {}).get("paused") is False, "animation.resume applied")
        seek = self.ok_result("animation.seek", {"time_ms": 2500}, "animation.seek")
        self.check((seek or {}).get("applied") is True, "animation.seek applied")
        step = self.ok_result("animation.step", {"advance_ms": 50}, "animation.step")
        self.check((step or {}).get("applied") is True, "animation.step applied")
        idle0 = self.wait_idle()
        self.check(idle0.get("result", {}).get("stable") is True, "wait.idle settled")

        # ---------- input / action / IME ----------
        nodes = self.tree_nodes()
        base_label = self.status_label()
        base_clicks = self.counter(base_label, "clicks")
        base_keys = self.counter(base_label, "keys")
        base_moves = self.counter(base_label, "moves")
        base_scrolls = self.counter(base_label, "scrolls")
        base_saved = self.counter(base_label, "saved")
        self.check(min(base_clicks, base_keys, base_moves, base_scrolls, base_saved) >= 0,
                   f"debug-status label readable: {base_label}")

        action_node = find_node(nodes, test_id="debug-action")
        if action_node:
            inv = self.ok_result("action.invoke", {"node_id": action_node["id"]}, "action.invoke debug-action")
            if inv:
                self.check(inv.get("queued") is True and inv.get("id") == action_node["id"],
                           "action.invoke queued for live node")
            self.wait_idle()
            self.frame_step()
            self.wait_idle()
            self.check(self.counter(self.status_label(), "saved") > base_saved,
                       f"action.invoke executed command in app: {self.status_label()}")

        if self.input_call("input.click", {"test_id": "debug-gesture"}, "input.click gesture"):
            self.check(self.counter(self.status_label(), "clicks") > base_clicks,
                       "input.click reached app hit-test/command path")
        if self.input_call("input.double_click", {"test_id": "debug-gesture"}, "input.double_click gesture"):
            pass
        if self.input_call("input.move", {"test_id": "debug-gesture"}, "input.move gesture"):
            self.check(self.counter(self.status_label(), "moves") > base_moves,
                       "input.move updated app state")
        before_label = self.status_label()
        if self.input_call("input.drag", {"test_id": "debug-gesture", "to_x": 200.0, "to_y": 200.0},
                           "input.drag gesture"):
            self.check(self.counter(self.status_label(), "moves") > self.counter(before_label, "moves"),
                       "input.drag produced move events")
        if self.input_call("input.scroll", {"test_id": "debug-gesture", "dy": 120}, "input.scroll gesture"):
            self.check(self.counter(self.status_label(), "scrolls") > base_scrolls,
                       "input.scroll updated app state")
        if self.input_call("input.press", {"test_id": "debug-gesture"}, "input.press gesture"):
            self.input_call("input.release", {"test_id": "debug-gesture"}, "input.release gesture")

        txt = self.input_call("input.text", {"test_id": "debug-entry", "text": "hello"}, "input.text entry")
        if txt:
            self.wait_idle()
            self.frame_step()
            self.wait_idle()
            entry_after = find_node(self.tree_nodes(), test_id="debug-entry")
            self.check(entry_after is not None and "hello" in (entry_after.get("value") or ""),
                       f"input.text changed entry value: {(entry_after or {}).get('value')!r}")
            self.check("hello" in self.status_label(), "input.text updated app-owned state")
            st_res = self.call("input.status", {"seq": txt.get("seq")})
            self.check(st_res.get("result", {}).get("completed") is True,
                       "input.status confirms completed sequence")
            # key + IME while edit model active
            if self.input_call("input.key", {"code": "Backspace", "action": "tap"}, "input.key Backspace"):
                self.check(self.counter(self.status_label(), "keys") > base_keys,
                           "input.key reached app")
            ime_commit = self.input_call("input.ime", {"action": "commit", "text": "Z"}, "input.ime commit")
            if ime_commit:
                self.wait_idle()
                self.frame_step()
                self.wait_idle()
                entry_after = find_node(self.tree_nodes(), test_id="debug-entry")
                self.check("Z" in (entry_after or {}).get("value", ""),
                           "input.ime commit edited live edit model")
            self.input_call("input.ime", {"action": "preedit", "text": "ka", "caret": 2}, "input.ime preedit")
            self.input_call("input.ime", {"action": "cancel"}, "input.ime cancel")
            ime_focus = self.call("input.ime", {"action": "focus"})
            self.check("error" not in ime_focus or
                       ime_focus.get("error", {}).get("code") == -32004,
                       "input.ime focus returns applied or typed Unsupported")

        touch = self.call("input.touch", {"x": 8, "y": 8})
        self.check(touch.get("error", {}).get("code") == -32004 and
                   touch.get("error", {}).get("data", {}).get("ui_code") == "Unsupported",
                   "input.touch typed Unsupported")
        stale = self.call("input.click", {"node_id": "n999999:1"})
        self.check(stale.get("error", {}).get("code") == -32002, "input.click stale node NotFound")

        # ---------- screenshots / overlay / highlight ----------
        cp = self.ok_result("clock.pause", {}, "clock.pause before deterministic screenshots")
        self.wait_idle()
        self.frame_step()
        self.wait_idle()
        shot_a = self.screenshot({})
        if shot_a:
            png = base64.b64decode(shot_a["png_base64"], validate=True)
            w, h, rgba = decode_png_rgba(png)
            self.check(w == int(shot_a.get("width", -1)) and h == int(shot_a.get("height", -1)),
                       "screenshot PNG dimensions match result")
            self.check(fnv1a64(rgba) == shot_a.get("hash"), "screenshot FNV hash matches decoded RGBA")
            self.check(int(shot_a.get("png_bytes", -1)) == len(png), "screenshot png_bytes matches")
            colors = set(rgba[i:i + 4] for i in range(0, len(rgba), 4000))
            self.check(len(colors) > 2, f"screenshot has real non-uniform UI pixels ({len(colors)} sampled colors)")
            if self.artifact_dir:
                os.makedirs(self.artifact_dir, exist_ok=True)
                open(os.path.join(self.artifact_dir, "win32-primary.png"), "wb").write(png)

        btn = find_node(self.tree_nodes(), test_id="debug-action")
        if btn and shot_a:
            db = btn.get("device_bounds") or {}
            region = [int(float(db.get("x", 0))), int(float(db.get("y", 0))),
                      max(1, int(float(db.get("w", 0)))), max(1, int(float(db.get("h", 0))))]
            rshot = self.screenshot({"region": region})
            if rshot:
                rw, rh, rrgba = decode_png_rgba(base64.b64decode(rshot["png_base64"]))
                self.check(rw == region[2] and rh == region[3], "screenshot region dims clipped exact")
                self.check(fnv1a64(rrgba) == rshot.get("hash"), "region screenshot hash verified")
            s2 = self.screenshot({"region": region, "scale": 2})
            if s2:
                w2, h2, rgba2 = decode_png_rgba(base64.b64decode(s2["png_base64"]))
                self.check(w2 == region[2] * 2 and h2 == region[3] * 2,
                           "screenshot region scale=2 doubles dimensions")
                self.check(fnv1a64(rgba2) == s2.get("hash"), "scale=2 region screenshot hash verified")

            # overlay.set only changes screenshot copy
            ovg = self.ok_result("overlay.get", {}, "overlay.get initially empty")
            self.check((ovg or {}).get("mask") == 0, "overlay mask initially 0")
            ov = self.ok_result("overlay.set", {"kind": "boxes", "enabled": True}, "overlay.set boxes")
            self.check((ov or {}).get("layers", {}).get("boxes") is True, "overlay boxes enabled")
            ovshot = self.screenshot({"include_overlay": True})
            if ovshot:
                self.check(ovshot.get("hash") != shot_a.get("hash"), "overlay screenshot differs from live frame")
                ow, oh, orgba = decode_png_rgba(base64.b64decode(ovshot["png_base64"]))
                _, _, base_rgba = decode_png_rgba(base64.b64decode(shot_a["png_base64"]))
                changed = sum(1 for i in range(0, len(orgba), 4) if orgba[i:i + 4] != base_rgba[i:i + 4])
                self.check(changed > 0, f"overlay changed {changed} real pixels on screenshot copy")
            self.ok_result("overlay.set", {"kind": "boxes", "enabled": False}, "overlay.set boxes off")
            rest = self.screenshot({})
            if rest:
                self.check(rest.get("hash") == shot_a.get("hash"),
                           "overlay off restores exact baseline screenshot hash")

            # node.highlight real live overlay
            hresp = self.call("node.highlight",
                              {"node_id": btn["id"], "duration_ms": 5000, "color": "#ff0000", "layer": "both"})
            hl = hresp.get("result", {})
            if self.check("error" not in hresp and hl.get("status") == "applied" and hl.get("active") is True,
                          f"node.highlight applied on live Win32 frame: {hresp.get('error')}"):
                self.wait_idle()
                hlshot = self.screenshot({})
                if hlshot and shot_a:
                    self.check(hlshot.get("hash") != shot_a.get("hash"),
                               "node.highlight changed real presented frame pixels")
                    hw, hh, hr = decode_png_rgba(base64.b64decode(hlshot["png_base64"]))
                    _, _, br = decode_png_rgba(base64.b64decode(shot_a["png_base64"]))
                    changed = [i for i in range(0, len(hr), 4) if hr[i:i + 4] != br[i:i + 4]]
                    db = hl.get("device_bounds") or {}
                    x0 = int(float(db.get("x", 0))) - 6
                    y0 = int(float(db.get("y", 0))) - 6
                    x1 = int(float(db.get("x", 0)) + float(db.get("w", 0))) + 6
                    y1 = int(float(db.get("y", 0)) + float(db.get("h", 0))) + 6
                    inside = 0
                    for i in changed:
                        p = i // 4
                        x = p % hw
                        y = p // hw
                        if x0 <= x <= x1 and y0 <= y <= y1:
                            inside += 1
                    self.check(len(changed) > 0 and inside == len(changed),
                               f"node.highlight changed only inside node bounds ({inside}/{len(changed)})")
                hclear = self.call("node.highlight", {"clear": True})
                self.check(hclear.get("result", {}).get("status") == "cleared",
                           "node.highlight clear status cleared")
                self.wait_idle()
                self.frame_step()
                self.wait_idle()
                cshot = self.screenshot({})
                if cshot:
                    self.check(cshot.get("hash") == shot_a.get("hash"),
                               "node.highlight clear restores exact baseline frame hash")

        # ---------- state.snapshot / restore + host UI commands ----------
        theme_res = self.ok_result("theme.set", {"mode": "dark"}, "theme.set dark")
        density_res = self.ok_result("density.set", {"density": "compact"}, "density.set compact")
        scale_res = self.ok_result("scale.set", {"scale": 1.25}, "scale.set 1.25")
        self.wait_idle()
        self.frame_step()
        self.wait_idle()
        snap1 = self.snapshot_state()
        if snap1:
            st1 = snap1.get("state", {})
            self.check(snap1.get("version") == 1 and isinstance(snap1.get("hash"), int),
                       "state.snapshot version/hash")
            self.check(st1.get("theme") == "dark" and st1.get("density") == "compact" and
                       abs(float(st1.get("text_scale", 0)) - 1.25) < 1e-4,
                       "state.snapshot reflects host theme/density/text_scale setters")
            self.check(len(st1.get("windows", [])) == 2, "state.snapshot includes both windows")
            texts = st1.get("texts") or []
            self.check(len(texts) == 1 and "sample value" in (texts[0].get("value") or ""),
                       f"state.snapshot captures active edit buffer: {texts}")
            app_state = st1.get("app") or {}
            self.check(st1.get("app_implemented") is True and
                       int(app_state.get("clicks", 0)) >= 1 and
                       "sample value" in app_state.get("text", ""),
                       f"state.snapshot real app hook payload: {app_state}")
            # mutate host + app state then restore the captured snapshot
            self.call("theme.set", {"mode": "light"})
            self.call("density.set", {"density": "comfortable"})
            self.call("scale.set", {"scale": 1.0})
            self.input_call("input.click", {"test_id": "debug-gesture"}, "input.click before restore")
            self.call("action.invoke", {"node_id": btn["id"]} if btn else {"node_id": "n1:1"})
            self.wait_idle()
            restore = self.ok_result("state.restore", {"version": 1, "state": st1}, "state.restore")
            if restore is not None:
                self.wait_idle()
                self.frame_step()
                self.wait_idle()
                snap2 = self.snapshot_state()
                if snap2:
                    st2 = snap2.get("state", {})
                    for key in ("theme", "density", "text_scale", "reduced_motion",
                                "windows", "scroll", "texts", "app"):
                        self.check(st1.get(key) == st2.get(key),
                                   f"state.restore roundtrip {key}")
            # Host-owned scroll restore applies to the live layout/semantics.
            scroll_node = find_node(self.tree_nodes(), test_id="debug-scroll")
            if scroll_node:
                k = scroll_node.get("key", {})
                mutated = json.loads(json.dumps(st1))
                mutated["scroll"] = [{
                    "key": {"hash": int(k.get("hash", 0)), "tag": int(k.get("tag", 0)),
                            "id": int(k.get("id", 0)), "test_id": "debug-scroll"},
                    "x": 0.0, "y": 40.0
                }]
                sr = self.call("state.restore", {"version": 1, "state": mutated})
                if self.check("error" not in sr, f"state.restore scroll applied: {sr.get('error')}"):
                    self.wait_idle()
                    self.frame_step()
                    self.wait_idle()
                    ss = self.snapshot_state()
                    scrolls = ((ss or {}).get("state") or {}).get("scroll", [])
                    self.check(bool(scrolls) and abs(float(scrolls[0].get("y", -1)) - 40.0) < 1e-3,
                               f"state.restore applied scroll y=40: {scrolls}")
                # Put the original state back before the stale-key checks.
                self.call("state.restore", {"version": 1, "state": st1})
                self.wait_idle()
                self.frame_step()
                self.wait_idle()
            bad = json.loads(json.dumps(st1))
            bad["focus"] = {"hash": 1, "tag": 1, "id": 1, "test_id": ""}
            bad_resp = self.call("state.restore", {"version": 1, "state": bad})
            self.check(bad_resp.get("error", {}).get("code") == -32002,
                       "stale focus restore typed NotFound (-32002)")
            ver_resp = self.call("state.restore", {"version": 99, "state": st1})
            self.check(ver_resp.get("error", {}).get("code") == -32602,
                       "bad state version typed InvalidArgument (-32602)")

        # restore deterministic light state baseline for later pixel checks
        self.call("theme.set", {"mode": "light"})
        self.call("density.set", {"density": "comfortable"})
        self.call("scale.set", {"scale": 1.0})
        self.wait_idle()
        self.frame_step()
        self.wait_idle()

        # ---------- capture confinement + real capture files ----------
        trav = self.call("capture.start", {"path": "../escape"})
        self.check(trav.get("error", {}).get("code") in (-32001, -32602),
                   "capture.start traversal rejected")
        outside = self.call("capture.start", {"path": "C:/Windows/Temp/chem-ui-outside"})
        self.check(outside.get("error", {}).get("code") in (-32001, -32602),
                   "capture.start absolute outside root rejected")
        missing = self.call("capture.start", {})
        self.check(missing.get("error", {}).get("code") == -32602,
                   "capture.start without path -32602")
        # planted Windows directory junction + regular file must be rejected
        outside_dir = os.path.join(self.base, "outside-target")
        os.makedirs(outside_dir, exist_ok=True)
        junction = os.path.join(self.capture_root, "junction")
        if not os.path.exists(junction):
            subprocess.run(["cmd", "/c", "mklink", "/J", junction, outside_dir],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if os.path.exists(junction):
            jresp = self.call("capture.start", {"path": "junction"})
            self.check(jresp.get("error", {}).get("code") in (-32001, -32602),
                       "capture.start rejects Windows junction (reparse point) component")
        reg = os.path.join(self.capture_root, "regular-file")
        open(reg, "w", encoding="utf-8").write("not a directory")
        rresp = self.call("capture.start", {"path": "regular-file"})
        self.check(rresp.get("error", {}).get("code") in (-32001, -32602),
                   "capture.start rejects regular file as destination dir")

        self.wait_idle()
        cap_dir = f"win-capture-ü-{self.proc.pid}"
        cap_start = self.ok_result("capture.start",
                                   {"path": cap_dir, "max_frames": 4, "include_input": True,
                                    "include_screenshots": True},
                                   "capture.start real capture")
        if cap_start:
            self.check(str(cap_start.get("capture_id", "")).startswith("cap-"),
                       "capture.start returned real id")
            self.check("ü" in str(cap_start.get("path", "")) and
                       os.path.normcase(os.path.realpath(str(cap_start.get("path", "")))).startswith(
                           os.path.normcase(os.path.realpath(self.capture_root))),
                       f"capture.start resolved non-ASCII root/subdir: {cap_start.get('path')!r}")
            busy = self.call("capture.start", {"path": cap_dir + "-busy", "max_frames": 2})
            self.check(busy.get("error", {}).get("code") == -32007, "second capture.start typed Busy")
            self.input_call("input.click", {"test_id": "debug-gesture"}, "input.click during capture")
            self.frame_step()
            self.wait_idle()
            self.frame_step()
            self.wait_idle()
            cap_stop = self.ok_result("capture.stop", {}, "capture.stop")
            if cap_stop:
                frames = int(cap_stop.get("frames", 0))
                inputs_n = int(cap_stop.get("inputs", 0))
                self.check(frames >= 1 and int(cap_stop.get("png_files", 0)) == frames,
                           f"capture wrote {frames} real frames/PNGs")
                self.check(inputs_n >= 1 and cap_stop.get("manifest") is True and
                           cap_stop.get("inputs_file") is True,
                           "capture wrote manifest/inputs with real input records")
                cap_path = cap_stop.get("path", "")
                self.check(cap_path != "" and os.path.isdir(cap_path),
                           f"capture directory exists: {cap_path}")
                self.check("ü" in cap_path and
                           os.path.isfile(os.path.join(cap_path, "manifest.json")) and
                           os.path.isfile(os.path.join(cap_path, "inputs.jsonl")),
                           "non-ASCII capture root wrote manifest.json + inputs.jsonl under temp")
                if cap_path and os.path.isdir(cap_path):
                    manifest_path = os.path.join(cap_path, "manifest.json")
                    try:
                        manifest = json.load(open(manifest_path, encoding="utf-8"))
                    except Exception as exc:
                        manifest = {}
                        self.failures.append(f"capture manifest unreadable: {exc}")
                    mframes = manifest.get("frames", [])
                    self.check(len(mframes) == frames, "capture manifest frame count matches")
                    all_hash_ok = True
                    for fr in mframes:
                        png_path = os.path.join(cap_path, fr.get("png", ""))
                        if not os.path.isfile(png_path):
                            all_hash_ok = False
                            continue
                        try:
                            cw, ch, crgba = decode_png_rgba(open(png_path, "rb").read())
                            if (cw, ch) != (int(fr.get("width", -1)), int(fr.get("height", -1))):
                                all_hash_ok = False
                            if fnv1a64(crgba) != fr.get("hash"):
                                all_hash_ok = False
                        except Exception:
                            all_hash_ok = False
                    self.check(all_hash_ok and len(mframes) > 0,
                               "capture frame PNGs decode with matching dimensions/hashes")
                    try:
                        recs = [json.loads(line) for line in
                                open(os.path.join(cap_path, "inputs.jsonl"), encoding="utf-8")
                                if line.strip()]
                    except Exception:
                        recs = []
                    self.check(len(recs) == inputs_n and
                               any(r.get("kind") in ("click", "press", "action") for r in recs),
                               f"capture inputs.jsonl records real input events ({len(recs)})")
                    if self.artifact_dir:
                        os.makedirs(self.artifact_dir, exist_ok=True)
                        # keep manifest + inputs summary as evidence
                        shutil.copyfile(manifest_path, os.path.join(self.artifact_dir, "capture-manifest.json"))

        # ---------- capture.replay on Win32 (retained action input) ----------
        self.wait_idle()
        self.frame_step()
        self.wait_idle()
        stable_node = find_node(self.tree_nodes(), test_id="debug-stable")
        self.check(stable_node is not None, "debug-stable node exists for capture.replay")
        if stable_node:
            # Focus the stable node first so action.invoke does not change the
            # snapshot's focus field, leaving only the action result frame.
            self.input_call("input.click", {"test_id": "debug-stable"},
                            "pre-capture focus click debug-stable")
            self.wait_idle()
            self.frame_step()
            self.wait_idle()
            stable_node = find_node(self.tree_nodes(), test_id="debug-stable")
        replay_state_before = self.snapshot_state()
        replay_start = self.ok_result(
            "capture.start",
            {"path": f"win-replay-ü-{self.proc.pid}", "max_frames": 8,
             "include_input": True, "include_screenshots": True},
            "capture.start replay capture")
        if replay_start and stable_node:
            inv_rep = self.call("action.invoke", {"node_id": stable_node["id"]})
            self.check("error" not in inv_rep and inv_rep.get("result", {}).get("queued") is True,
                       f"action.invoke debug-stable during capture: {inv_rep}")
            self.wait_idle()
            self.frame_step()
            self.wait_idle()
            replay_stop = self.ok_result("capture.stop", {}, "capture.stop replay capture")
            if replay_stop:
                rep_id = replay_stop.get("capture_id", "")
                rep_path = replay_stop.get("path", "")
                rep_frames = int(replay_stop.get("frames", 0))
                rep_inputs = int(replay_stop.get("inputs", 0))
                self.check(rep_frames >= 1 and rep_inputs >= 1 and
                           replay_stop.get("manifest") is True and replay_stop.get("inputs_file") is True,
                           f"replay capture wrote {rep_frames} frames and {rep_inputs} inputs")
                try:
                    rep_man = json.load(open(os.path.join(rep_path, "manifest.json"), encoding="utf-8"))
                except Exception as exc:
                    rep_man = {}
                    self.failures.append(f"replay capture manifest unreadable: {exc}")
                rep_mframes = rep_man.get("frames", [])
                rep_frame_hashes = {fr.get("hash") for fr in rep_mframes}
                rep_action_recs = [r for r in rep_man.get("inputs", []) if r.get("kind") == "action"]
                self.check(len(rep_action_recs) >= 1 and
                           all(r.get("test_id") == "debug-stable" for r in rep_action_recs) and
                           any(r.get("result_hash") and r.get("result_hash") in rep_frame_hashes
                               for r in rep_action_recs),
                           f"replay capture action records carry test_id/result_hash: {rep_action_recs}")
                state_after_capture = self.snapshot_state()
                if replay_state_before and state_after_capture:
                    self.check(replay_state_before.get("state") == state_after_capture.get("state"),
                               "stable action capture leaves state.snapshot unchanged")
                bad_rep = self.call("capture.replay", {"capture_id": "cap-not-retained"})
                self.check(bad_rep.get("error", {}).get("code") == -32002,
                           "capture.replay with unknown capture_id typed NotFound")
                self.wait_idle()
                rep_resp = self.ok_result("capture.replay", {}, "capture.replay")
                if rep_resp:
                    cases = rep_resp.get("cases") or []
                    exact_cases = [c for c in cases if c.get("status") == "exact"]
                    self.check(rep_resp.get("capture_id") == rep_id and
                               int(rep_resp.get("replayed", 0)) >= 1 and
                               int(rep_resp.get("exact", 0)) == int(rep_resp.get("replayed", -1)) and
                               int(rep_resp.get("mismatched", -1)) == 0 and
                               int(rep_resp.get("skipped", -1)) == 0 and
                               rep_resp.get("deterministic_subset") == rep_resp.get("exact") and
                               rep_resp.get("review") is False,
                               f"capture.replay exact deterministic frames: {rep_resp}")
                    self.check(len(exact_cases) >= 1 and all(
                        c.get("kind") == "action" and c.get("test_id") == "debug-stable" and
                        c.get("expected") == c.get("actual") and c.get("expected") in rep_frame_hashes
                        for c in exact_cases),
                        f"capture.replay case hashes match captured manifest: {exact_cases}")
                    self.check(int(rep_resp.get("frames", 0)) == rep_frames and
                               int(rep_resp.get("hashes", 0)) == rep_frames,
                               "capture.replay reports retained frame hashes")
                state_after_replay = self.snapshot_state()
                if replay_state_before and state_after_replay:
                    self.check(replay_state_before.get("state") == state_after_replay.get("state"),
                               "capture.replay stable action preserves state.snapshot")
                if self.artifact_dir and os.path.isfile(os.path.join(rep_path, "manifest.json")):
                    os.makedirs(self.artifact_dir, exist_ok=True)
                    shutil.copyfile(os.path.join(rep_path, "manifest.json"),
                                    os.path.join(self.artifact_dir, "capture-replay-manifest.json"))

        # ---------- real OS Win32 input messages recorded into capture ----------
        self.wait_idle()
        self.frame_step()
        self.wait_idle()
        if primary:
            self.call("window.focus", {"window": primary.get("id")})
            self.wait_idle()
            self.frame_step()
            self.wait_idle()
        primary_hwnd = find_window_hwnd(self.proc.pid, "Chemical Win32 Debug")
        self.check(primary_hwnd is not None and primary_hwnd != 0,
                   f"found real primary Win32 HWND for OS input injection: {primary_hwnd}")
        gesture = find_node(self.tree_nodes(), test_id="debug-gesture")
        if primary_hwnd and gesture:
            gb = gesture.get("bounds") or {}
            gx = int(float(gb.get("x", 0)) + float(gb.get("w", 0)) / 2.0)
            gy = int(float(gb.get("y", 0)) + float(gb.get("h", 0)) / 2.0)
            base_label = self.status_label()
            base_moves = self.counter(base_label, "moves")
            base_clicks = self.counter(base_label, "clicks")
            base_keys = self.counter(base_label, "keys")
            os_cap_start = self.ok_result(
                "capture.start",
                {"path": f"win-os-input-ü-{self.proc.pid}", "max_frames": 8,
                 "include_input": True, "include_screenshots": True},
                "capture.start OS input capture")
            if os_cap_start:
                lp = makelparam(gx, gy)
                # The probe process can be DPI-unaware while the app is
                # per-monitor aware; without this, Windows virtualizes posted
                # mouse coordinates by the system DPI scale.
                old_dpi_ctx = set_thread_dpi_awareness(-4)
                try:
                    posted = [
                        post_message(primary_hwnd, 0x0200, 0, lp),        # WM_MOUSEMOVE
                        post_message(primary_hwnd, 0x0201, 1, lp),        # WM_LBUTTONDOWN
                        post_message(primary_hwnd, 0x0202, 0, lp),        # WM_LBUTTONUP
                        post_message(primary_hwnd, 0x0100, 0x41, 0),      # WM_KEYDOWN VK_A
                        post_message(primary_hwnd, 0x0102, ord("a"), 0),  # WM_CHAR 'a'
                        post_message(primary_hwnd, 0x0101, 0x41, 0),      # WM_KEYUP VK_A
                    ]
                finally:
                    restore_thread_dpi_awareness(old_dpi_ctx)
                self.check(all(posted), "PostMessageW delivered OS mouse/key messages to HWND")
                time.sleep(0.25)
                self.frame_step()
                self.wait_idle()
                self.frame_step()
                self.wait_idle()
                os_cap_stop = self.ok_result("capture.stop", {}, "capture.stop OS input capture")
                if os_cap_stop:
                    oframes = int(os_cap_stop.get("frames", 0))
                    oinputs = int(os_cap_stop.get("inputs", 0))
                    self.check(oframes >= 1 and int(os_cap_stop.get("png_files", 0)) == oframes and
                               os_cap_stop.get("manifest") is True and os_cap_stop.get("inputs_file") is True,
                               f"OS input capture wrote {oframes} frames/PNGs + manifest")
                    self.check(oinputs >= 6 and int(os_cap_stop.get("input_dropped", -1)) == 0 and
                               int(os_cap_stop.get("dropped", -1)) == 0,
                               f"OS input capture recorded {oinputs} inputs without drops")
                    opath = os_cap_stop.get("path", "")
                    try:
                        oman = json.load(open(os.path.join(opath, "manifest.json"), encoding="utf-8"))
                    except Exception as exc:
                        oman = {}
                        self.failures.append(f"OS capture manifest unreadable: {exc}")
                    omf = oman.get("frames", [])
                    oframe_hashes = {fr.get("hash") for fr in omf}
                    orecs = oman.get("inputs", [])
                    okinds = {r.get("kind") for r in orecs}
                    self.check({"move", "press", "release", "key_down", "text", "key_up"}.issubset(okinds),
                               f"OS-message-derived capture inputs include mouse/key/text kinds: {sorted(okinds)}")
                    press_recs = [r for r in orecs if r.get("kind") == "press"]
                    release_recs = [r for r in orecs if r.get("kind") == "release"]
                    # window::MOUSE_LEFT is 0 (the window library's event
                    # convention), so real WM_LBUTTON* records carry button 0.
                    self.check(bool(press_recs) and bool(release_recs) and all(
                        int(round(float(r.get("x", -1)))) == gx and
                        int(round(float(r.get("y", -1)))) == gy and
                        int(r.get("button", -1)) == 0 for r in press_recs + release_recs),
                        f"OS mouse press/release kept HWND coordinates ({gx},{gy})/button=0: {press_recs + release_recs}")
                    text_recs = [r for r in orecs if r.get("kind") == "text"]
                    self.check(any(r.get("text") == "a" for r in text_recs),
                               f"OS WM_CHAR produced text capture record: {text_recs}")
                    key_recs = [r for r in orecs if r.get("kind") == "key_down"]
                    self.check(bool(key_recs) and all(int(r.get("key_code", 0)) != 0 for r in key_recs),
                               f"OS WM_KEYDOWN mapped to real key code: {key_recs}")
                    self.check(any(r.get("result_hash") and r.get("result_hash") in oframe_hashes
                                   for r in orecs),
                               "OS input records linked to a real captured result frame hash")
                    all_png_ok = True
                    for fr in omf:
                        pp = os.path.join(opath, fr.get("png", ""))
                        if not os.path.isfile(pp):
                            all_png_ok = False
                            continue
                        try:
                            cw, ch, crgba = decode_png_rgba(open(pp, "rb").read())
                            if (cw, ch) != (int(fr.get("width", -1)), int(fr.get("height", -1))) or \
                               fnv1a64(crgba) != fr.get("hash"):
                                all_png_ok = False
                        except Exception:
                            all_png_ok = False
                    self.check(all_png_ok and len(omf) == oframes,
                               "OS capture frame PNGs decode with matching hashes")
                    after_label = self.status_label()
                    self.check(self.counter(after_label, "moves") > base_moves and
                               self.counter(after_label, "clicks") > base_clicks and
                               self.counter(after_label, "keys") > base_keys,
                               f"real OS messages reached app state: {after_label}")
                    if self.artifact_dir and os.path.isfile(os.path.join(opath, "inputs.jsonl")):
                        os.makedirs(self.artifact_dir, exist_ok=True)
                        shutil.copyfile(os.path.join(opath, "inputs.jsonl"),
                                        os.path.join(self.artifact_dir, "os-input-records.jsonl"))
        else:
            self.failures.append("OS input capture setup missing HWND or debug-gesture node")

        # window-targeted capture uses the extra window's real device allocation
        if extra_id and extra:
            ecap_start = self.ok_result("capture.start",
                                        {"path": f"win-capture-extra-{self.proc.pid}",
                                         "window": extra_id, "max_frames": 2,
                                         "include_input": True, "include_screenshots": True},
                                        "capture.start targeted extra")
            if ecap_start:
                self.check(ecap_start.get("window") == extra_id,
                           "capture.start echoes target extra window")
                self.input_call("input.click", {"test_id": "debug-action", "window": extra_id},
                                "targeted input during extra capture")
                self.frame_step()
                self.wait_idle()
                ecap_stop = self.ok_result("capture.stop", {}, "capture.stop targeted extra")
                if ecap_stop:
                    eframes = int(ecap_stop.get("frames", 0))
                    self.check(eframes >= 1 and ecap_stop.get("window") == extra_id,
                               f"targeted extra capture recorded {eframes} frames")
                    epath = ecap_stop.get("path", "")
                    try:
                        eman = json.load(open(os.path.join(epath, "manifest.json"), encoding="utf-8"))
                    except Exception:
                        eman = {}
                    mf = eman.get("frames", [])
                    self.check(len(mf) == eframes and all(
                        (int(fr.get("width", -1)), int(fr.get("height", -1))) ==
                        (int(extra["device"]["w"]), int(extra["device"]["h"])) for fr in mf),
                        "targeted extra capture frames use extra device size")
                    einp = eman.get("inputs", [])
                    self.check(any(int(r.get("window", -1)) == int(extra["index"]) for r in einp),
                               "targeted extra capture inputs record extra window index")

        # ---------- events / logs (frame first; error later) ----------
        logtail = self.ok_result("log.tail", {"limit": 50}, "log.tail")
        if logtail:
            self.check(logtail.get("count", 0) >= 1 and
                       any(r.get("code") == "frame.present" for r in logtail.get("records", [])),
                       "log.tail has real frame.present records")
            self.check(int(logtail.get("latest_seq", 0)) >= 1, "log.tail has latest_seq")
        # ---------- events: window kind filtering + real focus/open/close ----------
        sub_win = self.ok_result("events.subscribe", {"kinds": ["window"]}, "events.subscribe window events")
        if sub_win:
            self.check(sub_win.get("subscribed") is True and sub_win.get("kinds") == ["window"],
                       "events.subscribe window kind filtering selected")
            primary_id = primary.get("id") if primary else None
            cur_wl = self.call("window.list", {}).get("result") or {}
            focused_now = cur_wl.get("focused")
            if extra_id and primary_id:
                target_a = primary_id if focused_now == extra_id else extra_id
                target_b = extra_id if target_a == primary_id else primary_id
                fa = self.call("window.focus", {"window": target_a})
                self.check("error" not in fa and fa.get("result", {}).get("applied") is True,
                           f"window.focus {target_a} applied for event test")
                try:
                    fev = self.rpc.wait_notification(
                        "window", 4.0,
                        lambda p, ta=target_a: p.get("code") == "window.focus" and p.get("message") == ta)
                    self.check(fev.get("code") == "window.focus" and fev.get("message") == target_a,
                               f"events.event window.focus delivered for {target_a}: {fev}")
                except Exception as exc:
                    self.failures.append(f"window.focus notification missing for {target_a}: {exc}")
                fb = self.call("window.focus", {"window": target_b})
                self.check("error" not in fb and fb.get("result", {}).get("applied") is True,
                           f"window.focus {target_b} applied for event test")
                try:
                    fev2 = self.rpc.wait_notification(
                        "window", 4.0,
                        lambda p, tb=target_b: p.get("code") == "window.focus" and p.get("message") == tb)
                    self.check(fev2.get("code") == "window.focus" and fev2.get("message") == target_b,
                               f"events.event window.focus delivered for {target_b}: {fev2}")
                except Exception as exc:
                    self.failures.append(f"window.focus notification missing for {target_b}: {exc}")
            # Filtering: frame.step publishes real frames, but only window is selected.
            self.wait_idle()
            self.frame_step()
            self.wait_idle()
            time.sleep(0.05)
            stray_frames = [n for n in self.rpc.notifications
                            if n.get("params", {}).get("kind") == "frame"]
            self.check(len(stray_frames) == 0,
                       "events.subscribe kinds=['window'] filters out frame notifications")
            # App-owned runtime extra window open/close/focus through real actions.
            open_node = find_node(self.tree_nodes(), test_id="debug-open")
            if self.check(open_node is not None, "debug-open node exists for runtime window.open"):
                inv_open = self.call("action.invoke", {"node_id": open_node["id"]})
                self.check("error" not in inv_open and inv_open.get("result", {}).get("queued") is True,
                           "action.invoke debug-open queues app extra-window creation")
                self.wait_idle()
                self.frame_step()
                self.wait_idle()
                try:
                    oev = self.rpc.wait_notification(
                        "window", 4.0,
                        lambda p: p.get("code") == "window.open" and p.get("message") == "Debug Extra Two")
                    self.check(oev.get("code") == "window.open" and oev.get("message") == "Debug Extra Two",
                               f"events.event window.open delivered for app-created extra: {oev}")
                except Exception as exc:
                    self.failures.append(f"window.open notification missing: {exc}")
                wl3 = self.call("window.list", {}).get("result") or {}
                win3 = next((w for w in wl3.get("windows", []) if w.get("title") == "Debug Extra Two"), None)
                self.check(win3 is not None and bool(WINDOW_ID.match(str((win3 or {}).get("id", "")))),
                           f"window.list includes runtime app-created extra: {win3}")
                if win3:
                    new_extra_id = win3.get("id")
                    # Showing the new window may focus it automatically. Move
                    # focus back to primary first so the explicit window.focus
                    # RPC below is a real transition; discard the creation-time
                    # focus event so it cannot satisfy the check in its place.
                    wl3b = self.call("window.list", {}).get("result") or {}
                    if primary_id and wl3b.get("focused") != primary_id:
                        fp = self.call("window.focus", {"window": primary_id})
                        if "error" not in fp:
                            try:
                                self.rpc.wait_notification(
                                    "window", 4.0,
                                    lambda p, pi=primary_id: p.get("code") == "window.focus" and p.get("message") == pi)
                            except Exception as exc:
                                self.failures.append(
                                    f"primary refocus notification missing before app-created extra focus: {exc}")
                        self.rpc.notifications = [
                            n for n in self.rpc.notifications
                            if not (n.get("method") == "events.event" and
                                    n.get("params", {}).get("kind") == "window" and
                                    n.get("params", {}).get("code") == "window.focus" and
                                    n.get("params", {}).get("message") == new_extra_id)]
                    fn = self.call("window.focus", {"window": new_extra_id})
                    self.check("error" not in fn and fn.get("result", {}).get("applied") is True,
                               "window.focus app-created extra applied")
                    try:
                        nfev = self.rpc.wait_notification(
                            "window", 4.0,
                            lambda p, ne=new_extra_id: p.get("code") == "window.focus" and p.get("message") == ne)
                        self.check(nfev.get("code") == "window.focus" and nfev.get("message") == new_extra_id,
                                   f"events.event window.focus delivered for app-created extra: {nfev}")
                    except Exception as exc:
                        self.failures.append(f"app-created extra focus notification missing: {exc}")
                    cnew = self.call("window.close", {"window": new_extra_id})
                    self.check("error" not in cnew and cnew.get("result", {}).get("closed") is True,
                               "window.close closed app-created extra")
                    try:
                        cev = self.rpc.wait_notification(
                            "window", 4.0, lambda p: p.get("code") == "window.close")
                        self.check(cev.get("code") == "window.close",
                                   f"events.event window.close delivered for app-created extra: {cev}")
                    except Exception as exc:
                        self.failures.append(f"app-created extra close notification missing: {exc}")
                    self.wait_idle()
                    self.frame_step()
                    self.wait_idle()
                    wl_after_new = self.call("window.list", {}).get("result") or {}
                    self.check(len(wl_after_new.get("windows", [])) == 2,
                               "window.list after closing app-created extra shows 2 windows")
        if extra_id:
            wclose = self.ok_result("window.close", {"window": extra_id}, "window.close extra")
            if wclose:
                self.check(wclose.get("closed") is True, "window.close closed extra window")
                if sub_win:
                    try:
                        wcev = self.rpc.wait_notification(
                            "window", 4.0, lambda p: p.get("code") == "window.close")
                        self.check(wcev.get("code") == "window.close",
                                   f"events.event window.close delivered for initial extra: {wcev}")
                    except Exception as exc:
                        self.failures.append(f"initial extra close notification missing: {exc}")
                self.wait_idle()
                self.frame_step()
                self.wait_idle()
                wl2 = self.call("window.list", {}).get("result") or {}
                self.check(len(wl2.get("windows", [])) == 1, "window.list after close shows primary only")
                stale_w = self.call("window.close", {"window": extra_id})
                self.check(stale_w.get("error", {}).get("code") == -32002,
                           f"closed extra window.close typed NotFound (-32002): {stale_w}")
        if sub_win:
            wunsub = self.ok_result("events.unsubscribe", {}, "events.unsubscribe window")
            if wunsub:
                self.check(wunsub.get("subscribed") is False and
                           wunsub.get("was_subscribed") is True and
                           int(wunsub.get("delivered", 0)) >= 3,
                           f"window subscription delivered and unsubscribed: {wunsub}")

        # frame/error subscription for the remaining socket notification checks
        sub = self.ok_result("events.subscribe", {"kinds": ["frame", "error"]}, "events.subscribe")
        if sub:
            self.check(sub.get("subscribed") is True and sub.get("kinds") == ["frame", "error"],
                       "events.subscribe subscribed")
            self.wait_idle()
            self.frame_step()
            try:
                fev = self.rpc.wait_notification("frame", 4.0)
                self.check(isinstance(fev.get("frame"), int) and "damaged_pixels" in fev,
                           "events.event frame delivered over real socket")
            except Exception as exc:
                self.failures.append(f"frame notification missing: {exc}")

        # ---------- inspector live overlay (F12 / pick / Escape) ----------
        if self.call("inspector.get").get("result", {}).get("enabled") is False:
            self.frame_step()
            self.wait_idle()
            pre = self.screenshot({})
            f12 = self.input_call("input.key", {"code": "F12"}, "input.key F12")
            if f12 is not None:
                ig = self.call("inspector.get").get("result", {})
                self.check(ig.get("enabled") is True, "F12 enabled live inspector")
                self.frame_step()
                self.wait_idle()
                onshot = self.screenshot({})
                if onshot and pre:
                    self.check(onshot.get("hash") != pre.get("hash"),
                               "live inspector changed real frame pixels")
                pick_node = find_node(self.tree_nodes(), test_id="debug-entry")
                if pick_node:
                    pb = pick_node.get("bounds", {})
                    # Pick in the field's right-side padding, clear of the
                    # child Text node whose width follows the edited value.
                    cx = float(pb.get("x", 0)) + float(pb.get("w", 0)) * 0.85
                    cy = float(pb.get("y", 0)) + float(pb.get("h", 0)) / 2.0
                    self.input_call("input.click", {"x": cx, "y": cy}, "inspector pick click")
                    igsel = self.call("inspector.get").get("result", {})
                    sel = igsel.get("selected") or {}
                    self.check(sel.get("test_id") == "debug-entry" and bool(igsel.get("key")),
                               f"live inspector pointer pick selected debug-entry: {sel.get('test_id')}")
                esc = self.input_call("input.key", {"code": "Escape"}, "input.key Escape")
                if esc is not None:
                    ig2 = self.call("inspector.get").get("result", {})
                    self.check(ig2.get("enabled") is False, "Escape closed live inspector")
                    self.frame_step()
                    self.wait_idle()
                    offshot = self.screenshot({})
                    if offshot and pre:
                        self.check(offshot.get("hash") == pre.get("hash"),
                                   "inspector off restored baseline frame hash")

        # ---------- real host error event + log (after window/inspector tests) ----------
        err_btn = find_node(self.tree_nodes(), test_id="debug-error")
        if err_btn:
            inv = self.call("action.invoke", {"node_id": err_btn["id"]})
            if "error" not in inv:
                try:
                    eev = self.rpc.wait_notification("error", 4.0)
                    self.check(eev.get("code") == "PermissionDenied" and
                               "deliberate debug error" in str(eev.get("message", "")),
                               "real host UiError delivered as error event")
                except Exception as exc:
                    self.failures.append(f"error notification missing: {exc}")
            self.wait_idle()
            lt = self.call("log.tail", {"limit": 50}).get("result") or {}
            self.check(any(r.get("code") == "PermissionDenied" for r in lt.get("records", [])),
                       "log.tail records real PermissionDenied host error")
        unsub = self.ok_result("events.unsubscribe", {}, "events.unsubscribe")
        if unsub:
            self.check(unsub.get("subscribed") is False, "events.unsubscribe opt-out")

        # ---------- port exclusivity (Windows SO_EXCLUSIVEADDRUSE) ----------
        lad2 = os.path.join(self.base, "lad2")
        env2 = os.environ.copy()
        env2["LOCALAPPDATA"] = lad2
        env2["CHEMICAL_UI_DEBUG_TOKEN"] = "second-token"
        env2["CHEMICAL_UI_QUIT_AFTER_MS"] = "1200"
        proc2 = subprocess.Popen([self.exe, f"--ui-debug-port={self.port}"], env=env2,
                                 stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        disc2 = os.path.join(lad2, f"chemical-ui-{proc2.pid}.json")
        time.sleep(0.8)
        self.check(not os.path.exists(disc2),
                   "second process cannot bind the owned debug port (no discovery file)")
        try:
            proc2.wait(timeout=6)
        except Exception:
            proc2.kill()
            proc2.wait(timeout=3)
        self.check(proc2.returncode == 0 and not os.path.exists(disc2),
                   "second process still exits cleanly without a fake debug server")

        # ---------- shutdown + discovery cleanup ----------
        shutdown = self.ok_result("shutdown", {}, "shutdown")
        if self.sock:
            try:
                self.sock.close()
            except Exception:
                pass
            self.sock = None
        deadline = time.monotonic() + 8.0
        exited = False
        while time.monotonic() < deadline:
            if self.proc.poll() is not None:
                exited = True
                break
            time.sleep(0.05)
        if not exited:
            self.failures.append("app did not exit after shutdown")
            self.proc.kill()
            self.proc.wait(timeout=3)
        self.check(exited and self.proc.returncode == 0, "clean process exit 0 after shutdown")
        self.check(not os.path.exists(self.disc), "discovery file removed on clean exit")
        if self.artifact_dir and exited:
            try:
                os.makedirs(self.artifact_dir, exist_ok=True)
                open(os.path.join(self.artifact_dir, "discovery.json"), "w", encoding="utf-8", newline="\n").write(
                    json.dumps({k: v for k, v in self.info.items() if k != "token"}, indent=2) +
                    "\n{\"token\":\"<redacted>\",\"discovery_removed\":true}\n")
            except Exception:
                pass
        return self.finish()

    def finish(self):
        if self.proc and self.proc.poll() is None:
            self.proc.terminate()
            try:
                self.proc.wait(timeout=3)
            except Exception:
                self.proc.kill()
        if self.failures:
            print(f"\nWINDOWS DEBUG PROBE FAIL ({len(self.failures)} failures, {self.checks} checks)")
            for f in self.failures:
                print("  - " + f)
            print(f"base kept for diagnosis: {self.base}")
            return 1
        print(f"\nWINDOWS DEBUG PROBE PASS ({self.checks} checks)")
        shutil.rmtree(self.base, ignore_errors=True)
        return 0


def run_fallback(exe, artifact_dir):
    """Verify %TEMP% fallback discovery when LOCALAPPDATA is unset."""
    print("\n== fallback discovery (%TEMP%, LOCALAPPDATA unset) ==")
    base = tempfile.mkdtemp(prefix="chem-win-ui-debug-tmp-")
    temp_dir = os.path.join(base, "tmp")
    os.makedirs(temp_dir, exist_ok=True)
    env = os.environ.copy()
    env.pop("LOCALAPPDATA", None)
    env["TEMP"] = temp_dir
    env["TMP"] = temp_dir
    env["CHEMICAL_UI_DEBUG_TOKEN"] = "fallback-token-xyz"
    env["CHEMICAL_UI_QUIT_AFTER_MS"] = "20000"
    port = free_port()
    proc = subprocess.Popen([exe, f"--ui-debug-port={port}"], env=env,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    disc = os.path.join(temp_dir, f"chemical-ui-{proc.pid}.json")
    deadline = time.monotonic() + 15
    while time.monotonic() < deadline and not os.path.exists(disc):
        if proc.poll() is not None:
            break
        time.sleep(0.05)
    ok = True
    if not os.path.exists(disc):
        print(f"  FAIL: fallback discovery missing: {disc}")
        ok = False
    else:
        info = None
        rd = time.monotonic() + 3
        while time.monotonic() < rd and info is None:
            try:
                raw = open(disc, encoding="utf-8").read()
                if raw.strip():
                    info = json.loads(raw)
            except (PermissionError, json.JSONDecodeError, OSError):
                time.sleep(0.02)
        if info is None:
            print("  FAIL: fallback discovery unreadable")
            ok = False
            info = {}
        ok = info.get("pid") == proc.pid and info.get("token") == "fallback-token-xyz" and info.get("port") == port
        print(f"  {'ok' if ok else 'FAIL'}: fallback discovery at %TEMP% schema/pid/port/token")
        try:
            sock = socket.create_connection(("127.0.0.1", port), timeout=10)
            rpc = Rpc(sock)
            hello = None
            for _ in range(100):
                _, r = rpc.call("hello", {}, info["token"])
                if "result" in r:
                    hello = r["result"]
                    break
                time.sleep(0.05)
            hok = hello is not None and hello.get("backend") == "win32"
            ok = ok and hok
            print(f"  {'ok' if hok else 'FAIL'}: fallback hello over real TCP backend=win32")
            _, r = rpc.call("shutdown", {}, info["token"])
            sok = "result" in r
            ok = ok and sok
            print(f"  {'ok' if sok else 'FAIL'}: fallback shutdown")
            sock.close()
        except Exception as exc:
            print(f"  FAIL: fallback rpc error: {exc}")
            ok = False
    deadline = time.monotonic() + 8
    while time.monotonic() < deadline and proc.poll() is None:
        time.sleep(0.05)
    if proc.poll() is None:
        proc.kill()
    rok = proc.returncode == 0 and not os.path.exists(disc)
    ok = ok and rok
    print(f"  {'ok' if rok else 'FAIL'}: fallback clean exit + discovery removed")
    if ok:
        shutil.rmtree(base, ignore_errors=True)
        print("WINDOWS DEBUG FALLBACK PASS")
        return 0
    print(f"WINDOWS DEBUG FALLBACK FAIL (base kept: {base})")
    return 1


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--exe", required=True)
    ap.add_argument("--artifact-dir", default="")
    args = ap.parse_args()
    probe = Probe(args.exe, args.artifact_dir or None)
    try:
        rc = probe.run()
    except Exception as exc:
        import traceback
        traceback.print_exc()
        probe.failures.append(f"probe exception: {exc}")
        rc = probe.finish()
    frc = run_fallback(args.exe, args.artifact_dir or None)
    return 0 if rc == 0 and frc == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
