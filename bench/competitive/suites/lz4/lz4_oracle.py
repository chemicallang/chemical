#!/usr/bin/env python3
"""Pure-Python LZ4 block/frame reference codec for format parity checks only.

Used to validate that the Chemical benchmark emits/accepts standard LZ4 block
and frame streams. This is a correctness oracle, never a timing rival.
"""
from __future__ import annotations

PRIME1 = 2654435761
PRIME2 = 2246822519
PRIME3 = 3266489917
PRIME4 = 668265263
PRIME5 = 374761393
MASK32 = 0xFFFFFFFF


def _rotl32(x: int, r: int) -> int:
    return ((x << r) | (x >> (32 - r))) & MASK32


def _read32le(data: bytes, p: int) -> int:
    return int.from_bytes(data[p:p + 4], "little")


def xxh32(data: bytes, seed: int = 0) -> int:
    n = len(data)
    p = 0
    if n >= 16:
        v1 = (seed + PRIME1 + PRIME2) & MASK32
        v2 = (seed + PRIME2) & MASK32
        v3 = seed & MASK32
        v4 = (seed - PRIME1) & MASK32

        def rnd(acc: int, lane: int) -> int:
            acc = (acc + lane * PRIME2) & MASK32
            acc = _rotl32(acc, 13)
            return (acc * PRIME1) & MASK32

        while p + 16 <= n:
            v1 = rnd(v1, _read32le(data, p))
            v2 = rnd(v2, _read32le(data, p + 4))
            v3 = rnd(v3, _read32le(data, p + 8))
            v4 = rnd(v4, _read32le(data, p + 12))
            p += 16
        h = (_rotl32(v1, 1) + _rotl32(v2, 7) + _rotl32(v3, 12) + _rotl32(v4, 18)) & MASK32
    else:
        h = (seed + PRIME5) & MASK32
    h = (h + n) & MASK32
    while p + 4 <= n:
        h = (h + _read32le(data, p) * PRIME3) & MASK32
        h = (_rotl32(h, 17) * PRIME4) & MASK32
        p += 4
    while p < n:
        h = (h + data[p] * PRIME5) & MASK32
        h = (_rotl32(h, 11) * PRIME1) & MASK32
        p += 1
    h ^= h >> 15
    h = (h * PRIME2) & MASK32
    h ^= h >> 13
    h = (h * PRIME3) & MASK32
    h ^= h >> 16
    return h & MASK32


def _emit_len(out: bytearray, rem: int) -> None:
    while rem >= 255:
        out.append(255)
        rem -= 255
    out.append(rem)


def lz4_block_encode(src: bytes) -> bytes:
    n = len(src)
    out = bytearray()
    if n == 0:
        out.append(0)
        return bytes(out)
    head: dict[bytes, int] = {}
    anchor = 0
    pos = 0
    limit = n - 5
    while pos + 12 <= n:
        key = src[pos:pos + 4]
        ref = head.get(key)
        head[key] = pos
        if ref is not None:
            offset = pos - ref
            if 0 < offset <= 65535:
                mlen = 4
                while pos + mlen < limit and src[ref + mlen] == src[pos + mlen]:
                    mlen += 1
                lit_len = pos - anchor
                mc = mlen - 4
                token = ((min(lit_len, 15) << 4) | min(mc, 15)) & 0xFF
                out.append(token)
                if lit_len >= 15:
                    _emit_len(out, lit_len - 15)
                out.extend(src[anchor:pos])
                out.append(offset & 0xFF)
                out.append((offset >> 8) & 0xFF)
                if mc >= 15:
                    _emit_len(out, mc - 15)
                pos += mlen
                anchor = pos
                continue
        pos += 1
    lit_len = n - anchor
    out.append((min(lit_len, 15) << 4) & 0xFF)
    if lit_len >= 15:
        _emit_len(out, lit_len - 15)
    out.extend(src[anchor:n])
    return bytes(out)


class Lz4FormatError(ValueError):
    pass


def lz4_block_decode(src: bytes, max_out: int) -> bytes:
    out = bytearray()
    ip = 0
    n = len(src)
    while ip < n:
        token = src[ip]
        ip += 1
        lit = token >> 4
        if lit == 15:
            while True:
                if ip >= n:
                    raise Lz4FormatError("truncated literal length")
                b = src[ip]
                ip += 1
                lit += b
                if b != 255:
                    break
        if len(out) + lit > max_out:
            raise Lz4FormatError("literal output exceeds max_out")
        if ip + lit > n:
            raise Lz4FormatError("truncated literals")
        out.extend(src[ip:ip + lit])
        ip += lit
        if ip >= n:
            break
        if ip + 2 > n:
            raise Lz4FormatError("truncated offset")
        offset = src[ip] | (src[ip + 1] << 8)
        ip += 2
        if offset == 0 or offset > len(out):
            raise Lz4FormatError("invalid match offset")
        ml = token & 15
        if ml == 15:
            while True:
                if ip >= n:
                    raise Lz4FormatError("truncated match length")
                b = src[ip]
                ip += 1
                ml += b
                if b != 255:
                    break
        ml += 4
        if len(out) + ml > max_out:
            raise Lz4FormatError("match output exceeds max_out")
        start = len(out) - offset
        for j in range(ml):
            out.append(out[start + j])
    return bytes(out)


def lz4_frame_encode(raw: bytes) -> bytes:
    out = bytearray(b"\x04\x22\x4d\x18")
    flg = 0x68  # version 01, block-independent, content size present
    bd = 0x40   # 64 KiB max block
    desc = bytes([flg, bd]) + len(raw).to_bytes(8, "little")
    out.append(flg)
    out.append(bd)
    out.extend(len(raw).to_bytes(8, "little"))
    out.append((xxh32(desc) >> 8) & 0xFF)
    pos = 0
    while pos < len(raw):
        chunk = raw[pos:pos + 65536]
        comp = lz4_block_encode(chunk)
        if len(comp) >= len(chunk):
            out.extend((0x80000000 | len(chunk)).to_bytes(4, "little"))
            out.extend(chunk)
        else:
            out.extend(len(comp).to_bytes(4, "little"))
            out.extend(comp)
        pos += len(chunk)
    out.extend(b"\x00\x00\x00\x00")
    return bytes(out)


def lz4_frame_decode(src: bytes) -> bytes:
    if len(src) < 7 or src[:4] != b"\x04\x22\x4d\x18":
        raise Lz4FormatError("bad magic or truncated header")
    ip = 4
    flg = src[ip]
    ip += 1
    bd = src[ip]
    ip += 1
    if ((flg >> 6) & 3) != 1 or (flg & 0x02) or not (flg & 0x20):
        raise Lz4FormatError("unsupported FLG")
    if flg & (0x10 | 0x04 | 0x01):
        raise Lz4FormatError("unsupported optional frame flags")
    if bd & 0x8F:
        raise Lz4FormatError("reserved BD bits set")
    code = (bd >> 4) & 7
    max_block = {4: 65536, 5: 262144, 6: 1048576, 7: 4194304}.get(code)
    if max_block is None:
        raise Lz4FormatError("invalid block max size")
    desc = bytearray([flg, bd])
    content_size = None
    if flg & 0x08:
        if ip + 8 > len(src):
            raise Lz4FormatError("truncated content size")
        desc.extend(src[ip:ip + 8])
        content_size = int.from_bytes(src[ip:ip + 8], "little")
        ip += 8
    if ip >= len(src):
        raise Lz4FormatError("truncated header checksum")
    expected_hc = (xxh32(bytes(desc)) >> 8) & 0xFF
    if src[ip] != expected_hc:
        raise Lz4FormatError("header checksum mismatch")
    ip += 1
    out = bytearray()
    while True:
        if ip + 4 > len(src):
            raise Lz4FormatError("truncated block header")
        bsize = int.from_bytes(src[ip:ip + 4], "little")
        ip += 4
        if bsize == 0:
            break
        uncompressed = bool(bsize & 0x80000000)
        blen = bsize & 0x7FFFFFFF
        if blen > max_block or ip + blen > len(src):
            raise Lz4FormatError("invalid block length")
        payload = src[ip:ip + blen]
        ip += blen
        if uncompressed:
            if len(payload) > max_block:
                raise Lz4FormatError("uncompressed block too large")
            out.extend(payload)
        else:
            out.extend(lz4_block_decode(payload, max_block))
    if content_size is not None and len(out) != content_size:
        raise Lz4FormatError("content size mismatch")
    return bytes(out)
