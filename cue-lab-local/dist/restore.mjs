// Only a matching native query result can confirm restoration. Timeouts do not
// infer ownership and older requests cannot overwrite a later retry.
export function createRestore({send,show,apply,setTimer=setTimeout,clearTimer=clearTimeout}){
 let serial=0,active=null,timer=null;
 const finish=()=>{clearTimer(timer);timer=null;active=null;};
 return {
 start(){finish();const id=String(++serial);active=id;show('checking','Checking Google Play…');
 timer=setTimer(()=>{if(active!==id)return;finish();show('error','No response from Google Play. Check your connection and retry.');},20000);
 try{send(id);}catch{finish();show('error','Google Play is unavailable. Please retry.');}return id;},
 result(r){if(!r||r.requestId!==active)return false;if(r.state==='ok'&&Array.isArray(r.owned)){const owned=r.owned;finish();apply(owned);show('success',owned.length?'Purchases restored.':'No purchases found on this Google account.');return true;}if(r.state==='error'){finish();show('error','Could not check Google Play. Your existing access is unchanged. Retry when connected.');return true;}return false;},
 dispose:finish
 };
}
