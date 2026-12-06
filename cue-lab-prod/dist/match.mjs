import {W} from './physics.mjs';
import {resolveSnooker,snookerTargets} from './snooker.mjs';
export const groupOf=id=>id>=1&&id<=7?'solids':id>=9&&id<=15?'stripes':null;
// What players read: Red & Yellow calls the groups reds and yellows.
export const groupLabel=(game,g)=>game==='uk'?({solids:'reds',stripes:'yellows'}[g]??g):g;
export const other=p=>p==='human'?'cpu':'human';
// Snooker Professional: the frame scores at which it gives its two chances, drawn at random for every frame
// (first at 15-60 points, second 12-42 points after that), so the miss never comes at the same score.
export function proChancePoints(random=Math.random){const a=15+Math.floor(random()*46);return [a,a+12+Math.floor(random()*31)];}
export function createMatch(difficulty='medium',game='eight',breaker='human'){return {difficulty,game,...(game==='snooker'&&difficulty==='hard'?{proChanceAt:proChancePoints()}:{}),turn:breaker,breaker,groups:null,breaking:true,ballInHand:true,placement:game==='snooker'?'D':'head',winner:null,scores:{human:0,cpu:0},phase:'red',clearance:16,breakScore:0,fouls:{human:0,cpu:0},message:breaker==='human'?'Your break.':'Opponent breaks.'};}
export function legalTargets(match,objects,player=match.turn){
 if(match.game==='snooker')return snookerTargets(match,objects);
 if(match.game==='nine'){const ids=objects.filter(b=>b.active!==false).map(b=>b.id);return ids.length?[Math.min(...ids)]:[];}
 const live=objects.filter(b=>b.active!==false),group=match.groups?.[player];
 if(match.breaking)return live.map(b=>b.id);
 if(!group)return live.filter(b=>b.id!==8).map(b=>b.id);
 const own=live.filter(b=>groupOf(b.id)===group);return own.length?own.map(b=>b.id):[8];
}
export function resolveShot(match,objects,result){
 // Snooker: shots in a row in which nobody scored (safety exchanges); the computer breaks the deadlock at 5.
 if(match.game==='snooker'){const out=resolveSnooker(match,objects,result),me=match.turn,scored=(out.scores?.[me]||0)>(match.scores?.[me]||0);out.dryRun=scored?0:(match.dryRun||0)+1;return out;}
 if(match.game==='nine')return resolveNine(match,objects,result);
 const m=structuredClone(match),player=m.turn,opponent=other(player),legal=legalTargets(m,objects),events=result.events;
 const first=events.find(e=>e.type==='contact'&&e.balls.includes(0));
 const hit=first?.balls.find(id=>id!==0),pots=events.filter(e=>e.type==='pot'),eight=pots.some(e=>e.ball===8);
 let foul=events.some(e=>e.type==='scratch')?'Cue ball foul':!first?'No object ball hit':!legal.includes(hit)?'Wrong ball hit first':null;
 if(!foul&&!pots.length&&!events.some(e=>e.type==='rail'&&e.t>=first.t))foul='No ball reached a cushion after first contact';
 if(!foul&&m.breaking&&!pots.length&&new Set(events.filter(e=>e.type==='rail'&&e.ball!==0&&e.t>=first.t).map(e=>e.ball)).size<4)foul='Illegal break: four object balls must reach cushions';
 // WPA 4.3(d): a break that misses the rack or drives no ball to a cushion is an illegal break too (except shot-clock timeout).
 if(m.breaking&&!result.timeout&&(foul==='No object ball hit'||foul==='No ball reached a cushion after first contact'))foul='Illegal break: four object balls must reach cushions';
 if(!foul&&m.placement==='head'&&result.startCue&&result.startCue.x>W/4)foul='Cue ball beyond the break line';
 if(eight&&!m.breaking){m.foul=foul;m.winner=!foul&&legal.includes(8)?player:opponent;m.message=m.winner==='human'?'You win!':(m.opponentName||'Computer')+' wins.';m.ballInHand=false;return m;}
 m.respotEight=eight&&m.breaking;
 const breakShot=m.breaking,illegalBreak=breakShot&&!!foul&&foul.startsWith('Illegal break');
 if(!foul&&!m.groups&&!m.breaking){const p=pots.find(e=>groupOf(e.ball));if(p){const g=groupOf(p.ball);m.groups={[player]:g,[opponent]:g==='solids'?'stripes':'solids'};}}
 // WPA 4.3: a ball pocketed on a legal break (the 8 included, which is
 // re-spotted) keeps the breaker at the table.
 const scored=pots.some(e=>e.ball!==8&&(!m.groups||groupOf(e.ball)===m.groups[player]))||(breakShot&&!foul&&pots.length>0);
 m.turn=!foul&&scored?player:opponent;m.foul=foul;m.breaking=false;
 // WPA 4.3(d),(h): after an illegal break the incoming player takes the table
 // as it lies; any other foul on the break gives cue ball in hand behind the
 // head string. Fouls after the break give cue ball in hand anywhere (4.9).
 m.ballInHand=!!foul&&!illegalBreak;m.placement=breakShot&&foul&&!illegalBreak?'head':null;
 const who=m.turn==='human'?'Your turn':(m.opponentName||'Opponent')+"'s turn";m.message=illegalBreak?`${foul}. ${who} · table as it lies.`:foul?`${foul}. ${who} — ball in hand${m.placement==='head'?' behind the line':''}.`:who+(m.groups?` · ${groupLabel(m.game,m.groups[m.turn])}`:' · open table');
 return m;
}

function resolveNine(match,objects,result){
 const m=structuredClone(match),player=m.turn,opponent=other(player),legal=legalTargets(m,objects),events=result.events;
 const first=events.find(e=>e.type==='contact'&&e.balls.includes(0)),hit=first?.balls.find(id=>id!==0),pots=events.filter(e=>e.type==='pot'),nine=pots.some(e=>e.ball===9),push=m.pushOut&&m.pushOutAvailable;
 let foul=events.some(e=>e.type==='scratch')?'Cue ball foul':!push&&!first?'No object ball hit':!push&&!legal.includes(hit)?'Lowest ball must be hit first':null;
 if(!foul&&!push&&!pots.length&&!events.some(e=>e.type==='rail'&&e.t>=first.t))foul='No rail after contact';
 if(!foul&&m.breaking&&!pots.length&&new Set(events.filter(e=>e.type==='rail'&&e.ball!==0&&(!first||e.t>=first.t)).map(e=>e.ball)).size<4)foul='Break must reach four rails or pot';
 if(!foul&&m.placement==='head'&&result.startCue&&result.startCue.x>W/4)foul='Cue ball beyond the break line';
 m.placement=null;m.respot=nine&&(foul||push)?[9]:[];m.fouls||={human:0,cpu:0};m.fouls[player]=foul?m.fouls[player]+1:0;
 m.winner=m.fouls[player]>=3?opponent:nine&&!foul&&!push?player:null;
 m.pushChoice=push&&!foul;m.pushPlayer=push?player:null;m.pushOutAvailable=m.breaking&&!foul;m.pushOut=false;m.breaking=false;
 m.turn=!foul&&!push&&pots.length?player:opponent;m.ballInHand=!!foul;m.foul=foul;
 const who=m.turn==='human'?'Your turn':(m.opponentName||'Opponent')+"'s turn";m.message=m.winner?(m.winner==='human'?'You win!':(m.opponentName||'Opponent')+' wins.'):(foul?foul+'. ':'')+who+(foul?' · ball in hand':'')+(m.fouls[player]===2?(player==='human'?" · you're on 2 fouls":" · they're on 2 fouls"):'');return m;
}
