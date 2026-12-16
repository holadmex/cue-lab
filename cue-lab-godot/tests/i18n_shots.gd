extends Node
## Manual visual check (not CI): the home menu and Settings in each language, saved as PNGs.
##   godot --path . --resolution 1920x864 res://tests/i18n_shots.tscn -- langs=zh,ar,pt out=DIR
func _ready() -> void:
	App.OFFLINE = true
	var langs := ["zh", "ar", "pt"]
	var out := "user://i18n_shots"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("langs="): langs = Array(a.substr(6).split(","))
		if a.begins_with("out="): out = a.substr(4)
	DirAccess.make_dir_recursive_absolute(out)
	for lang in langs:
		App.I18n.apply(lang)
		var menu: Node = load("res://scenes/menu/menu.tscn").instantiate()
		add_child(menu)
		await get_tree().create_timer(1.5).timeout
		if menu.has_method("_close"): menu._close()
		await get_tree().create_timer(.3).timeout
		get_viewport().get_texture().get_image().save_png("%s/menu_%s.png" % [out, lang])
		if menu.has_method("_open"):
			menu._open("settings")
			await get_tree().create_timer(.6).timeout
			get_viewport().get_texture().get_image().save_png("%s/settings_%s.png" % [out, lang])
			menu._close()
			await get_tree().create_timer(.3).timeout
		# a new player's first screen
		var host := Control.new()
		host.set_anchors_preset(Control.PRESET_FULL_RECT)
		menu.add_child(host)
		preload("res://scenes/ui/profile.gd").open(host, func(): pass, func(_e): pass, false, true)
		await get_tree().create_timer(.6).timeout
		get_viewport().get_texture().get_image().save_png("%s/profile_%s.png" % [out, lang])
		menu.queue_free()
		await get_tree().create_timer(.3).timeout
		App.launch = {"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"}
		var g: Node = load("res://scenes/game/game.tscn").instantiate()
		add_child(g)
		await get_tree().create_timer(2.5).timeout
		get_viewport().get_texture().get_image().save_png("%s/game_%s.png" % [out, lang])
		g.queue_free()
		await get_tree().create_timer(.3).timeout
	App.I18n.apply("en")
	get_tree().quit()
