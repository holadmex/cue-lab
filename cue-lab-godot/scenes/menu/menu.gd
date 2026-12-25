extends Control
## Home menu, mockup option B "Depth 3D": the menu photo with lamp light rays, five thick leaning slab
## tiles with live 3D objects popping out of them, the "Win 5 in a row" banner, Today's cue card, and the
## right-hand glass column. Layout is in the 1920 x 864 design space (stretch mode canvas_items / expand).

const Prop := preload("res://scenes/menu/prop3d.gd")
const TILES := [
	["quick", "Quick Play", "8-ball · 9-ball · Snooker", "eight", true],
	["friends", "Friends Hangout", "See friends online", "nine_five", false],
	["tournament", "Tournament", "Play for the cup", "trophy", false],
	["practice", "Practice", "Free play · Lessons", "three", false],
	["store", "Store", "Pro · No ads", "bag", false],
]

var _popup = null
var _props: Array = []
var _online_tiles: Dictionary = {}   # id -> {tile, prop, frost}
var _online_rail: Dictionary = {}    # id -> Button
var _offline_pill: PanelContainer = null
var _practice_lessons_card: PanelContainer = null
var _practice_lessons_btn: Button = null
var _practice_lessons_sub: Label = null

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	# app showMenu: a one-session pass or the 24-hour Carbon reward has ended: back to Oak
	if not App.owns(App.launch.get("cue", "oak")):
		App.set_cue("oak")
	var bg := TextureRect.new()
	# load, not preload: the game keeps this script loaded (hud uses MENU.Icon), and a preload would pin the 5.5 MB picture there.
	bg.texture = load("res://assets/art/menu.jpg")
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	var rays := Rays.new()
	rays.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(rays)
	var shade := Shade.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	_logo()
	_top_right()
	var tiles := TILES.filter(func(t): return t[0] != "store" or Shop.iap_enabled)   # iPhone v1.0 (ads-only) / TestFlight: no Store tile yet
	var vp_w := get_viewport_rect().size.x
	var rail_x := (vp_w - 140.0) if vp_w < 1760.0 else (vp_w - 200.0)
	var usable_w := maxf(820.0, rail_x - 84.0)
	var gap := 14.0
	var tile_w := minf(312.0, (usable_w - gap * maxf(0.0, tiles.size() - 1)) / maxf(1.0, float(tiles.size())))
	var step := tile_w + gap
	var row_w := tile_w * tiles.size() + gap * maxf(0.0, tiles.size() - 1)
	var x := maxf(36.0, (rail_x - row_w) * 0.5)
	for i in tiles.size():
		var t: Array = tiles[i]
		var tile := Tile.new()
		tile.title = t[1]
		tile.sub = t[2]
		tile.gold = t[4]
		tile.position = Vector2(x, 196)
		tile.size = Vector2(tile_w, 146)
		tile.pressed.connect(_open.bind(t[0]))
		add_child(tile)
		var prop := Prop.new()
		var is_eight: bool = t[3] == "eight"
		var is_bag: bool = t[3] == "bag"
		var pw := minf(178.0 if is_eight else 212.0, tile_w * (0.58 if is_eight else 0.70))
		var ph := 136.0 if is_eight else 156.0
		prop.setup(t[3], Vector2(pw, ph))
		var lift := 82.0 if is_eight else (88.0 if is_bag else 94.0)
		prop.position = Vector2(x + tile_w * 0.5 - pw * 0.5, 196.0 - lift)
		add_child(prop)
		_props.append(prop)
		tile.prop = prop
		tile.prop_base_y = prop.position.y
		if t[0] in ["quick", "friends", "tournament", "store"]:
			var frost := Panel.new()
			var fsb := StyleBoxFlat.new()
			fsb.bg_color = Color(0.05, 0.11, 0.09, 0.72)
			fsb.set_corner_radius_all(26)
			fsb.border_color = Color(1, 1, 1, 0.16)
			fsb.set_border_width_all(2)
			frost.add_theme_stylebox_override("panel", fsb)
			frost.set_anchors_preset(Control.PRESET_FULL_RECT)
			frost.mouse_filter = Control.MOUSE_FILTER_STOP   # blocks clicks while frosted offline
			var olbl := UI.label("OFFLINE", 22, Color(0.92, 0.94, 0.92, 0.85))
			olbl.set_anchors_preset(Control.PRESET_FULL_RECT)
			olbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			olbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			frost.add_child(olbl)
			frost.visible = false
			tile.add_child(frost)
			_online_tiles[t[0]] = {"tile": tile, "prop": prop, "frost": frost}
		if t[0] == "store" and Shop.launch_offer_active() and not Shop.has_all_pro():
			# app mmStore has-offer: the Pro launch price, only in a player's first week
			var d := Shop.launch_days_left()
			var badge := UI.shell(UI.label("LAST DAY" if d <= 1 else "50% OFF", 20, Color("#2a1c06")), UI.GOLD, 14, 12, 3)
			badge.position = Vector2(x + tile_w - 116.0, 186)
			add_child(badge)
		x += step
	_banner()
	if Shop.iap_enabled:   # iPhone v1.0 (ads-only) / TestFlight: nothing to buy yet
		_todays_cue()
	_rail()
	var v := UI.label(App.version_label(), 20, Color(1, 1, 1, 0.55), false, HORIZONTAL_ALIGNMENT_LEFT)
	v.position = Vector2(28, 822)
	add_child(v)
	_offline_pill = UI.shell(UI.label("Offline mode · Practice is available", 22, Color("#f4e8c4")), Color(0.07, 0.16, 0.13, 0.92), 20, 18, 6)
	_offline_pill.position = Vector2(54, 134)
	_offline_pill.visible = false
	add_child(_offline_pill)
	if not Net.online_changed.is_connected(_apply_online_state):
		Net.online_changed.connect(_apply_online_state)
	_apply_online_state(Net.is_online())
	Net.probe_online.call_deferred(true)
	Sfx.silenced = false
	# back from a tournament round's result card: straight to the bracket (app openTournament after finishMatch)
	if App.open_on_menu != "":
		var what := App.open_on_menu
		App.open_on_menu = ""
		_open.call_deferred(what)
	# No username at the start (user 2026-12-17: only friends need one, so a first-time player goes straight to the
	# menu: Quick Play, tournaments, Practice and lessons play as "You"). Friends Hangout asks for it (_friends).
	preload("res://core/faceoff.gd").prefetch_for(App.character)   # iPhone: download this player's face-off clips
	if _reopen_settings:
		_reopen_settings = false
		_settings.call_deferred()
		return   # straight back to Settings: no update or rating card over it
	_check_update()   # the rating card shows on the result card after a win (scenes/game/game.gd _rating_after_win)

## A newer version in the store (core/updates.gd): checked on launch and re-checked on resume/menu return every 30 min.
static var _update_checked_at := -1e9
static var _update_shown := false   # an update card this launch: no rating card straight after it (second review R2-14)
var _update_pending := false
var _update_required := false   # "Update needed" is up: Back does not close it
var _update_snooze_version := ""
const UPDATE_COOLDOWN := 1800.0
const Updates := preload("res://core/updates.gd")

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		if is_inside_tree():
			_check_update()

func _check_update() -> void:
	var now_s := Time.get_unix_time_from_system()
	if _update_pending or _update_required or (now_s - _update_checked_at < UPDATE_COOLDOWN) or App.OFFLINE or OS.has_feature("editor"):
		return
	_update_pending = true
	var manifest: Dictionary = await Updates.fetch(self)
	if not is_inside_tree():
		_update_pending = false
		return   # left the menu during the check: the next menu checks again (second review R2-14)
	if manifest.is_empty():
		_update_pending = false
		return   # offline / transient error: retry on next resume/menu return
	_update_checked_at = Time.get_unix_time_from_system()
	var info: Dictionary = Updates.decide(manifest, Updates.ours(), Updates.platform(), int(_update_checked_at), Updates.snoozed())
	if info.is_empty():
		_update_pending = false
		return
	# after any open page
	await get_tree().create_timer(0.8).timeout
	while is_inside_tree() and _popup != null:
		await get_tree().create_timer(0.5).timeout
	_update_pending = false
	if is_inside_tree() and _popup == null:
		_show_update(info)

## The update card from the menu: an optional one remembers its version so Back snoozes it like × and Later.
func _show_update(info: Dictionary) -> void:
	_update_shown = true
	_update_required = info.kind == "required"
	_update_snooze_version = "" if _update_required else str(info.latest)
	_popup = Updates.show(self, info, _close)

# ---------------------------------------------------------------- header
func _logo() -> void:
	var holder := Panel.new()
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(18)
	sb.bg_color = Color.WHITE
	holder.add_theme_stylebox_override("panel", sb)
	holder.clip_children = CanvasItem.CLIP_CHILDREN_ONLY
	holder.position = Vector2(54, 44)
	holder.size = Vector2(78, 78)
	var tex := TextureRect.new()
	tex.texture = preload("res://assets/art/logo.png")
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.add_child(tex)
	add_child(holder)
	var spaced := FontVariation.new()
	spaced.base_font = UI.bold()
	spaced.spacing_glyph = 16
	var title := UI.label("CUE LAB", 46, UI.TEXT, true, HORIZONTAL_ALIGNMENT_LEFT)
	title.add_theme_font_override("font", spaced)
	title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	title.add_theme_constant_override("shadow_offset_y", 3)
	title.position = Vector2(152, 52)
	add_child(title)

func _pill(text: String, icon: String, x: float, w: float, accent := "") -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.position = Vector2(x, 32)
	b.size = Vector2(w, 82)
	var sb := UI.slab(Color("#173c2f"), 41, 5, Color("#0b2219"))
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", sb)
	var sp := sb.duplicate()
	sp.bg_color = Color("#1d4a3a")
	b.add_theme_stylebox_override("pressed", sp)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ic := Icon.new()
	ic.kind = icon
	ic.custom_minimum_size = Vector2(42, 42)
	row.add_child(_vcenter(ic))
	# room left after the icon, gap and rounded ends, so translated words fit
	row.add_child(UI.fit(UI.label(text, 34, UI.TEXT), w - 42 - 14 - 44))
	if accent != "":
		row.add_child(UI.label(accent, 34, UI.GOLD))
	b.add_child(row)
	add_child(b)
	return b

static func _vcenter(c: Control) -> Control:
	var v := CenterContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(c)
	return v

func _top_right() -> void:
	var w := get_viewport_rect().size.x
	_pill("Profile", "avatar", w - 262, 206).pressed.connect(_open.bind("profile"))
	# app mmStreakPill: "🔥 3d · 2W" (daily streak, win streak), or "Streaks"; opens Streaks & trophies
	var d := Progress.current_daily(App.progress)
	var ws := int(App.progress.winStreak)
	_pill("%dd · %dW" % [d, ws] if d > 0 or ws > 0 else "Streaks", "flame", w - 520, 236).pressed.connect(_open.bind("streaks"))

# ---------------------------------------------------------------- middle / bottom cards
func _banner() -> void:
	var p := Panel.new()
	var sb := UI.slab(Color("#173c2fee"), 48, 5, Color("#0b2219"))
	sb.border_width_top = 2
	sb.border_color = Color("#0b2219")
	p.add_theme_stylebox_override("panel", sb)
	p.position = Vector2(720, 352)
	p.size = Vector2(480, 98)
	p.mouse_filter = Control.MOUSE_FILTER_STOP
	p.gui_input.connect(func(e): if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT: _open("streaks"))
	add_child(p)
	var ready := Progress.carbon_pending(App.progress) > 0
	var t := UI.label("5 wins in a row!" if ready else "Win 5 in a row", 32, UI.GOLD)
	t.position = Vector2(0, 10)
	t.size = Vector2(480, 40)
	p.add_child(t)
	var fits := Progress.carbon_claimable(App.progress) > 0   # 48 h at most: a reward that does not fit waits
	var s := UI.label(("Claim your Carbon ›" if fits else "Carbon full: reward waits ›") if ready else "Earn Carbon for 24 h", 22, UI.TEXT, true, HORIZONTAL_ALIGNMENT_LEFT)
	s.position = Vector2(34, 54)
	p.add_child(s)
	var bars := Bars.new()
	bars.filled = 5 if ready else int(App.progress.get("eligibleWins", 0)) % 5
	bars.position = Vector2(270, 66)
	bars.size = Vector2(150, 10)
	p.add_child(bars)
	var n := UI.label("%d/5" % (5 if ready else int(App.progress.get("eligibleWins", 0)) % 5), 22, UI.TEXT, true, HORIZONTAL_ALIGNMENT_LEFT)
	n.position = Vector2(428, 54)
	p.add_child(n)

func _todays_cue() -> void:
	var vp_w := get_viewport_rect().size.x
	var rail_x := (vp_w - 140.0) if vp_w < 1760.0 else (vp_w - 200.0)
	var p := PanelContainer.new()
	var sb := UI.slab(Color("#173c2ff2"), 38, 6, Color("#0b2219"))
	sb.set_border_width_all(2)
	sb.border_color = Color(UI.GOLD, 0.45)
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	p.add_theme_stylebox_override("panel", sb)
	add_child(p)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	p.add_child(row)
	row.add_child(_vcenter(_icon_disc("pro", 68, Color("#3a2b0d"), UI.GOLD)))
	var mid := VBoxContainer.new()
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.add_theme_constant_override("separation", 3)
	var a := UI.label("✦ FEATURED · AI COACH", 19, UI.GOLD, true, HORIZONTAL_ALIGNMENT_LEFT)
	a.add_theme_constant_override("outline_size", 0)
	mid.add_child(a)
	var name_lbl := UI.label("", 28, UI.TEXT, true, HORIZONTAL_ALIGNMENT_LEFT)
	mid.add_child(name_lbl)
	var sub_lbl := UI.label("", 20, Color("#e8dfd0"), false, HORIZONTAL_ALIGNMENT_LEFT)
	mid.add_child(sub_lbl)
	row.add_child(mid)
	_feat_tag = a
	_feat_name = name_lbl
	_feat_sub = sub_lbl
	_feat_panel = p
	_feat_rail_x = rail_x
	var v := UI.button("View ›", "gold", 26, 134)
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	v.pressed.connect(func():
		if Shop.has("coach") or not Shop.iap_enabled:
			_open("coach")
		else:
			_open("store"))
	row.add_child(v)
	_refresh_featured()
	if not Shop.changed.is_connected(_refresh_featured):
		Shop.changed.connect(_refresh_featured)

static func _at(c: Control, pos: Vector2) -> Control:
	c.position = pos
	return c

func _rail() -> void:
	var w := get_viewport_rect().size.x
	var p := Panel.new()
	var sb := UI.slab(Color("#16372bdd"), 52, 5, Color("#0b2219"))
	p.add_theme_stylebox_override("panel", sb)
	p.position = Vector2((w - 140.0) if w < 1760.0 else (w - 200.0), 150)
	p.size = Vector2(114, 628)
	add_child(p)
	var items := [["watch", "Watch", "eye"], ["shop", "Cue Shop", "cue"], ["settings", "Settings", "gear"], ["guide", "Guide", "play"], ["rules", "Rules", "doc"], ["coach", "AI COACH", "coach"]]
	var y := 14.0
	for it in items:
		var b := Button.new()
		b.name = "Menu_" + str(it[0])
		b.flat = false
		b.focus_mode = Control.FOCUS_NONE
		b.position = Vector2(7, y)
		b.size = Vector2(100, 88)
		# each item is its own raised cell inside the column (user: they should not run together)
		var cell := UI.slab(Color("#1f4a39"), 22, 4, Color("#0b2219"))
		cell.border_color = Color(1, 1, 1, 0.10)
		cell.set_border_width_all(1)
		cell.border_width_bottom = 4
		cell.border_color = Color("#0b2219")
		cell.shadow_size = 6
		cell.shadow_offset = Vector2(0, 3)
		var down := UI.slab(Color("#2a5c48"), 22, 1, UI.GOLD)
		b.add_theme_stylebox_override("normal", cell)
		b.add_theme_stylebox_override("hover", cell)
		b.add_theme_stylebox_override("pressed", down)
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		var ic := Icon.new()
		ic.kind = it[2]
		ic.position = Vector2(31, 6)
		ic.size = Vector2(38, 38)
		b.add_child(ic)
		var l := UI.fit(UI.label(it[1], 22 if it[1].length() <= 8 else 20), 94)
		l.position = Vector2(0, 48)
		l.size = Vector2(100, 30)
		b.add_child(l)
		b.pressed.connect(_open.bind(it[0]))
		p.add_child(b)
		if it[0] in ["watch"]:
			_online_rail[it[0]] = b
		if false:   # the launch badge belongs on the Store tile (app mmStore), not Watch
			var badge := PanelContainer.new()
			var bs := StyleBoxFlat.new()
			bs.bg_color = UI.GOLD
			bs.set_corner_radius_all(12)
			bs.content_margin_left = 8
			bs.content_margin_right = 8
			badge.add_theme_stylebox_override("panel", bs)
			badge.add_child(UI.label("50% OFF", 15, Color("#2a1c06")))
			badge.position = Vector2(17, y + 78)
			p.add_child(badge)
			y += 16
		y += 98

# ---------------------------------------------------------------- pop-ups
func _set_props_active(active: bool) -> void:
	var mode := SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	for p in _props:
		if is_instance_valid(p):
			for ch in p.get_children():
				if ch is SubViewport:
					ch.render_target_update_mode = mode

func _apply_online_state(online: bool) -> void:
	if _offline_pill != null and is_instance_valid(_offline_pill):
		_offline_pill.visible = false
	# Keep Practice Lessons live-synced when connectivity changes while the picker is open
	if _practice_lessons_card != null and is_instance_valid(_practice_lessons_card):
		var can_l: bool = online or Shop.has("coach") or Shop.has_all_pro()
		_practice_lessons_card.modulate = Color.WHITE if can_l else Color(0.58, 0.60, 0.58, 0.52)
		if _practice_lessons_btn != null and is_instance_valid(_practice_lessons_btn):
			_practice_lessons_btn.disabled = not can_l
		if _practice_lessons_sub != null and is_instance_valid(_practice_lessons_sub):
			_practice_lessons_sub.text = "9 interactive drills · Bank shot, Draw, Follow, Side spin & Position" if can_l else "Offline COACH lessons require Cue Lab Pro / AI COACH · connect online for free drills"

func _close() -> void:
	_update_required = false
	_update_snooze_version = ""
	_set_props_active(true)
	_practice_lessons_card = null
	_practice_lessons_btn = null
	_practice_lessons_sub = null
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD): DisplayServer.virtual_keyboard_hide()
	_purchase_cb = Callable()
	Net.found = {}   # a search is only for this visit to Friends Hangout
	for sig in [[Net.friends_changed, "_fr_render"], [Net.note_changed, "_fr_note"]]:
		var cb = get(sig[1])
		if cb != null and sig[0].is_connected(cb):
			sig[0].disconnect(cb)
	if _popup != null:
		_popup.root.queue_free()
		_popup = null

func _open(what: String) -> void:
	_close()
	_set_props_active(false)
	Net.probe_online()
	if what in ["friends", "store"] and not Net.is_online():
		_offline_notice(what)
		return
	match what:
		"quick":
			_game_picker("Quick Play", true)
		"practice":
			_game_picker("Practice", false)
		"settings":
			_settings()
		"profile":
			_profile()
		"streaks":
			_streaks()
		"store":
			_store()
		"shop":
			_shop_tab = "all"
			_shop_preview = App.launch.get("cue", "oak")
			_cue_shop()
		"guide":
			_guide()
		"friends":
			_friends()
		"watch":
			_watch()
		"coach":
			_coach_help()
		"rules":
			_rules()
		"tournament":
			_tournament()
		_:
			var names := {"friends": "Friends Hangout", "tournament": "Tournament", "watch": "Watch", "store": "Store", "guide": "Guide", "rules": "Rules"}
			_popup = UI.popup(self, names.get(what, what), 900, _close)
			var l := UI.label("Coming in the next test build.\nThis build is for checking the new table, aiming, shots and sound:\nplay Quick Play against the computer or Practice.", 27, UI.MUTED, false)
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_popup.box.add_child(l)
			var ok := UI.button("OK", "go", 34, 300)
			ok.pressed.connect(_close)
			_popup.box.add_child(UI.row([ok]))

## AI COACH: offline questions in a drawer that slides in from the right, over the menu column (user 2026-12-12:
## new layout). Tap outside or × to close. Free, no network, separate from COACH's shot plans in a match.
func _coach_help() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.06, 0.05, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_close())
	root.add_child(dim)
	var chat = preload("res://scenes/ui/coach_chat.gd").new()
	chat.name = "CoachChat"
	chat.setup(App.launch.get("game", "eight"))
	chat.closed.connect(_close)
	var vp := get_viewport_rect().size
	var w: float = minf(1640.0, vp.x - 120.0)   # room for the chat list on the left
	var h: float = vp.y - 96.0
	chat.custom_minimum_size = Vector2(w, h)
	chat.size = chat.custom_minimum_size
	chat.position = Vector2((vp.x - w) * 0.5, (vp.y - h) * 0.5)
	chat.pivot_offset = chat.size * 0.5
	root.add_child(chat)
	add_child(root)
	_popup = {"root": root, "box": chat}
	chat.modulate.a = 0.0
	chat.scale = Vector2(0.95, 0.95)
	var tw := root.create_tween().set_parallel(true)
	tw.tween_property(chat, "modulate:a", 1.0, 0.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(chat, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

## Guide: plain-text overview of what Cue Lab offers, how to play, and the Privacy policy.
func _guide() -> void:
	_popup = UI.popup(self, "Guide", 1160, _close)
	_popup.box.add_theme_constant_override("separation", 12)
	var tips := [
		["What Cue Lab Offers", "Cue Lab is a 3D pool and snooker app featuring 8-Ball, 9-Ball, UK 8-Ball (Red & Yellow), and Snooker with realistic cue physics, live multiplayer, tournaments, and an offline-capable AI COACH."],
		["Quick Play & Tournament", "Play single frames against Easy, Medium, or Professional computer players, or enter an 8-player Tournament cup. Win a cup on Medium or Pro—or win 5 in a row on Medium, Pro or online—to earn the Carbon cue for 24 hours."],
		["Friends Hangout", "Create a username to get your Tag ID. Search for friends by username or Tag ID, see who is online, and challenge them to live matches across any of the 4 games."],
		["Practice & Clear Table", "Open Practice to drill any game rack freely and drag balls anywhere on the table. Choose Clear Table to place only the balls you want and explore position play with AI COACH."],
		["AI COACH & Lessons", "In live matches and Practice, AI COACH plans shots, shows the aim line, target spin, and power guide, and explains why a shot works. Open COACH Lessons in Practice for 9 guided drills (Banks, Draw, Follow, Side spin & Position)."],
		["Cue Shop & Aim Reach", "Every cue shows the full cue-ball aim line. Upgrading from Oak to Carbon or Diamond extends the object-ball path line so long pots and angles are easier to read."],
		["Offline Play", "Practice boards are always available without internet. Cue Lab Pro and AI COACH owners can also use AI COACH and Lessons offline."],
		["Controls — Aim & Shoot", "Drag anywhere on the table to aim (small moves give fine control). Pull the power bar down and release to shoot, or slide sideways off the bar to cancel."],
		["Controls — Spin, Guide & Bank", "Tap SPIN and drag the rulers to apply draw (low), follow (high), or left/right English. GUIDE shows ball paths and BANK displays 3-cushion rail shots."],
	]
	# First-play walkthroughs, replayable here (handoff G): each opens Practice and starts from step one.
	var tour := preload("res://scenes/game/tour.gd")
	var list_first: Control = null
	var walk := []
	for w in [["eight", "8-ball"], ["snooker", "Snooker"], ["coach", "COACH lesson"]]:
		var b := UI.button(w[1], "dark", 26, 250)
		var wid: String = w[0]
		b.pressed.connect(func():
			tour.replay(wid)
			_close()
			if wid == "coach":
				App.open_lessons = true
				Shop.preload_rewarded()
			App.start("snooker" if wid == "snooker" else "eight", "practice"))
		walk.append(b)
	var walk_head := UI.label("Walkthroughs", 27, UI.GOLD, true, HORIZONTAL_ALIGNMENT_LEFT)
	_popup.box.add_child(walk_head)
	_popup.box.add_child(UI.row(walk, 20))
	_popup.box.add_child(UI.divider())
	# a second look at one step (user 2026-12-16): each step by name, opening Practice right at it
	var steps_box := VBoxContainer.new()
	steps_box.add_theme_constant_override("separation", 6)
	steps_box.add_child(UI.label("Go straight to a step", 24, UI.MUTED, false, HORIZONTAL_ALIGNMENT_LEFT))
	for w in [["eight", "8-ball"], ["snooker", "Snooker"]]:
		var flow := HFlowContainer.new()
		flow.name = "Steps_" + w[0]
		flow.add_theme_constant_override("h_separation", 8)
		flow.add_theme_constant_override("v_separation", 8)
		flow.custom_minimum_size.x = 1000
		flow.add_child(UI.label(w[1], 24, UI.GOLD, true))
		var names: Array = tour.TOPICS[w[0]]
		var seen := {}
		for i in names.size():
			if seen.has(names[i]):
				continue   # "Spin" twice (open, then set): the first
			seen[names[i]] = true
			var sb := UI.button(names[i], "dark", 22, 0)
			sb.name = "Step_%s_%d" % [w[0], i]
			var wid: String = w[0]
			var at: int = i
			sb.pressed.connect(func():
				tour.set_state(wid, at)
				_close()
				App.start(wid, "practice"))
			flow.add_child(sb)
		steps_box.add_child(flow)
	list_first = steps_box
	var scroll := UI.round_scroll(ScrollContainer.new(), false)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.scroll_deadzone = 8
	var max_h := maxf(300.0, get_viewport_rect().size.y - 520.0)
	scroll.custom_minimum_size = Vector2(1040, minf(520.0, max_h))
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.mouse_filter = Control.MOUSE_FILTER_PASS
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)
	list.add_child(list_first)
	list.add_child(UI.divider())
	for t in tips:
		var head := UI.label(t[0], 27, UI.GOLD, true, HORIZONTAL_ALIGNMENT_LEFT)
		head.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var body := UI.label(t[1], 24, UI.TEXT, false, HORIZONTAL_ALIGNMENT_LEFT)
		body.mouse_filter = Control.MOUSE_FILTER_IGNORE
		body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.custom_minimum_size.x = 1000
		list.add_child(head)
		list.add_child(body)
	_popup.box.add_child(scroll)
	_popup.box.add_child(UI.divider())
	var priv := UI.button("Privacy policy", "dark", 28, 280)
	priv.pressed.connect(func(): OS.shell_open(App.PRIVACY_URL))
	var ok := UI.button("OK", "go", 28, 240)
	ok.pressed.connect(_close)
	_popup.box.add_child(UI.row([priv, ok], 26))

## Friends Hangout (app #mmPageFriends + #friendsDialog): pick the game, your tag ID, friend requests, your friends
## (online first, Challenge / Remove), add a friend by tag. Everything goes through net.gd.
var _fr_render = null
var _fr_note = null
var _fr_filter := "on"

func _friends() -> void:
	_popup = UI.popup(self, "Friends Hangout", 1500, _close)
	var box: VBoxContainer = _popup.box
	box.add_theme_constant_override("separation", 14)
	if App.OFFLINE:
		box.add_child(UI.label("This is the offline Godot local app: no online play.\nUse the Cue Lab Godot test app to play with friends.", 28, UI.TEXT, false))
		return
	if not Net.valid_name():
		var l := UI.label("Create a username first: friends find you by it.", 28, UI.TEXT, false)
		box.add_child(l)
		var make := UI.button("Create username", "go", 30, 360)
		# the profile editor, then back here (Save or Cancel) to find friends with the new name
		make.pressed.connect(func():
			_close()
			_popup = preload("res://scenes/ui/profile.gd").open(self, _close, func(_editing := false): _open("friends"), true, false, true))
		box.add_child(UI.row([make]))
		return
	# Layout (user 2026-12-11 "looks confusing and lost"): search on top (the keyboard rises from the bottom),
	# then two cards side by side: you (tag ID + game to play) on the left, your friends in row cards on the right.
	var add_edit := LineEdit.new()
	add_edit.placeholder_text = "Find a friend by username"
	add_edit.max_length = 22
	add_edit.custom_minimum_size = Vector2(900, 64)
	add_edit.add_theme_font_size_override("font_size", 28)
	add_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_DEFAULT
	var add := UI.button("Search", "go", 28, 180)
	var do_add := func():
		Net.find_player(add_edit.text)
	add.pressed.connect(do_add)
	add_edit.text_submitted.connect(func(_t): do_add.call())
	UI.round_input(add_edit)
	box.add_child(UI.row([add_edit, add], 16))
	var note := UI.label(Net.note, 22, UI.GOLD, false)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size.x = 1380
	note.visible = Net.note != ""
	box.add_child(note)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 24)
	box.add_child(body)
	# left card: you
	var me_box := VBoxContainer.new()
	me_box.add_theme_constant_override("separation", 10)
	me_box.add_child(UI.label("YOUR TAG ID", 20, UI.MUTED, true, HORIZONTAL_ALIGNMENT_LEFT))
	_fr_tag = UI.label("connecting…", 34, UI.GOLD, true, HORIZONTAL_ALIGNMENT_LEFT)
	var copy := UI.button("Copy", "dark", 22)
	copy.pressed.connect(func():
		var me = Net.friends.me
		if me != null:
			DisplayServer.clipboard_set(me.tag)
			Net.set_note("Tag ID copied: " + me.tag))
	var tag_row := HBoxContainer.new()
	tag_row.add_theme_constant_override("separation", 14)
	_fr_tag.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tag_row.add_child(_fr_tag)
	tag_row.add_child(copy)
	me_box.add_child(tag_row)
	var hint := UI.label("Friends who don’t know your username can add you with it.", 22, UI.MUTED, false, HORIZONTAL_ALIGNMENT_LEFT)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	me_box.add_child(hint)
	var left := UI.shell(me_box, Color("#173f31"), 30, 28, 22)
	left.custom_minimum_size.x = 400
	left.size_flags_vertical = Control.SIZE_FILL
	body.add_child(left)
	# right card: friends
	var dyn := VBoxContainer.new()
	dyn.add_theme_constant_override("separation", 12)
	var right := UI.shell(dyn, Color("#173f31"), 30, 24, 18)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(right)
	_fr_note = func(t: String):
		if is_instance_valid(note):
			note.text = t
			note.visible = t != ""
			if t.begins_with("Friend request sent"):
				add_edit.text = ""
	Net.note_changed.connect(_fr_note)
	_fr_render = func(): _render_friends(dyn)
	Net.friends_changed.connect(_fr_render)
	_render_friends(dyn)
	var refresh := Timer.new()
	refresh.wait_time = 15
	refresh.autostart = true
	_popup.root.add_child(refresh)
	refresh.timeout.connect(func():
		if Net.connected(): Net.send({"a": "friends"}))
	if Net.connected(): Net.send({"a": "friends"})
	if not Net.connected():
		Net.online_connect()   # creates the account the first time, then opens the link

var _fr_tag: Label = null
const LIST_H := 330.0

## A friend list row inside its own card: dot, name with status under it, then the buttons.
func _fr_row(lead: Control, title: String, sub: String, sub_col: Color, actions: Array, sub_shown_as_is := false) -> PanelContainer:
	App.I18n.keep_name(title)   # a friend called "Home": "Challenge Home" keeps the name (second review)
	var h := HBoxContainer.new()
	h.mouse_filter = Control.MOUSE_FILTER_PASS
	h.add_theme_constant_override("separation", 16)
	if lead != null:
		h.add_child(lead)
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_PASS
	v.add_theme_constant_override("separation", 0)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var nl := UI.raw(UI.label(title, 28, UI.TEXT, true, HORIZONTAL_ALIGNMENT_LEFT))
	nl.mouse_filter = Control.MOUSE_FILTER_PASS
	v.add_child(nl)   # a player's name
	if sub != "":
		var sl := UI.label(sub, 22, sub_col, false, HORIZONTAL_ALIGNMENT_LEFT)
		if sub_shown_as_is:
			UI.raw(sl)   # already in the player's language
		sl.mouse_filter = Control.MOUSE_FILTER_PASS
		v.add_child(sl)
	h.add_child(v)
	for a in actions:
		a.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		a.mouse_filter = Control.MOUSE_FILTER_PASS
		h.add_child(a)
	var card := UI.shell(h, Color("#235a47"), 20, 20, 10)
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	return card

var _fr_last_filter := "on"

func _fr_scroll(dyn: VBoxContainer) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.name = "FriendsScroll"
	scroll.custom_minimum_size = Vector2(0, LIST_H)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL   # fill the card down to its bottom edge
	scroll.scroll_deadzone = 10
	scroll.follow_focus = false
	UI.round_scroll(scroll, false)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.mouse_filter = Control.MOUSE_FILTER_PASS
	rows.add_theme_constant_override("separation", 10)
	var gap := MarginContainer.new()   # keep the row cards clear of the scroll bar
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gap.mouse_filter = Control.MOUSE_FILTER_PASS
	gap.add_theme_constant_override("margin_right", 18)
	gap.add_child(rows)
	scroll.add_child(gap)
	dyn.add_child(scroll)
	return rows

func _render_friends(dyn: VBoxContainer) -> void:
	if not is_instance_valid(dyn):
		return
	var prev_y := 0
	var old_scroll: ScrollContainer = dyn.find_child("FriendsScroll", true, false)
	if old_scroll != null and _fr_last_filter == _fr_filter:
		prev_y = old_scroll.scroll_vertical
	_fr_last_filter = _fr_filter
	for c in dyn.get_children():
		dyn.remove_child(c)
		c.queue_free()
	var me = Net.friends.me
	if is_instance_valid(_fr_tag):
		_fr_tag.text = me.tag if me != null else "connecting…"
	if not Net.found.is_empty() and not Net.found.list.is_empty():
		_render_found(dyn)
		return
	var all: Array = Net.friends.list.duplicate()
	var order := {"menu": 0, "game": 1}
	all.sort_custom(func(a, b):
		var oa: int = order.get(a.on, 2)
		var ob: int = order.get(b.on, 2)
		return oa < ob if oa != ob else a.name.naturalnocasecmp_to(b.name) < 0)
	var onl := all.filter(func(f): return f.on != null)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	var title := UI.label("Your friends", 30, UI.TEXT, true, HORIZONTAL_ALIGNMENT_LEFT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var fg := ButtonGroup.new()
	var fon := UI.chip("Online (%d)" % onl.size(), fg, 22)
	var fall := UI.chip("All (%d)" % all.size(), fg, 22)
	(fon if _fr_filter == "on" else fall).button_pressed = true
	fon.pressed.connect(func(): _fr_filter = "on"; _render_friends(dyn))
	fall.pressed.connect(func(): _fr_filter = "all"; _render_friends(dyn))
	head.add_child(fon)
	head.add_child(fall)
	dyn.add_child(head)
	var rows := _fr_scroll(dyn)
	var nearby: Array = Net.lobby.filter(func(person): return not all.any(func(f): return f.tag == person.tag) and not Net.friends.reqs.any(func(q): return q.tag == person.tag) \
		and not Net.is_request_sent(str(person.tag)))   # asked already: under "Requests you sent", with Cancel
	if not nearby.is_empty():
		rows.add_child(UI.label("Players online", 26, UI.GOLD, true, HORIZONTAL_ALIGNMENT_LEFT))
		for person in nearby:
			var entry: Dictionary = person
			var act: Control
			if Net.friends.reqs.any(func(q): return q.tag == entry.tag):
				var acc := UI.button("Accept", "go", 22)
				acc.pressed.connect(func(): Net.answer_friend(entry.tag, entry.name, true))
				act = acc
			elif Net.is_request_sent(entry.tag):
				act = UI.label("Request sent", 22, UI.MUTED, false)
			else:
				var add := UI.button("Add friend", "go", 22)
				add.pressed.connect(func(): Net.add_friend(entry.tag))
				act = add
			rows.add_child(_fr_row(UI.dot(UI.GOLD), entry.name, Net.ON_WORDS.get(entry.on, "Online"), UI.MUTED, [act]))
	# friend requests first, in a gold-edged card
	for r in Net.friends.reqs:
		var req: Dictionary = r
		var yes := UI.button("Accept", "go", 22)
		var no := UI.button("Decline", "dark", 22)
		yes.pressed.connect(func(): Net.answer_friend(req.tag, req.name, true))
		no.pressed.connect(func(): Net.answer_friend(req.tag, req.name, false))
		rows.add_child(_fr_row(UI.dot(UI.GOLD), req.name, "Wants to be friends · " + req.tag, UI.GOLD, [yes, no]))
	# requests this player sent, each with Cancel (user 2026-12-21: a sent request can be taken back)
	var sent_list: Array = Net.friends.get("sent", []) if Net.friends.get("sent") is Array else []
	if not sent_list.is_empty():
		rows.add_child(UI.label("Requests you sent", 26, UI.GOLD, true, HORIZONTAL_ALIGNMENT_LEFT))
		for s0 in sent_list:
			var s: Dictionary = s0
			rows.add_child(_fr_row(UI.dot(UI.MUTED), str(s.get("name", s.tag)), "Request sent · " + str(s.tag), UI.MUTED, [_cancel_request_button(s)]))
	var list: Array = onl if _fr_filter == "on" else all
	if list.is_empty():
		var t := "Loading…" if Net.connected() and not Net.friends.ready else ("Offline · friends show when you’re connected." if not Net.friends.ready else
			("None of your friends is online right now · tap All." if not all.is_empty() else "No friends yet. Search for a friend’s username above."))
		var l := UI.label(t, 24, UI.MUTED, false)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rows.add_child(l)
		return
	for f0 in list:
		var f: Dictionary = f0
		var col := Color("#5fe3a4") if f.on == "menu" else (Color("#e7c77d") if f.on == "game" else Color(1, 1, 1, 0.25))
		var play := UI.button("Challenge", "go", 22)
		play.disabled = f.on != "menu" or Net.busy()
		play.pressed.connect(func(): _challenge_picker(f))
		var del := UI.button("×", "dark", 22)
		del.pressed.connect(func():
			if del.has_meta("sure"):
				Net.remove_friend(f.tag)
				return
			del.set_meta("sure", true)
			del.text = "Remove?"
			get_tree().create_timer(3.0).timeout.connect(func():
				if is_instance_valid(del):
					del.remove_meta("sure")
					del.text = "×"))
		rows.add_child(_fr_row(UI.dot(col), f.name, Net.ON_WORDS.get(f.on, "Offline"), col if f.on != null else UI.MUTED, [play, del]))
	if prev_y > 0:
		var new_scroll: ScrollContainer = dyn.find_child("FriendsScroll", true, false)
		if new_scroll != null:
			new_scroll.set_deferred("scroll_vertical", prev_y)

## Pick which game to play when challenging a friend (prevents accidental wrong-game invites).
func _challenge_picker(f: Dictionary) -> void:
	var host := Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(host)
	var close_pick := func():
		if is_instance_valid(host):
			host.queue_free()
	var pop := UI.popup(host, "Challenge " + str(f.get("name", "Friend")), 920, close_pick)
	pop.box.add_theme_constant_override("separation", 18)
	pop.box.add_child(UI.label("Choose the game to play:", 24, UI.MUTED, false))
	var gg := ButtonGroup.new()
	var chips := []
	for g in ["eight", "nine", "uk", "snooker"]:
		var c := UI.chip(Net.GAME_NAMES[g], gg, 28)
		c.set_meta("v", g)
		c.button_pressed = g == Net.online_game
		chips.append(c)
	pop.box.add_child(UI.row(chips, 14))
	pop.box.add_child(UI.divider())
	var cancel := UI.button("Cancel", "dark", 28, 220)
	cancel.pressed.connect(close_pick)
	var send_b := UI.button("Send Challenge", "go", 28, 300)
	send_b.pressed.connect(func():
		var chosen := gg.get_pressed_button()
		if chosen != null:
			Net.online_game = str(chosen.get_meta("v"))
		close_pick.call()
		Net.challenge(f))
	pop.box.add_child(UI.row([cancel, send_b], 20))

## "Find a friend" results: name + tag, and Add / Accept / Sent / Friends for each.
func _render_found(dyn: VBoxContainer) -> void:
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	var title := UI.label("Players called “%s”" % Net.found.q, 30, UI.TEXT, true, HORIZONTAL_ALIGNMENT_LEFT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var close := UI.button("✕  Back to friends", "dark", 22)
	close.pressed.connect(func(): Net.clear_found())
	head.add_child(close)
	dyn.add_child(head)
	var rows := _fr_scroll(dyn)
	for r0 in Net.found.list:
		var r: Dictionary = r0
		var act: Control
		if r.get("friend", false) or Net.friends.list.any(func(f): return f.tag == r.tag):
			act = UI.label("Friends ✓", 22, UI.GOLD, false)
		elif r.get("asked", false) or Net.friends.reqs.any(func(q): return q.tag == r.tag):
			var acc := UI.button("Accept", "go", 22)
			acc.pressed.connect(func(): Net.answer_friend(r.tag, r.name, true))
			act = acc
		elif r.get("sent", false) or Net.is_request_sent(str(r.tag)):
			var sent_box := HBoxContainer.new()
			sent_box.add_theme_constant_override("separation", 12)
			sent_box.add_child(UI.label("Request sent", 22, UI.MUTED, false))
			sent_box.add_child(_cancel_request_button(r))
			act = sent_box
		else:
			var add := UI.button("Add friend", "go", 22)
			add.pressed.connect(func(): Net.add_friend(r.tag))
			act = add
		# the line is put together here, so a username such as "red" stays as written (it is not added to the
		# app-wide names: "You are solids" must still translate for a player called "solids" - second review)
		var legacy := RegEx.create_from_string("-[a-z2-9]{3}$").search(str(r.tag)) != null
		var sub_txt := (tr("Tag ID %s") if legacy else tr("Username: %s")) % str(r.tag)
		rows.add_child(_fr_row(null, str(r.name), sub_txt, UI.MUTED, [act], true))

## A sent friend request's Cancel button: takes it back on both phones (Net.cancel_request).
func _cancel_request_button(who: Dictionary) -> Button:
	var b := UI.button("Cancel", "dark", 22)
	b.name = "CancelRequest"
	b.pressed.connect(func():
		b.disabled = true
		Net.cancel_request(str(who.get("tag", "")), str(who.get("name", ""))))
	return b

## Online account deleted on the server (net.gd sync_account "gone"): the name goes with it. Nothing pops up; Friends
## Hangout asks for a new username, straight away if it is the page open now.
func account_removed() -> void:
	App.set_profile("", App.profile_avatar)
	if _fr_render != null and Net.friends_changed.is_connected(_fr_render):
		_open("friends")

## Cue Shop (user 2026-12-15: back to the 1.0.9 store-listing layout): a full page with Back, the title and
## All cues / My cues tabs; one card per cue (picture, name, guide reach, how to get it, price or status);
## a preview panel under them draws the selected cue's object-ball line on a small table against Diamond's.
var _shop_tab := "all"
var _shop_preview := ""

func _cue_usable(id: String) -> bool:
	return App.owns(id)

## The pill on a card: In use / Owned / Free / 24-hour reward / One-session pass / price.
func _cue_status(id: String) -> String:
	var k: Dictionary = App.CUES[id]
	var owned: bool = Shop.owns_cue(id) or (App.LOCAL_BUILD and App.unlock_all)
	if App.launch.get("cue", "oak") == id:
		if owned: return "In use"
		if App.timed_cue(id): return "In use · %d h left" % ceili((int(App.progress.carbonUntil) - Time.get_unix_time_from_system()) / 3600.0)
		return "In use · this session"
	if owned: return "Owned"   # Oak too: it said "Free" among the owned cues (phone 2026-12-19, F17)
	if App.timed_cue(id): return "24-hour reward · %d h left" % ceili((int(App.progress.carbonUntil) - Time.get_unix_time_from_system()) / 3600.0)
	if Shop.pass_available(id): return "One-session pass"
	if Shop.iap_enabled and Shop.CUE_PRODUCT.has(id): return Shop.price_of(Shop.CUE_PRODUCT[id])
	return "Watch an ad · 1 session" if Shop.ads_available() else "Locked"

## What the player can do to get a cue they don't have (no store on iOS ads-only, no ads in the offline app).
func _cue_get_words() -> String:
	if Shop.iap_enabled and Shop.ads_available(): return "Buy or watch an ad"
	if Shop.iap_enabled: return "Buy to keep"
	if Shop.ads_available(): return "Watch an ad for one session"
	return "Locked"

func _cue_earn(id: String) -> String:
	if Shop.owns_cue(id) or (App.LOCAL_BUILD and App.unlock_all):
		return "Included with Cue Lab" if id == "oak" else "In your collection"
	if App.timed_cue(id): return "Earned · active for 24 h"
	if _cue_usable(id): return "Trial pass active"
	return _cue_get_words()

func _cue_use(id: String) -> void:
	App.set_cue(id)
	_close()
	_cue_shop(App.CUES[id].name + " cue in use")

func _cue_buy(id: String) -> void:
	var msg := Shop.buy(Shop.CUE_PRODUCT[id])
	if msg != "":
		_close()
		_cue_shop(msg)

func _cue_try_ad(id: String) -> void:
	Shop.rewarded_ad(func():
		Shop.rent_cue(id)
		App.set_cue(id)
		_close()
		_cue_shop(App.CUES[id].name + " ready for one match or practice session."),
		func(m: String):
			_close()
			_cue_shop(m), Callable(), "cue")

func _cue_shop(note := "") -> void:
	Shop.preload_rewarded()
	_set_props_active(false)   # redraws go through _close(), which turns the 3D props back on
	if not App.CUES.has(_shop_preview) or (_shop_tab == "mine" and not _cue_usable(_shop_preview)):
		_shop_preview = App.launch.get("cue", "oak")
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = Color(0.035, 0.1, 0.075, 0.985)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]: margin.add_theme_constant_override("margin_" + side, 44)
	margin.add_theme_constant_override("margin_top", 26)
	margin.add_theme_constant_override("margin_bottom", 22)
	root.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 18)
	margin.add_child(box)
	add_child(root)
	_popup = {"root": root, "box": box}

	# header: ‹ Back, title, All cues / My cues
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 28)
	var back := UI.button("‹ Back", "dark", 26, 130)
	back.pressed.connect(_close)
	head.add_child(back)
	var usable_ids: Array = App.CUES.keys().filter(_cue_usable)
	var title := "Cue Shop"
	if _shop_tab == "mine":
		title = "My cues · all %d unlocked" % App.CUES.size() if usable_ids.size() == App.CUES.size() else "My cues (%d of %d)" % [usable_ids.size(), App.CUES.size()]
	var t := UI.label(title, 42, UI.TEXT, true, HORIZONTAL_ALIGNMENT_LEFT)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var tabs := ButtonGroup.new()
	var tab_row := []
	for tab in [["all", "All cues"], ["mine", "My cues  %d" % usable_ids.size()]]:
		var c := UI.chip(tab[1], tabs, 26)
		c.button_pressed = _shop_tab == tab[0]
		var key: String = tab[0]
		c.pressed.connect(func():
			if _shop_tab == key: return
			_shop_tab = key
			_close()
			_cue_shop())
		tab_row.append(c)
	if Shop.iap_enabled and not Shop.has_all_pro():
		var pro := UI.button(_pro_text(), "dark", 22)
		pro.pressed.connect(func():
			var msg := Shop.buy(Shop.pro_product())
			if msg != "":
				_close()
				_cue_shop(msg))
		head.add_child(pro)
	head.add_child(UI.shell(UI.row(tab_row, 6), Color("#173f31"), 30, 8, 6))
	box.add_child(head)

	# cue cards
	var cards := []
	for id in App.CUES:
		if _shop_tab == "mine" and not _cue_usable(id):
			continue
		cards.append(_cue_card(id))
	var card_row := UI.row(cards, 34)
	card_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(card_row)

	# preview panel: small table + the selected cue's details and actions
	box.add_child(_cue_preview_panel(_shop_preview, note))
	_fit_page(margin, box)
	_watch_purchases(func(): _cue_shop(_last_purchase_note))

## A full-screen page whose words make it wider or taller than the screen is shrunk to fit: laid out on a larger
## area and drawn smaller (the Cue Shop in Portuguese and Italian was wider than a 20:9 phone, in Thai taller,
## 2026-12-18). Fitted again whenever its contents change size (a font arriving) or the screen does (a window
## made narrower: the page anchored to the screen is resized with it; first review).
func _fit_page(margin: MarginContainer, box: Control) -> void:
	box.minimum_size_changed.connect(_fit_page_now.bind(margin, box))
	margin.resized.connect(_fit_page_now.bind(margin, box))   # settles: the second call sets the same values
	_fit_page_now(margin, box)

func _fit_page_now(margin: MarginContainer, box: Control) -> void:
	if not is_instance_valid(margin) or not is_instance_valid(box) or not margin.is_inside_tree() or margin.is_queued_for_deletion():
		return
	var pad := Vector2(margin.get_theme_constant("margin_left") + margin.get_theme_constant("margin_right"),
		margin.get_theme_constant("margin_top") + margin.get_theme_constant("margin_bottom"))
	var screen := margin.get_viewport_rect().size
	var need := box.get_combined_minimum_size() + pad
	var k := minf(1.0, minf(screen.x / need.x, screen.y / need.y))
	margin.scale = Vector2.ONE * k
	margin.offset_right = screen.x * (1.0 / k - 1.0)
	margin.offset_bottom = screen.y * (1.0 / k - 1.0)

func _cue_card(id: String) -> Control:
	var k: Dictionary = App.CUES[id]
	var selected := id == _shop_preview
	var card := PanelContainer.new()
	var sb := UI.slab(Color("#173c2f"), 30, 5, UI.GOLD if selected else Color("#2c5a48"))
	sb.set_border_width_all(4 if selected else 2)
	for side in ["left", "right", "top"]: sb.set("content_margin_" + side, 16)
	sb.content_margin_bottom = 18
	card.add_theme_stylebox_override("panel", sb)
	card.custom_minimum_size = Vector2(470, 0)
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT and _shop_preview != id:
			_shop_preview = id
			_close()
			_cue_shop())
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(v)
	var pic := TextureRect.new()
	var art: Texture2D = load(k.art)
	var crop := AtlasTexture.new()   # fill the card, cropping from the bottom so heads stay in view
	crop.atlas = art
	crop.region = Rect2(Vector2.ZERO, art.get_size())
	pic.texture = crop
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_SCALE
	pic.resized.connect(func():
		if pic.size.x <= 0.0 or pic.size.y <= 0.0: return
		var full := art.get_size()
		var want := pic.size.y / pic.size.x
		if full.y / full.x > want:
			crop.region = Rect2(0, 0, full.x, full.x * want)
		else:
			var w := full.y / want
			crop.region = Rect2((full.x - w) / 2.0, 0, w, full.y))
	pic.custom_minimum_size = Vector2(438, 220)
	pic.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not _cue_usable(id):
		pic.modulate = Color(0.85, 0.85, 0.85)
	v.add_child(pic)
	for line in [[k.name, 34, UI.TEXT], ["%s object-ball guide" % App.GUIDE_WORD[k.aim], 21, UI.MUTED], [_cue_earn(id), 21, UI.MUTED]]:
		var l := UI.label(line[0], line[1], line[2], true, HORIZONTAL_ALIGNMENT_LEFT)
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(l)
	var pill := UI.button(_cue_status(id), "gold", 24, 438)
	pill.custom_minimum_size.y = 52
	var in_use: bool = App.launch.get("cue", "oak") == id
	pill.pressed.connect(func():
		if in_use: return
		_shop_preview = id
		if _cue_usable(id): _cue_use(id)
		elif Shop.iap_enabled and Shop.CUE_PRODUCT.has(id): _cue_buy(id)
		elif Shop.ads_available(): _cue_try_ad(id)
		else:
			_shop_preview = id
			_close()
			_cue_shop())
	v.add_child(pill)
	return card

func _cue_preview_panel(id: String, note: String) -> Control:
	var k: Dictionary = App.CUES[id]
	var panel := PanelContainer.new()
	var sb := UI.slab(Color("#173c2f"), 30, 5, Color("#2c5a48"))
	sb.set_border_width_all(2)
	sb.content_margin_left = 34
	sb.content_margin_right = 34
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	panel.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 40)
	panel.add_child(h)
	var table := Control.new()
	table.custom_minimum_size = Vector2(360, 196)
	table.clip_contents = true
	table.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	table.draw.connect(func(): _draw_cue_preview(table, k))
	h.add_child(table)
	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 6)
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(info)
	var owned: bool = Shop.owns_cue(id) or (App.LOCAL_BUILD and App.unlock_all)
	var price_word := ""
	if k.price == "": price_word = "Free"
	elif owned: price_word = "Owned"
	elif Shop.iap_enabled and Shop.CUE_PRODUCT.has(id): price_word = Shop.price_of(Shop.CUE_PRODUCT[id])
	info.add_child(UI.label(k.name + (" · " + price_word if price_word != "" else ""), 34, UI.TEXT, true, HORIZONTAL_ALIGNMENT_LEFT))
	info.add_child(UI.label("Aim %d of %d · %s object-ball line towards the pocket" % [k.aim + 1, App.OBJECT_LINE_CM.size(), App.GUIDE_WORD[k.aim].to_lower()], 23, UI.TEXT, false, HORIZONTAL_ALIGNMENT_LEFT))
	if not _cue_usable(id):
		var how: String = {"Buy or watch an ad": "Buy to keep, or watch an ad for one match or practice session.", "Watch an ad for one session": "Watch an ad to use it for one match or practice session."}.get(_cue_get_words(), "")
		if how != "":
			info.add_child(UI.label(how, 20, UI.MINT, false, HORIZONTAL_ALIGNMENT_LEFT))
	var is_max_aim: bool = k.aim >= App.OBJECT_LINE_CM.size() - 1
	var reach_note := "Maximum object-ball aim reach" if is_max_aim else "Dashed line: where Diamond’s object-ball line reaches"
	info.add_child(UI.label(note if note != "" else reach_note, 20, UI.GOLD if note != "" else UI.MUTED, false, HORIZONTAL_ALIGNMENT_LEFT))
	var acts := []
	var in_use: bool = App.launch.get("cue", "oak") == id
	if in_use:
		acts.append(UI.button(_cue_status(id), "gold", 26, 170))   # shows the state; nothing to do
	elif _cue_usable(id):
		var use := UI.button("Use this cue", "go", 26, 220)
		use.pressed.connect(func(): _cue_use(id))
		acts.append(use)
	if not owned and Shop.iap_enabled and Shop.CUE_PRODUCT.has(id):
		var buy := UI.button(("Buy to keep · " if _cue_usable(id) else "Buy · ") + Shop.price_of(Shop.CUE_PRODUCT[id]), "gold", 24, 200)
		buy.pressed.connect(func(): _cue_buy(id))
		acts.append(buy)
	if not _cue_usable(id) and Shop.ads_available():
		var ad := UI.button("▶ Watch an ad · 1 session", "dark", 22, 260)
		ad.pressed.connect(func(): _cue_try_ad(id))
		acts.append(ad)
	if acts.is_empty():
		acts.append(UI.label("Locked", 26, UI.MUTED))
	var act_row := HFlowContainer.new()   # wraps: local prices and the Pro offer can be long
	act_row.add_theme_constant_override("h_separation", 16)
	act_row.add_theme_constant_override("v_separation", 10)
	for a in acts: act_row.add_child(a)
	info.add_child(act_row)
	var home := UI.button("⌂ Home", "dark", 24, 140)
	home.size_flags_vertical = Control.SIZE_SHRINK_END
	home.pressed.connect(_close)
	h.add_child(home)
	return panel

## The 1.0.9 shop preview (app drawCuePreview): a 224×112 cm table, the white aimed at a ball for the top
## corner, this cue's object-ball line solid and Diamond's full reach dashed for comparison.
func _draw_cue_preview(c: Control, k: Dictionary) -> void:
	var W := 224.0
	var H := 112.0
	var pad := 16.0
	var s: float = (c.size.x - 2 * pad) / W
	var R := 2.86 * s
	var P := func(p: Vector2) -> Vector2: return Vector2(pad, pad) + p * s
	var wood := StyleBoxFlat.new()
	wood.bg_color = Color("#4a2a16")
	wood.set_corner_radius_all(16)
	wood.set_border_width_all(2)
	wood.border_color = Color("#b4865877")
	c.draw_style_box(wood, Rect2(Vector2.ZERO, Vector2(c.size.x, H * s + 2 * pad)))
	c.draw_rect(Rect2(P.call(Vector2.ZERO), Vector2(W, H) * s), Color("#2c7a38"))
	c.draw_rect(Rect2(P.call(Vector2.ZERO) + Vector2(2, 2), Vector2(W, H) * s - Vector2(4, 4)), Color(0, 0, 0, 0.3), false, 3.0)
	for pk in [Vector2(0, 0), Vector2(W / 2, 0), Vector2(W, 0), Vector2(0, H), Vector2(W / 2, H), Vector2(W, H)]:
		c.draw_circle(P.call(pk), R * 2.0, Color("#4f5860"))
		c.draw_circle(P.call(pk), R * 1.6, Color("#050607"))
	var cue_b := Vector2(30, 84)
	var obj := Vector2(95, 58)
	var pocket := Vector2(W, 0)
	var on := (pocket - obj).normalized()
	var pd := obj.distance_to(pocket)
	var ghost := obj - on * 2.0 * 2.86
	var mine: float = App.OBJECT_LINE_CM[k.aim]
	var top: float = App.OBJECT_LINE_CM[App.OBJECT_LINE_CM.size() - 1]
	if top > mine:
		c.draw_dashed_line(P.call(obj + on * minf(mine, pd)), P.call(obj + on * minf(top, pd)), Color(1, 1, 1, 0.55), 2.5, 8.0)
	c.draw_line(P.call(cue_b), P.call(ghost), Color("#f2f8fb"), 3.0, true)
	c.draw_circle(P.call(ghost), R, Color("#f2f8fb"), false, 1.5, true)
	c.draw_line(P.call(obj), P.call(obj + on * minf(mine, pd)), Color("#fff0cf"), 3.5, true)
	for b in [[cue_b, Color("#f7f4ea")], [obj, Color("#c62f2f")]]:
		c.draw_circle(P.call(b[0]) + Vector2(1.5, 2), R, Color(0, 0, 0, 0.35))
		c.draw_circle(P.call(b[0]), R, b[1])
	# the cue in use behind the white
	var dir := (ghost - cue_b).normalized()
	var tip: Vector2 = P.call(cue_b) - dir * (R + 4)
	var butt := tip - dir * 160.0
	var shaft: Color = {"oak": Color("#c79a5b"), "carbon": Color("#2b2b2e"), "diamond": Color("#d8dde3")}.get(k.name.to_lower(), Color("#c79a5b"))
	c.draw_line(tip, butt, shaft, 6.0, true)
	c.draw_line(tip - dir * 100.0, butt, shaft.darkened(0.45), 8.0, true)
	c.draw_line(tip, tip - dir * 3.0, Color("#3d6fb0"), 6.0)

func _offline_notice(what: String) -> void:
	_popup = UI.popup(self, "Waiting for connection", 960, _close)
	var msg := UI.label("Your connection is unavailable. Keep the app open while it reconnects, or tap Retry. Your progress is safe.", 25, UI.TEXT, false)
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	msg.custom_minimum_size.x = 860
	_popup.box.add_child(msg)
	var retry := UI.button("Retry", "go", 30, 320)
	retry.pressed.connect(func():
		retry.disabled = true
		Net.probe_online(true)
		await get_tree().create_timer(5.5).timeout
		if not is_instance_valid(retry): return
		retry.disabled = false
		if Net.is_online(): _open(what))
	_popup.box.add_child(retry)
	var poll := Timer.new()
	poll.wait_time = 2.0
	poll.autostart = true
	retry.add_child(poll)
	poll.timeout.connect(func():
		if Net.is_online(): _open(what)
		else: Net.probe_online())

func _game_picker(title: String, vs_cpu: bool) -> void:
	_popup = UI.popup(self, title, 1080, _close)
	var gg := ButtonGroup.new()
	var games := ["eight", "nine", "uk", "snooker"] if vs_cpu else ["eight", "nine", "uk", "snooker", "empty"]
	if not vs_cpu:
		Shop.preload_rewarded()
		_popup.box.add_child(UI.label("Board Games · Free Practice", 26, UI.GOLD, true, HORIZONTAL_ALIGNMENT_LEFT))
	var chips := []
	for g in games:
		var c := UI.chip(App.GAME_NAMES[g], gg, 30)
		c.set_meta("v", g)
		chips.append(c)
	var last: String = App.launch.get("game", "eight")
	chips[maxi(0, games.find(last))].button_pressed = true
	_popup.box.add_child(UI.row(chips, 14))
	var lg := ButtonGroup.new()
	if vs_cpu:
		_popup.box.add_child(UI.divider())
		var levels := ["easy", "medium", "pro"]
		var lchips := []
		for lv in levels:
			var c2 := UI.chip(App.LEVEL_NAMES[lv], lg, 28)
			c2.set_meta("v", lv)
			lchips.append(c2)
		lchips[maxi(0, levels.find(App.launch.get("level", "medium")))].button_pressed = true
		_popup.box.add_child(UI.label("Computer level", 24, UI.MUTED, false))
		_popup.box.add_child(UI.row(lchips, 14))
		_popup.box.add_child(UI.divider())
		_popup.box.add_child(UI.label("Race to 1 · alternating breaks", 24, UI.MUTED, false))
		_popup.box.add_child(UI.divider())
		var cancel := UI.button("Cancel", "dark", 34, 300)
		cancel.pressed.connect(_close)
		var play := UI.button("Play", "go", 34, 300)
		play.pressed.connect(func():
			var g: String = gg.get_pressed_button().get_meta("v")
			var lv: String = lg.get_pressed_button().get_meta("v")
			App.start(g, "cpu", lv))
		_popup.box.add_child(UI.row([cancel, play], 26))
		return
	var note := UI.label("Drag any ball to set up shots · Clear table lets you place any balls and use AI COACH", 23, UI.MUTED, false, HORIZONTAL_ALIGNMENT_LEFT)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_popup.box.add_child(note)
	var play_p := UI.button("Play Practice", "go", 32, 340)
	play_p.pressed.connect(func():
		var g: String = gg.get_pressed_button().get_meta("v")
		App.start(g, "practice", App.launch.get("level", "medium")))
	_popup.box.add_child(UI.row([play_p]))
	_popup.box.add_child(UI.divider())
	# Distinct dedicated row below for COACH Lessons so board games & lessons never mix
	_popup.box.add_child(UI.label("Guided Training · COACH Lessons", 26, UI.GOLD, true, HORIZONTAL_ALIGNMENT_LEFT))
	var lrow := HBoxContainer.new()
	lrow.add_theme_constant_override("separation", 16)
	var ltxt := VBoxContainer.new()
	ltxt.add_theme_constant_override("separation", 2)
	ltxt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ltxt.add_child(UI.label("✦  COACH lessons", 27, UI.GOLD, true, HORIZONTAL_ALIGNMENT_LEFT))
	var can_lessons: bool = Net.is_online() or Shop.has("coach") or Shop.has_all_pro()
	var lsub := UI.label("9 interactive drills · Bank shot, Draw, Follow, Side spin & Position" if can_lessons else "Offline COACH lessons require Cue Lab Pro / AI COACH · connect online for free drills", 22, UI.TEXT, false, HORIZONTAL_ALIGNMENT_LEFT)
	ltxt.add_child(lsub)
	lrow.add_child(ltxt)
	var start_l := UI.button("Start Lessons ›", "gold", 25, 220)
	start_l.disabled = not can_lessons
	start_l.pressed.connect(func():
		if not Net.is_online() and not (Shop.has("coach") or Shop.has_all_pro()):
			Net.toast("Offline COACH lessons require Cue Lab Pro / AI COACH · connect online for free runs")
			return
		App.open_lessons = true
		App.start("eight", "practice", App.launch.get("level", "medium")))
	lrow.add_child(_vcenter(start_l))
	var ls := UI.slab(Color("#12382b"), 24, 3, Color("#081d16"))
	ls.set_border_width_all(2)
	ls.border_color = Color(UI.GOLD, 0.72)
	ls.content_margin_left = 22
	ls.content_margin_right = 18
	ls.content_margin_top = 14
	ls.content_margin_bottom = 14
	var lcard := PanelContainer.new()
	lcard.add_theme_stylebox_override("panel", ls)
	lcard.add_child(lrow)
	lcard.modulate = Color.WHITE if can_lessons else Color(0.58, 0.60, 0.58, 0.52)
	_practice_lessons_card = lcard
	_practice_lessons_btn = start_l
	_practice_lessons_sub = lsub
	_popup.box.add_child(lcard)
	var cancel_p := UI.button("Cancel", "dark", 28, 240)
	cancel_p.pressed.connect(_close)
	_popup.box.add_child(UI.row([cancel_p]))

## Watch (app mmWatch → startWatch): pick a game, then two Professional computer players play a frame.
func _watch() -> void:
	_popup = UI.popup(self, "Watch", 1060, _close)
	var gg := ButtonGroup.new()
	var games := ["eight", "nine", "uk", "snooker"]
	var chips := []
	for g in games:
		var c := UI.chip(App.GAME_NAMES[g], gg, 30)
		c.set_meta("v", g)
		chips.append(c)
	chips[maxi(0, games.find(App.launch.get("game", "eight")))].button_pressed = true
	_popup.box.add_child(UI.row(chips, 14))
	_popup.box.add_child(UI.divider())
	_popup.box.add_child(UI.label("Two Professional computer players · one frame", 24, UI.MUTED, false))
	_popup.box.add_child(UI.divider())
	var cancel := UI.button("Cancel", "dark", 34, 300)
	cancel.pressed.connect(_close)
	var go := UI.button("Watch", "go", 34, 300)
	go.pressed.connect(func(): App.start(gg.get_pressed_button().get_meta("v"), "cpu", "pro", true))
	_popup.box.add_child(UI.row([cancel, go], 26))

# ---------------------------------------------------------------- Tournament (app openTournament / renderBracket)
## No tournament: choose the game and level, Create. A tournament: the bracket of 8 (you and 7 computer
## players), Start / Proceed to <round>; once it is over, New tournament (same game and level).
## Back only before the first round is played. A short ad may come before the final (not with Remove ads).
func _tournament(pick_game := "", pick_level := "") -> void:
	var t = App.progress.get("tournament")
	var ended: bool = t is Dictionary and str(t.status) in ["won", "lost"]
	var reset := func():
		App.progress.tournament = null
		App.save_progress()
	if not (t is Dictionary):
		_popup = UI.popup(self, "Tournament", 1180, _close)
		_popup.box.add_child(UI.label("You and 7 computer players · Quarter-final, Semi-final, Final", 26, UI.MUTED, false))
		var gg := ButtonGroup.new()
		var games := ["eight", "nine", "uk", "snooker"]
		var gchips := []
		for g in games:
			var c := UI.chip(App.GAME_NAMES[g], gg, 30)
			c.set_meta("v", g)
			gchips.append(c)
		gchips[maxi(0, games.find(pick_game if pick_game != "" else App.launch.get("game", "eight")))].button_pressed = true
		_popup.box.add_child(UI.label("Game", 26, UI.TEXT, true, HORIZONTAL_ALIGNMENT_LEFT))
		_popup.box.add_child(UI.row(gchips, 14))
		var lg := ButtonGroup.new()
		var lchips := []
		for l in Progress.LEVELS:
			var c := UI.chip(App.LEVEL_NAMES[l], lg, 30)
			c.set_meta("v", l)
			lchips.append(c)
		lchips[maxi(0, Progress.LEVELS.find(pick_level if pick_level != "" else "easy"))].button_pressed = true
		_popup.box.add_child(UI.label("Level", 26, UI.TEXT, true, HORIZONTAL_ALIGNMENT_LEFT))
		_popup.box.add_child(UI.row(lchips, 14))
		var note := UI.label("Win the cup on Medium or Professional to unlock the Carbon cue for 24 hours.", 23, UI.MUTED, false)
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_popup.box.add_child(note)
		_popup.box.add_child(UI.divider())
		var cancel := UI.button("Cancel", "dark", 34, 300)
		cancel.pressed.connect(_close)
		var create := UI.button("Create", "go", 34, 300)
		create.pressed.connect(func():
			App.progress.tournament = Progress.new_tournament(gg.get_pressed_button().get_meta("v"), lg.get_pressed_button().get_meta("v"),
				App.profile_name if App.profile_name != "" else "You", App.character if App.character != "" else null)
			App.save_progress()
			_close()
			_tournament())
		_popup.box.add_child(UI.row([cancel, create], 26))
		return
	Progress.complete_bracket(t)
	_popup = UI.popup(self, "Tournament", 1620, func():
		if ended:
			reset.call()
		_close())
	var tag := "%s · Level: %s" % [App.GAME_NAMES.get(t.game, t.game), App.LEVEL_NAMES.get(t.level, t.level)]
	if ended:
		tag = ("Tournament champion" if t.status == "won" else "You are out of the tournament") + " · " + tag
	_popup.box.add_child(UI.label(tag, 28, UI.GOLD if t.get("status") == "won" else UI.MUTED, false))
	var br := Bracket.new()
	br.t = t
	br.custom_minimum_size = Vector2(1500, 450)
	_popup.box.add_child(br)
	if not ended and int(t.round) == 2 and not Shop.wallet.get("adsRemoved", false) and Shop.enabled:
		if Shop.wallet.matchesPlayed >= Shop.AD_POLICY.firstFreeMatches and Shop.native != null and Shop.native.has_method("preloadAd"):
			Shop.native.preloadAd("interstitial")
		_popup.box.add_child(UI.label("A short ad may appear before the final.", 22, UI.MUTED, false))
	var row := []
	if int(t.round) == 0 and t.status == "ready" and t.history.is_empty():
		var back := UI.button("Back", "dark", 34, 300)
		back.pressed.connect(func():
			var g: String = t.game
			var l: String = t.level
			reset.call()
			_close()
			_tournament(g, l))
		row.append(back)
	if ended:
		var fresh := UI.button("New tournament", "go", 34, 340)
		fresh.pressed.connect(func():
			App.progress.tournament = Progress.new_tournament(t.game, t.level, App.profile_name if App.profile_name != "" else "You", App.character if App.character != "" else null)
			App.save_progress()
			_close()
			_tournament())
		row.append(fresh)
	else:
		var go := UI.button(("Proceed to " + Progress.ROUNDS[int(t.round)]) if int(t.round) > 0 else "Start", "go", 34, 380)
		go.pressed.connect(func():
			go.disabled = true
			var due := Progress.final_ad_due(t, Shop.wallet.get("adsRemoved", false))
			if int(t.round) == 2:
				t.finalAdHandled = true
				App.save_progress()
			# finalAdHandled (above) is the navigation decision: this final never offers its ad again. Pacing moves
			# only when the ad really shows (Shop._count_display), and the final starts exactly once either way.
			if due and Shop.enabled and Shop.wallet.matchesPlayed >= Shop.AD_POLICY.firstFreeMatches and Shop._now() - int(Shop.wallet.lastAdAt) >= Shop.AD_POLICY.minGapMs and Shop.interstitial(App.start_round, "final"):
				return
			App.start_round())
		row.append(go)
	_popup.box.add_child(UI.row(row, 26))

## The bracket drawn like the app's cup tree: quarter-finals at both edges, the cup in the middle.
class Bracket extends Control:
	var t: Dictionary
	var shown: Array[String] = []   # the words drawn last time, in the player's language (tests/tour_rules_i18n);
	# a new language rebuilds the whole menu (menu._on_setting), so the bracket is drawn again in it
	var _cup: Texture2D = preload("res://core/faceoff.gd").trophy()   # kept here: a texture loaded inside _draw is freed before it is drawn
	const POS := [[[7, [22, 44, 66, 88]], [93, [22, 44, 66, 88]]], [[22, [33, 77]], [78, [33, 77]]], [[36, [55]], [64, [55]]]]
	func _winners(stage: int) -> Array:
		return t.history[stage].winners if t.history.size() > stage else []
	func _pt(x: float, y: float) -> Vector2:
		return Vector2(x / 100.0 * size.x, y / 100.0 * size.y)
	# every face drawn is kept here too: a face loaded inside _draw and held only there was freed before the frame
	# drew it, so each player showed as a white square (owner 2026-12-23)
	var _faces := {}
	func _avatar(name: String) -> Texture2D:
		if not _faces.has(name):
			_faces[name] = _face(name)
		return _faces[name]
	func _face(name: String) -> Texture2D:
		var FO := preload("res://core/faceoff.gd")
		var AVS := preload("res://core/avatars.gd")
		if name == str(t.get("entrants", t.players)[0]):
			if App.character != "":
				var h: Texture2D = FO.head(App.character)
				if h != null:
					return h
			return AVS.texture(App.profile_avatar, 96)
		var meta = Progress.opponent_meta(name)
		if meta != null and str(meta.get("character", "")) != "":
			var h2: Texture2D = FO.head(str(meta.character))
			if h2 != null:
				return h2
		return AVS.texture(meta.avatar if meta != null else "p2", 96)
	## A word of the bracket drawn in the player's language (draw_string shows text as given: labels translate
	## themselves, drawn text does not).
	func _say(font: Font, at: Vector2, text: String, width: float, size: int, col: Color) -> void:
		var shown_text := atr(text)   # as a Label translates (its auto-translate mode honoured)
		shown.append(shown_text)
		draw_string(font, at, shown_text, HORIZONTAL_ALIGNMENT_CENTER, width, size, col)
	func _draw() -> void:
		shown.clear()
		var stages: Array = Progress.bracket_stages(t)
		var font := UI.bold()
		var gold := Color("#d9c498")
		var dim := Color(1, 1, 1, 0.25)
		var r := 26.0
		var nodes := []
		for stage in 3:
			for side in 2:
				var pos: Array = POS[stage][side]
				var x: float = pos[0]
				var ys: Array = pos[1]
				_say(font, _pt(x, 4) + Vector2(-110, 10), Progress.ROUNDS[stage], 220, 22, UI.MUTED)
				for i in ys.size():
					var index: int = side * ys.size() + i
					var name: String = str(stages[stage][index]) if stages[stage].size() > index else ""
					var wl: Array = _winners(stage)
					var winner: String = str(wl[index / 2]) if wl.size() > index / 2 else ""
					var won := name != "" and name == winner
					var lost := name != "" and winner != "" and not won
					var y: float = ys[i]
					var sx: float = x + (-5 if side else 5)
					var tx: float
					var ty: float
					if stage < 2:
						var tgt: Array = POS[stage + 1][side]
						tx = tgt[0] + (5 if side else -5)
						ty = tgt[1][i / 2]
					else:
						tx = 55 if side else 45
						ty = 55
					var mx := (sx + tx) / 2
					var col := gold if won else dim
					draw_polyline(PackedVector2Array([_pt(sx, y), _pt(mx, y), _pt(mx, ty), _pt(tx, ty)]), col, 4.0 if won else 2.5, true)
					nodes.append([name, _pt(x, y), won, lost])
		var champ: String = str(_winners(2)[0]) if _winners(2).size() > 0 else ""
		for n in nodes:
			_node(n[0], n[1], n[2], n[3], r, font)
		# the cup in the middle
		var c := _pt(50, 55)
		var tro := _cup
		if tro != null:
			var h := 120.0
			var w: float = h * tro.get_width() / tro.get_height()
			draw_texture_rect(tro, Rect2(c + Vector2(-w / 2, -h - 30), Vector2(w, h)), false, Color.WHITE if champ != "" else Color(1, 1, 1, 0.55))
		_say(font, c + Vector2(-150, -10), "CHAMPION" if champ != "" else "THE CUP", 300, 26, gold)
		if champ != "":
			_node(champ, c + Vector2(0, 50), true, false, r, font)
		else:
			draw_circle(c + Vector2(0, 50), r, Color(0, 0, 0, 0.3))
			draw_string(font, c + Vector2(-r, 60), "?", HORIZONTAL_ALIGNMENT_CENTER, r * 2, 30, UI.MUTED)
			_say(font, c + Vector2(-150, 50 + r + 28), "Winner", 300, 22, UI.MUTED)
	func _node(name: String, p: Vector2, won: bool, lost: bool, r: float, font: Font) -> void:
		var ring := Color("#d9c498") if won else (Color(1, 1, 1, 0.2) if lost else Color(1, 1, 1, 0.5))
		draw_circle(p, r + 5, ring)
		if name == "":
			draw_circle(p, r, Color("#123528"))
			draw_string(font, p + Vector2(-r, 10), "?", HORIZONTAL_ALIGNMENT_CENTER, r * 2, 28, UI.MUTED)
			_say(font, p + Vector2(-110, r + 24), "TBD", 220, 18, UI.MUTED)
			return
		var tex := _avatar(name)
		draw_texture_rect(tex, Rect2(p - Vector2(r, r), Vector2(r, r) * 2), false, Color(1, 1, 1, 0.45) if lost else Color.WHITE)
		var me := name == str(t.get("entrants", t.players)[0])
		# names stay as they are; only the stand-in "You" (no username yet) is a word in the player's language
		var shown_name: String = atr(name) if me and name == "You" else name
		if me and name == "You":
			shown.append(shown_name)
		draw_string(font, p + Vector2(-110, r + 24), shown_name, HORIZONTAL_ALIGNMENT_CENTER, 220, 19, Color("#d9c498") if me else (Color(1, 1, 1, 0.45) if lost else UI.TEXT))
		if won:
			draw_circle(p + Vector2(r * .75, -r * .75), 13, Color("#2e8b57"))
			draw_string(font, p + Vector2(r * .75 - 13, -r * .75 + 8), "✓", HORIZONTAL_ALIGNMENT_CENTER, 26, 18, Color.WHITE)

## Rules (app #mmPageRules): each game in plain words with an example, as in the app.
const RULES := [
	["8-ball", [
		["The balls", "Balls 1 to 7 are solids (one colour). Balls 9 to 15 are stripes (white with a coloured band). The 8 is the black ball."],
		["Break", "Place the white ball behind the line, then hit the pack. The break must pot a ball or knock at least 4 balls into a cushion."],
		["Your balls", "After the break, the first player to pot a ball gets that kind. Example: you pot the 3, so solids are yours and stripes are your opponent's."],
		["Every shot", "The white must hit one of your balls first (before solids and stripes are decided, any ball except the 8). Then a ball must go in, or any ball must touch a cushion."],
		["Fouls", "Hitting the wrong ball first, potting the white or hitting nothing. After a normal foul, your opponent gets ball in hand anywhere on the table. A foul on the break may restrict placement behind the line. After an illegal break, this app gives the incoming player the table as it lies."],
		["Winning", "Pot all your balls, then pot the 8. Pot the 8 too early, or pot the white along with the 8, and you lose. If the 8 goes in on the break, it is put back on the table."]]],
	["UK 8-ball", [
		["The balls", "7 reds, 7 yellows and the black. It is played like 8-ball: reds and yellows take the place of solids and stripes."],
		["Every shot, fouls and winning", "The same as 8-ball. Pot all your colour, then the black."]]],
	["9-ball", [
		["Every shot", "The white must first hit the lowest number on the table. Example: if 3, 5 and 9 are left, hit the 3 first."],
		["Winning", "Pot the 9. It can go in at any time, even off another ball. Example: hit the 3 first and it knocks the 9 in: you win."],
		["Push out", "On the shot just after the break, you may tap the white to a better spot instead. Your opponent then chooses whether to play from there or make you play."],
		["Fouls", "Your opponent gets ball in hand. Three fouls in a row lose the game."]]],
	["Snooker", [
		["Points", "Red 1, yellow 2, green 3, brown 4, blue 5, pink 6, black 7."],
		["Order", "Pot a red, then a colour of your choice (the first colour you hit counts as your choice), then a red again, and so on. A potted colour comes back to its spot while reds are left."],
		["The end", "When the reds are gone, pot the colours in order: yellow, green, brown, blue, pink, black."],
		["Fouls", "Hitting the wrong ball first, potting the white or hitting nothing. Your opponent gets at least 4 points, or more if a higher ball was involved. Example: hitting the pink when a red was on gives 6."],
		["After a foul", "The other player can play from where the balls are, or make the fouler play again. After a miss they can also have the balls put back."],
		["White in a pocket", "The next player places it in the D, the half circle at the end of the table. A cushion does not need to be touched in snooker."]]]]

func _rules() -> void:
	_popup = UI.popup(self, "Rules", 1500, _close)
	var gg := ButtonGroup.new()
	var chips := []
	for i in RULES.size():
		var c := UI.chip(RULES[i][0], gg, 28)
		c.set_meta("v", i)
		chips.append(c)
	_popup.box.add_child(UI.row(chips, 14))
	var dyn := VBoxContainer.new()
	dyn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_popup.box.add_child(dyn)
	var foot := UI.label("The game calls fouls for you. Jump shots are not part of this game.", 24, UI.MUTED, false)
	_popup.box.add_child(foot)
	var show := func(i: int):
		for k in dyn.get_children():
			k.queue_free()
		var rows := _fr_scroll(dyn)
		# Arabic reads from the right: headings and text start at the right edge (phone 2026-12-19: they sat on the left)
		var side := HORIZONTAL_ALIGNMENT_RIGHT if App.I18n.rtl() else HORIZONTAL_ALIGNMENT_LEFT
		for item in RULES[i][1]:
			var head := UI.label(item[0], 29, UI.GOLD, true, side)
			var body := UI.label(item[1], 26, UI.TEXT, false, side)
			body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			body.custom_minimum_size.x = 1300
			rows.add_child(head)
			rows.add_child(body)
	for c in chips:
		c.pressed.connect(func(): show.call(c.get_meta("v")))
	var start: int = {"eight": 0, "uk": 1, "nine": 2, "snooker": 3}.get(App.launch.get("game", "eight"), 0)
	chips[start].button_pressed = true
	show.call(start)

static var _reopen_settings := false   # the menu was rebuilt for a new language: Settings comes back up

func _settings() -> void:
	_popup = preload("res://scenes/ui/settings.gd").open(self, _close, _on_setting, func():
		_close()
		_cue_shop(), false, func(): _profile(false))

## A new language: build the menu again so every word, and the size each one was fitted to, is in that language.
func _on_setting(key: String) -> void:
	if key == "language" and is_inside_tree():
		_reopen_settings = true
		get_tree().reload_current_scene.call_deferred()

## Player profile (scenes/ui/profile.gd), also opened from Settings.
func _profile(editing := false) -> void:
	_close()
	_popup = preload("res://scenes/ui/profile.gd").open(self, _close, _profile, editing)

# ---------------------------------------------------------------- Store (app #mmPageStore, renderStore)
var _feat_tag: Label
var _feat_name: Label
var _feat_sub: Label
var _feat_panel: PanelContainer
var _feat_rail_x := 1720.0

func _refresh_featured() -> void:
	if _feat_tag == null or not is_instance_valid(_feat_tag):
		return
	var owned := Shop.has("coach")
	_feat_tag.text = "✦ AI COACH · UNLOCKED" if owned else "✦ FEATURED · AI COACH"
	_feat_name.text = "AI COACH · Unlimited" if owned else ("AI COACH · " + Shop.price_of("ai_coach") if Shop.iap_enabled else "AI COACH")
	_feat_sub.text = "Live shot plans, spin & bank lessons"
	if _feat_panel != null and is_instance_valid(_feat_panel):
		_feat_panel.reset_size()
		# centred on the screen like the streak banner above it (user 2026-12-15), never under the right rail
		var vp_w := get_viewport_rect().size.x
		var x := (vp_w - _feat_panel.size.x) * 0.5
		x = minf(x, _feat_rail_x - 24.0 - _feat_panel.size.x)
		_feat_panel.position = Vector2(maxf(36.0, x), 680)

func _exit_tree() -> void:
	if Net.online_changed.is_connected(_apply_online_state):
		Net.online_changed.disconnect(_apply_online_state)
	if Shop.changed.is_connected(_refresh_featured):
		Shop.changed.disconnect(_refresh_featured)
	if Shop.purchase_done.is_connected(_on_purchase):
		Shop.purchase_done.disconnect(_on_purchase)
	if Shop.restore_done.is_connected(_on_restore):
		Shop.restore_done.disconnect(_on_restore)
	if Shop.changed.is_connected(_on_shop_changed):
		Shop.changed.disconnect(_on_shop_changed)
	if _fr_note is Callable and _fr_note.is_valid() and Net.note_changed.is_connected(_fr_note):
		Net.note_changed.disconnect(_fr_note)
	if _fr_render is Callable and _fr_render.is_valid() and Net.friends_changed.is_connected(_fr_render):
		Net.friends_changed.disconnect(_fr_render)
var _last_purchase_note := ""
var _purchase_cb := Callable()

## While a store pop-up is open, a purchase result (or new prices) redraws it with the result line.
func _watch_purchases(redraw: Callable) -> void:
	_purchase_cb = redraw
	if not Shop.purchase_done.is_connected(_on_purchase):
		Shop.purchase_done.connect(_on_purchase)
	if not Shop.restore_done.is_connected(_on_restore):
		Shop.restore_done.connect(_on_restore)
	if not Shop.changed.is_connected(_on_shop_changed):
		Shop.changed.connect(_on_shop_changed)

func _on_restore(_st: String, msg: String) -> void:
	_on_purchase("", "", msg)

func _on_shop_changed() -> void:
	if _popup != null and _purchase_cb.is_valid():
		var cb := _purchase_cb
		_close()
		cb.call()

func _on_purchase(_id: String, _state: String, msg: String) -> void:
	_last_purchase_note = msg
	if _popup != null and _purchase_cb.is_valid():
		var cb := _purchase_cb
		_close()
		cb.call()
	_last_purchase_note = ""

func _pro_text() -> String:
	var id := Shop.pro_product()
	var d := Shop.launch_days_left()
	# "one-time" by the price and no "week" (a 1-star review, Arabic, 2026-12-15, read "launch week" as a weekly charge)
	var once := "%s one-time" % Shop.price_of(id)
	return (("Cue Lab Pro · everything · %s · launch price, 1 day left" % once) if d == 1 else ("Cue Lab Pro · everything · %s · launch price, %d days left" % [once, d])) if id == "cue_lab_pro_launch" else "Cue Lab Pro · everything · " + once

## Store icons (app STORE_ICONS), drawn white then tinted.
const STORE_ICONS := {
	"pro": '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M4 17 2.5 8l5.5 3.5L12 5l4 6.5L21.5 8 20 17Z" fill="#fff"/><rect x="4" y="18.5" width="16" height="2.2" rx="1.1" fill="#fff"/></svg>',
	"ads": '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><circle cx="12" cy="12" r="9" fill="none" stroke="#fff" stroke-width="2"/><path d="M6.2 6.2 17.8 17.8" stroke="#fff" stroke-width="2" stroke-linecap="round"/></svg>',
	"pack": '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M3 16 11 6l5 6 5-6" fill="none" stroke="#fff" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"/><circle cx="19" cy="17" r="3" fill="none" stroke="#fff" stroke-width="2"/></svg>',
	"bank": '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M4 18 12 6l8 12" fill="none" stroke="#fff" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"/><circle cx="12" cy="6" r="2.4" fill="#fff"/></svg>',
	"tcp": '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><circle cx="12" cy="12" r="7.5" fill="none" stroke="#fff" stroke-width="2"/><circle cx="12" cy="12" r="2.2" fill="#fff"/><path d="M12 2v3M12 19v3M2 12h3M19 12h3" stroke="#fff" stroke-width="2" stroke-linecap="round"/></svg>',
}

static func _svg_icon(key: String, px: int, col: Color) -> TextureRect:
	var img := Image.new()
	img.load_svg_from_string(STORE_ICONS[key], px / 24.0)
	var t := TextureRect.new()
	t.texture = ImageTexture.create_from_image(img)
	t.custom_minimum_size = Vector2(px, px)
	t.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	t.modulate = col
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t

## A round badge holding an icon (the item rows and the Pro crown).
static func _icon_disc(key: String, d: int, bg: Color, fg: Color) -> Control:
	var c := CenterContainer.new()
	c.custom_minimum_size = Vector2(d, d)
	var disc := Panel.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(d / 2)
	disc.add_theme_stylebox_override("panel", sb)
	disc.custom_minimum_size = Vector2(d, d)
	disc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.add_child(disc)
	var ic := _svg_icon(key, int(d * .56), fg)
	c.add_child(ic)
	return c

## app #mmPageStore: a featured Cue Lab Pro panel on the left (everything included, launch price), the single items
## as a list on the right, Restore / Browse cues / Privacy choices underneath. Prices from Google Play.
func _store(note := "") -> void:
	_close()
	_popup = UI.popup(self, "Store", 1720, _close)
	var box: VBoxContainer = _popup.box
	box.add_theme_constant_override("separation", 12)
	var all_pro := Shop.has_all_pro()
	var pro_id := Shop.pro_product()
	var days := Shop.launch_days_left()
	var launch := pro_id == "cue_lab_pro_launch" and not all_pro
	var note_l := UI.label(note, 22, UI.GOLD, false)
	note_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if App.LOCAL_BUILD and App.unlock_all and note == "":
		note_l.text = "Test build: \"Unlock all cues\" is on in Settings, so everything already works. Turn it off to try the store."
	note_l.visible = note_l.text != ""
	box.add_child(note_l)
	var buy := func(id: String):
		var msg := Shop.buy(id)
		if msg != "":
			note_l.text = msg
			note_l.visible = true
	# ---- left: VIP Cue Lab Pro Spotlight Card (warm dark gold theme)
	var hero := VBoxContainer.new()
	hero.add_theme_constant_override("separation", 10)
	var badge_text := (("LAST CHANCE · 1 DAY LEFT" if days == 1 else "LAST CHANCE · %d DAYS LEFT" % days) if days <= 2 else "50%% OFF · LAUNCH OFFER · %d DAYS LEFT" % days) if launch else ("YOU HAVE EVERYTHING" if all_pro else "BEST VALUE · ALL-IN-ONE")
	var badge := UI.shell(UI.label(badge_text, 21, Color("#2a1c06")), UI.GOLD, 14, 14, 4)
	badge.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	hero.add_child(badge)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	head.add_child(_icon_disc("pro", 82, Color("#4a370f"), UI.GOLD))
	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", 2)
	hv.add_child(UI.label("Cue Lab Pro", 44, UI.GOLD, true, HORIZONTAL_ALIGNMENT_LEFT))
	hv.add_child(UI.label("Every tool, every cue, zero ads", 24, Color("#e8dfd0"), false, HORIZONTAL_ALIGNMENT_LEFT))
	head.add_child(hv)
	hero.add_child(head)
	hero.add_child(UI.divider())
	var checks := VBoxContainer.new()
	checks.add_theme_constant_override("separation", 6)
	for line in [["coach", "Unlimited AI COACH (online & offline Practice)"], ["ads", "No ads between games — forever"], ["bank", "3-cushion Bank Guide in every game"], ["carbon", "Carbon & Diamond pro cues unlocked"]]:
		var r := HBoxContainer.new()
		r.add_theme_constant_override("separation", 10)
		var have := Shop.has(line[0])
		r.add_child(UI.label("✦", 24, UI.GOLD))
		r.add_child(UI.label(line[1] + (" · owned" if have and not all_pro else ""), 24, UI.TEXT, false, HORIZONTAL_ALIGNMENT_LEFT))
		checks.add_child(r)
	hero.add_child(checks)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hero.add_child(spacer)
	var price_row := HBoxContainer.new()
	price_row.add_theme_constant_override("separation", 14)
	if all_pro:
		price_row.add_child(UI.label("Owned ✓", 42, UI.MINT, true, HORIZONTAL_ALIGNMENT_LEFT))
	else:
		price_row.add_child(UI.label(Shop.price_of(pro_id), 52, UI.GOLD, true, HORIZONTAL_ALIGNMENT_LEFT))
		if launch:
			var was := RichTextLabel.new()
			was.bbcode_enabled = true
			was.fit_content = true
			was.scroll_active = false
			was.autowrap_mode = TextServer.AUTOWRAP_OFF
			was.custom_minimum_size = Vector2(104, 0)
			was.add_theme_font_size_override("normal_font_size", 26)
			was.add_theme_color_override("default_color", UI.MUTED)
			was.text = "[s]%s[/s]" % Shop.price_of("cue_lab_pro")
			price_row.add_child(_vcenter(was))
			price_row.add_child(_vcenter(UI.label("Half price", 24, UI.MINT, false)))
	hero.add_child(price_row)
	if not all_pro:
		hero.add_child(UI.label("One-time payment, no subscription", 22, Color("#e8dfd0"), false, HORIZONTAL_ALIGNMENT_LEFT))
	if not all_pro:
		var cta := UI.button("Unlock Cue Lab Pro  ·  " + Shop.price_of(pro_id), "gold", 30)
		cta.custom_minimum_size = Vector2(0, 78)
		cta.pressed.connect(buy.bind(pro_id))
		hero.add_child(cta)
	var hero_box := PanelContainer.new()
	var hs := UI.slab(Color("#252312"), 34, 6, Color("#121007"))
	hs.border_color = UI.GOLD
	hs.set_border_width_all(3)
	hs.border_width_bottom = 7
	hs.shadow_size = 26
	hs.shadow_color = Color(1.0, 0.84, 0.42, 0.25)
	hs.content_margin_left = 30
	hs.content_margin_right = 30
	hs.content_margin_top = 22
	hs.content_margin_bottom = 22
	hero_box.add_theme_stylebox_override("panel", hs)
	hero_box.custom_minimum_size = Vector2(650, 0)
	hero_box.add_child(hero)
	# ---- right: 2-Column Visual Game Store Card Grid (AI COACH + Remove Ads, Training Pack banner, Bank + TCP)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 12)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var make_tile_card := func(pid: String, icon_key: String, title_txt: String, sub_txt: String, owned: bool, pill_txt := "", accent := Color("#2a5e4b")) -> PanelContainer:
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 8)
		var top_r := HBoxContainer.new()
		top_r.add_theme_constant_override("separation", 12)
		top_r.add_child(_icon_disc(icon_key, 52, Color("#0f2e23"), UI.GOLD if pill_txt != "" else UI.MINT))
		var tv := VBoxContainer.new()
		tv.add_theme_constant_override("separation", 2)
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var tr := HBoxContainer.new()
		tr.add_theme_constant_override("separation", 8)
		tr.add_child(UI.label(title_txt, 28, UI.TEXT, true, HORIZONTAL_ALIGNMENT_LEFT))
		if pill_txt != "" and not owned:
			tr.add_child(_vcenter(UI.shell(UI.label(pill_txt, 18, Color("#2a1c06")), UI.GOLD, 10, 10, 3)))
		tv.add_child(tr)
		var sl := UI.label(sub_txt, 22, UI.MUTED, false, HORIZONTAL_ALIGNMENT_LEFT)
		sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tv.add_child(sl)
		top_r.add_child(tv)
		v.add_child(top_r)
		var btn: Control
		if owned:
			btn = UI.label("Owned ✓", 26, UI.MINT)
		else:
			# a price is a live button: green like the Bank guide's, never the grey that looks switched off (phone 2026-12-19, F18)
			btn = UI.button(Shop.price_of(pid), "gold" if pill_txt != "" else "go", 27)
			btn.custom_minimum_size = Vector2(0, 54)
			btn.pressed.connect(buy.bind(pid))
		v.add_child(btn)
		var cs := UI.slab(Color("#133529"), 24, 4, Color("#091c15"))
		cs.set_border_width_all(2)
		cs.border_color = accent
		cs.content_margin_left = 18
		cs.content_margin_right = 18
		cs.content_margin_top = 14
		cs.content_margin_bottom = 14
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", cs)
		card.add_child(v)
		return card
	# Row 1: AI COACH ($3.99) + Remove Ads ($4.99)
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 12)
	row1.add_child(make_tile_card.call("ai_coach", "pro", "AI COACH", "Unlimited shot plans · works offline in Practice", Shop.has("coach"), "POPULAR", Color(UI.GOLD, 0.55)))
	row1.add_child(make_tile_card.call("remove_ads", "ads", "Remove ads", "No ads between games forever", bool(Shop.wallet.adsRemoved), "", Color("#2a5e4b")))
	list.add_child(row1)
	# Row 2: Bank Guide Featured Banner (TCP removed from Store — handled inside Coach Lessons)
	var bank_owned := Shop.has("bank")
	var brow := HBoxContainer.new()
	brow.add_theme_constant_override("separation", 16)
	brow.add_child(_icon_disc("bank", 56, Color("#0f2e23"), UI.MINT))
	var btv := VBoxContainer.new()
	btv.add_theme_constant_override("separation", 2)
	btv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btv.add_child(UI.label("Bank guide", 29, UI.TEXT, true, HORIZONTAL_ALIGNMENT_LEFT))
	btv.add_child(UI.label("3-cushion rail aim & pocket window in every game", 22, UI.MUTED, false, HORIZONTAL_ALIGNMENT_LEFT))
	btv.alignment = BoxContainer.ALIGNMENT_CENTER
	brow.add_child(btv)
	var bb: Control = UI.label("Owned ✓", 26, UI.MINT) if bank_owned else UI.button(Shop.price_of("bank_guide"), "go", 27, 185)
	if not bank_owned:
		(bb as Button).pressed.connect(buy.bind("bank_guide"))
	brow.add_child(_vcenter(bb))
	var bcs := UI.slab(Color("#154233"), 24, 4, Color("#0a2119"))
	bcs.set_border_width_all(2)
	bcs.border_color = Color(UI.MINT, 0.55)
	bcs.content_margin_left = 18
	bcs.content_margin_right = 18
	bcs.content_margin_top = 14
	bcs.content_margin_bottom = 14
	var bcard := PanelContainer.new()
	bcard.add_theme_stylebox_override("panel", bcs)
	bcard.add_child(brow)
	list.add_child(bcard)
	var foot := []
	var cues := UI.button("Browse cues ›", "dark", 25)
	cues.pressed.connect(_open.bind("shop"))
	foot.append(cues)
	var rest := UI.button("Restore purchases", "dark", 25)
	rest.pressed.connect(func():
		note_l.text = Shop.restore()
		note_l.visible = true)
	foot.append(rest)
	if Shop.privacy_required():
		var priv := UI.button("Privacy choices", "dark", 25)
		priv.pressed.connect(Shop.show_privacy_options)
		foot.append(priv)
	var fr := UI.row(foot, 14)
	fr.alignment = BoxContainer.ALIGNMENT_END
	list.add_child(fr)
	var main := HBoxContainer.new()
	main.add_theme_constant_override("separation", 22)
	main.add_child(hero_box)
	main.add_child(list)
	box.add_child(main)
	box.add_child(UI.label("Prices are set by %s in your currency. One-time purchases: no subscription, no pay-to-win coins." % Shop.STORE_NAME, 21, UI.MUTED, false))
	_watch_purchases(func(): _store(_last_purchase_note))

func _streaks() -> void:
	_close()
	# a Carbon claim changes the Win-5 card, so the menu is rebuilt after one
	_popup = preload("res://scenes/ui/streaks.gd").open(self, _close, func(): get_tree().reload_current_scene())

## Phone Back: close the pop-up, or leave the app from the home menu.
## The phone's Back (App passes it here). Only here: the menu also answering it itself closed the pop-up and then,
## finding nothing open, quit the app (every menu pop-up since 2026-12-12; found 2026-12-16).
func back() -> void:
	if _update_required:
		return   # this version must update: Back leaves the card up
	if _popup != null:
		if _update_snooze_version != "":
			Updates.snooze(_update_snooze_version)
		_close()
	else:
		get_tree().quit()

func _unhandled_input(e: InputEvent) -> void:
	# Phone back button closes a pop-up first.
	if e.is_action_pressed("ui_cancel") and _popup != null:
		if _update_required:
			get_viewport().set_input_as_handled()
			return
		if _update_snooze_version != "":
			Updates.snooze(_update_snooze_version)
		_close()
		get_viewport().set_input_as_handled()

# ---------------------------------------------------------------- drawn pieces
## Raised rounded tile (the app's straight shape). Gold for the main action.
class Tile extends Control:
	signal pressed
	var title := ""
	var sub := ""
	var gold := false
	var prop: Control
	var prop_base_y := 0.0
	var _down := false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		var shown_title := tr(title)   # measured in the player's language; the label itself translates "title" once
		var t := UI.label(title, 40, Color("#2a1c06") if gold else UI.TEXT)
		var fs := 40
		while fs > 26 and UI.bold().get_string_size(shown_title, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > size.x - 44:
			fs -= 2
		t.add_theme_font_size_override("font_size", fs)
		t.set_meta("title", true)
		t.position = Vector2(0, 52)
		t.size = Vector2(size.x, 50)
		add_child(t)
		var s := UI.label(sub, 22, Color("#5a4214") if gold else Color("#dfe7df"))
		s.position = Vector2(0, 100)
		s.size = Vector2(size.x, 30)
		add_child(s)

	## Straight rounded tile, the app's own shape (not leaning), raised on a lip.
	func _face(dy: float) -> PackedVector2Array:
		var w := size.x
		var h := size.y
		var r := 26.0
		var pts := PackedVector2Array()
		var corners := [Vector2(w - r, r), Vector2(w - r, h - r), Vector2(r, h - r), Vector2(r, r)]
		for k in 4:
			for i in 9:
				var a := -PI / 2 + (k + i / 8.0) * PI / 2
				pts.append(corners[k] + Vector2(cos(a), sin(a)) * r + Vector2(0, dy))
		return pts

	func _draw() -> void:
		var push := 5.0 if _down else 0.0
		var lip := 4.0 if _down else 10.0
		var top := Color("#f0d48a") if gold else Color("#21543f")
		var bottom := Color("#cfa553") if gold else Color("#163d2e")
		var edge := Color("#8f6b26") if gold else Color("#0c261c")
		draw_colored_polygon(_face(lip + 12), Color(0, 0, 0, 0.35))
		draw_colored_polygon(_face(push + lip), edge)
		var f := _face(push)
		var cols := PackedColorArray()
		for v in f:
			cols.append(top.lerp(bottom, clampf((v.y - push) / size.y, 0, 1)))
		draw_polygon(f, cols)
		var hi := PackedVector2Array()
		for i in range(27, 36):
			hi.append(f[i])
		for i in range(0, 9):
			hi.append(f[i])
		draw_polyline(hi, Color(1, 1, 1, 0.28 if gold else 0.12), 2.0, true)
		for c in get_children():
			if c is Label:
				c.position.y = (52.0 if c.has_meta("title") else 100.0) + push

	static func _offset(p: PackedVector2Array, d: Vector2) -> PackedVector2Array:
		var o := PackedVector2Array()
		for v in p:
			o.append(v + d)
		return o

	func _gui_input(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed:
				_down = true
			elif _down:
				_down = false
				pressed.emit()
			queue_redraw()
			if prop != null:
				prop.position.y = prop_base_y + (5.0 if _down else 0.0)
		elif e is InputEventScreenDrag or (e is InputEventMouseMotion and _down and not Rect2(Vector2.ZERO, size).has_point(e.position)):
			if _down and not Rect2(Vector2.ZERO, size).has_point(e.position):
				_down = false
				if prop != null:
					prop.position.y = prop_base_y
				queue_redraw()

## Soft additive light cones under the three lamps and the two wall sconces of menu.jpg.
class Rays extends Control:
	var _t := 0.0
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var m := CanvasItemMaterial.new()
		m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		material = m
	func _process(dt: float) -> void:
		_t += dt
		queue_redraw()
	func _draw() -> void:
		var s := size
		# menu.jpg is 1600 x 900 shown "cover": map image coordinates to the screen.
		var k := maxf(s.x / 1600.0, s.y / 900.0)
		var off := (s - Vector2(1600, 900) * k) / 2
		for lamp in [[527.0, 128.0, 1.0], [801.0, 128.0, 1.0], [1075.0, 128.0, 1.0]]:
			var c: Vector2 = off + Vector2(lamp[0], lamp[1]) * k
			var flick := 0.9 + 0.1 * sin(_t * 1.3 + lamp[0])
			var a := 0.13 * flick
			var top_w := 64.0 * k
			var bot_w := 300.0 * k
			var h := 330.0 * k
			draw_polygon(PackedVector2Array([c + Vector2(-top_w, 0), c + Vector2(top_w, 0), c + Vector2(bot_w, h), c + Vector2(-bot_w, h)]),
				PackedColorArray([Color(1, 0.86, 0.55, a), Color(1, 0.86, 0.55, a), Color(1, 0.86, 0.55, 0), Color(1, 0.86, 0.55, 0)]))

## Gentle darkening at the top and bottom so the cards read over the photo.
class Shade extends Control:
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var s := size
		var clear := Color(0, 0.03, 0.02, 0)
		var dark := Color(0, 0.03, 0.02, 0.35)
		draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(s.x, 0), Vector2(s.x, s.y * 0.25), Vector2(0, s.y * 0.25)]), PackedColorArray([dark, dark, clear, clear]))
		draw_polygon(PackedVector2Array([Vector2(0, s.y * 0.75), Vector2(s.x, s.y * 0.75), s, Vector2(0, s.y)]), PackedColorArray([clear, clear, dark, dark]))

class Bars extends Control:
	var filled := 0
	func _draw() -> void:
		var w := (size.x - 4 * 8) / 5.0
		for i in 5:
			draw_rect(Rect2(Vector2(i * (w + 8), 0), Vector2(w, size.y)), UI.GOLD if i < filled else Color(1, 1, 1, 0.22))

## The carbon cue drawn across the Today's cue card.
class CueStroke extends Control:
	func _draw() -> void:
		var a := Vector2(10, size.y - 6)
		var b := Vector2(size.x, 8)
		var d := (b - a).normalized()
		var n := d.orthogonal()
		var L := (b - a).length()
		var segs := [[0.0, 0.42, 4.5, 3.4, Color("#2a2d33")], [0.42, 0.44, 3.4, 3.3, Color("#d6dde4")], [0.44, 0.97, 3.3, 1.8, Color("#4a4f57")], [0.97, 0.99, 1.8, 1.8, Color("#efe9dc")], [0.99, 1.0, 1.8, 1.8, Color("#3a7bd5")]]
		for sgm in segs:
			var p0: Vector2 = a + d * L * sgm[0]
			var p1: Vector2 = a + d * L * sgm[1]
			draw_colored_polygon(PackedVector2Array([p0 + n * sgm[2], p1 + n * sgm[3], p1 - n * sgm[3], p0 - n * sgm[2]]), sgm[4])
		for i in 3:
			var p: Vector2 = a + d * L * (0.47 + i * 0.03)
			draw_line(p + n * 3.4, p - n * 3.4, Color("#e05a5a"), 2.0)

## Simple line icons for the right column and the header pills.
class Icon extends Control:
	var kind := "eye"
	var _face: Texture2D
	var _face_key := "-"
	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func _draw() -> void:
		var s := size.x
		var c := Vector2(s, s) / 2
		var col := UI.TEXT
		var w := maxf(2.0, s * 0.07)
		match kind:
			"eye":
				var pts := PackedVector2Array()
				for i in 33:
					var t := TAU * i / 32.0
					pts.append(c + Vector2(cos(t) * s * 0.45, sin(t) * s * 0.26))
				draw_polyline(pts, col, w, true)
				draw_circle(c, s * 0.13, col)
			"bag":
				draw_rect(Rect2(Vector2(s * 0.18, s * 0.34), Vector2(s * 0.64, s * 0.56)), col, false, w)
				draw_arc(Vector2(c.x, s * 0.34), s * 0.17, PI, TAU, 16, col, w, true)
			"cue":
				var a := Vector2(s * 0.12, s * 0.88)
				var b := Vector2(s * 0.88, s * 0.12)
				draw_line(a, a.lerp(b, 0.42), col, w * 1.9)
				draw_line(a.lerp(b, 0.42), b, col, w * 1.1)
				draw_circle(b, w * 0.75, UI.GOLD)
			"gear":
				var teeth := PackedVector2Array()
				for i in 8:
					for step in 4:
						var t := TAU * (i + step / 4.0) / 8.0
						var radius := s * (.46 if step in [1, 2] else .34)
						teeth.append(c + Vector2.from_angle(t) * radius)
				teeth.append(teeth[0])
				draw_polyline(teeth, col, w, true)
				draw_arc(c, s * 0.14, 0, TAU, 24, col, w, true)
			"play":
				draw_arc(c, s * 0.44, 0, TAU, 32, col, w, true)
				draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.1, -s * 0.17), c + Vector2(s * 0.19, 0), c + Vector2(-s * 0.1, s * 0.17)]), col)
			"coach":
				draw_polyline(PackedVector2Array([Vector2(.1,.15)*s, Vector2(.9,.15)*s, Vector2(.9,.7)*s, Vector2(.4,.7)*s, Vector2(.2,.9)*s, Vector2(.2,.7)*s, Vector2(.1,.7)*s, Vector2(.1,.15)*s]), col, w, true)
				for x in [.3,.5,.7]: draw_circle(Vector2(x,.42)*s, s*.045, UI.GOLD)
			"doc":
				draw_rect(Rect2(Vector2(s * 0.22, s * 0.1), Vector2(s * 0.56, s * 0.8)), col, false, w)
				for i in 3:
					draw_line(Vector2(s * 0.34, s * (0.34 + i * 0.16)), Vector2(s * 0.66, s * (0.34 + i * 0.16)), col, w * 0.8)
			"flame":
				var f := PackedVector2Array()
				for i in 25:
					var t := float(i) / 24.0
					var ang := PI * 2 * t
					var r := s * 0.32 * (1.0 - 0.55 * pow(maxf(0.0, -sin(ang)), 2.0))
					f.append(c + Vector2(cos(ang) * r * 0.9, sin(ang) * r + s * 0.08) + Vector2(0, -s * 0.22 * pow(maxf(0.0, -sin(ang)), 6.0)))
				draw_polyline(f, UI.GOLD, w, true)
			"avatar":
				# the player's own picture: their character's face (kept in _face: one loaded inside _draw and held
				# only there is freed before it is drawn)
				var key := App.character + "|" + App.profile_avatar
				if _face_key != key:
					_face_key = key
					_face = preload("res://scenes/ui/profile.gd").face(96)
				draw_texture_rect(_face, Rect2(Vector2.ZERO, Vector2(s, s)), false)
