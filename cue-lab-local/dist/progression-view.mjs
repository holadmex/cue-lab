import {setAvatar,AVATAR_IDS} from './avatars.mjs';
import {bracketStages,weekActivity,currentDaily,dailyMatches,carbonActive,opponentMeta} from './progression.mjs';
import {gameNames,difficultyNames} from './games.mjs';
const el=(tag,cls,text)=>{const e=document.createElement(tag);if(cls)e.className=cls;if(text!==undefined)e.textContent=text;return e;};
export function ensurePortraits(t,profile){
 if(!t.portraits){
  const people=bracketStages(t)[0];t.portraits={};
  people.forEach((n,i)=>{
   if(i===0){t.portraits[n]={...profile};return;}
   const meta=opponentMeta(n);
   t.portraits[n]={avatar:meta?.avatar||AVATAR_IDS[(i+2)%AVATAR_IDS.length]};
  });
 }
}
export function renderBracket(root,t,trophy){
 root.replaceChildren();const stages=bracketStages(t),graph=el('div','cup-tree');root.append(graph);
 const svg=document.createElementNS('http://www.w3.org/2000/svg','svg');svg.setAttribute('viewBox','0 0 1000 300');svg.setAttribute('preserveAspectRatio','none');svg.setAttribute('aria-hidden','true');svg.classList.add('tree-links');graph.append(svg);
 const positions=[[{x:7,ys:[22,44,66,88]},{x:93,ys:[22,44,66,88]}],[{x:22,ys:[33,77]},{x:78,ys:[33,77]}],[{x:36,ys:[55]},{x:64,ys:[55]}]];
 const winners=stage=>t.history[stage]?.winners||t.history[stage]?.results?.map(v=>v.split(' beat ')[0])||[];
 const link=(x,y,tx,ty,on)=>{const p=document.createElementNS(svg.namespaceURI,'path');p.setAttribute('d',`M${x*10} ${y*3} H${(x+tx)*5} V${ty*3} H${tx*10}`);p.setAttribute('class',on?'advanced':'pending');svg.append(p);};
 const node=(name,x,y,won,lost,champion=false)=>{const n=el('div','tree-player'+(won?' winner':'')+(lost?' eliminated':'')+(champion?' champion-node':''));n.style.left=x+'%';n.style.top=y+'%';const avatar=el('span','tree-avatar');if(name)setAvatar(avatar,t.portraits?.[name]||{avatar:opponentMeta(name)?.avatar||AVATAR_IDS[2]});else avatar.textContent='?';n.append(avatar,el('span','tree-name',name||(champion?'Winner':'TBD')));if(won)n.append(el('span','tree-check','✓'));n.setAttribute('aria-label',`${name||'To be decided'}${won?', winner':lost?', eliminated':''}`);graph.append(n);return n;};
 for(let stage=0;stage<3;stage++)for(let side=0;side<2;side++){
 const pos=positions[stage][side],offset=side*pos.ys.length;
 const heading=el('span','tree-heading',['Quarter-final','Semi-final','Final'][stage]);heading.style.left=pos.x+'%';graph.append(heading);
 pos.ys.forEach((y,i)=>{const index=offset+i,name=stages[stage][index],winner=winners(stage)[Math.floor(index/2)],won=!!name&&name===winner,lost=!!name&&!!winner&&!won;node(name,pos.x,y,won,lost);
 if(stage<2){const target=positions[stage+1][side];link(pos.x+(side?-5:5),y,target.x+(side?5:-5),target.ys[Math.floor(i/2)],won);}else link(pos.x+(side?-5:5),y,side?55:45,55,won);
 });
 if(stage<2)for(let i=0;i<pos.ys.length;i+=2){const vs=el('span','tree-vs','VS');vs.style.left=pos.x+'%';vs.style.top=((pos.ys[i]+pos.ys[i+1])/2)+'%';graph.append(vs);}
 }
 const champion=winners(2)[0];const center=node(champion,50,55,!!champion,false,true);const cup=el('div','tree-cup'+(champion?' awarded':''));cup.innerHTML=trophy.replaceAll('id="tg"','id="treeCupGold"').replaceAll('url(#tg)','url(#treeCupGold)');cup.append(el('b','',champion?'CHAMPION':'THE CUP'));center.prepend(cup);
}

const flame='<svg viewBox="0 0 64 80" aria-hidden="true"><path d="M35 3c8 21-13 25-4 39 1-9 9-12 11-20 21 23 19 48-6 54C9 82-5 57 12 35c-1 13 4 15 7 16C12 28 34 27 35 3Z" fill="currentColor"/></svg>';
const medal='<svg viewBox="0 0 64 64" aria-hidden="true"><circle cx="32" cy="36" r="18" fill="#d9c498" stroke="#8f7746" stroke-width="3"/><path d="M22 6h20l-4 15H26Z" fill="#b39a68"/><path d="M32 25l3.2 6.8 7.5 1-5.5 5.2 1.4 7.5L32 41.8l-6.6 3.7 1.4-7.5-5.5-5.2 7.5-1Z" fill="#1b3a2e"/></svg>';
export function renderAchievements(root,p,trophy){
 root.replaceChildren();const week=weekActivity(p),done=week.filter(d=>d.done).length,days=currentDaily(p),titles=Object.values(p.titles).reduce((a,b)=>a+b,0);
 const layout=el('div','achievement-layout'),ring=el('section','streak-ring');ring.style.setProperty('--sweep',done/7*360+'deg');
 const center=el('div','streak-center');center.innerHTML=flame;center.append(el('strong','',days+'-day'),el('b','','streak'),el('small','',`${done} of 7 days this week`));ring.append(center);layout.append(ring);
 const activity=el('section','activity-cards'),calendar=el('div','week-card');calendar.append(el('h3','',`Today's matches: ${dailyMatches(p)}/5`));calendar.append(el('p','reward-status',carbonActive(p)?`Carbon cue ready · ${Math.ceil((p.carbonUntil-Date.now())/3600000)} hours remaining`:'Finish 1 match a day to keep your daily streak. Win 5 in a row (Intermediate/Pro/Online) or win a cup to unlock Carbon for 24h.'));const weekrow=el('div','week-days');
 week.forEach((d,i)=>{const cell=el('div',d.today?'today':'');cell.append(el('span',d.done?'day done':'day',d.done?'✓':d.today?'•':''),el('small','',['Mon','Tue','Wed','Thu','Fri','Sat','Sun'][i]));cell.title=d.done?'Streak day earned':d.future?'Upcoming':'No match recorded';weekrow.append(cell);});calendar.append(weekrow);activity.append(calendar);
 const stats=el('div','streak-stats');
 for(const [label,value] of [['Winning streak',p.winStreak],['Best win streak',p.bestWins||0],['Best daily streak',p.bestDaily+' days'],['Tournament titles',titles]]){
  const card=el(label==='Tournament titles'?'button':'div','stat-card');
  if(label==='Tournament titles'){card.type='button';card.setAttribute('aria-label',`View your ${titles} tournament titles`);card.onclick=()=>document.dispatchEvent(new Event('cue-lab-view-titles'));}
  card.append(el('span','',label==='Tournament titles'?'Tournament titles ›':label),el('strong','',String(value)));
  stats.append(card);
 }
 activity.append(stats);layout.append(activity);
 const shelf=el('section','trophy-shelf');shelf.append(el('h3','','Trophy shelf'));const badges=el('div','shelf-badges');
 const milestones=[
  ['First cup',titles>0,trophy],
  ['5-win streak',(p.bestWins||0)>=5,medal],
  ['7-day streak',(p.bestDaily||0)>=7,flame],
  ['Pro champion',Object.entries(p.titles).some(([k,v])=>k.endsWith(':hard')&&v>0),trophy],
 ];
 for(const [name,earned,artSvg] of milestones){
  const badge=el('div','shelf-badge'+(earned?' earned':' locked'));
  const art=el('div','badge-art');art.innerHTML=artSvg;art.append(el('span','badge-state',earned?'✓':'🔒'));
  badge.append(art,el('strong','',name),el('small','',earned?'Earned':'Locked'));badges.append(badge);
 }
 shelf.append(badges);layout.append(shelf);root.append(layout);
 const records=el('div','title-records');for(const [key,count] of Object.entries(p.titles)){const [game,level]=key.split(':');records.append(el('span','',`${gameNames[game]||game} · ${difficultyNames[level]||level}: ${count}`));}root.append(records);
}

export function renderTitles(root,p,trophy){
 root.replaceChildren();const total=Object.values(p.titles).reduce((a,b)=>a+b,0);
 root.append(el('p','',total?`${total} tournament ${total===1?'title':'titles'} won`:'Your first cup is waiting. Win a tournament to earn a title.'));
 for(const [key,count] of Object.entries(p.titles).filter(([,n])=>n>0)){const [game,level]=key.split(':'),card=el('section','title-card'),cup=el('span','title-cup');cup.innerHTML=trophy;const label=el('div','');label.append(el('h3','',gameNames[game]||game),el('p','',`${difficultyNames[level]||level} · ${count} ${count===1?'title':'titles'}`));card.append(cup,label);root.append(card);}
}
