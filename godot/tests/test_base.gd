## Shared base for the headless test suites in this folder.
##
## A suite starts with `extends "res://tests/test_base.gd"`, overrides `_run()` and ends
## it with `_finish()`. The base calls `_run()` once the SceneTree is up, so suites can
## `await` physics ticks. Output contract (read by run_all.sh): one `  PASS  ` or
## `  FAIL  ` line per check, then a `N failure(s)` summary; exit code 0 = all passed.
##
## Run every suite with godot/tests/run_all.sh, or one directly from the repository root
## (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/<suite>.gd
##
## Settings isolation: before anything runs, the `Settings` autoload is pointed at a
## per-process file (user://settings_test_<pid>.cfg) and reset to the defaults, so a
## developer's real preferences never reach a suite and a suite never writes the real file.
## _finish() deletes that file.
##
## Autoloads: reach them through `user_settings` and `game_flow` (or UserSettings.get_instance() /
## GameFlow.get_instance()), never the bare `Settings` / `Game` names: a --script run compiles
## the suite before autoload names exist.

extends SceneTree

const TEST_DESERT := "res://scenes/maps/test_desert.tscn"

var failures: PackedStringArray = []
## The current scene: the map loaded by _load_map(), or the scene _await_scene_change() saw
## arrive. _find() searches it and test actors are added to it.
var map: Node
## Physics ticks waited through _ticks() / _seconds() since the suite started.
var ticks_waited: int = 0
## The `Settings` autoload, redirected to `settings_path`.
var user_settings: UserSettings
## The per-process settings file this suite uses instead of user://settings.cfg.
var settings_path: String = ""
## The `Game` autoload.
var game_flow: GameFlow


func _initialize() -> void:
	# The MatchSettings default is 4 bots a team; suites must never get them unasked.
	# bot_match_test and bots_e2e_test switch it on and reset it in their teardown.
	BotDirector.enabled = false
	BotDirector.crew_default = false  # Vehicle crews only in the suites that ask for them
	FogBanks.enabled = false  # Random fog weather only where asked (fx_test)
	# No suite makes noise unasked; audio_test turns it on and restores it.
	Sfx.enabled = false
	Music.enabled = false
	# Autoload nodes already exist here (their _ready runs later, and then loads from the
	# redirected path, which is missing, so the defaults stay).
	game_flow = GameFlow.get_instance()
	user_settings = UserSettings.get_instance()
	settings_path = "user://settings_test_%d.cfg" % OS.get_process_id()
	if user_settings:
		_delete_settings_file()
		user_settings.path = settings_path
		user_settings.reset_to_defaults()
	_run.call_deferred()


## The suite body. Override it, and call _finish() at the end.
func _run() -> void:
	_fail("suite does not override _run()")
	_finish()


# --- Checks and exit ---

func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  PASS  " + msg)
	else:
		print("  FAIL  " + msg)
		failures.append(msg)


func _fail(msg: String) -> void:
	failures.append(msg)
	print("  FAIL  " + msg)


## Prints the summary and quits with exit code 1 if any check failed. Call it once,
## then return from _run().
func _finish() -> void:
	print("\n%d failure(s)" % failures.size())
	# Don't leave simulated key presses behind (e.g. a held throttle), or a paused tree
	for action: StringName in InputMap.get_actions():
		if Input.is_action_pressed(action):
			Input.action_release(action)
	paused = false
	_delete_settings_file()
	quit(1 if failures.size() > 0 else 0)


func _delete_settings_file() -> void:
	if not settings_path.is_empty() and FileAccess.file_exists(settings_path):
		DirAccess.remove_absolute(settings_path)


# --- Waiting (suites run in real time, physics at 60 Hz) ---

func _ticks(n: int) -> void:
	for i in range(n):
		await physics_frame
		ticks_waited += 1


func _seconds(s: float) -> void:
	await _ticks(ceili(s * Engine.physics_ticks_per_second))


func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


## Waits process frames until `cond` is true, for at most `timeout` seconds of wall time.
## Use it for anything driven by the process loop (tweens, UI fades), whose clock does not
## move with the physics ticks that _ticks() / _seconds() count: under load the two drift apart,
## so a fixed number of ticks can land before or after the thing being waited for.
## Returns whether `cond` became true.
func _wait_until(cond: Callable, timeout: float = 5.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	while not cond.call():
		if Time.get_ticks_msec() >= deadline:
			return false
		await process_frame
	return true


## Seconds of physics time waited so far (ticks_waited at the project's tick rate).
func _elapsed() -> float:
	return float(ticks_waited) / Engine.physics_ticks_per_second


# --- Scene setup ---

## Instances a map scene as the current scene and remembers it in `map`. With `settings` the
## map gets a copy of them, as GameFlow.start_match() would; without, the defaults.
## A scene loaded before is removed first, so two maps never share the tree.
func _load_map(path: String, settings: MatchSettings = null) -> Node:
	var scene := load(path) as PackedScene
	if not scene:
		_fail("could not load %s" % path)
		return null
	var new_map := scene.instantiate()
	if settings and not GameFlow.inject_settings(new_map, settings):
		_fail("%s has no MatchManager to take the settings" % path)
	_unload_current_scene()
	map = new_map
	root.add_child(map)
	current_scene = map
	return map


func _unload_current_scene() -> void:
	var old := current_scene
	if old and is_instance_valid(old):
		current_scene = null
		if old.get_parent():
			old.get_parent().remove_child(old)
		old.queue_free()
	paused = false


## Waits for a scene change started by GameFlow (start_match, restart, quit_to_menu), then
## points `map` at the new scene and returns it; null (and a FAIL) after `timeout` seconds.
func _await_scene_change(timeout: float = 5.0) -> Node:
	var old_id := current_scene.get_instance_id() if current_scene else 0
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await process_frame
		var scene := current_scene
		if scene and scene.get_instance_id() != old_id and scene.is_inside_tree():
			map = scene
			return scene
	_fail("no scene change within %.1f s" % timeout)
	return null


## Presses a button the way a click does (toggles a toggle button, then emits `pressed`).
## Returns false, and presses nothing, if the button is missing, disabled or hidden.
func _press(button: BaseButton) -> bool:
	if button == null or button.disabled or not button.is_visible_in_tree():
		return false
	if button.toggle_mode:
		button.button_pressed = true if button.button_group else not button.button_pressed
	button.pressed.emit()
	return true


## Sends an input action (e.g. "menu" = Esc, "scoreboard" = Tab) through the root viewport,
## so it reaches _input / _unhandled_input like a real key press.
func _send_action(action: StringName, pressed: bool) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = pressed
	ev.strength = 1.0 if pressed else 0.0
	root.push_input(ev)


## Finds a node by name anywhere in the loaded map (or the whole tree before one is loaded).
func _find(node_name: String) -> Node:
	return (map if map else root).find_child(node_name, true, false)


## A bare Node3D with a team, standing in for an attacker.
func _make_actor(team: int) -> Node3D:
	var script := GDScript.new()
	script.source_code = "extends Node3D\nvar team: int = 0\n"
	script.reload()
	var node := Node3D.new()
	node.set_script(script)
	node.set("team", team)
	(map if map else root).add_child(node)
	return node


## A kinematic body on the Vehicles layer that capture points count for `team`.
func _make_contester(team: int, pos: Vector3) -> CharacterBody3D:
	var script := GDScript.new()
	script.source_code = "extends CharacterBody3D\nvar team: int = 0\nvar is_occupied: bool = true\nfunc enter_vehicle(_p: Node3D) -> int:\n\treturn 0\n"
	script.reload()
	var body := CharacterBody3D.new()
	body.set_script(script)
	body.set("team", team)
	body.collision_layer = 4
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2, 2, 2)
	shape.shape = box
	body.add_child(shape)
	(map if map else root).add_child(body)
	body.global_position = pos
	return body


## Moves a body and stops it (character velocity, or rigid linear and angular velocity).
func _teleport(body: Node3D, pos: Vector3) -> void:
	body.global_position = pos
	if body is CharacterBody3D:
		(body as CharacterBody3D).velocity = Vector3.ZERO
	if body is RigidBody3D:
		(body as RigidBody3D).linear_velocity = Vector3.ZERO
		(body as RigidBody3D).angular_velocity = Vector3.ZERO


## Horizontal (XZ) distance between two nodes.
func _flat_dist(a: Node3D, b: Node3D) -> float:
	return Vector2(a.global_position.x - b.global_position.x, a.global_position.z - b.global_position.z).length()
