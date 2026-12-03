import fs from 'node:fs';
import {simulate,setTableProfile} from '../dist/physics.mjs';
import {contactPlan} from '../dist/coaching.mjs';
import {bankPlan} from '../dist/planning.mjs';
setTableProfile('eight');
const old=JSON.parse(fs.readFileSync('cue-lab-local/tutorial-work/lessons.json'));
const valid=(r,id)=>r.end[0].active&&r.events.some(e=>e.type==='pot'&&e.ball===id);
const shots=[];
for(const name of ['follow-centre','draw-centre','english-right']){
 const s=structuredClone(old.find(s=>s.name===name));s.game='eight';let found;
 for(const p of [s.power,s.power+3,s.power-3,25,35,45]){for(let k=0;k<101;k++){const angle=s.angle+(k%2?1:-1)*Math.ceil(k/2)*.05,r=simulate({...s,power:p,angle,record:false});if(valid(r,1)){found={...s,power:p,angle,result:r};break;}}if(found)break;}
 if(!found)throw Error('No shot '+name);
 const next={cue:found.result.end[0],objects:found.result.end.slice(1),top:0,side:0};let nextFound;
 for(let pk=0;pk<6&&!nextFound;pk++){const plan=contactPlan(next.cue,next.objects.find(b=>b.id===2),pk);if(!plan?.reachable)continue;for(const p of [18,25,35,45,55]){for(let k=0;k<41;k++){const angle=plan.aim+(k%2?1:-1)*Math.ceil(k/2)*.1,r=simulate({...next,angle,power:p,record:false});if(valid(r,2)){nextFound={angle,power:p,pocket:pk,result:r};break;}}if(nextFound)break;}}
 if(!nextFound)throw Error('No next pot '+name);found.next=nextFound;shots.push(found);
}
const s=JSON.parse(fs.readFileSync('design-preview/red-black-showcase/bank-shot.json'));delete s.result;let bank;
const base=bankPlan(s.cue,s.objects[0],2,'bottom');
for(const p of [38,35,40,45,50,55,60]){for(let k=0;k<161;k++){const angle=base.angle+(k%2?1:-1)*Math.ceil(k/2)*.05,r=simulate({...s,angle,power:p,record:false});if(valid(r,1)&&r.events.some(e=>e.type==='rail'&&e.ball===1&&!e.jaw)&&r.events.some(e=>e.type==='pot'&&e.ball===1&&e.pocket===2)){bank={...s,name:'bank',angle,power:p,result:r};break;}}if(bank)break;}
if(!bank)throw Error('Bank missing');shots.push(bank);
fs.writeFileSync('cue-lab-local/tutorial-work/current/pool-shots.json',JSON.stringify(shots));console.log(shots.map(s=>({name:s.name,power:s.power,angle:s.angle,duration:s.result.duration,next:s.next?.power})));
