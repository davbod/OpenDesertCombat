## Vehicle camera test: the tank's chase camera looks where the turret points. The mouse turns
## the turret (through the tank's own input path) and the camera swings with it while the hull
## keeps its heading; the barrel's elevation leaves the chase camera's pitch alone; the sight
## camera (V) looks along the gun; leaving the tank gives the soldier his camera back.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/vehicle_camera_test.gd

extends "res://tests/test_base.gd"

const TANK_LANE := Vector3(-1200, 0, 1200)  ## Open desert, as in handling_test.gd
const ALIGN_TOLERANCE_DEG := 0.5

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

	await _test_chase_follows_turret()
	await _test_sight_follows_gun()
	await _test_hull_turns_underneath()
	_test_exit_restores_soldier_camera()
	await _test_reenter()
	await _test_aircraft_view()
	_finish()


func _test_chase_follows_turret() -> void:
	print("\n-- Chase camera follows the turret, not the hull or the barrel")
	player._enter_vehicle(tank)
	await _ticks(2)
	_check(player.use_chase_camera, "entering the tank starts in the chase camera")
	_check(tank.turret_pivot.is_ancestor_of(player.camera),
			"the chase camera rides on the turret")
	_check_aligned(_flat_angle(_cam_forward(), _turret_forward()), "the camera looks along the centred turret")

	var hull_heading: float = _heading_deg(tank)
	var pitch_before: float = _cam_pitch_deg()
	# Mouse left until the turret has turned 60° left of the hull
	var turned: float = await _turn_turret_by(60.0)
	_check(turned >= 59.0, "the mouse turns the turret 60° left (turned %.1f°)" % turned)
	_check(absf(wrapf(_heading_deg(tank) - hull_heading, -180.0, 180.0)) < 0.5,
			"the hull keeps its heading while the turret turns")
	var off: float = _flat_angle(_cam_forward(), _turret_forward())
	_check_aligned(off, "the camera looks along the turret after it turned 60° left")
	_check(_flat_angle(_cam_forward(), -tank.global_transform.basis.z) > 55.0,
			"the camera no longer looks along the hull")

	turned = await _turn_turret_by(-150.0)
	_check(turned <= -149.0, "the mouse turns the turret 150° right (turned %.1f°)" % turned)
	_check_aligned(_flat_angle(_cam_forward(), _turret_forward()), "the camera looks along the turret after it turned 150° right")

	# Full elevation: the gun pitches, the chase camera keeps its pitch (and the horizon)
	await _mouse_until(Vector2(0.0, -20.0), func() -> bool:
		return tank.barrel_pivot.rotation.x >= deg_to_rad(tank.barrel_pitch_max) - 0.001)
	print("  INFO  barrel elevation %.1f°, camera pitch %.2f° (was %.2f°)" % [
		rad_to_deg(tank.barrel_pivot.rotation.x), _cam_pitch_deg(), pitch_before])
	_check(tank.barrel_pivot.rotation.x >= deg_to_rad(tank.barrel_pitch_max) - 0.001,
			"the mouse elevates the barrel to its maximum")
	_check(absf(_cam_pitch_deg() - pitch_before) < 0.1,
			"the chase camera's pitch doesn't follow the barrel (%.2f° → %.2f°)" % [pitch_before, _cam_pitch_deg()])
	_check(absf(player.camera.global_transform.basis.x.y) < 0.01, "the chase camera doesn't roll")


func _test_sight_follows_gun() -> void:
	print("\n-- Sight camera (V) looks along the gun")
	_press_v()
	await _ticks(2)
	_check(not player.use_chase_camera, "V switches to the sight camera")
	_check(tank.barrel_pivot.is_ancestor_of(player.camera), "the sight camera rides on the gun")
	var gun: Vector3 = -tank.muzzle.global_transform.basis.z
	var off: float = rad_to_deg(_cam_forward().angle_to(gun))
	_check_aligned(off, "the sight looks along the elevated gun")
	await _turn_turret_by(40.0)
	gun = -tank.muzzle.global_transform.basis.z
	_check_aligned(rad_to_deg(_cam_forward().angle_to(gun)), "the sight follows the turret as it turns")

	_press_v()
	await _ticks(2)
	_check(player.use_chase_camera and tank.turret_pivot.is_ancestor_of(player.camera)
			and not tank.barrel_pivot.is_ancestor_of(player.camera), "V switches back to the chase camera")
	_check_aligned(_flat_angle(_cam_forward(), _turret_forward()), "the chase camera looks along the turret again")


func _test_hull_turns_underneath() -> void:
	print("\n-- The hull pivots; the camera stays on the turret")
	var hull_heading: float = _heading_deg(tank)
	var gun_before: Vector3 = _turret_forward()
	Input.action_press("move_left")
	await _ticks(90)
	Input.action_release("move_left")
	await _ticks(30)
	var hull_turned: float = wrapf(_heading_deg(tank) - hull_heading, -180.0, 180.0)
	print("  INFO  hull turned %.1f°" % hull_turned)
	_check(hull_turned > 20.0, "A pivots the hull left with the turret turned")
	_check_aligned(_flat_angle(_cam_forward(), _turret_forward()), "the camera still looks along the turret after the hull pivoted")
	var gun_drift: float = _flat_angle(gun_before, _turret_forward())
	print("  INFO  turret heading drifted %.2f° while the hull turned %.1f°" % [gun_drift, hull_turned])
	_check(gun_drift < 1.0, "the stabilised turret keeps its world heading while the hull pivots (%.2f°)" % gun_drift)


func _test_exit_restores_soldier_camera() -> void:
	print("\n-- Leaving the tank gives the soldier his camera back")
	player._exit_vehicle()
	_check(player.camera_pivot.get_parent() == player, "the camera is back on the soldier")
	_check(player.camera_pivot.position.is_equal_approx(Vector3(0, 0.6, 0))
			and player.camera_pivot.rotation.is_zero_approx(), "at the soldier's eye height, level")
	_check(player.camera.current, "the soldier's camera is the current camera")
	_check(not tank.is_occupied, "the tank is empty")


func _test_reenter() -> void:
	print("\n-- Getting back in: the camera goes back on the turret")
	player._enter_vehicle(tank)
	await _ticks(2)
	_check(tank.turret_pivot.is_ancestor_of(player.camera), "the chase camera rides on the turret again")
	_check_aligned(_flat_angle(_cam_forward(), _turret_forward()), "the camera looks along the turret after getting back in")
	player._exit_vehicle()
	_check(player.camera_pivot.get_parent() == player, "the camera is back on the soldier again")


func _test_aircraft_view() -> void:
	print("\n-- View distance: the soldier and the tank see RenderBudget.VIEW_DISTANCE, a pilot further")
	var heli := _find("Helicopter") as HelicopterController
	var world_env := player.camera.get_world_3d().environment
	_check(is_equal_approx(player.camera.far, RenderBudget.VIEW_DISTANCE) and player.camera.environment == null,
			"on foot: %.0f m and the map's haze" % RenderBudget.VIEW_DISTANCE)
	player._enter_vehicle(tank)
	await _ticks(2)
	_check(is_equal_approx(player.camera.far, RenderBudget.VIEW_DISTANCE) and player.camera.environment == null,
			"in the tank: the same")
	player._exit_vehicle()
	if heli == null:
		_fail("test_desert.tscn has no Helicopter")
		return
	var end_before := world_env.fog_depth_end
	player._enter_vehicle(heli)
	await _ticks(2)
	var air := player.camera.environment
	_check(is_equal_approx(player.camera.far, RenderBudget.AIR_VIEW_DISTANCE) and air != null and air != world_env
			and air.fog_depth_end > end_before and air.fog_depth_end < RenderBudget.AIR_VIEW_DISTANCE,
			"in the helicopter: %.0f m, haze out to %.0f m on the camera's own copy" % [player.camera.far, air.fog_depth_end if air else 0.0])
	_check(is_equal_approx(world_env.fog_depth_end, end_before), "the map's Environment is untouched")
	player._exit_vehicle()
	_check(is_equal_approx(player.camera.far, RenderBudget.VIEW_DISTANCE) and player.camera.environment == null,
			"out of the helicopter: back to %.0f m" % RenderBudget.VIEW_DISTANCE)


# --- Helpers ---

## Moves the "mouse" sideways until the turret has turned `deg` (positive = left) relative to
## the hull; returns how far it turned.
func _turn_turret_by(deg: float) -> float:
	var start: float = tank.turret_pivot.rotation.y
	var target: float = start + deg_to_rad(deg)
	var step := Vector2(-10.0 if deg > 0.0 else 10.0, 0.0)
	await _mouse_until(step, func() -> bool:
		return (tank.turret_pivot.rotation.y - target) * signf(deg) >= 0.0)
	return rad_to_deg(tank.turret_pivot.rotation.y - start)


## Sends mouse motion `step` (pixels) through the viewport, one event per tick, until `done`
## (at most 600 events). In local coordinates: the headless root window is 64×64 px and the
## canvas_items stretch would scale it.
func _mouse_until(step: Vector2, done: Callable) -> void:
	for i in range(600):
		if done.call():
			return
		var ev := InputEventMouseMotion.new()
		ev.relative = step
		root.push_input(ev, true)
		await _ticks(1)


func _press_v() -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = KEY_V
		ev.keycode = KEY_V
		ev.pressed = pressed
		root.push_input(ev, true)


## Checks that the camera is within ALIGN_TOLERANCE_DEG of where it should look.
func _check_aligned(off_deg: float, msg: String) -> void:
	_check(off_deg < ALIGN_TOLERANCE_DEG, "%s (off by %.2f°)" % [msg, off_deg])


func _cam_forward() -> Vector3:
	return -player.camera.global_transform.basis.z


func _turret_forward() -> Vector3:
	return -tank.turret_pivot.global_transform.basis.z


func _cam_pitch_deg() -> float:
	return rad_to_deg(asin(clampf(_cam_forward().y, -1.0, 1.0)))


## Angle between two directions on the XZ plane, in degrees.
func _flat_angle(a: Vector3, b: Vector3) -> float:
	return absf(rad_to_deg(Vector2(a.x, a.z).angle_to(Vector2(b.x, b.z))))


## Heading of the body's nose (-Z) in degrees, increasing as it turns left.
func _heading_deg(body: Node3D) -> float:
	var f: Vector3 = -body.global_transform.basis.z
	return rad_to_deg(atan2(-f.x, -f.z))
