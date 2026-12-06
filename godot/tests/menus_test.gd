## Headless test for Sprint 4.3 — the shell menus: the main menu (buttons, keyboard focus,
## version, the link bar), the settings panel (live apply, value texts, Reset to defaults,
## saving to the settings' path), the Play panel (maps, options, Start → the match gets
## those settings), and the pause menu in a match (Settings sub-panel, Esc and Back, Suicide,
## Quit to menu, and the overlay when pausing is off).
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/menus_test.gd
## Exits non-zero if any check fails. Helpers live in test_base.gd.

extends "res://tests/test_base.gd"

var menu: MainMenu
var ui: GameUI
var player: PlayerController
var match_mgr: MatchManager
var conquest: ConquestManager
var deploy: DeployScreen
var pause_menu: PauseMenu


func _run() -> void:
	if not await _open_main_menu():
		_finish()
		return
	await _test_main_menu()
	await _test_settings_from_main_menu()
	await _test_settings_panel()
	await _test_settings_for_other_instance()
	await _test_play_panel()
	await _test_start_match()
	await _test_pause_menu()
	await _test_pause_off()
	user_settings.reset_to_defaults()
	_finish()


# --- Helpers ---

func _open_main_menu() -> bool:
	menu = _load_map(GameFlow.MAIN_MENU) as MainMenu
	if menu == null:
		_fail("%s did not load as a MainMenu" % GameFlow.MAIN_MENU)
		return false
	await _frames(2)
	return true


func _bind_map() -> void:
	ui = _find("GameUI") as GameUI
	player = _find("Player") as PlayerController
	match_mgr = _find("MatchManager") as MatchManager
	conquest = _find("ConquestManager") as ConquestManager
	deploy = _find("DeployScreen") as DeployScreen
	pause_menu = _find("PauseMenu") as PauseMenu


func _focus() -> Control:
	return root.gui_get_focus_owner()


## One key press and release of a UI action (ui_up, ui_cancel, ...), then a frame.
func _nav(action: StringName) -> void:
	_send_action(action, true)
	_send_action(action, false)
	await _frames(1)


## Esc in a match: the `menu` action, read by GameUI.
func _press_esc() -> void:
	await _nav(&"menu")


func _saved_value(section: String, key: String) -> Variant:
	var cfg := ConfigFile.new()
	if cfg.load(settings_path) != OK:
		return null
	return cfg.get_value(section, key)


# --- Main menu ---

func _test_main_menu() -> void:
	print("\n-- Main menu: title, buttons, keyboard focus, version, link bar")
	_check(menu.title_label.text == "OPENDESERTCOMBAT", "title \"%s\"" % menu.title_label.text)
	_check(menu.get_page() == MainMenu.Page.MAIN, "starts on the main page")
	_check(menu.play_button.is_visible_in_tree() and menu.settings_button.is_visible_in_tree() and menu.quit_button.is_visible_in_tree(),
			"Play, Settings and Quit are shown")
	_check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "the mouse is visible")
	var version := ProjectSettings.get_setting("application/config/version", "") as String
	_check(not version.is_empty() and menu.version_label.text.contains(version), "version label \"%s\" shows application/config/version" % menu.version_label.text)

	_check(_focus() == menu.play_button, "keyboard focus starts on Play")
	await _nav(&"ui_down")
	_check(_focus() == menu.settings_button, "Down: Settings")
	await _nav(&"ui_down")
	_check(_focus() == menu.quit_button, "Down: Quit")
	await _nav(&"ui_up")
	await _nav(&"ui_up")
	_check(_focus() == menu.play_button, "Up, Up: back on Play")

	_check(menu.link_buttons.size() == CommunityLinks.ALL.size(), "the link bar has one button per CommunityLinks.ALL entry (%d)" % menu.link_buttons.size())
	_check(CommunityLinks.ALL.size() == 1 and CommunityLinks.ALL[0]["url"] == CommunityLinks.GITHUB_URL, "GitHub is the only link")
	var github: Button = menu.link_buttons[0] if not menu.link_buttons.is_empty() else null
	_check(github != null and github.text == "GitHub" and github.get_meta(&"url") == CommunityLinks.GITHUB_URL and github.is_visible_in_tree(),
			"the GitHub button links to %s" % CommunityLinks.GITHUB_URL)
	_check(MainMenu.GITHUB_URL == CommunityLinks.GITHUB_URL, "MainMenu.GITHUB_URL names the same link")
	var opened: Array = []
	menu.link_opened.connect(func(url: String) -> void: opened.append(url))
	_press(github)
	_check(opened == [CommunityLinks.GITHUB_URL], "pressing it emits link_opened(%s)" % [opened])
	_check(menu.shell_open_count == 0, "headless: OS.shell_open is not called")
	_check(not menu.open_link("https://example.com/") and opened.size() == 1, "a URL outside CommunityLinks is refused")


func _test_settings_from_main_menu() -> void:
	print("\n-- Settings from the main menu: opens; Back and Esc return")
	var sm := menu.settings_menu
	_check(not FileAccess.file_exists(settings_path), "no settings file yet")
	_press(menu.settings_button)
	await _frames(1)
	_check(sm.is_open() and menu.get_page() == MainMenu.Page.SETTINGS, "Settings opens the settings panel")
	_check(not menu.play_button.is_visible_in_tree(), "the main buttons are hidden")
	_check(sm.get_settings() == user_settings, "it edits the Settings autoload")
	_check(_focus() == sm.sensitivity_slider, "focus on the first setting")
	# A short window: the rows scroll and the buttons stay on screen
	var full_size := sm.size
	sm.size = Vector2(1280.0, 520.0)
	sm._fit_scroll()
	await _frames(2)
	var rows := sm.scroll.get_child(0) as Control
	_check(sm.scroll.custom_minimum_size.y < rows.get_combined_minimum_size().y, "short window: the rows are shorter than their content, so they scroll")
	var menu_bottom := sm.get_global_rect().end.y + 0.5
	_check(sm.back_button.get_global_rect().end.y <= menu_bottom and sm.reset_button.get_global_rect().end.y <= menu_bottom, "short window: Reset and Back stay inside the menu area")
	sm.size = Vector2(1280.0, 1400.0)
	sm._fit_scroll()
	await _frames(2)
	_check(is_equal_approx(sm.scroll.custom_minimum_size.y, rows.get_combined_minimum_size().y), "tall window: no scrolling needed, the rows show in full")
	sm.size = full_size
	sm._fit_scroll()
	await _frames(1)
	_press(sm.back_button)
	await _frames(1)
	_check(not sm.is_open() and menu.get_page() == MainMenu.Page.MAIN and menu.play_button.is_visible_in_tree(), "Back returns to the main page")
	_check(_focus() == menu.settings_button, "focus back on Settings")
	_check(FileAccess.file_exists(settings_path), "closing saved to the redirected path")

	_press(menu.settings_button)
	await _frames(1)
	await _nav(&"ui_cancel")
	_check(not sm.is_open() and menu.get_page() == MainMenu.Page.MAIN, "Esc returns as well")


func _test_settings_panel() -> void:
	print("\n-- Settings panel: live apply, value texts, keyboard, Reset to defaults")
	var sm := menu.settings_menu
	_press(menu.settings_button)
	await _frames(1)
	_check(sm.get_value_text(&"mouse_sensitivity") == "1.00×" and sm.get_value_text(&"invert_y") == "Off"
			and sm.get_value_text(&"fov") == "80°" and sm.get_value_text(&"fullscreen") == "Off"
			and sm.get_value_text(&"master_volume") == "100 %", "defaults shown as 1.00× / Off / 80° / Off / 100 %")
	_check(is_equal_approx(sm.sensitivity_slider.min_value, UserSettings.SENSITIVITY_MIN) and is_equal_approx(sm.sensitivity_slider.max_value, UserSettings.SENSITIVITY_MAX)
			and is_equal_approx(sm.fov_slider.min_value, 60.0) and is_equal_approx(sm.fov_slider.max_value, 100.0)
			and is_equal_approx(sm.volume_slider.max_value, 100.0), "ranges: sensitivity 0.1–3.0, FOV 60–100, volume 0–100")

	sm.sensitivity_slider.value = 2.0
	_check(is_equal_approx(user_settings.mouse_sensitivity, 2.0) and sm.get_value_text(&"mouse_sensitivity") == "2.00×", "the sensitivity slider applies at once (2.00×)")
	_check(_focus() == sm.sensitivity_slider, "the slider has focus")
	await _nav(&"ui_right")
	_check(is_equal_approx(user_settings.mouse_sensitivity, 2.05), "Right on it: 2.05× (%.2f)" % user_settings.mouse_sensitivity)
	await _nav(&"ui_down")
	_check(_focus() == sm.invert_y_check, "Down: the invert switch")
	_press(sm.invert_y_check)
	_check(user_settings.invert_y and sm.get_value_text(&"invert_y") == "On", "invert Y on")
	sm.fov_slider.value = 95.0
	_check(is_equal_approx(user_settings.fov, 95.0) and sm.get_value_text(&"fov") == "95°", "FOV 95°")
	sm.volume_slider.value = 40.0
	var bus_volume := db_to_linear(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Master")))
	_check(is_equal_approx(user_settings.master_volume, 0.4) and sm.get_value_text(&"master_volume") == "40 %", "volume 40 %")
	_check(absf(bus_volume - 0.4) < 0.01, "the Master bus follows (%.2f)" % bus_volume)
	_press(sm.fullscreen_check)
	_check(user_settings.fullscreen and sm.get_value_text(&"fullscreen") == "On", "fullscreen on (headless leaves the window alone)")

	var changes := [0]
	var count := func() -> void: changes[0] += 1
	user_settings.changed.connect(count)
	_press(sm.reset_button)
	user_settings.changed.disconnect(count)
	_check(changes[0] == 1, "Reset to defaults emits `changed` once (%d)" % changes[0])
	_check(is_equal_approx(user_settings.mouse_sensitivity, 1.0) and not user_settings.invert_y and is_equal_approx(user_settings.fov, 80.0)
			and is_equal_approx(user_settings.master_volume, 1.0) and not user_settings.fullscreen, "every setting back to its default")
	_check(is_equal_approx(sm.sensitivity_slider.value, 1.0) and not sm.invert_y_check.button_pressed and is_equal_approx(sm.fov_slider.value, 80.0)
			and is_equal_approx(sm.volume_slider.value, 100.0) and not sm.fullscreen_check.button_pressed
			and sm.get_value_text(&"mouse_sensitivity") == "1.00×" and sm.get_value_text(&"master_volume") == "100 %", "the controls show the defaults again")

	sm.fov_slider.value = 72.0
	await _nav(&"ui_cancel")
	_check(not sm.is_open(), "Esc closes the panel")
	_check(is_equal_approx(float(_saved_value("video", "fov")), 72.0), "closing saved FOV 72 to the redirected path")
	user_settings.reset_to_defaults()


func _test_settings_for_other_instance() -> void:
	print("\n-- SettingsMenu.open(settings): edits that instance and saves to its path")
	var custom := UserSettings.new()
	custom.path = "user://menus_test_custom_%d.cfg" % OS.get_process_id()
	var panel := (load("res://scenes/ui/settings_menu.tscn") as PackedScene).instantiate() as SettingsMenu
	menu.add_child(panel)
	await _frames(1)
	_check(not panel.is_open(), "a new panel starts hidden")
	panel.open(custom)
	panel.fov_slider.value = 70.0
	_check(is_equal_approx(custom.fov, 70.0) and is_equal_approx(user_settings.fov, UserSettings.DEFAULT_FOV), "edits the given settings, not the autoload")
	var closed := [false]
	panel.closed.connect(func() -> void: closed[0] = true)
	panel.close()
	var cfg := ConfigFile.new()
	_check(closed[0] and not panel.is_open(), "close() hides it and emits `closed`")
	_check(cfg.load(custom.path) == OK and is_equal_approx(float(cfg.get_value("video", "fov", 0.0)), 70.0), "saved to that instance's path")
	DirAccess.remove_absolute(custom.path)
	panel.queue_free()
	custom.free()


# --- Play ---

func _test_play_panel() -> void:
	print("\n-- Play: the map list and the match options")
	_press(menu.play_button)
	await _frames(1)
	_check(menu.get_page() == MainMenu.Page.PLAY and not menu.play_button.is_visible_in_tree(), "Play opens the Play panel")
	_check(menu.map_buttons.size() == Maps.ALL.size(), "one map button per Maps.ALL entry (%d)" % menu.map_buttons.size())
	var names_ok := true
	for i in range(mini(menu.map_buttons.size(), Maps.ALL.size())):
		names_ok = names_ok and menu.map_buttons[i].text == Maps.ALL[i]["name"]
	_check(names_ok, "the buttons carry the map names")
	_check(menu.map_buttons[0].button_pressed and menu.get_selected_map_id() == Maps.ALL[0]["id"], "the first map is selected")
	_check(_focus() == menu.start_button, "focus on START")

	var s := menu.get_match_settings()
	_check(s.tickets == 300 and is_equal_approx(s.respawn_time, 10.0) and not s.friendly_fire, "options default to 300 / 10 s / off")
	_check(menu.get_option_text(menu.tickets_slider) == "300" and menu.get_option_text(menu.respawn_slider) == "10 s"
			and menu.get_option_text(menu.friendly_fire_check) == "Off", "shown as 300 / 10 s / Off (%s / %s / %s)"
			% [menu.get_option_text(menu.tickets_slider), menu.get_option_text(menu.respawn_slider), menu.get_option_text(menu.friendly_fire_check)])
	_check(is_equal_approx(menu.tickets_slider.min_value, MatchSettings.TICKETS_MIN) and is_equal_approx(menu.tickets_slider.max_value, MatchSettings.TICKETS_MAX)
			and is_equal_approx(menu.respawn_slider.max_value, MatchSettings.RESPAWN_TIME_MAX), "ranges from MatchSettings")
	_check(is_equal_approx(menu.bots_slider.min_value, 0.0) and is_equal_approx(menu.bots_slider.max_value, 16.0)
			and s.bots_per_team == 4 and menu.get_option_text(menu.bots_slider) == "4", "bots per team: slider 0-16, default 4")
	_check(menu.get_option_text(menu.time_of_day_switch) == "Day" and s.time_of_day == MatchSettings.TimeOfDay.DAY
			and not menu.time_of_day_switch.button_pressed, "time of day: Day by default")

	await _nav(&"ui_cancel")
	_check(menu.get_page() == MainMenu.Page.MAIN and _focus() == menu.play_button, "Esc returns to the main page, focus on Play")
	_press(menu.play_button)
	await _frames(1)

	await _nav(&"ui_up")
	_check(_focus() == menu.time_of_day_switch, "Up from START: the time-of-day switch (last of the match options)")
	await _nav(&"ui_up")
	_check(_focus() == menu.bots_slider, "Up again: the bots slider")
	await _nav(&"ui_up")
	_check(_focus() == menu.friendly_fire_check, "Up again: the friendly-fire switch")
	await _nav(&"ui_up")
	await _nav(&"ui_up")
	_check(_focus() == menu.tickets_slider, "Up, Up: the tickets slider")
	await _nav(&"ui_right")
	_check(is_equal_approx(menu.tickets_slider.value, 350.0), "Right: 350 tickets (%d)" % menu.tickets_slider.value)
	await _nav(&"ui_left")
	await _nav(&"ui_left")
	_check(is_equal_approx(menu.tickets_slider.value, 250.0) and menu.get_option_text(menu.tickets_slider) == "250", "Left, Left: 250")
	_check(MainMenu.step_tickets(90, 1) == 100.0 and MainMenu.step_tickets(100, 1) == 150.0 and MainMenu.step_tickets(100, -1) == 90.0
			and MainMenu.step_tickets(1000, 1) == 1250.0 and MainMenu.step_tickets(1000, -1) == 950.0
			and MainMenu.step_tickets(5000, 1) == 5000.0 and MainMenu.step_tickets(10, -1) == 10.0, "ticket steps: 10 to 100, 50 to 1000, then 250, within 10–5000")


func _test_start_match() -> void:
	print("\n-- Start with 150 tickets / 5 s / friendly fire on")
	menu.tickets_slider.value = 150
	menu.respawn_slider.value = 5
	_press(menu.friendly_fire_check)
	_check(menu.get_option_text(menu.tickets_slider) == "150" and menu.get_option_text(menu.respawn_slider) == "5 s"
			and menu.get_option_text(menu.friendly_fire_check) == "On", "shown as 150 / 5 s / On")
	menu.bots_slider.value = 7
	_check(menu.get_option_text(menu.bots_slider) == "7" and menu.get_match_settings().bots_per_team == 7, "bots slider: shown as 7 and carried into the settings")
	menu.bots_slider.value = 4
	_press(menu.time_of_day_switch)
	_check(menu.get_option_text(menu.time_of_day_switch) == "Night" and menu.get_match_settings().time_of_day == MatchSettings.TimeOfDay.NIGHT,
			"time-of-day switch: shown as Night and carried into the settings")
	var s := menu.get_match_settings()
	_check(s.tickets == 150 and is_equal_approx(s.respawn_time, 5.0) and s.friendly_fire and s.deploy_on_join and s.allow_pause
			and s.map_path == Maps.ALL[0]["scene"], "get_match_settings(): 150 / 5 s / on, deploy on join, first map")

	_press(menu.start_button)
	var started := await _await_scene_change()
	_check(started != null and started.scene_file_path == Maps.ALL[0]["scene"], "Start loads the map")
	if started == null:
		return
	_bind_map()
	await _ticks(3)
	if not (ui and player and match_mgr and conquest and deploy and pause_menu):
		_fail("the map is missing a required node")
		return
	var ms := match_mgr.settings
	_check(ms.time_of_day == MatchSettings.TimeOfDay.NIGHT, "the match got Night")
	_check(ms.tickets == 150 and is_equal_approx(ms.respawn_time, 5.0) and ms.friendly_fire and ms.deploy_on_join, "the match got 150 / 5 s / friendly fire on")
	_check(conquest.tickets[Teams.USMC] == 150 and conquest.tickets[Teams.OPFOR] == 150, "both teams start with 150 tickets")
	_check(deploy.is_open() and not player.is_alive(), "the soldier joins on the deploy screen")
	deploy.confirm()
	await _ticks(2)
	_check(player.is_alive() and not deploy.is_open(), "deployed")
	var hc := player.health_component
	var hp := hc.current_health
	hc.take_damage(10.0, _make_actor(Teams.USMC))
	_check(is_equal_approx(hc.current_health, hp - 10.0), "teammate damage applies (%.0f → %.0f)" % [hp, hc.current_health])


# --- Pause menu ---

func _test_pause_menu() -> void:
	print("\n-- Pause menu: Settings sub-panel, Esc back then close, Suicide, Quit to menu")
	await _press_esc()
	_check(pause_menu.is_open() and paused, "Esc opens the pause menu and pauses")
	await _frames(1)
	_check(pause_menu.get_title() == "PAUSED", "title \"%s\"" % pause_menu.get_title())
	_check(pause_menu.get_status().is_empty(), "no status line")
	_check(_focus() == pause_menu.resume_button, "focus on Resume")
	_check(not pause_menu.suicide_button.disabled, "Suicide is enabled while deployed")
	for btn: Button in [pause_menu.resume_button, pause_menu.change_button, pause_menu.suicide_button, pause_menu.settings_button, pause_menu.quit_button]:
		if not btn.is_visible_in_tree():
			_fail("pause button \"%s\" is not shown" % btn.text)

	var sm := pause_menu.settings_menu
	_press(pause_menu.settings_button)
	await _frames(1)
	_check(sm.is_open() and not pause_menu.resume_button.is_visible_in_tree(), "Settings opens the sub-panel in place of the buttons")
	sm.fov_slider.value = 90.0
	sm.sensitivity_slider.value = 1.5
	_check(is_equal_approx(user_settings.fov, 90.0) and is_equal_approx(player.camera.fov, 90.0), "the FOV slider applies to the player's camera at once")
	_check(is_equal_approx(user_settings.mouse_sensitivity, 1.5), "the sensitivity slider updates Settings")
	await _press_esc()
	_check(pause_menu.is_open() and not sm.is_open() and paused, "Esc goes back to the buttons without closing the menu")
	_check(pause_menu.resume_button.is_visible_in_tree() and _focus() == pause_menu.settings_button, "buttons back, focus on Settings")
	_check(is_equal_approx(float(_saved_value("video", "fov")), 90.0) and is_equal_approx(float(_saved_value("input", "mouse_sensitivity")), 1.5),
			"closing the panel saved FOV 90 and 1.50× to the redirected path")
	await _press_esc()
	_check(not pause_menu.is_open() and not paused, "Esc again closes the menu and resumes")

	print("\n-- Controller Back (ui_cancel) and the Resume button")
	ui.open_pause_menu()
	_press(pause_menu.settings_button)
	await _frames(1)
	await _nav(&"ui_cancel")
	_check(pause_menu.is_open() and not sm.is_open(), "Back closes the settings panel first")
	await _nav(&"ui_cancel")
	_check(not pause_menu.is_open() and not paused, "Back again resumes")
	ui.open_pause_menu()
	_press(pause_menu.resume_button)
	await _frames(1)
	_check(not pause_menu.is_open() and not paused, "Resume closes the menu")

	print("\n-- Suicide")
	var p := player.participant
	var deaths := p.deaths
	await _press_esc()
	_press(pause_menu.suicide_button)
	await _frames(1)
	_check(not player.is_alive() and p.deaths == deaths + 1, "Suicide: dead (deaths %d)" % p.deaths)
	_check(not pause_menu.is_open() and deploy.is_open() and not paused, "the menu closed and the deploy screen is up")
	await _press_esc()
	_check(pause_menu.is_open() and pause_menu.suicide_button.disabled, "dead: Suicide is disabled")
	await _frames(1)
	await _nav(&"ui_down")
	await _nav(&"ui_down")
	_check(_focus() == pause_menu.settings_button, "Down, Down from Resume skips the disabled Suicide")
	_check(not _press(pause_menu.suicide_button) and p.deaths == deaths + 1, "it can't be pressed")

	print("\n-- Quit to menu")
	_press(pause_menu.quit_button)
	var back := await _await_scene_change() as MainMenu
	_check(back != null and not paused, "Quit to menu shows the main menu, unpaused")
	_check(get_nodes_in_group(MatchManager.GROUP).is_empty(), "no match left")
	user_settings.reset_to_defaults()


func _test_pause_off() -> void:
	print("\n-- allow_pause = false: the menu is an overlay; the world keeps running")
	var s := MatchSettings.new()
	s.allow_pause = false
	if not _load_map(TEST_DESERT, s):
		return
	_bind_map()
	await _ticks(20)
	await _press_esc()
	await _frames(1)
	_check(pause_menu.is_open() and not paused, "the menu opens, the tree is not paused")
	_check(pause_menu.get_status() == "Pausing is off in this match", "the status says so (\"%s\")" % pause_menu.get_status())
	_check(pause_menu.get_title() == "MATCH MENU", "title \"%s\"" % pause_menu.get_title())
	var t := match_mgr.match_time
	var start := player.global_position
	Input.action_press("move_forward")
	await _ticks(20)
	Input.action_release("move_forward")
	var moved := Vector2(player.global_position.x - start.x, player.global_position.z - start.z).length()
	_check(match_mgr.match_time > t, "match time keeps running")
	_check(moved < 0.05, "the soldier doesn't move under move_forward (%.2f m)" % moved)
	await _press_esc()
	_check(not pause_menu.is_open() and player.input_enabled, "Esc closes it; input back on")
	start = player.global_position
	Input.action_press("move_forward")
	await _ticks(20)
	Input.action_release("move_forward")
	moved = Vector2(player.global_position.x - start.x, player.global_position.z - start.z).length()
	_check(moved > 1.0, "and the same key walks again (%.1f m)" % moved)
