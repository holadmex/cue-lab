extends Node
## Fix brief 24 Dec §9.3 and review R62-3/R62-6: Carbon holds 48 h at most. A waiting 24 h reward is claimed only
## when all of it fits (with 36 h left it gave 12 h and lost the rest), the streaks screen says when it will fit,
## the menu tile and the result card say it waits instead of "claim", and a claim that needs an ad loads one.

var fails := 0

class FakeAds:
	var preloads := 0
	func preloadAd(_kind: String) -> void:
		preloads += 1
	func showAd(_kind: String) -> bool:
		return false

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func _texts(n: Node, out: Array) -> Array:
	if n is Label or n is Button:
		out.append(str(n.text))
	for c in n.get_children():
		_texts(c, out)
	return out

func _has(n: Node, s: String) -> bool:
	for t in _texts(n, []):
		if s in t:
			return true
	return false

func _ready() -> void:
	var now := 1_800_000_000
	var H := 3600
	# --- the rule
	var p := {"carbonPending": 1, "carbonUntil": now + 36 * H}
	check(Progress.carbon_claimable(p, now) == 0 and not Progress.unlock_carbon(p, now), "36 h left: the 24 h reward does not fit, nothing is claimed")
	check(int(p.carbonPending) == 1 and int(p.carbonUntil) == now + 36 * H, "and it still waits, the time left untouched")
	check(Progress.carbon_claim_at(p, now) == now + 12 * H, "it fits in 12 h (%d h)" % ((Progress.carbon_claim_at(p, now) - now) / H))
	p.carbonUntil = now + 24 * H
	check(Progress.unlock_carbon(p, now) and int(p.carbonUntil) == now + 48 * H and int(p.carbonPending) == 0, "24 h left: all 24 h are added, 48 h in all")
	p = {"carbonPending": 2, "carbonUntil": 0}
	check(Progress.carbon_claimable(p, now) == 2 and Progress.unlock_carbon(p, now) and int(p.carbonUntil) == now + 48 * H, "none left, two waiting: both, 48 h")
	p = {"carbonPending": 2, "carbonUntil": now + 10 * H}
	check(Progress.carbon_claimable(p, now) == 1 and Progress.unlock_carbon(p, now) and int(p.carbonPending) == 1 and int(p.carbonUntil) == now + 34 * H, "10 h left, two waiting: one fits now, one keeps waiting")

	# --- the screens (real time: the rule above with "now")
	var keep_native = Shop.native
	var keep_enabled: bool = Shop.enabled
	var keep_progress: Dictionary = App.progress.duplicate(true)
	var keep_grants = Shop.grants.duplicate(true)
	Shop.grants.erase("carbon")
	var fake := FakeAds.new()
	Shop.native = fake
	Shop.enabled = true
	var t := int(Time.get_unix_time_from_system())
	App.progress.carbonPending = 1
	App.progress.carbonUntil = t + 36 * H
	var Streaks = load("res://scenes/ui/streaks.gd")
	Streaks.open(self, func(): pass, func(): pass)
	await get_tree().process_frame
	check(_has(self, "Carbon is full (48 h at most)") and _has(self, "claim it in 12 h"), "streaks: full, the reward waits and says when (12 h)")
	check(not _has(self, "unlock Carbon"), "streaks: no ad offered for hours that would be lost")
	check(fake.preloads == 0, "streaks: no ad loaded when nothing can be claimed")
	for c in get_children():
		c.queue_free()
	await get_tree().process_frame
	App.progress.carbonUntil = t + 10 * H
	Streaks.open(self, func(): pass, func(): pass)
	await get_tree().process_frame
	check(_has(self, "▶ Watch ad · unlock Carbon 24 h"), "streaks: it fits: the ad unlocks 24 h")
	check(fake.preloads >= 1, "streaks: a claim that needs an ad loads one (a cold start has none) (%d)" % fake.preloads)
	for c in get_children():
		c.queue_free()
	await get_tree().process_frame

	# --- the menu tile
	App.progress.carbonUntil = t + 36 * H
	var m = load("res://scenes/menu/menu.tscn").instantiate()
	add_child(m)
	await get_tree().create_timer(0.3).timeout
	check(_has(m, "Carbon full: reward waits ›") and not _has(m, "Claim your Carbon"), "menu tile: full, the reward waits (no \"Claim\")")
	m.queue_free()
	await get_tree().process_frame
	App.progress.carbonUntil = t + 10 * H
	m = load("res://scenes/menu/menu.tscn").instantiate()
	add_child(m)
	await get_tree().create_timer(0.3).timeout
	check(_has(m, "Claim your Carbon ›"), "menu tile: it fits: claim it")
	m.queue_free()

	Shop.native = keep_native
	Shop.enabled = keep_enabled
	Shop.grants = keep_grants
	App.progress = keep_progress
	print("carbon_cap: %s" % ("PASS" if fails == 0 else "%d FAILED" % fails))
	get_tree().quit(1 if fails else 0)
