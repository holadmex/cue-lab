// Cue unlocks, cue trials, "remove ads" and ad pacing. No in-game currency.
// Everything is stored on the device. The rules are deliberately gentle: no
// ads during play, none in practice, none for a new player's first matches,
// and long gaps between them. Rewarded ads are always the player's choice.

// Cues can be bought, or earned by winning 1-on-1 matches against Intermediate
// or Professional (Beginner wins don't count, so they can't be farmed).
export const CUE_WINS={carbon:10,diamond:30};
export const TRIAL_MATCHES=3;             // "try a cue" from one rewarded ad
export const REMOVE_ADS_PRICE='$2.99';
export const AD_POLICY={
 firstFreeMatches:5,   // the first full-screen ad comes only after 5 games have been played
 everyMatches:5,       // then at most one after every 5 finished games
 watchEvery:3,         // or after every 3 computer-vs-computer games watched
 minGapMs:4*60*1000,   // and never within 4 minutes of the previous ad
};

export function newWallet(){return {wins:0,rentals:{},adsRemoved:false,matchesPlayed:0,matchesSinceAd:0,watchSinceAd:0,lastAdAt:0};}
export function loadWallet(storage){try{const w={...newWallet(),...JSON.parse(storage.getItem('cue-lab-wallet')||'{}')};delete w.coins;delete w.coinAds;return w;}catch{return newWallet();}}
export function saveWallet(storage,w){try{storage.setItem('cue-lab-wallet',JSON.stringify(w));}catch{}}

// A finished 1-on-1 match. Returns the cue ids this win has just earned.
export function finishMatch(w,{won,difficulty}){
 w.matchesPlayed++;w.matchesSinceAd++;
 if(!won||difficulty==='easy')return [];
 w.wins++;return Object.entries(CUE_WINS).filter(([,n])=>w.wins===n).map(([id])=>id);
}
export function earnedCue(w,id){return id in CUE_WINS&&w.wins>=CUE_WINS[id];}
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

// Rewarded: try a cue for a few matches. Counts as an ad for pacing, so a
// full-screen ad never follows straight after one the player chose to watch.
export function rentCue(w,id,now=Date.now()){w.rentals[id]=(w.rentals[id]||0)+TRIAL_MATCHES;w.lastAdAt=now;return w.rentals[id];}
// A trial is used up one match at a time, counted when a 1-on-1 match starts.
export function useTrial(w,id){if(!(w.rentals[id]>0))return null;w.rentals[id]--;return w.rentals[id];}
