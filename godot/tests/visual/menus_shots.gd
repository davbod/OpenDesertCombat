## Windowed screenshots of the shell menus (Sprint 4.3, workstream A): the main menu, the Play
## panel with non-default options, the settings panel from the main menu, the pause menu over
## the game, and the settings panel inside the pause menu.
##
## It opens a window, so run_all.sh (tests/*_test.gd only) skips it. Run it by hand from the
## repository root, once per size, to check canvas_items scaling:
##   <godot> --path godot/ --resolution 1920x1080 --script res://tests/visual/menus_shots.gd
##   <godot> --path godot/ --resolution 1280x720 --script res://tests/visual/menus_shots.gd
## Saves user://screenshots/4_3/menus_<shot>_<width>x<height>.png and prints each absolute path.
## Settings are the defaults (test_base redirects them), so the real preferences don't show.

extends "res://tests/test_base.gd"

const OUT_DIR := "user://screenshots/4_3"


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		_fail("menus_shots.gd needs a window: run it without --headless")
		_finish()
		return
	await _use_requested_resolution()
	DirAccess.make_dir_recursive_absolute(OUT_DIR)

	var menu := _load_map(GameFlow.MAIN_MENU) as MainMenu
	if menu == null:
		_fail("the main menu did not load")
		_finish()
		return
	await _shot("main_menu")

	menu.show_play()
	menu.tickets_slider.value = 150
	menu.respawn_slider.value = 5
	menu.friendly_fire_check.button_pressed = true
	await _shot("play_options")

	menu.show_settings()
	await _shot("settings_main_menu")
	menu.show_main()

	if not _load_map(TEST_DESERT):
		_finish()
		return
	await _seconds(1.0)  # let the world settle and the sky render
	var ui := _find("GameUI") as GameUI
	var player := _find("Player") as PlayerController
	if ui == null or player == null:
		_fail("test_desert.tscn has no GameUI or Player")
		_finish()
		return
	ui.open_pause_menu()  # also turns the soldier's input off
	player.input_enabled = false
	await _shot("pause")

	ui.pause_menu.open_settings()
	await _shot("pause_settings")
	ui.close_pause_menu()
	_finish()


## `--resolution WxH` asks for a window size, but the project starts maximized: switch to a
## plain window of that size so both runs give comparable shots.
func _use_requested_resolution() -> void:
	var args := OS.get_cmdline_args()
	var i := args.find("--resolution")
	if i < 0 or i + 1 >= args.size():
		return
	var parts := args[i + 1].split("x")
	if parts.size() != 2:
		return
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(parts[0].to_int(), parts[1].to_int())
	await _frames(5)


## Waits for the layout and a finished frame, then saves the window's image.
func _shot(shot_name: String) -> void:
	await _frames(3)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := "%s/menus_%s_%dx%d.png" % [OUT_DIR, shot_name, image.get_width(), image.get_height()]
	var err := image.save_png(path)
	_check(err == OK, "saved %s" % ProjectSettings.globalize_path(path))
