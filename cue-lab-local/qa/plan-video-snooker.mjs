import fs from 'node:fs';
import {simulate,setTableProfile} from '../dist/physics.mjs';
import {snookerSpots} from '../dist/games.mjs';
import {contactPlan} from '../dist/coaching.mjs';
function valid(r,id){const pots=r.events.filter(e=>e.type==='pot');return r.events.filter(e=>e.type==='contact').length===1&&pots.length===1&&pots[0].ball===id&&!r.events.some(e=>e.type==='scratch');}
function candidates(st,id){
 setTableProfile('snooker');const b=st.objects.find(b=>b.id===id),list=[];
 for(let pk=0;pk<6;pk++){const c=contactPlan(st.cue,b,pk);if(!c?.reachable)continue;
 for(const power of [18,25,35,45,55])for(const d of [0,-.3,.3,-.7,.7]){
 const angle=c.aim+d,top=id===20?-1.2:0,r=simulate({...st,angle,power,top,side:0,record:false});
 if(valid(r,id)&&r.events.find(e=>e.type==='contact'&&e.balls.includes(0))?.balls.includes(id))list.push({...st,angle,power,top,side:0,expected:id,title:'Clear the colours',result:r,pocket:pk});
 }}
 return list.sort((a,b)=>a.result.duration-b.result.duration);
}

function clean(b){return {id:b.id,x:b.x,y:b.y,active:b.active};}
const order=[1,21,16,17,18,19,20,21];let attempts=0;
function solve(st,index){if(index===order.length)return [];if(++attempts>1500)throw Error('Search budget');for(const c of candidates(st,order[index]).slice(0,10)){const next={...st,cue:clean(c.result.end[0]),objects:c.result.end.slice(1).map(clean).filter(b=>b.active)};if(index===1)next.objects.push({id:21,...snookerSpots()[21],active:true});const rest=solve(next,index+1);if(rest)return[c,...rest];}return null;}
setTableProfile('snooker');const state={game:'snooker',cue:{id:0,x:270,y:130,active:true},objects:[{id:1,x:300,y:145,active:true},...Object.entries(snookerSpots()).map(([id,p])=>({id:+id,...p,active:true}))],top:0,side:0};
const shots=solve(state,0);if(!shots)throw Error('No clearance');fs.writeFileSync('cue-lab-local/tutorial-work/current/snooker-shots.json',JSON.stringify(shots,null,2));console.log(shots.map(s=>({ball:s.expected,power:s.power,pot:s.result.events.find(e=>e.type==='pot').t,duration:s.result.duration})),attempts);
