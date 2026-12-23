extends Node3D
## Dev preview of the HUD with demo data (no gameplay): cycles banners, meter,
## timing, choice list, scorecard and innings break. Open with --scene=hud_preview.

const Hud = preload("res://scripts/match/hud.gd")
const Result = preload("res://scripts/ui/result.gd")

var hud
var t := 0.0
var step := -1


func _ready() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.25, 0.55, 0.3)
	add_child(env)
	var cam := Camera3D.new()
	add_child(cam)
	if Game.innings.size() < 2:
		var r = Result.new()
		r._fake_match()
		r.free()
	hud = Hud.new()
	add_child(hud)
	hud.set_teams(Game.teams, Game.batting_side())


func _process(delta: float) -> void:
	t += delta
	var inn = Game.innings[Game.current]
	hud.update_live(inn, "T. Varga", "E. Rathmore", "R. Pindar")
	var s := int(t / 1.2)
	if s != step:
		step = s
		match s % 8:
			0:
				hud.show_banner("SIX!", Color(0.4, 1.0, 0.5), 1.1, "Huge hit over long on")
				hud.set_prompts([Controls.prompt("aim", "Aim shot"), Controls.prompt("shot_normal", "Normal shot"),
					Controls.prompt("shot_loft", "Loft"), Controls.prompt("shot_defend", "Defend")])
			1:
				hud.show_timing(-0.04, "clean")
				hud.set_delivery_info("Rex Pindar - Fast", "Good length")
			2:
				hud.show_meter(0.78, 0.9)
				hud.show_banner("BOWLED!", Color(1, 0.3, 0.3), 1.1, "T. Varga 23 (18)")
			3:
				hud.hide_meter()
				hud.toggle_scorecard(Game.innings, 1)
			4:
				hud.toggle_scorecard(Game.innings, 1)
				hud.show_choice("Choose your bowler", ["Rex Pindar  (Fast 80)  1.0-0-8-1", "Ivo Stannard  (Fast 78)",
					"Gus Holloway  (Leg spin 70)", "Arlo Quennell  (Medium 45)"], func(_k): pass)
			5:
				hud._clear_overlay()
				hud.show_meter(0.3, -1.0)
			6:
				hud.hide_meter()
				hud.show_innings_break(Game.innings, func(): pass)
			7:
				hud._clear_overlay()
