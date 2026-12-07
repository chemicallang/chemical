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
import json
import os
import re
import socket
import select
import subprocess
import sys
import time

BLOCKED = 3
NODE_ID = re.compile(r"^n[0-9]+:[0-9]+$")


def blocked(msg):
    print(f"debug BLOCKED {msg}")
    return BLOCKED


def discovery_path(pid):
    base = os.environ.get("XDG_RUNTIME_DIR") or "/tmp"
    return os.path.join(base, f"chemical-ui-{pid}.json")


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
            self.send_raw(raw)
        return ident, json.loads(self.recv_line())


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


def main():
    parser = argparse.ArgumentParser(description="Real TCP probe for the Chemical UI debug server")
    parser.add_argument("--exe", required=True, help="built ui_debug_app executable")
    parser.add_argument("--timeout", type=float, default=20.0, help="startup/request timeout seconds")
    args = parser.parse_args()

    if not os.path.isfile(args.exe) or not os.access(args.exe, os.X_OK):
        print(f"debug FAIL executable not found or not executable: {args.exe}", file=sys.stderr)
        return 1
    if not (os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY")):
        return blocked("no DISPLAY/WAYLAND_DISPLAY")

    perf, perf_err = run_snapshot_bench(args.exe, max(30.0, args.timeout))
    if perf_err:
        print(f"debug FAIL {perf_err}", file=sys.stderr)
        return 1

    port = free_port()
    env = dict(os.environ)
    proc = subprocess.Popen(
        [args.exe, f"--ui-debug-port={port}"],
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
        env=env,
    )
    disc = discovery_path(proc.pid)
    deadline = time.monotonic() + args.timeout
    failures = []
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

        if button is not None:
            _, action_resp = rpc.call(
                "action.invoke", {"node_id": button.get("id")}, token
            )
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

        _, highlight = rpc.call("node.highlight", {"node_id": button.get("id") if button else "n1:1"}, token)
        if highlight.get("error", {}).get("code") != -32004:
            failures.append(f"node.highlight did not return typed Unsupported: {highlight}")
        if highlight.get("error", {}).get("data", {}).get("ui_code") != "Unsupported":
            failures.append(f"node.highlight ui_code is not Unsupported: {highlight}")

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
        f"snapshot_10k_us={perf[1]:.0f} json_10k_us={perf[2]:.0f} json_10k_bytes={perf[3]}"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
