extends RefCounted
## Languages (user 2026-12-16): the app follows the phone's language when we have it, else English.
## Translations live in res://locale/<code>.json as {"English text": "translated text"}. Godot shows every Label /
## Button text through the active translation automatically, so a static string only needs its entry; text built
## with values uses tr("template with %s") % values at the place it is made.
## Settings can pin a language ("auto" = the phone's).
const LANGS := {"en": "English", "pt": "Português", "es": "Español", "ar": "العربية", "tr": "Türkçe",
	"id": "Bahasa Indonesia", "it": "Italiano", "zh": "中文"}
static var active := "en"
static var _loaded: Translation = null

## The language to use: the saved choice, else the phone's language when we have it, else English.
static func pick(setting: String, os_locale: String) -> String:
	if setting != "" and setting != "auto" and LANGS.has(setting):
		return setting
	var l := os_locale.to_lower().replace("-", "_").split("_")[0]
	if l == "in":
		l = "id"   # Android / Java still report Indonesian with the old code "in"
	return l if LANGS.has(l) else "en"

static func strings(lang: String) -> Dictionary:
	var path := "res://locale/%s.json" % lang
	if lang == "en" or not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if d is Dictionary else {}

## A translation that also knows templates: "Online (%d)" -> "Online (%d)" in the language also translates the
## text "Online (3)" when a label shows it. Labels translate what they display, so the game's own logic keeps
## working on the English text (it compares notes like "Friend request sent…").
class Patterned extends Translation:
	var exact := {}
	var templates := []   # [RegEx, translated template, [specifier per argument]]
	var _cache := {}
	var _spec := RegEx.create_from_string("%(?:\\.\\d+)?[sdf]")   # %s / %d / %.1f in a template, made once

	func setup(d: Dictionary) -> void:
		var spec := _spec
		for k in d:
			var src := str(k)
			var dst := str(d[k])
			if src.begins_with("_") or dst == "":
				continue
			exact[src] = dst
			var found := spec.search_all(src)
			if found.is_empty():
				continue
			# "Challenge %s" -> ^Challenge (.+?)$ ; numbers only where a number is expected
			var rx := "^"
			var at := 0
			for m in found:
				rx += _escape(src.substr(at, m.get_start() - at))
				rx += "(.+?)" if m.get_string().ends_with("s") else "(-?[0-9]+(?:\\.[0-9]+)?)"
				at = m.get_end()
			rx += _escape(src.substr(at)) + "$"
			var re := RegEx.create_from_string(rx)
			if re.is_valid():
				templates.append([re, dst, found.size()])

	static func _escape(t: String) -> String:
		var out := ""
		for ch in t:
			out += ("\\" + ch) if ch in ".^$*+?()[]{}|\\/" else ch
		return out

	func _get_message(src: StringName, _context: StringName) -> StringName:
		var s := str(src)
		if exact.has(s):
			return StringName(exact[s])
		if _cache.has(s):
			return _cache[s]
		var out := StringName("")
		for t in templates:
			var m: RegExMatch = t[0].search(s)
			if m == null:
				continue
			# put the shown values back in order: %s / %d / %.1f in the translation take them one by one
			var res: String = t[1]
			var spec := _spec
			var i := 1
			var built := ""
			var at := 0
			for sm in spec.search_all(res):
				built += res.substr(at, sm.get_start() - at) + (m.get_string(i) if i <= t[2] else "")
				at = sm.get_end()
				i += 1
			built += res.substr(at)
			out = StringName(built)
			break
		if _cache.size() > 2000:
			_cache.clear()
		_cache[s] = out
		return out

## Takes the translation out of the engine. Called when the app shuts down: a script-made translation still held
## by the engine after the scripts are gone aborted the engine on quit (first review 2026-12-16, exit 134).
static func release() -> void:
	if _loaded != null:
		TranslationServer.remove_translation(_loaded)
		_loaded = null

static func apply(lang: String) -> void:
	release()
	active = lang if LANGS.has(lang) else "en"
	if active == "zh":
		ensure_fonts()
	var d := strings(active)
	if not d.is_empty():
		var t := Patterned.new()
		# served under the English locale on purpose: with the engine locale set to Arabic, every control built
		# before it joins the screen counts as right-to-left and its hand-placed position is mirrored off screen
		# (menu tiles at x = -1608, 2026-12-16). The text itself still reads right to left inside each label.
		t.locale = "en"
		t.setup(d)
		TranslationServer.add_translation(t)
		_loaded = t
	TranslationServer.set_locale("en")

## Chinese on a phone set to another language: Android only offers its Chinese font to text marked Chinese, so
## the app's text (marked English) drew empty boxes (phone check 2026-12-16). Adds the phone's own Chinese font,
## as named in its font list, behind the app font. Loaded the first time Chinese is needed (the file is 19-32 MB).
static var _cjk: FontFile = null
static func ensure_fonts() -> void:
	if _cjk != null or OS.get_name() != "Android":
		return
	var faces := []
	for list in ["/system/etc/font_fallback.xml", "/system/etc/fonts.xml"]:
		if FileAccess.file_exists(list):
			var face := chinese_face(FileAccess.get_file_as_string(list))
			if not face.is_empty():
				faces.append(face)
	# the phone's list could not be read (second review): the usual Android Chinese font files
	faces.append_array([["NotoSansCJK-Regular.ttc", 2], ["NotoSansSC-Regular.otf", 0], ["DroidSansFallback.ttf", 0]])
	for face in faces:
		var path: String = "/system/fonts/" + face[0]
		if not FileAccess.file_exists(path):
			continue
		var f := FontFile.new()
		if f.load_dynamic_font(path) != OK:
			continue
		f.set_face_index(0, face[1])
		_cjk = f
		var base := ThemeDB.fallback_font
		var fb: Array[Font] = base.fallbacks
		fb.append(f)
		base.fallbacks = fb
		return
	push_warning("Chinese: no system Chinese font found")

## [file, face index] of the Simplified Chinese font in an Android font list (fonts.xml), or [].
static func chinese_face(xml: String) -> Array:
	var fam := RegEx.create_from_string("<family[^>]*lang=\"[^\"]*zh-Hans[^\"]*\"[^>]*>\\s*<font([^>]*)>\\s*([^<\\s]+)")
	var m := fam.search(xml)
	if m == null:
		return []
	var idx := RegEx.create_from_string("index=\"(\\d+)\"").search(m.get_string(1))
	return [m.get_string(2), int(idx.get_string(1)) if idx != null else 0]

static func rtl() -> bool:
	return active == "ar"
