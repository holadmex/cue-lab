extends Node3D
## 3D pool / snooker table built from the physics geometry (core/physics.gd), so the cushions,
## jaws and pocket holes seen on screen are exactly the ones the balls collide with.
## Table coordinates (x, y) in cm map to world (x, height, y); world units are centimetres.

const CLOTHS := {
	"baize": ["#398c42", "#327c38", "#25632d"],
	"ivory": ["#f1f7fb", "#e6f0f7", "#d2e3ef"],
	"blue": ["#277eaf", "#236e9c", "#195780"],
	"red": ["#9a2a32", "#87232b", "#6c1a21"],
}
## Frame wood / pocket plate / sights per game, from dist/app.mjs TABLE_THEMES.
const THEMES := {
	"eight": {"floor": ["#2b4250", "#3a3220"], "wood": ["#704224", "#4d2b17", "#3c2112"], "plate": ["#76808a", "#454c54", "#23282e"], "rim": "#1f2429", "liner": "rubber", "sights": "diamond", "sight": "#e2d6bd"},
	"nine": {"floor": ["#2e3346", "#2c2c3a"], "wood": ["#4e4742", "#34302d", "#242120"], "plate": ["#4e565f", "#2c3138", "#16191e"], "rim": "#191d22", "liner": "rubber", "sights": "diamond", "sight": "#c5cfd8"},
	"uk": {"floor": ["#4a3d22", "#3c2e14"], "wood": ["#8c582b", "#643b1b", "#4e2c13"], "plate": ["#e2c57e", "#b4914d", "#6d5223"], "rim": "#492915", "liner": "leather", "sights": "dot", "sight": "#caa65d"},
	"snooker": {"floor": ["#4a2424", "#3a2016"], "wood": ["#68281f", "#471912", "#34110c"], "plate": ["#ebd088", "#be9a4d", "#715523"], "rim": "#4f2b16", "liner": "net", "sights": "none", "sight": "#bc984c"},
}
## "Original Pro" frames (design sheet): pool frame follows the cloth, snooker is always mahogany.
const FRAMES := {
	"walnut": {"wood": ["#633c22", "#492a17", "#351d0f", "#462815", "#211108"], "accent": ["#3b3f44", "#262a2e", "#171a1d"], "rubber": ["#2b2e31", "#1a1c1e", "#0c0d0e"]},
	"slate": {"wood": ["#54595e", "#3c4045", "#2c3035", "#393d42", "#1c1f22"], "accent": ["#464b52", "#2d3137", "#1a1d21"], "rubber": ["#292c2f", "#181a1c", "#0b0c0d"]},
	"mahogany": {"wood": ["#72281e", "#561b13", "#3f120c", "#521911", "#280a06"], "accent": ["#3b3f44", "#262a2e", "#171a1d"], "rubber": ["#262422", "#151413", "#080807"]},
	"ebony": {"wood": ["#3d3530", "#28221e", "#1b1715", "#25201c", "#110e0c"], "accent": ["#3b3f44", "#262a2e", "#171a1d"], "rubber": ["#2b2e31", "#1a1c1e", "#0c0d0e"]},
}
const CLOTH_FRAME := {"baize": "walnut", "blue": "slate", "red": "mahogany", "ivory": "ebony"}
## Cushion bevel colours from the design, as multiples of its own cloth colour, applied to ours (so the
## cloth itself stays the app's green and other cloths get matching cushions).
const BEVEL := {
	"pool": {"felt": "#399043", "top_nose": "#419f4c", "top_seam": "#31843b", "face_top": "#1b5422", "face_cloth": "#123e18"},
	"snooker": {"felt": "#368c40", "top_nose": "#3e9b49", "top_seam": "#2e8038", "face_top": "#184f20", "face_cloth": "#103b16"},
}
const POOL_COLOURS := ["#f7f4e8", "#ffc800", "#1554e6", "#e81b23", "#6f24c8", "#ff6a08", "#098c44", "#961e26", "#16181f"]
const SNOOKER_COLOURS := ["#db1520", "#ffda0a", "#0b8f48", "#8e481c", "#145ee0", "#f774ae", "#16181f"]
const UK_RED := "#db1822"
const UK_YELLOW := "#ffd114"
const RACK_ORIENTATION := [0.0, 1.0, 0.0, 0.0]  # physics.mjs RACK_ORIENTATION

var game := "eight"
var cloth := "baize"
var balls := {}            # id -> MeshInstance3D
var cushion_w := 4.4       # cushion rubber width beyond the nose line (cm)
var frame_w := 8.6         # nose line to outer frame edge (cm)
var _ball_mesh: SphereMesh
var _ball_shader := preload("res://shaders/ball.gdshader")
var _numbers := preload("res://assets/ball_numbers.png")
var _shadow_mat: ShaderMaterial
var _shadow_mesh: QuadMesh
var room_mat: ShaderMaterial
var shadows := {}           # id -> MeshInstance3D
var _ball_materials := {}    # id -> opaque ShaderMaterial (kept while the potting one is in use)
var _pot_materials := {}     # id -> potting ShaderMaterial
var _ball_pot_shader: Shader = preload("res://shaders/ball_pot.gdshader")

static func ball_colour(id: int, g: String) -> Color:
	if g == "uk":
		return Color(POOL_COLOURS[0] if id == 0 else POOL_COLOURS[8] if id == 8 else UK_RED if id < 8 else UK_YELLOW)
	if g == "snooker":
		return Color(POOL_COLOURS[0] if id == 0 else SNOOKER_COLOURS[0 if id <= 15 else id - 15])
	return Color(POOL_COLOURS[id - 8 if id > 8 else id])

func build(g: String, cloth_name := "baize") -> void:
	game = g
	cloth = cloth_name
	for c in get_children():
		c.queue_free()
	balls.clear()
	shadows.clear()
	_ball_materials.clear()
	_pot_materials.clear()
	Phys.set_table_profile(g)
	var W: float = Phys.W
	var H: float = Phys.H
	var R: float = Phys.R
	var theme: Dictionary = THEMES.get(g, THEMES.eight)
	var pal: Array = CLOTHS.get(cloth, CLOTHS.baize)
	# Same frame as the 2D board: the wood reaches 34 canvas px beyond the cloth (S = 965.2 / W px per cm).
	frame_w = 34.0 * W / 965.2
	# Cushion (face + top) takes 53 % of that, as in the design; never less than the physics jaw depth.
	cushion_w = maxf(Phys.pocket_shape.cornerDepth, 0.53 * frame_w)
	var snooker := g == "snooker"
	var frame: Dictionary = FRAMES.mahogany if snooker else FRAMES[CLOTH_FRAME.get(cloth, "walnut")]
	if snooker:
		# the previous local app's snooker table (user 2026-12-11): its wood, with the new pockets
		frame = frame.merged({"wood": ["#68281f", "#471912", "#34110c", "#431811", "#1e0805"]}, true)
	var holes := _hole_polys()

	# Cloth bed: one sheet under everything, with the pocket holes cut out.
	var bed := _rect(-cushion_w, -cushion_w, W + cushion_w, H + cushion_w)
	var felt := _cloth_material(pal, false, W, H)
	var all_holes := _holes()
	var hpos := PackedVector2Array()
	var hrad := PackedFloat32Array()
	for h0 in all_holes:
		hpos.append(h0.c)
		hrad.append(h0.r)
	felt.set_shader_parameter("hole_pos", hpos)
	felt.set_shader_parameter("hole_r", hrad)
	felt.set_shader_parameter("nholes", all_holes.size())
	felt.set_shader_parameter("px_per_cm", 965.2 / W)
	for p in _cut(bed, holes):
		_prism(p, -0.6, 0.0, felt, W, H)

	# Cushions: rubber nose at the physics nose line, jaw facings into each pocket.
	var rail := _cloth_material(pal, true, W, H)
	var segs := []
	for i in range(0, Phys.cushions.size(), 4):
		segs.append(Vector4(Phys.cushions[i], Phys.cushions[i + 1], Phys.cushions[i + 2], Phys.cushions[i + 3]))
	rail.set_shader_parameter("segs", segs)
	rail.set_shader_parameter("nseg", segs.size())
	rail.set_shader_parameter("px_per_cm", 965.2 / W)
	rail.set_shader_parameter("cush_px", cushion_w * 965.2 / W)
	rail.set_shader_parameter("face_px", cushion_w * 965.2 / W * 10.0 / 38.0)
	var bev: Dictionary = BEVEL.snooker if snooker else BEVEL.pool
	var felt0 := Color(bev.felt)
	var ours := Color(pal[0])
	for key in ["top_nose", "top_seam", "face_top", "face_cloth"]:
		var c := Color(bev[key])
		rail.set_shader_parameter(key, Vector3(minf(1, c.r / felt0.r * ours.r), minf(1, c.g / felt0.g * ours.g), minf(1, c.b / felt0.b * ours.b)))
	for poly in _cushion_polys():
		for p in _cut(poly, holes):
			_prism(p, 0.0, 1.45 * R, rail, W, H)

	# Wooden frame: four bands of a rounded rectangle, pockets cut through.
	var wood := ShaderMaterial.new()
	wood.shader = preload("res://shaders/rail.gdshader")
	var S0 := 965.2 / W
	var corner_r := (24.0 / 34.0 if snooker else 0.68) * frame_w
	wood.set_shader_parameter("size_px", Vector2(W, H) * S0)
	wood.set_shader_parameter("frame_px", frame_w * S0)
	wood.set_shader_parameter("corner_px", corner_r * S0)
	for i in 5:
		wood.set_shader_parameter("w%d" % i, _rgb(frame.wood[i]))
	var outer := _rounded_rect(-frame_w, -frame_w, W + frame_w, H + frame_w, corner_r)
	_build_room(W, H, corner_r)
	var cw := cushion_w
	var bands := [
		_rect(-frame_w - 1, -frame_w - 1, W + frame_w + 1, -cw),
		_rect(-frame_w - 1, H + cw, W + frame_w + 1, H + frame_w + 1),
		_rect(-frame_w - 1, -cw, -cw, H + cw),
		_rect(W + cw, -cw, W + frame_w + 1, H + cw),
	]
	for band in bands:
		for piece in Geometry2D.intersect_polygons(outer, band):
			for p in _cut(piece, holes):
				_prism(p, -0.6, 1.75 * R, wood, W, H)

	# Frame hardware (graphite mitred corners on pool, cream leather hoods on snooker), then the pockets:
	# drop well under each hole and the matte-black rubber guide round its back.
	var S := 965.2 / W
	var F := frame_w * S
	var cs := cushion_w * S
	var k := F / (58.0 if snooker else 62.0)   # design px -> canvas px
	var top_h := 1.75 * R
	var trim_st := SurfaceTool.new()
	trim_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var trim_has := false
	var pockets_i := 0
	for h in all_holes:
		var pk: Vector2 = Phys.pockets[pockets_i]
		pockets_i += 1
		var middle: bool = absf(pk.x - W / 2) < 0.01
		var flip := Vector2(-1.0 if pk.x > W / 2 + 0.01 else 1.0, -1.0 if pk.y > H / 2 else 1.0)
		var to_world := func(v: Vector2) -> Vector2: return pk + v / S * flip
		var keep_out := _rect(-1e4, -cs, 1e4, 1e4) if middle else _rect(-cs, -cs, 1e4, 1e4)
		var hole_px: Vector2 = (h.c - pk) * flip * S
		var hr_px: float = h.r * S
		var hw: Dictionary = _hardware(middle, snooker, F, cs, k, corner_r * S, hole_px, hr_px)
		if not hw.is_empty():
			var pm := ShaderMaterial.new()
			pm.shader = preload("res://shaders/plate.gdshader")
			for key in hw.params:
				pm.set_shader_parameter(key, hw.params[key])
			pm.set_shader_parameter("origin", pk)
			pm.set_shader_parameter("flip", flip)
			pm.set_shader_parameter("S", S)
			pm.set_shader_parameter("hole", hole_px)
			pm.set_shader_parameter("hr", hr_px)
			pm.set_shader_parameter("knurl_strength", 0.085)
			pm.set_shader_parameter("sheen_strength", 0.16 if snooker else 0.22)
			for piece in Geometry2D.clip_polygons(hw.shape, keep_out):
				if Geometry2D.is_polygon_clockwise(piece) != Geometry2D.is_polygon_clockwise(hw.shape):
					continue
				var wpoly := PackedVector2Array()
				for v in piece:
					wpoly.append(to_world.call(v))
				for q in Geometry2D.intersect_polygons(wpoly, outer):
					for q2 in _cut(q, holes):
						_prism(q2, top_h, top_h + 0.2, pm, W, H)
			for ln in hw.lines:
				var col_ln: Color = ln.colour
				var pts: PackedVector2Array = ln.points
				for i in pts.size() - 1:
					var a: Vector2 = pts[i]
					var b: Vector2 = pts[i + 1]
					var d_ab := b - a
					if d_ab.length() < 1e-4:
						continue
					var nrm: Vector2 = d_ab.normalized().orthogonal() * float(ln.width) * 0.5
					var quad := PackedVector2Array([a + nrm, b + nrm, b - nrm, a - nrm])
					for piece in Geometry2D.clip_polygons(quad, keep_out):
						var wq := PackedVector2Array()
						for v in piece:
							wq.append(to_world.call(v))
						for q in Geometry2D.intersect_polygons(wq, outer):
							for q2 in _cut(q, holes):
								_append_prism(trim_st, q2, top_h + 0.21, top_h + 0.23, col_ln)
								trim_has = true
		var base := {"origin": pk, "flip": flip, "S": S, "hole": hole_px, "hr": hr_px, "middle": middle, "k": k,
			"rub0": _rgb(frame.rubber[0]), "rub1": _rgb(frame.rubber[1]), "rub2": _rgb(frame.rubber[2])}
		_build_pocket_bucket(h.c, h.r, _pocket_material(base, 0))
		_build_pocket_hood(h.c, h.r, top_h, middle, flip, _pocket_material(base, 1))
	if trim_has:
		var trim_mat := StandardMaterial3D.new()
		trim_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		trim_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		trim_mat.vertex_color_use_as_albedo = true
		trim_mat.render_priority = 1
		var trim_mi := MeshInstance3D.new()
		trim_mi.mesh = trim_st.commit()
		trim_mi.material_override = trim_mat
		add_child(trim_mi)

	_markings(theme, R, W, H)

	_ball_mesh = SphereMesh.new()
	_ball_mesh.radius = R
	_ball_mesh.height = 2 * R
	_ball_mesh.radial_segments = 40
	_ball_mesh.rings = 20
	_shadow_mat = ShaderMaterial.new()
	_shadow_mat.shader = preload("res://shaders/ball_shadow.gdshader")
	_shadow_mesh = QuadMesh.new()
	_shadow_mesh.size = Vector2(3.2 * R, 3.2 * R)
	_shadow_mesh.orientation = PlaneMesh.FACE_Y

## Pocket holes in table coordinates: centre + radius (same placement as the 2D paintTable).
func _holes() -> Array:
	var W: float = Phys.W
	var H: float = Phys.H
	var out := []
	var ch: Dictionary = Phys.corner_hole()
	var sh: Dictionary = Phys.side_hole()
	for p in Phys.pockets:
		var middle: bool = absf(p.x - W / 2) < 0.01
		var sx := -1.0 if p.x > W / 2 + 0.01 else 1.0
		var sy := -1.0 if p.y > H / 2 else 1.0
		var off := Vector2(0, -Phys.pocket_shape.sideDepth * 0.9) if middle else Vector2(-ch.offset, -ch.offset)
		out.append({"c": p + Vector2(off.x * sx, off.y * sy), "r": sh.draw if middle else ch.draw})
	return out

func _hole_polys() -> Array:
	var a := []
	for h in _holes():
		a.append(_circle(h.c, h.r, 32))
	return a

## Each straight cushion closed by its two jaw facings (taken from the physics jaw outlines).
func _cushion_polys() -> Array:
	var W: float = Phys.W
	var H: float = Phys.H
	var cw := cushion_w
	var jaws := {}
	for j in Phys.jaw_outlines:
		jaws[j.pocket] = j.points
	var polys := []
	# Corner outlines are along (tip..back) + reversed down; side outlines are left + reversed right.
	var n: int = Phys.jaw_outlines[0].points.size() / 2
	var corner := func(pk: int, horizontal: bool) -> Array:
		var pts: Array = jaws[pk]
		if horizontal:
			return pts.slice(0, n)
		var d := pts.slice(n)
		d.reverse()
		return d
	var side := func(pk: int, left: bool) -> Array:
		var pts: Array = jaws[pk]
		if left:
			return pts.slice(0, n)
		var r := pts.slice(n)
		r.reverse()
		return r
	# top: pockets 0 (0,0), 1 (W/2,0), 2 (W,0); bottom: 3, 4, 5
	for row in [[0, 1, 2, 0.0, -1.0], [3, 4, 5, H, 1.0]]:
		var y: float = row[3]
		var out: float = row[4]
		polys.append(_close_cushion(corner.call(row[0], true), side.call(row[1], true), Vector2(0, out), y + out * cw))
		polys.append(_close_cushion(side.call(row[1], false), corner.call(row[2], true), Vector2(0, out), y + out * cw))
	for col in [[0, 3, 0.0, -1.0], [2, 5, W, 1.0]]:
		var x: float = col[2]
		var out2: float = col[3]
		polys.append(_close_cushion(corner.call(col[0], false), corner.call(col[1], false), Vector2(out2, 0), x + out2 * cw))
	return polys

func _close_cushion(a: Array, b: Array, n: Vector2, edge: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var ra := a.duplicate()
	ra.reverse()
	for p in ra:
		pts.append(p)
	for p in b:
		pts.append(p)
	var last: Vector2 = b[b.size() - 1]
	var first: Vector2 = a[a.size() - 1]
	if n.y != 0:
		pts.append(Vector2(last.x, edge))
		pts.append(Vector2(first.x, edge))
	else:
		pts.append(Vector2(edge, last.y))
		pts.append(Vector2(edge, first.y))
	if Geometry2D.is_polygon_clockwise(pts):
		pts.reverse()
	return pts

func _cut(poly: PackedVector2Array, holes: Array) -> Array:
	var parts := [poly]
	for h in holes:
		var next := []
		for p in parts:
			var out := Geometry2D.clip_polygons(p, h)
			if out.any(func(q): return Geometry2D.is_polygon_clockwise(q)):
				# The hole lies wholly inside this piece: clip_polygons returns it as a separate (clockwise)
				# outline, which would be extruded as a solid plug over the pocket. Split the piece through
				# the hole's centre so each half has the hole on its edge, then cut both halves.
				var cy := 0.0
				for v in h:
					cy += v.y
				cy /= h.size()
				var big := 1e4
				for half in [_rect(-big, -big, big, cy), _rect(-big, cy, big, big)]:
					for piece in Geometry2D.intersect_polygons(p, half):
						next.append_array(Geometry2D.clip_polygons(piece, h))
			else:
				next.append_array(out)
		parts = next
	var keep := []
	for p in parts:
		if p.size() >= 3 and absf(_area(p)) > 0.01 and not Geometry2D.is_polygon_clockwise(p):
			keep.append(p)
	return keep

func _area(p: PackedVector2Array) -> float:
	var a := 0.0
	for i in p.size():
		var q := p[(i + 1) % p.size()]
		a += p[i].x * q.y - q.x * p[i].y
	return a * 0.5

## Extrudes a 2D table-space polygon from y0 to y1 (heights in cm) as a closed prism.
func _prism(poly: PackedVector2Array, y0: float, y1: float, mat: Material, W: float, H: float) -> void:
	var idx := Geometry2D.triangulate_polygon(poly)
	if idx.is_empty():
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ccw := _area(poly) > 0
	for i in range(0, idx.size(), 3):
		var tri := [idx[i], idx[i + 1], idx[i + 2]]
		if not ccw:
			tri.reverse()
		for k in tri:
			var p: Vector2 = poly[k]
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(p.x / W, p.y / H))
			st.add_vertex(Vector3(p.x, y1, p.y))
	for i in poly.size():
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[(i + 1) % poly.size()]
		var d := (b - a)
		if d.length() < 1e-4:
			continue
		var nrm := Vector3(d.y, 0, -d.x).normalized() * (1.0 if ccw else -1.0)
		var quad := [Vector3(a.x, y1, a.y), Vector3(b.x, y1, b.y), Vector3(b.x, y0, b.y), Vector3(a.x, y0, a.y)]
		var order := [0, 2, 1, 0, 3, 2] if ccw else [0, 1, 2, 0, 2, 3]
		for k in order:
			st.set_normal(nrm)
			st.set_uv(Vector2(quad[k].x / W, quad[k].z / H))
			st.add_vertex(quad[k])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	add_child(mi)

## Appends a vertex-coloured prism into a shared SurfaceTool (merges all pocket trim lines into 1 draw call).
func _append_prism(st: SurfaceTool, poly: PackedVector2Array, y0: float, y1: float, col: Color) -> void:
	var idx := Geometry2D.triangulate_polygon(poly)
	if idx.is_empty():
		return
	var ccw := _area(poly) > 0
	for i in range(0, idx.size(), 3):
		var tri := [idx[i], idx[i + 1], idx[i + 2]]
		if not ccw:
			tri.reverse()
		for k in tri:
			var p: Vector2 = poly[k]
			st.set_color(col)
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(p.x, y1, p.y))

## 3D tapered cylindrical pocket bucket with concave floor chute below each hole (matching UK pocket profile).
func _build_pocket_bucket(c: Vector2, r: float, mat: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const SEGS := 32
	var r_top := r + 0.08
	var r_bot := r * 0.78
	var y_top := 0.02
	var y_bot := -6.2
	for i in SEGS:
		var a0 := TAU * i / SEGS
		var a1 := TAU * (i + 1) / SEGS
		var c0 := cos(a0); var s0 := sin(a0)
		var c1 := cos(a1); var s1 := sin(a1)
		var t0 := Vector3(c.x + c0 * r_top, y_top, c.y + s0 * r_top)
		var t1 := Vector3(c.x + c1 * r_top, y_top, c.y + s1 * r_top)
		var b0 := Vector3(c.x + c0 * r_bot, y_bot, c.y + s0 * r_bot)
		var b1 := Vector3(c.x + c1 * r_bot, y_bot, c.y + s1 * r_bot)
		var n0 := Vector3(-c0, 0.08, -s0).normalized()
		var n1 := Vector3(-c1, 0.08, -s1).normalized()
		st.set_normal(n0); st.add_vertex(t0)
		st.set_normal(n1); st.add_vertex(t1)
		st.set_normal(n1); st.add_vertex(b1)
		st.set_normal(n0); st.add_vertex(t0)
		st.set_normal(n1); st.add_vertex(b1)
		st.set_normal(n0); st.add_vertex(b0)
		# Concave bottom floor disc
		var ctr := Vector3(c.x, y_bot - 0.18, c.y)
		st.set_normal(Vector3.UP); st.add_vertex(ctr)
		st.set_normal(Vector3.UP); st.add_vertex(b0)
		st.set_normal(Vector3.UP); st.add_vertex(b1)
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

## 3D curved molded rubber pocket hood arching around the rail side of the hole with rounded end caps.
func _build_pocket_hood(c: Vector2, r: float, top_h: float, middle: bool, flip: Vector2, mat: Material) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var a_from := (PI * 0.96) if middle else (PI * 0.65)
	var a_to := (PI * 2.04) if middle else (PI * 1.85)
	var gw := 0.25 * r
	var r_mid := r + gw * 0.48
	var tube_r := gw * 0.56
	var h_scale := 0.72 / maxf(tube_r, 0.1)
	var y_base := top_h - 0.08
	const ARC_SEGS := 28
	const PROF_SEGS := 10
	var pt_at := func(ang_local: float, phi: float) -> Array:
		var dir_l := Vector2(cos(ang_local), sin(ang_local))
		var dir_w := Vector2(dir_l.x * flip.x, dir_l.y * flip.y)
		var radial := r_mid + cos(phi) * tube_r
		var py := y_base + sin(phi) * tube_r * h_scale
		var pos := Vector3(c.x + dir_w.x * radial, py, c.y + dir_w.y * radial)
		var nrm := Vector3(dir_w.x * cos(phi), sin(phi), dir_w.y * cos(phi)).normalized()
		return [pos, nrm]
	for i in ARC_SEGS:
		var a0 := lerpf(a_from, a_to, float(i) / ARC_SEGS)
		var a1 := lerpf(a_from, a_to, float(i + 1) / ARC_SEGS)
		for j in PROF_SEGS:
			var p0 := lerpf(0.0, PI, float(j) / PROF_SEGS)
			var p1 := lerpf(0.0, PI, float(j + 1) / PROF_SEGS)
			var v00: Array = pt_at.call(a0, p0)
			var v10: Array = pt_at.call(a1, p0)
			var v11: Array = pt_at.call(a1, p1)
			var v01: Array = pt_at.call(a0, p1)
			st.set_normal(v00[1]); st.add_vertex(v00[0])
			st.set_normal(v10[1]); st.add_vertex(v10[0])
			st.set_normal(v11[1]); st.add_vertex(v11[0])
			st.set_normal(v00[1]); st.add_vertex(v00[0])
			st.set_normal(v11[1]); st.add_vertex(v11[0])
			st.set_normal(v01[1]); st.add_vertex(v01[0])
	# Rounded end caps
	for cap in [[a_from, -1.0], [a_to, 1.0]]:
		var ac: float = cap[0]
		var sgn: float = cap[1]
		var dc := Vector2(cos(ac) * flip.x, sin(ac) * flip.y)
		var ctr := Vector3(c.x + dc.x * r_mid, y_base, c.y + dc.y * r_mid)
		var cap_n := Vector3(-sin(ac) * flip.x * sgn, 0.25, cos(ac) * flip.y * sgn).normalized()
		for j in PROF_SEGS:
			var p0 := lerpf(0.0, PI, float(j) / PROF_SEGS)
			var p1 := lerpf(0.0, PI, float(j + 1) / PROF_SEGS)
			var v0: Array = pt_at.call(ac, p0)
			var v1: Array = pt_at.call(ac, p1)
			st.set_normal(cap_n); st.add_vertex(ctr)
			st.set_normal(cap_n); st.add_vertex(v0[0])
			st.set_normal(cap_n); st.add_vertex(v1[0])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

func _rect(x0: float, y0: float, x1: float, y1: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)])

func _rounded_rect(x0: float, y0: float, x1: float, y1: float, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var corners := [[x1 - r, y0 + r, -PI / 2], [x1 - r, y1 - r, 0.0], [x0 + r, y1 - r, PI / 2], [x0 + r, y0 + r, PI]]
	for c in corners:
		for i in 7:
			var a: float = c[2] + i * (PI / 2) / 6
			pts.append(Vector2(c[0] + cos(a) * r, c[1] + sin(a) * r))
	return pts

func _circle(c: Vector2, r: float, n: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var a := TAU * i / n
		pts.append(c + Vector2(cos(a), sin(a)) * r)
	return pts

## Cloth markings and rail sights, as in paintTable: head string / baulk line, spots, D, diamonds.
func _markings(theme: Dictionary, R: float, W: float, H: float) -> void:
	var ink := StandardMaterial3D.new()
	ink.albedo_color = Color(0.18, 0.28, 0.36, 0.48) if cloth == "ivory" else Color(0.86, 0.93, 0.89, 0.4)
	ink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var lx := 73.7 if game == "snooker" else W / 4
	_flat(_rect(lx - 0.12, 0, lx + 0.12, H), ink)
	if game == "snooker":
		var arc := PackedVector2Array()
		for i in 41:
			var a := PI / 2 + PI * i / 40
			arc.append(Vector2(lx, H / 2) + Vector2(cos(a), sin(a)) * 29.32)
		for i in range(40, -1, -1):
			var a2 := PI / 2 + PI * i / 40
			arc.append(Vector2(lx, H / 2) + Vector2(cos(a2), sin(a2)) * 29.08)
		_flat(arc, ink)
		for p in Rules.snooker_spots().values():
			_flat(_circle(Vector2(p.x, p.y), 0.35, 12), ink)
	else:
		_flat(_circle(Vector2(W / 4, H / 2), 0.5, 14), ink)
		_flat(_circle(Vector2(W * 0.68, H / 2), 0.5, 14), ink)
	if theme.sights == "none":
		return
	var sight := StandardMaterial3D.new()
	sight.albedo_color = Color(theme.sight)
	sight.metallic = 0.4
	sight.roughness = 0.25
	var top := 1.75 * R + 0.02
	var mid := -(cushion_w + frame_w) / 2
	for n in range(1, 8):
		if n == 4:
			continue
		for y in [mid, H - mid]:
			_sight(Vector2(n * W / 8, y), theme.sights == "dot", false, top, sight)
	for n in range(1, 4):
		for x in [mid, W - mid]:
			_sight(Vector2(x, n * H / 4), theme.sights == "dot", true, top, sight)

func _sight(c: Vector2, dot: bool, vert: bool, h: float, mat: Material) -> void:
	var poly: PackedVector2Array
	if dot:
		poly = _circle(c, 0.55, 14)
	else:
		var rx := 0.5 if vert else 0.95
		var ry := 0.95 if vert else 0.5
		poly = PackedVector2Array([c + Vector2(0, -ry), c + Vector2(rx, 0), c + Vector2(0, ry), c + Vector2(-rx, 0)])
	_prism(poly, h - 0.02, h + 0.05, mat, 1, 1)

func _flat(poly: PackedVector2Array, mat: Material) -> void:
	_prism(poly, 0.0, 0.015, mat, 1, 1)

func _pocket_material(base: Dictionary, layer: int) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/pocket.gdshader")
	for k in base:
		m.set_shader_parameter(k, base[k])
	m.set_shader_parameter("layer", layer)
	m.render_priority = 2 + layer   # well, then the rubber guide over the frame hardware
	return m

static func _rgb(hex: String) -> Vector3:
	var c := Color(hex)
	return Vector3(c.r, c.g, c.b)

## app.mjs shade(): scale each sRGB channel, rounded, capped at 255.
static func _shade(hex: String, f: float) -> String:
	var c := Color(hex)
	return Color(minf(255, roundf(c.r8 * f)) / 255.0, minf(255, roundf(c.g8 * f)) / 255.0, minf(255, roundf(c.b8 * f)) / 255.0).to_html(false)

## Design-sheet frame hardware for one pocket, in canvas px of the pocket's mirrored frame (x/y toward the
## table; wood between -F and -cs). Returns {shape, params (plate.gdshader), lines [{points, width, colour}]}.
func _hardware(middle: bool, snooker: bool, F: float, cs: float, k: float, outer_r: float, hole_px := Vector2.ZERO, hr_px := 0.0) -> Dictionary:
	if not snooker:
		# Brushed metallic satin casting plates for corner pockets and curved side-pocket saddles
		var chrome := [Vector3(0.84, 0.86, 0.88), Vector3(0.62, 0.65, 0.68), Vector3(0.36, 0.39, 0.42)]
		var dark := Color(0, 0, 0, 0.55)
		if middle:
			var m_s := hr_px + 11.0 * k
			var hx := hole_px.x
			var hy := hole_px.y
			var spts := PackedVector2Array()
			for i in 17:
				var ang_s := lerpf(PI, TAU, float(i) / 16.0)
				spts.append(Vector2(hx, hy) + Vector2(cos(ang_s), sin(ang_s)) * m_s)
			spts.append(Vector2(hx + m_s, 0.0))
			spts.append(Vector2(hx - m_s, 0.0))
			if Geometry2D.is_polygon_clockwise(spts):
				spts.reverse()
			var outline := spts.duplicate()
			outline.append(spts[0])
			return {"shape": spts, "params": {"g0": Vector2(hx - m_s, -F), "g1": Vector2(hx + m_s, hy + m_s), "stops": Vector4(0, 0.5, 1, 1), "c0": chrome[0], "c1": chrome[1], "c2": chrome[2], "c3": chrome[2], "n": 3},
				"lines": [{"points": outline, "width": 1.6 * k, "colour": dark}]}
		var span := 104.0 * k
		var cut := 20.0 * k
		var shape := PackedVector2Array([Vector2(-F, -F), Vector2(span, -F), Vector2(span - cut, -cs), Vector2(-cs, -cs), Vector2(-cs, span - cut), Vector2(-F, span)])
		return {"shape": shape, "params": {"g0": Vector2(-F, -F), "g1": Vector2(span * 0.65, span * 0.65), "stops": Vector4(0, 0.48, 1, 1), "c0": chrome[0], "c1": chrome[1], "c2": chrome[2], "c3": chrome[2], "n": 3},
			"lines": [{"points": PackedVector2Array([Vector2(span, -F), Vector2(span - cut, -cs)]), "width": 2.0 * k, "colour": dark},
				{"points": PackedVector2Array([Vector2(-F, span), Vector2(-cs, span - cut)]), "width": 2.0 * k, "colour": dark}]}
	return _brass_plate(middle, F, cs, hole_px, hr_px)

## The previous local app's snooker pocket castings (app.mjs paintTable, liner 'net'): a brass plate hugging
## each hole, clipped to the wooden rail; the cream leather hoods they replace were too long (user 2026-12-11).
## Canvas px around the pocket, mirrored so the table is at +x / +y.
func _brass_plate(middle: bool, F: float, cs: float, hole: Vector2, hr: float) -> Dictionary:
	var S := 965.2 / Phys.W
	var plate: Array = THEMES.snooker.plate.map(func(c): return _rgb(c))
	var m := hr + 2.1 * S
	var hx := hole.x
	var hy := hole.y
	var pts := PackedVector2Array()
	var arc := func(c: Vector2, r: float, a0: float, a1: float):
		for i in 13:
			var a := lerpf(a0, a1, i / 12.0)
			pts.append(c + Vector2(cos(a), sin(a)) * r)
	if middle:
		arc.call(Vector2(hx, hy), m, PI, TAU)
		pts.append(Vector2(hx + m, 0))
		pts.append(Vector2(hx - m, 0))
	else:
		var L := hx - m
		var rad := m
		var r1 := rad * 0.3
		pts.append(Vector2(hx + m, 0))
		arc.call(Vector2(hx + m - r1, L + r1), r1, 0.0, -PI / 2)
		arc.call(Vector2(L + rad, L + rad), rad, -PI / 2, -PI)
		arc.call(Vector2(L + r1, hy + m - r1), r1, PI, PI / 2)
		pts.append(Vector2(0, hy + m))
		pts.append(Vector2(0, 0))
	if Geometry2D.is_polygon_clockwise(pts):
		pts.reverse()   # same winding as the other hardware shapes (_prism and the clip expect it)
	var ring := pts.duplicate()
	ring.append(pts[0])
	return {"shape": pts, "params": {"g0": Vector2(hx - m, hy - m), "g1": Vector2(hx + m, hy + m), "stops": Vector4(0, 0.48, 1, 1), "c0": plate[0], "c1": plate[1], "c2": plate[2], "c3": plate[2], "n": 3},
		"lines": [{"points": ring, "width": 1.0, "colour": Color(1, 1, 1, 0.18)}]}

## Quadratic Bezier from a (excluded) through control c to b (included), like ctx.quadraticCurveTo.
static func _quad(a: Vector2, c: Vector2, b: Vector2, n := 10) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(1, n + 1):
		var t := float(i) / n
		pts.append(a.lerp(c, t).lerp(c.lerp(b, t), t))
	return pts

## Cloth bed / cushion tops: unlit, painted like the app's paintTable (shaders/cloth.gdshader).
func _cloth_material(pal: Array, is_cushion: bool, W: float, H: float) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/cloth.gdshader")
	for i in 3:
		var c := Color(pal[i])
		m.set_shader_parameter("c%d" % i, Vector3(c.r, c.g, c.b))
	var S := 965.2 / W
	m.set_shader_parameter("size_px", Vector2(W * S, H * S))
	m.set_shader_parameter("cushion", is_cushion)
	return m

func _wood_texture(cols: Array) -> ImageTexture:
	var w := 512
	var img := Image.create(w, 64, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var base := Color(cols[1])
	var dark := Color(cols[2])
	var light := Color(cols[0])
	var phase := []
	for i in 6:
		phase.append(rng.randf() * TAU)
	for y in 64:
		for x in w:
			var g := sin(x * 0.045 + sin(y * 0.21 + phase[y % 6]) * 2.4) * 0.5 + 0.5
			var c := dark.lerp(base, g).lerp(light, pow(maxf(0, sin(x * 0.011 + y * 0.03)), 8) * 0.5)
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

## Adds or moves a ball. State dict uses the physics keys: id, x, y, active, q ([w, x, y, z]), and optional z drop depth.
func set_ball(state: Dictionary) -> void:
	var id: int = int(state.id)
	var mi: MeshInstance3D = balls.get(id)
	if mi == null:
		mi = MeshInstance3D.new()
		mi.mesh = _ball_mesh
		var m := ShaderMaterial.new()
		m.shader = _ball_shader
		m.set_shader_parameter("numbers", _numbers)
		m.set_shader_parameter("base_colour", ball_colour(id, game))
		var kind := 0
		if id == 0:
			kind = 2
		elif game == "snooker" or (game == "uk" and id != 8):
			kind = 3
		elif id > 8:
			kind = 1
		m.set_shader_parameter("kind", kind)
		m.set_shader_parameter("number", id if kind <= 1 else 0)
		mi.material_override = m
		add_child(mi)
		balls[id] = mi
		var sh := MeshInstance3D.new()
		sh.mesh = _shadow_mesh
		sh.material_override = _shadow_mat
		sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(sh)
		shadows[id] = sh
	var R: float = Phys.R
	var active: bool = state.get("active", true) != false
	var pot = state.get("pot")   # {x, y, scale, sink} while dropping into a pocket (game.gd _animate)
	var sh2: MeshInstance3D = shadows[id]
	sh2.visible = active
	sh2.position = Vector3(state.x, 0.03, state.y)
	mi.visible = active or pot != null
	var q = state.get("q")
	var bas := physics_basis(q if q is Array and q.size() == 4 else RACK_ORIENTATION)
	if pot != null:
		var pm: ShaderMaterial = _pot_materials.get(id)
		if pm == null:
			pm = mi.material_override.duplicate()
			pm.shader = _ball_pot_shader
			pm.render_priority = 10
			_pot_materials[id] = pm
			_ball_materials[id] = mi.material_override
		mi.material_override = pm
		pm.set_shader_parameter("sink", pot.sink)
		mi.position = Vector3(pot.x, R, pot.y)
		mi.basis = bas.scaled(Vector3.ONE * float(pot.scale))
		return
	if _ball_materials.has(id):
		mi.material_override = _ball_materials[id]
	mi.position = Vector3(state.x, R, state.y)
	mi.basis = bas

## Physics quaternion [w, x, y, z] (frame: x right, y down-screen, z into cloth) -> Godot basis.
## Godot axes: X = phys x, Y = -phys z, Z = phys y.
static func physics_basis(q: Array) -> Basis:
	var w: float = q[0]
	var x: float = q[1]
	var y: float = q[2]
	var z: float = q[3]
	var m00 := 1 - 2 * (y * y + z * z)
	var m01 := 2 * (x * y - w * z)
	var m02 := 2 * (x * z + w * y)
	var m10 := 2 * (x * y + w * z)
	var m11 := 1 - 2 * (x * x + z * z)
	var m12 := 2 * (y * z - w * x)
	var m20 := 2 * (x * z - w * y)
	var m21 := 2 * (y * z + w * x)
	var m22 := 1 - 2 * (x * x + y * y)
	# B = P M P^T with P = [[1,0,0],[0,0,-1],[0,1,0]] (rows), columns of Basis are images of X, Y, Z.
	var bx := Vector3(m00, -m20, m10)
	var by := Vector3(-m02, m22, -m12)
	var bz := Vector3(m01, -m21, m11)
	return Basis(bx, by, bz)


## The room under the table (shaders/room.gdshader): lamp-lit floor fading to dark corners and a soft drop
## shadow round the frame, so the flat top-down table reads as standing in a room.
func _build_room(W: float, H: float, corner_r: float) -> void:
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/room.gdshader")
	m.set_shader_parameter("table_size", Vector2(W, H))
	m.set_shader_parameter("frame_w", frame_w)
	m.set_shader_parameter("corner_r", corner_r)
	# each game's floor gets its own colour to suit its wood (lit pool, warm lamp tint); corners stay the HUD colour
	var fl: Array = THEMES.get(game, THEMES.eight).floor
	var lit := Color(fl[0]); var tint := Color(fl[1])
	m.set_shader_parameter("floor_lit", Vector3(lit.r, lit.g, lit.b))
	m.set_shader_parameter("lamp_tint", Vector3(tint.r, tint.g, tint.b))
	var plane := PlaneMesh.new()
	plane.size = Vector2(W * 4, H * 6)
	var mi := MeshInstance3D.new()
	mi.mesh = plane
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(W / 2, -11.0, H / 2)
	add_child(mi)
	room_mat = m

## HUD panel edges in screen UV (power column width, header height), opposite rail width, and power side.
func set_hud_edge(edge: Vector2, right_side := false, other_edge := 0.0) -> void:
	if room_mat != null:
		room_mat.set_shader_parameter("hud_edge", edge)
		room_mat.set_shader_parameter("hud_edge_other", other_edge)
		room_mat.set_shader_parameter("hud_side", 1.0 if right_side else -1.0)
