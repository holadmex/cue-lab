import test from 'node:test';import assert from 'node:assert/strict';import {simulate,aimAtPocket,R} from '../dist/physics.mjs';
const base={cue:{x:60,y:63.5},ball:{x:95,y:63.5},angle:0,power:35,top:0,side:0};
test('zero power is stationary',()=>{const s=simulate({...base,power:0});assert.equal(s.distance,0);assert.equal(s.events.length,0);});
test('head-on contact transfers motion',()=>{const s=simulate({...base,power:20});assert(s.events.some(e=>e.type==='contact'));assert(s.end[1].x>base.ball.x);});
// Draw builds up as in 8 Ball Pool (spin carries 0.3 of the tip's strength), so look 1.2 s after contact.
test('backspin draws cue back farther than topspin',()=>{const at=r=>{const t=r.events.find(e=>e.type==='contact').t;return r.frames.find(f=>f.t>t+1.2).balls[0].x;};const back=simulate({...base,top:-1.5}),top=simulate({...base,top:1.5});assert(at(back)<base.ball.x-5);assert(at(top)>base.ball.x);});
test('additional power increases travel on unobstructed shot',()=>{const s={...base,ball:{x:200,y:110}};assert(simulate({...s,power:30}).distance>simulate({...s,power:15}).distance);});
test('ghost-ball aim pots aligned object ball',()=>{const cue={x:65,y:93},ball={x:167,y:43};const s=simulate({...base,cue,ball,angle:aimAtPocket(cue,ball,2),power:40});assert(s.events.some(e=>e.type==='pot'));});
test('side spin changes rebound path',()=>{const s={...base,angle:-90,ball:{x:220,y:110},power:35};assert(Math.abs(simulate({...s,side:1.5}).end[0].x-simulate({...s,side:-1.5}).end[0].x)>1);});
test('trajectory is deterministic and finite at extreme combined spin',()=>{const s={...base,power:100,top:2,side:2};assert.deepEqual(simulate(s),simulate(s));for(const f of simulate(s).frames)for(const b of f.balls)assert(Number.isFinite(b.x)&&Number.isFinite(b.y));});
test('rack break transfers motion across multiple balls',()=>{const objects=[];let id=1;for(let row=0;row<5;row++)for(let col=0;col<=row;col++)objects.push({x:174+row*(Math.sqrt(3)*R+.04),y:63.5+(col-row/2)*(2*R+.08),id:id++});const s=simulate({cue:{x:58,y:63.5},objects,angle:0,power:85});assert.equal(s.end.length,16);assert(s.end.slice(1).filter((b,i)=>Math.hypot(b.x-objects[i].x,b.y-objects[i].y)>2).length>5);for(const f of s.frames)for(const b of f.balls)assert(Number.isFinite(b.x)&&Number.isFinite(b.y));});
test('stun cut sends the cue ball along the tangent line',()=>{const ball={x:120,y:56,id:1},a=Math.PI/6,cue={x:ball.x-2*R-30*Math.cos(a),y:ball.y-30*Math.sin(a)};const r=simulate({cue,objects:[ball],angle:30,power:40,top:-.4});const t=r.events.find(e=>e.type==='contact').t,f=r.frames.find(f=>f.t>t+.06);const dir=Math.atan2(f.balls[0].y-(ball.y),f.balls[0].x-(ball.x-2*R))*180/Math.PI;assert(Math.abs(dir-90)<8,String(dir));});
test('a rolling cue ball bends forward after a cut',()=>{const ball={x:150,y:56,id:1},a=Math.PI/6,cue={x:ball.x-2*R-80*Math.cos(a),y:ball.y-80*Math.sin(a)};const r=simulate({cue,objects:[ball],angle:30,power:12});const t=r.events.find(e=>e.type==='contact').t,f=r.frames.find(f=>f.t>t+.4);const dir=Math.atan2(f.balls[0].y-ball.y,f.balls[0].x-(ball.x-2*R))*180/Math.PI;assert(dir<75&&dir>40,String(dir));});
test('throw stays small so the guide remains trustworthy',()=>{const ball={x:120,y:56,id:1};for(const c of [15,30,45]){const a=c*Math.PI/180,cue={x:ball.x-2*R-50*Math.cos(a),y:ball.y-50*Math.sin(a)};const r=simulate({cue,objects:[ball],angle:c,power:20});const f=r.frames.find(f=>Math.hypot(f.balls[1].x-ball.x,f.balls[1].y-ball.y)>20);const d=Math.atan2(f.balls[1].y-ball.y,f.balls[1].x-ball.x)*180/Math.PI;assert(d>0&&d<2.5,c+':'+d);}});
test('contacts and rails report impact speed for audio',()=>{const r=simulate({cue:{x:60,y:56},objects:[{x:100,y:56,id:1}],angle:0,power:50});assert(r.events.find(e=>e.type==='contact').speed>100);assert(r.events.some(e=>e.type==='rail'&&e.speed>0));assert.equal(r.events[0].type,'cue');});
test('a full break spreads the rack instead of leaving dead middle balls',async()=>{const {makeRack}=await import('../dist/games.mjs');let still=0,n=0;for(const da of [-1,-.4,0,.4,1]){const r=makeRack('eight',()=>.37);const s=simulate({cue:r.cue,objects:r.objects,angle:da,power:100,record:false});still+=s.end.slice(1).filter((b,i)=>b.active&&Math.hypot(b.x-r.objects[i].x,b.y-r.objects[i].y)<10).length;n++;}assert(still/n<1.6,String(still/n));});
test('a thin cut the aim line touches always makes contact',async()=>{
 const P=await import('../dist/physics.mjs');P.setTableProfile('eight');const {W,H}=P;
 let sd=11,checked=0;const rnd=()=>(sd=(sd*16807)%2147483647)/2147483647;
 for(let i=0;i<400;i++){
  const cue={x:15+rnd()*(W-30),y:12+rnd()*(H-24)},b={x:15+rnd()*(W-30),y:12+rnd()*(H-24),id:1};const d=Math.hypot(b.x-cue.x,b.y-cue.y);if(d<12)continue;
  const frac=.95+rnd()*.0499,angle=(Math.atan2(b.y-cue.y,b.x-cue.x)+Math.asin(frac*2*P.R/d)*(rnd()<.5?-1:1))*180/Math.PI,a=angle*Math.PI/180,dx=Math.cos(a),dy=Math.sin(a);
  const t=(b.x-cue.x)*dx+(b.y-cue.y)*dy,cr=(b.x-cue.x)*dy-(b.y-cue.y)*dx;const near=t-Math.sqrt(Math.max(0,4*P.R*P.R-cr*cr));
  let wall=1e9;for(const [q,v,lo,hi] of [[cue.x,dx,P.R,W-P.R],[cue.y,dy,P.R,H-P.R]])if(Math.abs(v)>1e-5)wall=Math.min(wall,((v>0?hi:lo)-q)/v);if(wall<near+1)continue;
  for(const power of [50,90]){checked++;const r=P.simulate({cue,objects:[b],angle,power,record:false});assert(r.events.some(e=>e.type==='contact'),`missed graze ${JSON.stringify({cue,b,angle,power})}`);}
 }
 assert(checked>100);
});
test('a cut close to the cushion strikes the object ball from the ghost-ball position',async()=>{
 const P=await import('../dist/physics.mjs');P.setTableProfile('eight');const R=P.R,W=P.W;
 for(const [cue,ball,pk] of [[{x:170,y:70},{x:W-R-.05,y:40},[W,0]],[{x:60,y:40},{x:90,y:R+.3},[W/2,0]],[{x:120,y:60},{x:60,y:R+1.2},[0,0]]]){
  const dx=pk[0]-ball.x,dy=pk[1]-ball.y,d=Math.hypot(dx,dy),g={x:ball.x-dx/d*2*R,y:ball.y-dy/d*2*R};
  for(const power of [20,40,70]){
   const r=P.simulate({cue:{...cue,id:0,active:true},objects:[{...ball,id:1,active:true}],angle:Math.atan2(g.y-cue.y,g.x-cue.x)*180/Math.PI,power,game:'eight',record:false});
   const c=r.events.find(e=>e.type==='contact');assert.ok(c,'contact');const at={x:2*c.x-ball.x,y:2*c.y-ball.y};
   assert.ok(Math.hypot(at.x-g.x,at.y-g.y)<.15,`cue ball met the ball ${Math.hypot(at.x-g.x,at.y-g.y).toFixed(2)} cm from the ghost (power ${power})`);
  }
 }
});
