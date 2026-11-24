import {computerShot,solveBank} from './planning.mjs';
self.onmessage=({data})=>{try{const progress=checked=>self.postMessage({progress:checked});const result=data.kind==='bank'?solveBank(data.state,data.ball,data.pocket,data.rail,progress):computerShot(data.state,data.match,{onProgress:progress});self.postMessage({result});}catch(e){self.postMessage({error:String(e.message||e)});}};
