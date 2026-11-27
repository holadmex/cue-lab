// Screenshots (test only): cushion shots from the rail sweep as the app draws them (white bouncing off its own
// cushion, white into a pocket jaw, ball passing a pocket, ghost at the cushion). Out: argv[2] folder.
import fs from 'node:fs/promises';
import {call,evaluate,wait} from './cdp.mjs';
import {installTutorialFixtures} from './tutorial-fixtures.mjs';
const out=process.argv[2];await fs.mkdir(out,{recursive:true});
await call('Network.enable');await call('Network.setCacheDisabled',{cacheDisabled:true});await installTutorialFixtures();
await call('Emulation.setDeviceMetricsOverride',{width:891,height:411,deviceScaleFactor:2,mobile:true});
await call('Page.navigate',{url:'http://127.0.0.1:8765/?v=rs'});await wait(2500);
const shots={
 'white-off-own-cushion':['eight',{x:4.1,y:23.6},[{id:1,x:3.4,y:33.6}],96.50417294070938,85,0,0],
 'white-into-side-jaw':['nine',{x:126.2454576339107,y:3.1125074660219254},[{id:1,x:106.34201155030169,y:7.298282787273639},{id:9,x:100.56297894649323,y:9.548595208738762}],178.8819585732689,46.6,0.56,0],
 'ball-passes-side-pocket':['eight',{x:90.8,y:108.4},[{id:1,x:100.8,y:107.9}],-2.9124052261117472,60,-1,0.8],
 'ghost-at-cushion':['eight',{x:76.05126265847083,y:29.848737341529166},[{id:1,x:100.8,y:5.1}],-55.14512918330152,60,-1,0.8],
 'snooker-jaw-soft':['snooker',{x:195.55703371641007,y:5.081758468503034},[{id:1,x:160.605,y:3.25}],-180+(Math.atan2(3.25-5.081758468503034,160.605-195.55703371641007)*180/Math.PI+180)+2.426,12,0,0],
 'snooker-jaw-firm':['snooker',{x:195.55703371641007,y:5.081758468503034},[{id:1,x:160.605,y:3.25}],-180+(Math.atan2(3.25-5.081758468503034,160.605-195.55703371641007)*180/Math.PI+180)+2.426,45,0,0]};
for(const [name,[game,c,objs,a,pw,t,s]] of Object.entries(shots)){
 await evaluate(`tutorialDemo.setup(${JSON.stringify(game)})`);await wait(300);await evaluate("document.getElementById('mmResume')?.click();document.getElementById('mainMenu').hidden=true");
 await evaluate(`tutorialDemo.place(${JSON.stringify(c)},${JSON.stringify(objs)},${a},${pw},${t},${s})`);await wait(900);
 await fs.writeFile(`${out}/${name}.png`,Buffer.from((await call('Page.captureScreenshot',{format:'png'})).data,'base64'));console.log('shot',name);}
process.exit(0);
