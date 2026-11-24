#!/usr/bin/env python3
"""Generate every Cue Lab logo from one design (108x108 canvas):
dist/logo.svg (with DMX mark), dist/logo-mark.svg, the Android adaptive icon
(android/res/drawable/icon*.xml) and the website copy, then mirror into
cue-lab-local. Afterwards run `node infra/make-icons.mjs` for the web PNGs.

Design: a friendly player facing us (flat avatar style, red cap worn
backwards, white shirt) with a slim cue case slung across his back, and an
8-ball, a 9-ball and a red in front, on a royal-blue field. Every shape is a
plain path so the SVG and the Android vector are drawn from the same list."""
import math, pathlib, shutil

ROOT = pathlib.Path(__file__).resolve().parent.parent
LOCAL = ROOT.parent / 'cue-lab-local'
BG = [(0, '#4b8bff'), (.55, '#2356f2'), (1, '#1640c8')]   # vivid royal blue
DMX = 'M48.8,101.7v2.6h1c1.6,0 1.6,-2.6 0,-2.6z M52.4,104.3v-2.6l1.6,1.6l1.6,-1.6v2.6 M57.2,101.7l2.1,2.6 M59.3,101.7l-2.1,2.6'
def capsule(a, b, w):
    (x1, y1), (x2, y2) = a, b
    dx, dy = x2 - x1, y2 - y1; L = math.hypot(dx, dy); ux, uy = dx / L, dy / L; nx, ny = -uy * w / 2, ux * w / 2; r = w / 2
    return (f'M{x1+nx:.2f},{y1+ny:.2f}L{x2+nx:.2f},{y2+ny:.2f}'
            f'A{r:.2f},{r:.2f} 0 0 0 {x2-nx:.2f},{y2-ny:.2f}L{x1-nx:.2f},{y1-ny:.2f}A{r:.2f},{r:.2f} 0 0 0 {x1+nx:.2f},{y1+ny:.2f}Z')
def band(a, b, w):
    (x1, y1), (x2, y2) = a, b
    dx, dy = x2 - x1, y2 - y1; L = math.hypot(dx, dy); nx, ny = -dy / L * w / 2, dx / L * w / 2
    return f'M{x1+nx:.2f},{y1+ny:.2f}L{x2+nx:.2f},{y2+ny:.2f}L{x2-nx:.2f},{y2-ny:.2f}L{x1-nx:.2f},{y1-ny:.2f}Z'
def ell(cx, cy, rx, ry):
    return f'M{cx-rx:g},{cy:g}a{rx:g},{ry:g} 0,1 0,{2*rx:g},0a{rx:g},{ry:g} 0,1 0,{-2*rx:g},0'
def lerp(a, b, t): return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)
SKIN, SKIN_D, HAIR, CAP, CAP_D, SHIRT, SHIRT_D = '#c68a5c', '#a8714a', '#1b1410', '#e0262c', '#9e1218', '#f5f5f1', '#d9dde4'
A, B = (26, 108), (83, 19)          # cue case: bottom-left (behind body) to top-right over the shoulder
def layers():
    L = []  # (path, fill, alpha)
    L.append((capsule(A, B, 10.5), '#16181d', 1))                                   # slim black cue case
    L.append((capsule(lerp(A, B, .03), lerp(A, B, .95), 3.2), '#3b414c', 1))         # sheen
    L.append((capsule(lerp(A, B, .93), B, 11), '#c9a24e', 1))                        # small brass cap
    L.append((band(lerp(A, B, .78), lerp(A, B, .80), 11.2), '#c9a24e', 1))           # brass ring
    L.append((band(lerp(A, B, .70), lerp(A, B, .715), 11.2), '#c9a24e', 1))
    L.append(('M14 112C16 88 33 76 54 76S92 88 94 112Z', SHIRT, 1))                  # shirt
    L.append(('M14 112C16 92 26 82 38 78C30 88 27 100 27 112Z', SHIRT_D, 1))         # shirt shade
    L.append(('M45 70h18v10c-4 5-14 5-18 0z', SKIN, 1))                              # neck
    L.append(('M45 77c5 4 13 4 18 0l1 3c-6 5-14 5-20 0z', SKIN_D, 1))
    L.append(('M41 78L54 88L48 95L38 81Z', '#ffffff', 1))                            # collar
    L.append(('M67 78L54 88L60 95L70 81Z', '#ffffff', 1))
    L.append(('M41 78L54 88L48 95L38 81Z M67 78L54 88L60 95L70 81Z', '#c3c9d3', .35))
    L.append((band((70, 80), (36, 112), 6.5), '#2a1a10', 1))                         # strap across the chest
    L.append((band((70, 80), (36, 112), 2), '#4b2f1c', 1))
    L.append(('M46.5 95.5h8v8h-8z', '#d9b25a', 1)); L.append(('M48.5 97.5h4v4h-4z', '#2a1a10', 1))   # buckle
    L.append((ell(36.5, 52, 3.6, 5.2), SKIN, 1)); L.append((ell(71.5, 52, 3.6, 5.2), SKIN, 1))      # ears
    L.append((ell(54, 50, 17.5, 21), SKIN, 1))                                       # head
    L.append(('M37 50c1 9 6 17 17 18c-9-3-13-10-14-18z', SKIN_D, .45))
    L.append(('M36.6 46c0-4 1-7 2-9l2 9z M71.4 46c0-4-1-7-2-9l-2 9z', HAIR, 1))      # hair at the temples
    L.append(('M35.5 43c0-14 8.5-22 18.5-22s18.5 8 18.5 22c-5-3-11.5-4.5-18.5-4.5S40.5 40 35.5 43Z', CAP, 1))  # cap worn backwards
    L.append(('M35.5 43c0-14 8.5-22 18.5-22c-7 3-11 11-11 19.5C40 41 37.5 42 35.5 43Z', CAP_D, .5))
    L.append(('M47 39.3c0-5 3-8 7-8s7 3 7 8c-2.2-.6-4.5-.9-7-.9s-4.8.3-7 .9Z', '#5e0b10', 1))       # strap opening on the forehead
    L.append(('M48.5 38.8c.5-3 2.6-5 5.5-5s5 2 5.5 5c-1.8-.3-3.6-.4-5.5-.4s-3.7.1-5.5.4Z', HAIR, 1))
    L.append((ell(54, 21.6, 2, 1.4), CAP_D, 1))                                     # button
    L.append(('M44 47.5q3.5-2.2 7 0 M57 47.5q3.5-2.2 7 0', None, 1))                # brows (stroke)
    L.append((ell(47.5, 52, 2.1, 2.5), '#2a1d18', 1)); L.append((ell(60.5, 52, 2.1, 2.5), '#2a1d18', 1))
    L.append((ell(48.2, 51.2, .7, .7), '#ffffff', 1)); L.append((ell(61.2, 51.2, .7, .7), '#ffffff', 1))
    L.append(('M47.5 60.5c3.8 4 9.2 4 13 0', None, 1))                             # smile (stroke)
    return L

EIGHT = 'M0 -6.4c-5 0 -5 5.6 0 5.6c5 0 5 -5.6 0 -5.6 M0 -0.8c-5.6 0 -5.6 6.2 0 6.2c5.6 0 5.6 -6.2 0 -6.2'
NINE = 'M0 -6.6c-6 0 -6 7 0 7c3 0 3.4 -2 3.4 -3.6c0 -2.2 -1.2 -3.4 -3.4 -3.4 M3.4 -3.2c0 5 -1.6 8.6 -5.4 8.6'
def balls():
    out = []  # (path, fill, alpha, stroke, transform)
    def ball(cx, cy, r, col, stripe=False, num=None):
        out.append((ell(cx + .8, cy + 1.6, r, r), '#04165e', .45, None, None))
        out.append((ell(cx, cy, r, r), '#ffffff' if stripe else col, 1, None, None))
        if stripe:
            out.append((f'M{cx-r*.83:.2f},{cy-r*.56:.2f}L{cx+r*.83:.2f},{cy-r*.56:.2f}A{r:.2f},{r:.2f} 0 0 1 {cx+r*.83:.2f},{cy+r*.56:.2f}L{cx-r*.83:.2f},{cy+r*.56:.2f}A{r:.2f},{r:.2f} 0 0 1 {cx-r*.83:.2f},{cy-r*.56:.2f}Z', col, 1, None, None))
        if num:
            out.append((ell(cx, cy, r * .46, r * .46), '#ffffff', 1, None, None))
            out.append((num, None, 1, '#111318', (cx, cy, r / 15)))
        out.append((ell(cx - r * .56, cy - r * .6, r * .17, r * .11), '#ffffff', .85, None, None))
    ball(24, 86, 9.5, '#0d0f14', num=EIGHT)
    ball(84, 86, 9.5, '#f2b705', stripe=True, num=NINE)
    ball(73, 97, 7.5, '#e0262c')
    return out


def items():
    """Every shape in drawing order: (path, fill, alpha, stroke, width, transform)."""
    out = [(d, f, a, '#2a1d18' if f is None else None, 1.8, None) for d, f, a in layers()]
    out += [(d, f, a, st, 2.3 if st else None, tr) for d, f, a, st, tr in balls()]
    return out


def hexa(c, a):
    return f'#{int(round(a * 255)):02X}{c[1:]}'


def svg(mark):
    s = ['<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 108 108"><defs>',
         '<radialGradient id="lbg" cx=".35" cy=".28" r=".95">' + ''.join(f'<stop offset="{o}" stop-color="{c}"/>' for o, c in BG) + '</radialGradient>',
         '<clipPath id="lclip"><rect width="108" height="108" rx="22"/></clipPath></defs><g clip-path="url(#lclip)">',
         '<rect width="108" height="108" fill="url(#lbg)"/>']
    for d, f, a, st, w, tr in items():
        t = f' transform="translate({tr[0]:g} {tr[1]:g}) scale({tr[2]:.3f})"' if tr else ''
        if st:
            s.append(f'<path{t} d="{d}" fill="none" stroke="{st}" stroke-width="{w}" stroke-linecap="round"/>')
        else:
            s.append(f'<path{t} d="{d}" fill="{f}"' + (f' fill-opacity="{a}"' if a != 1 else '') + '/>')
    s.append('</g><rect x="1.2" y="1.2" width="105.6" height="105.6" rx="21" fill="none" stroke="#ffffff" stroke-opacity=".22" stroke-width="2.4"/>')
    if mark:
        s.append(f'<path d="{DMX}" fill="none" stroke="#ffd36b" stroke-width=".9" stroke-linejoin="round" stroke-linecap="round"/>')
    s.append('</svg>')
    return ''.join(s)


def foreground():
    v = ['<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108">',
         '<group android:pivotX="54" android:pivotY="54" android:scaleX="0.66" android:scaleY="0.66" android:translateY="6">']
    for d, f, a, st, w, tr in items():
        p = (f'<path android:strokeColor="{st}" android:strokeWidth="{w}" android:strokeLineCap="round" android:pathData="{d}"/>' if st
             else f'<path android:fillColor="{hexa(f, a)}" android:pathData="{d}"/>')
        v.append(f'<group android:translateX="{tr[0]:g}" android:translateY="{tr[1]:g}" android:scaleX="{tr[2]:.3f}" android:scaleY="{tr[2]:.3f}">{p}</group>' if tr else p)
    v.append('</group></vector>')
    return ''.join(v)


def background():
    items_ = ''.join(f'<item android:offset="{o}" android:color="#FF{c[1:]}"/>' for o, c in BG)
    return ('<vector xmlns:android="http://schemas.android.com/apk/res/android" xmlns:aapt="http://schemas.android.com/aapt" android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108">'
            f'<path android:pathData="M0,0h108v108h-108z"><aapt:attr name="android:fillColor"><gradient android:type="radial" android:centerX="38" android:centerY="30" android:gradientRadius="100">{items_}</gradient></aapt:attr></path></vector>')


ADAPTIVE = ('<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">'
            '<background android:drawable="@drawable/icon_bg"/><foreground android:drawable="@drawable/icon_fg"/></adaptive-icon>')

outputs = {
    'dist/logo.svg': svg(True),
    'dist/logo-mark.svg': svg(False),
    'android/res/drawable/icon.xml': ADAPTIVE,
    'android/res/drawable/icon_fg.xml': foreground(),
    'android/res/drawable/icon_bg.xml': background(),
}
for rel, text in outputs.items():
    (ROOT / rel).write_text(text)
    if (LOCAL / rel).parent.exists():
        (LOCAL / rel).write_text(text)
shutil.copyfile(ROOT / 'dist/logo-mark.svg', ROOT / 'infra/site/logo.svg')
print('wrote', ', '.join(outputs), '+ infra/site/logo.svg + cue-lab-local copies')
