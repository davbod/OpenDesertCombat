## Headless test for the utility vehicle's look (HmmwvModel): one shared body mesh in one draw
## call, the real vehicle's proportions, the wheels' mesh matching their physics radius, the scene
## dressed in _ready, the roof inside the collision box, and the tyres on the ground at rest.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot --script res://tests/hmmwv_model_test.gd

extends "res://tests/test_base.gd"

const HUMVEE_SCENE := "res://scenes/vehicles/humvee.tscn"
const MAX_BODY_TRIANGLES := 2000
const MAX_WHEEL_TRIANGLES := 400
const ROOF_HEIGHT := 1.83  ## m above the ground (the real vehicle's 1.83 m)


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
	var body := HmmwvModel.body()
	_check(body == HmmwvModel.body(), "the body mesh is built once and shared")
	_check(body.get_surface_count() == 1, "the body is one surface (one draw call)")
	var tris := _triangles(body)
	_check(tris > 300 and tris <= MAX_BODY_TRIANGLES, "body triangles within budget (%d)" % tris)
	var mat := body.surface_get_material(0) as StandardMaterial3D
	_check(mat != null and mat.vertex_color_use_as_albedo, "the body is coloured per vertex")

	var box := body.get_aabb()
	var ground := HmmwvModel.GROUND_Y
	_check(absf(box.size.x - 2.3) < 0.2, "about 2.3 m wide across the fenders (%.2f)" % box.size.x)
	_check(box.size.z > 4.3 and box.size.z < 4.7, "about 4.5 m long (%.2f)" % box.size.z)
	_check(box.position.y > ground + 0.3, "the frame clears the ground (%.2f m)" % (box.position.y - ground))
	# Roof: its rear corner, clear of the ring and the gun
	var roof := _highest_at(body, Vector2(-0.93, 0.86))
	_check(absf(roof - ground - ROOF_HEIGHT) < 0.02, "the roof is %.2f m up (%.2f)" % [ROOF_HEIGHT, roof - ground])
	# The gun stands on the ring above the roof
	_check(box.end.y - ground > 3.0, "the antennas and the gun stand above the roof")

	var wheel := HmmwvModel.wheel()
	_check(wheel.get_surface_count() == 1, "the wheel is one surface")
	_check(_triangles(wheel) <= MAX_WHEEL_TRIANGLES, "wheel triangles within budget (%d)" % _triangles(wheel))
	var wb := wheel.get_aabb()
	_check(absf(wb.size.x * 0.5 - 0.46) < 0.01 and absf(wb.size.z * 0.5 - 0.46) < 0.01, "the tyre's radius is the wheel's 0.46 m")


## Highest vertex within 0.15 m of (x, z) on the body, in the mesh frame.
func _highest_at(mesh: ArrayMesh, xz: Vector2) -> float:
	var verts: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var best := -INF
	for v: Vector3 in verts:
		if absf(v.x - xz.x) < 0.15 and absf(v.z - xz.y) < 0.15:
			best = maxf(best, v.y)
	return best


func _test_scene() -> void:
	var car := (load(HUMVEE_SCENE) as PackedScene).instantiate() as HumveeController
	car.freeze = true
	root.add_child(car)
	await _frames(2)
	var body_mesh := car.get_node_or_null("BodyMesh") as MeshInstance3D
	_check(body_mesh != null and body_mesh.mesh == HmmwvModel.body(), "the scene's BodyMesh shows the model")
	_check(body_mesh != null and body_mesh.position == Vector3.ZERO, "the body sits at the vehicle's origin")
	_check(car.get_node_or_null("CabMesh") == null, "the old cab box is gone")
	var wheels := 0
	for child in car.get_children():
		var w := child as VehicleWheel3D
		if w == null:
			continue
		wheels += 1
		var tyre := w.get_node_or_null("Mesh") as MeshInstance3D
		_check(tyre != null and tyre.mesh == HmmwvModel.wheel(), "%s shows the shared wheel" % w.name)
		_check(is_equal_approx(w.wheel_radius, 0.46), "%s keeps its 0.46 m radius" % w.name)
		# Fully extended the tyre reaches below the model's ground: the springs sag that much at rest
		var sag := HmmwvModel.GROUND_Y - (w.position.y - w.wheel_rest_length - w.wheel_radius)
		_check(sag > 0.05 and sag < 0.2, "%s sags %.2f m onto the model's ground" % [w.name, sag])
	_check(wheels == 4, "four wheels")
	var col := car.get_node("ChassisCollision") as CollisionShape3D
	var shape := col.shape as BoxShape3D
	var top := col.position.y + shape.size.y * 0.5
	_check(absf(top - (HmmwvModel.GROUND_Y + ROOF_HEIGHT)) < 0.05, "the collision box reaches the roof (%.2f)" % top)
	car.queue_free()
	await _frames(1)


## On the map, settled on its springs: the tyres touch the ground and the body floats clear of it.
func _test_at_rest() -> void:
	var car := _find("Humvee") as HumveeController
	if car == null:
		_fail("test_desert.tscn has no Humvee")
		return
	await _seconds(2.0)
	var space := car.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(car.global_position + Vector3.UP * 3.0, car.global_position + Vector3.DOWN * 5.0, 1)
	q.exclude = [car.get_rid()]
	var hit := space.intersect_ray(q)
	_check(not hit.is_empty(), "ground under the utility vehicle")
	if hit.is_empty():
		return
	var model_ground := car.global_position.y + HmmwvModel.GROUND_Y
	var gap := model_ground - (hit.position as Vector3).y
	_check(absf(gap) < 0.12, "the tyres sit on the ground at rest (%.2f m)" % gap)
