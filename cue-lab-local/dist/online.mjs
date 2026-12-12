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
// Friend tag: the account's unique name ("ola-x2z"), lower case like the server keeps it.
const TAG=/^[\p{L}\p{N}_.-]{1,16}-[a-z2-9]{3}$/u;
export const cleanTag=t=>{const v=String(t??'').normalize('NFC').trim().toLowerCase();return TAG.test(v)?v:'';};
const ONS=new Set(['menu','game']);
const friendOf=f=>f&&typeof f==='object'&&cleanTag(f.tag)?{tag:cleanTag(f.tag),name:cleanName(f.name),on:ONS.has(f.on)?f.on:null}:null;

// Same limits as the server: known keys only, bounded numbers.
export function checkMove(d){
 if(!d||typeof d!=='object'||Array.isArray(d))return false;
 if(JSON.stringify(d).length>3000)return false;
 const allowed=new Set(['n','angle','power','top','side','cue','end','kind','call','m']);
 for(const k of Object.keys(d))if(!allowed.has(k))return false;
 if(!num(d.n,0,1e6)||!Number.isInteger(d.n))return false;
 if(!['shot','aim','state','net','choice','resign'].includes(d.kind))return false;
 if(d.kind==='net'&&!(typeof d.call==='string'&&/^rtt:\d{1,5}$/.test(d.call)))return false;
 if(d.m!==undefined&&!(d.kind==='state'&&cleanState(d.m)))return false;
 if(d.angle!==undefined&&!num(d.angle,-720,720))return false;
 if(d.power!==undefined&&!num(d.power,0,100))return false;
 if(d.top!==undefined&&!num(d.top,-2,2))return false;
 if(d.side!==undefined&&!num(d.side,-2,2))return false;
 const point=p=>p&&typeof p==='object'&&!Array.isArray(p)&&num(p.x,-50,450)&&num(p.y,-50,250);
 if(d.cue!==undefined&&!point(d.cue))return false;
 if(d.end!==undefined){if(!Array.isArray(d.end)||d.end.length>23)return false;const seen=new Set();for(const b of d.end){if(!point(b)||!Number.isInteger(b.id)||b.id<0||b.id>22||typeof b.active!=='boolean'||seen.has(b.id))return false;for(const k of Object.keys(b))if(k!=='id'&&k!=='x'&&k!=='y'&&k!=='active')return false;seen.add(b.id);}}
 if(d.call!==undefined&&!(typeof d.call==='string'&&d.call.length<=24&&/^[a-z0-9:_-]*$/i.test(d.call)))return false;
 if((d.kind==='shot'||d.kind==='aim')&&!(num(d.angle,-720,720)&&num(d.power,0,100)&&point(d.cue)))return false;
 return true;
}

// Rules state sent by the shooter after each shot (their perspective). Every
// key is strictly type-checked; unknown, malformed or display-only fields are dropped.
const sideVal=v=>v==='human'||v==='cpu';
const intIn=(v,lo,hi)=>typeof v==='number'&&Number.isInteger(v)&&v>=lo&&v<=hi;
const pairObj=(v,check)=>v&&typeof v==='object'&&!Array.isArray(v)&&Object.keys(v).length===2&&Object.hasOwn(v,'human')&&Object.hasOwn(v,'cpu')&&check(v.human)&&check(v.cpu)?{human:v.human,cpu:v.cpu}:undefined;
const STATE_CHECKS={
 turn:v=>sideVal(v)?v:undefined,
 breaker:v=>sideVal(v)?v:undefined,
 winner:v=>v===null||sideVal(v)?v:undefined,
 pushPlayer:v=>v===null||sideVal(v)?v:undefined,
 tieBreaker:v=>v===null||sideVal(v)?v:undefined,
 offender:v=>v===null||sideVal(v)?v:undefined,
 groups:v=>v===null?null:pairObj(v,x=>x==='solids'||x==='stripes'),
 scores:v=>pairObj(v,x=>intIn(x,0,999)),
 fouls:v=>pairObj(v,x=>intIn(x,0,10)),
 breaking:v=>typeof v==='boolean'?v:undefined,
 ballInHand:v=>typeof v==='boolean'?v:undefined,
 freeBallAvailable:v=>typeof v==='boolean'?v:undefined,
 miss:v=>typeof v==='boolean'?v:undefined,
 fullBallMiss:v=>typeof v==='boolean'?v:undefined,
 respotEight:v=>typeof v==='boolean'?v:undefined,
 pushOutAvailable:v=>typeof v==='boolean'?v:undefined,
 pushOut:v=>typeof v==='boolean'?v:undefined,
 pushChoice:v=>typeof v==='boolean'?v:undefined,
 foulChoice:v=>typeof v==='boolean'?v:undefined,
 missWarning:v=>typeof v==='boolean'?v:undefined,
 reSpottedBlack:v=>typeof v==='boolean'?v:undefined,
 placement:v=>v===null||v==='head'||v==='D'?v:undefined,
 phase:v=>v==='red'||v==='colour'||v==='clearance'?v:undefined,
 clearance:v=>intIn(v,16,22)?v:undefined,
 breakScore:v=>intIn(v,0,999)?v:undefined,
 nomination:v=>v===null||intIn(v,16,21)?v:undefined,
 freeBall:v=>v===null||intIn(v,1,21)?v:undefined,
 missSequence:v=>intIn(v,0,10)?v:undefined,
 v:v=>intIn(v,0,1e6)?v:undefined,
 foul:v=>v===null||(typeof v==='string'&&v.length<=24&&/^[a-z0-9_-]*$/i.test(v))?v:undefined,
 respot:v=>Array.isArray(v)&&v.length<=23&&v.every(x=>intIn(x,1,21))?[...v]:undefined,
};
export function cleanState(m){
 if(!m||typeof m!=='object'||Array.isArray(m))return null;
 if(!sideVal(m.turn))return null;
 if(Object.hasOwn(m,'winner')&&m.winner!==undefined&&m.winner!==null&&!sideVal(m.winner))return null;
 const out={};
 for(const [k,check] of Object.entries(STATE_CHECKS)){
  if(!Object.hasOwn(m,k)||m[k]===undefined)continue;
  const val=check(m[k]);
  if(val!==undefined)out[k]=val;
 }
 return out;
}

export function parseServer(raw){
 if(typeof raw!=='string'||raw.length>8000)return null;
 let m;try{m=JSON.parse(raw);}catch{return null;}
 if(!m||typeof m!=='object'||typeof m.t!=='string')return null;
 switch(m.t){
  case 'created':return validCode(m.code)&&GAMES.has(m.game)?{t:'created',code:m.code,game:m.game,invite:m.invite===true}:null;
  case 'me':return cleanTag(m.tag)?{t:'me',tag:cleanTag(m.tag),name:cleanName(m.name)}:null;
  case 'friends':return Array.isArray(m.list)&&m.list.length<=100&&Array.isArray(m.reqs)&&m.reqs.length<=30?{t:'friends',list:m.list.map(friendOf).filter(Boolean),reqs:m.reqs.map(friendOf).filter(Boolean)}:null;
  case 'presence':{const f=friendOf(m);return f?{t:'presence',...f}:null;}
  case 'friendReq':{const f=friendOf(m);return f?{t:'friendReq',tag:f.tag,name:f.name}:null;}
  case 'friendSent':return {t:'friendSent',name:cleanName(m.name)};
  case 'invited':return validCode(m.code)&&GAMES.has(m.game)&&cleanTag(m.tag)?{t:'invited',code:m.code,game:m.game,tag:cleanTag(m.tag),name:cleanName(m.name),coach:m.coach===true,expires:num(m.expires,5,120)?m.expires:45}:null;
  case 'declined':return {t:'declined',name:cleanName(m.name)};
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
