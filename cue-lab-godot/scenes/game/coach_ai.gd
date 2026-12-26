extends RefCounted
## COACH on the game screen (port of the coach build's app.mjs COACH block, 9–10 Dec 2026).
## A guide, never an autopilot: it shows a human, repeatable shot (gold marks) and each mark turns green once the
## player's own aim, spin and power match it. It plans in time slices on the main thread (core/coach.gd), so the shot
## clock never stops: its thinking time is the player's own time, and the card says when it is thinking. While it is
## on, the normal white finish spot is hidden; it returns the moment COACH is turned off.
## Green rule (user, 9 Dec): the exact aim + spin + pace must pot, hold at ±0.1° aim and ±2 % pace, and the white must
## hit COACH's ball first; the white's finish ring turns green only when the white really stops inside it.

const GOLD := Color("#ffd76a")
const GREEN := Color("#7be08f")
const RED := Color("#ff6b5b")
const FREE_PER_DAY := 3
## No reward ad to show (no fill, consent not given yet, iPhone with limited ads): COACH still helps, a free shot at a
## time, this many a day (owner 2026-12-20: a friend tapped COACH all frame and only saw "No ad is ready").
const NO_AD_PER_DAY := 3

var G: Node                    # the game (scenes/game/game.gd)
var on := false
var busy := false
var fine_state := ""   # the last plan's fine pass: "ready", "cut off" (fine_wait_over), or "" (no fine pass) (tests, log)
var plan = null                # the plan shown (core/coach.gd result) or null while thinking
var plan_for := ""             # table key the plan was made for
var job := 0
var _engine: Coach = null      # the plan being made (stopped when no longer wanted)
var _polish: Coach = null
const ESTIMATED := Color(1, 1, 1, .55)   # table numbers COACH has not simulated yet (an estimated order)
var _shown_route: Array = []   # route ([1, 2] ball ids) of the plan shown when the last shot was played
var _shown_finish = null        # where that plan said the white would stop ({x, y}), or null
var _shown_seq := -1            # G.shots of that shot: the "2" only counts for the very next shot (second review R2-11)
## The card waits for the fine (careful) plan before it shows a shot (owner 2026-12-19, "careful check": on the phone the
## old 3 s wait cut the fine plan off on every 8-ball plan, so the shot shown was the quick one). Two limits only, so the
## card can never hang and the player always has time to play: FINE_CAP s in all, and the wait ends once the shot clock
## is down to CLOCK_KEEP s (the shot clock itself is 45 s now, owner 2026-12-19). COACH asked late (an online reward
## ad, COACH turned on mid-turn) still gets the old FINE_FLOOR s for its fine plan, unless the clock is at CLOCK_LAST
## (second review: below 25 s it got none at all).
const FINE_CAP := 20.0
const CLOCK_KEEP := 25.0
const FINE_FLOOR := 3.0
const CLOCK_LAST := 10.0

## Whether the card stops waiting for the fine plan: after `waited` s, with `clock` s on the shot clock (0: no clock).
static func fine_wait_over(waited: float, clock: float) -> bool:
	return waited >= FINE_CAP or (clock > 0.0 and clock <= CLOCK_KEEP and (waited >= FINE_FLOOR or clock <= CLOCK_LAST))
var _cache := {"k": ""}
var verify_sims := 0   # shots simulated by the live green check (tests count them)
var _verify_ms := -100000
const VERIFY_PACE_MS := 28   # as the snooker aim preview: a 22-ball check costs 8-16 ms on a phone

var stale := false   # the colour on screen is the last check's, not this aim's: the game redraws once the pace allows
## Green means the shot as the player will really strike it pots, with room to spare: the same pot also has to drop
## a hair either side of the aim, and (pulling) a touch softer and firmer. A pot that only drops at one exact angle
## or pace stayed green and then missed on the release (owner 2026-12-23: "green on shots that won't enter").
const AIM_MARGIN := 0.05     # degrees either side of the aim
const POWER_MARGIN := 1.5    # power points either side while pulling
const RAIL_PACE := 2.0       # power points either side a ball against the cushion must drop at before the pull
const RAIL_PACES := [-1.0, 1.0, -2.0, 2.0]
const HELD_POWER := 1.0      # a paced pull holds its green this far: the tries sit on a half-point grid, at least 1.0 away

## Snooker while dragging: one check per VERIFY_PACE_MS, the last answer in between. When the finger then stays
## still, the game redraws the guide as soon as the pace allows (stale), so within a frame or two the colour is
## the one for the aim held; lifting the finger is never paced. Other games: every frame.
## A pull is paced the same way (first review R49-1: a green check costs up to 5 sims and the power moves every frame).
func _paced() -> bool:
	var aiming: bool = G.drag is String and G.drag == "aim"
	var rail := _rail_pot()
	return ((G.game == "snooker" and (aiming or G.charging)) or (aiming and rail)) and not (G.charging and rail) and _cache.k != "" and Time.get_ticks_msec() - _verify_ms < VERIFY_PACE_MS

## A pot of a ball against the cushion: before the pull its green check runs up to 7 sims (the pace tries, round 57),
## so in every game it is paced like snooker's while the aim moves (2026-12-24: up to twice an open pot's check). Not
## while pulling: there it costs what any pot's does, and a held green could cover a pace between the checked ones
## where the ball rattles, the very pace the stroke is played at (first review R58-1), even with the aim drag left set
## by a finger lift a pop-up swallowed (second review F58-1). In snooker too (2026-12-24 probe: 65 of 4820 held pull
## greens on a red against the cushion were paces the stroke misses, 5 of 18 pots had one; a fresh check, none)
func _rail_pot() -> bool:
	return plan != null and plan.get("kind") == "pot" and plan.get("pot") != null and Coach.near_rail(G.objects, int(plan.pot))

## True once when a paced answer is due again: the flag is consumed, so the guide is redrawn once, not every frame
## (second review R49-2: a cache hit or a new table left it set and the guide redrew every frame).
func pace_over() -> bool:
	if stale and not _paced():
		stale = false
		return true
	return false

func _count_verify() -> void:
	verify_sims += 1
	stale = false
var _sync_at := 0.0
var _fb_cache := {"k": "", "path": [], "ghost": null}
var _away_cache := {"k": "", "path": []}   # the play-away's white path (snooker touching ball), per plan and aim
var assistance: RefCounted
var pending_review = null

func _init(game: Node) -> void:
	G = game
	assistance = preload("res://scenes/game/coach_assistance.gd").new(G)

# ---------------------------------------------------------------- allowance (memory: 3 free a day, Pro unlimited)
static func _today() -> String:
	var d := Time.get_date_dict_from_system()
	return "%d-%d-%d" % [d.year, d.month, d.day]

## Paid COACH / Pro ownership (used for offline Practice COACH access and unlimited online use).
static func paid_unlimited() -> bool:
	return Shop.has("coach") or Shop.has_all_pro()

## Pro, standalone AI COACH purchase, or offline/free builds have COACH without limit.
static func unlimited() -> bool:
	return paid_unlimited()

static func left_today() -> int:
	if unlimited():
		return 99
	var c := ConfigFile.new()
	c.load("user://coach.cfg")
	if c.get_value("daily", "d", "") != _today():
		return FREE_PER_DAY
	return maxi(0, FREE_PER_DAY - int(c.get_value("daily", "used", 0)))

static func no_ad_left_today() -> int:
	var c := ConfigFile.new()
	c.load("user://coach.cfg")
	if c.get_value("noad", "d", "") != _today():
		return NO_AD_PER_DAY
	return maxi(0, NO_AD_PER_DAY - int(c.get_value("noad", "used", 0)))

static func use_no_ad() -> void:
	var c := ConfigFile.new()
	c.load("user://coach.cfg")
	var used := 0 if c.get_value("noad", "d", "") != _today() else int(c.get_value("noad", "used", 0))
	c.set_value("noad", "d", _today())
	c.set_value("noad", "used", used + 1)
	c.save("user://coach.cfg")

static func use_one() -> void:
	if unlimited():
		return
	var c := ConfigFile.new()
	c.load("user://coach.cfg")
	var used := 0 if c.get_value("daily", "d", "") != _today() else int(c.get_value("daily", "used", 0))
	c.set_value("daily", "d", _today())
	c.set_value("daily", "used", used + 1)
	c.save("user://coach.cfg")

# ---------------------------------------------------------------- shots for this match (app coachCredits)
## One rewarded ad = COACH for 3 shots in this match (or practice session); a free shot of the day adds 1. It can be
## earned during the opponent's turn and COACH then starts by itself on your next turn. Each coached shot uses one.
var credits := 0
var armed := false

func new_match() -> void:
	pending_review = null
	assistance.reset()
	credits = 0
	armed = false
	badge()

## COACH shots given (an ad, a free shot of the day, one on us when no ad came): the badge, and kept with an online
## frame's room so reopening the app keeps them (owner 26 Dec 2026).
func add_credits(n: int) -> void:
	credits += n
	badge()
	_keep_credits()

func _keep_credits() -> void:
	# only while the frame is played: after its result (Net.finish_soon) the room stays for a rematch but its save
	# is gone, and a late ad reward must not write it back (second review F67-8)
	if G.mode == "online" and not Net.room.is_empty() and Net.duel_live:
		Net.frame_coach = credits
		Net.save_progress()

func badge() -> void:
	if G.mode == "online" and G.coach_net != "on":
		G.hud.set_coach_badge("…" if G.coach_net == "asked" else "ASK")
		return
	G.hud.set_coach_badge("PRO" if unlimited() and Shop.enabled else ("×%d" % credits if credits > 0 else ""))

func can_start() -> bool:
	return not G.playing and not G.thinking and (not G._duel() or (my_turn() and not G.match_state.get("breaking", false)))

## The COACH button (app $('coach').onclick).
func press(v: bool) -> void:
	if G.demo:   # a walkthrough demo is driving COACH itself (or playing its own shots): the button waits
		G.hud.coach_button.set_pressed_no_signal(on)
		return
	if not v:
		armed = false
		set_on(false)
		return
	G.hud.coach_button.set_pressed_no_signal(false)
	badge()   # Pro may have been bought since the match began
	if G.mode == "online" and G.coach_net != "on":
		G._coach_ask()
		return
	if not allowed():
		G.hud.toast("COACH helps in Quick Play and Practice.")
		return
	if G.free_table:
		if G._active().is_empty():
			G.hud.toast("Place at least one ball on the table first.")
			return
		if G.editing:
			G.editing = false
			G.selected_ball = -1
			G.hud.hide_tray()
			G._frame()
			G._sync_hud()
	if not Net.is_online() and not paid_unlimited() and credits <= 0:
		G.hud.toast("You are offline. Connect to the internet to watch an ad for COACH. COACH you bought still works.")
		return
	if G._duel() and G.match_state.get("breaking", false) and G._human_to_play() and not G.playing:
		G.hud.toast("Break first. COACH helps from your next shot.")
		return
	if unlimited() or credits > 0 or G.lessons.active():
		_go()
		return
	if left_today() > 0:
		use_one()
		add_credits(1)
		_go()
		# the last free one says what comes next, so no ad starts before the player knows what it gives (brief §3)
		G.hud.toast("Free COACH shot. %d free left today." % left_today() if left_today() > 0 else "Today's last free COACH shot. After it, a short ad gives 3 more.")
		return
	Shop.rewarded_ad(func():
		if not is_instance_valid(G) or G._leaving:
			return false   # the ad ended after the game was left: nothing given
		add_credits(3)
		if G.match_state.get("winner") == null:
			_go(), func(note: String): G.hud.toast(note if note != "" else ("No free COACH shots left today. Watch an ad or get Pro." if Shop.iap_enabled else "No free COACH shots left today. Watch an ad for 3 more.")),
		_no_ad_shot, "coach")

## No ad could be shown: one COACH shot on us while the day's allowance lasts, else the usual note.
func _no_ad_shot() -> void:
	if not is_instance_valid(G) or G._leaving or G.match_state.get("winner") != null:
		return   # the frame is over (or the game left): nothing to coach, no free shot spent (first review R4)
	if no_ad_left_today() <= 0:
		G.hud.toast(Shop.AD_FAILED_NOTE if Shop.last_outcome == "failed" else "No ad is ready yet. Try again in a moment.")
		return
	use_no_ad()
	add_credits(1)
	var left := no_ad_left_today()
	G.hud.toast("No ad right now, so this COACH shot is free. %d more like this today." % left if left > 0 else "No ad right now, so this COACH shot is free.")
	_go()   # last: when COACH has to wait for the next turn, that note is the one left on screen

func _go() -> void:
	if can_start():
		set_on(true)
	else:
		armed = true
		G.hud.toast("COACH starts on your next turn (%s)." % ("Pro" if unlimited() else "%d shot%s left" % [credits, "" if credits == 1 else "s"]))

# ---------------------------------------------------------------- when COACH may help
func allowed() -> bool:
	# Quick Play, Practice (including Clear table), and online friend games after the friend allowed COACH.
	return (G.mode != "online" or G.coach_net == "on") and (not G.editing or G.free_table) and not G.watching   # Watch: nobody to coach

func my_turn() -> bool:
	return G.match_state.get("winner") == null and (not G._duel() or G._human_to_play())

func key() -> String:
	var m: Dictionary = G.match_state
	var parts := [G.game, m.get("turn"), m.get("phase"), m.get("groups"), m.get("nomination"), m.get("freeBall"), m.get("clearance"), m.get("breaking"), m.get("placement"), G.cue.x, G.cue.y]
	for b in G._active():
		parts.append([b.id, b.x, b.y])
	return var_to_str(parts)

func set_on(v: bool) -> void:
	if v and not allowed():
		G.hud.toast("COACH helps in Quick Play and Practice.")
		G.hud.coach_button.set_pressed_no_signal(false)
		return
	# lesson drills and the walkthrough's COACH demo are coached without using shots
	if v and not unlimited() and credits <= 0 and not G.lessons.active() and not G.demo:
		G.hud.coach_button.set_pressed_no_signal(false)
		return
	on = v
	G.hud.coach_button.set_pressed_no_signal(v)
	if v:
		G.hud.reopen_coach_card()   # COACH turned on asks for its card
	if not v:
		_stop()
		job += 1
		busy = false
		plan = null
		plan_for = ""
		stale = false
		_place = null
		# the route shown stays for the rest of the visit: COACH switched off and on again (or a shot played without
		# it) still keeps to the "2" it showed (owner 2026-12-23: after the COACH uses it recommended a different
		# plan); it is dropped when the turn passes (sync) or the game is left
		G.hud.hide_coach_card()
		G.hud.coach_marks([])
		G.hud.set_coach_targets(-1, false, null)
		G._redraw_guide()
		return
	request()

## The game is closing (Leave, a new match): every search stops and nothing comes back. A fine pass still waiting
## when the table was freed read the freed game ("match_state on a previously freed" error, 2026-12-18).
func leave() -> void:
	_stop()
	job += 1
	_shown_route = []
	_hand_from.seq = -1
	on = false
	armed = false
	busy = false

func _stop() -> void:
	if _engine != null:
		_engine.stop = true
		_engine = null
	if _polish != null:
		_polish.stop = true
		_polish = null
	if _router != null:
		_router.stop = true
		_router = null

## Re-plan when the table changes on the player's own turn (after each pot, or the white moved by hand); end the
## visit when the turn passes (miss, foul) or the frame is over. Called every frame from game._process.
func sync(now: float) -> void:
	_note_hand()
	if not on:
		if not my_turn():
			_shown_route = []   # the turn passed while COACH was off: the next visit plans afresh
		if armed and (G.match_state.get("winner") != null or not allowed()):
			armed = false   # the frame is over, or COACH is no longer allowed (online, taken back): nothing to come back for
		# armed during the opponent's turn: starts by itself when the table is yours (app coachAutoStart), once no
		# pop-up is over the table (after-foul and push-out choices included; first review R35)
		var m: Dictionary = G.match_state
		if armed and not G.demo and allowed() and (unlimited() or credits > 0) and can_start() and G._human_to_play() and G.modal == null \
				and not m.get("foulChoice", false) and not m.get("pushChoice", false):
			armed = false
			set_on(true)
		elif G.hud.coach_button.button_pressed != armed:
			# waiting for the player's turn shows as pressed, so one tap (press(false)) stops it coming back
			G.hud.coach_button.set_pressed_no_signal(armed)
		return
	if not my_turn() or not allowed():
		# the turn passed (a miss or a foul): no advice for the opponent's visit, and COACH plans again from the
		# table as it is when the turn comes back, opponent's shots and ball in hand included (handoff C 2026-12-18:
		# it stayed off until pressed again)
		# (not during a walkthrough demo: its own table and turns, second review R35)
		var back: bool = allowed() and G._duel() and not G.demo and G.match_state.get("winner") == null and (unlimited() or credits > 0)
		_shown_route = []   # a new visit plans afresh
		set_on(false)
		armed = back
		return
	if G.playing or G.thinking:
		return
	if G.drag is String and G.drag == "cue":
		return   # the white is being placed: the ring stays up until it is put down (first review R50-1)
	if key() != plan_for:
		if _sync_at == 0.0:
			_sync_at = now + 0.25
		elif now >= _sync_at:
			_sync_at = 0.0
			request()

## Ball in hand (owner 2026-12-23: "guide with the ball in hand advantage"): while the white still sits where the
## turn began, COACH picks where to put it (core/coach_place.gd) and plans the shot from there; the table shows a
## PLACE WHITE HERE ring. Once the player moves the white (to that ring or anywhere they choose) COACH plans from
## where it is, as for any shot.
var _place = null           # {x, y}: the spot the plan being made is played from
var _hand_from := {"seq": -1, "x": 0.0, "y": 0.0}
## Where the white sat when this ball in hand began (every frame, COACH on or off; first review R50-3: it was taken
## at the first COACH request and keyed by the shot count alone, which a new frame starts again).
func _note_hand() -> void:
	if G.playing:
		return   # the white is still being put back after the foul
	if not G.match_state.get("ballInHand", false) or not my_turn() or not G._human_to_play():
		_hand_from.seq = -1
	elif _hand_from.seq != G.shots:
		_hand_from = {"seq": G.shots, "x": float(G.cue.x), "y": float(G.cue.y)}

func _place_for(m) -> Variant:
	if m == null or not G.match_state.get("ballInHand", false) or not G._duel() or not G._human_to_play() or G.lessons.active() or G.demo:
		return null
	_note_hand()
	if Vector2(float(G.cue.x) - _hand_from.x, float(G.cue.y) - _hand_from.y).length() > 0.5:
		return null   # the player has placed the white themselves
	_place_more = []
	for sp in preload("res://core/coach_place.gd").spots(G.objects, m, PLACE_TRIES):
		if Vector2(float(sp.x) - float(G.cue.x), float(sp.y) - float(G.cue.y)).length() < 1.5 * Phys.R:
			return null   # already there
		_place_more.append({"x": float(sp.x), "y": float(sp.y)})
	return _place_more.pop_front() if not _place_more.is_empty() else null

const PLACE_TRIES := 3
var _place_more: Array = []   # the next spots to try when COACH finds no pot from the first (second review R50-1)

func _state() -> Dictionary:
	var st := {"game": G.game, "cue": G.cue.duplicate(), "objects": G.objects.duplicate(true), "free_table": G.free_table}
	if _place != null:
		st.cue = {"id": 0, "x": _place.x, "y": _place.y, "active": true}
	# the last plan's "2" once its "1" went in: COACH keeps to it when it is about as good (core/coach.gd prefer)
	if _shown_route.size() > 1 and G.shots >= _shown_seq and G.shots - _shown_seq <= 1 and not G.match_state.get("ballInHand", false) and not G._active().any(func(b): return int(b.id) == int(_shown_route[0])) and G._active().any(func(b): return int(b.id) == int(_shown_route[1])):
		st.prefer = int(_shown_route[1])
	var ls = G.lessons.coach_state() if G.lessons != null else null
	if ls != null:
		st.lesson = ls
	if G.game == "snooker" and G.mode == "practice":
		st.short_route = true   # snooker Practice numbers the 1 and the 2 only, not the whole clearance (owner 2026-12-19, F8)
	return st

func _match():
	return null if G.free_table else G.match_state.duplicate(true)

func request() -> void:
	if not on:
		return
	_stop()
	job += 1
	var my := job
	plan_for = key()
	plan = null
	busy = true
	fine_state = ""
	_place = _place_for(_match())
	show()
	var st := _state()
	var m = _match()
	_engine = Coach.new()
	_engine.slice_ms = 12   # with a frame between each heavy step: ~30 fps while thinking, thinking time kept
	_engine.pro_safety = _place == null   # a ball-in-hand spot is kept only for a pot: no Professional safety for it
	var eng := _engine
	var t_ask := Time.get_ticks_msec()
	var quick: Dictionary = await eng.plan(st, m, false)
	if App.LOCAL_BUILD:   # test builds: how long the player waits (logcat tag godot)
		print("CUELAB_COACH quick %d ms kind=%s pot=%s rate=%s hard=%s sims=%d" % [Time.get_ticks_msec() - t_ask, quick.get("kind"), quick.get("pot"), quick.get("rate"), quick.get("hard", false), eng.sims])
	if eng.stop or my != job or not on or key() != plan_for:
		return
	# ball in hand: the ring is only for a pot. No pot from that spot: the next spot, and at last the white where it is
	while _place != null and quick.get("kind") != "pot":
		_place = _place_more.pop_front() if not _place_more.is_empty() else null
		st = _state()
		_engine = Coach.new()
		_engine.slice_ms = 12
		_engine.pro_safety = _place == null
		eng = _engine
		quick = await eng.plan(st, m, false)
		if eng.stop or my != job or not on or key() != plan_for:
			return
	_engine = null
	# The fine pass usually changes the shot a little. Showing the quick plan and then swapping it moved the guide
	# in front of the player (user 2026-12-15), so the card keeps thinking until the fine plan is in (fine_wait_over:
	# FINE_CAP s at most, or the shot clock down to CLOCK_KEEP s). Only then does the quick plan show, and the shown
	# advice stays for this position.
	if quick.get("kind") == "pot" and not G.lessons.active():
		_polish = Coach.new()
		_polish.slice_ms = 12
		_polish.warm_full = eng._full_cache   # same table (key() checked above): the quick pass's strokes are not re-simulated
		var pe := _polish
		var box := {"fine": null}
		var run := func(): box.fine = await pe.plan(_state(), _match(), true)
		run.call()
		var t0 := Time.get_ticks_msec()
		while box.fine == null and not fine_wait_over((Time.get_ticks_msec() - t0) / 1000.0, G.clock_left):
			await G.get_tree().process_frame
			if pe.stop or my != job or not on or key() != plan_for:
				return
		fine_state = "ready" if box.fine != null else "cut off"
		if App.LOCAL_BUILD:
			print("CUELAB_COACH fine %s after %d ms total (fine %d ms)%s" % [fine_state, Time.get_ticks_msec() - t_ask, Time.get_ticks_msec() - t0, " (breakout search)" if pe.break_gate else ""])
		if box.fine == null:
			pe.stop = true
		_polish = null
		if box.fine != null and box.fine.get("kind") == "pot":
			quick = _polished(quick, box.fine)
	plan = quick
	# the "2" shown last shot is not the ball now: the card says why (handoff C). Only for a "2" still legal (not a
	# colour the player nominated away from), not played anyway (a combo off it), not one of many balls of one name
	# (UK reds), and with a rack and referee (Clear Table's planner has no "2" to keep; first review R35)
	if st.has("prefer") and m != null and plan.get("kind") == "pot" and not G.lessons.active():
		var was := int(st.prefer)
		var now := int(plan.get("pot", plan.get("id", -1)))
		if now != was and int(plan.get("id", -1)) != was and ball_name(now) != ball_name(was) \
				and was in Rules.legal_targets(m, G.objects, m.get("turn")):
			plan.changed_from = was
			# where the white stopped against the finish shown: off it, that is the reason; on it, COACH just sees
			# the next ball better now
			plan.changed_white = _shown_finish != null and Vector2(G.cue.x - _shown_finish.x, G.cue.y - _shown_finish.y).length() > Phys.R * 2.0
	if _place != null and plan.has("aim"):
		plan.place = _place.duplicate()
	_cache = {"k": ""}
	stale = false
	if G.lessons.active():
		# lesson hooks: deal again if the drill can't teach its step, pin / adjust the aim, add the next ball
		if await G.lessons.on_plan() or my != job or not on:
			return
		plan_for = key()
	busy = false
	show()
	G._redraw_guide()
	await _check_route(my)

## Every game and mode (user 2026-12-17; practice pool only before): COACH's clearance numbers show first as an estimate (dim). The route is then checked with real
## shots behind the advice shown (handoff F2, core/coach.gd check_route) and each checked number turns bright; the
## shot itself never waits for it, and a new table or a new plan drops the check.
var _router = null
func _check_route(my: int) -> void:
	if plan == null or plan.get("kind") != "pot" or G.lessons.active() or G.demo:
		return
	var ce := Coach.new()
	ce.slice_ms = 12
	_router = ce
	var shown: Dictionary = plan
	var res: Dictionary = await ce.check_route(_state(), _match(), plan)
	if _router == ce:
		_router = null
	if ce.stop or my != job or not on or key() != plan_for or not is_same(plan, shown) or res.is_empty():
		return
	plan.merge(res, true)
	show()
	G._redraw_guide()

## The fine (polished) plan wins when it is different: same shot → keep the quick one, just add the landing zone.
## Unless it is no better on any measure both passes give (pot rate, next-ball ease, landing zone) and worse on one:
## then the quick pass found the better stroke and the polish lost it (recheck 26 Dec §4, table 35: the soft 2 at
## rate 1.0 / ease 0.84 / zone 0.61 against the polish's 3 at 0.6 / 0.67 / 0.51 ran out 91% against 62% when replayed
## with a person's errors and replanned from each leave).
static func _polished(a: Dictionary, b: Dictionary) -> Dictionary:
	var same: bool = absf(_adiff(a.aim, b.aim)) < .005 and a.pot == b.pot and a.pocket == b.pocket and absf(a.power - b.power) < .5 and absf(a.top - b.top) < .05 and absf(a.get("side", 0.0) - b.get("side", 0.0)) < .05
	if same:
		return a.merged({"spread": b.get("spread"), "zone": b.get("zone")}, true)
	var keys := ["rate", "ease", "zone"]
	if keys.all(func(k): return typeof(a.get(k)) in [TYPE_FLOAT, TYPE_INT] and typeof(b.get(k)) in [TYPE_FLOAT, TYPE_INT]) \
			and keys.all(func(k): return float(a[k]) >= float(b[k])) and keys.any(func(k): return float(a[k]) > float(b[k]) + .02):
		return a
	return b

## A shot was played with COACH's plan up: it uses one of this match's COACH shots (Pro: none).
func shot_taken() -> void:
	G.hud.reopen_coach_card()   # a card closed with its x was for that shot: the next plan shows again (not a white put
	                            # down or a ball dragged in Practice, review R55X-3)
	assistance.reset()
	pending_review = null
	# a plan made for the PLACE WHITE HERE ring is not this shot unless the white was put there (first review R50-2)
	var placed_ok: bool = plan == null or plan.get("place") == null or Vector2(float(G.cue.x) - float(plan.place.x), float(G.cue.y) - float(plan.place.y)).length() <= 0.5
	if on and plan != null and plan.has("aim") and key() == plan_for and not G.lessons.active() and plan.get("place") == null:
		pending_review = {"sequence": G.shots, "plan": plan.duplicate(true), "angle": G.angle, "power": G.power, "top": G.top, "side": G.side}
	if on:
		_shown_route = plan.get("route", []).duplicate() if plan != null and plan.get("kind") == "pot" and placed_ok else []
		_shown_finish = plan.get("finish") if plan != null and plan.get("kind") == "pot" and placed_ok and plan.get("finish") is Dictionary else null
		_shown_seq = G.shots
	# COACH off: the route shown last stays for one more shot of this visit (first review R50-4)
	G.hud.coach_marks([])
	G.hud.set_coach_targets(-1, false, null)
	G.hud.hide_coach_card()
	var coached: bool = on and plan != null and plan.has("aim") and placed_ok
	# The plan belonged to the table before this shot. Kept, it stayed live after the balls stopped (aimed from the
	# white's new spot) until the replan: a stale guide that could send the white into a pocket (user 2026-12-15).
	_stop()
	job += 1
	plan = null
	plan_for = ""
	busy = false
	if coached and not unlimited() and not G.lessons.active() and not G.demo:   # (a demo shot is free)
		credits = maxi(0, credits - 1)
		badge()
		_keep_credits()
		if credits <= 0:
			set_on(false)
			if left_today() > 0:
				G.hud.toast("That was your last COACH shot. Tap COACH for more.")
			else:
				Shop.preload_rewarded()   # the next COACH tap asks for an ad: have one ready (none loaded before it is needed)
				G.hud.toast("That was your last COACH shot. Tap COACH to watch a short ad for 3 more.")

var _spin_hint_on := false

## Light refresh on every aim / spin / pull change: the ticks and the card's edge, not the whole card.
func ticks() -> void:
	if G.playing or not on or plan == null or not plan.has("aim") or plan.get("place") != null:
		return
	var s = status()
	var needs_spin: bool = spin_hint(plan, s)
	if needs_spin != _spin_hint_on:
		show()
		return
	G.hud.set_coach_targets(plan.power, s != null and s.power, [plan.top, plan.get("side", 0.0)], plan.get("pw_band"))
	G.hud.set_coach_ok(s != null and s.aim and s.spin and s.power)

## The card's "Tap the blinking SPIN" line: whenever SPIN blinks (the player's spin is off COACH's, even a "middle"
## plan with the player's white hit high: second review), or before the player's spin is known on a spin plan.
static func spin_hint(p: Dictionary, s) -> bool:
	return (s != null and not s.spin) or (s == null and _needs_spin(p))

static func _needs_spin(p: Dictionary) -> bool:
	return absf(float(p.get("top", 0.0))) > 0.15 or absf(float(p.get("side", 0.0))) > 0.15

static func _spin_words(top: float, side: float) -> String:
	var parts := []
	if top < -0.15:
		parts.append("Draw")
	elif top > 0.15:
		parts.append("Follow")
	if side < -0.15:
		parts.append("Left")
	elif side > 0.15:
		parts.append("Right")
	return " + ".join(parts) if parts.size() else "Centre"

# ---------------------------------------------------------------- words
## Where to hit the white, in everyday words (the words "Draw" / "Follow" only ever start a line that also says
## what that spin does to the white: PURPOSE).
static func _hit_words(top: float, side: float) -> String:
	var v := "low" if top < -0.15 else ("high" if top > 0.15 else "")
	var h := "left" if side < -0.15 else ("right" if side > 0.15 else "")
	if v == "" and h == "":
		return "Hit the white in the middle"
	if v != "" and h != "":
		return "Hit the white %s and %s" % [v, h]
	return "Hit the white %s" % (v if v != "" else "on the " + h)

## The spin, what it does to the white and the next ball it is for (handoff D): only said when COACH's simulation of
## the stroke shows the white doing it (white_motion) and the next ball was checked from that finish.
const PURPOSE := {"back": "Draw: {hit} {power} to bring it back for the {ball}.",
	"on": "Follow: {hit} {power} to roll it on for the {ball}.",
	"stop": "{hit} {power} so it stops for the {ball}."}

## What the white does after hitting the plan's ball in COACH's own simulation of the stroke (its finish): "back"
## (finishes well behind the contact), "on" (well past it, along the line), "stop" (stays by the contact), or ""
## when the hit is not full enough for the line to mean anything (a cut sends the white off it), the white met a
## cushion or another ball on the way (its end point then says nothing about the spin: first review R37-1), or not
## known. Measured from the white the plan was made from (a white just moved by ball in hand is not it: R37-3).
func white_motion(p: Dictionary) -> String:
	if not (p.get("finish") is Dictionary) or not p.has("aim") or float(p.get("cut", 90.0)) > 30.0 or not p.get("white_clean", false):
		return ""
	var ob = null
	for b in G.objects:
		if int(b.id) == int(p.id) and b.get("active", true):
			ob = b
	if ob == null:
		return ""
	var R: float = Phys.R
	var from: Dictionary = p.get("from", G.cue)
	var c := Vector2(float(from.x), float(from.y))
	var d := Vector2.from_angle(deg_to_rad(float(p.aim)))
	var rel := Vector2(float(ob.x), float(ob.y)) - c
	var along := rel.dot(d)
	var perp := absf(rel.cross(d))
	if along <= 0.0 or perp >= 2.0 * R:
		return ""
	var ghost := c + d * (along - sqrt(4.0 * R * R - perp * perp))
	var f := Vector2(float(p.finish.x), float(p.finish.y))
	var past := (f - ghost).dot(d)
	var top := float(p.get("top", 0.0))
	if top < -0.15 and past < -1.5 * R and -past > 1.5 * absf((f - ghost).cross(d)):
		return "back"
	# forward along the line, not just the drift a cut gives any white (first review R37-2)
	if top > 0.15 and past > 2.0 * R and past > 1.5 * absf((f - ghost).cross(d)):
		return "on"
	if f.distance_to(ghost) < 2.0 * R:   # stopped by the contact, whatever the spin (a soft low hit does it)
		return "stop"
	return ""

## What that hit does to the white, finishing the sentence ("" for none).
static func _hit_effect(top: float) -> String:
	return ", so it comes back" if top < -0.15 else (", so it rolls on" if top > 0.15 else "")

static func _power_words(power: float) -> String:
	return "softly" if power < 26.0 else ("with medium power" if power < 48.0 else ("firmly" if power < 70.0 else "hard"))

## COACH's short shot notes as plain phrases (they finish a sentence).
static func _plain_tip(code: String) -> String:
	return {"Opens cluster": "this also breaks up the bunched balls", "Good break zone": "the white stays in a good spot",
		"Keeps key ball open": "an easy ball stays for later", "Good angle": "the white stops with a good angle on the next ball",
		"Backup pot ready": "you will have a second ball to choose from", "Hides white": "hide the white behind a ball",
		"Safe to baulk": "send the white back to the far end", "Tough reply": "leave your opponent a hard shot",
		"Better position than the easier pot": "this harder cut leaves the next ball better than the easier pot"}.get(code, "")

static func _adiff(a: float, b: float) -> float:
	var d := fmod(a - b, 360.0)
	if d > 180:
		d -= 360
	if d < -180:
		d += 360
	return d

## The card in the app's language: each sentence is translated whole, with named slots ({ball}) so a language
## can put the words in its own order (stage 2b). In English the keys are the sentences themselves.
static func _t(s: String, slots := {}) -> String:
	var out := TranslationServer.translate(s)
	return out.format(slots) if not slots.is_empty() else out

static var _ball_words := RegEx.create_from_string("^([a-z]+)( stripe)?(?: (\\d+))?$")

## Two sentences side by side: a space, except after a Chinese full stop (it carries its own space).
## The first letter outside BBCode tags in capitals (Turkish i -> İ, as the lesson card's titles).
static func cap_first(s: String) -> String:
	var i := 0
	while i < s.length():
		if s[i] == "[":
			var j := s.find("]", i)
			if j < 0:
				break
			i = j + 1
			continue
		if s[i] == " ":
			i += 1
			continue
		var up := "İ" if s[i] == "i" and App.I18n.active == "tr" else s[i].to_upper()
		return s.substr(0, i) + up + s.substr(i + 1)
	return s

static func _join(a: String, b: String) -> String:
	return a + b if a.ends_with("。") else a + " " + b

## A ball's name in the app's language ("yellow 1", "green stripe 14", "red").
func _ball(id: int) -> String:
	var en := ball_name(id)
	var m := _ball_words.search(en)
	if m == null:
		return _t(en)
	var colour := _t(m.get_string(1))
	if m.get_string(2) != "":
		colour = _t("{colour} stripe", {"colour": colour})
	return colour + ((" " + m.get_string(3)) if m.get_string(3) != "" else "")

func ball_name(id: int) -> String:
	const POOL := ["white", "yellow", "blue", "red", "purple", "orange", "green", "maroon", "black"]
	const SN := ["yellow", "green", "brown", "blue", "pink", "black"]
	if G.game == "snooker":
		return "red" if id <= 15 else SN[id - 16]
	if G.game == "uk":
		return "black" if id == 8 else ("red" if id < 8 else "yellow")
	if id == 8:
		return "black 8"
	var k := id - 8 if id > 8 else id
	return "%s%s %d" % [POOL[k], " stripe" if id > 8 else "", id]

var _metrics_plan = null   # the last plan counted as advice given (usage statistics: one count per plan shown)

func show() -> void:
	if not on:
		return
	if not busy and plan != null and plan != _metrics_plan and not G.demo:   # the walkthrough's demo is not advice
		_metrics_plan = plan
		if G.has_method("metrics_coach"):
			G.metrics_coach()
	var bb := "[color=#ffd76a]✦[/color] "
	var ok := false
	if busy or plan == null:
		bb += _t("COACH is thinking…")
		G.hud.set_coach_targets(-1, false, null)
	elif plan.kind == "break":
		bb += _t("Break: hit the front ball full and hard.")
		G.hud.set_coach_targets(-1, false, null)
	elif plan.kind == "none" or plan.kind == "error" or plan.kind == "illegal":
		bb += _t("No pot here. Move a ball or try a cushion shot." if G.free_table else ("No clear pot. Just hit a ball you are on." if G.game == "snooker" else ("No clear pot. Just hit the lowest ball first." if G.game == "nine" else "No clear pot. Just hit one of your balls first.")))
		G.hud.set_coach_targets(-1, false, null)
	else:
		# Plain words (user 2026-12-15): what to hit, how to hit the white, how hard, what comes next.
		var tip := _plain_tip(str(plan.get("nn_tip", "")))
		var ball := {"ball": _ball(int(plan.id))}
		if plan.kind == "kick":
			bb += _t("Bounce the white off 1 cushion to hit the [b]{ball}[/b]." if plan.rails == 1 else "Bounce the white off {n} cushions to hit the [b]{ball}[/b].", {"ball": ball.ball, "n": plan.rails})
		elif plan.kind == "safety":
			# Plain words about what the shot does, not what the table lacks (owner 2026-12-23: take out "no easy
			# shot", say what it "leaves better position for")
			var opp_s := float(plan.get("opp", 0.0))
			if plan.get("away", false):   # snooker touching ball: played away from, it counts as hit (owner 2026-12-24)
				bb += _t("Play safe: roll the white away from the [b]{ball}[/b] it is touching. That counts as hitting it.", ball)
			elif opp_s >= .5:   # every safety here still leaves them a pot: say so
				bb += _t("Hit the [b]{ball}[/b]. Every shot here leaves them a chance; this one leaves the least.", ball)
			elif tip != "":
				bb += _t("Play safe: hit the [b]{ball}[/b] and {tip}.", {"ball": ball.ball, "tip": _t(tip)})
			elif opp_s < .25:
				bb += _t("Play safe: hit the [b]{ball}[/b]. It leaves them no clear pot.", ball)
			else:
				bb += _t("Play safe: hit the [b]{ball}[/b]. It leaves them little to pot.", ball)
			tip = ""
		elif plan.get("hard", false) and plan.kind == "pot":
			# no safety would help (the opponent still gets an easy chance): say the pot is hard, then go for it
			bb += _t("Go for the [b]{ball}[/b]: a safe shot here would still leave them a pot.", {"ball": _ball(int(plan.get("pot", plan.id)))})
		elif plan.get("mode") == "bank":
			bb += _t("Pot the [b]{ball}[/b] off the cushion.", ball)
		elif plan.get("mode") == "combo":
			bb += _t("Hit the [b]{ball}[/b] so it knocks the [b]{other}[/b] in.", {"ball": ball.ball, "other": _ball(int(plan.pot))})
		elif plan.get("mode") == "kiss" and plan.get("kiss_ball") != null:
			bb += _t("Pot the [b]{ball}[/b] off the [b]{other}[/b] (a kiss: follow the line).", {"ball": ball.ball, "other": _ball(int(plan.kiss_ball))})
		else:
			bb += _t("Pot the [b]{ball}[/b].", ball)
		# a language that starts the line with the ball's name starts it with a capital too (Turkish "[b]sarı 1[/b]
		# topunu sok." began lower case: phone 2026-12-19)
		var head := "[color=#ffd76a]✦[/color] "
		bb = head + cap_first(bb.substr(head.length()))
		if plan.get("place") != null:
			# ball in hand: where the white goes first, then the shot from there
			bb = head + _t("Ball in hand: put the white on the ring first.") + "\n" + bb.substr(head.length())
		if plan.has("changed_from"):
			bb = _join(bb, _t("The {ball} is harder from where the white stopped." if plan.get("changed_white", false) else "The {ball} is harder than it looked from here.",
				{"ball": _ball(int(plan.changed_from))}))
		if G.game == "snooker" and not G.free_table and plan.kind == "pot":
			var ph = G.match_state.get("phase")
			if ph != "red":   # on a red, "Pot the red." already says it ("Pot a red first." repeated it: phone 2026-12-19, F4)
				bb = _join(bb, _t("You can pot any colour." if ph == "colour" else "Pot the colours in order."))
		var route: Array = plan.get("route", [])
		var next_ok: bool = plan.kind == "pot" and plan.get("mode") != "combo" and route.size() > 1 and plan.get("next_checked", false) \
			and plan.get("next") != null and int(plan.next.id) == int(route[1])
		var said_next := false
		if plan.has("aim") and plan.kind != "break":
			var tp := float(plan.get("top", 0.0))
			var hit := _t(_hit_words(tp, float(plan.get("side", 0.0))))
			var power := _t(_power_words(float(plan.get("power", 40.0))))
			# what the white really does in COACH's own simulation of this stroke (handoff D: the purpose only where
			# the prediction shows it): back, on, stopped, or "" (a cut sends it off the line: no claim)
			var motion := white_motion(plan) if plan.kind == "pot" else ""
			if next_ok and motion != "":
				# the spin, what it does to the white, and the ball it is for, in one short line ("Next you play" folded in)
				# mid-sentence after "Draw:" / "Follow:": no capital (Turkish and Chinese put the power first)
				var mid := motion != "stop"
				bb += "\n[color=#e8efe9]%s[/color]" % _t(PURPOSE[motion], {"hit": hit[0].to_lower() + hit.substr(1) if mid else hit,
					"power": power[0].to_lower() + power.substr(1) if mid else power, "ball": _ball(int(route[1]))})
				if motion == "stop" and str(plan.get("nn_tip", "")) == "Good angle":
					tip = ""   # "so it stops for the 5" already says it
				said_next = true
			else:
				# "so it comes back / rolls on" only where the simulated white does
				var eff := _hit_effect(tp) if motion in ["back", "on"] else ""
				bb += "\n[color=#e8efe9]%s[/color]" % _t("{hit} {power}{effect}.", {"hit": hit, "power": power, "effect": _t(eff) if eff != "" else ""})
		var then := ""
		if next_ok and not said_next:
			then = _t("Next you play the {ball}.", {"ball": _ball(int(route[1]))})
		if plan.kind == "pot" and tip != "":
			var said := _t(tip)
			said = said[0].to_upper() + said.substr(1) + _t(".")
			then = _join(then, said) if then != "" else said
		if then != "":
			bb += "\n[color=#b9c7bd]%s[/color]" % then
		var s = status()
		var needs_spin: bool = spin_hint(plan, s)
		_spin_hint_on = needs_spin
		if needs_spin:
			# the line above already says where to hit the white: the prompt no longer repeats it (owner 2026-12-19, F7)
			bb += "\n[color=#ffd76a]▸ %s[/color]" % _t("Tap the blinking SPIN and set it.")
		ok = s != null and s.aim and s.spin and s.power
		G.hud.set_coach_targets(plan.power, s != null and s.power, [plan.top, plan.get("side", 0.0)], plan.get("pw_band"))
	var ball_ids: Array = []
	if not busy and plan != null and plan.has("id") and plan.kind in ["pot", "kick", "safety"]:
		ball_ids.append(int(plan.id))
		var r2: Array = plan.get("route", [])
		# "→ 14" on the card is a promise: only for a next ball COACH really played through (the plan's checked next
		# stroke, or the route check's bright "2"). The owner's 1.1.3 phone shots (23 Dec): "10 → 14" with the 14 tied
		# up against the 8 from every stroke on the 10; the next visit had no pot at all.
		var next_shown: bool = (plan.get("next_checked", false) and plan.get("next") is Dictionary and int(plan.next.get("id", -1)) == int(r2[1])) \
			or int(plan.get("route_checked", 0)) >= 2 if r2.size() > 1 else false
		if plan.kind == "pot" and plan.get("mode") != "combo" and r2.size() > 1 and next_shown:
			ball_ids.append(int(r2[1]))
		elif plan.get("mode") == "combo" and plan.has("pot"):
			ball_ids.append(int(plan.pot))
	G.hud.show_coach_card(bb, _dock_point(), ok, ball_ids, G.game, not (busy or plan == null))
	G.hud.place_coach_card(_dock_point())   # again with the card's real size for this text (a new line can be wider)
	_redock_after_wrap.call_deferred(job)
	if G.lessons.active():
		G.lessons.replace()

func _redock_after_wrap(my_job: int) -> void:
	if not is_instance_valid(G) or my_job != job or not on or busy or G.hud == null or G.hud.coach_card == null or not G.hud.coach_card.visible:
		return
	G.hud.place_coach_card(_dock_point())

var _dock_last := -1   # the rail slot the card sat on last

## The plan sits along the top or bottom rail in the slot that avoids ALL 6 pockets, ALL active balls (the plan's own
## first, then every other ball the player is on), the cue stick butt, the AIM HERE ring, and the SPIN panel.
func _dock_point() -> Vector2:
	var W: float = Phys.W
	var H: float = Phys.H
	var cue: Dictionary = G.cue
	var segs := [[W * 0.25, 0.0], [W * 0.50, 0.0], [W * 0.75, 0.0], [W * 0.25, H], [W * 0.50, H], [W * 0.75, H]]
	var best := 0
	var bd := -1e9
	var a = deg_to_rad(plan.aim) if plan != null and plan.has("aim") else null
	var spin_rect := Rect2()
	var spin_open: bool = G.hud != null and G.hud.spin_panel != null and G.hud.spin_panel.visible
	if spin_open:
		spin_rect = G.hud.spin_panel.get_global_rect().grow(16.0)
	var card_size := Vector2(520.0, 76.0)
	if G.hud != null and G.hud.has_method("coach_card_eff_size"):
		card_size = G.hud.coach_card_eff_size()
	elif G.hud != null and G.hud.get("coach_card") != null and G.hud.coach_card.size.x > 0:
		card_size = G.hud.coach_card.size
	var pockets: Array[Vector2] = []
	for pk_i in 6:
		var pk_p := Guide._pocket(pk_i)
		pockets.append(G.cam.unproject_position(Vector3(pk_p[0], 0, pk_p[1])))
	var target_pk := int(plan.get("pocket", -1)) if plan != null and plan.get("pocket") != null else -1
	var key_pts: Array[Vector2] = []
	var own_pts: Array[Vector2] = []   # the player's other balls on: the card covered the 1 beside the safety on the 6 (owner 2026-12-24)
	var other_pts: Array[Vector2] = []
	var key_ids := []
	var own_ids: Array = []
	if G.match_state is Dictionary and not G.free_table:
		own_ids = Rules.legal_targets(G.match_state, G.objects, "human").map(func(i): return int(i))   # ids may come as floats (F59-4)
	if plan != null:
		key_ids = [plan.get("id"), plan.get("pot")]
		if plan.get("next") is Dictionary:
			key_ids.append(plan.next.get("id"))
	for b in G.objects:
		if b.get("active", true) == false:
			continue
		var bp: Vector2 = G.cam.unproject_position(Vector3(b.x, 0, b.y))
		if key_ids.any(func(i): return i != null and int(i) == int(b.id)):
			key_pts.append(bp)
		elif own_ids.has(int(b.id)):
			own_pts.append(bp)
		else:
			other_pts.append(bp)
	key_pts.append(G.cam.unproject_position(Vector3(cue.x, 0, cue.y)))
	if plan != null and plan.get("kind") == "kick" and plan.get("path") is Array and plan.path.size() > 2:
		key_pts.append(G.cam.unproject_position(Vector3(plan.path[1].x, 0, plan.path[1].y)))
	elif plan != null and plan.has("aim") and plan.get("id") != null:
		var straight := false
		var tgt = null
		for b in G.objects:
			if int(b.id) == int(plan.id) and b.get("active", true) != false:
				tgt = b
				var R: float = Phys.R
				var dv := Vector2.from_angle(deg_to_rad(float(plan.aim)))
				var rel := Vector2(b.x - cue.x, b.y - cue.y)
				var t := rel.dot(dv)
				var dd := rel.length_squared() - t * t
				if t > 0 and dd <= 4 * R * R:
					var k := maxf(0.0, t - sqrt(maxf(0.0, 4 * R * R - dd)))
					var gh := Vector2(cue.x, cue.y) + dv * k
					key_pts.append(G.cam.unproject_position(Vector3(gh.x, 0, gh.y)))
					straight = true
		if not straight and (plan.get("kind") == "pot" or (plan.get("kind") == "safety" and not plan.get("away", false))):
			# off a cushion: the HIT CUSHION HERE ring and the AIM HERE ring stay in view (second review F59-1)
			var fb := _fallback(plan, float(plan.aim), cue, tgt)
			for fp in [fb.get("rail"), fb.get("ghost")]:
				if fp is Array:
					key_pts.append(G.cam.unproject_position(Vector3(float(fp[0]), 0, float(fp[1]))))
	if plan != null and plan.get("finish") is Dictionary:
		other_pts.append(G.cam.unproject_position(Vector3(float(plan.finish.x), 0, float(plan.finish.y))))
	for i in segs.size():
		var x: float = segs[i][0]
		var y: float = segs[i][1]
		var d: float = sqrt(pow((cue.x - x) / W, 2) + pow((cue.y - y) / H, 2)) * .3
		if a != null:
			var bx := -cos(a)
			var by := -sin(a)
			if absf(by) > 1e-3:
				var t: float = (y - cue.y) / by
				if t > 0 and absf(cue.x + bx * t - x) < W / 4 + 8:
					d -= 2.0
		var rail_y: float = -10.0 if y == 0.0 else H + 10.0
		var card_box: Rect2 = G.hud.card_box_at(G.cam.unproject_position(Vector3(x, 0, rail_y)), card_size)
		if spin_open and spin_rect.intersects(card_box):
			d -= 200.0 + spin_rect.intersection(card_box).get_area() / 1000.0
		var hits_key := false
		var hits_other_pk := false
		for pk_i in 6:
			var pr := Rect2(pockets[pk_i] - Vector2(20, 20), Vector2(40, 40))   # the pocket's mouth (56 px ruled out every spot on a crowded snooker table)
			if card_box.intersects(pr):
				d -= 60.0 if pk_i == target_pk else 3.5
				if pk_i == target_pk:
					hits_key = true
				else:
					hits_other_pk = true
		for pt in key_pts:
			if card_box.grow(14.0).has_point(pt):
				d -= 50.0   # more than a whole snooker pack of other balls (-1.2 each): the pot stays in view first
				hits_key = true
		var own_n := 0
		for pt in own_pts:
			if card_box.grow(8.0).has_point(pt):
				own_n += 1
		if own_n > 0:
			# more than a pocket (-3.5) or a pack of the opponent's balls: the player sees every ball they are on. Capped
			# under the plan's own balls (-50): in snooker every red is one, and the pack must not outweigh the pot
			d -= minf(8.0 * own_n, 20.0)
			hits_key = true
		for pt in other_pts:
			if card_box.grow(8.0).has_point(pt):
				d -= 1.2
		if y == 0.0 and not hits_key and not hits_other_pk and (not spin_open or not spin_rect.intersects(card_box)):
			d += 1.5   # Prefer top rail when clear, while deferring to cue butt (-2.0), pockets (-3.5), key balls (-50.0), and spin panel (-200.0)
		if i == _dock_last:
			d += 0.4
		if d > bd:
			bd = d
			best = i
	_dock_last = best
	var best_y: float = -10.0 if segs[best][1] == 0.0 else H + 10.0
	return G.cam.unproject_position(Vector3(segs[best][0], 0, best_y))

# ---------------------------------------------------------------- live check of the player's own aim
func _spot_tol(p: Dictionary) -> float:
	return preload("res://scenes/game/lessons.gd").finish_tolerance(p, Phys.W / 224.0)

static func _verdict_ok(m: Dictionary, objects: Array, r: Dictionary, want_turn := true) -> bool:
	var out: Dictionary = Rules.resolve_shot(m, objects, r)
	if out.get("foul"):
		return false
	var me: String = str(m.get("turn", "human"))
	if out.get("winner") != null:
		return str(out.winner) == me
	if want_turn and str(out.get("turn", me)) != me:
		return false
	return true

## The ball the white hits first on the player's shot, as the referee counts it: in snooker a ball on that touches
## the white and is played away from counts as hit (the physics has no contact for it). The shot result gets the
## start and angle the referee needs for that (it found no ball hit, so a play-away safety never went green).
## Playing into a ball that touches the white is a push stroke in snooker (a foul in the Rules of Snooker, called
## by the referee): never green.
func _hits(r: Dictionary, id: int) -> bool:
	if Coach.push_stroke(G.game, G.cue, G.objects, G.angle):
		return false
	if G.game == "snooker":
		var on_ids: Array = G.objects.map(func(b): return b.id) if G.free_table else Rules.snooker_targets(G.match_state, G.objects)   # free practice: any ball
		var t = Rules.touching_on(on_ids, G.objects, G.cue, G.angle)
		if t != null and int(t.id) == id:
			return true
	var first = Coach._first_cue(r.events)   # the ball the white runs into (the referee has the touching one first)
	return first != null and id in first.balls.map(func(v): return int(v))

func _sim_pot_ok(p: Dictionary, pw: float, top_v: float, side_v: float, track_it := true) -> Dictionary:
	_count_verify()
	var st := {"game": G.game, "cue": G.cue, "objects": G.objects, "angle": G.angle, "power": pw, "top": top_v, "side": side_v, "track": track_it, "record": false}
	var r: Dictionary = Phys.simulate(st)
	var b = Coach._find(r.end, int(p.pot))
	var fc = Coach._first_cue(r.events)
	var ok := true
	if p.get("id") != null and not _hits(r, int(p.id)):
		ok = false
	var in_pocket: bool = b != null and b.get("active", true) == false and (b.get("pocket") == null or p.get("pocket") == null or int(b.pocket) == int(p.pocket))
	if r.get("partial", false) or r.get("limited", false) or (not G.free_table and not _verdict_ok(G.match_state, G.objects, r, true)):
		ok = false
	var track = _track(r, p)
	var w_end = null if r.end[0].get("active", true) == false else {"x": r.end[0].x, "y": r.end[0].y}
	if b == null or b.get("active", true) != false or r.end[0].get("active", true) == false or (p.get("pocket") != null and b.get("pocket") != null and int(b.pocket) != int(p.pocket)):
		ok = false
	var spot: bool = p.get("finish") == null or (w_end != null and Vector2(w_end.x - p.finish.x, w_end.y - p.finish.y).length() <= _spot_tol(p))
	var extra_hit := false
	var first_t := float(fc.t) if fc != null else -1.0
	for e in r.events:
		if e.type == "contact" and 0 in e.balls and first_t >= 0.0 and float(e.t) > first_t + 0.002:
			extra_hit = true
			break
	return {"ok": ok, "spot": spot, "track": track, "inPocket": in_pocket, "w_end": w_end, "extra_hit": extra_hit}

func verified(p: Dictionary) -> bool:
	if key() != plan_for:
		return false
	if p.kind != "pot" or p.get("pot") == null:
		var live_key := var_to_str([plan_for, G.angle, G.power, G.charging, G.top, G.side, p.id, p.aim, p.power])
		if _cache.k == live_key: return _cache.ok
		if _paced():
			stale = true
			return _held_green(null)
		var pw0: float = G.power if G.charging else p.power
		if G.charging and G.power < 2.0:
			_cache = {"k": live_key, "ok": false}
			return false
		_count_verify()
		var r: Dictionary = Phys.simulate({"game": G.game, "cue": G.cue, "objects": G.objects, "angle": G.angle, "power": pw0, "top": G.top, "side": G.side, "record": false})
		var safe: bool = not r.get("limited", false) and not r.get("partial", false) and Coach._on(r.end[0]) and _hits(r, int(p.id)) and (G.free_table or _verdict_ok(G.match_state, G.objects, r, false))
		_verify_ms = Time.get_ticks_msec()   # the pace counts from the end of the check
		_cache = {"k": live_key, "plan": plan_for, "ok": safe, "ang": G.angle, "pw": pw0, "top": G.top, "side": G.side, "charging": G.charging, "pmargin": 1.0 if G.charging else 0.0, "amargin": AIM_MARGIN}
		return safe
	if G.charging and G.power < 2.0:
		return false
	var pw: float = G.power if G.charging else float(p.power)
	# Green is about this exact shot: the player's own aim, spin and (pulling) pace. Before the pull there is no pace
	# yet, so COACH's pace stands in; the spin is always the player's own (COACH's spin used to stand in when the
	# player's differed, so the aim went green for a stroke the player was not going to play, owner 2026-12-23).
	var k := "%s|%.4f|%.3f|%.3f|%.2f|%d|%s|%s|%s" % [plan_for, G.angle, G.top, G.side, pw, 1 if G.charging else 0, p.pot, p.aim, p.get("finish")]
	if _cache.k == k:
		return _cache.ok
	if _paced():
		stale = true
		return _held_green(p)
	var res := _sim_pot_ok(p, pw, G.top, G.side)
	var margin_ok := true
	var am := aim_margin(p)
	if res.ok:
		# room to spare: a hair either side of the aim, and a touch softer and firmer while pulling. The tries need no
		# drawn track, and the softer/firmer ones are on a half-point grid so the next frames of a pull reuse them
		# (first review R49-1: up to 5 sims a frame on a phone).
		var a0: float = G.angle
		# pulling, every try is on the half-point grid (the aim tries too), so as the thumb moves most frames reuse them
		# and a frame costs about one sim in every game (second review R49-3)
		var pg: float = clampf(snappedf(pw, 0.5), 2.0, 100.0) if G.charging else pw
		var tries := [[a0 - am, pg], [a0 + am, pg]]
		if G.charging:
			tries.append([a0, maxf(2.0, snappedf(pw - POWER_MARGIN, 0.5))])
			tries.append([a0, minf(100.0, snappedf(pw + POWER_MARGIN, 0.5))])
		elif Coach.near_rail(G.objects, int(p.pot)):
			# a ball against the cushion rattles in the jaws when the pull is a little off COACH's pace (owner
			# 2026-12-24: green on a rail ball "always end up giggling the pocket and never enters"; probe: 5 of 52
			# 8-ball ones missed 1-2 points either side, none of 100 off the rail): before the pull, its green needs that room too
			# every point out to RAIL_PACE: a rail pot can drop at 28 and 30 and rattle at 29 (second review F57-2)
			for dp in RAIL_PACES:
				tries.append([a0, clampf(pw + dp, 2.0, 100.0)])
		if _margin_memo.get("_for", "") != plan_for:
			_margin_memo = {"_for": plan_for}
		for t in tries:
			var mk := "%s|%s|%.4f|%.2f|%.3f|%.3f" % [p.pot, p.aim, float(t[0]), float(t[1]), G.top, G.side]
			if not _margin_memo.has(mk):
				G.angle = float(t[0])
				var okv: bool = _sim_pot_ok(p, float(t[1]), G.top, G.side, false).ok
				G.angle = a0
				if _margin_memo.size() > 160:
					_margin_memo = {"_for": plan_for}   # full: start again, keeping the result just found (second review R49-1)
				_margin_memo[mk] = okv
			if not _margin_memo.get(mk, false):
				margin_ok = false
				break
	_verify_ms = Time.get_ticks_msec()
	var ok: bool = res.ok and margin_ok
	_cache = {"k": k, "plan": plan_for, "pot": p.pot, "aim": p.aim, "ang": G.angle, "pw": pw, "top": G.top, "side": G.side, "charging": G.charging,
		"pmargin": HELD_POWER if G.charging else 0.0, "amargin": am, "ok": ok, "fine": res.ok and not margin_ok, "spot": res.spot, "track": res.track, "inPocket": res.inPocket, "w_end": res.w_end, "extra_hit": res.extra_hit}
	return ok

var _margin_memo := {}
## The hair either side that a green needs: AIM_MARGIN, or a quarter of the plan's own pot window when that is
## narrower (a long snooker cut or a bank that COACH found only a 0.1 degree window for could otherwise never go
## green even played exactly; first review R49-3).
static func aim_margin(p: Dictionary) -> float:
	var wd := float(p.get("width", 0.0)) if p.get("width") != null else 0.0
	return minf(AIM_MARGIN, wd / 4.0) if wd > 0.0 else AIM_MARGIN

## While a snooker drag is paced, the last answer stands only if it still covers this aim: a green that was checked
## a hair either side (AIM_MARGIN) still holds for an aim inside that hair at the same pace and spin; anything else
## shows gold until the next check (it used to show the last aim's green for an aim that misses).
func _held_green(p) -> bool:
	if not _cache.get("ok", false) or not _cache.has("ang") or _cache.get("plan") != plan_for:
		return false
	if p != null and (_cache.get("pot") != p.pot or _cache.get("aim") != p.aim):
		return false   # the plan was replaced (the fine pass) since the last check
	if bool(_cache.get("charging", false)) != G.charging:
		return false
	# pulling: the check covered its own power +-POWER_MARGIN
	if G.charging and absf(G.power - float(_cache.pw)) > float(_cache.get("pmargin", 0.0)):
		return false
	return absf(_adiff(G.angle, float(_cache.ang))) <= float(_cache.get("amargin", 0.0)) \
		and is_equal_approx(float(_cache.top), G.top) and is_equal_approx(float(_cache.side), G.side)

## The ball COACH wants potted, as it really runs with the player's own aim, pace and spin: up to the pocket or where it stops.
func _track(r: Dictionary, p: Dictionary):
	var tracks = r.get("tracks")
	if tracks == null:
		return null
	var c = Coach._first_cue(r.events)
	if c == null or not (int(p.id) in c.balls.map(func(v): return int(v))):
		return null
	var idx := -1
	for i in G.objects.size():
		if int(G.objects[i].id) == int(p.pot):
			idx = i + 1
	if idx < 0:
		return null
	var rails: Array = r.events.filter(func(e): return e.type == "rail" and not e.jaw and int(e.ball) == int(p.pot) and e.t > c.t)
	var rl = rails[0] if p.get("mode") != "bank" and rails.size() else null
	if p.get("mode") == "bank" and rails.size():
		# bank: after its own cushion the line ends at the next contact, jaw included, so a missed bank shows one
		# bounce instead of zigzagging round the table like loose wool
		var b1: float = rails[0].t
		for e in r.events:
			if e.type == "rail" and int(e.ball) == int(p.pot) and e.t > b1:
				rl = e
				break
	var pe = null
	for e in r.events:
		if e.type == "pot" and int(e.ball) == int(p.pot):
			pe = e
			break
	var t_end: float = rl.t if rl != null and (pe == null or rl.t < pe.t) else INF
	var R: float = Phys.R
	var T: PackedFloat64Array = tracks[idx]
	var pts := []
	var last = null
	var length := 0.0
	var pk = Guide._pocket(int(pe.pocket)) if pe != null and pe.get("pocket") != null else null
	var i := 0
	while i + 2 < T.size():
		var t := T[i]
		var x := T[i + 1]
		var y := T[i + 2]
		i += 3
		if t > t_end:
			pts.append([rl.get("bx", x), rl.get("by", y)])
			break
		if pk != null and (t >= pe.t or Vector2(x - pk[0], y - pk[1]).length() < 2.4 * R):
			# into the pocket: no wiggle inside the hole, the line runs on along the ball's heading to the hole's centre
			if t < pe.t:
				pts.append([x, y])
			if pts.size():
				var e: Array = pts[-1]
				var bk: Array = pts[0]
				for j in range(pts.size() - 1, -1, -1):
					if Vector2(pts[j][0] - e[0], pts[j][1] - e[1]).length() >= 2.5:
						bk = pts[j]
						break
				var hx: float = e[0] - bk[0]
				var hy: float = e[1] - bk[1]
				var hl := Vector2(hx, hy).length()
				if hl > 0:
					var dd := minf(2.4 * R, Vector2(pk[0] - e[0], pk[1] - e[1]).length())
					pts.append([e[0] + hx / hl * dd, e[1] + hy / hl * dd])
				else:
					pts.append([pk[0], pk[1]])
			break
		if last == null or Vector2(x - last[0], y - last[1]).length() >= .8:
			if last != null:
				length += Vector2(x - last[0], y - last[1]).length()
			last = [x, y]
			pts.append(last)
			if length > Phys.W * 1.3:
				break
	return pts if pts.size() > 1 else null

## The pull matches COACH's: inside the plan's frame (core/coach.gd _pace_band: the paces whose leave still holds),
## +-3 for plans without one (safeties, kicks, breaks, a pace whose own leave is poor)
static func pull_in_band(p: Dictionary, pw: float) -> bool:
	var b = p.get("pw_band")
	if b is Array and b.size() == 2:
		return pw >= float(b[0]) - 1e-3 and pw <= float(b[1]) + 1e-3   # float slack only: .05 let an unchecked pull go green (second review F60-3)
	return absf(pw - float(p.power)) <= 3.0

## "40.3%" and "40.1%" for a narrow frame, whole numbers otherwise (brief §5): the words match the bar
static func _pull_words(p: Dictionary, pw: float) -> Array:
	var b = p.get("pw_band")
	var HudS = load("res://scenes/game/hud.gd")
	var said: float = HudS.attainable(float(p.power), b)
	if HudS.fine_at(pw, b) or HudS.fine_at(said, b):   # both numbers alike: "40.3%" beside "40.0%", never beside "40%"
		return ["%.1f%%" % snappedf(pw, .1), "%.1f%%" % snappedf(said, .1)]
	return [HudS.power_text(pw, b), HudS.power_text(said, b)]

## The after-shot words: outside COACH's frame (a green pull 5 points off was told it used the wrong power: first
## review R60-6), 4 points off for plans without one
static func _pull_off(p: Dictionary, pw: float) -> bool:
	var b = p.get("pw_band")
	if b is Array and b.size() == 2:
		return not pull_in_band(p, pw)
	return absf(pw - float(p.power)) > 4

func status():
	var p = plan
	if not on or p == null or not p.has("aim"):
		return null
	var is_bank_or_combo: bool = str(p.get("mode", "direct")) in ["bank", "combo", "kiss"]
	var tol: float = (12.0 if is_bank_or_combo else 10.0) if p.kind == "pot" and p.get("pot") != null else maxf(float(p.get("tol", 0.5)), 0.5)
	if p.kind == "pot" and p.get("id") != null:
		for tb in G.objects:
			if int(tb.id) == int(p.id) and tb.get("active", true) != false:
				var gap := maxf(0.0, Vector2(float(tb.x) - float(G.cue.x), float(tb.y) - float(G.cue.y)).length() - 2.0 * Phys.R)
				if gap < 25.0:
					tol = maxf(tol, clampf(2.0 * rad_to_deg(atan2(Phys.R, maxf(gap, 0.5))), 10.0, 22.0))
				break
	if p.get("place") != null:
		# the shot is from the ring, not from here: no green, and no spin or power prompts yet (first review R50-5)
		return {"pots": false, "aim": false, "spin": true, "power": true}
	var pots: bool = absf(_adiff(G.angle, p.aim)) <= tol and verified(p)
	return {"pots": pots, "aim": pots, "spin": Coach.spin_axis_ok(G.top, float(p.top)) and Coach.spin_axis_ok(G.side, float(p.get("side", 0.0))), "power": G.charging and pull_in_band(p, G.power)}

# ---------------------------------------------------------------- marks on the table
## Gold (or green when matched) marks: the ghost ball where the white must strike, the ball's path, and where the
## white finishes. Returns true when COACH drew (the normal white finish spot is then left out).
var _draw_why := ""   # test builds: last reason the guide was / was not drawn (logged once per change)
var drawn := 0        # times the guide was drawn (tests)
var last_ghost = null  # where the last AIM HERE ring was drawn (tests)
var _no_line_logged := ""   # test builds: the table a missing gold line was last logged for
var last_place = null   # where the last PLACE WHITE HERE ring was drawn (tests)

## Ball in hand: the ring where the white goes, a line from it to where it strikes the ball, and the ball's way in.
func _draw_place(g, p: Dictionary) -> bool:
	var R: float = Phys.R
	var at := [float(p.place.x), float(p.place.y)]
	last_place = at
	g.ring(at, R, 1.6 * g.px * 1.6, GOLD, 40)
	g.ring(at, R * 1.45, 1.0 * g.px * 1.6, Color(GOLD, .55), 40)
	var target = null
	for b in G._active():
		if int(b.id) == int(p.id):
			target = b
	var marks := []
	var sp: Vector2 = G.cam.unproject_position(Vector3(at[0], R, at[1]))
	var rp: float = (G.cam.unproject_position(Vector3(at[0] + R * 1.45, R, at[1])) - sp).length()
	marks.append(["PLACE WHITE HERE", sp + Vector2(0, -rp - 16), GOLD])
	if target != null:
		var a := deg_to_rad(float(p.aim))
		var u := Vector2(cos(a), sin(a))
		var rel := Vector2(float(target.x) - at[0], float(target.y) - at[1])
		var t := rel.dot(u)
		var dd := rel.length_squared() - t * t
		if t > 0 and dd <= 4 * R * R:
			var k := maxf(0.0, t - sqrt(maxf(0.0, 4 * R * R - dd)))
			g.line([[at[0] + u.x * R * 1.5, at[1] + u.y * R * 1.5], [at[0] + u.x * k, at[1] + u.y * k]], Color(GOLD, .85), 2.2, true, 0.09)
		g.ring([target.x, target.y], R * 1.45, 1.4 * g.px * 1.6, GOLD, 40)
		# the ball that goes in, on its own path (a combination, bank or kiss: objPath), else straight to the pocket
		if p.get("objPath") != null:
			g.line(p.objPath.map(func(q): return [q.x, q.y]), Color(GOLD, .6), 2.0, true, 0.09)
		elif p.get("pocket") != null and p.get("pot") != null:
			var pb = null
			for b in G._active():
				if int(b.id) == int(p.pot):
					pb = b
			if pb != null:
				g.line([[pb.x, pb.y], Guide._pocket(int(p.pocket))], Color(GOLD, .6), 2.0, true, 0.09)
	G.hud.coach_marks(marks)
	return true

# the white's own path to the first ball it meets when no ball is straight ahead, off any cushion, with the cushion
# it meets first. Cached per plan and aim. draw() shows it; _dock_point keeps the card off its HIT CUSHION HERE ring
# (second review F59-1: the card covered the new ring at 2340x1080, docked before draw() had filled the cache)
func _fallback(p: Dictionary, aim: float, cue: Dictionary, target) -> Dictionary:
	var R: float = Phys.R
	var fb_key := "%s|%.4f|%.2f|%.2f" % [plan_for, aim, float(p.get("top", 0.0)), float(p.get("side", 0.0))]
	if _fb_cache.k != fb_key:
		var fb_pts: Array = []
		var fb_ghost = null
		var fb_rail = null
		var r_fb := Phys.simulate({"game": G.game, "cue": cue, "objects": G.objects, "angle": aim, "power": float(p.get("power", 40.0)), "top": float(p.get("top", 0.0)), "side": float(p.get("side", 0.0)), "track": true, "record": false})
		var fc_fb = Coach._first_cue(r_fb.events)
		if fc_fb != null and r_fb.get("tracks") is Array and r_fb.tracks.size() > 0:
			var t_fb := float(fc_fb.get("t", 0.0))
			var tr0: PackedFloat64Array = r_fb.tracks[0]
			var j := 0
			while j + 2 < tr0.size():
				if tr0[j] > t_fb + 0.001:
					break
				var p0 := [tr0[j + 1], tr0[j + 2]]
				if fb_pts.is_empty() or Vector2(p0[0] - fb_pts[-1][0], p0[1] - fb_pts[-1][1]).length() > 0.35:
					fb_pts.append(p0)
				j += 3
			if fb_pts.size() > 1:
				fb_ghost = fb_pts[-1]
			for e in r_fb.events:
				if str(e.get("type", "")) == "rail" and int(e.get("ball", -1)) == 0 and float(e.get("t", 0.0)) < t_fb and not e.get("jaw", false):
					fb_rail = [float(e.bx), float(e.by)]
					break
		elif target != null:
			var rel_fb := Vector2(float(target.x) - float(cue.x), float(target.y) - float(cue.y))
			var dir_fb := rel_fb.normalized()
			if dir_fb.length() > 0.1:
				var k_fb := maxf(0.0, rel_fb.length() - 2.0 * R)
				fb_ghost = [float(cue.x) + dir_fb.x * k_fb, float(cue.y) + dir_fb.y * k_fb]
		_fb_cache = {"k": fb_key, "path": fb_pts, "ghost": fb_ghost, "rail": fb_rail}
	return _fb_cache

func draw(g, guide_on: bool) -> bool:
	var p = plan
	if not on or p == null or not p.has("aim") or G.playing:
		if App.LOCAL_BUILD and on:
			var why := "no plan" if p == null else ("no aim (%s)" % p.get("kind") if not p.has("aim") else "shot running")
			if why != _draw_why:
				_draw_why = why
				print("CUELAB_COACH not drawn: " + why)
		G.hud.coach_marks([])
		return false
	drawn += 1
	if p.get("place") != null:
		return _draw_place(g, p)
	if App.LOCAL_BUILD and _draw_why != "drawn":
		_draw_why = "drawn"
		print("CUELAB_COACH drawn: kind=%s id=%s pot=%s pocket=%s guide=%s" % [p.get("kind"), p.get("id"), p.get("pot"), p.get("pocket"), guide_on])
	var s = status()
	var R: float = Phys.R
	# Green marks are the player's own shot: the AIM HERE ring goes where their line meets the ball (it stayed on
	# COACH's line, up to 4.5 degrees away: green beside the line, 2026-12-16). Gold marks show COACH's suggestion.
	var a := deg_to_rad(G.angle if s.aim else float(p.aim))
	var dx := cos(a)
	var dy := sin(a)
	var cue: Dictionary = G.cue
	var target = null
	for b in G._active():
		if int(b.id) == int(p.id):
			target = b
	var ghost = null
	if target != null:
		var fx: float = target.x - cue.x
		var fy: float = target.y - cue.y
		var t := fx * dx + fy * dy
		var dd := fx * fx + fy * fy - t * t
		var r2 := 4 * R * R
		if t > 0 and dd <= r2:
			var k := maxf(0.0, t - sqrt(maxf(0.0, r2 - dd)))
			ghost = [cue.x + dx * k, cue.y + dy * k]
	var cue_path: Array = []
	var rail_at = null   # where the white meets the first cushion on its way to the first ball
	# no ball straight ahead: the white's own path to the first ball it meets, off any cushion. Safeties too: COACH
	# plays the Professional's safeties, some off a cushion when the white is snookered, and they showed no line at all
	# (owner 2026-12-24, UK 8-ball: "why did you take out the guide line to find a ball with the rail")
	if ghost == null and (p.kind == "pot" or (p.kind == "safety" and not p.get("away", false))) and p.has("aim") and guide_on:
		_fallback(p, float(G.angle) if s.aim else float(p.aim), cue, target)
		cue_path = _fb_cache.path
		ghost = _fb_cache.ghost
		rail_at = _fb_cache.get("rail")
	last_ghost = ghost
	if App.LOCAL_BUILD and guide_on and ghost == null and target != null and p.kind == "pot" and _no_line_logged != plan_for:
		# test builds: COACH's gold line could not be drawn for a pot (phone 2026-12-18, snooker: card and ring, no
		# line). The whole table, to rebuild it: logcat tag godot
		_no_line_logged = plan_for
		print("CUELAB_COACH no gold line: game=%s aim=%.4f angle=%.4f id=%s pot=%s pocket=%s cue=%.3f,%.3f phase=%s balls=%s" % [G.game, float(p.aim), G.angle,
			p.id, p.get("pot"), p.get("pocket"), float(cue.x), float(cue.y), G.match_state.get("phase"), ";".join(G._active().map(func(b): return "%d:%.3f,%.3f" % [int(b.id), float(b.x), float(b.y)]))])
	var col := GREEN if s.aim else GOLD
	var marks := []
	var ring := func(c: Array, rad: float, ok: bool, label: String, away = null):
		var cc := GREEN if ok else GOLD
		g.ring(c, rad, 1.6 * g.px * 1.6, cc, 40)
		if label != "":
			var sp: Vector2 = G.cam.unproject_position(Vector3(c[0], R, c[1]))
			var rp: float = (G.cam.unproject_position(Vector3(c[0] + rad, R, c[1])) - sp).length()
			var off := Vector2(0, -rp - 16)
			if away != null:
				var ap: Vector2 = G.cam.unproject_position(Vector3(away[0], R, away[1]))
				var u := (sp - ap).normalized() if (sp - ap).length() > 0 else Vector2.UP
				off = u * (rp + 34)
			marks.append([label, sp + off, cc])
	var tring := func(b, cc: Color): g.ring([b.x, b.y], R * 1.45, 1.4 * g.px * 1.6, cc, 40)
	var arrow := func(pts: Array, cc: Color):
		g.line(pts, cc, 3.0, false, 0.09)
		var n := pts.size()
		var e: Array = pts[n - 1]
		var f: Array = pts[maxi(0, n - 4)]
		var l := Vector2(e[0] - f[0], e[1] - f[1]).length()
		if l > 0:
			var ux: float = (e[0] - f[0]) / l
			var uy: float = (e[1] - f[1]) / l
			var h: float = 9 * g.px
			var w: float = 6 * g.px
			g.line([[e[0] - ux * h - uy * w, e[1] - uy * h + ux * w], [e[0] + ux * h * .2, e[1] + uy * h * .2], [e[0] - ux * h + uy * w, e[1] - uy * h - ux * w]], cc, 3.0, false, 0.09)
	if p.kind == "kick" and p.has("path"):
		var pts: Array = p.path.map(func(q): return [q.x, q.y])
		g.line(pts, col, 2.2, true, 0.07)
		if target != null:
			tring.call(target, col)
		if pts.size() > 2:
			ring.call(pts[1], R * .9, s.aim, "HIT CUSHION HERE", [2 * pts[1][0] - Phys.W / 2, 2 * pts[1][1] - Phys.H / 2])
		G.hud.coach_marks(marks)
		return true
	# Snooker touching ball, played away from it: there is no ball ahead to aim at, so the line shows the white's
	# own path, off any cushion, to where it stops (second review F57-1: the card said "roll the white away" and the
	# table showed no direction at all; a straight line as long as the roll ran through the cushion, 2026-12-24)
	if p.kind == "safety" and p.get("away", false) and guide_on:
		var aw_aim := float(G.angle) if s.aim else float(p.aim)
		var aw_key := "%s|%.4f|%.2f" % [plan_for, aw_aim, float(p.get("power", 26.0))]
		if _away_cache.k != aw_key:
			var aw_pts: Array = [[cue.x, cue.y]]
			var r_aw := Phys.simulate({"game": G.game, "cue": cue, "objects": G.objects, "angle": aw_aim, "power": float(p.get("power", 26.0)), "top": float(p.get("top", 0.0)), "side": float(p.get("side", 0.0)), "track": true, "record": false})
			if r_aw.get("tracks") is Array and r_aw.tracks.size() > 0:
				var tr_aw: PackedFloat64Array = r_aw.tracks[0]
				var j := 0
				while j + 2 < tr_aw.size():
					var q := [tr_aw[j + 1], tr_aw[j + 2]]
					if Vector2(q[0] - aw_pts[-1][0], q[1] - aw_pts[-1][1]).length() > 0.35:
						aw_pts.append(q)
					j += 3
			if aw_pts.size() < 2:
				aw_pts.append([cue.x + dx * 4.0 * R, cue.y + dy * 4.0 * R])
			_away_cache = {"k": aw_key, "path": aw_pts}
		g.line(_away_cache.path, Color(col, .85), 2.2, true, 0.09)
		if target != null:
			tring.call(target, col)
		G.hud.coach_marks(marks)
		return true
	# Steady gold guide (never flashes jarring orange/red); smoothly turns green when aim matches.
	if cue_path.size() > 1 and guide_on:
		g.line(cue_path, Color(col, .85), 2.2, true, 0.09)
	elif ghost != null and guide_on:
		g.line([[cue.x, cue.y], ghost], Color(col, .85), 2.2, true, 0.09)
	if target != null:
		if p.get("objPath") != null:
			var pts: Array = p.objPath.map(func(q): return [q.x, q.y])
			arrow.call(pts, col)
			tring.call(target, col)
		elif p.kind != "safety" and p.get("pocket") != null:
			var pk := Guide._pocket(int(p.pocket))
			var ux: float = pk[0] - target.x
			var uy: float = pk[1] - target.y
			var l := Vector2(ux, uy).length()
			if l > 0:
				ux /= l
				uy /= l
				arrow.call([[target.x + ux * R * 1.6, target.y + uy * R * 1.6], [pk[0] - ux * R * 1.4, pk[1] - uy * R * 1.4]], col)
			tring.call(target, col)
		else:
			tring.call(target, col)
	if ghost != null and guide_on:
		ring.call(ghost, R, s.aim, "AIM HERE", [target.x, target.y] if target != null else null)
		if rail_at != null:
			ring.call(rail_at, R * .9, s.aim, "HIT CUSHION HERE", [2 * rail_at[0] - Phys.W / 2, 2 * rail_at[1] - Phys.H / 2])
	elif ghost != null and target != null and G.lessons.active():
		# Contact point lesson (GUIDE off): the gold dot on the ball, where the white must strike it
		g.disc([(ghost[0] + target.x) / 2, (ghost[1] + target.y) / 2], R * .3, col, 18, R * 2 + .1)
	# The game draws the single current-shot finish using its full physics predictor.
	if p.kind == "pot":
		_route_marks(marks, ghost if guide_on else null)
	G.hud.coach_marks(marks)
	return true

## COACH's plan on the table (user 2026-12-15): a gold "1" beside the ball to pot now, then "2" (and in practice
## pool every ball, in COACH's clearance order) in white, so the player can follow and check the plan.
## Every mode and snooker too (user 2026-12-17). A ball the order comes back to (a snooker colour, back on its spot)
## carries all its numbers in one label ("2 & 4"); checked numbers and estimated ones never share a label.
func _off_spot(id: int) -> bool:
	var sp: Dictionary = Rules.snooker_spots()
	if not sp.has(id):
		return false
	var off := false
	for b in G._active():
		var gap := Vector2(float(b.x) - float(sp[id].x), float(b.y) - float(sp[id].y)).length()
		if int(b.id) == id:
			off = gap > Phys.R
		elif gap < 2.0 * Phys.R:
			return false   # another ball covers the spot: the colour goes elsewhere, keep its numbers by it (F59-3)
	return off
func _route_marks(marks: Array, ghost = null) -> void:
	var route: Array = plan.get("route", [])
	var R: float = Phys.R
	var checked := int(plan.get("route_checked", 1))
	var groups := []   # [first k, ball id, numbers, checked]
	var at_key := {}
	for k in route.size():
		# a snooker colour potted earlier in the route is back on its spot by then: its number goes there, not beside the
		# ball where it lies now (owner 2026-12-24: "3 & 10" sat on the cushion by the pink at the pocket)
		# (a colour already on its spot keeps one "2 & 4" label: first review R59-1)
		var respot: bool = G.game == "snooker" and int(route[k]) >= 16 and route.slice(0, k).has(route[k]) and _off_spot(int(route[k]))
		var key := "%d:%s:%s:%s" % [int(route[k]), k < checked, k == 0, respot]   # the gold 1 stands alone (review R24-F2)
		if at_key.has(key):
			groups[at_key[key]][2].append(k + 1)
			continue
		at_key[key] = groups.size()
		groups.append([k, int(route[k]), [k + 1], k < checked, respot])
	var spots: Dictionary = Rules.snooker_spots() if G.game == "snooker" else {}
	for grp in groups:
		var k: int = grp[0]
		var ball = null
		for b in G._active():
			if int(b.id) == int(grp[1]):
				ball = b
		if ball == null:
			continue
		if grp[4] and spots.has(int(grp[1])):
			ball = spots[int(grp[1])]
		var sp: Vector2 = G.cam.unproject_position(Vector3(ball.x, R, ball.y))
		var rp: float = (G.cam.unproject_position(Vector3(ball.x + R, R, ball.y)) - sp).length()
		var away := Vector2.UP
		if k == 0:
			# AIM HERE and the pot arrow sit beside the first ball: put its number on the side away from both
			var push := Vector2.ZERO
			if ghost != null:
				push += (sp - G.cam.unproject_position(Vector3(ghost[0], R, ghost[1]))).normalized()
			if plan.get("pocket") != null:
				var pk := Guide._pocket(int(plan.pocket))
				push += (sp - G.cam.unproject_position(Vector3(pk[0], R, pk[1]))).normalized()
			if push.length() > .1:
				away = push.normalized()
		# first free spot (above, below, left, right) that does not touch a word already on the table (AIM HERE...)
		# the same ball twice in the route ("2 & 4": the black after two reds); a middle dot read as a decimal on the
		# phone ("2.4", owner 2026-12-23)
		var label := " & ".join(grp[2].map(func(v): return str(v)))
		var at := sp + away * (rp + 20)
		for dir in [away, Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
			var c: Vector2 = sp + dir * (rp + 20)
			# both labels' half widths (a "2 & 4" is wider than a "2": review R24-F2)
			if not marks.any(func(m): return absf(m[1].x - c.x) < 3.5 * (str(m[0]).length() + label.length()) + 16.0 and absf(m[1].y - c.y) < 26.0):
				at = c
				break
		# 1 and a simulation-checked 2 in full; the rest of the order is an estimate: dimmer and smaller (review R2)
		if grp[3]:
			marks.append([label, at, GOLD if k == 0 else Color.WHITE, 21])
		else:
			marks.append([label, at, ESTIMATED, 17])

## The shot is over: no words from COACH after it (user 2026-12-15: the after-shot line is not needed), the
## advice is simply replanned for the next shot. review_line stays for the help answers and its tests.
func shot_finished(_result: Dictionary, _verdict: Dictionary) -> void:
	pending_review = null

static func review_line(saved: Dictionary, result: Dictionary, verdict: Dictionary) -> String:
	var p: Dictionary = saved.plan
	if verdict.get("winner") == "cpu": return "Frame lost: " + str(verdict.get("message", "check the final-ball rules")).left(100)
	if verdict.get("foul"):
		return "Foul: " + str(verdict.foul).trim_prefix("Foul: ").left(110)
	if not Coach._on(result.end[0]): return "The white went in. Hit softer, or hit the white low so it stops."
	var first = Coach._first_cue(result.events)
	if first == null: return "You missed every ball. Check where the white should hit first."
	if not (int(p.id) in first.balls.map(func(v): return int(v))):
		return "You hit a different ball first. Line up the gold ring first."
	var target = Coach._find(result.end, int(p.get("pot", p.id)))
	var potted: bool = target != null and not Coach._on(target)
	if p.kind == "pot" and not potted:
		if _pull_off(p, float(saved.power)):
			return "Missed. You used %s power; COACH said %s." % _pull_words(p, float(saved.power))
		if absf(saved.top - p.top) > .3 or absf(saved.side - p.get("side", 0.0)) > .3:
			return "Missed. Your spin was different. Match the spin mark, then aim again."
		var aim_error := absf(_adiff(saved.get("angle", p.get("aim", 0.0)), p.get("aim", 0.0)))
		if aim_error > .1: return "Missed. Your aim was %.1f° off COACH's line." % aim_error
		return "Missed, though you played it as shown. That pot was very tight."
	if _pull_off(p, float(saved.power)):
		return "%s You used %s power; COACH said %s for the next shot." % (["Potted." if potted else "Good hit."] + _pull_words(p, float(saved.power)))
	if absf(saved.top - p.top) > .3 or absf(saved.side - p.get("side", 0.0)) > .3:
		return "Potted, but with different spin, so the white went somewhere else." if potted else "Your spin was different, so the white took another path."
	if p.get("finish") != null:
		var distance := Vector2(result.end[0].x - p.finish.x, result.end[0].y - p.finish.y).length()
		if distance > preload("res://scenes/game/lessons.gd").finish_tolerance(p, Phys.W / 224.0):
			return "%s The white stopped %d cm from COACH's spot." % ["Potted." if potted else "Good hit.", roundi(distance)]
	return "Potted, and the white stopped where COACH said." if potted else "Good hit, and the white stopped where COACH said."
