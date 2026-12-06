## Pooled tracer streaks for rifle shots, human and bot. One pool per map, found through GROUP.
## A streak is a thin tapered prism (wider at the far end) that flies from the muzzle to the
## impact point at SPEED, then fades out over its last FADE_TIME. Every streak depends only on
## its age, so it is frame-rate independent. At most MAX_TRACERS MeshInstance3D children exist,
## and when all are busy the oldest is reused. No physics, no allocation while firing.
class_name TracerPool
extends Node3D

const GROUP: StringName = &"tracer_pool"
const MAX_TRACERS: int = 96  ## Ring buffer: when every tracer is busy, the oldest is reused
const SPEED: float = 750.0  ## m/s, visual only
const STREAK_LENGTH: float = 6.0
const WIDTH: float = 0.05
const MIN_LIFE: float = 0.05  ## A point-blank shot still flashes
const MIN_LENGTH: float = 0.5  ## Shorter shots draw nothing
const MUZZLE_OFFSET: Vector3 = Vector3(0.12, -0.10, -0.7)  ## In the camera frame: right, down, ahead
const USMC_COLOR: Color = Color(1.0, 0.25, 0.10)  ## Red-orange tracer
const OPFOR_COLOR: Color = Color(0.25, 1.0, 0.25)  ## Saturated green tracer
const FADE_TIME: float = 0.03  ## The streak dims and thins over this long before it ends
const TAIL_WIDTH: float = 0.5  ## Tail cross-section as a fraction of the head's
const CORE_WHITEN: float = 0.12  ## How far the drawn colour is lightened toward white (hot core)

static var enabled: bool = true  ## Kill-switch; no setting in the UI this round

static var _mesh: ArrayMesh = null
static var _usmc_material: StandardMaterial3D = null
static var _opfor_material: StandardMaterial3D = null

var _nodes: Array[MeshInstance3D] = []
var _from: PackedVector3Array = PackedVector3Array()
var _dir: PackedVector3Array = PackedVector3Array()
var _length: PackedFloat32Array = PackedFloat32Array()
var _age: PackedFloat32Array = PackedFloat32Array()
var _life: PackedFloat32Array = PackedFloat32Array()
var _serial: PackedInt32Array = PackedInt32Array()  ## Fire order, to find the oldest
var _active: PackedByteArray = PackedByteArray()
var _free: PackedInt32Array = PackedInt32Array()
var _active_count: int = 0
var _next_serial: int = 0


## A no-op while disabled or when `context` is not in the tree. The streak starts at the muzzle
## and ends at `to` (the impact point, or the end of the rifle's reach).
## `muzzle` is the viewmodel's muzzle when the shooter has one; Vector3.INF means the fixed
## MUZZLE_OFFSET from the eye.
static func emit(context: Node, eye: Transform3D, to: Vector3, team: int, muzzle: Vector3 = Vector3.INF) -> void:
	if not enabled or context == null or not context.is_inside_tree():
		return
	var pool := pool_for(context)
	if pool:
		pool.fire(muzzle if muzzle.is_finite() else muzzle_from(eye), to, team)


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


## The shared additive material for a team: USMC rounds trace red, everyone else green.
static func material_for(team: int) -> StandardMaterial3D:
	if team == Teams.OPFOR:
		if _opfor_material == null:
			_opfor_material = _make_material(OPFOR_COLOR)
		return _opfor_material
	if _usmc_material == null:
		_usmc_material = _make_material(USMC_COLOR)
	return _usmc_material


static func _make_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.disable_receive_shadows = true
	mat.albedo_color = color.lerp(Color.WHITE, CORE_WHITEN)
	return mat


## A closed four-sided prism along -Z, one unit long: the tail (z = 0) is TAIL_WIDTH as wide as
## the head (z = -1). Cross-sections are WIDTH-scaled by the caller.
static func _streak_mesh() -> ArrayMesh:
	if _mesh == null:
		var h := 0.5
		var t := 0.5 * TAIL_WIDTH
		var verts := PackedVector3Array([
			Vector3(-t, -t, 0.0), Vector3(t, -t, 0.0), Vector3(t, t, 0.0), Vector3(-t, t, 0.0),
			Vector3(-h, -h, -1.0), Vector3(h, -h, -1.0), Vector3(h, h, -1.0), Vector3(-h, h, -1.0),
		])
		var indices := PackedInt32Array([
			0, 1, 5, 0, 5, 4,  1, 2, 6, 1, 6, 5,  2, 3, 7, 2, 7, 6,  3, 0, 4, 3, 4, 7,  # Sides
			0, 2, 1, 0, 3, 2,  4, 5, 6, 4, 6, 7,  # Tail and head caps
		])
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		_mesh = mesh
	return _mesh


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	top_level = true  # Streaks are placed in world space whatever the map root does
	set_process(_active_count > 0)
	if not is_in_group(GROUP):
		add_to_group(GROUP)


func _process(delta: float) -> void:
	advance(delta)


## Starts a streak from `from` to `to`. Shots shorter than MIN_LENGTH draw nothing.
func fire(from: Vector3, to: Vector3, team: int) -> void:
	var span := to - from
	var length := span.length()
	if length < MIN_LENGTH:
		return
	var slot := _take_slot()
	_from[slot] = from
	_dir[slot] = span / length
	_length[slot] = length
	_age[slot] = 0.0
	_life[slot] = maxf((length + STREAK_LENGTH) / SPEED, MIN_LIFE)
	_next_serial += 1
	_serial[slot] = _next_serial
	_active[slot] = 1
	_active_count += 1
	var node := _nodes[slot]
	node.material_override = material_for(team)
	node.visible = true
	_place(slot)
	set_process(true)


## Moves every active streak on by `delta` seconds and retires the finished ones.
func advance(delta: float) -> void:
	if _active_count == 0:
		return
	for slot in range(_nodes.size()):
		if _active[slot] == 0:
			continue
		_age[slot] += delta
		if _age[slot] >= _life[slot]:
			_retire(slot)
		else:
			_place(slot)
	if _active_count == 0:
		set_process(false)


func active_count() -> int:
	return _active_count


## MeshInstance3D children made so far.
func pooled_count() -> int:
	return _nodes.size()


## [tail, head] for each active tracer (tests).
func active_segments() -> Array[PackedVector3Array]:
	var out: Array[PackedVector3Array] = []
	for slot in range(_nodes.size()):
		if _active[slot] != 0:
			out.append(PackedVector3Array([_tail(slot), _head(slot)]))
	return out


## The distance travelled, from the muzzle, by the head and tail of a streak.
func _head_dist(slot: int) -> float:
	return minf(_age[slot] * SPEED, _length[slot])


func _tail_dist(slot: int) -> float:
	return clampf(_age[slot] * SPEED - STREAK_LENGTH, 0.0, _length[slot])


func _head(slot: int) -> Vector3:
	return _from[slot] + _dir[slot] * _head_dist(slot)


func _tail(slot: int) -> Vector3:
	return _from[slot] + _dir[slot] * _tail_dist(slot)


## A free slot, a new one while under MAX_TRACERS, else the oldest busy one (reused).
func _take_slot() -> int:
	if not _free.is_empty():
		var slot := _free[_free.size() - 1]
		_free.resize(_free.size() - 1)
		return slot
	if _nodes.size() < MAX_TRACERS:
		var node := MeshInstance3D.new()
		node.mesh = _streak_mesh()
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.visible = false
		add_child(node)
		_nodes.append(node)
		_from.append(Vector3.ZERO)
		_dir.append(Vector3.FORWARD)
		_length.append(0.0)
		_age.append(0.0)
		_life.append(0.0)
		_serial.append(0)
		_active.append(0)
		return _nodes.size() - 1
	var oldest := 0
	for slot in range(1, _nodes.size()):
		if _serial[slot] < _serial[oldest]:
			oldest = slot
	_active[oldest] = 0
	_active_count -= 1
	return oldest


func _retire(slot: int) -> void:
	_active[slot] = 0
	_active_count -= 1
	_nodes[slot].visible = false
	_free.append(slot)


## Poses a streak for its age: tail at its origin, -Z along the shot, scaled to length and
## width, and dimmed through the last FADE_TIME.
func _place(slot: int) -> void:
	var dir := _dir[slot]
	var up := Vector3.RIGHT if absf(dir.y) > 0.99 else Vector3.UP
	var fade := clampf((_life[slot] - _age[slot]) / FADE_TIME, 0.0, 1.0)
	var width := WIDTH * (0.4 + 0.6 * fade)
	var tail_dist := _tail_dist(slot)
	var streak := maxf(_head_dist(slot) - tail_dist, 0.01)
	var node := _nodes[slot]
	node.transform = Transform3D(
		Basis.looking_at(dir, up) * Basis.from_scale(Vector3(width, width, streak)),
		_from[slot] + dir * tail_dist)
	node.transparency = 1.0 - fade
