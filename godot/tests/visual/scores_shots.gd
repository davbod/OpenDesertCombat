## Windowed screenshots for Sprint 4.3 workstream C — scores and round end:
##   1. scoreboard over gameplay: eight soldiers, the local one highlighted, one dead, a long name
##   2. scoreboard over the deploy screen (the local soldier just died)
##   3. the HUD winner banner, before the round-end screen appears
##   4. round-end screen, victory
##   5. round-end screen, defeat (a fresh round)
## Not a headless suite (run_all.sh only runs tests/*_test.gd). Run it in a window from the
## repository root, once per size, to check the canvas_items scaling:
##   <godot> --path godot/ --script res://tests/visual/scores_shots.gd -- --size 1920x1080
##   <godot> --path godot/ --script res://tests/visual/scores_shots.gd -- --size 1280x720
## PNGs go to user://screenshots/4_3/scores_<shot>_<w>x<h>.png; the absolute paths are printed.

extends "res://tests/test_base.gd"

const SHOT_DIR := "user://screenshots/4_3"
const ShotWindow := preload("res://tests/visual/shot_window.gd")
const RESPAWN_TIME: float = 3.0

var ui: GameUI
var player: PlayerController
var match_mgr: MatchManager
var conquest: ConquestManager
var deploy: DeployScreen
var scoreboard: Scoreboard
var round_end: RoundEndScreen
var saved: PackedStringArray = []

var killer: Participant  ## OPFOR's top soldier; kills the local one for the deploy shot
var doomed: Participant  ## OPFOR; dies to end the victory round


func _run() -> void:
	await ShotWindow.apply_requested_size(self)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SHOT_DIR))
	if await _setup_round():
		await _shoot_scoreboards()
		await _shoot_victory()
	if await _setup_round():
		await _shoot_defeat()
	print("\n%d screenshot(s) in %s:" % [saved.size(), ProjectSettings.globalize_path(SHOT_DIR)])
	for path in saved:
		print("  " + path)
	_finish()


## Loads the test map and fills both teams: 4 USMC (the local player included) and 4 OPFOR,
## one of them dead, with the tickets part-way through a round.
func _setup_round() -> bool:
	var s := MatchSettings.new()
	s.respawn_time = RESPAWN_TIME
	if not _load_map(TEST_DESERT, s):
		return false
	ui = _find("GameUI") as GameUI
	player = _find("Player") as PlayerController
	match_mgr = _find("MatchManager") as MatchManager
	conquest = _find("ConquestManager") as ConquestManager
	deploy = _find("DeployScreen") as DeployScreen
	scoreboard = _find("Scoreboard") as Scoreboard
	round_end = _find("RoundEndScreen") as RoundEndScreen
	if not (ui and player and match_mgr and conquest and deploy and scoreboard and round_end and player.participant):
		_fail("test_desert.tscn is missing a required node")
		return false
	player.set_process_unhandled_input(false)  # no mouse look while the window is open
	await _ticks(10)

	var me := player.participant
	me.score = 60
	me.kills = 5
	me.deaths = 3
	_add_fake("Sandstorm", Teams.USMC, 0, 120, 11, 4)
	_add_fake("Oasis Runner", Teams.USMC, 2, 80, 7, 6)
	_add_fake("Staff Sergeant With A Very Long Callsign", Teams.USMC, 1, 40, 3, 2)
	killer = _add_fake("Dune Viper", Teams.OPFOR, 3, 150, 14, 5)
	_add_fake("Mirage", Teams.OPFOR, 0, 90, 8, 7)
	var scorpion := _add_fake("Scorpion", Teams.OPFOR, 1, 30, 2, 8, true)
	doomed = _add_fake("Nomad", Teams.OPFOR, 2, 10, 1, 3, true)
	_check(match_mgr.request_suicide(scorpion).is_empty(), "Scorpion is dead")
	_set_tickets(212, 187)
	return true


func _add_fake(display_name: String, team: int, kit_id: int, score: int, kills: int, deaths: int, mortal: bool = false) -> Participant:
	var actor := _make_actor(team)
	if mortal:
		var hc := HealthComponent.new()
		hc.name = "HealthComponent"
		actor.add_child(hc)
	var p := match_mgr.register(actor, display_name, team)
	p.kit_id = kit_id
	p.score = score
	p.kills = kills
	p.deaths = deaths
	return p


## Sets both teams' tickets and tells the HUD, as a running round would.
func _set_tickets(usmc: int, opfor: int) -> void:
	conquest.tickets[Teams.USMC] = usmc
	conquest.tickets[Teams.OPFOR] = opfor
	conquest.ticket_updated.emit(Teams.USMC, usmc)
	conquest.ticket_updated.emit(Teams.OPFOR, opfor)


func _shot(shot_name: String) -> void:
	await _frames(3)
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var path := "%s/scores_%s_%dx%d.png" % [SHOT_DIR, shot_name, img.get_width(), img.get_height()]
	var err := img.save_png(path)
	_check(err == OK, "saved %s (%s)" % [shot_name, error_string(err)])
	if err == OK:
		saved.append(ProjectSettings.globalize_path(path))


func _shoot_scoreboards() -> void:
	ui.set_scoreboard_held(true)
	await _seconds(Scoreboard.REFRESH_INTERVAL + 0.1)
	_check(scoreboard.is_open(), "scoreboard over gameplay")
	await _shot("scoreboard_gameplay")
	ui.set_scoreboard_held(false)

	player.health_component.take_damage(1000.0, killer.actor)
	await _frames(2)
	ui.set_scoreboard_held(true)
	await _seconds(Scoreboard.REFRESH_INTERVAL + 0.1)
	_check(scoreboard.is_open() and deploy.is_open(), "scoreboard over the deploy screen")
	await _shot("scoreboard_deploy")
	ui.set_scoreboard_held(false)

	# Back into the game for the winner banner
	await _seconds(RESPAWN_TIME + 0.2)
	deploy.confirm()
	await _ticks(5)
	_check(player.is_alive(), "redeployed")


func _shoot_victory() -> void:
	conquest.tickets[Teams.OPFOR] = 1
	match_mgr.request_suicide(doomed)  # OPFOR's last ticket
	await _frames(2)
	_check(match_mgr.round_over and match_mgr.winning_team == Teams.USMC and not round_end.is_open(), "USMC won; banner first")
	await _shot("winner_banner")
	await _seconds(ui.round_end_delay + 0.3)
	_check(round_end.is_open() and round_end.get_title_text() == "VICTORY", "round-end screen: VICTORY")
	await _shot("round_end_victory")


func _shoot_defeat() -> void:
	ui.round_end_delay = 0.0
	conquest.tickets[Teams.USMC] = 1
	match_mgr.request_suicide(player.participant)  # USMC's last ticket
	await _frames(2)
	_check(round_end.is_open() and round_end.get_title_text() == "DEFEAT", "round-end screen: DEFEAT")
	await _shot("round_end_defeat")
