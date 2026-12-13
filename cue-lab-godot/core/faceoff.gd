extends RefCounted
## Face-off characters (port of the WebView app's FO_CHARS / FO_META / faceOffClip / foOpponentCharacter, prod 1.0.13).
## The player picks their own character (never guessed from the name); the computer's comes from its name.
## Videos: assets/faceoff/videos/*.ogv (Theora, converted from the app's MP4s; kept out of git like the app's videos).

const CHARS := ["alex", "marcus", "david", "victor", "amara", "sofia"]
const META := {
	"alex": {"name": "Alex", "role": "Young Man", "gender": "m"},
	"marcus": {"name": "Marcus", "role": "Young Man", "gender": "m"},
	"david": {"name": "David", "role": "Mature Man", "gender": "m"},
	"victor": {"name": "Victor", "role": "Veteran Pro", "gender": "m"},
	"amara": {"name": "Amara", "role": "Young Woman", "gender": "f"},
	"sofia": {"name": "Sofia", "role": "Young Woman", "gender": "f"},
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
	var others := CHARS.filter(func(c): return c != not_c)
	var h := 0
	for ch in name:
		h = (h * 31 + ch.unicode_at(0)) & 0xffffffff
	return others[h % others.size()]

## app faceOffClip: which recorded handshake fits this pair, and whether it is mirrored.
static func clip(left: String, right: String, outfit: String) -> Dictionary:
	var rf: bool = META.get(right, {}).get("gender", "m") == "f"
	var v := DIR + "videos/"
	match left:
		"david":
			return {"src": v + "fo-david-%s-%s.ogv" % ["mixed" if rf else "male", outfit], "flip": false}
		"marcus":
			return {"src": v + "fo-marcus-%s-%s.ogv" % ["mixed" if rf else "male", outfit], "flip": false}
		"sofia":
			return {"src": v + "fo-sofia-%s-%s.ogv" % ["female" if rf else "male", outfit], "flip": false}
		"victor":
			return {"src": v + "fo-victor-mixed-%s.ogv" % outfit, "flip": false} if rf else {"src": v + "fo-male-mature-%s.ogv" % outfit, "flip": true}
		"amara":
			return {"src": v + "fo-sofia-female-%s.ogv" % outfit, "flip": true} if rf else {"src": v + "fo-mixed-%s.ogv" % outfit, "flip": true}
	return {"src": v + "fo-mixed-%s.ogv" % outfit, "flip": false} if rf else {"src": v + "fo-male-mature-%s.ogv" % outfit, "flip": false}

static func ceremony_clip(winner: String, outfit: String) -> String:
	return DIR + "videos/cer-%s-%s.ogv" % [winner if winner in CHARS else "alex", outfit]

# ---------------------------------------------------------------- iPhone: videos downloaded, not bundled
## The videos are kept out of git, so the iPhone build (made on GitHub) has none. It downloads each clip once
## from the Cue Lab site and keeps it in user://faceoff/. Android builds bundle them and never download.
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
	var list := []
	for outfit in ["pool", "snooker"]:
		list.append(clip(c, "marcus", outfit).src)
		list.append(clip(c, "amara", outfit).src)
		list.append(ceremony_clip(c, outfit))
	fetch(list)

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
