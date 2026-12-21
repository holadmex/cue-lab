extends Node
## The business side (autoload Shop): a port of the app's store.mjs (products, grants, launch offer), economy.mjs (ad
## pacing, cue passes) and CueSession, plus the bridge to the CueLabStore Android plugin (Google Play Billing + AdMob,
## android-plugin/). No in-game currency. Everything is kept on the device (user://shop.json); owned products are
## replaced by Google Play's own list on every start, so refunds take them away again.
##
## Google Play policy (kept from the Play app): purchases only through Play Billing and acknowledged; Restore purchases;
## prices from Google Play; ads only after Google's consent form, never during play or practice, none in a new
## player's first 10 games, at most one every 10 finished games and never within 3 minutes; rewarded ads only when the
## player asks, with the reward stated. Test builds use Google's public test ad IDs, never Cue Lab's real ones.

signal changed                                  # owned / prices / passes changed: redraw store UI
signal purchase_done(id: String, state: String, message: String)
signal restore_done(state: String, message: String)

# ---------------------------------------------------------------- store.mjs
const PRODUCTS := {
	"remove_ads": {"title": "Remove ads", "usd": "$4.99", "grants": ["ads"]},
	"ai_coach": {"title": "AI COACH", "usd": "$3.99", "grants": ["coach"]},
	"bank_guide": {"title": "Bank guide", "usd": "$2.99", "grants": ["bank"]},
	"tcp": {"title": "TCP", "usd": "$2.99", "grants": ["tcp"]},
	"training_pack": {"title": "Training Pack", "usd": "$4.49", "grants": ["bank", "tcp"]},
	"cue_carbon": {"title": "Carbon cue", "usd": "$1.99", "grants": ["carbon"]},
	"cue_diamond": {"title": "Diamond cue", "usd": "$4.99", "grants": ["diamond"]},
	"cue_lab_pro": {"title": "Cue Lab Pro", "usd": "$9.99", "grants": ["ads", "coach", "bank", "tcp", "carbon", "diamond"]},
	# the same bundle at half price, offered only in a player's first week
	"cue_lab_pro_launch": {"title": "Cue Lab Pro", "usd": "$4.99", "grants": ["ads", "coach", "bank", "tcp", "carbon", "diamond"]},
}
const FEATURE_PRODUCT := {"bank": "bank_guide", "tcp": "tcp", "coach": "ai_coach"}
const CUE_PRODUCT := {"carbon": "cue_carbon", "diamond": "cue_diamond"}
const PRO_GRANTS := ["ads", "coach", "bank", "carbon", "diamond"]
const LAUNCH_DAYS := 7
const DAY_MS := 86400000

# ---------------------------------------------------------------- economy.mjs
const AD_POLICY := {"firstFreeMatches": 10, "everyMatches": 10, "watchEvery": 3, "minGapMs": 3 * 60 * 1000}
const FEATURES := {
	"bank": {"title": "Bank guide", "text": "Shows the bank path into the pocket, with the rail point to aim at."},
	"tcp": {"title": "TCP · contact point", "text": "Shows the exact contact point on the object ball."},
}

## Google's public test ad units (any app may use them); Cue Lab's real ones only in a store build (App.LOCAL_BUILD false).
const TEST_ADS_ANDROID := {"interstitial": "ca-app-pub-3940256099942544/1033173712", "rewarded": "ca-app-pub-3940256099942544/5224354917"}
const REAL_ADS_ANDROID := {"interstitial": "ca-app-pub-2818382823189788/4057637729", "rewarded": "ca-app-pub-2818382823189788/6053566472"}
const TEST_ADS_IOS := {"interstitial": "ca-app-pub-3940256099942544/4411468910", "rewarded": "ca-app-pub-3940256099942544/1712485313"}
## Real iOS AdMob ad unit IDs (used only on `ios_prod` release builds when App.LOCAL_BUILD is false).
const REAL_ADS_IOS := {"interstitial": "ca-app-pub-2818382823189788/6310052504", "rewarded": "ca-app-pub-2818382823189788/6408631566"}
const SAVE := "user://shop.json"

var wallet := {"matchesPlayed": 0, "matchesSinceAd": 0, "watchSinceAd": 0, "lastAdAt": 0, "adsRemoved": false, "rentals": {}}
var purchases: Array = []
var grants := {}
var prices := {}                 # product id -> Google Play's price text in the player's currency
var first_seen := 0              # ms; the launch week counts from here (or the install date, whichever is earlier)
var features := {"bank": {"owned": false, "passes": 0}, "tcp": {"owned": false, "passes": 0}}
var session_kind := ""           # CueSession: one rewarded ad = one match or practice session with a cue
var session_active := {}
var native = null                # the CueLabStore Android plugin, when present
var _ad_done := Callable()
## The time our own ads are up: a match's shot clock gives it back (game.gd _process), so the reward ad for COACH no
## longer eats the player's shot (phone 2026-12-19, F5: 30 s -> 19 s over the ad). An ad that never reports closing
## stops holding the clock after AD_HOLD_MAX_MS.
const AD_HOLD_MAX_MS := 120000
var ad_open_at := 0              # ms when an ad of ours opened; 0 when none is up
var ad_ms := 0                   # all the time our ads have been up so far (ms)

func ad_up() -> bool:
	return ad_open_at > 0 and Time.get_ticks_msec() - ad_open_at < AD_HOLD_MAX_MS

func _ad_closed() -> void:
	if ad_open_at > 0:
		ad_ms += mini(Time.get_ticks_msec() - ad_open_at, AD_HOLD_MAX_MS)
		ad_open_at = 0
var _bought_now := {}            # id -> ms: kept 60 s even if an older restore answers late
var _restore_id := ""
## iOS TestFlight disables store/ads; iOS Production (custom feature "ios_prod") enables AdMob (+ StoreKit 2 when not "ios_ads_only").
var enabled := not OS.has_feature("local_offline") and (not OS.has_feature("ios") or OS.has_feature("ios_prod"))
var iap_enabled: bool:
	get: return enabled and not OS.has_feature("ios_ads_only")
var STORE_NAME := "App Store" if OS.has_feature("ios") else "Google Play"
var ACCOUNT_NAME := "Apple Account" if OS.has_feature("ios") else "Google account"

func _ready() -> void:
	_load()
	if first_seen <= 0:
		first_seen = _now()
		_save()
	if enabled and Engine.has_singleton("CueLabStore"):
		native = Engine.get_singleton("CueLabStore")
		native.store_event.connect(_on_native)
		var is_ios := OS.has_feature("ios")
		var ids: Dictionary = (TEST_ADS_IOS if App.LOCAL_BUILD else REAL_ADS_IOS) if is_ios else (TEST_ADS_ANDROID if App.LOCAL_BUILD else REAL_ADS_ANDROID)
		native.start(ids.interstitial, ids.rewarded)
		var installed := int(native.firstInstallTime())
		if installed > 0 and installed < first_seen:
			first_seen = installed
	_apply()

static func _now() -> int:
	return int(Time.get_unix_time_from_system() * 1000)

# ---------------------------------------------------------------- saved state
func _load() -> void:
	if not FileAccess.file_exists(SAVE):
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(SAVE))
	if not (d is Dictionary):
		return
	var w = d.get("wallet", {})
	if w is Dictionary:
		for k in ["matchesPlayed", "matchesSinceAd", "watchSinceAd", "lastAdAt"]:
			var v = w.get(k, 0)
			wallet[k] = int(v) if (v is int or v is float) and v >= 0 else 0
		wallet.adsRemoved = w.get("adsRemoved", false) == true
		if w.get("rentals") is Dictionary:
			for id in ["carbon", "diamond"]:
				if float(w.rentals.get(id, 0)) > 0:
					wallet.rentals[id] = 1
	purchases = clean_owned(d.get("purchases", []))
	first_seen = int(d.get("firstSeen", 0)) if (d.get("firstSeen", 0) is int or d.get("firstSeen", 0) is float) else 0
	var f = d.get("features", {})
	if f is Dictionary:
		for k in features:
			if f.get(k) is Dictionary:
				features[k].owned = f[k].get("owned", false) == true
				features[k].passes = maxi(0, int(f[k].get("passes", 0)))

func _save() -> void:
	var f := FileAccess.open(SAVE, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"wallet": wallet, "purchases": purchases, "firstSeen": first_seen, "features": features}))

# ---------------------------------------------------------------- products (store.mjs)
static func clean_owned(list) -> Array:
	var out := []
	if list is Array:
		for id in list:
			if id is String and PRODUCTS.has(id) and not out.has(id):
				out.append(id)
	return out

static func grants_of(owned: Array) -> Dictionary:
	var g := {}
	for id in clean_owned(owned):
		for x in PRODUCTS[id].grants:
			g[x] = true
	return g

func launch_offer_active(now := -1) -> bool:
	if now < 0:
		now = _now()
	return first_seen > 0 and now >= first_seen and now - first_seen < LAUNCH_DAYS * DAY_MS

func launch_days_left(now := -1) -> int:
	if now < 0:
		now = _now()
	return ceili(float(first_seen + LAUNCH_DAYS * DAY_MS - now) / DAY_MS) if launch_offer_active(now) else 0

func pro_product() -> String:
	return "cue_lab_pro_launch" if launch_offer_active() else "cue_lab_pro"

## A price from Google Play is shown as it is only if it looks like a price.
static func clean_price(p) -> Variant:
	if p is String and p.length() > 0 and p.length() <= 24 and RegEx.create_from_string("\\d").search(p) != null and not ("<" in p or ">" in p):
		return p
	return null

func price_of(id: String) -> String:
	return prices.get(id, PRODUCTS[id].usd)

func has(grant: String) -> bool:
	return grants.has(grant)

func has_all_pro() -> bool:
	if not enabled:
		return true
	return PRO_GRANTS.all(func(g): return grants.has(g))

## Everything the owned products unlock; Remove ads and the BANK / TCP ownership follow them.
func _apply() -> void:
	grants = grants_of(purchases)
	wallet.adsRemoved = grants.has("ads")
	for k in features:
		features[k].owned = grants.has(k)
	_save()
	changed.emit()

# ---------------------------------------------------------------- buying
## Test builds (App.LOCAL_BUILD) grant at once, clearly as a test: Google Play can't sell to this test app.
func buy(id: String) -> String:
	if not enabled or not PRODUCTS.has(id):
		return ""
	if purchases.has(id):
		return "You already own this."
	if App.LOCAL_BUILD:
		_on_purchase({"id": id, "state": "ok", "message": "", "test": true})
		return ""
	if native != null:
		native.buy(id)
		return "Opening %s…" % STORE_NAME
	return "Purchases are in the Cue Lab app on %s." % STORE_NAME

func restore() -> String:
	if not enabled:
		return ""
	if native == null:
		return "Restore purchases in the Cue Lab app from %s." % STORE_NAME
	_restore_id = str(_now())
	native.restore(_restore_id)
	return "Checking %s…" % STORE_NAME

func _on_native(kind: String, json: String) -> void:
	var d = JSON.parse_string(json)
	match kind:
		"products":
			if d is Dictionary:
				for id in d:
					var pr = clean_price(d[id].get("price") if d[id] is Dictionary else null)
					if PRODUCTS.has(id) and pr != null:
						prices[id] = pr
				changed.emit()
		"owned":
			_set_owned(d)
		"purchase":
			if d is Dictionary:
				_on_purchase(d)
		"restore":
			if d is Dictionary and str(d.get("requestId", "")) == _restore_id:
				if d.get("state") == "ok":
					_set_owned(d.get("owned", []))
					restore_done.emit("ok", "Purchases restored." if not purchases.is_empty() else "No purchases found on this %s." % ACCOUNT_NAME)
				else:
					restore_done.emit("error", "Couldn't reach %s. Try again." % STORE_NAME)
		"ad_finished":
			_ad_closed()
			var f := _ad_done
			_ad_done = Callable()
			if f.is_valid():
				f.call(d == true)
		"refresh":
			changed.emit()

## Google Play's own list (plus anything bought in the last minute).
func _set_owned(list) -> void:
	if App.LOCAL_BUILD:
		return   # test purchases live only on the device in test builds
	var recent := []
	for id in _bought_now:
		if _now() - int(_bought_now[id]) < 60000:
			recent.append(id)
	purchases = clean_owned((list if list is Array else []) + recent)
	_apply()

func _on_purchase(r: Dictionary) -> void:
	var id := str(r.get("id", ""))
	var state := str(r.get("state", ""))
	if (state == "ok" or state == "owned") and PRODUCTS.has(id):
		_bought_now[id] = _now()
		if not purchases.has(id):
			purchases.append(id)
		_apply()
		var g: Array = PRODUCTS[id].grants
		if g.size() == 1 and App.CUES.has(g[0]):
			App.set_cue(g[0])
		var t: String = PRODUCTS[id].title
		purchase_done.emit(id, state, ("%s is already yours." % t) if state == "owned" else ("%s is yours. Thank you!" % t) + (" (test purchase)" if r.get("test", false) else ""))
		return
	var msg := ""
	match state:
		"pending":
			msg = "Payment pending. It unlocks as soon as %s confirms it." % STORE_NAME
		"owned":
			msg = "Already yours. Restoring it now."
		"cancel":
			msg = ""
		_:
			var m := str(r.get("message", ""))
			msg = "Purchase did not go through" + (" (%s)" % m.substr(0, 60) if m != "" else "") + ". If %s shows a charge, tap Restore purchases." % STORE_NAME
	purchase_done.emit(id, state, msg)

# ---------------------------------------------------------------- ads (economy.mjs)
## Full-screen ads only ever show between games, through this check.
func interstitial_due(kind: String) -> bool:
	if not enabled or wallet.adsRemoved:
		return false
	if _now() - int(wallet.lastAdAt) < AD_POLICY.minGapMs:
		return false
	if kind == "watch":
		return wallet.watchSinceAd >= AD_POLICY.watchEvery
	return wallet.matchesPlayed >= AD_POLICY.firstFreeMatches and wallet.matchesSinceAd >= AD_POLICY.everyMatches

## True when finishing the current match/watch could legitimately trigger an interstitial (ignores minGapMs so ads preload before a long match crosses the 3-min gap).
func interstitial_eligible_next(kind := "match") -> bool:
	if not enabled or wallet.adsRemoved:
		return false
	if kind == "watch":
		return wallet.watchSinceAd + 1 >= AD_POLICY.watchEvery
	return wallet.matchesPlayed + 1 >= AD_POLICY.firstFreeMatches and wallet.matchesSinceAd + 1 >= AD_POLICY.everyMatches

## Just-in-time preload: only request an interstitial when this session can actually show one.
func preload_interstitial_if_eligible(kind := "match") -> void:
	if native != null and native.has_method("preloadAd") and interstitial_eligible_next(kind):
		native.preloadAd("interstitial")

## Just-in-time preload: request a rewarded ad only when entering a screen offering rewarded unlocks.
func preload_rewarded() -> void:
	if enabled and not has_all_pro() and native != null and native.has_method("preloadAd"):
		native.preloadAd("rewarded")

func ad_shown() -> void:
	wallet.lastAdAt = _now()
	wallet.matchesSinceAd = 0
	wallet.watchSinceAd = 0
	_save()

## A finished 1-on-1 (computer or online) or friend game: counts towards ad pacing only.
func finish_match() -> void:
	wallet.matchesPlayed += 1
	wallet.matchesSinceAd += 1
	_save()

func finish_watch() -> void:
	wallet.watchSinceAd += 1
	_save()

## Ads exist with the Android plugin; test builds without it show a labelled test ad instead.
func ads_available() -> bool:
	return enabled and (native != null or App.LOCAL_BUILD)

## Shows an ad; on_done(rewarded: bool) runs when it closes. False when none can show (on_done is not called).
func run_ad(kind: String, on_done: Callable) -> bool:
	if not enabled:
		return false
	if native != null:
		_ad_done = on_done
		var shown := bool(native.showAd(kind))
		if not shown:
			_ad_done = Callable()
		else:
			ad_open_at = Time.get_ticks_msec()
		return shown
	if App.LOCAL_BUILD:
		ad_open_at = Time.get_ticks_msec()
		_test_ad(kind, on_done)
		return true
	return false

## A rewarded ad the player asked for: on_reward only after watching to the end. Returns a note to show, or "".
## on_no_ad: called instead of the "No ad is ready" note when no ad could be shown (COACH gives a capped free shot).
## An ad that closes unearned within NO_SHOW_MS of opening never really showed (failed to show, no activity): that is
## "no ad" too (first review R2), not "watch to the end".
const NO_SHOW_MS := 1500
## A second tap this soon after an ad opened is that ad's (it covers the game within a moment). Later, the ad's close
## report was lost: the tap goes on as usual instead of doing nothing for minutes (second review F4).
const SECOND_TAP_MS := 5000
func rewarded_ad(on_reward: Callable, on_note: Callable, on_no_ad := Callable()) -> void:
	if App.OFFLINE or not enabled:   # Godot local, and iPhone while it has no ads: the reward without an ad
		on_reward.call()
		return
	if _ad_done.is_valid() and ad_open_at > 0 and Time.get_ticks_msec() - ad_open_at < SECOND_TAP_MS:
		return   # a second tap while the first ad opens: that ad keeps its reward, and nothing is given twice (first review R3)
	var opened := [0]
	var ok := run_ad("rewarded", func(earned: bool):
		if earned:
			wallet.lastAdAt = _now()   # counts as an ad, so a full-screen one never follows straight after
			_save()
			on_reward.call()
		elif on_no_ad.is_valid() and opened[0] > 0 and Time.get_ticks_msec() - opened[0] < NO_SHOW_MS:
			on_no_ad.call()
		else:
			on_note.call("Watch the ad to the end to get the reward."))
	if ok:
		opened[0] = maxi(1, ad_open_at)
	if not ok and enabled:
		if native != null:
			preload_rewarded()
			if on_no_ad.is_valid():
				on_no_ad.call()
				return
		on_note.call("No ad is ready yet. Try again in a moment." if native != null else "Ads with rewards are in the Cue Lab app on %s." % STORE_NAME)

## Between games: shows a due interstitial, then runs next (straight away when none is due).
func between_games(kind: String, next: Callable) -> void:
	if interstitial_due(kind) and run_ad("interstitial", func(_r): next.call()):
		ad_shown()
		return
	next.call()

func privacy_required() -> bool:
	return native != null and bool(native.privacyOptionsRequired())

func show_privacy_options() -> void:
	if native != null:
		native.showPrivacyOptions()

## Test builds without the plugin: a clearly labelled test ad (app showTestAd), closable after 5 s.
func _test_ad(kind: String, on_done: Callable) -> void:
	var layer := CanvasLayer.new()
	layer.layer = 120
	var bg := ColorRect.new()
	bg.color = Color(0, 0, 0, .92)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(bg)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 30)
	box.add_child(UI.label("TEST AD · REWARDED" if kind == "rewarded" else "TEST AD", 54, UI.GOLD))
	box.add_child(UI.label("Real ads appear in the Cue Lab app from %s." % STORE_NAME, 26, UI.MUTED, false))
	var btn := UI.button("Close in 5", "dark", 32, 360)
	btn.disabled = true
	box.add_child(UI.row([btn]))
	bg.add_child(box)
	box.position = Vector2(-500, -150)
	box.size = Vector2(1000, 300)
	get_tree().root.add_child(layer)
	var n := [5]
	var t := Timer.new()
	t.wait_time = 1.0
	layer.add_child(t)
	t.timeout.connect(func():
		n[0] -= 1
		if n[0] > 0:
			btn.text = "Close in %d" % n[0]
			return
		t.stop()
		btn.disabled = false
		btn.text = "Collect reward" if kind == "rewarded" else "Close")
	t.start()
	btn.pressed.connect(func():
		layer.queue_free()
		_ad_closed()
		on_done.call(true))

# ---------------------------------------------------------------- cue passes (CueSession)
func rent_cue(id: String) -> void:
	wallet.rentals[id] = 1
	wallet.lastAdAt = _now()
	_save()
	changed.emit()

func owns_cue(id: String) -> bool:
	return id == "oak" or grants.has(id) or not enabled

func pass_available(id: String) -> bool:
	return session_active.has(id) or int(wallet.rentals.get(id, 0)) > 0

## A match or practice session starts: a cue on a pass uses it up (one pass = one session).
func begin_session(kind: String) -> void:
	if kind == "practice" and session_kind == "practice":
		return
	end_session()
	session_kind = kind
	var id: String = App.launch.get("cue", "oak")
	if not owns_cue(id) and not App.timed_cue(id) and not (App.LOCAL_BUILD and App.unlock_all):
		if not session_active.has(id) and int(wallet.rentals.get(id, 0)) > 0:
			wallet.rentals[id] = int(wallet.rentals[id]) - 1
			session_active[id] = true
			_save()

func end_session() -> void:
	session_kind = ""
	session_active.clear()

# ---------------------------------------------------------------- BANK / TCP passes
## Owned, or a pass from a rewarded ad (2 games). In practice the tools stay free to learn them.
func feature_access(k: String, match_pass: bool) -> bool:
	return not enabled or (App.LOCAL_BUILD and App.unlock_all) or features[k].owned or match_pass or features[k].passes > 0

## Uses one pass for this match; returns true when the tool may be on now.
func use_feature_pass(k: String) -> bool:
	if features[k].passes <= 0:
		return false
	features[k].passes -= 1
	_save()
	return true

func add_feature_passes(k: String, n := 2) -> void:
	features[k].passes += n
	wallet.lastAdAt = _now()
	_save()
	changed.emit()
