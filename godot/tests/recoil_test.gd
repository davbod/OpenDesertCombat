## Recoil test: standing still a shot doesn't move the soldier; on the move each shot knocks
## them back along the aim at 0.8 × walking speed, gone in about a tenth of a second; every
## shot kicks a person's view up and it recovers (rifle small, launcher big, capped); bots get
## no view kick; vehicle guns kick their shooter's view and knock nobody about.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/recoil_test.gd

extends "res://tests/test_base.gd"

const RANGE_POS := Vector3(-300, 0, 200)  ## Empty desert, as in weapons_test.gd

var player: PlayerController


func _run() -> void:
	if not _load_map(TEST_DESERT):
		_finish()
		return
	player = _find("Player") as PlayerController
	if not player:
		_fail("test_desert.tscn has no Player")
		_finish()
		return
	await _ticks(10)
	await _test_standing_still()
	await _test_on_the_move()
	await _test_strafing()
	await _test_view_kick()
	await _test_launcher()
	await _test_vehicle_guns()
	_release_all()
	_finish()


func _release_all() -> void:
	for action: StringName in [&"fire", &"move_forward", &"move_right", &"move_left", &"move_backward"]:
		Input.action_release(action)


func _spawn(kit_id: int = 0, pos: Vector3 = RANGE_POS) -> void:
	_release_all()
	player.input_enabled = true
	player.spawn_at(Transform3D(Basis(), pos + Vector3(0, 1.0, 0)), Teams.USMC, kit_id)
	player.camera_pivot.rotation.x = 0.0
	await _ticks(40)


func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


func _aim() -> Vector3:
	return _flat(-player.camera.global_transform.basis.z).normalized()


func _test_standing_still() -> void:
	print("\n-- Standing still: shots don't move the soldier")
	await _spawn()
	var start := player.global_position
	for i in range(5):
		player._on_weapon_fired(0)
		if i == 0:
			_check(player.get_knock() == Vector3.ZERO, "no knock-back standing still")
		await _ticks(6)
	await _ticks(20)
	var moved := _flat(player.global_position - start).length()
	_check(moved < 0.02, "five shots later the soldier is where they were (%.3f m)" % moved)


func _test_on_the_move() -> void:
	print("\n-- On the move: each shot knocks the soldier back at 0.8 × walking speed")
	await _spawn()
	Input.action_press("move_forward")
	await _ticks(20)
	var p0 := player.global_position
	await _ticks(30)
	var walked := _flat(player.global_position - p0).length()
	var p1 := player.global_position
	var aim := _aim()
	player._on_weapon_fired(0)
	var knock := player.get_knock()
	var expected := player.walk_speed * player.speed_multiplier * 0.8
	_check(absf(knock.length() - expected) < 0.01, "the knock is %.1f m/s (0.8 × %.1f m/s walking)" % [knock.length(), player.walk_speed * player.speed_multiplier])
	_check(knock.normalized().dot(aim) < -0.99, "straight back along the aim")
	await _ticks(30)
	var walked_firing := _flat(player.global_position - p1).length()
	var lost := walked - walked_firing
	_check(lost > 0.25 and lost < 0.55, "one shot costs %.2f m of a half-second walk (%.2f m vs %.2f m)" % [lost, walked_firing, walked])
	_check(player.get_knock() == Vector3.ZERO, "and the knock is gone half a second later")
	Input.action_release("move_forward")


func _test_strafing() -> void:
	print("\n-- Strafing: the knock is along the aim, not against the step")
	await _spawn()
	Input.action_press("move_right")
	await _ticks(10)
	var aim := _aim()
	player._on_weapon_fired(0)
	var knock := player.get_knock()
	_check(knock.length() > 1.0 and knock.normalized().dot(aim) < -0.99, "a shot while strafing knocks the soldier back from the aim")
	Input.action_release("move_right")
	await _ticks(20)


func _test_view_kick() -> void:
	print("\n-- View kick: up on a shot, recovers on its own, capped")
	await _spawn()
	var aim_pitch := player.camera_pivot.rotation.x
	player._on_weapon_fired(0)
	_check(is_equal_approx(player.get_view_kick(), deg_to_rad(Recoil.RIFLE)), "a rifle shot kicks the view %.1f°" % Recoil.RIFLE)
	player._process(0.016)  # One 60 fps frame
	_check(player.camera.rotation.x > deg_to_rad(Recoil.RIFLE) * 0.7, "the camera tips up (%.2f° a frame later)" % rad_to_deg(player.camera.rotation.x))
	_check(is_equal_approx(player.camera_pivot.rotation.x, aim_pitch), "the soldier's own pitch is untouched")
	await _seconds(0.5)
	_check(player.get_view_kick() == 0.0 and player.camera.rotation.x == 0.0, "half a second later it's back level")
	# A long burst climbs, but only so far
	for i in range(60):
		player.kick_view(Recoil.RIFLE)
	_check(is_equal_approx(player.get_view_kick(), deg_to_rad(PlayerController.VIEW_KICK_MAX_DEG)),
			"kicks add up to at most %d°" % int(PlayerController.VIEW_KICK_MAX_DEG))
	await _seconds(0.8)
	# Bots aim their own way
	player.is_bot = true
	player.kick_view(Recoil.RIFLE)
	var bot_kick := player.get_view_kick()
	player.is_bot = false
	_check(bot_kick == 0.0, "a bot's view isn't kicked")


func _test_launcher() -> void:
	print("\n-- The launcher kicks harder")
	await _spawn(Kits.ENGINEER)
	player.camera_pivot.rotation.x = 0.6  # Aim up, so the rocket flies off into the sky
	player._on_weapon_fired(1)
	_check(is_equal_approx(player.get_view_kick(), deg_to_rad(Recoil.LAUNCHER)), "a rocket kicks the view %.1f°" % Recoil.LAUNCHER)
	await _seconds(0.6)
	player.camera_pivot.rotation.x = 0.0


func _test_vehicle_guns() -> void:
	print("\n-- Vehicle guns kick their shooter's view, and knock nobody")
	await _spawn()
	var tank := _find("Tank") as TankController
	if not tank:
		_fail("test_desert.tscn has no Tank")
		return
	tank.global_transform = Transform3D(Basis.IDENTITY, RANGE_POS + Vector3(20, 1.5, 0))
	_teleport(tank, tank.global_position)
	await _ticks(30)
	Input.action_press("move_forward")  # Held keys drive the tank, never knock the soldier
	player._enter_vehicle(tank)
	await _ticks(2)
	tank._fire_cooldown = 0.0
	tank.barrel_pivot.rotation.x = deg_to_rad(10.0)
	tank._barrel_pitch = deg_to_rad(10.0)
	_check(tank.fire_cannon(), "the driver fires the main gun")
	_check(is_equal_approx(player.get_view_kick(), deg_to_rad(Recoil.TANK_GUN)), "and their view kicks %.1f°" % Recoil.TANK_GUN)
	_check(player.get_knock() == Vector3.ZERO, "no knock-back in a seat")
	Input.action_release("move_forward")
	await _seconds(0.6)
	player.change_seat(TankController.SEAT_ROOF)
	await _ticks(2)
	tank._roof_cooldown = 0.0
	tank.set_roof_gun(0.0, deg_to_rad(30.0))
	_check(tank.fire_roof_gun(), "the roof gunner fires")
	_check(is_equal_approx(player.get_view_kick(), deg_to_rad(Recoil.HEAVY_MG)), "and their view kicks %.1f°" % Recoil.HEAVY_MG)
	player._exit_vehicle()
	await _seconds(0.6)
	var apc := _find("APC") as ApcController
	if apc:
		player._enter_vehicle(apc, ApcController.SEAT_GUNNER)
		await _ticks(2)
		apc._gun_cooldown = 0.0
		_check(apc.fire_gun() and is_equal_approx(player.get_view_kick(), deg_to_rad(apc.gun_kick_deg)),
				"the APC gunner's view kicks %.2f° a round" % apc.gun_kick_deg)
		player._exit_vehicle()
