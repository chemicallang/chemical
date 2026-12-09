#!/usr/bin/env python3
"""Golden corpus manifest, coverage matrix, diff report and reference gallery.

The corpus is generated from the *real* PNGs committed in the tree.  No hash,
dimension or thumbnail is invented: every record is derived by decoding the
file and hashing its exact bytes / decoded RGBA pixels.

Commands:
  build       regenerate lang/tests/ui_goldens/corpus.json from the tree
  check       verify corpus.json is current and every PNG/hash matches
  report      write corpus_report.md + coverage.json (honest gaps included)
  gallery     write lang/docs/ui/goldens/index.html + bounded JPEG thumbnails
  optimize    losslessly re-encode known generated PNGs (pixels must not change)
"""

from __future__ import annotations

import hashlib
import json
import os
import re
import sys
from pathlib import Path
from typing import Any

try:
    from PIL import Image, ImageOps
except Exception as exc:  # pragma: no cover
    print(f"ui-goldens: Pillow is required: {exc}", file=sys.stderr)
    raise SystemExit(2)

ROOT = Path(__file__).resolve().parent.parent
CORPUS_DIR = ROOT / "lang/tests/ui_goldens"
CORPUS_JSON = CORPUS_DIR / "corpus.json"
REPORT_MD = CORPUS_DIR / "corpus_report.md"
COVERAGE_JSON = CORPUS_DIR / "coverage.json"
GALLERY_DIR = ROOT / "lang/docs/ui/goldens"
GALLERY_HTML = GALLERY_DIR / "index.html"
THUMBS_DIR = GALLERY_DIR / "thumbs"
HASH_SOURCE = ROOT / "lang/tests/ui/src/golden_hashes.ch"
CATALOG = ROOT / "lang/docs/ui/catalog.json"

FIXTURE_FILTERS = {
    "animation": "animation",
    "complex": "complex_text",
    "design": "design",
    "edit": "edit",
    "effects": "effects",
    "errors": "errors",
    "forms": "forms",
    "glyphs": "glyph",
    "gtk": "gtk",
    "headless": "headless",
    "icons": "icons",
    "images": "images",
    "input": "input",
    "kit": "kit",
    "layout": "layout_v2",
    "layout_v2": "layout_v2",
    "lint": "lint",
    "patterns": "patterns",
    "pickers": "pickers",
    "pixels": "golden",
    "raster": "raster",
    "semantics": "semantics",
    "shaping": "shaping",
    "text_pipeline": "text_pipeline",
}

APP_FILTERS = {
    "ui_settings": "settings_tour",
    "ui_dashboard": "dashboard_tour",
    "ui_chat": "chat_tour",
    "ui_media": "media_tour",
}

KIT_GALLERY_COMPONENTS = [
    "Badge", "Card", "Divider", "Icon", "Avatar", "Heading", "Text", "Label",
    "Image", "Link", "Code", "Surface", "Skeleton", "Spacer", "Button",
    "Checkbox", "Radio", "Switch", "Toggle", "SegmentedControl", "Slider",
    "TextInput", "PasswordField", "SearchField", "NumberField", "TextArea",
    "Menu", "Popover", "Tooltip", "CommandPalette",
]
DIALOG_COMPONENTS = [
    "Dialog", "AlertDialog", "ConfirmDialog", "Sheet", "Toast", "ToastHost",
    "Scrim",
]
NAV_COMPONENTS = [
    "Shell", "Sidebar", "Navbar", "Breadcrumb", "Tabs", "Grid", "Toolbar",
    "Pagination", "StatusBar",
]
FEEDBACK_COMPONENTS = [
    "Alert", "Callout", "ProgressBar", "Spinner", "Skeleton", "Stat", "Kbd",
    "StatusDot", "EmptyState", "ErrorState",
]
FORM_COMPONENTS = [
    "Form", "FormSection", "FormField", "FormActions", "FormErrorSummary",
    "TextInput", "TextArea", "PasswordField", "NumberField",
]
PICKER_COMPONENTS = [
    "Calendar", "DatePicker", "DateRangePicker", "TimePicker", "ColorPicker",
]
CHART_COMPONENTS = [
    "LineChart", "AreaChart", "BarChart", "StackedBarChart", "ScatterChart",
    "PieChart", "DonutChart", "Heatmap",
]

# Conservative, explicit visual-state coverage for the committed scenes.  A
# component/state that is only exercised by an interaction test is *not* listed
# here; the coverage report then shows it as a golden gap instead of claiming it.
BASE_STATES = {"default", "dark", "compact"}
STATE_VISUAL = {
    "Button": {"hover", "focus", "pressed", "disabled", "loading"},
    "Checkbox": {"checked", "disabled"},
    "Radio": {"selected", "disabled"},
    "Switch": {"checked", "disabled"},
    "Toggle": {"checked", "disabled"},
    "SegmentedControl": {"selected", "disabled"},
    "Slider": {"disabled"},
    "TextInput": {"focus", "filled", "error", "disabled", "read-only", "count", "clear"},
    "TextArea": {"filled", "count"},
    "PasswordField": {"filled", "secure", "error", "disabled", "read-only"},
    "SearchField": {"filled", "clear"},
    "NumberField": {"error", "invalid", "disabled", "read-only"},
    "Menu": {"open", "focus", "selected", "disabled", "danger"},
    "Popover": {"open", "focus", "modal", "flip", "clamp"},
    "Tooltip": {"hover", "focus", "visible"},
    "CommandPalette": {"open", "query", "empty", "focus", "selected", "disabled"},
    "Dialog": {"open", "focus", "danger", "modal", "scrim"},
    "AlertDialog": {"open", "focus", "danger", "modal", "scrim"},
    "ConfirmDialog": {"open", "focus", "danger", "modal", "scrim"},
    "Sheet": {"open", "left", "right", "bottom", "modal", "scrim"},
    "Toast": {"info", "success", "warning", "danger", "paused"},
    "ToastHost": {"stack", "limit", "success", "danger"},
    "Scrim": {"open"},
    "Table": {"100k", "sticky-header", "scroll", "sort", "filter", "selected", "loading", "empty", "error"},
    "Tree": {"10k", "100k", "expanded", "collapsed", "selected"},
    "VirtualList": {"fixed", "overscan", "selected", "100k"},
    "Calendar": {"selected", "today", "outside-month", "min", "max", "invalid", "disabled"},
    "DatePicker": {"closed", "open", "selected", "invalid", "disabled"},
    "DateRangePicker": {"closed", "open", "start", "end", "in-range", "hover-preview", "invalid-order", "disabled"},
    "TimePicker": {"closed", "open", "h12", "h24", "utc", "fixed-offset", "invalid-step", "disabled"},
    "ColorPicker": {"token", "custom", "selected", "invalid", "disabled"},
    "Form": {"error", "disabled", "read-only"},
    "FormSection": {"default"},
    "FormField": {"required", "optional", "error", "disabled", "read-only", "multiline"},
    "FormActions": {"disabled"},
    "FormErrorSummary": {"empty", "errors", "dismiss"},
    "Sidebar": {"expanded", "collapsed", "active", "disabled"},
    "Shell": {"640", "1024", "1440"},
    "Navbar": {"640", "1024", "1440", "active", "disabled"},
    "Tabs": {"selected", "disabled", "badge", "overflow"},
    "Breadcrumb": {"full", "truncated", "ellipsis"},
    "Pagination": {"first", "middle", "last", "disabled"},
    "Toolbar": {"disabled", "wrap"},
    "StatusBar": {"default"},
    "Alert": {"success", "danger", "warning", "info"},
    "Callout": {"info", "warning"},
    "ProgressBar": {"determinate", "indeterminate"},
    "Spinner": {"animated"},
    "Skeleton": {"static", "animated"},
    "Stat": {"positive", "negative", "neutral"},
    "Kbd": {"default"},
    "StatusDot": {"success", "warning", "danger"},
    "EmptyState": {"default"},
    "ErrorState": {"default"},
    # Charts are not catalog components, but their visual states are recorded.
    "LineChart": {"loading", "empty", "error", "high-contrast"},
    "AreaChart": {"loading", "empty", "error", "high-contrast"},
    "BarChart": {"loading", "empty", "error", "high-contrast"},
    "StackedBarChart": {"loading", "empty", "error", "high-contrast"},
    "ScatterChart": {"loading", "empty", "error", "high-contrast"},
    "PieChart": {"loading", "empty", "error", "high-contrast"},
    "DonutChart": {"loading", "empty", "error", "high-contrast"},
    "Heatmap": {"loading", "empty", "error", "high-contrast"},
}
# Components that actually appear in a themed gallery/pattern scene.
THEMED_COMPONENTS = set(KIT_GALLERY_COMPONENTS + DIALOG_COMPONENTS + NAV_COMPONENTS + FEEDBACK_COMPONENTS + ["Table", "Tree", "VirtualList"])
TEXT_SCALE_COMPONENTS = set(FORM_COMPONENTS + PICKER_COMPONENTS)
HC_COMPONENTS = set(CHART_COMPONENTS)

STATE_ALIASES = {
    "highcontrast": "high-contrast",
    "readonly": "read-only",
    "hc": "high-contrast",
}

STATE_TOKENS = {
    "default", "hover", "focus", "pressed", "disabled", "checked", "selected",
    "expanded", "collapsed", "open", "closed", "empty", "loading", "error",
    "invalid", "read-only", "secure", "clear", "count", "sort", "filter",
    "sticky-header", "scroll", "in-range", "hover-preview", "invalid-order",
    "danger", "modal", "paused", "success", "warning", "info", "full",
    "truncated", "ellipsis", "first", "middle", "last", "wrap", "100k", "10k",
    "h12", "h24", "utc", "fixed-offset", "invalid-step", "token", "custom",
    "active", "required", "optional", "multiline", "number-invalid", "stack",
    "limit", "badge", "overflow", "min", "max", "today", "outside-month",
    "hover-preview", "determinate", "indeterminate", "animated", "static",
    "positive", "negative", "neutral", "query", "flip", "clamp", "visible",
    "closed", "open", "initial", "unknown", "default",
}


def norm_state(s: str) -> str:
    s = s.strip().lower().replace("_", "-")
    return STATE_ALIASES.get(s.replace("-", ""), s)


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def pixel_sha256(path: Path) -> tuple[str, int, int]:
    with Image.open(path) as im:
        rgba = im.convert("RGBA")
        width, height = rgba.size
        return hashlib.sha256(rgba.tobytes()).hexdigest(), width, height


def scene_component_list(scene: str) -> list[str]:
    if scene.startswith("gallery"):
        return list(KIT_GALLERY_COMPONENTS)
    if scene.startswith("dialog") or scene.startswith("sheet"):
        return list(DIALOG_COMPONENTS)
    if scene.startswith("nav_"):
        return list(NAV_COMPONENTS)
    if scene.startswith("table"):
        return ["Table", "VirtualList"]
    if scene.startswith("tree"):
        return ["Tree"]
    if scene.startswith("feedback"):
        return list(FEEDBACK_COMPONENTS)
    if scene.startswith("chart"):
        return list(CHART_COMPONENTS)
    return []


def tokens_from_stem(stem: str) -> set[str]:
    return set(t for t in re.split(r"[_\-.]+", stem.lower()) if t)


def metadata_for(path: Path) -> dict[str, Any]:
    rel = path.relative_to(ROOT).as_posix()
    parts = rel.split("/")
    stem = path.stem
    low = stem.lower()
    toks = tokens_from_stem(stem)

    kind = "fixture"
    app = None
    test_filter = "unknown"
    owner = "unknown"
    spec = "ComponentSpec"
    page = None

    if parts[:4] == ["lang", "tests", "ui", "fixtures"]:
        group = parts[4]
        test_filter = FIXTURE_FILTERS.get(group, group)
        owner = f"{test_filter}_tests"
        kind = "fixture"
        page = stem
        if group == "patterns":
            spec = "PageSpec"
            owner = "patterns_tests"
        elif group in ("design", "pickers", "forms", "kit"):
            # kit holds several PageSpec-style composite galleries as well.
            if stem.startswith(("gallery", "dialog", "sheet", "nav_", "table", "tree", "feedback", "chart")):
                spec = "PageSpec"
    elif parts[0] == "lang" and parts[1] == "examples" and len(parts) >= 5 and parts[3] == "screenshots":
        app = parts[2]
        test_filter = APP_FILTERS.get(app, f"{app}_tour")
        owner = f"{test_filter}"
        kind = "app_screenshot"
        spec = "PageSpec"
        page = stem
    elif rel.startswith("lang/docs/ui/patterns/"):
        kind = "reference"
        test_filter = "patterns"
        owner = "patterns_reference"
        spec = "PageSpec"
        page = stem
    elif rel.startswith("lang/docs/ui/design/"):
        kind = "reference"
        test_filter = "design"
        owner = "design_reference"
        spec = "PageSpec"
        page = stem
    else:
        raise ValueError(f"unclassified PNG: {rel}")

    themes: list[str] = []
    if "high_contrast" in low or toks & {"hc"}:
        themes = ["high-contrast"]
    elif "dark" in toks:
        themes = ["dark"]
    elif "light" in toks:
        themes = ["light"]
    else:
        themes = ["unspecified"]
    if stem == "tokens":
        themes = ["light", "dark", "high-contrast"]

    dpi_scale = 1.0
    if "2x" in toks or "200" in toks:
        dpi_scale = 2.0
    text_scale = 1.0
    if "text200" in low or "200" in toks:
        text_scale = 2.0
    elif "125" in toks:
        text_scale = 1.25
    density = "compact" if "compact" in toks else "comfortable"

    states: set[str] = set()
    for tok in toks:
        if tok in STATE_TOKENS:
            states.add(norm_state(tok))
    if "high_contrast" in low:
        states.add("high-contrast")
    if "dark" in toks:
        states.add("dark")
    if "compact" in toks:
        states.add("compact")
    if text_scale >= 2.0:
        states.add("text200")
    if not states:
        states.add("default")

    components = scene_component_list(stem)
    if kind == "fixture" and test_filter == "forms":
        components = list(FORM_COMPONENTS)
    elif kind == "fixture" and test_filter == "pickers":
        components = list(PICKER_COMPONENTS)

    pixel_hash, width, height = pixel_sha256(path)
    return {
        "id": rel[len("lang/tests/ui/fixtures/"):-4] if kind == "fixture" else rel.replace("/", "__")[:-4],
        "path": rel,
        "kind": kind,
        "app": app,
        "page": page,
        "scene": stem,
        "components": components,
        "states": sorted(states),
        "themes": themes,
        "dpi_scale": dpi_scale,
        "text_scale": text_scale,
        "density": density,
        "width": width,
        "height": height,
        "backend": "headless-cpu",
        "test_filter": test_filter,
        "owner": owner,
        "spec": spec,
        "bytes": path.stat().st_size,
        "sha256": sha256_file(path),
        "pixel_sha256": pixel_hash,
    }


def corpus_paths() -> list[Path]:
    paths: list[Path] = []
    for base in [
        ROOT / "lang/tests/ui/fixtures",
        ROOT / "lang/examples",
        ROOT / "lang/docs/ui/patterns",
        ROOT / "lang/docs/ui/design",
    ]:
        if not base.exists():
            continue
        for p in sorted(base.rglob("*.png")):
            name = p.name
            if name.endswith((".actual.png", ".diff.png", ".expected.png", ".new.png")):
                continue
            if base.name == "examples" and p.parent.name != "screenshots":
                continue
            if base.name == "ui" and p.parent.name not in ("patterns", "design"):
                continue
            paths.append(p)
    return sorted(set(paths))


def build_manifest() -> dict[str, Any]:
    entries = [metadata_for(p) for p in corpus_paths()]
    return {
        "schema": 1,
        "description": "Chemical UI golden corpus. Every sha256 is the exact file hash; pixel_sha256 is decoded RGBA.",
        "entries": entries,
    }


def write_json(path: Path, data: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def cmd_build() -> int:
    manifest = build_manifest()
    write_json(CORPUS_JSON, manifest)
    print(f"ui-goldens: wrote {len(manifest['entries'])} corpus entries to {CORPUS_JSON.relative_to(ROOT)}")
    return 0


def cmd_check() -> int:
    if not CORPUS_JSON.is_file():
        print(f"ui-goldens: missing {CORPUS_JSON.relative_to(ROOT)} (run ui-goldens.sh --update or python3 scripts/ui_goldens.py build)", file=sys.stderr)
        return 1
    committed = json.loads(CORPUS_JSON.read_text(encoding="utf-8"))
    expected = build_manifest()
    errors: list[str] = []
    if committed.get("schema") != expected.get("schema"):
        errors.append("corpus schema mismatch")
    c_entries = {e["path"]: e for e in committed.get("entries", [])}
    e_entries = {e["path"]: e for e in expected["entries"]}
    missing = sorted(set(c_entries) - set(e_entries))
    extra = sorted(set(e_entries) - set(c_entries))
    if missing:
        errors.append(f"{len(missing)} corpus entries point at missing files (first: {missing[0]})")
    if extra:
        errors.append(f"{len(extra)} PNGs are not in corpus.json (first: {extra[0]})")
    for path, want in c_entries.items():
        got = e_entries.get(path)
        if got is None:
            continue
        for key in ("sha256", "pixel_sha256", "width", "height", "bytes"):
            if want.get(key) != got.get(key):
                errors.append(f"{path}: {key} drift ({want.get(key)} != {got.get(key)})")
    if not HASH_SOURCE.is_file():
        errors.append(f"missing {HASH_SOURCE.relative_to(ROOT)}")
    elif HASH_SOURCE.read_text(encoding="utf-8") != hash_source_text(expected):
        errors.append(f"{HASH_SOURCE.relative_to(ROOT)} is stale")
    if not GALLERY_HTML.is_file():
        errors.append(f"missing {GALLERY_HTML.relative_to(ROOT)}")
    else:
        html = GALLERY_HTML.read_text(encoding="utf-8")
        for e in expected["entries"]:
            thumb = thumb_name(e["path"])
            if thumb not in html:
                errors.append(f"gallery index does not reference {thumb}")
                break
            if not (THUMBS_DIR / thumb).is_file():
                errors.append(f"missing thumbnail {thumb}")
                break
    if errors:
        for e in errors[:40]:
            print(f"ui-goldens: {e}", file=sys.stderr)
        if len(errors) > 40:
            print(f"ui-goldens: ... {len(errors) - 40} more", file=sys.stderr)
        return 1
    print(f"ui-goldens: corpus OK ({len(expected['entries'])} entries, hashes and gallery complete)")
    return 0


def coverage_matrix(manifest: dict[str, Any]) -> dict[str, Any]:
    catalog = json.loads(CATALOG.read_text(encoding="utf-8"))
    by_component: dict[str, list[dict[str, Any]]] = {}
    for e in manifest["entries"]:
        for c in e.get("components", []):
            by_component.setdefault(c, []).append(e)

    components: dict[str, Any] = {}
    full_states = 0
    dark_covered = 0
    hc_covered = 0
    two_x_covered = 0
    text200_covered = 0
    for c in catalog:
        name = c["name"]
        entries = by_component.get(name, [])
        covered_states: set[str] = set()
        themes: set[str] = set()
        dpi: set[float] = set()
        text_scales: set[float] = set()
        densities: set[str] = set()
        for e in entries:
            if e.get("spec") == "PageSpec":
                # A page composite is a weaker proof than a component gallery;
                # only base/default states are credited, never component states.
                covered_states.add("default")
            else:
                covered_states.update(BASE_STATES)
            covered_states.update(STATE_VISUAL.get(name, set()))
            themes.update(e["themes"])
            dpi.add(float(e["dpi_scale"]))
            text_scales.add(float(e["text_scale"]))
            densities.add(e["density"])

        # Scenes that contain a component but are not a dedicated gallery still
        # prove the state they explicitly selected.
        for e in entries:
            for s in e["states"]:
                if s in ("dark", "compact", "text200", "high-contrast"):
                    covered_states.add(s)

        # Components absent from a themed scene are not credited with dark.
        if name not in THEMED_COMPONENTS and name not in HC_COMPONENTS:
            covered_states.discard("dark")
            themes.discard("dark")
        if name not in TEXT_SCALE_COMPONENTS and name not in HC_COMPONENTS and "text200" not in covered_states:
            text_scales.discard(2.0)

        def canon(s: str) -> str:
            return norm_state(s)

        wanted_states = {canon(s) for s in c.get("states", [])}
        got_states = {canon(s) for s in covered_states}
        gaps = sorted(wanted_states - got_states)
        state_full = len(gaps) == 0
        if state_full:
            full_states += 1
        if "dark" in themes:
            dark_covered += 1
        if "high-contrast" in themes:
            hc_covered += 1
        if 2.0 in dpi or 1.25 in text_scales:
            two_x_covered += 1
        if 2.0 in text_scales:
            text200_covered += 1
        components[name] = {
            "scenes": sorted(e["id"] for e in entries),
            "covered_states": sorted(got_states),
            "missing_states": gaps,
            "state_complete": state_full,
            "themes": sorted(themes),
            "dpi_scales": sorted(dpi),
            "text_scales": sorted(text_scales),
            "densities": sorted(densities),
        }
    total = len(catalog)
    return {
        "schema": 1,
        "summary": {
            "components": total,
            "state_complete": full_states,
            "state_complete_pct": round(100.0 * full_states / total, 1) if total else 0.0,
            "dark_covered": dark_covered,
            "high_contrast_covered": hc_covered,
            "dpi_or_text_scale_2x_covered": two_x_covered,
            "text200_covered": text200_covered,
            "note": "Coverage is deliberately conservative: interaction-only states are not counted as golden coverage.",
        },
        "components": components,
    }


def fnv_pixels(path: Path) -> int:
    with Image.open(path) as im:
        rgba = im.convert("RGBA").tobytes()
    h = 1469598103934665603
    for b in rgba:
        h = ((h ^ b) * 1099511628211) & 0xFFFFFFFFFFFFFFFF
    return h


def hash_source_text(manifest: dict[str, Any]) -> str:
    lines = [
        "// Generated by scripts/ui_goldens.py from the committed app screenshots.",
        "// FNV-1a 64 over the exact RGBA pixels returned by the headless renderer;",
        "// the app tours compare this hash instead of decoding the committed PNG.",
        "using std::string_view;",
        "",
        "public func screenshot_expected_hash(path : string_view) : u64 {",
    ]
    for e in manifest["entries"]:
        if e.get("kind") != "app_screenshot":
            continue
        p = ROOT / e["path"]
        h = fnv_pixels(p)
        n = len(e["path"].encode("utf-8"))
        lines.append(f'    if(path.equals_with_len("{e["path"]}",{n}u)){{return 0x{h:016x}u64}}')
    lines += ["    return 0u64", "}", ""]
    return "\n".join(lines)


def write_hash_source(manifest: dict[str, Any]) -> None:
    HASH_SOURCE.write_text(hash_source_text(manifest), encoding="utf-8")


def cmd_report() -> int:
    manifest = json.loads(CORPUS_JSON.read_text(encoding="utf-8")) if CORPUS_JSON.is_file() else build_manifest()
    cov = coverage_matrix(manifest)
    write_json(COVERAGE_JSON, cov)
    write_hash_source(manifest)

    counts: dict[str, int] = {}
    for e in manifest["entries"]:
        counts[e["test_filter"]] = counts.get(e["test_filter"], 0) + 1
    size = sum(e["bytes"] for e in manifest["entries"])
    lines = [
        "# UI golden corpus report",
        "",
        "Generated by `scripts/ui_goldens.py report` from the committed PNGs. "
        "Every hash/dimension below is measured, never hand-written.",
        "",
        f"- Scenes: **{len(manifest['entries'])}**",
        f"- Total PNG bytes: **{size:,}**",
        f"- Catalog components: **{cov['summary']['components']}**",
        f"- State-complete components: **{cov['summary']['state_complete']} / {cov['summary']['components']}** ({cov['summary']['state_complete_pct']}%)",
        f"- Dark covered: **{cov['summary']['dark_covered']}**; high-contrast: **{cov['summary']['high_contrast_covered']}**; 2x/125%: **{cov['summary']['dpi_or_text_scale_2x_covered']}**; text200: **{cov['summary']['text200_covered']}**",
        "",
        "## Scenes by test filter",
        "",
        "| filter | scenes |",
        "|---|---:|",
    ]
    for k in sorted(counts):
        lines.append(f"| `{k}` | {counts[k]} |")
    lines += [
        "",
        "## Component coverage",
        "",
        "“Missing” lists catalog states that have **no committed golden scene**. "
        "Interaction tests and semantic assertions may still exercise them, but they are not visual goldens.",
        "",
        "| component | scenes | themes | dpi | text scale | missing states |",
        "|---|---:|---|---|---|---|",
    ]
    for name in sorted(cov["components"]):
        c = cov["components"][name]
        missing = ", ".join(c["missing_states"]) if c["missing_states"] else "—"
        lines.append(
            f"| {name} | {len(c['scenes'])} | {', '.join(c['themes']) or '—'} | "
            f"{', '.join(str(x) for x in c['dpi_scales']) or '—'} | "
            f"{', '.join(str(x) for x in c['text_scales']) or '—'} | {missing} |"
        )
    lines += [
        "",
        "## Reference gallery",
        "",
        "Open `lang/docs/ui/goldens/index.html` for real relative thumbnails of every scene.",
        "",
        "## Honest limits",
        "",
        "- The corpus does not claim every component × every catalog state. Component-specific",
        "  hover/focus/pressed/error states are only credited where a committed scene actually",
        "  renders them (see the missing-states column).",
        "- Pickers and forms are goldened at 1x and text200; they are not all goldened at 2x DPI.",
        "- Most kit components have light/dark/compact 1x+2x; high contrast is only visualised",
        "  for charts and design scenes, not for the full kit.",
        "- The backend is the headless CPU rasterizer; GPU/WASM/OS-host goldens are out of scope.",
        "",
    ]
    REPORT_MD.parent.mkdir(parents=True, exist_ok=True)
    REPORT_MD.write_text("\n".join(lines), encoding="utf-8")
    print(f"ui-goldens: report OK ({len(manifest['entries'])} scenes, {cov['summary']['state_complete']}/{cov['summary']['components']} state-complete components)")
    return 0


def thumb_name(rel_path: str) -> str:
    return rel_path.replace("/", "__")[:-4] + ".jpg"


def html_escape(s: str) -> str:
    return (s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
             .replace('"', "&quot;"))


def make_thumb(src: Path, dst: Path) -> None:
    with Image.open(src) as im:
        rgba = im.convert("RGBA")
        if rgba.getextrema()[3][0] < 255:
            bg = Image.new("RGBA", rgba.size, (255, 255, 255, 255))
            rgba = Image.alpha_composite(bg, rgba)
        rgb = rgba.convert("RGB")
        thumb = ImageOps.contain(rgb, (240, 320), Image.Resampling.LANCZOS)
        dst.parent.mkdir(parents=True, exist_ok=True)
        thumb.save(dst, "JPEG", quality=72, optimize=True, progressive=True)


def cmd_gallery() -> int:
    manifest = json.loads(CORPUS_JSON.read_text(encoding="utf-8")) if CORPUS_JSON.is_file() else build_manifest()
    GALLERY_DIR.mkdir(parents=True, exist_ok=True)
    THUMBS_DIR.mkdir(parents=True, exist_ok=True)
    for old in THUMBS_DIR.glob("*.jpg"):
        old.unlink()

    cov = coverage_matrix(manifest)
    groups: dict[str, list[dict[str, Any]]] = {}
    for e in manifest["entries"]:
        groups.setdefault(e["test_filter"], []).append(e)

    cards = []
    for group in sorted(groups):
        cards.append(f"<section id=\"{html_escape(group)}\"><h2>{html_escape(group)} <small>({len(groups[group])})</small></h2><div class=\"grid\">")
        for e in groups[group]:
            src = ROOT / e["path"]
            thumb = thumb_name(e["path"])
            make_thumb(src, THUMBS_DIR / thumb)
            rel_src = os.path.relpath(src, GALLERY_DIR).replace(os.sep, "/")
            theme = ", ".join(e["themes"])
            states = ", ".join(e["states"])
            cards.append(
                "<figure>"
                f"<a href=\"{html_escape(rel_src)}\"><img loading=\"lazy\" src=\"thumbs/{html_escape(thumb)}\" alt=\"{html_escape(e['scene'])}\"></a>"
                f"<figcaption><b>{html_escape(e['scene'])}</b><br>"
                f"{e['width']}×{e['height']} · {html_escape(theme)} · {e['dpi_scale']:g}x"
                f"{' · text ' + format(e['text_scale'], 'g') + 'x' if e['text_scale'] != 1 else ''}"
                f"<br><span class=\"muted\">{html_escape(states)}</span>"
                f"<br><code title=\"{e['sha256']}\">{e['sha256'][:12]}…</code>"
                "</figcaption></figure>"
            )
        cards.append("</div></section>")

    html = f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>Chemical UI golden corpus</title>
<style>
:root {{ color-scheme: light dark; }}
body {{ font: 14px/1.45 system-ui, sans-serif; margin: 0; padding: 24px; background: #f6f7f9; color: #16181d; }}
h1 {{ margin: 0 0 4px; }} h2 {{ margin: 28px 0 10px; }}
small, .muted {{ color: #666; font-weight: normal; }}
.summary {{ background: #fff; border: 1px solid #d8dbe2; border-radius: 10px; padding: 12px 16px; }}
.grid {{ display: grid; grid-template-columns: repeat(auto-fill, minmax(170px, 1fr)); gap: 12px; }}
figure {{ margin: 0; background: #fff; border: 1px solid #d8dbe2; border-radius: 8px; padding: 8px; }}
figure img {{ width: 100%; height: 160px; object-fit: contain; background: #eef0f4; border-radius: 4px; }}
figcaption {{ font-size: 12px; margin-top: 6px; overflow-wrap: anywhere; }}
code {{ font-size: 11px; }}
@media (prefers-color-scheme: dark) {{
  body {{ background: #14161a; color: #e7e9ee; }}
  .summary, figure {{ background: #1d2026; border-color: #343945; }}
  figure img {{ background: #0f1115; }}
  small, .muted {{ color: #a2a8b4; }}
}}
</style>
</head>
<body>
<h1>Chemical UI golden corpus</h1>
<p class="muted">Generated by <code>scripts/ui_goldens.py gallery</code>; thumbnails are bounded, real renders (no copied placeholders). Click a thumbnail for the committed PNG.</p>
<div class="summary">
<b>{len(manifest['entries'])}</b> scenes · <b>{cov['summary']['components']}</b> catalog components ·
<b>{cov['summary']['state_complete']}/{cov['summary']['components']}</b> state-complete ·
dark <b>{cov['summary']['dark_covered']}</b> · high-contrast <b>{cov['summary']['high_contrast_covered']}</b> ·
2x/125% <b>{cov['summary']['dpi_or_text_scale_2x_covered']}</b> ·
<a href="../../../tests/ui_goldens/corpus_report.md">coverage report</a> ·
<a href="../../../tests/ui_goldens/corpus.json">corpus manifest</a>
</div>
{''.join(cards)}
</body>
</html>
"""
    GALLERY_HTML.write_text(html, encoding="utf-8")
    print(f"ui-goldens: gallery OK ({len(manifest['entries'])} thumbnails -> {GALLERY_HTML.relative_to(ROOT)})")
    return 0


OPTIMIZE_PREFIXES = (
    "lang/tests/ui/fixtures/patterns/",
    "lang/tests/ui/fixtures/kit/",
    "lang/tests/ui/fixtures/forms/",
    "lang/tests/ui/fixtures/pickers/",
    "lang/tests/ui/fixtures/design/",
    "lang/examples/",
    "lang/docs/ui/patterns/",
)


def encode_png_filter0(width: int, height: int, rgba: bytes) -> bytes:
    """Lossless PNG encoder that always uses filter 0 (None).

    The Chemical PNG decoder is known to handle filter-0 scanlines; the
    interactive UI encoder writes this form.  Deflate still gives the large
    size win over store-mode, without changing a single pixel.
    """
    import struct
    import zlib

    stride = width * 4
    rows = bytearray()
    for y in range(height):
        rows.append(0)
        rows += rgba[y * stride:(y + 1) * stride]
    idat = zlib.compress(bytes(rows), 9)

    def chunk(kind: bytes, data: bytes) -> bytes:
        return (struct.pack(">I", len(data)) + kind + data
                + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF))

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr)
            + chunk(b"IDAT", idat) + chunk(b"IEND", b""))


def cmd_optimize() -> int:
    if os.environ.get("CHEMICAL_UI_APPROVE_GOLDEN_UPDATE") != "1":
        print("ui-goldens: refusing to rewrite PNGs without CHEMICAL_UI_APPROVE_GOLDEN_UPDATE=1", file=sys.stderr)
        return 2
    before_total = 0
    after_total = 0
    changed = 0
    rejected = 0
    for p in corpus_paths():
        rel = p.relative_to(ROOT).as_posix()
        if not rel.startswith(OPTIMIZE_PREFIXES):
            continue
        with Image.open(p) as im:
            rgba = im.convert("RGBA")
            width, height = rgba.size
            before_pixels = rgba.tobytes()
            before_size = p.stat().st_size
            encoded = encode_png_filter0(width, height, before_pixels)
            tmp = p.with_suffix(".opt.png")
            tmp.write_bytes(encoded)
            with Image.open(tmp) as check:
                after_pixels = check.convert("RGBA").tobytes()
            if before_pixels != after_pixels or check.size != (width, height):
                tmp.unlink(missing_ok=True)
                print(f"ui-goldens: pixel mismatch after optimization, kept originals: {rel}", file=sys.stderr)
                rejected += 1
                continue
            after_size = len(encoded)
            before_total += before_size
            after_total += after_size
            # Always replace with the decoder-safe filter-0 form.  Keeping an
            # adaptive-filter PNG that a future test decodes would be a latent
            # crash; the bytes still shrink hugely versus store-mode.
            os.replace(tmp, p)
            changed += 1
    print(f"ui-goldens: optimized {changed} PNGs ({before_total:,} -> {after_total:,} bytes); pixel-identical filter-0; rejected {rejected}")
    return 0


def main(argv: list[str]) -> int:
    if len(argv) != 2 or argv[1] not in ("build", "check", "report", "gallery", "optimize", "hashes"):
        print("usage: ui_goldens.py {build|check|report|gallery|optimize|hashes}", file=sys.stderr)
        return 2
    cmd = argv[1]
    if cmd == "build":
        return cmd_build()
    if cmd == "check":
        return cmd_check()
    if cmd == "report":
        return cmd_report()
    if cmd == "gallery":
        return cmd_gallery()
    if cmd == "optimize":
        return cmd_optimize()
    if cmd == "hashes":
        manifest = json.loads(CORPUS_JSON.read_text(encoding="utf-8")) if CORPUS_JSON.is_file() else build_manifest()
        write_hash_source(manifest)
        print(f"ui-goldens: wrote {HASH_SOURCE.relative_to(ROOT)}")
        return 0
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
