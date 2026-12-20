#!/usr/bin/env python3
"""Regenerate docs/faceoff-coverage.md from RECORDED in core/faceoff.gd.

Run from cue-lab-godot:  python3 docs/faceoff_coverage.py
tests/audit_unit_checks.gd checks the result against the code, so a stale file fails CI.
"""
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = (ROOT / "core/faceoff.gd").read_text()
OUT = ROOT / "docs/faceoff-coverage.md"

CHARS = re.search(r'const CHARS := \[(.*?)\]', SRC).group(1)
CHARS = re.findall(r'"(\w+)"', CHARS)
NAMES = {c: re.search(r'"%s": \{"name": "(\w+)"' % c, SRC).group(1) for c in CHARS}
block = SRC[SRC.index("const RECORDED := {"):]
block = block[:block.index("\n}\n")]
OUTFITS = ["pool", "snooker"]
REC = {}
for outfit in OUTFITS:
    part = block[block.index('"%s": {' % outfit):]
    part = part[:part.index("}")]
    REC[outfit] = dict(re.findall(r'"(\w+:\w+)": "([\w-]+)"', part))


def shown(a, b, outfit):
    rec = REC[outfit]
    if a + ":" + b in rec:
        return "video `%s`" % rec[a + ":" + b]
    if b + ":" + a in rec:
        return "video `%s`, badges swapped" % rec[b + ":" + a]
    return "portraits"


def recording(a, b, outfit):
    rec = REC[outfit]
    for l, r in ((a, b), (b, a)):
        if l + ":" + r in rec:
            return "`%s-%s.ogv` (%s left)" % (rec[l + ":" + r], outfit, NAMES[l])
    return "**none** (portraits)"


pairs = [(a, b) for i, a in enumerate(CHARS) for b in CHARS[i + 1:]]
lines = [
    "# Face-off coverage (generated from core/faceoff.gd RECORDED by docs/faceoff_coverage.py)",
    "",
    "Seven characters give %d unordered pairs and %d ordered pairings (player on the left, opponent on the right), "
    "in two outfits (pool, snooker). Pool and snooker are separate recordings. Videos live in "
    "`assets/faceoff/videos/` (kept out of git; store builds for Play and iPhone download each clip once from the Cue Lab site, local and test Android builds bundle them)." % (len(pairs), 2 * len(pairs)),
    "",
    "Rules in the app:",
    "",
    "- **video**: the pair was recorded in this order; it plays as recorded.",
    "- **video, badges swapped**: recorded the other way round. It plays as recorded (never mirrored, so handshakes "
    "and cue grips stay right-handed) and each name badge sits under its own actor, so the player's badge is on the right.",
    "- **portraits**: no recording yet. The two characters' own portraits slide in (the opponent's portrait is drawn facing the player).",
    "- **same character** (only possible online, when both friends picked the same one): portraits.",
    "- **video missing or not downloaded** (iPhone first time, failed download): portraits of the exact two characters; "
    "the download is retried next time. Never another actor's video.",
    "",
    "`fo2-` clips are the December 2026 recordings (cue in the right hand walking in, moved to the left hand, right-hand "
    "handshake, no backpacks). `fo-` clips are the first recordings, kept where no `fo2-` clip exists yet.",
    "",
    "## Unordered pairs",
    "",
    "| Pair | Pool | Snooker |",
    "|---|---|---|",
]
for a, b in pairs:
    lines.append("| %s – %s | %s | %s |" % (NAMES[a], NAMES[b], recording(a, b, "pool"), recording(a, b, "snooker")))
lines.append("")
for outfit in OUTFITS:
    done = [p for p in pairs if shown(p[0], p[1], outfit) != "portraits"]
    v2 = [p for p in done if "`fo2-" in shown(p[0], p[1], outfit)]
    missing = [p for p in pairs if p not in done]
    lines.append("%s: %d of %d pairs recorded (%d of them fo2); none yet: %s." % (
        outfit.capitalize(), len(done), len(pairs), len(v2),
        ", ".join("%s–%s" % (NAMES[a], NAMES[b]) for a, b in missing) or "–"))
    lines.append("")
lines += [
    "## Ordered pairings (player left, opponent right)",
    "",
    "| Player | Opponent | Pool | Snooker |",
    "|---|---|---|---|",
]
for a in CHARS:
    for b in CHARS:
        if a != b:
            lines.append("| %s | %s | %s | %s |" % (NAMES[a], NAMES[b], shown(a, b, "pool"), shown(a, b, "snooker")))
lines += [
    "",
    "Still to record (Google Vids, outside this repo): every pair without an `fo2-` clip, in each outfit, and Leo's two "
    "trophy ceremonies. Add each new clip as one `RECORDED` entry in its outfit, in the order it was recorded "
    "(`fo2-<left>-<right>`), then run `python3 docs/faceoff_coverage.py`.",
    "",
]
OUT.write_text("\n".join(lines))
print("wrote", OUT)
