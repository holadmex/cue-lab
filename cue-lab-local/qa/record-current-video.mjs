import fs from 'node:fs/promises';
import assert from 'node:assert/strict';
import {call,evaluate,wait,ws,errors} from './cdp.mjs';
const root=new URL('../tutorial-work/current/',import.meta.url).pathname;
const section=process.argv[2]||'pool';await fs.mkdir(root+section+'-frames',{recursive:true});
const hook=`
globalThis.film={
 setup(s){document.querySelectorAll('dialog[open]').forEach(d=>d.close());newTable(s.game==='snooker'?'snooker':'empty');hideMenu();cancelPlanning();stopClock();practicePass.bank=practicePass.tcp=true;if(s.game==='snooker'){match.phase='red';match.breaking=false;match.ballInHand=false;match.placement=null;match.message='Red on';}else match=null;if(editing)leaveCreator();cue={...s.cue,id:0,active:true};objects=structuredClone(s.objects);total=objects.length;display=null;guide=true;move=false;top=side=0;shots=0;populateCoach();this.prepare(s);},
 prepare(s){angle=s.angle;power=s.power;top=s.top||0;side=s.side||0;preview();draw();return this.inspect();},
 inspect(){return {playing,angle,power,top,side,R,bank,verdict:bankWin.key===bankWinKey(aimHit().hit?.id)&&!bankWin.res?.blocked?bankWin.res:null,cue:{...cue},objects:structuredClone(objects),match:structuredClone(match),events:prediction.events,finish:prediction.end[0],route:bank?straightBankPath(aimHit().hit?.id):[],score:$('score').textContent};},
 point(x,y){const r=canvas.getBoundingClientRect(),s=Math.min(r.width/1040,r.height/550);return {x:r.x+(r.width-1040*s)/2+(OX+x*S)*s,y:r.y+(r.height-550*s)/2+(OY+y*S)*s};},
 menu(){document.querySelectorAll('dialog[open]').forEach(d=>d.close());cancelPlanning();stopClock();showMenu();menuPage('Main');},
 potAim(id,pocket){const b=objects.find(b=>b.id===id&&b.active!==false);angle=refineAim(contactPlan(cue,b,pocket).aim,id,pocket);preview();draw();},
 tcpBad(pocket){const b=coachBall(),st=current(),c=tcpCorrect(st,b,pocket),base=c?c.contact:coachAngle;for(const d of [.3,-.3,.45,-.45,.6,-.6]){const a=base+d,plan=contactPlan(cue,b,0,a);if(!plan?.reachable)continue;const r=simulate({...st,angle:plan.aim,record:false});if(!r.events.some(e=>e.type==='pot'&&e.ball===b.id))return a;}return base+.3;}
};`;
let frames=[],writes=[],chapters=[],start=Date.now(),chapter;
const prev=ws.onmessage;ws.onmessage=e=>{prev(e);const m=JSON.parse(e.data);if(m.method==='Fetch.requestPaused')void(async()=>{const source=await fs.readFile(new URL('../dist/app.mjs',import.meta.url),'utf8');await call('Fetch.fulfillRequest',{requestId:m.params.requestId,responseCode:200,responseHeaders:[{name:'Content-Type',value:'text/javascript'}],body:Buffer.from(source+hook).toString('base64')});})();if(m.method==='Page.screencastFrame'){const path=root+section+'-frames/'+String(frames.length).padStart(6,'0')+'.jpg';frames.push({path,t:(Date.now()-start)/1000});writes.push(fs.writeFile(path,Buffer.from(m.params.data,'base64')));void call('Page.screencastFrameAck',{sessionId:m.params.sessionId});}};
await call('Network.enable');await call('Network.setCacheDisabled',{cacheDisabled:true});await call('Network.setBlockedURLs',{urls:['*cognito-idp*','*play.cuelab.holadmex.online*']});
await call('Fetch.enable',{patterns:[{urlPattern:'*app.mjs*',requestStage:'Response'}]});
await call('Page.addScriptToEvaluateOnNewDocument',{source:`localStorage.setItem('cue-lab-profile',JSON.stringify({name:'Alex',avatar:'p0'}));localStorage.setItem('cue-lab-cloth','baize');localStorage.setItem('cue-lab-bank-owned','1');localStorage.setItem('cue-lab-tcp-owned','1');localStorage.setItem('cue-lab-next-breaker','human');`});
await call('Emulation.setDeviceMetricsOverride',{width:1280,height:640,deviceScaleFactor:1,mobile:true});
await call('Page.navigate',{url:'http://127.0.0.1:8765/?film=current'});await wait(2200);
async function tap(selector){const p=await evaluate(`(()=>{const e=document.querySelector(${JSON.stringify(selector)});if(!e||!e.getClientRects().length)throw Error('Hidden or missing '+${JSON.stringify(selector)});const r=e.getBoundingClientRect();return{x:r.x+r.width/2,y:r.y+r.height/2}})()`);await click(p);await wait(180);}
async function click(p){await call('Input.dispatchMouseEvent',{type:'mousePressed',...p,button:'left',clickCount:1});await call('Input.dispatchMouseEvent',{type:'mouseReleased',...p,button:'left',clickCount:1});}
async function drag(a,b){await call('Input.dispatchMouseEvent',{type:'mousePressed',...a,button:'left',clickCount:1});for(let k=1;k<=24;k++){await call('Input.dispatchMouseEvent',{type:'mouseMoved',x:a.x+(b.x-a.x)*k/24,y:a.y+(b.y-a.y)*k/24,button:'left',buttons:1});await wait(30);}await wait(300);await call('Input.dispatchMouseEvent',{type:'mouseReleased',...b,button:'left',clickCount:1});await wait(150);}
async function set(id,v){await evaluate(`(()=>{const e=document.getElementById(${JSON.stringify(id)});e.value=${JSON.stringify(v)};e.dispatchEvent(new Event('input'));e.dispatchEvent(new Event('change'));})()`);await wait(250);}
async function begin(name,title){chapter={name,title,video:'position',start:(Date.now()-start)/1000,beats:[]};chapters.push(chapter);await call('Page.startScreencast',{format:'jpeg',quality:94,maxWidth:1280,maxHeight:640,everyNthFrame:1});}
async function beat(text,action,seconds=6){const t=Date.now();chapter.beats.push({at:(t-start)/1000-chapter.start,text});if(action)await action();await wait(Math.max(0,seconds*1000-(Date.now()-t)));}
async function end(){await wait(700);chapter.end=(Date.now()-start)/1000;await call('Page.stopScreencast');await Promise.all(writes);await fs.writeFile(root+section+'-capture.json',JSON.stringify({chapters,frames,errors},null,2));console.log('Captured',chapter.name,Math.round(chapter.end-chapter.start),'seconds',chapter.verified||'');}
async function shoot(p){const r=await evaluate("document.getElementById('power').getBoundingClientRect().toJSON()");const f=Math.pow((6*p+.035*p*p)/(600+350),1/1.35);const a={x:r.x+r.width/2,y:r.y+r.height*.08};await drag(a,{x:a.x,y:a.y+r.height*.8*f});let s;const deadline=Date.now()+45000;do{await wait(120);s=await evaluate('film.inspect()');if(Date.now()>deadline)throw Error('Shot timeout');}while(s.playing);return s;}
async function pot(p,id){const before=await evaluate('film.inspect()');assert(!before.events.some(e=>e.type==='scratch'),'Demonstration would scratch');const s=await shoot(p);assert(s.objects.find(b=>b.id===id)?.active===false,'Actual pot failed '+id);assert(s.cue.active,'Scratch');return s;}
async function spin(t,s){await tap('#spinButton');const r=await evaluate("document.getElementById('spin').getBoundingClientRect().toJSON()"),R=await evaluate('film.inspect().R');await drag({x:r.x+r.width/2,y:r.y+r.height/2},{x:r.x+r.width*(.5+s/R*.42),y:r.y+r.height*(.5-t/R*.42)});}
async function menu(){await evaluate('film.menu()');await wait(350);}
if(section==='pool'||section==='bank'){
 const shots=JSON.parse(await fs.readFile(root+'pool-shots.json')).filter(s=>section==='bank'?s.name==='bank':s.name!=='bank');
 if(section==='pool'){await begin('launch','Choose your next shot');await beat('Choose Practice to build a shot, or challenge an opponent in one on one.',async()=>{await call('Page.reload',{ignoreCache:true});await wait(2000);},7);await end();}
 for(const s of shots){await evaluate('film.setup('+JSON.stringify({...s,top:0,side:0})+')');await wait(350);
 if(s.name==='bank'){
 let selected=false;for(const candidate of JSON.parse(await fs.readFile(root+'bank-candidates.json'))){await evaluate('film.setup('+JSON.stringify(candidate)+')');await tap('#bank');await wait(3000);const suggestion=(await evaluate('film.inspect()')).verdict;if(!suggestion)continue;const proposed={...candidate,angle:suggestion.angle,power:suggestion.power};const info=await evaluate('film.prepare('+JSON.stringify(proposed)+')');if(info.events.some(e=>e.type==='scratch')||!info.events.some(e=>e.type==='pot'&&e.ball===1&&e.pocket===2))continue;Object.assign(s,proposed);await tap('#bank');selected=true;break;}assert(selected,'No safe bank with consistent teaching hints');

 await begin('bank','Trace the bank');await beat('Turn BANK on. Follow the object ball to the cushion and the target pocket.',async()=>{await tap('#bank');},7);
 const info=await evaluate('film.inspect()');assert(info.bank&&info.route.length>2,'Missing bank route');
 await beat('Match the power to the highlighted range, then pull and release.',async()=>{const out=await pot(s.power,1);await tap('#bank');await tap('#guide');chapter.verified={noScratch:!info.events.some(e=>e.type==='scratch'),bankPotted:true,events:info.events,finish:out.cue};},10);await end();continue;}
 const follow=s.name.startsWith('follow'),draw=s.name.startsWith('draw');await begin(s.name,follow?'Follow for position':draw?'Draw for position':'English off the cushion');
 await beat(follow?'Move the tip above centre. Follow carries white forward for the next ball.':draw?'Move the tip below centre. Draw brings white back for the next ball.':'Move the tip to the right. Side spin changes the rebound off the cushion.',async()=>{await spin(s.top,s.side);},7);
 const info=await evaluate('film.inspect()');assert(Math.abs(info.top-s.top)<.03&&Math.abs(info.side-s.side)<.03,'Spin input mismatch');
 await beat('The small finish spot predicts where white will stop at this power.',async()=>{await wait(1700);await tap('#closeSpin');},6);
 await beat('Pull and release. Watch white settle, then line up the next ball.',async()=>{const out=await pot(s.power,1);chapter.verified={firstPotted:true,predicted:info.finish,actual:out.cue};},Math.ceil(s.result.duration+3));
 await evaluate('film.prepare('+JSON.stringify({...s.next,top:0,side:0})+')');
 await beat('Now pot the next ball from the position you created.',async()=>{await pot(s.next.power,2);chapter.verified.nextPotted=true;},Math.ceil(s.next.result.duration+3));await end();
 }
}
if(section==='snooker-bank'){
 const s=JSON.parse(await fs.readFile(root+'snooker-bank-shot.json'));await evaluate('film.setup('+JSON.stringify(s)+')');
 await begin('snooker-bank','Read a snooker bank');
 await beat('Turn BANK on to reveal the cushion route.',async()=>{await tap('#bank');},7);
 const info=await evaluate('film.inspect()');assert(info.bank&&info.route.length>2);assert(!info.events.some(e=>e.type==='scratch'));
 await beat('Match the power and play the red.',async()=>{const post=await shoot(s.power);assert.equal(post.match.scores.human,1);assert(!post.match.foul);chapter.verified={redPotted:true,events:info.events};},Math.ceil(s.result.duration+3));await end();
}
if(section==='snooker'){
 const shots=JSON.parse(await fs.readFile(root+'snooker-shots.json'));await evaluate('film.setup('+JSON.stringify(shots[0])+')');
 await begin('snooker','Red, colour, then clearance');
 for(let i=0;i<shots.length;i++){const s=shots[i];if(i===1){await tap('#nominate');await tap('#nominationList button:last-child');}
 await evaluate('film.prepare('+JSON.stringify(s)+')');
 if(i===6){await spin(s.top,s.side);await wait(6500);await tap('#closeSpin');}
 const text=i===0?'Pot a red first. Then choose a colour.':i===1?'Choose black here for seven points. It returns to its spot.':i===2?'After the final red and colour, clear yellow through black in order.':i===3?'Green next. Keep white in position for brown.':i===4?'Pot brown, then prepare for blue.':i===5?'Blue, pink, and black complete the clearance.':i===6?'Pot pink and leave a clear shot at black.':'Finish on black to complete the frame.';
 await beat(text,async()=>{const post=await shoot(s.power);assert.equal(post.match.scores.human,[1,8,10,13,17,22,28,35][i],'Snooker score');assert(!post.match.foul,'Snooker foul');},Math.max(6,Math.ceil(s.result.duration+2)));}
 chapter.verified={score:35,sequence:[1,21,16,17,18,19,20,21],actualClearance:true};await end();
}
if(section==='menus'){
 await begin('practice','Build your own situation');await beat('Choose Practice, then Clear table to arrange a shot.',async()=>{await menu();await tap('#mmPractice');await tap('[data-mm-setup="empty"]');},6);
 await beat('Tap a ball in the tray. Drag it into position, then add your next target.',async()=>{await tap('[data-ball="1"]');await drag(await evaluate('film.point(30,20)'),await evaluate('film.point(130,65)'));await tap('[data-ball="2"]');await drag(await evaluate('film.point(30,20)'),await evaluate('film.point(170,35)'));},9);
 await beat('Drag white to choose the starting position. Keep the next shot in mind.',async()=>{await drag(await evaluate('film.point(51.52,56)'),await evaluate('film.point(65,35)'));},6);await end();
 const s=JSON.parse(await fs.readFile(root+'pool-shots.json'))[0];await evaluate('film.setup('+JSON.stringify({...s,top:0,side:0})+')');await evaluate(`film.potAim(1,${s.pocket})`);
 await begin('tcp','Choose a contact point');await beat('Tap TCP, then tap the object ball you want to pot.',async()=>{await tap('#measure');await click(await evaluate(`film.point(${s.objects[0].x},${s.objects[0].y})`));},6);
 await beat('Move the dot to choose the contact point. Tap Aim here to try it.',async()=>{const a=await evaluate(`film.tcpBad(${s.pocket})`);const r=await evaluate("document.getElementById('contactBall').getBoundingClientRect().toJSON()");await click({x:r.x+r.width*(.5+.45*Math.cos(a)),y:r.y+r.height*(.5+.45*Math.sin(a))});await tap('#useContact');await shoot(s.power);},9);
 await beat('Use the repeat arrow to review the contact and try the green correction.',async()=>{await tap('#undo');await wait(2000);await tap('#useContact');const out=await pot(s.power,1);chapter.verified={correctedPot:true};},10);await end();
 await begin('competition','Choose your challenge');await beat('Choose one on one, a game, and an opponent level.',async()=>{await menu();await tap('#mmPlay');await tap('[data-mm-game="eight"]');},7);await beat('Start your match. Watch the shot clock above the table.',async()=>{await tap('[data-mm-level="easy"]');},6);await beat('Use Leave when you want to return to the menu.',async()=>{await tap('#leaveGame');await wait(1500);await tap('#leaveYes');},6);await end();
 await begin('tournament','Play for the cup');await beat('Open Tournament. Choose your game and tournament level, then start.',async()=>{await menu();await tap('#mmTournament');await set('tournamentLevel','medium');await tap('#createTournament');},7);await beat('Follow the bracket towards the cup. Tap Start to play your round.',null,7);await end();
 await begin('rewards','Streaks and cues');await beat('Open your streaks to see today’s progress and your tournament titles.',async()=>{await tap('#closeTournament');await tap('#progressSummary');},7);
 await beat('The Cue Shop shows each cue and how to unlock it.',async()=>{await tap('#closeProgress');await tap('#mmCues');await tap('#mmCueList button:nth-child(2)');},7);await end();
 await begin('friends','Play with a friend');await beat('Open Play with Friend. Use a game code to invite someone online.',async()=>{await menu();await tap('#mmFriends');},7);await beat('Watch a Game lets you follow a match without taking the shots.',async()=>{await menu();await tap('#mmWatch');},6);await end();
 await begin('settings','Make yourself comfortable');await beat('Open Settings for sound and your player profile.',async()=>{await menu();await tap('#mmSettings');},6);await beat('Choose a picture and username, then save your profile.',async()=>{await tap('#settingsProfile');await tap('#editProfile');await tap('#avatarChoices button:nth-child(3)');},7);await beat('Close the panel when you are ready to play.',async()=>{await tap('#saveProfile');await tap('#closeProfile');},5);await end();
}
assert.equal(errors.length,0,JSON.stringify(errors));await fs.writeFile(root+section+'-capture.json',JSON.stringify({chapters,frames,errors},null,2));ws.close();
