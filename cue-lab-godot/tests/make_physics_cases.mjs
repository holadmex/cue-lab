// Builds shots, runs them through the current JS engine, writes inputs + results for the Godot port to match.
import {simulate,setTableProfile} from '../../cue-lab-local/dist/physics.mjs';
import fs from 'fs';
let seed=11;const rnd=()=>{seed=(seed*16807)%2147483647;return seed/2147483647;};
function rack(game){setTableProfile(game);const W=game==='snooker'?356.9:224,H=game==='snooker'?177.8:112,R=game==='snooker'?3.35:3.1;const out=[];let id=1;
 for(let r=0;r<5;r++)for(let j=0;j<=r;j++)out.push({id:id++,x:W*.75+r*Math.sqrt(3)*R*1.001,y:H/2+(j-r/2)*2*R*1.001});return out;}
const cases=[];
// full breaks
for(const [x,y,ang,p] of [[56,56,0,100],[56,40,7.6,95],[60,70,-6,88]]){const objs=rack('eight');cases.push({game:'eight',cue:{x,y},objects:objs,angle:Math.atan2(56-y,224*.75-x)*180/Math.PI+ang*0,power:p,top:0,side:0});}
cases.push({game:'snooker',cue:{x:70,y:80},objects:rack('snooker'),angle:Math.atan2(88.9-80,356.9*.75-70)*180/Math.PI+.4,power:70,top:-.5,side:.3});
// random single/two ball shots with spin, near rails and pockets
for(let i=0;i<60;i++){const game='eight';const cue={x:20+rnd()*184,y:10+rnd()*92};const objs=[];const n=1+Math.floor(rnd()*4);for(let k=0;k<n;k++)objs.push({id:k+1,x:8+rnd()*208,y:6+rnd()*100});
 cases.push({game,cue,objects:objs,angle:rnd()*360-180,power:5+rnd()*90,top:(rnd()*4-2),side:(rnd()*4-2)});}
// shots straight at pockets / along rails (jaw)
for(const [cx,cy,ang,p,s] of [[30,4,0,40,0],[200,108,180,60,1],[112,20,-90,30,0],[112,90,90,80,-1],[10,30,-90,20,0],[214,80,90,70,.5]])cases.push({game:'eight',cue:{x:cx,y:cy},objects:[{id:1,x:150,y:56}],angle:ang,power:p,top:.5,side:s});
const results=cases.map(c=>{const r=simulate({...c,record:false});return {duration:r.duration,events:r.events.map(e=>[e.type,+e.t.toFixed(6)]),end:r.end.map(b=>[b.id,b.active,b.x,b.y,b.pocket??-1])};});
fs.writeFileSync(new URL('./physics_cases.json',import.meta.url),JSON.stringify({cases,results}));
console.log('cases',cases.length,'pots',results.reduce((s,r)=>s+r.events.filter(e=>e[0]==='pot'||e[0]==='scratch').length,0));
