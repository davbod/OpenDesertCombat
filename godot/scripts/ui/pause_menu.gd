## PauseMenu — the in-match menu behind Esc: Resume, Change team / kit, Suicide, Settings,
## Quit to menu. It only emits signals; GameUI turns them into match requests.
## Contains a SettingsMenu sub-panel; back() closes it (Esc goes back before it closes the menu).
## Sprint 4.3 foundation stub. Workstream A designs the real menu.

extends Control
class_name PauseMenu

signal resume_pressed
signal change_team_kit_pressed
signal suicide_pressed
signal quit_to_menu_pressed

var _buttons_panel: PanelContainer
var _resume_button: Button
var _change_button: Button
var _suicide_button: Button
var _settings_button: Button
var _quit_button: Button
var _status_label: Label

@onready var settings_menu: SettingsMenu = %SettingsMenu


func _ready() -> void:
	hide()
	_build()
	settings_menu.closed.connect(_on_settings_closed)


## Shows the menu. `can_suicide`: the soldier is deployed and the round is running.
func open(can_suicide: bool) -> void:
	_suicide_button.disabled = not can_suicide
	set_status("")
	if settings_menu.is_open():
		settings_menu.close()
	_buttons_panel.show()
	show()
	_resume_button.grab_focus.call_deferred()


func close() -> void:
	if settings_menu.is_open():
		settings_menu.close()
	hide()


func is_open() -> bool:
	return visible


## Closes the Settings sub-panel if it is open. Returns true if it did (Esc went "back").
func back() -> bool:
	if settings_menu.is_open():
		settings_menu.close()
		return true
	return false


## A line under the buttons, e.g. why pausing or suicide was refused. Empty hides it.
func set_status(text: String) -> void:
	_status_label.text = text
	_status_label.visible = not text.is_empty()


func _on_settings_pressed() -> void:
	_buttons_panel.hide()
	settings_menu.open()


func _on_settings_closed() -> void:
	if visible:
		_buttons_panel.show()
		_settings_button.grab_focus.call_deferred()


func _build() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = UiStyle.BACKDROP
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)
	move_child(backdrop, 0)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	_buttons_panel = PanelContainer.new()
	_buttons_panel.add_theme_stylebox_override("panel", UiStyle.panel_style())
	center.add_child(_buttons_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_buttons_panel.add_child(box)
	var title := UiStyle.make_label("PAUSED", UiStyle.FONT_HEADING, UiStyle.ACCENT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	_resume_button = _add_button(box, "Resume", resume_pressed.emit)
	_change_button = _add_button(box, "Change team / kit", change_team_kit_pressed.emit)
	_suicide_button = _add_button(box, "Suicide", suicide_pressed.emit)
	_settings_button = _add_button(box, "Settings", _on_settings_pressed)
	_quit_button = _add_button(box, "Quit to menu", quit_to_menu_pressed.emit)

	_status_label = UiStyle.make_label("", UiStyle.FONT_SMALL, UiStyle.STATUS)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.custom_minimum_size = Vector2(UiStyle.BUTTON_SIZE.x, 0)
	_status_label.visible = false
	box.add_child(_status_label)
	# The settings panel draws above the buttons
	move_child(settings_menu, get_child_count() - 1)


func _add_button(box: VBoxContainer, text: String, action: Callable) -> Button:
	var btn := UiStyle.make_button(text)
	btn.pressed.connect(action)
	box.add_child(btn)
	return btn
