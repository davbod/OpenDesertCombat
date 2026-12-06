## Headless test for the hit flash, the death fade with the killer's name, and the spectator
## view: DamageOverlay (driven by hand), the live hit / kill / respawn flow through GameUI and
## the HUD, killer attribution (bot, human, nobody), SpectatorCamera's hotspot choice and its
## height and pitch limits at several terrain heights, and leaving the death view (Space,
## Enter, the respawn timer, a deploy, a respawn mid-fade, pause, Change team / kit, round end).
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/death_feedback_test.gd
## Exits non-zero if any check fails. Helpers live in test_base.gd. Bots stay off.

extends "res://tests/test_base.gd"

const EPS := 0.01

var ui: GameUI
var hud: GameHUD
var player: PlayerController
var match_mgr: MatchManager
var conquest: ConquestManager
var deploy: DeployScreen
var overlay: DamageOverlay
var spectator: SpectatorCamera
var deploy_layer: CanvasLayer


func _run() -> void:
	if not _load_map(TEST_DESERT):
		_finish()
		return
	ui = _find("GameUI") as GameUI
	hud = _find("GameHUD") as GameHUD
	player = _find("Player") as PlayerController
	match_mgr = _find("MatchManager") as MatchManager
	conquest = _find("ConquestManager") as ConquestManager
	deploy = _find("DeployScreen") as DeployScreen
	if not (ui and hud and player and match_mgr and conquest and deploy):
		_fail("test_desert.tscn is missing a required node")
		_finish()
		return
	overlay = hud.get_damage_overlay()
	spectator = ui.spectator
	deploy_layer = deploy.get_parent() as CanvasLayer
	if not (overlay and spectator and deploy_layer):
		_fail("the HUD has no damage overlay or GameUI no spectator camera")
		_finish()
		return
	match_mgr.settings.respawn_time = 0.0
	await _ticks(5)

	_test_structure()
	await _test_overlay_unit()
	_test_death_lines()
	_test_clamp_units()
	await _test_rooftop()
	await _test_live_hit_and_kill()
	await _test_killer_identity()
	await _test_spectator()
	await _test_leave_by_keys()
	await _test_leave_by_timer_and_deploy()
	await _test_respawn_mid_fade()
	await _test_pause_and_change_kit()
	await _test_round_end_while_spectating()
	_finish()


## --- Helpers ---

## A fake soldier registered through the match, standing at `pos`.
func _add_fake(display_name: String, team: int, pos: Vector3, is_bot: bool = true) -> Participant:
	var actor := _make_actor(team)
	actor.global_position = pos
	var p := match_mgr.register(actor, display_name, team)
	p.is_bot = is_bot
	return p


## Deploys the player again (respawn time 0) and waits for the world to settle.
func _ensure_alive() -> void:
	match_mgr.settings.respawn_time = 0.0
	if not ui.participant.alive:
		deploy.confirm()
		await _ticks(3)
	await _frames(4)


func _kill_by(attacker: Node3D) -> void:
	player.health_component.take_damage(1000.0, attacker)
	await _frames(1)


## Waits (in physics ticks) until `cond` holds, up to `timeout` seconds. Returns whether it did.
func _wait_for(cond: Callable, timeout: float) -> bool:
	for i in range(ceili(timeout * Engine.physics_ticks_per_second)):
		if cond.call():
			return true
		await _ticks(1)
	return bool(cond.call())


func _enemy_actor() -> Node3D:
	return _make_actor(Teams.enemy_of(player.team))


func _key(action: StringName) -> void:
	_send_action(action, true)
	_send_action(action, false)
	await _frames(1)


func _new_overlay() -> DamageOverlay:
	var o := DamageOverlay.new()
	root.add_child(o)
	o.set_process(false)
	return o


func _participant(display_name: String, team: int) -> Participant:
	var p := Participant.new()
	p.display_name = display_name
	p.team = team
	return p


func _pitch_deg(cam: Camera3D) -> float:
	return rad_to_deg(asin(clampf(-cam.global_transform.basis.z.y, -1.0, 1.0)))


func _ground_below(pos: Vector3) -> float:
	var query := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 2000.0, Vector3(pos.x, -500.0, pos.z), 1)
	var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
	return (hit["position"] as Vector3).y if not hit.is_empty() else 0.0


## --- Tests ---

func _test_structure() -> void:
	print("\n-- The overlay and the spectator camera exist once, where the contract puts them")
	_check(hud.get_child(hud.get_child_count() - 1) == overlay, "the overlay is the HUD's last child")
	_check(overlay.mouse_filter == Control.MOUSE_FILTER_IGNORE and overlay.tint.mouse_filter == Control.MOUSE_FILTER_IGNORE,
		"the overlay takes no mouse")
	_check(overlay.get_state() == DamageOverlay.State.CLEAR and not overlay.visible, "clear and hidden at the start")
	var cameras := ui.find_children("*", "SpectatorCamera", true, false)
	_check(cameras.size() == 1 and cameras[0] == spectator and spectator.get_parent() == ui, "exactly one SpectatorCamera, under GameUI")
	_check(spectator.process_mode == Node.PROCESS_MODE_PAUSABLE and not spectator.current and not spectator.is_processing(),
		"pausable, not current, not processing")
	_check(get_first_camera() == player.camera, "the player's camera has the view")
	_check(overlay.headline.get_theme_font_size("font_size") == 28 and overlay.killer_label.get_theme_font_size("font_size") == 48
		and overlay.hint.get_theme_font_size("font_size") == 24, "headline 28 px, killer 48 px, hint 24 px")


func get_first_camera() -> Camera3D:
	return player.get_viewport().get_camera_3d()


func _test_overlay_unit() -> void:
	print("\n-- Overlay: the flash is strong red, at least 2 frames and 40 ms, a second hit restarts it")
	var o := _new_overlay()
	o.flash_hit()
	_check(o.visible and o.get_state() == DamageOverlay.State.FLASH, "a hit shows the flash")
	_check(is_equal_approx(o.get_tint_color().a, DamageOverlay.HIT_COLOR.a), "at the hit colour")
	var hc := DamageOverlay.HIT_COLOR
	_check(hc.r >= 0.95 and hc.g <= 0.05 and hc.b <= 0.05 and hc.a >= 0.6 and hc.a <= 0.7, "the tint is nearly pure red at 0.6-0.7 alpha")
	_check(o.hit_edge.visible and o.hit_edge.modulate.a > hc.a, "the red edge vignette shows and is stronger than the centre tint")
	o._process(0.02)
	_check(o.visible, "still up after the 1st frame")
	o._process(0.02)
	_check(o.visible, "still up after the 2nd frame (40 ms reached)")
	o._process(0.02)
	_check(not o.visible and o.get_state() == DamageOverlay.State.CLEAR and not o.hit_edge.visible, "gone after the 3rd")
	o.flash_hit()
	o._process(0.02)
	o.flash_hit()
	o._process(0.02)
	o._process(0.02)
	_check(o.visible, "a second hit mid-flash restarted the count")
	o._process(0.02)
	_check(not o.visible, "and then it ends")
	o.flash_hit()
	var frames_120 := 0
	while o.visible and frames_120 < 20:
		o._process(1.0 / 120.0)
		frames_120 += 1
	_check(frames_120 >= 6 and frames_120 <= 7, "at 120 Hz the flash lasts 5 rendered frames, about 40 ms (%d process calls)" % frames_120)

	print("\n-- Overlay: the death fade is red to black in 1 s and fires faded_out once")
	var fired := [0]
	o.faded_out.connect(func() -> void: fired[0] += 1)
	o.flash_hit()
	o.show_death("YOU DIED", "KILLED BY Bot 3")
	o._process(0.016)
	_check(o.get_state() == DamageOverlay.State.DYING, "the flash was replaced by the death fade")
	o.show_death("YOU DIED", "KILLED BY Bot 3")
	var c0 := o.get_tint_color()
	_check(is_equal_approx(c0.a, 0.55) and is_equal_approx(c0.r, 0.7), "t = 0: alpha 0.55, red 0.7")
	o._process(0.5)
	var c1 := o.get_tint_color()
	_check(absf(c1.a - 0.775) < EPS and c1.r < c0.r and c1.r > 0.0, "t = 0.5: alpha about 0.78, red falling (%s)" % c1)
	_check(fired[0] == 0, "not faded out yet")
	o._process(0.5)
	var c2 := o.get_tint_color()
	_check(o.get_state() == DamageOverlay.State.BLACK and is_equal_approx(c2.a, 1.0) and c2.r == 0.0 and c2.g == 0.0,
		"t = 1: opaque black")
	_check(fired[0] == 1, "faded_out fired")
	o._process(0.5)
	_check(fired[0] == 1, "faded_out fires exactly once")
	o.flash_hit()
	_check(o.get_state() == DamageOverlay.State.BLACK, "a hit does not disturb the death view")
	_check(o.headline.visible and o.killer_label.visible and o.killer_label.text == "KILLED BY Bot 3", "headline and killer line shown")

	print("\n-- Overlay: the reveal fades to the hint and nothing else")
	o.set_hint("hint text")
	o.reveal()
	o._process(0.25)
	_check(absf(o.get_tint_color().a - 0.5) < EPS, "halfway: alpha 0.5")
	o._process(0.25)
	_check(o.get_state() == DamageOverlay.State.SPECTATING and o.get_tint_color().a == 0.0 and not o.tint.visible,
		"after 0.5 s: alpha 0, tint hidden")
	_check(o.hint.visible and not o.headline.visible and not o.killer_label.visible, "only the hint remains")
	o.clear()
	_check(o.get_state() == DamageOverlay.State.CLEAR and not o.visible and o.headline.text.is_empty(), "clear() resets")

	print("\n-- Overlay: no killer gives the big headline alone")
	o.show_death("YOU DIED", "")
	_check(o.headline.get_theme_font_size("font_size") == 48 and not o.killer_label.visible, "48 px headline, no killer label")
	o.queue_free()


func _test_death_lines() -> void:
	print("\n-- Killer lines")
	var me := _participant("Me", Teams.USMC)
	var bot := _participant("Bot 3", Teams.OPFOR)
	var rival := _participant("Rival", Teams.OPFOR)
	var mate := _participant("Mate", Teams.USMC)
	_check(DamageOverlay.death_lines(me, bot) == PackedStringArray(["YOU DIED", "KILLED BY Bot 3"]), "bot killer")
	_check(DamageOverlay.death_lines(me, rival) == PackedStringArray(["YOU DIED", "KILLED BY Rival"]), "human killer")
	_check(DamageOverlay.death_lines(me, null) == PackedStringArray(["YOU DIED", ""]), "no killer")
	_check(DamageOverlay.death_lines(me, me) == PackedStringArray(["YOU DIED", ""]), "suicide")
	_check(DamageOverlay.death_lines(me, mate) == PackedStringArray(["YOU DIED", "KILLED BY Mate (TEAMMATE)"]), "teamkill")


func _test_clamp_units() -> void:
	print("\n-- Height clamp at several terrain heights")
	var d := SpectatorCamera.ORBIT_DISTANCE
	var cap := minf(SpectatorCamera.MAX_AGL, d * tan(deg_to_rad(SpectatorCamera.MAX_PITCH_DEG)))
	var ok := true
	for g: float in [0.0, 35.0, -20.0, 200.0]:
		for desired: float in [g - 500.0, g, g + 20.0, g + 1000.0]:
			var y := SpectatorCamera.clamp_height(desired, g, d)
			if y < g + 3.0 - EPS or y > g + cap + EPS:
				ok = false
	_check(ok, "the height stays within [ground + 3, ground + min(50, d tan 50)]")
	_check(is_equal_approx(SpectatorCamera.clamp_height(1000.0, 0.0, 200.0), 50.0), "never above 50 m, however far")
	_check(is_equal_approx(SpectatorCamera.clamp_height(1000.0, 0.0, d), cap) and cap < 50.0, "close in, the pitch cap is lower (%.1f)" % cap)
	_check(SpectatorCamera.clamp_height(-9.0, 0.0, 1.0) >= 3.0 - EPS, "a tiny distance still keeps 3 m")

	print("\n-- Pitch clamp")
	var cam := Vector3(0.0, 20.0, 0.0)
	var targets: Array[Vector3] = [
		Vector3(0.0, 80.0, -30.0), Vector3(0.0, -100.0, -30.0), Vector3(0.0, -50.0, 0.0), Vector3(0.0, 90.0, 0.0),
		Vector3(30.0, 21.0, 0.0),
	]
	var worst := 0.0
	var valid := true
	for t in targets:
		var b := SpectatorCamera.view_basis(cam, t)
		var pitch := rad_to_deg(asin(clampf(-b.z.y, -1.0, 1.0)))
		worst = maxf(worst, absf(pitch))
		if absf(b.determinant() - 1.0) > EPS or not b.z.is_finite():
			valid = false
	_check(worst <= SpectatorCamera.MAX_PITCH_DEG + EPS, "looking up 60 m, straight down or straight up: |pitch| <= 50 (%.2f)" % worst)
	_check(valid, "every case gives a valid basis")
	var level := SpectatorCamera.view_basis(Vector3.ZERO, Vector3(0.0, 0.0, -10.0))
	_check((-level.z).distance_to(Vector3(0, 0, -1)) < EPS, "a level target faces it (-Z)")
	var east := SpectatorCamera.view_basis(Vector3.ZERO, Vector3(10.0, 0.0, 0.0))
	_check((-east.z).distance_to(Vector3(1, 0, 0)) < EPS, "yaw follows the flat direction (+X)")
	var p := SpectatorCamera.orbit_point(Vector3(10.0, 5.0, 10.0), 0.0, 30.0)
	_check(p.distance_to(Vector3(10.0, 0.0, 40.0)) < EPS, "orbit_point is the flat point only")

	print("\n-- Hotspot choice")
	var lone: Array[Dictionary] = []
	for i in range(5):
		lone.append({"pos": Vector3(i, 0, 0), "team": Teams.USMC})
	_check(not bool(SpectatorCamera.find_hotspot(lone)["found"]), "one side only: not found")
	var empty: Array[Dictionary] = []
	_check(not bool(SpectatorCamera.find_hotspot(empty)["found"]), "nobody: not found")
	var mixed: Array[Dictionary] = []
	for i in range(3):
		mixed.append({"pos": Vector3(-50.0 + i, 0, -50.0), "team": Teams.USMC})
		mixed.append({"pos": Vector3(-50.0, 0, -50.0 + i), "team": Teams.OPFOR})
	for i in range(5):
		mixed.append({"pos": Vector3(0.0, 0, 20.0 + i), "team": Teams.USMC})
	var hot := SpectatorCamera.find_hotspot(mixed)
	_check(bool(hot["found"]) and Vector3(hot["centre"]).distance_to(Vector3(-49.5, 0, -49.5)) < 2.0 and is_equal_approx(float(hot["score"]), 36.0),
		"the 3 v 3 fight beats five soldiers alone (score %s)" % hot["score"])
	# Two equal fights far apart: the first in input order wins, and swapping the order swaps the winner
	var fight_a: Array[Dictionary] = [
		{"pos": Vector3(0, 0, 0), "team": Teams.USMC}, {"pos": Vector3(2, 0, 0), "team": Teams.OPFOR},
	]
	var fight_b: Array[Dictionary] = [
		{"pos": Vector3(500, 0, 0), "team": Teams.USMC}, {"pos": Vector3(502, 0, 0), "team": Teams.OPFOR},
	]
	var ab: Array[Dictionary] = fight_a + fight_b
	var ba: Array[Dictionary] = fight_b + fight_a
	_check(Vector3(SpectatorCamera.find_hotspot(ab)["centre"]).x < 100.0, "a tie goes to the first fight")
	_check(Vector3(SpectatorCamera.find_hotspot(ba)["centre"]).x > 100.0, "and follows the input order")
	_check(Vector3(SpectatorCamera.find_hotspot(ab)["centre"]) == Vector3(SpectatorCamera.find_hotspot(ab)["centre"]), "repeatable")
	var far: Array[Dictionary] = [
		{"pos": Vector3(0, 0, 0), "team": Teams.USMC}, {"pos": Vector3(200, 0, 0), "team": Teams.OPFOR},
	]
	_check(not bool(SpectatorCamera.find_hotspot(far)["found"]), "the two sides must be within the radius of each other")


func _test_rooftop() -> void:
	print("\n-- A roof counts as ground")
	var roof := StaticBody3D.new()
	roof.collision_layer = SpectatorCamera.GROUND_MASK
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(20, 2, 20)
	shape.shape = box
	roof.add_child(shape)
	map.add_child(roof)
	roof.global_position = Vector3(900.0, 24.0, 900.0)  # top face at y = 25
	await _ticks(3)
	var g := spectator.ground_height_at(900.0, 900.0)
	_check(absf(g - 25.0) < 0.1, "the ground ray lands on the roof (%.2f)" % g)
	_check(SpectatorCamera.clamp_height(0.0, g, SpectatorCamera.ORBIT_DISTANCE) >= g + 3.0 - EPS, "the camera stays at least 3 m above the roof")
	_check(spectator.ground_height_at(-900.0, -900.0) < 5.0, "open ground is low")
	roof.queue_free()


func _test_live_hit_and_kill() -> void:
	print("\n-- A non-lethal hit flashes; the killing blow starts the fade, not a flash")
	_check(overlay.get_state() == DamageOverlay.State.CLEAR, "clear before")
	player.health_component.take_damage(10.0, _enemy_actor())
	_check(overlay.get_state() == DamageOverlay.State.FLASH and overlay.visible, "a 10 damage hit flashes")
	await _frames(4)
	_check(overlay.get_state() == DamageOverlay.State.CLEAR, "clear again within 4 frames")

	var bot_p := _add_fake("Bot 3", Teams.enemy_of(player.team), Vector3(300, 0, 300), true)
	player.health_component.take_damage(1000.0, bot_p.actor)
	_check(overlay.get_state() == DamageOverlay.State.DYING, "the killing blow is DYING, not a flash")
	await _frames(2)
	_check(overlay.get_state() == DamageOverlay.State.DYING, "and was never CLEAR in between")
	_check(overlay.killer_label.text == "KILLED BY Bot 3" and overlay.killer_label.visible, "the killer is named: \"%s\"" % overlay.killer_label.text)
	_check(deploy.is_open() and not deploy_layer.visible, "the deploy screen is open but its layer is hidden")
	_check(not hud.crosshair.visible and not hud.weapon_panel.visible and not hud.interact_prompt.visible,
		"crosshair, weapon panel and prompt are hidden while dead")
	_check(ui.get_death_view() == GameUI.DeathView.FADING, "GameUI is fading")
	player.health_component.take_damage(5.0, _enemy_actor())
	_check(overlay.get_state() == DamageOverlay.State.DYING, "a hit on a dead soldier is ignored")
	await _ensure_alive()
	_check(overlay.get_state() == DamageOverlay.State.CLEAR and deploy_layer.visible and ui.get_death_view() == GameUI.DeathView.NONE,
		"deploying clears the overlay and shows the layer")
	_check(hud.crosshair.visible, "the crosshair is back")


func _test_killer_identity() -> void:
	print("\n-- Killer identity")
	var rival := _add_fake("Rival", Teams.enemy_of(player.team), Vector3(310, 0, 300), false)
	await _kill_by(rival.actor)
	_check(overlay.killer_label.text == "KILLED BY Rival", "a human killer: \"%s\"" % overlay.killer_label.text)
	await _ensure_alive()

	var reason := match_mgr.request_suicide(ui.participant)
	_check(reason.is_empty(), "suicide accepted")
	await _frames(1)
	_check(overlay.get_state() == DamageOverlay.State.DYING and overlay.headline.text == "YOU DIED" and not overlay.killer_label.visible
		and overlay.killer_label.text.is_empty(), "suicide: YOU DIED, no killer line")
	await _ensure_alive()

	player.health_component.take_damage(1000.0, null)
	await _frames(1)
	_check(overlay.get_state() == DamageOverlay.State.DYING and overlay.headline.text == "YOU DIED" and overlay.killer_label.text.is_empty(),
		"no attacker: YOU DIED")
	await _ensure_alive()

	# A vehicle crew resolves to its member
	var tank := _make_actor(Teams.enemy_of(player.team))
	var gunner := _add_fake("Gunner", Teams.enemy_of(player.team), Vector3(320, 0, 300), true)
	tank.set_script(null)
	var script := GDScript.new()
	script.source_code = "extends Node3D\nvar team: int = 0\nvar occupant: Object = null\n"
	script.reload()
	tank.set_script(script)
	tank.set("team", Teams.enemy_of(player.team))
	tank.set("occupant", gunner.actor)
	await _kill_by(tank)
	_check(overlay.killer_label.text == "KILLED BY Gunner", "a vehicle kill names its crew: \"%s\"" % overlay.killer_label.text)
	await _ensure_alive()


func _test_spectator() -> void:
	print("\n-- The spectator view: busiest mixed fight, within the height and pitch limits")
	match_mgr.settings.respawn_time = 60.0
	var team := player.team
	var enemy := Teams.enemy_of(team)
	for i in range(3):
		_add_fake("Cluster A%d" % i, team, Vector3(-50.0 + float(i) * 2.0, 0.0, -50.0))
		_add_fake("Cluster B%d" % i, enemy, Vector3(-50.0, 0.0, -48.0 + float(i) * 2.0))
	for i in range(5):
		_add_fake("Alone %d" % i, Teams.USMC, Vector3(0.0, 0.0, 20.0 + float(i)))
	# The whole of the other team is in the cluster, so the lone five must be USMC and the
	# cluster mixed: that holds whichever team the player is on
	var killer := _add_fake("Bot 7", enemy, Vector3(400.0, 0.0, 400.0))
	await _kill_by(killer.actor)
	_check(not spectator.current and get_first_camera() != spectator, "not spectating at once")
	var started := _elapsed()
	var got := await _wait_for(func() -> bool: return get_first_camera() == spectator, 2.5)
	_check(got, "the spectator camera takes the view after the fade")
	_check(_elapsed() - started >= 0.8, "not before the fade is over (%.2f s)" % (_elapsed() - started))
	await _wait_for(func() -> bool: return overlay.get_state() == DamageOverlay.State.SPECTATING, 1.5)
	await _ticks(20)
	_check(ui.get_death_view() == GameUI.DeathView.SPECTATING, "GameUI is spectating")
	var centre := spectator.get_target_centre()
	_check(centre.distance_to(Vector3(-50.0, 0.0, -49.0)) < 15.0, "the view is on the 3 v 3 cluster (%s)" % centre)
	var agl := spectator.global_position.y - _ground_below(spectator.global_position)
	_check(agl >= SpectatorCamera.MIN_AGL - EPS and agl <= SpectatorCamera.MAX_AGL + EPS, "height above ground %.1f m is within [3, 50]" % agl)
	_check(absf(_pitch_deg(spectator)) <= SpectatorCamera.MAX_PITCH_DEG + 0.1, "pitch %.1f is within 50" % _pitch_deg(spectator))
	_check(overlay.hint.visible and overlay.hint.text.begins_with("KILLED BY Bot 7"), "the hint starts with the killer: \"%s\"" % overlay.hint.text)
	_check(overlay.hint.text.contains("Deploy in") and overlay.hint.text.contains("[SPACE]"), "and shows the countdown and the key")
	_check(not deploy_layer.visible and deploy.is_open(), "the deploy layer stays hidden while spectating")
	_check(overlay.get_state() == DamageOverlay.State.SPECTATING and not overlay.tint.visible, "the black has lifted")
	# The view keeps its limits as it orbits
	var moved := spectator.global_position
	await _seconds(2.0)
	var worst_agl := 0.0
	var worst_pitch := 0.0
	for i in range(10):
		await _ticks(6)
		worst_agl = maxf(worst_agl, spectator.global_position.y - _ground_below(spectator.global_position))
		worst_pitch = maxf(worst_pitch, absf(_pitch_deg(spectator)))
	_check(spectator.global_position.distance_to(moved) > 0.5, "the camera orbits")
	_check(worst_agl <= SpectatorCamera.MAX_AGL + EPS and worst_pitch <= SpectatorCamera.MAX_PITCH_DEG + 0.1,
		"limits hold while orbiting (agl %.1f, pitch %.1f)" % [worst_agl, worst_pitch])
	await _ensure_alive_after_spectating()


## Deploys from the spectator view (the deploy layer comes back first, as a player would).
func _ensure_alive_after_spectating() -> void:
	ui.show_deploy_screen()
	await _ensure_alive()


func _test_leave_by_keys() -> void:
	print("\n-- Space, Enter and a click bring the deploy screen back")
	match_mgr.settings.respawn_time = 60.0
	for action: StringName in [&"jump", &"ui_accept", &"fire"]:
		await _kill_by(_enemy_actor())
		var got := await _wait_for(func() -> bool: return ui.get_death_view() == GameUI.DeathView.SPECTATING, 2.5)
		_check(got, "%s: spectating" % action)
		await _key(action)
		_check(deploy_layer.visible and ui.get_death_view() == GameUI.DeathView.DEPLOY, "%s shows the deploy layer" % action)
		_check(overlay.get_state() == DamageOverlay.State.CLEAR, "%s: the overlay is cleared" % action)
		_check(get_first_camera() == spectator, "%s: the spectator stays as the background" % action)
		await _ensure_alive()
	# A key during the fade does nothing: the view is not spectating yet
	await _kill_by(_enemy_actor())
	await _key(&"jump")
	_check(not deploy_layer.visible and ui.get_death_view() == GameUI.DeathView.FADING, "a key during the fade is ignored")
	await _ensure_alive()


func _test_leave_by_timer_and_deploy() -> void:
	print("\n-- The respawn timer brings the deploy layer back by itself; deploying returns the player's camera")
	match_mgr.settings.respawn_time = 2.0
	await _kill_by(_enemy_actor())
	var started := _elapsed()
	var got := await _wait_for(func() -> bool: return deploy_layer.visible, 4.0)
	var took := _elapsed() - started
	_check(got and took >= 1.4 and took <= 3.0, "the layer returned on its own after %.2f s" % took)
	_check(ui.get_death_view() == GameUI.DeathView.DEPLOY and overlay.get_state() == DamageOverlay.State.CLEAR, "in DEPLOY, overlay clear")
	_check(spectator.current and spectator.is_active(), "the spectator was current behind the screen")
	deploy.confirm()
	await _ticks(3)
	_check(get_first_camera() == player.camera, "deploying gives the view back to the player's camera")
	_check(overlay.get_state() == DamageOverlay.State.CLEAR and not spectator.is_processing() and not spectator.current,
		"overlay clear, spectator stopped")
	_check(deploy_layer.visible and ui.get_death_view() == GameUI.DeathView.NONE, "the layer is visible, no death view")


func _test_respawn_mid_fade() -> void:
	print("\n-- Respawning during the fade never shows the spectator")
	match_mgr.settings.respawn_time = 0.0
	await _kill_by(_enemy_actor())
	await _seconds(0.3)
	_check(overlay.get_state() == DamageOverlay.State.DYING, "still fading 0.3 s in")
	deploy.confirm()
	await _ticks(2)
	_check(overlay.get_state() == DamageOverlay.State.CLEAR, "the deploy cleared the overlay")
	var spectated := false
	for i in range(14):
		await _ticks(5)
		if spectator.current or spectator.is_active() or get_first_camera() == spectator:
			spectated = true
	_check(not spectated and get_first_camera() == player.camera, "1.2 s later the camera is still the player's")


func _test_pause_and_change_kit() -> void:
	print("\n-- Pause freezes the fade; Change team / kit shows the deploy layer")
	match_mgr.settings.respawn_time = 60.0
	await _kill_by(_enemy_actor())
	await _seconds(0.3)
	ui.open_pause_menu()
	await _frames(2)
	var frozen := overlay.get_tint_color()
	await create_timer(0.6, true).timeout
	_check(paused and overlay.get_state() == DamageOverlay.State.DYING and overlay.get_tint_color() == frozen,
		"the fade stands still while paused")
	ui.close_pause_menu()
	var got := await _wait_for(func() -> bool: return ui.get_death_view() == GameUI.DeathView.SPECTATING, 2.5)
	_check(got, "the fade finishes after resuming")
	ui.open_pause_menu()
	ui.open_change_team_kit()
	await _frames(2)
	_check(deploy_layer.visible and ui.get_death_view() == GameUI.DeathView.DEPLOY and deploy.is_open(),
		"Change team / kit shows the deploy layer")
	_check(not paused, "and the pause menu is closed")
	await _ensure_alive()


func _test_round_end_while_spectating() -> void:
	print("\n-- A round end clears the overlay and shows what is behind it")
	match_mgr.settings.respawn_time = 60.0
	ui.round_end_delay = 0.0
	await _kill_by(_enemy_actor())
	var got := await _wait_for(func() -> bool: return ui.get_death_view() == GameUI.DeathView.SPECTATING, 2.5)
	_check(got, "spectating")
	conquest.tickets[Teams.USMC] = 1
	conquest.on_player_killed(Teams.USMC)
	await _frames(2)
	_check(match_mgr.round_over, "the round ended")
	_check(overlay.get_state() == DamageOverlay.State.CLEAR and not overlay.visible, "the overlay is clear")
	_check(deploy_layer.visible and ui.get_death_view() == GameUI.DeathView.NONE, "the deploy layer is visible again")
	_check(get_first_camera() == spectator, "the fight stays on screen behind the banner")
