import {W,H,R,setTableProfile} from './physics.mjs';
export const difficultyNames={easy:'Beginner',medium:'Intermediate',hard:'Professional'};
export const gameNames={eight:'8-ball',uk:'Red & Yellow',nine:'9-ball',snooker:'Snooker'};
// Red & Yellow (UK 8-ball) plays on the 8-ball rules: balls 1-7 are the reds, 9-15 the yellows, 8 the black.
export const eightLike=g=>g==='eight'||g==='uk';
export const colourNames={16:'Yellow',17:'Green',18:'Brown',19:'Blue',20:'Pink',21:'Black'};
export const snookerValue=id=>id<=15?1:id-14;
export function shuffle(values,random=Math.random){const a=[...values];for(let i=a.length-1;i>0;i--){const j=Math.floor(random()*(i+1));[a[i],a[j]]=[a[j],a[i]];}return a;}
export function snookerSpots(){return {16:{x:73.7,y:H/2+29.2},17:{x:73.7,y:H/2-29.2},18:{x:73.7,y:H/2},19:{x:W/2,y:H/2},20:{x:W*.75,y:H/2},21:{x:W-32.4,y:H/2}};}
export function inD(p){return p.x<=73.7+.01&&Math.hypot(p.x-73.7,p.y-H/2)<=29.2+.01;}
export function makeRack(game,random=Math.random){
 setTableProfile(game);const objects=[];let cue={x:game==='snooker'?58:W*.23,y:game==='snooker'?H/2+14:H/2,id:0,active:true};
 if(game==='snooker'){
  for(const [id,p] of Object.entries(snookerSpots()))objects.push({...p,id:+id,active:true});
  let id=1;for(let row=0;row<5;row++)for(let col=0;col<=row;col++)objects.push({x:W*.75+2*R+.3+row*(Math.sqrt(3)*R+.025),y:H/2+(col-row/2)*(2*R+.025),id:id++,active:true});
 }else if(game==='nine'){
  const order=shuffle([2,3,4,5,6,7,8],random);order.splice(0,0,1);order.splice(4,0,9);let i=0;
  for(let row=0;row<5;row++){const n=3-Math.abs(2-row);for(let col=0;col<n;col++)objects.push({x:W*.68+(row-2)*(Math.sqrt(3)*R+.035),y:H/2+(col-(n-1)/2)*(2*R+.04),id:order[i++],active:true});}
 }else{
  const solids=shuffle([1,2,3,4,5,6,7],random),stripes=shuffle([9,10,11,12,13,14,15],random),order=shuffle([...solids.slice(1),...stripes.slice(1)],random);order.splice(4,0,8);order.splice(10,0,solids[0]);order.push(stripes[0]);let i=0;
  for(let row=0;row<5;row++)for(let col=0;col<=row;col++)objects.push({x:W*.68+row*(Math.sqrt(3)*R+.035),y:H/2+(col-row/2)*(2*R+.04),id:order[i++],active:true});
 }
 return {cue,objects};
}
export function respotColours(objects,ids,cue){
 const spots=snookerSpots(),occupied=p=>objects.some(b=>b.active!==false&&!ids.includes(b.id)&&Math.hypot(b.x-p.x,b.y-p.y)<2*R+.02)||(cue?.active!==false&&Math.hypot(cue.x-p.x,cue.y-p.y)<2*R+.02);
 for(const id of [...ids].sort((a,b)=>b-a)){
  const b=objects.find(b=>b.id===id);if(!b)continue;let p=spots[id];
  if(occupied(p)){p=[21,20,19,18,17,16].map(n=>spots[n]).find(p=>!occupied(p));if(!p){const base=spots[id];for(const dir of [1,-1]){for(let x=base.x;x>R&&x<W-R;x+=dir*.1){const q={x,y:base.y};if(!occupied(q)){p=q;break;}}if(p)break;}}}
  if(p){Object.assign(b,p,{active:true});ids=ids.filter(n=>n!==id);}
 }
}
