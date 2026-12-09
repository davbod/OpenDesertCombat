## RenderBudget — what a frame may draw, set the way 2003-era engines set it so the game runs on
## integrated graphics: a fixed view distance hidden by depth fog, ground detail that drops with
## distance (GrayboxTerrain.LOD_STRIDES), short sun shadows that the ground does not cast,
## FXAA instead of MSAA and no SSAO. Pilots see further (AIR_VIEW_DISTANCE): a jet covers a
## kilometre in five seconds.
##
## The map scenes and player.tscn carry these numbers as data; graybox_map_test checks that they
## agree with the constants here, so change both together.

class_name RenderBudget
extends RefCounted

const VIEW_DISTANCE: float = 1200.0  ## m, every camera's far plane
const FOG_BEGIN: float = 300.0  ## m, depth fog starts
const FOG_END: float = 1150.0  ## m, everything is haze (the sky's colour) before the far plane
const SHADOW_DISTANCE: float = 150.0  ## m, sun shadows (2 splits)
const AIR_VIEW_DISTANCE: float = 2000.0  ## m, the far plane in a jet or helicopter; the haze moves out with it


## Whether `env` fades the world into haze before VIEW_DISTANCE: depth fog at full strength that
## also covers the sky (fog_sky_affect 1, the default), so ground at the far plane is the sky's
## colour and the edge of the world never shows.
static func environment_ok(env: Environment) -> bool:
	return env != null and env.fog_enabled and env.fog_mode == Environment.FOG_MODE_DEPTH \
			and is_equal_approx(env.fog_density, 1.0) and env.fog_depth_end > env.fog_depth_begin \
			and env.fog_depth_end < VIEW_DISTANCE and is_equal_approx(env.fog_sky_affect, 1.0) \
			and not env.ssao_enabled


## Sets `camera`'s view for where its soldier is: VIEW_DISTANCE and the map's haze, or in an
## aircraft AIR_VIEW_DISTANCE with the haze pushed out by the same factor. The aircraft view is a
## copy of the world's current Environment (so a night match stays night) on the camera only;
## the map's own Environment is never changed.
static func apply_view(camera: Camera3D, airborne: bool) -> void:
	if camera == null:
		return
	if not airborne:
		camera.environment = null
		camera.far = VIEW_DISTANCE
		return
	camera.far = AIR_VIEW_DISTANCE
	var world := camera.get_world_3d()
	if world == null or world.environment == null:
		return
	camera.environment = world.environment.duplicate() as Environment
	refresh_air_view(camera, world.environment)


## Brings an aircraft camera's Environment copy in step with the world's (FogBanks calls it as
## the weather changes): the same haze pushed out to AIR_VIEW_DISTANCE, the same volumetric fog.
## Does nothing for a camera without its own copy.
static func refresh_air_view(camera: Camera3D, world_env: Environment) -> void:
	if camera == null or world_env == null or camera.environment == null or camera.environment == world_env:
		return
	var env := camera.environment
	var stretch := AIR_VIEW_DISTANCE / VIEW_DISTANCE
	env.fog_depth_begin = world_env.fog_depth_begin * stretch
	env.fog_depth_end = world_env.fog_depth_end * stretch
	env.volumetric_fog_enabled = world_env.volumetric_fog_enabled


## Whether `vehicle` flies: its passengers get the aircraft view.
static func is_aircraft(vehicle: Node) -> bool:
	return vehicle is JetController or vehicle is HelicopterController
