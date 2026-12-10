#!/usr/bin/env python3
"""P6.7 GTK3 runtime comparison probe (PyGObject, no GTK dev headers).

This is the fallback used when the GTK3 runtime and PyGObject bindings exist but
the development headers (`pkg-config gtk+-3.0`) do not. It builds a real GTK3
retained widget tree in a `Gtk.OffscreenWindow` and snapshots it with
`Gdk.pixbuf_get_from_window`, so the sample includes GTK layout, draw and the
pixel readback. It does not use a Python cairo binding.

The compiled C adapter in `main.c` is preferred when the headers exist. This
probe is labelled as a runtime/PyGObject probe in `toolkit_version` and
`measurement_scope`. It has no fair retained-widget expression for the
`chart-10k` canvas scenario, so that scenario is reported `not-expressible`
rather than forced into a misleading widget path.

No number is synthesised: every sample comes from this process on this host.
"""
from __future__ import annotations

import argparse
import json
import math
import sys
import time

try:
    import gi

    gi.require_version("Gtk", "3.0")
    gi.require_version("Gdk", "3.0")
    from gi.repository import Gdk, Gtk
except Exception as exc:  # pragma: no cover - runtime gate
    print(f"gtk-runtime-probe: GTK3/PyGObject unavailable: {exc}", file=sys.stderr)
    sys.exit(3)


def rss_kb():
    try:
        for line in open("/proc/self/status", encoding="utf-8"):
            if line.startswith("VmRSS:"):
                return int(line.split()[1])
    except Exception:
        pass
    return None


def rgb(i):
    colors = [(0.16, 0.17, 0.20), (0.12, 0.13, 0.15), (0.14, 0.25, 0.44), (0.10, 0.10, 0.12)]
    r, g, b = colors[i % 4]
    return Gdk.Color(int(r * 65535), int(g * 65535), int(b * 65535))


def make_static(nodes, width):
    root = Gtk.EventBox()
    root.modify_bg(Gtk.StateType.NORMAL, Gdk.Color(14 * 257, 15 * 257, 18 * 257))
    outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
    outer.set_margin_start(16)
    outer.set_margin_top(16)
    outer.set_margin_end(16)
    outer.set_margin_bottom(16)
    outer.set_spacing(4)
    per_row = max(1, (width - 32) // 52)
    row = None
    for i in range(nodes):
        if i % per_row == 0:
            row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL)
            row.set_spacing(4)
            outer.pack_start(row, False, False, 0)
        card = Gtk.EventBox()
        card.set_size_request(48, 24)
        card.modify_bg(Gtk.StateType.NORMAL, rgb(i))
        row.pack_start(card, False, False, 0)
    root.add(outer)
    return root


def make_table(nodes, width, height, row_height, columns):
    store = Gtk.ListStore(*([str] * len(columns)))
    for i in range(nodes):
        values = []
        for title, _ in columns:
            if title == "Release":
                values.append(f"v2026.12.{i}")
            elif title == "Service":
                values.append("api")
            elif title == "Status":
                values.append("Healthy")
            elif title == "Latency":
                values.append(f"{42 + (i % 17)} ms")
            elif title == "Name":
                values.append(["Ada", "Grace", "Linus", "Margaret", "Alan", "Barbara"][i % 6])
            elif title == "Message":
                values.append("Deterministic virtualized message body for the chat benchmark scene.")
            else:
                values.append("")
        store.append(values)
    tree = Gtk.TreeView(model=store)
    tree.set_headers_visible(True)
    tree.set_fixed_height_mode(True)
    tree.set_enable_search(False)
    for idx, (title, column_width) in enumerate(columns):
        renderer = Gtk.CellRendererText()
        renderer.set_property("font", "Sans 13" if row_height < 40 else "Sans 14")
        # Approximate the contract row height with ypad; GTK's exact row height
        # is a documented deviation.
        renderer.set_property("ypad", 2 if row_height < 40 else 24)
        col = Gtk.TreeViewColumn(title, renderer, text=idx)
        col.set_fixed_width(column_width)
        col.set_sizing(Gtk.TreeViewColumnSizing.FIXED)
        col.set_resizable(False)
        tree.append_column(col)
    tree.set_size_request(width, max(120, height - 96))
    scroller = Gtk.ScrolledWindow()
    scroller.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.NEVER)
    scroller.add(tree)
    scroller.set_size_request(width, height)
    return scroller, tree, tree.get_vadjustment()


def make_scene(scene, width, height, nodes, row_height):
    if scene not in ("list-100k", "chart-10k", "chat-10k"):
        return make_static(nodes, width), None, None
    if scene == "list-100k":
        columns = [("Release", 250), ("Service", 180), ("Status", 140), ("Latency", 120)]
        widget, tree, adj = make_table(nodes, width, height, row_height, columns)
        return widget, tree, adj
    if scene == "chat-10k":
        columns = [("Name", 160), ("Message", width - 200)]
        widget, tree, adj = make_table(nodes, width, height, row_height, columns)
        return widget, tree, adj
    raise SystemExit("chart-10k is not-expressible in the GTK runtime widget probe")


def main() -> int:
    started = time.perf_counter()
    ap = argparse.ArgumentParser()
    ap.add_argument("--scenario", required=True)
    ap.add_argument("--width", type=int, default=1920)
    ap.add_argument("--height", type=int, default=1080)
    ap.add_argument("--nodes", type=int, default=1000)
    ap.add_argument("--row-height", type=float, default=0.0)
    ap.add_argument("--font-px", type=int, default=0)
    ap.add_argument("--text", type=int, default=0)
    ap.add_argument("--velocity", type=float, default=0.0)
    ap.add_argument("--frames", type=int, default=20)
    ap.add_argument("--warmup", type=int, default=5)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    if not Gtk.init_check(sys.argv)[0]:
        print("gtk-runtime-probe: no usable GTK display", file=sys.stderr)
        return 3

    win = Gtk.OffscreenWindow()
    win.set_size_request(args.width, args.height)
    widget, tree, adjustment = make_scene(
        args.scenario, args.width, args.height, args.nodes, args.row_height
    )
    win.add(widget)
    win.show_all()
    while Gtk.events_pending():
        Gtk.main_iteration()
    gdk_window = win.get_window()
    if gdk_window is None:
        print("gtk-runtime-probe: offscreen window has no GdkWindow", file=sys.stderr)
        return 3
    gdk_window.process_updates(True)

    samples = []
    startup_ms = None
    offset = 0.0
    for f in range(args.warmup + args.frames):
        if args.velocity != 0.0 and adjustment is not None:
            offset = max(0.0, offset - args.velocity * 0.016)
            adjustment.set_value(offset)
        win.queue_draw()
        t0 = time.perf_counter()
        while Gtk.events_pending():
            Gtk.main_iteration()
        gdk_window.process_updates(True)
        pixbuf = Gdk.pixbuf_get_from_window(gdk_window, 0, 0, args.width, args.height)
        if pixbuf is None:
            print("gtk-runtime-probe: Gdk.pixbuf_get_from_window returned null", file=sys.stderr)
            return 3
        dt_us = (time.perf_counter() - t0) * 1_000_000.0
        if f == 0:
            startup_ms = (time.perf_counter() - started) * 1000.0
        if f >= args.warmup:
            samples.append(dt_us)

    values = sorted(samples)
    n = len(values)

    def pct(p):
        rank = int((p / 100.0) * n + 0.999999999)
        return values[max(1, min(n, rank)) - 1]

    record = {
        "schema": 1,
        "toolkit": "gtk",
        "toolkit_version": f"GTK {Gtk.get_major_version()}.{Gtk.get_minor_version()}.{Gtk.get_micro_version()} (PyGObject retained-widget runtime)",
        "scenario": args.scenario,
        "status": "ok",
        "warmup_frames": args.warmup,
        "frames": n,
        "samples_us": samples,
        "frame_us": {
            "samples": n,
            "p50": pct(50),
            "p95": pct(95),
            "p99": pct(99),
            "max": values[-1] if n else 0.0,
            "mean": sum(values) / n if n else 0.0,
        },
        "startup_ms": startup_ms,
        "rss_kb": rss_kb(),
        "binary_bytes": None,
        "notes": [
            "GTK3 OffscreenWindow retained widget tree snapshotted by Gdk.pixbuf_get_from_window; PyGObject runtime, no GTK dev headers",
            "the compiled C adapter is used instead when pkg-config gtk+-3.0 is available",
            "sample includes GTK layout/draw plus the pixbuf readback",
        ],
        "deviations": [
            "Python/PyGObject host overhead is part of the sample; this is not a compiled GTK C app",
            "TreeView row height is approximated with CellRendererText ypad instead of the contract's exact 28/76 px",
            "text uses the host Sans font, not the Chemical pinned test font",
        ],
    }
    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(record, f, indent=2)
        f.write("\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
