#!/usr/bin/env python3
# Chemical-only UI audit gate (P9.8 / P9.8b), cross-platform Python port.
#
#   python scripts/ui_chemical_only.py              # scan this repository
#   python scripts/ui_chemical_only.py --self-test  # bad fixtures must fail
#   python scripts/ui_chemical_only.py --help
#
# First-party UI libraries, tests and examples must be Chemical only. No
# non-Chemical implementation source remains: C/C++/Rust/JS/TS shims,
# shader-language sources (.glsl/.vert/.frag/.hlsl/.wgsl/.msl/.metal, ...), and
# `link c` entries in UI modules are rejected. Generated `.spv` GPU binaries
# are explicitly allowed (the ui_gpu shaders are built by the Chemical SPIR-V
# generator in lang/tools/ui_shader_gen). Research probes under
# lang/tests/ui_probe are explicitly excluded: they are throwaway compiler
# capability experiments, not library/test implementation.
import io
import os
import re
import shutil
import sys
import tempfile
from pathlib import Path

for _stream in (sys.stdout, sys.stderr):
    try:
        _stream.reconfigure(newline="\n")
    except Exception:
        pass

ROOT = Path(__file__).resolve().parent.parent
REPO_ROOT = str(ROOT)

USAGE = """Usage: scripts/ui-chemical-only.sh [--self-test]
Rejects non-Chemical UI source (C/C++/Rust/JS/TS/shader languages) and link c entries; generated .spv stays allowed.
"""

# Extensions rejected by scripts/ui-chemical-only.sh (case-insensitive on
# Windows so `.C`/`.CPP` cannot slip through; the source list is lowercase).
FORBIDDEN_SUFFIXES = {
    ".c", ".cc", ".cpp", ".cxx",
    ".h", ".hh", ".hpp", ".hxx",
    ".m", ".mm", ".rs", ".go",
    ".java", ".kt", ".swift", ".cs",
    ".rb", ".py", ".js", ".mjs",
    ".cjs", ".ts", ".tsx", ".jsx",
    ".lua", ".zig", ".nim", ".d",
    ".glsl", ".vert", ".frag", ".geom",
    ".tesc", ".tese", ".comp", ".hlsl",
    ".wgsl", ".msl", ".metal", ".shader",
}
LINK_C_RE = re.compile(r"^\s*link c(?:\s|$)")


def find_ui_roots(root):
    roots = []
    libs = os.path.join(root, "lang", "libs")
    if os.path.isdir(libs):
        for name in sorted(os.listdir(libs)):
            path = os.path.join(libs, name)
            if name.startswith("ui") and os.path.isdir(path):
                roots.append(path)
    tests_ui = os.path.join(root, "lang", "tests", "ui")
    if os.path.isdir(tests_ui):
        roots.append(tests_ui)
    examples = os.path.join(root, "lang", "examples")
    if os.path.isdir(examples):
        roots.append(examples)
    return roots


def walk_files(roots):
    for base in roots:
        for dirpath, dirnames, filenames in os.walk(base):
            dirnames[:] = sorted(d for d in dirnames if d not in ("build", ".git"))
            for name in sorted(filenames):
                yield os.path.join(dirpath, name)


def scan_root(root, out=None, err=None):
    # Returns exit code (0 pass, 1 forbidden files/link c). Writes the same
    # markers as scripts/ui-chemical-only.sh to out/err (defaults: stdio).
    if out is None:
        out = sys.stdout
    if err is None:
        err = sys.stderr
    roots = find_ui_roots(root)
    scanned = len(roots)
    forbidden = 0
    links = 0
    prefix = root.rstrip("/\\") + os.sep

    if scanned > 0:
        for path in walk_files(roots):
            suffix = os.path.splitext(path)[1].lower()
            if suffix in FORBIDDEN_SUFFIXES:
                rel = path[len(prefix):] if path.startswith(prefix) else path
                print(f"ui-chemical-only: forbidden non-Chemical source: {rel.replace(os.sep, '/')}",
                      file=err)
                forbidden += 1

        for path in walk_files(roots):
            if os.path.basename(path) != "chemical.mod":
                continue
            try:
                text = Path(path).read_text(encoding="utf-8")
            except Exception:
                continue
            for lineno, line in enumerate(text.splitlines(), 1):
                if LINK_C_RE.search(line):
                    rel = path[len(prefix):] if path.startswith(prefix) else path
                    rel = rel.replace(os.sep, "/")
                    print(f"ui-chemical-only: forbidden link c in {rel}:{lineno}:{line}",
                          file=err)
                    links += 1
                    break

    if forbidden != 0 or links != 0:
        plural = "y" if links == 1 else "ies"
        print(f"ui-chemical-only: FAIL ({forbidden} forbidden source file(s), "
              f"{links} link c entr{plural})", file=err)
        return 1
    print(f"ui-chemical-only: PASS ({scanned} UI source tree(s), 0 forbidden source files, "
          "0 link c entries; Chemical-only, generated .spv allowed; research probes "
          "lang/tests/ui_probe excluded)", file=out)
    return 0


def self_test():
    tmp = tempfile.mkdtemp(prefix="ui-chemical-only.")
    try:
        root = tmp
        Path(root, "lang/libs/ui/src").mkdir(parents=True)
        Path(root, "lang/tests/ui").mkdir(parents=True)
        Path(root, "lang/examples/demo").mkdir(parents=True)
        Path(root, "lang/libs/ui/chemical.mod").write_text(
            'library ui\nsource "src"\nimport std\n', encoding="utf-8", newline="\n")
        Path(root, "lang/libs/ui/src/main.ch").write_text(
            'public func ok() : int { return 0 }\n', encoding="utf-8", newline="\n")
        Path(root, "lang/tests/ui/chemical.mod").write_text(
            'root = true\n', encoding="utf-8", newline="\n")
        Path(root, "lang/examples/demo/main.ch").write_text(
            'public func main() : int { return 0 }\n', encoding="utf-8", newline="\n")

        def quiet_scan():
            return scan_root(root, out=io.StringIO(), err=io.StringIO())

        if quiet_scan() != 0:
            print("ui-chemical-only: self-test FAIL: clean fixture was rejected", file=sys.stderr)
            return 1
        Path(root, "lang/libs/ui/src/bad.c").write_text(
            'int bad(void) { return 0; }\n', encoding="utf-8", newline="\n")
        if quiet_scan() == 0:
            print("ui-chemical-only: self-test FAIL: .c fixture was accepted", file=sys.stderr)
            return 1
        Path(root, "lang/libs/ui/src/bad.c").unlink()
        Path(root, "lang/libs/ui/chemical.mod").write_text(
            'library ui\nsource "src"\nlink c "src/bad.c"\n', encoding="utf-8", newline="\n")
        if quiet_scan() == 0:
            print("ui-chemical-only: self-test FAIL: link c fixture was accepted", file=sys.stderr)
            return 1
        Path(root, "lang/libs/ui/chemical.mod").write_text(
            'library ui\nsource "src"\n', encoding="utf-8", newline="\n")
        Path(root, "lang/tests/ui/bad.js").write_text(
            'console.log(1)\n', encoding="utf-8", newline="\n")
        if quiet_scan() == 0:
            print("ui-chemical-only: self-test FAIL: .js fixture was accepted", file=sys.stderr)
            return 1
        Path(root, "lang/tests/ui/bad.js").unlink()
        Path(root, "lang/libs/ui/src/bad.vert").write_text(
            'void main() { gl_Position = vec4(0.0); }\n', encoding="utf-8", newline="\n")
        if quiet_scan() == 0:
            print("ui-chemical-only: self-test FAIL: .vert fixture was accepted", file=sys.stderr)
            return 1
        Path(root, "lang/libs/ui/src/bad.vert").unlink()
        Path(root, "lang/libs/ui/src/bad.glsl").write_text(
            '#version 450\nvoid main() {}\n', encoding="utf-8", newline="\n")
        if quiet_scan() == 0:
            print("ui-chemical-only: self-test FAIL: .glsl fixture was accepted", file=sys.stderr)
            return 1
        Path(root, "lang/libs/ui/src/bad.glsl").unlink()
        Path(root, "lang/libs/ui/src/generated.spv").write_bytes(
            b"generated spirv binary placeholder")
        if quiet_scan() != 0:
            print("ui-chemical-only: self-test FAIL: generated .spv fixture was rejected", file=sys.stderr)
            return 1
        print("ui-chemical-only: self-test PASS (clean accepted, generated .spv accepted, "
              ".c rejected, link c rejected, .js rejected, .vert rejected, .glsl rejected)")
        return 0
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def main(argv):
    mode = "scan"
    for a in argv:
        if a == "--self-test":
            mode = "self-test"
        elif a in ("--help", "-h"):
            print(USAGE, end="")
            return 0
        else:
            print(f"ui-chemical-only: unknown argument '{a}'", file=sys.stderr)
            return 2
    if mode == "self-test":
        return self_test()
    return scan_root(REPO_ROOT)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
