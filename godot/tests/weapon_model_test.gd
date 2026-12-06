## Headless test for the weapon models: the four builders (muzzle marker, bounded triangles, team
## palettes), the first-person viewmodel (slot switch, hidden states, kick and reload animation,
## tracer muzzle, flash), the third-person carried model on players and bots, and leaks.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot --script res://tests/weapon_model_test.gd

extends "res://tests/test_base.gd"

const PLAYER_SCENE := "res://scenes/infantry/player.tscn"
const RANGE_POS := Vector3(-300, 1.0, 200)  ## Empty desert, far from flags and buildings

var player: PlayerController


func _run() -> void:
	seed(11)
	_test_builders()
	if not _load_map(TEST_DESERT):
		_finish()
		return
	player = _find("Player") as PlayerController
	if not player:
		_fail("test_desert.tscn has no Player")
		_finish()
		return
	await _ticks(10)
	await _test_viewmodel_switch()
	await _test_hidden_states()
	await _test_animation()
	await _test_tracer_muzzle_and_flash()
	await _test_carried_player()
	await _test_bots()
	await _test_no_leak()
	_finish()


func _spawn(kit: int, team: int = Teams.USMC) -> void:
	player.input_enabled = true
	player.spawn_at(Transform3D(Basis(), RANGE_POS), team, kit)
	player.camera_pivot.rotation.x = 0.0


func _test_builders() -> void:
	print("-- builders")
	for id in WeaponModel.IDS:
		for team: int in [Teams.USMC, Teams.OPFOR]:
			var model := WeaponModel.build(id, team)
			var muzzle := WeaponModel.muzzle_of(model)
			_check(muzzle != null, "%s (team %d) has a Muzzle marker" % [id, team])
			var tris := WeaponModel.triangle_count(model)
			_check(tris > 20 and tris <= WeaponModel.MAX_TRIANGLES, "%s (team %d) has %d triangles, within the bound" % [id, team, tris])
			if muzzle:
				_check(muzzle.position.z < -0.3, "%s muzzle is out in front (-Z)" % id)
			model.free()
	var m16 := WeaponModel.build(&"m16a2")
	var akm := WeaponModel.build(&"akm")
	_check(m16.find_child("CarryHandle", true, false) != null and m16.find_child("FlashHider", true, false) != null, "M16A2 has a carry handle and a flash hider")
	_check(akm.find_child("MagazineLow", true, false) != null, "AKM has a curved magazine")
	_check(WeaponModel.muzzle_of(m16).position.z < WeaponModel.muzzle_of(akm).position.z, "M16A2 is longer than the AKM")
	m16.free()
	akm.free()
	var rpg := WeaponModel.build(&"rpg7", Teams.OPFOR)
	_check(rpg.find_child("Warhead", true, false) != null and rpg.find_child("RearFlare", true, false) != null, "RPG-7 shows its warhead and flared rear")
	rpg.free()
	var smaw := WeaponModel.build(&"smaw")
	_check(smaw.find_child("Tube", true, false) != null and smaw.find_child("FrontCap", true, false) != null, "SMAW has a tube with end caps")
	smaw.free()
	var usmc := WeaponModel.build(&"m16a2", Teams.USMC)
	var opfor := WeaponModel.build(&"m16a2", Teams.OPFOR)
	var c1 := ((usmc.find_child("Stock", true, false) as MeshInstance3D).material_override as StandardMaterial3D).albedo_color
	var c2 := ((opfor.find_child("Stock", true, false) as MeshInstance3D).material_override as StandardMaterial3D).albedo_color
	_check(c1 != c2, "team palettes differ")
	usmc.free()
	opfor.free()
	var unknown := WeaponModel.build(&"nothing")
	_check(WeaponModel.muzzle_of(unknown) != null, "an unknown id still has a Muzzle")
	unknown.free()


func _test_viewmodel_switch() -> void:
	print("-- viewmodel switch")
	_spawn(Kits.ENGINEER)
	await _ticks(3)
	var view := player.view_model
	_check(view != null and view.get_parent() == player.camera, "the viewmodel rides on the camera")
	_check(view.weapon_id == &"m16a2" and view.model != null, "USMC Engineer starts on the M16A2 model")
	_check(view.visible, "the viewmodel shows on foot")
	var first := view.model
	player.controls.weapon_slot = 2
	await _ticks(2)
	_check(view.weapon_id == &"smaw", "slot 2 swaps to the SMAW model")
	_check(view.model != first, "a new model node was built")
	_check(view.get_child_count() == 1, "only one model under the viewmodel after a swap")
	player.controls.weapon_slot = 1
	await _ticks(2)
	_check(view.weapon_id == &"m16a2", "slot 1 swaps back")
	_spawn(Kits.ENGINEER, Teams.OPFOR)
	await _ticks(3)
	_check(view.weapon_id == &"akm", "an OPFOR spawn carries the AKM model")
	player.controls.weapon_slot = 2
	await _ticks(2)
	_check(view.weapon_id == &"rpg7", "OPFOR slot 2 is the RPG-7 model")
	_spawn(0)
	await _ticks(3)
	_check(view.weapon_id == &"m16a2", "respawning as USMC Assault returns the M16A2")
	_check(not player.camera.get_cull_mask_value(2), "the player's camera does not draw layer 2")


func _test_hidden_states() -> void:
	print("-- hidden states")
	_spawn(0)
	await _ticks(3)
	var view := player.view_model
	_check(view.should_show(), "shown when alive on foot")
	player.is_in_vehicle = true
	_check(not view.should_show(), "hidden in a vehicle")
	player.is_in_vehicle = false
	player.camera.clear_current()
	_check(not view.should_show(), "hidden when this camera is not the view (spectating)")
	player.camera.make_current()
	_check(view.should_show(), "shown again with the camera back")
	player.despawn()
	await _ticks(3)
	_check(not view.should_show() and not view.is_visible_in_tree(), "hidden when dead")
	_spawn(0)
	await _ticks(3)
	var saved := player.weapons.states.duplicate()
	player.weapons.states.clear()
	_check(not view.should_show(), "hidden with no weapon")
	player.weapons.states.append_array(saved)
	_check(view.should_show(), "shown with a weapon again")


func _test_animation() -> void:
	print("-- animation")
	_spawn(0)
	await _ticks(3)
	var view := player.view_model
	view.set_process(false)
	view.advance(1.0)
	var rest := view.pose()
	_check(view.transform.is_equal_approx(rest), "at rest the viewmodel is on its rest pose")
	view.kick = 1.0
	var kicked := view.pose()
	_check(kicked.origin.z > rest.origin.z, "a kick slides the weapon back")
	view.advance(0.0)
	for i in range(60):
		view.advance(1.0 / 60.0)
	_check(view.transform.is_equal_approx(rest), "the kick settles back to rest")
	# A real shot kicks
	player.weapons.tick(0.2, true)
	player.weapons.tick(0.0, false)
	_check(view.kick > 0.0 or player.weapons.current().in_mag < player.weapons.current().def.mag_size, "firing starts the kick")
	for i in range(120):
		view.advance(1.0 / 60.0)
	_check(view.transform.is_equal_approx(rest), "rest again after the shot")
	# Reload: lowers in the middle, back at the end
	player.weapons.current().in_mag = 5
	_check(player.weapons.request_reload() == "", "reload started")
	_check(view.reload_total > 0.0, "the viewmodel took the reload time")
	var total := view.reload_total
	view.advance(total * 0.5)
	_check(view.pose().origin.y < rest.origin.y - 0.1, "mid-reload the weapon is lowered")
	view.advance(total * 0.5 + 0.01)
	_check(view.transform.is_equal_approx(rest), "the weapon is back up after the reload")
	# A cancelled reload (switch / death) leaves nothing displaced
	player.weapons.current().in_mag = 5
	player.weapons.request_reload()
	view.advance(total * 0.5)
	player.weapons.cancel_reload()
	view.advance(0.0)
	_check(view.transform.is_equal_approx(rest), "a cancelled reload snaps back to rest")
	# A switch raises from lower down and ends at rest
	_spawn(Kits.ENGINEER)
	await _ticks(2)
	view.set_process(false)
	player.weapons.switch_to(1)
	_check(view.transform.origin.y < WeaponModel.view_rest(&"smaw").origin.y - 0.05, "a switch starts the weapon lowered")
	view.advance(1.0)
	_check(view.transform.is_equal_approx(WeaponModel.view_rest(&"smaw")), "the raise ends on the rest pose")
	view.set_process(true)
	_check(WeaponModelView.reload_weight(0.0) == 0.0 and WeaponModelView.reload_weight(0.5) == 1.0 and WeaponModelView.reload_weight(1.0) == 0.0, "reload weight is 0, 1, 0")


func _test_tracer_muzzle_and_flash() -> void:
	print("-- tracer muzzle and flash")
	_spawn(0)
	await _ticks(3)
	var view := player.view_model
	view.set_process(false)
	view.advance(1.0)
	var m := view.muzzle_position()
	_check(m.is_finite(), "the viewmodel gives a muzzle position")
	var old := TracerPool.muzzle_from(player.camera.global_transform)
	_check(m.distance_to(old) > 0.02, "the viewmodel muzzle differs from the old fixed offset")
	var local := player.camera.global_transform.affine_inverse() * m
	_check(local.x > 0.05 and local.y < 0.0 and local.z < -0.5, "the muzzle is lower right and ahead of the camera")
	TracerPool.enabled = true
	var pool := TracerPool.pool_for(player)
	pool.advance(5.0)
	_check(pool.active_count() == 0, "no tracers before the shot")
	player._fire_rifle()
	var segs := pool.active_segments()
	_check(segs.size() == 1, "a shot makes a tracer")
	if segs.size() == 1:
		_check(segs[0][0].distance_to(m) < 0.01, "the tracer starts at the viewmodel muzzle")
	pool.advance(5.0)
	# the old offset is still used without a viewmodel
	var saved_view := player.view_model
	player.view_model = null
	var o := TracerPool.muzzle_from(player.camera.global_transform)
	_check(o.is_finite(), "without a viewmodel the old offset is used")
	player.view_model = saved_view
	# flash
	var was := WeaponModelView.flash_enabled
	WeaponModelView.flash_enabled = true
	view.refresh()
	view._on_switched(0)
	view._on_fired(0)
	_check(view.flash_visible(), "the flash shows on a shot")
	view.advance(0.016)
	_check(view.flash_visible(), "the flash is still there the next frame")
	view.advance(0.016)
	_check(not view.flash_visible(), "the flash is gone after two frames")
	WeaponModelView.flash_enabled = false
	view._on_fired(0)
	_check(not view.flash_visible(), "no flash when disabled (headless)")
	WeaponModelView.flash_enabled = was
	view.set_process(true)


func _test_carried_player() -> void:
	print("-- carried model (player)")
	_spawn(Kits.ENGINEER)
	await _ticks(3)
	var carried := player.carried_model
	_check(carried != null and carried.get_parent() == player, "the body carries a weapon node")
	_check(carried.weapon_id == &"m16a2", "carrying the M16A2")
	_check(WeaponModel.muzzle_of(carried.model) != null, "the carried model has a muzzle")
	var mesh := carried.model.find_child("Stock", true, false) as MeshInstance3D
	_check(mesh.layers == WeaponModelCarried.LOCAL_LAYER and mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "own body's copy is on layer 2 with no shadow")
	player.weapons.switch_to(1)
	_check(carried.weapon_id == &"smaw", "carried model follows the weapon switch")
	_spawn(Kits.ENGINEER, Teams.OPFOR)
	await _ticks(2)
	_check(carried.weapon_id == &"akm", "carried model follows the team (AKM)")
	_check(carried.is_visible_in_tree(), "visible on foot")
	player.is_in_vehicle = true
	player.visible = false
	_check(not carried.is_visible_in_tree(), "hidden when seated")
	player.is_in_vehicle = false
	player.visible = true
	player.despawn()
	await _ticks(2)
	_check(not carried.is_visible_in_tree(), "hidden when dead")
	_spawn(0)
	await _ticks(2)
	player.camera_pivot.rotation.x = 0.5
	await _ticks(3)
	_check(absf(carried.rotation.x - 0.5) < 0.01, "carried weapon pitches with the aim")
	player.camera_pivot.rotation.x = 0.0


func _make_bot(team: int, kit: int) -> PlayerController:
	var bot := (load(PLAYER_SCENE) as PackedScene).instantiate() as PlayerController
	bot.is_bot = true
	bot.name = "TestBot"
	map.add_child(bot)
	bot.spawn_at(Transform3D(Basis(), RANGE_POS + Vector3(20, 0, 0)), team, kit)
	return bot


func _test_bots() -> void:
	print("-- bots")
	var bot := _make_bot(Teams.OPFOR, Kits.ENGINEER)
	await _ticks(3)
	_check(bot.view_model == null, "a bot has no viewmodel")
	_check(bot.carried_model != null and bot.carried_model.weapon_id == &"akm", "a bot carries the AKM")
	var mesh := bot.carried_model.model.find_child("Stock", true, false) as MeshInstance3D
	_check(mesh.layers == 1, "a bot's weapon is on the normal layer, so the player sees it")
	bot.weapons.switch_to(1)
	_check(bot.carried_model.weapon_id == &"rpg7", "a bot's carried model follows the launcher switch")
	bot.spawn_at(Transform3D(Basis(), RANGE_POS + Vector3(20, 0, 0)), Teams.USMC, 0)
	await _ticks(2)
	_check(bot.carried_model.weapon_id == &"m16a2", "a bot's carried model follows kit and team")
	bot.despawn()
	_check(not bot.carried_model.is_visible_in_tree(), "hidden when the bot is dead")
	bot.queue_free()
	await _ticks(3)


func _test_no_leak() -> void:
	print("-- leaks")
	await _ticks(5)
	var before := Performance.get_monitor(Performance.OBJECT_NODE_COUNT) as int
	for i in range(8):
		var bot := _make_bot(Teams.OPFOR if i % 2 == 0 else Teams.USMC, Kits.ENGINEER)
		await _ticks(2)
		bot.weapons.switch_to(1)
		bot.queue_free()
		await _ticks(2)
	for i in range(20):
		_spawn(Kits.ENGINEER, Teams.OPFOR if i % 2 == 0 else Teams.USMC)
		player.weapons.switch_to(1)
		await _ticks(1)
	_spawn(0)
	await _ticks(10)
	var after := Performance.get_monitor(Performance.OBJECT_NODE_COUNT) as int
	_check(after <= before + 2, "no nodes left behind by bots and weapon swaps (%d -> %d)" % [before, after])
	_check(player.view_model.get_child_count() == 1 and player.carried_model.get_child_count() == 1, "one model each under the view and the body")
