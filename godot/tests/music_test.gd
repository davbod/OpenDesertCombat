## Headless test for the menu music: the track loads and loops, MusicPlayer starts it on the
## Music bus when enabled, the music_volume slider reaches the bus, a fade-out ends with the
## player stopped and freed, no player is left once the menu has gone, and the kill-switch is
## respected. Music is switched on for this suite and restored at the end.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/music_test.gd

extends "res://tests/test_base.gd"


func _run() -> void:
	_test_track()
	await _test_kill_switch()
	await _test_menu_cycle()
	await _test_return_during_fade()
	await _test_match_start_leaves_none()

	Music.enabled = false
	_finish()


func _players() -> Array[Node]:
	return root.find_children("MenuMusic", "MusicPlayer", true, false)


func _open_menu() -> MainMenu:
	var menu := _load_map(GameFlow.MAIN_MENU) as MainMenu
	if menu == null:
		_fail("main menu did not load")
	return menu


## Waits (process frames, wall clock) until `cond` holds while watching the level of `sp`.
## Returns {ok, secs, steady}: whether `cond` came true within `timeout`, the wall seconds
## it took, and whether the level only ever moved in the expected direction (rising or falling).
func _watch_fade(sp: AudioStreamPlayer, cond: Callable, rising: bool, timeout: float = 5.0) -> Dictionary:
	var t0 := Time.get_ticks_msec()
	var last := sp.volume_db
	var steady := true
	var ok := true
	while not cond.call():
		if Time.get_ticks_msec() - t0 >= int(timeout * 1000.0):
			ok = false
			break
		await process_frame
		if is_instance_valid(sp):
			var now := sp.volume_db
			if (rising and now < last - 0.01) or (not rising and now > last + 0.01):
				steady = false
			last = now
	return {"ok": ok, "secs": float(Time.get_ticks_msec() - t0) / 1000.0, "steady": steady}


# --- Cases ---

func _test_track() -> void:
	var stream := load(Music.TRACK) as AudioStreamMP3
	_check(stream != null, "the menu track loads as an AudioStreamMP3")
	if stream == null:
		return
	_check(stream.loop, "the menu track loops")
	_check(stream.get_length() > 30.0, "the menu track is a full piece (%.0f s)" % stream.get_length())
	_check(AudioServer.get_bus_index(Music.BUS) >= 0, "the Music bus exists")


func _test_kill_switch() -> void:
	Music.enabled = false
	var menu := _open_menu()
	await _frames(3)
	_check(_players().is_empty(), "kill-switch off: opening the menu makes no music player")
	_check(MusicPlayer.current == null, "kill-switch off: no current player")
	_check(MusicPlayer.play_menu_music(menu) == null, "kill-switch off: play_menu_music returns null")
	_unload_current_scene()
	await _frames(2)


func _test_menu_cycle() -> void:
	Music.enabled = true
	var menu := _open_menu()
	await _frames(3)
	var found := _players()
	_check(found.size() == 1, "the menu starts exactly one music player")
	var player := MusicPlayer.current
	_check(player != null and found.has(player), "current is that player")
	if player == null or player.stream_player == null:
		_fail("no music player to inspect")
		return
	var sp := player.stream_player
	_check(sp.playing, "the music is playing")
	_check(sp.bus == &"Music", "it plays on the Music bus")
	_check(sp.stream is AudioStreamMP3 and (sp.stream as AudioStreamMP3).loop, "the stream loops")
	_check(sp.volume_db < -6.0, "fade-in starts quiet (%.1f dB)" % sp.volume_db)
	# The fade runs on the process clock, so wait for the level, not for a number of physics ticks
	var fade_in: Dictionary = await _watch_fade(sp, func() -> bool: return absf(sp.volume_db) < 0.5, true)
	_check(fade_in.ok, "fade-in reaches full level within the timeout (%.2f dB)" % sp.volume_db)
	_check(fade_in.steady, "the fade-in only ever rises")
	# Designed length is Music.FADE_SECONDS from -40 dB; the lower bound catches a jump to full level
	_check(fade_in.secs > Music.FADE_SECONDS * 0.5 and fade_in.secs < Music.FADE_SECONDS * 2.5, "fade-in takes about the designed %.1f s (%.2f s)" % [Music.FADE_SECONDS, fade_in.secs])

	# The slider moves the bus, not the player
	var bus := AudioServer.get_bus_index(Music.BUS)
	user_settings.music_volume = 0.5
	_check(absf(db_to_linear(AudioServer.get_bus_volume_db(bus)) - 0.5) < 0.01, "music_volume 0.5 sets the Music bus to half")
	_check(absf(sp.volume_db) < 0.5, "the player's own volume is untouched by the slider")
	user_settings.music_volume = 0.0
	_check(AudioServer.is_bus_mute(bus), "music_volume 0 mutes the Music bus")
	user_settings.music_volume = UserSettings.DEFAULT_MUSIC_VOLUME

	# Leaving the menu fades out and frees the player
	_unload_current_scene()
	await _frames(2)
	_check(is_instance_valid(player) and player.fading_out, "leaving the menu starts the fade-out")
	var fade_out: Dictionary = await _watch_fade(sp, func() -> bool: return not is_instance_valid(player), false)
	_check(fade_out.ok, "the fade-out ends with the player freed within the timeout")
	_check(fade_out.steady, "the fade-out only ever falls")
	_check(fade_out.secs > Music.FADE_SECONDS * 0.4 and fade_out.secs < Music.FADE_SECONDS * 2.5, "fade-out takes about the designed %.1f s (%.2f s)" % [Music.FADE_SECONDS, fade_out.secs])
	_check(not is_instance_valid(player), "the player is freed after the fade-out")
	_check(_players().is_empty(), "no music player node is left")
	_check(MusicPlayer.current == null, "current is cleared")
	if menu and is_instance_valid(menu):
		menu.free()


func _test_return_during_fade() -> void:
	_open_menu()
	await _frames(3)
	var first := MusicPlayer.current
	_check(first != null, "a music player is there")
	if first == null:
		return
	_check(await _wait_until(func() -> bool: return absf(first.stream_player.volume_db) < 0.5), "the first fade-in completes")
	_unload_current_scene()
	_check(await _wait_until(func() -> bool: return first.stream_player.volume_db < -3.0), "the fade-out gets part way down")
	_open_menu()
	await _frames(3)
	_check(MusicPlayer.current == first and _players().size() == 1, "coming back during a fade-out reuses the one player")
	_check(first != null and not first.fading_out, "the fade-out is cancelled")
	_check(await _wait_until(func() -> bool: return absf(first.stream_player.volume_db) < 0.5), "the level returns to full within the timeout")
	_check(first.stream_player.playing and absf(first.stream_player.volume_db) < 0.5, "back at full level")
	_unload_current_scene()
	_check(await _wait_until(func() -> bool: return _players().is_empty()), "the second fade-out ends within the timeout")
	_check(_players().is_empty(), "no player left after the second exit")


func _test_match_start_leaves_none() -> void:
	var menu := _open_menu()
	await _frames(3)
	_check(MusicPlayer.current != null, "the menu music is on before the match")
	menu.select_map(Maps.ALL[0]["id"] as String)
	_check(menu.start_match() == OK, "Play starts a match")
	var match_scene := await _await_scene_change()
	_check(match_scene != null, "the match scene arrives")
	_check(MusicPlayer.current != null and MusicPlayer.current.fading_out, "the music keeps fading out over the match start")
	_check(await _wait_until(func() -> bool: return _players().is_empty()), "the fade over the match start ends within the timeout")
	_check(_players().is_empty(), "no music player once the match has started and the fade ended")
	_check(MusicPlayer.current == null, "current is cleared after the match start")
	_unload_current_scene()
