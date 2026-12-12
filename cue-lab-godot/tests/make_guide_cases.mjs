// Random aims on random layouts: JS guide outputs for core/guide.gd to reproduce (from the same simulate inputs).
import {simulate,setTableProfile,W,H,R} from '../../cue-lab-local/dist/physics.mjs';
import {aimHitAt,objectGuideLine,cueDeflectionLine,straightBankPath,guideUntil,contactBridge} from '../../cue-lab-local/dist/guide.mjs';
import fs from 'fs';
let seed=5;const rnd=()=>{seed=(seed*16807)%2147483647;return seed/2147483647;};
setTableProfile('eight');
const cases=[];const P=v=>v&&[+v[0].toFixed(9),+v[1].toFixed(9)];
for(let i=0;i<300;i++){
 const objs=[];const n=1+Math.floor(rnd()*6);
 const place=()=>{for(;;){const p={x:R+.2+rnd()*(W-2*R-.4),y:R+.2+rnd()*(H-2*R-.4)};if(rnd()<.25){const s=Math.floor(rnd()*4);if(s===0)p.x=R+rnd()*.3;else if(s===1)p.x=W-R-rnd()*.3;else if(s===2)p.y=R+rnd()*.3;else p.y=H-R-rnd()*.3;}if([...objs].every(b=>Math.hypot(b.x-p.x,b.y-p.y)>2*R+.05))return p;}};
 for(let k=0;k<n;k++){const p=place();objs.push({id:k+1,...p,active:true});}
 const cue={...place(),id:0};
 const t=objs[Math.floor(rnd()*objs.length)];
 const angle=+(Math.atan2(t.y-cue.y,t.x-cue.x)*180/Math.PI+(rnd()-.5)*14).toFixed(6);
 const power=rnd()<.3?100:10+rnd()*90,top=rnd()*1.6-.8,side=rnd()*1.6-.8,live=rnd()<.5;
 const L=[14,32.5,65][i%3]*W/356.9,LW=[6,11,18][i%3]*W/356.9,bank=rnd()<.2;
 const result=simulate({game:'eight',cue,objects:objs,angle,power,top,side,track:true,until:live?guideUntil(L,LW,bank):undefined});result.aim=angle;
 const end=aimHitAt(cue,angle,objs,result);
 const out={end:{x:end.x,y:end.y,hit:end.hit?.id??null,none:!!end.none}};
 if(end.hit){out.obj=objectGuideLine(result,end.hit,end,L).points.map(P);const d=cueDeflectionLine(result,end,end.hit,angle,LW);out.white=d?d.map(P):null;out.bank=straightBankPath(result,end.hit.id).map(P);const b=contactBridge(end);out.bridge=b?[P(b.from),P(b.to)]:null;}
 cases.push({input:{cue,objects:objs,angle,power,top,side,live,L,LW,bank},out});
}
fs.writeFileSync(new URL('./guide_cases.json',import.meta.url),JSON.stringify({cases}));
console.log('cases',cases.length,'with hit',cases.filter(c=>c.out.end.hit).length,'none',cases.filter(c=>c.out.end.none).length,'white lines',cases.filter(c=>c.out.white).length,'bank legs>2',cases.filter(c=>c.out.bank?.length>2).length);
