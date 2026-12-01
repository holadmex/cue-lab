"""Upload a simulator IPA and verify the real iOS WebView on Device Farm.
Uses only the cuelab profile. Stops the metered remote session in finally.
"""
from pathlib import Path
import subprocess,json,time,urllib.request,base64,sys
root=Path(__file__).resolve().parents[1];out=root/'artifacts/devicefarm';out.mkdir(parents=True,exist_ok=True)
def aws(action,**params):
 args=['aws','devicefarm',action,'--profile','cuelab','--region','us-west-2','--output','json']
 if params:args+=['--cli-input-json',json.dumps(params)]
 return json.loads(subprocess.check_output(args,text=True))
project=json.loads((root/'infra/devicefarm-project.json').read_text())['project']['arn']
ipa=root/'artifacts/Cue-Lab-iOS-Simulator.ipa'
if not ipa.exists():raise SystemExit('Build the iOS simulator IPA first')
if len(sys.argv)==3 and sys.argv[1]=='--upload-arn':
 upload={'arn':sys.argv[2]}
else:
 upload=aws('create-upload',projectArn=project,name=ipa.name,type='IOS_APP')['upload']
 with urllib.request.urlopen(urllib.request.Request(upload['url'],data=ipa.read_bytes(),method='PUT'),timeout=90) as response:assert response.status==200
for _ in range(60):
 state=aws('get-upload',arn=upload['arn'])['upload']
 if state['status']=='SUCCEEDED':break
 if state['status']=='FAILED':raise SystemExit('Device Farm rejected the IPA: '+state.get('message',''))
 time.sleep(3)
else:raise SystemExit('Timed out waiting for IPA validation')
print('Simulator IPA accepted',flush=True)
devices=aws('list-devices',filters=[{'attribute':'PLATFORM','operator':'EQUALS','values':['IOS']}])['devices']
candidates=[d for d in devices if 'Simulator' in d['name'] and d.get('availability')=='AVAILABLE']
if not candidates:raise SystemExit('No available iPhone simulator')
device=next((d for d in candidates if d.get('os','').startswith('26.')),candidates[0])
session=aws('create-remote-access-session',projectArn=project,deviceArn=device['arn'],appArn=upload['arn'],name='Cue Lab iPhone preview',skipAppResign=True,configuration={'billingMethod':'METERED'})['remoteAccessSession']
(out/'session.json').write_text(json.dumps({'arn':session['arn'],'device':device['name'],'os':device['os']},indent=2))
print('Started',device['name'],device['os'],flush=True)
endpoint=None;driver=None
try:
 for _ in range(60):
  session=aws('get-remote-access-session',arn=session['arn'])['remoteAccessSession']
  if session['status']=='RUNNING':break
  if session['status'] in ['COMPLETED','STOPPING']:raise RuntimeError('Remote session did not start: '+session.get('message',''))
  time.sleep(3)
 else:raise TimeoutError('Simulator startup timed out')
 endpoint=session.get('endpoints',{}).get('remoteDriverEndpoint')
 if not endpoint:raise RuntimeError('AWS CLI did not return the Appium endpoint; update the CLI')
 def request(method,path,body=None):
  req=urllib.request.Request(endpoint.rstrip('/')+path,data=json.dumps(body).encode() if body is not None else None,headers={'Content-Type':'application/json'},method=method)
  with urllib.request.urlopen(req,timeout=90) as response:r=json.load(response)
  v=r.get('value',r)
  if isinstance(v,dict) and v.get('error'):raise RuntimeError(v.get('message',v['error']))
  return v
 result=request('POST','/session',{'capabilities':{'alwaysMatch':{'platformName':'iOS','appium:automationName':'XCUITest','appium:bundleId':'com.holadmex.cuelab','appium:newCommandTimeout':60}}})
 driver=result['sessionId'];prefix='/session/'+driver
 def req(method,path,body=None):return request(method,prefix+path,body)
 req('POST','/orientation',{'orientation':'LANDSCAPE'})
 time.sleep(5)
 def shot(name):(out/(name+'.png')).write_bytes(base64.b64decode(req('GET','/screenshot')))
 shot('home')
 contexts=[]
 for _ in range(20):
  contexts=req('GET','/contexts')
  if any(c.startswith('WEBVIEW') for c in contexts):break
  time.sleep(2)
 web=next((c for c in contexts if c.startswith('WEBVIEW')),None)
 if not web:raise RuntimeError('No inspectable WebView; inspect the native screenshot')
 req('POST','/context',{'name':web})
 def js(script):return req('POST','/execute/sync',{'script':script,'args':[]})
 ready=js('return {started:typeof window.cueLabHidden==="function",width:innerWidth,height:innerHeight};')
 assert ready['started'] and ready['width']>ready['height'],ready
 js('document.querySelectorAll("dialog[open]").forEach(d=>d.close());document.getElementById("mmPractice").click();document.querySelector("[data-mm-setup=rack]").click();')
 time.sleep(3);assert js('return document.getElementById("mainMenu").hidden;')
 shot('practice')
 js('document.getElementById("spinButton").click();const s=document.getElementById("top");s.value="1.4";s.dispatchEvent(new Event("input"));')
 time.sleep(2);shot('spin');assert js('return !document.getElementById("spinPanel").hidden;')
 js('document.getElementById("closeSpin").click();document.getElementById("bank").click();')
 time.sleep(2);shot('bank');assert js('return document.getElementById("bank").getAttribute("aria-pressed")==="true";')
 (out/'verification.json').write_text(json.dumps({'passed':True,'device':device['name'],'os':device['os'],'checks':['landscape','game loaded','practice','spin','bank'],'ready':ready},indent=2))
 print('Device Farm iPhone checks passed',flush=True)
finally:
 if endpoint and driver:
  try:request('DELETE','/session/'+driver)
  except Exception:pass
 stopped=aws('stop-remote-access-session',arn=session['arn'])['remoteAccessSession']
 print('Stopped Device Farm session:',stopped['status'],flush=True)
