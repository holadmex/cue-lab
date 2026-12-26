extends Node3D
## Play screen: aiming, the aim guide, pull-and-release power, spin, shot playback and the rules.
## Ported from cue-lab dist/app.mjs (canvas.onpointerdown / pointerMove, preview, draw, executeShot / animate).
## Practice and Quick Play (against the computer planner).

const POT_ANIM := 0.6
## Shot playback follows the clock: a slow frame moves the balls on by the time it took (not 1/30 s at most,
## which played snooker in slow motion while the computer planned, 2026-12-16). Up to 0.1 s per frame, so a stall
## never jumps far; a return from the background is not a slow frame (the first frame back counts 1/60 s).
const PLAY_STEP_MAX := 0.1
const STRIKE := 0.12   # app.mjs strikeUntil: the cue goes through the ball for 120 ms before the balls move
const OBJECT_LINE := [14.0, 32.5, 65.0]
const DEFLECT_LINE := [6.0, 11.0, 18.0]
const SNOOKER_LENGTH := 356.9
const AIM_LOG := false   # set true to log aim moves (CUELAB_AIM) for touch diagnosis
const CSS := 2.25   # viewport px per CSS px of the 2D app (1920-wide viewport vs ~853 CSS px)
const CUE_SKINS := {
	"oak": {"aim": 0, "shaft": "#c99a62", "butt": "#3b2414", "ring": "#e6c27a", "tip": "#4f9cc4"},
	"carbon": {"aim": 1, "shaft": "#4b525a", "butt": "#101317", "ring": "#e04848", "tip": "#5aa6c8"},
	"diamond": {"aim": 2, "shaft": "#f4fbff", "butt": "#1c2b4a", "ring": "#bfe8ff", "tip": "#8ad7ff"},
}

var game := "eight"
var cue_skin := "oak"
var table: Node3D
var cam: Camera3D
var hud: Control
var guide_mesh: MeshInstance3D
var cue_stick: Node3D

var cue := {}
var objects: Array = []
var match_state := {}
var angle := 0.0
var power := 0.0
var top := 0.0
var side := 0.0
var shots := 0
var guide_on := true
var bank_on := false
var undo_state = null

var prediction = null     # last simulation for this aim (live or full)
var last_full = null      # last complete (not partial) simulation
var aim_ref = null        # fixed reference stroke for the aim line (power 60, no spin)
var dirty := false
var match_pass := {}   # BANK / TCP passes used for this match (app match.bankPass / tcpPass)
var recorded_ad := false   # this online frame counted once for ad pacing
var activity_id := ""   # this match, recorded once in the progress record
var pre_plan_used := false   # tests: the last computer turn used its early plan
var pre_plan = null      # the computer's early plan for its next turn: {key, done, result}
var full_due := 0.0       # time when the full (not live) preview should run

var drag = null           # "aim", "cue" or a ball dictionary (practice: move any ball)
var editing := false      # Clear table: placing balls from the tray
var lessons = null          # COACH lessons in Practice (scenes/game/lessons.gd)
var free_table := false   # a Clear table session: any ball may be hit and potted, no fouls (user 2026-12-11)
var selected_ball := -1
var aim_start := []
var aim_initial := 0.0
var aim_px = null
var aim_dir := 0
var aim_got_motion := false   # any move event since the finger went down (see _aim_move on release)
var charging := false
var charge_old := 0.0
var pull_base = null
# Where the white finishes for the power being pulled right now (and the spin set on the cue panel): a full
# simulation of the exact shot on a worker thread with its own simulator, so the finish ring follows the pull
# without stalling the frame. {key, white} of the newest finished result; pull_job is the one in flight.
var pull_finish = null
var pull_job := {}
var pull_sim: RefCounted = ClassDB.instantiate("CueSim") if ClassDB.class_exists("CueSim") else null
## The full guide (shot played out to the end) runs on a worker with its own simulator: in snooker it costs
## 14-25 ms on a desktop and 3-4x that on a phone, which froze the cue and the aim line when run in the frame.
var full_job := {}
var full_sim: RefCounted = ClassDB.instantiate("CueSim") if ClassDB.class_exists("CueSim") else null

static func _reaches(r, id: int) -> bool:
	for e in r.get("events", []):
		if e.type == "contact" and 0 in e.get("balls", []) and id in e.get("balls", []):
			return true
	return false

var playing := false
var shot = null
var shot_t := 0.0
## The stroke (user 2026-12-15, "a real feeling"): after a pull the cue drives from where it was drawn back to,
## accelerating like a released string, faster for a harder pull. Computer and remote shots keep the short slide.
var strike_from := -1.0   # how far behind the ball the stroke starts (table units); < 0: the short slide
var strike_dur := STRIKE
var _released := false
var sound_index := 0
var pot_pocket := {}      # ball id -> pocket index, from this shot's pot/scratch events
var ai                     # COACH on this screen (scenes/game/coach_ai.gd)
var mode := "practice"   # "practice", "cpu" (Quick Play) or "online" (a friend, net.gd)
var difficulty := "medium"
## Watch (app startWatch): two computer players, Professional, nobody to touch the table. player_a takes the "human" side.
var watching := false
var player_a := {}
var thinking := false
var demo := false   # the walkthrough is playing a demo shot: no input, the table is put back afterwards
var cpu_job := 0
var cpu_anim = null       # running stick animation (look-around or stroke)
var before_objects: Array = []
var before_match := {}
var start_cue := {}
var before_angle := 0.0
var opponent := {"name": "Alex", "avatar": "p4"}   # Quick Play opponent (app pickCpuOpponent)
const RESULT := preload("res://scenes/game/result_card.gd")
const RATE := preload("res://core/rating.gd")
const AV := preload("res://core/avatars.gd")
const FO := preload("res://core/faceoff.gd")
var faceoff_view = null        # the face-off / ceremony overlay while it plays (scenes/game/faceoff_view.gd)
var peer_char := ""            # online: the friend's face-off character (their "char:" choice)
const Tour := preload("res://scenes/game/tour.gd")
var tour_view = null           # first-play walkthrough overlay (scenes/game/tour.gd)
var _tour_offer := ""          # Quick Play: mention this game's walkthrough once the face-off is over
var tour = null                # this match is a tournament round: {id, round, opponent} (App.launch.tournament)
static var no_intro := false   # tests: start matches without the face-off video

# Quick Play AI reactions (1-3 organic non-predictable reactions per match).
var _cpu_react_budget := 2
var _cpu_react_used := 0
var _cpu_react_shots_since := 0
var _cpu_react_next_at := 0.0
var _cpu_react_pending := false
var _cpu_black_reacted := false

# shot clock (app SHOT_TIME / startClock / applyTimeout) — Quick Play only
const SHOT_TIME := 45.0   # 40 s until COACH waited for its careful plan (owner 2026-12-19: 45 s for every game)
const SNOOKER_SHOT_TIME := 45.0   # snooker plans take longer (phone 16 Dec 2026: COACH 6.3 s): 5 s more (user 2026-12-16)
func shot_time() -> float:
	return SNOOKER_SHOT_TIME if game == "snooker" else SHOT_TIME
var clock_left := 0.0          # seconds left; 0 = not running
var clock_turn = null
var last_tick := 0
var announced_turn = null
var modal = null               # open pop-up over the table (settings, rule choice, nominate, leave)
var bg_paused := false         # app sent to the background
var _foul_key := ""

# TCP · target contact point (app.mjs tcp*)
var measure := false
var coach_id := -1
var coach_angle := 0.0         # radians, direction from the object ball's centre to the contact point
var tcp_aim = null
var tcp_pending = null
var tcp_review = null

# bank power window (app bank-window.mjs via its worker; here time-sliced)
var bank_key := ""
var bank_busy := ""
var bank_res = null
var bank_job := 0
const POCKET_NAMES := ["Top left", "Top middle", "Top right", "Bottom left", "Bottom middle", "Bottom right"]

func _ready() -> void:
	Net.in_table_scene = true
	hud = preload("res://scenes/game/hud.gd").new()
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(hud)
	hud.pull_started.connect(_on_pull_started)
	hud.pull_changed.connect(_on_pull_changed)
	hud.pull_released.connect(_on_pull_released)
	hud.pull_cancelled.connect(_on_pull_cancelled)
	hud.spin_changed.connect(func(t, s): top = t; side = s; _schedule())
	hud.guide_toggled.connect(func(on): guide_on = on; _redraw_guide())
	hud.bank_toggled.connect(func(on):
		if on and not _feature_ok("bank"):
			hud.bank_button.set_pressed_no_signal(false)
			return
		bank_on = on
		if on:
			Metrics.bank_use(metrics_key, Metrics.board_of(game), metrics_mode)
		_schedule())
	hud.undo_pressed.connect(_undo)
	hud.practice_open.connect(_open_practice)
	hud.leave_pressed.connect(_leave)
	hud.tray_add.connect(_tray_add)
	hud.tray_remove.connect(_tray_remove)
	hud.tray_close.connect(func(): editing = false; selected_ball = -1; hud.hide_tray(); _frame(); _sync_hud())
	hud.panel_opened.connect(_dock_panel)
	hud.settings_pressed.connect(_open_settings)
	hud.nominate_pressed.connect(_open_nominate)
	hud.push_out_pressed.connect(func():
		if not _input_blocked() and match_state.get("pushOutAvailable", false):
			match_state.pushOut = not match_state.get("pushOut", false)
		_sync_hud()
		_schedule())
	hud.tcp_pressed.connect(_toggle_tcp)
	hud.tcp_closed.connect(func(): _set_measure(false))
	hud.contact_changed.connect(func(a):
		coach_angle = a
		if tcp_review != null:
			tcp_review.useGreen = false
		_refresh_coach()
		_redraw_guide())
	hud.use_contact_pressed.connect(_use_contact)
	hud.emote_pressed.connect(_send_emote)
	ai = preload("res://scenes/game/coach_ai.gd").new(self)
	lessons = preload("res://scenes/game/lessons.gd").new(self)
	var tour_layer := CanvasLayer.new()
	tour_layer.layer = 5
	add_child(tour_layer)
	tour_view = Tour.new(self)
	tour_layer.add_child(tour_view)
	hud.coach_toggled.connect(func(on): ai.press(on))
	table = Node3D.new()
	table.set_script(load("res://scenes/table/table3d.gd"))
	add_child(table)
	guide_mesh = MeshInstance3D.new()
	guide_mesh.set_script(load("res://scenes/game/guide_draw.gd"))
	add_child(guide_mesh)
	cam = Camera3D.new()
	add_child(cam)
	cue_stick = Node3D.new()
	add_child(cue_stick)
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	# Launched from the menu (App.launch) unless the command line says otherwise (screenshot tools).
	var L: Dictionary = App.launch
	cue_skin = args.get("cue", L.get("cue", "oak"))
	if L.get("mode") == "online" and args.get("mode", "online") == "online":
		online = L.online.duplicate()
		Net.game_message.connect(_on_net)
		Net.pong.connect(_got_pong)
		_build_reconnect_banner()
	watching = (args.get("watch", "1" if L.get("watch", false) else "") != "") and args.get("mode", L.mode) == "cpu"
	new_game(args.get("game", L.game), args.get("mode", L.mode), args.get("level", L.level), args.get("breaker", ""))
	if App.open_lessons:
		App.open_lessons = false
		lessons.open_picker.call_deferred()
	get_viewport().size_changed.connect(_frame)

func new_game(g: String, play_mode := "", level := "", breaker := "") -> void:
	if breaker == "":
		breaker = ("cpu" if match_state.get("breaker", "cpu") == "human" else "human") if not match_state.is_empty() else ("human" if randf() < .5 else "cpu")
	var clear_table := g == "empty"
	pre_plan = null
	_result_left = true   # a new frame never gets the last frame's rating card
	_clear_bank()
	_cpu_react_budget = randi_range(1, 3)
	_cpu_react_used = 0
	_cpu_react_shots_since = 0
	_cpu_react_next_at = 0.0
	_cpu_react_pending = false
	_cpu_black_reacted = false
	_close_rating()
	away_for = 0.0   # an old outage never makes a new frame's win claim acceptable
	activity_id = "%d-%d" % [Time.get_unix_time_from_system() * 1000, randi()]
	_ad_ms_seen = Shop.ad_ms   # ads before this frame (the menu's) are no credit for its clock (first review)
	_ad_credit = 0.0
	if hud != null:
		hud.toast("")   # the last table's note ("Setup restored…") is not about the new rack (phone 2026-12-19, F12)
	recorded_ad = false
	match_pass = {}
	Shop.begin_session("practice" if (play_mode if play_mode != "" else mode) == "practice" else ("watch" if watching else "match"))
	if not App.owns(cue_skin):
		cue_skin = "oak"
		App.set_cue("oak")
	if lessons != null and not lessons.starting:
		lessons.stop()
	if ai != null and ai.on:
		ai.set_on(false)
	if ai != null:
		ai.new_match()   # COACH shots are per match / practice session
	if clear_table:
		g = "eight"
	game = g
	if play_mode != "":
		mode = play_mode
	if ai != null and mode == "online":
		ai.credits = Net.frame_coach   # this frame's COACH shots, kept with the room (0 for a new frame; owner 26 Dec)
	if ai != null:
		ai.badge()   # the mode is known now: online friend games show ASK on COACH
	if level != "":
		difficulty = level
	cpu_job += 1
	cpu_shot = null
	thinking = false
	cpu_anim = null
	for c in get_children():
		if c is WorldEnvironment or c is DirectionalLight3D or c is OmniLight3D:
			c.queue_free()
	table.build(g, App.cloth)
	Stage.light(self, Phys.W, Phys.H)
	_build_cue_stick()
	var rack: Dictionary
	var resumed: bool = mode == "online" and online.get("resumed", false)
	if mode == "online":
		# both phones rack the same table from the room code (app seededRandom); host breaks frame 0, then alternate
		var fr := int(online.get("frame", 0))
		breaker = "human" if (online.get("role") == "host") == (fr % 2 == 0) else "cpu"
		rack = Rules.make_rack(g, NC.seeded_random(str(Net.room.get("code", "")) + (":%d" % fr if fr else "")))
		_reset_online()
	else:
		rack = Rules.make_rack(g)
	cue = rack.cue
	cue.id = 0
	cue.active = true
	objects = rack.objects
	if mode == "online":
		_quantize_online_table(true)
	match_state = Rules.create_match(_rules_level(), g, breaker if _duel() else "human")
	match_state.solo = mode == "practice"
	if mode == "online" and not Net.push_rule:
		match_state.noPush = true   # no push-stroke foul until both phones say they call it ("rules:push", _on_net)
		if resumed:
			Net.send_move({"kind": "choice", "call": "rules:push"})   # back after a drop, not agreed yet: ask again
	tour = App.launch.get("tournament") if mode == "cpu" and not watching else null
	if tour != null:
		# tournament round: the bracket's opponent with its portrait (app continueTournament start)
		var meta = Progress.opponent_meta(str(tour.opponent))
		opponent = {"name": str(tour.opponent), "avatar": meta.avatar if meta != null else "p2"}
		match_state.opponentName = opponent.name
		App.I18n.keep_name(str(opponent.name))
	elif mode == "cpu":
		# Watch: the player's own character is not in the match (review R25-F4)
		opponent = AV.pick_opponent(App.profile_name, "" if watching else App.character, "" if watching else FO.outfit_of(game))
		match_state.opponentName = opponent.name
		App.I18n.keep_name(str(opponent.name))
		if watching:
			player_a = AV.pick_opponent(str(opponent.name), FO.opponent_char(str(opponent.name), null), FO.outfit_of(game))
			match_state.watch = true
			match_state.playerAName = player_a.name
	elif mode == "online":
		var pool: Array = AV.ids().filter(func(a): return a != App.profile_avatar)
		if opponent.get("name") != online.get("opponent") or not pool.has(opponent.get("avatar")):
			opponent = {"name": str(online.get("opponent", "Friend")), "avatar": pool[randi() % pool.size()]}
		match_state.opponentName = opponent.name
		App.I18n.keep_name(str(opponent.name))
		match_state.message = str(match_state.get("message", "")).replace("Opponent", opponent.name)
		var rec := Net.record_of(opponent.name)
		if not rec.is_empty():
			match_state.message = str(match_state.message).strip_edges().trim_suffix(".") + " · You %d – %d %s" % [int(rec.get("me", 0)), int(rec.get("them", 0)), opponent.name]
		Net.duel_live = true
	hud.set_match_mode(_duel())
	hud.clock.get_parent().visible = not watching   # app: no shot clock in Watch
	hud.react_button.visible = _duel() and not watching
	hud.set_watch(watching)
	hud.hide_foul()
	_foul_key = ""
	clock_left = 0.0
	clock_turn = null
	announced_turn = null
	tcp_aim = null
	tcp_pending = null
	tcp_review = null
	coach_id = -1
	_set_measure(false)
	if modal != null:
		modal.root.get_parent().get_parent().queue_free()
		modal = null
	editing = clear_table and mode == "practice"
	free_table = editing
	selected_ball = -1
	if editing:
		objects = []
		cue.x = Phys.W * 0.23
		cue.y = Phys.H / 2
		match_state.breaking = false
		match_state.ballInHand = false
		match_state.message = "Place balls, then shoot"
		hud.show_tray([])
		hud.toast("Tap a ball to add it, drag to place, then shoot.")
	else:
		hud.hide_tray()
	shots = 0
	if ai != null:
		ai._shown_route = []   # a new rack: no "2" kept from the last one (second review R50-4)
	power = 0
	top = 0
	side = 0
	hud.reset_spin()
	angle = _break_angle()
	prediction = null
	last_full = null
	aim_ref = null
	undo_state = null
	playing = false
	_frame()
	_place_balls()
	_sync_hud()
	_schedule()
	# Just-in-time AdMob preloading: only request ads when this match/mode can actually show them.
	if _duel() and not watching:
		Shop.preload_interstitial_if_eligible("match")
		Shop.preload_rewarded()
	elif watching:
		Shop.preload_interstitial_if_eligible("watch")
	elif mode == "practice":
		Shop.preload_rewarded()
	_metrics_start(clear_table)
	_maybe_tour()   # before the face-off: a resumed match calls _play_on straight away
	_face_off(resumed)

# ---------------------------------------------------------------- usage statistics (core/metrics.gd)
var metrics_key := ""         # this frame's key for its once-per-frame events (an online frame: its room and frame)
var metrics_mode := ""        # this frame's mode in the event dictionary's words
var _coach_shown := 0         # COACH plans shown this frame
var _metrics_frame := false   # this frame sent cl_match_start, so its result card sends cl_match_end

## A lesson table (or the practice table behind the lesson picker opened from the menu) is not a match: lessons
## have cl_lesson_complete; COACH and BANK there still count, as mode "lesson".
func _metrics_start(clear_table: bool) -> void:
	var lesson_on: bool = App.open_lessons or (lessons != null and (lessons.starting or lessons.active()))
	metrics_mode = "watch" if watching else ("lesson" if lesson_on else ("tournament" if tour != null else ("clear" if clear_table else mode)))
	if not (metrics_mode in Metrics.MODES):
		metrics_mode = "practice"
	# an online frame keeps its key through a reconnection or a resume (the room code never leaves the phone: hashed
	# here, kept only in the local once-list)
	metrics_key = ("online:%d" % hash(str(Net.room.get("code", "")) + ":" + str(online.get("frame", 0)))) if mode == "online" else activity_id
	_coach_shown = 0
	if ai != null:
		ai._metrics_plan = null
	_metrics_frame = metrics_mode != "lesson"
	if not _metrics_frame:
		return
	if tour != null:
		var tid := str(tour.get("id", ""))
		Metrics.tournament_entry(tid if tid != "" else activity_id, Metrics.board_of(game), _metrics_level())
	Metrics.match_start(metrics_key, Metrics.board_of(game), metrics_mode, _metrics_level())

func _metrics_level() -> String:
	return Metrics.level_of(difficulty) if mode == "cpu" and not watching else "none"

## COACH showed a plan (coach_ai.show): the frame's first one is the advice event; each one counts for the frame.
func metrics_coach() -> void:
	_coach_shown += 1
	Metrics.coach_advice(metrics_key, Metrics.board_of(game), metrics_mode)

## The frame's end (once per frame): the result card, an online abort, or leaving (forced: aborted, or loss for an
## online forfeit).
func _metrics_end(forced := "", ended := "played") -> void:
	if not _metrics_frame:
		return
	var w = match_state.get("winner")
	var result := "aborted" if w == "aborted" else ("over" if watching else ("win" if w == "human" else "loss"))
	if not watching and mode == "practice" and w != "aborted":
		result = "cleared" if w == "human" else "over"
	if forced != "":
		result = forced
	Metrics.match_end(metrics_key, Metrics.board_of(game), metrics_mode, _metrics_level(), result, _coach_shown, ended)

## First play of 8-ball or snooker (handoff G): the walkthrough in Practice; in Quick Play only a mention, once,
## after the face-off (a match is never interrupted); never online, in Watch or in a lesson (it has its own).
func _maybe_tour() -> void:
	if tour_view == null or watching or App.open_lessons or (lessons != null and lessons.starting):
		return
	if tour_view.active():
		if free_table and tour_view.id != "coach":
			tour_view.stop()   # Clear table: the ball tray is no place for the aim/shoot steps; the step stays saved
			return
		if tour_view.id == "coach" or tour_view.id == game:
			return
		tour_view.stop()   # Practice switched game: this game's own walkthrough (or none) takes over
	if mode == "practice" and game in ["eight", "snooker"] and not free_table and Tour.pending(game):
		tour_view.start(game)
	elif mode == "cpu" and tour == null and game in ["eight", "snooker"] and Tour.state(game) == null:
		Tour.set_state(game, "offered")
		_tour_offer = game

## The computer's first shot waits for the face-off (app faceOff(queueComputer)).
func _play_on() -> void:
	if _tour_offer != "":
		var note: String = tr("New to %s? Practice has a short walkthrough · replay it from Guide") % tr(App.GAME_NAMES.get(_tour_offer, _tour_offer))
		_tour_offer = ""
		hud.toast(note)
		get_tree().create_timer(6.0).timeout.connect(func():   # a few seconds, then the turn message is back
			if is_instance_valid(hud) and hud.toast_text == note:
				hud.toast(""))
	if _cpu_due(match_state):
		_cpu_turn.call_deferred()

# ---------------------------------------------------------------- face-off and trophy ceremony (app faceOff, playCeremony)
## Before a match with the computer (Quick Play, Watch, a tournament round) or a friend: the handshake video.
## Not in practice or lessons, and not when an online game is picked up again after a drop.
func _face_off(resumed := false) -> void:
	if faceoff_view != null and faceoff_view.has_method("finish"):
		faceoff_view.finish()
	if not _duel() or resumed or no_intro:
		_play_on()
		return
	if mode == "online":
		# tell the friend's phone who I am (an older app shows its face-off with it) and that this phone calls push strokes
		for cm in FO.char_messages(App.character):
			Net.send_move({"kind": "choice", "call": cm})
		Net.send_move({"kind": "choice", "call": "rules:push"})   # this phone calls push strokes (see _on_net)
		# Friends Hangout: no face-off for now (user 2026-12-17: until the rest are recorded); the match starts
		_play_on()
		return
	if not watching and App.character == "":
		# first match: the player picks their own character once (editable under Profile)
		faceoff_view = RefCounted.new()   # holds the table still while the picker is open
		preload("res://scenes/ui/character.gd").open(_modal_host(), func(c: String):
			faceoff_view = null
			if c == "":
				_play_on()
				return
			_character_picked(c)
			_run_face_off())
		return
	_run_face_off()

## The first match's character pick: a Quick Play opponent without a recorded face-off with it is replaced; a
## tournament started before the pick keeps the character, so its coin rounds steer by it (review R25-F2).
func _character_picked(c: String) -> void:
	var oc: String = FO.opponent_char(str(opponent.name), null)
	if tour == null and (oc == c or not FO.has_clip(c, oc, FO.outfit_of(game))):
		opponent = AV.pick_opponent(App.profile_name, c, FO.outfit_of(game))
		match_state.opponentName = opponent.name
		App.I18n.keep_name(str(opponent.name))
		_sync_hud()
	var pt = App.progress.get("tournament") if App.progress is Dictionary else null
	if tour != null and pt is Dictionary and pt.get("id") == tour.get("id"):
		if Progress.seat_recorded(pt, c):
			# this round's opponent had no recorded face-off with the character just picked (review R25-S1)
			tour.opponent = pt.players[1]
			var meta = Progress.opponent_meta(str(tour.opponent))
			opponent = {"name": str(tour.opponent), "avatar": meta.avatar if meta != null else "p2"}
			match_state.opponentName = opponent.name
			App.I18n.keep_name(str(opponent.name))
			_sync_hud()
		App.save_progress()

func _run_face_off() -> void:
	var outfit := "snooker" if game == "snooker" else "pool"
	var g: String = Rules.GAME_NAMES.get(game, "Match")
	var mode_text: String = ("Tournament · " + Progress.ROUNDS[int(tour.round)]) if tour != null else (g + " · Friend" if mode == "online" else (g + " · Watch" if watching else g + " · 1 on 1"))
	var left_name: String = str(player_a.get("name", "Player")) if watching else App.profile_name
	var right_name: String = str(opponent.get("name", "Opponent"))
	var left_c: String = FO.opponent_char(left_name, null) if watching else (App.character if App.character != "" else "alex")
	var right_c: String = peer_char if mode == "online" and peer_char in FO.CHARS else FO.opponent_char(right_name, left_c)
	var info: Dictionary = FO.view_info(left_name, left_c, right_name, right_c, outfit, mode_text)
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	faceoff_view = preload("res://scenes/game/faceoff_view.gd").play(layer, info, func():
			faceoff_view = null
			layer.queue_free()
			_play_on())

## Tournament champion: the trophy ceremony video, then the result card (app playCeremony).
func _ceremony(next: Callable) -> void:
	var c := App.character if App.character != "" else "alex"
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	faceoff_view = preload("res://scenes/game/faceoff_view.gd").play(layer, {"src": FO.ceremony_clip(c, "snooker" if game == "snooker" else "pool"),
		"mode": "Tournament champion · Trophy ceremony", "left_name": "🏆 " + (App.profile_name if App.profile_name != "You" else "Champion"),
		"left_char": c, "max_ms": 9000, "ceremony": true}, func():
			faceoff_view = null
			layer.queue_free()
			next.call())

func _break_angle() -> float:
	var target := Vector2(Phys.W * (0.75 if game == "snooker" else 0.68), Phys.H / 2)
	var initial := rad_to_deg(atan2(target.y - cue.y, target.x - cue.x))
	if game == "snooker":
		# The blue blocks the centre of a new rack. Start on a visible red,
		# not on a colour that would make the default break a foul.
		var legal := Rules.legal_targets(match_state, objects)
		var closest := INF
		var chosen := initial
		for ball in _active():
			if not int(ball.id) in legal:
				continue
			var candidate := rad_to_deg(atan2(ball.y - cue.y, ball.x - cue.x))
			var hit := Guide.aim_hit_at(cue, candidate, _active(), null)
			if hit.get("hit") == null or not int(hit.hit.id) in legal:
				continue
			var distance := absf(Guide.wrap_angle(candidate - initial))
			if distance < closest:
				closest = distance
				chosen = candidate
		return chosen
	return initial

func _frame() -> void:
	if hud == null or not hud.is_inside_tree():
		return
	var r: Rect2 = hud.table_rect()
	if _medium():
		# app .medium-board .table-area: 88 % of the space, centred
		r = Rect2(r.get_center() - r.size * 0.44, r.size * 0.88)
	Stage.frame_camera(cam, get_viewport().get_visible_rect().size, r, Phys.W, Phys.H, table.frame_w)
	var vs := get_viewport().get_visible_rect().size
	table.set_hud_edge(Vector2(224.0 / vs.x, 86.0 / vs.y), App.power_side == "right", 204.0 / vs.x)

## app mediumBoard(): Medium table size applies to the pool games only.
func _medium() -> bool:
	return App.board_size == "medium" and game != "snooker"

# ---------------------------------------------------------------- helpers
func _active() -> Array:
	return objects.filter(func(b): return b.get("active", true) != false)

func _aim_level() -> int:
	return CUE_SKINS.get(cue_skin, CUE_SKINS.oak).aim

func _guide_scale() -> float:
	return Phys.W / SNOOKER_LENGTH * (0.65 if _medium() else 1.0)

## The power and spin the guide works the shot out with: the computer's planned stroke while it plays it (the power
## bar filling and the spin dot gliding are only its animation: user 2026-12-18 saw "Too soft to reach" early in
## every computer pull), else the player's controls.
var cpu_shot = null   # the computer's plan from the moment it is ready until the shot is over
func _cpu_inputs() -> bool:
	return cpu_shot != null and _cpu_has_table()

func _guide_power() -> float:
	if _cpu_inputs():
		return float(cpu_shot.power)
	return 100.0 if not charging and power < 2 else power

func _guide_spin() -> Vector2:
	return Vector2(float(cpu_shot.get("top", 0.0)), float(cpu_shot.get("side", 0.0))) if _cpu_inputs() else Vector2(top, side)

static func pull_power(f: float) -> float:
	var v: float = Phys.power_to_speed(100) * pow(f, 1.35)
	return roundf((-6 + sqrt(36 + .14 * v)) / .07 * 10) / 10

static func pull_share(p: float) -> float:
	return pow(Phys.power_to_speed(maxf(0, p)) / Phys.power_to_speed(100), 1 / 1.35)

func _current(pw: float, until = null, track := true) -> Dictionary:
	var sp := _guide_spin()
	var o := {"game": game, "cue": cue, "objects": objects, "angle": angle, "power": pw, "top": sp.x, "side": sp.y, "track": track, "record": false, "packed": true}
	if until != null:
		o.until = until
	return o

## Table point under a screen position (on the plane through the ball centres).
func _table_point(screen: Vector2) -> Array:
	var o := cam.project_ray_origin(screen)
	var d := cam.project_ray_normal(screen)
	var t := (Phys.R - o.y) / d.y if absf(d.y) > 1e-6 else 0.0
	var p := o + d * t
	return [p.x, p.z]

# ---------------------------------------------------------------- preview
func _schedule() -> void:
	dirty = true

func _preview(live: bool) -> void:
	if playing:
		return
	var lvl := _aim_level()
	var until = Guide.guide_until(OBJECT_LINE[lvl] * _guide_scale(), DEFLECT_LINE[lvl] * _guide_scale(), bank_on) if live else null
	prediction = Phys.simulate(_current(_guide_power(), until))
	prediction.aim = angle
	prediction.simPower = _guide_power()
	if not prediction.partial:
		prediction.finish_key = _full_key()
		last_full = prediction
	if _guide_spin() != Vector2.ZERO:
		aim_ref = Phys.simulate(_current(60.0, {"kind": "aimRef"}, false).merged({"top": 0.0, "side": 0.0}, true))
		aim_ref.aim = angle
		aim_ref.cueX = cue.x
		aim_ref.cueY = cue.y
	else:
		aim_ref = null
	if not live:
		_request_bank_window()
	_redraw_guide()

func _paused() -> bool:
	if mode == "online":
		return bg_paused or faceoff_view != null
	return bg_paused or modal != null or faceoff_view != null

var _last_live_preview_ms := 0
## Shot timing for the phone log (CUELAB_SHOT): working out the shot, then each frame of playback (seconds).
var _shot_log := {}
var pre_planner: Planner = null   # the planner thinking about the computer's next shot while this one plays
var _back_from_bg := false   # the next frame follows a pause in the background, not a slow frame
var _ad_ms_seen := 0         # Shop.ad_ms at the last frame
var _ad_credit := 0.0        # seconds an ad of ours was up, not yet taken off the shot clock's next step

func _process(dt: float) -> void:
	var elapsed := dt   # the shot clock still counts all of it (time away included), except our own ads (below)
	var play_dt := dt   # the shot's playback: the time away is not shown as a jump
	# Away on our own ad (COACH's reward ad, F5): no clock while it is up, and the resume frame's long step loses the
	# ad's time, whichever comes first, the close report or that frame. Online the other phone waits on this clock,
	# so there it keeps counting.
	var ad_gap := float(Shop.ad_ms - _ad_ms_seen) / 1000.0
	_ad_ms_seen = Shop.ad_ms
	if mode != "online":
		_ad_credit += ad_gap
		if Shop.ad_up():
			elapsed = 0.0
	if _back_from_bg:
		_back_from_bg = false
		play_dt = minf(play_dt, 1.0 / 60.0)
	if App.LOCAL_BUILD and play_dt > 0.05:   # a slow frame in the phone log (test builds), with what was going on
		print("CUELAB_FRAME %d ms game=%s playing=%s drag=%s pull=%.2f full_job=%s pre_plan=%s coach=%s" % [int(play_dt * 1000), game, playing, drag,
			power, not full_job.is_empty(), pre_plan != null and not pre_plan.get("done", true), ai.plan != null])
	dt = minf(dt, 1.0 / 30.0)
	if mode == "online":
		_online_tick(dt)
	if _paused():
		return
	if playing:
		if not _shot_log.is_empty():
			_shot_log.frames.append(play_dt)
		_animate(minf(play_dt, PLAY_STEP_MAX))
		return
	_check_balls_shown()
	if _ad_credit > 0.0:
		elapsed = maxf(0.0, elapsed - _ad_credit)
		_ad_credit = 0.0
	_run_clock(elapsed)
	if mode == "online" and match_state.get("turn") == "cpu":
		_step_remote_aim(dt)
	if cpu_anim != null:
		cpu_anim.call(dt)
	var now := Time.get_ticks_msec() / 1000.0
	_pull_finish_tick()
	if dirty:
		var now_ms := Time.get_ticks_msec()
		# Snooker has 22 balls: pace live aim previews to ~35 Hz during continuous drag so cue motion stays buttery 60 fps.
		if game == "snooker" and drag is String and drag == "aim" and now_ms - _last_live_preview_ms < 28:
			_redraw_guide()
		else:
			dirty = false
			_last_live_preview_ms = now_ms
			_preview(true)
			full_due = now + (0.20 if game == "snooker" else 0.15)
	elif full_due > 0 and now >= full_due:
		full_due = 0
		_start_full_preview()
	_full_preview_tick()
	if ai.pace_over() and not playing:   # the paced green check: the colour for the aim held, a frame or two after the finger stops
		_redraw_guide()
	ai.sync(now)
	_place_cue_stick()

func _enter_tree() -> void:
	_leaving = false   # (never re-added today; a node put back in the tree draws again)

func _exit_tree() -> void:
	_leaving = true   # the camera and table are going: nothing redraws the guide from here (lesson tidy-up did)
	Net.in_table_scene = false
	if lessons != null:
		lessons.stop()
	if ai != null:
		ai.leave()   # its plan, fine pass or route check still running would read the closed table
	if not pull_job.is_empty():
		WorkerThreadPool.wait_for_task_completion(pull_job.task)
		pull_job = {}
	if not full_job.is_empty():
		WorkerThreadPool.wait_for_task_completion(full_job.task)
		full_job = {}

## The table and shot the full guide was worked out for: a result is used only if nothing changed meanwhile.
func _full_key() -> String:
	var h := 0.0
	for b in objects:
		h += float(b.x) * 1.37 + float(b.y) * 7.13 + (0.0 if b.get("active", true) != false else 1000.0 + int(b.id))
	var sp := _guide_spin()
	return "%.5f,%.4f,%.4f,%.3f,%.4f,%.4f,%d,%.4f" % [angle, cue.x, cue.y, _guide_power(), sp.x, sp.y, objects.size(), h]

func _start_full_preview() -> void:
	if playing:
		return
	if full_sim == null:   # no native simulator: as before, on this thread
		_preview(false)
		return
	if not full_job.is_empty():
		full_due = Time.get_ticks_msec() / 1000.0 + 0.05   # one at a time: try again once the running one is done
		return
	var opts := _current(_guide_power()).duplicate()
	opts.cue = cue.duplicate(true)
	opts.objects = objects.duplicate(true)
	var job := {"key": _full_key(), "out": {}, "power": _guide_power(), "angle": angle}
	var sim := full_sim
	job.task = WorkerThreadPool.add_task(func(): job.out = sim.simulate(opts))
	full_job = job

func _full_preview_tick() -> void:
	if full_job.is_empty() or not WorkerThreadPool.is_task_completed(full_job.task):
		return
	WorkerThreadPool.wait_for_task_completion(full_job.task)
	var job := full_job
	full_job = {}
	if playing or not (job.out is Dictionary) or not job.out.has("end") or job.key != _full_key():
		return   # the aim or the table moved on: the next pause starts a fresh one
	prediction = job.out
	prediction.aim = job.angle
	prediction.simPower = job.power
	if not prediction.get("partial", false):
		prediction.finish_key = _full_key()
		last_full = prediction
	_request_bank_window()
	_redraw_guide()

## The shot exactly as it would be struck now (pulled power, panel spin), as a key for the finish ring.
func _pull_key() -> String:
	return "%.5f,%.4f,%.4f,%.3f,%.4f,%.4f" % [angle, cue.x, cue.y, power, top, side]

## The same key without the pace: a finish from a moment ago in the same pull still belongs to this aim.
func _pull_aim_key() -> String:
	return "%.5f,%.4f,%.4f,%.4f,%.4f" % [angle, cue.x, cue.y, top, side]

func _pull_finish_tick() -> void:
	if _cpu_inputs():
		return   # the computer's pull: its finish is the plan's own full guide (_cpu_stroke), not the animated bar
	if not pull_job.is_empty():
		if not WorkerThreadPool.is_task_completed(pull_job.task):
			return
		WorkerThreadPool.wait_for_task_completion(pull_job.task)
		var r: Dictionary = pull_job.out
		var key: String = pull_job.key
		var job_aim: String = pull_job.get("aim", "")
		pull_job = {}
		if charging and job_aim == _pull_aim_key() and r.has("end"):
			# kept while the thumb is still moving (same aim, cue and spin, last pace): the ring follows the pull a
			# job behind instead of vanishing until the thumb stops (owner 2026-12-23: "dances around")
			pull_finish = {"key": key, "aim": _pull_aim_key(), "white": r.end[0], "events": r.get("events", [])}
			_redraw_guide()
	if not charging or cue.is_empty() or power < 2:
		return
	var key := _pull_key()
	if pull_finish != null and pull_finish.key == key:
		return
	var opts := {"game": game, "cue": cue.duplicate(true), "objects": objects.duplicate(true), "angle": angle, "power": power,
		"top": top, "side": side, "record": false, "packed": true}
	var job := {"key": key, "aim": _pull_aim_key(), "out": {}}
	if pull_sim == null:   # no native simulator: same physics on this thread
		var r_pf := Phys.simulate(opts)
		pull_finish = {"key": key, "aim": _pull_aim_key(), "white": r_pf.end[0], "events": r_pf.get("events", [])}
		_redraw_guide()
		return
	var sim := pull_sim
	job.task = WorkerThreadPool.add_task(func(): job.out = sim.simulate(opts))
	pull_job = job

# ---------------------------------------------------------------- input (table)
func _unhandled_input(e: InputEvent) -> void:
	if playing or charging or demo or _cpu_has_table() or modal != null:
		return
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed:
			var p := _table_point(e.position)
			var off: bool = p[0] < 0 or p[0] > Phys.W or p[1] < 0 or p[1] > Phys.H
			# TCP on: tapping a ball makes it the target (app canvas.onpointerdown, measure branch)
			if measure and not editing and match_state.get("winner") == null:
				for b in _active():
					if Guide._d(p, [b.x, b.y]) < Phys.R * 2:
						coach_id = int(b.id)
						hud.toast("")
						if tcp_review == null or int(tcp_review.id) != coach_id:
							_tcp_default(b)
						hud.tcp_panel.visible = true
						hud.spin_panel.visible = false
						_refresh_coach()
						_dock_panel(hud.tcp_panel)
						_redraw_guide()
						return
			var grab = null
			if not off and mode == "practice" and (editing or lessons == null or not lessons.active()):
				var reach: float = Phys.R * (1.8 if editing else 1.15)
				for b in [cue] + _active():
					if Guide._d(p, [b.x, b.y]) < reach:
						grab = b
						break
			if grab != null:
				drag = grab
				if editing:
					selected_ball = int(grab.id) if int(grab.id) != 0 else -1
					if hud.tray_remove_button != null:
						hud.tray_remove_button.disabled = selected_ball < 0
			elif not off and match_state.get("ballInHand", false) and Guide._d(p, [cue.x, cue.y]) < 12:
				drag = "cue"
			else:
				drag = "aim"
				aim_start = p
				aim_initial = angle
				aim_px = e.position
				aim_dir = 0
				aim_got_motion = false
		else:
			# Android (Godot's gesture handler) sends no move events until the finger passes the touch slop
			# (~27 px), so a small fine-aim nudge arrives only as the lift position: turn the stick by it now.
			if drag is String and drag == "aim" and not aim_got_motion and aim_px != null:
				if lessons != null and lessons.active() and e.position.distance_to(aim_px) > 2.0:
					lessons.shrink_for_aim()
				_aim_move(e.position)
			drag = null
			aim_px = null
			aim_dir = 0
			_schedule()
	elif e is InputEventMouseMotion and drag != null:
		var p := _table_point(e.position)
		if (drag is String and drag == "aim"):
			if not aim_got_motion and lessons != null and lessons.active():
				lessons.shrink_for_aim()   # aiming: the lesson card makes way (user 2026-12-17)
			aim_got_motion = true
			_aim_move(e.position)
		elif drag is Dictionary:
			# practice: move any ball (app.mjs pointerMove), kept on the cloth and off the other balls
			var R2: float = Phys.R
			var bx := clampf(p[0], R2 + .15, Phys.W - R2 - .15)
			var by := clampf(p[1], R2 + .15, Phys.H - R2 - .15)
			var free := true
			for b in [cue] + _active():
				if b != drag and Vector2(b.x - bx, b.y - by).length() <= 2 * R2 + .1:
					free = false
			if free:
				drag.x = bx
				drag.y = by
				table.set_ball(drag)
				last_full = null
				if ai != null:
					ai._shown_route = []   # a rearranged table: the "2" COACH promised was for the old one (recheck 26 Dec §4)
				if hud.spin_panel.visible:
					_dock_panel(hud.spin_panel)
				elif hud.tcp_panel.visible:
					_dock_panel(hud.tcp_panel)
				_schedule()
		elif (drag is String and drag == "cue"):
			var R: float = Phys.R
			var x := clampf(p[0], R + .15, Phys.W / 4 if match_state.get("placement") == "head" else Phys.W - R - .15)
			var y := clampf(p[1], R + .15, Phys.H - R - .15)
			var ok: bool = (game != "snooker" or Rules.in_d({"x": x, "y": y}))
			for b in _active():
				if Vector2(b.x - x, b.y - y).length() <= 2 * R + .1:
					ok = false
			if ok:
				cue.x = x
				cue.y = y
				table.set_ball(cue)
				if hud.spin_panel.visible:
					_dock_panel(hud.spin_panel)
				elif hud.tcp_panel.visible:
					_dock_panel(hud.tcp_panel)
				_schedule()


## Aim drag step: smooth progressive precision (fine micro-aim on slow/long drags, fast sweep on quick drags).
func _aim_move(pos: Vector2) -> void:
	var p := _table_point(pos)
	var moved: float = (pos - aim_px).length() / CSS
	var is_ios := OS.has_feature("ios")
	# Progressive speed curve: tiny finger moves turn very finely (0.20x) for pinpoint long shots, fast sweeps reach 0.92x.
	var fine := clampf((moved - 0.8) / 7.5, 0.0, 1.0)
	var rate: float = (0.18 + 0.56 * fine * fine) if bank_on else (0.20 + 0.72 * fine * fine)
	if is_ios:
		# iOS delivers zero-slop 120-240 Hz touch events; keep fine aiming matched to Android.
		rate *= 0.52
	# Distance-aware precision on slow drags: far object balls need finer angular steps so aiming isn't jumpy.
	var hit_now := _aim_hit()
	if moved < 5.0 and hit_now.get("hit") != null:
		var d_hit := Vector2(float(hit_now.hit.x) - float(cue.x), float(hit_now.hit.y) - float(cue.y)).length()
		if d_hit > 65.0:
			rate *= clampf(1.0 - (d_hit - 65.0) / 260.0, 0.55, 1.0)
	# Gentle micro-slowdown when passing right across COACH's suggested aim on a fine drag (100% manual aim, no auto-snap).
	if moved < 5.0 and ai != null and ai.on and ai.plan != null and ai.plan.has("aim") and ai.plan.get("place") == null:
		var diff_c := absf(Guide.wrap_angle(angle - float(ai.plan.aim)))
		var slow_band := 0.9 if (hit_now.get("hit") != null and Vector2(float(hit_now.hit.x) - float(cue.x), float(hit_now.hit.y) - float(cue.y)).length() < 30.0) else 0.45
		if diff_c < slow_band:
			rate *= 0.45
	var next := Guide.drag_aim(aim_start, p, [cue.x, cue.y], aim_initial, rate)
	var max_step := 4.5 if is_ios else 10.0
	var turn := clampf(Guide.wrap_angle(next - aim_initial), -max_step, max_step)
	next = Guide.wrap_angle(aim_initial + turn)
	# Touch jitter: ignore sub-pixel back-and-forth of a resting finger (app.mjs pointerMove).
	if AIM_LOG:
		print("CUELAB_AIM moved=%.2f turn=%.4f pos=%s" % [moved, turn, pos])
	var min_move := 1.4 if is_ios else 0.9
	if moved < min_move or (aim_dir != 0 and signf(turn) == -aim_dir and moved < 2.2):
		return
	if absf(turn) > 1e-6:
		aim_dir = int(signf(turn))
	angle = next
	aim_start = p
	aim_initial = angle
	aim_px = pos
	_schedule()

# ---------------------------------------------------------------- power
func _on_pull_started() -> void:
	# (demo: a walkthrough demo plays its own shots; a pull then would shoot on the demo layout)
	if playing or demo or _cpu_has_table() or modal != null or match_state.get("winner") != null:
		return
	charging = true
	charge_old = power
	power = 0
	pull_finish = null
	# app pullBase: the guide from before the pull stays until the pulled shot reaches the ball
	pull_base = prediction if prediction != null and not prediction.partial else last_full
	hud.set_power_text(0)
	_schedule()

func _on_pull_changed(f: float) -> void:
	if not charging:
		return
	power = pull_power(f)
	hud.set_power_text(power)
	_place_cue_stick()
	_schedule()   # the guide follows the pull (app pointermove -> schedule)

func _on_pull_cancelled() -> void:
	if not charging:
		return
	charging = false
	pull_base = null
	power = charge_old
	hud.set_power_text(0)
	hud.toast("Shot cancelled.")
	_schedule()

func _on_pull_released() -> void:
	if not charging:
		return
	charging = false
	pull_base = null
	if power >= 2:
		_released = true
		_execute_shot()
		_released = false
	else:
		power = charge_old
		hud.toast("Shot cancelled.")
		_schedule()
	hud.set_power_text(0)

# ---------------------------------------------------------------- shot
func _clear_bank() -> void:
	if not bank_on and bank_res == null and bank_busy == "":
		return
	bank_on = false
	bank_key = ""
	bank_busy = ""
	bank_res = null
	bank_job += 1
	if hud != null:
		hud.bank_button.set_pressed_no_signal(false)
		hud.set_power_window(null)
		hud.hide_tag()

func _execute_shot() -> void:
	if playing or match_state.get("winner") != null:
		return
	if mode == "online" and not remote_shot and (awaiting_state > 0 or match_state.get("turn") != "human"):
		return
	undo_state = {"cue": cue.duplicate(), "objects": objects.duplicate(true), "match": match_state.duplicate(true), "shots": shots}
	if not remote_shot and not _cpu_has_table():
		away_for = 0.0   # we are playing again: a later win claim is no longer a forfeit from the outage
	shots += 1
	before_objects = objects.duplicate(true)
	before_match = match_state.duplicate(true)
	start_cue = cue.duplicate()
	before_angle = angle
	clock_left = 0.0
	clock_turn = null
	hud.hide_foul()
	if not remote_shot and not _cpu_has_table():
		lessons.shot_start()   # before COACH's marks go: the lesson grades this shot against the plan
		ai.shot_taken()
		if not demo:
			_clear_bank()
	_tcp_shot_start(_cpu_has_table())
	var call := ""
	if game == "snooker":
		if match_state.get("freeBall") != null:
			call = "free:%d" % int(match_state.freeBall)
		elif match_state.get("nomination") != null:
			call = "nom:%d" % int(match_state.nomination)
	elif game == "nine" and match_state.get("pushOut", false):
		call = "push"
	var sim_from := Time.get_ticks_usec()
	if mode == "online":
		# exactly the numbers the other phone reads from the shot's JSON (_wire), so both simulate the same stroke
		angle = _wire(angle, 0.0001)
		power = _wire(power, 0.01)
		top = _wire(top, 0.0001)
		side = _wire(side, 0.0001)
		cue.x = _wire(float(cue.x), 0.01)
		cue.y = _wire(float(cue.y), 0.01)
		if not remote_shot and match_state.get("ballInHand", false) and _legal_remote_cue(cue) == null:
			_wire_legal_cue()
	# the stroke as the controls hold it (top/side): the guide's inputs are only what it is drawn from (second review)
	shot = Phys.simulate(_current(power, null, false).merged({"record": true, "top": top, "side": side}, true))
	_remote_end_map = {}
	if mode == "online" and remote_shot and on_pending is Dictionary and on_pending.get("end") is Array:
		for rb in on_pending.end:
			if rb is Dictionary and rb.has("id") and rb.get("active", true):
				_remote_end_map[int(rb.id)] = Vector2(float(rb.x), float(rb.y))
	_shot_log = {"sim_ms": (Time.get_ticks_usec() - sim_from) / 1000.0, "from": Time.get_ticks_usec(), "frames": []}
	shot.aim = angle
	if mode == "online" and not remote_shot:
		# sent at the strike, so the other phone plays it live
		var d := {"kind": "shot", "angle": _wire(angle, 0.0001), "power": _wire(power, 0.01), "top": _wire(top, 0.0001),
			"side": _wire(side, 0.0001), "cue": {"x": _wire(cue.x, 0.01), "y": _wire(cue.y, 0.01)}, "end": shot.end.map(_ball_state)}
		if call != "":
			d.call = call
		Net.send_move(d)
	pot_pocket.clear()
	for e in shot.events:
		if (e.type == "pot" or e.type == "scratch") and e.get("ball") != null:
			pot_pocket[int(e.ball)] = int(e.pocket)
	_pre_plan_after_strike()
	playing = true
	sound_index = 0
	if _released:
		var share := pull_share(power)
		strike_from = Phys.R + 0.8 + share * Phys.W * 0.25   # where _place_cue_stick drew it at release
		strike_dur = lerpf(0.17, 0.085, share)
		if hud != null:
			hud.trigger_strike(strike_dur, share)
	else:
		strike_from = -1.0
		strike_dur = STRIKE
	if hud != null:
		hud.set_power_enabled(false)
	shot_t = -strike_dur
	drag = null
	hud.toast("")
	guide_mesh.begin(Phys.W)
	guide_mesh.finish()
	_strike_cue_stick()

func _animate(dt: float) -> void:
	shot_t += dt   # the caller caps it (PLAY_STEP_MAX)
	_strike_cue_stick()
	var t := maxf(0.0, shot_t)
	var events: Array = shot.events
	while sound_index < events.size() and float(events[sound_index].t) <= t:
		var ev: Dictionary = events[sound_index]
		Sfx.shot_event(ev, game)
		if ev.get("type") == "pot" and not watching:
			App.buzz(15)
		sound_index += 1
	_draw_shot(t)
	if t >= shot.duration + POT_ANIM + .05:
		_finish_shot()

## The balls as the shot shows them at time t (also after the table is rebuilt mid-shot: a new cloth
## while the balls roll, offline the game pauses behind Settings, round 27).
func _draw_shot(t: float) -> void:
	var times: PackedFloat64Array = shot.frameTimes
	var ids: PackedInt32Array = shot.frameIds
	var data: PackedFloat64Array = shot.frameData
	var n := ids.size()
	var i := times.bsearch(t, true) - 1
	i = clampi(i, 0, times.size() - 1)
	var j := mini(i + 1, times.size() - 1)
	var mix := clampf((t - times[i]) / (times[j] - times[i]), 0, 1) if times[j] > times[i] else 0.0
	var blend_w := 0.0
	var last_row := (times.size() - 1) * n
	if remote_shot and not _remote_end_map.is_empty() and shot.duration > 0.05:
		blend_w = smoothstep(maxf(0.0, float(shot.duration) - 0.40), float(shot.duration), t)
	for k in n:
		var a := (i * n + k) * 8
		var b := (j * n + k) * 8
		var bx := lerpf(data[a], data[b], mix)
		var by := lerpf(data[a + 1], data[b + 1], mix)
		var is_act: bool = data[a + 2] != 0.0
		if blend_w > 0.0 and is_act and _remote_end_map.has(int(ids[k])):
			var li := (last_row + k) * 8
			if data[li + 2] != 0.0:
				var tgt: Vector2 = _remote_end_map[int(ids[k])]
				var dx := tgt.x - float(data[li])
				var dy := tgt.y - float(data[li + 1])
				if dx * dx + dy * dy < 18.0 * 18.0:
					bx += dx * blend_w
					by += dy * blend_w
		var st := {"id": ids[k], "x": bx, "y": by, "active": is_act}
		var qa := [data[a + 4], data[a + 5], data[a + 6], data[a + 7]]
		var qb := [data[b + 4], data[b + 5], data[b + 6], data[b + 7]]
		st.q = _blend_quat(qa, qb, mix)
		var pot_t: float = data[a + 3]
		if not st.active and pot_t >= 0:
			st.pot = _pot_drop(st, t - pot_t)
		table.set_ball(st)

## One line per shot in the log: how long the shot took to work out, playback on the clock against the
## simulated time it shows, the slowest frames, and the time frames over 1/30 s did not move the balls.
func _log_shot() -> void:
	if _shot_log.is_empty():
		return
	var f: Array = _shot_log.frames
	var sorted := f.duplicate()
	sorted.sort()
	var lost := 0.0
	var slow := 0
	for x in f:
		lost += maxf(0.0, x - 1.0 / 30.0)
		if x > 1.0 / 30.0: slow += 1
	print("CUELAB_SHOT game=%s balls=%d sim_ms=%.1f wall_ms=%d shown_ms=%d frames=%d max_ms=%.1f p95_ms=%.1f slow=%d lost_ms=%d" % [game,
		objects.size() + 1, _shot_log.sim_ms, (Time.get_ticks_usec() - int(_shot_log.from)) / 1000, int((shot.duration + POT_ANIM + .05 + strike_dur) * 1000),
		f.size(), (sorted[-1] if f.size() else 0.0) * 1000, (sorted[int(f.size() * .95)] if f.size() else 0.0) * 1000, slow, int(lost * 1000)])
	_shot_log = {}

## app.mjs ballDraw: the ball runs into the cup, knocks against the far leather and rattles to a stop,
## then drops out of sight (shrinks to 70 %, fades and darkens). null once the 0.6 s are over.
func _pot_drop(b: Dictionary, age: float):
	if age < 0 or age >= POT_ANIM or not pot_pocket.has(int(b.id)):
		return null
	var pocket: int = pot_pocket[int(b.id)]
	var c: Array = Guide._hole_centre_of(pocket)
	var hr: float = Phys.side_hole().draw if absf(Guide._pocket(pocket)[0] - Phys.W / 2) < 0.01 else Phys.corner_hole().draw
	var R: float = Phys.R
	var dx: float = b.x - c[0]
	var dy: float = b.y - c[1]
	var d := sqrt(dx * dx + dy * dy)
	if d == 0:
		d = 1.0
	var ux := dx / d
	var uy := dy / d
	var room := maxf(.3, hr - R * .95)
	var entry := clampf(age / .07, 0, 1)
	var reach := d + (room - d) * entry
	var swing := exp(-4.5 * age) * cos(13 * age)
	var wob := exp(-5 * age) * sin(17 * age) * .35 * room
	var sink := clampf((age - .38) / (POT_ANIM - .38), 0, 1)
	return {"x": c[0] + ux * reach * swing - uy * wob, "y": c[1] + uy * reach * swing + ux * wob, "scale": 1 - .3 * sink, "sink": sink}

static func _blend_quat(a: Array, b: Array, t: float) -> Array:
	var d: float = a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3]
	var sg := -1.0 if d < 0 else 1.0
	var q := []
	var n := 0.0
	for k in 4:
		var v: float = a[k] + (sg * b[k] - a[k]) * t
		q.append(v)
		n += v * v
	n = sqrt(n) if n > 0 else 1.0
	return q.map(func(v): return v / n)

## The table after a shot (cue + objects from the shot's end, then scratch spot, head spot, re-spots), shared by
## _finish_shot and the computer's early plan so both see exactly the same layout.
func _settle_into(end: Array) -> void:
	cue = end[0].duplicate()
	cue.id = 0
	objects = []
	for k in range(1, end.size()):
		objects.append(end[k].duplicate())
	if cue.get("active", true) == false:
		cue = {"x": 55.0, "y": Phys.H / 2, "id": 0, "active": true}
		var y := 12.0
		while y < Phys.H - 8:
			if _active().all(func(b): return Vector2(b.x - 55, b.y - y).length() > 2 * Phys.R + 1):
				cue.y = y
				break
			y += 8

## After the rules: head spot for ball in hand behind the line, snooker D, re-spotted colours / 9 / 8.
func _respot_into(m: Dictionary) -> void:
	if m.get("placement") == "head" and m.get("ballInHand", false) and cue.x > Phys.W / 4:
		cue = _head_spot()
	if game == "snooker" and m.get("ballInHand", false):
		cue = _safe_d()
	# the white counts as a ball in the way (review 25 Dec §2: a push-out's 9 came back 4.8 cm from the white)
	Rules.respot_after(m.merged({"game": game}, true), objects, cue)
	if mode == "online":
		_quantize_online_table()

## Friends Hangout (round 44, owner 2026-12-20: "a sudden reset in the balls right after my friend's shot"). Both
## phones play every shot from the same table, so they must hold the very same numbers. snappedf(x, 0.01) is not
## always the number the other phone reads back from the JSON text (198.39000000000001 on one phone, 198.39 on the
## other: 1 rounded position in 7, 1 aim in 3), and near touching balls that last bit changes the shot.
static func _wire(v: float, step: float) -> float:
	return float(JSON.parse_string(JSON.stringify([snappedf(v, step)]))[0])

## rack: the new rack, which each phone builds itself and never sends before the break. It keeps the plain rounding
## that 1.1.1 / 1.1.2 phones use for it, or a match against one of them breaks from racks 1 bit apart (first review R1).
func _quantize_online_table(rack := false) -> void:
	var q := func(v): return snappedf(float(v), 0.01) if rack else _wire(float(v), 0.01)
	cue.x = q.call(cue.x)
	cue.y = q.call(cue.y)
	for b in objects:
		if b.get("active", true) != false:
			b.x = q.call(b.x)
			b.y = q.call(b.y)

## Ball in hand: a white dragged to the very edge of the D or the head line can round 0.005 outside it, and the other
## phone then refuses it and plays from its own white. Moved back in by 0.01 steps (at most 0.1) to the nearest spot
## the other phone accepts (_legal_remote_cue, same table).
func _wire_legal_cue() -> void:
	var x0 := float(cue.x)
	var y0 := float(cue.y)
	for r in 11:
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var c := {"x": _wire(x0 + dx * 0.01, 0.01), "y": _wire(y0 + dy * 0.01, 0.01)}
				var p = _legal_remote_cue(c)
				# and clear of every ball as the drag keeps it (the other phone allows 0.01 of overlap: first review R5)
				if p != null and p.x == c.x and p.y == c.y and _active().all(func(b): return Vector2(b.x - c.x, b.y - c.y).length() > 2 * Phys.R):
					cue.x = c.x
					cue.y = c.y
					return

func _finish_shot() -> void:
	playing = false
	var _cpu_did_scratch := bool(cpu_shot != null and cpu_shot.get("cpuScratch", false))
	cpu_shot = null
	_log_shot()
	var end: Array = shot.end
	_settle_into(end)
	power = 0
	top = 0
	side = 0
	hud.reset_spin()
	var result: Dictionary = shot.duplicate()
	result.startCue = start_cue
	var m: Dictionary = Rules.resolve_shot(before_match, before_objects, result)
	if free_table:
		# Clear table: your own layout, so no rules — every ball is fair, nothing is a foul, the 8 ends nothing.
		m = before_match.duplicate(true)
		m.breaking = false
		m.ballInHand = false
		m.foul = null
		m.winner = null
		var potted: Array = shot.events.filter(func(e): return e.type == "pot" and e.get("ball") != null and int(e.ball) > 0).map(func(e): return int(e.ball))
		var left := objects.filter(func(b): return b.get("active", true) != false).size()
		if left == 0 and not objects.is_empty() and not demo:   # a walkthrough demo clearing its balls wins nothing
			m.winner = "human"
			m.message = "Table cleared"
		elif not potted.is_empty():
			m.message = "Potted " + ", ".join(potted.map(func(i): return str(i))) + " · your shot"
		elif cue_scratched(shot):
			m.message = "White went in · your shot"
		else:
			m.message = "Your shot"
	# Practice: the table is yours every shot (fouls are still called) — app soloReferee.
	if mode == "practice" and not free_table:
		_solo_referee(m)
	elif mode == "practice":
		m.turn = "human"
	elif before_match.get("turn") == "cpu" and m.get("turn") == "human" and m.get("winner") == null:
		m.cpuLost = int(m.get("cpuLost", 0)) + 1
	if _cpu_did_scratch:
		m.cpuScratched = true
	if mode == "cpu" and not watching and not demo and m.get("winner") == null:
		_cpu_react_shots_since += 1
		if before_match.get("turn") == "human":
			if m.get("foul"):
				_maybe_cpu_react([1, 4, 6], 0.22)
			elif shot.events.any(func(e): return e.type == "pot" and int(e.get("ball", 0)) > 0):
				var potted_ids := {}
				for ev in shot.events:
					if ev.type == "pot" and int(ev.get("ball", 0)) > 0:
						potted_ids[int(ev.ball)] = true
				var human_pots: int = potted_ids.size()
				var potted_bank: bool = shot.events.any(func(e): return e.type == "rail" and potted_ids.has(int(e.get("ball", -1))))
				if _cpu_react_shots_since >= 2 and (human_pots >= 2 or potted_bank or (game == "snooker" and int(m.get("scores", {}).get("human", 0)) - int(before_match.get("scores", {}).get("human", 0)) >= 5)):
					_maybe_cpu_react([0, 6, 7], 0.38)
		elif before_match.get("turn") == "cpu" and not m.get("turn") == "cpu":
			_maybe_cpu_react([2, 6], 0.22)
		if not _cpu_black_reacted and m.get("turn") == "human":
			var lt: Array = Rules.legal_targets(m, objects)
			var on_decider: bool = (game in ["eight", "uk"] and lt == [8]) or (game == "nine" and lt == [9]) or (game == "snooker" and lt == [21])
			if on_decider:
				_cpu_black_reacted = true
				_maybe_cpu_react([2, 6, 8, 11], 0.60, Vector2(1.0, 2.5))
	_respot_into(m)
	if mode == "online":
		if remote_shot:
			_snap_to_theirs()
			# A win on our own replay of their shot ends the frame at once (user 2026-12-12 "a win is a win immediately").
			# It used to wait 5 s for their phone to confirm; when the winner left the app straight after potting, the
			# confirmation came late, the wait ran out, their turn clock took the table and the frame never ended.
			local_verdict = {"turn": m.get("turn"), "winner": m.get("winner"), "foul": m.get("foul")}
	match_state = m
	var theirs := remote_shot
	remote_shot = false
	if mode == "online":
		if theirs:
			if m.get("winner") == null:
				awaiting_state = _now() + 5.0
		else:
			_send_state()
	_tcp_shot_done(shot.events)
	ai.shot_finished(result, m)
	_after_rules()
	lessons.shot_done(shot.end)

## app.mjs SHORT / shortText: the compact wording for the status pill and the foul notice.
const SHORT := [["Time expired\\. ", "Time up · ", true], ["Wrong ball hit first", "Wrong ball first", true], ["No object ball hit", "Missed", true],
	["Lowest ball must be hit first", "Wrong ball first", true], ["No rail reached after contact|No rail after contact", "No rail", true],
	["Illegal break: four object balls must reach cushions|Break must reach four rails or pot", "Illegal break", true],
	["Cue ball beyond the break line", "Past the break line", true], ["'s turn — ball in hand", " · ball in hand", true],
	["Your turn — ball in hand", "Your shot · ball in hand", true], [" — ball in hand", " · ball in hand", true],
	[" · ball in hand · ball in hand", " · ball in hand", true], ["\\. (?=\\S)", " · ", true], ["\\.$", "", false],
	["'s turn · ball in hand", " · ball in hand", true], ["Time up · (Missed|No ball on hit)", "Time up", true],
	["Your turn · ball in hand", "Your shot · ball in hand", true],
	[" · (?!Your shot)([^·]+) · ball in hand behind the line", " · $1 · ball in hand", true],
	["(\\d+) points to (.+?) · \\2's turn", "$1 points to $2 · their turn", true],
	["Snookered behind nominated free ball", "Snookered by the free ball", true], ["Cue ball outside the D", "White outside the D", true]]
static var _short_re: Array = []

static func short_text(t: String) -> String:
	if _short_re.is_empty():
		for r in SHORT:
			var re := RegEx.new()
			re.compile(r[0])
			_short_re.append([re, r[1], r[2]])
	for r in _short_re:
		t = r[0].sub(t, r[1], r[2])
	return t

## After the rules have ruled on a shot (or a timeout): redraw, foul notice, result, the rule choice, then
## the computer's turn (app finish of animate + handleRuleChoice + queueComputer).
func _after_rules() -> void:
	var m := match_state
	_place_balls()
	_sync_hud()
	cue_stick.visible = true
	_schedule()
	if m.get("foul") and m.get("winner") == null and _duel():
		var key := str(m.get("message", "")) + "|" + str(shots)
		if key != _foul_key:
			_foul_key = key
			var t: String = short_text(_watch_text(str(m.get("message", ""))).trim_prefix("Foul: ").trim_prefix("foul: "))
			hud.show_foul(t)
			hud.toast(t)   # the message box itself carries the foul line while its ring blinks
			Sfx.foul_cue()
			if not watching:
				App.buzz(28)
	if m.get("winner") != null and before_match.get("winner") == null:
		_show_result.call_deferred()
		return
	if m.get("winner") != null:
		return
	if not _duel():
		m.pushChoice = false
		m.foulChoice = false
		return
	if m.get("pushChoice", false) or m.get("foulChoice", false):
		if (mode == "cpu" and m.get("turn") == "cpu") or watching:
			# the computer simply plays on
			m.pushChoice = false
			m.foulChoice = false
		elif m.get("turn") == "human":
			_open_rule_choice()
			return
	if _cpu_due(m):
		_cpu_turn()

var _result_popup = null
var _rating_layer = null

## "Rate Cue Lab" over the result card of a won match, while the win is fresh (user 2026-12-17: not later on the menu).
## Quick Play and online frames (record_result counted the match just before); practice, Watch and tournament rounds
## never ask. Rules in core/rating.gd; closing it leaves the result card as it was.
## Play again / Home set _result_left at the tap: the result card can stay up behind a between-games ad or an
## online "Waiting for X…", and the card must not open there. Timer signals, not await: a scene freed in the
## wait drops the connection instead of resuming on a freed instance.
const RATING_DELAY := 1.6   # the fanfare and confetti first
var _result_left := true
func _rating_after_win() -> void:
	_result_left = false
	if watching or tour != null or not (mode in ["cpu", "online"]) or not RATE.decide(RATE.load_state(), true, App.games, preload("res://core/updates.gd").platform(), int(Time.get_unix_time_from_system()), RATE.shown_this_launch):
		return
	get_tree().create_timer(RATING_DELAY).timeout.connect(_rating_try)

func _rating_try() -> void:
	if _result_left or _result_popup == null or not is_instance_valid(_result_popup) or _rating_layer != null:
		return   # the result card was already left (Play again, Home)
	if is_instance_valid(Net._challenge):   # never over a friend's challenge card
		get_tree().create_timer(0.5).timeout.connect(_rating_try)
		return
	_rating_layer = CanvasLayer.new()
	_rating_layer.layer = 12   # above the result card (10)
	add_child(_rating_layer)
	RATE.show(_rating_layer, preload("res://core/updates.gd").platform(), _close_rating)

func _close_rating() -> void:
	if _rating_layer != null and is_instance_valid(_rating_layer):
		_rating_layer.queue_free()
	_rating_layer = null

## Phone Back in a game: back to the home menu.
func back() -> void:
	if _rating_layer != null:
		_close_rating()   # saved as a Not now when it showed (core/rating.gd)
	elif faceoff_view != null and faceoff_view.has_method("finish"):
		faceoff_view.finish()
	elif modal != null:
		_close_modal()
	elif ai != null and ai.assistance != null and ai.assistance.panel != null and ai.assistance.panel.visible:
		ai.assistance.close_help()
	elif hud.spin_panel.visible or hud.tcp_panel.visible or hud.emote_panel.visible:
		hud.spin_panel.visible = false
		hud.emote_panel.visible = false
		if hud.tcp_panel.visible:
			_set_measure(false)
	else:
		_leave()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		bg_paused = true
		drag = null
		aim_px = null
		if charging:
			charging = false
			power = charge_old
		hud.cancel_pull()
	elif what == NOTIFICATION_APPLICATION_RESUMED or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		var was_bg := bg_paused
		bg_paused = false
		_back_from_bg = _back_from_bg or was_bg   # resumed and focus-in both arrive on Android: keep it for the next frame
		if was_bg and mode == "online" and match_state.get("winner") == null and not Net.room.is_empty():
			# Returning from a full-screen rewarded ad or app switch: ask the peer for authoritative state
			# so a win decided while we were away ends the match immediately instead of leaving the clock running.
			_mark_resync()
			if Net.connected():
				Net.send_move({"kind": "choice", "call": "sync"})

## End of a match (or a cleared practice rack): result card with Play again / Menu.
## app showResult: the #matchResult card (ribbon, trophy, avatar, confetti) instead of a plain pop-up.
func _show_result() -> void:
	_metrics_end()
	if mode == "online":
		if match_state.get("winner") == "aborted":
			_show_online_aborted(str(match_state.get("message", "Match ended")))
			return
		_show_online_result()
		return
	if watching:
		_show_watch_result()
		return
	var won: bool = match_state.get("winner") == "human"
	if tour != null:
		_show_tournament_result(won)
		return
	var solo := mode != "cpu"
	if not solo:
		App.record_result(won, activity_id, difficulty != "easy")
	var them: String = str(opponent.get("name", "Computer"))
	var title := ("You cleared the table!" if solo else "You win the frame!") if won else ("Frame over" if solo else them + " wins the frame")
	var detail: String = (Rules.GAME_NAMES[game] + " practice") if solo else ("Game Level: " + str(Rules.DIFFICULTY_NAMES.get(_rules_level(), difficulty)))
	if game == "snooker" and match_state.get("scores") is Dictionary:
		var sc: Dictionary = match_state.scores
		detail += " · %d – %d" % [int(sc.get("human", 0)), int(sc.get("cpu", 0))]
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	var avatar: String = App.profile_avatar if (won or solo) else str(opponent.get("avatar", "p0"))
	var char_id: String = App.character if (won or solo) else str(opponent.get("character", ""))
	var reward_txt := ""
	if not solo:
		var streak_days := Progress.current_daily(App.progress)
		var parts: Array = []
		if streak_days > 0:
			parts.append("🔥 %d-day streak" % streak_days)
		if won and difficulty != "easy":
			if Progress.carbon_pending(App.progress) > 0:
				parts.append("Carbon cue reward ready!" if Progress.carbon_claimable(App.progress) > 0 else "Carbon reward waits (Carbon is full)")
			else:
				var ws := int(App.progress.get("eligibleWins", 0)) % 5
				if ws > 0:
					parts.append("%d/5 wins toward Carbon cue" % ws)
		reward_txt = " · ".join(parts)
	_result_popup = RESULT.open(layer, {won = won, title = title, detail = detail, avatar = avatar, char_id = char_id, reward = reward_txt})
	if not solo:
		Shop.finish_match()   # app eco.finishMatch: counts towards ad pacing (no ad until 3 games, then 1 per 2)
		Shop.end_session()    # a one-session cue pass ends with the match
	# a due between-games ad shows only when the player leaves the result card, never over a game (app pendingAd)
	var kind := "" if solo else "match"
	var acted := [false]
	_result_popup.home.connect(func():
		if acted[0]:
			return
		acted[0] = true
		_result_left = true
		Shop.between_games(kind, App.to_menu) if kind != "" else App.to_menu())
	_result_popup.again.connect(func():
		if acted[0]:
			return
		acted[0] = true
		_result_left = true
		var go := func():
			if is_instance_valid(layer):
				layer.queue_free()
			_result_popup = null
			new_game(game, mode, difficulty)
		if kind != "":
			Shop.between_games(kind, go)
		else:
			go.call())
	if won:
		Sfx.win_fanfare()
		App.buzz(35)
		_rating_after_win()

## A tournament round finished (app finishMatch with a tournament): the bracket moves on; the champion
## sees the trophy ceremony first. Next round goes back to the bracket on Home; out/champion: View tournament.
func _show_tournament_result(won: bool) -> void:
	var p: Dictionary = App.progress
	var t_before = p.get("tournament")
	Progress.finish_round(p, won, true)
	App.save_progress()
	var t = p.get("tournament")
	var status: String = str(t.status) if t is Dictionary else "lost"
	if status == "won" or status == "lost" or not (t is Dictionary):
		var tb: Dictionary = t if t is Dictionary else (t_before if t_before is Dictionary else {})
		Metrics.tournament_end(str(tb.get("id", activity_id)), Metrics.board_of(str(tb.get("game", game))), Metrics.level_of(tb.get("level", difficulty)),
			"champion" if status == "won" else "eliminated", int(tb.get("round", 0)))
	var champion := status == "won"
	var lvl: String = str(Rules.DIFFICULTY_NAMES.get(_rules_level(), difficulty))
	var info := {won = won, avatar = App.profile_avatar if won else str(opponent.get("avatar", "p0")),
		char_id = App.character if won else str(opponent.get("character", "")),
		detail = "Tournament level: " + lvl,
		ribbon = "TOURNAMENT CHAMPION" if champion else "ROUND WON", loss_ribbon = "ELIMINATED",
		title = "You won the tournament!" if champion else ("You advance to the " + Progress.ROUNDS[int(t.round)] if won and t is Dictionary else "Sorry, you are out of the tournament"),
		line = ("Congratulations! Trophy earned · Carbon cue reward: 24 hours." if difficulty != "easy" else "Congratulations! Your tournament trophy is earned.") if champion else ("One step closer to the cup." if won else "View the bracket to see who won the cup."),
		again_text = "Next round" if status == "ready" else "View tournament", no_home = status == "ready"}
	var show := func():
		var layer := CanvasLayer.new()
		layer.layer = 10
		add_child(layer)
		_result_popup = RESULT.open(layer, info)
		Shop.finish_match()
		Shop.end_session()
		var t_acted := [false]
		var to_bracket := func():
			if t_acted[0]:
				return
			t_acted[0] = true
			App.open_on_menu = "tournament"
			Shop.between_games("match", App.to_menu)
		_result_popup.again.connect(to_bracket)
		_result_popup.home.connect(func():
			if t_acted[0]:
				return
			t_acted[0] = true
			Shop.between_games("match", App.to_menu))
		if won:
			Sfx.turn_cue()
	if champion:
		_ceremony(show)
	else:
		show.call()

## app showWatchResult: "FRAME OVER", the winner's name and photo, no streak or trophy; counts for Watch ad pacing.
func _show_watch_result() -> void:
	var a_won: bool = match_state.get("winner") == "human"
	var w: Dictionary = player_a if a_won else opponent
	var detail: String = Rules.GAME_NAMES[game] + " · Watch"
	if game == "snooker" and match_state.get("scores") is Dictionary:
		detail += " · %d – %d" % [int(match_state.scores.get("human", 0)), int(match_state.scores.get("cpu", 0))]
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	_result_popup = RESULT.open(layer, {won = false, title = str(w.get("name", "Computer")) + " wins the frame", detail = detail, avatar = str(w.get("avatar", "p0")),
		char_id = str(w.get("character", "")),
		again_text = "Watch again"})   # the viewer did not play (phone 2026-12-19, F10)
	Shop.finish_watch()
	Shop.end_session()
	var w_acted := [false]
	_result_popup.home.connect(func():
		if w_acted[0]:
			return
		w_acted[0] = true
		Shop.between_games("watch", App.to_menu))
	_result_popup.again.connect(func():
		if w_acted[0]:
			return
		w_acted[0] = true
		Shop.between_games("watch", func():
			if is_instance_valid(layer):
				layer.queue_free()
			_result_popup = null
			new_game(game, mode, difficulty)))

func _head_spot() -> Dictionary:
	var R: float = Phys.R
	var lim: float = Phys.W / 4 - R - .5
	var best = null
	var bd := INF
	var y := R + 2
	while y < Phys.H - R - 2:
		var x := R + 2
		while x <= lim:
			if _active().all(func(b): return Vector2(b.x - x, b.y - y).length() > 2 * R + 1):
				var d := Vector2(x - Phys.W * .18, y - Phys.H / 2).length()
				if d < bd:
					bd = d
					best = {"x": x, "y": y}
			x += 2
		y += 2
	var p: Dictionary = best if best != null else {"x": lim, "y": Phys.H / 2}
	return {"x": p.x, "y": p.y, "id": 0, "active": true}

func _safe_d() -> Dictionary:
	var x := 55.0
	while x <= 73:
		var y: float = Phys.H / 2 - 20
		while y <= Phys.H / 2 + 20:
			if Rules.in_d({"x": x, "y": y}) and _active().all(func(b): return Vector2(b.x - x, b.y - y).length() > 2 * Phys.R + .05):
				return {"x": x, "y": y, "id": 0, "active": true}
			y += 3
		x += 3
	return {"x": 55.0, "y": Phys.H / 2, "id": 0, "active": true}

func _undo() -> void:
	if undo_state == null or playing or demo:   # (a walkthrough demo puts the table back itself)
		return
	cue = undo_state.cue
	objects = undo_state.objects
	match_state = undo_state.match
	shots = undo_state.shots
	undo_state = null
	power = 0
	_place_balls()
	_sync_hud()
	hud.toast("Setup restored. Adjust your shot and try again.")
	_schedule()

## Round 41 (owner 2026-12-19, Friends Hangout 8-ball: no balls on either phone from the start of the first frame
## until the friend's break, nothing touched; cause not found, the phone's log had rolled over). Twice a second with
## the balls still, every ball on the table must have a mesh showing: if not, it is written to the log with the
## game's state and the balls are put back. Not while a shot plays (_animate draws them) or the table is paused.
## A mesh counts as shown only when it is in the table, visible with its parents, where the ball's record says
## (dragging, the computer's glide and the friend's aim move both together) and drawn at a sane size (first review
## R41: a visible but misplaced or squashed ball would otherwise pass). Online, the first check of a game also writes
## an "ok" line, so a log can tell a fault in the game's state from one in the drawing.
var balls_restored := 0
var _ball_check_at := 0.0
var _balls_last_bad := ""
var _balls_logged_at := -100.0
var _balls_first_ok := false

func _ball_fault(b: Dictionary) -> String:
	var mi = table.balls.get(int(b.id))
	if mi == null or not is_instance_valid(mi) or mi.is_queued_for_deletion():
		return "gone"
	if mi.get_parent() != table:
		return "off table"
	if not mi.is_visible_in_tree():
		return "hidden"
	var p: Vector3 = mi.position
	if not p.is_finite() or Vector2(p.x - float(b.x), p.z - float(b.y)).length() > 0.5:
		return "at %s" % str(p)
	var det: float = mi.basis.determinant()
	if not is_finite(det) or absf(det) < 0.01:
		return "size %.3f" % det
	return ""

func _check_balls_shown() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now < _ball_check_at or table == null or match_state.get("winner") != null:
		return   # a frame won mid-shot (a friend left) stops with the balls mid-roll behind the result: left as it is (second review R41)
	_ball_check_at = now + 0.5
	var bad := []
	var n := 0
	for b in [cue] + objects:
		if not (b is Dictionary) or b.is_empty() or b.get("active", true) == false or b.get("id") == null:
			continue
		n += 1
		var f := _ball_fault(b)
		if f != "":
			bad.append("%d %s" % [int(b.id), f])
	if bad.is_empty():
		_balls_last_bad = ""
		if mode == "online" and not _balls_first_ok:
			_balls_first_ok = true
			App.log_line("CUELAB_BALLS ok %d of %d shown: game=%s frame=%d turn=%s breaking=%s camera=%s" % [n, 1 + objects.size(), game,
				int(online.get("frame", 0)), match_state.get("turn"), match_state.get("breaking"), str(cam.global_position) if cam != null else "-"])
		return
	balls_restored += 1
	var key := str(bad)
	if key != _balls_last_bad or now - _balls_logged_at > 10.0:   # the same fault again: once every 10 s, not twice a second
		_balls_last_bad = key
		_balls_logged_at = now
		App.log_line("CUELAB_BALLS not shown %s (%d on the table): mode=%s game=%s turn=%s breaking=%s shots=%d remote_shot=%s queue=%d modal=%s tour=%s" % [
			key, n, mode, game, match_state.get("turn"), match_state.get("breaking"), shots, remote_shot,
			on_queue.size(), modal != null, tour_view != null and tour_view.active()])
	# a freed mesh still listed stops set_ball (a typed read of a freed instance aborts): take it out so a new one is made
	for id in table.balls.keys():
		var sh = table.shadows.get(id)
		var sh_bad: bool = sh == null or not is_instance_valid(sh) or sh.is_queued_for_deletion()
		if sh_bad or not is_instance_valid(table.balls[id]) or table.balls[id].is_queued_for_deletion():
			if is_instance_valid(table.balls[id]):
				table.balls[id].queue_free()
			if not sh_bad:
				sh.queue_free()
			table.balls.erase(id)
			table.shadows.erase(id)
	_place_balls()

func _place_balls() -> void:
	for id in table.balls.keys():
		table.balls[id].visible = false
		table.shadows[id].visible = false
	if playing and shot != null:
		_draw_shot(maxf(0.0, shot_t))   # mid-shot: where the balls are now, not where they started
		return
	table.set_ball(cue)
	for b in objects:
		table.set_ball(b)

func _tray_add(id: int) -> void:
	if playing:   # the shot's end state would drop it (and it would not show while the balls roll)
		return
	for b in _active():
		if int(b.id) == id:
			hud.toast("That ball is already on the table.")
			return
	# new balls appear at the rack (foot spot), or the nearest free place around it
	var R: float = Phys.R
	var foot := Vector2(Phys.W * 0.73, Phys.H / 2)
	var spot = null
	var ring := 0
	while spot == null and ring < 40:
		var r := ring * (2 * R + 1.5)
		var n := maxi(1, ring * 6)
		for k in n:
			var c := foot + Vector2.from_angle(TAU * k / n + PI) * r
			if c.x < R + .5 or c.x > Phys.W - R - .5 or c.y < R + .5 or c.y > Phys.H - R - .5:
				continue
			var ok := true
			for b in [cue] + _active():
				if Vector2(b.x - c.x, b.y - c.y).length() <= 2 * R + 1:
					ok = false
					break
			if ok:
				spot = c
				break
		ring += 1
	if spot == null:
		return
	objects = objects.filter(func(b): return int(b.id) != id)
	var turn := randf() * PI
	objects.append({"id": id, "x": spot.x, "y": spot.y, "active": true, "q": [0.0, cos(turn), sin(turn), 0.0]})
	selected_ball = id
	_place_balls()
	hud.show_tray(_active().map(func(b): return int(b.id)))
	hud.tray_remove_button.disabled = false
	last_full = null
	_sync_hud()
	_schedule()

func _tray_remove() -> void:
	if selected_ball < 0 or playing:
		return
	objects = objects.filter(func(b): return int(b.id) != selected_ball)
	selected_ball = -1
	_place_balls()
	hud.show_tray(_active().map(func(b): return int(b.id)))
	last_full = null
	_sync_hud()
	_schedule()

func _sync_hud() -> void:
	var names := {"eight": "8-BALL", "uk": "RED & YELLOW", "nine": "9-BALL", "snooker": "SNOOKER"}
	var vs_cpu := _duel()
	hud.status_game.text = "CLEAR TABLE" if editing else ((names.get(game, game) + " LESSON") if lessons != null and lessons.active() else names.get(game, game) + ("" if vs_cpu else " PRACTICE"))
	hud.subtitle.text = ("TOURNAMENT · " + Progress.ROUNDS[int(tour.round)].to_upper()) if tour != null else ("FRIENDS · ONLINE" if mode == "online" else (("WATCH · " if watching else "QUICK PLAY · ") + App.LEVEL_NAMES.get(difficulty, difficulty).to_upper())) if vs_cpu else "PRACTICE"
	hud.undo_button.visible = not vs_cpu
	hud.set_coach_mode(ai.allowed(), mode == "online" and coach_net != "on")
	if ai != null and ai.assistance != null:
		ai.assistance.sync_visibility()
	if mode == "online" and coach_net != "on":
		ai.badge()
	hud.practice_button.visible = not vs_cpu
	var msg: String = match_state.get("message", "")
	if _cpu_due(match_state) and not playing:
		msg = _thinking_text()
	elif match_state.get("breaking", false) and match_state.get("turn") == "human":
		msg = "Your break"
	hud.set_message(short_text(_watch_text(msg if msg != "" else "Your shot")))
	if game == "snooker" and vs_cpu:
		var sc: Dictionary = match_state.get("scores", {})
		hud.potted.text = "YOU %d · CPU %d" % [sc.get("human", 0), sc.get("cpu", 0)]
	else:
		var total := objects.size()
		var down := objects.filter(func(b): return b.get("active", true) == false).size()
		hud.potted.text = "%d / %d  POTTED" % [down, total]
	hud.shots_label.text = "%d  SHOTS" % shots
	# rule buttons (app syncMatch): nominate in snooker on a colour / free ball, push out in 9-ball
	var me := _human_to_play() and match_state.get("winner") == null
	# no Nominate button (user 2026-12-11): the first colour hit counts as the one nominated (rules.gd)
	hud.nominate_button.visible = false
	if hud.nominate_button.visible:
		var nom = match_state.get("freeBall") if match_state.get("freeBallAvailable", false) else match_state.get("nomination")
		hud.nominate_button.text = ("Nominated: " + Rules.COLOUR_NAMES.get(int(nom), "Red ball")) if nom != null else "Nominate ball"
	hud.push_button.visible = _duel() and game == "nine" and me and match_state.get("pushOutAvailable", false)
	hud.push_button.set_pressed_no_signal(match_state.get("pushOut", false))
	var can_pull: bool = not playing and not demo and not _cpu_has_table() and modal == null and match_state.get("winner") == null
	hud.set_power_enabled(can_pull)
	if vs_cpu:
		for who in ["human", "cpu"]:
			var chip = hud.human_chip if who == "human" else hud.cpu_chip
			var side: Dictionary = (player_a if watching else {"name": App.profile_name, "avatar": App.profile_avatar, "character": App.character}) if who == "human" else opponent
			chip.who = str(side.name)
			chip.avatar = str(side.avatar)
			var cid := str(side.get("character", ""))
			if cid == "" and who == "cpu":
				cid = peer_char if (mode == "online" and peer_char in FO.CHARS) else FO.opponent_char(str(side.get("name", "")), App.character)
			chip.char_id = cid
			chip.game = game
			chip.active = match_state.get("turn") == who and match_state.get("winner") == null
			chip.first_on = false
			chip.balls = []
			chip.text = ""
			if game == "snooker":
				chip.text = "%d points" % int(match_state.get("scores", {}).get(who, 0))
			elif game == "nine":
				var left := _active().map(func(b): return int(b.id))
				left.sort()
				chip.balls = left
				chip.first_on = true
			elif match_state.get("groups") == null:
				chip.text = "Open table"
			else:
				chip.balls = Rules.legal_targets(match_state, objects, who)
				if chip.balls.is_empty():
					chip.text = "On the 8"
			chip.queue_redraw()
		_sync_clock()
	_sync_pot_racks()

# ---------------------------------------------------------------- cue stick
func _build_cue_stick() -> void:
	for c in cue_stick.get_children():
		c.queue_free()
	var skin: Dictionary = CUE_SKINS.get(cue_skin, CUE_SKINS.oak)
	if hud != null:
		hud.set_cue_skin(cue_skin)
	# Segments from the tip backwards: tip, ferrule, shaft, joint ring, butt (cm, radius at the tip end -> back end).
	var parts := [[0.5, .58, .58, skin.tip], [2.2, .6, .62, "#e4e2d8"], [86.0, .62, 1.05, skin.shaft], [1.2, 1.07, 1.1, skin.ring], [55.0, 1.1, 1.5, skin.butt]]
	var x := 0.0
	for p in parts:
		var m := CylinderMesh.new()
		m.height = p[0]
		m.bottom_radius = p[1]   # bottom (-Y) ends up at the tip side after the rotation below
		m.top_radius = p[2]
		m.radial_segments = 20
		m.rings = 1
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(p[3])
		mat.roughness = 0.35
		mat.clearcoat_enabled = true
		var mi := MeshInstance3D.new()
		mi.mesh = m
		mi.material_override = mat
		mi.rotation_degrees = Vector3(0, 0, 90)   # +Y -> -X: the segment lies back along -X
		mi.position = Vector3(-(x + p[0] / 2), 0, 0)
		cue_stick.add_child(mi)
		x += p[0]

func _place_cue_stick() -> void:
	if playing or cue.is_empty():
		return
	cue_stick.visible = true
	var pull := pull_share(power) * Phys.W * 0.25 if charging else 0.0
	_set_cue_stick(Phys.R + 0.8 + pull)

## app.mjs draw(): for 120 ms after release the cue slides from 24 + 3 px behind the ball to 3 px, then it is gone.
func _strike_cue_stick() -> void:
	const FOLLOW := 0.08
	cue_stick.visible = shot_t < FOLLOW and not cue.is_empty()
	if cue_stick.visible:
		var px := Phys.W / 965.2
		if shot_t < 0.0:
			var p := clampf(1.0 + shot_t / strike_dur, 0.0, 1.0)
			if strike_from > 0.0:
				# released string: slow for a moment, then fast into the ball
				_set_cue_stick(lerpf(strike_from, Phys.R + 3.0 * px, pow(p, 2.4)))
			else:
				var ease_in := p * p
				_set_cue_stick(Phys.R + (3.0 + (1.0 - ease_in) * 24.0) * px)
		else:
			var f := clampf(shot_t / FOLLOW, 0.0, 1.0)
			var ease_out := 1.0 - (1.0 - f) * (1.0 - f)
			_set_cue_stick(Phys.R + (3.0 - ease_out * 12.0) * px)

func _set_cue_stick(back: float) -> void:
	var a := deg_to_rad(angle)
	# Natural ~2.2 deg rear-upward bridge pitch so the tip stays near ball contact height while the shaft clears
	# the wooden rail top (1.75*R) and 3D sculpted rubber pocket hoods cleanly with zero clipping.
	cue_stick.rotation = Vector3(0, -a, -deg_to_rad(2.2))
	cue_stick.position = Vector3(cue.x - cos(a) * back, Phys.R + 0.35 + (back - Phys.R) * 0.0384, cue.y - sin(a) * back)

# ---------------------------------------------------------------- guide drawing (app.mjs draw())
func _aim_hit() -> Dictionary:
	# Zero-dangle aiming: with no spin the contact is pure geometry (straight line from the cue ball), so the
	# guide never flips between a live estimate and the simulated path while the finger moves.
	if _guide_spin() == Vector2.ZERO:
		return Guide.aim_hit_at(cue, angle, _active(), null)
	if aim_ref == null or aim_ref.aim != angle or aim_ref.cueX != cue.x or aim_ref.cueY != cue.y:
		return Guide.aim_hit_at(cue, angle, _active(), prediction)
	return Guide.aim_hit_at(cue, angle, _active(), aim_ref)

func _shot_misses(id: int, r) -> Variant:
	if r == null or r.partial or r.aim != angle or Vector2(r.startCue.x - cue.x, r.startCue.y - cue.y).length() > .01:
		return null
	var ev: Array = r.events
	var c = null
	for e in ev:
		if Guide._has(e, 0):
			c = e
			break
	if c != null and Guide._has(c, id):
		return null
	if c != null:
		return "Hits another ball first"
	var t = null
	for e in ev:
		if e.type == "scratch" and (e.get("ball") == null or int(e.ball) == 0):
			t = e.t
			break
	var jaw := ev.any(func(e): return e.type == "rail" and int(e.ball) == 0 and e.jaw and (t == null or e.t <= t))
	if t != null:
		return "Hits the jaw · scratch" if jaw else "Goes in off · scratch"
	if ev.any(func(e): return e.type == "rail" and int(e.ball) == 0 and e.jaw):
		return "Hits the jaw first"
	if ev.any(func(e): return e.type == "rail" and int(e.ball) == 0):
		return "Too soft · hits the cushion" if _guide_power() < 25 else ("Spin takes it off line" if _guide_spin() != Vector2.ZERO else "Hits the cushion first")
	return "Too soft to reach"

func _hole_centre(i: int) -> Array:
	return Guide._hole_centre_of(i)

var _leaving := false   # the game is closing (_exit_tree)

func _redraw_guide() -> void:
	if _leaving:
		return
	finish_shown = false
	if not playing:
		_place_cue_stick()
	var g := guide_mesh
	g.begin(Phys.W)
	hud.set_power_window(null)
	hud.hide_tag()
	if playing or not guide_on or cue.is_empty():
		hud.hide_miss()
		if not playing and not cue.is_empty():
			ai.draw(g, false)
			ai.ticks()
			if ai.on:
				var contact := _aim_hit()
				if not contact.get("none", false):
					_draw_live_finish(g, contact, null)
		else:
			hud.coach_marks([])
		g.finish()
		return
	var R: float = Phys.R
	var end := _aim_hit()
	if end.get("none", false):
		# the stick points at no ball (e.g. into a cushion after moving the white): COACH's guide still shows
		ai.draw(g, true)
		ai.ticks()
		g.finish()
		return
	# while pulling: the current shot's lines once it reaches the ball, else the guide from before the pull
	var gp = prediction
	if charging and pull_base != null and not _cpu_inputs() and end.hit != null and not (prediction != null and not prediction.partial and _reaches(prediction, int(end.hit.id))):
		gp = pull_base
	var illegal: bool = end.hit != null and not free_table and not match_state.get("pushOut", false) and not (int(end.hit.id) in Rules.legal_targets(match_state, objects))
	var lvl := _aim_level()
	var skin: Dictionary = CUE_SKINS.get(cue_skin, CUE_SKINS.oak)
	var red := Color("#ff3b3b")
	var col := red if illegal else Color(1, 1, 1, .96)
	var lw := 4.5 if illegal else 2.8
	var c0 := [float(cue.x), float(cue.y)]
	var tip := [float(end.x), float(end.y)]
	g.line([c0, tip], col, lw, false, Guide_draw_y(0), true)
	# The line ends like the front of the cue in use: shaft, cream ferrule, tip.
	var L: float = Guide._d(c0, tip) / g.px
	if L > R / g.px * 2.5:
		var t: float = minf(L * .35, R / g.px * 1.3) * g.px
		var ux: float = (tip[0] - c0[0]) / (L * g.px)
		var uy: float = (tip[1] - c0[1]) / (L * g.px)
		var at := func(f: float) -> Array: return [tip[0] - ux * t * (1 - f), tip[1] - uy * t * (1 - f)]
		g.line([at.call(0), at.call(.55)], red if illegal else Color(skin.shaft), lw, false, Guide_draw_y(1))
		g.line([at.call(.55), at.call(.8)], red if illegal else Color("#e4e2d8"), lw, false, Guide_draw_y(2))
		g.line([at.call(.8), tip], red if illegal else Color(skin.tip), lw, false, Guide_draw_y(3))
	var real_miss = _shot_misses(int(end.hit.id), gp) if (not illegal and end.hit != null and not is_same(gp, pull_base)) else null
	var bridge = Guide.contact_bridge(end)
	if bridge != null:
		var bcol := red if illegal else (Color("#ff9b8a") if real_miss != null else Color("#e7c77d"))
		g.line([bridge.from, bridge.to], bcol, 2.8, real_miss != null, Guide_draw_y(1), real_miss == null)
		g.disc(bridge.to, 2.6 * g.px, bcol, 16, Guide_draw_y(1))
	# the warning words coach the player's own shot: none while the computer (or, online, the friend) has the table;
	# the lines still show that shot as it will really go (a roll-up that stops short keeps its dashed contact)
	if real_miss != null and not _cpu_has_table():
		_show_miss_tag(str(real_miss), end)
	else:
		hud.hide_miss()
	if illegal:
		g.ring([end.hit.x, end.hit.y], R + 5 * g.px, 1.6 * g.px, red)
		var cx: float = (end.x + end.hit.x) / 2
		var cy: float = (end.y + end.hit.y) / 2
		g.disc([cx, cy], 5 * g.px, red)
		g.line([[end.x - 2.6, end.y - 2.6], [end.x + 2.6, end.y + 2.6]], red, 3.6)
		g.line([[end.x - 2.6, end.y + 2.6], [end.x + 2.6, end.y - 2.6]], red, 3.6)
	elif end.hit != null and real_miss == null:
		# Steady geometric guide (design sheet): the object ball's line is a straight, fixed-length ray along
		# the line of centres, and the cue ball's is the 90-degree tangent; both stop at the cushion. Bank
		# mode keeps the simulated multi-cushion route.
		var scale := _guide_scale()
		var nx: float = end.hit.x - end.x
		var ny: float = end.hit.y - end.y
		var nl := sqrt(nx * nx + ny * ny)
		if nl > 1e-9:
			nx /= nl
			ny /= nl
			if not bank_on:
				var obj_len: float = OBJECT_LINE[lvl] * scale
				var p0 := [float(end.hit.x), float(end.hit.y)]
				var p1 := _clip_obj_ray(p0, [p0[0] + nx * obj_len, p0[1] + ny * obj_len], int(end.hit.id))
				var ray := _clip_to_cloth([p0, p1], 0.25)
				if ray.size() >= 2:
					g.line(ray, Color(1, 1, 1, .96), 2.7, false, Guide_draw_y(0), true)
			elif gp != null:
				_draw_bank(g, end, gp)
			var a := deg_to_rad(angle)
			var dot := cos(a) * nx + sin(a) * ny
			var tx := cos(a) - dot * nx
			var ty := sin(a) - dot * ny
			var tl := sqrt(tx * tx + ty * ty)
			if tl > 0.035:   # about 2 degrees off full ball: a full hit has no tangent line
				var D: float = DEFLECT_LINE[lvl] * scale
				# the white's line stops at the first ball in its way (it used to run through balls, so the white
				# looked set to hit balls it never reaches, owner 2026-12-23)
				var s_end := _clip_white_ray([float(end.x), float(end.y)], [end.x + tx / tl * D, end.y + ty / tl * D], int(end.hit.id))
				var stub := _clip_to_cloth([[float(end.x), float(end.y)], s_end], R)
				if stub.size() >= 2:
					g.line(stub, Color(0.886, 0.929, 0.949, .85), 2.1, false, Guide_draw_y(0), true)
	ai.draw(g, true)
	ai.ticks()
	# One finish marker shared with COACH, from the current shot's prediction.
	# Hide stale results while aim, power or spin changes.
	_draw_live_finish(g, end, real_miss)
	if measure and not bank_on:
		_draw_coach_markers(g)
	_draw_ball_in_hand(g)
	g.finish()

var finish_shown := false   # the last guide drew the white's finish (tests: none before the computer has a plan)
func _draw_live_finish(g, end: Dictionary, real_miss) -> void:
	if mode == "cpu" and _cpu_has_table() and not _cpu_inputs():
		# the computer looking round before it has a plan: no finish from inputs it will not play (online the
		# friend's streamed inputs are their real shot, so their finish may show)
		return
	if charging and not _cpu_inputs():
		# one steady look (no fading between results, so it never blinks); each result is the exact shot at
		# that power, and the next one (~20 ms) replaces it, so it lands exactly where the release sends the white
		# (not below power 2: a release there cancels the shot, so no finish; second review R49-4)
		if pull_finish != null and power >= 2.0 and (pull_finish.key == _pull_key() or pull_finish.get("aim", "") == _pull_aim_key()):
			_finish_mark(g, pull_finish.white, 1.0, end, real_miss)
	elif not charging and power < 2 and not _cpu_inputs():
		# before the pull the preview runs at full power, a pace nobody chose: its finish sent the ring round the
		# table and into balls before the pull settled it (owner 2026-12-23); the ring now comes with the pull
		return
	elif last_full != null and last_full.get("finish_key", "") == _full_key():
		_finish_mark(g, last_full.end[0], 1.0, end, real_miss)

## The white's finish, or a cue-ball foul warning when it is predicted to be potted.
func _finish_mark(g, white: Dictionary, fade: float, end: Dictionary, real_miss) -> void:
	finish_shown = true
	if white.get("active", true) != false:
		g.ring([white.x, white.y], Phys.R, 1.2 * g.px * 2, Color(1, 1, 1, .45 * fade))
	elif fade >= 1.0 and (real_miss == null or not "scratch" in str(real_miss)) and not _cpu_has_table():
		# Before the pull the preview plays full (or the last) power: on COACH's green line that is a power nobody
		# chose, so it waits for the pull there (phone 2026-12-19, F15). Since round 49 no finish shows before the
		# pull at all (_draw_live_finish), so in play this warning comes with the pull, at the pull's own power.
		# Never duplicate BANK's own "Scratch" tag.
		var s = ai.status() if ai != null and not charging else null
		if s != null and s.aim:
			return
		if hud != null and hud.tag_box.visible and hud.tag_label.text == "Scratch":
			return
		var anchor := end
		# the pull's own result whenever it is the one shown (same aim, the power a step behind: first review R49-5)
		var pull_shown: bool = charging and power >= 2.0 and pull_finish != null and (pull_finish.key == _pull_key() or pull_finish.get("aim", "") == _pull_aim_key())
		var src_events = pull_finish.get("events", []) if pull_shown else (last_full.get("events", []) if last_full != null else [])
		if src_events is Array:
			for ev in src_events:
				if (ev.type == "scratch" or (ev.type == "pot" and int(ev.get("ball", -1)) == 0)) and ev.get("pocket") != null:
					var pk_pt := Guide._pocket(int(ev.pocket))
					anchor = {"x": pk_pt[0], "y": pk_pt[1]}
					break
		_show_miss_tag("Scratch", anchor)

## The white's tangent line from contact: it ends where the white would touch the first other ball on it.
func _clip_white_ray(a: Array, b: Array, hit_id: int) -> Array:
	var dx: float = b[0] - a[0]
	var dy: float = b[1] - a[1]
	var L := sqrt(dx * dx + dy * dy)
	if L < 1e-6:
		return b
	var ux := dx / L
	var uy := dy / L
	var best := L
	var two_r := 2.0 * Phys.R
	for ob in _active():
		if int(ob.id) == hit_id:
			continue
		var fx: float = ob.x - a[0]
		var fy: float = ob.y - a[1]
		var proj := fx * ux + fy * uy
		if proj > 0.0:
			var perp2 := fx * fx + fy * fy - proj * proj
			if perp2 < two_r * two_r:
				best = minf(best, maxf(0.0, proj - sqrt(two_r * two_r - perp2)))
	return [a[0] + ux * best, a[1] + uy * best]

## Clips the object-ball aim ray smoothly at the pocket mouth or first blocking ball (no pocket-jaw flicker or dangling).
func _clip_obj_ray(a: Array, b: Array, hit_id: int) -> Array:
	var dx: float = b[0] - a[0]
	var dy: float = b[1] - a[1]
	var L := sqrt(dx * dx + dy * dy)
	if L < 1e-6:
		return b
	var ux := dx / L
	var uy := dy / L
	var best := L
	var pr: float = Phys.R * 2.1
	for i in 6:
		var pk := Guide._pocket(i)
		var fx: float = pk[0] - a[0]
		var fy: float = pk[1] - a[1]
		var proj := fx * ux + fy * uy
		if proj > 0.0 and proj < best:
			var perp2 := fx * fx + fy * fy - proj * proj
			if perp2 <= pr * pr:
				# Stop cleanly right at the pocket lip without jumping between jaw circle and cushion edge
				var lip := maxf(0.0, proj - Phys.R * 0.55)
				best = minf(best, lip)
	var two_r := 2.0 * Phys.R
	for ob in _active():
		if int(ob.id) == hit_id:
			continue
		var fx: float = ob.x - a[0]
		var fy: float = ob.y - a[1]
		var proj := fx * ux + fy * uy
		if proj > 0.0 and proj < best:
			var perp2 := fx * fx + fy * fy - proj * proj
			if perp2 < two_r * two_r:
				var cut := maxf(0.0, proj - sqrt(maxf(0.0, two_r * two_r - perp2)))
				best = minf(best, cut)
	return [a[0] + ux * best, a[1] + uy * best]

## Cuts a polyline where it first leaves the cloth (the cushion nose lines), so guide lines stop at the cushion.
func _clip_to_cloth(pts: Array, m := 0.25) -> Array:
	var W: float = Phys.W
	var H: float = Phys.H
	var out := [pts[0]]
	for i in range(1, pts.size()):
		var a: Array = pts[i - 1]
		var b: Array = pts[i]
		var t := 1.0
		var dx: float = b[0] - a[0]
		var dy: float = b[1] - a[1]
		if b[0] < m and dx < 0: t = minf(t, (m - a[0]) / dx)
		if b[0] > W - m and dx > 0: t = minf(t, (W - m - a[0]) / dx)
		if b[1] < m and dy < 0: t = minf(t, (m - a[1]) / dy)
		if b[1] > H - m and dy > 0: t = minf(t, (H - m - a[1]) / dy)
		t = maxf(t, 0.0)
		out.append([a[0] + dx * t, a[1] + dy * t])
		if t < 1.0:
			break
	return out

static func Guide_draw_y(level: int) -> float:
	return 0.05 + 0.01 * level

# ---------------------------------------------------------------- computer opponent (app.mjs cpuLook / cpuStroke)
const CPU_PACE := .99

func _cpu_has_table() -> bool:
	return _duel() and (match_state.get("turn") == "cpu" or watching)

## The computer steps up next: its turn in Quick Play, or either turn in Watch.
func _cpu_due(m: Dictionary) -> bool:
	return mode == "cpu" and m.get("winner") == null and (m.get("turn") == "cpu" or watching)

## The rules' level: the menu's Professional is "hard" to the rules and the planner (app difficulty names).
func _rules_level() -> String:
	return "hard" if difficulty == "pro" else difficulty

## app watchText: in Watch the "You" lines name the first computer player, "Opponent" the second.
func _watch_text(t: String) -> String:
	if not watching or t == "":
		return t
	var a: String = str(player_a.get("name", "Player"))
	for r in [["\\bYour break\\b", a + "'s break"], ["\\bYour turn\\b", a + "'s turn"], ["\\bYour shot\\b", a + "'s shot"],
			["\\bYou win the frame!", a + " wins the frame!"], ["\\bYou win!", a + " wins!"], ["\\bYour\\b", a + "'s"], ["\\bYou\\b", a],
			["\\bOpponent\\b", str(opponent.get("name", "Opponent"))]]:
		t = RegEx.create_from_string(r[0]).sub(t, r[1], true)
	return t

## A frame against someone (the computer in Quick Play, or a friend online).
func _duel() -> bool:
	return mode == "cpu" or mode == "online"

static func _ease(t: float) -> float:
	t = clampf(t, 0, 1)
	return t * t * (3 - 2 * t)

## Plans on a worker thread (its own physics engine), looking round the table meanwhile.
func _cpu_turn() -> void:
	thinking = true
	cpu_job += 1
	cpu_shot = null
	pull_base = null   # nor are the player's held-pull guide and finish (a pull cut off by the clock or the background)
	pull_finish = null
	hud.hide_miss()   # a warning from the player's last aim is not about the computer's shot
	if not playing:
		_redraw_guide()   # ...nor the player's finish ring, which stayed through the computer's first beat
	var job := cpu_job
	hud.set_message(_thinking_text())
	# app queueComputer: a short beat (350 ms) before the computer steps up, so it never looks robotic
	await get_tree().create_timer(0.35).timeout
	if job != cpu_job:
		return
	var state := {"game": game, "cue": cue.duplicate(), "objects": objects.duplicate(true)}
	var m: Dictionary = match_state.duplicate(true)
	if m.get("turn") == "human":
		m = NC.swap_sides(m)   # Watch: the planner always plays as "cpu" (app swapSides), so both sides play to win
	# the early plan made while the balls rolled, only if this exact table and match came about (app queueComputer)
	var pp = pre_plan
	pre_plan = null
	if pp != null and pp.key != _plan_key(cue, objects, match_state):
		pp = null
	pre_plan_used = pp != null
	# Professional always knows its next ball: no looking round the table with the cue (app: cpuLook only below Pro)
	if match_state.get("difficulty") != "hard":
		_cpu_look(job)
	var shot_plan = null
	if pp != null:
		if pre_planner != null:
			pre_planner.slice_ms = 8   # playback is over: think at the same pace as a fresh plan
		while not pp.done:
			await get_tree().process_frame
		shot_plan = pp.result
	if not (shot_plan is Dictionary) or shot_plan.is_empty():
		var p := Planner.new()
		p.slice_ms = 8
		shot_plan = await p.computer_shot(state, m)
	_cpu_ready(job, shot_plan)

## app planKey: the table and the match fields the planner reads, rounded to 0.01 cm.
func _plan_key(c: Dictionary, objs: Array, m: Dictionary) -> String:
	var r := func(v) -> int: return roundi(float(v) * 100)
	var live := objs.filter(func(b): return b.get("active", true) != false).map(func(b): return [int(b.id), r.call(b.x), r.call(b.y)])
	return JSON.stringify([r.call(c.x), r.call(c.y), live, m.get("game"), m.get("difficulty"), m.get("watch", false), m.get("turn"),
		m.get("ballInHand", false), str(m.get("placement", "")), m.get("groups"), m.get("breaking", false), str(m.get("phase", "")),
		m.get("nomination"), m.get("freeBall"), m.get("freeBallAvailable", false), m.get("respot"), m.get("pushOutAvailable", false),
		int(m.get("cpuMisses", 0)), int(m.get("cpuLost", 0))])

## app prePlanAfterStrike: every shot's outcome is known at the strike, so when the computer will be at the table
## next it starts planning while the balls still roll and is ready ~0.4 s after they stop.
func _pre_plan_after_strike() -> void:
	pre_plan = null
	if mode != "cpu" or match_state.get("winner") != null or free_table:
		return
	var end: Array = shot.end
	if end.is_empty() or end[0].get("active", true) == false:
		return
	if game == "snooker" and match_state.get("phase") == "clearance" and int(match_state.get("clearance", 0)) == 21:
		return   # tied final black: avoid a double coin flip
	var result: Dictionary = shot.duplicate()
	result.startCue = start_cue
	var next: Dictionary = Rules.resolve_shot(before_match, before_objects, result)
	if next.get("winner") != null or not _cpu_due(next):
		return
	next.pushChoice = false
	next.foulChoice = false
	# settle the table on a copy, exactly as _finish_shot will, then put the live table back
	var keep_cue := cue
	var keep_objects := objects
	_settle_into(end)
	_respot_into(next)
	var st := {"game": game, "cue": cue.duplicate(), "objects": objects.duplicate(true)}
	var key := _plan_key(cue, objects, next)
	cue = keep_cue
	objects = keep_objects
	var pp := {"key": key, "done": false, "result": null}
	pre_plan = pp
	var p := Planner.new()
	pre_planner = p   # tests read how it shares frames
	p.slice_ms = 4
	var res = await p.computer_shot(st, NC.swap_sides(next) if next.get("turn") == "human" else next)
	pp.done = true
	pp.result = res

func _cpu_look(job: int) -> void:
	var ids: Array = Rules.legal_targets(match_state, objects, match_state.turn)
	var balls := _active().filter(func(b): return int(b.id) in ids)
	var st := {"from": angle, "to": angle, "el": 0.0, "dur": 1.0, "rest": 0.0, "pv": 0.0}
	var dir := func(o): return rad_to_deg(atan2(o.y - cue.y, o.x - cue.x))
	var pick := func():
		var near := balls.filter(func(o): return absf(Guide.wrap_angle(dir.call(o) - angle)) < 70)
		var pool: Array = near if near.size() > 1 else balls
		st.from = angle
		st.to = dir.call(pool[randi() % pool.size()]) + (randf() - .5) * 5 if pool.size() else angle + (randf() - .5) * 25
		st.el = 0.0
		st.dur = minf(2.4, .6 + absf(Guide.wrap_angle(st.to - st.from)) * .012)
		st.rest = .35 + randf() * .55
	pick.call()
	cpu_anim = func(dt: float):
		if job != cpu_job or not thinking:
			return
		st.el += dt
		angle = Guide.wrap_angle(st.from + Guide.wrap_angle(st.to - st.from) * _ease(st.el / st.dur))
		if st.el > st.dur + st.rest:
			pick.call()
		_cpu_aim_frame(st, dt)

func _cpu_aim_frame(st: Dictionary, dt: float) -> void:
	st.pv += dt
	if st.pv > .13:
		st.pv = 0
		_preview(true)
	else:
		_redraw_guide()

func _cpu_ready(job: int, plan: Dictionary) -> void:
	if job != cpu_job:
		return
	thinking = false
	cpu_shot = plan
	if plan.get("planMiss", false):
		match_state.cpuMisses = int(match_state.get("cpuMisses", 0)) + 1
	if plan.get("planHook", false):
		match_state.cpuHooks = int(match_state.get("cpuHooks", 0)) + 1   # a self-snooker keeps the table: no chance spent
	if plan.get("cpuScratch", false):
		match_state.cpuScratched = true
	if plan.get("cue") != null:
		_cpu_place(job, plan)
		return
	_cpu_stroke(job, plan)

## Ball in hand for the computer: the cue ball glides from where it lies to the computer's spot, in view, with the
## stick following it, before the stroke (user 2026-12-17: "move the cue ball in real time for all to see").
func _cpu_place(job: int, plan: Dictionary) -> void:
	var to := Vector2(float(plan.cue.x), float(plan.cue.y))
	var from := Vector2(float(cue.x), float(cue.y)) if cue.get("active", true) != false else to
	var dist := from.distance_to(to)
	cue = {"x": from.x, "y": from.y, "id": 0, "active": true}
	var dur := CPU_PACE * (.45 + .55 * minf(1.0, dist / (Phys.W * .5)))
	var bend := _place_bend(from, to)
	var st := {"el": 0.0, "pv": 0.0}
	hud.set_message(_thinking_text().replace(" is thinking…", "'s shot") if watching else "Opponent's shot")
	cpu_anim = func(dt: float):
		if job != cpu_job:
			return
		st.el += dt
		var p := from.bezier_interpolate(bend[0], bend[1], to, _ease(st.el / dur)) if st.el < dur else to
		cue.x = p.x
		cue.y = p.y
		table.set_ball(cue)
		_place_cue_stick()
		if st.el >= dur:
			cpu_anim = null
			_cpu_stroke(job, plan)
			return
		_cpu_aim_frame(st, dt)
	if dist < .05:
		st.el = dur
		cpu_anim.call(0.0)

## The two control points of the glide: the straight line when it is clear, else the smallest sideways bow that
## keeps the cue ball off every ball on the table (and on the cloth); if none is fully clear, the one with most room.
func _place_bend(from: Vector2, to: Vector2) -> Array:
	var mid := (from + to) / 2
	var n := (to - from).orthogonal().normalized()
	var balls := _active()
	# samples no more than half a ball radius apart along the longest path tried, so no ball slips between two
	var steps := maxi(16, ceili((from.distance_to(to) + 4 * 70.0) / (.5 * Phys.R)))
	# the least room the path leaves to any ball (negative: it overlaps one); off the cloth counts as no room at all
	var room := func(c1: Vector2, c2: Vector2) -> float:
		var least := INF
		for i in range(1, steps):
			var p := from.bezier_interpolate(c1, c2, to, float(i) / steps)
			if p.x < Phys.R or p.y < Phys.R or p.x > Phys.W - Phys.R or p.y > Phys.H - Phys.R:
				return -INF
			for b in balls:
				least = minf(least, p.distance_to(Vector2(b.x, b.y)) - 2 * Phys.R)
		return least
	var best := [mid, mid]
	var best_room := -INF
	for k in [0.0, 8.0, -8.0, 16.0, -16.0, 26.0, -26.0, 38.0, -38.0, 52.0, -52.0, 70.0, -70.0]:
		# a bow through the middle, then one that leaves and arrives sideways (a ball beside either end: review R18-F1)
		for c in [[mid + n * k, mid + n * k], [from + n * k, to + n * k]]:
			var r: float = room.call(c[0], c[1])
			if r >= .3:
				return c
			if r > best_room:
				best_room = r
				best = c
	return best

func _cpu_stroke(job: int, plan: Dictionary) -> void:
	var spin_from := Vector2(top, side)
	var spin_to := Vector2(plan.get("top", 0.0), plan.get("side", 0.0))
	var target: float = plan.angle
	var from := angle
	var turn := Guide.wrap_angle(target - from)
	var over := (-1.0 if randf() < .5 else 1.0) * (.3 + randf() * .5)
	var turn_s := CPU_PACE * minf(1.9, .45 + absf(turn) * .01)
	var settle_s := CPU_PACE * .26
	var wait_s := CPU_PACE * (.25 + randf() * .25)
	var pull_s := CPU_PACE * .65
	var hold_s := CPU_PACE * .16
	var st := {"el": 0.0, "pv": 0.0}
	hud.set_message(_thinking_text().replace(" is thinking…", "'s shot") if watching else "Opponent's shot")
	cpu_anim = func(dt: float):
		if job != cpu_job:
			return
		st.el += dt
		var t: float = st.el
		var spin_now := spin_from.lerp(spin_to, _ease(minf(1.0, t / turn_s)))
		top = spin_now.x
		side = spin_now.y
		hud.top = top
		hud.side = side
		hud._sync_spin_ui()
		if t < turn_s:
			angle = Guide.wrap_angle(from + (turn + over) * _ease(t / turn_s))
		elif t - turn_s < settle_s:
			angle = Guide.wrap_angle(target + over * (1 - _ease((t - turn_s) / settle_s)))
		elif t - turn_s - settle_s < wait_s:
			if not st.has("full"):   # aim settled on the plan: its full guide (finish ring), kept through the pull
				st.full = true
				full_due = Time.get_ticks_msec() / 1000.0
			angle = target
		elif t - turn_s - settle_s - wait_s < pull_s:
			angle = target
			charging = true
			power = plan.power * _ease((t - turn_s - settle_s - wait_s) / pull_s)
		elif t - turn_s - settle_s - wait_s - pull_s < hold_s:
			power = plan.power
		else:
			angle = target
			charging = false
			power = plan.power
			cpu_anim = null
			_execute_shot()
			return
		_cpu_aim_frame(st, dt)

# ---------------------------------------------------------------- match helpers (app.mjs inputBlocked / personToPlay)
func _input_blocked() -> bool:
	return playing or thinking or demo or match_state.get("winner") != null or _cpu_has_table() or modal != null

func _human_to_play() -> bool:
	return match_state.get("turn") == "human" and not watching

func _thinking_text() -> String:
	if not watching:
		return "Computer is thinking…"
	return str((player_a if match_state.get("turn") == "human" else opponent).get("name", "Computer")) + " is thinking…"

# ---------------------------------------------------------------- shot clock (app startClock / setInterval / applyTimeout)
func _run_clock(dt: float) -> void:
	if not _duel() or watching or match_state.get("winner") != null or playing or awaiting_state > 0 or match_state.get("foulChoice", false) or match_state.get("pushChoice", false) or faceoff_view != null:
		if clock_left != 0.0:
			clock_left = 0.0
			clock_turn = null
			_sync_clock()
		return
	var turn = match_state.get("turn")
	if clock_left <= 0.0 or clock_turn != turn:
		clock_left = shot_time()
		clock_turn = turn
		last_tick = 0
		# the table becomes yours: chime + vibration, once per turn change
		if turn != announced_turn:
			announced_turn = turn
			if turn == "human":
				Sfx.turn_cue()
				App.buzz(60)
	clock_left = maxf(0.0, clock_left - dt)
	var remaining := ceili(clock_left)
	if remaining <= 10 and remaining > 0 and remaining != last_tick and turn == "human":
		last_tick = remaining
		Sfx.clock_tick(remaining)
	_sync_clock()
	if clock_left <= 0.0:
		_apply_timeout()

func _sync_clock() -> void:
	var c = hud.clock
	var remaining := ceili(clock_left) if clock_left > 0 else int(shot_time())
	var share := clock_left / shot_time() if clock_left > 0 else 1.0
	var urgent := clock_left > 0 and remaining <= 10
	var point := 0 if match_state.get("winner") != null else (-1 if match_state.get("turn") == "human" else 1)
	if c.remaining != remaining or absf(c.share - share) > 0.004 or c.urgent != urgent or c.point != point:
		c.remaining = remaining
		c.share = share
		c.urgent = urgent
		c.point = point
		c.queue_redraw()

## remote: the friend's phone said their time ran out. claim: they have been away 30 s, so we take their turn.
func _apply_timeout(remote := false, claim := false) -> void:
	clock_left = 0.0
	clock_turn = null
	if mode == "online" and match_state.get("turn") == "cpu" and not remote and not claim:
		return   # the computer (or the friend's own phone) is still on it; the clock simply restarts
	if mode == "online" and not remote and not claim:
		Net.send_move({"kind": "choice", "call": "timeout"})
	cpu_job += 1
	cpu_shot = null
	if charging:
		charging = false
		power = charge_old
	hud.cancel_pull()
	before_match = match_state.duplicate(true)
	before_objects = objects.duplicate(true)
	var mm := match_state.duplicate(true)
	mm.missSequence = 0
	mm.missWarning = false
	var end := [cue.duplicate()]
	for b in objects:
		end.append(b.duplicate())
	var m: Dictionary = Rules.resolve_shot(mm, objects, {"events": [], "timeout": true, "end": end, "startCue": cue.duplicate()})
	m.miss = false
	m.message = "Time expired. " + str(m.get("message", ""))
	if m.get("placement") == "head" and m.get("ballInHand", false) and cue.x > Phys.W / 4:
		cue = _head_spot()
	if game == "snooker" and m.get("ballInHand", false) and not Rules.in_d(cue):
		cue = _safe_d()
	if mode == "online":
		m.pushChoice = false
		m.foulChoice = false
	match_state = m
	if mode == "online":
		_quantize_online_table()   # the white stays where it was dragged (snooker): the table that goes out is this one
		if remote:
			# their timeout came first: their table (their white as they dragged it, not the last aim message) follows
			# at once. It is my turn now, so it would be turned away as "my turn, not waiting" (second review F1).
			awaiting_state = _now() + 3.0
	if mode == "online" and not remote:
		_send_state()
	_after_rules()   # the message box shows the short "Time up · …" and blinks its ring

# ---------------------------------------------------------------- pop-ups over the table
func _modal_host() -> Control:
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	var host := Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(host)
	return host

func _close_modal() -> void:
	if modal == null:
		return
	var m = modal
	modal = null
	if m.has("on_close"):
		m.on_close.call()
	m.root.get_parent().get_parent().queue_free()
	_sync_hud()

func _open_settings() -> void:
	if modal != null:
		return
	if ai != null and ai.assistance != null:
		ai.assistance.close_help()
		if ai.assistance.review_panel != null:
			ai.assistance.review_panel.hide()
	var pop: Dictionary = preload("res://scenes/ui/settings.gd").open(_modal_host(), _close_modal, _apply_setting, _cue_picker, game == "snooker", func(): _open_profile(false))
	modal = pop

## Profile from Settings during a game (same pop-up as the home menu's).
func _open_profile(editing: bool) -> void:
	_close_modal()
	modal = preload("res://scenes/ui/profile.gd").open(_modal_host(), func():
		_close_modal()
		_sync_hud(), _open_profile, editing)

func _apply_setting(key: String) -> void:
	if key == "language":
		# Settings built again in the new language, words fitted to it (second review 2026-12-16)
		_close_modal()
		_open_settings.call_deferred()
		return
	if key == "cloth":
		# build() makes new ball meshes: put the balls back on the new cloth now, not at the next shot (user 2026-12-17)
		table.build(game, App.cloth)
		_frame()   # the new floor material fades into the side panels again (hud_edge)
		_place_balls()
		_schedule()
	elif key == "power_side":
		hud.apply_handedness()
		if lessons != null:
			lessons.replace()
		if ai != null and ai.assistance != null:
			ai.assistance.sync_visibility()
		_frame()
		_place_balls()
		_schedule()
	elif key == "size":
		_frame()
		_schedule()
	elif key == "cue" and cue_skin != App.launch.get("cue", "oak"):
		cue_skin = App.launch.get("cue", "oak")
		_build_cue_stick()
		_schedule()

## Change cue (in game): the cues you own; buying stays in the Cue Shop.
func _cue_picker() -> void:
	_close_modal()
	var pop := UI.popup(_modal_host(), "Choose your cue", 900, _close_modal)
	modal = pop
	var g := ButtonGroup.new()
	var chips := []
	for id in App.CUES.keys():
		var c: Dictionary = App.CUES[id]
		var owned: bool = App.owns(id)
		var b := UI.chip(c.name + ("" if owned else "  ·  " + c.price), g, 28)
		b.disabled = not owned
		b.button_pressed = cue_skin == id
		b.pressed.connect(func():
			App.set_cue(id)
			cue_skin = id
			_build_cue_stick()
			_schedule())
		chips.append(b)
	pop.box.add_child(UI.row(chips, 16))
	pop.box.add_child(UI.label("Longer guide lines come with Carbon and Diamond (Cue Shop on the home screen).", 22, UI.MUTED, false))
	var ok := UI.button("Done", "go", 32, 280)
	ok.pressed.connect(_close_modal)
	pop.box.add_child(UI.row([ok]))

## After a foul (or a push out) by the computer, you choose (app #ruleChoice / ruleDecision).
func _open_rule_choice() -> void:
	clock_left = 0.0
	var title := "After push out" if match_state.get("pushChoice", false) else "After foul"
	var pop := UI.popup(_modal_host(), title, 900, func(): _rule_decision("play"))
	modal = pop
	pop.box.add_child(UI.label(str(match_state.get("message", "")), 26, UI.MUTED, false))
	pop.box.add_child(UI.divider())
	var take := UI.button("Take the shot", "go", 30, 300)
	take.pressed.connect(func(): _rule_decision("play"))
	var give := UI.button("Make them play again", "dark", 30, 360)
	give.pressed.connect(func(): _rule_decision("return"))
	var buttons := [take, give]
	if match_state.get("miss", false) and not before_objects.is_empty():
		var restore := UI.button("Put balls back · they retry", "dark", 30, 380)
		restore.pressed.connect(func(): _rule_decision("restore"))
		buttons.append(restore)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	for b in buttons:
		col.add_child(UI.row([b]))
	pop.box.add_child(col)

func _rule_decision(action: String, remote := false) -> void:
	if action not in ["play", "return", "restore"] or not (match_state.get("pushChoice", false) or match_state.get("foulChoice", false)):
		return
	if mode == "online" and not remote:
		Net.send_move({"kind": "choice", "call": action})
	if modal != null:
		var m = modal
		modal = null
		m.root.get_parent().get_parent().queue_free()
	var m := match_state
	if action == "return":
		m.turn = m.get("pushPlayer") if m.get("pushChoice", false) else m.get("offender", m.turn)
	if action == "restore" and not before_objects.is_empty():
		var score = m.get("scores")
		var sequence: int = m.get("missSequence", 0)
		cue = start_cue.duplicate()
		objects = before_objects.duplicate(true)
		angle = before_angle
		power = 0
		top = 0
		side = 0
		hud.reset_spin()
		var nm: Dictionary = before_match.duplicate(true)
		nm.scores = score
		nm.breaking = false
		nm.nomination = null
		nm.freeBall = null
		nm.missSequence = sequence
		nm.missWarning = sequence >= 2
		match_state = nm
		m = nm
		if sequence >= 2:
			hud.toast("Warning: another miss from this position loses the frame.")
	if action != "restore":
		m.missSequence = 0
		m.missWarning = false
	m.pushChoice = false
	m.foulChoice = false
	m.freeBallAvailable = action == "play" and m.get("freeBallAvailable", false)
	_place_balls()
	_sync_hud()
	_schedule()
	if _cpu_due(m):
		_cpu_turn()

## Snooker: nominate the colour you are on, or the free ball (app #nominationDialog).
func _open_nominate() -> void:
	if _input_blocked():
		return
	var pop := UI.popup(_modal_host(), "Nominate a ball", 900, _close_modal)
	modal = pop
	var free: bool = match_state.get("freeBallAvailable", false)
	var legal: Array = Rules.legal_targets(match_state, objects)
	var list := _active().filter(func(b): return (not legal.has(int(b.id))) if free else int(b.id) >= 16)
	var row := []
	for b in list:
		var id := int(b.id)
		var bt := UI.button(Rules.COLOUR_NAMES.get(id, "Red %d" % id), "dark", 28)
		bt.pressed.connect(func():
			if free:
				match_state.freeBall = id
			else:
				match_state.nomination = id
			_close_modal()
			_sync_hud()
			_schedule())
		row.append(bt)
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 14)
	flow.add_theme_constant_override("v_separation", 14)
	flow.alignment = FlowContainer.ALIGNMENT_CENTER
	for b in row:
		flow.add_child(b)
	pop.box.add_child(flow)

## Usage statistics for a frame left before its result: its end (aborted; an online forfeit is a loss) and, in a
## tournament, the tournament's end (the player is out).
func _leave_metrics() -> void:
	if tour != null:
		_metrics_end("aborted")
		var lt = App.progress.get("tournament")
		var ltd: Dictionary = lt if lt is Dictionary else {}
		Metrics.tournament_end(str(tour.get("id", activity_id)), Metrics.board_of(game), _metrics_level(), "eliminated", int(ltd.get("round", tour.get("round", 0))))
	elif mode == "online" and not watching:
		# a started frame left on purpose is a forfeit: a loss, but not a finished first match (recheck 26 Dec §5)
		_metrics_end("loss" if shots > 0 else "aborted", "forfeit" if shots > 0 else "played")
	else:
		_metrics_end("aborted")

## Leave: practice goes straight back; a match asks first, and quitting a started match resets the win streak.
func _leave() -> void:
	if not _duel() or match_state.get("winner") != null or watching:   # app: Watch leaves straight away
		if match_state.get("winner") == null:
			_leave_metrics()
		if mode == "online":
			Net.end_online()
		App.to_menu()
		return
	if modal != null:
		return
	var breaks := shots > 0 and int(App.progress.winStreak) > 0
	var pop := UI.popup(_modal_host(), "Leave tournament?" if tour != null else "Leave this match?", 860, _close_modal)
	modal = pop
	var why := "Leaving forfeits this round and ends your tournament." if tour != null else ("Leaving counts as a loss against %s." % opponent.name) if mode == "online" else ("This match will end and won't count." + (" Your win streak of %d resets." % int(App.progress.winStreak) if breaks else ""))
	pop.box.add_child(UI.label(why, 26, UI.MUTED, false))
	var stay := UI.button("Keep playing", "dark", 30, 300)
	stay.pressed.connect(_close_modal)
	var go := UI.button("Leave tournament" if tour != null else "Leave match", "go", 30, 300)
	go.pressed.connect(func():
		_leave_metrics()
		if tour != null:
			# app leaveTournament: the round is lost (not counted for streaks/rewards) and the tournament ends
			Progress.finish_round(App.progress, false, false)
			App.progress.tournament = null
			App.save_progress()
			App.to_menu()
			return
		if mode == "online":
			if not recorded:
				recorded = true
				Net.record(opponent.name, false)
				# a started online frame left on purpose is a forfeit: the streaks end like a Quick Play leave, once
				# (recorded), and the frame is not counted as finished (review 25 Dec §3)
				if shots > 0:
					App.break_streak()
			Net.end_online()
			App.to_menu()
			return
		if shots > 0:
			App.break_streak()
			App.save()
		App.to_menu())
	pop.box.add_child(UI.divider())
	pop.box.add_child(UI.row([stay, go], 26))

# ---------------------------------------------------------------- TCP · target contact point (app.mjs tcp*, coaching.mjs contactPlan)
func _coach_ball():
	for b in _active():
		if int(b.id) == coach_id:
			return b
	return null

func _toggle_tcp() -> void:
	if _duel() and _input_blocked():
		hud.tcp_button.button_pressed = measure
		return
	if measure and not hud.tcp_panel.visible:
		hud.tcp_panel.visible = true
		hud.spin_panel.visible = false
		_refresh_coach()
		_dock_panel(hud.tcp_panel)
		return
	if not measure and not _feature_ok("tcp"):
		hud.tcp_button.set_pressed_no_signal(false)
		return
	_set_measure(not measure)
	if measure:
		_tcp_open()
		_dock_panel(hud.tcp_panel)

## BANK / TCP in a friend game (app featureAllowed): owned, a pass already used for this match, or one more pass
## from a rewarded ad (2 games each); else the unlock pop-up. Elsewhere COACH stands in and they stay free.
func _feature_ok(k: String) -> bool:
	if mode != "online" or not Shop.enabled or Shop.features[k].owned or (App.LOCAL_BUILD and App.unlock_all) or match_pass.get(k, false):
		return true
	if Net.frame_passes.get(k, false):   # the same frame, restored after a drop: its pass is still on
		match_pass[k] = true
		return true
	if Shop.use_feature_pass(k):
		match_pass[k] = true
		Net.frame_passes[k] = true
		Net.save_progress()
		var n: int = Shop.features[k].passes
		hud.toast("%s on for this match · %d game%s left" % [Shop.FEATURES[k].title, n, "" if n == 1 else "s"])
		return true
	_open_unlock(k)
	return false

## app #bankUnlockDialog: watch an ad for 2 games, or buy it (alone, or Pro). No Training Pack: the store retired it
## (its TCP is no button of its own any more), so it is never offered here at a higher price for the same BANK
## (review 25 Dec §4); earlier buyers keep its grants and Restore purchases still returns it.
func _open_unlock(k: String, note := "") -> void:
	_close_modal()
	var f: Dictionary = Shop.FEATURES[k]
	var pop := UI.popup(_modal_host(), f.title, 980, _close_modal)
	modal = pop
	var t := UI.label(f.text, 26, UI.TEXT, false)
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pop.box.add_child(t)
	var n := UI.label(note, 22, UI.GOLD, false)
	n.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var ad := UI.button("▶ Watch an ad · next 2 games", "go", 28)
	ad.pressed.connect(func():
		Shop.rewarded_ad(func():
			Shop.add_feature_passes(k, 2)
			_close_modal()
			hud.toast("%s unlocked for your next 2 games." % f.title)
			if k == "bank":
				hud.bank_button.button_pressed = true
			else:
				_toggle_tcp(),
			func(m: String): n.text = m, Callable(), k))
	if Shop.ads_available():
		pop.box.add_child(UI.row([ad]))
	if Shop.iap_enabled:
		var buys := []
		for id in [Shop.FEATURE_PRODUCT[k], Shop.pro_product()]:
			var b := UI.button("%s · %s" % [Shop.PRODUCTS[id].title, Shop.price_of(id)], "gold" if id == Shop.FEATURE_PRODUCT[k] else "dark", 24)
			b.pressed.connect(func():
				var msg := Shop.buy(id)
				if msg != "":
					n.text = msg)
			buys.append(b)
		pop.box.add_child(UI.row(buys, 14))
	pop.box.add_child(n)
	var done := func(_id: String, state: String, msg: String):
		if not is_same(modal, pop):
			return
		if state == "ok" or state == "owned":
			_close_modal()
			hud.toast(msg)
		else:
			n.text = msg
	Shop.purchase_done.connect(done)
	pop.on_close = func():
		if Shop.purchase_done.is_connected(done):
			Shop.purchase_done.disconnect(done)

func _set_measure(on: bool) -> void:
	measure = on
	if hud == null:
		return
	hud.tcp_button.set_pressed_no_signal(on)
	hud.tcp_panel.visible = on
	if on:
		hud.spin_panel.visible = false
		if bank_on:
			bank_on = false
			hud.bank_button.set_pressed_no_signal(false)
			_schedule()
	if guide_mesh != null:
		_redraw_guide()

func _tcp_default(b: Dictionary) -> void:
	coach_angle = atan2(cue.y - b.y, cue.x - b.x)

func _tcp_open() -> void:
	var hit = _aim_hit().get("hit")
	var ids: Array = _active().map(func(o): return int(o.id)) if free_table else Rules.legal_targets(match_state, objects)
	var legal := _active().filter(func(o): return ids.has(int(o.id)))
	var b = null
	if hit != null and ids.has(int(hit.id)):
		for o in _active():
			if int(o.id) == int(hit.id):
				b = o
	if b == null:
		b = _coach_ball()
	if b == null and not legal.is_empty():
		legal.sort_custom(func(p, q): return Vector2(p.x - cue.x, p.y - cue.y).length() < Vector2(q.x - cue.x, q.y - cue.y).length())
		b = legal[0]
	if b != null and not (tcp_review != null and int(tcp_review.id) == int(b.id)):
		coach_id = int(b.id)
		_tcp_default(b)
	_refresh_coach()

## coaching.mjs contactPlan: the ghost ball for a contact angle on ball b, and the cue aim (degrees) to it.
func _contact_plan(c: Dictionary, b: Dictionary, pocket: int, contact_angle = null):
	var pk: Array = Guide._pocket(pocket)
	var d := Vector2(pk[0] - b.x, pk[1] - b.y).length()
	if d < .001:
		return null
	var R: float = Phys.R
	var correct := atan2(b.y - pk[1], b.x - pk[0])
	var a: float = correct if contact_angle == null else float(contact_angle)
	var nx := cos(a)
	var ny := sin(a)
	var ghost := Vector2(b.x + 2 * R * nx, b.y + 2 * R * ny)
	var aim := rad_to_deg(atan2(ghost.y - c.y, ghost.x - c.x))
	var reachable: bool = (ghost.x - c.x) * (-nx) + (ghost.y - c.y) * (-ny) > 0
	return {"ghost": ghost, "aim": aim, "correct": correct, "reachable": reachable}

static func _rad_wrap(r: float) -> float:
	return deg_to_rad(Guide.wrap_angle(rad_to_deg(r)))

func _tcp_pocket(b: Dictionary, contact: float) -> int:
	var travel := contact + PI
	var best := 0
	var gap := 9.0
	for i in 6:
		var pk: Array = Guide._pocket(i)
		var g := absf(_rad_wrap(atan2(pk[1] - b.y, pk[0] - b.x) - travel))
		if g < gap:
			gap = g
			best = i
	return best

## The cue angle that really pots ball b into the pocket from state, and the contact point it makes.
func _tcp_correct(state: Dictionary, b: Dictionary, pocket: int):
	var p = _contact_plan(state.cue, b, pocket)
	if p == null or not p.reachable:
		return null
	var aim = null
	for k in 121:
		var a: float = p.aim + (1 if k % 2 else -1) * ceili(k / 2.0) * .04
		var r: Dictionary = Phys.simulate(state.merged({"angle": a, "record": false, "track": false}, true))
		if r.end[0].get("active", true) != false and r.events.any(func(e): return e.type == "pot" and e.get("ball") != null and int(e.ball) == int(b.id) and int(e.pocket) == pocket):
			aim = a
			break
	if aim == null:
		return null
	var ar := deg_to_rad(float(aim))
	var dx := cos(ar)
	var dy := sin(ar)
	var vx: float = b.x - state.cue.x
	var vy: float = b.y - state.cue.y
	var t := vx * dx + vy * dy
	var cr := vx * dy - vy * dx
	var R: float = Phys.R
	if t <= 0 or absf(cr) >= 2 * R:
		return null
	var near := t - sqrt(4 * R * R - cr * cr)
	return {"aim": aim, "contact": atan2(state.cue.y + dy * near - b.y, state.cue.x + dx * near - b.x)}

func _tcp_verdict(state: Dictionary, b: Dictionary, user: float, pocket: int) -> Dictionary:
	var c = _tcp_correct(state, b, pocket)
	if c == null:
		return {"correct": null, "text": "No clean pot to the %s from here" % POCKET_NAMES[pocket].to_lower()}
	var face := atan2(state.cue.y - b.y, state.cue.x - b.x)
	var off: float = Phys.R * absf(_rad_wrap(user - c.contact))
	var thick := absf(_rad_wrap(user - face)) < absf(_rad_wrap(c.contact - face))
	var text := "Your point was right; power or spin cost it" if off < .05 else "Yours was %.1f cm too %s · green suggests %s" % [off, "thick" if thick else "thin", POCKET_NAMES[pocket].to_lower()]
	return {"correct": c.contact, "aim": c.aim, "off": off, "text": text}

func _tcp_shot_start(cpu: bool) -> void:
	tcp_pending = null
	if not cpu and tcp_aim != null and absf(Guide.wrap_angle(angle - tcp_aim.aim)) < .001:
		tcp_pending = tcp_aim.duplicate()
		tcp_pending.state = _current(power, null, false).duplicate(true)
	tcp_aim = null
	tcp_review = null

func _tcp_shot_done(events: Array) -> void:
	var p = tcp_pending
	tcp_pending = null
	if p == null:
		return
	if events.any(func(e): return e.type == "pot" and e.get("ball") != null and int(e.ball) == int(p.id)):
		return
	var b = null
	for o in p.state.objects:
		if int(o.id) == int(p.id):
			b = o
	if b == null:
		return
	var v := _tcp_verdict(p.state, b, p.userAngle, p.pocket)
	if mode == "practice":
		tcp_review = v.merged({"id": p.id, "user": p.userAngle, "pocket": p.pocket, "useGreen": v.correct != null}, true)
		get_tree().create_timer(1.4).timeout.connect(func():
			if is_instance_valid(self) and not _leaving and is_instance_valid(hud):
				hud.toast("Missed · Tap ↶ to review the suggested contact."))
	else:
		var t: String = v.text if v.correct == null else v.text.split(" · ")[0]
		get_tree().create_timer(1.4).timeout.connect(func():
			if is_instance_valid(self) and not _leaving and is_instance_valid(hud):
				hud.toast("TCP: " + t))

func _refresh_coach() -> void:
	var b = _coach_ball()
	if b == null:
		hud.show_tcp({"ball": null, "title": "Tap a ball on the table", "text": ""})
		return
	var rev = tcp_review if tcp_review != null and int(tcp_review.id) == int(b.id) else null
	var plan = _contact_plan(cue, b, 0, coach_angle)
	var arrows := []
	for i in 6:
		var pk: Array = Guide._pocket(i)
		arrows.append(atan2(pk[1] - b.y, pk[0] - b.x))
	var bad: bool = plan != null and not plan.reachable
	var title: String = Rules.COLOUR_NAMES.get(int(b.id), "Red ball") if game == "snooker" else "Ball %d" % int(b.id)
	var text: String = "White can't reach this side" if bad else (str(rev.text) if rev != null else "Set your point by eye, then Aim here")
	hud.show_tcp({"ball": b, "angle": coach_angle, "arrows": arrows, "game": game,
		"hot": int(rev.pocket) if rev != null and rev.correct != null else -1,
		"correct": rev.correct if rev != null else null, "review": rev != null,
		"title": title, "text": text, "bad": bad,
		"use_text": "Aim at green" if rev != null and rev.get("useGreen", false) else "Aim here"})

func _use_contact() -> void:
	var b = _coach_ball()
	if b == null:
		hud.toast("Tap a ball on the table first.")
		return
	var rev = tcp_review if tcp_review != null and int(tcp_review.id) == int(b.id) else null
	var user := coach_angle
	var pocket := _tcp_pocket(b, coach_angle)
	if rev != null and rev.get("useGreen", false):
		user = rev.correct
		pocket = rev.pocket
		angle = rev.aim
	else:
		var plan = _contact_plan(cue, b, 0, coach_angle)
		if plan == null or not plan.reachable:
			hud.toast("White can't reach that side.")
			return
		angle = plan.aim
	tcp_aim = {"aim": angle, "id": int(b.id), "userAngle": user, "pocket": pocket}
	hud.tcp_panel.visible = false
	_schedule()
	hud.toast("Aimed at your contact point. Pull and shoot.")

## Table markers for TCP (app drawCoachMarkers): the chosen contact (gold dot + ghost ball), and after a
## missed TCP shot the contact that pots (green) with its pocket.
func _draw_coach_markers(g) -> void:
	var b = _coach_ball()
	if b == null:
		return
	var R: float = Phys.R
	var rev = tcp_review if tcp_review != null and int(tcp_review.id) == int(b.id) else null
	var dot := func(a: float, col: Color, ghost: bool):
		var u := Vector2(cos(a), sin(a))
		if ghost:
			g.ring([b.x + 2 * R * u.x, b.y + 2 * R * u.y], R, 1.6 * g.px, Color(col, .67))
		g.disc([b.x + R * u.x, b.y + R * u.y], 8.5 * g.px, Color.WHITE, 16, Guide_draw_y(2))
		g.disc([b.x + R * u.x, b.y + R * u.y], 6.5 * g.px, col, 16, Guide_draw_y(3))
	if rev != null and rev.correct != null:
		var pk: Array = Guide._pocket(int(rev.pocket))
		g.ring(pk, 25 * g.px, 2 * g.px, Color("#3ddc84"))
		g.line([[b.x, b.y], pk], Color("#3ddc8466"), 2, false, Guide_draw_y(0))
		dot.call(float(rev.correct), Color("#3ddc84"), rev.get("useGreen", false))
	dot.call(coach_angle, Color("#ff5a4f") if rev != null else Color("#e7c77d"), not (rev != null and rev.get("useGreen", false)))

## Ball in hand in a match (app draw: head zone / snooker D, and drawHandBadge round the white).
func _draw_ball_in_hand(g) -> void:
	if not (_duel() or demo) or not match_state.get("ballInHand", false) or not _human_to_play() or playing:
		return   # (a walkthrough demo shows the zone in Practice too)
	var R: float = Phys.R
	if match_state.get("placement") == "head":
		var x := Phys.W / 4
		g.line([[x, 0.3], [x, Phys.H - 0.3]], Color("#e7c77d99"), 2.0, true, Guide_draw_y(0))
	elif game == "snooker":
		var pts := []
		for i in 25:
			var a := PI / 2 + PI * i / 24.0
			pts.append([73.7 + cos(a) * 29.2, Phys.H / 2 + sin(a) * 29.2])
		g.line(pts, Color("#e7c77d99"), 2.0, false, Guide_draw_y(0))
	if drag is String and drag == "cue":
		return
	g.ring([cue.x, cue.y], R * 1.52, 2 * g.px, Color("#f4e2b8cc"))
	for i in 4:
		var a := i * PI / 2
		var u := Vector2(cos(a), sin(a))
		var n := Vector2(-u.y, u.x)
		var tip := u * R * 2.22
		var base := u * R * 1.84
		g.line([[cue.x + base.x + n.x * R * .24, cue.y + base.y + n.y * R * .24], [cue.x + tip.x, cue.y + tip.y], [cue.x + base.x - n.x * R * .24, cue.y + base.y - n.y * R * .24]], Color("#f4e2b8e6"), 2.4, false, Guide_draw_y(1))

## The miss reason beside the end of the aim line, on the open side towards the table's middle (app draw()).
func _show_miss_tag(text: String, end: Dictionary) -> void:
	if demo:   # a walkthrough demo plays shots known to work: a warning there is about an aim nobody chose
		hud.hide_miss()
		return
	var e := cam.unproject_position(Vector3(end.x, Phys.R, end.y))
	var c := cam.unproject_position(Vector3(cue.x, Phys.R, cue.y))
	var m := cam.unproject_position(Vector3(Phys.W / 2, Phys.R, Phys.H / 2))
	var u := (e - c).normalized() if (e - c).length() > 0 else Vector2.RIGHT
	var n := Vector2(-u.y, u.x)
	if n.dot(m - e) < 0:
		n = -n
	var rpx := (cam.unproject_position(Vector3(end.x + Phys.R, Phys.R, end.y)) - e).length()
	hud.miss_label.text = text
	hud.miss_tag.reset_size()
	var tw: float = hud.miss_tag.size.x
	var p := e + n * (rpx + 16 * CSS) - u * (tw / 2 + 4) * absf(n.y)
	var tl := cam.unproject_position(Vector3(0, Phys.R, 0))
	var br := cam.unproject_position(Vector3(Phys.W, Phys.R, Phys.H))
	p.x = clampf(p.x, tl.x + tw / 2 + 4, br.x - tw / 2 - 4)
	p.y = clampf(p.y, tl.y + 14 * CSS, br.y - 14 * CSS)
	hud.show_miss(text, p)

## app placeSpinPanel: try each docking spot (right / left / centre, top / bottom) and keep the one that hides
## the least of the shot: object ball and contact first, then the cue ball and aim line, then the finish.
func _dock_panel(panel: Control) -> void:
	if not panel.visible:
		if ai != null and ai.on:
			ai.show()
		return
	if ai != null and ai.assistance != null:
		ai.assistance.close_help()
		if ai.assistance.review_panel != null:
			ai.assistance.review_panel.hide()
	panel.reset_size()
	var vp := get_viewport().get_visible_rect().size
	var end := _aim_hit()
	var R: float = Phys.R
	var pts := [[cue, 12.0], [end, 4.0]]
	if end.get("hit") != null:
		pts.append([end.hit, 4.0])
		for b in _active():
			if int(b.id) != int(end.hit.id) and Vector2(b.x - end.hit.x, b.y - end.hit.y).length() < 18:
				pts.append([b, .5])
	if last_full != null and last_full.end[0].get("active", true) != false:
		pts.append([last_full.end[0], 1.5])
	for t in [.25, .5, .75]:
		pts.append([{"x": cue.x + (end.x - cue.x) * t, "y": cue.y + (end.y - cue.y) * t}, 1.0])
	# pockets (phone check 2026-12-15: the panel sat over a corner pocket): every pocket a little, and the pocket
	# the object ball is sent towards as much as the ball itself
	var travel := Vector2.ZERO
	if end.get("hit") != null:
		travel = Vector2(end.hit.x - end.x, end.hit.y - end.y).normalized()
	var aimed := -1
	var best_dot := 0.7
	for i in 6:
		var pk: Array = Guide._pocket(i)
		pts.append([{"x": pk[0], "y": pk[1]}, 2.0])
		if travel != Vector2.ZERO:
			var d := travel.dot(Vector2(pk[0] - end.hit.x, pk[1] - end.hit.y).normalized())
			if d > best_dot:
				best_dot = d
				aimed = i
	if aimed >= 0:
		var apk: Array = Guide._pocket(aimed)
		pts.append([{"x": apk[0], "y": apk[1]}, 4.0])
	if panel == hud.tcp_panel and _coach_ball() != null:
		pts.append([_coach_ball(), 8.0])
	# Coach's planned pot (phone check 2026-12-16: SPIN covered the top-left pocket Coach told the player to use)
	if ai != null and ai.on and ai.plan != null and ai.plan.get("kind") == "pot":
		if ai.plan.get("pocket") != null:
			var cpk: Array = Guide._pocket(int(ai.plan.pocket))
			pts.append([{"x": cpk[0], "y": cpk[1]}, 6.0])
		for b in _active():
			if ai.plan.get("pot") != null and int(b.id) == int(ai.plan.pot):
				pts.append([b, 6.0])
	# the white, where it meets the ball, that ball and the finish must stay in view (review 25 Dec §4: at 1200 x 540
	# on the break every spot covered the front of the rack): when no spot clears them at full size, the same panel
	# is shown smaller (80 %, then 65 %, still a thumb-sized spin ball) before settling for the least covered spot
	var must := [cue, end] + ([end.hit] if end.get("hit") != null else []) + ([last_full.end[0]] if last_full != null and last_full.end[0].get("active", true) != false else [])
	if ai != null and ai.on and ai.plan != null and ai.plan.get("kind") == "pot":
		# COACH's pocket and ball are as much a must-see as the white (phone check 2026-12-16; coach_guide_draw)
		if ai.plan.get("pocket") != null:
			var mpk: Array = Guide._pocket(int(ai.plan.pocket))
			must.append({"x": mpk[0], "y": mpk[1]})
		for mb in _active():
			if ai.plan.get("pot") != null and int(mb.id) == int(ai.plan.pot):
				must.append(mb)
	if panel == hud.tcp_panel and _coach_ball() != null:
		must.append(_coach_ball())
	var best = null
	for sc in DOCK_SCALES:
		var b = _dock_spot(panel.size * sc, vp, pts, must)
		if b.clear:
			best = b.merged({"scale": sc}, true)
			break
		# none clear: smaller only when it covers strictly less (second review F63-5: not just a little further off)
		if best == null or b.cost < best.cost:
			best = b.merged({"scale": sc}, true)
	panel.pivot_offset = Vector2.ZERO
	panel.scale = Vector2.ONE * float(best.scale)
	panel.position = best.pos
	if ai != null and ai.on:
		ai.show()

const DOCK_SCALES := [1.0, 0.8, 0.65]

## The best of the six docking spots for a panel of this size: least weight covered, then furthest from it all.
## clear: none of the must-see points (the white, the impact, the ball hit, the finish) is under it.
func _dock_spot(size: Vector2, vp: Vector2, pts: Array, must: Array) -> Dictionary:
	var R: float = Phys.R
	var best = null
	var best_clear = null   # the cheapest spot that keeps every must-see point in view (first review R63-5)
	var right_p := App.power_side == "right"
	var left_in := 192.0 if right_p else 232.0
	var right_in := 232.0 if right_p else 192.0
	for side_name in ["right", "left", "centre"]:
		for at_top in [true, false]:
			var x: float = (vp.x - size.x) / 2 if side_name == "centre" else (left_in if side_name == "left" else vp.x - right_in - size.x)
			var y: float = 117.0 if at_top else vp.y - 90 - size.y
			var a := _table_point(Vector2(x, y))
			var b := _table_point(Vector2(x + size.x, y + size.y))
			var x0 := minf(a[0], b[0])
			var x1 := maxf(a[0], b[0])
			var y0 := minf(a[1], b[1])
			var y1 := maxf(a[1], b[1])
			var inside := func(p: Dictionary) -> bool: return p.x > x0 - R and p.x < x1 + R and p.y > y0 - R and p.y < y1 + R
			var cost := 0.0
			var clear_d := INF
			for pw in pts:
				var p: Dictionary = pw[0]
				if inside.call(p):
					cost += pw[1]
				clear_d = minf(clear_d, Vector2(p.x - (x0 + x1) / 2, p.y - (y0 + y1) / 2).length())
			var score := cost * 1000 - clear_d
			var spot := {"pos": Vector2(x, y), "score": score, "cost": cost, "clear": not must.any(func(p): return inside.call(p))}
			if best == null or score < best.score:
				best = spot
			if spot.clear and (best_clear == null or score < best_clear.score):
				best_clear = spot
	return best_clear if best_clear != null else best

## Practice mode pop-up (app #setups): pick a rack to play from the break, or Clear table.
const SETUPS := [["eight", "8-ball", "Full rack · 15 balls"], ["uk", "Red & Yellow", "UK 8-ball · 7 reds, 7 yellows, black"],
	["nine", "9-ball", "Diamond rack · balls 1–9"], ["snooker", "Snooker · 15 reds", "Full-size table"],
	["empty", "Clear table", "Place any ball and drag it anywhere"], ["lessons", "COACH lessons", "Contact, spin, pace, position"]]

func _open_practice() -> void:
	if modal != null or playing:
		return
	Shop.preload_rewarded()
	var pop := UI.popup(_modal_host(), "Practice mode", 1240, _close_modal)
	modal = pop
	var intro := UI.label("Pick a rack to play from the break, Clear table to place any balls you like, or COACH lessons to learn one skill at a time. You can drag any ball to set up a shot, and ↶ restores your previous shot setup.", 24, UI.MUTED, false)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.custom_minimum_size.x = 1120
	pop.box.add_child(intro)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 18)
	for st in SETUPS:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(360, 116)
		var sb := UI.slab(Color("#173f31"), 26, 5, Color("#0b2219"))
		var down := UI.slab(Color("#245a46"), 26, 2, UI.GOLD)
		for k in ["normal", "hover"]:
			b.add_theme_stylebox_override(k, sb)
		b.add_theme_stylebox_override("pressed", down)
		b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		var v := VBoxContainer.new()
		v.set_anchors_preset(Control.PRESET_FULL_RECT)
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var t := UI.label(st[1], 30)
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var d := UI.label(st[2], 20, UI.MUTED, false)
		d.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(t)
		v.add_child(d)
		b.add_child(v)
		var id: String = st[0]
		b.pressed.connect(func():
			_close_modal()
			if id == "lessons":
				lessons.open_picker()   # COACH lessons (user 2026-12-12: "lessons in clear table practice as previous local app")
			else:
				new_game(id))
		grid.add_child(b)
	var wrap := CenterContainer.new()
	wrap.add_child(grid)
	pop.box.add_child(wrap)

## app soloOn: what you are on next in solo practice.
func _solo_on(m: Dictionary) -> String:
	if game == "snooker":
		var ph = m.get("phase")
		if ph == "red":
			return "Red on"
		if ph == "colour":
			return (str(Rules.COLOUR_NAMES.get(int(m.nomination), "")) + " on") if m.get("nomination") != null else "Colour on · nominate"
		return str(Rules.COLOUR_NAMES.get(int(m.get("clearance", 16)), "")) + " on"
	if game == "nine":
		var t: Array = Rules.legal_targets(m, objects)
		return "On: " + (str(t[0]) if not t.is_empty() else "—")
	var gr = m.get("groups")
	return ("You are " + Rules.group_label(game, gr.human)) if gr is Dictionary else "Open table"

## app soloReferee: solo practice — every shot is yours, no opponent choices, message says what you're on.
func _solo_referee(m: Dictionary) -> void:
	var foul = m.get("foul")
	var before = m.get("turn")
	m.turn = "human"
	if foul:
		m.freeBallAvailable = false
		m.freeBall = null
	m.pushChoice = false
	m.foulChoice = false
	m.pushOutAvailable = false
	m.pushOut = false
	m.miss = false
	if game == "snooker" and before != "human":
		m.nomination = null
		m.freeBall = null
	var brk := (" · break %d" % int(m.breakScore)) if game == "snooker" and m.get("breakScore", 0) else ""
	if m.get("winner") != null:
		if m.winner == "human":
			m.message = ("Frame complete · %d points" % int(m.scores.human)) if game == "snooker" else "Rack cleared!"
		else:
			m.message = "Rack lost" + ((": " + str(foul)) if foul else "")
		return
	m.message = (("Foul: %s. " % str(foul)) if foul else "") + _solo_on(m) + brk

static func cue_scratched(r: Dictionary) -> bool:
	return r.events.any(func(e): return e.type == "scratch")

# ---------------------------------------------------------------- bank guide (app drawBankPaths + bank power window)
func _bank_key(id: int) -> String:
	var sp := _guide_spin()
	var parts := [game, id, angle, cue.x, cue.y, sp.x, sp.y]
	for b in _active():
		parts.append("%d:%s,%s" % [int(b.id), b.x, b.y])
	return "|".join(parts.map(func(v): return str(v)))

func _request_bank_window() -> void:
	if not bank_on or playing or not guide_on or _cpu_has_table():
		return
	var end := _aim_hit()
	if end.get("hit") == null:
		return
	var id := int(end.hit.id)
	var key := _bank_key(id)
	if key == bank_key or key == bank_busy:
		return
	bank_job += 1
	var job := bank_job
	bank_busy = key
	var bw := preload("res://core/bank_window.gd").new()
	var state := {"game": game, "cue": cue.duplicate(), "objects": _active().map(func(b): return b.duplicate())}
	var sp := _guide_spin()
	var res = await bw.compute(state, {"angle": angle, "top": sp.x, "side": sp.y}, id)
	if job != bank_job:
		return
	bank_busy = ""
	bank_res = res
	bank_key = key
	_redraw_guide()

func _draw_bank(g, end: Dictionary, gp) -> void:
	var BW := preload("res://core/bank_window.gd")
	var id := int(end.hit.id)
	var R: float = Phys.R
	var path := Guide.straight_bank_path(gp, id)
	var live: Dictionary = BW.bank_guide(gp, id)
	var banked: bool = live.pocket >= 0
	var foul: bool = live.foul
	# the computer's shot shows only its own bank line and pocket: the power window and "pull to" route are the player's
	var checked = bank_res if bank_key == _bank_key(id) and not _cpu_has_table() else null
	var found = checked if checked != null and checked.pocket != null else null
	var win = found if found != null and not found.blocked else null
	hud.set_power_window([win.min, win.max] if win != null else null)
	if path.size() > 1:
		g.line(path, Color("#ff746d") if foul else (Color("#7af1ad") if banked else Color(1, 1, 1, .7)), 2.4, false, Guide_draw_y(0), true)
	if banked:
		g.ring(Guide._pocket(live.pocket), 2 * R, 2.8 * g.px, Color("#7af1ad"))
	if win != null and not banked:
		if win.route.size() > 1:
			g.line(win.route, Color("#f2c46bcc"), 2.2, true, Guide_draw_y(0))
		g.ring(Guide._pocket(int(win.pocket)), 2 * R, 2.4 * g.px, Color("#f2c46b"))
	if found != null and found.blocked and not banked and found.route.size() > 1:
		g.line(found.route, Color("#ff9b8a99"), 2.0, true, Guide_draw_y(0))
	var gpow := _guide_power()
	var matching: bool = win != null and banked and int(win.pocket) == live.pocket and gpow >= win.min and gpow <= win.max
	var tight: bool = banked and checked != null and not matching
	var none: bool = not banked and checked != null and found == null
	var tag := ""
	if foul:
		tag = "Scratch"
	elif matching:
		tag = "✓ %d–%d%%" % [win.min, win.max]
	elif tight:
		tag = "Tight · needs this exact power"
	elif win != null:
		tag = "Pull to %d%%" % win.power
	elif found != null and found.blocked and not banked:
		tag = "Ball in the way"
	elif none:
		tag = "No bank at this aim"
	if tag == "" or _cpu_has_table():   # the bank window's advice and warnings are the player's too (first review)
		return
	var col := Color("#ff746d") if foul else (Color("#7af1ad") if banked and not tight else (Color("#f2c46b") if win != null or tight else Color("#ff9b8a")))
	var k = live.pocket if banked else (int(win.pocket) if win != null else null)
	var ctr := cam.unproject_position(Vector3(Phys.W / 2, Phys.R, Phys.H / 2))
	var rpx := (cam.unproject_position(Vector3(Phys.R, Phys.R, 0)) - cam.unproject_position(Vector3(0, Phys.R, 0))).length()
	hud.tag_label.text = tag
	hud.tag_box.reset_size()
	var tw: float = hud.tag_box.size.x
	var at: Vector2
	if k != null:
		var pk: Array = Guide._pocket(k)
		var pp := cam.unproject_position(Vector3(pk[0], Phys.R, pk[1]))
		var clear := rpx * 2.4 + 6 * CSS
		var mid := absf(pp.x - ctr.x) < 5
		at.x = pp.x if mid else pp.x + signf(ctr.x - pp.x) * (clear + tw / 2)
		at.y = pp.y + signf(ctr.y - pp.y) * (clear + 11 * CSS) if mid else pp.y + signf(ctr.y - pp.y) * rpx * 1.2
	else:
		var e: Array = path[-1] if path.size() > 0 else [end.hit.x, end.hit.y]
		var ep := cam.unproject_position(Vector3(e[0], Phys.R, e[1]))
		var d := maxf(1.0, (ctr - ep).length())
		at = ep + (ctr - ep) / d * Vector2(minf(d, tw / 2 + 20 * CSS), minf(d, 30 * CSS))
	var tl := cam.unproject_position(Vector3(0, Phys.R, 0))
	var br := cam.unproject_position(Vector3(Phys.W, Phys.R, Phys.H))
	at = _tag_spot(at, Vector2(tw, hud.tag_box.size.y), rpx, tl, br)
	hud.show_tag(tag, col, at)

## Where the bank tag goes: its spot, or the nearest one above, below or beside it that covers no ball (phone
## 2026-12-19, F11: "No bank at this aim" sat on the yellow 1), always on the table.
func _tag_spot(at: Vector2, size: Vector2, rpx: float, tl: Vector2, br: Vector2) -> Vector2:
	var clamp_in := func(p: Vector2) -> Vector2:
		return Vector2(clampf(p.x, tl.x + size.x / 2 + 4, br.x - size.x / 2 - 4), clampf(p.y, tl.y + 15 * CSS, br.y - 15 * CSS))
	var balls: Array = [cue] + objects
	var pts: Array = balls.filter(func(b): return b.get("active", true) != false).map(func(b): return cam.unproject_position(Vector3(b.x, Phys.R, b.y)))
	var free := func(p: Vector2) -> bool:
		var r := Rect2(p - size / 2, size).grow(rpx + 2)
		return not pts.any(func(q): return r.has_point(q))
	var step_y := size.y + 2 * rpx + 4
	var step_x := size.x / 2 + 2 * rpx + 4
	for k in [0, 1, 2, 3]:
		for off in ([Vector2.ZERO] if k == 0 else [Vector2(0, -step_y * k), Vector2(0, step_y * k), Vector2(-step_x * k, 0), Vector2(step_x * k, 0)]):
			var p: Vector2 = clamp_in.call(at + off)
			if free.call(p):
				return p
	return clamp_in.call(at)

## app syncPotRacks: potted balls beside the table in practice — 9-ball always, 8-ball / Red & Yellow on the
## Medium table (the full one has no room), never snooker. Your group on the left, the rest on the right.
func _sync_pot_racks() -> void:
	var show := mode == "practice" and game != "snooker" and (game == "nine" or _medium()) and not editing
	if not show:
		hud.pot_left.visible = false
		hud.pot_right.visible = false
		return
	var left := []
	var right := []
	var mine = match_state.get("groups", {}).get("human") if match_state.get("groups") is Dictionary else null
	for b in objects:
		if b.get("active", true) != false:
			continue
		var id := int(b.id)
		var grp = ("stripes" if id >= 9 else ("solids" if id <= 7 else null)) if Rules.eight_like(game) else null
		if grp != null and grp == mine:
			left.append(id)
		else:
			right.append(id)
	var tl := cam.unproject_position(Vector3(0, Phys.R, 0))
	var br := cam.unproject_position(Vector3(Phys.W, Phys.R, Phys.H))
	var fpx: float = (cam.unproject_position(Vector3(table.frame_w, Phys.R, 0)) - cam.unproject_position(Vector3(0, Phys.R, 0))).x
	var cy := (tl.y + br.y) / 2
	# medium table: in the free space beside the frame; full 9-ball table: on the frame wood
	var off := fpx + 30 if _medium() else fpx * 0.5
	hud.pot_left.set_balls(left, game, Vector2(tl.x - off, cy))
	hud.pot_right.set_balls(right, game, Vector2(br.x + off, cy))

# ---------------------------------------------------------------- online with a friend (app onOnline / processOnline /
# applyState / sendState / showRemoteAim / reconnect overlay / showOnlineResult). The shooter's phone is the referee:
# it sends the shot at the strike (with where its balls ended) and its rules state after; the other phone replays the
# shot, snaps to the shooter's table and takes the state. Zero trust: everything was checked in net_check.gd.
const NC := preload("res://core/net_check.gd")
const TURN_AWAY := 30.0
const GAME_AWAY := 90.0
const EMOTE_WIRE := [0, 1, 2, 3, 4, 8, 5, 6, 7, 9, 10, 13]   # hud EMOTES index -> emo:N (11/12 retired, never reuse; 13 = 😎)
const NET_TEXT := {"weak": "slow", "bad": "poor", "off": "lost"}
var online := {}
var on_queue: Array = []
var on_pending = null
var remote_shot := false
var state_v := 0
var awaiting_state := 0.0      # waiting (until this time) for their rules state after their shot
var awaiting_resync := 0.0     # after a reconnect: their state is welcome until this time
var local_verdict = null
var gone_at := 0.0
var their_rtt_at := 0.0
var ping_at := 0.0
var my_rtt := 0
var net_t := 0.0
var aim_t := 0.0
var last_aim := ""
var _rem_aim_active := false
var _rem_aim_angle := 0.0
var _rem_aim_power := 0.0
var _rem_aim_cue = null
var _remote_end_map: Dictionary = {}
var net_level := {"human": "", "cpu": ""}
var offline_since := 0.0
var last_contact := 0.0
var rematch = null
var rematch_until := 0.0
var recorded := false
var emote_at := 0.0
var remote_emote_at := 0.0
var rc_panel: PanelContainer
var rc_label: Label

func _now() -> float:
	return Time.get_ticks_msec() / 1000.0

## Net.toast lands in the message box while a game is open.
func net_toast(text: String) -> void:
	hud.toast(text)

func _ball_state(b: Dictionary) -> Dictionary:
	return {"id": int(b.id), "x": _wire(float(b.x), 0.01), "y": _wire(float(b.y), 0.01), "active": b.get("active", true) != false}

func _reset_online() -> void:
	last_contact = _now()
	state_v = 0
	gone_at = 0.0
	on_queue = []
	on_pending = null
	remote_shot = false
	awaiting_state = 0.0
	awaiting_resync = _now() + 10.0 if online.get("resumed", false) else 0.0
	local_verdict = null
	last_aim = ""
	_rem_aim_active = false
	_rem_aim_cue = null
	_remote_end_map = {}
	if _aborted_layer != null and is_instance_valid(_aborted_layer):
		_aborted_layer.queue_free()
	_aborted_layer = null
	if Net.coach_allowed:
		coach_net = "on"
		if ai != null:
			ai.badge()
	ping_at = 0.0
	their_rtt_at = 0.0
	recorded = false
	rematch = null
	rematch_until = 0.0
	if not online.get("resumed", false):
		Net.seq = 0
		Net.last_remote = -1
	online.resumed = false

func _build_reconnect_banner() -> void:
	rc_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.1, 0.08, 0.9)
	sb.set_corner_radius_all(26)
	sb.border_color = Color("#d9c498")
	sb.set_border_width_all(2)
	sb.content_margin_left = 36
	sb.content_margin_right = 36
	sb.content_margin_top = 16
	sb.content_margin_bottom = 16
	rc_panel.add_theme_stylebox_override("panel", sb)
	rc_label = UI.label("", 28, UI.TEXT, true)
	rc_label.autowrap_mode = TextServer.AUTOWRAP_OFF   # one line: "24 s" never splits (user 2026-12-11)
	rc_panel.add_child(rc_label)
	rc_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rc_panel.visible = false
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	layer.add_child(rc_panel)

func _banner(text: String) -> void:
	if text == "":
		rc_panel.visible = false
		return
	rc_label.text = text
	rc_panel.visible = true
	rc_panel.reset_size()
	var vp := get_viewport().get_visible_rect().size
	rc_panel.position = Vector2((vp.x - rc_panel.size.x) / 2, 110)

func _send_emote(i: int) -> void:
	var now := _now()
	if now - emote_at < 1.2:
		return
	emote_at = now
	hud.float_emote(i, false)
	if mode == "online" and not Net.room.is_empty():
		Net.send_move({"kind": "choice", "call": "emo:%d" % EMOTE_WIRE[i]})
	elif mode == "cpu" and not watching:
		_maybe_cpu_react([0, 1, 4, 6, 7, 11], 0.25, Vector2(1.1, 2.4))

func _maybe_cpu_react(pool: Array, chance: float, delay_range := Vector2(0.7, 1.8)) -> void:
	if mode != "cpu" or watching or demo or match_state.get("winner") != null:
		return
	if _cpu_react_used >= _cpu_react_budget or _cpu_react_pending or _now() < _cpu_react_next_at or pool.is_empty():
		return
	if randf() >= chance:
		return
	_cpu_react_pending = true
	var pick_i: int = int(pool[randi() % pool.size()])
	var delay_s := randf_range(delay_range.x, delay_range.y)
	var act := activity_id
	get_tree().create_timer(delay_s).timeout.connect(func():
		if not is_instance_valid(self) or _leaving or activity_id != act or mode != "cpu" or watching or demo or match_state.get("winner") != null:
			_cpu_react_pending = false
			return
		_cpu_react_pending = false
		_cpu_react_used += 1
		_cpu_react_shots_since = 0
		_cpu_react_next_at = _now() + randf_range(22.0, 42.0)
		hud.float_emote(pick_i, true))

func _set_net(who: String, level: String) -> void:
	if net_level[who] == level:
		return
	var was: String = net_level[who]
	net_level[who] = level
	if match_state.get("winner") != null or was == "":
		return
	var them: String = opponent.name
	if level == "good":
		hud.toast("Connection back to normal" if who == "human" else them + " is back to normal")
		return
	if who == "human":
		hud.toast("Offline · reconnecting…" if level == "off" else "Your connection is " + NET_TEXT[level])
	else:
		hud.toast(them + " is offline · waiting" if level == "off" else "%s's connection is %s" % [them, NET_TEXT[level]])

static func _level_for(ms: float) -> String:
	return "good" if ms < 300 else ("weak" if ms < 900 else "bad")

func _got_pong() -> void:
	last_contact = _now()
	if ping_at == 0:
		return
	my_rtt = int((_now() - ping_at) * 1000)
	ping_at = 0.0
	_set_net("human", _level_for(my_rtt))
	if match_state.get("winner") == null:
		Net.send_live({"kind": "net", "call": "rtt:%d" % mini(99999, my_rtt)})

func _peer_back() -> void:
	gone_at = 0.0

func _start_forfeit(from := -1.0) -> void:
	if gone_at > 0 or match_state.get("winner") != null:
		return
	gone_at = _now() if from < 0 else from

func _mark_resync() -> void:
	awaiting_resync = _now() + 15.0

## The other phone came back: anything sent into its dead connection may be lost, so send the table and rules again
## once our own shot has settled.
func _resync_peer(tries := 0) -> void:
	if not is_instance_valid(self) or _leaving or match_state.get("winner") != null:
		return
	if (playing or awaiting_state > 0) and tries < 40:
		get_tree().create_timer(0.25).timeout.connect(func():
			if is_instance_valid(self) and not _leaving:
				_resync_peer(tries + 1))
		return
	if coach_net == "on":
		Net.send_move({"kind": "choice", "call": "coach:yes"})
	_send_state(false)

func _send_state(bump := true) -> void:
	# the table that goes out is the one this phone keeps: the plain-rounded rack before the break (a resync) would
	# otherwise stay 1 bit off what the other phone reads (second review F3)
	_quantize_online_table()
	if bump:
		state_v += 1
	var m := {}
	for k in NC.STATE_FIELDS:
		if match_state.has(k):
			m[k] = NC.encode_foul(match_state[k]) if k == "foul" else match_state[k]
	var st = NC.clean_state(m)
	var d := {"kind": "state", "end": [_ball_state(cue)] + objects.map(_ball_state)}
	if st != null:
		st.v = state_v
		d.m = st
	Net.send_move(d)

## Our shot is theirs to replay: if the phones ever disagree, the shooter's table wins.
func _snap_to_theirs() -> void:
	var theirs = on_pending.get("end") if on_pending != null else null
	on_pending = null
	if theirs == null:
		return
	for r in theirs:
		var mine = cue if int(r.id) == 0 else null
		if mine == null:
			for o in objects:
				if int(o.id) == int(r.id):
					mine = o
		if mine != null and mine.get("active", true) != false and r.active and Vector2(mine.x - r.x, mine.y - r.y).length() > .5:
			mine.x = float(r.x)
			mine.y = float(r.y)

## Ball in hand: their cue ball only on a legal free spot.
func _legal_remote_cue(c):
	if c == null:
		return null
	var R: float = Phys.R
	var p := {"x": clampf(float(c.x), R, Phys.W - R), "y": clampf(float(c.y), R, Phys.H - R)}
	if match_state.get("placement") == "head" and p.x > Phys.W / 4 + 0.05:
		return null
	if game == "snooker" and match_state.get("placement") == "D" and not Rules.in_d(p):
		return null
	for b in _active():
		if Vector2(b.x - p.x, b.y - p.y).length() <= 2 * R - .01:
			return null
	return p

# ---------------------------------------------------------------- COACH in friend games (request / Allow / Decline)
## Online, COACH is on only when both agree (user 2026-12-12): one asks, the friend allows or declines. Until then
## (and after a decline) BANK and TCP stay; once allowed COACH takes their place for both, each using their own
## COACH shots. Wire: choice "coach:ask" / "coach:yes" / "coach:no". Kept for the room (rematches too).
var coach_net := "off"        # off | asked (we asked) | asked_me (card showing) | on | declined
var coach_ask_at := -100.0
var _coach_card: CanvasLayer = null
const COACH_ASK_WAIT := 25.0
const COACH_ASK_AGAIN := 45.0

func _coach_ask() -> void:
	var them: String = opponent.name
	var now := _now()
	if coach_net == "asked":
		hud.toast("Waiting for %s to answer…" % them)
		return
	if coach_net == "asked_me":
		return
	if coach_net == "declined" and now - coach_ask_at < COACH_ASK_AGAIN:
		hud.toast("%s declined COACH · ask again in %d s" % [them, ceili(COACH_ASK_AGAIN - (now - coach_ask_at))])
		return
	coach_net = "asked"
	coach_ask_at = now
	Net.send_move({"kind": "choice", "call": "coach:ask"})
	hud.toast("Asked %s to allow COACH…" % them)
	ai.badge()
	get_tree().create_timer(COACH_ASK_WAIT).timeout.connect(func():
		if is_instance_valid(self) and coach_net == "asked" and coach_ask_at == now:
			coach_net = "off"
			ai.badge()
			hud.toast("No answer from %s · BANK and TCP stay" % them))

func _coach_answer_in(what: String) -> void:
	var them: String = opponent.name
	match what:
		"ask":
			if coach_net == "on" or coach_net == "asked":   # both asked at once = both said yes
				Net.send_move({"kind": "choice", "call": "coach:yes"})
				_coach_set_on("COACH is on for both of you")
			elif coach_net != "asked_me":
				coach_net = "asked_me"
				_coach_card_show()
		"yes":
			if coach_net != "on":
				_coach_set_on("%s allowed COACH · you can both use it now" % them)
		"no":
			if coach_net == "asked":
				coach_net = "declined"
				ai.badge()
				hud.toast("%s declined COACH · BANK stays" % them)

func _coach_set_on(note: String) -> void:
	coach_net = "on"
	Net.coach_allowed = true
	Net.save_progress()
	_coach_card_close()
	_sync_hud()
	ai.badge()
	hud.toast(note)

func _coach_reply(yes: bool) -> void:
	if coach_net != "asked_me":
		return
	Net.send_move({"kind": "choice", "call": "coach:yes" if yes else "coach:no"})
	if yes:
		_coach_set_on("COACH is on for both of you")
	else:
		coach_net = "off"
		_coach_card_close()
		ai.badge()
		hud.toast("You declined COACH · BANK and TCP stay")

## Not a pop-up: the table keeps running (their shot, the clock) while you decide; no answer in 20 s = Decline.
func _coach_card_show() -> void:
	_coach_card_close()
	var layer := CanvasLayer.new()
	layer.layer = 9
	add_child(layer)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	box.add_child(UI.label("%s wants to use COACH" % opponent.name, 30, UI.TEXT))
	var sub := UI.label("COACH plans shots for both of you, in place of BANK and TCP.", 20, UI.MUTED, false)
	box.add_child(sub)
	var allow := UI.button("Allow", "go", 26, 200)
	var decline := UI.button("Decline", "dark", 26, 200)
	allow.pressed.connect(func(): _coach_reply(true))
	decline.pressed.connect(func(): _coach_reply(false))
	box.add_child(UI.row([decline, allow], 18))
	var card := UI.shell(box, Color("#173f31"), 26, 30, 20)
	layer.add_child(card)
	card.reset_size()
	card.position = Vector2((get_viewport().get_visible_rect().size.x - card.size.x) / 2, 118)
	_coach_card = layer
	var shown := _coach_card
	get_tree().create_timer(20.0).timeout.connect(func():
		if is_instance_valid(self) and _coach_card == shown and coach_net == "asked_me":
			_coach_reply(false))

func _coach_card_close() -> void:
	if _coach_card != null and is_instance_valid(_coach_card):
		_coach_card.queue_free()
	_coach_card = null

func _show_remote_aim(d: Dictionary) -> void:
	if match_state.get("winner") != null or match_state.get("turn") != "cpu" or playing or not on_queue.is_empty():
		return
	var target_a := float(d.angle)
	var target_p := float(d.power)
	if not _rem_aim_active:
		angle = target_a
		power = target_p
	_rem_aim_angle = target_a
	_rem_aim_power = target_p
	_rem_aim_active = true
	var was_pulling := charging
	charging = d.get("call") == "pull"
	if charging and not was_pulling:
		pull_finish = null   # a new pull: never the last pull's finish, even on the same aim (second review R49-4)
	if d.has("top"):
		top = float(d.top)
	if d.has("side"):
		side = float(d.side)
	if match_state.get("ballInHand", false):
		var p = _legal_remote_cue(d.get("cue"))
		if p != null:
			_rem_aim_cue = p
	else:
		_rem_aim_cue = null
	_place_cue_stick()
	_schedule()

func _step_remote_aim(dt: float) -> void:
	if not _rem_aim_active or playing or match_state.get("winner") != null:
		return
	var k := clampf(dt * 18.0, 0.0, 1.0)
	var da := Guide.wrap_angle(_rem_aim_angle - angle)
	var changed := false
	if absf(da) > 0.02:
		angle = Guide.wrap_angle(angle + da * k)
		changed = true
	else:
		angle = _rem_aim_angle
	if absf(_rem_aim_power - power) > 0.1:
		power = lerpf(power, _rem_aim_power, k)
		changed = true
	else:
		power = _rem_aim_power
	if _rem_aim_cue != null and match_state.get("ballInHand", false):
		var dx: float = float(_rem_aim_cue.x) - float(cue.x)
		var dy: float = float(_rem_aim_cue.y) - float(cue.y)
		if absf(dx) > 0.02 or absf(dy) > 0.02:
			cue.x = float(cue.x) + dx * k
			cue.y = float(cue.y) + dy * k
			table.set_ball(cue)
			changed = true
		else:
			cue.x = float(_rem_aim_cue.x)
			cue.y = float(_rem_aim_cue.y)
			table.set_ball(cue)
	if changed:
		_place_cue_stick()
		_schedule()

func _process_online() -> void:
	var now := _now()
	while not on_queue.is_empty():
		if playing or _paused() or mode != "online":
			return
		var d: Dictionary = on_queue.pop_front()
		if match_state.get("winner") != null and d.kind != "state":
			continue
		if int(d.n) <= Net.last_remote:
			continue
		if d.kind == "state":
			var m_chk = NC.clean_state(d.get("m"))
			var sw_chk = NC.swap_sides(m_chk) if m_chk != null else null
			var is_win: bool = sw_chk != null and sw_chk.get("winner") != null
			var v_chk: int = int(m_chk.get("v", state_v + 1)) if m_chk != null else -1
			var is_timeout: bool = m_chk != null and str(m_chk.get("foul", "")) == "time_expired"
			if not is_win and awaiting_state == 0 and awaiting_resync == 0 and match_state.get("turn") != "cpu":
				continue
			# Hold a newer state briefly when the opponent's shot packet may still be in flight out-of-order,
			# so the live shot animation plays instead of jumping straight to final resting balls.
			if not is_win and not is_timeout and awaiting_state == 0 and awaiting_resync == 0 and match_state.get("turn") == "cpu" and v_chk > state_v and int(d.n) > Net.last_remote + 1:
				var rx_s := float(d.get("_rx", now))
				d["_rx"] = rx_s
				if now - rx_s < 0.75:
					on_queue.push_front(d)
					return
			Net.last_remote = int(d.n)
			_apply_state(d)
			continue
		if match_state.get("turn") != "cpu":
			# If an earlier state packet in the queue hands the turn to cpu, apply it first instead of dropping their live shot.
			if d.kind == "shot":
				var si := -1
				for idx in on_queue.size():
					if on_queue[idx].get("kind") == "state" and int(on_queue[idx].get("n", 0)) < int(d.n):
						si = idx
						break
				if si >= 0:
					var st_pkt: Dictionary = on_queue.pop_at(si)
					_apply_state(st_pkt)
					if match_state.get("turn") == "cpu" and match_state.get("winner") == null:
						on_queue.push_front(d)
						continue
				# Otherwise wait briefly for the preceding state packet handing over the turn (prevents skipped shot / jump).
				var rx_sh := float(d.get("_rx", now))
				d["_rx"] = rx_sh
				if now - rx_sh < 1.2:
					on_queue.push_front(d)
					return
			continue   # not their turn: ignore
		Net.last_remote = int(d.n)
		if d.kind == "choice" and d.get("call") == "timeout":
			_apply_timeout(true)
			return
		if d.kind == "choice" and d.get("call") in ["play", "return", "restore"]:
			_rule_decision(d.call, true)
			continue
		if d.kind != "shot":
			continue
		_rem_aim_active = false
		_rem_aim_cue = null
		if d.get("cue") != null and match_state.get("ballInHand", false):
			var p = _legal_remote_cue(d.get("cue"))
			if p != null:
				cue = {"x": p.x, "y": p.y, "id": 0, "active": true}
				table.set_ball(cue)
		if game == "nine" and match_state.get("pushOutAvailable", false):
			match_state.pushOut = d.get("call", "") == "push"
		if game == "snooker" and str(d.get("call", "")) != "":
			var parts: PackedStringArray = str(d.call).split(":")
			if parts.size() == 2 and parts[1].is_valid_int():
				var id := parts[1].to_int()
				if _active().any(func(b): return int(b.id) == id):
					if parts[0] == "nom" and match_state.get("phase") == "colour" and id >= 16:
						match_state.nomination = id
					if parts[0] == "free" and match_state.get("freeBallAvailable", false) and not (id in Rules.legal_targets(match_state, objects)):
						match_state.freeBall = id
		angle = float(d.angle)
		power = float(d.power)
		top = float(d.get("top", 0.0))
		side = float(d.get("side", 0.0))
		charging = false
		on_pending = d
		remote_shot = true
		Net.save_progress()
		_execute_shot()
		if not playing:
			remote_shot = false
		return

## Their rules state after their shot (or a resync). Unsolicited frames and forged wins are refused.
func _apply_state(d: Dictionary) -> void:
	var m = NC.clean_state(d.get("m"))
	if m == null or not ["turn", "breaker", "breaking", "ballInHand", "winner", "groups"].all(func(k): return m.has(k)):
		return
	var sw := NC.swap_sides(m)
	var v: int = int(m.v) if m.has("v") else state_v + 1
	var win_resync: bool = sw.get("winner") != null and awaiting_resync > _now()
	var why := ""
	if not win_resync and awaiting_state == 0 and awaiting_resync == 0 and match_state.get("turn") != "cpu":
		why = "my turn, not waiting"
	elif sw.get("winner") == "cpu" and match_state.get("winner") != "cpu" and (local_verdict == null or local_verdict.get("winner") != "cpu") and not win_resync and not _forfeit_due():
		why = "their win not confirmed"
	elif match_state.get("winner") != null and sw.get("winner") == null:
		why = "frame already over"   # a win shown at once is never taken back by a late state
	elif v < state_v:
		why = "older"
	elif v == state_v and not win_resync and (online.get("role") == "host" or (sw.get("turn") == match_state.get("turn") and sw.get("winner") == match_state.get("winner"))):
		why = "same"
	Net._log("state in v=%d mine=%d turn=%s->%s groups=%s->%s wait=%.0f resync=%.0f %s" % [v, state_v, match_state.get("turn"), sw.get("turn"),
		str(match_state.get("groups")), str(sw.get("groups")), awaiting_state, awaiting_resync, ("IGNORED " + why) if why != "" else "applied"])
	if why != "":
		return
	# their win decided while we were away (we never saw it happen): say so, or the loss comes as a surprise
	var by_forfeit: bool = sw.get("winner") == "cpu" and match_state.get("winner") != "cpu" and (local_verdict == null or local_verdict.get("winner") != "cpu")
	sw.erase("v")
	if sw.get("foul") != null:
		sw.foul = NC.decode_foul(sw.foul)
	state_v = v
	awaiting_state = 0.0
	awaiting_resync = 0.0
	local_verdict = null
	_rem_aim_active = false
	_rem_aim_cue = null
	_remote_end_map = {}
	if _aborted_layer != null and is_instance_valid(_aborted_layer):
		_aborted_layer.queue_free()
	_aborted_layer = null
	if Net.coach_allowed:
		coach_net = "on"
		if ai != null:
			ai.badge()
	var R: float = Phys.R
	for r in d.get("end", []):
		# a ball resting in a pocket's jaws lies past the cushion line (up to ~2 units): kept where their phone has it.
		# Clamped to the cushions, it sat elsewhere on this phone only and later shots near it played out differently
		# (round 44: the "sudden change" after a friend's shot; second review B1)
		var cx := clampf(float(r.x), -R * 3, Phys.W + R * 3)
		var cy := clampf(float(r.y), -R * 3, Phys.H + R * 3)
		if int(r.id) == 0:
			if r.active:
				cue = {"x": cx, "y": cy, "id": 0, "active": true}
			continue
		for o in objects:
			if int(o.id) == int(r.id):
				o.x = cx
				o.y = cy
				o.active = r.active
	var had = match_state.get("winner")
	var my_foul = match_state.get("foul") if match_state.get("ballInHand", false) else null
	match_state.merge(sw, true)
	# both phones replay the shot; the short network codes drop the foul sentence, so keep ours when both agree
	if not match_state.get("foul") and my_foul and match_state.get("ballInHand", false) and match_state.get("winner") == null:
		match_state.foul = my_foul
	var them: String = opponent.name
	if match_state.get("winner") != null:
		match_state.message = ("While you were away, the frame went to %s" % them) if by_forfeit else ("You win!" if match_state.winner == "human" else them + " wins.")
		playing = false
		remote_shot = false
		on_queue.clear()
		if ai != null:
			ai.armed = false
			ai.set_on(false)
	else:
		match_state.message = ("Foul: %s. " % match_state.foul if match_state.get("foul") else "") + ("Your" if match_state.turn == "human" else them + "'s") + " turn" + (" — ball in hand" if match_state.get("ballInHand", false) else "") + "."
	clock_left = 0.0
	clock_turn = null
	_sync_clock()
	_place_balls()
	_sync_hud()
	_schedule()
	hud.toast(short_text(str(match_state.message)))
	if match_state.get("winner") != null and had == null:
		if by_forfeit:
			_metrics_end("", "forfeit")   # the frame went to them while we were away: a loss by forfeit (F67-7)
		_close_modal()
		_show_result.call_deferred()

## Messages for this game from net.gd (app onOnline, game part).
func _on_net(m: Dictionary) -> void:
	if mode != "online":
		return
	if str(m.get("t")) != "move" or str(m.get("d", {}).get("kind", "")) not in ["aim", "net"]:
		var md = m.get("d")
		Net._log("game msg %s %s %s n=%s" % [m.get("t"), str(md.get("kind", "")) if md is Dictionary else "", str(md.get("call", "")) if md is Dictionary else "",
			str(md.get("n", "")) if md is Dictionary else ""])
	var them: String = opponent.name
	match m.t:
		"move":
			var d: Dictionary = m.d
			var call := str(d.get("call", ""))
			if d.kind == "choice" and call.begins_with("char:"):
				var c := call.substr(5)
				peer_char = FO.peer_char_after(peer_char, c)   # the friend's own face-off character (app onlinePeerChar)
				return
			if d.kind == "choice" and call in ["rules:push", "rules:push-ok"]:
				# Snooker push stroke (a foul since v1.1): an online match calls it only once both phones have said
				# they do, so an older phone (which ignores these) and this one never judge a shot differently.
				match_state.erase("noPush")
				if before_match is Dictionary:
					before_match.erase("noPush")   # a shot in play ends from this copy (it would bring the flag back)
				if not Net.push_rule:
					Net.push_rule = true
					Net.save_progress()
				if call == "rules:push":
					Net.send_move({"kind": "choice", "call": "rules:push-ok"})
				return
			if d.kind == "choice" and call == "aborted":
				if match_state.get("winner") == null:
					playing = false
					awaiting_state = 0.0
					match_state.winner = "aborted"
					match_state.message = "Connection lost · match ended"
					_sync_hud()
					_show_online_aborted(str(match_state.message))
				return
			if d.kind == "choice" and call.begins_with("coach:"):
				_coach_answer_in(call.substr(6))
				return
			if d.kind == "choice" and call.begins_with("emo:"):
				var w := call.substr(4)
				if w.is_valid_int() and EMOTE_WIRE.has(w.to_int()) and _now() - remote_emote_at >= 1.0:
					remote_emote_at = _now()
					hud.float_emote(EMOTE_WIRE.find(w.to_int()), true)
				return
			if d.kind == "choice" and call == "sync":
				if match_state.get("winner") == "aborted":
					Net.send_move({"kind": "choice", "call": "aborted"})
				elif match_state.get("winner") != null:
					_send_state(false)
				else:
					_resync_peer()
				return
			if d.kind == "choice" and call == "rematch":
				if rematch != null:
					rematch.theirs = true
					if rematch.mine:
						_start_rematch()
					else:
						_result_line(them + " wants to play again · tap Play again")
				return
			if d.kind == "aim":
				_show_remote_aim(d)
				return
			if d.kind == "net":
				their_rtt_at = _now()
				_set_net("cpu", _level_for(call.substr(4).to_float()))
				_peer_back()
				return
			if match_state.get("winner") == null or d.kind == "state":
				d["_rx"] = _now()
				on_queue.append(d)
				on_queue.sort_custom(func(a, b): return int(a.get("n", 0)) < int(b.get("n", 0)))
		"left":
			Net.lost(them + " left the game." if match_state.get("winner") == null else "Your friend left.", "human")
		"resumed":
			their_rtt_at = _now()
			if m.here:
				_peer_back()
			else:
				_start_forfeit()
			if match_state.get("winner") == null:
				_mark_resync()
				hud.toast("Reconnected." if m.here else "Reconnected · waiting for " + them)
				if m.here:
					_resync_peer()
				elif coach_net == "on":
					Net.send_move({"kind": "choice", "call": "coach:yes"})
			elif m.here:
				if match_state.get("winner") == "aborted":
					Net.send_move({"kind": "choice", "call": "aborted"})
				else:
					_send_state(false)   # decided while they were away (forfeit): tell them, or they wait on a game that is over
		"away":
			_set_net("cpu", "off")
			if match_state.get("winner") == null:
				hud.toast(them + " is offline")
				_start_forfeit()
		"back":
			_set_net("cpu", "good")
			_peer_back()
			their_rtt_at = _now()
			if match_state.get("winner") == null:
				# Do NOT grant win_resync when the opponent reconnects (prevents 1s reconnect forged-win exploit).
				hud.toast(them + " is back.")
				_resync_peer()
			else:
				if match_state.get("winner") == "aborted":
					Net.send_move({"kind": "choice", "call": "aborted"})
				else:
					_send_state(false)   # same: the final result for a phone that comes back after the game was decided
		"error":
			if m.e == "gone":
				Net.lost("The game code expired. The match result could not be confirmed.")
		"_lost":
			if match_state.get("winner") == null:
				hud.toast("Connection lost. Reconnecting…")
		"_ended":
			# the room is gone: a running frame goes to the one still here (or ends), a finished one just says so
			if rematch != null:
				rematch = null
				_result_line(str(m.message))
			if match_state.get("winner") == null:
				playing = false
				if m.winner != null:
					match_state.winner = m.winner
					match_state.message = str(m.message)
					_sync_hud()
					# the friend left mid-frame: a win, but by forfeit, so not a first finished match (second review F67-7)
					_metrics_end("", "forfeit")
					_show_result()
				else:
					hud.toast(str(m.message))
					Net.duel_live = false
					App.to_menu()

## Every frame (also while a pop-up is open): their moves, our aim for their screen, the link check, the away clock.
func _online_tick(dt: float) -> void:
	var now := _now()
	if awaiting_state > 0 and now >= awaiting_state:
		awaiting_state = 0.0
	if awaiting_resync > 0 and now >= awaiting_resync:
		awaiting_resync = 0.0
	if rematch != null and now >= rematch_until:
		rematch = null
		Net.end_online()
		_result_line("The room has closed.")
	if not playing and not _paused():
		_process_online()
	if match_state.get("winner") != null or Net.room.is_empty():
		_banner("")
		return
	# our aim, for their screen (live only, ~16.6 Hz so aiming & cue-ball placement look real-time)
	aim_t += dt
	if aim_t >= 0.06:
		aim_t = 0.0
		if not playing and match_state.get("turn") == "human" and Net.connected():
			var k := "%.2f,%d,%d,%d,%s,%.2f,%.2f" % [angle, roundi(cue.x * 4), roundi(cue.y * 4), roundi(power), charging, top, side]
			if k != last_aim:
				last_aim = k
				var d := {"kind": "aim", "angle": snappedf(angle, 0.0001), "power": roundi(power), "top": snappedf(top, 0.01), "side": snappedf(side, 0.01),
					"cue": {"x": snappedf(cue.x, 0.01), "y": snappedf(cue.y, 0.01)}}
				if charging:
					d.call = "pull"
				Net.send_live(d)
	# connection quality (6 s): our ping, and theirs from their rtt reports
	net_t += dt
	if net_t >= 6.0:
		net_t = 0.0
		if not Net.connected():
			_set_net("human", "off")
			ping_at = 0.0   # a ping lost with the old link must not condemn the next one (it closed a fresh link)
		elif ping_at > 0 and now - ping_at > 12.0:
			_set_net("human", "off")
			ping_at = 0.0
			Net.close_link()   # dead link: reconnect
		else:
			if ping_at > 0 and now - ping_at > 3.5:
				_set_net("human", "bad")
			if ping_at == 0:
				ping_at = now
				Net.send({"a": "ping"})
			if their_rtt_at > 0 and now - their_rtt_at > 18.0 and net_level.cpu != "off":
				_set_net("cpu", "bad")
	# reconnecting screen: ours (turn held 30 s, game 90 s), or a banner while theirs is down
	var me_down: bool = not Net.connected() or net_level.human == "off"
	if me_down:
		if offline_since == 0:
			offline_since = last_contact if last_contact > 0 and now - last_contact < 20.0 else now
		var el := now - offline_since
		var turn_left := ceili(TURN_AWAY - el)
		var game_left := maxi(0, ceili(GAME_AWAY - el))
		_banner("Reconnecting… Your game is saved and your turn is held for %d s." % turn_left if turn_left > 0 else (
			"Still getting you back in · your turn has passed, the game is held for %d s." % game_left if game_left > 0 else "Still trying to get you back in…"))
		return
	if offline_since > 0:
		away_for = now - offline_since   # how long we were cut off: a forfeit win from them is only real after GAME_AWAY
	offline_since = 0.0
	last_contact = now
	if gone_at == 0 and their_rtt_at > 0 and now - their_rtt_at > 15.0:
		_set_net("cpu", "off")
		_start_forfeit(their_rtt_at)
	if gone_at > 0:
		var el := now - gone_at
		if el >= GAME_AWAY:
			_banner("")
			_end_disconnected_match()
			return
		# away past 30 s: whenever it is their turn, take it (ball in hand to us)
		if el >= TURN_AWAY and match_state.get("turn") == "cpu" and not playing and awaiting_state == 0 and on_queue.is_empty():
			_apply_timeout(false, true)
			hud.toast(opponent.name + " lost their turn")
		var turn_left := ceili(TURN_AWAY - el)
		var game_left := ceili(GAME_AWAY - el)
		_banner("%s is reconnecting… %d s" % [opponent.name, turn_left] if turn_left > 0 else "%s lost their turn · %d s left" % [opponent.name, game_left])
		return
	_banner("")

## We were cut off long enough for the other phone to award itself the frame (GAME_AWAY, 10 s allowed for the
## clocks of the two phones): their win then needs no replay of ours, there was nothing to replay.
var away_for := 0.0
func _forfeit_due() -> bool:
	return maxf(away_for, (_now() - offline_since) if offline_since > 0 else 0.0) >= GAME_AWAY - 10.0

var _aborted_layer: CanvasLayer = null

func _end_disconnected_match() -> void:
	playing = false
	awaiting_state = 0.0
	match_state.winner = "aborted"
	match_state.message = "%s disconnected · match ended" % opponent.name
	Net.send_move({"kind": "choice", "call": "aborted"})
	_sync_hud()
	_show_online_aborted(str(match_state.message))

## Neutral end card when a friend disconnects past reconnect timeout (no win/loss/streak/head-to-head awarded).
func _show_online_aborted(reason: String) -> void:
	_metrics_end()   # winner "aborted": the frame ends as aborted
	Net.finish_soon()
	rematch = null
	_close_modal()
	_coach_card_close()
	if ai != null:
		ai.armed = false
		ai.set_on(false)
	if not recorded_ad:
		recorded_ad = true
		Shop.end_session()
	if _aborted_layer != null and is_instance_valid(_aborted_layer):
		return
	if _result_popup != null and _result_popup is Node and is_instance_valid(_result_popup):
		_result_popup.get_parent().queue_free()
	_result_popup = null
	var host := Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	layer.add_child(host)
	_aborted_layer = layer
	var pop := UI.popup(host, "Match ended", 860, func():
		_result_left = true
		Net.end_online()
		App.to_menu())
	pop.box.add_theme_constant_override("separation", 18)
	var sub := UI.label(reason, 28, UI.TEXT, false)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pop.box.add_child(sub)
	pop.box.add_child(UI.label("No win or loss was recorded.", 22, UI.MUTED, false))
	pop.box.add_child(UI.divider())
	var home_btn := UI.button("Back to menu", "go", 30, 320)
	home_btn.pressed.connect(func():
		_result_left = true
		Net.end_online()
		App.to_menu())
	pop.box.add_child(UI.row([home_btn]))

func _award_forfeit() -> void:
	_end_disconnected_match()

func _result_line(t: String) -> void:
	if _result_popup != null and is_instance_valid(_result_popup):
		_result_popup.set_line(t)

## app showOnlineResult: the card with head to head; Play again asks the friend for a new frame in the same room.
func _show_online_result() -> void:
	var won: bool = match_state.get("winner") == "human"
	var them: String = opponent.name
	var me := App.profile_name if App.profile_name != "You" else "You"
	Net.finish_soon()
	rematch = {"mine": false, "theirs": false}
	rematch_until = _now() + 120.0
	var rec := {}
	if not recorded:
		recorded = true
		rec = Net.record(them, won)
		App.record_result(won, activity_id)   # app showOnlineResult: online frames count for streaks too
	else:
		rec = Net.record_of(them)
	var detail: String = Rules.GAME_NAMES[game] + " · online"
	if game == "snooker" and match_state.get("scores") is Dictionary:
		detail += " · %d – %d" % [int(match_state.scores.get("human", 0)), int(match_state.scores.get("cpu", 0))]
	var msg := str(match_state.get("message", ""))
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	_result_popup = RESULT.open(layer, {won = won, title = "You win the frame!" if won else them + " wins the frame", detail = detail,
		avatar = App.profile_avatar if won else str(opponent.get("avatar", "p0")),
		reward = "Head to head: %s %d – %d %s" % [me, int(rec.get("me", 0)), int(rec.get("them", 0)), them] if not rec.is_empty() else "",
		line = msg if "left the game" in msg or "you were away" in msg else ""})
	if not recorded_ad:
		recorded_ad = true
		Shop.finish_match()   # app eco.finishFriendGame
		Shop.end_session()
	# leaving to the menu may show a due between-games ad; Play again never waits on one (the friend is waiting)
	_result_popup.home.connect(func():
		_result_left = true
		rematch = null
		Net.end_online()
		Shop.between_games("match", App.to_menu))
	_result_popup.again.connect(func():
		_result_left = true
		if rematch != null and not Net.room.is_empty():
			rematch.mine = true
			Net.send_move({"kind": "choice", "call": "rematch"})
			if rematch.theirs:
				_start_rematch()
			else:
				_result_line("Waiting for %s to tap Play again…" % them)
			return
		Net.end_online()
		App.to_menu())
	if won:
		Sfx.win_fanfare()
		App.buzz(35)
		_rating_after_win()

func _start_rematch() -> void:
	rematch = null
	if Net.room.is_empty():
		return
	if _result_popup != null and is_instance_valid(_result_popup):
		_result_popup.get_parent().queue_free()
	_result_popup = null
	online.frame = int(online.get("frame", 0)) + 1
	Net.frame = online.frame
	Net.frame_passes = {}   # a new frame: BANK / TCP take a pass again
	Net.frame_coach = 0     # and COACH shots are per frame
	new_game(game, "online", difficulty)
	hud.toast("New frame · your break" if match_state.get("turn") == "human" else "New frame · %s breaks" % opponent.name)
	Net.save_progress()
