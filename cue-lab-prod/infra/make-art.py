#!/usr/bin/env python3
"""Build the app's artwork from the source images in infra/art-src/ (ChatGPT
artwork owned by the app's author):
  menu-room.png   -> dist/art/menu.jpg            main menu background
  cue-*.png       -> dist/art/cue-{oak,carbon,diamond}.jpg   Cue Shop cards
  app-icon.png    -> dist/logo.png (header/menu logo), Android icon, web icons
Everything is resized and compressed for phones, and mirrored into
cue-lab-local. Run after changing any source image."""
import pathlib, shutil
from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parent.parent
LOCAL = ROOT.parent / 'cue-lab-local'
SRC = ROOT / 'infra' / 'art-src'


def save(img, rel, **opts):
    for base in (ROOT, LOCAL):
        p = base / rel
        if base == LOCAL and not (LOCAL / rel.split('/')[0]).exists():
            continue
        p.parent.mkdir(parents=True, exist_ok=True)
        img.save(p, **opts)


menu = Image.open(SRC / 'menu-room.png').convert('RGB')
menu.thumbnail((1600, 1600), Image.LANCZOS)
save(menu, 'dist/art/menu.jpg', quality=80, optimize=True, progressive=True)

for cue in ('oak', 'carbon', 'diamond'):
    im = Image.open(SRC / f'cue-{cue}.png').convert('RGB').resize((560, 560), Image.LANCZOS)
    save(im, f'dist/art/cue-{cue}.jpg', quality=82, optimize=True, progressive=True)

icon = Image.open(SRC / 'app-icon.png').convert('RGB')
# The icon's own green, sampled from its corners, fills the adaptive-icon margin.
w, h = icon.size
px = [icon.getpixel((x, y)) for x, y in ((4, 4), (w - 5, 4), (4, h - 5), (w - 5, h - 5))]
green = tuple(sum(c[i] for c in px) // 4 for i in range(3))
save(icon.resize((256, 256), Image.LANCZOS), 'dist/logo.png', optimize=True)
# Android adaptive icon: art inset on its own green so launcher masks never cut it.
save(icon.resize((432, 432), Image.LANCZOS), 'android/res/drawable-nodpi/icon_art.png', optimize=True)
hexgreen = '#FF%02X%02X%02X' % green
for base in (ROOT, LOCAL):
    d = base / 'android/res/drawable'
    if not d.exists():
        continue
    (d / 'icon.xml').write_text('<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">'
                                '<background android:drawable="@drawable/icon_bg"/><foreground android:drawable="@drawable/icon_fg"/></adaptive-icon>')
    (d / 'icon_bg.xml').write_text(f'<shape xmlns:android="http://schemas.android.com/apk/res/android"><solid android:color="{hexgreen}"/></shape>')
    (d / 'icon_fg.xml').write_text('<inset xmlns:android="http://schemas.android.com/apk/res/android" android:drawable="@drawable/icon_art" android:inset="13%"/>')
# Web: PWA icons, Apple touch icon, site logo (favicon is made by build-web.py).
web = ROOT / 'infra' / 'web-icons'
for name, size in (('icon-192.png', 192), ('icon-512.png', 512), ('apple-touch-icon.png', 180)):
    icon.resize((size, size), Image.LANCZOS).save(web / name, optimize=True)
mask = Image.new('RGB', (512, 512), green); mask.paste(icon.resize((410, 410), Image.LANCZOS), (51, 51)); mask.save(web / 'icon-maskable-512.png', optimize=True)
icon.resize((256, 256), Image.LANCZOS).save(ROOT / 'infra' / 'site' / 'logo.png', optimize=True)
print('art built; icon green', hexgreen)
