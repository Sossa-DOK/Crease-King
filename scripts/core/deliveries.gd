extends RefCounted
## Every delivery a bowler can send down, and what makes one bowler different from another.
##
## A bowler's `profile` (see profile()) says which arm they use, how quick they are, what their action looks
## like and which deliveries they own. build() turns one delivery into the spec BallPhysics.delivery_path()
## flies: swing or drift through the air, movement off the pitch, bounce and pace.
##
## Swing is bowled at the batter: an outswinger always leaves them, whichever hand they bat. Everything that
## comes off the fingers (spin, cutters) turns the bowler's way instead, so an off break comes in to a
## right-hander and leaves a left-hander, and a left-arm bowler's version goes the other way.

const BP = preload("res://scripts/core/ball_physics.gd")

## The ball-speed setting the movement figures below are written for ("Normal"). At other speeds they are
## scaled so the ball still draws the same shape, only faster or slower.
const REF_SPEED := 0.74

## Per delivery:
##  swing: [least, most] sideways m/s^2 in the air, + = in towards the batter's legs
##  drift: the same for spinners, + = towards +X for a right-arm bowler
##  late:  0..1, how much of the flight goes by before it starts to swing
##  dev:   [least, most] sideways m/s off the pitch, + = towards +X for a right-arm bowler
##  kmh / pace_k: added to / multiplied with the bowler's usual speed
##  e, keep: height and pace kept in the bounce
##  length: a good length for it (metres from the stumps); the target starts there
##  loose: extra scatter, for the ones that are hard to control
const TYPES := {
	# --- quicks
	"Stock": {"dev": [-0.45, 0.45], "length": 5.5, "note": "Hits the seam, can nip either way"},
	"Outswinger": {"swing": [-7.5, -5.0], "length": 4.6},
	"Inswinger": {"swing": [5.0, 7.5], "length": 4.4},
	"Reverse Swing": {"swing": [15.0, 21.0], "late": 0.5, "kmh": 3.0, "length": 2.8, "loose": 0.15, "note": "Bends in very late"},
	"Off Cutter": {"dev": [1.3, 2.1], "kmh": -11.0, "length": 5.5},
	"Leg Cutter": {"dev": [-2.1, -1.3], "kmh": -9.0, "length": 5.5},
	"Slower Ball": {"pace_k": 0.74, "e": 0.5, "length": 3.8, "note": "Same action, much slower"},
	"Effort Ball": {"dev": [-0.3, 0.3], "kmh": 9.0, "e": 0.62, "length": 6.6, "loose": 0.2, "note": "Extra pace and bounce, less control"},
	"Bouncer": {"dev": [-0.2, 0.2], "kmh": 4.0, "e": 0.78, "length": 9.2, "loose": 0.05, "note": "Dug in short, up at the head"},
	"Yorker": {"dev": [0.0, 0.0], "kmh": 2.0, "length": 0.9, "note": "Right up at the toes"},
	# --- finger spin
	"Off Break": {"dev": [1.7, 2.5], "drift": [-1.3, -0.6], "length": 4.5},
	"Doosra": {"dev": [-2.1, -1.4], "drift": [-0.6, 0.0], "kmh": -1.0, "length": 4.4, "loose": 0.08},
	"Arm Ball": {"dev": [-0.4, -0.1], "drift": [-2.6, -1.6], "kmh": 8.0, "keep": 0.9, "e": 0.46, "length": 3.8, "note": "Doesn't turn: drifts on and hurries"},
	# --- wrist spin
	"Leg Break": {"dev": [-2.8, -1.9], "drift": [0.6, 1.4], "length": 4.4},
	"Googly": {"dev": [1.6, 2.4], "drift": [0.0, 0.8], "kmh": -2.0, "length": 4.3, "loose": 0.08},
	"Flipper": {"dev": [-0.2, 0.2], "kmh": 13.0, "e": 0.3, "keep": 0.97, "length": 5.4, "loose": 0.1, "note": "Quick and skids through low"},
	"Slider": {"dev": [-0.7, -0.3], "drift": [0.5, 1.0], "kmh": 6.0, "keep": 0.92, "e": 0.44, "length": 4.2, "note": "Looks like the big one, goes straight on"},
	# --- any spinner
	"Top Spinner": {"dev": [-0.2, 0.2], "kmh": 1.0, "e": 0.72, "length": 5.0, "note": "Dips, then climbs off the pitch"},
	"Big Turner": {"turn": 1.4, "kmh": -6.0, "length": 4.8, "loose": 0.18},
	"Flighted": {"turn": 0.8, "pace_k": 0.84, "e": 0.54, "length": 3.2, "note": "Slow and high, tempts the big hit"},
	"Quicker Ball": {"turn": 0.3, "kmh": 16.0, "keep": 0.9, "length": 4.0, "note": "Fired in flat"},
}

## [delivery, rating a bowler needs to own it], in the order they are offered.
const REPERTOIRE := {
	"pace": [["Stock", 0], ["Outswinger", 0], ["Inswinger", 0], ["Off Cutter", 0], ["Leg Cutter", 75],
		["Slower Ball", 0], ["Effort Ball", 0], ["Bouncer", 0], ["Yorker", 0], ["Reverse Swing", 76]],
	"medium": [["Stock", 0], ["Outswinger", 0], ["Inswinger", 0], ["Off Cutter", 0], ["Leg Cutter", 45],
		["Slower Ball", 0], ["Bouncer", 58], ["Yorker", 50]],
	"off_spin": [["Off Break", 0], ["Big Turner", 0], ["Arm Ball", 0], ["Flighted", 0], ["Quicker Ball", 0],
		["Top Spinner", 55], ["Doosra", 70]],
	"leg_spin": [["Leg Break", 0], ["Big Turner", 0], ["Googly", 0], ["Top Spinner", 0], ["Flighted", 0],
		["Slider", 60], ["Flipper", 65]],
	"": [["Stock", 0], ["Outswinger", 0], ["Slower Ball", 0]],
}

## Bowling actions (figure.gd poses them): the usual one, a tall high-arm one and a low slinging one.
enum Action { CLASSIC, HIGH, SLING }


static func is_spin(style: String) -> bool:
	return style == "off_spin" or style == "leg_spin"


## What the bowler's name, rating and style say about them. Always the same for the same player.
static func profile(p: Dictionary) -> Dictionary:
	var style: String = p.get("style", "")
	var skill := float(p.get("bowl", 50))
	var h: int = absi(String(p.get("name", "")).hash())
	var u := float(h % 101) / 100.0              # three independent-ish 0..1 traits
	var v := float((h / 101) % 101) / 100.0
	var w := (h / 10201) % 10
	var action := Action.CLASSIC
	if not is_spin(style):
		action = Action.HIGH if w < 3 else (Action.SLING if w < 6 else Action.CLASSIC)
	var base := 83.0
	match style:
		"pace":
			base = 138.0
		"medium":
			base = 122.0
		"":
			base = 108.0
		"leg_spin":
			base = 80.0
	var spread := 6.0 if not is_spin(style) else 4.0
	var types: Array = []
	for t in REPERTOIRE.get(style, REPERTOIRE[""]):
		if skill >= t[1]:
			types.append(t[0])
	return {
		"style": style, "skill": skill, "left_arm": bool(p.get("left_arm", false)), "action": action,
		"kmh": base + (skill - 70.0) * 0.25 + lerpf(-spread, spread, u),
		# The quicker ones move it a little less, the slower ones a little more.
		"move_k": (0.6 + 0.4 * skill / 100.0) * lerpf(1.12, 0.94, u) * lerpf(0.94, 1.08, v),
		"runup": 4.0 if is_spin(style) else (7.6 if style != "pace" else 8.7 + 1.6 * v),
		"favourite": types[1 + int(v * 0.999 * (types.size() - 1))], "types": types,
	}


## "Fast", "Left-arm spin"... for the match screens.
static func style_label(p: Dictionary) -> String:
	var style: String = p.get("style", "")
	if p.get("left_arm", false):
		return {"pace": "Left-arm fast", "medium": "Left-arm medium", "off_spin": "Left-arm spin",
			"leg_spin": "Left-arm wrist spin"}.get(style, "Left-arm part-time")
	return {"pace": "Fast", "medium": "Medium", "off_spin": "Off spin", "leg_spin": "Leg spin"}.get(style, "Part-time")


## The name to show. A left-armer's stock spinners aren't called off breaks and leg breaks.
static func label(type_name: String, left_arm: bool) -> String:
	if left_arm:
		return {"Off Break": "Orthodox", "Leg Break": "Wrist Break"}.get(type_name, type_name)
	return type_name


static func start_length(type_name: String) -> float:
	return TYPES[type_name]["length"]


## One line on what it does to this batter.
static func note(prof: Dictionary, type_name: String, left_bat: bool) -> String:
	var d: Dictionary = TYPES[type_name]
	if d.has("note"):
		return d["note"]
	if d.has("swing"):
		return "Swings in to the batter" if d["swing"][0] > 0.0 else "Swings away from the batter"
	var dev := _mid(_dev_range(prof, d)) * (-1.0 if prof["left_arm"] else 1.0) * (-1.0 if left_bat else 1.0)
	var verb := "Turns" if is_spin(prof["style"]) else "Cuts"
	var how := " a long way" if type_name == "Big Turner" else ""
	return "%s%s %s the batter" % [verb, how, "in to" if dev > 0.0 else "away from"]


## Which side of the stumps the bowler's body is on: -1 = -X, +1 = +X. "Over the wicket" puts the bowling arm
## next to the stumps.
static func body_side(prof: Dictionary, round_wkt: bool) -> float:
	return (1.0 if prof["left_arm"] else -1.0) * (-1.0 if round_wkt else 1.0)


## Where the bowler's feet are on release.
static func crease_spot(prof: Dictionary, round_wkt: bool) -> Vector3:
	return Vector3((0.7 if round_wkt else 0.55) * body_side(prof, round_wkt), 0, BP.CREASE_Z + 0.3)


## Where the ball leaves the hand: a wide, low arm for a slinger, a tall one for a high action.
static func release_point(prof: Dictionary, round_wkt: bool) -> Vector3:
	var arm := -1.0 if prof["left_arm"] else 1.0   # x direction of the bowling arm
	var out := 0.3
	var y := 2.0 if is_spin(prof["style"]) else 2.15
	match prof["action"]:
		Action.HIGH:
			out = 0.22
			y = 2.28
		Action.SLING:
			out = 0.5
			y = 1.92
	return Vector3(crease_spot(prof, round_wkt).x + out * arm, y, BP.CREASE_Z + 0.4)


static func _mid(r: Array) -> float:
	return (float(r[0]) + float(r[1])) * 0.5


## Off-the-pitch range for a right-armer. "turn" deliveries are a share of the bowler's usual spin.
static func _dev_range(prof: Dictionary, d: Dictionary) -> Array:
	if d.has("turn"):
		var stock: Array = TYPES["Off Break" if prof["style"] == "off_spin" else "Leg Break"]["dev"]
		return [stock[0] * d["turn"], stock[1] * d["turn"]]
	return d.get("dev", [0.0, 0.0])


## The physical spec for a delivery (see BallPhysics.delivery_path).
## line: x at the stumps the bowler aims for, before the ball moves. length: metres from the batter's stumps to
## the bounce. accuracy 0..1 (1 = perfect release): a good one lands where it was aimed and moves more.
## rng null: the textbook version with no scatter, for previews and for planning a line.
static func build(prof: Dictionary, type_name: String, line: float, length: float, accuracy: float,
		speed_scale: float, rng: RandomNumberGenerator, left_bat: bool = false, round_wkt: bool = false) -> Dictionary:
	var d: Dictionary = TYPES[type_name]
	var spin := is_spin(prof["style"])
	var hand := -1.0 if left_bat else 1.0               # x direction of the batter's leg side
	var arm := -1.0 if prof["left_arm"] else 1.0
	var acc := clampf(accuracy, 0.0, 1.0)
	var pick := func(r: Array) -> float: return _mid(r) if rng == null else rng.randf_range(r[0], r[1])
	var k: float = speed_scale / REF_SPEED
	var move: float = prof["move_k"] * lerpf(0.75, 1.08, acc)
	var swing: float = (pick.call(d.get("swing", [0.0, 0.0])) * hand + pick.call(d.get("drift", [0.0, 0.0])) * arm) * move * k * k
	var dev: float = pick.call(_dev_range(prof, d)) * arm * move * k
	var kmh: float = prof["kmh"] * float(d.get("pace_k", 1.0)) + float(d.get("kmh", 0.0))
	if rng != null:
		kmh += rng.randf_range(-2.5, 2.5)
		var miss := 1.0 - acc
		var loose := float(d.get("loose", 0.0))
		line += rng.randfn(0.0, 0.05 + miss * 0.55 + loose * 0.4)
		# Yorkers are the hardest ball to land: a little extra length scatter even from a perfect release.
		var yorker_k := 0.18 + miss * 0.6 if length >= 0.0 and length < 1.6 else 0.0
		length += rng.randfn(0.0, 0.25 + miss * 2.2 + yorker_k + loose)
		length = clampf(length, -1.5, 14.0)
		# The odd wayward ball (more often from an inaccurate bowler): source of wides.
		if rng.randf() < 0.1 * (1.3 - acc):
			line += rng.randf_range(0.6, 1.15) * (-1.0 if rng.randf() < 0.55 else 1.0) * hand
	var release := release_point(prof, round_wkt)
	var full_toss := length < 0.0
	# A full toss dips past the batter without bouncing.
	var tz := -BP.STUMPS_Z - 1.0 if full_toss else -BP.STUMPS_Z + length
	return {
		"release": release, "target": Vector3(pitch_x(release, line, tz), BP.R, tz), "speed": kmh / 3.6 * speed_scale,
		"swing": swing, "swing_from": float(d.get("late", 0.0)), "deviation": dev,
		"bounce_e": float(d.get("e", 0.5 if spin else 0.56)), "keep": float(d.get("keep", 0.82 if spin else 0.9)),
		"kmh": kmh, "type": type_name, "length": length, "full_toss": full_toss,
	}


## x where a ball aimed at `line` (x at the stumps) pitches, tz down the pitch.
static func pitch_x(release: Vector3, line: float, tz: float) -> float:
	return lerpf(release.x, line, (release.z - tz) / (release.z + BP.STUMPS_Z))


## How far this delivery has moved sideways off its aimed line by the time it reaches the stumps (m, + = +X).
static func movement(prof: Dictionary, type_name: String, length: float, left_bat: bool, round_wkt: bool) -> float:
	var s := build(prof, type_name, 0.0, maxf(length, 0.3), 0.9, REF_SPEED, null, left_bat, round_wkt)
	return (BP.delivery_path(s).get("at_stumps", Vector3.ZERO) as Vector3).x
