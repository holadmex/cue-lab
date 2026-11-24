// Table audio. Ball, cue-tip, cushion, clock and turn sounds are synthesised
// here from damped-resonance models, so they carry no third-party licence.
// The pocket drop still prefers the personal-build sample when it is present
// (replace it with licensed audio before publishing); otherwise a synthesised
// drop is used.
let context,master,enabled=true,vibrate=true;
const voices=new Set();
const banks={};let pocketBuffer,loading;
const MAX_VOICES=18,lastPlayed={};

export function unlockAudio(){
 if(!enabled)return;
 try{
  if(!context){context=new (window.AudioContext||window.webkitAudioContext)();master=context.createDynamicsCompressor();master.threshold.value=-10;master.ratio.value=4;master.connect(context.destination);buildBanks();}
  loadPocket();
  if(context.state==='suspended')context.resume().catch(()=>{});
 }catch{/* Audio may be unavailable; gameplay remains usable. */}
}
function loadPocket(){
 if(!context||loading)return;
 loading=fetch('./audio/pocket.mp3').then(r=>{if(!r.ok)throw Error('Pocket sound missing');return r.arrayBuffer();}).then(b=>context.decodeAudioData(b)).then(b=>{pocketBuffer=b;}).catch(()=>{});
}
// Deterministic PRNG so every install sounds the same.
function rng(seed){return()=>(seed=(seed*16807)%2147483647)/2147483647;}
function render(seconds,fill){const n=Math.ceil(context.sampleRate*seconds),buffer=context.createBuffer(1,n,context.sampleRate),d=buffer.getChannelData(0);fill(d,context.sampleRate);let peak=0;for(const v of d)peak=Math.max(peak,Math.abs(v));if(peak>0)for(let i=0;i<n;i++)d[i]/=peak;return buffer;}
function modes(d,rate,list,noise,random){
 // list: [frequency Hz, decay seconds, amplitude]
 let lp=0;
 for(let i=0;i<d.length;i++){
  const t=i/rate;let v=0;
  for(const [f,decay,amp,phase] of list)v+=amp*Math.exp(-t/decay)*Math.sin(2*Math.PI*f*t+phase);
  if(noise){const white=random()*2-1;lp+=(white-lp)*noise.colour;v+=noise.amp*Math.exp(-t/noise.decay)*(noise.colour<1?lp:white);}
  // 0.4 ms attack avoids a digital click on top of the real transient.
  d[i]=v*Math.min(1,t/.0004);
 }
}
function buildBanks(){
 const r=rng(91);
 // Ball on ball: a ~0.3 ms Hertzian contact pulse (broadband, naturally
 // rolled off above ~4 kHz) exciting a short, woody "clock" body from the
 // table and room. No high ringing modes: those read as glass.
 banks.ball=[0,1,2,3,4,5].map(()=>render(.07,(d,rate)=>{
  const pulse=.00028+r()*.00008,f1=1150+r()*350,f2=2100+r()*400,f3=640+r()*120;let lp=0;
  for(let i=0;i<d.length;i++){const t=i/rate;
   const p=t<pulse?Math.sin(Math.PI*t/pulse):0;
   const body=.55*Math.exp(-t/.0045)*Math.sin(2*Math.PI*f1*t)+.3*Math.exp(-t/.0025)*Math.sin(2*Math.PI*f2*t+1)+.28*Math.exp(-t/.007)*Math.sin(2*Math.PI*f3*t);
   lp+=((r()*2-1)-lp)*.18;const air=.22*Math.exp(-t/.012)*lp;
   d[i]=1.4*p+body*Math.min(1,t/.0003)+air;}
 }));
 // Leather tip on the cue ball: duller, rounder, with some low body.
 banks.cue=[0,1,2].map(()=>render(.12,(d,rate)=>modes(d,rate,[[1050+r()*120,.012,1,0],[1900+r()*200,.008,.55,1],[2900+r()*300,.005,.3,2],[240+r()*30,.03,.35,0]],{amp:.6,decay:.003,colour:.35},r)));
 // Cushion: rubber thump into the rail plus a faint knock from the wood.
 banks.rail=[0,1,2].map(()=>render(.22,(d,rate)=>modes(d,rate,[[118+r()*20,.05,1,0],[210+r()*30,.035,.5,0],[720+r()*80,.012,.18,0]],{amp:1.2,decay:.02,colour:.06},r)));
 // Synthesised pocket drop: thud into the cup with a short rattle.
 banks.pocket=[render(.45,(d,rate)=>{modes(d,rate,[[95,.09,1,0],[160,.05,.6,0],[2400,.006,.25,0]],{amp:.8,decay:.03,colour:.05},r);for(const [at,a] of [[.07,.45],[.13,.3],[.2,.18]]){const s=Math.floor(at*rate);for(let i=0;i<rate*.03&&s+i<d.length;i++){const t=i/rate;d[s+i]+=a*Math.exp(-t/.006)*Math.sin(2*Math.PI*3100*t);}}})];
 banks.tick=[render(.05,(d,rate)=>modes(d,rate,[[1800,.008,1,0],[3600,.004,.3,0]],null,r))];
 banks.chime=[render(.6,(d,rate)=>{for(let i=0;i<d.length;i++){const t=i/rate;d[i]=Math.exp(-t/.18)*Math.sin(2*Math.PI*880*t)*Math.min(1,t/.003)+(t>.13?Math.exp(-(t-.13)/.22)*Math.sin(2*Math.PI*1318.5*(t-.13))*.9:0);}})];
}
function play(bank,gain,{rate=1,lowpass=0,minGap=0}={}){
 if(!enabled||!context||context.state!=='running'||!banks[bank]||gain<=.003)return;
 const now=context.currentTime;if(minGap&&now-(lastPlayed[bank]||0)<minGap)return;lastPlayed[bank]=now;
 if(voices.size>=MAX_VOICES)return;
 const list=banks[bank],source=context.createBufferSource(),g=context.createGain();
 source.buffer=list[Math.floor(Math.random()*list.length)];source.playbackRate.value=rate;g.gain.value=Math.min(1.2,gain);
 let tail=g;if(lowpass){const f=context.createBiquadFilter();f.type='lowpass';f.frequency.value=lowpass;f.Q.value=.5;source.connect(f);f.connect(g);}else source.connect(g);
 tail.connect(master);voices.add(source);
 source.onended=()=>{voices.delete(source);source.disconnect();g.disconnect();};
 source.start();
}
// Impact speeds (cm/s) below which a touch makes no audible sound.
const RAIL_QUIET=40,BALL_QUIET=6;
const loud=(speed,full)=>Math.pow(Math.min(1,Math.max(0,speed)/full),.75);
export function playShotEvent(e,game='eight'){
 if(!e)return;const jitter=()=>.95+Math.random()*.1,snooker=game==='snooker';
 if(e.type==='cue')play('cue',.25+.75*loud(e.speed,600),{rate:jitter()});
 else if(e.type==='contact'){if(e.speed<BALL_QUIET)return;const v=loud(e.speed,500);
  // Soft touches sound duller; snooker balls are a touch smaller and higher.
  play('ball',.1+.9*v,{rate:(.97+Math.random()*.06)*(snooker?1.05:1),lowpass:1400+v*3200,minGap:.004});}
 else if(e.type==='rail'){
  // Cushions are silent at a gentle touch (a ball creeping along the rail);
  // the thump fades in with impact speed and is full on a hard hit.
  if(e.speed<RAIL_QUIET)return;const v=Math.pow(Math.min(1,(e.speed-RAIL_QUIET)/(450-RAIL_QUIET)),.8);
  play('rail',.04+.85*v,{rate:jitter(),lowpass:e.jaw?2400:700+v*1500,minGap:.01});}
 else if(e.type==='pot'||e.type==='scratch')playPocket();
}
export function playPotSound(){playPocket();}
function playPocket(){
 if(!enabled||!context||context.state!=='running')return;
 if(pocketBuffer){const source=context.createBufferSource(),g=context.createGain();source.buffer=pocketBuffer;g.gain.value=.65;source.connect(g);g.connect(master);voices.add(source);source.onended=()=>{voices.delete(source);source.disconnect();g.disconnect();};source.start();}
 else play('pocket',.8);
}
export function playClockTick(remaining){play('tick',remaining<=5?.75:.45,{rate:remaining<=5?1.35:1});}
// Victory: party-popper bangs, a bright fanfare and applause. Consolation: a
// soft two-note phrase. Rendered on first use, all synthesised.
function buildCelebration(){
 if(banks.pop)return;const r=rng(271);
 banks.pop=[0,1].map(()=>render(.5,(d,rate)=>{let lp=0,bp=0;for(let i=0;i<d.length;i++){const t=i/rate,w=r()*2-1;lp+=(w-lp)*.5;bp+=(lp-bp)*.25;
  const bang=Math.exp(-t/.006)*(w*.8+Math.sin(2*Math.PI*90*t)*.9);
  const paper=t>.015?.22*Math.exp(-(t-.015)/.16)*(lp-bp)*(.6+.4*Math.sin(2*Math.PI*23*t)):0;d[i]=bang*Math.min(1,t/.0002)+paper;}}));
 banks.fanfare=[render(2.2,(d,rate)=>{const notes=[[0,523.25,.5],[.14,659.25,.5],[.28,783.99,.5],[.42,1046.5,1.6],[.42,659.25,1.6],[.42,783.99,1.6]];
  for(let i=0;i<d.length;i++){const t=i/rate;let v=0;for(const [at,f,len] of notes){if(t<at)continue;const u=t-at,env=Math.min(1,u/.02)*Math.exp(-u/(len*.55)),vib=1+.004*Math.sin(2*Math.PI*5.5*u)*Math.min(1,u/.3);
   for(let h=1;h<=6;h++)v+=env*Math.sin(2*Math.PI*f*h*vib*u)*(.5/h)*(h%2?1:.7);}d[i]=v;}})];
 banks.applause=[render(3.4,(d,rate)=>{for(let c=0;c<900;c++){const at=Math.pow(r(),.8)*3.1,s=Math.floor(at*rate),amp=(.35+.65*r())*Math.min(1,at/.25)*Math.max(0,1-Math.pow(at/3.2,3)),f=.25+r()*.35;let lp=0;for(let i=0;i<rate*.025&&s+i<d.length;i++){const t=i/rate,w=r()*2-1;lp+=(w-lp)*f;d[s+i]+=amp*Math.exp(-t/.006)*(w-lp);}}})];
 banks.sad=[render(1.4,(d,rate)=>{for(let i=0;i<d.length;i++){const t=i/rate,f=t<.45?392:329.63,u=t<.45?t:t-.45;d[i]=Math.exp(-u/.5)*Math.min(1,u/.02)*(Math.sin(2*Math.PI*f*u)+.3*Math.sin(4*Math.PI*f*u));}})];
}
export function playCelebration(){unlockAudio();if(!context)return;buildCelebration();play('pop',.9);setTimeout(()=>play('pop',.8,{rate:1.1}),260);setTimeout(()=>play('fanfare',.55),120);setTimeout(()=>play('applause',.7),300);setTimeout(()=>play('pop',.6,{rate:.95}),1500);buzz([90,70,90,70,260]);}
export function playConsolation(){unlockAudio();if(!context)return;buildCelebration();play('sad',.4);}
export function playTurnCue(){play('chime',.5);buzz([60,70,60]);}
export function buzz(pattern){
 if(!vibrate)return;
 try{if(window.CueLabNative?.vibrate){window.CueLabNative.vibrate(JSON.stringify(pattern));return;}navigator.vibrate?.(pattern);}catch{}
}
export function initSound(button,vibrationToggle){
 try{enabled=(localStorage.getItem('cue-lab-sound')??localStorage.getItem('cue-lab-pot-sound'))!=='off';vibrate=localStorage.getItem('cue-lab-vibrate')!=='off';}catch{}
 function sync(){button.setAttribute('aria-pressed',String(enabled));button.setAttribute('aria-checked',String(enabled));if(vibrationToggle)vibrationToggle.checked=vibrate;}
 button.onclick=()=>{
  enabled=!enabled;
  try{localStorage.setItem('cue-lab-sound',enabled?'on':'off');}catch{}
  if(enabled)unlockAudio();else for(const voice of voices){try{voice.stop();}catch{}}
  sync();
 };
 if(vibrationToggle)vibrationToggle.onchange=()=>{vibrate=vibrationToggle.checked;try{localStorage.setItem('cue-lab-vibrate',vibrate?'on':'off');}catch{}if(vibrate)buzz([40]);};
 document.addEventListener('pointerdown',unlockAudio,{passive:true});
 sync();
}
