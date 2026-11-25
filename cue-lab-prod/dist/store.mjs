// In-app products, sold through Google Play Billing in the Android app.
// Google Play shows each player the price in their own currency (with any
// regional pricing set in Play Console); the US prices here are only the
// fallback text. Ownership is kept on the device and replaced by Google
// Play's own list every time the app starts, so it follows the Google account.
// No in-game currency.

export const PRODUCTS={
 remove_ads:{title:'Remove ads',usd:'$4.99',grants:['ads']},
 bank_guide:{title:'Bank guide',usd:'$2.99',grants:['bank']},
 tcp:{title:'TCP',usd:'$2.99',grants:['tcp']},
 training_pack:{title:'Training Pack',usd:'$4.49',grants:['bank','tcp']},
 cue_carbon:{title:'Carbon cue',usd:'$1.99',grants:['carbon']},
 cue_diamond:{title:'Diamond cue',usd:'$4.99',grants:['diamond']},
 cue_lab_pro:{title:'Cue Lab Pro',usd:'$9.99',grants:['ads','bank','tcp','carbon','diamond']},
 // The same bundle at half price, offered only in a player's first week.
 cue_lab_pro_launch:{title:'Cue Lab Pro',usd:'$4.99',grants:['ads','bank','tcp','carbon','diamond']},
};
export const FEATURE_PRODUCT={bank:'bank_guide',tcp:'tcp'};
export const CUE_PRODUCT={carbon:'cue_carbon',diamond:'cue_diamond'};
export const LAUNCH_DAYS=7;
const DAY=24*60*60*1000;

// Only known product IDs, each once.
export function cleanOwned(list){return Array.isArray(list)?[...new Set(list.filter(id=>typeof id==='string'&&Object.hasOwn(PRODUCTS,id)))]:[];}
// Everything the owned products unlock: 'ads' (removed), 'bank', 'tcp', 'carbon', 'diamond'.
export function grantsOf(owned){const g=new Set();for(const id of cleanOwned(owned))for(const x of PRODUCTS[id].grants)g.add(x);return g;}
export function launchOfferActive(firstSeen,now=Date.now()){return Number.isFinite(firstSeen)&&firstSeen>0&&now>=firstSeen&&now-firstSeen<LAUNCH_DAYS*DAY;}
export function launchDaysLeft(firstSeen,now=Date.now()){return launchOfferActive(firstSeen,now)?Math.ceil((firstSeen+LAUNCH_DAYS*DAY-now)/DAY):0;}
// Which Cue Lab Pro product to offer right now.
export function proProduct(firstSeen,now=Date.now()){return launchOfferActive(firstSeen,now)?'cue_lab_pro_launch':'cue_lab_pro';}
// A price string from Google Play is shown as-is only if it looks like a price.
export function cleanPrice(p){return typeof p==='string'&&p.length>0&&p.length<=24&&/\d/.test(p)&&!/[<>]/.test(p)?p:null;}
