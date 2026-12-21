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
var _top_stack: VBoxContainer = null

func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var c := ConfigFile.new()
	if c.load(ACCOUNT_FILE) == OK:
		deleted = c.get_value("account", "deleted", false)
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

## Global interactive top-bar banner for an incoming friend request (visible on menu, store, practice & games).
func _show_friend_req_banner(tag: String, name: String) -> void:
	_dismiss_req_banner()
	if _top_stack == null:
		return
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
	return {"u": str(c.get_value("account", "u")), "p": str(c.get_value("account", "p")), "name": str(c.get_value("account", "name", ""))}

func _save_account(a: Dictionary) -> void:
	var c := ConfigFile.new()
	if a.is_empty():
		c.set_value("account", "deleted", deleted)
	else:
		for k in a:
			c.set_value("account", k, a[k])
	c.save(ACCOUNT_FILE)

func has_account() -> bool:
	return not _load_account().is_empty()

## The account's full name (username plus 3 characters), for deletion requests.
func account_name() -> String:
	return str(_load_account().get("u", ""))

func _cognito(target: String, body: Dictionary) -> Dictionary:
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
		res = await _register(name)
	_acct_busy = false
	return res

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
		return await _register(name)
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
		_save_account(a)
		return "ok" if await _sign_in() else _fail_or_gone()   # the new token carries the new name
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
		"friends":
			lobby = m.get("online", [])
			friends.list = m.list
			friends.reqs = m.reqs
			friends.sent = m.get("sent", [])
			friends.ready = true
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
		"friendSent":
			var st := str(m.get("tag", ""))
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
	send({"a": "answerFriend", "tag": tag, "yes": yes})
	if yes:
		set_note("You and %s are friends now." % name)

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

func _start_game(g: String, role: String, them: String, fr: int, resumed: bool) -> void:
	if not resumed:
		seq = 0
		last_remote = -1
		push_rule = false
		coach_allowed = false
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

## Live-only messages (aim, net): not numbered, never held by the server.
func send_live(d: Dictionary) -> void:
	d.n = seq
	send({"a": "move", "d": d})

func _save() -> void:
	if room.is_empty():
		return
	var c := ConfigFile.new()
	var vals := {"code": room.code, "role": room.role, "game": hosting.get("game", App.launch.get("game", "eight")), "opponent": opponent, "tag": opponent_tag,
			"frame": frame, "seq": seq, "last": last_remote, "push": push_rule, "coach": coach_allowed, "at": Time.get_unix_time_from_system()}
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
