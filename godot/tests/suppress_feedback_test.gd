## Headless test for the local player's suppression feedback: the whiz-by sound for a near miss
## (once, at the nearest point of the shot's path, never for a teammate's shot or for bots) and
## the SuppressionVignette (alpha follows the value, decays, clears on death, respawn and
## round restart, hidden at 0, ignores the mouse). Bots stay unaffected, nothing leaks.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/suppress_feedback_test.gd
## Exits non-zero if any check fails. Helpers live in test_base.gd.

extends "res://tests/test_base.gd"

const FIELD := Vector3(-300.0, 0.0, 200.0)  ## Empty desert, far from flags and buildings
const PLAYER_SCENE := "res://scenes/infantry/player.tscn"

var player: PlayerController
var hud: GameHUD
var vignette: SuppressionVignette


func _run() -> void:
	if not _load_map(TEST_DESERT):
		_finish()
		return
	player = _find("Player") as PlayerController
	hud = _find("GameHUD") as GameHUD
	if not (player and hud):
		_fail("test_desert.tscn is missing the Player or GameHUD")
		_finish()
		return
	vignette = hud.get_suppression_vignette()
	Sfx.enabled = true
	Sfx.rng.seed = 7
	await _ticks(10)
	player.health_component.is_invincible = true
	_teleport(player, FIELD + Vector3(0, 1.0, 0))
	await _ticks(3)

	_test_structure()
	await _test_whiz()
	await _test_live_whiz()
	await _test_vignette()
	await _test_clears()
	await _test_bots_and_leaks()
	Sfx.enabled = false
	_finish()


func _test_structure() -> void:
	print("\n-- Structure")
	_check(vignette != null and vignette.get_parent() == hud, "the HUD owns a SuppressionVignette")
	_check(vignette.mouse_filter == Control.MOUSE_FILTER_IGNORE and vignette.rect.mouse_filter == Control.MOUSE_FILTER_IGNORE, "it ignores the mouse")
	_check(not vignette.visible, "hidden at value 0")
	var overlay := hud.get_damage_overlay()
	_check(vignette.get_index() < overlay.get_index(), "under the damage overlay")
	_check(player.suppression != null and player.suppression.body == player, "the local player has an attached Suppression")
	_check(SoundBank.variant_count(Sfx.BULLET_WHIZ) == 2, "the whiz id has both variants")


func _chest() -> Vector3:
	return player.global_position + Vector3(0.0, BotBrain.SOLDIER_CHEST, 0.0)


func _test_whiz() -> void:
	print("\n-- Whiz-by")
	var enemy := _make_actor(Teams.OPFOR)
	var mate := _make_actor(Teams.USMC)
	var chest := _chest()
	var from := chest + Vector3(-30.0, 0.0, 2.0)
	var to := chest + Vector3(30.0, 0.0, 2.0)
	Sfx.reset_record()
	var n := Suppression.report_shot(enemy, from, to, null)
	_check(n == 1 and Sfx.count_of(Sfx.BULLET_WHIZ) == 1, "an enemy near miss plays the whiz once (%d)" % Sfx.count_of(Sfx.BULLET_WHIZ))
	var pos: Vector3 = Sfx.last.get("pos", Vector3.INF)
	_check(pos.distance_to(chest + Vector3(0.0, 0.0, 2.0)) < 0.01, "at the nearest point of the path (%s)" % pos)
	_check(Sfx.last.get("id", &"") == Sfx.BULLET_WHIZ and Sfx.last.get("is_3d", false), "positional, right id")
	_check(player.suppression.value > 0.0, "and the value rose")
	Sfx.reset_record()
	Suppression.report_shot(mate, from, to, null)
	_check(Sfx.count_of(Sfx.BULLET_WHIZ) == 0, "a teammate's shot makes no whiz")
	Suppression.report_shot(enemy, chest + Vector3(-30.0, 0.0, 9.0), chest + Vector3(30.0, 0.0, 9.0), null)
	_check(Sfx.count_of(Sfx.BULLET_WHIZ) == 0, "a shot 9 m off makes no whiz")
	Suppression.report_shot(enemy, from, to, player)
	_check(Sfx.count_of(Sfx.BULLET_WHIZ) == 0, "a hit on the player is not a near miss")
	Suppression.report_shot(player, from, to, null)
	_check(Sfx.count_of(Sfx.BULLET_WHIZ) == 0, "the player's own shot makes no whiz")
	enemy.queue_free()
	mate.queue_free()
	player.suppression.reset()


func _test_live_whiz() -> void:
	print("\n-- Whiz-by through the live shot path")
	# An OPFOR bot 40 m west fires east along a line 2 m off the player's: the real
	# weapons.fired -> _fire_rifle -> Suppression.report_shot path, no direct report_shot call.
	var bot := (load(PLAYER_SCENE) as PackedScene).instantiate() as PlayerController
	bot.is_bot = true
	bot.team = Teams.OPFOR
	map.add_child(bot)
	await _ticks(2)
	bot.spawn_at(Transform3D(Basis(Vector3.UP, -PI / 2.0), FIELD + Vector3(-40.0, 1.0, 2.0)), Teams.OPFOR, 0)
	bot._brain.body = null  # No AI: this test fires by hand
	await _ticks(2)
	Sfx.reset_record()
	bot.weapons.fired.emit(0)
	await _ticks(2)
	_check(Sfx.count_of(Sfx.BULLET_WHIZ) == 1, "a bot's live rifle shot past the player plays the whiz (%d)" % Sfx.count_of(Sfx.BULLET_WHIZ))
	_check(player.suppression.value > 0.0, "and suppresses the player")
	player.suppression.reset()
	bot.despawn()
	bot.queue_free()


func _test_vignette() -> void:
	print("\n-- Vignette follows the value")
	var supp := player.suppression
	supp.reset()
	await _ticks(2)
	_check(not vignette.visible, "hidden at 0")
	supp.add(0.5, FIELD + Vector3(0, 0, 50))
	await _ticks(2)
	_check(vignette.visible and is_equal_approx(vignette.get_alpha(), 0.5 * SuppressionVignette.MAX_ALPHA), "value 0.5 gives alpha %.2f" % vignette.get_alpha())
	supp.add(1.0, FIELD + Vector3(0, 0, 50))
	await _ticks(2)
	_check(is_equal_approx(vignette.get_alpha(), 0.6), "value 1.0 gives alpha 0.6 (%.2f)" % vignette.get_alpha())
	supp.since_stimulus = 100.0
	var before := vignette.get_alpha()
	await _seconds(1.0)
	_check(vignette.get_alpha() < before and vignette.get_alpha() > 0.0, "decays with the value (%.2f -> %.2f)" % [before, vignette.get_alpha()])
	_check(absf(vignette.get_alpha() - supp.value * SuppressionVignette.MAX_ALPHA) < 0.05, "and tracks it")
	supp.reset()
	await _ticks(2)
	_check(not vignette.visible and vignette.get_alpha() == 0.0, "hidden again at 0")


func _test_clears() -> void:
	print("\n-- Clears on death, respawn and restart")
	var supp := player.suppression
	var spawn_xf := Transform3D(Basis(), FIELD + Vector3(0, 1.0, 0))
	supp.add(0.8, FIELD + Vector3(0, 0, 50))
	await _ticks(2)
	_check(vignette.visible, "shown while suppressed")
	player.health_component.is_invincible = false
	player.health_component.take_damage(player.health_component.current_health + 1000.0, null)
	await _ticks(3)
	_check(not player.is_alive() and not vignette.visible and supp.value == 0.0, "death clears it")
	player.spawn_at(spawn_xf, Teams.USMC, 0)
	player.health_component.is_invincible = true
	await _ticks(3)
	_check(player.is_alive() and not vignette.visible, "respawn leaves it clear")
	supp.add(0.8, FIELD + Vector3(0, 0, 50))
	await _ticks(2)
	_check(vignette.visible, "shown again")
	player.despawn()
	await _ticks(3)
	_check(not vignette.visible, "despawn (deploy, round restart) clears it")
	hud.clear_death_view()
	_check(not vignette.visible, "clear_death_view keeps it clear")
	player.spawn_at(spawn_xf, Teams.USMC, 0)
	await _ticks(3)


func _test_bots_and_leaks() -> void:
	print("\n-- Bots unaffected, no leaks")
	var bot := (load(PLAYER_SCENE) as PackedScene).instantiate() as PlayerController
	bot.is_bot = true
	bot.team = Teams.USMC
	map.add_child(bot)
	await _ticks(2)
	bot.spawn_at(Transform3D(Basis(), FIELD + Vector3(0, 1.0, 80)), Teams.USMC, 0)
	bot._brain.body = null
	await _ticks(2)
	var enemy := _make_actor(Teams.OPFOR)
	var chest := bot.global_position + Vector3(0.0, BotBrain.SOLDIER_CHEST, 0.0)
	Sfx.reset_record()
	var n := Suppression.report_shot(enemy, chest + Vector3(-30, 0, 1), chest + Vector3(30, 0, 1), null)
	await _ticks(2)
	_check(n >= 1 and bot.suppression.value > 0.0, "a bot is still suppressed by a near miss")
	_check(Sfx.count_of(Sfx.BULLET_WHIZ) == 0, "and makes no whiz")
	_check(not vignette.visible, "the vignette ignores a bot's value")
	# Warm the voice pool first: it grows lazily up to its cap
	for i in range(40):
		Suppression.report_shot(enemy, _chest() + Vector3(-30, 0, 1), _chest() + Vector3(30, 0, 1), null)
	await _ticks(2)
	var nodes_before := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	for i in range(200):
		Suppression.report_shot(enemy, _chest() + Vector3(-30, 0, 1), _chest() + Vector3(30, 0, 1), null)
		if i % 20 == 0:
			await _ticks(1)
	player.suppression.reset()
	await _seconds(0.5)
	var nodes_after := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	_check(nodes_after - nodes_before <= 5, "200 whizzes leave the node count within 5 (%d -> %d)" % [nodes_before, nodes_after])
	_check(Sfx.pool_for(player).voice_count_3d() <= Sfx.MAX_VOICES_3D, "voices stay under the cap")
	bot.despawn()
	bot.queue_free()
	enemy.queue_free()
