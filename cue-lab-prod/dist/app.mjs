import {bankGuide} from './bank-window.mjs';
import {ensurePortraits,renderBracket,renderAchievements,renderTitles} from './progression-view.mjs';
import * as progress from './progression.mjs';
var activity=progress.load(localStorage);
import {CueSession} from './cue-access.mjs';
import {createRestore} from './restore.mjs';
import {mirrorBank} from './bank-geometry.mjs';
import {paintBall,paintShadow,ballColour,ballIconURL,poolColours} from './ball-render.mjs';
import {eightLike,difficultyNames,gameNames,makeRack,colourNames,snookerSpots,respotColours,inD} from './games.mjs';
import {contactBridge,aimHitAt,objectGuideLine,cueDeflectionLine,guideUntil,straightBankPath as bankLine} from './guide.mjs';
import {bankOutcome,pocketNames} from './bank-target.mjs';
import {createMatch,resolveShot,legalTargets,groupLabel} from './match.mjs';
import {AVATAR_IDS,setAvatar,avatarSVG} from './avatars.mjs';
import * as eco from './economy.mjs';
import * as store from './store.mjs';
import * as account from './auth.mjs';
import {OnlineLink,cleanState,validCode,normaliseCode,cleanName as cleanOnlineName} from './online.mjs';
// Cue unlocks, trials and ad pacing (see economy.mjs). var: used during start-up.
const cueSession=new CueSession();
var wallet;try{wallet=eco.loadWallet(localStorage);}catch{wallet=eco.newWallet();}
function saveWallet(){try{eco.saveWallet(localStorage,wallet);}catch{}}
// Purchases state (see the Purchases section). var: read during start-up.
var purchases=[];try{purchases=store.cleanOwned(JSON.parse(localStorage.getItem('cue-lab-purchases')||'[]'));}catch{}
var ownedGrants=store.grantsOf(purchases),purchaseNote=null,playPrices={};
var firstSeen=0;try{firstSeen=+localStorage.getItem('cue-lab-first-seen')||0;if(!(firstSeen>0)){firstSeen=Date.now();localStorage.setItem('cue-lab-first-seen',String(firstSeen));}}catch{firstSeen=Date.now();}
// The launch week counts from the app's install date on Android, so clearing data cannot restart it.
try{const installed=+window.CueLabNative?.firstInstallTime?.();if(installed>0&&installed<firstSeen)firstSeen=installed;}catch{}
import {initSound,unlockAudio,playShotEvent,playClockTick,playTurnCue,playCelebration,playConsolation,prepareCelebration,silenceTable,setAppHidden} from './sound.mjs';
import {dragAim,contactPlan,wrapAngle} from './coaching.mjs';
import {W,H,R,POOL_R,pockets,cushions,jawOutlines,pocketShape,pocketScale,cornerHole,sideHole,clamp,simulate,setTableProfile,powerToSpeed} from './physics.mjs';
const $=id=>document.getElementById(id),canvas=$('table');let ctx=canvas.getContext('2d');let S=3.8,OX=(1040-W*S)/2,OY=(550-H*S)/2;const colors=poolColours;let gameType='eight',boardSize='full',nextBreaker='human',beforeShotState=null,shotTime=0;try{boardSize=localStorage.getItem('cue-lab-size')||'full';nextBreaker=localStorage.getItem('cue-lab-next-breaker')||'human';}catch{}
let opponentName="Alex",pickingCoach=false,bankRouteCache=null;
let cloth="baize";try{cloth=localStorage.getItem("cue-lab-cloth")||"baize";}catch{}
const cloths={ivory:["#f1f7fb","#e6f0f7","#d2e3ef"],baize:["#398c42","#327c38","#25632d"],blue:["#277eaf","#236e9c","#195780"],red:["#9a2a32","#87232b","#6c1a21"]};
let match=null,thinking=false,planner=null,job=0,cpuTimer=0,bank=false;
let editing=false,selectedBall=null,charging=false,chargeStart=0,chargeOld=0,aimStart=null,aimInitial=0,strikeUntil=0,coachAngle=-2.6,showCorrection=false;
let cue,objects,angle=0,power=60,top=0,side=0,playing=false,prediction,display=null,shots=0,total=15,undo=null,drag=null,guide=true,measure=false,move=false,ring=40,raf=0,calcTimer=0;
const xy=(x,y)=>[OX+x*S,OY+y*S];// The match status already shows referee messages; never repeat them as a toast.
// Short wording for the status bar and pop-ups, so messages fit without "…".
const SHORT=[[/Time expired\. /g,'Time up · '],[/Wrong ball hit first/g,'Wrong ball first'],[/No object ball hit/g,'Missed'],[/Lowest ball must be hit first/g,'Wrong ball first'],[/No rail reached after contact|No rail after contact/g,'No rail'],[/Illegal break: four object balls must reach cushions|Break must reach four rails or pot/g,'Illegal break'],[/Cue ball beyond the break line/g,'Past the break line'],[/'s turn — ball in hand/g,' · ball in hand'],[/Your turn — ball in hand/g,'Your shot · ball in hand'],[/ — ball in hand/g,' · ball in hand'],[/ · ball in hand · ball in hand/g,' · ball in hand'],[/\. (?=\S)/g,' · '],[/\.$/,''],[/'s turn · ball in hand/g,' · ball in hand'],[/Time up · (Missed|No ball on hit)/g,'Time up'],[/Your turn · ball in hand/g,'Your shot · ball in hand'],[/ · (?!Your shot)([^·]+) · ball in hand behind the line/g,' · $1 · ball in hand'],[/(\d+) points to (.+?) · \2's turn/g,'$1 points to $2 · their turn'],[/Snookered behind nominated free ball/g,'Snookered by the free ball'],[/Cue ball outside the D/g,'White outside the D']];
// A long player name (over 10 letters) is shown by its first word in the header (the full name is on the player
// card beside it), so foul messages stay readable in the narrow header.
const headerName=n=>{const f=String(n).trim().split(/\s+/)[0];return f.length>10?f.slice(0,9)+'…':f;};
const shortText=s=>{let t=String(s??'');for(const [a,b] of SHORT)t=t.replace(a,b);for(const n of [match?.opponentName,match?.playerAName])if(n&&n.length>10)t=t.split(n).join(headerName(n));return t;};
const toast=s=>$('toast').textContent=(match&&s===match.message)||/^(Target: .*pull to)/.test(s)?'':shortText(s);
function active(){return objects.filter(b=>b.active!==false);}
function current(){return {cue:{...cue},objects:structuredClone(objects),angle,power,top,side,game:gameType};}
function sync(){$('emote').hidden=!duel()||!!match?.watch;if($('emote').hidden)$('emotePanel').hidden=true;canvas.setAttribute('aria-label',`Pool table. Cue ball at ${cue.x.toFixed(1)}, ${cue.y.toFixed(1)} cm. ${active().length} object balls remaining. Drag the cloth to aim.`);for(const [k,v] of Object.entries({power,top,side}))$(k).value=v;$('powerOut').textContent=Math.round(power)+'%';document.querySelector('.power-track').style.setProperty('--pull',charging?pullShare(power):0);for(const k of ['top','side'])$(k+'Out').textContent=(k==='top'?top:side).toFixed(2)+' cm';$('score').textContent=(total-active().length)+' / '+total;$('shots').textContent=shots;$('undo').disabled=!undo||playing||duel();drawSpin();syncMatch();}
// live (the stick or a ball moving): simulate only as far as the drawn guide needs (guideUntil), about five
// times less work, so aiming stays smooth; the full shot (Scratch label, bank guide, TCP) follows a moment
// after the movement stops. The bank guide and TCP always get the full shot.
function preview(live=false){clearTimeout(calcTimer);if(playing)return;const lite=live&&!measure,until=lite?(()=>{const scale=guideScale()*(mediumBoard()?.65:1),lvl=aimLevel();return guideUntil(OBJECT_LINE[lvl]*scale,DEFLECT_LINE[lvl]*scale,bank);})():null;
 prediction=simulate({...current(),track:true,until});prediction.aim=angle;refreshAimRef();aimRef.cueX=cue.x;aimRef.cueY=cue.y;
 if(lite&&prediction.partial)calcTimer=setTimeout(()=>preview(),150);syncBankTarget();sync();if(measure)refreshCoach();draw();}
// Coalesce drag/aim updates: at most one shot simulation per animation frame.
let lastFull=null; // the most recent full shot result (for the finish spot)
let previewFrame=0;function schedule(){if(previewFrame)return;previewFrame=requestAnimationFrame(()=>{previewFrame=0;preview(true);});}
function snapshot(){return {cue:{...cue},objects:structuredClone(objects),angle,power,top,side,shots,total,match:match?.solo?structuredClone(match):undefined};}
function newTable(kind){stopClock();toast('');gameType=kind==='empty'?'eight':kind==='snooker'?'snooker':kind==='nine'?'nine':kind==='uk'?'uk':'eight';setTableProfile(gameType);S=965.2/W;OX=(1040-W*S)/2;OY=(550-H*S)/2;applyBoardSize();measure=false;pickingCoach=false;showCorrection=false;tcpReview=tcpAim=tcpPending=null;$('spinPanel').hidden=$('measurePanel').hidden=true;$('measure').classList.remove('active');$('measure').setAttribute('aria-pressed','false');$('matchResult').close();cancelPlanning();match=null;document.body.classList.remove('in-match');setBank(false,false);cancelAnimationFrame(raf);playing=false;setLocked(false);undo=null;shots=0;top=side=0;cue={x:W*.23,y:H/2,id:0};objects=[];power=60;angle=0;editing=false;document.body.classList.remove('editing');$('creatorTray').hidden=true;move=false;$('move').classList.remove('active');$('move').setAttribute('aria-pressed','false');
 if(kind==='empty'){objects=[];total=0;power=40;$('mode').textContent='CLEAR TABLE';}
 else{const rack=makeRack(gameType);cue=rack.cue;objects=rack.objects;total=objects.length;$('mode').textContent=gameNames[gameType].toUpperCase()+' PRACTICE';match=createMatch('easy',gameType,'human');match.solo=true;match.ballInHand=false;match.message=gameType==='snooker'?'Break off · Red on':'Your break';}
 display=null;populateCoach();preview();if(kind==='empty')enterCreator();}
// Object-ball direction from the shot simulation, so the guide includes throw.
const POT_ANIM=.6;
// Centre and drawn radius of each pocket hole (matches the drop line in physics).
function holeCentre(i){const [px,py]=pockets[i],hole=cornerHole();if(px===W/2){const side=sideHole();return {x:px,y:py===0?-side.depth:H+side.depth,r:side.draw};}return {x:px===0?-hole.offset:W+hole.offset,y:py===0?-hole.offset:H+hole.offset,r:hole.draw};}
// A practice rack runs the same referee as 1 on 1 ("solo"): rules, what is on,
// fouls and nominations apply, but the table always comes back to the player.
const duel=()=>!!match&&!match.solo;
function soloOn(){if(match.game==='snooker')return match.phase==='red'?'Red on':match.phase==='colour'?(match.nomination?colourNames[match.nomination]+' on':'Colour on · nominate'):colourNames[match.clearance]+' on';if(match.game==='nine')return 'On: '+(legalTargets(match,objects)[0]??'—');return match.groups?'You are '+groupLabel(match.game,match.groups.human):'Open table';}
function soloReferee(){if(!match?.solo)return;const foul=match.foul,before=match.turn;match.turn='human';if(foul){match.freeBallAvailable=false;match.freeBall=null;}match.pushChoice=match.foulChoice=false;match.pushOutAvailable=false;match.pushOut=false;match.miss=false;
 if(match.game==='snooker'&&before!=='human'){match.nomination=null;match.freeBall=null;}
 const brk=match.game==='snooker'&&match.breakScore?` · break ${match.breakScore}`:'';
 if(match.winner){match.message=match.winner==='human'?(match.game==='snooker'?`Frame complete · ${match.scores.human} points`:'Rack cleared!'):`Rack lost${foul?': '+foul:''}`;return;}
 match.message=(foul?`Foul: ${foul}. `:'')+soloOn()+brk;}
const soloKind=g=>g==='eight'?'rack':g;
// Online: both phones build the same rack, shuffled from the game code.
function seededRandom(text){let h=2166136261;for(const ch of text){h^=ch.charCodeAt(0);h=Math.imul(h,16777619);}return ()=>{h=h+0x6D2B79F5|0;let t=Math.imul(h^h>>>15,1|h);t=t+Math.imul(t^t>>>7,61|t)^t;return((t^t>>>14)>>>0)/4294967296;};}
// Fine-tune a geometric aim (within ±1.5°) so the shot actually pots under the
// physics, which includes small cut and spin throw. Falls back to geometry.
function refineAim(base,ball,pocket){const state=current();for(let k=0;k<=60;k++){const a=base+(k%2?1:-1)*Math.ceil(k/2)*.05,r=simulate({...state,angle:a,record:false});if(r.end[0].active&&r.events.some(e=>e.type==='pot'&&e.ball===ball&&e.pocket===pocket))return a;}return base;}
// TCP: the contact point that actually pots under the physics (throw included),
// found by refining the geometric aim and reading where the cue ball meets the ball.
let correctionAngle=null;
// Object-ball guide: the simulated path from first contact, cut at the cue's
// length, the first cushion, another ball, or the pocket it drops into.
// Guide lengths are defined for a full-size snooker table (356.9 cm) and scale
// with the table in play, so a cue's guide looks the same on every table.
const SNOOKER_LENGTH=356.9,guideScale=(len=W)=>len/SNOOKER_LENGTH,GUIDE_WORD=['short','medium','long'];
function blendQuat(a,b,t){if(!a||!b)return a||b;const d=a[0]*b[0]+a[1]*b[1]+a[2]*b[2]+a[3]*b[3],sg=d<0?-1:1,q=a.map((v,i)=>v+(sg*b[i]-v)*t),n=Math.hypot(...q)||1;return q.map(v=>v/n);}
function circle(x,y,r,fill,stroke){ctx.beginPath();ctx.arc(x,y,r,0,Math.PI*2);if(fill){ctx.fillStyle=fill;ctx.fill();}if(stroke){ctx.strokeStyle=stroke;ctx.stroke();}}
function ballDraw(b,ghost=false){const [x,y]=xy(b.x,b.y),r=R*S;if(b.active===false){if(playing&&b.potTime!==undefined){const age=shotTime-b.potTime;if(age>=0&&age<POT_ANIM){
 // As in a real pocket: the ball runs into the cup, knocks against the far
 // leather and rattles to a stop, then drops out of sight.
 const h=holeCentre(b.pocket),dx=b.x-h.x,dy=b.y-h.y,d=Math.hypot(dx,dy)||1,ux=dx/d,uy=dy/d,room=Math.max(.3,h.r-R*.95);
 const entry=clamp(age/.07,0,1),reach=d+(room-d)*entry,swing=Math.exp(-4.5*age)*Math.cos(13*age),wob=Math.exp(-5*age)*Math.sin(17*age)*.35*room;
 const px=h.x+ux*reach*swing-uy*wob,py=h.y+uy*reach*swing+ux*wob,sink=clamp((age-.38)/(POT_ANIM-.38),0,1),[qx,qy]=xy(px,py),rr=r*(1-.3*sink);
 ctx.save();ctx.globalAlpha=1-sink;paintBall(ctx,b,qx,qy,rr,ballStyle());ctx.globalAlpha=(1-sink)*(.25+.5*sink);circle(qx,qy,rr,'#000');ctx.restore();}}return;}if(ghost){ctx.save();ctx.lineWidth=1.8;circle(x,y,r*.62,cloth==='ivory'?'#34494118':'#e7f4fa18',clothInk('#f4fbffbb'));circle(x,y,1.7,clothInk('#ffffffbb'));ctx.restore();return;}paintBall(ctx,b,x,y,r,ballStyle());if(cloth==='ivory'&&b.id===0){ctx.save();ctx.lineWidth=1;circle(x,y,r,null,'#655f5399');ctx.restore();}}
function ballStyle(g=gameType){return g==='snooker'?true:g==='uk'?'uk':false;}
function clothInk(color){if(cloth!=='ivory'||!/^#[0-9a-f]{6}([0-9a-f]{2})?$/i.test(color))return color;const c=[1,3,5].map(i=>parseInt(color.slice(i,i+2),16));return (.2126*c[0]+.7152*c[1]+.0722*c[2])>160?'#344941'+color.slice(7):color;}
function line(a,b,color,width=3){ctx.lineCap='round';ctx.lineJoin='round';ctx.strokeStyle=clothInk(color);ctx.lineWidth=width;ctx.beginPath();ctx.moveTo(...a);ctx.lineTo(...b);ctx.stroke();}
// Where the aim line ends (the first ball or cushion the white meets) depends only on the aim, never on the power or
// spin (user, 3 Dec 2026: the line suddenly got shorter when he set reverse; near a cushion the real shot's power and
// spin flipped it between 'stops at the cushion' and 'reaches the ball'). It comes from a fixed reference stroke
// (60%, centre ball), run only until the white meets something. The lines after contact still use the real shot.
let aimRef=null;
function aimRefUntil(){let start=null,dir=null;return (balls,events)=>{const w=balls[0];if(!start){start=[w.x,w.y];const v=Math.hypot(w.vx,w.vy);dir=v>1e-9?[w.vx/v,w.vy/v]:[1,0];}
 if(events.some(e=>e.type==='contact'&&e.balls.includes(0)))return true;if(!w.active||Math.hypot(w.vx,w.vy)<.1)return true;
 return Math.abs((w.x-start[0])*dir[1]-(w.y-start[1])*dir[0])>2.5;};}
function refreshAimRef(){aimRef=simulate({...current(),power:60,top:0,side:0,track:true,until:aimRefUntil()});aimRef.aim=angle;}
// Why the shot as played (current power and spin) doesn't reach the ball the steady aim line points at, or null when
// it does. Only from the full shot for exactly this aim and white position (the live preview may stop early).
function shotMisses(id){const r=prediction;if(!r||r.partial||r.aim!==angle||!r.startCue||Math.hypot(r.startCue.x-cue.x,r.startCue.y-cue.y)>.01)return null;
 const c=r.events.find(e=>e.type==='contact'&&e.balls.includes(0));if(c&&c.balls.includes(id))return null;
 if(c)return 'Hits another ball first';
 const t=r.events.find(e=>e.type==='scratch'&&(e.ball===0||e.ball==null))?.t,jaw=r.events.find(e=>e.type==='rail'&&e.ball===0&&e.jaw&&(t==null||e.t<=t));
 if(t!=null)return jaw?'Hits the jaw · scratch':'Goes in off · scratch';
 if(r.events.some(e=>e.type==='rail'&&e.ball===0&&e.jaw))return 'Hits the jaw first';
 if(r.events.some(e=>e.type==='rail'&&e.ball===0))return power<25?'Too soft · hits the cushion':top||side?'Spin takes it off line':'Hits the cushion first';
 return 'Too soft to reach';}
function aimHit(){if(!aimRef||aimRef.aim!==angle||aimRef.cueX!==cue.x||aimRef.cueY!==cue.y)return aimHitAt(cue,angle,active(),prediction);return aimHitAt(cue,angle,active(),aimRef);}
// Render at the phone's real pixel density; the 1040×550 layout is logical.
function renderQuality(){const b=canvas.getBoundingClientRect(),rot=matchMedia('(orientation:portrait)').matches,cw=rot?b.height:b.width,ch=rot?b.width:b.height,scale=Math.min(cw/1040,ch/550)||1;return clamp(Math.round(scale*(window.devicePixelRatio||1)*4)/4,1,3.5);}
let tableCache=null;
function tableLayer(q){const key=[q,cloth,gameType,W,H,S,OX,OY].join('|');if(tableCache?.key===key)return tableCache.canvas;const c=tableCache?.canvas||document.createElement('canvas');c.width=Math.round(1040*q);c.height=Math.round(550*q);const main=ctx;ctx=c.getContext('2d');ctx.setTransform(q,0,0,q,0,0);ctx.clearRect(0,0,1040,550);try{paintTable();}finally{ctx=main;}tableCache={key,canvas:c};return c;}
let clothNoise=null;
function noisePattern(){if(clothNoise)return clothNoise;const c=document.createElement('canvas');c.width=c.height=128;const g=c.getContext('2d'),img=g.createImageData(128,128);let seed=7;const rnd=()=>(seed=(seed*16807)%2147483647)/2147483647;for(let i=0;i<img.data.length;i+=4){const v=rnd()>.5?255:0;img.data[i]=img.data[i+1]=img.data[i+2]=v;img.data[i+3]=Math.floor(rnd()*14);}g.putImageData(img,0,0);clothNoise=c;return c;}
// Cushions use the cloth's own diagonal gradient, a fixed step darker, so the
// contrast between cushion and bed is the same at every pocket and corner.
// Capped at 255: brightening a light cloth (Snow) must still give a valid colour.
const shade=(hex,f)=>'#'+[1,3,5].map(i=>Math.min(255,Math.round(parseInt(hex.slice(i,i+2),16)*f)).toString(16).padStart(2,'0')).join('');
function paintTable(){
 const palette=cloths[cloth]||cloths.baize,TW=W*S,TH=H*S,k=pocketScale;
 const rail=ctx.createLinearGradient(OX,OY,OX+TW,OY+TH);rail.addColorStop(0,shade(palette[0],.8));rail.addColorStop(.5,shade(palette[1],.8));rail.addColorStop(1,shade(palette[2],.8));
 ctx.lineWidth=1;ctx.setLineDash([]);
 // Walnut frame with a soft drop shadow and a polished bevel.
 ctx.save();ctx.shadowBlur=22;ctx.shadowColor='#000b';ctx.shadowOffsetY=12;
 const wood=ctx.createLinearGradient(0,OY-34,0,OY+TH+34);wood.addColorStop(0,'#6b3f22');wood.addColorStop(.08,'#4a2a17');wood.addColorStop(.5,'#3b2113');wood.addColorStop(.92,'#4a2a17');wood.addColorStop(1,'#2a170c');
 ctx.fillStyle=wood;ctx.beginPath();ctx.roundRect(OX-34,OY-34,TW+68,TH+68,24);ctx.fill();ctx.restore();
 ctx.save();ctx.beginPath();ctx.roundRect(OX-34,OY-34,TW+68,TH+68,24);ctx.clip();ctx.globalAlpha=.18;ctx.strokeStyle='#1c0e06';
 let seed=11;const rnd=()=>(seed=(seed*16807)%2147483647)/2147483647;
 for(let n=0;n<46;n++){const y=OY-34+rnd()*(TH+68);ctx.lineWidth=.6+rnd()*1.4;ctx.beginPath();ctx.moveTo(OX-34,y);for(let x=OX-34;x<=OX+TW+34;x+=40)ctx.lineTo(x,y+Math.sin(x*.013+n)*2.2);ctx.stroke();}
 ctx.restore();
 ctx.lineWidth=2;ctx.strokeStyle='#a87a4f88';ctx.beginPath();ctx.roundRect(OX-33,OY-33,TW+66,TH+66,23);ctx.stroke();
 ctx.lineWidth=1.5;ctx.strokeStyle='#1a0d0688';ctx.beginPath();ctx.roundRect(OX-15,OY-15,TW+30,TH+30,5);ctx.stroke();
 // Cushion rubber band: cloth-covered, darker toward the wood.
 ctx.fillStyle=rail;ctx.fillRect(OX-14,OY-14,TW+28,TH+28);
 // Playing surface lit by a single lamp above the centre.
 const felt=ctx.createLinearGradient(OX,OY,OX+TW,OY+TH);felt.addColorStop(0,palette[0]);felt.addColorStop(.5,palette[1]);felt.addColorStop(1,palette[2]);ctx.fillStyle=felt;ctx.fillRect(OX,OY,TW,TH);
 const lamp=ctx.createRadialGradient(OX+TW/2,OY+TH/2,TH*.1,OX+TW/2,OY+TH/2,TW*.62);lamp.addColorStop(0,'rgba(255,255,240,.1)');lamp.addColorStop(.6,'rgba(255,255,240,.02)');lamp.addColorStop(1,'rgba(0,0,0,.1)');ctx.fillStyle=lamp;ctx.fillRect(OX,OY,TW,TH);
 ctx.save();ctx.fillStyle=ctx.createPattern(noisePattern(),'repeat');ctx.fillRect(OX-14,OY-14,TW+28,TH+28);ctx.restore();
 // Mother-of-pearl sights.
 const sight=(x,y)=>{const g=ctx.createRadialGradient(x-.6,y-.6,0,x,y,3);g.addColorStop(0,'#fffaf0');g.addColorStop(.6,'#e2d6bd');g.addColorStop(1,'#9c8b6c');ctx.fillStyle=g;ctx.beginPath();ctx.ellipse(x,y,3.2,2.2,0,0,Math.PI*2);ctx.fill();};
 for(let n=1;n<8;n++){if(n===4)continue;for(const y of [OY-24,OY+TH+24])sight(OX+n*TW/8,y);}for(let n=1;n<4;n++)for(const x of [OX-24,OX+TW+24])sight(x,OY+n*TH/4);
 // Head string, one quarter of the table length from the left cushion.
 line(xy(gameType==='snooker'?73.7:W/4,0),xy(gameType==='snooker'?73.7:W/4,H),'#d0e6df55',1.1);if(gameType==='snooker'){ctx.beginPath();ctx.arc(...xy(73.7,H/2),29.2*S,Math.PI/2,Math.PI*1.5);ctx.strokeStyle=clothInk('#d0e6df88');ctx.lineWidth=1.1;ctx.stroke();for(const p of Object.values(snookerSpots()))circle(...xy(p.x,p.y),1.6,clothInk('#dde8ddcc'));}
 const {cornerMouth:C,cornerBack:B,cornerDepth:D,sideHalf:M,sideBack:T,sideDepth:Q}=pocketShape;
 // Raised cushion strips sit behind the noses, leaving short cut facings.
 for(let [ax,ay,bx,by] of cushions){
  if(ay===by){ax-=.6*R;bx+=.6*R;}else if(ax===bx){ay-=.6*R;by+=.6*R;}
  ctx.fillStyle=rail;
  if(ay===by){const out=ay===0?-1:1;ctx.beginPath();ctx.moveTo(...xy(ax,ay));ctx.lineTo(...xy(bx,by));ctx.lineTo(...xy(bx+3,by+out*5));ctx.lineTo(...xy(ax-3,ay+out*5));ctx.closePath();ctx.fill();}
  else if(ax===bx){const out=ax===0?-1:1;ctx.beginPath();ctx.moveTo(...xy(ax,ay));ctx.lineTo(...xy(bx,by));ctx.lineTo(...xy(bx+out*5,by+3));ctx.lineTo(...xy(ax+out*5,ay-3));ctx.closePath();ctx.fill();}
 }
 for(const [px,py] of pockets){
  // Throat path in table coordinates: the same rounded jaw outline the balls hit.
  // 8 Ball Pool-style pockets (user, 2 Dec 2026): the cloth runs bright right up to the hole (no dark fade), the cushion
  // cut meets the hole edge, a chrome plate frames each corner hole, and a thin lit rim shows the hole's table edge.
  const middle=px===W/2,hole=cornerHole(),hx=middle?0:-hole.offset*S,hy=middle?-Q*.9*S:-hole.offset*S,hr=(middle?sideHole().draw:hole.draw)*S;
  ctx.save();ctx.translate(...xy(px,py));ctx.scale(px===W?-1:1,py===H?-1:1);
  // Rim plate in the board's own colour, on the wood only (it never covers the cushion or the cloth).
  {const band=14,m=hr+1.7*S,plate=ctx.createLinearGradient(hx-m,hy-m,hx+m,hy+m);plate.addColorStop(0,shade(palette[0],1.25));plate.addColorStop(.45,shade(palette[1],.85));plate.addColorStop(1,shade(palette[2],.55));
   ctx.save();ctx.beginPath();if(middle)ctx.rect(-200,-200,400,200-band);else{ctx.rect(-200,-200,200-band,400);ctx.rect(-band,-200,400,200-band);}ctx.clip();
   ctx.shadowColor='#0009';ctx.shadowBlur=6;ctx.beginPath();if(middle){ctx.arc(hx,hy,m,Math.PI,0);ctx.lineTo(hx+m,0);ctx.lineTo(hx-m,0);}else{const L=hx-m,rad=m*.9;ctx.moveTo(hx+m,0);ctx.lineTo(hx+m,L+rad*.3);ctx.arcTo(hx+m,L,hx+m-rad*.3,L,rad*.3);ctx.lineTo(L+rad,L);ctx.arcTo(L,L,L,L+rad,rad);ctx.lineTo(L,hy+m-rad*.3);ctx.arcTo(L,hy+m,L+rad*.3,hy+m,rad*.3);ctx.lineTo(0,hy+m);ctx.lineTo(0,0);}ctx.closePath();ctx.fillStyle=plate;ctx.fill();ctx.restore();}
  ctx.restore();
  // Throat: the same jaw outline the balls hit, in the cloth colour.
  {const outline=jawOutlines.find(o=>o.pocket===pockets.findIndex(p=>p[0]===px&&p[1]===py));ctx.beginPath();(outline?.points||[]).forEach(([x,y],i)=>{const [X,Y]=xy(x,y);i?ctx.lineTo(X,Y):ctx.moveTo(X,Y);});ctx.closePath();ctx.fillStyle=felt;ctx.fill();ctx.fillStyle=lamp;ctx.fill();ctx.fillStyle=ctx.createPattern(noisePattern(),'repeat');ctx.fill();} // same lamp light and cloth texture as the bed, so the mouth matches
  ctx.save();ctx.translate(...xy(px,py));ctx.scale(px===W?-1:1,py===H?-1:1);
  const well=ctx.createRadialGradient(hx-hr*.25,hy-hr*.25,1,hx,hy,hr);well.addColorStop(0,'#000');well.addColorStop(.72,'#050404');well.addColorStop(1,'#2b1a12');
  ctx.beginPath();ctx.arc(hx,hy,hr,0,Math.PI*2);ctx.fillStyle=well;ctx.fill();
  // Back rubber (snooker-table style): the cushion rubber carries on round the back of the hole, from one jaw cut to
  // the other, cloth-covered in the cushion colour, lit on its inner edge.
  {const w=1.15*S,r0=hr+w*.5,from=middle?Math.PI*.93:Math.PI*.6,to=middle?Math.PI*2.07:Math.PI*1.9;
   const band=ctx.createRadialGradient(hx,hy,hr,hx,hy,hr+w);band.addColorStop(0,shade(palette[1],.95));band.addColorStop(.55,shade(palette[1],.78));band.addColorStop(1,shade(palette[2],.55));
   ctx.save();ctx.lineCap='round';ctx.beginPath();ctx.arc(hx,hy,r0,from,to);ctx.strokeStyle=band;ctx.lineWidth=w;ctx.stroke();
   ctx.beginPath();ctx.arc(hx,hy,hr+.4,from,to);ctx.strokeStyle='#ffffff55';ctx.lineWidth=1;ctx.stroke();
   ctx.beginPath();ctx.arc(hx,hy,hr+w,from,to);ctx.strokeStyle='#0000004d';ctx.lineWidth=1;ctx.stroke();
   // the rubber's shadow falling into the hole
   const sh=ctx.createRadialGradient(hx,hy,hr*.55,hx,hy,hr);sh.addColorStop(0,'#0000');sh.addColorStop(1,'#000a');ctx.beginPath();ctx.arc(hx,hy,hr,from,to);ctx.arc(hx,hy,hr*.55,to,from,true);ctx.closePath();ctx.fillStyle=sh;ctx.fill();ctx.restore();}
  ctx.restore();
 }
 // Cushion noses: a dark crease with a fine highlight; the pocket cuts (angled jaw segments) get a soft lit edge instead.
 for(const [ax,ay,bx,by] of cushions){if(ax!==bx&&ay!==by){line(xy(ax,ay),xy(bx,by),'#0000002a',2);line(xy(ax,ay),xy(bx,by),'#b2e9b766',1.2);}else{line(xy(ax,ay),xy(bx,by),'#00000055',3.2);line(xy(ax,ay),xy(bx,by),'#ffffff2a',.9);}}
}
function draw(){const q=renderQuality(),cw=Math.round(1040*q);if(canvas.width!==cw){canvas.width=cw;canvas.height=Math.round(550*q);}ctx.setTransform(q,0,0,q,0,0);ctx.clearRect(0,0,1040,550);ctx.lineWidth=1;ctx.setLineDash([]);ctx.drawImage(tableLayer(q),0,0,1040,550);
 ctx.save();ctx.beginPath();ctx.rect(OX-30,OY-30,W*S+60,H*S+60);ctx.clip();
 if(!playing&&!display){
 let missNote=null;
 const end=aimHit();if(guide&&!end.none){
 const illegal=!!(match&&!match.pushOut&&end.hit&&!legalTargets(match,objects).includes(end.hit.id));
 // The cue's aim level limits how far the guide reaches; beyond it there is
 // no ghost ball or object/cue-ball lines.
 const lvl=aimLevel(),reach=AIM_REACH[lvl],dist=Math.hypot(end.x-cue.x,end.y-cue.y),short=dist>reach,tip=short?{x:cue.x+(end.x-cue.x)*reach/dist,y:cue.y+(end.y-cue.y)*reach/dist}:end;
 {const col=illegal&&!short?'#ff3b3b':'#f2f8fbbb',lw=illegal&&!short?4.5:3.4;
 line(xy(cue.x,cue.y),xy(tip.x,tip.y),col,lw);
 // The line ends like the front of the cue in use: the same width as the line, a short piece of that cue's
 // shaft, the cream ferrule and that cue's tip (all red on a wrong ball).
 {const [x1,y1]=xy(cue.x,cue.y),[x2,y2]=xy(tip.x,tip.y),L=Math.hypot(x2-x1,y2-y1);if(L>R*S*2.5){const k=cueSkin(),bad=illegal&&!short,t=Math.min(L*.35,R*S*1.3),ux=(x2-x1)/L,uy=(y2-y1)/L,at=f=>[x2-ux*t*(1-f),y2-uy*t*(1-f)];
  line(at(0),at(.55),bad?'#ff3b3b':k.shaft[1],lw);line(at(.55),at(.8),bad?'#ff3b3b':'#e4e2d8',lw);line(at(.8),[x2,y2],bad?'#ff3b3b':k.tip,lw);}}}
 // The aim line stays steady (it comes from a fixed reference stroke), so it can't show that the shot actually
 // played misses: too soft to reach, a pocket jaw or cushion in the way, or spin/power taking the white elsewhere
 // (ChatGPT's review, 4 Dec 2026). Once the full shot is known, a miss is flagged here instead of moving the line.
 const realMiss=!short&&!illegal&&end.hit?shotMisses(end.hit.id):null;
 // The aim line reaches the object ball: a short brass connector from the white's centre at impact to the ball's
 // surface (red on a wrong ball; dashed and pale red with the reason when the real shot misses it).
 {const bridge=!short?contactBridge(end):null;if(bridge){const col=illegal?'#ff3b3b':realMiss?'#ff9b8a':'#e7c77d';if(realMiss)ctx.setLineDash([3,4]);line(xy(...bridge.from),xy(...bridge.to),col,3.4);ctx.setLineDash([]);circle(...xy(...bridge.to),2.6,col,null);}}
 missNote=realMiss;
 // The reason sits beside the end of the aim line on the open side (towards the middle of the table), clear of the ball.
 if(realMiss){const [ex,ey]=xy(end.x,end.y),[cx,cy]=xy(cue.x,cue.y),[mx,my]=xy(W/2,H/2);let ux=ex-cx,uy=ey-cy;const ul=Math.hypot(ux,uy)||1;ux/=ul;uy/=ul;let nx=-uy,ny=ux;if(nx*(mx-ex)+ny*(my-ey)<0){nx=-nx;ny=-ny;}
  ctx.save();ctx.font='600 11px system-ui,sans-serif';ctx.textAlign='center';ctx.textBaseline='middle';const tw=ctx.measureText(realMiss).width+14;
  const lx=clamp(ex+nx*(R*S+16)-ux*(tw/2+4)*Math.abs(ny),OX+tw/2+4,OX+W*S-tw/2-4),ly=clamp(ey+ny*(R*S+16),OY+14,OY+H*S-14);ctx.fillStyle='#0b1410d9';ctx.beginPath();ctx.roundRect(lx-tw/2,ly-10,tw,20,10);ctx.fill();ctx.fillStyle='#ff9b8a';ctx.fillText(realMiss,lx,ly);ctx.restore();}
 // No ghost-ball ring: the aim line simply ends where the white meets the ball or the cushion (user's choice).
 if(short){}else if(illegal){
 circle(...xy(end.hit.x,end.hit.y),R*S+5,null,'#ff3b3b');
 const contact={x:(end.x+end.hit.x)/2,y:(end.y+end.hit.y)/2};circle(...xy(contact.x,contact.y),5,'#ff3b3b','#fff');
 line(xy(end.x-2.6,end.y-2.6),xy(end.x+2.6,end.y+2.6),'#ff3b3b',3.6);line(xy(end.x-2.6,end.y+2.6),xy(end.x+2.6,end.y-2.6),'#ff3b3b',3.6);
 }else if(end.hit&&!realMiss){const scale=guideScale()*(mediumBoard()?.65:1),g=objectGuideLine(prediction,end.hit,end,OBJECT_LINE[lvl]*scale,angle);
 // A pot: the line carries on from where it reaches the pocket into the middle of that pocket's hole, so it is
 // seen going in (user: it must not stop at the rim). Only when the line really ends where the ball drops.
 // Also while the stick is moving (the live preview already holds the pot): otherwise a ball sitting in the mouth
 // showed a 0-2 unit line that grew into the hole only once aiming stopped, so the line blinked (user, 2 Dec 2026).
 {const pot=g.points.length>=1&&prediction?prediction.events.find(e=>e.type==='pot'&&e.ball===end.hit.id):null,last=g.points.at(-1);
  // Straight on in the line's own direction (no bend), as far as level with the hole's centre; a line with no
  // length of its own (ball already at the drop point) goes on in the direction the ball is struck.
  if(pot&&Math.hypot(last[0]-pot.bx,last[1]-pot.by)<3*R){const h=holeCentre(pot.pocket),a=g.points.length>1?g.points.at(-2):last;let ux=last[0]-a[0],uy=last[1]-a[1],ul=Math.hypot(ux,uy);
   if(ul<.5){ux=end.hit.x-end.x;uy=end.hit.y-end.y;ul=Math.hypot(ux,uy);}
   if(ul>1e-6){const t=((h.x-last[0])*ux+(h.y-last[1])*uy)/ul;if(t>0)g.points=[...g.points.slice(0,-1),...(g.points.length>1?[]:[last]),[last[0]+ux/ul*t,last[1]+uy/ul*t]];}}}
 if(g.points.length>1){ctx.lineCap=ctx.lineJoin='round';ctx.strokeStyle=clothInk('#fff0cf');ctx.lineWidth=3.1;ctx.beginPath();g.points.forEach((q,k)=>k?ctx.lineTo(...xy(...q)):ctx.moveTo(...xy(...q)));ctx.stroke();}
 // The white's own line after the impact; hidden when it just follows on along the aim line.
 const w=cueDeflectionLine(prediction,end,end.hit,angle,DEFLECT_LINE[lvl]*scale);if(w){const ux=w.at(-1)[0]-w.at(-2)[0],uy=w.at(-1)[1]-w.at(-2)[1],ul=Math.hypot(ux,uy)||1,a=angle*Math.PI/180;if(w.length>2||(ux*Math.cos(a)+uy*Math.sin(a))/ul<Math.cos(5*Math.PI/180))for(let i=1;i<w.length;i++)line(xy(...w[i-1]),xy(...w[i]),'#e3f2ffbb',2.6);}}}

 // Where the white finishes (a faint white ball), or Scratch if it goes in. Drawn from the full shot only, so it
 // appears when the stick stops turning instead of jumping about while it moves (the live guide stops early).
 // While the stick turns (short live calculation) the last full result's finish spot stays on screen until the new
 // one arrives (user: it flashed on and off), then moves there.
 if(prediction&&!prediction.partial)lastFull=prediction;
 if(guide&&lastFull&&!playing&&Math.hypot(lastFull.startCue.x-cue.x,lastFull.startCue.y-cue.y)<.01){const b=lastFull.end[0];
  // Out of date while the new shot is worked out (aim, power or spin changed): faded, never shown as current
  // (ChatGPT's review, 4 Dec 2026), and not removed, so it doesn't flash on and off.
  ctx.save();if(lastFull!==prediction)ctx.globalAlpha=.35;if(b.active&&Math.hypot(b.x-cue.x,b.y-cue.y)>2*R){ballDraw({...b,id:0},true);}else if(!b.active&&!missNote?.includes('scratch')){ctx.fillStyle='#ffb7a6';ctx.font='12px system-ui';ctx.textAlign='center';ctx.fillText('Cue ball foul',...xy(clamp(end.x,12,W-12),end.y+10<=H-3?end.y+10:end.y-7));}ctx.restore();}
 }
 
 {const r=R*S;for(const b of display??[cue,...objects])if(b.active!==false)paintShadow(ctx,...xy(b.x,b.y),r);}(display??[cue,...objects]).forEach(b=>{ballDraw(b);if(editing&&!playing&&b.id===selectedBall){ctx.lineWidth=2;circle(...xy(b.x,b.y),R*S+5,null,'#f4d288');}});if(measure&&!bank)drawCoachMarkers();if(bank&&!playing&&!(editing&&drag&&drag!=='aim')&&prediction&&(!duel()||personToPlay()))drawBankPaths();ctx.restore();
 drawCue();

 // The hand holding the white: shown still on the white with ball in hand, gone as soon as the player starts
 // dragging the white (user, 2026-11-29).
 if(move&&drag!==cue&&!playing){ctx.save();if(match?.placement==='head'){ctx.fillStyle='#ffffff10';ctx.fillRect(OX,OY,W/4*S,H*S);}const [x,y]=xy(cue.x,cue.y);drawHandBadge(x,y);ctx.restore();}
}
// The hand cups the white and follows its table position throughout placement.
function drawHandBadge(x,y){const r=R*S;ctx.save();ctx.translate(x,y);
 // Always the same way up: the hand stays still on the white until the player drags it.
 ctx.scale(r,r);ctx.lineCap=ctx.lineJoin='round';
 const skin=ctx.createLinearGradient(-1,-1,2,2);skin.addColorStop(0,'#ecc49a');skin.addColorStop(.55,'#c99365');skin.addColorStop(1,'#98603f');
 const path=(d,fill=skin)=>{const p=new Path2D(d);ctx.fillStyle=fill;ctx.strokeStyle='#62432c';ctx.lineWidth=.065;ctx.fill(p);ctx.stroke(p);};
 ctx.shadowColor='#0007';ctx.shadowBlur=r*.3;
 // Palm and wrist cradle the lower-right side, with a forest-green cuff.
 path('M .75 .25 C 1.45 -.12 1.98 .23 1.97 .95 C 1.95 1.48 1.42 1.75 1.25 2.12 L .35 2.12 C .15 1.71 -.35 1.47 -.46 1.02 C -.54 .68 -.22 .44 .07 .62 L .5 1.02 Z');
 path('M .33 1.94 L 1.35 1.94 L 1.55 2.67 L .25 2.67 Z','#234b3d');
 ctx.shadowBlur=0;ctx.strokeStyle='#b39a68';ctx.lineWidth=.1;ctx.beginPath();ctx.moveTo(.34,2.08);ctx.lineTo(1.38,2.08);ctx.stroke();
 // Curled fingertips wrap around the right rim; the thumb grips the left.
 for(const [yy,xx] of [[-.78,.74],[-.38,.99],[.04,1.08],[.44,.98]]){
 path(`M ${xx+.45} ${yy+.32} C ${xx+.75} ${yy+.2} ${xx+.65} ${yy-.12} ${xx+.34} ${yy-.16} L ${xx-.05} ${yy-.16} C ${xx-.31} ${yy-.15} ${xx-.32} ${yy+.13} ${xx-.08} ${yy+.2} Z`);
 ctx.strokeStyle='#f5d7b6';ctx.lineWidth=.045;ctx.beginPath();ctx.moveTo(xx-.02,yy-.08);ctx.lineTo(xx+.2,yy-.08);ctx.stroke();}
 path('M -.25 1.42 C -.69 1.2 -1.12 .72 -1.12 .23 C -1.12 -.02 -.82 -.12 -.69 .11 L -.5 .53 C -.23 .72 .16 .77 .24 1.02 C .35 1.3 .05 1.52 -.25 1.42 Z');
 ctx.restore();}
function drawCue(){
 const overlay=$('cueOverlay'),arena=document.querySelector('.arena'),area=document.querySelector('.table-area');
 const dpr=window.devicePixelRatio||1,ow=Math.round(arena.clientWidth*dpr),oh=Math.round(arena.clientHeight*dpr);if(overlay.width!==ow||overlay.height!==oh){overlay.width=ow;overlay.height=oh;}
 const ctx=overlay.getContext('2d'),scale=Math.min(area.clientWidth/1040,area.clientHeight/550);ctx.setTransform(dpr,0,0,dpr,0,0);ctx.clearRect(0,0,arena.clientWidth,arena.clientHeight);
 ctx.translate(area.offsetLeft+(area.clientWidth-1040*scale)/2,area.offsetTop+(area.clientHeight-550*scale)/2);ctx.scale(scale,scale);
 if((!playing&&!display)||performance.now()<strikeUntil){const a=angle*Math.PI/180,[x,y]=xy(cue.x,cue.y),back=playing?R*S+3+Math.max(0,(strikeUntil-performance.now())/120)*24:R*S+5+(charging||remotePull?pullShare(power)*.24*W*S*pullK:0);ctx.save();ctx.translate(x,y);ctx.rotate(a);const k=cueSkin(),shaft=ctx.createLinearGradient(0,-5,0,5);shaft.addColorStop(0,k.shaft[0]);shaft.addColorStop(.5,k.shaft[1]);shaft.addColorStop(1,k.shaft[2]);ctx.fillStyle=shaft;ctx.beginPath();ctx.moveTo(-back,-2);ctx.lineTo(-back-420,-5.5);ctx.lineTo(-back-420,5.5);ctx.lineTo(-back,2);ctx.closePath();ctx.fill();ctx.fillStyle=k.butt;ctx.fillRect(-back-417,-5.2,140,10.4);ctx.fillStyle=k.ring;for(const offset of [270,274,410])ctx.fillRect(-back-offset,-5,2,10);ctx.fillStyle='#e4e2d8';ctx.fillRect(-back-9,-2.2,7,4.4);ctx.fillStyle=k.tip;ctx.fillRect(-back-2,-2.3,3,4.6);ctx.restore();}
}
function drawSpin(){for(const id of ['spin','miniSpin']){const c=$(id).getContext('2d'),size=$(id).width,m=size/2,r=size*.42;c.clearRect(0,0,size,size);const g=c.createRadialGradient(m-r*.3,m-r*.4,2,m,m,r);g.addColorStop(0,'#fff');g.addColorStop(.65,'#e6edf0');g.addColorStop(1,'#9baebf');c.fillStyle=g;c.beginPath();c.arc(m,m,r,0,Math.PI*2);c.fill();c.strokeStyle='#8195a855';c.setLineDash([3,4]);c.beginPath();c.moveTo(m-r,m);c.lineTo(m+r,m);c.moveTo(m,m-r);c.lineTo(m,m+r);c.stroke();c.setLineDash([]);const x=m+side/R*r,y=m-top/R*r;c.fillStyle='#e44f43';c.strokeStyle='#fff';c.lineWidth=2;c.beginPath();c.arc(x,y,size*.035,0,Math.PI*2);c.fill();c.stroke();}}
function coordinates(e,el){const b=el.getBoundingClientRect(),rot=matchMedia('(orientation:portrait)').matches;return rot?{x:(e.clientY-b.top)/b.height*el.width,y:(b.right-e.clientX)/b.width*el.height}:{x:(e.clientX-b.left)/b.width*el.width,y:(e.clientY-b.top)/b.height*el.height};}
function tablePoint(e){const b=canvas.getBoundingClientRect(),rot=matchMedia('(orientation:portrait)').matches;const cw=rot?b.height:b.width,ch=rot?b.width:b.height,scale=Math.min(cw/1040,ch/550);const px=rot?e.clientY-b.top:e.clientX-b.left,py=rot?b.right-e.clientX:e.clientY-b.top;return{x:((px-(cw-1040*scale)/2)/scale-OX)/S,y:((py-(ch-550*scale)/2)/scale-OY)/S};}
function setSpin(t,s){const length=Math.hypot(t,s),f=length>2?2/length:1;top=Math.round(t*f*100)/100;side=Math.round(s*f*100)/100;schedule();}
let placementGrab=null;
let spinDrag=false;$('spin').onpointerdown=e=>{spinDrag=true;$('spin').setPointerCapture(e.pointerId);spinMove(e);};function spinMove(e){if(!spinDrag||inputBlocked())return;const p=coordinates(e,$('spin'));setSpin((130-p.y)/(260*.42)*R,(p.x-130)/(260*.42)*R);}$('spin').onpointermove=spinMove;$('spin').onpointerup=$('spin').onpointercancel=()=>spinDrag=false;
canvas.onpointerdown=e=>{if(inputBlocked()||charging)return;placementGrab=null;const p=tablePoint(e);if(measure&&!editing&&!move&&(!duel()||!inputBlocked())){const chosen=active().find(b=>Math.hypot(p.x-b.x,p.y-b.y)<R*2);if(chosen){$('coachBall').value=chosen.id;toast('');pickingCoach=false;if(tcpReview?.id!==chosen.id)tcpDefault(chosen);$('measurePanel').hidden=false;refreshCoach();placeSpinPanel($('measurePanel'));draw();return;}}// Off the cloth (cushions, wood, the space round the board): the finger turns the stick, never picks up a ball.
if(p.x<0||p.x>W||p.y<0||p.y>H){drag='aim';aimStart=p;aimInitial=angle;aimPx={x:e.clientX,y:e.clientY};aimDir=0;canvas.setPointerCapture(e.pointerId);return;}
 if(editing){drag=[cue,...active()].find(b=>Math.hypot(p.x-b.x,p.y-b.y)<Math.max(10,R*1.8));selectedBall=drag?.id??null;$('removeBall').disabled=!selectedBall;if(!drag){drag='aim';aimStart=p;aimInitial=angle;aimPx={x:e.clientX,y:e.clientY};aimDir=0;}}
 else if(move){drag=Math.hypot(p.x-cue.x,p.y-cue.y)<12?cue:'aim';if(drag===cue)placementGrab={x:p.x-cue.x,y:p.y-cue.y};if(drag==='aim'){aimStart=p;aimInitial=angle;aimPx={x:e.clientX,y:e.clientY};aimDir=0;}}
 else{drag=!duel()?[cue,...active()].find(b=>Math.hypot(p.x-b.x,p.y-b.y)<R*1.6):null;if(!drag){drag='aim';aimStart=p;aimInitial=angle;aimPx={x:e.clientX,y:e.clientY};aimDir=0;}}
 if(!drag)return;canvas.setPointerCapture(e.pointerId);draw();};
function pointerMove(e){if(!drag||inputBlocked()||charging)return;const p=tablePoint(e);if(placementGrab&&drag===cue){p.x-=placementGrab.x;p.y-=placementGrab.y;}// With the bank guide on the stick turns more slowly (0.35x the finger): the banked line magnifies every degree.
 if(drag==='aim'){
  // Touch jitter (user, 3 Dec 2026: the line shakes, leaping back and forth while adjusting bit by bit): a resting
  // finger reports sub-pixel moves back and forth. Moves under 1 CSS px wait until the finger has really moved, and
  // a small turn back the other way needs 2.5 px. Real moves turn the stick exactly as before (same rate).
  const mx=e.clientX-(aimPx?.x??e.clientX),my=e.clientY-(aimPx?.y??e.clientY),moved=Math.hypot(mx,my),next=dragAim(aimStart,p,cue,aimInitial,bank?.35:.75),turn=wrapAngle(next-aimInitial);
  if(aimPx&&(moved<1||(aimDir&&Math.sign(turn)===-aimDir&&moved<2.5))){schedule();return;}
  if(Math.abs(turn)>1e-6)aimDir=Math.sign(turn);angle=next;aimStart=p;aimInitial=angle;aimPx={x:e.clientX,y:e.clientY};}else{const x=clamp(p.x,R+.15,drag===cue&&match?.placement==='head'?W/4:W-R-.15),y=clamp(p.y,R+.15,H-R-.15);if((!match||match.game!=='snooker'||!match.ballInHand||inD({x,y}))&&[cue,...active()].every(b=>b===drag||Math.hypot(b.x-x,b.y-y)>2*R+.1)){drag.x=x;drag.y=y;}}schedule();}
// A finger on the empty space around the table (the medium board leaves a margin round it) turns the stick
// just as it does on the table's own edge: the touch is handed to the table, which then keeps the pointer.
{const arena=document.querySelector('.arena'),area=document.querySelector('.table-area');arena.addEventListener('pointerdown',e=>{if(e.target!==arena&&e.target!==area)return;canvas.onpointerdown(e);});}
let aimPx=null,aimDir=0;
canvas.onpointermove=pointerMove;canvas.onpointerup=canvas.onpointercancel=()=>{drag=null;placementGrab=null;aimStart=null;aimPx=null;aimDir=0;if(!playing)preview();};
// Pull and release, measured against 8 Ball Pool (Creator mode, 2 Dec 2026): a pull of a share f of the power bar
// sends the ball as far as it goes there. Ball speed grows as f^1.35 (gentle at the bottom, full at the top), so
// slow shots are easy to judge; 100% is unchanged (the break). Power moves in steps of 0.1%.
function pullPower(f){const v=powerToSpeed(100)*Math.pow(f,1.35);return Math.round((-6+Math.sqrt(36+.14*v))/.07*10)/10;}
// How far back the cue is drawn for a power: in 8 Ball Pool the cue follows the finger, up to about a quarter of the
// table length at full pull.
function pullShare(p){return Math.pow(powerToSpeed(Math.max(0,p))/powerToSpeed(100),1/1.35);}
const pullY=e=>matchMedia('(orientation:portrait)').matches?-e.clientX:e.clientY;
$('power').onkeydown=e=>{if(e.key==='Enter'||e.key===' '){e.preventDefault();$('shoot').click();}};
$('power').onpointerdown=e=>{if(inputBlocked())return;e.preventDefault();charging=true;chargeStart=pullY(e);chargeOld=power;power=0;$('power').setPointerCapture(e.pointerId);$('power').classList.add('charging');schedule();};
$('power').onpointermove=e=>{if(!charging)return;e.preventDefault();const r=$('power').getBoundingClientRect(),length=matchMedia('(orientation:portrait)').matches?r.width:r.height;power=pullPower(clamp((pullY(e)-chargeStart)/(length*.8),0,1));schedule();};
$('power').onpointerup=e=>{if(!charging)return;e.preventDefault();charging=false;$('power').classList.remove('charging');if(power>=2)$('shoot').click();else{power=chargeOld;preview();toast('Shot cancelled.');}};
$('power').onpointercancel=()=>{if(charging){charging=false;power=chargeOld;$('power').classList.remove('charging');preview();}};
$('power').oninput=()=>{if(!charging){power=+$('power').value;schedule();}};$('top').oninput=()=>setSpin(+$('top').value,side);$('side').oninput=()=>setSpin(top,+$('side').value);$('center').onclick=()=>setSpin(0,0);
$('spinButton').onclick=()=>{$('bankPanel').hidden=true;$('spinPanel').hidden=!$('spinPanel').hidden;if(!$('spinPanel').hidden)placeSpinPanel();$('measurePanel').hidden=true;};$('closeSpin').onclick=()=>$('spinPanel').hidden=true;
// Reactions: the REACT button opens a panel of emojis; the chosen one flares up across the table (online, it shows
// on the friend's screen too, with the sender's name).
// like, happy, sad, love, laugh, wow, applause, angry
const EMOTES=['👍','😀','😢','❤️','😂','😮','👏','😡'];let emoteAt=0;
function showEmote(i,who=''){const e=EMOTES[i];if(!e)return;const fx=$('emoteFx');
 // A short stream from one spot near the bottom (yours on the right, your friend's on the left), like a meeting reaction.
 // Along the side edge beside the table (yours on the right, your friend's on the left), drifting only a little.
 const tb=document.querySelector('.table-area').getBoundingClientRect(),ar=document.querySelector('.arena').getBoundingClientRect(),edge=who?(tb.left-ar.left)/ar.width*100:(tb.right-ar.left)/ar.width*100,x=Math.max(4,Math.min(96,edge+(who?-2.5:2.5)));
 for(let k=0;k<4;k++){const b=document.createElement('span');b.className='emote-bit'+(k===0?' main':'');b.textContent=e;b.style.left=(x+(Math.random()-.5)*2)+'%';b.style.animationDelay=(k*260)+'ms';b.style.setProperty('--drift',((Math.random()-.5)*14)+'px');fx.append(b);setTimeout(()=>b.remove(),3800);}
 if(who){const t=document.createElement('span');t.className='emote-who';t.textContent=who;t.style.left=x+'%';fx.append(t);setTimeout(()=>t.remove(),2500);}}
$('emote').onclick=()=>{$('emotePanel').hidden=!$('emotePanel').hidden;};
document.querySelectorAll('#emotePanel button').forEach(b=>b.onclick=()=>{$('emotePanel').hidden=true;const i=+b.dataset.emote,now=Date.now();if(now-emoteAt<1200)return;emoteAt=now;showEmote(i);if(match?.online&&onlineRoom)onlineSend({kind:'choice',call:'emo:'+i});});
$('guide').onclick=()=>{guide=!guide;$('guide').classList.toggle('active',guide);$('guide').setAttribute('aria-pressed',guide);draw();};$('measure').onclick=()=>{if(!measure&&!hasFeatureAccess('tcp')&&!match?.watch){openUnlock('tcp');return;}if(duel()&&inputBlocked())return;if(measure&&$('measurePanel').hidden){$('measurePanel').hidden=false;refreshCoach();placeSpinPanel($('measurePanel'));draw();return;}if(!measure&&!featureAllowed('tcp')){openUnlock('tcp');return;}$('bankPanel').hidden=true;measure=!measure;$('measure').classList.toggle('active',measure);$('measure').setAttribute('aria-pressed',measure);$('measurePanel').hidden=!measure;$('spinPanel').hidden=true;if(measure){setBank(false,false);populateCoach();tcpOpen();placeSpinPanel($('measurePanel'));}draw();};
$('closeCoach').onclick=()=>{$('measurePanel').hidden=true;pickingCoach=false;measure=false;$('measure').classList.remove('active');$('measure').setAttribute('aria-pressed','false');draw();};
$('move').onclick=()=>{if(duel()&&!match.ballInHand)return;if(editing)leaveCreator();move=!move;$('move').classList.toggle('active',move);$('move').setAttribute('aria-pressed',move);toast(move?'Ball in hand: drag the hand holding the white.':'');draw();};
function setLocked(lock){for(const id of ['shoot','power','spinButton','top','side','center','new','move','measure','useContact','bank','findBank','bankBall','bankPocket','bankRail'])$(id).disabled=lock;$('undo').disabled=lock||!undo||duel();syncMatch();}
// Pause state (var: read by code that can run before the clock section).
var paused=false,pausedAt=0,shotPauseMs=0,cpuResume=false;
// Online: the other player is pulling the cue back (drawn by drawCue; var so it exists from start-up).
var remotePull=false,pullK=1,cpuAimRaf=0,prePlan=null;
function executeShot(cpu=false){if(!cpu&&match?.online&&awaitingState)return;if(cpu)remotePull=false;if(playing||power<2||thinking||match?.winner||(!cpu&&match?.turn==='cpu'&&!match?.friend))return;stopClock();unlockAudio();preview();undo=snapshot();shots++;playing=true;$('foulNotice').hidden=true;const shotSpec={angle,power,top,side,cue:{x:cue.x,y:cue.y},call:match?.game==='snooker'?(match.freeBall?'free:'+match.freeBall:match.nomination?'nom:'+match.nomination:''):''};drag=null;$('bankPanel').hidden=true;$('spinPanel').hidden=$('measurePanel').hidden=true;setLocked(true);sync();toast('');strikeUntil=performance.now()+120;beforeShotState={state:current(),match:structuredClone(match)};tcpShotStart(cpu);const before=structuredClone(objects),result=prediction,t0=strikeUntil;prePlanAfterStrike(before,result);if(match?.online&&!cpu)onlineShotDone(false,shotSpec,result); // sent at the strike so the other phone plays it live
shotPauseMs=0;let index=0,soundIndex=0;const soundEvents=result.events;function animate(now){if(!playing)return;if(paused){raf=requestAnimationFrame(animate);return;}const t=Math.max(0,(now-t0-shotPauseMs)/1000);shotTime=t;while(soundIndex<soundEvents.length&&soundEvents[soundIndex].t<=t){playShotEvent(soundEvents[soundIndex],gameType);soundIndex++;}while(index<result.frames.length-1&&result.frames[index+1].t<=t)index++;const f=result.frames[index],next=result.frames[Math.min(index+1,result.frames.length-1)],mix=next.t>f.t?clamp((t-f.t)/(next.t-f.t),0,1):0;display=f.balls.map((b,i)=>({...b,x:b.x+(next.balls[i].x-b.x)*mix,y:b.y+(next.balls[i].y-b.y)*mix,rollX:b.rollX+(next.balls[i].rollX-b.rollX)*mix,rollY:b.rollY+(next.balls[i].rollY-b.rollY)*mix,twist:b.twist+(next.balls[i].twist-b.twist)*mix,q:blendQuat(b.q,next.balls[i].q,mix)}));draw();if(t<result.duration+POT_ANIM+.05){raf=requestAnimationFrame(animate);return;}cue={...result.end[0],id:0};objects=result.end.slice(1).map(b=>({...b}));playing=false;display=null;tcpShotDone(result.events);const scratched=!cue.active;if(scratched){cue={x:55,y:H/2,id:0,active:true};for(let y=12;y<H-8;y+=8)if(active().every(b=>Math.hypot(b.x-55,b.y-y)>2*R+1)){cue.y=y;break;}}const pots=result.events.filter(e=>e.type==='pot').length;top=side=0;showCorrection=false;measure=false;pickingCoach=false;$('measure').classList.remove('active');$('measure').setAttribute('aria-pressed','false');if(match){match=resolveMatch(match,before,{...result,startCue:beforeShotState.state.cue});if(match.placement==='head'&&match.ballInHand&&cue.x>W/4)cue={...headSpot(),id:0,active:true};if(match.online&&cpu){onlineShotDone(true,shotSpec,result);if(match.winner){match.winner=null;match.message='Checking the result…';}}if(duel()&&beforeShotState.match?.turn==='cpu'&&match.turn==='human'&&!match.winner)match.cpuLost=(match.cpuLost||0)+1;soloReferee();if(match.game==='snooker'){respotColours(objects,match.respot||[],cue);if(match.ballInHand)cue={...safeD(),id:0,active:true};}else if(match.respot?.includes(9)){const b=objects.find(b=>b.id===9);Object.assign(b,safeSpot(W*.68,H/2),{active:true});}if(match.winner&&match.online&&!cpu)sendState();if(match.winner&&!(match.online&&cpu))showResult(match.solo?`${gameNames[match.game]} practice`:match.friend||match.online?gameNames[match.game]:`Game Level: ${difficultyNames[match.difficulty]}`);if(match.respotEight){let eight=objects.find(b=>b.id===8);Object.assign(eight,safeSpot(W*.68,H/2),{active:true});}move=match.ballInHand&&personToPlay()&&!match.winner;$('move').classList.toggle('active',move);$('move').setAttribute('aria-pressed',move);setLocked(false);populateCoach();preview();toast(match.message);handleRuleChoice();if(match?.online&&!match.winner){if(cpu){awaitingState=true;clearTimeout(stateTimer);stateTimer=setTimeout(()=>{awaitingState=false;},5000);}else sendState();}return;}setLocked(false);populateCoach();preview();toast(active().length===0&&total>0?'Table cleared! Open Practice mode to rack again.':scratched?'Cue ball foul. White returned to the table.':pots?`${pots} potted`:'');}raf=requestAnimationFrame(animate);}
$('shoot').onclick=()=>executeShot();
$('undo').onclick=()=>{if(!undo)return;{const u=structuredClone(undo);({cue,objects,angle,power,top,side,shots,total}=u);match=u.match||null;}move=!!match?.ballInHand;$('move').classList.toggle('active',move);$('move').setAttribute('aria-pressed',String(move));undo=null;display=null;preview();if(tcpReview){const b=active().find(o=>o.id===tcpReview.id);if(b){$('coachBall').value=b.id;coachAngle=tcpReview.user;measure=true;$('measure').classList.add('active');$('measure').setAttribute('aria-pressed','true');$('spinPanel').hidden=true;$('measurePanel').hidden=false;refreshCoach();placeSpinPanel($('measurePanel'));draw();toast('Red was your point. Green is the suggested contact.');return;}}toast('Setup restored. Adjust your shot and try again.');};
$('new').onclick=()=>$('setups').showModal();$('cancelSetup').onclick=()=>$('setups').close();for(const button of document.querySelectorAll('[data-setup]'))button.onclick=()=>{beginCueSession('practice');newTable(button.dataset.setup);$('setups').close();};
$('fullscreen').onclick=async()=>{try{if(document.fullscreenElement)await document.exitFullscreen();else await document.documentElement.requestFullscreen();}catch{toast('Fullscreen is unavailable in this browser.');}};
window.addEventListener('resize',draw);window.addEventListener('keydown',e=>{if(e.key==='Escape'){$('spinPanel').hidden=$('measurePanel').hidden=true;}});
function populateCoach(){const bankOld=$('bankBall').value;$('bankBall').replaceChildren(new Option('Choose any ball',''),...active().map(b=>new Option('Ball '+b.id,b.id)));if(active().some(b=>String(b.id)===bankOld))$('bankBall').value=bankOld;const old=$('coachBall').value;$('coachBall').replaceChildren(new Option('Tap a ball',''),...active().map(b=>new Option('Ball '+b.id,b.id)));if(active().some(b=>String(b.id)===old))$('coachBall').value=old;}
function coachBall(){return active().find(b=>b.id===Number($('coachBall').value));}
// TCP (target contact point), trained by eye: drag the dot to where white
// should strike the ball, Aim here and shoot. No hint while you set it. If
// the ball misses, ↶ (practice) replays the shot with your point in red and
// the contact that really pots in green, worked out with the same physics,
// power and spin. In a match, a miss tells you how far off the point was.
let tcpAim=null,tcpPending=null,tcpReview=null;
const radWrap=r=>wrapAngle(r*180/Math.PI)*Math.PI/180;
function tcpDefault(b){coachAngle=Math.atan2(cue.y-b.y,cue.x-b.x);}
function tcpOpen(){const hit=aimHit().hit,ids=match?legalTargets(match,objects):active().map(o=>o.id),legal=active().filter(o=>ids.includes(o.id)),b=hit&&ids.includes(hit.id)?hit:coachBall()||legal.sort((p,q)=>Math.hypot(p.x-cue.x,p.y-cue.y)-Math.hypot(q.x-cue.x,q.y-cue.y))[0];if(b&&!(tcpReview&&tcpReview.id===b.id)){$('coachBall').value=b.id;tcpDefault(b);}refreshCoach();}
function tcpPocket(b,contact){const travel=contact+Math.PI;let best=0,gap=9;for(let i=0;i<6;i++){const g=Math.abs(radWrap(Math.atan2(pockets[i][1]-b.y,pockets[i][0]-b.x)-travel));if(g<gap){gap=g;best=i;}}return best;}
// The cue angle that really pots ball b into pocket from state, and the
// contact point it makes on the ball (null if no clean pot is found).
function tcpCorrect(state,b,pocket){const p=contactPlan(state.cue,b,pocket);if(!p||!p.reachable)return null;let aim=null;for(let k=0;k<=120;k++){const a=p.aim+(k%2?1:-1)*Math.ceil(k/2)*.04,r=simulate({...state,angle:a,record:false});if(r.end[0].active&&r.events.some(e=>e.type==='pot'&&e.ball===b.id&&e.pocket===pocket)){aim=a;break;}}if(aim==null)return null;const ar=aim*Math.PI/180,dx=Math.cos(ar),dy=Math.sin(ar),vx=b.x-state.cue.x,vy=b.y-state.cue.y,t=vx*dx+vy*dy,cr=vx*dy-vy*dx;if(t<=0||Math.abs(cr)>=2*R)return null;const near=t-Math.sqrt(4*R*R-cr*cr);return {aim,contact:Math.atan2(state.cue.y+dy*near-b.y,state.cue.x+dx*near-b.x)};}
function tcpVerdict(state,b,user,pocket){const c=tcpCorrect(state,b,pocket);if(!c)return {correct:null,text:`No clean pot to the ${pocketNames[pocket].toLowerCase()} from here`};const face=Math.atan2(state.cue.y-b.y,state.cue.x-b.x),off=R*Math.abs(radWrap(user-c.contact)),thick=Math.abs(radWrap(user-face))<Math.abs(radWrap(c.contact-face));return {correct:c.contact,aim:c.aim,off,text:off<.05?'Your point was right; power or spin cost it':`Yours was ${off.toFixed(1)} cm too ${thick?'thick':'thin'} · green suggests ${pocketNames[pocket].toLowerCase()}`};}
// Called at the strike and when the balls stop.
function tcpShotStart(cpu){tcpPending=null;if(!cpu&&tcpAim&&Math.abs(wrapAngle(angle-tcpAim.aim))<.001)tcpPending={...tcpAim,state:current()};tcpAim=null;tcpReview=null;}
function tcpShotDone(events){const p=tcpPending;tcpPending=null;if(!p)return;if(events.some(e=>e.type==='pot'&&e.ball===p.id))return;const b=p.state.objects.find(o=>o.id===p.id);if(!b)return;const v=tcpVerdict(p.state,b,p.userAngle,p.pocket);
 if(!duel()){tcpReview={id:p.id,user:p.userAngle,pocket:p.pocket,...v,useGreen:v.correct!=null};setTimeout(()=>toast('Missed · Tap ↶ to review the suggested contact.'),1400);}
 else setTimeout(()=>toast('TCP: '+(v.correct==null?v.text:v.text.split(' · ')[0])),1400);}
function refreshCoach(){
 const b=coachBall(),c=$('contactBall').getContext('2d'),sig=$('coachResult');c.clearRect(0,0,260,260);
 if(!b){$('coachSelected').textContent='Tap a ball on the table';sig.textContent='';sig.className='tcp-signal';return null;}
 const rev=tcpReview&&tcpReview.id===b.id?tcpReview:null,plan=contactPlan(cue,b,0,coachAngle),cx=130,cy=130,rr=92;
 for(let i=0;i<6;i++){const t=Math.atan2(pockets[i][1]-b.y,pockets[i][0]-b.x),hot=rev&&rev.correct!=null&&rev.pocket===i,px=cx+Math.cos(t)*(rr+14),py=cy+Math.sin(t)*(rr+14);c.save();c.translate(px,py);c.rotate(t);c.fillStyle=hot?'#3ddc84':'#b39a68aa';c.beginPath();c.moveTo(10,0);c.lineTo(-4,-8);c.lineTo(-4,8);c.closePath();c.fill();c.restore();}
 paintBall(c,{...b,q:undefined},cx,cy,rr,ballStyle());
 const mark=(a,col,dash)=>{const ux=Math.cos(a),uy=Math.sin(a);c.save();c.strokeStyle=col;c.lineWidth=4;c.setLineDash(dash);c.beginPath();c.moveTo(cx+ux*rr,cy+uy*rr);c.lineTo(cx-ux*(rr+4),cy-uy*(rr+4));c.stroke();c.restore();c.fillStyle=col;c.strokeStyle='#fff';c.lineWidth=4;c.beginPath();c.arc(cx+ux*rr,cy+uy*rr,14,0,Math.PI*2);c.fill();c.stroke();};
 if(rev&&rev.correct!=null)mark(rev.correct,'#3ddc84',[]);
 mark(coachAngle,rev?'#ff5a4f':'#e7c77d',[10,7]);
 $('coachSelected').textContent=gameType==='snooker'?(colourNames[b.id]||'Red'):'Ball '+b.id;
 sig.className='tcp-signal'+(rev?' review':'')+(plan&&!plan.reachable?' bad':'');
 sig.textContent=plan&&!plan.reachable?"White can't reach this side":rev?rev.text:'Set your point by eye, then Aim here';
 $('useContact').textContent=rev?.useGreen?'Aim at green':'Aim here';
 return plan;}
function drawCoachMarkers(){const b=coachBall();if(!b)return;const rev=tcpReview&&tcpReview.id===b.id?tcpReview:null,dot=(a,col,ghost)=>{const ux=Math.cos(a),uy=Math.sin(a);if(ghost)circle(...xy(b.x+2*R*ux,b.y+2*R*uy),R*S,null,col+'aa');circle(...xy(b.x+R*ux,b.y+R*uy),6.5,col,'#ffffff');};ctx.lineWidth=2;if(rev&&rev.correct!=null){circle(...xy(...pockets[rev.pocket]),25,null,'#3ddc84');line(xy(b.x,b.y),xy(...pockets[rev.pocket]),'#3ddc8466');dot(rev.correct,'#3ddc84',rev.useGreen);}dot(coachAngle,rev?'#ff5a4f':'#e7c77d',!rev?.useGreen);}
let contactDrag=false;$('contactBall').onpointerdown=e=>{contactDrag=true;$('contactBall').setPointerCapture(e.pointerId);contactMove(e);};function contactMove(e){if(!contactDrag||!coachBall())return;const p=coordinates(e,$('contactBall'));coachAngle=Math.atan2(p.y-130,p.x-130);if(tcpReview)tcpReview.useGreen=false;refreshCoach();draw();}$('contactBall').onpointermove=contactMove;$('contactBall').onpointerup=$('contactBall').onpointercancel=()=>{contactDrag=false;refreshCoach();draw();};
$('useContact').onclick=()=>{const b=coachBall();if(!b){toast('Tap a ball on the table first.');return;}const rev=tcpReview&&tcpReview.id===b.id?tcpReview:null;let user=coachAngle,pocket=tcpPocket(b,coachAngle);if(rev?.useGreen){user=rev.correct;pocket=rev.pocket;angle=rev.aim;}else{const plan=contactPlan(cue,b,0,coachAngle);if(!plan?.reachable){toast("White can't reach that side.");return;}angle=plan.aim;}tcpAim={aim:angle,id:b.id,userAngle:user,pocket};$('measurePanel').hidden=true;preview();toast('Aimed at your contact point. Pull and shoot.');};
function enterCreator(){editing=true;move=false;measure=false;setBank(false,false);$('measure').setAttribute('aria-pressed','false');$('measurePanel').hidden=$('spinPanel').hidden=true;$('measure').classList.remove('active');$('move').classList.remove('active');$('creatorTray').hidden=false;document.body.classList.add('editing');$('mode').textContent='CLEAR TABLE';$('shoot').disabled=false;$('addNumber').replaceChildren(...Array.from({length:gameType==='snooker'?21:15},(_,i)=>new Option('Ball '+(i+1),i+1)));refreshBallPalette();toast('Tap a ball to add it, drag to place, then shoot.');draw();}
function leaveCreator(){toast('');editing=false;selectedBall=null;$('creatorTray').hidden=true;document.body.classList.remove('editing');$('shoot').disabled=false;total=active().length;shots=0;undo=null;$('mode').textContent=gameNames[gameType].toUpperCase()+' PRACTICE';populateCoach();preview();}

// A ball added in Clear table sits number-up with its stripe pointing a random way, like a real ball put down on
// the cloth (user, 4 Dec 2026: every added ball had the same pose, so a straight shot spun a stripe inside its band
// instead of rolling it over). q is the rack pose turned about the vertical axis.
$('addBall').onclick=()=>{const id=+$('addNumber').value;if(active().some(b=>b.id===id)){toast('That ball is already on the table.');return;}let spot;for(let y=20;y<H-10&&!spot;y+=10)for(let x=30;x<W-10;x+=10)if([cue,...active()].every(b=>Math.hypot(b.x-x,b.y-y)>2*R+1)){spot={x,y};break;}if(!spot)return;objects=objects.filter(b=>b.id!==id);const turn=Math.random()*Math.PI;objects.push({...spot,id,active:true,q:[0,Math.cos(turn),Math.sin(turn),0]});selectedBall=id;$('removeBall').disabled=false;total=active().length;populateCoach();refreshBallPalette();preview();};
$('removeBall').onclick=()=>{if(!selectedBall)return;objects=objects.filter(b=>b.id!==selectedBall);selectedBall=null;$('removeBall').disabled=true;total=active().length;populateCoach();refreshBallPalette();preview();};
$('exitCreator').onclick=()=>leaveCreator();

// A person is at the table: the human side, or either side in Pass & Play.
function personToPlay(){return match?.turn==='human'||!!match?.friend;}
function inputBlocked(){return playing||thinking||!!match?.winner||(match?.turn==='cpu'&&!match?.friend)||!!match?.watch;}
function syncMatch(){
 syncPotRacks();
 document.body.classList.toggle('in-match',duel());
 // In matches the white becomes draggable by itself after a foul (hand badge), so no Ball in hand button.
 $('leaveGame').textContent=match?.tournamentId?'Leave tournament':'Leave';$('move').hidden=true;
 // One way out of the table: Leave while playing; Menu only once a match has a result.
 $('playMenu').hidden=!(duel()&&match.winner);$('leaveGame').hidden=duel()&&!!match.winner;$('shotClock').hidden=!!match?.watch;$('matchHUD').hidden=!duel();if(duel())for(const player of ['human','cpu']){const row=$(player+'Balls');row.replaceChildren();$(player+'HUD').classList.toggle('active',match.turn===player&&!match.winner);$('shotClock').classList.toggle(player==='human'?'to-left':'to-right',match.turn===player&&!match.winner);if(match.game==='snooker'){const text=document.createElement('small');text.textContent=match.scores[player]+' points';row.append(text);}else if(match.game==='nine'){const left=objects.filter(b=>b.active!==false).map(b=>b.id).sort((a,b)=>a-b);left.forEach((id,i)=>{const ball=document.createElement('span');ball.className='hud-ball ball3d'+(i===0?' on':'');ball.style.backgroundImage=`url(${ballIconURL(id,ballStyle(),16)})`;ball.title=i===0?'Ball on: '+id:'Ball '+id;row.append(ball);});}else if(!match.groups){const text=document.createElement('small');text.textContent='Open table';row.append(text);}else for(const id of legalTargets(match,objects,player)){const ball=document.createElement('span');ball.className='hud-ball ball3d';ball.style.backgroundImage=`url(${ballIconURL(id,ballStyle(),16)})`;ball.title='Ball '+id;row.append(ball);}}
 $('pushOut').hidden=!(duel()&&match?.game==='nine'&&match.pushOutAvailable&&personToPlay());$('pushOut').classList.toggle('active',!!match?.pushOut);$('nominate').hidden=!(match?.game==='snooker'&&personToPlay()&&(match.phase==='colour'||match.freeBallAvailable));document.querySelector('.logo small').textContent=match?.tournamentId?'TOURNAMENT · '+progress.rounds[match.tournamentRound??activity.tournament.round].toUpperCase():duel()?'1 ON 1':'PRACTICE';
 $('undo').hidden=duel();$('new').hidden=duel();if(!match){$('matchStatus').textContent='';$('foulNotice').hidden=true;return;}
 const lock=inputBlocked();
 for(const id of ['power','shoot','spinButton','top','side','center'])$(id).disabled=lock;
 $('new').disabled=false;$('undo').hidden=duel();$('new').hidden=duel();if(duel()){$('undo').disabled=true;$('measure').disabled=lock;}for(const id of ['bank','findBank','bankBall','bankPocket','bankRail'])$(id).disabled=lock;
 // Not unlocked yet: the button stays tappable during the opponent's turn so the player can unlock it ahead.
 if(lock&&!match.watch){if(!hasFeatureAccess('bank'))$('bank').disabled=false;if(!hasFeatureAccess('tcp'))$('measure').disabled=false;}
 $('move').disabled=lock||(duel()&&!match.ballInHand);
 $('mode').textContent=match.tournamentId?`${progress.rounds[match.tournamentRound??activity.tournament.round]} · Tournament level: ${difficultyNames[match.difficulty]} · ${gameNames[match.game]}`:match.solo?`${gameNames[match.game].toUpperCase()} PRACTICE`:`${difficultyNames[match.difficulty]} · ${gameNames[match.game]}${match.game==='snooker'?' · '+(match.phase==='red'?'Red':match.phase==='colour'?'Colour':colourNames[match.clearance]):eightLike(match.game)?' · '+(groupLabel(match.game,match.groups?.human)??'open'):''}`;
 $('matchStatus').textContent=shortText(match.winner?match.message:match.message);$('matchStatus').classList.toggle('foul-status',!!match.foul);$('foulNotice').hidden=!match.foul||!!match.winner||playing;if(match.foul){const t=match.message.replace(/^Foul:\s*/i,'');$('foulNotice').textContent=/\bfoul\b/i.test(t)?t:'FOUL · '+t;}
}
function cancelPlanning(){job++;cancelPrePlan();if(planner)planner.terminate();planner=null;thinking=false;clearTimeout(cpuTimer);cancelAnimationFrame(cpuAimRaf);if(pullK!==1){pullK=1;if(!match?.online)remotePull=false;}}
// A free spot behind the head string (break fouls: cue ball in hand behind the line).
function headSpot(){const lim=W/4-R-.5;let best=null,bd=Infinity;for(let y=R+2;y<H-R-2;y+=2)for(let x=R+2;x<=lim;x+=2)if(active().every(b=>Math.hypot(b.x-x,b.y-y)>2*R+1)){const d=Math.hypot(x-W*.18,y-H/2);if(d<bd){bd=d;best={x,y};}}return best||{x:lim,y:H/2};}
function safeSpot(x=55,y=H/2){if(active().every(b=>Math.hypot(b.x-x,b.y-y)>2*R+1))return {x,y};for(let yy=12;yy<H-8;yy+=8)for(let xx=12;xx<W-8;xx+=8)if(active().every(b=>Math.hypot(b.x-xx,b.y-yy)>2*R+1))return {x:xx,y:yy};return {x:55,y:H/2};}
function runPlanner(data,onDone){
 const cpuJob=data.kind==='cpu';cancelPlanning();const token=job;thinking=true;setLocked(true);draw();if(data.kind==='cpu'&&match&&match.difficulty!=='hard'&&!match.watch)cpuLook(token); // a professional knows its next ball: no looking around
 try{planner=new Worker(new URL('./ai-worker.mjs',import.meta.url),{type:'module'});
 planner.onmessage=({data})=>{if(token!==job)return;if(data.progress){if(!match)$('bankResult').textContent=`Testing ${data.progress} shots…`;return;}planner.terminate();planner=null;thinking=false;setLocked(false);if(data.error){if(cpuJob){onDone(null);return;}$('bankResult').textContent='Planner unavailable. You can still inspect the live bank path.';return;}onDone(data.result);};
 planner.onerror=()=>{if(token!==job)return;cancelPlanning();setLocked(false);if(cpuJob)onDone(null);else toast('The planner could not start. Try again.');};planner.postMessage(data);
 }catch{cancelPlanning();setLocked(false);if(cpuJob)onDone(null);else toast('The planner could not start on this device.');}
}
// The computer's cue moves live, like a player's: while it plans it looks
// over balls it could play; then it turns onto its line, makes a small
// correction, pulls back and strikes.
const easeInOut=k=>k<.5?2*k*k:1-Math.pow(-2*k+2,2)/2;
function cpuAimFrame(now,state){if(now-state.preview>130){state.preview=now;preview();}else draw();}
function cpuLook(token){
 cancelAnimationFrame(cpuAimRaf);if(!match||match.winner)return;
 const ids=legalTargets(match,objects,match.turn),balls=active().filter(b=>ids.includes(b.id)),st={preview:0};
 let from=angle,to=angle,el=0,dur=1,rest=0,prev=performance.now();
 const dir=o=>Math.atan2(o.y-cue.y,o.x-cue.x)*180/Math.PI,pick=()=>{const near=balls.filter(o=>Math.abs(wrapAngle(dir(o)-angle))<70),pool=near.length>1?near:balls,b=pool[Math.floor(Math.random()*pool.length)];from=angle;to=b?dir(b)+(Math.random()-.5)*5:angle+(Math.random()-.5)*25;el=0;dur=Math.min(2400,600+Math.abs(wrapAngle(to-from))*12);rest=350+Math.random()*550;};
 pick();
 const step=now=>{if(token!==job||!thinking)return;if(!paused)el+=now-prev;prev=now;angle=wrapAngle(from+wrapAngle(to-from)*easeInOut(Math.min(1,el/dur)));if(el>dur+rest)pick();cpuAimFrame(now,st);cpuAimRaf=requestAnimationFrame(step);};
 cpuAimRaf=requestAnimationFrame(step);
}
// The computer's stroke timing (turn to the aim, settle, wait, pull back, hold): 1% quicker (user, 2026-11-29).
const CPU_PACE=.99;
function cpuStroke(shot){
 // A budgeted Professional chance is counted when it is played (see planning.mjs PRO_CHANCES).
 if(shot.planMiss&&match&&!match.watch)match.cpuMisses=(match.cpuMisses||0)+1;
 cancelAnimationFrame(cpuAimRaf);const token=job,st={preview:0};
 top=shot.top||0;side=shot.side||0;power=shot.power;$('power').value=power;$('powerOut').value=Math.round(power)+'%';
 const from=angle,turn=wrapAngle(shot.angle-from),over=(Math.random()<.5?-1:1)*(.3+Math.random()*.5),turnMs=CPU_PACE*Math.min(1900,450+Math.abs(turn)*10),settleMs=CPU_PACE*260,waitMs=CPU_PACE*(250+Math.random()*250),pullMs=CPU_PACE*650,holdMs=CPU_PACE*160;
 let el=0,prev=performance.now();pullK=0;
 const step=now=>{
  if(token!==job||!match||match.winner)return;if(!paused)el+=now-prev;prev=now;let t=el;
  if(t<turnMs)angle=wrapAngle(from+(turn+over)*easeInOut(t/turnMs));
  else if((t-=turnMs)<settleMs)angle=wrapAngle(shot.angle+over*(1-easeInOut(t/settleMs)));
  else if((t-=settleMs)<waitMs)angle=shot.angle;
  else if((t-=waitMs)<pullMs){angle=shot.angle;remotePull=true;pullK=easeInOut(t/pullMs);}
  else if(t-pullMs<holdMs)pullK=1;
  else{angle=shot.angle;pullK=1;if(match.turn==='cpu'||match.watch)executeShot(true);return;}
  cpuAimFrame(now,st);cpuAimRaf=requestAnimationFrame(step);};
 cpuAimRaf=requestAnimationFrame(step);
}
// The computer plans its next shot while the balls are still rolling: every
// shot's outcome is known when it is struck. The early plan is used only if
// the table and match state then match it exactly (re-spots, scratches or any
// change make it start fresh), so it can never act on a stale table.
function planKey(st,m){const r=v=>Math.round(v*100);return JSON.stringify([r(st.cue.x),r(st.cue.y),st.objects.filter(b=>b.active!==false).map(b=>[b.id,r(b.x),r(b.y)]),m.game,m.difficulty,!!m.watch,m.turn,!!m.ballInHand,m.placement||'',m.groups||null,!!m.breaking,m.phase||'',m.nomination||null,m.freeBall||null,!!m.freeBallAvailable,m.respot||null,!!m.pushOutAvailable,m.cpuMisses||0,m.cpuLost||0]);}
function cancelPrePlan(){if(prePlan?.worker)prePlan.worker.terminate();prePlan=null;}
function startPrePlan(st,m){
 cancelPrePlan();const plan={key:planKey(st,m),done:false,result:null,waiter:null,worker:null};
 const finish=res=>{plan.done=true;plan.result=res;if(plan.worker){plan.worker.terminate();plan.worker=null;}const w=plan.waiter;plan.waiter=null;w?.(res);};
 try{plan.worker=new Worker(new URL('./ai-worker.mjs',import.meta.url),{type:'module'});plan.worker.onmessage=({data})=>{if(data.progress)return;finish(data.error?null:data.result);};plan.worker.onerror=()=>finish(null);plan.worker.postMessage({kind:'cpu',state:st,match:m.turn==='human'?swapSides(m):m});prePlan=plan;}catch{}
}
function prePlanAfterStrike(before,result){
 cancelPrePlan();if(!match||match.online||match.friend||match.solo||match.winner||!result?.end?.[0]?.active)return;
 let next;try{next=resolveMatch(match,before,{...result,startCue:beforeShotState?.state?.cue});}catch{return;}
 if(next.winner||(next.turn!=='cpu'&&!next.watch))return;
 startPrePlan({cue:{...result.end[0],id:0},objects:result.end.slice(1).map(b=>({...b})),angle,power,top:0,side:0,game:gameType},next);
}
// The computer always takes its turn (tester, 3 Dec 2026: it stopped playing and he ended up playing its shots).
// If its planner fails (an error, no result, or the worker can't start) it plays a plain shot: straight at the
// nearest ball it may hit, at medium pace, from a legal spot when it has the ball in hand.
function fallbackShot(){const ids=legalTargets(match,objects,match.turn),from=match.ballInHand||cue.active===false?(match.game==='snooker'?safeD():match.placement==='head'?headSpot():safeSpot()):{x:cue.x,y:cue.y};
 const t=active().filter(b=>ids.includes(b.id)).sort((a,b)=>Math.hypot(a.x-from.x,a.y-from.y)-Math.hypot(b.x-from.x,b.y-from.y))[0];
 const shot={angle:t?Math.atan2(t.y-from.y,t.x-from.x)*180/Math.PI:angle,power:35,top:0,side:0};if(match.ballInHand||cue.active===false)shot.cue=from;return shot;}
function queueComputer(){if(match?.friend||match?.online){startClock();return;}if(paused){if((match?.turn==='cpu'||match?.watch)&&!match.winner)cpuResume=true;return;}startClock();if(!match||(match.turn!=='cpu'&&!match.watch)||match.winner)return;const token=job;cpuTimer=setTimeout(()=>{if(token!==job||!match||(match.turn!=='cpu'&&!match.watch))return;
 const st=current(),p=prePlan&&prePlan.key===planKey(st,match)?prePlan:null;if(!p)cancelPrePlan();prePlan=null;
 const go=shot=>{if(!shot||!Number.isFinite(shot.angle)||!Number.isFinite(shot.power))shot=fallbackShot();if(shot.cue)cue={...shot.cue,id:0,active:true};cpuStroke(shot);},fresh=()=>runPlanner({kind:'cpu',state:current(),match:match.turn==='human'?swapSides(match):match},go);
 if(p?.done){if(p.result)go(p.result);else fresh();return;}
 if(p){planner=p.worker;thinking=true;setLocked(true);draw();if(match.difficulty!=='hard'&&!match.watch)cpuLook(token);p.waiter=res=>{if(token!==job)return;planner=null;thinking=false;setLocked(false);if(res)go(res);else fresh();};return;}
 fresh();},350);}
$('closePlay').onclick=()=>$('playDialog').close();
// The planner always plays as 'cpu'; in Watch mode the other side is planned on
// a mirrored copy of the match so both computers play to win.
function swapSides(m){const sw=v=>v==='human'?'cpu':v==='cpu'?'human':v,out={};for(const [k,v] of Object.entries(m))out[k]=v&&typeof v==='object'&&!Array.isArray(v)&&'human' in v&&'cpu' in v?{human:v.cpu,cpu:v.human}:sw(v);return out;}
function watchText(text,m=match){if(!(m?.watch||m?.friend)||!text)return text;const a=m.playerAName;return text.replace(/\bYour break\b/g,a+"'s break").replace(/\bYour turn\b/g,a+"'s turn").replace(/\bYou win the frame!/g,a+' wins the frame!').replace(/\bYou win!/g,a+' wins!').replace(/\bYour\b/g,a+"'s").replace(/\bYou\b/g,a).replace(/\bOpponent\b/g,m.opponentName||'Opponent');}
function resolveMatch(...args){const m=resolveShot(...args);if(m.watch||m.friend)m.message=watchText(m.message,m);else if(m.online&&m.message)m.message=m.message.replace(/\bOpponent\b/g,m.opponentName||'Opponent');return m;}
function startWatch(game){hideMenu();startMatch('hard',game,true);}
function startFriendGame(game){const friend='Friend';hideMenu();startMatch('medium',game,false,friend);}
function startMatch(difficulty,game=$('gameType').value,watch=false,friend=null,online=null){if(!online)endOnline();beginCueSession(watch?'watch':'match');$('playDialog').close();newTable(game==='eight'?'rack':game);opponentName=['Alex','Jordan','Sam','Riley','Morgan','Casey','Taylor','Jamie'][Math.floor(Math.random()*8)];$('opponentName').textContent=opponentName;{const pool=AVATAR_IDS.filter(a=>a!==profile.avatar);setAvatar($('cpuAvatar'),{avatar:pool[Math.floor(Math.random()*pool.length)]});}match=createMatch(difficulty,game,online?((online.role==='host')===((online.frame||0)%2===0)?'human':'cpu'):nextBreaker);if(watch){match.watch=true;const names=['Alex','Jordan','Sam','Riley','Morgan','Casey','Taylor','Jamie'].filter(n=>n!==opponentName);match.playerAName=names[Math.floor(Math.random()*names.length)];match.opponentName=opponentName;$('humanName').textContent=match.playerAName;const pool=AVATAR_IDS.filter(a=>a!==profile.avatar);setAvatar($('humanAvatar'),{avatar:pool[Math.floor(Math.random()*pool.length)]});match.message=watchText(match.message);}else if(online){showProfile();match.online=true;match.role=online.role;match.onlineFrame=online.frame||0;opponentName=online.opponent;match.opponentName=online.opponent;match.message=match.message.replace(/\bOpponent\b/g,online.opponent);{const r=friendRecords()['online:'+String(online.opponent||'').slice(0,24).toLowerCase()];if(r)match.message+=` · You ${+r.me|0} – ${+r.them|0} ${online.opponent}`;}{const rack=makeRack(game,seededRandom((onlineRoom?.code||'')+(online.frame?':'+online.frame:'')));cue=rack.cue;objects=rack.objects;total=objects.length;preview();}$('opponentName').textContent=online.opponent;{const pool=AVATAR_IDS.filter(a=>a!==profile.avatar);setAvatar($('cpuAvatar'),{avatar:pool[Math.floor(Math.random()*pool.length)]});}}else if(friend){showProfile();match.friend=true;opponentName=friend;match.opponentName=friend;$('opponentName').textContent=friend;match.playerAName=profile.name&&profile.name!=='You'?profile.name:'Player 1';{const pool=AVATAR_IDS.filter(a=>a!==profile.avatar);setAvatar($('cpuAvatar'),{avatar:pool[Math.floor(Math.random()*pool.length)]});}match.message=watchText(match.message);}else{showProfile();}announcedTurn=null;pausedRemaining=0;if(!online)nextBreaker=nextBreaker==='human'?'cpu':'human';try{localStorage.setItem('cue-lab-next-breaker',nextBreaker);}catch{}match.opponentName=opponentName;match.activityId=Date.now().toString(36)+'-'+Math.random().toString(36).slice(2);$('rematch').textContent='Play again';measure=false;guide=true;$('guide').classList.add('active');$('guide').setAttribute('aria-pressed','true');$('measure').classList.remove('active');$('measure').setAttribute('aria-pressed','false');$('spinPanel').hidden=$('measurePanel').hidden=true;populateCoach();move=match.ballInHand&&personToPlay();$('move').classList.toggle('active',move);$('move').setAttribute('aria-pressed',move);sync();toast(match.message);draw();queueComputer();setTimeout(prepareCelebration,2500);}
for(const b of document.querySelectorAll('[data-difficulty]'))b.onclick=()=>startMatch(b.dataset.difficulty);$('rematch').onclick=()=>{if(match?.tournamentId){pendingAd=null;$('matchResult').close();showMenu();openTournament();return;}clearTimeout(resultTimer);const start=()=>{if(match?.solo)newTable(soloKind(match.game));else if(match?.online){if(rematch&&onlineRoom){rematch.mine=true;onlineSend({kind:'choice',call:'rematch'});if(rematch.theirs)return startRematch();showResultCard();$('resultLine').textContent=`Waiting for ${rematch.opponent} to tap Play again…`;return;}showMenu();menuPage('Friends');}else startMatch(match.difficulty,match.game,!!match.watch,match.friend?match.opponentName:null);};
 // A due between-games ad is shown before the next game starts, never over it.
 const k=pendingAd;if(k&&eco.interstitialDue(wallet,k)){pendingAd=null;$('matchResult').close();if(runAd('interstitial',()=>start())){eco.adShown(wallet);saveWallet();return;}start();return;}$('matchResult').close();start();};
function setBank(enabled,redraw=true){bank=enabled;$('bank').classList.toggle('active',bank);$('bank').setAttribute('aria-pressed',bank);$('bank').setAttribute('aria-label','Bank path '+(bank?'on':'off'));$('bank').querySelector('span').textContent='BANK';$('openBank').hidden=true;$('bankRouteHint').hidden=!bank;if(!bank)setPowerWindow(null);$('bankTargetStatus').hidden=!bank;if(!bank)$('bankPanel').hidden=true;if(redraw){syncBankTarget();draw();}}
// Bank guide in 1-on-1: owned ($1), or a pass from a rewarded ad (2 matches).
// Practice keeps it free so players can learn what it does.
const TEST_BUILD=!!document.getElementById('unlockCues');
// Ads. The Play build's Android side (AdMob) will expose CueLabNative.showAd
// and call cueLabAdFinished(rewarded). Until then the store build shows none
// and the test build shows a clearly labelled test ad.
let adDone=null;
function runAd(kind,onDone){const native=window.CueLabNative;if(typeof native?.showAd==='function'){adDone=onDone;let shown=false;try{shown=!!native.showAd(kind);}catch{}if(!shown)adDone=null;return shown;}if(TEST_BUILD){showTestAd(kind,onDone);return true;}return false;}
window.cueLabAdFinished=rewarded=>{const f=adDone;adDone=null;f?.(!!rewarded);};
function showTestAd(kind,onDone){$('adKind').textContent=kind==='rewarded'?'TEST AD · REWARDED':'TEST AD';let n=5;const btn=$('adClose');btn.disabled=true;btn.textContent=`Close in ${n}`;$('adDialog').showModal();const t=setInterval(()=>{n--;if(n>0){btn.textContent=`Close in ${n}`;return;}clearInterval(t);btn.disabled=false;btn.textContent=kind==='rewarded'?'Collect reward':'Close';},1000);btn.onclick=()=>{clearInterval(t);$('adDialog').close();onDone(true);};}
function rewardedAd(onReward,note){if(!runAd('rewarded',ok=>{if(ok)onReward();else if(note)note.textContent='Watch the ad to the end to get the reward.';})){const msg=typeof window.CueLabNative?.showAd==='function'?'No ad is ready yet. Try again in a moment.':'Ads with rewards are in the Cue Lab app on Google Play.';if(note)note.textContent=msg;else toast(msg);}}
function maybeInterstitial(kind){if(!eco.interstitialDue(wallet,kind))return;if(runAd('interstitial',()=>{})){eco.adShown(wallet);saveWallet();}}
// Paid helpers in 1-on-1 (free in practice): owned for $1, or a pass for the
// next 2 matches from a rewarded ad. One system for the bank guide and TCP.
const FEATURES={bank:{title:'Bank guide',text:'Shows the bank path into the pocket, with the rail point to aim at.'},tcp:{title:'TCP · contact point',text:'Shows the exact contact point on the object ball.'}};
// Practice: an ad pass (or a purchase) unlocks a tool until you leave Practice. The web version has no ads or purchases, so Practice stays free there.
const practicePass={bank:false,tcp:false};
const feature={};for(const k of Object.keys(FEATURES)){feature[k]={owned:false,passes:0};try{feature[k].owned=localStorage.getItem(`cue-lab-${k}-owned`)==='1';feature[k].passes=+localStorage.getItem(`cue-lab-${k}-passes`)||0;}catch{}}
function saveFeature(k){try{localStorage.setItem(`cue-lab-${k}-owned`,feature[k].owned?'1':'0');localStorage.setItem(`cue-lab-${k}-passes`,String(feature[k].passes));}catch{}}
function hasFeatureAccess(k){return unlockAllCues||feature[k].owned||(duel()?!!match[k+'Pass']:practicePass[k]||!(billingNative()||TEST_BUILD))||feature[k].passes>0;}
function featureAllowed(k){if(unlockAllCues||feature[k].owned)return true;if(!duel()){if(practicePass[k]||!(billingNative()||TEST_BUILD))return true;if(feature[k].passes>0){feature[k].passes--;saveFeature(k);practicePass[k]=true;toast(`${FEATURES[k].title} on until you leave Practice · ${feature[k].passes} left`);return true;}return false;}if(match[k+'Pass'])return true;if(feature[k].passes>0){feature[k].passes--;saveFeature(k);match[k+'Pass']=true;toast(`${FEATURES[k].title} on for this match · ${feature[k].passes} match${feature[k].passes===1?'':'es'} left`);return true;}return false;}
let unlockKind='bank';
function openUnlock(k){unlockKind=k;$('unlockTitle').textContent=FEATURES[k].title;$('unlockText').textContent=FEATURES[k].text;if(!$('bankUnlockDialog').open){$('bankUnlockNote').textContent='';$('bankUnlockDialog').showModal();}}
const bankAllowed=()=>featureAllowed('bank');
$('closeBankUnlock').onclick=()=>$('bankUnlockDialog').close();

$('bankAd').onclick=()=>rewardedAd(()=>{const k=unlockKind;feature[k].passes+=2;saveFeature(k);wallet.lastAdAt=Date.now();saveWallet();$('bankUnlockDialog').close();toast(`${FEATURES[k].title} unlocked for your next 2 games or practice sessions.`);setTimeout(()=>{const b=$(k==='bank'?'bank':'measure');if(!b.classList.contains('active'))b.click();},60);},$('bankUnlockNote'));
$('bank').onclick=()=>{if(!bank&&!hasFeatureAccess('bank')&&!match?.watch){openUnlock('bank');return;}if(inputBlocked())return;if(!bank&&!bankAllowed()&&!match?.watch){openUnlock('bank');return;}if(!bank&&!$('bankBall').value){const hit=aimHit().hit;if(hit)$('bankBall').value=hit.id;}setBank(!bank);toast(bank?'Bank guide on.':'Bank guide off.');};
$('openBank').onclick=()=>{$('bankPanel').hidden=!$('bankPanel').hidden;$('spinPanel').hidden=$('measurePanel').hidden=true;populateCoach();};
$('closeBank').onclick=()=>$('bankPanel').hidden=true;
function syncBankTarget(){const ball=+$('bankBall').value,pocket=+$('bankPocket').value;const outcome=bankOutcome(prediction,ball,pocket,$('bankRail').value);$('bankTargetStatus').textContent=objects?.some(b=>b.id===ball&&b.active===false)?`Ball ${ball} potted · Select another ball`:ball?`Ball ${ball} → ${pocketNames[pocket]} · ${outcome.message}`:'Aim at a ball to see its bank path';$('bankTargetStatus').dataset.success=outcome.success;}
function bankSelectionChanged(){if(thinking&&!match){cancelPlanning();setLocked(false);}$('bankResult').textContent=`Target: Ball ${$('bankBall').value} → ${pocketNames[+$('bankPocket').value]}. Find bank shot to aim at this pocket.`;syncBankTarget();draw();}
for(const id of ['bankBall','bankPocket','bankRail'])$(id).onchange=bankSelectionChanged;
$('findBank').onclick=()=>{if(inputBlocked())return;const ball=+$('bankBall').value,pocket=+$('bankPocket').value;if(!ball){$('bankResult').textContent='Select any object ball first.';return;}runPlanner({kind:'bank',state:current(),ball,pocket,rail:$('bankRail').value},shot=>{if(ball!==+$('bankBall').value||pocket!==+$('bankPocket').value)return;if(!shot?.success){$('bankResult').textContent=`No bank found to ${pocketNames[pocket]}. Move a ball, choose a different rail, or adjust spin.`;return;}({angle,power,top,side}=shot);preview();$('bankResult').textContent=`Bank found to ${pocketNames[pocket]} via ${shot.rail} rail · ${power}% power. Close this panel to see the path, then pull and release at this percentage.`;toast(`Target: ${pocketNames[pocket]} · pull to ${power}% and release`);});};
// The ball's predicted bank as straight lines: where it is struck, where it meets each cushion, where it ends.
function straightBankPath(id){return bankLine(prediction,id);}
// Bank power window (bank-window.mjs, worked out in the background worker once the stick stops): the powers that bank
// the aimed ball in, the route at the best of them, and a green band on the power bar so the pull can be matched.
let bankWin={key:null,res:null,busy:null},bankWorker=null;
function bankWinKey(id){const o=active().find(b=>b.id===id);if(!o)return null;return [gameType,id,angle,cue.x,cue.y,top,side,...active().map(b=>b.id+':'+b.x+','+b.y)].join('|');}
function requestBankWindow(id){const key=bankWinKey(id),o=active().find(b=>b.id===id);if(!key||!o||bankWin.key===key||bankWin.busy)return;
 try{bankWorker??=new Worker(new URL('./ai-worker.mjs',import.meta.url),{type:'module'});}catch{return;}
 bankWin.busy=key;bankWorker.onmessage=({data})=>{if(data.progress)return;const k=bankWin.busy;bankWin.busy=null;if(!data.error)bankWin.res=data.result,bankWin.key=k;draw();};
 bankWorker.postMessage({kind:'bankWindow',state:{cue:{x:cue.x,y:cue.y},objects:active().map(b=>({id:b.id,x:b.x,y:b.y,active:true})),game:gameType},shot:{angle,top,side},id});}
function setPowerWindow(w){const t=document.querySelector('.power-track');if(!t)return;if(!w){t.classList.remove('has-win');return;}t.style.setProperty('--win-lo',pullShare(w.min));t.style.setProperty('--win-hi',pullShare(w.max));t.classList.add('has-win');}
function drawBankPaths(){setPowerWindow(null);
 const hit=aimHit(),illegal=match&&!match.pushOut&&hit.hit&&!legalTargets(match,objects).includes(hit.hit.id);
 if(!hit.hit||illegal){$('bankRouteHint').textContent=illegal?'Wrong ball first':'';return;}
 // No pocket to choose: the guide shows where the aimed ball really goes off the cushions.
 const id=hit.hit.id;if(+$('bankBall').value!==id){populateCoach();$('bankBall').value=id;}
 const wkey=drag!=='aim'&&!playing?bankWinKey(id):null;if(wkey)requestBankWindow(id);const checked=wkey&&bankWin.key===wkey?bankWin.res:null,found=checked?.pocket!=null?checked:null,win=found&&!found.blocked?found:null;setPowerWindow(win);
 // A bank 'goes in' (green pocket) only when the drawn route itself reaches that pocket: 1 to 3 cushions first.
 const path=straightBankPath(id),live=prediction?bankGuide(prediction,id):null,banked=live?.pocket>=0,foul=!!live?.foul,pot=banked?{pocket:live.pocket}:null;
 ctx.save();ctx.lineCap=ctx.lineJoin='round';ctx.strokeStyle=clothInk(banked?'#ffffffe6':'#ffffffb3');ctx.lineWidth=2.4;
 if(path.length>1){ctx.beginPath();path.forEach((pt,i)=>i?ctx.lineTo(...xy(...pt)):ctx.moveTo(...xy(...pt)));ctx.stroke();}
 // The pocket a bank really drops in lights up.
 if(banked){ctx.lineWidth=2.8;circle(...xy(...pockets[pot.pocket]),R*S*2.0,null,'#7af1ad');}
 // Not going in at this power but it does at another: its full route faint and dashed, and the power to use.
 if(win&&!banked){if(win.route.length>1){ctx.setLineDash([6,6]);ctx.strokeStyle=clothInk('#f2c46bcc');ctx.lineWidth=2.2;ctx.beginPath();win.route.forEach((pt,i)=>i?ctx.lineTo(...xy(...pt)):ctx.moveTo(...xy(...pt)));ctx.stroke();ctx.setLineDash([]);}
  ctx.setLineDash([5,5]);ctx.lineWidth=2.4;circle(...xy(...pockets[win.pocket]),R*S*2.0,null,'#f2c46b');ctx.setLineDash([]);}
 // The bank works at some power but another ball spoils it on this table: say so, and offer no power.
 if(found?.blocked&&!banked&&found.route.length>1){ctx.setLineDash([3,7]);ctx.strokeStyle=clothInk('#ff9b8a99');ctx.lineWidth=2;ctx.beginPath();found.route.forEach((pt,i)=>i?ctx.lineTo(...xy(...pt)):ctx.moveTo(...xy(...pt)));ctx.stroke();ctx.setLineDash([]);}
 // The power label sits beside the pocket, never over it (user, 3 Dec 2026: it covered the corner pocket):
 // corners: inward along the table's length; middles: inward across it.
 // No dependable bank is never left to guesswork (user, 3 Dec 2026): once the check is back the guide says so.
 const matching=win&&banked&&win.pocket===pot.pocket&&power>=win.min&&power<=win.max;
 const tight=banked&&checked&&!matching,none=!banked&&checked&&!found;
 const tag=foul?'Cue ball foul':matching?`✓ ${win.min}–${win.max}%`:tight?'Tight · needs this exact power':win?`Pull to ${win.power}%`:found?.blocked&&!banked?'Ball in the way':none?'No bank at this aim':null;
 if(tag){ctx.font='700 13px system-ui,sans-serif';ctx.textAlign='center';ctx.textBaseline='middle';const tw=ctx.measureText(tag).width+14;let lx,ly;
  const k=banked?pot.pocket:win?win.pocket:null; // 'Ball in the way' / 'No bank' sit at the end of the ball's line
  if(k!=null){const [px,py]=xy(...pockets[k]),[cx,cy]=xy(W/2,H/2),clear=R*S*2.4+6,mid=Math.abs(px-cx)<5;lx=mid?px:px+Math.sign(cx-px)*(clear+tw/2);ly=mid?py+Math.sign(cy-py)*(clear+11):py+Math.sign(cy-py)*(R*S*1.2);}
  else{const e=path.at(-1)||[hit.hit.x,hit.hit.y],[ex,ey]=xy(...e),[cx,cy]=xy(W/2,H/2),d=Math.hypot(cx-ex,cy-ey)||1;lx=ex+(cx-ex)/d*Math.min(d,tw/2+20);ly=ey+(cy-ey)/d*Math.min(d,30);}
  const [x0,y0]=xy(0,0),[x1,y1]=xy(W,H);lx=Math.min(x1-tw/2-4,Math.max(x0+tw/2+4,lx));ly=Math.min(y1-15,Math.max(y0+15,ly));
  ctx.fillStyle='#0b1410d9';ctx.beginPath();ctx.roundRect(lx-tw/2,ly-11,tw,22,11);ctx.fill();ctx.fillStyle=foul?'#ff746d':banked&&!tight?'#7af1ad':win||tight?'#f2c46b':'#ff9b8a';ctx.fillText(tag,lx,ly);}
 // A suggested power keeps the current cue angle; never search a second aim for the rail marker.
 const lesson=banked?live:win?.guide,pocket=banked?pot.pocket:win?.pocket;
 if(lesson&&pocket!=null&&drag!=='aim'){$('bankPocket').value=pocket;drawBankLesson(lesson,banked?power:win.power,banked);drawBankMath(id,pocket,lesson.railSide);}
 $('bankRouteHint').textContent=foul?'Cue ball foul':banked?'Predicted bank pot':'';ctx.restore();
}

$('settingsButton').onclick=()=>$('settingsDialog').showModal();$('closeSettings').onclick=()=>$('settingsDialog').close();
$('clothColour').value=cloths[cloth]?cloth:'baize';$('clothColour').onchange=()=>{cloth=$('clothColour').value;try{localStorage.setItem('cue-lab-cloth',cloth);}catch{}draw();};
let tutorialUrl=null,tutorialLoad=0;
for(const button of document.querySelectorAll('[data-video]'))button.onclick=async()=>{
 const token=++tutorialLoad;$('settingsDialog').close();$('videoTitle').textContent=button.querySelector('b').textContent;$('videoStatus').textContent='Loading tutorial…';$('videoDialog').showModal();
 try{const response=await fetch('tutorials/'+button.dataset.video+'.mp4');if(!response.ok)throw Error('Video unavailable');const blob=await response.blob();if(token!==tutorialLoad)return;tutorialUrl=URL.createObjectURL(blob);$('tutorialVideo').src=tutorialUrl;$('videoStatus').textContent='';$('tutorialVideo').play().catch(()=>{$('videoStatus').textContent='Tap play to watch.';});}
 catch{if(token===tutorialLoad)$('videoStatus').textContent='Video unavailable. Close this player and try again.';}
};
$('closeVideo').onclick=()=>$('videoDialog').close();$('videoDialog').addEventListener('close',()=>{tutorialLoad++;$('tutorialVideo').pause();$('tutorialVideo').removeAttribute('src');$('tutorialVideo').load();if(tutorialUrl){URL.revokeObjectURL(tutorialUrl);tutorialUrl=null;}});$('tutorialVideo').onerror=()=>{$('videoStatus').textContent='Video unavailable. Close this player and try again.';};
initSound($('sound'),$('vibrateToggle'));


function mediumBoard(){return boardSize==='medium'&&gameType!=='snooker';}
function applyBoardSize(){if(typeof objects!=='undefined')syncPotRacks();document.body.classList.toggle('medium-board',boardSize==='medium'&&gameType!=='snooker');if($('boardSize')){$('boardSize').value=gameType==='snooker'?'full':boardSize;$('boardSize').disabled=gameType==='snooker';}requestAnimationFrame(draw);}
$('boardSize').value=boardSize;$('boardSize').onchange=()=>{boardSize=$('boardSize').value;try{localStorage.setItem('cue-lab-size',boardSize);}catch{}applyBoardSize();};applyBoardSize();
function safeD(){for(let x=55;x<=73;x+=3)for(let y=H/2-20;y<=H/2+20;y+=3)if(inD({x,y})&&active().every(b=>Math.hypot(b.x-x,b.y-y)>2*R+.05))return {x,y};return {x:55,y:H/2};}
$('pushOut').onclick=()=>{if(!inputBlocked()&&match?.pushOutAvailable){match.pushOut=!match.pushOut;sync();}};
$('nominate').onclick=()=>{if(inputBlocked())return;const list=$('nominationList');list.replaceChildren();for(const b of active().filter(b=>match.freeBallAvailable?!legalTargets(match,objects).includes(b.id):b.id>=16)){const button=document.createElement('button');button.textContent=colourNames[b.id]||'Red '+b.id;button.onclick=()=>{if(match.freeBallAvailable)match.freeBall=b.id;else match.nomination=b.id;$('nominationDialog').close();preview();};list.append(button);}$('nominationDialog').showModal();};$('closeNomination').onclick=()=>$('nominationDialog').close();
function handleRuleChoice(){if(!match||match.winner)return;if(match.solo){match.pushChoice=match.foulChoice=false;return;}if(match.online){match.pushChoice=match.foulChoice=false;queueComputer();return;}if(match.pushChoice||match.foulChoice){if((match.turn==='cpu'&&!match.friend)||match.watch){match.pushChoice=false;match.foulChoice=false;queueComputer();return;}$('choiceTitle').textContent=match.pushChoice?'After push out':'After foul';$('choiceDetail').textContent=match.message;$('restoreShot').hidden=!match.miss||!beforeShotState;$('ruleChoice').showModal();}else queueComputer();}
function ruleDecision(action){$('ruleChoice').close();if(!match)return;if(action==='return'){match.turn=match.pushChoice?match.pushPlayer:match.offender;}if(action==='restore'&&beforeShotState){const score=match.scores,sequence=match.missSequence||0;({cue,objects,angle,power,top,side}=structuredClone(beforeShotState.state));match={...structuredClone(beforeShotState.match),scores:score,breaking:false,nomination:null,freeBall:null,missSequence:sequence,missWarning:sequence>=2};if(sequence>=2)toast('Warning: another miss from this position loses the frame.');}if(action!=='restore'){match.missSequence=0;match.missWarning=false;}match.pushChoice=match.foulChoice=false;match.freeBallAvailable=action==='play'&&match.freeBallAvailable;move=match.ballInHand&&personToPlay();preview();queueComputer();}
$('takeShot').onclick=()=>ruleDecision('play');$('returnShot').onclick=()=>ruleDecision('return');$('restoreShot').onclick=()=>ruleDecision('restore');$('closeRuleChoice').onclick=()=>ruleDecision('play');

// Leaving a computer match after it has started breaks the win streak (ChatGPT's review, 4 Dec 2026: quitting every
// match you are losing kept four wins safe until a fifth came, unlocking Carbon). It still doesn't count as a loss.
const quitBreaksStreak=()=>!!(match&&!match.winner&&!match.online&&!match.friend&&!match.watch&&!match.solo&&!match.tournamentId&&shots>0);
const streakNote=()=>quitBreaksStreak()&&activity.winStreak>0?` Your win streak of ${activity.winStreak} resets.`:'';
$('leaveMatch').onclick=()=>{if(quitBreaksStreak()&&activity.winStreak>0){activity.winStreak=0;saveActivity();}if(match?.tournamentId&&activity.tournament?.status==='playing'){progress.finishRound(activity,false,Math.random,false);saveActivity();}resetTournament();endOnline();cancelPlanning();newTable('rack');showMenu();};
// Practice and Watch a Game: nothing to lose, so Leave goes straight back to their menu page.
function leaveTo(page){cancelPlanning();newTable('rack');showMenu();menuPage(page);}
function leavePractice(){practicePass.bank=practicePass.tcp=false;if(editing)leaveCreator();showMenu();menuPage('Practice');}
// Leave: asks first; vs the computer the match simply ends, online it counts as a loss.
// A new game never silently replaces one still in play (tester, 3 Dec 2026: mid-game against the computer he opened
// the menu, a Play with Friend game started, the name changed to Friend and he was playing both sides). It asks first,
// with the same consequences as Leave; Keep playing goes back to the game.
let pendingNewGame=null;
function guardNewGame(go){if(!duel()||match.winner||match.watch){go();return;}pendingNewGame=go;
 const who=match.friend?'':match.online?` against ${match.opponentName||'your friend'}`:` against ${match.opponentName||'the computer'}`;
 $('leaveDialog').querySelector('h2').textContent='Start a new game?';$('leaveYes').textContent='Start new game';$('leaveNo').textContent='Keep playing';
 $('leaveText').textContent=`Your game${who} is still on. `+(match.tournamentId?'Starting a new game forfeits this round and ends your tournament.':match.online?'Starting a new game counts as a loss.':"Starting a new game ends it and it won't count."+streakNote());$('leaveDialog').showModal();}
$('leaveGame').onclick=()=>{pendingNewGame=null;$('leaveNo').textContent='Keep playing';if(!duel()){leavePractice();return;}if(match.winner)return;if(match.watch){leaveTo('Watch');return;}$('leaveDialog').querySelector('h2').textContent=match.tournamentId?'Leave tournament?':'Leave this match?';$('leaveYes').textContent=match.tournamentId?'Leave tournament':'Leave match';$('leaveText').textContent=match.tournamentId?'Leaving forfeits this round and ends your tournament.':match.online?`Leaving counts as a loss against ${match.opponentName||'your friend'}.`:match.friend?'This game will end.':match.watch?'This game will end.':"This match will end and won't count."+streakNote();$('leaveDialog').showModal();};
$('leaveNo').onclick=()=>{$('leaveDialog').close();if(pendingNewGame){pendingNewGame=null;hideMenu();}};
$('leaveYes').onclick=()=>{$('leaveDialog').close();const go=pendingNewGame;pendingNewGame=null;$('leaveMatch').click();go?.();};
// Delete online account (Settings). Only the online sign-in lives on the server;
// settings, stats and purchases stay on the device.
$('deleteAccount').onclick=()=>{const has=account.hasAccount();$('deleteAccountNote').textContent='';$('deleteYes').disabled=false;$('deleteYes').hidden=!has;$('deleteNo').textContent=has?'Keep it':'Close';$('deleteAccountText').textContent=has?`Account ${account.accountName()}: your username and online sign-in are deleted from the Cue Lab server. Your settings, statistics and purchases stay on this device. Playing online again later makes a new account.`:'There is no online account on this device. If you played online on another device or before reinstalling, email cuelab.help@outlook.com to delete that account.';$('deleteAccountDialog').showModal();};
$('deleteNo').onclick=()=>$('deleteAccountDialog').close();
$('deleteYes').onclick=async()=>{if(match?.online&&!match.winner){$('deleteAccountNote').textContent='Leave your online game first.';return;}$('deleteYes').disabled=true;$('deleteAccountNote').textContent='Deleting…';try{if(onlineRoom)endOnline();link.close(true);await account.deleteAccount();try{localStorage.setItem('cue-lab-account-deleted','1');}catch{}$('deleteAccountDialog').close();$('accountNote').textContent='Your online account was deleted.';}catch{$('deleteAccountNote').textContent='Could not reach the Cue Lab server. Check your internet connection and try again.';$('deleteYes').disabled=false;}};

function refreshBallPalette(){const tray=$('ballPalette');tray.replaceChildren();for(let id=0;id<=(gameType==='snooker'?21:gameType==='nine'?9:15);id++){const button=document.createElement('button');button.className='palette-ball';button.dataset.ball=id;button.style.backgroundImage=`url(${ballIconURL(id,ballStyle(),30)})`;button.setAttribute('aria-label',id===0?'Cue ball':gameType==='snooker'?(colourNames[id]||'Red'):'Ball '+id);button.title=id===0?'White · drag on table':active().some(b=>b.id===id)?'Already on table':'Place '+(colourNames[id]||'ball '+id);button.disabled=id===0||active().some(b=>b.id===id);button.onclick=()=>{$('addNumber').value=id;$('addBall').click();};tray.append(button);}}
// Seconds allowed per shot in 1 on 1 (ticks from 10).
const SHOT_TIME=45;let clockDeadline=0,clockTurn=null,lastTick=0,announcedTurn=null,pausedRemaining=0;
function stopClock(){clockDeadline=0;clockTurn=null;lastTick=0;}
function startClock(){if(!match||match.solo||match.watch||match.winner||playing||match.foulChoice||match.pushChoice){stopClock();return;}if(!clockDeadline||clockTurn!==match.turn){clockDeadline=performance.now()+SHOT_TIME*1000;clockTurn=match.turn;lastTick=0;}
 // Tell the player when the table becomes theirs (sound + vibration), once per turn change.
 if(match.turn!==announcedTurn){announcedTurn=match.turn;if(personToPlay())playTurnCue();}}
// A backgrounded app must not burn the shot clock or leave a pull half-charged.
// Pause: the menu, any dialog over the table, or the app going to the
// background freezes a live game — shot clock, the computer's turn and any
// balls still rolling (their sounds included). Everything resumes as it was.
// Set by the Android app when it goes to the background (onPause) and back (onResume).
let appHidden=false;window.cueLabHidden=h=>{appHidden=!!h;setAppHidden(appHidden||document.hidden);syncPause();if(!appHidden)draw();};
function coveringUI(){return appHidden||document.hidden||!$('mainMenu').hidden||[...document.querySelectorAll('dialog[open]')].some(x=>x.id!=='matchResult');}
function syncPause(){
 const live=(playing||(duel()&&!match.winner))&&!match?.online,want=live&&coveringUI();
 if(want&&!paused){paused=true;pausedAt=performance.now();
  if(charging){charging=false;power=chargeOld;$('power').classList.remove('charging');}
  if(clockDeadline){pausedRemaining=Math.max(1000,clockDeadline-performance.now());clockDeadline=0;}
  if(!playing&&duel()&&(match.turn==='cpu'||match.watch)){cpuResume=true;cancelPlanning();}
 }else if(!want&&paused){paused=false;shotPauseMs+=performance.now()-pausedAt;
  if(pausedRemaining&&match&&!match.winner){clockDeadline=performance.now()+pausedRemaining;pausedRemaining=0;}
  if(cpuResume){cpuResume=false;if(!playing&&(match?.turn==='cpu'||match?.watch)&&!match.winner){setLocked(false);queueComputer();}}
 }
}
document.addEventListener('visibilitychange',()=>{setAppHidden(document.hidden);syncPause();if(!document.hidden)draw();});
for(const dlg of document.querySelectorAll('dialog'))new MutationObserver(syncPause).observe(dlg,{attributes:true,attributeFilter:['open']});
// Settings: its own always-visible scrollbar (Android only shows one while you scroll),
// so it is clear at a glance that there is more below.
{const d=$('settingsDialog'),track=$('settingsTrack'),thumb=track.firstElementChild,upd=()=>{const over=d.scrollHeight-d.clientHeight;track.hidden=!d.open||over<4;if(track.hidden)return;const r=d.getBoundingClientRect(),h=r.height-36;Object.assign(track.style,{top:r.top+18+'px',left:r.right-11+'px',height:h+'px'});const th=Math.max(24,h*d.clientHeight/d.scrollHeight);thumb.style.height=th+'px';thumb.style.top=(h-th)*d.scrollTop/over+'px';};d.addEventListener('scroll',upd,{passive:true});new MutationObserver(()=>{if(d.open){d.scrollTop=0;requestAnimationFrame(upd);}else track.hidden=true;}).observe(d,{attributes:true,attributeFilter:['open']});addEventListener('resize',()=>d.open&&upd());}
// Rules: the same always-visible scrollbar as Settings, along the right edge of the rules box.
{const box=document.querySelector('#mmPageRules .mm-rules'),page=$('mmPageRules'),track=$('rulesTrack'),thumb=track.firstElementChild,upd=()=>{const over=box.scrollHeight-box.clientHeight;track.hidden=page.hidden||!box.offsetParent||over<4;if(track.hidden)return;const r=box.getBoundingClientRect(),h=r.height-24;Object.assign(track.style,{top:r.top+12+'px',left:r.right-9+'px',height:h+'px'});const th=Math.max(24,h*box.clientHeight/box.scrollHeight);thumb.style.height=th+'px';thumb.style.top=(h-th)*box.scrollTop/over+'px';};
 box.addEventListener('scroll',upd,{passive:true});new MutationObserver(()=>{if(!page.hidden){box.scrollTop=0;requestAnimationFrame(upd);}else track.hidden=true;}).observe(page,{attributes:true,attributeFilter:['hidden']});addEventListener('resize',upd);}
setInterval(()=>{const remaining=clockDeadline?Math.max(0,Math.ceil((clockDeadline-performance.now())/1000)):SHOT_TIME;$('shotClock').textContent=remaining;$('shotClock').style.setProperty('--left',clockDeadline?remaining/SHOT_TIME:1);$('shotClock').classList.toggle('urgent',remaining<=10&&!!clockDeadline);if(clockDeadline&&remaining<=10&&remaining>0&&remaining!==lastTick&&!playing&&personToPlay()&&!match.winner){lastTick=remaining;playClockTick(remaining);}if(!clockDeadline||remaining||playing||!match||match.winner)return;if(match.online&&match.turn==='cpu')return; // their phone calls their timeout
applyTimeout(true);},150);
function applyTimeout(local,claim=false){if(!match.online&&!match.friend&&(match.turn==='cpu'||match.watch)){stopClock();cancelPlanning();setLocked(false);queueComputer();return;}cancelPlanning();stopClock();if(charging){charging=false;$('power').classList.remove('charging');}if(local&&match.online)onlineSend({kind:'choice',call:'timeout'});match=resolveMatch({...match,missSequence:0,missWarning:false},objects,{events:[],end:[structuredClone(cue),...structuredClone(objects)]});match.miss=false;match.message='Time expired. '+match.message;if(match.online&&(local||claim))sendState();if(match.winner)showResult(gameNames[match.game]);move=match.ballInHand&&personToPlay();setLocked(false);preview();toast(match.message);handleRuleChoice();}
let profile={name:'You',avatar:'p0'};try{profile=JSON.parse(localStorage.getItem('cue-lab-profile'))||profile;}catch{}
if(!AVATAR_IDS.includes(profile.avatar))profile.avatar='p0';
function showProfile(){ $('humanName').textContent=profile.name||'You';setAvatar($('humanAvatar'),profile);document.querySelectorAll('#avatarChoices button').forEach(b=>b.classList.toggle('on',!profile.photo&&b.dataset.avatar===profile.avatar));if($('profileEdit').hidden)$('playerName').value=profile.name||'';$('pvName').textContent=profile.name||'You';setAvatar($('pvAvatar'),profile);try{localStorage.setItem('cue-lab-profile',JSON.stringify(profile));}catch{$('profileStatus').textContent='Photo could not be saved. Choose a smaller image.';}}
$('profileButton').onclick=()=>openProfile(false);// Store (Home → Store): Cue Lab Pro, Remove ads, Training Pack, Bank guide, TCP. Cues are sold in the Cue Shop.
function renderStore(){const has=g=>ownedGrants.has(g),allPro=['ads','bank','tcp','carbon','diamond'].every(has),pro=store.proProduct(firstSeen),days=store.launchDaysLeft(firstSeen);
 const card=(id,title,text,price,owned,badge='')=>{const b=$(id);b.innerHTML='';if(badge){const s=document.createElement('span');s.className='store-badge';s.textContent=badge;b.append(s);}const t=document.createElement('b');t.textContent=title;const d=document.createElement('small');d.textContent=text;const pr=document.createElement('span');pr.className='store-price';pr.textContent=owned?'Owned ✓':price;b.append(t,d,pr);b.disabled=owned;};
 card('storePro','Cue Lab Pro','Everything: no ads between games, Bank guide, TCP, Carbon and Diamond cues',priceOf(pro),allPro,pro==='cue_lab_pro_launch'&&!allPro?`LAUNCH WEEK · ${days} DAY${days===1?'':'S'} LEFT`:'BEST VALUE');
 card('storeAds','Remove ads','No more ads between games',priceOf('remove_ads'),wallet.adsRemoved);
 card('storePack','Training Pack','Bank guide and TCP, for good',priceOf('training_pack'),has('bank')&&has('tcp'));
 card('storeBank','Bank guide','Bank path, rail point and angles in every game',priceOf('bank_guide'),has('bank'));
 card('storeTcp','TCP','Pick the exact contact point on the object ball',priceOf('tcp'),has('tcp'));}
function syncRemoveAds(){renderStore();}
$('storePro').onclick=()=>buy(store.proProduct(firstSeen),$('storeNote'));$('storeAds').onclick=()=>buy('remove_ads',$('storeNote'));$('storePack').onclick=()=>buy('training_pack',$('storeNote'));$('storeBank').onclick=()=>buy('bank_guide',$('storeNote'));$('storeTcp').onclick=()=>buy('tcp',$('storeNote'));const restoreFlow=createRestore({send:id=>{if(typeof window.CueLabNative?.restorePurchases!=='function')throw Error('Unavailable');window.CueLabNative.restorePurchases(id);},apply:list=>window.cueLabOwned(list),show:(state,message)=>{$('storeNote').textContent=message;$('restorePurchases').disabled=state==='checking';$('restorePurchases').textContent=state==='error'?'Retry restore':'Restore purchases';}});
window.cueLabRestore=r=>restoreFlow.result(r);

$('restorePurchases').onclick=()=>{if(typeof window.CueLabNative?.restorePurchases==='function')restoreFlow.start();else $('storeNote').textContent='Restore purchases in the latest Cue Lab app from Google Play.';};$('privacyChoices').onclick=()=>{try{window.CueLabNative?.showPrivacyOptions?.();}catch{}};syncRemoveAds();
$('settingsProfile').onclick=()=>{$('settingsDialog').close();openProfile(false);};$('closeProfile').onclick=()=>$('profileDialog').close();// Username: required before playing, editable any time from Profile.
const validUsername=n=>/^[\p{L}\p{N}][\p{L}\p{N} ._-]{1,15}$/u.test(n)&&!/^(you|player( ?\d+)?|friend|opponent)$/i.test(n.trim());
// Profile opens on the current profile (read only); Edit profile changes it.
// A first-time player goes straight to creating a username.
let profileBefore=null;
function profileMode(edit){const required=$('profileDialog').classList.contains('required');$('profileView').hidden=edit;$('profileEdit').hidden=!edit;$('cancelEdit').hidden=required;$('profileTitle').textContent=required?'Create your username':edit?'Edit profile':'Your player profile';
 if(edit){profileBefore=structuredClone(profile);$('playerName').value=validUsername(profile.name||'')?profile.name:'';$('saveProfile').disabled=!validUsername($('playerName').value.trim());setTimeout(()=>$('playerName').focus(),50);}
 else{profileBefore=null;$('pvName').textContent=profile.name||'You';setAvatar($('pvAvatar'),profile);}}
function undoProfileEdit(){if(!profileBefore)return;profile=profileBefore;profileBefore=null;showProfile();syncMenu();}
function openProfile(required=false){$('profileDialog').classList.toggle('required',required);$('closeProfile').hidden=required;$('saveProfile').textContent=required?'Continue':'Save';$('profileStatus').textContent=required?'Create a username before you continue. Other players will see it, and you can change it later in Profile.':'';profileMode(required||!validUsername(profile.name||''));$('profileDialog').showModal();}
$('editProfile').onclick=()=>{$('profileStatus').textContent='';profileMode(true);};
$('cancelEdit').onclick=()=>{undoProfileEdit();$('profileStatus').textContent='';profileMode(false);};
// Closing with × while editing keeps the profile as it was.
$('profileDialog').addEventListener('close',()=>{if(!$('profileEdit').hidden&&!$('profileDialog').classList.contains('required'))undoProfileEdit();});
$('profileDialog').addEventListener('cancel',e=>{if($('profileDialog').classList.contains('required'))e.preventDefault();});
$('playerName').oninput=()=>{const n=$('playerName').value.trim();$('saveProfile').disabled=!validUsername(n);if(n&&!validUsername(n))$('profileStatus').textContent='Use 2–16 letters or numbers (spaces, dots, dashes allowed).';else if(validUsername(n))$('profileStatus').textContent='';};
$('saveProfile').onclick=()=>{const n=$('playerName').value.trim();if(!validUsername(n)){$('profileStatus').textContent='Use 2–16 letters or numbers (spaces, dots, dashes allowed).';return;}profile.name=n;showProfile();syncMenu();syncAccount(true);if($('profileDialog').classList.contains('required')){$('profileDialog').classList.remove('required');profileBefore=null;$('profileDialog').close();return;}profileMode(false);$('profileStatus').textContent='Profile saved.';};
// Keep the player's Cognito account in step with their username (silently; retried later when offline).
// After "Delete online account" the app makes no new account on its own (not
// at start-up, not on saving the profile); only going online again does.
function syncAccount(auto=false){if(!validUsername(profile.name||''))return Promise.resolve(false);try{if(auto===true&&localStorage.getItem('cue-lab-account-deleted'))return Promise.resolve(false);localStorage.removeItem('cue-lab-account-deleted');}catch{}return account.ensureAccount(profile.name).then(()=>true,e=>{if(e?.code==='AccountGone')accountRemoved();return false;});}
// The online account was deleted on the server: start again with a blank username, like a first start.
function accountRemoved(){profileBefore=null;if($('profileDialog').open)$('profileDialog').close();profile.name='';showProfile();syncMenu();openProfile(true);$('profileStatus').textContent='Your online account was deleted. Create a username to continue.';}for(const a of AVATAR_IDS){const button=document.createElement('button');button.className='avatar-choice';button.dataset.avatar=a;button.setAttribute('aria-label','Avatar '+a.slice(1));setAvatar(button,{avatar:a});button.onclick=()=>{profile.avatar=a;delete profile.photo;showProfile();syncMenu();};$('avatarChoices').append(button);}
$('profilePhoto').onchange=async()=>{const file=$('profilePhoto').files[0];if(!file)return;try{const bitmap=await createImageBitmap(file),c=document.createElement('canvas');c.width=c.height=160;const context=c.getContext('2d'),size=Math.min(bitmap.width,bitmap.height);context.drawImage(bitmap,(bitmap.width-size)/2,(bitmap.height-size)/2,size,size,0,0,160,160);profile.photo=c.toDataURL('image/jpeg',.82);bitmap.close();showProfile();$('profileStatus').textContent='Photo saved on this device.';}catch{$('profileStatus').textContent='Could not read this photo.';}};
$('bankMath').onchange=()=>draw();
// Rail for the bank lesson: the one the predicted shot uses, else the shortest valid mirror route.
function bankLessonRail(ball,pocket,id){let rail=$('bankRail').value;if(rail!=='any')return rail;const hit=prediction?.events.find(e=>e.type==='rail'&&e.ball===id);if(hit)return Math.abs(hit.nx)>Math.abs(hit.ny)?(hit.nx>0?'left':'right'):(hit.ny>0?'top':'bottom');const p=pockets[pocket];let best='bottom',len=1e9;for(const r of ['top','bottom','left','right']){const g=mirrorBank(ball,{x:p[0],y:p[1]},r,W,H,R);if(g&&g.firstDistance+g.secondDistance<len){len=g.firstDistance+g.secondDistance;best=r;}}return best;}
// Practice only: how the bank is worked out, drawn in soft white under the live guide.
// Mirror the pocket behind the cushion, aim the object ball straight at that mirror
// pocket, and the point where the line crosses the cushion is where to send it.
function drawBankLesson(verdict,shotPower,now){
 if(playing||!verdict.rail||!verdict.ghost)return;
 const col=now?'#7af1ad':'#f2c46b',[hx,hy]=xy(...verdict.rail),horizontal=['top','bottom'].includes(verdict.railSide);
 ctx.save();ctx.lineCap='round';circle(hx,hy,5,col,null);circle(hx,hy,9,null,col+'cc');
 ctx.font='600 11px system-ui,sans-serif';ctx.textAlign='center';ctx.textBaseline='middle';ctx.lineWidth=3;ctx.strokeStyle='#0b1a14cc';ctx.fillStyle='#ffffffe6';
 const label=now?'Predicted rail point':`Rail point at ${Math.round(shotPower)}%`;
 const x=hx+(horizontal?0:(verdict.railSide==='left'?60:-60)),y=hy+(horizontal?(verdict.railSide==='top'?18:-18):0);
 ctx.strokeText(label,x,y);ctx.fillText(label,x,y);
 ctx.setLineDash([4,4]);circle(...xy(...verdict.ghost),R*S,null,col+'cc');ctx.setLineDash([]);ctx.restore();
}
function drawBankMath(id,pocket,railSide=null){
if(!$('bankMath').checked){$('bankMathText').textContent='';return;}const ball=active().find(b=>b.id===id);if(!ball)return;let rail=railSide||bankLessonRail(ball,pocket,id);const p=pockets[pocket],g=mirrorBank(ball,{x:p[0],y:p[1]},rail,W,H,R);if(!g){$('bankMathText').textContent='Choose another rail for this construction.';return;}ctx.save();ctx.setLineDash([5,7]);line(xy(ball.x,ball.y),xy(g.hit.x,g.hit.y),'#c5e3ef77',1.2);line(xy(g.hit.x,g.hit.y),xy(...p),'#c5e3ef77',1.2);const horizontal=rail==='top'||rail==='bottom';const footA=horizontal?{x:ball.x,y:g.hit.y}:{x:g.hit.x,y:ball.y},footB=horizontal?{x:p[0],y:g.hit.y}:{x:g.hit.x,y:p[1]};line(xy(ball.x,ball.y),xy(footA.x,footA.y),'#c5e3ef44',.8);line(xy(...p),xy(footB.x,footB.y),'#c5e3ef44',.8);line(xy(g.hit.x-(horizontal?0:10),g.hit.y-(horizontal?10:0)),xy(g.hit.x+(horizontal?0:10),g.hit.y+(horizontal?10:0)),'#c5e3ef77',1);ctx.setLineDash([]);ctx.fillStyle='#d5e7efbb';ctx.font='10px system-ui';ctx.fillText(g.angle.toFixed(1)+'° = '+g.angle.toFixed(1)+'°',...xy(g.hit.x,Math.max(8,Math.min(H-8,g.hit.y))));ctx.restore();$('bankMathText').textContent=`Mirror-pocket construction · ${rail} rail: ${g.angle.toFixed(1)}° in = out, measured from the cushion normal. Rail point ${g.hit.x.toFixed(1)}, ${g.hit.y.toFixed(1)} cm. A midpoint works only when both ends are equally far from the rail. Spin, speed and cushion loss change the actual bank.`;}
// Cue catalogue: the free cue has the shortest guide; each price step ($1-$5)
// lengthens it, and the $5 cue has the full guide.
const cueSkins={oak:{name:'Oak',price:0,aim:0,shaft:['#7a5230','#c99a62','#7a5230'],butt:'#3b2414',ring:'#e6c27a',tip:'#4f9cc4'},carbon:{name:'Carbon',price:1,aim:1,shaft:['#22262b','#4b525a','#22262b'],butt:'#101317',ring:'#e04848',tip:'#5aa6c8'},diamond:{name:'Diamond',price:3,aim:2,shaft:['#9fc6e8','#f4fbff','#9fc6e8'],butt:'#1c2b4a',ring:'#bfe8ff',tip:'#8ad7ff'}};
// Guide reach per aim level: aim-line length (cm), object line, cue-ball deflection line.
// The object-ball line is what upgraded cues are for: it shows where the object
// ball goes. The best cue reaches 65 cm, so longer pots still need judgement.
// Every cue gets the full aim line and ghost ball; tiers differ only in how far
// the object-ball line reaches towards the pocket.
const AIM_REACH=[Infinity,Infinity,Infinity],OBJECT_LINE=[14,32.5,65],DEFLECT_LINE=[6,11,18],TOP_AIM=OBJECT_LINE.length-1;
let ownedCues=['oak'];try{ownedCues=JSON.parse(localStorage.getItem('cue-lab-owned')||'["oak"]');}catch{}
// Production build: cues are unlocked only by purchase.
const unlockAllCues=false;
// ---- Purchases (Google Play Billing through the Android bridge) ----
// The list of owned product IDs is replaced by Google Play's own list each
// time the app starts (window.cueLabOwned), so refunds take it away again.
const billingNative=()=>typeof window.CueLabNative?.buy==='function';
function priceOf(id){return playPrices[id]||store.PRODUCTS[id].usd;}
function cuePrice(id){return store.CUE_PRODUCT[id]?priceOf(store.CUE_PRODUCT[id]):'Free';}
function savePurchases(){try{localStorage.setItem('cue-lab-purchases',JSON.stringify(purchases));}catch{}}
function applyPurchases(ui=true){ownedGrants=store.grantsOf(purchases);wallet.adsRemoved=ownedGrants.has('ads');saveWallet();for(const k of Object.keys(FEATURES)){feature[k].owned=ownedGrants.has(k);saveFeature(k);}if(ui)refreshStoreUI();}
function proText(){const id=store.proProduct(firstSeen),days=store.launchDaysLeft(firstSeen);return id==='cue_lab_pro_launch'?`Cue Lab Pro · everything · ${priceOf(id)} · launch week, ${days} day${days===1?'':'s'} left`:`Cue Lab Pro · everything · ${priceOf(id)}`;}
function refreshStoreUI(){syncRemoveAds();if(!cueUsable(cueChoice)){cueChoice='oak';try{localStorage.setItem('cue-lab-cue','oak');}catch{}}syncFeatured();const allPro=['ads','bank','tcp','carbon','diamond'].every(g=>ownedGrants.has(g));for(const b of document.querySelectorAll('.pro-buy')){b.textContent=allPro?'Cue Lab Pro ✓':proText();b.disabled=allPro;}if($('bankUnlockDialog').open)openUnlock(unlockKind);if(!$('mmPageCues').hidden)renderCueShop();syncMenu();$('privacyChoices').hidden=!(typeof window.CueLabNative?.privacyOptionsRequired==='function'&&window.CueLabNative.privacyOptionsRequired());}
function buy(id,note){purchaseNote=note;if(!Object.hasOwn(store.PRODUCTS,id))return;if(purchases.includes(id)){note.textContent='You already own this.';return;}
 if(billingNative()){note.textContent='Opening Google Play…';try{window.CueLabNative.buy(id);}catch{note.textContent='Google Play is not available right now.';}return;}
 if(TEST_BUILD){window.cueLabPurchase({id,state:'ok',message:''});return;}
 note.textContent='Purchases are in the Cue Lab app on Google Play.';}
window.cueLabProducts=list=>{if(!list||typeof list!=='object')return;for(const [id,p] of Object.entries(list)){const price=store.cleanPrice(p?.price);if(Object.hasOwn(store.PRODUCTS,id)&&price)playPrices[id]=price;}refreshStoreUI();};
window.cueLabStoreRefresh=()=>refreshStoreUI(); // after Google's consent check (shows Privacy choices when required)
const boughtNow=new Map(); // id -> time bought: kept for 60 s even if a restore that started earlier answers late
window.cueLabOwned=list=>{const recent=[...boughtNow].filter(([,t])=>Date.now()-t<60000).map(([id])=>id);purchases=store.cleanOwned([...(Array.isArray(list)?list:[]),...recent]);savePurchases();applyPurchases();};
window.cueLabPurchase=r=>{const id=typeof r?.id==='string'?r.id:'',state=r?.state,note=purchaseNote;
 if((state==='ok'||state==='owned')&&Object.hasOwn(store.PRODUCTS,id)){boughtNow.set(id,Date.now());if(!purchases.includes(id))purchases.push(id);savePurchases();applyPurchases();const g=store.PRODUCTS[id].grants;if(g.length===1&&cueSkins[g[0]]){cueChoice=g[0];try{localStorage.setItem('cue-lab-cue',cueChoice);}catch{}syncMenu();}for(const dlg of ['bankUnlockDialog','cueBuyDialog'])if($(dlg).open)$(dlg).close();if(note)note.textContent='';toast(state==='owned'?`${store.PRODUCTS[id].title} is already yours.`:`${store.PRODUCTS[id].title} is yours. Thank you!`);draw();return;}
 const msg=state==='pending'?'Payment pending. It unlocks as soon as Google confirms it.':state==='owned'?'Already yours. Restoring it now.':state==='cancel'?'':'Purchase did not go through'+(typeof r?.message==='string'&&r.message?` (${r.message.slice(0,60)})`:'')+'. If Google Play shows a charge, tap Restore purchases.';
 if(note)note.textContent=msg;else if(msg)toast(msg);};
const ownsCue=id=>id==='oak'||unlockAllCues||ownedGrants.has(id);
// Usable now: owned, earned, or on a trial from a rewarded ad.
const timedCue=id=>id==='carbon'&&progress.carbonActive(activity);
const cueUsable=id=>ownsCue(id)||timedCue(id)||cueSession.available(wallet,id);
function activateCue(){if(match&&!match.winner&&cueSession.active.has(cueChoice))return;if(!ownsCue(cueChoice)&&!timedCue(cueChoice)&&!cueSession.use(wallet,cueChoice))cueChoice='oak';saveWallet();}
function beginCueSession(kind){cueSession.begin(kind);activateCue();}
function endCueSession(){cueSession.end();if(!ownsCue(cueChoice)&&!timedCue(cueChoice)&&!cueSession.available(wallet,cueChoice))cueChoice='oak';}
let cueChoice='oak';try{cueChoice=localStorage.getItem('cue-lab-cue')||'oak';}catch{}if(!cueSkins[cueChoice]||!cueUsable(cueChoice))cueChoice='oak';
function cueSkin(){return cueSkins[cueChoice]||cueSkins.oak;}
function aimLevel(){return cueSkin().aim??0;}
showProfile();newTable('rack');
// ---- Main menu ----
function paintCueIcon(el,k){el.style.setProperty('--butt',k.butt);el.style.setProperty('--shaft',k.shaft[1]);el.style.setProperty('--tip',k.tip);}
function syncMenu(){$('mmName').textContent=profile.name&&profile.name!=='You'?profile.name:'Profile';setAvatar($('mmAvatar'),profile);$('mmCueName').textContent=cueSkin().name;paintCueIcon(document.querySelector('#mmCues .mm-cue'),cueSkin());}
function menuPage(name){if(name==='Friends')renderFriendHistory();for(const p of ['Main','Play','Level','Practice','Cues','Store','Guide','Rules','Watch','Friends'])$('mmPage'+p).hidden=p!==name;paintMenuScene(name!=='Main');}
// Resume only when there is a game to return to: a 1-on-1 in progress or a
// practice table that has been played on.
function canResume(){return (duel()&&!match.winner)||(!!match?.solo&&!match.winner&&shots>0)||(!match&&(shots>0||editing));}
// Menu background: the player as a silhouette at the table, holding today's featured cue.
// Main menu shows the room brightly; other menu pages dim it so text stays readable.
function paintMenuScene(dim=false){$('mainMenu').style.backgroundImage=(dim?'linear-gradient(#08120ce0,#08120cd0)':'linear-gradient(#08120c99,#08120c22 40%,#08120c55)')+',url("art/menu.jpg")';}
// Opening the menu never ends a cue pass or switches the cue: Practice (and a frame still in play) resume with the
// same cue; the pass ends only when a different game starts or the game is over (user: Diamond turned into Oak).
function showMenu(){$('foulNotice').hidden=true;syncProgressSummary();if(duel()&&match.winner)endCueSession();silenceTable(true);if(!cueUsable(cueChoice)&&!(match&&!match.winner)){toast(`Your ${cueSkin().name} trial has ended. Back to Oak.`);cueChoice='oak';try{localStorage.setItem('cue-lab-cue','oak');}catch{}}document.querySelectorAll('dialog[open]').forEach(d=>d.close());syncMenu();syncFeatured();paintMenuScene();menuPage('Main');$('mmResume').hidden=!canResume();$('mainMenu').hidden=false;syncPause();setTimeout(prepareCelebration,1200);}
function hideMenu(){silenceTable(false);$('mainMenu').hidden=true;syncPause();draw();}
$('mmResume').onclick=()=>{if(!duel())beginCueSession('practice');else activateCue();hideMenu();};let mmGame='eight',mmLevel='medium';
function syncPlayPage(){document.querySelectorAll('[data-mm-game]').forEach(b=>b.classList.toggle('selected',b.dataset.mmGame===mmGame));document.querySelectorAll('[data-mm-level]').forEach(b=>b.classList.toggle('on',b.dataset.mmLevel===mmLevel));}
$('mmPlay').onclick=()=>{syncPlayPage();menuPage('Play');};
// Game tiles show the real rack for each game, drawn with the game's own
// ball renderer (top-down close-up, cropped to the round tile).
function gameThumbURL(kind){
 const game=kind==='rack'||kind==='empty'?'eight':kind,size=360,c=document.createElement('canvas');c.width=c.height=size;const g=c.getContext('2d');
 let seed=7;const rnd=()=>(seed=(seed*16807)%2147483647)/2147483647;
 const rack=makeRack(game,rnd),bR=R;let balls=rack.objects;
 if(kind==='empty')balls=[{id:3,x:rack.cue.x+3,y:rack.cue.y-15},{id:0,x:rack.cue.x-2,y:rack.cue.y},{id:11,x:rack.cue.x+3,y:rack.cue.y+15}].map(b=>({...b,active:true}));
 const focus=game==='snooker'?balls.filter(b=>b.id<=15||b.id===20):balls,cx=focus.reduce((a,b)=>a+b.x,0)/focus.length,cy=focus.reduce((a,b)=>a+b.y,0)/focus.length,view=game==='snooker'?84:kind==='empty'?62:game==='nine'?66:76,k=size/view;
 const felt=g.createRadialGradient(size*.45,size*.4,size*.05,size/2,size/2,size*.75);felt.addColorStop(0,'#2f8a55');felt.addColorStop(1,'#14532f');g.fillStyle=felt;g.fillRect(0,0,size,size);
 g.globalAlpha=.06;for(let i=0;i<1400;i++){g.fillStyle=i%2?'#fff':'#000';g.fillRect(rnd()*size,rnd()*size,1.5,1.5);}g.globalAlpha=1;
 if(game==='snooker')balls=focus;const at=b=>[size/2-(b.y-cy)*k,size*(kind==='empty'?.22:.34)+(b.x-cx)*k];
 for(const b of balls){const [x,y]=at(b);paintShadow(g,x,y,bR*k);}
 for(const b of balls){const [x,y]=at(b);paintBall(g,{...b,q:undefined},x,y,bR*k,ballStyle(game));}
 setTableProfile(gameType);return c.toDataURL('image/png');
}
function decorateGameTiles(){for(const b of document.querySelectorAll('[data-mm-game],[data-mm-setup],[data-mm-watch],[data-mm-friend]')){const kind=b.dataset.mmGame||b.dataset.mmSetup||b.dataset.mmWatch||b.dataset.mmFriend;b.style.backgroundImage=`url(${gameThumbURL(kind)})`;b.classList.add('has-thumb');const ico=b.querySelector('.mm-ico');if(ico)ico.remove();if(!b.querySelector('.mm-band')){const band=document.createElement('span');band.className='mm-band';band.append(...b.querySelectorAll('b,small'));b.append(band);}}}
decorateGameTiles();

document.querySelectorAll('[data-mm-game]').forEach(b=>b.onclick=()=>{mmGame=b.dataset.mmGame;syncPlayPage();$('mmLevelTitle').textContent=gameNames[mmGame]+" · Choose your opponent’s level";menuPage('Level');});
$('mmLevelBack').onclick=()=>menuPage('Play');
document.querySelectorAll('[data-mm-level]').forEach(b=>b.onclick=()=>{mmLevel=b.dataset.mmLevel;guardNewGame(()=>{hideMenu();startMatch(mmLevel,mmGame);});});
$('mmStart').onclick=()=>guardNewGame(()=>{hideMenu();startMatch(mmLevel,mmGame);});
document.querySelectorAll('[data-mm-setup]').forEach(b=>b.onclick=()=>guardNewGame(()=>{endOnline();beginCueSession('practice');hideMenu();newTable(b.dataset.mmSetup);}));
document.querySelectorAll('.mm-back').forEach(b=>b.onclick=()=>menuPage('Main'));
document.querySelectorAll('.mm-home').forEach(b=>b.onclick=()=>menuPage('Main'));
$('mmPractice').onclick=()=>menuPage('Practice');$('mmWatch').onclick=()=>menuPage('Watch');$('mmFriends').onclick=()=>menuPage('Friends');document.querySelectorAll('[data-mm-friend]').forEach(b=>b.onclick=()=>guardNewGame(()=>startFriendGame(b.dataset.mmFriend)));document.querySelectorAll('[data-mm-watch]').forEach(b=>b.onclick=()=>guardNewGame(()=>startWatch(b.dataset.mmWatch)));$('mmSettings').onclick=()=>$('settingsDialog').showModal();$('mmGuide').onclick=()=>menuPage('Guide');$('mmRules').onclick=()=>menuPage('Rules');
$('mmProfile').onclick=()=>openProfile(false);$('profileDialog').addEventListener('close',syncMenu);
// Cue Shop: tap a cue to preview the exact guide it gives before using or buying it.
let previewCue='oak';
function drawCuePreview(id,c=$('cuePreview'),info=true){
 const k2=cueSkins[id],lvl=k2.aim,g=c.getContext('2d'),Wt=224,Ht=112,pad=22,s=(c.width-2*pad)/Wt,r=POOL_R*s,X=x=>pad+x*s,Y=y=>pad+y*s;
 g.clearRect(0,0,c.width,c.height);
 g.fillStyle='#4a2a17';g.beginPath();g.roundRect(0,0,c.width,c.height,22);g.fill();
 const felt=g.createRadialGradient(c.width/2,c.height/2,20,c.width/2,c.height/2,c.width*.6);felt.addColorStop(0,'#2f8a55');felt.addColorStop(1,'#1b5c39');g.fillStyle=felt;g.fillRect(X(0),Y(0),Wt*s,Ht*s);
 for(const [px,py] of [[0,0],[Wt/2,0],[Wt,0],[0,Ht],[Wt/2,Ht],[Wt,Ht]]){g.fillStyle='#050607';g.beginPath();g.arc(X(px),Y(py),r*1.7,0,Math.PI*2);g.fill();}
 const cueB={x:30,y:84},obj={x:95,y:58},pk={x:Wt,y:0},pd=Math.hypot(pk.x-obj.x,pk.y-obj.y),ghost={x:obj.x+(obj.x-pk.x)/pd*2*POOL_R,y:obj.y+(obj.y-pk.y)/pd*2*POOL_R};
 const dist=Math.hypot(ghost.x-cueB.x,ghost.y-cueB.y),ux=(ghost.x-cueB.x)/dist,uy=(ghost.y-cueB.y)/dist,on={x:(pk.x-obj.x)/pd,y:(pk.y-obj.y)/pd};
 let tx=ux-(ux*on.x+uy*on.y)*on.x,ty=uy-(ux*on.x+uy*on.y)*on.y;const tl=Math.hypot(tx,ty)||1;tx/=tl;ty/=tl;
 const seg=(a,b,col,w,dash)=>{g.save();g.strokeStyle=col;g.lineWidth=w;g.lineCap='round';if(dash)g.setLineDash(dash);g.beginPath();g.moveTo(X(a.x),Y(a.y));g.lineTo(X(b.x),Y(b.y));g.stroke();g.restore();};
 // full Diamond guide, faint and dashed, for comparison
 seg(cueB,ghost,'#ffffff40',3,[8,8]);{const L=Math.min(OBJECT_LINE[TOP_AIM]*guideScale(Wt),pd);seg(obj,{x:obj.x+on.x*L,y:obj.y+on.y*L},'#ffffff40',3,[8,8]);}seg(ghost,{x:ghost.x+tx*DEFLECT_LINE[TOP_AIM]*guideScale(Wt),y:ghost.y+ty*DEFLECT_LINE[TOP_AIM]*guideScale(Wt)},'#ffffff40',3,[8,8]);
 // this cue's guide
 const reach=AIM_REACH[lvl],short=dist>reach,tip=short?{x:cueB.x+ux*reach,y:cueB.y+uy*reach}:ghost;
 seg(cueB,tip,'#f2f8fb',4);
 if(!short){g.strokeStyle='#edf7ffcc';g.lineWidth=3;g.beginPath();g.arc(X(ghost.x),Y(ghost.y),r,0,Math.PI*2);g.stroke();{const L=Math.min(OBJECT_LINE[lvl]*guideScale(Wt),pd);seg(obj,{x:obj.x+on.x*L,y:obj.y+on.y*L},'#fff0cf',4);}seg(ghost,{x:ghost.x+tx*DEFLECT_LINE[lvl]*guideScale(Wt),y:ghost.y+ty*DEFLECT_LINE[lvl]*guideScale(Wt)},'#e3f2ff',3.5);}
 // balls and this cue's stick
 for(const b of [cueB,obj])paintShadow(g,X(b.x),Y(b.y),r);paintBall(g,{id:0},X(cueB.x),Y(cueB.y),r,false);paintBall(g,{id:3},X(obj.x),Y(obj.y),r,false);
 g.save();g.translate(X(cueB.x),Y(cueB.y));g.rotate(Math.atan2(uy,ux));const back=r+6,sh=g.createLinearGradient(0,-6,0,6);sh.addColorStop(0,k2.shaft[0]);sh.addColorStop(.5,k2.shaft[1]);sh.addColorStop(1,k2.shaft[2]);g.fillStyle=sh;g.beginPath();g.moveTo(-back,-2.5);g.lineTo(-back-300,-7);g.lineTo(-back-300,7);g.lineTo(-back,2.5);g.closePath();g.fill();g.fillStyle=k2.butt;g.fillRect(-back-298,-6.6,100,13.2);g.fillStyle=k2.ring;g.fillRect(-back-190,-6,3,12);g.fillStyle=k2.tip;g.fillRect(-back-3,-2.8,4,5.6);g.restore();
if(!info)return;
 const owned=ownsCue(id);$('cpName').textContent=`${k2.name} · ${cuePrice(id)}`;$('cpEarn').textContent=owned?'': 'Buy to keep, or watch an ad for one match or practice session.';
 $('cpAim').textContent=`Aim ${lvl+1} of ${OBJECT_LINE.length} · ${GUIDE_WORD[lvl]} object-ball line towards the pocket`;
 $('cpAction').textContent=id===cueChoice?(owned?'In use':timedCue(id)?'In use · 24-hour reward':(cueSession.active.has(id)?'In use · this session':'Ready · one session')):timedCue(id)?'Use 24-hour reward':cueUsable(id)?'Use this cue':'Get this cue';$('cpAction').disabled=id===cueChoice;$('cpBuyPermanent').hidden=owned||!cueUsable(id);
}
function openCueOptions(){const id=previewCue,k2=cueSkins[id];$('cueBuyTitle').textContent=`${k2.name} cue`;$('cueBuyText').textContent=`${GUIDE_WORD[k2.aim][0].toUpperCase()+GUIDE_WORD[k2.aim].slice(1)} object-ball line. Buy to keep this cue, or watch an ad to use it for one 1 on 1 match, friend match or practice session.`;$('cueBuyPrice').textContent=`Buy · ${cuePrice(id)}`;$('cueBuyNote').textContent='';$('cueBuyDialog').showModal();}
$('cpBuyPermanent').onclick=openCueOptions;
$('cpAction').onclick=()=>{const id=previewCue;if(!cueUsable(id)){openCueOptions();return;}cueChoice=id;if($('mainMenu').hidden)activateCue();try{localStorage.setItem('cue-lab-cue',cueChoice);}catch{}syncMenu();renderCueShop();draw();};
// Cue Shop tabs: every cue, or just the player's own collection.
let cueTab='all';
for(const t of document.querySelectorAll('#cueTabs button'))t.onclick=()=>{cueTab=t.dataset.tab;if(cueTab==='mine'&&!ownsCue(previewCue))previewCue=cueChoice;renderCueShop();};
function renderCueShop(){const list=$('mmCueList');list.replaceChildren();document.querySelectorAll('#cueTabs button').forEach(t=>t.classList.toggle('on',t.dataset.tab===cueTab));$('myCueCount').textContent=Object.keys(cueSkins).filter(ownsCue).length;for(const [id,k] of Object.entries(cueSkins)){if(cueTab==='mine'&&!ownsCue(id))continue;const owned=ownsCue(id),b=document.createElement('button');b.className='cue-card'+(id===previewCue?' selected':'')+(owned?'':' locked');const bar=document.createElement('img');bar.className='cue-art';bar.alt='';bar.src=`art/cue-${id}.jpg`;const t=document.createElement('b');t.textContent=k.name;const dots=document.createElement('small');dots.className='mm-aim';dots.textContent='●'.repeat(k.aim+1)+'○'.repeat(TOP_AIM-k.aim);const sm=document.createElement('small');sm.className='mm-price';sm.textContent=id===cueChoice?(owned?'In use':timedCue(id)?'In use · 24-hour reward':(cueSession.active.has(id)?'This session':'One-session pass')):owned?(k.price?'Owned':'Free'):timedCue(id)?'24-hour reward':(wallet.rentals[id]||0)>0?'One-session pass':cuePrice(id);const benefit=document.createElement('small');benefit.className='cue-benefit';benefit.textContent=GUIDE_WORD[k.aim][0].toUpperCase()+GUIDE_WORD[k.aim].slice(1)+' object-ball guide';const earn=document.createElement('small');earn.className='cue-earn';earn.textContent=owned?(id==='oak'?'Included with Cue Lab':'In your collection'):'Buy or watch an ad';b.setAttribute('aria-pressed',String(id===previewCue));b.setAttribute('aria-label',`${k.name}: ${benefit.textContent}, ${sm.textContent}`);b.append(bar,t,benefit,earn,sm);b.onclick=()=>{previewCue=id;renderCueShop();};list.append(b);}drawCuePreview(previewCue);}
$('mmCues').onclick=()=>{previewCue=cueChoice;renderCueShop();menuPage('Cues');};
$('mmStore').onclick=()=>{$('storeNote').textContent='';renderStore();menuPage('Store');};
// Featured cue on the main menu: a paid cue you don't own yet, changing daily.
function featuredCue(){const paid=Object.keys(cueSkins).filter(id=>cueSkins[id].price&&!ownsCue(id));return paid.length?paid[Math.floor(Date.now()/864e5)%paid.length]:cueChoice;}
function syncFeatured(){const id=featuredCue(),k=cueSkins[id];drawCuePreview(id,$('featuredPreview'),false);$('featName').textContent=k.name+(k.price?' \u00b7 '+cuePrice(id):'');$('featAim').textContent=GUIDE_WORD[k.aim][0].toUpperCase()+GUIDE_WORD[k.aim].slice(1)+' object-ball line';$('mmFeatured').querySelector('small').textContent=ownsCue(id)&&!k.price?'YOUR CUE':ownsCue(id)?'YOUR CUE':"TODAY'S CUE";}
$('mmFeatured').onclick=()=>{previewCue=featuredCue();renderCueShop();menuPage('Cues');};
$('closeCueBuy').onclick=()=>$('cueBuyDialog').close();
$('cueBuyPrice').onclick=()=>{if(store.CUE_PRODUCT[previewCue])buy(store.CUE_PRODUCT[previewCue],$('cueBuyNote'));};$('cueProBuy').onclick=()=>buy(store.proProduct(firstSeen),$('cueBuyNote'));
$('cueTrial').onclick=()=>{const id=previewCue;rewardedAd(()=>{const left=eco.rentCue(wallet,id);saveWallet();cueChoice=id;if($('mainMenu').hidden)activateCue();try{localStorage.setItem('cue-lab-cue',cueChoice);}catch{}$('cueBuyDialog').close();syncMenu();renderCueShop();draw();toast(`${cueSkins[id].name} ready for one match or practice session.`);},$('cueBuyNote'));};

$('closeCues').onclick=()=>$('cueDialog').close();
// Header messages: never cut. When a message needs more than two lines, its text shrinks until it fits.
function fitHeaderText(){for(const el of [$('matchStatus'),$('toast')]){if(!el)continue;el.style.removeProperty('font-size');if(!el.textContent||!el.clientWidth)continue;let fs=parseFloat(getComputedStyle(el).fontSize)||11;
 // The room the header bar really shows (its own height less padding), not only the text's own box: two lines
 // that fit the box but not the bar would lose the tops and bottoms of the letters.
 const pill=el.closest('.status-pill'),ps=pill&&getComputedStyle(pill),room=pill?pill.clientHeight-parseFloat(ps.paddingTop)-parseFloat(ps.paddingBottom):Infinity;
 while((el.scrollHeight>Math.min(el.clientHeight,room)+1||el.scrollWidth>el.clientWidth+1)&&fs>7){fs-=.5;el.style.setProperty('font-size',fs+'px','important');}}}
{const watch=new MutationObserver(()=>requestAnimationFrame(fitHeaderText));for(const id of ['matchStatus','toast'])watch.observe($(id),{childList:true,characterData:true,subtree:true});addEventListener('resize',()=>requestAnimationFrame(fitHeaderText));}
// Change cue from Settings during any game: the cues you own, have earned or are trying.
function renderCuePicker(){const list=$('cueList');list.replaceChildren();for(const id of Object.keys(cueSkins)){if(!cueUsable(id))continue;const k=cueSkins[id],b=document.createElement('button');b.type='button';b.className='cue-pick'+(id===cueChoice?' on':'');const n=document.createElement('b');n.textContent=k.name;const s=document.createElement('small');s.textContent=GUIDE_WORD[k.aim][0].toUpperCase()+GUIDE_WORD[k.aim].slice(1)+' object-ball line'+(ownsCue(id)?'':' · trial')+(id===cueChoice?' · in use':'');b.append(n,s);b.onclick=()=>{cueChoice=id;if($('mainMenu').hidden)activateCue();try{localStorage.setItem('cue-lab-cue',cueChoice);}catch{}syncMenu();syncCueSetting();$('cueDialog').close();draw();toast(k.name+' cue in use');};list.append(b);}
 if(Object.keys(cueSkins).some(id=>!cueUsable(id))){const m=document.createElement('p');m.className='cue-more';m.textContent='More cues are in the Cue Shop on the Home screen.';list.append(m);}}
// The cue in use, as a small caption under the Change cue button (not inside it).
function syncCueSetting(){$('settingsCueName').textContent='In use · '+cueSkin().name;}
$('settingsCue').onclick=()=>{$('settingsDialog').close();renderCuePicker();$('cueDialog').showModal();};
$('settingsDialog').addEventListener('toggle',syncCueSetting);syncCueSetting();
$('playMenu').onclick=showMenu;
$('leaveGame').textContent=match?.tournamentId?'Leave tournament':'Leave';$('move').hidden=true;
// Starting a game from the menu hides it.
for(const id of ['playDialog','setups'])$(id).addEventListener('close',()=>{if(!$('mainMenu').hidden&&(document.activeElement?.dataset?.difficulty||document.activeElement?.dataset?.setup))hideMenu();});
document.querySelectorAll('[data-difficulty],[data-setup]').forEach(b=>b.addEventListener('click',hideMenu));
// A finished game never sits stale: the result offers Play again or Menu, and
// returns to the menu by itself after a few seconds.
let resultTimer=0;new MutationObserver(()=>{clearTimeout(resultTimer);// The result screen stays until the player chooses Play again, Menu or close.
if($('matchResult').open){}else{stopConfetti();if(pendingAd){const k=pendingAd;pendingAd=null;setTimeout(()=>maybeInterstitial(k),250);}}}).observe($('matchResult'),{attributes:true,attributeFilter:['open']});
function nextCueText(){return '';}
// Head-to-head record with each friend, kept on this device: online games
// under the friend's username, take-turns games under "Friend".
const FRIEND_KEY='cue-lab-friend-record';
function friendRecords(){try{const r=JSON.parse(localStorage.getItem(FRIEND_KEY)||'{}');return r&&typeof r==='object'&&!Array.isArray(r)?r:{};}catch{return {};}}
function recordFriend(name,mode,meWon){
 if(!match)return null;if(match.recorded)return typeof match.recorded==='object'?match.recorded:null;
 const all=friendRecords(),label=String(name||'Friend').slice(0,24),key=mode+':'+label.toLowerCase();
 const old=all[key],r={name:label,mode,me:(+old?.me|0)+(meWon?1:0),them:(+old?.them|0)+(meWon?0:1),at:Date.now()};all[key]=r;
 for(const k of Object.keys(all).sort((a,b)=>(+all[b]?.at||0)-(+all[a]?.at||0)).slice(30))delete all[k];
 try{localStorage.setItem(FRIEND_KEY,JSON.stringify(all));}catch{}
 match.recorded=r;renderFriendHistory();return r;
}
// Scores are kept per online friend and shown only while connected to that friend
// (match start and result), never as a list of everyone on the Friends page.
function renderFriendHistory(){
 const box=$('friendHistory');if(!box)return;box.hidden=true;box.replaceChildren();return;
 const rows=Object.values(friendRecords()).filter(r=>r&&typeof r.name==='string').sort((a,b)=>(+b.at||0)-(+a.at||0)).slice(0,4);
 box.hidden=!rows.length;if(!rows.length)return box.replaceChildren();
 const head=document.createElement('b');head.textContent='Score history';
 box.replaceChildren(head,...rows.map(r=>{const row=document.createElement('span');row.className='fh-row';const n=document.createElement('span');n.className='fh-name';n.textContent=r.name;const sc=document.createElement('span');sc.className='fh-score';sc.textContent=`${+r.me|0} – ${+r.them|0}`;const m=document.createElement('small');m.textContent=r.mode==='online'?'Online':'Play with Friend';row.append(n,m,sc);return row;}));
}
function headToHead(r,me,them){return r?`Head to head: ${me} ${r.me} – ${r.them} ${them}`:'';}
function showFriendResult(detail){progress.record(activity,match.activityId||(match.activityId=crypto.randomUUID()),match.winner==='human');saveActivity();
 const winner=match.winner==='human'?match.playerAName:match.opponentName;
 eco.finishFriendGame(wallet);saveWallet();pendingAd='match';
 $('matchResult').classList.add('won');$('matchResult').classList.remove('lost');$('resultRibbon').textContent='CONGRATULATIONS';
 $('winnerText').textContent=`${winner} wins the frame!`;$('resultReward').textContent='';$('resultLine').textContent='';
 $('resultDetail').textContent=detail+(match.game==='snooker'&&match.scores?` · ${match.scores.human} – ${match.scores.cpu}`:'');$('resultTrophy').innerHTML=TROPHY_SVG;
 $('resultAvatar').replaceChildren(($(match.winner==='human'?'humanAvatar':'cpuAvatar').firstElementChild)?.cloneNode(true)||'');
 showResultCard();playCelebration();startConfetti();
}
function showOnlineResult(detail){progress.record(activity,match.activityId||(match.activityId=crypto.randomUUID()),match.winner==='human');saveActivity();
 const won=match.winner==='human',me=profile.name&&profile.name!=='You'?profile.name:'You',them=match.opponentName;
 eco.finishFriendGame(wallet);saveWallet();pendingAd='match';rematch={mine:false,theirs:false,game:match.game,role:match.role,opponent:match.opponentName,frame:(match.onlineFrame||0)+1};clearTimeout(rematchTimer);rematchTimer=setTimeout(()=>{rematch=null;finishOnline();},120000);
 $('matchResult').classList.toggle('won',won);$('matchResult').classList.toggle('lost',!won);$('resultRibbon').textContent=won?'CONGRATULATIONS':'FRAME OVER';
 $('winnerText').textContent=won?'You win the frame!':them+' wins the frame';
 $('resultLine').textContent=match.message&&/left the game/.test(match.message)?match.message:'';
 $('resultDetail').textContent=detail+' · online'+(match.game==='snooker'&&match.scores?` · ${match.scores.human} – ${match.scores.cpu}`:'');$('resultReward').textContent=headToHead(recordFriend(them,'online',won),me==='You'?'You':me,them);$('resultTrophy').innerHTML=won?TROPHY_SVG:'';
 $('resultAvatar').replaceChildren(($(won?'humanAvatar':'cpuAvatar').firstElementChild)?.cloneNode(true)||'');
 showResultCard();if(won){playCelebration(!!match.tournamentId&&activity.tournament.status==='won');startConfetti();}else playConsolation();
}
function showWatchResult(detail){
 const a=match.playerAName,b=match.opponentName||opponentName,winner=match.winner==='human'?a:b;
 eco.finishWatch(wallet);saveWallet();pendingAd='watch';
 $('matchResult').classList.remove('won');$('matchResult').classList.add('lost');$('resultRibbon').textContent='FRAME OVER';
 $('winnerText').textContent=`${winner} wins the frame`;$('resultLine').textContent='';
 $('resultDetail').textContent=detail+(match.game==='snooker'&&match.scores?` · ${match.scores.human} – ${match.scores.cpu}`:'');$('resultReward').textContent='';$('resultTrophy').innerHTML='';
 $('resultAvatar').replaceChildren(($(match.winner==='human'?'humanAvatar':'cpuAvatar').firstElementChild)?.cloneNode(true)||'');
 showResultCard();
}
// End of a frame. A win gets the celebration: poppers and confetti, a fanfare with applause and a trophy.
// The card states the result plainly (no cheer or consolation lines).
let pendingAd=null;
// The result card's photo circle is hidden when there is no photo for it (user, 4 Dec 2026: a practice frame that
// ends without clearing the table copied the absent computer's photo, leaving a blank circle).
function showResultCard(){const a=$('resultAvatar');a.style.display=a.firstElementChild?'':'none';$('matchResult').showModal();}
function showResult(detail){
 if(match.watch)return showWatchResult(detail);
 if(match.online)return showOnlineResult(detail);
 if(match.friend)return showFriendResult(detail);
 const won=match.winner==='human',me=profile.name&&profile.name!=='You'?profile.name:'You',them=match.opponentName||opponentName;
 if(!match.solo){if(match.tournamentId){progress.finishRound(activity,won);}else progress.record(activity,match.activityId||(match.activityId=crypto.randomUUID()),won);saveActivity();}
 if(!match.solo){eco.finishMatch(wallet,{won,difficulty:match.difficulty});saveWallet();pendingAd='match';}
 $('resultReward').textContent='';
 $('matchResult').classList.toggle('won',won);$('matchResult').classList.toggle('lost',!won);
 $('resultRibbon').textContent=won?'CONGRATULATIONS':match.solo?'FRAME OVER':'FRAME OVER';
 $('winnerText').textContent=won?(match.solo?'You cleared the table!':'You win the frame!'):(match.solo?'Frame over':them+' wins the frame');
 $('resultLine').textContent='';
 const score=match.game==='snooker'&&match.scores?` · ${match.scores.human} – ${match.scores.cpu}`:'';
 $('resultDetail').textContent=detail+score;
 if(match.tournamentId){pendingAd=null;const t=activity.tournament;$('rematch').textContent=t.status==='ready'?'Next round':'View tournament';$('resultReward').textContent=t.status==='won'?'Tournament champion · trophy earned':t.status==='ready'?progress.rounds[t.round]+' awaits':'';}
 if(match.tournamentId){const t=activity.tournament,champion=t.status==='won';$('resultRibbon').textContent=champion?'TOURNAMENT CHAMPION':won?'ROUND WON':'ELIMINATED';$('winnerText').textContent=champion?'You won the tournament!':won?'You advance to the '+progress.rounds[t.round].toLowerCase():'Sorry, you are out of the tournament';$('resultDetail').textContent='Tournament level: '+difficultyNames[t.level]+score;$('resultLine').textContent=champion?(t.level!=='easy'?'Congratulations! Trophy earned · Carbon cue unlocked for 24 hours.':'Congratulations! Your tournament trophy is earned.'):won?'One step closer to the cup.':'View the bracket to see who won the cup.';$('resultReward').textContent=($('resultReward').textContent?$('resultReward').textContent+' · ':'')+`Today’s matches: ${progress.dailyMatches(activity)}/5`;}
 $('resultTrophy').innerHTML=won&&(!match.tournamentId||activity.tournament.status==='won')?TROPHY_SVG:'';
 if(won)setAvatar($('resultAvatar'),profile);else $('resultAvatar').replaceChildren($('cpuAvatar').firstElementChild?.cloneNode(true)||'');
 showResultCard();
 if(won){playCelebration(!!match.tournamentId&&activity.tournament.status==='won');startConfetti();}else playConsolation();
}
const TROPHY_SVG='<svg viewBox="0 0 64 64"><defs><linearGradient id="tg" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#f3ead2"/><stop offset=".45" stop-color="#d9c498"/><stop offset="1" stop-color="#8f7746"/></linearGradient></defs><path d="M18 8h28v10c0 10-6 17-14 17S18 28 18 18Z" fill="url(#tg)"/><path d="M18 12H9c0 9 5 13 11 13M46 12h9c0 9-5 13-11 13" fill="none" stroke="#c5ab78" stroke-width="3.5"/><path d="M28 34h8v9h-8Z" fill="#b39a68"/><path d="M20 44h24l3 9H17Z" fill="url(#tg)"/><path d="M15 53h34v5H15Z" fill="#5b3a24"/><path d="M24 12l3 6M33 11v10" stroke="#fff8" stroke-width="2.5" stroke-linecap="round"/></svg>';
// Confetti: party poppers fire from both bottom corners, then a soft fall.
let confettiRaf=0;
function stopConfetti(){cancelAnimationFrame(confettiRaf);confettiRaf=0;const c=$('confetti');c.getContext('2d').clearRect(0,0,c.width,c.height);}
function startConfetti(){
 // Poppers burst from both bottom corners, then confetti rains from the top for
 // ~5 s. Pieces fall at a paper-like terminal speed scaled to the screen height,
 // so the rain lasts as long on a short landscape phone as on a tall screen.
 const c=$('confetti'),g=c.getContext('2d'),dpr=Math.min(2,window.devicePixelRatio||1),Wd=innerWidth,Hd=innerHeight;c.width=Wd*dpr;c.height=Hd*dpr;g.setTransform(dpr,0,0,dpr,0,0);
 const colours=['#d9c498','#b39a68','#eae6db','#ffffff','#5fd3a0','#2f6b55','#c5a35a','#f3ead2'],parts=[],gravity=Hd*1.6,terminal=Hd*.28;
 const piece=(x,y,vx,vy,i)=>({x,y,vx,vy,rot:Math.random()*6,vr:(Math.random()-.5)*12,w:5+Math.random()*6,h:8+Math.random()*8,col:colours[i%colours.length],ribbon:Math.random()<.22,phase:Math.random()*6,life:0});
 const burst=(x,y,dir,n)=>{for(let i=0;i<n;i++){const a=dir+(Math.random()-.5)*.9,v=Hd*(1.9+Math.random()*1.3);parts.push(piece(x,y,Math.cos(a)*v,Math.sin(a)*v,i));}};
 const fire=k=>{burst(0,Hd,-Math.PI/3.1,Math.round(90*k));burst(Wd,Hd,-Math.PI+Math.PI/3.1,Math.round(90*k));};
 fire(1);const later=[setTimeout(()=>fire(.7),650)];
 const start=performance.now(),rainUntil=start+5200,end=start+7500;let last=start,rained=0;cancelAnimationFrame(confettiRaf);
 const step=now=>{const dt=Math.min(.05,(now-last)/1000);last=now;g.clearRect(0,0,Wd,Hd);
  if(now<rainUntil){const due=Math.floor((now-start)/1000*38);for(;rained<due;rained++)parts.push(piece(Math.random()*Wd,-12-Math.random()*20,(Math.random()-.5)*Wd*.05,terminal*(.4+Math.random()*.5),rained));}
  const fade=now>end-1300?Math.max(0,(end-now)/1300):1;
  for(let i=parts.length-1;i>=0;i--){const p=parts[i];p.life+=dt;p.vy+=gravity*dt;p.vx*=1-1.5*dt;if(p.vy>terminal)p.vy+=(terminal-p.vy)*Math.min(1,4*dt);
   p.x+=p.vx*dt+Math.sin(p.life*5+p.phase)*Hd*.06*dt;p.y+=p.vy*dt;p.rot+=p.vr*dt;if(p.y>Hd+30){parts.splice(i,1);continue;}
   g.globalAlpha=fade;g.save();g.translate(p.x,p.y);g.rotate(p.rot);g.fillStyle=p.col;g.strokeStyle=p.col;
   if(p.ribbon){g.lineWidth=2.4;g.beginPath();for(let s=0;s<=14;s++)g.lineTo(Math.sin(s*.9+p.life*8)*4,s*2.2-15);g.stroke();}else g.fillRect(-p.w/2,-p.h/2,p.w,p.h*Math.abs(Math.cos(p.life*7+p.phase)));g.restore();}
  g.globalAlpha=1;if(now<end&&$('matchResult').open)confettiRaf=requestAnimationFrame(step);else{later.forEach(clearTimeout);stopConfetti();}};
 confettiRaf=requestAnimationFrame(step);
}

$('resultPractice').onclick=()=>{resetTournament();showMenu();};$('closeResult').onclick=()=>{resetTournament();showMenu();};
syncMenu();showMenu();if(!validUsername(profile.name||''))setTimeout(()=>openProfile(true),400);else setTimeout(()=>syncAccount(true),1500);
// Reopened mid-game: reconnect to the saved online game and take our seat back.
setTimeout(()=>{let saved=null;try{saved=JSON.parse(localStorage.getItem(ONLINE_KEY)||'null');}catch{}if(!saved)return;if(!validCode(saved.code)||!['host','guest'].includes(saved.role)||Date.now()-(saved.at||0)>2*3600e3){forgetOnline();return;}
 onlineRoom={code:saved.code,role:saved.role};rejoining=true;toast('Reconnecting to your online game…');setOnlineStatus('Reconnecting to your online game…');reconnectOnline();},900);

function syncPotRacks(){for(const id of ['potRackLeft','potRackRight']){$(id).replaceChildren();$(id).hidden=true;}if(!match||duel()||match.game==='snooker'||(eightLike(match.game)&&boardSize!=='medium'))return;for(const b of objects.filter(b=>b.active===false)){let rack='potRackRight';if(eightLike(match.game)){const group=b.id>=9?'stripes':b.id<=7?'solids':null;rack=group&&group===match.groups?.human?'potRackLeft':'potRackRight';}const dot=document.createElement('span');dot.style.backgroundImage=`url(${ballIconURL(b.id,ballStyle(),16)})`;dot.title='Ball '+b.id;dot.className='ball3d';$(rack).append(dot);$(rack).hidden=false;}}

// Open the spin panel in the corner farthest from the action: cue ball, the
// contact point, the object ball and where the cue ball will finish.
function placeSpinPanel(panel=$('spinPanel')){const end=aimHit(),finish=prediction?.end[0];
 // Try each docking spot, measure what the panel would really cover on the
 // table, and keep the one that hides the least of the shot: object ball and
 // contact point first, then the cue ball and the aim line, then the finish.
 const points=[[cue,3],[end,4],[end.hit,4],[finish?.active!==false?finish:null,1.5],...[.25,.5,.75].map(t=>[{x:cue.x+(end.x-cue.x)*t,y:cue.y+(end.y-cue.y)*t},1]),...active().filter(b=>b!==end.hit&&end.hit&&Math.hypot(b.x-end.hit.x,b.y-end.hit.y)<18).map(b=>[b,.5]),...(panel.id==='measurePanel'?[[active().find(b=>b.id===+$('coachBall').value),8]]:[])].filter(([p])=>p);
 const spots=[];for(const side of ['right','left','centre'])for(const top of [true,false])spots.push({side,top});
 const apply=({side,top})=>{const centre=side==='centre';panel.style.transform=centre?'translateX(-50%)':'';panel.style.left=centre?'50%':side==='left'?'82px':'auto';panel.style.right=centre||side==='left'?'auto':'82px';panel.style.top=top?'52px':'auto';panel.style.bottom=top?'auto':'40px';};
 let best=null;for(const spot of spots){apply(spot);const r=panel.getBoundingClientRect(),a=tablePoint({clientX:r.left,clientY:r.top}),b=tablePoint({clientX:r.right,clientY:r.bottom}),x0=Math.min(a.x,b.x),x1=Math.max(a.x,b.x),y0=Math.min(a.y,b.y),y1=Math.max(a.y,b.y);let cost=0,clear=Infinity;for(const [p,w] of points){if(p.x>x0-R&&p.x<x1+R&&p.y>y0-R&&p.y<y1+R)cost+=w;clear=Math.min(clear,Math.hypot(p.x-(x0+x1)/2,p.y-(y0+y1)/2));}const score=cost*1000-clear;if(!best||score<best.score)best={...spot,score};}
 apply(best);}
// Round pickers drive the (hidden) selects so existing game code is unchanged.
function syncPickers(){document.querySelectorAll('#clothSwatches button').forEach(b=>b.classList.toggle('on',b.dataset.cloth===$('clothColour').value));document.querySelectorAll('#sizePills button').forEach(b=>{b.classList.toggle('on',b.dataset.size===$('boardSize').value);b.disabled=$('boardSize').disabled;});}
for(const b of document.querySelectorAll('#clothSwatches button'))b.onclick=()=>{$('clothColour').value=b.dataset.cloth;$('clothColour').dispatchEvent(new Event('change'));syncPickers();};
for(const b of document.querySelectorAll('#sizePills button'))b.onclick=()=>{if($('boardSize').disabled)return;$('boardSize').value=b.dataset.size;$('boardSize').dispatchEvent(new Event('change'));syncPickers();};
for(const id of ['clothColour','boardSize']){$(id).addEventListener('change',syncPickers);$(id).addEventListener('input',syncPickers);}
$('settingsDialog').addEventListener('click',syncPickers);new MutationObserver(syncPickers).observe($('settingsDialog'),{attributes:true,attributeFilter:['open']});syncPickers();
// Test build only: read-only state and a win trigger for automated checks.
if(TEST_BUILD)window.cueLabQA={state:()=>({angle,pullK,remotePull,paused,playing,thinking,turn:match?.turn,winner:match?.winner,shots,cpuLost:match?.cpuLost??0,clock:clockDeadline?Math.ceil((clockDeadline-performance.now())/1000):null,saved:pausedRemaining?Math.ceil(pausedRemaining/1000):0}),win:(who='human')=>{if(!match)return;match.winner=who;showResult('Test frame');}};

// ---------------- Online play with a friend ----------------
// Each phone plays its own shots and sends them; the other phone replays them
// with the same physics. The shooter's final table is authoritative if the two
// ever differ. Moves are only accepted on the opponent's turn, in order, once.
let onlineSeq=0,lastRemote=-1,onlineQueue=[],onlinePending=null,onlineGame='eight',onlineHosting=null;
// onlineRoom: the game this phone belongs to. If the connection drops (app in
// the background while sharing the code, network change), the server keeps the
// room and we reconnect and take our seat back.
let codeTimer=0,onlineRoom=null,reconnectTimer=0,reconnectTries=0;
const link=new OnlineLink({onPong:()=>gotPong(),onMessage:onOnline,onClose:()=>{if(onlineRoom){setOnlineStatus('Reconnecting…');if(match?.online&&!match.winner)toast('Connection lost. Reconnecting…');scheduleReconnect(1000);}else setOnlineStatus('Disconnected.');}});
function scheduleReconnect(ms){clearTimeout(reconnectTimer);if(!onlineRoom)return;reconnectTimer=setTimeout(reconnectOnline,ms);}
let reconnecting=false;
async function reconnectOnline(){
 clearTimeout(reconnectTimer);if(!onlineRoom||link.connected||reconnecting)return;reconnecting=true;
 try{await link.open(await account.idToken());reconnectTries=0;pingAt=0;link.send({a:'resume',code:onlineRoom.code});}
 catch{reconnectTries++;if(reconnectTries>40){reconnecting=false;onlineLost('Could not reconnect. The online game has ended.');return;}scheduleReconnect(Math.min(15000,1500*reconnectTries));}
 finally{reconnecting=false;}
}
document.addEventListener('visibilitychange',()=>{if(!document.hidden&&onlineRoom&&!link.connected)reconnectOnline();});
addEventListener('online',()=>{if(onlineRoom&&!link.connected)reconnectOnline();});
function onlineLost(msg,winner=null){if(rematch){rematch=null;clearTimeout(rematchTimer);if($('matchResult').open)$('resultLine').textContent=msg;}forgetOnline();rejoining=false;const r=onlineRoom;onlineRoom=null;clearTimeout(reconnectTimer);link.close(true);$('onlineInvite').hidden=true;if(match?.online&&!match.winner){cancelAnimationFrame(raf);playing=false;display=null;if(winner){match.winner=winner;match.message=msg;showResult(gameNames[match.game]);}else{match=null;stopClock();setLocked(false);showMenu();menuPage('Friends');setOnlineStatus(msg);}}else if(r)setOnlineStatus(msg);}
function onlineSend(d){onlineSeq++;link.send({a:'move',d:{n:onlineSeq,...d}});saveOnline();}
// The current online game survives an app restart: reopening rejoins it.
const ONLINE_KEY='cue-lab-online';
function saveOnline(){if(!onlineRoom)return;try{localStorage.setItem(ONLINE_KEY,JSON.stringify({...onlineRoom,game:match?.game||onlineHosting?.game,opponent:match?.opponentName||null,seq:onlineSeq,last:lastRemote,at:Date.now()}));}catch{}}
function forgetOnline(){try{localStorage.removeItem(ONLINE_KEY);}catch{}}
let rejoining=false;
// Online rematch: both players tap Play again on the result card; a new frame starts in the same room (no new
// code), the same rack on both phones, the break alternating (the host breaks frames 1, 3, 5…).
let rematch=null,rematchTimer=0;
function startRematch(){const r=rematch;rematch=null;clearTimeout(rematchTimer);if(!r||!onlineRoom)return;$('matchResult').close();resetOnlineGame();hideMenu();
 startMatch('medium',r.game,false,null,{role:r.role,opponent:r.opponent,frame:r.frame});const mine=match.turn==='human';toast(mine?'New frame · your break':`New frame · ${r.opponent} breaks`);saveOnline();}
function finishOnline(){forgetOnline();onlineRoom=null;clearTimeout(reconnectTimer);clearTimeout(codeTimer);const ws=link.ws;setTimeout(()=>{if(!onlineRoom&&!onlineHosting&&link.ws===ws)endOnline();},4000);}
function resetOnlineGame(){lastContact=performance.now();remotePull=false;stateV=0;peerBack();onlineSeq=0;lastRemote=-1;onlineQueue=[];onlinePending=null;awaitingState=false;clearTimeout(stateTimer);lastAim='';pingAt=0;theirRttAt=0;}
function endOnline(){if(match?.online&&!match.winner&&!match.recorded&&match.opponentName)recordFriend(match.opponentName,'online',false);forgetOnline();resetOnlineGame();onlineRoom=null;clearTimeout(reconnectTimer);if(link.connected)link.send({a:'leave'});link.close(true);onlineQueue=[];onlinePending=null;onlineHosting=null;$('onlineInvite').hidden=true;}
function setOnlineStatus(t){$('onlineStatus').textContent=t;}
const ONLINE_ERRORS={not_found:'No open game with that code. Check it with your friend.',bad_code:'Codes are 8 letters and numbers.',busy:'Server busy, please try again.',server:'Something went wrong. Please try again.',no_opponent:'Your friend has not joined yet.',expired:'That code has expired. Ask your friend to generate a new one.'};
function onOnline(m){
 if(m.t==='created'){onlineHosting={code:m.code,game:m.game};clearTimeout(codeTimer);codeTimer=setTimeout(()=>{if(onlineHosting?.code===m.code){endOnline();setOnlineStatus('Your code expired after 10 minutes. Generate a new code.');}},10*60*1000);onlineRoom={code:m.code,role:'host'};$('onlineCode').textContent=m.code.slice(0,4)+' '+m.code.slice(4);$('onlineInvite').hidden=false;setOnlineStatus('Waiting for your friend to join…');saveOnline();return;}
 if(m.t==='opponent'&&onlineHosting){const g=onlineHosting.game;onlineHosting=null;resetOnlineGame();$('onlineInvite').hidden=true;hideMenu();startMatch('medium',g,false,null,{role:'host',opponent:m.name});toast(`${m.name} joined. Your break.`);saveOnline();return;}
 if(m.t==='joined'){onlineRoom={code:m.code,role:'guest'};resetOnlineGame();hideMenu();startMatch('medium',m.game,false,null,{role:'guest',opponent:m.opponent});toast(`Joined ${m.opponent}'s game. ${m.opponent} breaks.`);saveOnline();return;}
 if(m.t==='move'&&m.d.kind==='choice'&&/^emo:[0-7]$/.test(m.d.call||'')){showEmote(+m.d.call.slice(4),match?.opponentName||'Friend');return;}
 if(m.t==='move'&&m.d.kind==='choice'&&m.d.call==='rematch'){if(rematch){rematch.theirs=true;if(rematch.mine)startRematch();else{$('resultLine').textContent=`${rematch.opponent} wants to play again · tap Play again`;toast(`${rematch.opponent} wants to play again`);}}return;}
 if(m.t==='move'){if(m.d.kind==='aim'){showRemoteAim(m.d);return;}if(m.d.kind==='net'){theirNet(+m.d.call.slice(4));return;}if(match?.online&&(!match.winner||m.d.kind==='state')){onlineQueue.push(m.d);processOnline();}return;}
 if(m.t==='left'){onlineLost(match?.online&&!match.winner?`${match.opponentName} left the game.`:'Your friend left.','human');return;}
 if(m.t==='resumed'){
  theirRttAt=performance.now();if(m.here)peerBack();else startForfeit();
  if(rejoining){rejoining=false;const saved=(()=>{try{return JSON.parse(localStorage.getItem(ONLINE_KEY)||'null');}catch{return null;}})();
   if(m.opponent){resetOnlineGame();onlineSeq=saved?.seq||0;lastRemote=saved?.last??-1;hideMenu();startMatch('medium',m.game,false,null,{role:m.role,opponent:m.opponent});toast(`Back in your game with ${m.opponent}.`);saveOnline();return;}
   onlineHosting={code:m.code,game:m.game};$('onlineCode').textContent=m.code.slice(0,4)+' '+m.code.slice(4);$('onlineInvite').hidden=false;menuPage('Friends');setOnlineStatus('Waiting for your friend to join…');return;}
  if(match?.online&&!match.winner){toast(m.here?'Reconnected.':`Reconnected · waiting for ${match.opponentName}`);if(m.here)resyncPeer();return;}
  if(onlineHosting){if(m.opponent)onOnline({t:'opponent',name:m.opponent});else setOnlineStatus('Waiting for your friend to join…');return;}
  return;
 }
 if(m.t==='away'){setNet('cpu','off');if(match?.online&&!match.winner){toast(`${match.opponentName} is offline`);startForfeit();}return;}
 if(m.t==='back'){setNet('cpu','good');peerBack();theirRttAt=performance.now();if(match?.online&&!match.winner){toast(`${match.opponentName} is back.`);resyncPeer();}return;}
 if(m.t==='error'&&m.e==='gone'){const was=rejoining||match?.online;const name=match?.opponentName||(()=>{try{return JSON.parse(localStorage.getItem(ONLINE_KEY)||'null')?.opponent;}catch{return null;}})()||'your opponent';onlineLost(was?'The game code expired. The match result could not be confirmed.':'That game has ended. Generate a new code.');return;}
 if(m.t==='error')setOnlineStatus(ONLINE_ERRORS[m.e]||'Could not do that. Please try again.');
}
function processOnline(){
 if(!onlineQueue.length||playing||paused||!match?.online)return;
 if(match.winner&&onlineQueue[0].kind!=='state'){onlineQueue.shift();return processOnline();}
 const d=onlineQueue.shift();if(d.n<=lastRemote)return processOnline();
 if(d.kind==='state'){lastRemote=d.n;applyState(d);return processOnline();}
 if(match.turn!=='cpu')return processOnline(); // not their turn: ignore
 lastRemote=d.n;
 if(d.kind==='choice'&&d.call==='timeout'){applyTimeout(false);return;}
 if(d.kind!=='shot')return;
 // Cue ball: moved only with ball in hand, and only to a free spot on the table.
 if(match.ballInHand){const p={x:Math.max(R,Math.min(W-R,d.cue.x)),y:Math.max(R,Math.min(H-R,d.cue.y))};if(active().every(b=>Math.hypot(b.x-p.x,b.y-p.y)>2*R-.01))cue={...p,id:0,active:true};}
 if(match.game==='snooker'&&d.call){const [k,v]=d.call.split(':'),id=+v;if(active().some(b=>b.id===id)){if(k==='nom'&&id>=16)match.nomination=id;if(k==='free')match.freeBall=id;}}
 angle=d.angle;power=d.power;top=d.top??0;side=d.side??0;onlinePending=d;preview();executeShot(true);
}
function onlineShotDone(remote,spec,result){
 if(!remote){onlineSend({kind:'shot',angle:spec.angle,power:spec.power,top:spec.top,side:spec.side,cue:spec.cue,call:spec.call||undefined,end:result.end.map(b=>({id:b.id,x:Math.round(b.x*100)/100,y:Math.round(b.y*100)/100,active:b.active!==false}))});return;}
 const theirs=onlinePending?.end;onlinePending=null;if(!theirs)return;
 // Physics is deterministic, but if the phones ever disagree the shooter's table wins.
 for(const r of theirs){const mine=r.id===0?cue:objects.find(o=>o.id===r.id);if(mine&&mine.active!==false&&r.active&&Math.hypot(mine.x-r.x,mine.y-r.y)>.5){mine.x=r.x;mine.y=r.y;}}
}
setInterval(processOnline,300);
// Connection quality, so a slow network never looks like a bug. Each phone
// times a ping to the server every 4 s and shares the number with the other.
let pingAt=0,myRtt=0,theirRttAt=0,netLevel={human:'',cpu:''};
const NET_TEXT={weak:'slow',bad:'poor',off:'lost'};
function levelFor(ms){return ms<300?'good':ms<900?'weak':'bad';}
// Away (app closed or no signal): after 30 s the player loses their turn, after
// 1 minute the game. goneAt: when the opponent went quiet (0 = here).
const TURN_AWAY=30000,GAME_AWAY=60000;let goneAt=0,offlineSince=0;
function startForfeit(from=performance.now()){if(goneAt||!match?.online||match.winner)return;goneAt=from;}
function peerBack(){goneAt=0;}
function awardForfeit(){cancelAnimationFrame(raf);playing=false;display=null;awaitingState=false;match.winner='human';match.message=`${match.opponentName} left the game`;stateV++;showResult(gameNames[match.game]);}
// Reconnecting screen: shown while our own connection is down (with the time
// left before the game is awarded to the opponent), and a banner while theirs is.
setInterval(()=>{const o=$('reconnectOverlay');if(!match?.online||match.winner){o.hidden=true;offlineSince=0;return;}
 const meDown=!link.connected||netLevel.human==='off';
 if(meDown){if(!offlineSince)offlineSince=lastContact&&performance.now()-lastContact<20000?lastContact:performance.now(); // count from our last contact, as the opponent does
 const el=performance.now()-offlineSince,turnLeft=Math.ceil((TURN_AWAY-el)/1000),gameLeft=Math.max(0,Math.ceil((GAME_AWAY-el)/1000));
  o.classList.remove('peer');$('rcTitle').textContent='Reconnecting…';$('rcText').textContent=turnLeft>0?`Your connection dropped. Your game is saved · reconnect within ${turnLeft} s or you lose your turn.`:gameLeft?`You lost your turn · reconnect within ${gameLeft} s or you lose the game.`:'Still trying to reconnect…';o.hidden=false;return;}
 offlineSince=0;
 if(!goneAt&&theirRttAt&&performance.now()-theirRttAt>9000){setNet('cpu','off');startForfeit(theirRttAt);}
 if(goneAt){const el=performance.now()-goneAt;
  if(el>=GAME_AWAY){o.hidden=true;awardForfeit();return;}
  // Away past 30 s: whenever it is their turn, take it (ball in hand to us).
  if(el>=TURN_AWAY&&match.turn==='cpu'&&!playing&&!awaitingState&&!onlineQueue.length){applyTimeout(false,true);toast(`${match.opponentName} lost their turn`);}
  const turnLeft=Math.ceil((TURN_AWAY-el)/1000),gameLeft=Math.ceil((GAME_AWAY-el)/1000);o.classList.add('peer');$('rcTitle').textContent=turnLeft>0?`${match.opponentName} is reconnecting… ${turnLeft} s`:`${match.opponentName} lost their turn · ${gameLeft} s left`;$('rcText').textContent='';o.hidden=false;return;}
 o.hidden=true;},500);
function setNet(who,level){if(netLevel[who]===level)return;const was=netLevel[who];netLevel[who]=level;$(who+'HUD').dataset.net=level;
 if(!match?.online||match.winner||!was)return;
 if(level==='good'){if(was!=='good')toast(who==='human'?'Connection back to normal':`${match.opponentName} is back to normal`);return;}
 toast(who==='human'?(level==='off'?'Offline · reconnecting…':`Your connection is ${NET_TEXT[level]}`):(level==='off'?`${match.opponentName} is offline · waiting`:`${match.opponentName}'s connection is ${NET_TEXT[level]}`));}
let lastContact=0;
function gotPong(){lastContact=performance.now();if(!pingAt)return;myRtt=Math.round(performance.now()-pingAt);pingAt=0;setNet('human',levelFor(myRtt));if(match?.online&&!match.winner)link.send({a:'move',d:{n:onlineSeq,kind:'net',call:'rtt:'+Math.min(99999,myRtt)}});}
function theirNet(ms){theirRttAt=performance.now();setNet('cpu',levelFor(ms));peerBack();}
setInterval(()=>{if(!match?.online||match.winner){if(netLevel.human||netLevel.cpu){netLevel={human:'',cpu:''};delete $('humanHUD').dataset.net;delete $('cpuHUD').dataset.net;}return;}
 if(!link.connected){setNet('human','off');if(onlineRoom)reconnectOnline();return;}
 if(pingAt&&performance.now()-pingAt>12000){setNet('human','off');pingAt=0;link.close(true);toast('Connection lost. Reconnecting…');reconnectOnline();return;}
 if(pingAt&&performance.now()-pingAt>3500){setNet('human','bad');}
 if(!pingAt){pingAt=performance.now();link.send({a:'ping'});}
 if(theirRttAt&&performance.now()-theirRttAt>13000&&netLevel.cpu!=='off')setNet('cpu','bad');
},4000);
// The shooter's phone is the referee: after every shot (or a claimed timeout)
// it sends the final table and rules state, and the other phone adopts it.
// stateV counts results (shots, timeouts). After a reconnect both phones re-send
// their latest state; the higher version wins, and on a tie the host's does.
let awaitingState=false,stateTimer=0,stateV=0;
const ballState=b=>({id:b.id,x:Math.round(b.x*100)/100,y:Math.round(b.y*100)/100,active:b.active!==false});
// The other phone just reconnected: anything sent into its dead connection may
// be lost, so send the current table and rules once our own shot has settled.
function resyncPeer(tries=0){if(!match?.online||match.winner)return;if((playing||awaitingState)&&tries<40){setTimeout(()=>resyncPeer(tries+1),250);return;}sendState(false);}
function sendState(bump=true){if(!match?.online)return;if(bump)stateV++;const m={};for(const [k,v] of Object.entries(match))if(v!==undefined)m[k]=v;const st=cleanState(Object.fromEntries(Object.entries(m).filter(([k])=>STATE_FIELDS.includes(k))));if(st)st.v=stateV;onlineSend({kind:'state',end:[ballState(cue),...objects.map(ballState)],m:st});}
const STATE_FIELDS=['turn','breaker','groups','breaking','ballInHand','placement','winner','scores','phase','clearance','breakScore','fouls','nomination','freeBall','freeBallAvailable','foul','miss','fullBallMiss','respot','respotEight','pushOutAvailable','pushOut','pushPlayer','pushChoice','foulChoice','missSequence','missWarning','tieBreaker','reSpottedBlack','offender'];
function applyState(d){
 const m=cleanState(d.m);if(!m||!match?.online)return;
 const v=Number.isInteger(m.v)?m.v:stateV+1;delete m.v;if(v<stateV)return;if(v===stateV){const sw=swapSides(m);if(match.role==='host'||(sw.turn===match.turn&&(sw.winner??null)===(match.winner??null)))return;}stateV=v;
 clearTimeout(stateTimer);awaitingState=false;
 for(const r of d.end||[]){if(r.id===0){if(r.active)cue={x:r.x,y:r.y,id:0,active:true};continue;}const o=objects.find(o=>o.id===r.id);if(o){o.x=r.x;o.y=r.y;o.active=r.active;}}
 const had=match.winner;const keep={game:match.game,online:match.online,opponentName:match.opponentName,difficulty:match.difficulty,role:match.role,cpuLost:match.cpuLost};
 const myFoul=match.ballInHand?match.foul:null;for(const k of STATE_FIELDS)delete match[k];
 match={...match,...swapSides(m),...keep};
 // The foul reason is worked out on this phone too (both replay the shot), but the network check only carries short
 // codes, so the sentence was dropped (ChatGPT's review, 4 Dec 2026). Keep ours when both phones agree it's a foul
 // (ours also ended in ball in hand, so it isn't an old reason after a reconnect).
 if(!match.foul&&myFoul&&match.ballInHand&&!match.winner)match.foul=myFoul;
 match.message=match.winner?(match.winner==='human'?'You win!':`${match.opponentName} wins.`):(match.foul?`Foul: ${match.foul}. `:'')+`${match.turn==='human'?'Your':match.opponentName+"'s"} turn${match.ballInHand?' — ball in hand':''}.`;
 display=null;stopClock();move=match.ballInHand&&personToPlay()&&!match.winner;$('move').classList.toggle('active',move);$('move').setAttribute('aria-pressed',move);
 setLocked(false);populateCoach();preview();syncMatch();startClock();toast(match.message);
 if(match.winner&&!had)showResult(gameNames[match.game]);
}
// Safety net: if the other player's clock has been at 0 for 15 s and nothing
// came from their phone (app closed or frozen), apply their timeout here and
// tell their phone, so a game can never freeze.
setInterval(()=>{if(!match?.online||match.winner||playing||awaitingState||match.turn!=='cpu'||!clockDeadline||onlineQueue.length)return;if(performance.now()-clockDeadline<15000)return;applyTimeout(false,true);},1000);
// Live aim: while it's our turn, send where the cue points (max ~7 a second,
// only when it changes) so the other player watches us line up the shot.
let lastAim='';
setInterval(()=>{if(!match?.online||match.winner||playing||match.turn!=='human'||!link.connected)return;const k=angle.toFixed(3)+','+Math.round(cue.x*4)+','+Math.round(cue.y*4)+','+Math.round(power)+','+charging+','+top.toFixed(2)+','+side.toFixed(2);if(k===lastAim)return;lastAim=k;link.send({a:'move',d:{n:onlineSeq,kind:'aim',angle:Math.round(angle*1e4)/1e4,power:Math.round(power),top:Math.round(top*100)/100,side:Math.round(side*100)/100,cue:{x:Math.round(cue.x*100)/100,y:Math.round(cue.y*100)/100},call:charging?'pull':undefined}});},140);
function showRemoteAim(d){
 if(!match?.online||match.winner||match.turn!=='cpu'||playing||onlineQueue.length)return;
 angle=d.angle;power=d.power;remotePull=d.call==='pull';if(typeof d.top==='number')top=d.top;if(typeof d.side==='number')side=d.side; // their spin, so their white line is shown
$('power').value=power;$('powerOut').value=Math.round(power)+'%';
 if(match.ballInHand){const p={x:Math.max(R,Math.min(W-R,d.cue.x)),y:Math.max(R,Math.min(H-R,d.cue.y))};if(active().every(b=>Math.hypot(b.x-p.x,b.y-p.y)>2*R-.01))cue={...p,id:0,active:true};}
 preview();
}
for(const b of document.querySelectorAll('#onlineGame button'))b.onclick=()=>{onlineGame=b.dataset.og;document.querySelectorAll('#onlineGame button').forEach(x=>x.classList.toggle('on',x===b));};
async function onlineConnect(){if(link.connected)return true;if(!validUsername(profile.name||'')){setOnlineStatus('Create a username first, then try again.');openProfile(true);return false;}setOnlineStatus('Connecting…');try{if(!await syncAccount())throw 0;await link.open(await account.idToken());return true;}catch{setOnlineStatus(validUsername(profile.name||'')?'Could not reach the Cue Lab server. Check your internet connection.':'Create a username first, then try again.');return false;}}
const myOnlineName=()=>cleanOnlineName(profile.name&&profile.name!=='You'?profile.name:'Player');
$('onlineCreate').onclick=async()=>{if(!await onlineConnect())return;link.send({a:'create',game:onlineGame,name:myOnlineName()});setOnlineStatus('Generating your code…');};
$('onlineJoin').onclick=async()=>{const code=normaliseCode($('joinCode').value);if(!validCode(code)){setOnlineStatus(ONLINE_ERRORS.bad_code);return;}if(!await onlineConnect())return;link.send({a:'join',code,name:myOnlineName()});setOnlineStatus('Joining…');};
$('joinCode').oninput=()=>{const c=normaliseCode($('joinCode').value);$('joinCode').value=c.length>4?c.slice(0,4)+' '+c.slice(4):c;};
$('onlineCancel').onclick=()=>{endOnline();setOnlineStatus('Game cancelled.');};
$('onlineCopy').onclick=async()=>{const c=$('onlineCode').textContent.replace(' ','');if(!validCode(c))return;let ok=false;
 if(typeof window.CueLabNative?.copyCode==='function')ok=!!window.CueLabNative.copyCode(c);
 else try{await navigator.clipboard.writeText(c);ok=true;}catch{}
 if(!ok){const r=document.createRange();r.selectNodeContents($('onlineCode'));getSelection().removeAllRanges();getSelection().addRange(r);ok=document.execCommand?.('copy');}
 setOnlineStatus(ok?'Code copied. Paste it to your friend.':'Press and hold the code to copy it.');};
$('onlineCode').onclick=()=>$('onlineCopy').click();
$('onlineShare').onclick=()=>{const c=$('onlineCode').textContent.replace(' ','');if(!validCode(c))return;const text=`Play pool with me on Cue Lab! Open Play with Friend and join with code: ${c.slice(0,4)} ${c.slice(4)}`;if(typeof window.CueLabNative?.share==='function')window.CueLabNative.share(text);else if(navigator.share)navigator.share({text}).catch(()=>{});else{navigator.clipboard?.writeText(text);setOnlineStatus('Code copied. Send it to your friend.');}};
// Invite links open the app with a code (validated again on the Android side).
window.cueLabJoin=c=>{const code=normaliseCode(c);if(!validCode(code))return;showMenu();menuPage('Friends');$('joinCode').value=code.slice(0,4)+' '+code.slice(4);setOnlineStatus('Tap Join to play your friend.');};
// Web version: /play/#join=CODE opens the join screen (code validated first),
// and the Fullscreen button hides where the browser has no fullscreen (iPhone).
{const m=/^#join=([A-Za-z0-9]{8})$/.exec(location.hash);if(m){history.replaceState(null,'',location.pathname);setTimeout(()=>window.cueLabJoin(m[1]),300);}}
if(!document.fullscreenEnabled)$('fullscreen').hidden=true;

// No internet: only Practice works (8-ball, 9-ball and clear table; snooker
// needs a connection like the other modes). Games already running continue.
{const NET=['mmPlay','mmFriends','mmWatch','mmCues','mmStore','mmFeatured'].map(id=>$(id)).filter(Boolean);const snk=document.querySelector('[data-mm-setup="snooker"]');if(snk)NET.push(snk);
 for(const el of NET)el.classList.add('needs-net');
 const sync=()=>document.body.classList.toggle('offline',!navigator.onLine);sync();addEventListener('online',sync);addEventListener('offline',sync);
 let t=0;document.addEventListener('click',e=>{if(navigator.onLine)return;const el=e.target.closest?.('.needs-net');if(!el)return;e.preventDefault();e.stopImmediatePropagation();const n=$('offlineNote');n.textContent='No internet connection. Practice works offline (8-ball, 9-ball, clear table).';n.hidden=false;clearTimeout(t);t=setTimeout(()=>n.hidden=true,3500);},true);}
// Purchases: apply what this device owns, then ask Google Play for prices and the real list.
// Buying only exists in the Android app, so the web version hides the buy buttons.
document.body.classList.toggle('no-store',!billingNative()&&!TEST_BUILD);
applyPurchases();if(typeof window.CueLabNative?.loadProducts==='function'){try{window.CueLabNative.loadProducts();window.CueLabNative.restore();}catch{}}
// Start-up splash: stays until the menu art, logo and fonts are ready (at most 3 s), then fades.
{const splash=document.getElementById('bootSplash');if(splash){const art=src=>{const i=new Image();i.src=src;return i.decode().catch(()=>{});};Promise.race([Promise.all([art('art/menu.jpg'),art('logo.png'),document.fonts?.ready]),new Promise(r=>setTimeout(r,3000))]).then(()=>requestAnimationFrame(()=>requestAnimationFrame(()=>{splash.classList.add('gone');setTimeout(()=>splash.remove(),450);})));}}


function saveActivity(){progress.save(localStorage,activity);syncProgressSummary();
 // Carbon is earned only by winning (5 in a row, or an Intermediate/Professional cup). The reward is announced with a
 // claim button, and the home banner keeps showing it while it lasts, so nobody misses it.
 const professional=activity.professionalRewardId&&activity.professionalRewardId!==activity.notifiedProfessionalId,streak=(activity.streakRewards||0)>(activity.notifiedStreakRewards||0);
 if(!streak&&!professional)return;
 if(streak)activity.notifiedStreakRewards=activity.streakRewards;if(professional)activity.notifiedProfessionalId=activity.professionalRewardId;progress.save(localStorage,activity);
 setTimeout(()=>{const d=$('dailyRewardDialog'),both=streak&&professional;d.querySelector('h2').textContent=professional?'Tournament champion reward!':'5 wins in a row!';
  d.querySelector('p').textContent=both?'You won a tournament and 5 matches in a row. Two days of Carbon cue access earned!':professional?'You won a tournament and earned 24 hours with the Carbon cue.':'You won 5 matches in a row and earned 24 hours with the Carbon cue.';
  d.querySelector('strong').textContent=both?'Carbon cue unlocked for 48 hours.':'Carbon cue unlocked for 24 hours.';$('claimReward').textContent=cueChoice==='carbon'?'Carbon is in use ✓':'Use Carbon now';if(!d.open)d.showModal();},600);}
function claimCarbon(){if(!timedCue('carbon')&&!ownsCue('carbon'))return;cueChoice='carbon';if($('mainMenu').hidden)activateCue();try{localStorage.setItem('cue-lab-cue',cueChoice);}catch{}syncMenu();syncCueSetting();draw();syncProgressSummary();toast('Carbon cue in use');}
function syncProgressSummary(){const b=$('progressSummary');if(!b)return;const title=document.createElement('strong'),detail=document.createElement('small');
 if(progress.carbonActive(activity)){const h=Math.max(1,Math.ceil((activity.carbonUntil-Date.now())/3600000));title.textContent='Carbon cue unlocked';detail.textContent=`${h} h left · ${cueChoice==='carbon'?'In use':'Use it'} ›`;b.dataset.claim='1';}
 else{const n=Math.min(5,activity.winStreak%5||0);title.textContent='Win 5 in a row';detail.textContent=`Earn Carbon for 24 h · ${n}/5 ›`;delete b.dataset.claim;}
 b.replaceChildren(title,detail);b.setAttribute('aria-label',title.textContent+'. '+detail.textContent);}

function openTournament(){
 const t=activity.tournament;$('tournamentSetup').hidden=!!t;$('tournamentDialog').classList.toggle('cup-setup',!t);$('tournamentProgress').hidden=!t;$('tournamentLevelTag').textContent=t?'· Level: '+difficultyNames[t.level]:'';
 if(t){progress.completeBracket(t);const ended=['won','lost'].includes(t.status);$('tournamentRound').textContent=ended?(t.status==='won'?'Tournament champion':'You are out of the tournament'):progress.rounds[t.round];$('tournamentRound').hidden=!ended;$('tournamentBack').hidden=!(t.round===0&&t.status==='ready'&&!(t.history||[]).length);ensurePortraits(t,profile);progress.save(localStorage,activity);renderBracket($('tournamentBracket'),t,TROPHY_SVG);$('continueTournament').hidden=ended;$('continueTournament').textContent='Start';$('newTournament').hidden=!ended;$('tournamentAdNote').textContent=t.round===2&&!ended&&!wallet.adsRemoved?'A short ad may appear before the final.':'';}
 $('tournamentDialog').showModal();
}
function resetTournament(){if(match?.tournamentId){delete match.tournamentId;delete match.tournamentRound;if(!match.winner){cancelPlanning();newTable('rack');}}activity.tournament=null;progress.save(localStorage,activity);$('tournamentGame').selectedIndex=0;$('tournamentLevel').selectedIndex=0;}
function freshTournament(){resetTournament();openTournament();}
$('mmTournament').onclick=freshTournament;
$('closeTournament').onclick=()=>{$('tournamentDialog').close();resetTournament();};$('tournamentDialog').addEventListener('cancel',resetTournament);
$('createTournament').onclick=()=>{activity.tournament=progress.newTournament($('tournamentGame').value,$('tournamentLevel').value,profile.name||'You');saveActivity();$('tournamentDialog').close();openTournament();};
// Restart: a new bracket with the same game and level.
$('newTournament').onclick=()=>{const old=activity.tournament;$('tournamentDialog').close();resetTournament();if(old){activity.tournament=progress.newTournament(old.game,old.level,profile.name||'You');saveActivity();}openTournament();};
// Back (before any round is played): choose the game and level again, keeping them selected.
$('tournamentBack').onclick=()=>{const t=activity.tournament;$('tournamentDialog').close();resetTournament();if(t){$('tournamentGame').value=t.game;$('tournamentLevel').value=t.level;}openTournament();};
$('continueTournament').onclick=()=>{if(duel()&&!match.winner&&!match.watch&&!match.tournamentId){$('tournamentDialog').close();guardNewGame(()=>{openTournament();});return;}
 const t=activity.tournament;if(!t||['won','lost'].includes(t.status))return;
 $('continueTournament').disabled=true;
 const start=()=>{$('continueTournament').disabled=false;$('tournamentDialog').close();hideMenu();startMatch(t.level,t.game);match.tournamentId=t.id;match.tournamentRound=t.round;opponentName=t.players[1];match.opponentName=opponentName;$('opponentName').textContent=opponentName;ensurePortraits(t,profile);setAvatar($('cpuAvatar'),t.portraits[opponentName]);t.status='playing';saveActivity();sync();};
 const due=progress.finalAdDue(t,wallet);if(t.round===2){t.finalAdHandled=true;saveActivity();}
 pendingAd=null;if(due&&runAd('interstitial',start)){eco.adShown(wallet);saveWallet();return;}start();
};
$('progressSummary').onclick=()=>{if($('progressSummary').dataset.claim&&cueChoice!=='carbon'){claimCarbon();return;}renderAchievements($('progressDetails'),activity,TROPHY_SVG);$('progressDialog').showModal();};
$('closeProgress').onclick=()=>$('progressDialog').close();
document.querySelector('.menu-cup').innerHTML=TROPHY_SVG;
syncProgressSummary();

$('adDialog').addEventListener('cancel',e=>{e.preventDefault();if(!$('adClose').disabled)$('adClose').click();});

$('closeDailyReward').onclick=()=>$('dailyRewardDialog').close();$('claimReward').onclick=()=>{claimCarbon();$('dailyRewardDialog').close();};

document.addEventListener('cue-lab-view-titles',()=>{renderTitles($('titleDetails'),activity,TROPHY_SVG);$('titlesDialog').showModal();});$('closeTitles').onclick=()=>$('titlesDialog').close();
