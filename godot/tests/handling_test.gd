## Handling regression test: how the soldier, utility vehicle, tank and attack helicopter move
## on flat ground, driven through the real input actions, as numbers with pass bands. An engine
## or physics change that alters the handling fails here instead of just "feeling different".
## The jet is covered by jet_flight_test.gd.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/handling_test.gd
## Prints one "  INFO  HANDLING <metric> = <value> <unit>" line per metric, checks it against its
## band and exits non-zero if any check fails. Helpers live in test_base.gd.

extends "res://tests/test_base.gd"

# --- Pass bands ---
# Measured on Godot 4.7.2 with Jolt ("Jolt Physics", standard macOS arm64 build, 60 ticks/s).
# Each band is Vector2(baseline, tolerance): the baseline is the median of 3 runs, the tolerance
# is max(3 × the run-to-run spread, 7 % of the value), or an absolute tolerance for values near
# 0. The 3 runs were identical (fixed steps, input applied on tick boundaries), so the
# tolerances are 7 %; that also leaves room for floating-point differences on CI's Linux x86_64.
# History: first pinned on Godot 4.4.1 and unchanged on 4.7.2, both on Godot Physics (the old
# "JoltPhysics3D" setting was never a valid name). Switching to Jolt left the soldier and the
# helicopter identical and moved the utility vehicle by at most 2.1 % (pitch); its bands
# then moved on purpose with its direction fix, and the tank's are new (it never moved before).
# The utility vehicle's moved on purpose again with its suspension fix (see below), and again
# with its real-proportion model (2026-12-09: wheels moved to the real 3.3 m wheelbase and 1.82 m
# track): the narrower track leans 3.5° in the full-lock turn instead of 2.6° (still under the
# 5° limit), the longer wheelbase pitches 0.70° instead of 0.91° and yaws 78 instead of 80°/s.
# If an engine or physics upgrade moves a value out of its band, don't just widen the band:
# re-measure on the new engine, decide on purpose whether the new handling is acceptable (or
# retune the vehicle's exports to get the old feel back), then update the baseline and tolerance
# here and the measured numbers in docs/gameplay_systems.md.
const SOLDIER_WALK_SPEED := Vector2(5.00, 0.35)  ## m/s
const SOLDIER_SPRINT_SPEED := Vector2(8.50, 0.60)  ## m/s
const SOLDIER_JUMP_APEX := Vector2(1.07, 0.08)  ## m above standing height
# Utility vehicle: measured on Jolt after the suspension fix. Before it the springs hit their
# 6,000 N force limit at rest, so the body had no roll or pitch stiffness, leaned 13.5° INTO the
# turn (tyre forces 0.28 m above the lowered centre of mass), stayed tilted afterwards, and the
# tyres (friction slip 10.5) held 1.6 g: 3.43 s, 32.39 m/s, 11.91 m, 89.26°/s, 13.52°, 6.90°.
const HUMVEE_TIME_TO_15 := Vector2(3.32, 0.23)  ## s, 0 → 15 m/s at full throttle
const HUMVEE_SPEED_10S := Vector2(33.64, 2.35)  ## m/s after 10 s at full throttle
const HUMVEE_STOP_DIST_15 := Vector2(12.40, 0.87)  ## m, handbrake from 15 m/s to a stop
const HUMVEE_YAW_RATE_10 := Vector2(78.44, 5.49)  ## deg/s, full steer at ~10 m/s
const HUMVEE_MAX_ROLL := Vector2(3.49, 0.24)  ## deg, largest roll in all of the above
const HUMVEE_MAX_PITCH := Vector2(0.70, 0.05)  ## deg, largest pitch in all of the above
const HUMVEE_TURN_ROLL := Vector2(3.49, 0.24)  ## deg, largest roll in the full-lock turn at ~10 m/s
const HUMVEE_TURN_ROLL_LIMIT := 5.0  ## deg: "a few degrees" for a light 4×4, whatever the band says
const HUMVEE_ROLL_SETTLE := Vector2(0.97, 0.07)  ## s, steering released until the roll stays within ROLL_SETTLED_DEG
const ROLL_SETTLED_DEG := 0.5
# Crossing a ground crease at 15 m/s (flat into an 8° slope, at 45° to the path, so one side's
# wheels hit it first). With compression damping close to rebound (4.0 / 4.5) every crease of a
# faceted heightfield kicked the body into roll: a hard edge felt in hilly corners.
const HUMVEE_CREASE_ROLL_ACCEL_LIMIT := 300.0  ## deg/s²; measured 218 with 1.5 / 5.5, 419 with 4.0 / 4.5
# Tank: measured on Jolt after the tank fix (frictionless hull, track forces in the controller).
# Before it, ground friction held the tank at 0 m/s and 0°/s on both engines.
const TANK_SPEED_8S := Vector2(16.41, 1.15)  ## m/s after 8 s at full throttle
const TANK_YAW_RATE_AT_SPEED := Vector2(15.20, 1.06)  ## deg/s, full steer with full throttle after those 8 s
const TANK_STOP_DIST := Vector2(21.77, 1.52)  ## m, off the throttle from the turn to a stop
const TANK_PIVOT_YAW_RATE := Vector2(29.99, 2.10)  ## deg/s, full steer at a standstill
const TANK_MAX_ROLL := Vector2(0.0, 1.0)  ## deg, largest roll in all of the above
const TANK_MAX_PITCH := Vector2(0.0, 1.0)  ## deg, largest pitch in all of the above
const HELI_CLIMB_RATE_4S := Vector2(20.70, 1.45)  ## m/s after 4 s of full collective from the ground
const HELI_DRIFT_3S := Vector2(-9.97, 0.70)  ## m, height change in 3 s hands-off from the top of the climb
const HELI_YAW_RATE := Vector2(61.31, 4.30)  ## deg/s, full yaw (with full collective)
const HELI_FORWARD_SPEED_4S := Vector2(6.05, 0.43)  ## m/s after 4 s nose 10° down, full collective

## Test lanes: open desert far from the bases, flags, bunkers and the runway (x = 300).
const SOLDIER_LANE := Vector3(-1200, 0, -1200)
const HELI_LANE := Vector3(-1200, 0, -600)
const HUMVEE_LANE := Vector3(-1200, 0, 600)
const TANK_LANE := Vector3(-1200, 0, 1200)
const SLOPE_LANE := Vector3(-1500, 8, 1200)  ## Centre of a temporary ramp for the tank
const SLOPE_DEG := 20.0
const SETTLE_TICKS := 45
const TICK_RATE := 60.0

var player: PlayerController
var _max_roll: float = 0.0
var _max_pitch: float = 0.0


func _run() -> void:
	if not _load_map(TEST_DESERT):
		_finish()
		return
	player = _find("Player") as PlayerController
	var humvee := _find("Humvee") as HumveeController
	var tank := _find("Tank") as TankController
	var heli := _find("Helicopter") as HelicopterController
	if not (player and humvee and tank and heli):
		_fail("test_desert.tscn is missing the Player, Humvee, Tank or Helicopter")
		_finish()
		return
	await _ticks(10)

	await _test_soldier()
	await _test_humvee(humvee)
	await _test_humvee_crease(humvee)
	await _test_tank(tank)
	await _test_helicopter(heli)
	_finish()


# --- Soldier ---

func _test_soldier() -> void:
	print("\n-- Soldier: walk, sprint, jump")
	_release_all()
	_teleport(player, SOLDIER_LANE + Vector3(0, 1.0, 0))
	player.rotation = Vector3.ZERO
	await _ticks(SETTLE_TICKS)
	_check(player.is_on_floor(), "the soldier stands on flat ground before measuring")

	Input.action_press("move_forward")
	await _ticks(30)
	var walk: float = await _ground_speed(player, 60)
	Input.action_press("sprint")
	await _ticks(15)
	var sprint: float = await _ground_speed(player, 60)
	_release_all()
	await _ticks(15)

	var standing_y: float = player.global_position.y
	var apex: float = standing_y
	Input.action_press("jump")
	await _ticks(1)
	Input.action_release("jump")
	for i in range(90):
		apex = maxf(apex, player.global_position.y)
		await _ticks(1)
	_check(player.is_on_floor(), "the soldier lands again within 1.5 s")

	_metric("soldier_walk_speed", walk, "m/s", SOLDIER_WALK_SPEED)
	_metric("soldier_sprint_speed", sprint, "m/s", SOLDIER_SPRINT_SPEED)
	_metric("soldier_jump_apex", apex - standing_y, "m", SOLDIER_JUMP_APEX)


# --- Utility vehicle ---

func _test_humvee(car: HumveeController) -> void:
	print("\n-- Utility vehicle: full throttle, handbrake, full steer, roll")
	_release_all()
	await _place(car, HUMVEE_LANE + Vector3(0, 1.0, 0), "utility vehicle")
	player._enter_vehicle(car)
	_max_roll = 0.0
	_max_pitch = 0.0

	# Full throttle for 10 s from a standstill
	var start: Vector3 = car.global_position
	Input.action_press("move_forward")
	var time_to_15: float = -1.0
	var prev_v: float = 0.0
	for i in range(600):
		await _ticks(1)
		_track_tilt(car)
		var v: float = _hspeed(car)
		if time_to_15 < 0.0 and v >= 15.0:
			time_to_15 = (i + (15.0 - prev_v) / (v - prev_v)) / TICK_RATE
		prev_v = v
	var speed_10s: float = _hspeed(car)
	# Placed facing -Z: W must drive it nose first (until the Jolt PR it drove tail first)
	var travel: Vector3 = car.global_position - start
	_check(travel.z < -100.0 and absf(travel.x) < 5.0,
			"W drives the utility vehicle nose first, toward -Z (moved %.0f m along Z)" % travel.z)
	Input.action_release("move_forward")

	# Handbrake to a stop; the distance counts from where the speed fell through 15 m/s
	Input.action_press("jump")
	var brake_from: Vector3 = Vector3.INF
	var prev_pos: Vector3 = car.global_position
	prev_v = _hspeed(car)
	var stopped: bool = false
	for i in range(600):
		await _ticks(1)
		_track_tilt(car)
		var v: float = _hspeed(car)
		if brake_from == Vector3.INF and v <= 15.0 and prev_v > 15.0:
			brake_from = prev_pos.lerp(car.global_position, (prev_v - 15.0) / (prev_v - v))
		prev_v = v
		prev_pos = car.global_position
		if v < 0.1:
			stopped = true
			break
	var stop_dist: float = _flat(car.global_position - brake_from) if brake_from != Vector3.INF else -1.0
	_check(stopped, "the handbrake stops the utility vehicle within 10 s")
	Input.action_release("jump")

	# Up to 10 m/s, then full left steer, holding ~10 m/s with the throttle
	Input.action_press("move_forward")
	for i in range(300):
		if _hspeed(car) >= 10.0:
			break
		await _ticks(1)
		_track_tilt(car)
	Input.action_press("move_left")
	var turned: float = 0.0
	var turn_speed: float = 0.0
	var heading: float = _heading_deg(car)
	var turn_roll: float = 0.0  # largest roll in the turn, either way
	var turn_roll_sum: float = 0.0
	var wheels_down: bool = true
	for i in range(150):
		_hold_speed(10.0)
		await _ticks(1)
		_track_tilt(car)
		var h: float = _heading_deg(car)
		var roll_out: float = -_signed_roll_deg(car)  # positive leans out of this left turn
		turn_roll = maxf(turn_roll, absf(roll_out))
		wheels_down = wheels_down and _wheels_in_contact(car)
		if i >= 60:  # steering is fully in and the turn has settled
			turned += wrapf(h - heading, -180.0, 180.0)
			turn_speed += _hspeed(car)
			turn_roll_sum += roll_out
		heading = h
	_check(turned > 0.0, "A turns the utility vehicle's nose left")
	print("  INFO  average speed in the turn: %.2f m/s" % (turn_speed / 90.0))
	# The body leans out of the turn (before the fix it leaned into it, like a boat), and all
	# four wheels stay on the ground
	_check(turn_roll_sum / 90.0 > 0.5, "the utility vehicle leans out of the turn (%.2f° on average)" % (turn_roll_sum / 90.0))
	_check(wheels_down, "all four wheels stay on the ground through the full-lock turn")

	# Steering released at ~10 m/s: the roll comes back to level without see-sawing
	Input.action_release("move_left")
	var settle_ticks: int = 0
	var overshoots: int = 0  # swings past level, by more than ROLL_SETTLED_DEG
	var side: float = signf(-_signed_roll_deg(car))
	for i in range(120):
		_hold_speed(10.0)
		await _ticks(1)
		var roll: float = -_signed_roll_deg(car)
		if absf(roll) > ROLL_SETTLED_DEG:
			settle_ticks = i + 1
			if signf(roll) != side:
				overshoots += 1
				side = signf(roll)
	_check(overshoots <= 1, "the roll levels out after the turn with at most one overshoot (%d)" % overshoots)
	_release_all()
	player._exit_vehicle()

	_metric("humvee_time_0_to_15", time_to_15, "s", HUMVEE_TIME_TO_15)
	_metric("humvee_speed_after_10s", speed_10s, "m/s", HUMVEE_SPEED_10S)
	_metric("humvee_stop_dist_from_15", stop_dist, "m", HUMVEE_STOP_DIST_15)
	_metric("humvee_yaw_rate_full_steer_10", absf(turned) / (90.0 / TICK_RATE), "deg/s", HUMVEE_YAW_RATE_10)
	_metric("humvee_max_roll", _max_roll, "deg", HUMVEE_MAX_ROLL)
	_metric("humvee_turn_roll", turn_roll, "deg", HUMVEE_TURN_ROLL)
	_check(turn_roll <= HUMVEE_TURN_ROLL_LIMIT, "humvee_turn_roll %.2f° is at most %.1f°" % [turn_roll, HUMVEE_TURN_ROLL_LIMIT])
	_metric("humvee_roll_settle_time", settle_ticks / TICK_RATE, "s", HUMVEE_ROLL_SETTLE)
	_metric("humvee_max_pitch", _max_pitch, "deg", HUMVEE_MAX_PITCH)


## Drives straight across a diagonal crease (flat ground into an 8° slope) and measures the
## sharpest change in roll rate: the jolt a faceted hill gives through the suspension.
func _test_humvee_crease(car: HumveeController) -> void:
	print("\n-- Utility vehicle: a diagonal ground crease at 15 m/s")
	_release_all()
	var crease := HUMVEE_LANE + Vector3(80.0, 0.0, -40.0)
	var ramp := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60.0, 1.0, 60.0)
	shape.shape = box
	ramp.add_child(shape)
	map.add_child(ramp)
	var tilt := deg_to_rad(8.0)
	# Top face passes through ground level along the box's centre line; that line is the crease.
	ramp.global_transform = Transform3D(Basis(Vector3.UP, deg_to_rad(45.0)) * Basis(Vector3.RIGHT, tilt),
			crease + Vector3(0.0, -0.5 * cos(tilt), 0.0))
	await _place(car, crease + Vector3(0.0, 1.0, 70.0), "utility vehicle")
	player._enter_vehicle(car)
	var prev_rate: float = 0.0
	var worst: float = 0.0
	var crossed: bool = false
	for i in range(600):
		_hold_speed(15.0)
		await _ticks(1)
		var fwd: Vector3 = -car.global_transform.basis.z
		var rate: float = rad_to_deg(car.angular_velocity.dot(fwd))
		var along: float = crease.z - car.global_position.z  # metres past the crease's centre
		if along > -12.0:
			worst = maxf(worst, absf(rate - prev_rate) * TICK_RATE)
		prev_rate = rate
		if along > 14.0:
			crossed = true
			break
	_release_all()
	Input.action_press("move_backward")
	await _ticks(60)
	_release_all()
	player._exit_vehicle()
	ramp.queue_free()
	_check(crossed, "the utility vehicle crosses the crease")
	print("  INFO  HANDLING humvee_crease_roll_accel = %.0f deg/s²" % worst)
	_check(worst <= HUMVEE_CREASE_ROLL_ACCEL_LIMIT,
			"crossing the crease jolts the roll by at most %.0f°/s² (%.0f)" % [HUMVEE_CREASE_ROLL_ACCEL_LIMIT, worst])


# --- Tank ---

func _test_tank(tank: TankController) -> void:
	print("\n-- Tank: full throttle, turn at speed, brakes, pivot turn, slope hold")
	_release_all()
	await _place(tank, TANK_LANE + Vector3(0, 1.0, 0), "tank")
	player._enter_vehicle(tank)
	_max_roll = 0.0
	_max_pitch = 0.0

	# Full throttle for 8 s from a standstill
	var start: Vector3 = tank.global_position
	Input.action_press("move_forward")
	for i in range(480):
		await _ticks(1)
		_track_tilt(tank)
	var speed_8s: float = _hspeed(tank)
	var travel: Vector3 = tank.global_position - start
	print("  INFO  distance in 8 s at full throttle: %.2f m" % _flat(travel))
	_check(travel.z < -50.0 and absf(travel.x) < 2.0, "W drives the tank nose first, toward -Z (moved %.0f m along Z)" % travel.z)

	# Full left steer with the throttle held, for 2 s; the rate over the second
	Input.action_press("move_left")
	var turned: float = 0.0
	var heading: float = _heading_deg(tank)
	for i in range(120):
		await _ticks(1)
		_track_tilt(tank)
		var h: float = _heading_deg(tank)
		if i >= 60:
			turned += wrapf(h - heading, -180.0, 180.0)
		heading = h
	var turn_rate: float = turned / (60.0 / TICK_RATE)
	print("  INFO  speed in the turn: %.2f m/s" % _hspeed(tank))
	_release_all()

	# Off the throttle the tank brakes itself
	var brake_from: Vector3 = tank.global_position
	var stopped: bool = false
	for i in range(300):
		if _hspeed(tank) < 0.1:
			stopped = true
			break
		await _ticks(1)
		_track_tilt(tank)
	var stop_dist: float = _flat(tank.global_position - brake_from)
	_check(stopped, "the tank stops within 5 s off the throttle")

	# Pivot turn at a standstill
	Input.action_press("move_left")
	turned = 0.0
	heading = _heading_deg(tank)
	for i in range(150):
		await _ticks(1)
		_track_tilt(tank)
		var h: float = _heading_deg(tank)
		if i >= 60:
			turned += wrapf(h - heading, -180.0, 180.0)
		heading = h
	_check(turned > 0.0, "A pivots the tank's nose left")
	_release_all()
	player._exit_vehicle()

	_metric("tank_speed_after_8s", speed_8s, "m/s", TANK_SPEED_8S)
	_metric("tank_yaw_rate_full_steer_at_speed", turn_rate, "deg/s", TANK_YAW_RATE_AT_SPEED)
	_metric("tank_stop_dist", stop_dist, "m", TANK_STOP_DIST)
	_metric("tank_pivot_yaw_rate", absf(turned) / (90.0 / TICK_RATE), "deg/s", TANK_PIVOT_YAW_RATE)
	_metric("tank_max_roll", _max_roll, "deg", TANK_MAX_ROLL)
	_metric("tank_max_pitch", _max_pitch, "deg", TANK_MAX_PITCH)

	# The hull is frictionless, so the brakes and track grip alone must hold it on a slope:
	# an empty tank on a 20° ramp, nose 45° off the fall line (both along and across the hull)
	var ramp := _make_ramp(SLOPE_LANE, SLOPE_DEG)
	var ramp_basis: Basis = ramp.global_transform.basis
	tank.global_transform = Transform3D(ramp_basis * Basis(Vector3.UP, deg_to_rad(45.0)),
			ramp.global_position + ramp_basis.y * 1.6)
	tank.linear_velocity = Vector3.ZERO
	tank.angular_velocity = Vector3.ZERO
	await _ticks(SETTLE_TICKS)
	var rest: Vector3 = tank.global_position
	await _ticks(180)
	var slid: float = tank.global_position.distance_to(rest)
	_check(tank.on_ground and slid < 0.05,
			"an empty tank holds on a %.0f° slope (moved %.3f m in 3 s)" % [SLOPE_DEG, slid])
	ramp.queue_free()


# --- Attack helicopter ---

func _test_helicopter(heli: HelicopterController) -> void:
	print("\n-- Attack helicopter: climb, hands-off drift, yaw, forward flight")
	_release_all()
	await _place(heli, HELI_LANE + Vector3(0, 1.5, 0), "helicopter")
	player._enter_vehicle(heli)
	await _ticks(15)
	_check(heli.altitude_agl < 1.5, "the helicopter stays on the ground at idle")
	# The rotor comes up to speed first (5 s, timed in helicopter_crew_test): the climb is measured
	# from a rotor at flying speed and the engine at idle, as before the spin-up existed
	for i in range(int(heli.rotor_spin_up_time * 60.0) + 60):
		if heli.is_spun_up():
			break
		await _ticks(1)
	_check(heli.is_spun_up() and heli.altitude_agl < 1.5, "the rotor spins up on the ground")

	# Full collective for 4 s from the ground
	Input.action_press("heli_collective_up")
	await _ticks(240)
	var climb_rate: float = heli.linear_velocity.y
	Input.action_release("heli_collective_up")

	# Coast to the top of the climb, then 3 s hands-off
	for i in range(600):
		if heli.linear_velocity.y <= 0.0:
			break
		await _ticks(1)
	var top_y: float = heli.global_position.y
	print("  INFO  top of the climb: %.1f m AGL" % heli.altitude_agl)
	await _ticks(180)
	var drift: float = heli.global_position.y - top_y
	_check(heli.altitude_agl > 5.0, "the helicopter is still airborne after the hands-off drift")

	# Full yaw left, with full collective to stay clear of the ground
	Input.action_press("heli_collective_up")
	Input.action_press("heli_yaw_left")
	var turned: float = 0.0
	var heading: float = _heading_deg(heli)
	for i in range(150):
		await _ticks(1)
		var h: float = _heading_deg(heli)
		if i >= 90:
			turned += wrapf(h - heading, -180.0, 180.0)
		heading = h
	_check(turned > 0.0, "A (yaw left) turns the helicopter's nose left")
	Input.action_release("heli_yaw_left")

	_metric("heli_climb_rate_after_4s", climb_rate, "m/s", HELI_CLIMB_RATE_4S)
	_metric("heli_drift_3s_hands_off", drift, "m", HELI_DRIFT_3S)
	_metric("heli_yaw_rate_full", absf(turned) / (60.0 / TICK_RATE), "deg/s", HELI_YAW_RATE)

	# Forward flight. The cyclic comes from mouse motion, so a test pilot moves the "mouse" every
	# tick to hold the nose 10° down (a PD loop on pitch), with full collective.
	if not _mouse_reaches(heli):
		print("  INFO  HANDLING heli_forward_speed_after_4s skipped: mouse motion does not reach the helicopter")
		_release_all()
		return
	var target_pitch: float = deg_to_rad(-10.0)
	for i in range(240):
		var b: Basis = heli.global_transform.basis
		var pitch: float = asin(clampf(-b.z.y, -1.0, 1.0))
		var pitch_rate: float = heli.angular_velocity.dot(b.x)
		var want: float = clampf(3.0 * (target_pitch - pitch) - 1.0 * pitch_rate, -1.0, 1.0)
		_mouse_y((want - heli.cyclic_pitch) / heli.cyclic_sensitivity)
		await _ticks(1)
	var fwd: Vector3 = -heli.global_transform.basis.z
	fwd.y = 0.0
	var forward_speed: float = heli.linear_velocity.dot(fwd.normalized())
	print("  INFO  forward flight ends at pitch %.1f°, %.1f m AGL" % [
		rad_to_deg(asin(clampf(-heli.global_transform.basis.z.y, -1.0, 1.0))), heli.altitude_agl])
	_release_all()
	_metric("heli_forward_speed_after_4s", forward_speed, "m/s", HELI_FORWARD_SPEED_4S)


## True if a 1 px mouse movement changes the helicopter's cyclic by exactly its sensitivity.
func _mouse_reaches(heli: HelicopterController) -> bool:
	var before: float = heli.cyclic_pitch
	_mouse_y(-1.0)
	var moved: bool = is_equal_approx(heli.cyclic_pitch, before - heli.cyclic_sensitivity)
	_mouse_y(1.0)
	return moved


## Vertical mouse motion through the viewport, as the mouse would send it. In local coordinates,
## because the headless root window is 64×64 px and the canvas_items stretch would scale it.
func _mouse_y(dy: float) -> void:
	var ev := InputEventMouseMotion.new()
	ev.relative = Vector2(0.0, dy)
	root.push_input(ev, true)


# --- Helpers ---

## A 60 × 60 m static ramp centred at `pos`, rising toward -Z at `deg` degrees.
func _make_ramp(pos: Vector3, deg: float) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60.0, 1.0, 60.0)
	shape.shape = box
	body.add_child(shape)
	map.add_child(body)
	body.global_transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(deg)), pos)
	return body


## Puts a vehicle upright at `pos`, facing -Z, at rest, and lets it settle on the ground.
func _place(body: RigidBody3D, pos: Vector3, label: String) -> void:
	body.global_transform = Transform3D(Basis.IDENTITY, pos)
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	await _ticks(SETTLE_TICKS)
	_check(body.linear_velocity.length() < 0.2 and _roll_deg(body) < 2.0 and _pitch_deg(body) < 2.0,
			"the %s has settled on flat ground before measuring" % label)


## Prints a metric in the HANDLING format and checks it against its band.
func _metric(metric: String, value: float, unit: String, band: Vector2) -> void:
	print("  INFO  HANDLING %s = %.2f %s" % [metric, value, unit])
	_check(absf(value - band.x) <= band.y,
			"%s %.2f %s is within %.2f ± %.2f" % [metric, value, unit, band.x, band.y])


## Average horizontal speed over `ticks` physics ticks, from the distance covered.
func _ground_speed(body: Node3D, ticks: int) -> float:
	var start: Vector3 = body.global_position
	await _ticks(ticks)
	return _flat(body.global_position - start) * TICK_RATE / ticks


func _hspeed(body: RigidBody3D) -> float:
	return _flat(body.linear_velocity)


func _flat(v: Vector3) -> float:
	return Vector2(v.x, v.z).length()


## Heading of the body's nose (-Z) in degrees, increasing as it turns left.
func _heading_deg(body: Node3D) -> float:
	var f: Vector3 = -body.global_transform.basis.z
	return rad_to_deg(atan2(-f.x, -f.z))


func _roll_deg(body: Node3D) -> float:
	return absf(rad_to_deg(asin(clampf(body.global_transform.basis.x.y, -1.0, 1.0))))


func _pitch_deg(body: Node3D) -> float:
	return absf(rad_to_deg(asin(clampf(-body.global_transform.basis.z.y, -1.0, 1.0))))


func _track_tilt(body: Node3D) -> void:
	_max_roll = maxf(_max_roll, _roll_deg(body))
	_max_pitch = maxf(_max_pitch, _pitch_deg(body))


## Roll in degrees, positive with the right side up (the body leaning left).
func _signed_roll_deg(body: Node3D) -> float:
	return rad_to_deg(asin(clampf(body.global_transform.basis.x.y, -1.0, 1.0)))


func _wheels_in_contact(car: VehicleBody3D) -> bool:
	for child in car.get_children():
		var wheel := child as VehicleWheel3D
		if wheel and not wheel.is_in_contact():
			return false
	return true


## Throttle on below `speed`, off above it.
func _hold_speed(speed: float) -> void:
	if _hspeed(player.current_vehicle as RigidBody3D) < speed:
		Input.action_press("move_forward")
	else:
		Input.action_release("move_forward")


func _release_all() -> void:
	for action: StringName in InputMap.get_actions():
		if Input.is_action_pressed(action):
			Input.action_release(action)
