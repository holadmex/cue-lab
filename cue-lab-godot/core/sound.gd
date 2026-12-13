extends Node
## Table audio, ported from dist/sound.mjs: every sound is synthesised here from the same damped-resonance
## models and the same seeded random numbers (seed 91), so it carries no third-party licence.
## The app's recorded pocket.mp3 is a third-party sample: local builds only (App.LOCAL_BUILD) and only when
## local_audio/pocket.mp3 is present (gitignored; leave local_audio/ out of any store export). Else the synthesised drop.
##
## WebAudio's per-voice low-pass (Q .5 dB) is pre-rendered: each bank is filtered at a few cut-offs and
## play() picks the nearest one. The master bus gets the app's compressor (-10 dB, 4:1).

const RATE := 48000          # Android WebView AudioContext rate, so the noise draws line up with the app
const MAX_VOICES := 18
const RAIL_QUIET := 40.0
const BALL_QUIET := 6.0
const BALL_CUTS := [1400.0, 2200.0, 3000.0, 3800.0, 4600.0]
const RAIL_CUTS := [700.0, 1075.0, 1450.0, 1825.0, 2200.0, 2400.0]

var enabled := true
var silenced := false
var banks := {}              # name -> Array of PackedFloat32Array (raw)
var filtered := {}           # "name@cut" -> Array of AudioStreamWAV
var streams := {}            # name -> Array of AudioStreamWAV (unfiltered)
var _seed := 91
var _players: Array[AudioStreamPlayer] = []
var _last := {}
var _ready_banks := false
var _pocket_sample: AudioStream = null
const POCKET_SAMPLE := "res://local_audio/pocket.mp3"

func _ready() -> void:
	var master := AudioServer.get_bus_index("Master")
	var comp := AudioEffectCompressor.new()
	comp.threshold = -10
	comp.ratio = 4
	comp.attack_us = 3000
	comp.release_ms = 250
	AudioServer.add_bus_effect(master, comp)
	for i in MAX_VOICES:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	_builder = Thread.new()
	_builder.start(_build_all)
	_wait_build()

var _builder: Thread

func _wait_build() -> void:
	while _builder.is_alive():
		await get_tree().process_frame
	_builder.wait_to_finish()
	_builder = null
	_ready_banks = true

func _exit_tree() -> void:
	# the app can quit while the banks are still being built: join the thread before this node is freed
	if _builder != null and _builder.is_started():
		_builder.wait_to_finish()
		_builder = null

# ---------------------------------------------------------------- synthesis (sound.mjs buildBanks)
func _r() -> float:
	_seed = (_seed * 16807) % 2147483647
	return float(_seed) / 2147483647.0

static func _normalise(d: PackedFloat32Array) -> PackedFloat32Array:
	var peak := 0.0
	for v in d:
		peak = maxf(peak, absf(v))
	if peak > 0:
		for i in d.size():
			d[i] /= peak
	return d

## modes(): sum of damped sines [f, decay, amp, phase] + optional coloured noise, 0.4 ms attack.
func _modes(seconds: float, list: Array, noise) -> PackedFloat32Array:
	var n := ceili(RATE * seconds)
	var d := PackedFloat32Array()
	d.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		for m in list:
			v += m[2] * exp(-t / m[1]) * sin(TAU * m[0] * t + m[3])
		if noise != null:
			var white := _r() * 2 - 1
			lp += (white - lp) * noise.colour
			v += noise.amp * exp(-t / noise.decay) * (lp if noise.colour < 1 else white)
		d[i] = v * minf(1, t / .0004)
	return d

func _build_all() -> void:
	# Ball on ball: Hertzian contact pulse + short woody body + a little air.
	banks.ball = []
	for k in 6:
		var pulse := .00028 + _r() * .00008
		var f1 := 1150 + _r() * 350
		var f2 := 2100 + _r() * 400
		var f3 := 640 + _r() * 120
		var n := ceili(RATE * .07)
		var d := PackedFloat32Array()
		d.resize(n)
		var lp := 0.0
		for i in n:
			var t := float(i) / RATE
			var p := sin(PI * t / pulse) if t < pulse else 0.0
			var body := .55 * exp(-t / .0045) * sin(TAU * f1 * t) + .3 * exp(-t / .0025) * sin(TAU * f2 * t + 1) + .28 * exp(-t / .007) * sin(TAU * f3 * t)
			lp += ((_r() * 2 - 1) - lp) * .18
			var air := .22 * exp(-t / .012) * lp
			d[i] = 1.4 * p + body * minf(1, t / .0003) + air
		banks.ball.append(_normalise(d))
	banks.cue = []
	for k in 3:
		var list := [[1050 + _r() * 120, .012, 1.0, 0.0], [1900 + _r() * 200, .008, .55, 1.0], [2900 + _r() * 300, .005, .3, 2.0], [240 + _r() * 30, .03, .35, 0.0]]
		banks.cue.append(_normalise(_modes(.12, list, {"amp": .6, "decay": .003, "colour": .35})))
	banks.rail = []
	for k in 3:
		var list2 := [[118 + _r() * 20, .05, 1.0, 0.0], [210 + _r() * 30, .035, .5, 0.0], [720 + _r() * 80, .012, .18, 0.0]]
		banks.rail.append(_normalise(_modes(.22, list2, {"amp": 1.2, "decay": .02, "colour": .06})))
	var pk := _modes(.45, [[95.0, .09, 1.0, 0.0], [160.0, .05, .6, 0.0], [2400.0, .006, .25, 0.0]], {"amp": .8, "decay": .03, "colour": .05})
	for hit in [[.07, .45], [.13, .3], [.2, .18]]:
		var s := floori(hit[0] * RATE)
		var i := 0
		while i < RATE * .03 and s + i < pk.size():
			var t := float(i) / RATE
			pk[s + i] += hit[1] * exp(-t / .006) * sin(TAU * 3100 * t)
			i += 1
	banks.pocket = [_normalise(pk)]
	banks.tick = [_normalise(_modes(.05, [[1800.0, .008, 1.0, 0.0], [3600.0, .004, .3, 0.0]], null))]
	var ch := PackedFloat32Array()
	ch.resize(ceili(RATE * .6))
	for i in ch.size():
		var t := float(i) / RATE
		ch[i] = exp(-t / .18) * sin(TAU * 880 * t) * minf(1, t / .003) + (exp(-(t - .13) / .22) * sin(TAU * 1318.5 * (t - .13)) * .9 if t > .13 else 0.0)
	banks.chime = [_normalise(ch)]
	# Subtle low two-tone foul buzzer (220 Hz -> 165 Hz)
	var fl := PackedFloat32Array()
	fl.resize(ceili(RATE * .28))
	for i in fl.size():
		var t := float(i) / RATE
		var f := 220.0 if t < .12 else 165.0
		var dt := t if t < .12 else (t - .12)
		fl[i] = exp(-dt / .09) * (sin(TAU * f * t) + 0.35 * sin(TAU * f * 2.0 * t)) * minf(1, dt / .004)
	banks.foul = [_normalise(fl)]
	# Triumphant major arpeggio fanfare (C5 -> E5 -> G5 -> C6) for match & tournament wins
	var wf := PackedFloat32Array()
	wf.resize(ceili(RATE * .95))
	var notes := [[0.0, 523.25, .28, .7], [0.11, 659.25, .28, .75], [0.22, 783.99, .32, .85], [0.34, 1046.5, .55, 1.0]]
	for i in wf.size():
		var t := float(i) / RATE
		var v := 0.0
		for nt in notes:
			var start_t: float = float(nt[0])
			if t >= start_t:
				var dt: float = t - start_t
				var freq: float = float(nt[1])
				var dec: float = float(nt[2])
				var amp: float = float(nt[3])
				v += amp * exp(-dt / dec) * (sin(TAU * freq * dt) + 0.25 * sin(TAU * freq * 2.0 * dt)) * minf(1, dt / .005)
		wf[i] = v
	banks.fanfare = [_normalise(wf)]
	for name in banks:
		streams[name] = banks[name].map(func(d): return _wav(d))
	for cut in BALL_CUTS:
		filtered["ball@%d" % cut] = banks.ball.map(func(d): return _wav(_lowpass(d, cut)))
	for cut in RAIL_CUTS:
		filtered["rail@%d" % cut] = banks.rail.map(func(d): return _wav(_lowpass(d, cut)))

## WebAudio BiquadFilterNode "lowpass" with Q = .5 dB (RBJ cookbook; Q in dB -> linear 10^(Q/20)).
static func _lowpass(d: PackedFloat32Array, cut: float) -> PackedFloat32Array:
	var q := pow(10.0, 0.5 / 20.0)
	var w0 := TAU * cut / RATE
	var alpha := sin(w0) / (2 * q)
	var cw := cos(w0)
	var a0 := 1 + alpha
	var b0 := (1 - cw) / 2 / a0
	var b1 := (1 - cw) / a0
	var b2 := b0
	var a1 := -2 * cw / a0
	var a2 := (1 - alpha) / a0
	var out := PackedFloat32Array()
	out.resize(d.size())
	var x1 := 0.0
	var x2 := 0.0
	var y1 := 0.0
	var y2 := 0.0
	for i in d.size():
		var x := d[i]
		var y := b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
		x2 = x1
		x1 = x
		y2 = y1
		y1 = y
		out[i] = y
	return out

static func _wav(d: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(d.size() * 2)
	for i in d.size():
		bytes.encode_s16(i * 2, clampi(int(round(d[i] * 32767.0)), -32768, 32767))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	return w

# ---------------------------------------------------------------- playback (sound.mjs play / playShotEvent)
static func _nearest(cuts: Array, f: float) -> float:
	var best: float = cuts[0]
	for c in cuts:
		if absf(c - f) < absf(best - f):
			best = c
	return best

func play(bank: String, gain: float, rate := 1.0, lowpass := 0.0, min_gap := 0.0) -> void:
	if not enabled or not _ready_banks or gain <= .003:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if min_gap > 0 and now - float(_last.get(bank, -1.0)) < min_gap:
		return
	_last[bank] = now
	var list: Array
	if lowpass > 0 and bank == "ball":
		list = filtered["ball@%d" % _nearest(BALL_CUTS, lowpass)]
	elif lowpass > 0 and bank == "rail":
		list = filtered["rail@%d" % _nearest(RAIL_CUTS, lowpass)]
	else:
		list = streams.get(bank, [])
	if list.is_empty():
		return
	for p in _players:
		if not p.playing:
			p.stream = list[randi() % list.size()]
			p.pitch_scale = rate
			p.volume_db = linear_to_db(minf(1.2, gain))
			p.play()
			return
	# All 18 voices busy: like the app, drop this one.

static func _loud(speed: float, full: float) -> float:
	return pow(minf(1, maxf(0, speed) / full), .75)

func shot_event(e: Dictionary, game := "eight") -> void:
	if silenced:
		return
	var jitter := .95 + randf() * .1
	var speed := float(e.get("speed", 0.0))
	match e.type:
		"cue":
			play("cue", .25 + .75 * _loud(speed, 600), jitter)
		"contact":
			if speed < BALL_QUIET:
				return
			var v := _loud(speed, 500)
			play("ball", .1 + .9 * v, (.97 + randf() * .06) * (1.05 if game == "snooker" else 1.0), 1400 + v * 3200, .004)
		"rail":
			if speed < RAIL_QUIET:
				return
			var v2 := pow(minf(1, (speed - RAIL_QUIET) / (450 - RAIL_QUIET)), .8)
			play("rail", .04 + .85 * v2, jitter, 2400.0 if e.get("jaw", false) else 700 + v2 * 1500, .01)
		"pot", "scratch":
			_play_pocket()

## app playPocket: the recorded drop at gain .65 when the local sample is there, else the synthesised one.
func _play_pocket() -> void:
	if _pocket_sample == null and App.LOCAL_BUILD and ResourceLoader.exists(POCKET_SAMPLE):
		_pocket_sample = load(POCKET_SAMPLE)
	if _pocket_sample == null or not enabled:
		play("pocket", .8)
		return
	for p in _players:
		if not p.playing:
			p.stream = _pocket_sample
			p.pitch_scale = 1.0
			p.volume_db = linear_to_db(.65)
			p.play()
			return

func clock_tick(remaining: int) -> void:
	if not silenced:
		play("tick", .75 if remaining <= 5 else .45, 1.35 if remaining <= 5 else 1.0)

func turn_cue() -> void:
	if not silenced:
		play("chime", .5)

func foul_cue() -> void:
	if not silenced:
		play("foul", .55)

func win_fanfare() -> void:
	if not silenced:
		play("fanfare", .65)

## Menu open / app in background: stop everything at once.
func silence(on: bool) -> void:
	silenced = on
	if on:
		for p in _players:
			p.stop()
