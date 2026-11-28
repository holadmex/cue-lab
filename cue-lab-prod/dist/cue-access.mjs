// One rewarded ad grants one cue session. Active use is memory-only: restarting
// the app ends that session. Opening Settings does not spend another pass.
export class CueSession {
 constructor(){this.kind=null;this.active=new Set();}
 begin(kind){if(kind==='practice'&&this.kind==='practice')return;this.end();this.kind=kind;}
 end(){this.kind=null;this.active.clear();}
 available(wallet,id){return this.active.has(id)||(wallet.rentals[id]||0)>0;}
 use(wallet,id){if(this.active.has(id))return true;if(!this.kind||this.kind==='watch'||!(wallet.rentals[id]>0))return false;wallet.rentals[id]--;this.active.add(id);return true;}
}
