## Tank crew test: the driver and the roof gunner. Seats and the number keys; the roof gun on
## its own mount (mouse, fire, a heavy round), the gunner exposed on the roof (rifles hit them,
## the hitbox is off while the seat is empty); the driver's coaxial machine gun (right mouse,
## small arms); HE and AP shells (20 each, B switches, the HUD shows them, AP is an AT hit);
## shells refill parked in a friendly zone only; each main-gun shot slides the tank about 30 cm
## back and rocks it; a destroyed tank kills its roof gunner too.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/tank_crew_test.gd

extends "res://tests/test_base.gd"

const LANE := Vector3(-1200, 0, 600)  ## Open desert, as in apc_test.gd

var tank: TankController
var apc: ApcController
var player: PlayerController


func _run() -> void:
	if not _load_map(TEST_DESERT):
		_finish()
		return
	tank = _find("Tank") as TankController
	apc = _find("APC") as ApcController
	player = _find("Player") as PlayerController
	if not (tank and apc and player):
		_fail("test_desert.tscn is missing the Tank, APC or Player")
		_finish()
		return
	await _ticks(30)
	await _test_seats()
	await _test_roof_gun()
	await _test_exposed_gunner()
	await _test_coax()
	await _test_shells()
	await _test_refill()
	await _test_recoil()
	await _test_crew_lost()
	_finish()


func _place_tank(pos: Vector3 = LANE + Vector3(0, 1.5, 0)) -> void:
	tank.global_transform = Transform3D(Basis.IDENTITY, pos)
	_teleport(tank, pos)
	await _ticks(45)


## A soldier stand-in on the Players layer with a team and 100 health.
func _make_soldier(team: int, pos: Vector3) -> CharacterBody3D:
	var body := _make_contester(team, pos)
	body.collision_layer = 2
	var hc := HealthComponent.new()
	hc.name = "HealthComponent"
	hc.max_health = 100.0
	body.add_child(hc)
	return body


func _hc_of(node: Node) -> HealthComponent:
	return node.find_child("HealthComponent", true, false) as HealthComponent


func _press_key(key: Key) -> void:
	for pressed: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		ev.pressed = pressed
		root.push_input(ev, true)
		await _ticks(1)


func _test_seats() -> void:
	print("\n-- Seats: driver first, then the roof gunner; keys 1 and 2")
	await _place_tank()
	_check(tank.seat_count == 2 and tank.seat_names[1] == "Roof gunner", "two seats: Driver and Roof gunner")
	_check(not tank.roof_hitbox.visible and tank.roof_hitbox.collision_layer == 0, "an empty roof seat shows no gunner and can't be hit")
	player.set_team(Teams.USMC)
	player._enter_vehicle(tank)
	await _ticks(2)
	_check(player.current_seat == TankController.SEAT_DRIVER and tank.occupant == player and tank.team == Teams.USMC,
			"E takes the driver's seat; the tank takes the crew's team")
	if player.hud:
		player._process(0.016)
		_check(player.hud.status_label.text.begins_with("Driver · [HE] 20 · AP 20") and player.hud.status_label.text.contains("keys 1–2: seat"),
				"the HUD shows the seat, the shells (HE loaded) and the seat keys (\"%s\")" % player.hud.status_label.text)
	await _press_key(KEY_2)
	_check(player.current_seat == TankController.SEAT_ROOF and tank.occupants[0] == null, "key 2 moves the driver up to the roof gun")
	_check(tank.roof_yaw_pivot.is_ancestor_of(player.camera), "the camera rides on the roof gun's mount")
	_check(tank.roof_hitbox.visible and tank.roof_hitbox.collision_layer == SeatHitbox.PLAYERS_LAYER, "the gunner shows on the roof and can be hit")
	if player.hud:
		player._process(0.016)
		_check(player.hud.status_label.text.begins_with("Roof gunner · 12.7 mm"), "the HUD shows Roof gunner (\"%s\")" % player.hud.status_label.text)
	var enemy := _make_actor(Teams.OPFOR)
	_check(not tank.can_enter(enemy) and tank.enter_vehicle(enemy) < 0, "the other team can't join a crewed tank")
	var friend := _make_actor(Teams.USMC)
	_check(tank.enter_vehicle(friend) == TankController.SEAT_DRIVER, "a teammate takes the free driver's seat")
	await _press_key(KEY_1)
	_check(player.current_seat == TankController.SEAT_ROOF, "key 1 is refused while the driver's seat is taken")
	tank.leave(friend)
	friend.queue_free()
	await _press_key(KEY_1)
	_check(player.current_seat == TankController.SEAT_DRIVER and not tank.roof_hitbox.visible, "key 1 back to the driver; the roof is empty again")
	player._exit_vehicle()
	_check(not tank.is_occupied and tank.team == Teams.NONE, "empty again: no team")
	_check(tank.enter_vehicle(enemy) == 0, "an empty tank takes any team")
	tank.leave(enemy)
	enemy.queue_free()


func _test_roof_gun() -> void:
	print("\n-- The roof gun: its own mount, the mouse turns it, the fire button fires a heavy round")
	await _place_tank()
	player.set_team(Teams.USMC)
	player._enter_vehicle(tank)
	player.change_seat(TankController.SEAT_ROOF)
	await _ticks(2)
	var turret_yaw := tank.turret_pivot.rotation.y
	var roof_yaw := tank.get_roof_yaw()
	for i in range(15):
		var ev := InputEventMouseMotion.new()
		ev.relative = Vector2(-12.0, 0.0)
		root.push_input(ev, true)
		await _ticks(1)
	_check(tank.get_roof_yaw() - roof_yaw > 0.2, "the mouse turns the roof gun (%.0f°)" % rad_to_deg(tank.get_roof_yaw() - roof_yaw))
	_check(is_equal_approx(tank.turret_pivot.rotation.y, turret_yaw), "and not the turret")
	tank.set_roof_gun(0.0, deg_to_rad(80.0))
	_check(is_equal_approx(tank.get_roof_pitch(), deg_to_rad(tank.roof_pitch_max)), "elevation stops at %d°" % int(tank.roof_pitch_max))
	tank.set_roof_gun(0.0, 0.0)
	tank.roof_spread = 0.0
	# A target straight ahead of the roof gun
	var muzzle := tank.roof_muzzle.global_position
	var ahead := -tank.roof_muzzle.global_transform.basis.z
	var foe := _make_soldier(Teams.OPFOR, muzzle + ahead * 40.0)
	await _ticks(2)
	Input.action_press("fire")
	await _seconds(0.25)
	Input.action_release("fire")
	var lost := 100.0 - _hc_of(foe).current_health
	_check(lost >= tank.roof_damage - 0.1, "holding fire hits the soldier ahead (%.0f lost)" % lost)
	foe.queue_free()
	# On armour it's a heavy round: 1/25 of an APC
	apc.global_transform = Transform3D(Basis.IDENTITY, muzzle + ahead * 30.0 + Vector3(0, -1.6, 0))
	apc.linear_velocity = Vector3.ZERO
	await _ticks(30)
	var ahc := _hc_of(apc)
	ahc.reset()
	tank.set_roof_gun(0.0, 0.0)
	var aim := apc.global_position + Vector3(0, 0.6, 0) - tank.roof_muzzle.global_position
	tank.set_roof_gun(atan2(-aim.x, -aim.z) - tank.turret_pivot.global_rotation.y, atan2(aim.y, Vector2(aim.x, aim.z).length()))
	await _ticks(2)
	tank._roof_cooldown = 0.0
	_check(tank.fire_roof_gun(), "fire_roof_gun() fires (the bot path)")
	_check(absf((ahc.max_health - ahc.current_health) - ahc.max_health / 25.0) < 0.5,
			"one 12.7 mm round takes 1/25 of the APC (%.1f of %.0f)" % [ahc.max_health - ahc.current_health, ahc.max_health])
	ahc.reset()
	apc.global_transform = Transform3D(Basis.IDENTITY, LANE + Vector3(0, 1.3, 200))
	player._exit_vehicle()
	tank.set_roof_gun(0.0, 0.0)


func _test_exposed_gunner() -> void:
	print("\n-- The roof gunner is exposed: a rifle round on the hitbox hurts them, not the tank")
	await _place_tank()
	var gunner := _make_soldier(Teams.USMC, LANE + Vector3(0, 1, -80))
	_check(tank.occupy(gunner, TankController.SEAT_ROOF), "a gunner takes the roof seat")
	await _ticks(2)
	var thc := _hc_of(tank)
	thc.reset()
	var enemy := _make_actor(Teams.OPFOR)
	# A real ray from the side at the gunner's head and shoulders
	var target := tank.roof_hitbox.global_position
	var from := target + tank.global_transform.basis.x * 30.0
	var query := PhysicsRayQueryParameters3D.create(from, target + (target - from).normalized() * 5.0, 7)
	var hit := tank.get_world_3d().direct_space_state.intersect_ray(query)
	_check(not hit.is_empty() and hit.get("collider") == tank.roof_hitbox, "a shot from the side meets the gunner's hitbox")
	Damage.deal(hit.get("collider") as Object, 25.0, enemy, Damage.Kind.SMALL_ARMS, target - from)
	_check(is_equal_approx(_hc_of(gunner).current_health, 75.0) and is_equal_approx(thc.current_health, thc.max_health),
			"the rifle round takes 25 off the gunner and nothing off the tank")
	var friend := _make_actor(Teams.USMC)
	Damage.deal(tank.roof_hitbox, 25.0, friend, Damage.Kind.SMALL_ARMS)
	_check(is_equal_approx(_hc_of(gunner).current_health, 75.0), "a teammate's round is still friendly fire")
	tank.leave(gunner)
	_check(Damage.deal(tank.roof_hitbox, 25.0, enemy, Damage.Kind.SMALL_ARMS) == 0.0, "an empty roof seat takes nothing")
	for n: Node in [gunner, enemy, friend]:
		n.queue_free()


func _test_coax() -> void:
	print("\n-- The coaxial machine gun: the driver's right mouse, small arms")
	await _place_tank()
	player.set_team(Teams.USMC)
	player._enter_vehicle(tank)
	await _ticks(2)
	tank.coax_spread = 0.0
	tank.turret_pivot.rotation.y = 0.0
	tank._turret_yaw = 0.0
	tank.barrel_pivot.rotation.x = 0.0
	tank._barrel_pitch = 0.0
	var foe := _make_soldier(Teams.OPFOR, tank.get_sight_origin() + (-tank.muzzle.global_transform.basis.z) * 60.0 + Vector3(0, -0.8, 0))
	await _ticks(2)
	var he := tank.shells_left(TankController.Shell.HE)
	Input.action_press("aim")
	await _seconds(0.3)
	Input.action_release("aim")
	_check(_hc_of(foe).current_health < 100.0, "holding the right mouse fires the coax at the crosshair (%.0f left)" % _hc_of(foe).current_health)
	_check(tank.shells_left(TankController.Shell.HE) == he, "and fires no shell")
	foe.queue_free()
	var ahc := _hc_of(apc)
	ahc.reset()
	var before := ahc.current_health
	Damage.deal(apc, tank.coax_damage, player, Damage.Kind.SMALL_ARMS, Vector3.FORWARD)
	_check(is_equal_approx(ahc.current_health, before), "a coax round does nothing to an APC (small arms)")
	player._exit_vehicle()


func _test_shells() -> void:
	print("\n-- Shells: 20 HE and 20 AP, B switches, AP is an AT hit")
	await _place_tank()
	player.set_team(Teams.USMC)
	player._enter_vehicle(tank)
	await _ticks(2)
	_check(tank.shells_left(TankController.Shell.HE) == 20 and tank.shells_left(TankController.Shell.AP) == 20 and tank.shell == TankController.Shell.HE,
			"20 HE and 20 AP, HE loaded")
	await _press_key(KEY_B)
	_check(tank.shell == TankController.Shell.AP, "B loads AP")
	if player.hud:
		player._process(0.016)
		_check(player.hud.status_label.text.contains("HE 20 · [AP] 20"), "the HUD brackets AP (\"%s\")" % player.hud.status_label.text)
	# An APC 60 m ahead, broadside: one AP round to the side kills it
	tank.turret_pivot.rotation.y = 0.0
	tank._turret_yaw = 0.0
	var ahead := -tank.global_transform.basis.z
	apc.global_transform = Transform3D(Basis(Vector3.UP, PI / 2.0), tank.global_position + ahead * 60.0 + Vector3(0, 0, 0))
	apc.linear_velocity = Vector3.ZERO
	await _ticks(40)
	var ahc := _hc_of(apc)
	ahc.reset()
	var aim := apc.global_position + Vector3(0, 0.5, 0) - tank.barrel_pivot.global_position
	tank._barrel_pitch = clampf(atan2(aim.y, Vector2(aim.x, aim.z).length()), deg_to_rad(tank.barrel_pitch_min), deg_to_rad(tank.barrel_pitch_max))
	tank.barrel_pivot.rotation.x = tank._barrel_pitch
	await _ticks(2)
	tank._fire_cooldown = 0.0
	_disarm(apc)
	_check(tank.fire_cannon(), "fire_cannon() fires the AP round")
	_check(tank.shells_left(TankController.Shell.AP) == 19 and tank.shells_left(TankController.Shell.HE) == 20, "one AP round used")
	_check(ahc.current_health <= 0.0, "AP into the APC's side kills it (%.0f left)" % ahc.current_health)
	_rearm(apc)
	ahc.reset()
	await _press_key(KEY_B)
	_check(tank.shell == TankController.Shell.HE, "B again loads HE")
	tank._fire_cooldown = 0.0
	tank.fire_cannon()
	_check(tank.shells_left(TankController.Shell.HE) == 19, "an HE round used")
	tank.shells[TankController.Shell.HE] = 0
	tank._fire_cooldown = 0.0
	_check(not tank.fire_cannon() and tank.shells_left(TankController.Shell.HE) == 0, "with no HE left the gun is dry")
	player._exit_vehicle()
	apc.global_transform = Transform3D(Basis.IDENTITY, LANE + Vector3(0, 1.3, 200))


func _test_refill() -> void:
	print("\n-- Shells refill parked in a friendly zone, one every 2 s")
	var base := _find("BaseUSMC") as CapturePoint
	await _place_tank(base.global_position + Vector3(3, 1.5, 3))
	await _ticks(10)
	tank.shells[TankController.Shell.HE] = 10
	tank.shells[TankController.Shell.AP] = 10
	var crew := _make_actor(Teams.OPFOR)
	tank.occupy(crew, TankController.SEAT_DRIVER)
	await _seconds(2.5)
	_check(tank.shells_left(TankController.Shell.HE) == 10 and tank.shells_left(TankController.Shell.AP) == 10, "the enemy's base refills nothing")
	tank.leave(crew)
	crew.queue_free()
	var friend := _make_actor(Teams.USMC)
	tank.occupy(friend, TankController.SEAT_DRIVER)
	await _seconds(2.3)
	_check(tank.shells_left(TankController.Shell.HE) == 11 and tank.shells_left(TankController.Shell.AP) == 10, "parked in the own base: one HE shell after 2 s")
	await _seconds(2.0)
	_check(tank.shells_left(TankController.Shell.HE) == 12, "and another 2 s later")
	tank.leave(friend)
	await _seconds(2.5)
	_check(tank.shells_left(TankController.Shell.HE) == 12, "an empty tank takes on nothing")
	friend.queue_free()
	await _place_tank()
	var crew2 := _make_actor(Teams.USMC)
	tank.occupy(crew2, TankController.SEAT_DRIVER)
	await _seconds(2.5)
	_check(tank.shells_left(TankController.Shell.HE) == 12, "out in the open nothing refills")
	tank.leave(crew2)
	crew2.queue_free()
	tank.shells = {TankController.Shell.HE: 20, TankController.Shell.AP: 20}


func _test_recoil() -> void:
	print("\n-- Recoil: a shot slides the parked tank ≈ 30 cm back and rocks it")
	await _place_tank()
	var crew := _make_actor(Teams.USMC)
	tank.occupy(crew, TankController.SEAT_DRIVER)
	tank.turret_pivot.rotation.y = 0.0
	tank._turret_yaw = 0.0
	tank.barrel_pivot.rotation.x = 0.0
	tank._barrel_pitch = 0.0
	await _ticks(30)
	var start := tank.global_position
	var gun := -tank.muzzle.global_transform.basis.z
	var peak := Vector2.ZERO
	tank._fire_cooldown = 0.0
	tank.fire_cannon()
	for i in range(90):
		await _ticks(1)
		if absf(tank.get_rock().x) > absf(peak.x):
			peak = tank.get_rock()
	var moved := tank.global_position - start
	var back := -Vector3(gun.x, 0, gun.z).normalized()
	var along := Vector3(moved.x, 0, moved.z).dot(back)
	_check(along > 0.2 and along < 0.45, "it slid %.2f m back against the gun" % along)
	_check(rad_to_deg(peak.x) > 0.8 and rad_to_deg(peak.x) < 3.0 and absf(peak.y) < 1e-3,
			"and rocked nose up on its suspension (%.1f°)" % rad_to_deg(peak.x))
	_check(is_equal_approx(tank.suspension.rotation.x, tank.get_rock().x) and tank.suspension.is_ancestor_of(tank.turret_pivot)
			and tank.suspension.get_node_or_null("HullMesh") != null, "the hull and turret rock together")
	_check(tank.get_rock().length() < deg_to_rad(0.1), "then settled level (%.2f°)" % rad_to_deg(tank.get_rock().length()))
	_check(tank.linear_velocity.length() < 0.1, "and stood still again")
	tank.turret_pivot.rotation.y = PI / 2.0
	tank._turret_yaw = PI / 2.0
	await _ticks(2)
	start = tank.global_position
	var side_gun := -tank.muzzle.global_transform.basis.z
	tank._fire_cooldown = 0.0
	tank.fire_cannon()
	var peak_roll := 0.0
	for i in range(90):
		await _ticks(1)
		if absf(tank.get_rock().y) > absf(peak_roll):
			peak_roll = tank.get_rock().y
	moved = tank.global_position - start
	var side_back := -Vector3(side_gun.x, 0, side_gun.z).normalized()
	_check(Vector3(moved.x, 0, moved.z).dot(side_back) > 0.1, "firing to the side pushes it sideways (%.2f m)" % Vector3(moved.x, 0, moved.z).dot(side_back))
	_check(rad_to_deg(peak_roll) < -0.8, "and rolls it, the gun side (left) up (%.1f°)" % rad_to_deg(peak_roll))
	tank.turret_pivot.rotation.y = 0.0
	tank._turret_yaw = 0.0
	tank.leave(crew)
	crew.queue_free()


func _test_crew_lost() -> void:
	print("\n-- A destroyed tank kills its roof gunner too")
	await _place_tank()
	var gunner := _make_soldier(Teams.USMC, LANE + Vector3(0, 1, -80))
	tank.occupy(gunner, TankController.SEAT_ROOF)
	var killer := _make_actor(Teams.OPFOR)
	Damage.deal(tank, 1.0, killer, Damage.Kind.AT, -tank.global_transform.basis.z)
	await _ticks(3)
	_check(tank.is_wrecked() and _hc_of(gunner).is_dead() and tank.crew_count() == 0, "the roof gunner died with the tank; the wreck is empty")
	_check(tank.free_seat() < 0 and not tank.change_seat(gunner, 0), "a wreck has no seats")
	gunner.queue_free()
	killer.queue_free()


# --- Keep a vehicle whole while a test kills it on purpose ---

var _parked: Array = []


func _disarm(vehicle: Node3D) -> void:
	var hc := _hc_of(vehicle)
	_parked = []
	for c: Dictionary in hc.died.get_connections():
		_parked.append(c["callable"])
		hc.died.disconnect(c["callable"] as Callable)


func _rearm(vehicle: Node3D) -> void:
	var hc := _hc_of(vehicle)
	for callable: Callable in _parked:
		if not hc.died.is_connected(callable):
			hc.died.connect(callable)
	_parked = []
