import fs from 'node:fs';import {simulate,aimAtPocket,pockets} from '../dist/physics.mjs';
const prior=JSON.parse(fs.readFileSync('cue-lab-local/qa/position-base.json'));let seed=157;const random=()=>((seed=(Math.imul(seed,1664525)+1013904223)>>>0)/2**32);let lessons=[];
// Aim each spin variant so the first ball is potted under the current physics
// (spin and cut throw move the object ball slightly off the ghost-ball line).
const aimCache=new Map();function aimFor(base,power,spin){const key=[base.angle,power,spin.top,spin.side].join();if(aimCache.has(key))return aimCache.get(key);let best=base.angle;for(let k=0;k<=60;k++){const off=(k%2?1:-1)*Math.ceil(k/2)*.05,angle=base.angle+off,r=simulate({cue:base.cue,objects:base.objects,angle,power,...spin,record:false});if(r.end[0].active&&r.events.some(e=>e.type==='pot'&&e.ball===1&&e.pocket===base.pocket)){best=angle;break;}}aimCache.set(key,best);return best;}
for(const kind of ['follow','draw','english'])for(const old of prior[kind].shots){const base=prior[kind];let found;
for(let trial=0;trial<12000&&!found;trial++){
 const power=kind==='english'?25+Math.floor(random()*25):base.power,spin={top:old.top,side:old.side};const initial={cue:base.cue,objects:base.objects,angle:aimFor(base,power,spin),power,...spin};const first=simulate(initial);if(!first.end[0].active||!first.events.some(e=>e.type==='pot'&&e.ball===1))continue;
 const pocket=[0,2,3,5][Math.floor(random()*4)],p=pockets[pocket];const ball={id:2,x:30+random()*194,y:15+random()*97,active:true};const finish=first.end[0];const d=Math.hypot(ball.x-finish.x,ball.y-finish.y);if(d<18||d>95)continue;
 const dot=((ball.x-finish.x)*(p[0]-ball.x)+(ball.y-finish.y)*(p[1]-ball.y))/(d*Math.hypot(p[0]-ball.x,p[1]-ball.y));if(dot<(kind==='english'?.8:.92))continue;
 const full=simulate({...initial,objects:[...base.objects,ball]});if(!full.end[0].active||full.events.some(e=>e.type==='contact'&&e.balls.includes(2))||!full.events.some(e=>e.type==='pot'&&e.ball===1)||Math.hypot(full.end[0].x-finish.x,full.end[0].y-finish.y)>.1)continue;
 const nextPower=25+Math.floor(random()*15),nextAngle=aimAtPocket(finish,ball,pocket),next=simulate({cue:finish,objects:[ball],angle:nextAngle,power:nextPower});if(!next.end[0].active||!next.events.some(e=>e.type==='pot'&&e.ball===2&&e.pocket===pocket))continue;
 const neutral=simulate({...initial,objects:[...base.objects,ball],top:0,side:0});const n=neutral.end[0],nd=Math.hypot(ball.x-n.x,ball.y-n.y),neutralDot=((ball.x-n.x)*(p[0]-ball.x)+(ball.y-n.y)*(p[1]-ball.y))/(nd*Math.hypot(p[0]-ball.x,p[1]-ball.y));if(n.active&&dot-neutralDot<(kind==='english'?.025:.07))continue;
 found={name:kind+'-'+(old.side===0?'centre':old.side<0?'left':'right'),kind,...initial,objects:[...base.objects,ball],pocket:base.pocket,nextPocket:pocket,nextPower,nextAngle,finish:{x:finish.x,y:finish.y},cutDegrees:Math.acos(dot)*180/Math.PI,neutralCut:Math.acos(Math.max(-1,Math.min(1,neutralDot)))*180/Math.PI,duration:full.duration,nextDuration:next.duration};
}
if(!found)throw Error('No scenario '+kind+old.side);lessons.push(found);console.log(found.name,'cut',found.cutDegrees.toFixed(1),'neutral',found.neutralCut.toFixed(1));}
fs.writeFileSync('cue-lab-local/tutorial-work/lessons.json',JSON.stringify(lessons,null,2));
