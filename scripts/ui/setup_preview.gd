extends Node
## Dev preview: drives the setup screen through the toss. --scene=setup_preview

var s: Control
var t := 0.0
var step := 0


func _ready() -> void:
	Game.human_side = 0
	s = load("res://scenes/setup.tscn").instantiate()
	add_child(s)


func _process(delta: float) -> void:
	t += delta
	if step == 0 and t > 1.0:
		step = 1
		s._change("you", 1)
		s._to_toss()
	elif step == 1 and t > 2.0:
		step = 2
		s._call(0)
