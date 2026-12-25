#!/usr/bin/env python3
"""Generate equivalent explicit-lifetime vs inferred-origin Chemical sources.

The two variants have the same function count, bodies, callers and runtime
operations. The explicit variant uses lifetime binders and where-clauses; the
inferred variant drops binders and includes a handful of @from cases. A trailing
comment pads the shorter file so the ASCII byte size matches closely.
"""
from __future__ import annotations

import argparse
from pathlib import Path

MOD = """module origin_inference_micro
source "src"
import std
import core
"""


def gen_functions(count: int, inferred: bool) -> tuple[str, list[str]]:
    out: list[str] = []
    calls: list[str] = []
    for i in range(count):
        kind = i % 10
        name = f"op_{i:04d}"
        if kind in (0, 1, 2, 3, 4, 5, 6):
            # direct reference return; only the first case uses @from.
            uses_from = (i == 0)
            if inferred:
                if uses_from:
                    out.append(f"@from(x)\nfunc {name}(x : &int, y : &int) : &int {{ return x }}\n")
                else:
                    out.append(f"func {name}(x : &int, y : &int) : &int {{ return x }}\n")
            elif uses_from:
                out.append(f"func <'a, 'b> {name}(x : &'a int, y : &'b int) : &'a int where 'a : 'b {{ return x }}\n")
            else:
                out.append(f"func <'a, 'b> {name}(x : &'a int, y : &'a int) : &'a int where 'a : 'b {{ return x }}\n")
            calls.append(f"    acc = acc + *{name}(&a, &b)\n")
        elif kind in (7, 8):
            # borrow-view/slice return.
            uses_from = (i == 7)
            if inferred:
                if uses_from:
                    out.append(f"@from(x)\nfunc {name}(x : &[int], y : &[int]) : &[int] {{ return x }}\n")
                else:
                    out.append(f"func {name}(x : &[int], y : &[int]) : &[int] {{ return x }}\n")
            elif uses_from:
                out.append(f"func <'a, 'b> {name}(x : &'a [int], y : &'b [int]) : &'a [int] where 'a : 'b {{ return x }}\n")
            else:
                out.append(f"func <'a, 'b> {name}(x : &'a [int], y : &'a [int]) : &'a [int] where 'a : 'b {{ return x }}\n")
            calls.append(f"    var s_{i:04d} = {name}(v.as_span(), w.as_span())\n    acc = acc + s_{i:04d}[0]\n")
        else:
            # aggregate wrapper return.
            uses_from = (i == 9)
            if inferred:
                if uses_from:
                    out.append(f"@from(x)\nfunc {name}(x : &int, y : &int) : std::Option<&int> {{ return std::Option.Some(x) }}\n")
                else:
                    out.append(f"func {name}(x : &int, y : &int) : std::Option<&int> {{ return std::Option.Some(x) }}\n")
            elif uses_from:
                out.append(f"func <'a, 'b> {name}(x : &'a int, y : &'b int) : std::Option<&'a int> where 'a : 'b {{ return std::Option.Some(x) }}\n")
            else:
                out.append(f"func <'a, 'b> {name}(x : &'a int, y : &'a int) : std::Option<&'a int> where 'a : 'b {{ return std::Option.Some(x) }}\n")
            calls.append(
                f"    var o_{i:04d} = {name}(&a, &b)\n"
                f"    if(o_{i:04d} is std::Option.Some) {{\n"
                f"        var Some(r_{i:04d}) = o_{i:04d} else unsafe {{ unreachable }}\n"
                f"        acc = acc + *r_{i:04d}\n"
                f"    }} else {{ acc = acc + 1 }}\n"
            )
    main = [
        "using std::Option;\n",
        "using std::vector;\n\n",
        "public func main() : int {\n",
        "    var a = 2\n",
        "    var b = 3\n",
        "    var acc = 0\n",
        "    var v = vector<int>()\n",
        "    v.push(5)\n",
        "    var w = vector<int>()\n",
        "    w.push(7)\n",
        *calls,
        "    println(`checksum ${acc}`)\n",
        "    return 0\n",
        "}\n",
    ]
    return "".join(out) + "".join(main), calls


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--count", type=int, default=300)
    ap.add_argument("--out", default=str(Path(__file__).resolve().parent))
    args = ap.parse_args()
    root = Path(args.out)
    texts = {}
    for arm, inferred in (("explicit", False), ("inferred", True)):
        text, _ = gen_functions(args.count, inferred)
        texts[arm] = text
    # Pad the shorter source with a comment so total ASCII bytes match.
    a, b = "explicit", "inferred"
    if len(texts[a]) < len(texts[b]):
        a, b = b, a
    diff = len(texts[a]) - len(texts[b])
    if diff > 0:
        texts[b] += "// size-padding " + ("x" * max(0, diff - 20)) + "\n"
    for arm in ("explicit", "inferred"):
        d = root / f"chemical-{arm}" / "src"
        d.mkdir(parents=True, exist_ok=True)
        (root / f"chemical-{arm}" / "chemical.mod").write_text(MOD)
        (d / "main.ch").write_text(texts[arm])
        print(f"{arm}: {len(texts[arm])} bytes")
    print(f"functions: {args.count}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
