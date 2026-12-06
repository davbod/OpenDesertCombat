## WeaponModel — original low-poly weapon models built from primitive meshes (no external assets).
## `build(weapon_id, team)` returns a Node3D with the weapon pointing down -Z (the way a soldier
## faces) and a Marker3D called "Muzzle" at the end of the barrel or tube. Meshes and materials are
## shared through static caches, so a model is a handful of MeshInstance3D nodes and no new
## resources. Team palettes: USMC olive drab and black, OPFOR dark wood and steel.
## Real military designations only: M16A2, AKM, SMAW, RPG-7.

class_name WeaponModel
extends RefCounted

const IDS: Array[StringName] = [&"m16a2", &"akm", &"smaw", &"rpg7"]
const MUZZLE: String = "Muzzle"
const MAX_TRIANGLES: int = 700  ## Bound per model; the tests hold every model to it

static var _meshes: Dictionary = {}
static var _materials: Dictionary = {}


## A new model for `weapon_id` in the palette of `team`. An unknown id gives an empty model with a Muzzle.
static func build(weapon_id: StringName, team: int = Teams.USMC) -> Node3D:
	var root := Node3D.new()
	root.name = "Model_%s" % weapon_id
	match weapon_id:
		&"m16a2":
			_build_m16a2(root, team)
		&"akm":
			_build_akm(root, team)
		&"smaw":
			_build_smaw(root, team)
		&"rpg7":
			_build_rpg7(root, team)
		_:
			_muzzle(root, Vector3(0.0, 0.0, -0.5))
	return root


static func is_launcher(weapon_id: StringName) -> bool:
	return weapon_id == &"smaw" or weapon_id == &"rpg7"


## Where the first-person model rests in the camera frame: lower right, short, a slight inward yaw
## and roll. Launchers sit lower and further back on the shoulder.
static func view_rest(weapon_id: StringName) -> Transform3D:
	var launcher := is_launcher(weapon_id)
	var pos := Vector3(0.2, -0.2, -0.3) if launcher else Vector3(0.17, -0.19, -0.32)
	var scale_by := 0.7 if launcher else 0.85
	var euler := Vector3(0.0, deg_to_rad(3.0), deg_to_rad(-4.0))
	return Transform3D(Basis.from_euler(euler).scaled(Vector3.ONE * scale_by), pos)


## Where a soldier carries it, in the frame of the carry pivot (SoldierModel.CARRY_Y, shoulder
## height): rifles at the chest with the butt in the right shoulder, launchers on the right shoulder.
static func carry_rest(weapon_id: StringName) -> Transform3D:
	var pos := Vector3(0.2, 0.03, -0.25) if is_launcher(weapon_id) else Vector3(0.12, 0.0, -0.36)
	return Transform3D(Basis.IDENTITY, pos)


## Where the two hands go on the weapon, in the frame of the weapon model: [right, left]. The
## right hand takes the pistol grip, the left the handguard, the fore grip or the tube.
static func carry_grips(weapon_id: StringName) -> Array[Vector3]:
	match weapon_id:
		&"akm":
			return [Vector3(0.0, -0.1, 0.09), Vector3(0.0, 0.0, -0.2)]
		&"smaw":
			return [Vector3(0.0, -0.1, -0.05), Vector3(0.0, -0.06, -0.2)]
		&"rpg7":
			return [Vector3(0.0, -0.09, 0.04), Vector3(0.0, -0.075, -0.18)]
	return [Vector3(0.0, -0.12, 0.075), Vector3(0.0, -0.04, -0.17)]


## Sets shadows off and the render layers on every mesh under `node`.
static func apply_visuals(node: Node, layers: int) -> void:
	var mesh := node as GeometryInstance3D
	if mesh:
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.layers = layers
	for child in node.get_children():
		apply_visuals(child, layers)


static func muzzle_of(model: Node) -> Marker3D:
	return model.find_child(MUZZLE, true, false) as Marker3D if model else null


static func triangle_count(node: Node) -> int:
	var total := 0
	var mi := node as MeshInstance3D
	if mi and mi.mesh:
		total += mi.mesh.get_faces().size() / 3
	for child in node.get_children():
		total += triangle_count(child)
	return total


## --- Models ---

static func _build_m16a2(root: Node3D, team: int) -> void:
	_box(root, "LowerReceiver", Vector3(0.04, 0.08, 0.22), Vector3(0.0, 0.0, 0.0), &"metal", team)
	_box(root, "UpperReceiver", Vector3(0.042, 0.05, 0.28), Vector3(0.0, 0.065, -0.03), &"metal", team)
	# Carry handle with its two posts, and the rear sight
	_box(root, "CarryHandle", Vector3(0.024, 0.02, 0.2), Vector3(0.0, 0.125, -0.03), &"metal", team)
	_box(root, "HandlePostFront", Vector3(0.02, 0.04, 0.02), Vector3(0.0, 0.1, -0.12), &"metal", team)
	_box(root, "HandlePostRear", Vector3(0.02, 0.04, 0.02), Vector3(0.0, 0.1, 0.06), &"metal", team)
	_box(root, "RearSight", Vector3(0.03, 0.03, 0.02), Vector3(0.0, 0.145, 0.07), &"metal", team)
	# Round handguard, barrel, front sight, A2 flash hider
	_tube(root, "Handguard", 0.026, 0.026, 0.28, -0.28, Vector3(0.0, 0.04, 0.0), &"furniture", team)
	_tube(root, "Barrel", 0.01, 0.01, 0.43, -0.355, Vector3(0.0, 0.04, 0.0), &"metal", team, 6)
	_box(root, "FrontSight", Vector3(0.012, 0.05, 0.014), Vector3(0.0, 0.075, -0.4), &"metal", team)
	_tube(root, "FlashHider", 0.016, 0.016, 0.09, -0.595, Vector3(0.0, 0.04, 0.0), &"metal", team, 8)
	# Straight magazine, pistol grip, fixed A2 stock
	_box(root, "Magazine", Vector3(0.032, 0.14, 0.05), Vector3(0.0, -0.105, -0.05), &"metal", team)
	_box(root, "PistolGrip", Vector3(0.03, 0.09, 0.04), Vector3(0.0, -0.08, 0.075), &"furniture", team, Vector3(-20.0, 0.0, 0.0))
	_box(root, "Stock", Vector3(0.042, 0.075, 0.28), Vector3(0.0, -0.015, 0.25), &"furniture", team)
	_box(root, "Buttplate", Vector3(0.046, 0.1, 0.02), Vector3(0.0, -0.02, 0.395), &"furniture", team)
	_muzzle(root, Vector3(0.0, 0.04, -0.64))


static func _build_akm(root: Node3D, team: int) -> void:
	_box(root, "Receiver", Vector3(0.045, 0.07, 0.24), Vector3(0.0, 0.0, 0.0), &"metal", team)
	_box(root, "DustCover", Vector3(0.04, 0.03, 0.22), Vector3(0.0, 0.05, 0.0), &"metal", team)
	_tube(root, "Barrel", 0.0105, 0.0105, 0.3, -0.28, Vector3(0.0, 0.03, 0.0), &"metal", team, 6)
	_tube(root, "GasTube", 0.012, 0.012, 0.2, -0.24, Vector3(0.0, 0.06, 0.0), &"metal", team, 6)
	_box(root, "Handguard", Vector3(0.05, 0.06, 0.2), Vector3(0.0, 0.025, -0.2), &"furniture", team)
	_box(root, "FrontSight", Vector3(0.014, 0.05, 0.014), Vector3(0.0, 0.07, -0.4), &"metal", team)
	_tube(root, "MuzzleBrake", 0.014, 0.014, 0.05, -0.44, Vector3(0.0, 0.03, 0.0), &"metal", team, 8)
	# Curved magazine: three segments, the bottom swinging forward
	_box(root, "MagazineTop", Vector3(0.032, 0.07, 0.05), Vector3(0.0, -0.07, -0.03), &"metal", team, Vector3(6.0, 0.0, 0.0))
	_box(root, "MagazineMid", Vector3(0.032, 0.07, 0.05), Vector3(0.0, -0.13, -0.05), &"metal", team, Vector3(18.0, 0.0, 0.0))
	_box(root, "MagazineLow", Vector3(0.032, 0.06, 0.05), Vector3(0.0, -0.185, -0.085), &"metal", team, Vector3(32.0, 0.0, 0.0))
	_box(root, "PistolGrip", Vector3(0.032, 0.09, 0.04), Vector3(0.0, -0.075, 0.09), &"furniture", team, Vector3(-18.0, 0.0, 0.0))
	_box(root, "Stock", Vector3(0.04, 0.08, 0.24), Vector3(0.0, -0.02, 0.22), &"furniture", team)
	_box(root, "Buttplate", Vector3(0.044, 0.1, 0.02), Vector3(0.0, -0.025, 0.35), &"metal", team)
	_muzzle(root, Vector3(0.0, 0.03, -0.465))


static func _build_smaw(root: Node3D, team: int) -> void:
	_tube(root, "Tube", 0.045, 0.045, 1.25, -0.075, Vector3.ZERO, &"tube", team, 10)
	_tube(root, "FrontCap", 0.052, 0.052, 0.04, -0.68, Vector3.ZERO, &"metal", team, 10)
	_tube(root, "RearCap", 0.052, 0.052, 0.04, 0.53, Vector3.ZERO, &"metal", team, 10)
	_box(root, "Sight", Vector3(0.04, 0.05, 0.12), Vector3(-0.03, 0.075, -0.15), &"metal", team)
	_tube(root, "SpottingRifle", 0.02, 0.02, 0.35, -0.2, Vector3(0.065, 0.015, 0.0), &"metal", team, 6)
	_box(root, "Grip", Vector3(0.035, 0.1, 0.04), Vector3(0.0, -0.09, -0.05), &"metal", team, Vector3(-12.0, 0.0, 0.0))
	_box(root, "ShoulderPad", Vector3(0.06, 0.04, 0.16), Vector3(0.0, -0.06, 0.35), &"furniture", team)
	_muzzle(root, Vector3(0.0, 0.0, -0.7))


static func _build_rpg7(root: Node3D, team: int) -> void:
	_tube(root, "Tube", 0.02, 0.02, 0.9, 0.0, Vector3.ZERO, &"tube", team, 8)
	_tube(root, "RearFlare", 0.045, 0.02, 0.14, 0.52, Vector3.ZERO, &"tube", team, 8)
	_tube(root, "HeatShield", 0.03, 0.03, 0.26, -0.08, Vector3.ZERO, &"furniture", team, 8)
	_box(root, "Grip", Vector3(0.03, 0.1, 0.04), Vector3(0.0, -0.08, 0.04), &"furniture", team, Vector3(-14.0, 0.0, 0.0))
	_box(root, "ForeGrip", Vector3(0.026, 0.08, 0.035), Vector3(0.0, -0.065, -0.18), &"furniture", team)
	_tube(root, "Optic", 0.016, 0.016, 0.16, 0.0, Vector3(-0.045, 0.04, 0.0), &"metal", team, 6)
	# The PG-7 warhead, seated in the muzzle: a body and a pointed nose
	_tube(root, "Warhead", 0.04, 0.04, 0.22, -0.56, Vector3.ZERO, &"warhead", team, 8)
	_tube(root, "WarheadNose", 0.04, 0.006, 0.16, -0.75, Vector3.ZERO, &"warhead", team, 8)
	_muzzle(root, Vector3(0.0, 0.0, -0.45))


## --- Parts ---

static func _muzzle(root: Node3D, pos: Vector3) -> void:
	var marker := Marker3D.new()
	marker.name = MUZZLE
	marker.position = pos
	root.add_child(marker)


static func _box(root: Node3D, part: String, size: Vector3, pos: Vector3, role: StringName, team: int, rot_deg: Vector3 = Vector3.ZERO) -> void:
	var key := "box|%s" % str(size)
	var mesh: Mesh = _meshes.get(key) as Mesh
	if mesh == null:
		var box := BoxMesh.new()
		box.size = size
		mesh = box
		_meshes[key] = mesh
	var mi := MeshInstance3D.new()
	mi.name = part
	mi.mesh = mesh
	mi.material_override = _material(role, team)
	mi.position = pos
	mi.rotation_degrees = rot_deg
	root.add_child(mi)


## A cylinder along Z: radius `r_rear` at +Z, `r_front` at -Z, centred at `z_center`.
static func _tube(root: Node3D, part: String, r_rear: float, r_front: float, length: float, z_center: float, offset: Vector3, role: StringName, team: int, segments: int = 8) -> void:
	var key := "cyl|%f|%f|%f|%d" % [r_rear, r_front, length, segments]
	var mesh: Mesh = _meshes.get(key) as Mesh
	if mesh == null:
		var cyl := CylinderMesh.new()
		cyl.top_radius = r_rear
		cyl.bottom_radius = r_front
		cyl.height = length
		cyl.radial_segments = segments
		cyl.rings = 1
		mesh = cyl
		_meshes[key] = mesh
	var mi := MeshInstance3D.new()
	mi.name = part
	mi.mesh = mesh
	mi.material_override = _material(role, team)
	mi.position = Vector3(offset.x, offset.y, z_center)
	mi.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	root.add_child(mi)


static func _material(role: StringName, team: int) -> StandardMaterial3D:
	var key := "%s|%d" % [role, team]
	var mat: StandardMaterial3D = _materials.get(key) as StandardMaterial3D
	if mat == null:
		mat = StandardMaterial3D.new()
		mat.albedo_color = _color(role, team)
		mat.roughness = 0.8
		mat.metallic = 0.2 if role == &"metal" else 0.0
		_materials[key] = mat
	return mat


static func _color(role: StringName, team: int) -> Color:
	var opfor := team == Teams.OPFOR
	match role:
		&"metal":
			return Color(0.3, 0.31, 0.33) if opfor else Color(0.09, 0.09, 0.1)
		&"furniture":
			return Color(0.27, 0.14, 0.07) if opfor else Color(0.12, 0.12, 0.12)
		&"tube":
			return Color(0.32, 0.33, 0.32) if opfor else Color(0.28, 0.31, 0.17)
		&"warhead":
			return Color(0.3, 0.34, 0.2)
	return Color(0.5, 0.5, 0.5)
