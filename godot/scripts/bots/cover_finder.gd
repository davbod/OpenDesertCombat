## Finds spots where a soldier is hidden from a threat: a ray from the threat to the chest is
## blocked by the world within MAX_GAP of the spot. Candidates come from obstacles in GROUP
## (the far side of each, seen from the threat) and from rings round the soldier, out to
## SEARCH_DIST_MAX. Candidates are kept nearest first within a fixed budget (obstacles first,
## the far rings sampled evenly), so a search costs about 50 rays at most however wide it looks,
## and the caller takes a slot from try_begin_search() first.
class_name CoverFinder
extends RefCounted

const GROUP: StringName = &"cover"  ## Obstacles worth hiding behind (StaticBody3D)
const RADIUS_META: StringName = &"cover_radius"  ## Horizontal half-extent, metres
const CHEST_ABOVE_FEET: float = 1.2
const EYE_ABOVE_FEET: float = 1.5
const FEET_BELOW_ORIGIN: float = 0.9  ## A soldier's origin is the middle of its capsule
const WORLD_MASK: int = 1
const MAX_GAP: float = 6.0  ## The blocker must be within this of the spot
const STANDOFF: float = 1.0  ## Candidates sit radius + STANDOFF from the obstacle centre
const SIDE_ANGLES_DEG: Array[float] = [0.0, 35.0, -35.0]
const MAX_OBSTACLES: int = 8
const RING_RADII: Array[float] = [5.0, 10.0, 16.0, 25.0, 35.0, 45.0, 60.0]
const SEARCH_DIST_MAX: float = 60.0  ## The widest search any bot asks for, metres
const OBSTACLE_SLOTS: int = 10  ## Of MAX_CANDIDATES, at most this many come from obstacles
const AHEAD_COS: float = 0.5  ## A hop candidate lies within 60 degrees of the direction of travel
const RING_SAMPLES: int = 8
const MAX_CANDIDATES: int = 16  ## About 3 rays each, plus 4 for the peek: at most about 52 rays a search
const CLOSER_SLACK: float = 2.0  ## A spot may be at most this much closer to the threat than the bot
const SEARCHES_PER_TICK: int = 1  ## Global quota, stamped with Engine.get_physics_frames()
const CLAIM_RADIUS: float = 1.5
const MAX_STEP_UP: float = 1.5
const MIN_GROUND_NORMAL_Y: float = 0.75
const PEEK_STEPS: Array[float] = [1.5, -1.5, 2.5, -2.5]  ## Sideways, across the threat line

## claimant instance id -> claimed feet position. Plain values only, never nodes.
static var _claims: Dictionary = {}
static var _quota_frame: int = -1
static var _quota_used: int = 0
static var rays_cast: int = 0  ## Rays and point queries made here since start (tests measure the budget with it)


class Spot extends RefCounted:
	var found: bool = false
	var point: Vector3 = Vector3.ZERO  ## Feet position to stand at
	var peek: Vector3 = Vector3.ZERO  ## Feet position with a clear eye ray to the threat
	var has_peek: bool = false
	var threat: Vector3 = Vector3.ZERO


## False once this physics tick's quota is used.
static func try_begin_search() -> bool:
	var frame := Engine.get_physics_frames()
	if frame != _quota_frame:
		_quota_frame = frame
		_quota_used = 0
	if _quota_used >= SEARCHES_PER_TICK:
		return false
	_quota_used += 1
	return true


## The nearest spot within max_dist (flat) that is hidden from `threat`, or found = false.
## The caller calls try_begin_search() first. `claimant` is the soldier body's instance id:
## spots another claimant holds are skipped.
## `min_dist` skips spots nearer than that, `closer_slack` is how much nearer to the threat a
## spot may be than the soldier, and a non-zero `ahead` (flat unit vector) keeps only spots
## within AHEAD_COS of that direction: together they find a cover-to-cover hop (min 15 m, any
## slack) rather than a place to hide where the soldier already is.
static func find_cover(world: World3D, from_feet: Vector3, threat: Vector3, max_dist: float, claimant: int = 0,
		min_dist: float = 0.0, closer_slack: float = CLOSER_SLACK, ahead: Vector3 = Vector3.ZERO) -> CoverFinder.Spot:
	var spot := Spot.new()
	spot.threat = threat
	_prune_claims()
	var flat_from := Vector2(from_feet.x, from_feet.z)
	var flat_threat := Vector2(threat.x, threat.z)
	var threat_dist := flat_from.distance_to(flat_threat)
	var from_obstacles: Array[Vector3] = []
	_obstacle_candidates(from_obstacles, from_feet, threat, max_dist)
	var from_rings: Array[Vector3] = []
	for radius in RING_RADII:
		if radius > max_dist:
			break
		for i in range(RING_SAMPLES):
			var a := TAU * float(i) / float(RING_SAMPLES)
			from_rings.append(from_feet + Vector3(cos(a), 0.0, sin(a)) * radius)
	var by_distance := func(a: Vector3, b: Vector3) -> bool:
		return Vector2(a.x, a.z).distance_squared_to(flat_from) < Vector2(b.x, b.z).distance_squared_to(flat_from)
	var keep := func(c: Vector3) -> bool:
		var flat_c := Vector2(c.x, c.z)
		var d := flat_c.distance_to(flat_from)
		if d > max_dist or d < min_dist:
			return false
		if flat_c.distance_to(flat_threat) < threat_dist - closer_slack:
			return false
		if ahead != Vector3.ZERO and (flat_c - flat_from).normalized().dot(Vector2(ahead.x, ahead.z)) < AHEAD_COS:
			return false
		return not _claimed_by_other(claimant, c)
	var obstacles: Array[Vector3] = []
	for c in from_obstacles:
		if keep.call(c):
			obstacles.append(c)
	obstacles.sort_custom(by_distance)
	if obstacles.size() > OBSTACLE_SLOTS:
		obstacles.resize(OBSTACLE_SLOTS)
	var rings: Array[Vector3] = []
	for c in from_rings:
		if keep.call(c):
			rings.append(c)
	rings.sort_custom(by_distance)
	var ring_budget := MAX_CANDIDATES - obstacles.size()
	var kept: Array[Vector3] = obstacles.duplicate()
	if rings.size() <= ring_budget:
		kept.append_array(rings)
	else:
		for i in range(ring_budget):  # Spread over the whole distance range, not just the nearest
			kept.append(rings[int(float(i) * float(rings.size()) / float(ring_budget))])
	kept.sort_custom(by_distance)
	var space := world.direct_space_state
	for c in kept:
		var ground := _snap_to_ground(space, c, from_feet)
		if ground.is_empty():
			continue
		var point: Vector3 = ground["point"]
		if _inside_body(space, point):
			continue
		if not is_covered(world, point, threat, MAX_GAP):
			continue
		spot.found = true
		spot.point = point
		var peek := find_peek(world, point, threat)
		spot.peek = peek.peek
		spot.has_peek = peek.has_peek
		return spot
	return spot


## True when the world blocks the line between `threat` and the chest of a soldier standing at
## `feet`, and the surface nearest the chest is within max_gap of it. The ray runs chest to
## threat, so a thick obstacle counts by its far face, the one the soldier stands behind.
static func is_covered(world: World3D, feet: Vector3, threat: Vector3, max_gap: float = INF) -> bool:
	var chest := feet + Vector3(0.0, CHEST_ABOVE_FEET, 0.0)
	var query := PhysicsRayQueryParameters3D.create(chest, threat, WORLD_MASK)
	rays_cast += 1
	var hit := world.direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return false
	return (hit.get("position") as Vector3).distance_to(chest) <= max_gap


## The first sideways step across the threat line whose eye ray to the threat is clear.
static func find_peek(world: World3D, cover_feet: Vector3, threat: Vector3) -> CoverFinder.Spot:
	var spot := Spot.new()
	spot.threat = threat
	var to_threat := Vector3(threat.x - cover_feet.x, 0.0, threat.z - cover_feet.z)
	if to_threat.length_squared() < 0.0001:
		return spot
	var across := to_threat.normalized().cross(Vector3.UP)
	var space := world.direct_space_state
	for step in PEEK_STEPS:
		var feet := cover_feet + across * step
		if _inside_body(space, feet):
			continue
		var query := PhysicsRayQueryParameters3D.create(feet + Vector3(0.0, EYE_ABOVE_FEET, 0.0), threat, WORLD_MASK)
		rays_cast += 1
		if space.intersect_ray(query).is_empty():
			spot.found = true
			spot.has_peek = true
			spot.point = cover_feet
			spot.peek = feet
			return spot
	return spot


## The cover_radius meta, else the half max x/z of a BoxShape3D child, else 1.5.
static func cover_radius(body: Node3D) -> float:
	if body == null:
		return 1.5
	if body.has_meta(RADIUS_META):
		return body.get_meta(RADIUS_META) as float
	for child in body.get_children():
		var shape_node := child as CollisionShape3D
		if shape_node and shape_node.shape is BoxShape3D:
			var size := (shape_node.shape as BoxShape3D).size
			return maxf(size.x, size.z) * 0.5
	return 1.5


static func claim(claimant: int, point: Vector3) -> void:
	_claims[claimant] = point


static func release(claimant: int) -> void:
	_claims.erase(claimant)


static func clear_claims() -> void:
	_claims.clear()


## Candidate feet positions on the far side of the nearest cover obstacles, seen from the threat.
static func _obstacle_candidates(out: Array[Vector3], from_feet: Vector3, threat: Vector3, max_dist: float) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var near: Array[Node3D] = []
	for node in tree.get_nodes_in_group(GROUP):
		var obstacle := node as Node3D
		if obstacle == null or not obstacle.is_inside_tree():
			continue
		var flat := Vector2(obstacle.global_position.x - from_feet.x, obstacle.global_position.z - from_feet.z).length()
		if flat <= max_dist + cover_radius(obstacle):
			near.append(obstacle)
	near.sort_custom(func(a: Node3D, b: Node3D) -> bool:
		return a.global_position.distance_squared_to(from_feet) < b.global_position.distance_squared_to(from_feet))
	if near.size() > MAX_OBSTACLES:
		near.resize(MAX_OBSTACLES)
	for obstacle in near:
		var centre := obstacle.global_position
		var away := Vector3(centre.x - threat.x, 0.0, centre.z - threat.z)
		if away.length_squared() < 0.0001:
			continue
		away = away.normalized()
		var radius := cover_radius(obstacle) + STANDOFF
		for deg in SIDE_ANGLES_DEG:
			var dir := away.rotated(Vector3.UP, deg_to_rad(deg))
			out.append(Vector3(centre.x + dir.x * radius, from_feet.y, centre.z + dir.z * radius))


## Drops a candidate to the ground below it. Returns {} when there is no walkable ground near
## the soldier's own height, else {"point": Vector3}.
static func _snap_to_ground(space: PhysicsDirectSpaceState3D, c: Vector3, from_feet: Vector3) -> Dictionary:
	var top := Vector3(c.x, from_feet.y + 3.0, c.z)
	var query := PhysicsRayQueryParameters3D.create(top, Vector3(c.x, from_feet.y - 3.0, c.z), WORLD_MASK)
	rays_cast += 1
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return {}
	var normal: Vector3 = hit.get("normal", Vector3.UP)
	var p: Vector3 = hit.get("position")
	var flat := Vector2(c.x - from_feet.x, c.z - from_feet.z).length()
	if normal.y < MIN_GROUND_NORMAL_Y or absf(p.y - from_feet.y) > MAX_STEP_UP + 0.15 * flat:
		return {}
	return {"point": p}


## True when the chest point is inside a world body (a ground ray that starts inside a Jolt
## shape does not hit it, so this catches spots inside rocks).
static func _inside_body(space: PhysicsDirectSpaceState3D, feet: Vector3) -> bool:
	var query := PhysicsPointQueryParameters3D.new()
	query.position = feet + Vector3(0.0, CHEST_ABOVE_FEET, 0.0)
	query.collision_mask = WORLD_MASK
	rays_cast += 1
	return not space.intersect_point(query, 1).is_empty()


static func _claimed_by_other(claimant: int, c: Vector3) -> bool:
	for id: int in _claims:
		if id == claimant:
			continue
		var p: Vector3 = _claims[id]
		if Vector2(p.x - c.x, p.z - c.z).length() < CLAIM_RADIUS:
			return true
	return false


static func _prune_claims() -> void:
	for id: int in _claims.keys():
		if not is_instance_id_valid(id):
			_claims.erase(id)
