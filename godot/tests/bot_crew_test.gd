## Bot crew test, part 1: the controls a bot crew uses on the tank and the utility vehicle, and
## that a person's keys and mouse never reach a vehicle a bot is driving. drive() and
## forward_speed() on both; the tank's aim_at() slews the turret and gun at their rates until
## the sight line is on the point, and is ignored while a person drives; the utility vehicle
## refuses a second occupant.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/bot_crew_test.gd

extends "res://tests/test_base.gd"

const LANE := Vector3(-1200, 0, 600)  ## Open desert, as in apc_test.gd

var tank: TankController
var humvee: HumveeController
var player: PlayerController


func _run() -> void:
	if not _load_map(TEST_DESERT):
		_finish()
		return
	tank = _find("Tank") as TankController
	humvee = _find("Humvee") as HumveeController
	player = _find("Player") as PlayerController
	if not (tank and humvee and player):
		_fail("test_desert.tscn is missing the Tank, Humvee or Player")
		_finish()
		return
	await _ticks(30)
	await _test_no_input_leak()
	await _test_tank_drive()
	await _test_tank_aim()
	await _test_humvee()
	_release_all()
	_finish()


## A bot stand-in: a node with a team and is_bot set, which every vehicle treats as a bot.
func _make_bot_actor(team: int) -> Node3D:
	var script := GDScript.new()
	script.source_code = "extends Node3D\nvar team: int = 0\nvar is_bot: bool = true\n"
	script.reload()
	var node := Node3D.new()
	node.set_script(script)
	node.set("team", team)
	map.add_child(node)
	return node


func _release_all() -> void:
	for action: StringName in [&"fire", &"aim", &"move_forward", &"move_left", &"jump", &"fire_mode"]:
		Input.action_release(action)


func _place(vehicle: RigidBody3D, pos: Vector3, yaw: float = 0.0) -> void:
	vehicle.global_transform = Transform3D(Basis(Vector3.UP, yaw), pos)
	_teleport(vehicle, pos)
	vehicle.linear_velocity = Vector3.ZERO
	vehicle.angular_velocity = Vector3.ZERO
	await _ticks(45)


func _flat_gap(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _action_event(action: StringName, pressed: bool) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = pressed
	root.push_input(ev, true)


func _test_no_input_leak() -> void:
	print("\n-- A person on foot never drives or fires a bot's vehicle")
	await _place(tank, LANE + Vector3(0, 1.5, 0))
	await _place(humvee, LANE + Vector3(25, 1.0, 0))
	player.input_enabled = true
	player.spawn_at(Transform3D(Basis(), LANE + Vector3(12, 1.0, 15)), Teams.USMC, 0)
	await _ticks(10)
	var bot_driver := _make_bot_actor(Teams.USMC)
	var bot_car := _make_bot_actor(Teams.USMC)
	_check(tank.occupy(bot_driver, TankController.SEAT_DRIVER), "a bot takes the tank's driver's seat")
	_check(humvee.enter_vehicle(bot_car) == 0, "a bot takes the utility vehicle")
	tank.drive(0.0, 0.0, 1.0)
	humvee.drive(0.0, 0.0, 1.0)
	var tank_at := tank.global_position
	var car_at := humvee.global_position
	var yaw := tank.turret_pivot.rotation.y
	var pitch := tank.barrel_pivot.rotation.x
	Input.action_press("move_forward")
	Input.action_press("move_left")
	Input.action_press("aim")
	for i in range(30):
		var mm := InputEventMouseMotion.new()
		mm.relative = Vector2(15.0, -6.0)
		root.push_input(mm, true)
		if i % 10 == 0:
			_action_event(&"fire", true)
			_action_event(&"fire_mode", true)
			await _ticks(1)
			_action_event(&"fire", false)
			_action_event(&"fire_mode", false)
		await _ticks(2)
	Input.action_press("fire")
	await _seconds(0.5)
	_release_all()
	_check(tank.shells_left(TankController.Shell.HE) == 20 and tank.shells_left(TankController.Shell.AP) == 20
			and tank.shell == TankController.Shell.HE, "no shell fired or switched")
	_check(is_equal_approx(tank.turret_pivot.rotation.y, yaw) and is_equal_approx(tank.barrel_pivot.rotation.x, pitch),
			"the turret and gun didn't follow the mouse")
	_check(_flat_gap(tank.global_position, tank_at) < 0.2, "the tank didn't follow the keys (%.2f m)" % _flat_gap(tank.global_position, tank_at))
	_check(_flat_gap(humvee.global_position, car_at) < 0.3, "nor the utility vehicle (%.2f m)" % _flat_gap(humvee.global_position, car_at))
	_check(not player._enter_vehicle(humvee) and humvee.occupant == bot_car, "a person can't take a bot's utility vehicle")
	tank.leave(bot_driver)
	humvee.exit_vehicle(bot_car)
	bot_driver.queue_free()
	bot_car.queue_free()


func _test_tank_drive() -> void:
	print("\n-- Tank: drive() and forward_speed()")
	await _place(tank, LANE + Vector3(0, 1.5, 0))
	var bot := _make_bot_actor(Teams.USMC)
	tank.occupy(bot, TankController.SEAT_DRIVER)
	var start := tank.global_position
	tank.drive(1.0, 0.0)
	await _seconds(3.0)
	var nose := -tank.global_transform.basis.z
	var ahead := (tank.global_position - start).dot(nose)
	_check(ahead > 6.0, "full throttle for 3 s drives it %.1f m forward" % ahead)
	_check(tank.forward_speed() > 2.0, "forward_speed() is positive going forward (%.1f m/s)" % tank.forward_speed())
	tank.drive(0.0, 0.0, 1.0)
	await _seconds(3.0)
	_check(absf(tank.forward_speed()) < 0.3, "the brake stops it (%.2f m/s)" % tank.forward_speed())
	var heading := atan2(-tank.global_transform.basis.z.x, -tank.global_transform.basis.z.z)
	tank.drive(0.0, 1.0)
	await _seconds(1.5)
	var turned := wrapf(atan2(-tank.global_transform.basis.z.x, -tank.global_transform.basis.z.z) - heading, -PI, PI)
	_check(rad_to_deg(turned) > 20.0, "steer +1 pivots it left (%.0f°)" % rad_to_deg(turned))
	tank.drive(0.0, 0.0, 1.0)
	tank.leave(bot)
	bot.queue_free()


func _test_tank_aim() -> void:
	print("\n-- Tank: aim_at() slews the turret and gun until the sight is on the point")
	await _place(tank, LANE + Vector3(0, 1.5, 0))
	var bot := _make_bot_actor(Teams.USMC)
	tank.occupy(bot, TankController.SEAT_DRIVER)
	tank.drive(0.0, 0.0, 1.0)
	tank.turret_pivot.rotation.y = 0.0
	tank._turret_yaw = 0.0
	# A point on the ground 90 m away, 120° to the left of the nose
	var dir := (-tank.global_transform.basis.z).rotated(Vector3.UP, deg_to_rad(120.0))
	var point := tank.global_position + dir * 90.0
	point.y = 0.0
	tank.aim_at(point)
	await _seconds(0.5)
	var after_half := rad_to_deg(absf(tank.turret_pivot.rotation.y))
	_check(after_half > 15.0 and after_half <= tank.turret_slew_rate * 0.5 + 2.0,
			"the turret turns at its slew rate (%.0f° in 0.5 s, %.0f°/s)" % [after_half, tank.turret_slew_rate])
	_check(not tank.is_aimed(), "not on target yet")
	await _seconds(3.5)
	_check(tank.is_aimed(), "on target after 4 s")
	var miss := tank.get_aim_point().distance_to(point)
	_check(miss < 1.5, "the sight line meets the ground %.2f m from the point" % miss)
	# A person in the seat: aim_at does nothing
	tank.leave(bot)
	bot.queue_free()
	player.spawn_at(Transform3D(Basis(), LANE + Vector3(12, 1.0, 15)), Teams.USMC, 0)
	await _ticks(5)
	player._enter_vehicle(tank)
	await _ticks(2)
	var yaw := tank.turret_pivot.rotation.y
	tank.aim_at(tank.global_position + (-tank.global_transform.basis.z) * 50.0)
	await _seconds(1.0)
	_check(is_equal_approx(tank.turret_pivot.rotation.y, yaw), "with a person driving, aim_at() is ignored")
	tank.clear_aim()
	player._exit_vehicle()


func _test_humvee() -> void:
	print("\n-- Utility vehicle: drive(), forward_speed(), one seat")
	await _place(humvee, LANE + Vector3(0, 1.0, 40))
	var bot := _make_bot_actor(Teams.OPFOR)
	_check(humvee.can_enter(bot) and humvee.enter_vehicle(bot) == 0 and humvee.team == Teams.OPFOR, "a bot takes the wheel; the car takes its team")
	var other := _make_bot_actor(Teams.OPFOR)
	_check(not humvee.can_enter(other) and humvee.enter_vehicle(other) < 0, "a second soldier is refused")
	humvee.exit_vehicle(other)
	_check(humvee.occupant == bot and humvee.is_occupied, "someone else's exit doesn't empty it")
	var start := humvee.global_position
	humvee.drive(1.0, 0.0)
	await _seconds(3.0)
	var nose := -humvee.global_transform.basis.z
	var ahead := (humvee.global_position - start).dot(nose)
	_check(ahead > 8.0 and humvee.forward_speed() > 3.0, "full throttle drives it %.1f m forward (%.1f m/s)" % [ahead, humvee.forward_speed()])
	humvee.drive(0.0, 0.0, 1.0)
	await _seconds(3.0)
	_check(absf(humvee.forward_speed()) < 0.5, "the brake stops it (%.2f m/s)" % humvee.forward_speed())
	humvee.exit_vehicle(bot)
	_check(not humvee.is_occupied and humvee.team == Teams.NONE, "empty again")
	bot.queue_free()
	other.queue_free()
