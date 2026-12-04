## ShotWindow — gives a windowed screenshot run the size asked for with `-- --size WxH`
## (after the script path, e.g. `--script res://tests/visual/menus_shots.gd -- --size 1280x720`).
## Godot swallows its own `--resolution` before a script can see it, and the project starts
## maximized, so the script asks for the size itself. On macOS a size set in the same frame
## as the switch to windowed mode is lost, so the mode changes first and the size follows once
## it has settled. Without --size the window is left alone.

extends RefCounted


## The size from `--size WxH` / `--size=WxH` among the user arguments, or Vector2i.ZERO.
static func requested_size() -> Vector2i:
	var args := OS.get_cmdline_user_args()
	var text := ""
	for i in args.size():
		if args[i] == "--size" and i + 1 < args.size():
			text = args[i + 1]
		elif args[i].begins_with("--size="):
			text = args[i].substr(7)
	var parts := text.split("x")
	if parts.size() != 2 or parts[0].to_int() < 320 or parts[1].to_int() < 240:
		return Vector2i.ZERO
	return Vector2i(parts[0].to_int(), parts[1].to_int())


## Switches to a plain window of the requested size. Returns the size now in effect, or
## Vector2i.ZERO if none was requested.
static func apply_requested_size(tree: SceneTree) -> Vector2i:
	var wanted := requested_size()
	if wanted == Vector2i.ZERO:
		return Vector2i.ZERO
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	for _i in 10:
		await tree.process_frame
	DisplayServer.window_set_size(wanted)
	for _i in 10:
		await tree.process_frame
	return DisplayServer.window_get_size()
