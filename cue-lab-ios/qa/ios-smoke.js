(async () => {
 const pause = ms => new Promise(resolve => setTimeout(resolve, ms));
 const report = (name, extra={}) => window.webkit.messageHandlers.preview.postMessage({name,...extra});
 const assert = (ok, message) => {if (!ok) throw Error(message);};
 try {
  for(let n=0;n<300 && typeof window.cueLabHidden!=='function';n++) await pause(100);
  assert(typeof window.cueLabHidden==='function','Game module failed to start');
  await pause(1500);
  assert(innerWidth>innerHeight,'Expected landscape');
  report('home',{width:innerWidth,height:innerHeight,userAgent:navigator.userAgent});
  await pause(1500);
  document.getElementById('mmPractice').click();
  document.querySelector('[data-mm-setup="rack"]').click();
  await pause(2000);
  assert(document.getElementById('mainMenu').hidden,'Practice did not open');
  const canvas=document.getElementById('table');assert(canvas.width>0 && canvas.height>0,'Canvas is empty');
  report('practice',{canvasWidth:canvas.width,canvasHeight:canvas.height});
  await pause(1200);
  document.getElementById('spinButton').click();await pause(300);
  assert(!document.getElementById('spinPanel').hidden,'Spin panel did not open');
  const top=document.getElementById('top');top.value='1.4';top.dispatchEvent(new Event('input'));
  await pause(1800);report('spin',{readout:document.getElementById('topOut').textContent});
  await pause(1200);document.getElementById('closeSpin').click();document.getElementById('bank').click();
  await pause(1500);report('bank');await pause(1200);
  const {createMatch}=await import(location.origin+'/match.mjs');const match=createMatch('easy','eight','cpu');match.breaking=false;match.ballInHand=false;
  const planned=await new Promise((resolve,reject)=>{
   const w=new Worker(window.cueLabPlannerURL);const timer=setTimeout(()=>{w.terminate();reject(Error('Planner timed out'));},45000);
   w.onerror=()=>{clearTimeout(timer);w.terminate();reject(Error('iOS planner worker failed'));};
   w.onmessage=({data})=>{if(data.progress)return;clearTimeout(timer);w.terminate();data.error?reject(Error(data.error)):resolve(data.result);};
   w.postMessage({kind:'cpu',state:{game:'eight',cue:{id:0,x:55,y:56,active:true},objects:[{id:1,x:112,y:56,active:true}],top:0,side:0,angle:0,power:40},match});
  });
  assert(planned && Number.isFinite(planned.angle),'Planner returned no usable shot');
  report('complete',{plannerAngle:planned.angle,checks:['landscape','module loading','practice canvas','spin controls','bank toggle','background shot planner']});
 }catch(e){report('failed',{error:String(e.message||e),stack:String(e.stack||'')});}
})();
