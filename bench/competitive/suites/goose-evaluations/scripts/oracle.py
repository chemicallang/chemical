#!/usr/bin/env python3
"""Independent Python/stdlib oracle for the A1.20 Goose-evaluations suite.

NOT a Goose/n2/rapidyaml/jaq/yyjson rival and NOT a performance claim.
Implements the suite's exact deterministic output contract for ninja-build-graph,
yaml-tree, jq-core and json-tree so the safe-tier Chemical ports can be parity
checked byte-for-byte (stdout SHA-256).
"""
from __future__ import annotations

import argparse
import json
import sys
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


def ws(b: int) -> bool:
    return b in (32, 10, 13, 9)


def digit(b: int) -> bool:
    return 48 <= b <= 57


def parse_dec_range(data: bytes, start: int, end: int) -> int:
    i = start
    neg = False
    if i < end and data[i] == 45:
        neg = True
        i += 1
    elif i < end and data[i] == 43:
        i += 1
    val = 0
    while i < end and digit(data[i]):
        val = val * 10 + (data[i] - 48)
        i += 1
    return -val if neg else val


# ---------------------------------------------------------------------------
# ninja-build-graph
# ---------------------------------------------------------------------------
def w_ninja(data: bytes) -> str:
    nbytes = len(data)
    target_map: dict[bytes, int] = {}
    names: list[bytes] = []
    offsets = [0]
    dep_list: list[int] = []
    src_inputs = 0
    default_name = b""
    i = 0
    while i < nbytes:
        line_start = i
        while i < nbytes and data[i] != 10:
            i += 1
        line_end = i
        if i < nbytes and data[i] == 10:
            i += 1
        if line_end > line_start and data[line_end - 1] == 13:
            line_end -= 1
        if line_end <= line_start:
            continue
        if data[line_start] in (32, 9):
            continue
        line = data[line_start:line_end]
        if line.startswith(b"rule "):
            continue
        if line.startswith(b"build "):
            toks = line[6:].split()
            if not toks:
                continue
            out_name = toks[0][:-1] if toks[0].endswith(b":") else toks[0]
            for t in toks[2:]:
                if t.startswith(b"src/"):
                    src_inputs += 1
                else:
                    if t in target_map:
                        dep_list.append(target_map[t])
            node_idx = len(names)
            names.append(out_name)
            target_map[out_name] = node_idx
            offsets.append(len(dep_list))
        elif line.startswith(b"default "):
            default_name = line[8:].strip()
    n = len(names)
    indeg = [offsets[i + 1] - offsets[i] for i in range(n)]
    dependents = [[] for _ in range(n)]
    for target in range(n):
        for p in range(offsets[target], offsets[target + 1]):
            dep = dep_list[p]
            if 0 <= dep < n:
                dependents[dep].append(target)
    queue = [i for i in range(n) if indeg[i] == 0]
    head = 0
    order_count = 0
    h = FNV_OFFSET
    while head < len(queue):
        cur = queue[head]
        head += 1
        order_count += 1
        h = fnv_u32(h, cur)
        h = fnv_bytes(h, names[cur])
        h = fnv_byte(h, 0)
        for dnode in dependents[cur]:
            indeg[dnode] -= 1
            if indeg[dnode] == 0:
                queue.append(dnode)
    default_idx = target_map.get(default_name, -1) if default_name else -1
    return (f"ninja nodes={n} edges={len(dep_list)} src_inputs={src_inputs} "
            f"default={default_idx} order={order_count} fnv={hx(h)}\n")


# ---------------------------------------------------------------------------
# yaml-tree
# ---------------------------------------------------------------------------
def w_yaml(data: bytes) -> str:
    nbytes = len(data)
    nodes: list[dict] = []
    last_child: list[int] = []

    def new_node(kind, is_int, kh, vh, vi, depth):
        idx = len(nodes)
        nodes.append({
            "kind": kind, "is_int": is_int, "key_hash": kh, "val_hash": vh,
            "val_int": vi, "first": -1, "next": -1, "count": 0, "depth": depth,
        })
        last_child.append(-1)
        return idx

    def attach(parent, child):
        p = nodes[parent]
        lc = last_child[parent]
        if p["first"] < 0:
            p["first"] = child
        else:
            nodes[lc]["next"] = child
        p["count"] += 1
        last_child[parent] = child

    def force_kind(parent, want):
        p = nodes[parent]
        if p["kind"] == 4:
            p["kind"] = want

    def hash_range(start, end):
        return fnv_bytes(FNV_OFFSET, data[start:end])

    def parse_int_flag(start, end):
        if start >= end:
            return 0
        i = start
        if data[i] == 45:
            i += 1
            if i >= end:
                return 0
        while i < end:
            if not digit(data[i]):
                return 0
            i += 1
        return 1

    root = new_node(4, 0, FNV_OFFSET, FNV_OFFSET, 0, 0)
    stack_indent = [-1]
    stack_node = [root]
    i = 0
    while i < nbytes:
        line_start = i
        while i < nbytes and data[i] != 10:
            i += 1
        line_end = i
        if i < nbytes and data[i] == 10:
            i += 1
        if line_end > line_start and data[line_end - 1] == 13:
            line_end -= 1
        indent = 0
        p = line_start
        while p < line_end and data[p] == 32:
            indent += 1
            p += 1
        if p >= line_end:
            continue
        while len(stack_indent) > 1 and indent <= stack_indent[-1]:
            stack_indent.pop()
            stack_node.pop()
        parent = stack_node[-1]
        pdepth = nodes[parent]["depth"]
        ndepth = pdepth + 1
        if data[p] == 45 and p + 1 < line_end and data[p + 1] == 32:
            force_kind(parent, 2)
            item_start = p + 2
            while item_start < line_end and data[item_start] == 32:
                item_start += 1
            colon = line_end
            cs = item_start
            while cs < line_end:
                if data[cs] == 58:
                    colon = cs
                    break
                cs += 1
            if colon < line_end:
                item_map = new_node(1, 0, FNV_OFFSET, FNV_OFFSET, 0, ndepth)
                attach(parent, item_map)
                key_end = colon
                while key_end > item_start and data[key_end - 1] == 32:
                    key_end -= 1
                kh = hash_range(item_start, key_end)
                vs = colon + 1
                while vs < line_end and data[vs] == 32:
                    vs += 1
                ve = line_end
                while ve > vs and data[ve - 1] == 32:
                    ve -= 1
                if vs >= ve:
                    cont = new_node(4, 0, kh, FNV_OFFSET, 0, ndepth + 1)
                    attach(item_map, cont)
                    stack_indent.append(indent)
                    stack_node.append(cont)
                else:
                    vh = hash_range(vs, ve)
                    isint = parse_int_flag(vs, ve)
                    vi = parse_dec_range(data, vs, ve) if isint else 0
                    sc = new_node(0, isint, kh, vh, vi, ndepth + 1)
                    attach(item_map, sc)
                    stack_indent.append(indent)
                    stack_node.append(item_map)
            else:
                vh = hash_range(item_start, line_end)
                isint = parse_int_flag(item_start, line_end)
                vi = parse_dec_range(data, item_start, line_end) if isint else 0
                item = new_node(3, isint, FNV_OFFSET, vh, vi, ndepth)
                attach(parent, item)
        else:
            force_kind(parent, 1)
            colon = line_end
            cs = p
            while cs < line_end:
                if data[cs] == 58:
                    colon = cs
                    break
                cs += 1
            if colon < line_end:
                key_end = colon
                while key_end > p and data[key_end - 1] == 32:
                    key_end -= 1
                kh = hash_range(p, key_end)
                vs = colon + 1
                while vs < line_end and data[vs] == 32:
                    vs += 1
                ve = line_end
                while ve > vs and data[ve - 1] == 32:
                    ve -= 1
                if vs >= ve:
                    cont = new_node(4, 0, kh, FNV_OFFSET, 0, ndepth)
                    attach(parent, cont)
                    stack_indent.append(indent)
                    stack_node.append(cont)
                else:
                    vh = hash_range(vs, ve)
                    isint = parse_int_flag(vs, ve)
                    vi = parse_dec_range(data, vs, ve) if isint else 0
                    sc = new_node(0, isint, kh, vh, vi, ndepth)
                    attach(parent, sc)

    acc = {"nodes": 0, "maps": 0, "seqs": 0, "scalars": 0, "ints": 0,
           "sum_ints": 0, "max_depth": 0, "h": FNV_OFFSET}

    def walk(idx):
        if idx < 0:
            return
        nd = nodes[idx]
        acc["nodes"] += 1
        if nd["kind"] == 1:
            acc["maps"] += 1
        elif nd["kind"] == 2:
            acc["seqs"] += 1
        elif nd["kind"] in (0, 3):
            acc["scalars"] += 1
        if nd["is_int"] == 1:
            acc["ints"] += 1
            acc["sum_ints"] += nd["val_int"]
        acc["max_depth"] = max(acc["max_depth"], nd["depth"])
        acc["h"] = fnv_byte(acc["h"], nd["kind"])
        acc["h"] = fnv_byte(acc["h"], nd["is_int"])
        acc["h"] = fnv_u64(acc["h"], nd["key_hash"])
        acc["h"] = fnv_u64(acc["h"], nd["val_hash"])
        acc["h"] = fnv_i64(acc["h"], nd["val_int"])
        acc["h"] = fnv_u32(acc["h"], nd["count"])
        child = nd["first"]
        while child >= 0:
            walk(child)
            child = nodes[child]["next"]

    walk(root)
    return (f"yaml nodes={acc['nodes']} maps={acc['maps']} seqs={acc['seqs']} "
            f"scalars={acc['scalars']} ints={acc['ints']} sum_ints={acc['sum_ints']} "
            f"max_depth={acc['max_depth']} fnv={hx(acc['h'])}\n")


# ---------------------------------------------------------------------------
# jq-core
# ---------------------------------------------------------------------------
def w_jq_core(data: bytes) -> str:
    root = json.loads(data.decode("utf-8"))
    items = root.get("items", [])
    total_items = len(items)
    selected = 0
    sum_id = 0
    sum_score = 0
    h = FNV_OFFSET
    for el in items:
        if el.get("active") is True and int(el.get("score", 0)) >= 50:
            selected += 1
            rid = int(el.get("id", 0))
            score = int(el.get("score", 0))
            sum_id += rid
            sum_score += score
            h = fnv_u32(h, rid)
            h = fnv_u32(h, score)
            name = el.get("name", "")
            if isinstance(name, str):
                h = fnv_bytes(h, name.encode("utf-8"))
                h = fnv_byte(h, 0)
    return (f"jq_core items={total_items} selected={selected} sum_id={sum_id} "
            f"sum_score={sum_score} fnv={hx(h)}\n")


# ---------------------------------------------------------------------------
# json-tree
# ---------------------------------------------------------------------------
class RawNumber(str):
    pass


def w_json_tree(data: bytes) -> str:
    root = json.loads(data.decode("utf-8"), parse_int=RawNumber, parse_float=RawNumber)
    acc = {"nodes": 0, "objects": 0, "arrays": 0, "strings": 0, "numbers": 0,
           "bools": 0, "nulls": 0, "max_depth": 0, "sum_int": 0,
           "str_bytes": 0, "h": FNV_OFFSET}

    def parse_i64(token: str) -> int:
        i = 0
        neg = False
        if token.startswith("-"):
            neg = True
            i = 1
        elif token.startswith("+"):
            i = 1
        val = 0
        digits = 0
        while i < len(token) and "0" <= token[i] <= "9":
            val = val * 10 + (ord(token[i]) - 48)
            digits += 1
            i += 1
        if digits == 0:
            return 0
        return -val if neg else val

    def hash_str(s: str, h: int) -> int:
        h = fnv_bytes(h, s.encode("utf-8"))
        return fnv_byte(h, 0)

    def walk(v, depth: int) -> None:
        acc["nodes"] += 1
        acc["max_depth"] = max(acc["max_depth"], depth)
        if v is None:
            acc["nulls"] += 1
            acc["h"] = fnv_byte(acc["h"], 78)
        elif v is True or v is False:
            acc["bools"] += 1
            acc["h"] = fnv_byte(acc["h"], 66)
            acc["h"] = fnv_byte(acc["h"], 1 if v else 0)
        elif isinstance(v, RawNumber):
            acc["numbers"] += 1
            acc["h"] = fnv_byte(acc["h"], 68)
            acc["sum_int"] += parse_i64(str(v))
            acc["h"] = fnv_bytes(acc["h"], str(v).encode("ascii"))
            acc["h"] = fnv_byte(acc["h"], 0)
        elif isinstance(v, str):
            acc["strings"] += 1
            raw = v.encode("utf-8")
            acc["str_bytes"] += len(raw)
            acc["h"] = fnv_byte(acc["h"], 83)
            acc["h"] = fnv_bytes(acc["h"], raw)
            acc["h"] = fnv_byte(acc["h"], 0)
        elif isinstance(v, list):
            acc["arrays"] += 1
            acc["h"] = fnv_byte(acc["h"], 91)
            for item in v:
                walk(item, depth + 1)
            acc["h"] = fnv_byte(acc["h"], 93)
        elif isinstance(v, dict):
            acc["objects"] += 1
            acc["h"] = fnv_byte(acc["h"], 123)
            for k, val in v.items():
                acc["h"] = fnv_byte(acc["h"], 75)
                acc["h"] = hash_str(k, acc["h"])
                walk(val, depth + 1)
            acc["h"] = fnv_byte(acc["h"], 125)

    walk(root, 0)
    return (f"json_tree nodes={acc['nodes']} objects={acc['objects']} "
            f"arrays={acc['arrays']} strings={acc['strings']} numbers={acc['numbers']} "
            f"bools={acc['bools']} nulls={acc['nulls']} max_depth={acc['max_depth']} "
            f"sum_int={acc['sum_int']} str_bytes={acc['str_bytes']} fnv={hx(acc['h'])}\n")


WORKLOADS = {
    "ninja-build-graph": w_ninja,
    "yaml-tree": w_yaml,
    "jq-core": w_jq_core,
    "json-tree": w_json_tree,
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
