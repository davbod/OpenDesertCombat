## BotCrew — a bot-crewed tank, APC or utility vehicle. One RefCounted per vehicle; BotDirector
## makes it when a bot deploys at a free friendly vehicle (see BotDirector._try_crew) and ticks
## it every physics frame. The seats are the vehicles' own API (occupy / enter_vehicle, leave /
## exit_vehicle, drive, aim_at, fire_cannon), so there is no bot-only vehicle code.
##
## Tank: the bot drives toward its team's objective (the nearest flag it doesn't own, else the
## nearest living enemy) and stops at stand-off range; after a while with nothing in sight it
## closes into the flag zone, where its crew counts for the capture. Driving or holding, the gun
## engages the nearest enemy it can see: AP at vehicles, HE at soldiers (never HE with a
## teammate within the blast), with an aim error rolled per shot. Out of shells, it goes back to
## the nearest friendly zone and waits there until it has refilled some.
## APC: a driver and, when a second bot deploys while it waits at home (up to GUNNER_WAIT), a
## gunner. With a gunner it holds 70 to 90 m out and the gun engages what it sees (aim_at,
## is_aimed, fire_gun); with none it drives to that range and everyone gets out.
## Tank roof gun: a bot that deploys while its team has no free vehicle can take an empty roof
## seat of a crewed tank near one of its spawns (at base, or refilling at a flag). It swings the
## 12.7 mm onto the nearest soldier or utility vehicle it can see within ROOF_ENGAGE_RANGE (never
## armour, which a machine gun can't hurt), at ROOF_SLEW_DEG a second with an aim error rolled
## once a second, and fires while it is on. If it dies the tank fights on without it.
## Utility vehicle: the bot drives to the flag and gets out there, as infantry again.
## Ends when the vehicle is wrecked, the crew is dead or gone, the driver gives up (stuck,
## flipped, out of time: everyone gets out), or the round ends.

class_name BotCrew
extends RefCounted

enum Phase { WAITING, DRIVING, HOLDING, REFILLING, DONE }

const THINK_INTERVAL: float = 0.25
const REPLAN_INTERVAL: float = 1.0
const REPLAN_MOVE: float = 30.0  ## m the objective must move before the driver is re-aimed
const TANK_STANDOFF_MIN: float = 100.0  ## m short of the objective a tank stops (seeded roll)
const TANK_STANDOFF_MAX: float = 130.0
const TANK_CLOSE_IN: float = 8.0  ## m from the flag once it closes in (inside the zone)
const CLOSE_IN_AFTER: float = 12.0  ## s holding with nothing in sight before it closes in
const CAR_STOP: float = 12.0  ## m from the flag a utility vehicle stops and its crew gets out
const APC_STANDOFF_MIN: float = 70.0  ## m short of the objective an APC stops
const APC_STANDOFF_MAX: float = 90.0
const APC_ENGAGE_RANGE: float = 300.0
const APC_AIM_TOLERANCE: float = 0.03  ## rad
const APC_AIM_ERROR_DEG: float = 0.8  ## Half-angle, rolled once a second (bursts)
const GUNNER_WAIT: float = 10.0  ## s an APC waits at home for a gunner before it sets off
const ROOF_ENGAGE_RANGE: float = 250.0  ## m: what a bot on the tank's roof gun takes on
const ROOF_SLEW_DEG: float = 90.0  ## deg/s the roof gunner swings the gun
const ROOF_AIM_TOLERANCE: float = 0.04  ## rad: close enough to fire
const ROOF_AIM_ERROR_DEG: float = 1.2  ## Half-angle, rolled once a second
const ENGAGE_RANGE: float = 450.0  ## m: what the tank's gun takes on
const SIGHT_MASK: int = 1  ## World: line of sight
const AIM_ERROR_DEG: float = 0.35  ## Half-angle of the per-shot aim error
const AIM_TOLERANCE: float = 0.008  ## rad: close enough to fire
const HE_TEAMMATE_GAP: float = 6.0  ## No HE with a teammate this close to the aim point
const REFILL_RESUME: int = 8  ## Shells of each kind before a refilling tank goes back out
const REFILL_STOP: float = 6.0  ## m from the friendly zone's centre
const CHEST: float = 1.0
const VEHICLE_AIM_HEIGHT: float = 1.0
const DRIVE_SPEED: float = 6.0  ## m/s assumed for the trip's time cap (distance / speed + slack)
const TIME_SLACK: float = 40.0

var vehicle: RigidBody3D = null
var team: int = Teams.NONE
var crew: Array[PlayerController] = []
var phase: Phase = Phase.DRIVING
var objective: Vector3 = Vector3.ZERO
var has_objective: bool = false
var objective_flag: CapturePoint = null  ## The flag aimed at, if the objective is one
var driver: BotDriver = null
var end_reason: String = ""
var target: Node3D = null  ## What the gun is on (tests read it)
var shots_fired: int = 0
var roof_target: Node3D = null  ## What the roof gunner is on (tests read it)
var roof_shots: int = 0

var _match: MatchManager = null
var _rng := RandomNumberGenerator.new()
var _think_left: float = 0.0
var _replan_left: float = 0.0
var _quiet_for: float = 0.0  ## s holding with nothing in sight
var _closing_in: bool = false
var _aim_error: Vector3 = Vector3.ZERO  ## Offset at the target for the next shot, m per m of range
var _standoff: float = TANK_STANDOFF_MIN
var _wait_left: float = GUNNER_WAIT
var _error_left: float = 0.0  ## s until an APC gunner's aim error is rolled again
var _roof_error := Vector2.ZERO  ## Yaw and pitch offsets of the roof gunner's aim, rad
var _roof_error_left: float = 0.0
var _roof_think_left: float = 0.0


func _init(for_vehicle: RigidBody3D = null, crew_team: int = Teams.NONE, match_mgr: MatchManager = null,
		seed_value: int = 0) -> void:
	vehicle = for_vehicle
	team = crew_team
	_match = match_mgr
	_rng.seed = seed_value if seed_value != 0 else randi()
	if vehicle is ApcController:
		_standoff = _rng.randf_range(APC_STANDOFF_MIN, APC_STANDOFF_MAX)
		phase = Phase.WAITING
	else:
		_standoff = _rng.randf_range(TANK_STANDOFF_MIN, TANK_STANDOFF_MAX)
	_roll_aim_error()


## A vehicle a crew can take: tanks, APCs and utility vehicles.
static func is_crewable(node: Node) -> bool:
	return node is TankController or node is ApcController or node is HumveeController


## Intact, nobody aboard.
static func is_free(node: Node) -> bool:
	if not is_crewable(node) or not is_instance_valid(node) or not (node as Node).is_inside_tree():
		return false
	if node is TankController:
		var t := node as TankController
		return not t.is_wrecked() and t.crew_count() == 0
	if node is ApcController:
		var a := node as ApcController
		return not a.is_wrecked() and a.crew_count() == 0
	var hc := (node as Node).find_child("HealthComponent", true, false) as HealthComponent
	return not (node as HumveeController).is_occupied and (hc == null or not hc.is_dead())


func is_tank() -> bool:
	return vehicle is TankController


func is_apc() -> bool:
	return vehicle is ApcController


## An APC still at home waiting for its gunner: a deploying bot can take the seat.
func wants_gunner() -> bool:
	return phase == Phase.WAITING and is_apc() and (vehicle as ApcController).occupants[ApcController.SEAT_GUNNER] == null


## A crewed tank with nobody on the roof gun: a deploying bot can take it (the director checks
## the tank is near one of the team's spawns).
func wants_roof_gunner() -> bool:
	return phase != Phase.DONE and is_tank() and not crew.is_empty() \
			and (vehicle as TankController).occupants[TankController.SEAT_ROOF] == null


func _has_roof_gunner() -> bool:
	if not is_tank():
		return false
	var g: Variant = (vehicle as TankController).occupants[TankController.SEAT_ROOF]
	return g != null and g is PlayerController and (g as PlayerController).crew_of == self


func _has_gunner() -> bool:
	if not is_apc():
		return false
	var g: Variant = (vehicle as ApcController).occupants[ApcController.SEAT_GUNNER]
	return g != null and g is PlayerController and (g as PlayerController).crew_of == self


func is_done() -> bool:
	return phase == Phase.DONE


## Seats `bot` (the driver's seat first). False when the vehicle refuses.
func add(bot: PlayerController) -> bool:
	if phase == Phase.DONE or bot == null or not bot.board_vehicle(vehicle, _seat_for_next()):
		return false
	crew.append(bot)
	bot.crew_of = self
	_sync_bodies()
	return true


## The driver's seat first; then an APC's gunner seat or a tank's roof gun.
func _seat_for_next() -> int:
	if is_apc():
		var apc := vehicle as ApcController
		if apc.occupants[ApcController.SEAT_DRIVER] == null:
			return ApcController.SEAT_DRIVER
		return ApcController.SEAT_GUNNER
	if is_tank():
		var tank := vehicle as TankController
		return TankController.SEAT_DRIVER if tank.occupants[TankController.SEAT_DRIVER] == null else TankController.SEAT_ROOF
	return -1


func tick(delta: float) -> void:
	if phase == Phase.DONE:
		return
	if not _vehicle_ok():
		_finish("wrecked")
		return
	_prune()
	if crew.is_empty():
		_stop_vehicle()
		_finish("empty")
		return
	_sync_bodies()
	_replan_left -= delta
	if _replan_left <= 0.0:
		_replan_left = REPLAN_INTERVAL
		_replan()
	match phase:
		Phase.WAITING:
			_stop_vehicle()
			_wait_left -= delta
			if _wait_left <= 0.0 or not wants_gunner():
				phase = Phase.DRIVING
		Phase.DRIVING:
			_tick_driving(delta)
		Phase.HOLDING:
			_tick_holding(delta)
		Phase.REFILLING:
			_tick_refilling(delta)
	if phase == Phase.DONE:
		return
	if is_tank():
		_think_left -= delta
		if _think_left <= 0.0:
			_think_left = THINK_INTERVAL
			_gunnery()
		_fire_if_aimed()
		if _has_roof_gunner():
			_roof_gunnery(delta)
	elif _has_gunner():
		_think_left -= delta
		if _think_left <= 0.0:
			_think_left = THINK_INTERVAL
			_apc_gunnery()
		var apc := vehicle as ApcController
		if target != null and is_instance_valid(target) and apc.is_aimed(APC_AIM_TOLERANCE) and apc.fire_gun():
			shots_fired += 1


## Everyone out where they are (round end, director switched off).
func end_round() -> void:
	if phase != Phase.DONE:
		_dismount("round")


# --- Phases ---

func _tick_driving(delta: float) -> void:
	if driver == null:
		if not has_objective:
			_stop_vehicle()
			return
		_start_driving(_stop_for_phase())
	driver.tick(delta)
	match driver.status:
		BotDriver.Status.ARRIVED:
			driver = null
			if not is_tank() and not _has_gunner():
				_dismount("arrived")  # A car, or an APC with nobody on the gun: everyone out
				return
			phase = Phase.HOLDING
			_quiet_for = 0.0
		BotDriver.Status.GAVE_UP:
			_dismount("gave_up:" + driver.give_up_reason)


func _tick_holding(delta: float) -> void:
	_stop_vehicle()
	if is_apc() and not _has_gunner():
		_dismount("gunner_lost")  # Nobody left on the gun: everyone out to fight on foot
		return
	_quiet_for = 0.0 if target != null else _quiet_for + delta
	# Nothing to shoot for a while: close into the flag, where the crew counts for the capture
	if not _closing_in and objective_flag != null and _quiet_for >= CLOSE_IN_AFTER:
		_closing_in = true
		phase = Phase.DRIVING
		_start_driving(TANK_CLOSE_IN)


func _tick_refilling(delta: float) -> void:
	var tank := vehicle as TankController
	if driver != null:
		driver.tick(delta)
		if driver.status == BotDriver.Status.GAVE_UP:
			_dismount("gave_up:" + driver.give_up_reason)
			return
		if driver.status == BotDriver.Status.ARRIVED:
			driver = null
	else:
		_stop_vehicle()
	if tank.shells_left(TankController.Shell.HE) >= REFILL_RESUME and tank.shells_left(TankController.Shell.AP) >= REFILL_RESUME:
		# Back out: pick the objective afresh on the next tick
		phase = Phase.DRIVING
		driver = null
		_closing_in = false
		has_objective = false
		_replan_left = 0.0


func _start_driving(stop: float) -> void:
	var dist := Vector2(objective.x - vehicle.global_position.x, objective.z - vehicle.global_position.z).length()
	driver = BotDriver.new(vehicle, objective, stop, dist / DRIVE_SPEED + TIME_SLACK)


func _stop_for_phase() -> float:
	if _closing_in:
		return TANK_CLOSE_IN
	if is_tank() or is_apc():
		return _standoff
	return CAR_STOP


# --- Objective ---

func _replan() -> void:
	if phase == Phase.REFILLING or phase == Phase.WAITING:
		if phase == Phase.WAITING:
			_pick_objective()
		return
	if is_tank() and _out_of_shells():
		_go_refill()
		return
	var before := objective
	var had := has_objective
	_pick_objective()
	if not has_objective:
		return
	if not had or before.distance_to(objective) > REPLAN_MOVE:
		# A new objective (the flag was taken, or the enemy moved): drive again
		_closing_in = false
		if phase == Phase.HOLDING or driver == null:
			phase = Phase.DRIVING
			driver = null
		elif driver != null:
			driver.set_goal(objective)


func _pick_objective() -> void:
	var from := vehicle.global_position
	var best := INF
	has_objective = false
	objective_flag = null
	for node in vehicle.get_tree().get_nodes_in_group(CapturePoint.GROUP):
		var point := node as CapturePoint
		if point == null or not point.capturable or point.owning_team == team:
			continue
		var d := from.distance_squared_to(point.global_position)
		if d < best:
			best = d
			objective = point.global_position
			objective_flag = point
			has_objective = true
	if has_objective or _match == null or not is_instance_valid(_match):
		return
	for p in _match.get_participants():
		if not p.alive or p.team == team or p.team == Teams.NONE:
			continue
		var actor := p.actor
		if actor == null or not is_instance_valid(actor) or not actor.is_inside_tree():
			continue
		var d := from.distance_squared_to(actor.global_position)
		if d < best:
			best = d
			objective = actor.global_position
			has_objective = true


func _out_of_shells() -> bool:
	var tank := vehicle as TankController
	return tank.shells_left(TankController.Shell.HE) == 0 and tank.shells_left(TankController.Shell.AP) == 0


## Back to the nearest zone the team holds (a flag or the base) to take on shells.
func _go_refill() -> void:
	var best := INF
	var spot := Vector3.ZERO
	for node in vehicle.get_tree().get_nodes_in_group(CapturePoint.GROUP):
		var point := node as CapturePoint
		if point == null or point.owning_team != team:
			continue
		var d := vehicle.global_position.distance_squared_to(point.global_position)
		if d < best:
			best = d
			spot = point.global_position
	if best == INF:
		return
	phase = Phase.REFILLING
	objective = spot
	var dist := sqrt(best)
	driver = BotDriver.new(vehicle, spot, REFILL_STOP, dist / DRIVE_SPEED + TIME_SLACK)


# --- Gunnery (tank) ---

func _gunnery() -> void:
	var tank := vehicle as TankController
	target = _nearest_visible_enemy(tank.get_sight_origin(), ENGAGE_RANGE)
	if target == null:
		tank.clear_aim()
		return
	var is_vehicle := target is RigidBody3D  # Vehicles are rigid bodies, soldiers character bodies
	var want := TankController.Shell.AP if is_vehicle else TankController.Shell.HE
	if tank.shells_left(want) == 0:
		want = TankController.Shell.HE if want == TankController.Shell.AP else TankController.Shell.AP
	tank.select_shell(want)
	tank.aim_at(_aim_point_for(target))


## The APC gunner: the nearest enemy it can see within APC_ENGAGE_RANGE; the aim error is rolled
## once a second, so the gun walks its bursts.
func _apc_gunnery() -> void:
	var apc := vehicle as ApcController
	target = _nearest_visible_enemy(apc.muzzle.global_position, APC_ENGAGE_RANGE)
	if target == null:
		return
	_error_left -= THINK_INTERVAL
	if _error_left <= 0.0:
		_error_left = 1.0
		_roll_aim_error(APC_AIM_ERROR_DEG)
	apc.aim_at(_aim_point_for(target))


## The tank's roof gunner: picks the nearest soldier or utility vehicle in sight now and then,
## swings the gun toward it (slew-limited, with a wandering aim error) and fires while on it.
func _roof_gunnery(delta: float) -> void:
	var tank := vehicle as TankController
	if tank.roof_muzzle == null or tank.roof_yaw_pivot == null:
		return
	_roof_think_left -= delta
	if _roof_think_left <= 0.0:
		_roof_think_left = THINK_INTERVAL
		roof_target = _nearest_visible_enemy(tank.roof_muzzle.global_position, ROOF_ENGAGE_RANGE, true)
	if roof_target == null or not is_instance_valid(roof_target):
		roof_target = null
		return
	_roof_error_left -= delta
	if _roof_error_left <= 0.0:
		_roof_error_left = 1.0
		var e := deg_to_rad(ROOF_AIM_ERROR_DEG)
		_roof_error = Vector2(_rng.randf_range(-e, e), _rng.randf_range(-e, e))
	var dir := _aim_point_for(roof_target) - tank.roof_yaw_pivot.global_position
	var local := tank.turret_pivot.global_transform.basis.orthonormalized().inverse() * dir
	var want_yaw := atan2(-local.x, -local.z) + _roof_error.x
	var want_pitch := atan2(local.y, Vector2(local.x, local.z).length()) + _roof_error.y
	var step := deg_to_rad(ROOF_SLEW_DEG) * delta
	var yaw := tank.get_roof_yaw()
	var pitch := tank.get_roof_pitch()
	var yaw_gap := wrapf(want_yaw - yaw, -PI, PI)
	tank.set_roof_gun(yaw + clampf(yaw_gap, -step, step), pitch + clampf(want_pitch - pitch, -step, step))
	var on := absf(wrapf(want_yaw - tank.get_roof_yaw(), -PI, PI)) <= ROOF_AIM_TOLERANCE \
			and absf(want_pitch - tank.get_roof_pitch()) <= ROOF_AIM_TOLERANCE
	if on and tank.fire_roof_gun():
		roof_shots += 1


func _fire_if_aimed() -> void:
	var tank := vehicle as TankController
	if target == null or not is_instance_valid(target) or not tank.is_aimed(AIM_TOLERANCE):
		return
	if tank.shell == TankController.Shell.HE and _teammate_near(tank.get_aim_point()):
		return
	if tank.fire_cannon():
		shots_fired += 1
		_roll_aim_error()
		tank.aim_at(_aim_point_for(target))


func _aim_point_for(body: Node3D) -> Vector3:
	var height := VEHICLE_AIM_HEIGHT if body is RigidBody3D else CHEST
	var point := body.global_position + Vector3.UP * height
	var dist := vehicle.global_position.distance_to(point)
	return point + _aim_error * dist


func _roll_aim_error(degrees: float = AIM_ERROR_DEG) -> void:
	var spread := tan(deg_to_rad(degrees))
	var r := spread * sqrt(_rng.randf())
	var a := _rng.randf_range(0.0, TAU)
	_aim_error = Vector3(cos(a) * r, sin(a) * r * 0.5, sin(a) * r)


## The nearest living enemy (a soldier, or the vehicle carrying one) within `reach` of `eye`
## that the gunner can see from there (nothing solid and no thick fog in between). With
## `soft_only`, soldiers and utility vehicles only (no armour).
func _nearest_visible_enemy(eye: Vector3, reach: float, soft_only: bool = false) -> Node3D:
	if _match == null or not is_instance_valid(_match):
		return null
	var space := vehicle.get_world_3d().direct_space_state
	var best: Node3D = null
	var best_d := reach
	for p in _match.get_participants():
		if not p.alive or p.team == team or p.team == Teams.NONE:
			continue
		var actor := p.actor
		if actor == null or not is_instance_valid(actor) or not actor.is_inside_tree():
			continue
		var body: Node3D = actor
		if actor is PlayerController:
			body = (actor as PlayerController).get_presence_body()
		if soft_only and body is RigidBody3D and not (body is HumveeController):
			continue
		var aim := body.global_position + Vector3.UP * (VEHICLE_AIM_HEIGHT if body is RigidBody3D else CHEST)
		var d := eye.distance_to(aim)
		if d >= best_d or FogBanks.blocks_sight(vehicle, eye, aim):
			continue
		var q := PhysicsRayQueryParameters3D.create(eye, aim, SIGHT_MASK)
		q.exclude = [vehicle.get_rid()]
		if space.intersect_ray(q).is_empty():
			best_d = d
			best = body
	return best


func _teammate_near(point: Vector3) -> bool:
	if _match == null or not is_instance_valid(_match):
		return false
	for p in _match.get_participants():
		if not p.alive or p.team != team:
			continue
		var actor := p.actor
		if actor == null or not is_instance_valid(actor) or not actor.is_inside_tree():
			continue
		if actor is PlayerController and (actor as PlayerController).current_vehicle == vehicle:
			continue
		if actor.global_position.distance_to(point) <= HE_TEAMMATE_GAP:
			return true
	return false


# --- Crew ---

func _vehicle_ok() -> bool:
	if vehicle == null or not is_instance_valid(vehicle) or not vehicle.is_inside_tree():
		return false
	if vehicle is TankController and (vehicle as TankController).is_wrecked():
		return false
	var hc := vehicle.find_child("HealthComponent", true, false) as HealthComponent
	return hc == null or not hc.is_dead()


func _prune() -> void:
	var keep: Array[PlayerController] = []
	for bot in crew:
		if bot != null and is_instance_valid(bot) and bot.is_alive() and bot.is_in_vehicle and bot.current_vehicle == vehicle:
			keep.append(bot)
		elif bot != null and is_instance_valid(bot) and bot.crew_of == self:
			bot.crew_of = null
	crew = keep


## Bodies ride at the vehicle's position: capture points and the enemy see them there.
func _sync_bodies() -> void:
	for bot in crew:
		bot.global_position = vehicle.global_position + Vector3.UP * BotTransport.RIDE_HEIGHT
		bot.velocity = Vector3.ZERO


func _stop_vehicle() -> void:
	if vehicle != null and is_instance_valid(vehicle) and vehicle.has_method("drive"):
		vehicle.call("drive", 0.0, 0.0, 1.0)


## Everyone out on a ring beside the vehicle, facing the objective; then the crew is over.
func _dismount(reason: String) -> void:
	_stop_vehicle()
	if vehicle is TankController:
		(vehicle as TankController).clear_aim()
	var base := vehicle.global_position
	var face := objective if has_objective else base - vehicle.global_transform.basis.z * 10.0
	var dir := Vector3(face.x - base.x, 0.0, face.z - base.z)
	if dir.length_squared() < 0.01:
		dir = -vehicle.global_transform.basis.z
		dir.y = 0.0
	dir = dir.normalized()
	var yaw := atan2(-dir.x, -dir.z)
	var out := crew.duplicate()
	for i in range(out.size()):
		var bot: PlayerController = out[i]
		var angle := PI * 0.5 + (float(i) - float(out.size() - 1) * 0.5) * BotTransport.DISMOUNT_SPREAD
		bot.dismount_to(_safe_spot(base, dir.rotated(Vector3.UP, angle)), yaw)
		var brain := bot.get_brain()
		if brain != null:
			brain.reset()
	_finish(reason)


## A standing spot DISMOUNT_RADIUS from `base` along `dir`, pulled in if a wall is in the way,
## dropped onto the ground (as BotTransport does it).
func _safe_spot(base: Vector3, dir: Vector3) -> Vector3:
	var space := vehicle.get_world_3d().direct_space_state
	var reach := BotTransport.DISMOUNT_RADIUS
	var from := base + Vector3.UP * 1.5
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * (reach + 1.0), BotTransport.WORLD_MASK)
	q.exclude = [vehicle.get_rid()]
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		reach = maxf(2.5, from.distance_to(hit["position"] as Vector3) - 1.2)
	var spot := base + dir * reach
	var down := PhysicsRayQueryParameters3D.create(spot + Vector3.UP * 8.0, spot + Vector3.DOWN * 20.0, BotTransport.WORLD_MASK)
	down.exclude = [vehicle.get_rid()]
	var ground := space.intersect_ray(down)
	spot.y = (ground["position"] as Vector3).y + BotTransport.FEET_BELOW_ORIGIN + 0.05 if not ground.is_empty() else base.y
	return spot


func _finish(reason: String) -> void:
	if phase == Phase.DONE:
		return
	end_reason = reason
	phase = Phase.DONE
	driver = null
	target = null
	for bot in crew:
		if bot != null and is_instance_valid(bot) and bot.crew_of == self:
			bot.crew_of = null
	crew.clear()
