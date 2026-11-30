#!/usr/bin/env bash
# Compress P2.11 design goldens and refresh their raw-buffer FNV hashes.
# Requires Python 3 + Pillow on the developer machine (goldens are committed;
# CI only reads them). Run after `ui-test --filter design --update-goldens`.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
python3 - "$ROOT" <<'PY'
import sys
from pathlib import Path
from PIL import Image
root = Path(sys.argv[1])
design = root / "lang/tests/ui/fixtures/design"
out = root / "lang/tests/ui/src/design_hashes.ch"
lines = [
    "// Generated design-scene render hashes (FNV-1a over raw RGBA buffer).",
    "using std::string_view;",
    "public namespace design_hashes {",
    "public func expected(name : string_view) : u64 {",
]
for p in sorted(design.glob("*.png")):
    with Image.open(p) as im:
        rgba = im.convert("RGBA")
    rgba.save(p, optimize=True, compress_level=9)
    h = 1469598103934665603
    for b in rgba.tobytes():
        h = ((h ^ b) * 1099511628211) & 0xFFFFFFFFFFFFFFFF
    lines.append(
        f'    if(name.equals_with_len("{p.stem}",{len(p.stem)}u)){{return 0x{h:016x}u64}}'
    )
lines += ["    return 0u64", "}", "}", ""]
out.write_text("\n".join(lines))
print(f"ui-design-goldens: {len(list(design.glob('*.png')))} goldens, hashes -> {out}")
PY
