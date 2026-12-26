extends RefCounted
## Streaks & trophies (app #progressDialog, progression-view.mjs renderAchievements): this week's streak ring,
## today's matches, the Mon..Sun row, streak stats, the trophy shelf, and the Carbon reward claim.
## Opened by the Streak pill on the home menu (the Profile pill opens the player profile).

const FLAME := Color("#ff9a3c")

static func open(parent: Node, on_close: Callable, reopen: Callable) -> Dictionary:
	var p: Dictionary = App.progress
	var pop := UI.popup(parent, "Streaks & trophies", 920, on_close)
	var box: VBoxContainer = pop.box
	box.add_theme_constant_override("separation", 10)
	var week := Progress.week_activity(p)
	var done := week.filter(func(d): return d.done).size()
	var days := Progress.current_daily(p)
	# left: compact week ring with the daily streak in the middle
	var ring := Ring.new()
	ring.frac = done / 7.0
	ring.custom_minimum_size = Vector2(186, 186)
	var mid := VBoxContainer.new()
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.set_anchors_preset(Control.PRESET_FULL_RECT)
	mid.add_child(UI.label("🔥", 28, FLAME))
	mid.add_child(UI.label("%d-day" % days, 28, UI.TEXT))
	mid.add_child(UI.label("streak · %d/7" % done, 20, UI.MUTED, false))
	ring.add_child(mid)
	# right: today, reward status, the week row
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 8)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_child(UI.label("Today's matches: %d · 1 keeps your streak" % Progress.daily_matches(p), 22, UI.GOLD, true, HORIZONTAL_ALIGNMENT_LEFT))
	var pending := Progress.carbon_pending(p)
	var status := ""
	if Progress.carbon_active(p):
		var hours := ceili((int(p.carbonUntil) - Time.get_unix_time_from_system()) / 3600.0)
		status = "Carbon cue ready · 1 hour remaining" if hours == 1 else "Carbon cue ready · %d hours remaining" % hours
	elif pending > 0:
		status = "You won Carbon for %d h · claim it below" % (24 * pending)
	else:
		status = "Play 1 match a day to keep your streak. Win 5 in a row on Medium, Professional or online to unlock Carbon for 24 h."
	var st := UI.label(status, 22, UI.TEXT, false, HORIZONTAL_ALIGNMENT_LEFT)
	st.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	st.custom_minimum_size.x = 560
	right.add_child(st)
	var row := []
	var names := ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
	for i in 7:
		var d: Dictionary = week[i]
		var cell := VBoxContainer.new()
		cell.add_theme_constant_override("separation", 3)
		var mark := UI.label("✓" if d.done else ("•" if d.today else ""), 20, Color("#0d2a1f") if d.done else UI.GOLD)
		var chip := UI.shell(mark, UI.MINT if d.done else Color("#123126"), 20, 0, 0)
		chip.custom_minimum_size = Vector2(46, 40)
		if d.today and not d.done:
			var sb: StyleBoxFlat = chip.get_theme_stylebox("panel").duplicate()
			sb.border_color = UI.GOLD
			sb.set_border_width_all(2)
			chip.add_theme_stylebox_override("panel", sb)
		cell.add_child(chip)
		cell.add_child(UI.label(names[i], 19, UI.TEXT if d.today else UI.MUTED, d.today))
		row.append(cell)
	right.add_child(UI.row(row, 10))
	box.add_child(UI.row([ring, UI.shell(right, Color("#173f31"), 20, 18, 12)], 18))
	# streak stats
	var stats := []
	for line in [["Winning streak", p.winStreak], ["Best win streak", p.bestWins], ["Best daily streak", ("1 day" if int(p.bestDaily) == 1 else "%d days" % int(p.bestDaily))], ["Tournament titles", Progress.titles_total(p)]]:
		var v := VBoxContainer.new()
		v.add_child(UI.label(str(line[1]), 26, UI.GOLD))
		v.add_child(UI.label(str(line[0]), 20, UI.MUTED, false))
		var c := UI.shell(v, Color("#173f31"), 18, 12, 8)
		c.custom_minimum_size.x = 200
		stats.append(c)
	box.add_child(UI.row(stats, 10))
	# trophy shelf
	box.add_child(UI.label("Trophy shelf", 21, UI.TEXT, true, HORIZONTAL_ALIGNMENT_LEFT))
	var pro_cup := false
	for k in p.titles:
		if (str(k).ends_with(":hard") or str(k).ends_with(":pro")) and int(p.titles[k]) > 0:
			pro_cup = true
	var badges := []
	for b in [["🏆", "First cup", Progress.titles_total(p) > 0], ["🏅", "5-win streak", int(p.bestWins) >= 5], ["🔥", "7-day streak", int(p.bestDaily) >= 7], ["🏆", "Pro champion", pro_cup]]:
		var v := VBoxContainer.new()
		var art := UI.label(b[0] if b[2] else "🔒", 30, UI.TEXT)
		art.modulate = Color(1, 1, 1, 1.0 if b[2] else .55)
		v.add_child(art)
		v.add_child(UI.label(b[1], 21, UI.TEXT if b[2] else UI.MUTED))
		v.add_child(UI.label("Earned" if b[2] else "Locked", 19, UI.MINT if b[2] else UI.MUTED, false))
		var c := UI.shell(v, Color("#1d4a39") if b[2] else Color("#123126"), 18, 12, 8)
		c.custom_minimum_size.x = 200
		badges.append(c)
	box.add_child(UI.row(badges, 14))
	var buttons := []
	var note := UI.label("", 21, UI.GOLD, false)
	var claimable := Progress.carbon_claimable(p)
	if pending > 0 and claimable == 0:
		# 48 h is the most Carbon at once: this reward waits until all of its 24 h fit (no ad for hours that are lost)
		var hours := ceili((Progress.carbon_claim_at(p) - Time.get_unix_time_from_system()) / 3600.0)
		note.text = "Carbon is full (48 h at most). Your reward waits: claim it in %d h, when all 24 h fit." % maxi(1, hours)
	if claimable > 0:
		# app claimCarbon: a rewarded ad unlocks it (none needed when Carbon is already yours or no ads exist); the
		# button says the hours really added
		var needs_ad := not Shop.owns_cue("carbon") and Shop.ads_available()
		if needs_ad:
			Shop.preload_rewarded()   # a cold start has none loaded yet (review R62-6)
		var claim := UI.button(("▶ Watch ad · unlock Carbon %d h" if needs_ad else "Claim Carbon · %d h") % (24 * claimable), "gold", 30)
		var grant := func():
			var ok := App.claim_carbon()
			App.set_cue("carbon")
			reopen.call()
			return ok   # false: the claim did not fit (usage statistics: not credited)
		claim.pressed.connect(func():
			if needs_ad:
				Shop.rewarded_ad(grant, func(m: String): note.text = m, Callable(), "carbon")
			else:
				grant.call())
		buttons.append(claim)
	var ok := UI.button("Done", "go", 32, 280)
	ok.pressed.connect(on_close)
	buttons.append(ok)
	box.add_child(UI.row(buttons, 20))
	box.add_child(note)
	return pop

## The streak ring: a dim full circle and a flame-orange arc for the days played this week.
class Ring extends Control:
	var frac := 0.0
	func _draw() -> void:
		var c := size / 2
		var r := minf(size.x, size.y) / 2 - 12
		draw_arc(c, r, 0, TAU, 96, Color("#123126"), 18, true)
		if frac > 0:
			draw_arc(c, r, -PI / 2, -PI / 2 + TAU * frac, 96, Color("#ff9a3c"), 18, true)
