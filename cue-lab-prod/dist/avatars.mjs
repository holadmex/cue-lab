// Portrait profile pictures (round, WhatsApp-style) drawn as SVG, so they are
// crisp at any size and need no image files. Each id picks a background,
// skin tone, hairstyle, hair colour and shirt.
const BG=['#cfe8ff','#ffe1c7','#d9f2d0','#f6d6f0','#fff1b8','#d7d9ff','#c9f1ee','#ffd6d6','#e6dcc8','#dfe7ee','#f3e1ff','#d2f0ff'];
const SKIN=['#f2d0b1','#e0ac7e','#c68a5c','#8d5a3b','#5c3a24','#f6dcc6'];
const HAIR=['#2b1d16','#5a3a22','#c99a52','#1b1b1b','#8a4b2a','#d8d4cc'];
const SHIRT=['#2f6fde','#e05a4f','#2fae7a','#7a52d6','#f29a2e','#2b3b52','#d94a8c','#1f8a9a'];
// [skin, hairStyle, hairColour, shirt, glasses, beard]
const PEOPLE=[[0,0,0,0,0,0],[2,1,1,1,0,0],[3,2,3,2,0,1],[1,3,2,3,1,0],[4,4,3,4,0,0],[5,5,4,5,0,0],[2,0,3,6,1,1],[0,1,2,7,0,0],[3,3,0,0,0,0],[1,2,5,1,1,1],[4,5,0,2,0,0],[5,4,1,3,0,0]];
export const AVATAR_IDS=PEOPLE.map((_,i)=>'p'+i);
function hair(style,c){
 switch(style){
  case 0:return `<path d="M30 46c0-16 10-25 20-25s20 9 20 25c-4-6-10-10-20-10s-16 4-20 10z" fill="${c}"/>`; // short
  case 1:return `<path d="M27 50c0-20 11-30 23-30s23 10 23 30v22c-4-3-6-8-6-14V44c-5-5-11-7-17-7s-12 2-17 7v14c0 6-2 11-6 14z" fill="${c}"/>`; // long
  case 2:return `<path d="M31 44c-2-14 8-23 19-23s21 9 19 23c-3-5-6-7-6-7s-5 3-13 3-13-3-13-3-3 2-6 7z" fill="${c}"/><circle cx="50" cy="17" r="7" fill="${c}"/>`; // bun
  case 3:return `<g fill="${c}">${[[34,34],[40,27],[48,24],[56,25],[63,30],[67,38],[33,42],[66,45]].map(([x,y])=>`<circle cx="${x}" cy="${y}" r="7"/>`).join('')}</g>`; // curly
  case 4:return `<path d="M29 41c1-12 10-19 21-19s20 7 21 19z" fill="${c}"/><path d="M27 41h46c0 3-2 5-5 5H32c-3 0-5-2-5-5z" fill="${c}" opacity=".85"/>`; // cap
  default:return `<path d="M32 40c2-11 9-16 18-16s16 5 18 16c-5-4-11-6-18-6s-13 2-18 6z" fill="${c}"/>`; // close crop
 }
}
export function avatarSVG(id){
 const i=Math.max(0,AVATAR_IDS.indexOf(id)),[sk,st,hc,sh,gl,bd]=PEOPLE[i],skin=SKIN[sk],h=HAIR[hc],shirt=SHIRT[sh];
 return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100"><defs><clipPath id="c"><circle cx="50" cy="50" r="50"/></clipPath></defs><g clip-path="url(#c)"><rect width="100" height="100" fill="${BG[i%BG.length]}"/>
<path d="M14 104c2-20 17-30 36-30s34 10 36 30z" fill="${shirt}"/><path d="M42 66h16v12c-3 3-13 3-16 0z" fill="${skin}"/><path d="M42 76c4 4 12 4 16 0l4 3c-6 6-18 6-24 0z" fill="#0002"/>
<ellipse cx="50" cy="48" rx="19" ry="22" fill="${skin}"/><ellipse cx="31.5" cy="50" rx="3.5" ry="5" fill="${skin}"/><ellipse cx="68.5" cy="50" rx="3.5" ry="5" fill="${skin}"/>
${hair(st,h)}<circle cx="43" cy="50" r="2.2" fill="#2a1d18"/><circle cx="57" cy="50" r="2.2" fill="#2a1d18"/><path d="M44 60c3 3 9 3 12 0" stroke="#7a3b2e" stroke-width="2" fill="none" stroke-linecap="round"/>
${bd?`<path d="M33 54c2 14 9 18 17 18s15-4 17-18c-3 6-9 9-17 9s-14-3-17-9z" fill="${h}" opacity=".9"/>`:''}${gl?`<g fill="none" stroke="#1b1b1b" stroke-width="1.8"><circle cx="43" cy="50" r="5.5"/><circle cx="57" cy="50" r="5.5"/><path d="M48.5 50h3"/></g>`:''}</g></svg>`;
}
export const avatarURL=id=>'data:image/svg+xml;charset=utf-8,'+encodeURIComponent(avatarSVG(id));
// Fill an element with a round avatar image (or the player's own photo).
export const validPhoto=p=>typeof p==='string'&&p.length<=200000&&/^data:image\/(jpeg|png|webp);base64,[A-Za-z0-9+/=]+$/.test(p);
export function setAvatar(el,{avatar,photo}={}){const img=document.createElement('img');img.className='avatar-img';img.alt='';img.src=validPhoto(photo)?photo:avatarURL(AVATAR_IDS.includes(avatar)?avatar:'p0');el.replaceChildren(img);}
