import {RACK_ORIENTATION} from './physics.mjs';
// Augmented tournament phenolic resin palettes: strong separation between green ball and baize cloth,
// between maroon/brown and black, and deep glossy obsidian for black balls so spherical volume reads clearly.
export const poolColours=['#f7f4e8','#ffc800','#1554e6','#e81b23','#6f24c8','#ff6a08','#098c44','#961e26','#16181f'];
const snookerColours=['#db1520','#ffda0a','#0b8f48','#8e481c','#145ee0','#f774ae','#16181f'];
const UK_RED='#db1822',UK_YELLOW='#ffd114';
export function ballColour(id,snooker=false){if(snooker==='uk')return id===0?poolColours[0]:id===8?poolColours[8]:id<8?UK_RED:UK_YELLOW;return snooker?(id===0?poolColours[0]:snookerColours[id<=15?0:id-15]):poolColours[id>8?id-8:id];}

// Balls are ray-traced per pixel as real phenolic resin spheres: each visible pixel's surface
// normal is rotated into the ball's own frame (from its physics quaternion), the ball's printed
// pattern is evaluated there, then an overhead studio rig lights it with Fresnel clear-coat sheen.
const IVORY=[248,245,233],INK=[20,21,25],SPOT=[212,30,36],RING=[214,208,190];
const NUMBER_R=.43,NUMBER_Z=Math.sqrt(1-NUMBER_R*NUMBER_R),STRIPE=.52,GLYPH=96;
const hex=h=>[1,3,5].map(i=>parseInt(h.slice(i,i+2),16));
const skins=new Map();
function skin(id,snooker){
 const uk=snooker==='uk',key=(uk?'u':snooker?'s':'p')+id;let s=skins.get(key);if(s)return s;
 const stripe=!snooker&&id>8,base=id===0?IVORY:hex(ballColour(id,snooker));
 let glyph=null;
 if((!snooker||(uk&&id===8))&&id>0&&typeof document!=='undefined'){
  const c=document.createElement('canvas');c.width=c.height=GLYPH;const g=c.getContext('2d');
  g.fillStyle='#000';g.textAlign='center';g.textBaseline='middle';g.font=`800 ${id>9?52:64}px Arial, Helvetica, sans-serif`;
  if(id>9){g.save();g.translate(GLYPH/2,GLYPH/2+3);g.scale(.86,1);g.fillText(String(id),0,0);g.restore();}else g.fillText(String(id),GLYPH/2,GLYPH/2+3);
  const data=g.getImageData(0,0,GLYPH,GLYPH).data;glyph=new Float32Array(GLYPH*GLYPH);for(let i=0;i<glyph.length;i++)glyph[i]=data[i*4+3]/255;
 }
 s={base,stripe,glyph,cue:id===0,plain:!!snooker&&id>0&&!(uk&&id===8)};skins.set(key,s);return s;
}
// Per-size lighting tables. Primary warm overhead lamp top-left + subtle arena fill light bottom-right
// + Fresnel clear-coat reflection so even dark balls (8-ball, maroon, brown, blue) look vividly 3D.
const lights=new Map();
const norm=v=>{const n=Math.hypot(...v);return v.map(a=>a/n);};
const L=norm([-.30,-.44,-.85]),Hh=norm([L[0],L[1],L[2]-1]);
const L2=norm([.46,.50,-.73]),H2=norm([L2[0],L2[1],L2[2]-1]);
function lighting(N,rp){
 const key=N+':'+rp.toFixed(2);let l=lights.get(key);if(l)return l;
 const c=N/2,count=N*N,nx=new Float32Array(count),ny=new Float32Array(count),nz=new Float32Array(count),diffuse=new Float32Array(count),spec=new Float32Array(count),cover=new Float32Array(count);
 for(let j=0;j<N;j++)for(let i=0;i<N;i++){
  const k=j*N+i,px=(i+.5-c)/rp,py=(j+.5-c)/rp,d2=px*px+py*py,d=Math.sqrt(d2);
  cover[k]=Math.max(0,Math.min(1,(1-d)*rp+.5));if(!cover[k])continue;
  const z=-Math.sqrt(Math.max(0,1-Math.min(1,d2))),x=d>1?px/d:px,y=d>1?py/d:py;
  nx[k]=x;ny[k]=y;nz[k]=z;
  const nl=Math.max(0,x*L[0]+y*L[1]+z*L[2]),nh=Math.max(0,x*Hh[0]+y*Hh[1]+z*Hh[2]);
  const nl2=Math.max(0,x*L2[0]+y*L2[1]+z*L2[2]),nh2=Math.max(0,x*H2[0]+y*H2[1]+z*H2[2]);
  const rim=Math.pow(Math.min(1,d),5),fresnel=Math.pow(1-Math.abs(z),3.2);
  // Wrap-around diffuse + soft bottom contact darkening + crisp phenolic clear-coat speculars.
  const ao=1-.16*Math.max(0,y)*Math.min(1,d);
  diffuse[k]=(.30+.72*Math.pow(nl,.82)+.14*nl2)*(1-.26*rim)*ao;
  spec[k]=Math.pow(nh,165)*1.24+Math.pow(nh,20)*.18+Math.pow(nh2,42)*.09+fresnel*.10;
 }
 l={nx,ny,nz,diffuse,spec,cover};lights.set(key,l);if(lights.size>24)lights.delete(lights.keys().next().value);return l;
}
const smooth=(e0,e1,x)=>{const t=Math.max(0,Math.min(1,(x-e0)/(e1-e0)));return t*t*(3-2*t);};
function albedo(s,bx,by,bz,aa,out){
 let r=IVORY[0],g=IVORY[1],b=IVORY[2];
 if(s.plain){[r,g,b]=s.base;}
 else if(s.cue){
  // Pro-Cup measle spots make cue-ball spin immediately readable.
  const m=Math.max(Math.abs(bx),Math.abs(by),Math.abs(bz)),near=Math.abs(bx)===m?Math.hypot(by,bz):Math.abs(by)===m?Math.hypot(bx,bz):Math.hypot(bx,by);
  const t=1-smooth(.145-aa,.145+aa,near);r+=(SPOT[0]-r)*t;g+=(SPOT[1]-g)*t;b+=(SPOT[2]-b)*t;
 }else{
  const colour=s.stripe?1-smooth(STRIPE-aa,STRIPE+aa,Math.abs(by)):1;
  r+=(s.base[0]-r)*colour;g+=(s.base[1]-g)*colour;b+=(s.base[2]-b)*colour;
  const az=Math.abs(bz),disc=smooth(NUMBER_Z-aa,NUMBER_Z+aa,az);
  if(disc>0){
   // Crisp ivory number medallion with subtle outer rim contrast on striped balls.
   const edge=s.stripe?smooth(NUMBER_Z-aa,NUMBER_Z+aa,az)*(1-smooth(NUMBER_Z+.018-aa,NUMBER_Z+.018+aa,az)):0;
   r+=(IVORY[0]-r)*disc;g+=(IVORY[1]-g)*disc;b+=(IVORY[2]-b)*disc;
   if(edge>0){r+=(RING[0]-r)*edge*.5;g+=(RING[1]-g)*edge*.5;b+=(RING[2]-b)*edge*.5;}
   if(s.glyph){const sx=bz>0?bx:-bx,fx=(sx/NUMBER_R*.5+.5)*GLYPH-.5,fy=(-by/NUMBER_R*.5+.5)*GLYPH-.5,gx=Math.floor(fx),gy=Math.floor(fy);
    if(gx>=0&&gx<GLYPH-1&&gy>=0&&gy<GLYPH-1){const tx=fx-gx,ty=fy-gy,o0=gy*GLYPH+gx,o1=o0+GLYPH,g0=s.glyph[o0]*(1-tx)+s.glyph[o0+1]*tx,g1=s.glyph[o1]*(1-tx)+s.glyph[o1+1]*tx,ink=(g0*(1-ty)+g1*ty)*disc;r+=(INK[0]-r)*ink;g+=(INK[1]-g)*ink;b+=(INK[2]-b)*ink;}}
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
 const aa=Math.min(.08,1.5/rp);scratch??=[0,0,0];
 for(let k=0,o=0;k<N*N;k++,o+=4){
  const c=l.cover[k];if(!c){data[o+3]=0;continue;}
  const nx=l.nx[k],ny=l.ny[k],nz=l.nz[k];
  albedo(s,m00*nx+m10*ny+m20*nz,m01*nx+m11*ny+m21*nz,m02*nx+m12*ny+m22*nz,aa,scratch);
  const d=l.diffuse[k],sp2=l.spec[k]*255;
  data[o]=Math.min(255,scratch[0]*d+sp2);data[o+1]=Math.min(255,scratch[1]*d+sp2);data[o+2]=Math.min(255,scratch[2]*d+sp2);data[o+3]=c*255;
 }
 ctx.putImageData(sp.image,0,0);sp.key=qk;return sp.canvas;
}
function quaternion(b){return Array.isArray(b.q)&&b.q.length===4?b.q:RACK_ORIENTATION;}
// Two-layer contact shadow: tight ambient occlusion under the ball + soft directional cast shadow away from the lamp.
export function paintShadow(ctx,x,y,r){
 ctx.save();
 const ao=ctx.createRadialGradient(x+r*.06,y+r*.08,r*.12,x+r*.06,y+r*.08,r*1.04);ao.addColorStop(0,'rgba(0,0,0,.52)');ao.addColorStop(.68,'rgba(0,0,0,.22)');ao.addColorStop(1,'rgba(0,0,0,0)');
 ctx.fillStyle=ao;ctx.beginPath();ctx.arc(x+r*.06,y+r*.08,r*1.04,0,Math.PI*2);ctx.fill();
 ctx.translate(x+r*.24,y+r*.34);ctx.scale(1.1,.92);
 const g=ctx.createRadialGradient(0,0,r*.18,0,0,r*1.22);g.addColorStop(0,'rgba(0,0,0,.38)');g.addColorStop(.55,'rgba(0,0,0,.18)');g.addColorStop(1,'rgba(0,0,0,0)');
 ctx.fillStyle=g;ctx.beginPath();ctx.arc(0,0,r*1.22,0,Math.PI*2);ctx.fill();ctx.restore();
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
