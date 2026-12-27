#!/usr/bin/env python3
"""Independent Python/stdlib reference oracle for the A1.20 JSON suite.

NOT a Blood/yyjson/simdjson rival and NOT a performance claim.  This driver
implements the suite's exact output contract with CPython's standard `json`
module so that the Chemical ports and the labelled C reference driver can be
checked byte-for-byte.  Numbers retain their raw JSON spelling (via parse_int /
parse_float hooks) so the canonical DOM output and the stream event transcript
match Chemical's `JsonValue.Number` raw-text model.

Usage:
    python3 oracle.py --mode stream|dom|typed --fixture <path>
"""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

FNV_OFFSET = 1469598103934665603
FNV_PRIME = 1099511628211
MASK64 = (1 << 64) - 1


class RawNumber(str):
    """Raw JSON number token preserved verbatim (like Chemical JsonValue.Number)."""


def parse_raw(text: str):
    return json.loads(
        text,
        parse_int=RawNumber,
        parse_float=RawNumber,
    )


def fnv_init() -> int:
    return FNV_OFFSET


def fnv_byte(h: int, b: int) -> int:
    return ((h ^ (b & 0xFF)) * FNV_PRIME) & MASK64


def fnv_bytes(h: int, data: bytes) -> int:
    for b in data:
        h = fnv_byte(h, b)
    return h


# ---------------------------------------------------------------------------
# DOM mode: parse with raw-number preservation, emit compact canonical JSON
# matching Chemical json::stringify + trailing newline.
# ---------------------------------------------------------------------------
def _emit_json_string(out: bytes, value: str) -> bytes:
    # Python's ensure_ascii=False escaping matches Chemical's
    # append_escaped_char for quotes/backslash/\b\f\n\r\t and \u00xx control
    # characters, while non-ASCII UTF-8 bytes pass through unchanged.
    return out + json.dumps(value, ensure_ascii=False).encode("utf-8")


def _emit_value(out: bytes, value) -> bytes:
    if value is None:
        return out + b"null"
    if value is True:
        return out + b"true"
    if value is False:
        return out + b"false"
    if isinstance(value, RawNumber):
        return out + value.encode("ascii")
    if isinstance(value, str):
        return _emit_json_string(out, value)
    if isinstance(value, list):
        out += b"["
        for i, item in enumerate(value):
            if i:
                out += b","
            out = _emit_value(out, item)
        return out + b"]"
    if isinstance(value, dict):
        out += b"{"
        for i, (key, item) in enumerate(value.items()):
            if i:
                out += b","
            out = _emit_json_string(out, key)
            out += b":"
            out = _emit_value(out, item)
        return out + b"}"
    raise TypeError(f"unsupported JSON value: {type(value)!r}")


def render_dom(text: str) -> bytes:
    return _emit_value(b"", parse_raw(text)) + b"\n"


# ---------------------------------------------------------------------------
# Stream mode: reconstruct the exact SAX event transcript digest computed by
# Chemical's safe JsonSaxHandler (no DOM built in Chemical).
#
# Transcript framing (every callback = one event):
#   scalar/container tags: one byte from  { } [ ] N T F
#   K / S / D callbacks:   one tag byte, then the payload byte length as an
#                           8-byte little-endian u64, then the payload bytes
#                            (decoded UTF-8 for keys/strings, raw spelling for
#                            numbers).  FNV-1a 64-bit is updated over every
#                            transcript byte in order.
# ---------------------------------------------------------------------------
class StreamState:
    __slots__ = ("h", "nbytes", "events")

    def __init__(self) -> None:
        self.h = FNV_OFFSET
        self.nbytes = 0
        self.events = 0

    def _byte(self, b: int) -> None:
        self.h = fnv_byte(self.h, b)
        self.nbytes += 1

    def tag(self, tag_byte: int) -> None:
        self.events += 1
        self._byte(tag_byte)

    def payload(self, tag_byte: int, data: bytes) -> None:
        self.events += 1
        self._byte(tag_byte)
        n = len(data)
        for shift in range(0, 64, 8):
            self._byte((n >> shift) & 0xFF)
        for b in data:
            self._byte(b)


def _stream_walk(st: StreamState, value) -> None:
    if value is None:
        st.tag(ord("N"))
    elif value is True:
        st.tag(ord("T"))
    elif value is False:
        st.tag(ord("F"))
    elif isinstance(value, RawNumber):
        st.payload(ord("D"), value.encode("ascii"))
    elif isinstance(value, str):
        st.payload(ord("S"), value.encode("utf-8"))
    elif isinstance(value, list):
        st.tag(ord("["))
        for item in value:
            _stream_walk(st, item)
        st.tag(ord("]"))
    elif isinstance(value, dict):
        st.tag(ord("{"))
        for key, item in value.items():
            st.payload(ord("K"), key.encode("utf-8"))
            _stream_walk(st, item)
        st.tag(ord("}"))
    else:
        raise TypeError(f"unsupported JSON value in stream: {type(value)!r}")


def render_stream(text: str) -> bytes:
    st = StreamState()
    _stream_walk(st, parse_raw(text))
    return f"stream events={st.events} bytes={st.nbytes} fnv={st.h:016x}\n".encode("ascii")


# ---------------------------------------------------------------------------
# Typed mode: corpus-specific typed extraction from the parsed tree.
# ---------------------------------------------------------------------------
def _get(obj, key: str):
    if not isinstance(obj, dict) or key not in obj:
        raise ValueError(f"missing field {key!r}")
    return obj[key]


def _get_str(obj, key: str) -> str:
    v = _get(obj, key)
    if not isinstance(v, str) or isinstance(v, RawNumber):
        raise ValueError(f"field {key!r} is not a string")
    return v


def _get_int(obj, key: str) -> int:
    v = _get(obj, key)
    if not isinstance(v, RawNumber) or not isinstance(v, str):
        raise ValueError(f"field {key!r} is not a number")
    s = str(v)
    if any(c in s for c in ".eE"):
        raise ValueError(f"field {key!r} is not an integer: {s!r}")
    return int(s)


def parse_scaled100(token: str) -> int:
    """Parse a decimal number with at most 2 fractional digits into x100."""
    s = str(token)
    if not s:
        raise ValueError("empty number")
    neg = False
    i = 0
    if s[0] == "-":
        neg = True
        i = 1
    elif s[0] == "+":
        i = 1
    if i >= len(s):
        raise ValueError(f"bad number {token!r}")
    whole = 0
    digits_before = 0
    while i < len(s) and "0" <= s[i] <= "9":
        whole = whole * 10 + (ord(s[i]) - 48)
        digits_before += 1
        i += 1
    if digits_before == 0:
        raise ValueError(f"bad number {token!r}")
    frac = 0
    frac_digits = 0
    if i < len(s) and s[i] == ".":
        i += 1
        while i < len(s) and "0" <= s[i] <= "9":
            if frac_digits < 2:
                frac = frac * 10 + (ord(s[i]) - 48)
            elif ord(s[i]) != 48:
                raise ValueError(f"more than 2 fractional digits: {token!r}")
            frac_digits += 1
            i += 1
        if frac_digits == 0:
            raise ValueError(f"bad fraction: {token!r}")
    if i != len(s):
        raise ValueError(f"bad trailing number text: {token!r}")
    if frac_digits == 1:
        frac *= 10
    val = whole * 100 + frac
    return -val if neg else val


def _hash_str(h: int, s: str) -> int:
    b = s.encode("utf-8")
    h = fnv_bytes(h, b)
    return fnv_byte(h, 0)


def render_typed(text: str) -> bytes:
    root = parse_raw(text)
    kind = _get_str(root, "kind")
    h = FNV_OFFSET

    if kind == "canada":
        features = _get(root, "features")
        if not isinstance(features, list):
            raise ValueError("features is not an array")
        id_sum = 0
        pairs = 0
        sum_x100 = 0
        sum_y100 = 0
        name_bytes = 0
        region_bytes = 0

        def walk_coords(v) -> None:
            nonlocal pairs, sum_x100, sum_y100
            if isinstance(v, list):
                if (
                    len(v) == 2
                    and isinstance(v[0], RawNumber)
                    and isinstance(v[1], RawNumber)
                ):
                    pairs += 1
                    sum_x100 += parse_scaled100(str(v[0]))
                    sum_y100 += parse_scaled100(str(v[1]))
                    return
                for item in v:
                    walk_coords(item)
                return
            raise ValueError("unexpected coordinate node")

        for feat in features:
            if not isinstance(feat, dict):
                raise ValueError("feature is not an object")
            id_sum += _get_int(feat, "id")
            props = _get(feat, "properties")
            name = _get_str(props, "name")
            region = _get_str(props, "region")
            name_bytes += len(name.encode("utf-8"))
            region_bytes += len(region.encode("utf-8"))
            h = _hash_str(h, name)
            h = _hash_str(h, region)
            geom = _get(feat, "geometry")
            gtype = _get_str(geom, "type")
            h = _hash_str(h, gtype)
            walk_coords(_get(geom, "coordinates"))
        return (
            f"typed canada features={len(features)} id_sum={id_sum} pairs={pairs} "
            f"sum_x100={sum_x100} sum_y100={sum_y100} name_bytes={name_bytes} "
            f"region_bytes={region_bytes} fnv={h:016x}\n"
        ).encode("ascii")

    if kind == "citm":
        events = _get(root, "events")
        venues = _get(root, "venues")
        perfs = _get(root, "performances")
        if not isinstance(events, dict) or not isinstance(venues, dict) or not isinstance(perfs, list):
            raise ValueError("bad citm containers")
        id_sum = 0
        capacity_sum = 0
        price_sum = 0
        name_bytes = 0
        for key, ev in events.items():
            if not isinstance(ev, dict):
                raise ValueError("event is not an object")
            h = _hash_str(h, key)
            id_sum += _get_int(ev, "id")
            name = _get_str(ev, "name")
            name_bytes += len(name.encode("utf-8"))
            h = _hash_str(h, name)
        for key, venue in venues.items():
            if not isinstance(venue, dict):
                raise ValueError("venue is not an object")
            h = _hash_str(h, key)
            id_sum += _get_int(venue, "id")
            capacity_sum += _get_int(venue, "capacity")
            name = _get_str(venue, "name")
            name_bytes += len(name.encode("utf-8"))
            h = _hash_str(h, name)
        for perf in perfs:
            if not isinstance(perf, dict):
                raise ValueError("performance is not an object")
            id_sum += _get_int(perf, "id")
            prices = _get(perf, "prices")
            if not isinstance(prices, list):
                raise ValueError("prices is not an array")
            for p in prices:
                price_sum += parse_scaled100(str(p))
        return (
            f"typed citm events={len(events)} venues={len(venues)} performances={len(perfs)} "
            f"id_sum={id_sum} capacity_sum={capacity_sum} price_sum={price_sum} "
            f"name_bytes={name_bytes} fnv={h:016x}\n"
        ).encode("ascii")

    if kind == "twitter":
        statuses = _get(root, "statuses")
        if not isinstance(statuses, list):
            raise ValueError("statuses is not an array")
        status_id_sum = 0
        user_id_sum = 0
        followers_sum = 0
        retweet_sum = 0
        favorite_sum = 0
        text_bytes = 0
        screen_bytes = 0
        name_bytes = 0
        for status in statuses:
            if not isinstance(status, dict):
                raise ValueError("status is not an object")
            status_id_sum += _get_int(status, "id")
            retweet_sum += _get_int(status, "retweet_count")
            favorite_sum += _get_int(status, "favorite_count")
            text = _get_str(status, "text")
            text_bytes += len(text.encode("utf-8"))
            h = _hash_str(h, text)
            user = _get(status, "user")
            user_id_sum += _get_int(user, "id")
            followers_sum += _get_int(user, "followers_count")
            screen = _get_str(user, "screen_name")
            uname = _get_str(user, "name")
            screen_bytes += len(screen.encode("utf-8"))
            name_bytes += len(uname.encode("utf-8"))
            h = _hash_str(h, screen)
            h = _hash_str(h, uname)
        return (
            f"typed twitter statuses={len(statuses)} status_id_sum={status_id_sum} "
            f"user_id_sum={user_id_sum} followers_sum={followers_sum} "
            f"retweet_sum={retweet_sum} favorite_sum={favorite_sum} "
            f"text_bytes={text_bytes} screen_bytes={screen_bytes} name_bytes={name_bytes} "
            f"fnv={h:016x}\n"
        ).encode("ascii")

    raise ValueError(f"unknown kind {kind!r}")


def render(mode: str, fixture_text: str) -> bytes:
    if mode == "stream":
        return render_stream(fixture_text)
    if mode == "dom":
        return render_dom(fixture_text)
    if mode == "typed":
        return render_typed(fixture_text)
    raise ValueError(f"unknown mode {mode!r}")


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--mode", required=True, choices=["stream", "dom", "typed"])
    ap.add_argument("--fixture", required=True)
    args = ap.parse_args(argv)
    text = Path(args.fixture).read_text(encoding="utf-8")
    sys.stdout.buffer.write(render(args.mode, text))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
