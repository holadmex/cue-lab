// Cue Lab table physics. Units: centimetres, seconds.
// Ball radii are deliberately larger than regulation so balls read clearly on a
// phone; pocket openings scale with the ball so playability matches a real table.
export const POOL_R=3.1,SNOOKER_R=3.35;
const REAL_POOL_R=2.8575,REAL_SNOOKER_R=2.625;
export let W=224,H=112,R=POOL_R;
export const pockets=[[0,0],[W/2,0],[W,0],[0,H],[W/2,H],[W,H]];
export const clamp=(v,a,b)=>Math.max(a,Math.min(b,v));
export function aimAtPocket(cue,ball,index){const p=pockets[index],d=Math.hypot(p[0]-ball.x,p[1]-ball.y),nx=(p[0]-ball.x)/d,ny=(p[1]-ball.y)/d;return Math.atan2(ball.y-2*R*ny-cue.y,ball.x-2*R*nx-cue.x)*180/Math.PI;}
// Cushion noses and angled pocket facings, in table centimetres.
export const pocketShape={cornerMouth:7.1,cornerBack:2.4,cornerDepth:4.7,sideHalf:5.8,sideBack:7.0,sideDepth:4.0};
export let pocketScale=1,holeSize={corner:2*R,side:1.8*R};
export const cushions=[];
// Pocket throat outlines (world cm), one per pocket, for drawing.
export const jawOutlines=[];
export function setTableProfile(game='eight'){
 const snooker=game==='snooker';W=snooker?356.9:224;H=snooker?177.8:112;R=snooker?SNOOKER_R:POOL_R;
 // Pocket openings tuned for mobile play. 8-ball and 9-ball: corner 1.5
 // ball diameters, side 1.4, a close fit around the ball (user, 2026-11-26;
 // was 1.7/1.6). Snooker stays 1.6/1.5.
 const base=snooker?{cornerMouth:5.8,cornerBack:2.4,cornerDepth:4,sideHalf:4.8,sideBack:5.4,sideDepth:3.5}:{cornerMouth:7.1,cornerBack:2.4,cornerDepth:4.7,sideHalf:5.8,sideBack:7,sideDepth:4};
 const cornerBalls=snooker?1.6:1.5,sideBalls=snooker?1.5:1.4;
 pocketScale=cornerBalls*2*R/Math.SQRT2/base.cornerMouth;const sideScale=sideBalls*R/base.sideHalf;
 for(const k of ['cornerMouth','cornerBack','cornerDepth'])pocketShape[k]=base[k]*pocketScale;
 for(const k of ['sideHalf','sideBack','sideDepth'])pocketShape[k]=base[k]*sideScale;
 // The cushion is cut back into the pocket: the straight rail
 // ends a little before the hole and the facing angles in, so a ball that meets
 // the rail just short of the pocket is steered in instead of rebounding away.
 // The hole itself stays the size above.
 // Corners (user, 2 Dec 2026: the corner mouth looked wide open; in 8 Ball Pool the hole fills the mouth): the hole sits
 // forward in the mouth (cornerHole offset) and the cushion tips close in on it, mouth 1.43 balls for a 1.5-ball hole.
 pocketShape.cornerMouth-=.1*R;pocketShape.cornerBack-=.1*R;pocketShape.sideHalf+=.2*R;pocketShape.sideBack+=.2*R;
 // Middle pockets are cut like 8 Ball Pool's: the cushion end leans in a little toward the hole (a V that opens to the
 // table), so a ball that clips the cut is steered in (user, 2 Dec 2026).
 pocketShape.sideBack=pocketShape.sideHalf-.25*pocketShape.sideDepth;
 holeSize={corner:cornerBalls*R,side:sideBalls*R};
 pockets.splice(0,pockets.length,[0,0],[W/2,0],[W,0],[0,H],[W/2,H],[W,H]);
 const {cornerMouth:C,cornerBack:B,cornerDepth:D,sideHalf:M,sideBack:T,sideDepth:Q}=pocketShape;
 cushions.length=0;jawOutlines.length=0;
 // Rounded jaws: the cushion nose bends in a short curve into the pocket
 // facing instead of a sharp corner. Physics and drawing share these points.
 const rc=.7*R,rs=.5*R;
 const jaw=(tip,back,depth,r)=>{const len=Math.hypot(back-tip,depth),k=Math.min(.6,r*1.4/len),p0=[tip+r,0],p1=[tip,0],p2=[tip+(back-tip)*k,depth*k],pts=[];
  for(let i=0;i<=5;i++){const t=i/5,a=(1-t)*(1-t),b=2*(1-t)*t,c=t*t;pts.push([a*p0[0]+b*p1[0]+c*p2[0],a*p0[1]+b*p1[1]+c*p2[1]]);}pts.push([back,depth]);return pts;};
 const cornerJaw=jaw(C,B,D,rc),sideJaw=jaw(M,T,Q,rs);
 const add=pts=>{for(let i=0;i+1<pts.length;i++)cushions.push([pts[i][0],pts[i][1],pts[i+1][0],pts[i+1][1]]);};
 // corner pockets: jaw along the long rail and along the short rail
 for(const [px,py] of [[0,0],[W,0],[0,H],[W,H]]){const sx=px===0?1:-1,sy=py===0?1:-1;
  const along=cornerJaw.map(([u,v])=>[px+sx*u,py-sy*v]),down=cornerJaw.map(([u,v])=>[px-sx*v,py+sy*u]);
  add(along);add(down);jawOutlines.push({pocket:pockets.findIndex(p=>p[0]===px&&p[1]===py),points:[...along,...down.slice().reverse()]});}
 // side pockets
 for(const py of [0,H]){const sy=py===0?1:-1;
  const left=sideJaw.map(([u,v])=>[W/2-u,py-sy*v]),right=sideJaw.map(([u,v])=>[W/2+u,py-sy*v]);
  add(left);add(right);jawOutlines.push({pocket:pockets.findIndex(p=>p[0]===W/2&&p[1]===py),points:[...left,...right.slice().reverse()]});}
 // straight cushions between the jaws
 for(const y of [0,H])cushions.push([C+rc,y,W/2-M-rs,y],[W/2+M+rs,y,W-C-rc,y]);
 for(const x of [0,W])cushions.push([x,C+rc,x,H-C-rc]);
}
setTableProfile();
// Where the slate is cut away behind each corner mouth. A ball falls once its
// centre passes over this edge, so a slow ball running down the rail drops
// in before reaching the far jaw; at speed the effective hole shrinks and
// fast balls can rattle out.
// offset: hole centre behind the corner point; draw: visible hole radius;
// radius: where a ball centre falls (a little inside the visible edge).
export function cornerHole(){const k=pocketScale;return {offset:.2*k,draw:holeSize.corner,radius:holeSize.corner-.35*R};}
export function sideHole(){return {depth:pocketShape.sideDepth*.9,draw:holeSize.side};}
export function capturedPocket(b){
 const {cornerMouth:C,sideBack:T,sideDepth:Q}=pocketShape,k=pocketScale,{offset,radius}=cornerHole();
 const speed=Math.hypot(b.vx||0,b.vy||0),hole=radius*(1-.1*clamp((speed-220)/400,0,1));
 return pockets.findIndex(([x,y])=>{
  const v=y===0?b.y:H-b.y;
  // Middle pocket: through the throat, or with its centre inside the drawn hole (a ball rolling along the cushion
  // stays well outside that circle):
  // a ball must never sit in the black of the hole and stay on the table (user's screenshots).
  // A ball drops once its centre is over the drawn hole, as on a real table. It was the hole plus 0.38 ball radius, which
  // pulled in balls still on the cloth at the jaw tip (user, 5 Dec 2026: 'the middle pocket seems like a magnet').
  if(x===W/2){const sh=sideHole();return (v<-Q&&Math.abs(b.x-x)<T-R+.15)||Math.hypot(b.x-x,v+sh.depth)<sh.draw;}
  const u=x===0?b.x:W-b.x;
  return (u+v<2.5*k&&Math.abs(u-v)<6*k&&u<C&&v<C)||Math.hypot(u+offset,v+offset)<hole;
 });
}
// A ball that somehow leaves the playing surface outside a pocket throat is
// assigned to the nearest pocket instead of travelling forever off-table.
function nearestPocket(b){let best=0,d=Infinity;pockets.forEach(([x,y],i)=>{const q=Math.hypot(b.x-x,b.y-y);if(q<d){d=q;best=i;}});return best;}
function escapedPocket(b){
 const m=4*R;if(b.x>-m&&b.x<W+m&&b.y>-m&&b.y<H+m)return -1;
 let best=0,d=Infinity;pockets.forEach(([x,y],i)=>{const q=Math.hypot(b.x-x,b.y-y);if(q<d){d=q;best=i;}});return best;
}
// Cushion response. Normal speed loss rises with impact speed; friction at the
// cushion nose couples side spin (english) and the along-rail velocity.
// How directly a ball is heading into its nearest pocket (1 = straight in, 0 = across, below 0 = away).
function jawIntoHole(b){let best=pockets[0],bd=Infinity;for(const q of pockets){const d=Math.hypot(b.x-q[0],b.y-q[1]);if(d<bd){bd=d;best=q;}}
 const tx=best[0]-b.x,ty=best[1]-b.y,v=Math.hypot(b.vx,b.vy);return v<1e-9||bd<1e-9?1:(b.vx*tx+b.vy*ty)/(v*bd);}
export function rebound(b){
 if(b.x>=R&&b.x<=W-R&&b.y>=R&&b.y<=H-R)return null;
 let impact=null;
 for(const [ax,ay,bx,by] of cushions){
  const ex=bx-ax,ey=by-ay,u=clamp(((b.x-ax)*ex+(b.y-ay)*ey)/(ex*ex+ey*ey),0,1);
  const dx=b.x-(ax+u*ex),dy=b.y-(ay+u*ey),d=Math.hypot(dx,dy);
  if(d>=R)continue;
  let nx,ny;
  if(d<.00001){const L=Math.hypot(ex,ey)||1;nx=-ey/L;ny=ex/L;if(nx*(W/2-b.x)+ny*(H/2-b.y)<0){nx=-nx;ny=-ny;}}
  else{nx=dx/d;ny=dy/d;}
  const vn=b.vx*nx+b.vy*ny;
  b.x+=nx*(R-d);b.y+=ny*(R-d);
  if(vn>=0)continue;
  const speed=-vn,jaw=ax!==bx&&ay!==by;
  impact={x:b.x-nx*R,y:b.y-ny*R,nx,ny,speed,jaw};
  // Pocket jaws, as on a real table (user chose the research rule, 3 Dec 2026; Dr Dave Alciatore / Bob Jewett on
  // pocket rattle): the facings are rubber. A ball heading into the hole is absorbed and drops; one glancing past or
  // away bounces off (no ball 'held by a magnet' at the jaw); a firm hit rattles out, whatever its direction.
  // Smooth in both direction and pace, so the guide never jumps.
  const restitution=jaw?.08+.52*Math.max(clamp((.7-jawIntoHole(b))/.7,0,1),.8*clamp((speed-60)/200,0,1)):clamp(.9-.16*speed/500,.72,.9);
  // Tangent tr=(-ny,nx); contact-point slip includes the english surface speed.
  const tx=-ny,ty=nx,vt=b.vx*tx+b.vy*ty,slip=vt+(b.side||0);
  const maxJ=.14*(1+restitution)*speed,J=Math.min(maxJ,Math.abs(slip)/3.5)*Math.sign(slip);
  b.vx+=(1+restitution)*speed*nx-J*tx;b.vy+=(1+restitution)*speed*ny-J*ty;
  b.side=(b.side||0)-2.5*J;
  // Spin: the along-rail roll survives, the roll into the cushion is mostly
  // reversed by the nose contact above the ball's centre.
  const ut=b.ux*tx+b.uy*ty,vnAfter=b.vx*nx+b.vy*ny,unAfter=.3*vnAfter;
  b.ux=unAfter*nx+ut*tx;b.uy=unAfter*ny+ut*ty;
 }
 return impact;
}
// Quaternion orientation (w,x,y,z). World frame: x right, y down the screen,
// z down into the cloth; the camera looks at the -z hemisphere.
export const RACK_ORIENTATION=[0,1,0,0];
function spinQuat(q,wx,wy,wz,dt){
 const [a,b,c,d]=q,h=.5*dt;
 const na=a+h*(-wx*b-wy*c-wz*d),nb=b+h*(wx*a+wy*d-wz*c),nc=c+h*(wy*a+wz*b-wx*d),nd=d+h*(wz*a+wx*c-wy*b);
 const n=Math.hypot(na,nb,nc,nd)||1;q[0]=na/n;q[1]=nb/n;q[2]=nc/n;q[3]=nd/n;
}
const BALL_E=.92,SLIDE_DECEL=150,ROLL_DECEL=11,SPIN_DECEL=24;
// Ball–ball friction (Alciatore's fit) produces cut- and spin-induced throw.
const ballFriction=v=>.35*(.00995+.108*Math.exp(-1.088*v/100));
// A struck object ball that is packed against others (a rack) loses more
// energy: many contacts compress at once. Without this the rack reflects the
// break like a Newton's cradle and the middle balls never move.
const PACKED_E=.5;let packCheck=null;
function collide(c,b,nx,ny,rel,events,t){
 const packed=packCheck?.(c,b);const Jn=(1+(packed?PACKED_E:BALL_E))/2*rel;
 c.vx-=Jn*nx;c.vy-=Jn*ny;b.vx+=Jn*nx;b.vy+=Jn*ny;
 const tx=ny,ty=-nx,vrel=(c.vx-b.vx)*tx+(c.vy-b.vy)*ty+(c.side||0)+(b.side||0);
 if(Math.abs(vrel)>1e-6){
  const s=Math.sign(vrel),J=Math.min(ballFriction(Math.abs(vrel))*Jn,Math.abs(vrel)/7);
  b.vx+=s*J*tx;b.vy+=s*J*ty;c.vx-=s*J*tx;c.vy-=s*J*ty;
  c.side=(c.side||0)-2.5*s*J;b.side=(b.side||0)-2.5*s*J;
 }
 // Exact centres and velocities just after the impact (for the aim guide; doesn't change the motion).
 events.push({type:'contact',t,balls:[c.id,b.id],speed:rel,x:c.x+nx*R,y:c.y+ny*R,pos:{[c.id]:[c.x,c.y],[b.id]:[b.x,b.y]},v:{[c.id]:[c.vx,c.vy],[b.id]:[b.vx,b.vy]}});
}
// Progressive cue: fine control for touch shots, ~9.5 m/s for a full break.
export const powerToSpeed=p=>Math.max(0,p)*6+.035*Math.max(0,p)**2;
// Time back from the end of a sub-step to when two separating balls first
// touched, if that touch began during this sub-step; 0 otherwise.
function grazed(d,pw,ww,h){if(pw<=0||ww<1e-9)return 0;const disc=pw*pw-ww*(d*d-4*R*R);if(disc<=0)return 0;const s=(pw+Math.sqrt(disc))/ww;return s<=h?s:0;}
// until (the live aim guide only): checked after every step with (balls,events,t); returning true stops the run
// there, and the result is marked partial (end holds where the balls are at that moment, not where they stop).
export function simulate({cue,ball,angle=0,power=40,top=0,side=0,objects,record=true,game='eight',fine=false,track=false,until=null}){
 // track (the aim guide): every moving ball's [t,x,y] at every physics sub-step, as flat number lists.
 // fine (tests only): record every sub-step, an independent reference for checking the aim guide.
 setTableProfile(game);
 angle=Number.isFinite(angle)?angle:0;power=Number.isFinite(power)?clamp(power,0,100):0;top=Number.isFinite(top)?top:0;side=Number.isFinite(side)?side:0;
 const a=angle*Math.PI/180,speed=powerToSpeed(power),offset=Math.hypot(top,side),factor=offset>2?2/offset:1;
 top*=factor;side*=factor;
 // Tip offset b gives ωR = 2.5·v·b/R; 0.85 allows for tip/cue efficiency.
 const roll=speed*2.5*.85/R;
 // Draw and follow carry 0.5 of the tip's spin (user, 2 Dec 2026: at 0.3, measured from one 8 Ball Pool cue, a 30-50%
 // shot gave no reverse). The panel setting is curved (|top|/2)^0.6 so a half setting keeps about two thirds of the
 // effect instead of being eaten by the cloth: the draw grows steadily with how low you strike. Side spin unchanged.
 const drawRoll=speed*2.5*.5/R,topEffect=Math.sign(top)*2*Math.pow(Math.min(2,Math.abs(top))/2,.6);
 const orient=b=>Array.isArray(b.q)&&b.q.length===4?[...b.q]:[...RACK_ORIENTATION];
 const balls=[{...cue,vx:Math.cos(a)*speed,vy:Math.sin(a)*speed,ux:Math.cos(a)*drawRoll*topEffect,uy:Math.sin(a)*drawRoll*topEffect,side:roll*side,active:true,id:0,potTime:undefined,pocket:undefined,rollX:cue.rollX||0,rollY:cue.rollY||0,twist:cue.twist||0,q:orient(cue)},...(objects??[ball]).map((b,i)=>({...b,id:b.id??i+1,vx:0,vy:0,ux:0,uy:0,side:0,potTime:undefined,pocket:undefined,rollX:b.rollX||0,rollY:b.rollY||0,twist:b.twist||0,q:orient(b),active:b.active!==false}))];
 for(const b of balls){b.jawN=0;b.jawT=null;} // jaw rattle count starts fresh every shot
 const frames=[],paths=balls.map(()=>[]),events=[];let distance=0;const dt=1/240;
 if(speed>0)events.push({type:'cue',t:0,ball:0,speed});
 packCheck=(c,b)=>c.id!==0&&b.id!==0&&balls.some(o=>o!==c&&o!==b&&o.active&&Math.abs(o.x-b.x)<2*R+.15&&Math.abs(o.y-b.y)<2*R+.15&&Math.hypot(o.x-b.x,o.y-b.y)<2*R+.15);
 function capture(t){if(!record)return;frames.push({t,balls:balls.map(b=>({x:b.x,y:b.y,active:b.active,id:b.id,rollX:b.rollX,rollY:b.rollY,twist:b.twist,q:[...b.q],potTime:b.potTime,pocket:b.pocket}))});balls.forEach((b,i)=>{if(b.active)paths[i].push([b.x,b.y]);});}
 capture(0);
 const tracks=track?balls.map(b=>[0,b.x,b.y]):null;
 let elapsed=0,partial=false;
 for(let step=1;step<=7200;step++){
  // Sub-step fast frames so no ball moves more than ~60% of its radius per
  // sub-step: prevents tunnelling through cushions or past another ball.
  let vmax=0;for(const b of balls)if(b.active)vmax=Math.max(vmax,Math.hypot(b.vx,b.vy));
  const subs=Math.max(1,Math.ceil(vmax*dt/(R*.6))),h=dt/subs;
  for(let sub=1;sub<=subs;sub++){
  elapsed=(step-1)*dt+sub*h;
  for(let i=0;i<balls.length;i++){
   const b=balls[i];if(!b.active)continue;
   // Sliding: kinetic friction moves v and the spin surface speed u toward
   // each other (Δu = -2.5 Δv for a solid sphere) until the ball rolls.
   const slipX=b.vx-b.ux,slipY=b.vy-b.uy,slip=Math.hypot(slipX,slipY);
   if(slip>.03){const change=Math.min(SLIDE_DECEL*h,slip/3.5),dx=change*slipX/slip,dy=change*slipY/slip;b.vx-=dx;b.vy-=dy;b.ux+=2.5*dx;b.uy+=2.5*dy;}
   else{const v=Math.hypot(b.vx,b.vy),scale=v>0?Math.max(0,1-ROLL_DECEL*h/v):0;b.vx*=scale;b.vy*=scale;b.ux=b.vx;b.uy=b.vy;}
   if(b.side){const s=Math.abs(b.side),n=Math.max(0,s-SPIN_DECEL*h-s*.25*h);b.side=Math.sign(b.side)*(n<.05?0:n);}
   b.rollX+=b.uy/R*h;b.rollY-=b.ux/R*h;b.twist+=b.side/R*h;
   spinQuat(b.q,b.uy/R,-b.ux/R,-b.side/R,h);
   const dx=b.vx*h,dy=b.vy*h;b.x+=dx;b.y+=dy;if(i===0)distance+=Math.hypot(dx,dy);
  }
  // Resolve this sub-step's contacts in the order they actually happened
  // (earliest first). In a packed rack, out-of-order resolution reflects the
  // impact back like a Newton's cradle and leaves the middle balls dead.
  const hits=[];
  for(let i=0;i<balls.length;i++)for(let j=i+1;j<balls.length;j++){
   const c=balls[i],b=balls[j];if(!c.active||!b.active)continue;
   if(c.vx===0&&c.vy===0&&b.vx===0&&b.vy===0)continue;
   const wx=b.vx-c.vx,wy=b.vy-c.vy,reach=2*R+Math.hypot(wx,wy)*h;
   const dx=b.x-c.x,dy=b.y-c.y;if(dx>reach||dx<-reach||dy>reach||dy<-reach)continue;
   const d=Math.hypot(dx,dy);if(d<=0)continue;
   const ww=wx*wx+wy*wy,pw=dx*wx+dy*wy;
   if(d<2*R)hits.push({c,b,s:pw<0&&ww>1e-9?clamp((pw+Math.sqrt(Math.max(0,pw*pw-ww*(d*d-4*R*R))))/ww,0,h):grazed(d,pw,ww,h)});
   else{const s=grazed(d,pw,ww,h);if(s>0)hits.push({c,b,s});}
  }
  hits.sort((p,q)=>q.s-p.s);
  const collided=new Set();
  for(const {c,b} of hits){
   let dx=b.x-c.x,dy=b.y-c.y,d=Math.hypot(dx,dy);if(d<=0)continue;
   const wx=b.vx-c.vx,wy=b.vy-c.vy,ww=wx*wx+wy*wy,pw=dx*wx+dy*wy;
   // A thin graze can enter contact and start leaving it inside one sub-step
   // (already apart, or overlapping but separating): rewind to the moment of
   // touch and collide, instead of just nudging the balls apart unrecorded.
   const canRewind=!collided.has(c)&&!collided.has(b);
   const graze=canRewind&&(d>=2*R||pw>0)?grazed(d,pw,ww,h):0;if(d>=2*R&&!graze)continue;
   if(canRewind&&(graze||(pw<0&&ww>1e-9))){
    // Rewind both balls to the exact moment of contact so the contact normal,
    // and therefore the cut angle, is exact even at break speed.
    const disc=pw*pw-ww*(d*d-4*R*R),s=graze||clamp((pw+Math.sqrt(Math.max(0,disc)))/ww,0,h);
    c.x-=c.vx*s;c.y-=c.vy*s;b.x-=b.vx*s;b.y-=b.vy*s;
    dx=b.x-c.x;dy=b.y-c.y;d=Math.hypot(dx,dy)||2*R;
    const nx=dx/d,ny=dy/d,rel=(c.vx-b.vx)*nx+(c.vy-b.vy)*ny;
    if(rel>0){collide(c,b,nx,ny,rel,events,elapsed-s);collided.add(c);collided.add(b);}
    c.x+=c.vx*s;c.y+=c.vy*s;b.x+=b.vx*s;b.y+=b.vy*s;
    dx=b.x-c.x;dy=b.y-c.y;d=Math.hypot(dx,dy);
   }
   if(d<2*R&&d>0){const nx=dx/d,ny=dy/d,overlap=(2*R-d)/2;c.x-=nx*overlap;c.y-=ny*overlap;b.x+=nx*overlap;b.y+=ny*overlap;const rel=(c.vx-b.vx)*nx+(c.vy-b.vy)*ny;if(rel>0){collide(c,b,nx,ny,rel,events,elapsed);collided.add(c);collided.add(b);}}
  }
  // Cushions and pockets after the ball contacts of this sub-step. A ball that
  // reaches another ball and a cushion in the same sub-step (a contact close to
  // the rail) must strike the ball from where it really met it: bouncing it off
  // the cushion first moved it and bent the cut angle, so the guide and the
  // shot disagreed with the ghost-ball aim near the rails.
  for(let i=0;i<balls.length;i++){
   const b=balls[i];if(!b.active)continue;
   const rail=rebound(b);if(rail)events.push({type:'rail',ball:b.id,t:elapsed,...rail,bx:b.x,by:b.y,vx:b.vx,vy:b.vy});
   // A ball rattling inside the pocket throat (four jaw hits within 0.3 s) drops, as on a real table and in 8 Ball Pool
   // (it rattles, then sinks): it never comes to rest wedged in the jaws (user, 3 Dec 2026: the white 'held by a magnet').
   if(rail?.jaw){b.jawN=b.jawT!=null&&elapsed-b.jawT<.3?(b.jawN||0)+1:1;if(b.jawN===1)b.jawT=elapsed;}
   let pocket=capturedPocket(b);if(pocket===-1&&b.jawN>=4)pocket=nearestPocket(b);if(pocket===-1)pocket=escapedPocket(b);
   if(pocket!==-1){b.active=false;b.potTime=elapsed;b.pocket=pocket;events.push({type:i===0?'scratch':'pot',ball:b.id,pocket,t:elapsed,speed:Math.hypot(b.vx,b.vy),bx:b.x,by:b.y});}
  }
  if(fine)capture(elapsed);
  if(tracks)for(let i=0;i<balls.length;i++){const b=balls[i],T=tracks[i];if(!b.active&&b.potTime!==elapsed)continue;const n=T.length;if(n>=3&&T[n-2]===b.x&&T[n-1]===b.y)continue;T.push(elapsed,b.x,b.y);}
  }
  if(!fine&&step%4===0)capture(elapsed);
  if(balls.every(b=>!b.active||(Math.hypot(b.vx,b.vy)<.1&&Math.hypot(b.ux,b.uy)<.1))){for(const b of balls){b.vx=b.vy=b.ux=b.uy=0;b.side=0;}capture(elapsed);break;}
  if(until&&until(balls,events,elapsed)){partial=true;break;} // no extra off-grid sample: the same frames as the full run
 }
 events.sort((p,q)=>p.t-q.t);
 return {startCue:{...cue},angle,power,frames,paths,events,distance,tracks,end:balls.map(b=>({...b,q:[...b.q]})),duration:elapsed,limited:elapsed>=30,partial};
}
