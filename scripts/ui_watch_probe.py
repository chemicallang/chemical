#!/usr/bin/env python3
"""P5.7 watch/restart probe: real TCC rebuild, restart, state restore.

It runs scripts/ui-watch.sh against a copy of the tiny watch fixture, mutates
app state through the real debug CLI, touches a source file, and requires the
watch event's `verified` state to be exact.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CLI = os.path.join(ROOT, "scripts", "ui-cli.sh")
WATCH = os.path.join(ROOT, "scripts", "ui-watch.sh")
FIXTURE = os.path.join(ROOT, "lang", "tests", "ui", "watch_app")


def run(argv, timeout=90):
    return subprocess.run(argv, cwd=ROOT, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, text=True, timeout=timeout)


def parse_last_json(text):
    for line in reversed((text or "").splitlines()):
        line = line.strip()
        if not line:
            continue
        try:
            return json.loads(line)
        except Exception:
            continue
    return None


def main():
    timeout = 180.0
    if len(sys.argv) > 1 and sys.argv[1] == "--timeout":
        timeout = float(sys.argv[2])

    work = os.path.join(ROOT, "lang", "compiled", "p57watch")
    if os.path.isdir(work):
        shutil.rmtree(work)
    shutil.copytree(FIXTURE, work)
    snapshot = os.path.join(tempfile.mkdtemp(prefix="chemical-ui-watch-"), "state.json")
    exe = os.path.join(tempfile.mkdtemp(prefix="chemical-ui-watch-"), "ui_watch_app")
    app_mod = os.path.join(work, "chemical.mod")
    src = os.path.join(work, "src", "main.ch")

    proc = subprocess.Popen(
        [WATCH, "--tcc", "--app", app_mod, "--exe", exe, "--snapshot", snapshot,
         "--root", work, "--once", "--json", "--interval", "0.1"],
        cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, bufsize=1)
    try:
        ready = None
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            line = proc.stdout.readline()
            if not line:
                if proc.poll() is not None:
                    err = proc.stderr.read()
                    print(f"watch FAIL watcher exited before ready: {err[-2000:]}", file=sys.stderr)
                    return 1
                continue
            line = line.strip()
            try:
                ev = json.loads(line)
            except Exception:
                continue
            if ev.get("event") == "ready":
                ready = ev
                break
        if ready is None:
            print("watch FAIL no ready event within timeout", file=sys.stderr)
            return 1
        pid = int(ready["pid"])

        # Mutate app-owned state through the real command path.
        for _ in range(2):
            r = run([CLI, "click", "--pid", str(pid), "--test-id", "watch-button", "--json"], timeout=30)
            if r.returncode != 0:
                print(f"watch FAIL click failed: {r.stdout[-1000:]} {r.stderr[-1000:]}", file=sys.stderr)
                return 1
        run([CLI, "wait", "idle", "--pid", str(pid), "--json"], timeout=30)
        r = run([CLI, "state", "snapshot", "--pid", str(pid), "--json"], timeout=30)
        before = parse_last_json(r.stdout)
        if not before:
            print(f"watch FAIL pre snapshot failed: {r.stdout[-1000:]} {r.stderr[-1000:]}", file=sys.stderr)
            return 1
        saved_before = int((before.get("result", {}).get("state", {}).get("app") or {}).get("saved", -1))
        if saved_before < 2:
            print(f"watch FAIL app state did not advance: {before}", file=sys.stderr)
            return 1

        # Touch a watched source file and require rebuild/restart/restore.
        with open(src, "a", encoding="utf-8") as f:
            f.write("\n// P5.7 watch probe touch\n")
        restart = None
        while time.monotonic() < deadline:
            line = proc.stdout.readline()
            if not line:
                if proc.poll() is not None:
                    break
                continue
            line = line.strip()
            try:
                ev = json.loads(line)
            except Exception:
                continue
            if ev.get("event") == "restart":
                restart = ev
                break
        if restart is None:
            err = proc.stderr.read() if proc.poll() is not None else ""
            print(f"watch FAIL no restart event: {err[-2000:]}", file=sys.stderr)
            return 1
        rc = proc.wait(timeout=30)
        if rc != 0:
            print(f"watch FAIL watcher exit {rc}: {proc.stderr.read()[-2000:]}", file=sys.stderr)
            return 1
        if restart.get("verified") != 1:
            print(f"watch FAIL restore was not verified: {restart}", file=sys.stderr)
            return 1
        for key in ("rebuild_ms", "restart_ms", "restore_ms", "snapshot_ms"):
            if not isinstance(restart.get(key), (int, float)) or float(restart[key]) <= 0.0:
                print(f"watch FAIL invalid {key}: {restart}", file=sys.stderr)
                return 1
        if not os.path.isfile(snapshot):
            print("watch FAIL no snapshot file", file=sys.stderr)
            return 1
        with open(snapshot, encoding="utf-8") as f:
            saved_state = json.load(f)
        saved_after = int((saved_state.get("state", {}).get("app") or {}).get("saved", -1))
        if saved_after != saved_before:
            print(f"watch FAIL snapshot app state {saved_after} != {saved_before}", file=sys.stderr)
            return 1

        print(f"watch PASS pid={pid} saved={saved_before} "
              f"rebuild_ms={float(restart['rebuild_ms']):.2f} "
              f"restart_ms={float(restart['restart_ms']):.2f} "
              f"snapshot_ms={float(restart['snapshot_ms']):.2f} "
              f"restore_ms={float(restart['restore_ms']):.2f} verified=1")
        return 0
    finally:
        try:
            proc.terminate()
        except Exception:
            pass
        try:
            proc.wait(timeout=10)
        except Exception:
            try:
                proc.kill()
            except Exception:
                pass
        if os.path.isdir(work):
            shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
