## RoundEndScreen — shown when the round is over: VICTORY or DEFEAT from the local team's side
## (in that team's colour), "<WINNER> WINS" in the winner's colour, the round time, the final
## ScoreTable, and Restart / Back to menu. It only emits signals; GameUI turns them into
## requests (MatchManager.request_restart(), GameFlow.quit_to_menu()).
## Keyboard: Restart has focus on opening; disabling it moves the focus to Back to menu. The
## arrow keys move between the two and Enter/Space presses. Pressing Restart disables it (one
## restart at a time). A status line under the table explains a refused restart (set_status()).

extends Control
class_name RoundEndScreen

signal restart_pressed
signal menu_pressed

const VICTORY_TEXT := "VICTORY"
const DEFEAT_TEXT := "DEFEAT"
const ROUND_OVER_TEXT := "ROUND OVER"  ## No local team (or no winner)
const RESULT_FONT_SIZE: int = 64
const MAX_ROWS: int = 14  ## Per team; keeps the panel inside 1080 px

## The final table (public for tests and screenshots).
var table: ScoreTable
var restart_button: Button
var menu_button: Button

var _match: MatchManager = null
var _participant: Participant = null
var _winning_team: int = Teams.NONE

var _title_label: Label
var _winner_label: Label
var _duration_label: Label
var _status_label: Label


func _ready() -> void:
	hide()
	_build()


## Shows the result of the round `match_manager` just ended, from `local`'s side.
func open(match_manager: MatchManager, winning_team: int, local: Participant) -> void:
	_match = match_manager
	_winning_team = winning_team
	_participant = local
	var local_team := local.team if local else Teams.NONE

	_title_label.text = result_for(local_team, _winning_team)
	var title_color := Teams.ui_color_of(local_team) if local_team in Teams.PLAYABLE else UiStyle.ACCENT
	_title_label.add_theme_color_override("font_color", title_color)
	if _winning_team in Teams.PLAYABLE:
		_winner_label.text = "%s WINS" % Teams.name_of(_winning_team)
	else:
		_winner_label.text = "NO WINNER"
	_winner_label.add_theme_color_override("font_color", Teams.ui_color_of(_winning_team))
	_duration_label.text = "Round time %s" % ScoreTable.format_time(get_round_duration())
	table.setup(_match, _participant)

	set_status("")
	set_restart_enabled(true)
	show()
	restart_button.grab_focus.call_deferred()


func close() -> void:
	hide()


func is_open() -> bool:
	return visible


func set_restart_enabled(enabled: bool) -> void:
	restart_button.disabled = not enabled
	if not enabled and restart_button.has_focus():
		menu_button.grab_focus()


## A line under the table, e.g. why a restart was refused. Empty hides it.
func set_status(text: String) -> void:
	_status_label.text = text
	_status_label.visible = not text.is_empty()


func get_status_text() -> String:
	return _status_label.text


## "VICTORY", "DEFEAT" or "ROUND OVER", as shown.
func get_title_text() -> String:
	return _title_label.text


## The headline's colour: the local team's.
func get_title_color() -> Color:
	return _title_label.get_theme_color("font_color")


## "<TEAM> WINS", as shown.
func get_winner_text() -> String:
	return _winner_label.text


## The winner line's colour: the winning team's.
func get_winner_color() -> Color:
	return _winner_label.get_theme_color("font_color")


## "Round time m:ss", as shown.
func get_duration_text() -> String:
	return _duration_label.text


## How long the round lasted, in match seconds (match_time while it is still running).
func get_round_duration() -> float:
	if _match == null or not is_instance_valid(_match):
		return 0.0
	return _match.round_end_time if _match.round_over else _match.match_time


## The headline for a player on `local_team` when `winning_team` won.
static func result_for(local_team: int, winning_team: int) -> String:
	if not (local_team in Teams.PLAYABLE) or not (winning_team in Teams.PLAYABLE):
		return ROUND_OVER_TEXT
	return VICTORY_TEXT if local_team == winning_team else DEFEAT_TEXT


func _on_restart_button_pressed() -> void:
	# One restart at a time: a second press while the new match loads would be refused
	restart_button.disabled = true
	restart_pressed.emit()


func _build() -> void:
	var backdrop := ColorRect.new()
	backdrop.name = "Backdrop"
	backdrop.color = UiStyle.BACKDROP
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)  # stops clicks from reaching the game

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiStyle.panel_style())
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)

	_title_label = ScoreTable.make_outlined_label("", RESULT_FONT_SIZE, UiStyle.ACCENT, 10)
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_title_label)
	_winner_label = ScoreTable.make_outlined_label("", UiStyle.FONT_HEADING, UiStyle.TEXT, 6)
	_winner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_winner_label)
	_duration_label = ScoreTable.make_outlined_label("", UiStyle.FONT_BODY, UiStyle.TEXT_DIM)
	_duration_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_duration_label)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 8)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(gap)

	table = ScoreTable.new()
	table.name = "ScoreTable"
	table.max_rows = MAX_ROWS
	table.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(table)

	_status_label = UiStyle.make_label("", UiStyle.FONT_BODY, UiStyle.STATUS)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.visible = false
	box.add_child(_status_label)

	var buttons_gap := Control.new()  # air between the table and the buttons
	buttons_gap.custom_minimum_size = Vector2(0, 20)
	buttons_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(buttons_gap)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 24)
	box.add_child(buttons)
	restart_button = UiStyle.make_button("Restart")
	restart_button.name = "RestartButton"
	restart_button.pressed.connect(_on_restart_button_pressed)
	buttons.add_child(restart_button)
	menu_button = UiStyle.make_button("Back to menu")
	menu_button.name = "MenuButton"
	menu_button.pressed.connect(menu_pressed.emit)
	buttons.add_child(menu_button)

	# Left/Right (and Tab, where GameUI leaves it to the GUI) move between the two, wrapping
	var to_menu := restart_button.get_path_to(menu_button)
	var to_restart := menu_button.get_path_to(restart_button)
	restart_button.focus_neighbor_right = to_menu
	restart_button.focus_neighbor_left = to_menu
	restart_button.focus_next = to_menu
	restart_button.focus_previous = to_menu
	menu_button.focus_neighbor_left = to_restart
	menu_button.focus_neighbor_right = to_restart
	menu_button.focus_next = to_restart
	menu_button.focus_previous = to_restart
