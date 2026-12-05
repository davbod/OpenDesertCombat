## Headless test for weapons and ammo (phase 1): the team's rifle and launcher, magazines and
## a reserve pool, fire rate per physics tick, dry fire, reloads, switching, the loadout on
## respawn, the rifle's damage from its definition, and resupply to the loadout.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/weapons_test.gd
## Exits non-zero if any check fails. Shared helpers live in test_base.gd.

extends "res://tests/test_base.gd"

const RANGE_POS := Vector3(-300, 0, 200)  ## Empty desert, far from flags and buildings
const DT := 1.0 / 60.0

var player: PlayerController
var counts: Dictionary = {"fired": 0, "dry": 0}


func _run() -> void:
	if not _load_map(TEST_DESERT):
		_finish()
		return
	player = _find("Player") as PlayerController
	if not player:
		_fail("test_desert.tscn has no Player")
		_finish()
		return
	await _ticks(10)

	_test_catalog()
	_test_kit_loadouts()
	_test_inventory_logic()
	await _test_fire_rate()
	await _test_launcher_press()
	await _test_reload_timing()
	_test_resupply()
	await _test_rifle_damage()
	await _test_input_gates()
	await _test_respawn_loadout()
	Input.action_release("fire")
	_finish()


## A bare inventory (not in the tree) with `def` weapons, driven by hand with tick().
func _make_inventory(team: int = Teams.USMC) -> WeaponInventory:
	var inv := WeaponInventory.new()
	inv.setup(WeaponCatalog.loadout(team, 0))
	return inv


func _tick_n(inv: WeaponInventory, n: int, trigger: bool) -> void:
	for i in range(n):
		inv.tick(DT, trigger)


## Counts `fired` and `dry_fired` of `inv` into `counts`.
func _count(inv: WeaponInventory) -> void:
	counts = {"fired": 0, "dry": 0}
	inv.fired.connect(func(_slot: int) -> void: counts["fired"] += 1)
	inv.dry_fired.connect(func(_slot: int) -> void: counts["dry"] += 1)


func _spawn_player(team: int = Teams.USMC, kit_id: int = 0) -> void:
	Input.action_release("fire")
	player.input_enabled = true
	player.spawn_at(Transform3D(Basis(), RANGE_POS + Vector3(0, 1.0, 0)), team, kit_id)
	player.camera_pivot.rotation.x = 0.6  # Aim up, so rockets fly off into the sky


func _test_catalog() -> void:
	print("\n-- Team weapons")
	var usmc_rifle := WeaponCatalog.rifle_for(Teams.USMC)
	var opfor_rifle := WeaponCatalog.rifle_for(Teams.OPFOR)
	_check(usmc_rifle != null and opfor_rifle != null, "catalog returns rifle definitions")
	_check(usmc_rifle.display_name == "M16A2" and usmc_rifle.ammo.display_name == "5.56 mm", "USMC rifle is M16A2 (5.56 mm)")
	_check(opfor_rifle.display_name == "AKM" and opfor_rifle.ammo.display_name == "7.62x39 mm", "OPFOR rifle is AKM (7.62x39 mm)")
	_check(WeaponCatalog.launcher_for(Teams.USMC).display_name == "SMAW", "USMC launcher is SMAW")
	_check(WeaponCatalog.launcher_for(Teams.OPFOR).display_name == "RPG-7", "OPFOR launcher is RPG-7")
	_check(WeaponCatalog.rifle_for(Teams.NONE) == usmc_rifle and WeaponCatalog.launcher_for(Teams.NONE).display_name == "SMAW", "neutral falls back to the USMC weapons")


func _test_kit_loadouts() -> void:
	print("\n-- Every kit spawns fully armed")
	for kit: Dictionary in Kits.ALL:
		_spawn_player(Teams.USMC, kit["id"] as int)
		var w := player.weapons
		var ok := w.states.size() == 2
		if ok:
			ok = w.states[0].in_mag == 30 and w.states[0].reserve == 150 and w.states[1].in_mag == 1 and w.states[1].reserve == 3
		_check(ok, "%s kit: rifle 30/150 and launcher 1/3" % kit["name"])
	_check(player.weapons.active_slot == 0, "a fresh soldier holds the rifle")


func _test_inventory_logic() -> void:
	print("\n-- Magazine, dry fire, reload, switching")
	var inv := _make_inventory()
	_count(inv)
	# One press, one tick apart, 7 rounds
	for i in range(7):
		inv.states[0].cooldown_left = 0.0
		inv.tick(DT, true)
		inv.tick(DT, false)
	_check(inv.states[0].in_mag == 23 and counts["fired"] == 7, "firing 7 rounds leaves 23 in the magazine (%d)" % inv.states[0].in_mag)

	# Full auto down to empty, then dry fire once per press
	inv = _make_inventory()
	_count(inv)
	inv.states[0].in_mag = 5
	_tick_n(inv, 120, true)
	_check(inv.states[0].in_mag == 0 and counts["fired"] == 5, "full auto stops at 0 (%d shots)" % counts["fired"])
	_check(counts["dry"] == 1, "holding the trigger on an empty weapon dry-fires once (%d)" % counts["dry"])
	inv.tick(DT, false)
	inv.tick(DT, true)
	_check(counts["dry"] == 2 and counts["fired"] == 5, "a new press dry-fires again, with no shot (%d dry, %d shots)" % [counts["dry"], counts["fired"]])
	_check(inv.states[0].in_mag == 0 and not inv.states[0].is_reloading(), "running dry does not start a reload")

	# Reload moves rounds from the reserve, none lost
	inv = _make_inventory()
	inv.states[0].in_mag = 12
	var total_before := inv.states[0].total_rounds()
	_check(inv.request_reload() == "", "reload starts with rounds in the magazine")
	_tick_n(inv, 125, false)
	_check(inv.states[0].in_mag == 30 and inv.states[0].reserve == 132, "reload moves 18 rounds: 12/150 becomes 30/132 (%d/%d)" % [inv.states[0].in_mag, inv.states[0].reserve])
	_check(inv.states[0].total_rounds() == total_before, "reload conserves the total rounds")

	inv = _make_inventory()
	inv.states[0].in_mag = 10
	inv.states[0].reserve = 5
	inv.request_reload()
	_tick_n(inv, 125, false)
	_check(inv.states[0].in_mag == 15 and inv.states[0].reserve == 0, "a short reserve moves only what is left (%d/%d)" % [inv.states[0].in_mag, inv.states[0].reserve])

	# request_reload answers
	inv = _make_inventory()
	_check(inv.request_reload() == "full", "request_reload on a full magazine answers \"full\"")
	inv.states[0].in_mag = 0
	inv.states[0].reserve = 0
	_check(inv.request_reload() == "no_ammo", "request_reload with no reserve answers \"no_ammo\"")
	inv.states[0].reserve = 20
	_check(inv.request_reload() == "" and inv.request_reload() == "busy", "request_reload answers \"\" then \"busy\"")

	# Switching cancels a reload, loses nothing; no fire while reloading
	inv = _make_inventory()
	var cancelled: Array = []
	inv.reload_cancelled.connect(func(slot: int) -> void: cancelled.append(slot))
	inv.states[0].in_mag = 8
	inv.request_reload()
	_tick_n(inv, 30, false)
	_count(inv)
	_tick_n(inv, 5, true)
	_check(counts["fired"] == 0 and inv.states[0].in_mag == 8, "cannot fire while reloading")
	var total := inv.states[0].total_rounds()
	_check(inv.switch_to(1), "switch_to the launcher succeeds")
	_check(cancelled == [0] and not inv.states[0].is_reloading(), "switching cancels the reload (reload_cancelled)")
	_check(inv.states[0].total_rounds() == total and inv.active_slot == 1, "switching loses no rounds")
	_check(not inv.switch_to(1) and not inv.switch_to(5), "switching to the held or an unknown slot does nothing")


func _test_fire_rate() -> void:
	print("\n-- Fire rate per physics tick")
	_spawn_player()
	await _ticks(3)
	counts = {"fired": 0, "dry": 0}
	var on_fired := func(_slot: int) -> void: counts["fired"] += 1
	player.weapons.fired.connect(on_fired)
	Input.action_press("fire")
	await _seconds(1.0)
	Input.action_release("fire")
	player.weapons.fired.disconnect(on_fired)
	_check(absi(counts["fired"] - 9) <= 1, "holding fire for 1.0 s fires 9 +/- 1 rounds (%d)" % counts["fired"])
	_check(player.weapons.states[0].in_mag == 30 - counts["fired"], "the magazine count follows the shots")


func _test_launcher_press() -> void:
	print("\n-- Launcher: once per press")
	_spawn_player()
	await _ticks(3)
	var launcher := player.weapons.states[1]
	_check(not launcher.def.automatic and player.weapons.switch_to(1), "the launcher is not automatic")
	launcher.in_mag = 3  # More than one round, so only the trigger rule can stop a second shot
	counts = {"fired": 0, "dry": 0}
	var on_fired := func(_slot: int) -> void: counts["fired"] += 1
	player.weapons.fired.connect(on_fired)
	Input.action_press("fire")
	await _seconds(1.5)
	_check(counts["fired"] == 1, "holding fire for 1.5 s launches one rocket (%d)" % counts["fired"])
	Input.action_release("fire")
	await _ticks(2)
	Input.action_press("fire")
	await _ticks(3)
	Input.action_release("fire")
	player.weapons.fired.disconnect(on_fired)
	_check(counts["fired"] == 2, "a second press launches the second rocket (%d)" % counts["fired"])
	await _seconds(0.5)


func _test_reload_timing() -> void:
	print("\n-- Reload times")
	_spawn_player()
	await _ticks(3)
	var rifle := player.weapons.states[0]
	rifle.in_mag = 10
	_check(player.weapons.request_reload() == "", "tactical reload starts")
	var n := 0
	while rifle.is_reloading() and n < 400:
		await _ticks(1)
		n += 1
	_check(absi(n - 120) <= 1, "reload with rounds left takes 2.0 s +/- 1 tick (%d ticks)" % n)

	rifle.in_mag = 0
	_check(player.weapons.request_reload() == "", "empty reload starts")
	n = 0
	while rifle.is_reloading() and n < 400:
		await _ticks(1)
		n += 1
	_check(absi(n - 156) <= 1, "empty reload takes 2.6 s +/- 1 tick (%d ticks)" % n)
	_check(rifle.in_mag == 30 and rifle.reserve == 100, "both reloads came out of the reserve (%d/%d)" % [rifle.in_mag, rifle.reserve])


func _test_resupply() -> void:
	print("\n-- Resupply to the loadout")
	var inv := _make_inventory()
	inv.states[0].in_mag = 5
	inv.states[0].reserve = 20
	inv.states[1].in_mag = 0
	inv.states[1].reserve = 0
	inv.request_reload()
	var signalled: Array = [false]
	inv.resupplied.connect(func() -> void: signalled[0] = true)
	var given := inv.resupply_to_loadout()
	var full := inv.states[0].in_mag == 30 and inv.states[0].reserve == 150 and inv.states[1].in_mag == 1 and inv.states[1].reserve == 3
	_check(full, "a partial loadout tops up to 30/150 and 1/3")
	_check(given == (180 - 25) + 4, "it reports the rounds given (%d)" % given)
	_check(signalled[0] and not inv.states[0].is_reloading(), "it emits resupplied and cancels a reload")
	_check(inv.resupply_to_loadout() == 0 and inv.states[0].total_rounds() == 180, "resupplying again never exceeds the loadout")
	inv.free()


func _test_rifle_damage() -> void:
	print("\n-- Rifle damage comes from the definition")
	_spawn_player()
	player.camera_pivot.rotation.x = 0.0
	var def := player.weapons.states[0].def
	_check(is_equal_approx(def.ammo.infantry_damage, 25.0), "the M16A2's ammunition does 25 to infantry")
	var target := _make_soldier(Teams.OPFOR, RANGE_POS + Vector3(0, 0, -20))
	await _ticks(5)
	var hc := target.find_child("HealthComponent", true, false) as HealthComponent
	for i in range(3):
		player._fire_rifle()
	_check(not hc.is_dead() and is_equal_approx(hc.current_health, 25.0), "3 hits leave an enemy at 25 hp (%.0f)" % hc.current_health)
	player._fire_rifle()
	_check(hc.is_dead(), "the 4th hit kills")
	target.collision_layer = 0
	target.visible = false

	# Vary the definition: the damage must follow the AmmoDef, not a hardcoded value.
	var original_ammo := def.ammo
	def.ammo = original_ammo.duplicate()
	def.ammo.infantry_damage = 40.0
	var target2 := _make_soldier(Teams.OPFOR, RANGE_POS + Vector3(0, 0, -20))
	await _ticks(5)
	var hc2 := target2.find_child("HealthComponent", true, false) as HealthComponent
	var before := hc2.current_health
	player._fire_rifle()
	def.ammo = original_ammo
	_check(is_equal_approx(before - hc2.current_health, 40.0), "a 40-damage AmmoDef takes 40 hp per hit (lost %.0f)" % (before - hc2.current_health))
	target2.collision_layer = 0
	target2.visible = false


func _test_input_gates() -> void:
	print("\n-- No fire while input is off or while dead")
	_spawn_player()
	await _ticks(3)
	counts = {"fired": 0, "dry": 0}
	var on_fired := func(_slot: int) -> void: counts["fired"] += 1
	player.weapons.fired.connect(on_fired)
	player.input_enabled = false
	Input.action_press("fire")
	await _seconds(0.4)
	_check(counts["fired"] == 0, "input_enabled = false blocks fire (%d shots)" % counts["fired"])
	Input.action_release("fire")
	player.input_enabled = true

	var enemy := _make_actor(Teams.OPFOR)
	var rifle_state := player.weapons.states[0]
	rifle_state.in_mag = 10
	var cancelled: Array = []
	var on_cancel := func(slot: int) -> void: cancelled.append(slot)
	player.weapons.reload_cancelled.connect(on_cancel)
	_check(player.weapons.request_reload() == "" and rifle_state.is_reloading(), "a reload is under way before death")
	var rounds_before := rifle_state.total_rounds()
	player.health_component.take_damage(1000.0, enemy)
	_check(not player.is_alive(), "player is dead")
	_check(cancelled == [0] and not rifle_state.is_reloading(), "death cancels the reload (reload_cancelled)")
	_check(rifle_state.total_rounds() == rounds_before, "death mid-reload loses no rounds")
	player.weapons.reload_cancelled.disconnect(on_cancel)
	Input.action_press("fire")
	await _seconds(0.4)
	_check(counts["fired"] == 0, "a dead soldier cannot fire (%d shots)" % counts["fired"])
	Input.action_release("fire")
	player.weapons.fired.disconnect(on_fired)
	enemy.queue_free()
	_check(player.resupply != null and player.resupply is ResupplyTracker, "player.resupply exists")
	_check(player.resupply.state == ResupplyTracker.IDLE and player.resupply.get_flag() == null, "the resupply tracker starts idle")


func _test_respawn_loadout() -> void:
	print("\n-- Respawn restores the loadout for the new team")
	player.weapons.states[0].in_mag = 3
	player.weapons.states[0].reserve = 0
	player.weapons.states[1].in_mag = 0
	player.weapons.switch_to(1)
	_spawn_player(Teams.OPFOR, 2)
	await _ticks(3)
	var w := player.weapons
	_check(w.states[0].def.display_name == "AKM" and w.states[1].def.display_name == "RPG-7", "OPFOR respawn carries AKM and RPG-7")
	_check(w.states[0].in_mag == 30 and w.states[0].reserve == 150 and w.states[1].in_mag == 1 and w.states[1].reserve == 3, "the loadout is full again")
	_check(w.active_slot == 0, "the respawned soldier holds the rifle")


## A stand-in soldier with a HealthComponent, on the Players layer.
func _make_soldier(team: int, ground_pos: Vector3) -> CharacterBody3D:
	var script := GDScript.new()
	script.source_code = "extends CharacterBody3D\nvar team: int = 0\n"
	script.reload()
	var body := CharacterBody3D.new()
	body.set_script(script)
	body.set("team", team)
	body.collision_layer = 2
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.4
	capsule.height = 1.8
	shape.shape = capsule
	body.add_child(shape)
	var hc := (load("res://scripts/game/health_component.gd") as GDScript).new() as HealthComponent
	hc.name = "HealthComponent"
	body.add_child(hc)
	map.add_child(body)
	body.global_position = ground_pos + Vector3(0, 0.9, 0)
	return body
