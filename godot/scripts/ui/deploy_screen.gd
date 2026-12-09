## DeployScreen — full-screen deploy screen: team → kit → spawn point, picked on a map overview
## or from the spawn list (the keyboard path), then DEPLOY.
## It only *asks*: deploy_requested(team, kit_id, spawn_point) goes to GameUI, which forwards
## it to MatchManager and then calls close() on success or report_spawn_failed(reason).
## Pressing DEPLOY during the respawn timer queues the deploy for when the timer runs out.
##
## Two modes. DEPLOY: shown while dead or joining. CHANGE: opened from the pause menu while
## alive; its button stores the choices for the next deploy, closes the screen and emits
## `closed` (Suicide in the pause menu changes them at once). Choices are remembered between
## openings; reopening while open (dying in CHANGE mode) only switches the mode. A soldier
## joining the match starts on the team with fewer players.
##
## Layout (built in code): title and team buttons (with player counts) on top; kit cards on the
## left, the MapOverview in the middle, the spawn list on the right; status line and the DEPLOY
## button at the bottom. Spawn list and map stay in sync and refresh every 0.5 s while open
## (flags change hands while you wait); a lost spawn falls back to the main base with a message.

extends Control
class_name DeployScreen

signal deploy_requested(team: int, kit_id: int, spawn_point: SpawnPoint)
signal closed  ## Closed itself (CHANGE mode's button)

enum Mode { DEPLOY, CHANGE }

const SPAWN_REFRESH_INTERVAL: float = 0.5
const MESSAGE_TIME: float = 2.5
const DEPLOY_TEXT := "DEPLOY"
const APPLY_TEXT := "APPLY AT NEXT DEPLOY"
const CHANGE_HINT := "Applies at your next deploy. Suicide (pause menu) changes it now."
const MAP_HINT := "Click a flag on the map, or pick a spawn here."

const KIT_CARD_SIZE := Vector2(400, 100)
const TEAM_BUTTON_SIZE := Vector2(250, 54)
const SPAWN_BUTTON_SIZE := Vector2(360, 50)
const CONFIRM_SIZE := Vector2(360, 64)
const SIDE_GAP: int = 28

var mode: Mode = Mode.DEPLOY
var selected_team: int = Teams.USMC
var selected_kit: int = 0
var selected_spawn: SpawnPoint = null

## Built in _build()
var title_label: Label
var overview: MapOverview
var status_label: Label
var confirm_button: Button

var _match: MatchManager = null
var _participant: Participant = null
var _has_choices: bool = false  ## The team and kit have been picked once (remembered from then on)
var _deploy_queued: bool = false
var _refresh_in: float = 0.0
var _message: String = ""
var _message_left: float = 0.0
var _team_buttons: Dictionary = {}  # team id -> Button
var _kit_buttons: Array[Button] = []  # by kit id
var _kit_weapon_labels: Array[Label] = []  # by kit id; the weapon designations follow the team
var _spawn_buttons: Dictionary = {}  # SpawnPoint -> Button
var _spawn_list: VBoxContainer


func _ready() -> void:
	hide()
	_build()


## Shows the screen for `participant`. The first opening picks their team (the smaller team
## when joining) and kit; later openings keep the choices. Opening while already open only
## switches the mode.
func open(match_manager: MatchManager, participant: Participant, screen_mode: Mode = Mode.DEPLOY) -> void:
	var was_open := is_open()
	if participant != _participant:
		_has_choices = false
	_match = match_manager
	_participant = participant
	mode = screen_mode
	if not was_open:
		_deploy_queued = false
		_message = ""
		_message_left = 0.0
	overview.setup(match_manager)
	if not _has_choices:
		_has_choices = true
		select_team(_initial_team())
		select_kit(participant.kit_id if participant else 0)
	else:
		select_team(selected_team)
		select_kit(selected_kit)
	_refresh_team_buttons()
	_apply_mode()
	show()
	_refresh_in = 0.0
	_update_status()
	if not was_open:
		_focus_later(confirm_button)


func close() -> void:
	_deploy_queued = false
	if overview:
		overview.follow_target = null
	hide()


func is_open() -> bool:
	return visible


func report_spawn_failed(reason: String) -> void:
	_deploy_queued = false
	confirm_button.disabled = false
	_show_message(reason)
	_refresh_in = 0.0


## The status line: a message, the CHANGE-mode hint, the queued deploy or the countdown.
func get_status_text() -> String:
	return status_label.text


## --- Selection ---

func select_team(team: int) -> void:
	if not (team in Teams.PLAYABLE):
		return
	if team != selected_team:
		selected_spawn = null
	selected_team = team
	_show_pressed(_team_buttons.values(), _team_buttons.get(team))
	for i in range(_kit_weapon_labels.size()):
		_kit_weapon_labels[i].text = Kits.weapon_summary(i, team)
	_update_title()
	overview.set_team(team)
	_refresh_spawn_buttons()


func select_kit(kit_id: int) -> void:
	selected_kit = kit_id if Kits.is_valid(kit_id) else 0
	_show_pressed(_kit_buttons, get_kit_button(selected_kit))


func select_spawn(spawn: SpawnPoint) -> void:
	selected_spawn = spawn if is_instance_valid(spawn) else null
	_show_pressed(_spawn_buttons.values(), _spawn_buttons.get(selected_spawn))
	overview.select_spawn(selected_spawn)


func get_available_spawns() -> Array[SpawnPoint]:
	if _match and is_instance_valid(_match):
		return _match.get_spawn_points(selected_team)
	return []


## Players on `team` right now (what the team buttons show).
func get_team_count(team: int) -> int:
	return _match.get_team_participants(team).size() if _match and is_instance_valid(_match) else 0


func get_team_button(team: int) -> Button:
	return _team_buttons.get(team) as Button


func get_kit_button(kit_id: int) -> Button:
	return _kit_buttons[kit_id] if kit_id >= 0 and kit_id < _kit_buttons.size() else null


## The list button for `spawn`, or null if it isn't offered.
func get_spawn_button(spawn: SpawnPoint) -> Button:
	return _spawn_buttons.get(spawn) as Button


## The spawn list's buttons, in list order.
func get_spawn_buttons() -> Array[Button]:
	var result: Array[Button] = []
	for child in _spawn_list.get_children():
		var btn := child as Button
		if btn and not btn.is_queued_for_deletion():
			result.append(btn)
	return result


## --- Deploy ---

## The DEPLOY button. DEPLOY mode: deploys now, or queues it until the respawn timer runs
## out. CHANGE mode: keeps the choices for the next deploy, closes and emits `closed`.
func confirm() -> void:
	if mode == Mode.CHANGE:
		close()
		closed.emit()
		return
	if not selected_spawn:
		_show_message("Pick a spawn point")
		return
	_deploy_queued = true
	confirm_button.disabled = true
	_try_deploy()


func _try_deploy() -> void:
	if not selected_spawn:
		report_spawn_failed("Pick a spawn point")
		return
	if _match and _match.time_until_spawn(_participant) > 0.0:
		return  # still waiting; _process retries
	deploy_requested.emit(selected_team, selected_kit, selected_spawn)


func _process(delta: float) -> void:
	if not visible:
		return
	_refresh_in -= delta
	if _refresh_in <= 0.0:
		_refresh_in = SPAWN_REFRESH_INTERVAL
		_refresh_spawn_buttons()
		_refresh_team_buttons()
	if _message_left > 0.0:
		_message_left -= delta

	var wait := _match.time_until_spawn(_participant) if _match else 0.0
	if mode == Mode.DEPLOY and _deploy_queued and wait <= 0.0:
		_try_deploy()
		if not visible:
			return
	_update_status()


func _update_status() -> void:
	var wait := _match.time_until_spawn(_participant) if _match else 0.0
	if _message_left > 0.0:
		status_label.text = _message
	elif mode == Mode.CHANGE:
		status_label.text = CHANGE_HINT
	elif _deploy_queued:
		var where := selected_spawn.get_display_name() if selected_spawn else "?"
		status_label.text = "Deploying at %s in %d…" % [where, ceili(wait)]
	elif wait > 0.0:
		status_label.text = "Deploy available in %d s" % ceili(wait)
	else:
		status_label.text = "Ready to deploy"


func _show_message(text: String) -> void:
	_message = text
	_message_left = MESSAGE_TIME
	status_label.text = text


func _apply_mode() -> void:
	confirm_button.text = DEPLOY_TEXT if mode == Mode.DEPLOY else APPLY_TEXT
	confirm_button.disabled = mode == Mode.DEPLOY and _deploy_queued
	_update_title()
	_update_you_marker()


func _update_title() -> void:
	var prefix := "DEPLOY" if mode == Mode.DEPLOY else "CHANGE TEAM / KIT"
	title_label.text = "%s — %s" % [prefix, Teams.name_of(selected_team)]
	title_label.add_theme_color_override("font_color", Teams.ui_color_of(selected_team))


## The "you" arrow on the map while the soldier is alive (CHANGE mode).
func _update_you_marker() -> void:
	var body: Node3D = null
	if _participant and _participant.alive and is_instance_valid(_participant.actor):
		var actor := _participant.actor
		body = actor.call("get_presence_body") as Node3D if actor.has_method("get_presence_body") else actor
	overview.follow_target = body


## The team for a participant's first opening: their own, unless they are joining (never
## deployed): then the team with fewer players, not counting them (a tie keeps their own).
func _initial_team() -> int:
	var own := _participant.team if _participant and _participant.team in Teams.PLAYABLE else Teams.USMC
	if _participant == null or _match == null or _participant.alive or not is_inf(_participant.death_time):
		return own
	var best := own
	var best_count := _count_others(own)
	for team in Teams.PLAYABLE:
		var n := _count_others(team)
		if n < best_count:
			best = team
			best_count = n
	return best


func _count_others(team: int) -> int:
	var n := 0
	for p in _match.get_team_participants(team):
		if p != _participant:
			n += 1
	return n


## --- Refresh ---

func _refresh_team_buttons() -> void:
	for team: int in _team_buttons:
		var n := get_team_count(team)
		(_team_buttons[team] as Button).text = "%s  ·  %d %s" % [Teams.name_of(team), n, "player" if n == 1 else "players"]


## Rebuilds the spawn list when the set of held spawn points changes (flags flip while you
## wait), keeps the map in step, and falls back to the main base if the chosen spawn was lost.
func _refresh_spawn_buttons() -> void:
	var spawns := get_available_spawns()
	var unchanged := spawns.size() == _spawn_buttons.size()
	for spawn in spawns:
		if not _spawn_buttons.has(spawn):
			unchanged = false
	var refocus := false
	if not unchanged:
		var focused := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
		refocus = focused != null and _spawn_list.is_ancestor_of(focused)
		for child in _spawn_list.get_children():
			_spawn_list.remove_child(child)
			child.queue_free()
		_spawn_buttons.clear()
		var group := ButtonGroup.new()
		for spawn in spawns:
			var btn := _make_spawn_button(spawn, group)
			_spawn_list.add_child(btn)
			_spawn_buttons[spawn] = btn
	overview.refresh()

	if not is_instance_valid(selected_spawn):
		selected_spawn = null
	if selected_spawn and not spawns.has(selected_spawn):
		var lost := selected_spawn.get_display_name()
		selected_spawn = null
		if not spawns.is_empty():
			var fallback := _default_spawn(spawns)
			_show_message("%s was lost. %s selected." % [lost, fallback.get_display_name()])
		else:
			_show_message("%s was lost" % lost)
	if not selected_spawn and not spawns.is_empty():
		select_spawn(_default_spawn(spawns))
	else:
		select_spawn(selected_spawn)
	# A keyboard user whose focused spawn button was rebuilt keeps focus in the list
	var keep := get_spawn_button(selected_spawn)
	if refocus and keep:
		_focus_later(keep)


## Focus after this frame's changes, unless the screen closed (or left the tree) meanwhile.
func _focus_later(control: Control) -> void:
	(func() -> void:
		if is_instance_valid(control) and control.is_inside_tree() and control.is_visible_in_tree():
			control.grab_focus()
	).call_deferred()


## set_pressed_no_signal() bypasses the ButtonGroup, so release the others by hand.
func _show_pressed(buttons: Array, selected: Variant) -> void:
	for b: Button in buttons:
		b.set_pressed_no_signal(b == selected)


## Prefer the team's main base (an uncapturable flag), else the first spawn point.
func _default_spawn(spawns: Array[SpawnPoint]) -> SpawnPoint:
	for spawn in spawns:
		if spawn.capture_point and not spawn.capture_point.capturable:
			return spawn
	return spawns[0]


## --- Layout ---

func _build() -> void:
	var backdrop := ColorRect.new()
	backdrop.name = "Backdrop"
	backdrop.color = UiStyle.BACKDROP
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 40)
	for side: String in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 32)
	add_child(margin)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiStyle.panel_style())
	margin.add_child(panel)
	var main := VBoxContainer.new()
	main.add_theme_constant_override("separation", 18)
	panel.add_child(main)

	# Header: title, team buttons
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 16)
	main.add_child(header)
	title_label = UiStyle.make_label("DEPLOY", UiStyle.FONT_TITLE, UiStyle.TEXT)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(title_label)
	var team_group := ButtonGroup.new()
	for team in Teams.PLAYABLE:
		var btn := UiStyle.make_button(Teams.name_of(team), TEAM_BUTTON_SIZE)
		btn.toggle_mode = true
		btn.button_group = team_group
		btn.add_theme_font_size_override("font_size", UiStyle.FONT_SUBHEADING)
		btn.add_theme_color_override("font_color", Teams.ui_color_of(team))
		btn.add_theme_color_override("font_pressed_color", Color.WHITE)
		btn.add_theme_color_override("font_focus_color", Teams.ui_color_of(team))
		UiStyle.style_toggle(btn, Teams.ui_color_of(team))
		btn.pressed.connect(select_team.bind(team))
		header.add_child(btn)
		_team_buttons[team] = btn

	# Body: kits | map | spawns
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", SIDE_GAP)
	main.add_child(body)

	var kit_column := VBoxContainer.new()
	kit_column.add_theme_constant_override("separation", 10)
	body.add_child(kit_column)
	kit_column.add_child(UiStyle.make_label("KIT", UiStyle.FONT_BODY, UiStyle.TEXT_DIM))
	var kit_group := ButtonGroup.new()
	for kit in Kits.ALL:
		var card := _make_kit_card(kit, kit_group)
		kit_column.add_child(card)
		_kit_buttons.append(card)

	var map_frame := AspectRatioContainer.new()
	map_frame.name = "MapFrame"
	map_frame.ratio = 1.0
	map_frame.stretch_mode = AspectRatioContainer.STRETCH_FIT
	map_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	map_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(map_frame)
	overview = MapOverview.new()
	overview.name = "MapOverview"
	overview.spawn_clicked.connect(select_spawn)
	map_frame.add_child(overview)

	var spawn_column := VBoxContainer.new()
	spawn_column.custom_minimum_size = Vector2(SPAWN_BUTTON_SIZE.x, 0)
	spawn_column.add_theme_constant_override("separation", 10)
	body.add_child(spawn_column)
	spawn_column.add_child(UiStyle.make_label("SPAWN POINT", UiStyle.FONT_BODY, UiStyle.TEXT_DIM))
	_spawn_list = VBoxContainer.new()
	_spawn_list.add_theme_constant_override("separation", 8)
	spawn_column.add_child(_spawn_list)
	var map_hint := UiStyle.make_label(MAP_HINT, UiStyle.FONT_SMALL + 2, UiStyle.TEXT_DIM)
	map_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	map_hint.custom_minimum_size = Vector2(SPAWN_BUTTON_SIZE.x, 0)
	spawn_column.add_child(map_hint)

	# Footer: status line, DEPLOY
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 24)
	main.add_child(footer)
	status_label = UiStyle.make_label("", UiStyle.FONT_SUBHEADING, UiStyle.STATUS)
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	footer.add_child(status_label)
	confirm_button = UiStyle.make_button(DEPLOY_TEXT, CONFIRM_SIZE)
	_style_confirm(confirm_button)
	confirm_button.pressed.connect(confirm)
	footer.add_child(confirm_button)


## A kit card: a toggle button showing the kit's name, weapons with their fire modes, health and speed.
func _make_kit_card(kit: Dictionary, group: ButtonGroup) -> Button:
	var card := Button.new()
	card.name = "Kit%s" % (kit["name"] as String)
	card.toggle_mode = true
	card.button_group = group
	card.custom_minimum_size = KIT_CARD_SIZE
	UiStyle.style_toggle(card, UiStyle.ACCENT)
	card.pressed.connect(select_kit.bind(kit["id"] as int))
	card.pressed.connect(func() -> void: Sfx.play_2d(card, Sfx.UI_CLICK))

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	card.add_child(margin)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 14)
	margin.add_child(row)
	var swatch := ColorRect.new()
	swatch.color = kit["color"] as Color
	swatch.custom_minimum_size = Vector2(6, 0)
	swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(swatch)
	var lines := VBoxContainer.new()
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lines.alignment = BoxContainer.ALIGNMENT_CENTER
	lines.add_theme_constant_override("separation", 0)
	lines.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lines)
	lines.add_child(UiStyle.make_label(kit["name"] as String, UiStyle.FONT_SUBHEADING, UiStyle.TEXT))
	var weapon_label := UiStyle.make_label(Kits.weapon_summary(kit["id"] as int, selected_team), UiStyle.FONT_BODY, UiStyle.TEXT_DIM)
	_kit_weapon_labels.append(weapon_label)
	lines.add_child(weapon_label)
	var stats := "Health %d   Speed %d%%" % [roundi(kit["health"] as float), roundi((kit["speed"] as float) * 100.0)]
	lines.add_child(UiStyle.make_label(stats, UiStyle.FONT_SMALL + 2, UiStyle.TEXT_DIM))
	return card


func _make_spawn_button(spawn: SpawnPoint, group: ButtonGroup) -> Button:
	var btn := UiStyle.make_button(spawn.get_display_name(), SPAWN_BUTTON_SIZE)
	btn.toggle_mode = true
	btn.button_group = group
	UiStyle.style_toggle(btn, UiStyle.ACCENT)
	btn.pressed.connect(select_spawn.bind(spawn))
	return btn


## The DEPLOY button stands out: filled with the accent colour, dark text.
func _style_confirm(btn: Button) -> void:
	btn.add_theme_font_size_override("font_size", UiStyle.FONT_SUBHEADING + 2)
	var states := {
		"normal": Color(UiStyle.ACCENT, 0.9),
		"hover": UiStyle.ACCENT.lightened(0.2),
		"pressed": UiStyle.ACCENT.darkened(0.2),
		"disabled": Color(0.35, 0.33, 0.3, 0.9),
	}
	for state: String in states:
		var sb := StyleBoxFlat.new()
		sb.bg_color = states[state] as Color
		sb.set_corner_radius_all(4)
		sb.set_content_margin_all(10)
		btn.add_theme_stylebox_override(state, sb)
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.border_color = Color.WHITE
	focus.set_border_width_all(3)
	focus.set_corner_radius_all(4)
	btn.add_theme_stylebox_override("focus", focus)
	var dark := Color(0.1, 0.08, 0.05)
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		btn.add_theme_color_override(state, dark)
	btn.add_theme_color_override("font_disabled_color", UiStyle.TEXT_DIM)
