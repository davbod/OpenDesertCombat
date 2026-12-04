## SettingsMenu — the user-settings panel, used by the main menu and inside the pause menu.
## Edits a UserSettings (the `Settings` autoload by default) live; close() saves it.
## Sprint 4.3 foundation stub: one control per setting and Back. Workstream A designs the
## real panel.

extends Control
class_name SettingsMenu

signal closed

var _settings: UserSettings = null
var _syncing: bool = false

var _sensitivity: HSlider
var _invert_y: CheckBox
var _fov: HSlider
var _volume: HSlider
var _fullscreen: CheckBox
var _back_button: Button


func _ready() -> void:
	hide()
	_build()


## Shows the panel for `settings` (null means the `Settings` autoload).
func open(settings: UserSettings = null) -> void:
	_settings = settings if settings else UserSettings.get_instance()
	_sync_from_settings()
	show()
	_back_button.grab_focus.call_deferred()


## Hides the panel and saves the settings. Emits `closed`.
func close() -> void:
	if not visible:
		return
	hide()
	if _settings:
		var err := _settings.save_to_disk()
		if err != OK:
			push_warning("SettingsMenu: can't save settings (%s)" % error_string(err))
	closed.emit()


func is_open() -> bool:
	return visible


func _sync_from_settings() -> void:
	if not _settings:
		return
	_syncing = true
	_sensitivity.value = _settings.mouse_sensitivity
	_invert_y.button_pressed = _settings.invert_y
	_fov.value = _settings.fov
	_volume.value = _settings.master_volume
	_fullscreen.button_pressed = _settings.fullscreen
	_syncing = false


## A control moved: write that one setting (it clamps and emits `changed` itself).
func _set_field(property: StringName, value: Variant) -> void:
	if _syncing or not _settings:
		return
	_settings.set(property, value)


func _build() -> void:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiStyle.panel_style())
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	box.add_child(UiStyle.make_label("SETTINGS", UiStyle.FONT_HEADING, UiStyle.ACCENT))

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 10)
	box.add_child(grid)
	_sensitivity = _add_slider(grid, "Mouse sensitivity", &"mouse_sensitivity", UserSettings.SENSITIVITY_MIN, UserSettings.SENSITIVITY_MAX, 0.05)
	_invert_y = _add_check(grid, "Invert mouse Y", &"invert_y")
	_fov = _add_slider(grid, "Field of view (vertical)", &"fov", UserSettings.FOV_MIN, UserSettings.FOV_MAX, 1.0)
	_volume = _add_slider(grid, "Master volume", &"master_volume", 0.0, 1.0, 0.05)
	_fullscreen = _add_check(grid, "Fullscreen", &"fullscreen")

	_back_button = UiStyle.make_button("Back")
	_back_button.pressed.connect(close)
	box.add_child(_back_button)


func _add_slider(grid: GridContainer, text: String, property: StringName, min_value: float, max_value: float, step: float) -> HSlider:
	grid.add_child(UiStyle.make_label(text))
	var slider := HSlider.new()
	slider.min_value = min_value
	slider.max_value = max_value
	slider.step = step
	slider.custom_minimum_size = Vector2(280, 24)
	slider.value_changed.connect(func(v: float) -> void: _set_field(property, v))
	grid.add_child(slider)
	return slider


func _add_check(grid: GridContainer, text: String, property: StringName) -> CheckBox:
	grid.add_child(UiStyle.make_label(text))
	var check := CheckBox.new()
	check.toggled.connect(func(on: bool) -> void: _set_field(property, on))
	grid.add_child(check)
	return check
