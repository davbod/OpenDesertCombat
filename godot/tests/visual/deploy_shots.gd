## Windowed screenshots of the deploy screen and the map overview (Sprint 4.3, workstream B).
## Opens a window, so run_all.sh skips it (it only runs tests/*_test.gd). Run it from the
## repository root once per size, to check the canvas_items scaling:
##   <godot> --path godot/ --resolution 1920x1080 --script res://tests/visual/deploy_shots.gd
##   <godot> --path godot/ --resolution 1280x720 --script res://tests/visual/deploy_shots.gd
## It saves PNGs to user://screenshots/4_3/ (deploy_<shot>_<width>x<height>.png) and prints
## their absolute paths. `--headless ... -- --dry-run` walks through the same steps without a
## window and saves nothing (a quick check that the script still works).
## Shots: the deploy screen at join (USMC, main base selected); OPFOR selected; Alpha captured
## (two USMC spawns, flag colours, a capture arc on Bravo); CHANGE mode; the "lost flag"
## message; a 256 px overview in follow (minimap) mode over the game.

extends "res://tests/test_base.gd"

const OUT_DIR := "user://screenshots/4_3"
const MINIMAP_SIZE := Vector2(256, 256)

var ui: GameUI
var player: PlayerController
var match_mgr: MatchManager
var deploy: DeployScreen
var alpha: CapturePoint
var bravo: CapturePoint
var spawn_alpha: SpawnPoint
var dry_run: bool = false


func _run() -> void:
	dry_run = OS.get_cmdline_user_args().has("--dry-run")
	if DisplayServer.get_name() == "headless" and not dry_run:
		_fail("deploy_shots.gd needs a window: run it without --headless (or add -- --dry-run)")
		_finish()
		return
	await _fit_window()
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var s := MatchSettings.new()
	s.deploy_on_join = true
	s.respawn_time = 2.0
	if not _load_map(TEST_DESERT, s):
		_finish()
		return
	ui = _find("GameUI") as GameUI
	player = _find("Player") as PlayerController
	match_mgr = _find("MatchManager") as MatchManager
	deploy = _find("DeployScreen") as DeployScreen
	alpha = _find("CapturePointAlpha") as CapturePoint
	bravo = _find("CapturePointBravo") as CapturePoint
	spawn_alpha = _find("SpawnAlpha") as SpawnPoint
	if not (ui and player and match_mgr and deploy and alpha and bravo and spawn_alpha):
		_fail("test_desert.tscn is missing a required node")
		_finish()
		return
	alpha.capture_time = 0.5
	await _frames(10)

	# 1. At join: USMC, the main base selected
	await _shot("join", deploy.is_open() and deploy.selected_team == Teams.USMC and deploy.selected_spawn == _find("SpawnUSMC"))

	# 2. OPFOR selected
	deploy.select_team(Teams.OPFOR)
	await _shot("opfor", deploy.selected_team == Teams.OPFOR)
	deploy.select_team(Teams.USMC)

	# 3. USMC holds Alpha (two spawns), Alpha selected; OPFOR is half-way through raising Bravo
	var usmc_soldier := _make_contester(Teams.USMC, alpha.global_position + Vector3(0, 1.0, 0))
	await _until(func() -> bool: return alpha.owning_team == Teams.USMC, 3.0)
	usmc_soldier.queue_free()
	await _frames(2)
	paused = true  # holds Bravo's progress still; the deploy screen keeps running
	bravo.capture_progress = -0.45
	deploy.select_spawn(spawn_alpha)
	await _real_seconds(DeployScreen.SPAWN_REFRESH_INTERVAL + 0.2)
	await _shot("alpha_captured", deploy.get_available_spawns().size() == 2 and deploy.selected_spawn == spawn_alpha)
	paused = false

	# 4. CHANGE mode (pause menu → Change team / kit while deployed)
	deploy.confirm()
	await _until(player.is_alive, 3.0)
	ui.open_change_team_kit()
	await _frames(5)
	await _shot("change_mode", deploy.is_open() and deploy.mode == DeployScreen.Mode.CHANGE)
	deploy.confirm()  # APPLY AT NEXT DEPLOY
	await _frames(2)

	# 5. Dead with Alpha selected while OPFOR takes it: back to the main base, with a message
	player.health_component.take_damage(1000.0, _make_actor(Teams.enemy_of(player.team)))
	await _frames(2)
	deploy.select_team(Teams.USMC)
	deploy.select_spawn(spawn_alpha)
	var opfor_soldier := _make_contester(Teams.OPFOR, alpha.global_position + Vector3(0, 1.0, 0))
	await _until(func() -> bool: return not match_mgr.get_spawn_points(Teams.USMC).has(spawn_alpha), 3.0)
	await _real_seconds(DeployScreen.SPAWN_REFRESH_INTERVAL + 0.1)
	await _shot("lost_flag", deploy.get_status_text().contains("was lost"))
	opfor_soldier.queue_free()

	# 6. A 256 px overview in follow (minimap) mode, top right over the game
	await _until(func() -> bool: return match_mgr.time_until_spawn(player.participant) <= 0.0, 3.0)
	deploy.confirm()
	await _until(player.is_alive, 3.0)
	_teleport(player, Vector3(-20, 1.0, -10))
	player.rotation = Vector3(0, deg_to_rad(35), 0)
	var layer := CanvasLayer.new()
	layer.layer = 5
	map.add_child(layer)
	var mini := MapOverview.new()
	mini.interactive = false
	mini.show_spawns = false
	mini.follow_radius = 250.0
	layer.add_child(mini)
	var base_width := float(ProjectSettings.get_setting("display/window/size/viewport_width", 1920))  # canvas_items units
	mini.position = Vector2(base_width - MINIMAP_SIZE.x - 32.0, 96.0)
	mini.size = MINIMAP_SIZE
	mini.setup(match_mgr)
	mini.set_team(player.team)
	mini.follow_target = player.get_presence_body()
	player.input_enabled = false
	await _frames(10)
	await _shot("minimap_follow", mini.is_following() and not deploy.is_open())
	_finish()


## With --resolution WxH on the command line, a plain window of that size (the project starts
## maximised).
func _fit_window() -> void:
	var args := OS.get_cmdline_args()
	var i := args.find("--resolution")
	if i >= 0 and i + 1 < args.size():
		var parts := args[i + 1].split("x")
		if parts.size() == 2:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			DisplayServer.window_set_size(Vector2i(parts[0].to_int(), parts[1].to_int()))
	await _frames(10)


## Checks the scene shows what the shot is for (`staged`), then saves the window as
## user://screenshots/4_3/deploy_<shot_name>_<w>x<h>.png (nothing in a dry run).
func _shot(shot_name: String, staged: bool) -> void:
	_check(staged, "%s: staged as intended" % shot_name)
	await _frames(3)
	if dry_run:
		return
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var win := DisplayServer.window_get_size()
	var path := "%s/deploy_%s_%dx%d.png" % [OUT_DIR, shot_name, win.x, win.y]
	var err := img.save_png(path)
	_check(err == OK, "%s saved" % shot_name)
	print(ProjectSettings.globalize_path(path))


## Waits (real frames) until `cond` holds, up to `timeout` seconds; FAIL if it never does.
func _until(cond: Callable, timeout: float) -> void:
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	while not cond.call():
		if Time.get_ticks_msec() > deadline:
			_fail("timed out waiting (%.1f s)" % timeout)
			return
		await process_frame


## Real time that also passes while the tree is paused.
func _real_seconds(s: float) -> void:
	await create_timer(s, true).timeout
