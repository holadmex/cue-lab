// Tells the Android app that the page's splash is on screen, so the system
// splash can hand over without a plain-colour frame in between.
requestAnimationFrame(()=>requestAnimationFrame(()=>{try{window.CueLabNative?.splashPainted?.();}catch(e){}}));
