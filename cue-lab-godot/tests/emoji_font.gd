extends Node
## iPhone REACT (Friends Hangout 2026-12-21): iOS's emoji font cannot be loaded by the font engine, so on iPhone the
## REACT panel was blank and a friend's reactions never showed; symbols like ✓ ▶ ↶ ⌂ had the same problem. The app
## now carries its own emoji and symbols (assets/fonts/, make_icon_fonts.py) behind every font. This checks every
## character the game's text uses has a font the app carries, and that they are drawn from those fonts, not from the
## computer's own fallback fonts.
const I18n := preload("res://core/i18n.gd")
const HUD := preload("res://scenes/game/hud.gd")
var fails := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

## Every string of the game's text: .gd strings and the translations (the same places make_icon_fonts.py reads).
func texts() -> Array:
	var out := []
	var rx := RegEx.create_from_string("\"([^\"\\n]*)\"")
	var dirs := ["res://core", "res://scenes"]
	while not dirs.is_empty():
		var d: String = dirs.pop_back()
		for sub in DirAccess.get_directories_at(d):
			dirs.append(d + "/" + sub)
		for f in DirAccess.get_files_at(d):
			if f.ends_with(".gd"):
				for m in rx.search_all(FileAccess.get_file_as_string(d + "/" + f)):
					out.append(m.get_string(1))
	for f in DirAccess.get_files_at("res://locale"):
		if f.ends_with(".json"):
			var data = JSON.parse_string(FileAccess.get_file_as_string("res://locale/" + f))
			if data is Dictionary:
				for k in data:
					out.append(str(k))
					out.append(str(data[k]))
	return out

## Characters of the game's text that need a font of their own: everything past basic Latin, Greek and Cyrillic,
## except the scripts other fonts carry (Arabic: the phone's own font; Thai and Chinese: assets/thai, cjk_*.otf),
## the invisible marks (joiners, emoji sign, direction marks) and spaces.
func special(cp: int) -> bool:
	if cp < 0x2000 and not (cp >= 0x0590 and cp <= 0x08FF) and not (cp >= 0x0E00 and cp <= 0x0E7F):
		return false
	if (cp >= 0x0590 and cp <= 0x08FF) or (cp >= 0x0E00 and cp <= 0x0E7F) or (cp >= 0xFB50 and cp <= 0xFEFF):
		return false
	if (cp >= 0x2E80 and cp <= 0x9FFF) or (cp >= 0xF900 and cp <= 0xFAFF) or (cp >= 0xFF00 and cp <= 0xFFEF):
		return false
	if (cp >= 0x2000 and cp <= 0x200F) or (cp >= 0x2028 and cp <= 0x202F) or (cp >= 0x2060 and cp <= 0x206F) or (cp >= 0xFE00 and cp <= 0xFE0F):
		return false
	return true

func glyphs(text: String, font: Font) -> Array:
	var tl := TextLine.new()
	tl.add_string(text, font, 48)
	return TextServerManager.get_primary_interface().shaped_text_get_glyphs(tl.get_rid())

## The glyph is really drawn: it has a size (a font that lost its colour pictures, or a blank glyph, has none).
func drawn(text: String, font: Font) -> bool:
	var gl := glyphs(text, font)
	if gl.is_empty() or int(gl[0].index) == 0:
		return false
	var ts := TextServerManager.get_primary_interface()
	var sz := ts.font_get_glyph_size(gl[0].font_rid, Vector2i(48, 0), int(gl[0].index))
	return sz.x > 4 and sz.y > 4 and float(gl[0].advance) > 4.0
func _ready() -> void:
	I18n.apply("en")
	var emo: Font = UI.emoji_font()
	check(emo != null and emo.resource_path == UI.EMOJI_FONT, "the app's emoji font is loaded")
	check(ThemeDB.fallback_font.fallbacks.has(emo) and UI.bold().fallbacks.has(emo), "it is behind the plain and the bold font")
	var size := FileAccess.get_file_as_bytes(UI.EMOJI_FONT).size() if FileAccess.file_exists(UI.EMOJI_FONT) else 0
	for p in UI.SYMBOL_FONTS:
		size += FileAccess.get_file_as_bytes(p).size() if FileAccess.file_exists(p) else 0
	check(size > 0 and size < 400 * 1024, "they are small (%d KB with the symbols)" % (size / 1024))

	var sym: Array = UI.symbol_fonts()
	check(sym.size() == 2 and ThemeDB.fallback_font.fallbacks.has(sym[0]) and UI.bold().fallbacks.has(sym[1]),
		"the symbol font is behind the plain font, its bold face behind the bold font")
	var fb: Array = ThemeDB.fallback_font.fallbacks
	check(fb.find(sym[0]) < fb.find(emo), "symbols come before emoji (▶ is in both)")

	# every character of the game's text, translations too, is in a font the app carries (add one: run
	# make_icon_fonts.py again). Checked against the fonts themselves, not the computer's own fallback fonts.
	var need := {}
	for t in texts():
		for ch in t:
			if special(ch.unicode_at(0)):
				need[ch] = true
	check(need.size() >= 30, "the game's text uses %d emoji and symbols" % need.size())
	for f in [ThemeDB.fallback_font, UI.bold()]:
		var missing := need.keys().filter(func(ch): return not f.has_char(ch.unicode_at(0)))
		check(missing.is_empty(), "%s: all of them are in the app's fonts (missing: %s)" % ["bold" if f == UI.bold() else "plain", " ".join(missing)])
	for ch in ["✓", "✦", "▶", "↶", "⌂", "✎", "→", "★"]:
		var gl := glyphs(ch, UI.bold())
		check(not gl.is_empty() and sym[1].get_rids().has(gl[0].font_rid) and drawn(ch, UI.bold()), "%s is drawn from the bold symbol font" % ch)
	check(drawn("✓", ThemeDB.fallback_font) and sym[0].get_rids().has(glyphs("✓", ThemeDB.fallback_font)[0].font_rid), "✓ is drawn from the plain symbol font")

	# REACT's emoji, plain and bold, come from the app's font (the iPhone has no other)
	var rids: Array = emo.get_rids()
	for f in [ThemeDB.fallback_font, UI.bold()]:
		var bad := []
		for e in HUD.EMOTES:
			var gl := glyphs(e, f)
			if gl.is_empty() or not rids.has(gl[0].font_rid) or not drawn(e, f):
				bad.append(e)
		check(bad.is_empty(), "%s: every REACT emoji is drawn from the app's emoji font (not: %s)" % ["bold" if f == UI.bold() else "plain", " ".join(bad)])
	for e in ["🏆", "🏅", "🔥", "🔒"]:
		var gl := glyphs(e, UI.bold())
		check(not gl.is_empty() and rids.has(gl[0].font_rid) and drawn(e, UI.bold()), "%s (face-off cup, streak badges) too" % e)

	# other text keeps its own font and height (the Thai font once made every label taller)
	var keep: Array[Font] = ThemeDB.fallback_font.fallbacks
	var without: Array[Font] = keep.filter(func(x): return x != emo and not sym.has(x))
	var h_with := ThemeDB.fallback_font.get_height(28)
	ThemeDB.fallback_font.fallbacks = without
	var h_without := ThemeDB.fallback_font.get_height(28)
	ThemeDB.fallback_font.fallbacks = keep
	check(h_with == h_without, "text height is unchanged by it (%.1f / %.1f)" % [h_with, h_without])
	check(not rids.has(glyphs("Hello", ThemeDB.fallback_font)[0].font_rid), "letters still come from the app font")

	# a language change keeps it, once
	I18n.apply("zh")
	I18n.apply("th")
	I18n.apply("en")
	check(ThemeDB.fallback_font.fallbacks.count(emo) == 1 and UI.bold().fallbacks.count(emo) == 1, "after language changes it is there once")
	check(ThemeDB.fallback_font.fallbacks.count(sym[0]) == 1 and UI.bold().fallbacks.count(sym[1]) == 1, "and the symbol fonts once")

	# builds: the iPhone presets carry assets/fonts/, the Android ones leave it out (their own emoji work)
	var cfg := ConfigFile.new()
	cfg.load("res://export_presets.cfg")
	var i := 0
	while cfg.has_section("preset.%d" % i):
		var sec := "preset.%d" % i
		var plat := str(cfg.get_value(sec, "platform", ""))
		var ex := str(cfg.get_value(sec, "exclude_filter", ""))
		if plat == "iOS":
			check(not ex.contains("assets/fonts"), "%s keeps the emoji and symbol fonts" % cfg.get_value(sec, "name"))
			check(str(cfg.get_value(sec, "include_filter", "")).contains("assets/fonts/DejaVu-LICENSE.txt"), "%s carries the symbol font's licence" % cfg.get_value(sec, "name"))
		i += 1

	# REACT on a real HUD: the panel's buttons and a received reaction use these emoji
	var hud = HUD.new()
	add_child(hud)
	await get_tree().process_frame
	var btns: Array = hud.emote_panel.find_children("*", "Button", true, false)
	check(btns.size() == 12 and btns.all(func(b): return HUD.EMOTES.has(b.text)), "the REACT panel has the 12 emoji")
	hud.float_emote(4, true)
	await get_tree().process_frame
	var floats: Array = hud.get_children().filter(func(c): return c is Label and c.text == HUD.EMOTES[4])
	check(floats.size() == 4, "a friend's reaction floats up (%d copies)" % floats.size())
	print("EMOJI_FONT " + ("PASS" if fails == 0 else "FAILED %d" % fails))
	get_tree().quit(0 if fails == 0 else 1)
