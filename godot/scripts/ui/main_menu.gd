## MainMenu — the boot screen: Play (map list + match options), Settings, Quit, and the
## community links. Play builds a MatchSettings and hands it to GameFlow.start_match().
## Link URLs come only from CommunityLinks (code constants), never from a settings file.
##
## Layout (1920×1080 canvas, scaled with the window): a desert dusk drawn in code behind
## everything; the title, a blue / accent / red rule and the tagline centred at the top;
## below it one page at a time:
## - MAIN: PLAY (the accent button), SETTINGS, QUIT in a centred column.
## - PLAY: a "NEW MATCH" panel: the map list and the selected map's description, then the
##   match options (tickets, respawn time, friendly fire) as "label | control | value" rows,
##   a status line, and Back / START.
## - SETTINGS: the shared SettingsMenu panel.
## A footer strip holds the version (left), the key hints (centre) and the link bar (right).
##
## Keyboard / controller: every page puts focus on its main control; up/down moves, left/right
## moves a focused slider, Enter selects, Esc (any `ui_cancel`) goes back to MAIN.

extends Control
class_name MainMenu

signal link_opened(url: String)

enum Page { MAIN, PLAY, SETTINGS }

## Kept for the 4.3 screen contract; the links themselves live in CommunityLinks.ALL.
const GITHUB_URL := CommunityLinks.GITHUB_URL
const TITLE := "OPENDESERTCOMBAT"
const TAGLINE := "Infantry, armour and aircraft on one open battlefield"

const HEADER_TOP: float = 100.0  ## Title block from the top of the canvas
const PAGES_TOP: float = 320.0  ## Where the PLAY and SETTINGS panels' area starts
const MAIN_PAGE_TOP: float = 420.0  ## Where the MAIN buttons start
const FOOTER_HEIGHT: float = 64.0
const NAV_BUTTON_SIZE := Vector2(380, 64)
const RESPAWN_TIME_STEP: float = 1.0
const TICKETS_STEP: float = 10.0

## The controls (tests and the screenshot script reach them here)
var play_button: Button
var settings_button: Button
var quit_button: Button
var map_buttons: Array[Button] = []  ## One per Maps.ALL entry, same order; meta "map_id"
var tickets_slider: HSlider
var respawn_slider: HSlider
var friendly_fire_check: CheckButton
var bots_slider: HSlider
var time_of_day_switch: CheckButton  ## Pressed = night
var start_button: Button
var back_button: Button  ## The Play panel's Back
var link_buttons: Array[Button] = []  ## One per CommunityLinks.ALL entry, same order; meta "url"
var title_label: Label
var version_label: Label
## Links handed to the browser. Headless runs (tests) never open one.
var shell_open_count: int = 0

var _page: Page = Page.MAIN
var _selected_map_id: String = ""
var _main_page: Control
var _play_page: Control
var _map_description: Label
var _status_label: Label
var _hint_label: Label

@onready var settings_menu: SettingsMenu = %SettingsMenu


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	theme = SettingsMenu.menu_theme()
	_build()
	settings_menu.closed.connect(_on_settings_closed)
	select_map(Maps.ALL[0]["id"] as String)
	_wire_play_focus()
	show_main()
	MusicPlayer.play_menu_music(self)


func _exit_tree() -> void:
	MusicPlayer.fade_out_menu_music()


# --- Pages ---

func show_main() -> void:
	var from := _page
	_page = Page.MAIN
	if settings_menu.is_open():
		settings_menu.close()  # saves; its `closed` is ignored now that the page is MAIN
	_play_page.hide()
	_main_page.show()
	_update_hint()
	var focus := settings_button if from == Page.SETTINGS else play_button
	focus.grab_focus.call_deferred()


func show_play() -> void:
	_page = Page.PLAY
	if settings_menu.is_open():
		settings_menu.close()
	_main_page.hide()
	_play_page.show()
	set_status("")
	start_button.disabled = false
	_update_hint()
	start_button.grab_focus.call_deferred()


func show_settings() -> void:
	_page = Page.SETTINGS
	_main_page.hide()
	_play_page.hide()
	_update_hint()
	settings_menu.open()


func get_page() -> Page:
	return _page


# --- Play ---

## The match the Play panel describes. Soldiers join on the deploy screen.
func get_match_settings() -> MatchSettings:
	var s := MatchSettings.new()
	s.map_path = Maps.get_map(_selected_map_id)["scene"] as String
	s.tickets = int(tickets_slider.value)
	s.respawn_time = respawn_slider.value
	s.friendly_fire = friendly_fire_check.button_pressed
	s.bots_per_team = roundi(bots_slider.value)
	s.time_of_day = MatchSettings.TimeOfDay.NIGHT if time_of_day_switch.button_pressed else MatchSettings.TimeOfDay.DAY
	s.allow_pause = true
	s.deploy_on_join = true
	return s


## Starts the match from the Play panel's options.
func start_match() -> Error:
	var game := GameFlow.get_instance()
	var err := game.start_match(get_match_settings()) if game else ERR_UNCONFIGURED
	if err == OK:
		start_button.disabled = true  # the scene changes at the end of this frame
	else:
		set_status("Can't start the match (%s)" % error_string(err))
	return err


## Selects a map in the Play panel (the first map if `map_id` is unknown).
func select_map(map_id: String) -> void:
	var map_info := Maps.get_map(map_id)
	_selected_map_id = map_info["id"] as String
	for btn in map_buttons:
		btn.set_pressed_no_signal(btn.get_meta(&"map_id") == _selected_map_id)
	_map_description.text = map_info["description"] as String


func get_selected_map_id() -> String:
	return _selected_map_id


## The Play panel's status line (why a start failed); empty hides it.
func set_status(text: String) -> void:
	_status_label.text = text
	_status_label.visible = not text.is_empty()


func get_status() -> String:
	return _status_label.text


## The value shown next to a Play-panel option ("300", "10 s", "Off"); `control` is
## tickets_slider, respawn_slider, friendly_fire_check, bots_slider or time_of_day_switch.
func get_option_text(control: Control) -> String:
	var slot := control.get_parent() as HBoxContainer
	return SettingsMenu.value_label_of(slot).text if slot else ""


# --- Links ---

## Emits link_opened and opens `url` in the browser (not in headless runs). Only the links in
## CommunityLinks.ALL are opened; anything else is refused (false).
func open_link(url: String) -> bool:
	if not CommunityLinks.is_known(url):
		push_warning("MainMenu: refusing to open an unknown link: %s" % url)
		return false
	link_opened.emit(url)
	if DisplayServer.get_name() != "headless":
		shell_open_count += 1
		OS.shell_open(url)
	return true


# --- Input ---

func _unhandled_input(event: InputEvent) -> void:
	# The settings panel handles its own Back first (it is the last child)
	if _page != Page.MAIN and SettingsMenu.is_back_event(event):
		show_main()
		get_viewport().set_input_as_handled()


func _on_settings_closed() -> void:
	if _page == Page.SETTINGS:
		show_main()


func _quit() -> void:
	var game := GameFlow.get_instance()
	if game:
		game.quit_game()
	else:
		get_tree().quit()


func _update_hint() -> void:
	_hint_label.text = "Enter: Select" if _page == Page.MAIN else "Enter: Select      Esc: Back"


# --- Layout ---

func _build() -> void:
	var backdrop := Control.new()
	backdrop.name = "Backdrop"
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.draw.connect(_draw_backdrop.bind(backdrop))
	add_child(backdrop)
	move_child(backdrop, 0)

	add_child(_build_header())

	_main_page = _build_main_page()
	add_child(_main_page)

	var pages := CenterContainer.new()
	pages.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pages.offset_top = PAGES_TOP
	pages.offset_bottom = -FOOTER_HEIGHT
	pages.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(pages)
	_play_page = _build_play_page()
	pages.add_child(_play_page)

	add_child(_build_footer())

	# The settings panel shares the pages' area and draws above everything else
	settings_menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	settings_menu.offset_top = PAGES_TOP
	settings_menu.offset_bottom = -FOOTER_HEIGHT
	move_child(settings_menu, get_child_count() - 1)


func _build_header() -> Control:
	var header := VBoxContainer.new()
	header.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	header.offset_top = HEADER_TOP
	header.add_theme_constant_override("separation", 12)
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE

	title_label = UiStyle.make_label(TITLE, 96, UiStyle.ACCENT)
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var font := FontVariation.new()
	font.base_font = ThemeDB.fallback_font
	font.spacing_glyph = 8
	font.variation_embolden = 0.6
	title_label.add_theme_font_override("font", font)
	title_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	title_label.add_theme_constant_override("shadow_offset_x", 0)
	title_label.add_theme_constant_override("shadow_offset_y", 5)
	title_label.add_theme_constant_override("shadow_outline_size", 10)
	header.add_child(title_label)

	# Blue | accent | red: the two sides and the game between them
	var rule := HBoxContainer.new()
	rule.alignment = BoxContainer.ALIGNMENT_CENTER
	rule.add_theme_constant_override("separation", 0)
	for part: Array in [[Teams.ui_color_of(Teams.USMC), 160.0], [UiStyle.ACCENT, 96.0], [Teams.ui_color_of(Teams.OPFOR), 160.0]]:
		var bar := ColorRect.new()
		bar.color = part[0] as Color
		bar.custom_minimum_size = Vector2(part[1] as float, 4)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rule.add_child(bar)
	header.add_child(rule)

	var tagline := UiStyle.make_label(TAGLINE, 28, UiStyle.TEXT)
	tagline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tagline.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.5))
	tagline.add_theme_constant_override("shadow_offset_y", 2)
	header.add_child(tagline)
	return header


func _build_main_page() -> Control:
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	box.offset_top = MAIN_PAGE_TOP
	box.offset_left = -NAV_BUTTON_SIZE.x / 2.0
	box.offset_right = NAV_BUTTON_SIZE.x / 2.0
	box.add_theme_constant_override("separation", 16)
	play_button = _nav_button(box, "PLAY", show_play)
	play_button.theme_type_variation = SettingsMenu.PRIMARY_BUTTON
	settings_button = _nav_button(box, "SETTINGS", show_settings)
	quit_button = _nav_button(box, "QUIT", _quit)
	return box


func _nav_button(box: VBoxContainer, text: String, action: Callable) -> Button:
	var btn := UiStyle.make_button(text, NAV_BUTTON_SIZE)
	btn.add_theme_font_size_override("font_size", 28)
	btn.pressed.connect(action)
	box.add_child(btn)
	return btn


func _build_play_page() -> Control:
	var panel := PanelContainer.new()
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)
	box.add_child(UiStyle.make_label("NEW MATCH", UiStyle.FONT_TITLE, UiStyle.ACCENT))

	SettingsMenu.add_section(box, "MAP")
	var group := ButtonGroup.new()
	for m in Maps.ALL:
		var btn := UiStyle.make_button(m["name"] as String, Vector2(0, 52))
		btn.add_theme_font_size_override("font_size", UiStyle.FONT_SUBHEADING)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.toggle_mode = true
		btn.button_group = group
		btn.set_meta(&"map_id", m["id"])
		UiStyle.style_toggle(btn, UiStyle.ACCENT)
		btn.pressed.connect(select_map.bind(m["id"] as String))
		box.add_child(btn)
		map_buttons.append(btn)
	_map_description = UiStyle.make_label("", UiStyle.FONT_BODY, UiStyle.TEXT_DIM)
	_map_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_map_description.custom_minimum_size = Vector2(0, 28)
	box.add_child(_map_description)

	SettingsMenu.add_section(box, "MATCH OPTIONS")
	var defaults := MatchSettings.new()

	# Ranges only emit value_changed inside the tree, so each value is set before its label
	# is bound (the binding shows the current value at once)
	var slot := SettingsMenu.add_row(box, "Tickets per team")
	tickets_slider = SettingsMenu.make_slider(MatchSettings.TICKETS_MIN, MatchSettings.TICKETS_MAX, TICKETS_STEP)
	tickets_slider.exp_edit = true  # 10–100 gets as much room as 500–5000
	tickets_slider.value = defaults.tickets
	tickets_slider.gui_input.connect(_on_tickets_gui_input)
	tickets_slider.tooltip_text = "Each death and each flag the enemy holds costs tickets; at 0 the team loses"
	_bind_value(tickets_slider, SettingsMenu.value_label_of(slot), func(v: float) -> String: return "%d" % roundi(v))
	slot.add_child(tickets_slider)

	slot = SettingsMenu.add_row(box, "Respawn time")
	respawn_slider = SettingsMenu.make_slider(0.0, MatchSettings.RESPAWN_TIME_MAX, RESPAWN_TIME_STEP)
	respawn_slider.value = defaults.respawn_time
	respawn_slider.tooltip_text = "Seconds after a death before you can deploy again"
	_bind_value(respawn_slider, SettingsMenu.value_label_of(slot), func(v: float) -> String: return "%d s" % roundi(v))
	slot.add_child(respawn_slider)

	slot = SettingsMenu.add_row(box, "Friendly fire")
	friendly_fire_check = CheckButton.new()
	friendly_fire_check.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	friendly_fire_check.button_pressed = defaults.friendly_fire
	friendly_fire_check.tooltip_text = "Teammates can hurt each other"
	var ff_value := SettingsMenu.value_label_of(slot)
	ff_value.text = SettingsMenu.format_switch(defaults.friendly_fire)
	friendly_fire_check.toggled.connect(func(on: bool) -> void: ff_value.text = SettingsMenu.format_switch(on))
	friendly_fire_check.pressed.connect(func() -> void: Sfx.play_2d(friendly_fire_check, Sfx.UI_CLICK))
	slot.add_child(friendly_fire_check)

	slot = SettingsMenu.add_row(box, "Bots per team")
	bots_slider = SettingsMenu.make_slider(MatchSettings.BOTS_MIN, MatchSettings.BOTS_MAX, 1.0)
	bots_slider.value = defaults.bots_per_team
	bots_slider.tooltip_text = "AI soldiers on each team, on top of any human players. 0 for none"
	_bind_value(bots_slider, SettingsMenu.value_label_of(slot), func(v: float) -> String: return "%d" % roundi(v))
	slot.add_child(bots_slider)

	slot = SettingsMenu.add_row(box, "Time of day")
	time_of_day_switch = CheckButton.new()
	time_of_day_switch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	time_of_day_switch.button_pressed = defaults.time_of_day == MatchSettings.TimeOfDay.NIGHT
	time_of_day_switch.tooltip_text = "Night: dark sky and moonlight. Soldiers stay visible."
	var tod_value := SettingsMenu.value_label_of(slot)
	tod_value.text = format_time_of_day(time_of_day_switch.button_pressed)
	time_of_day_switch.toggled.connect(func(on: bool) -> void: tod_value.text = format_time_of_day(on))
	time_of_day_switch.pressed.connect(func() -> void: Sfx.play_2d(time_of_day_switch, Sfx.UI_CLICK))
	slot.add_child(time_of_day_switch)

	box.add_child(SettingsMenu.spacer(12))
	_status_label = UiStyle.make_label("", UiStyle.FONT_BODY, UiStyle.STATUS)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.visible = false
	box.add_child(_status_label)
	box.add_child(SettingsMenu.spacer(8))

	var buttons := HBoxContainer.new()
	box.add_child(buttons)
	back_button = UiStyle.make_button("Back", Vector2(200, 56))
	back_button.add_theme_font_size_override("font_size", UiStyle.FONT_SUBHEADING)
	back_button.pressed.connect(show_main)
	buttons.add_child(back_button)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(gap)
	start_button = UiStyle.make_button("START", Vector2(260, 56))
	start_button.add_theme_font_size_override("font_size", UiStyle.FONT_SUBHEADING)
	start_button.theme_type_variation = SettingsMenu.PRIMARY_BUTTON
	start_button.pressed.connect(func() -> void: start_match())
	buttons.add_child(start_button)
	return panel


static func format_time_of_day(night: bool) -> String:
	return "Night" if night else "Day"


## Left / right on the tickets slider: steps that grow with the value instead of a flat 10.
func _on_tickets_gui_input(event: InputEvent) -> void:
	var direction := 0
	if event.is_action_pressed(&"ui_right", true):
		direction = 1
	elif event.is_action_pressed(&"ui_left", true):
		direction = -1
	if direction != 0:
		tickets_slider.value = MainMenu.step_tickets(tickets_slider.value, direction)
		tickets_slider.accept_event()  # the slider's own 10-ticket step is skipped


## The next ticket count from `value` in `direction` (+1 / -1): steps of 10 up to 100, 50 up
## to 1000, then 250; always a multiple of the step, within the MatchSettings limits.
static func step_tickets(value: float, direction: int) -> float:
	var v := roundf(value)
	var step := 10.0
	if (direction > 0 and v >= 1000.0) or (direction < 0 and v > 1000.0):
		step = 250.0
	elif (direction > 0 and v >= 100.0) or (direction < 0 and v > 100.0):
		step = 50.0
	var next := (floorf(v / step) + 1.0) * step if direction > 0 else (ceilf(v / step) - 1.0) * step
	return clampf(next, MatchSettings.TICKETS_MIN, MatchSettings.TICKETS_MAX)


## Up / down through the Play panel in reading order: maps, tickets, respawn, friendly fire,
## bots per team, time of day, then START (Back is beside it). Geometry alone would skip the narrow switch.
func _wire_play_focus() -> void:
	var column: Array[Control] = []
	column.assign(map_buttons)
	column.append_array([tickets_slider, respawn_slider, friendly_fire_check, bots_slider, time_of_day_switch, start_button] as Array[Control])
	for i in range(column.size()):
		var c := column[i]
		if i > 0:
			c.focus_neighbor_top = c.get_path_to(column[i - 1])
		if i < column.size() - 1:
			c.focus_neighbor_bottom = c.get_path_to(column[i + 1])
	back_button.focus_neighbor_top = back_button.get_path_to(time_of_day_switch)
	back_button.focus_neighbor_right = back_button.get_path_to(start_button)
	start_button.focus_neighbor_left = start_button.get_path_to(back_button)


## Shows the slider's value in a row's value label now and whenever it changes.
static func _bind_value(slider: HSlider, label: Label, format: Callable) -> void:
	label.text = format.call(slider.value) as String
	slider.value_changed.connect(func(v: float) -> void: label.text = format.call(v) as String)


func _build_footer() -> Control:
	var strip := PanelContainer.new()
	strip.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	strip.offset_top = -FOOTER_HEIGHT
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.45)
	sb.border_color = Color(UiStyle.ACCENT, 0.25)
	sb.border_width_top = 1
	sb.content_margin_left = 40
	sb.content_margin_right = 40
	strip.add_theme_stylebox_override("panel", sb)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	strip.add_child(row)

	var version: String = ProjectSettings.get_setting("application/config/version", "")
	version_label = UiStyle.make_label("v%s" % version, UiStyle.FONT_BODY, UiStyle.TEXT_DIM)
	version_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	version_label.custom_minimum_size = Vector2(320, 0)
	row.add_child(version_label)

	_hint_label = UiStyle.make_label("", UiStyle.FONT_BODY, UiStyle.TEXT_DIM)
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_hint_label)

	var links := HBoxContainer.new()
	links.alignment = BoxContainer.ALIGNMENT_END
	links.custom_minimum_size = Vector2(320, 0)
	links.add_theme_constant_override("separation", 8)
	row.add_child(links)
	for link in CommunityLinks.ALL:
		var url := link["url"] as String
		var btn := UiStyle.make_button(link["name"] as String, Vector2.ZERO)
		btn.theme_type_variation = SettingsMenu.LINK_BUTTON
		btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		btn.tooltip_text = "%s\n%s" % [link["description"], url]
		btn.set_meta(&"url", url)
		btn.pressed.connect(func() -> void: open_link(url))
		links.add_child(btn)
		link_buttons.append(btn)
	return strip


# --- Backdrop: desert dusk, drawn once per resize ---

func _draw_backdrop(canvas: Control) -> void:
	var w := canvas.size.x
	var h := canvas.size.y
	var horizon := h * 0.68
	var sky_top := Color(0.07, 0.07, 0.09)
	var sky_mid := Color(0.21, 0.15, 0.12)
	var sky_low := Color(0.64, 0.4, 0.2)
	_gradient_band(canvas, 0.0, h * 0.42, sky_top, sky_mid)
	_gradient_band(canvas, h * 0.42, horizon, sky_mid, sky_low)
	_gradient_band(canvas, horizon, h, sky_low, UiStyle.MENU_BACKGROUND)

	# A low sun with a soft glow, off to the right of the menu column
	var sun := Vector2(w * 0.76, horizon - h * 0.07)
	for i in range(9, 0, -1):
		canvas.draw_circle(sun, 44.0 + i * 40.0, Color(1.0, 0.7, 0.36, 0.03))
	canvas.draw_circle(sun, 48.0, Color(1.0, 0.85, 0.6))

	# Dune ridges, far (lighter, flatter) to near (darker, taller)
	_dunes(canvas, horizon - h * 0.015, h * 0.03, 2.6, 0.4, Color(0.42, 0.27, 0.15))
	_dunes(canvas, horizon + h * 0.07, h * 0.045, 1.8, 1.9, Color(0.28, 0.19, 0.12))
	_dunes(canvas, horizon + h * 0.18, h * 0.06, 1.2, 3.3, Color(0.17, 0.13, 0.1))


static func _gradient_band(canvas: Control, top: float, bottom: float, top_color: Color, bottom_color: Color) -> void:
	var w := canvas.size.x
	canvas.draw_polygon(
		PackedVector2Array([Vector2(0, top), Vector2(w, top), Vector2(w, bottom), Vector2(0, bottom)]),
		PackedColorArray([top_color, top_color, bottom_color, bottom_color]))


## A ridge line of two overlaid sine waves at `base_y`, filled down to the bottom edge.
static func _dunes(canvas: Control, base_y: float, amplitude: float, waves: float, phase: float, color: Color) -> void:
	var w := canvas.size.x
	var h := canvas.size.y
	var points := PackedVector2Array()
	var steps := 64
	for i in range(steps + 1):
		var t := float(i) / steps
		var y := base_y - amplitude * (0.65 * sin(t * TAU * waves + phase) + 0.35 * sin(t * TAU * waves * 2.3 + phase * 1.7))
		points.append(Vector2(t * w, y))
	points.append(Vector2(w, h))
	points.append(Vector2(0, h))
	canvas.draw_colored_polygon(points, color)
