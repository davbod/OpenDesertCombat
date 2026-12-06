## GameplayAudio — which sound goes with which gameplay event. Static helpers only; every call
## goes through Sfx, so a disabled Sfx (headless suites) or a missing file stays silent.

class_name GameplayAudio
extends RefCounted

const MUZZLE_OFFSET: float = 0.8  ## Metres ahead of the eye for a shot's sound
const BIG_BLAST_RADIUS: float = 12.0  ## From this blast radius up the heavy explosion plays (bombs)
const BOT_FOOTSTEP_RANGE: float = 60.0  ## Bots further than this from the camera make no footsteps
const WALK_STRIDE: float = 2.0  ## Metres per footstep
const SPRINT_STRIDE: float = 3.0
const CROUCH_STRIDE: float = 1.4
const MIN_STEP_SPEED: float = 0.8  ## Slower than this (m/s) counts as standing


static func rifle_id(team: int) -> StringName:
	return Sfx.RIFLE_AKM if team == Teams.OPFOR else Sfx.RIFLE_M16A2


static func launcher_id(team: int) -> StringName:
	return Sfx.LAUNCHER_RPG7 if team == Teams.OPFOR else Sfx.LAUNCHER_SMAW


## Sand unless the thing hit is a vehicle or marked as metal (group "metal", or meta "material" = "metal").
## Soldiers have their own hit sound: they return &"".
static func impact_id_for(collider: Object) -> StringName:
	if collider == null or not is_instance_valid(collider):
		return Sfx.IMPACT_SAND
	if collider is CollisionObject3D and Explosion.is_infantry(collider):
		return &""
	if collider is Node:
		var node := collider as Node
		if node.is_in_group(&"metal") or node.has_method("enter_vehicle"):
			return Sfx.IMPACT_METAL
	if collider.has_meta(&"material") and str(collider.get_meta(&"material")) == "metal":
		return Sfx.IMPACT_METAL
	if collider is RigidBody3D:
		return Sfx.IMPACT_METAL
	return Sfx.IMPACT_SAND


## A bullet strike at `pos` on `collider`.
static func play_impact(context: Node, pos: Vector3, collider: Object, volume_db: float = 0.0) -> void:
	var id := impact_id_for(collider)
	if id != &"":
		Sfx.play_3d(context, id, pos, volume_db)


## A detonation: the heavy blast for bombs, the rocket blast for the rest.
static func play_explosion(context: Node, pos: Vector3, radius: float) -> void:
	Sfx.play_3d(context, Sfx.EXPLOSION_HEAVY if radius >= BIG_BLAST_RADIUS else Sfx.EXPLOSION_ROCKET, pos)


## Metres between footsteps for a soldier sprinting or crouched (else walking).
static func stride_for(sprinting: bool, crouched: bool) -> float:
	if sprinting:
		return SPRINT_STRIDE
	return CROUCH_STRIDE if crouched else WALK_STRIDE


## Distance from the active camera to `pos` (0 with no camera, so tests and menus still count).
static func listener_distance(context: Node, pos: Vector3) -> float:
	var viewport := context.get_viewport() if context and context.is_inside_tree() else null
	var cam := viewport.get_camera_3d() if viewport else null
	return cam.global_position.distance_to(pos) if cam else 0.0
