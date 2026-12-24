#!/usr/bin/env python3
"""Chemical UI MCP stdio adapter (P5.4b).

A real MCP server over stdin/stdout using newline-delimited JSON-RPC 2.0. It
uses only the Python standard library and drives the real `ui_cli` executable /
debug socket; it never synthesizes a UI result. Diagnostics go to stderr only,
so stdout carries nothing but MCP messages.

Run through the project wrapper (builds the CLI first):

    scripts/ui-cli.sh mcp

or directly:

    python3 scripts/ui-mcp.py --cli lang/tests/ui/build/cli/ui_cli

Tools are high-level (ui_launch, ui_snapshot, ui_find, ui_inspect, ui_act,
ui_screenshot, ui_capture, ui_audit, ui_perf, ui_wait, ui_log, ui_events,
ui_diff, ui_shutdown, ...). Unsupported native features (window selection,
WASM relay, GPU/font/catalog RPCs) return a typed `Unsupported`
failure with a precise reason instead of a fake result.

Dependencies: python3 (stdlib only) and a built ui_cli executable. `ui-diff.py`
next to this file supplies the real PNG pixel diff.
"""

import argparse
import base64
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time

IS_WINDOWS = os.name == "nt"
SERVER_NAME = "chemical-ui-mcp"
SERVER_VERSION = "0.1.0"
PROTOCOL_VERSIONS = ("2024-11-05", "2025-03-26", "2025-06-18")
DEFAULT_TIMEOUT = 30.0


def log(msg):
    print(f"ui-mcp: {msg}", file=sys.stderr, flush=True)


class JsonRpcError(Exception):
    def __init__(self, code, message, data=None):
        super().__init__(message)
        self.code = code
        self.message = message
        self.data = data


class InvalidParams(JsonRpcError):
    def __init__(self, detail):
        super().__init__(-32602, "invalid params",
                         {"ui_code": "InvalidArgument", "detail": detail})


def _tool(name, description, properties=None, required=None):
    schema = {"type": "object", "properties": properties or {}}
    if required:
        schema["required"] = list(required)
    return {"name": name, "description": description, "inputSchema": schema}


def _selector_props():
    return {
        "pid": {"type": "integer", "minimum": 1,
                "description": "Attach by process id (chemical-ui-<pid>.json discovery)."},
        "discovery": {"type": "string",
                      "description": "Attach by an explicit discovery JSON file."},
        "port": {"type": "integer", "minimum": 1, "maximum": 65535,
                 "description": "Explicit debug port (requires token)."},
        "token": {"type": "string", "description": "Explicit debug token (requires port)."},
        "timeout_ms": {"type": "integer", "minimum": 1, "maximum": 60000,
                       "description": "Discovery/CLI timeout in milliseconds."},
    }


def _merge(*maps):
    out = {}
    for m in maps:
        out.update(m)
    return out


def _window_prop(description):
    return {"type": ["string", "integer"],
            "description": description,
            "examples": ["w1:2", 2]}


TOOLS = [
    _tool("ui_launch",
          "Launch a real Chemical UI app through ui_cli run and wait for its discovery file + first published frame. The returned pid is kept as this adapter's session target.",
          _selector_props() | {
              "app": {"type": "string", "description": "Path to the app executable."},
              "app_args": {"type": "array", "items": {"type": "string"},
                           "description": "Arguments passed to the app (e.g. --audit-fixture)."},
              "debug_port": {"type": "integer", "minimum": 1, "maximum": 65535,
                             "description": "Fixed --ui-debug-port (default: pick a free port)."},
          },
          ["app"]),
    _tool("ui_attach",
          "Attach to an already-running debug app by pid/discovery/port and verify it with a real hello.",
          _selector_props()),
    _tool("ui_capabilities",
          "Return the ui_cli contract advertisement (protocol, methods, commands, exit codes, remaining gaps).",
          {}),
    _tool("ui_snapshot",
          "Fetch a real tree.snapshot from the running app.",
          _merge(_selector_props(), {
              "window": _window_prop("Optional stable WindowId (w<index>:<generation>) or live index for target_window metadata."),
          })),
    _tool("ui_find",
          "Query real semantics nodes with tree.find (at least one filter).",
          _merge(_selector_props(), {
              "role": {"type": "string"},
              "name": {"type": "string"},
              "label": {"type": "string"},
              "test_id": {"type": "string"},
              "all": {"type": "boolean", "description": "Return every match instead of the first."},
              "window": _window_prop("Optional stable WindowId or live index; validates the target and adds target_window."),
          })),
    _tool("ui_inspect",
          "Inspect one live node by selector, test_id or node_id.",
          _merge(_selector_props(), {
              "selector": {"type": "string",
                           "description": "ui_cli selector (role=..., name=..., test_id=..., node=... or n<index>:<gen>)."},
              "test_id": {"type": "string"},
              "node_id": {"type": "string"},
              "window": _window_prop("Optional stable WindowId or live index; validates the target and adds target_window."),
          })),
    _tool("ui_act",
          "Drive real input through the app's normal input path: click, hover, drag, scroll, type, key, or action.invoke.",
          _merge(_selector_props(), {
              "action": {"type": "string",
                         "enum": ["click", "hover", "drag", "scroll", "type", "key", "action", "press"]},
              "selector": {"type": "string"},
              "test_id": {"type": "string"},
              "node_id": {"type": "string"},
              "text": {"type": "string", "description": "Text for action=type."},
              "key": {"type": "string", "description": "Key/chord for action=key (e.g. Tab, Ctrl+K, Backspace)."},
              "x": {"type": "integer", "description": "Drag destination x (logical pixels)."},
              "y": {"type": "integer", "description": "Drag destination y (logical pixels)."},
              "dx": {"type": "integer", "description": "Scroll delta x (default 0)."},
              "dy": {"type": "integer", "description": "Scroll delta y (default 120)."},
              "button": {"type": "integer", "minimum": 1, "maximum": 3},
              "index": {"type": "integer", "minimum": 0,
                        "description": "Zero-based match index when a selector matches several nodes."},
              "window": _window_prop("Drive this input at a real extra WindowId (omitted = primary)."),
          },),
          ["action"]),
    _tool("ui_wait",
          "Wait for the host to settle (real wait.idle; bounded timeout).",
          _merge(_selector_props(), {
              "timeout_ms": {"type": "integer", "minimum": 1, "maximum": 10000},
          })),
    _tool("ui_clock",
          "Control/read the host's real virtual clock or animation timeline.",
          _merge(_selector_props(), {
              "action": {"type": "string",
                         "enum": ["get", "pause", "resume", "step", "set",
                                  "animation_state", "animation_pause", "animation_resume",
                                  "animation_seek", "animation_step"]},
              "ms": {"type": "integer", "minimum": 0, "maximum": 10000},
          }),
          ["action"]),
    _tool("ui_screenshot",
          "Capture a real PNG screenshot from the published device frame.",
          _merge(_selector_props(), {
              "out": {"type": "string",
                      "description": "Output PNG path (default: an artifact under the MCP artifact dir)."},
              "scale": {"type": "integer", "minimum": 1, "maximum": 4},
              "overlay": {"type": "boolean", "description": "Include the debug overlay in the PNG."},
              "include_image": {"type": "boolean",
                                "description": "Also return the PNG as an MCP image content block."},
              "window": _window_prop("Capture this real window (omitted = primary). Extra windows return their scaled toplevel pixels."),
          })),
    _tool("ui_highlight",
          "Highlight one live node in the real frame (exact bounds) for a bounded duration, or clear it.",
          _merge(_selector_props(), {
              "selector": {"type": "string",
                           "description": "ui_cli selector (role=..., name=..., test_id=..., node=... or n<index>:<gen>)."},
              "test_id": {"type": "string"},
              "node_id": {"type": "string"},
              "duration_ms": {"type": "integer", "minimum": 1, "maximum": 60000,
                              "description": "Live highlight duration (default 1500)."},
              "color": {"type": "string", "description": "[r,g,b(,a)] or #rrggbb (default #ff4040)."},
              "layer": {"type": "string", "enum": ["outline", "fill", "both"]},
              "clear": {"type": "boolean", "description": "Clear the active highlight instead of setting one."},
          })),
    _tool("ui_inspector",
          "Live in-app inspector: F12-equivalent toggle, layer mask, pointer pick state and selected key/test id.",
          _merge(_selector_props(), {
              "action": {"type": "string", "enum": ["get", "set", "on", "off"]},
              "enabled": {"type": "boolean"},
              "layers": {"type": "string",
                         "description": "all, none, or comma-separated boxes,layout,text,focus,damage,fps,semantics,keys,tokens,clip,panel."},
              "pick": {"type": "boolean"},
              "panel": {"type": "boolean"},
              "select": {"type": "string", "description": "node id n<index>:<gen> or exact test id."},
              "clear": {"type": "boolean", "description": "Clear the current selection."},
          })),
    _tool("ui_capture",
          "Start/stop/replay a real bounded capture (manifest + input/frame files).",
          _merge(_selector_props(), {
              "action": {"type": "string", "enum": ["start", "stop", "replay"]},
              "path": {"type": "string", "description": "Capture path under CHEMICAL_UI_CAPTURE_ROOT."},
              "fps": {"type": "integer", "minimum": 0, "maximum": 240},
              "max_frames": {"type": "integer", "minimum": 1, "maximum": 300},
              "include_input": {"type": "boolean"},
              "include_screenshots": {"type": "boolean"},
              "capture_id": {"type": "string", "description": "Capture id for replay."},
              "window": _window_prop("Record frames from this real window (omitted = primary)."),
          }),
          ["action"]),
    _tool("ui_audit",
          "Run the real semantics audit (UI-A11Y-* findings). A failing audit is reported as isError with exit_code 6 and the real findings.",
          _merge(_selector_props(), {
              "min_target": {"type": "integer", "minimum": 1},
              "preferred_target": {"type": "integer", "minimum": 1},
              "contrast": {"type": "boolean"},
              "headings": {"type": "boolean"},
              "window": _window_prop("Audit using this window's logical viewport (omitted = primary)."),
          })),
    _tool("ui_perf",
          "Read the real published-frame perf ring (p50/p95/p99).",
          _merge(_selector_props(), {
              "window": {"type": "integer", "minimum": 1, "maximum": 120},
          })),
    _tool("ui_log",
          "Read the bounded structured log ring.",
          _merge(_selector_props(), {
              "limit": {"type": "integer", "minimum": 1, "maximum": 256},
              "since": {"type": "integer", "minimum": 0},
          })),
    _tool("ui_events",
          "Subscribe to real host events and read a bounded number of notification lines.",
          _merge(_selector_props(), {
              "count": {"type": "integer", "minimum": 1, "maximum": 100},
              "wait_ms": {"type": "integer", "minimum": 1, "maximum": 10000},
          })),
    _tool("ui_diff",
          "Compare two real PNGs pixel-for-pixel (FNV-1a hashes, changed count and bbox).",
          {
              "a": {"type": "string"},
              "b": {"type": "string"},
              "max_diff_pixels": {"type": "integer", "minimum": 0,
                                  "description": "Gate: exit 6 when more pixels changed."},
          },
          ["a", "b"]),
    _tool("ui_state",
          "Capture or restore real host-owned UI state (focus, theme, density, text scale, reduced motion, windows, scroll, active non-secure edit buffer) plus opt-in app state.",
          {"action": {"type": "string", "enum": ["snapshot", "restore"]},
           "file": {"type": "string", "description": "Snapshot path for action=snapshot (--out) or required input for action=restore."},
           "window": _window_prop("Optional target validation; state remains process-global including the window registry.")},
          ["action"]),
    _tool("ui_window_list",
          "List the real native window registry: stable WindowId, title, primary/mapped/focused flags, logical bounds and device size.",
          {}),
    _tool("ui_window_focus",
          "Focus/raise a real live window and wait for the published focused flag to change.",
          {"window": _window_prop("Stable WindowId (w<index>:<generation>) or live index.")},
          ["window"]),
    _tool("ui_window_close",
          "Close a real extra window (primary close quits the app and is a typed Unsupported).",
          {"window": _window_prop("Stable WindowId (w<index>:<generation>) or live index.")},
          ["window"]),
    _tool("ui_window_open",
          "Typed Unsupported: only the app can supply a new WindowSpec/content, so the host cannot open a window the app does not own.",
          {}),
    _tool("ui_window",
          "Alias over ui_window_list/ui_window_focus/ui_window_close/ui_window_open by action.",
          {"action": {"type": "string", "enum": ["list", "focus", "close", "open"]},
           "window": _window_prop("Stable WindowId or live index for focus/close.")},
          ["action"]),
    _tool("ui_relay",
          "WASM DOM bridge / WebSocket relay. Requires a WASM debug host, so the native GTK server returns a typed Unsupported failure.",
          {}),
    _tool("ui_gpu",
          "GPU info. The native debug server has no gpu.info/gpu.set RPC; typed Unsupported.",
          {}),
    _tool("ui_fonts",
          "Font cache RPCs. The native debug server has no fonts.list/fonts.add/fonts.use RPC; typed Unsupported.",
          {}),
    _tool("ui_catalog",
          "Catalog/token RPCs. The native debug server has no catalog.get/tokens.get RPC; use scripts/ui-catalog.sh; typed Unsupported here.",
          {}),
    _tool("ui_shutdown",
          "Request a real host shutdown and wait for discovery removal.",
          _selector_props()),
]

TOOL_BY_NAME = {t["name"]: t for t in TOOLS}


def _as_int(value, name, lo=None, hi=None):
    if isinstance(value, bool) or not isinstance(value, int):
        raise InvalidParams(f"{name} must be an integer")
    if lo is not None and value < lo:
        raise InvalidParams(f"{name} must be >= {lo}")
    if hi is not None and value > hi:
        raise InvalidParams(f"{name} must be <= {hi}")
    return value


def _as_str(value, name):
    if not isinstance(value, str) or not value:
        raise InvalidParams(f"{name} must be a non-empty string")
    return value


def _truthy_arg(args, name, default):
    value = args.get(name, default)
    if not isinstance(value, bool):
        raise InvalidParams(f"{name} must be a boolean")
    return value


class ToolResult:
    def __init__(self, payload, is_error, image=None):
        self.payload = payload
        self.is_error = is_error
        self.image = image


class McpServer:
    def __init__(self, cli, diff_script, artifact_dir, cli_timeout):
        self.cli = cli
        self.diff_script = diff_script
        self.artifact_dir = artifact_dir
        self.cli_timeout = cli_timeout
        self.session = {"selector": [], "launch": None}
        self.shot_seq = 0
        self.capture_seq = 0
        self.env = dict(os.environ)
        # Capture paths are confined to the app's configured root. Give an
        # MCP-launched app a usable default when the caller has not set one.
        self.env.setdefault("CHEMICAL_UI_CAPTURE_ROOT",
                            os.path.join(artifact_dir, "captures"))
        os.makedirs(self.env["CHEMICAL_UI_CAPTURE_ROOT"], exist_ok=True)

    # ── process helpers ──────────────────────────────────────────────────

    def _parse_cli(self, proc):
        obj = None
        for line in reversed((proc.stdout or "").splitlines()):
            line = line.strip()
            if not line:
                continue
            try:
                obj = json.loads(line)
            except Exception:
                obj = None
            break
        return obj

    def _run_proc(self, argv, timeout=None):
        timeout = self.cli_timeout if timeout is None else timeout
        try:
            if IS_WINDOWS:
                # ui_cli run leaves the app alive, and the Windows process
                # spawn inherits handles; a stdout PIPE would stay open in the
                # app and block communicate(). Capture through temp files in
                # the artifact directory instead.
                fd_out, out_path = tempfile.mkstemp(prefix="ui-cli-out-", suffix=".log",
                                                    dir=self.artifact_dir)
                os.close(fd_out)
                fd_err, err_path = tempfile.mkstemp(prefix="ui-cli-err-", suffix=".log",
                                                    dir=self.artifact_dir)
                os.close(fd_err)
                try:
                    with open(out_path, "wb") as fo, open(err_path, "wb") as fe:
                        done = subprocess.run(argv, stdout=fo, stderr=fe, timeout=timeout,
                                              env=self.env)
                    with open(out_path, "rb") as fo:
                        stdout = fo.read().decode("utf-8", "replace")
                    with open(err_path, "rb") as fe:
                        stderr = fe.read().decode("utf-8", "replace")
                    proc = subprocess.CompletedProcess(argv, done.returncode, stdout, stderr)
                finally:
                    for path in (out_path, err_path):
                        try:
                            os.remove(path)
                        except OSError:
                            pass
            else:
                proc = subprocess.run(argv, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                      text=True, timeout=timeout, env=self.env)
        except subprocess.TimeoutExpired:
            return None, None, f"subprocess timed out after {timeout:.1f}s"
        except OSError as exc:
            return None, None, f"cannot run {argv[0]}: {exc}"
        return proc, self._parse_cli(proc), None

    def _selector(self, args, required=False):
        pid = args.get("pid")
        discovery = args.get("discovery")
        port = args.get("port")
        token = args.get("token")
        if pid is not None:
            pid = _as_int(pid, "pid", 1)
            return ["--pid", str(pid)]
        if discovery is not None:
            return ["--discovery", _as_str(discovery, "discovery")]
        if port is not None or token is not None:
            if port is None or token is None:
                raise InvalidParams("port and token must be supplied together")
            port = _as_int(port, "port", 1, 65535)
            token = _as_str(token, "token")
            return ["--port", str(port), "--token", token]
        if self.session["selector"]:
            return list(self.session["selector"])
        if required:
            raise InvalidParams("no session target: call ui_launch/ui_attach or pass pid/port+token/discovery")
        return []

    def _timeout_args(self, args):
        out = []
        if "timeout_ms" in args:
            ms = _as_int(args["timeout_ms"], "timeout_ms", 1, 60000)
            out += ["--timeout-ms", str(ms)]
        return out

    def _run_cli(self, command, args, cmd_args=None, timeout=None):
        argv = [self.cli, command] + list(cmd_args or []) + self._selector(args) + self._timeout_args(args)
        proc, obj, err = self._run_proc(argv, timeout=timeout)
        return proc, obj, err

    def _result(self, name, proc, obj, err=None, extra=None):
        payload = {"tool": name}
        if obj is not None:
            payload["ok"] = bool(obj.get("ok"))
            payload["exit_code"] = obj.get("exit_code", proc.returncode if proc else 0)
            if "result" in obj:
                payload["result"] = obj.get("result")
            if "error" in obj:
                payload["error"] = obj.get("error")
        else:
            payload["ok"] = False
            payload["exit_code"] = proc.returncode if proc is not None else 5
            payload["error"] = {
                "code": "ProtocolError",
                "message": err or "ui_cli produced no JSON object",
                "detail": (proc.stderr[-1000:] if proc is not None and proc.stderr else ""),
                "jsonrpc_code": 0,
            }
        if extra:
            payload.update(extra)
        if payload.get("exit_code") == 6:
            payload["gate_failed"] = True
        is_error = (not payload.get("ok")) or payload.get("exit_code", 0) != 0
        return ToolResult(payload, is_error)

    def _typed_unsupported(self, name, message):
        return ToolResult({
            "tool": name,
            "ok": False,
            "exit_code": 4,
            "error": {"code": "Unsupported", "message": message, "detail": "",
                      "jsonrpc_code": -32004},
        }, True)

    # ── tool implementations ─────────────────────────────────────────────

    def tool_ui_launch(self, args):
        app = args.get("app") or os.environ.get("CHEMICAL_UI_APP")
        app = _as_str(app, "app")
        if IS_WINDOWS and not os.path.isfile(app) and not os.path.splitext(app)[1]:
            if os.path.isfile(app + ".exe"):
                app = app + ".exe"
        app_args = args.get("app_args", [])
        if not isinstance(app_args, list) or not all(isinstance(x, str) for x in app_args):
            raise InvalidParams("app_args must be an array of strings")
        cmd = ["run"]
        if args.get("debug_port") is not None:
            cmd += ["--debug-port", str(_as_int(args["debug_port"], "debug_port", 1, 65535))]
        cmd += self._timeout_args(args)
        cmd += ["--", app] + app_args
        proc, obj, err = self._run_proc([self.cli] + cmd)
        extra = None
        if obj and obj.get("ok"):
            result = obj.get("result") or {}
            pid = int(result.get("pid", 0) or 0)
            if pid > 0:
                self.session["selector"] = ["--pid", str(pid)]
                self.session["launch"] = result
                extra = {"session": {"pid": pid, "port": result.get("port"),
                                     "protocol": result.get("protocol")}}
        return self._result("ui_launch", proc, obj, err, extra)

    def tool_ui_attach(self, args):
        selector = self._selector(args)
        if not selector:
            # Attach to the only live discovery record (ui_cli refuses to guess
            # when several exist).
            selector = []
        proc, obj, err = self._run_proc(
            [self.cli, "hello"] + selector + self._timeout_args(args))
        result = self._result("ui_attach", proc, obj, err)
        if not result.is_error:
            self.session["selector"] = selector
            result.payload["session"] = {"selector": selector}
        return result

    def tool_ui_capabilities(self, args):
        proc, obj, err = self._run_proc([self.cli, "capabilities"])
        return self._result("ui_capabilities", proc, obj, err)

    def tool_ui_snapshot(self, args):
        proc, obj, err = self._run_cli("snapshot", args)
        return self._result("ui_snapshot", proc, obj, err)

    def tool_ui_find(self, args):
        cmd = ["find"]
        used = False
        for key in ("role", "name", "label"):
            if key in args:
                cmd += [f"--{key}", _as_str(args[key], key)]
                used = True
        if "test_id" in args:
            cmd += ["--test-id", _as_str(args["test_id"], "test_id")]
            used = True
        if not used:
            raise InvalidParams("ui_find needs role, name, label or test_id")
        if _truthy_arg(args, "all", False):
            cmd.append("--all")
        proc, obj, err = self._run_cli(cmd[0], args, cmd[1:])
        return self._result("ui_find", proc, obj, err)

    def _selector_text(self, args):
        if args.get("selector") is not None:
            return _as_str(args["selector"], "selector")
        if args.get("node_id") is not None:
            return _as_str(args["node_id"], "node_id")
        if args.get("test_id") is not None:
            return "test_id=" + _as_str(args["test_id"], "test_id")
        raise InvalidParams("a selector, node_id or test_id is required")

    def tool_ui_inspect(self, args):
        selector = self._selector_text(args)
        proc, obj, err = self._run_cli("inspect", args, [selector])
        return self._result("ui_inspect", proc, obj, err)

    def tool_ui_highlight(self, args):
        clear = _truthy_arg(args, "clear", False)
        cmd = ["highlight"]
        if clear:
            cmd.append("--clear")
        else:
            cmd.append(self._selector_text(args))
            if "duration_ms" in args:
                cmd += ["--duration-ms", str(_as_int(args["duration_ms"], "duration_ms", 1, 60000))]
            if "color" in args:
                cmd += ["--color", _as_str(args["color"], "color")]
            if "layer" in args:
                layer = _as_str(args["layer"], "layer")
                if layer not in ("outline", "fill", "both"):
                    raise InvalidParams("layer must be outline, fill or both")
                cmd += ["--layer", layer]
        proc, obj, err = self._run_cli("highlight", args, cmd[1:])
        return self._result("ui_highlight", proc, obj, err)

    def tool_ui_act(self, args):
        action = _as_str(args.get("action"), "action")
        selector = None
        if action in ("click", "hover", "drag", "scroll", "type", "action", "press"):
            selector = self._selector_text(args)
        if action == "click":
            cmd = ["click", selector]
            if "index" in args:
                cmd += ["--index", str(_as_int(args["index"], "index", 0))]
            if "button" in args:
                cmd += ["--button", str(_as_int(args["button"], "button", 1, 3))]
            self._window_args(cmd, args)
            return self._result("ui_act", *self._run_cli("click", args, cmd[1:]))
        if action == "hover":
            cmd = self._window_args(["hover", selector], args)
            return self._result("ui_act", *self._run_cli("hover", args, cmd[1:]))
        if action == "drag":
            if "x" not in args or "y" not in args:
                raise InvalidParams("drag needs x and y")
            dest = f"{_as_int(args['x'], 'x')},{_as_int(args['y'], 'y')}"
            cmd = self._window_args(["drag", selector, "--to", dest], args)
            return self._result("ui_act", *self._run_cli("drag", args, cmd[1:]))
        if action == "scroll":
            cmd = ["scroll", selector,
                   "--dx", str(_as_int(args.get("dx", 0), "dx")),
                   "--dy", str(_as_int(args.get("dy", 120), "dy"))]
            self._window_args(cmd, args)
            return self._result("ui_act", *self._run_cli("scroll", args, cmd[1:]))
        if action == "type":
            text = _as_str(args.get("text"), "text")
            cmd = self._window_args(["type", selector, text], args)
            return self._result("ui_act", *self._run_cli("type", args, cmd[1:]))
        if action == "key":
            key = _as_str(args.get("key"), "key")
            cmd = self._window_args(["key", key], args)
            return self._result("ui_act", *self._run_cli("key", args, cmd[1:]))
        if action in ("action", "press"):
            cmd = self._window_args(["action", selector], args)
            return self._result("ui_act", *self._run_cli("action", args, cmd[1:]))
        raise InvalidParams(f"unknown ui_act action {action!r}")

    def tool_ui_wait(self, args):
        timeout = _as_int(args.get("timeout_ms", 2000), "timeout_ms", 1, 10000)
        proc, obj, err = self._run_cli("wait", args, ["idle", "--timeout-ms", str(timeout)],
                                       timeout=timeout / 1000.0 + 5.0)
        return self._result("ui_wait", proc, obj, err)

    def tool_ui_clock(self, args):
        action = _as_str(args.get("action"), "action")
        if action in ("get", "pause", "resume"):
            cmd = ["clock", action]
        elif action in ("step", "set"):
            if "ms" not in args:
                raise InvalidParams(f"clock {action} needs ms")
            cmd = ["clock", action, str(_as_int(args["ms"], "ms", 0, 10000))]
        elif action.startswith("animation_"):
            sub = action[len("animation_"):]
            cmd = ["animation", sub]
            if sub in ("seek", "step"):
                if "ms" not in args:
                    raise InvalidParams(f"{action} needs ms")
                cmd.append(str(_as_int(args["ms"], "ms", 0, 10000)))
        else:
            raise InvalidParams(f"unknown clock action {action!r}")
        proc, obj, err = self._run_cli(cmd[0], args, cmd[1:])
        return self._result("ui_clock", proc, obj, err)

    def _artifact_path(self, prefix, suffix):
        path = os.path.join(self.artifact_dir, f"{prefix}-{int(time.time() * 1000)}-{self.shot_seq}{suffix}")
        self.shot_seq += 1
        os.makedirs(os.path.dirname(path), exist_ok=True)
        return path

    def tool_ui_screenshot(self, args):
        out = args.get("out") or self._artifact_path("shot", ".png")
        out = _as_str(out, "out")
        parent = os.path.dirname(os.path.abspath(out))
        if parent:
            os.makedirs(parent, exist_ok=True)
        cmd = ["--out", out]
        if "scale" in args:
            cmd += ["--scale", str(_as_int(args["scale"], "scale", 1, 4))]
        if _truthy_arg(args, "overlay", False):
            cmd.append("--overlay")
        self._window_args(cmd, args)
        proc, obj, err = self._run_cli("screenshot", args, cmd)
        result = self._result("ui_screenshot", proc, obj, err)
        if not result.is_error and _truthy_arg(args, "include_image", False):
            try:
                with open(out, "rb") as f:
                    result.image = f.read()
            except OSError as exc:
                result.payload["image_error"] = f"cannot read screenshot {out}: {exc}"
        return result

    def tool_ui_inspector(self, args):
        action = _as_str(args.get("action", "get"), "action")
        if action not in ("get", "set", "on", "off"):
            raise InvalidParams("action must be get, set, on or off")
        cmd = [action]
        if "layers" in args:
            cmd += ["--layers", _as_str(args["layers"], "layers")]
        if "select" in args:
            cmd += ["--select", _as_str(args["select"], "select")]
        if _truthy_arg(args, "clear", False):
            cmd.append("--clear")
        if action == "set":
            if "enabled" in args:
                en = args["enabled"]
                if not isinstance(en, bool):
                    raise InvalidParams("enabled must be a boolean")
                cmd.append("--enabled" if en else "--disabled")
            if "pick" in args:
                pk = args["pick"]
                if not isinstance(pk, bool):
                    raise InvalidParams("pick must be a boolean")
                cmd.append("--pick" if pk else "--no-pick")
            if "panel" in args:
                pn = args["panel"]
                if not isinstance(pn, bool):
                    raise InvalidParams("panel must be a boolean")
                cmd.append("--panel" if pn else "--no-panel")
        proc, obj, err = self._run_cli("inspector", args, cmd)
        return self._result("ui_inspector", proc, obj, err)

    def tool_ui_capture(self, args):
        action = _as_str(args.get("action"), "action")
        if action == "start":
            path = args.get("path") or f"capture-{int(time.time())}-{self.capture_seq}"
            self.capture_seq += 1
            cmd = ["start", "--path", _as_str(path, "path")]
            if "fps" in args:
                cmd += ["--fps", str(_as_int(args["fps"], "fps", 0, 240))]
            if "max_frames" in args:
                cmd += ["--max-frames", str(_as_int(args["max_frames"], "max_frames", 1, 300))]
            if _truthy_arg(args, "include_input", False):
                cmd.append("--include-input")
            if not _truthy_arg(args, "include_screenshots", True):
                cmd.append("--no-screenshots")
        elif action == "stop":
            cmd = ["stop"]
        elif action == "replay":
            cmd = ["replay"]
            if args.get("capture_id") is not None:
                cmd += ["--capture-id", _as_str(args["capture_id"], "capture_id")]
        else:
            raise InvalidParams(f"unknown capture action {action!r}")
        if action == "start":
            self._window_args(cmd, args)
        proc, obj, err = self._run_cli("capture", args, cmd)
        return self._result("ui_capture", proc, obj, err)

    def tool_ui_audit(self, args):
        cmd = []
        if "min_target" in args:
            cmd += ["--min-target", str(_as_int(args["min_target"], "min_target", 1))]
        if "preferred_target" in args:
            cmd += ["--preferred-target", str(_as_int(args["preferred_target"], "preferred_target", 1))]
        if not _truthy_arg(args, "contrast", True):
            cmd.append("--no-contrast")
        if not _truthy_arg(args, "headings", True):
            cmd.append("--no-headings")
        self._window_args(cmd, args)
        proc, obj, err = self._run_cli("audit", args, cmd)
        return self._result("ui_audit", proc, obj, err)

    def tool_ui_perf(self, args):
        cmd = []
        if "window" in args:
            cmd += ["--window", str(_as_int(args["window"], "window", 1, 120))]
        proc, obj, err = self._run_cli("perf", args, cmd)
        return self._result("ui_perf", proc, obj, err)

    def tool_ui_log(self, args):
        cmd = []
        if "limit" in args:
            cmd += ["--limit", str(_as_int(args["limit"], "limit", 1, 256))]
        if "since" in args:
            cmd += ["--since", str(_as_int(args["since"], "since", 0))]
        proc, obj, err = self._run_cli("log", args, cmd)
        return self._result("ui_log", proc, obj, err)

    def tool_ui_events(self, args):
        count = _as_int(args.get("count", 1), "count", 1, 100)
        wait_ms = _as_int(args.get("wait_ms", 2000), "wait_ms", 1, 10000)
        cmd = ["--count", str(count), "--wait-ms", str(wait_ms)]
        proc, obj, err = self._run_cli("events", args, cmd, timeout=wait_ms / 1000.0 + 8.0)
        return self._result("ui_events", proc, obj, err)

    def tool_ui_diff(self, args):
        a = _as_str(args.get("a"), "a")
        b = _as_str(args.get("b"), "b")
        argv = [sys.executable, self.diff_script, a, b]
        if "max_diff_pixels" in args:
            argv += ["--max-diff-pixels", str(_as_int(args["max_diff_pixels"], "max_diff_pixels", 0))]
        proc, obj, err = self._run_proc(argv)
        result = self._result("ui_diff", proc, obj, err)
        return result

    def tool_ui_state(self, args):
        action = _as_str(args.get("action"), "action")
        f = args.get("file")
        if action == "snapshot":
            cmd = ["snapshot"]
            if f is not None:
                cmd += ["--out", _as_str(f, "file")]
            self._window_args(cmd, args)
            return self._result("ui_state", *self._run_cli("state", args, cmd))
        if action == "restore":
            if f is None:
                raise InvalidParams("ui_state restore needs file")
            cmd = ["restore", _as_str(f, "file")]
            self._window_args(cmd, args)
            return self._result("ui_state", *self._run_cli("state", args, cmd))
        raise InvalidParams(f"unknown ui_state action {action!r}")

    def _window_args(self, cmd, args, required=False):
        if "window" in args:
            win = args["window"]
            if isinstance(win, bool) or not isinstance(win, (str, int)):
                raise InvalidParams("window must be a WindowId string or live index")
            cmd += ["--window", str(win)]
        elif required:
            raise InvalidParams("window is required")
        return cmd

    def tool_ui_window_list(self, args):
        return self._result("ui_window_list", *self._run_cli("windows", args, []))

    def tool_ui_window_focus(self, args):
        cmd = self._window_args(["focus"], args, required=True)
        return self._result("ui_window_focus", *self._run_cli("window", args, cmd))

    def tool_ui_window_close(self, args):
        cmd = self._window_args(["close"], args, required=True)
        return self._result("ui_window_close", *self._run_cli("window", args, cmd))

    def tool_ui_window_open(self, args):
        return self._result("ui_window_open", *self._run_cli("window", args, ["open"]))

    def tool_ui_window(self, args):
        action = _as_str(args.get("action", "list"), "action")
        if action == "list":
            return self.tool_ui_window_list(args)
        if action == "open":
            return self.tool_ui_window_open(args)
        if action in ("focus", "close"):
            cmd = self._window_args([action], args, required=True)
            return self._result("ui_window", *self._run_cli("window", args, cmd))
        raise InvalidParams(f"unknown window action {action!r}")

    def tool_ui_relay(self, args):
        return self._result("ui_relay", *self._run_cli("relay", args, []))

    def tool_ui_gpu(self, args):
        return self._typed_unsupported(
            "ui_gpu", "the native GTK debug server implements no gpu.info/gpu.set RPC")

    def tool_ui_fonts(self, args):
        return self._typed_unsupported(
            "ui_fonts", "the native debug server implements no fonts.list/fonts.add/fonts.use RPC")

    def tool_ui_catalog(self, args):
        return self._typed_unsupported(
            "ui_catalog", "the native debug server implements no catalog.get/tokens.get RPC; use scripts/ui-catalog.sh")

    def tool_ui_shutdown(self, args):
        was = list(self.session["selector"])
        proc, obj, err = self._run_cli("shutdown", args, [])
        result = self._result("ui_shutdown", proc, obj, err)
        if not result.is_error:
            self.session["selector"] = []
            self.session["launch"] = None
        elif was:
            self.session["selector"] = was
        return result

    # ── protocol ─────────────────────────────────────────────────────────

    def dispatch_tool(self, name, args):
        if not isinstance(args, dict):
            raise InvalidParams("arguments must be an object")
        handler = getattr(self, f"tool_{name}", None)
        if handler is None:
            raise JsonRpcError(-32602, "unknown tool",
                               {"ui_code": "InvalidArgument", "detail": f"unknown tool {name!r}"})
        return handler(args)

    def handle(self, req):
        if not isinstance(req, dict) or req.get("jsonrpc") != "2.0":
            raise JsonRpcError(-32600, "invalid request", {"ui_code": "InvalidRequest"})
        method = req.get("method")
        req_id = req.get("id")
        params = req.get("params") or {}
        is_notification = "id" not in req
        if method == "initialize":
            requested = params.get("protocolVersion") if isinstance(params, dict) else None
            version = requested if requested in PROTOCOL_VERSIONS else PROTOCOL_VERSIONS[-1]
            return {
                "protocolVersion": version,
                "capabilities": {"tools": {"listChanged": False}, "logging": {}},
                "serverInfo": {"name": SERVER_NAME, "version": SERVER_VERSION},
                "instructions": ("Chemical UI debug MCP: use ui_launch/ui_attach, then ui_snapshot, "
                                 "ui_find, ui_inspect, ui_highlight, ui_inspector, ui_act, ui_screenshot, ui_audit, ui_perf, "
                                 "ui_wait, ui_capture, ui_log, ui_events, ui_diff, ui_window_list, ui_window_focus, "
                                 "ui_window_close. Results are real "
                                 "ui_cli/debug-server calls; unsupported native features are typed errors."),
            }
        if method in ("notifications/initialized", "notifications/cancelled",
                      "notifications/roots/list_changed"):
            return None
        if method == "ping":
            return {}
        if method == "logging/setLevel":
            return {}
        if method == "tools/list":
            return {"tools": TOOLS}
        if method == "tools/call":
            if not isinstance(params, dict):
                raise InvalidParams("tools/call params must be an object")
            name = params.get("name")
            if not isinstance(name, str) or not name:
                raise InvalidParams("tools/call needs a tool name")
            arguments = params.get("arguments") or {}
            result = self.dispatch_tool(name, arguments)
            content = [{"type": "text", "text": json.dumps(result.payload, indent=2)}]
            if result.image is not None:
                content.append({
                    "type": "image",
                    "data": base64.b64encode(result.image).decode("ascii"),
                    "mimeType": "image/png",
                })
            return {"content": content, "isError": result.is_error}
        if method in ("resources/list", "prompts/list"):
            raise JsonRpcError(-32601, "method not found",
                               {"ui_code": "MethodNotFound", "detail": f"{method} is not supported"})
        raise JsonRpcError(-32601, "method not found",
                           {"ui_code": "MethodNotFound", "detail": f"unknown method {method!r}"})

    def serve(self, stdin, stdout):
        for raw in stdin:
            raw = raw.strip()
            if not raw:
                continue
            try:
                req = json.loads(raw)
            except Exception as exc:
                self._write(stdout, {"jsonrpc": "2.0", "id": None,
                                     "error": {"code": -32700, "message": "parse error",
                                               "data": {"ui_code": "ParseError", "detail": str(exc)}}})
                continue
            req_id = req.get("id") if isinstance(req, dict) else None
            try:
                result = self.handle(req)
                if "id" not in req:
                    continue
                self._write(stdout, {"jsonrpc": "2.0", "id": req_id, "result": result})
            except JsonRpcError as exc:
                if "id" not in req:
                    continue
                err = {"code": exc.code, "message": exc.message}
                if exc.data is not None:
                    err["data"] = exc.data
                self._write(stdout, {"jsonrpc": "2.0", "id": req_id, "error": err})
            except Exception as exc:  # never crash the transport
                log(f"internal error handling {req_id!r}: {exc}")
                if "id" not in req:
                    continue
                self._write(stdout, {"jsonrpc": "2.0", "id": req_id,
                                     "error": {"code": -32603, "message": "internal error",
                                               "data": {"ui_code": "Internal", "detail": str(exc)}}})
        return 0

    @staticmethod
    def _write(stdout, obj):
        stdout.write(json.dumps(obj, separators=(",", ":")) + "\n")
        stdout.flush()


def main(argv):
    parser = argparse.ArgumentParser(description="Chemical UI MCP stdio adapter")
    parser.add_argument("--cli", default=os.environ.get("CHEMICAL_UI_CLI"),
                        help="Path to the built ui_cli executable")
    parser.add_argument("--diff-script",
                        default=os.path.join(os.path.dirname(os.path.abspath(__file__)), "ui-diff.py"),
                        help="Path to the real PNG diff helper")
    parser.add_argument("--artifact-dir",
                        default=os.environ.get("CHEMICAL_UI_MCP_ARTIFACTS"),
                        help="Directory for default screenshots/captures")
    parser.add_argument("--timeout", type=float, default=DEFAULT_TIMEOUT,
                        help="Default ui_cli subprocess timeout in seconds")
    parser.add_argument("--version", action="store_true")
    args = parser.parse_args(argv)
    if args.version:
        print(f"{SERVER_NAME} {SERVER_VERSION}")
        return 0
    if not args.cli:
        exe_name = "ui_cli.exe" if IS_WINDOWS else "ui_cli"
        default_cli = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                                   "lang", "tests", "ui", "build", "cli", exe_name)
        args.cli = default_cli
    if not os.path.isfile(args.cli) or (not IS_WINDOWS and not os.access(args.cli, os.X_OK)):
        log(f"ui_cli is not executable: {args.cli}")
        return 1
    if not os.path.isfile(args.diff_script):
        log(f"ui-diff.py is missing: {args.diff_script}")
        return 1
    scratch = os.environ.get("TMPDIR") or ("/tmp" if not IS_WINDOWS else tempfile.gettempdir())
    artifact_dir = args.artifact_dir or os.path.join(
        scratch, f"chemical-ui-mcp-{os.getpid()}")
    os.makedirs(artifact_dir, exist_ok=True)
    server = McpServer(args.cli, args.diff_script, artifact_dir, args.timeout)
    return server.serve(sys.stdin, sys.stdout)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
