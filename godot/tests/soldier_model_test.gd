## Headless test for the soldier body models: one per class and team (height, feet on the ground,
## class gear, team palette, bounded triangles, shared materials), the gait, the hook on
## PlayerController (bots show it, the local player's own stays hidden, it follows kit and team,
## hides when dead) and leaks.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot --script res://tests/soldier_model_test.gd

extends "res://tests/test_base.gd"

const PLAYER_SCENE := "res://scenes/infantry/player.tscn"
const RANGE_POS := Vector3(-300, 1.0, 200)  ## Empty desert, far from flags and buildings
const MAX_TRIANGLES := 1400

var player: PlayerController


func _run() -> void:
	seed(12)
	_test_builders()
	_test_gear()
	_test_gait()
	if not _load_map(TEST_DESERT):
		_finish()
		return
	player = _find("Player") as PlayerController
	if not player:
		_fail("test_desert.tscn has no Player")
		_finish()
		return
	await _ticks(10)
	await _test_bots()
	await _test_local_player()
	await _test_no_leak()
	_finish()


func _aabb(model: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		var local := model.global_transform.affine_inverse() * mi.global_transform
		var part := local * mi.mesh.get_aabb()
		box = part if first else box.merge(part)
		first = false
	return box


func _test_builders() -> void:
	print("-- builders")
	for kit in range(Kits.ALL.size()):
		for team: int in [Teams.USMC, Teams.OPFOR]:
			var label := "%s (team %d)" % [Kits.get_kit(kit)["name"], team]
			var model := SoldierModel.build(kit, team)
			root.add_child(model)
			var box := _aabb(model)
			_check(absf(box.position.y - SoldierModel.FEET_Y) < 0.06, "%s stands on the ground (feet at %.2f)" % [label, box.position.y])
			_check(box.end.y > 0.78 and box.end.y < 0.98, "%s is about 1.8 m tall (top at %.2f)" % [label, box.end.y])
			_check(box.size.x < 0.9 and box.size.z < 0.9, "%s fits the capsule's footprint (%.2f x %.2f)" % [label, box.size.x, box.size.z])
			var tris := model.triangle_count()
			_check(tris > 100 and tris <= MAX_TRIANGLES, "%s has %d triangles, within the bound" % [label, tris])
			_check(model.find_child("ShoulderPatch", true, false) != null, "%s wears the team patch" % label)
			model.free()
	# Shared materials: building many models adds none
	var before := SoldierModel.material_count()
	for i in range(60):
		var m := SoldierModel.build(i % 4, Teams.USMC if i % 2 == 0 else Teams.OPFOR)
		m.free()
	_check(SoldierModel.material_count() == before, "60 more models add no materials (%d)" % before)


func _test_gear() -> void:
	print("-- class gear and team uniforms")
	var assault := SoldierModel.build(0, Teams.USMC)
	var engineer := SoldierModel.build(1, Teams.USMC)
	var medic := SoldierModel.build(2, Teams.USMC)
	var sniper := SoldierModel.build(3, Teams.USMC)
	_check(assault.find_child("Helmet", true, false) != null and assault.find_child("Pack", true, false) != null, "Assault: helmet and pack")
	_check(engineer.find_child("Shovel", true, false) != null and engineer.find_child("HelmetTape", true, false) != null, "Engineer: shovel and helmet tape")
	_check(medic.find_child("MedicCross", true, false) != null, "Medic: red cross on the helmet")
	_check(medic.find_child("Vest", true, false) == null, "Medic: no heavy chest rig")
	_check(sniper.find_child("Boonie", true, false) != null and sniper.find_child("Helmet", true, false) == null, "Sniper: boonie hat, no helmet")
	_check(sniper.find_child("Ghillie", true, false) != null, "Sniper: leafy strips")
	var pack_size := func(m: Node) -> float:
		var mi := m.find_child("Pack", true, false) as MeshInstance3D
		return (mi.mesh as BoxMesh).size.y if mi else 0.0
	_check(pack_size.call(engineer) > pack_size.call(assault), "the Engineer's pack is bigger than the Assault's")
	_check(engineer.find_child("MedicCross", true, false) == null and assault.find_child("MedicCross", true, false) == null, "only the Medic carries the cross")
	var usmc_torso := (assault.find_child("Torso", true, false) as MeshInstance3D).material_override as StandardMaterial3D
	var opfor := SoldierModel.build(0, Teams.OPFOR)
	var opfor_torso := (opfor.find_child("Torso", true, false) as MeshInstance3D).material_override as StandardMaterial3D
	_check(usmc_torso.albedo_color != opfor_torso.albedo_color, "the sides wear different uniforms")
	_check(opfor_torso.albedo_color.g > opfor_torso.albedo_color.b + 0.08, "OPFOR is olive khaki")
	_check(usmc_torso.albedo_color.r > usmc_torso.albedo_color.b + 0.15, "USMC is desert tan")
	var patch_u := (assault.find_child("ShoulderPatch", true, false) as MeshInstance3D).material_override as StandardMaterial3D
	var patch_o := (opfor.find_child("ShoulderPatch", true, false) as MeshInstance3D).material_override as StandardMaterial3D
	_check(patch_u.albedo_color == Teams.color_of(Teams.USMC) and patch_o.albedo_color == Teams.color_of(Teams.OPFOR), "the patch carries the team colour")
	for m: Node3D in [assault, engineer, medic, sniper, opfor]:
		m.free()


func _test_gait() -> void:
	print("-- gait")
	var model := SoldierModel.build(0, Teams.USMC)
	root.add_child(model)
	model._step_gait(0.0, 0.016)
	_check(absf(model.leg_angles()[0]) < 0.001, "standing still: legs at rest")
	var peak := 0.0
	var opposite := true
	for i in range(120):
		model._step_gait(4.0, 0.016)
		var a := model.leg_angles()
		peak = maxf(peak, absf(a[0]))
		opposite = opposite and absf(a[0] + a[1]) < 0.0001
	_check(peak > 0.3 and peak <= deg_to_rad(SoldierModel.SWING_DEG) + 0.001, "walking swings the legs (peak %.2f rad)" % peak)
	_check(opposite, "the legs swing opposite to each other")
	for i in range(60):
		model._step_gait(0.0, 0.016)
	_check(absf(model.leg_angles()[0]) < 0.01 and absf(model.leg_angles()[1]) < 0.01, "stopping returns the legs to rest")
	var slow := 0.0
	var fast := 0.0
	var m2 := SoldierModel.build(0, Teams.USMC)
	root.add_child(m2)
	for i in range(120):
		model._step_gait(1.0, 0.016)
		slow = maxf(slow, absf(model.leg_angles()[0]))
		m2._step_gait(6.0, 0.016)
		fast = maxf(fast, absf(m2.leg_angles()[0]))
	_check(fast > slow, "running swings further than strolling")
	model.free()
	m2.free()


func _make_bot(team: int, kit: int) -> PlayerController:
	var bot := (load(PLAYER_SCENE) as PackedScene).instantiate() as PlayerController
	bot.is_bot = true
	bot.name = "TestBot"
	map.add_child(bot)
	bot.spawn_at(Transform3D(Basis(), RANGE_POS + Vector3(20, 0, 0)), team, kit)
	return bot


func _test_bots() -> void:
	print("-- bots")
	var bot := _make_bot(Teams.OPFOR, 2)
	await _ticks(3)
	_check(bot.body_model != null and bot.body_model.is_visible_in_tree(), "a bot is seen as its class model")
	_check(bot.body_model.find_child("MedicCross", true, false) != null, "an OPFOR Medic bot shows the cross")
	var capsule := bot.get_node("PlayerMesh") as MeshInstance3D
	_check(not capsule.visible, "the old capsule is hidden")
	var first := bot.body_model
	bot.spawn_at(Transform3D(Basis(), RANGE_POS + Vector3(20, 0, 0)), Teams.OPFOR, 2)
	await _ticks(2)
	_check(bot.body_model == first, "respawning in the same class keeps the model")
	bot.spawn_at(Transform3D(Basis(), RANGE_POS + Vector3(20, 0, 0)), Teams.USMC, 3)
	await _ticks(3)
	_check(bot.body_model != first and bot.body_model.find_child("Boonie", true, false) != null, "a new class and team swap the model (sniper boonie)")
	_check(bot.get_children().filter(func(n: Node) -> bool: return n is SoldierModel).size() == 1, "exactly one body model under the bot")
	bot.velocity = Vector3(4.0, 0.0, 0.0)
	await _ticks(20)
	_check(absf(bot.body_model.leg_angles()[0]) > 0.01, "a bot's legs swing while it moves")
	bot.velocity = Vector3.ZERO
	bot.despawn()
	_check(not bot.body_model.is_visible_in_tree(), "hidden when the bot is dead")
	bot.queue_free()
	await _ticks(3)


func _test_local_player() -> void:
	print("-- the local player")
	player.input_enabled = true
	player.spawn_at(Transform3D(Basis(), RANGE_POS), Teams.USMC, 0)
	await _ticks(3)
	_check(player.body_model != null, "the local player has a body model")
	_check(not player.body_model.is_visible_in_tree(), "the local player's own body stays hidden in their view")
	var key_before := player._body_model_key
	player.spawn_at(Transform3D(Basis(), RANGE_POS), Teams.OPFOR, 1)
	await _ticks(2)
	_check(player._body_model_key != key_before and player.body_model.find_child("Shovel", true, false) != null, "the model follows a kit and team change")
	_check(not player.body_model.is_visible_in_tree(), "and still stays hidden")
	player.spawn_at(Transform3D(Basis(), RANGE_POS), Teams.USMC, 0)
	await _ticks(2)


func _test_no_leak() -> void:
	print("-- leaks")
	await _ticks(5)
	var before := Performance.get_monitor(Performance.OBJECT_NODE_COUNT) as int
	for i in range(8):
		var bot := _make_bot(Teams.OPFOR if i % 2 == 0 else Teams.USMC, i % 4)
		await _ticks(2)
		bot.queue_free()
		await _ticks(2)
	for i in range(20):
		player.spawn_at(Transform3D(Basis(), RANGE_POS), Teams.OPFOR if i % 2 == 0 else Teams.USMC, i % 4)
		await _ticks(1)
	player.spawn_at(Transform3D(Basis(), RANGE_POS), Teams.USMC, 0)
	await _ticks(10)
	var after := Performance.get_monitor(Performance.OBJECT_NODE_COUNT) as int
	_check(after <= before + 2, "no nodes left behind by bots and model swaps (%d -> %d)" % [before, after])
	var count := player.get_children().filter(func(n: Node) -> bool: return n is SoldierModel).size()
	_check(count == 1, "one body model under the player after many swaps (%d)" % count)
