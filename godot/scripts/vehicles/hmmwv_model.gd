## HmmwvModel — the utility vehicle's look: an M1025-style armament carrier (1991 USMC) built from
## flat-shaded primitives in code, original geometry. The body is ONE mesh coloured per vertex
## (one draw call, one material), and each wheel shares one tyre-and-hub mesh.
##
## Frame: the VehicleBody3D's, front -Z, driver on the left (-X). The ground sits at GROUND_Y: where
## it is when the vehicle stands on its springs (fully extended the tyres reach 0.14 m lower: attach
## -0.1 m, rest length 0.22 m, radius 0.46 m), so the wheels sit in the arches. Heights below are measured
## from the ground (`h`), so the numbers read like the real vehicle's: 1.83 m to the roof, 2.3 m
## wide across the fender flares, wheels 3.3 m apart on the real one (2.9 m here: the physics
## wheelbase is tuned and stays).

extends RefCounted
class_name HmmwvModel

const GROUND_Y: float = -0.64

const PAINT := Color(0.74, 0.65, 0.45)  ## Desert tan, as before
const PAINT_DARK := Color(0.56, 0.49, 0.34)  ## Shaded trim: seams, louvres, hubs
const BLACK := Color(0.11, 0.11, 0.10)  ## Grille, frame, gun
const GLASS := Color(0.07, 0.08, 0.09)
const STEEL := Color(0.22, 0.22, 0.21)  ## Bumpers, mirrors, ring
const LAMP := Color(0.86, 0.85, 0.74)
const TAIL := Color(0.62, 0.08, 0.06)
const TYRE := Color(0.13, 0.13, 0.13)

static var _body: ArrayMesh = null
static var _wheel: ArrayMesh = null
static var _material: StandardMaterial3D = null


## Dresses a utility vehicle (humvee.tscn): the body on BodyMesh, the wheel on each wheel's Mesh.
static func apply(vehicle: Node3D) -> void:
	var body_mesh := vehicle.get_node_or_null("BodyMesh") as MeshInstance3D
	if body_mesh:
		body_mesh.mesh = body()
	for child in vehicle.get_children():
		if child is VehicleWheel3D:
			var tyre := child.get_node_or_null("Mesh") as MeshInstance3D
			if tyre:
				tyre.mesh = wheel()


## The shared body mesh (built once).
static func body() -> ArrayMesh:
	if _body == null:
		_body = _build_body()
	return _body


## The shared wheel mesh: a tyre along Y (the wheel nodes turn it onto X) with a hub each side.
static func wheel() -> ArrayMesh:
	if _wheel == null:
		_wheel = _build_wheel()
	return _wheel


static func material() -> StandardMaterial3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.roughness = 0.85
	return _material


# --- Body ---

static func _build_body() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Hood and front fenders: one wide slab over the wheels, the engine bay narrower between them
	_prism(st, [Vector2(-2.15, 0.95), Vector2(-2.15, 1.00), Vector2(-0.62, 1.13), Vector2(-0.62, 0.95)], 1.15, PAINT)
	_box(st, Vector3(0.0, 0.0, -1.385), 0.78, 0.55, 0.95, 1.53, PAINT)
	# Cab: the door section reaches down to the rocker; raked windscreen, flat roof
	_prism(st, [Vector2(-0.62, 0.45), Vector2(-0.62, 1.13), Vector2(-0.47, 1.83), Vector2(0.86, 1.83), Vector2(0.86, 0.45)], 0.93, PAINT)
	# Rear shell (hardtop): sloped deck down to the tail, fender flares over the rear wheels
	_prism(st, [Vector2(0.86, 0.95), Vector2(0.86, 1.83), Vector2(1.05, 1.83), Vector2(2.12, 1.32), Vector2(2.12, 0.95)], 0.93, PAINT)
	_box(st, Vector3(0.0, 0.0, 1.49), 1.15, 0.95, 1.03, 1.26, PAINT)
	_box(st, Vector3(0.0, 0.0, 1.49), 0.78, 0.55, 0.95, 1.26, PAINT)
	# Frame and rocker step
	_box(st, Vector3(0.0, 0.0, 0.0), 0.70, 0.40, 0.56, 3.9, BLACK)
	_box(st, Vector3(0.0, 0.0, 0.12), 0.97, 0.42, 0.50, 1.48, STEEL)

	# Windscreen: two panes on the raked face, just proud of it
	var a := Vector2(-0.62, 1.13)
	var b := Vector2(-0.47, 1.83)
	for side: float in [-1.0, 1.0]:
		_slanted_pane(st, a, b, 0.10, 0.92, side * 0.06, side * 0.86, GLASS)
	# Side windows (front and rear doors), door seams, mirrors
	for side: float in [-1.0, 1.0]:
		var x := side * 0.935
		_panel(st, x, side, -0.42, 0.10, 1.32, 1.72, GLASS)
		_panel(st, x, side, 0.24, 0.80, 1.32, 1.72, GLASS)
		_panel(st, x, side, 0.12, 0.15, 0.50, 1.80, PAINT_DARK)
		_panel(st, x, side, 0.85, 0.88, 0.50, 1.80, PAINT_DARK)
		_panel(st, x, side, -0.60, 0.85, 1.08, 1.10, PAINT_DARK)  # belt line
		_box(st, Vector3(side * 1.03, 0.0, -0.56), 0.04, 1.30, 1.34, 0.04, STEEL)  # mirror arm
		_box(st, Vector3(side * 1.08, 0.0, -0.56), 0.03, 1.26, 1.50, 0.16, STEEL)  # mirror

	# Front: grille with slats, headlights, bumper; louvres on the hood
	_box(st, Vector3(0.0, 0.0, -2.16), 0.42, 0.66, 0.97, 0.02, BLACK)
	for i in range(7):
		_box(st, Vector3(-0.33 + 0.11 * i, 0.0, -2.175), 0.018, 0.68, 0.95, 0.01, PAINT_DARK)
	for side: float in [-1.0, 1.0]:
		_box(st, Vector3(side * 0.62, 0.0, -2.165), 0.08, 0.77, 0.93, 0.03, LAMP)
		_box(st, Vector3(side * 0.90, 0.0, -2.165), 0.05, 0.90, 0.96, 0.03, Color(0.85, 0.45, 0.08))
	_box(st, Vector3(0.0, 0.0, -2.215), 1.02, 0.50, 0.64, 0.13, STEEL)
	_box(st, Vector3(-0.38, 0.0, -1.68), 0.22, 1.055, 1.075, 0.55, PAINT_DARK)

	# Rear: bumper, tail lights
	_box(st, Vector3(0.0, 0.0, 2.185), 0.96, 0.54, 0.66, 0.13, STEEL)
	for side: float in [-1.0, 1.0]:
		_box(st, Vector3(side * 0.78, 0.0, 2.13), 0.07, 0.82, 0.96, 0.02, TAIL)

	# Roof: ring mount with a heavy machine gun on its pintle (1991: no gunner's shield)
	var ring := Vector3(0.0, 1.83, 0.28)
	for i in range(14):
		var ang := TAU * i / 14.0
		var c := ring + Vector3(cos(ang), 0.0, sin(ang)) * 0.56
		_box_rot(st, Vector3(c.x, 0.0, c.z), Vector2(0.06, 0.26), 1.83, 1.93, ang, STEEL)
	var pintle := ring + Vector3(0.0, 0.0, -0.56)
	_cylinder_y(st, Vector3(pintle.x, 0.0, pintle.z), 0.035, 1.93, 2.32, 8, BLACK)
	_box(st, Vector3(0.0, 0.0, pintle.z + 0.05), 0.10, 2.28, 2.46, 0.62, BLACK)  # receiver
	_box(st, Vector3(0.0, 0.0, pintle.z + 0.40), 0.05, 2.30, 2.40, 0.08, BLACK)  # spade grips
	_cylinder_z(st, Vector3(0.0, GROUND_Y + 2.38, pintle.z - 1.31), 0.035, 1.05, 8, BLACK)  # barrel
	_cylinder_z(st, Vector3(0.0, GROUND_Y + 2.38, pintle.z - 0.62), 0.055, 0.36, 8, BLACK)  # barrel jacket
	_box(st, Vector3(-0.16, 0.0, pintle.z + 0.02), 0.06, 2.24, 2.42, 0.30, Color(0.30, 0.33, 0.22))  # ammo can

	# Whip antennas at the rear corners
	for side: float in [-1.0, 1.0]:
		_cylinder_y(st, Vector3(side * 0.86, 0.0, 2.0), 0.012, 1.35, 3.6, 5, BLACK)

	var mesh := st.commit()
	mesh.surface_set_material(0, material())
	return mesh


# --- Wheel ---

static func _build_wheel() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := 0.46
	var w := 0.31
	_ring_y(st, r, -w * 0.5, w * 0.5, 18, TYRE, true)
	for s: float in [-1.0, 1.0]:
		_disk_y(st, s * w * 0.5, r * 0.98, 18, TYRE, s)  # sidewall
		_disk_y(st, s * (w * 0.5 + 0.015), 0.25, 12, PAINT_DARK, s)  # hub
		_ring_y(st, 0.25, s * w * 0.5, s * (w * 0.5 + 0.015), 12, PAINT_DARK, true)
		for i in range(8):  # wheel nuts
			var ang := TAU * i / 8.0
			_box_local(st, Vector3(cos(ang) * 0.15, s * (w * 0.5 + 0.022), sin(ang) * 0.15), Vector3(0.025, 0.014, 0.025), BLACK)
	var mesh := st.commit()
	mesh.surface_set_material(0, material())
	return mesh


# --- Primitive helpers (flat-shaded; Godot's front faces wind clockwise) ---

## A triangle facing away from `inside` (a point inside the solid).
static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, inside: Vector3, col: Color) -> void:
	var n := (c - a).cross(b - a)
	if n.length_squared() < 1e-12:
		return
	if n.dot((a + b + c) / 3.0 - inside) < 0.0:
		var t := b
		b = c
		c = t
		n = -n
	n = n.normalized()
	for p: Vector3 in [a, b, c]:
		st.set_color(col)
		st.set_normal(n)
		st.add_vertex(p)


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, inside: Vector3, col: Color) -> void:
	_tri(st, a, b, c, inside, col)
	_tri(st, a, c, d, inside, col)


## An axis box: half-width `hx` across X, from ground height h0 to h1, `lz` long along Z.
static func _box(st: SurfaceTool, centre: Vector3, hx: float, h0: float, h1: float, lz: float, col: Color) -> void:
	var y0 := GROUND_Y + h0
	var y1 := GROUND_Y + h1
	var c := Vector3(centre.x, (y0 + y1) * 0.5, centre.z)
	_box_local(st, c, Vector3(hx, (y1 - y0) * 0.5, lz * 0.5), col)


## An axis box by centre and half extents, in the mesh frame.
static func _box_local(st: SurfaceTool, c: Vector3, half: Vector3, col: Color) -> void:
	var p: Array[Vector3] = []
	for i in range(8):
		p.append(c + Vector3(half.x * (1 if i & 1 else -1), half.y * (1 if i & 2 else -1), half.z * (1 if i & 4 else -1)))
	for f: Array in [[0, 1, 3, 2], [4, 5, 7, 6], [0, 1, 5, 4], [2, 3, 7, 6], [0, 2, 6, 4], [1, 3, 7, 5]]:
		_quad(st, p[f[0]], p[f[1]], p[f[2]], p[f[3]], c, col)


## A box turned `ang` about Y: `size.x` thick radially, `size.y` long tangentially.
static func _box_rot(st: SurfaceTool, centre: Vector3, size: Vector2, h0: float, h1: float, ang: float, col: Color) -> void:
	var radial := Vector3(cos(ang), 0.0, sin(ang)) * size.x * 0.5
	var tangent := Vector3(-sin(ang), 0.0, cos(ang)) * size.y * 0.5
	var y0 := GROUND_Y + h0
	var y1 := GROUND_Y + h1
	var c := Vector3(centre.x, (y0 + y1) * 0.5, centre.z)
	var p: Array[Vector3] = []
	for i in range(8):
		var q := Vector3(centre.x, y1 if i & 2 else y0, centre.z)
		q += radial * (1 if i & 1 else -1) + tangent * (1 if i & 4 else -1)
		p.append(q)
	for f: Array in [[0, 1, 3, 2], [4, 5, 7, 6], [0, 1, 5, 4], [2, 3, 7, 6], [0, 2, 6, 4], [1, 3, 7, 5]]:
		_quad(st, p[f[0]], p[f[1]], p[f[2]], p[f[3]], c, col)


## A side profile (z, ground height) extruded across X to ±half. The profile must be convex.
static func _prism(st: SurfaceTool, prof: Array[Vector2], half: float, col: Color) -> void:
	var centre2 := Vector2.ZERO
	for q in prof:
		centre2 += q
	centre2 /= prof.size()
	var inside := Vector3(0.0, GROUND_Y + centre2.y, centre2.x)
	var left: Array[Vector3] = []
	var right: Array[Vector3] = []
	for q in prof:
		left.append(Vector3(-half, GROUND_Y + q.y, q.x))
		right.append(Vector3(half, GROUND_Y + q.y, q.x))
	for i in range(1, prof.size() - 1):
		_tri(st, left[0], left[i], left[i + 1], inside, col)
		_tri(st, right[0], right[i], right[i + 1], inside, col)
	for i in range(prof.size()):
		var j := (i + 1) % prof.size()
		_quad(st, left[i], left[j], right[j], right[i], inside, col)


## A flat panel on a side face at x (facing `side`): z0..z1, ground heights h0..h1.
static func _panel(st: SurfaceTool, x: float, side: float, z0: float, z1: float, h0: float, h1: float, col: Color) -> void:
	var xo := x + side * 0.006
	var inside := Vector3(x - side, GROUND_Y + h0, z0)
	_quad(st, Vector3(xo, GROUND_Y + h0, z0), Vector3(xo, GROUND_Y + h0, z1), Vector3(xo, GROUND_Y + h1, z1), Vector3(xo, GROUND_Y + h1, z0), inside, col)


## A pane on the raked face from profile point a to b (z, h), from t0 to t1 along it, x0..x1.
static func _slanted_pane(st: SurfaceTool, a: Vector2, b: Vector2, t0: float, t1: float, x0: float, x1: float, col: Color) -> void:
	var d := (b - a).normalized()
	var out := Vector2(-d.y, d.x)  # (z, h): forward and up from the raked face
	if out.x > 0.0:
		out = -out
	var p0 := a.lerp(b, t0) + out * 0.008
	var p1 := a.lerp(b, t1) + out * 0.008
	var inside := Vector3((x0 + x1) * 0.5, GROUND_Y + a.y - out.y, a.x - out.x)
	_quad(st, Vector3(x0, GROUND_Y + p0.y, p0.x), Vector3(x1, GROUND_Y + p0.y, p0.x),
		Vector3(x1, GROUND_Y + p1.y, p1.x), Vector3(x0, GROUND_Y + p1.y, p1.x), inside, col)


## An upright cylinder at (x, z) from ground height h0 to h1.
static func _cylinder_y(st: SurfaceTool, centre: Vector3, r: float, h0: float, h1: float, seg: int, col: Color) -> void:
	var y0 := GROUND_Y + h0
	var y1 := GROUND_Y + h1
	var axis_mid := Vector3(centre.x, (y0 + y1) * 0.5, centre.z)
	for i in range(seg):
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var p0 := Vector3(centre.x + cos(a0) * r, 0.0, centre.z + sin(a0) * r)
		var p1 := Vector3(centre.x + cos(a1) * r, 0.0, centre.z + sin(a1) * r)
		_quad(st, Vector3(p0.x, y0, p0.z), Vector3(p1.x, y0, p1.z), Vector3(p1.x, y1, p1.z), Vector3(p0.x, y1, p0.z), axis_mid, col)
		_tri(st, Vector3(centre.x, y1, centre.z), Vector3(p0.x, y1, p0.z), Vector3(p1.x, y1, p1.z), axis_mid, col)


## A cylinder along Z: from `front` (mesh frame) `length` m backwards (+Z).
static func _cylinder_z(st: SurfaceTool, front: Vector3, r: float, length: float, seg: int, col: Color) -> void:
	var mid := front + Vector3(0.0, 0.0, length * 0.5)
	for i in range(seg):
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var o0 := Vector3(cos(a0) * r, sin(a0) * r, 0.0)
		var o1 := Vector3(cos(a1) * r, sin(a1) * r, 0.0)
		var back := Vector3(0.0, 0.0, length)
		_quad(st, front + o0, front + o1, front + o1 + back, front + o0 + back, mid, col)
		_tri(st, front, front + o0, front + o1, mid, col)


## A tube along Y around the origin, radius r, from y0 to y1 (open ends).
static func _ring_y(st: SurfaceTool, r: float, y0: float, y1: float, seg: int, col: Color, outward: bool) -> void:
	for i in range(seg):
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		var p0 := Vector3(cos(a0) * r, 0.0, sin(a0) * r)
		var p1 := Vector3(cos(a1) * r, 0.0, sin(a1) * r)
		var inside := Vector3(0.0, (y0 + y1) * 0.5, 0.0) if outward else (p0 + p1)
		_quad(st, Vector3(p0.x, y0, p0.z), Vector3(p1.x, y0, p1.z), Vector3(p1.x, y1, p1.z), Vector3(p0.x, y1, p0.z), inside, col)


## A disk at height y facing `facing` (+1 up, -1 down).
static func _disk_y(st: SurfaceTool, y: float, r: float, seg: int, col: Color, facing: float) -> void:
	var inside := Vector3(0.0, y - facing, 0.0)
	for i in range(seg):
		var a0 := TAU * i / seg
		var a1 := TAU * (i + 1) / seg
		_tri(st, Vector3(0.0, y, 0.0), Vector3(cos(a0) * r, y, sin(a0) * r), Vector3(cos(a1) * r, y, sin(a1) * r), inside, col)
