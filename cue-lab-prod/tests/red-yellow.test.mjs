import test from 'node:test';
import assert from 'node:assert/strict';
import {makeRack,gameNames,eightLike} from '../dist/games.mjs';
import {createMatch,resolveShot,legalTargets,groupLabel} from '../dist/match.mjs';
import {setTableProfile,R,W,H,POOL_R,SNOOKER_R} from '../dist/physics.mjs';
import {ballColour} from '../dist/ball-render.mjs';
const b=id=>({id,x:20+id*9,y:60,active:true});
const all=()=>[1,2,3,4,5,6,7,8,9,10,11,12,13,14,15].map(b);
test('Red & Yellow: full 15-ball rack on the pool table, black in the middle',()=>{
 const r=makeRack('uk',()=>.4);assert.equal(r.objects.length,15);assert.equal(r.objects[4].id,8);assert.equal(W,224);assert.equal(R,POOL_R);
 for(const a of r.objects)for(const c of r.objects)if(c!==a)assert(Math.hypot(c.x-a.x,c.y-a.y)>=2*R-.001);
 assert.equal(gameNames.uk,'Red & Yellow');assert(eightLike('uk')&&eightLike('eight')&&!eightLike('nine'));
});
test('Red & Yellow: potting a red makes you reds, same rules as 8-ball',()=>{
 setTableProfile('uk');const m={...createMatch('medium','uk'),breaking:false,ballInHand:false};
 const after=resolveShot(m,all(),{events:[{type:'contact',balls:[0,3],t:.1},{type:'pot',ball:3,pocket:0,t:.2}]});
 assert.equal(after.groups.human,'solids');assert.equal(groupLabel('uk',after.groups.human),'reds');assert.equal(groupLabel('uk',after.groups.cpu),'yellows');
 assert.equal(groupLabel('eight','solids'),'solids');assert.match(after.message,/reds/);
 assert.deepEqual(legalTargets(after,all()).sort((a,b)=>a-b),[1,2,3,4,5,6,7]);
});
test('Red & Yellow colours: plain red, plain yellow, black 8',()=>{
 assert.equal(ballColour(1,'uk'),ballColour(7,'uk'));assert.equal(ballColour(9,'uk'),ballColour(15,'uk'));assert.notEqual(ballColour(1,'uk'),ballColour(9,'uk'));assert.equal(ballColour(8,'uk'),'#16181f');
});
test('pool balls a little smaller, still bigger than snooker balls on screen (snooker a little bigger than before)',()=>{assert.equal(POOL_R,3.1);assert.equal(SNOOKER_R,3.35);assert(POOL_R/224>SNOOKER_R/356.9*1.3);assert(SNOOKER_R>2.95);});
test('Red & Yellow: no pot and no cushion after contact is a foul (ball in hand)',()=>{
 setTableProfile('uk');const m={...createMatch('medium','uk'),breaking:false,ballInHand:false};
 const after=resolveShot(m,all(),{events:[{type:'contact',balls:[0,3],t:.1}]});
 assert.equal(after.foul,'No ball reached a cushion after first contact');assert.equal(after.turn,'cpu');assert.equal(after.ballInHand,true);
 assert.equal(resolveShot(m,all(),{events:[{type:'contact',balls:[0,3],t:.1},{type:'rail',ball:3,t:.3}]}).foul,null);
 assert.equal(resolveShot(m,all(),{events:[{type:'contact',balls:[0,3],t:.1},{type:'rail',ball:0,t:.3}]}).foul,null);
});
