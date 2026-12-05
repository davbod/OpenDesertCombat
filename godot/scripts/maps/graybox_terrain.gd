## GrayboxTerrain — the ground of a graybox map, built at load from a short, hand-tunable list
## of shapes, so the heights are data in the scene and not a committed heightmap file.
##
## - `hills`: smooth bumps added together. Each is a capsule: a point `at`, or a segment
##   `at` → `to` for a ridge, with a `radius` and a `height` (negative = a wadi or a pit).
##   The profile is height × (1 − (d / radius)²)², flat at the top and at the foot, so the
##   steepest slope is about atan(1.54 × height / radius): keep height / radius ≤ 0.3 for
##   ≤ 25° (driveable), use ≥ 0.45 (≈ 35°) for a steep ridge that is cover.
## - `pads`: flat ground, applied after the hills in list order: inside `radius` of the point
##   or segment the ground is exactly `height`, then it blends back over `blend` metres
##   (smoothstep). Bases, flags and the runway sit on pads, so their markers sit at a known
##   height.
## - The grid is square, `grid_size` × `grid_size` vertices `spacing` m apart, centred on this
##   node (2^n + 1 vertices, square: the safest shape for a heightfield in Godot Physics and Jolt). The outer
##   ring is kept at 0, and flat ground (top at y = 0) frames the grid out to `outer_size`, so
##   jets and stray vehicles never run out of ground.
## - The mesh and the HeightMapShape3D collision come from the same heights and the same
##   triangle split (the p10–p01 diagonal), so height_at() is what both the eye and the physics
##   see.
## Place it at the origin with no rotation; height_at() works in world X/Z. It is a @tool
## script, so the editor shows the ground and rebuilds it when a hill or pad list changes.

@tool
extends StaticBody3D
class_name GrayboxTerrain

const GROUP: StringName = &"graybox_terrain"
const OUTER_THICKNESS: float = 1.0
const CHUNK_CELLS: int = 128  ## Cells per side of one mesh chunk (culled separately)

@export var grid_size: int = 2049  ## Vertices per side; 2^n + 1
@export var spacing: float = 2.0  ## Metres between vertices (8 m facets jolted vehicles at every crease)
@export var hills: Array[Dictionary] = []:  ## {"at": Vector2, "to": Vector2 (optional), "radius": float, "height": float}
	set(value):
		hills = value
		_rebuild_in_editor()
@export var pads: Array[Dictionary] = []:  ## {"at": Vector2, "to": Vector2 (optional), "radius": float, "height": float, "blend": float}
	set(value):
		pads = value
		_rebuild_in_editor()
@export var outer_size: float = 8000.0  ## Side of the flat square of ground around the grid
@export var material: Material

var heights: PackedFloat32Array = PackedFloat32Array()  ## grid_size², row-major: index = z * grid_size + x
var _built: bool = false


func _enter_tree() -> void:
	add_to_group(GROUP)


func _ready() -> void:
	build()


## Builds the heights, the mesh, the collision and the outer ground once. Other scripts may
## call it early (height_at() does), so props can be placed before this node's _ready.
func build() -> void:
	if _built:
		return
	_built = true
	heights = compute_heights()
	_build_mesh()
	_build_collision()
	_build_outer_ground()


## In the editor, an edited hill or pad list rebuilds the ground at once (in game the lists
## are fixed after load).
func _rebuild_in_editor() -> void:
	if not (Engine.is_editor_hint() and _built and is_inside_tree()):
		return
	for child in get_children():
		if child.owner == null:
			remove_child(child)
			child.free()
	_built = false
	build()


## Half the side of the grid in metres.
func get_half_extent() -> float:
	return float(grid_size - 1) * spacing * 0.5


## The heights for the current hills and pads, without touching the scene.
func compute_heights() -> PackedFloat32Array:
	var n := grid_size
	var h := PackedFloat32Array()
	h.resize(n * n)
	h.fill(0.0)
	for hill in hills:
		var a: Vector2 = hill.get("at", Vector2.ZERO)
		var b: Vector2 = hill.get("to", a)
		var r: float = maxf(float(hill.get("radius", 50.0)), 0.01)
		var top: float = float(hill.get("height", 10.0))
		var cells := _cell_range(a, b, r)
		for j in range(cells.position.y, cells.end.y):
			for i in range(cells.position.x, cells.end.x):
				var d := _segment_distance(_grid_to_world(i, j), a, b)
				if d < r:
					var t := d / r
					var s := 1.0 - t * t
					h[j * n + i] += top * s * s
	for pad in pads:
		var a: Vector2 = pad.get("at", Vector2.ZERO)
		var b: Vector2 = pad.get("to", a)
		var r: float = float(pad.get("radius", 30.0))
		var blend: float = maxf(float(pad.get("blend", 30.0)), 0.01)
		var level: float = float(pad.get("height", 0.0))
		var cells := _cell_range(a, b, r + blend)
		for j in range(cells.position.y, cells.end.y):
			for i in range(cells.position.x, cells.end.x):
				var w := _pad_weight(_segment_distance(_grid_to_world(i, j), a, b), r, blend)
				if w > 0.0:
					var k := j * n + i
					h[k] = lerpf(h[k], level, w)
	return h


## Ground height at world (x, z), interpolated on the same triangles as the mesh and the
## collision. 0 outside the grid (the outer ground).
func height_at(x: float, z: float) -> float:
	build()
	var g := _world_to_grid(x, z)
	if g.x < 0.0 or g.y < 0.0 or g.x > grid_size - 1 or g.y > grid_size - 1:
		return 0.0
	var i := mini(int(g.x), grid_size - 2)
	var j := mini(int(g.y), grid_size - 2)
	var fx := g.x - i
	var fz := g.y - j
	var h00 := heights[j * grid_size + i]
	var h10 := heights[j * grid_size + i + 1]
	var h01 := heights[(j + 1) * grid_size + i]
	var h11 := heights[(j + 1) * grid_size + i + 1]
	if fx + fz <= 1.0:
		return h00 + (h10 - h00) * fx + (h01 - h00) * fz
	return h11 + (h01 - h11) * (1.0 - fx) + (h10 - h11) * (1.0 - fz)


## Up vector of the triangle under world (x, z).
func normal_at(x: float, z: float) -> Vector3:
	build()
	var g := _world_to_grid(x, z)
	if g.x < 0.0 or g.y < 0.0 or g.x > grid_size - 1 or g.y > grid_size - 1:
		return Vector3.UP
	var i := mini(int(g.x), grid_size - 2)
	var j := mini(int(g.y), grid_size - 2)
	var h00 := heights[j * grid_size + i]
	var h10 := heights[j * grid_size + i + 1]
	var h01 := heights[(j + 1) * grid_size + i]
	var h11 := heights[(j + 1) * grid_size + i + 1]
	var dx := h10 - h00
	var dz := h01 - h00
	if (g.x - i) + (g.y - j) > 1.0:
		dx = h11 - h01
		dz = h11 - h10
	return Vector3(-dx, spacing, -dz).normalized()


## Slope in degrees under world (x, z).
func slope_at(x: float, z: float) -> float:
	return rad_to_deg(normal_at(x, z).angle_to(Vector3.UP))


## How flat-pad the ground at world (x, z) is: 1 inside a pad, falling to 0 across its blend.
func pad_weight_at(x: float, z: float) -> float:
	var p := Vector2(x, z)
	var w := 0.0
	for pad in pads:
		var a: Vector2 = pad.get("at", Vector2.ZERO)
		var b: Vector2 = pad.get("to", a)
		w = maxf(w, _pad_weight(_segment_distance(p, a, b), float(pad.get("radius", 30.0)), maxf(float(pad.get("blend", 30.0)), 0.01)))
	return w


## World position of grid vertex (i, j), on the ground.
func vertex_position(i: int, j: int) -> Vector3:
	build()
	var p := _grid_to_world(i, j)
	return Vector3(p.x, heights[j * grid_size + i], p.y)


# --- Building ---

## Builds the ground as square chunks of CHUNK_CELLS × CHUNK_CELLS cells (one MeshInstance3D
## each, under a `TerrainMesh` node), so the renderer culls the chunks out of view instead of
## drawing millions of triangles at once. Normals come from the whole grid, so chunk edges match.
func _build_mesh() -> void:
	var n := grid_size
	var half := get_half_extent()
	var root := Node3D.new()
	root.name = "TerrainMesh"
	add_child(root)
	var cells := n - 1
	var per := mini(CHUNK_CELLS, cells)
	var chunks := ceili(float(cells) / per)
	for cj in range(chunks):
		for ci in range(chunks):
			var i0 := ci * per
			var j0 := cj * per
			var wi := mini(per, cells - i0)  # cells across this chunk
			var wj := mini(per, cells - j0)
			var side := wi + 1
			var verts := PackedVector3Array()
			var normals := PackedVector3Array()
			verts.resize(side * (wj + 1))
			normals.resize(side * (wj + 1))
			var k := 0
			for j in range(j0, j0 + wj + 1):
				var z := j * spacing - half
				var jm := maxi(j - 1, 0) * n
				var jp := mini(j + 1, n - 1) * n
				var row := j * n
				for i in range(i0, i0 + wi + 1):
					verts[k] = Vector3(i * spacing - half, heights[row + i], z)
					var dx := heights[row + mini(i + 1, n - 1)] - heights[row + maxi(i - 1, 0)]
					var dz := heights[jp + i] - heights[jm + i]
					normals[k] = Vector3(-dx, 2.0 * spacing, -dz).normalized()
					k += 1
			var indices := PackedInt32Array()
			indices.resize(wi * wj * 6)
			var w := 0
			for j in range(wj):
				for i in range(wi):
					var k00 := j * side + i
					var k10 := k00 + 1
					var k01 := k00 + side
					var k11 := k01 + 1
					# Same split as HeightMapShape3D: (p00, p10, p01) and (p10, p11, p01)
					indices[w] = k00
					indices[w + 1] = k10
					indices[w + 2] = k01
					indices[w + 3] = k10
					indices[w + 4] = k11
					indices[w + 5] = k01
					w += 6
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = verts
			arrays[Mesh.ARRAY_NORMAL] = normals
			arrays[Mesh.ARRAY_INDEX] = indices
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			if material:
				mesh.surface_set_material(0, material)
			var mi := MeshInstance3D.new()
			mi.name = "Chunk_%d_%d" % [ci, cj]
			mi.mesh = mesh
			root.add_child(mi)


## World position of grid vertex (i, j) as the generated mesh draws it (read back from its
## chunk), so tests can compare the drawn ground with the collision.
func mesh_vertex(i: int, j: int) -> Vector3:
	var cells := grid_size - 1
	var per := mini(CHUNK_CELLS, cells)
	var ci := mini(i / per, ceili(float(cells) / per) - 1)
	var cj := mini(j / per, ceili(float(cells) / per) - 1)
	var mi := get_node_or_null("TerrainMesh/Chunk_%d_%d" % [ci, cj]) as MeshInstance3D
	if mi == null or mi.mesh == null:
		return Vector3(NAN, NAN, NAN)
	var side := mini(per, cells - ci * per) + 1
	var verts: PackedVector3Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	return mi.global_transform * verts[(j - cj * per) * side + (i - ci * per)]


func _build_collision() -> void:
	var shape := HeightMapShape3D.new()
	shape.map_width = grid_size
	shape.map_depth = grid_size
	# One unit between samples, scaled up uniformly by `spacing` (heights included)
	var data := heights.duplicate()
	for k in range(data.size()):
		data[k] /= spacing
	shape.map_data = data
	var cs := CollisionShape3D.new()
	cs.name = "TerrainCollision"
	cs.shape = shape
	cs.scale = Vector3.ONE * spacing
	add_child(cs)


## Four flat slabs around the grid, top at y = 0, out to outer_size.
func _build_outer_ground() -> void:
	var inner := get_half_extent()
	var outer := maxf(outer_size * 0.5, inner)
	if outer <= inner:
		return
	var band := outer - inner
	var slabs := [
		[Vector3(0.0, 0.0, -(inner + band * 0.5)), Vector3(outer * 2.0, OUTER_THICKNESS, band)],
		[Vector3(0.0, 0.0, inner + band * 0.5), Vector3(outer * 2.0, OUTER_THICKNESS, band)],
		[Vector3(-(inner + band * 0.5), 0.0, 0.0), Vector3(band, OUTER_THICKNESS, inner * 2.0)],
		[Vector3(inner + band * 0.5, 0.0, 0.0), Vector3(band, OUTER_THICKNESS, inner * 2.0)],
	]
	var index := 0
	for slab: Array in slabs:
		var centre: Vector3 = slab[0]
		var size: Vector3 = slab[1]
		centre.y = -OUTER_THICKNESS * 0.5
		var box_mesh := BoxMesh.new()
		box_mesh.size = size
		box_mesh.material = material
		var mi := MeshInstance3D.new()
		mi.name = "OuterGroundMesh%d" % index
		mi.mesh = box_mesh
		mi.position = centre
		add_child(mi)
		var box := BoxShape3D.new()
		box.size = size
		var cs := CollisionShape3D.new()
		cs.name = "OuterGroundCollision%d" % index
		cs.shape = box
		cs.position = centre
		add_child(cs)
		index += 1


# --- Helpers ---

func _grid_to_world(i: int, j: int) -> Vector2:
	var half := get_half_extent()
	return Vector2(i * spacing - half, j * spacing - half)


func _world_to_grid(x: float, z: float) -> Vector2:
	var half := get_half_extent()
	return Vector2((x + half) / spacing, (z + half) / spacing)


## Grid cells (inside the zero border) a capsule of `reach` around a → b can touch.
func _cell_range(a: Vector2, b: Vector2, reach: float) -> Rect2i:
	var lo := _world_to_grid(minf(a.x, b.x) - reach, minf(a.y, b.y) - reach)
	var hi := _world_to_grid(maxf(a.x, b.x) + reach, maxf(a.y, b.y) + reach)
	var i0 := clampi(floori(lo.x), 1, grid_size - 1)
	var j0 := clampi(floori(lo.y), 1, grid_size - 1)
	var i1 := clampi(ceili(hi.x) + 1, 1, grid_size - 1)
	var j1 := clampi(ceili(hi.y) + 1, 1, grid_size - 1)
	return Rect2i(i0, j0, maxi(i1 - i0, 0), maxi(j1 - j0, 0))


static func _segment_distance(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var len_sq := ab.length_squared()
	if len_sq < 0.0001:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
	return p.distance_to(a + ab * t)


static func _pad_weight(d: float, radius: float, blend: float) -> float:
	if d <= radius:
		return 1.0
	if d >= radius + blend:
		return 0.0
	var s := (d - radius) / blend
	return 1.0 - s * s * (3.0 - 2.0 * s)
