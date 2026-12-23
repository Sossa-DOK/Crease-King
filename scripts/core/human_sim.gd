extends RefCounted
## A pretend human for the stats harness (--human-sim=bat|bowl|both).
## Presses with realistic timing error and aims fairly randomly, or picks
## marker spots and stops the power meter with imperfect accuracy.

const AI = preload("res://scripts/core/ai.gd")

const TIMING_SD := 0.065       # seconds, a decent club-level player
const NO_PRESS := 0.04         # sometimes they just don't press


## Returns a shot dict like AI.choose_shot: {"shot", "loft", "angle", "delta"}.
static func bat_shot(info: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var res := {"shot": "attack", "loft": false, "angle": NAN, "delta": 0.0}
	if rng.randf() < NO_PRESS:
		res["shot"] = "leave"
		return res
	var length: float = info["length"]
	var ball: Vector3 = info["ball"]
	var good_length := length >= 4.0 and length <= 7.0
	var easy := length < 0.0 or (length > 1.6 and length < 4.0) or length > 7.5 or ball.x < -0.6
	if ball.x < -0.65 and not info.get("would_hit_stumps", false) and rng.randf() < 0.35:
		res["shot"] = "leave"                           # lets the wide one go
		return res
	if rng.randf() < (0.3 if good_length else 0.1):
		res["shot"] = "defend"
	else:
		# Goes over the top more when the game calls for it (short games, a big chase).
		res["loft"] = rng.randf() < (0.3 if easy else 0.1) + float(info.get("aggr", 0.4)) * 0.3
		var r := rng.randf()
		if r < 0.2:
			res["angle"] = NAN                          # stick centred: auto direction
		elif r < 0.3:
			res["angle"] = rng.randf_range(-100.0, 100.0)  # random aim
		else:
			# looks at the field radar and aims for a gap
			res["angle"] = AI._pick_gap(ball, length, res["loft"], info.get("fielders", []), rng) \
				+ rng.randf_range(-12.0, 12.0)
	var sd := TIMING_SD
	if OS.has_environment("CK_SIM_SD"):
		sd = float(OS.get_environment("CK_SIM_SD"))   # harness experiments
	res["delta"] = rng.randfn(0.0, sd)
	return res


## Returns {"type", "line", "length", "accuracy"} for a human bowler.
static func bowl_choice(types: Array, spin: bool, rng: RandomNumberGenerator) -> Dictionary:
	# The marker starts on a good length, so most players bowl there; some try yorkers or experiment.
	var length := rng.randf_range(1.0, 9.0) if not spin else rng.randf_range(2.0, 7.0)
	var pick := rng.randf()
	if pick < 0.7:
		length = rng.randf_range(4.0, 7.0)
	elif pick < 0.85 and not spin:
		length = rng.randf_range(0.3, 1.5)
	var acc := pow(rng.randf_range(0.6, 0.9), 0.6)
	var line := rng.randf_range(-0.5, 0.15)
	# Harness experiments: fixed meter accuracy / length / line.
	if OS.has_environment("CK_SIM_ACC"):
		acc = float(OS.get_environment("CK_SIM_ACC"))
	if OS.has_environment("CK_SIM_LEN"):
		length = float(OS.get_environment("CK_SIM_LEN")) + rng.randf_range(-0.3, 0.3)
	if OS.has_environment("CK_SIM_LINE"):
		line = float(OS.get_environment("CK_SIM_LINE"))
	return {"type": types[rng.randi_range(0, types.size() - 1)], "line": line,
		"length": length, "accuracy": acc}
