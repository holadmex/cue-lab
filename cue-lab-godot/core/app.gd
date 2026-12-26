extends Node
## App-wide state: what the menu asked the game to start, and the small saved profile
## (sound, win streak). Saved to user://profile.cfg on the device; nothing is sent anywhere.

## The one place a release changes the version: the menu and Settings label and the update check
## (Updates.ours) are built from these. tests/version_label checks them against export_presets.cfg
## (Android prod version/name, iOS prod short_version), so a release that bumps only one side fails CI.
const VERSION := "Cue Lab 1.1.3"
const IOS_VERSION := "1.0"   # the App Store version (iOS prod short_version)
static func version_label() -> String:
	return label_from(OS.has_feature)
## The label for a build with these feature tags (has: tag -> bool). A TestFlight build also has "ios",
## so ios_testflight comes before ios; tests/version_label runs every export preset's tags through this.
static func label_from(has: Callable) -> String:
	for kind in ["local_offline", "local_dev", "ios_testflight", "ios_prod", "ios", "store_prod"]:
		if has.call(kind):
			return label_for(kind)
	return label_for("dev")
## The label for one build kind (an export feature tag), always from VERSION / IOS_VERSION.
static func label_for(kind: String) -> String:
	var v := VERSION.trim_prefix("Cue Lab ")
	match kind:
		"local_offline": return "LOCAL · " + v
		"local_dev": return "LOCAL TEST · " + v
		"ios_testflight": return "TESTFLIGHT · " + v
		"ios_prod", "ios": return "Cue Lab " + IOS_VERSION
		"store_prod": return VERSION
	return "DEV · " + v
## Whether the store plugin (or a stand-in) has this method. On a phone the plugin is a JNISingleton: its Java
## methods are not Object methods, so has_method() is false for every one of them and only has_java_method() knows
## (phone 26 Dec: usage statistics never started, and the ad checks behind has_method() never ran). A test's
## stand-in is a plain object with real methods.
static func native_has(plugin: Object, m: String) -> bool:
	if plugin == null:
		return false
	if plugin.has_method(m):
		return true
	return plugin.has_method("has_java_method") and bool(plugin.call("has_java_method", m))
const SAVE := "user://profile.cfg"
const GAME_NAMES := {"eight": "8-ball", "nine": "9-ball", "uk": "UK 8-ball", "snooker": "Snooker", "empty": "Clear table"}
const LEVEL_NAMES := {"easy": "Easy", "medium": "Medium", "pro": "Professional"}

var launch := {"game": "eight", "mode": "practice", "level": "medium", "cue": "oak"}
var sound_on := true
var profile_name := "You"   # app profile.name (username, up to 16 letters)
var profile_avatar := "p0"  # app profile.avatar (p0..p11, avatars.gd)
var vibrate_on := true     # app: "Vibrate on your turn"
var character := ""        # face-off character the player picked (app 'cue-lab-character'); "" until chosen
var open_on_menu := ""     # a menu page to open when the menu comes back (e.g. "tournament" after a round)
var open_lessons := false  # open the 9-lesson COACH picker immediately when Practice starts
var cloth := "baize"       # app: Table colour (ivory = Snow, baize = Grass green, blue, red)
var board_size := "full"   # app: Table size Full / Medium (pool games; snooker is always full)
var power_side := "left"   # power bar side: "left" or "right" (left/right-handed HUD)
var language := "auto"     # "auto" = the phone's language when Cue Lab has it (core/i18n.gd), else a code
const I18n := preload("res://core/i18n.gd")
const CLOTH_NAMES := {"ivory": "Snow", "baize": "Grass green", "blue": "Blue", "red": "Red"}
const PRIVACY_URL := "https://cuelab.holadmex.online/privacy.html"
## Cues (app.mjs cueSkins): tiers differ only in how far the object-ball line reaches (OBJECT_LINE 14 / 32.5 / 65 cm).
const CUES := {
	"oak": {"name": "Oak", "aim": 0, "price": "", "art": "res://assets/art/cue-oak.jpg"},
	"carbon": {"name": "Carbon", "aim": 1, "price": "$1.99", "art": "res://assets/art/cue-carbon.jpg"},
	"diamond": {"name": "Diamond", "aim": 2, "price": "$4.99", "art": "res://assets/art/cue-diamond.jpg"},
}
const GUIDE_WORD := ["Short", "Medium", "Long"]
const OBJECT_LINE_CM := [14, 32.5, 65]
var owned_cues := ["oak"]   # bought cues come from Shop (Google Play Billing)
## Local test build only (like cue-lab-local's "Tester: unlock all cues"): enabled automatically in editor,
## local_dev, and local_offline builds — guaranteed FALSE in Play Store / App Store / TestFlight exports.
var LOCAL_BUILD := OS.has_feature("local_dev") or OS.has_feature("local_offline") or OS.has_feature("editor")
## The offline "Godot local" app (export preset "Android local", feature local_offline): no server, no ads, no store.
var OFFLINE := OS.has_feature("local_offline")
var unlock_all := LOCAL_BUILD

## Test builds keep their own log on the phone, readable over USB without root (round 41: the phone's system log
## had rolled over before a Friends Hangout fault could be read): Android/data/<package>/files/cuelab-log.txt, the
## previous one as cuelab-log.1.txt once it passes LOG_MAX bytes. Store builds only print.
const LOG_MAX := 2000000
var _log_file: FileAccess = null
var _log_tried := false
var _log_flushed_at := 0

func log_line(t: String) -> void:
	print(t)
	if not LOCAL_BUILD:
		return
	if _log_file == null:
		if _log_tried:
			return
		_log_tried = true
		var p := log_path()
		if p == "":
			return
		_log_file = FileAccess.open(p, FileAccess.READ_WRITE) if FileAccess.file_exists(p) else FileAccess.open(p, FileAccess.WRITE)
		if _log_file == null:
			print("CUELAB_LOG unavailable %s (error %d)" % [p, FileAccess.get_open_error()])   # said once, in the system log
			return
		_log_file.seek_end()
	_log_file.store_line("%s %s" % [Time.get_datetime_string_from_system(), t])
	# flushing reaches the storage (an fsync on Android): only for a ball fault and at most every 2 s otherwise, so
	# the lines sent at a stroke cause no hitch (first review R41)
	var now := Time.get_ticks_msec()
	if t.begins_with("CUELAB_BALLS") or now - _log_flushed_at > 2000:
		_log_flushed_at = now
		_log_file.flush()
	if _log_file.get_position() > LOG_MAX:
		var p := log_path()
		_log_file.close()
		_log_file = null
		_log_tried = false
		var old := p.replace(".txt", ".1.txt")
		DirAccess.remove_absolute(old)
		if DirAccess.rename_absolute(p, old) != OK:
			DirAccess.remove_absolute(p)   # never a log that only grows

## Where a test build on Android keeps its log ("" elsewhere: desktop runs and tests print only).
static func log_path() -> String:
	if OS.get_name() != "Android":
		return ""
	var pkg := OS.get_user_data_dir().get_base_dir().get_file()   # /data/user/0/<package>/files
	if not pkg.contains("."):
		return ""
	var dir := "/storage/emulated/0/Android/data/%s/files" % pkg
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	return dir + "/cuelab-log.txt"

func owns(id: String) -> bool:
	return owned_cues.has(id) or (LOCAL_BUILD and unlock_all and CUES.has(id)) or Shop.owns_cue(id) or timed_cue(id) or Shop.pass_available(id)

## Carbon for 24 h from a 5-win streak reward (app timedCue).
func timed_cue(id: String) -> bool:
	return id == "carbon" and Progress.carbon_active(progress)

func set_unlock_all(on: bool) -> void:
	unlock_all = on and LOCAL_BUILD
	if not owns(launch.get("cue", "oak")):
		launch.cue = "oak"
	save()
## Streaks, trophies and the Carbon reward (core/progress.gd, app progression.mjs), saved in user://progress.json.
var progress: Dictionary = Progress.fresh()
const PROGRESS_SAVE := "user://progress.json"
var wins := 0
var games := 0

func _ready() -> void:
	# which build this is (written by build-apk.sh; editor and test runs have none)
	print("CUELAB_BUILD %s" % (load("res://core/build_id.gd").ID if ResourceLoader.exists("res://core/build_id.gd") else "editor"))
	if FileAccess.file_exists(PROGRESS_SAVE):
		progress = Progress.clean(JSON.parse_string(FileAccess.get_file_as_string(PROGRESS_SAVE)))
	var c := ConfigFile.new()
	if c.load(SAVE) == OK:
		sound_on = c.get_value("settings", "sound", true)
		vibrate_on = c.get_value("settings", "vibrate", true)
		profile_name = str(c.get_value("profile", "name", "You")).substr(0, 16)
		if profile_name.strip_edges() == "":
			profile_name = "You"
		profile_avatar = str(c.get_value("profile", "avatar", "p0"))
		character = str(c.get_value("profile", "character", ""))
		if not (character in preload("res://core/faceoff.gd").CHARS):
			character = ""
		seat_tournament()   # a tournament saved before this release steers by my character too (review R25-S3)
		if not preload("res://core/avatars.gd").ids().has(profile_avatar):
			profile_avatar = "p0"
		cloth = c.get_value("settings", "cloth", "baize")
		if not CLOTH_NAMES.has(cloth):
			cloth = "baize"
		board_size = "medium" if c.get_value("settings", "size", "full") == "medium" else "full"
		power_side = "right" if c.get_value("settings", "power_side", "left") == "right" else "left"
		language = str(c.get_value("settings", "language", "auto"))
		if language != "auto" and not I18n.LANGS.has(language):
			language = "auto"
		if not FileAccess.file_exists(PROGRESS_SAVE):
			# before 11 Dec 2026 only the win streak was kept here: carried into the progress record once
			progress.winStreak = int(c.get_value("stats", "streak", 0))
			progress.bestWins = int(c.get_value("stats", "best_streak", 0))
		wins = c.get_value("stats", "wins", 0)
		games = c.get_value("stats", "games", 0)
		unlock_all = LOCAL_BUILD and c.get_value("settings", "unlock_all", true)
		var cue_id: String = c.get_value("settings", "cue", "oak")
		launch.cue = cue_id if owns(cue_id) else "oak"
	Sfx.enabled = sound_on
	I18n.apply(I18n.pick(language, OS.get_locale()))

func save() -> void:
	var c := ConfigFile.new()
	c.set_value("settings", "sound", sound_on)
	c.set_value("settings", "vibrate", vibrate_on)
	c.set_value("profile", "name", profile_name)
	c.set_value("profile", "avatar", profile_avatar)
	c.set_value("profile", "character", character)
	c.set_value("settings", "cloth", cloth)
	c.set_value("settings", "size", board_size)
	c.set_value("settings", "power_side", power_side)
	c.set_value("settings", "language", language)
	c.set_value("settings", "cue", launch.get("cue", "oak"))
	c.set_value("settings", "unlock_all", unlock_all)
	c.set_value("stats", "wins", wins)
	c.set_value("stats", "games", games)
	c.save(SAVE)
	save_progress()

func save_progress() -> void:
	var f := FileAccess.open(PROGRESS_SAVE, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(Progress.for_saving(progress)))

func set_cue(id: String) -> void:
	if owns(id):
		launch.cue = id
		save()

func set_sound(on: bool) -> void:
	sound_on = on
	Sfx.enabled = on
	if not on:
		Sfx.silence(true)
		Sfx.silenced = false
	save()

func set_profile(name: String, avatar: String) -> void:
	var n := name.strip_edges().substr(0, 16)
	profile_name = n if n != "" else "You"
	if preload("res://core/avatars.gd").ids().has(avatar):
		profile_avatar = avatar
	save()

func set_character(c: String) -> void:
	if c == "":
		character = ""
		save()
		return
	if c in preload("res://core/faceoff.gd").CHARS:
		character = c
		save()
		seat_tournament()
		preload("res://core/faceoff.gd").prefetch_for(c)

func set_vibrate(on: bool) -> void:
	vibrate_on = on
	save()
	if on:
		buzz(40)

func set_cloth(c: String) -> void:
	if CLOTH_NAMES.has(c):
		cloth = c
		save()

func set_board_size(s: String) -> void:
	board_size = "medium" if s == "medium" else "full"
	save()

func set_language(code: String) -> void:
	language = code if (code == "auto" or I18n.LANGS.has(code)) else "auto"
	I18n.apply(I18n.pick(language, OS.get_locale()))
	save()
	# the locale itself stays "en" (core/i18n.gd), so the engine sends no change: tell every shown text to re-read
	get_tree().root.propagate_notification(NOTIFICATION_TRANSLATION_CHANGED)

## Quitting with a language on: the engine must let go of the script-made translation first (else exit 134).
func _exit_tree() -> void:
	I18n.release()

func set_power_side(side: String) -> void:
	power_side = "right" if side == "right" else "left"
	save()

## Short vibration (app sound.mjs buzz), only when "Vibrate on your turn" is on.
func buzz(ms := 60) -> void:
	if vibrate_on and OS.has_feature("mobile"):
		Input.vibrate_handheld(ms)

## A 1-on-1 match finished (id: once only). reward_eligible: not Easy (app: never Easy farming for Carbon).
func record_result(won: bool, id: String, reward_eligible := true) -> void:
	if not Progress.record(progress, id, won, true, reward_eligible):
		return
	games += 1
	if won:
		wins += 1
	save()

## Leaving a started match breaks the win streak (app quitBreaksStreak), and with it the run of wins towards
## Carbon (fix brief 24 Dec §9.1: the visible streak went to 0 while eligibleWins stayed, so the next win paid
## Carbon). No finished match is counted for it: quitting earns no daily-streak credit. Best records, titles and
## rewards already won stay.
func break_streak() -> void:
	if int(progress.winStreak) > 0 or int(progress.get("eligibleWins", 0)) > 0:
		progress.winStreak = 0
		progress.eligibleWins = 0
		save_progress()

## The waiting Carbon reward becomes 24 h of Carbon (the store app asks for a rewarded ad first).
func claim_carbon() -> bool:
	var ok := Progress.unlock_carbon(progress)
	if ok:
		save_progress()
	return ok

func start(game: String, mode: String, level := "medium", watch := false) -> void:
	launch = {"game": game, "mode": mode, "level": level, "cue": launch.get("cue", "oak"), "watch": watch}
	get_tree().change_scene_to_file("res://scenes/game/game.tscn")

## The next round of the tournament against t.players[1] (app continueTournament start).
func start_round() -> void:
	var t = progress.get("tournament")
	if not (t is Dictionary) or t.status in ["won", "lost"]:
		return
	launch = round_launch(t)
	save_progress()
	get_tree().change_scene_to_file("res://scenes/game/game.tscn")

## A tournament waiting for my next match: its opponent has a recorded face-off with my character (user 2026-12-17).
func seat_tournament() -> void:
	var t = progress.get("tournament") if progress is Dictionary else null
	if character != "" and t is Dictionary and t.get("status") == "ready" and Progress.seat_recorded(t, character):
		save_progress()

## The launch of a tournament round: the opponent has a recorded face-off with my character (Progress.seat_recorded).
func round_launch(t: Dictionary) -> Dictionary:
	t.status = "playing"
	if character != "":
		Progress.seat_recorded(t, character)
	return {"game": t.game, "mode": "cpu", "level": t.level, "cue": launch.get("cue", "oak"), "tournament": {"id": t.id, "round": int(t.round), "opponent": t.players[1]}}

## An online frame with a friend (Net: challenge accepted, or back in after a reconnect).
func start_online(info: Dictionary) -> void:
	launch = {"game": info.game, "mode": "online", "level": "medium", "cue": launch.get("cue", "oak"), "online": info}
	get_tree().change_scene_to_file("res://scenes/game/game.tscn")

func to_menu() -> void:
	Shop.end_session()   # back on the menu: the match or practice session (and its cue pass) is over
	Sfx.silence(true)
	Sfx.silenced = false
	get_tree().change_scene_to_file("res://scenes/menu/menu.tscn")

var _last_back_ms := -100000

## Phone back button / app sent to background: stop the sound like the WebView app.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		# one press of the phone's Back arrives twice, 3 ms apart (Samsung A16, 2026-12-16): the second closed the
		# app after the first had closed the pop-up. Presses closer than 300 ms count once.
		var now := Time.get_ticks_msec()
		if now - _last_back_ms < 300:
			return
		_last_back_ms = now
		var scene := get_tree().current_scene
		if scene != null and scene.has_method("back"):
			scene.back()
		return
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		Sfx.silence(true)
	elif what == NOTIFICATION_APPLICATION_RESUMED or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		Sfx.silenced = false

# ---------------------------------------------------------------- test-build memory log (logcat tag godot)
var _mem_t := 0.0
func _process(dt: float) -> void:
	if not (OS.is_debug_build() or LOCAL_BUILD):
		return
	if dt > 0.06:
		print("CUELAB_HITCH %d ms scene=%s" % [int(dt * 1000), get_tree().current_scene.name if get_tree().current_scene else "-"])
	_mem_t += dt
	if _mem_t < 5.0:
		return
	_mem_t = 0.0
	print("CUELAB_MEM scene=%s static=%.1fMB video=%.1fMB tex=%.1fMB buf=%.1fMB objs=%d nodes=%d fps=%d" % [
		get_tree().current_scene.name if get_tree().current_scene else "-",
		Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
		Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0,
		Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1048576.0,
		Performance.get_monitor(Performance.OBJECT_COUNT), Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		Performance.get_monitor(Performance.TIME_FPS)])
