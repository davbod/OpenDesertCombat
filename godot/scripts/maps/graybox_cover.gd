## GrayboxCover — scattered cover along the routes between flags, generated at load from a
## fixed seed: rocks, earth berms, sandbag walls and small concrete bunkers.
##
## - Routes: every pair of flags (main bases included) at most `link_distance` apart. Along
##   each, one candidate every `step` m, pushed up to `lateral` m to either side.
## - A candidate is dropped if it lands on a flat pad (bases, flags, runway: the terrain's
##   pads), within `keep_clear` of a flag, spawn or vehicle spawn, within a GrayboxBuildings'
##   radius, outside the MapArea, or within `min_gap` of earlier cover.
## - Berms and sandbags face along the route (across the line of fire); everything is tilted
##   to the ground and sunk into it a little, so nothing floats on a slope.
## - Every piece is a StaticBody3D on the World layer, child of this node.
## Heights come from the map's GrayboxTerrain (group `graybox_terrain`); without one, y = 0.

extends Node3D
class_name GrayboxCover

enum Kind { ROCK, BERM, SANDBAGS, BUNKER }

const KIND_WEIGHTS: Array[float] = [0.45, 0.25, 0.18, 0.12]  ## Rock, berm, sandbags, bunker

@export var random_seed: int = 7
@export var step: float = 40.0
@export var lateral: float = 70.0
@export var link_distance: float = 1100.0
@export var keep_clear: float = 25.0
@export var min_gap: float = 12.0

var items: Array[StaticBody3D] = []
var counts: Dictionary = {}  # Kind -> number placed

var _terrain: GrayboxTerrain = null
var _area: MapArea = null
var _markers: Array[Vector2] = []
var _towns: Array[Vector3] = []  # x, z, radius
var _placed: Array[Vector2] = []
var _materials: Dictionary = {}  # Kind -> StandardMaterial3D


func _ready() -> void:
	_terrain = get_tree().get_first_node_in_group(GrayboxTerrain.GROUP) as GrayboxTerrain
	_area = get_tree().get_first_node_in_group(MapArea.GROUP) as MapArea
	_materials = {
		Kind.ROCK: _make_material(Color(0.55, 0.45, 0.34)),
		Kind.BERM: _make_material(Color(0.74, 0.63, 0.45)),
		Kind.SANDBAGS: _make_material(Color(0.66, 0.60, 0.44)),
		Kind.BUNKER: _make_material(Color(0.50, 0.49, 0.46)),
	}
	for kind: int in Kind.values():
		counts[kind] = 0
	_collect_obstacles()
	var rng := RandomNumberGenerator.new()
	rng.seed = random_seed
	for route in get_routes():
		_scatter_route(route[0], route[1], rng)


## Pairs [from, to] (world XZ) of flags at most link_distance apart, in a fixed order.
func get_routes() -> Array[Array]:
	var flags: Array[Vector2] = []
	for node in get_tree().get_nodes_in_group(CapturePoint.GROUP):
		var flag := node as Node3D
		if flag:
			flags.append(Vector2(flag.global_position.x, flag.global_position.z))
	var routes: Array[Array] = []
	for a in range(flags.size()):
		for b in range(a + 1, flags.size()):
			if flags[a].distance_to(flags[b]) <= link_distance:
				routes.append([flags[a], flags[b]])
	return routes


func _scatter_route(from: Vector2, to: Vector2, rng: RandomNumberGenerator) -> void:
	var length := from.distance_to(to)
	var dir := (to - from) / maxf(length, 0.001)
	var side := dir.orthogonal()
	var n := maxi(int(length / step), 1)
	for k in range(1, n):
		# Draw every number first, so a dropped candidate never shifts the next ones
		var along := (float(k) + rng.randf_range(-0.3, 0.3)) * length / n
		var off := rng.randf_range(-lateral, lateral)
		var kind := _pick_kind(rng.randf())
		var size_roll := Vector3(rng.randf(), rng.randf(), rng.randf())
		var yaw_jitter := rng.randf_range(-0.35, 0.35)
		var p := from + dir * along + side * off
		if not _is_free(p):
			continue
		var yaw := atan2(-side.y, side.x) + yaw_jitter  # long side across the route
		if kind == Kind.ROCK:
			yaw = size_roll.x * TAU
		_place(kind, p, yaw, size_roll)


func _is_free(p: Vector2) -> bool:
	if _area and not _area.contains(Vector3(p.x, 0.0, p.y)):
		return false
	if _terrain and _terrain.pad_weight_at(p.x, p.y) > 0.0:
		return false
	for m in _markers:
		if m.distance_to(p) < keep_clear:
			return false
	for town in _towns:
		if Vector2(town.x, town.y).distance_to(p) < town.z:
			return false
	for q in _placed:
		if q.distance_to(p) < min_gap:
			return false
	return true


func _place(kind: Kind, p: Vector2, yaw: float, roll: Vector3) -> void:
	var size: Vector3
	var sink: float
	var mesh: Mesh
	match kind:
		Kind.ROCK:
			size = Vector3(lerpf(1.5, 4.5, roll.y), lerpf(1.2, 3.0, roll.z), lerpf(1.5, 4.0, roll.x))
			sink = size.y * 0.3
		Kind.BERM:
			size = Vector3(lerpf(12.0, 22.0, roll.y), lerpf(1.6, 2.4, roll.z), 5.0)
			sink = 0.3
			var prism := PrismMesh.new()
			prism.size = size
			mesh = prism
		Kind.SANDBAGS:
			size = Vector3(lerpf(4.0, 7.0, roll.y), 1.1, 0.9)
			sink = 0.15
		Kind.BUNKER:
			size = Vector3(6.0, 2.6, 5.0)
			sink = 0.6
	if mesh == null:
		var box := BoxMesh.new()
		box.size = size
		mesh = box
	(mesh as PrimitiveMesh).material = _materials[kind]
	var ground := _terrain.height_at(p.x, p.y) if _terrain else 0.0
	var up := _terrain.normal_at(p.x, p.y) if _terrain else Vector3.UP
	var rot := Basis(Quaternion(Vector3.UP, up)) * Basis(Vector3.UP, yaw)
	var body := StaticBody3D.new()
	body.name = "%s%d" % [Kind.keys()[kind].capitalize(), items.size()]
	body.add_to_group(CoverFinder.GROUP)
	body.set_meta(CoverFinder.RADIUS_META, maxf(size.x, size.z) * 0.5)
	add_child(body)
	body.global_transform = Transform3D(rot, Vector3(p.x, ground, p.y) + rot.y * (size.y * 0.5 - sink))
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	body.add_child(mi)
	var cs := CollisionShape3D.new()
	cs.shape = mesh.create_convex_shape() if kind == Kind.BERM else _box_shape(size)
	body.add_child(cs)
	items.append(body)
	_placed.append(p)
	counts[kind] += 1


func _pick_kind(roll: float) -> Kind:
	var acc := 0.0
	for i in range(KIND_WEIGHTS.size()):
		acc += KIND_WEIGHTS[i]
		if roll < acc:
			return i as Kind
	return Kind.ROCK


func _collect_obstacles() -> void:
	for group: StringName in [CapturePoint.GROUP, SpawnPoint.GROUP, VehicleSpawn.GROUP]:
		for node in get_tree().get_nodes_in_group(group):
			var n3 := node as Node3D
			if n3:
				_markers.append(Vector2(n3.global_position.x, n3.global_position.z))
	for node in get_tree().get_nodes_in_group(GrayboxBuildings.GROUP):
		var town := node as GrayboxBuildings
		if town:
			_towns.append(Vector3(town.global_position.x, town.global_position.z, town.get_bounding_radius() + keep_clear))


static func _box_shape(size: Vector3) -> BoxShape3D:
	var box := BoxShape3D.new()
	box.size = size
	return box


static func _make_material(c: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = c
	mat.roughness = 0.95
	return mat
