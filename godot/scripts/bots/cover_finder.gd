## Finds spots where a soldier is hidden from a threat. WS0 skeleton: the API and constants are
## final; find_cover() finds nothing and is_covered() is false until stream B writes them.
## The search quota and claims already work.
class_name CoverFinder
extends RefCounted

const GROUP: StringName = &"cover"  ## Obstacles worth hiding behind (StaticBody3D)
const RADIUS_META: StringName = &"cover_radius"  ## Horizontal half-extent, metres
const CHEST_ABOVE_FEET: float = 1.2
const EYE_ABOVE_FEET: float = 1.5
const MAX_GAP: float = 6.0  ## The blocker must be within this of the spot
const STANDOFF: float = 1.0  ## Candidates sit radius + STANDOFF from the obstacle centre
const SIDE_ANGLES_DEG: Array[float] = [0.0, 35.0, -35.0]
const MAX_OBSTACLES: int = 6
const RING_RADII: Array[float] = [5.0, 10.0, 16.0]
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


## Skeleton: found = false. The caller calls try_begin_search() first.
static func find_cover(_world: World3D, _from_feet: Vector3, threat: Vector3, _max_dist: float, _claimant: int = 0) -> CoverFinder.Spot:
	var spot := Spot.new()
	spot.threat = threat
	return spot


## Skeleton: false. Real version: ray threat -> feet + CHEST, mask 1, hit within max_gap of the chest.
static func is_covered(_world: World3D, _feet: Vector3, _threat: Vector3, _max_gap: float = INF) -> bool:
	return false


## Skeleton: found = false.
static func find_peek(_world: World3D, _cover_feet: Vector3, threat: Vector3) -> CoverFinder.Spot:
	var spot := Spot.new()
	spot.threat = threat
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
