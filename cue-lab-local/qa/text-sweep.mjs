// Text sweep (test only): opens every page, dialog and in-game screen at several phone/tablet sizes and
// reports any visible text that is clipped (cut by a box or the screen edge), overflowing its box
// (ellipsis / hidden extra lines), or shown twice at the same time. Also feeds every status message
// string found in app.mjs into the header to check the longest ones fit.
import fs from 'node:fs/promises';
import {call,evaluate,wait} from './cdp.mjs';
const SIZES=process.env.SWEEP_REAL?[[0,0,0,'real device']]:[[891,411,2.625,'phone (yours)'],[760,360,3,'small phone'],[1180,820,2,'tablet'],[1280,720,1,'video / desktop']]; // SWEEP_REAL=1: the connected device as it is
const report=[];
await call('Network.enable');await call('Network.setCacheDisabled',{cacheDisabled:true});
// Behave like the Play app (store and ads present), without real billing or ads.
// SWEEP_URL: the installed app's own page (e.g. the Local app's WebView), which keeps its own native bridge.
if(!process.env.SWEEP_URL)await call('Page.addScriptToEvaluateOnNewDocument',{source:`window.CueLabNative={loadProducts(){},restore(){},buy(){},showAd(){return false}};`});
const SCAN=`(()=>{const out=[],seen=new Map();const vw=innerWidth,vh=innerHeight;
 const visible=e=>{for(let n=e;n&&n!==document.documentElement;n=n.parentElement){const s=getComputedStyle(n);if(s.display==='none'||s.visibility==='hidden'||+s.opacity===0)return false;if(n.tagName==='DIALOG'&&!n.open)return false;}return true;};
 const name=e=>(e.id?'#'+e.id:e.tagName.toLowerCase()+(e.className&&typeof e.className==='string'?'.'+e.className.trim().split(/\\s+/).join('.'):''));
 const walker=document.createTreeWalker(document.body,NodeFilter.SHOW_TEXT);let t;
 while((t=walker.nextNode())){const txt=t.textContent.replace(/\\s+/g,' ').trim();if(!txt)continue;const el=t.parentElement;if(!el||!visible(el))continue;
  const range=document.createRange();range.selectNodeContents(t);const rects=[...range.getClientRects()].filter(r=>r.width>0&&r.height>0);if(!rects.length)continue;
  // Every ancestor that clips its content.
  // Inside a scrolling area the text is reachable by scrolling: neither clipped nor off screen.
  let inScroller=false;for(let n=el;n&&n!==document.body;n=n.parentElement){const s=getComputedStyle(n);if(/auto|scroll/.test(s.overflowY+s.overflowX)&&(n.scrollHeight>n.clientHeight+1||n.scrollWidth>n.clientWidth+1)){inScroller=true;break;}}
  for(let n=el;!inScroller&&n&&n!==document.body;n=n.parentElement){const s=getComputedStyle(n);if(s.overflowX==='visible'&&s.overflowY==='visible')continue;const b=n.getBoundingClientRect();
   for(const r of rects){const cut=Math.max(b.left-r.left,r.right-b.right,b.top-r.top,r.bottom-b.bottom);if(cut>1.5){out.push({kind:'clipped',text:txt.slice(0,70),by:name(n),px:+cut.toFixed(1)});break;}}}
  for(const r of rects){if(inScroller)break;const cut=Math.max(-r.left,r.right-vw,-r.top,r.bottom-vh);if(cut>1.5){out.push({kind:'off screen',text:txt.slice(0,70),px:+cut.toFixed(1)});break;}}
  // The element's own content overflowing it (ellipsis, clamped lines).
  const s=getComputedStyle(el);if(!/auto|scroll/.test(s.overflowY+s.overflowX)&&(s.overflowX!=='visible'||s.overflowY!=='visible')&&(el.scrollWidth>el.clientWidth+1||el.scrollHeight>el.clientHeight+1)&&el.clientWidth>0)out.push({kind:'overflows its box',text:txt.slice(0,70),el:name(el),w:[el.clientWidth,el.scrollWidth],h:[el.clientHeight,el.scrollHeight]});
  // Repeats count among what is in front: with a modal dialog open, the page behind it can't be used or read.
  const modal=document.querySelector('dialog:modal');if(txt.length>=14&&(!modal||modal.contains(el))){const k=txt.toLowerCase();seen.set(k,(seen.get(k)||[]).concat(name(el)));}}
 for(const [k,where] of seen)if(where.length>1)out.push({kind:'shown twice',text:k.slice(0,70),where});
 const key=o=>JSON.stringify(o);return [...new Map(out.map(o=>[key(o),o])).values()];})()`;
const scan=async label=>{await wait(350);for(const f of await evaluate(SCAN))report.push({where:label,...f});};
const click=sel=>evaluate(`(()=>{const e=document.querySelector(${JSON.stringify(sel)});if(e){e.click();return true}return false})()`);
const closeAll=()=>evaluate("document.querySelectorAll('dialog[open]').forEach(d=>d.close())");
const home=async()=>{await closeAll();if(await evaluate("document.getElementById('mainMenu').hidden")){await click('#leaveGame');await wait(300);if(await evaluate("leaveDialog.open"))await click('#leaveYes');await wait(400);}await evaluate("document.querySelector('.mm-page:not([hidden]) .mm-home')?.click()");await wait(300);};
// Every header message in app.mjs (toasts and match messages): the longest must fit.
// Every header message (toasts and match messages in app.mjs, match.mjs and snooker.mjs), plain or built from
// parts: each string piece of the call (every branch of a choice) is tried, with any ${...} filled in by a long
// realistic value (a 15-letter player name for names, else a two-digit number), and the whole call joined too.
const msgs=[];{const fill=s=>s.replace(/\$\{([^{}]|\{[^{}]*\})*\}/g,m=>/name|opponent|winner|who|them|me\b|player/i.test(m)?'Alexandra Smith':'12');
 for(const f of ['app.mjs','match.mjs','snooker.mjs']){const src=await fs.readFile(new URL('../dist/'+f,import.meta.url),'utf8');
  for(const m of src.matchAll(/(?:toast\(|message\s*=|message:)([^;]{0,600})/g)){const lits=[...m[1].matchAll(/`((?:[^`\\]|\\.)*)`|'((?:[^'\\]|\\.)*)'|"((?:[^"\\]|\\.)*)"/g)].map(x=>fill(x[1]??x[2]??x[3]??'')).filter(t=>/[A-Za-z]{3}/.test(t)&&!/^[#\w.-]+$/.test(t));
   // Joined only when the pieces really add up (no choice between branches in the call).
   for(const t of /\?/.test(m[1])?lits:[...lits,lits.join('')])if(t.trim().length>=12)msgs.push(t.trim());}}}
// The longest messages the rules really build (as match.mjs and snooker.mjs compose them, a 15-letter name),
// shortened the way the app shows them (its own SHORT table). A timeout is scored as a no-hit foul.
{const app=await fs.readFile(new URL('../dist/app.mjs',import.meta.url),'utf8'),SHORT=eval(app.match(/const SHORT=(\[.*?\]\]);/)[1]),short=s=>{let t=s;for(const [x,y] of SHORT)t=t.replace(x,y);return t;},N='Alexandra Smith';
 const whos=['Your turn',`${N}'s turn`];
 for(const who of whos){
  // 8-ball / Red & Yellow: break fouls (ball in hand behind the line), later fouls, an illegal break, a timeout.
  for(const foul of ['Cue ball beyond the break line','Cue ball foul','Wrong ball hit first','No object ball hit'])msgs.push(short(`${foul}. ${who} — ball in hand behind the line.`));
  for(const foul of ['Wrong ball hit first','No rail reached after contact','No object ball hit','Cue ball foul'])msgs.push(short(`${foul}. ${who} — ball in hand.`));
  msgs.push(short(`Illegal break: four object balls must reach cushions. ${who} · table as it lies.`),short(`Time expired. No object ball hit. ${who} — ball in hand.`));
  // 9-ball, with the two-foul warning.
  for(const foul of ['Lowest ball must be hit first','No rail after contact','No object ball hit','Cue ball foul','Break must reach four rails or pot'])msgs.push(short(`${foul}. ${who} · ball in hand · they're on 2 fouls`),short(`${foul}. ${who} · ball in hand · you're on 2 fouls`));
  msgs.push(short(`Time expired. No object ball hit. ${who} · ball in hand · they're on 2 fouls`));}
 // Snooker: penalty to the other player, whose turn it then is.
 for(const foul of ['Snookered behind nominated free ball','Multiple colours potted','Cue ball outside the D','Ball not on potted','Two balls first','Wrong ball first','Cue ball foul','No ball on hit']){msgs.push(short(`${foul}. 7 points to ${N} · ${N}'s turn`),short(`${foul}. 7 points to you · Your turn`));}
 msgs.push(short(`Time expired. No ball on hit. 4 points to ${N} · ${N}'s turn`),short(`${N}'s turn · Yellows`),short(`Scores tied · re-spotted black · ${N}'s turn`),short(`12 scored · break 147 · ${N}'s turn`));}
// As the header shows them: a player name over 10 letters by its first word (app.mjs headerName).
const uniq=[...new Set(msgs.map(m=>m.split('Alexandra Smith').join('Alexandra')))].sort((a,b)=>b.length-a.length);msgs.length=0;msgs.push(...uniq);console.log('header messages to test',msgs.length);
// Header messages: every message, in both places it shows (the match message and a toast that takes its place):
// it must not be cut, and must not need text smaller than 8 px to fit.
async function headerTest(where){
 for(const slot of ['matchStatus','toast'])for(const m of msgs){const fs=await evaluate(`(async()=>{document.getElementById('toast').textContent='';const el=document.getElementById(${JSON.stringify(slot)});el.textContent=${JSON.stringify(m)};await new Promise(r=>setTimeout(r,120));return parseFloat(getComputedStyle(el).fontSize);})()`);
  if(fs<8)report.push({where:where+' header '+slot,kind:'too small',text:m.slice(0,70),px:fs});
  for(const f of await evaluate(SCAN))if(f.text&&m.toLowerCase().startsWith(f.text.toLowerCase().slice(0,20)))report.push({where:where+' header '+slot,...f});}
 await evaluate("document.getElementById('toast').textContent=''");}
for(const [w,h,dpr,label] of SIZES){
 if(w)await call('Emulation.setDeviceMetricsOverride',{width:w,height:h,deviceScaleFactor:dpr,mobile:true});
 await call('Page.navigate',{url:(process.env.SWEEP_URL||'http://127.0.0.1:8765/')+'?v=sweep'+w});await wait(2500);await closeAll();
 const L=s=>`${label} ${w}x${h} · ${s}`;
 await scan(L('Home'));
 for(const [tile,page] of [['#mmPlay','1 on 1'],['#mmFriends','Play with Friend'],['#mmPractice','Practice'],['#mmWatch','Auto Play'],['#mmCues','Cue Shop'],['#mmStore','Store'],['#mmGuide','Guide'],['#mmRules','Rules']]){await home();await click(tile);await scan(L(page));}
 await home();await click('#mmPlay');await click('[data-mm-game="uk"]');await scan(L('choose level'));
 await home();await click('#mmSettings');await scan(L('Settings'));await click('#settingsCue');await scan(L('Change cue'));await closeAll();
 await click('#mmProfile');await scan(L('Profile'));await click('#editProfile');await scan(L('Edit profile'));await closeAll();
 await home();await click('#mmCues');await evaluate("document.querySelector('#mmCueList button:not(.on)')?.click()");await scan(L('Cue Shop · a cue'));
 // In-game screens.
 for(const [setup,label2] of [['rack','8-ball practice'],['uk','Red & Yellow practice'],['snooker','snooker practice'],['empty','Clear table']]){await home();await click('#mmPractice');await click(`[data-mm-setup="${setup}"]`);await wait(700);await scan(L(label2));}
 await click('#bank');await scan(L('Bank unlock'));await closeAll();
 await click('#settingsButton');await scan(L('Settings in game'));await closeAll();
 await click('#new');await scan(L('Practice mode dialog'));await closeAll();
 await headerTest(L('practice'));
 await home();await click('#mmPlay');await click('[data-mm-game="nine"]');await click('#mmPageLevel [data-mm-level="easy"]');await wait(2000);await scan(L('1 on 1 match'));await headerTest(L('1 on 1 match'));
 await click('#leaveGame');await wait(300);await scan(L('Leave dialog'));await closeAll();
}
await fs.writeFile(process.argv[2]||'text-sweep.json',JSON.stringify(report,null,1));
const kinds={};for(const r of report)kinds[r.kind]=(kinds[r.kind]||0)+1;console.log('findings',report.length,JSON.stringify(kinds));
for(const r of report.slice(0,60))console.log(JSON.stringify(r));process.exit(0);
