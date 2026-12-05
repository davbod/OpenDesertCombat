## Headless test for Sprint 4.3 — match sessions: MatchSettings on a direct load and when
## injected, nothing leaking between matches, deploy_on_join, the pause / suicide / restart
## requests, round end, and GameFlow's scene changes (restart, quit to menu, bad map).
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/session_test.gd
## Exits non-zero if any check fails. Helpers live in test_base.gd.

extends "res://tests/test_base.gd"

var player: PlayerController
var match_mgr: MatchManager
var conquest: ConquestManager


func _run() -> void:
	_test_settings_dict()
	await _test_direct_load()
	await _test_injected_settings()
	await _test_nothing_leaks()
	await _test_deploy_on_join()
	await _test_pause()
	await _test_suicide()
	await _test_round_end_and_restart()
	await _test_quit_to_menu()
	await _test_bad_map_path()
	_finish()


## Loads the test map (with `settings`, or the defaults) and picks up its nodes. False (and
## a FAIL) if something is missing.
func _start(settings: MatchSettings = null) -> bool:
	if not _load_map(TEST_DESERT, settings):
		return false
	_bind_map()
	await _ticks(5)
	var ok := player != null and match_mgr != null and conquest != null
	if not ok:
		_fail("test_desert.tscn is missing a required node")
	return ok


func _bind_map() -> void:
	player = _find("Player") as PlayerController
	match_mgr = _find("MatchManager") as MatchManager
	conquest = _find("ConquestManager") as ConquestManager


func _custom_settings() -> MatchSettings:
	var s := MatchSettings.new()
	s.tickets = 120
	s.respawn_time = 2.0
	s.friendly_fire = true
	return s


func _test_settings_dict() -> void:
	print("\n-- MatchSettings to_dict / from_dict")
	var s := _custom_settings()
	s.map_path = TEST_DESERT
	s.allow_pause = false
	s.deploy_on_join = true
	var copy := MatchSettings.from_dict(s.to_dict())
	_check(copy.to_dict() == s.to_dict(), "round trip keeps every field %s" % [copy.to_dict()])
	var bad := MatchSettings.from_dict({"tickets": 99999, "respawn_time": -5, "friendly_fire": "yes", "map_path": 7})
	_check(bad.tickets == MatchSettings.TICKETS_MAX and is_equal_approx(bad.respawn_time, 0.0), "numbers clamped (%d, %.1f)" % [bad.tickets, bad.respawn_time])
	_check(not bad.friendly_fire and bad.map_path.is_empty(), "wrong types keep the defaults")
	_check(MatchSettings.new().time_of_day == MatchSettings.TimeOfDay.DAY, "time_of_day defaults to DAY")
	s.time_of_day = MatchSettings.TimeOfDay.NIGHT
	_check(MatchSettings.from_dict(s.to_dict()).time_of_day == MatchSettings.TimeOfDay.NIGHT, "time_of_day NIGHT survives the round trip")
	_check(MatchSettings.from_dict({"time_of_day": 5}).time_of_day == 1 and MatchSettings.from_dict({"time_of_day": -2}).time_of_day == 0
			and MatchSettings.from_dict({"time_of_day": "night"}).time_of_day == 0, "time_of_day: 5 clamps to 1, -2 to 0, \"night\" is ignored")
	s.bots_per_team = 9
	_check(MatchSettings.from_dict(s.to_dict()).bots_per_team == 9, "bots_per_team survives the round trip")
	_check(MatchSettings.new().bots_per_team == 4, "bots_per_team defaults to 4")
	_check(MatchSettings.from_dict({"bots_per_team": 99}).bots_per_team == 16 and MatchSettings.from_dict({"bots_per_team": -3}).bots_per_team == 0
			and MatchSettings.from_dict({"bots_per_team": "x"}).bots_per_team == 4, "bots_per_team: 99 clamps to 16, -3 to 0, \"x\" is ignored")


func _test_direct_load() -> void:
	print("\n-- Direct load: default settings, player alive (as before 4.3)")
	if not await _start():
		return
	var s := match_mgr.settings
	_check(s != null, "MatchManager creates default settings")
	_check(s.map_path == TEST_DESERT, "map_path filled in from the scene (%s)" % s.map_path)
	_check(s.tickets == 300 and is_equal_approx(s.respawn_time, 10.0) and not s.friendly_fire
			and s.allow_pause and not s.deploy_on_join, "defaults: 300 tickets, 10 s, friendly fire off, pause on, no deploy on join")
	_check(conquest.tickets[Teams.USMC] == 300 and conquest.tickets[Teams.OPFOR] == 300, "both teams start with 300 tickets")
	_check(match_mgr.get_tickets(Teams.OPFOR) == 300, "get_tickets() reads them through MatchManager")
	_check(player.participant != null and player.participant.alive and player.is_alive() and player.visible, "player is alive at the map's Player position")
	_check(match_mgr.get_participants() == [player.participant], "get_participants() lists the player")
	_check(get_first_node_in_group(MatchManager.GROUP) == match_mgr, "MatchManager is in the \"%s\" group" % MatchManager.GROUP)


func _test_injected_settings() -> void:
	print("\n-- Injected settings: 120 tickets, 2 s respawn, friendly fire on")
	var injected := _custom_settings()
	if not await _start(injected):
		return
	_check(match_mgr.settings != injected, "the map got a copy, not the caller's object")
	injected.tickets = 999
	_check(match_mgr.settings.tickets == 120, "changing the caller's object afterwards changes nothing")
	_check(conquest.tickets[Teams.USMC] == 120 and conquest.tickets[Teams.OPFOR] == 120, "both teams start with 120 tickets")
	_check(match_mgr.settings.map_path == TEST_DESERT, "map_path filled in")

	var friend := _make_actor(Teams.USMC)
	var hc := player.health_component
	var hp := hc.current_health
	hc.take_damage(10.0, friend)
	_check(is_equal_approx(hc.current_health, hp - 10.0), "teammate damage applies with friendly fire on")

	var p := player.participant
	hc.take_damage(1000.0, friend)
	_check(not p.alive, "teamkilled")
	_check(is_equal_approx(match_mgr.time_until_spawn(p), 2.0), "respawn timer is 2 s (%.2f)" % match_mgr.time_until_spawn(p))
	var spawn := _find("SpawnUSMC") as SpawnPoint
	var reason := match_mgr.request_spawn(p, Teams.USMC, 0, spawn)
	_check(reason.begins_with("Wait"), "can't deploy before 2 s (\"%s\")" % reason)
	await _seconds(2.1)
	reason = match_mgr.request_spawn(p, Teams.USMC, 0, spawn)
	_check(reason.is_empty() and player.is_alive(), "deploys after 2 s (\"%s\")" % reason)


func _test_nothing_leaks() -> void:
	print("\n-- A second match with the defaults: nothing carries over")
	var old_mgr_id := match_mgr.get_instance_id()
	if not await _start():
		return
	_check(match_mgr.get_instance_id() != old_mgr_id and not is_instance_valid(instance_from_id(old_mgr_id)), "the first map is gone")
	_check(get_nodes_in_group(MatchManager.GROUP).size() == 1, "one MatchManager in the tree")
	_check(not match_mgr.settings.friendly_fire and match_mgr.settings.tickets == 300, "defaults again: friendly fire off, 300 tickets")
	_check(conquest.tickets[Teams.USMC] == 300, "USMC starts with 300 tickets")
	var friend := _make_actor(Teams.USMC)
	var hc := player.health_component
	var hp := hc.current_health
	hc.take_damage(10.0, friend)
	_check(is_equal_approx(hc.current_health, hp), "teammate damage ignored again")
	_check(Teams.is_friendly_fire(friend, player), "Teams.is_friendly_fire() is a pure same-team test")


func _test_deploy_on_join() -> void:
	print("\n-- deploy_on_join: join on the deploy screen")
	var s := MatchSettings.new()
	s.deploy_on_join = true
	if not await _start(s):
		return
	var p := player.participant
	var deploy := _find("DeployScreen") as DeployScreen
	_check(p != null and not p.alive, "participant joins not alive")
	_check(not player.is_alive() and not player.visible and player.collision_shape.disabled, "player hidden and without collision")
	_check(match_mgr.time_until_spawn(p) == 0.0, "no respawn wait at join")
	_check(deploy != null and deploy.is_open() and deploy.mode == DeployScreen.Mode.DEPLOY, "deploy screen open in DEPLOY mode")
	var spawn := _find("SpawnUSMC") as SpawnPoint
	var reason := match_mgr.request_spawn(p, Teams.USMC, 0, spawn)
	_check(reason.is_empty() and player.is_alive() and player.visible, "deploys straight away (\"%s\")" % reason)
	_check(_flat_dist(player, spawn) <= spawn.spread_radius + 0.5, "placed at the USMC base (%.1f m)" % _flat_dist(player, spawn))
	_check(not deploy.is_open(), "deploy screen closed")
	_check(p.deaths == 0 and conquest.tickets[Teams.USMC] == 300, "joining costs no death and no ticket")


func _test_pause() -> void:
	print("\n-- request_pause: single-player pauses; allow_pause = false refuses")
	if not await _start():
		return
	var p := player.participant
	var seen: Array = []
	match_mgr.pause_changed.connect(func(on: bool) -> void: seen.append(on))
	var reason := match_mgr.request_pause(p, true)
	_check(reason.is_empty() and paused and match_mgr.is_paused(), "pauses the tree (\"%s\")" % reason)
	var t := match_mgr.match_time
	await _ticks(10)
	_check(match_mgr.match_time == t, "match_time stands still while paused (%.3f → %.3f)" % [t, match_mgr.match_time])
	reason = match_mgr.request_pause(p, false)
	_check(reason.is_empty() and not paused, "resumes")
	await _ticks(5)
	_check(match_mgr.match_time > t, "match_time runs again")
	_check(seen == [true, false], "pause_changed(true), then (false) %s" % [seen])
	_check(match_mgr.request_pause(null, true) == "Not in the match", "a stranger can't pause")

	var s := MatchSettings.new()
	s.allow_pause = false
	if not await _start(s):
		return
	reason = match_mgr.request_pause(player.participant, true)
	_check(reason == "Pausing is off in this match" and not paused, "allow_pause = false refuses (\"%s\")" % reason)
	_check(match_mgr.request_pause(player.participant, false).is_empty(), "resuming is always allowed")


func _test_suicide() -> void:
	print("\n-- request_suicide: a death with no killer")
	if not await _start():
		return
	var p := player.participant
	var deaths_seen: Array = []
	match_mgr.participant_died.connect(func(v: Participant, k: Participant) -> void: deaths_seen.append([v, k]))
	var tickets_before := match_mgr.get_tickets(Teams.USMC)
	var reason := match_mgr.request_suicide(p)
	_check(reason.is_empty(), "suicide accepted (\"%s\")" % reason)
	_check(not p.alive and not player.is_alive() and p.deaths == 1, "dead, deaths = 1")
	_check(match_mgr.get_tickets(Teams.USMC) == tickets_before - 1, "USMC lost one ticket (%d → %d)" % [tickets_before, match_mgr.get_tickets(Teams.USMC)])
	_check(deaths_seen.size() == 1 and deaths_seen[0] == [p, null], "participant_died(victim, null): no killer")
	_check(p.score == 0, "no score change")
	reason = match_mgr.request_suicide(p)
	_check(reason == "Not deployed", "dead: \"%s\"" % reason)
	_check(match_mgr.request_suicide(null) == "Not in the match", "a stranger: \"Not in the match\"")


func _test_round_end_and_restart() -> void:
	print("\n-- Round end, then restart with the same settings")
	var injected := _custom_settings()
	if not await _start(injected):
		return
	var p := player.participant
	var reason := match_mgr.request_restart(p)
	_check(reason == "Round still running", "restart refused while the round runs (\"%s\")" % reason)
	var winners: Array = []
	match_mgr.round_ended.connect(func(t: int) -> void: winners.append(t))
	conquest.tickets[Teams.OPFOR] = 1
	conquest.on_player_killed(Teams.OPFOR)
	_check(winners == [Teams.USMC], "round_ended(USMC) emitted %s" % [winners])
	_check(match_mgr.round_over and match_mgr.winning_team == Teams.USMC, "round_over, winning_team = USMC")
	_check(is_equal_approx(match_mgr.round_end_time, match_mgr.match_time), "round_end_time recorded")
	reason = match_mgr.request_suicide(p)
	_check(reason == "Round over", "suicide after the round: \"%s\"" % reason)
	player.health_component.take_damage(1000.0, _make_actor(Teams.OPFOR))
	reason = match_mgr.request_spawn(p, Teams.USMC, 0, _find("SpawnUSMC") as SpawnPoint)
	_check(reason == "Round over", "spawn after the round: \"%s\"" % reason)

	var old_map := map
	match_mgr.request_pause(p, true)
	reason = match_mgr.request_restart(p)
	_check(reason.is_empty(), "restart accepted after the round (\"%s\")" % reason)
	var new_map := await _await_scene_change()
	_check(new_map != null and new_map != old_map and new_map.scene_file_path == TEST_DESERT, "a fresh test map is the current scene")
	_bind_map()
	await _ticks(5)
	_check(not paused, "the tree is not paused")
	_check(match_mgr != null and not match_mgr.round_over, "the new round is running")
	_check(match_mgr != null and match_mgr.settings.tickets == 120 and is_equal_approx(match_mgr.settings.respawn_time, 2.0)
			and match_mgr.settings.friendly_fire, "settings kept: 120 tickets, 2 s, friendly fire on")
	_check(conquest != null and conquest.tickets[Teams.USMC] == 120, "USMC starts with 120 tickets again")
	_check(get_nodes_in_group(MatchManager.GROUP).size() == 1, "only the new map's MatchManager is left")


func _test_quit_to_menu() -> void:
	print("\n-- quit_to_menu: back to the main menu, unpaused")
	if not await _start():
		return
	match_mgr.request_pause(player.participant, true)
	_check(paused, "paused before quitting")
	game_flow.quit_to_menu()
	var menu := await _await_scene_change()
	_check(menu is MainMenu, "the main menu is the current scene (%s)" % menu)
	_check(not paused, "the tree is not paused")
	_check(get_nodes_in_group(MatchManager.GROUP).is_empty(), "no MatchManager left")


func _test_bad_map_path() -> void:
	print("\n-- start_match with a bad map path")
	var before := current_scene
	var s := MatchSettings.new()
	s.map_path = "res://scenes/maps/no_such_map.tscn"
	var err := game_flow.start_match(s)
	_check(err == ERR_FILE_NOT_FOUND, "returns ERR_FILE_NOT_FOUND (%s)" % error_string(err))
	await _frames(5)
	_check(current_scene == before, "the current scene is unchanged")
	_check(game_flow.start_match(null) == ERR_FILE_NOT_FOUND, "null settings: ERR_FILE_NOT_FOUND")
