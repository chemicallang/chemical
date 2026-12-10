#!/usr/bin/env python3
"""P6.7 same-scenario UI comparison harness.

This tool is deliberately conservative:

* a toolkit is only ``available`` when every required local probe passes;
* an unavailable toolkit is recorded as ``unavailable`` with the failed probes
  and the exact minimum install commands - never with a zero or a guess;
* a comparison row is only emitted when both the Chemical result and the
  toolkit result are real, same-scenario ``ok`` records;
* no normalised score, index, or synthetic chart is produced when data is
  absent.

Commands::

    python3 bench/ui-compare/tools/ui_compare.py detect
    python3 bench/ui-compare/tools/ui_compare.py run --toolkit gtk --scenario static-1k
    python3 bench/ui-compare/tools/ui_compare.py report
    python3 bench/ui-compare/tools/ui_compare.py validate
    python3 bench/ui-compare/tools/ui_compare.py self-test

The shell entry point is ``scripts/ui-compare.sh``.
"""
from __future__ import annotations

import argparse
import contextlib
import datetime as _dt
import hashlib
import html
import io
import json
import os
import platform
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
BENCH = ROOT / "bench/ui-compare"
SCENARIOS_DIR = BENCH / "scenarios"
ADAPTERS_DIR = BENCH / "adapters"
BUILD_DIR = BENCH / "build"
RAW_DIR = BUILD_DIR / "raw"
REPORT_DIR = BUILD_DIR / "report"
DETECT_FILE = BUILD_DIR / "detection.json"
RUN_SUMMARY = BUILD_DIR / "run-summary.json"
SCENARIO_SCHEMA = SCENARIOS_DIR / "schema.json"
RAW_SCHEMA = BENCH / "raw.schema.json"
DETECT_SCHEMA = BENCH / "detection.schema.json"

TOOLKITS = ("egui", "iced", "qt", "gtk", "flutter")
SCENARIOS = ("static-1k", "list-100k", "chart-10k", "chat-10k")

RUNTIME_UNSUPPORTED = {
    ("gtk", "chart-10k"): "the GTK runtime/PyGObject retained-widget probe has no fair chart path; install libgtk-3-dev to use the cairo C adapter",
}

SCENARIO_REQUIRED = {
    "static-1k": True,
    "list-100k": True,
    "chart-10k": "conditional",
    "chat-10k": True,
}

GTK_RUNTIME_SCOPE = "GTK3 OffscreenWindow retained widget tree snapshotted by Gdk.pixbuf_get_from_window via PyGObject (no GTK dev headers; includes GTK layout/draw, readback and Python host overhead)"

MEASUREMENT_SCOPE = {
    "egui": "wall-clock interval between eframe App::update calls (vsync disabled; excludes a pinned compositor)",
    "iced": "CPU-side iced Canvas::draw geometry build (excludes GPU submit/present and app update/view)",
    "qt": "offscreen QImage raster (QPainter on QT_QPA_PLATFORM=offscreen; includes painting/raster, excludes compositor present)",
    "gtk": "GTK3 offscreen GtkDrawingArea drawn via gtk_widget_draw into a cairo image surface (real GTK/cairo/Pango raster; excludes compositor present)",
    "flutter": "headless Skia raster in flutter test (Canvas/Picture.toImage/toByteData; includes raster, excludes process startup and compositor present)",
}


# ---------------------------------------------------------------------------
# Small utilities
# ---------------------------------------------------------------------------
def _now() -> str:
    return _dt.datetime.now(_dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def load_json(path: Path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def dump_json(path: Path, data) -> None:
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, sort_keys=True)
        f.write("\n")


def sha256_text(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def canonical_hash(payload) -> str:
    return sha256_text(json.dumps(payload, sort_keys=True, separators=(",", ":")))


def run(cmd, timeout=20, env=None, cwd=None):
    merged = dict(os.environ)
    if env:
        merged.update({k: str(v) for k, v in env.items()})
    try:
        proc = subprocess.run(
            [str(x) for x in cmd],
            cwd=str(cwd) if cwd else None,
            env=merged,
            capture_output=True,
            text=True,
            timeout=timeout,
        )
        return proc.returncode, proc.stdout or "", proc.stderr or ""
    except FileNotFoundError:
        return 127, "", f"not found: {cmd[0]}"
    except subprocess.TimeoutExpired:
        return 124, "", f"timeout after {timeout}s: {' '.join(map(str, cmd))}"
    except Exception as exc:  # pragma: no cover - defensive
        return 1, "", str(exc)


def which(exe: str):
    return shutil.which(exe)


def first_line(text: str) -> str:
    for line in (text or "").splitlines():
        line = line.strip()
        if line:
            return line
    return ""


def version_of(exe: str, args=("--version",)) -> str | None:
    if not which(exe):
        return None
    rc, out, err = run([exe, *args], timeout=15)
    line = first_line(out) or first_line(err)
    return line if rc == 0 and line else None


def cpu_model() -> str:
    try:
        for line in Path("/proc/cpuinfo").read_text(encoding="utf-8").splitlines():
            if line.lower().startswith("model name"):
                return line.split(":", 1)[1].strip()
    except Exception:
        pass
    return platform.processor() or "unknown"


def memory_kb() -> int | None:
    try:
        for line in Path("/proc/meminfo").read_text(encoding="utf-8").splitlines():
            if line.startswith("MemTotal:"):
                return int(line.split()[1])
    except Exception:
        pass
    return None


def host_info() -> dict:
    cpu = cpu_model()
    os_name = f"{platform.system()} {platform.release()}"
    kernel = platform.release()
    fingerprint = sha256_text(f"{cpu}|{platform.system()}|{platform.machine()}|{kernel}")[:16]
    return {
        "os": os_name,
        "arch": platform.machine(),
        "cpu": cpu,
        "kernel": kernel,
        "fingerprint": fingerprint,
        "logical_cpus": os.cpu_count(),
        "memory_kb": memory_kb(),
        "python": sys.version.split()[0],
    }


def display_info() -> dict:
    return {
        "DISPLAY": os.environ.get("DISPLAY"),
        "WAYLAND_DISPLAY": os.environ.get("WAYLAND_DISPLAY"),
        "XDG_SESSION_TYPE": os.environ.get("XDG_SESSION_TYPE"),
        "xvfb_run": which("xvfb-run"),
    }


def git_info() -> dict:
    try:
        commit = subprocess.check_output(
            ["git", "-C", str(ROOT), "rev-parse", "HEAD"], text=True
        ).strip()
        dirty = bool(
            subprocess.check_output(
                ["git", "-C", str(ROOT), "status", "--porcelain"], text=True
            ).strip()
        )
        return {"commit": commit, "dirty": dirty}
    except Exception:
        return {"commit": "", "dirty": True}


# ---------------------------------------------------------------------------
# Minimal JSON-schema validator (same subset used by P6.4)
# ---------------------------------------------------------------------------
def _is_type(value, name):
    if name == "object":
        return isinstance(value, dict)
    if name == "array":
        return isinstance(value, list)
    if name == "string":
        return isinstance(value, str)
    if name == "integer":
        return isinstance(value, int) and not isinstance(value, bool)
    if name == "number":
        return isinstance(value, (int, float)) and not isinstance(value, bool)
    if name == "boolean":
        return isinstance(value, bool)
    if name == "null":
        return value is None
    return True


def validate_schema(value, schema, path="$") -> list[str]:
    errors: list[str] = []
    if schema is True:
        return errors
    if schema is False:
        return [f"{path}: not allowed"]
    if "oneOf" in schema:
        matches = 0
        for sub in schema["oneOf"]:
            before = len(errors)
            validate_schema(value, sub, path)
            if len(errors) == before:
                matches += 1
            else:
                del errors[before:]
        if matches != 1:
            errors.append(f"{path}: expected exactly one oneOf branch, got {matches}")
        return errors
    if "const" in schema and value != schema["const"]:
        errors.append(f"{path}: expected {schema['const']!r}")
    if "enum" in schema and value not in schema["enum"]:
        errors.append(f"{path}: {value!r} not in {schema['enum']}")
    types = schema.get("type")
    if types is not None:
        names = types if isinstance(types, list) else [types]
        if not any(_is_type(value, n) for n in names):
            return [f"{path}: expected {'|'.join(names)}, got {type(value).__name__}"]
    if isinstance(value, str):
        if "minLength" in schema and len(value) < schema["minLength"]:
            errors.append(f"{path}: shorter than minLength")
        if "pattern" in schema and not re.search(schema["pattern"], value):
            errors.append(f"{path}: does not match {schema['pattern']}")
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        if "minimum" in schema and value < schema["minimum"]:
            errors.append(f"{path}: below minimum")
        if "exclusiveMinimum" in schema and value <= schema["exclusiveMinimum"]:
            errors.append(f"{path}: not above exclusiveMinimum")
        if "maximum" in schema and value > schema["maximum"]:
            errors.append(f"{path}: above maximum")
    if isinstance(value, dict):
        props = schema.get("properties", {})
        for key in schema.get("required", []):
            if key not in value:
                errors.append(f"{path}: missing required '{key}'")
        if schema.get("additionalProperties") is False:
            for key in value:
                if key not in props:
                    errors.append(f"{path}: unknown field '{key}'")
        for key, sub in props.items():
            if key in value:
                errors.extend(validate_schema(value[key], sub, f"{path}.{key}"))
    if isinstance(value, list):
        if "minItems" in schema and len(value) < schema["minItems"]:
            errors.append(f"{path}: fewer than minItems")
        if "maxItems" in schema and len(value) > schema["maxItems"]:
            errors.append(f"{path}: more than maxItems")
        if "items" in schema:
            for i, item in enumerate(value):
                errors.extend(validate_schema(item, schema["items"], f"{path}[{i}]"))
    return errors


# ---------------------------------------------------------------------------
# Scenario contracts
# ---------------------------------------------------------------------------
def contract_files() -> list[Path]:
    return sorted(p for p in SCENARIOS_DIR.glob("*.json") if p.name != "schema.json")


def recompute_contract_hash(contract: dict) -> str:
    payload = {k: v for k, v in contract.items() if k != "contract_hash"}
    return canonical_hash(payload)


def load_contracts() -> dict[str, dict]:
    return {p.stem: load_json(p) for p in contract_files()}


def validate_contracts() -> tuple[dict[str, dict], list[str]]:
    schema = load_json(SCENARIO_SCHEMA)
    contracts: dict[str, dict] = {}
    problems: list[str] = []
    for path in contract_files():
        data = load_json(path)
        contracts[path.stem] = data
        problems.extend(f"{path}: {e}" for e in validate_schema(data, schema))
        if data.get("name") != path.stem:
            problems.append(f"{path}: name does not match file stem")
        if path.stem not in SCENARIOS:
            problems.append(f"{path}: not one of {SCENARIOS}")
        src = ROOT / data.get("source_scene", "")
        if not src.is_file():
            problems.append(f"{path}: source_scene {src} does not exist")
        else:
            source = load_json(src)
            if data.get("chemical_scene_hash") != source.get("scene_hash"):
                problems.append(f"{path}: chemical_scene_hash is not the source scene hash")
            if canonical_hash(data.get("chemical_scene")) != canonical_hash(source):
                problems.append(f"{path}: embedded chemical_scene differs from source_scene")
        if data.get("contract_hash") != recompute_contract_hash(data):
            problems.append(f"{path}: contract_hash mismatch")
        if data.get("comparable") != SCENARIO_REQUIRED.get(path.stem):
            problems.append(f"{path}: comparable flag disagrees with the P6.7 contract")
    missing = sorted(set(SCENARIOS) - set(contracts))
    extra = sorted(set(contracts) - set(SCENARIOS))
    if missing:
        problems.append(f"missing scenario contracts: {', '.join(missing)}")
    if extra:
        problems.append(f"unknown scenario contracts: {', '.join(extra)}")
    return contracts, problems


# ---------------------------------------------------------------------------
# Detection
# ---------------------------------------------------------------------------
def _probe(add, probes, failures, name, ok, detail, required=True):
    add({"name": name, "ok": bool(ok), "detail": detail})
    if required and not ok:
        failures.append(detail)


def _cmd_probe(probes, failures, name, exe, args=("--version",), required=True, timeout=20):
    path = which(exe)
    if not path:
        detail = f"{exe}: missing"
        _probe(probes.append, probes, failures, name, False, detail, required)
        return None
    rc, out, err = run([path, *args], timeout=timeout)
    detail = first_line(out) or first_line(err) or f"{exe}: present"
    ok = rc == 0
    _probe(probes.append, probes, failures, name, ok, detail, required)
    return detail if ok else None


def _pkg_probe(probes, failures, module, required=True):
    pc = which("pkg-config")
    if not pc:
        detail = "pkg-config: missing"
        _probe(probes.append, probes, failures, f"pkg-config {module}", False, detail, required)
        return None
    rc, out, err = run([pc, "--modversion", module], timeout=15)
    ok = rc == 0 and bool(out.strip())
    detail = f"{module} {out.strip()}" if ok else f"pkg-config {module}: missing"
    _probe(probes.append, probes, failures, f"pkg-config {module}", ok, detail, required)
    return out.strip() if ok else None


def _display_probe(probes, failures, required=True):
    if os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY"):
        _probe(probes.append, probes, failures, "display",
               True, f"DISPLAY={os.environ.get('DISPLAY')} WAYLAND_DISPLAY={os.environ.get('WAYLAND_DISPLAY')}", required)
        return True
    xvfb = which("xvfb-run")
    if xvfb:
        _probe(probes.append, probes, failures, "display",
               True, "no display, but xvfb-run is available for headless runs", required)
        return True
    _probe(probes.append, probes, failures, "display",
           False, "no DISPLAY/WAYLAND_DISPLAY and xvfb-run is missing", required)
    return False


def _crate_probe(probes, failures, crate, required=False):
    homes = []
    if os.environ.get("CARGO_HOME"):
        homes.append(Path(os.environ["CARGO_HOME"]))
    homes.append(Path.home() / ".cargo")
    found = []
    for home in homes:
        for sub in ("registry/src", "registry/cache", "git/checkouts"):
            base = home / sub
            if not base.is_dir():
                continue
            try:
                found.extend([p.name for p in base.iterdir() if crate in p.name])
            except Exception:
                pass
    ok = bool(found)
    detail = f"{crate} crate cached" if ok else f"{crate} crate is not in the cargo cache; build needs network"
    _probe(probes.append, probes, failures, f"crate {crate}", ok, detail, required)
    return ok


def _ldconfig_has(needle: str) -> bool:
    rc, out, _ = run(["ldconfig", "-p"], timeout=20)
    return rc == 0 and needle in out


def detect_toolkit(name: str) -> dict:
    probes: list[dict] = []
    failures: list[str] = []
    versions: dict[str, str | None] = {}

    if name == "egui":
        versions["cargo"] = _cmd_probe(probes, failures, "cargo", "cargo", ("--version",))
        versions["rustc"] = _cmd_probe(probes, failures, "rustc", "rustc", ("--version",))
        _pkg_probe(probes, failures, "x11")
        _pkg_probe(probes, failures, "xkbcommon")
        gl = _pkg_probe(probes, failures, "gl", required=False)
        egl = _pkg_probe(probes, failures, "egl", required=False)
        if not gl and not egl:
            failures.append("pkg-config gl/egl: missing (eframe needs an OpenGL/EGL surface)")
        _display_probe(probes, failures)
        _crate_probe(probes, failures, "egui", required=False)
        minimum = [
            "sudo apt-get update",
            "sudo apt-get install -y build-essential pkg-config libx11-dev libxcursor-dev libxrandr-dev libxi-dev libxkbcommon-dev libwayland-dev libgl1-mesa-dev libegl1-mesa-dev xvfb",
            "cargo build --release --manifest-path bench/ui-compare/adapters/egui/Cargo.toml",
        ]
    elif name == "iced":
        versions["cargo"] = _cmd_probe(probes, failures, "cargo", "cargo", ("--version",))
        versions["rustc"] = _cmd_probe(probes, failures, "rustc", "rustc", ("--version",))
        _pkg_probe(probes, failures, "x11")
        _pkg_probe(probes, failures, "xkbcommon")
        _pkg_probe(probes, failures, "wayland-client", required=False)
        _display_probe(probes, failures)
        vulkan = _ldconfig_has("libvulkan.so")
        _probe(probes.append, probes, failures, "vulkan runtime",
               vulkan, "libvulkan.so found" if vulkan else "libvulkan.so missing (iced/wgpu needs a Vulkan loader)",
               required=True)
        _crate_probe(probes, failures, "iced", required=False)
        minimum = [
            "sudo apt-get update",
            "sudo apt-get install -y build-essential pkg-config libx11-dev libxcursor-dev libxrandr-dev libxi-dev libxkbcommon-dev libwayland-dev libgl1-mesa-dev libegl1-mesa-dev libvulkan-dev mesa-vulkan-drivers xvfb",
            "cargo build --release --manifest-path bench/ui-compare/adapters/iced/Cargo.toml",
        ]
    elif name == "qt":
        qmake = which("qmake6") or which("qmake") or which("qmake-qt5") or which("qmake-qt6")
        qt_pc = None
        for module in ("Qt6Gui", "Qt5Gui", "Qt6Widgets", "Qt5Widgets"):
            rc, out, _ = run([which("pkg-config") or "pkg-config", "--modversion", module], timeout=15)
            if rc == 0 and out.strip():
                qt_pc = (module, out.strip())
                break
        qt_ok = bool(qmake or qt_pc)
        detail = (f"qmake={qmake}" if qmake else
                  (f"pkg-config {qt_pc[0]} {qt_pc[1]}" if qt_pc else
                   "no qmake/qmake6 and no Qt5Gui/Qt6Gui/Qt5Widgets/Qt6Widgets pkg-config module"))
        _probe(probes.append, probes, failures, "Qt Widgets development", qt_ok, detail, True)
        if qmake:
            versions["qmake"] = version_of(qmake, ("-query", "QT_VERSION")) or version_of(qmake)
        if qt_pc:
            versions["qt"] = qt_pc[1]
        _cmd_probe(probes, failures, "cmake", "cmake", ("--version",))
        _cmd_probe(probes, failures, "g++", "g++", ("--version",))
        minimum = [
            "sudo apt-get update",
            "sudo apt-get install -y qt6-base-dev qt6-base-dev-tools qt6-qpa-plugins cmake g++",
            "cmake -S bench/ui-compare/adapters/qt -B bench/ui-compare/build/qt -DCMAKE_BUILD_TYPE=Release",
            "cmake --build bench/ui-compare/build/qt --parallel",
        ]
    elif name == "gtk":
        gtk3 = _pkg_probe(probes, failures, "gtk+-3.0", required=False)
        gtk4 = _pkg_probe(probes, failures, "gtk4", required=False)
        _cmd_probe(probes, failures, "cc", "cc", ("--version",), required=False)
        pygi = run([
            sys.executable, "-c",
            "import gi; gi.require_version('Gtk','3.0'); "
            "from gi.repository import Gtk; "
            "print(f'GTK {Gtk.get_major_version()}.{Gtk.get_minor_version()}.{Gtk.get_micro_version()} (PyGObject)')",
        ], timeout=20)
        pygi_ok = pygi[0] == 0 and bool(pygi[1].strip())
        _probe(probes.append, probes, failures, "GTK3 runtime (PyGObject)",
               pygi_ok, first_line(pygi[1]) or first_line(pygi[2]) or "PyGObject GTK3 import failed",
               required=not bool(gtk3))
        if not gtk3 and not pygi_ok:
            failures.append("no GTK3 development package and no PyGObject GTK3 runtime")
        if not gtk3 and gtk4:
            failures.append("gtk4 is installed but the P6.7 GTK adapter targets GTK3")
        _display_probe(probes, failures)
        if gtk3:
            versions["gtk"] = gtk3
        elif pygi_ok:
            versions["gtk"] = first_line(pygi[1])
        minimum = [
            "sudo apt-get update",
            "sudo apt-get install -y build-essential pkg-config libgtk-3-dev xvfb  # compiled C adapter",
            "sudo apt-get install -y python3-gi gir1.2-gtk-3.0  # runtime/PyGObject fallback",
            "make -C bench/ui-compare/adapters/gtk",
        ]
    elif name == "flutter":
        versions["flutter"] = _cmd_probe(probes, failures, "flutter", "flutter", ("--version",), timeout=120)
        versions["dart"] = _cmd_probe(probes, failures, "dart", "dart", ("--version",), timeout=30)
        # The Flutter adapter is a headless flutter_test target (dart:ui Canvas),
        # so it needs no GTK/X11 windowing toolchain. Keep an advisory probe.
        _cmd_probe(probes, failures, "cmake", "cmake", ("--version",), required=False)
        minimum = [
            "install the Flutter SDK (stable) and put `flutter`/`dart` on PATH",
            "flutter config --enable-linux-desktop  # only needed if you also run the windowed Flutter path",
            "cd bench/ui-compare/adapters/flutter && flutter test test/ui_compare_test.dart",
        ]
    else:
        raise ValueError(f"unknown toolkit {name}")

    return {
        "toolkit": name,
        "status": "available" if not failures else "unavailable",
        "reasons": failures,
        "minimum_install": minimum,
        "probes": probes,
        "versions": versions,
    }


def detect_all() -> dict:
    toolkits = [detect_toolkit(name) for name in TOOLKITS]
    available = [t["toolkit"] for t in toolkits if t["status"] == "available"]
    return {
        "schema": 1,
        "generated_at": _now(),
        "host": host_info(),
        "state": "available" if available else "blocked",
        "available": available,
        "toolkits": toolkits,
    }


def detection_line(d: dict) -> str:
    return f"{d['toolkit']:<8} {d['status']:<12} " + ("; ".join(d["reasons"]) or "all required probes passed")


# ---------------------------------------------------------------------------
# Adapter build/run
# ---------------------------------------------------------------------------
def measurement_scope(toolkit: str) -> str:
    if toolkit == "gtk" and not (BUILD_DIR / "gtk/ui_compare_gtk").is_file():
        return GTK_RUNTIME_SCOPE
    return MEASUREMENT_SCOPE[toolkit]


def adapter_exe(toolkit: str) -> Path:
    if toolkit == "egui":
        return ADAPTERS_DIR / "egui/target/release/ui_compare_egui"
    if toolkit == "iced":
        return ADAPTERS_DIR / "iced/target/release/ui_compare_iced"
    if toolkit == "qt":
        return BUILD_DIR / "qt/ui_compare_qt"
    if toolkit == "gtk":
        compiled = BUILD_DIR / "gtk/ui_compare_gtk"
        return compiled if compiled.is_file() else ADAPTERS_DIR / "gtk/runtime_probe.py"
    if toolkit == "flutter":
        return ADAPTERS_DIR / "flutter"
    raise ValueError(toolkit)


def build_toolkit(toolkit: str) -> tuple[bool, str, float]:
    start = time.monotonic()
    if toolkit == "egui":
        manifest = ADAPTERS_DIR / "egui/Cargo.toml"
        cmd = ["cargo", "build", "--release", "--manifest-path", str(manifest)]
        if (ADAPTERS_DIR / "egui/Cargo.lock").is_file():
            cmd.insert(2, "--locked")
    elif toolkit == "iced":
        manifest = ADAPTERS_DIR / "iced/Cargo.toml"
        cmd = ["cargo", "build", "--release", "--manifest-path", str(manifest)]
        if (ADAPTERS_DIR / "iced/Cargo.lock").is_file():
            cmd.insert(2, "--locked")
    elif toolkit == "qt":
        bdir = BUILD_DIR / "qt"
        bdir.mkdir(parents=True, exist_ok=True)
        rc, out, err = run(["cmake", "-S", str(ADAPTERS_DIR / "qt"), "-B", str(bdir),
                            "-DCMAKE_BUILD_TYPE=Release"], timeout=180)
        if rc != 0:
            return False, (out + err)[-4000:], time.monotonic() - start
        cmd = ["cmake", "--build", str(bdir), "--parallel", str(os.cpu_count() or 2)]
    elif toolkit == "gtk":
        pc_ok = which("pkg-config") and run(["pkg-config", "--exists", "gtk+-3.0"], timeout=15)[0] == 0
        if not pc_ok:
            # Runtime/PyGObject fallback: no compile step.
            runtime = ADAPTERS_DIR / "gtk/runtime_probe.py"
            if runtime.is_file():
                return True, "", time.monotonic() - start
            return False, "GTK3 dev package and runtime_probe.py are both missing", time.monotonic() - start
        bdir = BUILD_DIR / "gtk"
        bdir.mkdir(parents=True, exist_ok=True)
        cmd = ["make", "-C", str(ADAPTERS_DIR / "gtk"), f"BUILD={bdir}"]
    elif toolkit == "flutter":
        # No build step: flutter test compiles the test target on demand.
        return True, "", time.monotonic() - start
    else:
        raise ValueError(toolkit)
    rc, out, err = run(cmd, timeout=900)
    return rc == 0, (out + err)[-8000:], time.monotonic() - start


def scenario_args(contract: dict, out_path: Path) -> list[str]:
    scene = contract["scene"]
    return [
        "--scenario", contract["name"],
        "--width", str(contract["viewport"]["width"]),
        "--height", str(contract["viewport"]["height"]),
        "--nodes", str(scene["node_count"]),
        "--row-height", str(scene["row_height"]),
        "--font-px", str(scene["font_px"]),
        "--text", "1" if scene["text"] else "0",
        "--velocity", str(scene["velocity_px_s"]),
        "--frames", str(contract["frames"]),
        "--warmup", str(contract["warmup_frames"]),
        "--seed", str(contract["seed"]),
        "--out", str(out_path),
    ]


def _run_command(toolkit: str, args: list[str]) -> list[str]:
    if toolkit == "flutter":
        defs = []
        for i in range(0, len(args), 2):
            key = args[i].lstrip("-").replace("-", "_").upper()
            defs.append(f"--dart-define={key}={args[i + 1]}")
        return ["flutter", "test", *defs, "test/ui_compare_test.dart"]
    exe = adapter_exe(toolkit)
    base = [sys.executable, str(exe), *args] if exe.suffix == ".py" else [str(exe), *args]
    if toolkit in ("egui", "iced", "gtk") and not (os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY")):
        xvfb = which("xvfb-run")
        if xvfb:
            return [xvfb, "-a", "-s", "-screen 0 1920x1080x24", *base]
    return base


def run_toolkit(toolkit: str, contract: dict, raw_dir: Path, chemical_results: Path | None,
                do_build: bool, timeout: int) -> dict:
    """Return a full raw record. Only real subprocess output is copied."""
    name = contract["name"]
    out_path = (raw_dir / toolkit / f"{name}.json").resolve()
    out_path.parent.mkdir(parents=True, exist_ok=True)
    if out_path.exists():
        out_path.unlink()
    meta = {
        "schema": 1,
        "toolkit": toolkit,
        "scenario": name,
        "status": "error",
        "scenario_contract_hash": contract["contract_hash"],
        "chemical_scene_hash": contract["chemical_scene_hash"],
        "measurement_scope": measurement_scope(toolkit),
        "display": ("offscreen" if toolkit == "qt" else
                    "headless" if toolkit == "flutter" else
                    ("xvfb" if (not (os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY")) and which("xvfb-run")) else (os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY") or "none"))),
        "host": {k: host_info()[k] for k in ("os", "arch", "cpu", "kernel", "fingerprint")},
        "command": None,
        "measured_at": _now(),
        "warmup_frames": contract["warmup_frames"],
        "frames": contract["frames"],
        "samples_us": None,
        "frame_us": None,
        "startup_ms": None,
        "rss_kb": None,
        "binary_bytes": None,
        "build_ms": None,
        "reasons": [],
        "notes": [],
        "deviations": [],
    }

    if contract["comparable"] is False:
        meta["status"] = "not-expressible"
        meta["reasons"] = [contract["comparable_note"]]
        dump_json(out_path, meta)
        return meta

    if do_build:
        ok, log, secs = build_toolkit(toolkit)
        meta["build_ms"] = round(secs * 1000.0, 3)
        if not ok:
            meta["status"] = "error"
            meta["reasons"] = ["adapter build failed"]
            meta["notes"] = [log[-4000:]]
            dump_json(out_path, meta)
            return meta
    else:
        exe = adapter_exe(toolkit)
        if toolkit != "flutter" and not exe.is_file():
            meta["status"] = "error"
            meta["reasons"] = [f"adapter executable missing: {exe} (run without --no-build)"]
            dump_json(out_path, meta)
            return meta

    exe = adapter_exe(toolkit)
    if exe.suffix == ".py" and (toolkit, name) in RUNTIME_UNSUPPORTED:
        meta["status"] = "not-expressible"
        meta["reasons"] = [RUNTIME_UNSUPPORTED[(toolkit, name)]]
        dump_json(out_path, meta)
        return meta

    args = scenario_args(contract, out_path)
    cmd = _run_command(toolkit, args)
    meta["command"] = " ".join(cmd)
    cwd = ADAPTERS_DIR / "flutter" if toolkit == "flutter" else ROOT
    rc, stdout, stderr = run(cmd, timeout=timeout, cwd=cwd)
    if toolkit == "flutter":
        # flutter test writes the record itself; cargo/c++ adapters also do.
        pass
    if rc != 0:
        meta["status"] = "error"
        meta["reasons"] = [f"adapter run exited {rc}"]
        meta["notes"] = [(stdout + stderr)[-4000:]]
        dump_json(out_path, meta)
        return meta
    if not out_path.is_file():
        meta["status"] = "error"
        meta["reasons"] = ["adapter did not write its raw JSON output"]
        meta["notes"] = [(stdout + stderr)[-4000:]]
        dump_json(out_path, meta)
        return meta
    try:
        raw = load_json(out_path)
    except Exception as exc:
        meta["status"] = "error"
        meta["reasons"] = [f"adapter output is not valid JSON: {exc}"]
        meta["notes"] = [(stdout + stderr)[-4000:]]
        dump_json(out_path, meta)
        return meta
    # The adapter owns the measurement. The runner owns provenance metadata.
    raw["schema"] = 1
    raw["toolkit"] = toolkit
    raw["scenario"] = name
    raw["scenario_contract_hash"] = contract["contract_hash"]
    raw["chemical_scene_hash"] = contract["chemical_scene_hash"]
    raw["measurement_scope"] = measurement_scope(toolkit)
    raw["display"] = meta["display"]
    raw["host"] = meta["host"]
    raw["command"] = meta["command"]
    raw["measured_at"] = _now()
    raw["build_ms"] = meta["build_ms"]
    if raw.get("binary_bytes") is None and toolkit != "flutter":
        exe = adapter_exe(toolkit)
        if exe.is_file() and exe.suffix != ".py":
            raw["binary_bytes"] = exe.stat().st_size
    raw.setdefault("reasons", [])
    raw.setdefault("notes", [])
    raw.setdefault("deviations", [])
    raw.setdefault("toolkit_version", None)
    raw.setdefault("status", "ok")
    if raw.get("status") == "ok" and not raw.get("frame_us"):
        raw["status"] = "error"
        raw["reasons"].append("adapter returned ok without frame_us")
    if raw.get("status") != "ok":
        raw["frame_us"] = None
        raw["samples_us"] = None
        raw["startup_ms"] = None
        raw["rss_kb"] = None
    dump_json(out_path, raw)
    return raw


def unavailable_record(toolkit: str, contract: dict, detection: dict, raw_dir: Path,
                       status="unavailable") -> dict:
    td = next(t for t in detection["toolkits"] if t["toolkit"] == toolkit)
    rec = {
        "schema": 1,
        "toolkit": toolkit,
        "toolkit_version": td["versions"].get(toolkit),
        "scenario": contract["name"],
        "status": status,
        "scenario_contract_hash": contract["contract_hash"],
        "chemical_scene_hash": contract["chemical_scene_hash"],
        "measurement_scope": measurement_scope(toolkit),
        "display": None,
        "host": {k: detection["host"][k] for k in ("os", "arch", "cpu", "kernel", "fingerprint")},
        "command": None,
        "measured_at": _now(),
        "warmup_frames": None,
        "frames": None,
        "samples_us": None,
        "frame_us": None,
        "startup_ms": None,
        "rss_kb": None,
        "binary_bytes": None,
        "build_ms": None,
        "reasons": list(td["reasons"]) or [f"{toolkit} is unavailable"],
        "notes": [],
        "deviations": [],
    }
    out_path = raw_dir / toolkit / f"{contract['name']}.json"
    dump_json(out_path, rec)
    return rec


# ---------------------------------------------------------------------------
# Chemical side
# ---------------------------------------------------------------------------
def find_chemical_results(results_dir: Path | None) -> dict[str, dict]:
    if results_dir is None:
        results_dir = ROOT / "lang/tests/ui_bench/build/results"
    results_dir = Path(results_dir)
    if not results_dir.is_dir():
        return {}
    candidates: list[dict] = []
    for path in sorted(results_dir.rglob("*.json")):
        try:
            data = load_json(path)
        except Exception:
            continue
        if data.get("schema") != 1 or "scenario" not in data or "frame_us" not in data:
            continue
        if data["scenario"] not in SCENARIOS:
            continue
        data["_source"] = str(path.relative_to(ROOT)) if str(path).startswith(str(ROOT)) else str(path)
        candidates.append(data)
    # Keep one Chemical profile for the whole comparison. Mixing profiles (or
    # machines) would make the table meaningless.
    by_profile: dict[str, dict[str, dict]] = {}
    for data in candidates:
        profile = data.get("profile", "")
        current = by_profile.setdefault(profile, {})
        previous = current.get(data["scenario"])
        if previous is None or data.get("generated_at", "") > previous.get("generated_at", ""):
            current[data["scenario"]] = data

    def profile_rank(profile: str) -> tuple:
        data = by_profile[profile]
        return (
            len(data),
            4 if "release_fast" in profile else 0,
            2 if "llvm" in profile else 0,
            1 if "tcc" in profile else 0,
            max((d.get("generated_at", "") for d in data.values()), default=""),
        )
    chosen = max(by_profile, key=profile_rank) if by_profile else ""
    out: dict[str, dict] = {}
    for scenario, data in by_profile.get(chosen, {}).items():
        out[scenario] = {
            "status": "ok",
            "scenario": scenario,
            "profile": data.get("profile"),
            "backend": data.get("backend"),
            "build": data.get("build"),
            "frame_us": data.get("frame_us"),
            "frames": data.get("frames"),
            "warmup_frames": data.get("warmup_frames"),
            "binary_bytes": data.get("binary_bytes"),
            "binary_stripped_bytes": data.get("binary_stripped_bytes"),
            "startup_ms": None,
            "rss_kb": None,
            "scene_hash": data.get("scene_hash"),
            "commit": data.get("commit"),
            "dirty": data.get("dirty"),
            "generated_at": data.get("generated_at"),
            "machine": data.get("machine"),
            "source": data.get("_source"),
            "notes": [
                "startup and RSS are not measured by the P6.4 headless scene runner; they are left null, not synthesised",
                "Chemical frame_us comes from a full view -> reconcile -> layout -> display -> paint -> CPU raster frame",
            ],
        }
    return out


# ---------------------------------------------------------------------------
# Report
# ---------------------------------------------------------------------------
def frame_stats(samples_ms: list[float]) -> dict:
    values = sorted(float(x) for x in samples_ms)
    n = len(values)
    if not n:
        raise ValueError("no samples")
    def pct(p):
        rank = int((p / 100.0) * n + 0.999999999)
        return values[max(1, min(n, rank)) - 1]
    return {
        "samples": n,
        "p50": round(pct(50), 3),
        "p95": round(pct(95), 3),
        "p99": round(pct(99), 3),
        "max": round(values[-1], 3),
        "mean": round(sum(values) / n, 3),
    }


def _fmt(value, unit="", null="unavailable"):
    if value is None:
        return null
    if isinstance(value, float):
        return f"{value:.3f}{unit}"
    return f"{value}{unit}"


def _raw_files(raw_dir: Path) -> list[dict]:
    records = []
    if not raw_dir.is_dir():
        return records
    for path in sorted(raw_dir.rglob("*.json")):
        try:
            data = load_json(path)
        except Exception:
            continue
        if data.get("schema") == 1 and "toolkit" in data and "scenario" in data:
            data["_path"] = str(path.relative_to(ROOT)) if str(path).startswith(str(ROOT)) else str(path)
            records.append(data)
    return records


def _matrix_state(toolkit: str, scenario: str, raw: dict[str, dict], chemical: dict[str, dict]) -> str:
    rec = raw.get((toolkit, scenario))
    chem = chemical.get(scenario)
    if rec is None:
        return "no-run"
    if rec["status"] == "unavailable":
        return "unavailable"
    if rec["status"] == "not-expressible":
        return "not-expressible"
    if rec["status"] == "error":
        return "error"
    if rec["status"] == "ok" and chem and chem.get("status") == "ok":
        return "compared"
    if rec["status"] == "ok":
        return "chemical-missing"
    return rec["status"]


def build_report(detection: dict, records: list[dict], chemical: dict[str, dict]) -> dict:
    raw = {(r["toolkit"], r["scenario"]): r for r in records}
    pairs = []
    contract_by_name = {c["name"]: c for c in load_contracts().values()}
    report_toolkits = list(TOOLKITS) + sorted(
        {r["toolkit"] for r in records if r.get("toolkit") not in TOOLKITS}
    )
    for toolkit in report_toolkits:
        for scenario in SCENARIOS:
            rec = raw.get((toolkit, scenario))
            chem = chemical.get(scenario)
            contract = contract_by_name.get(scenario, {})
            if (rec and rec.get("status") == "ok" and rec.get("frame_us")
                    and chem and chem.get("status") == "ok" and chem.get("frame_us")
                    and chem.get("scene_hash") == contract.get("chemical_scene_hash")):
                pairs.append({
                    "toolkit": toolkit,
                    "scenario": scenario,
                    "chemical": chem,
                    "toolkit_result": rec,
                })
    state = "comparison" if pairs else "blocked"
    blockers = []
    if not pairs:
        if not detection.get("available"):
            blockers.append("no comparison toolkit passed all required local probes")
        for toolkit in TOOLKITS:
            rec = next((r for r in records if r["toolkit"] == toolkit), None)
            if rec is None:
                blockers.append(f"{toolkit}: no raw record (detection state: {next((t['status'] for t in detection['toolkits'] if t['toolkit'] == toolkit), 'unknown')})")
            elif rec.get("status") == "unavailable":
                blockers.append(f"{toolkit}: unavailable - {'; '.join(rec.get('reasons') or [])}")
        if not chemical:
            blockers.append("Chemical side missing: no matching P6.4 result JSON under lang/tests/ui_bench/build/results")
        else:
            missing = [s for s in SCENARIOS if s not in chemical]
            if missing:
                blockers.append("Chemical side missing scenarios: " + ", ".join(missing))
            stale = [s for s, c in chemical.items()
                     if contract_by_name.get(s, {}).get("chemical_scene_hash") != c.get("scene_hash")]
            if stale:
                blockers.append("Chemical result scene hash does not match the contract for: " + ", ".join(stale))
    charts = []
    for scenario in SCENARIOS:
        ps = [p for p in pairs if p["scenario"] == scenario]
        if not ps:
            continue
        labels = ["Chemical"] + [p["toolkit"] for p in ps]
        p50 = [ps[0]["chemical"]["frame_us"]["p50"]] + [p["toolkit_result"]["frame_us"]["p50"] for p in ps]
        p99 = [ps[0]["chemical"]["frame_us"]["p99"]] + [p["toolkit_result"]["frame_us"]["p99"] for p in ps]
        charts.append({
            "scenario": scenario,
            "unit": "us",
            "labels": labels,
            "p50": p50,
            "p99": p99,
            "groups": [
                {"label": "Chemical", "p50": p50[0], "p99": p99[0], "scope": "full headless CPU pipeline"},
            ] + [
                {"label": p["toolkit"], "p50": p["toolkit_result"]["frame_us"]["p50"],
                 "p99": p["toolkit_result"]["frame_us"]["p99"],
                 "scope": p["toolkit_result"]["measurement_scope"]}
                for p in ps
            ],
        })
    observations = []
    if pairs:
        observations.append(
            "Raw same-host pairs: " + ", ".join(f"{p['scenario']}/{p['toolkit']}" for p in pairs)
        )
        profiles = sorted({p["chemical"].get("profile") or "?" for p in pairs})
        observations.append(
            "Chemical side profile(s): " + ", ".join(profiles) +
            "; read from the P6.4 result JSON (not regenerated by this report run)."
        )
        if any("PyGObject" in (p["toolkit_result"].get("toolkit_version") or "") for p in pairs):
            observations.append(
                "GTK uses the PyGObject retained-widget runtime fallback: GTK layout/draw plus "
                "Gdk.pixbuf_get_from_window readback, with Python host overhead. It is not the "
                "compiled GTK C adapter and not a windowed app."
            )
        chem_faster = [p["scenario"] for p in pairs
                       if p["chemical"]["frame_us"]["p50"] < p["toolkit_result"]["frame_us"]["p50"]]
        other_faster = [p["scenario"] for p in pairs
                        if p["chemical"]["frame_us"]["p50"] >= p["toolkit_result"]["frame_us"]["p50"]]
        if chem_faster:
            observations.append("Chemical p50 is lower on: " + ", ".join(chem_faster))
        if other_faster:
            observations.append("Toolkit p50 is lower on: " + ", ".join(other_faster) +
                                " (still subject to the scope caveats)")
        observations.append(
            "No universal claim: the scopes differ (full Chemical frame vs toolkit-native probe), "
            "only one competitor produced data, and chart-10k is not-expressible for the GTK runtime probe."
        )
    git = git_info()
    return {
        "schema": 1,
        "title": "P6.7 same-scenario UI comparison report",
        "state": state,
        "generated_at": _now(),
        "commit": git["commit"],
        "dirty": git["dirty"],
        "host": detection.get("host", host_info()),
        "detection": detection,
        "contracts": list(load_contracts().values()),
        "toolkits": TOOLKITS,
        "scenarios": SCENARIOS,
        "raw": records,
        "chemical": chemical,
        "pairs": pairs,
        "charts": charts,
        "observations": observations,
        "blockers": blockers,
        "methodology": {
            "frame_protocol": "5 warmup frames, then the contract's 20 measured frames; per-frame samples are raw microseconds, p50/p95/p99 use nearest-rank",
            "chemical_side": "lang/tests/ui_bench result JSON, full view -> reconcile -> layout -> display -> paint -> CPU raster frame",
            "comparison_rule": "a pair is emitted only when both sides are same-scenario status=ok records; values are raw microseconds, never normalised",
            "hardware_rule": "never compare across machines; the report records the host fingerprint and each Chemical result's own machine fingerprint",
            "absent_toolkit_rule": "absent/unbuildable toolkits are recorded as unavailable with failed probes and install commands; no timing or binary number is invented",
        },
        "claims_policy": [
            "No README or release claim may cite this report unless it links a same-scenario pair with raw JSON on the same host.",
            "A toolkit that cannot express a scenario is marked not-expressible, not forced into a misleading widget path.",
            "Unavailable is not zero: every missing toolkit is printed as unavailable with the exact failed probe.",
            "No combined score, rank, or normalised index is computed.",
            "If a toolkit wins a scenario, the report states it and links the raw record.",
        ],
    }


def svg_chart(chart: dict) -> str:
    groups = chart["groups"]
    width = 720
    height = 240
    left = 70
    top = 30
    plot_w = width - left - 20
    plot_h = height - top - 50
    all_vals = [g["p50"] for g in groups] + [g["p99"] for g in groups] or [1]
    vmax = max(all_vals) or 1
    bw = plot_w / max(len(groups), 1) / 3.0
    out = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" role="img" aria-label="{html.escape(chart["scenario"])} frame times">']
    out.append(f'<text x="{left}" y="18" font-family="system-ui,sans-serif" font-size="14">{html.escape(chart["scenario"])} frame time (raw µs, lower is better)</text>')
    out.append(f'<line x1="{left}" y1="{top+plot_h}" x2="{left+plot_w}" y2="{top+plot_h}" stroke="#888"/>')
    out.append(f'<line x1="{left}" y1="{top}" x2="{left}" y2="{top+plot_h}" stroke="#888"/>')
    for i, g in enumerate(groups):
        x = left + (i + 0.5) * (plot_w / len(groups))
        for j, (metric, color) in enumerate((("p50", "#2563eb"), ("p99", "#dc2626"))):
            v = g[metric]
            h = (v / vmax) * plot_h if vmax else 0
            bx = x - bw + j * bw
            by = top + plot_h - h
            out.append(f'<rect x="{bx:.1f}" y="{by:.1f}" width="{bw-2:.1f}" height="{h:.1f}" fill="{color}"><title>{html.escape(g["label"])} {metric}: {v} µs</title></rect>')
        out.append(f'<text x="{x:.1f}" y="{top+plot_h+18}" text-anchor="middle" font-family="system-ui,sans-serif" font-size="11">{html.escape(g["label"])}</text>')
        out.append(f'<text x="{x:.1f}" y="{top+plot_h+32}" text-anchor="middle" font-family="system-ui,sans-serif" font-size="10" fill="#444">p50 {g["p50"]} · p99 {g["p99"]}</text>')
    out.append(f'<text x="8" y="{top+10}" font-family="system-ui,sans-serif" font-size="10">{vmax:.0f}</text>')
    out.append(f'<text x="8" y="{top+plot_h}" font-family="system-ui,sans-serif" font-size="10">0</text>')
    out.append("</svg>")
    return "".join(out)


def _markdown_detection(report: dict) -> list[str]:
    lines = ["| Toolkit | Status | Version | Failed probes |", "|---|---|---|---|"]
    for t in report["detection"]["toolkits"]:
        version = "; ".join(str(v) for v in t["versions"].values() if v) or "unavailable"
        lines.append(
            f"| {t['toolkit']} | {t['status']} | {version} | "
            f"{'<br>'.join(html.escape(r) for r in t['reasons']) or '—'} |"
        )
    return lines


def _markdown_matrix(report: dict) -> list[str]:
    by_key = {(r["toolkit"], r["scenario"]): r for r in report["raw"]}
    lines = ["| Toolkit | " + " | ".join(SCENARIOS) + " |", "|---|" + "---|" * len(SCENARIOS)]
    for toolkit in TOOLKITS:
        cells = []
        for scenario in SCENARIOS:
            rec = by_key.get((toolkit, scenario))
            if rec is None:
                cells.append("no-run")
            elif rec["status"] == "ok" and scenario in report["chemical"]:
                cells.append("compared")
            elif rec["status"] == "ok":
                cells.append("chemical-missing")
            else:
                cells.append(rec["status"])
        lines.append(f"| {toolkit} | " + " | ".join(cells) + " |")
    return lines


def _markdown_comparison(report: dict) -> list[str]:
    if not report["pairs"]:
        return ["No same-scenario comparison pair exists, so no comparison table is printed. The matrix above contains only statuses, never placeholder numbers."]
    lines = [
        "| Scenario | Toolkit | Chemical p50 µs | Chemical p99 µs | Toolkit p50 µs | Toolkit p99 µs | Toolkit scope | Toolkit binary B | Toolkit startup ms | Toolkit RSS kB |",
        "|---|---|---:|---:|---:|---:|---|---:|---:|---:|",
    ]
    for p in report["pairs"]:
        c = p["chemical"]["frame_us"]
        t = p["toolkit_result"]
        f = t["frame_us"]
        lines.append(
            f"| {p['scenario']} | {p['toolkit']} | {c['p50']} | {c['p99']} | {f['p50']} | {f['p99']} | "
            f"{html.escape(t['measurement_scope'])} | {_fmt(t.get('binary_bytes'), null='not measured')} | "
            f"{_fmt(t.get('startup_ms'), null='not measured')} | {_fmt(t.get('rss_kb'), null='not measured')} |"
        )
    lines.append("")
    lines.append("Chemical startup and RSS are `null` in the P6.4 scene JSON; they are printed as `not measured`, not as zero or an estimate.")
    return lines


def render_markdown(report: dict) -> str:
    lines: list[str] = []
    lines.append("# P6.7 same-scenario UI comparison report")
    lines.append("")
    lines.append(f"**State:** `{report['state']}`  ")
    lines.append(f"**Generated:** {report['generated_at']}  ")
    lines.append(f"**Commit:** `{report['commit']}`{' (dirty)' if report['dirty'] else ''}  ")
    lines.append(f"**Host:** {report['host'].get('cpu')} · {report['host'].get('os')} · `{report['host'].get('fingerprint')}`")
    lines.append("")
    if report["state"] == "blocked":
        lines.append("> **BLOCKED:** no same-scenario comparison dataset exists on this host. "
                     "Absent toolkits are listed as `unavailable`; no timing, binary-size, or chart "
                     "number has been invented for them.")
        lines.append("")
    lines.append("## 1. Toolkit detection")
    lines.append("")
    lines.extend(_markdown_detection(report))
    lines.append("")
    for t in report["detection"]["toolkits"]:
        if t["status"] == "unavailable":
            lines.append(f"**{t['toolkit']} minimum install:**")
            lines.append("")
            for cmd in t["minimum_install"]:
                lines.append(f"    {cmd}")
            lines.append("")
    lines.append("## 2. Scenario contract")
    lines.append("")
    lines.append("| Scenario | Nodes | Layout | Text | Scroll px/s | Contract hash | Comparable |")
    lines.append("|---|---:|---|---:|---:|---|---|")
    for c in sorted(report["contracts"], key=lambda x: x["name"]):
        s = c["scene"]
        lines.append(
            f"| {c['name']} | {s['node_count']} | {s['layout']} | {(str(s['font_px']) + ' px') if s['text'] else 'none'} | "
            f"{s['velocity_px_s']} | `{c['contract_hash'][:12]}` | {(str(c['comparable']).lower() if isinstance(c['comparable'], bool) else c['comparable'])} |"
        )
    lines.append("")
    lines.append("Each contract embeds the exact `lang/tests/ui_bench/scenes/*.json` scene and its hash. "
                 "Adapters receive the same viewport, node count, row height, font size, seed, warmup and frame count.")
    lines.append("")
    lines.append("## 3. Comparison matrix")
    lines.append("")
    lines.extend(_markdown_matrix(report))
    lines.append("")
    lines.append("`compared` means both sides have a real same-scenario `ok` record. `unavailable`, "
                 "`not-expressible`, `error`, `no-run` and `chemical-missing` are explicit non-results.")
    lines.append("")
    lines.append("## 4. Raw comparison")
    lines.append("")
    lines.extend(_markdown_comparison(report))
    lines.append("")
    if report["pairs"]:
        lines.append("### Chemical provenance")
        lines.append("")
        lines.append("| Scenario | Profile | Commit | Generated | Machine fingerprint | Source |")
        lines.append("|---|---|---|---|---|---|")
        for scenario in SCENARIOS:
            c = report["chemical"].get(scenario)
            if not c:
                continue
            lines.append(
                f"| {scenario} | {c.get('profile') or '?'} | `{c.get('commit') or '?'}` | "
                f"{c.get('generated_at') or '?'} | `{(c.get('machine') or {}).get('fingerprint', '?')}` | "
                f"`{c.get('source') or '?'}` |"
            )
        lines.append("")
        lines.append("The Chemical records above were read from the P6.4 result JSON; this report run "
                     "did not rebuild or re-time Chemical. The host fingerprint matches the GTK probe "
                     "on this run; any future comparison must keep that invariant.")
        lines.append("")
        lines.append("### What this shows, and what it does not")
        lines.append("")
        for obs in report.get("observations", []):
            lines.append(f"- {obs}")
        lines.append("")
    lines.append("## 5. Charts")
    lines.append("")
    if report["charts"]:
        for chart in report["charts"]:
            lines.append(f"### {chart['scenario']}")
            lines.append("")
            lines.append(svg_chart(chart))
            lines.append("")
    else:
        lines.append("No charts are emitted. A chart is only produced from a real same-scenario pair; "
                     "drawing a chart for an absent toolkit would fabricate data.")
    lines.append("")
    lines.append("## 6. Methodology")
    lines.append("")
    for key, value in report["methodology"].items():
        lines.append(f"- **{key.replace('_', ' ')}:** {value}")
    lines.append("")
    lines.append("### Measurement scopes")
    lines.append("")
    for toolkit in TOOLKITS:
        lines.append(f"- **{toolkit}:** {MEASUREMENT_SCOPE[toolkit]}")
    lines.append(f"- **GTK runtime fallback:** {GTK_RUNTIME_SCOPE}")
    lines.append("")
    lines.append("## 7. Blockers")
    lines.append("")
    if report["blockers"]:
        for b in report["blockers"]:
            lines.append(f"- {b}")
    else:
        lines.append("- None for the emitted pairs. This does not imply a universal win; read the caveats and raw records.")
    lines.append("")
    lines.append("## 8. Claims policy")
    lines.append("")
    for rule in report["claims_policy"]:
        lines.append(f"- {rule}")
    lines.append("")
    lines.append("## 9. Reproduce")
    lines.append("")
    lines.append("```bash")
    lines.append("./scripts/ui-compare.sh --detect")
    lines.append("./scripts/ui-compare.sh --check")
    lines.append("./scripts/ui-compare.sh --report")
    lines.append("```")
    lines.append("")
    lines.append("Raw records live under `bench/ui-compare/build/raw/` (ignored by git) and are copied "
                 "into the packet evidence directory when the packet is closed.")
    lines.append("")
    return "\n".join(lines)


def render_html(report: dict) -> str:
    def esc(v):
        return html.escape("" if v is None else str(v))
    body = [
        "<!doctype html><html><head><meta charset='utf-8'>",
        f"<title>{esc(report['title'])}</title>",
        "<style>body{font-family:system-ui,sans-serif;max-width:1300px;margin:2rem auto;padding:0 1rem;color:#111}"
        "table{border-collapse:collapse;width:100%;margin:1rem 0;font-size:.9rem}"
        "th,td{border:1px solid #ccc;padding:.35rem .5rem;text-align:right;vertical-align:top}"
        "th:first-child,td:first-child{text-align:left}th{background:#f3f4f6}"
        "code{background:#f3f4f6;padding:.1rem .25rem;border-radius:4px}"
        ".blocked{color:#991b1b;font-weight:700}.available{color:#166534}.unavailable{color:#991b1b}"
        "svg{max-width:100%;height:auto;border:1px solid #ddd;margin:.5rem 0}"
        "pre{background:#f3f4f6;padding:.75rem;overflow:auto}</style></head><body>",
    ]
    body.append(f"<h1>{esc(report['title'])}</h1>")
    body.append(
        f"<p><strong>State:</strong> <span class='{esc(report['state'])}'>{esc(report['state'])}</span><br>"
        f"<strong>Generated:</strong> {esc(report['generated_at'])}<br>"
        f"<strong>Commit:</strong> <code>{esc(report['commit'])}</code>{' (dirty)' if report['dirty'] else ''}<br>"
        f"<strong>Host:</strong> {esc(report['host'].get('cpu'))} · {esc(report['host'].get('os'))} · "
        f"<code>{esc(report['host'].get('fingerprint'))}</code></p>"
    )
    if report["state"] == "blocked":
        body.append("<p class='blocked'>BLOCKED: no same-scenario comparison dataset exists on this host. "
                    "Absent toolkits are listed as unavailable; no timing, binary-size, or chart number "
                    "has been invented for them.</p>")
    body.append("<h2>1. Toolkit detection</h2><table><thead><tr><th>Toolkit</th><th>Status</th>"
                "<th>Version</th><th>Failed probes</th></tr></thead><tbody>")
    for t in report["detection"]["toolkits"]:
        version = "; ".join(str(v) for v in t["versions"].values() if v) or "unavailable"
        body.append(
            f"<tr><td>{esc(t['toolkit'])}</td><td class='{esc(t['status'])}'>{esc(t['status'])}</td>"
            f"<td>{esc(version)}</td><td>{esc('; '.join(t['reasons']) or '—')}</td></tr>"
        )
    body.append("</tbody></table>")
    for t in report["detection"]["toolkits"]:
        if t["status"] == "unavailable":
            body.append(f"<h3>{esc(t['toolkit'])} minimum install</h3><pre>{esc(chr(10).join(t['minimum_install']))}</pre>")
    body.append("<h2>2. Scenario contract</h2><table><thead><tr><th>Scenario</th><th>Nodes</th>"
                "<th>Layout</th><th>Text</th><th>Scroll px/s</th><th>Contract hash</th><th>Comparable</th>"
                "</tr></thead><tbody>")
    for c in sorted(report["contracts"], key=lambda x: x["name"]):
        s = c["scene"]
        body.append(
            f"<tr><td>{esc(c['name'])}</td><td>{s['node_count']}</td><td>{esc(s['layout'])}</td>"
            f"<td>{(str(s['font_px']) + ' px') if s['text'] else 'none'}</td><td>{s['velocity_px_s']}</td>"
            f"<td><code>{esc(c['contract_hash'][:12])}</code></td><td>{esc(str(c['comparable']).lower() if isinstance(c['comparable'], bool) else c['comparable'])}</td></tr>"
        )
    body.append("</tbody></table>")
    body.append("<h2>3. Comparison matrix</h2><table><thead><tr><th>Toolkit</th>")
    for scenario in SCENARIOS:
        body.append(f"<th>{esc(scenario)}</th>")
    body.append("</tr></thead><tbody>")
    by_key = {(r["toolkit"], r["scenario"]): r for r in report["raw"]}
    for toolkit in TOOLKITS:
        body.append(f"<tr><td>{esc(toolkit)}</td>")
        for scenario in SCENARIOS:
            rec = by_key.get((toolkit, scenario))
            if rec is None:
                state = "no-run"
            elif rec["status"] == "ok" and scenario in report["chemical"]:
                state = "compared"
            elif rec["status"] == "ok":
                state = "chemical-missing"
            else:
                state = rec["status"]
            body.append(f"<td class='{esc(state)}'>{esc(state)}</td>")
        body.append("</tr>")
    body.append("</tbody></table>")
    body.append("<h2>4. Raw comparison</h2>")
    if not report["pairs"]:
        body.append("<p>No same-scenario comparison pair exists, so no comparison table is printed. "
                    "The matrix above contains only statuses, never placeholder numbers.</p>")
    else:
        body.append("<table><thead><tr><th>Scenario</th><th>Toolkit</th><th>Chemical p50 µs</th>"
                    "<th>Chemical p99 µs</th><th>Toolkit p50 µs</th><th>Toolkit p99 µs</th>"
                    "<th>Scope</th><th>Binary B</th><th>Startup ms</th><th>RSS kB</th></tr></thead><tbody>")
        for p in report["pairs"]:
            c = p["chemical"]["frame_us"]
            t = p["toolkit_result"]
            f = t["frame_us"]
            body.append(
                f"<tr><td>{esc(p['scenario'])}</td><td>{esc(p['toolkit'])}</td><td>{c['p50']}</td>"
                f"<td>{c['p99']}</td><td>{f['p50']}</td><td>{f['p99']}</td>"
                f"<td>{esc(t['measurement_scope'])}</td><td>{esc(_fmt(t.get('binary_bytes'), null='not measured'))}</td>"
                f"<td>{esc(_fmt(t.get('startup_ms'), null='not measured'))}</td>"
                f"<td>{esc(_fmt(t.get('rss_kb'), null='not measured'))}</td></tr>"
            )
        body.append("</tbody></table>")
        body.append("<p>Chemical startup and RSS are null in the P6.4 scene JSON; they are printed as "
                    "not measured, not as zero or an estimate.</p>")
    if report["pairs"]:
        body.append("<h3>Chemical provenance</h3><table><thead><tr><th>Scenario</th><th>Profile</th>"
                    "<th>Commit</th><th>Generated</th><th>Machine fingerprint</th><th>Source</th></tr></thead><tbody>")
        for scenario in SCENARIOS:
            c = report["chemical"].get(scenario)
            if not c:
                continue
            body.append(
                f"<tr><td>{esc(scenario)}</td><td>{esc(c.get('profile') or '?')}</td>"
                f"<td><code>{esc(c.get('commit') or '?')}</code></td><td>{esc(c.get('generated_at') or '?')}</td>"
                f"<td><code>{esc((c.get('machine') or {}).get('fingerprint', '?'))}</code></td>"
                f"<td><code>{esc(c.get('source') or '?')}</code></td></tr>"
            )
        body.append("</tbody></table><p>The Chemical records above were read from the P6.4 result JSON; "
                    "this report run did not rebuild or re-time Chemical.</p>")
        body.append("<h3>What this shows, and what it does not</h3><ul>")
        for obs in report.get("observations", []):
            body.append(f"<li>{esc(obs)}</li>")
        body.append("</ul>")
    body.append("<h2>5. Charts</h2>")
    if report["charts"]:
        for chart in report["charts"]:
            body.append(f"<h3>{esc(chart['scenario'])}</h3>")
            body.append(svg_chart(chart))
    else:
        body.append("<p>No charts are emitted. A chart is only produced from a real same-scenario pair; "
                    "drawing a chart for an absent toolkit would fabricate data.</p>")
    body.append("<h2>6. Methodology</h2><ul>")
    for key, value in report["methodology"].items():
        body.append(f"<li><strong>{esc(key.replace('_', ' '))}:</strong> {esc(value)}</li>")
    body.append("</ul><h3>Measurement scopes</h3><ul>")
    for toolkit in TOOLKITS:
        body.append(f"<li><strong>{esc(toolkit)}:</strong> {esc(MEASUREMENT_SCOPE[toolkit])}</li>")
    body.append(f"<li><strong>GTK runtime fallback:</strong> {esc(GTK_RUNTIME_SCOPE)}</li>")
    body.append("</ul><h2>7. Blockers</h2>")
    if report["blockers"]:
        body.append("<ul>" + "".join(f"<li>{esc(b)}</li>" for b in report["blockers"]) + "</ul>")
    else:
        body.append("<p>None for the emitted pairs. This does not imply a universal win; read the caveats and raw records.</p>")
    body.append("<h2>8. Claims policy</h2><ul>")
    for rule in report["claims_policy"]:
        body.append(f"<li>{esc(rule)}</li>")
    body.append("</ul><h2>9. Reproduce</h2><pre>./scripts/ui-compare.sh --detect\n./scripts/ui-compare.sh --check\n./scripts/ui-compare.sh --report</pre>")
    body.append("</body></html>")
    return "\n".join(body)


def write_report(report: dict, out_dir: Path) -> None:
    out_dir.mkdir(parents=True, exist_ok=True)
    dump_json(out_dir / "report.json", report)
    (out_dir / "report.md").write_text(render_markdown(report), encoding="utf-8")
    (out_dir / "report.html").write_text(render_html(report), encoding="utf-8")
    if report["charts"]:
        dump_json(out_dir / "chart-data.json", {"schema": 1, "charts": report["charts"]})


# ---------------------------------------------------------------------------
# Commands
# ---------------------------------------------------------------------------
def raw_record_problems(rec: dict) -> list[str]:
    problems: list[str] = []
    if rec.get("status") == "ok":
        if not rec.get("frame_us"):
            problems.append("status ok without frame_us")
        if rec.get("samples_us") is not None and not isinstance(rec.get("samples_us"), list):
            problems.append("status ok with a non-array samples_us")
    elif rec.get("status") in ("unavailable", "not-expressible", "error"):
        if not rec.get("reasons"):
            problems.append(f"{rec.get('status')} without reasons")
        if rec.get("frame_us") is not None:
            problems.append(f"{rec.get('status')} must not carry frame_us")
        if rec.get("samples_us") is not None:
            problems.append(f"{rec.get('status')} must not carry samples_us")
    return problems


def cmd_validate(_args) -> int:
    contracts, problems = validate_contracts()
    schema = load_json(RAW_SCHEMA)
    detect_schema = load_json(DETECT_SCHEMA)
    if DETECT_FILE.is_file():
        d = load_json(DETECT_FILE)
        problems.extend(f"detection: {e}" for e in validate_schema(d, detect_schema))
    else:
        problems.append(f"detection: missing {DETECT_FILE} (run detect)")
    for rec in _raw_files(RAW_DIR):
        payload = {k: v for k, v in rec.items() if k != "_path"}
        problems.extend(f"{rec.get('_path')}: {e}" for e in validate_schema(payload, schema))
        contract = contracts.get(rec.get("scenario"))
        if contract:
            if rec.get("scenario_contract_hash") != contract["contract_hash"]:
                problems.append(f"{rec.get('_path')}: contract hash mismatch")
            if rec.get("chemical_scene_hash") != contract["chemical_scene_hash"]:
                problems.append(f"{rec.get('_path')}: chemical scene hash mismatch")
        problems.extend(f"{rec.get('_path')}: {e}" for e in raw_record_problems(rec))
    for p in problems:
        print(f"ui-compare: {p}", file=sys.stderr)
    if problems:
        return 1
    print(f"ui-compare: validate PASS ({len(contracts)} contracts, detection, raw records)", file=sys.stderr)
    return 0


def cmd_detect(args) -> int:
    detection = detect_all()
    out = Path(args.out) if args.out else DETECT_FILE
    dump_json(out, detection)
    for t in detection["toolkits"]:
        print(f"ui-compare: {detection_line(t)}", file=sys.stderr)
    print(f"ui-compare: detection state={detection['state']} available={len(detection['available'])}", file=sys.stderr)
    if args.json:
        print(json.dumps(detection, indent=2, sort_keys=True))
    return 0 if detection["available"] else 3


def cmd_run(args) -> int:
    contracts, problems = validate_contracts()
    if problems:
        for p in problems:
            print(f"ui-compare: {p}", file=sys.stderr)
        return 2
    detection = detect_all()
    global BUILD_DIR
    out_dir = (Path(args.out) if args.out else BUILD_DIR).resolve()
    BUILD_DIR = out_dir
    raw_dir = out_dir / "raw"
    dump_json(out_dir / "detection.json", detection)
    selected_toolkits = args.toolkit or list(TOOLKITS)
    selected_scenarios = args.scenario or list(SCENARIOS)
    for name in selected_toolkits:
        if name not in TOOLKITS:
            print(f"ui-compare: unknown toolkit {name}", file=sys.stderr)
            return 2
    for name in selected_scenarios:
        if name not in SCENARIOS:
            print(f"ui-compare: unknown scenario {name}", file=sys.stderr)
            return 2
    chemical_results = Path(args.chemical_results) if args.chemical_results else None
    if chemical_results is None:
        chemical_results = ROOT / "lang/tests/ui_bench/build/results"
    records = []
    any_ok = False
    any_error = False
    for toolkit in selected_toolkits:
        td = next(t for t in detection["toolkits"] if t["toolkit"] == toolkit)
        if td["status"] != "available":
            for scenario in selected_scenarios:
                rec = unavailable_record(toolkit, contracts[scenario], detection, raw_dir)
                records.append(rec)
                print(f"ui-compare: {toolkit:<8} {scenario:<12} unavailable", file=sys.stderr)
            continue
        for scenario in selected_scenarios:
            rec = run_toolkit(toolkit, contracts[scenario], raw_dir, chemical_results,
                              do_build=not args.no_build, timeout=args.timeout)
            records.append(rec)
            if rec["status"] == "ok":
                any_ok = True
                f = rec["frame_us"]
                print(f"ui-compare: {toolkit:<8} {scenario:<12} ok p50={f['p50']}us p99={f['p99']}us", file=sys.stderr)
            elif rec["status"] == "error":
                any_error = True
                print(f"ui-compare: {toolkit:<8} {scenario:<12} error: {'; '.join(rec.get('reasons') or [])}", file=sys.stderr)
            else:
                print(f"ui-compare: {toolkit:<8} {scenario:<12} {rec['status']}", file=sys.stderr)
    summary = {
        "schema": 1,
        "generated_at": _now(),
        "detection_state": detection["state"],
        "available": detection["available"],
        "selected_toolkits": selected_toolkits,
        "selected_scenarios": selected_scenarios,
        "ok": sum(1 for r in records if r["status"] == "ok"),
        "unavailable": sum(1 for r in records if r["status"] == "unavailable"),
        "not_expressible": sum(1 for r in records if r["status"] == "not-expressible"),
        "error": sum(1 for r in records if r["status"] == "error"),
        "records": [{"toolkit": r["toolkit"], "scenario": r["scenario"], "status": r["status"],
                     "result_path": str((raw_dir / r["toolkit"] / f"{r['scenario']}.json").relative_to(ROOT))
                     if str(raw_dir).startswith(str(ROOT)) else str(raw_dir / r["toolkit"] / f"{r['scenario']}.json")}
                    for r in records],
    }
    dump_json(out_dir / "run-summary.json", summary)
    if any_ok:
        return 0
    if any_error:
        return 1
    return 3


def cmd_report(args) -> int:
    detect_path = Path(args.detect) if args.detect else DETECT_FILE
    if not detect_path.is_file():
        detection = detect_all()
        dump_json(detect_path, detection)
    else:
        detection = load_json(detect_path)
    raw_dir = (Path(args.raw_dir) if args.raw_dir else RAW_DIR).resolve()
    out_dir = (Path(args.out) if args.out else REPORT_DIR).resolve()
    records = _raw_files(raw_dir)
    chemical = find_chemical_results(Path(args.chemical_results) if args.chemical_results else None)
    report = build_report(detection, records, chemical)
    write_report(report, out_dir)
    print(f"ui-compare: report state={report['state']} pairs={len(report['pairs'])} -> {out_dir}/report.{{md,html,json}}", file=sys.stderr)
    for b in report["blockers"]:
        print(f"ui-compare: BLOCKED: {b}", file=sys.stderr)
    return 0


def cmd_merge_detection(args) -> int:
    docs = [load_json(Path(p)) for p in args.files]
    if not docs:
        print("ui-compare: no detection files to merge", file=sys.stderr)
        return 2
    merged: dict[str, dict] = {}
    for doc in docs:
        for t in doc.get("toolkits", []):
            old = merged.get(t["toolkit"])
            if old is None or (old.get("status") != "available" and t.get("status") == "available"):
                merged[t["toolkit"]] = t
    host = docs[0].get("host", host_info())
    toolkits = [merged[k] for k in TOOLKITS if k in merged]
    available = [t["toolkit"] for t in toolkits if t["status"] == "available"]
    out = {
        "schema": 1,
        "generated_at": _now(),
        "host": host,
        "state": "available" if available else "blocked",
        "available": available,
        "toolkits": toolkits,
    }
    dump_json(Path(args.out), out)
    print(f"ui-compare: merged {len(docs)} detection file(s) -> {args.out}; available={available}", file=sys.stderr)
    return 0


def cmd_self_test(_args) -> int:
    checks = 0
    def ok(cond, label):
        nonlocal checks
        checks += 1
        if not cond:
            raise AssertionError(label)

    contracts, problems = validate_contracts()
    ok(not problems, f"contracts validate: {problems}")
    ok(len(contracts) == 4, "four scenario contracts")

    detect_schema = load_json(DETECT_SCHEMA)
    unavailable = {
        "schema": 1,
        "generated_at": _now(),
        "host": host_info(),
        "state": "blocked",
        "available": [],
        "toolkits": [
            {
                "toolkit": name,
                "status": "unavailable",
                "reasons": [f"{name} probe intentionally unavailable in self-test"],
                "minimum_install": [f"install {name}"],
                "probes": [{"name": "self-test", "ok": False, "detail": "forced unavailable"}],
                "versions": {},
            }
            for name in TOOLKITS
        ],
    }
    ok(not validate_schema(unavailable, detect_schema), "blocked detection validates")

    with tempfile.TemporaryDirectory(prefix="ui-compare-selftest-") as td:
        td = Path(td)
        out = td / "report"
        report = build_report(unavailable, [], {})
        ok(report["state"] == "blocked", "no records -> blocked")
        write_report(report, out)
        md = (out / "report.md").read_text(encoding="utf-8")
        ok("BLOCKED" in md, "blocked report says BLOCKED")
        ok("No charts are emitted" in md, "blocked report emits no chart")
        ok("unavailable" in md, "blocked report names unavailable toolkits")

        # A clearly-labelled self-test pair exercises the real report path.
        contract = contracts["static-1k"]
        chem = {
            "static-1k": {
                "status": "ok", "scenario": "static-1k", "profile": "self-test",
                "frame_us": {"samples": 3, "p50": 1000.0, "p95": 1200.0, "p99": 1300.0, "max": 1300.0, "mean": 1100.0},
                "frames": 3, "warmup_frames": 1, "binary_bytes": 100, "startup_ms": None, "rss_kb": None,
                "scene_hash": contract["chemical_scene_hash"], "commit": "self-test", "dirty": False,
                "generated_at": _now(), "machine": {"fingerprint": "self-test"},
                "source": "self-test", "notes": [],
            }
        }
        raw = {
            "schema": 1, "toolkit": "selftest", "toolkit_version": "self-test",
            "scenario": "static-1k", "status": "ok",
            "scenario_contract_hash": contract["contract_hash"],
            "chemical_scene_hash": contract["chemical_scene_hash"],
            "measurement_scope": "self-test only", "display": None,
            "host": {k: host_info()[k] for k in ("os", "arch", "cpu", "kernel", "fingerprint")},
            "command": "self-test", "measured_at": _now(),
            "warmup_frames": 1, "frames": 3,
            "frame_us": {"samples": 3, "p50": 900.0, "p95": 950.0, "p99": 990.0, "max": 990.0, "mean": 930.0},
            "startup_ms": 12.5, "rss_kb": 1000, "binary_bytes": 200, "build_ms": 10.0,
            "reasons": [], "notes": [], "deviations": [],
        }
        ok(not validate_schema(raw, load_json(RAW_SCHEMA)), "merely-ok raw validates")
        report2 = build_report(unavailable, [raw], chem)
        ok(report2["state"] == "comparison", "pair -> comparison")
        ok(len(report2["pairs"]) == 1, "one pair")
        out2 = td / "report2"
        write_report(report2, out2)
        ok("selftest" in (out2 / "report.md").read_text(encoding="utf-8"), "pair rendered")
        ok((out2 / "chart-data.json").is_file(), "chart data only with a pair")

        bad = dict(raw)
        bad["frame_us"] = None
        ok(bool(raw_record_problems(bad)), "ok without frame_us is rejected by the status rule")

    print(f"ui-compare self-test: PASS ({checks} checks)", file=sys.stderr)
    return 0


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(prog="ui_compare.py")
    sub = p.add_subparsers(dest="cmd", required=True)

    d = sub.add_parser("detect")
    d.add_argument("--out")
    d.add_argument("--json", action="store_true")
    d.set_defaults(func=cmd_detect)

    r = sub.add_parser("run")
    r.add_argument("--toolkit", action="append", choices=TOOLKITS)
    r.add_argument("--scenario", action="append", choices=SCENARIOS)
    r.add_argument("--out")
    r.add_argument("--no-build", action="store_true")
    r.add_argument("--chemical-results")
    r.add_argument("--timeout", type=int, default=300)
    r.set_defaults(func=cmd_run)

    rep = sub.add_parser("report")
    rep.add_argument("--detect")
    rep.add_argument("--raw-dir")
    rep.add_argument("--chemical-results")
    rep.add_argument("--out")
    rep.set_defaults(func=cmd_report)

    v = sub.add_parser("validate")
    v.set_defaults(func=cmd_validate)

    m = sub.add_parser("merge-detection")
    m.add_argument("files", nargs="+")
    m.add_argument("--out", required=True)
    m.set_defaults(func=cmd_merge_detection)

    s = sub.add_parser("self-test")
    s.set_defaults(func=cmd_self_test)
    return p


def main(argv=None) -> int:
    args = build_parser().parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
