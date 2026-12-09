## Headless test for the utility vehicle's look (HmmwvModel): one shared body mesh in one draw
## call, the real vehicle's proportions (a high hood, a short windscreen, fenders clear of the
## tyres), wheels with nothing proud of the sidewall at their physics radius, the scene dressed in
## _ready, the roof inside the collision box, and the tyres on the ground at rest.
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
	_check(is_equal_approx(HmmwvModel.HALF_WIDTH * 2.0, 2.16) and box.size.x < 2.5, "2.16 m across the fenders, under 2.5 m across the mirrors (%.2f)" % box.size.x)
	_check(box.size.z > 4.5 and box.size.z < 4.7, "about the real 4.6 m long (%.2f)" % box.size.z)
	_check(box.position.y > ground + 0.3, "the frame clears the ground (%.2f m)" % (box.position.y - ground))
	# Roof: its rear corner, clear of the ring and the gun
	var roof := _highest_at(body, Vector2(-HmmwvModel.CAB_HALF, HmmwvModel._z(2.88)))
	_check(absf(roof - ground - ROOF_HEIGHT) < 0.02, "the roof is %.2f m up (%.2f)" % [ROOF_HEIGHT, roof - ground])
	# Hood: high and long, so the windscreen above it is short (the gun's barrel, over the middle,
	# is left out)
	var verts: PackedVector3Array = body.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var nose := HmmwvModel._z(-0.47)
	var cowl := HmmwvModel._z(0.98)
	var hood := -INF
	var nose_top := -INF
	for v: Vector3 in verts:
		if absf(v.x) > 0.2 and v.z > nose - 0.01 and v.z < cowl - 0.05:
			hood = maxf(hood, v.y - ground)
			if v.z < nose + 0.1:
				nose_top = maxf(nose_top, v.y - ground)
	_check(hood > 1.30 and hood < 1.40, "the hood rises to about 1.36 m at the windscreen (%.2f)" % hood)
	_check(nose_top > 1.0 and nose_top < 1.15, "the nose stands about 1.1 m high (%.2f)" % nose_top)
	_check(ROOF_HEIGHT - hood < 0.55, "a short windscreen: %.2f m from hood to roof" % (ROOF_HEIGHT - hood))
	# Fenders clear the tyres: no body corner inside a resting tyre's space
	var in_tyre := 0
	for v: Vector3 in verts:
		var h := v.y - ground
		var ax := absf(v.x)
		var t0 := HmmwvModel.TRACK_HALF - HmmwvModel.TYRE_WIDTH * 0.5 - 0.01
		var t1 := HmmwvModel.TRACK_HALF + HmmwvModel.TYRE_WIDTH * 0.5 + 0.01
		if ax > t0 and ax < t1 and h < 0.95 and absf(absf(v.z) - HmmwvModel.AXLE_Z) < 0.46:
			in_tyre += 1
	_check(in_tyre == 0, "the fenders clear the tyres (%d body points inside)" % in_tyre)
	# The gun stands on the ring above the roof
	_check(box.end.y - ground > 3.0, "the antennas and the gun stand above the roof")

	var wheel := HmmwvModel.wheel()
	_check(wheel.get_surface_count() == 1, "the wheel is one surface")
	_check(_triangles(wheel) <= MAX_WHEEL_TRIANGLES, "wheel triangles within budget (%d)" % _triangles(wheel))
	var wb := wheel.get_aabb()
	_check(absf(wb.size.x * 0.5 - 0.46) < 0.01 and absf(wb.size.z * 0.5 - 0.46) < 0.01, "the tyre's radius is the wheel's 0.46 m")
	_check(absf(wb.size.y - 0.31) < 0.001, "nothing stands proud of the sidewalls (%.3f m across)" % wb.size.y)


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
		_check(is_equal_approx(absf(w.position.x), HmmwvModel.TRACK_HALF) and is_equal_approx(absf(w.position.z), HmmwvModel.AXLE_Z),
			"%s stands at the real track and wheelbase, under the model's fenders" % w.name)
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
