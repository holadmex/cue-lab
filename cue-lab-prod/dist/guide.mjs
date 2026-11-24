// Paths are sampled from the same shot simulation used for playback.
export function liveObjectPath(result,id){
 if(!result?.frames?.length)return [];
 const contact=result.events.find(e=>e.type==='contact'&&e.balls.includes(0)&&e.balls.includes(id));if(!contact)return [];
 const rails=result.events.filter(e=>e.type==='rail'&&e.ball===id&&e.t>contact.t);
 const collision=result.events.find(e=>e.type==='contact'&&e.t>contact.t+.02&&e.balls.includes(id));
 const pot=result.events.find(e=>e.type==='pot'&&e.ball===id);
 const end=Math.min(rails[1]?.t??Infinity,collision?.t??Infinity,pot?.t??Infinity);
 const points=[];for(const f of result.frames){if(f.t<contact.t-.02||f.t>end+.018)continue;const b=f.balls.find(b=>b.id===id);if(!b)continue;if(!points.length||Math.hypot(b.x-points.at(-1)[0],b.y-points.at(-1)[1])>.35)points.push([b.x,b.y]);}
 return points;
}
