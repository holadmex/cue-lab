// Computer shots chosen by the JS planner (no time limits, seeded random) for core/planner.gd to reproduce.
import {computerShot} from '../../cue-lab-local/dist/planning.mjs';
import fs from 'fs';
Date.now=()=>0; // no time budgets: the search runs to the end in both engines
const data=JSON.parse(fs.readFileSync(new URL('./rules_cases.json',import.meta.url)));
const cases=[];let pick=0;
for(let i=0;i<data.steps.length&&cases.length<48;i+=13){
 const s=data.steps[i];if(s.match.winner)continue;
 const diffs=['easy','medium','hard'];const match={...s.match,turn:'cpu',difficulty:diffs[pick++%3]};
 if(match.game==='snooker'&&match.difficulty==='hard'&&!match.proChanceAt)match.proChanceAt=[30,50];
 const cue=s.result.startCue&&s.result.end[0].active!==false?{x:s.result.end[0].x,y:s.result.end[0].y,id:0,active:true}:{x:s.match.game==='snooker'?58:56,y:s.match.game==='snooker'?100:56,id:0,active:true};
 const objects=s.result.end.slice(1).map(b=>({id:b.id,x:b.x,y:b.y,active:b.active!==false}));
 if(objects.every(b=>!b.active))continue;
 const state={game:match.game,cue,objects};
 let seed=1000+i;const random=()=>{seed=(seed*16807)%2147483647;return seed/2147483647;};
 const t0=performance.now();const out=computerShot(state,match,{random});const ms=performance.now()-t0;
 cases.push({seed:1000+i,state,match,out:{angle:out.angle,power:out.power,top:out.top||0,side:out.side||0,cue:out.cue||null,ball:out.ball??null,pocket:out.pocket??null,contact:out.contact??null,planMiss:!!out.planMiss,inOff:!!out.inOff,checked:out.checked},ms});
}
fs.writeFileSync(new URL('./planner_cases.json',import.meta.url),JSON.stringify({cases}));
const by={};for(const c of cases){const k=c.match.game+'/'+c.match.difficulty;by[k]=(by[k]||0)+1;}
console.log('cases',cases.length,JSON.stringify(by),'avg JS ms',(cases.reduce((a,c)=>a+c.ms,0)/cases.length).toFixed(0),'max',Math.max(...cases.map(c=>c.ms)).toFixed(0));
