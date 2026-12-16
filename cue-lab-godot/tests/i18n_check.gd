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
	check(I18n.pick("auto", "zh_Hans_CN") == "zh" and I18n.pick("auto", "zh_CN") == "zh" and I18n.pick("auto", "zh_SG") == "zh", "Chinese phone (mainland, Singapore) -> Simplified Chinese")
	check(I18n.pick("auto", "zh-TW") == "zh_Hant" and I18n.pick("auto", "zh_HK") == "zh_Hant" and I18n.pick("auto", "zh_Hant_MO") == "zh_Hant",
		"Taiwan / Hong Kong / Macau phone -> Traditional Chinese (it got Simplified)")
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
		# the first screen of a new player: "Create your profile" (it stayed English on the iPhone, 2026-12-16)
		var host := Control.new()
		host.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(host)
		var names: Array = preload("res://core/faceoff.gd").META.values().map(func(m): return m.name)
		var english := []
		var prof_over := []
		# the new player's editor (with its username warning showing), then the profile view (first review R3)
		var keep_char: String = App.character
		var keep_me = Net.friends.me
		for pass_no in 3:
			var view := pass_no == 0
			if pass_no == 2:   # a player with a character and a friend tag: "Change", "Character: …", "Friend tag: …"
				App.character = "victor"
				Net.friends.me = {"tag": "Home"}
			preload("res://scenes/ui/profile.gd").open(host, func(): pass, func(_e): pass, false, view)
			await get_tree().create_timer(.4).timeout
			if view:
				for b in host.find_children("*", "Button", true, false):
					if b.text == "Continue":
						b.pressed.emit()   # no username yet: the rules for a username show
				await get_tree().process_frame
			for c in host.find_children("*", "Control", true, false):
				var shown := ""
				if (c is Label or c is Button) and c.is_visible_in_tree():
					shown = str(c.text)
				elif c is LineEdit:
					shown = str(c.placeholder_text)
				if lang != "en" and shown.strip_edges() != "" and shown not in names and shown != "×" and not shown.is_valid_int() and tr(shown) == shown:
					english.append(shown)
				if lang != "en" and shown.begins_with("Character: ") and "Veteran Pro" in tr(shown):
					english.append(tr(shown))   # the role inside it stayed English
				if shown.begins_with("Friend tag") and not tr(shown).ends_with("Home"):
					english.append(tr(shown))   # the tag is shown as written
			prof_over.append_array(_overflows(host).filter(func(t): return t not in names))   # a name sits under its face button
			for c in host.get_children():
				c.queue_free()
			await get_tree().process_frame
		App.character = keep_char
		Net.friends.me = keep_me
		check(english.is_empty() and prof_over.is_empty(), "%s: the new player's profile screen is translated and fits %s %s" % [lang, english.slice(0, 3), prof_over.slice(0, 3)])
		host.queue_free()
		await get_tree().process_frame
		# the game screen (stage 2): score bar, buttons, messages fit their boxes
		App.launch = {"game": "eight" if lang != "zh" else "snooker", "mode": "cpu", "level": "medium", "cue": "oak"}
		var g8: Node = load("res://scenes/game/game.tscn").instantiate()
		add_child(g8)
		await get_tree().create_timer(1.5).timeout
		var hud_over := _overflows(g8)
		check(hud_over.is_empty(), "%s: game screen text fits its box %s" % [lang, hud_over.slice(0, 4)])
		g8.queue_free()
		await get_tree().process_frame
	I18n.apply("pt")
	var l := Label.new()
	add_child(l)
	l.text = "Practice"
	check(l.text == "Practice" and tr("Practice") != "Practice", "a label keeps English underneath and shows Portuguese (%s)" % tr("Practice"))
	check(tr("All (3)") == "Todos (3)" and tr("Challenge Ayo") == "Desafiar Ayo", "text built with a value is translated with it (%s, %s)" % [tr("All (3)"), tr("Challenge Ayo")])
	var chip = load("res://scenes/game/hud.gd").PlayerChip.new()
	chip.who = "You"
	chip.text = "Open table"
	var named = load("res://scenes/game/hud.gd").PlayerChip.new()
	named.who = "Snow"
	check(chip.shown_name() == "Você" and chip.shown_text() == "Mesa aberta" and named.shown_name() == "Snow",
		"the drawn player cards are in the language, names as written (%s, %s, %s)" % [chip.shown_name(), chip.shown_text(), named.shown_name()])
	chip.free()
	named.free()
	check(tr("Something we never translated") == "Something we never translated", "untranslated text stays English")
	check(tr("Wrong ball first · 4 points to Alex · their turn") == "Bola errada primeiro · 4 pontos para Alex · vez do adversário",
		"a message made of parts is translated part by part (%s)" % tr("Wrong ball first · 4 points to Alex · their turn"))
	check(tr("Cue ball foul. Your turn · table as it lies.") == "Falta da bola branca. Sua vez · mesa como está.",
		"the most specific pattern wins over the catch-all (%s)" % tr("Cue ball foul. Your turn · table as it lies."))
	# first review of round 7
	check(tr("Potted 3, 5 · your shot") == "Encaçapou 3, 5 · sua tacada",
		"a value stays inside its own part (R7-1: %s)" % tr("Potted 3, 5 · your shot"))
	check(tr("No clean pot to the top left from here") == "Daqui não há encaçapada limpa na superior esquerda" and tr("Time up · Wrong ball first") == "Tempo esgotado · Bola errada primeiro"
		and tr("Yours was 1.5 cm too thin · green suggests bottom right") == "O seu ficou 1.5 cm fino demais · o verde sugere inferior direita",
		"the Coach's pocket and timer messages are translated (R7-5: %s / %s)" % [tr("No clean pot to the top left from here"), tr("Yours was 1.5 cm too thin · green suggests bottom right")])
	check(tr("Scratch") == "Branca encaçapada" and tr("Nominated: Red ball") == "Escolhida: Vermelha",
		"scratch says the white went in, the snooker red is a ball (R7-3/6: %s, %s)" % [tr("Scratch"), tr("Nominated: Red ball")])
	var game_src := FileAccess.get_file_as_string("res://scenes/game/game.gd")
	check(not game_src.contains('COLOUR_NAMES.get(int(nom), "Red")') and not game_src.contains('COLOUR_NAMES.get(int(b.id), "Red")'),
		"the game names a snooker red \"Red ball\", not the colour word (R7-6)")
	check(tr("Mr. Smith") == "Mr. Smith", "a catch-all with nothing translated leaves the text alone (R7-4: %s)" % tr("Mr. Smith"))
	I18n.keep_name("Home")
	I18n.keep_name("Red")
	check(tr("New frame · Home breaks") == "Novo frame · Home abre" and tr("4 points to Red") == "4 pontos para Red",
		"a player called Home or Red keeps the name inside messages (R7-2: %s, %s)" % [tr("New frame · Home breaks"), tr("4 points to Red")])
	check(tr("Home") == "Início", "the word itself is still translated where it is not a name")
	# second review: the messages exactly as the rules and the game write them
	check(tr("Wrong ball first. 4 points to Alex · Alex's turn") == "Bola errada primeiro. 4 pontos para Alex · Vez de Alex",
		"a foul message as the rules write it (%s)" % tr("Wrong ball first. 4 points to Alex · Alex's turn"))
	check(tr("Foul: Wrong ball first. Alex's turn.") == "Falta: Bola errada primeiro. Vez de Alex." and tr("Your turn.") == "Sua vez."
		and tr("Alex's turn — ball in hand.") == "Vez de Alex — bola na mão." and tr("Alex wins the frame.") == "Alex venceu o frame.",
		"sentences ending in a full stop are translated (%s / %s)" % [tr("Foul: Wrong ball first. Alex's turn."), tr("Alex wins the frame.")])
	check(tr("New frame · Alex breaks · You 2 – 1 Alex") == "Novo frame · Alex abre · Você 2 – 1 Alex"
		and tr("Frame complete · 45 points") == "Frame concluído · 45 pontos",
		"a longer message keeps its known parts whole (%s / %s)" % [tr("New frame · Alex breaks · You 2 – 1 Alex"), tr("Frame complete · 45 points")])
	check(tr("Wrong ball first. 4 points to you · Your turn") == "Bola errada primeiro. 4 pontos para você · Sua vez",
		"points to you reads as a sentence (%s)" % tr("Wrong ball first. 4 points to you · Your turn"))
	I18n.keep_name("Mr. Smith")
	check(tr("Mr. Smith's turn · solids") == "Vez de Mr. Smith · lisas" and tr("4 points to Mr. Smith") == "4 pontos para Mr. Smith",
		"a name with a full stop stays one name (%s / %s)" % [tr("Mr. Smith's turn · solids"), tr("4 points to Mr. Smith")])
	var friends_src := FileAccess.get_file_as_string("res://scenes/menu/menu.gd")
	check(friends_src.contains("func _fr_row(") and friends_src.contains("App.I18n.keep_name(title)"),
		"friends' names are kept as written from the friends list on")
	var loop = I18n.Patterned.new()
	loop.setup({"%s": "[%s]"})
	check(str(loop._get_message(&"abc", &"")) == "[abc]", "a pattern that is only a value does not loop for ever (R7-7)")
	I18n.apply("tr")
	check(tr("Wrong ball first · 4 points to Alex · their turn") == "Önce yanlış top · 4 puan Alex için · sıra rakipte",
		"Turkish keeps each part in its own order (R7-1: %s)" % tr("Wrong ball first · 4 points to Alex · their turn"))
	check(tr("4 points to Alex · Alex's turn") == "4 puan Alex için · Sıra Alex oyuncusunda",
		"a name slot does not swallow the next part (R7-1: %s)" % tr("4 points to Alex · Alex's turn"))
	I18n.apply("zh")
	check(tr("Mr. Jones") == "Mr. Jones", "Chinese leaves an untranslated full stop alone (R7-4: %s)" % tr("Mr. Jones"))
	I18n.keep_name("Dr. No")
	check(tr("Dr. No wins.") == "Dr. No 获胜。" and tr("4 points to Mr. Smith") == "4 分给Mr. Smith",
		"Chinese keeps a player's full stop (%s / %s)" % [tr("Dr. No wins."), tr("4 points to Mr. Smith")])
	I18n.apply("pt")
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
	check(card != null and card.find_child("Lang_zh", true, false).language == "zh_CN" and card.find_child("Lang_zh_Hant", true, false).language == "zh_TW",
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
	var both := xml + '<family lang="zh-Hant">\n<font weight="400" style="normal" index="3">\n NotoSansCJK-Regular.ttc\n</font>\n</family>'
	check(I18n.chinese_face(both, "zh-Hant") == ["NotoSansCJK-Regular.ttc", 3] and I18n.chinese_face(both) == ["SECCJK-Regular.ttc", 2],
		"the Traditional and Simplified Chinese fonts are told apart (%s)" % [I18n.chinese_face(both, "zh-Hant")])
	# a phone Chinese font reaches bold text emboldened (Chinese drew thin in bold labels), and comes off again
	var cjk := SystemFont.new()
	UI.add_script_font(cjk)
	var heavy: Array = UI.bold().fallbacks.filter(func(x): return x is FontVariation and x.base_font == cjk and x.variation_embolden > 0.5)
	check(heavy.size() == 1 and ThemeDB.fallback_font.fallbacks.has(cjk), "bold text gets the Chinese font emboldened")
	UI.remove_script_font(cjk)
	check(not ThemeDB.fallback_font.fallbacks.has(cjk) and UI.bold().fallbacks.filter(func(x): return x is FontVariation and x.base_font == cjk).is_empty(),
		"switching Chinese drops the old Chinese font")
	# second review: the chosen face of a font collection is the one drawn (Chinese drew Japanese letter shapes)
	var ttc := "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc"   # CI installs fonts-noto-cjk
	if FileAccess.file_exists(ttc):
		var sc := I18n.load_face(ttc, 2)
		var tc := I18n.load_face(ttc, 3)
		check(sc[0].get_font_name().ends_with("SC") and sc[1].get_font_name().ends_with("SC") and tc[0].get_font_name().ends_with("TC")
			and tc[1].get_font_name().ends_with("TC") and tc[1].get_embolden(0) > 0.5,
			"Simplified and Traditional Chinese draw their own letter shapes, bold too (%s / %s)" % [sc[1].get_font_name(), tc[0].get_font_name()])
		UI.add_script_font(tc[0], tc[1])
		check(UI.bold().fallbacks.has(tc[1]), "bold text gets the bold face of the same Chinese font")
		I18n._cjk = tc[0]
		I18n._cjk_tag = "zh-Hant"
		I18n.active = "pt"
		I18n.ensure_fonts("Android")
		check(I18n._cjk == null and not ThemeDB.fallback_font.fallbacks.has(tc[0]) and not UI.bold().fallbacks.has(tc[1]),
			"leaving Chinese lets the big Chinese font go")
	else:
		check(OS.get_environment("CI") == "", "the Chinese font collection is installed for this check")
	# iPhone: the app's own Chinese font (iOS's PingFang cannot be read by the font engine: empty boxes on the
	# Device Farm iPhone). Every Chinese character the app shows must be in it, or it draws a box on iPhones.
	for pair in [["zh", "zh-Hant", "res://assets/fonts/cjk_sc.otf", "Noto Sans CJK SC"], ["zh_Hant", "", "res://assets/fonts/cjk_tc.otf", "Noto Sans CJK TC"]]:
		var bundled: Font = load(pair[2])
		var missing := ""
		var words: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://locale/%s.json" % pair[0]))
		var english := "".join(words.keys())   # symbols the English text shows too (✎, 🔥) are not Chinese
		for v in words.values() + I18n.LANGS.values():   # the picker's "简体中文 / 繁體中文" too (first review)
			for ch in str(v):
				var u := ch.unicode_at(0)
				if u >= 0x2000 and not ch in english and not ThemeDB.fallback_font.has_char(u) and not bundled.has_char(u) and not ch in missing:
					missing += ch
		check(bundled != null and bundled.get_font_name() == pair[3] and missing == "",
			"%s: the app's Chinese font has every character the app shows (missing: \"%s\"; run assets/fonts/make_cjk_subset.py)" % [pair[0], missing])
	# everyday characters too, so players' Chinese names and typing draw on iPhone (user 2026-12-16)
	var sc_font: Font = load("res://assets/fonts/cjk_sc.otf")
	var tc_font: Font = load("res://assets/fonts/cjk_tc.otf")
	var name_chars := func(f: Font, text: String) -> String:
		var gone := ""
		for ch in text:
			if not f.has_char(ch.unicode_at(0)):
				gone += ch
		return gone
	var sc_gone: String = name_chars.call(sc_font, "我你他她爱说王李张刘陈杨黄赵周吴龙")
	var tc_gone: String = name_chars.call(tc_font, "我你他她愛說王李張劉陳楊黃趙周吳龍")
	check(not sc_font.has_char(0x2713) and not tc_font.has_char(0x2713) and not tc_font.has_char(0x3042),
		"symbols the English text uses (✓) keep their usual font; no Japanese kana in the Traditional font (second review)")
	check(sc_gone == "" and tc_gone == "", "common name and typing characters draw on iPhone (missing SC \"%s\", TC \"%s\")" % [sc_gone, tc_gone])
	# the fonts go in the iPhone builds only (Android uses the phone's own full Chinese font)
	var presets := ConfigFile.new()
	presets.load("res://export_presets.cfg")
	var wrong := []
	for sec in presets.get_sections():
		if sec.ends_with(".options") or not presets.has_section_key(sec, "platform"):
			continue
		var has_fonts: bool = "assets/fonts/*" in str(presets.get_value(sec, "exclude_filter", ""))
		if has_fonts != (presets.get_value(sec, "platform") == "Android"):
			wrong.append(presets.get_value(sec, "name"))
	check(wrong.is_empty(), "Chinese fonts left out of Android builds and kept in iPhone builds %s" % [wrong])
	I18n.apply("zh_Hant")
	I18n.ensure_fonts("iOS")
	var ios_tc = I18n._cjk
	var ios_bold: Array = UI.bold().fallbacks.filter(func(x): return x is FontVariation and x.base_font == ios_tc and x.variation_embolden > 0.5)
	check(ios_tc != null and ios_tc.resource_path.ends_with("cjk_tc.otf") and ThemeDB.fallback_font.fallbacks.has(ios_tc) and ios_bold.size() == 1,
		"iPhone Traditional Chinese uses the app's Traditional font, emboldened for bold text")
	I18n.apply("zh")
	I18n.ensure_fonts("iOS")
	check(I18n._cjk != null and I18n._cjk.resource_path.ends_with("cjk_sc.otf") and not ThemeDB.fallback_font.fallbacks.has(ios_tc),
		"iPhone Simplified Chinese swaps to the app's Simplified font")
	I18n.active = "pt"
	I18n.ensure_fonts("iOS")
	var names_drawn: bool = I18n._cjk != null and Array("简体中文繁體中文".split("")).all(func(ch): return I18n._cjk.has_char(ch.unicode_at(0)))
	check(names_drawn and not ThemeDB.fallback_font.fallbacks.has(ios_tc),
		"iPhone in another language: the small Simplified font stays for the picker's Chinese names, the Traditional one goes")
	I18n.ensure_fonts("Android")
	check(I18n._cjk == null, "Android in another language lets the Chinese font go")
	check(I18n.load_face(ProjectSettings.globalize_path("res://locale/pt.json"), 0).is_empty(),
		"a file the font engine cannot read is not taken as the Chinese font (first review)")
	I18n.apply("en")
	check(tr("Practice") == "Practice", "back to English")
	print("i18n_check failures=%d" % fails)
	finished = true
	get_tree().quit(1 if fails else 0)
