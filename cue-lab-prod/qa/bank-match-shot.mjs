// Screenshot (test only): the Bank guide with its lesson in a 1 on 1 match (prepared example, your turn).
import fs from 'node:fs/promises';
import {call,evaluate,wait} from './cdp.mjs';
import {installTutorialFixtures} from './tutorial-fixtures.mjs';
await call('Network.enable');await call('Network.setCacheDisabled',{cacheDisabled:true});await installTutorialFixtures();
await call('Emulation.setDeviceMetricsOverride',{width:891,height:411,deviceScaleFactor:2,mobile:true});
await call('Page.navigate',{url:'http://127.0.0.1:8765/?v=bm'});await wait(1500);
await evaluate("localStorage.setItem('cue-lab-purchases','[\"cue_lab_pro\"]')");await call('Page.navigate',{url:'http://127.0.0.1:8765/?v=bm2'});await wait(2500);
await evaluate("tutorialDemo.setup('nine')");await wait(500);await evaluate("document.getElementById('mmResume')?.click();document.getElementById('mainMenu').hidden=true");await wait(500);

await evaluate("document.getElementById('bank').click()");await wait(12000);
// Swing the stick: aims that would send ball 1 to different pockets directly, so the suggested bank changes.
for(const [k,pk] of [[1,3],[2,4],[3,1]]){await evaluate(`tutorialDemo.potAim(1,${pk})`);await wait(12000);await fs.writeFile(process.argv[2].replace('.png','-'+k+'.png'),Buffer.from((await call('Page.captureScreenshot',{format:'png'})).data,'base64'));}
const st=await evaluate("[document.body.classList.contains('in-match'),document.getElementById('bank').classList.contains('active'),document.getElementById('matchStatus').textContent]");console.log(JSON.stringify(st));
await fs.writeFile(process.argv[2],Buffer.from((await call('Page.captureScreenshot',{format:'png'})).data,'base64'));process.exit(0);
