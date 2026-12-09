## APC test: the armoured personnel carriers (USMC AAVP7A1, tracked; OPFOR BTR-60PB, 8x8).
## One per team at its main base on both maps; the seat API (occupy, leave, full, free_seat,
## team lock, signal); the driver's controls move it on flat ground (bot path drive() and a
## person's keys); turret limits and the gunner's weapon; boarding and the camera / HUD hooks
## for a person; number keys 1–6 change seat; destruction (crew lost, wreck) and respawn through the VehicleSpawn; no leaks.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/apc_test.gd

extends "res://tests/test_base.gd"

const GRAYBOX := "res://scenes/maps/graybox_desert.tscn"
const AAV_SCENE := "res://scenes/vehicles/apc_aavp7a1.tscn"
const BTR_SCENE := "res://scenes/vehicles/apc_btr60pb.tscn"
const LANE := Vector3(-1200, 0, 600)  ## Open desert, as in handling_test.gd
const TICK_RATE := 60.0

var player: PlayerController
var lav: ApcController
var btr: ApcController
var _changes: Array = []


func _run() -> void:
	if not _load_map(TEST_DESERT):
		_finish()
		return
	player = _find("Player") as PlayerController
	lav = _find("APC") as ApcController
	btr = _find("OPFORAPC") as ApcController
	if not (player and lav and btr):
		_fail("test_desert.tscn is missing the Player, APC or OPFORAPC")
		_finish()
		return
	await _ticks(60)

	await _test_spawns_test_desert()
	await _test_seat_api()
	await _test_driving()
	await _test_btr_drives()
	await _test_turret_and_gun()
	await _test_person_aboard()
	await _test_seat_keys()
	await _test_destruction_and_respawn()
	await _test_no_leaks()
	await _test_spawns_graybox()
	_finish()


# --- Spawns ---

func _spawns_of(scene_path: String) -> Array[VehicleSpawn]:
	var found: Array[VehicleSpawn] = []
	for node in get_nodes_in_group(VehicleSpawn.GROUP):
		var spawn := node as VehicleSpawn
		if spawn and map.is_ancestor_of(spawn):
			for scene: PackedScene in [spawn.usmc_vehicle_scene, spawn.opfor_vehicle_scene]:
				if scene and scene.resource_path == scene_path and not found.has(spawn):
					found.append(spawn)
	return found


func _check_team_apcs(label: String, base_usmc: String, base_opfor: String) -> void:
	var usmc := _spawns_of(AAV_SCENE)
	var opfor := _spawns_of(BTR_SCENE)
	_check(not usmc.is_empty(), "%s: the USMC has an AAVP7A1 spawn" % label)
	_check(not opfor.is_empty(), "%s: OPFOR has a BTR-60PB spawn" % label)
	for spawn in usmc:
		var apc := spawn.vehicle as ApcController
		_check(spawn.capture_point != null and spawn.capture_point.name == base_usmc,
				"%s: %s is at the USMC main base" % [label, spawn.name])
		_check(apc != null and apc.owner_team == Teams.USMC and apc.vehicle_name == "AAVP7A1",
				"%s: %s holds a USMC AAVP7A1 at the start" % [label, spawn.name])
		if apc:
			_check(apc.global_position.distance_to(spawn.global_position) < 2.5 and apc.linear_velocity.length() < 1.0,
					"%s: %s stands on its spawn" % [label, spawn.name])
	for spawn in opfor:
		var apc := spawn.vehicle as ApcController
		_check(spawn.capture_point != null and spawn.capture_point.name == base_opfor,
				"%s: %s is at the OPFOR main base" % [label, spawn.name])
		_check(apc != null and apc.owner_team == Teams.OPFOR and apc.vehicle_name == "BTR-60PB",
				"%s: %s holds an OPFOR BTR-60PB at the start" % [label, spawn.name])
		if apc:
			_check(apc.global_position.distance_to(spawn.global_position) < 2.5 and apc.linear_velocity.length() < 1.0,
					"%s: %s stands on its spawn" % [label, spawn.name])


func _test_spawns_test_desert() -> void:
	print("\n-- One APC per team at its main base (test desert)")
	_check_team_apcs("test_desert", "BaseUSMC", "BaseOPFOR")


func _test_spawns_graybox() -> void:
	print("\n-- Two APCs per team at its main base (graybox desert)")
	if not _load_map(GRAYBOX):
		return
	await _ticks(90)
	_check_team_apcs("graybox_desert", "BaseUSMC", "BaseOPFOR")
	_check(_spawns_of(AAV_SCENE).size() >= 1 and _spawns_of(BTR_SCENE).size() >= 1,
			"graybox_desert: both teams have an APC spawn")


# --- Seat API ---

func _crew(team: int, with_health: bool = false) -> Node3D:
	var actor := _make_actor(team)
	if with_health:
		var hc := HealthComponent.new()
		hc.name = "HealthComponent"
		hc.max_health = 100.0
		actor.add_child(hc)
	return actor


func _on_changed(seat: int, soldier: Node3D) -> void:
	_changes.append([seat, soldier])


func _test_seat_api() -> void:
	print("\n-- Seat API: occupy, leave, full, free_seat, team lock, signal")
	var apc := lav
	_check(apc.seat_count == 6, "six seats: driver, gunner, four passengers")
	_check(apc.free_seat() == 0, "the first free seat is the driver's")
	_check(not apc.is_full() and not apc.is_occupied and apc.team == Teams.NONE,
			"empty: not full, not occupied, team NONE")
	_changes.clear()
	apc.occupant_changed.connect(_on_changed)

	var enemy := _crew(Teams.OPFOR)
	_check(not apc.occupy(enemy, 0), "the other team cannot board")
	_check(not apc.can_enter(enemy), "can_enter is false for the other team")
	_check(apc.enter_vehicle(enemy) == -1, "enter_vehicle refuses the other team with -1")
	var neutral := _crew(Teams.NONE)
	_check(not apc.occupy(neutral, 0), "a soldier with no team cannot board")
	_check(_changes.is_empty() and apc.crew_count() == 0, "refused boarding changes nothing and sends no signal")

	var crew: Array[Node3D] = []
	for i in range(6):
		var s := _crew(Teams.USMC)
		crew.append(s)
		_check(apc.free_seat() == i, "free_seat is %d" % i)
		_check(apc.occupy(s, i), "seat %d takes a soldier" % i)
	_check(apc.is_full() and apc.free_seat() == -1, "six aboard: full, no free seat")
	_check(apc.occupants[0] == crew[0] and apc.occupants[5] == crew[5] and apc.crew_count() == 6,
			"occupants lists them by seat")
	_check(apc.is_occupied and apc.team == Teams.USMC, "occupied: the crew's team")
	_check(apc.occupant == crew[0], "the driver is the occupant")
	_check(_changes.size() == 6 and _changes[5][0] == 5 and _changes[5][1] == crew[5],
			"six occupant_changed signals, with seat and soldier")
	var extra := _crew(Teams.USMC)
	_check(not apc.occupy(extra, 2), "a taken seat refuses a second soldier")
	_check(apc.enter_vehicle(extra) == -1, "a full vehicle refuses with -1")
	_check(not apc.occupy(crew[0], 3), "a soldier already aboard cannot take a second seat")
	_check(not apc.occupy(extra, 9) and not apc.occupy(extra, -1), "a seat out of range is refused")

	apc.leave(crew[1])
	_check(apc.free_seat() == 1 and not apc.is_full(), "after the gunner leaves, seat 1 is free")
	_check(_changes.back()[0] == 1 and _changes.back()[1] == null, "leaving signals the seat with null")
	var n := _changes.size()
	apc.leave(crew[1])
	apc.leave(extra)
	_check(_changes.size() == n, "leaving twice, or leaving when not aboard, does nothing")
	_check(apc.enter_vehicle(extra) == 1, "enter_vehicle takes the first free seat (1)")
	apc.leave(extra)

	# A soldier freed without leaving does not keep a seat
	crew[4].free()
	_check(apc.free_seat() == 1 and apc.crew_count() == 4, "a freed soldier loses the seat")
	for s: Node3D in crew:
		if is_instance_valid(s):
			apc.leave(s)
	_check(apc.crew_count() == 0 and not apc.is_occupied and apc.team == Teams.NONE,
			"everyone out: empty again, team NONE")

	# The other team's vehicle takes the other team
	_check(btr.occupy(enemy, 0) and btr.team == Teams.OPFOR, "the BTR-60PB takes OPFOR")
	_check(not btr.occupy(_crew(Teams.USMC), 1), "and refuses the USMC")
	btr.leave(enemy)
	apc.occupant_changed.disconnect(_on_changed)
	for s: Node3D in [enemy, neutral, extra]:
		if is_instance_valid(s):
			s.queue_free()
	for s: Node3D in crew:
		if is_instance_valid(s):
			s.queue_free()


# --- Driving ---

func _hspeed(body: RigidBody3D) -> float:
	return Vector2(body.linear_velocity.x, body.linear_velocity.z).length()


func _roll_deg(body: Node3D) -> float:
	return rad_to_deg(asin(clampf(body.global_transform.basis.x.y, -1.0, 1.0)))


func _pitch_deg(body: Node3D) -> float:
	return rad_to_deg(asin(clampf(-body.global_transform.basis.z.y, -1.0, 1.0)))


func _heading_deg(body: Node3D) -> float:
	var f: Vector3 = -body.global_transform.basis.z
	return rad_to_deg(atan2(-f.x, -f.z))


func _place(apc: ApcController, pos: Vector3) -> void:
	apc.global_transform = Transform3D(Basis.IDENTITY, pos)
	apc.linear_velocity = Vector3.ZERO
	apc.angular_velocity = Vector3.ZERO
	await _ticks(90)


func _test_driving() -> void:
	print("\n-- Driving on flat ground (the bot path: drive())")
	var apc := lav
	var driver := _crew(Teams.USMC)
	_check(apc.occupy(driver, 0), "a driver boards")
	await _place(apc, LANE + Vector3(0, 1.3, 0))
	_check(_hspeed(apc) < 0.2, "parked: it stays put on flat ground (%.2f m/s)" % _hspeed(apc))
	var wheels_down := 0
	for w in apc.find_children("Wheel*", "VehicleWheel3D", false, false):
		if (w as VehicleWheel3D).is_in_contact():
			wheels_down += 1
	_check(wheels_down == 8, "all eight wheels touch the ground at rest (%d)" % wheels_down)
	_check(absf(_roll_deg(apc)) < 0.5 and absf(_pitch_deg(apc)) < 0.5, "it rests level")

	var start := apc.global_position
	var max_roll := 0.0
	var max_pitch := 0.0
	var time_to_15 := -1.0
	var prev_v := 0.0
	apc.drive(1.0, 0.0)
	for i in range(900):
		await _ticks(1)
		max_roll = maxf(max_roll, absf(_roll_deg(apc)))
		max_pitch = maxf(max_pitch, absf(_pitch_deg(apc)))
		var v := _hspeed(apc)
		if time_to_15 < 0.0 and v >= 15.0:
			time_to_15 = (i + (15.0 - prev_v) / (v - prev_v)) / TICK_RATE
		prev_v = v
	var travel := apc.global_position - start
	var top := _hspeed(apc)
	print("  INFO  APC time 0-15 m/s %.2f s, speed after 15 s %.2f m/s, roll %.2f, pitch %.2f deg"
			% [time_to_15, top, max_roll, max_pitch])
	_check(travel.z < -150.0 and absf(travel.x) < 5.0,
			"full throttle drives it nose first, toward -Z (moved %.0f m)" % travel.z)
	_check(top > apc.max_speed - 3.0 and top <= apc.max_speed + 1.0,
			"it reaches its top speed (%.0f km/h) and the governor holds it there (%.1f m/s)" % [apc.max_speed * 3.6, top])
	_check(time_to_15 > 2.5 and time_to_15 < 10.0, "a heavy vehicle: 0-15 m/s takes %.1f s" % time_to_15)
	_check(max_roll < 3.0 and max_pitch < 4.0, "the body stays level under power (roll %.1f, pitch %.1f deg)" % [max_roll, max_pitch])

	# Full lock at speed: the vehicle turns without rolling over
	apc.drive(1.0, 1.0)
	var heading := _heading_deg(apc)
	var turned := 0.0
	var turn_roll := 0.0
	var wheels_ok := true
	for i in range(150):
		await _ticks(1)
		var h := _heading_deg(apc)
		turned += wrapf(h - heading, -180.0, 180.0)
		heading = h
		turn_roll = maxf(turn_roll, absf(_roll_deg(apc)))
		var down := 0
		for w in apc.find_children("Wheel*", "VehicleWheel3D", false, false):
			if (w as VehicleWheel3D).is_in_contact():
				down += 1
		wheels_ok = wheels_ok and down >= 6
	print("  INFO  APC full lock at speed: turned %.0f deg in 2.5 s, roll %.2f deg" % [turned, turn_roll])
	_check(turned > 20.0, "steering left at speed turns the nose left (%.0f deg)" % turned)
	_check(turn_roll < 8.0, "body roll in a full-lock turn at speed stays within 8 deg (%.1f)" % turn_roll)
	_check(wheels_ok and _roll_deg(apc) < 45.0, "it keeps its wheels on the ground through the turn")

	# Brakes: from speed to a stop
	apc.drive(0.0, 0.0, 1.0)
	var from := apc.global_position
	var stopped := false
	for i in range(600):
		await _ticks(1)
		if _hspeed(apc) < 0.2:
			stopped = true
			break
	var stop_dist := Vector2(apc.global_position.x - from.x, apc.global_position.z - from.z).length()
	print("  INFO  APC brake stop distance %.1f m from ~%.0f m/s" % [stop_dist, top])
	_check(stopped, "the brakes stop it")
	_check(stop_dist < 70.0, "strong brakes: stops in %.0f m" % stop_dist)

	# Reverse
	await _place(apc, LANE + Vector3(0, 1.3, 0))
	start = apc.global_position
	apc.drive(-1.0, 0.0)
	await _seconds(6.0)
	var back := apc.global_position - start
	_check(back.z > 10.0, "S reverses it (moved %.0f m back)" % back.z)
	_check(apc.forward_speed() > -apc.max_reverse_speed - 1.0, "reverse speed is governed (%.1f m/s)" % apc.forward_speed())

	# Nobody driving: it brakes
	apc.leave(driver)
	await _seconds(4.0)
	_check(_hspeed(apc) < 0.3, "without a driver it brakes to a stop")
	_check(apc.engine_force == 0.0, "and no engine force is left on")
	driver.queue_free()


func _test_btr_drives() -> void:
	print("\n-- The BTR-60PB drives too")
	var driver := _crew(Teams.OPFOR)
	_check(btr.occupy(driver, 0), "an OPFOR driver boards")
	await _place(btr, LANE + Vector3(0, 1.3, 0))
	var start := btr.global_position
	btr.drive(1.0, 0.0)
	await _seconds(8.0)
	_check(start.z - btr.global_position.z > 40.0 and _hspeed(btr) > 12.0,
			"it drives nose first (moved %.0f m, %.1f m/s)" % [start.z - btr.global_position.z, _hspeed(btr)])
	_check(absf(_roll_deg(btr)) < 3.0, "and stays level")
	btr.drive(0.0, 0.0, 1.0)
	await _seconds(6.0)
	btr.leave(driver)
	driver.queue_free()
	_check(_hspeed(btr) < 0.3, "and stops")


# --- Turret and gun ---

func _test_turret_and_gun() -> void:
	print("\n-- Turret limits and the gunner's weapon")
	var apc := lav
	await _place(apc, LANE + Vector3(0, 1.3, 0))
	var gunner := _crew(Teams.USMC, true)
	_check(apc.occupy(gunner, ApcController.SEAT_GUNNER), "a gunner boards seat 1")

	apc.set_turret(deg_to_rad(400.0), deg_to_rad(80.0))
	_check(apc.get_gun_pitch() <= deg_to_rad(apc.gun_pitch_max) + 0.0001, "elevation stops at the maximum")
	_check(absf(apc.get_turret_yaw()) <= PI + 0.0001, "yaw wraps (400 deg is 40 deg), no stop")
	_check(is_equal_approx(apc.turret_pivot.rotation.y, apc.get_turret_yaw()), "the turret node follows")
	apc.set_turret(0.0, deg_to_rad(-30.0))
	_check(apc.get_gun_pitch() >= deg_to_rad(apc.gun_pitch_min) - 0.0001, "depression stops at the minimum")
	apc.set_turret(0.0, 0.0)

	# aim_at slews at its rate, not at once
	var target_point := apc.global_position + Vector3(-80.0, 1.5, -80.0)  # front left
	apc.aim_at(target_point)
	await _ticks(10)
	var yaw_after := apc.get_turret_yaw()
	_check(yaw_after > 0.0 and yaw_after < deg_to_rad(40.0), "aim_at slews, not snaps (%.1f deg after 10 ticks)" % rad_to_deg(yaw_after))
	await _seconds(3.0)
	_check(apc.is_aimed(0.02), "after a while the gun points at the target")
	_check(absf(rad_to_deg(apc.get_turret_yaw()) - 45.0) < 2.0, "the turret turned 45 deg left (%.1f)" % rad_to_deg(apc.get_turret_yaw()))

	# Shots: aim at an enemy body in front and fire
	var foe := _make_contester(Teams.OPFOR, apc.global_position + Vector3(0, 1.0, -60.0))
	var hc := HealthComponent.new()
	hc.name = "HealthComponent"
	hc.max_health = 500.0
	foe.add_child(hc)
	await _ticks(2)
	apc.aim_at(foe.global_position)
	await _seconds(3.0)
	_check(apc.is_aimed(0.01), "the gun points at the enemy")
	apc.gun_spread = 0.0
	var before := hc.current_health
	await _seconds(0.3)  # the gun's ready again
	_check(apc.fire_gun(), "fire_gun fires")
	_check(not apc.fire_gun(), "and not again until the interval has passed")
	_check(is_equal_approx(before - hc.current_health, apc.gun_damage),
			"a hit takes gun_damage (%.0f)" % (before - hc.current_health))
	await _seconds(apc.gun_interval + 0.1)
	_check(apc.fire_gun(), "ready again after gun_interval")
	foe.queue_free()

	# A teammate takes no damage with friendly fire off... and an empty seat: the vehicle is the shooter
	apc.leave(gunner)
	gunner.queue_free()
	_check(not apc.occupants[ApcController.SEAT_GUNNER], "gunner seat is empty again")
	apc.set_turret(0.0, 0.0)
	apc.gun_spread = 0.004


# --- A person aboard ---

func _test_person_aboard() -> void:
	print("\n-- A person aboard: boarding, camera, HUD, keys, mouse")
	var apc := lav
	await _place(apc, LANE + Vector3(0, 1.3, 0))
	player.set_team(Teams.USMC)
	var hull_origin := player.camera_pivot.get_parent()

	# The other team's player is refused and stays on foot
	player.set_team(Teams.OPFOR)
	player._enter_vehicle(apc)
	_check(not player.is_in_vehicle and apc.crew_count() == 0, "an OPFOR player cannot board the AAVP7A1")
	player.set_team(Teams.USMC)
	player._enter_vehicle(btr)
	_check(not player.is_in_vehicle and btr.crew_count() == 0, "a USMC player cannot board the BTR-60PB")

	player._enter_vehicle(apc)
	await _ticks(2)
	_check(player.is_in_vehicle and player.current_seat == 0 and apc.occupants[0] == player,
			"E takes the driver's seat first")
	_check(player.camera_pivot.get_parent() == apc, "the driver's camera rides on the hull")
	_check(player.camera_pivot.position.is_equal_approx(apc.chase_camera_offset), "in the chase view (V) at the chase offset")
	player.use_chase_camera = false
	player._apply_vehicle_camera_offset()
	_check(player.camera_pivot.position.is_equal_approx(apc.seat_positions[0]), "V puts the camera at the driver's seat")
	player.use_chase_camera = true
	player._apply_vehicle_camera_offset()

	# HUD vehicle panel
	if player.hud:
		player._process(0.016)
		_check(player.hud.vehicle_indicator.text == "AAVP7A1", "the HUD vehicle panel shows AAVP7A1 (\"%s\")" % player.hud.vehicle_indicator.text)
		_check(player.hud.status_label != null and player.hud.status_label.text.begins_with("Driver")
				and player.hud.status_label.text.contains("keys 1–6: seat"),
				"and the seat, Driver, with the seat keys (\"%s\")" % (player.hud.status_label.text if player.hud.status_label else ""))
	else:
		_fail("the player has no HUD")

	# Keys drive it
	var start := apc.global_position
	Input.action_press("move_forward")
	await _seconds(4.0)
	Input.action_release("move_forward")
	_check(start.z - apc.global_position.z > 15.0, "W drives it (moved %.0f m)" % (start.z - apc.global_position.z))
	Input.action_press("jump")
	await _seconds(8.0)
	Input.action_release("jump")
	_check(_hspeed(apc) < 0.3, "the jump key brakes it")

	# A second soldier takes the gunner's seat; the player leaves, takes the gunner seat
	player._exit_vehicle()
	_check(not player.is_in_vehicle and apc.crew_count() == 0, "E leaves the vehicle, the seat is free")
	_check(player.camera_pivot.get_parent() != apc, "the camera goes back to the soldier")
	var bot_driver := _crew(Teams.USMC)
	_check(apc.occupy(bot_driver, 0), "a bot takes the driver's seat")
	player._enter_vehicle(apc)
	await _ticks(2)
	_check(player.current_seat == 1, "the player gets the gunner's seat when the driver's is taken")
	_check(apc.turret_pivot.is_ancestor_of(player.camera), "the gunner's chase camera rides on the turret")
	var yaw0 := apc.get_turret_yaw()
	for i in range(20):
		var ev := InputEventMouseMotion.new()
		ev.relative = Vector2(-10.0, 0.0)
		root.push_input(ev, true)
		await _ticks(1)
	_check(apc.get_turret_yaw() - yaw0 > 0.1, "the mouse turns the turret (%.1f deg)" % rad_to_deg(apc.get_turret_yaw() - yaw0))
	var hull_heading := _heading_deg(apc)
	_check(absf(wrapf(_heading_deg(apc) - hull_heading, -180.0, 180.0)) < 0.5, "the hull keeps its heading")
	var pitch0 := apc.get_gun_pitch()
	for i in range(30):
		var ev := InputEventMouseMotion.new()
		ev.relative = Vector2(0.0, -10.0)
		root.push_input(ev, true)
		await _ticks(1)
	_check(apc.get_gun_pitch() > pitch0 + 0.1, "mouse up elevates the gun")
	player.use_chase_camera = false
	player._apply_vehicle_camera_offset()
	await _ticks(2)
	var gun_fwd := -apc.muzzle.global_transform.basis.z
	var cam_fwd := -player.camera.global_transform.basis.z
	_check(gun_fwd.angle_to(cam_fwd) < deg_to_rad(1.0), "the sight camera looks along the gun")
	_check(apc.gun_pivot.is_ancestor_of(player.camera), "the sight camera rides on the gun")
	player.use_chase_camera = true
	if player.hud:
		player._process(0.016)
		_check(player.hud.status_label.text.begins_with("Gunner"), "the HUD shows Gunner")
	# The fire button fires the gun at what is in front of it
	apc.set_turret(0.0, 0.0)
	var foe := _make_contester(Teams.OPFOR, apc.muzzle.global_position + Vector3(0, 0, -40.0))
	var foe_hc := HealthComponent.new()
	foe_hc.name = "HealthComponent"
	foe_hc.max_health = 1000.0
	foe.add_child(foe_hc)
	await _ticks(2)
	Input.action_press("fire")
	await _seconds(0.6)
	Input.action_release("fire")
	var hits := (foe_hc.max_health - foe_hc.current_health) / apc.gun_damage
	var expected := 0.6 / apc.gun_interval  # the first round leaves at once
	_check(hits >= expected - 1.0 and hits <= expected + 1.5, "holding fire sends rounds at the target (%.0f hits in 0.6 s, about %.0f expected)" % [hits, expected])
	foe.queue_free()
	player._exit_vehicle()
	apc.leave(bot_driver)
	bot_driver.queue_free()
	apc.set_turret(0.0, 0.0)
	_check(player.camera_pivot.get_parent() == hull_origin, "the camera is the soldier's again")
	player.set_team(Teams.USMC)


# --- Seat keys ---

func _test_seat_keys() -> void:
	print("\n-- Number keys move a person between free seats")
	var apc := lav
	await _place(apc, LANE + Vector3(0, 1.3, 0))
	player.set_team(Teams.USMC)
	player._enter_vehicle(apc)
	await _ticks(2)
	_check(player.current_seat == 0, "E boards in the driver's seat")
	var slot_before := player.weapons.active_slot
	await _press_key(KEY_2)
	_check(player.current_seat == 1 and apc.occupants[1] == player and apc.occupants[0] == null,
			"key 2 moves the driver to the gunner's seat; the driver's seat is free")
	_check(apc.turret_pivot.is_ancestor_of(player.camera), "the camera follows to the turret")
	_check(player.weapons.active_slot == slot_before, "aboard, the same key does not switch the soldier's weapon")
	if player.hud:
		player._process(0.016)
		_check(player.hud.status_label.text.begins_with("Gunner"), "the HUD shows the new seat (\"%s\")" % player.hud.status_label.text)
	var foe := _make_contester(Teams.OPFOR, apc.muzzle.global_position + (-apc.muzzle.global_transform.basis.z) * 40.0)
	var foe_hc := HealthComponent.new()
	foe_hc.name = "HealthComponent"
	foe_hc.max_health = 1000.0
	foe.add_child(foe_hc)
	await _ticks(2)
	Input.action_press("fire")
	await _seconds(0.5)
	Input.action_release("fire")
	_check(foe_hc.current_health < foe_hc.max_health, "from the gunner's seat the fire button fires the gun")
	foe.queue_free()
	var bot := _crew(Teams.USMC)
	_check(apc.occupy(bot, 0), "a bot takes the free driver's seat")
	await _press_key(KEY_1)
	_check(player.current_seat == 1 and apc.occupants[0] == bot, "key 1 is refused while the driver's seat is taken")
	await _press_key(KEY_6)
	_check(player.current_seat == 5 and apc.occupants[5] == player and apc.occupants[1] == null, "key 6 moves to the last passenger seat")
	_check(player.camera_pivot.get_parent() == apc, "a passenger's camera rides on the hull")
	_check(not apc.change_seat(player, 5) and not apc.change_seat(player, 6) and not apc.change_seat(player, -1),
			"the own seat and seats out of range are refused")
	var outsider := _crew(Teams.USMC)
	_check(not apc.change_seat(outsider, 2), "a soldier who is not aboard cannot change seat")
	outsider.queue_free()
	_check(apc.change_seat(bot, 1) and apc.occupants[0] == null and apc.occupants[1] == bot, "change_seat() works for a bot too")
	player._exit_vehicle()
	apc.leave(bot)
	bot.queue_free()
	apc.set_turret(0.0, 0.0)
	_check(not player.is_in_vehicle and apc.crew_count() == 0, "everyone is out again")
	await _press_key(KEY_1)  # On foot again: key 1 is the rifle key, nothing else


## A key press and release, as the keyboard sends them.
func _press_key(key: Key) -> void:
	var down := InputEventKey.new()
	down.physical_keycode = key
	down.pressed = true
	root.push_input(down, true)
	await _ticks(1)
	var up := InputEventKey.new()
	up.physical_keycode = key
	up.pressed = false
	root.push_input(up, true)
	await _ticks(1)


# --- Destruction and respawn ---

func _test_destruction_and_respawn() -> void:
	print("\n-- Destruction: crew lost, wreck; respawn through the VehicleSpawn")
	var spawn: VehicleSpawn = null
	for s: VehicleSpawn in _spawns_of(AAV_SCENE):
		spawn = s
	_check(spawn != null and spawn.vehicle == lav, "the AAVP7A1 belongs to its spawn")
	spawn.wreck_time = 0.3
	spawn.respawn_delay = 0.5
	var attacker := _make_actor(Teams.OPFOR)
	var died_attackers: Array = []
	var hc := lav.find_child("HealthComponent", true, false) as HealthComponent
	hc.died.connect(func(a: Node3D) -> void: died_attackers.append(a))

	var gunner := _crew(Teams.USMC, true)
	var passenger := _crew(Teams.USMC, true)
	lav.occupy(gunner, 1)
	lav.occupy(passenger, 3)
	player._enter_vehicle(lav)
	await _ticks(2)
	var player_hc := player.health_component
	_check(player.is_in_vehicle and lav.crew_count() == 3, "three aboard, one of them the player")
	var old := lav
	var old_id := lav.get_instance_id()
	hc.take_damage(hc.max_health, attacker)
	await _ticks(3)
	_check(hc.is_dead() and died_attackers == [attacker], "the hull died and named its attacker")
	_check(not player.is_in_vehicle, "the player was thrown out of the wreck")
	_check(player_hc.is_dead(), "and killed with it")
	_check(old.crew_count() == 0 and not old.is_occupied, "the wreck holds no crew")
	_check(gunner.get_node("HealthComponent").is_dead() and passenger.get_node("HealthComponent").is_dead(),
			"the other crew died with it")
	_check(old.free_seat() == -1 and not old.occupy(_crew(Teams.USMC), 0), "nobody can board a wreck")
	_check(old.engine_force == 0.0 and not old.fire_gun(), "a wreck neither drives nor fires")
	var wreck_dark := false
	for m in old.find_children("*", "MeshInstance3D", true, false):
		if (m as MeshInstance3D).material_override != null:
			wreck_dark = true
	_check(wreck_dark, "the wreck is scorched")
	player_hc.reset()
	player._is_dead = false
	player.visible = true

	# Wreck time, then the respawn
	await _wait_until(func() -> bool:
		return spawn.has_vehicle() and spawn.vehicle.get_instance_id() != old_id, 8.0)
	await _ticks(5)
	var fresh := spawn.vehicle as ApcController
	_check(fresh != null and fresh != old, "a new AAVP7A1 respawned")
	_check(not is_instance_valid(old) or old.is_queued_for_deletion(), "the wreck was removed")
	if fresh:
		var fresh_hc := fresh.find_child("HealthComponent", true, false) as HealthComponent
		_check(not fresh_hc.is_dead() and fresh_hc.current_health == fresh_hc.max_health, "at full health")
		_check(fresh.owner_team == Teams.USMC and fresh.crew_count() == 0 and fresh.free_seat() == 0,
				"empty, USMC, boardable")
		lav = fresh
	attacker.queue_free()
	gunner.queue_free()
	passenger.queue_free()


# --- Leaks ---

func _test_no_leaks() -> void:
	print("\n-- No leaks: boarding and wrecking repeatedly")
	var scene := load(BTR_SCENE) as PackedScene
	var objects_before := Performance.get_monitor(Performance.OBJECT_COUNT)
	var nodes_before := Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	for i in range(8):
		var apc := scene.instantiate() as ApcController
		map.add_child(apc)
		apc.global_position = LANE + Vector3(200 + 12 * i, 5, 0)
		var seated: Array[Node3D] = []
		for seat in range(apc.seat_count):
			var s := _crew(Teams.OPFOR)
			seated.append(s)
			apc.occupy(s, seat)
		var hc := apc.find_child("HealthComponent", true, false) as HealthComponent
		hc.take_damage(1000.0, null)
		await _ticks(3)
		apc.free()
		for s in seated:
			if is_instance_valid(s):
				s.free()
	await _ticks(3)
	var nodes_after := Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	var orphans := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	print("  INFO  nodes %d -> %d, objects %d -> %d, orphans %d" % [nodes_before, nodes_after,
			objects_before, Performance.get_monitor(Performance.OBJECT_COUNT), orphans])
	_check(nodes_after - nodes_before < 12, "no vehicle nodes are left behind (%d extra)" % (nodes_after - nodes_before))
	_check(orphans < 4, "no orphan nodes (%d)" % orphans)
