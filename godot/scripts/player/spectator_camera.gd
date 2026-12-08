## SpectatorCamera — the view after the local soldier dies: it orbits slowly around the part of
## the fight where both armies are thickest.
##
## GameUI creates exactly one (bots and PlayerController never do) and calls activate() once the
## death fade is black. The camera keeps within ground + MIN_AGL .. ground + MAX_AGL (never more
## than 50 m above the ground below it) and never pitches more than MAX_PITCH_DEG up or down.
## Both limits are applied after the smoothing, so they always hold. deactivate() only clears
## this camera's own "current" flag: the player's camera takes the view back by itself when the
## soldier spawns (PlayerController.spawn_at).
##
## The hotspot maths are static and unit-tested (tests/death_feedback_test.gd).

extends Camera3D
class_name SpectatorCamera

const HOTSPOT_RADIUS := 60.0  ## Soldiers within this flat distance count as one fight
const ORBIT_DISTANCE := 30.0  ## Flat distance from the hotspot to the camera
const DESIRED_AGL := 20.0  ## Preferred height above the ground below the camera
const MIN_AGL := 3.0
const MAX_AGL := 50.0
const MAX_PITCH_DEG := 50.0
const AIM_HEIGHT := 1.2  ## The camera looks at this far above the hotspot
const REEVALUATE_INTERVAL := 3.0
const ORBIT_SPEED_DEG := 4.0  ## Degrees per second
const FOLLOW_TIME := 1.5  ## Exponential smoothing time constant
const GROUND_MASK := 1  ## The World layer
const LOS_TRIES := 8  ## The current yaw plus seven turns of 45 degrees

var _match: MatchManager = null
var _exclude: Participant = null
var _active: bool = false
var _centre: Vector3 = Vector3.ZERO  ## Smoothed look target
var _centre_target: Vector3 = Vector3.ZERO
var _yaw: float = 0.0
var _height: float = 0.0  ## Smoothed camera y
var _ground_y: float = 0.0
var _since_eval: float = 0.0


func _ready() -> void:
	far = RenderBudget.VIEW_DISTANCE
	set_process(_active)
	set_physics_process(_active)


## --- Static maths ---

## The densest mixed fight: soldiers are {pos: Vector3, team: int}. Each position is a candidate;
## it scores 10 * min(USMC, OPFOR) + total within `radius` (flat), and is skipped unless both
## sides are there. The first candidate wins a tie (callers pass soldiers sorted by id). The
## centre is the mean position of everyone within `radius` of the winner.
static func find_hotspot(soldiers: Array[Dictionary], radius: float = HOTSPOT_RADIUS) -> Dictionary:
	var best_score := -1.0
	var best_index := -1
	for i in range(soldiers.size()):
		var origin: Vector3 = soldiers[i]["pos"]
		var usmc := 0
		var opfor := 0
		for s in soldiers:
			var pos: Vector3 = s["pos"]
			if Vector2(pos.x - origin.x, pos.z - origin.z).length() > radius:
				continue
			if int(s["team"]) == Teams.USMC:
				usmc += 1
			elif int(s["team"]) == Teams.OPFOR:
				opfor += 1
		if mini(usmc, opfor) == 0:
			continue
		var score := 10.0 * float(mini(usmc, opfor)) + float(usmc + opfor)
		if score > best_score:
			best_score = score
			best_index = i
	if best_index < 0:
		return {"found": false, "centre": Vector3.ZERO, "score": 0.0}
	var winner: Vector3 = soldiers[best_index]["pos"]
	var sum := Vector3.ZERO
	var n := 0
	for s in soldiers:
		var pos: Vector3 = s["pos"]
		if Vector2(pos.x - winner.x, pos.z - winner.z).length() <= radius:
			sum += pos
			n += 1
	return {"found": true, "centre": sum / float(maxi(n, 1)), "score": best_score}


## Clamps the camera height to MIN_AGL .. min(MAX_AGL, distance * tan(MAX_PITCH_DEG)) above the
## ground. The distance-derived cap means the pitch clamp rarely has to act.
static func clamp_height(desired_y: float, ground_y: float, distance: float) -> float:
	var low := ground_y + MIN_AGL
	var high := ground_y + minf(MAX_AGL, distance * tan(deg_to_rad(MAX_PITCH_DEG)))
	return clampf(desired_y, low, maxf(high, low))


## A basis that faces `target` from `cam_pos`, yaw from the flat direction and pitch limited to
## +/- MAX_PITCH_DEG. A target straight below or above still gives a valid basis.
static func view_basis(cam_pos: Vector3, target: Vector3) -> Basis:
	var d := target - cam_pos
	var flat := Vector2(d.x, d.z).length()
	var yaw := atan2(-d.x, -d.z) if flat > 0.0001 else 0.0
	var limit := deg_to_rad(MAX_PITCH_DEG)
	var pitch := clampf(atan2(d.y, flat), -limit, limit)
	return Basis.from_euler(Vector3(pitch, yaw, 0.0))


## The point `distance` from `centre` along `yaw`, flat (y = 0): the caller picks the height.
static func orbit_point(centre: Vector3, yaw: float, distance: float) -> Vector3:
	return Vector3(centre.x + sin(yaw) * distance, 0.0, centre.z + cos(yaw) * distance)


## --- Live ---

## Snaps to the current hotspot and takes the view.
func activate(match_manager: MatchManager, exclude: Participant) -> void:
	_match = match_manager
	_exclude = exclude
	_active = true
	_since_eval = 0.0
	_centre_target = _find_target()
	_centre = _centre_target
	_yaw = _clear_yaw(_centre_target, _yaw)
	var cam_xz := orbit_point(_centre, _yaw, ORBIT_DISTANCE)
	_ground_y = ground_height_at(cam_xz.x, cam_xz.z, _centre.y + MAX_AGL)
	_height = _ground_y + DESIRED_AGL
	_apply_pose()
	set_process(true)
	set_physics_process(true)
	if is_inside_tree():
		make_current()


## Stops moving and, only if this camera is the current one, gives up the view. It never
## picks another camera itself.
func deactivate() -> void:
	_active = false
	set_process(false)
	set_physics_process(false)
	if is_inside_tree() and current:
		clear_current(false)


func is_active() -> bool:
	return _active


## The smoothed point the camera looks at (without the aim height).
func get_target_centre() -> Vector3:
	return _centre


## The y of the first World-layer surface under (x, z), looking down from above `from_y` (at
## least 2000 m up) to -500; 0 on a miss. A roof counts as ground.
func ground_height_at(x: float, z: float, from_y: float = 0.0) -> float:
	if not is_inside_tree():
		return 0.0
	var space := get_world_3d().direct_space_state
	var top := maxf(from_y, global_position.y) + 2000.0
	var query := PhysicsRayQueryParameters3D.create(Vector3(x, top, z), Vector3(x, -500.0, z), GROUND_MASK)
	var hit := space.intersect_ray(query)
	return (hit["position"] as Vector3).y if not hit.is_empty() else 0.0


func _physics_process(delta: float) -> void:
	if not _active:
		return
	_ground_y = ground_height_at(global_position.x, global_position.z)
	_since_eval += delta
	if _since_eval >= REEVALUATE_INTERVAL:
		_since_eval = 0.0
		_centre_target = _find_target()
		_yaw = _clear_yaw(_centre_target, _yaw)


func _process(delta: float) -> void:
	if not _active:
		return
	var w := 1.0 - exp(-delta / FOLLOW_TIME)
	_centre = _centre.lerp(_centre_target, w)
	_yaw = wrapf(_yaw + deg_to_rad(ORBIT_SPEED_DEG) * delta, -PI, PI)
	_height = lerpf(_height, _ground_y + DESIRED_AGL, w)
	_apply_pose()


func _apply_pose() -> void:
	var xz := orbit_point(_centre, _yaw, ORBIT_DISTANCE)
	var pos := Vector3(xz.x, clamp_height(_height, _ground_y, ORBIT_DISTANCE), xz.z)
	global_position = pos
	global_transform.basis = view_basis(pos, _centre + Vector3.UP * AIM_HEIGHT)


## --- Target choice ---

## The living participants other than the excluded one, as {pos, team}, in id order.
func _gather_soldiers() -> Array[Dictionary]:
	var soldiers: Array[Dictionary] = []
	if _match == null:
		return soldiers
	for p in _match.get_participants():
		if p == _exclude or not p.alive:
			continue
		var actor := p.actor
		if actor == null or not is_instance_valid(actor):
			continue
		var body: Node3D = actor
		if actor.has_method("get_presence_body"):
			var presence := actor.call("get_presence_body") as Node3D
			if presence:
				body = presence
		soldiers.append({"pos": body.global_position, "team": p.team})
	return soldiers


func _find_target() -> Vector3:
	var hot := find_hotspot(_gather_soldiers())
	if bool(hot["found"]):
		return hot["centre"]
	return _fallback_centre()


## The midpoint of the closest USMC flag and OPFOR flag, else the middle of the map, else the origin.
func _fallback_centre() -> Vector3:
	if not is_inside_tree():
		return Vector3.ZERO
	var usmc: Array[Vector3] = []
	var opfor: Array[Vector3] = []
	for node in get_tree().get_nodes_in_group(CapturePoint.GROUP):
		var point := node as CapturePoint
		if point == null:
			continue
		if point.owning_team == Teams.USMC:
			usmc.append(point.global_position)
		elif point.owning_team == Teams.OPFOR:
			opfor.append(point.global_position)
	var best := INF
	var mid := Vector3.ZERO
	for a in usmc:
		for b in opfor:
			var d := a.distance_to(b)
			if d < best:
				best = d
				mid = (a + b) * 0.5
	if best < INF:
		return mid
	var area := get_tree().get_first_node_in_group(MapArea.GROUP) as MapArea
	if area:
		var c := area.get_rect().get_center()
		return Vector3(c.x, 0.0, c.y)
	return Vector3.ZERO


## `yaw`, or the first of seven 45 degree turns after it whose camera point sees the target
## (World layer only). Keeps `yaw` when every direction is blocked.
func _clear_yaw(centre: Vector3, yaw: float) -> float:
	if not is_inside_tree():
		return yaw
	var space := get_world_3d().direct_space_state
	var aim := centre + Vector3.UP * AIM_HEIGHT
	for i in range(LOS_TRIES):
		var candidate := yaw + deg_to_rad(45.0) * float(i)
		var xz := orbit_point(centre, candidate, ORBIT_DISTANCE)
		var ground := ground_height_at(xz.x, xz.z, centre.y + MAX_AGL)
		var cam_pos := Vector3(xz.x, clamp_height(ground + DESIRED_AGL, ground, ORBIT_DISTANCE), xz.z)
		var query := PhysicsRayQueryParameters3D.create(aim, cam_pos, GROUND_MASK)
		if space.intersect_ray(query).is_empty():
			return wrapf(candidate, -PI, PI)
	return yaw
