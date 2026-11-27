// Paths are sampled from the same shot simulation used for playback.
export function liveObjectPath(result,id){
 if(!result?.frames?.length)return [];
 const contact=result.events.find(e=>e.type==='contact'&&e.balls.includes(0)&&e.balls.includes(id));if(!contact)return [];
 const rails=result.events.filter(e=>e.type==='rail'&&e.ball===id&&e.t>contact.t);
 const collision=result.events.find(e=>e.type==='contact'&&e.t>contact.t+.02&&e.balls.includes(id));
 const pot=result.events.find(e=>e.type==='pot'&&e.ball===id);
 const end=Math.min(rails[1]?.t??Infinity,collision?.t??Infinity,pot?.t??Infinity);
 const points=[];for(const f of result.frames){if(f.t<contact.t-.02||f.t>end+.018)continue;const b=f.balls.find(b=>b.id===id);if(!b)continue;if(!points.length||Math.hypot(b.x-points.at(-1)[0],b.y-points.at(-1)[1])>.35)points.push([b.x,b.y]);}
 return points;
}

// ---- Aim guide geometry, shared by the app and the tests ----
// The app draws exactly what these return, so tests can check the drawn lines against the physics.
import {R,W,H,pockets} from './physics.mjs';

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
export function aimHitAt(cue,angleDeg,objects,result=null){
 const a=angleDeg*Math.PI/180,dx=Math.cos(a),dy=Math.sin(a),along=p=>Math.max(0,(p[0]-cue.x)*dx+(p[1]-cue.y)*dy);let d=1000,hit=null;const onLine=[];
 for(const b of objects){if(b.active===false)continue;const vx=b.x-cue.x,vy=b.y-cue.y,t=vx*dx+vy*dy,cross=vx*dy-vy*dx;if(t>0&&Math.abs(cross)<2*R){const near=t-Math.sqrt(4*R*R-cross*cross);if(near>0){onLine.push([near,b]);if(near<d){d=near;hit=b;}}}}
 const wall=toCushion([cue.x,cue.y],[dx,dy],1000);if(wall<d){d=wall;hit=null;}
 if(result&&result.aim===angleDeg&&Array.isArray(result.events)){
  const first=result.events.find(e=>(e.type==='contact'&&e.balls.includes(0))||((e.type==='rail'||e.type==='scratch')&&e.ball===0));
  if(first?.type==='contact'){const real=onLine.filter(([,b])=>first.balls.includes(b.id)).sort((p,q)=>p[0]-q[0])[0];if(real){const c=realCentre(result.events,first,0);d=c&&offFelt(first.pos[0])?Math.min(real[0],along(c)):real[0];hit=real[1];}}
  else if(first?.type==='rail'){d=along([first.bx,first.by]);hit=null;}
 }
 return {x:cue.x+dx*d,y:cue.y+dy*d,hit};
}
const nextEvent=(result,id,k)=>{for(let j=k;j<result.events.length;j++){const e=result.events[j];if((e.type==='rail'&&e.ball===id)||((e.type==='pot'||e.type==='scratch')&&e.ball===id)||(e.type==='contact'&&e.balls.includes(id)))return [e,j];}return [null,-1];};
// Potted: the physics records the ball deep in the pocket; the line ends at the pocket itself (the point on
// the ball's way in closest to the pocket), never in the wood behind it.
function intoPocket(e,from){const pk=pockets[e.pocket],vx=e.bx-from[0],vy=e.by-from[1],L2=vx*vx+vy*vy;if(!pk||L2<1e-9)return [e.bx,e.by];const t=Math.max(0,Math.min(1,((pk[0]-from[0])*vx+(pk[1]-from[1])*vy)/L2));return [from[0]+vx*t,from[1]+vy*t];}
// The ball's next event that is a real turn: touches before it has moved half a unit (a double touch, a
// ball or cushion it rests against) are passed over; the recorded path takes care of them.
function nextStop(result,id,k,from){for(;;){const [e,j]=nextEvent(result,id,k);if(!e)return {e:null};const pot=e.type==='pot'||e.type==='scratch',q=pot?intoPocket(e,from):e.type==='contact'?realCentre(result.events,e,id):[e.bx,e.by];if(!q)return {e:null};if(pot||Math.hypot(q[0]-from[0],q[1]-from[1])>=.5)return {e,q,j};k=j+1;}}
// The longest straight run of a ball's real path from start (time t0), through its recorded positions up to
// time t1 (its next event, centre endPt): the furthest point such that every recorded point before it stays
// within 0.4 of one straight line, carried on to where the path leaves that line, at most maxLen long.
// Returns {to:[x,y], whole:true when it runs straight all the way to endPt}.
function straightRun(result,id,start,t0,t1,endPt,maxLen){
 const i=result.frames[0].balls.findIndex(b=>b.id===id);if(i<0)return {to:start,whole:false};const P=[start];let arc=0;
 // The ball's positions at every physics step (tracks) when the simulation recorded them, else the frames.
 // Thinned to one point every 0.3 (well inside the 0.4 straightness test) so a slow ball stays cheap.
 const add=(t,x,y)=>{if(t<=t0)return true;if(t>=t1)return false;const p=P.at(-1),dl=Math.hypot(x-p[0],y-p[1]);if(dl<.3)return true;P.push([x,y]);arc+=dl;return arc<=maxLen+8;};
 const T=result.tracks?.[i];if(T){for(let k=0;k+2<T.length;k+=3)if(!add(T[k],T[k+1],T[k+2]))break;}
 else for(const f of result.frames){const b=f.balls[i];if(!b.active&&f.t>t0)break;if(!add(f.t,b.x,b.y))break;}
 if(endPt&&arc<=maxLen+8)P.push(endPt);
 const off=(p,a,b)=>{const vx=b[0]-a[0],vy=b[1]-a[1],L2=vx*vx+vy*vy||1e-12,t=Math.max(0,Math.min(1,((p[0]-a[0])*vx+(p[1]-a[1])*vy)/L2));return Math.hypot(p[0]-a[0]-vx*t,p[1]-a[1]-vy*t);};
 let best=0;for(let m=1;m<P.length;m++){if(Math.hypot(P[m][0]-start[0],P[m][1]-start[1])<1e-9)continue;let ok=true;for(let n=1;n<m;n++)if(off(P[n],start,P[m])>.4){ok=false;break;}if(ok)best=m;}
 if(!best)return {to:start,whole:false};
 const b=P[best],db=Math.hypot(b[0]-start[0],b[1]-start[1]),u=[(b[0]-start[0])/db,(b[1]-start[1])/db];
 if(db>=maxLen)return {to:[start[0]+u[0]*maxLen,start[1]+u[1]*maxLen],whole:false};
 if(best===P.length-1)return {to:b,whole:!!endPt};
 // Carry the line on along the stretch to the next recorded point while that stays within 0.4 of it.
 // Not towards the event point: the physics moves a ball back out of a cushion there, so the step to it isn't straight motion.
 if(endPt&&best+1===P.length-1)return {to:b,whole:false};
 const dev=p=>(p[0]-start[0])*u[1]-(p[1]-start[1])*u[0],n=P[best+1],d0=dev(b),d1=dev(n);let t=1;if(Math.abs(d1)>.4)t=Math.abs(d1-d0)>1e-12?Math.max(0,Math.min(1,((d1>0?.4:-.4)-d0)/(d1-d0))):0;
 const q=[b[0]+(n[0]-b[0])*t,b[1]+(n[1]-b[1])*t],reach=Math.min(maxLen,(q[0]-start[0])*u[0]+(q[1]-start[1])*u[1]);
 return {to:reach>db?[start[0]+u[0]*reach,start[1]+u[1]*reach]:b,whole:false};
}
// A straight run that ends in a pocket (run on its real recorded path only: the pocket point is not a
// position of the ball) stops at the pocket, not at the last position recorded inside it.
function capAtPocket(run,start,e,q){if(!e||(e.type!=='pot'&&e.type!=='scratch'))return run;const d=Math.hypot(run.to[0]-start[0],run.to[1]-start[1]),dq=Math.hypot(q[0]-start[0],q[1]-start[1]);return d>dq&&d>1e-9?{to:[start[0]+(run.to[0]-start[0])/d*dq,start[1]+(run.to[1]-start[1])/d*dq],whole:run.whole}:run;}
// The object-ball line as drawn: straight legs along the ball's real path. The first runs from the ball as
// far as it goes straight: to where it meets a cushion, a ball or a pocket, or stops, or until its path bends.
// A second leg only for a ball on the cushion (any bounce) or a brush that turns it by under 3 degrees.
// At most L long. Without a fresh simulation for this aim: plain geometry (ghost ball to object ball),
// stopped at the cushion. Returns {points:[[x,y],...]}.
export function objectGuideLine(result,hit,end,L,angleDeg=result?.aim){
 const limit=isFinite(L)?L:60,geo=unit(hit.x-end.x,hit.y-end.y)||[1,0],s0=toCushion([hit.x,hit.y],geo,limit),plain={points:[[hit.x,hit.y],[hit.x+geo[0]*s0,hit.y+geo[1]*s0]]};
 if(!fresh(result,angleDeg))return plain;
 const ev=result.events,c=firstCueContact(result);if(!c||!c.balls.includes(hit.id)||!c.pos)return plain;
 const pts=[[hit.x,hit.y]];let start=pts[0],t0=c.t,k=ev.indexOf(c)+1,left=limit,prevDir=null;
 for(let leg=0;leg<2&&left>.01;leg++){
  const {e,q,j}=nextStop(result,hit.id,k,start),rest=result.end.find(b=>b.id===hit.id),endPt=e?q:rest?.active?[rest.x,rest.y]:null;
  const potted=e&&(e.type==='pot'||e.type==='scratch'),run=capAtPocket(straightRun(result,hit.id,start,t0,e?e.t:Infinity,potted?null:endPt,left),start,e,q),d=Math.hypot(run.to[0]-start[0],run.to[1]-start[1]);
  if(d<1e-6)break;const u=[(run.to[0]-start[0])/d,(run.to[1]-start[1])/d];
  if(leg===1&&prevDir){const turn=Math.acos(Math.max(-1,Math.min(1,u[0]*prevDir[0]+u[1]*prevDir[1])))*180/Math.PI,onCushion=Math.hypot(start[0]-hit.x,start[1]-hit.y)<.5*R+.5;if(!(onCushion||turn<3))break;}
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
  const start=realCentre(ev,c,0),{e,q}=nextStop(result,0,ev.indexOf(c)+1,start),rest=result.end.find(b=>b.id===0),endPt=e?q:rest?.active?[rest.x,rest.y]:null;
  const potted=e&&(e.type==='pot'||e.type==='scratch'),run=capAtPocket(straightRun(result,0,start,c.t,e?e.t:Infinity,potted?null:endPt,len),start,e,q);return Math.hypot(run.to[0]-start[0],run.to[1]-start[1])>.05?[[start[0],start[1]],run.to]:null;}
 const a=angleDeg*Math.PI/180,n=unit(hit.x-end.x,hit.y-end.y);if(!n)return null;const dot=Math.cos(a)*n[0]+Math.sin(a)*n[1],u=unit(Math.cos(a)-dot*n[0],Math.sin(a)-dot*n[1]);
 if(!u)return null;const s=toCushion([end.x,end.y],u,len);
 return s>.05?[[end.x,end.y],[end.x+u[0]*s,end.y+u[1]*s]]:null;
}
// The bank guide as straight lines: where the ball is struck, where it meets each cushion, where it ends.
export function straightBankPath(result,id){
 const path=liveObjectPath(result,id);if(path.length<2)return path;const ev=result.events,c=ev.find(e=>e.type==='contact'&&e.balls.includes(0)&&e.balls.includes(id));if(!c)return path;
 const rails=ev.filter(e=>e.type==='rail'&&e.ball===id&&e.t>c.t),hit=ev.find(e=>e.type==='contact'&&e.t>c.t+.02&&e.balls.includes(id)),pot=ev.find(e=>e.type==='pot'&&e.ball===id),end=Math.min(rails[1]?.t??Infinity,hit?.t??Infinity,pot?.t??Infinity);
 const pts=[path[0]],last=path.at(-1);for(const r of rails){if(r.t>end+1e-6)break;const q=[r.x+r.nx*R,r.y+r.ny*R];if(Math.hypot(q[0]-last[0],q[1]-last[1])>.5&&Math.hypot(q[0]-pts.at(-1)[0],q[1]-pts.at(-1)[1])>.5)pts.push(q);}pts.push(last);return pts;
}
