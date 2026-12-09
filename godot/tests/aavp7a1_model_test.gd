## Headless test for the USMC APC's look (Aavp7a1Model): three shared meshes (hull, weapon station,
## guns), one draw call each, the real vehicle's size, the scene's pivots and muzzle where the
## model puts the weapon station and the 12.7 mm, the scene dressed in _ready through code_model,
## the tracks on the ground at rest, and the OPFOR BTR-60PB left as it was.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot --script res://tests/aavp7a1_model_test.gd

extends "res://tests/test_base.gd"

const AAV_SCENE := "res://scenes/vehicles/apc_aavp7a1.tscn"
const BTR_SCENE := "res://scenes/vehicles/apc_btr60pb.tscn"
const MAX_TRIANGLES := 3000  ## All three meshes together


func _run() -> void:
	_test_meshes()
	await _test_scene()
	if not _load_map(TEST_DESERT):
		_finish()
		return
	await _test_at_rest()
	_finish()


static func _triangles(mesh: ArrayMesh) -> int:
	var n := 0
	for i in range(mesh.get_surface_count()):
		n += mesh.surface_get_array_len(i) / 3
	return n


func _test_meshes() -> void:
	var meshes: Array[ArrayMesh] = [Aavp7a1Model.hull(), Aavp7a1Model.turret(), Aavp7a1Model.guns()]
	var tris := 0
	for m in meshes:
		_check(m.get_surface_count() == 1, "each part is one surface (one draw call)")
		tris += _triangles(m)
	_check(Aavp7a1Model.hull() == meshes[0], "the meshes are built once and shared")
	_check(tris > 500 and tris <= MAX_TRIANGLES, "triangles within budget (%d)" % tris)

	var ground := Aavp7a1Model.GROUND_Y
	var box := Aavp7a1Model.hull().get_aabb()
	_check(absf(box.size.z - Aavp7a1Model.LENGTH) < 0.05, "7.94 m long, like the real one (%.2f)" % box.size.z)
	_check(box.size.x > 3.2 and box.size.x < 3.3, "3.27 m wide across the tracks (%.2f)" % box.size.x)
	_check(absf(box.position.y - ground) < 0.01, "the tracks reach the ground line (%.2f)" % (box.position.y - ground))
	# Hull roof (antennas left out: the highest point within the roof's outline but off the corners)
	var verts: PackedVector3Array = Aavp7a1Model.hull().surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var roof := -INF
	for v: Vector3 in verts:
		if absf(v.x) < 1.2 and v.z > Aavp7a1Model._z(3.0) and v.z < Aavp7a1Model._z(7.0):
			roof = maxf(roof, v.y - ground)
	_check(absf(roof - Aavp7a1Model.ROOF_H) < 0.02, "the hull roof is %.2f m up (%.2f)" % [Aavp7a1Model.ROOF_H, roof])
	# Weapon station: its top over the roof, in the hull frame
	var top := Aavp7a1Model.turret().get_aabb().end.y + Aavp7a1Model.TURRET_POS.y - ground
	_check(top > 3.0 and top < 3.3, "the weapon station tops out near the real 3.26 m (%.2f)" % top)
	# The 12.7 mm's barrel ends at the muzzle
	var gun_box := Aavp7a1Model.guns().get_aabb()
	_check(absf(gun_box.position.z - Aavp7a1Model.MUZZLE_POS.z) < 0.01, "the longest barrel ends at the muzzle (%.2f)" % gun_box.position.z)


func _test_scene() -> void:
	var apc := (load(AAV_SCENE) as PackedScene).instantiate() as ApcController
	apc.freeze = true
	root.add_child(apc)
	await _frames(2)
	_check(apc.vehicle_name == "AAVP7A1" and apc.owner_team == Teams.USMC, "the USMC's AAVP7A1")
	_check(is_equal_approx(apc.max_speed, 20.0), "governed at the real 72 km/h on roads")
	_check((apc.get_node("HullMesh") as MeshInstance3D).mesh == Aavp7a1Model.hull(), "the hull is dressed in _ready")
	_check((apc.get_node("TurretPivot/TurretMesh") as MeshInstance3D).mesh == Aavp7a1Model.turret(), "the weapon station is dressed")
	_check((apc.get_node("TurretPivot/GunPivot/GunMesh") as MeshInstance3D).mesh == Aavp7a1Model.guns(), "the guns are dressed")
	_check(apc.turret_pivot.position.is_equal_approx(Aavp7a1Model.TURRET_POS), "TurretPivot stands where the model's weapon station is")
	_check(apc.gun_pivot.position.is_equal_approx(Aavp7a1Model.GUN_POS), "GunPivot sits at the guns' axis")
	_check(apc.muzzle.position.is_equal_approx(Aavp7a1Model.MUZZLE_POS), "Muzzle is the 12.7 mm's")
	var wheels := 0
	var shown := 0
	for child in apc.get_children():
		if child is VehicleWheel3D:
			wheels += 1
			for c in child.get_children():
				if c is MeshInstance3D:
					shown += 1
	_check(wheels == 8 and shown == 0, "eight physics wheels, hidden under the tracks (%d, %d shown)" % [wheels, shown])
	# The hull collision box spans the hull from its belly line to the roof
	var col := apc.get_node("HullCollision") as CollisionShape3D
	var shape := col.shape as BoxShape3D
	var col_top := col.position.y + shape.size.y * 0.5 - Aavp7a1Model.GROUND_Y
	_check(absf(col_top - Aavp7a1Model.ROOF_H) < 0.05, "the collision box reaches the roof (%.2f)" % col_top)
	apc.queue_free()

	var btr := (load(BTR_SCENE) as PackedScene).instantiate() as ApcController
	btr.freeze = true
	root.add_child(btr)
	await _frames(2)
	_check(btr.code_model == null and btr.vehicle_name == "BTR-60PB", "the BTR-60PB keeps its own scene model")
	btr.queue_free()
	await _frames(1)


## On the map, settled on its springs: the tracks touch the ground.
func _test_at_rest() -> void:
	var apc: ApcController = null
	for node in root.get_tree().get_nodes_in_group(ApcController.GROUP):
		if (node as ApcController).vehicle_name == "AAVP7A1":
			apc = node as ApcController
	if apc == null:
		_fail("test_desert.tscn has no AAVP7A1")
		return
	await _seconds(2.0)
	var space := apc.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(apc.global_position + Vector3.UP * 4.0, apc.global_position + Vector3.DOWN * 6.0, 1)
	q.exclude = [apc.get_rid()]
	var hit := space.intersect_ray(q)
	_check(not hit.is_empty(), "ground under the AAVP7A1")
	if hit.is_empty():
		return
	var gap := apc.global_position.y + Aavp7a1Model.GROUND_Y - (hit.position as Vector3).y
	_check(absf(gap) < 0.1, "the tracks sit on the ground at rest (%.2f m)" % gap)
