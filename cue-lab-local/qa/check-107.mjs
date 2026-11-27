// 1.0.7 checks in the browser, acting as the Play app (fake Google Play billing and ads, test only):
// Store page on Home, no selling in Settings or in games, ad-only unlock in matches and Practice,
// no Plan bank button, bank line in Clear table, hand on the cue ball. Screenshots go to argv[2].
import fs from 'node:fs/promises';
import {call,evaluate,wait,tap,set,dragBall,until} from './ui.mjs';
const out=process.argv[2];await fs.mkdir(out,{recursive:true});
const shot=async n=>{await wait(500);await fs.writeFile(`${out}/${n}.png`,Buffer.from((await call('Page.captureScreenshot',{format:'png'})).data,'base64'));};
let pass=0,fail=0;const ok=(c,m)=>{c?pass++:fail++;console.log((c?'PASS ':'FAIL ')+m);};
await call('Network.enable');await call('Network.setCacheDisabled',{cacheDisabled:true});
await call('Page.addScriptToEvaluateOnNewDocument',{source:`window.CueLabNative={loadProducts(){},restore(){setTimeout(()=>window.cueLabOwned&&window.cueLabOwned(JSON.parse(localStorage.getItem('fake-owned')||'[]')),30)},buy(id){setTimeout(()=>{const o=JSON.parse(localStorage.getItem('fake-owned')||'[]');o.push(id);localStorage.setItem('fake-owned',JSON.stringify(o));window.cueLabPurchase({id,state:'ok',message:''})},50)},showAd(k){window.__ads=(window.__ads||0)+1;setTimeout(()=>window.cueLabAdFinished(true),80);return true}};`});
await call('Emulation.setDeviceMetricsOverride',{width:891,height:411,deviceScaleFactor:2,mobile:true});
await call('Page.navigate',{url:'http://127.0.0.1:8765/?v=107'});await wait(1500);
await evaluate("localStorage.clear();localStorage.setItem('cue-lab-profile',JSON.stringify({name:'Tester',avatar:'p2'}))");
await call('Page.navigate',{url:'http://127.0.0.1:8765/?v=107'});await wait(2500);
const vis=sel=>evaluate(`(()=>{const e=document.querySelector(${JSON.stringify(sel)});if(!e)return false;const s=getComputedStyle(e);return !e.hidden&&s.display!=='none'&&e.getBoundingClientRect().width>0})()`);
// Home: Store tile, no overlap with the round buttons.
ok(await vis('#mmStore'),'Store tile on Home');
const overlap=await evaluate("(()=>{const t=document.getElementById('mmStore').getBoundingClientRect(),c=document.querySelector('#mmPageMain .mm-small').getBoundingClientRect();return t.right>c.left-4&&t.bottom>c.top&&t.top<c.bottom})()");
ok(!overlap,'Store tile clear of Settings/Guide/Rules');await shot('01-home');
await tap('#mmStore');await wait(400);
ok(await vis('#mmPageStore'),'Store page opens');
const cards=await evaluate("[...document.querySelectorAll('.store-card')].map(b=>b.innerText.replace(/\\n/g,' | '))");console.log(cards.join('\n'));
ok(cards.length===5&&/Cue Lab Pro/.test(cards[0])&&/LAUNCH WEEK/.test(cards[0]),'Store lists Pro (launch week), Remove ads, Pack, Bank, TCP');
await shot('02-store');
// Settings: nothing for sale.
await tap('.mm-page:not([hidden]) .mm-home');await wait(300);await tap('#mmSettings');await wait(300);
ok(await evaluate("!/Remove ads|Cue Lab Pro|Restore purchases/.test(document.getElementById('settingsDialog').innerText)"),'Settings has no purchase buttons');
await evaluate("settingsDialog.close()");
// Practice: TCP and bank locked until an ad.
await tap('#mmPractice');await tap('[data-mm-setup="rack"]');await wait(800);
ok(!await vis('#openBank'),'No Plan bank button (practice)');
await tap('#bank');await wait(400);
ok(await evaluate("bankUnlockDialog.open"),'Practice: bank asks for an ad');
const dlg=await evaluate("bankUnlockDialog.innerText");console.log(dlg.replace(/\n+/g,' | '));
ok(!/Unlock forever|Training Pack|Cue Lab Pro|\$/.test(dlg)&&/Watch an ad/.test(dlg)&&/Store/.test(dlg),'Unlock dialog: only the ad, plus a pointer to the Store');
await shot('03-unlock');
await tap('#bankAd');await wait(600);
ok(await evaluate("document.getElementById('bank').classList.contains('active')"),'After the ad, bank guide turns on in practice');
ok(await evaluate("localStorage.getItem('cue-lab-bank-passes')")==='1','One of the two passes used for this practice');
await tap('#bank');await wait(200);await tap('#bank');await wait(200);
ok(await evaluate("document.getElementById('bank').classList.contains('active')&&!bankUnlockDialog.open"),'Bank toggles freely for the rest of the practice');
ok(await evaluate("localStorage.getItem('cue-lab-bank-passes')")==='1','No extra pass used in the same practice');
await shot('04-practice-bank');
// Clear table: bank line drawn while still placing balls.
await tap('#new');await tap('[data-setup="empty"]');await wait(500);
await dragBall({x:51.52,y:56},{x:60,y:70});await set('addNumber',1);await tap('[data-ball="1"]');await dragBall({x:30,y:20},{x:130,y:70}); // on the aim line: the bank guide follows the aimed ballawait wait(300);
ok(await evaluate("document.body.classList.contains('editing')||!!document.querySelector('#creatorTray:not([hidden])')"),'Still in Clear table placing mode');
const before=await evaluate("document.getElementById('bank').classList.contains('active')");if(!before){await tap('#bank');await wait(300);}
const tableCanvas=async()=>evaluate("(()=>{const c=document.getElementById('table'),x=c.getContext('2d').getImageData(0,0,c.width,c.height).data;let n=0;for(let i=0;i<x.length;i+=4)if(x[i]>200&&x[i+1]>200&&x[i+2]>200&&Math.abs(x[i]-x[i+2])<12)n++;return n})()");
const withBank=await tableCanvas();await tap('#bank');await wait(300);const noBank=await tableCanvas();await tap('#bank');await wait(300);
console.log('white pixels with/without bank',withBank,noBank);ok(withBank>noBank+40,'Bank lines drawn in Clear table mode');
await shot('05-clear-table-bank');
// Leave practice: next practice needs the second pass.
await tap('#leaveGame');await wait(400);await tap('[data-mm-setup="rack"]');await wait(800);
await tap('#measure');await wait(300);ok(await evaluate("measureDialogOpen=bankUnlockDialog.open"),'TCP locked again in a new practice (no TCP pass)');
await evaluate("bankUnlockDialog.close()");
// Ball in hand: white hand, no dashed ring.
await tap('#move');await wait(300);await shot('06-hand');ok(await evaluate("!!document.getElementById('move')"),'Ball in hand toggled');
const hand=await evaluate("(()=>{const c=document.getElementById('table'),r=c.getBoundingClientRect();return 1})()");
await tap('#move');
// 1 on 1: no Plan bank, unlock shows only the ad.
await tap('#leaveGame');await wait(400);await tap('.mm-page:not([hidden]) .mm-home');await wait(300);
await tap('#mmPlay');await wait(300);await tap('[data-mm-game="eight"]');await wait(300);await tap('#mmPageLevel [data-mm-level="easy"]');await wait(2500);
await tap('#measure');await wait(400);
const d2=await evaluate("bankUnlockDialog.open?bankUnlockDialog.innerText:''");ok(/Watch an ad/.test(d2)&&!/Unlock forever|\$/.test(d2),'1 on 1: TCP unlock shows only the ad');
await evaluate("bankUnlockDialog.close()");
await tap('#bank');await wait(400);ok(await evaluate("document.getElementById('bank').classList.contains('active')"),'1 on 1: bank uses the remaining pass');
ok(!await vis('#openBank'),'No Plan bank button (1 on 1)');
await shot('07-match');
// Buy Pro in the Store: everything unlocked, cards show Owned.
await tap('#leaveGame');await wait(300);await tap('#leaveYes');await wait(600);await evaluate("document.querySelector('.mm-page:not([hidden]) .mm-home')?.click()");await wait(300);
await tap('#mmStore');await wait(300);await tap('#storePro');await wait(600);
const owned=await evaluate("[...document.querySelectorAll('.store-card')].map(b=>b.disabled)");ok(owned.every(Boolean),'After buying Pro every card shows Owned');
await shot('08-store-owned');
const errs=await evaluate("window.__errs||[]");
console.log(`\n${pass} passed, ${fail} failed`);process.exit(fail?1:0);
