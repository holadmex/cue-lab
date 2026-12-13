// Start-up smoke test for the web build: serve infra/build/web locally, open
// /play/ in headless Chrome and fail if the page throws while starting or the
// menu doesn't appear. deploy-web.sh runs this before uploading anything.
import {spawn} from 'node:child_process';
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
const root=path.join(path.dirname(new URL(import.meta.url).pathname),'build/web');
const types={'.html':'text/html','.mjs':'text/javascript','.js':'text/javascript','.css':'text/css','.svg':'image/svg+xml','.png':'image/png','.json':'application/json','.webmanifest':'application/manifest+json','.mp4':'video/mp4'};
const server=http.createServer((q,r)=>{let p=decodeURIComponent(new URL(q.url,'http://x').pathname);if(p.endsWith('/'))p+='index.html';const f=path.join(root,p);if(!f.startsWith(root)||!fs.existsSync(f)){r.writeHead(404);r.end();return;}r.writeHead(200,{'Content-Type':types[path.extname(f)]||'application/octet-stream'});fs.createReadStream(f).pipe(r);}).listen(0,'127.0.0.1');
await new Promise(r=>server.once('listening',r));const port=server.address().port;
const dir=fs.mkdtempSync(path.join(os.tmpdir(),'cuelab-smoke-'));const dbg=9300+Math.floor(Math.random()*500);
const chrome=spawn('google-chrome',['--headless=new',`--remote-debugging-port=${dbg}`,`--user-data-dir=${dir}`,'--no-first-run','--window-size=900,420','about:blank'],{stdio:'ignore'});
const done=(code,msg)=>{console.log(msg);server.close();chrome.once('exit',()=>{try{fs.rmSync(dir,{recursive:true,force:true,maxRetries:5,retryDelay:200});}catch{}process.exit(code);});try{chrome.kill();}catch{process.exit(code);}setTimeout(()=>process.exit(code),5000);};
setTimeout(()=>done(1,'smoke: timed out'),40000);
let pages;for(let i=0;i<40;i++){try{pages=await(await fetch(`http://127.0.0.1:${dbg}/json`)).json();break;}catch{await new Promise(r=>setTimeout(r,250));}}
const ws=new WebSocket(pages.find(p=>p.type==='page').webSocketDebuggerUrl);await new Promise(r=>ws.onopen=r);
let id=0;const pend=new Map(),errors=[];ws.onmessage=e=>{const m=JSON.parse(e.data);if(m.id&&pend.has(m.id)){pend.get(m.id)(m);pend.delete(m.id);}if(m.method==='Runtime.exceptionThrown')errors.push(m.params.exceptionDetails.exception?.description||m.params.exceptionDetails.text);};
const call=(method,params={})=>new Promise(r=>{const i=++id;pend.set(i,r);ws.send(JSON.stringify({id:i,method,params}));});
await call('Runtime.enable');await call('Page.navigate',{url:`http://127.0.0.1:${port}/play/`});await new Promise(r=>setTimeout(r,6000));
const ok=(await call('Runtime.evaluate',{expression:`!!document.getElementById('mainMenu')&&!document.getElementById('mainMenu').hidden&&!!document.getElementById('table')`,returnByValue:true})).result?.result?.value;
if(errors.length)done(1,'smoke: page threw on start-up:\n'+errors.join('\n'));
if(!ok)done(1,'smoke: menu did not appear');
done(0,'smoke: web build starts cleanly');
