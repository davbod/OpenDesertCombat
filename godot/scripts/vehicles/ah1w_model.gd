## Ah1wModel — the USMC attack helicopter as flown in 1991, the AH-1W, built in code: a slim
## tandem two-seat gunship (gunner in front, pilot behind and higher under stepped flat-plate
## canopies), stub wings with a rocket pod (inboard) and a TOW launcher (outboard) a side, twin
## engines behind the mast, a slender tail boom with the elevator, a swept fin with the tail
## rotor on its right, skids, a two-blade main rotor, and the three-barrel 20 mm in a chin
## turret. Five meshes, one draw call each: body, main rotor, tail rotor, turret and gun. Our own
## model at the real 13.67 m fuselage, 0.97 m wide, 3.28 m across the stub wings, a 14.6 m main
## rotor and a 2.97 m tail rotor.
##
## Frame: the RigidBody3D's, front -Z. The ground sits at GROUND_Y (the bottom of the collision
## box, where the skids stand). Heights (`h`) are above the ground and lengths (`d`) behind the
## nose tip, so they read like the real helicopter's. The flight model is unchanged: the mast
## stands where the old rotor turned, over the collision box's centre.

class_name Ah1wModel
extends RefCounted

const GROUND_Y := -1.0
const NOSE_Z := -4.6
const LENGTH := 13.67  ## Fuselage, nose to tail
const HALF_WIDTH := 0.485  ## Fuselage
const WING_HALF := 1.64  ## Stub wing span 3.28 m
const MAST_D := 4.4  ## Rotor mast behind the nose
const HUB_H := 3.95  ## Main rotor hub above the ground
const ROTOR_R := 7.31  ## Main rotor, 14.63 m across
const TAIL_ROTOR_D := 13.25
const TAIL_ROTOR_H := 2.95
const TAIL_ROTOR_R := 1.485  ## 2.97 m across

## The scene's pivots (helicopter.tscn), where the model puts them
const ROTOR_POS := Vector3(0.0, GROUND_Y + HUB_H, NOSE_Z + MAST_D)
const TAIL_ROTOR_POS := Vector3(0.33, GROUND_Y + TAIL_ROTOR_H, NOSE_Z + TAIL_ROTOR_D)
const TURRET_POS := Vector3(0.0, GROUND_Y + 0.78, NOSE_Z + 0.95)  ## Chin turret, under the nose
const GUN_POS := Vector3(0.0, -0.2, -0.05)  ## GunPivot, in the turret's frame (the gun axis 0.58 m up)
const MUZZLE_POS := Vector3(0.0, 0.0, -1.25)  ## In the gun's frame
## Rocket pods' fronts (the pilot's rockets leave from here, in turn)
const ROCKET_PODS: Array[Vector3] = [Vector3(0.98, GROUND_Y + 0.95, NOSE_Z + 3.9), Vector3(-0.98, GROUND_Y + 0.95, NOSE_Z + 3.9)]
## Camera positions for the cockpit views: the pilot behind and above the gunner
const PILOT_EYE := Vector3(0.0, GROUND_Y + 2.25, NOSE_Z + 3.4)
const GUNNER_EYE := Vector3(0.0, GROUND_Y + 1.9, NOSE_Z + 2.0)

const PAINT := Color(0.22, 0.245, 0.2)  ## Overall dark green-grey
const PAINT_DARK := Color(0.17, 0.185, 0.155)  ## Pods, launchers, the engine decks
const GLASS := Color(0.10, 0.13, 0.15)
const BLACK := Color(0.10, 0.10, 0.10)  ## Guns, exhausts, tube mouths
const BLADE := Color(0.16, 0.16, 0.15)
const BLADE_TIP := Color(0.78, 0.70, 0.22)
const METAL := Color(0.35, 0.35, 0.33)  ## Mast, rotor hubs

static var _body: ArrayMesh = null
static var _rotor: ArrayMesh = null
static var _tail_rotor: ArrayMesh = null
static var _turret: ArrayMesh = null
static var _gun: ArrayMesh = null
static var _material: StandardMaterial3D = null


## Dresses a helicopter scene built for this model (helicopter.tscn).
static func apply(vehicle: Node3D) -> void:
	var parts := {
		"BodyMesh": body(),
		"RotorPivot/RotorMesh": rotor(),
		"TailRotorPivot/TailRotorMesh": tail_rotor(),
		"TurretPivot/TurretMesh": turret(),
		"TurretPivot/GunPivot/GunMesh": gun(),
	}
	for path: String in parts:
		var mi := vehicle.get_node_or_null(path) as MeshInstance3D
		if mi:
			mi.mesh = parts[path]


static func body() -> ArrayMesh:
	if _body == null:
		_body = _build_body()
	return _body


static func rotor() -> ArrayMesh:
	if _rotor == null:
		_rotor = _build_rotor()
	return _rotor


static func tail_rotor() -> ArrayMesh:
	if _tail_rotor == null:
		_tail_rotor = _build_tail_rotor()
	return _tail_rotor


static func turret() -> ArrayMesh:
	if _turret == null:
		_turret = _build_turret()
	return _turret


static func gun() -> ArrayMesh:
	if _gun == null:
		_gun = _build_gun()
	return _gun


static func material() -> StandardMaterial3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.roughness = 0.8
	return _material


## z in the body frame d metres behind the nose tip.
static func _z(d: float) -> float:
	return NOSE_Z + d


# --- Body ---

## Fuselage stations: (d, half-width, bottom h, top h), nose to tail.
static func _stations() -> Array[Vector4]:
	return [
		Vector4(0.12, 0.13, 0.98, 1.22),
		Vector4(0.55, 0.36, 0.80, 1.40),
		Vector4(1.20, 0.46, 0.73, 1.48),
		Vector4(3.00, HALF_WIDTH, 0.72, 1.55),
		Vector4(4.40, HALF_WIDTH, 0.76, 1.66),
		Vector4(6.80, 0.45, 0.86, 1.78),
		Vector4(7.70, 0.34, 1.32, 2.12),
		Vector4(12.10, 0.19, 1.62, 2.14),
		Vector4(LENGTH, 0.12, 1.74, 2.04),
	]


static func _build_body() -> ArrayMesh:
	var b := LowPolyBuilder.new(GROUND_Y)
	_loft(b, _stations(), PAINT)

	# Nose sight turret, glass to the front
	b.cylinder_z(Vector3(0.0, GROUND_Y + 1.1, _z(0.0)), 0.17, 0.5, 8, PAINT_DARK)
	b.face(_z(-0.005), -0.1, 0.1, 1.02, 1.18, GLASS)

	# Stepped flat-plate canopies: the gunner's in front, the pilot's higher behind
	var gunner: Array[Vector2] = [Vector2(_z(1.0), 1.44), Vector2(_z(1.95), 2.12), Vector2(_z(2.95), 2.2), Vector2(_z(2.95), 1.44)]
	b.prism(gunner, 0.43, GLASS)
	var pilot: Array[Vector2] = [Vector2(_z(2.95), 1.5), Vector2(_z(3.3), 2.44), Vector2(_z(4.15), 2.46), Vector2(_z(4.5), 1.6)]
	b.prism(pilot, 0.45, GLASS)
	b.box(Vector3(0.0, 0.0, _z(2.95)), 0.455, 1.44, 2.24, 0.07, PAINT)  # frame between the cockpits
	b.box(Vector3(0.0, 0.0, _z(2.2)), 0.44, 1.46, 1.52, 1.9, PAINT)  # sills
	b.box(Vector3(0.0, 0.0, _z(3.7)), 0.46, 1.52, 1.6, 1.5, PAINT)

	# Mast fairing and the engine decks behind it, two engines and their exhausts
	var fairing: Array[Vector2] = [Vector2(_z(3.95), 1.6), Vector2(_z(4.5), 2.9), Vector2(_z(6.0), 2.98), Vector2(_z(7.6), 2.1), Vector2(_z(7.6), 1.6)]
	b.prism(fairing, 0.40, PAINT)
	for side: float in [-1.0, 1.0]:
		b.cylinder_z(Vector3(side * 0.5, GROUND_Y + 2.3, _z(4.8)), 0.32, 2.3, 8, PAINT_DARK)
		b.box_local(Vector3(side * 0.58, GROUND_Y + 2.45, _z(7.2)), Vector3(0.17, 0.22, 0.22), BLACK)
	b.cylinder_y(Vector3(0.0, 0.0, _z(MAST_D)), 0.17, 2.85, HUB_H - 0.1, 8, METAL)
	b.cylinder_y(Vector3(0.0, 0.0, _z(6.5)), 0.15, 2.9, 3.2, 8, PAINT_DARK)  # infrared jammer

	# Stub wings, each with a rocket pod (inboard) and a TOW launcher (outboard)
	for side: float in [-1.0, 1.0]:
		var span := (WING_HALF + HALF_WIDTH - 0.05) * 0.5
		b.box_local(Vector3(side * span, GROUND_Y + 1.28, _z(4.8)), Vector3(WING_HALF - span, 0.05, 0.5), PAINT)
		for x: float in [0.98, 1.5]:
			b.box_local(Vector3(side * x, GROUND_Y + 1.18, _z(4.75)), Vector3(0.04, 0.06, 0.3), PAINT_DARK)
		var pod: Vector3 = ROCKET_PODS[0] * Vector3(side, 1.0, 1.0)
		b.cylinder_z(pod, 0.2, 1.7, 8, PAINT_DARK)
		b.face(pod.z - 0.005, pod.x - 0.12, pod.x + 0.12, 0.83, 1.07, BLACK)
		b.box_local(Vector3(side * 1.5, GROUND_Y + 0.96, _z(4.75)), Vector3(0.2, 0.2, 0.8), PAINT_DARK)
		b.face(_z(3.945), side * 1.5 - 0.16, side * 1.5 + 0.16, 0.8, 1.12, BLACK)

	# Skids on two cross tubes, the toes turned up
	for side: float in [-1.0, 1.0]:
		b.cylinder_z(Vector3(side * 1.0, GROUND_Y + 0.07, _z(2.25)), 0.07, 4.8, 6, PAINT_DARK)
		var toe: Array[Vector2] = [Vector2(_z(2.27), 0.01), Vector2(_z(2.31), 0.1), Vector2(_z(1.99), 0.43), Vector2(_z(1.92), 0.37)]
		b.prism_x(toe, side * 1.0 - 0.06, side * 1.0 + 0.06, PAINT_DARK)
		for d: float in [3.4, 5.9]:
			_strut(b, Vector2(side * 1.0, 0.06), Vector2(side * 0.36, 0.8), _z(d), 0.09, PAINT_DARK)

	# Tail: the elevator, the swept fin, the ventral fin and the tail rotor's gearbox (right)
	b.box_local(Vector3(0.0, GROUND_Y + 1.92, _z(10.2)), Vector3(1.05, 0.03, 0.3), PAINT)
	var fin: Array[Vector2] = [Vector2(_z(11.9), 1.95), Vector2(_z(13.15), 3.55), Vector2(_z(13.6), 3.55), Vector2(_z(LENGTH), 1.95)]
	b.prism_x(fin, -0.08, 0.08, PAINT)
	var ventral: Array[Vector2] = [Vector2(_z(12.5), 1.7), Vector2(_z(13.4), 1.72), Vector2(_z(13.35), 1.3)]
	b.prism_x(ventral, -0.04, 0.04, PAINT)
	b.box_local(Vector3(0.17, GROUND_Y + TAIL_ROTOR_H, _z(TAIL_ROTOR_D)), Vector3(0.09, 0.1, 0.14), PAINT_DARK)
	return b.commit(material())


## Lofts closed eight-sided sections (d, half-width, bottom h, top h) into one solid, capped.
static func _loft(b: LowPolyBuilder, stations: Array[Vector4], col: Color) -> void:
	var rings: Array[PackedVector3Array] = []
	var centres: Array[Vector3] = []
	for s in stations:
		rings.append(_ring(s))
		centres.append(Vector3(0.0, GROUND_Y + (s.z + s.w) * 0.5, _z(s.x)))
	for i in range(rings.size() - 1):
		var inside := (centres[i] + centres[i + 1]) * 0.5
		var r0 := rings[i]
		var r1 := rings[i + 1]
		for k in range(r0.size()):
			var k1 := (k + 1) % r0.size()
			b.quad(r0[k], r0[k1], r1[k1], r1[k], inside, col)
	for end: int in [0, rings.size() - 1]:
		var other := 1 if end == 0 else end - 1
		var inside := centres[end].lerp(centres[other], 0.2)
		var r := rings[end]
		for k in range(1, r.size() - 1):
			b.tri(r[0], r[k], r[k + 1], inside, col)


static func _ring(s: Vector4) -> PackedVector3Array:
	var hw := s.y
	var lo := s.z
	var hi := s.w
	var cx := hw * 0.4
	var cy := (hi - lo) * 0.28
	var z := _z(s.x)
	var pts := PackedVector3Array()
	for p: Vector2 in [Vector2(-hw + cx, hi), Vector2(hw - cx, hi), Vector2(hw, hi - cy), Vector2(hw, lo + cy),
			Vector2(hw - cx, lo), Vector2(-hw + cx, lo), Vector2(-hw, lo + cy), Vector2(-hw, hi - cy)]:
		pts.append(Vector3(p.x, GROUND_Y + p.y, z))
	return pts


## A square bar across the X–Y plane from p0 to p1 ((x, ground height)), `thick` m square, at z.
static func _strut(b: LowPolyBuilder, p0: Vector2, p1: Vector2, z: float, thick: float, col: Color) -> void:
	var v := (p1 - p0).normalized()
	var n := Vector2(-v.y, v.x) * thick * 0.5
	var corners: Array[Vector2] = [p0 + n, p1 + n, p1 - n, p0 - n]
	var near: Array[Vector3] = []
	var far: Array[Vector3] = []
	for c in corners:
		near.append(Vector3(c.x, GROUND_Y + c.y, z - thick * 0.5))
		far.append(Vector3(c.x, GROUND_Y + c.y, z + thick * 0.5))
	var mid2 := (p0 + p1) * 0.5
	var inside := Vector3(mid2.x, GROUND_Y + mid2.y, z)
	for k in range(4):
		var k1 := (k + 1) % 4
		b.quad(near[k], near[k1], far[k1], far[k], inside, col)
	b.quad(near[0], near[1], near[2], near[3], inside, col)
	b.quad(far[0], far[1], far[2], far[3], inside, col)


# --- Rotors (in their pivots' frames) ---

## Two blades along X around the hub, turning about Y.
static func _build_rotor() -> ArrayMesh:
	var b := LowPolyBuilder.new()
	b.cylinder_y(Vector3.ZERO, 0.34, -0.2, 0.14, 8, METAL)
	b.box_local(Vector3(0.0, -0.02, 0.0), Vector3(0.6, 0.09, 0.2), METAL)  # yoke and grips
	for side: float in [-1.0, 1.0]:
		var inner := 0.22
		var tip := ROTOR_R - 0.35
		b.box_local(Vector3(side * (inner + tip) * 0.5, 0.0, 0.0), Vector3((tip - inner) * 0.5, 0.025, 0.38), BLADE)
		b.box_local(Vector3(side * (ROTOR_R - 0.175), 0.0, 0.0), Vector3(0.175, 0.025, 0.38), BLADE_TIP)
	return b.commit(material())


## Two blades along Y, turning about X (on the fin's right side).
static func _build_tail_rotor() -> ArrayMesh:
	var b := LowPolyBuilder.new()
	b.box_local(Vector3.ZERO, Vector3(0.07, 0.11, 0.11), METAL)
	for side: float in [-1.0, 1.0]:
		var tip := TAIL_ROTOR_R - 0.12
		b.box_local(Vector3(0.0, side * (0.1 + tip) * 0.5, 0.0), Vector3(0.02, (tip - 0.1) * 0.5, 0.11), BLADE)
		b.box_local(Vector3(0.0, side * (TAIL_ROTOR_R - 0.06), 0.0), Vector3(0.02, 0.06, 0.11), BLADE_TIP)
	return b.commit(material())


# --- Chin turret and gun ---

## The turret's drum under the nose, in its pivot's frame.
static func _build_turret() -> ArrayMesh:
	var b := LowPolyBuilder.new()
	b.cylinder_y(Vector3.ZERO, 0.3, -0.34, 0.0, 8, PAINT_DARK)
	b.disk_y(-0.34, 0.3, 8, PAINT_DARK, -1.0)
	b.box_local(Vector3(0.0, -0.2, -0.22), Vector3(0.16, 0.12, 0.14), PAINT_DARK)  # gun cradle
	return b.commit(material())


## The three-barrel 20 mm, along -Z from the gun's pivot to the muzzle.
static func _build_gun() -> ArrayMesh:
	var b := LowPolyBuilder.new()
	b.box_local(Vector3(0.0, 0.0, -0.05), Vector3(0.11, 0.1, 0.26), BLACK)  # breech and drive
	var front := MUZZLE_POS.z
	for i in range(3):
		var a := TAU * i / 3.0 + PI * 0.5
		var o := Vector3(cos(a) * 0.055, sin(a) * 0.055, 0.0)
		b.cylinder_z(Vector3(o.x, o.y, front), 0.03, absf(front) - 0.3, 6, BLACK)
	b.cylinder_z(Vector3(0.0, 0.0, front + 0.18), 0.1, 0.06, 8, BLACK)  # barrel clamp
	b.cylinder_z(Vector3(0.0, 0.0, -0.55), 0.1, 0.06, 8, BLACK)
	return b.commit(material())
