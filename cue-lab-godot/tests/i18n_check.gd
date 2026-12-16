extends Node
## Languages (user 2026-12-16): the phone's language picks the app language; labels show the translation,
## including text built with values ("Online (3)"); the game's own text stays English underneath.
## godot --headless --path . res://tests/i18n_check.tscn
const I18n := preload("res://core/i18n.gd")
var fails := 0
var finished := false
func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: fails += 1

## Text that sticks out of the button or panel holding it (the box: nearest Button / PanelContainer / Panel).
func _overflows(root: Node) -> Array:
	var out := []
	for c in root.find_children("*", "Control", true, false):
		if not c.is_visible_in_tree() or not (c is Label or c is Button) or str(c.text).strip_edges() == "":
			continue
		var box: Control = null
		var q: Node = c if c is Button else c.get_parent()
		while q != null and q != root:
			if q is Button or q is PanelContainer or q is Panel:
				box = q
				break
			q = q.get_parent()
		if box == null:
			continue
		var r: Rect2 = c.get_global_rect()
		if c is Label:
			var font: Font = c.get_theme_font("font")
			var w: float = font.get_string_size(tr(c.text), HORIZONTAL_ALIGNMENT_LEFT, -1, c.get_theme_font_size("font_size")).x * c.get_global_transform().get_scale().x
			if not c.autowrap_mode and w > r.size.x + 2:
				r.size.x = w   # the text is wider than the label itself
		elif c is Button:
			var font: Font = c.get_theme_font("font")
			var k: float = c.get_global_transform().get_scale().x   # a card shrunk to fit the screen
			var w: float = font.get_string_size(tr(c.text), HORIZONTAL_ALIGNMENT_LEFT, -1, c.get_theme_font_size("font_size")).x * k
			if w > r.size.x - 8 * k:
				out.append(tr(c.text))
			continue
		if not box.get_global_rect().grow(3).encloses(r):
			out.append(tr(c.text))
	return out

func _ready() -> void:
	# a quit from inside the app (Back on the menu used to quit it) ends the run as a failure
	tree_exiting.connect(func():
		if not finished:
			print("FAIL the app quit before the checks were done")
			get_tree().quit(1))
	check(I18n.pick("auto", "pt_BR") == "pt", "Brazilian phone -> Portuguese")
	check(I18n.pick("auto", "zh_Hans_CN") == "zh" and I18n.pick("auto", "zh-TW") == "zh", "Chinese phone -> Chinese")
	check(I18n.pick("auto", "ar_EG") == "ar", "Arabic phone -> Arabic")
	check(I18n.pick("auto", "in_ID") == "id" and I18n.pick("auto", "id_ID") == "id", "Indonesian phone (old 'in' code too) -> Indonesian")
	check(I18n.pick("auto", "tr_TR") == "tr" and I18n.pick("auto", "it_IT") == "it" and I18n.pick("auto", "es_MX") == "es", "Turkish / Italian / Spanish phones")
	check(I18n.pick("auto", "fr_FR") == "en", "a language we do not have -> English")
	check(I18n.pick("es", "fr_FR") == "es", "a chosen language wins over the phone's")
	check(I18n.pick("en", "pt_BR") == "en", "English can be chosen on a Portuguese phone")
	for lang in I18n.LANGS:
		if lang == "en": continue
		var d := I18n.strings(lang)
		check(d.size() >= 20, "%s has translations (%d)" % [lang, d.size()])
		# every value keeps the same %s / %d slots as its English key, or the shown numbers / names get lost
		var spec := RegEx.create_from_string("%(?:\\.\\d+)?[sdf]")
		var bad := []
		for k in d:
			if str(k).begins_with("_"): continue
			var a: Array = spec.search_all(str(k)).map(func(m): return m.get_string())
			var b: Array = spec.search_all(str(d[k])).map(func(m): return m.get_string())
			if a != b: bad.append(k)
		check(bad.is_empty(), "%s keeps every value slot (%s)" % [lang, bad.slice(0, 3)])
	# every language: menu and Settings text fits inside its button / panel (phone shape)
	get_tree().root.size = Vector2i(1920, 864)
	App.OFFLINE = true
	for lang in I18n.LANGS:
		I18n.apply(lang)
		var menu: Node = load("res://scenes/menu/menu.tscn").instantiate()
		add_child(menu)
		await get_tree().create_timer(1.0).timeout
		if menu.has_method("_close"): menu._close()
		await get_tree().process_frame
		var over := _overflows(menu)
		menu._open("settings")
		await get_tree().create_timer(.4).timeout
		over.append_array(_overflows(menu))
		check(over.is_empty(), "%s: menu and Settings text fits its box %s" % [lang, over.slice(0, 4)])
		# the whole Settings card on screen, Done included, also after the screen is laid out again (a font arriving
		# on the phone put the card back to full size); the Language button in the language
		await get_tree().create_timer(.4).timeout
		for cc in menu.find_children("*", "CenterContainer", true, false):
			cc.queue_sort()
		await get_tree().process_frame
		await get_tree().process_frame
		var done: Array = menu.find_children("*", "Button", true, false).filter(func(b): return b.text == "Done")
		var screen := Rect2(Vector2.ZERO, Vector2(get_tree().root.size))
		var lang_b: Button = menu.find_child("Language", true, false)
		check(done.size() == 1 and screen.encloses(done[0].get_global_rect()) and lang_b.text.begins_with(TranslationServer.translate("Phone language")),
			"%s: Settings fits the phone screen (Done at %s) and the Language button reads \"%s\"" % [lang, done[0].get_global_rect().end.y if done.size() else -1, lang_b.text])
		menu.queue_free()
		await get_tree().process_frame
	I18n.apply("pt")
	var l := Label.new()
	add_child(l)
	l.text = "Practice"
	check(l.text == "Practice" and tr("Practice") != "Practice", "a label keeps English underneath and shows Portuguese (%s)" % tr("Practice"))
	check(tr("All (3)") == "Todos (3)" and tr("Challenge Ayo") == "Desafiar Ayo", "text built with a value is translated with it (%s, %s)" % [tr("All (3)"), tr("Challenge Ayo")])
	check(tr("Something we never translated") == "Something we never translated", "untranslated text stays English")
	# picking a language in Settings changes what is already on screen (first review 2026-12-16: it stayed English)
	App.set_language("en")
	var shown := UI.label("Practice", 30)
	add_child(shown)
	await get_tree().process_frame
	var en_w := shown.get_minimum_size().x
	App.set_language("pt")
	await get_tree().process_frame
	var pt_ref := UI.label("Treino", 30)
	add_child(pt_ref)
	await get_tree().process_frame
	check(absf(shown.get_minimum_size().x - pt_ref.get_minimum_size().x) < 1.0 and absf(shown.get_minimum_size().x - en_w) >= 1.0,
		"a label already on screen switches language (%.0f px, Treino %.0f px, Practice %.0f px)" % [shown.get_minimum_size().x, pt_ref.get_minimum_size().x, en_w])
	shown.queue_free()
	pt_ref.queue_free()
	# ...and the menu behind Settings is built again in it: words fitted to the new language, Settings still open
	App.set_language("en")
	var home: Node = load("res://scenes/menu/menu.tscn").instantiate()
	get_tree().root.add_child(home)
	get_tree().current_scene = home
	await get_tree().create_timer(1.0).timeout
	if home.has_method("_close"): home._close()
	home._open("settings")
	await get_tree().create_timer(.4).timeout
	# the language list: every choice on screen at once, big enough to tap, words inside their buttons
	# (phone 2026-12-16: the drop-down was tiny, ran off the bottom and could not scroll)
	var lang_b: Button = home.find_child("Language", true, false)
	lang_b.pressed.emit()
	await get_tree().create_timer(.4).timeout
	var card: Node = home.find_child("LanguagePicker", true, false)
	var screen := Rect2(Vector2.ZERO, Vector2(get_tree().root.size))
	var choices: Array = card.find_children("Lang_*", "Button", true, false) if card != null else []
	var off_screen := choices.filter(func(c): return not screen.encloses(c.get_global_rect()))
	var small := choices.filter(func(c): return c.size.y < 64 or c.get_theme_font_size("font_size") < 24)
	check(choices.size() == I18n.LANGS.size() + 1 and off_screen.is_empty() and small.is_empty() and _overflows(card).is_empty(),
		"the language list shows all %d choices on screen, large, words inside (off screen %s, small %s)" % [choices.size(), off_screen.map(func(c): return c.name), small.map(func(c): return c.name)])
	check(card != null and card.find_child("Lang_zh", true, false).language == "zh",
		"the Chinese choice is marked Chinese, so a phone in another language draws it with its Chinese font")
	# Back with the list open takes the list away with Settings (second review: it was left on screen)
	# as the phone sends one press: twice, 3 ms apart, to App and then the menu
	get_tree().root.propagate_notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	get_tree().root.propagate_notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	await get_tree().create_timer(.3).timeout
	check(home.find_child("LanguagePicker", true, false) == null and home.find_child("Language", true, false) == null,
		"Back closes Settings and the language list together, and the app stays open")
	home._open("settings")
	await get_tree().create_timer(.4).timeout
	home.find_child("Language", true, false).pressed.emit()
	await get_tree().create_timer(.4).timeout
	card = home.find_child("LanguagePicker", true, false)
	var pt_choice: Button = card.find_child("Lang_pt", true, false)
	pt_choice.pressed.emit()
	await get_tree().create_timer(1.5).timeout
	var now := get_tree().current_scene
	var reopened: bool = now != null and now != home and now.find_child("Language", true, false) != null
	var after: Array = _overflows(now) if now != null else ["no menu"]
	check(reopened and after.is_empty() and I18n.active == "pt",
		"a new language rebuilds the menu with Settings open, and its words fit (rebuilt %s, sticking out %s)" % [reopened, after.slice(0, 3)])
	if now != null: now.queue_free()
	# a language picked during a game: Settings is built again in it (second review: words kept the old fit)
	App.set_language("en")
	App.launch = {"game": "eight", "mode": "cpu", "level": "medium", "cue": "oak"}
	var g: Node = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(2.0).timeout
	g._open_settings()
	await get_tree().create_timer(.4).timeout
	var first = g.modal
	App.set_language("pt")
	g._apply_setting("language")
	await get_tree().create_timer(.5).timeout
	check(g.modal != null and first != null and g.modal.root != first.root and is_instance_valid(g.modal.root) and g.modal.root.is_inside_tree(),
		"a new language during a game builds Settings again")
	g.queue_free()
	await get_tree().process_frame
	# a name is shown as written ("Snow" stays "Snow" in Portuguese)
	var who: Label = UI.raw(UI.label("Snow", 30))
	var cloth: Label = UI.label("Snow", 30)
	add_child(who)
	add_child(cloth)
	await get_tree().process_frame
	check(TranslationServer.translate("Snow") != "Snow" and absf(who.get_minimum_size().x - cloth.get_minimum_size().x) >= 1.0,
		"a player's name is not translated (Snow, cloth %s)" % TranslationServer.translate("Snow"))
	who.queue_free()
	cloth.queue_free()
	App.set_language("auto")
	# Android's font list names the Chinese font only for Chinese text: the app reads it from there (Samsung A16 lines)
	var axis := '<family lang="zh-Hans">\n<font weight="400" index="0">NotoSansSC-VF.ttf<axis tag="wght" stylevalue="400"/></font>\n</family>'
	check(I18n.chinese_face(axis) == ["NotoSansSC-VF.ttf", 0], "a Chinese font with settings inside its entry is found too (%s)" % [I18n.chinese_face(axis)])
	var xml := '<family lang="ja">\n<font weight="400" index="0">NotoSansCJK-Regular.ttc</font>\n</family>\n<family lang="zh-Hans">\n        <font weight="400" style="normal" index="2" postScriptName="SECCJKjp-Regular">\n             SECCJK-Regular.ttc\n        </font>\n'
	check(I18n.chinese_face(xml) == ["SECCJK-Regular.ttc", 2] and I18n.chinese_face("<familyset/>") == [],
		"the phone's Chinese font is found in its font list (%s)" % [I18n.chinese_face(xml)])
	I18n.apply("en")
	check(tr("Practice") == "Practice", "back to English")
	print("i18n_check failures=%d" % fails)
	finished = true
	get_tree().quit(1 if fails else 0)
