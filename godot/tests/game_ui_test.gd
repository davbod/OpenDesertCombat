## Headless test for Sprint 4.3 — GameUI, the in-match screen coordinator: Esc and Tab, what
## pauses, mouse capture and the soldier's input gate, death → deploy, Suicide, Change team /
## kit (CHANGE mode), the round-end screen, and the whole loop through the menus: Restart,
## Quit to menu, main menu Play → deploy on join → Back to menu. Uses the screens' public APIs
## and signals only.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/game_ui_test.gd
## Exits non-zero if any check fails. Helpers live in test_base.gd.

extends "res://tests/test_base.gd"

var ui: GameUI
var player: PlayerController
var match_mgr: MatchManager
var conquest: ConquestManager
var deploy: DeployScreen
var pause_menu: PauseMenu
var scoreboard: Scoreboard
var round_end: RoundEndScreen
var spawn_usmc: SpawnPoint
var spawn_opfor: SpawnPoint


func _run() -> void:
	if not _load_map(TEST_DESERT):
		_finish()
		return
	ui = _find("GameUI") as GameUI
	player = _find("Player") as PlayerController
	match_mgr = _find("MatchManager") as MatchManager
	conquest = _find("ConquestManager") as ConquestManager
	deploy = _find("DeployScreen") as DeployScreen
	pause_menu = _find("PauseMenu") as PauseMenu
	scoreboard = _find("Scoreboard") as Scoreboard
	round_end = _find("RoundEndScreen") as RoundEndScreen
	spawn_usmc = _find("SpawnUSMC") as SpawnPoint
	spawn_opfor = _find("SpawnOPFOR") as SpawnPoint
	if not (ui and player and match_mgr and conquest and deploy and pause_menu and scoreboard and round_end
			and spawn_usmc and spawn_opfor and _find("GameHUD")):
		_fail("test_desert.tscn is missing a required node")
		_finish()
		return
	match_mgr.settings.respawn_time = 0.2
	await _ticks(5)

	_test_start_state()
	_test_controller_bindings()
	await _test_esc_pauses()
	await _test_tab_scoreboard()
	await _test_death_opens_deploy()
	await _test_suicide()
	await _test_change_team_kit()
	await _test_round_end()
	await _test_menu_loop()
	await _test_pause_off()
	_finish()


## Godot's built-in ui_accept / ui_cancel have no gamepad buttons; project.godot adds them.
func _test_controller_bindings() -> void:
	print("\n-- A controller can press, go back, pause and hold the scoreboard")
	var bindings := {
		&"ui_accept": JOY_BUTTON_A, &"ui_cancel": JOY_BUTTON_B,
		&"menu": JOY_BUTTON_START, &"scoreboard": JOY_BUTTON_BACK,
	}
	for action: StringName in bindings:
		var ev := InputEventJoypadButton.new()
		ev.device = 0
		ev.button_index = bindings[action]
		ev.pressed = true
		_check(ev.is_action_pressed(action), "%s: gamepad button %d on the first pad" % [action, bindings[action]])
	var keys := {&"ui_accept": KEY_ENTER, &"ui_cancel": KEY_ESCAPE, &"menu": KEY_ESCAPE, &"scoreboard": KEY_TAB}
	for action: StringName in keys:
		var key := InputEventKey.new()
		key.keycode = keys[action]
		key.physical_keycode = keys[action]
		key.pressed = true
		_check(key.is_action_pressed(action), "%s: keyboard %s still bound" % [action, OS.get_keycode_string(keys[action])])


## Esc: a press and a release, as a key would send them.
func _press_esc() -> void:
	_send_action(&"menu", true)
	_send_action(&"menu", false)
	await _frames(1)


func _deploy_now() -> void:
	await _seconds(match_mgr.settings.respawn_time + 0.1)
	deploy.confirm()
	await _ticks(2)


func _test_start_state() -> void:
	print("\n-- A direct load starts in play")
	_check(ui.participant == player.participant and ui.participant.is_local, "GameUI is bound to the local participant")
	_check(ui.is_in_group(GameUI.GROUP) and ui.process_mode == Node.PROCESS_MODE_ALWAYS, "GameUI is in the \"%s\" group and always processes" % GameUI.GROUP)
	_check(not deploy.is_open() and not pause_menu.is_open() and not scoreboard.is_open() and not round_end.is_open(), "no screen open")
	_check(ui.wants_mouse_captured() and not ui.wants_pause(), "wants the mouse captured, no pause")
	_check(player.input_enabled, "soldier input enabled")
	var layers := {}
	for screen: Control in [deploy, scoreboard, pause_menu, round_end]:
		layers[str(screen.name)] = (screen.get_parent() as CanvasLayer).layer
	_check(layers == {"DeployScreen": 10, "Scoreboard": 20, "PauseMenu": 30, "RoundEndScreen": 40}, "screen layers 10/20/30/40 %s" % layers)


func _test_esc_pauses() -> void:
	print("\n-- Esc opens the pause menu and pauses; Esc again closes it")
	await _press_esc()
	_check(pause_menu.is_open(), "Esc opened the pause menu")
	_check(paused and match_mgr.is_paused(), "the tree is paused")
	_check(not ui.wants_mouse_captured() and not player.input_enabled, "mouse released, soldier input off")
	var t := match_mgr.match_time
	await _ticks(5)
	_check(match_mgr.match_time == t, "match time stands still")
	await _press_esc()
	_check(not pause_menu.is_open() and not paused, "Esc closed it and resumed")
	_check(ui.wants_mouse_captured() and player.input_enabled, "mouse captured, soldier input back on")

	ui.open_pause_menu()
	pause_menu.resume_pressed.emit()
	await _frames(1)
	_check(not pause_menu.is_open() and not paused, "Resume closes the menu and resumes")


func _test_tab_scoreboard() -> void:
	print("\n-- Tab holds the scoreboard; ignored while paused")
	_send_action(&"scoreboard", true)
	await _frames(1)
	_check(scoreboard.is_open(), "Tab pressed: scoreboard shown")
	_check(scoreboard.mouse_filter == Control.MOUSE_FILTER_IGNORE, "the scoreboard never takes the mouse")
	_check(not paused and ui.wants_mouse_captured(), "the scoreboard doesn't pause or free the mouse")
	_send_action(&"scoreboard", false)
	await _frames(1)
	_check(not scoreboard.is_open(), "Tab released: scoreboard hidden")

	_send_action(&"scoreboard", true)
	await _frames(1)
	await _press_esc()
	_check(pause_menu.is_open() and not scoreboard.is_open(), "opening the pause menu hides the scoreboard")
	_send_action(&"scoreboard", false)
	_send_action(&"scoreboard", true)
	await _frames(1)
	_check(not scoreboard.is_open(), "Tab is ignored while paused")
	_send_action(&"scoreboard", false)
	await _press_esc()
	_check(not pause_menu.is_open() and not paused, "back in play")


func _test_death_opens_deploy() -> void:
	print("\n-- Death opens the deploy screen (no pause); deploying closes it")
	var enemy := _make_actor(Teams.OPFOR)
	player.health_component.take_damage(1000.0, enemy)
	await _frames(1)
	_check(deploy.is_open() and deploy.mode == DeployScreen.Mode.DEPLOY, "deploy screen open in DEPLOY mode")
	_check(not paused and not ui.wants_pause(), "dying doesn't pause (the respawn timer keeps running)")
	_check(not ui.wants_mouse_captured() and not player.input_enabled, "mouse released, soldier input off")

	await _press_esc()
	_check(pause_menu.is_open() and deploy.is_open() and paused, "Esc opens the pause menu on top of the deploy screen")
	await _press_esc()
	_check(not pause_menu.is_open() and deploy.is_open() and not paused, "Esc again: back to the deploy screen, unpaused")

	await _deploy_now()
	_check(player.is_alive() and not deploy.is_open(), "deployed and the screen closed")
	_check(ui.wants_mouse_captured() and player.input_enabled, "mouse captured, soldier input back on")
	enemy.queue_free()


func _test_suicide() -> void:
	print("\n-- Pause menu → Suicide")
	var p := player.participant
	var deaths := p.deaths
	ui.open_pause_menu()
	pause_menu.suicide_pressed.emit()
	await _frames(1)
	_check(not p.alive and p.deaths == deaths + 1, "the soldier died (deaths %d)" % p.deaths)
	_check(not pause_menu.is_open() and deploy.is_open() and not paused, "pause menu closed, deploy screen open, unpaused")

	ui.open_pause_menu()
	pause_menu.suicide_pressed.emit()
	await _frames(1)
	_check(p.deaths == deaths + 1 and pause_menu.is_open(), "Suicide while dead does nothing; the menu stays open")
	ui.close_pause_menu()
	await _deploy_now()
	_check(player.is_alive(), "redeployed")


func _test_change_team_kit() -> void:
	print("\n-- Pause menu → Change team / kit: CHANGE mode")
	ui.open_pause_menu()
	pause_menu.change_team_kit_pressed.emit()
	await _frames(1)
	_check(not pause_menu.is_open() and deploy.is_open() and deploy.mode == DeployScreen.Mode.CHANGE, "deploy screen open in CHANGE mode")
	_check(paused and ui.wants_pause(), "CHANGE mode pauses")
	_check(player.is_alive(), "the soldier stays alive")
	await _press_esc()
	_check(not deploy.is_open() and not paused, "Esc closes CHANGE mode and resumes")
	_check(player.is_alive() and player.input_enabled, "still alive, input back on")

	# Pick OPFOR + Sniper and apply: kept for the next deploy
	ui.open_change_team_kit()
	var closed_seen := [false]
	deploy.closed.connect(func() -> void: closed_seen[0] = true, CONNECT_ONE_SHOT)
	deploy.select_team(Teams.OPFOR)
	deploy.select_kit(3)
	deploy.confirm()
	await _frames(1)
	_check(closed_seen[0] and not deploy.is_open() and not paused, "APPLY closes the screen (`closed`) and resumes")
	_check(player.is_alive() and player.team == Teams.USMC, "nothing changes until the next deploy")

	# Dying while CHANGE mode is open switches it to DEPLOY and keeps the choices
	ui.open_change_team_kit()
	_check(deploy.selected_team == Teams.OPFOR and deploy.selected_kit == 3, "the choices are remembered")
	player.health_component.take_damage(1000.0, _make_actor(Teams.OPFOR))
	await _frames(1)
	_check(deploy.is_open() and deploy.mode == DeployScreen.Mode.DEPLOY, "dying in CHANGE mode switches to DEPLOY")
	_check(deploy.selected_team == Teams.OPFOR and deploy.selected_kit == 3 and deploy.selected_spawn == spawn_opfor, "choices kept: OPFOR, Sniper, OPFOR base")
	_check(not paused, "DEPLOY mode doesn't pause")
	await _deploy_now()
	_check(player.is_alive() and player.team == Teams.OPFOR and player.active_kit_id == 3, "deployed on OPFOR as a Sniper")
	_check(_flat_dist(player, spawn_opfor) <= spawn_opfor.spread_radius + 0.5, "at the OPFOR base (%.1f m)" % _flat_dist(player, spawn_opfor))


func _test_round_end() -> void:
	print("\n-- Round end: the round-end screen; Esc and Tab ignored")
	round_end.restart_pressed.emit()
	await _frames(1)
	_check(round_end.get_status_text() == "Round still running" and round_end.restart_button.disabled,
		"a refused restart shows why and disables Restart (\"%s\")" % round_end.get_status_text())
	ui.round_end_delay = 0.0
	_send_action(&"scoreboard", true)
	await _frames(1)
	conquest.tickets[Teams.USMC] = 1
	conquest.on_player_killed(Teams.USMC)
	await _frames(1)
	_check(round_end.is_open(), "round-end screen open")
	_check(round_end.get_status_text().is_empty() and not round_end.restart_button.disabled,
		"opening the screen clears the status and enables Restart")
	_check(not deploy.is_open() and not pause_menu.is_open() and not scoreboard.is_open(), "every other screen closed")
	_check(not paused, "round end doesn't pause")
	_check(not ui.wants_mouse_captured() and not player.input_enabled, "mouse released, soldier input off")
	_send_action(&"scoreboard", false)
	await _press_esc()
	_check(round_end.is_open() and not pause_menu.is_open(), "Esc is ignored")
	_send_action(&"scoreboard", true)
	await _frames(1)
	_check(not scoreboard.is_open(), "Tab is ignored")
	_send_action(&"scoreboard", false)


func _bind_map() -> void:
	ui = _find("GameUI") as GameUI
	player = _find("Player") as PlayerController
	match_mgr = _find("MatchManager") as MatchManager
	conquest = _find("ConquestManager") as ConquestManager
	deploy = _find("DeployScreen") as DeployScreen
	pause_menu = _find("PauseMenu") as PauseMenu
	round_end = _find("RoundEndScreen") as RoundEndScreen


func _test_menu_loop() -> void:
	print("\n-- Restart → Quit to menu → Play → deploy on join → round end → Back to menu")
	round_end.restart_pressed.emit()
	var restarted := await _await_scene_change()
	_check(restarted != null and restarted.scene_file_path == TEST_DESERT, "Restart loads a fresh test map")
	if restarted == null:
		return
	_bind_map()
	await _ticks(3)
	_check(not match_mgr.round_over and player.is_alive() and not round_end.is_open() and not paused, "new round running, soldier in play")

	ui.open_pause_menu()
	pause_menu.quit_to_menu_pressed.emit()
	var menu := await _await_scene_change() as MainMenu
	_check(menu != null and not paused, "Quit to menu shows the main menu, unpaused")
	if menu == null:
		return

	menu.show_play()
	var s := menu.get_match_settings()
	_check(s.map_path == Maps.ALL[0]["scene"] and s.tickets == 300 and is_equal_approx(s.respawn_time, 10.0)
			and not s.friendly_fire and s.deploy_on_join and s.allow_pause and s.bots_per_team == 4, "Play options: first map, 300 / 10 s / friendly fire off, 4 bots, deploy on join")
	_check(menu.start_match() == OK, "Start accepted")
	var started := await _await_scene_change()
	_check(started != null and started.scene_file_path == TEST_DESERT, "the match map loads")
	if started == null:
		return
	_bind_map()
	await _ticks(3)
	_check(deploy.is_open() and not player.is_alive() and not ui.wants_mouse_captured(), "joined on the deploy screen")
	deploy.confirm()
	await _ticks(2)
	_check(player.is_alive() and not deploy.is_open() and ui.wants_mouse_captured(), "deployed at once (no wait at join)")

	ui.round_end_delay = 0.0
	conquest.tickets[Teams.OPFOR] = 1
	conquest.on_player_killed(Teams.OPFOR)
	await _frames(1)
	_check(round_end.is_open(), "round over")
	round_end.menu_pressed.emit()
	menu = await _await_scene_change() as MainMenu
	_check(menu != null and not paused, "Back to menu shows the main menu")


func _test_pause_off() -> void:
	print("\n-- allow_pause = false: the pause menu is an overlay; the world keeps running")
	var s := MatchSettings.new()
	s.allow_pause = false
	if not _load_map(TEST_DESERT, s):
		return
	_bind_map()
	await _ticks(3)
	await _press_esc()
	_check(pause_menu.is_open() and not paused and not ui.wants_mouse_captured(), "pause menu open, tree not paused, mouse released")
	_check(not player.input_enabled, "the soldier's input is off (frozen in place)")
	var t := match_mgr.match_time
	await _ticks(5)
	_check(match_mgr.match_time > t, "match time keeps running")
	await _press_esc()
	_check(not pause_menu.is_open() and player.input_enabled, "Esc closes it; input back on")
