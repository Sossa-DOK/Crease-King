extends Node
## Dev preview: opens the title screen's panels in turn. --scene=menu_preview

const HowTo = preload("res://scripts/ui/howto_panel.gd")
const ControlsPanel = preload("res://scripts/ui/controls_panel.gd")
const SettingsPanel = preload("res://scripts/ui/settings_panel.gd")
const PauseMenu = preload("res://scripts/match/pause_menu.gd")

var m: Control
var t := 0.0
var step := 0
var pm


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	m = load("res://scenes/main_menu.tscn").instantiate()
	add_child(m)


func _process(delta: float) -> void:
	t += delta
	var s := int(t / 1.0)
	if s == step:
		return
	step = s
	match s:
		1:
			m._open(HowTo.new(m._close))
		2:
			m.sub._turn(1)
		3:
			m.sub._turn(2)
		4:
			m._open(ControlsPanel.new(m._close))
		5:
			m._open(SettingsPanel.new(m._close))
		6:
			m._close()
			pm = PauseMenu.new()
			add_child(pm)
			Game.start_match()
			pm.open()
		7:
			pm._confirm("Quit to the main menu? This match will be lost.", func(): pass)
