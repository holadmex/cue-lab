import fs from 'node:fs';
import {simulate,setTableProfile,pockets} from '../dist/physics.mjs';
import {contactPlan} from '../dist/coaching.mjs';
import {bankPlan} from '../dist/planning.mjs';
setTableProfile('eight');
const old=JSON.parse(fs.readFileSync('cue-lab-local/tutorial-work/lessons.json'));
const valid=(r,id)=>!r.events.some(e=>e.type==='scratch')&&r.events.filter(e=>e.type==='contact').length===1&&r.events.filter(e=>e.type==='pot').length===1&&r.events.some(e=>e.type==='pot'&&e.ball===id);
// Pick the most natural, direct, straightest clean pot for Ball 2 (never taking an awkward cross-table cut
// to pocket 0 when a direct straight shot into the natural pocket in front of the cue ball exists!).
function bestNextPot(next){
 const b2=next.objects.find(b=>b.id===2);
 const candidates=[];
 for(let pk=0;pk<6;pk++){
  const plan=contactPlan(next.cue,b2,pk);
  if(!plan?.reachable)continue;
  const [px,py]=pockets[pk];
  const vx=b2.x-next.cue.x,vy=b2.y-next.cue.y,vl=Math.hypot(vx,vy)||1;
  const wx=px-b2.x,wy=py-b2.y,wl=Math.hypot(wx,wy)||1;
  const cos=Math.max(-1,Math.min(1,(vx*wx+vy*wy)/(vl*wl)));
  const cutDeg=Math.acos(cos)*180/Math.PI;
  if(cutDeg>55)continue;
  candidates.push({pk,plan,cutDeg,dist:wl,score:cutDeg*3.0+wl*0.22});
 }
 candidates.sort((a,b)=>a.score-b.score);
 for(const c of candidates){
  for(const p of [22,28,35,42,18,50]){
   for(let k=0;k<41;k++){
    const angle=c.plan.aim+(k%2?1:-1)*Math.ceil(k/2)*.1;
    const r=simulate({...next,angle,power:p,record:false});
    if(valid(r,2))return {angle,power:p,pocket:c.pk,cutDeg:Math.round(c.cutDeg*10)/10,dist:Math.round(c.dist),result:r};
   }
  }
 }
 return null;
}

const shots=[];
for(const name of ['follow-centre','draw-centre','english-right']){
 const s=structuredClone(old.find(s=>s.name===name));s.game='eight';let best=null;
 // Evaluate a few nearby speeds on shot 1 too, preferring clean pot + the straightest, most natural direct shot on ball 2!
 for(const p of [s.power,s.power+3,s.power-3,s.power+6,s.power-6,25,35,45]){
  for(let k=0;k<81;k++){
   const angle=s.angle+(k%2?1:-1)*Math.ceil(k/2)*.05;
   const r=simulate({...s,power:p,angle,record:false});
   if(!valid(r,1))continue;
   const next={cue:r.end[0],objects:r.end.slice(1),top:0,side:0};
   const nf=bestNextPot(next);
   if(!nf)continue;
   const score=nf.cutDeg*3.0+nf.dist*0.22+Math.abs(p-s.power)*0.6;
   if(!best||score<best.score)best={score,shot:{...s,power:p,angle,result:r,next:nf}};
   break;
  }
 }
 if(!best)throw Error('No shot '+name);
 shots.push(best.shot);
}
const s=JSON.parse(fs.readFileSync('design-preview/red-black-showcase/bank-shot.json'));delete s.result;let bank;
const base=bankPlan(s.cue,s.objects[0],2,'bottom');
for(const p of [38,35,40,45,50,55,60]){for(let k=0;k<161;k++){const angle=base.angle+(k%2?1:-1)*Math.ceil(k/2)*.05,r=simulate({...s,angle,power:p,record:false});if(valid(r,1)&&r.events.some(e=>e.type==='rail'&&e.ball===1&&!e.jaw)&&r.events.some(e=>e.type==='pot'&&e.ball===1&&e.pocket===2)){bank={...s,name:'bank',angle,power:p,result:r};break;}}if(bank)break;}
if(!bank)throw Error('Bank missing');shots.push(bank);
fs.writeFileSync('cue-lab-local/tutorial-work/current/pool-shots.json',JSON.stringify(shots));
console.log(shots.map(s=>({name:s.name,p1:s.power,cueEnd:s.result?.end?.[0]?[Math.round(s.result.end[0].x),Math.round(s.result.end[0].y)]:null,b2:s.objects?.[1]?[Math.round(s.objects[1].x),Math.round(s.objects[1].y)]:null,nextPocket:s.next?.pocket,nextCutDeg:s.next?.cutDeg,nextDist:s.next?.dist,nextP:s.next?.power})));
