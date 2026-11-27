// Property tests for the aim guide, checked against an INDEPENDENT reference: the physics recorded at
// every sub-step (simulate({fine:true})), not the event data the guide itself reads.
// Random tables in all four games, including balls frozen to cushions, touching clusters, pocket shots
// and full power. A sabotage run proves the checks fail on a broken guide.
import test from 'node:test';
import assert from 'node:assert/strict';
import {simulate,setTableProfile,R,W,H,pockets,cornerHole,sideHole} from '../dist/physics.mjs';
import {aimHitAt,objectGuideLine,cueDeflectionLine,straightBankPath} from '../dist/guide.mjs';
import {makeRack} from '../dist/games.mjs';

const SNOOKER_LENGTH=356.9,LINES=[10,32.5,65],CUES=['oak','carbon','diamond'];
const N=+process.env.GUIDE_CASES||700;
function rng(seed){return()=>{seed=(seed*1664525+1013904223)>>>0;return seed/2**32;};}
function table(game,rnd){
 setTableProfile(game);const balls=[];const free=(x,y)=>x>=R&&x<=W-R&&y>=R&&y<=H-R&&balls.every(b=>Math.hypot(b.x-x,b.y-y)>=2*R);
 const place=(id,near)=>{for(let k=0;k<500;k++){let x,y;const m=rnd();
  if(near&&m<.4){const a=rnd()*Math.PI*2,d=2*R+(rnd()<.4?rnd()*.02:rnd()*R*.6);x=near.x+Math.cos(a)*d;y=near.y+Math.sin(a)*d;}        // touching / close cluster
  else if(m<.65){const side=Math.floor(rnd()*4),off=R+(rnd()<.35?rnd()*.03:rnd()*R*1.5);x=side===0?off:side===1?W-off:R+rnd()*(W-2*R);y=side===2?off:side===3?H-off:R+rnd()*(H-2*R);} // frozen / near cushion
  else{x=R+rnd()*(W-2*R);y=R+rnd()*(H-2*R);}
  if(free(x,y)){const b={id,x,y,active:true};balls.push(b);return b;}}return null;};
 const kind=rnd();
 if(kind<.05){const r=makeRack(game,rnd);return {cue:{...r.cue,id:0,active:true},objects:r.objects};} // a full rack
 let cue;if(kind<.13){const top=rnd()<.5;cue={id:0,x:W/2+(rnd()-.5)*3,y:top?R-rnd()*.6:H-R+rnd()*.6,active:true};balls.push(cue);} // white resting in a side-pocket mouth
 else cue=place(0);const ids=game==='snooker'?[1,2,3,16,17,18,19]:[1,2,3,8,9,10,11],objects=[];const n=1+Math.floor(rnd()*6);
 for(let i=0;i<n;i++){const b=place(ids[i],objects.length&&rnd()<.5?objects[Math.floor(rnd()*objects.length)]:null);if(b)objects.push(b);}
 if(rnd()<.2)objects.push({id:game==='snooker'?20:12,x:0,y:0,active:false}); // a potted ball still in the list
 return {cue:{...cue,id:0},objects};
}
// Aim: a pot into a random pocket, a random cut on a ball, or anywhere.
function aimAngle(t,rnd){const live=t.objects.filter(b=>b.active!==false),o=live[Math.floor(rnd()*live.length)];const m=rnd();if(m<.1||!o)return rnd()*360;
 let dir;if(m<.45){const p=pockets[Math.floor(rnd()*6)];dir=Math.atan2(p[1]-o.y,p[0]-o.x);}else dir=Math.atan2(o.y-t.cue.y,o.x-t.cue.x)+(rnd()*2-1)*Math.PI*.42;
 const gx=o.x-Math.cos(dir)*2*R,gy=o.y-Math.sin(dir)*2*R;return Math.atan2(gy-t.cue.y,gx-t.cue.x)*180/Math.PI;}
const games=['eight','uk','nine','snooker'];
function makeCases(seed,n){const rnd=rng(seed),out=[];for(let i=0;i<n;i++){const game=games[i%4],t=table(game,rnd);if(!t.objects.length)continue;
 out.push({game,...t,angle:aimAngle(t,rnd),power:rnd()<.1?.5+rnd()*2.5:3+rnd()*97,top:rnd()<.5?(rnd()*2-1)*2:0,side:rnd()<.3?(rnd()*2-1)*2:0});}return out;}
const cases=makeCases(+(process.env.GUIDE_SEED||20261127),N);
// As the app runs it (track:true); the reference run (fine:true) records every sub-step in its frames instead.
const sim=(c,fine)=>{setTableProfile(c.game);const r=simulate({cue:{...c.cue},objects:structuredClone(c.objects),angle:c.angle,power:c.power,top:c.top,side:c.side,game:c.game,fine,track:!fine});r.aim=c.angle;return r;};
const describe=c=>JSON.stringify({game:c.game,cue:c.cue,objects:c.objects,angle:c.angle,power:c.power,top:c.top,side:c.side}); // full precision: an exact replay
const len=p=>{let s=0;for(let i=1;i<p.length;i++)s+=Math.hypot(p[i][0]-p[i-1][0],p[i][1]-p[i-1][1]);return s;};
const deg=(a,b)=>Math.acos(Math.max(-1,Math.min(1,(a[0]*b[0]+a[1]*b[1])/(Math.hypot(...a)*Math.hypot(...b)||1))))*180/Math.PI;

// ---- Independent reference: the fine recording (every physics sub-step) ----
const onFelt=q=>(q[0]>=R-.6&&q[0]<=W-R+.6&&q[1]>=R-.6&&q[1]<=H-R+.6)||pockets.some(([px,py],j)=>Math.hypot(q[0]-px,q[1]-py)<=(j===1||j===4?sideHole().draw:cornerHole().draw)+R);
// The ball's track after time t0 as [x,y,t,active] and the largest gap between samples (the reference's resolution).
function track(fr,id,t0){const i=fr.frames[0].balls.findIndex(b=>b.id===id),out=[];let res=.05;for(const f of fr.frames){if(f.t<t0)continue;const b=f.balls[i];if(out.length){const p=out.at(-1);if(p[3])res=Math.max(res,Math.hypot(b.x-p[0],b.y-p[1]));}out.push([b.x,b.y,f.t,b.active]);if(!b.active)break;}
 // Event times only (positions come from the frames): this ball's contacts and cushion hits after t0.
 const events=fr.events.filter(e=>e.t>t0+1e-9&&((e.type==='rail'&&e.ball===id)||(e.type==='contact'&&e.balls.includes(id))));
 const posAt=t=>{for(let k=1;k<out.length;k++)if(out[k][2]>=t){const a=out[k-1],b=out[k],q=(t-a[2])/((b[2]-a[2])||1);return [a[0]+(b[0]-a[0])*q,a[1]+(b[1]-a[1])*q];}return null;};
 return {pts:out,res,events,posAt};}
const segDist=(p,a,b)=>{const vx=b[0]-a[0],vy=b[1]-a[1],L2=vx*vx+vy*vy||1e-12,t=Math.max(0,Math.min(1,((p[0]-a[0])*vx+(p[1]-a[1])*vy)/L2));return Math.hypot(p[0]-a[0]-vx*t,p[1]-a[1]-vy*t);};
// Check a drawn polyline against the real track: each leg is followed by the real ball (it stays within tol
// of the leg until it reaches the leg's end), and a line that stops short of maxLen stops where the ball
// really turns (>3 deg), turns back, drops or stops.
function followTrack(line,tr,maxLen,tol,why){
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
const at=(fr,t,idx)=>{let k=fr.frames.findIndex(f=>f.t>=t);if(k<=0)k=1;const f=fr.frames[k],g=fr.frames[k-1],q=(t-g.t)/((f.t-g.t)||1),a=g.balls[idx],b=f.balls[idx];return [a.x+(b.x-a.x)*q,a.y+(b.y-a.y)*q];};
function whiteAtContact(fr){const c=fr.events.find(e=>e.type==='contact'&&e.balls.includes(0));if(!c)return null;const p=at(fr,c.t,0);return [p[0],p[1],c.balls.find(b=>b!==0),c.t];}

const TOL=.6; // the real ball must stay within 0.6 of a drawn line (samples are sub-steps; motion between them is straight)
function checkShot(c,line=objectGuideLine,white=cueDeflectionLine,aim=aimHitAt){
 const bad=[];const r=sim(c,false),fr=sim(c,true);const ah=aim(c.cue,c.angle,c.objects,r);const first=r.events.find(e=>e.type==='contact'&&e.balls.includes(0));
 if(ah.hit&&first&&!first.balls.includes(ah.hit.id)){bad.push(`aim shows ball ${ah.hit.id}, white hits ${first.balls.find(b=>b!==0)}`);return {bad,checked:1};}
 if(!ah.hit||!first)return {bad,checked:0};
 const scale=W/SNOOKER_LENGTH;let long=0;const wc=whiteAtContact(fr);
 // The white meeting a cushion in the same instant as the ball: the cushion deflects it off the aim line, so
 // its true contact position is only defined to about a unit (the ghost must stay on the aim line).
 const both=wc&&fr.events.some(e=>e.type==='rail'&&e.ball===0&&Math.abs(e.t-wc[3])<1/240+1e-6),gtol=both?1:.5;
 if(wc&&wc[2]===ah.hit.id&&Math.hypot(wc[0]-ah.x,wc[1]-ah.y)>gtol)bad.push(`ghost ${Math.hypot(wc[0]-ah.x,wc[1]-ah.y).toFixed(2)} from the real contact`);
 const tr=track(fr,ah.hit.id,wc?wc[3]-1e-9:0),tol=TOL;
 LINES.forEach((cm,k)=>{const L=cm*scale,g=line(r,ah.hit,ah,L,c.angle),p=g.points,why=m=>bad.push(`${CUES[k]}: ${m}`);
  if(p.some(q=>!q.every(Number.isFinite)))return why('NaN');
  if(Math.hypot(p[0][0]-ah.hit.x,p[0][1]-ah.hit.y)>1e-9)return why('does not start at the object ball');
  if(p.length>3)return why(p.length+' points');
  if(len(p)>L+.05)return why(`longer than the cue allows: ${len(p).toFixed(2)} > ${L.toFixed(2)}`);
  for(const q of p)if(!onFelt(q))return why('point off the table '+JSON.stringify(q.map(v=>+v.toFixed(2))));
  if(p.length===3){const b=p[1],turn=deg([b[0]-p[0][0],b[1]-p[0][1]],[p[2][0]-b[0],p[2][1]-b[1]]),gap=Math.hypot(b[0]-p[0][0],b[1]-p[0][1]),atCushion=Math.min(Math.abs(b[0]-R),Math.abs(W-R-b[0]),Math.abs(b[1]-R),Math.abs(H-R-b[1]));
   if(atCushion>.6)why(`bends ${atCushion.toFixed(2)} away from the cushion`);if(turn>3&&gap>.5*R+.6)why(`two legs (${turn.toFixed(1)} deg) for a ball ${gap.toFixed(2)} from the cushion`);}
  followTrack(p,tr,L,tol,why);if(len(p)>5)long++;
 });
 // The white's line at the app's lengths (oak/carbon/diamond, full and medium board): from its real contact
 // position along its real path to its next stop. It must be there whenever the white really moves on.
 if(wc){const wt=track(fr,0,wc[3]-1e-9),moves=wt.pts.some(p=>p[3]&&Math.hypot(p[0]-wt.pts[0][0],p[1]-wt.pts[0][1])>=1)&&!(wt.events[0]&&wt.posAt(wt.events[0].t)&&Math.hypot(wt.posAt(wt.events[0].t)[0]-wt.pts[0][0],wt.posAt(wt.events[0].t)[1]-wt.pts[0][1])<1);
  for(const len of [6,11,18].map(v=>v*scale).concat([18*scale*.65])){const w=white(r,ah,ah.hit,c.angle,len);
   if(!w){if(moves)bad.push(`white line missing (length ${len.toFixed(1)}) though the white moves on`);continue;}
   if(Math.hypot(w[0][0]-wc[0],w[0][1]-wc[1])>(both?1:.6))bad.push(`white line starts ${Math.hypot(w[0][0]-wc[0],w[0][1]-wc[1]).toFixed(2)} from the contact`);
   for(const q of w)if(!onFelt(q))bad.push('white line off the table');followTrack(w,wt,len,TOL,m=>bad.push(`white ${len.toFixed(1)}: `+m));}}
 return {bad,checked:1,long};
}

test('aim line, ghost ball, object line and white line agree with the physics',()=>{
 const bad=[];let checked=0,long=0;
 for(const c of cases){const r=checkShot(c);checked+=r.checked;long+=r.long||0;for(const m of r.bad)bad.push([m,describe(c)]);}
 if(process.env.GUIDE_REPORT){const kinds={};for(const [m] of bad){const k=m.replace(/^(oak|carbon|diamond): /,'').replace(/[-\d.]+/g,'#').slice(0,40);kinds[k]=(kinds[k]||0)+1;}console.log(kinds);const seen=new Set();for(const [m,d] of bad){const k=m.replace(/^(oak|carbon|diamond): /,'').replace(/[-\d.]+/g,'#').slice(0,40);if(seen.has(k))continue;seen.add(k);console.log('EX',m,'\n',d);}}
 assert.ok(checked>N*.55,'too few shots hit a ball: '+checked);assert.ok(long>checked*.5,'too few long lines checked: '+long);
 assert.deepEqual(bad.slice(0,4),[],`${bad.length} problems in ${checked} shots`);
});
test('the ball the aim shows is the ball the white really hits first',()=>{
 const bad=[];for(const c of cases){const r=sim(c,false),ah=aimHitAt(c.cue,c.angle,c.objects,r),first=r.events.find(e=>(e.type==='contact'&&e.balls.includes(0))||(e.type==='rail'&&e.ball===0));
  if(!first)continue;const real=first.type==='contact'?first.balls.find(b=>b!==0):null;if((ah.hit?.id??null)!==real)bad.push([`shows ${ah.hit?.id??'cushion'}, white meets ${real??'cushion'}`,describe(c)]);
  // Away from cushions, plain geometry alone (no simulation) must name the same ball: the white goes straight.
  const g=aimHitAt(c.cue,c.angle,c.objects),inside=p=>p.x>2*R&&p.x<W-2*R&&p.y>2*R&&p.y<H-2*R;if(g.hit&&inside(c.cue)&&inside(g)&&inside(g.hit)&&real!==g.hit.id)bad.push([`geometry shows ${g.hit.id}, white meets ${real??'cushion'}`,describe(c)]);}
 assert.deepEqual(bad.slice(0,4),[],`${bad.length} of ${cases.length}`);
});
test('a stale simulation (aim moved since) is never used: plain geometry instead',()=>{
 for(const c of cases.slice(0,200)){const r=sim(c,false),ah=aimHitAt(c.cue,c.angle,c.objects,r);if(!ah.hit)continue;
  const g=objectGuideLine(r,ah.hit,ah,20,c.angle+.5),u=[ah.hit.x-ah.x,ah.hit.y-ah.y];assert.equal(g.points.length,2);assert.ok(deg([g.points[1][0]-g.points[0][0],g.points[1][1]-g.points[0][1]],u)<1e-3||len(g.points)<1e-9);for(const q of g.points)assert.ok(onFelt(q),'plain line off the felt '+JSON.stringify(q));
  const stale=aimHitAt(c.cue,c.angle,c.objects,{...r,aim:c.angle+.5});const plain=aimHitAt(c.cue,c.angle,c.objects);assert.deepEqual([stale.x,stale.y,stale.hit?.id],[plain.x,plain.y,plain.hit?.id]);}
});
test('a white resting in a pocket mouth never gets a line behind it',()=>{
 setTableProfile('eight');for(const cue of [{x:114.55,y:-2.97},{x:-1,y:-1},{x:W+.8,y:H+.5}])for(let a=0;a<360;a+=15){const h=aimHitAt({...cue,id:0},a,[]),ahead=(h.x-cue.x)*Math.cos(a*Math.PI/180)+(h.y-cue.y)*Math.sin(a*Math.PI/180);assert.ok(ahead>=-1e-9,`behind at ${a}`);}
});
test('bank line: straight legs that only turn at a cushion or a pocket jaw',()=>{
 const bad=[];let checked=0;
 for(const c of cases){const r=sim(c,false),ah=aimHitAt(c.cue,c.angle,c.objects,r);if(!ah.hit)continue;const p=straightBankPath(r,ah.hit.id);if(p.length<2)continue;checked++;
  const jaws=r.events.filter(e=>e.type==='rail'&&e.ball===ah.hit.id&&e.jaw).map(e=>[e.x+e.nx*R,e.y+e.ny*R]);
  if(p.some(q=>!q.every(Number.isFinite)))bad.push(['NaN',describe(c)]);if(p.length>4)bad.push([p.length+' points',describe(c)]);
  for(let k=1;k<p.length-1;k++){const q=p[k],d=Math.min(q[0]-R,W-R-q[0],q[1]-R,H-R-q[1]);if(Math.abs(d)>.8&&!jaws.some(j=>Math.hypot(j[0]-q[0],j[1]-q[1])<.01))bad.push([`turns ${d.toFixed(2)} away from a cushion`,describe(c)]);}}
 assert.ok(checked>150,'too few: '+checked);assert.deepEqual(bad.slice(0,3),[],`${bad.length} problems in ${checked} paths`);
});
test('sabotage: the checks fail on broken guides (they cannot pass by accident)',()=>{
 const sample=cases.slice(0,160);const fails=line=>sample.reduce((n,c)=>n+checkShot(c,line).bad.length,0);
 assert.ok(fails((r,h)=>({points:[[h.x,h.y],[h.x,h.y]],dir:[1,0]}))>20,'zero-length lines not caught');
 assert.ok(fails((r,h,e)=>{const u=[h.x-e.x,h.y-e.y],d=Math.hypot(...u);return {points:[[h.x,h.y],[h.x+u[0]/d*.45,h.y+u[1]/d*.45]],dir:[u[0]/d,u[1]/d]};})>20,'tiny lines not caught');
 assert.ok(fails((r,h,e,L,a)=>{const g=objectGuideLine(r,h,e,L,a);return {...g,points:g.points.length===2?[g.points[0],[g.points[0][0]+(g.points[1][0]-g.points[0][0])*.7,g.points[0][1]+(g.points[1][1]-g.points[0][1])*.7]]:g.points};})>20,'30% short lines not caught');
 assert.ok(fails((r,h,e,L)=>{const u=[h.x-e.x,h.y-e.y],d=Math.hypot(...u);return {points:[[h.x,h.y],[h.x+u[0]/d*L,h.y+u[1]/d*L]],dir:[u[0]/d,u[1]/d]};})>20,'plain geometry at full length not caught');
 const turn=(p,deg)=>{const a=deg*Math.PI/180,c=Math.cos(a),s=Math.sin(a);return p.map((q,i)=>i?[p[0][0]+(q[0]-p[0][0])*c-(q[1]-p[0][1])*s,p[0][1]+(q[0]-p[0][0])*s+(q[1]-p[0][1])*c]:q);};
 assert.ok(fails((r,h,e,L,a)=>{const g=objectGuideLine(r,h,e,L,a);return {points:turn(g.points,2)};})>20,'object line turned 2 degrees not caught');
 const failsW=white=>sample.reduce((n,c)=>n+checkShot(c,objectGuideLine,white).bad.length,0),failsA=aim=>sample.reduce((n,c)=>n+checkShot(c,objectGuideLine,cueDeflectionLine,aim).bad.length,0);
 assert.ok(failsW(()=>null)>20,'missing white line not caught');
 assert.ok(failsW((r,e,h,a,l)=>{const w=cueDeflectionLine(r,e,h,a,l);return w&&turn(w,5);})>20,'white line turned 5 degrees not caught');
 assert.ok(failsW((r,e,h,a,l)=>{const w=cueDeflectionLine(r,e,h,a,l);return w&&[w[0],[(w[0][0]+w[1][0])/2,(w[0][1]+w[1][1])/2]];})>20,'white line cut in half not caught');
 assert.ok(failsA((cue,a,o,r)=>{const g=aimHitAt(cue,a,o,r),u=[Math.cos(a*Math.PI/180),Math.sin(a*Math.PI/180)];return {...g,x:g.x-u[0]*2,y:g.y-u[1]*2};})>20,'ghost ball 2 short not caught');
});
