extends RefCounted
## Computer decisions: what to bowl, how to bat, which bowler to use.
## choose_delivery() and choose_shot() think in a right-hander's terms (+x / + angle = leg side);
## match.gd mirrors what goes in and comes out for a left-hander.

const BP = preload("res://scripts/core/ball_physics.gd")

const PACE_TYPES := ["Stock", "Outswinger", "Inswinger", "Off Cutter", "Slower Ball"]
const MEDIUM_TYPES := ["Stock", "Outswinger", "Inswinger", "Leg Cutter", "Slower Ball"]
const OFF_SPIN_TYPES := ["Off Break", "Arm Ball", "Doosra", "Floater"]
const LEG_SPIN_TYPES := ["Leg Break", "Googly", "Top Spinner", "Slider"]


static func delivery_types(style: String) -> Array:
	match style:
		"pace":
			return PACE_TYPES
		"medium", "":
			return MEDIUM_TYPES
		"off_spin":
			return OFF_SPIN_TYPES
		"leg_spin":
			return LEG_SPIN_TYPES
	return MEDIUM_TYPES


static func is_spin(style: String) -> bool:
	return style == "off_spin" or style == "leg_spin"


## Builds the physical spec for a delivery.
## line: x at the stumps the bowler aims for. length: metres from the
## batter's stumps to the bounce spot. accuracy 0..1 (1 = perfect).
## left_bat: a left-hander is on strike. Swing is bowled to the batter (an outswinger always leaves them),
## but spin and cutters turn the way the bowler's fingers send them: an off break comes in to a
## right-hander and leaves a left-hander.
static func make_spec(style: String, type_name: String, bowl_skill: float, line: float, length: float,
		accuracy: float, speed_scale: float, rng: RandomNumberGenerator, left_bat: bool = false) -> Dictionary:
	var spin := is_spin(style)
	var base_kmh := 138.0 if style == "pace" else (124.0 if style == "medium" or style == "" else 84.0)
	base_kmh += (bowl_skill - 70.0) * 0.25 + rng.randf_range(-3.0, 3.0)
	var hand := -1.0 if left_bat else 1.0   # x direction of the batter's leg side
	var swing := 0.0
	var dev := rng.randf_range(-0.25, 0.25) if not spin else 0.0
	var e := 0.56 if not spin else 0.5
	var keep := 0.9 if not spin else 0.82
	var skill_k := 0.6 + 0.4 * bowl_skill / 100.0
	match type_name:
		"Outswinger":
			swing = -rng.randf_range(1.2, 2.4) * skill_k * hand
		"Inswinger":
			swing = rng.randf_range(1.2, 2.2) * skill_k * hand
		"Off Cutter":
			dev = rng.randf_range(0.5, 1.0) * skill_k
			base_kmh -= 8.0
		"Leg Cutter":
			dev = -rng.randf_range(0.5, 1.0) * skill_k
			base_kmh -= 6.0
		"Slower Ball":
			base_kmh *= 0.8
			e = 0.5
		"Off Break":
			dev = rng.randf_range(1.0, 2.0) * skill_k
		"Doosra":
			dev = -rng.randf_range(0.9, 1.7) * skill_k
		"Arm Ball":
			dev = -rng.randf_range(0.0, 0.3)
			base_kmh += 7.0
			keep = 0.9
		"Floater":
			swing = -rng.randf_range(0.3, 0.7)
			base_kmh -= 5.0
			dev = rng.randf_range(0.2, 0.6)
		"Leg Break":
			dev = -rng.randf_range(1.1, 2.2) * skill_k
		"Googly":
			dev = rng.randf_range(0.9, 1.8) * skill_k
		"Top Spinner":
			e = 0.62
			dev = rng.randf_range(-0.3, 0.3)
		"Slider":
			base_kmh += 6.0
			keep = 0.92
			dev = rng.randf_range(-0.3, 0.1)
	# Accuracy scatter
	var miss := (1.0 - clampf(accuracy, 0.0, 1.0))
	line += rng.randfn(0.0, 0.05 + miss * 0.55)
	# Yorkers are the hardest ball to land: a little extra length scatter even from a perfect release.
	var yorker_k := 0.18 + miss * 0.6 if length >= 0.0 and length < 1.6 else 0.0
	length += rng.randfn(0.0, 0.25 + miss * 2.2 + yorker_k)
	length = clampf(length, -1.5, 14.0)
	# The odd wayward ball (more often from an inaccurate bowler): source of wides.
	if rng.randf() < 0.1 * (1.3 - clampf(accuracy, 0.0, 1.0)):
		line += rng.randf_range(0.6, 1.15) * (-1.0 if rng.randf() < 0.55 else 1.0) * hand
	var speed := base_kmh / 3.6 * speed_scale
	var release := Vector3(-0.25, 2.15, BP.CREASE_Z + 0.4)
	if spin:
		release.y = 2.0
	var tz := -BP.STUMPS_Z + length
	var full_toss := length < 0.0
	if full_toss:
		tz = -BP.STUMPS_Z - 1.0   # dips past the batter: effectively a full toss
	# Aim so the ball's line at the stumps is roughly `line` (before deviation)
	var tx := lerpf(release.x, line, (release.z - tz) / (release.z + BP.STUMPS_Z))
	return {
		"release": release, "target": Vector3(tx, BP.R, tz), "speed": speed,
		"swing": swing, "deviation": dev, "bounce_e": e, "keep": keep,
		"kmh": base_kmh, "type": type_name, "length": length, "full_toss": full_toss,
	}


## What the computer bowls this ball. Returns {"type", "line", "length"}.
static func choose_delivery(style: String, inn, rng: RandomNumberGenerator) -> Dictionary:
	var types := delivery_types(style)
	var type_name: String = types[0]
	var r := rng.randf()
	if r < 0.55:
		type_name = types[0]
	else:
		type_name = types[rng.randi_range(1, types.size() - 1)]
	var spin := is_spin(style)
	var line := rng.randf_range(-0.35, 0.05)
	var length := rng.randf_range(4.0, 7.0) if not spin else rng.randf_range(3.5, 5.5)
	var death: bool = inn.balls_remaining() <= 12 and inn.overs_limit >= 3
	if not spin:
		var v := rng.randf()
		if (death and v < 0.45) or v < 0.08:
			length = rng.randf_range(0.4, 1.4)   # yorker
		elif v > 0.9:
			length = rng.randf_range(8.5, 10.0)  # bouncer
	return {"type": type_name, "line": line, "length": length}


## Picks the next bowler from the eligible list, preferring good bowlers.
static func choose_bowler(inn, rng: RandomNumberGenerator) -> int:
	var elig: Array = inn.eligible_bowlers()
	var best := -1
	var best_score := -1e9
	for i in elig:
		var p: Dictionary = inn.bowling["players"][i]
		var card: Dictionary = inn.bowl_cards.get(i, {})
		var s: float = p["bowl"] + rng.randf_range(0.0, 18.0)
		if card.size() > 0 and card["balls"] > 0:
			var econ: float = card["runs"] * 6.0 / card["balls"]
			s -= econ * 2.0
			s += card["wickets"] * 4.0
		if s > best_score:
			best_score = s
			best = i
	return best


## Aggression 0..1 for the batting side.
static func aggression(inn) -> float:
	var a := 0.35
	var wk_left: int = 10 - inn.wickets
	if inn.target > 0:
		var rrr: float = inn.required_rate()
		a = clampf(0.15 + rrr / 14.0, 0.1, 1.0)
		if inn.runs_needed() <= 6:
			a = 0.3
	else:
		var frac: float = float(inn.legal_balls) / float(inn.overs_limit * 6)
		a = 0.32 + frac * 0.45
		a += clampf((12.0 - inn.overs_limit) / 7.0, 0.0, 1.0) * 0.32   # short games: slog from the start
	if wk_left <= 4:
		a *= 0.75 if wk_left == 4 else 0.65   # the tail tries to bat the overs out
	if inn.balls_remaining() <= 6:
		a = maxf(a, 0.85)
	return clampf(a, 0.05, 1.0)


## How the computer plays a ball.
## info: {"ball": Vector3 at contact, "length": float, "t_contact", "t_stumps",
##        "would_hit_stumps": bool, "deviation": float, "kmh": float}
## Returns {"shot", "loft", "angle", "delta"}
static func choose_shot(info: Dictionary, skill: float, aggr: float, difficulty: int,
		fielder_angles: Array, rng: RandomNumberGenerator, free_hit: bool = false) -> Dictionary:
	var ball: Vector3 = info["ball"]
	var length: float = info["length"]
	var on_stumps: bool = info["would_hit_stumps"]
	var res := {"shot": "attack", "loft": false, "angle": NAN, "delta": 0.0}
	if free_hit:
		aggr = 1.0
	# Leave wide balls outside off sometimes.
	if not on_stumps and ball.x < -0.55 and rng.randf() < 0.55 - aggr * 0.4:
		res["shot"] = "leave"
		return res
	var good_length := length >= 4.0 and length <= 7.0
	if good_length and on_stumps and rng.randf() > aggr * 1.2:
		res["shot"] = "defend"
	elif length >= 0.0 and length < 1.6 and rng.randf() > aggr:
		res["shot"] = "defend"
	if res["shot"] == "attack":
		var easy := length < 0.0 or (length > 1.6 and length < 4.0) or ball.x < -0.6 or length > 7.5
		var yorker := length >= 0.0 and length < 1.6
		# Hitting out (short games, death overs, a steep chase) means going over the top far more often.
		var hit_out := maxf(0.0, aggr - 0.6)
		if difficulty >= 0:
			hit_out *= [0.3, 0.55, 1.0][clampi(difficulty, 0, 2)]   # vs a human bowler: tamer on Easy/Normal
		res["loft"] = rng.randf() < aggr * (0.65 + hit_out * 0.4 if easy else (0.1 if yorker else 0.32 + hit_out * 0.6))
		res["angle"] = _pick_gap(ball, length, res["loft"], fielder_angles, rng)
	# Timing error
	var sd := 0.03 + (100.0 - skill) / 100.0 * 0.045
	if good_length and on_stumps:
		sd += 0.012
	if absf(info.get("deviation", 0.0)) > 1.0:
		sd += 0.01
	if info.get("kmh", 120.0) > 140.0:
		sd += 0.008
	if difficulty >= 0:
		sd *= [1.6, 1.4, 0.85][clampi(difficulty, 0, 2)]   # vs a human bowler; -1 (CPU v CPU) = neutral
	if res["shot"] == "defend":
		sd *= 0.8
	else:
		# Slogging is riskier: short games and the death overs cost wickets, as in real limited-overs cricket.
		sd *= 1.0 + clampf(aggr - 0.45, 0.0, 0.45) * 1.2
	res["delta"] = rng.randfn(0.0, sd)
	return res


## Find a direction with the most room between fielders.
static func _pick_gap(ball: Vector3, length: float, loft: bool, fielder_angles: Array, rng: RandomNumberGenerator) -> float:
	var lo := -70.0
	var hi := 70.0
	if length > 7.0 and ball.y > 0.9:
		if ball.x > -0.3:
			lo = 40.0
			hi = 110.0     # pull
		else:
			lo = -115.0
			hi = -60.0     # cut
	elif ball.x < -0.3:
		lo = -95.0
		hi = 10.0
	elif ball.x > 0.15:
		lo = 0.0
		hi = 110.0
	else:
		lo = -45.0
		hi = 55.0
	var best := (lo + hi) * 0.5
	var best_gap := -1.0
	var a := lo
	while a <= hi:
		var gap := 180.0
		for fa in fielder_angles:
			# fa: [angle, distance]
			var relevant: bool = (fa[1] > 40.0) if loft else (fa[1] < 45.0)
			if not relevant:
				continue
			gap = minf(gap, absf(angle_difference(deg_to_rad(a), deg_to_rad(fa[0]))) * 57.2958)
		gap += rng.randf_range(0.0, 6.0)
		if gap > best_gap:
			best_gap = gap
			best = a
		a += 7.5
	return best
