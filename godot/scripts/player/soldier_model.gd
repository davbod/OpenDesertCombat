## SoldierModel — the low-poly body a soldier is seen as: team uniform and helmet, plus the gear
## of the class (kit) it fights as. Original geometry from primitives (no external assets).
##
##   Assault   standard helmet, chest rig, small pack
##   Engineer  helmet, chest rig, big pack with a shovel, yellow tape on the helmet
##   Medic     helmet with a red cross on white, medical pack with a cross, no heavy rig
##   Sniper    boonie hat, light rig, leafy strips on the shoulders and back
##
## The USMC wears 1991 desert-pattern tan with a PASGT-style helmet cover; OPFOR wears Iraqi
## Army olive khaki with a steel-pattern helmet. A shoulder patch in the team colour keeps the
## sides readable at range. The model's origin is the soldier's capsule centre (feet at -0.9 m).
## Legs swing with the owner's ground speed. Materials are shared and cached, so a hundred
## soldiers cost no extra materials.
class_name SoldierModel
extends Node3D

const FEET_Y: float = -0.9
const HEAD_TOP_Y: float = 0.9
const SWING_DEG: float = 32.0
const SWING_SPEED: float = 9.0  ## Radians per second of the gait phase at full walk speed
const STILL_BELOW: float = 0.4  ## m/s: standing still, legs at rest
const CARRY_Y: float = 0.47  ## Height of the carry pivot (the arms and the weapon swing about it with the aim)
const SHOULDER_X: float = 0.26
const UPPER_ARM: float = 0.32  ## Shoulder to elbow
const FOREARM: float = 0.36  ## Elbow to the middle of the hand
const DEFAULT_RIGHT_HAND: Vector3 = Vector3(0.12, -0.12, -0.285)  ## In the carry pivot's frame
const DEFAULT_LEFT_HAND: Vector3 = Vector3(0.12, -0.04, -0.53)
## Small parts that are a pixel or two past DETAIL_RANGE m: the renderer skips them there (a
## distance model, as 2003-era games had), so a far soldier costs fewer draw calls. The shoulder
## patch is not one of them: it tells the sides apart at range.
const DETAIL_PARTS: Array[String] = ["Boot", "Hand", "Shovel", "HelmetTape", "Plate", "Bar1", "Bar2", "ShoulderL", "ShoulderR"]
const DETAIL_RANGE: float = 60.0

static var _materials: Dictionary = {}

var kit_id: int = 0
var team: int = Teams.NONE
var owner_body: CharacterBody3D = null

var _legs: Array[Node3D] = []
var _arms: Node3D = null  ## The carry pivot: the arms hang off it and pitch with the aim
var _upper: Array[Node3D] = []  ## [left, right] upper arms (shoulder joints)
var _fore: Array[Node3D] = []  ## [left, right] forearms (elbow joints)
var _phase: float = 0.0


## A model for `kit` on `team`. The caller adds it to the soldier and may call attach().
static func build(kit: int, for_team: int) -> SoldierModel:
	var m := SoldierModel.new()
	m.name = "BodyModel"
	m.kit_id = kit
	m.team = for_team
	m._assemble()
	return m


## Follows `body`'s ground speed with the legs. Without a body the legs stay still.
func attach(body: CharacterBody3D) -> void:
	owner_body = body
	set_process(body != null)


func _ready() -> void:
	set_process(owner_body != null)


func _process(delta: float) -> void:
	if owner_body == null or not is_instance_valid(owner_body) or not is_visible_in_tree():
		return
	var speed := Vector2(owner_body.velocity.x, owner_body.velocity.z).length()
	_step_gait(speed, delta)


## Puts the hands on `right` and `left`, points in the carry pivot's frame (+Y up, -Z forward):
## each arm is two bones, bent at the elbow, with the elbow dropped down and out. A target out of
## reach is taken as far as the arm goes along the same line.
func pose_arms(right: Vector3, left: Vector3) -> void:
	_pose_arm(1, right)
	_pose_arm(0, left)


## Pitches the arms with the aim (radians, as the camera pivot), about the carry pivot.
func set_aim_pitch(pitch: float) -> void:
	if _arms:
		_arms.rotation.x = pitch


## The world position of the hand `index` (0 left, 1 right); Vector3.INF before the arms exist.
func hand_position(index: int) -> Vector3:
	if index < 0 or index >= _fore.size() or not is_inside_tree():
		return Vector3.INF
	return (_fore[index].get_node("Hand") as Node3D).global_position


func _pose_arm(index: int, target: Vector3) -> void:
	var upper := _upper[index]
	var fore := _fore[index]
	var side := 1.0 if index == 1 else -1.0
	var shoulder := upper.position
	var v := target - shoulder
	var reach := UPPER_ARM + FOREARM - 0.01
	var d := clampf(v.length(), 0.15, reach)
	var u := v.normalized() if v.length() > 0.001 else Vector3.FORWARD
	var hand := shoulder + u * d
	# Law of cosines: the angle at the shoulder between the line to the hand and the upper arm
	var cos_a := clampf((UPPER_ARM * UPPER_ARM + d * d - FOREARM * FOREARM) / (2.0 * UPPER_ARM * d), -1.0, 1.0)
	var sin_a := sqrt(1.0 - cos_a * cos_a)
	var pole := Vector3(0.6 * side, -1.0, 0.0)
	var n := (pole - u * pole.dot(u)).normalized()
	var elbow := shoulder + u * (UPPER_ARM * cos_a) + n * (UPPER_ARM * sin_a)
	upper.basis = Basis(Quaternion(Vector3.DOWN, (elbow - shoulder).normalized()))
	var local_dir := upper.basis.inverse() * (hand - elbow).normalized()
	fore.basis = Basis(Quaternion(Vector3.DOWN, local_dir))


## Advances the gait by `delta` at `speed` m/s (the legs swing opposite to each other, and return
## to rest when the soldier stops). Public so tests can drive it without physics.
func _step_gait(speed: float, delta: float) -> void:
	if _legs.size() < 2:
		return
	if speed < STILL_BELOW:
		for leg in _legs:
			leg.rotation.x = lerpf(leg.rotation.x, 0.0, clampf(delta * 12.0, 0.0, 1.0))
		return
	_phase += delta * SWING_SPEED * clampf(speed / 4.0, 0.4, 1.8)
	var swing := deg_to_rad(SWING_DEG) * clampf(speed / 4.0, 0.3, 1.0) * sin(_phase)
	_legs[0].rotation.x = swing
	_legs[1].rotation.x = -swing


func leg_angles() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for leg in _legs:
		out.append(leg.rotation.x)
	return out


## Number of triangles in the model (for the budget test).
func triangle_count() -> int:
	var total := 0
	for node in find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(s)
			var indices := arrays[Mesh.ARRAY_INDEX] as PackedInt32Array
			if indices.size() > 0:
				total += indices.size() / 3
			else:
				total += (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return total


## Cached shared material for a part: unshaded roughness, key makes it unique per colour.
static func material_count() -> int:
	return _materials.size()


static func _mat(key: String, color: Color, emissive: bool = false) -> StandardMaterial3D:
	if _materials.has(key):
		return _materials[key] as StandardMaterial3D
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.9
	if emissive:
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = 0.4
	_materials[key] = mat
	return mat


func _palette() -> Dictionary:
	if team == Teams.OPFOR:
		return {
			"uniform": Color(0.40, 0.40, 0.26),
			"trousers": Color(0.36, 0.36, 0.24),
			"helmet": Color(0.33, 0.35, 0.24),
			"vest": Color(0.28, 0.27, 0.2),
			"pack": Color(0.30, 0.29, 0.21),
		}
	return {
		"uniform": Color(0.70, 0.60, 0.43),
		"trousers": Color(0.66, 0.56, 0.40),
		"helmet": Color(0.60, 0.52, 0.36),
		"vest": Color(0.45, 0.40, 0.28),
		"pack": Color(0.50, 0.44, 0.31),
	}


func _assemble() -> void:
	var pal := _palette()
	var tag := "t%d" % team
	var uniform := _mat("uniform_" + tag, pal["uniform"] as Color)
	var trousers := _mat("trousers_" + tag, pal["trousers"] as Color)
	var helmet_mat := _mat("helmet_" + tag, pal["helmet"] as Color)
	var vest_mat := _mat("vest_" + tag, pal["vest"] as Color)
	var pack_mat := _mat("pack_" + tag, pal["pack"] as Color)
	var skin := _mat("skin", Color(0.78, 0.6, 0.47))
	var boot := _mat("boot", Color(0.12, 0.1, 0.08))

	# Legs: pivots at the hips so they can swing
	for side: float in [-1.0, 1.0]:
		var pivot := Node3D.new()
		pivot.name = "LegL" if side < 0.0 else "LegR"
		pivot.position = Vector3(0.1 * side, -0.05, 0.0)
		add_child(pivot)
		_legs.append(pivot)
		_box(pivot, "Trouser", Vector3(0.17, 0.78, 0.2), Vector3(0.0, -0.4, 0.0), trousers)
		_box(pivot, "Boot", Vector3(0.17, 0.12, 0.3), Vector3(0.0, -0.8, -0.04), boot)

	# Torso, neck and head
	_box(self, "Torso", Vector3(0.46, 0.64, 0.26), Vector3(0.0, 0.27, 0.0), uniform)
	var head := MeshInstance3D.new()
	head.name = "Head"
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.1
	head_mesh.height = 0.2
	head_mesh.radial_segments = 8
	head_mesh.rings = 4
	head.mesh = head_mesh
	head.material_override = skin
	head.position = Vector3(0.0, 0.72, 0.0)
	add_child(head)

	# Arms: two bones each on a pivot at the carry height, solved onto the weapon's grips
	_arms = Node3D.new()
	_arms.name = "Arms"
	_arms.position = Vector3(0.0, CARRY_Y, 0.0)
	add_child(_arms)
	for side: float in [-1.0, 1.0]:
		var shoulder := Node3D.new()
		shoulder.name = "ArmL" if side < 0.0 else "ArmR"
		shoulder.position = Vector3(SHOULDER_X * side, 0.06, 0.0)
		_arms.add_child(shoulder)
		_box(shoulder, "Sleeve", Vector3(0.11, UPPER_ARM, 0.12), Vector3(0.0, -UPPER_ARM * 0.5, 0.0), uniform)
		var elbow := Node3D.new()
		elbow.name = "Elbow"
		elbow.position = Vector3(0.0, -UPPER_ARM, 0.0)
		shoulder.add_child(elbow)
		_box(elbow, "Forearm", Vector3(0.1, FOREARM - 0.05, 0.11), Vector3(0.0, -(FOREARM - 0.05) * 0.5, 0.0), uniform)
		_box(elbow, "Hand", Vector3(0.09, 0.09, 0.09), Vector3(0.0, -FOREARM, 0.0), skin)
		_upper.append(shoulder)
		_fore.append(elbow)
	pose_arms(DEFAULT_RIGHT_HAND, DEFAULT_LEFT_HAND)

	# Shoulder patch in the team colour
	_box(self, "ShoulderPatch", Vector3(0.02, 0.1, 0.1), Vector3(-0.355, 0.5, 0.0),
		_mat("patch_" + tag, Teams.color_of(team), true))

	match kit_id:
		1:
			_engineer(vest_mat, pack_mat, helmet_mat)
		2:
			_medic(pack_mat, helmet_mat)
		3:
			_sniper(vest_mat, helmet_mat)
		_:
			_assault(vest_mat, pack_mat, helmet_mat)


func _helmet(mat: StandardMaterial3D) -> MeshInstance3D:
	var h := MeshInstance3D.new()
	h.name = "Helmet"
	var mesh := SphereMesh.new()
	mesh.radius = 0.14
	mesh.height = 0.22
	mesh.radial_segments = 8
	mesh.rings = 4
	h.mesh = mesh
	h.material_override = mat
	h.position = Vector3(0.0, 0.77, 0.01)
	h.scale = Vector3(1.0, 0.85, 1.12)
	add_child(h)
	return h


func _assault(vest_mat: StandardMaterial3D, pack_mat: StandardMaterial3D, helmet_mat: StandardMaterial3D) -> void:
	_helmet(helmet_mat)
	_box(self, "Vest", Vector3(0.5, 0.42, 0.3), Vector3(0.0, 0.31, 0.0), vest_mat)
	_box(self, "Pack", Vector3(0.3, 0.34, 0.14), Vector3(0.0, 0.3, 0.2), pack_mat)


func _engineer(vest_mat: StandardMaterial3D, pack_mat: StandardMaterial3D, helmet_mat: StandardMaterial3D) -> void:
	_helmet(helmet_mat)
	_box(self, "Vest", Vector3(0.5, 0.42, 0.3), Vector3(0.0, 0.31, 0.0), vest_mat)
	_box(self, "Pack", Vector3(0.42, 0.56, 0.22), Vector3(0.0, 0.27, 0.23), pack_mat)
	_box(self, "Shovel", Vector3(0.08, 0.6, 0.03), Vector3(0.14, 0.25, 0.36), _mat("steel", Color(0.35, 0.36, 0.38)))
	_box(self, "HelmetTape", Vector3(0.3, 0.03, 0.3), Vector3(0.0, 0.82, 0.01), _mat("tape", Color(0.95, 0.75, 0.1), true))


func _medic(pack_mat: StandardMaterial3D, helmet_mat: StandardMaterial3D) -> void:
	_helmet(helmet_mat)
	_box(self, "Pack", Vector3(0.38, 0.42, 0.2), Vector3(0.0, 0.3, 0.22), _mat("medpack", Color(0.82, 0.82, 0.78)))
	_box(self, "Bandolier", Vector3(0.5, 0.1, 0.28), Vector3(0.0, 0.24, 0.0), pack_mat)
	var white := _mat("cross_white", Color(0.95, 0.95, 0.95), true)
	var red := _mat("cross_red", Color(0.85, 0.1, 0.1), true)
	var cross := Node3D.new()
	cross.name = "MedicCross"
	cross.position = Vector3(0.0, 0.79, -0.145)  # Front of the helmet
	add_child(cross)
	_box(cross, "Plate", Vector3(0.1, 0.1, 0.01), Vector3.ZERO, white)
	_box(cross, "Bar1", Vector3(0.07, 0.022, 0.012), Vector3.ZERO, red)
	_box(cross, "Bar2", Vector3(0.022, 0.07, 0.012), Vector3.ZERO, red)


func _sniper(vest_mat: StandardMaterial3D, helmet_mat: StandardMaterial3D) -> void:
	# Boonie hat: a crown and a wide brim
	var crown := MeshInstance3D.new()
	crown.name = "Boonie"
	var crown_mesh := CylinderMesh.new()
	crown_mesh.top_radius = 0.1
	crown_mesh.bottom_radius = 0.12
	crown_mesh.height = 0.1
	crown_mesh.radial_segments = 8
	crown.mesh = crown_mesh
	crown.material_override = helmet_mat
	crown.position = Vector3(0.0, 0.8, 0.0)
	add_child(crown)
	var brim := MeshInstance3D.new()
	brim.name = "BoonieBrim"
	var brim_mesh := CylinderMesh.new()
	brim_mesh.top_radius = 0.22
	brim_mesh.bottom_radius = 0.22
	brim_mesh.height = 0.02
	brim_mesh.radial_segments = 8
	brim.mesh = brim_mesh
	brim.material_override = helmet_mat
	brim.position = Vector3(0.0, 0.76, 0.0)
	add_child(brim)
	_box(self, "Vest", Vector3(0.48, 0.34, 0.28), Vector3(0.0, 0.34, 0.0), vest_mat)
	var leaf := _mat("ghillie", Color(0.28, 0.34, 0.18))
	var ghillie := Node3D.new()
	ghillie.name = "Ghillie"
	add_child(ghillie)
	for i in 6:
		var x := -0.24 + 0.096 * i
		_box(ghillie, "Strip%d" % i, Vector3(0.07, 0.3, 0.03), Vector3(x, 0.26 + 0.03 * (i % 2), 0.16), leaf)
	_box(ghillie, "ShoulderL", Vector3(0.16, 0.05, 0.2), Vector3(-0.27, 0.6, 0.0), leaf)
	_box(ghillie, "ShoulderR", Vector3(0.16, 0.05, 0.2), Vector3(0.27, 0.6, 0.0), leaf)


## A box part: adds a MeshInstance3D under `parent` with a shared material, no shadows; a detail
## part (DETAIL_PARTS, the ghillie strips) is drawn only within DETAIL_RANGE.
func _box(parent: Node3D, part: String, size: Vector3, pos: Vector3, mat: StandardMaterial3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = part
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if part in DETAIL_PARTS or part.begins_with("Strip"):
		mi.visibility_range_end = DETAIL_RANGE
	parent.add_child(mi)
	return mi
