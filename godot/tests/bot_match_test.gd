## Headless test for the bot director (WS2): bots join a match through MatchManager, fill both
## teams, deploy at team spawns, respawn after the timer, score and cost tickets like any
## soldier, and show on the scoreboard. The brain is not under test here (see bots_test).
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/bot_match_test.gd

extends "res://tests/test_base.gd"

var match_mgr: MatchManager
var player: PlayerController
var conquest: ConquestManager
var director: BotDirector


func _run() -> void:
	await _test_disabled()
	await _test_zero_bots()
	await _test_fill_and_deploy()
	if director:
		_test_spawn_choice()
		await _test_respawn()
		await _test_scoring()
	await _test_round_over()
	await _test_scoreboard_full()
	BotDirector.enabled = false
	_finish()


func _start(bots: int, respawn: float = 1.0) -> bool:
	var s := MatchSettings.new()
	s.bots_per_team = bots
	s.respawn_time = respawn
	if not _load_map(TEST_DESERT, s):
		return false
	player = _find("Player") as PlayerController
	match_mgr = _find("MatchManager") as MatchManager
	conquest = _find("ConquestManager") as ConquestManager
	director = _find("BotDirector") as BotDirector
	await _ticks(5)
	if director:
		for bot in director.bots:
			bot._brain.body = null  # This suite is about the match, not the hunting: keep the brains silent
	var ok := player != null and match_mgr != null and conquest != null
	if not ok:
		_fail("test_desert.tscn is missing a required node")
	return ok


func _bot_count() -> int:
	var n := 0
	for p in match_mgr.get_participants():
		if p.is_bot:
			n += 1
	return n


func _kill(bot: PlayerController, attacker: Node3D = null) -> void:
	var hc := bot.find_child("HealthComponent", true, false) as HealthComponent
	hc.take_damage(hc.current_health + 1.0, attacker)


func _test_disabled() -> void:
	print("\n-- The kill-switch")
	_check(not BotDirector.enabled, "test_base switches bots off for every suite")
	if await _start(16):
		_check(director == null and _bot_count() == 0, "enabled = false: no director and no bots even at 16 a team")


func _test_zero_bots() -> void:
	print("\n-- Zero bots")
	BotDirector.enabled = true
	if await _start(0):
		_check(director == null and _bot_count() == 0, "bots_per_team = 0: no director and no bots")


func _test_fill_and_deploy() -> void:
	print("\n-- Fill and deploy (4 a team, one human on USMC)")
	director = null
	if not await _start(4):
		return
	if director == null:
		_fail("no BotDirector was added")
		return
	_check(player.team == Teams.USMC, "the human is on USMC")
	var usmc_bots := 0
	var opfor_bots := 0
	var names: Array[String] = []
	var flags_ok := true
	for p in match_mgr.get_participants():
		if not p.is_bot:
			continue
		names.append(p.display_name)
		flags_ok = flags_ok and not p.is_local and match_mgr.participant_for(p.actor) == p
		if p.team == Teams.USMC:
			usmc_bots += 1
		elif p.team == Teams.OPFOR:
			opfor_bots += 1
	_check(usmc_bots == 4 and opfor_bots == 4, "4 USMC bots and 4 OPFOR bots (%d / %d)" % [usmc_bots, opfor_bots])
	_check(flags_ok, "bots are is_bot, not is_local, and participant_for(bot) resolves")
	var expected: Array[String] = []
	for i in range(1, 9):
		expected.append("Bot %d" % i)
	names.sort()
	_check(names == expected, "names run Bot 1 to Bot 8 (%s)" % [names])
	_check(_find("Player") == player, "find_child(\"Player\") still resolves to the human")

	# Joined without a respawn wait, so the director deploys them on its first tick. Look
	# straight away: later, vehicles and bodies at the spawn push a bot a few metres.
	await _ticks(3)
	var deployed := 0
	var at_spawn := true
	for bot in director.bots:
		var p := bot.participant
		if p.alive and bot.is_alive():
			deployed += 1
			var near := false
			for spawn in match_mgr.get_spawn_points(p.team):
				var flat := Vector2(bot.global_position.x - spawn.global_position.x, bot.global_position.z - spawn.global_position.z)
				near = near or flat.length() <= spawn.spread_radius + 1.0
			at_spawn = at_spawn and near
	_check(deployed == 8, "all 8 bots deployed (%d)" % deployed)
	_check_squads(4)
	_check(at_spawn, "each bot stands at one of its team's spawns")


## Squads: one per team at `per_team` <= 4 bots, every bot in one, and the director ticks them.
func _check_squads(per_team: int) -> void:
	var expected := ceili(per_team / 4.0)
	var counts := {Teams.USMC: 0, Teams.OPFOR: 0}
	var members := 0
	for squad in director.squads:
		counts[squad.team] = (counts[squad.team] as int) + 1
		members += squad.size()
	_check(counts[Teams.USMC] == expected and counts[Teams.OPFOR] == expected, "%d bots a team: %d squad(s) a team (%s)" % [per_team, expected, counts])
	var all_in := true
	for bot in director.bots:
		all_in = all_in and director.squad_of(bot) != null and bot.get_brain().squad == director.squad_of(bot)
	_check(all_in and members == director.bots.size(), "every bot is in exactly one squad and its brain knows it (%d members)" % members)
	var ticking := true
	for squad in director.squads:
		ticking = ticking and squad.clock > 0.0
	_check(ticking, "the squads are being updated (no errors from the silent brains)")


func _test_spawn_choice() -> void:
	print("\n-- Spawn and kit choice")
	# A dead bot whose wait is over: what would the director ask for?
	var bot := director.bots[2]
	var p := bot.participant
	_kill(bot)
	p.death_time = -INF
	var spawn := director.choose_spawn(p)
	_check(spawn != null and spawn.get_team() == p.team, "choose_spawn returns a spawn its team holds")
	var reason := match_mgr.validate_spawn(p, p.team, director.choose_kit(p.team), spawn)
	_check(reason.is_empty(), "validate_spawn accepts the choice (%s)" % reason)

	var alpha := _find("CapturePointAlpha") as CapturePoint
	var spawn_alpha := _find("SpawnAlpha") as SpawnPoint
	var opfor_bot: PlayerController = null
	for b in director.bots:
		if b.participant.team == Teams.OPFOR:
			opfor_bot = b
			break
	alpha.owning_team = Teams.OPFOR
	player.global_position = spawn_alpha.global_position + Vector3.UP
	var choice := director.choose_spawn(opfor_bot.participant)
	_check(choice == spawn_alpha, "an OPFOR bot picks the spawn nearest the human (%s)" % (choice.get_display_name() if choice else "none"))
	alpha.owning_team = Teams.USMC
	choice = director.choose_spawn(opfor_bot.participant)
	_check(choice != null and choice.get_team() == Teams.OPFOR and choice != spawn_alpha, "never a spawn held by the other team")
	alpha.owning_team = Teams.NONE
	choice = director.choose_spawn(opfor_bot.participant)
	_check(choice != null and choice.get_team() == Teams.OPFOR, "never a spawn with no team")
	var kit := director.choose_kit(Teams.OPFOR)
	_check(Kits.is_valid(kit) and WeaponCatalog.loadout(Teams.OPFOR, kit)[0].kind == WeaponDef.Kind.HITSCAN, "choose_kit gives a kit with the rifle in slot 1")
	player.global_position = _find("SpawnUSMC").global_position + Vector3.UP


func _test_respawn() -> void:
	print("\n-- Respawn")
	var bot := director.bots[1]
	var p := bot.participant
	_kill(bot)
	await _ticks(2)
	_check(not p.alive and not bot.is_alive(), "a bot killed through HealthComponent is dead")
	await _seconds(0.5)
	_check(not p.alive, "still dead before respawn_time (%.1f of %.0f s)" % [match_mgr.match_time - p.death_time, match_mgr.settings.respawn_time])
	await _seconds(1.0)
	_check(p.alive and bot.is_alive(), "alive again after respawn_time")
	var hc := bot.find_child("HealthComponent", true, false) as HealthComponent
	_check(hc.current_health > 0.0, "with health restored (%.0f)" % hc.current_health)


func _test_scoring() -> void:
	print("\n-- Scoring and tickets")
	await _seconds(1.5)  # let anyone killed earlier come back
	var killer := director.bots[0]
	var victim: PlayerController = null
	for b in director.bots:
		if b.participant.team != killer.participant.team and b.participant.alive:
			victim = b
			break
	if victim == null:
		_fail("no living enemy bot to kill")
		return
	var kp := killer.participant
	var vp := victim.participant
	var kills := kp.kills
	var score := kp.score
	var deaths := vp.deaths
	var tickets := match_mgr.get_tickets(vp.team)
	_kill(victim, killer)
	await _ticks(2)
	_check(kp.kills == kills + 1 and kp.score == score + MatchManager.SCORE_KILL, "the killing bot is credited (kills %d, score %d)" % [kp.kills, kp.score])
	_check(vp.deaths == deaths + 1, "the victim's deaths went up")
	_check(match_mgr.get_tickets(vp.team) == tickets - conquest.kill_ticket_cost, "the victim's team lost %d ticket (%d to %d)" % [conquest.kill_ticket_cost, tickets, match_mgr.get_tickets(vp.team)])


## A living bot's NAME cell is dimmed; a dead bot's and the human's are not.
func _check_name_dimming(table: ScoreTable, first_bot: PlayerController) -> void:
	_kill(first_bot)
	await _ticks(2)
	table.refresh()
	var living_dim := 0
	var living_bad := 0
	var dead_dim := 0
	var dead_seen := 0
	var human_dim := 0
	for team: int in Teams.PLAYABLE:
		for i in range(table.get_rows(team).size()):
			var p := table.get_rows(team)[i]
			var dimmed := table.get_row_cells(team, i)[ScoreTable.Cell.NAME].get_theme_color("font_color") == UiStyle.TEXT_DIM
			if not p.is_bot:
				human_dim += 1 if dimmed else 0
			elif p.alive:
				living_dim += 1 if dimmed else 0
				living_bad += 0 if dimmed else 1
			else:
				dead_seen += 1
				dead_dim += 1 if dimmed else 0
	_check(living_dim > 0 and living_bad == 0, "every living bot's name is dimmed (%d, %d not)" % [living_dim, living_bad])
	_check(dead_seen > 0 and dead_dim == 0, "a dead bot's name is not dimmed (%d dead)" % dead_seen)
	_check(human_dim == 0, "the human's name is not dimmed")


func _test_round_over() -> void:
	print("\n-- Round over")
	if not await _start(1):
		return
	var bot := director.bots[0]
	await _seconds(0.5)
	bot.controls.fire = true
	match_mgr.round_over = true
	await _ticks(2)
	_check(not bot.controls.fire, "a living bot's controls are cleared once the round is over")


func _test_scoreboard_full() -> void:
	print("\n-- Scoreboard with 16 bots a side")
	director = null
	if not await _start(16):
		return
	var table := ScoreTable.new()
	root.add_child(table)
	table.setup(match_mgr, player.participant)
	table.refresh()
	var director_ref: PlayerController = null
	for p in match_mgr.get_participants():
		if p.is_bot and p.actor is PlayerController:
			director_ref = p.actor
			break
	_check(_bot_count() == 32, "16 a side fills with 32 bots (%d)" % _bot_count())
	_check_squads(16)
	_check(table.max_rows >= 17, "16 bots plus the human fit max_rows (%d)" % table.max_rows)
	_check(table.get_hidden_count(Teams.USMC) == 0 and table.get_hidden_count(Teams.OPFOR) == 0, "no team shows a +more line")
	var shown := 0
	var named := true
	for team: int in Teams.PLAYABLE:
		for i in range(table.get_rows(team).size()):
			shown += 1
			var p := table.get_rows(team)[i]
			named = named and (p.is_bot == table.get_row_text(team, i)[1].begins_with("Bot ") or not p.is_bot)
	_check(shown == 33 and named, "all 33 rows listed, bots by name (%d)" % shown)
	await _check_name_dimming(table, director_ref)
	table.queue_free()
