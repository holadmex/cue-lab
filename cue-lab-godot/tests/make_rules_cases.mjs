// Plays seeded frames with the JS engine + rules and records every rules decision
// (match before, objects, shot result, match after) for core/rules.gd to reproduce.
import {simulate,setTableProfile,W,H,R} from '../../cue-lab-local/dist/physics.mjs';
import {makeRack,respotColours,snookerSpots,inD} from '../../cue-lab-local/dist/games.mjs';
import {createMatch,resolveShot,legalTargets} from '../../cue-lab-local/dist/match.mjs';
import {snookered} from '../../cue-lab-local/dist/snooker.mjs';
import fs from 'fs';
let seed=7;const rnd=()=>{seed=(seed*16807)%2147483647;return seed/2147483647;};
const clone=o=>JSON.parse(JSON.stringify(o));
const steps=[],racks=[],respots=[],snooks=[];
for(const game of ['eight','uk','nine','snooker'])for(let frame=0;frame<6;frame++){
 const rk=makeRack(game,rnd);racks.push({game,seq:[],cue:rk.cue,objects:rk.objects});
 let {cue,objects}=rk;let m=createMatch(['easy','medium','hard'][frame%3],game,frame%2?'cpu':'human');m.tieBreaker='human';
 for(let shot=0;shot<45&&!m.winner;shot++){
  setTableProfile(game);
  const legal=legalTargets(m,objects),live=objects.filter(b=>b.active!==false);
  const tgt=live.find(b=>b.id===legal[Math.floor(rnd()*legal.length)])||live[0];if(!tgt)break;
  const angle=Math.atan2(tgt.y-cue.y,tgt.x-cue.x)*180/Math.PI+(rnd()-.5)*(m.breaking?1:9);
  const result=simulate({game,cue,objects,angle,power:m.breaking?90:15+rnd()*60,top:rnd()*1.6-.8,side:rnd()*1.6-.8,record:false});
  if(rnd()<.05)result.timeout=true;
  const before=clone(m),objs=clone(objects),res={events:result.events,startCue:result.startCue,angle:result.angle,end:result.end,timeout:result.timeout};
  const out=resolveShot(m,objects,result);
  steps.push({match:before,objects:objs,result:clone(res),out:clone(out)});
  // advance the table the way the app does (simplified)
  objects=result.end.slice(1).map(b=>({id:b.id,x:b.x,y:b.y,active:b.active!==false}));
  cue={x:result.end[0].x,y:result.end[0].y,id:0,active:true};
  if(result.end[0].active===false||out.ballInHand){cue=game==='snooker'?{x:58,y:H/2+14,id:0,active:true}:{x:W*.23,y:H/2,id:0,active:true};}
  if(out.respotEight){const e=objects.find(b=>b.id===8);Object.assign(e,{x:W*.75,y:H/2,active:true});}
  if(out.respot?.length){if(game==='nine'){const b=objects.find(b=>b.id===9);Object.assign(b,{x:W*.75,y:H/2,active:true});}
   else{const ids=[...out.respot],before=clone(objects);respotColours(objects,out.respot,cue);respots.push({objects:before,ids,cue:clone(cue),out:clone(objects)});}}
  if(game==='snooker'&&out.phase==='colour'&&!out.foul)out.nomination=null;
  if(game==='snooker'){const ids=legalTargets(out,objects);snooks.push({cue:clone(cue),objects:clone(objects),ids,out:snookered(cue,objects,ids),inD:inD(cue)});}
  m=out;
 }
}
fs.writeFileSync(new URL('./rules_cases.json',import.meta.url),JSON.stringify({steps,respots,snooks}));
const fouls=steps.filter(s=>s.out.foul).length,wins=steps.filter(s=>s.out.winner).length;
console.log('steps',steps.length,'fouls',fouls,'wins',wins,'respots',respots.length,'snooker checks',snooks.length);
const kinds={};for(const s of steps)if(s.out.foul)kinds[s.out.foul.replace(/[0-9]/g,'')]=(kinds[s.out.foul]||0)+1;console.log(kinds);
