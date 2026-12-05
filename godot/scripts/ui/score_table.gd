## ScoreTable — the two-team score table shared by the hold-Tab Scoreboard and the
## RoundEndScreen. One column per team (USMC left, OPFOR right): a header in the team colour
## with the team name and its tickets, then one row per participant with rank, name, kit,
## score, kills and deaths.
##
## - Order: score desc, then kills desc, then deaths asc (then join order, so it never jumps).
## - The local participant's row is highlighted; dead participants read "DEAD" in the kit
##   column and their row is dimmed.
## - Long names are cut with an ellipsis; every label has an outline so it reads over sand.
## - At most `max_rows` rows per team; the rest are summed up as "+N more" (the local
##   participant always keeps a row).
## - Read-only: it only reads MatchManager getters, and never takes mouse input or focus.
##
## Built in code, so `ScoreTable.new()` works anywhere. Call setup() once, then refresh()
## whenever the numbers should be re-read (the Scoreboard does it every 0.25 s while open).

class_name ScoreTable
extends HBoxContainer

## Cells of a row, left to right (indices into get_row_cells() / get_row_text()).
enum Cell { RANK, NAME, KIT, SCORE, KILLS, DEATHS }

const DEAD_TEXT := "DEAD"
const EMPTY_TEXT := "No players"
const COLUMN_WIDTH: float = 680.0  ## Width of one team's column (the cells need 656 px; the name gets the rest)
const COLUMN_GAP: int = 40
const RANK_WIDTH: float = 36.0
const NAME_WIDTH: float = 220.0  ## Minimum; the name takes whatever the column has left
const KIT_WIDTH: float = 104.0
const NUMBER_WIDTH: float = 76.0
const CELL_GAP: int = 10
const ROW_GAP: int = 2
const CAPTION_SIZE: int = 16  ## Column captions, "YOUR TEAM", "+N more"

const OUTLINE_COLOR := Color(0.0, 0.0, 0.0, 0.85)
const OUTLINE_SIZE: int = 4
const ROW_BG := Color(0.05, 0.05, 0.04, 0.72)
const ROW_BG_ALT := Color(0.05, 0.05, 0.04, 0.6)
const LOCAL_BG := Color(UiStyle.ACCENT.r, UiStyle.ACCENT.g, UiStyle.ACCENT.b, 0.32)
const DEAD_TEXT_COLOR := Color(1.0, 1.0, 1.0, 0.5)  ## A dead participant's name and numbers
const DEAD_MARK_COLOR := Color(1.0, 0.62, 0.5)  ## The "DEAD" marker

## Rows shown per team before the rest are summed up as "+N more".
@export var max_rows: int = 20

var _match: MatchManager = null
var _participant: Participant = null
var _columns: Dictionary = {}  # team id -> TeamColumn


## One participant's row: a panel with one label per Cell.
class Row extends RefCounted:
	var panel: PanelContainer
	var cells: Array[Label] = []
	var participant: Participant = null


## One team's column: header, column captions, rows, the empty line and "+N more".
class TeamColumn extends RefCounted:
	var team: int = Teams.NONE
	var root: VBoxContainer
	var name_label: Label
	var tag_label: Label
	var tickets_label: Label
	var tickets_caption: Label
	var rows_box: VBoxContainer
	var rows: Array = []  # of Row (pooled; the first `shown` are in use)
	var shown: int = 0
	var hidden_count: int = 0
	var empty_label: Label
	var more_label: Label
	var style_row: StyleBoxFlat
	var style_row_alt: StyleBoxFlat
	var style_local: StyleBoxFlat


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	alignment = BoxContainer.ALIGNMENT_CENTER
	add_theme_constant_override("separation", COLUMN_GAP)
	for team: int in Teams.PLAYABLE:
		var column := _build_column(team)
		_columns[team] = column
		add_child(column.root)
	refresh()


## Points the table at `match_manager` and highlights `local`, then fills it.
func setup(match_manager: MatchManager, local: Participant) -> void:
	_match = match_manager
	_participant = local
	refresh()


## Re-reads tickets and every participant from the match.
func refresh() -> void:
	if _match != null and not is_instance_valid(_match):
		_match = null
	for team: int in Teams.PLAYABLE:
		_refresh_column(_columns[team] as TeamColumn)


## --- Reading what is shown (tests, screenshots) ---

## The participants shown for `team`, top to bottom.
func get_rows(team: int) -> Array[Participant]:
	var result: Array[Participant] = []
	var column := _columns.get(team) as TeamColumn
	if column:
		for i in range(column.shown):
			result.append((column.rows[i] as Row).participant)
	return result


## The labels of row `index` of `team`, in Cell order (empty if there is no such row).
func get_row_cells(team: int, index: int) -> Array[Label]:
	var row := _row(team, index)
	var empty: Array[Label] = []
	return row.cells if row else empty


## The texts of row `index` of `team`, in Cell order.
func get_row_text(team: int, index: int) -> PackedStringArray:
	var texts := PackedStringArray()
	for label in get_row_cells(team, index):
		texts.append(label.text)
	return texts


## True when row `index` of `team` is drawn as the local participant's.
func is_row_highlighted(team: int, index: int) -> bool:
	var row := _row(team, index)
	var column := _columns.get(team) as TeamColumn
	return row != null and row.panel.get_theme_stylebox("panel") == column.style_local


## True when row `index` of `team` is marked dead.
func is_row_dead(team: int, index: int) -> bool:
	var row := _row(team, index)
	return row != null and row.cells[Cell.KIT].text == DEAD_TEXT


## The header of `team`'s column as one line, e.g. "USMC YOUR TEAM 245 TICKETS".
func get_header_text(team: int) -> String:
	var column := _columns.get(team) as TeamColumn
	if column == null:
		return ""
	var parts := PackedStringArray([column.name_label.text])
	if column.tag_label.visible:
		parts.append(column.tag_label.text)
	parts.append(column.tickets_label.text)
	parts.append(column.tickets_caption.text)
	return " ".join(parts)


## Participants of `team` left out because of max_rows (the "+N more" line).
func get_hidden_count(team: int) -> int:
	var column := _columns.get(team) as TeamColumn
	return column.hidden_count if column else 0


## `team`'s whole column (header and rows).
func get_column(team: int) -> Control:
	var column := _columns.get(team) as TeamColumn
	return column.root if column else null


## --- Shared helpers ---

## `list` in scoreboard order: score desc, kills desc, deaths asc, then id (join order).
static func sort_participants(list: Array[Participant]) -> Array[Participant]:
	var sorted: Array[Participant] = list.duplicate()
	sorted.sort_custom(comes_before)
	return sorted


## The scoreboard order as a sort_custom() predicate.
static func comes_before(a: Participant, b: Participant) -> bool:
	if a.score != b.score:
		return a.score > b.score
	if a.kills != b.kills:
		return a.kills > b.kills
	if a.deaths != b.deaths:
		return a.deaths < b.deaths
	return a.id < b.id


## Seconds as "m:ss", or "h:mm:ss" from an hour on.
static func format_time(seconds: float) -> String:
	var total := maxi(0, floori(seconds))
	var hours := floori(total / 3600.0)
	var minutes := floori((total % 3600) / 60.0)
	if hours > 0:
		return "%d:%02d:%02d" % [hours, minutes, total % 60]
	return "%d:%02d" % [minutes, total % 60]


## A label that ignores the mouse and has a dark outline, so it reads over bright sand.
static func make_outlined_label(text: String, font_size: int, color: Color, outline: int = OUTLINE_SIZE) -> Label:
	var label := UiStyle.make_label(text, font_size, color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_constant_override("outline_size", outline)
	label.add_theme_color_override("font_outline_color", OUTLINE_COLOR)
	return label


## --- Building ---

func _build_column(team: int) -> TeamColumn:
	var column := TeamColumn.new()
	column.team = team
	column.root = VBoxContainer.new()
	column.root.name = "%sColumn" % Teams.name_of(team)
	column.root.custom_minimum_size = Vector2(COLUMN_WIDTH, 0)
	column.root.add_theme_constant_override("separation", ROW_GAP)
	_ignore_mouse(column.root)

	# Header: team name (+ YOUR TEAM) on the left, tickets on the right, in the team colour
	var header := PanelContainer.new()
	header.name = "Header"
	header.add_theme_stylebox_override("panel", _header_style(team))
	_ignore_mouse(header)
	column.root.add_child(header)
	var header_box := HBoxContainer.new()
	header_box.add_theme_constant_override("separation", 12)
	_ignore_mouse(header_box)
	header.add_child(header_box)
	column.name_label = make_outlined_label(Teams.name_of(team), UiStyle.FONT_HEADING, Color.WHITE, 6)
	column.name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header_box.add_child(column.name_label)
	column.tag_label = make_outlined_label("YOUR TEAM", CAPTION_SIZE, Color(1, 1, 1, 0.9))
	column.tag_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	column.tag_label.visible = false
	header_box.add_child(column.tag_label)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ignore_mouse(spacer)
	header_box.add_child(spacer)
	column.tickets_label = make_outlined_label("0", UiStyle.FONT_HEADING, Color.WHITE, 6)
	column.tickets_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header_box.add_child(column.tickets_label)
	column.tickets_caption = make_outlined_label("TICKETS", CAPTION_SIZE, Color(1, 1, 1, 0.9))
	column.tickets_caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header_box.add_child(column.tickets_caption)

	# Column captions, aligned with the row cells (same margins as a row)
	var captions := PanelContainer.new()
	captions.name = "Captions"
	var caption_style := StyleBoxFlat.new()
	caption_style.bg_color = Color(0.0, 0.0, 0.0, 0.55)
	_set_row_margins(caption_style)
	captions.add_theme_stylebox_override("panel", caption_style)
	_ignore_mouse(captions)
	column.root.add_child(captions)
	var caption_cells := _make_cells(CAPTION_SIZE, UiStyle.TEXT_DIM)
	var caption_texts := PackedStringArray(["#", "NAME", "KIT", "SCORE", "KILLS", "DEATHS"])
	for i in range(caption_cells.size()):
		caption_cells[i].text = caption_texts[i]
	captions.add_child(caption_cells[0].get_parent())

	column.rows_box = VBoxContainer.new()
	column.rows_box.name = "Rows"
	column.rows_box.add_theme_constant_override("separation", ROW_GAP)
	_ignore_mouse(column.rows_box)
	column.root.add_child(column.rows_box)

	column.empty_label = make_outlined_label(EMPTY_TEXT, UiStyle.FONT_BODY, UiStyle.TEXT_DIM)
	column.empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.root.add_child(column.empty_label)
	column.more_label = make_outlined_label("", CAPTION_SIZE, UiStyle.TEXT_DIM)
	column.more_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.root.add_child(column.more_label)

	column.style_row = _row_style(ROW_BG, Teams.ui_color_of(team), 3)
	column.style_row_alt = _row_style(ROW_BG_ALT, Teams.ui_color_of(team), 3)
	column.style_local = _row_style(LOCAL_BG, UiStyle.ACCENT, 6)
	column.style_local.border_width_top = 1
	column.style_local.border_width_bottom = 1
	column.style_local.border_width_right = 1
	return column


func _make_row(column: TeamColumn) -> Row:
	var row := Row.new()
	row.panel = PanelContainer.new()
	_ignore_mouse(row.panel)
	row.cells = _make_cells(UiStyle.FONT_BODY, UiStyle.TEXT)
	row.panel.add_child(row.cells[0].get_parent())
	column.rows_box.add_child(row.panel)
	return row


## One label per Cell inside an HBoxContainer (the labels' parent), with the column widths.
func _make_cells(font_size: int, color: Color) -> Array[Label]:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", CELL_GAP)
	_ignore_mouse(box)
	var cells: Array[Label] = []
	for cell: int in [Cell.RANK, Cell.NAME, Cell.KIT, Cell.SCORE, Cell.KILLS, Cell.DEATHS]:
		var label := make_outlined_label("", font_size, color)
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		match cell:
			Cell.RANK:
				label.custom_minimum_size.x = RANK_WIDTH
				label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			Cell.NAME:
				label.custom_minimum_size.x = NAME_WIDTH
				label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
				label.clip_text = true
			Cell.KIT:
				label.custom_minimum_size.x = KIT_WIDTH
				label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
				label.clip_text = true
			_:
				label.custom_minimum_size.x = NUMBER_WIDTH
				label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		box.add_child(label)
		cells.append(label)
	return cells


func _header_style(team: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	var c := Teams.color_of(team)
	sb.bg_color = Color(c.r, c.g, c.b, 0.9)
	sb.border_color = Teams.ui_color_of(team)
	sb.border_width_bottom = 3
	sb.corner_radius_top_left = 6
	sb.corner_radius_top_right = 6
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


func _row_style(bg: Color, accent: Color, accent_width: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = accent
	sb.border_width_left = accent_width
	_set_row_margins(sb)
	return sb


func _set_row_margins(sb: StyleBoxFlat) -> void:
	sb.content_margin_left = 6
	sb.content_margin_right = 12
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3


func _ignore_mouse(control: Control) -> void:
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	control.focus_mode = Control.FOCUS_NONE


## --- Filling ---

func _refresh_column(column: TeamColumn) -> void:
	var team := column.team
	column.tickets_label.text = str(_match.get_tickets(team)) if _match else "0"
	column.tag_label.visible = _participant != null and _participant.team == team

	var everyone: Array[Participant] = []
	if _match:
		everyone = sort_participants(_match.get_team_participants(team))
	var shown := everyone.slice(0, maxi(1, max_rows))
	if _participant in everyone and not (_participant in shown):
		shown[shown.size() - 1] = _participant  # the local row always shows
	column.hidden_count = everyone.size() - shown.size()

	while column.rows.size() < shown.size():
		column.rows.append(_make_row(column))
	for i in range(column.rows.size()):
		var row := column.rows[i] as Row
		row.panel.visible = i < shown.size()
		if i < shown.size():
			_fill_row(column, row, shown[i] as Participant, everyone.find(shown[i]) + 1, i)
		else:
			row.participant = null
	column.shown = shown.size()

	column.empty_label.visible = everyone.is_empty()
	column.more_label.visible = column.hidden_count > 0
	column.more_label.text = "+%d more" % column.hidden_count


func _fill_row(column: TeamColumn, row: Row, p: Participant, rank: int, index: int) -> void:
	row.participant = p
	var is_local := p == _participant
	var dead := not p.alive
	var style := column.style_local if is_local else (column.style_row if index % 2 == 0 else column.style_row_alt)
	if row.panel.get_theme_stylebox("panel") != style:
		row.panel.add_theme_stylebox_override("panel", style)

	var cells := row.cells
	cells[Cell.RANK].text = str(rank)
	cells[Cell.NAME].text = p.display_name
	cells[Cell.KIT].text = DEAD_TEXT if dead else str(Kits.get_kit(p.kit_id)["name"])
	cells[Cell.SCORE].text = str(p.score)
	cells[Cell.KILLS].text = str(p.kills)
	cells[Cell.DEATHS].text = str(p.deaths)

	var text_color := DEAD_TEXT_COLOR if dead else (Color.WHITE if is_local else UiStyle.TEXT)
	for label in cells:
		label.add_theme_color_override("font_color", text_color)
	if p.is_bot and not dead:
		cells[Cell.NAME].add_theme_color_override("font_color", UiStyle.TEXT_DIM)  # bots read a shade quieter
	cells[Cell.RANK].add_theme_color_override("font_color", UiStyle.ACCENT if is_local else UiStyle.TEXT_DIM)
	cells[Cell.KIT].add_theme_color_override("font_color", DEAD_MARK_COLOR if dead else UiStyle.TEXT_DIM)


func _row(team: int, index: int) -> Row:
	var column := _columns.get(team) as TeamColumn
	if column == null or index < 0 or index >= column.shown:
		return null
	return column.rows[index] as Row
