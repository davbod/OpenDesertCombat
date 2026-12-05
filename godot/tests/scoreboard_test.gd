## Headless test for Sprint 4.3 workstream C — the hold-Tab Scoreboard, the shared ScoreTable
## and the RoundEndScreen. Fake soldiers join both teams through MatchManager.register().
##   - Tab shows the table: rows sorted by score desc, kills desc, deaths asc; the local row
##     highlighted; dead participants marked; tickets in the team headers; no mouse input.
##   - A kill updates the open table on its own (0.25 s refresh), also over the deploy screen.
##   - Releasing Tab hides it; the per-team row cap keeps the local row.
##   - Round end (1 ticket left, then a kill): VICTORY, the winner, the round time, the final
##     table, keyboard focus; Restart → a fresh map with the same injected settings; a lost
##     round reads DEFEAT; Back to menu → the main menu.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/scoreboard_test.gd
## Exits non-zero if any check fails. Helpers live in test_base.gd.

extends "res://tests/test_base.gd"

const TICKETS: int = 150
const RESPAWN_TIME: float = 0.5
const LONG_NAME := "Sergeant With A Callsign Far Too Long For Any Scoreboard Column"

var ui: GameUI
var player: PlayerController
var match_mgr: MatchManager
var conquest: ConquestManager
var deploy: DeployScreen
var scoreboard: Scoreboard
var round_end: RoundEndScreen
var local_p: Participant

# Fake soldiers (set in _add_fakes)
var long_p: Participant
var delta_p: Participant
var charlie_p: Participant
var bravo_p: Participant
var viper_p: Participant
var cobra_p: Participant  ## Mortal; dies by request_suicide
var mamba_p: Participant  ## Mortal; kills the player, then dies to end the round


func _run() -> void:
	var s := MatchSettings.new()
	s.tickets = TICKETS
	s.respawn_time = RESPAWN_TIME
	if not _load_map(TEST_DESERT, s) or not _bind_map():
		_fail("test_desert.tscn is missing a required node")
		_finish()
		return
	await _ticks(5)

	_test_order_rules()
	_add_fakes()
	await _test_tab_shows_table()
	await _test_live_update()
	await _test_release_and_row_cap()
	await _test_round_end_victory()
	if await _test_restart():
		await _test_defeat_and_menu()
	_finish()


func _bind_map() -> bool:
	ui = _find("GameUI") as GameUI
	player = _find("Player") as PlayerController
	match_mgr = _find("MatchManager") as MatchManager
	conquest = _find("ConquestManager") as ConquestManager
	deploy = _find("DeployScreen") as DeployScreen
	scoreboard = _find("Scoreboard") as Scoreboard
	round_end = _find("RoundEndScreen") as RoundEndScreen
	local_p = player.participant if player else null
	return ui != null and player != null and match_mgr != null and conquest != null and deploy != null \
			and scoreboard != null and round_end != null and local_p != null


## A fake soldier registered through MatchManager.register(). A `mortal` one gets a
## HealthComponent, so it can die and kill through the match like a real soldier.
func _add_fake(display_name: String, team: int, score: int, kills: int, deaths: int, mortal: bool = false) -> Participant:
	var actor := _make_actor(team)
	if mortal:
		var hc := HealthComponent.new()
		hc.name = "HealthComponent"
		actor.add_child(hc)
	var p := match_mgr.register(actor, display_name, team)
	p.score = score
	p.kills = kills
	p.deaths = deaths
	return p


func _health_of(p: Participant) -> HealthComponent:
	return p.actor.find_child("HealthComponent", true, false) as HealthComponent


func _names(list: Array[Participant]) -> String:
	var names := PackedStringArray()
	for p in list:
		names.append(p.display_name)
	return ", ".join(names)


## Every Control under `node` that would take the mouse or the keyboard focus.
func _input_takers(node: Node) -> PackedStringArray:
	var found := PackedStringArray()
	for child in node.find_children("*", "Control", true, false):
		var c := child as Control
		if c.mouse_filter != Control.MOUSE_FILTER_IGNORE or c.focus_mode != Control.FOCUS_NONE:
			found.append(str(node.get_path_to(c)))
	return found


## Every (team, row) participant for which `test` is true.
func _rows_where(table: ScoreTable, test: Callable) -> Array[Participant]:
	var result: Array[Participant] = []
	for team: int in Teams.PLAYABLE:
		var rows := table.get_rows(team)
		for i in range(rows.size()):
			if test.call(team, i):
				result.append(rows[i])
	return result


func _make_participant(id: int, score: int, kills: int, deaths: int) -> Participant:
	var p := Participant.new()
	p.id = id
	p.display_name = "P%d" % id
	p.score = score
	p.kills = kills
	p.deaths = deaths
	return p


func _test_order_rules() -> void:
	print("\n-- Order, time format and result rules")
	var a := _make_participant(1, 30, 3, 2)
	var b := _make_participant(2, 30, 3, 0)
	var c := _make_participant(3, 30, 4, 5)
	var d := _make_participant(4, 50, 1, 9)
	var e := _make_participant(5, 30, 3, 2)
	var list: Array[Participant] = [a, b, c, d, e]
	var sorted := ScoreTable.sort_participants(list)
	_check(sorted == [d, c, b, a, e], "score desc, kills desc, deaths asc, then join order (%s)" % _names(sorted))
	_check(list == [a, b, c, d, e], "sorting leaves the input alone")
	_check(ScoreTable.format_time(0.0) == "0:00" and ScoreTable.format_time(65.9) == "1:05" and ScoreTable.format_time(3725.0) == "1:02:05",
			"round time reads m:ss, h:mm:ss from an hour on")
	_check(RoundEndScreen.result_for(Teams.USMC, Teams.USMC) == "VICTORY" and RoundEndScreen.result_for(Teams.OPFOR, Teams.USMC) == "DEFEAT"
			and RoundEndScreen.result_for(Teams.NONE, Teams.USMC) == "ROUND OVER", "VICTORY / DEFEAT is relative to the local team")


func _add_fakes() -> void:
	long_p = _add_fake(LONG_NAME, Teams.USMC, 50, 5, 1)
	delta_p = _add_fake("Delta", Teams.USMC, 30, 4, 5)
	charlie_p = _add_fake("Charlie", Teams.USMC, 30, 3, 0)
	bravo_p = _add_fake("Bravo", Teams.USMC, 30, 3, 2)
	delta_p.kit_id = 1
	charlie_p.kit_id = 2
	bravo_p.kit_id = 3
	viper_p = _add_fake("Viper", Teams.OPFOR, 40, 4, 1)
	cobra_p = _add_fake("Cobra", Teams.OPFOR, 20, 2, 0, true)
	mamba_p = _add_fake("Mamba", Teams.OPFOR, 10, 1, 0, true)
	var reason := match_mgr.request_suicide(cobra_p)
	_check(reason.is_empty() and not cobra_p.alive and cobra_p.deaths == 1, "seven fake soldiers joined; Cobra is dead (\"%s\")" % reason)


func _test_tab_shows_table() -> void:
	print("\n-- Tab shows the scoreboard: order, highlight, dead marker, tickets")
	_send_action(&"scoreboard", true)
	await _frames(2)
	_check(scoreboard.is_open(), "Tab pressed: scoreboard shown")
	var t := scoreboard.table
	var usmc := t.get_rows(Teams.USMC)
	var opfor := t.get_rows(Teams.OPFOR)
	_check(usmc == [long_p, delta_p, charlie_p, bravo_p, local_p], "USMC sorted by score, kills, deaths (%s)" % _names(usmc))
	_check(opfor == [viper_p, cobra_p, mamba_p], "OPFOR sorted by score (%s)" % _names(opfor))
	_check(t.get_row_text(Teams.USMC, 1) == PackedStringArray(["2", "Delta", "Engineer", "30", "4", "5"]),
			"a row shows rank, name, kit, score, kills, deaths %s" % [t.get_row_text(Teams.USMC, 1)])

	var highlighted := _rows_where(t, t.is_row_highlighted)
	_check(highlighted == [local_p], "only the local row is highlighted (%s)" % _names(highlighted))
	var dead := _rows_where(t, t.is_row_dead)
	_check(dead == [cobra_p] and t.get_row_text(Teams.OPFOR, 1)[ScoreTable.Cell.KIT] == ScoreTable.DEAD_TEXT,
			"the dead participant is marked %s (%s)" % [ScoreTable.DEAD_TEXT, _names(dead)])

	_check(t.get_header_text(Teams.USMC) == "USMC YOUR TEAM %d TICKETS" % TICKETS, "USMC header: \"%s\"" % t.get_header_text(Teams.USMC))
	_check(t.get_header_text(Teams.OPFOR) == "OPFOR %d TICKETS" % (TICKETS - 1), "OPFOR header: \"%s\"" % t.get_header_text(Teams.OPFOR))
	_check(scoreboard.get_title_text() == "CONQUEST  ·  TEST DESERT", "title names the mode and map (\"%s\")" % scoreboard.get_title_text())
	_check(scoreboard.get_time_text().begins_with("Round time 0:0"), "round time shown (\"%s\")" % scoreboard.get_time_text())

	var takers := _input_takers(scoreboard)
	_check(scoreboard.mouse_filter == Control.MOUSE_FILTER_IGNORE and takers.is_empty(),
			"nothing in the scoreboard takes the mouse or focus %s" % [takers])

	var name_cell := t.get_row_cells(Teams.USMC, 0)[ScoreTable.Cell.NAME]
	_check(name_cell.text == LONG_NAME and name_cell.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS,
			"a long name keeps its text and is cut with an ellipsis")
	var usmc_width := t.get_column(Teams.USMC).size.x
	var opfor_width := t.get_column(Teams.OPFOR).size.x
	_check(is_equal_approx(usmc_width, ScoreTable.COLUMN_WIDTH) and is_equal_approx(opfor_width, ScoreTable.COLUMN_WIDTH),
			"the long name doesn't widen its column (%.0f / %.0f px)" % [usmc_width, opfor_width])


func _test_live_update() -> void:
	print("\n-- A kill updates the open table; it stays up over the deploy screen")
	var t := scoreboard.table
	player.health_component.take_damage(1000.0, mamba_p.actor)
	_check(mamba_p.kills == 2 and mamba_p.score == 20 and not local_p.alive, "Mamba killed the player (kills %d, score %d)" % [mamba_p.kills, mamba_p.score])
	_check(t.get_rows(Teams.OPFOR) == [viper_p, cobra_p, mamba_p], "not shown before the next refresh")
	await _seconds(Scoreboard.REFRESH_INTERVAL + 0.05)
	var opfor := t.get_rows(Teams.OPFOR)
	_check(opfor == [viper_p, mamba_p, cobra_p], "Mamba moved up (ties on score and kills: fewer deaths first) (%s)" % _names(opfor))
	_check(t.get_row_text(Teams.OPFOR, 1) == PackedStringArray(["2", "Mamba", "Assault", "20", "2", "0"]),
			"Mamba's row updated %s" % [t.get_row_text(Teams.OPFOR, 1)])
	var local_index := t.get_rows(Teams.USMC).find(local_p)
	_check(local_index >= 0 and t.is_row_dead(Teams.USMC, local_index) and t.is_row_highlighted(Teams.USMC, local_index)
			and t.get_row_text(Teams.USMC, local_index)[ScoreTable.Cell.DEATHS] == "1", "the local row: dead, still highlighted, 1 death")
	_check(t.get_header_text(Teams.USMC).contains(" %d " % (TICKETS - 1)), "USMC tickets updated: \"%s\"" % t.get_header_text(Teams.USMC))
	_check(deploy.is_open() and scoreboard.is_open(), "the scoreboard shows over the deploy screen")
	_check(_input_takers(scoreboard).is_empty(), "new rows don't take the mouse either")


func _test_release_and_row_cap() -> void:
	print("\n-- Release hides it; the row cap keeps the local row")
	_send_action(&"scoreboard", false)
	await _frames(1)
	_check(not scoreboard.is_open(), "Tab released: scoreboard hidden")

	var t := scoreboard.table
	t.max_rows = 2
	t.refresh()
	_check(t.get_rows(Teams.USMC) == [long_p, local_p] and t.get_hidden_count(Teams.USMC) == 3,
			"two rows: the top one and the local one, +3 more (%s)" % _names(t.get_rows(Teams.USMC)))
	_check(t.get_row_text(Teams.USMC, 1)[ScoreTable.Cell.RANK] == "5", "the local row keeps its rank (5)")
	_check(t.get_rows(Teams.OPFOR) == [viper_p, mamba_p] and t.get_hidden_count(Teams.OPFOR) == 1, "OPFOR: the top two, +1 more")
	t.max_rows = Scoreboard.MAX_ROWS
	t.refresh()

	await _seconds(RESPAWN_TIME + 0.1)
	deploy.confirm()
	await _ticks(2)
	_check(local_p.alive and not deploy.is_open(), "the player redeployed")


func _test_round_end_victory() -> void:
	print("\n-- Round end (1 ticket left, then a kill): VICTORY, winner, round time, final table")
	ui.round_end_delay = 0.0
	conquest.tickets[Teams.OPFOR] = 1
	var kills := local_p.kills
	_health_of(mamba_p).take_damage(1000.0, player)
	await _frames(2)
	_check(match_mgr.round_over and match_mgr.winning_team == Teams.USMC, "USMC won")
	_check(round_end.is_open(), "round-end screen open")
	_check(round_end.get_title_text() == "VICTORY" and round_end.get_title_color() == Teams.ui_color_of(Teams.USMC),
			"VICTORY in the local team's colour (\"%s\")" % round_end.get_title_text())
	_check(round_end.get_winner_text() == "USMC WINS" and round_end.get_winner_color() == Teams.ui_color_of(Teams.USMC),
			"winner line \"%s\" in the winner's colour" % round_end.get_winner_text())
	_check(match_mgr.round_end_time > 0.0 and is_equal_approx(round_end.get_round_duration(), match_mgr.round_end_time)
			and round_end.get_duration_text() == "Round time %s" % ScoreTable.format_time(match_mgr.round_end_time),
			"round time from round_end_time (\"%s\")" % round_end.get_duration_text())

	var t := round_end.table
	var i := t.get_rows(Teams.USMC).find(local_p)
	_check(i >= 0 and t.is_row_highlighted(Teams.USMC, i) and t.get_row_text(Teams.USMC, i)[ScoreTable.Cell.KILLS] == str(kills + 1),
			"final table: the local row highlighted, with the winning kill (%d)" % (kills + 1))
	_check(t.get_rows(Teams.OPFOR) == [viper_p, cobra_p, mamba_p] and t.is_row_dead(Teams.OPFOR, 2), "final table: OPFOR re-sorted, Mamba dead")
	_check(t.get_header_text(Teams.OPFOR) == "OPFOR 0 TICKETS", "final table: OPFOR on 0 tickets (\"%s\")" % t.get_header_text(Teams.OPFOR))
	var takers := _input_takers(t)
	_check(takers.is_empty(), "the table inside the round-end screen takes no input %s" % [takers])

	await _frames(1)
	_check(round_end.restart_button.has_focus() and not round_end.restart_button.disabled, "Restart has the keyboard focus")
	_check(round_end.get_status_text().is_empty(), "no status line")
	round_end.set_status("Can't restart (Busy)")
	_check(round_end.get_status_text() == "Can't restart (Busy)", "set_status() shows a refused restart")
	round_end.set_restart_enabled(false)
	_check(round_end.restart_button.disabled and round_end.menu_button.has_focus(), "disabling Restart moves the focus to Back to menu")
	round_end.set_restart_enabled(true)
	round_end.set_status("")
	_check(not round_end.restart_button.disabled and round_end.get_status_text().is_empty(), "Restart enabled again, status cleared")


func _test_restart() -> bool:
	print("\n-- Restart: a fresh map with the same injected settings")
	_check(_press(round_end.restart_button), "Restart pressed")
	_check(round_end.restart_button.disabled, "Restart disables itself while the new match loads")
	var new_map := await _await_scene_change()
	_check(new_map != null and new_map.scene_file_path == TEST_DESERT, "the test map loads again")
	if new_map == null or not _bind_map():
		_fail("the restarted map is missing a required node")
		return false
	await _ticks(3)
	_check(match_mgr.settings.tickets == TICKETS and match_mgr.get_tickets(Teams.USMC) == TICKETS and match_mgr.get_tickets(Teams.OPFOR) == TICKETS,
			"same tickets (%d each)" % match_mgr.get_tickets(Teams.USMC))
	_check(is_equal_approx(match_mgr.settings.respawn_time, RESPAWN_TIME), "same respawn time")
	_check(not match_mgr.round_over and not round_end.is_open() and local_p.alive and not paused, "a new round is running")
	_check(match_mgr.get_participants() == [local_p], "only the local soldier is in the new match")
	return true


func _test_defeat_and_menu() -> void:
	print("\n-- A lost round reads DEFEAT; Back to menu")
	ui.round_end_delay = 0.0
	conquest.tickets[Teams.USMC] = 1
	var reason := match_mgr.request_suicide(local_p)
	await _frames(2)
	_check(reason.is_empty() and match_mgr.round_over and match_mgr.winning_team == Teams.OPFOR, "USMC ran out of tickets")
	_check(round_end.is_open() and round_end.get_title_text() == "DEFEAT" and round_end.get_title_color() == Teams.ui_color_of(Teams.USMC),
			"DEFEAT in the local team's colour (\"%s\")" % round_end.get_title_text())
	_check(round_end.get_winner_text() == "OPFOR WINS" and round_end.get_winner_color() == Teams.ui_color_of(Teams.OPFOR),
			"winner line \"%s\" in OPFOR's colour" % round_end.get_winner_text())
	var t := round_end.table
	_check(t.get_rows(Teams.USMC) == [local_p] and t.is_row_dead(Teams.USMC, 0) and t.get_rows(Teams.OPFOR).is_empty(),
			"final table: the local soldier, dead; OPFOR empty")
	_check(t.get_header_text(Teams.USMC) == "USMC YOUR TEAM 0 TICKETS", "final table: USMC on 0 tickets (\"%s\")" % t.get_header_text(Teams.USMC))

	_check(_press(round_end.menu_button), "Back to menu pressed")
	var menu := await _await_scene_change() as MainMenu
	_check(menu != null and not paused, "the main menu shows, unpaused")
