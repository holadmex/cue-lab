extends Node
## Manual visual check (not CI): the home menu, Settings, the stage 2b screens and the COACH card in each language, saved as PNGs.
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
			for what in ["streaks", "store", "shop", "guide", "friends", "coach"]:   # stage 2b screens
				menu._open(what)
				await get_tree().create_timer(.6).timeout
				get_viewport().get_texture().get_image().save_png("%s/%s_%s.png" % [out, what, lang])
				menu._close()
				await get_tree().create_timer(.3).timeout
			# the AI COACH chat with a question typed in the language (stage 3)
			menu._open("coach")
			await get_tree().create_timer(.5).timeout
			var asks: Array = menu.find_children("*", "", true, false).filter(func(n): return n.has_method("ask") and n.has_method("_bubble"))
			if asks.size() > 0:
				asks[0].ask({"pt": "como faço efeito para trás?", "zh": "怎么打缩杆", "ar": "ما هي القواعد؟", "es": "¿cómo hago retroceso?"}.get(lang, "how do I backspin"))
			await get_tree().create_timer(.6).timeout
			get_viewport().get_texture().get_image().save_png("%s/chatask_%s.png" % [out, lang])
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
		if App.character == "": App.character = "alex"   # no first-run character picker over the table
		App.launch = {"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"}
		var g: Node = load("res://scenes/game/game.tscn").instantiate()
		add_child(g)
		await get_tree().create_timer(1.2).timeout
		get_viewport().get_texture().get_image().save_png("%s/faceoff_%s.png" % [out, lang])   # the face-off intro
		await get_tree().create_timer(1.3).timeout
		get_viewport().get_texture().get_image().save_png("%s/game_%s.png" % [out, lang])
		# the AI COACH card with a sample plan (stage 2b), the face-off intro skipped
		if g.faceoff_view != null and g.faceoff_view.has_method("finish"): g.faceoff_view.finish()
		await get_tree().create_timer(.8).timeout
		g.ai.on = true
		g.ai.busy = false
		g.ai.plan = {"kind": "safety", "id": 11, "aim": 0.0, "tol": .2, "top": 0.0, "side": 0.0, "power": 20.0, "opp": 0.1, "nn_tip": "Hides white"} if lang == "id" else {"kind": "pot", "id": 3, "pot": 3, "aim": 0.0, "tol": .2, "top": -0.6, "side": 0.3, "power": 60.0, "cut": 10.0,
			"route": [3, 5], "next_checked": true, "next": {"id": 5}, "nn_tip": "Good angle"}
		g.ai.show()
		await get_tree().process_frame   # before COACH plans the real table again
		await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("%s/coachcard_%s.png" % [out, lang])
		g.queue_free()
		await get_tree().create_timer(.3).timeout
	App.I18n.apply("en")
	get_tree().quit()
