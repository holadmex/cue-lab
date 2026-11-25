import {inD} from './games.mjs';
import {W,H,R,pockets,simulate,aimAtPocket,setTableProfile} from './physics.mjs';
import {legalTargets,resolveShot} from './match.mjs';
const rad=Math.PI/180,dist=(a,b)=>Math.hypot(a.x-b.x,a.y-b.y);
export function clearPath(a,b,balls,exclude=[]){const dx=b.x-a.x,dy=b.y-a.y,l=dx*dx+dy*dy;return balls.every(o=>{if(o.active===false||exclude.includes(o.id))return true;const t=Math.max(0,Math.min(1,((o.x-a.x)*dx+(o.y-a.y)*dy)/l));return Math.hypot(a.x+t*dx-o.x,a.y+t*dy-o.y)>2*R+.12;});}
export function bankPlan(cue,ball,pocket,rail){
 const [px,py]=pockets[pocket],horizontal=rail==='top'||rail==='bottom',wall=rail==='top'?R:rail==='bottom'?H-R:rail==='left'?R:W-R;
 const target={x:horizontal?px:wall+(wall-px)/.82,y:horizontal?wall+(wall-py)/.82:py};
 const denominator=horizontal?target.y-ball.y:target.x-ball.x;if(Math.abs(denominator)<.001)return null;
 const t=(wall-(horizontal?ball.y:ball.x))/denominator;if(t<=0||t>=1)return null;
 const hit={x:ball.x+t*(target.x-ball.x),y:ball.y+t*(target.y-ball.y)};
 if(horizontal?(hit.x<12||hit.x>W-12||Math.abs(hit.x-W/2)<9):(hit.y<12||hit.y>H-12))return null;
 const d=dist(ball,hit),nx=(hit.x-ball.x)/d,ny=(hit.y-ball.y)/d,ghost={x:ball.x-2*R*nx,y:ball.y-2*R*ny};
 if((ghost.x-cue.x)*nx+(ghost.y-cue.y)*ny<=0)return null;
 return {angle:Math.atan2(ghost.y-cue.y,ghost.x-cue.x)/rad,ghost,hit,rail,pocket,ball:ball.id,distance:dist(cue,ghost)+d+dist(hit,{x:px,y:py})};
}
export function shotSeeds(state,ids,banks=false){
 const live=state.objects.filter(b=>b.active!==false),seeds=[];
 for(const ball of live.filter(b=>ids.includes(b.id)))for(let pocket=0;pocket<6;pocket++){
  const [x,y]=pockets[pocket],d=Math.hypot(x-ball.x,y-ball.y),nx=(x-ball.x)/d,ny=(y-ball.y)/d,ghost={x:ball.x-2*R*nx,y:ball.y-2*R*ny};
  if((ghost.x-state.cue.x)*nx+(ghost.y-state.cue.y)*ny>0&&clearPath(state.cue,ghost,live,[ball.id])&&clearPath(ball,{x,y},live,[ball.id]))seeds.push({angle:aimAtPocket(state.cue,ball,pocket),distance:dist(state.cue,ghost)+d,ball:ball.id,pocket});
  if(banks)for(const rail of ['top','bottom','left','right']){const p=bankPlan(state.cue,ball,pocket,rail);if(p&&clearPath(state.cue,p.ghost,live,[ball.id])&&clearPath(ball,p.hit,live,[ball.id])&&clearPath(p.hit,{x,y},live,[ball.id]))seeds.push(p);}
 }
 return seeds.sort((a,b)=>(a.distance+(a.rail?180:0))-(b.distance+(b.rail?180:0)));
}
// Legal-contact seeds for when no pot is on: a direct hit if the path is
// clear, and one-cushion kicks (aim at the ball's mirror image in a cushion).
export function contactSeeds(state,ids){
 const live=state.objects.filter(b=>b.active!==false),cue=state.cue,seeds=[];
 for(const ball of live.filter(b=>ids.includes(b.id))){
  if(clearPath(cue,ball,live,[ball.id]))seeds.push({angle:Math.atan2(ball.y-cue.y,ball.x-cue.x)/rad,ball:ball.id,distance:dist(cue,ball),contact:'direct'});
  for(const rail of ['top','bottom','left','right']){
   const m=rail==='top'?{x:ball.x,y:2*R-ball.y}:rail==='bottom'?{x:ball.x,y:2*(H-R)-ball.y}:rail==='left'?{x:2*R-ball.x,y:ball.y}:{x:2*(W-R)-ball.x,y:ball.y};
   const horizontal=rail==='top'||rail==='bottom',wall=rail==='top'?R:rail==='bottom'?H-R:rail==='left'?R:W-R;
   const den=horizontal?m.y-cue.y:m.x-cue.x;if(Math.abs(den)<.001)continue;const t=(wall-(horizontal?cue.y:cue.x))/den;if(t<=0||t>=1)continue;
   const hit={x:cue.x+t*(m.x-cue.x),y:cue.y+t*(m.y-cue.y)};
   if(horizontal?(hit.x<10||hit.x>W-10||Math.abs(hit.x-W/2)<8):(hit.y<10||hit.y>H-10))continue;
   if(clearPath(cue,hit,live,[])&&clearPath(hit,ball,live,[ball.id]))seeds.push({angle:Math.atan2(m.y-cue.y,m.x-cue.x)/rad,ball:ball.id,distance:dist(cue,hit)+dist(hit,ball),contact:'kick',rail});
  }
 }
 return seeds.sort((a,b)=>a.distance-b.distance);
}
function positionScore(match,result){const cue=result.end[0];if(!cue.active)return -100;const objects=result.end.slice(1);const seeds=shotSeeds({cue,objects},legalTargets(match,objects,'cpu'));return seeds.length?Math.min(6,seeds.length)*3+25/(1+seeds[0].distance/60):0;}
export function chooseShot(state,match,{random=Math.random,onProgress=()=>{}}={}){
 setTableProfile(state.game||match.game);
 // Watch mode keeps Pro accuracy but a quicker search, so viewers aren't kept waiting.
 const difficulty=match.difficulty,pro=difficulty==='hard',hard=pro&&!match.watch,medium=difficulty==='medium'||(pro&&!!match.watch),ids=legalTargets(match,state.objects),start=Date.now();let checked=0;
 const seeds=shotSeeds(state,ids,true),pool=seeds.slice(0,hard?55:medium?24:12),ranked=[];
 if(match.breaking&&match.game!=='snooker')return {angle:Math.atan2(H/2-state.cue.y,Math.min(...state.objects.filter(b=>b.active!==false).map(b=>b.x))-state.cue.x)/rad+(random()-.5)*2.4,power:(pro?94:medium?86:76)+(random()-.5)*6,top:0,side:0,checked:1};
 // Safety / escape options are always weighed too, so the computer kicks off a
 // cushion to reach its own ball instead of fouling on purpose.
 const escapes=contactSeeds(state,ids).slice(0,hard?10:medium?8:5);
 if(!pool.length&&!escapes.length){for(const ball of state.objects.filter(b=>ids.includes(b.id)&&b.active!==false))escapes.push({angle:Math.atan2(ball.y-state.cue.y,ball.x-state.cue.x)/rad,ball:ball.id,distance:dist(state.cue,ball),contact:'direct'});}
 if(!pool.length&&!escapes.length)return {angle:0,power:30,top:0,side:0,checked:0};
 function evaluate(candidate){
  const result=simulate({...state,...candidate,record:false}),outcome=resolveShot(match,state.objects,result);checked++;
  // A human-like plan: the ball it aimed at, into the pocket. A clean single
  // pot is preferred over one that also drops other balls, and a ball falling
  // off a kiss is worth little, so multi-ball pots and flukes happen now and
  // then by chance rather than being sought out.
  const potted=result.events.filter(e=>e.type==='pot'&&(match.game==='nine'||match.game==='snooker'||ids.includes(e.ball))).map(e=>e.ball);
  const aimed=candidate.ball!=null&&!candidate.contact&&potted.includes(candidate.ball);
  let score=outcome.winner==='cpu'?(aimed||match.game==='snooker'?100000:300):outcome.winner==='human'?-100000:0;
  score+=match.game==='snooker'?((outcome.scores?.cpu||0)-(match.scores?.cpu||0))*(aimed?250:60):(aimed?1000:potted.length?150:0)-Math.max(0,potted.length-1)*120;if(match.game==='snooker'&&outcome.foul)score-=2500;
  // Banks only when nothing straightforward is on.
  if(candidate.rail&&!candidate.contact)score-=450;
  if(outcome.ballInHand)score-=2500;
  if(outcome.turn==='cpu')score+=100;
  if(hard)score+=positionScore(outcome,result);
  score-=candidate.power*.02;
  const pots=match.game==='snooker'?(outcome.scores?.cpu||0)>(match.scores?.cpu||0):potted.length>0;
  // Professional safety value of a shot that hands the table over legally:
  // fewer direct pots left for the opponent is better.
  let safety=null;
  if(pro&&!pots&&!outcome.winner&&!outcome.ballInHand&&!outcome.foul&&outcome.turn!=='cpu'&&result.end[0].active){const end=result.end.slice(1),opp=shotSeeds({cue:result.end[0],objects:end},legalTargets(outcome,end,outcome.turn),false).length;safety=600-150*Math.min(4,opp);score+=safety*.6;}
  return {...candidate,score,pots,aimed,safety,wins:outcome.winner==='cpu'};
 }
 for(const seed of pool){
  for(const power of hard?[15,22,30,40,52,68]:medium?[22,36,52]:[32,48])ranked.push(evaluate({...seed,power,top:0,side:0}));
  if(checked%24===0)onProgress(checked);
  if(Date.now()-start>(hard?2600:4000))break;
 }
 for(const seed of escapes){if(Date.now()-start>(hard?3300:5200))break;for(const da of seed.contact==='kick'?[-.6,0,.6]:pro?[-1.2,-.5,0,.5,1.2]:[0])for(const power of pro?[14,22,30,40]:[26,40])ranked.push(evaluate({...seed,angle:seed.angle+da,power,top:0,side:0}));}
 ranked.sort((a,b)=>b.score-a.score);
 if(hard){
  const best=ranked.slice(0,5);
  for(const seed of best)for(const offset of [-.3,-.12,0,.12,.3])for(const spin of [-.8,0,.8]){
   if(Date.now()-start>3900)break;
   ranked.push(evaluate({...seed,angle:seed.angle+offset,power:Math.max(10,seed.power+(offset<0?-3:3)),top:spin,side:0}));
  }
  for(const seed of ranked.slice().sort((a,b)=>b.score-a.score).slice(0,3))for(const side of [-1,1])for(const top of [-1,0,1]){if(Date.now()-start>4500)break;ranked.push(evaluate({...seed,top,side}));}
  ranked.sort((a,b)=>b.score-a.score);
 }
 const best=ranked[0]??{angle:0,power:35,top:0,side:0};
 // The professional takes the shot that leaves the best next ball; the others
 // pick among comparable shots.
 const viable=ranked.filter(c=>c.score>=best.score-(hard?12:medium?100:180));
 // Pick among different legal target balls before picking a comparable route.
 const targets=[...new Set(viable.map(c=>c.ball))],target=targets[Math.floor(random()*targets.length)];
 const options=viable.filter(c=>c.ball===target);let chosen=options[Math.floor(random()*options.length)]||best;
 // Even when a bank is the only pot on, it is only tried now and then
 // (Pro 2.5 in 10, Intermediate 2, Beginner 1.5); otherwise it plays the best
 // non-bank shot (usually a safe contact) instead.
 if(chosen.rail&&!chosen.contact&&chosen.pots&&random()>(pro?.25:medium?.2:.15)){const alt=ranked.find(c=>!(c.rail&&!c.contact)&&!c.pots&&c.score>-2000)||ranked.find(c=>!(c.rail&&!c.contact));if(alt)chosen=alt;}
 // Professional safety only when no pot is on (its object balls are blocked);
 // it plays for position so this stays rare.
 if(pro&&!match.breaking&&!chosen.pots){const safe=ranked.filter(c=>c.safety!=null&&c.score>-2000).sort((a,b)=>b.safety-a.safety)[0];if(safe&&safe.safety>=450)chosen={...safe,safetyReason:'no pot'};}
 // Now and then the white follows the object ball in (a real in-off): about
 // 2.5 in 100 pot attempts for the professional, 4.5 intermediate, 5 beginner
 // (measured: Pro about one in-off every 6 frames).
 // Never on the frame-winning ball. Found by simulation, like a near-miss.
 if(chosen.pots&&!chosen.contact&&!chosen.wins&&random()<(pro?.025:medium?.045:.05)){for(const dp of [1.2,1.4,1.65])for(const da of [0,.2,-.2,.45,-.45])for(const tp of [chosen.top||0,.7,-.7]){const t={...chosen,angle:chosen.angle+da,power:Math.min(100,chosen.power*dp),top:tp},r=simulate({...state,...t,record:false});if(r.events.some(e=>e.type==='scratch'))return {...t,checked,inOff:true};}}
 // Execution. Straight pot attempts succeed about 8.5 in 10 for the
 // professional (measured: ~2 chances for the opponent per frame, cleared in
 // ~3 visits), 6.5 in 10 for intermediate and 3.5 in 10 for a beginner.
 // Nothing is missed on purpose: chances come only from these rates. A miss
 // is a real near-miss found by simulation.
 // Bank pots (off a cushion) are harder: 5 in 10 for the professional, 3.5
 // for intermediate, 2 for a beginner.
 const bank=!!chosen.rail&&!chosen.contact;
 const accuracy=bank?(pro?.5:medium?.35:.2):(pro?.85:medium?.65:.35);
 // Success is set by accuracy alone: a clean shot is played exactly as planned
 // (good pots often have a tiny margin, so extra wobble would skew the rates).
 const clean=random()<accuracy;
 const shot={...chosen,checked};
 if(clean||!chosen.pots)return shot;
 const dir=random()<.5?-1:1;
 for(const off of [.45,.7,1,1.4,2,2.8,3.8,5])for(const sgn of [dir,-dir]){
  const tryShot={...chosen,angle:chosen.angle+sgn*off*(pro?1:medium?1.3:1.6)},res=simulate({...state,...tryShot,record:false});
  const potted=res.events.some(e=>e.type==='pot'),scratch=res.events.some(e=>e.type==='scratch'),first=res.events.find(e=>e.type==='contact'&&e.balls.includes(0));
  // A missed pot still strikes the ball it was aimed at, as a real miss would.
  if(!potted&&!scratch&&first?.balls.includes(chosen.ball))return {...tryShot,checked};
 }
 return {...shot,angle:shot.angle+dir*3};
}
export function solveBank(state,ballId,pocket,rail='any',onProgress=()=>{}){
 setTableProfile(state.game||'eight');
 const ball=state.objects.find(b=>b.id===ballId&&b.active!==false);if(!ball)return null;
 let best=null,checked=0;const seeds=(rail==='any'?['top','bottom','left','right']:[rail]).map(r=>bankPlan(state.cue,ball,pocket,r)).filter(Boolean);
 for(const seed of seeds)for(const offset of [-2,-1,-.5,-.25,-.1,0,.1,.25,.5,1,2])for(const power of [22,30,40,52,68,85]){
  const shot={angle:seed.angle+offset,power,top:state.top,side:state.side},result=simulate({...state,...shot,record:false});checked++;
  const pot=result.events.find(e=>e.type==='pot'&&e.ball===ballId&&e.pocket===pocket),hit=result.events.find(e=>e.type==='rail'&&e.ball===ballId);
  const correctRail=hit&&(seed.rail==='top'?hit.y<8:seed.rail==='bottom'?hit.y>H-8:seed.rail==='left'?hit.x<8:hit.x>W-8);
  const success=!!pot&&correctRail&&hit.t<pot.t&&!result.events.some(e=>e.type==='scratch'),score=(success?10000:0)-(result.events.some(e=>e.type==='scratch')?2000:0)-power;
  if(!best||score>best.score)best={...shot,score,success,rail:seed.rail,hit:hit?{x:hit.x,y:hit.y}:seed.hit,checked};
  if(checked%30===0)onProgress(checked);
 }
 return best?{...best,checked}:null;
}

export function computerShot(state,match,options={}){
 setTableProfile(state.game||match.game);
 let cue;
 if(match.ballInHand){
  // Best legal spot for a pot; if no spot has one, the legal spot nearest a
  // sensible place (never outside the D or behind-the-line area).
  let best=Infinity,fallback=null,near=Infinity;const pref=match.placement==='head'?{x:W*.18,y:H/2}:state.cue;
  for(let y=14;y<H-10;y+=16)for(let x=14;x<W-10;x+=16){const point={x,y,id:0};if(match.game==='snooker'&&!inD(point))continue;if(match.placement==='head'&&x>W/4)continue;if(state.objects.some(b=>b.active!==false&&dist(point,b)<2*R+1))continue;const d0=dist(point,pref);if(d0<near){near=d0;fallback=point;}const seeds=shotSeeds({...state,cue:point},legalTargets(match,state.objects));const value=seeds[0]?.distance??Infinity;if(value<best){best=value;cue=point;}}
  if(!cue)cue=fallback;
  if(cue)state={...state,cue};
 }
 return {...chooseShot(state,match,options),...(cue?{cue}:{})};
}
