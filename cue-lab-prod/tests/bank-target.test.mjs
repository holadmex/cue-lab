import test from 'node:test';import assert from 'node:assert/strict';import {bankOutcome} from '../dist/bank-target.mjs';import {solveBank}from '../dist/planning.mjs';import {simulate}from '../dist/physics.mjs';
const rail={type:'rail',ball:1,x:130,y:127,t:.3},pot={type:'pot',ball:1,pocket:2,t:1};
test('bank target rejects another pocket, ball, rail, direct pots and scratches',()=>{
 assert(bankOutcome({events:[rail,pot]},1,2,'bottom').success);
 assert(!bankOutcome({events:[rail,pot]},1,5,'bottom').success);
 assert.match(bankOutcome({events:[rail,pot]},1,5).message,/Wrong pocket/);
 assert(!bankOutcome({events:[rail,pot]},2,2).success);
 assert(!bankOutcome({events:[rail,pot]},1,2,'top').success);
 assert(!bankOutcome({events:[pot]},1,2).success);
 assert(!bankOutcome({events:[rail,pot,{type:'scratch'}]},1,2).success);
});
test('each pocket selection only accepts a simulated bank into that pocket',()=>{
 const state={cue:{x:65,y:30},objects:[{id:1,x:130,y:60,active:true}],top:0,side:0};let found=0;
 for(let pocket=0;pocket<6;pocket++){
  const shot=solveBank(state,1,pocket);if(!shot?.success)continue;
  const result=simulate({...state,...shot});assert(bankOutcome(result,1,pocket,shot.rail).success);assert.equal(result.events.find(e=>e.type==='pot'&&e.ball===1).pocket,pocket);found++;
 }
 assert(found>=2,'fixture must verify different selected pockets');
});
test('practice bank planning accepts any selected object number, not only ball one',()=>{
 const state={cue:{x:65,y:30},objects:[{id:14,x:130,y:60,active:true}],top:0,side:0};
 const shot=solveBank(state,14,2,'bottom');assert(shot.success);
 const result=simulate({...state,...shot});assert(bankOutcome(result,14,2,'bottom').success);assert(result.events.some(e=>e.type==='pot'&&e.ball===14));
});
