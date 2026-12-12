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
# 11 Dec 2026 (user): the web game at /play/ was only for testing and is gone. The site keeps the pages Google Play
# and AdMob need: privacy policy, delete-account, app-ads.txt (plus the home and invite pages).
from PIL import Image
shutil.copy(INFRA / 'web-icons' / 'apple-touch-icon.png', OUT / 'apple-touch-icon.png')
Image.open(INFRA / 'web-icons' / 'icon-192.png').convert('RGBA').save(OUT / 'favicon.ico', sizes=[(16, 16), (32, 32), (48, 48)])
for need in ('index.html', 'privacy.html', 'delete-account.html', 'app-ads.txt'):
    assert (OUT / need).is_file(), need
assert not (OUT / 'play').exists()
print('built', sum(1 for _ in OUT.rglob('*') if _.is_file()), 'files into', OUT)
