## Headless test for Sprint 4.3 — the deploy screen and the map overview, with deploy_on_join:
## join state and team balance, kit cards, team / kit / spawn selection (only the chosen
## buttons show as selected), MapArea bounds and the overview's geometry, picking a spawn by
## clicking the map, deploying and reopening with the choices kept, a captured flag appearing
## (several spawns on one flag fan out), a lost flag falling back to the main base, the queued
## deploy, CHANGE mode, the fallback bounds without a MapArea, and the minimap (follow) mode.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/deploy_screen_test.gd
## Exits non-zero if any check fails. Helpers live in test_base.gd.

extends "res://tests/test_base.gd"

const MAP_PX := Vector2(800, 800)  ## Overview size the geometry checks use

var ui: GameUI
var player: PlayerController
var match_mgr: MatchManager
var deploy: DeployScreen
var overview: MapOverview
var area: MapArea
var alpha: CapturePoint
var base_usmc: CapturePoint
var base_opfor: CapturePoint
var spawn_usmc: SpawnPoint
var spawn_opfor: SpawnPoint
var spawn_alpha: SpawnPoint
var requests: Array = []  # [team, kit_id, spawn] per deploy_requested
var clicks: Array = []  # spawns from overview.spawn_clicked


func _run() -> void:
	var s := MatchSettings.new()
	s.deploy_on_join = true
	s.respawn_time = 1.0
	if not _load_map(TEST_DESERT, s):
		_finish()
		return
	ui = _find("GameUI") as GameUI
	player = _find("Player") as PlayerController
	match_mgr = _find("MatchManager") as MatchManager
	deploy = _find("DeployScreen") as DeployScreen
	area = _find("MapArea") as MapArea
	alpha = _find("CapturePointAlpha") as CapturePoint
	base_usmc = _find("BaseUSMC") as CapturePoint
	base_opfor = _find("BaseOPFOR") as CapturePoint
	spawn_usmc = _find("SpawnUSMC") as SpawnPoint
	spawn_opfor = _find("SpawnOPFOR") as SpawnPoint
	spawn_alpha = _find("SpawnAlpha") as SpawnPoint
	if not (ui and player and match_mgr and deploy and area and alpha and base_usmc and base_opfor
			and spawn_usmc and spawn_opfor and spawn_alpha):
		_fail("test_desert.tscn is missing a required node")
		_finish()
		return
	overview = deploy.overview
	alpha.capture_time = 1.0
	deploy.deploy_requested.connect(func(t: int, k: int, sp: SpawnPoint) -> void: requests.append([t, k, sp]))
	overview.spawn_clicked.connect(func(sp: SpawnPoint) -> void: clicks.append(sp))
	await _ticks(5)

	_test_join()
	_test_map_area_and_geometry()
	_test_choose_opfor_and_click()
	await _test_deploy_and_reopen()
	await _test_queued_deploy()
	await _test_capture_alpha()
	await _test_lost_flag()
	await _test_change_mode()
	_test_team_balance()
	await _test_fallback_bounds()
	await _test_minimap()
	_finish()


# --- Helpers ---

func _pressed(buttons: Array) -> Array:
	return buttons.filter(func(b: Button) -> bool: return b.button_pressed)


func _kit_buttons() -> Array:
	var result: Array = []
	for kit in Kits.ALL:
		result.append(deploy.get_kit_button(kit["id"] as int))
	return result


## Every Label text under `node`, joined.
func _texts(node: Node) -> String:
	var parts: PackedStringArray = []
	for label in node.find_children("*", "Label", true, false):
		parts.append((label as Label).text)
	return " | ".join(parts)


## A left click on the overview at `at` (control coordinates), as the GUI would deliver it.
func _click(at: Vector2) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = at
	overview._gui_input(ev)


## Kills the player with an enemy's shot (friendly fire is off).
func _kill() -> void:
	player.health_component.take_damage(1000.0, _make_actor(Teams.enemy_of(player.team)))
	await _frames(1)
	ui.show_deploy_screen()  # the Space path: the death view hides the deploy layer until then


## Waits (in physics ticks) until `cond` holds, up to `timeout` seconds. Returns whether it did.
func _wait_for(cond: Callable, timeout: float) -> bool:
	var ticks := ceili(timeout * Engine.physics_ticks_per_second)
	for i in range(ticks):
		if cond.call():
			return true
		await _ticks(1)
	return bool(cond.call())


func _near(a: Vector2, b: Vector2, tol: float = 0.5) -> bool:
	return a.distance_to(b) <= tol


func _rect_near(a: Rect2, b: Rect2, tol: float = 0.5) -> bool:
	return _near(a.position, b.position, tol) and _near(a.size, b.size, tol)


# --- Tests ---

func _test_join() -> void:
	print("\n-- Joining: the deploy screen with one team, kit and spawn selected")
	var p := player.participant
	_check(deploy.is_open() and deploy.mode == DeployScreen.Mode.DEPLOY and not player.is_alive(), "joined on the deploy screen (DEPLOY mode)")
	_check(deploy.selected_team == Teams.USMC and deploy.title_label.text.contains("USMC"), "teams are even, so the soldier stays USMC (\"%s\")" % deploy.title_label.text)
	_check(deploy.selected_kit == p.kit_id and deploy.selected_spawn == spawn_usmc, "own kit and the main base preselected")
	var kits := _pressed(_kit_buttons())
	_check(kits.size() == 1 and kits[0] == deploy.get_kit_button(p.kit_id), "only one kit button shows as selected")
	var spawns := _pressed(deploy.get_spawn_buttons())
	_check(deploy.get_spawn_buttons().size() == 1 and spawns.size() == 1 and spawns[0] == deploy.get_spawn_button(spawn_usmc), "one spawn listed and selected: the USMC base")
	var usmc_btn := deploy.get_team_button(Teams.USMC)
	var opfor_btn := deploy.get_team_button(Teams.OPFOR)
	_check(usmc_btn.button_pressed and not opfor_btn.button_pressed, "the USMC team button shows as selected")
	_check(usmc_btn.text.contains("1 player") and opfor_btn.text.contains("0 players"), "team buttons show player counts (\"%s\", \"%s\")" % [usmc_btn.text, opfor_btn.text])
	var engineer_usmc := _texts(deploy.get_kit_button(Kits.ENGINEER))
	_check(engineer_usmc.contains("M16A2 (BURST · SEMI) + SMAW"), "USMC Engineer card shows M16A2 (BURST · SEMI) + SMAW, the rifle's fire modes included (\"%s\")" % engineer_usmc)
	var sniper := _texts(deploy.get_kit_button(3))
	_check(sniper.contains("Sniper") and sniper.contains("M16A2") and sniper.contains("Health 75") and sniper.contains("Speed 110%"),
			"a kit card shows name, weapon, health and speed (\"%s\")" % sniper)
	_check(deploy.confirm_button.text == "DEPLOY" and deploy.get_status_text() == "Ready to deploy", "DEPLOY button; \"%s\"" % deploy.get_status_text())
	_check(overview.get_parent() is AspectRatioContainer and overview.team == Teams.USMC and overview.selected_spawn == spawn_usmc, "the map overview sits in an AspectRatioContainer, showing USMC with its base selected")
	_check(overview.size.x > 0.0 and is_equal_approx(overview.size.x, overview.size.y), "the overview is laid out square (%s)" % overview.size)
	_check(overview.get_selectable_spawns() == [spawn_usmc], "the overview offers the same spawns as the list")


func _test_map_area_and_geometry() -> void:
	print("\n-- MapArea and the overview's geometry")
	_check(get_nodes_in_group(MapArea.GROUP) == [area] and overview.get_map_area() == area, "one MapArea, used by the overview")
	_check(_rect_near(area.get_rect(), Rect2(-370, -500, 1000, 1000)), "MapArea: 1000 × 1000 m centred on (130, 0) %s" % area.get_rect())
	var outside: Array[String] = []
	for group: StringName in [CapturePoint.GROUP, SpawnPoint.GROUP, VehicleSpawn.GROUP]:
		for node in get_nodes_in_group(group):
			if not area.contains((node as Node3D).global_position):
				outside.append(str(node.name))
	for corner: Vector3 in [Vector3(285, 0, -450), Vector3(315, 0, 450), Vector3(6, 0, -9), Vector3(24, 0, 9)]:
		if not area.contains(corner):
			outside.append("runway/helipad corner %s" % corner)
	_check(outside.is_empty(), "MapArea contains every flag, spawn, vehicle spawn, the runway and the helipad %s" % [outside])
	_check(not area.contains(Vector3(700, 0, 0)) and not area.contains(Vector3(0, 0, -600)), "and not the desert beyond")

	overview.size = MAP_PX
	_check(_rect_near(overview.get_view_rect(), area.get_rect()), "square control: the view is the MapArea")
	var usmc_px := overview.world_to_overview(base_usmc.global_position)
	var opfor_px := overview.world_to_overview(base_opfor.global_position)
	_check(opfor_px.y < usmc_px.y - 300.0, "north up: the OPFOR base (z −404) is above the USMC base (z 24) (%s vs %s)" % [opfor_px, usmc_px])
	_check(overview.world_to_overview(Vector3(300, 0, 0)).x > overview.world_to_overview(Vector3(0, 0, 0)).x, "east is right")
	_check(_near(overview.world_to_overview(Vector3(130, 0, 0)), MAP_PX * 0.5), "the area's centre maps to the control's centre")
	var back := overview.overview_to_world(opfor_px)
	_check(_near(Vector2(back.x, back.z), Vector2(base_opfor.global_position.x, base_opfor.global_position.z)), "overview_to_world() inverts world_to_overview()")
	var runway := overview.get_feature_rects().filter(func(r: Rect2) -> bool: return _rect_near(r, Rect2(285, -450, 30, 900), 1.0))
	_check(runway.size() == 1 and overview.get_feature_rects().size() >= 2, "runway and helipad footprints read from the map (%d features)" % overview.get_feature_rects().size())

	overview.size = Vector2(1600, 800)
	_check(_rect_near(overview.get_view_rect(), Rect2(-870, -500, 2000, 1000)), "wide control: the view is padded to its aspect, centred %s" % overview.get_view_rect())
	overview.size = MAP_PX


func _test_choose_opfor_and_click() -> void:
	print("\n-- Choosing OPFOR; picking a spawn by clicking the map")
	_check(_press(deploy.get_team_button(Teams.OPFOR)), "OPFOR button pressed")
	_check(deploy.selected_team == Teams.OPFOR and deploy.title_label.text.contains("OPFOR"), "title switched (\"%s\")" % deploy.title_label.text)
	_check(deploy.get_available_spawns() == [spawn_opfor] and deploy.selected_spawn == spawn_opfor, "spawns switched to the OPFOR base")
	_check(deploy.get_spawn_buttons().size() == 1 and deploy.get_spawn_button(spawn_opfor) != null and deploy.get_spawn_button(spawn_usmc) == null, "the list offers only the OPFOR base")
	_check(overview.team == Teams.OPFOR and overview.get_selectable_spawns() == [spawn_opfor], "the overview shows OPFOR's spawns")
	_check(_pressed([deploy.get_team_button(Teams.USMC), deploy.get_team_button(Teams.OPFOR)]) == [deploy.get_team_button(Teams.OPFOR)], "only the OPFOR team button shows as selected")
	var eng := _texts(deploy.get_kit_button(Kits.ENGINEER))
	_check(eng.contains("AKM (AUTO · SEMI) + RPG-7") and not eng.contains("SMAW"), "OPFOR Engineer card shows AKM (AUTO · SEMI) + RPG-7 (\"%s\")" % eng)
	_check(_texts(deploy.get_kit_button(0)).contains("AKM") and not _texts(deploy.get_kit_button(0)).contains("RPG-7"), "OPFOR Assault card shows the rifle alone")

	deploy.select_spawn(null)
	overview.size = MAP_PX
	clicks.clear()
	_click(overview.world_to_overview(Vector3(450, 0, 300)))
	_check(deploy.selected_spawn == null and clicks.is_empty(), "a click on empty ground selects nothing")
	_click(overview.world_to_overview(alpha.global_position))
	_check(deploy.selected_spawn == null and clicks.is_empty(), "a click on neutral Alpha selects nothing")
	_click(overview.world_to_overview(base_usmc.global_position))
	_check(deploy.selected_spawn == null and clicks.is_empty(), "a click on the enemy base selects nothing")
	_check(overview._get_tooltip(overview.world_to_overview(alpha.global_position)) == "Alpha (NEUTRAL)", "hovering a flag shows its name and owner")

	var marker := overview.get_marker_position(spawn_opfor)
	_check(_near(marker, overview.world_to_overview(base_opfor.global_position)), "a base spawn is drawn at its flag")
	_check(overview._get_tooltip(marker + Vector2(5, 5)) == "OPFOR Base", "hovering it shows the spawn's name")
	overview.interactive = false
	_click(marker)
	_check(deploy.selected_spawn == null and overview.mouse_filter == Control.MOUSE_FILTER_IGNORE, "a non-interactive overview ignores clicks")
	overview.interactive = true
	_click(marker + Vector2(8, -6))
	_check(deploy.selected_spawn == spawn_opfor and clicks == [spawn_opfor] and overview.selected_spawn == spawn_opfor, "a click on the OPFOR base marker selects it (spawn_clicked)")
	var spawns := _pressed(deploy.get_spawn_buttons())
	_check(spawns.size() == 1 and spawns[0] == deploy.get_spawn_button(spawn_opfor), "the list follows the map: its button shows as selected")


func _test_deploy_and_reopen() -> void:
	print("\n-- Deploy at the picked spawn; after death the choices are kept")
	_check(_press(deploy.get_kit_button(3)), "Sniper card pressed")
	var kits := _pressed(_kit_buttons())
	_check(deploy.selected_kit == 3 and kits.size() == 1 and kits[0] == deploy.get_kit_button(3), "only the Sniper card shows as selected")
	requests.clear()
	_check(_press(deploy.confirm_button), "DEPLOY pressed")
	await _ticks(2)
	_check(requests == [[Teams.OPFOR, 3, spawn_opfor]], "deploy_requested(OPFOR, Sniper, OPFOR base) %s" % [requests])
	_check(player.is_alive() and player.team == Teams.OPFOR and player.active_kit_id == 3 and not deploy.is_open(), "deployed on OPFOR as a Sniper; the screen closed")
	_check(_flat_dist(player, spawn_opfor) <= spawn_opfor.spread_radius + 0.5, "at the OPFOR base (%.1f m)" % _flat_dist(player, spawn_opfor))

	await _kill()
	_check(deploy.is_open() and deploy.mode == DeployScreen.Mode.DEPLOY, "death reopens the deploy screen")
	_check(deploy.selected_team == Teams.OPFOR and deploy.selected_kit == 3 and deploy.selected_spawn == spawn_opfor, "choices kept: OPFOR, Sniper, OPFOR base")
	kits = _pressed(_kit_buttons())
	var spawns := _pressed(deploy.get_spawn_buttons())
	_check(kits.size() == 1 and kits[0] == deploy.get_kit_button(3) and spawns.size() == 1 and spawns[0] == deploy.get_spawn_button(spawn_opfor), "and shown as the only selected buttons")


func _test_queued_deploy() -> void:
	print("\n-- DEPLOY during the respawn timer is queued")
	await _frames(1)
	_check(deploy.get_status_text().begins_with("Deploy available in"), "countdown shown (\"%s\")" % deploy.get_status_text())
	_press(deploy.get_team_button(Teams.USMC))
	deploy.select_kit(0)
	_check(deploy.selected_spawn == spawn_usmc, "back on USMC, the main base is the default")
	deploy.confirm()
	await _ticks(2)
	_check(not player.is_alive() and deploy.confirm_button.disabled, "not deployed yet; the button waits")
	_check(deploy.get_status_text().begins_with("Deploying at USMC Base in"), "status: \"%s\"" % deploy.get_status_text())
	await _seconds(1.2)
	_check(player.is_alive() and player.team == Teams.USMC and not deploy.is_open(), "deployed on USMC when the timer ran out")
	_check(_flat_dist(player, spawn_usmc) <= spawn_usmc.spread_radius + 0.5, "at the USMC base (%.1f m)" % _flat_dist(player, spawn_usmc))


func _test_capture_alpha() -> void:
	print("\n-- Capturing Alpha while on the deploy screen: its marker and list button appear")
	await _kill()
	_check(deploy.is_open() and deploy.get_spawn_button(spawn_alpha) == null, "dead; Alpha is neutral and not listed")
	var contester := _make_contester(Teams.USMC, alpha.global_position + Vector3(0, 1.0, 0))
	var taken := await _wait_for(func() -> bool: return alpha.owning_team == Teams.USMC, 3.0)
	_check(taken, "a USMC soldier captured Alpha")
	await _seconds(DeployScreen.SPAWN_REFRESH_INTERVAL + 0.1)
	_check(deploy.get_spawn_button(spawn_alpha) != null and deploy.get_spawn_buttons().size() == 2, "the Alpha button appeared in the list")
	_check(overview.get_selectable_spawns().has(spawn_alpha), "and on the map")
	var spawns := _pressed(deploy.get_spawn_buttons())
	_check(deploy.selected_spawn == spawn_usmc and spawns.size() == 1 and spawns[0] == deploy.get_spawn_button(spawn_usmc), "the selection stayed on the base")

	overview.size = MAP_PX
	var alpha_px := overview.world_to_overview(alpha.global_position)
	_check(_near(overview.get_marker_position(spawn_alpha), alpha_px), "Alpha's spawn is drawn at the flag, not 14 m away")
	clicks.clear()
	_click(alpha_px)
	_check(deploy.selected_spawn == spawn_alpha and clicks == [spawn_alpha], "clicking the Alpha flag selects its spawn")

	# Moved here from match_test: only the chosen buttons show as selected
	deploy.select_kit(3)
	deploy.select_spawn(spawn_alpha)
	var kits := _pressed(_kit_buttons())
	spawns = _pressed(deploy.get_spawn_buttons())
	_check(kits.size() == 1 and kits[0] == deploy.get_kit_button(3), "only the chosen kit button shows as selected")
	_check(spawns.size() == 1 and spawns[0] == deploy.get_spawn_button(spawn_alpha), "only the chosen spawn button shows as selected")

	# A second spawn on the same flag: both fan out around it and can be picked
	var extra := SpawnPoint.new()
	extra.name = "SpawnAlphaEast"
	extra.spawn_name = "Alpha East"
	extra.capture_point = alpha
	map.add_child(extra)
	extra.global_position = alpha.global_position + Vector3(12, 1.5, 0)
	overview.size = MAP_PX
	var m1 := overview.get_marker_position(spawn_alpha)
	var m2 := overview.get_marker_position(extra)
	_check(m1.distance_to(m2) > 2.0 * MapOverview.FAN_DOT_PX
			and is_equal_approx(m1.distance_to(alpha_px), MapOverview.FAN_RADIUS_PX) and is_equal_approx(m2.distance_to(alpha_px), MapOverview.FAN_RADIUS_PX),
			"two spawns on one flag are fanned out around it (%s, %s)" % [m1, m2])
	_click(m2)
	_check(deploy.selected_spawn == extra, "the second one can be clicked")
	await _seconds(DeployScreen.SPAWN_REFRESH_INTERVAL + 0.1)
	spawns = _pressed(deploy.get_spawn_buttons())
	_check(deploy.get_spawn_buttons().size() == 3 and spawns.size() == 1 and spawns[0] == deploy.get_spawn_button(extra), "it is listed and shown as selected")
	overview.size = MAP_PX
	_click(overview.get_marker_position(spawn_alpha))
	_check(deploy.selected_spawn == spawn_alpha, "the first one too")
	extra.queue_free()
	contester.queue_free()
	await _seconds(DeployScreen.SPAWN_REFRESH_INTERVAL + 0.1)
	_check(deploy.get_spawn_buttons().size() == 2 and deploy.selected_spawn == spawn_alpha, "removing the extra spawn leaves the list in step")


func _test_lost_flag() -> void:
	print("\n-- Losing Alpha while it is selected: back to the main base, with a message")
	var attacker := _make_contester(Teams.OPFOR, alpha.global_position + Vector3(0, 1.0, 0))
	var lost := await _wait_for(func() -> bool: return not match_mgr.get_spawn_points(Teams.USMC).has(spawn_alpha), 3.0)
	_check(lost, "OPFOR neutralised Alpha")
	await _seconds(DeployScreen.SPAWN_REFRESH_INTERVAL + 0.1)
	_check(deploy.selected_spawn == spawn_usmc, "fell back to the main base")
	_check(deploy.get_status_text().contains("Alpha was lost") and deploy.get_status_text().contains("USMC Base"), "message: \"%s\"" % deploy.get_status_text())
	_check(deploy.get_spawn_button(spawn_alpha) == null and not overview.get_selectable_spawns().has(spawn_alpha), "Alpha left the list and the map")
	var spawns := _pressed(deploy.get_spawn_buttons())
	_check(spawns.size() == 1 and spawns[0] == deploy.get_spawn_button(spawn_usmc), "only the base button shows as selected")
	await _wait_for(func() -> bool: return alpha.owning_team == Teams.OPFOR, 3.0)
	attacker.queue_free()


func _test_change_mode() -> void:
	print("\n-- CHANGE mode: APPLY AT NEXT DEPLOY")
	deploy.confirm()
	await _ticks(2)
	_check(player.is_alive() and not deploy.is_open(), "deployed at the base")
	ui.open_change_team_kit()
	await _frames(1)
	_check(deploy.is_open() and deploy.mode == DeployScreen.Mode.CHANGE and paused, "CHANGE mode open (paused)")
	_check(deploy.confirm_button.text == "APPLY AT NEXT DEPLOY" and deploy.title_label.text.begins_with("CHANGE TEAM / KIT"), "button \"%s\", title \"%s\"" % [deploy.confirm_button.text, deploy.title_label.text])
	_check(deploy.get_status_text().contains("Suicide"), "hint: Suicide changes it now (\"%s\")" % deploy.get_status_text())
	_check(overview.follow_target == player, "the map shows where you are")
	_press(deploy.get_team_button(Teams.OPFOR))
	_press(deploy.get_kit_button(2))
	var closed_seen := [false]
	deploy.closed.connect(func() -> void: closed_seen[0] = true, CONNECT_ONE_SHOT)
	_check(_press(deploy.confirm_button), "APPLY pressed")
	await _frames(1)
	_check(closed_seen[0] and not deploy.is_open() and not paused, "APPLY closes the screen (`closed`) and resumes")
	_check(player.is_alive() and player.team == Teams.USMC, "nothing changes until the next deploy")
	await _kill()
	_check(deploy.is_open() and deploy.mode == DeployScreen.Mode.DEPLOY and deploy.confirm_button.text == "DEPLOY", "death opens DEPLOY mode")
	_check(deploy.selected_team == Teams.OPFOR and deploy.selected_kit == 2 and deploy.selected_spawn == spawn_opfor, "the stored choices are preselected: OPFOR, Medic, OPFOR base")
	_check(overview.follow_target == null, "no \"you\" marker while dead")


func _test_team_balance() -> void:
	print("\n-- Joining puts you on the team with fewer players")
	for i in range(3):
		match_mgr.register(_make_actor(Teams.USMC), "Bot %d" % i, Teams.USMC)
	var newcomer := match_mgr.register(_make_actor(Teams.USMC), "Newcomer", Teams.USMC)
	deploy.close()
	deploy.open(match_mgr, newcomer)
	var usmc := deploy.get_team_count(Teams.USMC)
	var opfor := deploy.get_team_count(Teams.OPFOR)
	_check(usmc > opfor and deploy.selected_team == Teams.OPFOR, "a newcomer on the bigger USMC (%d vs %d) starts on OPFOR" % [usmc, opfor])
	_check(deploy.get_team_button(Teams.USMC).text.contains("%d players" % usmc), "the team button counts them (\"%s\")" % deploy.get_team_button(Teams.USMC).text)
	deploy.close()
	deploy.open(match_mgr, player.participant)
	_check(deploy.selected_team == player.participant.team, "a soldier who has played keeps their team")
	deploy.close()


func _test_fallback_bounds() -> void:
	print("\n-- Without a MapArea: bounds around the flags and spawns")
	_check(MapOverview.fallback_rect(PackedVector2Array([Vector2(10, 20)])) == Rect2(-90, -80, 200, 200), "one point: a 200 m box around it")
	_check(MapOverview.fallback_rect(PackedVector2Array([Vector2(0, 0), Vector2(500, 100)])) == Rect2(-100, -50, 700, 200), "padded 20% per side, at least 200 m")
	area.remove_from_group(MapArea.GROUP)
	var ov := MapOverview.new()
	root.add_child(ov)
	ov.size = Vector2(400, 400)
	ov.setup(match_mgr)
	var bounds := ov.get_bounds()
	var raw := Rect2()
	var first := true
	var inside := true
	for group: StringName in [CapturePoint.GROUP, SpawnPoint.GROUP, VehicleSpawn.GROUP]:
		for node in get_nodes_in_group(group):
			var p := (node as Node3D).global_position
			var xz := Vector2(p.x, p.z)
			raw = Rect2(xz, Vector2.ZERO) if first else raw.expand(xz)
			first = false
			inside = inside and bounds.has_point(xz)
	_check(ov.get_map_area() == null and inside, "no MapArea; the box holds every flag, spawn and vehicle spawn %s" % bounds)
	_check(_rect_near(bounds, raw.grow_individual(raw.size.x * 0.2, raw.size.y * 0.2, raw.size.x * 0.2, raw.size.y * 0.2)), "padded 20%% per side (raw %s)" % raw)
	_check(ov.world_to_overview(base_opfor.global_position).y < ov.world_to_overview(base_usmc.global_position).y, "still north up")
	ov.queue_free()
	area.add_to_group(MapArea.GROUP)
	overview.refresh()
	_check(overview.get_map_area() == area, "the MapArea is back in use")
	await _frames(1)


func _test_minimap() -> void:
	print("\n-- Minimap (follow) mode")
	deploy.open(match_mgr, player.participant)
	deploy.confirm()
	_check(await _wait_for(player.is_alive, 2.0), "deployed")
	_teleport(player, Vector3(100, 1.0, -120))
	var mini := MapOverview.new()
	mini.interactive = false
	mini.show_spawns = false
	mini.follow_radius = 150.0
	root.add_child(mini)
	mini.size = Vector2(256, 256)
	mini.setup(match_mgr)
	mini.set_team(Teams.USMC)
	mini.follow_target = player
	var r := mini.get_view_rect()
	_check(mini.is_following() and _near(r.get_center(), Vector2(100, -120)) and _near(r.size, Vector2(300, 300)), "view centred on the player, 300 m wide %s" % r)
	_check(_near(mini.world_to_overview(player.global_position), Vector2(128, 128)), "the player maps to the centre (%s)" % mini.world_to_overview(player.global_position))
	_check(_near(mini.world_to_overview(player.global_position + Vector3(0, 0, -150)), Vector2(128, 0)), "150 m north is the top edge")
	var mini_clicks: Array = []
	mini.spawn_clicked.connect(func(sp: SpawnPoint) -> void: mini_clicks.append(sp))
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = mini.world_to_overview(base_usmc.global_position)
	mini._gui_input(ev)
	_check(mini.mouse_filter == Control.MOUSE_FILTER_IGNORE and mini_clicks.is_empty() and mini.spawn_at_position(ev.position) == null, "no spawns, no clicks: it lets the mouse through")
	await _frames(2)  # draws once in follow mode
	mini.queue_free()
	await _frames(1)
