extends RefCounted
## Face-off characters (port of the WebView app's FO_CHARS / FO_META / faceOffClip / foOpponentCharacter, prod 1.0.13).
## The player picks their own character (never guessed from the name); the computer's comes from its name.
## Videos: assets/faceoff/videos/*.ogv (Theora, converted from the app's MP4s; kept out of git like the app's videos).

const CHARS := ["alex", "marcus", "david", "victor", "amara", "sofia", "leo"]
## The first six: an unnamed computer opponent's character is hashed over these, so adding Leo changed no one's look.
const HASH_CHARS := ["alex", "marcus", "david", "victor", "amara", "sofia"]
## Characters with a trophy ceremony video (Leo has none yet: the trophy still is shown).
const CEREMONY_CHARS := ["alex", "marcus", "david", "victor", "amara", "sofia"]
const META := {
	"alex": {"name": "Alex", "role": "Young Man", "gender": "m"},
	"marcus": {"name": "Marcus", "role": "Young Man", "gender": "m"},
	"david": {"name": "David", "role": "Mature Man", "gender": "m"},
	"victor": {"name": "Victor", "role": "Veteran Pro", "gender": "m"},
	"amara": {"name": "Amara", "role": "Young Woman", "gender": "f"},
	"sofia": {"name": "Sofia", "role": "Young Woman", "gender": "f"},
	"leo": {"name": "Leo", "role": "Young Man", "gender": "m"},
}
const DIR := "res://assets/faceoff/"

static func head(c: String) -> Texture2D:
	return _tex(DIR + (c if c in CHARS else "alex") + ".webp")

static func preview(c: String) -> Texture2D:
	return _tex(DIR + (c if c in CHARS else "alex") + "-preview.webp")

static func trophy() -> Texture2D:
	return _tex(DIR + "trophy.webp")

static func _tex(p: String) -> Texture2D:
	return load(p) if ResourceLoader.exists(p) else null

## The computer's character: from its name in the opponent list, else its own name, else a steady hash; never `not`.
static func opponent_char(name: String, not_c = null) -> String:
	var meta = Progress.opponent_meta(name)
	if meta != null and meta.character in CHARS and meta.character != not_c:
		return meta.character
	var own := name.strip_edges().to_lower()
	if own in CHARS and own != not_c:
		return own
	var others := HASH_CHARS.filter(func(c): return c != not_c)
	var h := 0
	for ch in name:
		h = (h * 31 + ch.unicode_at(0)) & 0xffffffff
	return others[h % others.size()]

## The online "char:" messages for my character. An older app knows only the first six and ignores a name it
## doesn't know, so a newer character is preceded by Alex: the older phone shows Alex, a new one keeps the last.
static func char_messages(c: String) -> Array:
	var me: String = c if c in CHARS else "alex"
	return (["char:alex"] if not (me in HASH_CHARS) else []) + ["char:" + me]

## The friend's character after one of their "char:" messages. Messages can arrive out of order (each goes through
## the relay on its own), so Alex sent ahead of a newer character never replaces that newer character.
static func peer_char_after(current: String, c: String) -> String:
	if not (c in CHARS):
		return current
	if c in HASH_CHARS and current in CHARS and not (current in HASH_CHARS):
		return current
	return c

## The handshake videos recorded for each outfit: "left actor:right actor" -> stem; the file is <stem>-<outfit>.ogv.
## Each pair is listed once, in the order it was recorded. Pool and snooker are separate recordings, so a pair can
## stand the other way round in snooker, or have a clip in one outfit only.
## fo2- clips (December 2026) are made one pair per outfit and named after their actors in order (fo2-<left>-<right>);
## a new file name also keeps an iPhone from playing an older download of the same pair. The fo- clips are the
## first recordings, still used where no fo2 clip has been made yet.
const RECORDED := {
	"pool": {
		"alex:marcus": "fo2-alex-marcus",
		"alex:david": "fo2-alex-david",
		"alex:victor": "fo2-alex-victor",
		"alex:amara": "fo-mixed",
		"alex:sofia": "fo2-alex-sofia",
		"alex:leo": "fo2-alex-leo",
		"marcus:david": "fo2-marcus-david",
		"marcus:amara": "fo-marcus-mixed",
		"marcus:leo": "fo2-marcus-leo",
		"david:amara": "fo-david-mixed",
		"david:leo": "fo2-david-leo",
		"victor:amara": "fo2-victor-amara",
		"victor:leo": "fo2-victor-leo",
		"amara:leo": "fo2-amara-leo",
		"sofia:amara": "fo-sofia-female",
		"sofia:leo": "fo2-sofia-leo",
	},
	"snooker": {
		"marcus:alex": "fo-marcus-male",
		"david:alex": "fo-david-male",
		"alex:victor": "fo-male-mature",
		"alex:amara": "fo-mixed",
		"sofia:alex": "fo-sofia-male",
		"leo:alex": "fo2-leo-alex",
		"marcus:amara": "fo-marcus-mixed",
		"david:amara": "fo-david-mixed",
		"victor:amara": "fo2-victor-amara",
		"leo:victor": "fo2-leo-victor",
		"sofia:amara": "fo-sofia-female",
		"sofia:leo": "fo2-sofia-leo",
	},
}

## app faceOffClip: only return a recorded handshake when BOTH actors match the video;
## otherwise return empty src so faceoff_view shows the exact matching character portraits.
## A pair recorded the other way round is never mirrored (that turned the right-hand handshake and the cue grip
## into left-handed ones, handoff F): the video plays as recorded and "swap" puts each name badge on the side its
## actor stands. Coverage of every pairing: docs/faceoff-coverage.md (tests/audit_unit_checks.gd keeps it in step).
## A recorded face-off for these two in this outfit, either order (user 2026-12-17: until the rest are recorded
## in January, the computer is picked only from opponents with one, so a face-off never falls back to two portraits).
static func has_clip(a: String, b: String, outfit: String) -> bool:
	return a != "" and b != "" and str(clip(a, b, outfit).src) != ""

static func outfit_of(game: String) -> String:
	return "snooker" if game == "snooker" else "pool"

static func clip(left: String, right: String, outfit: String) -> Dictionary:
	var rec: Dictionary = RECORDED.get(outfit, {})
	for order in [[left, right, false], [right, left, true]]:
		var key: String = "%s:%s" % [order[0], order[1]]
		if left != right and rec.has(key):
			return {"src": "%svideos/%s-%s.ogv" % [DIR, rec[key], outfit], "flip": false, "swap": order[2]}
	return {"src": "", "flip": false, "swap": false}

## What the face-off shows for this pairing: the clip, and the names / characters under the left and right actor.
## Badges are swapped only when the video will really play: without it the portraits show the player on the left.
static func view_info(left_name: String, left_c: String, right_name: String, right_c: String, outfit: String, mode_text: String, present = null) -> Dictionary:
	var c := clip(left_c, right_c, outfit)
	var here: bool = (resolve(c.src) != "") if present == null else bool(present)
	var info := {"src": c.src, "flip": false, "mode": mode_text, "left_name": left_name, "left_char": left_c, "right_name": right_name, "right_char": right_c, "max_ms": 5600}
	if c.swap and here:
		# recorded the other way round: each badge goes under its own actor (never a mirrored video)
		info.merge({"left_name": right_name, "left_char": right_c, "right_name": left_name, "right_char": left_c}, true)
	return info

static func ceremony_clip(winner: String, outfit: String) -> String:
	if winner in CHARS and not (winner in CEREMONY_CHARS):
		return ""   # not recorded yet: the trophy still, and nothing to download
	return DIR + "videos/cer-%s-%s.ogv" % [winner if winner in CHARS else "alex", outfit]

# ---------------------------------------------------------------- store builds: videos downloaded, not bundled
## The videos are kept out of git and out of the store builds (Play and iPhone export presets): those download each
## clip once from the Cue Lab site and keep it in user://faceoff/. Local and test Android builds bundle them.
const MEDIA := "https://cuelab.holadmex.online/media/faceoff-v1/"
const CACHE := "user://faceoff/"
static var _queue: Array = []
static var _busy := false

## Where to play src from: the bundled file, a downloaded copy, or "" (not here yet).
static func resolve(src: String) -> String:
	if src == "":
		return ""
	if ResourceLoader.exists(src):
		return src
	var u := CACHE + src.get_file()
	return u if FileAccess.file_exists(u) else ""

## The clips this player will see most: their own handshakes (any opponent) and their trophy ceremony.
static func prefetch_for(c: String) -> void:
	if c == "" or App.OFFLINE or ResourceLoader.exists(ceremony_clip("alex", "pool")):
		return   # no character yet, offline build, or videos are bundled
	fetch(prefetch_list(c))

## Every recorded face-off of this character, both outfits, and its ceremonies: the computer is now always one of
## these opponents (user 2026-12-17), so the first meeting with any of them plays the video (review R25-F3).
static func prefetch_list(c: String) -> Array:
	var list := []
	for outfit in ["pool", "snooker"]:
		for opp in CHARS:
			var csrc: String = clip(c, opp, outfit).src
			if csrc != "":
				list.append(csrc)
		if ceremony_clip(c, outfit) != "":
			list.append(ceremony_clip(c, outfit))
	return list

static func fetch(srcs: Array) -> void:
	for s in srcs:
		if resolve(s) == "" and not (s in _queue):
			_queue.append(s)
	_next()

static func _next() -> void:
	if _busy or _queue.is_empty():
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	_busy = true
	var src: String = _queue.pop_front()
	DirAccess.make_dir_recursive_absolute(CACHE)
	var part := CACHE + src.get_file() + ".part"
	var http := HTTPRequest.new()
	http.download_file = part
	http.timeout = 120
	http.request_completed.connect(func(result: int, code: int, _h, _b):
		http.queue_free()
		if result == HTTPRequest.RESULT_SUCCESS and code == 200 and FileAccess.file_exists(part):
			DirAccess.rename_absolute(part, CACHE + src.get_file())
		else:
			DirAccess.remove_absolute(part)
		_busy = false
		_next())
	# added deferred: fetch is often called while a screen is still being built (menu _ready)
	http.ready.connect(func():
		if http.request(MEDIA + src.get_file()) != OK:
			http.queue_free()
			_busy = false
			_next(), CONNECT_ONE_SHOT)
	tree.root.add_child.call_deferred(http)
