import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import {checkMove,cleanState} from '../dist/online.mjs';
import {simulate,setTableProfile} from '../dist/physics.mjs';
import {bankOutcome} from '../dist/bank-target.mjs';
import {makeRack,inD} from '../dist/games.mjs';
import {resolveSnooker} from '../dist/snooker.mjs';
import {createMatch,resolveShot} from '../dist/match.mjs';
import {computerShot} from '../dist/planning.mjs';
import * as progress from '../dist/progression.mjs';
import {validPhoto} from '../dist/avatars.mjs';

test('online cleanState strictly drops malformed field types and checkMove rejects bad end items',()=>{
 const cleaned=cleanState({turn:'human',scores:'crash',fouls:null,respot:123,clearance:-5,phase:'evil',groups:{human:'bad',cpu:'stripes'},v:999999999});
 assert.deepEqual(cleaned,{turn:'human'});
 assert.equal(checkMove({n:1.5,kind:'shot',angle:0,power:20,cue:{x:50,y:50}}),false);
 assert.equal(checkMove({n:1,kind:'state',end:[{id:1,x:10,y:10,active:true,extra:1}],m:{turn:'human'}}),false);
 assert.equal(checkMove({n:1,kind:'state',end:[{id:1,x:10,y:10,active:true},{id:1,x:20,y:20,active:true}],m:{turn:'human'}}),false);
});

test('physics simulate safely clamps extreme power and non-finite inputs',()=>{
 const r=simulate({cue:{x:50,y:56},objects:[{id:1,x:140,y:56,active:true}],angle:NaN,power:1e9,top:Infinity,side:NaN,record:false});
 assert.equal(r.end.every(b=>Number.isFinite(b.x)&&Number.isFinite(b.y)),true);
});

test('bankOutcome rejects a direct pot that only clips a pocket jaw',()=>{
 const jawPot={events:[{type:'contact',balls:[0,1],t:.1},{type:'rail',ball:1,jaw:true,x:222,y:3,t:.49},{type:'pot',ball:1,pocket:2,t:.5}]};
 assert.equal(bankOutcome(jawPot,1,2,'any').success,false);
});

test('resolveSnooker does not mutate result.end in place on a foul with potted colour',()=>{
 setTableProfile('snooker');
 const rack=makeRack('snooker');
 const end=[{...rack.cue,active:true},...rack.objects.map(b=>b.id===21?{...b,active:false}:{...b})];
 const match={game:'snooker',turn:'human',phase:'red',scores:{human:0,cpu:0},breaking:false,ballInHand:false};
 const res={startCue:rack.cue,angle:0,events:[{type:'contact',balls:[0,21],t:.1},{type:'pot',ball:21,pocket:2,t:.2}],end};
 resolveSnooker(match,rack.objects,res);
 assert.equal(end.find(b=>b.id===21).active,false);
});

test('eight-ball timeout on break awards ball in hand behind the line instead of illegal break',()=>{
 const m=createMatch('medium','eight','human');
 const out=resolveShot(m,[{id:1,x:160,y:56,active:true}],{events:[],timeout:true,startCue:{x:40,y:56}});
 assert.equal(out.ballInHand,true);
 assert.equal(out.placement,'head');
});

test('snooker AI ball-in-hand finds legal D spot even when old coarse grid points are occupied',()=>{
 setTableProfile('snooker');
 const objects=[
  {id:1,x:62,y:78,active:true},{id:2,x:46,y:94,active:true},{id:3,x:62,y:94,active:true},{id:4,x:62,y:110,active:true},
  {id:5,x:220,y:90,active:true}
 ];
 const m={...createMatch('easy','snooker','cpu'),breaking:false,ballInHand:true,placement:'D'};
 const shot=computerShot({cue:{x:200,y:50,id:0},objects,game:'snooker',top:0,side:0},m,{random:()=>.5});
 assert.ok(shot.cue,'should find a spot inside the D');
 assert.ok(inD(shot.cue),'spot must be inside the D');
});

test('progression load sanitizes corrupted storage and weekActivity stays bounded',()=>{
 const bad=JSON.stringify({daily:1e9,bestDaily:-5,dayMatches:'99',seen:[123,'ok'],titles:{'eight:hard':2,'evil:key':99}});
 const loaded=progress.load({getItem:()=>bad});
 assert.equal(loaded.daily,10000);
 assert.equal(loaded.bestDaily,0);
 assert.deepEqual(loaded.seen,['ok']);
 assert.deepEqual(loaded.titles,{'eight:hard':2});
 assert.equal(progress.weekActivity({...loaded,daily:1e9,lastDay:20000},20000).length,7);
});

test('validPhoto accepts base64 raster data URLs and rejects unsafe URLs',()=>{
 assert.equal(validPhoto('data:image/jpeg;base64,/9j/4AAQ'),true);
 assert.equal(validPhoto('data:image/svg+xml;base64,PHN2Zz4='),false);
 assert.equal(validPhoto('https://evil.example/x.png'),false);
 assert.equal(validPhoto('javascript:alert(1)'),false);
});

test('Android native hardening checks (MP4 streaming, Back bridge, Store debug-only test ID)',()=>{
 const main=fs.readFileSync(new URL('../android/src/com/cuelab/practice/MainActivity.java',import.meta.url),'utf8');
 assert.ok(main.includes('openFd(name)'), 'MainActivity should stream MP4 via AssetFileDescriptor');
 assert.ok(!main.includes('ByteArrayOutputStream'), 'MainActivity should not copy entire MP4 into ByteArrayOutputStream');
 assert.ok(main.includes('cueLabBack'), 'MainActivity should route Back through window.cueLabBack');
 assert.ok(main.includes('setDecorFitsSystemWindows(false)'), 'MainActivity should enable explicit edge-to-edge on API 30+');
 const v35Path=new URL('../android/res/values-v35/styles.xml',import.meta.url);
 assert.ok(fs.existsSync(v35Path) && fs.readFileSync(v35Path,'utf8').includes('>always<'), 'API 35+ style should use non-deprecated always cutout mode');
 const storePath=new URL('../android/src/com/cuelab/practice/Store.java',import.meta.url);
 if(fs.existsSync(storePath)){
  const storeJava=fs.readFileSync(storePath,'utf8');
  assert.ok(storeJava.includes('if (BuildConfig.DEBUG)'), 'Store test device ID must be DEBUG-only');
  assert.ok(storeJava.includes('AtomicBoolean adShowing'), 'adShowing must be AtomicBoolean');
  assert.ok(storeJava.includes('attempt < 5'), 'acknowledgePurchase should retry on failure');
  assert.ok(storeJava.includes('getOneTimePurchaseOfferDetailsList') && storeJava.includes('setOfferToken'), 'Store must support Play Billing 8 purchase options + offer tokens');
 }
});
