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
const COVER_SEARCH_DIST: float = 60.0  ## How far a suppressed bot looks for cover (was 20 m)
const ENGAGE_COVER_DIST: float = 25.0  ## Cover this near is used to fight from, tethered
const ENGAGE_MIN_DIST: float = 8.0  ## An enemy this close is fought where the bot stands, not run from
const ENGAGE_MEMORY: float = 4.0  ## A target seen this recently still counts as in contact
const ENGAGE_HYSTERESIS: float = 20.0  ## An engaged bot lets go of the fight only this far beyond engage_range
const ENGAGE_HIDE_MIN: float = 1.0  ## Behind cover between peeks (scaled up when suppressed)
const ENGAGE_HIDE_MAX: float = 3.0
const ENGAGE_PEEK_TIME: float = 2.5  ## A peek ends after one burst, or this long
const COVER_TRAVEL_TIMEOUT: float = 8.0  ## A bot that has not reached its cover by now gives up (cooldown)
const STALEMATE: float = 20.0  ## Seconds in engaged cover without being shot at before it moves on
const STALE_HOP_MIN: float = 8.0
const STALE_HOP_MAX: float = 35.0
const TETHER: float = 3.5  ## An engaged bot stays this close to its cover spot (peek point 2.5 m out, plus arrival and momentum)
const HOP_MIN: float = 15.0  ## Cover-to-cover hops toward a goal are this long ...
const HOP_MAX: float = 40.0
const HOP_GOAL_MIN: float = 40.0  ## ... for goals between this far and HOP_RANGE; closer is the fight, farther is a run
const HOP_RANGE: float = 200.0
const HOP_PAUSE_MIN: float = 1.0
const HOP_PAUSE_MAX: float = 2.5
const HOP_RETRY: float = 2.0
const HOP_ARRIVE: float = 1.5
const HOP_TIMEOUT: float = 12.0
const CLUSTER_RADIUS: float = 60.0  ## A goal with this much cover around it is worth hopping to
const CLUSTER_MIN: int = 3
const CLUSTER_REFRESH: float = 3.0
const PEEK_MIN: float = 2.5
const PEEK_MAX: float = 4.0
const MAX_HIDE: float = 6.0
const PEEK_TIME: float = 1.8
const MAX_PINNED: float = 12.0
const COVER_COOLDOWN: float = 8.0
const THREAT_MOVED: float = 10.0
const PEEK_REACTION: float = 0.25  ## A peeking bot knows where the shooter is: its reaction delay is capped here
const BLIND_CONE_SCALE: float = 3.0  ## Peek with no clear sight line: the cone widens by this
const BLIND_CLEAR: float = 3.0  ## ... and it fires only with this much clear space ahead
const FORMATION_ARRIVE: float = 1.5
const STRAFE_RANGE: float = 3.0  ## Short moves in and out of cover keep facing the threat
const PEEK_ARRIVE: float = 0.6
const COVER_SETTLE: float = 0.3  ## Holding in cover, it creeps onto the spot until this close

enum CoverMode { NONE, HIDE, PEEKING }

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
var _pause_scale: float = 1.0  ## Set by the fire routine; scales the pause that follows a burst
var _cover_mode: CoverMode = CoverMode.NONE
var _cover: CoverFinder.Spot = null
var _cover_threat: Vector3 = Vector3.ZERO  ## Threat position the cached spot was found for
var _cover_arrived: bool = false
var _cover_pinned: float = 0.0  ## Time spent in TAKE_COVER/PEEK this stint
var _cover_cooldown: float = 0.0
var _cover_retry: float = 0.0
var _hide_left: float = 0.0
var _peek_left: float = 0.0
var _squad_claim_point: Vector3 = Vector3.INF
var _area_timer: float = 0.0
var _area_clear: bool = false
var _clock: float = 0.0
var _cover_engage: bool = false  ## The cover was taken to fight from (not just to survive suppression)
var _cover_engaged_for: float = 0.0
var _cover_travel: float = 0.0
var _peek_fired: int = 0
var _hop_point: Vector3 = Vector3.INF  ## Feet position of the cover this bot is hopping to
var _hop_pause: float = 0.0
var _hop_retry: float = 0.0
var _hop_travel: float = 0.0
var _hop_last_call: float = -99.0
var _hop_holding: bool = false  ## Set by _hop_toward: the bot is pausing in cover, not walking
var _cluster_goal: Vector3 = Vector3.INF
var _cluster_ok: bool = false
var _cluster_at: float = -99.0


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
	_pause_scale = 1.0
	_cover_mode = CoverMode.NONE
	_cover = null
	_cover_arrived = false
	_cover_pinned = 0.0
	_cover_cooldown = 0.0
	_cover_retry = 0.0
	_hide_left = 0.0
	_peek_left = 0.0
	_squad_claim_point = Vector3.INF
	_area_timer = 0.0
	_area_clear = false
	_cover_engage = false
	_cover_engaged_for = 0.0
	_cover_travel = 0.0
	_peek_fired = 0
	_hop_point = Vector3.INF
	_hop_pause = 0.0
	_hop_retry = 0.0
	_hop_travel = 0.0
	_hop_holding = false
	_cluster_goal = Vector3.INF
	if body and is_instance_valid(body):
		_stuck_origin = body.global_position
		CoverFinder.release(body.get_instance_id())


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
	_clock += delta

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
		State.FORMATION_MOVE:
			_think_formation_move(delta)
		State.BOUND:
			_think_bound(delta)
		State.OVERWATCH:
			_think_overwatch(delta)
		State.TAKE_COVER:
			_think_take_cover(delta)
		State.PEEK:
			_think_peek(delta)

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
	var d := aim_offset(rng, effective_cone_deg())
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
		if not _fight_locked():
			pick_target()
	target = _presence(_target_p) if _target_p else null
	if target == null and (_flag == null or _retarget_left == retarget_interval):
		_flag = _nearest_flag()


## An engaged bot behind cover keeps its enemy: hidden, it cannot see that enemy, and picking
## "the nearest one in sight" instead would swap its target (and its cover) every second.
func _fight_locked() -> bool:
	if not _cover_engage or _cover_mode == CoverMode.NONE or _target_p == null:
		return false
	return _engage_wanted(false, true)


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
## as clear (a vehicle is itself on the ray's mask). Thick fog between them blocks it too
## (FogBanks.blocks_sight).
func has_line_of_sight(to: Vector3, aimed_at: Node3D = null) -> bool:
	if FogBanks.blocks_sight(body, body.camera.global_position, to):
		return false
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
		if _los and squad:
			squad.report_contact(target, target.global_position)
	if _los:
		if _los_lost_for > LOS_GRACE:
			_reaction_left = rng.randf_range(reaction_min, reaction_max) * (1.0 + SUPP_REACTION_GAIN * suppression_value())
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
	_update_cover(delta)
	if _cover_mode != CoverMode.NONE:
		state = State.TAKE_COVER if _cover_mode == CoverMode.HIDE else State.PEEK
		return
	var order := current_order()
	if order != null and order.kind != SquadOrder.Kind.FREE:
		_update_ordered_state(order)
		return
	_release_squad_claim()
	if target == null:
		state = State.PATROL
	elif _los and _flat_distance(target.global_position) <= engage_range:
		state = State.ENGAGE
	else:
		state = State.HUNT


## The state for a squad order. Under MOVE and BOUND a visible target inside assault range
## turns it into the old charge.
func _update_ordered_state(order: SquadOrder) -> void:
	match order.kind:
		SquadOrder.Kind.MOVE:
			state = State.FORMATION_MOVE
		SquadOrder.Kind.BOUND:
			state = State.BOUND
		_:
			state = State.OVERWATCH
	var moving := order.kind == SquadOrder.Kind.MOVE or order.kind == SquadOrder.Kind.BOUND
	if moving and target != null and _los and _flat_distance(target.global_position) <= BotSquad.ASSAULT_RANGE:
		state = State.ENGAGE
	if order.kind == SquadOrder.Kind.BOUND and order.to_cover:
		if _squad_claim_point != order.move_to:
			_squad_claim_point = order.move_to
			CoverFinder.claim(body.get_instance_id(), order.move_to)
	else:
		_release_squad_claim()


func _release_squad_claim() -> void:
	if _squad_claim_point != Vector3.INF:
		_squad_claim_point = Vector3.INF
		CoverFinder.release(body.get_instance_id())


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
	_travel_toward(_flag.global_position, delta)


func _think_hunt(delta: float) -> void:
	_travel_toward(target.global_position, delta)


## Walks toward `goal`: in hops between cover points when that is wanted (see _hop_toward, which
## looks at `hop_goal`, the far goal behind it, when given), else straight. `sprint` as _walk_toward.
func _travel_toward(goal: Vector3, delta: float, sprint: int = -1, hop_goal: Vector3 = Vector3.INF) -> void:
	var far := goal if hop_goal == Vector3.INF else hop_goal
	var point := _hop_toward(far, delta)
	if _hop_holding:
		body.controls.crouch = true
		_face_point(far, delta)
		return
	if point == far:
		_walk_toward(goal, delta, sprint)
	else:
		_walk_toward(point, delta, 1)  # Dash between cover points


## Walk straight at a point, steering round whatever the whiskers see.
func _walk_toward(goal: Vector3, delta: float, sprint: int = -1) -> void:
	var c := body.controls
	var d := goal - body.global_position
	var heading := atan2(-d.x, -d.z)
	_steer(delta)
	var err := _turn_to(heading + _avoid, 0.0, delta)
	if err < deg_to_rad(50.0):
		c.move = Vector2(0.0, -1.0)
		_wants_move = true
		c.sprint = Vector2(d.x, d.z).length() > sprint_range if sprint < 0 else sprint == 1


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
		var point := _hop_toward(target.global_position, delta)
		if _hop_holding:
			pass  # Pausing in cover between hops: stand and shoot
		elif point != target.global_position:
			_move_local(point)  # Dash to the next cover point, still facing the enemy
			c.sprint = true
		else:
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

	_try_fire(delta, residual)


## Fires a burst once the reaction delay and the pause between bursts are over and the aim is
## ready. Suppression shortens bursts; `pause_scale` and `burst_cap` serve area fire and blind peeks.
func _try_fire(delta: float, residual: float, pause_scale: float = 1.0, burst_cap: int = 0) -> void:
	_pause_scale = pause_scale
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
		var n := rng.randi_range(burst_min, burst_max)
		_burst_left = maxi(roundi(float(n) * (1.0 - SUPP_BURST_CUT * suppression_value())), 1)
		if burst_cap > 0:
			_burst_left = mini(_burst_left, burst_cap)
	body.controls.fire = true
	body.controls.sprint = false


## Counts the rounds fired since last tick against the current burst; a finished burst starts
## the pause and re-rolls the aim offset for the next one.
func _count_shots(weapon: WeaponState) -> void:
	if _last_mag >= 0 and weapon.in_mag < _last_mag and state == State.PEEK:
		_peek_fired += _last_mag - weapon.in_mag
	if _last_mag >= 0 and weapon.in_mag < _last_mag and _burst_left > 0:
		_burst_left = maxi(_burst_left - (_last_mag - weapon.in_mag), 0)
		if _burst_left == 0:
			_pause_left = rng.randf_range(0.4, 0.9) * (1.0 + SUPP_PAUSE_GAIN * suppression_value()) * _pause_scale
			_roll_offset()
	_last_mag = weapon.in_mag


func _think_reload(weapon: WeaponState) -> void:
	if weapon.can_reload() != "":
		return
	var low_and_idle := not body.controls.fire and weapon.in_mag * 3 <= weapon.def.mag_size
	if weapon.in_mag <= 0 or low_and_idle:
		body.controls.reload_pressed = true


# --- Squad orders ---

func _think_formation_move(delta: float) -> void:
	var order := current_order()
	if order == null:
		return
	if _flat_distance(order.move_to) > FORMATION_ARRIVE:
		var far := Vector3.INF  # The leader hops toward the objective, the others keep their slots
		if squad != null and squad.has_objective and squad.leader() == body:
			far = squad.objective
		_travel_toward(order.move_to, delta, 1 if order.sprint else 0, far)
	else:
		_face_point(order.face, delta)


func _think_bound(delta: float) -> void:
	var order := current_order()
	if order == null:
		return
	if _flat_distance(order.move_to) > BotSquad.BOUND_ARRIVE:
		_walk_toward(order.move_to, delta, 1)
	else:
		_think_overwatch(delta)


## Stand and shoot what is seen; else area-fire at the squad's fire point when the way is clear;
## else face where the squad says. Never charges or strafes.
func _think_overwatch(delta: float) -> void:
	var order := current_order()
	if target != null and _los and _flat_distance(target.global_position) <= engage_range:
		_try_fire(delta, _aim_at(_aim_point(target), delta, _offset))
		return
	if order == null:
		return
	if order.has_fire_at:
		var point := order.fire_at + Vector3(0.0, SOLDIER_CHEST, 0.0)
		if _area_fire_clear(point, delta):
			var residual := _aim_at(point, delta, _offset * AREA_FIRE_CONE_SCALE)
			_try_fire(delta, residual, AREA_FIRE_PAUSE_SCALE)
			return
	_face_point(order.face, delta)


## True when nothing blocks the eye ray toward `point` for AREA_FIRE_CLEAR metres. Cached for
## one LOS interval, so a burst costs about one ray.
func _area_fire_clear(point: Vector3, delta: float) -> bool:
	_area_timer -= delta
	if _area_timer <= 0.0:
		_area_timer = LOS_INTERVAL
		_area_clear = _ray_clear(point, AREA_FIRE_CLEAR)
	return _area_clear


## True when the world and vehicles do not block the eye ray toward `point`, checked for at most
## `length` metres.
func _ray_clear(point: Vector3, length: float) -> bool:
	var eye := body.camera.global_position
	var d := point - eye
	if d.length() > length:
		d = d.normalized() * length
	var query := PhysicsRayQueryParameters3D.create(eye, eye + d, WORLD_AND_VEHICLES)
	query.exclude = [body.get_rid()]
	return body.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## Walk toward `goal` without turning from `face`: the move is sideways or backwards as needed.
func _strafe_toward(goal: Vector3, face: Vector3, delta: float) -> void:
	_face_point(face, delta)
	_move_local(goal)


## Walk toward `goal` in the body's own frame, without turning.
func _move_local(goal: Vector3) -> void:
	var d := goal - body.global_position
	d.y = 0.0
	if d.length_squared() < 0.0001:
		return
	var local := body.global_transform.basis.inverse() * d.normalized()
	body.controls.move = Vector2(local.x, local.z).normalized()
	_wants_move = true


## Turn toward a world point, level. A zero point means no facing was given.
func _face_point(point: Vector3, delta: float) -> void:
	if point == Vector3.ZERO:
		_turn_to(body.global_rotation.y, 0.0, delta)
		return
	var d := point - body.global_position
	_turn_to(atan2(-d.x, -d.z), 0.0, delta)


# --- Cover-to-cover hops ---

## Where to walk to reach `goal` now. For a goal HOP_GOAL_MIN..HOP_RANGE away, with an enemy known
## or cover around the goal, it returns the next cover point toward it (HOP_MIN..HOP_MAX metres
## ahead), and after arriving the bot pauses there (_hop_holding = true, returns `goal`) before the
## next hop. Anything else, or no cover found, returns `goal` itself: far travel stays a straight
## run, and so does a bot with no cover to hop to. Searches use the shared per-tick quota.
func _hop_toward(goal: Vector3, delta: float) -> Vector3:
	_hop_holding = false
	if _clock - _hop_last_call > 0.5:
		_hop_point = Vector3.INF  # Not hopping for a while: forget the old point
		_hop_pause = 0.0
	_hop_last_call = _clock
	var flat := _flat_distance(goal)
	if flat < HOP_GOAL_MIN or flat > HOP_RANGE or not _hop_context(goal):
		_hop_point = Vector3.INF
		_hop_pause = 0.0
		return goal
	_hop_retry -= delta
	if _hop_pause > 0.0:
		_hop_pause -= delta
		_hop_holding = true
		return goal
	if _hop_point != Vector3.INF:
		_hop_travel += delta
		if _flat_distance(_hop_point) <= HOP_ARRIVE:
			_hop_point = Vector3.INF
			_hop_pause = rng.randf_range(HOP_PAUSE_MIN, HOP_PAUSE_MAX)
			_hop_holding = true
			return goal
		if _hop_travel < HOP_TIMEOUT:
			return _hop_point
		_hop_point = Vector3.INF
		_hop_retry = HOP_RETRY
	if _hop_retry > 0.0 or not CoverFinder.try_begin_search():
		return goal
	var from := _feet()
	var dir := Vector3(goal.x - from.x, 0.0, goal.z - from.z).normalized()
	var threat := goal + Vector3(0.0, CoverFinder.EYE_ABOVE_FEET, 0.0)
	var spot := CoverFinder.find_cover(body.get_world_3d(), from, threat, HOP_MAX, body.get_instance_id(), HOP_MIN, 1000.0, dir)
	if not spot.found:
		_hop_retry = HOP_RETRY
		return goal
	CoverFinder.claim(body.get_instance_id(), spot.point)
	_hop_point = spot.point
	_hop_travel = 0.0
	return _hop_point


## An enemy is known (a sighting, the squad's contact, or one within the squad's contact range)
## or the goal has a town's worth of cover around it.
func _hop_context(goal: Vector3) -> bool:
	if _los and target != null:
		return true
	if squad != null and squad.has_contact():
		return true
	if target != null and _flat_distance(target.global_position) <= BotSquad.CONTACT_RANGE:
		return true
	return _cluster_near(goal)


func _cluster_near(goal: Vector3) -> bool:
	var flat := Vector2(goal.x - _cluster_goal.x, goal.z - _cluster_goal.z).length() if _cluster_goal != Vector3.INF else INF
	if flat < 10.0 and _clock - _cluster_at < CLUSTER_REFRESH:
		return _cluster_ok
	_cluster_goal = goal
	_cluster_at = _clock
	var n := 0
	for node in body.get_tree().get_nodes_in_group(CoverFinder.GROUP):
		var obstacle := node as Node3D
		if obstacle != null and Vector2(obstacle.global_position.x - goal.x, obstacle.global_position.z - goal.z).length() <= CLUSTER_RADIUS:
			n += 1
			if n >= CLUSTER_MIN:
				break
	_cluster_ok = n >= CLUSTER_MIN
	return _cluster_ok


# --- Cover ---

func _feet() -> Vector3:
	return body.global_position - Vector3(0.0, CoverFinder.FEET_BELOW_ORIGIN, 0.0)


## Decides whether the bot is in cover mode this tick. Two ways in: suppressed with a known
## shooter (survive), or an enemy in range and cover within ENGAGE_COVER_DIST (fight from it:
## tethered, peeking in short bursts). A suppressed bot whose suppression fades while an enemy is
## still in range keeps its cover as an engaged one. Leaving: no enemy any more, or a bound order
## (the squad moves this bot), or MAX_PINNED of pure suppression with nobody to fight; a
## stalemate advances to the next cover instead (see _advance_cover).
func _update_cover(delta: float) -> void:
	_cover_cooldown = maxf(_cover_cooldown - delta, 0.0)
	_cover_retry -= delta
	var supp := body.suppression
	if supp == null:
		return
	var order := current_order()
	var bounding := order != null and order.kind == SquadOrder.Kind.BOUND
	if _cover_mode != CoverMode.NONE:
		_update_active_cover(delta, supp, bounding)
		return
	if not supp.suppressed:
		_cover_pinned = 0.0
	var from_supp := supp.suppressed and supp.has_threat()
	var from_engage := not from_supp and not supp.suppressed and _engage_wanted(bounding, false)
	if not (from_supp or from_engage):
		return
	if _cover_cooldown > 0.0 or _cover_retry > 0.0:
		return
	if not CoverFinder.try_begin_search():
		return  # No slot this tick: try again next tick
	_cover_retry = COVER_RETRY
	var world := body.get_world_3d()
	var threat := supp.threat_pos if from_supp else _aim_point(target)
	var spot: CoverFinder.Spot
	var hidden_here := supp.in_cover if from_supp else CoverFinder.is_covered(world, _feet(), threat, CoverFinder.MAX_GAP)
	if hidden_here:
		spot = _spot_here(world, threat)  # Already hidden where it stands
	else:
		var reach := COVER_SEARCH_DIST if from_supp else ENGAGE_COVER_DIST
		spot = CoverFinder.find_cover(world, _feet(), threat, reach, body.get_instance_id())
	if not spot.found:
		return
	_release_squad_claim()
	_take_spot(spot, threat, not from_supp)


func _spot_here(world: World3D, threat: Vector3) -> CoverFinder.Spot:
	var spot := CoverFinder.Spot.new()
	spot.found = true
	spot.point = _feet()
	spot.threat = threat
	var peek := CoverFinder.find_peek(world, spot.point, threat)
	spot.peek = peek.peek
	spot.has_peek = peek.has_peek
	return spot


func _take_spot(spot: CoverFinder.Spot, threat: Vector3, engage: bool) -> void:
	CoverFinder.claim(body.get_instance_id(), spot.point)
	_cover = spot
	_cover_threat = threat
	_cover_arrived = false
	_cover_mode = CoverMode.HIDE
	_cover_engage = engage
	_cover_engaged_for = 0.0
	_cover_travel = 0.0
	_hop_point = Vector3.INF
	_hop_pause = 0.0


## True when there is an enemy to fight from cover: a living target within engage_range (plus
## the hysteresis once engaged) that the bot saw lately (not needed once engaged: hidden bots
## cannot see), no bound order, and, to start, the enemy is not already in the bot's face.
func _engage_wanted(bounding: bool, active: bool) -> bool:
	if bounding or target == null or _target_p == null:
		return false
	var d := _flat_distance(target.global_position)
	if active:
		return d <= engage_range + ENGAGE_HYSTERESIS
	return d <= engage_range and d >= ENGAGE_MIN_DIST and (_los or _los_lost_for < ENGAGE_MEMORY)


func _update_active_cover(delta: float, supp: Suppression, bounding: bool) -> void:
	_cover_pinned += delta
	_cover_engaged_for += delta
	if not _cover_arrived:
		_cover_travel += delta
		if _cover_travel >= COVER_TRAVEL_TIMEOUT:
			_exit_cover(true)  # Cannot get there: fight the old way for a while
			return
	if not _cover_engage:
		if not supp.suppressed:
			if _engage_wanted(bounding, false):
				_become_engaged()  # Suppression faded with the enemy still there: stay in cover
			else:
				_exit_cover(false)
		elif _cover_pinned >= MAX_PINNED:
			if _engage_wanted(bounding, false):
				_become_engaged()  # Stay and fight rather than run out into the open
			else:
				_exit_cover(true)
		elif supp.has_threat() and supp.threat_pos.distance_to(_cover_threat) > THREAT_MOVED:
			CoverFinder.release(body.get_instance_id())
			_cover = null
			_cover_mode = CoverMode.NONE
			_cover_retry = 0.0
		return
	if not _engage_wanted(bounding, true):
		_exit_cover(false)
		return
	if _cover_engaged_for >= STALEMATE and supp.since_stimulus >= STALEMATE:
		_advance_cover()
		return
	var threat := _aim_point(target)
	if threat.distance_to(_cover_threat) > THREAT_MOVED:
		_refresh_cover(threat)


func _become_engaged() -> void:
	_cover_engage = true
	_cover_engaged_for = 0.0
	_cover_pinned = 0.0


## The enemy has moved a long way: keep this cover if it still hides the bot from there, else
## look for another within reach, else stay and re-aim the peek (never run out into the open).
func _refresh_cover(threat: Vector3) -> void:
	if not CoverFinder.try_begin_search():
		return
	var world := body.get_world_3d()
	var id := body.get_instance_id()
	if _cover != null and CoverFinder.is_covered(world, _cover.point, threat, CoverFinder.MAX_GAP):
		var peek := CoverFinder.find_peek(world, _cover.point, threat)
		_cover.peek = peek.peek
		_cover.has_peek = peek.has_peek
		_cover_threat = threat
		return
	var spot := CoverFinder.find_cover(world, _cover.point if _cover != null else _feet(), threat, ENGAGE_COVER_DIST, id)
	if spot.found:
		_take_spot(spot, threat, true)
		_cover_engaged_for = 0.0
		return
	_cover_threat = threat
	if _cover != null:
		var peek := CoverFinder.find_peek(world, _cover.point, threat)
		_cover.peek = peek.peek
		_cover.has_peek = peek.has_peek


## A long stalemate (STALEMATE seconds, nobody shooting at this bot): move to the next cover
## nearer the enemy. With none to go to, give up the tether for COVER_COOLDOWN (the old charge).
func _advance_cover() -> void:
	if not CoverFinder.try_begin_search():
		return
	var world := body.get_world_3d()
	var threat := _aim_point(target)
	var from := _feet()
	var dir := Vector3(threat.x - from.x, 0.0, threat.z - from.z)
	if dir.length_squared() < 0.0001:
		_exit_cover(true)
		return
	var spot := CoverFinder.find_cover(world, from, threat, STALE_HOP_MAX, body.get_instance_id(), STALE_HOP_MIN, 1000.0, dir.normalized())
	if spot.found:
		_take_spot(spot, threat, true)
	else:
		_exit_cover(true)


func _exit_cover(with_cooldown: bool) -> void:
	CoverFinder.release(body.get_instance_id())
	_cover = null
	_cover_mode = CoverMode.NONE
	_cover_arrived = false
	_cover_pinned = 0.0
	_cover_engage = false
	_cover_travel = 0.0
	if with_cooldown:
		_cover_cooldown = COVER_COOLDOWN


## Sprint to the spot, then hold facing the threat until the hide timer runs out; then peek.
func _think_take_cover(delta: float) -> void:
	if _cover == null:
		return
	if not _cover_arrived:
		var left := _flat_distance(_cover.point)
		if left > COVER_ARRIVE:
			if left > STRAFE_RANGE:
				_walk_toward(_cover.point, delta, 1)
			else:
				_strafe_toward(_cover.point, _cover_threat, delta)
			return
		_cover_arrived = true
		_cover_travel = 0.0
		if _cover_engage:
			_hide_left = minf(rng.randf_range(ENGAGE_HIDE_MIN, ENGAGE_HIDE_MAX) * (1.0 + 2.0 * suppression_value()), MAX_HIDE)
		else:
			_hide_left = minf(rng.randf_range(PEEK_MIN, PEEK_MAX) * (1.0 + suppression_value()), MAX_HIDE)
	body.controls.crouch = true
	if _flat_distance(_cover.point) > COVER_SETTLE:
		_strafe_toward(_cover.point, _cover_threat, delta)  # Settle onto the spot itself
	else:
		_face_point(_cover_threat, delta)
	_hide_left -= delta
	if _hide_left <= 0.0:
		_cover_mode = CoverMode.PEEKING
		_peek_left = ENGAGE_PEEK_TIME if _cover_engage else PEEK_TIME
		_peek_fired = 0
		state = State.PEEK


## Step out to the peek point and fire one reduced burst at what is seen, or at the threat. With
## no peek point it fires a short blind burst, if there is room ahead. Then back to cover.
func _think_peek(delta: float) -> void:
	if _cover == null:
		return
	_peek_left -= delta
	var burst_done := _cover_engage and _peek_fired > 0 and _burst_left == 0
	if _peek_left <= 0.0 or burst_done:
		_cover_mode = CoverMode.HIDE
		_cover_arrived = false
		_cover_travel = 0.0
		state = State.TAKE_COVER
		return
	_reaction_left = minf(_reaction_left, PEEK_REACTION)
	var seen := target != null and _los and _flat_distance(target.global_position) <= engage_range
	var aim_point := _aim_point(target) if seen else _cover_threat
	if _cover.has_peek:
		if _flat_distance(_cover.peek) > PEEK_ARRIVE:
			_strafe_toward(_cover.peek, _cover_threat, delta)
			return
		_try_fire(delta, _aim_at(aim_point, delta, _offset))
		return
	if _ray_clear(aim_point, BLIND_CLEAR):
		_try_fire(delta, _aim_at(aim_point, delta, _offset * BLIND_CONE_SCALE), 1.0, 2)
	else:
		_face_point(_cover_threat, delta)
