## Scoreboard — the hold-Tab overlay: both teams' tickets and every participant's score,
## kills and deaths. Read-only; it never takes input (mouse_filter IGNORE throughout).
## Sprint 4.3 foundation stub: one text column per team. Workstream C builds the real table.

extends Control
class_name Scoreboard

const REFRESH_INTERVAL: float = 0.25

var _match: MatchManager = null
var _participant: Participant = null
var _refresh_in: float = 0.0
var _team_labels: Dictionary = {}  # team id -> Label


func _ready() -> void:
	hide()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()


## Shows the board for `match_manager`, highlighting `local`.
func open(match_manager: MatchManager, local: Participant) -> void:
	_match = match_manager
	_participant = local
	show()
	refresh()


func close() -> void:
	hide()


func is_open() -> bool:
	return visible


## Rebuilds the table from the match (also done every REFRESH_INTERVAL while open).
func refresh() -> void:
	_refresh_in = REFRESH_INTERVAL
	for team: int in Teams.PLAYABLE:
		var label := _team_labels[team] as Label
		var lines := PackedStringArray()
		var tickets := _match.get_tickets(team) if _match else 0
		lines.append("%s — %d tickets" % [Teams.name_of(team), tickets])
		lines.append("%-18s %6s %6s %6s" % ["", "SCORE", "KILLS", "DEATHS"])
		if _match:
			var rows := _match.get_team_participants(team)
			rows.sort_custom(func(a: Participant, b: Participant) -> bool:
				if a.score != b.score:
					return a.score > b.score
				if a.kills != b.kills:
					return a.kills > b.kills
				return a.deaths < b.deaths)
			for p in rows:
				var marker := "» " if p == _participant else ""
				var dead := "" if p.alive else " (dead)"
				lines.append("%-18s %6d %6d %6d" % [marker + p.display_name + dead, p.score, p.kills, p.deaths])
		label.text = "\n".join(lines)


func _process(delta: float) -> void:
	if not visible:
		return
	_refresh_in -= delta
	if _refresh_in <= 0.0:
		refresh()


func _build() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = Color(0, 0, 0, 0.45)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 64)
	columns.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(columns)
	for team: int in Teams.PLAYABLE:
		var label := UiStyle.make_label("", UiStyle.FONT_BODY, Teams.ui_color_of(team))
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		columns.add_child(label)
		_team_labels[team] = label
