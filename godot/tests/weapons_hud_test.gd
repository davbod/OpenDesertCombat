## Headless test for the weapons HUD (phase 1): the weapon panel on foot and in a vehicle, the
## ammo count and its colours, weapon names, the reload bar and [R] RELOAD prompt, the low-ammo
## hint, the RESUPPLYING / RESUPPLIED bar and the controls hint. The soldier's weapons and
## resupply tracker are driven directly through their public surface.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/weapons_hud_test.gd
## Exits non-zero if any check fails. Shared helpers live in test_base.gd.

extends "res://tests/test_base.gd"

const RANGE_POS := Vector3(-300, 0, 200)  ## Empty desert, far from flags and buildings
const DT := 1.0 / 60.0

var player: PlayerController
var hud: GameHUD
var weapons: WeaponInventory


func _run() -> void:
	if not _load_map(TEST_DESERT):
		_finish()
		return
	player = _find("Player") as PlayerController
	hud = _find("GameHUD") as GameHUD
	if not (player and hud and player.weapons and player.resupply and hud.weapon_panel):
		_fail("test_desert.tscn is missing the player, the HUD, or the weapon panel")
		_finish()
		return
	weapons = player.weapons
	await _ticks(10)
	_spawn(Teams.USMC)
	await _frames(3)

	await _test_visibility()
	await _test_ammo_label()
	await _test_weapon_names()
	_test_no_pips()
	await _test_colours()
	await _test_reload_prompt()
	await _test_dry_fire_flash()
	await _test_reload_bar()
	await _test_low_ammo_hint()
	await _test_resupply_bar()
	await _test_fire_mode_label()
	_test_controls_hint()
	_finish()


func _spawn(team: int) -> void:
	player.spawn_at(Transform3D(Basis(), RANGE_POS + Vector3(0, 1.0, 0)), team, Kits.ENGINEER)


## Sets the active weapon's rounds and lets the HUD draw a few frames.
func _set_rounds(in_mag: int, reserve: int) -> void:
	var state := weapons.current()
	state.in_mag = in_mag
	state.reserve = reserve
	await _frames(3)


func _test_visibility() -> void:
	print("\n-- The panel shows on foot and hides in a vehicle")
	_check(hud.weapon_panel.visible, "panel is visible on foot")
	player.is_in_vehicle = true
	await _frames(3)
	_check(not hud.weapon_panel.visible, "panel is hidden in a vehicle")
	player.is_in_vehicle = false
	await _frames(3)
	_check(hud.weapon_panel.visible, "panel is back on foot")


func _test_ammo_label() -> void:
	print("\n-- The count follows the magazine and the reserve")
	_check(hud.ammo_label.text == "30 / 150", "label reads \"30 / 150\" at spawn (got \"%s\")" % hud.ammo_label.text)
	weapons.tick(DT, true)  # One press: one round
	weapons.tick(DT, false)
	await _frames(3)
	_check(hud.ammo_label.text == "29 / 150", "label reads \"29 / 150\" after one shot (got \"%s\")" % hud.ammo_label.text)


func _test_weapon_names() -> void:
	print("\n-- The weapon name follows the team and the active slot")
	_check(hud.weapon_name_label.text == "M16A2", "USMC rifle shows M16A2 (got \"%s\")" % hud.weapon_name_label.text)
	weapons.switch_to(1)
	await _frames(3)
	_check(hud.weapon_name_label.text == "SMAW", "USMC launcher shows SMAW after switching (got \"%s\")" % hud.weapon_name_label.text)
	_spawn(Teams.OPFOR)
	await _frames(3)
	_check(hud.weapon_name_label.text == "AKM", "OPFOR rifle shows AKM (got \"%s\")" % hud.weapon_name_label.text)
	weapons.switch_to(1)
	await _frames(3)
	_check(hud.weapon_name_label.text == "RPG-7", "OPFOR launcher shows RPG-7 after switching (got \"%s\")" % hud.weapon_name_label.text)
	_spawn(Teams.USMC)
	await _frames(3)


func _test_no_pips() -> void:
	print("\n-- No pip nodes")
	var pips := 0
	for node in hud.weapon_panel.find_children("*", "", true, false):
		if String(node.name).to_lower().contains("pip"):
			pips += 1
	_check(pips == 0, "no pip nodes exist under the weapon panel (found %d)" % pips)


func _test_colours() -> void:
	print("\n-- The count is amber below a third and red at 0")
	await _set_rounds(30, 150)
	_check(hud.ammo_label.get_theme_color("font_color") == GameHUD.AMMO_COLOR_NORMAL, "full magazine is the normal colour")
	await _set_rounds(10, 150)
	_check(hud.ammo_label.get_theme_color("font_color") == GameHUD.AMMO_COLOR_NORMAL, "10 of 30 is not yet amber")
	await _set_rounds(9, 150)
	_check(hud.ammo_label.get_theme_color("font_color") == GameHUD.AMMO_COLOR_LOW, "9 of 30 is amber")
	await _set_rounds(0, 150)
	_check(hud.ammo_label.get_theme_color("font_color") == GameHUD.AMMO_COLOR_EMPTY, "0 in the magazine is red")


func _test_reload_prompt() -> void:
	print("\n-- [R] RELOAD shows at 0 in the magazine")
	await _set_rounds(5, 150)
	_check(not hud.reload_prompt.visible, "no prompt with rounds in the magazine")
	await _set_rounds(0, 150)
	_check(hud.reload_prompt.visible and hud.reload_prompt.text == "[R] RELOAD", "prompt reads [R] RELOAD at 0 in the magazine")


func _test_dry_fire_flash() -> void:
	print("\n-- NO AMMO at 0/0, and the ammo count flashes on a dry fire")
	await _set_rounds(0, 0)
	_check(hud.reload_prompt.visible and hud.reload_prompt.text == "NO AMMO", "prompt reads NO AMMO at 0/0")
	await _set_rounds(0, 150)
	_check(is_equal_approx(hud.ammo_label.modulate.a, 1.0), "ammo label is opaque before a dry fire")
	weapons.dry_fired.emit(0)
	var dimmed := false
	for i in range(30):
		await _frames(1)
		if hud.ammo_label.modulate.a < 1.0:
			dimmed = true
			break
	_check(dimmed, "ammo label dims during the dry-fire flash")
	await _seconds(0.5)
	_check(is_equal_approx(hud.ammo_label.modulate.a, 1.0), "ammo label returns to opaque after the flash")


func _test_reload_bar() -> void:
	print("\n-- The reload bar shows during a reload only")
	await _set_rounds(10, 150)
	_check(not hud.reload_bar.visible, "reload bar is hidden before a reload")
	var result := weapons.request_reload()
	_check(result == "", "reload accepted")
	await _seconds(1.0)
	_check(hud.reload_bar.visible, "reload bar is visible during the reload")
	_check(hud.reload_bar.value > 0.2 and hud.reload_bar.value < 0.9, "reload bar is part way (%.2f)" % hud.reload_bar.value)
	_check(not hud.reload_prompt.visible, "the prompt hides during a reload")
	await _seconds(1.5)
	_check(not weapons.current().is_reloading(), "reload finished")
	await _frames(3)
	_check(not hud.reload_bar.visible, "reload bar is hidden after the reload")


func _test_low_ammo_hint() -> void:
	print("\n-- The low-ammo hint shows once per crossing and clears after 3 s")
	await _set_rounds(30, 100)
	_check(not hud.low_ammo_hint.visible, "no hint at 130 of 180 rounds")
	await _set_rounds(0, 40)  # 40 / 180 = 22 %
	_check(hud.low_ammo_hint.visible, "hint appears below 25 %")
	_check(hud.low_ammo_hint.text.begins_with("LOW AMMO"), "hint text starts with LOW AMMO")
	await _seconds(1.0)
	_check(hud.low_ammo_hint.visible, "hint is still up after 1 s")
	await _seconds(2.5)
	_check(not hud.low_ammo_hint.visible, "hint clears after 3 s")
	await _seconds(0.5)
	_check(not hud.low_ammo_hint.visible, "hint does not return while still low (once per crossing)")
	await _set_rounds(30, 150)
	await _set_rounds(0, 10)
	_check(hud.low_ammo_hint.visible, "hint returns on a new crossing")
	hud.show_low_ammo_hint(0.1)
	await _seconds(0.4)
	_check(not hud.low_ammo_hint.visible, "show_low_ammo_hint honours its duration")
	await _set_rounds(30, 150)


func _test_resupply_bar() -> void:
	print("\n-- RESUPPLYING, then RESUPPLIED, then the bar hides")
	var tracker := player.resupply
	await _frames(3)
	_check(not hud.resupply_bar.visible, "resupply bar is hidden while idle")
	# The real tracker resets any forced state on its next physics tick, so
	# pause it while this test drives the state by hand.
	tracker.set_physics_process(false)
	tracker.duration = 1.0
	tracker.elapsed = 0.5
	tracker.state = ResupplyTracker.RESUPPLYING
	await _frames(3)
	_check(hud.resupply_bar.visible and hud.resupply_label.text == "RESUPPLYING", "bar shows RESUPPLYING")
	_check(absf(hud.resupply_progress.value - 0.5) < 0.01, "bar progress follows the tracker (%.2f)" % hud.resupply_progress.value)
	tracker.resupply_now()
	await _frames(3)
	_check(hud.resupply_bar.visible and hud.resupply_label.text == "RESUPPLIED", "bar shows RESUPPLIED once complete")
	await _seconds(2.5)
	_check(not hud.resupply_bar.visible, "bar hides about 2 s after RESUPPLIED")
	tracker.state = ResupplyTracker.IDLE
	tracker.elapsed = 0.0
	await _frames(3)
	_check(not hud.resupply_bar.visible, "bar stays hidden when idle again")
	tracker.set_physics_process(true)


func _test_controls_hint() -> void:
	print("\n-- The controls hint")
	var hint := hud.get_node("ControlsHint") as Label
	_check(hint.text.contains("R: Reload"), "ControlsHint mentions R: Reload")
	_check(hint.text.contains("B: Fire mode"), "ControlsHint mentions B: Fire mode")


func _test_fire_mode_label() -> void:
	print("\n-- The fire-mode indicator and the empty second slot")
	_spawn(Teams.USMC)
	await _frames(3)
	_check(hud.fire_mode_label != null and hud.fire_mode_label.visible, "the weapon panel has a fire-mode label")
	_check(hud.fire_mode_label.text == "BURST  [B]", "the M16A2 starts on BURST (got \"%s\")" % hud.fire_mode_label.text)
	weapons.cycle_fire_mode()
	await _frames(3)
	_check(hud.fire_mode_label.text == "SEMI  [B]", "the label follows the key: SEMI (got \"%s\")" % hud.fire_mode_label.text)
	weapons.switch_to(1)
	await _frames(3)
	_check(hud.fire_mode_label.text == "SEMI", "the launcher shows SEMI with no [B] (got \"%s\")" % hud.fire_mode_label.text)
	_spawn(Teams.OPFOR)
	await _frames(3)
	_check(hud.fire_mode_label.text == "AUTO  [B]", "the AKM shows AUTO (got \"%s\")" % hud.fire_mode_label.text)
	player.spawn_at(Transform3D(Basis(), RANGE_POS + Vector3(0, 1.0, 0)), Teams.USMC, 0)
	await _frames(3)
	_check(weapons.states.size() == 1 and hud.weapon_panel.visible and hud.weapon_name_label.text == "M16A2", "an Assault (no launcher) still shows the rifle panel")
	player.controls.weapon_slot = 2
	player._consume_edges()
	await _frames(3)
	_check(weapons.active_slot == 0 and hud.weapon_name_label.text == "M16A2" and hud.ammo_label.text.begins_with("30"), "key 2 with no launcher leaves the panel on the rifle")
	_spawn(Teams.USMC)
	await _frames(3)
