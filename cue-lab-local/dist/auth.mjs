// Player accounts (Amazon Cognito), created silently on this device.
// The player only ever sees their username. Behind it:
//   Cognito username  "<username>-<3 random chars>"  (hidden; unique per account)
//   password          40 random characters, kept only on this device
//   "name" attribute  the display name the player chose (editable)
// Talks only to Cognito over HTTPS; tokens are kept in memory.

export const REGION='eu-west-2';
export const USER_POOL_ID='eu-west-2_2tCJphvIo';
export const CLIENT_ID='1cb8o84pmq429u2smdlitope7d';
const ENDPOINT=`https://cognito-idp.${REGION}.amazonaws.com/`;
const STORE='cue-lab-account';

const SUFFIX='abcdefghjkmnpqrstuvwxyz23456789';
const PW='abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789!@#%^*-_=+';
const pick=(alphabet,n)=>{let s='';for(const b of crypto.getRandomValues(new Uint8Array(n)))s+=alphabet[b%alphabet.length];return s;};
export const hiddenUsername=name=>name.trim().replace(/\s+/g,'_').slice(0,16)+'-'+pick(SUFFIX,3);
export const devicePassword=()=>'aA9!'+pick(PW,36);

async function cognito(target,body){
 const res=await fetch(ENDPOINT,{signal:AbortSignal.timeout(20000),method:'POST',headers:{'Content-Type':'application/x-amz-json-1.1','X-Amz-Target':'AWSCognitoIdentityProviderService.'+target},body:JSON.stringify(body)});
 const data=await res.json().catch(()=>({}));
 if(!res.ok){const e=new Error(data.message||target+' failed');e.code=String(data.__type||'').split('#').pop();throw e;}
 return data;
}
const load=()=>{try{return JSON.parse(localStorage.getItem(STORE)||'null');}catch{return null;}};
const save=a=>{try{localStorage.setItem(STORE,JSON.stringify(a));}catch{}};
let session=null; // {id, access, exp}

export const hasAccount=()=>!!load()?.u;
// The account's full name (username plus 3 characters), for deletion requests.
export const accountName=()=>load()?.u||'';

// Create the account for this device (retries if the random suffix is taken).
export async function register(name){
 for(let i=0;i<5;i++){
  const u=hiddenUsername(name),p=devicePassword();
  try{await cognito('SignUp',{ClientId:CLIENT_ID,Username:u,Password:p,UserAttributes:[{Name:'name',Value:name}]});save({u,p,name});await signIn();return;}
  catch(e){if(e.code!=='UsernameExistsException')throw e;}
 }
 throw new Error('Could not create your account. Please try again.');
}
export async function signIn(){
 const a=load();if(!a)throw new Error('No account on this device');
 const r=await cognito('InitiateAuth',{ClientId:CLIENT_ID,AuthFlow:'USER_PASSWORD_AUTH',AuthParameters:{USERNAME:a.u,PASSWORD:a.p}});
 const t=r.AuthenticationResult;session={id:t.IdToken,access:t.AccessToken,exp:Date.now()+(t.ExpiresIn||3600)*1000};
}
// A fresh ID token for the game server (signs in again when it is about to expire).
export async function idToken(){if(!session||Date.now()>session.exp-120e3)await signIn();return session.id;}
// Change the display name; the hidden username never changes.
export async function rename(name){
 const a=load();if(!a)return register(name);
 if(!session||Date.now()>session.exp-120e3)await signIn();
 await cognito('UpdateUserAttributes',{AccessToken:session.access,UserAttributes:[{Name:'name',Value:name}]});
 save({...a,name});await signIn(); // new token carries the new name
}
// Delete this device's account from the server (Google Play requires players
// to be able to do this in the app). An account already gone counts as done.
export async function deleteAccount(){
 if(pending)await pending.catch(()=>{});
 const a=load();if(!a)return;
 try{if(!session||Date.now()>session.exp-120e3)await signIn();await cognito('DeleteUser',{AccessToken:session.access});}
 catch(e){if(e.code!=='NotAuthorizedException'&&e.code!=='UserNotFoundException')throw e;}
 session=null;try{localStorage.removeItem(STORE);}catch{}
}
// Make sure the account exists and matches the current name. Safe to call often.
// Calls that overlap (e.g. Save then Create game) share one request, so a
// device never ends up with two accounts.
let pending=null;
// Cognito's answers when the account itself is gone (not a network or service problem).
const accountGone=e=>e.code==='UserNotFoundException'||(e.code==='NotAuthorizedException'&&/incorrect username or password|revoked|does not exist/i.test(e.message||''));
export function ensureAccount(name){
 if(pending)return pending.catch(()=>{}).then(()=>ensureAccount(name));
 pending=(async()=>{const a=load();if(!a)return register(name);
  try{if(a.name!==name)return await rename(name);if(!session)await signIn();}
  catch(e){
   // The account was deleted on the server (e.g. after an emailed deletion request):
   // forget it on this device and report AccountGone, so the app asks for a new
   // username instead of failing to connect for ever.
   if(!accountGone(e))throw e;
   session=null;try{localStorage.removeItem(STORE);}catch{}
   const gone=new Error('This online account no longer exists.');gone.code='AccountGone';throw gone;
  }})().finally(()=>{pending=null;});
 return pending;
}
