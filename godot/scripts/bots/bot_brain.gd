## A bot's brain: decides what its PlayerController does each physics tick by filling
## `body.controls`, and nothing else. It hunts the nearest living enemy at once, charges in
## firing short bursts, and aims badly: each burst gets a random aim offset inside a cone, so
## a still target at 10 m is hit now and then, one at 100 m or more almost never, and one at
## point-blank range always.
##
## The brain only reads the world (rays, the match registry) and writes `controls`. Turning
## goes through controls.look, so the body applies it like mouse movement and the pitch clamp
## still holds. The body calls think() itself, ahead of the common movement path.

class_name BotBrain
extends Node

enum State { HUNT, ENGAGE, PATROL, UNSTICK, FORMATION_MOVE, BOUND, OVERWATCH, TAKE_COVER, PEEK }

const HIT_RADIUS: float = 0.35  ## Half-width of a soldier as a target, in metres (tests use it too)
const SOLDIER_CHEST: float = 0.3  ## Aim height above a soldier's origin (the origin is the capsule centre)
const VEHICLE_CHEST: float = 1.0
const WORLD_AND_VEHICLES: int = 5  ## Layers 1 (world) and 3 (vehicles)
const WHISKER_LENGTH: float = 1.5
const CENTRE_ABOVE_FEET: float = 0.9  ## The soldier's origin is the middle of its capsule
const WHISKER_HEIGHT: float = 1.0  ## Above the feet, so a whisker clears low obstacles but sees walls
const WHISKER_ANGLE: float = 35.0  ## Degrees either side of forward
const STAND_OFF: float = 7.0  ## Closer than this the bot stops advancing and strafes
const FLAG_REACHED: float = 2.5
const AIM_READY_DEG: float = 0.7  ## Fire only when the aim is this close to where it wants to point
const STUCK_WINDOW: float = 1.0
const STUCK_DISTANCE: float = 0.5
const LOS_INTERVAL: float = 0.15
const LOS_GRACE: float = 0.5  ## Line of sight lost for less than this does not re-arm the reaction delay
const UNSTICK_JUMP_TIME: float = 0.6  ## Jump while still pushing forward: hops a low obstacle
const UNSTICK_SIDESTEP_TIME: float = 0.4
const UNSTICK_REVERSE_TIME: float = 0.6
const SUPP_CONE_GAIN: float = 1.5
const SUPP_PAUSE_GAIN: float = 3.0
const SUPP_BURST_CUT: float = 0.5
const SUPP_REACTION_GAIN: float = 1.0
const AREA_FIRE_CONE_SCALE: float = 2.0
const AREA_FIRE_PAUSE_SCALE: float = 1.5
const AREA_FIRE_CLEAR: float = 15.0
const COVER_ARRIVE: float = 1.0
const COVER_RETRY: float = 1.5
const COVER_SEARCH_DIST: float = 20.0
const PEEK_MIN: float = 2.5
const PEEK_MAX: float = 4.0
const MAX_HIDE: float = 6.0
const PEEK_TIME: float = 1.8
const MAX_PINNED: float = 12.0
const COVER_COOLDOWN: float = 8.0
const THREAT_MOVED: float = 10.0

@export var aim_cone_deg: float = 3.5  ## Half-angle of the random aim offset, re-rolled per burst
@export var reaction_min: float = 0.6
@export var reaction_max: float = 1.0
@export var engage_range: float = 150.0
@export var sprint_range: float = 40.0
@export var turn_rate_deg: float = 120.0  ## Cap on turn speed
@export var retarget_interval: float = 1.0
@export var burst_min: int = 3
@export var burst_max: int = 6

var body: PlayerController
var state: State = State.HUNT
var target: Node3D = null  ## The living enemy's body in the world (their vehicle while seated), or null
var rng: RandomNumberGenerator = RandomNumberGenerator.new()  ## Tests set rng.seed
var squad: BotSquad = null  ## Set by the director; reset() keeps it
var order_override: SquadOrder = null  ## Tests: used instead of the squad's order

var _mm: MatchManager = null
var _target_p: Participant = null
var _flag: CapturePoint = null
var _retarget_left: float = 0.0
var _los: bool = false
var _los_timer: float = 0.0
var _los_lost_for: float = 99.0
var _reaction_left: float = 0.0
var _pause_left: float = 0.0
var _burst_left: int = 0
var _offset: Vector2 = Vector2.ZERO  ## Aim offset of this burst: yaw to the right, pitch up, radians
var _last_mag: int = -1
var _strafe_dir: float = 1.0
var _strafe_left: float = 0.0
var _avoid: float = 0.0  ## Heading offset steering round an obstacle, radians (positive = left)
var _avoid_goal: float = 0.0
var _avoid_hold: float = 0.0
var _avoid_side: float = 1.0
var _stuck_origin: Vector3 = Vector3.ZERO
var _stuck_time: float = 0.0
var _stuck_wanted: bool = true
var _wants_move: bool = false
var _unstick_time: float = 0.0
var _unstick_side: float = 1.0


func _init() -> void:
	rng.randomize()


## The override, else the squad's order for this bot, else null (no squad: the old behaviour).
func current_order() -> SquadOrder:
	if order_override:
		return order_override
	if squad and body:
		return squad.order_for(body)
	return null


## The aim cone widened by suppression.
func effective_cone_deg() -> float:
	return aim_cone_deg * (1.0 + SUPP_CONE_GAIN * suppression_value())


func suppression_value() -> float:
	if body == null or body.suppression == null:
		return 0.0
	return body.suppression.value


## Forget the target and any state of the last life. Called by the body on spawn and despawn.
func reset() -> void:
	state = State.HUNT
	target = null
	_target_p = null
	_flag = null
	_retarget_left = 0.0  # Look for an enemy on the very first tick
	_los = false
	_los_timer = 0.0
	_los_lost_for = 99.0
	_reaction_left = 0.0
	_pause_left = 0.0
	_burst_left = 0
	_offset = Vector2.ZERO
	_last_mag = -1
	_strafe_left = 0.0
	_avoid = 0.0
	_avoid_goal = 0.0
	_avoid_hold = 0.0
	_stuck_time = 0.0
	_stuck_wanted = true
	_wants_move = false
	_unstick_time = 0.0
	if body and is_instance_valid(body):
		_stuck_origin = body.global_position


## Called by the body's _physics_process while the bot is alive.
func think(delta: float) -> void:
	if body == null or body.weapons == null or not body.is_inside_tree():
		return
	var c := body.controls
	c.move = Vector2.ZERO
	c.sprint = false
	c.crouch = false
	c.fire = false
	_wants_move = false

	if body.weapons.active_slot != 0:
		c.weapon_slot = 1  # Rifle only

	var weapon := body.weapons.current()
	if weapon == null:
		return
	_count_shots(weapon)
	_update_target(delta)
	_update_los(delta)
	_update_state(delta)

	match state:
		State.UNSTICK:
			_think_unstick(delta)
		State.ENGAGE:
			_think_engage(delta)
		State.HUNT:
			_think_hunt(delta)
		State.PATROL:
			_think_patrol(delta)

	_think_reload(weapon)
	_track_progress(delta)


# --- Aim ---

## A unit direction in the aim frame (right is +x, up is +y, forward is -z), jittered away from
## straight ahead by an angle drawn uniformly over a disk of half-angle `cone_deg`.
static func aim_offset(random: RandomNumberGenerator, cone_deg: float) -> Vector3:
	var angle := deg_to_rad(cone_deg) * sqrt(random.randf())
	var around := random.randf() * TAU
	return Vector3(sin(angle) * cos(around), sin(angle) * sin(around), -cos(angle))


## The chance one aimed shot lands on a soldier `range_m` away, given the cone: the share of
## the cone's disk that a target of HIT_RADIUS covers. It is 1 up close.
static func hit_chance(range_m: float, cone_deg: float) -> float:
	if cone_deg <= 0.0 or range_m <= 0.0:
		return 1.0
	var ratio := atan(HIT_RADIUS / range_m) / deg_to_rad(cone_deg)
	return minf(1.0, ratio * ratio)


func _roll_offset() -> void:
	var d := aim_offset(rng, aim_cone_deg)
	_offset = Vector2(atan2(d.x, -d.z), atan2(d.y, -d.z))


func _aim_point(t: Node3D) -> Vector3:
	var chest := VEHICLE_CHEST if t.has_method("enter_vehicle") else SOLDIER_CHEST
	return t.global_position + Vector3(0.0, chest, 0.0)


## Turns toward a world point plus the burst's offset, at most turn_rate_deg a second, through
## controls.look. Returns the angle left to turn, in radians.
func _aim_at(point: Vector3, delta: float, offset: Vector2 = Vector2.ZERO) -> float:
	var d := point - body.camera.global_position
	var flat := Vector2(d.x, d.z).length()
	var want_yaw := atan2(-d.x, -d.z) - offset.x
	var want_pitch := atan2(d.y, flat) + offset.y
	return _turn_to(want_yaw, want_pitch, delta)


func _turn_to(want_yaw: float, want_pitch: float, delta: float) -> float:
	var dyaw := wrapf(want_yaw - body.global_rotation.y, -PI, PI)
	var dpitch := want_pitch - body.camera_pivot.rotation.x
	var step := deg_to_rad(turn_rate_deg) * delta
	var turn_yaw := clampf(dyaw, -step, step)
	var turn_pitch := clampf(dpitch, -step, step)
	body.controls.add_look(-turn_yaw, -turn_pitch)
	return Vector2(dyaw - turn_yaw, dpitch - turn_pitch).length()


# --- Targets ---

## The nearest living enemy, preferring one in sight, or null.
func pick_target() -> Node3D:
	var best := _best_enemy()
	_target_p = best
	return _presence(best) if best else null


func _best_enemy() -> Participant:
	var mm := _match_manager()
	if mm == null or body == null:
		return null
	var seen: Participant = null
	var seen_d := INF
	var any: Participant = null
	var any_d := INF
	var from := body.global_position
	for p in mm.get_participants():
		if not _is_enemy(p):
			continue
		var t := _presence(p)
		var d := from.distance_squared_to(t.global_position)
		if d < any_d:
			any_d = d
			any = p
		if d < seen_d and has_line_of_sight(_aim_point(t), t):
			seen_d = d
			seen = p
	return seen if seen else any


func _is_enemy(p: Participant) -> bool:
	if p == null or not p.alive or p.actor == null or not is_instance_valid(p.actor):
		return false
	if p.actor == body or p.team == body.team or p.team == Teams.NONE:
		return false
	if not p.actor.is_inside_tree():
		return false
	var soldier := p.actor as PlayerController
	return soldier == null or soldier.is_alive()


func _presence(p: Participant) -> Node3D:
	if p.actor.has_method("get_presence_body"):
		return p.actor.call("get_presence_body") as Node3D
	return p.actor


func _match_manager() -> MatchManager:
	if _mm == null or not is_instance_valid(_mm):
		_mm = body.get_tree().root.find_child("MatchManager", true, false) as MatchManager
	return _mm


func _update_target(delta: float) -> void:
	_retarget_left -= delta
	if _target_p != null and not _is_enemy(_target_p):
		_target_p = null
		_retarget_left = 0.0
	if _target_p == null or _retarget_left <= 0.0:
		_retarget_left = retarget_interval
		pick_target()
	target = _presence(_target_p) if _target_p else null
	if target == null and (_flag == null or _retarget_left == retarget_interval):
		_flag = _nearest_flag()


func _nearest_flag() -> CapturePoint:
	var best: CapturePoint = null
	var best_d := INF
	for node in body.get_tree().get_nodes_in_group(CapturePoint.GROUP):
		var point := node as CapturePoint
		if point == null or not point.capturable or point.owning_team == body.team:
			continue
		var d := body.global_position.distance_squared_to(point.global_position)
		if d < best_d:
			best_d = d
			best = point
	return best


# --- Sight ---

## True when nothing in the world or vehicles blocks a ray from the bot's eye to `to`. Leave
## `aimed_at` null for a point in the open; pass a target's body so hitting that body counts
## as clear (a vehicle is itself on the ray's mask).
func has_line_of_sight(to: Vector3, aimed_at: Node3D = null) -> bool:
	var query := PhysicsRayQueryParameters3D.create(body.camera.global_position, to, WORLD_AND_VEHICLES)
	query.exclude = [body.get_rid()]
	var hit := body.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return true
	return aimed_at != null and hit.get("collider") == aimed_at


func _update_los(delta: float) -> void:
	if target == null:
		_los = false
		_los_lost_for += delta
		return
	_los_timer -= delta
	if _los_timer <= 0.0:
		_los_timer = LOS_INTERVAL
		_los = has_line_of_sight(_aim_point(target), target)
	if _los:
		if _los_lost_for > LOS_GRACE:
			_reaction_left = rng.randf_range(reaction_min, reaction_max)
			_pause_left = 0.0
			_burst_left = 0
			_roll_offset()
		_los_lost_for = 0.0
	else:
		_los_lost_for += delta


# --- State ---

func _update_state(delta: float) -> void:
	if state == State.UNSTICK:
		_unstick_time += delta
		if _unstick_time < UNSTICK_JUMP_TIME + UNSTICK_SIDESTEP_TIME + UNSTICK_REVERSE_TIME:
			return
		state = State.HUNT
		_avoid_side = _unstick_side
		_avoid = _unstick_side * deg_to_rad(70.0)  # Leave the obstacle at an angle, not head on
		_avoid_goal = _avoid
		_avoid_hold = 0.8
	if target == null:
		state = State.PATROL
	elif _los and _flat_distance(target.global_position) <= engage_range:
		state = State.ENGAGE
	else:
		state = State.HUNT


func _flat_distance(point: Vector3) -> float:
	var d := point - body.global_position
	return Vector2(d.x, d.z).length()


## Called each tick with the walk the bot wants. Over STUCK_WINDOW seconds of trying to walk
## and moving less than STUCK_DISTANCE, the bot is stuck.
func _track_progress(delta: float) -> void:
	if state == State.UNSTICK:
		_stuck_time = 0.0
		_stuck_origin = body.global_position
		_stuck_wanted = true
		return
	_stuck_wanted = _stuck_wanted and _wants_move
	_stuck_time += delta
	if _stuck_time < STUCK_WINDOW:
		return
	var moved := Vector2(body.global_position.x - _stuck_origin.x, body.global_position.z - _stuck_origin.z).length()
	if _stuck_wanted and moved < STUCK_DISTANCE:
		state = State.UNSTICK
		_unstick_time = 0.0
		_unstick_side = -_unstick_side
		body.controls.jump_pressed = true
	_stuck_time = 0.0
	_stuck_origin = body.global_position
	_stuck_wanted = true


func _think_unstick(_delta: float) -> void:
	var c := body.controls
	if _unstick_time < UNSTICK_JUMP_TIME:
		c.move = Vector2(0.0, -1.0)  # Keep pushing ahead, with the jump from the moment it began
	elif _unstick_time < UNSTICK_JUMP_TIME + UNSTICK_SIDESTEP_TIME:
		c.move = Vector2(_unstick_side, 0.0)
	else:
		c.move = Vector2(0.0, 1.0)


func _think_patrol(delta: float) -> void:
	_turn_to(body.global_rotation.y, 0.0, delta)
	if _flag == null or not is_instance_valid(_flag):
		return
	if _flat_distance(_flag.global_position) <= FLAG_REACHED:
		return
	_walk_toward(_flag.global_position, delta)


func _think_hunt(delta: float) -> void:
	_walk_toward(target.global_position, delta)


## Walk straight at a point, steering round whatever the whiskers see.
func _walk_toward(goal: Vector3, delta: float) -> void:
	var c := body.controls
	var d := goal - body.global_position
	var heading := atan2(-d.x, -d.z)
	_steer(delta)
	var err := _turn_to(heading + _avoid, 0.0, delta)
	if err < deg_to_rad(50.0):
		c.move = Vector2(0.0, -1.0)
		_wants_move = true
		c.sprint = Vector2(d.x, d.z).length() > sprint_range


## Three whiskers (forward and either side) at about knee-to-waist height. Returns the free
## distance of each as (forward, left, right); a ray that hits floor-like ground is ignored.
func _whiskers() -> Vector3:
	var origin := body.global_position + Vector3(0.0, WHISKER_HEIGHT - CENTRE_ABOVE_FEET, 0.0)
	var forward := -body.global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var space := body.get_world_3d().direct_space_state
	var out := Vector3(INF, INF, INF)
	var angles := [0.0, deg_to_rad(WHISKER_ANGLE), -deg_to_rad(WHISKER_ANGLE)]
	for i in range(3):
		var dir: Vector3 = forward.rotated(Vector3.UP, angles[i] as float)
		var query := PhysicsRayQueryParameters3D.create(origin, origin + dir * WHISKER_LENGTH, WORLD_AND_VEHICLES)
		query.exclude = [body.get_rid()]
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue
		var normal: Vector3 = hit.get("normal", Vector3.UP)
		if normal.y > 0.6:
			continue  # Ground, not an obstacle
		out[i] = origin.distance_to(hit.get("position") as Vector3)
	return out


## Updates the heading offset that steers away from the closer whisker hit, holding it a
## moment so the bot does not twitch back into the obstacle.
func _steer(delta: float) -> void:
	var w := _whiskers()
	var front := w.x < INF
	var left := w.y < INF
	var right := w.z < INF
	if front or left or right:
		if _avoid_hold <= 0.0:
			_avoid_side = 1.0 if rng.randf() < 0.5 else -1.0
		var side := _avoid_side
		if left and not right:
			side = -1.0  # Obstacle on the left: turn right
		elif right and not left:
			side = 1.0
		elif left and right and absf(w.y - w.z) > 0.3:
			side = -1.0 if w.y < w.z else 1.0
		_avoid_goal = side * deg_to_rad(80.0 if front else 35.0)
		_avoid_hold = 0.6
	_avoid_hold -= delta
	var rate := deg_to_rad(turn_rate_deg) * delta
	if _avoid_hold > 0.0:
		_avoid = move_toward(_avoid, _avoid_goal, rate * 2.0)
	else:
		_avoid = move_toward(_avoid, 0.0, rate * 0.5)


func _think_engage(delta: float) -> void:
	var c := body.controls
	var residual := _aim_at(_aim_point(target), delta, _offset)
	var dist := _flat_distance(target.global_position)
	var w := _whiskers()

	# Turn to face the enemy first, charge in until close, then circle; never walk into something
	var facing := residual < deg_to_rad(50.0)
	if dist > STAND_OFF and facing and w.x == INF:
		c.move = Vector2(0.0, -1.0)
		_wants_move = true
		c.sprint = dist > sprint_range
	elif facing:
		_strafe_left -= delta
		var blocked := (w.y < INF and _strafe_dir < 0.0) or (w.z < INF and _strafe_dir > 0.0)
		if _strafe_left <= 0.0 or blocked:
			_strafe_left = rng.randf_range(1.0, 2.5)
			_strafe_dir = -_strafe_dir if blocked else (1.0 if rng.randf() < 0.5 else -1.0)
		c.move = Vector2(_strafe_dir, 0.0)

	# Fire a burst once the reaction delay and the pause between bursts are over
	var weapon := body.weapons.current()
	if weapon == null or weapon.is_reloading() or weapon.in_mag <= 0:
		return
	if _reaction_left > 0.0:
		_reaction_left -= delta
		return
	if _pause_left > 0.0:
		_pause_left -= delta
		return
	if residual > deg_to_rad(AIM_READY_DEG):
		return
	if _burst_left <= 0:
		_burst_left = rng.randi_range(burst_min, burst_max)
	c.fire = true
	c.sprint = false


## Counts the rounds fired since last tick against the current burst; a finished burst starts
## the pause and re-rolls the aim offset for the next one.
func _count_shots(weapon: WeaponState) -> void:
	if _last_mag >= 0 and weapon.in_mag < _last_mag and _burst_left > 0:
		_burst_left = maxi(_burst_left - (_last_mag - weapon.in_mag), 0)
		if _burst_left == 0:
			_pause_left = rng.randf_range(0.4, 0.9)
			_roll_offset()
	_last_mag = weapon.in_mag


func _think_reload(weapon: WeaponState) -> void:
	if weapon.can_reload() != "":
		return
	var low_and_idle := not body.controls.fire and weapon.in_mag * 3 <= weapon.def.mag_size
	if weapon.in_mag <= 0 or low_and_idle:
		body.controls.reload_pressed = true
