#!/usr/bin/env python3
"""Build the web version of Cue Lab into infra/build/web/.

Site pages come from infra/site/; the game itself is the Play Store build
(cue-lab-prod/dist) copied to /play/ and made installable from the browser
(Add to Home Screen). Nothing here contains secrets."""
import json, shutil, pathlib, re
INFRA = pathlib.Path(__file__).resolve().parent
DIST = INFRA.parent / 'dist'
OUT = INFRA / 'build' / 'web'
shutil.rmtree(OUT, ignore_errors=True)
shutil.copytree(INFRA / 'site', OUT)
play = OUT / 'play'
shutil.copytree(DIST, play, ignore=shutil.ignore_patterns('*.map', '.DS_Store'))
for icon in (INFRA / 'web-icons').glob('*.png'):
    shutil.copy(icon, play / icon.name)
# Browser tab icon for every page (multi-size .ico made from the app icon).
from PIL import Image
Image.open(INFRA / 'web-icons' / 'icon-192.png').convert('RGBA').save(OUT / 'favicon.ico', sizes=[(16, 16), (32, 32), (48, 48)])
(play / 'manifest.webmanifest').write_text(json.dumps({
    'name': 'Cue Lab', 'short_name': 'Cue Lab', 'start_url': '/play/', 'scope': '/play/',
    'display': 'fullscreen', 'orientation': 'landscape', 'background_color': '#0c1520', 'theme_color': '#0c1520',
    'icons': [{'src': 'icon-192.png', 'sizes': '192x192', 'type': 'image/png'},
              {'src': 'icon-512.png', 'sizes': '512x512', 'type': 'image/png'},
              {'src': 'icon-maskable-512.png', 'sizes': '512x512', 'type': 'image/png', 'purpose': 'maskable'}]}, indent=1))
html = (play / 'index.html').read_text()
head = ('<link rel="icon" href="/favicon.ico" sizes="any"><link rel="manifest" href="manifest.webmanifest"><link rel="apple-touch-icon" href="apple-touch-icon.png">'
        '<meta name="apple-mobile-web-app-capable" content="yes"><meta name="mobile-web-app-capable" content="yes">'
        '<meta name="apple-mobile-web-app-status-bar-style" content="black-translucent"><meta name="apple-mobile-web-app-title" content="Cue Lab">'
        '<meta name="theme-color" content="#0c1520">')
html = html.replace('</head>', head + '</head>', 1)
html = re.sub(r'<meta name="viewport" content="([^"]*)"', lambda m: m.group(0) if 'viewport-fit' in m.group(1) else f'<meta name="viewport" content="{m.group(1)}, viewport-fit=cover"', html, count=1)
html = html.replace('<body>', '<body><div id="rotateHint" aria-live="polite"><b>Turn your phone sideways</b><span>Cue Lab plays in landscape.</span></div>', 1)
(play / 'index.html').write_text(html)
with open(play / 'style.css', 'a') as css:
    css.write('\n/* Web version: portrait phones are asked to rotate */\n#rotateHint{display:none}\n'
              '@media (orientation:portrait) and (max-width:820px){#rotateHint{display:flex;position:fixed;inset:0;z-index:9999;flex-direction:column;gap:8px;align-items:center;justify-content:center;text-align:center;background:#0c1520;color:#fff;font:600 18px system-ui;padding:24px}#rotateHint span{font-weight:400;color:#c9d8e4}}\n')
assert 'Content-Security-Policy' in html and 'manifest.webmanifest' in html
print('built', sum(1 for _ in OUT.rglob('*') if _.is_file()), 'files into', OUT)
