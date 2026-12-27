#!/usr/bin/env python3
"""Deterministic synthetic 4K image fixtures for A1.20 image suite.

These are NOT upstream/real photographs or UI screenshots. They are
deterministic, synthetic 3840x2160 RGB fixtures generated with a fixed
algorithm (and, when available, Pillow's deterministic pixel operations) so
that hashes are reproducible on the same host/toolchain. Real-world corpora
were not present in the workspace; every result is exploratory and is not
comparable to upstream target measurements.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path

WIDTH = 3840
HEIGHT = 2160
CHANNELS = 3


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def make_photo_base_bytes() -> bytes:
    """640x360 deterministic photo-like base, later bicubic-scaled to 4K.

    Fixed LCG texture plus smooth sky/ground/horizon and simple sun/hill forms.
    """
    bw, bh = 640, 360
    out = bytearray(bw * bh * 3)
    s = 0x51A7C0DE
    p = 0
    for y in range(bh):
        v = y / float(bh - 1)
        for x in range(bw):
            s = (s * 1664525 + 1013904223) & 0xFFFFFFFF
            noise = ((s >> 16) & 31) - 16
            u = x / float(bw - 1)
            # sky gradient (upper part) and warm ground (lower part)
            if v < 0.46:
                sky = v / 0.46
                r = int(70 + 150 * sky)
                g = int(130 + 100 * sky)
                b = int(220 - 30 * sky)
            else:
                land = (v - 0.46) / 0.54
                r = int(55 + 90 * (1.0 - land))
                g = int(105 + 55 * (1.0 - land))
                b = int(60 + 25 * (1.0 - land))
            # horizon hills
            hill = 0.46 + 0.06 * ((x * 13 + (x // 17) * 7) % 23) / 23.0
            if v > hill and v < 0.58:
                hh = (v - hill) / 0.12
                r = int(r * (0.65 + 0.25 * hh))
                g = int(g * (0.75 + 0.20 * hh))
                b = int(b * (0.60 + 0.15 * hh))
            # sun disk
            dx = u - 0.72
            dy = v - 0.22
            if dx * dx + dy * dy < 0.006:
                r = min(255, r + 120)
                g = min(255, g + 105)
                b = min(255, b + 30)
            # narrow bright reflection stripe
            if abs(v - 0.70) < 0.006 and 0.18 < u < 0.82:
                r = min(255, r + 70)
                g = min(255, g + 65)
                b = min(255, b + 50)
            out[p] = max(0, min(255, r + noise))
            out[p + 1] = max(0, min(255, g + noise))
            out[p + 2] = max(0, min(255, b + noise))
            p += 3
    return bytes(out)


def make_photo_pil():
    from PIL import Image, ImageDraw

    base = Image.frombytes("RGB", (640, 360), make_photo_base_bytes())
    img = base.resize((WIDTH, HEIGHT), Image.Resampling.BICUBIC)
    draw = ImageDraw.Draw(img)
    # deterministic full-resolution detail: rule-of-thirds lines, frame border,
    # small block markers (sharp edges exercise PNG filters)
    for k in range(1, 3):
        x = (WIDTH * k) // 3
        y = (HEIGHT * k) // 3
        draw.line([(x, 0), (x, HEIGHT - 1)], fill=(235, 235, 225), width=3)
        draw.line([(0, y), (WIDTH - 1, y)], fill=(235, 235, 225), width=3)
    draw.rectangle([8, 8, WIDTH - 9, HEIGHT - 9], outline=(245, 245, 245), width=5)
    for i in range(16):
        x = 120 + i * 220
        y = 1700 + ((i * 37) % 180)
        draw.rectangle([x, y, x + 64, y + 48], fill=(245, 240, 210))
    return img


def make_ui_pil():
    from PIL import Image, ImageDraw

    img = Image.new("RGB", (WIDTH, HEIGHT), (22, 26, 34))
    draw = ImageDraw.Draw(img)
    # top bar
    draw.rectangle([0, 0, WIDTH - 1, 180], fill=(34, 41, 56))
    draw.rectangle([0, 170, WIDTH - 1, 180], fill=(80, 120, 200))
    # sidebar
    draw.rectangle([0, 181, 620, HEIGHT - 1], fill=(28, 33, 45))
    for i in range(34):
        y = 230 + i * 52
        w = 220 + ((i * 97) % 260)
        col = (90, 150, 240) if i == 4 else (120, 132, 152)
        draw.rectangle([38, y, 38 + w, y + 22], fill=col)
    # main panels
    draw.rectangle([660, 230, 1880, 780], fill=(38, 45, 60))
    draw.rectangle([1920, 230, WIDTH - 60, 780], fill=(38, 45, 60))
    # chart-like bars in first panel
    for i in range(24):
        h = 60 + ((i * 53) % 380)
        x = 700 + i * 46
        draw.rectangle([x, 760 - h, x + 30, 760], fill=(70, 170, 130))
    # text-like rows in second panel
    for i in range(28):
        y = 280 + i * 30
        w = 260 + ((i * 173) % 720)
        draw.rectangle([1980, y, 1980 + w, y + 12], fill=(165, 175, 195))
    # lower cards
    for row in range(4):
        for col in range(6):
            x0 = 660 + col * 520
            y0 = 840 + row * 310
            draw.rectangle([x0, y0, x0 + 480, y0 + 270], fill=(42, 49, 65),
                           outline=(70, 80, 100), width=2)
            draw.rectangle([x0 + 24, y0 + 24, x0 + 320, y0 + 46],
                           fill=(205, 214, 232))
            draw.rectangle([x0 + 24, y0 + 72, x0 + 420, y0 + 86],
                           fill=(130, 142, 162))
            draw.rectangle([x0 + 24, y0 + 104, x0 + 260, y0 + 118],
                           fill=(130, 142, 162))
            draw.rectangle([x0 + 24, y0 + 210, x0 + 160, y0 + 250],
                           fill=(64, 130, 220))
    # fine grid / border
    for x in range(0, WIDTH, 240):
        draw.line([(x, 181), (x, HEIGHT - 1)], fill=(32, 37, 48), width=1)
    draw.rectangle([0, 0, WIDTH - 1, HEIGHT - 1], outline=(92, 104, 128), width=2)
    return img


def make_fixtures(out_dir: Path) -> dict:
    from PIL import Image

    out_dir.mkdir(parents=True, exist_ok=True)
    photo = make_photo_pil()
    ui = make_ui_pil()

    photo_png = out_dir / "photo.png"
    ui_png = out_dir / "ui.png"
    photo_jpg = out_dir / "photo.jpg"
    photo_webp = out_dir / "photo.webp"
    ui_webp = out_dir / "ui.webp"
    photo_raw = out_dir / "photo.rgb"
    ui_raw = out_dir / "ui.rgb"

    photo.save(photo_png, format="PNG", compress_level=6, optimize=False)
    ui.save(ui_png, format="PNG", compress_level=6, optimize=False)
    photo.save(photo_jpg, format="JPEG", quality=85, subsampling=2,
               optimize=False, progressive=False)
    photo.save(photo_webp, format="WEBP", quality=75, method=4,
               lossless=False, exact=False)
    ui.save(ui_webp, format="WEBP", quality=80, method=4,
            lossless=True, exact=True)

    raw_photo = photo.tobytes()
    photo_raw.write_bytes(raw_photo)
    raw_ui = ui.tobytes()
    ui_raw.write_bytes(raw_ui)

    def info(path: Path, kind: str, w: int = WIDTH, h: int = HEIGHT,
             extra: dict | None = None) -> dict:
        d = {
            "path": path.name,
            "kind": kind,
            "width": w,
            "height": h,
            "channels": 3,
            "size_bytes": path.stat().st_size,
            "sha256": sha256_file(path),
            "synthetic": True,
        }
        if extra:
            d.update(extra)
        return d

    manifest = {
        "schema": "chemical-a1.20-image-fixture.v1",
        "name": "synthetic-4k-photo-ui",
        "synthetic": True,
        "source": "deterministic generator (LCG base + Pillow deterministic resize/draw/save); not upstream photo/UI corpus",
        "dimensions": {"width": WIDTH, "height": HEIGHT, "channels": CHANNELS},
        "generator": "bench/competitive/suites/image/fixture.py::make_fixtures",
        "generator_sha256": sha256_file(Path(__file__).resolve()),
        "pillow_version": getattr(Image, "__version__", "unknown"),
        "fixtures": {
            "photo_png": info(photo_png, "PNG RGB 8-bit non-interlaced",
                              extra={"workload": "png-decode-photo"}),
            "ui_png": info(ui_png, "PNG RGB 8-bit non-interlaced",
                           extra={"workload": "png-decode-ui"}),
            "photo_raw_rgb": info(photo_raw, "raw RGB pixel buffer",
                                  extra={
                                      "workloads": ["png-encode-photo", "jpeg-420-encode"],
                                      "pixel_sha256": sha256_bytes(raw_photo),
                                  }),
            "ui_raw_rgb": info(ui_raw, "raw RGB pixel buffer",
                               extra={
                                   "workload": "webp-vp8l-encode",
                                   "pixel_sha256": sha256_bytes(raw_ui),
                               }),
            "photo_jpeg": info(photo_jpg, "JPEG baseline 4:2:0 quality=85",
                               extra={"workload": "jpeg-420-decode",
                                      "save_options": {"quality": 85, "subsampling": 2,
                                                       "progressive": False}}),
            "photo_webp": info(photo_webp, "WebP lossy VP8 quality=75 method=4",
                               extra={"workload": "webp-vp8-decode",
                                      "save_options": {"quality": 75, "method": 4,
                                                       "lossless": False}}),
            "ui_webp": info(ui_webp, "WebP lossless VP8L quality=80 method=4",
                            extra={"workload": "webp-vp8l-decode",
                                   "save_options": {"quality": 80, "method": 4,
                                                    "lossless": True}}),
        },
        "oracle_raw_pixels": {
            "photo": {
                "size_bytes": len(raw_photo),
                "sha256": sha256_bytes(raw_photo),
                "channels": 3,
            },
            "ui": {
                "size_bytes": len(raw_ui),
                "sha256": sha256_bytes(raw_ui),
                "channels": 3,
            },
        },
        "notes": [
            "All fixtures are deterministic synthetic 3840x2160 RGB images.",
            "photo.jpg uses 4:2:0 chroma subsampling (PIL subsampling=2).",
            "Pillow is used only to generate deterministic fixtures and as an independent decode/encode correctness oracle; it is never used for rival timing.",
            "Format fixtures may vary across different Pillow/libjpeg/libturbo/libwebp versions; hashes are pinned for this host run.",
        ],
    }
    (out_dir / "manifest.json").write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n")
    return manifest


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--out-dir", default=".")
    ap.add_argument("--manifest", default=None)
    args = ap.parse_args()
    out = Path(args.out_dir)
    manifest = make_fixtures(out)
    if args.manifest:
        Path(args.manifest).write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n")
    print(json.dumps(manifest, indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    sys.exit(main())
