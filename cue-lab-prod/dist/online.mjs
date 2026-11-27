// Online play client. Zero trust: the only server is Cue Lab's own (TLS), and
// every message from it is validated field by field before the game uses it.
// Names are cleaned and only ever shown as text (never as HTML).

export const SERVER='wss://play.cuelab.holadmex.online';
export const INVITE_BASE='https://cuelab.holadmex.online/j/';
const CODE=/^[A-HJ-NP-Z2-9]{8}$/;
const GAMES=new Set(['eight','uk','nine','snooker']);
const num=(v,lo,hi)=>typeof v==='number'&&Number.isFinite(v)&&v>=lo&&v<=hi;

export const validCode=c=>typeof c==='string'&&CODE.test(c);
export const normaliseCode=c=>String(c??'').toUpperCase().replace(/[^A-Z0-9]/g,'').slice(0,8);
export const cleanName=n=>String(n??'').replace(/[^\p{L}\p{N} ._-]/gu,'').trim().slice(0,16)||'Player';

// Same limits as the server: known keys only, bounded numbers.
export function checkMove(d){
 if(!d||typeof d!=='object'||Array.isArray(d))return false;
 if(JSON.stringify(d).length>3000)return false;
 const allowed=new Set(['n','angle','power','top','side','cue','end','kind','call','m']);
 for(const k of Object.keys(d))if(!allowed.has(k))return false;
 if(!num(d.n,0,1e6))return false;
 if(!['shot','aim','state','net','choice','resign'].includes(d.kind))return false;
 if(d.kind==='net'&&!(typeof d.call==='string'&&/^rtt:\d{1,5}$/.test(d.call)))return false;
 if(d.m!==undefined&&!(d.kind==='state'&&cleanState(d.m)))return false;
 if(d.angle!==undefined&&!num(d.angle,-720,720))return false;
 if(d.power!==undefined&&!num(d.power,0,100))return false;
 if(d.top!==undefined&&!num(d.top,-2,2))return false;
 if(d.side!==undefined&&!num(d.side,-2,2))return false;
 const point=p=>p&&typeof p==='object'&&num(p.x,-50,450)&&num(p.y,-50,250);
 if(d.cue!==undefined&&!point(d.cue))return false;
 if(d.end!==undefined){if(!Array.isArray(d.end)||d.end.length>23)return false;for(const b of d.end)if(!point(b)||!num(b.id,0,22)||typeof b.active!=='boolean')return false;}
 if(d.call!==undefined&&!(typeof d.call==='string'&&d.call.length<=24&&/^[a-z0-9:_-]*$/i.test(d.call)))return false;
 if((d.kind==='shot'||d.kind==='aim')&&!(num(d.angle,-720,720)&&num(d.power,0,100)&&point(d.cue)))return false;
 return true;
}

// Rules state sent by the shooter after each shot (their perspective). Only
// known keys and simple values pass; text like messages is never taken.
const STATE_KEYS=new Set(['turn','breaker','groups','breaking','ballInHand','placement','winner','scores','phase','clearance','breakScore','fouls','nomination','freeBall','freeBallAvailable','foul','miss','fullBallMiss','respot','respotEight','pushOutAvailable','pushOut','pushPlayer','pushChoice','foulChoice','missSequence','missWarning','tieBreaker','reSpottedBlack','offender','v']);
const simple=v=>v===null||typeof v==='boolean'||(typeof v==='number'&&Number.isFinite(v)&&Math.abs(v)<1e6)||(typeof v==='string'&&v.length<=24&&/^[a-z0-9_-]*$/i.test(v));
export function cleanState(m){
 if(!m||typeof m!=='object'||Array.isArray(m))return null;
 const out={};
 for(const [k,v] of Object.entries(m)){
  if(!STATE_KEYS.has(k))continue; // unknown or display-only fields are dropped
  if(simple(v))out[k]=v;
  else if(Array.isArray(v)&&v.length<=23&&v.every(simple))out[k]=[...v];
  else if(v&&typeof v==='object'&&!Array.isArray(v)&&Object.keys(v).length<=4&&Object.entries(v).every(([kk,vv])=>/^[a-z]{1,12}$/i.test(kk)&&simple(vv)))out[k]={...v};
 }
 const side=v=>v==='human'||v==='cpu';
 if(!side(out.turn))return null;
 if(out.winner!==undefined&&out.winner!==null&&!side(out.winner))return null;
 return out;
}

export function parseServer(raw){
 if(typeof raw!=='string'||raw.length>8000)return null;
 let m;try{m=JSON.parse(raw);}catch{return null;}
 if(!m||typeof m!=='object'||typeof m.t!=='string')return null;
 switch(m.t){
  case 'created':return validCode(m.code)&&GAMES.has(m.game)?{t:'created',code:m.code,game:m.game}:null;
  case 'joined':return validCode(m.code)&&GAMES.has(m.game)?{t:'joined',code:m.code,game:m.game,opponent:cleanName(m.opponent)}:null;
  case 'opponent':return {t:'opponent',name:cleanName(m.name)};
  case 'move':return checkMove(m.d)?{t:'move',d:m.d}:null;
  case 'resumed':return validCode(m.code)&&GAMES.has(m.game)&&(m.role==='host'||m.role==='guest')?{t:'resumed',code:m.code,game:m.game,role:m.role,opponent:m.opponent==null?null:cleanName(m.opponent),here:m.here===true}:null;
  case 'left':case 'bye':case 'pong':case 'away':case 'back':return {t:m.t};
  case 'error':return {t:'error',e:String(m.e??'').replace(/[^a-z_]/g,'').slice(0,20)};
  default:return null;
 }
}

// One connection at a time. Keeps itself alive inside API Gateway's idle limit.
export class OnlineLink{
 constructor({onMessage,onClose,onPong}){this.onMessage=onMessage;this.onClose=onClose;this.onPong=onPong;this.ws=null;this.timer=0;}
 open(token){return new Promise((resolve,reject)=>{
  this.close(true);let ws;try{ws=new WebSocket(SERVER+'?token='+encodeURIComponent(token||''));}catch(e){reject(e);return;}this.ws=ws;
  const fail=setTimeout(()=>{reject(new Error('timeout'));try{ws.close();}catch{}},10000);
  let opened=false;
  ws.onopen=()=>{opened=true;clearTimeout(fail);this.timer=setInterval(()=>this.send({a:'ping'}),4*60*1000);resolve();};
  ws.onmessage=e=>{const m=parseServer(e.data);if(!m)return;if(m.t==='pong')this.onPong?.();else this.onMessage(m);};
  ws.onclose=()=>{clearTimeout(fail);clearInterval(this.timer);if(!opened){if(this.ws===ws)this.ws=null;reject(new Error('refused'));return;}if(this.ws===ws){this.ws=null;this.onClose?.();}};
  ws.onerror=()=>{};
 });}
 get connected(){return this.ws?.readyState===1;}
 send(obj){if(this.ws?.readyState===1)this.ws.send(JSON.stringify(obj));}
 close(silent=false){clearInterval(this.timer);const ws=this.ws;this.ws=null;if(ws){if(silent)ws.onclose=null;try{ws.close();}catch{}}}
}
