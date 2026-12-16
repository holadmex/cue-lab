extends Node
## Cue Shop in the 1.0.9 layout: header (Back, title, All cues / My cues), one card per cue, preview panel.
## Checks structure headless; with a display it also saves shop-<tab>.png. -- out=DIR
var fails := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: fails += 1

func _texts(n: Node, acc: Array) -> Array:
	if n is Label or n is Button: acc.append(str(n.text))
	for ch in n.get_children(): _texts(ch, acc)
	return acc

func _ready() -> void:
	var out := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="): out = a.substr(4)
	# A fresh profile (no username): the menu's first-time name picker opens 0.4 s in and closes whatever page is
	# up. Shown as a fresh player would see it, then out of the way, so the shop checks run on the real page.
	var had_name: String = App.profile_name
	App.profile_name = ""   # always as a fresh player (CI runners have no saved profile either)
	var menu = load("res://scenes/menu/menu.tscn").instantiate()
	add_child(menu)
	await get_tree().create_timer(0.7).timeout   # past the name picker's 0.4 s
	check(menu._popup != null or App.OFFLINE, "fresh profile: the name picker comes up first")
	menu._close()
	App.profile_name = had_name
	menu._open("shop")
	await get_tree().create_timer(0.6).timeout
	var t := _texts(menu._popup.root, [])
	check(menu._popup != null, "shop opens")
	for want in ["‹ Back", "Cue Shop", "All cues", "Oak", "Carbon", "Diamond", "⌂ Home"]:
		check(t.has(want), "shows '%s'" % want)
	check(t.any(func(s): return s.begins_with("My cues")), "My cues tab")
	check(t.any(func(s): return s.begins_with("Aim 1 of 3")), "preview shows the selected cue's aim")
	check(t.has("Short object-ball guide") and t.has("Long object-ball guide"), "guide reach on cards")
	if out != "": get_viewport().get_texture().get_image().save_png(out + "/shop-all.png")
	# switch preview to Diamond by tapping its card, then the My cues tab
	menu._shop_preview = "diamond"
	menu._close(); menu._cue_shop()
	await get_tree().create_timer(0.4).timeout
	t = _texts(menu._popup.root, [])
	check(t.any(func(s): return s.begins_with("Aim 3 of 3")), "preview follows the selected card")
	if out != "": get_viewport().get_texture().get_image().save_png(out + "/shop-diamond.png")
	menu._shop_tab = "mine"
	menu._close(); menu._cue_shop()
	await get_tree().create_timer(0.4).timeout
	t = _texts(menu._popup.root, [])
	check(t.any(func(s): return s.begins_with("My cues")), "My cues heading")
	# store state: cues not owned (no save written), Diamond previewed with Buy, ad and Pro offers
	var was: bool = App.unlock_all
	App.unlock_all = false
	menu._shop_tab = "all"
	menu._shop_preview = "diamond"
	menu._close(); menu._cue_shop()
	await get_tree().create_timer(0.4).timeout
	var room: float = get_viewport().get_visible_rect().size.x - 88.0
	var need: float = menu._popup.box.get_combined_minimum_size().x
	check(need <= room, "page fits the screen width with every offer showing (%d <= %d)" % [need, room])
	var tall: float = menu._popup.box.get_combined_minimum_size().y
	check(tall <= 864.0 - 48.0, "page fits a 1920x864 screen in height with every offer showing (%d <= 816)" % tall)
	t = _texts(menu._popup.root, [])
	if not Shop.owns_cue("diamond"):
		check(not t.has("Owned") or t.count("Owned") < 2, "locked cues are not shown as owned")
	if out != "": get_viewport().get_texture().get_image().save_png(out + "/shop-locked.png")
	menu._shop_tab = "mine"
	menu._close(); menu._cue_shop()
	await get_tree().process_frame
	check(menu._shop_preview == App.launch.get("cue", "oak") or menu._cue_usable(menu._shop_preview), "My cues never previews a hidden cue")
	App.unlock_all = was
	menu._close()
	check(menu._popup == null, "Back/Home closes the shop")
	print("shop_layout: %d failure(s)" % fails)
	get_tree().quit(1 if fails > 0 else 0)
