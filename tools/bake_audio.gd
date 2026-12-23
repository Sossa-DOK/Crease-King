extends Node
## Saves every synthesised sound and music track to res://baked/ for the web build:
##   godot --headless --path . res://tools/bake_audio.tscn
## The browser build has no worker threads, so making the audio there would freeze the page for several
## seconds at startup. Only the web build loads these files (see Sfx / Music); tools/build_web.sh runs this.

const PIECES := ["title", "break", "win", "lose"]
const TIMEOUT_MS := 60000


func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	while not (Sfx.crowd_ready() and Music.has_rendered(PIECES)):
		if Time.get_ticks_msec() - t0 > TIMEOUT_MS:
			print("BAKE FAILED: audio never finished rendering")
			Game.quit(1)
			return
		await get_tree().process_frame
	var bad := _save_all(Sfx._streams, Sfx.BAKED_DIR) + _save_all(Music._cache, Music.BAKED_DIR)
	print("BAKE DONE: %d sounds, %d music tracks, failures: %d" % [Sfx._streams.size(), Music._cache.size(), bad])
	Game.quit(mini(bad, 1))


func _save_all(streams: Dictionary, dir: String) -> int:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	var bad := 0
	for key: String in streams:
		var err := ResourceSaver.save(streams[key], dir + key + ".res", ResourceSaver.FLAG_COMPRESS)
		if err != OK:
			print("BAKE FAILED: %s%s (%s)" % [dir, key, error_string(err)])
			bad += 1
	return bad
