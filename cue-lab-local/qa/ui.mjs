import {call,evaluate,wait} from './cdp.mjs';export {call,evaluate,wait};
export async function tap(selector){const p=await evaluate(`(()=>{const r=document.querySelector(${JSON.stringify(selector)}).getBoundingClientRect();return{x:r.x+r.width/2,y:r.y+r.height/2}})()`);await click(p);await wait(120);}
export async function click(p){await call('Input.dispatchMouseEvent',{type:'mousePressed',...p,button:'left',clickCount:1});await call('Input.dispatchMouseEvent',{type:'mouseReleased',...p,button:'left',clickCount:1});}
export const set=(id,value)=>evaluate(`(()=>{const e=document.getElementById(${JSON.stringify(id)});e.value=${JSON.stringify(value)};e.dispatchEvent(new Event('input'));e.dispatchEvent(new Event('change'));})()`);
export async function point(x,y){return evaluate(`(()=>{const r=document.querySelector('#table').getBoundingClientRect(),s=Math.min(r.width/1040,r.height/550);return{x:r.x+(r.width-1040*s)/2+(37.4+${x}*(965.2/224))*s,y:r.y+(r.height-550*s)/2+(33.7+${y}*(965.2/224))*s}})()`);}
export async function ballTap(b){await click(await point(b.x,b.y));await wait(120);}
export async function gesture(a,b,steps=20){await call('Input.dispatchMouseEvent',{type:'mousePressed',...a,button:'left',clickCount:1});for(let i=1;i<=steps;i++){await call('Input.dispatchMouseEvent',{type:'mouseMoved',x:a.x+(b.x-a.x)*i/steps,y:a.y+(b.y-a.y)*i/steps,button:'left',buttons:1});await wait(20);}await call('Input.dispatchMouseEvent',{type:'mouseReleased',...b,button:'left',clickCount:1});await wait(100);}
export async function dragBall(from,to){await gesture(await point(from.x,from.y),await point(to.x,to.y));}
export async function drag(selector,fx,fy,tx,ty){const r=await evaluate(`document.querySelector(${JSON.stringify(selector)}).getBoundingClientRect().toJSON()`);await gesture({x:r.x+r.width*fx,y:r.y+r.height*fy},{x:r.x+r.width*tx,y:r.y+r.height*ty});}
export async function until(expr,timeout=40000){const end=Date.now()+timeout;while(!await evaluate(expr)){if(Date.now()>end)throw Error('Timeout '+expr);await wait(100);}}
export async function layout(f){await tap('#new');await tap('[data-setup="empty"]');await dragBall({x:51.52,y:56},f.cue);for(const b of f.objects){await set('addNumber',b.id);await tap('[data-ball="'+b.id+'"]');await dragBall({x:30,y:20},b);}await evaluate("document.getElementById('exitCreator').click()"); /* prepared positions only: players keep the tray */await set('power',f.power);await aim(f.objects[0],f.pocket);}
// Exact pot aim for prepared lessons (fixture hook; same physics refinement the app uses).
export async function aim(b,pocket){if(!await evaluate(`tutorialDemo.potAim(${b.id},${pocket})`))throw Error('potAim failed for ball '+b.id);}
export async function spin(top,side){await tap('#spinButton');await tap('#center');await drag('#spin',.5,.5,.5+side/3.35*.42,.5-top/3.35*.42);}
export async function shoot(power){await drag('#power',.5,.08,.5,.08+power*.008);await until("!document.querySelector('#shoot').disabled");}
export async function boot(){await call('Emulation.setDeviceMetricsOverride',{width:1000,height:500,deviceScaleFactor:1,mobile:true});await call('Page.navigate',{url:'http://127.0.0.1:8765/?v=12'});await wait(800);
 // Recordings play as a player who already has a username (the app requires one).
 if(await evaluate("!/^[A-Za-z0-9][A-Za-z0-9 ._-]{1,15}$/.test((JSON.parse(localStorage.getItem('cue-lab-profile')||'{}').name)||'')||/^you$/i.test(JSON.parse(localStorage.getItem('cue-lab-profile')||'{}').name)")){await evaluate("localStorage.setItem('cue-lab-profile',JSON.stringify({name:'DMX Player',avatar:'p2'}))");await call('Page.navigate',{url:'http://127.0.0.1:8765/?v=12'});await wait(1200);}
 await closeMenu();}
// The app opens on the main menu; close it to reach the table.
export async function closeMenu(){if(await evaluate("document.getElementById('mainMenu').hidden"))return;if(await evaluate("!document.getElementById('mmResume').hidden"))await tap('#mmResume');else{await tap('#mmPractice');await tap('[data-mm-setup=\"rack\"]');}}
