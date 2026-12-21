extends RefCounted
## Languages (user 2026-12-16): the app follows the phone's language when we have it, else English.
## Translations live in res://locale/<code>.json as {"English text": "translated text"}. Godot shows every Label /
## Button text through the active translation automatically, so a static string only needs its entry; text built
## with values uses tr("template with %s") % values at the place it is made.
## Settings can pin a language ("auto" = the phone's).
const LANGS := {"en": "English", "pt": "Português", "es": "Español", "ar": "العربية", "tr": "Türkçe",
	"id": "Bahasa Indonesia", "it": "Italiano", "zh": "简体中文", "zh_Hant": "繁體中文", "vi": "Tiếng Việt", "th": "ไทย",
	"fil": "Filipino"}
## The tag the text engine and Android's font list use for each Chinese (the others go by their code).
const SCRIPT_TAG := {"zh": "zh-Hans", "zh_Hant": "zh-Hant"}
## The language a control showing a language's own name is marked with, so the phone draws it in the right font.
const TEXT_LANG := {"zh": "zh_CN", "zh_Hant": "zh_TW"}
static var active := "en"
static var _loaded: Translation = null

## The language to use: the saved choice, else the phone's language when we have it, else English.
static func pick(setting: String, os_locale: String) -> String:
	if setting != "" and setting != "auto" and LANGS.has(setting):
		return setting
	var parts := os_locale.to_lower().replace("-", "_").split("_")
	var l := parts[0]
	if l == "in":
		l = "id"   # Android / Java still report Indonesian with the old code "in"
	if l == "tl":
		l = "fil"   # Filipino: older Android and Java report it as Tagalog, "tl"
	if l == "zh" and ("hant" in parts or "tw" in parts or "hk" in parts or "mo" in parts):
		return "zh_Hant"   # Taiwan, Hong Kong, Macau read Traditional characters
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
	var names := {}   # players' names in shown messages: never translated (I18n.keep_name)
	var hidden: Array[String] = []   # names with ". " or " · " in them, swapped out while a message is split into parts
	var stop_join := ". "   # how this language joins two sentences ("。" in Chinese)
	var stop := "."
	var _parts_rx := RegEx.create_from_string(" · |\\. ")
	var misses = null   # a Dictionary while tests/i18n_harvest collects the shown text that has no translation
	var many := {}   # "%d days" -> the wording for 11 to 99 of them (Arabic: "%d يوماً"), from a "%d days#11+" key
	var _spec := RegEx.create_from_string("%(?:\\.\\d+)?[sdf]")   # %s / %d / %.1f in a template, made once

	func setup(d: Dictionary) -> void:
		var spec := _spec
		for k in d:
			var src := str(k)
			var dst := str(d[k])
			if src.begins_with("_") or dst == "":
				continue
			if src.ends_with("#11+"):
				many[src.trim_suffix("#11+")] = dst
				continue
			exact[src] = dst
			var found := spec.search_all(src)
			if found.is_empty():
				continue
			# "Challenge %s" -> ^Challenge (.+?)$ ; numbers only where a number is expected
			var rx := "^"
			var at := 0
			# a text slot stays inside one piece unless the pattern itself joins pieces: "Potted %s" must not
			# swallow " · your shot" and move it (first review R7-1)
			var joins := " · " in src or ". " in src
			var text_slot := "(.+?)" if joins else "((?:(?! · |\\. ).)+?)"
			for m in found:
				rx += _escape(src.substr(at, m.get_start() - at))
				rx += text_slot if m.get_string().ends_with("s") else "(-?[0-9]+(?:\\.[0-9]+)?)"
				at = m.get_end()
			rx += _escape(src.substr(at)) + "$"
			var re := RegEx.create_from_string(rx)
			if re.is_valid():
				var slots: Array = found.map(func(f): return f.get_string().ends_with("s"))   # true: a text slot
				var literal: int = src.length() - found.reduce(func(n, f): return n + f.get_string().length(), 0)
				if src == "%s · %s" or src == "%s. %s":
					continue   # parts are joined by _parts(), which can try every split
				templates.append([re, dst, found.size(), literal, slots, src])
		# the most specific first: "%s · table as it lies." before "%s · %s"
		templates.sort_custom(func(a, b): return a[3] > b[3])
		stop_join = str(d.get("%s. %s", "%s. %s")).replace("%s", "")
		stop = stop_join.strip_edges()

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
		# a name such as "Mr. Smith" is one piece, never split at its full stop (second review)
		var h := s
		for i in hidden.size():
			h = h.replace(hidden[i], char(0xE000 + i))
		var out := _find(h, _context) if h == s else _get_message(StringName(h), _context)
		if out != StringName("") and h != s:
			var back := str(out)
			for i in hidden.size():
				back = back.replace(char(0xE000 + i), hidden[i])
			out = StringName(back)
		if out == StringName("") and misses != null and s.length() > 1 and RegEx.create_from_string("[A-Za-z]{2}").search(s) != null:
			misses[s] = true
		if _cache.size() > 2000:
			_cache.clear()
		_cache[s] = out
		return out

	func _find(s: String, _context: StringName) -> StringName:
		var out := StringName("")
		for t in templates:
			var m: RegExMatch = t[0].search(s)
			if m == null:
				continue
			# put the shown values back in order: %s / %d / %.1f in the translation take them one by one
			var res: String = t[1]
			if many.has(t[5]):   # a count of 11 to 99 (also 111, 211…) takes the language's other plural
				for k in range(t[2]):
					if not t[4][k]:
						var n := int(m.get_string(k + 1)) % 100
						if n >= 11:
							res = many[t[5]]
						break
			var spec := _spec
			var i := 1
			var built := ""
			var at := 0
			var changed := false
			for sm in spec.search_all(res):
				var v := m.get_string(i) if i <= t[2] else ""
				if i <= t[2] and t[4][i - 1] and v.length() < s.length() and not names.has(v):
					# a text slot is translated too ("Wrong ball first · 4 points to Alex · their turn" piece by piece);
					# only a shorter piece, so it always ends (R7-7); a player's name never (R7-2: a friend called "Home")
					var tv := str(_get_message(StringName(v), _context))
					if tv != "":
						v = tv
						changed = true
				built += res.substr(at, sm.get_start() - at) + v
				at = sm.get_end()
				i += 1
			built += res.substr(at)
			return StringName(built)
		# "Alex's turn." -> the sentence without its full stop, then this language's full stop
		if s.length() > 1 and s.ends_with(".") and not s.ends_with(".."):
			var inner := str(_get_message(StringName(s.left(-1)), _context))
			if inner != "":
				return StringName(inner + stop)
		return _parts(s, _context)

	## A message made of parts ("Wrong ball first. 4 points to Alex · Alex's turn"): the longest runs of parts that
	## have a translation, left to right, so "New frame · Alex breaks · You 2 – 1 Alex" keeps "New frame · %s breaks"
	## whole (second review). Nothing translated: no translation, so "Mr. Smith" keeps its full stop (R7-4).
	func _parts(s: String, _context: StringName) -> StringName:
		var cuts := _parts_rx.search_all(s)
		if cuts.is_empty():
			return StringName("")
		var parts: Array[String] = []
		var seps: Array[String] = []
		var at := 0
		for c in cuts:
			parts.append(s.substr(at, c.get_start() - at))
			seps.append(c.get_string())
			at = c.get_end()
		parts.append(s.substr(at))
		var built := ""
		var changed := false
		var i := 0
		while i < parts.size():
			var took := 1
			var piece := parts[i]
			for j in range(parts.size(), i, -1):
				if i == 0 and j == parts.size():
					continue   # the whole message: that is what is being split
				var run := parts[i]
				for k in range(i + 1, j):
					run += seps[k - 1] + parts[k]
				var tv := str(_get_message(StringName(run), _context))
				if tv != "":
					piece = tv
					took = j - i
					changed = true
					break
			if i > 0:
				built += stop_join if seps[i - 1] == ". " else seps[i - 1]
			built += piece
			i += took
		return StringName(built) if changed else StringName("")

## Takes the translation out of the engine. Called when the app shuts down: a script-made translation still held
## by the engine after the scripts are gone aborted the engine on quit (first review 2026-12-16, exit 134).
static func release() -> void:
	if _loaded != null:
		TranslationServer.remove_translation(_loaded)
		_loaded = null

static func apply(lang: String) -> void:
	release()
	active = lang if LANGS.has(lang) else "en"
	ensure_thai()
	ensure_fonts()   # Chinese only
	UI.ensure_emoji()   # every language: iPhone cannot draw its own emoji
	var d := strings(active)
	if not d.is_empty():
		var t := Patterned.new()
		# served under the English locale on purpose: with the engine locale set to Arabic, every control built
		# before it joins the screen counts as right-to-left and its hand-placed position is mirrored off screen
		# (menu tiles at x = -1608, 2026-12-16). The text itself still reads right to left inside each label.
		t.locale = "en"
		t.setup(d)
		t.names = _names
		for n in _names:
			if "." in n or "·" in n:
				t.hidden.append(n)
		TranslationServer.add_translation(t)
		_loaded = t
	TranslationServer.set_locale("en")

## Chinese on a phone set to another language: Android only offers its Chinese font to text marked Chinese, so
## the app's text (marked English) drew empty boxes (phone check 2026-12-16). Adds the phone's own Chinese font,
## as named in its font list, behind the app font. Loaded the first time Chinese is needed (the file is 19-32 MB).
static var _cjk: Font = null
static var _cjk_tag := ""
static func ensure_fonts(os_name := OS.get_name()) -> void:
	if not SCRIPT_TAG.has(active) and os_name != "Android":
		# iPhone: the language picker shows "简体中文 / 繁體中文" in every language; the small Simplified font
		# (it has both names) stays loaded so they are not boxes (first review)
		if _cjk_tag != "zh-Hans":
			_use_bundled("zh-Hans")
		return
	if not SCRIPT_TAG.has(active):
		if _cjk != null:   # left Chinese: the 19-32 MB font is let go (second review)
			UI.remove_script_font(_cjk)
			_cjk = null
			_cjk_tag = ""
		return
	if _cjk_tag == SCRIPT_TAG[active]:
		return
	var tag: String = SCRIPT_TAG[active]
	if os_name != "Android":
		# iPhone (and computers): the app's own Chinese font. iOS's PingFang cannot be read by the font engine
		# (FreeType failed on every face, Device Farm iPhone 17 Pro 2026-12-16), so Chinese drew empty boxes.
		_use_bundled(tag)
		return
	var faces := []
	for list in ["/system/etc/font_fallback.xml", "/system/etc/fonts.xml"]:
		if FileAccess.file_exists(list):
			var face := chinese_face(FileAccess.get_file_as_string(list), tag)
			if not face.is_empty():
				faces.append(face)
	# the phone's list could not be read (second review): the usual Android Chinese font files
	var known := [["NotoSansCJK-Regular.ttc", 2], ["NotoSansSC-Regular.otf", 0]] if tag == "zh-Hans" \
		else [["NotoSansCJK-Regular.ttc", 3], ["NotoSansTC-Regular.otf", 0]]
	faces.append_array(known + [["DroidSansFallback.ttf", 0]])
	for face in faces:
		var path: String = "/system/fonts/" + face[0]
		if not FileAccess.file_exists(path):
			continue
		var pair := load_face(path, face[1])
		if pair.is_empty():
			continue
		if _cjk != null:
			UI.remove_script_font(_cjk)   # the other Chinese: only one big font held at a time
		_cjk = pair[0]
		_cjk_tag = tag
		UI.add_script_font(pair[0], pair[1])
		return
	push_warning("Chinese: no system Chinese font found, using the app's own")
	_use_bundled(tag)

## Thai: the app font has no Thai letters, so Noto Sans Thai (75 KB, in every build) sits behind the app font while
## the app is in Thai, bold text with the real bold face. Only then: kept behind it in every language, its taller
## line height made every label taller and the shop page no longer fit a phone screen (round 33 full suite).
## The language list's own "ไทย" is drawn with thai_font() (settings.gd). Thai lines break between words with the
## text engine's dictionary (project setting include_text_server_data).
const THAI_FONTS := ["res://assets/thai/NotoSansThai-Regular.ttf", "res://assets/thai/NotoSansThai-Bold.ttf"]
static var _thai: Font = null
static func ensure_thai() -> void:
	if active != "th":
		if _thai != null:
			UI.remove_script_font(_thai)
			_thai = null
		return
	if _thai != null:
		return
	var f := thai_font(false)
	if f == null:
		push_warning("Thai: the app's Thai font is missing")
		return
	_thai = f
	UI.add_script_font(f, thai_font(true))

## The app's Thai font face, or null when it is missing.
static func thai_font(is_bold := false) -> Font:
	var path: String = THAI_FONTS[1 if is_bold else 0]
	return load(path) if ResourceLoader.exists(path) else null

## The Chinese fonts shipped with the app: Noto Sans CJK SC / TC cut down to the characters of the translations
## (assets/fonts/make_cjk_subset.py). Small, so a phone's own full font is still preferred where it can be read.
const BUNDLED_CJK := {"zh-Hans": "res://assets/fonts/cjk_sc.otf", "zh-Hant": "res://assets/fonts/cjk_tc.otf"}

static func _use_bundled(tag: String) -> void:
	if not ResourceLoader.exists(BUNDLED_CJK[tag]):
		return   # Android builds leave these fonts out (the phone's own Chinese font is used)
	var f: Font = load(BUNDLED_CJK[tag])
	if f == null:
		push_warning("Chinese: the app's Chinese font is missing")
		return
	if _cjk != null:
		UI.remove_script_font(_cjk)
	_cjk = f
	_cjk_tag = tag
	UI.add_script_font(f)

## [regular, bold] faces number `index` of a font collection (.ttc), or [] when it cannot be read. The face is
## chosen before the font data is given: chosen after, the font kept face 0, the Japanese one, so Chinese drew
## Japanese letter shapes, and a FontVariation's face index did nothing (second review). Both share one copy of
## the file in memory.
static func load_face(path: String, index: int) -> Array:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		return []
	var regular := FontFile.new()
	regular.set_face_index(0, index)
	regular.data = bytes
	if not regular.has_char(0x4E2D):
		return []   # a file the font engine cannot read (as iOS's PingFang): try the next one (first review)
	var heavy := FontFile.new()
	heavy.set_face_index(0, index)
	heavy.set_embolden(0, 0.9)
	heavy.data = bytes
	return [regular, heavy]

## [file, face index] of the Chinese font (tag "zh-Hans" or "zh-Hant") in an Android font list (fonts.xml), or [].
static func chinese_face(xml: String, tag := "zh-Hans") -> Array:
	var fam := RegEx.create_from_string("<family[^>]*lang=\"[^\"]*" + tag + "[^\"]*\"[^>]*>\\s*<font([^>]*)>\\s*([^<\\s]+)")
	var m := fam.search(xml)
	if m == null:
		return []
	var idx := RegEx.create_from_string("index=\"(\\d+)\"").search(m.get_string(1))
	return [m.get_string(2), int(idx.get_string(1)) if idx != null else 0]

## A player's name that will appear inside messages ("New frame · Red breaks"): shown as written, even when it is
## also a word the app translates (first review R7-2).
static var _names := {}
static func keep_name(n: String) -> void:
	if n == "" or _names.has(n):
		return
	_names[n] = true
	if _loaded != null:
		_loaded.names[n] = true
		if "." in n or "·" in n:
			_loaded.hidden.append(n)
		_loaded._cache.clear()

static func rtl() -> bool:
	return active == "ar"
