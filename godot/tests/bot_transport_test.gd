## Headless test for bot APC transport (BotTransport, BotDriver, the squad and director hooks),
## part 1: a USMC squad at its main base boards the AAVP7A1 when its objective is far, the seats it
## takes (up to capacity, the rest walk), the drive (the distance closes, faster than a sprint,
## round a wall), the dismount (near the objective, or on contact with the squad then fighting),
## a dead driver, a destroyed APC and a respawned bot boarding a new one.
## Part 2 (bot_transport_edge_test.gd): time cap, walled-in hull, two squads, people, round end, leaks.
## Real bots (BotDirector, 4 a team) on test_desert, seeded; OPFOR is kept silent and parked.
## The director and every bot's brain are on in these suites and put back in the teardown.
## The headless loop runs in real time, so the scenarios are kept short (a ~250 m trip).
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/bot_transport_test.gd

extends "res://tests/test_base.gd"

const AAV_SCENE := "res://scenes/vehicles/apc_aavp7a1.tscn"
const FLAG := Vector3(-100.0, 0.0, 262.0)  ## ~250 m from the USMC base (> 220 m), open desert, inside the MapArea
const STEP: int = 6  ## Physics ticks per poll

var mm: MatchManager
var director: BotDirector
var player: PlayerController
var apc: ApcController
var flag: CapturePoint
var _walls: Array[StaticBody3D] = []


func _run() -> void:
	seed(5151)
	await _test_ride_to_flag()
	await _test_capacity_and_dead_driver()
	await _test_wall()
	await _test_contact()
	await _test_destroyed_and_reboard()
	BotDirector.enabled = false
	_finish()


# --- Setup and helpers ---

func _setup(per_team: int) -> bool:
	BotDirector.enabled = true
	var s := MatchSettings.new()
	s.bots_per_team = per_team
	s.respawn_time = 1.0
	_walls.clear()
	if not _load_map(TEST_DESERT, s):
		return false
	mm = _find("MatchManager") as MatchManager
	director = _find("BotDirector") as BotDirector
	player = _find("Player") as PlayerController
	apc = _find("APC") as ApcController
	await _ticks(5)
	if not (mm and director and player and apc):
		_fail("test_desert.tscn is missing the MatchManager, Player or APC, or no BotDirector was added")
		return false
	director.rng.seed = 77
	player.despawn()
	for node in get_nodes_in_group(CapturePoint.GROUP):
		if map.is_ancestor_of(node):
			(node as CapturePoint).capturable = false  # The one far flag is the only objective
	flag = CapturePoint.new()
	flag.point_name = "Far"
	map.add_child(flag)
	flag.global_position = FLAG
	# The seed above and silent OPFOR (parked at its base) keep the scenarios to the USMC squads
	for bot in director.bots:
		if bot.team == Teams.OPFOR:
			bot.get_brain().body = null
			bot.controls.clear_all()  # A silent brain leaves the last controls on: stand still
	for squad in director.squads:
		if squad.team == Teams.OPFOR and squad.transport != null:
			squad.transport.end_round()  # The director planned it in the first ticks: stand it down
	await _ticks(2)
	for squad in director.squads:
		if squad.team == Teams.OPFOR:
			squad.ride_after = INF  # After the trip is let go, which sets a cooldown of its own
	return true


func _usmc_squads() -> Array[BotSquad]:
	var out: Array[BotSquad] = []
	for squad in director.squads:
		if squad.team == Teams.USMC:
			out.append(squad)
	return out


func _wait_for(cond: Callable, seconds: float) -> bool:
	var left := int(seconds * Engine.physics_ticks_per_second)
	while left > 0:
		if cond.call():
			return true
		await _ticks(STEP)
		left -= STEP
	return cond.call()


func _riding(squad: BotSquad) -> bool:
	return squad.transport != null and squad.transport.phase == BotTransport.Phase.RIDING


func _all_out(bots: Array[PlayerController]) -> bool:
	for b in bots:
		if b.is_in_vehicle or not b.visible:
			return false
	return true


func _flat_to(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## Follows `t` until it ends. Returns {done, time, path, min_flag, max_unsticks, apc_end, speed}.
func _follow(t: BotTransport, seconds: float) -> Dictionary:
	var info := {"done": false, "time": 0.0, "path": 0.0, "min_flag": INF, "max_unsticks": 0, "apc_end": apc.global_position}
	var left := int(seconds * Engine.physics_ticks_per_second)
	while left > 0 and not t.is_done():
		if t.driver != null:
			info["path"] = t.driver.distance_travelled
			info["time"] = t.driver.elapsed
			info["max_unsticks"] = maxi(info["max_unsticks"] as int, t.driver.unsticks)
		info["min_flag"] = minf(info["min_flag"] as float, _flat_to(apc.global_position, FLAG))
		await _ticks(STEP)
		left -= STEP
	info["done"] = t.is_done()
	info["apc_end"] = apc.global_position
	info["speed"] = (info["path"] as float) / maxf(info["time"] as float, 0.001)
	return info


func _wall(pos: Vector3, size: Vector3, yaw: float = 0.0) -> StaticBody3D:
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	wall.add_child(shape)
	map.add_child(wall)
	wall.global_position = Vector3(pos.x, size.y * 0.5, pos.z)
	wall.rotation.y = yaw
	_walls.append(wall)
	return wall


func _crew(team: int) -> Node3D:
	return _make_actor(team)


func _kill(bot: PlayerController, attacker: Node3D = null) -> void:
	var hc := bot.find_child("HealthComponent", true, false) as HealthComponent
	hc.take_damage(hc.current_health + 1.0, attacker)


func _wait_riding(squad: BotSquad) -> bool:
	return await _wait_for(func() -> bool: return _riding(squad), 45.0)


# --- Scenarios ---

func _test_ride_to_flag() -> void:
	print("\n-- Boarding, the drive and the dismount near the flag")
	if not await _setup(4):
		return
	var squad := _usmc_squads()[0]
	var base_apc := apc.global_position
	var start_dist := _flat_to(base_apc, FLAG)
	_check(start_dist > BotTransport.FAR_OBJECTIVE, "the flag is far (%.0f m)" % start_dist)
	_check(await _wait_riding(squad), "the squad boards and the ride starts")
	var trip := squad.transport
	if trip == null:
		return
	var members := squad.living()
	var seated := 0
	for m in members:
		if m.is_in_vehicle and m.current_vehicle == apc:
			seated += 1
	_check(members.size() == 4 and seated == 4 and apc.crew_count() == 4, "all four members are aboard (%d seated)" % seated)
	_check(apc.occupants[ApcController.SEAT_DRIVER] != null and not ApcController.is_human(apc.occupants[ApcController.SEAT_DRIVER]),
			"a bot sits in the driver's seat")
	_check(apc.occupants[ApcController.SEAT_DRIVER] == squad.leader() or members.has(apc.occupants[ApcController.SEAT_DRIVER]),
			"the driver is a member of the squad")
	var passengers := 0
	for seat: int in range(2, 6):
		if apc.occupants[seat] != null:
			passengers += 1
	_check(passengers == 3 and apc.occupants[ApcController.SEAT_GUNNER] == null, "the others are passengers (the gunner's seat stays free)")
	_check(apc.team == Teams.USMC and apc.is_occupied, "the APC is crewed by the USMC")
	var hidden := true
	for m in members:
		hidden = hidden and not m.visible and m.collision_shape.disabled
	_check(hidden, "seated bodies are hidden and have no collision")

	var info := await _follow(trip, 90.0)
	_check(info["done"] as bool and trip.end_reason == "arrived", "the trip ends on arrival (%s)" % trip.end_reason)
	var end_dist := _flat_to(info["apc_end"] as Vector3, FLAG)
	_check(start_dist - end_dist > 140.0, "the distance to the flag closed by %.0f m" % (start_dist - end_dist))
	_check(end_dist >= 55.0 and end_dist <= 105.0, "it stopped %.0f m from the flag (stop distance 70-90 m)" % end_dist)
	_check((info["speed"] as float) > 8.5, "average speed %.1f m/s beats a soldier's sprint (8.5)" % (info["speed"] as float))
	_check((info["max_unsticks"] as int) == 0, "clear ground: no reverse-and-turn")
	_check(_all_out(members), "everyone is out, visible again")
	var apc_stop := apc.global_position
	var near_apc := true
	for m in members:
		var d := _flat_to(m.global_position, apc_stop)
		near_apc = near_apc and d >= 2.5 and d <= 9.0 and m.is_alive()
	_check(near_apc, "they stand around the APC and are alive")
	_check(squad.transport == null and director.transports.is_empty(), "the squad and director let the trip go (%s, %d trips: %s)" % [squad.transport, director.transports.size(), director.transports.map(func(t: BotTransport) -> String: return "squad %d phase %d apc %s done %s %s" % [t.get_squad().id if t.get_squad() else -1, t.phase, t.apc.name, t.is_done(), t.end_reason])])
	await _seconds(2.0)  # Let the braked APC settle: it was still rolling when they got out
	apc_stop = apc.global_position
	var before := Vector3.ZERO
	for m in members:
		before += m.global_position
	before /= float(members.size())
	await _seconds(6.0)
	var after := Vector3.ZERO
	for m in members:
		after += m.global_position
	after /= float(members.size())
	_check(_flat_to(after, FLAG) < _flat_to(before, FLAG) - 15.0, "the squad walks on toward the flag (%.0f m closer)" % (_flat_to(before, FLAG) - _flat_to(after, FLAG)))
	_check(apc.crew_count() == 0 and apc.team == Teams.NONE and _flat_to(apc.global_position, apc_stop) < 4.0,
			"the empty APC stays where it was left")
	_check(squad.ride_after > squad.clock, "the squad does not plan another trip at once")


func _test_capacity_and_dead_driver() -> void:
	print("\n-- Capacity: three seats taken, the fourth member walks; the driver dies")
	if not await _setup(4):
		return
	var squad := _usmc_squads()[0]
	var dummies: Array[Node3D] = []
	for seat: int in [2, 3, 4]:
		var d := _crew(Teams.USMC)
		dummies.append(d)
		apc.occupy(d, seat)
	_check(await _wait_riding(squad), "the squad boards a part-full APC")
	var trip := squad.transport
	if trip == null:
		return
	var aboard := 0
	var on_foot: PlayerController = null
	for m in squad.living():
		if m.is_in_vehicle:
			aboard += 1
		else:
			on_foot = m
	_check(aboard == 3 and apc.is_full() and on_foot != null, "three board, the free seats are all taken, one is left on foot")
	_check(trip.boarders().size() == 3, "the trip only counts the three it has seats for")
	var foot_start := on_foot.global_position if on_foot else Vector3.ZERO
	await _seconds(3.0)
	var driver_bot := apc.occupants[ApcController.SEAT_DRIVER] as PlayerController
	_check(driver_bot != null and driver_bot.is_bot, "the driver is a bot")
	var d_before := trip.driver.distance_travelled
	_kill(driver_bot)
	await _ticks(3)
	var new_driver := apc.occupants[ApcController.SEAT_DRIVER] as PlayerController
	_check(new_driver != null and new_driver != driver_bot and new_driver.is_bot and new_driver.is_alive(),
			"a passenger takes over the driver's seat")
	await _seconds(2.0)
	_check(trip.driver != null and trip.driver.distance_travelled > d_before + 5.0, "the APC keeps driving under the new driver")
	_check(trip.phase == BotTransport.Phase.RIDING, "the trip carries on")
	var info := await _follow(trip, 90.0)
	_check(info["done"] as bool and trip.end_reason == "arrived", "it still arrives (%s)" % trip.end_reason)
	_check(on_foot != null and is_instance_valid(on_foot) and on_foot.is_alive() and _flat_to(on_foot.global_position, foot_start) > 20.0,
			"the member left behind walked on")


func _test_wall() -> void:
	print("\n-- A wall across the road")
	if not await _setup(4):
		return
	var squad := _usmc_squads()[0]
	var from := apc.global_position
	var dir := Vector3(FLAG.x - from.x, 0.0, FLAG.z - from.z).normalized()
	var side := Vector3(dir.z, 0.0, -dir.x)
	var mid := from + dir * 100.0
	var wall := _wall(mid, Vector3(50.0, 7.0, 3.0), atan2(-side.z, side.x))
	_check(await _wait_riding(squad), "the squad boards")
	var trip := squad.transport
	if trip == null:
		return
	var closest := INF
	var left := 100 * int(Engine.physics_ticks_per_second)
	var depth_ok := true
	while left > 0 and not trip.is_done():
		var rel := apc.global_position - wall.global_position
		var along := rel.dot(side)
		var across := rel.dot(dir)
		if absf(along) < 25.0 + 2.0:
			closest = minf(closest, absf(across))
		depth_ok = depth_ok and not (absf(along) < 25.0 and absf(across) < 1.5 + 1.0)
		await _ticks(STEP)
		left -= STEP
	_check(trip.is_done() and trip.end_reason == "arrived", "it drives round the wall and arrives (%s)" % trip.end_reason)
	_check(depth_ok, "the hull never enters the wall")
	_check(trip.end_reason == "arrived" and _flat_to(apc.global_position, FLAG) <= 105.0, "it stops near the flag")
	var cleared := false
	var rel_end := apc.global_position - wall.global_position
	cleared = rel_end.dot(dir) > 0.0
	_check(cleared, "it ends up on the far side of the wall")


func _test_contact() -> void:
	print("\n-- Contact on the road: dismount facing it, then fight")
	if not await _setup(4):
		return
	var squad := _usmc_squads()[0]
	var enemy: PlayerController = null
	for bot in director.bots:
		if bot.team == Teams.OPFOR:
			enemy = bot
			break
	var from := apc.global_position
	var dir := Vector3(FLAG.x - from.x, 0.0, FLAG.z - from.z).normalized()
	var side := Vector3(dir.z, 0.0, -dir.x)
	var spot := from + dir * 150.0 + side * 30.0
	_check(await _wait_riding(squad), "the squad boards")
	var trip := squad.transport
	if trip == null or enemy == null:
		return
	_teleport(enemy, Vector3(spot.x, 1.0, spot.z))
	var hc := enemy.find_child("HealthComponent", true, false) as HealthComponent
	var health_before := hc.current_health
	var info := await _follow(trip, 60.0)
	_check(info["done"] as bool and trip.end_reason == "contact", "a known enemy ends the ride (%s)" % trip.end_reason)
	var gap := _flat_to(apc.global_position, enemy.global_position)
	_check(gap <= BotTransport.THREAT_RANGE + 12.0 and gap > 50.0, "the APC stopped %.0f m from the enemy, short of the objective" % gap)
	_check(_flat_to(apc.global_position, FLAG) > 120.0, "well short of the flag (%.0f m)" % _flat_to(apc.global_position, FLAG))
	var members := squad.living()
	_check(_all_out(members) and members.size() == 4, "everyone is out")
	var facing_ok := true
	var shielded := true
	for m in members:
		var look := -m.global_transform.basis.z
		var to_enemy := (enemy.global_position - m.global_position)
		to_enemy.y = 0.0
		facing_ok = facing_ok and look.dot(to_enemy.normalized()) > 0.9
		shielded = shielded and _flat_to(m.global_position, enemy.global_position) >= gap - 1.0
	_check(facing_ok, "they face the threat")
	_check(shielded, "they stand on the far side of the APC from it")
	await _seconds(1.0)
	_check(squad.mode == BotSquad.Mode.CONTACT or squad.mode == BotSquad.Mode.ASSAULT, "the squad goes to fire and manoeuvre (mode %d)" % squad.mode)
	var killed := await _wait_for(func() -> bool: return not enemy.is_alive() or hc.current_health < health_before - 1.0, 40.0)
	_check(killed, "the squad engages the enemy")


func _test_destroyed_and_reboard() -> void:
	print("\n-- The APC is destroyed mid-trip; a respawned bot boards a new one")
	if not await _setup(4):
		return
	var squad := _usmc_squads()[0]
	_check(await _wait_riding(squad), "the squad boards")
	var trip := squad.transport
	if trip == null:
		return
	var members := squad.living()
	await _seconds(4.0)
	var hc := apc.find_child("HealthComponent", true, false) as HealthComponent
	var enemy := _make_actor(Teams.OPFOR)
	hc.take_damage(hc.max_health * 2.0, enemy)
	await _ticks(4)
	_check(trip.is_done() and trip.end_reason == "destroyed", "the trip ends: destroyed (%s)" % trip.end_reason)
	var dead := 0
	for m in members:
		if not m.is_alive():
			dead += 1
	_check(dead == members.size(), "everyone aboard died with it (%d of %d)" % [dead, members.size()])
	_check(squad.transport == null and director.transports.is_empty(), "the squad and director let the trip go")
	var seated := 0
	for m in members:
		if m.is_in_vehicle:
			seated += 1
	_check(seated == 0 and apc.crew_count() == 0, "nobody is left in the wreck")
	# A second APC at the base; the respawned squad should take it
	var fresh := (load(AAV_SCENE) as PackedScene).instantiate() as ApcController
	fresh.name = "SecondAPC"
	map.add_child(fresh)
	fresh.global_position = Vector3(-10.0, 1.5, 36.0)
	squad.ride_after = 0.0
	var again := await _wait_for(func() -> bool: return squad.transport != null and squad.transport.apc == fresh, 40.0)
	_check(again, "the respawned bots plan a trip in the new APC")
	var riding := await _wait_riding(squad)
	_check(riding and fresh.crew_count() >= 2, "and board it (%d aboard)" % fresh.crew_count())
