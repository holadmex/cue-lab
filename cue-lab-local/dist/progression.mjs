export const rounds=['Quarter-final','Semi-final','Final'];
export function fresh(){return {matchDay:0,dayMatches:0,carbonUntil:0,rewardDay:0,daily:0,bestDaily:0,lastDay:0,days:[],winStreak:0,bestWins:0,titles:{},seen:[],tournament:null};}
export function dayNumber(date=new Date()){return Math.floor(Date.UTC(date.getFullYear(),date.getMonth(),date.getDate())/86400000);}
export function load(storage){try{const p=JSON.parse(storage.getItem('cue-lab-progress'));if(p&&Array.isArray(p.seen)&&p.titles&&typeof p.titles==='object')return {...fresh(),...p,tournament:null};}catch{}return fresh();}
export function save(storage,p){try{storage.setItem('cue-lab-progress',JSON.stringify({...p,tournament:null}));}catch{}}
export function activeDay(p,day=dayNumber()){if(day<=p.lastDay)return false;p.daily=day===p.lastDay+1?p.daily+1:1;p.lastDay=day;p.days=[...new Set([...(p.days||[]),day])].slice(-366);p.bestDaily=Math.max(p.bestDaily,p.daily);return true;}
export function currentDaily(p,day=dayNumber()){return day-p.lastDay>1?0:p.daily;}
export function record(p,id,won,day=dayNumber(),qualifies=true,now=Date.now()){if(p.seen.includes(id))return false;p.seen.push(id);p.seen=p.seen.slice(-200);if(qualifies){if(day>p.matchDay){p.matchDay=day;p.dayMatches=0;}if(day===p.matchDay){p.dayMatches++;// 5 matches in a day earn a streak day only: no cue is earned just by playing (user, 2 Dec 2026).
  if(p.dayMatches>=5&&day>p.rewardDay){activeDay(p,day);p.rewardDay=day;}}}p.winStreak=won?p.winStreak+1:0;p.bestWins=Math.max(p.bestWins,p.winStreak);
 // Every 5 wins in a row (1 on 1 against the computer) also unlocks the Carbon cue for 24 hours.
 if(won&&qualifies&&p.winStreak>0&&p.winStreak%5===0){p.carbonUntil=Math.max(now,p.carbonUntil||0)+86400000;p.streakRewards=(p.streakRewards||0)+1;}return true;}
export function newTournament(game,level,name='You',rng=Math.random){const names=['Alex','Jordan','Sam','Riley','Morgan','Casey','Taylor','Jamie','Charlie'].filter(n=>n!==name);for(let i=names.length-1;i>0;i--){const j=Math.floor(rng()*(i+1));[names[i],names[j]]=[names[j],names[i]];}return {id:Date.now().toString(36)+'-'+rng().toString(36).slice(2),game,level,round:0,players:[name,...names.slice(0,7)],entrants:[name,...names.slice(0,7)],history:[],status:'ready',finalAdHandled:false};}
export function finishRound(p,won,rng=Math.random,qualifies=true){const t=p.tournament;if(!t||t.status!=='playing')return false;const id=t.id+':'+t.round;if(!record(p,id,won,dayNumber(),qualifies))return false;const winners=[t.players[won?0:1]];const results=[`${t.players[won?0:1]} beat ${t.players[won?1:0]}`];for(let i=2;i<t.players.length;i+=2){const j=rng()<.5?i:i+1;winners.push(t.players[j]);results.push(`${t.players[j]} beat ${t.players[j===i?i+1:i]}`);}t.history.push({round:rounds[t.round],players:[...t.players],winners:[...winners],results});if(!won){t.status='lost';completeBracket(t,rng);}else if(t.round===2){t.status='won';const key=t.game+':'+t.level;p.titles[key]=(p.titles[key]||0)+1;if(t.level==='hard'||t.level==='medium'){p.carbonUntil=Math.max(Date.now(),p.carbonUntil||0)+86400000;p.professionalRewardId=t.id;}}else{t.players=winners;t.round++;t.status='ready';}return true;}
export function finalAdDue(t,w,now=Date.now()){return t?.round===2&&!t.finalAdHandled&&!w.adsRemoved;}

export function bracketStages(t){
 const oldPlayers=h=>h?.players||h?.results?.flatMap(r=>r.split(' beat '))||[];
 const oldWinners=h=>h?.winners||h?.results?.map(r=>r.split(' beat ')[0])||[];
 return [t.entrants||oldPlayers(t.history[0]).length&&oldPlayers(t.history[0])||t.players,
 oldWinners(t.history[0]),oldWinners(t.history[1])];
}
export function weekActivity(p,today=dayNumber()){
 const weekday=new Date(today*86400000).getUTCDay(),monday=today-((weekday+6)%7);
 const known=new Set(p.days||[]);for(let i=0;i<p.daily;i++)known.add(p.lastDay-i);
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
