extends RefCounted
## Round portrait profile pictures, the same SVG people as the app (dist/avatars.mjs), rendered by Godot's
## SVG loader into textures (cached per id and size). Plus the computer opponents (dist/progression.mjs OPPONENTS).

const BG := ["#cfe8ff", "#ffe1c7", "#d9f2d0", "#f6d6f0", "#fff1b8", "#d7d9ff", "#c9f1ee", "#ffd6d6", "#e6dcc8", "#dfe7ee", "#f3e1ff", "#d2f0ff"]
const SKIN := ["#f2d0b1", "#e0ac7e", "#c68a5c", "#8d5a3b", "#5c3a24", "#f6dcc6"]
const HAIR := ["#2b1d16", "#5a3a22", "#c99a52", "#1b1b1b", "#8a4b2a", "#d8d4cc"]
const SHIRT := ["#2f6fde", "#e05a4f", "#2fae7a", "#7a52d6", "#f29a2e", "#2b3b52", "#d94a8c", "#1f8a9a"]
## [skin, hairStyle, hairColour, shirt, glasses, beard]
const PEOPLE := [[0, 0, 0, 0, 0, 0], [2, 1, 1, 1, 0, 0], [3, 2, 3, 2, 0, 1], [1, 3, 2, 3, 1, 0], [4, 4, 3, 4, 0, 0], [5, 5, 4, 5, 0, 0],
	[2, 0, 3, 6, 1, 1], [0, 1, 2, 7, 0, 0], [3, 3, 0, 0, 0, 0], [1, 2, 5, 1, 1, 1], [4, 5, 0, 2, 0, 0], [5, 4, 1, 3, 0, 0]]
const OPPONENTS := [
	{"name": "Alex", "avatar": "p4"}, {"name": "Marcus", "avatar": "p6"}, {"name": "Victor", "avatar": "p9"},
	{"name": "Arthur", "avatar": "p9"}, {"name": "David", "avatar": "p2"}, {"name": "Daniel", "avatar": "p2"},
	{"name": "Sam", "avatar": "p7"}, {"name": "Amara", "avatar": "p8"}, {"name": "Sofia", "avatar": "p1"},
	{"name": "Claire", "avatar": "p3"}, {"name": "George", "avatar": "p2"}, {"name": "Chloe", "avatar": "p1"},
	{"name": "Leo", "avatar": "p5"}]

static var _cache := {}

static func ids() -> Array:
	var out := []
	for i in PEOPLE.size():
		out.append("p%d" % i)
	return out

static func _hair(style: int, c: String) -> String:
	match style:
		0: return '<path d="M30 46c0-16 10-25 20-25s20 9 20 25c-4-6-10-10-20-10s-16 4-20 10z" fill="%s"/>' % c
		1: return '<path d="M27 50c0-20 11-30 23-30s23 10 23 30v22c-4-3-6-8-6-14V44c-5-5-11-7-17-7s-12 2-17 7v14c0 6-2 11-6 14z" fill="%s"/>' % c
		2: return '<path d="M31 44c-2-14 8-23 19-23s21 9 19 23c-3-5-6-7-6-7s-5 3-13 3-13-3-13-3-3 2-6 7z" fill="%s"/><circle cx="50" cy="17" r="7" fill="%s"/>' % [c, c]
		3:
			var g := '<g fill="%s">' % c
			for p in [[34, 34], [40, 27], [48, 24], [56, 25], [63, 30], [67, 38], [33, 42], [66, 45]]:
				g += '<circle cx="%d" cy="%d" r="7"/>' % p
			return g + "</g>"
		4: return '<path d="M29 41c1-12 10-19 21-19s20 7 21 19z" fill="%s"/><path d="M27 41h46c0 3-2 5-5 5H32c-3 0-5-2-5-5z" fill="%s" opacity=".85"/>' % [c, c]
	return '<path d="M32 40c2-11 9-16 18-16s16 5 18 16c-5-4-11-6-18-6s-13 2-18 6z" fill="%s"/>' % c

static func svg(id: String) -> String:
	var i := maxi(0, ids().find(id))
	var p: Array = PEOPLE[i]
	var skin: String = SKIN[p[0]]
	var h: String = HAIR[p[2]]
	var shirt: String = SHIRT[p[3]]
	var s := '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100"><defs><clipPath id="c"><circle cx="50" cy="50" r="50"/></clipPath></defs><g clip-path="url(#c)">'
	s += '<rect width="100" height="100" fill="%s"/>' % BG[i % BG.size()]
	s += '<path d="M14 104c2-20 17-30 36-30s34 10 36 30z" fill="%s"/><path d="M42 66h16v12c-3 3-13 3-16 0z" fill="%s"/>' % [shirt, skin]
	s += '<path d="M42 76c4 4 12 4 16 0l4 3c-6 6-18 6-24 0z" fill="#000000" fill-opacity="0.13"/>'
	s += '<ellipse cx="50" cy="48" rx="19" ry="22" fill="%s"/><ellipse cx="31.5" cy="50" rx="3.5" ry="5" fill="%s"/><ellipse cx="68.5" cy="50" rx="3.5" ry="5" fill="%s"/>' % [skin, skin, skin]
	s += _hair(p[1], h)
	s += '<circle cx="43" cy="50" r="2.2" fill="#2a1d18"/><circle cx="57" cy="50" r="2.2" fill="#2a1d18"/><path d="M44 60c3 3 9 3 12 0" stroke="#7a3b2e" stroke-width="2" fill="none" stroke-linecap="round"/>'
	if p[5]:
		s += '<path d="M33 54c2 14 9 18 17 18s15-4 17-18c-3 6-9 9-17 9s-14-3-17-9z" fill="%s" opacity=".9"/>' % h
	if p[4]:
		s += '<g fill="none" stroke="#1b1b1b" stroke-width="1.8"><circle cx="43" cy="50" r="5.5"/><circle cx="57" cy="50" r="5.5"/><path d="M48.5 50h3"/></g>'
	return s + "</g></svg>"

## A round avatar texture, px wide.
static func texture(id: String, px := 128) -> Texture2D:
	var key := "%s@%d" % [id, px]
	if _cache.has(key):
		return _cache[key]
	var img := Image.new()
	img.load_svg_from_string(svg(id), px / 100.0)
	var tex := ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex

## app pickCpuOpponent: any opponent not sharing the player's name.
## exclude_char: the player's own face-off character, so the handshake shows two different people.
## outfit ("pool" / "snooker"): only opponents whose face-off with exclude_char is recorded (user 2026-12-17: until
## the rest are recorded); none recorded: any opponent, as before.
static func pick_opponent(exclude_name: String, exclude_char := "", outfit := "") -> Dictionary:
	var fo := preload("res://core/faceoff.gd")
	var ex := exclude_name.strip_edges().to_lower()
	var pool := OPPONENTS.filter(func(o): return o.name.to_lower() != ex and (exclude_char == "" or fo.opponent_char(o.name, null) != exclude_char))
	if pool.is_empty():
		pool = OPPONENTS
	if outfit != "" and exclude_char != "":
		var rec := pool.filter(func(o): return fo.has_clip(exclude_char, fo.opponent_char(o.name, null), outfit))
		if not rec.is_empty():
			pool = rec
	return pool[randi() % pool.size()]
