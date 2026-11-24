#!/usr/bin/env python3
"""Generate every Cue Lab logo from one design (108x108 canvas):
dist/logo.svg (with DMX mark), dist/logo-mark.svg, the Android adaptive icon
(android/res/drawable/icon.xml) and the website copy, then mirror into
cue-lab-local. Afterwards run `node infra/make-icons.mjs` for the web PNGs.

Bold version: saturated blue, crisp ball rims, strong highlights, thick cue."""
import pathlib, shutil

ROOT = pathlib.Path(__file__).resolve().parent.parent
LOCAL = ROOT.parent / 'cue-lab-local'

BG = [(0, '#4a86ff'), (.6, '#2459f5'), (1, '#1a48dc')]  # vivid, no dark fade (matches flat modern launcher icons)
R = 17
BALLS = [  # cx, cy, colour, highlight
    (54, 32, '#ec1c12', '#ff8a7f'),
    (35.5, 65, '#0b0d12', '#7c818c'),
    (72.5, 65, '#ffc300', '#fff4b0'),
]
# Cue from tip (left) to butt (right), as stroked segments.
CUE_A, CUE_B = (11, 97.5), (99, 81.5)
SEGMENTS = [  # from, to (fractions along the cue), colour, width
    (0, .035, '#2f7fd9', 3.6), (.035, .08, '#fbf8ef', 3.8),
    (.08, .6, '#f3c983', 4.4), (.6, .66, '#121212', 5.2), (.66, 1, '#6a3414', 6.4),
]
EIGHT = 'M0 -6.4c-5 0 -5 5.6 0 5.6c5 0 5 -5.6 0 -5.6 M0 -0.8c-5.6 0 -5.6 6.2 0 6.2c5.6 0 5.6 -6.2 0 -6.2'
NINE = 'M0 -6.6c-6 0 -6 7 0 7c3 0 3.4 -2 3.4 -3.6c0 -2.2 -1.2 -3.4 -3.4 -3.4 M3.4 -3.2c0 5 -1.6 8.6 -5.4 8.6'
DMX = 'M48.8,101.7v2.6h1c1.6,0 1.6,-2.6 0,-2.6z M52.4,104.3v-2.6l1.6,1.6l1.6,-1.6v2.6 M57.2,101.7l2.1,2.6 M59.3,101.7l-2.1,2.6'


def pt(f):
    return (CUE_A[0] + (CUE_B[0] - CUE_A[0]) * f, CUE_A[1] + (CUE_B[1] - CUE_A[1]) * f)


def circle_path(cx, cy, r):
    return f'M{cx - r:g},{cy:g}a{r:g},{r:g} 0,1 0,{2 * r:g},0a{r:g},{r:g} 0,1 0,{-2 * r:g},0'


def svg(mark):
    s = ['<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 108 108"><defs>',
         '<radialGradient id="lbg" cx=".5" cy=".28" r=".9">' + ''.join(f'<stop offset="{o}" stop-color="{c}"/>' for o, c in BG) + '</radialGradient>',
         '</defs><rect width="108" height="108" rx="22" fill="url(#lbg)"/>',
         '<rect x="1.2" y="1.2" width="105.6" height="105.6" rx="21" fill="none" stroke="#ffffff40" stroke-width="2.4"/>']
    a, b = pt(0), pt(1)
    s.append(f'<path d="M{a[0]:.2f} {a[1]:.2f}L{b[0]:.2f} {b[1]:.2f}" stroke="#021440" stroke-width="8.2" stroke-linecap="round" opacity=".55"/>')
    for f0, f1, c, w in SEGMENTS:
        p, q = pt(f0), pt(f1)
        s.append(f'<path d="M{p[0]:.2f} {p[1]:.2f}L{q[0]:.2f} {q[1]:.2f}" stroke="{c}" stroke-width="{w}"/>')
    for cx, cy, col, hi in BALLS:
        s.append(f'<circle cx="{cx}" cy="{cy + 2.2}" r="{R}" fill="#00113a" opacity=".55"/>')
        s.append(f'<circle cx="{cx}" cy="{cy}" r="{R}" fill="{col}" stroke="#ffffff" stroke-opacity=".9" stroke-width="1.6"/>')
    for (cx, cy, _, _), path in ((BALLS[1], EIGHT), (BALLS[2], NINE)):
        s.append(f'<circle cx="{cx}" cy="{cy}" r="8.4" fill="#ffffff"/>')
        s.append(f'<path transform="translate({cx} {cy}) scale(1.13)" d="{path}" fill="none" stroke="#0b0d12" stroke-width="2.2" stroke-linecap="round"/>')
    for cx, cy, _, hi in BALLS:
        s.append(f'<circle cx="{cx - 6}" cy="{cy - 6.5}" r="4.4" fill="{hi}" opacity=".85"/>')
        s.append(f'<circle cx="{cx - 7}" cy="{cy - 7.5}" r="1.9" fill="#ffffff"/>')
    if mark:
        s.append(f'<path d="{DMX}" fill="none" stroke="#ffd36b" stroke-width=".9" stroke-linejoin="round" stroke-linecap="round"/>')
    s.append('</svg>')
    return ''.join(s)


def vector():
    v = ['<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108">',
         '<group android:pivotX="54" android:pivotY="54" android:scaleX="0.64" android:scaleY="0.64" android:translateY="1">']
    a, b = pt(0), pt(1)
    v.append(f'<path android:strokeColor="#8C021440" android:strokeWidth="8.2" android:strokeLineCap="round" android:pathData="M{a[0]:.2f},{a[1]:.2f}L{b[0]:.2f},{b[1]:.2f}"/>')
    for f0, f1, c, w in SEGMENTS:
        p, q = pt(f0), pt(f1)
        v.append(f'<path android:strokeColor="{c}" android:strokeWidth="{w}" android:pathData="M{p[0]:.2f},{p[1]:.2f}L{q[0]:.2f},{q[1]:.2f}"/>')
    for cx, cy, col, _ in BALLS:
        v.append(f'<path android:fillColor="#8C00113A" android:pathData="{circle_path(cx, cy + 2.2, R)}"/>')
        v.append(f'<path android:fillColor="{col}" android:strokeColor="#E6FFFFFF" android:strokeWidth="1.6" android:pathData="{circle_path(cx, cy, R)}"/>')
    for (cx, cy, _, _), path in ((BALLS[1], EIGHT), (BALLS[2], NINE)):
        v.append(f'<path android:fillColor="#FFFFFF" android:pathData="{circle_path(cx, cy, 8.4)}"/>')
        v.append(f'<group android:translateX="{cx}" android:translateY="{cy}" android:scaleX="1.13" android:scaleY="1.13"><path android:strokeColor="#0b0d12" android:strokeWidth="2.2" android:strokeLineCap="round" android:fillColor="#00000000" android:pathData="{path}"/></group>')
    for cx, cy, _, hi in BALLS:
        v.append(f'<path android:fillColor="{hi}" android:fillAlpha="0.85" android:pathData="{circle_path(cx - 6, cy - 6.5, 4.4)}"/>')
        v.append(f'<path android:fillColor="#FFFFFF" android:pathData="{circle_path(cx - 7, cy - 7.5, 1.9)}"/>')
    v.append('</group></vector>')
    return ''.join(v)


def background():
    return ('<vector xmlns:android="http://schemas.android.com/apk/res/android" xmlns:aapt="http://schemas.android.com/aapt" android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108">'
            '<path android:pathData="M0,0h108v108h-108z"><aapt:attr name="android:fillColor"><gradient android:type="radial" android:centerX="54" android:centerY="30" android:gradientRadius="96">'
            + ''.join(f'<item android:offset="{o}" android:color="#FF{c[1:]}"/>' for o, c in BG) + '</gradient></aapt:attr></path></vector>')


# Adaptive icon: the launcher fills its own shape with the background, so the
# icon is full-bleed and vivid instead of a shrunken picture on a pale tile.
ADAPTIVE = ('<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">'
            '<background android:drawable="@drawable/icon_bg"/><foreground android:drawable="@drawable/icon_fg"/></adaptive-icon>')


outputs = {
    'dist/logo.svg': svg(True),
    'dist/logo-mark.svg': svg(False),
    'android/res/drawable/icon.xml': ADAPTIVE,
    'android/res/drawable/icon_fg.xml': vector(),
    'android/res/drawable/icon_bg.xml': background(),
}
for rel, text in outputs.items():
    (ROOT / rel).write_text(text)
    if (LOCAL / rel).parent.exists():
        (LOCAL / rel).write_text(text)
shutil.copyfile(ROOT / 'dist/logo-mark.svg', ROOT / 'infra/site/logo.svg')
print('wrote', ', '.join(outputs), '+ infra/site/logo.svg + cue-lab-local copies')
