// Renders the web app icons (infra/web-icons/*.png) from dist/logo-mark.svg
// using a Chrome instance with remote debugging (CUELAB_CDP_PORT, default 9226).
// Usage: CUELAB_CDP_PORT=9227 node infra/make-icons.mjs
import {call,wait,ws} from '../qa/cdp.mjs';
import fs from 'node:fs/promises';

const svg=await fs.readFile(new URL('../dist/logo-mark.svg',import.meta.url),'utf8');
const out=new URL('./web-icons/',import.meta.url);
const ground='#0a2048'; // matches the logo's outer colour
// iOS rounds corners itself, so icons are full-bleed squares; "maskable" keeps a safe margin.
for(const [name,size,pad] of [['icon-512.png',512,0],['icon-192.png',192,0],['apple-touch-icon.png',180,0],['icon-maskable-512.png',512,.1]]){
 const inner=svg.replace('rx="22"','rx="0"');
 const html=`<body style="margin:0;background:${ground}"><div style="width:${size}px;height:${size}px;display:grid;place-items:center;background:${ground}"><img src="data:image/svg+xml;charset=utf-8,${encodeURIComponent(inner)}" style="width:${size*(1-2*pad)}px;height:${size*(1-2*pad)}px"></div></body>`;
 await call('Emulation.setDeviceMetricsOverride',{width:size,height:size,deviceScaleFactor:1,mobile:false});
 const {frameTree}=await call('Page.getFrameTree');await call('Page.setDocumentContent',{frameId:frameTree.frame.id,html});await wait(400);
 const r=await call('Page.captureScreenshot',{format:'png',clip:{x:0,y:0,width:size,height:size,scale:1}});
 await fs.writeFile(new URL(name,out),Buffer.from(r.data,'base64'));
}
await call('Emulation.clearDeviceMetricsOverride');ws.close();console.log('icons written to infra/web-icons/');
