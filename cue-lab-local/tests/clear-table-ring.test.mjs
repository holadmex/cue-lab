import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const app=readFileSync(new URL('../dist/app.mjs',import.meta.url),'utf8');
// User, 4 Dec 2026: a striped ball played in Clear table moved differently from a real game. Recorded on the phone:
// the roll was the same, but the gold "selected ball" ring travelled with the ball. The ring is for placing and
// removing balls, so it only shows while the balls are still.
test('Clear table selection ring is hidden while a shot plays',()=>{
 assert.match(app,/if\(editing&&!playing&&b\.id===selectedBall\)\{ctx\.lineWidth=2;circle\(/);
 assert.doesNotMatch(app,/if\(editing&&b\.id===selectedBall\)/);
});

// User, 4 Dec 2026: a striped ball in Clear table "dangled" instead of rolling: every added ball had the same pose, so a
// straight shot down the table turned the ball inside its stripe. Added balls now face number-up with a random stripe
// direction (the rack pose turned about the vertical axis).
test('Clear table balls are added with a random upright orientation',async()=>{
 assert.match(app,/const turn=Math\.random\(\)\*Math\.PI;objects\.push\(\{\.\.\.spot,id,active:true,q:\[0,Math\.cos\(turn\),Math\.sin\(turn\),0\]\}\)/);
 const {RACK_ORIENTATION}=await import('../dist/physics.mjs');
 assert.deepEqual(RACK_ORIENTATION,[0,1,0,0]); // turn=0 gives exactly the rack pose
 for(const t of [0,.4,1,2.5]){const q=[0,Math.cos(t),Math.sin(t),0];assert.ok(Math.abs(Math.hypot(...q)-1)<1e-12);}
});
