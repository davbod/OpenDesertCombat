## SettingsMenu — the user-settings panel, used by the main menu and inside the pause menu.
## Edits a UserSettings (the `Settings` autoload by default) live: every control writes its
## field at once, and the field's setter clamps it and applies it (the player camera follows
## `changed`). close() saves to the settings' `path` and emits `closed`.
##
## Layout: one centred panel. Title, then three sections (CONTROLS, VIDEO, AUDIO) of rows
## "label | control | value", a hint line, then "Reset to defaults" and "Back". Up/down moves
## between rows, left/right moves a focused slider, Enter / Space toggles a switch, Esc (or
## any `ui_cancel`) goes back.
##
## menu_theme() is the look of the shell menus (main menu, pause menu, this panel): buttons,
## switches, sliders and panels in UiStyle's colours.

extends Control
class_name SettingsMenu

signal closed

const PRIMARY_BUTTON: StringName = &"PrimaryButton"  ## Theme variation: the main action of a screen
const LINK_BUTTON: StringName = &"LinkButtonFlat"  ## Theme variation: a flat text link

const LABEL_WIDTH: float = 330.0
const CONTROL_WIDTH: float = 340.0
const VALUE_WIDTH: float = 100.0
const ROW_HEIGHT: float = 42.0
const VOLUME_STEP: float = 5.0  ## Percent per slider step
const FIXED_HEIGHT: float = 260.0  ## Title, hint, buttons, panel padding and a margin
const MIN_SCROLL_HEIGHT: float = 140.0
const SWITCH_SIZE := Vector2i(52, 28)  ## The pill drawn for a switch, in canvas units

## The controls (tests and the screenshot script reach them here)
var sensitivity_slider: HSlider
var invert_y_check: CheckButton
var fov_slider: HSlider
var fullscreen_check: CheckButton
var volume_slider: HSlider  ## 0–100 (percent); the setting is linear 0–1
var sfx_slider: HSlider  ## Same scale: weapons, explosions, vehicles, impacts, footsteps
var ui_slider: HSlider  ## Same scale: menu clicks and the flag / resupply cues
var ambience_slider: HSlider  ## Same scale: the desert wind
var music_slider: HSlider  ## Same scale (no music ships yet; the bus and the setting exist)
var reset_button: Button
var back_button: Button
var scroll: ScrollContainer  ## The rows: scrolls when the window is short

var _settings: UserSettings = null
var _syncing: bool = false
var _value_labels: Dictionary = {}  # field name (StringName) -> Label


func _ready() -> void:
	hide()
	theme = menu_theme()
	_build()


## Shows the panel for `settings` (null means the `Settings` autoload).
func open(settings: UserSettings = null) -> void:
	_settings = settings if settings else UserSettings.get_instance()
	_sync_from_settings()
	show()
	sensitivity_slider.grab_focus.call_deferred()


## Hides the panel and saves the settings to their `path`. Emits `closed`.
func close() -> void:
	if not visible:
		return
	hide()
	if _settings:
		var err := _settings.save_to_disk()
		if err != OK:
			push_warning("SettingsMenu: can't save settings to %s (%s)" % [_settings.path, error_string(err)])
	closed.emit()


func is_open() -> bool:
	return visible


## The settings this panel edits (null until the first open()).
func get_settings() -> UserSettings:
	return _settings


## Puts every setting back to its default (applied at once, saved on close).
func reset_to_defaults() -> void:
	if not _settings:
		return
	_settings.reset_to_defaults()
	_sync_from_settings()


## The text shown next to a control, e.g. "1.00×" for &"mouse_sensitivity".
func get_value_text(field: StringName) -> String:
	var label := _value_labels.get(field) as Label
	return label.text if label else ""


static func format_sensitivity(value: float) -> String:
	return "%.2f×" % value


static func format_fov(value: float) -> String:
	return "%d°" % roundi(value)


## `value` is linear 0–1.
static func format_volume(value: float) -> String:
	return "%d %%" % roundi(value * 100.0)


static func format_switch(on: bool) -> String:
	return "On" if on else "Off"


# --- Input ---

func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and SettingsMenu.is_back_event(event):
		close()
		get_viewport().set_input_as_handled()


## Esc or a controller's Back (`ui_cancel`), or the in-match `menu` action, pressed.
static func is_back_event(event: InputEvent) -> bool:
	return event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"menu")


# --- Settings <-> controls ---

func _sync_from_settings() -> void:
	if not _settings:
		return
	_syncing = true
	sensitivity_slider.value = _settings.mouse_sensitivity
	invert_y_check.button_pressed = _settings.invert_y
	fov_slider.value = _settings.fov
	fullscreen_check.button_pressed = _settings.fullscreen
	volume_slider.value = _settings.master_volume * 100.0
	sfx_slider.value = _settings.sfx_volume * 100.0
	ui_slider.value = _settings.ui_volume * 100.0
	ambience_slider.value = _settings.ambience_volume * 100.0
	music_slider.value = _settings.music_volume * 100.0
	_syncing = false
	_update_value_labels()


## A control moved: write that one setting (it clamps, applies and emits `changed` itself).
func _set_field(field: StringName, value: Variant) -> void:
	if _syncing or not _settings:
		return
	_settings.set(field, value)
	_update_value_labels()


func _update_value_labels() -> void:
	if not _settings:
		return
	(_value_labels[&"mouse_sensitivity"] as Label).text = format_sensitivity(_settings.mouse_sensitivity)
	(_value_labels[&"invert_y"] as Label).text = format_switch(_settings.invert_y)
	(_value_labels[&"fov"] as Label).text = format_fov(_settings.fov)
	(_value_labels[&"fullscreen"] as Label).text = format_switch(_settings.fullscreen)
	(_value_labels[&"master_volume"] as Label).text = format_volume(_settings.master_volume)
	(_value_labels[&"sfx_volume"] as Label).text = format_volume(_settings.sfx_volume)
	(_value_labels[&"ui_volume"] as Label).text = format_volume(_settings.ui_volume)
	(_value_labels[&"ambience_volume"] as Label).text = format_volume(_settings.ambience_volume)
	(_value_labels[&"music_volume"] as Label).text = format_volume(_settings.music_volume)


# --- Layout ---

func _build() -> void:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)

	var title := UiStyle.make_label("SETTINGS", UiStyle.FONT_TITLE, UiStyle.ACCENT)
	box.add_child(title)

	# The rows scroll when the window is short; the title, the hint and the buttons stay in view
	scroll = ScrollContainer.new()
	scroll.name = "SettingsScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	box.add_child(scroll)
	var content := VBoxContainer.new()
	content.name = "SettingsRows"
	content.add_theme_constant_override("separation", 6)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)

	add_section(content, "CONTROLS")
	sensitivity_slider = _add_slider(content, "Mouse sensitivity", &"mouse_sensitivity",
			UserSettings.SENSITIVITY_MIN, UserSettings.SENSITIVITY_MAX, 0.05)
	sensitivity_slider.tooltip_text = "Multiplies the look speed of the soldier and every vehicle (1.00× = as tuned)"
	invert_y_check = _add_switch(content, "Invert mouse Y", &"invert_y")
	invert_y_check.tooltip_text = "Flips vertical look; for aircraft it flips the pitch stick"

	add_section(content, "VIDEO")
	fov_slider = _add_slider(content, "Field of view (vertical)", &"fov", UserSettings.FOV_MIN, UserSettings.FOV_MAX, 1.0)
	fov_slider.tooltip_text = "Vertical field of view in degrees, on foot and in vehicles"
	fullscreen_check = _add_switch(content, "Fullscreen", &"fullscreen")

	add_section(content, "AUDIO")
	# The slider shows percent; the setting is linear 0–1
	volume_slider = _add_slider(content, "Master volume", &"master_volume", 0.0, 100.0, VOLUME_STEP, 0.01)
	sfx_slider = _add_slider(content, "Effects", &"sfx_volume", 0.0, 100.0, VOLUME_STEP, 0.01)
	ui_slider = _add_slider(content, "Interface", &"ui_volume", 0.0, 100.0, VOLUME_STEP, 0.01)
	ambience_slider = _add_slider(content, "Ambience", &"ambience_volume", 0.0, 100.0, VOLUME_STEP, 0.01)
	music_slider = _add_slider(content, "Music", &"music_volume", 0.0, 100.0, VOLUME_STEP, 0.01)

	var hint := UiStyle.make_label("Changes apply at once and are saved when you leave this panel.", UiStyle.FONT_BODY, UiStyle.TEXT_DIM)
	box.add_child(spacer(8))
	box.add_child(hint)
	box.add_child(spacer(10))

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 16)
	box.add_child(buttons)
	reset_button = UiStyle.make_button("Reset to defaults", Vector2(260, 52))
	reset_button.add_theme_font_size_override("font_size", UiStyle.FONT_SUBHEADING)
	reset_button.pressed.connect(reset_to_defaults)
	buttons.add_child(reset_button)
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(gap)
	back_button = UiStyle.make_button("Back", Vector2(200, 52))
	back_button.add_theme_font_size_override("font_size", UiStyle.FONT_SUBHEADING)
	back_button.theme_type_variation = PRIMARY_BUTTON
	back_button.pressed.connect(close)
	buttons.add_child(back_button)
	_wire_focus()
	resized.connect(_fit_scroll)
	_fit_scroll.call_deferred()


## Sizes the scrolling rows to what fits: their full height on a tall window, otherwise whatever
## is left once the title, hint and buttons (and some margin) are taken off the window height.
func _fit_scroll() -> void:
	if scroll == null or not is_inside_tree():
		return
	var content := scroll.get_child(0) as Control
	var wanted := content.get_combined_minimum_size().y
	var available := size.y - FIXED_HEIGHT
	scroll.custom_minimum_size.y = clampf(minf(wanted, available), MIN_SCROLL_HEIGHT, wanted)


## Up / down through the rows, then the two buttons; the panel's edges stop focus, so it
## never wanders to controls behind the panel (the main menu's footer links).
func _wire_focus() -> void:
	var column: Array[Control] = [sensitivity_slider, invert_y_check, fov_slider, fullscreen_check, volume_slider,
			sfx_slider, ui_slider, ambience_slider, music_slider, back_button]
	for i in range(column.size()):
		var c := column[i]
		c.focus_neighbor_top = c.get_path_to(column[maxi(i - 1, 0)])
		c.focus_neighbor_bottom = c.get_path_to(column[mini(i + 1, column.size() - 1)])
	reset_button.focus_neighbor_top = reset_button.get_path_to(music_slider)
	reset_button.focus_neighbor_bottom = NodePath(".")
	reset_button.focus_neighbor_left = NodePath(".")
	reset_button.focus_neighbor_right = reset_button.get_path_to(back_button)
	back_button.focus_neighbor_left = back_button.get_path_to(reset_button)
	back_button.focus_neighbor_right = NodePath(".")


## Adds a section header (accent caps and a thin rule) to `box`. Shared with the Play panel.
static func add_section(box: VBoxContainer, text: String) -> void:
	box.add_child(spacer(10))
	box.add_child(UiStyle.make_label(text, UiStyle.FONT_BODY, UiStyle.ACCENT))
	var rule := ColorRect.new()
	rule.color = Color(UiStyle.ACCENT, 0.35)
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(rule)


## Adds a "label | control | value" row to `box` and returns its control slot (an HBox) for
## the caller to fill. value_label_of(slot) is the value text on the right. Shared with the
## Play panel, so both line up the same way.
static func add_row(box: VBoxContainer, text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.custom_minimum_size = Vector2(0, ROW_HEIGHT)
	row.add_theme_constant_override("separation", 16)
	box.add_child(row)
	var label := UiStyle.make_label(text, UiStyle.FONT_SUBHEADING)
	label.custom_minimum_size = Vector2(LABEL_WIDTH, 0)
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(label)
	var slot := HBoxContainer.new()
	slot.custom_minimum_size = Vector2(CONTROL_WIDTH, 0)
	row.add_child(slot)
	var value := UiStyle.make_label("", UiStyle.FONT_SUBHEADING, UiStyle.TEXT)
	value.custom_minimum_size = Vector2(VALUE_WIDTH, 0)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(value)
	return slot


## The value label of a row made by add_row().
static func value_label_of(slot: HBoxContainer) -> Label:
	return slot.get_parent().get_child(slot.get_index() + 1) as Label


## A slider filling a row's control slot.
static func make_slider(min_value: float, max_value: float, step: float) -> HSlider:
	var slider := HSlider.new()
	slider.min_value = min_value
	slider.max_value = max_value
	slider.step = step
	slider.custom_minimum_size = Vector2(CONTROL_WIDTH, 32)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return slider


## `to_setting` scales the slider value into the setting (0.01 for percent → 0–1).
func _add_slider(box: VBoxContainer, text: String, field: StringName, min_value: float, max_value: float, step: float, to_setting: float = 1.0) -> HSlider:
	var slot := add_row(box, text)
	_value_labels[field] = value_label_of(slot)
	var slider := make_slider(min_value, max_value, step)
	slider.value_changed.connect(func(v: float) -> void: _set_field(field, v * to_setting))
	slot.add_child(slider)
	return slider


func _add_switch(box: VBoxContainer, text: String, field: StringName) -> CheckButton:
	var slot := add_row(box, text)
	_value_labels[field] = value_label_of(slot)
	var check := CheckButton.new()
	check.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	check.toggled.connect(func(on: bool) -> void: _set_field(field, on))
	check.pressed.connect(func() -> void: Sfx.play_2d(check, Sfx.UI_CLICK))
	slot.add_child(check)
	return check


## An empty gap `height` px tall.
static func spacer(height: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, height)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


# --- Shared look of the shell menus ---

## The theme of the main menu, the pause menu and this panel, built from UiStyle's colours.
## Variations: PRIMARY_BUTTON (the screen's main action) and LINK_BUTTON (flat text link).
static func menu_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = UiStyle.FONT_BODY

	# Buttons: a quiet fill, accent tint on hover, accent outline on keyboard/controller focus
	var dim_text := Color(UiStyle.TEXT, 0.3)
	t.set_stylebox(&"normal", &"Button", _box(Color(1, 1, 1, 0.06), Color(1, 1, 1, 0.16)))
	t.set_stylebox(&"hover", &"Button", _box(Color(UiStyle.ACCENT, 0.16), Color(UiStyle.ACCENT, 0.6)))
	t.set_stylebox(&"pressed", &"Button", _box(Color(UiStyle.ACCENT, 0.3), UiStyle.ACCENT))
	t.set_stylebox(&"hover_pressed", &"Button", _box(Color(UiStyle.ACCENT, 0.36), UiStyle.ACCENT))
	t.set_stylebox(&"disabled", &"Button", _box(Color(1, 1, 1, 0.02), Color(1, 1, 1, 0.06)))
	t.set_stylebox(&"focus", &"Button", _focus_box())
	t.set_color(&"font_color", &"Button", UiStyle.TEXT)
	t.set_color(&"font_hover_color", &"Button", Color.WHITE)
	t.set_color(&"font_focus_color", &"Button", Color.WHITE)
	t.set_color(&"font_pressed_color", &"Button", UiStyle.ACCENT)
	t.set_color(&"font_hover_pressed_color", &"Button", Color.WHITE)
	t.set_color(&"font_disabled_color", &"Button", dim_text)

	# Primary: solid accent with dark text
	var ink := Color(0.1, 0.08, 0.05)
	t.set_type_variation(PRIMARY_BUTTON, &"Button")
	t.set_stylebox(&"normal", PRIMARY_BUTTON, _box(Color(UiStyle.ACCENT, 0.88), UiStyle.ACCENT))
	t.set_stylebox(&"hover", PRIMARY_BUTTON, _box(UiStyle.ACCENT.lightened(0.15), UiStyle.ACCENT.lightened(0.3)))
	t.set_stylebox(&"pressed", PRIMARY_BUTTON, _box(UiStyle.ACCENT.darkened(0.15), UiStyle.ACCENT))
	t.set_stylebox(&"hover_pressed", PRIMARY_BUTTON, _box(UiStyle.ACCENT.darkened(0.1), UiStyle.ACCENT))
	t.set_stylebox(&"disabled", PRIMARY_BUTTON, _box(Color(UiStyle.ACCENT, 0.25), Color(UiStyle.ACCENT, 0.3)))
	for state: StringName in [&"font_color", &"font_hover_color", &"font_focus_color", &"font_pressed_color", &"font_hover_pressed_color"]:
		t.set_color(state, PRIMARY_BUTTON, ink)
	t.set_color(&"font_disabled_color", PRIMARY_BUTTON, Color(ink, 0.5))

	# Flat text link
	var empty := StyleBoxEmpty.new()
	empty.set_content_margin_all(6)
	t.set_type_variation(LINK_BUTTON, &"Button")
	for state: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled"]:
		t.set_stylebox(state, LINK_BUTTON, empty)
	t.set_color(&"font_color", LINK_BUTTON, UiStyle.ACCENT)
	t.set_color(&"font_hover_color", LINK_BUTTON, Color.WHITE)
	t.set_color(&"font_focus_color", LINK_BUTTON, Color.WHITE)
	t.set_color(&"font_pressed_color", LINK_BUTTON, UiStyle.ACCENT.darkened(0.2))
	t.set_color(&"font_hover_pressed_color", LINK_BUTTON, Color.WHITE)

	# Switches: no button frame, only the switch and a focus outline
	for state: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled"]:
		t.set_stylebox(state, &"CheckButton", empty)
	t.set_stylebox(&"focus", &"CheckButton", _focus_box())
	t.set_color(&"font_color", &"CheckButton", UiStyle.TEXT)
	t.set_color(&"font_pressed_color", &"CheckButton", UiStyle.TEXT)
	t.set_color(&"font_hover_color", &"CheckButton", Color.WHITE)
	t.set_color(&"font_hover_pressed_color", &"CheckButton", Color.WHITE)
	t.set_color(&"font_focus_color", &"CheckButton", Color.WHITE)
	var switch_on := _switch_icon(true)
	var switch_off := _switch_icon(false)
	t.set_icon(&"checked", &"CheckButton", switch_on)
	t.set_icon(&"checked_mirrored", &"CheckButton", switch_on)
	t.set_icon(&"checked_disabled", &"CheckButton", switch_on)
	t.set_icon(&"checked_disabled_mirrored", &"CheckButton", switch_on)
	t.set_icon(&"unchecked", &"CheckButton", switch_off)
	t.set_icon(&"unchecked_mirrored", &"CheckButton", switch_off)
	t.set_icon(&"unchecked_disabled", &"CheckButton", switch_off)
	t.set_icon(&"unchecked_disabled_mirrored", &"CheckButton", switch_off)

	# Sliders: a thin track, the filled part in the accent colour
	var track := _track(Color(1, 1, 1, 0.16))
	var fill := _track(Color(UiStyle.ACCENT, 0.85))
	var fill_hot := _track(UiStyle.ACCENT)
	t.set_stylebox(&"slider", &"HSlider", track)
	t.set_stylebox(&"grabber_area", &"HSlider", fill)
	t.set_stylebox(&"grabber_area_highlight", &"HSlider", fill_hot)
	t.set_stylebox(&"focus", &"HSlider", _focus_box())

	t.set_color(&"font_color", &"Label", UiStyle.TEXT)
	var panel := UiStyle.panel_style()
	panel.set_content_margin_all(32)
	t.set_stylebox(&"panel", &"PanelContainer", panel)
	var tip := _box(UiStyle.PANEL_BG, Color(UiStyle.ACCENT, 0.5))
	t.set_stylebox(&"panel", &"TooltipPanel", tip)
	t.set_color(&"font_color", &"TooltipLabel", UiStyle.TEXT)
	t.set_font_size(&"font_size", &"TooltipLabel", UiStyle.FONT_BODY)
	return t


## A pill-shaped switch drawn in code: the accent colour with the knob on the right when on, a
## grey pill with the knob on the left when off. Edges are anti-aliased from a distance field.
static func _switch_icon(on: bool) -> ImageTexture:
	var w := SWITCH_SIZE.x
	var h := SWITCH_SIZE.y
	var image := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var radius := h * 0.5
	var knob_r := radius - 4.0
	var knob_x := w - radius if on else radius
	var fill := UiStyle.ACCENT if on else Color(0.42, 0.42, 0.40)
	for y in h:
		for x in w:
			var p := Vector2(x + 0.5, y + 0.5)
			# Distance to the pill: a segment between its two end centres, thickened by the radius
			var nearest := Vector2(clampf(p.x, radius, w - radius), radius)
			var pill := p.distance_to(nearest) - radius
			var knob := p.distance_to(Vector2(knob_x, radius)) - knob_r
			var color := fill
			color.a = clampf(0.5 - pill, 0.0, 1.0)
			var knob_alpha := clampf(0.5 - knob, 0.0, 1.0)
			var knob_color := Color(0.1, 0.08, 0.05) if on else Color(0.92, 0.92, 0.9)
			color = color.lerp(knob_color, knob_alpha)
			image.set_pixel(x, y, color)
	return ImageTexture.create_from_image(image)


static func _box(fill: Color, border: Color, radius: int = 4) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb


## A slider track 6 px high.
static func _track(fill: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.set_corner_radius_all(3)
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	return sb


## Drawn over a control that has keyboard / controller focus.
static func _focus_box() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.draw_center = false
	sb.border_color = UiStyle.ACCENT
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(5)
	sb.set_expand_margin_all(3)
	return sb
