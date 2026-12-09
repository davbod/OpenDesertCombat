## HmmwvModel — the utility vehicle's look: an M1025-style armament carrier (1991 USMC) built from
## flat-shaded primitives in code, original geometry. The body is ONE mesh coloured per vertex
## (one draw call, one material), and each wheel shares one tyre-and-rim mesh.
##
## Frame: the VehicleBody3D's, front -Z, driver on the left (-X). The ground sits at GROUND_Y: where
## it is when the vehicle stands on its springs (fully extended the tyres reach 0.14 m lower: attach
## -0.1 m, rest length 0.22 m, radius 0.46 m), so the wheels sit under the fenders. Heights below
## are measured from the ground (`h`) and read like the real vehicle's: a high, long hood (1.2 m at
## the nose, 1.36 m at the windscreen), a short near-upright windscreen up to the 1.83 m roof, and
## slab sides with the cab flush with the fenders. The wheels stand where the real ones do (3.3 m
## wheelbase, 1.82 m track), so the body is the real 4.6 m long and 2.16 m wide; lengths below are
## measured from the front axle (_z).

extends RefCounted
class_name HmmwvModel

const GROUND_Y: float = -0.64
const AXLE_Z: float = 1.65  ## Axles at ±AXLE_Z: the real 3.3 m wheelbase (humvee.tscn's wheels)
const TRACK_HALF: float = 0.91  ## Wheels at ±TRACK_HALF: the real 1.82 m track
const TYRE_WIDTH: float = 0.31
const HALF_WIDTH: float = 1.08  ## Hood and fenders: the real 2.16 m, over the tyres' outer faces
const CAB_HALF: float = 1.05  ## Doors and roof, a hair inside the fenders
const CORE_HALF: float = 0.72  ## Engine bay and cargo bed between the tyres' inner faces

const PAINT := Color(0.74, 0.65, 0.45)  ## Desert tan, as before
const PAINT_DARK := Color(0.56, 0.49, 0.34)  ## Shaded trim: seams, louvres, door outlines
const BLACK := Color(0.11, 0.11, 0.10)  ## Grille, frame, bumpers, gun
const GLASS := Color(0.07, 0.08, 0.09)
const LAMP := Color(0.86, 0.85, 0.74)
const AMBER := Color(0.85, 0.45, 0.08)
const TAIL := Color(0.62, 0.08, 0.06)
const TYRE := Color(0.13, 0.13, 0.13)
const RIM := Color(0.20, 0.20, 0.17)  ## Steel wheel, painted dark
const AMMO := Color(0.30, 0.33, 0.22)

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


## The shared wheel mesh: a tyre along Y (the wheel nodes turn it onto X), its steel rim set into
## each side; nothing stands proud of the sidewall.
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

## z in the vehicle frame for d metres behind the front axle.
static func _z(d: float) -> float:
	return -AXLE_Z + d


static func _build_body() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var nose := _z(-0.47)  # grille face, just clear of the front tyres
	var cowl := _z(0.98)  # windscreen base
	var screen_top := _z(1.07)
	var shell := _z(2.88)  # the roof ends, the rear deck slopes down
	var tail := _z(4.05)
	var arch_f := -AXLE_Z + 0.50  # just behind the front tyre
	var arch_r := AXLE_Z - 0.50  # just ahead of the rear tyre

	# Hood and front fenders: one slab the full width over the tyres, the nose sloping down to the
	# grille. Below it, between the tyres, the engine bay reaches down to the bumper.
	_prism(st, [Vector2(nose, 0.98), Vector2(nose, 1.08), Vector2(nose + 0.20, 1.20), Vector2(cowl, 1.36), Vector2(cowl, 0.98)], HALF_WIDTH, PAINT)
	_prism(st, [Vector2(nose, 0.58), Vector2(nose, 0.98), Vector2(cowl, 0.98), Vector2(cowl, 0.58)], CORE_HALF, PAINT)
	# Cab: slab door sides down to the rocker, a short upright windscreen, a flat roof; the lower
	# rear corner steps up over the rear tyre
	_prism(st, [Vector2(cowl, 0.50), Vector2(cowl, 1.36), Vector2(screen_top, 1.83), Vector2(shell, 1.83),
		Vector2(shell, 0.98), Vector2(arch_r, 0.50)], CAB_HALF, PAINT)
	# The cab's lower front, between the front tyre and the door
	_prism(st, [Vector2(arch_f, 0.50), Vector2(arch_f, 0.98), Vector2(cowl, 0.98), Vector2(cowl, 0.50)], CAB_HALF, PAINT)
	# Rear shell: the roof slopes down to the tail over the rear fenders; the cargo bed between the
	# tyres below it
	_prism(st, [Vector2(shell, 0.98), Vector2(shell, 1.83), Vector2(shell + 0.12, 1.83), Vector2(tail, 1.22), Vector2(tail, 0.98)], HALF_WIDTH, PAINT)
	_prism(st, [Vector2(arch_r, 0.58), Vector2(arch_r, 0.98), Vector2(tail, 0.98), Vector2(tail, 0.58)], CORE_HALF, PAINT)
	# Frame rails
	_box(st, Vector3(0.0, 0.0, (nose + tail) * 0.5), 0.55, 0.40, 0.58, tail - nose, BLACK)

	# Windscreen: two panes on the upright face
	var a := Vector2(cowl, 1.36)
	var b := Vector2(screen_top, 1.83)
	for side: float in [-1.0, 1.0]:
		_slanted_pane(st, a, b, 0.12, 0.90, side * 0.07, side * (CAB_HALF - 0.10), GLASS)

	# Sides: door windows, door seams, a belt line, mirrors on the cowl
	var door_f := _z(1.05)
	var door_m := _z(1.90)
	var door_r := AXLE_Z - 0.52  # the rear door ends ahead of the rear wheel arch
	for side: float in [-1.0, 1.0]:
		var x := side * CAB_HALF
		_panel(st, x, side, door_f + 0.10, door_m - 0.08, 1.42, 1.72, GLASS)
		_panel(st, x, side, door_m + 0.08, door_r - 0.10, 1.42, 1.72, GLASS)
		for dz: float in [door_f, door_m, door_r]:
			_panel(st, x, side, dz - 0.015, dz + 0.015, 0.52, 1.80, PAINT_DARK)
		_panel(st, x, side, door_f, door_r, 1.33, 1.35, PAINT_DARK)
		_panel(st, x, side, door_f, door_r, 0.50, 0.53, PAINT_DARK)
		_box(st, Vector3(side * (CAB_HALF + 0.05), 0.0, cowl + 0.06), 0.05, 1.46, 1.49, 0.03, BLACK)  # mirror arm
		_box(st, Vector3(side * (CAB_HALF + 0.12), 0.0, cowl + 0.06), 0.07, 1.36, 1.62, 0.03, BLACK)  # mirror

	# Hood: the dark louvred panel ahead of the windscreen
	_hood_strip(st, nose + 0.20, 1.20, cowl, 1.36, -0.95, -0.35, 0.55, 0.92, PAINT_DARK)

	# Front face: the grille between the headlights, turn lights outboard, the bumper below
	var face := nose - 0.006
	_face(st, face, -0.42, 0.42, 0.66, 1.02, BLACK)
	for i in range(8):
		var gx := -0.37 + 0.105 * i
		_face(st, face - 0.004, gx - 0.02, gx + 0.02, 0.68, 1.00, PAINT_DARK)
	for side: float in [-1.0, 1.0]:
		_face(st, face, side * 0.50, side * 0.66, 0.76, 0.92, LAMP)
		_face(st, face, side * 0.82, side * 0.94, 0.92, 1.00, AMBER)
	_box(st, Vector3(0.0, 0.0, nose - 0.04), 1.0, 0.44, 0.60, 0.08, BLACK)

	# Rear: the cargo door outline, tail lights, the bumper
	var back := tail + 0.006
	_face(st, back, -0.70, 0.70, 0.66, 1.18, PAINT_DARK)
	_face(st, back + 0.004, -0.66, 0.66, 0.70, 1.14, PAINT)
	for side: float in [-1.0, 1.0]:
		_face(st, back, side * 0.78, side * 0.94, 0.96, 1.08, TAIL)
	_box(st, Vector3(0.0, 0.0, tail + 0.04), 0.95, 0.46, 0.60, 0.08, BLACK)

	# Roof: ring mount with a heavy machine gun on its pintle (1991: no gunner's shield)
	var ring_z := _z(2.15)
	for i in range(14):
		var ang := TAU * i / 14.0
		var c := Vector3(cos(ang) * 0.52, 0.0, ring_z + sin(ang) * 0.52)
		_box_rot(st, c, Vector2(0.06, 0.25), 1.83, 1.92, ang, BLACK)
	var pz := ring_z - 0.52
	_cylinder_y(st, Vector3(0.0, 0.0, pz), 0.035, 1.92, 2.30, 8, BLACK)
	_box(st, Vector3(0.0, 0.0, pz + 0.05), 0.10, 2.26, 2.44, 0.62, BLACK)  # receiver
	_box(st, Vector3(0.0, 0.0, pz + 0.40), 0.05, 2.28, 2.38, 0.08, BLACK)  # spade grips
	_cylinder_z(st, Vector3(0.0, GROUND_Y + 2.36, pz - 1.31), 0.035, 1.05, 8, BLACK)  # barrel
	_cylinder_z(st, Vector3(0.0, GROUND_Y + 2.36, pz - 0.62), 0.055, 0.36, 8, BLACK)  # barrel jacket
	_box(st, Vector3(-0.16, 0.0, pz + 0.02), 0.06, 2.22, 2.40, 0.30, AMMO)  # ammo can

	# Whip antennas at the rear corners
	for side: float in [-1.0, 1.0]:
		_cylinder_y(st, Vector3(side * 0.9, 0.0, tail - 0.25), 0.012, 1.25, 3.5, 5, BLACK)

	var mesh := st.commit()
	mesh.surface_set_material(0, material())
	return mesh


# --- Wheel ---

static func _build_wheel() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := 0.46
	var w := TYRE_WIDTH
	var rim := 0.27  # the steel rim's radius, inside the sidewall
	var dish := 0.05  # how far the rim sits in from the sidewall
	_ring_y(st, r, -w * 0.5, w * 0.5, 20, TYRE, true)  # tread
	for s: float in [-1.0, 1.0]:
		var side_face := s * w * 0.5
		_annulus_y(st, side_face, rim, r, 20, TYRE, s)  # sidewall
		_ring_y(st, rim, side_face - s * dish, side_face, 20, TYRE, false)  # the lip down into the dish
		_disk_y(st, side_face - s * dish, rim, 20, RIM, s)  # rim face, set in
		_annulus_y(st, side_face - s * (dish - 0.012), 0.09, 0.12, 12, BLACK, s)  # hub ring, still set in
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


## A ring between radii r0 and r1 at height y, facing `facing` (+1 up, -1 down).
static func _annulus_y(st: SurfaceTool, y: float, r0: float, r1: float, seg: int, col: Color, facing: float) -> void:
	var inside := Vector3(0.0, y - facing, 0.0)
	var up := Vector3(0.0, y, 0.0)
	for i in range(seg):
		var c0 := Vector3(cos(TAU * i / seg), 0.0, sin(TAU * i / seg))
		var c1 := Vector3(cos(TAU * (i + 1) / seg), 0.0, sin(TAU * (i + 1) / seg))
		_quad(st, up + c0 * r0, up + c1 * r0, up + c1 * r1, up + c0 * r1, inside, col)


## A flat panel across X on the front (z < 0) or back face at z: x0..x1, ground heights h0..h1.
static func _face(st: SurfaceTool, z: float, x0: float, x1: float, h0: float, h1: float, col: Color) -> void:
	var inside := Vector3((x0 + x1) * 0.5, GROUND_Y + h0, z + (1.0 if z < 0.0 else -1.0))
	_quad(st, Vector3(x0, GROUND_Y + h0, z), Vector3(x1, GROUND_Y + h0, z), Vector3(x1, GROUND_Y + h1, z), Vector3(x0, GROUND_Y + h1, z), inside, col)


## A strip lying on the sloped hood from (z0, h0) to (z1, h1): x0..x1 across, t0..t1 along it.
static func _hood_strip(st: SurfaceTool, z0: float, h0: float, z1: float, h1: float, x0: float, x1: float, t0: float, t1: float, col: Color) -> void:
	var p := Vector2(z0, h0).lerp(Vector2(z1, h1), t0)
	var q := Vector2(z0, h0).lerp(Vector2(z1, h1), t1)
	var lift := 0.006
	var inside := Vector3((x0 + x1) * 0.5, GROUND_Y + p.y - 1.0, p.x)
	_quad(st, Vector3(x0, GROUND_Y + p.y + lift, p.x), Vector3(x1, GROUND_Y + p.y + lift, p.x),
		Vector3(x1, GROUND_Y + q.y + lift, q.x), Vector3(x0, GROUND_Y + q.y + lift, q.x), inside, col)
