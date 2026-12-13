extends Node
var game := "eight"
func _ready() -> void:
	var l = preload("res://scenes/game/lessons.gd").new(self)
	var bad := 0
	var total := 0
	for g in ["eight","snooker"]:
		game=g; Phys.set_table_profile(g)
		var ids := {"target":1,"second":21 if g=="snooker" else 2,"spare":3}
		for row in l.LT.PAIR_TWO[g]:
			var seen := []
			while seen.size() < 4:
				var lay: Dictionary = l._table([row],ids)
				var key := str(lay.cue)
				if key in seen: continue
				seen.append(key)
				var b: Dictionary=lay.objects[0]
				var n: Dictionary=lay.objects[1]
				if Vector2(lay.cue.x-b.x,lay.cue.y-b.y).dot(Vector2(n.x-b.x,n.y-b.y))>=0: bad+=1
				var angle: float=l._ghost_ang(lay,ids)
				for sh in lay.pair_shapes:
					var r: Dictionary=Phys.simulate(lay.merged({"game":g,"angle":angle+sh[3],"power":sh[0],"top":sh[1],"side":sh[2],"record":false}))
					var c=l._next_cut(r.end[0],r.end[2],[1 if n.y<Phys.H/2 else 4],r.end)
					var ok: bool=l._pots_ok(r,ids) and l.cue_rail_count(r)==2 and c!=null and c.c<=30 and Vector2(r.end[2].x-n.x,r.end[2].y-n.y).length()<.1
					if not ok:
						bad+=1; print("FAIL ",g," ",sh," rails ",l.cue_rail_count(r)," cut ",c)
					total+=1
				await get_tree().process_frame
	print("two-cushion routes ",total," failures ",bad)
	get_tree().quit(1 if bad else 0)
