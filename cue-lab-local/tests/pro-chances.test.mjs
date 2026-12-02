// Professional chance budget: 1 chance per frame in 8-ball and 9-ball, 2 in
// snooker, each played as a near miss in the jaws (never an obvious miss).
import test from 'node:test';import assert from 'node:assert/strict';
import {chooseShot,potsLeft,PRO_CHANCES} from '../dist/planning.mjs';
import {createMatch} from '../dist/match.mjs';
import {simulate,setTableProfile,pockets,R} from '../dist/physics.mjs';
setTableProfile('eight');
const state=()=>({cue:{x:150,y:56,id:0,active:true},objects:[{x:190,y:56+(-40+56)*0,id:1,active:true},{x:60,y:30,id:8,active:true},{x:60,y:80,id:9,active:true}].map(b=>b.id===1?{...b,x:196,y:28}:b),game:'eight'});
const proMatch=extra=>({...createMatch('hard','eight','cpu'),turn:'cpu',breaking:false,ballInHand:false,placement:null,groups:{cpu:'solids',human:'stripes'},...extra});
test('budget sizes',()=>{assert.equal(PRO_CHANCES.eight,1);assert.equal(PRO_CHANCES.nine,1);assert.equal(PRO_CHANCES.snooker,2);});
test('pots left excludes the frame ball',()=>{assert.equal(potsLeft(state(),proMatch()),1);});
test('a chance already given: the professional pots',()=>{
 const st=state(),shot=chooseShot(st,proMatch({cpuLost:1}),{random:()=>.5});
 assert.ok(!shot.planMiss);const r=simulate({...st,...shot,record:false});
 assert.ok(r.events.some(e=>e.type==='pot'&&e.ball===1),'pots its ball');
});
test('chance still due: it is a near miss at the pocket, not a wide miss',()=>{
 let seq=[.5,.5,.5,.0,.9,.9,.9,.9];let i=0;const random=()=>seq[Math.min(i++,seq.length-1)];
 const st=state(),shot=chooseShot(st,proMatch({cpuLost:0,cpuMisses:0}),{random});
 assert.ok(shot.planMiss,'plans the chance');
 const r=simulate({...st,...shot,record:true});
 assert.ok(!r.events.some(e=>e.type==='pot'&&e.ball===1),'misses');
 if(!shot.inOff){const p=pockets[shot.pocket];let near=Infinity;for(const f of r.frames){const b=f.balls.find(o=>o.id===1);near=Math.min(near,Math.hypot(b.x-p[0],b.y-p[1]));}/* the corner mouth is 1.6 balls since 2 Dec 2026: a rattle on the jaw passes about 3.3 R from the corner point */assert.ok(near<=3.4*R,`ball passes the jaws (${(near/R).toFixed(2)} R)`);}
});
test('auto play keeps the old per-shot rates (no budget)',()=>{const shot=chooseShot(state(),proMatch({watch:true}),{random:()=>.5});assert.ok(!shot.planMiss);});
// Snooker: the professional's two chances come at frame scores drawn at random for each frame
// (match.proChanceAt), never in a runaway break, and never as a white potted on purpose.
import {proChancePoints} from '../dist/match.mjs';
const snookerState=()=>{setTableProfile('snooker');return {cue:{x:200,y:40,id:0,active:true},objects:[{id:1,x:224,y:24,active:true},{id:16,x:60,y:80,active:true}],game:'snooker'};};
const snookerMatch=(score,misses,at=[27,49])=>({...createMatch('hard','snooker','cpu'),turn:'cpu',breaking:false,ballInHand:false,placement:null,phase:'red',scores:{human:0,cpu:score},cpuMisses:misses,cpuLost:misses,proChanceAt:at});
test('snooker: no planned chance before its first point',()=>{assert.ok(!chooseShot(snookerState(),snookerMatch(26,0),{random:()=>.0}).planMiss);});
test('snooker: first chance once its first point is reached',()=>{assert.ok(chooseShot(snookerState(),snookerMatch(27,0),{random:()=>.99}).planMiss,'plans its first chance');});
test('snooker: second chance waits for its second point',()=>{assert.ok(!chooseShot(snookerState(),snookerMatch(48,1),{random:()=>.0}).planMiss);assert.ok(chooseShot(snookerState(),snookerMatch(49,1),{random:()=>.99}).planMiss);});
test('snooker: no third chance',()=>{assert.ok(!chooseShot(snookerState(),snookerMatch(90,2),{random:()=>.0}).planMiss);});
test('snooker: chance points differ from frame to frame (first 15-60, second 12-42 later)',()=>{
 const firsts=new Set();for(let i=0;i<400;i++){const [a,b]=proChancePoints();assert.ok(a>=15&&a<=60,'first '+a);assert.ok(b-a>=12&&b-a<=42,'gap '+(b-a));firsts.add(a);}
 assert.ok(firsts.size>=30,'spread over many scores: '+firsts.size);
 const m=createMatch('hard','snooker');assert.ok(Array.isArray(m.proChanceAt));assert.equal(createMatch('medium','snooker').proChanceAt,undefined);
});
test('the professional never pots the white on purpose to give a chance',()=>{
 for(const r of [0,.05,.11,.5,.99]){const st=snookerState(),shot=chooseShot(st,snookerMatch(40,0),{random:()=>r});assert.ok(!shot.inOff,'no planned in-off');const res=simulate({...st,...shot,record:false});assert.ok(!res.events.some(e=>e.type==='scratch'),'white stays on the table (random '+r+')');}
});
// Snookered: it never plays into the opponent's ball on purpose; it goes off a cushion for its own.
test('snookered: escapes off a cushion instead of fouling on purpose',()=>{
 setTableProfile('eight');
 const st={cue:{x:60,y:56,id:0,active:true},objects:[{id:1,x:180,y:56,active:true},{id:9,x:120,y:56,active:true},{id:10,x:120,y:50,active:true},{id:11,x:120,y:62,active:true},{id:8,x:200,y:20,active:true}],game:'eight'};
 const shot=chooseShot(st,proMatch(),{random:()=>.5});
 assert.ok(shot.contact==='kick'||shot.contact==='kick2','plays a kick, got '+shot.contact);
});
