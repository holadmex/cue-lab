import {W,H} from './physics.mjs';
export const pocketNames=['Top left','Top middle','Top right','Bottom left','Bottom middle','Bottom right'];
export function bankOutcome(result,ball,pocket,rail='any'){
 const pot=result?.events.find(e=>e.type==='pot'&&e.ball===ball);
 const hit=result?.events.find(e=>e.type==='rail'&&!e.jaw&&e.ball===ball);
 const matchesRail=hit&&(rail==='any'||(rail==='top'?hit.y<8:rail==='bottom'?hit.y>H-8:rail==='left'?hit.x<8:hit.x>W-8));
 const correctPocket=pot?.pocket===pocket,banked=!!pot&&!!matchesRail&&hit.t<pot.t;
 const scratch=!!result?.events.some(e=>e.type==='scratch');
 return {success:correctPocket&&banked&&!scratch,correctPocket,banked,scratch,pot,
 message:scratch?'Cue ball foul':pot&&!correctPocket?`Wrong pocket: ${pocketNames[pot.pocket]}`:correctPocket&&!banked?(hit?'Wrong bank rail':'Direct pot (no bank)'):correctPocket&&banked?'Bank reaches target':'Not on target — find bank shot'};
}
