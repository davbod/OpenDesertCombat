## PauseMenu — the in-match menu behind Esc: Resume, Change team / kit, Suicide, Settings,
## Quit to menu. It only emits signals; GameUI turns them into match requests.
## Contains a SettingsMenu sub-panel; back() closes it (Esc goes back before it closes the menu).
##
## Layout: the game dimmed behind a centred panel. A title ("PAUSED", or "MATCH MENU" while
## the world keeps running, e.g. when pausing is off), the map name, the five buttons (Quit
## set apart at the bottom) and a status line for refusals ("Pausing is off in this match",
## "Not deployed"). Settings replaces the panel with the settings panel.
##
## Keys: GameUI reads Esc (`menu`) and calls back() / closes the menu. A controller's Back
## (`ui_cancel`) is handled here: it closes the settings panel, else it means Resume.

extends Control
class_name PauseMenu

signal resume_pressed
signal change_team_kit_pressed
signal suicide_pressed
signal quit_to_menu_pressed

const PANEL_WIDTH: float = 460.0

## The buttons (tests and the screenshot script reach them here)
var resume_button: Button
var change_button: Button
var suicide_button: Button
var settings_button: Button
var quit_button: Button

var _buttons_panel: PanelContainer
var _title_label: Label
var _map_label: Label
var _status_label: Label

@onready var settings_menu: SettingsMenu = %SettingsMenu


func _ready() -> void:
	hide()
	theme = SettingsMenu.menu_theme()
	_build()
	settings_menu.closed.connect(_on_settings_closed)


## Shows the menu. `can_suicide`: the soldier is deployed and the round is running.
func open(can_suicide: bool) -> void:
	suicide_button.disabled = not can_suicide
	# A disabled button would still take focus; skip it while navigating
	suicide_button.focus_mode = Control.FOCUS_ALL if can_suicide else Control.FOCUS_NONE
	suicide_button.tooltip_text = "" if can_suicide else "Only while deployed"
	set_status("")
	if settings_menu.is_open():
		settings_menu.close()
	_map_label.text = _current_map_name()
	_map_label.visible = not _map_label.text.is_empty()
	_update_title()
	_buttons_panel.show()
	show()
	resume_button.grab_focus.call_deferred()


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


## The status line's text ("" when hidden).
func get_status() -> String:
	return _status_label.text


## The title: "PAUSED" while the tree is paused, else "MATCH MENU".
func get_title() -> String:
	return _title_label.text


## Opens the Settings sub-panel (what the Settings button does).
func open_settings() -> void:
	_buttons_panel.hide()
	settings_menu.open()


func _process(_delta: float) -> void:
	# GameUI asks the match to pause after opening the menu, and the answer may be no
	if visible:
		_update_title()


func _unhandled_input(event: InputEvent) -> void:
	# Esc arrives through GameUI (`menu`, read in _input); this catches the rest of
	# `ui_cancel` (a controller's Back) and a menu used on its own.
	if not is_visible_in_tree() or not SettingsMenu.is_back_event(event):
		return
	get_viewport().set_input_as_handled()
	if not back():
		resume_pressed.emit()


func _update_title() -> void:
	var text := "PAUSED" if is_inside_tree() and get_tree().paused else "MATCH MENU"
	if _title_label.text != text:
		_title_label.text = text


func _current_map_name() -> String:
	var scene := get_tree().current_scene if is_inside_tree() else null
	if scene == null:
		return ""
	var map_info := Maps.find_by_scene(scene.scene_file_path)
	return map_info.get("name", "") as String


func _on_settings_closed() -> void:
	if visible:
		_buttons_panel.show()
		settings_button.grab_focus.call_deferred()


# --- Layout ---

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
	_buttons_panel.custom_minimum_size = Vector2(PANEL_WIDTH, 0)
	center.add_child(_buttons_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	_buttons_panel.add_child(box)

	_title_label = UiStyle.make_label("PAUSED", UiStyle.FONT_TITLE, UiStyle.ACCENT)
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_title_label)
	_map_label = UiStyle.make_label("", UiStyle.FONT_BODY, UiStyle.TEXT_DIM)
	_map_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_map_label)
	box.add_child(_rule())

	resume_button = _add_button(box, "Resume", resume_pressed.emit)
	resume_button.theme_type_variation = SettingsMenu.PRIMARY_BUTTON
	change_button = _add_button(box, "Change team / kit", change_team_kit_pressed.emit)
	change_button.tooltip_text = "Applies at your next deploy"
	suicide_button = _add_button(box, "Suicide", suicide_pressed.emit)
	settings_button = _add_button(box, "Settings", open_settings)
	box.add_child(_rule())
	quit_button = _add_button(box, "Quit to menu", quit_to_menu_pressed.emit)

	_status_label = UiStyle.make_label("", UiStyle.FONT_BODY, UiStyle.STATUS)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.custom_minimum_size = Vector2(PANEL_WIDTH - 64.0, 0)
	_status_label.visible = false
	box.add_child(_status_label)

	var hint := UiStyle.make_label("Esc: Resume", UiStyle.FONT_SMALL, UiStyle.TEXT_DIM)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(hint)
	# The settings panel draws above the buttons
	move_child(settings_menu, get_child_count() - 1)


func _add_button(box: VBoxContainer, text: String, action: Callable) -> Button:
	var btn := UiStyle.make_button(text, Vector2(0, 56))
	btn.add_theme_font_size_override("font_size", UiStyle.FONT_SUBHEADING)
	btn.pressed.connect(action)
	box.add_child(btn)
	return btn


static func _rule() -> ColorRect:
	var rule := ColorRect.new()
	rule.color = Color(UiStyle.ACCENT, 0.3)
	rule.custom_minimum_size = Vector2(0, 1)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rule
