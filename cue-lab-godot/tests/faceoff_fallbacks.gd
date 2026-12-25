extends Node
## Fix brief 24 Dec §9.6 (face-off clips are closed, 23 Dec: only the fallbacks are checked). Every pairing either
## has a recorded clip or shows the two characters as stills; a clip not here yet (cold cache, a store build, a
## failed download that left only a .part file) shows the stills and is queued for next time; a downloaded or
## bundled clip is played; badges follow the actors only when the video plays; no video is ever mirrored; Leo's
## trophy ceremony is the still. Missing pairs are not playback bugs: they must end cleanly, once, on time.
const FO := preload("res://core/faceoff.gd")
const FV := preload("res://scenes/game/faceoff_view.gd")
var fails := 0

func ok(cond: bool, what: String) -> void:
	print(("PASS " if cond else "FAIL ") + what)
	if not cond:
		fails += 1

func _ready() -> void:
	App.OFFLINE = true
	FO._busy = true   # no download is started from this test: fetch only queues
	FO._queue.clear()
	var missing := {"pool": 0, "snooker": 0}
	var mirrored := 0
	var badge_bad := []
	for outfit in ["pool", "snooker"]:
		for a in FO.CHARS:
			for b in FO.CHARS:
				if a == b:
					continue
				var c := FO.clip(a, b, outfit)
				if c.flip:
					mirrored += 1
				if str(c.src) == "":
					missing[outfit] += 1
				var shown := FO.view_info("You", a, "Rival", b, outfit, "8-ball", true)
				var stills := FO.view_info("You", a, "Rival", b, outfit, "8-ball", false)
				if stills.left_char != a or stills.left_name != "You":
					badge_bad.append("%s/%s stills" % [a, b])
				if c.swap and str(c.src) != "" and (shown.left_char != b or shown.left_name != "Rival"):
					badge_bad.append("%s/%s video" % [a, b])
				if not c.swap and (shown.left_char != a):
					badge_bad.append("%s/%s" % [a, b])
	print("INFO pairings with no clip (stills): pool %d, snooker %d of %d each" % [missing.pool, missing.snooker, FO.CHARS.size() * (FO.CHARS.size() - 1)])
	ok(mirrored == 0, "no face-off video is ever mirrored (handedness kept)")
	ok(badge_bad.is_empty(), "badges: the player on the left on stills, under their own actor when the video plays (%s)" % [badge_bad.slice(0, 4)])
	ok(FO.ceremony_clip("leo", "pool") == "" and FO.ceremony_clip("leo", "snooker") == "", "Leo's trophy ceremony is the still (none recorded)")
	ok(FO.CEREMONY_CHARS.all(func(c): return FO.ceremony_clip(c, "pool") != "" and FO.ceremony_clip(c, "snooker") != ""), "the other six have their ceremonies")

	# where a clip is played from: a name no build bundles stands for a store build's clip (the store builds carry none)
	var src: String = FO.DIR + "videos/zz-not-bundled-pool.ogv"
	var cached: String = FO.CACHE + src.get_file()
	DirAccess.make_dir_recursive_absolute(FO.CACHE)
	DirAccess.remove_absolute(cached)
	ok(FO.resolve(src) == "", "cold cache, store build: the clip is not here yet")
	var part := FileAccess.open(cached + ".part", FileAccess.WRITE)
	part.store_string("half a download")
	part.close()
	ok(FO.resolve(src) == "", "a failed download (only its .part left) is never played")
	var full := FileAccess.open(cached, FileAccess.WRITE)
	full.store_string("x")
	full.close()
	ok(FO.resolve(src) == cached, "a downloaded clip plays from the cache (%s)" % FO.resolve(src))
	DirAccess.remove_absolute(cached)
	DirAccess.remove_absolute(cached + ".part")
	var res_file := "res://scenes/game/faceoff_view.gd"
	ok(FO.resolve(res_file) == res_file and FO.resolve("") == "", "local build: a bundled file plays from the build; no clip, no path")

	# the view itself: stills for a missing clip and for one not downloaded, once, on time
	var cases := [["a pairing with no clip", FO.view_info("You", "leo", "Rival", "alex", "snooker", "Snooker", false).merged({"src": ""}, true)]]
	cases.append(["a clip not downloaded yet", FO.view_info("You", "alex", "Rival", "marcus", "pool", "8-ball", false).merged({"src": src}, true)])
	for c in cases:
		var calls := [0]
		var v: Control = FV.play(self, c[1].merged({"max_ms": 1200}, true), func(): calls[0] += 1)
		ok(v._video == null, "%s: the stills, no video player" % c[0])
		ok(str(v.shown.left_char) == str(c[1].left_char), "%s: the player's own character on the left (%s)" % [c[0], v.shown.left_char])
		await get_tree().create_timer(2.2).timeout
		ok(calls[0] == 1 and not is_instance_valid(v), "%s: ends by itself on time, the match starts once (%d)" % [c[0], calls[0]])
	ok(src in FO._queue, "the clip not here yet is queued, so the video plays next time")
	FO._queue.clear()
	FO._busy = false
	print("faceoff_fallbacks: %s" % ("PASS" if fails == 0 else "%d FAILED" % fails))
	get_tree().quit(1 if fails else 0)
