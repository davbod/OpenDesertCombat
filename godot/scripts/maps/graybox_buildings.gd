## GrayboxBuildings — a town block or a walled compound of grey-box buildings, generated at
## load from a fixed seed, so the scene only holds the settings.
##
## - A `lots` grid of `lot_size` m squares, centred on this node (rotate the node to turn the
##   grid). Each lot gets a box building with chance `fill_chance`: a random footprint of
##   45–75 % of the lot (so streets stay ≥ ¼ lot wide) and 1 to `max_floors` floors. Some
##   one-storey buildings (`shell_chance`) are hollow shells with a door gap you can walk in.
## - No building within `clear_radius` of the centre (the square around a flag), none within
##   `keep_clear` of any flag, spawn point or vehicle spawn, and none on ground that varies
##   more than MAX_STEP across the footprint.
## - `wall_size` > 0 adds a perimeter wall with a `gate_width` gap in the middle of each side
##   in `gate_sides` (0 north, 1 east, 2 south, 3 west); the wall also opens wherever a flag,
##   spawn or vehicle spawn is within `keep_clear` of it.
## - Every piece is a StaticBody3D on the World layer, sunk SINK m into the ground. Name the
##   node "Buildings…" so the map overview draws the footprints (MapOverview.FEATURES).
## Heights come from the map's GrayboxTerrain (group `graybox_terrain`); without one, y = 0.

extends Node3D
class_name GrayboxBuildings

const GROUP: StringName = &"graybox_buildings"
const FLOOR_HEIGHT: float = 3.5
const SHELL_THICKNESS: float = 0.4
const DOOR_WIDTH: float = 2.2
const DOOR_HEIGHT: float = 2.6
const ROOF_THICKNESS: float = 0.3
const WALL_THICKNESS: float = 0.5
const SINK: float = 0.5  ## Metres below the lowest ground under a piece
const MAX_STEP: float = 2.5  ## Skip a building if the ground under it varies more than this
const SHADES: Array[Color] = [Color(0.66, 0.60, 0.50), Color(0.58, 0.54, 0.47), Color(0.72, 0.66, 0.55)]

@export var random_seed: int = 1
@export var lots: Vector2i = Vector2i(4, 4)  ## Columns (x) × rows (z)
@export var lot_size: float = 24.0
@export_range(0.0, 1.0) var fill_chance: float = 0.85
@export var clear_radius: float = 0.0  ## No buildings this close to the centre
@export var keep_clear: float = 8.0  ## Metres kept free around flags, spawns and vehicle spawns
@export var max_floors: int = 3
@export_range(0.0, 1.0) var shell_chance: float = 0.35
@export var wall_size: Vector2 = Vector2.ZERO  ## Perimeter wall (x, z); zero = no wall
@export var wall_height: float = 2.6
@export var gate_width: float = 10.0
@export var gate_sides: PackedInt32Array = PackedInt32Array([0, 2])

var buildings: Array[StaticBody3D] = []
var walls: Array[StaticBody3D] = []

var _terrain: GrayboxTerrain = null
var _markers: Array[Vector2] = []  # local XZ of flags, spawns and vehicle spawns
var _materials: Array[StandardMaterial3D] = []
var _wall_material: StandardMaterial3D


func _enter_tree() -> void:
	add_to_group(GROUP)


func _ready() -> void:
	_terrain = get_tree().get_first_node_in_group(GrayboxTerrain.GROUP) as GrayboxTerrain
	for shade in SHADES:
		_materials.append(_make_material(shade))
	_wall_material = _make_material(Color(0.55, 0.50, 0.42))
	_collect_markers()
	var rng := RandomNumberGenerator.new()
	rng.seed = random_seed
	_build_lots(rng)
	_build_walls()


## Radius around this node that holds every lot and the wall.
func get_bounding_radius() -> float:
	var lots_half := Vector2(lots.x, lots.y) * lot_size * 0.5
	return maxf(lots_half.length(), (wall_size * 0.5).length())


# --- Lots ---

func _build_lots(rng: RandomNumberGenerator) -> void:
	var origin := -Vector2(lots.x - 1, lots.y - 1) * lot_size * 0.5
	for row in range(lots.y):
		for col in range(lots.x):
			# Draw every random number for every lot, so skipping one never shifts the others
			var filled := rng.randf() < fill_chance
			var size := Vector2(rng.randf_range(0.45, 0.75), rng.randf_range(0.45, 0.75)) * lot_size
			var slack := (Vector2.ONE * lot_size - size) * 0.25
			var centre := origin + Vector2(col, row) * lot_size + Vector2(rng.randf_range(-slack.x, slack.x), rng.randf_range(-slack.y, slack.y))
			var floors := rng.randi_range(1, maxi(max_floors, 1))
			var shell := rng.randf() < shell_chance and minf(size.x, size.y) >= 8.0
			var door_side := rng.randi_range(0, 3)
			var shade := rng.randi_range(0, SHADES.size() - 1)
			if not filled or not _lot_is_free(centre, size):
				continue
			var ground := _ground_range(centre, size)
			if ground.y - ground.x > MAX_STEP:
				continue
			var body := _make_body("Building%d" % buildings.size(), centre, ground.x - SINK)
			var height := FLOOR_HEIGHT + SINK if shell else floors * FLOOR_HEIGHT + SINK
			if shell:
				_add_shell(body, size, height, door_side, _materials[shade])
			else:
				_add_box(body, Vector3(0.0, height * 0.5, 0.0), Vector3(size.x, height, size.y), _materials[shade])
			buildings.append(body)


func _lot_is_free(centre: Vector2, size: Vector2) -> bool:
	var rect := Rect2(centre - size * 0.5, size)
	if clear_radius > 0.0 and _rect_distance(rect, Vector2.ZERO) < clear_radius:
		return false
	for m in _markers:
		if _rect_distance(rect, m) < keep_clear:
			return false
	if wall_size != Vector2.ZERO:
		var inner := wall_size * 0.5 - Vector2.ONE * (WALL_THICKNESS + 3.0)
		if absf(centre.x) + size.x * 0.5 > inner.x or absf(centre.y) + size.y * 0.5 > inner.y:
			return false
	return true


## Hollow one-room building: four walls, a door gap in one, and a roof.
func _add_shell(body: StaticBody3D, size: Vector2, height: float, door_side: int, mat: StandardMaterial3D) -> void:
	var t := SHELL_THICKNESS
	var wall_h := height - ROOF_THICKNESS
	# North / south walls span the full width, east / west fit between them
	var sides := [
		[Vector3(0.0, 0.0, -size.y * 0.5 + t * 0.5), size.x, Vector3.RIGHT],
		[Vector3(size.x * 0.5 - t * 0.5, 0.0, 0.0), size.y - 2.0 * t, Vector3.BACK],
		[Vector3(0.0, 0.0, size.y * 0.5 - t * 0.5), size.x, Vector3.RIGHT],
		[Vector3(-size.x * 0.5 + t * 0.5, 0.0, 0.0), size.y - 2.0 * t, Vector3.BACK],
	]
	for side in range(4):
		var centre: Vector3 = sides[side][0]
		var length: float = sides[side][1]
		var along: Vector3 = sides[side][2]
		var pieces: Array[Vector2] = [Vector2(-length * 0.5, length * 0.5)]  # intervals along the wall
		if side == door_side:
			pieces = [Vector2(-length * 0.5, -DOOR_WIDTH * 0.5), Vector2(DOOR_WIDTH * 0.5, length * 0.5)]
			var lintel_h := wall_h - (DOOR_HEIGHT + SINK)
			if lintel_h > 0.05:
				_add_box(body, centre + Vector3.UP * (wall_h - lintel_h * 0.5), _wall_box(along, DOOR_WIDTH, lintel_h, t), mat)
		for piece in pieces:
			var piece_len := piece.y - piece.x
			if piece_len > 0.05:
				_add_box(body, centre + along * (piece.x + piece_len * 0.5) + Vector3.UP * wall_h * 0.5, _wall_box(along, piece_len, wall_h, t), mat)
	_add_box(body, Vector3(0.0, height - ROOF_THICKNESS * 0.5, 0.0), Vector3(size.x, ROOF_THICKNESS, size.y), mat)


static func _wall_box(along: Vector3, length: float, height: float, thickness: float) -> Vector3:
	if along == Vector3.RIGHT:
		return Vector3(length, height, thickness)
	return Vector3(thickness, height, length)


# --- Perimeter wall ---

func _build_walls() -> void:
	if wall_size.x <= 0.0 or wall_size.y <= 0.0:
		return
	var half := wall_size * 0.5
	# Each side: its middle (local XZ), its direction and its length
	var sides := [
		[Vector2(0.0, -half.y), Vector2.RIGHT, wall_size.x + WALL_THICKNESS],
		[Vector2(half.x, 0.0), Vector2.DOWN, wall_size.y - WALL_THICKNESS],
		[Vector2(0.0, half.y), Vector2.RIGHT, wall_size.x + WALL_THICKNESS],
		[Vector2(-half.x, 0.0), Vector2.DOWN, wall_size.y - WALL_THICKNESS],
	]
	for side in range(4):
		var mid: Vector2 = sides[side][0]
		var dir: Vector2 = sides[side][1]
		var length: float = sides[side][2]
		var cuts: Array[Vector2] = []
		if gate_sides.has(side):
			cuts.append(Vector2(-gate_width * 0.5, gate_width * 0.5))
		for m in _markers:
			var rel := m - mid
			var along := rel.dot(dir)
			if absf(rel.dot(dir.orthogonal())) < keep_clear and absf(along) < length * 0.5 + keep_clear:
				cuts.append(Vector2(along - keep_clear, along + keep_clear))
		for piece in _subtract(Vector2(-length * 0.5, length * 0.5), cuts):
			var piece_len := piece.y - piece.x
			if piece_len < 1.0:
				continue
			var centre := mid + dir * (piece.x + piece_len * 0.5)
			var ground := _ground_range(centre, Vector2(piece_len, WALL_THICKNESS) if dir == Vector2.RIGHT else Vector2(WALL_THICKNESS, piece_len))
			var body := _make_body("Wall%d" % walls.size(), centre, ground.x - SINK)
			var h := wall_height + SINK + (ground.y - ground.x)
			var size := Vector3(piece_len, h, WALL_THICKNESS) if dir == Vector2.RIGHT else Vector3(WALL_THICKNESS, h, piece_len)
			_add_box(body, Vector3(0.0, h * 0.5, 0.0), size, _wall_material)
			walls.append(body)


## `span` minus every interval in `cuts`, as sorted intervals.
static func _subtract(span: Vector2, cuts: Array[Vector2]) -> Array[Vector2]:
	var result: Array[Vector2] = [span]
	for cut in cuts:
		var next: Array[Vector2] = []
		for piece in result:
			if cut.y <= piece.x or cut.x >= piece.y:
				next.append(piece)
				continue
			if cut.x > piece.x:
				next.append(Vector2(piece.x, cut.x))
			if cut.y < piece.y:
				next.append(Vector2(cut.y, piece.y))
		result = next
	return result


# --- Helpers ---

func _collect_markers() -> void:
	_markers.clear()
	for group: StringName in [CapturePoint.GROUP, SpawnPoint.GROUP, VehicleSpawn.GROUP]:
		for node in get_tree().get_nodes_in_group(group):
			var n3 := node as Node3D
			if n3:
				var local := to_local(n3.global_position)
				_markers.append(Vector2(local.x, local.z))


## Lowest and highest ground (x, y) under a local rectangle, from its corners and centre.
func _ground_range(centre: Vector2, size: Vector2) -> Vector2:
	var lo := INF
	var hi := -INF
	for f: Vector2 in [Vector2.ZERO, Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5)]:
		var p := centre + size * f
		var g := _ground_local(p)
		lo = minf(lo, g)
		hi = maxf(hi, g)
	return Vector2(lo, hi)


## Ground height under local XZ `p`, in this node's local Y.
func _ground_local(p: Vector2) -> float:
	var world := to_global(Vector3(p.x, 0.0, p.y))
	var h := _terrain.height_at(world.x, world.z) if _terrain else 0.0
	return to_local(Vector3(world.x, h, world.z)).y


func _make_body(body_name: String, centre: Vector2, base_y: float) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = body_name
	body.position = Vector3(centre.x, base_y, centre.y)
	add_child(body)
	return body


func _add_box(body: StaticBody3D, centre: Vector3, size: Vector3, mat: StandardMaterial3D) -> void:
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	box_mesh.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = box_mesh
	mi.position = centre
	body.add_child(mi)
	var box := BoxShape3D.new()
	box.size = size
	var cs := CollisionShape3D.new()
	cs.shape = box
	cs.position = centre
	body.add_child(cs)


static func _make_material(c: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = c
	mat.roughness = 0.9
	return mat


## Distance from point `p` to rectangle `r` (0 inside).
static func _rect_distance(r: Rect2, p: Vector2) -> float:
	var dx := maxf(maxf(r.position.x - p.x, 0.0), p.x - r.end.x)
	var dy := maxf(maxf(r.position.y - p.y, 0.0), p.y - r.end.y)
	return Vector2(dx, dy).length()
