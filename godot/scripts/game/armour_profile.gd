## ArmourProfile — how an armoured vehicle takes typed hits (Damage.Kind), set as hits to kill
## per kind and facing, so the numbers read the way they were decided:
##   tank: rifles never, heavy rounds 50, AT front 4 / side 2 / rear 1, HE front 16 / side 8 / rear 4
##   APC:  rifles never, heavy rounds 25, AT front 2 / side 1 / rear 1,  HE front 4 / side 2 / rear 1
## A hit deals max_health / hits (0 hits = no damage), so N hits kill whatever the health is.
## Facing comes from the way the round travelled, in the hull's frame: within 45° of head-on is
## the front, within 45° of straight up the back is the rear, the rest the side; a round coming
## down steeply (TOP_DOWN) strikes the thin roof and counts as rear. Vehicles without a profile
## (utility vehicle, helicopter, jet) take every hit at face value.

class_name ArmourProfile
extends Resource

enum Facing { FRONT, SIDE, REAR }

const FACING_NAMES: Dictionary = {Facing.FRONT: "front", Facing.SIDE: "side", Facing.REAR: "rear"}
const FRONT_COS: float = 0.7071  ## cos 45°: the front and rear arcs are 90° wide
const TOP_DOWN: float = 0.77  ## A round travelling down at least this steeply (≈ 50°) hits the roof
## A hair over 1/hits, so float rounding can never leave a vehicle alive after its last hit.
const KILL_MARGIN: float = 1.0001

@export var small_arms_hits: int = 0  ## 0 = small arms do nothing
@export var heavy_hits: int = 0  ## Any facing
@export var at_hits_front: int = 4
@export var at_hits_side: int = 2
@export var at_hits_rear: int = 1
@export var he_hits_front: int = 16
@export var he_hits_side: int = 8
@export var he_hits_rear: int = 4


## The facing a round strikes when it travels along `direction` (world space) into a hull with
## the basis `hull` (the nose is −Z). An unknown direction (zero) counts as the side.
static func facing_of(hull: Basis, direction: Vector3) -> int:
	if direction.length_squared() < 1e-8:
		return Facing.SIDE
	var local := hull.orthonormalized().inverse() * direction.normalized()
	if local.y <= -TOP_DOWN:
		return Facing.REAR  # through the roof
	var flat := Vector2(local.x, local.z)
	if flat.length_squared() < 1e-8:
		return Facing.REAR
	# A round travelling towards +Z (nose to tail) came in from the front
	var along := flat.normalized().y
	if along >= FRONT_COS:
		return Facing.FRONT
	if along <= -FRONT_COS:
		return Facing.REAR
	return Facing.SIDE


## Hits of `kind` (Damage.Kind) on `facing` that destroy the vehicle; 0 = it never does.
func hits_to_kill(kind: int, facing: int) -> int:
	match kind:
		Damage.Kind.SMALL_ARMS:
			return small_arms_hits
		Damage.Kind.HEAVY:
			return heavy_hits
		Damage.Kind.AT:
			return [at_hits_front, at_hits_side, at_hits_rear][clampi(facing, 0, 2)] as int
		Damage.Kind.HE:
			return [he_hits_front, he_hits_side, he_hits_rear][clampi(facing, 0, 2)] as int
	return 0


## The damage one hit of `kind` on `facing` does to a hull of `max_health`.
func damage_for(kind: int, facing: int, max_health: float) -> float:
	var hits := hits_to_kill(kind, facing)
	if hits <= 0:
		return 0.0
	return max_health / float(hits) * KILL_MARGIN
