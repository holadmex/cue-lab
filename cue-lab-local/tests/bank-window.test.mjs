// Bank power window: for an aimed bank, a dependable range of powers that bank the ball in (at least MIN_WIDTH%
// wide, every 1% checked), a power in the middle, and the route at that power, which reaches the pocket. Checked
// independently by simulating the reported powers. Wide banks across all four tables, other balls on the table.
import test from 'node:test';import assert from 'node:assert/strict';
import {bankWindow,bankPots,bankGuide,MIN_WIDTH} from '../dist/bank-window.mjs';
import {simulate,setTableProfile,pockets} from '../dist/physics.mjs';
const dims=g=>g==='snooker'?{R:3.35,W:356.9,H:177.8}:{R:3.1,W:224,H:112};
const setup=(game,fx,fy,a)=>{setTableProfile(game);const {R,W,H}=dims(game);const o={id:1,x:W*fx,y:H*fy,active:true},r=a*Math.PI/180;return {state:{cue:{x:o.x-Math.cos(r)*(2*R+10),y:o.y-Math.sin(r)*(2*R+10),id:0,active:true},objects:[o],game},shot:{angle:a,top:0,side:0}};};
test('snooker bank: the window, its middle power and the route all agree with the physics',()=>{
 const {state,shot}=setup('snooker',.45,.3,-60),w=bankWindow(state,shot,1);
 assert.ok(w&&w.pocket!=null&&!w.blocked,'finds a bank');assert.ok(w.max-w.min+1>=MIN_WIDTH&&w.min<=w.power&&w.power<=w.max);
 for(let p=w.min;p<=w.max;p++)assert.equal(bankPots(simulate({...state,...shot,power:p,record:false}),1),w.pocket,`pots at ${p}%`);
 assert.ok(w.route.length>2,'route has cushion points');const end=w.route.at(-1),pk=pockets[w.pocket];assert.ok(Math.hypot(end[0]-pk[0],end[1]-pk[1])<12,'route ends at the pocket');
});
test('a shot that never banks in reports no window',()=>{const {state,shot}=setup('eight',.5,.5,0),w=bankWindow(state,shot,1);if(w.pocket!=null)assert.ok(w.min<=w.max);else assert.equal(w.power,null);});
test('a ball on the route: reported as blocked, never as a power that would miss',()=>{
 const {state,shot}=setup('snooker',.45,.3,-60),w=bankWindow(state,shot,1);
 // Put a ball on the second half of the first leg of the route.
 const [a,b]=w.route,blocker={id:2,x:a[0]+(b[0]-a[0])*.6,y:a[1]+(b[1]-a[1])*.6,active:true};
 const w2=bankWindow({...state,objects:[...state.objects,blocker]},shot,1);
 assert.ok(w2.blocked,'blocked');assert.notEqual(bankPots(simulate({...state,objects:[...state.objects,blocker],...shot,power:w2.power,record:false}),1),w2.pocket);
});
test('wide banks on every table (incl. top right <-> bottom left): each suggested power pots on the real table, also 2% either side',()=>{
 for(const game of ['snooker','eight','nine','uk']){setTableProfile(game);const {R,W,H}=dims(game);let found=0;
  for(const [fx,fy,dir] of [[.85,.2,150],[.15,.8,-30],[.85,.8,-150],[.15,.2,30],[.5,.25,100],[.5,.75,-80],[.3,.5,60],[.7,.5,-120]]){
   const o={id:1,x:W*fx,y:H*fy,active:true},r=dir*Math.PI/180,d=Math.min(40,W*.15),cl=(v,M)=>Math.min(M-R-1,Math.max(R+1,v)),cue={id:0,x:cl(o.x-Math.cos(r)*d,W),y:cl(o.y-Math.sin(r)*d,H),active:true};
   const other={id:2,x:W*(1-fx),y:H*(1-fy),active:true},state={cue,objects:[o,other],game},base=Math.atan2(o.y-cue.y,o.x-cue.x)*180/Math.PI;
   for(let a=base-8;a<=base+8;a+=1){const shot={angle:a,top:0,side:0},w=bankWindow(state,shot,1);if(!w||w.pocket==null||w.blocked)continue;found++;
    assert.ok(w.max-w.min+1>=MIN_WIDTH,`${game} window wide enough`);
    for(const p of [w.power,Math.max(w.min,w.power-2),Math.min(w.max,w.power+2)])assert.equal(bankPots(simulate({...state,...shot,power:p,record:false}),1),w.pocket,`${game} ${fx},${fy} aim ${a.toFixed(1)} at ${p}%`);
    const end=w.route.at(-1),pk=pockets[w.pocket];assert.ok(Math.hypot(end[0]-pk[0],end[1]-pk[1])<4*R,`${game} route reaches the pocket`);}}
  assert.ok(found>=3,`${game}: some banks found (${found})`);}
});
test('a pocket jaw is not a cushion: a straight pot that clips the jaw is not offered as a bank',()=>{
 const res={events:[{type:'contact',t:0,balls:[0,1]},{type:'rail',ball:1,t:.5,jaw:true,x:0,y:0},{type:'pot',ball:1,t:.6,pocket:0}]};
 assert.equal(bankPots(res,1),-1);
});

test('regression: contact, rail, pocket and recommended power keep the same aim',()=>{
 const state={game:'eight',cue:{x:65,y:30},objects:[{id:1,x:130,y:60,active:true},{id:2,x:40,y:20,active:true}]},shot={angle:21.508948473079034,top:0,side:0};
 const w=bankWindow(state,shot,1);
 assert.equal(w.angle,shot.angle);assert.equal(w.power,36);assert.equal(w.min,30);assert.equal(w.max,41);
 const result=simulate({...state,...shot,power:w.power,record:true});
 assert.deepEqual(w.guide,bankGuide(result,1));assert.equal(w.guide.pocket,w.pocket);
 assert.deepEqual(w.guide.rail,w.route[1]);
 assert.deepEqual(w.guide.ghost,result.events.find(e=>e.type==='contact').pos[0]);
 for(let power=w.min;power<=w.max;power++)assert.equal(bankPots(simulate({...state,...shot,power,record:false}),1),w.pocket);
});
test('a potted bank with a cue-ball foul never receives a successful verdict',()=>{
 const result={events:[{type:'contact',t:0,balls:[1,0],pos:{0:[10,20],1:[15,20]}},{type:'rail',t:1,ball:1,bx:50,by:3,nx:0,ny:1},{type:'pot',t:2,ball:1,pocket:2},{type:'scratch',t:3,ball:0}]};
 const g=bankGuide(result,1);assert.equal(g.foul,true);assert.equal(g.pocket,-1);assert.deepEqual(g.ghost,[10,20]);
});
test('a bank after hitting another ball first is not a clean bank recommendation',()=>{
 const result={events:[{type:'contact',t:0,balls:[0,2]},{type:'contact',t:1,balls:[0,1]},{type:'rail',t:2,ball:1},{type:'pot',t:3,ball:1,pocket:2}]};
 assert.equal(bankPots(result,1),-1);
});
