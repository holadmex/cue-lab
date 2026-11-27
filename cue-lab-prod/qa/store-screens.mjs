// Store-listing screenshots from the real web build (1920x1080, 16:9 as Google Play allows).
// Uses the tutorial fixtures for exact aim only; nothing here ships in the app.
import fs from 'node:fs/promises';
import {boot,layout,tap,set,wait,call,evaluate,spin,drag} from './ui.mjs';
import {installTutorialFixtures} from './tutorial-fixtures.mjs';
const out=process.argv[2];await fs.mkdir(out,{recursive:true});
const lessons=JSON.parse(await fs.readFile(new URL('../tutorial-work/lessons.json',import.meta.url)));
await installTutorialFixtures();await boot();
await call('Network.enable');await call('Network.setCacheDisabled',{cacheDisabled:true});
await call('Emulation.setDeviceMetricsOverride',{width:960,height:540,deviceScaleFactor:2,mobile:true});await wait(800);
const shot=async n=>{await wait(700);await evaluate("[...document.querySelectorAll('body *')].filter(e=>!e.children.length&&/whenever you like|drag to place/i.test(e.textContent)&&!e.closest('#creatorTray')).forEach(e=>e.textContent='')");await fs.writeFile(`${out}/${n}.png`,Buffer.from((await call('Page.captureScreenshot',{format:'png'})).data,'base64'));console.log('saved',n);};
const close=()=>evaluate("document.querySelectorAll('dialog[open]').forEach(d=>d.close())");
const guide=async on=>{if(await evaluate("document.querySelector('#guide').getAttribute('aria-pressed')")!==String(on))await tap('#guide');};
const toMain=async()=>{await close();if(await evaluate("document.getElementById('mainMenu').hidden")){await tap('#leaveGame');await wait(400);if(await evaluate("leaveDialog.open"))await tap('#leaveYes');await wait(500);}if(await evaluate("document.getElementById('mmPageMain').hidden"))await tap('.mm-page:not([hidden]) .mm-home');await wait(600);};
await set('clothColour','baize');
// 1 main menu
await toMain();await shot('01-menu');
// 2 practice shot with the guide
await tap('#mmPractice');await tap('[data-mm-setup="rack"]');await wait(500);
const f=lessons[0];await layout(f);await guide(true);await evaluate("matchStatus.textContent='';mode.textContent='8-BALL PRACTICE'");await shot('02-guide');
// 3 spin panel
await spin(1.4,-.8);await shot('03-spin');await close();await evaluate("document.querySelector('#closeSpin')?.click()");
// 4 TCP coach
await tap('#measure');await wait(600);await shot('04-tcp');await evaluate("document.querySelector('#closeCoach')?.click()");
// 5 snooker match (prepared example)
const match=async(game,level)=>{await toMain();await tap('#mmPlay');await wait(400);await tap(`[data-mm-game="${game}"]`);await wait(400);await tap(`#mmPageLevel [data-mm-level="${level}"]`);await wait(2500);await guide(true);};
await match('snooker','hard');await shot('05-snooker');
await match('nine','medium');await shot('06-nine');
// 7 1 on 1 levels
await toMain();await tap('#mmPlay');await wait(400);await tap('[data-mm-game="eight"]');await shot('07-levels');
// 8 Play with Friend
await toMain();await tap('#mmFriends');await shot('08-friends');
// 9 Cue shop
await toMain();await tap('#mmCues');await shot('09-shop');
process.exit(0);
