// The live aim guide (while the stick turns) stops the simulation early (guideUntil). It must draw exactly
// what the full simulation draws: the same ball or cushion, the same object-ball line and the same white line,
// for every cue's line length on the full and the medium board, and it must be much cheaper.
import test from 'node:test';import assert from 'node:assert/strict';
import {simulate,setTableProfile} from '../dist/physics.mjs';
import * as P from '../dist/physics.mjs';
import {aimHitAt,objectGuideLine,cueDeflectionLine,guideUntil} from '../dist/guide.mjs';
import {LINES,SNOOKER_LENGTH} from './guide-check.mjs';
// Same drawing: the same points to within 0.01 table units (far below a pixel; the cut of a line to its length
// is interpolated from neighbouring path points).
const flat=v=>Array.isArray(v)?v.flatMap(flat):[v];
const same=(a,b)=>{const x=flat(a),y=flat(b);return x.length===y.length&&x.every((v,i)=>typeof v==='number'&&typeof y[i]==='number'?Math.abs(v-y[i])<.01:v===y[i]);};
test('live guide draws exactly what the full simulation draws, and runs far shorter',()=>{
 const bad=[];let fullT=0,liveT=0,shots=0;
 for(const game of ['eight','snooker']){setTableProfile(game);const {R,W,H}=P;const scale=W/SNOOKER_LENGTH*(game==='snooker'?1:224/224);
  let seed=game==='eight'?5:9;const rnd=()=>(seed=(seed*16807)%2147483647)/2147483647;
  for(let n=0;n<90;n++){
   const objs=[];const N=3+Math.floor(rnd()*8);for(let i=1;i<=N;i++){let b,k=0;do{const rail=rnd()<.35;b={id:i,x:R+rnd()*(W-2*R),y:R+rnd()*(H-2*R),active:true};if(rail){const s=Math.floor(rnd()*4);if(s===0)b.y=R+rnd()*.3;else if(s===1)b.y=H-R-rnd()*.3;else if(s===2)b.x=R+rnd()*.3;else b.x=W-R-rnd()*.3;}}while(objs.some(o=>Math.hypot(o.x-b.x,o.y-b.y)<2.1*R)&&++k<40);objs.push(b);}
   let cue;do cue={x:R+rnd()*(W-2*R),y:R+rnd()*(H-2*R)};while(objs.some(o=>Math.hypot(o.x-cue.x,o.y-cue.y)<2.1*R));
   const t=objs[Math.floor(rnd()*objs.length)],angle=Math.atan2(t.y-cue.y,t.x-cue.x)*180/Math.PI+(rnd()-.5)*14,power=8+rnd()*85,spin={top:(rnd()-.5)*2,side:(rnd()-.5)*1.5};
   const base={cue:{...cue},objects:objs.map(o=>({...o})),angle,power,...spin,game,track:true};
   const full=simulate(base);full.aim=angle;
   for(const board of [1,.65])for(const k of [0,1,2]){
    const objLen=LINES[k]*(game==='snooker'?W/SNOOKER_LENGTH:1)*board*(game==='snooker'?1:1),whiteLen=[6,11,18][k]*board;
    const live=simulate({...base,cue:{...cue},objects:objs.map(o=>({...o})),until:guideUntil(objLen,whiteLen)});live.aim=angle;shots++;
    fullT+=full.duration;liveT+=live.duration;
    const a=aimHitAt(cue,angle,objs,full),b=aimHitAt(cue,angle,objs,live);
    if(!same([a.x,a.y,a.hit?.id,a.none],[b.x,b.y,b.hit?.id,b.none])){bad.push(`${game} #${n} aim differs`);continue;}
    if(!a.hit)continue;
    const g1=objectGuideLine(full,a.hit,a,objLen,angle).points,g2=objectGuideLine(live,b.hit,b,objLen,angle).points;
    if(!same(g1,g2))bad.push(`${game} #${n} cue ${k} board ${board}: object line differs`);
    const w1=cueDeflectionLine(full,a,a.hit,angle,whiteLen),w2=cueDeflectionLine(live,b,b.hit,angle,whiteLen);
    if(!same(w1,w2))bad.push(`${game} #${n} cue ${k} board ${board}: white line differs`);}}}
 assert.deepEqual(bad.slice(0,6),[],bad.length+' of '+shots+' differ');
 console.log(`live guide: ${shots} shots, ${(100*liveT/fullT).toFixed(0)}% of the full simulated time`);assert.ok(liveT<fullT*.6,`live runs ${(100*liveT/fullT).toFixed(0)}% of the full simulated time`);
 console.log(`live guide: ${shots} shots, ${(100*liveT/fullT).toFixed(0)}% of the full simulated time`);
});
// With the Bank guide on, the early stop also waits for the struck ball's bank route: the drawn bank line
// (straightBankPath) must match the full simulation's.
import {straightBankPath} from '../dist/guide.mjs';
test('live bank guide draws the same bank line as the full simulation',()=>{
 const bad=[];let n=0;
 for(const game of ['eight','snooker']){setTableProfile(game);const {R,W,H}=P;let seed=game==='eight'?21:33;const rnd=()=>(seed=(seed*16807)%2147483647)/2147483647;
  for(let k=0;k<120;k++){
   const b={id:1,x:R+5+rnd()*(W-2*R-10),y:R+5+rnd()*(H-2*R-10),active:true};let cue;do cue={x:R+rnd()*(W-2*R),y:R+rnd()*(H-2*R)};while(Math.hypot(cue.x-b.x,cue.y-b.y)<3*R);
   const angle=Math.atan2(b.y-cue.y,b.x-cue.x)*180/Math.PI+(rnd()-.5)*12,power=30+rnd()*60;
   const base={cue:{...cue},objects:[{...b}],angle,power,top:0,side:0,game,track:true};
   const full=simulate(base);full.aim=angle;const live=simulate({...base,cue:{...cue},objects:[{...b}],until:guideUntil(14,6,true)});live.aim=angle;
   // The app draws the bank route only for the ball the aim guide shows being hit.
   if(aimHitAt(cue,angle,[b],full).hit?.id!==1)continue;
   const p1=straightBankPath(full,1),p2=straightBankPath(live,1);n++;
   if(!same(p1,p2))bad.push(`${game} #${k}: ${JSON.stringify(p1).slice(0,120)} vs ${JSON.stringify(p2).slice(0,120)}`);}}
 assert.deepEqual(bad.slice(0,4),[],bad.length+' of '+n+' bank lines differ');
});
