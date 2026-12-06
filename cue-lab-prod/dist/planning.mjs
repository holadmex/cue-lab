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
  // Two-cushion kicks (cue -> rail A -> rail B -> ball): aim at the ball mirrored in B, then in A.
  // Only a rough aim: the simulation decides whether it really reaches the ball.
  const mirror=(pt,rail)=>rail==='top'?{x:pt.x,y:2*R-pt.y}:rail==='bottom'?{x:pt.x,y:2*(H-R)-pt.y}:rail==='left'?{x:2*R-pt.x,y:pt.y}:{x:2*(W-R)-pt.x,y:pt.y};
  for(const a of ['top','bottom','left','right'])for(const b of ['top','bottom','left','right']){if(a===b)continue;const m=mirror(mirror(ball,b),a);seeds.push({angle:Math.atan2(m.y-cue.y,m.x-cue.x)/rad,ball:ball.id,distance:dist(cue,m)+400,contact:'kick2',rail:a+'+'+b});}
 }
 return seeds.sort((a,b)=>a.distance-b.distance);
}
function positionScore(match,result,me='cpu'){const cue=result.end[0];if(!cue.active)return -100;const objects=result.end.slice(1);const seeds=shotSeeds({cue,objects},legalTargets(match,objects,me));return seeds.length?Math.min(6,seeds.length)*3+25/(1+seeds[0].distance/60):0;}
// Professional against a player: a fixed number of chances per frame, given
// as real near misses (1 in 8-ball and 9-ball, 2 in snooker; user's choice).
export const PRO_CHANCES={eight:1,nine:1,snooker:2};
// About how many more pot attempts the computer needs to finish the frame, not
// counting the final ball (a chance is never given on the frame ball).
export function potsLeft(state,match){
 const live=state.objects.filter(b=>b.active!==false&&b.id!==0);
 if(match.game==='snooker'){const reds=live.filter(b=>b.id>=1&&b.id<=15).length;return Math.max(1,reds*2+live.filter(b=>b.id>15).length-1);}
 if(match.game==='nine')return Math.max(1,live.length-1);
 const g=match.groups?.cpu;return Math.max(1,g?live.filter(b=>g==='solids'?b.id>=1&&b.id<=7:b.id>=9&&b.id<=15).length:7);
}
function snookerBreak(state,match,random){
 const reds=state.objects.filter(b=>b.active!==false&&b.id>=1&&b.id<=15);if(!reds.length)return null;
 const back=Math.max(...reds.map(b=>b.x)),row=reds.filter(b=>b.x>back-1),ends=[row.reduce((a,b)=>b.y<a.y?b:a),row.reduce((a,b)=>b.y>a.y?b:a)];
 const cue=state.cue;let best=null;
 // Each level aims with its own small wobble; a break-off counts only if it is still legal (and the white stays
 // out of the pockets) with the aim nudged by that wobble either way, and is judged by its worst result.
 const wobble=match.difficulty==='hard'?.06:match.difficulty==='medium'?.14:.28;
 const judge=c=>{const r=simulate({...state,...c,record:false}),o=resolveShot(match,state.objects,r),first=r.events.find(e=>e.type==='contact'&&e.balls.includes(0));
  if(o.foul||!first||!r.end[0].active)return null;const hit=first.balls.find(i=>i!==0);if(!(hit>=1&&hit<=15))return null;
  const w=r.end[0];if(pockets.some(([x,y])=>Math.hypot(w.x-x,w.y-y)<6*R))return null;
  const moved=r.end.slice(1).filter(b=>{const s0=state.objects.find(o2=>o2.id===b.id);return s0&&Math.hypot(b.x-s0.x,b.y-s0.y)>1.5;}).length;
  // Back in baulk near the cushion is best; every red knocked loose is a chance for the opponent.
  return -(w.x)-(w.x>73.7?120:0)-moved*14;};
 // A few proven break-offs (thin contact on the outer side of an end red, gentle power, some side), tried on
 // the end red nearer the white; checked at the middle aim first and only then at the wobbled aims.
 const near=ends.reduce((a,b)=>Math.abs(b.y-cue.y)<Math.abs(a.y-cue.y)?b:a),out=Math.sign(near.y-H/2)||1,tries=[[.95,35,1.2],[.9,35,1.2],[.85,35,0],[.9,32,1.2],[.95,32,0],[.9,35,0],[.85,40,1.2],[.95,38,1.2]];
 for(const red of [near])for(const [f,power,sd] of tries){const dx=red.x-cue.x,dy=red.y-cue.y,L=Math.hypot(dx,dy),px=-dy/L,py=dx/L,sgn=Math.sign(py*out)||1,side=sd*out;
   const tx=red.x+px*sgn*f*2*R,ty=red.y+py*sgn*f*2*R,angle=Math.atan2(ty-cue.y,tx-cue.x)*180/Math.PI,c={angle,power,top:0,side,ball:red.id,contact:'break'};
   const mid=judge(c);if(mid==null||(best&&mid<=best.score))continue;const lo=judge({...c,angle:angle-wobble/2});if(lo==null)continue;const hi=judge({...c,angle:angle+wobble/2});if(hi==null)continue;
   const score=Math.min(mid,lo,hi);if(!best||score>best.score)best={...c,score};}
 if(!best)return null;
 return {...best,angle:best.angle+(random()-.5)*wobble,checked:24};
}
// How hard a pot is for a human, 0 (short and straight) to 1 (a long, very thin cut): the cut angle at the object
// ball and the total distance (cue ball to object ball to pocket, as a share of the table length). Banks and
// contact shots are rated elsewhere.
function shotDifficulty(state,c){if(c.pocket==null||c.contact||c.rail)return 0;const b=state.objects.find(o=>o.id===c.ball&&o.active!==false);if(!b)return 0;
 const [px,py]=pockets[c.pocket],bp=Math.hypot(px-b.x,py-b.y)||1,nx=(px-b.x)/bp,ny=(py-b.y)/bp,gx=b.x-2*R*nx,gy=b.y-2*R*ny,cg=Math.hypot(gx-state.cue.x,gy-state.cue.y);if(cg<1e-6)return 0;
 const lim=v=>Math.max(0,Math.min(1,v)),cut=Math.acos(lim(((gx-state.cue.x)*nx+(gy-state.cue.y)*ny)/cg))*180/Math.PI,dist=(cg+bp)/W;
 const c1=lim((cut-35)/45),d1=lim((dist-.45)/.9);return lim(.7*c1+.45*d1+.35*c1*d1);}
export function chooseShot(state,match,{random=Math.random,onProgress=()=>{}}={}){
 setTableProfile(state.game||match.game);
 // Watch mode keeps Pro accuracy but a quicker search, so viewers aren't kept waiting.
 const difficulty=match.difficulty,pro=difficulty==='hard',hard=pro&&!match.watch,medium=difficulty==='medium'||(pro&&!!match.watch),ids=legalTargets(match,state.objects),start=Date.now();let checked=0;
 const seeds=shotSeeds(state,ids,true),pool=seeds.slice(0,hard?55:medium?24:12),ranked=[];
 // Snooker break-off: a thin contact on an end red of the pack's back row, bringing the white back up to baulk
 // (user: no long kicks or safety battles from the first shot). Found by simulation; the lower levels aim less
 // precisely, so their break-offs leave more chances.
 if(match.breaking&&match.game==='snooker'){const b=snookerBreak(state,match,random);if(b)return b;}
 if(match.breaking&&match.game!=='snooker')return {angle:Math.atan2(H/2-state.cue.y,Math.min(...state.objects.filter(b=>b.active!==false).map(b=>b.x))-state.cue.x)/rad+(random()-.5)*2.4,power:(pro?94:medium?86:76)+(random()-.5)*6,top:0,side:0,checked:1};
 // Safety / escape options are always weighed too, so the computer kicks off a
 // cushion to reach its own ball instead of fouling on purpose.
 const allEscapes=contactSeeds(state,ids),escapes=[...allEscapes.filter(e=>e.contact!=='kick2').slice(0,hard?10:medium?8:5),...(allEscapes.some(e=>e.contact==='direct')?[]:allEscapes.filter(e=>e.contact==='kick2').slice(0,hard?6:4))];
 if(!pool.length&&!escapes.length){for(const ball of state.objects.filter(b=>ids.includes(b.id)&&b.active!==false))escapes.push({angle:Math.atan2(ball.y-state.cue.y,ball.x-state.cue.x)/rad,ball:ball.id,distance:dist(state.cue,ball),contact:'direct'});}
 if(!pool.length&&!escapes.length)return {angle:0,power:30,top:0,side:0,checked:0};
 const me=match.turn==='human'?'human':'cpu',them=me==='cpu'?'human':'cpu';
 function evaluate(candidate){
  const result=simulate({...state,...candidate,record:false}),outcome=resolveShot(match,state.objects,result);checked++;
  // A human-like plan: the ball it aimed at, into the pocket. A clean single
  // pot is preferred over one that also drops other balls, and a ball falling
  // off a kiss is worth little, so multi-ball pots and flukes happen now and
  // then by chance rather than being sought out.
  const potted=result.events.filter(e=>e.type==='pot'&&(match.game==='nine'||match.game==='snooker'||ids.includes(e.ball))).map(e=>e.ball);
  const aimed=candidate.ball!=null&&!candidate.contact&&potted.includes(candidate.ball);
  // Scored for whoever is playing (in Watch a Game both sides are the computer; one plays as 'human').
  let score=outcome.winner===me?(aimed||match.game==='snooker'?100000:300):outcome.winner===them?-100000:0;
  score+=match.game==='snooker'?((outcome.scores?.[me]||0)-(match.scores?.[me]||0))*(aimed?250:60):(aimed?1000:potted.length?150:0)-Math.max(0,potted.length-1)*120;if(match.game==='snooker'&&outcome.foul)score-=2500;
  // Banks only when nothing straightforward is on.
  if(candidate.rail&&!candidate.contact)score-=450;
  if(outcome.ballInHand)score-=2500;
  if(outcome.turn===me)score+=100;
  const diff=shotDifficulty(state,candidate);if(aimed||potted.length)score-=(pro?700:medium?500:300)*diff*diff;
  if(hard)score+=positionScore(outcome,result,me);
  score-=candidate.power*.02;
  const pots=match.game==='snooker'?(outcome.scores?.[me]||0)>(match.scores?.[me]||0):potted.length>0;
  // Professional safety value of a shot that hands the table over legally:
  // fewer direct pots left for the opponent is better.
  let safety=null;
  if(pro&&!pots&&!outcome.winner&&!outcome.ballInHand&&!outcome.foul&&outcome.turn!==me&&result.end[0].active){const end=result.end.slice(1),opp=shotSeeds({cue:result.end[0],objects:end},legalTargets(outcome,end,outcome.turn),false).length;safety=600-150*Math.min(4,opp);score+=safety*.6;}
  // Snooker: how many reds this shot knocks loose (for breaking a safety battle open).
  const opened=match.game==='snooker'?result.end.filter(b=>b.id>=1&&b.id<=15&&b.active!==false&&(o=>o&&Math.hypot(b.x-o.x,b.y-o.y)>1.5)(state.objects.find(o=>o.id===b.id))).length:0;
  return {...candidate,score,pots,aimed,safety,opened,diff,wins:outcome.winner===me,foul:!!outcome.foul};
 }
 for(const seed of pool){
  for(const power of hard?[15,22,30,40,52,68]:medium?[22,36,52]:[32,48])ranked.push(evaluate({...seed,power,top:0,side:0}));
  if(checked%24===0)onProgress(checked);
  if(Date.now()-start>(hard?2600:4000))break;
 }
 for(const seed of escapes){if(Date.now()-start>(hard?3300:5200))break;for(const da of seed.contact==='kick'||seed.contact==='kick2'?(pro?[-1.2,-.8,-.4,0,.4,.8,1.2]:[-.6,0,.6]):pro?[-1.2,-.5,0,.5,1.2]:[0])for(const power of pro?[14,22,30,40]:[26,40])ranked.push(evaluate({...seed,angle:seed.angle+da,power,top:0,side:0}));}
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
 // Its ball can't be reached directly: never foul on purpose by playing into the
 // opponent's ball. Go off one or two cushions to find its own ball, like a real
 // player; the physics (and its accuracy) decide whether it gets there.
 if(chosen.foul){const kicks=ranked.filter(c=>c.contact==='kick'||c.contact==='kick2'||c.contact==='direct');let good=kicks.filter(c=>!c.foul).sort((a,b)=>b.score-a.score)[0];
  // Nothing legal yet: search the escapes much more finely (angle, power, side) for a legal one, as a player
  // would take more care (user: it looked like fouling on purpose). Up to 3 s.
  if(!good){const t1=Date.now();let best=null,near=null;
   outer:for(const seed of allEscapes.length?allEscapes:escapes)for(const da of [0,-.3,.3,-.6,.6,-1,1,-1.5,1.5,-2.2,2.2,-3,3])for(const power of [24,32,42,56])for(const sd of [0,-1,1]){
    if(Date.now()-t1>3000)break outer;const c={...seed,angle:seed.angle+da,power,top:0,side:sd},r=simulate({...state,...c,record:true}),o=resolveShot(match,state.objects,r);checked++;
    if(!o.foul){best={...c,score:-1500,foul:false};break outer;}
    // Closest miss: the white stays on the table and passes nearest one of its own balls.
    if(r.end[0].active&&!r.events.some(e=>e.type==='scratch')){const own=state.objects.filter(b=>ids.includes(b.id)&&b.active!==false);let d=Infinity;for(const f of r.frames||[])for(const b of own){const w=f.balls[0];d=Math.min(d,Math.hypot(w.x-b.x,w.y-b.y));}
     if(!near||d<near.d)near={c,d};}}
   if(best)good=best;else if(near)chosen={...near.c,score:-3000,foul:true,attempt:true};}
  if(good)chosen=good;else if(!chosen.attempt){const k=escapes.find(e=>e.contact==='kick')||escapes.find(e=>e.contact==='kick2');if(k)chosen={...k,power:pro?30:34,top:0,side:0,score:-3000,foul:true,attempt:true};}}
 // Professional safety only when no pot is on (its object balls are blocked);
 // it plays for position so this stays rare.
 // Snooker: after 3 shots in a row with no score (a safety battle), the computer opens the reds: a legal shot that
 // knocks 2-3 reds loose (user: endless safety exchanges make the game boring; same between two computers).
 let opener=false;
 if(match.game==='snooker'&&!match.breaking&&!chosen.pots&&(match.dryRun||0)>=3){const ok=ranked.filter(c=>!c.foul&&c.score>-2000&&c.opened>=2),pick=ok.filter(c=>c.opened<=4).sort((a,b)=>b.score-a.score)[0]||ok.sort((a,b)=>a.opened-b.opened)[0];if(pick){chosen={...pick,opener:true};opener=true;}}
 // No reds left to open (the colours), or no opening shot found: it takes on its best pot instead of another safety.
 if(match.game==='snooker'&&!match.breaking&&!chosen.pots&&!opener&&(match.dryRun||0)>=3){const go=ranked.filter(c=>c.pocket!=null&&!c.contact&&!c.foul&&c.score>-2000).sort((a,b)=>b.score-a.score)[0];if(go){chosen={...go,opener:true};opener=true;}}
 if(pro&&!match.breaking&&!chosen.pots&&!opener){const safe=ranked.filter(c=>c.safety!=null&&c.score>-2000).sort((a,b)=>b.safety-a.safety)[0];if(safe&&safe.safety>=450)chosen={...safe,safetyReason:'no pot'};}
 // Professional against a player: its chances are budgeted per frame
 // (PRO_CHANCES) instead of a per-shot rate. Each chance is spread at random
 // over the pots it still needs (never on the frame ball) and is played as a
 // real near miss: the smallest aiming error that stops the pot, so the ball
 // rattles in the jaws rather than missing badly. Once the budget is spent it
 // pots what it aims at. Auto Play (Pro vs Pro) keeps the per-shot rates.
 const budgeted=pro&&!match.watch;
 // Every time it has already handed the table over (a dry break, a forced
 // safety, an in-off or a planned miss: match.cpuLost, counted by the app)
 // uses up the budget too.
 const spare=budgeted?Math.max(0,(PRO_CHANCES[match.game]??1)-Math.max(match.cpuMisses||0,match.cpuLost||0)):0;
 // Only a plain pot into a known pocket is used: its near miss can be placed in the jaws.
 const plainPot=chosen.pots&&chosen.pocket!=null&&!chosen.contact&&!chosen.rail;
 // Snooker: its two chances come at points drawn at random for each frame (match.proChanceAt, set when the
 // match is created), so it never runs away with a 90 break and never misses at the same score every frame.
 const chanceAt=Array.isArray(match.proChanceAt)?match.proChanceAt:[30,50],used=match.cpuMisses||0;
 const snookerDue=used<PRO_CHANCES.snooker&&(match.scores?.cpu||0)>=(chanceAt[used]??Infinity);
 const giveChance=budgeted&&plainPot&&!chosen.wins&&(match.game==='snooker'?snookerDue:spare>0&&random()<Math.min(1,spare/potsLeft(state,match)));
 // Now and then the white follows the object ball in (a real in-off): about
 // 2.5 in 100 pot attempts for the professional, 4.5 intermediate, 5 beginner.
 // The budgeted professional never pots the white on purpose: its chances are near misses only.
 // Never on the frame-winning ball. Found by simulation, like a near-miss.
 if(chosen.pots&&!chosen.contact&&!chosen.wins&&!budgeted&&random()<(pro?.025:medium?.045:.05)){for(const dp of [1.2,1.4,1.65])for(const da of [0,.2,-.2,.45,-.45])for(const tp of [chosen.top||0,.7,-.7]){const t={...chosen,angle:chosen.angle+da,power:Math.min(100,chosen.power*dp),top:tp},r=simulate({...state,...t,record:false});if(r.events.some(e=>e.type==='scratch'))return {...t,checked,inOff:true,planMiss:budgeted};}}
 // Execution. Intermediate pots about 6.5 in 10 and a beginner 3.5 in 10;
 // the professional 8.5 in 10 only in Auto Play. Banks (off a cushion) are
 // harder: 5 / 3.5 / 2 in 10.
 const bank=!!chosen.rail&&!chosen.contact;
 const accuracy=bank?(pro?.5:medium?.35:.2):(pro?.85:medium?.65:.35);
 // Success is set by accuracy alone: a clean shot is played exactly as planned
 // (good pots often have a tiny margin, so extra wobble would skew the rates).
 // Hard pots also miss naturally (user: the computer made far too many 'impossible' cuts). For the budgeted professional
 // a natural miss uses up one of its chances (user, 6 Dec 2026: never more than 1 miss a frame in pool, 2 in snooker),
 // so it only comes while a chance is left.
 const left=match.game==='snooker'?Math.max(0,PRO_CHANCES.snooker-used):spare;
 const d=chosen.diff||0,natural=budgeted&&!giveChance&&plainPot&&!chosen.wins&&left>0&&random()<.55*Math.pow(d,1.6);
 const clean=budgeted?!(giveChance||natural):random()<accuracy*(1-(pro?.55:medium?.6:.7)*Math.pow(d,1.4));
 const shot={...chosen,checked};
 if(clean||!chosen.pots)return shot;
 const dir=random()<.5?-1:1;
 // Intermediate, Beginner (and the Professional in Auto Play): a real miss of varied size (the ball still hits
 // the ball it was aimed at).
 if(!budgeted){
  for(const off of [.45,.7,1,1.4,2,2.8,3.8,5])for(const sgn of [dir,-dir]){
   const tryShot={...chosen,angle:chosen.angle+sgn*off*(pro?1:medium?1.3:1.6)},res=simulate({...state,...tryShot,record:false});
   const potted=res.events.some(e=>e.type==='pot'),scratch=res.events.some(e=>e.type==='scratch'),first=res.events.find(e=>e.type==='contact'&&e.balls.includes(0));
   if(!potted&&!scratch&&first?.balls.includes(chosen.ball))return {...tryShot,checked};
  }
  return {...shot,angle:shot.angle+dir*3};
 }
 // Professional: the smallest aiming error that stops the pot, and the ball
 // must reach the jaws of the pocket it was aimed at (a near miss that
 // rattles out, never an obvious wide miss).
 const jaws=chosen.pocket!=null&&!bank?pockets[chosen.pocket]:null,scale=1;
 const attempt=off=>{const t={...chosen,angle:chosen.angle+off*scale},res=simulate({...state,...t,record:false});
  const first=res.events.find(e=>e.type==='contact'&&e.balls.includes(0));
  // Rattled: the aimed ball strikes the cushion at the mouth of its pocket.
  const rattled=!!jaws&&res.events.some(e=>e.type==='rail'&&e.ball===chosen.ball&&Math.hypot(e.x-jaws[0],e.y-jaws[1])<=3.5*R);
  return {t,rattled,potted:res.events.some(e=>e.type==='pot'),ok:!res.events.some(e=>e.type==='scratch')&&!!first?.balls.includes(chosen.ball)};};
 for(const sgn of [dir,-dir]){
  // Step out until the pot is lost, then halve the gap to find the edge
  // between pot and miss: a ball played there hits the jaw and stays out.
  let lo=0,hi=null;
  // (an aim that still pots but sends the white in too counts as potting: keep stepping out past it)
  for(const off of [.1,.2,.35,.5,.7,1,1.4,2,2.8,3.8,5]){const a=attempt(sgn*off);if(a.potted){lo=off;continue;}hi=off;break;}
  if(hi==null)continue;
  for(let n=0;n<7;n++){const mid=(lo+hi)/2,a=attempt(sgn*mid);if(a.potted)lo=mid;else hi=mid;}
  // Just past the edge the white may still follow in: step a little further out for a clean miss.
  let a=attempt(sgn*hi);for(const k of [1.15,1.3,1.5,1.75,2]){if(!a.potted&&a.ok)break;a=attempt(sgn*hi*k);}
  if(a.potted||!a.ok)continue;
  // A missed pot still strikes the ball it was aimed at, as a real miss would.
  const miss={...a.t,checked,planMiss:budgeted,missBy:hi};
  if(!jaws)return miss;
  if(a.rattled)return {...miss,nearPocket:0};
  const path=simulate({...state,...a.t,record:true}).frames;let near=Infinity;
  for(const f of path){const b=f.balls.find(o=>o.id===chosen.ball);if(b)near=Math.min(near,Math.hypot(b.x-jaws[0],b.y-jaws[1]));}
  if(near<=3.2*R)return {...miss,nearPocket:near/R};
 }
 // No near miss exists for this shot: pot it and keep the chance for later
 // rather than miss in an obvious way.
 return shot;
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
 // Snooker break-off: the white goes near the yellow end of the D, where a thin contact on the end red brings it
 // back to baulk.
 if(match.game==='snooker'&&match.breaking&&match.ballInHand){const spot={x:62,y:110,id:0};if(inD(spot)&&state.objects.every(b=>b.active===false||dist(spot,b)>2*R+1))return {...chooseShot({...state,cue:spot},match,options),cue:spot};}
 if(match.ballInHand){
  // Best legal spot for a pot; if no spot has one, the legal spot nearest a
  // sensible place (never outside the D or behind-the-line area).
  let best=Infinity,fallback=null,near=Infinity;const pref=match.placement==='head'?{x:W*.18,y:H/2}:state.cue;
  const xs=[],ys=[];
  if(match.game==='snooker'){for(let x=45;x<=73.6;x+=4.5)xs.push(x);for(let y=H/2-28.5;y<=H/2+28.5;y+=4.5)ys.push(y);}
  else{for(let x=14;x<W-10;x+=16)xs.push(x);for(let y=14;y<H-10;y+=16)ys.push(y);}
  for(const y of ys)for(const x of xs){const point={x,y,id:0};if(match.game==='snooker'&&!inD(point))continue;if(match.placement==='head'&&x>W/4)continue;if(state.objects.some(b=>b.active!==false&&dist(point,b)<2*R+1))continue;const d0=dist(point,pref);if(d0<near){near=d0;fallback=point;}const seeds=shotSeeds({...state,cue:point},legalTargets(match,state.objects));const value=seeds[0]?.distance??Infinity;if(value<best){best=value;cue=point;}}
  if(!cue)cue=fallback;
  if(cue)state={...state,cue};
 }
 return {...chooseShot(state,match,options),...(cue?{cue}:{})};
}
