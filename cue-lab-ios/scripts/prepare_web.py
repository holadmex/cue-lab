"""Build iOS preview assets from the shared production game; never edit Android assets."""
from pathlib import Path
import shutil
root = Path(__file__).resolve().parents[2]
source = root / 'cue-lab-prod/dist'
target = root / 'cue-lab-ios/www'
if target.exists(): shutil.rmtree(target)
shutil.copytree(source, target)
p = target / 'app.mjs'
s = p.read_text()
replacements = {
 'Ads with rewards are in the Cue Lab app on Google Play.': 'Rewarded ads are not available in this iOS preview.',
 'Restore purchases in the latest Cue Lab app from Google Play.': 'Purchases and purchase restoration are not available in this iOS preview.',
 'Opening Google Play…': 'Opening the store…',
 'Google Play is not available right now.': 'Purchases are not available in this iOS preview.',
}
for old, new in replacements.items():
    if old not in s: raise SystemExit('Shared wording changed; review iOS adaptation: ' + old)
    s = s.replace(old, new)
p.write_text(s)
print('Prepared bundled iOS preview assets; shared Android/web code unchanged.')
# Bundle the planner for JavaScriptCore on a native background queue.
# WebKit blocks workers from the local custom-scheme origin.
import subprocess, json
bundled = subprocess.check_output([
 str(root/'cue-lab-ios/node_modules/.bin/esbuild'), str(source/'ai-worker.mjs'),
 '--bundle', '--format=iife', '--platform=browser', '--target=safari15', '--log-level=error'
], text=True)
worker = "new Worker(new URL('./ai-worker.mjs',import.meta.url),{type:'module'})"
s = p.read_text()
# 3 computer planner sites + the pull-preview simulation (6 Dec 2026); all run through the native planner bridge.
assert s.count(worker) == 4, f'Review planner call sites before changing the iOS build (found {s.count(worker)})'
p.write_text(s.replace(worker, 'new window.CueLabPlanner()'))
(target/'planner-native.js').write_text('if (typeof structuredClone === \'undefined\') { var structuredClone = value => JSON.parse(JSON.stringify(value)); }\n' + bundled)
shutil.copy2(root/'cue-lab-ios/qa/ios-runtime.js', target/'ios-runtime.js')
p = target/'index.html';s = p.read_text();p.write_text(s.replace('<script src="splash.js"></script>', '<script src="splash.js"></script><script src="ios-runtime.js"></script>'))
# Only invoked by the native DEBUG controller with an explicit simulator launch argument.
shutil.copy2(root/'cue-lab-ios/qa/ios-smoke.js', target/'ios-smoke.js')
