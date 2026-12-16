extends Node
## Manual (not CI): plays real games and opens every menu screen with a language on, and writes every shown
## English text that has no translation yet, one per line, so each stage's word list comes from the real screens.
##   godot --headless --path . res://tests/i18n_harvest.tscn -- lang=pt out=FILE [games=eight,nine,uk,snooker shots=6]
var out := "user://i18n_missing.txt"
func _ready() -> void:
	var lang := "pt"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("lang="): lang = a.substr(5)
		if a.begins_with("out="): out = a.substr(4)
	get_tree().root.size = Vector2i(1920, 864)
	App.OFFLINE = true
	App.I18n.apply(lang)
	App.I18n._loaded.misses = {}
	tree_exiting.connect(_write)
	var menu: Node = load("res://scenes/menu/menu.tscn").instantiate()
	add_child(menu)
	await get_tree().create_timer(1.0).timeout
	for what in ["quick", "practice", "settings", "profile", "streaks", "store", "shop", "guide", "friends", "watch", "coach"]:
		menu._close()
		await get_tree().process_frame
		menu._open(what)
		await get_tree().create_timer(.6).timeout
	menu.queue_free()
	await get_tree().process_frame
	var play: Node = load("res://tests/coach_live_play.tscn").instantiate()
	add_child(play)   # plays coached shots on every board, then quits

func _write() -> void:
	var f := FileAccess.open(out, FileAccess.WRITE)
	var keys: Array = App.I18n._loaded.misses.keys()
	keys.sort()
	for k in keys:
		f.store_line(str(k).replace("\n", "\\n"))
	print("i18n_harvest: %d texts without a translation -> %s" % [keys.size(), out])
