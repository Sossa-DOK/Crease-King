extends RefCounted
## Deterministic ball physics shared by the live ball, the AI and the fielders'
## predictions. Coordinates: metres. Pitch runs along Z. Striker's stumps at
## z = -STUMPS_Z, bowler's end stumps at z = +STUMPS_Z. +X is the leg side of a
## right-handed batter (screen right from the bowler's-end camera).

const G := 9.81
const R := 0.036                # ball radius
const STUMPS_Z := 10.06
const CREASE_Z := 8.84          # popping crease distance from centre
const CONTACT_Z := -7.35        # where a well-timed shot meets the ball (front-foot stride)
const BOUNDARY := 62.0
const STUMP_HALF_W := 0.115 + R
const STUMP_H := 0.711 + R
const DT := 1.0 / 240.0

# Outfield behaviour
const GROUND_E := 0.38          # vertical restitution on grass
const GROUND_KEEP := 0.45       # horizontal speed kept on a steep bounce (12+ m/s down: a lofted ball digs in)
const GROUND_KEEP_SKIM := 0.86  # ... and on a skimming one (vertical impact speed under 2 m/s)
const ROLL_DECEL := 5.2         # m/s^2 rolling friction
const AIR_DRAG := 0.012         # fraction of speed lost per second in the air


## One step of free flight / bouncing / rolling on the outfield.
## state: {"pos": Vector3, "vel": Vector3, "bounced": bool}
static func step(state: Dictionary, dt: float) -> void:
	var pos: Vector3 = state["pos"]
	var vel: Vector3 = state["vel"]
	if pos.y > R + 0.001 or vel.y > 0.0:
		vel.y -= G * dt
		vel *= (1.0 - AIR_DRAG * dt)
		pos += vel * dt
		if pos.y <= R:
			pos.y = R
			if vel.y < -1.2:
				# A skimming ball skids on and keeps its pace; a steep landing digs in and loses more.
				var keep := lerpf(GROUND_KEEP_SKIM, GROUND_KEEP, clampf((-vel.y - 2.0) / 10.0, 0.0, 1.0))
				vel.y = -vel.y * GROUND_E
				vel.x *= keep
				vel.z *= keep
				state["bounced"] = true
				state["bounce_event"] = true
			else:
				vel.y = 0.0
				state["bounced"] = true
	else:
		# Rolling
		pos.y = R
		vel.y = 0.0
		var h := Vector2(vel.x, vel.z)
		var sp := h.length()
		sp = maxf(0.0, sp - ROLL_DECEL * dt)
		if sp < 0.05:
			h = Vector2.ZERO
		else:
			h = h.normalized() * sp
		vel.x = h.x
		vel.z = h.y
		pos += vel * dt
	state["pos"] = pos
	state["vel"] = vel


static func is_stopped(state: Dictionary) -> bool:
	var v: Vector3 = state["vel"]
	var p: Vector3 = state["pos"]
	return p.y <= R + 0.002 and v.length() < 0.06


static func beyond_boundary(pos: Vector3) -> bool:
	return Vector2(pos.x, pos.z).length() >= BOUNDARY


## Predict the free path of a ball from a state. Returns an array of
## {"t", "pos", "bounced"} samples every `sample_dt` seconds.
static func predict(state: Dictionary, max_time: float = 8.0, sample_dt: float = 1.0 / 30.0) -> Array:
	var s := {"pos": state["pos"], "vel": state["vel"], "bounced": state.get("bounced", false)}
	var out: Array = []
	var t := 0.0
	var next_sample := 0.0
	var step_dt := 1.0 / 120.0
	while t <= max_time:
		if t >= next_sample - 0.00001:
			out.append({"t": t, "pos": s["pos"], "bounced": s["bounced"]})
			next_sample += sample_dt
		if beyond_boundary(s["pos"]):
			out.append({"t": t, "pos": s["pos"], "bounced": s["bounced"], "boundary": true})
			break
		if is_stopped(s):
			out.append({"t": t, "pos": s["pos"], "bounced": s["bounced"], "stopped": true})
			break
		step(s, step_dt)
		t += step_dt
	return out


## Builds the full path of a delivery from release until it passes the
## keeper. spec keys: release (Vector3), target (Vector3 bounce spot),
## speed (m/s along the pitch), swing (lateral accel m/s^2, + = towards +X),
## swing_from (0..1, share of the flight before the swing starts: late swing),
## deviation (lateral m/s added at bounce), bounce_e, keep (horizontal kept),
## end_z (where to stop, behind the stumps).
## Returns {"times": PackedFloat32Array, "points": PackedVector3Array,
##          "t_bounce", "t_contact", "t_stumps", "at_contact", "at_stumps"}
static func delivery_path(spec: Dictionary) -> Dictionary:
	var rel: Vector3 = spec["release"]
	var tgt: Vector3 = spec["target"]
	var speed: float = spec["speed"]
	var swing: float = spec.get("swing", 0.0)
	var dev: float = spec.get("deviation", 0.0)
	var e: float = spec.get("bounce_e", 0.55)
	var keep: float = spec.get("keep", 0.88)
	var end_z: float = spec.get("end_z", -26.0)
	var t1 := maxf(0.05, (rel.z - tgt.z) / speed)
	var vy := (0.5 * G * t1 * t1 - (rel.y - R)) / t1
	var t_swing := t1 * clampf(float(spec.get("swing_from", 0.0)), 0.0, 0.95)
	var vx := (tgt.x - rel.x - 0.5 * swing * (t1 - t_swing) * (t1 - t_swing)) / t1
	var pos := rel
	var vel := Vector3(vx, vy, -speed)
	var times := PackedFloat32Array()
	var points := PackedVector3Array()
	var t := 0.0
	var bounced := false
	var res := {"t_bounce": t1, "t_contact": -1.0, "t_stumps": -1.0}
	var bounces := 0
	while t < 4.0:
		times.append(t)
		points.append(pos)
		var prev := pos
		var ax := swing * 0.15 if bounced else (swing if t >= t_swing else 0.0)
		vel.x += ax * DT
		vel.y -= G * DT
		pos += vel * DT
		if pos.y <= R and vel.y < 0.0:
			pos.y = R
			if bounces == 0:
				vel.y = -vel.y * e
				vel.x += dev
				vel.z *= keep
				bounced = true
			elif vel.y < -1.0:
				vel.y = -vel.y * 0.4
				vel.z *= 0.8
			else:
				vel.y = 0.0
			bounces += 1
		t += DT
		if res["t_contact"] < 0.0 and pos.z <= CONTACT_Z:
			var f := (CONTACT_Z - prev.z) / (pos.z - prev.z)
			res["t_contact"] = t - DT + f * DT
			res["at_contact"] = prev.lerp(pos, f)
		if res["t_stumps"] < 0.0 and pos.z <= -STUMPS_Z:
			var f2 := (-STUMPS_Z - prev.z) / (pos.z - prev.z)
			res["t_stumps"] = t - DT + f2 * DT
			res["at_stumps"] = prev.lerp(pos, f2)
		if pos.z <= end_z:
			break
	times.append(t)
	points.append(pos)
	res["times"] = times
	res["points"] = points
	res["bounce_point"] = Vector3(tgt.x, R, tgt.z)
	return res


## Position along a delivery path at time t (linear interpolation).
static func path_at(path: Dictionary, t: float) -> Vector3:
	var times: PackedFloat32Array = path["times"]
	var points: PackedVector3Array = path["points"]
	if t <= 0.0:
		return points[0]
	var i := int(t / DT)
	if i >= times.size() - 1:
		return points[points.size() - 1]
	var f := (t - times[i]) / DT
	return points[i].lerp(points[i + 1], clampf(f, 0.0, 1.0))


## Velocity along a delivery path at time t.
static func path_vel(path: Dictionary, t: float) -> Vector3:
	var a := path_at(path, t)
	var b := path_at(path, t + DT)
	return (b - a) / DT
