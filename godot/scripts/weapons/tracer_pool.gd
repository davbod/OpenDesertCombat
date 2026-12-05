## Pooled tracer streaks for rifle shots. WS0 skeleton: the API is final, the drawing is not
## written yet (emit and fire do nothing). Stream A fills it in.
class_name TracerPool
extends Node3D

const GROUP: StringName = &"tracer_pool"
const MAX_TRACERS: int = 96  ## Ring buffer: when every tracer is busy, the oldest is reused
const SPEED: float = 750.0  ## m/s, visual only
const STREAK_LENGTH: float = 6.0
const WIDTH: float = 0.035
const MIN_LIFE: float = 0.05  ## A point-blank shot still flashes
const MIN_LENGTH: float = 0.5  ## Shorter shots draw nothing
const MUZZLE_OFFSET: Vector3 = Vector3(0.12, -0.10, -0.7)  ## In the camera frame: right, down, ahead
const USMC_COLOR: Color = Color(1.0, 0.42, 0.25)  ## Red tracer
const OPFOR_COLOR: Color = Color(0.55, 1.0, 0.40)  ## Green tracer

static var enabled: bool = true  ## Kill-switch; no setting in the UI this round


## Skeleton: does nothing. Real version is a no-op while disabled or out of the tree.
static func emit(_context: Node, _eye: Transform3D, _to: Vector3, _team: int) -> void:
	pass


## The first node in GROUP, else a new pool under the current scene (else the root).
static func pool_for(context: Node) -> TracerPool:
	var tree := context.get_tree() if context else null
	if tree == null:
		return null
	var existing := tree.get_first_node_in_group(GROUP) as TracerPool
	if existing:
		return existing
	var pool := TracerPool.new()
	pool.name = "TracerPool"
	var parent: Node = tree.current_scene if tree.current_scene else tree.root
	parent.add_child(pool)
	return pool


static func muzzle_from(eye: Transform3D) -> Vector3:
	return eye * MUZZLE_OFFSET


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	if not is_in_group(GROUP):
		add_to_group(GROUP)


func _process(delta: float) -> void:
	advance(delta)


func fire(_from: Vector3, _to: Vector3, _team: int) -> void:
	pass


func advance(_delta: float) -> void:
	pass


func active_count() -> int:
	return 0


## MeshInstance3D children made so far.
func pooled_count() -> int:
	return 0


## [tail, head] for each active tracer (tests).
func active_segments() -> Array[PackedVector3Array]:
	return []
