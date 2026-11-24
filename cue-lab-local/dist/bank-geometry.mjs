// Equal-angle mirror construction for an OBJECT-ball bank at a cushion nose.
// This is a geometry lesson, not a promise about spin, speed or cushion loss.
export function mirrorBank(ball,pocket,rail,width,height,radius=0){
 const horizontal=rail==='top'||rail==='bottom',wall=rail==='top'?radius:rail==='bottom'?height-radius:rail==='left'?radius:width-radius;
 const reflected={x:horizontal?pocket.x:2*wall-pocket.x,y:horizontal?2*wall-pocket.y:pocket.y};
 const d=horizontal?reflected.y-ball.y:reflected.x-ball.x;if(Math.abs(d)<1e-9)return null;
 const t=(wall-(horizontal?ball.y:ball.x))/d;if(t<=0||t>=1)return null;
 const hit={x:ball.x+t*(reflected.x-ball.x),y:ball.y+t*(reflected.y-ball.y)};
 if(hit.x<0||hit.x>width||hit.y<0||hit.y>height)return null;
 const normalDistance=Math.abs((horizontal?ball.y:ball.x)-wall),along=Math.abs(horizontal?hit.x-ball.x:hit.y-ball.y);
 return {ball,pocket,reflected,hit,rail,angle:Math.atan2(along,normalDistance)*180/Math.PI,firstDistance:Math.hypot(hit.x-ball.x,hit.y-ball.y),secondDistance:Math.hypot(hit.x-pocket.x,hit.y-pocket.y)};
}
