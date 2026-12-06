## BotDriver — the driving AI of a bot-driven ground vehicle (APC, tank, utility vehicle). It
## reads only the vehicle (position, speed, up vector) and the World layer, and steers it through
## the vehicle's drive(throttle, steer, brake) (steer positive = left). One instance per trip;
## BotTransport or BotCrew owns it and ticks it.
##
## Waypoints: a straight line from the vehicle to the goal, re-aimed every tick (there is no
## navmesh). Obstacles: whisker rays (nose, 28 degrees left and right) on the World layer, a slope
## probe that treats a steep rise, a drop-off or the edge of the MapArea ahead as a wall, and a ray
## along the goal bearing so a detour holds until the way to the goal is open. Speed: fast on
## straights, slow in turns, short of an obstacle and near the stop. Stuck: no progress over
## STUCK_WINDOW seconds reverses and turns away; after MAX_UNSTICKS of those, or when the hull is
## on its side, the driver gives up and BotTransport has everyone dismount.
## The driver stops (ARRIVED) when the vehicle is `stop_distance` from the goal, and gives up
## (GAVE_UP) once `time_cap` seconds have passed.
class_name BotDriver
extends RefCounted

enum Status { DRIVING, ARRIVED, GAVE_UP }

const WORLD_MASK: int = 1
const OBSTACLE_MASK: int = 5  ## World (1) + Vehicles (4): the whiskers see parked vehicles too
const VEHICLE_MASK: int = 4
const BUMPER_HEIGHT: float = 0.4  ## Above the hull's origin: low enough to meet a tank's or a car's hull
const BUMPER_LENGTH: float = 20.0
const WHISKER_HEIGHT: float = 1.6  ## Above the hull's origin
const WHISKER_ANGLE: float = 0.5  ## rad either side of the nose
const WHISKER_MIN: float = 14.0
const WHISKER_MAX: float = 45.0
const WHISKER_SECONDS: float = 2.5  ## Look this many seconds of travel ahead
const HULL_REACH: float = 4.0  ## Half the hull length: added to every whisker
const GOAL_RAY_MAX: float = 50.0
const PROBE_INTERVAL: float = 0.1
const SLOPE_AHEAD: float = 10.0
const MAX_SLOPE_DEG: float = 28.0
const EDGE_AHEAD: float = 25.0  ## Metres past the nose the map-edge check looks
const CRUISE_SPEED: float = 20.0  ## m/s on a straight (the hull governs at 25)
const TURN_SPEED: float = 7.0  ## m/s in a sharp turn
const TURN_FULL: float = 0.7  ## rad of heading error that counts as a sharp turn
const STOP_SLOW_RANGE: float = 40.0  ## Slow down over the last stretch before the stop
const MIN_CREEP: float = 5.0
const STEER_GAIN: float = 1.5
const STUCK_WINDOW: float = 2.0
const STUCK_DISTANCE: float = 1.5
const REVERSE_TIME: float = 2.2
const MAX_UNSTICKS: int = 6
const FLIPPED_UP: float = 0.3  ## The hull's up vector this flat or lower: on its side

var apc: RigidBody3D = null  ## The vehicle (any with drive() and forward_speed(): APC, tank, utility vehicle)
var goal: Vector3 = Vector3.ZERO
var stop_distance: float = 80.0
var time_cap: float = 120.0
var status: Status = Status.DRIVING
var give_up_reason: String = ""  ## "time", "stuck" or "flipped" once GAVE_UP
var elapsed: float = 0.0
var unsticks: int = 0  ## Reverse-and-turn manoeuvres so far
var max_unsticks: int = MAX_UNSTICKS  ## Gives up past this many
var distance_travelled: float = 0.0
var cmd_throttle: float = 0.0  ## The last controls sent to the APC (for tests and debugging)
var cmd_steer: float = 0.0
var cmd_brake: float = 0.0

var _free: Array[float] = [1.0, 1.0, 1.0]  ## Clear fraction of the nose, left and right whiskers
var _nose_length: float = WHISKER_MIN
var _terrain_blocked: bool = false  ## A steep rise, a drop or the map edge ahead
var _goal_clear: bool = true
var _probe_left: float = 0.0
var _avoid_side: float = 0.0  ## +1 left, -1 right, 0 none: the detour in force
var _stuck_origin: Vector3 = Vector3.ZERO
var _stuck_time: float = 0.0
var _reverse_left: float = 0.0
var _reverse_side: float = 0.0
var _last_pos: Vector3 = Vector3.ZERO
var _area: MapArea = null


func _init(vehicle: RigidBody3D = null, goal_point: Vector3 = Vector3.ZERO, stop_at: float = 80.0, cap: float = 120.0) -> void:
	apc = vehicle
	goal = goal_point
	stop_distance = stop_at
	time_cap = cap
	if apc != null and is_instance_valid(apc):
		_stuck_origin = apc.global_position
		_last_pos = apc.global_position
		if apc.is_inside_tree():
			_area = apc.get_tree().get_first_node_in_group(MapArea.GROUP) as MapArea


func is_driving() -> bool:
	return status == Status.DRIVING


## True while the reverse-and-turn manoeuvre is under way.
func is_reversing() -> bool:
	return _reverse_left > 0.0


## Flat distance from the vehicle to the goal.
func goal_distance() -> float:
	return _flat(apc.global_position, goal)


## Moves the goal (the squad's objective changed). The trip keeps its clock.
func set_goal(point: Vector3) -> void:
	goal = point


## One physics tick: sets the APC's controls. Does nothing once the trip is over (the brake holds).
func tick(delta: float) -> void:
	if apc == null or not is_instance_valid(apc):
		status = Status.GAVE_UP
		give_up_reason = "lost"
		return
	if status != Status.DRIVING:
		apc.call("drive", 0.0, 0.0, 1.0)
		return
	elapsed += delta
	var pos := apc.global_position
	distance_travelled += _flat(pos, _last_pos)
	_last_pos = pos
	var dist := _flat(pos, goal)
	if dist <= stop_distance:
		status = Status.ARRIVED
		apc.call("drive", 0.0, 0.0, 1.0)
		return
	if elapsed >= time_cap:
		_give_up("time")
		return
	if apc.global_transform.basis.y.y < FLIPPED_UP:
		_give_up("flipped")
		return
	var fwd := _flat_forward()
	_probe_left -= delta
	if _probe_left <= 0.0:
		_probe_left = PROBE_INTERVAL
		_probe(pos, fwd, dist)
	if _reverse_left > 0.0:
		_reverse_left -= delta
		_stuck_origin = pos
		_stuck_time = 0.0
		apc.call("drive", -1.0, _reverse_side, 0.0)
		return
	_check_stuck(delta, pos)
	if status != Status.DRIVING or _reverse_left > 0.0:
		return

	var to_goal := Vector3(goal.x - pos.x, 0.0, goal.z - pos.z).normalized()
	var err := fwd.signed_angle_to(to_goal, Vector3.UP)  # Positive: the goal is on the left
	var nose := minf(_free[0], 0.3 if _terrain_blocked else 1.0)
	var steer := clampf(err * STEER_GAIN, -1.0, 1.0)
	if nose < 0.999 and _avoid_side == 0.0:
		_avoid_side = 1.0 if _free[1] > _free[2] else (-1.0 if _free[2] > _free[1] else (1.0 if err >= 0.0 else -1.0))
	elif nose >= 0.999 and _goal_clear:
		_avoid_side = 0.0
	if _avoid_side != 0.0:
		var strength := 0.3 if nose >= 0.999 else clampf(0.55 + (1.0 - nose), 0.55, 1.0)
		steer = _avoid_side * strength
	else:
		steer = clampf(steer + (_free[1] - _free[2]) * 0.6, -1.0, 1.0)

	var turn := maxf(absf(err), absf(steer) * 0.8 if _avoid_side != 0.0 else 0.0)
	var want := lerpf(CRUISE_SPEED, TURN_SPEED, clampf(turn / TURN_FULL, 0.0, 1.0))
	if nose < 0.999:
		var room := maxf(nose * _nose_length - HULL_REACH * 2.0, 0.0)
		want = minf(want, maxf(MIN_CREEP, sqrt(2.0 * 6.0 * room)))
	var to_stop := dist - stop_distance
	if to_stop < STOP_SLOW_RANGE:
		want = minf(want, maxf(MIN_CREEP, to_stop * 0.5))
	var speed := float(apc.call("forward_speed"))
	var throttle := 0.0
	var brake := 0.0
	if speed < want:
		throttle = clampf((want - speed) * 0.5, 0.25, 1.0)
	elif speed > want + 2.0:
		brake = clampf((speed - want) / 10.0, 0.2, 0.8)
	cmd_throttle = throttle
	cmd_steer = steer
	cmd_brake = brake
	apc.call("drive", throttle, steer, brake)


func _give_up(reason: String) -> void:
	status = Status.GAVE_UP
	give_up_reason = reason
	apc.call("drive", 0.0, 0.0, 1.0)


func _check_stuck(delta: float, pos: Vector3) -> void:
	_stuck_time += delta
	if _stuck_time < STUCK_WINDOW:
		return
	var moved := _flat(pos, _stuck_origin)
	_stuck_origin = pos
	_stuck_time = 0.0
	if moved >= STUCK_DISTANCE:
		return
	unsticks += 1
	if unsticks > max_unsticks:
		_give_up("stuck")
		return
	# Back off, nose swinging toward the freer side (reversing, the wheels turn the other way)
	var side := 1.0 if _free[1] >= _free[2] else -1.0
	if unsticks % 2 == 0:
		side = -side  # Alternate: the first choice may be a dead end
	_reverse_side = -side
	_reverse_left = REVERSE_TIME
	_avoid_side = side


func _probe(pos: Vector3, fwd: Vector3, dist: float) -> void:
	var space := apc.get_world_3d().direct_space_state
	var speed := maxf(float(apc.call("forward_speed")), 0.0)
	_nose_length = clampf(speed * WHISKER_SECONDS, WHISKER_MIN, WHISKER_MAX) + HULL_REACH
	var origin := pos + Vector3.UP * WHISKER_HEIGHT
	var angles: Array[float] = [0.0, WHISKER_ANGLE, -WHISKER_ANGLE]
	for i in range(3):
		var dir := fwd.rotated(Vector3.UP, angles[i])
		_free[i] = _clear_fraction(space, origin, dir, _nose_length)
	var to_goal := Vector3(goal.x - pos.x, 0.0, goal.z - pos.z).normalized()
	_goal_clear = _clear_fraction(space, origin, to_goal, minf(dist, GOAL_RAY_MAX)) >= 0.999
	_terrain_blocked = _terrain_ahead_blocked(space, pos, fwd)


## The clear fraction (0..1) of a ray `length` long: the high whisker sees World and vehicles, a
## low one (BUMPER_LENGTH) sees vehicles that pass under the high one.
func _clear_fraction(space: PhysicsDirectSpaceState3D, from: Vector3, dir: Vector3, length: float) -> float:
	var frac := 1.0
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * length, OBSTACLE_MASK)
	q.exclude = [apc.get_rid()]
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		frac = clampf(from.distance_to(hit["position"] as Vector3) / length, 0.0, 1.0)
	var low_from := from - Vector3.UP * (WHISKER_HEIGHT - BUMPER_HEIGHT)
	var low_len := minf(length, BUMPER_LENGTH)
	var low := PhysicsRayQueryParameters3D.create(low_from, low_from + dir * low_len, VEHICLE_MASK)
	low.exclude = [apc.get_rid()]
	var low_hit := space.intersect_ray(low)
	if not low_hit.is_empty():
		frac = minf(frac, clampf(low_from.distance_to(low_hit["position"] as Vector3) / length, 0.0, 1.0))
	return frac


## A rise steeper than MAX_SLOPE_DEG, a missing floor (a drop-off) or the edge of the MapArea
## within reach of the nose. The edge only counts from inside the area.
func _terrain_ahead_blocked(space: PhysicsDirectSpaceState3D, pos: Vector3, fwd: Vector3) -> bool:
	var here_y := _ground_y(space, pos)
	var ahead := pos + fwd * SLOPE_AHEAD
	var ahead_y := _ground_y(space, ahead)
	if is_nan(ahead_y):
		return true
	if not is_nan(here_y) and absf(ahead_y - here_y) > SLOPE_AHEAD * tan(deg_to_rad(MAX_SLOPE_DEG)):
		return true
	if _area != null and is_instance_valid(_area) and _area.contains(pos):
		return not _area.contains(pos + fwd * EDGE_AHEAD)
	return false


## Ground height under (x, z), or NAN where there is none.
func _ground_y(space: PhysicsDirectSpaceState3D, at: Vector3) -> float:
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 30.0, at + Vector3.DOWN * 60.0, WORLD_MASK)
	q.exclude = [apc.get_rid()]
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return NAN
	return (hit["position"] as Vector3).y


func _flat_forward() -> Vector3:
	var f := -apc.global_transform.basis.z
	f.y = 0.0
	return f.normalized() if f.length_squared() > 0.0001 else Vector3.FORWARD


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
