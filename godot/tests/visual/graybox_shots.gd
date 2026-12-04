## Windowed screenshots of the Desert Outpost graybox map (Sprint 4.4): the deploy screen's map
## overview, then views from fixed cameras over the bases, the town, a compound and the open
## ground with cover. Opens a window, so run_all.sh skips it. Run it from the repository root:
##   <godot> --path godot/ --script res://tests/visual/graybox_shots.gd -- --size 1920x1080
## It saves PNGs to user://screenshots/4_4/ (graybox_<shot>_<width>x<height>.png) and prints
## their absolute paths. `--headless ... -- --dry-run` walks through the same steps without a
## window and saves nothing.

extends "res://tests/test_base.gd"

const ShotWindow := preload("res://tests/visual/shot_window.gd")
const OUT_DIR := "user://screenshots/4_4"
const MAP_SCENE := "res://scenes/maps/graybox_desert.tscn"
## Camera shots: name → [camera position, point it looks at]
const VIEWS := {
	"usmc_base_north": [Vector3(-60, 60, 1560), Vector3(0, 0, 1300)],
	"airfield": [Vector3(560, 45, 1960), Vector3(450, 0, 1500)],
	"overview_south_to_north": [Vector3(0, 700, 2100), Vector3(0, 0, -200)],
	"town_street": [Vector3(0, 1.7, 100), Vector3(0, 2, 0)],
	"town_above": [Vector3(90, 70, 110), Vector3(0, 0, 0)],
	"depot_compound": [Vector3(-90, 45, 790), Vector3(-150, 6, 700)],
	"cover_depot_to_town": [Vector3(-130, 2.5, 600), Vector3(-30, 0, 150)],
	"ridges_and_wadi": [Vector3(-420, 30, 620), Vector3(-450, 0, 250)],
	"quarry_pit": [Vector3(-560, 25, -20), Vector3(-650, -5, -100)],
	"opfor_base": [Vector3(60, 60, -1560), Vector3(0, 0, -1300)],
}

var dry_run: bool = false


func _run() -> void:
	dry_run = OS.get_cmdline_user_args().has("--dry-run")
	if DisplayServer.get_name() == "headless" and not dry_run:
		_fail("graybox_shots.gd needs a window: run it without --headless (or add -- --dry-run)")
		_finish()
		return
	await ShotWindow.apply_requested_size(self)
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var s := MatchSettings.new()
	s.deploy_on_join = true
	s.respawn_time = 0.0
	if not _load_map(MAP_SCENE, s):
		_finish()
		return
	var deploy := _find("DeployScreen") as DeployScreen
	var player := _find("Player") as PlayerController
	var hud := _find("GameHUD") as CanvasLayer
	if not (deploy and player and hud):
		_fail("graybox_desert.tscn is missing a required node")
		_finish()
		return
	await _frames(10)
	await _shot("deploy_usmc", deploy.is_open() and deploy.selected_team == Teams.USMC)
	deploy.select_team(Teams.OPFOR)
	await _shot("deploy_opfor", deploy.selected_team == Teams.OPFOR)

	# Deploy, then hide the soldier's view and the HUD and look through fixed cameras
	deploy.select_team(Teams.USMC)
	deploy.confirm()
	await _frames(5)
	player.input_enabled = false
	hud.visible = false
	var cam := Camera3D.new()
	cam.far = 6000.0
	map.add_child(cam)
	for view_name: String in VIEWS:
		var view: Array = VIEWS[view_name]
		cam.look_at_from_position(view[0] as Vector3, view[1] as Vector3)
		cam.make_current()
		await _frames(5)
		await _shot(view_name, cam.current and not deploy.is_open())
	_finish()


## Checks the scene shows what the shot is for (`staged`), then saves the window as
## user://screenshots/4_4/graybox_<shot_name>_<w>x<h>.png (nothing in a dry run).
func _shot(shot_name: String, staged: bool) -> void:
	_check(staged, "%s: staged as intended" % shot_name)
	await _frames(3)
	if dry_run:
		return
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var win := DisplayServer.window_get_size()
	var path := "%s/graybox_%s_%dx%d.png" % [OUT_DIR, shot_name, win.x, win.y]
	var err := img.save_png(path)
	_check(err == OK, "%s saved" % shot_name)
	print(ProjectSettings.globalize_path(path))
