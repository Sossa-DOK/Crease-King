extends Node
## Original chiptune music, synthesised in code (pulse / triangle / noise channels).
##
##   Music.play("title")        looping title theme (16 bars + 1-bar intro, 150 BPM, D major)
##   Music.play("break")        innings-break / tied-result jingle (~3 s)
##   Music.play("win")          victory sting
##   Music.play("lose")         defeat sting
##   Music.stop(fade = 0.6)     fade out and stop
##   Music.set_volume(linear)   0..1, applied to the "Music" bus (Game.settings.music_volume)
##   Music.is_playing(name="")  true while (that) music is audible
##
## Pieces are rendered on a worker thread the first time they are needed (the title is
## pre-rendered at startup, then the jingles), so the main thread never stalls. A play()
## that arrives before its render is finished simply starts when the render lands.
##
## The web build has no worker threads, so it loads the same pieces ready-made (tools/bake_audio.gd).
##
## auto_scene (default on): title on the main menu / setup / World Cup screens, silence in the match,
## and a win / lose / tie sting on the result screen. Explicit play()/stop() calls still work.

const RATE := 22050
const BAKED_DIR := "res://baked/music/"   # made by tools/bake_audio.gd for the web build

var auto_scene := true
var render_ms := {}          # name -> worker render time (ms), for diagnostics

var _player: AudioStreamPlayer
var _cache := {}             # name -> AudioStreamWAV
var _results := {}           # name -> Dictionary from the worker
var _mutex := Mutex.new()
var _task_id := -1
var _task_name := ""
var _queue: Array = []
var _abort := false
var _want := ""              # piece requested
var _current := ""           # piece in the player
var _gain := 0.0
var _gain_target := 0.0
var _fade_rate := 4.0
var _volume := 0.6
var _scene_key := ""
var _scene_poll := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_player = AudioStreamPlayer.new()
	_player.bus = "Music" if AudioServer.get_bus_index("Music") >= 0 else "Master"
	_player.volume_db = -80.0
	add_child(_player)
	var g := get_node_or_null("/root/Game")
	if g and g.get("settings") is Dictionary:
		var s: Dictionary = g.get("settings")
		_volume = float(s.get("music_volume", 0.6))
	set_volume(_volume)
	var autotest := false
	if g and g.get("autotest") == true:
		autotest = true
	if not autotest:
		_queue = ["title", "break", "win", "lose"]


func _exit_tree() -> void:
	_abort = true
	if _task_id >= 0:
		WorkerThreadPool.wait_for_task_completion(_task_id)
		_task_id = -1
	# See Sfx._exit_tree: Game.quit() stops the player a few frames before exit.


# ------------------------------------------------------------------ public API

func play(name: String, fade_in: float = 0.25) -> void:
	if not _songs().has(name):
		push_warning("Music: unknown piece " + name)
		return
	_want = name
	if name == _current and _player.playing:
		if _gain_target <= 0.0:   # was fading out: bring it back without restarting
			_gain_target = 1.0
			_fade_rate = 1.0 / maxf(0.01, fade_in)
		return
	if _cache.has(name):
		_start(name, fade_in)
	elif _task_name != name:
		_queue.erase(name)
		_queue.push_front(name)


func stop(fade: float = 0.6) -> void:
	_want = ""
	if fade <= 0.0:
		_player.stop()
		_current = ""
		_gain = 0.0
		_gain_target = 0.0
		_player.volume_db = -80.0
		return
	_gain_target = 0.0
	_fade_rate = 1.0 / fade


## Immediate stop with no fade (Game.quit() calls this before exiting).
func shutdown() -> void:
	_queue.clear()
	stop(0.0)


func set_volume(linear: float) -> void:
	_volume = clampf(linear, 0.0, 1.0)
	var b := AudioServer.get_bus_index("Music")
	if b >= 0:
		AudioServer.set_bus_volume_db(b, linear_to_db(maxf(0.001, _volume)))
		AudioServer.set_bus_mute(b, _volume <= 0.001)
	elif _player:
		_apply_gain()


func is_playing(name: String = "") -> bool:
	if not _player.playing or _gain_target <= 0.0:
		return false
	return name == "" or name == _current


## True once all these pieces are ready to play.
func has_rendered(names: Array) -> bool:
	return _cache.has_all(names)


# ------------------------------------------------------------------ runtime

func _start(name: String, fade_in: float) -> void:
	_player.stop()
	_player.stream = _cache[name]
	_current = name
	_gain = 0.0 if fade_in > 0.0 else 1.0
	_gain_target = 1.0
	_fade_rate = 1.0 / maxf(0.01, fade_in)
	_apply_gain()
	_player.play()


func _apply_gain() -> void:
	var v := _gain
	if AudioServer.get_bus_index("Music") < 0:
		v *= _volume
	_player.volume_db = linear_to_db(maxf(0.0001, v))


func _process(delta: float) -> void:
	# Fades.
	if _gain != _gain_target:
		_gain = move_toward(_gain, _gain_target, _fade_rate * delta)
		_apply_gain()
		if _gain <= 0.0 and _gain_target <= 0.0 and _player.playing:
			_player.stop()
			_current = ""
	if _current != "" and not _player.playing and _gain_target > 0.0:
		_current = ""   # a sting finished
	# Worker results.
	if _task_id >= 0 and WorkerThreadPool.is_task_completed(_task_id):
		WorkerThreadPool.wait_for_task_completion(_task_id)
		_task_id = -1
		_collect(_task_name)
		_task_name = ""
	if _task_id < 0 and not _queue.is_empty():
		var nm: String = _queue.pop_front()
		if _cache.has(nm) or _load_baked(nm):
			pass
		else:
			_task_name = nm
			_task_id = WorkerThreadPool.add_task(_render_task.bind(nm), false, "Music render " + nm)
	# Scene-driven defaults.
	if auto_scene:
		_scene_poll -= delta
		if _scene_poll <= 0.0:
			_scene_poll = 0.25
			_check_scene()


func _collect(name: String) -> void:
	_mutex.lock()
	var r: Dictionary = _results.get(name, {})
	_results.erase(name)
	_mutex.unlock()
	if r.is_empty():
		return
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.stereo = true
	s.data = r["data"]
	if r["loop"]:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = r["loop_begin"]
		s.loop_end = r["loop_end"]
	render_ms[name] = r["ms"]
	_add_piece(name, s)


## Stores a finished piece, and starts it if play() already asked for it.
func _add_piece(name: String, s: AudioStreamWAV) -> void:
	_cache[name] = s
	if _want == name and _current != name:
		_start(name, 0.4 if s.loop_mode != AudioStreamWAV.LOOP_DISABLED else 0.02)


## Web build only: a piece saved by tools/bake_audio.gd. False = render it as usual.
func _load_baked(name: String) -> bool:
	var path := BAKED_DIR + name + ".res"
	if not OS.has_feature("web") or not ResourceLoader.exists(path):
		return false
	_add_piece(name, load(path))
	return true


func _check_scene() -> void:
	var cs := get_tree().current_scene
	var key := ""
	if cs:
		key = cs.scene_file_path.get_file().get_basename()
	if key == _scene_key:
		return
	_scene_key = key
	match key:
		"main_menu", "setup", "world_cup":
			# The World Cup hub too: arriving there after a result sting used to be silent.
			play("title", 0.8)
		"match":
			stop(1.0)
		"result":
			play(_result_piece(), 0.02)


func _result_piece() -> String:
	var g := get_node_or_null("/root/Game")
	if g == null or not g.has_method("winner_side"):
		return "win"
	var inns = g.get("innings")
	if not (inns is Array) or inns.size() < 2:
		return "win"
	var w: int = g.call("winner_side")
	var human: int = g.get("human_side")
	if w < 0:
		return "break"
	if human < 0 or w == human:
		return "win"
	return "lose"


# ------------------------------------------------------------------ composition
# All melodies below are original. Notation: "NOTE:len" with len in 16th notes, "r" = rest.
# Each bar holds 16 sixteenths. Chords: [root, quality] or [[root, q], [root, q]] (half bars).

func _songs() -> Dictionary:
	return {
		"title": {
			"bpm": 150.0, "loop": true, "intro": 1, "arp": "arp", "tail": 0.0,
			"chords": [
				["D3", "maj"],
				["D3", "maj"], ["B2", "min"], ["G2", "maj"], ["A2", "maj"],
				["D3", "maj"], ["B2", "min"], ["E3", "min"], ["A2", "maj"],
				["G2", "maj"], ["A2", "maj"], ["F#2", "min"], ["B2", "min"],
				["G2", "maj"], ["A2", "maj"], ["D3", "maj"], ["A2", "dom"],
			],
			"lead": [
				"r:12 A4:2 C#5:2",
				"A4:2 D5:2 F#5:2 A5:4 F#5:2 E5:2 D5:2",
				"F#5:3 E5:1 D5:2 B4:4 r:2 D5:2 E5:2",
				"G5:4 F#5:2 E5:2 D5:2 E5:2 G5:4",
				"A5:6 G5:2 F#5:2 E5:2 C#5:4",
				"A4:2 D5:2 F#5:2 A5:4 B5:2 A5:2 F#5:2",
				"B5:4 A5:2 F#5:2 D5:4 F#5:2 B4:2",
				"G5:2 F#5:2 E5:2 G5:2 B5:4 A5:2 G5:2",
				"A5:8 E5:2 F#5:2 G5:2 C#5:2",
				"B5:3 A5:1 G5:2 D5:2 G5:4 A5:2 B5:2",
				"C#6:4 B5:2 A5:2 E5:4 A5:4",
				"A5:3 G#5:1 F#5:2 C#5:2 F#5:4 G#5:2 A5:2",
				"B5:6 A5:2 F#5:2 D5:2 B4:4",
				"D5:2 G5:2 B5:2 D6:4 B5:2 A5:2 G5:2",
				"E5:2 A5:2 C#6:2 E6:4 C#6:2 B5:2 A5:2",
				"F#5:2 A5:2 D6:4 r:2 A5:2 F#5:2 D5:2",
				"E5:4 F#5:2 G5:2 A5:2 G5:2 F#5:2 E5:2",
			],
			"drums": ["intro", "main", "main", "main", "main", "main", "main", "main", "fill",
					"drive", "drive", "drive", "drive", "drive", "drive", "main", "fill"],
		},
		"break": {
			"bpm": 150.0, "loop": false, "intro": 0, "arp": "stab", "tail": 1.2,
			"chords": [["D3", "maj"], [["G2", "maj"], ["D3", "maj"]]],
			"lead": ["D5:2 F#5:2 A5:2 D6:6 C#6:2 B5:2", "A5:2 B5:2 G5:2 E5:2 D5:6 r:2"],
			"lead2": ["A4:2 D5:2 F#5:2 A5:6 A5:2 G5:2", "F#5:2 G5:2 D5:2 B4:2 A4:6 r:2"],
			"drums": ["drive", "end"],
		},
		"win": {
			"bpm": 160.0, "loop": false, "intro": 0, "arp": "stab", "tail": 1.4,
			"chords": [["D3", "maj"], [["G2", "maj"], ["A2", "maj"]], ["D3", "maj"]],
			"lead": ["D5:1 E5:1 F#5:1 A5:1 D6:2 A5:2 D6:2 E6:2 F#6:4",
					"G5:2 B5:2 D6:2 G6:2 A5:2 C#6:2 E6:2 A6:2",
					"D6:2 r:1 D6:1 F#6:10 r:2"],
			"lead2": ["r:4 A5:2 F#5:2 A5:2 C#6:2 D6:4",
					"D5:2 G5:2 B5:2 D6:2 E5:2 A5:2 C#6:2 E6:2",
					"A5:2 r:1 A5:1 D6:10 r:2"],
			"drums": ["drive", "fill", "end"],
		},
		"lose": {
			"bpm": 120.0, "loop": false, "intro": 0, "arp": "stab", "tail": 1.6,
			"chords": [["D3", "min"], [["G2", "min"], ["A2", "maj"]], ["D3", "min"]],
			"lead": ["A5:3 G5:1 F5:4 E5:4 D5:4", "Bb4:4 D5:4 C#5:6 r:2", "D5:12 r:4"],
			"lead2": ["F5:3 E5:1 D5:4 C#5:4 A4:4", "G4:4 Bb4:4 A4:6 r:2", "A4:12 r:4"],
			"drums": ["soft", "soft", "end"],
		},
	}


const DRUMS := {
	"intro": {"k": "x...x...x...x...", "s": "............x.xx", "h": "..x...x...x...x."},
	"main":  {"k": "x.......x.x.....", "s": "....x.......x...", "h": "x.x.x.x.x.x.x.x."},
	"drive": {"k": "x.....x...x.....", "s": "....x.......x..x", "h": "xxx.xxx.xxx.xxx."},
	"fill":  {"k": "x.......x.......", "s": "....x...x.xxxxxx", "h": "x.x.x.x........."},
	"soft":  {"k": "x.......x.......", "s": "................", "h": "....x.......x..."},
	"end":   {"k": "x...............", "s": "x...............", "h": "................"},
}

const CHORD_TONES := {"maj": [0, 4, 7, 12], "min": [0, 3, 7, 12], "dom": [0, 4, 7, 10]}


static func _midi(name: String) -> int:
	var semis := {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}
	var base: int = semis[name.substr(0, 1)]
	var i := 1
	if name.length() > 2 and name[1] == "#":
		base += 1
		i = 2
	elif name.length() > 2 and name[1] == "b":
		base -= 1
		i = 2
	var octave := int(name.substr(i))
	return (octave + 1) * 12 + base


static func _hz(m: float) -> float:
	return 440.0 * pow(2.0, (m - 69.0) / 12.0)


# ------------------------------------------------------------------ renderer (worker thread)

func _render_task(name: String) -> void:
	var t0 := Time.get_ticks_usec()
	var song: Dictionary = _songs()[name]
	var r := _render(song)
	if r.is_empty():
		return
	r["ms"] = (Time.get_ticks_usec() - t0) / 1000.0
	_mutex.lock()
	_results[name] = r
	_mutex.unlock()


func _render(song: Dictionary) -> Dictionary:
	var bpm: float = song["bpm"]
	var sps: float = 60.0 / bpm / 4.0 * RATE          # samples per 16th
	var chords: Array = song["chords"]
	var nbars := chords.size()
	var looping: bool = song["loop"]
	var intro: int = song["intro"]
	var music_len := int(round(nbars * 16 * sps))
	var total := music_len + int(float(song["tail"]) * RATE)
	var loop_begin := int(round(intro * 16 * sps)) if looping else 0
	var loop_len := (total - loop_begin) if looping else 0
	var L := PackedFloat32Array()
	L.resize(total)
	var R := PackedFloat32Array()
	R.resize(total)
	var ctx := {"L": L, "R": R, "total": total, "lb": loop_begin, "ll": loop_len}
	var drums: Array = song["drums"]
	for bar in nbars:
		if _abort:
			return {}
		var bar_start := bar * 16
		# --- chords: bass + accompaniment
		var cdef: Array = chords[bar]
		var halves: Array = cdef if cdef[0] is Array else [cdef, cdef]
		for h in 2:
			var ch: Array = halves[h]
			var root := _midi(ch[0])
			var tones: Array = CHORD_TONES[ch[1]]
			for st in range(h * 8, h * 8 + 8, 2):
				var bm := root - 12 if ((st >> 1) & 1) == 0 else root
				if st % 8 == 6 and h == 1:
					bm = root + 7 - 12
				_tri(ctx, int((bar_start + st) * sps), int(1.6 * sps), _hz(bm), 0.30)
			if song["arp"] == "arp":
				var order := [0, 1, 2, 3, 2, 1, 0, 1]
				for st in range(h * 8, h * 8 + 8):
					var tone: int = tones[order[st % 8]]
					_pulse(ctx, int((bar_start + st) * sps), int(0.9 * sps), _hz(root + 12 + tone),
							0.125, 0.055, 0.75, 0.0)
			else:
				for k in 3:
					var tone2: int = tones[k]
					_pulse(ctx, int((bar_start + h * 8) * sps), int(7.0 * sps), _hz(root + 12 + tone2),
							0.5, 0.045, 0.6, 0.0)
		# --- drums
		var pat: Dictionary = DRUMS[drums[bar]]
		var kp: String = pat["k"]
		var sp: String = pat["s"]
		var hp: String = pat["h"]
		for st in 16:
			var at := int((bar_start + st) * sps)
			if kp[st] == "x":
				_kick(ctx, at, 0.42)
			if sp[st] == "x":
				var fill_ramp := 1.0
				if drums[bar] == "fill" and st >= 10:
					fill_ramp = 0.6 + 0.07 * (st - 10)
				_snare(ctx, at, 0.22 * fill_ramp, bar * 16 + st)
			if hp[st] == "x":
				_hat(ctx, at, 0.05 if st % 2 == 1 else 0.065, bar * 31 + st)
	# --- melody (+ echo) and harmony
	for key in ["lead", "lead2"]:
		if not song.has(key):
			continue
		var lines: Array = song[key]
		var is_lead: bool = key == "lead"
		for bar in lines.size():
			if _abort:
				return {}
			var pos := bar * 16
			for tok: String in (lines[bar] as String).split(" ", false):
				var parts := tok.split(":")
				var ln := int(parts[1])
				if parts[0] != "r":
					var f := _hz(_midi(parts[0]))
					var at := int(pos * sps)
					var dur := int(ln * sps * 0.92)
					if is_lead:
						_pulse(ctx, at, dur, f, 0.25, 0.17, 0.5, 1.0)
						_pulse(ctx, at + int(3 * sps), dur, f, 0.25, 0.06, 0.15, 1.0)   # echo right
						_pulse(ctx, at + int(6 * sps), dur, f, 0.25, 0.035, 0.85, 1.0)  # echo left
					else:
						_pulse(ctx, at, dur, f, 0.5, 0.09, 0.35, 0.6)
				pos += ln
	# --- mixdown to interleaved 16-bit stereo
	var m := 0.0001
	for i in total:
		m = maxf(m, maxf(absf(L[i]), absf(R[i])))
	var g := 0.82 * 32767.0 / m
	var data := PackedByteArray()
	data.resize(total * 4)
	for i in total:
		data.encode_s16(i * 4, clampi(int(L[i] * g), -32767, 32767))
		data.encode_s16(i * 4 + 2, clampi(int(R[i] * g), -32767, 32767))
	return {"data": data, "loop": looping, "loop_begin": loop_begin, "loop_end": total}


## Index into the output, wrapping a looping piece's overhang back to the loop start.
static func _wrap(idx: int, total: int, lb: int, ll: int) -> int:
	if idx < total:
		return idx
	if ll <= 0:
		return -1
	return lb + (idx - total) % ll


## Pulse wave with PolyBLEP edges, ADSR-ish envelope, optional delayed vibrato.
## pan 0 = left, 1 = right.
static func _pulse(ctx: Dictionary, start: int, dur: int, f: float, duty: float, vol: float, pan: float, vib: float) -> void:
	var L: PackedFloat32Array = ctx["L"]
	var R: PackedFloat32Array = ctx["R"]
	var total: int = ctx["total"]
	var lb: int = ctx["lb"]
	var ll: int = ctx["ll"]
	var rel := int(0.03 * RATE)
	var n := dur + rel
	var gl := vol * sqrt(1.0 - pan)
	var gr := vol * sqrt(pan)
	var dt := f / RATE
	var ph := 0.0
	var dc := 2.0 * duty - 1.0
	for i in n:
		var t := float(i) / RATE
		var env := minf(1.0, t / 0.004) * (0.55 + 0.45 * exp(-t * 9.0))
		if i >= dur:
			env *= 1.0 - float(i - dur) / rel
		var d := dt
		if vib > 0.0 and t > 0.14:
			d = dt * (1.0 + vib * 0.006 * sin(TAU * 5.5 * (t - 0.14)) * minf(1.0, (t - 0.14) * 4.0))
		ph += d
		if ph >= 1.0:
			ph -= 1.0
		var v := 1.0 if ph < duty else -1.0
		# PolyBLEP at the rising edge (ph=0) and falling edge (ph=duty).
		if ph < d:
			var x := ph / d
			v += x + x - x * x - 1.0
		elif ph > 1.0 - d:
			var x := (ph - 1.0) / d
			v += x * x + x + x + 1.0
		var p2 := ph - duty
		if p2 < 0.0:
			p2 += 1.0
		if p2 < d:
			var x := p2 / d
			v -= x + x - x * x - 1.0
		elif p2 > 1.0 - d:
			var x := (p2 - 1.0) / d
			v -= x * x + x + x + 1.0
		v -= dc
		var idx := _wrap(start + i, total, lb, ll)
		if idx < 0:
			break
		L[idx] += v * env * gl
		R[idx] += v * env * gr


## 4-bit stepped triangle (bass), centred.
static func _tri(ctx: Dictionary, start: int, dur: int, f: float, vol: float) -> void:
	var L: PackedFloat32Array = ctx["L"]
	var R: PackedFloat32Array = ctx["R"]
	var total: int = ctx["total"]
	var lb: int = ctx["lb"]
	var ll: int = ctx["ll"]
	var rel := int(0.012 * RATE)
	var n := dur + rel
	var dt := f / RATE
	var ph := 0.25
	for i in n:
		ph += dt
		if ph >= 1.0:
			ph -= 1.0
		var tri := 4.0 * absf(ph - 0.5) - 1.0
		tri = roundf(tri * 7.5) / 7.5
		var env := minf(1.0, float(i) / 40.0)
		if i >= dur:
			env *= 1.0 - float(i - dur) / rel
		var idx := _wrap(start + i, total, lb, ll)
		if idx < 0:
			break
		var v := tri * env * vol * 0.7071
		L[idx] += v
		R[idx] += v


static func _kick(ctx: Dictionary, start: int, vol: float) -> void:
	var L: PackedFloat32Array = ctx["L"]
	var R: PackedFloat32Array = ctx["R"]
	var total: int = ctx["total"]
	var lb: int = ctx["lb"]
	var ll: int = ctx["ll"]
	var n := int(0.22 * RATE)
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		ph += TAU * (48.0 + 130.0 * exp(-t * 32.0)) / RATE
		var v := sin(ph) * exp(-t * 16.0) * minf(1.0, float(i) / 12.0) * vol * 0.7071
		var idx := _wrap(start + i, total, lb, ll)
		if idx < 0:
			break
		L[idx] += v
		R[idx] += v


## Snare: sample-and-hold noise (chip-style) + short tone.
static func _snare(ctx: Dictionary, start: int, vol: float, seed: int) -> void:
	var L: PackedFloat32Array = ctx["L"]
	var R: PackedFloat32Array = ctx["R"]
	var total: int = ctx["total"]
	var lb: int = ctx["lb"]
	var ll: int = ctx["ll"]
	var n := int(0.2 * RATE)
	var s := seed * 7919 + 17
	var held := 0.0
	for i in n:
		var t := float(i) / RATE
		if i % 3 == 0:
			s = (s * 1103515245 + 12345) & 0x7FFFFFFF
			held = float(s) / 1073741823.5 - 1.0
		var v := (held * exp(-t * 20.0) + 0.5 * sin(TAU * 190.0 * t) * exp(-t * 45.0)) * vol
		var idx := _wrap(start + i, total, lb, ll)
		if idx < 0:
			break
		L[idx] += v * 0.62
		R[idx] += v * 0.78


static func _hat(ctx: Dictionary, start: int, vol: float, seed: int) -> void:
	var L: PackedFloat32Array = ctx["L"]
	var R: PackedFloat32Array = ctx["R"]
	var total: int = ctx["total"]
	var lb: int = ctx["lb"]
	var ll: int = ctx["ll"]
	var n := int(0.05 * RATE)
	var s := seed * 104729 + 3
	var prev := 0.0
	for i in n:
		var t := float(i) / RATE
		s = (s * 1103515245 + 12345) & 0x7FFFFFFF
		var x := float(s) / 1073741823.5 - 1.0
		var v := (x - prev) * 0.5 * exp(-t * 85.0) * vol   # first difference = bright
		prev = x
		var idx := _wrap(start + i, total, lb, ll)
		if idx < 0:
			break
		L[idx] += v * 0.8
		R[idx] += v * 0.6
