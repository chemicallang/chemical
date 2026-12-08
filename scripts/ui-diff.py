#!/usr/bin/env python3
"""Real pixel diff for two PNGs (Chemical UI P5.4b).

This is the `chemical ui diff` implementation used by `scripts/ui-cli.sh diff`
and by the MCP adapter. It decodes real PNG pixels with the Python standard
library (`zlib`), expands them to RGBA, compares every pixel, and reports an
FNV-1a 64-bit hash, the changed-pixel count, and the changed bounding box.

No file metadata, size heuristic, or perceptual score is used. Output is one
JSON object per line (the ui_cli envelope):

  {"ok":true,"command":"diff","result":{...}}

Exit codes match ui_cli: 0 success, 2 usage, 4 unsupported/invalid, 6 gate
failure (`--max-diff-pixels` exceeded).
"""

import argparse
import json
import struct
import sys
import zlib

PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"
# The UI host hashes screenshots with this exact FNV-1a seed (see
# lang/libs/ui_debug/src/debug.ch), so diff hashes match `screenshot.hash`.
FNV_OFFSET = 1469598103934665603
FNV_PRIME = 0x100000001B3
MASK64 = 0xFFFFFFFFFFFFFFFF

CHANNELS = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}


class DiffError(Exception):
    def __init__(self, code, message, exit_code=4):
        super().__init__(message)
        self.code = code
        self.message = message
        self.exit_code = exit_code


def _paeth(a, b, c):
    p = a + b - c
    pa = abs(p - a)
    pb = abs(p - b)
    pc = abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c


def _unfilter(raw, width, height, bpp):
    row_len = width * bpp
    out = bytearray(height * row_len)
    prev = bytearray(row_len)
    pos = 0
    for y in range(height):
        if pos >= len(raw):
            raise DiffError("InvalidArgument", "PNG IDAT is truncated (missing filter byte)")
        ftype = raw[pos]
        pos += 1
        line = bytearray(raw[pos:pos + row_len])
        if len(line) != row_len:
            raise DiffError("InvalidArgument", "PNG IDAT is truncated (short row)")
        pos += row_len
        if ftype == 0:
            pass
        elif ftype == 1:  # Sub
            for i in range(bpp, row_len):
                line[i] = (line[i] + line[i - bpp]) & 0xFF
        elif ftype == 2:  # Up
            for i in range(row_len):
                line[i] = (line[i] + prev[i]) & 0xFF
        elif ftype == 3:  # Average
            for i in range(row_len):
                left = line[i - bpp] if i >= bpp else 0
                line[i] = (line[i] + ((left + prev[i]) >> 1)) & 0xFF
        elif ftype == 4:  # Paeth
            for i in range(row_len):
                left = line[i - bpp] if i >= bpp else 0
                up_left = prev[i - bpp] if i >= bpp else 0
                line[i] = (line[i] + _paeth(left, prev[i], up_left)) & 0xFF
        else:
            raise DiffError("InvalidArgument", f"unsupported PNG filter type {ftype}")
        out[y * row_len:(y + 1) * row_len] = line
        prev = line
    return out


def decode_png(path):
    """Return (width, height, original_channels, RGBA bytes)."""
    try:
        data = open(path, "rb").read()
    except OSError as exc:
        raise DiffError("Io", f"cannot read {path}: {exc.strerror or exc}") from exc
    if len(data) < 8 or data[:8] != PNG_SIGNATURE:
        raise DiffError("InvalidArgument", f"{path} is not a PNG")
    pos = 8
    width = height = bit_depth = color_type = interlace = None
    palette = b""
    trns = b""
    idat = bytearray()
    while pos + 8 <= len(data):
        length = struct.unpack(">I", data[pos:pos + 4])[0]
        ctype = data[pos + 4:pos + 8]
        body = data[pos + 8:pos + 8 + length]
        if len(body) != length:
            raise DiffError("InvalidArgument", f"{path} has a truncated PNG chunk")
        pos += 12 + length
        if ctype == b"IHDR":
            if length < 13:
                raise DiffError("InvalidArgument", f"{path} has a short IHDR")
            width, height, bit_depth, color_type, _, _, interlace = struct.unpack(">IIBBBBB", body[:13])
        elif ctype == b"PLTE":
            palette = body
        elif ctype == b"tRNS":
            trns = body
        elif ctype == b"IDAT":
            idat += body
        elif ctype == b"IEND":
            break
    if width is None or height is None or color_type not in CHANNELS:
        raise DiffError("InvalidArgument", f"{path} has no usable IHDR")
    if width <= 0 or height <= 0:
        raise DiffError("InvalidArgument", f"{path} has invalid dimensions")
    if bit_depth != 8:
        raise DiffError("Unsupported", f"{path}: only 8-bit PNGs are supported (got {bit_depth})")
    if interlace != 0:
        raise DiffError("Unsupported", f"{path}: interlaced PNGs are not supported")
    if not idat:
        raise DiffError("InvalidArgument", f"{path} has no IDAT data")
    try:
        raw = zlib.decompress(bytes(idat))
    except zlib.error as exc:
        raise DiffError("InvalidArgument", f"{path}: PNG zlib decompression failed: {exc}") from exc
    channels = CHANNELS[color_type]
    bpp = channels
    row_len = width * bpp
    if len(raw) < height * (row_len + 1):
        raise DiffError("InvalidArgument", f"{path}: decompressed PNG data is too short")
    pixels = _unfilter(raw, width, height, bpp)

    if color_type == 6:
        return width, height, channels, bytes(pixels)
    if color_type == 2:
        out = bytearray(width * height * 4)
        for i in range(width * height):
            out[i * 4] = pixels[i * 3]
            out[i * 4 + 1] = pixels[i * 3 + 1]
            out[i * 4 + 2] = pixels[i * 3 + 2]
            out[i * 4 + 3] = 255
        return width, height, channels, bytes(out)
    if color_type == 0:
        out = bytearray(width * height * 4)
        for i, v in enumerate(pixels):
            out[i * 4] = v
            out[i * 4 + 1] = v
            out[i * 4 + 2] = v
            out[i * 4 + 3] = 255
        return width, height, channels, bytes(out)
    if color_type == 4:
        out = bytearray(width * height * 4)
        for i in range(width * height):
            v = pixels[i * 2]
            out[i * 4] = v
            out[i * 4 + 1] = v
            out[i * 4 + 2] = v
            out[i * 4 + 3] = pixels[i * 2 + 1]
        return width, height, channels, bytes(out)
    if color_type == 3:
        if not palette or len(palette) % 3 != 0:
            raise DiffError("InvalidArgument", f"{path} has no usable PLTE chunk")
        entries = len(palette) // 3
        out = bytearray(width * height * 4)
        for i in range(width * height):
            idx = pixels[i]
            if idx >= entries:
                raise DiffError("InvalidArgument", f"{path}: palette index {idx} is out of range")
            out[i * 4] = palette[idx * 3]
            out[i * 4 + 1] = palette[idx * 3 + 1]
            out[i * 4 + 2] = palette[idx * 3 + 2]
            out[i * 4 + 3] = trns[idx] if idx < len(trns) else 255
        return width, height, channels, bytes(out)
    raise DiffError("Unsupported", f"{path}: unsupported PNG color type {color_type}")


def fnv1a64(data):
    h = FNV_OFFSET
    for b in data:
        h ^= b
        h = (h * FNV_PRIME) & MASK64
    return f"{h:016x}"


def diff_images(path_a, path_b):
    wa, ha, ca, ra = decode_png(path_a)
    wb, hb, cb, rb = decode_png(path_b)
    if wa != wb or ha != hb:
        raise DiffError("InvalidArgument",
                        f"image dimensions do not match: {wa}x{ha} vs {wb}x{hb}")
    total = wa * ha
    changed = 0
    max_delta = 0
    min_x, min_y = wa, ha
    max_x = max_y = -1
    # Compare RGBA bytes; a pixel changes when any channel differs.
    for i in range(total):
        off = i * 4
        da = abs(ra[off] - rb[off])
        db = abs(ra[off + 1] - rb[off + 1])
        dc = abs(ra[off + 2] - rb[off + 2])
        dd = abs(ra[off + 3] - rb[off + 3])
        delta = max(da, db, dc, dd)
        if delta > max_delta:
            max_delta = delta
        if delta:
            changed += 1
            x = i % wa
            y = i // wa
            if x < min_x:
                min_x = x
            if y < min_y:
                min_y = y
            if x > max_x:
                max_x = x
            if y > max_y:
                max_y = y
    bbox = {"x": 0, "y": 0, "w": 0, "h": 0}
    if changed:
        bbox = {"x": min_x, "y": min_y, "w": max_x - min_x + 1, "h": max_y - min_y + 1}
    return {
        "a": path_a,
        "b": path_b,
        "width": wa,
        "height": ha,
        "channels_a": ca,
        "channels_b": cb,
        "decoded_channels": 4,
        "total_pixels": total,
        "changed_pixels": changed,
        "changed_ratio": round(changed / total, 6) if total else 0.0,
        "max_channel_delta": max_delta,
        "changed_bbox": bbox,
        "identical": changed == 0,
        "hash_a": fnv1a64(ra),
        "hash_b": fnv1a64(rb),
    }


def emit(obj):
    sys.stdout.write(json.dumps(obj, separators=(",", ":")) + "\n")
    sys.stdout.flush()


def main(argv):
    parser = argparse.ArgumentParser(add_help=False)
    parser.add_argument("images", nargs="*")
    parser.add_argument("--max-diff-pixels", type=int, default=None)
    parser.add_argument("--json", action="store_true")
    parser.add_argument("--human", action="store_true")
    parser.add_argument("--help", "-h", action="store_true")
    try:
        args = parser.parse_args(argv)
    except SystemExit:
        emit({"ok": False, "command": "diff",
              "error": {"code": "Usage", "message": "invalid diff arguments"},
              "exit_code": 2})
        return 2
    if args.help:
        print("usage: ui-diff.py A.png B.png [--max-diff-pixels N] [--human]", file=sys.stderr)
        return 0
    if len(args.images) != 2:
        emit({"ok": False, "command": "diff",
              "error": {"code": "Usage", "message": "diff needs two image paths"},
              "exit_code": 2})
        return 2
    if args.max_diff_pixels is not None and args.max_diff_pixels < 0:
        emit({"ok": False, "command": "diff",
              "error": {"code": "Usage", "message": "--max-diff-pixels must be >= 0"},
              "exit_code": 2})
        return 2
    try:
        result = diff_images(args.images[0], args.images[1])
    except DiffError as exc:
        emit({"ok": False, "command": "diff",
              "error": {"code": exc.code, "message": exc.message, "detail": "",
                        "jsonrpc_code": 0},
              "exit_code": exc.exit_code})
        return exc.exit_code
    exit_code = 0
    if args.max_diff_pixels is not None:
        result["max_diff_pixels"] = args.max_diff_pixels
        result["within_budget"] = result["changed_pixels"] <= args.max_diff_pixels
        if not result["within_budget"]:
            exit_code = 6
    if args.human:
        if result["changed_pixels"] == 0:
            print(f"diff identical ({result['width']}x{result['height']})")
        else:
            b = result["changed_bbox"]
            print(f"diff {result['changed_pixels']} pixel(s) changed "
                  f"({result['width']}x{result['height']}, bbox {b['x']},{b['y']} {b['w']}x{b['h']})")
    else:
        emit({"ok": True, "command": "diff", "result": result})
    return exit_code


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
