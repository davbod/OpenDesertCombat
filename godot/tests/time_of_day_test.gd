## Headless test for the night match: MatchSettings.time_of_day, EnvironmentTimeOfDay on Test
## Desert and Desert Outpost, and that night does not leak into the next day match.
## The menu switch is covered by menus_test.gd.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/time_of_day_test.gd

extends "res://tests/test_base.gd"

const OUTPOST := "res://scenes/maps/graybox_desert.tscn"


func _run() -> void:
	_test_settings()
	await _test_map(TEST_DESERT, "Test Desert")
	await _test_map(OUTPOST, "Desert Outpost")
	_finish()


func _test_settings() -> void:
	print("\n-- MatchSettings.time_of_day")
	_check(MatchSettings.new().time_of_day == MatchSettings.TimeOfDay.DAY, "default is DAY")
	var s := MatchSettings.new()
	s.time_of_day = MatchSettings.TimeOfDay.NIGHT
	_check(MatchSettings.from_dict(s.to_dict()).time_of_day == MatchSettings.TimeOfDay.NIGHT, "NIGHT round trip")
	_check(MatchSettings.from_dict({"time_of_day": 5}).time_of_day == 1, "5 clamps to NIGHT")
	_check(MatchSettings.from_dict({"time_of_day": -2}).time_of_day == 0, "-2 clamps to DAY")
	_check(MatchSettings.from_dict({"time_of_day": "night"}).time_of_day == 0, "a string keeps DAY")
	_check(MatchSettings.from_dict({"time_of_day": NAN}).time_of_day == 0, "NaN keeps DAY")


func _env_of(m: Node) -> Environment:
	return (m.get_node("WorldEnvironment") as WorldEnvironment).environment


func _sky_top(env: Environment) -> Color:
	return (env.sky.sky_material as ProceduralSkyMaterial).sky_top_color


func _time_of_day_of(m: Node) -> int:
	return (m.find_child("MatchManager", true, false) as MatchManager).settings.time_of_day


func _test_map(path: String, label: String) -> void:
	print("\n-- %s: day, night, day again" % label)
	_load_map(path)
	await _ticks(2)
	var day_env := _env_of(map)
	var day_top := _sky_top(day_env)
	var day_sky_material := day_env.sky.sky_material
	_check(_time_of_day_of(map) == MatchSettings.TimeOfDay.DAY, "a direct load is DAY")
	_check(day_top.get_luminance() > 0.3 and is_equal_approx((map.get_node("Sun") as DirectionalLight3D).light_energy, 1.3),
			"day sky is bright (%.2f), sun 1.3" % day_top.get_luminance())

	var night := MatchSettings.new()
	night.time_of_day = MatchSettings.TimeOfDay.NIGHT
	_load_map(path, night)
	await _ticks(2)
	var env := _env_of(map)
	var sun := map.get_node("Sun") as DirectionalLight3D
	_check(_time_of_day_of(map) == MatchSettings.TimeOfDay.NIGHT, "NIGHT reached the MatchManager")
	_check(env != day_env, "the night environment is a copy, not the scene's")
	_check(env.sky.sky_material != day_sky_material, "the night sky material is a copy")
	_check(_sky_top(env).get_luminance() < 0.05, "sky top is dark (%.3f)" % _sky_top(env).get_luminance())
	_check(env.ambient_light_source == Environment.AMBIENT_SOURCE_COLOR and env.ambient_light_energy >= 0.5,
			"ambient is a colour at energy %.2f" % env.ambient_light_energy)
	_check(sun.light_energy >= 0.15 and sun.light_energy <= 0.4 and sun.shadow_enabled, "the sun is a dim moon with shadows (%.2f)" % sun.light_energy)
	_check(RenderBudget.environment_ok(env) and env.fog_depth_end < day_env.fog_depth_end,
			"the haze closes in (%.0f m, day %.0f m)" % [env.fog_depth_end, day_env.fog_depth_end])

	_load_map(path, MatchSettings.new())
	await _ticks(2)
	var back := _env_of(map)
	_check(_sky_top(back).is_equal_approx(day_top), "day again: sky top is the authored colour")
	_check(is_equal_approx((map.get_node("Sun") as DirectionalLight3D).light_energy, 1.3), "day again: sun energy 1.3")
	_check(back.ambient_light_source != Environment.AMBIENT_SOURCE_COLOR or back.ambient_light_energy != EnvironmentTimeOfDay.NIGHT_AMBIENT_ENERGY,
			"day again: no night ambient")
	_check(not EnvironmentTimeOfDay.apply(map, MatchSettings.TimeOfDay.DAY), "apply(DAY) changes nothing")
