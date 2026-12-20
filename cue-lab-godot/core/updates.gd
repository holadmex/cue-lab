extends RefCounted
## "A new version is out": the menu reads a small file on the Cue Lab site once per launch
## (https://cuelab.holadmex.online/version.json, uploaded with the site when a release is live in the store):
##   {"android": {"latest": "1.1.0", "min": "1.0.12", "url": "https://play.google.com/...", "notes": "Smoother COACH"},
##    "ios":     {"latest": "1.0.1",  "min": "1.0",    "url": "https://apps.apple.com/...",   "notes": "..."}}
## latest > ours  → "Update available" (Update now / Later; Later waits a day for the same version).
## min > ours     → "Update needed" (no Later: this version can no longer play online with the new one).
const URL := "https://cuelab.holadmex.online/version.json"
const SAVE := "user://update.cfg"
const SNOOZE := 24 * 3600
const ANDROID_URL := "https://play.google.com/store/apps/details?id=com.holadmex.cuelab"
const TESTFLIGHT_URL := "itms-beta://"

## This build's store version number ("1.1.0" on Android & TestFlight, "1.0" on App Store iPhone).
static func ours() -> String:
	if OS.has_feature("ios_testflight"):
		return App.VERSION.trim_prefix("Cue Lab ")
	if OS.has_feature("ios"):
		return App.IOS_VERSION
	return App.VERSION.trim_prefix("Cue Lab ")

static func platform() -> String:
	if OS.has_feature("ios_testflight"):
		return "ios_testflight"
	return "ios" if OS.has_feature("ios") else "android"

## -1 / 0 / 1 for dotted version numbers ("1.0.9" < "1.0.16").
static func compare(a: String, b: String) -> int:
	var x := a.split(".")
	var y := b.split(".")
	for i in maxi(x.size(), y.size()):
		var p := int(x[i]) if i < x.size() else 0
		var q := int(y[i]) if i < y.size() else 0
		if p != q:
			return -1 if p < q else 1
	return 0

## What to show for this manifest: {} (nothing), or {kind: "available"|"required", latest, url, notes}.
## now / snoozed (the version the player put off and when) come in so the decision can be tested.
static func decide(manifest, mine: String, plat: String, now: int, snoozed := {}) -> Dictionary:
	if not (manifest is Dictionary) or not (manifest.get(plat) is Dictionary):
		return {}
	var m: Dictionary = manifest[plat]
	var latest := str(m.get("latest", ""))
	if latest == "" or compare(latest, mine) <= 0:
		return {}
	var fallback_url := ANDROID_URL if plat == "android" else (TESTFLIGHT_URL if plat == "ios_testflight" else "")
	var url := str(m.get("url", fallback_url))
	if url == "":
		return {}
	var url_ok := url.begins_with("https://") or (plat == "ios_testflight" and url.begins_with("itms-beta://"))
	if not url_ok:
		return {}
	var required := str(m.get("min", "")) != "" and compare(str(m.min), mine) > 0
	if not required and str(snoozed.get("version", "")) == latest and now - int(snoozed.get("at", 0)) < SNOOZE:
		return {}
	return {"kind": "required" if required else "available", "latest": latest, "url": url, "notes": str(m.get("notes", "")).left(120)}

static func snoozed() -> Dictionary:
	var c := ConfigFile.new()
	if c.load(SAVE) != OK:
		return {}
	return {"version": c.get_value("later", "version", ""), "at": c.get_value("later", "at", 0)}

static func snooze(version: String) -> void:
	var c := ConfigFile.new()
	c.set_value("later", "version", version)
	c.set_value("later", "at", int(Time.get_unix_time_from_system()))
	c.save(SAVE)

## Fetch the manifest (5 s, no retries; offline or any error = nothing to show).
static func fetch(parent: Node) -> Dictionary:
	var h := HTTPRequest.new()
	h.timeout = 5.0
	parent.add_child(h)
	if h.request(URL, ["Cache-Control: no-cache"]) != OK:
		h.queue_free()
		return {}
	var r: Array = await h.request_completed
	h.queue_free()
	if int(r[0]) != HTTPRequest.RESULT_SUCCESS or int(r[1]) != 200:
		return {}
	var data = JSON.parse_string((r[3] as PackedByteArray).get_string_from_utf8())
	return data if data is Dictionary else {}

## The card, in plain words.
static func show(parent: Node, info: Dictionary, on_close: Callable) -> Dictionary:
	var required: bool = info.kind == "required"
	var dismiss := func():
		snooze(str(info.latest))
		on_close.call()
	var pop: Dictionary = UI.popup(parent, "Update needed" if required else "New update available", 960, dismiss if not required else func(): pass)
	if required:
		var head: Node = pop.box.get_child(0)
		head.get_child(head.get_child_count() - 1).visible = false   # no × : this version must update
	var body := ("Cue Lab %s is out. Please update to keep playing online." if required else "Cue Lab %s is ready, with the latest fixes and improvements.") % info.latest
	pop.box.add_child(UI.label(body, 30, UI.TEXT, false))
	if str(info.get("notes", "")) != "":
		pop.box.add_child(UI.label("What's new: " + str(info.notes), 26, UI.MUTED, false))
	pop.box.add_child(UI.label("You are on %s." % ours(), 22, UI.MUTED, false))
	var go := UI.button("Update now", "gold", 34, 320)
	go.pressed.connect(func(): OS.shell_open(str(info.url)))
	var buttons := [go]
	if not required:
		var later := UI.button("Later", "dark", 34, 240)
		later.pressed.connect(dismiss)
		buttons.append(later)
	pop.box.add_child(UI.row(buttons, 24))
	return pop
