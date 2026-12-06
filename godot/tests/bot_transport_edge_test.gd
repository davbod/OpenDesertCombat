## Headless test for bot APC transport, part 2 (see bot_transport_test.gd, whose helpers it uses):
## no stuck-forever (the time cap, and a hull walled in), two squads and one APC, a person in the
## APC (before, as a passenger, taking the driver's seat), the round end, and no leaks.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/bot_transport_edge_test.gd

extends "res://tests/bot_transport_test.gd"


func _run() -> void:
	seed(5152)
	await _test_time_cap_and_walled_in()
	await _test_retask()
	await _test_two_squads()
	await _test_people()
	await _test_round_end()
	await _test_no_leaks()
	BotDirector.enabled = false
	_finish()


func _test_time_cap_and_walled_in() -> void:
	print("\n-- No stuck-forever: the time cap, and a hull walled in")
	if not await _setup(4):
		return
	var squad := _usmc_squads()[0]
	director.trip_time_scale = 0.1
	_check(await _wait_riding(squad), "the squad boards (cap scale 0.1)")
	var trip := squad.transport
	if trip == null:
		return
	var cap := trip.driver.time_cap
	_check(cap > 5.0 and cap < 15.0, "the travel-time cap is %.1f s" % cap)
	var members := squad.living()
	var info := await _follow(trip, 30.0)
	_check(info["done"] as bool and trip.end_reason == "time", "the cap ends the trip: %s" % trip.end_reason)
	_check((info["time"] as float) <= cap + 0.5, "within the cap (%.1f s of %.1f s)" % [info["time"] as float, cap])
	_check(_all_out(members), "everyone is put down where the APC stopped")
	_check(_flat_to(apc.global_position, FLAG) > BotTransport.STOP_MAX, "short of the stop distance, as the cap has it")

	print("\n-- A hull walled in gives up after reversing and turning")
	if not await _setup(4):
		return
	squad = _usmc_squads()[0]
	_check(await _wait_riding(squad), "the squad boards")
	trip = squad.transport
	if trip == null:
		return
	members = squad.living()
	trip.driver.max_unsticks = 3  # Gives up sooner: the headless loop runs in real time
	var centre := apc.global_position
	for offset: Vector3 in [Vector3(0, 0, 14), Vector3(0, 0, -14), Vector3(14, 0, 0), Vector3(-14, 0, 0)]:
		var along_x := absf(offset.x) > 0.0
		_wall(centre + offset, Vector3(3.0, 6.0, 30.0) if along_x else Vector3(30.0, 6.0, 3.0))
	var walled := await _follow(trip, 90.0)
	_check(walled["done"] as bool, "the trip ends (%s, %d reversals)" % [trip.end_reason, walled["max_unsticks"] as int])
	_check(trip.end_reason == "stuck" or trip.end_reason == "time", "by giving up, not by luck: %s" % trip.end_reason)
	_check((walled["max_unsticks"] as int) >= 2, "it tried reversing and turning (%d times)" % (walled["max_unsticks"] as int))
	_check(_all_out(members), "everyone is out")
	var inside := true
	for m in members:
		inside = inside and absf(m.global_position.x - centre.x) < 15.0 and absf(m.global_position.z - centre.z) < 15.0
	_check(inside, "and no one was put through a wall")
	_check(squad.transport == null, "the squad is free to act")


func _test_retask() -> void:
	print("\n-- A re-tasked squad: the APC follows the new objective")
	if not await _setup(4):
		return
	var squad := _usmc_squads()[0]
	_check(await _wait_riding(squad), "the squad boards")
	var trip := squad.transport
	if trip == null:
		return
	var old_goal := trip.objective
	squad.objective = old_goal + Vector3(8.0, 0.0, 0.0)
	trip._follow_objective()
	_check(trip.objective == old_goal, "a shift of 8 m is ignored")
	var new_goal := old_goal + Vector3(120.0, 0.0, 60.0)
	squad.objective = new_goal
	trip._follow_objective()
	_check(trip.objective == new_goal, "a shift of 130 m moves the trip's objective")
	_check(trip.driver.goal == new_goal, "and the driver's goal")
	director.transport_enabled = false  # Ends the trip, everyone out


func _test_two_squads() -> void:
	print("\n-- Two squads, one APC")
	if not await _setup(8):
		return
	var squads := _usmc_squads()
	_check(squads.size() == 2, "two USMC squads")
	if squads.size() != 2:
		return
	_check(await _wait_for(func() -> bool: return squads[0].transport != null or squads[1].transport != null, 30.0), "one squad plans a trip")
	var first := squads[0] if squads[0].transport != null else squads[1]
	var second := squads[1] if first == squads[0] else squads[0]
	_check(director.transports.size() == 1, "exactly one trip")
	await _seconds(6.0)
	_check(second.transport == null, "the other squad does not get the same APC")
	var second_aboard := 0
	for m in second.living():
		if m.is_in_vehicle:
			second_aboard += 1
	_check(second_aboard == 0, "none of the other squad is aboard")
	var first_aboard := 0
	for m in first.living():
		if m.is_in_vehicle:
			first_aboard += 1
	_check(first_aboard >= 2 and apc.crew_count() == first_aboard, "the first squad rides (%d aboard)" % first_aboard)
	_check(director.transports.size() == 1 and director.transports[0].apc == apc, "the claim is on the one APC")
	var distance_before := Vector3.ZERO
	for m in second.living():
		distance_before += m.global_position
	await _seconds(4.0)
	var distance_after := Vector3.ZERO
	for m in second.living():
		distance_after += m.global_position
	_check(_flat_to(distance_after, distance_before) > 10.0, "the other squad walks")


func _test_people() -> void:
	print("\n-- A person in the APC: before, as passenger, as driver")
	if not await _setup(4):
		return
	var squad := _usmc_squads()[0]
	# Before: a person aboard (driver's seat) means no trip
	player.spawn_at(Transform3D(Basis(), apc.global_position + Vector3(6, 1, 0)), Teams.USMC, 0)
	_check(player.board_vehicle(apc) and apc.occupants[ApcController.SEAT_DRIVER] == player, "a person takes the driver's seat")
	await _seconds(5.0)
	_check(squad.transport == null and director.transports.is_empty(), "no trip is planned for an APC a person drives")
	var aboard := 0
	for m in squad.living():
		if m.is_in_vehicle:
			aboard += 1
	_check(aboard == 0 and apc.crew_count() == 1, "no bot boards it")
	# Meanwhile the squad walked on towards the flag. A trip is only planned while the leader is
	# more than BotTransport.FAR_OBJECTIVE from the objective, and the director looks once a
	# second (BotDirector.PLAN_INTERVAL). After five seconds of walking the leader was only a few
	# metres beyond that line, so it could cross it before the director's next look: no trip, and
	# this check failed now and then (once in CI). Bring the squad back beside the APC first, so
	# its objective is far again with room to spare.
	var slot := 0
	for m in squad.living():
		m.global_position = apc.global_position + Vector3(-10.0 - 3.0 * slot, 1.0, 4.0)
		m.velocity = Vector3.ZERO
		slot += 1
	await _ticks(2)
	var lead := squad.leader()
	var margin: float = _flat_to(lead.global_position, squad.objective) - BotTransport.FAR_OBJECTIVE if lead != null else 0.0
	_check(margin > 20.0, "the squad starts well beyond the far-objective line (%.0f m)" % margin)
	player.dismount_to(apc.global_position + Vector3(7, 0.5, 0), 0.0)
	_check(await _wait_riding(squad), "once the person is out the squad rides")
	var trip := squad.transport
	if trip == null:
		return
	# As a passenger: the first free seat after the driver's is the gunner's
	_check(player.board_vehicle(apc) and player.current_seat != ApcController.SEAT_DRIVER, "a person boards a seat that is not the driver's (%d)" % player.current_seat)
	_check(ApcController.is_human(apc.occupants[player.current_seat]) and not ApcController.is_human(apc.occupants[ApcController.SEAT_DRIVER]),
			"the bot keeps the driver's seat")
	var info := await _follow(trip, 90.0)
	_check(info["done"] as bool and trip.end_reason == "arrived", "the trip still ends on arrival (%s)" % trip.end_reason)
	_check(player.is_in_vehicle and apc.occupants[player.current_seat] == player, "only the bots got out: the person is still aboard")
	_check(_flat_to(apc.global_position, FLAG) < 105.0, "the bot drove the person to the flag area")
	player.dismount_to(apc.global_position + Vector3(7, 0.5, 0), 0.0)

	print("\n-- A person takes the driver's seat of a bot-driven trip")
	if not await _setup(4):
		return
	squad = _usmc_squads()[0]
	_check(await _wait_riding(squad), "the squad boards")
	trip = squad.transport
	if trip == null:
		return
	var driver_bot := apc.occupants[ApcController.SEAT_DRIVER] as PlayerController
	var others: Array[PlayerController] = []
	for m in squad.living():
		if m != driver_bot:
			others.append(m)
	player.spawn_at(Transform3D(Basis(), apc.global_position + Vector3(6, 1, 0)), Teams.USMC, 0)
	_kill(driver_bot)
	var took := player.board_vehicle(apc)  # Same frame: the seat is free before the transport can refill it
	_check(took and apc.occupants[ApcController.SEAT_DRIVER] == player, "a person gets the driver's seat the bot left")
	await _ticks(3)
	_check(trip.phase == BotTransport.Phase.HUMAN_RIDE, "the trip hands over: the bots ride as passengers")
	_check(apc.occupants[ApcController.SEAT_DRIVER] == player and others[0].is_in_vehicle, "no bot takes the seat back from the person")
	var stayed := true
	for b in others:
		stayed = stayed and b.is_in_vehicle
	_check(stayed, "the other bots stay in their seats while it moves")
	var out := await _wait_for(func() -> bool: return trip.is_done(), 20.0)
	_check(out and trip.end_reason == "stopped", "the parked APC lets the bots out (%s)" % trip.end_reason)
	_check(_all_out(others), "they are out and alive")
	_check(apc.occupants[ApcController.SEAT_DRIVER] == player, "the person is still the driver")


func _test_round_end() -> void:
	print("\n-- Round end")
	if not await _setup(4):
		return
	var squad := _usmc_squads()[0]
	_check(await _wait_riding(squad), "the squad boards")
	var members := squad.living()
	mm.round_over = true
	await _ticks(3)
	_check(director.transports.is_empty() and squad.transport == null, "the trip is dropped")
	_check(_all_out(members) and apc.crew_count() == 0, "everyone is out of the APC")
	await _seconds(2.0)
	_check(director.transports.is_empty(), "no new trip once the round is over")


func _test_no_leaks() -> void:
	print("\n-- No leaks: planning and ending trips repeatedly")
	if not await _setup(4):
		return
	var squad := _usmc_squads()[0]
	await _wait_for(func() -> bool: return squad.living().size() == 4, 15.0)
	director.transport_enabled = false
	await _ticks(10)
	var scene := load(LAV_SCENE) as PackedScene
	var objects_before := Performance.get_monitor(Performance.OBJECT_COUNT)
	var nodes_before := Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	for i in range(6):
		var vehicle := scene.instantiate() as ApcController
		map.add_child(vehicle)
		vehicle.global_position = squad.leader().global_position + Vector3(10.0, 1.5, 0.0)
		await _ticks(2)
		var boarders: Array = []
		for m in squad.living():
			boarders.append(m)
		var t := BotTransport.new(squad, vehicle, boarders, FLAG)
		squad.transport = t
		for m in squad.living():
			_teleport(m, vehicle.global_position + Vector3(2.0, 0.5, 0.0))
		for k in range(6):
			t.tick(1.0 / 60.0)  # The director's transports are off here: tick it by hand
			await _ticks(1)
		if i == 0:
			_check(t.riders().size() >= 2, "the first trip boards (%d aboard)" % t.riders().size())
		t.end_round()
		squad.transport = null
		t = null
		vehicle.free()
		await _ticks(2)
	await _ticks(5)
	var nodes_after := Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	var objects_after := Performance.get_monitor(Performance.OBJECT_COUNT)
	var orphans := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	print("  INFO  nodes %d -> %d, objects %d -> %d, orphans %d" % [nodes_before, nodes_after, objects_before, objects_after, orphans])
	_check(nodes_after - nodes_before < 12, "no nodes are left behind (%d extra)" % (nodes_after - nodes_before))
	_check(objects_after - objects_before < 80, "no objects pile up (%d extra)" % (objects_after - objects_before))
	_check(orphans < 4, "no orphan nodes (%d)" % orphans)
	_check(director.transports.is_empty(), "the director holds no trips")
