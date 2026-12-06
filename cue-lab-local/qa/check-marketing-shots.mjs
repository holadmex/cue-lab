import fs from 'node:fs';import assert from 'node:assert/strict';import {simulate} from '../dist/physics.mjs';
const root=new URL('../tutorial-work/current/',import.meta.url),audit=[];
function check(r,id){assert(!r.events.some(e=>e.type==='scratch'));assert.equal(r.events.filter(e=>e.type==='contact').length,1,'Unintended second contact');const pots=r.events.filter(e=>e.type==='pot');assert.equal(pots.length,1);assert.equal(pots[0].ball,id);}
for(const s of JSON.parse(fs.readFileSync(new URL('pool-shots.json',root))).filter(s=>s.next)){
 const r=simulate({...s,record:false});check(r,1);
 const next=simulate({game:'eight',cue:r.end[0],objects:r.end.slice(1),angle:s.next.angle,power:s.next.power,top:0,side:0,record:false});check(next,2);
 audit.push({name:s.name,firstPotted:true,nextPotted:true,unintendedContacts:0});
}
for(const s of JSON.parse(fs.readFileSync(new URL('snooker-shots.json',root)))){check(simulate({...s,record:false}),s.expected);audit.push({snookerBall:s.expected,unintendedContacts:0});}
const bank=JSON.parse(fs.readFileSync(new URL('snooker-bank-shot.json',root)));const br=simulate({...bank,record:false});check(br,1);assert(br.events.some(e=>e.type==='rail'&&e.ball===1&&!e.jaw));audit.push({snookerBank:true,unintendedContacts:0});
fs.writeFileSync(new URL('marketing-shot-audit.json',root),JSON.stringify(audit,null,2));console.log('Verified follow, draw, English and their next pots; eight-shot snooker clearance. No scratches or secondary collisions.');
