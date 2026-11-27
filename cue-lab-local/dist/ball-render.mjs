import {RACK_ORIENTATION} from './physics.mjs';
export const poolColours=['#f5f3e6','#ffc400','#164cd9','#eb161d','#7027b6','#ff6908','#087d34','#731a0b','#08090c'];
const snookerColours=['#e3121c','#ffd900','#0f7a33','#7a3b17','#1257d6','#f56aa6','#08090c'];
const UK_RED='#cf1720',UK_YELLOW='#ffcf14';
export function ballColour(id,snooker=false){if(snooker==='uk')return id===0?poolColours[0]:id===8?poolColours[8]:id<8?UK_RED:UK_YELLOW;return snooker?(id===0?poolColours[0]:snookerColours[id<=15?0:id-15]):poolColours[id>8?id-8:id];}

// Balls are ray-traced per pixel as real spheres: each visible pixel's surface
// normal is rotated into the ball's own frame (from its physics quaternion),
// the ball's printed pattern is evaluated there, then a fixed overhead lamp
// lights it. Rolling, sliding (stun/draw) and side spin therefore all read
// correctly, and numbers/stripes wrap around the ball like real phenolic balls.
const IVORY=[247,244,232],INK=[22,22,24],SPOT=[200,32,36];
const NUMBER_R=.43,NUMBER_Z=Math.sqrt(1-NUMBER_R*NUMBER_R),STRIPE=.52,GLYPH=64;
const hex=h=>[1,3,5].map(i=>parseInt(h.slice(i,i+2),16));
const skins=new Map();
function skin(id,snooker){
 const uk=snooker==='uk',key=(uk?'u':snooker?'s':'p')+id;let s=skins.get(key);if(s)return s;
 const stripe=!snooker&&id>8,base=id===0?IVORY:hex(ballColour(id,snooker));
 let glyph=null;
 if((!snooker||(uk&&id===8))&&id>0&&typeof document!=='undefined'){
  const c=document.createElement('canvas');c.width=c.height=GLYPH;const g=c.getContext('2d');
  g.fillStyle='#000';g.textAlign='center';g.textBaseline='middle';g.font=`bold ${id>9?34:42}px Arial, Helvetica, sans-serif`;
  if(id>9){g.save();g.translate(GLYPH/2,GLYPH/2+2);g.scale(.86,1);g.fillText(String(id),0,0);g.restore();}else g.fillText(String(id),GLYPH/2,GLYPH/2+2);
  const data=g.getImageData(0,0,GLYPH,GLYPH).data;glyph=new Float32Array(GLYPH*GLYPH);for(let i=0;i<glyph.length;i++)glyph[i]=data[i*4+3]/255;
 }
 s={base,stripe,glyph,cue:id===0,plain:!!snooker&&id>0&&!(uk&&id===8)};skins.set(key,s);return s;
}
// Per-size lighting tables. The lamp sits above the table, slightly toward the
// top-left of the screen, so every ball shares one consistent highlight.
const lights=new Map();
const L=(()=>{const v=[-.32,-.46,-.83],n=Math.hypot(...v);return v.map(a=>a/n);})();
const Hh=(()=>{const v=[L[0],L[1],L[2]-1],n=Math.hypot(...v);return v.map(a=>a/n);})();
function lighting(N,rp){
 const key=N+':'+rp.toFixed(2);let l=lights.get(key);if(l)return l;
 const c=N/2,count=N*N,nx=new Float32Array(count),ny=new Float32Array(count),nz=new Float32Array(count),diffuse=new Float32Array(count),spec=new Float32Array(count),cover=new Float32Array(count);
 for(let j=0;j<N;j++)for(let i=0;i<N;i++){
  const k=j*N+i,px=(i+.5-c)/rp,py=(j+.5-c)/rp,d2=px*px+py*py,d=Math.sqrt(d2);
  cover[k]=Math.max(0,Math.min(1,(1-d)*rp+.5));if(!cover[k])continue;
  const z=-Math.sqrt(Math.max(0,1-Math.min(1,d2))),x=d>1?px/d:px,y=d>1?py/d:py;
  nx[k]=x;ny[k]=y;nz[k]=z;
  const nl=Math.max(0,x*L[0]+y*L[1]+z*L[2]),nh=Math.max(0,x*Hh[0]+y*Hh[1]+z*Hh[2]);
  // Wrap-around diffuse keeps the shadow side readable; the rim darkens like a
  // glossy sphere picking up the dark room rather than the lamp.
  const rim=Math.pow(Math.min(1,d),6);
  diffuse[k]=(.34+.74*Math.pow(nl,.85))*(1-.3*rim);
  spec[k]=Math.pow(nh,140)*1.15+Math.pow(nh,22)*.16+rim*.05;
 }
 l={nx,ny,nz,diffuse,spec,cover};lights.set(key,l);if(lights.size>24)lights.delete(lights.keys().next().value);return l;
}
const smooth=(e0,e1,x)=>{const t=Math.max(0,Math.min(1,(x-e0)/(e1-e0)));return t*t*(3-2*t);};
function albedo(s,bx,by,bz,aa,out){
 let r=IVORY[0],g=IVORY[1],b=IVORY[2];
 if(s.plain){[r,g,b]=s.base;}
 else if(s.cue){
  // Measle-style spots make cue-ball spin visible, as on training cue balls.
  const m=Math.max(Math.abs(bx),Math.abs(by),Math.abs(bz)),near=Math.abs(bx)===m?Math.hypot(by,bz):Math.abs(by)===m?Math.hypot(bx,bz):Math.hypot(bx,by);
  const t=1-smooth(.15-aa,.15+aa,near);r+=(SPOT[0]-r)*t;g+=(SPOT[1]-g)*t;b+=(SPOT[2]-b)*t;
 }else{
  const colour=s.stripe?1-smooth(STRIPE-aa,STRIPE+aa,Math.abs(by)):1;
  r+=(s.base[0]-r)*colour;g+=(s.base[1]-g)*colour;b+=(s.base[2]-b)*colour;
  const az=Math.abs(bz),disc=smooth(NUMBER_Z-aa,NUMBER_Z+aa,az);
  if(disc>0){
   r+=(IVORY[0]-r)*disc;g+=(IVORY[1]-g)*disc;b+=(IVORY[2]-b)*disc;
   if(s.glyph){const sx=bz>0?bx:-bx,gx=Math.floor((sx/NUMBER_R*.5+.5)*GLYPH),gy=Math.floor((-by/NUMBER_R*.5+.5)*GLYPH);
    if(gx>=0&&gx<GLYPH&&gy>=0&&gy<GLYPH){const ink=s.glyph[gy*GLYPH+gx]*disc;r+=(INK[0]-r)*ink;g+=(INK[1]-g)*ink;b+=(INK[2]-b)*ink;}}
  }
 }
 out[0]=r;out[1]=g;out[2]=b;
}
const sprites=new Map();let scratch=null;
function sprite(id,snooker,q,N,rp,prefix=''){
 const key=prefix+(snooker==='uk'?'u':snooker?'s':'p')+id,qk=N+':'+q.map(v=>v.toFixed(4)).join(',');
 let sp=sprites.get(key);
 if(sp&&sp.key===qk)return sp.canvas;
 if(!sp){const canvas=document.createElement('canvas');sp={canvas,key:'',image:null};sprites.set(key,sp);}
 if(sp.canvas.width!==N){sp.canvas.width=sp.canvas.height=N;sp.image=null;}
 const ctx=sp.canvas.getContext('2d');sp.image??=ctx.createImageData(N,N);
 const data=sp.image.data,l=lighting(N,rp),s=skin(id,snooker);
 const [w,x,y,z]=q;
 // Rotation matrix (body → world); world → body uses its transpose.
 const m00=1-2*(y*y+z*z),m01=2*(x*y-w*z),m02=2*(x*z+w*y),m10=2*(x*y+w*z),m11=1-2*(x*x+z*z),m12=2*(y*z-w*x),m20=2*(x*z-w*y),m21=2*(y*z+w*x),m22=1-2*(x*x+y*y);
 const aa=Math.min(.08,1.6/rp);scratch??=[0,0,0];
 for(let k=0,o=0;k<N*N;k++,o+=4){
  const c=l.cover[k];if(!c){data[o+3]=0;continue;}
  const nx=l.nx[k],ny=l.ny[k],nz=l.nz[k];
  albedo(s,m00*nx+m10*ny+m20*nz,m01*nx+m11*ny+m21*nz,m02*nx+m12*ny+m22*nz,aa,scratch);
  const d=l.diffuse[k],sp2=l.spec[k]*255;
  data[o]=scratch[0]*d+sp2;data[o+1]=scratch[1]*d+sp2;data[o+2]=scratch[2]*d+sp2;data[o+3]=c*255;
 }
 ctx.putImageData(sp.image,0,0);sp.key=qk;return sp.canvas;
}
function quaternion(b){return Array.isArray(b.q)&&b.q.length===4?b.q:RACK_ORIENTATION;}
// Soft contact shadow cast away from the lamp. Draw every shadow before any
// ball so a shadow never darkens a neighbouring ball.
export function paintShadow(ctx,x,y,r){
 ctx.save();ctx.translate(x+r*.2,y+r*.3);ctx.scale(1.06,.9);
 const g=ctx.createRadialGradient(0,0,r*.2,0,0,r*1.25);g.addColorStop(0,'rgba(0,0,0,.5)');g.addColorStop(.55,'rgba(0,0,0,.28)');g.addColorStop(1,'rgba(0,0,0,0)');
 ctx.fillStyle=g;ctx.beginPath();ctx.arc(0,0,r*1.25,0,Math.PI*2);ctx.fill();ctx.restore();
}
export function paintBall(ctx,b,x,y,r,snooker=false){
 const id=b.id||0;
 if(typeof document==='undefined')return;
 const t=ctx.getTransform(),scale=Math.max(1,Math.hypot(t.a,t.b)),rp=r*scale,N=Math.max(4,Math.ceil(rp*2)+2);
 const canvas=sprite(id,snooker,quaternion(b),N,rp),size=N/scale;
 ctx.drawImage(canvas,x-size/2,y-size/2,size,size);
}
// Small 3D ball images for the tray, scoreboard and pot racks; cached as data
// URLs so the table's own ball sprites are never disturbed.
const icons=new Map();
export function ballIconURL(id,snooker=false,css=28){
 if(typeof document==='undefined')return '';
 const dpr=Math.min(3,window.devicePixelRatio||1),N=Math.ceil(css*dpr)+2,key=[id,snooker,N].join(':');
 if(icons.has(key))return icons.get(key);
 const c=document.createElement('canvas');c.width=c.height=N;
 c.getContext('2d').drawImage(sprite(id,snooker,RACK_ORIENTATION,N,(N-2)/2,'icon'),0,0);
 const url=c.toDataURL('image/png');icons.set(key,url);return url;
}
