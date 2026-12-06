## BotTransport — one APC trip of one bot squad: board, ride, dismount.
##
## BotDirector plans a trip with try_plan() when a squad's objective is far (> FAR_OBJECTIVE) and
## a friendly APC (own team, not wrecked, nobody human aboard, a free driver seat and passenger,
## not claimed by another squad's trip) stands within APC_RANGE of the leader or of the team spawn
## the leader is at. Then, ticked by the director every physics frame:
##   BOARDING   the squad's orders (BotSquad.think -> adjust_orders) send the chosen members to the
##              APC at a sprint; each one within BOARD_RADIUS takes a seat through the seat API: the
##              driver's seat for the leader (else the first to arrive once the leader has had
##              DRIVER_WAIT seconds), then passenger seats, the gunner's seat last. When everyone
##              aboard has boarded, or BOARD_TIMEOUT passes, the ride starts when two are aboard;
##              the rest go on foot. Contact or fire while boarding cancels the trip.
##   RIDING     a BotDriver drives to within 70-90 m of the objective. Bodies are held at the
##              vehicle's position (the brains do not run). A dead driver's seat goes to the next
##              rider. Contact (an occupant suppressed, a known enemy within THREAT_RANGE, the
##              APC taking damage), arrival or giving up ends the ride with a dismount.
##   HUMAN_RIDE a person took the driver's seat: the bots stay as passengers and are let out
##              once the vehicle stands still or the person leaves the seat.
##   DONE       dismounted (or the APC was destroyed: ApcController kills whoever is aboard).
## A dismount puts everyone on the far side of the APC from the threat (else the objective),
## facing it, and a threat is reported to the squad so it goes straight to fire and manoeuvre.
class_name BotTransport
extends RefCounted

enum Phase { BOARDING, RIDING, HUMAN_RIDE, DONE }

const FAR_OBJECTIVE: float = 220.0
const OBJECTIVE_SHIFT: float = 30.0  ## The squad's objective moved this far: the APC follows it
const APC_RANGE: float = 70.0
const SPAWN_RADIUS: float = 15.0  ## Beyond a spawn's own spread: still counts as standing at it
const MIN_RIDERS: int = 2
const MIN_FREE_SEATS: int = 2
const BOARD_RADIUS: float = 6.0
const BOARD_HEIGHT: float = 4.0
const BOARD_TIMEOUT: float = 25.0
const DRIVER_WAIT: float = 10.0
const STOP_MIN: float = 70.0
const STOP_MAX: float = 90.0
const THREAT_RANGE: float = 120.0
const SUPPRESSION_TRIGGER: float = 0.35  ## Suppression value in any occupant that ends the ride
const THINK_INTERVAL: float = 0.2
const CAP_SPEED: float = 6.0  ## The trip may take as long as covering the distance at this speed ...
const CAP_EXTRA: float = 30.0  ## ... plus this
const DISMOUNT_RADIUS: float = 5.5
const DISMOUNT_SPREAD: float = 0.7  ## rad between neighbours on the ring
const SIGHT_HEIGHT: float = 2.2
const CHEST: float = 1.0
const WORLD_MASK: int = 1
const FEET_BELOW_ORIGIN: float = 0.9
const RIDE_HEIGHT: float = 1.0  ## Where a rider's body is held above the APC's origin
const STILL_SPEED: float = 1.0
const STILL_TIME: float = 4.0  ## HUMAN_RIDE: standing this long lets the bots out
const HEALTH_EPSILON: float = 0.01
const COOLDOWN_DONE: float = 20.0  ## Squad clock seconds before it may plan another trip
const COOLDOWN_CONTACT: float = 30.0

var phase: Phase = Phase.BOARDING
var apc: ApcController = null
var objective: Vector3 = Vector3.ZERO
var driver: BotDriver = null
var end_reason: String = ""  ## Why it ended: "arrived", "contact", "time", "stuck", "destroyed", ...
var elapsed: float = 0.0
var trip_time_scale: float = 1.0  ## Tests shorten the travel-time cap with this

var _squad_ref: WeakRef = null
var _match: MatchManager = null
var _leader: PlayerController = null
var _boarders: Array = []  ## PlayerController: who is meant to ride (some may be freed)
var _aboard: Array = []  ## PlayerController: who boarded (and may have since died)
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _think_left: float = 0.0
var _last_health: float = 0.0
var _hc: HealthComponent = null
var _still_for: float = 0.0
var _phase_time: float = 0.0
var _threat_pos: Vector3 = Vector3.ZERO
var _threat_node: Node3D = null
var _has_threat: bool = false


func _init(for_squad: BotSquad = null, vehicle: ApcController = null, chosen: Array = [], goal: Vector3 = Vector3.ZERO) -> void:
	_squad_ref = weakref(for_squad) if for_squad != null else null
	apc = vehicle
	_boarders = chosen.duplicate()
	objective = goal
	if for_squad != null:
		_match = for_squad.match_manager
		_rng.seed = for_squad.rng.randi()
		_leader = for_squad.leader()
	if apc != null:
		_hc = apc.find_child("HealthComponent", true, false) as HealthComponent
		_last_health = _hc.current_health if _hc else 0.0


# --- Planning (static: the director asks every squad now and then) ---

## A trip for `squad`, or null: it is moving, far from its objective, calm, has two or more
## members, and a friendly APC is at hand that no other trip has claimed (`claimed`: APC instance
## ids). `trip_scale` multiplies the travel-time cap.
static func try_plan(squad: BotSquad, claimed: Dictionary, trip_scale: float = 1.0) -> BotTransport:
	if squad.mode != BotSquad.Mode.MOVE or not squad.has_objective:
		return null
	var alive := squad.living()
	if alive.size() < MIN_RIDERS:
		return null
	var lead := squad.leader()
	if lead == null or lead.is_in_vehicle:
		return null
	if _flat(lead.global_position, squad.objective) <= FAR_OBJECTIVE:
		return null
	for m in alive:
		if m.suppression != null and m.suppression.suppressed:
			return null
	var vehicle := find_apc(squad, lead, claimed)
	if vehicle == null:
		return null
	var seats := vehicle.seat_count - vehicle.crew_count()
	var near: Array[PlayerController] = []
	for m in alive:
		if m == lead or (not m.is_in_vehicle and _flat(m.global_position, lead.global_position) <= BotSquad.FREE_DISTANCE):
			near.append(m)
	near.sort_custom(func(a: PlayerController, b: PlayerController) -> bool:
		if a == lead or b == lead:
			return a == lead
		return _flat(a.global_position, vehicle.global_position) < _flat(b.global_position, vehicle.global_position))
	var chosen: Array = []
	for m in near:
		if chosen.size() >= seats:
			break
		chosen.append(m)
	if chosen.size() < MIN_RIDERS:
		return null
	var t := BotTransport.new(squad, vehicle, chosen, squad.objective)
	t.trip_time_scale = trip_scale
	return t


## The nearest APC of the squad's team within APC_RANGE of the leader (or of the team spawn the
## leader stands at) that is intact, has no person aboard, has MIN_FREE_SEATS free (the driver's
## among them), and is not in `claimed`. Null when there is none.
static func find_apc(squad: BotSquad, lead: PlayerController, claimed: Dictionary) -> ApcController:
	var anchors: Array[Vector3] = [lead.global_position]
	if squad.match_manager != null and is_instance_valid(squad.match_manager):
		for spawn in squad.match_manager.get_spawn_points(squad.team):
			if _flat(lead.global_position, spawn.global_position) <= spawn.spread_radius + SPAWN_RADIUS:
				anchors.append(spawn.global_position)
	var best: ApcController = null
	var best_d := INF
	for node in lead.get_tree().get_nodes_in_group(ApcController.GROUP):
		var candidate := node as ApcController
		if candidate == null or not candidate.is_inside_tree() or claimed.has(candidate.get_instance_id()):
			continue
		if not is_available(candidate, squad.team):
			continue
		var d := INF
		for a in anchors:
			d = minf(d, _flat(a, candidate.global_position))
		if d <= APC_RANGE and d < best_d:
			best_d = d
			best = candidate
	return best


## Intact, owned by `team`, nobody human aboard, a free driver's seat and room for a passenger.
static func is_available(vehicle: ApcController, team: int) -> bool:
	if vehicle.owner_team != team or vehicle.is_wrecked():
		return false
	var hc := vehicle.find_child("HealthComponent", true, false) as HealthComponent
	if hc != null and hc.is_dead():
		return false
	for s in vehicle.occupants:
		if s != null and ApcController.is_human(s):
			return false
	if vehicle.occupants[ApcController.SEAT_DRIVER] != null:
		return false
	return vehicle.seat_count - vehicle.crew_count() >= MIN_FREE_SEATS


# --- State ---

func get_squad() -> BotSquad:
	return _squad_ref.get_ref() as BotSquad if _squad_ref != null else null


## RIDING or HUMAN_RIDE: the bodies are in the vehicle and the squad leaves them alone.
func is_riding() -> bool:
	return phase == Phase.RIDING or phase == Phase.HUMAN_RIDE


func is_done() -> bool:
	return phase == Phase.DONE


## The soldiers meant to ride this trip that are still alive and valid.
func boarders() -> Array[PlayerController]:
	return _valid(_boarders)


## The soldiers who boarded and are still seated in the APC.
func riders() -> Array[PlayerController]:
	var out: Array[PlayerController] = []
	for bot in _valid(_aboard):
		if bot.is_in_vehicle and bot.current_vehicle == apc:
			out.append(bot)
	return out


## Seconds the travel-time cap allows from the start of the ride.
func time_cap() -> float:
	return (_flat(apc.global_position, objective) / CAP_SPEED + CAP_EXTRA) * trip_time_scale


## BotSquad.think() hands over the orders it just made: boarders still on foot head for the APC.
func adjust_orders(orders: Dictionary) -> void:
	if phase != Phase.BOARDING or apc == null or not is_instance_valid(apc):
		return
	for bot in boarders():
		if bot.is_in_vehicle:
			continue
		var o := SquadOrder.new()
		o.kind = SquadOrder.Kind.MOVE
		o.move_to = apc.global_position
		o.sprint = true
		o.face = apc.global_position
		orders[bot.get_instance_id()] = o


## One physics tick.
func tick(delta: float) -> void:
	if phase == Phase.DONE:
		return
	elapsed += delta
	_phase_time += delta
	if apc == null or not is_instance_valid(apc) or not apc.is_inside_tree():
		_finish("apc_lost")
		return
	if apc.is_wrecked() or (_hc != null and _hc.is_dead()):
		_finish("destroyed")  # ApcController kills or throws out whoever is aboard
		return
	match phase:
		Phase.BOARDING:
			_tick_boarding()
		Phase.RIDING:
			_tick_riding(delta)
		Phase.HUMAN_RIDE:
			_tick_human_ride(delta)


## The round ended: everyone aboard gets out where they are.
func end_round() -> void:
	if phase == Phase.DONE:
		return
	if apc != null and is_instance_valid(apc) and not apc.is_wrecked():
		_dismount("round_over", Vector3.ZERO, false)
	else:
		_finish("round_over")


## Seconds of squad clock before the squad may plan again, by how this trip ended.
func cooldown() -> float:
	return COOLDOWN_CONTACT if end_reason == "contact" else COOLDOWN_DONE


# --- BOARDING ---

func _tick_boarding() -> void:
	var sq := get_squad()
	_prune_aboard()
	if _human_driver():
		_start_human_ride()
		return
	for bot in boarders():
		if bot.is_in_vehicle:
			continue
		if bot.suppression != null and bot.suppression.suppressed:
			_threat_from(bot)
			_dismount("contact", _threat_pos, _has_threat)
			return
		var near := _flat(bot.global_position, apc.global_position) <= BOARD_RADIUS \
				and absf(bot.global_position.y - apc.global_position.y) <= BOARD_HEIGHT
		if near:
			if not _try_board(bot):
				_boarders.erase(bot)  # Refused (full, taken): on foot
	if sq != null and sq.has_contact():
		var c := sq.nearest_contact(apc.global_position)
		if not c.is_empty():
			_threat_pos = c["pos"] as Vector3
			_threat_node = c["node"] as Node3D
			_has_threat = true
		_dismount("contact", _threat_pos, _has_threat)
		return
	var aboard := riders().size()
	var pending := false
	for bot in boarders():
		pending = pending or not bot.is_in_vehicle
	if pending and _phase_time < BOARD_TIMEOUT:
		return
	if aboard < MIN_RIDERS:
		_dismount("no_riders", Vector3.ZERO, false)
		return
	if not _ensure_driver():
		_dismount("no_driver", Vector3.ZERO, false)
		return
	_start_ride()  # Whoever did not make it goes on foot with the squad's own orders


func _try_board(bot: PlayerController) -> bool:
	var seat := _seat_for(bot)
	if seat < 0:
		return false
	return bot.board_vehicle(apc, seat) and _note_aboard(bot)


func _note_aboard(bot: PlayerController) -> bool:
	if not _aboard.has(bot):
		_aboard.append(bot)
	return true


## The seat `bot` should take: 0 for the leader (or the first to arrive once the leader has had
## DRIVER_WAIT seconds), then 2..5, then the gunner's 1. -1 when nothing is free. Never the
## driver's seat of a vehicle a person drives.
func _seat_for(bot: PlayerController) -> int:
	var driver_free := apc.occupants[ApcController.SEAT_DRIVER] == null
	var leader_pending := _leader != null and is_instance_valid(_leader) and _leader.is_alive() \
			and _boarders.has(_leader) and not _leader.is_in_vehicle
	if driver_free and (bot == _leader or not leader_pending or _phase_time >= DRIVER_WAIT):
		return ApcController.SEAT_DRIVER
	for seat: int in [2, 3, 4, 5, ApcController.SEAT_GUNNER]:
		if seat < apc.seat_count and apc.occupants[seat] == null:
			return seat
	return -1


## The driver's seat must hold a bot of ours: the first rider moves up when it is empty.
func _ensure_driver() -> bool:
	if apc.occupants[ApcController.SEAT_DRIVER] != null:
		return true
	for bot in riders():
		if _move_to_driver(bot):
			return true
	return false


func _move_to_driver(bot: PlayerController) -> bool:
	apc.leave(bot)
	if not apc.occupy(bot, ApcController.SEAT_DRIVER):
		return false
	bot.current_seat = ApcController.SEAT_DRIVER
	return true


func _start_ride() -> void:
	phase = Phase.RIDING
	_phase_time = 0.0
	_think_left = 0.0
	var stop := _rng.randf_range(STOP_MIN, STOP_MAX)
	driver = BotDriver.new(apc, objective, stop, time_cap())
	_last_health = _hc.current_health if _hc else 0.0
	_sync_bodies()


# --- RIDING ---

func _tick_riding(delta: float) -> void:
	_prune_aboard()
	if riders().is_empty():
		_finish("empty")
		return
	if _human_driver():
		_start_human_ride()
		return
	if apc.occupants[ApcController.SEAT_DRIVER] == null and not _ensure_driver():
		_dismount("no_driver", Vector3.ZERO, false)
		return
	_follow_objective()
	_sync_bodies()
	driver.tick(delta)
	if driver.status == BotDriver.Status.ARRIVED:
		_dismount("arrived", Vector3.ZERO, false)
		return
	if driver.status == BotDriver.Status.GAVE_UP:
		_dismount(driver.give_up_reason, Vector3.ZERO, false)
		return
	_think_left -= delta
	if _think_left > 0.0:
		return
	_think_left = THINK_INTERVAL
	if _under_threat():
		_dismount("contact", _threat_pos, _has_threat)


## The squad was re-tasked (its flag was captured, or a nearer one opened up): drive to the new
## objective instead of the one planned at the start. Small shifts are ignored.
func _follow_objective() -> void:
	var squad := get_squad()
	if squad == null or not squad.has_objective or driver == null:
		return
	if _flat(squad.objective, objective) <= OBJECTIVE_SHIFT:
		return
	objective = squad.objective
	driver.set_goal(objective)


## Any reason to get out and fight. Sets the threat position and node when it knows them.
func _under_threat() -> bool:
	_has_threat = false
	var hit := false
	if _hc != null and _hc.current_health < _last_health - HEALTH_EPSILON:
		hit = true
	if _hc != null:
		_last_health = _hc.current_health
	for bot in riders():
		var s := bot.suppression
		if s == null:
			continue
		if s.value >= SUPPRESSION_TRIGGER or s.suppressed:
			hit = true
			if s.threat_pos != Vector3.ZERO and s.since_stimulus < Suppression.THREAT_MEMORY:
				_threat_pos = s.threat_pos
				_threat_node = s.threat if is_instance_valid(s.threat) else null
				_has_threat = true
	var enemy := _nearest_known_enemy()
	if enemy != null:
		hit = true
		if not _has_threat:
			_threat_pos = enemy.global_position
			_threat_node = enemy
			_has_threat = true
	var sq := get_squad()
	if sq != null:
		var c := sq.nearest_contact(apc.global_position)
		if not c.is_empty() and _flat(apc.global_position, c["pos"] as Vector3) <= THREAT_RANGE:
			hit = true
			if not _has_threat:
				_threat_pos = c["pos"] as Vector3
				_threat_node = c["node"] as Node3D
				_has_threat = true
	return hit


## The nearest living enemy within THREAT_RANGE that the APC has a line of sight to.
func _nearest_known_enemy() -> Node3D:
	if _match == null or not is_instance_valid(_match):
		return null
	var space := apc.get_world_3d().direct_space_state
	var from := apc.global_position + Vector3.UP * SIGHT_HEIGHT
	var best: Node3D = null
	var best_d := THREAT_RANGE
	for p in _match.get_participants():
		if not p.alive or p.team == apc.owner_team or p.team == Teams.NONE:
			continue
		var actor := p.actor
		if actor == null or not is_instance_valid(actor) or not actor.is_inside_tree():
			continue
		var body: Node3D = actor
		if actor is PlayerController:
			body = (actor as PlayerController).get_presence_body()
		var d := _flat(apc.global_position, body.global_position)
		if d >= best_d:
			continue
		var q := PhysicsRayQueryParameters3D.create(from, body.global_position + Vector3.UP * CHEST, WORLD_MASK)
		q.exclude = [apc.get_rid()]
		if space.intersect_ray(q).is_empty():
			best_d = d
			best = body
	return best


func _threat_from(bot: PlayerController) -> void:
	var s := bot.suppression
	if s != null and s.threat_pos != Vector3.ZERO:
		_threat_pos = s.threat_pos
		_threat_node = s.threat if is_instance_valid(s.threat) else null
		_has_threat = true


# --- HUMAN_RIDE ---

func _start_human_ride() -> void:
	phase = Phase.HUMAN_RIDE
	_phase_time = 0.0
	_still_for = 0.0
	_sync_bodies()


func _tick_human_ride(delta: float) -> void:
	_prune_aboard()
	if riders().is_empty():
		_finish("empty")
		return
	_sync_bodies()
	if not _human_driver():
		_dismount("driver_left", Vector3.ZERO, false)
		return
	_still_for = _still_for + delta if apc.linear_velocity.length() < STILL_SPEED else 0.0
	if _still_for >= STILL_TIME:
		_dismount("stopped", Vector3.ZERO, false)


# --- Shared ---

func _human_driver() -> bool:
	return ApcController.is_human(apc.occupants[ApcController.SEAT_DRIVER])


## Bodies ride at the vehicle's position: the squad, the capture points and the enemy see them there.
func _sync_bodies() -> void:
	for bot in riders():
		bot.global_position = apc.global_position + Vector3.UP * RIDE_HEIGHT
		bot.velocity = Vector3.ZERO


func _prune_aboard() -> void:
	var keep: Array = []
	for bot in _valid(_aboard):
		if bot.is_in_vehicle and bot.current_vehicle == apc:
			keep.append(bot)
	_aboard = keep


## Lets everyone we seated out, around the APC on the side away from the threat (or, with none,
## from the objective), facing it. A threat goes to the squad as a contact. Ends the trip.
func _dismount(reason: String, threat: Vector3, has_threat: bool) -> void:
	var out := riders()
	if apc != null and is_instance_valid(apc) and not _human_driver():
		apc.drive(0.0, 0.0, 1.0)
	var face := threat if has_threat else objective
	var base := apc.global_position
	var dir := Vector3(face.x - base.x, 0.0, face.z - base.z)
	if dir.length_squared() < 0.01:
		dir = -apc.global_transform.basis.z
		dir.y = 0.0
	dir = dir.normalized()
	var yaw := atan2(-dir.x, -dir.z)
	var behind := -dir
	for i in range(out.size()):
		var angle := (float(i) - float(out.size() - 1) * 0.5) * DISMOUNT_SPREAD
		var spot := _safe_spot(base, behind.rotated(Vector3.UP, angle))
		var bot := out[i]
		bot.dismount_to(spot, yaw)
		var brain := bot.get_brain()
		if brain != null:
			brain.reset()
	var sq := get_squad()
	if has_threat and sq != null:
		sq.report_contact(_threat_node if _threat_node != null and is_instance_valid(_threat_node) else null, threat)
	_finish(reason)


## A standing spot DISMOUNT_RADIUS from `base` along `dir`, pulled in if a wall is in the way,
## dropped onto the ground.
func _safe_spot(base: Vector3, dir: Vector3) -> Vector3:
	var space := apc.get_world_3d().direct_space_state
	var reach := DISMOUNT_RADIUS
	var from := base + Vector3.UP * 1.5
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * (DISMOUNT_RADIUS + 1.0), WORLD_MASK)
	q.exclude = [apc.get_rid()]
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		reach = maxf(2.5, from.distance_to(hit["position"] as Vector3) - 1.2)
	var spot := base + dir * reach
	var down := PhysicsRayQueryParameters3D.create(spot + Vector3.UP * 8.0, spot + Vector3.DOWN * 20.0, WORLD_MASK)
	down.exclude = [apc.get_rid()]
	var ground := space.intersect_ray(down)
	spot.y = (ground["position"] as Vector3).y + FEET_BELOW_ORIGIN + 0.05 if not ground.is_empty() else base.y
	return spot


func _finish(reason: String) -> void:
	if phase == Phase.DONE:
		return
	end_reason = reason
	phase = Phase.DONE
	driver = null


static func _valid(list: Array) -> Array[PlayerController]:
	var out: Array[PlayerController] = []
	for b: Variant in list:
		if is_instance_valid(b):
			var bot := b as PlayerController
			if bot != null and bot.is_alive():
				out.append(bot)
	return out


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
