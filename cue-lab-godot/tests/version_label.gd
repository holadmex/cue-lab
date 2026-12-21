extends Node
## The version shown in the menu and Settings follows the app's real version: 1.1.2 on Google Play
## showed "Cue Lab 1.1.1" because the label was typed separately from App.VERSION. Every build kind's
## label is now built from App.VERSION / App.IOS_VERSION, and those must match the store versions in
## export_presets.cfg, so a release that bumps only one of them fails here.
const Updates := preload("res://core/updates.gd")
var fails := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func _preset_option(preset_name: String, key: String) -> String:
	var cfg := ConfigFile.new()
	if cfg.load("res://export_presets.cfg") != OK:
		return ""
	for s in cfg.get_sections():
		if s.begins_with("preset.") and not s.ends_with(".options") and cfg.get_value(s, "name", "") == preset_name:
			return str(cfg.get_value(s + ".options", key, ""))
	return ""

func _texts(n: Node, out: Array) -> void:
	if n is Label and n.is_visible_in_tree():
		out.append(n.text)
	for c in n.get_children():
		_texts(c, out)

func _ready() -> void:
	var v := App.VERSION.trim_prefix("Cue Lab ")
	var play := _preset_option("Android prod", "version/name")
	check(play != "" and v == play, "App.VERSION (%s) is the Google Play version in Android prod (%s)" % [v, play])
	var ios := _preset_option("iOS prod", "application/short_version")
	check(ios != "" and Updates.compare(App.IOS_VERSION, ios) == 0,
		"App.IOS_VERSION (%s) is the App Store version in iOS prod (%s)" % [App.IOS_VERSION, ios])

	var want := {"store_prod": "Cue Lab " + v, "local_offline": "LOCAL · " + v, "local_dev": "LOCAL TEST · " + v,
		"ios_testflight": "TESTFLIGHT · " + v, "ios_prod": "Cue Lab " + App.IOS_VERSION,
		"ios": "Cue Lab " + App.IOS_VERSION, "dev": "DEV · " + v}
	for kind in want:
		check(App.label_for(kind) == want[kind], "%s build shows \"%s\" (got \"%s\")" % [kind, want[kind], App.label_for(kind)])
	# every export preset's own tags (plus the platform's "ios"/"android" tag) pick its label: a TestFlight
	# build also has "ios", so the order in App.label_from must still give it the TestFlight label
	var by_preset := {"Android prod": want["store_prod"], "Android test": want["local_dev"],
		"Android local": want["local_offline"], "iOS": want["ios_testflight"], "iOS prod": want["ios_prod"]}
	var cfg := ConfigFile.new()
	cfg.load("res://export_presets.cfg")
	var seen_presets := 0
	for s in cfg.get_sections():
		if not s.begins_with("preset.") or s.ends_with(".options"):
			continue
		var pname: String = cfg.get_value(s, "name", "")
		var tags := PackedStringArray([str(cfg.get_value(s, "platform", "")).to_lower()])
		tags.append_array(str(cfg.get_value(s, "custom_features", "")).split(",", false))
		var got := App.label_from(func(t): return t in tags)
		check(by_preset.get(pname, "?") == got, "preset %s %s shows \"%s\"" % [pname, tags, got])
		seen_presets += 1
	check(seen_presets == by_preset.size(), "every export preset checked (%d)" % seen_presets)
	# version_label hands OS.has_feature to label_from: it must answer through the Callable, or every
	# shipped build would fall through to the DEV label (second review F3)
	check(OS.has_feature.call("pc") == true and OS.has_feature.call("store_prod") == false,
		"OS.has_feature answers through a Callable (pc yes, store_prod no)")
	check(App.label_from(func(t): return OS.has_feature(t) or t == "store_prod") == want["store_prod"],
		"a build with store_prod set shows \"%s\"" % want["store_prod"])
	check(App.version_label() == App.label_for("dev"), "this build's label is the dev one here (%s)" % App.version_label())
	check(App.version_label().ends_with(Updates.ours()), "the label shows the number the update check uses (%s)" % Updates.ours())

	App.OFFLINE = true
	var menu: Control = load("res://scenes/menu/menu.tscn").instantiate()
	add_child(menu)
	await get_tree().create_timer(1.0).timeout
	var seen := []
	_texts(menu, seen)
	check(App.version_label() in seen, "the menu shows \"%s\"" % App.version_label())
	menu.queue_free()
	await get_tree().process_frame

	print("VERSION_LABEL " + ("PASS" if fails == 0 else "FAILED %d" % fails))
	get_tree().quit(0 if fails == 0 else 1)
