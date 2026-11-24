// Online play client. Zero trust: the only server is Cue Lab's own (TLS), and
// every message from it is validated field by field before the game uses it.
// Names are cleaned and only ever shown as text (never as HTML).

export const SERVER='wss://play.cuelab.holadmex.online';
export const INVITE_BASE='https://cuelab.holadmex.online/j/';
const CODE=/^[A-HJ-NP-Z2-9]{8}$/;
const GAMES=new Set(['eight','nine','snooker']);
const num=(v,lo,hi)=>typeof v==='number'&&Number.isFinite(v)&&v>=lo&&v<=hi;

export const validCode=c=>typeof c==='string'&&CODE.test(c);
export const normaliseCode=c=>String(c??'').toUpperCase().replace(/[^A-Z0-9]/g,'').slice(0,8);
export const cleanName=n=>String(n??'').replace(/[^\p{L}\p{N} ._-]/gu,'').trim().slice(0,16)||'Player';

// Same limits as the server: known keys only, bounded numbers.
export function checkMove(d){
 if(!d||typeof d!=='object'||Array.isArray(d))return false;
 if(JSON.stringify(d).length>3000)return false;
 const allowed=new Set(['n','angle','power','top','side','cue','end','kind','call']);
 for(const k of Object.keys(d))if(!allowed.has(k))return false;
 if(!num(d.n,0,1e6))return false;
 if(!['shot','aim','choice','resign'].includes(d.kind))return false;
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
 constructor({onMessage,onClose}){this.onMessage=onMessage;this.onClose=onClose;this.ws=null;this.timer=0;}
 open(token){return new Promise((resolve,reject)=>{
  this.close(true);let ws;try{ws=new WebSocket(SERVER+'?token='+encodeURIComponent(token||''));}catch(e){reject(e);return;}this.ws=ws;
  const fail=setTimeout(()=>{reject(new Error('timeout'));try{ws.close();}catch{}},10000);
  let opened=false;
  ws.onopen=()=>{opened=true;clearTimeout(fail);this.timer=setInterval(()=>this.send({a:'ping'}),4*60*1000);resolve();};
  ws.onmessage=e=>{const m=parseServer(e.data);if(m&&m.t!=='pong')this.onMessage(m);};
  ws.onclose=()=>{clearTimeout(fail);clearInterval(this.timer);if(!opened){if(this.ws===ws)this.ws=null;reject(new Error('refused'));return;}if(this.ws===ws){this.ws=null;this.onClose?.();}};
  ws.onerror=()=>{};
 });}
 get connected(){return this.ws?.readyState===1;}
 send(obj){if(this.ws?.readyState===1)this.ws.send(JSON.stringify(obj));}
 close(silent=false){clearInterval(this.timer);const ws=this.ws;this.ws=null;if(ws){if(silent)ws.onclose=null;try{ws.close();}catch{}}}
}
