## RoundEndScreen — shown when the round is over: victory or defeat for the local team, the
## winner, and Restart / Back to menu. It only emits signals; GameUI turns them into requests.
## Sprint 4.3 foundation stub. Workstream C adds the final score table and the round summary.

extends Control
class_name RoundEndScreen

signal restart_pressed
signal menu_pressed

var _match: MatchManager = null
var _participant: Participant = null
var _winning_team: int = Teams.NONE

var _title_label: Label
var _winner_label: Label
var _restart_button: Button
var _menu_button: Button


func _ready() -> void:
	hide()
	_build()


## Shows the result of the round `match_manager` just ended, from `local`'s side.
func open(match_manager: MatchManager, winning_team: int, local: Participant) -> void:
	_match = match_manager
	_winning_team = winning_team
	_participant = local
	var local_team := local.team if local else Teams.NONE
	if local_team in Teams.PLAYABLE:
		_title_label.text = "VICTORY" if local_team == _winning_team else "DEFEAT"
	else:
		_title_label.text = "ROUND OVER"
	_winner_label.text = "%s WINS" % Teams.name_of(_winning_team)
	_winner_label.add_theme_color_override("font_color", Teams.ui_color_of(_winning_team))
	set_restart_enabled(true)
	show()
	_restart_button.grab_focus.call_deferred()


func close() -> void:
	hide()


func is_open() -> bool:
	return visible


func set_restart_enabled(enabled: bool) -> void:
	_restart_button.disabled = not enabled


func _build() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = UiStyle.BACKDROP
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiStyle.panel_style())
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	_title_label = UiStyle.make_label("", UiStyle.FONT_TITLE, UiStyle.ACCENT)
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_title_label)
	_winner_label = UiStyle.make_label("", UiStyle.FONT_SUBHEADING)
	_winner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_winner_label)
	_restart_button = UiStyle.make_button("Restart")
	_restart_button.pressed.connect(restart_pressed.emit)
	box.add_child(_restart_button)
	_menu_button = UiStyle.make_button("Back to menu")
	_menu_button.pressed.connect(menu_pressed.emit)
	box.add_child(_menu_button)
