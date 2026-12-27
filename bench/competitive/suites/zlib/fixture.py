#!/usr/bin/env python3
"""Deterministic synthetic Silesia-like fixture for A1.20 compression suites.

This is NOT the real Silesia corpus; the corpus is absent on this host.
"""
from __future__ import annotations
import hashlib
import struct
import sys

class LCG:
    def __init__(self, seed: int) -> None:
        self.s = seed & 0xFFFFFFFF
    def next(self) -> int:
        self.s = (self.s * 1664525 + 1013904223) & 0xFFFFFFFF
        return self.s
    def byte(self) -> int:
        return (self.next() >> 16) & 0xFF
    def range(self, n: int) -> int:
        return self.next() % n

def make_fixture(size: int = 524288) -> bytes:
    out = bytearray()
    words = (b"the of and to in a is that for it as was with be by on not he i this "
             b"are or his from at which but have an they you were her she there would "
             b"their we him been has when who will more no if out so said what up its "
             b"about into than them can only other new some could time these two may "
             b"then do first any my now such like our over man me even most made after").split()
    tags = [b"section", b"item", b"record", b"field", b"entry", b"node", b"value", b"name"]
    lcg = LCG(0x51E51A20)
    seg = size // 12
    rem = size - seg * 12
    # segment 0: English prose-like
    target = seg + (1 if rem > 0 else 0)
    while len(out) < target:
        line = bytearray()
        while len(line) < 74:
            w = words[lcg.range(len(words))]
            if len(line) + len(w) + 1 > 78:
                break
            if len(line):
                line.append(32)
            line.extend(w)
            if lcg.range(14) == 0:
                line.append(44)
        line.extend(b".\n")
        out.extend(line)
    del out[target:]
    # segment 1: source code-like
    target = len(out) + seg + (1 if rem > 1 else 0)
    ln = 0
    while len(out) < target:
        s = (f"    let value_{ln % 37} = compute({lcg.range(100000)}, "
             f"0x{lcg.next():08x}) // field {ln % 11}\n").encode()
        out.extend(s)
        ln += 1
    del out[target:]
    # segment 2: XML-like
    target = len(out) + seg + (1 if rem > 2 else 0)
    ln = 0
    while len(out) < target:
        t = tags[lcg.range(len(tags))]
        s = (b"  <" + t + b' id="' + str(ln).encode() + b'" kind="' +
             tags[lcg.range(len(tags))] + b'">value ' + str(lcg.range(9999)).encode() +
             b"</" + t + b">\n")
        out.extend(s)
        ln += 1
    del out[target:]
    # segment 3: executable-like byte patterns
    target = len(out) + seg + (1 if rem > 3 else 0)
    while len(out) < target:
        out.extend(b"\x55\x48\x89\xe5\x48\x83\xec")
        out.extend(bytes([lcg.byte(), lcg.byte()]))
        out.extend(b"\x48\x8b\x45\xf8\xc9\xc3")
        if lcg.range(5) == 0:
            out.extend(b"\x00" * 12)
    del out[target:]
    # segment 4: dense pseudo-random bytes
    target = len(out) + seg + (1 if rem > 4 else 0)
    while len(out) < target:
        out.append(lcg.byte())
    del out[target:]
    # segment 5: fixed database-like records
    target = len(out) + seg + (1 if rem > 5 else 0)
    rec = 0
    while len(out) < target:
        s = struct.pack("<I", rec) + b"|user_%06d|active|score=%d|region=%s\n" % (
            rec % 1000000, lcg.range(100000), b"EU" if rec % 2 == 0 else b"US")
        out.extend(s)
        rec += 1
    del out[target:]
    # segment 6: numeric decimal table
    target = len(out) + seg + (1 if rem > 6 else 0)
    ln = 0
    while len(out) < target:
        s = (f"{lcg.range(10000):6d} {lcg.next()/4294967296.0:.9f} "
             f"{(lcg.next() % 2000000 - 1000000)/1000.0:9.3f} {ln:05d}\n").encode()
        out.extend(s)
        ln += 1
    del out[target:]
    # segment 7: DNA-like alphabet
    target = len(out) + seg + (1 if rem > 7 else 0)
    alpha = b"ACGT"
    line = bytearray()
    while len(out) < target:
        line.append(alpha[lcg.range(4)])
        if len(line) == 70:
            line.append(10)
            out.extend(line)
            line = bytearray()
    out.extend(line)
    del out[target:]
    # segment 8: sparse zero blocks
    target = len(out) + seg + (1 if rem > 8 else 0)
    while len(out) < target:
        if lcg.range(20) == 0:
            out.extend(bytes([lcg.byte(), lcg.byte(), lcg.byte(), 0, 0]))
        else:
            out.extend(b"\x00" * 16)
    del out[target:]
    # segment 9: structured binary u32 records
    target = len(out) + seg + (1 if rem > 9 else 0)
    rec = 0
    while len(out) < target:
        out.extend(struct.pack("<IIII", rec, rec * 3 + 1, (rec ^ 0xA5A5A5A5) & 0xFFFFFFFF, rec >> 1))
        rec += 1
    del out[target:]
    # segment 10: log lines
    target = len(out) + seg + (1 if rem > 10 else 0)
    ln = 0
    levels = [b"INFO", b"WARN", b"DEBUG", b"ERROR"]
    while len(out) < target:
        s = (b"2026-12-27T12:%02d:%02dZ %s worker=%d task=compress msg=completed bytes=%d\n" % (
            ln % 60, (ln * 7) % 60, levels[lcg.range(4)], ln % 16, lcg.range(100000)))
        out.extend(s)
        ln += 1
    del out[target:]
    # segment 11: mixed dictionary + pseudo-random tail
    target = size
    while len(out) < target:
        r = lcg.range(10)
        if r < 6:
            w = words[lcg.range(len(words))]
            out.extend(w)
            out.extend(b" " + struct.pack("<I", lcg.next()) + b" ")
        else:
            out.append(lcg.byte())
    del out[target:]
    return bytes(out)

if __name__ == "__main__":
    data = make_fixture()
    path = sys.argv[1] if len(sys.argv) > 1 else "-"
    if path == "-":
        sys.stdout.buffer.write(data)
    else:
        with open(path, "wb") as f:
            f.write(data)
        print(f"{len(data)} {hashlib.sha256(data).hexdigest()}")
