extends Node
## Procedurally synthesised sound effects (no audio files).
##
##   Sfx.play(name, volume_db = 0, pitch = 1)    one-shot sound
##   Sfx.crowd(on, volume_db = -20)               crowd murmur bed on/off (and its base level)
##   Sfx.crowd_excite(level)                      swell the crowd (0..1); decays back by itself
##   Sfx.has_sound(name)                          true once a sound is synthesised
##
## Names: bat, edge, block, stumps, bounce (pitch), bounce_grass, catch, throw, whoosh,
## cheer (four), six, wicket, groan, ooh (near miss), appeal, applause, blip, select, back, whistle, bell.
##
## Short impact/UI sounds are built on the main thread at startup (~40 ms). Crowd sounds, the
## crowd loops, whistle and bell are built on a worker thread (~1 s) so startup stays fast; until
## they are ready, play() of those names is silently skipped and crowd() starts once the bed exists.
## The web build loads the same sounds ready-made instead (see _load_baked()).

const RATE := 32000          # impacts and UI blips
const CROWD_RATE := 22050    # crowd textures (band-limited anyway)
const VOICES := 12
const BAKED_DIR := "res://baked/sfx/"   # made by tools/bake_audio.gd for the web build
const IMPACT_SET := ["bat", "edge", "block", "stumps", "bounce", "bounce_grass", "catch", "throw", "whoosh",
		"blip", "select", "back"]
const CROWD_SET := ["crowd_bed", "crowd_roar", "cheer", "appeal", "whistle", "six", "wicket", "groan", "ooh",
		"applause", "bell"]

## Sounds that react to the crowd automatically when played.
const AUTO_EXCITE := {"cheer": 0.65, "six": 1.0, "wicket": 0.9, "appeal": 0.55, "applause": 0.45, "ooh": 0.3, "bat": 0.12}
## Sounds that get a tiny random pitch wobble so repeats don't sound robotic.
const JITTER := {"bat": 0.03, "edge": 0.04, "block": 0.04, "bounce": 0.05, "bounce_grass": 0.05,
		"catch": 0.05, "throw": 0.06, "whoosh": 0.06, "stumps": 0.03}

var startup_ms := 0.0        # main-thread synthesis time at startup
var crowd_ready_ms := 0.0    # worker-thread time for the crowd set

var _streams := {}
var _players: Array = []
var _player_started: Array = []
var _player_name: Array = []
var _crowd: AudioStreamPlayer
var _crowd_hi: AudioStreamPlayer
var _crowd_on := false
var _crowd_base_db := -20.0
var _excite := 0.0           # current crowd excitement (smoothed)
var _excite_target := 0.0
var _hold := 0.0
var _task_id := -1
var _abort := false
var _jit := RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_jit.seed = 4242
	_setup_buses()
	var t0 := Time.get_ticks_usec()
	var baked := _load_baked()
	if not baked:
		_build_impacts()
	startup_ms = (Time.get_ticks_usec() - t0) / 1000.0
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_players.append(p)
		_player_started.append(0)
		_player_name.append("")
	_crowd = AudioStreamPlayer.new()
	_crowd.bus = "SFX"
	add_child(_crowd)
	_crowd_hi = AudioStreamPlayer.new()
	_crowd_hi.bus = "SFX"
	add_child(_crowd_hi)
	if not baked:
		_task_id = WorkerThreadPool.add_task(_build_crowd_set, false, "Sfx crowd synthesis")


## Impacts and UI blips: short enough to build on the main thread.
func _build_impacts() -> void:
	_streams["bat"] = _wav(_gen_bat(), RATE, 0.95)
	_streams["edge"] = _wav(_gen_edge(), RATE, 0.85)
	_streams["block"] = _wav(_gen_block(), RATE, 0.8)
	_streams["stumps"] = _wav(_gen_stumps(), RATE, 0.95)
	_streams["bounce"] = _wav(_gen_bounce(), RATE, 0.8)
	_streams["bounce_grass"] = _wav(_gen_bounce_grass(), RATE, 0.6)
	_streams["catch"] = _wav(_gen_catch(), RATE, 0.85)
	_streams["throw"] = _wav(_gen_whoosh(0.32, 380.0, 1900.0, 11), RATE, 0.7)
	_streams["whoosh"] = _wav(_gen_whoosh(0.22, 600.0, 2600.0, 12), RATE, 0.6)
	_streams["blip"] = _wav(_gen_notes([[1568.0, 0.0, 0.045]], 0.25, 70.0), RATE, 0.45)
	_streams["select"] = _wav(_gen_notes([[1318.5, 0.0, 0.055], [1975.5, 0.055, 0.11]], 0.5, 22.0), RATE, 0.45)
	_streams["back"] = _wav(_gen_notes([[987.8, 0.0, 0.05], [659.3, 0.05, 0.1]], 0.5, 26.0), RATE, 0.42)


## Web build only: use the sounds saved by tools/bake_audio.gd, because without worker threads the crowd
## set would freeze the page while it's built. Returns false (synthesise as usual) if there are none.
func _load_baked() -> bool:
	if not OS.has_feature("web") or not ResourceLoader.exists(BAKED_DIR + CROWD_SET[0] + ".res"):
		return false
	for key: String in IMPACT_SET + CROWD_SET:
		_streams[key] = load(BAKED_DIR + key + ".res")
	return true


func _exit_tree() -> void:
	_abort = true
	if _task_id >= 0:
		WorkerThreadPool.wait_for_task_completion(_task_id)
		_task_id = -1
	# Leak-free exits go through Game.quit(), which calls shutdown() a few frames early
	# (the audio server only frees stopped playbacks during a main-loop frame).


## Silences everything at once (used by Game.quit() a few frames before exit, so the
## audio server can release its playbacks and nothing is reported as leaked).
func shutdown() -> void:
	_crowd_on = false
	for p in _players:
		(p as AudioStreamPlayer).stop()
	if _crowd:
		_crowd.stop()
		_crowd_hi.stop()


# ------------------------------------------------------------------ public API

func play(name: String, volume_db: float = 0.0, pitch: float = 1.0) -> void:
	if AUTO_EXCITE.has(name):
		crowd_excite(AUTO_EXCITE[name])
	if not _streams.has(name):
		return
	var j: float = JITTER.get(name, 0.0)
	if j > 0.0:
		pitch *= 1.0 + _jit.randf_range(-j, j)
	# Free voice, else steal the oldest; long crowd reactions are only stolen as a last resort.
	var best := -1
	var oldest := 1 << 62
	for i in _players.size():
		var p: AudioStreamPlayer = _players[i]
		if not p.playing:
			best = i
			break
		var st: int = _player_started[i]
		if AUTO_EXCITE.has(_player_name[i]) and _player_name[i] != "bat":
			st += 1 << 40
		if st < oldest:
			oldest = st
			best = i
	var pl: AudioStreamPlayer = _players[best]
	pl.stop()
	pl.stream = _streams[name]
	pl.volume_db = volume_db
	pl.pitch_scale = maxf(0.05, pitch)
	pl.play()
	_player_started[best] = Time.get_ticks_msec()
	_player_name[best] = name


func has_sound(name: String) -> bool:
	return _streams.has(name)


## True once the crowd set (built on a worker thread) is ready.
func crowd_ready() -> bool:
	return CROWD_SET.all(has_sound)


func crowd(on: bool, volume_db: float = -20.0) -> void:
	_crowd_base_db = volume_db
	_crowd_on = on
	if not on:
		_crowd.stop()
		_crowd_hi.stop()
		_excite = 0.0
		_excite_target = 0.0
	else:
		_start_crowd_if_ready()
	_apply_crowd_levels()


## Swell the crowd. level 0..1 (0.3 = interested murmur, 0.6 = a four, 1.0 = a six / big wicket).
## Repeated calls keep the higher level; it holds briefly then decays back to the murmur.
func crowd_excite(level: float) -> void:
	level = clampf(level, 0.0, 1.0)
	if level >= _excite_target:
		_excite_target = level
		_hold = 0.5 + level
	else:
		_hold = maxf(_hold, 0.3)
		_excite_target = maxf(_excite_target, level)


func _process(delta: float) -> void:
	if not _crowd_on:
		return
	if _hold > 0.0:
		_hold -= delta
	else:
		_excite_target = maxf(0.0, _excite_target - delta * 0.28)
	# Fast attack, slow release.
	var k := 1.0 - exp(-delta * (9.0 if _excite_target > _excite else 2.5))
	_excite = lerpf(_excite, _excite_target, k)
	_apply_crowd_levels()


func _apply_crowd_levels() -> void:
	if _crowd == null:
		return
	_crowd.volume_db = _crowd_base_db + 5.0 * _excite
	# Bright "roar" layer fades in with excitement (silent at rest).
	_crowd_hi.volume_db = _crowd_base_db + 3.0 + linear_to_db(maxf(0.0005, _excite * _excite))


func _start_crowd_if_ready() -> void:
	if not _crowd_on:
		return
	if _crowd.stream == null and _streams.has("crowd_bed"):
		_crowd.stream = _streams["crowd_bed"]
		_crowd_hi.stream = _streams["crowd_roar"]
	if _crowd.stream == null:
		return
	if not _crowd.playing:
		_crowd.play(randf() * 4.0)
	if not _crowd_hi.playing:
		_crowd_hi.play(randf() * 3.0)


# ------------------------------------------------------------------ buses

func _setup_buses() -> void:
	for bus_name in ["SFX", "Music"]:
		if AudioServer.get_bus_index(bus_name) < 0:
			AudioServer.add_bus(-1)
			var idx := AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")
			if bus_name == "SFX" and ClassDB.class_exists("AudioEffectHardLimiter"):
				var lim = ClassDB.instantiate("AudioEffectHardLimiter")
				if lim is AudioEffect:
					AudioServer.add_bus_effect(idx, lim)
	# Game applied its settings before these buses existed (it falls back to Master):
	# put Master back to unity and apply the levels to the dedicated buses.
	AudioServer.set_bus_volume_db(0, 0.0)
	var sv := 0.8
	var mv := 0.6
	var g := get_node_or_null("/root/Game")
	if g and g.get("settings") is Dictionary:
		var s: Dictionary = g.get("settings")
		sv = float(s.get("sfx_volume", sv))
		mv = float(s.get("music_volume", mv))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("SFX"), linear_to_db(maxf(0.001, sv)))
	var mb := AudioServer.get_bus_index("Music")
	AudioServer.set_bus_volume_db(mb, linear_to_db(maxf(0.001, mv)))
	AudioServer.set_bus_mute(mb, mv <= 0.001)


# ------------------------------------------------------------------ helpers

## Float buffer -> 16-bit AudioStreamWAV, normalised to `peak`.
static func _wav(buf: PackedFloat32Array, rate: int, peak: float, loop_len: int = 0) -> AudioStreamWAV:
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = rate
	s.stereo = false
	if loop_len <= 0:
		# Short fade at the very end so nothing is ever cut off with a click.
		var nf := mini(buf.size(), int(0.012 * rate))
		for i in nf:
			buf[buf.size() - 1 - i] *= float(i) / nf
	s.data = _to_s16(buf, peak)
	if loop_len > 0:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = loop_len
	return s


static func _to_s16(buf: PackedFloat32Array, peak: float) -> PackedByteArray:
	var m := 0.0001
	for v in buf:
		m = maxf(m, absf(v))
	var g := peak * 32767.0 / m
	var data := PackedByteArray()
	data.resize(buf.size() * 2)
	for i in buf.size():
		data.encode_s16(i * 2, clampi(int(buf[i] * g), -32767, 32767))
	return data


## Adds a bank of exponentially decaying sine modes (cheap 2-pole resonators).
static func _modal(buf: PackedFloat32Array, rate: int, start: int, amp: float,
		freqs: Array, amps: Array, decays: Array, fscale: float = 1.0) -> void:
	for k in freqs.size():
		var f: float = freqs[k]
		var a: float = amps[k]
		var d: float = decays[k]
		var w := TAU * f * fscale / rate
		if w >= PI:
			continue
		var r := exp(-d / rate)
		var c := 2.0 * r * cos(w)
		var r2 := r * r
		var y1 := amp * a * sin(w)
		var y2 := 0.0
		var n := mini(buf.size() - start, int(7.0 / d * rate))   # ~-60 dB
		for i in n:
			buf[start + i] += y1
			var y0 := c * y1 - r2 * y2
			y2 = y1
			y1 = y0


## Adds a filtered noise burst: one-pole low-pass at lp, minus one-pole at hp (band-pass),
## exponential decay, optional linear attack.
static func _burst(buf: PackedFloat32Array, rate: int, start: int, amp: float, decay: float,
		lp: float, hp: float, seed: int, attack: float = 0.0) -> void:
	var a_lp := 1.0 - exp(-TAU * lp / rate)
	var a_hp := 1.0 - exp(-TAU * hp / rate) if hp > 0.0 else 0.0
	var y := 0.0
	var z := 0.0
	var s := seed
	var n := mini(buf.size() - start, int(7.0 / decay * rate) + int(attack * rate))
	var att_n := maxf(1.0, attack * rate)
	for i in n:
		s = (s * 1103515245 + 12345) & 0x7FFFFFFF
		var x := float(s) / 1073741823.5 - 1.0
		y += a_lp * (x - y)
		z += a_hp * (y - z)
		var e := exp(-decay * float(i) / rate) * minf(1.0, float(i) / att_n)
		buf[start + i] += (y - z) * amp * e


## Adds a pitched thump: sine gliding from f0 to f1, exponential decay.
static func _thump(buf: PackedFloat32Array, rate: int, start: int, amp: float, f0: float, f1: float,
		glide: float, decay: float) -> void:
	var ph := 0.0
	var n := mini(buf.size() - start, int(7.0 / decay * rate))
	for i in n:
		var t := float(i) / rate
		var f := f1 + (f0 - f1) * exp(-glide * t)
		ph += TAU * f / rate
		buf[start + i] += sin(ph) * amp * exp(-decay * t) * minf(1.0, float(i) / 24.0)


static func _lowpass(buf: PackedFloat32Array, rate: int, hz: float) -> void:
	var a := 1.0 - exp(-TAU * hz / rate)
	var y := 0.0
	for i in buf.size():
		y += a * (buf[i] - y)
		buf[i] = y


static func _buf(seconds: float, rate: int) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(seconds * rate))
	return b


# ------------------------------------------------------------------ impacts

## Middled drive: sharp crack, bright resonant willow ring, a little leather "thock".
static func _gen_bat() -> PackedFloat32Array:
	var b := _buf(0.38, RATE)
	_burst(b, RATE, 0, 1.0, 1400.0, 9000.0, 1800.0, 101)           # crack transient
	_burst(b, RATE, 0, 0.45, 260.0, 3500.0, 300.0, 102)            # leather slap
	_modal(b, RATE, 0, 0.55, [1180.0, 1730.0, 2650.0, 3920.0, 5600.0],
			[1.0, 0.62, 0.45, 0.28, 0.16], [36.0, 50.0, 68.0, 95.0, 140.0])
	_thump(b, RATE, 0, 0.35, 620.0, 430.0, 60.0, 48.0)             # ball body
	return b


## Thick/outside edge: thin, high, short and rattly.
static func _gen_edge() -> PackedFloat32Array:
	var b := _buf(0.26, RATE)
	_burst(b, RATE, 0, 0.9, 1800.0, 11000.0, 2500.0, 201)
	_modal(b, RATE, 0, 0.5, [2380.0, 3710.0, 5230.0, 7150.0], [0.8, 0.65, 0.4, 0.25], [70.0, 95.0, 125.0, 170.0])
	# Handle rattle: a few tiny secondary ticks.
	var ticks := [0.011, 0.019, 0.031, 0.046]
	for k in ticks.size():
		var at: float = ticks[k]
		_burst(b, RATE, int(at * RATE), 0.35 / (k + 1), 2200.0, 8000.0, 2000.0, 210 + k)
		_modal(b, RATE, int(at * RATE), 0.12 / (k + 1), [2900.0, 4400.0], [1.0, 0.6], [140.0, 180.0])
	_burst(b, RATE, 0, 0.12, 45.0, 7000.0, 3000.0, 220)            # scrape
	return b


## Dead bat / pad: muffled, low, short.
static func _gen_block() -> PackedFloat32Array:
	var b := _buf(0.22, RATE)
	_burst(b, RATE, 0, 0.6, 350.0, 2200.0, 150.0, 301, 0.0015)
	_modal(b, RATE, 0, 0.5, [520.0, 870.0, 1420.0], [0.9, 0.45, 0.22], [55.0, 80.0, 110.0])
	_thump(b, RATE, 0, 0.5, 240.0, 170.0, 50.0, 45.0)
	_lowpass(b, RATE, 2600.0)
	return b


## Ball hits hard, dry pitch: crisp click + low "thock" + a puff of grit.
static func _gen_bounce() -> PackedFloat32Array:
	var b := _buf(0.2, RATE)
	_burst(b, RATE, 0, 0.6, 700.0, 4500.0, 600.0, 401)
	_thump(b, RATE, 0, 0.85, 260.0, 150.0, 90.0, 60.0)
	_burst(b, RATE, 40, 0.15, 40.0, 2500.0, 900.0, 402)
	return b


## Ball lands on the outfield: soft, dull, grassy brush.
static func _gen_bounce_grass() -> PackedFloat32Array:
	var b := _buf(0.24, RATE)
	_thump(b, RATE, 0, 0.7, 140.0, 85.0, 50.0, 45.0)
	_burst(b, RATE, 0, 0.45, 70.0, 900.0, 150.0, 501, 0.004)
	_burst(b, RATE, 0, 0.1, 30.0, 3500.0, 1500.0, 502, 0.01)
	return b


## Ball into hands: palm slap + chest-low thud + fingers closing.
static func _gen_catch() -> PackedFloat32Array:
	var b := _buf(0.2, RATE)
	_burst(b, RATE, 0, 1.1, 150.0, 2600.0, 600.0, 601)
	_burst(b, RATE, 0, 0.5, 900.0, 6000.0, 1500.0, 603)
	_thump(b, RATE, 0, 0.55, 170.0, 100.0, 40.0, 55.0)
	_burst(b, RATE, int(0.035 * RATE), 0.18, 120.0, 900.0, 120.0, 602, 0.004)
	return b


## Stumps shattered: hollow knock, bails flying, stumps toppling, bails rattling down.
static func _gen_stumps() -> PackedFloat32Array:
	var b := _buf(0.75, RATE)
	_burst(b, RATE, 0, 0.9, 900.0, 7000.0, 900.0, 701)
	_modal(b, RATE, 0, 0.6, [780.0, 1240.0, 2010.0, 3100.0], [1.0, 0.6, 0.38, 0.2], [30.0, 38.0, 50.0, 75.0])
	# Second and third stumps knocked.
	_burst(b, RATE, int(0.018 * RATE), 0.5, 1000.0, 6000.0, 800.0, 702)
	_modal(b, RATE, int(0.018 * RATE), 0.45, [700.0, 1130.0, 1880.0], [1.0, 0.5, 0.3], [22.0, 32.0, 50.0], 1.07)
	_modal(b, RATE, int(0.12 * RATE), 0.3, [610.0, 980.0], [1.0, 0.5], [30.0, 45.0])
	# Bails: light high clicks bouncing, getting quieter.
	var times := [0.006, 0.05, 0.16, 0.24, 0.33, 0.39, 0.47, 0.52, 0.58]
	var sc := [1.0, 1.12, 0.9, 1.18, 0.95, 1.08, 0.88, 1.15, 1.0]
	for k in times.size():
		var at: float = times[k]
		var f: float = sc[k]
		var amp := 0.42 * pow(0.78, k)
		_burst(b, RATE, int(at * RATE), amp, 1300.0, 8000.0, 1600.0, 710 + k)
		_modal(b, RATE, int(at * RATE), amp * 0.35, [2650.0, 3980.0, 5300.0], [1.0, 0.5, 0.25], [160.0, 220.0, 300.0], f)
	return b


## Air whoosh: band-passed noise sweeping up then down (thrown ball / quick arm).
static func _gen_whoosh(d: float, f_lo: float, f_hi: float, seed: int) -> PackedFloat32Array:
	var b := _buf(d, RATE)
	var low := 0.0
	var band := 0.0
	var s := seed
	for i in b.size():
		var t := float(i) / RATE / d
		var fc := f_lo + (f_hi - f_lo) * sin(PI * pow(t, 0.7))
		var f := 2.0 * sin(PI * fc / RATE)
		s = (s * 1103515245 + 12345) & 0x7FFFFFFF
		var x := float(s) / 1073741823.5 - 1.0
		low += f * band
		var high := x - low - 0.6 * band
		band += f * high
		var e := sin(PI * t)
		b[i] = band * e * e
	return b


# ------------------------------------------------------------------ UI / officials

## Pulse-wave notes [freq, start, end] with per-note exponential decay.
static func _gen_notes(notes: Array, duty: float, decay: float) -> PackedFloat32Array:
	var last: Array = notes[notes.size() - 1]
	var b := _buf(float(last[2]) + 0.02, RATE)
	for nt: Array in notes:
		var f: float = nt[0]
		var t0 := int(float(nt[1]) * RATE)
		var t1 := mini(b.size(), int(float(nt[2]) * RATE) + int(0.015 * RATE))
		var ph := 0.0
		var dt := f / RATE
		for i in range(t0, t1):
			ph = fmod(ph + dt, 1.0)
			var v := (1.0 if ph < duty else -1.0) - (2.0 * duty - 1.0)
			var tt := float(i - t0) / RATE
			var rel := clampf(float(t1 - i) / (0.015 * RATE), 0.0, 1.0)
			b[i] += v * exp(-decay * tt) * minf(1.0, tt * 2000.0) * rel
	_lowpass(b, RATE, 7000.0)
	return b


## Umpire's pea whistle: two short peeps and a long blast, trilling.
static func _gen_whistle() -> PackedFloat32Array:
	var b := _buf(1.05, RATE)
	var blasts := [[0.0, 0.16], [0.24, 0.40], [0.50, 1.02]]
	var ph := 0.0
	var s := 801
	var low := 0.0
	var band := 0.0
	var fn := 2.0 * sin(PI * 2900.0 / RATE)
	for i in b.size():
		var t := float(i) / RATE
		var env := 0.0
		for bl: Array in blasts:
			var a: float = bl[0]
			var z: float = bl[1]
			if t >= a and t < z:
				env = minf(1.0, (t - a) / 0.015) * minf(1.0, (z - t) / 0.03)
		if env <= 0.0:
			continue
		var trill := sin(TAU * 31.0 * t)
		ph += TAU * (2900.0 + 140.0 * trill) / RATE
		s = (s * 1103515245 + 12345) & 0x7FFFFFFF
		var x := float(s) / 1073741823.5 - 1.0
		low += fn * band
		band += fn * (x - low - 0.3 * band)
		b[i] = env * (0.75 + 0.25 * trill) * (sin(ph) * 0.8 + band * 0.18)
	return b


## Pavilion bell, rung three times.
static func _gen_bell() -> PackedFloat32Array:
	var b := _buf(3.3, RATE)
	var strikes := [0.0, 0.55, 1.1]
	for k in strikes.size():
		var at := int(float(strikes[k]) * RATE)
		_burst(b, RATE, at, 0.25, 900.0, 8000.0, 1500.0, 900 + k)
		_modal(b, RATE, at, 0.5, [560.0, 1120.0, 1330.0, 1680.0, 2250.0, 2810.0, 3370.0],
				[0.35, 1.0, 0.55, 0.5, 0.4, 0.22, 0.15], [1.6, 2.2, 2.8, 3.4, 4.5, 6.0, 8.0])
	return b


# ------------------------------------------------------------------ crowd (worker thread)

const V_AA := Vector3(760.0, 1180.0, 2450.0)
const V_OH := Vector3(520.0, 860.0, 2350.0)
const V_OO := Vector3(380.0, 720.0, 2250.0)
const V_EH := Vector3(580.0, 1700.0, 2400.0)


func _build_crowd_set() -> void:
	var t0 := Time.get_ticks_usec()
	var out := {}
	for name: String in CROWD_SET:
		if _abort:
			return
		var buf: PackedFloat32Array
		var loop := 0
		var peak := 0.7
		match name:
			"crowd_bed":
				buf = _gen_loop(8.0, 0.4, V_OH, V_EH, 0.18, 1500.0, 21)
				_claps(buf, CROWD_RATE, 0.3, 7.5, 1.2, 0.06, 23, false)   # odd distant clap
				loop = buf.size()
				peak = 0.55
			"crowd_roar":
				buf = _gen_loop(4.0, 0.4, V_AA, V_EH, 0.35, 3200.0, 22)
				loop = buf.size()
				peak = 0.6
			"cheer":
				buf = _gen_cheer(2.6, 0.12, 1.0, 3, 50.0, 31)
				peak = 0.75
			"six":
				buf = _gen_cheer(3.8, 0.07, 1.25, 7, 80.0, 32)
				peak = 0.85
			"wicket":
				buf = _gen_wicket()
				peak = 0.85
			"appeal":
				buf = _gen_appeal()
				peak = 0.8
			"groan":
				buf = _gen_groan()
				peak = 0.65
			"ooh":
				buf = _gen_ooh()
				peak = 0.6
			"applause":
				buf = _buf(3.0, CROWD_RATE)
				_claps(buf, CROWD_RATE, 0.0, 3.0, 150.0, 0.35, 41)
				_burst(buf, CROWD_RATE, 0, 0.05, 0.3, 4000.0, 900.0, 43)   # dense far-off clapping wash
				_shape(buf, CROWD_RATE, 0.2, 1.5)
				peak = 0.9
			"whistle":
				out[name] = _wav(_gen_whistle(), RATE, 0.5)
				continue
			"bell":
				out[name] = _wav(_gen_bell(), RATE, 0.75)
				continue
		out[name] = _wav(buf, CROWD_RATE, peak, loop)
	crowd_ready_ms = (Time.get_ticks_usec() - t0) / 1000.0
	_on_crowd_ready.call_deferred(out)


func _on_crowd_ready(out: Dictionary) -> void:
	for k in out.keys():
		_streams[k] = out[k]
	if _task_id >= 0:
		WorkerThreadPool.wait_for_task_completion(_task_id)
		_task_id = -1
	_start_crowd_if_ready()


## Crowd "babble": many voices = noise + a few jittery glottal buzzes through three
## formant band-passes, each voice group amplitude-modulated at syllable rate.
## `morph` (0..1 over time, as a Curve-like Array of [t, v] points) blends vowel v0 -> v1
## and pitch p0 -> p1 (Hz). Returns the raw texture (normalise later).
static func _babble(seconds: float, v0: Vector3, v1: Vector3, morph: Array, voiced: float,
		p0: float, p1: float, syl: float, seed: int) -> PackedFloat32Array:
	var rate := CROWD_RATE
	var b := _buf(seconds, rate)
	var s := seed
	const G := 4
	var genv := PackedFloat32Array([0.5, 0.5, 0.5, 0.5])
	var gtar := PackedFloat32Array([0.5, 0.5, 0.5, 0.5])
	var vph := PackedFloat32Array([0.0, 0.3, 0.6, 0.1, 0.8, 0.45])
	var vratio := PackedFloat32Array([0.82, 0.93, 1.0, 1.11, 1.26, 1.4])
	var vjit := PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	var l1 := 0.0
	var b1 := 0.0
	var l2 := 0.0
	var b2 := 0.0
	var l3 := 0.0
	var b3 := 0.0
	var f1 := 0.0
	var f2 := 0.0
	var f3 := 0.0
	var pitch := p0
	var syl_n := maxi(1, int(rate / syl))
	var env_k := 1.0 - exp(-TAU * syl * 0.9 / rate)
	var n := b.size()
	for i in n:
		if i % 64 == 0:
			var t := float(i) / rate
			var m := _curve(morph, t / seconds)
			var v := v0.lerp(v1, m)
			f1 = 2.0 * sin(PI * v.x / rate)
			f2 = 2.0 * sin(PI * v.y / rate)
			f3 = 2.0 * sin(PI * v.z / rate)
			pitch = lerpf(p0, p1, m)
			for vj in 6:
				s = (s * 1103515245 + 12345) & 0x7FFFFFFF
				vjit[vj] = clampf(vjit[vj] * 0.97 + (float(s) / 1073741823.5 - 1.0) * 0.006, -0.06, 0.06)
		# New syllable targets, staggered per group.
		for g in G:
			if (i + g * 977) % syl_n == 0:
				s = (s * 1103515245 + 12345) & 0x7FFFFFFF
				gtar[g] = 0.25 + 0.75 * float(s) / 2147483647.0
			genv[g] += env_k * (gtar[g] - genv[g])
		var x := 0.0
		for g in G:
			s = (s * 1103515245 + 12345) & 0x7FFFFFFF
			x += (float(s) / 1073741823.5 - 1.0) * genv[g]
		x *= 0.5 * (1.0 - voiced)
		if voiced > 0.0:
			var vs := 0.0
			for vj in 6:
				var ph: float = vph[vj] + pitch * vratio[vj] * (1.0 + vjit[vj]) / rate
				ph -= floorf(ph)
				vph[vj] = ph
				vs += (2.0 * ph - 1.0) * genv[vj % G]
			x += vs * voiced * 0.35
		l1 += f1 * b1
		b1 += f1 * (x - l1 - 0.22 * b1)
		l2 += f2 * b2
		b2 += f2 * (x - l2 - 0.25 * b2)
		l3 += f3 * b3
		b3 += f3 * (x - l3 - 0.3 * b3)
		b[i] = b1 + 0.7 * b2 + 0.32 * b3
	return b


## Piecewise-linear lookup in [[x, y], ...] (x ascending).
static func _curve(pts: Array, x: float) -> float:
	var prev: Array = pts[0]
	if x <= float(prev[0]):
		return prev[1]
	for k in range(1, pts.size()):
		var p: Array = pts[k]
		if x <= float(p[0]):
			var span := maxf(0.0001, float(p[0]) - float(prev[0]))
			return lerpf(prev[1], p[1], (x - float(prev[0])) / span)
		prev = p
	return prev[1]


## Envelope: attack seconds up, then exponential-ish fall over `release` seconds to the end.
static func _shape(buf: PackedFloat32Array, rate: int, attack: float, release: float) -> void:
	var n := buf.size()
	var rel_start := n - int(release * rate)
	for i in n:
		var t := float(i) / rate
		var e := minf(1.0, t / maxf(0.001, attack))
		e = e * e * (3.0 - 2.0 * e)
		if i > rel_start:
			var r := float(i - rel_start) / float(n - rel_start)
			e *= (1.0 - r) * (1.0 - r)
		buf[i] *= e


## Scatter hand-claps between t0 and t1 (rate = claps per second at full density).
static func _claps(buf: PackedFloat32Array, rate: int, t0: float, t1: float, per_sec: float, amp: float, seed: int,
		fade_out: bool = true) -> void:
	var s := seed
	var count := int((t1 - t0) * per_sec)
	for c in count:
		s = (s * 1103515245 + 12345) & 0x7FFFFFFF
		var at := t0 + (t1 - t0) * float(s) / 2147483647.0
		s = (s * 1103515245 + 12345) & 0x7FFFFFFF
		var r := float(s) / 2147483647.0
		var lp := 1800.0 + 2200.0 * r
		var u := (at - t0) / maxf(0.01, t1 - t0)
		var fade := (1.0 - 0.85 * u * u) if fade_out else 1.0   # applause thins out towards the end
		_burst(buf, rate, int(at * rate), amp * fade * (0.5 + 0.5 * r), 260.0 + 200.0 * r, lp, 700.0, s)


## Two-tone wolf whistles.
static func _whistles(buf: PackedFloat32Array, rate: int, count: int, t0: float, t1: float, amp: float, seed: int) -> void:
	var s := seed
	for c in count:
		s = (s * 1103515245 + 12345) & 0x7FFFFFFF
		var at := t0 + (t1 - t0) * float(s) / 2147483647.0
		s = (s * 1103515245 + 12345) & 0x7FFFFFFF
		var base := 1500.0 + 700.0 * float(s) / 2147483647.0
		var d := 0.55
		var st := int(at * rate)
		var n := mini(buf.size() - st, int(d * rate))
		var ph := 0.0
		for i in n:
			var t := float(i) / rate
			# rise (0-0.18), gap, fall (0.26-0.55)
			var f := 0.0
			var e := 0.0
			if t < 0.18:
				f = base + 900.0 * (t / 0.18)
				e = sin(PI * t / 0.18)
			elif t > 0.24:
				var u := (t - 0.24) / 0.31
				f = base + 1000.0 - 1300.0 * u
				e = sin(PI * u)
			if e > 0.0:
				ph += TAU * f / rate
				buf[st + i] += sin(ph) * e * amp


## Seamless crowd loop: babble rendered with a tail that is cross-faded into the head.
static func _gen_loop(seconds: float, xfade: float, v0: Vector3, v1: Vector3, voiced: float, lp: float, seed: int) -> PackedFloat32Array:
	var raw := _babble(seconds + xfade, v0, v1, [[0.0, 0.0], [0.3, 0.7], [0.6, 0.2], [1.0, 0.5]], voiced, 170.0, 210.0, 4.5, seed)
	if lp < 3000.0:
		_lowpass(raw, CROWD_RATE, lp)
	var n := int(seconds * CROWD_RATE)
	var xf := raw.size() - n
	var out := raw.slice(0, n)
	for i in xf:
		var a := float(i) / xf
		out[i] = raw[i] * sqrt(a) + raw[n + i] * sqrt(1.0 - a)
	return out


## Boundary cheer: a roar that rises fast, with whistles and applause. `size` > 1 = bigger.
static func _gen_cheer(seconds: float, attack: float, size: float, whistles: int, clap_rate: float, seed: int) -> PackedFloat32Array:
	var b := _babble(seconds, V_OH, V_AA, [[0.0, 0.0], [0.12, 1.0], [0.7, 0.8], [1.0, 0.4]],
			0.3, 190.0 * size, 240.0 * size, 5.5, seed)
	_shape(b, CROWD_RATE, attack, seconds * 0.55)
	if size > 1.1:   # second swell for a six
		for i in b.size():
			var t := float(i) / CROWD_RATE
			b[i] *= 1.0 + 0.35 * exp(-pow((t - 1.1) / 0.35, 2.0))
	_whistles(b, CROWD_RATE, whistles, 0.2, seconds * 0.6, 0.18, seed + 5)
	_claps(b, CROWD_RATE, 0.35, seconds * 0.9, clap_rate, 0.28, seed + 9)
	return b


## Wicket: sudden "OH-YEAAH" from the bowling fans, then applause.
static func _gen_wicket() -> PackedFloat32Array:
	var d := 3.0
	var b := _babble(d, V_OH, V_AA, [[0.0, 0.0], [0.05, 0.1], [0.14, 1.0], [1.0, 0.7]],
			0.4, 230.0, 290.0, 6.5, 51)
	_shape(b, CROWD_RATE, 0.05, 1.9)
	for i in b.size():
		var t := float(i) / CROWD_RATE
		b[i] *= 1.0 + 0.5 * exp(-pow((t - 0.32) / 0.2, 2.0))   # accent on "YEAH"
	_whistles(b, CROWD_RATE, 3, 0.3, 1.4, 0.15, 55)
	_claps(b, CROWD_RATE, 0.5, 2.8, 55.0, 0.25, 59)
	return b


## Appeal: the fielders' and crowd's two-syllable shout, rising pitch on the second half.
static func _gen_appeal() -> PackedFloat32Array:
	var d := 1.0
	var b := _babble(d, V_OH, V_AA, [[0.0, 0.0], [0.25, 0.9], [0.4, 0.3], [0.55, 1.0], [1.0, 1.0]],
			0.55, 240.0, 330.0, 9.0, 61)
	for i in b.size():
		var t := float(i) / CROWD_RATE
		var e1 := minf(1.0, t / 0.03) * clampf((0.36 - t) / 0.08, 0.0, 1.0)
		var e2 := clampf((t - 0.40) / 0.04, 0.0, 1.0) * pow(clampf((d - t) / 0.55, 0.0, 1.0), 1.5)
		b[i] *= 0.8 * e1 + 1.1 * e2 + 0.06 * (1.0 - t / d)
	return b


## Dropped catch / near miss: a falling "ohhh".
static func _gen_groan() -> PackedFloat32Array:
	var d := 1.7
	var b := _babble(d, V_OH, V_OO, [[0.0, 0.0], [1.0, 1.0]], 0.45, 210.0, 140.0, 4.0, 71)
	_lowpass(b, CROWD_RATE, 1800.0)
	_shape(b, CROWD_RATE, 0.18, 1.2)
	return b


## Near miss (beaten outside off, ball just over a fielder): a quick rising-then-falling "ooh".
static func _gen_ooh() -> PackedFloat32Array:
	var d := 1.2
	var b := _babble(d, V_OO, V_OH, [[0.0, 0.0], [0.3, 1.0], [1.0, 0.2]], 0.5, 200.0, 260.0, 5.0, 81)
	_lowpass(b, CROWD_RATE, 2200.0)
	for i in b.size():
		var t := float(i) / CROWD_RATE
		var e := minf(1.0, t / 0.12)
		e = e * e * (3.0 - 2.0 * e)
		b[i] *= e * pow(clampf((d - t) / (d - 0.25), 0.0, 1.0), 1.6) if t > 0.25 else e
	return b
