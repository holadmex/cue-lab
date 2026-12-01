(() => {
 const jobs = new Map(); let next = 0;
 window.cueLabPlannerResult = (id, data) => jobs.get(id)?.onmessage?.({data});
 window.CueLabPlanner = class {
  constructor(){this.id=++next;this.closed=false;jobs.set(this.id,this);}
  postMessage(data){if(!this.closed)window.webkit.messageHandlers.planner.postMessage({id:this.id,data});}
  terminate(){this.closed=true;jobs.delete(this.id);window.webkit.messageHandlers.planner.postMessage({id:this.id,terminate:true});}
 };
})();
