#!/usr/bin/env python3
"""Recolour dist/style.css to the Forest & Brass theme: every blue becomes the
matching forest green (same lightness, so contrast is unchanged) and bright
golds/yellows become brass. Reds, whites, creams and greys are untouched.
Cloth swatches keep their real colours (they are set inline in index.html).
Idempotent: running it again changes nothing."""
import colorsys, re, sys, pathlib
ROOT = pathlib.Path(__file__).resolve().parent.parent
def conv(m):
    h = m.group(1); n = len(h)
    if n in (3, 4): h = ''.join(c * 2 for c in h)
    r, g, b = (int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)); a = h[6:8]
    hue, l, s = colorsys.rgb_to_hls(r, g, b); deg = hue * 360
    if 190 <= deg <= 250 and s > .08:            # blues -> forest green
        deg, s = 158, s * .72
    elif 34 <= deg <= 54 and s > .5 and .35 < l < .85:   # gold/yellow -> brass (result s <= .49, so re-runs skip it)
        deg, s = 41, min(s, .62) * .78
    else:
        return m.group(0)
    r, g, b = colorsys.hls_to_rgb(deg / 360, l, s)
    return '#%02x%02x%02x%s' % (round(r * 255), round(g * 255), round(b * 255), a)
for base in (ROOT, ROOT.parent / 'cue-lab-local'):
    p = base / 'dist' / 'style.css'
    s = p.read_text(); out = re.sub(r'#([0-9a-fA-F]{8}|[0-9a-fA-F]{6}|[0-9a-fA-F]{4}|[0-9a-fA-F]{3})\b', conv, s)
    p.write_text(out); print(p, 'recoloured' if out != s else 'unchanged')
