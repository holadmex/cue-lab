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
 if(!shot.inOff){const p=pockets[shot.pocket];let near=Infinity;for(const f of r.frames){const b=f.balls.find(o=>o.id===1);near=Math.min(near,Math.hypot(b.x-p[0],b.y-p[1]));}assert.ok(near<=3.2*R,`ball passes the jaws (${(near/R).toFixed(2)} R)`);}
});
test('auto play keeps the old per-shot rates (no budget)',()=>{const shot=chooseShot(state(),proMatch({watch:true}),{random:()=>.5});assert.ok(!shot.planMiss);});
