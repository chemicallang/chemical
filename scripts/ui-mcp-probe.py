#!/usr/bin/env python3
"""P5.4b real end-to-end probe for the Chemical UI MCP stdio adapter.

Starts `scripts/ui-mcp.py` as a subprocess, performs a real MCP initialize /
tools/list / tools/call exchange over stdin/stdout, launches the real debug app
through the adapter, drives real snapshot/act/screenshot/audit/wait/capture/
diff/log/events/shutdown calls, and verifies typed failures. No MCP or UI result
is mocked.

Exit codes: 0 pass, 1 failure, 3 blocked (no display/session), 2 usage.
"""

import argparse
import base64
import json
import os
import queue
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time

BLOCKED = 3
IS_WINDOWS = os.name == "nt"


def discovery_dir(env):
    if IS_WINDOWS:
        base = env.get("LOCALAPPDATA")
        if base:
            return base
        base = env.get("TEMP") or env.get("TMP")
        if base:
            return base
        return tempfile.gettempdir() or "C:/Windows/Temp"
    return env.get("XDG_RUNTIME_DIR") or "/tmp"


def resolve_exe(path):
    if not path:
        return path
    if os.path.isfile(path):
        return path
    if IS_WINDOWS and not os.path.splitext(path)[1]:
        candidate = path + ".exe"
        if os.path.isfile(candidate):
            return candidate
    return path


def is_executable(path):
    if not os.path.isfile(path):
        return False
    return IS_WINDOWS or os.access(path, os.X_OK)


def kill_pid(pid):
    if not pid:
        return
    if IS_WINDOWS:
        try:
            subprocess.run(["taskkill", "/PID", str(pid), "/T", "/F"],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                           timeout=10)
            return
        except Exception:
            pass
        try:
            os.kill(pid, signal.SIGTERM)
        except Exception:
            pass
        return
    try:
        os.kill(pid, signal.SIGKILL)
    except Exception:
        pass


EXPECTED_TOOLS = {
    "ui_launch", "ui_attach", "ui_capabilities", "ui_snapshot", "ui_find",
    "ui_inspect", "ui_highlight", "ui_inspector", "ui_act", "ui_wait", "ui_clock", "ui_screenshot",
    "ui_capture", "ui_audit", "ui_perf", "ui_log", "ui_events", "ui_diff",
    "ui_state", "ui_window", "ui_window_list", "ui_window_focus",
    "ui_window_close", "ui_window_open", "ui_relay", "ui_gpu", "ui_fonts",
    "ui_catalog", "ui_shutdown",
}


def fail(msg):
    print(f"ui-mcp FAIL {msg}", file=sys.stderr)
    return 1


def blocked(msg):
    print(f"ui-mcp BLOCKED {msg}")
    return BLOCKED


class McpClient:
    def __init__(self, argv, stderr_path):
        self.proc = subprocess.Popen(
            argv, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
            stderr=open(stderr_path, "wb"), text=True, bufsize=1)
        self.lines = queue.Queue()
        self.raw_lines = []
        self.non_json = []
        self.eof = False
        self.stderr_path = stderr_path
        self.next_id = 1
        self._reader = threading.Thread(target=self._read_stdout, daemon=True)
        self._reader.start()

    def _read_stdout(self):
        try:
            for line in self.proc.stdout:
                self.raw_lines.append(line)
                try:
                    msg = json.loads(line)
                except Exception:
                    self.non_json.append(line)
                    continue
                self.lines.put(msg)
        finally:
            self.eof = True
            self.lines.put(None)

    def send(self, obj):
        self.proc.stdin.write(json.dumps(obj, separators=(",", ":")) + "\n")
        self.proc.stdin.flush()

    def notify(self, method, params=None):
        msg = {"jsonrpc": "2.0", "method": method}
        if params is not None:
            msg["params"] = params
        self.send(msg)

    def _next_message(self, deadline):
        timeout = max(0.0, deadline - time.monotonic())
        try:
            msg = self.lines.get(timeout=timeout)
        except queue.Empty:
            raise AssertionError("timed out waiting for an MCP response")
        if msg is None:
            raise AssertionError("MCP adapter closed stdout before replying")
        return msg

    def request(self, method, params=None, timeout=30.0):
        req_id = self.next_id
        self.next_id += 1
        msg = {"jsonrpc": "2.0", "id": req_id, "method": method}
        if params is not None:
            msg["params"] = params
        self.send(msg)
        deadline = time.monotonic() + timeout
        while True:
            resp = self._next_message(deadline)
            if "id" in resp and resp.get("id") == req_id:
                return resp
            # A notification between request/response is legal; ignore it.

    def call_tool(self, name, arguments=None, timeout=30.0):
        resp = self.request("tools/call", {"name": name, "arguments": arguments or {}},
                            timeout=timeout)
        if "error" in resp:
            return resp, None, None
        result = resp.get("result") or {}
        text = None
        image = None
        for block in result.get("content") or []:
            if block.get("type") == "text" and text is None:
                text = block.get("text")
            elif block.get("type") == "image" and image is None:
                image = block.get("data")
        payload = json.loads(text) if text else None
        return resp, payload, image

    def stop(self):
        try:
            self.proc.stdin.close()
        except Exception:
            pass
        try:
            self.proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            self.proc.kill()
            self.proc.wait(timeout=5)


def main():
    parser = argparse.ArgumentParser(description="Real MCP stdio probe for the Chemical UI adapter")
    parser.add_argument("--adapter", required=True)
    parser.add_argument("--cli", required=True)
    parser.add_argument("--app", required=True)
    parser.add_argument("--timeout", type=float, default=30.0)
    args = parser.parse_args()
    args.cli = resolve_exe(args.cli)
    args.app = resolve_exe(args.app)

    if not IS_WINDOWS and not (os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY")):
        return blocked("no DISPLAY/WAYLAND_DISPLAY")
    for path, label in ((args.adapter, "adapter"), (args.cli, "ui_cli"), (args.app, "debug app")):
        if not os.path.isfile(path):
            return fail(f"{label} is missing: {path}")
    if not is_executable(args.cli) or not is_executable(args.app):
        return fail("ui_cli/debug app are not executable")

    root = tempfile.mkdtemp(prefix="chemical-ui-mcp-probe-")
    artifacts = os.path.join(root, "artifacts")
    os.makedirs(artifacts, exist_ok=True)
    env = dict(os.environ)
    env["CHEMICAL_UI_MCP_ARTIFACTS"] = artifacts
    # Inherit into the adapter so a launched app confines captures here.
    env["CHEMICAL_UI_CAPTURE_ROOT"] = os.path.join(artifacts, "captures")
    os.makedirs(env["CHEMICAL_UI_CAPTURE_ROOT"], exist_ok=True)
    env["CHEMICAL_UI_DEBUG_TOKEN"] = "chemical-ui-mcp-probe-token-0123456789"
    if IS_WINDOWS:
        # Keep discovery inside the probe temp tree and require the host to
        # create the absent nested directory, matching the Windows flow.
        env["LOCALAPPDATA"] = os.path.join(root, "lad", "nested")

    stderr_path = os.path.join(root, "adapter.stderr.log")
    argv = [sys.executable, args.adapter, "--cli", args.cli,
            "--artifact-dir", artifacts, "--timeout", str(args.timeout)]
    old_env = dict(os.environ)
    os.environ.clear()
    os.environ.update(env)
    client = McpClient(argv, stderr_path)
    failures = []
    checks = 0
    pid = None

    def check(cond, msg):
        nonlocal checks
        checks += 1
        if not cond:
            failures.append(msg)

    def payload_ok(payload, label):
        if not isinstance(payload, dict):
            check(False, f"{label}: tool returned no JSON payload")
            return {}
        check(payload.get("ok") is True, f"{label}: payload ok={payload.get('ok')!r} error={payload.get('error')!r}")
        return payload

    try:
        # 1. Real MCP handshake and discovery.
        init = client.request("initialize", {
            "protocolVersion": "2025-06-18",
            "capabilities": {},
            "clientInfo": {"name": "chemical-ui-mcp-probe", "version": "0.1"},
        })
        check("error" not in init, f"initialize errored: {init.get('error')}")
        ires = init.get("result") or {}
        check(ires.get("serverInfo", {}).get("name") == "chemical-ui-mcp",
              f"unexpected serverInfo: {ires.get('serverInfo')}")
        check(ires.get("protocolVersion") in ("2024-11-05", "2025-03-26", "2025-06-18"),
              f"unexpected protocolVersion: {ires.get('protocolVersion')!r}")
        check(isinstance(ires.get("capabilities", {}).get("tools"), dict),
              "initialize has no tools capability")
        client.notify("notifications/initialized")

        pong = client.request("ping", {})
        check(pong.get("result") == {}, f"ping failed: {pong}")

        listed = client.request("tools/list", {})
        tools = (listed.get("result") or {}).get("tools") or []
        names = {t.get("name") for t in tools}
        check(EXPECTED_TOOLS.issubset(names),
              f"tools/list missing {sorted(EXPECTED_TOOLS - names)}")
        act = next((t for t in tools if t.get("name") == "ui_act"), None)
        check(act is not None and "action" in (act.get("inputSchema", {}).get("properties") or {}),
              "ui_act schema missing action")

        # 2. Launch the real app through the adapter and keep its session.
        resp, launched, _ = client.call_tool(
            "ui_launch", {"app": args.app, "app_args": ["--audit-fixture", "--extra-window"]},
            timeout=args.timeout + 10)
        lp = payload_ok(launched, "ui_launch")
        lres = lp.get("result") or {}
        pid = int(lres.get("pid", 0) or 0)
        check(pid > 0, f"ui_launch pid invalid: {lres.get('pid')!r}")
        check(int(lres.get("port", 0) or 0) > 0, "ui_launch port invalid")
        check(len(str(lres.get("token", ""))) >= 16, "ui_launch token missing")
        check(str(lres.get("token", "")) == env["CHEMICAL_UI_DEBUG_TOKEN"],
              "ui_launch did not honor CHEMICAL_UI_DEBUG_TOKEN")
        check(lres.get("protocol") == "ui.debug.v1", f"ui_launch protocol={lres.get('protocol')!r}")
        disc = os.path.join(discovery_dir(env), f"chemical-ui-{pid}.json")
        check(os.path.isfile(disc), f"discovery missing after launch: {disc}")

        _, attached, _ = client.call_tool("ui_attach", {"pid": pid})
        ap = payload_ok(attached, "ui_attach")
        check((ap.get("result") or {}).get("protocol") == "ui.debug.v1",
              f"ui_attach hello protocol={((ap.get('result') or {}).get('protocol'))!r}")

        _, caps, _ = client.call_tool("ui_capabilities")
        cp = payload_ok(caps, "ui_capabilities")
        capres = cp.get("result") or {}
        check(capres.get("api") == "ui.debug.v1", f"capabilities api={capres.get('api')!r}")
        check("tree.snapshot" in (capres.get("methods") or []),
              "capabilities missing tree.snapshot")
        check(int((capres.get("exit_codes") or {}).get("gate_failure", -1)) == 6,
              "capabilities gate exit code mismatch")

        # 3. Snapshot / find / inspect.
        _, snap, _ = client.call_tool("ui_snapshot")
        sp = payload_ok(snap, "ui_snapshot")
        nodes = (sp.get("result") or {}).get("nodes") or []
        check(len(nodes) > 0, "ui_snapshot returned no nodes")
        button = next((n for n in nodes if n.get("test_id") == "debug-action"), None)
        check(button is not None, "ui_snapshot missing debug-action")
        check(button is None or "press" in (button.get("actions") or []),
              "debug-action has no press action")

        _, found, _ = client.call_tool("ui_find", {"test_id": "debug-action"})
        fp = payload_ok(found, "ui_find")
        check(int((fp.get("result") or {}).get("count", 0)) >= 1,
              "ui_find did not find debug-action")

        _, inspected, _ = client.call_tool("ui_inspect", {"test_id": "debug-action"})
        ip = payload_ok(inspected, "ui_inspect")
        check((ip.get("result") or {}).get("test_id") == "debug-action",
              "ui_inspect returned the wrong node")
        check("source" in (ip.get("result") or {}) and (ip.get("result") or {}).get("source") is None,
              "ui_inspect source is not explicit null")

        # 3a. Real highlighted frame through the MCP tool.
        _, hlon, _ = client.call_tool(
            "ui_highlight",
            {"test_id": "debug-action", "duration_ms": 120, "color": "#ff0000", "layer": "both"},
        )
        hlr = payload_ok(hlon, "ui_highlight set").get("result") or {}
        check(hlr.get("status") == "applied" and hlr.get("active") is True,
              f"ui_highlight did not apply: {hlr}")
        check(hlr.get("color") == [255, 0, 0, 255], f"ui_highlight color: {hlr.get('color')}")
        _, hloff, _ = client.call_tool("ui_highlight", {"clear": True})
        hofr = payload_ok(hloff, "ui_highlight clear").get("result") or {}
        check(hofr.get("status") == "cleared", f"ui_highlight clear: {hofr}")

        # 3b. Live inspector through the MCP tool (real inspector.set/get).
        _, iget, _ = client.call_tool("ui_inspector", {"action": "get"})
        igr = payload_ok(iget, "ui_inspector get").get("result") or {}
        check(igr.get("enabled") is False, f"ui_inspector get enabled={igr.get('enabled')!r}")
        check("panel" in (igr.get("layers") or {}), "ui_inspector get lacks layers")
        _, iset, _ = client.call_tool(
            "ui_inspector",
            {"action": "set", "enabled": True, "layers": "boxes,panel",
             "pick": False, "select": "debug-action"},
        )
        isr = payload_ok(iset, "ui_inspector set").get("result") or {}
        check(isr.get("enabled") is True, "ui_inspector set did not enable")
        check((isr.get("layers") or {}).get("boxes") is True and
              (isr.get("layers") or {}).get("panel") is True and
              (isr.get("layers") or {}).get("layout") is False,
              f"ui_inspector layer mask wrong: {isr.get('layers')}")
        check((isr.get("selected") or {}).get("test_id") == "debug-action",
              "ui_inspector set did not select debug-action")
        check(len(str(isr.get("key", ""))) == 16, "ui_inspector key is not 16 hex chars")
        _, ioff, _ = client.call_tool("ui_inspector", {"action": "off"})
        ior = payload_ok(ioff, "ui_inspector off").get("result") or {}
        check(ior.get("enabled") is False, "ui_inspector off did not disable")
        check("inspector.set" in (capres.get("methods") or []),
              "capabilities missing inspector.set")

        # 4. Real screenshot + MCP image content + real pixel diff.
        shot_path = os.path.join(artifacts, "shot-1.png")
        _, shot, image_b64 = client.call_tool(
            "ui_screenshot", {"out": shot_path, "include_image": True})
        shp = payload_ok(shot, "ui_screenshot")
        shres = shp.get("result") or {}
        check(os.path.isfile(shot_path), "ui_screenshot did not write the PNG")
        check(image_b64 is not None and base64.b64decode(image_b64).startswith(b"\x89PNG\r\n\x1a\n"),
              "ui_screenshot include_image did not return PNG bytes")
        server_hash = shres.get("hash")
        check(isinstance(server_hash, str) and len(server_hash) == 16,
              f"ui_screenshot hash invalid: {server_hash!r}")

        _, same, _ = client.call_tool("ui_diff", {"a": shot_path, "b": shot_path})
        d0 = payload_ok(same, "ui_diff identical")
        d0r = d0.get("result") or {}
        check(d0r.get("changed_pixels") == 0 and d0r.get("identical") is True,
              f"ui_diff of the same file is not identical: {d0r}")
        check(d0r.get("hash_a") == server_hash,
              f"ui_diff hash {d0r.get('hash_a')!r} != screenshot hash {server_hash!r}")

        # 5. Input through the normal host path, settle, and verify app state.
        def label_of(test_id):
            _, got, _ = client.call_tool("ui_inspect", {"test_id": test_id})
            p = payload_ok(got, f"ui_inspect {test_id}")
            return str((p.get("result") or {}).get("label") or (p.get("result") or {}).get("value") or "")

        def counter(label, name):
            import re
            m = re.search(name + r"=([0-9]+)", label or "")
            return int(m.group(1)) if m else -1

        base_label = label_of("debug-status")
        check(counter(base_label, "clicks") >= 0, f"debug-status unreadable: {base_label!r}")

        _, clicked, _ = client.call_tool("ui_act", {"action": "click", "test_id": "debug-gesture"})
        clp = payload_ok(clicked, "ui_act click")
        check((clp.get("result") or {}).get("completed") is True and
              (clp.get("result") or {}).get("status") == "applied",
              f"click did not complete: {clp.get('result')}")
        _, waited, _ = client.call_tool("ui_wait", {"timeout_ms": 3000})
        wp = payload_ok(waited, "ui_wait")
        check((wp.get("result") or {}).get("stable") is True, "ui_wait did not report stable")
        check(counter(label_of("debug-status"), "clicks") > counter(base_label, "clicks"),
              "click did not change app state")

        _, typed, _ = client.call_tool(
            "ui_act", {"action": "type", "test_id": "debug-entry", "text": "hello"})
        tp = payload_ok(typed, "ui_act type")
        check((tp.get("result") or {}).get("completed") is True, f"type did not complete: {tp}")
        client.call_tool("ui_wait", {"timeout_ms": 3000})
        _, entry_info, _ = client.call_tool("ui_inspect", {"test_id": "debug-entry"})
        entry_res = (payload_ok(entry_info, "ui_inspect debug-entry").get("result") or {})
        entry = str(entry_res.get("value") or "")
        check("hello" in entry, f"type did not edit the field: value={entry!r}")

        before_key = label_of("debug-status")
        _, keyed, _ = client.call_tool("ui_act", {"action": "key", "key": "Backspace"})
        kp = payload_ok(keyed, "ui_act key")
        check((kp.get("result") or {}).get("completed") is True, f"key did not complete: {kp}")
        client.call_tool("ui_wait", {"timeout_ms": 3000})
        check(counter(label_of("debug-status"), "keys") > counter(before_key, "keys"),
              "key did not reach the app")

        _, scrolled, _ = client.call_tool(
            "ui_act", {"action": "scroll", "test_id": "debug-gesture", "dy": 120})
        scp = payload_ok(scrolled, "ui_act scroll")
        check((scp.get("result") or {}).get("completed") is True, f"scroll did not complete: {scp}")
        client.call_tool("ui_wait", {"timeout_ms": 3000})
        check(counter(label_of("debug-status"), "scrolls") > 0, "scroll did not reach the app")

        _, pad_info, _ = client.call_tool("ui_inspect", {"test_id": "debug-gesture"})
        pad = (payload_ok(pad_info, "ui_inspect gesture").get("result") or {}).get("bounds") or {}
        cx = int(float(pad.get("x", 0)) + float(pad.get("w", 0)) * 0.5 + 20)
        cy = int(float(pad.get("y", 0)) + float(pad.get("h", 0)) * 0.5 + 8)
        _, dragged, _ = client.call_tool(
            "ui_act", {"action": "drag", "test_id": "debug-gesture", "x": cx, "y": cy})
        dp = payload_ok(dragged, "ui_act drag")
        check((dp.get("result") or {}).get("completed") is True, f"drag did not complete: {dp}")
        client.call_tool("ui_wait", {"timeout_ms": 3000})

        shot2_path = os.path.join(artifacts, "shot-2.png")
        _, shot2, _ = client.call_tool("ui_screenshot", {"out": shot2_path})
        payload_ok(shot2, "ui_screenshot 2")
        _, changed, _ = client.call_tool("ui_diff", {"a": shot_path, "b": shot2_path})
        dp2 = payload_ok(changed, "ui_diff changed")
        d2 = dp2.get("result") or {}
        check(int(d2.get("changed_pixels", 0)) > 0,
              f"ui_diff did not detect real changed pixels: {d2}")
        bbox = d2.get("changed_bbox") or {}
        check(int(bbox.get("w", 0)) > 0 and int(bbox.get("h", 0)) > 0,
              f"ui_diff changed_bbox invalid: {bbox}")

        # 6. Real audit failure is a failed tool result with real findings.
        _, audit, _ = client.call_tool("ui_audit", {})
        if not isinstance(audit, dict):
            check(False, "ui_audit returned no payload")
        else:
            check(audit.get("exit_code") == 6, f"audit exit_code={audit.get('exit_code')!r}")
            check(audit.get("gate_failed") is True, "audit did not mark gate_failed")
            ares = audit.get("result") or {}
            check(ares.get("passed") is False, "audit fixture did not fail")
            codes = {f.get("code") for f in (ares.get("findings") or [])}
            check("UI-A11Y-007" in codes, f"audit missing contrast finding (codes={sorted(codes)})")
            check("UI-A11Y-005" in codes, f"audit missing target-size finding (codes={sorted(codes)})")

        # 7. Perf / log / events.
        _, perf, _ = client.call_tool("ui_perf", {"window": 120})
        pp = payload_ok(perf, "ui_perf")
        perfres = pp.get("result") or {}
        check(int(perfres.get("count", 0)) > 0, f"perf count < 1: {perfres}")
        check(isinstance((perfres.get("summary") or {}).get("frame_us"), dict),
              "perf summary.frame_us missing")

        _, clock, _ = client.call_tool("ui_clock", {"action": "get"})
        ck = payload_ok(clock, "ui_clock")
        check((ck.get("result") or {}).get("source") == "host-virtual-clock",
              f"ui_clock is not the real host clock: {ck.get('result')}")
        _, paused, _ = client.call_tool("ui_clock", {"action": "pause"})
        check((payload_ok(paused, "ui_clock pause").get("result") or {}).get("paused") is True,
              "ui_clock pause did not pause the host timeline")
        _, resumed, _ = client.call_tool("ui_clock", {"action": "resume"})
        check((payload_ok(resumed, "ui_clock resume").get("result") or {}).get("paused") is False,
              "ui_clock resume did not resume the host timeline")

        _, logs, _ = client.call_tool("ui_log", {"limit": 8})
        lp2 = payload_ok(logs, "ui_log")
        check(int((lp2.get("result") or {}).get("count", 0)) >= 1, "ui_log returned no records")

        _, events, _ = client.call_tool("ui_events", {"count": 1, "wait_ms": 5000})
        ep = payload_ok(events, "ui_events")
        check(int((ep.get("result") or {}).get("count", 0)) >= 1,
              f"ui_events delivered no event: {ep.get('result')}")

        # 8. Capture start/act/stop/replay against the real host.
        _, started, _ = client.call_tool(
            "ui_capture", {"action": "start", "path": "cap-mcp", "max_frames": 8,
                           "include_input": True})
        cs = payload_ok(started, "ui_capture start")
        cap_id = str((cs.get("result") or {}).get("capture_id", ""))
        check(cap_id.startswith("cap-"), f"capture id invalid: {cap_id!r}")
        client.call_tool("ui_act", {"action": "action", "test_id": "debug-action"})
        client.call_tool("ui_wait", {"timeout_ms": 3000})
        _, stopped, _ = client.call_tool("ui_capture", {"action": "stop"})
        cstop = payload_ok(stopped, "ui_capture stop")
        stopres = cstop.get("result") or {}
        check(int(stopres.get("frames", 0)) >= 1, f"capture recorded no frames: {stopres}")
        check(int(stopres.get("png_files", 0)) >= 1, "capture wrote no PNG frames")
        cap_dir = os.path.join(env["CHEMICAL_UI_CAPTURE_ROOT"], "cap-mcp")
        check(os.path.isfile(os.path.join(cap_dir, "manifest.json")),
              f"capture manifest.json missing under {cap_dir}")
        check(os.path.isfile(os.path.join(cap_dir, "inputs.jsonl")),
              "capture inputs.jsonl missing")
        _, replayed, _ = client.call_tool("ui_capture", {"action": "replay", "capture_id": cap_id})
        rp = payload_ok(replayed, "ui_capture replay")
        check(isinstance((rp.get("result") or {}).get("exact"), int),
              f"capture.replay result is not real: {rp.get('result')}")

        # 9. Real state snapshot/restore through the MCP adapter.
        state_path = os.path.join(root, "state.json")
        _, state_snap, _ = client.call_tool("ui_state", {"action": "snapshot", "file": state_path})
        ss = payload_ok(state_snap, "ui_state snapshot")
        sres = ss.get("result") or {}
        check(sres.get("version") == 1, f"ui_state snapshot version={sres.get('version')!r}")
        check(isinstance(sres.get("state"), dict), "ui_state snapshot has no state object")
        check(os.path.isfile(state_path), f"ui_state snapshot file missing: {state_path}")
        _, state_rest, _ = client.call_tool("ui_state", {"action": "restore", "file": state_path})
        payload_ok(state_rest, "ui_state restore")
        # 9b. P5.4c real window registry and window-targeted tools.
        _, wl, _ = client.call_tool("ui_window_list", {})
        wlp = payload_ok(wl, "ui_window_list")
        wlres = wlp.get("result") or {}
        wins = wlres.get("windows") or []
        check(len(wins) == 2, f"ui_window_list expected 2 windows: {wins}")
        primary = next((w for w in wins if w.get("primary")), None)
        extra = next((w for w in wins if w.get("title") == "Debug Extra"), None)
        check(primary is not None and extra is not None, f"ui_window_list missing windows: {wins}")
        if primary is not None and extra is not None:
            pid_win = primary.get("id")
            xid = extra.get("id")
            _, focus, _ = client.call_tool("ui_window_focus", {"window": xid})
            payload_ok(focus, "ui_window_focus")
            _, wl2, _ = client.call_tool("ui_window_list", {})
            check(((payload_ok(wl2, "ui_window_list 2").get("result") or {}).get("focused")) == xid,
                  "ui_window_focus did not change the real focused flag")

            xshot = os.path.join(artifacts, "shot-extra.png")
            _, shotx, _ = client.call_tool("ui_screenshot", {"out": xshot, "window": xid})
            shx = payload_ok(shotx, "ui_screenshot extra")
            shxr = shx.get("result") or {}
            check(int(shxr.get("width", 0)) == int((extra.get("device") or {}).get("w", -1)),
                  f"ui_screenshot extra width {shxr.get('width')} != {extra.get('device')}")

            _, xaudit, _ = client.call_tool("ui_audit", {"window": xid})
            if isinstance(xaudit, dict):
                check(xaudit.get("exit_code") == 6,
                      f"ui_audit extra exit_code={xaudit.get('exit_code')!r}")
                check(((xaudit.get("result") or {}).get("window") or {}).get("id") == xid,
                      "ui_audit extra did not report the target window")

            client.call_tool("ui_act", {"action": "click", "test_id": "debug-action",
                                        "window": xid})
            client.call_tool("ui_wait", {"timeout_ms": 3000})
            sstate = os.path.join(root, "win-state.json")
            _, ws, _ = client.call_tool("ui_state", {"action": "snapshot", "file": sstate,
                                                     "window": xid})
            payload_ok(ws, "ui_state window snapshot")
            with open(sstate, encoding="utf-8") as f:
                st = json.load(f)
            app_state = (st.get("state") or {}).get("app") or {}
            check(int(app_state.get("extra_commands", 0)) > 0,
                  f"ui_act window target did not reach the app: {app_state}")

            _, capw, _ = client.call_tool("ui_capture", {
                "action": "start", "path": "cap-window", "max_frames": 6,
                "include_input": True, "window": xid})
            cwp = payload_ok(capw, "ui_capture window start")
            check((cwp.get("result") or {}).get("window") == xid,
                  "ui_capture window start did not echo the target")
            client.call_tool("ui_act", {"action": "click", "test_id": "debug-gesture",
                                        "window": xid})
            client.call_tool("ui_wait", {"timeout_ms": 3000})
            _, capws, _ = client.call_tool("ui_capture", {"action": "stop"})
            cwsp = payload_ok(capws, "ui_capture window stop")
            check((cwsp.get("result") or {}).get("window") == xid,
                  "ui_capture window stop did not report the target")
            mpath = os.path.join(env["CHEMICAL_UI_CAPTURE_ROOT"], "cap-window", "manifest.json")
            with open(mpath, encoding="utf-8") as f:
                man = json.load(f)
            check(all((fr.get("width"), fr.get("height")) ==
                      ((extra.get("device") or {}).get("w"), (extra.get("device") or {}).get("h"))
                      for fr in man.get("frames", [])),
                  f"window capture frame size mismatch: {(man.get('frames') or [{}])[0]}")
            check(any(int(i.get("window", -1)) == int(extra.get("index", -2))
                      for i in man.get("inputs", [])),
                  "window capture inputs did not record the extra window")

            _, closed, _ = client.call_tool("ui_window_close", {"window": xid})
            check(((payload_ok(closed, "ui_window_close").get("result") or {}).get("closed")) is True,
                  "ui_window_close did not close the extra window")
            _, stale, _ = client.call_tool("ui_screenshot", {"out": os.path.join(artifacts, "stale.png"),
                                                             "window": xid})
            check(isinstance(stale, dict) and stale.get("ok") is False and
                  (stale.get("error") or {}).get("code") == "NotFound",
                  f"stale window screenshot was not typed NotFound: {stale}")
            _, primary_close, _ = client.call_tool("ui_window_close", {"window": pid_win})
            check(isinstance(primary_close, dict) and primary_close.get("ok") is False and
                  (primary_close.get("error") or {}).get("code") == "Unsupported",
                  f"primary close was not typed Unsupported: {primary_close}")
            _, opened, _ = client.call_tool("ui_window_open", {})
            check(isinstance(opened, dict) and opened.get("ok") is False and
                  (opened.get("error") or {}).get("code") == "Unsupported",
                  f"ui_window_open was not typed Unsupported: {opened}")

        # 10. Typed Unsupported / typed-not-found failures, never fake success.
        for tool, tool_args, code in (
            ("ui_relay", {}, "Unsupported"),
            ("ui_gpu", {}, "Unsupported"),
        ):
            _, payload, _ = client.call_tool(tool, tool_args)
            check(isinstance(payload, dict) and payload.get("ok") is False,
                  f"{tool} did not return a failed payload: {payload}")
            check(isinstance(payload, dict) and (payload.get("error") or {}).get("code") == code,
                  f"{tool} error code={((payload or {}).get('error') or {}).get('code')!r} (expected {code})")
        _, missing, _ = client.call_tool(
            "ui_act", {"action": "click", "test_id": "no-such-node"})
        check(isinstance(missing, dict) and missing.get("ok") is False,
              f"missing selector did not fail: {missing}")
        check(isinstance(missing, dict) and (missing.get("error") or {}).get("code") == "NotFound",
              f"missing selector error={((missing or {}).get('error') or {}).get('code')!r}")

        bad = client.request("tools/call", {"name": "no_such_tool", "arguments": {}})
        check("error" in bad and bad.get("error", {}).get("code") == -32602,
              f"unknown tool did not produce -32602: {bad}")

        # 10. Shutdown removes the real discovery file.
        _, shut, _ = client.call_tool("ui_shutdown", {})
        shp2 = payload_ok(shut, "ui_shutdown")
        check((shp2.get("result") or {}).get("shutdown") is True, "shutdown result missing")
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline and os.path.isfile(disc):
            time.sleep(0.05)
        check(not os.path.isfile(disc), "discovery file still exists after shutdown")
        pid = None

        # 11. No stdout contamination: every line must have been valid JSON.
        client.stop()
        check(not client.non_json,
              f"MCP stdout contained non-JSON lines: {client.non_json[:3]}")
        check(client.proc.returncode == 0,
              f"MCP adapter exited {client.proc.returncode}")
    except AssertionError as exc:
        failures.append(str(exc))
    except Exception as exc:
        failures.append(f"unexpected probe error: {exc}")
    finally:
        try:
            client.stop()
        except Exception:
            pass
        if pid:
            try:
                subprocess.run([args.cli, "shutdown", "--pid", str(pid), "--timeout-ms", "2000"],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                               timeout=5, env=env)
            except Exception:
                pass
            kill_pid(pid)
        os.environ.clear()
        os.environ.update(old_env)
        if failures:
            try:
                with open(stderr_path, encoding="utf-8", errors="replace") as f:
                    tail = f.read()[-2000:]
                if tail.strip():
                    print(f"ui-mcp adapter stderr:\n{tail}", file=sys.stderr)
            except Exception:
                pass
        shutil.rmtree(root, ignore_errors=True)

    if failures:
        for item in failures:
            print(f"ui-mcp FAIL {item}", file=sys.stderr)
        return 1
    print(f"ui-mcp PASS checks={checks} tools={len(EXPECTED_TOOLS)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
