## Scoreboard — the hold-Tab overlay: a title line (mode, map, round time) over the
## two-team ScoreTable (tickets, every participant's score, kills and deaths). GameUI shows it
## while Tab is held, over gameplay or over the deploy screen (it sits on layer 20).
## Read-only and see-through: it never takes input (mouse_filter IGNORE, no focus anywhere),
## so the deploy screen underneath keeps working. While open it re-reads the match every
## REFRESH_INTERVAL seconds.

extends Control
class_name Scoreboard

const REFRESH_INTERVAL: float = 0.25
const BACKDROP := Color(0.0, 0.0, 0.0, 0.42)  ## Lighter than UiStyle.BACKDROP: the game stays visible
const TOP_MARGIN: int = 88  ## Clear of the HUD's ticket bar
const MAX_ROWS: int = 20  ## Per team; fits 1080 px of the 1920×1080 design size

## The table (public for tests and screenshots).
var table: ScoreTable

var _match: MatchManager = null
var _participant: Participant = null
var _refresh_in: float = 0.0
var _title_label: Label
var _time_label: Label


func _ready() -> void:
	hide()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	_build()


## Shows the board for `match_manager`, highlighting `local`.
func open(match_manager: MatchManager, local: Participant) -> void:
	_match = match_manager
	_participant = local
	table.setup(_match, _participant)
	show()
	refresh()


func close() -> void:
	hide()


func is_open() -> bool:
	return visible


## Re-reads the match (also done every REFRESH_INTERVAL while open).
func refresh() -> void:
	_refresh_in = REFRESH_INTERVAL
	if _match != null and not is_instance_valid(_match):
		_match = null
	_title_label.text = _title_text()
	_time_label.text = _time_text()
	table.refresh()


## "CONQUEST · <MAP NAME>", as shown.
func get_title_text() -> String:
	return _title_label.text


## "Round time m:ss", as shown.
func get_time_text() -> String:
	return _time_label.text


func _title_text() -> String:
	var map_name := ""
	if _match and _match.settings:
		map_name = str(Maps.find_by_scene(_match.settings.map_path).get("name", ""))
	return "CONQUEST  ·  %s" % map_name.to_upper() if not map_name.is_empty() else "CONQUEST"


## The match clock (it stops while paused and at round end).
func _time_text() -> String:
	if _match == null:
		return ""
	var t := _match.round_end_time if _match.round_over else _match.match_time
	return "Round time %s" % ScoreTable.format_time(t)


func _process(delta: float) -> void:
	if not visible:
		return
	_refresh_in -= delta
	if _refresh_in <= 0.0:
		refresh()


func _build() -> void:
	var backdrop := ColorRect.new()
	backdrop.name = "Backdrop"
	backdrop.color = BACKDROP
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_top", TOP_MARGIN)
	margin.add_theme_constant_override("margin_bottom", 24)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	_ignore_mouse(margin)
	add_child(margin)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_ignore_mouse(box)
	margin.add_child(box)

	_title_label = ScoreTable.make_outlined_label("", UiStyle.FONT_HEADING, UiStyle.ACCENT, 6)
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_title_label)
	_time_label = ScoreTable.make_outlined_label("", UiStyle.FONT_BODY, UiStyle.TEXT)
	_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_time_label)

	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 6)
	_ignore_mouse(gap)
	box.add_child(gap)

	table = ScoreTable.new()
	table.name = "ScoreTable"
	table.max_rows = MAX_ROWS
	table.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(table)


func _ignore_mouse(control: Control) -> void:
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	control.focus_mode = Control.FOCUS_NONE
