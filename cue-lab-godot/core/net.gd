extends Node
## Online play, ported from the app's auth.mjs + online.mjs + the friends / online parts of app.mjs:
##  - the Cue Lab account (Amazon Cognito over HTTPS), created silently on this device. The player only sees their
##    username; behind it a hidden unique name and a random 40-character password kept only on this phone;
##  - the live link to the Cue Lab server (WebSocket), friends and presence, challenges, the room of an online game,
##    reconnecting and taking the seat back.
## The match itself (shots, rules state, timeouts, rematch) is played in game.gd; this node passes it the messages.
## Same server and protocol as the app, so a Godot phone and a WebView phone can play each other.

const C := preload("res://core/net_check.gd")
const SERVER := "wss://play.cuelab.holadmex.online"
const REGION := "eu-west-2"
const CLIENT_ID := "1cb8o84pmq429u2smdlitope7d"
const ENDPOINT := "https://cognito-idp.eu-west-2.amazonaws.com/"
const ACCOUNT_FILE := "user://account.cfg"
const ONLINE_FILE := "user://online.cfg"
const RECORD_FILE := "user://friend_records.cfg"
const SUFFIX := "abcdefghjkmnpqrstuvwxyz23456789"
const PW := "abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789!@#%^*-_=+"
const GAME_NAMES := {"eight": "8-ball", "uk": "UK 8-ball", "nine": "9-ball", "snooker": "Snooker"}
const ON_WORDS := {"menu": "Online", "game": "In a game"}
const ERRORS := {"no_player": "No player with that tag. Check it with your friend.", "self": "That’s your own tag.",
	"already": "You’re already friends.", "full": "Your friends list is full (100).", "not_friend": "You can only challenge friends.",
	"friend_off": "Your friend is offline now.", "friend_busy": "Your friend is in a game right now.",
	"no_tag": "Your account is still being set up. Try again in a moment.", "not_found": "No open game with that code. Check it with your friend.",
	"bad_code": "Codes are 8 letters and numbers.", "busy": "Server busy, please try again.", "server": "Something went wrong. Please try again.",
	"no_opponent": "Your friend has not joined yet.", "expired": "That code has expired. Ask your friend to generate a new one."}
const FRIEND_ERRORS := ["no_player", "self", "already", "full", "not_friend", "friend_off", "friend_busy", "no_tag"]

signal friends_changed          # friends list / requests / my tag / connection changed (Friends page redraws)
signal note_changed(text: String)
signal game_message(m: Dictionary)   # for the online match in game.gd
signal pong
signal online_changed(online: bool)

# ---------------------------------------------------------------- state
var friends := {"me": null, "list": [], "reqs": [], "sent": [], "ready": false}
var note := ""
var online_game := "eight"     # the game a challenge is for (chips on the Friends page)
var room := {}                 # {code, role} of the online game (or the challenge we are hosting)
var hosting := {}              # {code?, game, invite {tag, name}} while waiting for the friend
var seq := 0                   # our move counter in this room
var last_remote := -1          # the last of their moves we applied
var frame := 0                 # online frame number (who breaks alternates)
var opponent := ""
var duel_live := false         # set by game.gd: an online Friends Hangout frame is being played
var in_table_scene := false    # true whenever game.tscn is active (solo Quick Play / Practice / Tournament / Online)
var coach_allowed := false     # true once both players allowed COACH in this room (survives reconnect & rematch)
var rejoining := false
var deleted := false           # the account was deleted on this device (no automatic sign-up again)
var net_online := true         # live internet connectivity state (probed non-blocking on startup/resume/poll)
var _probe_failures := 0
var _probe_successes := 0
var _probe_busy := false
var _probe_at := -100.0
var _probe_poll_t := 0.0
var _probe_override := -1      # -1 = live probe, 0 = force offline (tests), 1 = force online (tests)

var _session := {}             # {id, access, exp} (msec)
var _acct_busy := false
var ws: WebSocketPeer = null
var _last_rx := -100.0   # last packet from the server (connectivity probe)
var _ws_open := false
var _ping_t := 0.0
var _code_deadline := 0.0      # hosting: give up waiting (s, ticks)
var _reconnect_at := 0.0
var _reconnect_tries := 0
var _reconnecting := false
var _presence_opening := false
var _connect_opening := false   # online_connect is opening the link: presence must not open a second one
var _presence_next := 0.0
var _presence_tries := 0
var _status_t := 0.0
var _last_on := ""
var _incoming = null           # the challenge being shown
var lobby: Array = []
var found := {}                # "find a friend" results: {q, list: [{tag, name, friend, asked, sent}]}
var opponent_tag := ""         # the friend's tag for this game: head-to-head is kept under it (names can change)
var _joining_tag := ""
var _overlay: CanvasLayer
var _toast: Label
var _toast_t := 0.0
var _challenge: Control = null
var _top_notice: PanelContainer = null
var _top_notice_lbl: Label = null
var _top_notice_dot: Control = null
var _top_notice_t := 0.0
var _req_banner: Control = null
var _req_banner_t := 0.0
var _req_banner_tag := ""   # whose request the banner shows (it goes if they take it back)
var _cancelled_at := {}   # lower-case tag -> ticks msec of this player's Cancel on a request they sent
const CANCEL_HOLD_MS := 10000
var _top_stack: VBoxContainer = null

func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var c := ConfigFile.new()
	if c.load(ACCOUNT_FILE) == OK:
		deleted = c.get_value("account", "deleted", false)
	_tidy_keychain()
	_overlay = CanvasLayer.new()
	_overlay.layer = 65
	add_child(_overlay)
	_top_stack = VBoxContainer.new()
	_top_stack.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_top_stack.offset_top = 14
	_top_stack.offset_bottom = 260
	_top_stack.alignment = BoxContainer.ALIGNMENT_BEGIN
	_top_stack.add_theme_constant_override("separation", 8)
	_top_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(_top_stack)
	_build_top_notice()
	_toast = Label.new()
	_toast.add_theme_font_size_override("font_size", 30)
	_toast.add_theme_font_override("font", preload("res://scenes/ui/ui.gd").bold())
	_toast.add_theme_color_override("font_color", Color("#f3efe2"))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.1, 0.08, 0.92)
	sb.set_corner_radius_all(30)
	sb.content_margin_left = 34
	sb.content_margin_right = 34
	sb.content_margin_top = 14
	sb.content_margin_bottom = 14
	sb.border_color = Color("#d9c498")
	sb.set_border_width_all(2)
	_toast.add_theme_stylebox_override("normal", sb)
	_toast.visible = false
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(_toast)
	# Reopened mid-game: reconnect to the saved online game and take our seat back (app: within 2 hours).
	_try_rejoin.call_deferred()
	_presence_next = _now() + 1.5
	probe_online.call_deferred(true)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		probe_online.call_deferred(true)

## True when the device can reach the internet (headless test runs stay online unless overridden).
func is_online() -> bool:
	if _probe_override == 0:
		return false
	if _probe_override == 1 or DisplayServer.get_name() == "headless":
		return true
	return net_online

func _set_online(v: bool) -> void:
	_probe_failures = 0 if v else _probe_failures + 1
	_probe_successes = _probe_successes + 1 if v else 0
	if (not v and _probe_failures < 3) or (v and not net_online and _probe_successes < 2):
		return
	if net_online == v:
		return
	net_online = v
	if v and not connected() and room.is_empty():
		_presence_next = _now() + 0.5
	elif not v and _ws_open and room.is_empty():
		close_link(false)
	online_changed.emit(v)

## Fast non-blocking connectivity check (cached 3 s unless forced). Updates net_online live without app restart.
func probe_online(force := false) -> void:
	if _probe_override >= 0 or DisplayServer.get_name() == "headless":
		return
	if _probe_busy or (not force and _now() - _probe_at < 3.0):
		return
	_probe_busy = true
	_probe_at = _now()
	var req := HTTPRequest.new()
	req.timeout = 5.0
	add_child(req)
	var err := req.request(App.PRIVACY_URL, PackedStringArray(), HTTPClient.METHOD_HEAD)
	if err != OK:
		req.queue_free()
		_probe_busy = false
		_set_online(false)
		return
	var res: Array = await req.request_completed
	req.queue_free()
	var ok := (int(res[0]) == HTTPRequest.RESULT_SUCCESS and int(res[1]) > 0)
	if not ok and connected():
		# anything heard on the link lately is proof enough; ping only a quiet link (each ping is a server call)
		ok = _now() - _last_rx < 20.0
		if not ok:
			ok = await _link_answers()
	_probe_busy = false
	_set_online(ok)

## The game link is evidence of being online too (the web page can fail while the link works): a ping that
## gets its pong back within 4 s. A half-open link that no longer answers does not count.
func _link_answers(wait := 4.0) -> bool:
	var got := [false]
	var on_pong := func(): got[0] = true
	pong.connect(on_pong)
	send({"a": "ping"})
	var t0 := _now()
	while not got[0] and connected() and _now() - t0 < wait:
		await get_tree().process_frame
	if pong.is_connected(on_pong):
		pong.disconnect(on_pong)
	return got[0]

# ---------------------------------------------------------------- toast (menu, or any screen without its own)
func toast(text: String) -> void:
	if text == "":
		return
	var scene := get_tree().current_scene
	if scene != null and scene.has_method("net_toast"):
		scene.net_toast(text)
		return
	_toast.text = text
	_toast.reset_size()
	var vp := get_viewport().get_visible_rect().size
	_toast.position = Vector2((vp.x - _toast.size.x) / 2, vp.y - _toast.size.y - 40)
	_toast.visible = true
	_toast_t = 4.0

func set_note(t: String) -> void:
	note = t
	note_changed.emit(t)

func _build_top_notice() -> void:
	var UI := preload("res://scenes/ui/ui.gd")
	var wrap := CenterContainer.new()
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_stack.add_child(wrap)
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.12, 0.09, 0.94)
	sb.set_corner_radius_all(24)
	sb.border_color = Color("#5fe3a4")
	sb.set_border_width_all(2)
	sb.content_margin_left = 20
	sb.content_margin_right = 24
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	sb.shadow_size = 10
	sb.shadow_color = Color(0, 0, 0, 0.35)
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_notice_dot = UI.dot(Color("#5fe3a4"), 14)
	_top_notice_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_notice_lbl = UI.label("", 24, UI.TEXT, true)
	_top_notice_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_top_notice_dot)
	row.add_child(_top_notice_lbl)
	p.add_child(row)
	p.visible = false
	wrap.add_child(p)
	_top_notice = p

## Compact non-blocking top-bar notice (works on menu AND while playing without capturing taps).
func show_top_notice(text: String, accent := Color("#5fe3a4"), duration := 3.5) -> void:
	if text == "" or _top_notice == null:
		return
	_top_notice_lbl.text = text
	var sb: StyleBoxFlat = _top_notice.get_theme_stylebox("panel")
	sb.border_color = accent
	if _top_notice_dot != null:
		var dsb: StyleBoxFlat = _top_notice_dot.get_theme_stylebox("panel")
		if dsb != null:
			var ndsb := dsb.duplicate()
			ndsb.bg_color = accent
			_top_notice_dot.add_theme_stylebox_override("panel", ndsb)
	_top_notice.visible = true
	_top_notice.modulate.a = 1.0
	_top_notice_t = duration

func _dismiss_req_banner() -> void:
	_req_banner_t = 0.0
	if _req_banner != null and is_instance_valid(_req_banner):
		_req_banner.queue_free()
	_req_banner = null
	_req_banner_tag = ""

## Global interactive top-bar banner for an incoming friend request (visible on menu, store, practice & games).
func _show_friend_req_banner(tag: String, name: String) -> void:
	_dismiss_req_banner()
	if _top_stack == null:
		return
	_req_banner_tag = tag
	var UI := preload("res://scenes/ui/ui.gd")
	var wrap := CenterContainer.new()
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_stack.add_child(wrap)
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.14, 0.11, 0.96)
	sb.set_corner_radius_all(26)
	sb.border_color = UI.GOLD
	sb.set_border_width_all(2)
	sb.content_margin_left = 22
	sb.content_margin_right = 14
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	sb.shadow_size = 12
	sb.shadow_color = Color(0, 0, 0, 0.4)
	p.add_theme_stylebox_override("panel", sb)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.add_child(UI.dot(UI.GOLD, 14))
	row.add_child(UI.label("%s sent a friend request" % name, 24, UI.TEXT, true))
	var yes := UI.button("Accept", "go", 22, 118)
	var no := UI.button("Decline", "dark", 22, 118)
	var cls := UI.button("×", "dark", 22, 46)
	yes.pressed.connect(func(): _dismiss_req_banner(); answer_friend(tag, name, true))
	no.pressed.connect(func(): _dismiss_req_banner(); answer_friend(tag, name, false))
	cls.pressed.connect(_dismiss_req_banner)
	row.add_child(yes)
	row.add_child(no)
	row.add_child(cls)
	p.add_child(row)
	wrap.add_child(p)
	_req_banner = wrap
	_req_banner_t = 12.0
	Sfx.turn_cue()
	App.buzz(50)

func is_request_sent(tag: String) -> bool:
	var low := tag.strip_edges().to_lower()
	if low == "":
		return false
	for s in friends.get("sent", []):
		if str(s.get("tag", "")).to_lower() == low:
			return true
	return false

# ---------------------------------------------------------------- account (auth.mjs)
func _pick(alphabet: String, n: int) -> String:
	var s := ""
	for b in Crypto.new().generate_random_bytes(n):
		s += alphabet[b % alphabet.length()]
	return s

func _load_account() -> Dictionary:
	var c := ConfigFile.new()
	if c.load(ACCOUNT_FILE) != OK or str(c.get_value("account", "u", "")) == "":
		return {}
	var a := {"u": str(c.get_value("account", "u")), "p": str(c.get_value("account", "p")), "name": str(c.get_value("account", "name", ""))}
	if str(c.get_value("account", "dev", "")) != "":
		a.dev = str(c.get_value("account", "dev"))   # this account is left on the server for this phone (recover_account)
	return a

func _save_account(a: Dictionary) -> void:
	var c := ConfigFile.new()
	if a.is_empty():
		c.set_value("account", "deleted", deleted)
	else:
		for k in a:
			c.set_value("account", k, a[k])
	c.save(ACCOUNT_FILE)
	_keep_in_keychain(a)

func has_account() -> bool:
	return not _load_account().is_empty()

## The account's full name (username plus 3 characters), for deletion requests.
func account_name() -> String:
	return str(_load_account().get("u", ""))

var cognito_hook = null   # tests: Callable(target, body) -> {ok, code?, data?} answering instead of Cognito

func _cognito(target: String, body: Dictionary) -> Dictionary:
	if cognito_hook is Callable:
		return cognito_hook.call(target, body)
	var h := HTTPRequest.new()
	h.timeout = 20.0
	add_child(h)
	var err := h.request(ENDPOINT, ["Content-Type: application/x-amz-json-1.1", "X-Amz-Target: AWSCognitoIdentityProviderService." + target],
		HTTPClient.METHOD_POST, JSON.stringify(body))
	if err != OK:
		h.queue_free()
		return {"ok": false, "code": "Network", "message": "request failed"}
	var r: Array = await h.request_completed
	h.queue_free()
	var text: String = (r[3] as PackedByteArray).get_string_from_utf8()
	var data = JSON.parse_string(text) if text != "" else {}
	if typeof(data) != TYPE_DICTIONARY:
		data = {}
	if r[0] != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "code": "Network", "message": "no connection"}
	if r[1] < 200 or r[1] >= 300:
		return {"ok": false, "code": str(data.get("__type", "")).get_slice("#", str(data.get("__type", "")).count("#")), "message": str(data.get("message", target + " failed"))}
	return {"ok": true, "data": data}

func _sign_in() -> bool:
	var a := _load_account()
	if a.is_empty():
		return false
	var r := await _cognito("InitiateAuth", {"ClientId": CLIENT_ID, "AuthFlow": "USER_PASSWORD_AUTH", "AuthParameters": {"USERNAME": a.u, "PASSWORD": a.p}})
	if not r.ok:
		_last_error = r
		return false
	var t: Dictionary = r.data.get("AuthenticationResult", {})
	_session = {"id": str(t.get("IdToken", "")), "access": str(t.get("AccessToken", "")), "exp": Time.get_ticks_msec() + int(t.get("ExpiresIn", 3600)) * 1000}
	return _session.id != ""

var _last_error := {}

func _register(name: String) -> String:
	var u := name.strip_edges().replace(" ", "_").left(16)
	var p := "aA9!" + _pick(PW, 36)
	var r := await _cognito("SignUp", {"ClientId": CLIENT_ID, "Username": u, "Password": p, "UserAttributes": [{"Name": "name", "Value": name}]})
	if r.ok:
		_save_account({"u": u, "p": p, "name": name})
		return "ok" if await _sign_in() else "fail"
	_last_error = r
	if r.code == "UsernameExistsException":
		return "taken"
	return "fail"

## Used when creating a brand-new profile online so duplicate usernames are rejected immediately (no login screen).
func register_profile(name: String) -> String:
	if App.OFFLINE or not C.valid_username(name):
		return "fail"
	while _acct_busy:
		await get_tree().process_frame
	_acct_busy = true
	var res := "ok"
	if not has_account():
		deleted = false
		res = await _create(name)
	elif recovered_name != "":
		res = "back"   # the profile screen's look brought it back while this waited (first review O7)
	_acct_busy = false
	return res

## A phone with no account: its own account back if it had one (a reinstall), else a new one, with a name
## unused for 3 months freed for it. "back", "ok", "taken", or "fail" when recovery could not be asked
## (then nothing is made, so a reinstall never ends up with a second account: first review O2 / O5).
func _create(name: String) -> String:
	var back := await _recover()
	if back.has("error"):
		return "fail"
	if not back.is_empty():
		return "back"
	var res := await _register(name)
	if res == "taken" and await free_name(name):
		res = await _register(name)   # the name had been unused for 3 months and was freed
	return res

# ---------------------------------------------------------------- same-phone recovery (round 46)
## Cue Lab on this phone can read an ID no other app sees (on Android it stays through a reinstall of the same app).
## A signed-in phone leaves its account on the server locked (AES-256) with a key made from that ID, under a hash
## of it, so after a reinstall the same name and friends come back (head-to-head records stay only on the phone) with no password or code.
## The server cannot open it, and another phone cannot ask for it.
var device_id_override := ""   # tests: the phone's ID
var ask_hook = null            # tests: Callable(msg) -> reply, answering instead of the recovery link
var recovered_name := ""       # the name of the account recover_account / register_profile brought back
var _recover_tried := false

func _device_id() -> String:
	return device_id_override if device_id_override != "" else id_for(OS.get_unique_id(), OS.has_feature)

## Android only: there the ID stays through a reinstall of the same app. On iPhone it changes when the
## app is deleted (and is shared by all of a developer's apps), so iPhone uses the Keychain instead (first review O11).
## The test and local apps are signed with the same key, so they share Android's ID: the build kind keeps their
## accounts apart (second review F9). The Play app is store_prod.
static func id_for(raw: String, has: Callable) -> String:
	if raw == "" or not has.call("android"):
		return ""
	for kind in ["store_prod", "local_dev", "local_offline"]:
		if has.call(kind):
			return raw + "|" + kind
	return raw

static func _sha(text: String) -> PackedByteArray:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(text.to_utf8_buffer())
	return h.finish()

func device_lookup() -> String:
	var id := _device_id()
	return "" if id == "" else _sha("cuelab-find|" + id).hex_encode()

func _seal(a: Dictionary) -> String:
	var data := JSON.stringify({"u": a.u, "p": a.p, "name": a.name}).to_utf8_buffer()
	var pad := 16 - data.size() % 16
	for i in pad:
		data.append(pad)
	var iv := Crypto.new().generate_random_bytes(16)
	var aes := AESContext.new()
	aes.start(AESContext.MODE_CBC_ENCRYPT, _sha("cuelab-lock|" + _device_id()), iv)
	var out := aes.update(data)
	aes.finish()
	return Marshalls.raw_to_base64(iv + out)

func _unseal(sealed: String) -> Dictionary:
	if sealed.length() < 44 or sealed.length() % 4 != 0 or RegEx.create_from_string("^[A-Za-z0-9+/]+={0,2}$").search(sealed) == null:
		return {}
	var raw := Marshalls.base64_to_raw(sealed)
	if raw.size() < 32 or raw.size() % 16 != 0:
		return {}
	var aes := AESContext.new()
	aes.start(AESContext.MODE_CBC_DECRYPT, _sha("cuelab-lock|" + _device_id()), raw.slice(0, 16))
	var plain := aes.update(raw.slice(16))
	aes.finish()
	var pad := plain[plain.size() - 1]
	if pad < 1 or pad > 16:
		return {}
	var d = JSON.parse_string(plain.slice(0, plain.size() - pad).get_string_from_utf8())
	if typeof(d) != TYPE_DICTIONARY or str(d.get("u", "")) == "" or str(d.get("p", "")) == "":
		return {}
	return {"u": str(d.u), "p": str(d.p), "name": str(d.get("name", d.u))}

## One question on a short recovery link (no account needed): "recover" or "free". {} when there is no answer.
func _ask_recovery(msg: Dictionary, want: String) -> Dictionary:
	if ask_hook is Callable:
		var r = await ask_hook.call(msg)
		return r if typeof(r) == TYPE_DICTIONARY and r.get("t") == want else {}
	var lk := device_lookup()
	if lk == "":
		lk = Crypto.new().generate_random_bytes(32).hex_encode()
	var p := WebSocketPeer.new()
	if p.connect_to_url(SERVER + "/?token=r." + lk) != OK:
		return {}
	var t0 := _now()
	var asked := false
	while _now() - t0 < 8.0:
		await get_tree().process_frame
		p.poll()
		var st := p.get_ready_state()
		if st == WebSocketPeer.STATE_CLOSED:
			return {}
		if st != WebSocketPeer.STATE_OPEN:
			continue
		if not asked:
			p.send_text(JSON.stringify(msg))
			asked = true
		while p.get_available_packet_count() > 0:
			var d = JSON.parse_string(p.get_packet().get_string_from_utf8())
			if typeof(d) == TYPE_DICTIONARY and d.get("t") == want:
				p.close()
				return d
	p.close()
	return {}

## After a reinstall: the account this phone had, signed in again ({} if none, or if it was deleted).
func recover_account() -> Dictionary:
	if App.OFFLINE or has_account() or _recover_tried:
		return {}
	while _acct_busy:
		await get_tree().process_frame
	_acct_busy = true
	var a := {} if has_account() else await _recover()
	_acct_busy = false
	return {} if a.has("error") else a

## {} when this phone had no account, the account (signed in, or kept for a later sign-in when only the
## network failed), or {error} when the server could not be asked.
func _recover() -> Dictionary:
	_recover_tried = true
	if App.OFFLINE:
		return {}
	var a := {}
	if _keychain() != null:
		a = _from_keychain()   # iPhone: the Keychain's copy, no server question (round 47)
		if a.has("error"):
			_recover_tried = false   # not readable yet (before the first unlock): ask again, and make nothing meanwhile
			return {"error": true}
		if a.is_empty():
			return {}
	elif device_lookup() == "":
		return {}
	else:
		var r := await _ask_recovery({"a": "recover"}, "recovered")
		if r.is_empty():
			_recover_tried = false   # ask again next time
			return {"error": true}
		a = _unseal(str(r.get("sealed", "")))
		if a.is_empty():
			return {}
		a.dev = device_lookup()
	_save_account(a)
	if not await _sign_in() and _gone(_last_error):
		_session = {}
		_save_account({})   # deleted since, or its name freed and taken by someone else: a new name then
		return {}
	deleted = false   # signed in, or kept for the next sign-in when only the network failed (first review O5)
	recovered_name = a.name
	return a

## A fresh install opens straight on the menu (no name yet): this phone's account, if it had one, comes back by
## itself, with its name, and the player is welcomed back without opening Profile (phone test 2026-12-21).
func _auto_recover() -> void:
	if has_account():   # brought back but closed before Save: the account's own name, not "You"
		var a := _load_account()
		if C.valid_username(str(a.get("name", ""))):
			App.set_profile(str(a.name), App.profile_avatar)
			friends_changed.emit()
		return
	if device_lookup() == "" and _keychain() == null:
		_recover_tried = true
		return
	var back := await recover_account()
	if back.is_empty() or has_account() == false:
		return
	App.set_profile(back.name, App.profile_avatar)
	toast(TranslationServer.translate("Welcome back, %s. Your friends are here.") % back.name)
	friends_changed.emit()
	_presence_next = 0.0   # online with friends now, not after the back-off

# ---------------------------------------------------------------- iPhone Keychain (round 47)
## On iPhone the account is also kept in the Keychain (native CueKeychain), which stays when the app is deleted,
## so a reinstall reads it back: no server copy and no phone ID. The TestFlight and App Store apps share it
## (one app ID), so they are one account. Only the app's own name, username and password are kept there.
const KEYCHAIN_KEY := "account"
var keychain_override = null   # tests: an object with read(key), write(key, value), erase(key)
var _kc = null
var _kc_known := "-"           # what this run last wrote there ("-": nothing yet)

func _keychain():
	if keychain_override != null:
		return keychain_override
	if _kc == null and OS.has_feature("ios"):
		if ClassDB.class_exists("CueKeychain"):
			_kc = ClassDB.instantiate("CueKeychain")
		elif not _kc_warned:
			_kc_warned = true
			push_warning("CueKeychain missing on iPhone: no account recovery after a reinstall")
	return _kc

var _kc_warned := false

## At start: a Keychain copy left by an erase that failed at deletion goes now (first review, round 47).
func _tidy_keychain() -> void:
	if deleted and not has_account():
		_keep_in_keychain({})

static func _kc_name(a: Dictionary) -> String:
	var n := str(a.get("name", ""))
	return n if n != "" else str(a.u)

## The Keychain's copy follows account.cfg; {} removes it (deleted, or gone on the server).
func _keep_in_keychain(a: Dictionary) -> void:
	var kc = _keychain()
	if kc == null:
		return
	var text := "" if a.is_empty() else JSON.stringify({"u": str(a.u), "p": str(a.p), "name": _kc_name(a)})
	if text == _kc_known:
		return
	var ok: bool = kc.erase(KEYCHAIN_KEY) if text == "" else kc.write(KEYCHAIN_KEY, text)
	if ok:
		_kc_known = text

func _from_keychain() -> Dictionary:
	var kc = _keychain()
	if kc == null:
		return {}
	var raw = kc.read(KEYCHAIN_KEY)
	if raw == null:
		return {"error": true}   # the Keychain could not be read (not "no account": first review, round 47)
	var text := str(raw)
	var d = JSON.parse_string(text) if text.begins_with("{") else null
	if typeof(d) != TYPE_DICTIONARY or str(d.get("u", "")) == "" or str(d.get("p", "")) == "":
		return {}
	return {"u": str(d.u), "p": str(d.p), "name": _kc_name(d)}

## The name is taken: the server frees it only if its account has been unused for 3 months.
func free_name(name: String) -> bool:
	var r := await _ask_recovery({"a": "free", "name": name.strip_edges().replace(" ", "_").left(16)}, "freed")
	return r.get("ok", false) == true

## A signed-in phone leaves its account (locked) for a reinstall; again after a rename.
func _remember_device() -> void:
	var lk := device_lookup()
	var a := _load_account()
	if not a.is_empty():
		_keep_in_keychain(a)   # iPhone: accounts made before round 47 get their Keychain copy here
	if lk == "" or a.is_empty() or str(a.get("dev", "")) == lk:
		return
	send({"a": "device", "lookup": lk, "sealed": _seal(a)})

## A fresh ID token for the game server (signs in again when it is about to expire).
func id_token() -> String:
	if _session.is_empty() or Time.get_ticks_msec() > int(_session.exp) - 120000:
		if not await _sign_in():
			return ""
	return _session.id

func _gone(e: Dictionary) -> bool:
	return e.get("code") == "UserNotFoundException" or (e.get("code") == "NotAuthorizedException" and RegEx.create_from_string("(?i)incorrect username or password|revoked|does not exist").search(str(e.get("message", ""))) != null)

## Make sure the account exists and carries the current name. Calls never overlap, so a device never ends up
## with two accounts. Returns "ok", "fail" or "gone" (deleted on the server: ask for a new username).
func ensure_account(name: String) -> String:
	if App.OFFLINE:
		return "fail"
	while _acct_busy:
		await get_tree().process_frame
	_acct_busy = true
	var res := await _ensure(name)
	_acct_busy = false
	return res

func _ensure(name: String) -> String:
	var a := _load_account()
	if a.is_empty():
		# named offline, or before the server answered: the same recovery as the profile screen (first review O2)
		var made := await _create(name)
		if made != "back":
			return made
		App.set_profile(recovered_name, App.profile_avatar)
		toast(TranslationServer.translate("Welcome back, %s. Your friends are here.") % recovered_name)
		return "ok"
	_last_error = {}
	if a.name != name:
		if _session.is_empty() or Time.get_ticks_msec() > int(_session.exp) - 120000:
			if not await _sign_in():
				return _fail_or_gone()
		var r := await _cognito("UpdateUserAttributes", {"AccessToken": _session.access, "UserAttributes": [{"Name": "name", "Value": name}]})
		if not r.ok:
			_last_error = r
			return _fail_or_gone()
		a.name = name
		a.erase("dev")   # leave the new name for a reinstall (_remember_device)
		_save_account(a)
		if not await _sign_in():   # the new token carries the new name
			return _fail_or_gone()
		_remember_device()   # now, not at the next start (second review F7; nothing is sent while offline)
		return "ok"
	if _session.is_empty():
		if not await _sign_in():
			return _fail_or_gone()
	return "ok"

func _fail_or_gone() -> String:
	if not _gone(_last_error):
		return "fail"
	# Deleted on the server (e.g. after an emailed deletion request): forget it here, ask for a new username.
	_session = {}
	_save_account({})
	return "gone"

## Google Play: players can delete their account in the app. An account already gone counts as done.
func delete_account() -> bool:
	while _acct_busy:
		await get_tree().process_frame
	_acct_busy = true
	var a := _load_account()
	var ok := true
	if not a.is_empty():
		send({"a": "forget"})   # the server drops this phone's copy of the account (second review F8)
		if await _sign_in():
			var r := await _cognito("DeleteUser", {"AccessToken": _session.access})
			ok = r.ok or r.code in ["NotAuthorizedException", "UserNotFoundException"]
		else:
			ok = _last_error.get("code") in ["NotAuthorizedException", "UserNotFoundException"]
	if ok:
		_session = {}
		deleted = true
		_save_account({})
		for fpath in ["user://online.cfg", "user://friend_records.cfg"]:
			if FileAccess.file_exists(fpath):
				DirAccess.remove_absolute(fpath)
		close_link(true)
		friends = {"me": null, "list": [], "reqs": [], "sent": [], "ready": false}
		friends_changed.emit()
	_acct_busy = false
	return ok

func valid_name() -> bool:
	return C.valid_username(App.profile_name)

## app syncAccount: create / rename the account for the profile name.
func sync_account(auto := false) -> bool:
	if not valid_name():
		return false
	if auto and deleted:
		return false
	if deleted:
		deleted = false
		_save_account(_load_account())
	var r := await ensure_account(App.profile_name)
	if r == "taken":
		set_note("That username is already taken. Change your username in Profile.")
	elif r == "gone":
		set_note("Your online account was deleted. Create a username to continue.")
		var scene := get_tree().current_scene
		if scene != null and scene.has_method("account_removed"):
			scene.account_removed()
	return r == "ok"

func presence_wanted() -> bool:
	return valid_name() and has_account() and not deleted

# ---------------------------------------------------------------- the link (OnlineLink)
func connected() -> bool:
	return ws != null and _ws_open and ws.get_ready_state() == WebSocketPeer.STATE_OPEN

var outbox = null   # tests: an Array here gets each message's JSON text instead of the link (two phones in one test)

func send(obj: Dictionary) -> void:
	if outbox is Array:
		outbox.append(JSON.stringify(obj))
		return
	if connected():
		ws.send_text(JSON.stringify(obj))
		ws.poll()

func _log(t: String) -> void:
	App.log_line("CUELAB_NET %.1f %s" % [_now(), t])

## Opens the link (10 s). True when open.
func open_link(token: String, wait := 10.0) -> bool:
	close_link(true)
	if token == "" or App.OFFLINE:
		return false
	var p := WebSocketPeer.new()
	p.inbound_buffer_size = 1 << 17
	# Godot needs the "/" before the query (without it the handshake fails)
	if p.connect_to_url(SERVER + "/?token=" + token.uri_encode()) != OK:
		return false
	ws = p
	_ws_open = false
	var t0 := _now()
	while ws == p and _now() - t0 < wait:
		await get_tree().process_frame
		if ws != p:
			return false
		var st := p.get_ready_state()
		if st == WebSocketPeer.STATE_OPEN:
			_ws_open = true
			_ping_t = 0.0
			_set_online(true)
			return true
		if st == WebSocketPeer.STATE_CLOSED:
			_log("open failed code=%d" % p.get_close_code())
			ws = null
			return false
	if ws == p:
		p.close()
		ws = null
	return false

func close_link(silent := false) -> void:
	var p := ws
	ws = null
	_ws_open = false
	if p != null:
		p.close()
	if not silent:
		_on_close()

func _on_close() -> void:
	_log("link closed (room=%s)" % room.get("code", "-"))
	probe_online.call_deferred(true)
	if not room.is_empty():
		set_note("Reconnecting…")
		game_message.emit({"t": "_lost"})
		_schedule_reconnect(1.0)
	else:
		set_note("")
		_friends_link_down()

func _process(dt: float) -> void:
	if _toast_t > 0:
		_toast_t -= dt
		if _toast_t <= 0:
			_toast.visible = false
	if _top_notice_t > 0:
		_top_notice_t -= dt
		if _top_notice_t <= 0 and _top_notice != null:
			_top_notice.visible = false
		elif _top_notice_t < 0.5 and _top_notice != null:
			_top_notice.modulate.a = clampf(_top_notice_t / 0.5, 0.0, 1.0)
	if _req_banner_t > 0:
		_req_banner_t -= dt
		if _req_banner_t <= 0:
			_dismiss_req_banner()
	if ws != null:
		ws.poll()
		var st := ws.get_ready_state()
		if _ws_open and st == WebSocketPeer.STATE_OPEN:
			while ws != null and ws.get_available_packet_count() > 0:
				_last_rx = _now()
				var raw := ws.get_packet().get_string_from_utf8()
				var m = C.parse_server(raw)
				if m == null:
					continue
				if m.t == "pong":
					pong.emit()
				else:
					_on_message(m)
			_ping_t += dt
			if _ping_t >= 35.0:   # keep presence alive inside the server's 45 s activePlayers window
				_ping_t = 0.0
				send({"a": "ping"})
		elif _ws_open and st == WebSocketPeer.STATE_CLOSED:
			ws = null
			_ws_open = false
			_on_close()
	var now := _now()
	if _reconnect_at > 0 and now >= _reconnect_at:
		_reconnect_at = 0
		reconnect()
	if _code_deadline > 0 and now >= _code_deadline:
		_code_deadline = 0
		if not hosting.is_empty():
			var who: String = hosting.get("invite", {}).get("name", "Your friend")
			end_online()
			set_note(who + " didn’t answer.")
			toast(who + " didn’t answer.")
	# live connectivity poll: quick retry while offline (4 s), relaxed check while online (15 s)
	_probe_poll_t += dt
	if _probe_poll_t >= (4.0 if not net_online else 15.0):
		_probe_poll_t = 0.0
		probe_online(true)
	# presence: keep the link up while the app is open and an account exists; tell friends menu / in a game
	_status_t += dt
	if _status_t >= 2.5:
		_status_t = 0
		if not connected():
			if room.is_empty() and net_online and now >= _presence_next:
				presence_up()
			if not valid_name() and not deleted and (has_account() or (net_online and not _recover_tried)):
				_auto_recover()
		elif friends.ready and my_on() != _last_on:
			_last_on = my_on()
			send({"a": "status", "on": _last_on})

func my_on() -> String:
	# Only an active Friends Hangout online match marks the player busy; menu/store/solo modes still receive challenges.
	return "game" if (not room.is_empty() and duel_live) else "menu"

func _send_hello() -> void:
	if not connected() or not presence_wanted():
		return
	_last_on = my_on()
	send({"a": "hello", "on": _last_on})

func presence_up() -> void:
	if _presence_opening or _connect_opening or not room.is_empty() or not presence_wanted() or connected():
		if connected() and not friends.ready:
			_send_hello()
		return
	_presence_opening = true
	var ok := false
	_log("presence try %d" % _presence_tries)
	var synced := await sync_account(true)
	_log("presence synced=%s" % synced)
	if synced and not connected() and room.is_empty():
		ok = await open_link(await id_token())
	_log("presence open=%s" % ok)
	if ok:
		_presence_tries = 0
		_send_hello()
	elif not connected():
		_presence_tries += 1
		_presence_next = _now() + minf(15.0, 3.0 * pow(2, mini(3, _presence_tries)))   # 6, 12, 15 s: back soon after the Wi-Fi returns
	_presence_opening = false

func _friends_link_down() -> void:
	lobby.clear()
	friends.ready = false
	for f in friends.list:
		f.on = null
	friends_changed.emit()
	_presence_next = _now() + 3.0

## app onlineConnect: an account and an open link, or a note saying why not.
func online_connect() -> bool:
	if connected():
		return true
	if _connect_opening or _reconnecting:
		var t0 := _now()
		while (_connect_opening or _reconnecting) and _now() - t0 < 8.0:
			await get_tree().process_frame
		if connected():
			return true
	if not valid_name():
		set_note("Create a username first, then try again.")
		return false
	set_note("Connecting…")
	_connect_opening = true
	var ok := await _connect_open()
	_connect_opening = false
	if ok:
		set_note("")
		_send_hello()   # presence + my tag + the friends list
	elif note == "Connecting…":
		set_note("Could not reach the Cue Lab server. Check your internet connection.")
	return ok

# a presence link already being opened is waited for and reused instead of torn down (the old race)
func _connect_open() -> bool:
	var t0 := _now()
	while _presence_opening and _now() - t0 < 15.0:
		await get_tree().process_frame
	if connected():
		return true
	if not await sync_account():
		return false
	if connected():
		return true
	return await open_link(await id_token())

# ---------------------------------------------------------------- friends (onFriendsMessage)
func _on_friends(m: Dictionary) -> bool:
	match m.t:
		"me":
			friends.me = {"tag": m.tag, "name": m.name}
			friends_changed.emit()
			_remember_device()
		"device":
			var a := _load_account()
			if not a.is_empty() and m.get("ok", false):
				a.dev = device_lookup()
				_save_account(a)
		"friends":
			lobby = m.get("online", [])
			friends.list = m.list
			friends.reqs = m.reqs
			friends.sent = m.get("sent", [])
			friends.ready = true
			# a list built before a Cancel reached the server (the hello one after reconnecting) still has the
			# request: it stays gone for a few seconds (first review, round 48)
			var t_now := Time.get_ticks_msec()
			friends.sent = friends.sent.filter(func(e): return not (_cancelled_at.has(str(e.get("tag", "")).to_lower()) \
				and t_now - int(_cancelled_at[str(e.get("tag", "")).to_lower()]) < CANCEL_HOLD_MS))
			for r in found.get("list", []):   # sync search rows with accepted / pending / declined state
				if not r.get("friend", false) and m.list.any(func(f): return f.tag == r.tag):
					if r.get("sent", false):
						set_note("You and %s are friends now." % r.name)
					r.friend = true
					r.sent = false
				else:
					r.sent = is_request_sent(str(r.tag))
			friends_changed.emit()
		"presence":
			for f in friends.list:
				if f.tag == m.tag:
					var was = f.on
					f.on = m.on
					f.name = m.name
					if was == null and m.on != null:
						show_top_notice("%s is online" % m.name, Color("#5fe3a4"), 3.5)
					friends_changed.emit()
		"friendReq":
			if not friends.reqs.any(func(r): return r.tag == m.tag):
				friends.reqs.append({"tag": m.tag, "name": m.name})
			friends_changed.emit()
			_show_friend_req_banner(str(m.tag), str(m.name))
		"friendCancel":   # they took their request back (cancel_request on their phone): its banner and row go
			var ct := str(m.get("tag", "")).to_lower()
			friends.reqs = friends.reqs.filter(func(r): return str(r.get("tag", "")).to_lower() != ct)
			for r in found.get("list", []):   # a search row showing Accept for it goes back to Add friend
				if str(r.get("tag", "")).to_lower() == ct:
					r.asked = false
			if ct != "" and _req_banner_tag.to_lower() == ct:
				_dismiss_req_banner()
			friends_changed.emit()
		"friendSent":
			var st := str(m.get("tag", ""))
			_cancelled_at.erase(st.to_lower())   # asked again: their lists show it again
			if st != "" and not is_request_sent(st):
				if not friends.has("sent") or not (friends.sent is Array):
					friends.sent = []
				friends.sent.append({"tag": st, "name": str(m.name)})
			for r in found.get("list", []):
				if st != "" and str(r.tag).to_lower() == st.to_lower():
					r.sent = true
			set_note("Friend request sent to %s. They’ll show here when they accept." % m.name)
			friends_changed.emit()
		"found":
			found = {"q": str(m.q), "list": m.list if typeof(m.list) == TYPE_ARRAY else []}
			for r in found.list:
				if is_request_sent(str(r.tag)):
					r.sent = true
			if found.list.is_empty():
				set_note("No player called “%s”. Check the spelling and try again." % found.q)
			else:
				set_note("")
			friends_changed.emit()
		"declined":
			if not hosting.get("invite", {}).is_empty():
				_code_deadline = 0
				hosting = {}
				room = {}
				_forget()
			set_note(m.name + " declined.")
			toast(m.name + " declined")
			friends_changed.emit()
		"invited":
			_show_challenge(m)
		_:
			return false
	return true

## Find a friend by their username (or tag ID): the results show on the Friends page, each with Add.
func find_player(text: String) -> void:
	var q := text.strip_edges()
	if q.length() < 2:
		set_note("Type your friend’s username.")
		return
	if not await online_connect():
		return
	if not friends.ready:
		_send_hello()
	send({"a": "find", "q": q.left(24)})
	set_note("Searching…")

func clear_found() -> void:
	found = {}
	friends_changed.emit()

func add_friend(text: String) -> void:
	var t := C.clean_tag(text)
	if t == "":
		set_note("Enter a valid username (2–16 letters or numbers).")
		return
	if not await online_connect():
		return
	if not friends.ready:
		_send_hello()
	send({"a": "addFriend", "tag": t})
	set_note("Sending…")
	if not is_request_sent(t):
		if not friends.has("sent") or not (friends.sent is Array):
			friends.sent = []
		friends.sent.append({"tag": t, "name": t})
	for r in found.get("list", []):
		if str(r.tag).to_lower() == t.to_lower():
			r.sent = true
	friends_changed.emit()

func answer_friend(tag: String, name: String, yes: bool) -> void:
	var still: bool = friends.reqs.any(func(r): return str(r.tag).to_lower() == tag.to_lower())
	send({"a": "answerFriend", "tag": tag, "yes": yes})
	if yes and still:   # (not if they had taken it back meanwhile: the server makes no friendship then)
		set_note("You and %s are friends now." % name)

## Takes back a friend request this player sent (user 2026-12-21): it goes from their phone too, so it can no longer
## be accepted. The server never unfriends here, even if they accepted a moment before.
func cancel_request(tag: String, name := "") -> void:
	var low := tag.strip_edges().to_lower()
	var in_search: bool = found.get("list", []).any(func(r): return str(r.tag).to_lower() == low and r.get("sent", false))
	if low == "" or not (is_request_sent(low) or in_search):
		friends_changed.emit()   # (redrawn: the button it came from is usable again)
		return
	if not (outbox is Array) and not await online_connect():   # (tests collect what is sent in outbox)
		friends_changed.emit()   # offline: "Could not reach" shows, the Cancel button comes back to try again
		return
	send({"a": "cancelFriend", "tag": tag})
	_cancelled_at[low] = Time.get_ticks_msec()
	var who := name
	var keep := []
	for s in friends.get("sent", []):
		if str(s.get("tag", "")).to_lower() == low:
			if who == "":
				who = str(s.get("name", tag))
		else:
			keep.append(s)
	friends.sent = keep
	for r in found.get("list", []):
		if str(r.tag).to_lower() == low:
			r.sent = false
	set_note("Friend request to %s cancelled." % (who if who != "" else tag))
	friends_changed.emit()

func remove_friend(tag: String) -> void:
	send({"a": "removeFriend", "tag": tag})

func busy() -> bool:
	return not hosting.is_empty() or (not room.is_empty() and duel_live)

func challenge(f: Dictionary) -> void:
	if busy():
		return
	if not room.is_empty():
		end_online()   # the last game is over: leave its room first
	if not await online_connect():
		return
	hosting = {"invite": {"tag": f.tag, "name": f.name}, "game": online_game}
	send({"a": "invite", "tag": f.tag, "game": online_game})
	set_note("Challenging %s to %s…" % [f.name, GAME_NAMES[online_game]])
	friends_changed.emit()

func _show_challenge(m: Dictionary) -> void:
	if busy():
		send({"a": "decline", "code": m.code})
		return
	if _incoming is Dictionary and _incoming.get("code", "") != "" and _incoming.get("code") != m.get("code"):
		send({"a": "decline", "code": _incoming.code})
	if not room.is_empty():
		end_online()
	_incoming = m
	if _challenge != null:
		_challenge.queue_free()
	var UI := preload("res://scenes/ui/ui.gd")
	var secs := [maxi(5, int(round(float(m.expires))) - 3)]
	if in_table_scene:
		# Inside a solo match/practice: show a compact top-bar banner so we never block the table mid-shot.
		var wrap := CenterContainer.new()
		wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_top_stack.add_child(wrap)
		_challenge = wrap
		var p := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.05, 0.14, 0.11, 0.96)
		sb.set_corner_radius_all(26)
		sb.border_color = UI.GOLD
		sb.set_border_width_all(2)
		sb.content_margin_left = 22
		sb.content_margin_right = 14
		sb.content_margin_top = 8
		sb.content_margin_bottom = 8
		sb.shadow_size = 12
		sb.shadow_color = Color(0, 0, 0, 0.4)
		p.add_theme_stylebox_override("panel", sb)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var lbl := UI.label("", 24, UI.TEXT, true)
		var no := UI.button("Decline", "dark", 22, 118)
		no.pressed.connect(func(): answer_challenge(false))
		var yes := UI.button("Accept", "go", 22, 118)
		yes.pressed.connect(func(): answer_challenge(true))
		row.add_child(UI.dot(UI.GOLD, 14))
		row.add_child(lbl)
		row.add_child(yes)
		row.add_child(no)
		p.add_child(row)
		wrap.add_child(p)
		var t_b := Timer.new()
		wrap.add_child(t_b)
		var tick_b := func():
			lbl.text = "%s · %s (%ds)" % [m.name, GAME_NAMES.get(m.game, "a game"), secs[0]]
			secs[0] -= 1
			if secs[0] < 0 and _incoming == m:
				answer_challenge(false, true)
		tick_b.call()
		t_b.timeout.connect(tick_b)
		t_b.start(1.0)
		Sfx.turn_cue()
		App.buzz(80)
		return
	var host := Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(host)
	_challenge = host
	var pop := UI.popup(host, "Challenge!", 900, func(): answer_challenge(false))
	pop.box.add_child(UI.label("%s challenges you to %s." % [m.name, GAME_NAMES.get(m.game, "a game")], 32, UI.TEXT, false))
	var left := UI.label("", 24, UI.MUTED, false)
	pop.box.add_child(left)
	pop.box.add_child(UI.divider())
	var no := UI.button("Decline", "dark", 32, 280)
	no.pressed.connect(func(): answer_challenge(false))
	var yes := UI.button("Accept", "go", 32, 280)
	yes.pressed.connect(func(): answer_challenge(true))
	pop.box.add_child(UI.row([no, yes], 26))
	var timer := Timer.new()
	host.add_child(timer)
	var tick := func():
		left.text = "%d s to answer" % secs[0]
		secs[0] -= 1
		if secs[0] < 0 and _incoming == m:
			answer_challenge(false, true)
	tick.call()
	timer.timeout.connect(tick)
	timer.start(1.0)
	Sfx.turn_cue()
	App.buzz(80)

func answer_challenge(yes: bool, timed_out := false) -> void:
	var m = _incoming
	_incoming = null
	if _challenge != null:
		_challenge.queue_free()
		_challenge = null
	if m == null:
		return
	if yes:
		if not connected():
			toast("Connection lost · could not join")
			return
		_joining_tag = str(m.get("tag", ""))
		send({"a": "join", "code": m.code, "name": my_name()})
		toast("Joining %s…" % m.name)
	else:
		send({"a": "decline", "code": m.code})
		if timed_out:
			toast("Missed a challenge from " + m.name)

func my_name() -> String:
	return C.clean_name(App.profile_name if App.profile_name != "You" else "Player")

# ---------------------------------------------------------------- the room (onOnline)
func _on_message(m: Dictionary) -> void:
	if _on_friends(m):
		return
	match m.t:
		"created":
			if m.invite:
				hosting = {"code": m.code, "game": m.game, "invite": hosting.get("invite", {})}
				room = {"code": m.code, "role": "host"}
				_code_deadline = _now() + 50.0
				set_note("Challenge sent to %s · waiting for an answer…" % hosting.invite.get("name", "your friend"))
				_save()
			else:   # codes were removed from the app (10 Dec 2026); only invites create rooms now
				room = {"code": m.code, "role": "host"}
				hosting = {"code": m.code, "game": m.game}
				_code_deadline = _now() + 600.0
			return
		"opponent":
			if not hosting.is_empty():
				var g: String = hosting.get("game", online_game)
				var t := str(hosting.get("invite", {}).get("tag", ""))
				if t != "":   # a rejoin has no invite here: keep the saved tag
					opponent_tag = t
				hosting = {}
				_code_deadline = 0
				_start_game(g, "host", m.name, 0, false)
				toast(m.name + " joined. Your break.")
				return
		"joined":
			room = {"code": m.code, "role": "guest"}
			opponent_tag = _joining_tag
			_start_game(m.game, "guest", m.opponent, 0, false)
			toast("Joined %s's game. %s breaks." % [m.opponent, m.opponent])
			return
		"resumed":
			if rejoining:
				rejoining = false
				var saved := _saved()
				if m.opponent != null:
					seq = int(saved.get("seq", 0))
					last_remote = int(saved.get("last", -1))
					push_rule = bool(saved.get("push", false))   # agreed before the drop: still agreed
					coach_allowed = bool(saved.get("coach", false))
					restore_frame_extras(saved, str(m.get("code", saved.get("code", ""))))
					_start_game(m.game, m.role, m.opponent, maxi(0, int(saved.get("frame", 0))), true)
					toast("Back in your game with %s." % m.opponent)
					return
				hosting = {"code": m.code, "game": m.game}
				set_note("Waiting for your friend to join…")
				return
			if not hosting.is_empty() and duel_live == false:
				if m.opponent != null:
					_on_message({"t": "opponent", "name": m.opponent})
				return
		"left":
			if not duel_live:
				lost("Your friend left.")
				return
		"error":
			if m.e == "gone" and not duel_live:
				lost("That game has ended.")
				return
			if (m.e == "busy" or m.e == "unknown") and not _cancelled_at.is_empty():
				# a Cancel the server refused (too many in a minute, or an older server): the request is still
				# there, so the list fetched next must show it again (second review, round 48)
				_cancelled_at.clear()
				if m.e == "unknown":
					send({"a": "friends"})
			if m.e != "gone":
				var t: String = ERRORS.get(m.e, "Could not do that. Please try again.")
				if m.e in FRIEND_ERRORS or m.e == "busy":
					if not hosting.get("invite", {}).is_empty() and not hosting.has("code"):
						hosting = {}
					if m.e in FRIEND_ERRORS or m.e == "busy":
						# Roll back any optimistic sent state that the server rejected.
						send({"a": "friends"})
					set_note(t)
					friends_changed.emit()
				else:
					set_note(t)
				if not duel_live:
					toast(t)
				return
	game_message.emit(m)

## What this phone had for the frame it reopens into: BANK / TCP passes spent and COACH shots left, only when the
## saved room is that room.
func restore_frame_extras(saved: Dictionary, code: String) -> void:
	var same := str(saved.get("code", "")) == code
	var sp = saved.get("passes", {})
	frame_passes = sp.duplicate() if sp is Dictionary and same else {}
	frame_coach = maxi(0, int(saved.get("coach_shots", 0))) if same else 0

func _start_game(g: String, role: String, them: String, fr: int, resumed: bool) -> void:
	if not resumed:
		seq = 0
		last_remote = -1
		push_rule = false
		coach_allowed = false
		frame_passes = {}
		frame_coach = 0
	frame = fr
	opponent = them
	duel_live = true
	_save()
	if _challenge != null:
		answer_challenge(false)
	App.start_online({"game": g, "role": role, "opponent": them, "frame": fr, "resumed": resumed})

## Our move into the room (numbered, so a resent one is applied once).
func send_move(d: Dictionary) -> void:
	seq += 1
	d.n = seq
	_log("move out n=%d %s %s" % [seq, d.get("kind", ""), d.get("call", "")])
	send({"a": "move", "d": d})
	_save()

## Both phones call snooker push strokes (each said "rules:push"): kept with the room so a reconnect keeps it.
var push_rule := false
## BANK / TCP passes this phone spent on the current frame of this room ({"bank": true}): kept with the room, so
## the same frame restored after a drop never takes a second pass (review 25 Dec §1). A new room or frame clears it.
var frame_passes := {}
## COACH shots this phone has for the current frame of this room (earned by an ad, a free shot): kept with the room,
## so reopening the app into the same frame keeps them (owner 26 Dec 2026). A new room or frame clears it.
var frame_coach := 0

## Live-only messages (aim, net): not numbered, never held by the server.
func send_live(d: Dictionary) -> void:
	d.n = seq
	send({"a": "move", "d": d})

func _save() -> void:
	if room.is_empty():
		return
	var c := ConfigFile.new()
	var vals := {"code": room.code, "role": room.role, "game": hosting.get("game", App.launch.get("game", "eight")), "opponent": opponent, "tag": opponent_tag,
			"frame": frame, "seq": seq, "last": last_remote, "push": push_rule, "coach": coach_allowed, "passes": frame_passes, "coach_shots": frame_coach,
			"at": Time.get_unix_time_from_system()}
	for k in vals:
		c.set_value("online", k, vals[k])
	c.save(ONLINE_FILE)

func save_progress() -> void:
	_save()

func _saved() -> Dictionary:
	var c := ConfigFile.new()
	if c.load(ONLINE_FILE) != OK:
		return {}
	var out := {}
	for k in c.get_section_keys("online"):
		out[k] = c.get_value("online", k)
	return out

func _forget() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ONLINE_FILE))

func _try_rejoin() -> void:
	if App.OFFLINE:
		return
	var s := _saved()
	if s.is_empty():
		return
	if not C.valid_code(s.get("code")) or not (s.get("role") in ["host", "guest"]) or Time.get_unix_time_from_system() - float(s.get("at", 0)) > 2 * 3600:
		_forget()
		return
	room = {"code": s.code, "role": s.role}
	opponent = str(s.get("opponent", ""))
	opponent_tag = str(s.get("tag", ""))
	rejoining = true
	toast("Reconnecting to your online game…")
	set_note("Reconnecting to your online game…")
	reconnect()

func _schedule_reconnect(after: float) -> void:
	if room.is_empty():
		return
	_reconnect_at = _now() + after

## app reconnectOnline: open again and take our seat back.
func reconnect() -> void:
	if room.is_empty() or connected() or _reconnecting or _connect_opening:
		return
	_reconnecting = true
	var ok := false
	_log("reconnect try %d" % _reconnect_tries)
	var token := await id_token()
	if token != "" and not room.is_empty():
		ok = await open_link(token, 6.0)
	_log("reconnect open=%s" % ok)
	_reconnecting = false
	if room.is_empty():
		return
	if ok:
		_reconnect_tries = 0
		send({"a": "resume", "code": room.code})
		_send_hello()
		game_message.emit({"t": "_open"})
		return
	_reconnect_tries += 1
	if _reconnect_tries > 40:
		lost("Could not reconnect. The online game has ended.")
		return
	_schedule_reconnect(minf(4.0, 1.0 * _reconnect_tries))   # 1, 2, 3, 4 s: back in a few seconds after the Wi-Fi returns

## The room is gone (app onlineLost). game.gd shows its own ending; elsewhere the Friends note says why.
func lost(msg: String, winner = null) -> void:
	_forget()
	rejoining = false
	var had := not room.is_empty()
	room = {}
	hosting = {}
	coach_allowed = false
	frame_coach = 0
	_reconnect_at = 0
	_code_deadline = 0
	if not presence_wanted() or not connected():
		close_link(true)
	game_message.emit({"t": "_ended", "message": msg, "winner": winner})
	if had:
		set_note(msg)

## Leave the room for good (app endOnline).
func end_online() -> void:
	_forget()
	if connected() and not room.is_empty():
		send({"a": "leave"})
	room = {}
	hosting = {}
	seq = 0
	last_remote = -1
	coach_allowed = false
	frame_coach = 0
	duel_live = false
	_reconnect_at = 0
	_code_deadline = 0
	if not presence_wanted():
		close_link(true)
	friends_changed.emit()

## The online frame is over but the room stays open (rematch) for up to 2 minutes.
func finish_soon() -> void:
	duel_live = false
	_forget()

# ---------------------------------------------------------------- head-to-head (recordFriend)
## Kept under the friend's tag, which never changes; a score saved under their old name (before tags were used,
## or before they renamed) is carried over the first time. Without a tag it falls back to the name.
func _record_key(c: ConfigFile, name: String) -> String:
	var by_name := "online:" + name.left(24).to_lower()
	if opponent_tag == "":
		return by_name
	var key := "tag:" + opponent_tag
	if not c.has_section_key("records", key) and c.has_section_key("records", by_name):
		c.set_value("records", key, c.get_value("records", by_name))
		c.erase_section_key("records", by_name)
	return key

func record(name: String, won: bool) -> Dictionary:
	var c := ConfigFile.new()
	c.load(RECORD_FILE)
	var key := _record_key(c, name)
	var old: Dictionary = c.get_value("records", key, {})
	var r := {"name": name.left(24), "me": int(old.get("me", 0)) + (1 if won else 0), "them": int(old.get("them", 0)) + (0 if won else 1),
		"at": Time.get_unix_time_from_system()}
	c.set_value("records", key, r)
	var keys := c.get_section_keys("records") if c.has_section("records") else PackedStringArray()
	if keys.size() > 30:
		var arr := Array(keys)
		arr.sort_custom(func(a, b): return float(c.get_value("records", a).get("at", 0)) > float(c.get_value("records", b).get("at", 0)))
		for k in arr.slice(30):
			c.erase_section_key("records", k)
	c.save(RECORD_FILE)
	return r

func record_of(name: String) -> Dictionary:
	var c := ConfigFile.new()
	if c.load(RECORD_FILE) != OK:
		return {}
	var key := _record_key(c, name)
	c.save(RECORD_FILE)   # keeps a carried-over score
	return c.get_value("records", key, {})
