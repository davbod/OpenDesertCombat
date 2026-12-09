## EnvironmentTimeOfDay — turns a map's day sky into a night sky for a NIGHT match.
##
## Maps call `apply(self, settings.time_of_day)` from `_ready()`. DAY does nothing. NIGHT works
## on copies of the map's Environment, Sky and sky material (they belong to the cached
## PackedScene, so editing them in place would carry night into the next day match) and tunes
## the Sun into a dim moon. Ambient light keeps soldiers visible.

class_name EnvironmentTimeOfDay
extends RefCounted

const SKY_TOP := Color(0.01, 0.015, 0.035)
const SKY_HORIZON := Color(0.05, 0.06, 0.09)
const SKY_GROUND_HORIZON := Color(0.05, 0.06, 0.09)
const SKY_GROUND_BOTTOM := Color(0.02, 0.02, 0.025)
const MOON_DISC_ANGLE := 2.0
const NIGHT_AMBIENT_COLOR := Color(0.30, 0.36, 0.50)
const NIGHT_AMBIENT_ENERGY := 0.55  ## The floor that keeps soldiers visible
const NIGHT_FOG_COLOR := Color(0.05, 0.06, 0.09)
const NIGHT_FOG_BEGIN := 150.0  ## m: the haze closes in at night (depth fog, see RenderBudget)
const NIGHT_FOG_END := 800.0
const MOON_COLOR := Color(0.62, 0.70, 0.90)
const MOON_ENERGY := 0.3


## Applies `time_of_day` (MatchSettings.TimeOfDay) to the map's WorldEnvironment and Sun.
## Returns true if the map was changed (NIGHT and both nodes found).
static func apply(map: Node, time_of_day: int) -> bool:
	if time_of_day != MatchSettings.TimeOfDay.NIGHT:
		return false
	var we := map.get_node_or_null("WorldEnvironment") as WorldEnvironment
	var sun := map.get_node_or_null("Sun") as DirectionalLight3D
	if we == null or we.environment == null or sun == null:
		return false
	var env := we.environment.duplicate(true) as Environment
	if env.sky == null:
		env.sky = Sky.new()
	else:
		env.sky = env.sky.duplicate(true) as Sky
	var mat := env.sky.sky_material as ProceduralSkyMaterial
	if mat == null:
		mat = ProceduralSkyMaterial.new()
	else:
		mat = mat.duplicate(true) as ProceduralSkyMaterial
	env.sky.sky_material = mat
	we.environment = env

	mat.sky_top_color = SKY_TOP
	mat.sky_horizon_color = SKY_HORIZON
	mat.ground_horizon_color = SKY_GROUND_HORIZON
	mat.ground_bottom_color = SKY_GROUND_BOTTOM
	mat.sun_angle_max = MOON_DISC_ANGLE

	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = NIGHT_AMBIENT_COLOR
	env.ambient_light_energy = NIGHT_AMBIENT_ENERGY
	env.fog_light_color = NIGHT_FOG_COLOR
	env.fog_depth_begin = NIGHT_FOG_BEGIN
	env.fog_depth_end = NIGHT_FOG_END
	env.glow_enabled = true

	sun.light_color = MOON_COLOR
	sun.light_energy = MOON_ENERGY
	return true


## Applies the settings of the map's MatchManager (direct children first, then a search).
static func apply_from_match(map: Node) -> bool:
	var mm := map.find_child("MatchManager", true, false) as MatchManager
	if mm == null or mm.settings == null:
		return false
	return apply(map, mm.settings.time_of_day)
