extends Node
## Dev tool: every World Cup nation and club against every other, using the
## kit resolver the figures use. Prints the closest shirt pairs after the
## alternate-kit swap (the batting side's shirt vs the fielders') and any kit
## that is too close to the grass. Headless:
##   godot --headless --path . res://scripts/match/visual/kit_check.tscn
const Figure = preload("res://scripts/match/figure.gd")
const Nations = preload("res://scripts/core/nations.gd")
const Teams = preload("res://scripts/core/teams.gd")


func _ready() -> void:
	var sides: Array = []
	for i in Nations.count():
		sides.append(Nations.get_team(i))
	var nn := sides.size()
	for i in 8:
		sides.append(Teams.get_team(i))
	var worst: Array = []
	var bad := 0
	for group in [[0, nn], [nn, sides.size()]]:
		for a in range(group[0], group[1]):
			for b in range(group[0], group[1]):
				if a >= b:
					continue
				var A: Dictionary = sides[a]
				var B: Dictionary = sides[b]
				var a_alt := str(A["name"]) > str(B["name"])
				var ka := Figure.resolve_kit(A["color"], A["trim"], B["color"], a_alt)
				var kb := Figure.resolve_kit(B["color"], B["trim"], A["color"], not a_alt)
				var d := Figure.kit_distance(ka[0], kb[0])
				if not (ka[0] as Color).is_equal_approx(A["color"]) or not (kb[0] as Color).is_equal_approx(B["color"]):
					print("alt kit: ", A["short"], " v ", B["short"], " -> ", ka[0], " / ", kb[0])
				# whole-kit distance: shirts + trousers
				var ta: Color = ka[2] if ka[2].a > 0.0 else (ka[0] as Color).darkened(0.28)
				var tb: Color = kb[2] if kb[2].a > 0.0 else (kb[0] as Color).darkened(0.28)
				var dk := (d + Figure.kit_distance(ta, tb)) * 0.5
				worst.append([d, dk, str(A["name"]), str(B["name"]), ka[0], kb[0]])
				if Figure.kits_clash(ka[0], kb[0]):
					bad += 1
					print("CLASH ", A["name"], " v ", B["name"], " shirts ", ka[0], " / ", kb[0], " d=", snappedf(d, 0.001))
	worst.sort_custom(func(x, y): return x[0] < y[0])
	for k in mini(8, worst.size()):
		var w: Array = worst[k]
		print("closest %d: %s v %s  shirt d=%.3f kit d=%.3f" % [k, w[2], w[3], w[0], w[1]])
	print("KIT CHECK pairs ", worst.size(), " clashes ", bad)
	get_tree().quit(0 if bad == 0 else 1)
