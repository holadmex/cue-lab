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
# Bundle the planner into a classic Blob worker. WebKit custom-scheme origins
# cannot reliably load the original module-worker URL and its relative imports.
import subprocess, json
bundled = subprocess.check_output([
 str(root/'cue-lab-ios/node_modules/.bin/esbuild'), str(source/'ai-worker.mjs'),
 '--bundle', '--format=iife', '--platform=browser', '--target=safari15', '--log-level=error'
], text=True)
worker = "new Worker(new URL('./ai-worker.mjs',import.meta.url),{type:'module'})"
s = p.read_text()
assert s.count(worker) == 2, 'Review planner call sites before changing the iOS build'
p.write_text(s.replace(worker, 'new Worker(window.cueLabPlannerURL)'))
(target/'ios-runtime.js').write_text('window.cueLabPlannerURL = URL.createObjectURL(new Blob([' + json.dumps(bundled) + '], {type:"text/javascript"}));\n')
p = target/'index.html';s = p.read_text();p.write_text(s.replace('<script src="splash.js"></script>', '<script src="splash.js"></script><script src="ios-runtime.js"></script>'))
# Only invoked by the native DEBUG controller with an explicit simulator launch argument.
shutil.copy2(root/'cue-lab-ios/qa/ios-smoke.js', target/'ios-smoke.js')
