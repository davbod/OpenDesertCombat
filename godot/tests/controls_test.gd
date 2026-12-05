## Headless test for the soldier controls split: the local player's input fills a
## SoldierControls that one path acts on (move, look with invert Y, sensitivity and the pitch
## clamp, input off, one-shot edges), and a bot-flagged soldier ignores the Input map, never
## takes the camera or the HUD, and registers as a bot, not as the local player.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/controls_test.gd
## Exits non-zero if any check fails. Helpers live in test_base.gd.

extends "res://tests/test_base.gd"

const RANGE_POS := Vector3(-300, 0, 200)  ## Empty desert, far from flags and buildings
const BOT_POS := Vector3(-300, 1.0, 230)
const PLAYER_SCENE := "res://scenes/infantry/player.tscn"
const MOTION := Vector2(12.0, 6.0)  ## Pixels right and down

var player: PlayerController
var bot: PlayerController
var mm: MatchManager


func _run() -> void:
	if not _load_map(TEST_DESERT):
		_finish()
		return
	player = _find("Player") as PlayerController
	mm = _find("MatchManager") as MatchManager
	if not (player and mm and user_settings):
		_fail("test_desert.tscn is missing the Player or MatchManager (or Settings is not loaded)")
		_finish()
		return
	await _ticks(10)

	_test_controls_object()
	await _test_move()
	_test_look()
	await _test_input_disabled()
	await _test_edges()
	await _test_bot()
	_finish()


func _release_all() -> void:
	for action: StringName in InputMap.get_actions():
		if Input.is_action_pressed(action):
			Input.action_release(action)


func _stand_player() -> void:
	_release_all()
	player.input_enabled = true
	player.spawn_at(Transform3D(Basis(), RANGE_POS + Vector3(0, 1.0, 0)), Teams.USMC, Kits.ENGINEER)
	player.camera_pivot.rotation.x = 0.0
	player.rotation.y = 0.0


func _motion(relative: Vector2) -> InputEventMouseMotion:
	var ev := InputEventMouseMotion.new()
	ev.relative = relative
	return ev


func _action_event(action: StringName) -> InputEventAction:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	ev.strength = 1.0
	return ev


func _test_controls_object() -> void:
	print("\n-- SoldierControls")
	var c := SoldierControls.new()
	c.add_look(0.1, 0.2)
	c.add_look(0.1, -0.05)
	_check(c.look.is_equal_approx(Vector2(0.2, 0.15)), "look accumulates")
	var taken := c.consume_look()
	_check(taken.is_equal_approx(Vector2(0.2, 0.15)) and c.look == Vector2.ZERO, "consume_look returns the sum and zeroes it")
	c.jump_pressed = true
	c.interact_pressed = true
	c.reload_pressed = true
	c.chase_toggle_pressed = true
	c.weapon_slot = 2
	c.fire = true
	c.move = Vector2(1, -1)
	c.clear_edges()
	_check(not (c.jump_pressed or c.interact_pressed or c.reload_pressed or c.chase_toggle_pressed) and c.weapon_slot == 0, "clear_edges clears every edge")
	_check(c.fire and c.move == Vector2(1, -1), "clear_edges keeps the held state")
	c.add_look(1.0, 1.0)
	c.sprint = true
	c.clear_all()
	_check(not (c.fire or c.sprint or c.crouch) and c.move == Vector2.ZERO and c.look == Vector2.ZERO, "clear_all clears everything")


func _test_move() -> void:
	print("\n-- Local movement through the controls")
	_stand_player()
	await _ticks(5)
	var start := player.global_position
	Input.action_press("move_forward")
	await _ticks(2)
	_check(is_equal_approx(player.controls.move.y, -1.0) and is_zero_approx(player.controls.move.x), "move_forward gives controls.move.y = -1 (%s)" % player.controls.move)
	await _ticks(28)
	var moved := player.global_position - start
	moved.y = 0.0
	# 30 ticks at 5 m/s is about 2.5 m, along the soldier's forward (-Z)
	_check(moved.length() > 1.8 and moved.length() < 2.8, "walks about 2.4 m in 0.5 s (%.2f m)" % moved.length())
	_check(moved.z < -1.5 and absf(moved.x) < 0.05, "forward is -Z with no yaw (%s)" % moved)
	Input.action_release("move_forward")
	await _ticks(10)
	_check(player.controls.move == Vector2.ZERO, "releasing the key zeroes controls.move")


func _test_look() -> void:
	print("\n-- Local look through the controls")
	_stand_player()
	user_settings.mouse_sensitivity = 1.0
	user_settings.invert_y = false
	var sens := player.mouse_sensitivity
	player._unhandled_input(_motion(MOTION))
	_check(is_equal_approx(player.rotation.y, -MOTION.x * sens), "right motion yaws by -x * 0.002 (%.5f)" % player.rotation.y)
	_check(is_equal_approx(player.camera_pivot.rotation.x, -MOTION.y * sens), "down motion pitches by -y * 0.002 (%.5f)" % player.camera_pivot.rotation.x)
	_check(player.controls.look == Vector2.ZERO, "the look is consumed at once")

	_stand_player()
	user_settings.mouse_sensitivity = 2.0
	player._unhandled_input(_motion(MOTION))
	_check(is_equal_approx(player.rotation.y, -MOTION.x * sens * 2.0), "2.00x sensitivity doubles the yaw")
	_check(is_equal_approx(player.camera_pivot.rotation.x, -MOTION.y * sens * 2.0), "2.00x sensitivity doubles the pitch")

	_stand_player()
	user_settings.invert_y = true
	player._unhandled_input(_motion(MOTION))
	_check(is_equal_approx(player.rotation.y, -MOTION.x * sens * 2.0), "invert Y leaves the yaw alone")
	_check(is_equal_approx(player.camera_pivot.rotation.x, MOTION.y * sens * 2.0), "invert Y flips the pitch")

	_stand_player()
	user_settings.invert_y = false
	for i in range(10):
		player._unhandled_input(_motion(Vector2(0.0, -300.0)))
	_check(is_equal_approx(player.camera_pivot.rotation.x, deg_to_rad(89.0)), "pitch clamps at +89 degrees (%.4f)" % player.camera_pivot.rotation.x)
	for i in range(20):
		player._unhandled_input(_motion(Vector2(0.0, 300.0)))
	_check(is_equal_approx(player.camera_pivot.rotation.x, deg_to_rad(-89.0)), "pitch clamps at -89 degrees (%.4f)" % player.camera_pivot.rotation.x)
	user_settings.reset_to_defaults()


func _test_input_disabled() -> void:
	print("\n-- Input off zeroes the controls")
	_stand_player()
	player.controls.move = Vector2(0, -1)
	player.controls.fire = true
	player.controls.sprint = true
	player.controls.add_look(0.3, 0.3)
	player.input_enabled = false
	player._poll_local_input()
	_check(player.controls.move == Vector2.ZERO and not player.controls.fire and not player.controls.sprint, "the polled state is cleared")
	_check(player.controls.look == Vector2.ZERO, "the look is cleared")
	player._unhandled_input(_motion(MOTION))
	_check(player.rotation.y == 0.0 and player.camera_pivot.rotation.x == 0.0, "mouse motion does nothing")
	player._unhandled_input(_action_event(&"reload"))
	_check(not player.controls.reload_pressed, "no edge is recorded")
	Input.action_press("move_forward")
	var start := player.global_position
	await _ticks(10)
	var moved := player.global_position - start
	moved.y = 0.0
	_check(moved.length() < 0.05, "a held key does not move the soldier (%.3f m)" % moved.length())
	Input.action_release("move_forward")
	player.input_enabled = true


func _test_edges() -> void:
	print("\n-- One-shot edges act once")
	_stand_player()
	await _ticks(5)
	var rifle_state := player.weapons.states[0]
	rifle_state.in_mag = 10
	player._unhandled_input(_action_event(&"reload"))
	_check(rifle_state.is_reloading(), "reload starts a reload")
	_check(not player.controls.reload_pressed, "the reload edge is cleared after acting")
	var rounds := rifle_state.total_rounds()
	player._unhandled_input(_action_event(&"reload"))
	_check(rifle_state.is_reloading() and rifle_state.total_rounds() == rounds, "a second press does not restart or lose rounds")
	await _seconds(0.1)
	player.weapons.cancel_reload()

	player._unhandled_input(_action_event(&"weapon_2"))
	_check(player.weapons.active_slot == 1 and player.controls.weapon_slot == 0, "weapon_2 selects the launcher once")
	player._unhandled_input(_action_event(&"weapon_1"))
	_check(player.weapons.active_slot == 0 and player.controls.weapon_slot == 0, "weapon_1 selects the rifle")

	var y0 := player.global_position.y
	Input.action_press("jump")
	await _ticks(1)
	_check(not player.controls.jump_pressed, "the jump edge is cleared by the tick that acts on it")
	var peak := y0
	for i in range(8):
		await _ticks(1)
		peak = maxf(peak, player.global_position.y)
	Input.action_release("jump")
	_check(peak > y0 + 0.2, "jump leaves the ground (+%.2f m)" % (peak - y0))
	await _seconds(2.0)
	# A held key is one jump: after landing there has been no second hop while held
	_stand_player()
	await _ticks(10)
	Input.action_press("jump")
	var apexes := 0
	var last_vy := 0.0
	for i in range(90):
		await _ticks(1)
		if last_vy > 0.0 and player.velocity.y <= 0.0:
			apexes += 1
		last_vy = player.velocity.y
	Input.action_release("jump")
	_check(apexes == 1, "holding jump hops once (%d apexes)" % apexes)


func _test_bot() -> void:
	print("\n-- A bot-flagged soldier")
	_stand_player()
	var hud := _find("GameHUD") as GameHUD
	var local_before: Object = hud.local_player if hud else null
	var cam_before := root.get_viewport().get_camera_3d()
	var participants_before := mm.get_participants().size()

	bot = (load(PLAYER_SCENE) as PackedScene).instantiate() as PlayerController
	bot.is_bot = true
	bot.display_name = "Bot 1"
	bot.name = "Bot_1"
	bot.team = Teams.OPFOR
	map.add_child(bot)
	await _ticks(3)

	var p := mm.participant_for(bot)
	_check(p != null and bot.participant == p, "the bot registers a participant")
	_check(p != null and p.is_bot and not p.is_local, "participant.is_bot is true and is_local is false")
	_check(p != null and p.display_name == "Bot 1", "the participant carries the display name")
	_check(mm.get_participants().size() == participants_before + 1, "exactly one participant was added")
	_check(hud == null or hud.local_player == local_before, "the bot never called hud.set_local_player")
	_check(bot.hud == null, "the bot holds no HUD")
	_check(root.get_viewport().get_camera_3d() == cam_before and not bot.camera.current, "the bot does not own the current camera")
	_check(player.camera.current, "the human's camera is current")
	_check(not bot.is_alive(), "a bot waits dead for the director when the match does not deploy on join")
	_check(_find("Player") == player, "find_child(\"Player\") still resolves to the human")

	bot._brain.body = null  # This suite tests the controls path alone: the brain (bots_test) stays silent
	bot.spawn_at(Transform3D(Basis(), BOT_POS), Teams.OPFOR, 0)
	await _ticks(5)
	var shots: Array = [0]
	bot.weapons.fired.connect(func(_slot: int) -> void: shots[0] += 1)
	var bot_start := bot.global_position
	var player_start := player.global_position
	var yaw := bot.rotation.y
	Input.action_press("fire")
	Input.action_press("move_forward")
	Input.action_press("sprint")
	await _ticks(30)
	var moved := bot.global_position - bot_start
	moved.y = 0.0
	_check(moved.length() < 0.05, "the Input map does not move a bot (%.3f m)" % moved.length())
	_check(shots[0] == 0, "the Input map does not make a bot fire")
	_check(is_equal_approx(bot.rotation.y, yaw), "the Input map does not turn a bot")
	_check(bot.controls.move == Vector2.ZERO and not bot.controls.fire, "the bot's controls stay empty")
	var human_moved := player.global_position - player_start
	human_moved.y = 0.0
	_check(human_moved.length() > 1.0, "the human still moves with the same keys (%.2f m)" % human_moved.length())
	_release_all()

	# The common path acts on the controls a brain would fill
	bot.rotation.y = 0.0
	bot_start = bot.global_position
	bot.controls.move = Vector2(0, -1)
	await _ticks(30)
	bot.controls.move = Vector2.ZERO
	moved = bot.global_position - bot_start
	moved.y = 0.0
	_check(moved.length() > 1.8 and moved.length() < 2.8 and moved.z < -1.5, "controls.move drives a bot like the human (%.2f m)" % moved.length())
	bot.controls.add_look(0.5, 0.25)
	await _ticks(2)
	_check(is_equal_approx(bot.rotation.y, -0.5) and is_equal_approx(bot.camera_pivot.rotation.x, -0.25), "controls.look turns a bot's body and camera pivot")
	bot.controls.fire = true
	await _seconds(0.5)
	bot.controls.fire = false
	_check(shots[0] > 0, "controls.fire makes a bot shoot (%d shots)" % shots[0])
	bot.controls.fire = true
	bot.queue_free()
	await _ticks(3)
