// Bank power window (user, 3 Dec 2026: "on locating the angle it should tell you the exact shot power you need").
// For the current aim and spin, the object ball's bank is simulated across the power range with only the white and
// that ball on the table (fast), every 5% from 10% to 100%, then each run of working powers is measured to 1%.
// A bank counts when the ball drops after 1 to 3 cushions and the white stays up.
// Only a dependable window is offered (user, 3 Dec 2026: the guide said a power and the ball still missed): it must
// pot across at least MIN_WIDTH% of power, so a pull a little off still goes in. Lucky single powers (a 3-cushion
// route that happens to drop at exactly 45%) are never suggested. Fewer cushions win over more; then the wider window.
// Every advertised integer power is checked with all balls present. If no dependable real-table
// range survives, return blocked:true; the UI must not offer its power as a recommendation.
// Returns {pocket,min,max,power,rails,route,blocked,at}; pocket is null when there is no dependable window.
import {simulate,setTableProfile} from './physics.mjs';
import {straightBankPath} from './guide.mjs';

export const BANK_POWERS=Array.from({length:19},(_,i)=>10+5*i);
export const MIN_WIDTH=5;

// The pocket a bank drops in (1-3 cushions after the white's contact, no scratch), else -1. With withRails the
// cushion count is returned too.
export function bankPots(result,id,withRails=false){
 const miss=withRails?{pocket:-1,rails:0}:-1;
 const pot=result.events.find(e=>e.type==='pot'&&e.ball===id);if(!pot||result.events.some(e=>e.type==='scratch'))return miss;
 const c=result.events.find(e=>e.type==='contact'&&e.balls.includes(0));if(!c||!c.balls.includes(id))return miss;
 // A second touch from the white (or any ball) on the way spoils the route: not a clean bank.
 if(result.events.some(e=>e.type==='contact'&&e.t>c.t+.02&&e.t<pot.t&&e.balls.includes(id)))return miss;
 const rails=result.events.filter(e=>e.type==='rail'&&!e.jaw&&e.ball===id&&e.t>c.t&&e.t<pot.t).length; // a pocket jaw is not a cushion
 if(rails<1||rails>3)return miss;return withRails?{pocket:pot.pocket,rails}:pot.pocket;
}

// All live markers come from one simulation at one aim, spin and power.
export function bankGuide(result,id){
 const pocket=bankPots(result,id),foul=result.events.some(e=>e.type==='scratch');
 const contact=result.events.find(e=>e.type==='contact'&&e.balls.includes(0)&&e.balls.includes(id));
 const rail=contact&&result.events.find(e=>e.type==='rail'&&!e.jaw&&e.ball===id&&e.t>contact.t);
 const ghost=contact?.pos?.[0];
 return {pocket,foul,ghost:ghost?[ghost.x??ghost[0],ghost.y??ghost[1]]:null,
  rail:rail?[rail.bx,rail.by]:null,
  railSide:rail?(Math.abs(rail.nx)>Math.abs(rail.ny)?(rail.nx>0?'left':'right'):(rail.ny>0?'top':'bottom')):null};
}

export function bankWindow(state,shot,id){
 setTableProfile(state.game||'eight');
 const ball=state.objects.find(b=>b.id===id&&b.active!==false);if(!ball)return null;
 const two={cue:{...state.cue,id:0,active:true},objects:[{...ball}],game:state.game||'eight'};
 const memo=new Map(),at=p=>{if(!memo.has(p))memo.set(p,bankPots(simulate({...two,...shot,power:p,record:false}),id,true));return memo.get(p);};
 const coarse=BANK_POWERS.map(at);
 // Each coarse run, measured to 1% at both ends (same pocket, same cushion count).
 const runs=[];
 for(let i=0;i<coarse.length;i++){const k=coarse[i];if(k.pocket<0)continue;let j=i;while(j+1<coarse.length&&coarse[j+1].pocket===k.pocket&&coarse[j+1].rails===k.rails)j++;
  const same=p=>{const r=at(p);return r.pocket===k.pocket&&r.rails===k.rails;};
  let min=BANK_POWERS[i],max=BANK_POWERS[j];while(min>2&&same(min-1))min--;while(max<100&&same(max+1))max++;
  runs.push({pocket:k.pocket,rails:k.rails,min,max});i=j;}
 runs.sort((a,b)=>a.rails-b.rails||(b.max-b.min)-(a.max-a.min));
 const out={pocket:null,min:null,max:null,power:null,rails:null,route:[],blocked:false,at:coarse.map(k=>k.pocket)};
 // Inside a run every 1% is checked too (a bank can drop at 50% and 55% but not 52%): the widest unbroken stretch.
 let best=null,fallback=null;
 const realMemo=new Map(),realAt=p=>{if(!realMemo.has(p))realMemo.set(p,bankPots(simulate({...state,cue:two.cue,game:two.game,...shot,power:p,record:false}),id,true));return realMemo.get(p);};
 for(const r of runs){if(r.max-r.min+1<MIN_WIDTH)continue;fallback??=r;let lo=null,top=null;
  for(let p=r.min;p<=r.max+1;p++){const ok=p<=r.max&&(k=>k.pocket===r.pocket&&k.rails===r.rails)(realAt(p));
   if(ok&&lo==null)lo=p;if(!ok&&lo!=null){if(!top||p-1-lo>top.max-top.min)top={min:lo,max:p-1};lo=null;}}
  if(top&&top.max-top.min+1>=MIN_WIDTH){best={...r,...top};break;}}
 if(!best&&!fallback)return out;
 const blocked=!best;best??=fallback;
 const power=Math.round((best.min+best.max)/2);
 // On the real table, with every ball.
 const shown=simulate({...state,cue:two.cue,game:two.game,...shot,power,record:true});
 const route=blocked?straightBankPath(simulate({...two,...shot,power,record:true}),id):straightBankPath(shown,id);
 return {...out,pocket:best.pocket,min:best.min,max:best.max,power,rails:best.rails,route,blocked,guide:blocked?null:bankGuide(shown,id),angle:shot.angle};
}
