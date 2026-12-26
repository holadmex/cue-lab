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

## A plugin whose ad never reports closing: adBusy() stays true.
class StuckAd extends RefCounted:
	func showAd(_k: String) -> bool:
		return true
	func adSeq() -> int:
		return 7
	func adBusy() -> bool:
		return true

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
	Shop.native = StuckAd.new()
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
	got.clear()
	Shop.run_ad("interstitial", func(o): got.append(o))   # the game had focus all along: the ad never took the screen
	Shop._ad_req.at = Time.get_ticks_msec() - Shop.AD_STUCK_FG_MS - 1
	check(not Shop.ad_busy() and got == ["lost"], "an ad that never took focus from the game: settled after 15 s too")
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
	print("native_has failures=%d" % fails)
	get_tree().quit(1 if fails > 0 else 0)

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
