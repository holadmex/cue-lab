import test from 'node:test';import assert from 'node:assert/strict';
import {parseServer,checkMove,validCode,normaliseCode,cleanName,SERVER} from '../dist/online.mjs';
test('only the Cue Lab server over TLS is used',()=>{assert.equal(SERVER,'wss://play.cuelab.holadmex.online');});
test('codes: strict 8-character format, normalised input',()=>{assert.ok(validCode('ABCD2345'));for(const c of ['abcd2345','ABCD234','ABCD23450','ABCD234O','ABCD2341',"ABCD'345",null,42])assert.equal(validCode(c),false);assert.equal(normaliseCode(' ab cd-2345 '),'ABCD2345');});
test('names cannot carry markup or control characters',()=>{{const n=cleanName('<img src=x onerror=alert(1)>');assert.ok(!/[<>=()"'\/]/.test(n)&&n.length<=16,n);}assert.equal(cleanName('a\u0000b‮'),'ab');assert.equal(cleanName(''),'Player');assert.equal(cleanName('x'.repeat(40)).length,16);});
test('server messages are validated before use',()=>{
 assert.equal(parseServer('not json'),null);assert.equal(parseServer('{"t":"created","code":"bad","game":"eight"}'),null);
 assert.equal(parseServer('{"t":"created","code":"ABCD2345","game":"chess"}'),null);
 assert.deepEqual(parseServer('{"t":"opponent","name":"<b>Bo</b>"}'),{t:'opponent',name:'bBob'});
 assert.equal(parseServer('{"t":"unknown"}'),null);assert.equal(parseServer('x'.repeat(9000)),null);
 assert.deepEqual(parseServer('{"t":"error","e":"<script>"}'),{t:'error',e:'script'});});
test('moves: known keys and bounded numbers only',()=>{
 const good={n:1,kind:'shot',angle:10,power:40,top:0,side:0,cue:{x:50,y:50}};assert.ok(checkMove(good));
 assert.equal(checkMove({...good,evil:1}),false);assert.equal(checkMove({...good,power:1e9}),false);assert.equal(checkMove({...good,angle:NaN}),false);
 assert.equal(checkMove({...good,cue:{x:'1',y:2}}),false);assert.equal(checkMove({...good,kind:'teleport'}),false);
 assert.equal(checkMove({...good,call:'<script>'}),false);assert.equal(checkMove({...good,end:Array(30).fill({id:1,x:1,y:1,active:true})}),false);
 assert.equal(checkMove({...good,__proto__:{x:1}}),true);assert.equal(checkMove(null),false);assert.equal(checkMove([]),false);});
import {cleanState} from '../dist/online.mjs';
test('referee state: known fields and simple values only',()=>{
 const s=cleanState({turn:'cpu',winner:null,groups:{human:'solids',cpu:'stripes'},scores:{human:3,cpu:0},respot:[9],ballInHand:true,foul:'Cue ball foul',message:'<b>x</b>',__proto__:{evil:1},opponentName:'x'});
 assert.deepEqual(s,{turn:'cpu',winner:null,groups:{human:'solids',cpu:'stripes'},scores:{human:3,cpu:0},respot:[9],ballInHand:true});
 assert.equal(cleanState({turn:'admin'}),null);assert.equal(cleanState({turn:'human',winner:'me'}),null);assert.equal(cleanState({}),null);assert.equal(cleanState(null),null);assert.equal(cleanState([]),null);
 assert.deepEqual(cleanState({turn:'human',groups:{human:'<x>',cpu:'stripes'}}),{turn:'human'});
 assert.deepEqual(cleanState(JSON.parse('{"turn":"human","__proto__":{"polluted":1}}')),{turn:'human'});assert.equal(({}).polluted,undefined);});
test('live moves: aim, state and network messages',()=>{
 assert.ok(checkMove({n:3,kind:'aim',angle:12.5,power:40,cue:{x:20,y:30},call:'pull'}));
 assert.equal(checkMove({n:3,kind:'aim',angle:12.5,power:40}),false);
 assert.ok(checkMove({n:4,kind:'state',end:[{id:0,x:1,y:2,active:true}],m:{turn:'human'}}));
 assert.equal(checkMove({n:4,kind:'state',m:{turn:'nobody'}}),false);assert.equal(checkMove({n:4,kind:'shot',angle:1,power:1,cue:{x:1,y:1},m:{turn:'human'}}),false);
 assert.ok(checkMove({n:5,kind:'net',call:'rtt:120'}));assert.equal(checkMove({n:5,kind:'net',call:'rtt:abc'}),false);assert.equal(checkMove({n:5,kind:'net'}),false);});
test('resume and presence messages',()=>{
 assert.deepEqual(parseServer('{"t":"resumed","code":"ABCD2345","game":"nine","role":"guest","opponent":"Bo<x>","here":true}'),{t:'resumed',code:'ABCD2345',game:'nine',role:'guest',opponent:'Box',here:true});
 assert.equal(parseServer('{"t":"resumed","code":"ABCD2345","game":"nine","role":"admin"}'),null);
 assert.deepEqual(parseServer('{"t":"away","x":1}'),{t:'away'});assert.deepEqual(parseServer('{"t":"back"}'),{t:'back'});});
