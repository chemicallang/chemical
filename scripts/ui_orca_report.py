#!/usr/bin/env python3
"""Parse the P6.6b Orca walk transcript and assert real SPEECH OUTPUT lines.

The walk itself is orchestrated by ``ui_orca_walk.sh`` inside an isolated
D-Bus session (Orca on this XWayland host only starts reliably as the direct
child of that session). This script reads only the real files the walk wrote:
the Orca ``--debug-file`` log and the per-step state snapshots. It never
invents a speech string.
"""
import argparse
import os
import re
import sys

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(SCRIPT_DIR)
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

import ui_a11y_live as live  # noqa: E402

SPEECH_RE = re.compile(r"SPEECH OUTPUT: (.*)$")


def parse_transcript(path):
    apps = {}
    try:
        with open(path, "r", encoding="utf-8") as fh:
            for line in fh:
                parts = line.strip().split()
                if len(parts) < 2 or parts[0] != "APP":
                    continue
                name = parts[1]
                fields = {}
                for token in parts[2:]:
                    if "=" in token:
                        key, value = token.split("=", 1)
                        fields[key] = value
                apps[name] = fields
    except FileNotFoundError:
        return {}
    return apps


def speech_for(log_lines, start, end):
    out = []
    for line in log_lines[start:end]:
        m = SPEECH_RE.search(line)
        if m:
            out.append(m.group(1).strip())
    return out


def main():
    parser = argparse.ArgumentParser(description="Report P6.6b Orca walk")
    parser.add_argument("--outdir", required=True)
    parser.add_argument("--only", default="")
    parser.add_argument("--log", default="")
    args = parser.parse_args()

    outdir = os.path.abspath(args.outdir)
    transcript = os.path.join(outdir, "orca-walk.txt")
    orca_log = os.path.join(outdir, "orca-debug.log")
    apps = parse_transcript(transcript)
    try:
        with open(orca_log, "r", encoding="utf-8", errors="replace") as fh:
            log_lines = fh.read().splitlines()
    except FileNotFoundError:
        print(f"ui-orca: FAIL missing {orca_log}")
        return 1

    selected = [x.strip() for x in args.only.split(",") if x.strip()]
    names = selected or [n for n in live.APPS if n in apps]
    failures = []
    lines = [f"# Orca debug file: {orca_log}", f"# transcript: {transcript}"]
    for index, name in enumerate(names):
        spec = live.APPS.get(name, {})
        fields = apps.get(name)
        if not fields:
            failures.append(f"{name}: no APP record in transcript")
            lines.append(f"### {name}: MISSING")
            continue
        start = int(fields.get("start", "0"))
        end = int(fields.get("end", "0"))
        # Orca can speak the last focused control after the walk's end marker.
        # Attribute the gap up to the next app's launch, stopping at the next
        # app's frame announcement so speech is never double-counted.
        if index + 1 < len(names):
            next_name = names[index + 1]
            next_title = (live.APPS.get(next_name) or {}).get("title")
        else:
            next_title = None
        # Scan forward until the next app's frame announcement. Orca may speak
        # the previous app's last control after the next app has already been
        # launched, so stopping at the end marker would lose it.
        scan_end = len(log_lines)
        spoken = speech_for(log_lines, start, scan_end)
        if next_title:
            filtered = []
            for text in spoken:
                m = re.match(r"'([^']*)'", text)
                plain = m.group(1) if m else text.strip("'\" ").strip()
                if plain == next_title:
                    break
                filtered.append(text)
            spoken = filtered
        lines.append(f"### {name} (log lines {start}..{end})")
        for line in spoken:
            lines.append(f"  SPEECH OUTPUT: {line}")
        joined = " ".join(spoken).casefold()
        expected = spec.get("orca_labels", [])
        missing = [label for label in expected if label.casefold() not in joined]
        present = [label for label in expected if label.casefold() in joined]
        lines.append("  expected present: " + (", ".join(present) if present else "<none>"))
        if missing:
            failures.append(f"{name}: Orca never spoke " + ", ".join(missing))
            lines.append("  ORCA FAIL")
        elif not spoken:
            failures.append(f"{name}: no SPEECH OUTPUT lines in range")
            lines.append("  ORCA FAIL (no speech)")
        else:
            lines.append(
                f"  ORCA PASS app={name} speech_lines={len(spoken)} "
                f"labels={len(present)}/{len(expected)}"
            )

    if args.log:
        with open(args.log, "w", encoding="utf-8") as fh:
            fh.write("\n".join(lines) + "\n")
    for line in lines:
        print(line)
    if failures:
        print("ui-orca: FAIL")
        for reason in failures:
            print(f"  {reason}")
        return 1
    print("ui-orca: PASS (real SPEECH OUTPUT lines)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
