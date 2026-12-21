#!/usr/bin/env python3
"""Makes the app's own icon fonts, so the iPhone can draw the game's emoji and symbols.

iOS's own fonts (Apple Color Emoji, its symbol fonts, PingFang) cannot be loaded by Godot's font engine, and the
app font has no emoji or symbols, so on iPhone they drew blank: the REACT panel was empty and a friend's reactions
never showed (Friends Hangout, 2026-12-21). The app ships, cut down to the characters its text uses:
  emoji.ttf          Noto Color Emoji (SIL Open Font License 1.1, see OFL.txt): pictographs, in colour
  symbols.ttf        DejaVu Sans (Bitstream Vera licence, see DejaVu-LICENSE.txt): ✓ ✦ ▶ ↶ ⌂ ✎ → ...
  symbols-bold.ttf   DejaVu Sans Bold, the same symbols for bold text
The characters are found in the strings of the .gd files and the translations (locale/*.json). Run again after
adding an emoji or a symbol anywhere; tests/emoji_font fails while the game's text has a character no font has.

  pip install fonttools
  python3 assets/fonts/make_icon_fonts.py
"""
import json, pathlib, re, sys
from fontTools import subset
from fontTools.ttLib import TTFont

HERE = pathlib.Path(__file__).resolve().parent
GAME = HERE.parent.parent
SKIP = ("tests/", "android/", ".godot/", "builds/", "build/", "native/", "ios/")
EMOJI_SRC = "/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf"
SYMBOL_SRC = {"symbols.ttf": "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
              "symbols-bold.ttf": "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"}


def texts() -> list:
    out = []
    for f in sorted(GAME.rglob("*.gd")):
        if f.relative_to(GAME).as_posix().startswith(SKIP):
            continue
        out += re.findall(r'"([^"\n]*)"', f.read_text(encoding="utf-8", errors="ignore"))
    for f in sorted((GAME / "locale").glob("*.json")):
        data = json.loads(f.read_text(encoding="utf-8"))
        out += [str(k) for k in data] + [str(v) for v in data.values()]
    return out


def used() -> tuple:
    """(emoji, symbols): pictographs drawn in colour (from U+1F000, or written with the emoji sign U+FE0F,
    like ❤️), and the plain symbols U+2100-U+2BFF (arrows, ticks, shapes, dingbats)."""
    emoji, symbols = set(), set()
    for s in texts():
        for i, ch in enumerate(s):
            cp = ord(ch)
            colour = cp >= 0x1F000 or (i + 1 < len(s) and s[i + 1] == "\ufe0f")
            if colour:
                emoji.add(cp)
            elif 0x2100 <= cp <= 0x2BFF:
                symbols.add(cp)
    return sorted(emoji), sorted(symbols)


def cut(src: str, out: pathlib.Path, cps: list, extra: list) -> list:
    opts = subset.Options()
    opts.layout_features = ["*"]
    opts.name_IDs = ["*"]
    opts.notdef_outline = True
    opts.hinting = False
    font = TTFont(src)
    sub = subset.Subsetter(opts)
    sub.populate(unicodes=cps + extra)
    sub.subset(font)
    font.save(out)
    have = set(TTFont(out).getBestCmap())
    missing = [chr(c) for c in cps if c not in have]
    print(f"{out.name}: {len(cps)} characters, {out.stat().st_size // 1024} KB: " + " ".join(chr(c) for c in cps)
          + (f"  MISSING {' '.join(missing)}" if missing else ""))
    return missing


def main() -> None:
    emoji, symbols = used()
    missing = cut(EMOJI_SRC, HERE / "emoji.ttf", emoji, [0xFE0F, 0x200D, 0x20])
    for name, src in SYMBOL_SRC.items():
        missing += cut(src, HERE / name, symbols, [0x20])
    if missing:
        sys.exit(1)


if __name__ == "__main__":
    main()
