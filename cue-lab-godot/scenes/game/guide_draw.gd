extends MeshInstance3D
## Draws the aim guide on the cloth: flat ribbons and discs a hair above the felt, unshaded,
## same colours and widths as the 2D app (widths there are canvas px at S = 965.2 / W px per cm).
var _im := ImmediateMesh.new()
var _mat := StandardMaterial3D.new()
var px := 0.23   # cm per canvas px, set by begin()
const Y := 0.05

func _ready() -> void:
	mesh = _im
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.vertex_color_use_as_albedo = true
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.no_depth_test = false
	material_override = _mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func begin(W: float) -> void:
	px = W / 965.2
	_im.clear_surfaces()
	_im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	_open = true

var _open := false

func finish() -> void:
	if _open:
		# An empty surface is an error: add one degenerate triangle.
		_im.surface_set_color(Color(0, 0, 0, 0))
		for i in 3:
			_im.surface_add_vertex(Vector3.ZERO)
		_im.surface_end()
		_open = false

func _v(p, y := Y) -> Vector3:
	return Vector3(p[0], y, p[1])

func _tri(a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	_im.surface_set_color(col)
	_im.surface_add_vertex(a)
	_im.surface_set_color(col)
	_im.surface_add_vertex(b)
	_im.surface_set_color(col)
	_im.surface_add_vertex(c)

## Polyline of [x, y] points, width in canvas px; round joins and caps. Outlined lines get a dark
## rgba(0,0,0,.68) ribbon 2 px wider underneath first (design sheet: crisp dark-outlined guide).
func line(points: Array, col: Color, width_px: float, dashed := false, y := Y, outlined := false) -> void:
	if outlined:
		_line(points, Color(0, 0, 0, 0.68 * col.a), width_px + 2.0, dashed, y - 0.002)
	_line(points, col, width_px, dashed, y)

func _line(points: Array, col: Color, width_px: float, dashed: bool, y: float) -> void:
	var w := width_px * px / 2
	for i in range(points.size() - 1):
		var a := Vector2(points[i][0], points[i][1])
		var b := Vector2(points[i + 1][0], points[i + 1][1])
		var d := b - a
		var l := d.length()
		if l < 1e-6:
			continue
		var u := d / l
		if dashed:
			var on := 3.0 * px
			var off := 4.0 * px
			var s := 0.0
			while s < l:
				var e := minf(l, s + on)
				_seg(a + u * s, a + u * e, w, col, y)
				s = e + off
		else:
			_seg(a, b, w, col, y)
		if i > 0:
			disc([a.x, a.y], w, col, 10, y)
	if points.size() >= 2 and not dashed:
		disc(points[0], w, col, 10, y)
		disc(points[-1], w, col, 10, y)

func _seg(a: Vector2, b: Vector2, w: float, col: Color, y: float) -> void:
	var n := (b - a).normalized().orthogonal() * w
	var p0 := Vector3(a.x + n.x, y, a.y + n.y)
	var p1 := Vector3(a.x - n.x, y, a.y - n.y)
	var p2 := Vector3(b.x - n.x, y, b.y - n.y)
	var p3 := Vector3(b.x + n.x, y, b.y + n.y)
	_tri(p0, p1, p2, col)
	_tri(p0, p2, p3, col)

func disc(c, r: float, col: Color, n := 20, y := Y) -> void:
	var o := _v(c, y)
	for i in n:
		var a0 := TAU * i / n
		var a1 := TAU * (i + 1) / n
		_tri(o, o + Vector3(cos(a0) * r, 0, sin(a0) * r), o + Vector3(cos(a1) * r, 0, sin(a1) * r), col)

func ring(c, r: float, width: float, col: Color, n := 32, y := Y) -> void:
	var o := _v(c, y)
	for i in n:
		var a0 := TAU * i / n
		var a1 := TAU * (i + 1) / n
		var d0 := Vector3(cos(a0), 0, sin(a0))
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var i0 := o + d0 * (r - width / 2)
		var o0 := o + d0 * (r + width / 2)
		var i1 := o + d1 * (r - width / 2)
		var o1 := o + d1 * (r + width / 2)
		_tri(i0, o0, o1, col)
		_tri(i0, o1, i1, col)
