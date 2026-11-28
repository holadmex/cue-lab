// Purchased cues, one-session rewarded cue passes and ad pacing (purchases: store.mjs). No in-game currency.
// Everything is stored on the device. The rules are deliberately gentle: no
// ads during play, none in practice, none for a new player's first matches,
// and long gaps between them. Rewarded ads are always the player's choice.

// Buying grants permanent ownership. Rewarded ads grant temporary use only.
export const CUE_WINS={}; // Wins never grant cue ownership.
export const TRIAL_MATCHES=1;             // one match or practice session per rewarded ad
export const AD_POLICY={
 firstFreeMatches:3,   // no full-screen ad during a new player's first 3 games
 everyMatches:2,       // then at most one after every 2 finished games
 watchEvery:3,         // or after every 3 computer-vs-computer games watched
 minGapMs:3*60*1000,   // and never within 3 minutes of the previous ad
};

export function newWallet(){return {wins:0,rentals:{},adsRemoved:false,matchesPlayed:0,matchesSinceAd:0,watchSinceAd:0,lastAdAt:0};}
export function loadWallet(storage){try{const raw=JSON.parse(storage.getItem('cue-lab-wallet')||'{}')||{},w=newWallet();for(const k of ['wins','matchesPlayed','matchesSinceAd','watchSinceAd','lastAdAt'])w[k]=Number.isFinite(raw[k])&&raw[k]>=0?Math.floor(raw[k]):0;w.adsRemoved=raw.adsRemoved===true;for(const id of ['carbon','diamond'])if(Number(raw.rentals?.[id])>0)w.rentals[id]=1;return w;}catch{return newWallet();}}
export function saveWallet(storage,w){try{storage.setItem('cue-lab-wallet',JSON.stringify(w));}catch{}}

// Record a finished 1-on-1 match; never grant cue ownership.
export function finishMatch(w,{won,difficulty}){
 w.matchesPlayed++;w.matchesSinceAd++;
 if(!won||difficulty==='easy')return [];
 w.wins++;return [];
}
export function earnedCue(w,id){return false;}
export function finishWatch(w){w.watchSinceAd++;}
// Pass & Play between friends on one phone: counts towards ad pacing, not towards earning cues.
export function finishFriendGame(w){w.matchesPlayed++;w.matchesSinceAd++;}

// Full-screen ads only ever show between games, through this check.
export function interstitialDue(w,kind,now=Date.now()){
 if(w.adsRemoved)return false;
 if(now-(w.lastAdAt||0)<AD_POLICY.minGapMs)return false;
 if(kind==='watch')return w.watchSinceAd>=AD_POLICY.watchEvery;
 return w.matchesPlayed>=AD_POLICY.firstFreeMatches&&w.matchesSinceAd>=AD_POLICY.everyMatches;
}
export function adShown(w,now=Date.now()){w.lastAdAt=now;w.matchesSinceAd=0;w.watchSinceAd=0;}

// Rewarded: one cue session. A second ad does not stack passes. Counts as an ad, so a
// full-screen ad never follows straight after one the player chose to watch.
export function rentCue(w,id,now=Date.now()){w.rentals[id]=1;w.lastAdAt=now;return w.rentals[id];}
// Legacy helper; the app consumes passes through CueSession.
export function useTrial(w,id){if(!(w.rentals[id]>0))return null;w.rentals[id]--;return w.rentals[id];}
