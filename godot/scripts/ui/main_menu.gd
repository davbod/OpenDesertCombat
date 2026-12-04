## MainMenu — the boot screen: Play (map list + match options), Settings, Quit, and the
## project link. Play builds a MatchSettings and hands it to GameFlow.start_match().
## Link URLs come only from code constants, never from a settings file.
## Sprint 4.3 foundation stub. Workstream A designs the real menu (and CommunityLinks).

extends Control
class_name MainMenu

signal link_opened(url: String)

const GITHUB_URL := "https://github.com/davbod/OpenDesertCombat"

var _selected_map_id: String = ""

var _main_panel: Control
var _play_panel: Control
var _map_buttons: Dictionary = {}  # map id -> Button
var _map_description: Label
var _tickets_spin: SpinBox
var _respawn_spin: SpinBox
var _friendly_fire_check: CheckBox
var _status_label: Label
var _play_button: Button
var _start_button: Button

@onready var settings_menu: SettingsMenu = %SettingsMenu


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build()
	settings_menu.closed.connect(show_main)
	_select_map(Maps.ALL[0]["id"] as String)
	show_main()


func show_main() -> void:
	_play_panel.hide()
	if settings_menu.is_open():
		settings_menu.close()  # emits closed → show_main() again, harmless
	_main_panel.show()
	_play_button.grab_focus.call_deferred()


func show_play() -> void:
	_main_panel.hide()
	_play_panel.show()
	_status_label.text = ""
	_start_button.grab_focus.call_deferred()


func show_settings() -> void:
	_main_panel.hide()
	_play_panel.hide()
	settings_menu.open()


## The match the Play panel describes. Soldiers join on the deploy screen.
func get_match_settings() -> MatchSettings:
	var s := MatchSettings.new()
	s.map_path = Maps.get_map(_selected_map_id)["scene"] as String
	s.tickets = int(_tickets_spin.value)
	s.respawn_time = _respawn_spin.value
	s.friendly_fire = _friendly_fire_check.button_pressed
	s.allow_pause = true
	s.deploy_on_join = true
	return s


## Starts the match from the Play panel's options.
func start_match() -> Error:
	var game := GameFlow.get_instance()
	var err := game.start_match(get_match_settings()) if game else ERR_UNCONFIGURED
	if err != OK:
		_status_label.text = "Can't start the match (%s)" % error_string(err)
	return err


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("menu") and not _main_panel.visible:
		show_main()
		get_viewport().set_input_as_handled()


func _open_link(url: String) -> void:
	link_opened.emit(url)
	if DisplayServer.get_name() != "headless":
		OS.shell_open(url)


func _quit() -> void:
	var game := GameFlow.get_instance()
	if game:
		game.quit_game()
	else:
		get_tree().quit()


func _select_map(map_id: String) -> void:
	_selected_map_id = map_id
	for id: String in _map_buttons:
		(_map_buttons[id] as Button).set_pressed_no_signal(id == map_id)
	_map_description.text = Maps.get_map(map_id)["description"] as String


# --- Layout ---

func _build() -> void:
	var background := ColorRect.new()
	background.color = UiStyle.MENU_BACKGROUND
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	move_child(background, 0)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 24)
	center.add_child(column)
	var title := UiStyle.make_label("OpenDesertCombat", UiStyle.FONT_TITLE, UiStyle.ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)

	_main_panel = _build_main_panel()
	column.add_child(_main_panel)
	_play_panel = _build_play_panel()
	column.add_child(_play_panel)

	var footer := HBoxContainer.new()
	footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	footer.offset_top = -56
	footer.offset_left = 24
	footer.offset_right = -24
	footer.offset_bottom = -16
	add_child(footer)
	var version: String = ProjectSettings.get_setting("application/config/version", "")
	var version_label := UiStyle.make_label("v%s" % version, UiStyle.FONT_SMALL, UiStyle.TEXT_DIM)
	version_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(version_label)
	var github := UiStyle.make_button("GitHub", Vector2(120, 36))
	github.tooltip_text = GITHUB_URL
	github.pressed.connect(_open_link.bind(GITHUB_URL))
	footer.add_child(github)
	# The settings panel draws above everything else
	move_child(settings_menu, get_child_count() - 1)


func _build_main_panel() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	_play_button = UiStyle.make_button("Play")
	_play_button.pressed.connect(show_play)
	box.add_child(_play_button)
	var settings_button := UiStyle.make_button("Settings")
	settings_button.pressed.connect(show_settings)
	box.add_child(settings_button)
	var quit_button := UiStyle.make_button("Quit")
	quit_button.pressed.connect(_quit)
	box.add_child(quit_button)
	return box


func _build_play_panel() -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiStyle.panel_style())
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)

	box.add_child(UiStyle.make_label("MAP", UiStyle.FONT_SUBHEADING, UiStyle.ACCENT))
	var maps := HBoxContainer.new()
	box.add_child(maps)
	var group := ButtonGroup.new()
	for m in Maps.ALL:
		var map_id := m["id"] as String
		var btn := UiStyle.make_button(m["name"] as String)
		btn.toggle_mode = true
		btn.button_group = group
		UiStyle.style_toggle(btn, UiStyle.ACCENT)
		btn.pressed.connect(_select_map.bind(map_id))
		maps.add_child(btn)
		_map_buttons[map_id] = btn
	_map_description = UiStyle.make_label("", UiStyle.FONT_SMALL, UiStyle.TEXT_DIM)
	_map_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_map_description.custom_minimum_size = Vector2(480, 0)
	box.add_child(_map_description)

	box.add_child(UiStyle.make_label("MATCH OPTIONS", UiStyle.FONT_SUBHEADING, UiStyle.ACCENT))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	box.add_child(grid)
	var defaults := MatchSettings.new()
	grid.add_child(UiStyle.make_label("Tickets per team"))
	_tickets_spin = _make_spin(MatchSettings.TICKETS_MIN, MatchSettings.TICKETS_MAX, 10, defaults.tickets)
	grid.add_child(_tickets_spin)
	grid.add_child(UiStyle.make_label("Respawn time (s)"))
	_respawn_spin = _make_spin(0, MatchSettings.RESPAWN_TIME_MAX, 1, defaults.respawn_time)
	grid.add_child(_respawn_spin)
	grid.add_child(UiStyle.make_label("Friendly fire"))
	_friendly_fire_check = CheckBox.new()
	_friendly_fire_check.button_pressed = defaults.friendly_fire
	grid.add_child(_friendly_fire_check)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	box.add_child(buttons)
	var back := UiStyle.make_button("Back", Vector2(160, 48))
	back.pressed.connect(show_main)
	buttons.add_child(back)
	_start_button = UiStyle.make_button("Start", Vector2(160, 48))
	_start_button.pressed.connect(func() -> void: start_match())
	buttons.add_child(_start_button)
	_status_label = UiStyle.make_label("", UiStyle.FONT_SMALL, UiStyle.STATUS)
	box.add_child(_status_label)
	return panel


func _make_spin(min_value: float, max_value: float, step: float, value: float) -> SpinBox:
	var spin := SpinBox.new()
	spin.min_value = min_value
	spin.max_value = max_value
	spin.step = step
	spin.value = value
	spin.custom_minimum_size = Vector2(140, 0)
	return spin
