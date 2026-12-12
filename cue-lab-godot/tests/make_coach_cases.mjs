// COACH plans made by the JS (tests/coach_ref.mjs) for core/coach.gd to reproduce exactly.
// node tests/make_coach_cases.mjs [count]   then   godot --headless --path . res://tests/coach_match.tscn
import {coachPlan} from './coach_ref.mjs';
import fs from 'fs';
const N=+(process.argv[2]||40),STEP=+(process.argv[3]||11),START=+(process.argv[4]||0);
const data=JSON.parse(fs.readFileSync(new URL('./rules_cases.json',import.meta.url)));
const cases=[];let k=0;
const q=v=>Math.round(v*1024)/1024; // exactly representable: Godot's JSON reader can be a bit off on long decimals
for(let i=START;i<data.steps.length&&cases.length<N;i+=STEP){
 const s=data.steps[i];if(s.match.winner||s.match.breaking)continue;
 const match={...s.match,turn:'human',breaking:false,ballInHand:false};
 const cue=s.result.end[0].active!==false?{x:q(s.result.end[0].x),y:q(s.result.end[0].y),id:0,active:true}:{x:s.match.game==='snooker'?58:56,y:s.match.game==='snooker'?100:56,id:0,active:true};
 const objects=s.result.end.slice(1).map(b=>({id:b.id,x:q(b.x),y:q(b.y),active:b.active!==false}));
 if(objects.every(b=>!b.active))continue;
 const state={game:match.game,cue,objects};
 const solo=k++%4===3;if(solo)match.solo=true; // practice: two options
 const polish=k%3!==0;
 const free=k%5===4; // free practice: no match at all
 const t0=performance.now();const out=coachPlan(state,free?null:match,{polish});const ms=performance.now()-t0;
 cases.push({state,match:free?null:match,game:match.game,polish,out,ms});
}
fs.writeFileSync(new URL('./coach_cases.json',import.meta.url),JSON.stringify({cases}));
const by={};for(const c of cases){const q=c.game+(c.match?'':'(free)')+'/'+c.out.kind;by[q]=(by[q]||0)+1;}
console.log('cases',cases.length,JSON.stringify(by),'avg JS ms',(cases.reduce((a,c)=>a+c.ms,0)/cases.length).toFixed(0),'max',Math.max(...cases.map(c=>c.ms)).toFixed(0));
