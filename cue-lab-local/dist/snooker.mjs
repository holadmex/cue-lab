import {W,H,R} from './physics.mjs';
import {snookerValue as value,inD,respotColours} from './games.mjs';
export function snookerTargets(m,objects){
 const live=objects.filter(b=>b.active!==false);
 if(m.freeBall)return [m.freeBall];
 if(m.phase==='red')return live.filter(b=>b.id<=15).map(b=>b.id);
 if(m.phase==='colour')return m.nomination?[m.nomination]:live.filter(b=>b.id>=16).map(b=>b.id);
 return [m.clearance||16];
}
function clearSegment(a,b,balls,excluded){const dx=b.x-a.x,dy=b.y-a.y,l=dx*dx+dy*dy;return balls.every(o=>{if(o.active===false||excluded.includes(o.id))return true;const t=Math.max(0,Math.min(1,((o.x-a.x)*dx+(o.y-a.y)*dy)/l));return Math.hypot(o.x-a.x-t*dx,o.y-a.y-t*dy)>2*R-.001;});}
export function snookered(cue,objects,ids){
 const legal=objects.filter(b=>b.active!==false&&ids.includes(b.id));
 return !legal.some(b=>{const dx=b.x-cue.x,dy=b.y-cue.y,d=Math.hypot(dx,dy);if(d<=2*R)return true;const a=Math.atan2(dy,dx),offset=Math.asin(2*R/d),length=Math.sqrt(d*d-4*R*R);return [-1,1].every(sign=>clearSegment(cue,{x:cue.x+length*Math.cos(a+sign*offset),y:cue.y+length*Math.sin(a+sign*offset)},objects,ids));});
}
// Every message says whose turn it is, as in 8-ball and 9-ball.
const whose=m=>m.turn==='human'?'Your turn':(m.opponentName||'Opponent')+"'s turn";
export function resolveSnooker(match,objects,result){
 const m=structuredClone(match),player=m.turn,opponent=player==='human'?'cpu':'human',legal=snookerTargets(m,objects),events=result.events;
 const touching=result.startCue&&objects.find(b=>b.active!==false&&legal.includes(b.id)&&Math.abs(Math.hypot(b.x-result.startCue.x,b.y-result.startCue.y)-2*R)<.025&&((b.x-result.startCue.x)*Math.cos((result.angle||0)*Math.PI/180)+(b.y-result.startCue.y)*Math.sin((result.angle||0)*Math.PI/180))<=0);
 const first=touching?{type:'contact',balls:[0,touching.id],t:0}:events.find(e=>e.type==='contact'&&e.balls.includes(0)),hit=first?.balls.find(id=>id!==0),pots=events.filter(e=>e.type==='pot'),scratch=events.some(e=>e.type==='scratch');
 const simultaneous=touching?[touching.id]:events.filter(e=>e.type==='contact'&&e.balls.includes(0)&&Math.abs(e.t-(first?.t??-1))<1e-7).map(e=>e.balls.find(id=>id!==0));
 const simultaneousFree=m.freeBall&&simultaneous.includes(m.freeBall)&&simultaneous.every(id=>id===m.freeBall||(m.phase==='red'?id<=15:id===(m.clearance||16)));
 const on=m.phase==='red'?1:m.phase==='colour'?value(m.nomination||hit||16):value(m.clearance||16);
 let foul=scratch?'Cue ball foul':!first?'No ball on hit':!legal.includes(hit)&&!simultaneousFree?'Wrong ball first':null;
 if(!foul&&simultaneous.length>1&&!simultaneousFree&&!(m.phase==='red'&&simultaneous.every(id=>id<=15)))foul='Two balls first';
 if(!foul&&m.phase!=='red'&&pots.filter(e=>!m.freeBall||e.ball!==m.freeBall).length>1)foul='Multiple colours potted';
 const allowed=m.freeBall?[m.freeBall,...(m.phase==='red'?objects.filter(b=>b.id<=15).map(b=>b.id):[m.clearance||16])]:m.phase==='colour'?[m.nomination||hit]:legal;
 if(!foul&&pots.some(e=>!allowed.includes(e.ball)))foul='Ball not on potted';
 if(m.ballInHand&&result.startCue&&!inD(result.startCue))foul='Cue ball outside the D';
 const finish=result.end?.slice(1);if(!foul&&m.freeBall&&finish&&!pots.length&&!(finish.filter(b=>b.active!==false).length===2&&finish.filter(b=>b.active!==false).every(b=>b.id>=16)&&finish.some(b=>b.id===21&&b.active!==false))){const onIds=m.phase==='red'?finish.filter(b=>b.id<=15&&b.active!==false).map(b=>b.id):[m.clearance||16];if(snookered(result.end[0],finish,onIds)&&!snookered(result.end[0],finish.filter(b=>b.id!==m.freeBall),onIds))foul='Snookered behind nominated free ball';}
 m.respot=[];m.foul=foul;m.miss=false;m.foulChoice=false;m.breaking=false;m.freeBallAvailable=false;
 const end=result.end?result.end.slice(1).map(b=>({...b})):objects.map(b=>({...b,active:b.active!==false&&!pots.some(e=>e.ball===b.id)}));
 const reds=end.filter(b=>b.active!==false&&b.id<=15).length;
 if(foul){
  const penalty=Math.max(4,on,m.phase==='colour'&&!m.nomination&&!first?7:0,...simultaneous.map(id=>id===m.freeBall?on:value(id)),...pots.map(e=>e.ball===m.freeBall?on:value(e.ball)));m.scores[opponent]+=penalty;m.breakScore=0;m.turn=opponent;m.ballInHand=scratch;m.foulChoice=true;m.offender=player;
  const remaining=match.phase==='clearance'?objects.filter(b=>b.active!==false&&b.id>=16).reduce((n,b)=>n+value(b.id),0):objects.filter(b=>b.active!==false&&b.id<=15).length*8+27+(match.phase==='colour'?7:0);const needsPenalties=Math.abs(match.scores.human-match.scores.cpu)>remaining||Math.abs(m.scores.human-m.scores.cpu)>remaining;
  const fullVisible=!!result.startCue&&objects.some(b=>b.active!==false&&legal.includes(b.id)&&clearSegment(result.startCue,b,objects,[b.id]));
  m.miss=(!first||!legal.includes(hit))&&(!needsPenalties||!!match.missSequence);m.fullBallMiss=m.miss&&fullVisible;m.missSequence=m.fullBallMiss?(match.missSequence||0)+1:0;
  if(m.fullBallMiss&&match.missWarning&&m.missSequence>=3){m.winner=opponent;m.foulChoice=false;}
  m.respot=pots.filter(e=>e.ball>=16).map(e=>e.ball);
  m.phase=reds?'red':'clearance';m.clearance=m.clearance||16;m.message=`${foul}. ${penalty} points to ${opponent==='human'?'you':m.opponentName||'opponent'} · ${whose(m)}`;
 }else{
  let points=0;
  if(m.freeBall){const free=pots.some(e=>e.ball===m.freeBall),normal=pots.filter(e=>e.ball!==m.freeBall);points=m.phase==='red'?normal.length+(free?1:0):(free||normal.length?on:0);if(free)m.respot.push(m.freeBall);}
  else points=pots.reduce((n,e)=>n+value(e.ball),0);
  m.scores[player]+=points;m.breakScore=points?(m.breakScore||0)+points:0;m.turn=points?player:opponent;m.ballInHand=false;
  if(m.phase==='red'){if(points)m.phase='colour';else if(!reds){m.phase='clearance';m.clearance=16;}}
  else if(m.phase==='colour'){m.respot.push(...pots.filter(e=>e.ball>=16&&!m.respot.includes(e.ball)).map(e=>e.ball));m.phase=reds?'red':'clearance';if(!reds)m.clearance=16;}
  else if(points&&pots.some(e=>e.ball===(m.clearance||16))){m.clearance=(m.clearance||16)+1;}
  m.message=points?`${points} scored · break ${m.breakScore} · ${whose(m)}`:whose(m);
 }
 const lastBlack=match.phase==='clearance'&&match.clearance===21;
 if(lastBlack&&(foul||pots.some(e=>e.ball===21))){
  if(m.scores.human===m.scores.cpu){m.clearance=21;m.phase='clearance';m.respot=[21];m.ballInHand=true;m.reSpottedBlack=true;m.turn=m.tieBreaker||(Math.random()<.5?'human':'cpu');m.foulChoice=false;m.message='Scores tied · re-spotted black · '+whose(m);}
  else{m.winner=m.scores.human>m.scores.cpu?'human':'cpu';m.foulChoice=false;m.message=m.winner==='human'?'You win the frame!':(m.opponentName||'Opponent')+' wins the frame.';}
 }
 if(m.winner)m.message=m.winner==='human'?'You win the frame!':(m.opponentName||'Opponent')+' wins the frame.';
 m.freeBall=null;m.nomination=null;
 if(foul&&!m.winner&&result.end){const cue={...result.end[0]};respotColours(end,m.respot,cue);const targets=snookerTargets(m,end);if(!scratch)m.freeBallAvailable=snookered(cue,end,targets);else{let canSee=false;for(let x=45;x<=73.7;x+=3)for(let y=H/2-28;y<H/2+28;y+=3){const p={x,y};if(inD(p)&&end.every(b=>b.active===false||Math.hypot(b.x-x,b.y-y)>=2*R)&&!snookered(p,end,targets))canSee=true;}m.freeBallAvailable=!canSee;}}
 return m;
}
