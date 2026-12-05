## Headless test for the audio side of the menus and the match UI: the volume sliders (live
## bus volumes, persisted), the click on every menu button (UI bus), the flag cue for the
## local team only, the resupply cue, and the desert wind (starts with the match, pausable,
## stops at round end). Sfx is switched on for this suite and restored at the end.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/ui_audio_test.gd

extends "res://tests/test_base.gd"

var ui: GameUI
var player: PlayerController
var match_mgr: MatchManager
var conquest: ConquestManager
var deploy: DeployScreen


func _run() -> void:
	Sfx.enabled = true
	Sfx.reset_record()
	if not _load_map(TEST_DESERT):
		Sfx.enabled = false
		_finish()
		return
	await _frames(2)
	ui = _find("GameUI") as GameUI
	player = _find("Player") as PlayerController
	match_mgr = _find("MatchManager") as MatchManager
	conquest = _find("ConquestManager") as ConquestManager
	deploy = _find("DeployScreen") as DeployScreen
	if not (ui and player and match_mgr and conquest and deploy):
		_fail("test_desert.tscn is missing a required node")
		Sfx.enabled = false
		_finish()
		return
	match_mgr.settings.respawn_time = 0.2

	await _test_sliders()
	await _test_clicks()
	await _test_ambience_started()
	await _test_cues()
	await _test_pause_and_round_end()
	await _test_leaving()

	Sfx.enabled = false
	Sfx.reset_record()
	Sfx.rng.randomize()
	user_settings.reset_to_defaults()
	_finish()


func _bus_linear(bus: String) -> float:
	return db_to_linear(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(bus)))


func _nav(action: StringName) -> void:
	_send_action(action, true)
	_send_action(action, false)
	await _frames(1)


func _test_sliders() -> void:
	print("\n-- Settings: SFX / UI / Ambience / Music sliders drive their buses and persist")
	var sm := (load("res://scenes/ui/settings_menu.tscn") as PackedScene).instantiate() as SettingsMenu
	map.add_child(sm)
	await _frames(1)
	sm.open(user_settings)
	await _frames(1)
	var rows := {
		&"sfx_volume": [sm.sfx_slider, "SFX"], &"ui_volume": [sm.ui_slider, "UI"],
		&"ambience_volume": [sm.ambience_slider, "Ambience"], &"music_volume": [sm.music_slider, "Music"],
	}
	_check(sm.get_value_text(&"sfx_volume") == "100 %" and sm.get_value_text(&"ui_volume") == "100 %"
			and sm.get_value_text(&"ambience_volume") == "70 %" and sm.get_value_text(&"music_volume") == "70 %",
			"defaults shown: 100 / 100 / 70 / 70 %")
	var at := 25.0
	for field: StringName in rows:
		var slider := rows[field][0] as HSlider
		var bus := rows[field][1] as String
		slider.value = at
		_check(is_equal_approx(float(user_settings.get(field)), at / 100.0) and absf(_bus_linear(bus) - at / 100.0) < 0.01,
				"%s slider %.0f %%: setting and bus follow (%.2f)" % [field, at, _bus_linear(bus)])
		_check(sm.get_value_text(field) == "%d %%" % int(at), "%s value text" % field)
		at += 10.0
	sm.sfx_slider.value = 0.0
	_check(AudioServer.is_bus_mute(AudioServer.get_bus_index("SFX")), "SFX at 0 mutes its bus")
	sm.sfx_slider.value = 35.0

	# Focus chain: master, effects, interface, ambience, music, Back; Reset climbs to music
	var chain: Array[Control] = [sm.volume_slider, sm.sfx_slider, sm.ui_slider, sm.ambience_slider, sm.music_slider, sm.back_button]
	var ok := true
	for i in range(chain.size() - 1):
		ok = ok and chain[i].get_node(chain[i].focus_neighbor_bottom) == chain[i + 1] \
				and chain[i + 1].get_node(chain[i + 1].focus_neighbor_top) == chain[i]
	_check(ok, "up/down chain runs master, effects, interface, ambience, music, Back")
	_check(sm.reset_button.get_node(sm.reset_button.focus_neighbor_top) == sm.music_slider, "Reset's up goes to Music")
	sm.music_slider.grab_focus()
	await _frames(1)
	var before := user_settings.music_volume
	await _nav(&"ui_right")
	_check(user_settings.music_volume > before, "Right on the Music slider steps it (%.2f to %.2f)" % [before, user_settings.music_volume])

	sm.close()
	var cfg := ConfigFile.new()
	var saved := cfg.load(settings_path) == OK
	_check(saved and is_equal_approx(float(cfg.get_value("audio", "sfx_volume")), 0.35)
			and is_equal_approx(float(cfg.get_value("audio", "ui_volume")), 0.35)
			and is_equal_approx(float(cfg.get_value("audio", "ambience_volume")), 0.45), "closing saved the volumes")
	sm.open(user_settings)
	_press(sm.reset_button)
	_check(is_equal_approx(user_settings.sfx_volume, 1.0) and is_equal_approx(user_settings.ambience_volume, 0.7)
			and is_equal_approx(sm.music_slider.value, 70.0), "Reset restores them and the sliders")
	sm.close()
	sm.queue_free()
	await _frames(1)


func _test_clicks() -> void:
	print("\n-- Every menu button clicks on the UI bus")
	Sfx.reset_record()
	var btn := UiStyle.make_button("Test", Vector2(100, 40))
	map.add_child(btn)
	await _frames(1)
	_press(btn)
	_check(Sfx.count_of(Sfx.UI_CLICK) == 1 and Sfx.last.get("bus") == &"UI" and not bool(Sfx.last.get("is_3d")),
			"one flat click on the UI bus (%s)" % [Sfx.last])
	btn.queue_free()
	var sm := (load("res://scenes/ui/settings_menu.tscn") as PackedScene).instantiate() as SettingsMenu
	map.add_child(sm)
	await _frames(1)
	sm.open(user_settings)
	Sfx.reset_record()
	_press(sm.reset_button)
	_press(sm.invert_y_check)
	_check(Sfx.count_of(Sfx.UI_CLICK) == 2, "Reset and a switch click as well (%d)" % Sfx.count_of(Sfx.UI_CLICK))
	sm.close()
	sm.queue_free()
	user_settings.reset_to_defaults()
	await _frames(1)


func _test_ambience_started() -> void:
	print("\n-- The desert wind starts with the match")
	var wind := ui.ambience_player
	_check(wind != null and wind.playing, "the wind loop is playing")
	if wind == null:
		return
	_check(wind.bus == &"Ambience", "on the Ambience bus (%s)" % wind.bus)
	_check(wind.process_mode == Node.PROCESS_MODE_PAUSABLE, "it is pausable")
	_check(wind.volume_db < -3.0, "and quiet (%.0f dB)" % wind.volume_db)
	_check(wind.stream is AudioStreamWAV and (wind.stream as AudioStreamWAV).loop_mode != AudioStreamWAV.LOOP_DISABLED, "the stream loops")
	_check(Sfx.count_of(Sfx.LOOP_DESERT_WIND) == 0, "no one-shot requests for it")


func _deploy() -> void:
	await _seconds(match_mgr.settings.respawn_time + 0.1)
	deploy.confirm()
	await _ticks(3)


func _test_cues() -> void:
	print("\n-- Flag and resupply cues are for the local team only")
	if ui.participant != null and not ui.participant.alive:
		await _deploy()
	_check(ui.participant != null and ui.participant.alive, "the local player is deployed")
	if ui.participant == null:
		return
	var mine := ui.participant.team
	var enemy := Teams.OPFOR if mine == Teams.USMC else Teams.USMC
	Sfx.reset_record()
	conquest.point_captured.emit("Test Flag", mine)
	_check(Sfx.count_of(Sfx.FLAG_CAPTURED) == 1 and Sfx.last.get("bus") == &"UI" and not bool(Sfx.last.get("is_3d")), "own team captures (flat, UI bus): one flag cue (%d)" % Sfx.count_of(Sfx.FLAG_CAPTURED))
	conquest.point_captured.emit("Test Flag", enemy)
	conquest.point_captured.emit("Test Flag", Teams.NONE)
	_check(Sfx.count_of(Sfx.FLAG_CAPTURED) == 1, "the enemy capturing, or a neutralised flag, is silent")
	_check(player.resupply != null, "the soldier has a resupply tracker")
	Sfx.reset_record()
	player.resupply.completed.emit()
	_check(Sfx.count_of(Sfx.RESUPPLY_COMPLETE) == 1, "resupply complete plays once (%d)" % Sfx.count_of(Sfx.RESUPPLY_COMPLETE))
	_check(Sfx.count_of(Sfx.FLAG_CAPTURED) == 0, "and nothing else")
	player.resupply.completed.emit()
	_check(Sfx.count_of(Sfx.RESUPPLY_COMPLETE) == 2, "a second completion plays once more, not twice")


func _test_pause_and_round_end() -> void:
	print("\n-- Wind pauses with the pause menu and stops at round end")
	var wind := ui.ambience_player
	if wind == null:
		_fail("no wind player")
		return
	ui.open_pause_menu()
	await _frames(2)
	_check(paused and not wind.can_process(), "the pause menu pauses the game and the wind with it")
	ui.close_pause_menu()
	await _frames(2)
	_check(not paused and wind.can_process() and wind.playing, "closing it resumes the wind")
	ui.round_end_delay = 0.0
	conquest.tickets[Teams.USMC] = 1
	conquest.on_player_killed(Teams.USMC)
	await _frames(2)
	_check(not wind.playing, "the wind stops when the round ends")


func _test_leaving() -> void:
	print("\n-- Leaving the match frees the wind")
	var wind_ref: WeakRef = weakref(ui.ambience_player)
	_unload_current_scene()
	await _frames(3)
	_check(wind_ref.get_ref() == null, "the wind player is gone with the match scene")
