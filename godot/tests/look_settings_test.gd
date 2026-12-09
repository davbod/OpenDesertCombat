## Headless test for Sprint 4.3 — look settings in the controllers: a synthetic mouse motion
## sent to the soldier, tank, helicopter and jet: 1.00× is each controller's tuned feel, 2.00×
## doubles it, invert Y flips only the vertical. The field of view reaches the player camera
## and stays with it inside a vehicle, and a soldier with input off ignores the mouse.
## Restores the defaults and never saves.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/look_settings_test.gd
## Exits non-zero if any check fails. Helpers live in test_base.gd.

extends "res://tests/test_base.gd"

const MOTION := Vector2(12.0, 6.0)  ## Pixels right and down

var player: PlayerController
var tank: TankController
var heli: HelicopterController
var jet: JetController


func _run() -> void:
	if not _load_map(TEST_DESERT):
		_finish()
		return
	player = _find("Player") as PlayerController
	tank = _find("Tank") as TankController
	heli = _find("Helicopter") as HelicopterController
	jet = _find("Jet") as JetController
	if not (player and tank and heli and jet and user_settings):
		_fail("test_desert.tscn is missing the Player, Tank, Helicopter or Jet (or Settings is not loaded)")
		_finish()
		return
	await _ticks(10)

	_test_look_scaling()
	await _test_fov()
	_test_input_disabled()
	_test_restore()
	_finish()


func _motion(relative: Vector2) -> InputEventMouseMotion:
	var ev := InputEventMouseMotion.new()
	ev.relative = relative
	return ev


## Each measure starts from zero and returns (effect of X, effect of Y) for one motion event.

func _player_look(relative: Vector2) -> Vector2:
	player.rotation.y = 0.0
	player.camera_pivot.rotation.x = 0.0
	player._unhandled_input(_motion(relative))
	return Vector2(player.rotation.y, player.camera_pivot.rotation.x)


func _tank_look(relative: Vector2) -> Vector2:
	tank._turret_yaw = 0.0
	tank._barrel_pitch = 0.0
	tank._unhandled_input(_motion(relative))
	return Vector2(tank._turret_yaw, tank._barrel_pitch)


func _heli_look(relative: Vector2) -> Vector2:
	heli.cyclic_roll = 0.0
	heli.cyclic_pitch = 0.0
	heli._unhandled_input(_motion(relative))
	return Vector2(heli.cyclic_roll, heli.cyclic_pitch)


func _jet_look(relative: Vector2) -> Vector2:
	jet.stick_roll = 0.0
	jet.stick_pitch = 0.0
	jet._unhandled_input(_motion(relative))
	return Vector2(jet.stick_roll, jet.stick_pitch)


## 1.00× gives `tuned`; 2.00× doubles both axes; invert Y (at 2.00×) flips only Y.
func _check_scaling(label: String, measure: Callable, tuned: Vector2) -> void:
	user_settings.mouse_sensitivity = 1.0
	user_settings.invert_y = false
	var base: Vector2 = measure.call(MOTION)
	user_settings.mouse_sensitivity = 2.0
	var doubled: Vector2 = measure.call(MOTION)
	user_settings.invert_y = true
	var inverted: Vector2 = measure.call(MOTION)
	user_settings.mouse_sensitivity = 1.0
	user_settings.invert_y = false
	_check(base.is_equal_approx(tuned), "%s: 1.00× is the tuned feel %s (%s)" % [label, tuned, base])
	_check(doubled.is_equal_approx(base * 2.0), "%s: 2.00× doubles it (%s)" % [label, doubled])
	_check(is_equal_approx(inverted.x, doubled.x) and is_equal_approx(inverted.y, -doubled.y), "%s: invert Y flips only the vertical (%s)" % [label, inverted])


func _test_look_scaling() -> void:
	print("\n-- Mouse motion %s through the sensitivity multiplier and invert Y" % MOTION)
	var ps := player.mouse_sensitivity
	_check_scaling("soldier", _player_look, Vector2(-MOTION.x * ps, -MOTION.y * ps))

	tank.occupy(player, TankController.SEAT_DRIVER)  # The mouse reaches the turret from a person in the driver's seat
	var ts := tank.turret_mouse_sensitivity
	_check_scaling("tank turret", _tank_look, Vector2(-MOTION.x * ts, -MOTION.y * ts))
	tank.leave(player)

	heli.occupy(player, HelicopterController.SEAT_PILOT)  # the cyclic answers a person flying
	var hs := heli.cyclic_sensitivity
	_check_scaling("helicopter cyclic", _heli_look, Vector2(-MOTION.x * hs, MOTION.y * hs))
	heli.leave(player)
	heli.cyclic_roll = 0.0
	heli.cyclic_pitch = 0.0

	jet.is_occupied = true
	var js := jet.mouse_sensitivity
	_check_scaling("jet stick", _jet_look, Vector2(-MOTION.x * js, MOTION.y * js))
	jet.is_occupied = false
	jet.stick_roll = 0.0
	jet.stick_pitch = 0.0


func _test_fov() -> void:
	print("\n-- Field of view: on the player camera, and kept inside a vehicle")
	_check(is_equal_approx(player.camera.fov, user_settings.fov), "the camera starts at the setting (%.0f°)" % player.camera.fov)
	user_settings.fov = 95.0
	_check(is_equal_approx(player.camera.fov, 95.0), "Settings.fov = 95 → the camera is at 95°")
	user_settings.fov = 150.0
	_check(is_equal_approx(player.camera.fov, UserSettings.FOV_MAX), "150 is clamped to %.0f°" % UserSettings.FOV_MAX)
	user_settings.fov = 95.0

	player._enter_vehicle(tank)
	await _ticks(2)
	_check(player.is_in_vehicle and tank.is_ancestor_of(player.camera_pivot), "in the tank, the camera rides along (on the tank or a mount on it)")
	_check(is_equal_approx(player.camera.fov, 95.0), "still 95° inside the tank")
	_check(root.get_camera_3d() == player.camera, "and it is the active camera")
	user_settings.fov = 70.0
	_check(is_equal_approx(player.camera.fov, 70.0), "changing it inside the tank applies at once (70°)")
	player._exit_vehicle()
	await _ticks(2)
	_check(not player.is_in_vehicle and is_equal_approx(player.camera.fov, 70.0), "back on foot: still 70°")
	user_settings.fov = UserSettings.DEFAULT_FOV


func _test_input_disabled() -> void:
	print("\n-- input_enabled = false: the soldier ignores mouse look")
	player.input_enabled = false
	_check(_player_look(MOTION) == Vector2.ZERO, "no turn while input is off")
	player.input_enabled = true
	_check(_player_look(MOTION) != Vector2.ZERO, "turns again once it is back on")


func _test_restore() -> void:
	print("\n-- Defaults restored, nothing saved")
	user_settings.reset_to_defaults()
	_check(is_equal_approx(user_settings.mouse_sensitivity, UserSettings.DEFAULT_MOUSE_SENSITIVITY) and not user_settings.invert_y
			and is_equal_approx(user_settings.fov, UserSettings.DEFAULT_FOV), "sensitivity, invert Y and FOV at their defaults")
	_check(is_equal_approx(player.camera.fov, UserSettings.DEFAULT_FOV), "camera back at %.0f°" % UserSettings.DEFAULT_FOV)
	_check(not FileAccess.file_exists(settings_path), "no settings file was written")
