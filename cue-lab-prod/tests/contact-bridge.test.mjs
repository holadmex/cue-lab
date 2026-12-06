import test from 'node:test';import assert from 'node:assert/strict';
import {setTableProfile,R} from '../dist/physics.mjs';
import {contactBridge} from '../dist/guide.mjs';
test('bridge touches the object surface on straight and thin cuts on every table',()=>{
 for(const game of ['eight','uk','nine','snooker']){setTableProfile(game);for(const a of [0,20,45,75,89]){const t=a*Math.PI/180,hit={id:1,x:110,y:60},end={x:110-2*R*Math.cos(t),y:60-2*R*Math.sin(t),hit},b=contactBridge(end);assert(Math.abs(Math.hypot(b.to[0]-hit.x,b.to[1]-hit.y)-R)<1e-9);assert(Math.abs(Math.hypot(b.to[0]-b.from[0],b.to[1]-b.from[1])-R)<1e-9);}}
 assert.equal(contactBridge({x:10,y:10}),null);
});
