extends Node
## Where the memory goes: images, 3D views (SubViewports) and videos on the menu and in a game, biggest first
## (width x height x 4 bytes, mipmaps not counted).   godot --path . res://tests/mem_report.tscn
func _ready() -> void:
	App.OFFLINE = true
	await get_tree().process_frame
	await get_tree().process_frame
	print("BASE heap=%.1f MB" % (Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0))
	print("BASE tex_mem=%.1f MB video_mem=%.1f MB" % [_tex(), Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0])
	var menu: Node = load("res://scenes/menu/menu.tscn").instantiate()
	add_child(menu)
	await get_tree().create_timer(2.0).timeout
	_report("MENU", menu)
	if OS.get_cmdline_user_args().has("split"):
		await _split(menu)
	menu.queue_free()
	await get_tree().process_frame
	App.launch = {"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"}
	var g: Node = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(3.0).timeout
	_report("GAME", g)
	for r in ["res://assets/art/menu.jpg", "res://assets/art/logo.png", "res://scenes/menu/menu.gd", "res://scenes/menu/prop3d.gd", "res://core/avatars.gd"]:
		print("  still loaded in game: %s %s" % [r.get_file(), ResourceLoader.has_cached(r)])
	if OS.get_cmdline_user_args().has("split"):
		g.process_mode = Node.PROCESS_MODE_DISABLED
		await _split(g)
	get_tree().quit()

func _report(where: String, root: Node) -> void:
	var seen := {}
	var rows := []
	_walk(root, rows, seen)
	rows.sort_custom(func(a, b): return a[0] > b[0])
	var total := 0.0
	for r in rows: total += r[0]
	print("%s heap=%.1f MB objects=%d resources=%d" % [where, Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)])
	print("%s items=%d est=%.1f MB video_mem=%.1f MB tex_mem=%.1f MB" % [where, rows.size(), total, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0])
	for r in rows.slice(0, 22):
		print("  %6.1f MB  %s" % [r[0], r[1]])

func _add(tex, what: String, rows: Array, seen: Dictionary) -> void:
	if tex == null or not (tex is Texture2D):
		return
	var id: int = tex.get_rid().get_id()
	if seen.has(id):
		return
	seen[id] = true
	var sz: Vector2 = tex.get_size()
	rows.append([sz.x * sz.y * 4.0 / 1048576.0, "%dx%d %s %s" % [sz.x, sz.y, what, tex.resource_path.get_file() if tex.resource_path != "" else tex.get_class()]])

func _walk(n: Node, rows: Array, seen: Dictionary) -> void:
	if n is SubViewport:
		var vp := n as SubViewport
		var mul := 2.0 + (1.0 if vp.msaa_3d != Viewport.MSAA_DISABLED else 0.0)   # colour + depth (+ MSAA)
		rows.append([vp.size.x * vp.size.y * 4.0 * mul / 1048576.0, "%dx%d SubViewport %s (under %s)" % [vp.size.x, vp.size.y, vp.name, vp.get_parent().name]])
	if n is TextureRect: _add(n.texture, "TextureRect " + n.name, rows, seen)
	if n is Sprite2D or n is Sprite3D: _add(n.texture, n.get_class() + " " + n.name, rows, seen)
	if n is VideoStreamPlayer:
		var t = n.get_video_texture()
		rows.append([(t.get_size().x * t.get_size().y * 4.0 / 1048576.0) if t != null else 0.0, "VideoStreamPlayer " + n.name + " " + str(n.stream.resource_path.get_file() if n.stream else "")])
	if n is MeshInstance3D:
		var m = n.get_active_material(0)
		if m is BaseMaterial3D: _add(m.albedo_texture, "Mesh " + n.name + " albedo", rows, seen)
	if n is Control:
		for prop in ["theme_override_styles/panel"]:
			var sb = n.get(prop)
			if sb is StyleBoxTexture: _add(sb.texture, "StyleBox " + n.name, rows, seen)
	if n is Button: _add(n.icon, "Button icon " + n.name, rows, seen)
	for c in n.get_children(): _walk(c, rows, seen)

func _tex() -> float:
	return Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0

## Frees the scene's nodes one by one (deepest big branches first) and prints how much texture memory each one held.
func _split(root: Node) -> void:
	var kids: Array = []
	for c in root.get_children(): kids.append(c)
	for c in kids:
		var before := _tex()
		var hb := Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0
		var label := "%s (%s, %d nodes)" % [c.name, c.get_class(), _count(c)]
		c.free()
		for i in 3: await get_tree().process_frame
		print("  freed %-50s tex -%.1f MB  heap -%.1f MB" % [label, before - _tex(), hb - Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0])
	print("  left after all children: tex %.1f MB heap %.1f MB" % [_tex(), Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0])

func _count(n: Node) -> int:
	var k := 1
	for c in n.get_children(): k += _count(c)
	return k
