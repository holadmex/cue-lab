extends Node
## Usage statistics (tracking brief 25 Dec §2): a small, fixed dictionary of events sent through the CueLabStore
## Android plugin to Firebase Analytics. Every name, parameter and value is from the lists below; nothing a player
## typed or chose as a name, no chat or COACH question, room code, purchase token, referrer string or other
## identifier can be sent (the plugin checks the same rules again: MetricsGate.java).
##
## Off unless the build carries a Firebase configuration (an uncommitted firebase.local.cfg at export) and the
## player allows it (Google's consent form where it applies, and Settings > Share usage statistics). Editor, tests,
## iPhone and unconfigured local builds send nothing; every call here is then only kept in `sent` for tests.
##
## Automatic Firebase events are reused and never repeated by hand: first_open (the retention cohorts),
## session_start, in_app_purchase (Google Play's own purchase record, with its price and currency), and AdMob's
## ad_impression once AdMob is linked. Cue Lab's own events start with cl_ and carry no money values, so no revenue
## is ever counted twice.
##
## Event dictionary (docs/analytics.md has the same table with trigger points):
##   cl_match_start        board, mode, level           a frame is racked (once per frame; an online resume is the same frame)
##   cl_match_end          board, mode, level, result, coach, ended   the result card (once per frame); ended is
##                                                      "forfeit" for an online frame left on purpose (a loss), else "played"
##   cl_first_match_complete board, mode                 the first frame played to its result on this install (once per
##                                                      install; never a forfeit, recheck 26 Dec §5)
##   cl_coach_advice       board, mode                  COACH shows its first plan in a frame (once per frame)
##   cl_lesson_complete    board, lesson                a lesson finished (once per board and lesson per install)
##   cl_bank_use           board, mode                  BANK switched on in a frame (once per frame)
##   cl_tournament_entry   board, level                 the first round of a tournament is racked (once per tournament)
##   cl_tournament_end     board, level, outcome, round the tournament is won or the player is out (once per tournament)
##   cl_reward_earned      placement                    a rewarded ad reports its reward (once per ad request)
##   cl_reward_credited    placement                    the reward is given in the game (once per ad request)
##   cl_purchase_confirmed product                      Google Play confirms a new purchase (once per product per install;
##                                                      never for a restore, an "already owned" or a repeat callback)

const SAVE := "user://metrics.json"
const BOARDS := ["eight", "uk", "nine", "snooker"]
const MODES := ["practice", "cpu", "online", "tournament", "watch", "lesson", "clear"]
const LEVELS := ["easy", "medium", "hard", "pro", "none"]
const RESULTS := ["win", "loss", "cleared", "over", "aborted"]
const OUTCOMES := ["champion", "eliminated"]
const ENDED := ["played", "forfeit"]
const LABEL := "label"   # a code-chosen label: [a-z0-9_]{1,36}
const COUNT := "count"   # a whole number 0..1000
const EVENTS := {
	"cl_match_start": {"board": BOARDS, "mode": MODES, "level": LEVELS},
	"cl_match_end": {"board": BOARDS, "mode": MODES, "level": LEVELS, "result": RESULTS, "coach": COUNT, "ended": ENDED},
	"cl_first_match_complete": {"board": BOARDS, "mode": MODES},
	"cl_coach_advice": {"board": BOARDS, "mode": MODES},
	"cl_lesson_complete": {"board": BOARDS, "lesson": LABEL},
	"cl_bank_use": {"board": BOARDS, "mode": MODES},
	"cl_tournament_entry": {"board": BOARDS, "level": LEVELS},
	"cl_tournament_end": {"board": BOARDS, "level": LEVELS, "outcome": OUTCOMES, "round": COUNT},
	"cl_reward_earned": {"placement": LABEL},
	"cl_reward_credited": {"placement": LABEL},
	"cl_purchase_confirmed": {"product": LABEL},
}
const ONCE_KEEP := 400   # persisted once-keys kept (the oldest go first)

var sent: Array = []        # [name, params] of every accepted event, newest last (tests; at most 200)
var dropped: Array = []     # [name, why] of refused ones (tests)
var _once: Array = []       # persisted keys of once-per-frame / once-per-tournament events (unique ids; the oldest go)
var _install: Array = []    # persisted keys of once-per-install events (first match, each lesson, each product, each
							# tournament): never evicted, kept only once the plugin really logged the event
var _session := {}          # once-per-request keys of this run (ad requests are numbered per run)
var native = null           # the plugin, when it has the metrics calls
var status := {}            # the plugin's view: configured, enabled, opted_out, consent_required, test_harness
var acquisition := {}       # {source, medium, campaign, how} once the install referrer is read

func _ready() -> void:
	_load()
	if Engine.has_singleton("CueLabStore"):
		var n = Engine.get_singleton("CueLabStore")
		if App.native_has(n, "metricsEvent"):
			native = n
			n.store_event.connect(_on_native)
			n.metricsStart()   # the once-per-install referrer read (asynchronous: a "referrer" event)
			refresh_status()

func _on_native(kind: String, json: String) -> void:
	if kind == "referrer":
		var d = JSON.parse_string(json)
		if d is Dictionary:
			acquisition = {}
			for k in ["source", "medium", "campaign", "how"]:
				var v := str(d.get(k, "none"))
				acquisition[k] = v if _label_ok(v) else "none"
			App.log_line("CUELAB_METRICS referrer %s/%s/%s how=%s" % [acquisition.source, acquisition.medium, acquisition.campaign, acquisition.how])
	elif kind == "metrics_status":
		refresh_status()

func refresh_status() -> void:
	if native == null:
		status = {}
		return
	var d = JSON.parse_string(str(native.metricsStatus()))
	status = d if d is Dictionary else {}

## The Settings switch is offered only where there is something to switch: a configured build.
func available() -> bool:
	return bool(status.get("configured", false))

func sharing() -> bool:
	return available() and not bool(status.get("opted_out", false))

## Settings > Share usage statistics. Off stops collection at once and clears this install's analytics data.
func set_sharing(on: bool) -> void:
	if native != null:
		native.metricsOptOut(not on)
	refresh_status()

# ---------------------------------------------------------------- the event calls

static func board_of(g: String) -> String:
	return g if g in BOARDS else ("eight" if g == "empty" else "none")

static func level_of(d) -> String:
	var s := str(d)
	return s if s in LEVELS else "none"

func match_start(key: String, board: String, mode: String, level: String) -> void:
	log_event("cl_match_start", {"board": board, "mode": mode, "level": level}, "start:" + key)

## ended "forfeit": an online frame the player left on purpose after it started. It stays a loss in the results, but
## it is not a first finished match (recheck 26 Dec §5: one stroke and a quit used up the once-per-install event).
func match_end(key: String, board: String, mode: String, level: String, result: String, coach: int, ended := "played") -> void:
	if log_event("cl_match_end", {"board": board, "mode": mode, "level": level, "result": result, "coach": clampi(coach, 0, 1000), "ended": ended}, "end:" + key):
		if result != "aborted" and ended != "forfeit" and mode != "watch" and mode != "clear":   # a Clear Table pot is not a match
			log_event("cl_first_match_complete", {"board": board, "mode": mode}, "first_match")

func coach_advice(key: String, board: String, mode: String) -> void:
	log_event("cl_coach_advice", {"board": board, "mode": mode}, "coach:" + key)

## A lesson finished: lessons.gd's id is "<board>:<lesson key>" (eight:draw, snooker:position).
func lesson_done(id: String) -> void:
	var board := board_of(id.get_slice(":", 0))
	var key := id.get_slice(":", 1) if id.contains(":") else id
	if board == "none":
		board = "eight"
	log_event("cl_lesson_complete", {"board": board, "lesson": key if _label_ok(key) else "other"}, "lesson:" + board + ":" + key)

func bank_use(key: String, board: String, mode: String) -> void:
	log_event("cl_bank_use", {"board": board, "mode": mode}, "bank:" + key)

func tournament_entry(id: String, board: String, level: String) -> void:
	log_event("cl_tournament_entry", {"board": board, "level": level}, "tour_in:" + id)

func tournament_end(id: String, board: String, level: String, outcome: String, round_i: int) -> void:
	log_event("cl_tournament_end", {"board": board, "level": level, "outcome": outcome, "round": clampi(round_i, 0, 10)}, "tour_out:" + id)

func reward_earned(req_key: String, placement: String) -> void:
	log_event("cl_reward_earned", {"placement": placement}, "earn:" + req_key, true)

func reward_credited(req_key: String, placement: String) -> void:
	log_event("cl_reward_credited", {"placement": placement}, "credit:" + req_key, true)

func purchase_confirmed(product: String) -> void:
	log_event("cl_purchase_confirmed", {"product": product}, "buy:" + product)

# ---------------------------------------------------------------- the gate

static func _label_ok(v: String) -> bool:
	if v.length() < 1 or v.length() > 36:
		return false
	for ch in v:
		if not ((ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9") or ch == "_"):
			return false
	return true

## Checks one event against the dictionary. "" when it may be sent, else why not.
static func refusal(name: String, params: Dictionary) -> String:
	if not EVENTS.has(name):
		return "unknown event"
	var spec: Dictionary = EVENTS[name]
	for k in params:
		if not spec.has(k):
			return "unknown parameter " + str(k)
	for k in spec:
		if not params.has(k):
			return "missing parameter " + str(k)
		var v = params[k]
		var allowed = spec[k]
		if allowed is Array:
			if not (v is String) or not (v in allowed):
				return "%s not allowed for %s" % [str(v), k]
		elif allowed == COUNT:
			if not (v is int) or v < 0 or v > 1000:
				return "%s is not a count" % k
		elif not (v is String) or not _label_ok(v):
			return "%s is not a label" % k
	return ""

## once: a key already used sends nothing. Keys are saved at once (a frame resumed after a restart or a reconnection
## is not counted again), except session_only ones (ad requests, numbered afresh each run). Returns true when the
## event was accepted (sent to the plugin, or kept for tests).
func log_event(name: String, params: Dictionary, once := "", session_only := false) -> bool:
	var why := refusal(name, params)
	if why != "":
		dropped.append([name, why])
		push_warning("metrics: %s refused (%s)" % [name, why])
		return false
	var install := once != "" and not session_only and is_install_key(once)
	if once != "":
		if session_only:
			if _session.has(once):
				return false
			_session[once] = true
		elif install:
			if once in _install:
				return false
		else:
			if once in _once:
				return false
			_once.append(once)
			if _once.size() > ONCE_KEEP:
				_once = _once.slice(_once.size() - ONCE_KEEP)
			_save()
	sent.append([name, params.duplicate()])
	if sent.size() > 200:
		sent.pop_front()
	var logged := true
	if native != null:
		logged = bool(native.metricsEvent(name, JSON.stringify(params)))
	if install and logged:
		# only now: while collection is off (no consent yet, offline first launch, switched off) the first match,
		# a lesson or a purchase stays unsent and is sent the next time it happens with collection on
		_install.append(once)
		_save()
	return true

## Keys of events counted once per install: they may recur, so they are never evicted.
static func is_install_key(k: String) -> bool:
	return k == "first_match" or k.begins_with("lesson:") or k.begins_with("buy:") or k.begins_with("tour_")

func _load() -> void:
	if not FileAccess.file_exists(SAVE):
		return
	var d = JSON.parse_string(FileAccess.get_file_as_string(SAVE))
	if d is Dictionary and d.get("once") is Array:
		_once = d.once.filter(func(k): return k is String).slice(-ONCE_KEEP)
	if d is Dictionary and d.get("install") is Array:
		_install = d.install.filter(func(k): return k is String)

func _save() -> void:
	var f := FileAccess.open(SAVE, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"once": _once, "install": _install}))
