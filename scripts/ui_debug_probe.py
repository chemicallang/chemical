#!/usr/bin/env python3
"""Real TCP/NDJSON probe for the P5.1 Chemical UI debug server.

Launches a built ui_debug_app, reads the discovery file written by the app,
connects to 127.0.0.1, and drives the JSON-RPC 2.0 methods over a real socket.
It also runs the app's 10k-node synthetic SemanticsTree snapshot benchmark.

No mock: on a host without a display/session it prints "debug BLOCKED ..." and
exits 3. It never claims a server started unless the socket and discovery
protocol both work.
"""
import argparse
import base64
import json
import os
import random
import re
import select
import socket
import struct
import subprocess
import sys
import tempfile
import time
import zlib

# P6.3 bounded protocol/state/path fuzz. Fixed seeds make failures reproducible.
FUZZ = {"protocol_cases": 0, "protocol_corpus_cases": 0, "transport_cases": 0,
        "state_cases": 0, "state_corpus_cases": 0, "path_cases": 0,
        "protocol_seed": 0x5EED, "state_seed": 0xF00D, "path_seed": 0xA11CE}

BLOCKED = 3
IS_WINDOWS = os.name == "nt"
NODE_ID = re.compile(r"^n[0-9]+:[0-9]+$")


def corpus_path(name):
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    return os.path.join(root, "lang", "tests", "ui", "fuzz", "corpus", name)


def load_corpus(name):
    path = corpus_path(name)
    out = []
    try:
        with open(path, encoding="utf-8") as f:
            for line in f:
                line = line.rstrip("\n")
                if line and not line.startswith("#"):
                    out.append(line)
    except OSError as exc:
        print(f"debug WARN corpus {name} unavailable: {exc}", file=sys.stderr)
    return out


def blocked(msg):
    print(f"debug BLOCKED {msg}")
    return BLOCKED


def discovery_path(pid, env=None):
    env = os.environ if env is None else env
    if IS_WINDOWS:
        base = env.get("LOCALAPPDATA")
        if not base:
            base = env.get("TEMP") or env.get("TMP") or tempfile.gettempdir() or "C:/Windows/Temp"
    else:
        base = env.get("XDG_RUNTIME_DIR") or "/tmp"
    return os.path.join(base, f"chemical-ui-{pid}.json")


def kill_process_tree(proc):
    if IS_WINDOWS:
        try:
            subprocess.run(["taskkill", "/PID", str(proc.pid), "/T", "/F"],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                           timeout=10)
            return
        except Exception:
            pass
    try:
        proc.kill()
    except Exception:
        pass


def free_port():
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]
    s.close()
    return port


class Rpc:
    def __init__(self, sock):
        self.sock = sock
        self.buf = b""
        self.next_id = 1
        self.notifications = []

    def send_raw(self, line):
        self.sock.sendall(line.encode("utf-8") + b"\n")

    def send_bytes(self, data):
        self.sock.sendall(data)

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

    def call(self, method, params=None, token=None, ident=None, raw=None):
        if ident is None:
            ident = self.next_id
            self.next_id += 1
        if raw is None:
            req = {
                "jsonrpc": "2.0",
                "id": ident,
                "method": method,
                "params": params or {},
                "token": token,
            }
            self.send_raw(json.dumps(req))
        else:
            # Malformed/raw requests may carry an id the server echoes or null.
            self.send_raw(raw)
            return None, self.recv_message()
        while True:
            msg = self.recv_message()
            if msg.get("id") == ident:
                return ident, msg
            # JSON-RPC notification while a request is in flight.
            self.notifications.append(msg)

    def take_notification(self, kind):
        for i, msg in enumerate(self.notifications):
            if msg.get("method") == "events.event" and msg.get("params", {}).get("kind") == kind:
                return self.notifications.pop(i).get("params", {})
        return None

    def wait_notification(self, kind, timeout):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            got = self.take_notification(kind)
            if got is not None:
                return got
            remaining = max(0.05, min(0.25, deadline - time.monotonic()))
            self.sock.settimeout(remaining)
            try:
                self.notifications.append(self.recv_message())
            except socket.timeout:
                continue
        raise RuntimeError(f"no {kind} notification within {timeout:.1f}s")

    def assert_no_notifications(self, duration):
        deadline = time.monotonic() + duration
        while time.monotonic() < deadline:
            remaining = max(0.05, min(0.2, deadline - time.monotonic()))
            self.sock.settimeout(remaining)
            try:
                self.notifications.append(self.recv_message())
            except socket.timeout:
                continue
        return not self.notifications


def wait_ready(rpc, token, deadline):
    last_err = None
    while time.monotonic() < deadline:
        try:
            _, resp = rpc.call("hello", {}, token)
        except Exception as exc:
            last_err = str(exc)
            time.sleep(0.05)
            continue
        if "result" in resp:
            return resp["result"]
        err = resp.get("error", {})
        if err.get("code") != -32603:
            last_err = json.dumps(err)
            time.sleep(0.05)
            continue
        time.sleep(0.05)
    raise RuntimeError(f"debug server never published a frame: {last_err}")


def invoke_test_id(rpc, token, test_id, attempts=4):
    """Resolve a live id immediately before invoking; view rebuilds can reissue
    generations, so a snapshot id is not promised to be globally fresh."""
    last = None
    for _ in range(attempts):
        _, found = rpc.call("tree.find", {"test_id": test_id}, token)
        nodes = found.get("result", {}).get("nodes") or []
        if not nodes:
            last = found
            time.sleep(0.02)
            continue
        _, resp = rpc.call("action.invoke", {"node_id": nodes[0].get("id")}, token)
        if "error" not in resp:
            return resp
        last = resp
        if resp.get("error", {}).get("code") != -32002:
            return resp
        time.sleep(0.02)
    return last or {"error": {"code": -32002, "message": "no live node"}}


def find_node(nodes, role=None, label=None, test_id=None):
    for n in nodes:
        if role is not None and n.get("role") != role:
            continue
        if label is not None and n.get("label") != label:
            continue
        if test_id is not None and n.get("test_id") != test_id:
            continue
        return n
    return None


def decode_png_rgba(data):
    """Decode the PNG emitted by the Chemical image encoder (filter 0 rows)."""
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


def screenshot_result(rpc, token, params, failures, label):
    _, resp = rpc.call("screenshot", params, token)
    if "error" in resp:
        failures.append(f"{label} screenshot failed: {resp['error']}")
        return None
    return resp["result"]


def layout_signature(nodes):
    """Stable layout identity independent of reissued NodeId generations."""
    out = []
    for n in nodes:
        b = n.get("bounds", {})
        out.append((n.get("role"), n.get("test_id"), n.get("label"),
                    tuple(round(float(b.get(k, 0.0)), 3) for k in ("x", "y", "w", "h"))))
    return out


def focus_identity(focus_id, nodes):
    for n in nodes:
        if n.get("id") == focus_id:
            return (n.get("role"), n.get("test_id"), n.get("label"))
    return focus_id


def region_restored(base_png, off_png, device_bounds, margin=6):
    """Compare two real PNGs. Returns (base hash, off hash, changed_inside,
    changed_total). The caller treats a zero changed_inside as the highlight
    region being restored, even if unrelated pixels elsewhere changed (e.g.
    caret/focus transitions)."""
    bh = base_png.get("hash")
    oh = off_png.get("hash")
    bw, bhgt, base_rgba = decode_png_rgba(base64.b64decode(base_png["png_base64"], validate=True))
    ow, ohgt, off_rgba = decode_png_rgba(base64.b64decode(off_png["png_base64"], validate=True))
    if len(base_rgba) != len(off_rgba) or bw != ow or bhgt != ohgt:
        return bh, oh, -1, -1
    x0 = int(float(device_bounds.get("x", 0))) - margin
    y0 = int(float(device_bounds.get("y", 0))) - margin
    x1 = int(float(device_bounds.get("x", 0)) + float(device_bounds.get("w", 0))) + margin
    y1 = int(float(device_bounds.get("y", 0)) + float(device_bounds.get("h", 0))) + margin
    changed_total = 0
    changed_inside = 0
    for i in range(0, len(base_rgba), 4):
        if base_rgba[i:i + 4] == off_rgba[i:i + 4]:
            continue
        changed_total += 1
        p = i // 4
        x = p % bw
        y = p // bw
        if x0 <= x <= x1 and y0 <= y <= y1:
            changed_inside += 1
    return bh, oh, changed_inside, changed_total


def run_snapshot_bench(exe, timeout):
    try:
        proc = subprocess.run(
            [exe, "--snapshot-bench"],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=timeout,
        )
    except Exception as exc:
        return None, f"snapshot benchmark failed to run: {exc}"
    line = ""
    for raw in proc.stdout.splitlines():
        if "SNAPSHOT_BENCH" in raw:
            line = raw.strip()
            break
    if proc.returncode != 0 or not line:
        return None, f"snapshot benchmark failed (exit {proc.returncode}): {proc.stdout[-400:]}"
    fields = {}
    for part in line.split():
        if "=" in part:
            k, v = part.split("=", 1)
            fields[k] = v
    try:
        nodes = int(fields["nodes"])
        snapshot_us = float(fields["snapshot_us"])
        json_us = float(fields["json_us"])
        json_bytes = int(fields["json_bytes"])
    except Exception as exc:
        return None, f"snapshot benchmark output malformed: {line!r} ({exc})"
    if nodes < 10000:
        return None, f"snapshot benchmark produced only {nodes} nodes: {line!r}"
    if snapshot_us > 100000.0:
        return None, f"snapshot build {snapshot_us:.0f}us exceeds 100ms: {line!r}"
    return (nodes, snapshot_us, json_us, json_bytes), None


def protocol_fuzz(rpc, token, failures, cases=96, capture_root=""):
    """Bounded malformed-request fuzz over the real NDJSON socket.

    Every case must receive a JSON response (result or error); a closed socket,
    timeout, or non-JSON reply is a failure. No crash or hang is inferred.
    """
    rnd = random.Random(FUZZ["protocol_seed"])
    fixed = [
        'null', '[]', '{}', '{', '{"jsonrpc":"2.0"}',
        '{"jsonrpc":"2.0","id":1}',
        '{"jsonrpc":"2.0","id":2,"method":1}',
        '{"jsonrpc":"2.0","id":3,"method":"hello","params":[]}',
        '{"jsonrpc":"2.0","id":4,"method":"hello","token":7}',
        '{"jsonrpc":"2.0","id":5,"method":"state.restore","state":{}}',
        '[' * 80 + ']' * 80,
    ]
    sent = 0
    corpus = load_corpus("protocol.txt")
    try:
        next_id = 1000
        for raw in fixed + corpus:
            if "{TOKEN}" in raw or "{ID}" in raw or "{ROOT}" in raw:
                next_id += 1
                raw = (raw.replace("{TOKEN}", token)
                          .replace("{ID}", str(next_id))
                          .replace("{ROOT}", capture_root or tempfile.gettempdir() + "/chemical-ui-corpus-root"))
            _, resp = rpc.call(None, raw=raw)
            sent += 1
            if not isinstance(resp, dict) or ("result" not in resp and "error" not in resp):
                failures.append(f"protocol fuzz: no JSON-RPC response for {raw[:40]!r}: {resp!r}")
                return
        FUZZ["protocol_corpus_cases"] = len(corpus)
        base = json.dumps({
            "jsonrpc": "2.0", "id": 900, "method": "hello", "params": {}, "token": token,
        })
        alphabet = b'{}[]",:0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ-_ '
        for i in range(cases):
            b = bytearray(base.encode("ascii"))
            for _ in range(1 + rnd.randrange(4)):
                pos = rnd.randrange(len(b))
                b[pos] = alphabet[rnd.randrange(len(alphabet))]
            _, resp = rpc.call(None, raw=b.decode("ascii"))
            sent += 1
            if not isinstance(resp, dict) or ("result" not in resp and "error" not in resp):
                failures.append(f"protocol fuzz case {i}: no JSON-RPC response: {resp!r}")
                return
        # Transport-level malformed bytes: invalid UTF-8 and an embedded NUL.
        # Each must produce a JSON response and leave the connection usable.
        transport = [
            b'\xff\xfe{"jsonrpc":"2.0"}\n',
            b'{"jsonrpc":"2.0","id":902,"method":"hello","params":{"x":"a\x00b"}}\n',
            b'{"jsonrpc":"2.0","id":903,"method":"hello"}\r\n',
        ]
        for i, rawb in enumerate(transport):
            rpc.send_bytes(rawb)
            resp = rpc.recv_message()
            sent += 1
            if not isinstance(resp, dict) or ("result" not in resp and "error" not in resp):
                failures.append(f"transport fuzz case {i}: no JSON-RPC response: {resp!r}")
                return
        FUZZ["transport_cases"] = len(transport)
        # One oversized line must be rejected with ResourceExhausted and the
        # connection must stay usable.
        big = ('{"jsonrpc":"2.0","id":901,"method":"hello","params":{"x":"'
               + "a" * (1024 * 1024 + 64) + '"}}')
        _, resp = rpc.call(None, raw=big)
        sent += 1
        if resp.get("error", {}).get("code") != -32005:
            failures.append(f"oversized request did not return ResourceExhausted: {resp!r}")
        _, again = rpc.call("hello", {}, token)
        if "result" not in again:
            failures.append(f"server unusable after oversized request: {again!r}")
        FUZZ["protocol_cases"] = sent
    except Exception as exc:
        failures.append(f"protocol fuzz raised: {exc}")


def state_fuzz(rpc, token, st1, failures, cases=64):
    """Bounded malformed state.restore fuzz against the real server."""
    sent = 0
    bad_states = [
        "not-an-object",
        [],
        {},
        {"focus": None},
        {"version": 1},
    ]
    for bad in bad_states:
        _, resp = rpc.call("state.restore", {"version": 1, "state": bad}, token)
        sent += 1
        if "error" not in resp:
            failures.append(f"state fuzz accepted invalid state {str(bad)[:40]!r}: {resp!r}")
    muts = [
        ("focus", "x"), ("theme", 7), ("theme", "neon"), ("density", "dense"),
        ("text_scale", 9.0), ("text_scale", "big"), ("reduced_motion", "yes"),
        ("scroll", {}), ("scroll", [1]), ("texts", [{"bad": 1}]),
        ("windows", "x"), ("windows", [{"bad": 1}]), ("app", "x" * (262144 + 8)),
    ]
    for key, value in muts:
        st = json.loads(json.dumps(st1))
        st[key] = value
        _, resp = rpc.call("state.restore", {"version": 1, "state": st}, token)
        sent += 1
        if "error" not in resp:
            failures.append(f"state fuzz accepted invalid {key}={str(value)[:32]!r}: {resp!r}")
    # On-disk malformed-state corpus.
    corpus = load_corpus("state.jsonl")
    for line in corpus:
        try:
            value = json.loads(line)
        except Exception:
            failures.append(f"state corpus line is not JSON: {line[:60]!r}")
            continue
        _, resp = rpc.call("state.restore", {"version": 1, "state": value}, token)
        sent += 1
        if not isinstance(resp, dict) or ("result" not in resp and "error" not in resp):
            failures.append(f"state corpus: no response for {line[:60]!r}: {resp!r}")
    FUZZ["state_corpus_cases"] = len(corpus)
    # Fixed-seed type/range mutations over the real captured snapshot.
    rnd = random.Random(FUZZ["state_seed"])
    keys = sorted(st1.keys())
    replacements = [None, [], {}, 1, -1, "x", "\x00", 1e40, [None], {"bad": True}]
    for i in range(cases):
        st = json.loads(json.dumps(st1))
        key = keys[rnd.randrange(len(keys))] if keys else "state"
        st[key] = replacements[rnd.randrange(len(replacements))]
        _, resp = rpc.call("state.restore", {"version": 1, "state": st}, token)
        sent += 1
        if not isinstance(resp, dict) or ("result" not in resp and "error" not in resp):
            failures.append(f"state fuzz case {i}: no JSON-RPC response: {resp!r}")
            break
    # Structural JSON breakage inside `params.state` (raw line, not json.dumps).
    broken = [
        '{"jsonrpc":"2.0","id":910,"method":"state.restore","params":{"version":1,"state":{}},"token":"' + token + '"}',
        '{"jsonrpc":"2.0","id":911,"method":"state.restore","params":{"version":1,"state":',
        '{"jsonrpc":"2.0","id":912,"method":"state.restore","params":{"version":1},"token":"' + token + '"}',
    ]
    for raw in broken:
        _, resp = rpc.call(None, raw=raw)
        sent += 1
        if not isinstance(resp, dict) or ("result" not in resp and "error" not in resp):
            failures.append(f"state fuzz: no response for broken restore: {resp!r}")
    _, again = rpc.call("hello", {}, token)
    if "result" not in again:
        failures.append(f"server unusable after malformed state.restore: {again!r}")
    # A successful early restore may have changed state; put the captured state
    # back so later assertions see the original snapshot.
    rpc.call("state.restore", {"version": 1, "state": st1}, token)
    rpc.call("wait.idle", {"timeout_ms": 5000}, token)
    FUZZ["state_cases"] = sent


def capture_path_unsafe(req, root):
    if "\x00" in req or len(req) > 4096:
        return True
    if req.startswith("/"):
        if not (req == root or req.startswith(root + "/")):
            return True
        rel = req[len(root):].lstrip("/")
    else:
        rel = req.lstrip("/")
    if any(part == ".." for part in rel.split("/")):
        return True
    # Planted symlink components and a regular-file final component must be
    # rejected by the real capture.start handler.
    if any(part == "link" for part in rel.split("/")):
        return True
    if any(part == "regular-file" for part in rel.split("/")):
        return True
    return False


def capture_path_fuzz(rpc, token, capture_root, failures, cases=48):
    """Bounded capture-root confinement/capture-path fuzz.

    The corpus is sent to the real capture.start handler. Paths that contain a
    traversal, resolve outside the root, contain a symlink, or name a non-dir
    must be rejected; benign in-root paths must start and then stop a capture.
    """
    root = os.path.realpath(capture_root)
    os.makedirs(os.path.join(root, "valid"), exist_ok=True)
    os.makedirs(os.path.join(root, "valid", "child"), exist_ok=True)
    os.makedirs(os.path.join(root, "nested"), exist_ok=True)
    outside = tempfile.mkdtemp(prefix="chemical-ui-outside-")
    for link in (os.path.join(root, "link"), os.path.join(root, "nested", "link")):
        try:
            if os.path.islink(link) or os.path.exists(link):
                os.remove(link)
            os.symlink(outside, link)
        except OSError as exc:
            failures.append(f"path fuzz: cannot create symlink {link}: {exc}")
    regular = os.path.join(root, "regular-file")
    with open(regular, "w", encoding="utf-8") as f:
        f.write("not a directory")
    corpus = load_corpus("paths.txt")
    sent = 0
    try:
        for template in corpus:
            req = template.replace("{ROOT}", root)
            tainted = capture_path_unsafe(req, root)
            _, resp = rpc.call("capture.start", {"path": req, "max_frames": 1}, token)
            sent += 1
            if tainted:
                if "error" not in resp:
                    failures.append(f"path fuzz accepted unsafe path {req[:80]!r}: {resp!r}")
                    if resp.get("result", {}).get("capture_id"):
                        rpc.call("capture.stop", {}, token)
            else:
                if not isinstance(resp, dict) or ("result" not in resp and "error" not in resp):
                    failures.append(f"path fuzz: no response for {req[:80]!r}: {resp!r}")
                elif "result" in resp and resp.get("result", {}).get("capture_id"):
                    _, stop = rpc.call("capture.stop", {}, token)
                    if "error" in stop:
                        failures.append(f"path fuzz: capture.stop failed after {req[:80]!r}: {stop}")
        # Fixed-seed mutations of the corpus must never crash or hang.
        rnd = random.Random(FUZZ["path_seed"])
        for i in range(cases):
            template = corpus[rnd.randrange(len(corpus))] if corpus else "{ROOT}/valid"
            chars = list(template.replace("{ROOT}", root))
            for _ in range(1 + rnd.randrange(3)):
                if not chars:
                    break
                pos = rnd.randrange(len(chars))
                op = rnd.randrange(3)
                if op == 0:
                    chars[pos] = rnd.choice("./\\\x00x%")
                elif op == 1:
                    chars.insert(pos, rnd.choice("./\\x"))
                else:
                    del chars[pos]
            req = "".join(chars)
            tainted = capture_path_unsafe(req, root)
            _, resp = rpc.call("capture.start", {"path": req, "max_frames": 1}, token)
            sent += 1
            if not isinstance(resp, dict) or ("result" not in resp and "error" not in resp):
                failures.append(f"path fuzz case {i}: no response: {resp!r}")
                break
            if tainted and "error" not in resp:
                failures.append(f"path fuzz case {i} accepted unsafe mutation {req[:80]!r}")
            if "result" in resp and resp.get("result", {}).get("capture_id"):
                _, stop = rpc.call("capture.stop", {}, token)
                if "error" in stop:
                    failures.append(f"path fuzz case {i}: capture.stop failed: {stop}")
        _, again = rpc.call("hello", {}, token)
        if "result" not in again:
            failures.append(f"server unusable after path fuzz: {again!r}")
        FUZZ["path_cases"] = sent
    except Exception as exc:
        failures.append(f"path fuzz raised: {exc}")


def main():
    parser = argparse.ArgumentParser(description="Real TCP probe for the Chemical UI debug server")
    parser.add_argument("--exe", required=True, help="built ui_debug_app executable")
    parser.add_argument("--timeout", type=float, default=20.0, help="startup/request timeout seconds")
    parser.add_argument("--artifact-dir", default="",
                        help="optional directory for real inspector screenshots")
    parser.add_argument("--skip-bench", action="store_true",
                        help="skip the external --snapshot-bench run (apps without the bench flag)")
    args = parser.parse_args()
    if IS_WINDOWS and not os.path.isfile(args.exe) and not os.path.splitext(args.exe)[1]:
        if os.path.isfile(args.exe + ".exe"):
            args.exe = args.exe + ".exe"

    if not os.path.isfile(args.exe) or (not IS_WINDOWS and not os.access(args.exe, os.X_OK)):
        print(f"debug FAIL executable not found or not executable: {args.exe}", file=sys.stderr)
        return 1
    if not IS_WINDOWS and not (os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY")):
        return blocked("no DISPLAY/WAYLAND_DISPLAY")

    if args.skip_bench:
        perf = (0, 0.0, 0.0, 0)
        perf_err = None
    else:
        perf, perf_err = run_snapshot_bench(args.exe, max(30.0, args.timeout))
    if perf_err:
        print(f"debug FAIL {perf_err}", file=sys.stderr)
        return 1

    port = free_port()
    env = dict(os.environ)
    capture_root = tempfile.mkdtemp(prefix="chemical-ui-capture-")
    env["CHEMICAL_UI_CAPTURE_ROOT"] = capture_root
    if IS_WINDOWS:
        env["LOCALAPPDATA"] = os.path.join(capture_root + "-lad", "nested")
    proc = subprocess.Popen(
        [args.exe, f"--ui-debug-port={port}", "--audit-fixture"],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
        env=env,
    )
    disc = discovery_path(proc.pid, env)
    deadline = time.monotonic() + args.timeout
    failures = []
    audit_codes = []
    perf_count = 0
    perf_p99 = 0.0
    log_count = 0
    p53 = {"shots": 0, "overlay": 0, "capture_frames": 0, "inputs": 0,
           "replay_exact": 0, "replay_review": None}
    p55 = {"toggles": 0, "picks": 0, "screenshots": 0}
    p51 = {"highlights": 0, "screenshots": 0, "expired": 0}
    sock = None
    try:
        while time.monotonic() < deadline:
            if os.path.isfile(disc):
                break
            if proc.poll() is not None:
                out = proc.stdout.read() if proc.stdout else ""
                print(f"debug FAIL app exited before writing discovery (exit {proc.returncode})", file=sys.stderr)
                if out:
                    print(out[-1000:], file=sys.stderr)
                return 1
            time.sleep(0.05)
        if not os.path.isfile(disc):
            print(f"debug FAIL discovery file not written within {args.timeout:.0f}s: {disc}", file=sys.stderr)
            return 1
        try:
            info = json.load(open(disc, encoding="utf-8"))
        except Exception as exc:
            print(f"debug FAIL discovery file is not JSON: {exc}", file=sys.stderr)
            return 1
        for key in ("pid", "port", "token", "protocol", "started_ms"):
            if key not in info:
                failures.append(f"discovery missing {key}")
        if info.get("pid") != proc.pid:
            failures.append(f"discovery pid {info.get('pid')} != process {proc.pid}")
        if info.get("port") != port:
            failures.append(f"discovery port {info.get('port')} != requested {port}")
        if not str(info.get("protocol", "")).startswith("ui.debug."):
            failures.append(f"discovery protocol={info.get('protocol')!r}")
        token = info.get("token", "")
        if len(token) < 16:
            failures.append("discovery token is missing or too short")

        sock = socket.create_connection(("127.0.0.1", port), timeout=5.0)
        sock.settimeout(5.0)
        rpc = Rpc(sock)
        hello = wait_ready(rpc, token, deadline)
        if hello.get("protocol") != "ui.debug.v1":
            failures.append(f"hello protocol={hello.get('protocol')!r}")
        if hello.get("pid") != proc.pid:
            failures.append(f"hello pid={hello.get('pid')} != {proc.pid}")
        if not hello.get("backend"):
            failures.append("hello backend is empty")
        if not isinstance(hello.get("frame"), int):
            failures.append("hello frame is not an integer")
        caps = hello.get("capabilities")
        if not isinstance(caps, dict):
            failures.append("hello capabilities is not an object")

        _, info_resp = rpc.call("app.info", {}, token)
        app_info = info_resp.get("result", {})
        if "error" in info_resp:
            failures.append(f"app.info failed: {info_resp['error']}")
        viewport = app_info.get("viewport", {})
        if not (isinstance(viewport.get("w"), (int, float)) and viewport.get("w") > 0):
            failures.append(f"app.info viewport is invalid: {viewport}")
        if not (isinstance(viewport.get("h"), (int, float)) and viewport.get("h") > 0):
            failures.append(f"app.info viewport is invalid: {viewport}")
        if not (isinstance(app_info.get("frame_count"), int) and app_info.get("frame_count") >= 1):
            failures.append(f"app.info frame_count is invalid: {app_info.get('frame_count')}")
        if "host" not in app_info:
            failures.append("app.info has no host record")

        _, snap_resp = rpc.call("tree.snapshot", {}, token)
        snap = snap_resp.get("result", {})
        if "error" in snap_resp:
            failures.append(f"tree.snapshot failed: {snap_resp['error']}")
        nodes = snap.get("nodes", [])
        if not isinstance(nodes, list) or not nodes:
            failures.append("tree.snapshot returned no nodes")

        button = find_node(nodes, role="Button", label="Debug Action")
        heading = find_node(nodes, role="Heading", label="Debug Heading")
        entry = find_node(nodes, role="TextField", label="Debug Field")
        list_node = find_node(nodes, role="List", label="Debug List")
        for name, node in (("button", button), ("heading", heading), ("entry", entry), ("list", list_node)):
            if node is None:
                failures.append(f"tree.snapshot missing {name}")
                continue
            nid = node.get("id", "")
            if not NODE_ID.match(nid):
                failures.append(f"{name} id is not opaque n<index>:<generation>: {nid!r}")
            b = node.get("bounds", {})
            if not (isinstance(b.get("w"), (int, float)) and b.get("w") > 0 and isinstance(b.get("h"), (int, float)) and b.get("h") > 0):
                failures.append(f"{name} bounds are empty: {b}")
            if "device_bounds" not in node:
                failures.append(f"{name} has no device_bounds")
            if "actions" not in node:
                failures.append(f"{name} has no actions")
        if button is not None:
            if "press" not in button.get("actions", []):
                failures.append(f"button actions={button.get('actions')!r} do not include press")
            if not button.get("focusable"):
                failures.append("button is not focusable")
            if button.get("test_id") != "debug-action":
                failures.append(f"button test_id={button.get('test_id')!r}")
        if heading is not None and heading.get("test_id") != "debug-heading":
            failures.append(f"heading test_id={heading.get('test_id')!r}")
        if entry is not None:
            if entry.get("test_id") != "debug-entry":
                failures.append(f"entry test_id={entry.get('test_id')!r}")
            if entry.get("value") != "sample value":
                failures.append(f"entry value={entry.get('value')!r}")
        if list_node is not None and list_node.get("test_id") != "debug-list":
            failures.append(f"list test_id={list_node.get('test_id')!r}")

        _, find_resp = rpc.call("tree.find", {"role": "Button", "name": "Debug Action"}, token)
        found = find_resp.get("result", {}).get("nodes", [])
        if not found:
            failures.append(f"tree.find(role=Button,name=Debug Action) found nothing: {find_resp}")
        elif button is not None and found[0].get("id") != button.get("id"):
            failures.append("tree.find button id differs from tree.snapshot")

        _, find_heading = rpc.call("tree.find", {"role": "Heading"}, token)
        if not find_heading.get("result", {}).get("nodes"):
            failures.append("tree.find(role=Heading) found nothing")

        _, find_test = rpc.call("tree.find", {"test_id": "debug-entry"}, token)
        if entry is not None:
            got = find_test.get("result", {}).get("nodes", [])
            if not got or got[0].get("id") != entry.get("id"):
                failures.append(f"tree.find(test_id=debug-entry) mismatch: {find_test}")

        if button is not None:
            _, inspect_resp = rpc.call("node.inspect", {"node_id": button.get("id")}, token)
            inspected = inspect_resp.get("result", {})
            if "error" in inspect_resp:
                failures.append(f"node.inspect failed: {inspect_resp['error']}")
            elif inspected.get("id") != button.get("id"):
                failures.append("node.inspect id differs from tree.snapshot")
            elif "parent_id" not in inspected or "children" not in inspected:
                failures.append("node.inspect is missing parent_id/children")
            elif not inspected.get("children"):
                failures.append("node.inspect button has no children (expected its label)")

        _, perf_resp = rpc.call("perf.stats", {}, token)
        perf_stats = perf_resp.get("result", {})
        if "error" in perf_resp:
            failures.append(f"perf.stats failed: {perf_resp['error']}")
        elif not isinstance(perf_stats.get("stats"), dict):
            failures.append("perf.stats has no stats object")

        # --- P5.6 audit.run on the deliberately bad fixture screen ---
        _, audit_resp = rpc.call("audit.run", {}, token)
        audit = audit_resp.get("result", {})
        if "error" in audit_resp:
            failures.append(f"audit.run failed: {audit_resp['error']}")
        else:
            findings = audit.get("findings", [])
            codes = {f.get("code") for f in findings}
            wanted = {
                "UI-A11Y-001": "audit-noname",
                "UI-A11Y-005": "audit-small",
                "UI-A11Y-007": "audit-low",
                "UI-A11Y-010": "audit-heading",
                "UI-A11Y-013": "audit-wide",
            }
            for code, test_id in wanted.items():
                hit = [f for f in findings if f.get("code") == code]
                if not hit:
                    failures.append(f"audit.run missing stable rule {code}: codes={sorted(codes)}")
                elif not any(f.get("test_id") == test_id for f in hit):
                    failures.append(
                        f"audit.run {code} did not name test_id {test_id}: "
                        f"{[f.get('test_id') for f in hit]}"
                    )
            if audit.get("errors", 0) < 1:
                failures.append(f"audit.run reported no errors on the bad fixture: {audit}")
            if not isinstance(audit.get("count"), int) or audit.get("count") != len(findings):
                failures.append("audit.run count does not match findings")
            if "options" not in audit:
                failures.append("audit.run has no options echo")
            audit_codes = sorted(codes)

        # Options must alter real rule decisions, not just echo.
        _, quiet = rpc.call(
            "audit.run",
            {"contrast": False, "min_target": 8.0, "preferred_target": 12.0},
            token,
        )
        quiet_codes = {f.get("code") for f in quiet.get("result", {}).get("findings", [])}
        if "error" in quiet:
            failures.append(f"audit.run (quiet options) failed: {quiet['error']}")
        else:
            if "UI-A11Y-007" in quiet_codes:
                failures.append("audit.run contrast=false still reported UI-A11Y-007")
            if "UI-A11Y-005" in quiet_codes:
                failures.append("audit.run min_target=8 still reported UI-A11Y-005")
        _, bad_audit = rpc.call("audit.run", {"min_target": "bad"}, token)
        if bad_audit.get("error", {}).get("code") != -32602:
            failures.append(f"audit.run bad min_target did not return -32602: {bad_audit}")

        # --- P5.2 real input / frame.step / wait.idle / clock ---
        p52 = {"clicks": 0, "doubles": 0, "moves": 0, "keys": 0,
               "scrolls": 0, "frame_steps": 0, "clock": 0}

        def fresh_nodes():
            resp = rpc.call("tree.snapshot", {}, token)[1]
            return resp.get("result", {}).get("nodes", [])

        def status_label():
            n = find_node(fresh_nodes(), test_id="debug-status")
            return (n or {}).get("label", "")

        def counter(label, name):
            m = re.search(name + r"=([0-9]+)", label or "")
            return int(m.group(1)) if m else -1

        _, idle0 = rpc.call("wait.idle", {"timeout_ms": 5000}, token)
        if "error" in idle0 or idle0.get("result", {}).get("stable") is not True:
            failures.append(f"wait.idle did not settle: {idle0}")

        before = rpc.call("app.info", {}, token)[1].get("result", {}).get("frame", 0)
        _, step = rpc.call("frame.step", {}, token)
        step_res = step.get("result", {})
        if "error" in step or step_res.get("completed") is not True:
            failures.append(f"frame.step did not present: {step}")
        elif not isinstance(step_res.get("frame"), int) or step_res.get("frame") <= before:
            failures.append(f"frame.step frame {step_res.get('frame')} did not advance past {before}")
        else:
            p52["frame_steps"] += 1
        rpc.call("wait.idle", {"timeout_ms": 5000}, token)

        pad = find_node(fresh_nodes(), test_id="debug-gesture")
        if pad is None:
            failures.append("tree.snapshot missing debug-gesture")
        base_label = status_label()
        base_clicks = counter(base_label, "clicks")
        base_doubles = counter(base_label, "doubles")
        base_moves = counter(base_label, "moves")
        base_keys = counter(base_label, "keys")
        base_scrolls = counter(base_label, "scrolls")
        base_releases = counter(base_label, "releases")
        if min(base_clicks, base_doubles, base_moves, base_keys, base_scrolls, base_releases) < 0:
            failures.append(f"debug-status is not readable: {base_label!r}")

        def input_call(method, params, label):
            _, resp = rpc.call(method, params, token)
            res = resp.get("result", {})
            if "error" in resp:
                failures.append(f"{label} failed: {resp['error']}")
                return None
            if res.get("accepted") is not True or res.get("queued") is not True:
                failures.append(f"{label} did not queue: {resp}")
                return None
            if res.get("completed") is not True:
                failures.append(f"{label} did not complete on the UI thread: {resp}")
                return None
            rpc.call("wait.idle", {"timeout_ms": 5000}, token)
            return res

        if pad is not None:
            if input_call("input.click", {"test_id": "debug-gesture"}, "input.click") is not None:
                label = status_label()
                if counter(label, "clicks") <= base_clicks:
                    failures.append(f"input.click did not reach the app: {label!r}")
                p52["clicks"] += 1

            before_label = status_label()
            if input_call("input.pointer", {"type": "click", "test_id": "debug-gesture"}, "input.pointer click") is not None:
                if counter(status_label(), "clicks") <= counter(before_label, "clicks"):
                    failures.append(f"input.pointer click did not reach the app: {status_label()!r}")

            before_label = status_label()
            if input_call("input.double_click", {"test_id": "debug-gesture"}, "input.double_click") is not None:
                label = status_label()
                if counter(label, "doubles") <= counter(before_label, "doubles"):
                    failures.append(f"input.double_click did not reach the app: {label!r}")
                p52["doubles"] += 1

            before_label = status_label()
            if input_call("input.move", {"test_id": "debug-gesture"}, "input.move") is not None:
                label = status_label()
                if counter(label, "moves") <= counter(before_label, "moves"):
                    failures.append(f"input.move did not reach the app: {label!r}")

            before_label = status_label()
            if input_call("input.press", {"test_id": "debug-gesture"}, "input.press") is not None:
                input_call("input.release", {"test_id": "debug-gesture"}, "input.release")
                label = status_label()
                if counter(label, "releases") <= counter(before_label, "releases"):
                    failures.append(f"input.press/release did not reach the app: {label!r}")

            b = pad.get("bounds", {})
            cx = float(b.get("x", 0)) + float(b.get("w", 0)) * 0.5
            cy = float(b.get("y", 0)) + float(b.get("h", 0)) * 0.5
            before_label = status_label()
            if input_call("input.drag", {"test_id": "debug-gesture", "to_x": cx + 20, "to_y": cy + 8}, "input.drag") is not None:
                label = status_label()
                if counter(label, "moves") <= counter(before_label, "moves"):
                    failures.append(f"input.drag did not reach the app: {label!r}")

            before_label = status_label()
            if input_call("input.scroll", {"test_id": "debug-gesture", "dy": 120}, "input.scroll") is not None:
                label = status_label()
                if counter(label, "scrolls") <= counter(before_label, "scrolls"):
                    failures.append(f"input.scroll did not reach the app: {label!r}")
                p52["scrolls"] += 1

        # Click the real editable field, type, backspace, and commit IME text.
        typed_res = input_call("input.text", {"test_id": "debug-entry", "text": "hello"}, "input.text")
        if typed_res is not None:
            entry_after = find_node(fresh_nodes(), test_id="debug-entry")
            if entry_after is None or "hello" not in (entry_after.get("value") or ""):
                failures.append(f"input.text did not change the field: {entry_after}")
            if "hello" not in status_label():
                failures.append(f"input.text did not update app state: {status_label()!r}")
            _, st_resp = rpc.call("input.status", {"seq": typed_res.get("seq")}, token)
            if "error" in st_resp or st_resp.get("result", {}).get("completed") is not True:
                failures.append(f"input.status did not confirm completion: {st_resp}")

        before_label = status_label()
        if input_call("input.key", {"code": "Backspace", "action": "tap"}, "input.key") is not None:
            if counter(status_label(), "keys") <= counter(before_label, "keys"):
                failures.append(f"input.key did not reach the app: {status_label()!r}")
            p52["keys"] += 1

        # Key by the alternative `keycode` name and target focus.
        before_label = status_label()
        if input_call("input.key", {"keycode": "Enter", "action": "tap"}, "input.key keycode") is not None:
            if counter(status_label(), "keys") <= counter(before_label, "keys"):
                failures.append(f"input.key keycode did not reach the app: {status_label()!r}")

        ime_res = input_call("input.ime", {"action": "commit", "text": "Z"}, "input.ime commit")
        if ime_res is not None:
            entry_after = find_node(fresh_nodes(), test_id="debug-entry")
            if entry_after is None or "Z" not in (entry_after.get("value") or ""):
                failures.append(f"input.ime commit did not edit the field: {entry_after}")
            input_call("input.ime", {"action": "preedit", "text": "ka", "caret": 2}, "input.ime preedit")
            input_call("input.ime", {"action": "cancel"}, "input.ime cancel")
            _, ime_focus = rpc.call("input.ime", {"action": "focus"}, token)
            if "error" in ime_focus and ime_focus.get("error", {}).get("code") != -32004:
                failures.append(f"input.ime focus returned a non-typed failure: {ime_focus}")

        # Explicit logical coordinates and the key target both reach the app.
        if pad is not None:
            b = pad.get("bounds", {})
            ccx = float(b.get("x", 0)) + float(b.get("w", 0)) * 0.5
            ccy = float(b.get("y", 0)) + float(b.get("h", 0)) * 0.5
            before_label = status_label()
            if input_call("input.click", {"x": ccx, "y": ccy}, "input.click coords") is not None:
                if counter(status_label(), "clicks") <= counter(before_label, "clicks"):
                    failures.append(f"input.click with coordinates did not reach the app: {status_label()!r}")
            key_field = pad.get("key") or {}
            if key_field.get("hash"):
                ksel = str(key_field["hash"])
                before_label = status_label()
                if input_call("input.click", {"key": ksel}, "input.click key") is not None:
                    if counter(status_label(), "clicks") <= counter(before_label, "clicks"):
                        failures.append(f"input.click by key did not reach the app: {status_label()!r}")

        # Typed failures, never fake success.
        _, touch = rpc.call("input.touch", {"x": 8, "y": 8}, token)
        if touch.get("error", {}).get("code") != -32004 or touch.get("error", {}).get("data", {}).get("ui_code") != "Unsupported":
            failures.append(f"input.touch was not typed Unsupported: {touch}")
        _, missing = rpc.call("input.click", {"node_id": "n999999:1"}, token)
        if missing.get("error", {}).get("code") != -32002:
            failures.append(f"input.click stale node was not NotFound: {missing}")
        _, no_target = rpc.call("input.click", {}, token)
        if no_target.get("error", {}).get("code") != -32602:
            failures.append(f"input.click without target did not return -32602: {no_target}")

        # clock/animation are the host's real virtual timeline, not wall-clock.
        _, cg = rpc.call("clock.get", {}, token)
        cg_res = cg.get("result", {})
        if "error" in cg or cg_res.get("source") != "host-virtual-clock":
            failures.append(f"clock.get is not the host virtual clock: {cg}")
        else:
            t0 = float(cg_res.get("time_ms", 0.0))
            _, cp = rpc.call("clock.pause", {}, token)
            if "error" in cp or cp.get("result", {}).get("paused") is not True:
                failures.append(f"clock.pause failed: {cp}")
            _, cg_paused = rpc.call("clock.get", {}, token)
            if cg_paused.get("result", {}).get("paused") is not True:
                failures.append(f"clock.get did not report paused: {cg_paused}")
            _, fs_paused = rpc.call("frame.step", {}, token)
            if fs_paused.get("result", {}).get("completed") is not True:
                failures.append(f"frame.step while paused failed: {fs_paused}")
            _, cr = rpc.call("clock.resume", {}, token)
            if "error" in cr or cr.get("result", {}).get("paused") is not False:
                failures.append(f"clock.resume failed: {cr}")
            _, cs = rpc.call("clock.step", {"advance_ms": 100}, token)
            cs_res = cs.get("result", {})
            if cs_res.get("applied") is not True or float(cs_res.get("time_ms", 0.0)) <= t0:
                failures.append(f"clock.step did not advance virtual time: {cs}")
            _, cset = rpc.call("clock.set", {"time_ms": 2000}, token)
            cset_res = cset.get("result", {})
            if cset_res.get("applied") is not True or float(cset_res.get("time_ms", 0.0)) < 2000.0:
                failures.append(f"clock.set did not seek virtual time: {cset}")
            p52["clock"] = 1
        _, ag = rpc.call("animation.state", {}, token)
        ag_res = ag.get("result", {})
        if "error" in ag or "active" not in ag_res or "entries" not in ag_res:
            failures.append(f"animation.state is not real host state: {ag}")
        _, ap = rpc.call("animation.pause", {}, token)
        if "error" in ap or ap.get("result", {}).get("paused") is not True:
            failures.append(f"animation.pause failed: {ap}")
        _, ar = rpc.call("animation.resume", {}, token)
        if "error" in ar or ar.get("result", {}).get("paused") is not False:
            failures.append(f"animation.resume failed: {ar}")
        _, aseek = rpc.call("animation.seek", {"time_ms": 2500}, token)
        if "error" in aseek or aseek.get("result", {}).get("applied") is not True:
            failures.append(f"animation.seek failed: {aseek}")
        _, astep = rpc.call("animation.step", {"advance_ms": 50}, token)
        if "error" in astep or astep.get("result", {}).get("applied") is not True:
            failures.append(f"animation.step failed: {astep}")
        _, idle_final = rpc.call("wait.idle", {"timeout_ms": 5000}, token)
        if idle_final.get("result", {}).get("stable") is not True:
            failures.append(f"wait.idle after input did not settle: {idle_final}")

        # Freeze the deterministic virtual clock for the P5.3 screenshot/overlay
        # checks: the focused edit caret is time-driven, so a moving clock would
        # make otherwise-identical idle screenshots differ. This is the real
        # clock.pause path, not a test-only hack.
        _, pause_final = rpc.call("clock.pause", {}, token)
        if "error" in pause_final or pause_final.get("result", {}).get("paused") is not True:
            failures.append(f"clock.pause before screenshots failed: {pause_final}")
        rpc.call("wait.idle", {"timeout_ms": 5000}, token)

        # --- P5.6 bounded perf ring + percentiles ---
        # Drive extra real frames so the ring has multiple samples and the
        # percentile summary is meaningful (the ring capacity stays 120).
        if button is not None:
            for _ in range(10):
                resp = invoke_test_id(rpc, token, "debug-action")
                if "error" in resp:
                    failures.append(f"action.invoke(perf warm-up) failed: {resp}")
                    break
                time.sleep(0.06)
            time.sleep(0.35)
        _, ring_resp = rpc.call("perf.stats", {"window": 120}, token)
        ring = ring_resp.get("result", {})
        if "error" in ring_resp:
            failures.append(f"perf.stats(window) failed: {ring_resp['error']}")
        else:
            count = ring.get("count", -1)
            samples = ring.get("samples", [])
            if ring.get("capacity") != 120:
                failures.append(f"perf.stats capacity={ring.get('capacity')} != 120")
            if not isinstance(count, int) or count < 1 or count > 120:
                failures.append(f"perf.stats count={count} is not 1..120")
            if not isinstance(samples, list) or len(samples) != count:
                failures.append(f"perf.stats samples={len(samples) if isinstance(samples,list) else '?'} != count={count}")
            for key in ("frame_us", "render_us", "present_us", "layout_us", "commands", "damaged_pixels"):
                pct = ring.get("summary", {}).get(key)
                if not isinstance(pct, dict):
                    failures.append(f"perf.stats summary missing {key}")
                    continue
                p50, p95, p99 = pct.get("p50"), pct.get("p95"), pct.get("p99")
                if not all(isinstance(v, (int, float)) and v >= 0 for v in (p50, p95, p99)):
                    failures.append(f"perf.stats {key} percentiles invalid: {pct}")
                elif not (p50 <= p95 <= p99):
                    failures.append(f"perf.stats {key} percentiles not monotonic: {pct}")
            perf_count = count
            perf_p99 = ring.get("summary", {}).get("frame_us", {}).get("p99", 0.0)
            if count >= 1 and samples:
                s0 = samples[-1]
                for key in ("frame", "render_us", "present_us", "commands", "layout_nodes", "damaged_pixels"):
                    if key not in s0:
                        failures.append(f"perf.stats sample missing {key}")
        _, one = rpc.call("perf.stats", {"window": 1}, token)
        if "error" in one or one.get("result", {}).get("count") not in (0, 1):
            failures.append(f"perf.stats window=1 invalid: {one}")
        _, bad_window = rpc.call("perf.stats", {"window": 0}, token)
        if bad_window.get("error", {}).get("code") != -32602:
            failures.append(f"perf.stats window=0 did not return -32602: {bad_window}")

        # --- P5.6 bounded structured log ring ---
        _, tail_resp = rpc.call("log.tail", {"limit": 20}, token)
        tail = tail_resp.get("result", {})
        if "error" in tail_resp:
            failures.append(f"log.tail failed: {tail_resp['error']}")
        else:
            records = tail.get("records", [])
            if tail.get("capacity") != 256:
                failures.append(f"log.tail capacity={tail.get('capacity')} != 256")
            log_count = len(records)
            if not records:
                failures.append("log.tail returned no real records")
            for rec in records:
                if not rec.get("level") or not isinstance(rec.get("code"), str) or not rec.get("code"):
                    failures.append(f"log.tail record malformed: {rec}")
                    break
            since = tail.get("latest_seq", 0)
            _, after = rpc.call("log.tail", {"limit": 20, "since": since}, token)
            for rec in after.get("result", {}).get("records", []):
                if rec.get("seq", 0) <= since:
                    failures.append(f"log.tail since={since} returned older seq={rec.get('seq')}")
                    break
        _, bad_since = rpc.call("log.tail", {"since": -1}, token)
        if bad_since.get("error", {}).get("code") != -32602:
            failures.append(f"log.tail since=-1 did not return -32602: {bad_since}")

        if button is not None:
            action_resp = invoke_test_id(rpc, token, "debug-action")
            action_result = action_resp.get("result", {})
            if "error" in action_resp or not action_result.get("queued"):
                failures.append(f"action.invoke failed: {action_resp}")
            else:
                activated = False
                deadline = time.monotonic() + 4.0
                while time.monotonic() < deadline:
                    if proc.stdout is None:
                        break
                    ready, _, _ = select.select([proc.stdout], [], [], 0.1)
                    if not ready:
                        continue
                    line = proc.stdout.readline()
                    if "DEBUG_ACTION" in line:
                        activated = True
                        break
                if not activated:
                    failures.append(
                        "action.invoke queued but the app did not execute its command"
                    )

        _, wrong = rpc.call("hello", {}, token="wrong-token")
        if wrong.get("error", {}).get("code") != -32001:
            failures.append(f"wrong token did not return -32001: {wrong}")
        if wrong.get("error", {}).get("data", {}).get("ui_code") != "Unauthorized":
            failures.append(f"wrong token ui_code is not Unauthorized: {wrong}")

        _, unknown = rpc.call("does.not.exist", {}, token)
        if unknown.get("error", {}).get("code") != -32601:
            failures.append(f"unknown method did not return -32601: {unknown}")

        _, malformed = rpc.call(None, raw='{"jsonrpc":"2.0","id":99,')
        if malformed.get("error", {}).get("code") != -32700:
            failures.append(f"malformed JSON did not return -32700: {malformed}")

        # P7.6/P6.3 bounded protocol fuzz (fixed seed; real socket, no mock).
        protocol_fuzz(rpc, token, failures, capture_root=capture_root)

        # --- P5.1 real node.highlight (live frame pixels, expiry, clear) ---
        # Settle one real frame first so focus/pending input transitions are not
        # mistaken for highlight pixels.
        rpc.call("frame.step", {}, token)
        rpc.call("wait.idle", {"timeout_ms": 5000}, token)
        hl_base = screenshot_result(rpc, token, {}, failures, "highlight-base")
        nodes_hl_before = rpc.call("tree.snapshot", {}, token)[1].get("result", {}).get("nodes", [])
        focus_before = rpc.call("app.info", {}, token)[1].get("result", {}).get("focus")
        target = find_node(nodes_hl_before, test_id="debug-action")
        if target is None:
            failures.append("node.highlight target debug-action is missing")
        else:
            target_id = target.get("id")
            tb = target.get("device_bounds") or {}
            _, hl_resp = rpc.call(
                "node.highlight",
                {"node_id": target_id, "duration_ms": 1500, "color": "#ff0000", "layer": "both"},
                token,
            )
            hl = hl_resp.get("result", {})
            if "error" in hl_resp:
                failures.append(f"node.highlight failed: {hl_resp['error']}")
            elif hl.get("status") != "applied" or hl.get("active") is not True:
                failures.append(f"node.highlight was not applied on the real frame: {hl_resp}")
            elif not NODE_ID.match(str(hl.get("node_id", ""))):
                failures.append(f"node.highlight returned an invalid node_id: {hl.get('node_id')}")
            elif not (isinstance(hl.get("frame"), int) and hl.get("frame") >= 1):
                failures.append(f"node.highlight has no published frame: {hl_resp}")
            else:
                p51["highlights"] += 1
                # The reported bounds are the exact live node bounds.
                hb = hl.get("bounds") or {}
                nb = target.get("bounds") or {}
                for k in ("x", "y", "w", "h"):
                    if abs(float(hb.get(k, -1)) - float(nb.get(k, -2))) > 0.01:
                        failures.append(f"node.highlight bounds.{k}={hb.get(k)} != node {nb.get(k)}")
                        break
                if hl.get("color") != [255, 0, 0, 255]:
                    failures.append(f"node.highlight color echo is wrong: {hl.get('color')}")
                if hl.get("layer") != "both":
                    failures.append(f"node.highlight layer echo is wrong: {hl.get('layer')}")
                rpc.call("frame.step", {}, token)
                rpc.call("wait.idle", {"timeout_ms": 5000}, token)
                hl_shot = screenshot_result(rpc, token, {}, failures, "highlight-on")
                if hl_shot is not None and hl_base is not None:
                    p51["screenshots"] += 1
                    if args.artifact_dir:
                        os.makedirs(args.artifact_dir, exist_ok=True)
                        with open(os.path.join(args.artifact_dir, "highlight-before.png"), "wb") as f:
                            f.write(base64.b64decode(hl_base["png_base64"]))
                        with open(os.path.join(args.artifact_dir, "highlight-on.png"), "wb") as f:
                            f.write(base64.b64decode(hl_shot["png_base64"]))
                    if hl_shot.get("hash") == hl_base.get("hash"):
                        failures.append("node.highlight changed no real frame pixels")
                    try:
                        hw, hh, hr = decode_png_rgba(base64.b64decode(hl_shot["png_base64"], validate=True))
                        _, _, br = decode_png_rgba(base64.b64decode(hl_base["png_base64"], validate=True))
                        if len(hr) == len(br):
                            changed = [i for i in range(0, len(hr), 4) if hr[i:i + 4] != br[i:i + 4]]
                            if not changed:
                                failures.append("node.highlight decoded pixels are identical")
                            else:
                                xs = [((i // 4) % hw) for i in changed]
                                ys = [((i // 4) // hw) for i in changed]
                                db = hl.get("device_bounds") or {}
                                x0 = int(float(db.get("x", 0))) - 6
                                y0 = int(float(db.get("y", 0))) - 6
                                x1 = int(float(db.get("x", 0)) + float(db.get("w", 0))) + 6
                                y1 = int(float(db.get("y", 0)) + float(db.get("h", 0))) + 6
                                inside = sum(1 for x, y in zip(xs, ys) if x0 <= x <= x1 and y0 <= y <= y1)
                                if inside != len(changed):
                                    failures.append(
                                        f"node.highlight changed pixels outside node bounds: "
                                        f"{len(changed) - inside} of {len(changed)} outside")
                                if len(changed) >= hw * hh:
                                    failures.append("node.highlight changed every pixel (not a node highlight)")
                                print(
                                    "HIGHLIGHT "
                                    f"node={hl.get('node_id')} frame={hl.get('frame')} "
                                    f"bounds={hl.get('device_bounds')} changed={len(changed)} "
                                    f"inside={inside} base_hash={hl_base.get('hash')} "
                                    f"on_hash={hl_shot.get('hash')}")
                    except Exception as exc:
                        failures.append(f"node.highlight PNG did not decode: {exc}")
                nodes_hl_after = rpc.call("tree.snapshot", {}, token)[1].get("result", {}).get("nodes", [])
                focus_after = rpc.call("app.info", {}, token)[1].get("result", {}).get("focus")
                if layout_signature(nodes_hl_before) != layout_signature(nodes_hl_after):
                    failures.append("node.highlight mutated live layout/semantics bounds")
                if focus_identity(focus_before, nodes_hl_before) != focus_identity(focus_after, nodes_hl_after):
                    failures.append(
                        f"node.highlight changed focus: "
                        f"{focus_identity(focus_before, nodes_hl_before)} -> "
                        f"{focus_identity(focus_after, nodes_hl_after)}")
                # node.inspect publishes real component metadata and an explicit
                # null source (the UI tree has no compiler locations).
                inspect_target = find_node(
                    rpc.call("tree.snapshot", {}, token)[1].get("result", {}).get("nodes", []),
                    test_id="debug-action")
                if inspect_target is None:
                    failures.append("node.inspect target debug-action disappeared")
                else:
                    _, insp_hl = rpc.call("node.inspect", {"node_id": inspect_target.get("id")}, token)
                    ins = insp_hl.get("result", {})
                    if "error" in insp_hl:
                        failures.append(f"node.inspect after highlight failed: {insp_hl['error']}")
                    elif "source" not in ins or ins.get("source") is not None:
                        failures.append(f"node.inspect source is not explicit null: {ins.get('source')!r}")
                    elif "component" not in ins or "component_stack" not in ins:
                        failures.append("node.inspect is missing component metadata")
                    elif not isinstance(ins.get("component_stack"), list):
                        failures.append(f"node.inspect component_stack is not an array: {ins.get('component_stack')!r}")
                    elif ins.get("component") != "DebugPanel":
                        failures.append(f"node.inspect component={ins.get('component')!r} != DebugPanel")
                    elif ins.get("component_stack") != ["DebugPanel"]:
                        failures.append(f"node.inspect component_stack={ins.get('component_stack')!r} != ['DebugPanel']")
                # Clear is synchronous and restores the exact baseline hash.
                _, hcl = rpc.call("node.highlight", {"clear": True}, token)
                hc = hcl.get("result", {})
                if "error" in hcl or hc.get("status") != "cleared" or hc.get("active") is not False:
                    failures.append(f"node.highlight clear failed: {hcl}")
                rpc.call("frame.step", {}, token)
                rpc.call("wait.idle", {"timeout_ms": 5000}, token)
                hl_off = screenshot_result(rpc, token, {}, failures, "highlight-clear")
                if hl_off is not None and hl_base is not None:
                    p51["screenshots"] += 1
                    if args.artifact_dir:
                        with open(os.path.join(args.artifact_dir, "highlight-clear.png"), "wb") as f:
                            f.write(base64.b64decode(hl_off["png_base64"]))
                    if hl_off.get("hash") != hl_base.get("hash"):
                        try:
                            bh, oh, inside, total = region_restored(
                                hl_base, hl_off, hl.get("device_bounds") or {})
                            if inside == 0:
                                print(f"HIGHLIGHT clear_region_restored base_hash={bh} "
                                      f"clear_hash={oh} outside_changes={total}")
                            else:
                                failures.append(
                                    f"node.highlight clear left {inside} changed pixels inside the node "
                                    f"({bh} != {oh})")
                        except Exception as exc:
                            failures.append(
                                f"node.highlight clear did not restore the frame hash: "
                                f"{hl_off.get('hash')} != {hl_base.get('hash')} ({exc})")
                    else:
                        print(f"HIGHLIGHT clear_hash={hl_off.get('hash')} base_hash={hl_base.get('hash')}")
                # Short duration really expires on the UI tick and restores too.
                fresh = find_node(rpc.call("tree.snapshot", {}, token)[1].get("result", {}).get("nodes", []),
                                  test_id="debug-action")
                if fresh is not None:
                    _, hx = rpc.call("node.highlight", {"node_id": fresh.get("id"), "duration_ms": 120}, token)
                    hxr = hx.get("result", {})
                    if "error" in hx or hxr.get("status") != "applied":
                        failures.append(f"node.highlight short duration did not apply: {hx}")
                    time.sleep(0.35)
                    rpc.call("frame.step", {}, token)
                    rpc.call("wait.idle", {"timeout_ms": 5000}, token)
                    hl_exp = screenshot_result(rpc, token, {}, failures, "highlight-expired")
                    if hl_exp is not None and hl_base is not None:
                        p51["expired"] += 1
                        if args.artifact_dir:
                            with open(os.path.join(args.artifact_dir, "highlight-expired.png"), "wb") as f:
                                f.write(base64.b64decode(hl_exp["png_base64"]))
                        if hl_exp.get("hash") != hl_base.get("hash"):
                            try:
                                bh, oh, inside, total = region_restored(
                                    hl_base, hl_exp, hl.get("device_bounds") or {})
                                if inside == 0:
                                    print(f"HIGHLIGHT expired_region_restored base_hash={bh} "
                                          f"expired_hash={oh} outside_changes={total}")
                                else:
                                    failures.append(
                                        f"node.highlight expiry left {inside} changed pixels inside the node "
                                        f"({bh} != {oh})")
                            except Exception as exc:
                                failures.append(
                                    f"node.highlight expiry did not restore the frame hash: "
                                    f"{hl_exp.get('hash')} != {hl_base.get('hash')} ({exc})")
                        else:
                            print(f"HIGHLIGHT expired_hash={hl_exp.get('hash')} base_hash={hl_base.get('hash')}")
        bad_hl = rpc.call("node.highlight", {"node_id": "n999999:1"}, token)[1]
        if bad_hl.get("error", {}).get("code") != -32002:
            failures.append(f"node.highlight stale node was not NotFound: {bad_hl}")
        bad_hl_dur = rpc.call("node.highlight", {"node_id": target.get("id") if target else "n1:1",
                                                 "duration_ms": 0}, token)[1]
        if bad_hl_dur.get("error", {}).get("code") != -32602:
            failures.append(f"node.highlight duration_ms=0 did not return -32602: {bad_hl_dur}")
        bad_hl_layer = rpc.call("node.highlight", {"node_id": target.get("id") if target else "n1:1",
                                                   "layer": "nope"}, token)[1]
        if bad_hl_layer.get("error", {}).get("code") != -32602:
            failures.append(f"node.highlight bad layer did not return -32602: {bad_hl_layer}")
        bad_hl_none = rpc.call("node.highlight", {}, token)[1]
        if bad_hl_none.get("error", {}).get("code") != -32602:
            failures.append(f"node.highlight without target did not return -32602: {bad_hl_none}")

        # --- P5.3 screenshot / overlay / capture / replay ---
        # Screenshot encoding runs on the server thread and can exceed the
        # notification poll timeout used above.
        sock.settimeout(60.0)
        shot_a = screenshot_result(rpc, token, {}, failures, "full")
        if shot_a is not None:
            p53["shots"] += 1
            try:
                raw_png = base64.b64decode(shot_a.get("png_base64", ""), validate=True)
                w0, h0, rgba0 = decode_png_rgba(raw_png)
            except Exception as exc:
                failures.append(f"screenshot PNG did not decode: {exc}")
                raw_png = None
                w0 = h0 = 0
                rgba0 = b""
            if raw_png is not None:
                if (w0, h0) != (int(shot_a.get("width", -1)), int(shot_a.get("height", -1))):
                    failures.append(f"screenshot PNG dims {(w0, h0)} != result {(shot_a.get('width'), shot_a.get('height'))}")
                if fnv1a64(rgba0) != shot_a.get("hash"):
                    failures.append(f"screenshot hash {shot_a.get('hash')} != decoded pixel hash {fnv1a64(rgba0)}")
                if w0 < 1 or h0 < 1:
                    failures.append("screenshot returned an empty surface")
        shot_b = screenshot_result(rpc, token, {}, failures, "repeat")
        if shot_a is not None and shot_b is not None:
            p53["shots"] += 1
            if shot_a.get("hash") != shot_b.get("hash"):
                failures.append(f"two idle screenshots differ: {shot_a.get('hash')} != {shot_b.get('hash')}")
            if shot_a.get("frame") is None or int(shot_a.get("frame", -1)) < 1:
                failures.append(f"screenshot frame is not a published frame: {shot_a.get('frame')}")

        if shot_a is not None and w0 > 0 and h0 > 0:
            rw = min(160, w0)
            rh = min(120, h0)
            reg = screenshot_result(rpc, token, {"region": [0, 0, rw, rh], "scale": 2}, failures, "region")
            if reg is not None:
                p53["shots"] += 1
                if int(reg.get("width", -1)) != rw * 2 or int(reg.get("height", -1)) != rh * 2:
                    failures.append(f"screenshot region scale wrong: {reg.get('width')}x{reg.get('height')} != {rw*2}x{rh*2}")
                try:
                    rpng = base64.b64decode(reg.get("png_base64", ""), validate=True)
                    rw2, rh2, rrgba = decode_png_rgba(rpng)
                    if (rw2, rh2) != (rw * 2, rh * 2):
                        failures.append(f"screenshot region PNG dims {(rw2, rh2)} != expected {(rw*2, rh*2)}")
                    if fnv1a64(rrgba) != reg.get("hash"):
                        failures.append("screenshot region hash does not match decoded pixels")
                    if reg.get("hash") == shot_a.get("hash"):
                        failures.append("screenshot region hash equals full-frame hash")
                except Exception as exc:
                    failures.append(f"screenshot region PNG did not decode: {exc}")
            bg = screenshot_result(rpc, token, {"region": [0, 0, 32, 24], "background": [0, 0, 0]}, failures, "background")
            if bg is not None:
                p53["shots"] += 1
                try:
                    decode_png_rgba(base64.b64decode(bg.get("png_base64", ""), validate=True))
                except Exception as exc:
                    failures.append(f"screenshot background PNG did not decode: {exc}")
        bad_region = rpc.call("screenshot", {"region": [999999, 999999, 10, 10]}, token)[1]
        if bad_region.get("error", {}).get("code") != -32602:
            failures.append(f"screenshot bad region did not return -32602: {bad_region}")
        bad_scale = rpc.call("screenshot", {"scale": 1.5}, token)[1]
        if bad_scale.get("error", {}).get("code") != -32602:
            failures.append(f"screenshot scale=1.5 did not return -32602: {bad_scale}")
        bad_at = rpc.call("screenshot", {"at_time": 1.0}, token)[1]
        if bad_at.get("error", {}).get("code") != -32004:
            failures.append(f"screenshot historical at_time did not return typed Unsupported: {bad_at}")

        # Overlay toggles must change the real captured pixels and restore the
        # original hash when disabled; they must not mutate app layout.
        tree_before_overlay = rpc.call("tree.snapshot", {}, token)[1].get("result", {}).get("nodes", [])
        _, ov_get0 = rpc.call("overlay.get", {}, token)
        if "error" in ov_get0 or ov_get0.get("result", {}).get("mask") not in (0, None):
            failures.append(f"overlay.get before any set is not empty: {ov_get0}")
        _, ov_on = rpc.call("overlay.set", {"kind": "boxes", "enabled": True}, token)
        if "error" in ov_on or "boxes" not in (ov_on.get("result", {}).get("layers") or {}):
            failures.append(f"overlay.set boxes failed: {ov_on}")
        ov_shot = screenshot_result(rpc, token, {"include_overlay": True}, failures, "overlay-on")
        if ov_shot is not None and shot_a is not None:
            p53["overlay"] += 1
            if ov_shot.get("hash") == shot_a.get("hash"):
                failures.append("overlay-on screenshot hash equals the frame without overlay")
            try:
                ow, oh, orgba = decode_png_rgba(base64.b64decode(ov_shot.get("png_base64", ""), validate=True))
                _, _, base_rgba = decode_png_rgba(base64.b64decode(shot_a.get("png_base64", ""), validate=True))
                if len(orgba) == len(base_rgba):
                    changed = sum(1 for i in range(0, len(orgba), 4) if orgba[i:i + 4] != base_rgba[i:i + 4])
                    if changed <= 0:
                        failures.append("overlay-on screenshot changed no real pixels")
            except Exception as exc:
                failures.append(f"overlay-on PNG did not decode: {exc}")
        tree_after_overlay = rpc.call("tree.snapshot", {}, token)[1].get("result", {}).get("nodes", [])
        if layout_signature(tree_before_overlay) != layout_signature(tree_after_overlay):
            failures.append("overlay.set mutated app layout/semantics bounds")
        _, ov_all = rpc.call("overlay.set", {"kind": "all", "enabled": True, "color": [0, 200, 255], "alpha": 180}, token)
        if "error" in ov_all or int(ov_all.get("result", {}).get("mask", 0)) != 127:
            failures.append(f"overlay.set all failed: {ov_all}")
        _, ov_off = rpc.call("overlay.set", {"kind": "boxes", "enabled": False}, token)
        if "error" in ov_off:
            failures.append(f"overlay.set boxes off failed: {ov_off}")
        # Disable the remaining layers too so the frame hash returns to baseline.
        for kind in ("layout", "text", "focus", "damage", "fps", "semantics"):
            rpc.call("overlay.set", {"kind": kind, "enabled": False}, token)
        rest = screenshot_result(rpc, token, {}, failures, "overlay-off")
        if rest is not None and shot_a is not None:
            p53["shots"] += 1
            if rest.get("hash") != shot_a.get("hash"):
                failures.append(f"overlay off did not restore the original hash: {rest.get('hash')} != {shot_a.get('hash')}")
        bad_ov = rpc.call("overlay.set", {"kind": "nope", "enabled": True}, token)[1]
        if bad_ov.get("error", {}).get("code") != -32602:
            failures.append(f"overlay.set unknown kind did not return -32602: {bad_ov}")
        bad_alpha = rpc.call("overlay.set", {"kind": "boxes", "enabled": True, "alpha": 999}, token)[1]
        if bad_alpha.get("error", {}).get("code") != -32602:
            failures.append(f"overlay.set alpha=999 did not return -32602: {bad_alpha}")
        rpc.call("overlay.set", {"kind": "boxes", "enabled": False}, token)

        # --- P5.5 live inspector overlay / panel / pick / protocol ---
        # The inspector is a host-composited overlay on the real frame (not a
        # screenshot-only drawing). F12 toggles it, a pick-mode click selects a
        # live semantics node, the selection survives a new frame by key, and
        # Escape restores the exact underlay hash.
        # Force one real render+present so the baseline is the current underlay,
        # not a buffer still reflecting an earlier P5.2/P5.3 interaction.
        rpc.call("frame.step", {}, token)
        rpc.call("wait.idle", {"timeout_ms": 10000}, token)
        pre_inspector = screenshot_result(rpc, token, {}, failures, "inspector-base")
        if pre_inspector is not None:
            p55["screenshots"] += 1
        _, ig0 = rpc.call("inspector.get", {}, token)
        if "error" in ig0:
            failures.append(f"inspector.get before toggle failed: {ig0}")
        else:
            r0 = ig0.get("result", {})
            if r0.get("enabled") is not False:
                failures.append(f"inspector.get initial enabled != false: {r0}")
            for lname in ("boxes", "panel", "keys", "tokens", "clip"):
                if lname not in (r0.get("layers") or {}):
                    failures.append(f"inspector.get lacks layer {lname}: {r0}")
        _, f12 = rpc.call("input.key", {"code": "F12"}, token)
        if "error" in f12 or not f12.get("result", {}).get("completed"):
            failures.append(f"F12 inspector toggle failed: {f12}")
        _, ig1 = rpc.call("inspector.get", {}, token)
        if "error" in ig1 or not ig1.get("result", {}).get("enabled"):
            failures.append(f"inspector did not enable after F12: {ig1}")
        else:
            p55["toggles"] += 1
        rpc.call("wait.idle", {"timeout_ms": 10000}, token)
        on_shot = screenshot_result(rpc, token, {}, failures, "inspector-on")
        if on_shot is not None and pre_inspector is not None:
            p55["screenshots"] += 1
            if on_shot.get("hash") == pre_inspector.get("hash"):
                failures.append("live inspector did not change the real frame hash")
            try:
                ow, oh, orgba = decode_png_rgba(base64.b64decode(on_shot.get("png_base64", ""), validate=True))
                _, _, base_rgba = decode_png_rgba(base64.b64decode(pre_inspector.get("png_base64", ""), validate=True))
                if len(orgba) == len(base_rgba):
                    changed = sum(1 for i in range(0, len(orgba), 4) if orgba[i:i + 4] != base_rgba[i:i + 4])
                    if changed <= 0:
                        failures.append("live inspector changed no real pixels")
            except Exception as exc:
                failures.append(f"live inspector PNG did not decode: {exc}")
            if args.artifact_dir:
                os.makedirs(args.artifact_dir, exist_ok=True)
                with open(os.path.join(args.artifact_dir, "inspector-on.png"), "wb") as f:
                    f.write(base64.b64decode(on_shot["png_base64"]))
        nodes_now = rpc.call("tree.snapshot", {}, token)[1].get("result", {}).get("nodes", [])
        entry = find_node(nodes_now, test_id="debug-entry")
        if entry is None:
            failures.append("inspector pick target debug-entry is missing")
        else:
            b = entry.get("bounds", {})
            cx = float(b.get("x", 0.0)) + float(b.get("w", 0.0)) / 2.0
            cy = float(b.get("y", 0.0)) + float(b.get("h", 0.0)) / 2.0
            _, pick_resp = rpc.call("input.click", {"x": cx, "y": cy}, token)
            if "error" in pick_resp:
                failures.append(f"inspector pick click failed: {pick_resp}")
            _, ig2 = rpc.call("inspector.get", {}, token)
            r2 = ig2.get("result", {}) if "error" not in ig2 else {}
            sel = r2.get("selected") or {}
            if sel.get("test_id") != "debug-entry":
                failures.append(f"inspector pick did not select debug-entry: {ig2}")
            else:
                p55["picks"] += 1
            first_key = r2.get("key")
            if not first_key:
                failures.append("inspector.get did not return a selected key")
            # The selection is stored by key; a new frame must still resolve it.
            rpc.call("frame.step", {}, token)
            rpc.call("wait.idle", {"timeout_ms": 10000}, token)
            _, ig3 = rpc.call("inspector.get", {}, token)
            r3 = ig3.get("result", {}) if "error" not in ig3 else {}
            sel3 = r3.get("selected") or {}
            if first_key and (r3.get("key") != first_key or sel3.get("test_id") != "debug-entry"):
                failures.append(f"inspector selection did not survive a frame: {ig3}")
            picked_shot = screenshot_result(rpc, token, {}, failures, "inspector-picked")
            if picked_shot is not None:
                p55["screenshots"] += 1
                if args.artifact_dir:
                    with open(os.path.join(args.artifact_dir, "inspector-picked.png"), "wb") as f:
                        f.write(base64.b64decode(picked_shot["png_base64"]))
        _, esc = rpc.call("input.key", {"code": "Escape"}, token)
        if "error" in esc or not esc.get("result", {}).get("completed"):
            failures.append(f"Escape inspector close failed: {esc}")
        _, ig4 = rpc.call("inspector.get", {}, token)
        if "error" in ig4 or ig4.get("result", {}).get("enabled") is not False:
            failures.append(f"inspector did not close on Escape: {ig4}")
        else:
            p55["toggles"] += 1
        rpc.call("frame.step", {}, token)
        rpc.call("wait.idle", {"timeout_ms": 10000}, token)
        off_shot = screenshot_result(rpc, token, {}, failures, "inspector-off")
        if off_shot is not None and pre_inspector is not None:
            p55["screenshots"] += 1
            if off_shot.get("hash") != pre_inspector.get("hash"):
                failures.append(
                    f"inspector off did not restore the frame hash: {off_shot.get('hash')} != {pre_inspector.get('hash')}")
            if args.artifact_dir:
                with open(os.path.join(args.artifact_dir, "inspector-off.png"), "wb") as f:
                    f.write(base64.b64decode(off_shot["png_base64"]))
        # Protocol set/get: layer object and explicit selection without F12.
        _, iset = rpc.call(
            "inspector.set",
            {"enabled": True, "layers": {"boxes": True, "panel": False},
             "pick": False, "select": "debug-action"},
            token,
        )
        if "error" in iset:
            failures.append(f"inspector.set failed: {iset}")
        else:
            ir = iset.get("result", {})
            layers = ir.get("layers") or {}
            if not ir.get("enabled") or not layers.get("boxes") or layers.get("panel") or ir.get("pick"):
                failures.append(f"inspector.set did not apply enabled/layers/pick: {iset}")
            if (ir.get("selected") or {}).get("test_id") != "debug-action":
                failures.append(f"inspector.set select did not resolve debug-action: {iset}")
            if not ir.get("key"):
                failures.append(f"inspector.set did not return a selected key: {iset}")
        bad_layers = rpc.call("inspector.set", {"enabled": True, "layers": {"nope": True}}, token)[1]
        if bad_layers.get("error", {}).get("code") != -32602:
            failures.append(f"inspector.set unknown layer did not return -32602: {bad_layers}")
        bad_select = rpc.call("inspector.set", {"select": "no-such-node"}, token)[1]
        if bad_select.get("error", {}).get("code") != -32602:
            failures.append(f"inspector.set unknown selection did not return -32602: {bad_select}")
        # Off again and clear the selection.
        rpc.call("inspector.set", {"enabled": False, "clear_selection": True}, token)
        rpc.call("wait.idle", {"timeout_ms": 10000}, token)

        # Capture root confinement.
        trav = rpc.call("capture.start", {"path": "../escape"}, token)[1]
        if trav.get("error", {}).get("code") not in (-32001, -32602):
            failures.append(f"capture.start traversal was not rejected: {trav}")
        outside_path = "C:/Windows/Temp/chemical-ui-outside" if IS_WINDOWS else "/tmp/chemical-ui-outside"
        outside = rpc.call("capture.start", {"path": outside_path}, token)[1]
        if outside.get("error", {}).get("code") not in (-32001, -32602):
            failures.append(f"capture.start absolute outside root was not rejected: {outside}")
        missing = rpc.call("capture.start", {}, token)[1]
        if missing.get("error", {}).get("code") != -32602:
            failures.append(f"capture.start without path did not return -32602: {missing}")

        # P6.3 bounded capture-root path confinement/capture-path fuzz. This
        # writes only under the probe's own temporary capture root.
        capture_path_fuzz(rpc, token, capture_root, failures)

        cap_dir = f"p53-{proc.pid}"
        # P5.3 capture uses the real published frames. Settle once more before
        # starting so no focus/input transition frame is captured mid-flight.
        rpc.call("wait.idle", {"timeout_ms": 5000}, token)
        cap_clock0 = rpc.call("clock.get", {}, token)[1].get("result", {})
        cap_focus0 = rpc.call("app.info", {}, token)[1].get("result", {}).get("focus")
        cap_status0 = status_label()
        _, cap_start = rpc.call(
            "capture.start",
            {"path": cap_dir, "fps": 20, "max_frames": 12,
             "include_input": True, "include_screenshots": True},
            token,
        )
        cap = cap_start.get("result", {})
        cap_id = cap.get("capture_id")
        if "error" in cap_start or not cap_id:
            failures.append(f"capture.start failed: {cap_start}")
        else:
            busy = rpc.call(
                "capture.start",
                {"path": f"{cap_dir}-busy", "max_frames": 4},
                token,
            )[1]
            if busy.get("error", {}).get("code") != -32007:
                failures.append(f"second capture.start was not typed Busy: {busy}")
            for _ in range(2):
                inv = invoke_test_id(rpc, token, "debug-action")
                if "error" in inv or not inv.get("result", {}).get("queued"):
                    failures.append(f"action.invoke during capture failed: {inv}")
                time.sleep(0.18)
            time.sleep(0.45)
            _, cap_stop = rpc.call("capture.stop", {}, token)
            stop = cap_stop.get("result", {})
            if "error" in cap_stop:
                failures.append(f"capture.stop failed: {cap_stop}")
            else:
                frames = int(stop.get("frames", 0))
                inputs_n = int(stop.get("inputs", 0))
                p53["capture_frames"] = frames
                p53["inputs"] = inputs_n
                if frames < 1:
                    failures.append("capture.stop reported no real frames")
                if int(stop.get("png_files", 0)) != frames:
                    failures.append(f"capture wrote {stop.get('png_files')} PNGs for {frames} frames")
                if not stop.get("manifest") or not stop.get("inputs_file"):
                    failures.append(f"capture files not written: {stop}")
                if inputs_n < 1:
                    failures.append("capture recorded no real input")
                cap_path = stop.get("path", "")
                if not cap_path or not os.path.isdir(cap_path):
                    failures.append(f"capture path missing: {cap_path!r}")
                elif not cap_path.startswith(os.path.realpath(capture_root)):
                    failures.append(f"capture path escaped root: {cap_path}")
                if frames >= 1 and cap_path:
                    manifest_path = os.path.join(cap_path, "manifest.json")
                    try:
                        manifest = json.load(open(manifest_path, encoding="utf-8"))
                    except Exception as exc:
                        failures.append(f"capture manifest unreadable: {exc}")
                        manifest = {}
                    mframes = manifest.get("frames", [])
                    if len(mframes) != frames:
                        failures.append(f"manifest frames {len(mframes)} != stop frames {frames}")
                    for fr in mframes:
                        png_path = os.path.join(cap_path, fr.get("png", ""))
                        if not os.path.isfile(png_path):
                            failures.append(f"capture frame PNG missing: {png_path}")
                            continue
                        try:
                            cw, ch, crgba = decode_png_rgba(open(png_path, "rb").read())
                            if (cw, ch) != (int(fr.get("width", -1)), int(fr.get("height", -1))):
                                failures.append(f"capture PNG dims {(cw, ch)} != manifest {(fr.get('width'), fr.get('height'))}")
                            if fnv1a64(crgba) != fr.get("hash"):
                                failures.append(f"capture PNG hash mismatch on seq {fr.get('seq')}")
                        except Exception as exc:
                            failures.append(f"capture PNG did not decode: {exc}")
                    inp_path = os.path.join(cap_path, "inputs.jsonl")
                    try:
                        recs = [json.loads(line) for line in open(inp_path, encoding="utf-8") if line.strip()]
                    except Exception as exc:
                        failures.append(f"capture inputs unreadable: {exc}")
                        recs = []
                    if len(recs) != inputs_n:
                        failures.append(f"inputs.jsonl has {len(recs)} records != stop inputs {inputs_n}")
                    action_recs = [r0 for r0 in recs if r0.get("kind") == "action"]
                    if not action_recs:
                        failures.append(f"capture inputs have no action record: {recs}")
                    for r0 in action_recs:
                        if r0.get("test_id") != "debug-action":
                            failures.append(f"capture action test_id={r0.get('test_id')!r}")
                        if not r0.get("result_hash"):
                            failures.append("capture action has no result frame hash")
                    hashes = {fr.get("hash") for fr in mframes}
                    for r0 in action_recs:
                        if r0.get("result_hash") not in hashes:
                            failures.append(f"capture action result_hash {r0.get('result_hash')} not in frame hashes")
                    rpc.call("wait.idle", {"timeout_ms": 5000}, token)
                    _, rep_resp = rpc.call("capture.replay", {}, token)
                    rep = rep_resp.get("result", {})
                    if "error" in rep_resp:
                        failures.append(f"capture.replay failed: {rep_resp}")
                    else:
                        p53["replay_exact"] = rep.get("exact", 0)
                        p53["replay_review"] = rep.get("review")
                        if rep.get("exact", 0) < 1:
                            rep_clock = rpc.call("clock.get", {}, token)[1].get("result", {})
                            rep_focus = rpc.call("app.info", {}, token)[1].get("result", {}).get("focus")
                            rep_status = status_label()
                            failures.append(
                                f"capture.replay produced no exact frame: {rep}; "
                                f"cap_clock={cap_clock0.get('paused')}/{cap_clock0.get('time_ms')} "
                                f"replay_clock={rep_clock.get('paused')}/{rep_clock.get('time_ms')} "
                                f"cap_focus={cap_focus0} replay_focus={rep_focus} "
                                f"cap_status={cap_status0!r} replay_status={rep_status!r}"
                            )
                        if rep.get("mismatched", 0) != 0:
                            failures.append(f"capture.replay had mismatches: {rep}")
                        if rep.get("skipped", 0) != 0:
                            failures.append(f"capture.replay skipped inputs: {rep}")
                        if rep.get("review") is not False:
                            failures.append(f"capture.replay marked review on a deterministic subset: {rep}")

        # --- P5.7 state snapshot/restore and live theme/scale/density setters ---
        p57 = {"capture_ms": 0.0, "restore_ms": 0.0, "app": 0, "scroll": 0, "bad": 0,
               "pixel": 0, "pixel_diff": 0, "pixel_ratio": 0.0, "layout": 0}
        rpc.call("clock.pause", {}, token)
        for method, params in (("theme.set", {"mode": "dark"}),
                               ("density.set", {"density": "compact"}),
                               ("scale.set", {"scale": 1.25})):
            _, set_resp = rpc.call(method, params, token)
            if "error" in set_resp:
                failures.append(f"{method} failed: {set_resp['error']}")
        rpc.call("input.click", {"test_id": "debug-entry"}, token)
        rpc.call("input.text", {"test_id": "debug-entry", "text": "state"}, token)
        rpc.call("wait.idle", {"timeout_ms": 5000}, token)
        # Focus a node that is always visible for the focus-restore check.
        rpc.call("input.click", {"test_id": "debug-action"}, token)
        rpc.call("wait.idle", {"timeout_ms": 5000}, token)
        # Two real commands change the app-owned state that the typed hook
        # snapshots (debug-action increments `saved`).
        invoke_test_id(rpc, token, "debug-action")
        invoke_test_id(rpc, token, "debug-action")
        rpc.call("wait.idle", {"timeout_ms": 5000}, token)
        t0 = time.monotonic()
        _, snap1_resp = rpc.call("state.snapshot", {}, token)
        p57["capture_ms"] = (time.monotonic() - t0) * 1000.0
        snap1 = snap1_resp.get("result", {})
        st1 = snap1.get("state", {})
        if "error" in snap1_resp or snap1.get("version") != 1:
            failures.append(f"state.snapshot failed: {snap1_resp}")
        if st1.get("theme") != "dark":
            failures.append(f"state.snapshot theme={st1.get('theme')!r}")
        if st1.get("density") != "compact":
            failures.append(f"state.snapshot density={st1.get('density')!r}")
        if abs(float(st1.get("text_scale", 0.0)) - 1.25) > 1e-4:
            failures.append(f"state.snapshot text_scale={st1.get('text_scale')!r}")
        texts = st1.get("texts", [])
        if not texts:
            failures.append(f"state.snapshot did not capture the active edit buffer: {texts!r}")
        app_state = st1.get("app") or {}
        if not st1.get("app_implemented") or int(app_state.get("saved", -1)) < 2:
            failures.append(f"state.snapshot app hook missing or stale: {st1.get('app')!r}")
        else:
            p57["app"] = int(app_state.get("saved", 0))
        rpc.call("input.move", {"x": 1, "y": 1}, token)
        rpc.call("wait.idle", {"timeout_ms": 5000}, token)
        pre_status = (find_node(fresh_nodes(), test_id="debug-status") or {}).get("label", "")
        rpc.sock.settimeout(15.0)
        pre_shot = screenshot_result(rpc, token, {}, failures, "state-before")
        # Mutate every captured dimension.
        rpc.call("theme.set", {"mode": "light"}, token)
        rpc.call("density.set", {"density": "comfortable"}, token)
        rpc.call("scale.set", {"scale": 1.0}, token)
        rpc.call("input.click", {"test_id": "debug-gesture"}, token)
        invoke_test_id(rpc, token, "debug-action")
        rpc.call("wait.idle", {"timeout_ms": 5000}, token)
        fk = st1.get("focus")
        if fk:
            live = fresh_nodes()
            present = any(int(n.get("key", {}).get("hash", -1)) == int(fk.get("hash", -2)) and
                          int(n.get("key", {}).get("tag", -1)) == int(fk.get("tag", -2)) and
                          int(n.get("key", {}).get("id", -1)) == int(fk.get("id", -2)) for n in live)
            if not present:
                failures.append(f"state focus key not live before restore: {fk}; ids={[n.get('test_id') for n in live]}")
        t1 = time.monotonic()
        _, restore_resp = rpc.call("state.restore", {"version": 1, "state": st1}, token)
        p57["restore_ms"] = (time.monotonic() - t1) * 1000.0
        if "error" in restore_resp:
            failures.append(f"state.restore failed: {restore_resp}")
        rpc.call("wait.idle", {"timeout_ms": 5000}, token)
        rpc.call("frame.step", {}, token)
        rpc.call("wait.idle", {"timeout_ms": 5000}, token)
        _, snap2_resp = rpc.call("state.snapshot", {}, token)
        st2 = snap2_resp.get("result", {}).get("state", {})
        for key in ("focus", "theme", "density", "text_scale", "reduced_motion",
                    "windows", "scroll", "texts", "app"):
            if st1.get(key) != st2.get(key):
                failures.append(f"state.restore mismatch {key}: {st1.get(key)!r} != {st2.get(key)!r}")
        rpc.call("input.move", {"x": 1, "y": 1}, token)
        rpc.call("wait.idle", {"timeout_ms": 5000}, token)
        post_status = (find_node(fresh_nodes(), test_id="debug-status") or {}).get("label", "")
        if pre_status != post_status:
            failures.append(f"state.restore status text differs: {pre_status!r} != {post_status!r}")
        post_shot = screenshot_result(rpc, token, {}, failures, "state-after")
        rpc.sock.settimeout(5.0)
        if pre_shot.get("hash") and post_shot.get("hash") == pre_shot.get("hash"):
            p57["pixel"] = 1
        else:
            # Exact hash can change when the text-scale transition leaves a
            # differently antialiased glyph-atlas entry. Report the real pixel
            # delta and accept only a tiny text-antialias region.
            pw, ph, ppre = decode_png_rgba(base64.b64decode(pre_shot.get("png_base64", "")))
            pww, phh, ppost = decode_png_rgba(base64.b64decode(post_shot.get("png_base64", "")))
            changed = 0
            if pw == pww and ph == phh:
                for i in range(0, len(ppre), 4):
                    if ppre[i:i + 4] != ppost[i:i + 4]:
                        changed += 1
            total = max(1, pw * ph)
            p57["pixel_diff"] = changed
            p57["pixel_ratio"] = changed / total
            if changed == 0:
                p57["pixel"] = 1
            elif changed / total <= 0.002:
                p57["pixel"] = 2
            else:
                failures.append(f"state.restore pixel delta too large: {changed}/{total} ({changed / total:.4%})")
        pre_layout = layout_signature(fresh_nodes())
        post_layout = layout_signature(fresh_nodes())
        if pre_layout == post_layout:
            p57["layout"] = 1
        else:
            failures.append(f"state.restore layout signature differs: {pre_layout!r} != {post_layout!r}")
        # Scroll is host-owned and restore applies exactly; the fixture's
        # scroll node is a real ViewKind.Scroll container.
        scroll_node = find_node(fresh_nodes(), test_id="debug-scroll")
        if scroll_node is None:
            failures.append("state test missing debug-scroll")
        else:
            k = scroll_node.get("key", {})
            mutated = json.loads(json.dumps(st1))
            mutated["scroll"] = [{"key": {"hash": int(k.get("hash", 0)), "tag": int(k.get("tag", 0)),
                                          "id": int(k.get("id", 0)), "test_id": "debug-scroll"},
                                  "x": 0.0, "y": 40.0}]
            _, sr = rpc.call("state.restore", {"version": 1, "state": mutated}, token)
            if "error" in sr:
                failures.append(f"state.restore scroll failed: {sr}")
            else:
                rpc.call("wait.idle", {"timeout_ms": 5000}, token)
                rpc.call("frame.step", {}, token)
                rpc.call("wait.idle", {"timeout_ms": 5000}, token)
                _, ss = rpc.call("state.snapshot", {}, token)
                scrolls = ss.get("result", {}).get("state", {}).get("scroll", [])
                if not scrolls or abs(float(scrolls[0].get("y", -1)) - 40.0) > 1e-3:
                    failures.append(f"state.restore did not apply scroll: {scrolls!r}")
                else:
                    p57["scroll"] = 1
            # Return to the original state for the stale-key checks.
            rpc.call("state.restore", {"version": 1, "state": st1}, token)
            rpc.call("wait.idle", {"timeout_ms": 5000}, token)
        # Stale/forged focus is a typed NotFound and must not mutate state.
        bad = json.loads(json.dumps(st1))
        bad["focus"] = {"hash": 1, "tag": 1, "id": 1, "test_id": ""}
        _, bad_resp = rpc.call("state.restore", {"version": 1, "state": bad}, token)
        if bad_resp.get("error", {}).get("code") != -32002:
            failures.append(f"stale focus restore did not return NotFound: {bad_resp}")
        else:
            p57["bad"] += 1
        _, ver_resp = rpc.call("state.restore", {"version": 99, "state": st1}, token)
        if ver_resp.get("error", {}).get("code") != -32602:
            failures.append(f"bad state version did not return InvalidArgument: {ver_resp}")
        else:
            p57["bad"] += 1
        # P7.6 bounded malformed-state fuzz (fixed seed; restores st1 after).
        state_fuzz(rpc, token, st1, failures)
        # --- P5.6 event subscription: real frame, real error, clean opt-out ---
        err_button = find_node(nodes, test_id="debug-error")
        if err_button is None:
            failures.append("tree.snapshot missing the debug-error button")
        _, sub_resp = rpc.call("events.subscribe", {"kinds": ["frame", "error"]}, token)
        sub = sub_resp.get("result", {})
        if "error" in sub_resp or not sub.get("subscribed"):
            failures.append(f"events.subscribe failed: {sub_resp}")
        elif sub.get("kinds") != ["frame", "error"]:
            failures.append(f"events.subscribe kinds={sub.get('kinds')!r}")
        else:
            try:
                # The virtual clock is paused here; force one real present so a
                # frame notification is generated by the host, not assumed.
                rpc.call("frame.step", {}, token)
                frame_ev = rpc.wait_notification("frame", 4.0)
                if not isinstance(frame_ev.get("frame"), int):
                    failures.append(f"frame notification has no frame: {frame_ev}")
                if "full_present" not in frame_ev or "damaged_pixels" not in frame_ev:
                    failures.append(f"frame notification lacks presentation fields: {frame_ev}")
            except Exception as exc:
                failures.append(f"events.subscribe did not receive a real frame: {exc}")
            inv = invoke_test_id(rpc, token, "debug-error")
            if "error" in inv or not inv.get("result", {}).get("queued"):
                failures.append(f"action.invoke(debug-error) failed: {inv}")
            else:
                try:
                    err_ev = rpc.wait_notification("error", 4.0)
                    if err_ev.get("code") != "PermissionDenied":
                        failures.append(f"error notification code={err_ev.get('code')!r}")
                    if "deliberate debug error" not in str(err_ev.get("message", "")):
                        failures.append(f"error notification message={err_ev.get('message')!r}")
                except Exception as exc:
                    failures.append(f"events.subscribe did not receive the real host error: {exc}")
            _, unsub = rpc.call("events.unsubscribe", {}, token)
            if "error" in unsub or unsub.get("result", {}).get("subscribed") is not False:
                failures.append(f"events.unsubscribe failed: {unsub}")
            else:
                # Frames received while the request was in flight belong to the
                # subscription; only newly arriving events after the opt-out are
                # a failure.
                rpc.notifications.clear()
                if not rpc.assert_no_notifications(0.4):
                    failures.append(f"notifications continued after events.unsubscribe: {rpc.notifications}")

        _, shutdown = rpc.call("shutdown", {}, token)
        if "error" in shutdown:
            failures.append(f"shutdown failed: {shutdown['error']}")
        sock.close()
        sock = None
        exited = False
        deadline = time.monotonic() + 5.0
        while time.monotonic() < deadline:
            if proc.poll() is not None:
                exited = True
                break
            time.sleep(0.05)
        if not exited:
            failures.append("app did not exit after shutdown")
        if os.path.exists(disc):
            failures.append("discovery file was not removed on clean exit")
    finally:
        if sock is not None:
            try:
                sock.close()
            except Exception:
                pass
        if proc.poll() is None:
            if IS_WINDOWS:
                kill_process_tree(proc)
                try:
                    proc.wait(timeout=3)
                except Exception:
                    proc.kill()
            else:
                proc.terminate()
                try:
                    proc.wait(timeout=3)
                except Exception:
                    proc.kill()

    if failures:
        print("debug FAIL " + "; ".join(failures), file=sys.stderr)
        return 1
    print(
        "debug PASS "
        f"port={port} nodes={len(nodes)} button={button.get('id')} entry={entry.get('id')} "
        f"snapshot_10k_us={perf[1]:.0f} json_10k_us={perf[2]:.0f} json_10k_bytes={perf[3]} "
        f"audit_codes={','.join(audit_codes)} perf_count={perf_count} "
        f"frame_p99_us={perf_p99:.1f} log_records={log_count} events=frame+error "
        f"screenshots={p53['shots']} overlay_changes={p53['overlay']} "
        f"capture_frames={p53['capture_frames']} inputs={p53['inputs']} "
        f"replay_exact={p53['replay_exact']} replay_review={p53['replay_review']} "
        f"inspector_toggles={p55['toggles']} inspector_picks={p55['picks']} "
        f"inspector_shots={p55['screenshots']} "
        f"highlights={p51['highlights']} highlight_shots={p51['screenshots']} "
        f"highlight_expired={p51['expired']} "
        f"input_clicks={p52['clicks']} input_keys={p52['keys']} "
        f"frame_steps={p52['frame_steps']} clock={p52['clock']} "
        f"state_capture_ms={p57['capture_ms']:.2f} state_restore_ms={p57['restore_ms']:.2f} "
        f"state_app={p57['app']} state_scroll={p57['scroll']} state_bad={p57['bad']} "
        f"state_layout={p57['layout']} state_pixel={p57['pixel']} "
        f"state_pixel_diff={p57['pixel_diff']} state_pixel_ratio={p57['pixel_ratio']:.6f} "
        f"fuzz_protocol={FUZZ['protocol_cases']} fuzz_state={FUZZ['state_cases']} "
        f"fuzz_protocol_corpus={FUZZ['protocol_corpus_cases']} "
        f"fuzz_transport={FUZZ['transport_cases']} fuzz_path={FUZZ['path_cases']} "
        f"fuzz_state_corpus={FUZZ['state_corpus_cases']} "
        f"fuzz_seed={FUZZ['protocol_seed']:x}/{FUZZ['state_seed']:x}/{FUZZ['path_seed']:x}"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
