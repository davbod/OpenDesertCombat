## Tank view test: the gun barrel is thin and the gunner's eye sits beside and above it, so the
## barrel no longer covers the crosshair; the shell still leaves for the point under the
## crosshair (parallax correction) at 50, 150 and 400 m.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/tank_view_test.gd

extends "res://tests/test_base.gd"

const TANK_LANE := Vector3(-1200, 0, 1200)  ## Open desert, as in handling_test.gd
const OLD_BARREL_DIAMETER := 0.75  ## m, the box the barrel used to be (its height)
const MAX_ANGLE_ERROR_DEG := 0.05

var player: PlayerController
var tank: TankController


func _run() -> void:
	if not _load_map(TEST_DESERT):
		_finish()
		return
	player = _find("Player") as PlayerController
	tank = _find("Tank") as TankController
	if not (player and tank):
		_fail("test_desert.tscn is missing the Player or the Tank")
		_finish()
		return
	await _ticks(10)
	tank.global_transform = Transform3D(Basis.IDENTITY, TANK_LANE + Vector3(0, 1.0, 0))
	tank.linear_velocity = Vector3.ZERO
	tank.angular_velocity = Vector3.ZERO
	await _ticks(45)

	_test_barrel_is_thin()
	await _test_camera_beside_barrel()
	await _test_shot_converges()
	_finish()


func _test_barrel_is_thin() -> void:
	print("\n-- The barrel is thin")
	var barrel := tank.turret_pivot.get_node("BarrelPivot/BarrelMesh") as MeshInstance3D
	var cyl := barrel.mesh as CylinderMesh
	_check(cyl != null, "the barrel is a cylinder")
	var diameter := cyl.top_radius * 2.0
	_check(diameter <= OLD_BARREL_DIAMETER * 0.5 and diameter >= OLD_BARREL_DIAMETER * 0.4,
			"barrel diameter is 40-50%% of the old one (%.2f m of %.2f m)" % [diameter, OLD_BARREL_DIAMETER])
	_check(cyl.height >= 4.0, "the barrel keeps its length (%.1f m)" % cyl.height)
	_check(tank.turret_pivot.get_node_or_null("BarrelPivot/MuzzleBrake") != null
			and tank.turret_pivot.get_node_or_null("BarrelPivot/BoreEvacuator") != null,
			"bore evacuator and muzzle brake are modelled")


func _test_camera_beside_barrel() -> void:
	print("\n-- The eye sits beside and above the barrel")
	player._enter_vehicle(tank)
	await _ticks(2)
	if player.use_chase_camera:
		_press_v()
		await _ticks(2)
	_check(not player.use_chase_camera, "the sight camera is active")
	var axis_origin: Vector3 = tank.barrel_pivot.global_position
	var gun: Vector3 = -tank.muzzle.global_transform.basis.z
	var rel: Vector3 = player.camera.global_position - axis_origin
	var along := rel.dot(gun)
	var perp := rel - gun * along
	var right := perp.dot(tank.global_transform.basis.x)
	print("  INFO  eye %.2f m right, %.2f m up of the barrel axis" % [right, perp.y])
	_check(right >= 0.6 and right <= 0.9, "the eye is 0.6-0.9 m right of the barrel axis")
	_check(perp.y > 0.5 and perp.y < 1.1, "the eye is well above the axis, clear of the turret roof")
	_check(tank.turret_pivot.global_position.y + 0.375 < player.camera.global_position.y - 0.4, "the eye is at least 0.4 m over the turret roof")
	var barrel_radius := ((tank.turret_pivot.get_node("BarrelPivot/BarrelMesh") as MeshInstance3D).mesh as CylinderMesh).top_radius
	_check(perp.length() > barrel_radius * 3.0, "the sight line clears the barrel (%.2f m off the axis)" % perp.length())
	player._exit_vehicle()


func _test_shot_converges() -> void:
	print("\n-- The shell leaves for the crosshair point at 50, 150 and 400 m")
	var targets: Array[StaticBody3D] = []
	for dist: float in [50.0, 150.0, 400.0]:
		for yaw_deg: float in [0.0, 35.0]:
			tank.turret_pivot.rotation.y = deg_to_rad(yaw_deg)
			tank._turret_yaw = tank.turret_pivot.rotation.y
			tank.barrel_pivot.rotation.x = 0.0
			tank._barrel_pitch = 0.0
			var eye := tank.get_sight_origin()
			var dir: Vector3 = -tank.muzzle.global_transform.basis.z
			var wall := StaticBody3D.new()
			wall.collision_layer = 1
			var shape := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(60, 30, 1)
			shape.shape = box
			wall.add_child(shape)
			map.add_child(wall)
			targets.append(wall)
			var crosshair := eye + dir * dist
			wall.look_at_from_position(crosshair, crosshair + dir, Vector3.UP)
			await _ticks(1)
			var aim := tank.get_aim_point()
			_check(aim.distance_to(crosshair) < 0.6, "%.0f m, turret %.0f°: aim point is the crosshair point (off %.2f m)" % [dist, yaw_deg, aim.distance_to(crosshair)])
			var shot := tank.get_shot_direction()
			var muzzle := tank.muzzle.global_position
			# Where the shot's ray crosses the plane of the wall, against the crosshair point
			var denom := shot.dot(dir)
			var t := (crosshair - muzzle).dot(dir) / denom
			var landing := muzzle + shot * t
			var err_deg := rad_to_deg(atan2(landing.distance_to(crosshair), t))
			_check(err_deg < MAX_ANGLE_ERROR_DEG, "%.0f m, turret %.0f°: shot lands %.3f m from the crosshair (%.4f°)" % [dist, yaw_deg, landing.distance_to(crosshair), err_deg])
			_check(shot.angle_to(dir) > 0.0 and rad_to_deg(shot.angle_to(dir)) < 2.0, "the correction is small (%.2f°)" % rad_to_deg(shot.angle_to(dir)))
			wall.queue_free()
			await _ticks(1)

	# An obstacle closer than the muzzle must not turn the shot back
	tank.turret_pivot.rotation.y = 0.0
	var near := StaticBody3D.new()
	near.collision_layer = 1
	var ns := CollisionShape3D.new()
	var nb := BoxShape3D.new()
	nb.size = Vector3(4, 4, 0.2)
	ns.shape = nb
	near.add_child(ns)
	map.add_child(near)
	near.global_position = tank.get_sight_origin() + (-tank.muzzle.global_transform.basis.z) * 0.5
	await _ticks(1)
	_check(tank.get_shot_direction().dot(-tank.muzzle.global_transform.basis.z) > 0.9, "a hit behind the muzzle is ignored, the shot still goes forward")
	near.queue_free()


func _press_v() -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = KEY_V
		ev.keycode = KEY_V
		ev.pressed = pressed
		root.push_input(ev, true)
