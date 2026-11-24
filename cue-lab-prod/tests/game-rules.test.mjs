import test from 'node:test';
import assert from 'node:assert/strict';
import {makeRack,respotColours,inD} from '../dist/games.mjs';
import {createMatch,resolveShot,legalTargets} from '../dist/match.mjs';
import {setTableProfile,R,W,H,simulate} from '../dist/physics.mjs';
import {liveObjectPath} from '../dist/guide.mjs';
import {solveBank} from '../dist/planning.mjs';
const contact=id=>({type:'contact',balls:[0,id],t:.1});
const pot=id=>({type:'pot',ball:id,pocket:0,t:.2});
const rail=id=>({type:'rail',ball:id,t:.3});
const b=id=>({id,x:20+id*9,y:60,active:true});
function snooker(extra={}){setTableProfile('snooker');return {...createMatch('hard','snooker'),breaking:false,ballInHand:false,...extra};}
const colours=[16,17,18,19,20,21].map(b);
const result=(events)=>({events});
test('racks contain all required balls, legal locations and no overlaps',()=>{
 for(const game of ['eight','nine','snooker']){const r=makeRack(game,()=>.23);assert.equal(r.objects.length,game==='eight'?15:game==='nine'?9:21);assert.equal(new Set(r.objects.map(b=>b.id)).size,r.objects.length);for(const a of [r.cue,...r.objects]){assert(a.x>R&&a.x<W-R&&a.y>R&&a.y<H-R);for(const c of r.objects)if(c!==a)assert(Math.hypot(c.x-a.x,c.y-a.y)>=2*R-.001);}if(game==='snooker')assert(inD(r.cue));if(game==='nine')assert.equal(r.objects[4].id,9);if(game==='eight')assert.equal(r.objects[4].id,8);}
 assert.notDeepEqual(makeRack('eight',()=>.1).objects.map(b=>b.id),makeRack('eight',()=>.9).objects.map(b=>b.id));
});
test('pool break placement and four-object-cushion requirement',()=>{
 const m=createMatch(),objects=[1,2,3,4,8].map(b);assert.equal(m.placement,'head');assert(m.ballInHand);
 assert(resolveShot(m,objects,result([contact(1),rail(1),rail(2),rail(3)])).foul);
 assert(!resolveShot(m,objects,result([contact(1),rail(1),rail(2),rail(3),rail(4)])).foul);
 assert(resolveShot(m,objects,{events:[contact(1),pot(1)],startCue:{x:70,y:30}}).foul);
 assert(!resolveShot({...m,breaking:false,placement:null},objects,result([contact(1),rail(0)])).foul);
});
test('snooker red then colour; black first costs seven and scores no pot points',()=>{
 const objects=[b(1),b(2),...colours];let m=snooker();assert.deepEqual(legalTargets(m,objects),[1,2]);
 const bad=resolveShot(m,objects,result([contact(21),pot(21)]));assert.equal(bad.scores.cpu,7);assert.equal(bad.scores.human,0);assert.deepEqual(bad.respot,[21]);assert.equal(bad.turn,'cpu');
 m=resolveShot(m,objects,result([contact(1),pot(1)]));assert.equal(m.phase,'colour');assert.equal(m.scores.human,1);
 m=resolveShot(m,[b(2),...colours],result([contact(21),pot(21)]));assert.equal(m.phase,'red');assert.equal(m.scores.human,8);assert.deepEqual(m.respot,[21]);
});
test('snooker wrong pot, no contact and cue foul have the correct penalties',()=>{
 const objects=[b(1),...colours],m=snooker();
 assert.equal(resolveShot(m,objects,result([contact(1),pot(19)])).scores.cpu,5);
 assert.equal(resolveShot(m,objects,result([])).scores.cpu,4);
 const out=resolveShot(m,objects,result([contact(1),{type:'scratch',t:.2}]));assert.equal(out.scores.cpu,4);assert(out.ballInHand);assert.match(out.foul,/Cue ball foul/);
 const nominated=snooker({phase:'colour',nomination:21});assert.equal(resolveShot(nominated,objects,result([contact(16)])).scores.cpu,7);
});
test('snooker legal contact needs no cushion and a missed colour returns to reds',()=>{
 const objects=[b(1),...colours];assert.equal(resolveShot(snooker(),objects,result([contact(1)])).foul,null);
 const m=resolveShot(snooker({phase:'colour'}),objects,result([contact(19)]));assert.equal(m.phase,'red');assert.equal(m.turn,'cpu');
});
test('last red permits a colour before ordered yellow-to-black clearance',()=>{
 let m=resolveShot(snooker(),[b(1),...colours],result([contact(1),pot(1)]));assert.equal(m.phase,'colour');
 m=resolveShot(m,colours,result([contact(21),pot(21)]));assert.equal(m.phase,'clearance');assert.deepEqual(legalTargets(m,colours),[16]);
 assert(resolveShot(m,colours,result([contact(21),pot(21)])).foul);
 let remaining=colours;for(const id of [16,17,18,19,20,21]){m=resolveShot(m,remaining,result([contact(id),pot(id)]));remaining=remaining.filter(b=>b.id!==id);}
 assert.equal(m.scores.human,35);assert.equal(m.winner,'human');
});
test('tied last black is respotted; free colour alone does not clear the ball on',()=>{
 let m=snooker({phase:'clearance',clearance:21,scores:{human:0,cpu:7},tieBreaker:'cpu'});m=resolveShot(m,[b(21)],result([contact(21),pot(21)]));assert(!m.winner);assert.deepEqual(m.respot,[21]);assert.equal(m.turn,'cpu');assert(m.ballInHand);
 m=snooker({phase:'clearance',clearance:16,freeBall:19});m=resolveShot(m,colours,result([contact(19),pot(19)]));assert.equal(m.scores.human,2);assert.equal(m.clearance,16);assert.deepEqual(m.respot,[19]);
});
test('colours respot on available spots without overlapping balls',()=>{makeRack('snooker');const rack=makeRack('snooker'),black=rack.objects.find(b=>b.id===21),spot={x:black.x,y:black.y};black.active=false;rack.objects.push({id:30,...spot,active:true});respotColours(rack.objects,[21],rack.cue);assert(black.active);assert(Math.hypot(black.x-spot.x,black.y-spot.y)>2*R);});
test('nine ball lowest first, combination nine, push out and three fouls',()=>{
 const objects=[b(1),b(2),b(9)],m={...createMatch('medium','nine'),breaking:false,placement:null,ballInHand:false};
 assert.equal(resolveShot(m,objects,result([contact(1),pot(9)])).winner,'human');
 const foul=resolveShot(m,objects,result([contact(2),pot(9)]));assert(foul.ballInHand);assert.deepEqual(foul.respot,[9]);assert(!foul.winner);
 const push=resolveShot({...m,pushOut:true,pushOutAvailable:true},objects,result([pot(9)]));assert(push.pushChoice);assert(!push.foul);assert.deepEqual(push.respot,[9]);
 assert.equal(resolveShot({...m,fouls:{human:2,cpu:0}},objects,result([])).winner,'cpu');
});
test('live bank route starts at the struck ball and changes with cue angle',()=>{
 const state={cue:{x:65,y:30},objects:[{id:1,x:130,y:60}],top:0,side:0};const shot=solveBank(state,1,2,'bottom');assert(shot.success);const r=simulate({...state,...shot}),path=liveObjectPath(r,1);assert(path.length>4);assert(Math.hypot(path[0][0]-130,path[0][1]-60)<8);assert(r.events.some(e=>e.type==='pot'&&e.pocket===2));
 const missed=simulate({...state,...shot,angle:shot.angle+2});assert.notDeepEqual(liveObjectPath(missed,1),path);assert(!missed.events.some(e=>e.type==='pot'&&e.pocket===2));
});
test('a centre hit develops natural roll without side English',()=>{const r=simulate({cue:{x:40,y:60},objects:[],angle:0,power:12});assert.equal(r.end[0].twist,0);assert.equal(r.end[0].side,0);assert(Math.abs(r.end[0].rollY)>1);});
test('slow pocket-jaw contact can drop rather than automatically bouncing out',()=>{let found=false;for(let x=4;x<=16&&!found;x+=.5){const r=simulate({cue:{x,y:12},objects:[],angle:-100,power:6});const jaw=r.events.find(e=>e.type==='rail'),drop=r.events.find(e=>e.type==='scratch');found=!!(jaw&&drop&&jaw.t<drop.t&&drop.pocket===0);}assert(found);});
test('snooker replacement sequence warns before a third visible-ball miss loses',()=>{const objects=[b(1),...colours],startCue={x:10,y:60};let m=snooker();let out=resolveShot(m,objects,{events:[],startCue});assert(out.miss);assert.equal(out.missSequence,1);m={...m,missSequence:1};out=resolveShot(m,objects,{events:[],startCue});assert.equal(out.missSequence,2);assert(!out.winner);m={...m,missSequence:2,missWarning:true};out=resolveShot(m,objects,{events:[],startCue});assert.equal(out.winner,'cpu');});
test('snooker: after potting a red the next shot must be a colour, and hitting a red is a foul',async()=>{const {createMatch,resolveShot,legalTargets}=await import('../dist/match.mjs');setTableProfile('snooker');const rack=makeRack('snooker',()=>.3);let m={...createMatch('easy','snooker','human'),breaking:false,ballInHand:false};
 const red=rack.objects.find(b=>b.id===1);
 m=resolveShot(m,rack.objects,{events:[{type:'contact',balls:[0,1],t:.1},{type:'pot',ball:1,pocket:2,t:.5}],end:[rack.cue,...rack.objects.map(b=>b.id===1?{...b,active:false}:b)]});
 assert.equal(m.turn,'human');assert.equal(m.phase,'colour');const after=rack.objects.map(b=>b.id===1?{...b,active:false}:b);
 assert(!legalTargets(m,after).some(id=>id<=15),'reds are not on after a red');
 const foul=resolveShot(m,after,{events:[{type:'contact',balls:[0,2],t:.1},{type:'rail',ball:2,t:.3}],end:[rack.cue,...after]});
 assert.match(foul.foul||'',/Wrong ball/);});
