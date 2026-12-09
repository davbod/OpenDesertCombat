## Aavp7a1Model — the USMC APC's look: the AAVP7A1 amphibious assault vehicle as the Marines drove
## it into Kuwait in 1991 (no bolted-on applique armour yet), built from flat-shaded primitives in
## code (LowPolyBuilder), original geometry. Three meshes, one draw call each: the hull with its
## tracks and running gear, the weapon station (turns on TurretPivot) and its two guns (elevate
## on GunPivot): the 12.7 mm machine gun on the left, the 40 mm grenade launcher on the right.
##
## Frame: the VehicleBody3D's, front -Z. The ground sits at GROUND_Y, where it is when the APC
## stands on its springs (eight physics wheels hidden under the tracks, tuned as the old 8x8). Heights
## (`h`) are above the ground and lengths (`d`) behind the bow tip, so they read like the real
## vehicle's: 7.94 m long, 3.27 m wide, the hull roof at 2.42 m and the weapon station's top at
## 3.08 m; the raked scow bow, six road wheels a side between the drive sprocket (front) and the
## idler (rear), the driver's and commander's cupolas front left, the weapon station front right,
## roof cargo hatches and the rear ramp.

extends RefCounted
class_name Aavp7a1Model

const GROUND_Y: float = -1.0
const BOW_Z: float = -4.1  ## z of the bow tip: the track's ground run is centred on the wheels
const LENGTH: float = 7.94
const HULL_HALF: float = 1.63  ## Hull sides, flush with the tracks' outer faces
const CORE_HALF: float = 1.08  ## The hull between the tracks
const ROOF_HALF: float = 1.48
const ROOF_H: float = 2.42
const TRACK_X: float = 1.36  ## Track centre lines
const TRACK_HALF: float = 0.265  ## Half the 0.53 m track
const ROAD_WHEELS: Array[float] = [1.95, 2.9, 3.85, 4.8, 5.75, 6.7]  ## d of each road wheel
const ROAD_WHEEL_R: float = 0.32

## Pivots (humvee-style constants the scene's nodes must match; the test checks them)
const TURRET_POS := Vector3(0.80, GROUND_Y + ROOF_H, BOW_Z + 2.35)  ## TurretPivot, in the hull frame
const GUN_POS := Vector3(0.0, 0.45, -0.55)  ## GunPivot, in the turret's frame (the gun axis 2.87 m up)
const MUZZLE_POS := Vector3(-0.11, 0.0, -1.35)  ## Muzzle of the 12.7 mm, in the gun's frame

const PAINT := Color(0.74, 0.65, 0.45)  ## Desert tan, as the utility vehicle
const PAINT_DARK := Color(0.56, 0.49, 0.34)  ## Seams, hatch outlines, the ramp
const BLACK := Color(0.11, 0.11, 0.10)  ## Guns, grilles, lamp housings
const GLASS := Color(0.07, 0.08, 0.09)  ## Vision blocks
const LAMP := Color(0.86, 0.85, 0.74)
const TAIL := Color(0.62, 0.08, 0.06)
const TRACK := Color(0.15, 0.14, 0.13)
const RUBBER := Color(0.12, 0.12, 0.12)
const RIM := Color(0.36, 0.33, 0.25)  ## Road wheel discs, painted

static var _hull: ArrayMesh = null
static var _turret: ArrayMesh = null
static var _guns: ArrayMesh = null
static var _material: StandardMaterial3D = null


## Dresses an APC scene built for this model (apc_aavp7a1.tscn): HullMesh, TurretPivot/TurretMesh
## and TurretPivot/GunPivot/GunMesh.
static func apply(vehicle: Node3D) -> void:
	var parts := {"HullMesh": hull(), "TurretPivot/TurretMesh": turret(), "TurretPivot/GunPivot/GunMesh": guns()}
	for path: String in parts:
		var mi := vehicle.get_node_or_null(path) as MeshInstance3D
		if mi:
			mi.mesh = parts[path]


static func hull() -> ArrayMesh:
	if _hull == null:
		_hull = _build_hull()
	return _hull


static func turret() -> ArrayMesh:
	if _turret == null:
		_turret = _build_turret()
	return _turret


static func guns() -> ArrayMesh:
	if _guns == null:
		_guns = _build_guns()
	return _guns


static func material() -> StandardMaterial3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.roughness = 0.85
	return _material


## z in the hull frame d metres behind the bow tip.
static func _z(d: float) -> float:
	return BOW_Z + d


# --- Hull ---

static func _build_hull() -> ArrayMesh:
	var b := LowPolyBuilder.new(GROUND_Y)
	var back := _z(LENGTH)
	var tip := Vector2(_z(0.0), 1.35)  # the bow's edge
	var brow := Vector2(_z(1.15), 2.30)  # where the upper bow plate meets the roof

	# Upper hull, the full width over the tracks: the upper bow plate rakes back from the bow's edge
	# to the roof; the sides come down to just above the tracks
	b.prism([tip, brow, Vector2(back, 2.30), Vector2(back, 0.95), Vector2(_z(0.55), 0.95)], HULL_HALF, PAINT)
	# Lower hull between the tracks: the long lower bow plate of the scow bow, the flat belly
	b.prism([tip, Vector2(_z(1.45), 0.41), Vector2(_z(7.65), 0.41), Vector2(back, 0.62), Vector2(back, 0.95),
		Vector2(_z(0.55), 0.95)], CORE_HALF, PAINT)
	# Roof slab, a little narrower: the sides' top edge reads as a chamfer
	b.prism([Vector2(brow.x, 2.30), Vector2(brow.x + 0.10, ROOF_H), Vector2(back - 0.03, ROOF_H), Vector2(back, 2.30)], ROOF_HALF, PAINT)

	# Tracks: the drive sprocket raised at the front, the idler at the rear, the top run under the hull
	var track: Array[Vector2] = [Vector2(_z(1.85), 0.0), Vector2(_z(6.75), 0.0), Vector2(_z(7.55), 0.35),
		Vector2(_z(7.55), 0.75), Vector2(_z(7.3), 0.93), Vector2(_z(1.25), 0.93), Vector2(_z(0.95), 0.75),
		Vector2(_z(1.1), 0.45)]
	for side: float in [-1.0, 1.0]:
		b.prism_x(track, side * (TRACK_X - TRACK_HALF), side * (TRACK_X + TRACK_HALF), TRACK)
		var face := side * (TRACK_X + TRACK_HALF + 0.004)
		for d: float in ROAD_WHEELS:
			b.annulus_x(face, _z(d), ROAD_WHEEL_R, ROAD_WHEEL_R - 0.07, ROAD_WHEEL_R, 16, RUBBER, side)
			b.annulus_x(face, _z(d), ROAD_WHEEL_R, 0.0, ROAD_WHEEL_R - 0.07, 16, RIM, side)
			b.annulus_x(face + side * 0.002, _z(d), ROAD_WHEEL_R, 0.06, 0.09, 8, BLACK, side)
		b.annulus_x(face, _z(1.2), 0.62, 0.0, 0.28, 12, RIM, side)  # drive sprocket
		b.annulus_x(face + side * 0.002, _z(1.2), 0.62, 0.08, 0.12, 8, BLACK, side)
		b.annulus_x(face, _z(7.3), 0.55, 0.0, 0.26, 12, RIM, side)  # idler
		b.annulus_x(face + side * 0.002, _z(7.3), 0.55, 0.07, 0.10, 8, BLACK, side)

	# Upper bow plate: a headlight cluster in a dark housing near each side
	for side: float in [-1.0, 1.0]:
		b.slanted_pane(tip, brow, 0.42, 0.72, side * 1.02, side * 1.46, BLACK)
		b.slanted_pane(tip, brow, 0.50, 0.64, side * 1.10, side * 1.22, LAMP, 0.014)
		b.slanted_pane(tip, brow, 0.50, 0.64, side * 1.28, side * 1.40, LAMP, 0.014)

	# Sides: plate seams
	for side: float in [-1.0, 1.0]:
		for d: float in [3.2, 5.6]:
			b.panel(side * HULL_HALF, side, _z(d) - 0.012, _z(d) + 0.012, 1.0, 2.26, PAINT_DARK)
		b.panel(side * HULL_HALF, side, _z(0.6), back - 0.02, 1.0, 1.03, PAINT_DARK)

	# Roof: the engine grille front right, the driver's cupola front left and the commander's behind
	# it, the two big cargo hatches over the troop compartment, whip antennas at the rear corners
	b.top_panel(0.25, 1.35, _z(1.25), _z(1.62), ROOF_H + 0.004, BLACK)
	for i in range(5):
		var gz := _z(1.29) + 0.07 * i
		b.top_panel(0.28, 1.32, gz, gz + 0.025, ROOF_H + 0.008, PAINT_DARK)
	_cupola(b, Vector3(-1.0, 0.0, _z(1.6)), 0.30, 0.20)
	_cupola(b, Vector3(-1.0, 0.0, _z(2.5)), 0.32, 0.26)
	for x0: float in [-1.30, 0.10]:
		b.top_panel(x0, x0 + 1.20, _z(4.3), _z(6.9), ROOF_H + 0.004, PAINT_DARK)
		b.top_panel(x0 + 0.04, x0 + 1.16, _z(4.34), _z(6.86), ROOF_H + 0.008, PAINT)
	for side: float in [-1.0, 1.0]:
		b.cylinder_y(Vector3(side * 1.30, 0.0, _z(7.6)), 0.012, ROOF_H, 4.6, 5, BLACK)

	# Rear: the troop ramp's outline, tail lights high on the corners
	var rear := back + 0.006
	b.face(rear, -1.05, 1.05, 0.65, 2.15, PAINT_DARK)
	b.face(rear + 0.004, -1.0, 1.0, 0.70, 2.10, PAINT)
	for side: float in [-1.0, 1.0]:
		b.face(rear, side * 1.22, side * 1.42, 1.92, 2.06, TAIL)

	return b.commit(material())


## A hatch cupola on the roof: a short drum ringed with vision blocks, its hatch on top.
static func _cupola(b: LowPolyBuilder, at: Vector3, r: float, rise: float) -> void:
	b.cylinder_y(at, r, ROOF_H, ROOF_H + rise, 10, PAINT)
	b.cylinder_y(at, r + 0.006, ROOF_H + rise * 0.45, ROOF_H + rise * 0.75, 10, GLASS)
	b.cylinder_y(at, r * 0.8, ROOF_H + rise, ROOF_H + rise + 0.03, 10, PAINT_DARK)


# --- Weapon station (TurretPivot's frame: origin on the roof at the station's centre) ---

static func _build_turret() -> ArrayMesh:
	var b := LowPolyBuilder.new(GROUND_Y - TURRET_POS.y)
	var c := Vector3.ZERO
	b.cylinder_y(c, 0.62, ROOF_H, 3.05, 8, PAINT)
	b.cylinder_y(c, 0.626, 2.90, 2.97, 8, GLASS)  # vision blocks all round
	b.cylinder_y(Vector3(0.12, 0.0, 0.18), 0.26, 3.05, 3.08, 8, PAINT_DARK)  # gunner's hatch
	# The gun port in the front face
	b.box(Vector3(0.0, 0.0, -0.52), 0.36, 2.66, 3.02, 0.12, BLACK)
	return b.commit(material())


# --- Guns (GunPivot's frame: on the gun axis at the station's front) ---

static func _build_guns() -> ArrayMesh:
	var axis_h := TURRET_POS.y - GROUND_Y + GUN_POS.y  # 2.87 m above the ground
	var b := LowPolyBuilder.new(-axis_h)
	b.box(Vector3(0.0, 0.0, 0.0), 0.34, axis_h - 0.15, axis_h + 0.14, 0.26, PAINT)  # mantlet
	# 12.7 mm machine gun: the long thin barrel with its jacket, on the left
	b.cylinder_z(Vector3(MUZZLE_POS.x, 0.0, MUZZLE_POS.z), 0.03, 1.15, 8, BLACK)
	b.cylinder_z(Vector3(MUZZLE_POS.x, 0.0, -0.50), 0.05, 0.40, 8, BLACK)
	# 40 mm grenade launcher: short and fat, with its flash hider, on the right
	b.cylinder_z(Vector3(0.13, 0.0, -0.78), 0.06, 0.70, 8, BLACK)
	b.cylinder_z(Vector3(0.13, 0.0, -0.86), 0.075, 0.12, 8, BLACK)
	return b.commit(material())
