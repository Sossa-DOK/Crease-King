extends RefCounted
## Turns a batting input (shot type, aim, timing) and the delivery into an
## outcome: a clean hit with an exit velocity, an edge, or a miss.
## Used for both the human batter and the computer batter.

const BP = preload("res://scripts/core/ball_physics.gd")

const MISS_WINDOW := 0.17       # seconds either side of perfect
const PERFECT := 0.022

# A human's timing: seconds between the bat and the ball reaching the hitting point. The timing bar shows
# exactly these zones, so what it says is what the shot was judged on.
const HUMAN_WINDOW := [0.14, 0.12, 0.10]   # Easy / Normal / Hard: outside this the bat misses the ball
const HUMAN_MIDDLE := 0.03                 # "PERFECT": out of the middle
const HUMAN_GOOD := 0.06                   # "GOOD"
const DEFEND_WINDOW := 1.25                # a block is easier to time than an attacking shot

# Where each aim direction sends the ball (degrees, + = leg side). The eight keyboard directions go into the
# gaps of the usual fields; they used to point straight at mid-off, cover and point.
const AIM_IN := [0.0, 45.0, 90.0, 135.0, 180.0]
const AIM_OUT := [0.0, 36.0, 74.0, 120.0, 163.0]


## ctx keys:
##  shot: "attack" | "defend" | "leave"
##  loft: bool
##  angle: float degrees (0 = straight back, + = towards +X, - = towards -X) or NAN for auto
##  delta: press time minus ideal contact time (seconds)
##  ball: Vector3 ball position at contact
##  ball_vel: Vector3 ball velocity at contact
##  length: metres from the batter's stumps to where the ball pitched (-1 = full toss)
##  deviation: lateral m/s the ball took off the pitch (spin/seam)
##  skill: 0-100 batting skill
##  rng: RandomNumberGenerator
##  assist: 0..1 multiplier on uppish mistimes (human batting on Easy/Normal), default 1
##  human: true when a player timed it: judged on HUMAN_WINDOW, with much less luck than the CPU's model
##  difficulty: 0..2, used with human
##  left: true for a left-handed batter. Ball, angle and the returned velocity stay in match coordinates
##        (+X = a right-hander's leg side); the shot is worked out in a right-hander's terms and mirrored.
## Returns {"contact": bool, "kind": String, "vel": Vector3, "quality": float,
##          "angle": float, "played_on": bool} plus "why" (String) when the shot did not suit the ball.
static func resolve(ctx: Dictionary) -> Dictionary:
	if ctx.get("left", false):
		var m := ctx.duplicate()
		m["left"] = false
		m["ball"] = mirror_x(ctx["ball"])
		m["ball_vel"] = mirror_x(ctx["ball_vel"])
		m["angle"] = -float(ctx.get("angle", NAN))
		m["deviation"] = -float(ctx.get("deviation", 0.0))
		var res := resolve(m)
		res["vel"] = mirror_x(res["vel"])
		res["angle"] = -float(res["angle"])
		return res
	var rng: RandomNumberGenerator = ctx["rng"]
	var shot: String = ctx["shot"]
	var out := {"contact": false, "kind": "leave", "vel": Vector3.ZERO, "quality": 0.0,
		"angle": 0.0, "played_on": false}
	if shot == "leave":
		return out
	var ball: Vector3 = ctx["ball"]
	var bvel: Vector3 = ctx["ball_vel"]
	var delta: float = ctx["delta"]
	var skill: float = ctx.get("skill", 50)
	var loft: bool = ctx.get("loft", false)
	var length: float = ctx.get("length", 5.0)
	var human: bool = ctx.get("human", false)
	var window := MISS_WINDOW * (DEFEND_WINDOW if shot == "defend" else 1.0)
	if human:
		window = human_window(int(ctx.get("difficulty", 1)), shot)
	# Out of reach or completely mistimed: a play-and-miss.
	if absf(delta) > window or ball.x < -1.05 or ball.x > 0.95 or ball.y > 2.05:
		out["kind"] = "miss"
		return out

	# --- Quality ---
	# Forgiving near the sweet spot, falling away quickly towards the edge of the window.
	var tq := 1.0 - pow(clampf((absf(delta) - PERFECT) / (window - PERFECT), 0.0, 1.0), 1.4)
	var sk := 0.72 + 0.28 * skill / 100.0
	if human:
		# Timing decides it: full marks anywhere in the PERFECT zone, down to a feeble mishit at the edge.
		tq = 1.0 - 0.8 * pow(clampf((absf(delta) - HUMAN_MIDDLE) / (window - HUMAN_MIDDLE), 0.0, 1.0), 1.1)
		sk = 0.86 + 0.14 * skill / 100.0
	var diff := 1.0
	if length < 0.0:
		diff *= 1.06                       # full toss
	elif length < 1.8:
		diff *= 0.88 if shot == "attack" else 0.95   # yorker: hard to get under, easy to dig out
	elif length < 4.0:
		diff *= 1.0                        # full, driveable
	elif length < 7.0:
		diff *= 0.88                       # good length
	else:
		diff *= 0.96                       # short
	if ball.x > -0.5 and ball.x < 0.05:
		diff *= 0.93                       # the corridor around off stump
	elif ball.x < -0.65:
		diff *= 1.02                       # width to free the arms
	var angle: float = ctx.get("angle", NAN)
	if is_nan(angle):
		angle = auto_angle(shot, ball, length, rng)
	if ball.y > 1.35 and absf(angle) < 60.0 and shot == "attack":
		diff *= 0.75                       # driving a bouncer
		out["why"] = "Too short to drive"
	if ball.x < -0.35 and angle > 35.0:
		diff *= 0.74                       # across the line to the leg side
		out["why"] = "Across the line"
	elif ball.x > 0.2 and angle < -35.0:
		diff *= 0.8                        # forcing a leg-stump ball through off
		out["why"] = "No room outside off"
	if absf(ctx.get("deviation", 0.0)) > 1.0:
		diff *= 0.93
	if loft and length >= 0.0 and length < 1.8:
		diff *= 0.75                       # lofting a yorker
		out["why"] = "Too full to loft"
	var q := clampf(tq * sk * diff, 0.0, 1.0)
	if shot == "defend":
		q = clampf(q * 1.25, 0.0, 1.0)
	out["quality"] = q
	out["contact"] = true

	# --- Edges ---
	var p_edge := 0.0
	# Always a small chance of a nick, much more when mistimed or against a good ball.
	if shot == "defend":
		p_edge = clampf(0.015 + (0.5 - q) * 0.8, 0.015, 0.35)
	else:
		p_edge = clampf(0.025 + (0.68 - q) * 0.95, 0.025, 0.55)
	if human:
		# Middle a sensible shot and it never nicks; nicks come from bad timing or the wrong shot.
		p_edge = clampf((0.5 - q) * 1.3, 0.0, 0.5) * (0.5 if shot == "defend" else 1.0)
	var assist: float = ctx.get("assist", 1.0)
	var incoming := Vector2(bvel.x, bvel.z).length()
	if rng.randf() < p_edge:
		var top := (ball.y > 1.15 or loft) and rng.randf() < 0.55 and shot != "defend"
		if top:
			out["kind"] = "top_edge"
			var a := angle + rng.randf_range(-70.0, 70.0)
			var sp := rng.randf_range(13.0, 21.0)
			out["vel"] = _vel(a, sp, rng.randf_range(50.0, 72.0))
			out["angle"] = a
		elif ball.x > 0.05 and rng.randf() < 0.5:
			out["kind"] = "inside_edge"
			out["played_on"] = rng.randf() < 0.35
			var a2 := rng.randf_range(150.0, 178.0)
			out["vel"] = _vel(a2, incoming * rng.randf_range(0.2, 0.45), rng.randf_range(-5.0, 8.0))
			out["angle"] = a2
		else:
			out["kind"] = "edge"
			# Outside edge: mostly a thin nick flying fine towards keeper and slip.
			var a3 := clampf(-180.0 + absf(rng.randfn(0.0, 20.0)), -180.0, -120.0)
			var keep := rng.randf_range(0.5, 0.85) if shot != "defend" else rng.randf_range(0.3, 0.6)
			out["vel"] = _vel(a3, incoming * keep, rng.randf_range(1.0, 12.0))
			out["angle"] = a3
		return out

	# --- Clean contact ---
	out["kind"] = "clean"
	if human:
		# Inside the PERFECT zone it goes where it was aimed.
		angle -= signf(delta) * maxf(0.0, absf(delta) - HUMAN_MIDDLE) * 260.0
		angle += rng.randfn(0.0, (1.0 - q) * 8.0 + 1.0)
	else:
		angle -= delta * 210.0               # early = pulled to leg, late = steered to off
		angle += rng.randfn(0.0, (1.0 - q) * 15.0 + 2.0)
	var speed := 0.0
	var launch := 0.0
	var power := 0.86 + 0.24 * skill / 100.0
	if shot == "defend":
		speed = 2.5 + 5.0 * q + incoming * 0.05
		launch = rng.randf_range(-12.0, 1.0)
		angle *= 0.55
	elif loft:
		# Carry depends strongly on the quality of the strike (q = timing x skill x how hittable the ball is):
		#   q >= ~0.85 (a full / short / wide ball middled): 55-75 m, four or six;
		#   q 0.55-0.8 (lofting a good-length ball, or not quite timed): 37-48 m, over the ring and into the
		#     deep, mostly two or three and a fair chance of a catch on the run;
		#   q < 0.55 (mistimed, miscue 0..1): it climbs and dies at 15-30 m, a steepler for the ring fielders.
		var miscue := clampf((0.55 - q) / 0.25, 0.0, 1.0)
		speed = ((19.75 + 13.0 * (q - 0.55) + 25.0 * maxf(0.0, q - 0.78)) * power + incoming * 0.05) \
				* (1.0 - 0.3 * miscue)
		launch = 26.0 + 16.0 * miscue + rng.randf_range(-5.0, 5.0)
	else:
		# Well-timed ground shots are hit hard enough to beat the ring and run away to the rope.
		speed = (10.0 + 20.0 * q) * power + incoming * 0.1
		launch = 1.0 + rng.randf_range(-3.0, 5.0)
		var dug_out := length >= 0.0 and length < 1.8
		if dug_out:
			speed *= 0.8                         # jammed out of the blockhole: along the ground, less power
			launch = rng.randf_range(-4.0, 3.0)
		if rng.randf() < (1.0 - q) * 0.25 * assist * (0.4 if dug_out else 1.0):
			launch += rng.randf_range(8.0, 22.0)  # uppish, catchable (off the splice: no power behind it)
			speed *= 0.9
	out["angle"] = angle
	out["vel"] = _vel(angle, speed, launch)
	return out


## The same point or velocity seen by a batter of the other hand.
static func mirror_x(v: Vector3) -> Vector3:
	return Vector3(-v.x, v.y, v.z)


static func _vel(angle_deg: float, speed: float, launch_deg: float) -> Vector3:
	var a := deg_to_rad(angle_deg)
	var l := deg_to_rad(launch_deg)
	var h := cos(l) * speed
	return Vector3(sin(a) * h, sin(l) * speed, cos(a) * h)


## Where the shot goes when the player gives no direction: play with the line.
static func auto_angle(shot: String, ball: Vector3, length: float, rng: RandomNumberGenerator) -> float:
	if shot == "defend":
		return rng.randf_range(-15.0, 15.0)
	if length > 7.0 and ball.y > 1.0:
		return rng.randf_range(60.0, 95.0) if ball.x > -0.3 else rng.randf_range(-100.0, -75.0)
	if ball.x < -0.3:
		return rng.randf_range(-70.0, -20.0)
	if ball.x > 0.2:
		return rng.randf_range(30.0, 75.0)
	# Straight ball: through the V either side of the bowler rather than back at them.
	return (-1.0 if rng.randf() < 0.55 else 1.0) * rng.randf_range(6.0, 28.0)


## Converts the stick to a field angle, or NAN when the stick is centred (see AIM_IN / AIM_OUT).
## behind: which side straight down goes (+1 = towards +X, -1 = towards -X).
static func angle_from_aim(aim: Vector2, behind: float = 1.0) -> float:
	if aim.length() < 0.3:
		return NAN
	var a := rad_to_deg(atan2(aim.x, aim.y))
	var side := signf(a)
	a = absf(a)
	if a > 170.0:
		side = signf(behind)
	for i in range(1, AIM_IN.size()):
		if a <= AIM_IN[i]:
			return side * remap(a, AIM_IN[i - 1], AIM_IN[i], AIM_OUT[i - 1], AIM_OUT[i])
	return side * AIM_OUT[AIM_OUT.size() - 1]


## Seconds either side of ideal in which a player's shot still touches the ball.
static func human_window(difficulty: int, shot: String) -> float:
	return HUMAN_WINDOW[clampi(difficulty, 0, 2)] * (DEFEND_WINDOW if shot == "defend" else 1.0)


## The usual name of a shot. angle: degrees with + = the batter's leg side; ball_y: height at contact.
static func shot_name(shot: String, loft: bool, angle: float, ball_y: float) -> String:
	if shot == "defend":
		return "Block"
	if is_nan(angle):
		angle = 0.0
	var a := absf(angle)
	var short := ball_y > 0.8
	var n := ""
	if a < 14.0:
		n = "Straight drive"
	elif a < 55.0:
		n = "On drive" if angle > 0.0 else "Cover drive"
	elif a < 100.0:
		n = ("Pull" if short else "Flick") if angle > 0.0 else ("Cut" if short else "Square drive")
	elif a < 140.0:
		n = ("Hook" if short else "Sweep") if angle > 0.0 else "Late cut"
	else:
		n = "Leg glance" if angle > 0.0 else "Late cut"
	return "Lofted " + n.to_lower() if loft else n
