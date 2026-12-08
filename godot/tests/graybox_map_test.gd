## Headless test for Sprint 4.4 — the Desert Outpost graybox map (graybox_desert.tscn), started
## the way a player starts it: main menu → Play → Desert Outpost → START (MatchSettings
## injected). Checks the layout (2 bases, 5 flags with their starting owners, distances), that
## every flag and base has a spawn point, that spawn points and vehicle spawns stand on the
## ground with nothing built on top of them, that the MapArea holds the whole layout, that the
## terrain collision matches the terrain mesh, that routes between flags stay driveable while
## some ridges are steep, the generated buildings and cover, the deploy screen's spawns for
## each team, a soldier deployed at each team's base landing and standing, and ticket bleed
## with five flags.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/graybox_map_test.gd
## Exits non-zero if any check fails. Helpers live in test_base.gd.

extends "res://tests/test_base.gd"

const MAP_ID := "graybox_desert"
const MAP_SCENE := "res://scenes/maps/graybox_desert.tscn"
## Capturable flags and who holds them at the start
const FLAGS := {
	"CapturePointDepot": Teams.USMC,
	"CapturePointQuarry": Teams.NONE,
	"CapturePointTown": Teams.NONE,
	"CapturePointOasis": Teams.NONE,
	"CapturePointRidge": Teams.OPFOR,
}
const MAX_DRIVE_SLOPE: float = 25.0  ## Degrees, along every route between linked flags
const STEEP_SLOPE: float = 30.0  ## Some ridges must be at least this steep (cover)
const GROUND_GAP_MAX: float = 2.5  ## A marker stands at most this far above the ground

var ui: GameUI
var player: PlayerController
var match_mgr: MatchManager
var conquest: ConquestManager
var deploy: DeployScreen
var area: MapArea
var terrain: GrayboxTerrain
var cover: GrayboxCover
var base_usmc: CapturePoint
var base_opfor: CapturePoint
var flags: Array[CapturePoint] = []


func _run() -> void:
	if not await _start_from_menu():
		_finish()
		return
	_test_layout()
	_test_spawn_points()
	await _test_vehicle_spawns()
	_test_map_area()
	_test_terrain()
	_test_render_budget()
	_test_structures()
	_test_overview()
	_test_deploy_spawns()
	await _test_soldiers_land()
	await _test_ticket_bleed()
	_finish()


# --- Start ---

func _start_from_menu() -> bool:
	print("\n-- Main menu → Desert Outpost")
	var entry := Maps.get_map(MAP_ID)
	_check(Maps.is_valid(MAP_ID) and entry["scene"] == MAP_SCENE and entry["name"] == "Desert Outpost"
			and not (entry["description"] as String).is_empty(), "Maps.ALL lists Desert Outpost with a description")
	_check(Maps.ALL[0]["id"] == "test_desert", "the test desert stays the first (default) map")
	var menu := _load_map(GameFlow.MAIN_MENU) as MainMenu
	if menu == null:
		_fail("the main menu did not load")
		return false
	await _frames(2)
	var button: Button = null
	for b in menu.map_buttons:
		if b.get_meta(&"map_id") == MAP_ID:
			button = b
	_check(button != null and button.text == "Desert Outpost", "the Play panel has a Desert Outpost button")
	menu.select_map(MAP_ID)
	menu.respawn_slider.value = 0
	var s := menu.get_match_settings()
	_check(s.map_path == MAP_SCENE and s.deploy_on_join, "get_match_settings() points at the graybox scene, deploy on join")
	_check(menu.start_match() == OK, "start_match() accepted")
	var started := await _await_scene_change(10.0)
	if started == null:
		return false
	_check(started.scene_file_path == MAP_SCENE and started is GrayboxDesertMap, "the graybox map is the current scene")
	ui = _find("GameUI") as GameUI
	player = _find("Player") as PlayerController
	match_mgr = _find("MatchManager") as MatchManager
	conquest = _find("ConquestManager") as ConquestManager
	deploy = _find("DeployScreen") as DeployScreen
	area = _find("MapArea") as MapArea
	terrain = _find("Terrain") as GrayboxTerrain
	cover = _find("Cover") as GrayboxCover
	base_usmc = _find("BaseUSMC") as CapturePoint
	base_opfor = _find("BaseOPFOR") as CapturePoint
	for flag_name: String in FLAGS:
		var flag := _find(flag_name) as CapturePoint
		if flag:
			flags.append(flag)
	if not (ui and player and match_mgr and conquest and deploy and area and terrain and cover and base_usmc and base_opfor
			and flags.size() == FLAGS.size()):
		_fail("graybox_desert.tscn is missing a required node")
		return false
	await _ticks(3)
	_check(match_mgr.settings.deploy_on_join and is_zero_approx(match_mgr.settings.respawn_time), "the match got the menu's settings (deploy on join, 0 s respawn)")
	_check(deploy.is_open() and not player.is_alive(), "the soldier joins on the deploy screen")
	return true


# --- Layout ---

func _test_layout() -> void:
	print("\n-- Two main bases and five flags")
	var points := get_nodes_in_group(CapturePoint.GROUP)
	_check(points.size() == 7, "7 capture points: 2 bases + 5 flags (%d)" % points.size())
	_check(not base_usmc.capturable and base_usmc.owning_team == Teams.USMC
			and not base_opfor.capturable and base_opfor.owning_team == Teams.OPFOR, "uncapturable main bases: USMC and OPFOR")
	var owners_ok := true
	for flag in flags:
		owners_ok = owners_ok and flag.capturable and flag.owning_team == FLAGS[String(flag.name)]
	_check(owners_ok, "flags start as Depot USMC, Ridge OPFOR, Quarry / Town / Oasis neutral")
	var base_gap := _flat_dist(base_usmc, base_opfor)
	_check(base_gap >= 2500.0 and base_gap <= 3500.0, "bases %.0f m apart (2.5–3.5 km)" % base_gap)
	var gaps_ok := true
	var gaps: PackedStringArray = []
	for flag in flags:
		var nearest := INF
		for other in flags:
			if other != flag:
				nearest = minf(nearest, _flat_dist(flag, other))
		gaps.append("%s %.0f" % [flag.point_name, nearest])
		gaps_ok = gaps_ok and nearest >= 600.0 and nearest <= 1000.0
	_check(gaps_ok, "every flag's nearest flag is 600–1,000 m away (%s)" % ", ".join(gaps))
	var forward_ok := _flat_dist(base_usmc, _find("CapturePointDepot") as Node3D) < _flat_dist(base_opfor, _find("CapturePointDepot") as Node3D) \
			and _flat_dist(base_opfor, _find("CapturePointRidge") as Node3D) < _flat_dist(base_usmc, _find("CapturePointRidge") as Node3D)
	_check(forward_ok, "each forward flag is on its own team's side")


func _test_spawn_points() -> void:
	print("\n-- Spawn points: one or more per flag and base, on the ground, clear of buildings")
	var spawns := get_nodes_in_group(SpawnPoint.GROUP)
	var all_points: Array[CapturePoint] = [base_usmc, base_opfor]
	all_points.append_array(flags)
	var missing: PackedStringArray = []
	for point in all_points:
		var has := false
		for node in spawns:
			has = has or (node as SpawnPoint).capture_point == point
		if not has:
			missing.append(point.point_name)
	_check(missing.is_empty(), "every flag and base has a spawn point (missing: %s)" % ", ".join(missing))
	var bad: PackedStringArray = []
	for node in spawns:
		var sp := node as SpawnPoint
		var why := _ground_problem(sp, Vector3(sp.spread_radius * 2.0 + 1.0, 1.7, sp.spread_radius * 2.0 + 1.0))
		if not why.is_empty():
			bad.append("%s: %s" % [sp.name, why])
	_check(bad.is_empty(), "%d spawn points stand on the ground with nothing built over their spread %s" % [spawns.size(), bad])


func _test_vehicle_spawns() -> void:
	print("\n-- Vehicle spawns: a fair mix, on the ground, clear of buildings and each other")
	var vspawns: Array[VehicleSpawn] = []
	for node in get_nodes_in_group(VehicleSpawn.GROUP):
		vspawns.append(node as VehicleSpawn)
	var usmc: PackedStringArray = []
	var opfor: PackedStringArray = []
	for vs in vspawns:
		var scene := vs.usmc_vehicle_scene if vs.usmc_vehicle_scene else vs.opfor_vehicle_scene
		var kind := scene.resource_path.get_file().get_basename()
		if vs.capture_point == base_usmc:
			usmc.append(kind)
		elif vs.capture_point == base_opfor:
			opfor.append(kind)
	_check(usmc.has("jet") and usmc.has("helicopter") and usmc.has("tank") and usmc.has("humvee"), "USMC base: jet, helicopter, tank, utility vehicle (%s)" % ", ".join(usmc))
	_check(opfor.has("helicopter") and opfor.count("tank") >= 2 and opfor.has("humvee"), "OPFOR base: helicopter and armour (%s)" % ", ".join(opfor))
	_check(usmc.size() == opfor.size(), "both bases have %d vehicles (%d / %d)" % [usmc.size(), usmc.size(), opfor.size()])
	var bad: PackedStringArray = []
	for vs in vspawns:
		var big := vs.vehicle_name.contains("Jet") or vs.vehicle_name.contains("Helicopter")
		var why := _ground_problem(vs, Vector3(14, 2.5, 16) if big else Vector3(6, 2.5, 10))
		if not why.is_empty():
			bad.append("%s: %s" % [vs.name, why])
	_check(bad.is_empty(), "%d vehicle spawns stand on the ground with room for the vehicle %s" % [vspawns.size(), bad])
	var close: PackedStringArray = []
	for a in range(vspawns.size()):
		for b in range(a + 1, vspawns.size()):
			if _flat_dist(vspawns[a], vspawns[b]) < 10.0:
				close.append("%s/%s" % [vspawns[a].name, vspawns[b].name])
	_check(close.is_empty(), "vehicle spawns at least 10 m apart %s" % close)

	await _seconds(1.5)
	var resting: PackedStringArray = []
	var spawned := 0
	for vs in vspawns:
		if vs.get_team() == Teams.NONE:
			_check(not vs.has_vehicle(), "%s waits for its neutral flag" % vs.name)
			continue
		if not vs.has_vehicle():
			resting.append("%s: no vehicle" % vs.name)
			continue
		spawned += 1
		var v := vs.vehicle
		var ground := _ground_y(v.global_position, [v])
		var above := v.global_position.y - ground
		if above < -0.5 or above > 3.0:
			resting.append("%s %.2f m above ground" % [v.name, above])
	_check(resting.is_empty() and spawned >= 12, "%d vehicles spawned and resting on the ground after 1.5 s %s" % [spawned, resting])


func _test_map_area() -> void:
	print("\n-- MapArea holds the layout")
	var outside: PackedStringArray = []
	for group: StringName in [CapturePoint.GROUP, SpawnPoint.GROUP, VehicleSpawn.GROUP]:
		for node in get_nodes_in_group(group):
			if not area.contains((node as Node3D).global_position):
				outside.append(String(node.name))
	_check(outside.is_empty(), "every flag, spawn point and vehicle spawn is inside the MapArea %s" % outside)
	var runway := _find("Runway") as Node3D
	var r := area.get_rect()
	_check(runway != null and r.has_point(Vector2(runway.global_position.x, runway.global_position.z - 450.0))
			and r.has_point(Vector2(runway.global_position.x, runway.global_position.z + 450.0)), "the whole runway is inside it")
	var half := terrain.get_half_extent()
	_check(r.position.x >= -half and r.position.y >= -half and r.end.x <= half and r.end.y <= half,
			"it lies on the terrain grid (±%.0f m)" % half)


# --- Terrain ---

func _test_terrain() -> void:
	print("\n-- Terrain: collision matches the mesh; routes driveable; steep ridges; flat pads")
	var mesh_root := terrain.get_node_or_null("TerrainMesh")
	var chunks: Array[Node] = mesh_root.get_children() if mesh_root else []
	_check(not chunks.is_empty(), "the terrain has a generated mesh (%d chunks)" % chunks.size())
	if chunks.is_empty():
		return
	var cells := terrain.grid_size - 1
	var per := mini(GrayboxTerrain.CHUNK_CELLS, cells)
	var per_side := ceili(float(cells) / per)
	var levels := GrayboxTerrain.LOD_STRIDES.size()
	var tris: Array[int] = []
	tris.resize(levels)
	tris.fill(0)
	var shadows := 0
	var ranges_ok := true
	var coarse: MeshInstance3D = null
	for c: Node in chunks:
		var mi := c as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var level := _lod_level(mi.name)
		tris[level] += int(mi.mesh.get_meta(&"grid_triangles", 0))
		if mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			shadows += 1
		var begin := 0.0 if level == 0 else GrayboxTerrain.LOD_ENDS[level - 1]
		var end := 0.0 if level == levels - 1 else GrayboxTerrain.LOD_ENDS[level]
		ranges_ok = ranges_ok and is_equal_approx(mi.visibility_range_begin, begin) and is_equal_approx(mi.visibility_range_end, end)
		if level == levels - 1 and coarse == null and mi.name == "Chunk_%d_%d_L%d" % [per_side / 2, per_side / 2, level]:
			coarse = mi
	_check(chunks.size() == per_side * per_side * levels and tris[0] == cells * cells * 2,
			"%d × %d chunks × %d detail levels cover %d × %d cells (%d triangles at full detail)" % [per_side, per_side, levels, cells, cells, tris[0]])
	var shrinking := true
	for level in range(1, levels):
		var stride := GrayboxTerrain.LOD_STRIDES[level]
		shrinking = shrinking and tris[level] == tris[0] / (stride * stride)
	_check(shrinking, "each coarser level has 1/stride² of the triangles (%s)" % str(tris))
	_check(ranges_ok, "the levels take over from each other at %s m, the last runs to the far plane" % str(GrayboxTerrain.LOD_ENDS))
	_check(shadows == 0, "the ground casts no shadow (%d chunk meshes do)" % shadows)
	if coarse:
		# The coarsest level's vertices are grid vertices: on the ground, with a skirt below
		var arrays := coarse.mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var side := per / GrayboxTerrain.LOD_STRIDES[levels - 1] + 1
		var worst := 0.0
		for k in range(side * side):
			var v := coarse.global_transform * verts[k]
			worst = maxf(worst, absf(v.y - terrain.height_at(v.x, v.z)))
		var lowest := INF
		for k in range(side * side, verts.size()):
			var s := coarse.global_transform * verts[k]
			lowest = minf(lowest, s.y - terrain.height_at(s.x, s.z))
		_check(worst < 0.01 and verts.size() > side * side and lowest < -1.0,
				"a coarse chunk's vertices lie on the ground (worst %.3f m) and its skirt hangs %.1f m below" % [worst, -lowest])
	else:
		_fail("no coarsest-level chunk in the middle of the map")
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var worst_vertex := 0.0
	var worst_cell := 0.0
	var misses := 0
	var n := terrain.grid_size
	for k in range(150):
		# A vertex inside the map area: the collision must pass through it exactly
		var i := rng.randi_range(n >> 3, n - (n >> 3))
		var j := rng.randi_range(n >> 3, n - (n >> 3))
		var v := terrain.mesh_vertex(i, j)
		var hit := _terrain_ray(v.x, v.z)
		if hit.is_empty():
			misses += 1
			continue
		worst_vertex = maxf(worst_vertex, absf(hit["position"].y - v.y))
		# A point inside a cell: between its corners (any triangle split) and on height_at()
		var x := v.x + rng.randf_range(0.1, 0.9) * terrain.spacing
		var z := v.z + rng.randf_range(0.1, 0.9) * terrain.spacing
		var cell_hit := _terrain_ray(x, z)
		if cell_hit.is_empty():
			misses += 1
			continue
		var y: float = cell_hit["position"].y
		var lo := INF
		var hi := -INF
		for corner: Vector2i in [Vector2i(i, j), Vector2i(i + 1, j), Vector2i(i, j + 1), Vector2i(i + 1, j + 1)]:
			var cy: float = terrain.mesh_vertex(corner.x, corner.y).y
			lo = minf(lo, cy)
			hi = maxf(hi, cy)
		worst_cell = maxf(worst_cell, maxf(lo - y, y - hi))
		worst_cell = maxf(worst_cell, absf(y - terrain.height_at(x, z)) - maxf(hi - lo, 0.0))
	_check(misses == 0, "every downward ray hits the terrain collision (%d misses)" % misses)
	_check(worst_vertex < 0.05, "collision height = mesh height at 150 vertices (worst %.3f m)" % worst_vertex)
	_check(worst_cell < 0.05, "inside cells the collision stays between the mesh corners (worst %.3f m)" % maxf(worst_cell, 0.0))
	var edge_ok := true
	for k in range(n):
		edge_ok = edge_ok and is_zero_approx(terrain.heights[k]) and is_zero_approx(terrain.heights[(n - 1) * n + k]) \
				and is_zero_approx(terrain.heights[k * n]) and is_zero_approx(terrain.heights[k * n + n - 1])
	var outer := _terrain_ray(terrain.get_half_extent() + 500.0, 0.0)
	_check(edge_ok and not outer.is_empty() and is_zero_approx(outer["position"].y), "the grid's edge is at 0 and flat ground continues beyond it")

	var routes := cover.get_routes()
	var worst_route := 0.0
	var worst_at := Vector2.ZERO
	for route in routes:
		var a: Vector2 = route[0]
		var b: Vector2 = route[1]
		var steps := int(a.distance_to(b) / 4.0)
		for k in range(steps + 1):
			var p := a.lerp(b, float(k) / steps)
			var s := terrain.slope_at(p.x, p.y)
			if s > worst_route:
				worst_route = s
				worst_at = p
	_check(routes.size() >= 8, "%d routes link neighbouring flags and bases" % routes.size())
	_check(worst_route <= MAX_DRIVE_SLOPE, "straight routes between linked flags stay ≤ %.0f° (steepest %.1f° at %s)" % [MAX_DRIVE_SLOPE, worst_route, worst_at])
	var steepest := 0.0
	var x := -1200.0
	while x <= 1200.0:
		var z := -1900.0
		while z <= 1900.0:
			steepest = maxf(steepest, terrain.slope_at(x, z))
			z += 8.0
		x += 8.0
	_check(steepest >= STEEP_SLOPE, "some ridges are steep cover (steepest %.1f°)" % steepest)
	var relief := Vector2(INF, -INF)
	for h in terrain.heights:
		relief = Vector2(minf(relief.x, h), maxf(relief.y, h))
	_check(relief.y >= 25.0 and relief.x <= -3.0, "hills up to %.0f m, wadis down to %.0f m" % [relief.y, relief.x])

	var pads_ok := true
	var all_points: Array[CapturePoint] = [base_usmc, base_opfor]
	all_points.append_array(flags)
	for point in all_points:
		var p := point.global_position
		for off: Vector2 in [Vector2.ZERO, Vector2(15, 0), Vector2(0, -15), Vector2(-10, 10)]:
			pads_ok = pads_ok and absf(terrain.height_at(p.x + off.x, p.z + off.y) - p.y) < 0.01
	_check(pads_ok, "every flag and base stands on a flat pad at its own height")


# --- Buildings and cover ---

# --- Render budget ---

## Both maps, the player camera and the project draw to RenderBudget: depth fog into the sky
## before the far plane, no SSAO, short two-split sun shadows, FXAA instead of MSAA.
func _test_render_budget() -> void:
	print("\n-- Render budget: view distance, haze, shadows, anti-aliasing")
	for path: String in ["res://scenes/maps/graybox_desert.tscn", TEST_DESERT]:
		var scene := (load(path) as PackedScene).instantiate()
		var we := scene.get_node_or_null("WorldEnvironment") as WorldEnvironment
		var sun := scene.get_node_or_null("Sun") as DirectionalLight3D
		var env := we.environment if we else null
		_check(RenderBudget.environment_ok(env) and is_equal_approx(env.fog_depth_begin, RenderBudget.FOG_BEGIN)
				and is_equal_approx(env.fog_depth_end, RenderBudget.FOG_END),
				"%s: depth fog %.0f–%.0f m, sky in the haze, no SSAO" % [path.get_file(), env.fog_depth_begin if env else 0.0, env.fog_depth_end if env else 0.0])
		_check(sun != null and is_equal_approx(sun.directional_shadow_max_distance, RenderBudget.SHADOW_DISTANCE)
				and sun.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,
				"%s: sun shadows reach %.0f m in 2 splits" % [path.get_file(), RenderBudget.SHADOW_DISTANCE])
		scene.free()
	var soldier := (load("res://scenes/infantry/player.tscn") as PackedScene).instantiate()
	var cam := soldier.find_child("Camera3D", true, false) as Camera3D
	_check(cam != null and is_equal_approx(cam.far, RenderBudget.VIEW_DISTANCE), "the player camera sees %.0f m" % RenderBudget.VIEW_DISTANCE)
	soldier.free()
	var spectator := SpectatorCamera.new()
	root.add_child(spectator)
	_check(is_equal_approx(spectator.far, RenderBudget.VIEW_DISTANCE), "so does the spectator camera")
	spectator.free()
	_check(int(ProjectSettings.get_setting("rendering/anti_aliasing/quality/msaa_3d", 0)) == Viewport.MSAA_DISABLED
			and int(ProjectSettings.get_setting("rendering/anti_aliasing/quality/screen_space_aa", 0)) == Viewport.SCREEN_SPACE_AA_FXAA,
			"FXAA, no MSAA")


## The detail level of a terrain chunk mesh from its name: Chunk_i_j is 0, Chunk_i_j_Lk is k.
static func _lod_level(node_name: StringName) -> int:
	var name_text := String(node_name)
	var at := name_text.rfind("_L")
	return 0 if at < 0 else int(name_text.substr(at + 2))


func _test_structures() -> void:
	print("\n-- Buildings and cover")
	var towns: Array[GrayboxBuildings] = []
	for node in get_nodes_in_group(GrayboxBuildings.GROUP):
		towns.append(node as GrayboxBuildings)
	var total := 0
	var walled := 0
	var flags_with_town := 0
	for t in towns:
		total += t.buildings.size()
		if not t.walls.is_empty():
			walled += 1
	for flag in flags:
		for t in towns:
			if _flat_dist(flag, t) < 5.0 and t.buildings.size() >= 5:
				flags_with_town += 1
	var town := _find("BuildingsTown") as GrayboxBuildings
	_check(town != null and town.buildings.size() >= 15, "the town has %d buildings" % (town.buildings.size() if town else 0))
	_check(flags_with_town >= 2 and walled >= 2, "%d flags sit in a town or compound; %d walled compounds" % [flags_with_town, walled])
	var shells := 0
	for t in towns:
		for b in t.buildings:
			if b.get_child_count() > 2:
				shells += 1
	_check(shells >= 5, "%d buildings are enterable shells (%d buildings in all)" % [shells, total])
	var counts := cover.counts
	_check(cover.items.size() >= 80 and counts[GrayboxCover.Kind.ROCK] > 0 and counts[GrayboxCover.Kind.BERM] > 0
			and counts[GrayboxCover.Kind.SANDBAGS] > 0 and counts[GrayboxCover.Kind.BUNKER] > 0,
			"%d pieces of cover along the routes (rocks %d, berms %d, sandbags %d, bunkers %d)" % [cover.items.size(),
			counts[GrayboxCover.Kind.ROCK], counts[GrayboxCover.Kind.BERM], counts[GrayboxCover.Kind.SANDBAGS], counts[GrayboxCover.Kind.BUNKER]])
	var floating := 0
	var bodies: Array[StaticBody3D] = []
	bodies.append_array(cover.items)
	for t in towns:
		bodies.append_array(t.buildings)
		bodies.append_array(t.walls)
	for body in bodies:
		var p := body.global_position
		# On the World layer, and the lowest point reaches the ground under its middle
		if body.collision_layer != 1 or _bottom_y(body) > terrain.height_at(p.x, p.z) + 0.05:
			floating += 1
	_check(floating == 0, "all %d buildings, walls and cover pieces are on the World layer and reach into the ground (%d not)" % [bodies.size(), floating])

	# Same settings and seed → the same pieces in the same places
	var town_copy := GrayboxBuildings.new()
	for prop: String in ["random_seed", "lots", "lot_size", "fill_chance", "clear_radius", "keep_clear", "max_floors", "shell_chance"]:
		town_copy.set(prop, town.get(prop))
	map.add_child(town_copy)
	town_copy.global_transform = town.global_transform
	var same := town_copy.buildings.size() == town.buildings.size()
	for k in range(mini(town_copy.buildings.size(), town.buildings.size())):
		same = same and town_copy.buildings[k].global_position.is_equal_approx(town.buildings[k].global_position)
	town_copy.free()
	var cover_copy := GrayboxCover.new()
	map.add_child(cover_copy)
	same = same and cover_copy.items.size() == cover.items.size()
	for k in range(mini(cover_copy.items.size(), cover.items.size())):
		same = same and cover_copy.items[k].global_transform.is_equal_approx(cover.items[k].global_transform)
	cover_copy.free()
	_check(same, "generation is deterministic: the same seed builds the same town and cover")


## Lowest point of a body's meshes, in world Y.
func _bottom_y(body: Node3D) -> float:
	var lowest := INF
	for node in body.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		var box := mi.global_transform * mi.mesh.get_aabb()
		lowest = minf(lowest, box.position.y)
	return lowest


func _test_overview() -> void:
	print("\n-- Map overview")
	var overview := deploy.overview
	_check(overview.get_map_area() == area, "the deploy screen's overview is framed by the map's MapArea")
	var town := _find("BuildingsTown") as GrayboxBuildings
	var in_town := 0
	var on_runway := 0
	for r in overview.get_feature_rects():
		if r.get_center().length() < town.get_bounding_radius():
			in_town += 1
		if absf(r.get_center().x - 450.0) < 1.0 and r.size.y > 800.0:
			on_runway += 1
	_check(in_town >= town.buildings.size(), "town buildings drawn as footprints (%d)" % in_town)
	_check(on_runway == 1, "the runway is drawn")
	overview.size = Vector2(800, 800)
	var top := overview.world_to_overview(Vector3(0, 0, -1400))
	var bottom := overview.world_to_overview(Vector3(0, 0, 1400))
	_check(top.y < bottom.y and top.y > 0.0 and bottom.y < 800.0, "north (OPFOR) at the top, south (USMC) at the bottom")


# --- Deploy and soldiers ---

func _test_deploy_spawns() -> void:
	print("\n-- Deploy screen: spawns per team at the start")
	deploy.select_team(Teams.USMC)
	var usmc := _spawn_names(deploy.get_available_spawns())
	_check(usmc == ["Depot", "USMC Base"], "USMC may deploy at its base and Depot %s" % [usmc])
	deploy.select_team(Teams.OPFOR)
	var opfor := _spawn_names(deploy.get_available_spawns())
	_check(opfor == ["OPFOR Base", "Ridge"], "OPFOR may deploy at its base and Ridge %s" % [opfor])
	_check(_spawn_names(match_mgr.get_spawn_points(Teams.USMC)) == usmc and _spawn_names(match_mgr.get_spawn_points(Teams.OPFOR)) == opfor,
			"the same lists as MatchManager.get_spawn_points()")


func _test_soldiers_land() -> void:
	print("\n-- A soldier deployed at each base lands and stands")
	for team: int in [Teams.USMC, Teams.OPFOR]:
		var spawn := _find("SpawnUSMC" if team == Teams.USMC else "SpawnOPFOR") as SpawnPoint
		if not deploy.is_open():
			_fail("the deploy screen is not open for %s" % Teams.name_of(team))
			return
		deploy.select_team(team)
		deploy.select_spawn(spawn)
		deploy.confirm()
		await _ticks(2)
		_check(player.is_alive() and player.team == team, "deployed on %s" % Teams.name_of(team))
		await _seconds(1.5)
		var ground := _ground_y(player.global_position, [player])
		var above := player.global_position.y - ground
		_check(player.is_on_floor() and above > 0.5 and above < 1.5 and _flat_dist(player, spawn) <= spawn.spread_radius + 0.5,
				"%s soldier stands at the base after 1.5 s (%.2f m above ground, on floor %s)" % [Teams.name_of(team), above, player.is_on_floor()])
		_check(match_mgr.request_suicide(ui.participant) == "", "suicide to redeploy")
		await _ticks(3)


func _test_ticket_bleed() -> void:
	print("\n-- Ticket bleed with five flags")
	var total := conquest.capture_points.size()
	_check(total == 7, "ConquestManager counts 7 flags (bases included)")
	_check(conquest.count_points(Teams.USMC) == 2 and conquest.count_points(Teams.OPFOR) == 2
			and conquest.get_bleed_per_second(Teams.USMC) == 0.0 and conquest.get_bleed_per_second(Teams.OPFOR) == 0.0,
			"2 flags each at the start: no bleed")
	var town := _find("CapturePointTown") as CapturePoint
	_set_owner(town, Teams.USMC)
	var one := conquest.get_bleed_per_second(Teams.OPFOR)
	_check(is_equal_approx(one, conquest.bleed_rate / 7.0), "1-flag lead: OPFOR bleeds %.3f ticket/s (bleed_rate / 7)" % one)
	for flag in flags:
		_set_owner(flag, Teams.USMC)
	var full := conquest.get_bleed_per_second(Teams.OPFOR)
	_check(is_equal_approx(full, conquest.bleed_rate * 5.0 / 7.0) and conquest.get_bleed_per_second(Teams.USMC) == 0.0,
			"all five flags: OPFOR bleeds %.2f ticket/s, USMC none" % full)
	var before: int = conquest.tickets[Teams.OPFOR]
	await _seconds(3.0)
	var bled: int = before - conquest.tickets[Teams.OPFOR]
	_check(absi(bled - roundi(full * 3.0)) <= 1, "OPFOR lost %d tickets in 3 s (≈ %d)" % [bled, roundi(full * 3.0)])


# --- Helpers ---

func _set_owner(point: CapturePoint, team: int) -> void:
	point.owning_team = team
	point.capture_progress = 1.0 if team == Teams.USMC else -1.0


func _spawn_names(spawns: Array[SpawnPoint]) -> Array[String]:
	var names: Array[String] = []
	for s in spawns:
		names.append(s.get_display_name())
	names.sort()
	return names


## "" if `marker` stands at most GROUND_GAP_MAX above the terrain, a helipad or the runway and
## no World body overlaps a box of `clearance` resting 0.3 m above that ground; else why not.
func _ground_problem(marker: Node3D, clearance: Vector3) -> String:
	var space := marker.get_world_3d().direct_space_state
	var from := marker.global_position + Vector3.UP * 0.1
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 10.0, 1))
	if hit.is_empty():
		return "no ground below"
	var ground_body := hit["collider"] as Node
	var gap := marker.global_position.y - (hit["position"] as Vector3).y
	if gap < 0.0 or gap > GROUND_GAP_MAX:
		return "%.2f m above the ground" % gap
	if ground_body != terrain and not (ground_body.name.begins_with("Helipad") or ground_body.name == "Runway"):
		return "stands on %s" % ground_body.name
	var box := BoxShape3D.new()
	box.size = clearance
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = box
	params.collision_mask = 1
	params.transform = Transform3D(Basis(), (hit["position"] as Vector3) + Vector3.UP * (0.3 + clearance.y * 0.5))
	var overlaps := space.intersect_shape(params, 8)
	if not overlaps.is_empty():
		var names: PackedStringArray = []
		for o in overlaps:
			names.append(String((o["collider"] as Node).get_parent().name) + "/" + String((o["collider"] as Node).name))
		return "overlaps %s" % ", ".join(names)
	return ""


## Height of the World ground under `p` (terrain, pads, anything static), ignoring `exclude`.
func _ground_y(p: Vector3, exclude: Array) -> float:
	var space := (map as Node3D).get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 2.0, p + Vector3.DOWN * 20.0, 1)
	var rids: Array[RID] = []
	for node: Node in exclude:
		if node is CollisionObject3D:
			rids.append((node as CollisionObject3D).get_rid())
	query.exclude = rids
	var hit := space.intersect_ray(query)
	return (hit["position"] as Vector3).y if not hit.is_empty() else -INF


## A downward ray that only sees the terrain body.
func _terrain_ray(x: float, z: float) -> Dictionary:
	var space := terrain.get_world_3d().direct_space_state
	var from := Vector3(x, 500.0, z)
	var to := Vector3(x, -500.0, z)
	var exclude: Array[RID] = []
	for _attempt in range(20):
		var query := PhysicsRayQueryParameters3D.create(from, to, 1)
		query.exclude = exclude
		var hit := space.intersect_ray(query)
		if hit.is_empty() or hit["collider"] == terrain:
			return hit
		exclude.append((hit["collider"] as CollisionObject3D).get_rid())
	return {}
