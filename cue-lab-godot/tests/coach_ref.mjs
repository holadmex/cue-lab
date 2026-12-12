// Reference copy of cue-lab-coach/dist/coach.mjs (10 Dec 2026 review included) wired to the main app's physics, which core/physics.gd ports. Used only by make_coach_cases.mjs.
// COACH: suggests a human, repeatable shot for the player's turn, using the real physics and rules.
// Runs in a background worker so the shot clock and aiming never wait for it.
// Realism rules (user, 9 Dec 2026): no cuts over 60°, moderate power, modest spin, simple position play,
// and every suggestion is re-tested with small aim, power and spin mistakes before it is shown.
import {W,H,R,pockets,simulate,setTableProfile} from '../../cue-lab-local/dist/physics.mjs';
import {legalTargets,resolveShot} from '../../cue-lab-local/dist/match.mjs';
import {respotColours} from '../../cue-lab-local/dist/games.mjs';
const rad=Math.PI/180,dist=(a,b)=>Math.hypot(a.x-b.x,a.y-b.y),MAX_CUT=60;
// A ball near the pocket can be cut finer and still drop, so club players take those on.
const cutLimit=d2=>d2<10*R?72:d2<25*R?66:MAX_CUT;
const VALUE={16:2,17:3,18:4,19:5,20:6,21:7};
function clear(a,b,balls,skip){const dx=b.x-a.x,dy=b.y-a.y,l=dx*dx+dy*dy||1;return balls.every(o=>{if(o.active===false||skip.includes(o.id))return true;const t=((o.x-a.x)*dx+(o.y-a.y)*dy)/l;if(t<=0||t>=1)return true;return Math.hypot(a.x+t*dx-o.x,a.y+t*dy-o.y)>2*R-.2;});}
function geom(cue,b,p,balls){const [px,py]=pockets[p],L=Math.hypot(px-b.x,py-b.y),ux=(px-b.x)/L,uy=(py-b.y)/L;
 if((p===1||p===4)&&Math.abs(uy)<.55)return null; // middle pockets only accept balls coming in fairly straight
 const g={x:b.x-ux*2*R,y:b.y-uy*2*R},vx=g.x-cue.x,vy=g.y-cue.y,Lv=Math.hypot(vx,vy);if(Lv<.5)return null;
 const cut=Math.acos(Math.max(-1,Math.min(1,(vx*ux+vy*uy)/Lv)))/rad;
 const open=g.x>=R&&g.x<=W-R&&g.y>=R&&g.y<=H-R&&balls.every(o=>o.active===false||o.id===0||o.id===b.id||dist(o,g)>=2*R-.2)&&clear(cue,g,balls,[0,b.id])&&clear(b,{x:px,y:py},balls,[0,b.id]);
 return {aim:Math.atan2(vy,vx)/rad,cut,open,d1:Lv,d2:L};}
// A test shot can stop once the ball it should pot has been struck and has all but stopped short of a pocket.
const stalled=(balls,events,id)=>{const b=balls.find(o=>o.id===id);return !!b&&b.active!==false&&Math.hypot(b.vx||0,b.vy||0)<4&&events.some(e=>e.type==='contact'&&e.balls.includes(id));};
const clamp1=v=>Math.max(-1,Math.min(1,v));
// Bank: the object ball goes off one cushion into the pocket (mirror the pocket across the cushion line).
function bankGeom(cue,b,p,balls){const out=[],[px,py]=pockets[p];
 const rails=[['top',q=>({x:q.x,y:2*R-q.y}),[0,1,2]],['bottom',q=>({x:q.x,y:2*(H-R)-q.y}),[3,4,5]],['left',q=>({x:2*R-q.x,y:q.y}),[0,3]],['right',q=>({x:2*(W-R)-q.x,y:q.y}),[2,5]]];
 for(const [name,m,on] of rails){if(on.includes(p))continue;const P=m({x:px,y:py}),dx=P.x-b.x,dy=P.y-b.y,L=Math.hypot(dx,dy),ux=dx/L,uy=dy/L;
  const t=name==='top'?(R-b.y)/uy:name==='bottom'?(H-R-b.y)/uy:name==='left'?(R-b.x)/ux:(W-R-b.x)/ux;if(!(t>0)||!isFinite(t))continue;
  const hit={x:b.x+ux*t,y:b.y+uy*t};if(hit.x<R-.01||hit.x>W-R+.01||hit.y<R-.01||hit.y>H-R+.01)continue;
  if(pockets.some(([x,y])=>Math.hypot(x-hit.x,y-hit.y)<6*R))continue;
  const ex=px-hit.x,ey=py-hit.y,El=Math.hypot(ex,ey);if((p===1||p===4)&&Math.abs(ey/El)<.55)continue;
  const g={x:b.x-ux*2*R,y:b.y-uy*2*R},vx=g.x-cue.x,vy=g.y-cue.y,Lv=Math.hypot(vx,vy);if(Lv<.5)continue;
  const cut=Math.acos(clamp1((vx*ux+vy*uy)/Lv))/rad;if(cut>45)continue;
  if(!clear(cue,g,balls,[0,b.id])||!clear(b,hit,balls,[0,b.id])||!clear(hit,{x:px,y:py},balls,[0,b.id]))continue;
  out.push({aim:Math.atan2(vy,vx)/rad,cut,d1:Lv,d2:t+El,rail:hit});}
 return out;}
// Combination: the white sends ball A into ball B, and B drops. Kept to short, nearly straight plants.
function comboGeom(cue,a,b,p,balls){const [px,py]=pockets[p],L=Math.hypot(px-b.x,py-b.y),ux=(px-b.x)/L,uy=(py-b.y)/L;
 if((p===1||p===4)&&Math.abs(uy)<.55)return null;
 const gb={x:b.x-ux*2*R,y:b.y-uy*2*R},wx=gb.x-a.x,wy=gb.y-a.y,Lw=Math.hypot(wx,wy);if(Lw<.3||Lw>14*R)return null;
 const c2=Math.acos(clamp1((wx*ux+wy*uy)/Lw))/rad;if(c2>30)return null;
 const vx2=wx/Lw,vy2=wy/Lw,ga={x:a.x-vx2*2*R,y:a.y-vy2*2*R},vx=ga.x-cue.x,vy=ga.y-cue.y,Lv=Math.hypot(vx,vy);if(Lv<.5)return null;
 const c1=Math.acos(clamp1((vx*vx2+vy*vy2)/Lv))/rad;if(c1>40)return null;
 if(!clear(cue,ga,balls,[0,a.id])||!clear(a,gb,balls,[0,a.id,b.id])||!clear(b,{x:px,y:py},balls,[0,a.id,b.id]))return null;
 return {aim:Math.atan2(vy,vx)/rad,cut:c1,c2,d1:Lv,d2:Lw+L};}
// How easy the next shot is from a cue position (0..1), and which ball/pocket.
// A white on (or almost on) a cushion is hard to cue: you can only strike its top half, so the pot is less sure.
const railFactor=cue=>{const g=Math.min(cue.x-R,W-R-cue.x,cue.y-R,H-R-cue.y);return g<.3*R?.78:g<R?.88:g<2*R?.95:1;};
// A lesson may ask for the next ball in particular pockets only (e.g. the middle pocket).
function ease(cue,ids,balls,snooker,ONLY=null){let best=0,info=null;const rf=railFactor(cue),near=Math.min(W,224)*.75;for(const id of ids){const b=balls.find(o=>o.id===id&&o.active!==false);if(!b)continue;for(let p=0;p<6;p++){if(ONLY&&id===ONLY.id&&!ONLY.pockets.includes(p))continue;const g=geom(cue,b,p,balls);if(!g||!g.open||g.cut>MAX_CUT)continue;let e=rf*(1-g.cut/70)*(1-.5*Math.min(1,Math.max(0,g.d1-8*R)/near))*(1-.15*Math.min(1,g.d2/W))*(g.d1<2.6*R?.5:1);if(snooker&&VALUE[id])e*=.55+.45*VALUE[id]/7;if(e>best){best=e;info={id,pocket:p};}}}return {e:best,info};}
const objectsOf=end=>end.filter(b=>b.id!==0);
// A ball is 'tied up' when no pocket has a clear path from it (another ball on the line or sitting on its contact spot).
// Pros pot a ball and let the white split such a cluster: counted so the plan prefers position that also frees balls.
const tiedUp=(balls,ids)=>{let n=0;for(const id of ids){const b=balls.find(o=>o.id===id&&o.active!==false);if(!b)continue;let free=false;
 for(let p=0;p<6&&!free;p++){const [px,py]=pockets[p],L=Math.hypot(px-b.x,py-b.y),ux=(px-b.x)/L,uy=(py-b.y)/L;if((p===1||p===4)&&Math.abs(uy)<.55)continue;
  const g={x:b.x-ux*2*R,y:b.y-uy*2*R};if(balls.some(o=>o.active!==false&&o.id!==0&&o.id!==id&&Math.hypot(o.x-g.x,o.y-g.y)<2*R-.2))continue;if(clear(b,{x:px,y:py},balls,[0,id]))free=true;}
 if(!free)n++;}return n;};
export function coachPlan(state,match,{onProgress=()=>{},polish=true}={}){
 const game=state.game||match?.game||'eight';setTableProfile(game);const snooker=game==='snooker';
 const me=match?.turn||'human',live=state.objects.filter(b=>b.active!==false);
 if(match?.breaking)return {kind:'break'};
 const legal=match?legalTargets(match,state.objects):live.filter(b=>b.id!==8||live.length===1).map(b=>b.id);
 const group=game==='nine'?live.map(b=>b.id).filter(i=>i!==0):snooker?live.map(b=>b.id).filter(i=>i>0&&i<16):legal.filter(i=>i!==8),tied0=tiedUp(state.objects,group);
 const lesson=state.lesson||null;const ONLY=lesson?.second!=null&&lesson?.pockets?{id:lesson.second,pockets:lesson.pockets}:null;if(lesson?.target!=null&&legal.includes(lesson.target))legal.splice(0,legal.length,lesson.target);
 // Ask COACH: the player challenges the plan ("I can pot the 3", "why safety?", "with draw?"). Only the balls and
 // pockets they named are tried, with the pace/spin they named, and a safety is never the answer.
 const ask=state.ask||null;
 if(ask?.ids?.length){const ok=ask.ids.filter(i=>legal.includes(i));if(!ok.length)return {kind:'illegal',asked:true,ids:ask.ids,legal:[...legal]};legal.splice(0,legal.length,...ok);}
 let sims=0;
 const full=c=>{sims++;return simulate({...state,...c,record:false});};
 // Quick pot test for a candidate t = {hit (ball the white strikes), pot (ball that drops), pocket, mode}.
 // Stops when the potted ball drops, or when it hits a cushion away from the pockets (a bank may use one).
 const quickT=(c,t)=>{sims++;const bank=t.mode==='bank';const r=simulate({...state,...c,record:false,until:(balls,events)=>events.some(e=>(e.type==='pot'&&(e.ball===t.pot||e.ball===0))||e.type==='scratch')||stalled(balls,events,t.pot)||events.filter(e=>e.type==='rail'&&e.ball===t.pot&&!e.jaw&&Math.min(...pockets.map(([x,y])=>Math.hypot(x-e.x,y-e.y)))>4*R).length>(bank?1:0)});
  const e=r.events.find(e=>e.type==='pot'&&e.ball===t.pot);if(!e||r.events.some(x=>x.type==='scratch'||(x.type==='pot'&&x.ball===0))||(e.pocket!=null&&e.pocket!==t.pocket))return false;
  const f=r.events.find(x=>x.type==='contact'&&x.balls.includes(0));return !!f&&f.balls.includes(t.hit);};
 const judge=(r,t)=>{const tb=r.end.find(b=>b.id===t.pot),c=r.end[0];if(!tb||tb.active!==false||c.active===false)return null;if(tb.pocket!=null&&tb.pocket!==t.pocket)return null;
  const first=r.events.find(e=>e.type==='contact'&&e.balls.includes(0));if(!first||!first.balls.includes(t.hit))return null;
  if(!match)return {next:objectsOf(r.end).filter(b=>b.active!==false).map(b=>b.id),win:false};
  const out=resolveShot(match,state.objects,r);if(out.foul)return null;if(snooker&&out.respot?.length)respotColours(r.end.filter(b=>b.id!==0),out.respot,r.end[0]);if(out.winner)return out.winner===me?{next:[],win:true}:null;if(out.turn!==me)return null;
  return {next:legalTargets(out,objectsOf(r.end)),win:false};};
 const ballAt=id=>live.find(b=>b.id===id);
 const windowOf=(c,K,step,power)=>{const ok=[];for(let k=-K;k<=K;k++){const a=c.aim+k*step;if(quickT({angle:a,power,top:0,side:0},c))ok.push(a);}return ok.length?{...c,aim:(ok[0]+ok.at(-1))/2,width:ok.at(-1)-ok[0]+step}:null;};
 // Pace and spin a club player would use, judged by how easy the next shot is; then re-tested with small human mistakes.
 const develop=(list,shapes)=>{const tried=[];
  for(const c of list){for(const [power,top,side=0] of shapes){let aim=c.aim,r=full({angle:aim,power,top,side}),j=judge(r,c);
    // Side spin squirts the white and throws the ball off the no-spin line (research: squirt 1–3°, throw up to ~5°):
    // look for this spin's own pot window around the plain aim before giving up on the shape.
    if(!j&&side){const ok=[];for(let k=-14;k<=14;k++){const a=c.aim+k*.12;if(quickT({angle:a,power,top,side},c))ok.push(a);}if(ok.length){aim=(ok[0]+ok.at(-1))/2;r=full({angle:aim,power,top,side});j=judge(r,c);}}
    if(!j)continue;const cf=r.end[0];const nIds=lesson?.second!=null&&j.next.includes(lesson.second)?[lesson.second]:j.next,nx=j.win?{e:1,info:null}:nIds.length?ease(cf,nIds,objectsOf(r.end),snooker,ONLY):{e:.8,info:null};// Easy and natural first (user: "easy when it can be, hard only when there is no easy option"): a centre-ball or
    // small-spin shot at a normal pace beats a screw, heavy side or power shot that leaves only a slightly better ball.
    let human=1;if(!lesson){human-=.07*Math.max(0,Math.abs(top)-.3)+.06*Math.abs(side)+.12*Math.min(1,Math.max(0,power-42)/24);}else if(power>60)human-=.1;
    let objPath=null;if(c.mode==='bank'){const rl=r.events.find(e=>e.type==='rail'&&e.ball===c.pot&&!e.jaw);const b=ballAt(c.pot);objPath=[{x:b.x,y:b.y},rl?{x:rl.bx??rl.x,y:rl.by??rl.y}:c.rail,{x:pockets[c.pocket][0],y:pockets[c.pocket][1]}];}
    else if(c.mode==='combo'){const A=ballAt(c.hit),B=ballAt(c.pot);objPath=[{x:A.x,y:A.y},{x:B.x,y:B.y},{x:pockets[c.pocket][0],y:pockets[c.pocket][1]}];}
    let split=!lesson&&!ask?.08*Math.max(-2,Math.min(2,tied0-tiedUp(r.end,group))):0;if(split>0&&!j.win&&nx.e<.35)split=0;// never split at the cost of the next shot
    tried.push({...c,aim,power,top,side,finish:{x:cf.x,y:cf.y},next:nx.info,ease:nx.e,score:nx.e*human+split,split,win:j.win,objPath});}onProgress(sims);}
  tried.sort((a,b)=>b.score-a.score);
  const top=[];for(const t of tried){if(top.some(x=>x.hit===t.hit&&x.pot===t.pot&&x.pocket===t.pocket&&x.mode===t.mode))continue;top.push(t);if(top.length>=3)break;}
  for(const t of top)rateOf(t);top.sort((a,b)=>b.final-a.final);return {tried,top};};
 const rateOf=t=>{if(t.rate!=null)return t.rate;let n=1,ok=1;const w=t.width<1?.6:1;for(const [da,pf,dt] of [[.3,1,0],[-.3,1,0],[.55,1,0],[-.55,1,0],[0,.88,0],[0,1.12,0],[0,1,.3],[0,1,-.3],[.3,1.1,0]]){n++;if(quickT({angle:t.aim+da*w,power:t.power*pf,top:t.top+dt,side:t.side||0},t))ok++;}
  t.rate=ok/n;t.final=t.rate*.6+(t.score||0)*.4-(t.mode==='direct'?0:.08);return t.rate;};
 // 1. Straight-in and cut pots by geometry; thin cuts are only reported, never suggested.
 const mine=live.filter(b=>legal.includes(b.id)),cands=[],thin=[];
 if(lesson?.kind!=='bank')for(const b of mine)for(let p=0;p<6;p++){if(lesson?.pocket!=null&&p!==lesson.pocket)continue;if(ask?.pockets&&!ask.pockets.includes(p))continue;const g=geom(state.cue,b,p,live);if(!g||!g.open)continue;const c={id:b.id,hit:b.id,pot:b.id,pocket:p,mode:'direct',cut:g.cut,aim:g.aim};if(g.cut>cutLimit(g.d2)){if(g.cut<82)thin.push(c);continue;}cands.push({...c,geo:(1-g.cut/70)*(1-Math.min(.5,(g.d1+g.d2)/(W*2.7)))});}
 cands.sort((a,b)=>b.geo-a.geo);
 const pots=[];for(const c of cands.slice(0,snooker?4:6)){const w=windowOf(c,c.cut>45?6:4,.2,40);if(w)pots.push(w);}onProgress(sims);
 const SH=[[22,0],[26,-.5],[30,-1],[30,1],[34,-.3],[34,-.6],[40,0],[40,-1],[40,1],[52,-.6],[52,.6],[62,0]];
 let D;if(snooker&&!lesson&&pots.length>2){const lean=develop(pots,[[30,-1],[34,-.5],[40,0],[40,1],[52,-.6]]);const keep=[];for(const t of lean.top){const c=pots.find(q=>q.id===t.id&&q.pocket===t.pocket);if(c&&!keep.includes(c))keep.push(c);if(keep.length>=2)break;}
  const more=develop(keep,[[22,0],[26,-.5],[30,1],[40,-1],[46,-1],[52,.6],[62,0]]);const seen=new Set();D={tried:[...lean.tried,...more.tried],top:[...lean.top,...more.top].sort((a,b)=>b.final-a.final).filter(t=>{const k=t.id+'/'+t.pocket+'/'+t.power+'/'+t.top;if(seen.has(k))return false;seen.add(k);return true;}).slice(0,3)};}
 else D=develop(pots,ask?.shapes||lesson?.shapes||SH);
 // 1b. Position like a pro: fine-tune pace, tip and side (english) around the best shapes for the two best pots, and judge
 // each position by where a normal player's white lands (pace ±3%, spin ±0.15), not the exact spot: a forgiving zone wins.
 if(polish&&!lesson&&!ask?.shapes&&D.top.length){const robust=t=>{let sum=0,n=0,sp=0;for(const [pf,dt,ds] of [[1.03,0,0],[.97,0,0],[1,.15,0],[1,-.15,0],[1,0,t.side?.15:0]]){const r=full({angle:t.aim,power:t.power*pf,top:t.top+dt,side:(t.side||0)+ds});const j=judge(r,t);n++;if(!j)continue;sp+=Math.hypot(r.end[0].x-t.finish.x,r.end[0].y-t.finish.y);sum+=j.win?1:j.next.length?ease(r.end[0],j.next,objectsOf(r.end),snooker,ONLY).e:.8;}
   t.zone=sum/n;t.spread=sp/n;t.score=(t.score*.45+t.zone*.55);return t;};
  // Seeds: the two most makeable pots (any of them may give the best position once every pace and tip is tried).
  const seeds=[];for(const t of [...D.top,...[...D.tried].sort((a,b)=>b.score-a.score)]){if(seeds.some(x=>x.id===t.id&&x.pocket===t.pocket))continue;if(t.rate!=null&&t.rate<.4)continue;if(seeds.length&&snooker&&(t.final??0)<(seeds[0].final??0)*.9)continue;seeds.push(t);if(seeds.length>=2)break;}
  // Every pace × tip, not a few hand-picked shapes: soft natural roll that dies before a cushion, stun on a cut,
  // small or deep screw, firm follow... whichever leaves the next ball easiest is found on any table.
  const PACE=snooker?[18,25,33,42,52,62]:[16,21,27,33,40,48,56,64],TIP=snooker?[-1.3,-.8,-.3,.1,.6,1.1]:[-1.3,-.8,-.4,0,.3,.7,1.1];
  const fresh=[];for(const sd0 of seeds){const c=pots.find(q=>q.id===sd0.id&&q.pocket===sd0.pocket);if(!c)continue;const shp=[];
   for(const pw of PACE)for(const tp of TIP)if(!D.tried.some(t=>t.id===c.id&&t.pocket===c.pocket&&t.power===pw&&t.top===tp&&!t.side))shp.push([pw,tp,0]);
   const G=develop([c],shp).tried;fresh.push(...G);
   // Then refine the three best (coarse to fine): softer/firmer, a little more or less tip, and side only if it really helps.
   const best3=[...G,...D.tried.filter(t=>t.id===c.id&&t.pocket===c.pocket)].sort((a,b)=>b.score-a.score).slice(0,3),ref=[],key=new Set();const add=(pw,tp,sd)=>{tp=Math.round(Math.max(-1.4,Math.min(1.4,tp))*10)/10;const k=pw+'|'+tp+'|'+sd;if(pw<14||pw>66||key.has(k))return;key.add(k);ref.push([pw,tp,sd]);};
   for(const t of best3){add(t.power-5,t.top,0);add(t.power+5,t.top,0);add(t.power,t.top-.3,0);add(t.power,t.top+.3,0);add(t.power,t.top,-.5);add(t.power,t.top,.5);}
   fresh.push(...develop([c],ref).tried);}
  for(const t of fresh)if(t.side)t.score-=.02;// side only when it really helps (it is also marked down as harder above)
  const pool=[...D.tried,...fresh].sort((a,b)=>b.score-a.score);const picked=[];
  for(const t of pool){if(picked.filter(x=>x.id===t.id&&x.pocket===t.pocket).length>=3)continue;picked.push(t);if(picked.length>=4)break;}
  for(const t of picked)robust(t);picked.sort((a,b)=>b.score-a.score);
  const top=[];for(const t of picked){if(top.some(x=>x.id===t.id&&x.pocket===t.pocket))continue;t.rate=null;rateOf(t);top.push(t);}
  for(const t of D.top)if(!top.some(x=>x.id===t.id&&x.pocket===t.pocket))top.push(t);
  top.sort((a,b)=>b.final-a.final);D={tried:[...picked,...D.tried.filter(t=>!picked.includes(t)),...fresh],top:top.slice(0,3)};onProgress(sims);}
 let all=[...D.top],tried=[...D.tried];
 // 2. No reliable direct pot: what a professional looks for next — a bank off one cushion, or a combination.
 if(lesson?.kind==='bank'||(!lesson&&!ask?.direct&&(!all[0]||all[0].rate<.5))||(lesson&&!all[0])){
  const banks=[],combos=[];
  for(const b of mine)for(let p=0;p<6;p++)if((lesson?.pocket==null||lesson.pocket===p)&&(!ask?.pockets||ask.pockets.includes(p)))for(const g of bankGeom(state.cue,b,p,live))banks.push({id:b.id,hit:b.id,pot:b.id,pocket:p,mode:'bank',cut:g.cut,aim:g.aim,rail:g.rail,geo:(1-g.cut/60)*(1-Math.min(.6,(g.d1+g.d2)/(W*3)))});
  if(lesson?.kind!=='bank')for(const a of mine)for(const b of live)if(b.id!==a.id&&b.id!==0)for(let p=0;p<6;p++){if(ask?.pockets&&!ask.pockets.includes(p))continue;const g=comboGeom(state.cue,a,b,p,live);if(g)combos.push({id:a.id,hit:a.id,pot:b.id,pocket:p,mode:'combo',cut:g.cut,aim:g.aim,geo:(1-g.cut/50)*(1-g.c2/40)*(1-Math.min(.6,(g.d1+g.d2)/(W*3)))});}
  banks.sort((a,b)=>b.geo-a.geo);combos.sort((a,b)=>b.geo-a.geo);
  const bw=[];for(const c of banks.slice(0,4)){const w=windowOf(c,8,.4,45);if(w)bw.push(w);}
  for(const c of combos.slice(0,3)){const w=windowOf(c,4,.2,40);if(w)bw.push(w);}onProgress(sims);
  const X=develop(bw,lesson?.kind==='bank'?[[35,0],[45,0],[55,0],[45,-.6]]:(lesson?.shapes||[[35,0],[45,0],[55,0],[45,-.6],[30,-1]]));all.push(...X.top);tried.push(...X.tried);}
 all.sort((a,b)=>b.final-a.final);const top3=all.slice(0,3);onProgress(sims);
 const best=top3[0];
 // The tempting thin cut it is skipping, with its real odds.
 let skipped=null;const th=thin.sort((a,b)=>a.cut-b.cut)[0];if(th){let ok=0;for(const da of [0,.3,-.3,.55,-.55])if(quickT({angle:th.aim+da,power:40,top:0,side:0},th))ok++;skipped={id:th.id,pocket:th.pocket,rate:ok/5};}
// The aim is the middle of the pocket window FOR THE PACE AND SPIN THAT WILL BE PLAYED (throw, swerve and pace move
// the window): found with a plain hit first, it could sit on the edge after the spin was chosen (user saw it miss).
const recentre=t=>{const sh={power:t.power,top:t.top,side:t.side||0},okAt=a=>quickT({angle:a,...sh},t),st=.03;let a0=null;
  for(const d of [0,.03,-.03,.06,-.06,.1,-.1,.15,-.15,.22,-.22,.3,-.3,.4,-.4,.5,-.5]){if(okAt(t.aim+d)){a0=t.aim+d;break;}}if(a0==null)return t;
  let lo=a0,hi=a0;for(let k=0;k<40&&okAt(lo-st);k++)lo-=st;for(let k=0;k<40&&okAt(hi+st);k++)hi+=st;const aim=(lo+hi)/2;if(Math.abs(aim-t.aim)<.005)return {...t,width:Math.max(t.width||0,hi-lo+st)};
  const r=full({angle:aim,...sh}),j=judge(r,t);if(!j)return t;const cf=r.end[0];
  const nextIds=lesson?.second!=null&&j.next.includes(lesson.second)?[lesson.second]:j.next;
  const nx=j.win?{e:1,info:null}:ease(cf,nextIds,objectsOf(r.end),snooker,ONLY);
  let objPath=t.objPath;if(t.mode==='bank'){const rail=r.events.find(e=>e.type==='rail'&&e.ball===t.pot&&!e.jaw),b=ballAt(t.pot);if(rail)objPath=[{x:b.x,y:b.y},{x:rail.bx??rail.x,y:rail.by??rail.y},{x:pockets[t.pocket][0],y:pockets[t.pocket][1]}];}
  const updated={...t,aim,width:hi-lo+st,finish:{x:cf.x,y:cf.y},next:nx.info,ease:nx.e,win:j.win,objPath,rate:null};
  rateOf(updated);return updated;};
const mk=best0=>{const best=recentre(best0);
  // Show the pot and the next clear option from its simulated finish; replan after the actual shot.
  const route=[best.pot];if(best.next)route.push(best.next.id);
  return {kind:'pot',mode:best.mode,pot:best.pot,objPath:best.objPath,id:best.id,pocket:best.pocket,aim:best.aim,power:best.power,top:best.top,side:best.side,tol:Math.max(.12,Math.min(.45,best.width/3)),finish:best.finish,rate:best.rate,next:best.next,route:route.slice(0,4),win:best.win,ease:best.ease,zone:best.zone,spread:best.spread,skipped:skipped&&skipped.rate<best.rate?skipped:null,sims};};
 // Practice: up to two different options (another ball, or the same pot played for a different position).
 const potPlan=()=>{const plan=mk(best);if((match&&!match.solo)||lesson)return plan;const alts=[best];
  for(const t of [...top3.slice(1),...tried]){if(alts.length>=2)break;if(alts.some(x=>x.pot===t.pot&&x.pocket===t.pocket&&dist(x.finish,t.finish)<10*R))continue;if(rateOf(t)<.4)continue;alts.push(t);}
  plan.alts=alts.map(mk);return plan;};
 // Snooker punishes a miss far more (a red left over the pocket is a break), so take only the surer pots straight away.
 if(best&&(best.rate>=(snooker&&!lesson&&!ask?.ids?.length?.6:.4)||(lesson&&best.rate>=.2)))return potPlan();
 if(ask){const why=[];for(const b of mine)for(let p=0;p<6;p++){if(ask.pockets&&!ask.pockets.includes(p))continue;const g=geom(state.cue,b,p,live);
   const blocker=(a,c)=>live.find(o=>o.id!==b.id&&o.id!==0&&(()=>{const dx=c.x-a.x,dy=c.y-a.y,l=dx*dx+dy*dy||1,t=((o.x-a.x)*dx+(o.y-a.y)*dy)/l;return t>0&&t<1&&Math.hypot(a.x+t*dx-o.x,a.y+t*dy-o.y)<=2*R-.2;})());
   let w;if(!g)w={why:'angle'};else if(!g.open){const gp={x:b.x-(pockets[p][0]-b.x)/g.d2*2*R,y:b.y-(pockets[p][1]-b.y)/g.d2*2*R},o1=blocker(state.cue,gp),o2=blocker(b,{x:pockets[p][0],y:pockets[p][1]});w={why:'blocked',by:(o2||o1)?.id,path:o2?'pocket':'white'};}
   else if(g.cut>cutLimit(g.d2))w={why:'thin',cut:Math.round(g.cut)};else{const c=tried.find(t=>t.pot===b.id&&t.pocket===p)||all.find(t=>t.pot===b.id&&t.pocket===p);w=c?{why:'ok',rate:c.rate}:{why:'drop',cut:Math.round(g.cut)};}
   why.push({id:b.id,pocket:p,...w});}
  if(best)return {...potPlan(),asked:true,why};return {kind:'none',asked:true,why,sims};}
 // 5. Nothing reliable: a safety that leaves the opponent the least.
 let safe=null;
 for(const b of live.filter(b=>legal.includes(b.id)).sort((a,b)=>dist(state.cue,a)-dist(state.cue,b)).slice(0,snooker?5:3)){const d=dist(state.cue,b);if(d<2*R)continue;const base=Math.atan2(b.y-state.cue.y,b.x-state.cue.x)/rad,half=Math.asin(Math.min(1,2*R/d))/rad;
  for(const f of [-.8,-.55,-.3,0,.3,.55,.8])for(const [power,top] of snooker?[[14,0],[24,-.6],[32,-.6],[44,-.3],[54,0]]:[[14,0],[24,-.6],[32,-.6]]){const angle=base+f*half;const r=full({angle,power,top,side:0});const first=r.events.find(e=>e.type==='contact'&&e.balls.includes(0));if(!first||!legal.includes(first.balls.find(x=>x!==0)))continue;if(r.end[0].active===false)continue;
   let theirs;if(match){const out=resolveShot(match,state.objects,r);if(out.foul||out.winner)continue;if(out.turn===me)continue;theirs=legalTargets(out,objectsOf(r.end));}else theirs=objectsOf(r.end).filter(o=>o.active!==false).map(o=>o.id);
   const opp=ease(r.end[0],theirs,objectsOf(r.end),false).e;if(safe&&opp>=safe.opp)continue;
   // A thin safety must survive a human's aim: a fraction either way must still hit a legal ball first with no foul.
   let firm=true;for(const da of [-.2,.2]){const q=full({angle:angle+da,power,top,side:0}),f2=q.events.find(e=>e.type==='contact'&&e.balls.includes(0));if(!f2||!legal.includes(f2.balls.find(x=>x!==0))||q.end[0].active===false||(match&&resolveShot(match,state.objects,q).foul)){firm=false;break;}}if(!firm)continue;
   safe={kind:'safety',id:first.balls.find(x=>x!==0),aim:angle,power,top,side:0,tol:.5,finish:{x:r.end[0].x,y:r.end[0].y},opp};}onProgress(sims);}
 // A fair pot beats a safety that still leaves the opponent something easy.
 if(best&&((best.rate>=.4&&(!safe||safe.opp>.3))||(best.rate>=.25&&(!safe||safe.opp>.45))))return potPlan();
 if(safe)return {...safe,bestPot:best?{id:best.id,pocket:best.pocket,rate:best.rate}:null,skipped,sims};
 // 6. Snookered: find the ball off one or two cushions (mirror the ball across the cushions, then check with real physics).
 const kick=findKick(state,match,legal,live,me,snooker,()=>sims++);if(kick)return {...kick,skipped,sims};
 if(best&&best.rate>0)return potPlan();
 const near=mine.sort((a,b)=>dist(state.cue,a)-dist(state.cue,b))[0];
 return {kind:'none',id:near?.id,skipped,sims};
}

// Snookered: sweep every direction with the real physics (cushions are not perfect mirrors), keep the windows of aim
// that reach a legal ball first, and pick the widest one that leaves the opponent the least.
function findKick(state,match,legal,live,me,snooker,count){
 const firstHit=(angle,power=55)=>{count();const r=simulate({...state,angle,power,top:0,side:0,record:false,until:(b,ev)=>ev.some(e=>(e.type==='contact'&&e.balls.includes(0))||e.type==='scratch'||(e.type==='pot'&&e.ball===0))});const f=r.events.find(e=>e.type==='contact'&&e.balls.includes(0));const id=f?f.balls.find(x=>x!==0):null;return id!=null&&legal.includes(id);};
 const hits=[];for(let a=0;a<360;a+=2)if(firstHit(a))hits.push(a);
 const wins=[];for(const a of hits){const w=wins.at(-1);if(w&&a-w.hi<=2)w.hi=a;else wins.push({lo:a,hi:a});}
 if(wins.length>1&&wins[0].lo===0&&wins.at(-1).hi===358){const w=wins.pop();wins[0].lo=w.lo-360;}
 for(const w of wins){let n=0;while(n<8&&firstHit(w.hi+.25)){w.hi+=.25;n++;}n=0;while(n<8&&firstHit(w.lo-.25)){w.lo-=.25;n++;}w.width=w.hi-w.lo+.25;w.aim=(w.lo+w.hi)/2;}
 wins.sort((a,b)=>b.width-a.width);
 let best=null;
 for(const f of wins.slice(0,4))for(const power of [42,55,66]){count();const r=simulate({...state,angle:f.aim,power,top:0,side:0,record:false});if(r.end[0].active===false)continue;const first=r.events.find(e=>e.type==='contact'&&e.balls.includes(0));if(!first)continue;const hitId=first.balls.find(x=>x!==0);if(!legal.includes(hitId))continue;
  let theirs,stay=false;if(match){const out=resolveShot(match,state.objects,r);if(out.foul)continue;if(out.winner&&out.winner!==me)continue;stay=out.turn===me;theirs=legalTargets(out,objectsOf(r.end));}else theirs=objectsOf(r.end).filter(o=>o.active!==false).map(o=>o.id);
  const path=[{x:state.cue.x,y:state.cue.y}];for(const e of r.events){if(e===first)break;if(e.type==='rail'&&e.ball===0)path.push({x:e.bx??e.x,y:e.by??e.y});}
  // A human's pace is never exact: the kick must still find a legal ball a little softer or harder.
  let pw=0;for(const k of [.85,1.15])if(firstHit(f.aim,power*k))pw++;
  const rails=path.length-1,opp=stay?0:ease(r.end[0],theirs,objectsOf(r.end),false).e,score=Math.min(1,f.width/2)*.55+(1-opp)*.35-(rails>2?.15:0)+(power<60?.05:0)+pw*.15;
  const tb=state.objects.find(b=>b.id===hitId);path.push({x:first.pos?.[0]?.[0]??tb.x,y:first.pos?.[0]?.[1]??tb.y});
  if(!best||score>best.score)best={kind:'kick',id:hitId,aim:f.aim,power,top:0,side:0,tol:Math.max(.15,Math.min(.6,f.width/3)),rails,path,finish:{x:r.end[0].x,y:r.end[0].y},score,opp};}
 return best;}
// Test hook: the next-shot ease used to judge position.
export const coachEase=(cue,ids,balls,game)=>{setTableProfile(game);return ease(cue,ids,balls,game==='snooker');};
// Geometry for lesson position feedback: include both paths and the contact clearance.
export function nextShotCut(cue,ball,balls,only=null){
 if(!cue||cue.active===false||!ball||ball.active===false)return null;
 let best=null;
 for(let p=0;p<6;p++){if(only&&!only.includes(p))continue;const g=geom(cue,ball,p,balls);
  if(!g||!g.open||!Number.isFinite(g.cut)||g.cut>=80)continue;
  const [px,py]=pockets[p],len=Math.hypot(px-ball.x,py-ball.y),ghost={x:ball.x-(px-ball.x)/len*2*R,y:ball.y-(py-ball.y)/len*2*R};
  if(ghost.x<R||ghost.x>W-R||ghost.y<R||ghost.y>H-R)continue;
  if(balls.some(b=>b.active!==false&&b.id!==0&&b.id!==ball.id&&dist(b,ghost)<2*R-.2))continue;
  if(!best||g.cut<best.c)best={c:g.cut,pocket:p};
 }return best;
}
