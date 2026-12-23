extends RefCounted
## Computer decisions: what to bowl, how to bat, which bowler to use.
## choose_shot() thinks in a right-hander's terms (+x / + angle = leg side); match.gd mirrors what goes in and
## comes out for a left-hander.

const BP = preload("res://scripts/core/ball_physics.gd")
const Del = preload("res://scripts/core/deliveries.gd")

static func is_spin(style: String) -> bool:
	return Del.is_spin(style)


## What the computer bowls this ball. Returns {"type", "line", "length"}, line in match coordinates.
## prof: Del.profile() of the bowler. ctx: "left_bat", "round" (round the wicket), "bat" (striker's batting
## rating), "recent" (this bowler's last deliveries, newest last: [{"type", "runs"}]).
## It works the batter over rather than rolling dice: a bowler leans on the stock ball and a favourite, sets one
## ball up with another, and doesn't serve up again what was just hit for four.
static func choose_delivery(prof: Dictionary, inn, rng: RandomNumberGenerator, ctx: Dictionary = {}) -> Dictionary:
	var types: Array = prof["types"]
	var spin := is_spin(prof["style"])
	var recent: Array = ctx.get("recent", [])
	var last: String = recent[-1]["type"] if recent.size() > 0 else ""
	var hit: bool = recent.size() > 0 and int(recent[-1]["runs"]) >= 4
	var death: bool = inn.balls_remaining() <= 12 and inn.overs_limit >= 3
	var tail: bool = float(ctx.get("bat", 60.0)) < 40.0
	var used := {}
	for r in recent.slice(-6):
		used[r["type"]] = int(used.get(r["type"], 0)) + 1
	var weights: Array = []
	var total := 0.0
	for t: String in types:
		var k := 1.0
		if t == types[0]:
			k = 3.0
		elif t in ["Bouncer", "Yorker", "Effort Ball", "Flipper", "Reverse Swing", "Doosra"]:
			k = 0.6   # surprise balls: they work because they're rare
		if t == prof["favourite"]:
			k *= 1.8
		if t == last:
			k *= 0.25 if hit else (0.45 if t != types[0] else 0.7)
		k /= 1.0 + 0.4 * float(used.get(t, 0)) if t != types[0] else 1.0
		for pair in SET_UPS:
			if t == pair[1] and last == pair[0]:
				k *= 2.5
		if death:
			k *= {"Yorker": 5.0, "Slower Ball": 3.0, "Reverse Swing": 3.0, "Quicker Ball": 2.5, "Flighted": 0.4}.get(t, 1.0)
		if tail:
			k *= {"Yorker": 3.0, "Inswinger": 1.6, "Reverse Swing": 2.5, "Flipper": 2.5, "Googly": 1.8, "Quicker Ball": 1.6}.get(t, 1.0)
		if t == "Bouncer" and int(used.get(t, 0)) >= 2:
			k = 0.0
		weights.append(k)
		total += k
	var x := rng.randf() * total
	var type_name: String = types[0]
	for i in types.size():
		x -= weights[i]
		if x <= 0.0 and weights[i] > 0.0:
			type_name = types[i]
			break
	var length := Del.start_length(type_name) + rng.randf_range(-0.7, 0.7)
	if type_name == "Yorker":
		length = rng.randf_range(0.4, 1.4)
	elif type_name == "Bouncer":
		length = rng.randf_range(8.6, 9.8)
	elif type_name == "Stock" and rng.randf() < 0.2:
		length += rng.randf_range(-2.0, 2.0)   # a fuller or shorter one now and then
	# Aim so that it ends up threatening the off stump after it has moved, not before.
	var left_bat: bool = ctx.get("left_bat", false)
	var hand := -1.0 if left_bat else 1.0
	var finish := rng.randf_range(-0.42, 0.06) if not spin else rng.randf_range(-0.38, 0.1)
	var line := finish * hand - Del.movement(prof, type_name, length, left_bat, ctx.get("round", false)) * 0.85
	return {"type": type_name, "line": line, "length": length}


## Pairs that work one after the other: the first makes the second harder to read.
const SET_UPS := [["Outswinger", "Inswinger"], ["Outswinger", "Off Cutter"], ["Inswinger", "Outswinger"],
	["Inswinger", "Leg Cutter"], ["Bouncer", "Yorker"], ["Bouncer", "Outswinger"], ["Effort Ball", "Slower Ball"],
	["Stock", "Reverse Swing"], ["Off Break", "Arm Ball"], ["Off Break", "Doosra"], ["Big Turner", "Arm Ball"],
	["Leg Break", "Googly"], ["Leg Break", "Slider"], ["Big Turner", "Flipper"], ["Flighted", "Quicker Ball"],
	["Top Spinner", "Flighted"], ["Quicker Ball", "Flighted"]]


## Does the computer go round the wicket to this batter? Settled per bowler and over, so nobody swaps sides
## at random mid-over (only when the strike moves between a right- and a left-hander).
static func goes_round(prof: Dictionary, left_bat: bool, over: int, salt: int) -> bool:
	var opposite: bool = bool(prof["left_arm"]) != left_bat   # e.g. right-arm to a left-hander
	var chance := 0.35 if opposite else 0.08
	if prof["style"] == "off_spin":
		chance = 0.6 if opposite else 0.12
	elif prof["style"] == "leg_spin":
		chance = 0.3 if opposite else 0.15
	return float(absi(hash([salt, over, left_bat])) % 1000) / 1000.0 < chance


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
