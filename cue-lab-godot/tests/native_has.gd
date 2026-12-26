extends Node
## The store plugin's methods as the game asks for them (core/app.gd App.native_has). On a phone the plugin is a
## JNISingleton: has_method() is false for its Java methods and only has_java_method() answers, so every check written
## as native.has_method("...") was false on a phone (26 Dec: usage statistics never started, no Settings switch, and
## the ad preload / numbered-attempt checks never ran). Desktop stand-ins have real methods, which hid it.
var fails := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

## Behaves like a JNISingleton: the plugin's methods are known only to has_java_method.
class JniLike extends RefCounted:
	func has_java_method(m: StringName) -> bool:
		return str(m) in ["metricsEvent", "metricsStart", "metricsStatus", "preloadAd", "adSeq", "adBusy"]

## A plugin like CueLabStore.java's AdSlot: one ad at a time, numbered; an attempt's end frees the slot only while it
## holds it; adRelease(seq) frees only that attempt. Its ads here never report closing unless the test says so.
class GuardedAds extends RefCounted:
	var seq := 0
	var holder := 0      # the attempt holding the slot, 0 when free
	var releases := 0
	func showAd(_k: String) -> bool:
		if holder != 0:
			return false
		seq += 1
		holder = seq
		return true
	func adSeq() -> int:
		return seq
	func adBusy() -> bool:
		return holder != 0
	func adRelease(n: int) -> void:
		if holder == n:
			holder = 0
			releases += 1
	func end(n: int) -> void:   # the SDK's own close of attempt n
		if holder == n:
			holder = 0

## A desktop test stand-in: real methods.
class StandIn extends RefCounted:
	func preloadAd(_k: String) -> void:
		pass

func _ready() -> void:
	var jni := JniLike.new()
	check(not jni.has_method("metricsEvent"), "a JNISingleton's Java method is not an Object method (has_method is false)")
	for m in ["metricsEvent", "preloadAd", "adSeq", "adBusy"]:
		check(App.native_has(jni, m), "found through has_java_method: " + m)
	check(not App.native_has(jni, "noSuchMethod"), "a method the plugin lacks: not found")
	check(App.native_has(StandIn.new(), "preloadAd"), "a stand-in's own method: found")
	check(not App.native_has(StandIn.new(), "adSeq"), "a stand-in without it: not found")
	check(not App.native_has(null, "preloadAd"), "no plugin: not found")

	# a plugin that numbers its ads but never reports this one closed (adBusy stays true). An ad really on screen holds
	# the game's focus, so it is never cut off however long; once the game has had focus 15 s while the plugin still
	# says "showing", the attempt is stuck and settled as lost, so the screen after an interstitial opens (O66-1/F66-1)
	var was_native = Shop.native
	var was_enabled: bool = Shop.enabled
	var was_takes: bool = Shop.ad_takes_focus
	check(Shop.ad_takes_focus == (OS.get_name() == "Android"), "the focus rule is on for Android only (on iOS an ad leaves the game its focus)")
	Shop.ad_takes_focus = true   # Android from here
	var plug := GuardedAds.new()
	Shop.native = plug
	Shop.enabled = true
	Shop._ad_req = {}
	var got := []
	var started := Shop.run_ad("interstitial", func(o): got.append(o))
	Shop._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)   # the ad's own window takes focus
	Shop._ad_req.at = Time.get_ticks_msec() - 300000
	check(started and Shop.ad_busy() and got.is_empty(), "an ad on screen 300 s (the game without focus): still busy, never cut off")
	Shop._notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	Shop._focus_in_at = Time.get_ticks_msec() - 5000
	check(Shop.ad_busy() and got.is_empty(), "the game back in focus 5 s, the plugin still says showing: still busy")
	Shop._focus_in_at = Time.get_ticks_msec() - Shop.AD_STUCK_FG_MS - 1
	check(not Shop.ad_busy() and got == ["lost"], "back in focus 15 s and never closed: settled as lost, its next step runs once")
	check(not Shop.ad_busy() and got.size() == 1, "and stays settled")
	check(not plug.adBusy() and plug.releases == 1, "and the plugin's slot is released for that attempt (recheck 26 Dec §1)")
	var seq_a: int = plug.seq

	# the next ad is accepted after the loss; the lost one's delayed and duplicated reports never free it
	var got_b := []
	Shop.wallet.matchesSinceAd = 5
	check(Shop.run_ad("interstitial", func(o): got_b.append(o)) and plug.adBusy() and Shop.ad_busy(), "after the loss the next ad is accepted and shows")
	var seq_b: int = plug.seq
	_ev("ad_shown", seq_a, "interstitial")
	check(Shop.wallet.matchesSinceAd == 0, "the lost ad's late 'shown' counts it: it was displayed")
	Shop.wallet.matchesSinceAd = 3
	_ev("ad_shown", seq_a, "interstitial")
	check(Shop.wallet.matchesSinceAd == 3, "a duplicated late 'shown' counts nothing more")
	plug.end(seq_a)
	_ev("ad_finished", seq_a, "interstitial", "closed")
	_ev("ad_finished", seq_a, "interstitial", "closed")
	check(plug.adBusy() and Shop.ad_busy() and got == ["lost"] and got_b.is_empty(), "its late and duplicated close free neither the newer ad nor run its next step again")
	plug.adRelease(seq_a)
	check(plug.adBusy() and plug.releases == 1, "a late release of the old number frees nothing")
	plug.end(seq_b)
	_ev("ad_finished", seq_b, "interstitial", "closed")
	check(not plug.adBusy() and not Shop.ad_busy() and got_b == ["closed"], "the newer ad's own close ends it, once")

	# a rewarded ad lost the same way: released, the next ad shows, its late reward is paid once
	var got_r := []
	Shop.run_ad("rewarded", func(o): got_r.append(o))
	var seq_r: int = plug.seq
	Shop._ad_req.at = Time.get_ticks_msec() - 300000
	Shop._focus_in_at = Time.get_ticks_msec() - Shop.AD_STUCK_FG_MS - 1
	check(not Shop.ad_busy() and got_r == ["lost"] and not plug.adBusy(), "a stuck rewarded ad: lost and released")
	var got_n := []
	check(Shop.run_ad("rewarded", func(o): got_n.append(o)), "the next rewarded ad is accepted")
	_ev("ad_earned", seq_r, "rewarded")
	_ev("ad_earned", seq_r, "rewarded")
	plug.end(seq_r)
	_ev("ad_finished", seq_r, "rewarded", "earned")
	check(got_r == ["lost", "earned"] and got_n.is_empty() and plug.adBusy(), "the lost one's late reward is paid once (not to the newer ad), and frees nothing")
	plug.end(plug.seq)
	_ev("ad_finished", plug.seq, "rewarded", "closed")
	check(got_n == ["closed"] and not Shop.ad_busy(), "the newer one ends on its own close")

	got.clear()
	Shop.run_ad("interstitial", func(o): got.append(o))   # the game had focus all along: the ad never took the screen
	Shop._ad_req.at = Time.get_ticks_msec() - Shop.AD_STUCK_FG_MS - 1
	check(not Shop.ad_busy() and got == ["lost"] and not plug.adBusy(), "an ad that never took focus from the game: settled and released after 15 s too")

	# iOS: the ad is drawn over the game, which keeps its focus; the plugin's word stands however long, nothing is freed
	Shop.ad_takes_focus = false
	got.clear()
	var rel_before: int = plug.releases
	Shop.run_ad("rewarded", func(o): got.append(o))
	Shop._notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	Shop._ad_req.at = Time.get_ticks_msec() - 200000
	Shop._focus_in_at = Time.get_ticks_msec() - 200000
	check(Shop.ad_busy() and got.is_empty() and plug.adBusy() and plug.releases == rel_before, "iOS: a 30 s rewarded ad (the game in focus throughout) is never cut off or released (O67-1)")
	plug.end(plug.seq)
	_ev("ad_earned", plug.seq, "rewarded")
	_ev("ad_finished", plug.seq, "rewarded", "earned")
	check(got == ["earned"] and not Shop.ad_busy(), "iOS: it ends on its own report, the reward once")
	Shop.ad_takes_focus = was_takes
	Shop._ad_req = {}
	Shop._ad_closed()
	Shop._focused = false
	Shop.native = was_native
	Shop.enabled = was_enabled

	# no code asks the plugin with has_method() directly any more
	var bad: Array = []
	for dir in ["res://core", "res://scenes", "res://addons/cuelab_store"]:
		_scan(dir, bad)
	check(bad.is_empty(), "no direct has_method() on the store plugin %s" % str(bad))

	# the real Android plugin offers the release, freeing only the matching attempt (the stand-in above mirrors it)
	var java := FileAccess.get_file_as_string("res://android-plugin/src/main/java/com/cuelab/store/CueLabStore.java")
	var slot := FileAccess.get_file_as_string("res://android-plugin/src/main/java/com/cuelab/store/AdSlot.java")
	check(java.find("public void adRelease(int seq) {\n        if (adSlot.release(seq))") > 0 and slot.find("if (current == null || current.seq != n) return false;") > 0,
		"Android: adRelease frees the slot of that attempt only")
	print("native_has failures=%d" % fails)
	get_tree().quit(1 if fails > 0 else 0)

func _ev(kind: String, seq: int, ad_kind: String, result := "") -> void:
	Shop._on_native(kind, JSON.stringify({"kind": ad_kind, "seq": seq, "result": result if result != "" else kind.trim_prefix("ad_")}))

func _scan(dir: String, bad: Array) -> void:
	var re := RegEx.create_from_string("(\\bnative|\\bn)\\s*\\.\\s*has_method\\(")
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			var p := dir.path_join(f)
			var lines := FileAccess.get_file_as_string(p).split("\n")
			for i in lines.size():
				if re.search(lines[i]) != null:
					bad.append("%s:%d" % [p.trim_prefix("res://"), i + 1])
	for d in DirAccess.get_directories_at(dir):
		_scan(dir.path_join(d), bad)
