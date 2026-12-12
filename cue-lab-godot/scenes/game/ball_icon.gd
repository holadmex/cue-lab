extends RefCounted
## Small flat ball faces for the HUD (TCP pad, player chips).
const TABLE3D := preload("res://scenes/table/table3d.gd")

## A pool/snooker ball face for the HUD (TCP pad, player chips).
static func draw_ball(ci: CanvasItem, c: Vector2, r: float, id: int, g: String, a := 1.0) -> void:
	var col: Color = Color("#f4f1e6") if id == 0 else TABLE3D.ball_colour(id, g)
	var ivory := Color(0.96, 0.95, 0.9, a)
	ci.draw_circle(c + Vector2(0, r * 0.08), r, Color(0, 0, 0, 0.35 * a))
	if id > 8 and (g == "eight" or g == "nine"):
		ci.draw_circle(c, r, ivory)
		var band := PackedVector2Array()
		for i in 25:
			var t := -0.6 + 1.2 * i / 24.0
			band.append(c + Vector2(cos(t), sin(t)) * r * 0.985)
		for i in 25:
			var t := PI - 0.6 + 1.2 * i / 24.0
			band.append(c + Vector2(cos(t), sin(t)) * r * 0.985)
		ci.draw_colored_polygon(band, Color(col, a))
	else:
		ci.draw_circle(c, r, Color(col, a))
	ci.draw_circle(c + Vector2(-r * 0.3, -r * 0.35), r * 0.28, Color(1, 1, 1, 0.22 * a))
	if id > 0 and (g == "eight" or g == "nine"):
		ci.draw_circle(c, r * 0.46, Color(1, 1, 1, a))
		var f := ThemeDB.fallback_font
		var fs := int(maxf(8, r * 0.62))
		var t := str(id)
		var ts := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		ci.draw_string(f, c + Vector2(-ts.x / 2, ts.y * 0.3), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.1, 0.1, 0.1, a))
	elif id == 8 and g == "uk":
		ci.draw_circle(c, r * 0.46, Color(1, 1, 1, a))

