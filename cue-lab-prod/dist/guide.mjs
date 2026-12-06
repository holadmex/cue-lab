// Paths are sampled from the same shot simulation used for playback.
// The aim line reaches the object ball (user, 4 Dec 2026: the one part of ChatGPT's 4 Dec guide change that was kept):
// a short connector from the white's centre at impact to the object ball's surface.
export function contactBridge(end){if(!end.hit)return null;const dx=end.hit.x-end.x,dy=end.hit.y-end.y,d=Math.hypot(dx,dy);if(d<1e-9)return null;return {from:[end.x,end.y],to:[end.hit.x-dx/d*R,end.hit.y-dy/d*R]};}
export function liveObjectPath(result,id){
 if(!result?.frames?.length)return [];
 const contact=result.events.find(e=>e.type==='contact'&&e.balls.includes(0)&&e.balls.includes(id));if(!contact)return [];
 const rails=result.events.filter(e=>e.type==='rail'&&!e.jaw&&e.ball===id&&e.t>contact.t);
 const collision=result.events.find(e=>e.type==='contact'&&e.t>contact.t+.02&&e.balls.includes(id));
 const pot=result.events.find(e=>e.type==='pot'&&e.ball===id);
 // A bank that drops within 3 cushions is followed all the way into the pocket; otherwise the route ends at its
 // second cushion (no longer lines than the shot needs).
 const potIn3=!!pot&&rails.filter(r=>r.t<pot.t).length<=3&&(!collision||collision.t>pot.t);
 const end=potIn3?pot.t:Math.min(rails[1]?.t??Infinity,collision?.t??Infinity,pot?.t??Infinity);
 const points=[];for(const f of result.frames){if(f.t<contact.t-.02||f.t>end+.018)continue;const b=f.balls.find(b=>b.id===id);if(!b)continue;if(!points.length||Math.hypot(b.x-points.at(-1)[0],b.y-points.at(-1)[1])>.35)points.push([b.x,b.y]);}
 return points;
}

// ---- Aim guide geometry, shared by the app and the tests ----
// The app draws exactly what these return, so tests can check the drawn lines against the physics.
import {R,W,H,pockets,cornerHole,sideHole} from './physics.mjs';

const unit=(x,y)=>{const d=Math.hypot(x,y);return d>1e-9?[x/d,y/d]:null;};
const SUBSTEP=1/240+1e-6; // the longest physics step: events in one step happen "at the same instant"
const offFelt=p=>p[0]<R-.01||p[0]>W-R+.01||p[1]<R-.01||p[1]>H-R+.01;
// How far a straight line from p in direction u can run before it meets a cushion line (never behind p).
function toCushion(p,u,len){let s=len;for(const [q,v,lo,hi] of [[p[0],u[0],R,W-R],[p[1],u[1],R,H-R]])if(Math.abs(v)>1e-9){const t=((v>0?Math.max(hi,q):Math.min(lo,q))-q)/v;if(t<s)s=t;}return Math.max(0,s);}
const firstCueContact=result=>result?.events?.find(e=>e.type==='contact'&&e.balls.includes(0));
// Fresh: a complete simulation run for exactly this aim (the app marks it with .aim).
const fresh=(result,angleDeg)=>!!result&&result.aim===angleDeg&&Array.isArray(result.events)&&Array.isArray(result.frames)&&result.frames.length>0&&Array.isArray(result.end);
// A contact the physics registers while the ball also meets a cushion or jaw in that same step is recorded
// a little past the cushion; the ball's real centre is the one the cushion puts it back to.
function realCentre(events,e,id){const p=e.pos?.[id];if(!p)return null;if(!offFelt(p))return p;const r=events.find(f=>f.type==='rail'&&f.ball===id&&Math.abs(f.t-e.t)<SUBSTEP&&Math.hypot(f.bx-p[0],f.by-p[1])<R);return r?[r.bx,r.by]:p;}

// The ball the cue ball meets first along the aim line (the white travels straight: no squirt or swerve),
// and where the cue ball centre is then (the ghost ball). No ball: where it meets a cushion.
// With a fresh simulation for this aim the guide follows what really happens first: near a cushion or
// from a pocket mouth, whether the white meets a ball, a cushion or a jaw first depends on speed and on
// the jaws, which plain geometry can't see.
// The live aim guide (while the stick turns) needs only the start of the shot: the white's first ball or
// cushion, then the object ball and the white each followed past the end of the line drawn for them. This stop
// rule ends the simulation there (simulate({until})), several times sooner than playing the shot out. A ball
// that stops, drops or meets its next ball before that has its whole drawn line anyway.
// bank: the Bank guide is on, which draws the struck ball's whole bank route: it also runs until that ball has
// dropped, stopped, or met its second cushion or another ball after the contact.
export function guideUntil(objLen,whiteLen,bank=false){
 const pad=6*R;let start=null,dir=null,hit=null,o0=null,w0=null,tc=0;
 const settled=b=>!b.active||(Math.hypot(b.vx,b.vy)<.1&&Math.hypot(b.ux,b.uy)<.1);
 return (balls,events,t)=>{
  const w=balls[0];
  if(!start){start=[w.x,w.y];const v=Math.hypot(w.vx,w.vy);dir=v>1e-9?[w.vx/v,w.vy/v]:[1,0];}
  if(!hit){const c=events.find(e=>e.type==='contact'&&e.balls.includes(0));
   if(!c){
    // No ball yet: the white can still reach one only while it is (nearly) on its aim line.
    if(settled(w))return true;
    const off=Math.abs((w.x-start[0])*dir[1]-(w.y-start[1])*dir[0]);return off>2.5;}
   hit=balls.find(b=>b.id===c.balls.find(id=>id!==0));if(!hit)return false;o0=[hit.x,hit.y];w0=[w.x,w.y];tc=c.t;}
  const done=(b,p0,len)=>settled(b)||Math.hypot(b.x-p0[0],b.y-p0[1])>len+pad;
  // (Run on 0.15 s past that moment: the drawn route samples the ball a little beyond it.)
  const bankDone=()=>{if(!bank)return true;if(!hit.active)return t>(hit.potTime??t)+.05;if(settled(hit))return true;const r4=events.filter(e=>e.type==='rail'&&!e.jaw&&e.ball===hit.id&&e.t>tc)[3],hb=events.find(e=>e.type==='contact'&&e.t>tc+.02&&e.balls.includes(hit.id)),te=Math.min(r4?.t??Infinity,hb?.t??Infinity);return t>te+.15;};
  return done(hit,o0,objLen)&&done(w,w0,whiteLen)&&bankDone();
 };}
// The white touching a cushion (within 0.2) and aimed into that same cushion: no guide (8 Ball Pool behaviour).
export function intoOwnCushion(cue,angleDeg){const a=angleDeg*Math.PI/180,dx=Math.cos(a),dy=Math.sin(a);
 return (cue.y-R<=.2&&dy<-1e-3)||(H-R-cue.y<=.2&&dy>1e-3)||(cue.x-R<=.2&&dx<-1e-3)||(W-R-cue.x<=.2&&dx>1e-3);}
export function aimHitAt(cue,angleDeg,objects,result=null){
 // (Not when the white really meets a ball first: a ball touching it on the cushion is still hit.)
 if(intoOwnCushion(cue,angleDeg)&&!(result&&result.aim===angleDeg&&Array.isArray(result.events)&&result.events.find(e=>(e.type==='contact'&&e.balls.includes(0))||((e.type==='rail'||e.type==='scratch')&&e.ball===0))?.type==='contact'))return {x:cue.x,y:cue.y,hit:null,none:true};
 const a=angleDeg*Math.PI/180,dx=Math.cos(a),dy=Math.sin(a),along=p=>Math.max(0,(p[0]-cue.x)*dx+(p[1]-cue.y)*dy);let d=1000,hit=null;const onLine=[];
 for(const b of objects){if(b.active===false)continue;const vx=b.x-cue.x,vy=b.y-cue.y,t=vx*dx+vy*dy,cross=vx*dy-vy*dx;if(t>0&&Math.abs(cross)<2*R){const near=t-Math.sqrt(4*R*R-cross*cross);if(near>0){onLine.push([near,b]);if(near<d){d=near;hit=b;}}}}
 const wall=toCushion([cue.x,cue.y],[dx,dy],1000);if(wall<d){d=wall;hit=null;}
 if(result&&result.aim===angleDeg&&Array.isArray(result.events)){
  const first=result.events.find(e=>(e.type==='contact'&&e.balls.includes(0))||((e.type==='rail'||e.type==='scratch')&&e.ball===0));
  // The white brushing a cushion it rests against (or runs along) still goes on to the ball: if its real
  // track stays on the aim line (within 0.6) all the way to its first ball, that ball is what the shot hits.
  const contact=result.events.find(e=>e.type==='contact'&&e.balls.includes(0)),T=result.tracks?.[0];
  if(first?.type==='contact'){const real=onLine.filter(([,b])=>first.balls.includes(b.id)).sort((p,q)=>p[0]-q[0])[0];if(real){const c=realCentre(result.events,first,0);d=c&&offFelt(first.pos[0])?Math.min(real[0],along(c)):real[0];
   // Never past the cushion line unless the white really gets there (into a pocket mouth): a ball meeting the
   // white and the cushion in one instant is struck with the white at the cushion, not inside it.
   if(c&&offFelt([cue.x+dx*d,cue.y+dy*d]))d=Math.min(d,Math.max(wall,along(c)));hit=real[1];}}
  else if(first?.type==='rail'){
   // A cushion first: the aim line ends at the cushion. Shots off a cushion are the bank guide's job, never the
   // aim guide's. Only a white brushing a cushion but running straight on (its real track stays within 1.5 of the
   // aim line all the way to its first ball) still shows that ball: that is no bank.
   const to=contact&&T?realCentre(result.events,contact,0):null,railsBefore=contact?result.events.filter(e=>e.type==='rail'&&e.ball===0&&e.t<contact.t).length:99,ball=to&&railsBefore===1&&objects.find(b=>contact.balls.includes(b.id)&&b.id!==0&&b.active!==false);
   let ok=!!ball;if(ok){for(let k=0;k+2<T.length&&T[k]<=contact.t;k+=3){if(Math.abs((T[k+1]-cue.x)*dy-(T[k+2]-cue.y)*dx)>1.5){ok=false;break;}}}
   if(ok&&Math.abs((to[0]-cue.x)*dy-(to[1]-cue.y)*dx)>1.5)ok=false;
   if(ok)return {x:to[0],y:to[1],hit:ball};
   d=along([first.bx,first.by]);hit=null;}
 }
 return {x:cue.x+dx*d,y:cue.y+dy*d,hit};
}
const nextEvent=(result,id,k)=>{for(let j=k;j<result.events.length;j++){const e=result.events[j];if((e.type==='rail'&&e.ball===id)||((e.type==='pot'||e.type==='scratch')&&e.ball===id)||(e.type==='contact'&&e.balls.includes(id)))return [e,j];}return [null,-1];};
// Potted: the physics records the ball deep in the pocket; the line ends at the pocket itself (the point on
// the ball's way in closest to the pocket), never in the wood behind it.
function intoPocket(e,from){const pk=pockets[e.pocket],vx=e.bx-from[0],vy=e.by-from[1],L2=vx*vx+vy*vy;if(!pk||L2<1e-9)return [e.bx,e.by];const t=Math.max(0,Math.min(1,((pk[0]-from[0])*vx+(pk[1]-from[1])*vy)/L2));return [from[0]+vx*t,from[1]+vy*t];}
// The ball's next event that is a real turn: touches before it has moved half a unit (a double touch, a
// ball or cushion it rests against) are passed over; the recorded path takes care of them.
// Cushion touches don't end a line: the ball's own path decides (a real bounce turns it away at once; a ball
// brushing along the rail keeps a straight line), so the line changes smoothly as the aim moves.
function nextStop(result,id,k,from){for(;;){const [e,j]=nextEvent(result,id,k);if(!e)return {e:null};if(e.type==='rail'){k=j+1;continue;}const pot=e.type==='pot'||e.type==='scratch',q=pot?intoPocket(e,from):e.type==='contact'?realCentre(result.events,e,id):[e.bx,e.by];if(!q)return {e:null};if(pot||Math.hypot(q[0]-from[0],q[1]-from[1])>=.5)return {e,q,j};k=j+1;}}
// The longest straight run of a ball's real path from start (time t0), through its recorded positions up to
// time t1 (its next event, centre endPt): the furthest point such that every recorded point before it stays
// within 0.4 of one straight line, carried on to where the path leaves that line, at most maxLen long.
// Returns {to:[x,y], whole:true when it runs straight all the way to endPt}.
// The ball's real path on from point p (reached after time t0, before its next event at t1), as points about 0.6
// apart, at most left long; ends at endPt when it gets there.
function curveOn(result,id,p,t0,t1,left,endPt){
 const i=result.frames[0].balls.findIndex(b=>b.id===id),T=result.tracks?.[i];if(i<0||!T)return [];
 let k0=-1,bd=Infinity;for(let k=0;k+2<T.length;k+=3){if(T[k]<t0)continue;if(T[k]>=t1)break;const d=Math.hypot(T[k+1]-p[0],T[k+2]-p[1]);if(d<bd){bd=d;k0=k;}}
 if(k0<0||bd>.6)return [];const out=[];let last=p,arc=0;
 for(let k=k0+3;k+2<T.length;k+=3){if(T[k]>=t1)break;const q=[T[k+1],T[k+2]],dl=Math.hypot(q[0]-last[0],q[1]-last[1]);if(dl<.6)continue;
  if(arc+dl>=left){const f=(left-arc)/dl;out.push([last[0]+(q[0]-last[0])*f,last[1]+(q[1]-last[1])*f]);return out;}out.push(q);arc+=dl;last=q;}
 if(endPt&&arc+Math.hypot(endPt[0]-last[0],endPt[1]-last[1])<=left)out.push(endPt);
 return out;
}
function straightRun(result,id,start,t0,t1,endPt,maxLen){
 const i=result.frames[0].balls.findIndex(b=>b.id===id);if(i<0)return {to:start,whole:false};const P=[start];let arc=0;
 // The ball's positions at every physics step (tracks) when the simulation recorded them, else the frames.
 // Thinned to one point every 0.3 (well inside the 0.4 straightness test) so a slow ball stays cheap.
 const add=(t,x,y)=>{if(t<=t0)return true;if(t>=t1)return false;const p=P.at(-1),dl=Math.hypot(x-p[0],y-p[1]);if(dl<.3)return true;P.push([x,y]);arc+=dl;return arc<=maxLen+8;};
 const T=result.tracks?.[i];if(T){for(let k=0;k+2<T.length;k+=3)if(!add(T[k],T[k+1],T[k+2]))break;}
 else for(const f of result.frames){const b=f.balls[i];if(!b.active&&f.t>t0)break;if(!add(f.t,b.x,b.y))break;}
 if(endPt&&arc<=maxLen+8)P.push(endPt);
 // The straight line from start that keeps every recorded point within 0.4, as long as one exists: each point
 // allows only a narrow range of directions; the line runs on while some direction suits them all. Aiming at
 // the whole path (not at one recorded point) keeps the line steady when a ball zig-zags along a cushion.
 const TOL=.4;let lo=-Infinity,hi=Infinity,ref=null,best=0;
 const wrap=a=>{while(a-ref>Math.PI)a-=2*Math.PI;while(a-ref<-Math.PI)a+=2*Math.PI;return a;};
 const fits=(q,l,h)=>{const r=Math.hypot(q[0]-start[0],q[1]-start[1]);if(r<=TOL)return [l,h];const f=ref===null?Math.atan2(q[1]-start[1],q[0]-start[0]):wrap(Math.atan2(q[1]-start[1],q[0]-start[0])),d=Math.asin(TOL/r);return [Math.max(l,f-d),Math.min(h,f+d)];};
 for(let m=1;m<P.length;m++){if(ref===null&&Math.hypot(P[m][0]-start[0],P[m][1]-start[1])>TOL)ref=Math.atan2(P[m][1]-start[1],P[m][0]-start[0]);const [l,h]=fits(P[m],lo,hi);if(l>h)break;lo=l;hi=h;best=m;}
 if(!best||ref===null)return {to:start,whole:false};
 const th=isFinite(lo)&&isFinite(hi)?(lo+hi)/2:ref,u=[Math.cos(th),Math.sin(th)],along=q=>(q[0]-start[0])*u[0]+(q[1]-start[1])*u[1];
 let reach=0;for(let m=1;m<=best;m++)reach=Math.max(reach,along(P[m]));
 // Carry on along the stretch to the next recorded point while it stays within 0.4 of the line (not towards
 // an event point: the physics moves a ball back out of a cushion there).
 if(best<P.length-1&&!(endPt&&best+1===P.length-1)){const a=P[best],b=P[best+1],dev=q=>Math.abs((q[0]-start[0])*u[1]-(q[1]-start[1])*u[0]);let t0=0,t1=1;
  if(dev(b)>TOL){for(let k=0;k<24;k++){const t=(t0+t1)/2,q=[a[0]+(b[0]-a[0])*t,a[1]+(b[1]-a[1])*t];if(dev(q)<=TOL)t0=t;else t1=t;}}else t0=1;
  reach=Math.max(reach,along([a[0]+(b[0]-a[0])*t0,a[1]+(b[1]-a[1])*t0]));}
 if(reach>=maxLen)return {to:[start[0]+u[0]*maxLen,start[1]+u[1]*maxLen],whole:false};
 return {to:[start[0]+u[0]*reach,start[1]+u[1]*reach],whole:!!endPt&&best===P.length-1};
}
// A straight run that ends in a pocket (run on its real recorded path only: the pocket point is not a
// position of the ball) stops at the pocket, not at the last position recorded inside it.
// A pot counts for this run only when the ball goes straight in: no cushion on the way except the pocket's
// own jaws (a ball that passes a pocket and drops in it later, after other cushions, is not capped there).
const directPot=(result,id,t0,e)=>!!e&&(e.type==='pot'||e.type==='scratch')&&result.events.every(f=>!(f.type==='rail'&&f.ball===id&&f.t>t0&&f.t<e.t&&Math.hypot(f.bx-e.bx,f.by-e.by)>3*R));
function capAtPocket(run,start,e,q){if(!e||(e.type!=='pot'&&e.type!=='scratch'))return run;
 // Only when this straight run really ends at that pocket (it may drop much later, after other cushions).
 if(Math.hypot(run.to[0]-e.bx,run.to[1]-e.by)>3*R)return run;const d=Math.hypot(run.to[0]-start[0],run.to[1]-start[1]),dq=Math.hypot(q[0]-start[0],q[1]-start[1]);return d>dq&&d>1e-9?{to:[start[0]+(run.to[0]-start[0])/d*dq,start[1]+(run.to[1]-start[1])/d*dq],whole:run.whole}:run;}
// The object-ball line as drawn: straight legs along the ball's real path. The first runs from the ball as
// far as it goes straight: to where it meets a cushion, a ball or a pocket, or stops, or until its path bends.
// A second leg only for a ball on the cushion (any bounce) or a brush that turns it by under 3 degrees.
// At most L long. Without a fresh simulation for this aim: plain geometry (ghost ball to object ball),
// stopped at the cushion. Returns {points:[[x,y],...]}.
export function objectGuideLine(result,hit,end,L,angleDeg=result?.aim){
 const limit=isFinite(L)?L:60,geo=unit(hit.x-end.x,hit.y-end.y)||[1,0],s0=toCushion([hit.x,hit.y],geo,limit),plain={points:[[hit.x,hit.y],[hit.x+geo[0]*s0,hit.y+geo[1]*s0]]};
 if(!fresh(result,angleDeg))return plain;
 const ev=result.events,c=firstCueContact(result);if(!c||!c.balls.includes(hit.id)||!c.pos)return plain;
 // A ball that clips a pocket jaw and rattles out (no pot): the line ends where it meets the jaw. Real jaws are rubber
 // and a rattle is unpredictable (a cue tip's width decides it), so no line is drawn off it (user chose real jaws, 3 Dec).
 {const jw=ev.find(e=>e.type==='rail'&&e.jaw&&e.ball===hit.id&&e.t>c.t),potted=ev.some(e=>e.type==='pot'&&e.ball===hit.id),
  before=jw&&ev.some(e=>e.t>c.t&&e.t<jw.t&&((e.type==='rail'&&!e.jaw&&e.ball===hit.id)||(e.type==='contact'&&e.t>c.t+.02&&e.balls.includes(hit.id))));
  if(jw&&!potted&&!before){const d=Math.hypot(jw.bx-hit.x,jw.by-hit.y);if(d<=limit)return {points:[[hit.x,hit.y],[jw.bx,jw.by]]};}}
 const pts=[[hit.x,hit.y]];let start=pts[0],t0=c.t,k=ev.indexOf(c)+1,left=limit,prevDir=null;
 // When an object ball starts close to a cushion (within 0.5*R of that rail) and its very first event is a
 // kiss on that same cushion, follow through the kiss onto the rebound leg smoothly so near-rail shots keep
 // a full, continuous aim guide instead of collapsing into a short dangling stub or jumping at an arbitrary distance.
 const firstEv=ev.slice(k).find(e=>(e.type==='rail'&&e.ball===hit.id)||(e.type==='contact'&&e.t>c.t+.02&&e.balls.includes(hit.id))||((e.type==='pot'||e.type==='scratch')&&e.ball===hit.id));
 if(firstEv&&firstEv.type==='rail'&&!firstEv.jaw){
  const sameNearRail=(firstEv.ny>.5&&hit.y-R<=.5*R)||(firstEv.ny<-.5&&H-R-hit.y<=.5*R)||(firstEv.nx>.5&&hit.x-R<=.5*R)||(firstEv.nx<-.5&&W-R-hit.x<=.5*R);
  const rp=[firstEv.bx,firstEv.by],rd=Math.hypot(rp[0]-hit.x,rp[1]-hit.y);
  const atCushion=Math.min(Math.abs(rp[0]-R),Math.abs(W-R-rp[0]),Math.abs(rp[1]-R),Math.abs(H-R-rp[1]))<=.5;
  if(atCushion&&rd<=left){
   const kAfter=ev.indexOf(firstEv)+1,{e,q}=nextStop(result,hit.id,kAfter,rp),rest=result.end.find(b=>b.id===hit.id),endPt=e?q:rest?.active?[rest.x,rest.y]:null;
   const potted=e&&(e.type==='pot'||e.type==='scratch');
   if(rd<.15&&sameNearRail){
    const r2=capAtPocket(straightRun(result,hit.id,hit.x===rp[0]&&hit.y===rp[1]?rp:[hit.x,hit.y],firstEv.t,e?e.t:Infinity,potted?null:endPt,left),[hit.x,hit.y],directPot(result,hit.id,firstEv.t,e)?e:null,q);
    if(Math.hypot(r2.to[0]-hit.x,r2.to[1]-hit.y)>=.1)return {points:[[hit.x,hit.y],r2.to]};
   }else if(rd>=.15){
    const r2=capAtPocket(straightRun(result,hit.id,rp,firstEv.t,e?e.t:Infinity,potted?null:endPt,left-rd),rp,directPot(result,hit.id,firstEv.t,e)?e:null,q);
    const d2=Math.hypot(r2.to[0]-rp[0],r2.to[1]-rp[1]);
    if(d2>=.1){
     const ru=[(rp[0]-hit.x)/rd,(rp[1]-hit.y)/rd],u2=[(r2.to[0]-rp[0])/d2,(r2.to[1]-rp[1])/d2];
     const turn=Math.acos(Math.max(-1,Math.min(1,u2[0]*ru[0]+u2[1]*ru[1])))*180/Math.PI;
     if(sameNearRail||turn<2.95)return {points:[[hit.x,hit.y],rp,r2.to]};
    }
   }
  }
 }
 for(let leg=0;leg<2&&left>.01;leg++){
  const {e,q,j}=nextStop(result,hit.id,k,start),rest=result.end.find(b=>b.id===hit.id),endPt=e?q:rest?.active?[rest.x,rest.y]:null;
  const potted=e&&(e.type==='pot'||e.type==='scratch'),run=capAtPocket(straightRun(result,hit.id,start,t0,e?e.t:Infinity,potted?null:endPt,left),start,directPot(result,hit.id,t0,e)?e:null,q),d=Math.hypot(run.to[0]-start[0],run.to[1]-start[1]);
  if(d<1e-6)break;const u=[(run.to[0]-start[0])/d,(run.to[1]-start[1])/d];
  if(leg===1&&prevDir){const turn=Math.acos(Math.max(-1,Math.min(1,u[0]*prevDir[0]+u[1]*prevDir[1])))*180/Math.PI,onCushion=Math.hypot(start[0]-hit.x,start[1]-hit.y)<=.5*R+.5;if(!(onCushion||turn<3))break;}
  pts.push(run.to);left-=d;prevDir=u;
  if(!run.whole||!e||e.type!=='rail'||e.jaw)break;start=q;t0=e.t;k=j+1;
 }
 return {points:pts};
}
// The cue ball's line after the impact: the longest straight run of its real path (a white curving with
// follow or draw is followed, not cut across), at most len, ending at its next ball, cushion or pocket.
// Without a fresh simulation: the 90-degree tangent, stopped at the cushion.
export function cueDeflectionLine(result,end,hit,angleDeg,len){
 if(fresh(result,angleDeg)){const ev=result.events,c=firstCueContact(result);if(!c||!c.balls.includes(hit.id)||!c.pos)return null;
  const start=realCentre(ev,c,0),k0=ev.indexOf(c)+1,rest=result.end.find(b=>b.id===0);
  // A white struck off the cushion it rests against meets that cushion again at once: the line shows that
  // short way into the cushion and then the way it really comes off (one straight stub would cut across both).
  const [r0,j0]=nextEvent(result,0,k0),near=r0&&r0.type==='rail'&&Math.hypot(r0.bx-start[0],r0.by-start[1])<=R&&Math.hypot(r0.bx-start[0],r0.by-start[1])>.05;
  // Only when it really goes straight into that cushion (a white curling in with spin is followed as usual).
  const T=result.tracks?.[0],straightIn=near&&!!T&&(()=>{const vx=r0.bx-start[0],vy=r0.by-start[1],L2=vx*vx+vy*vy||1e-12;for(let k=0;k+2<T.length;k+=3){if(T[k]<=c.t||T[k]>=r0.t)continue;const t=Math.max(0,Math.min(1,((T[k+1]-start[0])*vx+(T[k+2]-start[1])*vy)/L2));if(Math.hypot(T[k+1]-start[0]-vx*t,T[k+2]-start[1]-vy*t)>.4)return false;}return true;})(),bounce=straightIn?[r0.bx,r0.by]:null;
  if(bounce){const u=Math.hypot(bounce[0]-start[0],bounce[1]-start[1]);if(u>=len)return [[start[0],start[1]],[start[0]+(bounce[0]-start[0])*len/u,start[1]+(bounce[1]-start[1])*len/u]];} // the line ends on its way into the cushion
  const from=bounce||start,used=bounce?Math.hypot(from[0]-start[0],from[1]-start[1]):0,{e,q}=nextStop(result,0,bounce?j0+1:k0,from),endPt=e?q:rest?.active?[rest.x,rest.y]:null;
  const potted=e&&(e.type==='pot'||e.type==='scratch'),run=capAtPocket(straightRun(result,0,from,bounce?r0.t:c.t,e?e.t:Infinity,potted?null:endPt,len-used),from,directPot(result,0,bounce?r0.t:c.t,e)?e:null,q);
  if(Math.hypot(run.to[0]-from[0],run.to[1]-from[1])<=.05)return bounce?[[start[0],start[1]],from]:null;
  const out=bounce?[[start[0],start[1]],from,run.to]:[[start[0],start[1]],run.to];
  // A white that bends away (screw back or follow on a cut) is followed round its real curve for the rest of the
  // line's length, so the line shows it coming back instead of pointing on along the cut (user, 5 Dec 2026).
  const used2=used+Math.hypot(run.to[0]-from[0],run.to[1]-from[1]);
  if(!run.whole&&used2<len-.5){const [n1]=nextEvent(result,0,bounce?j0+1:k0),t1=n1?n1.t:Infinity,bend=curveOn(result,0,run.to,bounce?r0.t:c.t,t1,len-used2,n1&&n1===e&&!potted?endPt:null);if(bend.length)out.push(...bend);} // never round a cushion
  return out;}
 const a=angleDeg*Math.PI/180,n=unit(hit.x-end.x,hit.y-end.y);if(!n)return null;const dot=Math.cos(a)*n[0]+Math.sin(a)*n[1],u=unit(Math.cos(a)-dot*n[0],Math.sin(a)-dot*n[1]);
 if(!u)return null;const s=toCushion([end.x,end.y],u,len);
 return s>.05?[[end.x,end.y],[end.x+u[0]*s,end.y+u[1]*s]]:null;
}
// The bank guide as straight lines: where the ball is struck, where it meets each cushion, where it ends.
export function straightBankPath(result,id){
 const path=liveObjectPath(result,id);if(path.length<2)return path;const ev=result.events,c=ev.find(e=>e.type==='contact'&&e.balls.includes(0)&&e.balls.includes(id));if(!c)return path;
 const rails=ev.filter(e=>e.type==='rail'&&!e.jaw&&e.ball===id&&e.t>c.t),hit=ev.find(e=>e.type==='contact'&&e.t>c.t+.02&&e.balls.includes(id)),pot=ev.find(e=>e.type==='pot'&&e.ball===id),potIn3=!!pot&&rails.filter(r=>r.t<pot.t).length<=3&&(!hit||hit.t>pot.t),end=potIn3?pot.t:Math.min(rails[1]?.t??Infinity,hit?.t??Infinity,pot?.t??Infinity);
 const pts=[path[0]],last=path.at(-1);for(const r of rails){if(r.t>end+1e-6)break;const q=[r.x+r.nx*R,r.y+r.ny*R];if(Math.hypot(q[0]-last[0],q[1]-last[1])>.5&&Math.hypot(q[0]-pts.at(-1)[0],q[1]-pts.at(-1)[1])>.5)pts.push(q);}if(pot&&pot.t<=end+1e-6&&pts.length){const a=pts.at(-1),vx=pot.bx-a[0],vy=pot.by-a[1],L=Math.hypot(vx,vy),h=holeCentreOf(pot.pocket);
  // Potted: the last leg runs straight from the last cushion point in the direction the ball drops, on into the
  // middle of the hole (no hook where the ball turns into the jaws).
  if(L>1e-6&&h){const t=Math.max(L,((h[0]-a[0])*vx+(h[1]-a[1])*vy)/L);pts.push([a[0]+vx/L*t,a[1]+vy/L*t]);return pts;}}
 // Ending at its second cushion: the line ends on that cushion point (not with a hook of the way back off it).
 if(rails[1]&&rails[1].t<=end+1e-6&&!(pot&&pot.t<=end+1e-6))return pts;
 pts.push(last);return pts;
}
function holeCentreOf(i){const pk=pockets[i];if(!pk)return null;if(pk[0]===W/2)return [pk[0],pk[1]===0?-sideHole().depth:H+sideHole().depth];const o=cornerHole().offset;return [pk[0]===0?-o:W+o,pk[1]===0?-o:H+o];}
