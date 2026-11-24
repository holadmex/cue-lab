// Stress test: hundreds of random shots on every table. Every ball must end on
// the cloth or in a pocket, nothing may become NaN, balls must not end up
// overlapping, every shot must finish, and the same shot must give the same result.
import test from 'node:test';import assert from 'node:assert/strict';
import {simulate,W as W0} from '../dist/physics.mjs';
import * as P from '../dist/physics.mjs';
import {makeRack} from '../dist/games.mjs';
let seed=12345;const rnd=()=>(seed=(seed*16807)%2147483647)/2147483647;
for(const game of ['eight','nine','snooker'])test(`random shots stay physical (${game})`,()=>{
 let jaws=0;for(let n=0;n<200;n++){
  const rack=makeRack(game,rnd);const W=P.W,H=P.H,R=P.R;
  // scatter some balls for mid-game positions
  const objects=rack.objects.map(b=>({...b}));if(n%2){for(const b of objects){if(rnd()<.5)continue;for(let k=0;k<20;k++){const x=R+rnd()*(W-2*R),y=R+rnd()*(H-2*R);if(objects.every(o=>o===b||Math.hypot(o.x-x,o.y-y)>2*R+.1)&&Math.hypot(rack.cue.x-x,rack.cue.y-y)>2*R+.1){b.x=x;b.y=y;break;}}}}
  const shot={cue:rack.cue,objects,angle:rnd()*360-180,power:2+rnd()*98,top:rnd()*4-2,side:rnd()*4-2,game,record:false};
  const r=simulate(shot);
  assert.ok(!r.limited,`shot ${n} did not finish in 30 s`);
  const live=r.end.filter(b=>b.active);
  for(const b of r.end){assert.ok(Number.isFinite(b.x)&&Number.isFinite(b.y),`NaN position (${game} #${n})`);}
  // On the cloth, or resting in a pocket mouth (a ball can hang in the jaws, past the straight cushion line).
  const inJaws=b=>P.pockets.some(([px,py])=>Math.hypot(b.x-px,b.y-py)<3.2*R);
  for(const b of live){const onCloth=b.x>=R-.1&&b.x<=W-R+.1&&b.y>=R-.1&&b.y<=H-R+.1;assert.ok(onCloth||inJaws(b),`ball ${b.id} off the cloth at ${b.x.toFixed(2)},${b.y.toFixed(2)} (${game} #${n})`);if(!onCloth)jaws++;}
  for(let i=0;i<live.length;i++)for(let j=i+1;j<live.length;j++){const d=Math.hypot(live[i].x-live[j].x,live[i].y-live[j].y);assert.ok(d>2*R-.06,`balls ${live[i].id}/${live[j].id} overlap by ${(2*R-d).toFixed(3)} cm (${game} #${n})`);}
  for(const e of r.events)if(e.type==='pot'||e.type==='scratch')assert.ok(e.pocket>=0&&e.pocket<6);
  if(n%25===0){const again=simulate(shot);assert.deepEqual(again.end.map(b=>[b.id,b.x,b.y,b.active]),r.end.map(b=>[b.id,b.x,b.y,b.active]),'same shot, different result');}
 }
 console.log(`${game}: 200 shots, ${jaws} ball(s) ended hanging in the jaws`);
});
