## Bot crew test. Part 1: the controls a bot crew uses on the tank and the utility vehicle, and
## that a person's keys and mouse never reach a vehicle a bot is driving. drive() and
## forward_speed() on both; the tank's aim_at() slews the turret and gun at their rates until
## the sight line is on the point, and is ignored while a person drives; the utility vehicle
## refuses a second occupant.
## Part 2: BotCrew. A tank crew drives to stand-off range of the flag and holds; its gun takes on
## an enemy soldier with HE and a vehicle with AP, and holds HE with a teammate near the target;
## an APC crew takes a gunner while it waits at home, holds 70 to 90 m out and fires, and
## gets out when the gunner is lost, or sets off without one; a utility-vehicle crew drives to
## the flag and gets out; a wreck ends the crew; through the director, a deploying bot crews a
## vehicle that has stood idle at its base (the tank, then the APC), never one a person is near
## or while a person of that team is still to deploy, and its squad leaves it out meanwhile.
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
	for node: Node in get_nodes_in_group(VehicleSpawn.GROUP):
		(node as VehicleSpawn).abandon_time = 1.0e9  # This suite moves vehicles far and leaves them
	await _ticks(30)
	await _test_no_input_leak()
	await _test_tank_drive()
	await _test_tank_aim()
	await _test_humvee()
	_release_all()
	await _test_tank_crew()
	await _test_roof_gunner()
	await _test_apc_crew()
	await _test_car_crew()
	await _test_wreck_ends_crew()
	await _test_director()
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


# --- Part 2: BotCrew ---

const PLAYER_SCENE := "res://scenes/infantry/player.tscn"
const BRAVO := Vector3(50, 0, 50)
const DT := 1.0 / 60.0

var _bot_number: int = 0


func _new_bot(team: int, pos: Vector3) -> PlayerController:
	_bot_number += 1
	var bot := (load(PLAYER_SCENE) as PackedScene).instantiate() as PlayerController
	bot.is_bot = true
	bot.display_name = "Crew %d" % _bot_number
	bot.name = "Crew_%d" % _bot_number
	bot.team = team
	map.add_child(bot)
	await _ticks(2)
	bot.spawn_at(Transform3D(Basis(), pos + Vector3(0, 1.0, 0)), team, 0)
	if bot.participant:
		bot.participant.alive = true
	await _ticks(2)
	return bot


## A soldier stand-in on the Players layer with health, registered in the match.
func _make_soldier(team: int, pos: Vector3) -> CharacterBody3D:
	var body := _make_contester(team, pos + Vector3(0, 0.9, 0))
	body.collision_layer = 2
	var hc := HealthComponent.new()
	hc.name = "HealthComponent"
	hc.max_health = 100.0
	body.add_child(hc)
	var p := (_find("MatchManager") as MatchManager).register(body, "Soldier", team)
	p.alive = true
	return body


func _hc(node: Node) -> HealthComponent:
	return node.find_child("HealthComponent", true, false) as HealthComponent


## Ticks `crew` every physics frame for up to `seconds`, stopping early once `done` says so.
func _run_crew(crew: BotCrew, seconds: float, done: Callable = Callable()) -> void:
	var frames := int(seconds / DT)
	for i in range(frames):
		crew.tick(DT)
		await _ticks(1)
		if done.is_valid() and done.call():
			return


func _test_tank_crew() -> void:
	print("\n-- A bot tank crew: drive to stand-off range, hold, fight")
	var mm := _find("MatchManager") as MatchManager
	await _place(tank, Vector3(-60, 1.5, 270))
	tank.shells = {TankController.Shell.HE: 20, TankController.Shell.AP: 20}
	var bot := await _new_bot(Teams.USMC, Vector3(-70, 0, 270))
	var crew := BotCrew.new(tank, Teams.USMC, mm, 11)
	_check(crew.add(bot) and bot.is_in_vehicle and bot.current_vehicle == tank and tank.occupants[TankController.SEAT_DRIVER] == bot,
			"the bot takes the driver's seat")
	_check(bot.crew_of == crew, "and is marked as crew")
	await _run_crew(crew, 45.0, func() -> bool: return crew.phase == BotCrew.Phase.HOLDING)
	var dist := Vector2(tank.global_position.x - BRAVO.x, tank.global_position.z - BRAVO.z).length()
	_check(crew.phase == BotCrew.Phase.HOLDING and crew.objective_flag != null and crew.objective_flag.point_name == "Bravo",
			"it drove toward Bravo and holds (%s)" % BotCrew.Phase.keys()[crew.phase])
	_check(dist >= BotCrew.TANK_STANDOFF_MIN - 12.0 and dist <= BotCrew.TANK_STANDOFF_MAX + 5.0,
			"at stand-off range: %.0f m from the flag" % dist)
	_check(bot.global_position.distance_to(tank.global_position) < 2.0, "the bot's body rides with the tank")
	await _run_crew(crew, 1.5)
	_check(absf(tank.forward_speed()) < 0.5, "stopped (%.2f m/s)" % tank.forward_speed())

	# An enemy soldier 160 m off, in the open: HE
	var toward := Vector3(BRAVO.x - tank.global_position.x, 0, BRAVO.z - tank.global_position.z).normalized()
	var ground := tank.global_position * Vector3(1, 0, 1)
	var soldier := _make_soldier(Teams.OPFOR, ground + toward.rotated(Vector3.UP, 0.5) * 160.0)
	var he := tank.shells_left(TankController.Shell.HE)
	await _run_crew(crew, 14.0, func() -> bool: return crew.shots_fired >= 1)
	_check(crew.shots_fired >= 1 and tank.shells_left(TankController.Shell.HE) < he, "it fires HE at the soldier (%d shots)" % crew.shots_fired)
	await _run_crew(crew, 12.0, func() -> bool: return _hc(soldier).is_dead())
	_check(_hc(soldier).is_dead(), "and kills him (%d shots)" % crew.shots_fired)
	soldier.queue_free()
	await _run_crew(crew, 0.5)

	# HE is held while a teammate stands by the target
	var foe := _make_soldier(Teams.OPFOR, ground + toward.rotated(Vector3.UP, -0.4) * 140.0)
	_hc(foe).is_invincible = true
	var mate := _make_soldier(Teams.USMC, foe.global_position * Vector3(1, 0, 1) + Vector3(3, 0, 0))
	tank._fire_cooldown = 0.0
	var shots := crew.shots_fired
	await _run_crew(crew, 8.0)
	_check(crew.target == foe and crew.shots_fired == shots, "no HE with a teammate 3 m from the target (target seen, %d shots)" % (crew.shots_fired - shots))
	mate.queue_free()
	await _run_crew(crew, 8.0, func() -> bool: return crew.shots_fired > shots)
	_check(crew.shots_fired > shots, "once the teammate has gone it fires")
	foe.queue_free()
	await _run_crew(crew, 0.5)

	# An enemy vehicle: AP
	var apc := _find("OPFORAPC") as ApcController
	if apc:
		apc.global_transform = Transform3D(Basis.IDENTITY, ground + toward.rotated(Vector3.UP, 0.3) * 200.0 + Vector3(0, 1.5, 0))
		apc.linear_velocity = Vector3.ZERO
		var p := mm.register(apc, "Enemy APC", Teams.OPFOR)
		p.alive = true
		var ap := tank.shells_left(TankController.Shell.AP)
		await _run_crew(crew, 15.0, func() -> bool: return tank.shells_left(TankController.Shell.AP) < ap)
		_check(tank.shells_left(TankController.Shell.AP) < ap, "it takes on the enemy APC with AP (%d left)" % tank.shells_left(TankController.Shell.AP))
		p.alive = false
		apc.global_transform = Transform3D(Basis.IDENTITY, LANE + Vector3(300, 1.5, 300))
	crew.end_round()
	_check(crew.is_done() and not bot.is_in_vehicle and bot.crew_of == null, "end_round: the crew gets out")
	_check(tank.crew_count() == 0, "and the tank is empty")
	bot.queue_free()
	await _ticks(2)


func _test_roof_gunner() -> void:
	print("\n-- A bot on the tank's roof gun: soldiers, not armour")
	var mm := _find("MatchManager") as MatchManager
	await _place(tank, LANE + Vector3(0, 1.5, 0))
	tank.shells = {TankController.Shell.HE: 0, TankController.Shell.AP: 0}  # Main gun silent
	tank.set_roof_gun(0.0, 0.0)
	var driver_bot := await _new_bot(Teams.USMC, LANE + Vector3(-8, 0, 0))
	var crew := BotCrew.new(tank, Teams.USMC, mm, 29)
	crew.add(driver_bot)
	_check(crew.wants_roof_gunner(), "a crewed tank with an empty roof gun wants a gunner")
	var gunner := await _new_bot(Teams.USMC, LANE + Vector3(-8, 0, 4))
	_check(crew.add(gunner) and tank.occupants[TankController.SEAT_ROOF] == gunner and not crew.wants_roof_gunner(),
			"the second bot takes the roof gun")
	# An enemy tank close by and a soldier farther off, both to the right
	var opfor_tank := _find("OPFORTank") as TankController
	var opfor_home := opfor_tank.global_transform  # The director test needs it back at its spawn
	await _place(opfor_tank, LANE + Vector3(35, 1.5, -10))
	var enemy_tank := mm.register(opfor_tank, "Enemy tank", Teams.OPFOR)
	enemy_tank.alive = true
	var soldier := _make_soldier(Teams.OPFOR, LANE + Vector3(70, 0, 25))
	await _run_crew(crew, 2.0, func() -> bool: return crew.roof_target != null)
	_check(crew.roof_target == soldier, "it takes the soldier, not the enemy tank (%s)" % (crew.roof_target.name if crew.roof_target else "nothing"))
	await _run_crew(crew, 10.0, func() -> bool: return _hc(soldier).current_health < 100.0)
	_check(crew.roof_shots > 0 and _hc(soldier).current_health < 100.0,
			"it swings the gun round and hits him (%d rounds, %.0f hp left)" % [crew.roof_shots, _hc(soldier).current_health])
	var barrel := -tank.roof_muzzle.global_transform.basis.z
	var to_him := soldier.global_position + Vector3.UP - tank.roof_muzzle.global_position
	_check(rad_to_deg(barrel.angle_to(to_him)) < 4.0, "the roof gun points at him (%.1f° off)" % rad_to_deg(barrel.angle_to(to_him)))
	_hc(gunner).take_damage(1000.0, null)
	await _run_crew(crew, 0.5)
	_check(not crew.is_done() and driver_bot.is_in_vehicle and crew.wants_roof_gunner(),
			"the roof gunner killed: the tank fights on, the seat free again")
	crew.end_round()
	enemy_tank.alive = false
	for b: Node in [soldier, driver_bot, gunner]:
		if is_instance_valid(b):
			b.queue_free()
	await _ticks(2)
	tank.shells = {TankController.Shell.HE: 20, TankController.Shell.AP: 20}
	tank.set_roof_gun(0.0, 0.0)
	await _place(opfor_tank, opfor_home.origin, opfor_home.basis.get_euler().y)


func _test_apc_crew() -> void:
	print("\n-- A bot APC crew: a gunner while it waits, hold at 70 to 90 m, fire")
	var mm := _find("MatchManager") as MatchManager
	var apc := _find("APC") as ApcController
	if apc == null:
		_fail("test_desert.tscn has no APC")
		return
	await _place(apc, Vector3(-60, 1.5, 240))
	var driver_bot := await _new_bot(Teams.USMC, Vector3(-68, 0, 240))
	var crew := BotCrew.new(apc, Teams.USMC, mm, 17)
	_check(crew.add(driver_bot) and apc.occupants[ApcController.SEAT_DRIVER] == driver_bot, "the first bot takes the driver's seat")
	await _run_crew(crew, 1.0)
	_check(crew.phase == BotCrew.Phase.WAITING and crew.wants_gunner(), "and waits at home for a gunner")
	var gunner_bot := await _new_bot(Teams.USMC, Vector3(-68, 0, 236))
	_check(crew.add(gunner_bot) and apc.occupants[ApcController.SEAT_GUNNER] == gunner_bot, "a second bot takes the gun")
	await _run_crew(crew, 45.0, func() -> bool: return crew.phase == BotCrew.Phase.HOLDING)
	var dist := Vector2(apc.global_position.x - BRAVO.x, apc.global_position.z - BRAVO.z).length()
	_check(crew.phase == BotCrew.Phase.HOLDING and dist >= BotCrew.APC_STANDOFF_MIN - 12.0 and dist <= BotCrew.APC_STANDOFF_MAX + 5.0,
			"it drives to %.0f m from the flag and holds (%s)" % [dist, BotCrew.Phase.keys()[crew.phase]])
	var toward := Vector3(BRAVO.x - apc.global_position.x, 0, BRAVO.z - apc.global_position.z).normalized()
	var soldier := _make_soldier(Teams.OPFOR, apc.global_position * Vector3(1, 0, 1) + toward.rotated(Vector3.UP, 0.6) * 60.0)
	await _run_crew(crew, 12.0, func() -> bool: return _hc(soldier).current_health < 100.0)
	_check(crew.shots_fired > 0 and _hc(soldier).current_health < 100.0,
			"the gunner fires at an enemy soldier (%d rounds, %.0f hp left)" % [crew.shots_fired, _hc(soldier).current_health])
	soldier.queue_free()
	_hc(gunner_bot).take_damage(1000.0, null)
	await _run_crew(crew, 0.5)
	_check(crew.is_done() and crew.end_reason == "gunner_lost" and not driver_bot.is_in_vehicle,
			"the gunner killed: the driver gets out to fight on foot (%s)" % crew.end_reason)
	# One bot only: it waits GUNNER_WAIT for a gunner, then sets off anyway
	await _place(apc, Vector3(-60, 1.5, 240))
	var lone := await _new_bot(Teams.USMC, Vector3(-68, 0, 244))
	var solo := BotCrew.new(apc, Teams.USMC, mm, 19)
	solo.add(lone)
	await _run_crew(solo, BotCrew.GUNNER_WAIT + 0.5)
	_check(solo.phase == BotCrew.Phase.DRIVING, "with no gunner it sets off after %d s" % int(BotCrew.GUNNER_WAIT))
	solo.end_round()
	for b: Node in [driver_bot, gunner_bot, lone]:
		b.queue_free()
	apc.global_transform = Transform3D(Basis.IDENTITY, LANE + Vector3(-300, 1.5, 300))
	await _ticks(2)


func _test_car_crew() -> void:
	print("\n-- A bot utility-vehicle crew: drive to the flag, get out")
	var mm := _find("MatchManager") as MatchManager
	await _place(humvee, Vector3(-40, 1.0, 230))
	var bot := await _new_bot(Teams.USMC, Vector3(-48, 0, 230))
	var crew := BotCrew.new(humvee, Teams.USMC, mm, 5)
	_check(crew.add(bot) and humvee.occupant == bot, "the bot takes the wheel")
	await _run_crew(crew, 50.0, func() -> bool: return crew.is_done())
	var dist := Vector2(bot.global_position.x - BRAVO.x, bot.global_position.z - BRAVO.z).length()
	_check(crew.is_done() and crew.end_reason == "arrived", "it arrives (%s)" % crew.end_reason)
	_check(not bot.is_in_vehicle and bot.crew_of == null and not humvee.is_occupied, "the bot is out and the car empty")
	_check(dist < BotCrew.CAR_STOP + 12.0, "near the flag: %.0f m" % dist)
	bot.queue_free()
	await _ticks(2)


func _test_wreck_ends_crew() -> void:
	print("\n-- A wreck ends the crew")
	var mm := _find("MatchManager") as MatchManager
	await _place(tank, LANE + Vector3(0, 1.5, -200))
	var bot := await _new_bot(Teams.USMC, LANE + Vector3(-8, 0, -200))
	var crew := BotCrew.new(tank, Teams.USMC, mm, 3)
	crew.add(bot)
	await _run_crew(crew, 0.5)
	var killer := _make_actor(Teams.OPFOR)
	Damage.deal(tank, 1.0, killer, Damage.Kind.AT, -tank.global_transform.basis.z)
	await _run_crew(crew, 0.5)
	_check(crew.is_done() and crew.end_reason == "wrecked", "the crew ends (%s)" % crew.end_reason)
	_check(not bot.is_alive(), "the bot died with the tank")
	killer.queue_free()


func _kill_bots(director: BotDirector, team: int = Teams.NONE) -> void:
	for bot in director.bots:
		if is_instance_valid(bot) and bot.is_alive() and (team == Teams.NONE or bot.team == team):
			_hc(bot).take_damage(_hc(bot).current_health + 1.0, null)


func _crew_of_team(director: BotDirector, team: int) -> BotCrew:
	for c in director.crews:
		if c.team == team:
			return c
	return null


func _test_director() -> void:
	print("\n-- Through the director: an idle vehicle at the base gets a crew, never one a person is near")
	BotDirector.enabled = true
	BotDirector.crew_default = true
	var s := MatchSettings.new()
	s.bots_per_team = 6
	s.respawn_time = 1.0
	var loaded := _load_map(TEST_DESERT, s)
	BotDirector.crew_default = false
	if not loaded:
		BotDirector.enabled = false
		return
	await _ticks(5)
	var director := _find("BotDirector") as BotDirector
	var mm := _find("MatchManager") as MatchManager
	player = _find("Player") as PlayerController
	if director == null or mm == null:
		_fail("no BotDirector")
		BotDirector.enabled = false
		return
	_check(director.crews_enabled, "crews are on")
	director.crew_idle_time = 2.0
	director.transport_enabled = false
	var usmc_tank := _find("Tank") as TankController
	var opfor_tank := _find("OPFORTank") as TankController
	var usmc_apc := _find("APC") as ApcController
	# The person is dead, waiting to deploy again (USMC): their team's vehicles wait for them
	_teleport(player, Vector3(300, 1, 300))
	await _ticks(2)
	_hc(player).take_damage(1000.0, null)
	await _ticks(2)
	_check(not player.participant.alive and player.participant.team == Teams.USMC, "the person is waiting to deploy")
	await _seconds(3.0)
	_kill_bots(director)
	await _seconds(1.6)
	var opfor_crew := _crew_of_team(director, Teams.OPFOR)
	_check(opfor_crew != null and opfor_crew.vehicle == opfor_tank, "an OPFOR bot deploys into the idle OPFOR tank (tanks first)")
	_check(_crew_of_team(director, Teams.USMC) == null and usmc_tank.crew_count() == 0,
			"no USMC vehicle is taken while a USMC person is still to deploy")
	var opfor_men := 0
	for c in director.crews:
		if c.team == Teams.OPFOR:
			opfor_men += c.crew.size()
	_check(opfor_men == 2, "two OPFOR crewmen at 6 bots, a third of the team (%d)" % opfor_men)
	# Deployed, the person stands by the USMC tank
	var why := mm.request_spawn(player.participant, Teams.USMC, 0, _find("SpawnUSMC") as SpawnPoint)
	_check(why.is_empty() and player.participant.alive, "the person deploys (%s)" % why)
	_hc(player).is_invincible = true  # The bots are live: keep the person standing
	await _ticks(2)
	_teleport(player, usmc_tank.global_position + Vector3(8, 1, 0))
	await _seconds(3.0)
	_kill_bots(director, Teams.USMC)
	await _seconds(1.6)
	_check(_crew_of_team(director, Teams.USMC) == null and usmc_tank.crew_count() == 0, "no bot takes the USMC tank while the person stands by it")
	if opfor_crew != null and not opfor_crew.crew.is_empty():
		var crewman := opfor_crew.crew[0]
		var squad := director.squad_of(crewman)
		_check(crewman.crew_of == opfor_crew and squad != null and not squad.living().has(crewman), "its squad leaves the crewman out")
		var start := opfor_tank.global_position
		await _seconds(6.0)
		_check(Vector2(opfor_tank.global_position.x - start.x, opfor_tank.global_position.z - start.z).length() > 10.0,
				"and the tank sets off for the flag")
	# The person walks away: the USMC tank is idle again, and the next bot to deploy takes it
	_teleport(player, Vector3(300, 1, 300))
	await _seconds(2.5)
	_kill_bots(director, Teams.USMC)
	await _seconds(1.6)
	var usmc_vehicles: Array = []
	for c in director.crews:
		if c.team == Teams.USMC:
			usmc_vehicles.append(c.vehicle)
	_check(usmc_vehicles.has(usmc_tank), "with the person gone, a USMC bot takes the tank")
	_check(usmc_apc != null and usmc_vehicles.has(usmc_apc), "and the next one the base APC")
	director.crews_enabled = false
	await _ticks(3)
	_check(director.crews.is_empty() and usmc_tank.crew_count() == 0 and opfor_tank.crew_count() == 0, "crews switched off: everyone gets out")
	BotDirector.enabled = false
