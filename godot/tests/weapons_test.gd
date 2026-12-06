## Headless test for weapons and ammo: the team's rifle, the Engineer-only launcher, magazines
## and a reserve pool, fire rate per physics tick, fire modes (M16A2 three-round burst and
## semi, AKM auto and semi), dry fire, reloads, switching, the loadout on respawn, the rifle's
## damage from its definition, and resupply to the loadout.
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
	_test_burst()
	await _test_burst_stops_in_vehicle()
	_test_fire_mode_toggle()
	await _test_mode_key_and_empty_slot()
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
func _make_inventory(team: int = Teams.USMC, kit_id: int = Kits.ENGINEER) -> WeaponInventory:
	var inv := WeaponInventory.new()
	inv.setup(WeaponCatalog.loadout(team, kit_id))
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
	print("\n-- Every kit spawns fully armed; only the Engineer has a launcher")
	for team: int in [Teams.USMC, Teams.OPFOR]:
		for kit: Dictionary in Kits.ALL:
			var kit_id := kit["id"] as int
			_spawn_player(team, kit_id)
			var w := player.weapons
			var engineer := kit_id == Kits.ENGINEER
			var ok := w.states.size() == (2 if engineer else 1)
			if ok:
				ok = w.states[0].in_mag == 30 and w.states[0].reserve == 150
			if ok and engineer:
				ok = w.states[1].in_mag == 1 and w.states[1].reserve == 3 and w.states[1].def.kind == WeaponDef.Kind.ROCKET
			_check(ok, "%s kit (team %d): rifle 30/150%s" % [kit["name"], team, " and launcher 1/3" if engineer else ", no launcher"])
	_spawn_player(Teams.USMC, Kits.ENGINEER)
	_check(Kits.weapon_names(Kits.ENGINEER, Teams.USMC) == "M16A2 + SMAW" and Kits.weapon_names(Kits.ENGINEER, Teams.OPFOR) == "AKM + RPG-7",
			"Engineer shows M16A2 + SMAW (USMC) and AKM + RPG-7 (OPFOR)")
	_check(Kits.weapon_names(0, Teams.USMC) == "M16A2" and Kits.weapon_names(3, Teams.OPFOR) == "AKM", "other kits show the rifle alone")
	_check(Kits.weapon_summary(Kits.ENGINEER, Teams.USMC) == "M16A2 (BURST · SEMI) + SMAW" and Kits.weapon_summary(Kits.ENGINEER, Teams.OPFOR) == "AKM (AUTO · SEMI) + RPG-7",
			"the kit card summary adds the rifle's fire modes, spawn mode first; a one-mode launcher shows none")
	_check(Kits.weapon_summary(0, Teams.OPFOR) == "AKM (AUTO · SEMI)", "and for the rifle alone (\"%s\")" % Kits.weapon_summary(0, Teams.OPFOR))
	_check(WeaponCatalog.loadout(Teams.USMC, 0).size() == 1 and WeaponCatalog.loadout(Teams.OPFOR, 2).size() == 1, "the catalog gives no launcher outside the Engineer")
	_check(player.weapons.active_slot == 0, "a fresh soldier holds the rifle")


func _test_inventory_logic() -> void:
	print("\n-- Magazine, dry fire, reload, switching")
	var inv := _make_inventory()
	_count(inv)
	inv.states[0].mode_index = 1  # M16A2 on SEMI
	# One press, one tick apart, 7 rounds
	for i in range(7):
		inv.states[0].cooldown_left = 0.0
		inv.tick(DT, true)
		inv.tick(DT, false)
	_check(inv.states[0].in_mag == 23 and counts["fired"] == 7, "firing 7 rounds leaves 23 in the magazine (%d)" % inv.states[0].in_mag)

	# Full auto (AKM) down to empty, then dry fire once per press
	inv = _make_inventory(Teams.OPFOR)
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


func _hold(inv: WeaponInventory, ticks: int = 1) -> void:
	_tick_n(inv, ticks, true)


func _release(inv: WeaponInventory, ticks: int = 1) -> void:
	_tick_n(inv, ticks, false)


func _test_burst_stops_in_vehicle() -> void:
	print("\n-- A burst stops when the soldier boards a vehicle")
	_spawn_player(Teams.USMC, 0)
	await _ticks(2)
	var w := player.weapons
	var shots := [0]
	w.fired.connect(func(_slot: int) -> void: shots[0] += 1)
	w.tick(DT, true)  # First round of the burst
	_check(shots[0] == 1 and w.current().is_bursting(), "a burst has started (%d fired)" % shots[0])
	player.is_in_vehicle = true
	await _ticks(30)
	player.is_in_vehicle = false
	_check(shots[0] == 1 and not w.current().is_bursting(), "boarding ends it: no further rounds (%d fired)" % shots[0])
	await _ticks(2)


func _test_burst() -> void:
	print("\n-- M16A2 three-round burst")
	var rifle := WeaponCatalog.M16A2
	_check(rifle.fire_modes == [WeaponDef.FireMode.BURST, WeaponDef.FireMode.SEMI] and rifle.burst_count == 3, "the M16A2 has burst and semi, no auto, three rounds a burst")
	_check(WeaponCatalog.AKM.fire_modes == [WeaponDef.FireMode.AUTO, WeaponDef.FireMode.SEMI], "the AKM has auto and semi")
	var inv := _make_inventory()
	_count(inv)
	var st := inv.states[0]
	_check(st.fire_mode() == WeaponDef.FireMode.BURST, "an M16A2 spawns on BURST")

	# One press: exactly three rounds, spaced by the burst interval, trigger released at once
	var times: Array = []
	var clock := [0.0]
	inv.fired.connect(func(_s: int) -> void: times.append(clock[0]))
	_hold(inv)
	for i in range(60):
		clock[0] += DT
		inv.tick(DT, false)
	_check(counts["fired"] == 3 and st.in_mag == 27, "a tap fires 3 rounds even though the trigger is released (%d, %d in mag)" % [counts["fired"], st.in_mag])
	var gap1: float = times[1] - times[0]
	var gap2: float = times[2] - times[1]
	_check(absf(gap1 - rifle.burst_interval) < DT * 1.5 and absf(gap2 - rifle.burst_interval) < DT * 1.5,
			"rounds come at the burst interval %.3f s (%.3f, %.3f)" % [rifle.burst_interval, gap1, gap2])
	_check(not st.is_bursting(), "the burst is over")

	# A held trigger gives one burst, then nothing until a new press
	inv = _make_inventory()
	_count(inv)
	_tick_n(inv, 120, true)
	_check(counts["fired"] == 3, "holding the trigger gives a single burst (%d)" % counts["fired"])
	_release(inv, 20)
	_hold(inv)
	_release(inv, 30)
	_check(counts["fired"] == 6 and inv.states[0].in_mag == 24, "a new press gives the next burst (%d, %d in mag)" % [counts["fired"], inv.states[0].in_mag])

	# Mashing the trigger cannot beat the burst cycle
	inv = _make_inventory()
	var burst_starts: Array = []
	var t := [0.0]
	var shots_seen := [0]
	inv.fired.connect(func(_s: int) -> void:
		shots_seen[0] += 1
		if shots_seen[0] % 3 == 1:
			burst_starts.append(t[0]))
	for i in range(240):
		t[0] += DT
		inv.tick(DT, (i % 2) == 0)
	var cycle: float = burst_starts[1] - burst_starts[0]
	_check(cycle >= rifle.burst_cycle() - DT * 1.5, "mashing the trigger cannot beat the burst cycle (%.3f s)" % cycle)

	# Spawn-mode rate: a held trigger (bots) must not out-fire the old AUTO rate of 1 / fire_interval
	inv = _make_inventory()
	inv.held_trigger_repeats = true
	_count(inv)
	inv.states[0].in_mag = 1000
	var bursts_ticks := int(10.0 / DT)
	_tick_n(inv, bursts_ticks, true)
	var auto_rate := 1.0 / rifle.fire_interval
	var burst_rate := float(counts["fired"]) / 10.0
	_check(burst_rate <= auto_rate * 1.02, "a held bot trigger in burst mode keeps to the old auto rate (%.2f vs %.2f rounds/s)" % [burst_rate, auto_rate])
	_check(absf(rifle.burst_cycle() - rifle.fire_interval * float(rifle.burst_count)) < 0.001, "the burst cycle equals burst_count x fire_interval")

	# cancel_burst: a burst under way stops, rounds already fired stay fired
	inv = _make_inventory()
	_count(inv)
	_hold(inv)
	_release(inv, 2)
	var mid: int = counts["fired"]
	inv.cancel_burst()
	_release(inv, 30)
	_check(mid < 3 and counts["fired"] == mid and not inv.states[0].is_bursting(), "cancel_burst stops the rest of the burst (%d fired)" % counts["fired"])

	# Release mid-burst: the burst still finishes
	inv = _make_inventory()
	_count(inv)
	_hold(inv)
	_release(inv, 2)
	_check(counts["fired"] < 3 and inv.states[0].is_bursting(), "mid-burst: not finished yet (%d fired)" % counts["fired"])
	_release(inv, 30)
	_check(counts["fired"] == 3, "releasing mid-burst does not stop it (%d)" % counts["fired"])

	# Reload mid-burst cancels the rest of the burst; rounds are conserved
	inv = _make_inventory()
	_count(inv)
	_hold(inv)
	_release(inv, 2)
	var left_before := inv.states[0].in_mag
	var total := inv.states[0].total_rounds()
	_check(inv.request_reload() == "" and not inv.states[0].is_bursting(), "reload mid-burst starts and cancels the burst")
	var fired_then: int = counts["fired"]
	_release(inv, 20)
	_check(counts["fired"] == fired_then and inv.states[0].in_mag == left_before, "no more rounds come out during the reload")
	_release(inv, 150)
	_check(inv.states[0].in_mag == 30 and inv.states[0].total_rounds() == total, "reload tops up and conserves rounds (%d/%d)" % [inv.states[0].in_mag, inv.states[0].reserve])

	# Switching weapon mid-burst cancels it too
	inv = _make_inventory()
	_count(inv)
	_hold(inv)
	_check(inv.switch_to(1), "switch to the launcher mid-burst")
	inv.switch_to(0)
	_release(inv, 30)
	_check(counts["fired"] == 1 and not inv.states[0].is_bursting(), "switching away cancels the burst (%d fired)" % counts["fired"])

	# Ammo accounting at the edges: a short magazine
	inv = _make_inventory()
	_count(inv)
	inv.states[0].in_mag = 2
	_hold(inv)
	_release(inv, 30)
	_check(counts["fired"] == 2 and inv.states[0].in_mag == 0 and counts["dry"] == 0, "2 rounds in the magazine give a 2-round burst, no dry click (%d fired, %d dry)" % [counts["fired"], counts["dry"]])
	_hold(inv)
	_check(counts["dry"] == 1 and counts["fired"] == 2, "the next press on the empty rifle dry-fires")
	_release(inv, 2)

	inv = _make_inventory()
	_count(inv)
	inv.states[0].in_mag = 1
	_hold(inv)
	_release(inv, 10)
	_check(counts["fired"] == 1 and inv.states[0].in_mag == 0, "1 round gives a 1-round burst")

	# Magazine emptied mid-burst: the burst stops at 0
	inv = _make_inventory()
	_count(inv)
	inv.states[0].in_mag = 3
	_hold(inv)
	_release(inv, 2)
	inv.states[0].in_mag = 0
	_release(inv, 30)
	_check(inv.states[0].in_mag == 0 and not inv.states[0].is_bursting() and counts["fired"] == 1, "a burst ends when the magazine does")

	# Resupply mid-burst clears the burst
	inv = _make_inventory()
	_hold(inv)
	inv.resupply_to_loadout()
	_check(not inv.states[0].is_bursting() and inv.states[0].in_mag == 30, "resupply ends a burst")

	# Bots: a held trigger repeats the burst
	inv = _make_inventory()
	inv.held_trigger_repeats = true
	_count(inv)
	_tick_n(inv, 60, true)
	_check(counts["fired"] >= 9, "with held_trigger_repeats a held trigger keeps bursting (%d rounds in 1 s)" % counts["fired"])
	inv.free()


func _test_fire_mode_toggle() -> void:
	print("\n-- Fire-mode toggle")
	var inv := _make_inventory()
	var changed: Array = []
	inv.fire_mode_changed.connect(func(slot: int) -> void: changed.append(slot))
	var st := inv.states[0]
	_check(inv.cycle_fire_mode() and st.fire_mode() == WeaponDef.FireMode.SEMI and changed == [0], "M16A2: BURST to SEMI")
	_count(inv)
	_hold(inv)
	_release(inv, 20)
	_check(counts["fired"] == 1, "SEMI fires one round per press (%d)" % counts["fired"])
	_tick_n(inv, 30, true)
	_check(counts["fired"] == 2, "a held trigger fires one more round at most, never repeats in SEMI (%d)" % counts["fired"])
	_release(inv)
	_check(inv.cycle_fire_mode() and st.fire_mode() == WeaponDef.FireMode.BURST, "SEMI back to BURST (the M16A2 has no auto)")
	var seen: Array = []
	for i in range(4):
		seen.append(st.fire_mode())
		inv.cycle_fire_mode()
	_check(not seen.has(WeaponDef.FireMode.AUTO), "the M16A2 never reaches AUTO")

	# No toggling during a burst
	inv = _make_inventory()
	_hold(inv)
	_check(inv.states[0].is_bursting() and not inv.cycle_fire_mode() and inv.states[0].fire_mode() == WeaponDef.FireMode.BURST, "the mode cannot change mid-burst")

	# AKM
	inv = _make_inventory(Teams.OPFOR)
	_count(inv)
	st = inv.states[0]
	_check(st.fire_mode() == WeaponDef.FireMode.AUTO, "an AKM spawns on AUTO")
	_tick_n(inv, 60, true)
	_check(counts["fired"] >= 7, "AUTO fires while held (%d)" % counts["fired"])
	_release(inv, 20)
	_check(inv.cycle_fire_mode() and st.fire_mode() == WeaponDef.FireMode.SEMI, "AKM: AUTO to SEMI")
	counts = {"fired": 0, "dry": 0}
	_tick_n(inv, 60, true)
	_check(counts["fired"] == 1, "AKM SEMI fires once per press (%d)" % counts["fired"])
	_release(inv)
	_check(inv.cycle_fire_mode() and st.fire_mode() == WeaponDef.FireMode.AUTO, "AKM: SEMI back to AUTO")

	# The mode survives a reload and a resupply
	inv = _make_inventory()
	inv.cycle_fire_mode()
	inv.states[0].in_mag = 5
	inv.request_reload()
	_release(inv, 150)
	_check(inv.states[0].fire_mode() == WeaponDef.FireMode.SEMI, "a reload keeps the mode")
	inv.resupply_to_loadout()
	_check(inv.states[0].fire_mode() == WeaponDef.FireMode.SEMI, "a resupply keeps the mode")

	# The launcher has one mode only
	inv.switch_to(1)
	_check(not inv.cycle_fire_mode() and inv.states[1].fire_mode() == WeaponDef.FireMode.SEMI, "the launcher has no mode to cycle")
	var empty := WeaponInventory.new()
	_check(not empty.cycle_fire_mode() and not empty.has_slot(0), "an inventory with no weapons cycles nothing")
	empty.free()
	inv.free()


func _test_mode_key_and_empty_slot() -> void:
	print("\n-- fire_mode key and the empty second slot")
	_spawn_player(Teams.USMC, 0)  # Assault: rifle only
	await _ticks(3)
	var w := player.weapons
	_check(w.states.size() == 1 and not w.has_slot(1), "an Assault has no slot 2")
	var switches: Array = []
	w.weapon_switched.connect(func(slot: int) -> void: switches.append(slot))
	player.controls.weapon_slot = 2
	player._consume_edges()
	_check(w.active_slot == 0 and w.current() != null and switches.is_empty(), "key 2 with no launcher does nothing and keeps the rifle")
	_check(not w.switch_to(1) and not w.switch_to(-1), "switch_to an empty slot is refused")
	Input.action_press("fire")
	await _seconds(0.5)
	Input.action_release("fire")
	_check(w.states[0].in_mag == 27, "the rifle still fires after the empty-slot press (one 3-round burst, %d in mag)" % w.states[0].in_mag)

	_check(w.states[0].fire_mode() == WeaponDef.FireMode.BURST, "burst before the key")
	player.controls.fire_mode_pressed = true
	player._consume_edges()
	_check(w.states[0].fire_mode() == WeaponDef.FireMode.SEMI and not player.controls.fire_mode_pressed, "the fire_mode edge cycles the mode once and clears")
	var ev := InputEventAction.new()
	ev.action = &"fire_mode"
	ev.pressed = true
	player._unhandled_input(ev)
	_check(w.states[0].fire_mode() == WeaponDef.FireMode.BURST, "the fire_mode action is wired to the same thing")
	var key_ok := InputMap.has_action("fire_mode") and (InputMap.action_get_events("fire_mode")[0] as InputEventKey).physical_keycode == KEY_B
	_check(key_ok, "fire_mode defaults to B")

	_spawn_player(Teams.USMC, Kits.ENGINEER)
	await _ticks(3)
	player.controls.weapon_slot = 2
	player._consume_edges()
	_check(player.weapons.active_slot == 1, "the Engineer's key 2 selects the launcher")
	player.controls.fire_mode_pressed = true
	player._consume_edges()
	_check(player.weapons.states[1].fire_mode() == WeaponDef.FireMode.SEMI, "the key does nothing to the launcher")
	player.weapons.switch_to(0)


func _test_fire_rate() -> void:
	print("\n-- Fire rate per physics tick")
	_spawn_player(Teams.OPFOR, Kits.ENGINEER)  # AKM: full auto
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
	_spawn_player(Teams.USMC, Kits.ENGINEER)
	await _ticks(3)
	var launcher := player.weapons.states[1]
	_check(launcher.fire_mode() == WeaponDef.FireMode.SEMI and not launcher.has_mode_choice() and player.weapons.switch_to(1), "the launcher is semi only")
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
	_spawn_player(Teams.USMC, Kits.ENGINEER)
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
	_spawn_player(Teams.USMC, Kits.ENGINEER)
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
	_spawn_player(Teams.OPFOR, Kits.ENGINEER)
	await _ticks(3)
	var w := player.weapons
	_check(w.states[0].def.display_name == "AKM" and w.states[1].def.display_name == "RPG-7", "OPFOR Engineer respawn carries AKM and RPG-7")
	_check(w.states[0].in_mag == 30 and w.states[0].reserve == 150 and w.states[1].in_mag == 1 and w.states[1].reserve == 3, "the loadout is full again")
	_spawn_player(Teams.USMC, 0)
	await _ticks(3)
	_check(player.weapons.states.size() == 1 and player.weapons.active_slot == 0, "respawning as an Assault drops the launcher")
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
