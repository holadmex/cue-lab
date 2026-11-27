// Screenshot of the practice bank lesson overlay (test only).
import fs from 'node:fs/promises';
import {boot,tap,wait,call,evaluate,dragBall,set} from './ui.mjs';
import {installTutorialFixtures} from './tutorial-fixtures.mjs';
await call('Network.enable');await call('Network.setCacheDisabled',{cacheDisabled:true});
await installTutorialFixtures();await boot();
await call('Emulation.setDeviceMetricsOverride',{width:960,height:540,deviceScaleFactor:2,mobile:true});await wait(800);
const st=()=>evaluate("[mainMenu.hidden,document.body.className,[...document.querySelectorAll('dialog[open]')].map(d=>d.id).join()]");
await evaluate("document.querySelectorAll('dialog[open]').forEach(d=>d.close())");
if(!(await evaluate('mainMenu.hidden'))){await evaluate("mmResume.hidden?(mmPractice.click(),document.querySelector('[data-mm-setup=rack]').click()):mmResume.click()");await wait(800);}
console.log('state',await st());
await evaluate("document.getElementById('new').click()");await wait(400);await evaluate("document.querySelector('[data-setup=empty]').click()");await wait(800);
console.log('state',await st());
await dragBall({x:51.52,y:56},{x:60,y:70});
await set('addNumber',1);await evaluate("document.querySelector('[data-ball=\"1\"]').click()");await wait(300);await dragBall({x:30,y:20},{x:130,y:62});
await evaluate("exitCreator.click()");await wait(500);
const pos=process.argv[3]||'2';
await evaluate("document.getElementById('bank').click()");await wait(400);
await evaluate(`(()=>{const b=document.getElementById('bankBall');b.value='1';b.dispatchEvent(new Event('change'));const s=document.getElementById('bankPocket');s.value='${pos}';s.dispatchEvent(new Event('change'));})()`);
await wait(900);console.log('state',await st());
await fs.writeFile(process.argv[2],Buffer.from((await call('Page.captureScreenshot',{format:'png'})).data,'base64'));
console.log(await evaluate("document.getElementById('bankRouteHint').textContent"));process.exit(0);
