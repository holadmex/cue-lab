"""Run the bundled game on Apple's Simulator and collect real WKWebView screenshots."""
import json, subprocess, time, pathlib, shutil, signal
root=pathlib.Path(__file__).resolve().parents[1];out=root/'artifacts'
def run(*args): return subprocess.check_output(args,text=True).strip()
devices=json.loads(run('xcrun','simctl','list','devices','available','--json'))['devices']
phones=[d for runtime,items in devices.items() if 'iOS' in runtime for d in items if d['name'].startswith('iPhone')]
if not phones:raise SystemExit('No iPhone simulator runtime installed on the Mac runner')
phone=next((d for d in phones if d['name']=='iPhone 16'),phones[0]);udid=phone['udid']
if phone['state']!='Booted':run('xcrun','simctl','boot',udid)
run('xcrun','simctl','bootstatus',udid,'-b')
run('xcrun','simctl','install',udid,str(root/'build/Build/Products/Debug-iphonesimulator/App.app'))
record=subprocess.Popen(['xcrun','simctl','io',udid,'recordVideo',str(out/'iPhone-simulator-demo.mp4')],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
try:
 run('xcrun','simctl','launch',udid,'com.holadmex.cuelab','-CueLabSmoke')
 container=pathlib.Path(run('xcrun','simctl','get_app_container',udid,'com.holadmex.cuelab','data'))/'Documents'
 deadline=time.monotonic()+90
 while time.monotonic()<deadline:
  if (container/'complete.json').exists() or (container/'failed.json').exists():break
  time.sleep(1)
 time.sleep(2)
 for f in container.iterdir():
  if f.suffix in ['.json','.png']:shutil.copy2(f,out/f.name)
 run('xcrun','simctl','io',udid,'screenshot',str(out/'iPhone-screen.png'))
 (out/'simulator.json').write_text(json.dumps(phone,indent=2))
 if (out/'failed.json').exists():raise SystemExit((out/'failed.json').read_text())
 if not (out/'complete.json').exists():raise SystemExit('iOS app did not complete the smoke test; inspect screenshots and video')
 print((out/'complete.json').read_text())
finally:
 record.send_signal(signal.SIGINT)
 try:record.wait(timeout=15)
 except subprocess.TimeoutExpired:record.terminate()
 subprocess.run(['xcrun','simctl','shutdown',udid],check=False)
