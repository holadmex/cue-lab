// Exhaustive rail sweep (QA): object ball on or near every cushion, the white on the same rail, on other
// rails and out on the table, aimed from many directions with fine steps around straight and along the rail.
// Every shot is judged against the physics: the aim (shown ball / cushion / ghost), the object and white lines
// (independent fine-step reference, tests/guide-check.mjs) and smoothness between neighbouring aims.
// Usage: node qa/rail-sweep.mjs <game> <side> <out.json>   (game: eight|snooker, side: top|bottom|left|right)
import fs from 'node:fs/promises';
import {simulate,setTableProfile,R,W,H,pockets} from '../dist/physics.mjs';
import {aimHitAt,objectGuideLine} from '../dist/guide.mjs';
import {checkShot,describe,SNOOKER_LENGTH} from '../tests/guide-check.mjs';
const [game,side,out]=process.argv.slice(2);setTableProfile(game);
const horiz=side==='top'||side==='bottom',span=horiz?W:H;
// A point at fraction f along this cushion, g in from the cushion line (centre at R+g from the edge).
const onRail=(f,g)=>side==='top'?{x:f*W,y:R+g}:side==='bottom'?{x:f*W,y:H-R-g}:side==='left'?{x:R+g,y:f*H}:{x:W-R-g,y:f*H};
const inward=side==='top'?[0,1]:side==='bottom'?[0,-1]:side==='left'?[1,0]:[-1,0],alongDir=horiz?[1,0]:[0,1];
const fracs=horiz?[.06,.25,.45,.55,.75,.94]:[.1,.3,.5,.7,.9],gaps=[0,.3,1,2,R];
const free=(p,o)=>p.x>=R&&p.x<=W-R&&p.y>=R&&p.y<=H-R&&Math.hypot(p.x-o.x,p.y-o.y)>=2*R+.02;
const problems=[],stats={shots:0,shownBall:0,shownCushion:0,setups:0};
const scale=W/SNOOKER_LENGTH;
function judge(c,r){ // the three aim rules (none borrowed from the guide)
 const ah=aimHitAt(c.cue,c.angle,c.objects,r),ball=r.events.find(e=>e.type==='contact'&&e.balls.includes(0)),rail=r.events.find(e=>e.type==='rail'&&e.ball===0);
 const realBall=ball?ball.balls.find(b=>b!==0):null,railFirst=rail&&(!ball||rail.t<ball.t),rest=r.end[0];
 // The white meeting the cushion in the same instant as the ball: the contact is only defined to about a unit.
 const both=ball&&rail&&Math.abs(rail.t-ball.t)<1/240+1e-6;
 const short=!ball&&rest.active&&Math.hypot(rest.x-c.cue.x,rest.y-c.cue.y)<Math.hypot(ah.x-c.cue.x,ah.y-c.cue.y)-.1&&(!rail||Math.hypot(rail.bx-c.cue.x,rail.by-c.cue.y)>Math.hypot(rest.x-c.cue.x,rest.y-c.cue.y)-.5);
 const bad=[];
 if(ah.hit&&ah.hit.id!==realBall&&!short)bad.push(`shows ball ${ah.hit.id}, the white's first ball is ${realBall??'none'}`);
 if(!ah.hit&&ball&&!railFirst)bad.push(`shows the cushion, the white touches ball ${realBall} first`);
 // (In that instant the recorded position is before the cushion's correction; where the cushion puts the white counts too.)
 const gd=ah.hit&&ball?Math.min(Math.hypot(ah.x-ball.pos[0][0],ah.y-ball.pos[0][1]),both?Math.hypot(ah.x-rail.bx,ah.y-rail.by):Infinity):0;
 if(gd>(railFirst?1.2:both?1:.6))bad.push(`ghost ${gd.toFixed(2)} from where the white meets the ball`);
 if(![ah.x,ah.y].every(Number.isFinite))bad.push('NaN aim');
 return {ah,bad,realBall,railFirst};
}
for(const f of fracs)for(const g of gaps){
 const obj={id:1,...onRail(f,g),active:true};
 // White placements: same rail both ways (frozen, 0.5, 1 off), and out on the table from many directions.
 const whites=[];
 for(const dist of [-60,-25,-10,10,25,60])for(const wg of [0,.5,1]){const base=onRail(f,wg),p={x:base.x+alongDir[0]*dist,y:base.y+alongDir[1]*dist};whites.push(p);}
 for(const th of [3,8,15,30,45,60,75,90,105,120,135,150,165,172,177])for(const dist of [35,80]){const a=th*Math.PI/180,u=[alongDir[0]*Math.cos(a)+inward[0]*Math.sin(a),alongDir[1]*Math.cos(a)+inward[1]*Math.sin(a)];whites.push({x:obj.x+u[0]*dist,y:obj.y+u[1]*dist});}
 for(const w of whites){if(!free(w,obj))continue;stats.setups++;const cue={...w,id:0,active:true};
  const straight=Math.atan2(obj.y-cue.y,obj.x-cue.x)*180/Math.PI,maxCut=Math.asin(Math.min(1,2*R/Math.hypot(obj.x-cue.x,obj.y-cue.y)))*180/Math.PI;
  // Aims: fine around straight, then out to thin cuts on both sides, plus pot aims at the pockets.
  const offs=[0,.05,-.05,.1,-.1,.2,-.2,.35,-.35,.5,-.5,.75,-.75,1,-1,1.5,-1.5,2.5,-2.5,4,-4].concat([.25,.5,.75,.92,.98].flatMap(k=>[k*maxCut,-k*maxCut]));
  for(const [px,py] of pockets){const d=Math.atan2(py-obj.y,px-obj.x),gx=obj.x-Math.cos(d)*2*R,gy=obj.y-Math.sin(d)*2*R;offs.push(Math.atan2(gy-cue.y,gx-cue.x)*180/Math.PI-straight);}
  const seq=[];
  offs.sort((a,b)=>a-b).forEach((off,k)=>{for(const [power,top,sd] of [[[12,0,0],[45,0,0],[85,0,0]][k%3],...(k%4===0?[[45,1,0],[60,-1,.8]]:[])]){
   const c={game,cue,objects:[obj],angle:straight+off,power,top,side:sd};stats.shots++;
   const r=simulate({cue:{...cue},objects:[{...obj}],angle:c.angle,power,top,side:sd,game,track:true});r.aim=c.angle;
   const j=judge(c,r);j.ah.hit?stats.shownBall++:stats.shownCushion++;
   for(const m of j.bad)problems.push({kind:'aim',msg:m,shot:describe(c)});
   // Full line checks against the fine-step reference, every stick and board size, on every shot.
   {const res=checkShot(c);for(const m of res.bad)problems.push({kind:'lines',msg:m,shot:describe(c)});}
   if(power===[12,45,85][k%3]&&top===0)seq.push({off,shown:j.ah.hit?'ball':'cushion',real:j.realBall,end:j.ah.hit?objectGuideLine(r,j.ah.hit,j.ah,65*scale,c.angle).points.at(-1):null,c});
  }});
  // Smoothness: among neighbouring fine aims (|off|<=2.5, same power band) the display must not flip back and
  // forth while the white really reaches the same ball, and must not snap.
  // Compared at one power (a player moves the stick at a set power; a soft white can really be knocked off the
  // line by a jaw that a firm one only brushes, so neighbouring aims at different powers can rightly differ).
  let flips=0;for(const pw of [12,45,85]){const fine=offs.filter(o=>Math.abs(o)<=2.5).sort((x,y)=>x-y).map(off=>{const c={game,cue,objects:[obj],angle:straight+off,power:pw,top:0,side:0},r=simulate({cue:{...cue},objects:[{...obj}],angle:c.angle,power:pw,top:0,side:0,game,track:true});r.aim=c.angle;const j=judge(c,r);return {off,shown:j.ah.hit?'ball':'cushion',real:j.realBall,c};});
   for(let i=2;i<fine.length;i++)if(fine[i].real!=null&&fine[i].real===fine[i-1].real&&fine[i-1].real===fine[i-2].real&&fine[i].shown===fine[i-2].shown&&fine[i].shown!==fine[i-1].shown)flips++;}
  if(flips)problems.push({kind:'flicker',msg:`display flips ball/cushion ${flips}x while the white reaches the same ball`,shot:describe(seq[0].c)});
 }}
await fs.writeFile(out,JSON.stringify({game,side,stats,problems},null,1));
const kinds={};for(const p of problems){const k=p.kind+': '+p.msg.replace(/[-\d.]+/g,'#').slice(0,60);kinds[k]=(kinds[k]||0)+1;}
console.log(game,side,JSON.stringify(stats),'problems',problems.length,JSON.stringify(kinds));
