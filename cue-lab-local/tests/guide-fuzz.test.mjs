// Property tests for the aim guide, checked against an INDEPENDENT reference: the physics recorded at
// every sub-step (simulate({fine:true})), not the event data the guide itself reads.
// Random tables in all four games, including balls frozen to cushions, touching clusters, pocket shots
// and full power. A sabotage run proves the checks fail on a broken guide.
import test from 'node:test';
import assert from 'node:assert/strict';
import {simulate,setTableProfile,R,W,H,pockets,cornerHole,sideHole} from '../dist/physics.mjs';
import {aimHitAt,objectGuideLine,cueDeflectionLine,straightBankPath} from '../dist/guide.mjs';
import {makeRack} from '../dist/games.mjs';

import {SNOOKER_LENGTH,LINES,CUES,TOL,sim,describe,len,deg,onFelt,checkShot} from './guide-check.mjs';
const N=+process.env.GUIDE_CASES||700;
function rng(seed){return()=>{seed=(seed*1664525+1013904223)>>>0;return seed/2**32;};}
function table(game,rnd){
 setTableProfile(game);const balls=[];const free=(x,y)=>x>=R&&x<=W-R&&y>=R&&y<=H-R&&balls.every(b=>Math.hypot(b.x-x,b.y-y)>=2*R);
 const place=(id,near)=>{for(let k=0;k<500;k++){let x,y;const m=rnd();
  if(near&&m<.4){const a=rnd()*Math.PI*2,d=2*R+(rnd()<.4?rnd()*.02:rnd()*R*.6);x=near.x+Math.cos(a)*d;y=near.y+Math.sin(a)*d;}        // touching / close cluster
  else if(m<.65){const side=Math.floor(rnd()*4),off=R+(rnd()<.35?rnd()*.03:rnd()*R*1.5);x=side===0?off:side===1?W-off:R+rnd()*(W-2*R);y=side===2?off:side===3?H-off:R+rnd()*(H-2*R);} // frozen / near cushion
  else{x=R+rnd()*(W-2*R);y=R+rnd()*(H-2*R);}
  if(free(x,y)){const b={id,x,y,active:true};balls.push(b);return b;}}return null;};
 const kind=rnd();
 if(kind<.05){const r=makeRack(game,rnd);return {cue:{...r.cue,id:0,active:true},objects:r.objects};} // a full rack
 let cue;if(kind<.13){const top=rnd()<.5;cue={id:0,x:W/2+(rnd()-.5)*3,y:top?R-rnd()*.25:H-R+rnd()*.25,active:true};balls.push(cue);} // white resting in a side-pocket mouth (any deeper and it has dropped: the middle pockets take a ball that is about half over the hole)
 else cue=place(0);const ids=game==='snooker'?[1,2,3,16,17,18,19]:[1,2,3,8,9,10,11],objects=[];const n=1+Math.floor(rnd()*6);
 for(let i=0;i<n;i++){const b=place(ids[i],objects.length&&rnd()<.5?objects[Math.floor(rnd()*objects.length)]:null);if(b)objects.push(b);}
 if(rnd()<.2)objects.push({id:game==='snooker'?20:12,x:0,y:0,active:false}); // a potted ball still in the list
 return {cue:{...cue,id:0},objects};
}
// Aim: a pot into a random pocket, a random cut on a ball, or anywhere.
function aimAngle(t,rnd){const live=t.objects.filter(b=>b.active!==false),o=live[Math.floor(rnd()*live.length)];const m=rnd();if(m<.1||!o)return rnd()*360;
 let dir;if(m<.45){const p=pockets[Math.floor(rnd()*6)];dir=Math.atan2(p[1]-o.y,p[0]-o.x);}else dir=Math.atan2(o.y-t.cue.y,o.x-t.cue.x)+(rnd()*2-1)*Math.PI*.42;
 const gx=o.x-Math.cos(dir)*2*R,gy=o.y-Math.sin(dir)*2*R;return Math.atan2(gy-t.cue.y,gx-t.cue.x)*180/Math.PI;}
const games=['eight','uk','nine','snooker'];
function makeCases(seed,n){const rnd=rng(seed),out=[];for(let i=0;i<n;i++){const game=games[i%4],t=table(game,rnd);if(!t.objects.length)continue;
 out.push({game,...t,angle:aimAngle(t,rnd),power:rnd()<.1?.5+rnd()*2.5:3+rnd()*97,top:rnd()<.5?(rnd()*2-1)*2:0,side:rnd()<.3?(rnd()*2-1)*2:0});}return out;}
const cases=makeCases(+(process.env.GUIDE_SEED||20261127),N);
// As the app runs it (track:true); the reference run (fine:true) records every sub-step in its frames instead.
test('aim line, ghost ball, object line and white line agree with the physics',()=>{
 const bad=[];let checked=0,long=0;
 for(const c of cases){const r=checkShot(c);checked+=r.checked;long+=r.long||0;for(const m of r.bad)bad.push([m,describe(c)]);}
 if(process.env.GUIDE_REPORT){const kinds={};for(const [m] of bad){const k=m.replace(/^(oak|carbon|diamond): /,'').replace(/[-\d.]+/g,'#').slice(0,40);kinds[k]=(kinds[k]||0)+1;}console.log(kinds);const seen=new Set();for(const [m,d] of bad){const k=m.replace(/^(oak|carbon|diamond): /,'').replace(/[-\d.]+/g,'#').slice(0,40);if(seen.has(k))continue;seen.add(k);console.log('EX',m,'\n',d);}}
 assert.ok(checked>N*.55,'too few shots hit a ball: '+checked);assert.ok(long>checked*.5,'too few long lines checked: '+long);
 assert.deepEqual(bad.slice(0,4),[],`${bad.length} problems in ${checked} shots`);
});
test('the ball the aim shows is the ball the white really hits first',()=>{
 // Three rules, none borrowed from the guide: a shown ball is the first ball the white touches; a shown cushion
 // means the white really touches a cushion before any ball; a white that touches a ball before any cushion
 // must have that ball shown. (A white brushing the rail on its way to a ball may show the ball: rule 1 holds.)
 const bad=[];for(const c of cases){const r=sim(c,false),ah=aimHitAt(c.cue,c.angle,c.objects,r),ball=r.events.find(e=>e.type==='contact'&&e.balls.includes(0)),rail=r.events.find(e=>e.type==='rail'&&e.ball===0);
  const realBall=ball?ball.balls.find(b=>b!==0):null,railFirst=rail&&(!ball||rail.t<ball.t);
  // A soft shot that stops before the ball still shows the ball it is aimed at (power is set separately).
  const rest=r.end[0],short=!ball&&rest.active&&Math.hypot(rest.x-c.cue.x,rest.y-c.cue.y)<Math.hypot(ah.x-c.cue.x,ah.y-c.cue.y)-.1&&(!rail||Math.hypot(rail.bx-c.cue.x,rail.by-c.cue.y)>Math.hypot(rest.x-c.cue.x,rest.y-c.cue.y)-.5);
  if(ah.hit&&ah.hit.id!==realBall&&!short)bad.push([`shows ball ${ah.hit.id}, the white's first ball is ${realBall??'none'}`,describe(c)]);
  if(!ah.hit&&(ball||rail)&&!railFirst)bad.push([`shows the cushion, the white touches ball ${realBall} first`,describe(c)]);
  if(ball&&!railFirst&&!ah.hit)bad.push([`ball ${realBall} touched before any cushion but not shown`,describe(c)]);
  // Away from cushions, plain geometry alone (no simulation) must name the same ball: the white goes straight.
  const g=aimHitAt(c.cue,c.angle,c.objects),inside=p=>p.x>2*R&&p.x<W-2*R&&p.y>2*R&&p.y<H-2*R;if(g.hit&&inside(c.cue)&&inside(g)&&inside(g.hit)&&realBall!==g.hit.id&&!short)bad.push([`geometry shows ${g.hit.id}, white meets ${realBall??'cushion'}`,describe(c)]);}
 assert.deepEqual(bad.slice(0,4),[],`${bad.length} of ${cases.length}`);
});
test('a stale simulation (aim moved since) is never used: plain geometry instead',()=>{
 for(const c of cases.slice(0,200)){const r=sim(c,false),ah=aimHitAt(c.cue,c.angle,c.objects,r);if(!ah.hit)continue;
  const g=objectGuideLine(r,ah.hit,ah,20,c.angle+.5),u=[ah.hit.x-ah.x,ah.hit.y-ah.y];assert.equal(g.points.length,2);assert.ok(deg([g.points[1][0]-g.points[0][0],g.points[1][1]-g.points[0][1]],u)<1e-3||len(g.points)<1e-9);for(const q of g.points)assert.ok(onFelt(q),'plain line off the felt '+JSON.stringify(q));
  const stale=aimHitAt(c.cue,c.angle,c.objects,{...r,aim:c.angle+.5});const plain=aimHitAt(c.cue,c.angle,c.objects);assert.deepEqual([stale.x,stale.y,stale.hit?.id],[plain.x,plain.y,plain.hit?.id]);}
});
test('a white resting in a pocket mouth never gets a line behind it',()=>{
 setTableProfile('eight');for(const cue of [{x:114.55,y:-2.97},{x:-1,y:-1},{x:W+.8,y:H+.5}])for(let a=0;a<360;a+=15){const h=aimHitAt({...cue,id:0},a,[]),ahead=(h.x-cue.x)*Math.cos(a*Math.PI/180)+(h.y-cue.y)*Math.sin(a*Math.PI/180);assert.ok(ahead>=-1e-9,`behind at ${a}`);}
});
test('bank line: straight legs that only turn at a cushion or a pocket jaw',()=>{
 const bad=[];let checked=0;
 for(const c of cases){const r=sim(c,false),ah=aimHitAt(c.cue,c.angle,c.objects,r);if(!ah.hit)continue;const p=straightBankPath(r,ah.hit.id);if(p.length<2)continue;checked++;
  const jaws=r.events.filter(e=>e.type==='rail'&&e.ball===ah.hit.id&&e.jaw).map(e=>[e.x+e.nx*R,e.y+e.ny*R]);
  if(p.some(q=>!q.every(Number.isFinite)))bad.push(['NaN',describe(c)]);if(p.length>5)bad.push([p.length+' points',describe(c)]); // start, up to 3 cushions (a 3-cushion pot), end
  for(let k=1;k<p.length-1;k++){const q=p[k],d=Math.min(q[0]-R,W-R-q[0],q[1]-R,H-R-q[1]);if(Math.abs(d)>.8&&!jaws.some(j=>Math.hypot(j[0]-q[0],j[1]-q[1])<.01))bad.push([`turns ${d.toFixed(2)} away from a cushion`,describe(c)]);}}
 assert.ok(checked>150,'too few: '+checked);assert.deepEqual(bad.slice(0,3),[],`${bad.length} problems in ${checked} paths`);
});
test('sabotage: the checks fail on broken guides (they cannot pass by accident)',()=>{
 const sample=cases.slice(0,160);const fails=line=>sample.reduce((n,c)=>n+checkShot(c,line).bad.length,0);
 assert.ok(fails((r,h)=>({points:[[h.x,h.y],[h.x,h.y]],dir:[1,0]}))>20,'zero-length lines not caught');
 assert.ok(fails((r,h,e)=>{const u=[h.x-e.x,h.y-e.y],d=Math.hypot(...u);return {points:[[h.x,h.y],[h.x+u[0]/d*.45,h.y+u[1]/d*.45]],dir:[u[0]/d,u[1]/d]};})>20,'tiny lines not caught');
 assert.ok(fails((r,h,e,L,a)=>{const g=objectGuideLine(r,h,e,L,a);return {...g,points:g.points.length===2?[g.points[0],[g.points[0][0]+(g.points[1][0]-g.points[0][0])*.7,g.points[0][1]+(g.points[1][1]-g.points[0][1])*.7]]:g.points};})>20,'30% short lines not caught');
 assert.ok(fails((r,h,e,L)=>{const u=[h.x-e.x,h.y-e.y],d=Math.hypot(...u);return {points:[[h.x,h.y],[h.x+u[0]/d*L,h.y+u[1]/d*L]],dir:[u[0]/d,u[1]/d]};})>20,'plain geometry at full length not caught');
 const turn=(p,deg)=>{const a=deg*Math.PI/180,c=Math.cos(a),s=Math.sin(a);return p.map((q,i)=>i?[p[0][0]+(q[0]-p[0][0])*c-(q[1]-p[0][1])*s,p[0][1]+(q[0]-p[0][0])*s+(q[1]-p[0][1])*c]:q);};
 assert.ok(fails((r,h,e,L,a)=>{const g=objectGuideLine(r,h,e,L,a);return {points:turn(g.points,2)};})>20,'object line turned 2 degrees not caught');
 const failsW=white=>sample.reduce((n,c)=>n+checkShot(c,objectGuideLine,white).bad.length,0),failsA=aim=>sample.reduce((n,c)=>n+checkShot(c,objectGuideLine,cueDeflectionLine,aim).bad.length,0);
 assert.ok(failsW(()=>null)>20,'missing white line not caught');
 assert.ok(failsW((r,e,h,a,l)=>{const w=cueDeflectionLine(r,e,h,a,l);return w&&turn(w,5);})>20,'white line turned 5 degrees not caught');
 assert.ok(failsW((r,e,h,a,l)=>{const w=cueDeflectionLine(r,e,h,a,l);return w&&[w[0],[(w[0][0]+w[1][0])/2,(w[0][1]+w[1][1])/2]];})>20,'white line cut in half not caught');
 assert.ok(failsA((cue,a,o,r)=>{const g=aimHitAt(cue,a,o,r),u=[Math.cos(a*Math.PI/180),Math.sin(a*Math.PI/180)];return {...g,x:g.x-u[0]*2,y:g.y-u[1]*2};})>20,'ghost ball 2 short not caught');
});
test('smooth while aiming: near-rail cuts only jump where the real outcome changes',()=>{
 // Object ball near a cushion, cut along it towards a pocket (where cushion brushes used to make the line snap).
 const setups=[[170,1.0,110,40,2],[170,.3,120,45,2],[60,-2,110,70,3],[-.6,70,180,30,5],[85,1.5,40,50,1]];
 setTableProfile('eight');const scale=W/SNOOKER_LENGTH,bad=[]; // pool lengths, as the app draws them
 // A snap stays one big jump however finely the aim is sampled; a slide splits into small steps.
 let endAt=null;const snaps=(a1,a2,k)=>{const pts=[];for(let i=0;i<=8;i++)pts.push(endAt(a1+(a2-a1)*i/8,k));let big=0;for(let i=1;i<pts.length;i++)if(pts[i]&&pts[i-1])big=Math.max(big,Math.hypot(pts[i][0]-pts[i-1][0],pts[i][1]-pts[i-1][1]));const whole=Math.hypot(pts[8][0]-pts[0][0],pts[8][1]-pts[0][1]);return big>.6*whole;};
 for(const [ox,oy,cx,cy,pk] of setups){const o={x:ox<0?W-R+ox:ox,y:oy<0?H-R+oy:oy<5?R+oy:oy},cue={x:cx,y:cy,id:0},p=pockets[pk],base=Math.atan2(p[1]-o.y,p[0]-o.x),a0=Math.atan2(o.y-Math.sin(base)*2*R-cue.y,o.x-Math.cos(base)*2*R-cue.x)*180/Math.PI;
  endAt=(angle,k)=>{const objects=[{id:1,...o,active:true}];setTableProfile('eight');const r=simulate({cue:{...cue},objects:structuredClone(objects),angle,power:35,top:0,side:0,game:'eight',track:true});r.aim=angle;const ah=aimHitAt(cue,angle,objects,r);return ah.hit?objectGuideLine(r,ah.hit,ah,[14,32.5,65][k]*scale,angle).points.at(-1):null;};
  let prev=null;for(let d=-1.5;d<=1.5001;d+=.02){const angle=a0+d,objects=[{id:1,...o,active:true}];setTableProfile('eight');const r=simulate({cue:{...cue},objects:structuredClone(objects),angle,power:35,top:0,side:0,game:'eight',track:true});r.aim=angle;const ah=aimHitAt(cue,angle,objects,r);if(!ah.hit){prev=null;continue;}
   // The ball's outcome: its next events (which cushion side, which ball, which pocket).
   const sig=r.events.filter(e=>e.t>0&&(e.ball===1||(e.type==='contact'&&e.balls.includes(1)))).slice(1,4).map(e=>e.type+(e.type==='rail'?(e.jaw?'J':'')+(Math.abs(e.nx)>Math.abs(e.ny)?(e.nx>0?'L':'R'):(e.ny>0?'T':'B')):e.type==='pot'?e.pocket:e.balls.join())).join(' ');
   const ends=[14,32.5,65].map(v=>objectGuideLine(r,ah.hit,ah,v*scale,angle).points.at(-1));
   // Where the ball first touches a cushion: on a shallow cut it slides along the rail quickly as the aim moves,
   // and the line rightly slides with it. A snap is the line moving much more than that real point.
   const touch=r.events.find(e=>e.type==='rail'&&e.ball===1),tp=touch?[touch.bx,touch.by]:null;
   if(prev)ends.forEach((q,k)=>{const j=Math.hypot(q[0]-prev.ends[k][0],q[1]-prev.ends[k][1]),slide=tp&&prev.tp?Math.hypot(tp[0]-prev.tp[0],tp[1]-prev.tp[1]):0;if(j>2.5+slide&&sig===prev.sig&&snaps(prev.angle,angle,k))bad.push(`${['oak','carbon','diamond'][k]} jumps ${j.toFixed(2)} at ${d.toFixed(2)}° with the same outcome (${sig}) · setup ${[ox,oy,cx,cy,pk]}`);});
   prev={ends,sig,tp,angle};}}
 assert.deepEqual(bad.slice(0,4),[],bad.length+' jumps');
});
test('white and object ball on the same cushion: no guide when aimed into its own cushion, else the ball the white really reaches',()=>{
 const bad=[];
 for(const game of ['eight','snooker'])for(const side of ['top','bottom','left','right'])for(const [wGap,oGap] of [[0,0],[.5,0],[0,.5],[1,.3]])for(const d of [-2,-1,-.5,-.2,-.1,0,.1,.5,1]){
  setTableProfile(game);const along=(t,g)=>side==='top'?{x:t,y:R+g}:side==='bottom'?{x:t,y:H-R-g}:side==='left'?{x:R+g,y:t}:{x:W-R-g,y:t};
  const span=side==='top'||side==='bottom'?W:H,cue={...along(span*.25,wGap),id:0},obj={id:1,...along(span*.62,oGap),active:true};
  const angle=Math.atan2(obj.y-cue.y,obj.x-cue.x)*180/Math.PI+d;
  const r=simulate({cue:{...cue},objects:[{...obj}],angle,power:40,top:0,side:0,game,track:true});r.aim=angle;
  const ah=aimHitAt(cue,angle,[obj],r),c=r.events.find(e=>e.type==='contact'&&e.balls.includes(0)),railsBefore=r.events.filter(e=>e.type==='rail'&&e.ball===0&&(!c||e.t<c.t)).length;
  // The white touching the cushion and aimed into it: no guide at all (8 Ball Pool behaviour).
  const n=side==='top'?[0,-1]:side==='bottom'?[0,1]:side==='left'?[-1,0]:[1,0],a=angle*Math.PI/180,into=wGap<=.2&&Math.cos(a)*n[0]+Math.sin(a)*n[1]>1e-3;
  if(into){if(!ah.none)bad.push(`${game} ${side} gaps ${wGap}/${oGap} aim ${d}°: aimed into its own cushion but a guide shows`);continue;}
  if(ah.none){bad.push(`${game} ${side} gaps ${wGap}/${oGap} aim ${d}°: guide hidden though not aimed into its own cushion`);continue;}
  // The white reaches the ball without touching a cushion first: the guide must show that ball. (Off a cushion
  // first it is a cushion shot: the aim line may stop at the cushion; cushion shots are the bank guide's job.)
  if(c&&railsBefore===0&&!ah.hit)bad.push(`${game} ${side} gaps ${wGap}/${oGap} aim ${d}°: shows the cushion, white reaches the ball`);
  if(ah.hit&&c){const w=c.pos[0];if(Math.hypot(ah.x-w[0],ah.y-w[1])>1)bad.push(`${game} ${side} gaps ${wGap}/${oGap} aim ${d}°: ghost ${Math.hypot(ah.x-w[0],ah.y-w[1]).toFixed(2)} from the real contact`);}
  if(ah.hit&&!c)bad.push(`${game} ${side} aim ${d}°: shows a ball the white never reaches`);}
 assert.deepEqual(bad.slice(0,5),[],bad.length+' problems');
});
