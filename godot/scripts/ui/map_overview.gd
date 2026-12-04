## MapOverview — a top-down map of the match, north (−Z) up: the play area with a 100 m grid,
## the runway, helipads and buildings, flags in team colours with their capture progress, main bases as
## "HQ" squares, and the spawn points `team` may pick (click one to choose it). The deploy
## screen shows it; with follow_radius > 0 it is the Sprint 4.4 minimap centred on follow_target.
##
## - Bounds: the first MapArea of the match's map; without one, a box around every flag, spawn
##   point and vehicle spawn, padded 20 % on each side and at least 200 m. The view is then
##   padded to the control's aspect ratio, so the map is never stretched.
## - Spawns: the match's own answer for `team` (MatchManager.get_spawn_points()). A spawn owned
##   by a flag is drawn and picked at the flag, the way you click a flag to deploy there;
##   several spawns on one flag are fanned out around it.
## - It only reads the match. A click selects a spawn and emits spawn_clicked; the screen that
##   holds it decides what that means.
## - All the maths is in pure methods (get_view_rect, world_to_overview, get_marker_position,
##   spawn_at_position, ...), so tests use it without drawing. Redraws every 0.25 s while visible.
## Script-only: MapOverview.new() and a Control node with this script both work.

extends Control
class_name MapOverview

signal spawn_clicked(spawn: SpawnPoint)

const REFRESH_INTERVAL: float = 0.25
const GRID_STEP: float = 100.0  ## Metres between grid lines
const FALLBACK_PADDING: float = 0.2  ## Added on each side of the fallback box, as a fraction of its size
const FALLBACK_MIN_SIZE: float = 200.0  ## Metres; the fallback box is never smaller
const FLAG_RADIUS_PX: float = 12.0
const BASE_HALF_PX: float = 15.0  ## Half the side of a main base's "HQ" square
const ARC_WIDTH_PX: float = 4.0
const SPAWN_RING_PX: float = 25.0  ## Ring around a flag you can deploy at
const FAN_RADIUS_PX: float = 30.0  ## Several spawns on one flag sit on a circle this far out
const FAN_DOT_PX: float = 9.0
const LABEL_SIZE: int = 15
const YOU_RING_PX: float = 17.0  ## Ring around the "you" arrow
const LABEL_NUDGE_TRIES: int = 6  ## How often a label slides down to clear another
const LINE_WIDTH: float = 2.0  ## Thinner lines lose their antialiasing in 4.7

const SAND := Color(0.80, 0.71, 0.52)
const SAND_OUTSIDE := Color(0.47, 0.41, 0.31)  ## Beyond the play area
const GRID_COLOR := Color(0.30, 0.24, 0.15, 0.22)
const BORDER_COLOR := Color(0.18, 0.14, 0.09, 0.85)
const OUTLINE_COLOR := Color(0.08, 0.07, 0.05, 0.9)
const NEUTRAL_FILL := Color(0.86, 0.86, 0.84)
## Map nodes drawn as footprints, by node-name pattern (from their meshes)
const FEATURES: Dictionary = {
	"Runway*": Color(0.27, 0.26, 0.25),
	"Helipad*": Color(0.56, 0.54, 0.49),
	"Bunker*": Color(0.42, 0.40, 0.36),
	"Building*": Color(0.48, 0.44, 0.38),  ## GrayboxBuildings nodes ("BuildingsTown", ...): every mesh inside
}

@export var interactive: bool = true:  ## Hover and click to pick a spawn; false lets the mouse through
	set(value):
		interactive = value
		mouse_filter = Control.MOUSE_FILTER_STOP if value else Control.MOUSE_FILTER_IGNORE
		if not value:
			_set_hovered(null)
@export var show_spawns: bool = true
@export var show_labels: bool = true
@export var pick_radius_px: float = 24.0
@export var follow_radius: float = 0.0  ## 0 = the whole area; > 0 = a window of ±radius m around follow_target (minimap)

var follow_target: Node3D = null  ## Drawn as the "you" arrow; the centre of the view in follow mode
var team: int = Teams.NONE  ## Whose spawns are shown and can be picked
var selected_spawn: SpawnPoint = null

var _match: MatchManager = null
var _area: MapArea = null
var _hovered: SpawnPoint = null
var _features: Array[Dictionary] = []  # {points: PackedVector2Array (world XZ), color: Color}
var _refresh_in: float = 0.0


func _init() -> void:
	clip_contents = true
	focus_mode = Control.FOCUS_NONE  # the deploy screen's spawn list is the keyboard path
	mouse_filter = Control.MOUSE_FILTER_STOP if interactive else Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(160, 160)


## Points the overview at a match (and its map's MapArea and features), then refreshes.
func setup(match_manager: MatchManager) -> void:
	_match = match_manager
	_resolve_area()
	_collect_features()
	refresh()


func set_team(t: int) -> void:
	team = t
	refresh()


func select_spawn(s: SpawnPoint) -> void:
	selected_spawn = s
	_redraw()


## Re-reads the map area and the spawns, and redraws. Runs every 0.25 s while visible.
func refresh() -> void:
	_refresh_in = REFRESH_INTERVAL
	_resolve_area()
	if _hovered != null and not (is_instance_valid(_hovered) and get_selectable_spawns().has(_hovered)):
		_hovered = null
		mouse_default_cursor_shape = Control.CURSOR_ARROW
	_redraw()


## The MapArea in use, or null (fallback bounds).
func get_map_area() -> MapArea:
	return _area if is_instance_valid(_area) else null


## The footprints drawn under the flags (runway, helipad, buildings): their world XZ bounding boxes.
func get_feature_rects() -> Array[Rect2]:
	var result: Array[Rect2] = []
	for feature in _features:
		var pts: PackedVector2Array = feature["points"]
		var box := Rect2(pts[0], Vector2.ZERO)
		for p in pts:
			box = box.expand(p)
		result.append(box)
	return result


## The spawns `team` can pick right now (the match's answer), in the match's order.
func get_selectable_spawns() -> Array[SpawnPoint]:
	if team == Teams.NONE or _match == null or not is_instance_valid(_match) or not _match.is_inside_tree():
		return []
	return _match.get_spawn_points(team)


## --- Geometry (pure) ---

## The whole map in world XZ (x = world x, y = world z): the MapArea, else the fallback box.
func get_bounds() -> Rect2:
	var area := get_map_area()
	if area:
		return area.get_rect()
	var points := PackedVector2Array()
	for group: StringName in [CapturePoint.GROUP, SpawnPoint.GROUP, VehicleSpawn.GROUP]:
		for node in _nodes_in_group(group):
			var n3 := node as Node3D
			if n3 and n3.is_inside_tree():
				points.append(Vector2(n3.global_position.x, n3.global_position.z))
	return fallback_rect(points)


## The box around `points` padded FALLBACK_PADDING on each side, grown to at least
## FALLBACK_MIN_SIZE per axis around its centre. No points: 200 m around the origin.
static func fallback_rect(points: PackedVector2Array) -> Rect2:
	if points.is_empty():
		return Rect2(-FALLBACK_MIN_SIZE * 0.5, -FALLBACK_MIN_SIZE * 0.5, FALLBACK_MIN_SIZE, FALLBACK_MIN_SIZE)
	var box := Rect2(points[0], Vector2.ZERO)
	for p in points:
		box = box.expand(p)
	var padded_size := box.size * (1.0 + 2.0 * FALLBACK_PADDING)
	padded_size = Vector2(maxf(padded_size.x, FALLBACK_MIN_SIZE), maxf(padded_size.y, FALLBACK_MIN_SIZE))
	return Rect2(box.get_center() - padded_size * 0.5, padded_size)


## The world XZ shown: the bounds (or, in follow mode, ±follow_radius around follow_target),
## padded to the control's aspect ratio and centred.
func get_view_rect() -> Rect2:
	var rect: Rect2
	if is_following():
		var c := follow_target.global_position
		rect = Rect2(c.x - follow_radius, c.z - follow_radius, follow_radius * 2.0, follow_radius * 2.0)
	else:
		rect = get_bounds()
	return _fit_aspect(rect)


## True in minimap mode: follow_radius > 0 and a follow_target in the tree.
func is_following() -> bool:
	return follow_radius > 0.0 and is_instance_valid(follow_target) and follow_target.is_inside_tree()


## A world position → a point in this control (pixels, top-left origin, north up).
func world_to_overview(p: Vector3) -> Vector2:
	return _to_px(Vector2(p.x, p.z), get_view_rect())


## A point in this control → the world position under it (y = 0).
func overview_to_world(p: Vector2) -> Vector3:
	var r := get_view_rect()
	if size.x <= 0.0 or size.y <= 0.0:
		return Vector3(r.get_center().x, 0.0, r.get_center().y)
	return Vector3(r.position.x + p.x / size.x * r.size.x, 0.0, r.position.y + p.y / size.y * r.size.y)


## Where `s` is drawn and picked: at its flag (fanned out if the flag has several spawns),
## else at the spawn itself.
func get_marker_position(s: SpawnPoint) -> Vector2:
	return _marker_px(s, get_view_rect())


## The selectable spawn whose marker is nearest `local`, within pick_radius_px; else null.
func spawn_at_position(local: Vector2) -> SpawnPoint:
	if not show_spawns:
		return null
	var r := get_view_rect()
	var best: SpawnPoint = null
	var best_dist := INF
	for s in get_selectable_spawns():
		var d := _marker_px(s, r).distance_to(local)
		if d <= pick_radius_px and d < best_dist:
			best = s
			best_dist = d
	return best


## The flag (or main base) drawn under `local`, else null.
func flag_at_position(local: Vector2) -> CapturePoint:
	var r := get_view_rect()
	var best: CapturePoint = null
	var best_dist := INF
	for flag in _flags():
		var d := _to_px(_xz(flag), r).distance_to(local)
		if d <= maxf(FLAG_RADIUS_PX, BASE_HALF_PX) + 4.0 and d < best_dist:
			best = flag
			best_dist = d
	return best


## --- Input ---

func _gui_input(event: InputEvent) -> void:
	if not interactive:
		return
	var motion := event as InputEventMouseMotion
	if motion:
		_set_hovered(spawn_at_position(motion.position))
		return
	var click := event as InputEventMouseButton
	if click and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		var s := spawn_at_position(click.position)
		if s:
			select_spawn(s)
			spawn_clicked.emit(s)
			if is_inside_tree():
				accept_event()


func _get_tooltip(at_position: Vector2) -> String:
	if not interactive:
		return ""
	var s := spawn_at_position(at_position)
	if s:
		return s.get_display_name()
	var flag := flag_at_position(at_position)
	if flag:
		return "%s (%s)" % [flag.point_name, Teams.name_of(flag.owning_team)]
	return ""


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		_set_hovered(null)
	elif what == NOTIFICATION_RESIZED:
		_redraw()


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_refresh_in -= delta
	if _refresh_in <= 0.0:
		refresh()
	elif is_instance_valid(follow_target):
		_redraw()  # the "you" arrow (and the minimap window) move every frame


func _set_hovered(s: SpawnPoint) -> void:
	if s == _hovered:
		return
	_hovered = s
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if s else Control.CURSOR_ARROW
	_redraw()


## --- Drawing ---

func _draw() -> void:
	var r := get_view_rect()
	if size.x <= 0.0 or size.y <= 0.0 or r.size.x <= 0.0 or r.size.y <= 0.0:
		return
	var font := get_theme_default_font()
	var bounds := get_bounds()
	var area_px := Rect2(_to_px(bounds.position, r), bounds.size / r.size * size)

	draw_rect(Rect2(Vector2.ZERO, size), SAND_OUTSIDE)
	var area := get_map_area()
	if area and area.overview_texture:
		draw_texture_rect(area.overview_texture, area_px, false)
	else:
		draw_rect(area_px, SAND)
		_draw_grid(bounds.intersection(r), r)
		for feature in _features:
			var pts := PackedVector2Array()
			for p: Vector2 in feature["points"]:
				pts.append(_to_px(p, r))
			draw_colored_polygon(pts, feature["color"] as Color)
	draw_rect(area_px, BORDER_COLOR, false, LINE_WIDTH)

	var flags := _flags()
	for flag in flags:
		_draw_flag(flag, _to_px(_xz(flag), r), font)
	if show_spawns:
		for s in get_selectable_spawns():
			_draw_spawn(s, r)
	if show_labels:
		_draw_flag_labels(flags, r, font)
	_draw_you(r)
	_draw_compass(font)
	draw_rect(Rect2(Vector2.ZERO, size), BORDER_COLOR, false, LINE_WIDTH)


func _draw_grid(grid_rect: Rect2, r: Rect2) -> void:
	if grid_rect.size.x <= 0.0 or grid_rect.size.y <= 0.0:
		return
	var top := _to_px(grid_rect.position, r).y
	var bottom := _to_px(grid_rect.end, r).y
	var left := _to_px(grid_rect.position, r).x
	var right := _to_px(grid_rect.end, r).x
	var x := ceilf(grid_rect.position.x / GRID_STEP) * GRID_STEP
	while x <= grid_rect.end.x:
		var px := _to_px(Vector2(x, 0.0), r).x
		draw_line(Vector2(px, top), Vector2(px, bottom), GRID_COLOR, LINE_WIDTH)
		x += GRID_STEP
	var z := ceilf(grid_rect.position.y / GRID_STEP) * GRID_STEP
	while z <= grid_rect.end.y:
		var py := _to_px(Vector2(0.0, z), r).y
		draw_line(Vector2(left, py), Vector2(right, py), GRID_COLOR, LINE_WIDTH)
		z += GRID_STEP


func _draw_flag(flag: CapturePoint, p: Vector2, font: Font) -> void:
	var owner_color := Teams.color_of(flag.owning_team) if flag.owning_team != Teams.NONE else NEUTRAL_FILL
	if not flag.capturable:
		var square := Rect2(p - Vector2(BASE_HALF_PX, BASE_HALF_PX), Vector2(BASE_HALF_PX, BASE_HALF_PX) * 2.0)
		draw_rect(square, owner_color)
		draw_rect(square, OUTLINE_COLOR, false, LINE_WIDTH)
		_draw_text(font, "HQ", p, 13, Color.WHITE)
	else:
		# Capture progress ring: the colour of the team raising the flag, full when owned
		var ring_r := FLAG_RADIUS_PX + ARC_WIDTH_PX * 0.5 + 1.0
		draw_arc(p, ring_r, 0.0, TAU, 40, Color(0, 0, 0, 0.35), ARC_WIDTH_PX, true)
		var progress := clampf(flag.capture_progress, -1.0, 1.0)
		if absf(progress) > 0.01:
			var raising := Teams.USMC if progress > 0.0 else Teams.OPFOR
			var sweep := TAU * absf(progress)
			draw_arc(p, ring_r, -PI * 0.5, -PI * 0.5 + sweep, maxi(8, int(40 * absf(progress))), Teams.color_of(raising), ARC_WIDTH_PX, true)
		draw_circle(p, FLAG_RADIUS_PX, owner_color, true, -1.0, true)
		draw_circle(p, FLAG_RADIUS_PX, OUTLINE_COLOR, false, LINE_WIDTH, true)
		var letter := flag.point_name.left(1).to_upper()
		var letter_color := Color.WHITE if flag.owning_team != Teams.NONE else OUTLINE_COLOR
		_draw_text(font, letter, p, 14, letter_color, flag.owning_team != Teams.NONE)


## Flag names, drawn after every marker so none is covered. Each sits below its spawn ring (the
## same place whether you can deploy there or not) and slides down past any label already placed,
## so flags that are close together stay readable.
func _draw_flag_labels(flags: Array[CapturePoint], r: Rect2, font: Font) -> void:
	var placed: Array[Rect2] = []
	for flag in flags:
		var p := _to_px(_xz(flag), r)
		var text_size := font.get_string_size(flag.point_name, HORIZONTAL_ALIGNMENT_LEFT, -1, LABEL_SIZE)
		var centre := p + Vector2(0.0, SPAWN_RING_PX + 6.0 + LABEL_SIZE * 0.5)
		for _attempt in LABEL_NUDGE_TRIES:
			var box := Rect2(centre - text_size * 0.5, text_size).grow(2.0)
			if not _overlaps_any(box, placed):
				break
			centre.y += text_size.y
		placed.append(Rect2(centre - text_size * 0.5, text_size).grow(2.0))
		_draw_text(font, flag.point_name, centre, LABEL_SIZE, Color.WHITE)


static func _overlaps_any(box: Rect2, others: Array[Rect2]) -> bool:
	for o in others:
		if box.intersects(o):
			return true
	return false


func _draw_spawn(s: SpawnPoint, r: Rect2) -> void:
	var m := _marker_px(s, r)
	var selected := s == selected_spawn
	var hovered := s == _hovered
	var on_flag := is_instance_valid(s.capture_point) and _fan_offset(s) == Vector2.ZERO
	if on_flag:
		# A ring around the flag: you can deploy here
		var ring_color := UiStyle.ACCENT if selected else (Color.WHITE if hovered else Color(1, 1, 1, 0.75))
		var width := 4.0 if selected or hovered else LINE_WIDTH
		draw_arc(m, SPAWN_RING_PX, 0.0, TAU, 48, OUTLINE_COLOR, width + 2.0, true)
		draw_arc(m, SPAWN_RING_PX, 0.0, TAU, 48, ring_color, width, true)
		if selected:
			draw_arc(m, SPAWN_RING_PX + 5.0, 0.0, TAU, 48, Color(UiStyle.ACCENT, 0.45), LINE_WIDTH, true)
	else:
		# A dot of its own (fanned out around its flag, or a spawn without a flag)
		var dot := FAN_DOT_PX + (2.0 if selected or hovered else 0.0)
		if is_instance_valid(s.capture_point):
			draw_line(_to_px(_xz(s.capture_point), r), m, Color(1, 1, 1, 0.6), LINE_WIDTH, true)
		draw_circle(m, dot, Teams.color_of(s.get_team()), true, -1.0, true)
		var ring_color := UiStyle.ACCENT if selected else (Color.WHITE if hovered else Color(1, 1, 1, 0.8))
		draw_circle(m, dot, ring_color, false, 3.0 if selected or hovered else LINE_WIDTH, true)


## The "you" arrow at follow_target, pointing where it faces.
func _draw_you(r: Rect2) -> void:
	if not is_instance_valid(follow_target) or not follow_target.is_visible_in_tree():
		return
	var p := _to_px(_xz(follow_target), r)
	var fwd := -follow_target.global_transform.basis.z
	var dir := Vector2(fwd.x, fwd.z)
	dir = dir.normalized() if dir.length() > 0.001 else Vector2.UP
	var tip := p + dir * 13.0
	var left := p + dir.rotated(2.4) * 9.0
	var right := p + dir.rotated(-2.4) * 9.0
	var back := p - dir * 4.0
	var arrow := PackedVector2Array([tip, left, back, right])
	# A ring round a white arrow: not mistaken for the mouse cursor
	draw_circle(p, YOU_RING_PX, Color(OUTLINE_COLOR, 0.55), true, -1.0, true)
	draw_arc(p, YOU_RING_PX, 0.0, TAU, 32, UiStyle.ACCENT, LINE_WIDTH + 1.0, true)
	draw_colored_polygon(arrow, Color.WHITE)
	arrow.append(tip)
	draw_polyline(arrow, OUTLINE_COLOR, LINE_WIDTH, true)


func _draw_compass(font: Font) -> void:
	var c := Vector2(size.x - 22.0, 26.0)
	var tri := PackedVector2Array([c + Vector2(0, -14), c + Vector2(7, 2), c + Vector2(-7, 2)])
	draw_colored_polygon(tri, Color.WHITE)
	_draw_text(font, "N", c + Vector2(0, 14), 14, Color.WHITE)


## Text centred on `centre`, with a dark outline so it reads on sand and team colours.
func _draw_text(font: Font, text: String, centre: Vector2, font_size: int, color: Color, outlined: bool = true) -> void:
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var baseline := centre + Vector2(-w * 0.5, (font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5)
	if outlined:
		draw_string_outline(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 4, OUTLINE_COLOR)
	draw_string(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


## --- Helpers ---

func _to_px(world_xz: Vector2, r: Rect2) -> Vector2:
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return Vector2.ZERO
	return (world_xz - r.position) / r.size * size


func _marker_px(s: SpawnPoint, r: Rect2) -> Vector2:
	if s == null or not is_instance_valid(s):
		return Vector2(-INF, -INF)
	var anchor: Node3D = s.capture_point if is_instance_valid(s.capture_point) else s
	return _to_px(_xz(anchor), r) + _fan_offset(s)


## Spawns sharing a flag sit on a circle around it, evenly spaced and clockwise, arranged to
## keep clear of the label under the flag (two: left and right; three: top, lower right, lower left).
func _fan_offset(s: SpawnPoint) -> Vector2:
	if not is_instance_valid(s.capture_point):
		return Vector2.ZERO
	var siblings: Array[SpawnPoint] = []
	for node in _nodes_in_group(SpawnPoint.GROUP):
		var other := node as SpawnPoint
		if other and other.capture_point == s.capture_point:
			siblings.append(other)
	if siblings.size() <= 1:
		return Vector2.ZERO
	var n := float(siblings.size())
	var angle := PI * 0.5 + PI / n + TAU * float(siblings.find(s)) / n
	return Vector2(cos(angle), sin(angle)) * FAN_RADIUS_PX


func _fit_aspect(rect: Rect2) -> Rect2:
	if size.x <= 0.0 or size.y <= 0.0 or rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return rect
	var aspect := size.x / size.y
	var fitted := rect.size
	if rect.size.x / rect.size.y < aspect:
		fitted.x = rect.size.y * aspect
	else:
		fitted.y = rect.size.x / aspect
	return Rect2(rect.get_center() - fitted * 0.5, fitted)


func _xz(node: Node3D) -> Vector2:
	var p := node.global_position if node.is_inside_tree() else node.position
	return Vector2(p.x, p.z)


func _flags() -> Array[CapturePoint]:
	var result: Array[CapturePoint] = []
	for node in _nodes_in_group(CapturePoint.GROUP):
		var flag := node as CapturePoint
		if flag and flag.is_inside_tree():
			result.append(flag)
	return result


func _scene_tree() -> SceneTree:
	if _match and is_instance_valid(_match) and _match.is_inside_tree():
		return _match.get_tree()
	return get_tree() if is_inside_tree() else null


func _nodes_in_group(group: StringName) -> Array[Node]:
	var tree := _scene_tree()
	return tree.get_nodes_in_group(group) if tree else []


## The MapArea of the match's map (same owner), else the first one in the tree.
func _resolve_area() -> void:
	var first: MapArea = null
	var map_root := _map_root()
	for node in _nodes_in_group(MapArea.GROUP):
		var area := node as MapArea
		if area == null:
			continue
		if map_root and (area.owner == map_root or area == map_root):
			_area = area
			return
		if first == null:
			first = area
	_area = first


func _map_root() -> Node:
	if _match and is_instance_valid(_match):
		return _match.owner if _match.owner else _match.get_parent()
	var tree := _scene_tree()
	return tree.current_scene if tree else null


## Footprints of the runway, helipads, bunkers and buildings (children of the map root named like
## FEATURES), from their meshes: world XZ corners. Drawn only without an overview_texture.
func _collect_features() -> void:
	_features.clear()
	var map_root := _map_root()
	if map_root == null:
		return
	for pattern: String in FEATURES:
		for node in map_root.find_children(pattern, "Node3D", false, true):
			var meshes: Array[Node] = node.find_children("*", "MeshInstance3D", true, false)
			if node is MeshInstance3D:
				meshes.append(node)
			for m in meshes:
				var mi := m as MeshInstance3D
				if mi == null or mi.mesh == null or not mi.is_inside_tree():
					continue
				var box := mi.mesh.get_aabb()
				var y := box.get_center().y
				var corners := PackedVector2Array()
				for corner: Vector3 in [Vector3(box.position.x, y, box.position.z), Vector3(box.end.x, y, box.position.z),
						Vector3(box.end.x, y, box.end.z), Vector3(box.position.x, y, box.end.z)]:
					var w := mi.global_transform * corner
					corners.append(Vector2(w.x, w.z))
				# A mesh standing on edge has no footprint (and would not triangulate)
				if absf((corners[1] - corners[0]).cross(corners[3] - corners[0])) > 0.01:
					_features.append({"points": corners, "color": FEATURES[pattern]})


func _redraw() -> void:
	if is_inside_tree():
		queue_redraw()
