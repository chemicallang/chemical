#!/usr/bin/env python3
"""P5.4a real end-to-end probe for the self-built Chemical ui_cli.

Launches `lang/tests/ui/debug_app` THROUGH the CLI (`run`), reads the real
discovery record it prints, and drives every P5.4a command over the real TCP
NDJSON server. Screenshot bytes are decoded and the FNV-1a pixel hash is
recomputed; audit findings are real server findings; capture output files are
read from disk. No command result is fabricated.

Exit codes: 0 pass, 1 failure, 3 blocked (no display/session), 2 usage.
"""
import argparse
import base64
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import time
import zlib

BLOCKED = 3
NODE_ID = re.compile(r"^n[0-9]+:[0-9]+$")


def fail(msg):
    print(f"ui-cli FAIL {msg}", file=sys.stderr)
    return 1


def blocked(msg):
    print(f"ui-cli BLOCKED {msg}")
    return BLOCKED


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
        raise ValueError(f"unsupported PNG w={width} h={height} depth={depth} color={color}")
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


class Cli:
    def __init__(self, path, env):
        self.path = path
        self.env = env
        self.calls = 0

    def run(self, *args, timeout=30):
        self.calls += 1
        proc = subprocess.run(
            [self.path, *map(str, args)],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            timeout=timeout,
            env=self.env,
        )
        obj = None
        out = proc.stdout.strip()
        if out:
            line = out.splitlines()[-1]
            try:
                obj = json.loads(line)
            except Exception:
                obj = None
        return proc, obj

    def ok(self, *args, timeout=30):
        proc, obj = self.run(*args, timeout=timeout)
        if proc.returncode != 0:
            raise AssertionError(
                f"{' '.join(map(str, args))} exited {proc.returncode}: {proc.stdout[-500:]} {proc.stderr[-500:]}"
            )
        if not isinstance(obj, dict) or not obj.get("ok"):
            raise AssertionError(f"{' '.join(map(str, args))} did not return an ok JSON object: {proc.stdout[-500:]}")
        return obj["result"]


def main():
    parser = argparse.ArgumentParser(description="Real end-to-end probe for the Chemical ui_cli")
    parser.add_argument("--cli", required=True)
    parser.add_argument("--app", required=True)
    parser.add_argument("--diff-cli", default="",
                        help="Optional ui-cli wrapper used for a real CLI diff check")
    parser.add_argument("--timeout", type=float, default=25.0)
    args = parser.parse_args()

    if not (os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY")):
        return blocked("no DISPLAY/WAYLAND_DISPLAY")
    if not os.path.isfile(args.cli) or not os.access(args.cli, os.X_OK):
        return fail(f"CLI not executable: {args.cli}")
    if not os.path.isfile(args.app) or not os.access(args.app, os.X_OK):
        return fail(f"debug app not executable: {args.app}")

    root = tempfile.mkdtemp(prefix="chemical-ui-cli-probe-")
    capture_root = os.path.join(root, "captures")
    os.makedirs(capture_root, exist_ok=True)
    env = dict(os.environ)
    env["CHEMICAL_UI_CAPTURE_ROOT"] = capture_root
    cli = Cli(args.cli, env)
    diff_cli = Cli(args.diff_cli, env) if args.diff_cli else None
    pid = None
    failures = []
    checks = 0

    def check(cond, msg):
        nonlocal checks
        checks += 1
        if not cond:
            failures.append(msg)

    try:
        # 1. Launch through the CLI and wait for discovery + first published frame.
        proc, launched = cli.run("run", "--timeout-ms", int(args.timeout * 1000), args.app,
                                 "--audit-fixture", timeout=args.timeout + 10)
        if proc.returncode != 0 or not isinstance(launched, dict) or not launched.get("ok"):
            return fail(f"run failed (exit {proc.returncode}): {proc.stdout[-800:]} {proc.stderr[-800:]}")
        info = launched["result"]
        pid = int(info.get("pid", 0))
        port = int(info.get("port", 0))
        token = str(info.get("token", ""))
        check(pid > 0, "run did not report a pid")
        check(0 < port <= 65535, f"run did not report a usable port: {port}")
        check(len(token) >= 16, "run did not report a usable token")
        check(info.get("protocol") == "ui.debug.v1", f"run protocol={info.get('protocol')!r}")
        disc = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", f"chemical-ui-{pid}.json")
        check(os.path.isfile(disc), f"discovery file missing: {disc}")

        # 2. hello/app.info/snapshot/find/inspect/action.
        hello = cli.ok("hello", "--pid", pid)
        check(hello.get("protocol") == "ui.debug.v1", f"hello protocol={hello.get('protocol')!r}")
        check(int(hello.get("pid", 0)) == pid, "hello pid mismatch")
        check(isinstance(hello.get("capabilities"), dict), "hello has no capabilities object")

        app_info = cli.ok("info", "--pid", pid)
        viewport = app_info.get("viewport") or {}
        check(float(viewport.get("w", 0)) > 0 and float(viewport.get("h", 0)) > 0, f"app.info viewport invalid: {viewport}")
        check(int(app_info.get("frame_count", 0)) >= 1, "app.info frame_count < 1")

        snap = cli.ok("snapshot", "--pid", pid)
        nodes = snap.get("nodes") or []
        check(isinstance(nodes, list) and len(nodes) > 0, "tree.snapshot returned no nodes")
        button = next((n for n in nodes if n.get("test_id") == "debug-action"), None)
        check(button is not None, "tree.snapshot missing debug-action")
        if button is not None:
            check(bool(NODE_ID.match(str(button.get("id", "")))), f"bad node id {button.get('id')!r}")
            check("press" in (button.get("actions") or []), "debug-action has no press action")

        found = cli.ok("find", "--pid", pid, "--test-id", "debug-action")
        check(int(found.get("count", 0)) >= 1, "tree.find count < 1")
        found_nodes = found.get("nodes") or []
        check(len(found_nodes) >= 1 and found_nodes[0].get("test_id") == "debug-action",
              "tree.find did not return debug-action")

        inspected = cli.ok("inspect", "--pid", pid, "--test-id", "debug-action")
        check(inspected.get("test_id") == "debug-action", "node.inspect returned the wrong node")
        check(isinstance(inspected.get("bounds"), dict), "node.inspect has no bounds")
        check("source" in inspected and inspected.get("source") is None,
              f"node.inspect source is not explicit null: {inspected.get('source')!r}")
        check("component" in inspected and "component_stack" in inspected,
              "node.inspect is missing component metadata")

        hl = cli.ok("highlight", "--pid", pid, "--test-id", "debug-action",
                    "--duration-ms", "120", "--color", "#ff0000", "--layer", "both")
        check(hl.get("status") == "applied", f"highlight did not apply: {hl}")
        check(hl.get("active") is True, f"highlight is not active: {hl}")
        check(hl.get("color") == [255, 0, 0, 255], f"highlight color echo: {hl.get('color')}")
        hoff = cli.ok("highlight", "--pid", pid, "--clear")
        check(hoff.get("status") == "cleared", f"highlight clear did not clear: {hoff}")

        iget = cli.ok("inspector", "--pid", pid, "get")
        check(iget.get("enabled") is False, f"inspector get enabled={iget.get('enabled')!r}")
        check("panel" in (iget.get("layers") or {}), "inspector get lacks layers")
        iset = cli.ok("inspector", "--pid", pid, "set", "--enabled",
                      "--layers", "all", "--select", "debug-action")
        check(iset.get("enabled") is True, "inspector set did not enable")
        check((iset.get("selected") or {}).get("test_id") == "debug-action",
              "inspector set did not select debug-action")
        check(len(str(iset.get("key", ""))) == 16, f"inspector key invalid: {iset.get('key')!r}")
        ioff = cli.ok("inspector", "--pid", pid, "off")
        check(ioff.get("enabled") is False, "inspector off did not disable")

        acted = cli.ok("action", "--pid", pid, "--test-id", "debug-action")
        check(acted.get("queued") is True, f"action.invoke did not queue: {acted}")
        if button is not None and acted.get("id"):
            # NodeId generations can advance between the snapshot and the
            # dispatch frame; the stable index identifies the same node.
            check(str(acted.get("id")).split(":")[0] == str(button.get("id")).split(":")[0],
                  "action.invoke id identifies a different node")

        # 3. Screenshot: decode the PNG and recompute the advertised RGBA hash.
        shot_path = os.path.join(root, "shot.png")
        shot = cli.ok("screenshot", "--pid", pid, "--out", shot_path)
        check(os.path.isfile(shot_path), "screenshot did not write the output file")
        if os.path.isfile(shot_path):
            with open(shot_path, "rb") as f:
                png = f.read()
            try:
                w, h, rgba = decode_png_rgba(png)
                check(w == int(shot.get("width", -1)), f"PNG width {w} != reported {shot.get('width')}")
                check(h == int(shot.get("height", -1)), f"PNG height {h} != reported {shot.get('height')}")
                check(fnv1a64(rgba) == shot.get("hash"), "screenshot RGBA hash does not match the file")
                check(int(shot.get("png_bytes", 0)) == len(png), "png_bytes does not match the file")
            except Exception as exc:
                check(False, f"screenshot decode failed: {exc}")

        # 4. Audit: the deliberate audit fixture really fails, with stable IDs.
        before = cli.calls
        audit_proc, audit_obj = cli.run("audit", "--pid", pid)
        check(cli.calls == before + 1, "audit did not run")
        check(audit_proc.returncode == 6, f"audit exit {audit_proc.returncode} (expected gate failure 6)")
        if isinstance(audit_obj, dict) and audit_obj.get("ok"):
            audit = audit_obj["result"]
            check(audit.get("passed") is False, "audit fixture unexpectedly passed")
            check(int(audit.get("errors", 0)) > 0, "audit fixture has no errors")
            codes = {f.get("code") for f in (audit.get("findings") or [])}
            check("UI-A11Y-007" in codes, f"audit missing contrast finding (codes={sorted(codes)})")
            check("UI-A11Y-005" in codes, f"audit missing target-size finding (codes={sorted(codes)})")
        else:
            check(False, "audit did not return an ok JSON object")

        # 5. Perf + wait idle.
        perf = cli.ok("perf", "--pid", pid)
        check(int(perf.get("count", 0)) > 0, "perf.stats count < 1")
        summary = perf.get("summary") or {}
        check(isinstance(summary.get("frame_us"), dict), "perf.stats has no frame_us summary")

        waited = cli.ok("wait", "idle", "--pid", pid, "--stable-ms", 100)
        check(waited.get("stable") is True, "wait idle did not report stable")

        # 6. Log + events (real subscription notification).
        logs = cli.ok("log", "--pid", pid, "--limit", 8)
        check(int(logs.get("count", 0)) >= 1, "log.tail returned no records")
        events = cli.ok("events", "--pid", pid, "--count", 1, "--wait-ms", 5000)
        check(int(events.get("count", 0)) >= 1, "events.subscribe delivered no event")
        check(isinstance(events.get("events"), list) and len(events["events"]) >= 1,
              "events payload is empty")

        # 7. Capture: start, act (publishes a frame), stop, inspect files on disk.
        cap_name = "cap-probe"
        cap_start = cli.ok("capture", "start", "--pid", pid, "--path", cap_name,
                           "--max-frames", 8, "--include-input")
        check(str(cap_start.get("capture_id", "")).startswith("cap-"), "capture.start returned no id")
        cli.ok("action", "--pid", pid, "--test-id", "debug-action")
        cli.ok("wait", "idle", "--pid", pid, "--stable-ms", 100)
        cap_stop = cli.ok("capture", "stop", "--pid", pid)
        check(int(cap_stop.get("frames", 0)) >= 1, f"capture recorded no frames: {cap_stop}")
        cap_dir = os.path.join(capture_root, cap_name)
        check(os.path.isfile(os.path.join(cap_dir, "manifest.json")), "capture manifest.json missing")
        check(os.path.isfile(os.path.join(cap_dir, "inputs.jsonl")), "capture inputs.jsonl missing")
        check(int(cap_stop.get("png_files", 0)) >= 1, "capture wrote no PNG frames")

        # 8. P5.2 input/gesture/frame/wait/clock through the real host path.
        def cli_label():
            n = cli.ok("inspect", "--pid", pid, "--test-id", "debug-status")
            return n.get("label", "")

        def cli_counter(label, name):
            m = re.search(name + r"=([0-9]+)", label or "")
            return int(m.group(1)) if m else -1

        base_label = cli_label()
        check(cli_counter(base_label, "clicks") >= 0, f"debug-status unreadable: {base_label!r}")

        clicked = cli.ok("click", "--pid", pid, "--test-id", "debug-gesture")
        check(clicked.get("completed") is True and clicked.get("status") == "applied",
              f"click did not complete through input.click: {clicked}")
        cli.ok("wait", "idle", "--pid", pid)
        check(cli_counter(cli_label(), "clicks") > cli_counter(base_label, "clicks"),
              "click did not change app state")

        # P5.4b: the `diff` CLI command compares two real screenshots. The
        # second shot is taken after the click above, so its pixels must differ.
        if diff_cli is not None:
            same = diff_cli.ok("diff", shot_path, shot_path)
            check(same.get("identical") is True and int(same.get("changed_pixels", -1)) == 0,
                  f"CLI diff of the same screenshot is not identical: {same}")

            after_path = os.path.join(root, "shot-after-click.png")
            cli.ok("screenshot", "--pid", pid, "--out", after_path)
            changed = diff_cli.ok("diff", shot_path, after_path)
            check(int(changed.get("changed_pixels", 0)) > 0,
                  f"CLI diff did not find real changed pixels: {changed}")
            bbox = changed.get("changed_bbox") or {}
            check(int(bbox.get("w", 0)) > 0 and int(bbox.get("h", 0)) > 0,
                  f"CLI diff changed_bbox invalid: {bbox}")
            check(changed.get("hash_a") == shot.get("hash"),
                  f"CLI diff hash_a {changed.get('hash_a')!r} != screenshot hash {shot.get('hash')!r}")

        typed = cli.ok("type", "--pid", pid, "--test-id", "debug-entry", "hello")
        check(typed.get("completed") is True and typed.get("status") == "applied",
              f"type did not complete through input.text: {typed}")
        cli.ok("wait", "idle", "--pid", pid)
        entry_after = cli.ok("inspect", "--pid", pid, "--test-id", "debug-entry")
        check("hello" in (entry_after.get("value") or ""),
              f"type did not edit the field: {entry_after.get('value')!r}")

        before_key = cli_label()
        keyed = cli.ok("key", "--pid", pid, "Backspace")
        check(keyed.get("completed") is True and keyed.get("status") == "applied",
              f"key did not complete through input.key: {keyed}")
        cli.ok("wait", "idle", "--pid", pid)
        check(cli_counter(cli_label(), "keys") > cli_counter(before_key, "keys"),
              "key did not reach the app")

        pad = cli.ok("inspect", "--pid", pid, "--test-id", "debug-gesture")
        pb = pad.get("bounds") or {}
        cx = float(pb.get("x", 0)) + float(pb.get("w", 0)) * 0.5
        cy = float(pb.get("y", 0)) + float(pb.get("h", 0)) * 0.5
        dragged = cli.ok("drag", "--pid", pid, "--test-id", "debug-gesture",
                         "--to", f"{cx + 20:.0f},{cy + 8:.0f}")
        check(dragged.get("completed") is True, f"drag did not complete: {dragged}")
        scrolled = cli.ok("scroll", "--pid", pid, "--test-id", "debug-gesture", "--dy", "120")
        check(scrolled.get("completed") is True, f"scroll did not complete: {scrolled}")
        cli.ok("wait", "idle", "--pid", pid)
        check(cli_counter(cli_label(), "scrolls") > 0, "scroll did not reach the app")

        frame_before = int(cli.ok("info", "--pid", pid).get("frame", 0))
        stepped = cli.ok("frame", "step", "--pid", pid)
        check(stepped.get("completed") is True and int(stepped.get("frame", 0)) > frame_before,
              f"frame.step did not present a new frame: {stepped}")

        clock = cli.ok("clock", "get", "--pid", pid)
        check(clock.get("source") == "host-virtual-clock", f"clock.get is not real: {clock}")
        paused = cli.ok("clock", "pause", "--pid", pid)
        check(paused.get("paused") is True, f"clock.pause failed: {paused}")
        resumed = cli.ok("clock", "resume", "--pid", pid)
        check(resumed.get("paused") is False, f"clock.resume failed: {resumed}")
        anim = cli.ok("animation", "state", "--pid", pid)
        check(isinstance(anim.get("active"), bool) and "entries" in anim,
              f"animation.state is not real host state: {anim}")

        # Typed failures are still typed, not fake success.
        proc, obj = cli.run("click", "--pid", pid, "--test-id", "no-such-node")
        check(proc.returncode == 3, f"click on a missing node exit {proc.returncode} (expected 3)")

        # 9. Bad token / missing discovery are typed and exit 4/3.
        proc, obj = cli.run("hello", "--port", port, "--token", "00" * 16)
        check(proc.returncode == 4, f"bad token exit {proc.returncode} (expected 4)")
        if isinstance(obj, dict):
            check(obj.get("error", {}).get("code") == "Unauthorized",
                  f"bad token error={obj.get('error')}")
        else:
            check(False, "bad token returned no JSON object")

        proc, obj = cli.run("hello", "--pid", 999999999)
        check(proc.returncode == 3, f"missing discovery exit {proc.returncode} (expected 3)")
        if isinstance(obj, dict):
            check(obj.get("error", {}).get("code") == "DiscoveryNotFound",
                  f"missing discovery error={obj.get('error')}")

        # 10. Contract check: capabilities is a subset of the frozen contract.
        contract_path = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                                     "lang", "docs", "ui", "contracts", "protocol.json")
        caps = cli.ok("capabilities")
        check(caps.get("api") == "ui.debug.v1", f"capabilities api={caps.get('api')!r}")
        if os.path.isfile(contract_path):
            with open(contract_path, encoding="utf-8") as f:
                contract = json.load(f)
            methods = set(contract.get("methods") or [])
            check(set(caps.get("methods") or []).issubset(methods),
                  "capabilities methods are not a subset of contracts/protocol.json")
            required = {"run", "tree", "inspect", "highlight", "click", "type", "key", "shot",
                        "inspector", "record", "replay", "audit", "bench"}
            declared = set((contract.get("cli") or {}).get("commands") or [])
            check(required.issubset(declared), "contract is missing P5.4a/P5.5 commands")
            have = set(caps.get("commands") or [])
            alias_ok = {"run", "tree", "inspect", "highlight", "click", "type", "key", "shot",
                        "inspector", "record", "replay", "audit", "bench"}.issubset(have)
            check(alias_ok, f"CLI is missing required commands: {sorted(have)}")
            exit_codes = (contract.get("cli") or {}).get("exit_codes") or {}
            check(int(exit_codes.get("success", -1)) == int(caps["exit_codes"]["success"]),
                  "contract success exit code mismatch")
            check(int(exit_codes.get("gate_failure", -1)) == int(caps["exit_codes"]["gate_failure"]),
                  "contract gate exit code mismatch")
        else:
            check(False, f"contract file missing: {contract_path}")

        # 11. Shutdown removes discovery.
        shut = cli.ok("shutdown", "--pid", pid)
        check(shut.get("shutdown") is True, "shutdown did not report success")
        check(shut.get("discovery_removed") is True, "shutdown did not remove discovery")
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline and os.path.isfile(disc):
            time.sleep(0.05)
        check(not os.path.isfile(disc), "discovery file still exists after shutdown")
        pid = None
    except subprocess.TimeoutExpired as exc:
        failures.append(f"command timed out: {exc}")
    except AssertionError as exc:
        failures.append(str(exc))
    except Exception as exc:
        failures.append(f"unexpected probe error: {exc}")
    finally:
        if pid:
            try:
                subprocess.run([args.cli, "shutdown", "--pid", str(pid), "--timeout-ms", "2000"],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                               timeout=5, env=env)
            except Exception:
                pass
            try:
                os.kill(pid, 9)
            except Exception:
                pass
        shutil.rmtree(root, ignore_errors=True)

    if failures:
        for item in failures:
            print(f"ui-cli FAIL {item}", file=sys.stderr)
        return 1
    print(f"ui-cli PASS checks={checks} calls={cli.calls}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
