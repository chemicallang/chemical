#!/usr/bin/env python3
"""Independent Python/stdlib oracle for the A1.20 Goose 16-workload suite.

NOT a Goose/Rust/C++ rival and NOT a performance claim.  Each function here
implements the suite's exact deterministic output contract over a fixture so
the safe-tier Chemical ports can be checked byte-for-byte (stdout SHA-256).
"""
from __future__ import annotations

import argparse
import re
import struct
import sys
from collections import OrderedDict
from pathlib import Path

FNV_OFFSET = 1469598103934665603
FNV_PRIME = 1099511628211
MASK32 = 0xFFFFFFFF
MASK64 = 0xFFFFFFFFFFFFFFFF


def fnv_byte(h: int, b: int) -> int:
    return ((h ^ (b & 0xFF)) * FNV_PRIME) & MASK64


def fnv_bytes(h: int, data: bytes) -> int:
    for b in data:
        h = fnv_byte(h, b)
    return h


def fnv_u32(h: int, v: int) -> int:
    v &= MASK32
    for i in range(4):
        h = fnv_byte(h, (v >> (8 * i)) & 0xFF)
    return h


def fnv_u64(h: int, v: int) -> int:
    v &= MASK64
    for i in range(8):
        h = fnv_byte(h, (v >> (8 * i)) & 0xFF)
    return h


def fnv_i64(h: int, v: int) -> int:
    return fnv_u64(h, v & MASK64)


def hx(v: int) -> str:
    return f"{v & MASK64:016x}"


def signed32(v: int) -> int:
    v &= MASK32
    return v - (1 << 32) if v >= (1 << 31) else v


def parse_dec_range(data: bytes, start: int, end: int) -> int:
    i = start
    neg = False
    if i < end and data[i] == 45:
        neg = True
        i += 1
    elif i < end and data[i] == 43:
        i += 1
    val = 0
    while i < end and 48 <= data[i] <= 57:
        val = val * 10 + (data[i] - 48)
        i += 1
    return -val if neg else val


def ws(b: int) -> bool:
    return b in (32, 10, 13, 9)


def digit(b: int) -> bool:
    return 48 <= b <= 57


def alpha_lower(b: int) -> bool:
    return 97 <= b <= 122


# ---------------------------------------------------------------------------
# 16 Goose workloads
# ---------------------------------------------------------------------------
def w_sum(data: bytes) -> str:
    nbytes = len(data)
    i = 0
    reported = 0
    count = 0
    total = 0
    xorv = 0
    minv = 0
    maxv = 0
    first = True
    saw_header = False
    while i < nbytes:
        while i < nbytes and ws(data[i]):
            i += 1
        if i >= nbytes:
            break
        start = i
        if data[i] in (45, 43):
            i += 1
        while i < nbytes and digit(data[i]):
            i += 1
        v = parse_dec_range(data, start, i)
        if not saw_header:
            reported = v
            saw_header = True
        else:
            count += 1
            total += v
            xorv ^= (v & MASK64)
            if first:
                minv = maxv = v
                first = False
            else:
                minv = min(minv, v)
                maxv = max(maxv, v)
    h = fnv_bytes(FNV_OFFSET, data)
    return (f"sum count={count} reported={reported} sum={total} min={minv} "
            f"max={maxv} xor={hx(xorv)} fnv={hx(h)}\n")


def w_push(data: bytes) -> str:
    nbytes = len(data)
    i = 0
    saw_header = False
    values = []
    while i < nbytes:
        while i < nbytes and ws(data[i]):
            i += 1
        if i >= nbytes:
            break
        start = i
        if data[i] in (45, 43):
            i += 1
        while i < nbytes and digit(data[i]):
            i += 1
        v = parse_dec_range(data, start, i)
        if not saw_header:
            saw_header = True
        else:
            values.append(v)
    total = 0
    weighted = 0
    h = FNV_OFFSET
    for j, v in enumerate(values):
        total += v
        weighted += j * v
        h = fnv_i64(h, v)
    return (f"push count={len(values)} sum={total} weighted={weighted} fnv={hx(h)}\n")


def w_strlist(data: bytes) -> str:
    nbytes = len(data)
    items = []
    i = 0
    while i < nbytes:
        start = i
        while i < nbytes and data[i] != 10:
            i += 1
        end = i
        if end > start and data[end - 1] == 13:
            end -= 1
        if end > start:
            items.append(data[start:end])
        if i < nbytes and data[i] == 10:
            i += 1
    chars = 0
    longest = 0
    h = FNV_OFFSET
    for item in items:
        sz = len(item)
        chars += sz
        longest = max(longest, sz)
        h = fnv_bytes(h, item)
        h = fnv_byte(h, 0)
    return f"strlist count={len(items)} chars={chars} longest={longest} fnv={hx(h)}\n"


def w_records(data: bytes) -> str:
    n = struct.unpack_from("<I", data, 0)[0]
    recs = []
    p = 4
    for _ in range(n):
        if p + 32 > len(data):
            break
        recs.append(struct.unpack_from("<IiiiIIII", data, p))
        p += 32
    sum_id = 0
    sum_x = sum_y = sum_z = 0
    xor_payload = 0
    h = FNV_OFFSET
    for (rid, x, y, z, kind, flags, payload, seq) in recs:
        sum_id += rid
        sum_x += x
        sum_y += y
        sum_z += z
        xor_payload ^= payload
        for v in (rid, x & MASK32, y & MASK32, z & MASK32, kind, flags, payload, seq):
            h = fnv_u32(h, v)
    return (f"records count={len(recs)} sum_id={sum_id} sum_x={sum_x} sum_y={sum_y} "
            f"sum_z={sum_z} xor_payload={hx(xor_payload)} fnv={hx(h)}\n")


def w_tree(data: bytes) -> str:
    nbytes = len(data)
    i = 0
    saw_header = False
    nodes = []  # [value, left, right, depth]
    max_depth = 0
    while i < nbytes:
        while i < nbytes and ws(data[i]):
            i += 1
        if i >= nbytes:
            break
        start = i
        if data[i] in (45, 43):
            i += 1
        while i < nbytes and digit(data[i]):
            i += 1
        val = parse_dec_range(data, start, i)
        if not saw_header:
            saw_header = True
            continue
        if not nodes:
            nodes.append([val, -1, -1, 1])
            max_depth = 1
            continue
        cur = 0
        while True:
            node = nodes[cur]
            if val <= node[0]:
                if node[1] < 0:
                    ni = len(nodes)
                    node[1] = ni
                    d = node[3] + 1
                    nodes.append([val, -1, -1, d])
                    max_depth = max(max_depth, d)
                    break
                cur = node[1]
            else:
                if node[2] < 0:
                    ni = len(nodes)
                    node[2] = ni
                    d = node[3] + 1
                    nodes.append([val, -1, -1, d])
                    max_depth = max(max_depth, d)
                    break
                cur = node[2]
    stack = []
    cur = 0 if nodes else -1
    total = 0
    count = 0
    h = FNV_OFFSET
    while cur >= 0 or stack:
        while cur >= 0:
            stack.append(cur)
            cur = nodes[cur][1]
        if stack:
            idx = stack.pop()
            nd = nodes[idx]
            total += nd[0]
            count += 1
            h = fnv_i64(h, nd[0])
            cur = nd[2]
        else:
            break
    return f"tree count={count} sum={total} max_depth={max_depth} fnv={hx(h)}\n"


def w_interp(data: bytes) -> str:
    nops = struct.unpack_from("<I", data, 0)[0]
    mem = [0] * 8
    stack = []
    max_stack = 0
    p = 4
    for _ in range(nops):
        if p + 5 > len(data):
            break
        op = data[p]
        imm = struct.unpack_from("<i", data, p + 1)[0]
        p += 5
        if op == 1:
            stack.append(imm)
        elif op == 2:
            b = stack.pop()
            a = stack.pop()
            stack.append(a + b)
        elif op == 3:
            b = stack.pop()
            a = stack.pop()
            stack.append(a - b)
        elif op == 4:
            b = stack.pop()
            a = stack.pop()
            stack.append(a * b)
        elif op == 5:
            stack.append(mem[imm])
        elif op == 6:
            mem[imm] = stack.pop()
        elif op == 7:
            stack.append(stack[-1])
        else:
            break
        max_stack = max(max_stack, len(stack))
    parts = ["interp", f"ops={nops}", f"max_stack={max_stack}"]
    h = FNV_OFFSET
    for mi, mv in enumerate(mem):
        parts.append(f"m{mi}={mv}")
        h = fnv_i64(h, mv)
    parts.append(f"fnv={hx(h)}")
    return " ".join(parts) + "\n"


def w_graph(data: bytes) -> str:
    n, m = struct.unpack_from("<II", data, 0)
    deg = [0] * n
    edge_sum = 0
    for e in range(m):
        base = 8 + e * 12
        u, v, w = struct.unpack_from("<III", data, base)
        if u < n:
            deg[u] += 1
        edge_sum += w
    offsets = [0] * (n + 1)
    acc = 0
    for k in range(n + 1):
        offsets[k] = acc
        if k < n:
            acc += deg[k]
    cursor = offsets[:n]
    adj = [0] * m
    for e in range(m):
        base = 8 + e * 12
        u, v, _ = struct.unpack_from("<III", data, base)
        if u < n:
            pos = cursor[u]
            if pos < m:
                adj[pos] = v
                cursor[u] = pos + 1
    dist = [-1] * n
    queue = []
    if n > 0:
        dist[0] = 0
        queue.append(0)
    head = 0
    visited = 0
    dist_sum = 0
    max_dist = 0
    h = FNV_OFFSET
    while head < len(queue):
        u = queue[head]
        head += 1
        visited += 1
        du = dist[u]
        dist_sum += du
        max_dist = max(max_dist, du)
        h = fnv_u32(h, u)
        for p in range(offsets[u], offsets[u + 1]):
            v = adj[p]
            if v < n and dist[v] < 0:
                dist[v] = du + 1
                queue.append(v)
    return (f"graph n={n} m={m} visited={visited} dist_sum={dist_sum} "
            f"max_dist={max_dist} edge_sum={edge_sum} fnv={hx(h)}\n")


def w_words(data: bytes) -> str:
    counts = {}
    total_words = 0
    total_chars = 0
    for m in re.finditer(rb"[a-z]+", data):
        word = m.group(0)
        total_words += 1
        total_chars += len(word)
        counts[word] = counts.get(word, 0) + 1
    sum_counts = sum(counts.values())
    h = FNV_OFFSET
    for k, v in counts.items():
        h = fnv_bytes(h, k)
        h = fnv_byte(h, 0)
        h = fnv_i64(h, v)
    return (f"words total={total_words} unique={len(counts)} sum_counts={sum_counts} "
            f"chars={total_chars} fnv={hx(h)}\n")


def w_particles(data: bytes) -> str:
    n = struct.unpack_from("<I", data, 0)[0]
    parts = []
    for i in range(n):
        p = 4 + i * 16
        x, y, vx, vy = struct.unpack_from("<IIII", data, p)
        parts.append([x & 4095, y & 4095, vx & 63, vy & 63])
    steps = 40
    for _ in range(steps):
        for p in parts:
            x, y, vx, vy = p
            ax = (((y * 7) >> 12) + ((x * 3) >> 12) + 1) & 7
            ay = (((x * 5) >> 12) + ((y * 11) >> 12) + 1) & 7
            vx = (vx + ax) & 63
            vy = (vy + ay) & 63
            x = (x + (vx >> 2) + 1) & 4095
            y = (y + (vy >> 2) + 1) & 4095
            p[:] = [x, y, vx, vy]
    sum_x = 0
    sum_y = 0
    h = FNV_OFFSET
    for x, y, vx, vy in parts:
        sum_x += x
        sum_y += y
        h = fnv_u32(h, x)
        h = fnv_u32(h, y)
        h = fnv_u32(h, vx)
        h = fnv_u32(h, vy)
    return (f"particles count={len(parts)} steps={steps} sum_x={sum_x} sum_y={sum_y} "
            f"fnv={hx(h)}\n")


def w_sexp(data: bytes) -> str:
    nbytes = len(data)
    nodes = []  # [kind, val, first, next, count]
    pos = [0]

    def skip_ws() -> None:
        while pos[0] < nbytes and ws(data[pos[0]]):
            pos[0] += 1

    def parse_node() -> int:
        skip_ws()
        if pos[0] >= nbytes:
            return -1
        if data[pos[0]] == 40:
            pos[0] += 1
            myidx = len(nodes)
            nodes.append([2, 0, -1, -1, 0])
            first = -1
            last = -1
            cnt = 0
            while True:
                skip_ws()
                if pos[0] >= nbytes:
                    break
                if data[pos[0]] == 41:
                    pos[0] += 1
                    break
                child = parse_node()
                if child < 0:
                    break
                if first < 0:
                    first = child
                else:
                    nodes[last][3] = child
                last = child
                cnt += 1
            nodes[myidx][2] = first
            nodes[myidx][4] = cnt
            return myidx
        start = pos[0]
        while (pos[0] < nbytes and not ws(data[pos[0]])
               and data[pos[0]] not in (40, 41)):
            pos[0] += 1
        end = pos[0]
        if start >= end:
            return -1
        idx = len(nodes)
        if digit(data[start]) or data[start] == 45:
            v = parse_dec_range(data, start, end)
            nodes.append([0, v, -1, -1, 0])
        else:
            hh = fnv_bytes(FNV_OFFSET, data[start:end])
            nodes.append([1, hh, -1, -1, 0])
        return idx

    root = parse_node()
    acc = {"nodes": 0, "ints": 0, "syms": 0, "lists": 0, "sum": 0, "h": FNV_OFFSET}

    def walk(idx: int) -> None:
        if idx < 0:
            return
        kind, val, first, nxt, count = nodes[idx]
        acc["nodes"] += 1
        if kind == 0:
            acc["ints"] += 1
            acc["sum"] += val
        elif kind == 1:
            acc["syms"] += 1
        else:
            acc["lists"] += 1
        acc["h"] = fnv_byte(acc["h"], kind)
        acc["h"] = fnv_i64(acc["h"], val)
        acc["h"] = fnv_u32(acc["h"], count)
        child = first
        while child >= 0:
            walk(child)
            child = nodes[child][3]

    walk(root)
    return (f"sexp nodes={acc['nodes']} ints={acc['ints']} syms={acc['syms']} "
            f"lists={acc['lists']} sum={acc['sum']} fnv={hx(acc['h'])}\n")


def w_lru(data: bytes) -> str:
    capacity, nitems = struct.unpack_from("<II", data, 0)
    od: OrderedDict[int, None] = OrderedDict()
    hits = misses = evictions = 0
    for i in range(nitems):
        key = struct.unpack_from("<I", data, 8 + i * 4)[0]
        if key in od:
            hits += 1
            od.move_to_end(key, last=False)
        else:
            misses += 1
            if len(od) < capacity:
                od[key] = None
                od.move_to_end(key, last=False)
            else:
                evictions += 1
                od.popitem(last=True)
                od[key] = None
                od.move_to_end(key, last=False)
    sum_keys = 0
    h = FNV_OFFSET
    for k in od.keys():
        sum_keys += k
        h = fnv_u32(h, k)
    return (f"lru capacity={capacity} items={nitems} hits={hits} misses={misses} "
            f"evictions={evictions} cached={len(od)} sum_keys={sum_keys} fnv={hx(h)}\n")


def w_scene(data: bytes) -> str:
    n = struct.unpack_from("<I", data, 0)[0]
    world = []
    roots = 0
    for i in range(n):
        p = 4 + i * 32
        parent, tag, a, b, c, d, tx, ty = struct.unpack_from("<iIiiiiii", data, p)
        local = (a, b, c, d, tx, ty)
        if parent < 0:
            world.append(local)
            roots += 1
        else:
            pa, pb, pc, pd, ptx, pty = world[parent]

            def fmul(x: int, y: int) -> int:
                return (x * y) >> 12

            wa = fmul(pa, a) + fmul(pb, c)
            wb = fmul(pa, b) + fmul(pb, d)
            wc = fmul(pc, a) + fmul(pd, c)
            wd = fmul(pc, b) + fmul(pd, d)
            wtx = fmul(pa, tx) + fmul(pb, ty) + ptx
            wty = fmul(pc, tx) + fmul(pd, ty) + pty
            world.append((wa, wb, wc, wd, wtx, wty))
    sum_tx = sum_ty = 0
    max_tx = max_ty = 0
    h = FNV_OFFSET
    for (a, b, c, d, tx, ty) in world:
        sum_tx += tx
        sum_ty += ty
        max_tx = max(max_tx, tx)
        max_ty = max(max_ty, ty)
        for v in (a, b, c, d, tx, ty):
            h = fnv_i64(h, v)
    return (f"scene nodes={len(world)} roots={roots} sum_tx={sum_tx} sum_ty={sum_ty} "
            f"max_tx={max_tx} max_ty={max_ty} fnv={hx(h)}\n")


def w_calc(data: bytes) -> str:
    count = 0
    total = 0
    minv = 0
    maxv = 0
    first = True
    h = FNV_OFFSET
    i = 0
    nbytes = len(data)
    while i < nbytes:
        while i < nbytes and data[i] in (10, 13):
            i += 1
        if i >= nbytes:
            break
        line_start = i
        while i < nbytes and data[i] != 10:
            i += 1
        line_end = i
        if i < nbytes and data[i] == 10:
            i += 1
        p = [line_start]

        def skip() -> None:
            while p[0] < line_end and data[p[0]] in (32, 9, 13):
                p[0] += 1

        def parse_expr() -> int:
            left = parse_term()
            while True:
                skip()
                if p[0] >= line_end:
                    break
                op = data[p[0]]
                if op == 43:
                    p[0] += 1
                    left = left + parse_term()
                elif op == 45:
                    p[0] += 1
                    left = left - parse_term()
                else:
                    break
            return left

        def parse_term() -> int:
            left = parse_unary()
            while True:
                skip()
                if p[0] >= line_end:
                    break
                if data[p[0]] == 42:
                    p[0] += 1
                    left = left * parse_unary()
                else:
                    break
            return left

        def parse_unary() -> int:
            skip()
            if p[0] < line_end and data[p[0]] == 45:
                p[0] += 1
                return -parse_unary()
            if p[0] < line_end and data[p[0]] == 40:
                p[0] += 1
                v = parse_expr()
                skip()
                if p[0] < line_end and data[p[0]] == 41:
                    p[0] += 1
                return v
            start = p[0]
            while p[0] < line_end and digit(data[p[0]]):
                p[0] += 1
            return parse_dec_range(data, start, p[0])

        skip()
        if p[0] >= line_end:
            continue
        v = parse_expr()
        count += 1
        total += v
        if first:
            minv = maxv = v
            first = False
        else:
            minv = min(minv, v)
            maxv = max(maxv, v)
        h = fnv_i64(h, v)
    return f"calc exprs={count} sum={total} min={minv} max={maxv} fnv={hx(h)}\n"


def w_bintrees(data: bytes) -> str:
    ntasks = struct.unpack_from("<I", data, 0)[0]
    trees = 0
    nodes_built = 0
    check_sum = 0
    h = FNV_OFFSET

    def build_check(depth: int) -> int:
        # check_tree sum for a complete tree whose node value is remaining depth
        if depth == 0:
            return 0
        return depth + 2 * build_check(depth - 1)

    for t in range(ntasks):
        p = 4 + t * 8
        depth, repeats = struct.unpack_from("<II", data, p)
        per_tree_nodes = (1 << (depth + 1)) - 1
        chk = build_check(depth)
        for _ in range(repeats):
            trees += 1
            nodes_built += per_tree_nodes
            check_sum += chk
            h = fnv_i64(h, chk)
    return (f"bintrees trees={trees} nodes={nodes_built} sum={check_sum} "
            f"fnv={hx(h)}\n")


def w_respond(data: bytes) -> str:
    n = struct.unpack_from("<I", data, 0)[0]
    total_bytes = 0
    body_bytes = 0
    valid = 0
    dh = FNV_OFFSET
    for i in range(n):
        p = 4 + i * 16
        rid, path_code, raw_len, flags = struct.unpack_from("<IIII", data, p)
        body_len = raw_len & 63
        resp = (f"HTTP/1.1 200 OK\r\nContent-Length: {body_len}\r\n"
                f"X-Id: {rid}\r\nX-Path: /api/v1/{path_code}\r\n"
                f"X-Flags: {flags}\r\n\r\n").encode("ascii")
        body = bytes((((((j * 31) + rid + path_code) & 63) + 32) for j in range(body_len)))
        resp = resp + body
        total_bytes += len(resp)
        body_bytes += body_len
        dh = fnv_bytes(dh, resp)
        hdr_end = resp.find(b"\r\n\r\n")
        if hdr_end >= 0:
            actual_body = len(resp) - (hdr_end + 4)
            if actual_body == body_len:
                valid += 1
    return (f"respond responses={n} total_bytes={total_bytes} body_bytes={body_bytes} "
            f"valid={valid} fnv={hx(dh)}\n")


def w_blur(data: bytes) -> str:
    width, height = struct.unpack_from("<II", data, 0)
    npix = width * height
    pix = data[8:8 + npix]
    radius = 3
    ksize = 7

    def clamp(v: int, limit: int) -> int:
        if v < 0:
            return 0
        if v >= limit:
            return limit - 1
        return v

    tmp = bytearray(npix)
    for y in range(height):
        for x in range(width):
            s = 0
            for k in range(-radius, radius + 1):
                sx = clamp(x + k, width)
                s += pix[y * width + sx]
            tmp[y * width + x] = s // ksize
    total = 0
    minv = 256
    maxv = -1
    h = FNV_OFFSET
    for y in range(height):
        for x in range(width):
            s = 0
            for k in range(-radius, radius + 1):
                sy = clamp(y + k, height)
                s += tmp[sy * width + x]
            outb = s // ksize
            total += outb
            minv = min(minv, outb)
            maxv = max(maxv, outb)
            h = fnv_byte(h, outb)
    return (f"blur width={width} height={height} radius={radius} sum={total} "
            f"min={minv} max={maxv} fnv={hx(h)}\n")


WORKLOADS = {
    "sum": w_sum,
    "push": w_push,
    "strlist": w_strlist,
    "records": w_records,
    "tree": w_tree,
    "interp": w_interp,
    "graph": w_graph,
    "words": w_words,
    "particles": w_particles,
    "sexp": w_sexp,
    "lru": w_lru,
    "scene": w_scene,
    "calc": w_calc,
    "bintrees": w_bintrees,
    "respond": w_respond,
    "blur": w_blur,
}


def render(workload: str, fixture: Path | bytes) -> str:
    data = fixture if isinstance(fixture, bytes) else Path(fixture).read_bytes()
    return WORKLOADS[workload](data)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--workload", required=True, choices=sorted(WORKLOADS))
    ap.add_argument("--fixture", required=True)
    args = ap.parse_args()
    sys.stdout.write(render(args.workload, Path(args.fixture)))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
