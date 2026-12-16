#!/usr/bin/env python3
"""Makes the Chinese fonts the iPhone draws Chinese with (cjk_sc.otf, cjk_tc.otf).

iOS's own Chinese font (PingFang) cannot be loaded by Godot's font engine, so the app ships
Noto Sans CJK SC and TC (SIL Open Font License 1.1) cut down to everyday characters (GB2312
level 1 for Simplified, Big5 level 1 for Traditional, so players' names and typing draw) plus every
character of the Chinese translations. Android builds leave these fonts out (the phone's own is used). Run again after changing locale/zh.json or locale/zh_Hant.json; tests/i18n_check
fails while a Chinese character is missing from these fonts.

  pip install fonttools
  python3 assets/fonts/make_cjk_subset.py /usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc
"""
import json, re, sys, pathlib
from fontTools.ttLib import TTCollection
from fontTools import subset

HERE = pathlib.Path(__file__).resolve().parent
LOCALE = HERE.parent.parent / "locale"
# faces inside NotoSansCJK-Regular.ttc: 0 JP, 1 KR, 2 SC, 3 TC, 4 HK
FACES = {"cjk_sc.otf": (2, "zh.json", "Noto Sans CJK SC"), "cjk_tc.otf": (3, "zh_Hant.json", "Noto Sans CJK TC")}
EXTRA = "，。：；！？（）、「」『』《》〈〉·—…％＋－／～　"   # punctuation a translation may add later

CORE = HERE.parent.parent / "core" / "i18n.gd"

def language_names():
    """The language picker's names ("简体中文", "繁體中文"): shown in every language, so in both fonts."""
    src = CORE.read_text(encoding="utf-8")
    block = src[src.index("const LANGS"):src.index("}", src.index("const LANGS"))]
    return "".join(re.findall(r'": "([^"]*)"', block))

def everyday(codec, highs, lows, last=None):
    out = []
    for hi in highs:
        for lo in lows:
            if last and (hi, lo) > last:
                break
            try:
                out.append(bytes([hi, lo]).decode(codec))
            except UnicodeDecodeError:
                pass
    return "".join(out)

EVERYDAY = {
    # GB2312 level 1: the 3,755 most used Simplified characters
    "zh.json": lambda: everyday("gb2312", range(0xB0, 0xD8), range(0xA1, 0xFF)),
    # Big5 level 1: the 5,401 most used Traditional characters
    "zh_Hant.json": lambda: everyday("big5", range(0xA4, 0xC7), list(range(0x40, 0x7F)) + list(range(0xA1, 0xFF)), (0xC6, 0x7E)),
}

def chars_of(name):
    words = json.load(open(LOCALE / name, encoding="utf-8"))
    english = set("".join(words.keys()))   # symbols the English text shows too (✓, ✎) keep their usual font
    text = "".join(words.values())
    return sorted({c for c in text + EXTRA + language_names() + EVERYDAY[name]() if ord(c) >= 0x2000 and c not in english})

def main(ttc):
    coll = TTCollection(ttc)
    for out, (index, locale, family) in FACES.items():
        font = coll.fonts[index]
        assert font["name"].getDebugName(1) == family, font["name"].getDebugName(1)
        opts = subset.Options()
        opts.layout_features = ["*"]
        opts.name_IDs = ["*"]
        opts.notdef_outline = True
        sub = subset.Subsetter(opts)
        sub.populate(unicodes=[ord(c) for c in chars_of(locale)])
        sub.subset(font)
        font.save(HERE / out)
        coll = TTCollection(ttc)   # subsetting changes the shared tables: read the collection again
        print(out, family, len(chars_of(locale)), "characters", (HERE / out).stat().st_size, "bytes")

if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc")
