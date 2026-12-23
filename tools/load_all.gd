extends Node
## Loads every script (scripts/ and tools/) and every scene so parse errors / missing resources show up: godot --headless --path . res://tools/load_all.tscn
## Also checks the audio autoloads: startup cost, buses, volume settings, stream peaks/loops.
## Prints "load_all done, failures: N" and exits with N.
func _ready() -> void:
	var bad := 0
	var scripts: Array = _scan("res://scripts", ".gd") + _scan("res://tools", ".gd")
	for f in scripts:
		var s = load(f)
		if s == null or not (s is Script) or not s.can_instantiate():
			bad += 1
			print("FAILED: ", f)
	# Every scene (game, dev previews, tests) loads with its resources; none is instanced here.
	var scenes: Array = _scan("res://scenes", ".tscn") + _scan("res://scripts", ".tscn") + _scan("res://tools", ".tscn")
	for f in scenes:
		var ps = load(f)
		if ps == null or not (ps is PackedScene) or not ps.can_instantiate():
			bad += 1
			print("FAILED: scene ", f)
	var main_scene: String = ProjectSettings.get_setting("application/run/main_scene", "")
	if main_scene == "" or not ResourceLoader.exists(main_scene):
		bad += 1
		print("FAILED: main scene missing: ", main_scene)
	print("load_all: %d scripts, %d scenes loaded" % [scripts.size(), scenes.size()])
	bad += await _check_audio()
	print("load_all done, failures: ", bad)
	Game.quit(bad)


func _check_audio() -> int:
	var bad := 0
	var sfx_bus := AudioServer.get_bus_index("SFX")
	var mus_bus := AudioServer.get_bus_index("Music")
	if sfx_bus < 0 or mus_bus < 0:
		print("FAILED: audio buses missing (SFX %d, Music %d)" % [sfx_bus, mus_bus])
		return 1
	# Volume settings reach the buses (and Master stays at unity).
	var keep: Dictionary = Game.settings.duplicate()
	Game.settings["sfx_volume"] = 0.5
	Game.settings["music_volume"] = 0.0
	Game.apply_settings()
	if absf(AudioServer.get_bus_volume_db(sfx_bus) - linear_to_db(0.5)) > 0.01:
		print("FAILED: SFX volume not applied")
		bad += 1
	if not AudioServer.is_bus_mute(mus_bus):
		print("FAILED: music volume 0 does not mute the Music bus")
		bad += 1
	if absf(AudioServer.get_bus_volume_db(0)) > 0.01:
		print("FAILED: Master bus not at 0 dB")
		bad += 1
	Game.settings = keep
	Game.apply_settings()
	# Wait for the worker-thread crowd sounds (normally ~1 s).
	var t0 := Time.get_ticks_msec()
	while not Sfx.has_sound("crowd_bed") and Time.get_ticks_msec() - t0 < 8000:
		await get_tree().process_frame
		OS.delay_msec(5)
	if not Sfx.has_sound("crowd_bed"):
		print("FAILED: crowd sounds never finished building")
		bad += 1
	var worst := 0.0
	for k in Sfx._streams.keys():
		var st: AudioStreamWAV = Sfx._streams[k]
		var pk := _peak(st.data)
		worst = maxf(worst, pk)
		if pk > 0.97:
			print("FAILED: sound %s peaks at %.2f (clip risk)" % [k, pk])
			bad += 1
		if st.loop_mode != AudioStreamWAV.LOOP_DISABLED:
			var frames := st.data.size() / (4 if st.stereo else 2)
			if st.loop_end > frames or st.loop_begin >= st.loop_end:
				print("FAILED: sound %s loop points out of range" % k)
				bad += 1
			# Seam: last and first sample of the loop should be close.
			var a := st.data.decode_s16((st.loop_end - 1) * 2) / 32767.0
			var b := st.data.decode_s16(st.loop_begin * 2) / 32767.0
			if absf(a - b) > _max_step(st.data, 2) + 0.001:
				print("FAILED: sound %s loop seam jumps %.2f" % [k, absf(a - b)])
				bad += 1
	# Music: title theme renders on a worker at startup; check its peak and loop seam.
	t0 = Time.get_ticks_msec()
	while not Music._cache.has("title") and Time.get_ticks_msec() - t0 < 15000:
		await get_tree().process_frame
		OS.delay_msec(5)
	if not Music._cache.has("title"):
		print("FAILED: title music never rendered")
		bad += 1
	else:
		var ms: AudioStreamWAV = Music._cache["title"]
		var mp := _peak(ms.data)
		var la := ms.data.decode_s16((ms.loop_end - 1) * 4) / 32767.0
		var lb := ms.data.decode_s16(ms.loop_begin * 4) / 32767.0
		print("music: title %.1f s, loop %.1f-%.1f s, peak %.2f, seam jump %.3f (max step %.3f), render %.0f ms" % [
			ms.data.size() / 4.0 / ms.mix_rate, ms.loop_begin / float(ms.mix_rate),
			ms.loop_end / float(ms.mix_rate), mp, absf(la - lb), _max_step(ms.data, 4), float(Music.render_ms.get("title", -1))])
		if mp > 0.97 or absf(la - lb) > _max_step(ms.data, 4) + 0.001 or ms.loop_end > ms.data.size() / 4:
			print("FAILED: title music peak/loop")
			bad += 1
	print("audio: %d sounds, startup %.1f ms main thread, crowd set %.0f ms worker, worst peak %.2f" % [
		Sfx._streams.size(), Sfx.startup_ms, Sfx.crowd_ready_ms, worst])
	return bad


## Largest sample-to-sample jump (first channel) inside the stream: a loop seam
## should be no rougher than the sound itself.
static func _max_step(data: PackedByteArray, stride: int) -> float:
	var m := 0
	var prev := data.decode_s16(0)
	for i in range(stride, data.size() - 1, stride):
		var v := data.decode_s16(i)
		m = maxi(m, absi(v - prev))
		prev = v
	return m / 32767.0


static func _peak(data: PackedByteArray) -> float:
	var m := 0
	for i in range(0, data.size() - 1, 2):
		m = maxi(m, absi(data.decode_s16(i)))
	return m / 32767.0


func _scan(dir: String, ext: String = ".gd") -> Array:
	var out := []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		if f.ends_with(ext):
			out.append(dir + "/" + f)
	for sub in d.get_directories():
		out += _scan(dir + "/" + sub, ext)
	return out
