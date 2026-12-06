## Headless test for flag resupply (phase 1): a soldier standing in an owned, uncontested flag
## zone refills their weapons after MatchSettings.resupply_time, and the timer resets on leaving,
## contest, losing the flag, dying, or taking a vehicle.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/resupply_test.gd
## Exits non-zero if any check fails. Shared helpers live in test_base.gd.

extends "res://tests/test_base.gd"

const RANGE_POS := Vector3(-300, 1, 200)  ## Empty desert, far from every flag
const RESUPPLY_SECONDS := 0.5

var player: PlayerController
var match_mgr: MatchManager
var alpha: CapturePoint
var bravo: CapturePoint
var base_usmc: CapturePoint
var base_opfor: CapturePoint
var tank: Node3D
var tracker: ResupplyTracker
var resets: Array[StringName] = []
var completions: int = 0


func _run() -> void:
	if not _load_map(TEST_DESERT):
		_finish()
		return
	player = _find("Player") as PlayerController
	if player:
		player.active_kit_id = Kits.ENGINEER  # Only the Engineer carries a launcher
		player.weapons.setup(player.get_loadout())
	match_mgr = _find("MatchManager") as MatchManager
	alpha = _find("CapturePointAlpha") as CapturePoint
	bravo = _find("CapturePointBravo") as CapturePoint
	base_usmc = _find("BaseUSMC") as CapturePoint
	base_opfor = _find("BaseOPFOR") as CapturePoint
	tank = _find("Tank") as Node3D
	if not (player and match_mgr and alpha and bravo and base_usmc and base_opfor and tank):
		_fail("test_desert.tscn is missing a required node")
		_finish()
		return
	tracker = player.resupply
	if not tracker:
		_fail("player has no resupply tracker")
		_finish()
		return
	tracker.reset.connect(func(reason: StringName) -> void: resets.append(reason))
	tracker.completed.connect(func() -> void: completions += 1)
	# Flags must not change hands while the soldier stands in them
	alpha.capture_time = 100000.0
	bravo.capture_time = 100000.0
	match_mgr.settings.resupply_time = RESUPPLY_SECONDS
	_own(alpha, Teams.USMC)
	await _ticks(10)

	await _test_idle_outside()
	await _test_start_and_progress()
	await _test_completion()
	await _test_partial_loadout()
	await _test_leaving()
	await _test_wrong_owner()
	await _test_contest()
	await _test_flag_flip()
	await _test_death_and_respawn()
	await _test_bases()
	await _test_vehicle()
	await _test_setting()
	_finish()


func _own(flag: CapturePoint, team: int) -> void:
	flag.owning_team = team
	flag.capture_progress = 1.0 if team == Teams.USMC else (-1.0 if team == Teams.OPFOR else 0.0)


func _enter(flag: CapturePoint) -> void:
	player.weapons.setup(player.get_loadout())
	_teleport(player, flag.global_position + Vector3(0, 1.0, 0))
	await _ticks(3)


func _leave() -> void:
	_teleport(player, RANGE_POS)
	await _ticks(5)


func _test_idle_outside() -> void:
	print("\n-- Outside any flag zone")
	await _leave()
	await _ticks(30)
	_check(tracker.state == ResupplyTracker.IDLE and is_zero_approx(tracker.get_progress()), "idle outside any flag zone")
	_check(tracker.get_flag() == null, "no flag is in use")


func _test_start_and_progress() -> void:
	print("\n-- Owned flag zone starts a resupply")
	var started := [0]
	var on_started := func() -> void: started[0] += 1
	tracker.started.connect(on_started)
	await _enter(alpha)
	await _ticks(10)
	var early := tracker.get_progress()
	_check(tracker.state == ResupplyTracker.RESUPPLYING, "owned flag zone starts RESUPPLYING (%s)" % tracker.state)
	_check(started[0] == 1, "started is emitted once")
	_check(tracker.get_flag() == alpha, "get_flag is the flag in use")
	await _ticks(5)
	_check(tracker.get_progress() > early and tracker.get_progress() < 1.0, "progress rises (%.2f then %.2f)" % [early, tracker.get_progress()])
	tracker.started.disconnect(on_started)
	await _leave()


func _test_completion() -> void:
	print("\n-- Completing refills to the loadout")
	var loadout := player.get_loadout()
	var w := player.weapons
	w.setup(loadout)
	w.states[0].in_mag = 3
	w.states[0].reserve = 40
	w.states[1].in_mag = 0
	w.states[1].reserve = 1
	var before := completions
	_teleport(player, alpha.global_position + Vector3(0, 1.0, 0))
	await _seconds(RESUPPLY_SECONDS + 0.4)
	_check(completions == before + 1, "completed is emitted once")
	_check(tracker.state == ResupplyTracker.RESUPPLIED and is_equal_approx(tracker.get_progress(), 1.0), "state is RESUPPLIED")
	_check(w.states[0].in_mag == loadout[0].mag_size and w.states[0].reserve == loadout[0].reserve_start, "rifle refilled to %d / %d" % [w.states[0].in_mag, w.states[0].reserve])
	_check(w.states[1].in_mag == loadout[1].mag_size and w.states[1].reserve == loadout[1].reserve_start, "launcher refilled to %d / %d" % [w.states[1].in_mag, w.states[1].reserve])
	# Staying put neither loops nor overfills
	await _seconds(RESUPPLY_SECONDS * 2.0)
	_check(completions == before + 1 and tracker.state == ResupplyTracker.RESUPPLIED, "staying in the zone does not resupply again")
	_check(w.states[0].total_rounds() <= w.states[0].loadout_total() and w.states[1].total_rounds() <= w.states[1].loadout_total(), "never above the loadout")
	await _leave()


func _test_partial_loadout() -> void:
	print("\n-- A partial loadout tops up")
	var w := player.weapons
	w.setup(player.get_loadout())
	w.states[0].in_mag = 5
	w.states[0].reserve = 20
	w.states[1].in_mag = 0
	w.states[1].reserve = 0
	_teleport(player, alpha.global_position + Vector3(0, 1.0, 0))
	await _seconds(RESUPPLY_SECONDS + 0.4)
	_check(w.states[0].in_mag == 30 and w.states[0].reserve == 150, "5 / 20 rifle tops up to 30 / 150 (%d / %d)" % [w.states[0].in_mag, w.states[0].reserve])
	_check(w.states[1].in_mag == 1 and w.states[1].reserve == 3, "0 / 0 launcher tops up to 1 / 3 (%d / %d)" % [w.states[1].in_mag, w.states[1].reserve])
	await _leave()


func _test_leaving() -> void:
	print("\n-- Leaving the zone")
	resets.clear()
	var w := player.weapons
	await _enter(alpha)
	w.states[0].in_mag = 4
	await _ticks(12)
	_check(tracker.state == ResupplyTracker.RESUPPLYING, "resupply is running")
	await _leave()
	_check(tracker.state == ResupplyTracker.IDLE and is_zero_approx(tracker.elapsed), "leaving the zone resets the timer")
	_check(resets.has(&"left"), "reset reason is left %s" % [resets])
	await _seconds(RESUPPLY_SECONDS + 0.3)
	_check(w.states[0].in_mag == 4, "no rounds were given")


func _test_wrong_owner() -> void:
	print("\n-- Enemy-owned and neutral flags")
	var w := player.weapons
	_own(bravo, Teams.OPFOR)
	await _enter(bravo)
	w.states[0].in_mag = 4
	await _seconds(RESUPPLY_SECONDS + 0.4)
	_check(tracker.state == ResupplyTracker.IDLE and w.states[0].in_mag == 4, "an enemy-owned flag does nothing")
	await _leave()
	_own(bravo, Teams.NONE)
	await _enter(bravo)
	w.states[0].in_mag = 4
	await _seconds(RESUPPLY_SECONDS + 0.4)
	_check(tracker.state == ResupplyTracker.IDLE and w.states[0].in_mag == 4, "a neutral flag does nothing")
	await _leave()


func _test_contest() -> void:
	print("\n-- Contest")
	resets.clear()
	await _enter(alpha)
	await _ticks(10)
	_check(tracker.state == ResupplyTracker.RESUPPLYING, "resupply is running before the contest")
	var intruder := _make_contester(Teams.OPFOR, alpha.global_position + Vector3(6, 1.0, 0))
	await _ticks(10)
	_check(tracker.state == ResupplyTracker.IDLE and is_zero_approx(tracker.elapsed), "an enemy body in the zone resets the timer")
	_check(resets.has(&"contested"), "reset reason is contested %s" % [resets])
	player.weapons.states[0].in_mag = 4
	await _seconds(RESUPPLY_SECONDS + 0.4)
	_check(tracker.state == ResupplyTracker.IDLE and player.weapons.states[0].in_mag == 4, "no resupply while contested")
	intruder.queue_free()
	await _ticks(10)
	_check(tracker.state == ResupplyTracker.RESUPPLYING, "resupply starts again once the enemy is gone")
	await _leave()


func _test_flag_flip() -> void:
	print("\n-- Flag lost mid-timer")
	resets.clear()
	_own(alpha, Teams.USMC)
	await _enter(alpha)
	await _ticks(10)
	_check(tracker.state == ResupplyTracker.RESUPPLYING, "resupply is running before the flip")
	_own(alpha, Teams.OPFOR)
	await _ticks(5)
	_check(tracker.state == ResupplyTracker.IDLE and is_zero_approx(tracker.elapsed), "flag flipping to the enemy resets the timer")
	_check(resets.has(&"lost"), "reset reason is lost %s" % [resets])
	await _leave()
	_own(alpha, Teams.USMC)


func _test_death_and_respawn() -> void:
	print("\n-- Dying and respawning")
	resets.clear()
	var enemy := _make_actor(Teams.OPFOR)
	await _enter(alpha)
	await _ticks(10)
	_check(tracker.state == ResupplyTracker.RESUPPLYING, "resupply is running before death")
	player.weapons.states[0].in_mag = 6
	player.health_component.take_damage(1000.0, enemy)
	await _ticks(5)
	_check(not player.is_alive(), "player is dead")
	_check(tracker.state == ResupplyTracker.IDLE and is_zero_approx(tracker.elapsed), "dying resets the timer")
	_check(resets.has(&"died"), "reset reason is died %s" % [resets])
	var rounds := player.weapons.states[0].in_mag
	await _seconds(RESUPPLY_SECONDS + 0.4)
	_check(tracker.state == ResupplyTracker.IDLE and player.weapons.states[0].in_mag == rounds, "a dead body inside the zone accrues no time")
	player.spawn_at(Transform3D(Basis(), RANGE_POS), Teams.USMC, Kits.ENGINEER)
	await _ticks(5)
	var loadout := player.get_loadout()
	_check(player.is_alive() and tracker.state == ResupplyTracker.IDLE, "respawn starts with an idle tracker")
	_check(resets.has(&"respawned"), "respawn emits reset (respawned)")
	_check(player.weapons.states[0].in_mag == loadout[0].mag_size and player.weapons.states[0].reserve == loadout[0].reserve_start, "respawn gives the full rifle loadout")
	_check(player.weapons.states[1].in_mag == loadout[1].mag_size and player.weapons.states[1].reserve == loadout[1].reserve_start, "respawn gives the full launcher loadout")
	enemy.queue_free()


func _test_bases() -> void:
	print("\n-- Main bases")
	_check(not base_usmc.capturable and not base_opfor.capturable, "both bases are not capturable")
	var w := player.weapons
	await _enter(base_usmc)
	w.states[0].in_mag = 2
	w.states[1].in_mag = 0
	await _seconds(RESUPPLY_SECONDS + 0.4)
	_check(tracker.state == ResupplyTracker.RESUPPLIED and w.states[0].in_mag == 30 and w.states[1].in_mag == 1, "the USMC base resupplies USMC")
	await _leave()
	await _enter(base_opfor)
	w.states[0].in_mag = 2
	await _seconds(RESUPPLY_SECONDS + 0.4)
	_check(tracker.state == ResupplyTracker.IDLE and w.states[0].in_mag == 2, "the OPFOR base does nothing for USMC")
	await _leave()
	player.set_team(Teams.OPFOR)
	player.participant.team = Teams.OPFOR
	await _enter(base_opfor)
	w.states[0].in_mag = 2
	await _seconds(RESUPPLY_SECONDS + 0.4)
	_check(tracker.state == ResupplyTracker.RESUPPLIED and w.states[0].in_mag == 30, "the OPFOR base resupplies OPFOR")
	await _leave()
	player.set_team(Teams.USMC)
	player.participant.team = Teams.USMC


func _test_vehicle() -> void:
	print("\n-- In a vehicle")
	resets.clear()
	await _enter(alpha)
	await _ticks(10)
	_check(tracker.state == ResupplyTracker.RESUPPLYING, "resupply is running on foot")
	player._enter_vehicle(tank)
	await _ticks(5)
	_check(tracker.state == ResupplyTracker.IDLE and resets.has(&"left"), "boarding a vehicle resets the timer")
	player.weapons.states[0].in_mag = 4
	await _seconds(RESUPPLY_SECONDS + 0.4)
	_check(tracker.state == ResupplyTracker.IDLE and player.weapons.states[0].in_mag == 4, "a soldier in a vehicle does not resupply")
	player._exit_vehicle()
	await _leave()


func _test_setting() -> void:
	print("\n-- resupply_time setting")
	match_mgr.settings.resupply_time = 1.5
	await _enter(alpha)
	await _ticks(3)
	_check(is_equal_approx(tracker.duration, 1.5), "duration follows resupply_time (%.2f)" % tracker.duration)
	await _seconds(1.0)
	_check(tracker.state == ResupplyTracker.RESUPPLYING, "still resupplying after 1.0 s of 1.5 s")
	await _seconds(0.8)
	_check(tracker.state == ResupplyTracker.RESUPPLIED, "complete after 1.5 s")
	var s := MatchSettings.from_dict({"resupply_time": 5})
	_check(is_equal_approx(s.resupply_time, 5.0) and is_equal_approx(MatchSettings.new().resupply_time, 10.0), "setting round-trips; default is 10 s")
	await _leave()
