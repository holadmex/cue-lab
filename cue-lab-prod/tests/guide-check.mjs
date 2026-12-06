// Shared reference and checks for the aim guide: the physics recorded at every sub-step (simulate fine:true)
// is the independent reference; checkShot judges one shot. Used by tests/guide-fuzz.test.mjs and qa/rail-sweep.mjs.
import {simulate,setTableProfile,R,W,H,pockets,cornerHole,sideHole} from '../dist/physics.mjs';
import {aimHitAt,objectGuideLine,cueDeflectionLine} from '../dist/guide.mjs';
export const SNOOKER_LENGTH=356.9,LINES=[14,32.5,65],CUES=['oak','carbon','diamond'];
export const sim=(c,fine)=>{setTableProfile(c.game);const r=simulate({cue:{...c.cue},objects:structuredClone(c.objects),angle:c.angle,power:c.power,top:c.top,side:c.side,game:c.game,fine,track:!fine});r.aim=c.angle;return r;};
export const describe=c=>JSON.stringify({game:c.game,cue:c.cue,objects:c.objects,angle:c.angle,power:c.power,top:c.top,side:c.side}); // full precision: an exact replay
export const len=p=>{let s=0;for(let i=1;i<p.length;i++)s+=Math.hypot(p[i][0]-p[i-1][0],p[i][1]-p[i-1][1]);return s;};
export const deg=(a,b)=>Math.acos(Math.max(-1,Math.min(1,(a[0]*b[0]+a[1]*b[1])/(Math.hypot(...a)*Math.hypot(...b)||1))))*180/Math.PI;

// ---- Independent reference: the fine recording (every physics sub-step) ----
export const onFelt=q=>(q[0]>=R-.6&&q[0]<=W-R+.6&&q[1]>=R-.6&&q[1]<=H-R+.6)||pockets.some(([px,py],j)=>Math.hypot(q[0]-px,q[1]-py)<=(j===1||j===4?sideHole().draw:cornerHole().draw)+R);
// The ball's track after time t0 as [x,y,t,active] and the largest gap between samples (the reference's resolution).
export function track(fr,id,t0){const i=fr.frames[0].balls.findIndex(b=>b.id===id),out=[];let res=.05;for(const f of fr.frames){if(f.t<t0)continue;const b=f.balls[i];if(out.length){const p=out.at(-1);if(p[3])res=Math.max(res,Math.hypot(b.x-p[0],b.y-p[1]));}out.push([b.x,b.y,f.t,b.active]);if(!b.active)break;}
 // Event times only (positions come from the frames): this ball's contacts and cushion hits after t0.
 const events=fr.events.filter(e=>e.t>t0+1e-9&&((e.type==='rail'&&e.ball===id)||(e.type==='contact'&&e.balls.includes(id))));
 const posAt=t=>{for(let k=1;k<out.length;k++)if(out[k][2]>=t){const a=out[k-1],b=out[k],q=(t-a[2])/((b[2]-a[2])||1);return [a[0]+(b[0]-a[0])*q,a[1]+(b[1]-a[1])*q];}return null;};
 return {pts:out,res,events,posAt};}
// Beyond the cushion line only where the real ball itself goes (into a pocket's jaws), within the tolerance.
export const onRealPath=(q,tr,tol)=>tr.pts.some((p,k)=>k&&tr.pts[k-1][3]&&segDist(q,tr.pts[k-1],p)<=tol);
export const segDist=(p,a,b)=>{const vx=b[0]-a[0],vy=b[1]-a[1],L2=vx*vx+vy*vy||1e-12,t=Math.max(0,Math.min(1,((p[0]-a[0])*vx+(p[1]-a[1])*vy)/L2));return Math.hypot(p[0]-a[0]-vx*t,p[1]-a[1]-vy*t);};
// Check a drawn polyline against the real track: each leg is followed by the real ball (it stays within tol
// of the leg until it reaches the leg's end), and a line that stops short of maxLen stops where the ball
// really turns (>3 deg), turns back, drops or stops.
export function followTrack(line,tr,maxLen,tol,why){
 let k=0;for(let leg=1;leg<line.length;leg++){const A=line[leg-1],B=line[leg],LB=Math.hypot(B[0]-A[0],B[1]-A[1]);if(LB<.05)continue;
  let reached=false;for(;k<tr.pts.length;k++){const p=tr.pts[k];if(!p[3])break;
   // Reached the end: this sample, or the stretch from the previous sample to this one, passes within tol of it.
   const q=k?tr.pts[k-1]:p;if(Math.hypot(p[0]-B[0],p[1]-B[1])<=tol||segDist(B,q,p)<=tol){reached=true;break;}
   // Points still behind the line's start belong to the start check (where the line begins), not to this leg.
   if(leg===1&&((p[0]-A[0])*(B[0]-A[0])+(p[1]-A[1])*(B[1]-A[1]))<0&&Math.hypot(p[0]-A[0],p[1]-A[1])<=1)continue;
   const d=segDist(p,A,B);if(d>tol)return why(`leg ${leg} leaves the real path by ${d.toFixed(2)} (tol ${tol.toFixed(2)})`);}
  if(!reached){const last=tr.pts[Math.min(k,tr.pts.length-1)];if(!last||Math.hypot(last[0]-B[0],last[1]-B[1])>tol)return why(`leg ${leg} ends ${last?Math.hypot(last[0]-B[0],last[1]-B[1]).toFixed(2):'?'} from where the ball gets`);}}
 const total=len(line);if(total>=maxLen-.05||line.length<2)return;
 // Stopped short: right after the end the ball must turn, reverse, drop or stop.
 const A=line.at(-2),B=line.at(-1);let u=[B[0]-A[0],B[1]-A[1]],ul=Math.hypot(...u)||1;
 // A line with no length has no direction of its own: judge it by the way the ball really goes from there.
 if(Math.hypot(B[0]-A[0],B[1]-A[1])<.05){const go=tr.pts.find(p=>p[3]&&Math.hypot(p[0]-B[0],p[1]-B[1])>=Math.max(1.5,2*tr.res));if(!go)return;u=[go[0]-B[0],go[1]-B[1]];ul=Math.hypot(...u);}
 // A real contact or cushion hit of this ball right at the end: a legitimate stop.
 if(tr.events?.some(e=>{const q=tr.posAt(e.t);return q&&Math.hypot(q[0]-B[0],q[1]-B[1])<=tol;}))return;
 let far=null,drift=0;for(let m=k;m<tr.pts.length;m++){const p=tr.pts[m];if(!p[3])return;const d=Math.hypot(p[0]-B[0],p[1]-B[1]);const along=((p[0]-A[0])*u[0]+(p[1]-A[1])*u[1])/ul;if(along>ul&&along<ul+8)drift=Math.max(drift,Math.abs(((p[0]-A[0])*u[1]-(p[1]-A[1])*u[0])/ul));if(!far&&d>=Math.max(1.5,2*tr.res))far=p;if(along>=ul+8)break;}
 if(!far)return; // it stops near here
 // Legitimate: a turn of more than 3 degrees, or a curve that drifts off the line's extension by 0.2 within 8 units.
 // Or a slow curve: a straight line from A to where the real ball is at the cue length would sag more than 0.4.
 let sag=0;{const pts=tr.pts.filter(p=>p[3]);let run=0,prev=[A[0],A[1]],stop=null,i0=line.length===2?0:Math.max(0,pts.findIndex(p=>Math.hypot(p[0]-A[0],p[1]-A[1])<=tol)); /* from the contact itself for a one-leg line */const need=maxLen-len(line.slice(0,-1));
  for(let m=i0;m<pts.length;m++){run+=Math.hypot(pts[m][0]-prev[0],pts[m][1]-prev[1]);prev=pts[m];if(run>=need){stop=m;break;}}
  if(stop===null)stop=pts.length-1; // the ball stops rolling before the cue length: judge the line to where it rests
  for(let m=i0;m<stop;m++)sag=Math.max(sag,segDist(pts[m],A,pts[stop]));}
 const ang=deg(u,[far[0]-B[0],far[1]-B[1]]);if(ang<3&&drift<.2&&sag<=.3)why(`stops ${total.toFixed(2)} short of the cue length ${maxLen.toFixed(2)} while the ball runs on straight`);
}
// The white's first contact (time from the physics event, position from the fine frames).
export const at=(fr,t,idx)=>{let k=fr.frames.findIndex(f=>f.t>=t);if(k<=0)k=1;const f=fr.frames[k],g=fr.frames[k-1],q=(t-g.t)/((f.t-g.t)||1),a=g.balls[idx],b=f.balls[idx];return [a.x+(b.x-a.x)*q,a.y+(b.y-a.y)*q];};
export function whiteAtContact(fr){const c=fr.events.find(e=>e.type==='contact'&&e.balls.includes(0));if(!c)return null;const p=at(fr,c.t,0);return [p[0],p[1],c.balls.find(b=>b!==0),c.t];}

export const TOL=.6; // the real ball must stay within 0.6 of a drawn line (samples are sub-steps; motion between them is straight)
export function checkShot(c,line=objectGuideLine,white=cueDeflectionLine,aim=aimHitAt){
 const bad=[];const r=sim(c,false),fr=sim(c,true);const ah=aim(c.cue,c.angle,c.objects,r);const first=r.events.find(e=>e.type==='contact'&&e.balls.includes(0));
 if(ah.hit&&first&&!first.balls.includes(ah.hit.id)){bad.push(`aim shows ball ${ah.hit.id}, white hits ${first.balls.find(b=>b!==0)}`);return {bad,checked:1};}
 if(!ah.hit||!first)return {bad,checked:0};
 const scale=W/SNOOKER_LENGTH;let long=0;const wc=whiteAtContact(fr);
 // The white meeting a cushion in the same instant as the ball: the cushion deflects it off the aim line, so
 // its true contact position is only defined to about a unit (the ghost must stay on the aim line).
 const both=wc&&fr.events.some(e=>e.type==='rail'&&e.ball===0&&Math.abs(e.t-wc[3])<1/240+1e-6),gtol=both?1:.5;
 if(wc&&wc[2]===ah.hit.id&&Math.hypot(wc[0]-ah.x,wc[1]-ah.y)>gtol)bad.push(`ghost ${Math.hypot(wc[0]-ah.x,wc[1]-ah.y).toFixed(2)} from the real contact`);
 const tr=track(fr,ah.hit.id,wc?wc[3]-1e-9:0),tol=TOL;
 // Every stick's length, on the full board and on the medium board (lines 0.65 as long).
 LINES.flatMap((cm,k)=>[[cm,k,1],[cm,k,.65]]).forEach(([cm,k,mb])=>{const L=cm*scale*mb,g=line(r,ah.hit,ah,L,c.angle),p=g.points,why=m=>bad.push(`${CUES[k]}${mb<1?' (medium board)':''}: ${m}`);
  if(p.some(q=>!q.every(Number.isFinite)))return why('NaN');
  if(Math.hypot(p[0][0]-ah.hit.x,p[0][1]-ah.hit.y)>1e-9)return why('does not start at the object ball');
  if(p.length>3)return why(p.length+' points');
  if(len(p)>L+.05)return why(`longer than the cue allows: ${len(p).toFixed(2)} > ${L.toFixed(2)}`);
  for(const q of p)if(!onFelt(q)&&!onRealPath(q,tr,TOL))return why('point off the table '+JSON.stringify(q.map(v=>+v.toFixed(2))));
  if(p.length===3){const b=p[1],turn=deg([b[0]-p[0][0],b[1]-p[0][1]],[p[2][0]-b[0],p[2][1]-b[1]]);
   const sides=[[Math.abs(b[0]-R),p[0][0]-R],[Math.abs(W-R-b[0]),W-R-p[0][0]],[Math.abs(b[1]-R),p[0][1]-R],[Math.abs(H-R-b[1]),H-R-p[0][1]]].sort((u,v)=>u[0]-v[0]);
   const atCushion=sides[0][0],near=sides.filter(s=>s[0]<=.6),gap=near.length?Math.min(...near.map(s=>s[1])):sides[0][1];
   if(atCushion>.6)why(`bends ${atCushion.toFixed(2)} away from the cushion`);if(turn>3&&gap>.5*R+.6)why(`two legs (${turn.toFixed(1)} deg) for a ball ${gap.toFixed(2)} from the cushion`);}
  followTrack(p,tr,L,tol,why);if(len(p)>5)long++;
 });
 // The white's line at the app's lengths (oak/carbon/diamond, full and medium board): from its real contact
 // position along its real path to its next stop. It must be there whenever the white really moves on.
 if(wc){const wt=track(fr,0,wc[3]-1e-9),moves=wt.pts.some(p=>p[3]&&Math.hypot(p[0]-wt.pts[0][0],p[1]-wt.pts[0][1])>=1)&&!(wt.events[0]&&wt.posAt(wt.events[0].t)&&Math.hypot(wt.posAt(wt.events[0].t)[0]-wt.pts[0][0],wt.posAt(wt.events[0].t)[1]-wt.pts[0][1])<1);
  for(const len of [6,11,18].flatMap(v=>[v*scale,v*scale*.65])){const w=white(r,ah,ah.hit,c.angle,len);
   if(!w){if(moves)bad.push(`white line missing (length ${len.toFixed(1)}) though the white moves on`);continue;}
   if(Math.hypot(w[0][0]-wc[0],w[0][1]-wc[1])>(both?1:.6))bad.push(`white line starts ${Math.hypot(w[0][0]-wc[0],w[0][1]-wc[1]).toFixed(2)} from the contact`);
   for(const q of w)if(!onFelt(q)&&!onRealPath(q,wt,TOL))bad.push('white line off the table');followTrack(w,wt,len,TOL,m=>bad.push(`white ${len.toFixed(1)}: `+m));}}
 return {bad,checked:1,long};
}

