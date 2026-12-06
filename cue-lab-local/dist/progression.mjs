export const rounds=['Quarter-final','Semi-final','Final'];
// Matched computer opponent catalog: every opponent name maps consistently to its matching
// face-off character (young men, mature men, young women, mature women) and portrait avatar.
export const OPPONENTS=[
 {name:'Alex',character:'alex',avatar:'p4'},
 {name:'Marcus',character:'marcus',avatar:'p6'},
 {name:'Victor',character:'victor',avatar:'p9'},
 {name:'Arthur',character:'victor',avatar:'p9'},
 {name:'David',character:'david',avatar:'p2'},
 {name:'Daniel',character:'david',avatar:'p2'},
 {name:'Sam',character:'alex',avatar:'p0'},
 {name:'Amara',character:'amara',avatar:'p8'},
 {name:'Sofia',character:'sofia',avatar:'p1'},
 {name:'Claire',character:'sofia',avatar:'p3'},
 {name:'George',character:'victor',avatar:'p2'},
 {name:'Chloe',character:'amara',avatar:'p1'},
];
export function opponentMeta(name){
 const key=String(name||'').trim().toLowerCase();
 return OPPONENTS.find(o=>o.name.toLowerCase()===key)||null;
}
export function fresh(){return {matchDay:0,dayMatches:0,carbonUntil:0,rewardDay:0,daily:0,bestDaily:0,lastDay:0,days:[],winStreak:0,bestWins:0,titles:{},seen:[],tournament:null};}
export function dayNumber(date=new Date()){return Math.floor(Date.UTC(date.getFullYear(),date.getMonth(),date.getDate())/86400000);}
const nat=(v,max=1e15)=>typeof v==='number'&&Number.isFinite(v)&&v>=0?Math.min(max,Math.floor(v)):0;
const GAMES=['eight','uk','nine','snooker'],LEVELS=['easy','medium','hard'];
function cleanNames(list,max=8){return Array.isArray(list)?list.filter(s=>typeof s==='string'&&s.trim().length>0).map(s=>s.trim().slice(0,24)).slice(0,max):[];}
function cleanTournament(t){
 if(!t||typeof t!=='object'||Array.isArray(t))return null;
 if(typeof t.id!=='string'||!t.id||t.id.length>80||!GAMES.includes(t.game)||!LEVELS.includes(t.level))return null;
 const round=nat(t.round,2),players=cleanNames(t.players,8),entrants=cleanNames(t.entrants,8);
 if(players.length<2||entrants.length!==8)return null;
 const status=['ready','playing','won','lost'].includes(t.status)?(t.status==='playing'?'ready':t.status):'ready';
 const history=Array.isArray(t.history)?t.history.slice(0,3).map(h=>({
  round:typeof h?.round==='string'?h.round.slice(0,24):'',
  players:cleanNames(h?.players,8),
  winners:cleanNames(h?.winners,4),
  results:Array.isArray(h?.results)?h.results.filter(s=>typeof s==='string').map(s=>s.slice(0,80)).slice(0,4):[],
  ...(h?.simulated?{simulated:true}:{}),
 })):[];
 const out={id:t.id,game:t.game,level:t.level,round,players,entrants,history,status,finalAdHandled:!!t.finalAdHandled};
 if(typeof t.champion==='string'&&t.champion.trim())out.champion=t.champion.trim().slice(0,24);
 return out;
}
export function load(storage){try{const p=JSON.parse(storage.getItem('cue-lab-progress'));if(p&&typeof p==='object'&&!Array.isArray(p)&&Array.isArray(p.seen)&&p.titles&&typeof p.titles==='object'&&!Array.isArray(p.titles)){
 const out=fresh();
 out.matchDay=nat(p.matchDay,1e7);out.dayMatches=nat(p.dayMatches,1000);out.carbonUntil=nat(p.carbonUntil,1e15);out.rewardDay=nat(p.rewardDay,1e7);
 out.daily=nat(p.daily,10000);out.bestDaily=nat(p.bestDaily,10000);out.lastDay=nat(p.lastDay,1e7);out.winStreak=nat(p.winStreak,100000);out.bestWins=nat(p.bestWins,100000);
 out.days=Array.isArray(p.days)?[...new Set(p.days.filter(d=>Number.isInteger(d)&&d>=0&&d<1e7))].slice(-366):[];
 out.seen=p.seen.filter(s=>typeof s==='string'&&s.length<=120).slice(-200);
 for(const [k,v] of Object.entries(p.titles))if(/^(eight|uk|nine|snooker):(easy|medium|hard)$/.test(k)&&nat(v,100000)>0)out.titles[k]=nat(v,100000);
 if(nat(p.carbonPending,2)>0)out.carbonPending=nat(p.carbonPending,2);
 if(nat(p.streakRewards,100000)>0)out.streakRewards=nat(p.streakRewards,100000);
 if(nat(p.notifiedStreakRewards,100000)>0)out.notifiedStreakRewards=nat(p.notifiedStreakRewards,100000);
 if(typeof p.professionalRewardId==='string'&&p.professionalRewardId.length<=80)out.professionalRewardId=p.professionalRewardId;
 if(typeof p.notifiedProfessionalId==='string'&&p.notifiedProfessionalId.length<=80)out.notifiedProfessionalId=p.notifiedProfessionalId;
 // Persist active in-progress tournament so closing the app before a Semi-final or Final never wipes progress.
 const savedT=cleanTournament(p.tournament);
 if(savedT&&(savedT.status==='ready'||savedT.status==='playing'))out.tournament=savedT;
 return out;}}catch{}return fresh();}
export function save(storage,p){try{
 const t=p.tournament&&!['won','lost'].includes(p.tournament.status)?cleanTournament(p.tournament):null;
 storage.setItem('cue-lab-progress',JSON.stringify({...p,tournament:t}));
}catch{}}
export function activeDay(p,day=dayNumber()){if(day<=p.lastDay)return false;p.daily=day===p.lastDay+1?p.daily+1:1;p.lastDay=day;p.days=[...new Set([...(p.days||[]),day])].slice(-366);p.bestDaily=Math.max(p.bestDaily,p.daily);return true;}
export function currentDaily(p,day=dayNumber()){return day-p.lastDay>1?0:p.daily;}
const MAX_CARBON_STACK_MS=48*3600000;
// A won Carbon reward waits (at most 2 days of it) until the player watches a rewarded ad to unlock it (user, 6 Dec 2026).
function addCarbonReward(p){p.carbonPending=Math.min(2,(p.carbonPending||0)+1);}
export function carbonPending(p){return p.carbonPending||0;}
// Turns the waiting reward into Carbon time: 24 h per reward, never more than 48 h ahead.
export function unlockCarbon(p,now=Date.now()){const n=p.carbonPending||0;if(!n)return false;p.carbonUntil=Math.min(now+MAX_CARBON_STACK_MS,Math.max(now,p.carbonUntil||0)+n*86400000);p.carbonPending=0;return true;}
export function record(p,id,won,day=dayNumber(),qualifies=true,now=Date.now(),rewardEligible=true){
 if(p.seen.includes(id))return false;
 p.seen.push(id);p.seen=p.seen.slice(-200);
 if(qualifies){
  if(day>p.matchDay){p.matchDay=day;p.dayMatches=0;}
  if(day===p.matchDay){
   p.dayMatches++;
   // 1 completed match in a day earns the daily streak day (so Snooker & casual players keep their flame alive).
   if(p.dayMatches>=1&&day>p.rewardDay){activeDay(p,day);p.rewardDay=day;}
  }
 }
 p.winStreak=won?p.winStreak+1:0;p.bestWins=Math.max(p.bestWins,p.winStreak);
 // Every 5 wins in a row (Intermediate, Professional, or Online — never Easy farming) unlocks Carbon for 24h (capped at 48h).
 if(won&&qualifies&&rewardEligible&&p.winStreak>0&&p.winStreak%5===0){
  addCarbonReward(p);
  p.streakRewards=(p.streakRewards||0)+1;
 }
 return true;
}
export function newTournament(game,level,name='You',rng=Math.random,excludeChar=null){
 const exName=String(name||'').trim().toLowerCase();
 const names=OPPONENTS.filter(o=>o.name.toLowerCase()!==exName&&(!excludeChar||o.character!==excludeChar)).map(o=>o.name);
 for(let i=names.length-1;i>0;i--){const j=Math.floor(rng()*(i+1));[names[i],names[j]]=[names[j],names[i]];}
 return {id:Date.now().toString(36)+'-'+rng().toString(36).slice(2),game,level,round:0,players:[name,...names.slice(0,7)],entrants:[name,...names.slice(0,7)],history:[],status:'ready',finalAdHandled:false};
}
export function finishRound(p,won,rng=Math.random,qualifies=true){
 const t=p.tournament;if(!t||t.status!=='playing')return false;
 const id=t.id+':'+t.round;
 if(!record(p,id,won,dayNumber(),qualifies,Date.now(),t.level!=='easy'))return false;
 const winners=[t.players[won?0:1]];
 const results=[`${t.players[won?0:1]} beat ${t.players[won?1:0]}`];
 for(let i=2;i<t.players.length;i+=2){const j=rng()<.5?i:i+1;winners.push(t.players[j]);results.push(`${t.players[j]} beat ${t.players[j===i?i+1:i]}`);}
 t.history.push({round:rounds[t.round],players:[...t.players],winners:[...winners],results});
 if(!won){t.status='lost';completeBracket(t,rng);}
 else if(t.round===2){
  t.status='won';const key=t.game+':'+t.level;p.titles[key]=(p.titles[key]||0)+1;
  if(t.level==='hard'||t.level==='medium'){
   addCarbonReward(p);
   p.professionalRewardId=t.id;
  }
 }else{t.players=winners;t.round++;t.status='ready';}
 return true;
}
export function finalAdDue(t,w,now=Date.now()){return t?.round===2&&!t.finalAdHandled&&!w.adsRemoved;}

export function bracketStages(t){
 const oldPlayers=h=>h?.players||h?.results?.flatMap(r=>r.split(' beat '))||[];
 const oldWinners=h=>h?.winners||h?.results?.map(v=>v.split(' beat ')[0])||[];
 return [t.entrants||oldPlayers(t.history[0]).length&&oldPlayers(t.history[0])||t.players,
 oldWinners(t.history[0]),oldWinners(t.history[1])];
}
export function weekActivity(p,today=dayNumber()){
 const weekday=new Date(today*86400000).getUTCDay(),monday=today-((weekday+6)%7);
 const known=new Set(p.days||[]);const span=Math.min(366,Math.max(0,Math.floor(p.daily||0)));for(let i=0;i<span;i++)known.add(p.lastDay-i);
 return Array.from({length:7},(_,i)=>({day:monday+i,done:known.has(monday+i),today:monday+i===today,future:monday+i>today}));
}

export function dailyMatches(p,day=dayNumber()){return p.matchDay===day?Math.min(5,p.dayMatches):0;}
export function carbonActive(p,now=Date.now()){return (p.carbonUntil||0)>now;}

// Remaining matches are simulated after elimination, preserving every pairing.
export function completeBracket(t,rng=Math.random){
 if(!t||t.status!=='lost')return;
 while(t.history.length<3){const players=t.history.at(-1).winners,winners=[],results=[];for(let i=0;i<players.length;i+=2){const j=rng()<.5?i:i+1;winners.push(players[j]);results.push(`${players[j]} beat ${players[j===i?i+1:i]}`);}t.history.push({round:rounds[t.history.length],players:[...players],winners,results,simulated:true});}
 t.champion=t.history[2].winners[0];
}
