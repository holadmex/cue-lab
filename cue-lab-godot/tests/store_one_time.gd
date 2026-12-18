extends Node
## The Cue Lab Pro offer says it is paid once (a 1-star review, Arabic, 2026-12-15: "charging money every week"; the
## menu banner read "<price> · launch week, N days left"). The banner and the store put "one-time" by the price, the
## store says there is no subscription, and no line about the offer says "week", in English and in every language.
const I18n := preload("res://core/i18n.gd")
var fails := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: fails += 1

func _texts(n: Node, acc: Array) -> Array:
	if n is Label or n is Button: acc.append(str(n.text))
	for ch in n.get_children(): _texts(ch, acc)
	return acc

## the word "week" in each language as the old offer text said it ("launch week")
const WEEK := {"en": "week", "ar": "أسبوع", "es": "semana", "id": "minggu", "it": "settimana", "pt": "semana", "tr": "hafta", "zh": "周", "zh_Hant": "週",
	"vi": "tuần", "th": "สัปดาห์", "fil": "linggo"}
## and "one-time" as the new text must say it
const ONCE := {"en": "one-time", "ar": "لمرة واحدة", "es": "pago único", "id": "sekali bayar", "it": "una tantum", "pt": "pagamento único", "tr": "tek seferlik", "zh": "一次性", "zh_Hant": "一次性",
	"vi": "một lần", "th": "ครั้งเดียว", "fil": "isang beses"}

func _ready() -> void:
	var had_name: String = App.profile_name
	App.profile_name = ""
	var menu = load("res://scenes/menu/menu.tscn").instantiate()
	add_child(menu)
	await get_tree().create_timer(0.7).timeout
	menu._close()
	App.profile_name = had_name
	# the launch offer as on day one, whatever this machine's own save says (second review R19-F2: a kept save past
	# its 7 days showed the full price only)
	var saved: int = Shop.first_seen
	Shop.first_seen = Shop._now() - 60000
	check(Shop.pro_product() == "cue_lab_pro_launch" and Shop.launch_days_left() == Shop.LAUNCH_DAYS, "the launch offer is on (%d days)" % Shop.launch_days_left())
	var lines := {}
	for d in [Shop.LAUNCH_DAYS, 2, 1, 0]:   # 0: the launch week is over, the full price shows
		Shop.first_seen = Shop._now() - (Shop.LAUNCH_DAYS - d) * Shop.DAY_MS - 60000
		check(Shop.launch_days_left() == d, "set up: %d days left (%d)" % [d, Shop.launch_days_left()])
		lines[d] = [menu._pro_text(), Shop.price_of(Shop.pro_product())]
	Shop.first_seen = Shop._now() - 60000   # the store drawn on day one: the LAUNCH OFFER badge
	menu._store()
	await get_tree().create_timer(0.3).timeout
	var store: Array = _texts(menu._popup.root, [])
	Shop.first_seen = saved
	var badge: String = store.filter(func(s): return "DAYS LEFT" in s or "DAY LEFT" in s).front() if store.any(func(s): return "DAYS LEFT" in s or "DAY LEFT" in s) else ""
	for d in lines:
		check(("%s one-time" % lines[d][1]) in lines[d][0] and not "week" in lines[d][0].to_lower(), "banner (%d days left): one-time by the price, no 'week' [%s]" % [d, lines[d][0]])
	check(store.has("One-time payment, no subscription"), "store: says one-time payment, no subscription")
	check(badge != "" and not "WEEK" in badge, "store badge: no 'week' [%s]" % badge)
	for lang in I18n.LANGS:   # every language the app offers (round 33)
		if lang == "en":
			continue
		if not (WEEK.has(lang) and ONCE.has(lang)):
			check(false, "%s: the test knows its words for 'week' and 'one-time'" % lang)
			continue
		I18n.apply(lang)
		var shown := []
		for d in lines:
			shown.append(tr(lines[d][0]))
		shown.append(tr(badge))
		shown.append(tr("One-time payment, no subscription"))
		var bad := shown.filter(func(s): return WEEK[lang] in s)
		var once := shown.slice(0, lines.size()).all(func(s): return ONCE[lang] in s)
		var untranslated := shown.filter(func(s): return "launch" in s.to_lower() or "One-time" in s or "one-time" in s)
		check(bad.is_empty() and once and untranslated.is_empty(), "%s: one-time in every banner line, no '%s', nothing left in English %s" % [lang, WEEK[lang], shown])
	I18n.apply("en")
	print("STORE_ONE_TIME " + ("OK" if fails == 0 else "FAILED %d" % fails))
	get_tree().quit(1 if fails else 0)
