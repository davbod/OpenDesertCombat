## End-to-end test for bots in a real match: the director fills the teams on test_desert, and an
## enemy bot comes for a human who stands still in the open, fires at them and, with fixed
## seeds, lands a hit. The human's camera and the HUD's local player must not change.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/bots_e2e_test.gd

extends "res://tests/test_base.gd"

const TIME_LIMIT: float = 30.0
const BIG_HEALTH: float = 100000.0
const START_DISTANCE: float = 30.0  ## From the OPFOR spawn, in the open
const CLOSE_ENOUGH: float = 25.0


func _run() -> void:
	BotDirector.enabled = true
	seed(4711)  # Spawn scatter uses the global generator
	var s := MatchSettings.new()
	s.bots_per_team = 2
	s.respawn_time = 1.0
	if not _load_map(TEST_DESERT, s):
		_finish()
		return
	var player := _find("Player") as PlayerController
	var mm := _find("MatchManager") as MatchManager
	var hud := _find("GameHUD") as GameHUD
	var director := _find("BotDirector") as BotDirector
	if not (player and mm and director):
		_fail("test_desert.tscn is missing the Player, MatchManager or BotDirector")
		BotDirector.enabled = false
		_finish()
		return
	await _ticks(5)
	var cam_before := root.get_viewport().get_camera_3d()
	var local_before: Object = hud.local_player if hud else null

	print("\n-- A bot hunts a standing human")
	var spawn := _find("SpawnOPFOR") as Node3D
	var health := player.find_child("HealthComponent", true, false) as HealthComponent
	health.max_health = BIG_HEALTH
	health.current_health = BIG_HEALTH
	player.global_position = spawn.global_position + Vector3(START_DISTANCE, 1.0, 0.0)
	var human_pos := player.global_position
	var seed_value := 100
	director.rng.seed = 99
	for squad in director.squads:
		squad.rng.seed = seed_value + 50
		seed_value += 1
	seed_value = 100
	for bot in director.bots:
		bot._brain.rng.seed = seed_value
		seed_value += 1
	var opfor: Array[PlayerController] = []
	for bot in director.bots:
		if bot.participant.team == Teams.OPFOR:
			opfor.append(bot)
	_check(opfor.size() == 2, "two OPFOR bots are in the match (%d)" % opfor.size())

	var shots: Array = [0]
	for bot in opfor:
		bot.weapons.fired.connect(func(_slot: int) -> void: shots[0] += 1)
	var closest := INF
	var closest_at := -1.0
	var hit_at := -1.0
	var elapsed := 0.0
	while elapsed < TIME_LIMIT:
		await _ticks(6)
		elapsed += 0.1
		player.global_position = Vector3(human_pos.x, player.global_position.y, human_pos.z)  # Stands still
		for bot in opfor:
			if bot.is_alive():
				var d := Vector2(bot.global_position.x - human_pos.x, bot.global_position.z - human_pos.z).length()
				if d < closest:
					closest = d
					closest_at = elapsed
		if hit_at < 0.0 and health.current_health < BIG_HEALTH:
			hit_at = elapsed
		if hit_at >= 0.0 and closest < CLOSE_ENOUGH:
			break  # Both met; a long-range hit alone must not end the run before the bot closes in
	# The loop counts physics ticks, so load cannot cut it short. The original flake was seen
	# once on a loaded machine and not reproduced; the seeding above removes the known random
	# inputs but the root cause is NOT identified. If this check ever fails, the line below says
	# whether the bots were alive and what state they were in, which is what to look at first.
	var stall := ""
	for bot in opfor:
		stall += " [%s alive=%s state=%d]" % [bot.name, bot.is_alive(), bot._brain.state]
	_check(closest < CLOSE_ENOUGH, "a bot closes to under %.0f m of the human (%.1f m at %.1f s)%s" % [CLOSE_ENOUGH, closest, closest_at, "" if closest < CLOSE_ENOUGH else stall])
	_check(shots[0] > 0, "the bots fire (%d shots)" % shots[0])
	_check(hit_at >= 0.0, "a bot lands a hit within %.0f s (at %.1f s)" % [TIME_LIMIT, hit_at])
	_check(root.get_viewport().get_camera_3d() == cam_before, "the human's camera never changed")
	_check(hud == null or hud.local_player == local_before, "the HUD's local player never changed")
	_check(player.participant.is_local and not player.is_bot, "the human is still the local, non-bot player")
	BotDirector.enabled = false
	_finish()
