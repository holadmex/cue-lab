import {computerShot,solveBank} from './planning.mjs';
import {bankWindow} from './bank-window.mjs';
import {simulate} from './physics.mjs';
self.onmessage=({data})=>{try{const progress=checked=>self.postMessage({progress:checked});const result=data.kind==='sim'?{...simulate(data.state),key:data.key}:data.kind==='bankWindow'?bankWindow(data.state,data.shot,data.id):data.kind==='bank'?solveBank(data.state,data.ball,data.pocket,data.rail,progress):computerShot(data.state,data.match,{onProgress:progress});self.postMessage({result,seq:data.seq});}catch(e){self.postMessage({error:String(e.message||e),seq:data.seq});}};
