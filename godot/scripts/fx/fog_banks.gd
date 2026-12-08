## FogBanks — draws FogWeather on a map. Each bank is a FogVolume (an ellipsoid of volumetric
## fog with its own FogMaterial) that drifts and fades with the bank, so banks are seen from
## outside as low white walls. The map's depth fog (RenderBudget) closes in as the weather turns
## foggy, and much further with the camera inside a bank, so visibility drops to about
## IN_BANK_FOG_END even where volumetric fog runs out (it reaches VOLUMETRIC_LENGTH from the
## camera). A pilot's camera carries its own copy of the Environment (RenderBudget.apply_view);
## sync() keeps that copy in step.
##
## A map adds it in _ready with FogBanks.attach(self), after EnvironmentTimeOfDay. It works on a
## copy of the map's Environment (the original belongs to the cached scene), and volumetric fog
## is on only while there are banks (it costs GPU time every frame). Off when FogBanks.enabled is
## false (test_base turns it off; fx_test turns it on). Visual only: bots see through fog.
class_name FogBanks
extends Node3D

const VOLUMETRIC_LENGTH: float = 600.0
const BANK_FOG_DENSITY: float = 0.035  ## FogMaterial density at a bank's full strength
const IN_BANK_FOG_END: float = 120.0  ## m: the depth fog's end with the camera deep in a bank
const HAZE_PER_LEVEL: float = 0.6  ## Depth-fog distances ÷ (1 + this × level): the air thickens as fog comes
const FOG_ALBEDO := Color(0.92, 0.92, 0.9)
const REFRESH: float = 0.25  ## s between updates of the volumes
const SPREAD_MARGIN: float = 300.0  ## Banks form up to the farthest flag's distance + this either side
const SIGHT_FOG_METRES: float = 60.0  ## Bots can't see through more fog than this (see blocks_sight)
const GROUP: StringName = &"fog_banks"

static var enabled: bool = true  ## Kill-switch for the fog weather
static var start_level: float = -1.0  ## Tests: the weather's starting level (-1: random)
static var seed_value: int = 0  ## Tests: a fixed seed (0: random)

var weather: FogWeather
var environment: Environment = null
var base_fog_begin: float = 0.0  ## m: the map's depth fog with no weather
var base_fog_end: float = 0.0
var volumes: Dictionary = {}  ## Bank id -> FogVolume
var camera_fog: float = 0.0  ## 0..1: how deep the camera is in fog (tests read it)
var _refresh: float = 0.0


## Adds the fog weather to `map` (its WorldEnvironment child, centred on its flags). Null when
## off or when the map has no WorldEnvironment.
static func attach(map: Node3D) -> FogBanks:
	if not enabled:
		return null
	var we := map.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if we == null or we.environment == null:
		return null
	var fog := FogBanks.new()
	fog.name = "FogBanks"
	fog.environment = we.environment.duplicate(true) as Environment
	we.environment = fog.environment
	fog.base_fog_begin = fog.environment.fog_depth_begin
	fog.base_fog_end = fog.environment.fog_depth_end
	fog.environment.volumetric_fog_enabled = false  # sync() turns it on while there are banks
	fog.environment.volumetric_fog_density = 0.0  # Only the banks have volumetric fog
	fog.environment.volumetric_fog_length = VOLUMETRIC_LENGTH
	fog.environment.volumetric_fog_albedo = FOG_ALBEDO
	fog.weather = FogWeather.new(seed_value, start_level)
	fog.weather.centre = _battlefield_centre(map)
	fog.weather.ground_y = fog.weather.centre.y
	fog.weather.spread = _flag_reach(map, fog.weather.centre) + SPREAD_MARGIN
	map.add_child(fog)
	return fog


## The middle of the map's flags (its origin when it has none).
static func _battlefield_centre(map: Node3D) -> Vector3:
	var sum := Vector3.ZERO
	var count := 0
	for node: Node in map.get_tree().get_nodes_in_group(CapturePoint.GROUP):
		if node is Node3D and map.is_ancestor_of(node):
			sum += (node as Node3D).global_position
			count += 1
	return sum / count if count > 0 else map.global_position


## True when fog hides `to` from `from`: the fog along the line, added up as metres of
## full-strength fog, passes SIGHT_FOG_METRES. Bots ask this before they see anyone, so fog
## hides people from bots as it hides bots from people. False when there is no fog weather.
static func blocks_sight(context: Node, from: Vector3, to: Vector3) -> bool:
	if not enabled or context == null or not context.is_inside_tree():
		return false
	var fog := context.get_tree().get_first_node_in_group(GROUP) as FogBanks
	if fog == null or fog.weather.banks.is_empty():
		return false
	return fog.weather.fog_along(from, to, SIGHT_FOG_METRES) > SIGHT_FOG_METRES


## The farthest flag's distance from `centre`, across the ground.
static func _flag_reach(map: Node3D, centre: Vector3) -> float:
	var reach := 0.0
	for node: Node in map.get_tree().get_nodes_in_group(CapturePoint.GROUP):
		if node is Node3D and map.is_ancestor_of(node):
			var p := (node as Node3D).global_position
			reach = maxf(reach, Vector2(p.x - centre.x, p.z - centre.z).length())
	return reach


func _enter_tree() -> void:
	add_to_group(GROUP)


func _process(delta: float) -> void:
	weather.advance(delta)
	_refresh -= delta
	if _refresh > 0.0:
		return
	_refresh = REFRESH
	sync()


## Matches the FogVolumes and the depth fog to the weather now (also callable by tests).
func sync() -> void:
	var seen := {}
	for b: FogWeather.Bank in weather.banks:
		seen[b.id] = true
		var v := volumes.get(b.id) as FogVolume
		if v == null:
			v = _make_volume(b)
			volumes[b.id] = v
		v.position = b.position
		(v.material as FogMaterial).density = BANK_FOG_DENSITY * b.density * b.strength()
	for id: int in volumes.keys():
		if not seen.has(id):
			(volumes[id] as Node).queue_free()
			volumes.erase(id)
	environment.volumetric_fog_enabled = not weather.banks.is_empty()
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	camera_fog = weather.fog_at(cam.global_position) if cam else 0.0
	var haze := 1.0 / (1.0 + HAZE_PER_LEVEL * weather.level)
	environment.fog_depth_begin = lerpf(base_fog_begin * haze, 0.0, camera_fog)
	environment.fog_depth_end = lerpf(base_fog_end * haze, IN_BANK_FOG_END, camera_fog)
	RenderBudget.refresh_air_view(cam, environment)


func _make_volume(b: FogWeather.Bank) -> FogVolume:
	var v := FogVolume.new()
	v.name = "Bank_%d" % b.id
	v.shape = RenderingServer.FOG_VOLUME_SHAPE_ELLIPSOID
	v.size = b.size
	var m := FogMaterial.new()
	m.albedo = FOG_ALBEDO
	m.density = 0.0
	m.edge_fade = 0.6
	m.height_falloff = 0.02
	v.material = m
	add_child(v)
	return v
