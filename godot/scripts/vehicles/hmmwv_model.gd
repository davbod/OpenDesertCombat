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
	var b := LowPolyBuilder.new(GROUND_Y)

	var nose := _z(-0.47)  # grille face, just clear of the front tyres
	var cowl := _z(0.98)  # windscreen base
	var screen_top := _z(1.07)
	var shell := _z(2.88)  # the roof ends, the rear deck slopes down
	var tail := _z(4.05)
	var arch_f := -AXLE_Z + 0.50  # just behind the front tyre
	var arch_r := AXLE_Z - 0.50  # just ahead of the rear tyre

	# Hood and front fenders: one slab the full width over the tyres, the nose sloping down to the
	# grille. Below it, between the tyres, the engine bay reaches down to the bumper.
	b.prism([Vector2(nose, 0.98), Vector2(nose, 1.08), Vector2(nose + 0.20, 1.20), Vector2(cowl, 1.36), Vector2(cowl, 0.98)], HALF_WIDTH, PAINT)
	b.prism([Vector2(nose, 0.58), Vector2(nose, 0.98), Vector2(cowl, 0.98), Vector2(cowl, 0.58)], CORE_HALF, PAINT)
	# Cab: slab door sides down to the rocker, a short upright windscreen, a flat roof; the lower
	# rear corner steps up over the rear tyre
	b.prism([Vector2(cowl, 0.50), Vector2(cowl, 1.36), Vector2(screen_top, 1.83), Vector2(shell, 1.83),
		Vector2(shell, 0.98), Vector2(arch_r, 0.50)], CAB_HALF, PAINT)
	# The cab's lower front, between the front tyre and the door
	b.prism([Vector2(arch_f, 0.50), Vector2(arch_f, 0.98), Vector2(cowl, 0.98), Vector2(cowl, 0.50)], CAB_HALF, PAINT)
	# Rear shell: the roof slopes down to the tail over the rear fenders; the cargo bed between the
	# tyres below it
	b.prism([Vector2(shell, 0.98), Vector2(shell, 1.83), Vector2(shell + 0.12, 1.83), Vector2(tail, 1.22), Vector2(tail, 0.98)], HALF_WIDTH, PAINT)
	b.prism([Vector2(arch_r, 0.58), Vector2(arch_r, 0.98), Vector2(tail, 0.98), Vector2(tail, 0.58)], CORE_HALF, PAINT)
	# Frame rails
	b.box(Vector3(0.0, 0.0, (nose + tail) * 0.5), 0.55, 0.40, 0.58, tail - nose, BLACK)

	# Windscreen: two panes on the upright face
	var low := Vector2(cowl, 1.36)
	var high := Vector2(screen_top, 1.83)
	for side: float in [-1.0, 1.0]:
		b.slanted_pane(low, high, 0.12, 0.90, side * 0.07, side * (CAB_HALF - 0.10), GLASS)

	# Sides: door windows, door seams, a belt line, mirrors on the cowl
	var door_f := _z(1.05)
	var door_m := _z(1.90)
	var door_r := AXLE_Z - 0.52  # the rear door ends ahead of the rear wheel arch
	for side: float in [-1.0, 1.0]:
		var x := side * CAB_HALF
		b.panel(x, side, door_f + 0.10, door_m - 0.08, 1.42, 1.72, GLASS)
		b.panel(x, side, door_m + 0.08, door_r - 0.10, 1.42, 1.72, GLASS)
		for dz: float in [door_f, door_m, door_r]:
			b.panel(x, side, dz - 0.015, dz + 0.015, 0.52, 1.80, PAINT_DARK)
		b.panel(x, side, door_f, door_r, 1.33, 1.35, PAINT_DARK)
		b.panel(x, side, door_f, door_r, 0.50, 0.53, PAINT_DARK)
		b.box(Vector3(side * (CAB_HALF + 0.05), 0.0, cowl + 0.06), 0.05, 1.46, 1.49, 0.03, BLACK)  # mirror arm
		b.box(Vector3(side * (CAB_HALF + 0.12), 0.0, cowl + 0.06), 0.07, 1.36, 1.62, 0.03, BLACK)  # mirror

	# Hood: the dark louvred panel ahead of the windscreen
	b.hood_strip(nose + 0.20, 1.20, cowl, 1.36, -0.95, -0.35, 0.55, 0.92, PAINT_DARK)

	# Front face: the grille between the headlights, turn lights outboard, the bumper below
	var face := nose - 0.006
	b.face(face, -0.42, 0.42, 0.66, 1.02, BLACK)
	for i in range(8):
		var gx := -0.37 + 0.105 * i
		b.face(face - 0.004, gx - 0.02, gx + 0.02, 0.68, 1.00, PAINT_DARK)
	for side: float in [-1.0, 1.0]:
		b.face(face, side * 0.50, side * 0.66, 0.76, 0.92, LAMP)
		b.face(face, side * 0.82, side * 0.94, 0.92, 1.00, AMBER)
	b.box(Vector3(0.0, 0.0, nose - 0.04), 1.0, 0.44, 0.60, 0.08, BLACK)

	# Rear: the cargo door outline, tail lights, the bumper
	var back := tail + 0.006
	b.face(back, -0.70, 0.70, 0.66, 1.18, PAINT_DARK)
	b.face(back + 0.004, -0.66, 0.66, 0.70, 1.14, PAINT)
	for side: float in [-1.0, 1.0]:
		b.face(back, side * 0.78, side * 0.94, 0.96, 1.08, TAIL)
	b.box(Vector3(0.0, 0.0, tail + 0.04), 0.95, 0.46, 0.60, 0.08, BLACK)

	# Roof: ring mount with a heavy machine gun on its pintle (1991: no gunner's shield)
	var ring_z := _z(2.15)
	for i in range(14):
		var ang := TAU * i / 14.0
		var c := Vector3(cos(ang) * 0.52, 0.0, ring_z + sin(ang) * 0.52)
		b.box_rot(c, Vector2(0.06, 0.25), 1.83, 1.92, ang, BLACK)
	var pz := ring_z - 0.52
	b.cylinder_y(Vector3(0.0, 0.0, pz), 0.035, 1.92, 2.30, 8, BLACK)
	b.box(Vector3(0.0, 0.0, pz + 0.05), 0.10, 2.26, 2.44, 0.62, BLACK)  # receiver
	b.box(Vector3(0.0, 0.0, pz + 0.40), 0.05, 2.28, 2.38, 0.08, BLACK)  # spade grips
	b.cylinder_z(Vector3(0.0, GROUND_Y + 2.36, pz - 1.31), 0.035, 1.05, 8, BLACK)  # barrel
	b.cylinder_z(Vector3(0.0, GROUND_Y + 2.36, pz - 0.62), 0.055, 0.36, 8, BLACK)  # barrel jacket
	b.box(Vector3(-0.16, 0.0, pz + 0.02), 0.06, 2.22, 2.40, 0.30, AMMO)  # ammo can

	# Whip antennas at the rear corners
	for side: float in [-1.0, 1.0]:
		b.cylinder_y(Vector3(side * 0.9, 0.0, tail - 0.25), 0.012, 1.25, 3.5, 5, BLACK)

	return b.commit(material())


# --- Wheel ---

static func _build_wheel() -> ArrayMesh:
	var b := LowPolyBuilder.new()
	var r := 0.46
	var w := TYRE_WIDTH
	var rim := 0.27  # the steel rim's radius, inside the sidewall
	var dish := 0.05  # how far the rim sits in from the sidewall
	b.ring_y(r, -w * 0.5, w * 0.5, 20, TYRE, true)  # tread
	for s: float in [-1.0, 1.0]:
		var side_face := s * w * 0.5
		b.annulus_y(side_face, rim, r, 20, TYRE, s)  # sidewall
		b.ring_y(rim, side_face - s * dish, side_face, 20, TYRE, false)  # the lip down into the dish
		b.disk_y(side_face - s * dish, rim, 20, RIM, s)  # rim face, set in
		b.annulus_y(side_face - s * (dish - 0.012), 0.09, 0.12, 12, BLACK, s)  # hub ring, still set in
	return b.commit(material())
