## Smoke, dust and fog test: the effect pool reuses a fixed set of emitters and skips bursts far
## from the camera; explosions (rockets, the tank gun) make smoke and dust, the tank gun makes
## muzzle smoke, rounds raise dust off sand and none off soldiers or metal, rockets trail smoke
## that stays behind when they hit (bombs don't); vehicles raise dust only while moving on the
## ground; the fog weather comes and goes over an hour, banks form upwind and drift downwind
## across the battlefield, never more than five, and a match's first fog arrives within minutes;
## the map's fog banks follow the weather on a copy of its Environment, volumetric fog only while
## there are banks, and thicken the fog with the camera inside one; both kill-switches work. Headless: this checks the
## nodes and numbers, not how they look.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/fx_test.gd

extends "res://tests/test_base.gd"

const RANGE_POS := Vector3(-300, 0, 200)  ## Empty desert, as in weapons_test.gd
const ROCKET_SCENE := "res://scenes/weapons/rocket_projectile.tscn"


func _run() -> void:
	FogBanks.enabled = true  # test_base turns the fog weather off for every other suite
	FogBanks.seed_value = 4242
	FogBanks.start_level = 1.0
	if not _load_map(TEST_DESERT):
		_finish()
		return
	await _ticks(10)
	await _test_pool()
	await _test_explosions_and_trails()
	await _test_impact_dust()
	await _test_tank_gun()
	await _test_dust_trails()
	_test_weather()
	await _test_fog_banks()
	await _test_fog_sight()
	await _test_switches()
	FogBanks.seed_value = 0
	FogBanks.start_level = -1.0
	FogBanks.enabled = false
	_finish()


func _pool() -> FxPool:
	return FxPool.pool_for(map)


func _bursts(kind: int) -> int:
	var pool := _pool()
	return int(pool.bursts[kind]) if pool else -1


func _test_pool() -> void:
	print("\n-- The pool: a fixed ring of emitters per kind, far bursts skipped")
	var pool := _pool()
	_check(pool != null and pool.is_in_group(FxPool.GROUP), "one pool for the map, found through its group")
	_check(FxPool.pool_for(map) == pool, "asking again gives the same pool")
	await _ticks(1)
	var before := pool.get_child_count()
	for i in range(20):
		FxPool.explosion(map, RANGE_POS + Vector3(i * 3.0, 0, 0), 6.0)
	await _ticks(1)
	_check(pool.get_child_count() == before, "20 explosions add no nodes (%d before, %d after)" % [before, pool.get_child_count()])
	_check(_bursts(FxPool.Kind.EXPLOSION_SMOKE) == 20 and _bursts(FxPool.Kind.EXPLOSION_DUST) == 20,
			"each made a smoke column and a dust ring")
	var smoke := pool.get_node("EXPLOSION_SMOKE_0") as GPUParticles3D
	_check(smoke != null and smoke.one_shot and not smoke.local_coords, "a burst is one-shot, in world space")
	_check(smoke.emitting, "the reused slot is emitting")
	var cam := map.get_viewport().get_camera_3d()
	if cam == null:
		_fail("no camera in test_desert")
		return
	var culled := pool.culled
	var far := cam.global_position + Vector3(0, 0, -FxPool.MAX_DISTANCE[FxPool.Kind.IMPACT_DUST] - 50.0)
	_check(not pool.burst(FxPool.Kind.IMPACT_DUST, far), "impact dust past %d m from the camera is skipped" % int(FxPool.MAX_DISTANCE[FxPool.Kind.IMPACT_DUST]))
	_check(pool.culled == culled + 1, "and counted")


func _test_explosions_and_trails() -> void:
	print("\n-- Rockets: a smoke trail in flight, left behind on impact; an explosion; bombs trail nothing")
	var pool := _pool()
	var smoke_before := _bursts(FxPool.Kind.EXPLOSION_SMOKE)
	var rocket := (load(ROCKET_SCENE) as PackedScene).instantiate() as RocketProjectile
	map.add_child(rocket)
	rocket.global_position = RANGE_POS + Vector3(0, 6, 0)
	rocket.launch(Vector3(0, -0.3, -1))
	var trail := rocket.get_node_or_null("SmokeTrail") as GPUParticles3D
	_check(trail != null and trail.emitting and not trail.local_coords, "the rocket trails smoke in world space")
	_check(pool.trails_live == 1, "one live trail")
	var rocket_id := rocket.get_instance_id()
	await _wait_until(func() -> bool: return not is_instance_id_valid(rocket_id), 3.0)
	_check(not is_instance_id_valid(rocket_id), "the rocket hit the ground")
	_check(is_instance_valid(trail) and trail.get_parent() == pool and not trail.emitting,
			"its trail stays behind, under the pool, no longer emitting")
	_check(_bursts(FxPool.Kind.EXPLOSION_SMOKE) == smoke_before + 1, "the hit made an explosion")
	await _seconds(FxPool.TRAIL_LIFETIME + 0.5)
	_check(not is_instance_valid(trail) and pool.trails_live == 0, "the trail is freed once its smoke has faded")
	var bomb := (load(ROCKET_SCENE) as PackedScene).instantiate() as RocketProjectile
	map.add_child(bomb)
	bomb.speed = 0.0
	bomb.gravity_drop = 9.8
	bomb.global_position = RANGE_POS + Vector3(20, 30, 0)
	bomb.launch(Vector3.DOWN)
	_check(bomb.get_node_or_null("SmokeTrail") == null, "a dropped bomb trails no smoke")
	var bomb_id := bomb.get_instance_id()
	await _wait_until(func() -> bool: return not is_instance_id_valid(bomb_id), 4.0)
	_check(_bursts(FxPool.Kind.EXPLOSION_SMOKE) == smoke_before + 2, "but explodes with smoke")


func _test_impact_dust() -> void:
	print("\n-- Rounds: dust off sand and walls, none off soldiers or metal")
	var ground := _find("Ground")
	var near := map.get_viewport().get_camera_3d().global_position * Vector3(1, 0, 1) + Vector3(0, 0, -20)
	var before := _bursts(FxPool.Kind.IMPACT_DUST)
	FxPool.impact(map, near, Vector3.UP, ground)
	_check(_bursts(FxPool.Kind.IMPACT_DUST) == before + 1, "a round into the ground raises dust")
	var soldier := _make_contester(Teams.OPFOR, RANGE_POS + Vector3(5, 0, 0))
	FxPool.impact(map, near, Vector3.UP, soldier)
	var tank := _find("Tank")
	FxPool.impact(map, near, Vector3.UP, tank)
	_check(_bursts(FxPool.Kind.IMPACT_DUST) == before + 1, "none off a soldier or a tank")
	soldier.queue_free()
	# The rifle: a person shoots the sand in front of them
	var player := _find("Player") as PlayerController
	player.input_enabled = true
	player.spawn_at(Transform3D(Basis(), RANGE_POS + Vector3(0, 1.0, 30)), Teams.USMC, 0)
	await _ticks(30)
	player.camera_pivot.rotation.x = deg_to_rad(-30.0)
	await _ticks(2)
	var rifle_before := _bursts(FxPool.Kind.IMPACT_DUST)
	Input.action_press(&"fire")
	await _seconds(0.5)
	Input.action_release(&"fire")
	_check(_bursts(FxPool.Kind.IMPACT_DUST) > rifle_before, "rifle rounds into the sand raise dust (%d puffs)" % (_bursts(FxPool.Kind.IMPACT_DUST) - rifle_before))
	player.camera_pivot.rotation.x = 0.0
	_teleport(player, Vector3(0, 1.5, 20))
	await _ticks(2)


func _test_tank_gun() -> void:
	print("\n-- The tank gun: muzzle smoke and a smoke column where the shell lands")
	var tank := _find("Tank") as TankController
	var muzzle_before := _bursts(FxPool.Kind.MUZZLE_SMOKE)
	var smoke_before := _bursts(FxPool.Kind.EXPLOSION_SMOKE)
	tank.barrel_pivot.rotation.x = deg_to_rad(-5.0)
	await _ticks(2)
	_check(tank.fire_cannon(), "the tank fires")
	await _ticks(2)
	_check(_bursts(FxPool.Kind.MUZZLE_SMOKE) == muzzle_before + 1, "muzzle smoke")
	_check(_bursts(FxPool.Kind.EXPLOSION_SMOKE) == smoke_before + 1, "and smoke where it hit")
	tank.barrel_pivot.rotation.x = 0.0


func _test_dust_trails() -> void:
	print("\n-- Vehicles raise dust behind them only while moving on the ground")
	var tank := _find("Tank") as TankController
	var trail := tank.get_node_or_null("DustTrail") as DustTrail
	_check(trail != null and trail.emitters.size() == 2, "the tank has a dust emitter behind each track")
	await _ticks(10)
	trail.update_now()
	_check(not trail.active, "standing still: no dust")
	for i in range(30):
		tank.linear_velocity = -tank.global_transform.basis.z * 8.0
		await _ticks(1)
	trail.update_now()
	_check(trail.active and trail.emitters[0].emitting, "driving at %.1f m/s: dust" % tank.forward_speed())
	_check(trail.emitters[0].amount_ratio > 0.15, "more dust the faster it goes (%.2f)" % trail.emitters[0].amount_ratio)
	tank.linear_velocity = Vector3.ZERO
	await _seconds(1.0)
	trail.update_now()
	_check(not trail.active, "stopped: the dust stops")
	var humvee := _find("Humvee") as HumveeController
	var htrail := humvee.get_node_or_null("DustTrail") as DustTrail if humvee else null
	_check(htrail != null and htrail.emitters.size() == 2, "the utility vehicle has dust at its two rear wheels")
	var apc := _find("APC")
	var atrail := apc.get_node_or_null("DustTrail") as DustTrail if apc else null
	_check(atrail != null and atrail.emitters.size() == 2, "the APC has dust at its rear wheels")
	# In the air: the tank lifted off the ground raises no dust however fast it goes
	tank.global_position += Vector3(0, 30, 0)
	tank.linear_velocity = Vector3(0, 0, -10)
	await _ticks(3)
	trail.update_now()
	_check(not trail.active, "off the ground at speed: no dust")
	await _seconds(4.0)


func _test_weather() -> void:
	print("\n-- The fog weather over an hour: banks come and go, drift downwind, at most five")
	var w := FogWeather.new(7, 0.0)
	w.centre = Vector3(0, 0, -190)
	w.spread = 520.0
	var fog_over_centre := 0
	var most := 0
	var levels := PackedFloat32Array()
	var seen_full := false
	var drift_ok := true
	var last_pos := {}
	var times_clear := 0
	for i in range(360):  # 10 s steps
		w.advance(10.0)
		most = maxi(most, w.banks.size())
		levels.append(w.level)
		if w.banks.is_empty():
			times_clear += 1
		if w.fog_at(w.centre) > 0.05:
			fog_over_centre += 1
		for b: FogWeather.Bank in w.banks:
			if last_pos.has(b.id) and b.position.x <= float(last_pos[b.id]):
				drift_ok = false
			last_pos[b.id] = b.position.x
			if b.strength() >= 1.0:
				seen_full = true
	var lo := 1.0
	var hi := 0.0
	for l: float in levels:
		lo = minf(lo, l)
		hi = maxf(hi, l)
	_check(hi - lo > 0.3, "the level changes over the hour (%.2f to %.2f)" % [lo, hi])
	_check(w.banks_made >= 3, "banks form (%d in the hour)" % w.banks_made)
	_check(most <= FogWeather.MAX_BANKS, "never more than %d at once (%d)" % [FogWeather.MAX_BANKS, most])
	_check(times_clear > 0, "and there are clear spells (%d of 360 samples)" % times_clear)
	_check(drift_ok, "every bank drifts downwind (east, +X)")
	_check(seen_full, "banks reach full strength")
	_check(fog_over_centre >= 36, "the battlefield itself is in fog for a good part of the hour (%d of 360 samples)" % fog_over_centre)
	# A match's first fog: foggy from the start, the first bank over the centre within minutes
	var first := FogWeather.new(23)
	first.centre = Vector3(0, 0, -190)
	_check(first.target >= 0.35, "a match starts with fog coming (target %.2f)" % first.target)
	var arrived := -1.0
	for i in range(30):
		first.advance(10.0)
		if arrived < 0.0 and first.fog_at(first.centre) > 0.05:
			arrived = (i + 1) * 10.0
	_check(arrived > 0.0 and arrived <= 180.0, "and the first bank is over the battlefield within 3 minutes (%.0f s)" % arrived)
	# One bank's life: it forms upwind, fades in, holds, fades out and is gone
	var one := FogWeather.new(11, 1.0)
	one.centre = Vector3(100, 0, -50)
	one.advance(1.0)
	_check(one.banks.size() == 1, "thick weather starts a bank at once")
	var b := one.banks[0]
	_check(b.position.x < one.centre.x - FogWeather.UPWIND_MIN + 10.0, "upwind (west) of the battlefield (x %.0f)" % b.position.x)
	_check(b.strength() < 0.1, "fading in at first (%.2f)" % b.strength())
	one.advance(FogWeather.FADE_IN)
	_check(is_equal_approx(b.strength(), 1.0), "full after a minute")
	_check(b.depth_at(b.position) > 0.99 and b.depth_at(b.position + Vector3(b.size.x, 0, 0)) == 0.0,
			"thickest at its centre, nothing outside it")
	one.advance(b.hold + FogWeather.FADE_OUT + 1.0)
	_check(not one.banks.has(b), "gone after its hold and fade-out")
	var clear := FogWeather.new(5, 0.0)
	clear.target = 0.0
	clear.advance(30.0)
	_check(clear.banks.is_empty() and clear.wanted_banks() == 0, "a clear level makes no banks")


func _test_fog_banks() -> void:
	print("\n-- The map's fog banks: volumes for the weather, a copied Environment, thicker inside")
	var fog := map.get_node_or_null("FogBanks") as FogBanks
	_check(fog != null, "test_desert has fog banks")
	if fog == null:
		return
	var we := map.get_node("WorldEnvironment") as WorldEnvironment
	fog.sync()
	_check(we.environment == fog.environment and fog.environment.volumetric_fog_enabled == not fog.weather.banks.is_empty(),
			"the map uses its own copy, with volumetric fog on while there are banks")
	var fresh := (load(TEST_DESERT) as PackedScene).instantiate()
	var original := (fresh.get_node("WorldEnvironment") as WorldEnvironment).environment
	_check(original != fog.environment and not original.volumetric_fog_enabled, "the scene's Environment is untouched")
	fresh.free()
	_check(fog.weather.level > 0.9, "a fixed start (level %.2f)" % fog.weather.level)
	fog.weather.advance(5.0)
	fog.sync()
	_check(fog.weather.banks.size() > 0 and fog.volumes.size() == fog.weather.banks.size(),
			"one fog volume per bank (%d banks, %d volumes)" % [fog.weather.banks.size(), fog.volumes.size()])
	var b := fog.weather.banks[0]
	var v := fog.volumes[b.id] as FogVolume
	_check(v.position.is_equal_approx(b.position) and v.size == b.size, "at the bank's place and size")
	var thin := (v.material as FogMaterial).density
	fog.weather.advance(30.0)
	fog.sync()
	_check((v.material as FogMaterial).density > thin, "thickening as it fades in")
	_check(RenderBudget.environment_ok(fog.environment) and fog.environment.fog_depth_end < fog.base_fog_end - 100.0,
			"the haze closes in as fog comes in (ends at %.0f m, %.0f m clear)" % [fog.environment.fog_depth_end, fog.base_fog_end])
	var cam := map.get_viewport().get_camera_3d()
	var outside := fog.environment.fog_depth_end
	var cam_pos := cam.global_position
	cam.global_position = b.position
	fog.sync()
	_check(fog.camera_fog > 0.3 and fog.environment.fog_depth_end < outside - 100.0,
			"with the camera in the bank the fog closes in (%.2f deep, haze ends at %.0f m)" % [fog.camera_fog, fog.environment.fog_depth_end])
	cam.global_position = cam_pos
	fog.sync()
	# A pilot's own copy of the Environment follows the weather, its haze pushed out
	RenderBudget.apply_view(cam, true)
	var air := cam.environment
	fog.weather.advance(30.0)
	fog.sync()
	var stretch := RenderBudget.AIR_VIEW_DISTANCE / RenderBudget.VIEW_DISTANCE
	_check(air != null and air != fog.environment and air.volumetric_fog_enabled == fog.environment.volumetric_fog_enabled
			and is_equal_approx(air.fog_depth_end, fog.environment.fog_depth_end * stretch),
			"a pilot's view follows the fog (haze to %.0f m, volumetric %s)" % [air.fog_depth_end if air else 0.0, str(air.volumetric_fog_enabled if air else false)])
	RenderBudget.apply_view(cam, false)
	fog.weather.banks.clear()
	fog.sync()
	await _ticks(2)
	_check(fog.volumes.is_empty() and fog.get_child_count() == 0, "a bank that is gone loses its volume")
	_check(not fog.environment.volumetric_fog_enabled, "and with no banks volumetric fog is off (it costs every frame)")


func _test_fog_sight() -> void:
	print("\n-- Bots can't see through a fog bank")
	var fog := map.get_node_or_null("FogBanks") as FogBanks
	if fog == null:
		_fail("no fog banks")
		return
	fog.weather.banks.clear()
	fog.weather.level = 0.0
	fog.weather.target = 0.0
	var bot := (load("res://scenes/infantry/player.tscn") as PackedScene).instantiate() as PlayerController
	bot.is_bot = true
	bot.name = "FogBot"
	bot.team = Teams.USMC
	map.add_child(bot)
	await _ticks(2)
	bot.spawn_at(Transform3D(Basis(), RANGE_POS + Vector3(0, 1.0, 0)), Teams.USMC, 0)
	await _ticks(5)
	var brain := bot.get_brain()
	var eye := bot.camera.global_position
	var far := RANGE_POS + Vector3(0, 1.6, -200)
	var close := RANGE_POS + Vector3(0, 1.6, -25)
	var side := RANGE_POS + Vector3(200, 1.6, 0)
	_check(brain.has_line_of_sight(far) and not FogBanks.blocks_sight(bot, eye, far), "clear weather: the bot sees 200 m")
	var bank := FogWeather.Bank.new()
	bank.position = RANGE_POS + Vector3(0, 10, -110)
	bank.size = Vector3(220, 60, 220)
	bank.density = 1.0
	bank.hold = 1000.0
	bank.age = FogWeather.FADE_IN
	bank.id = 9999
	fog.weather.banks.append(bank)
	_check(fog.weather.fog_along(eye, far) > FogBanks.SIGHT_FOG_METRES,
			"a bank in between: %.0f m of fog on the line" % fog.weather.fog_along(eye, far))
	_check(not brain.has_line_of_sight(far), "the bot can't see through it")
	_check(FogBanks.blocks_sight(_find("Tank"), eye, far), "nor can a vehicle crew (the same check)")
	_check(brain.has_line_of_sight(close), "it still sees 25 m into the thin edge (%.0f m of fog)" % fog.weather.fog_along(eye, close))
	_check(brain.has_line_of_sight(side), "and sideways, out of the bank")
	fog.weather.banks.clear()
	_check(brain.has_line_of_sight(far), "the bank gone, it sees again")
	FogBanks.enabled = false
	fog.weather.banks.append(bank)
	_check(not FogBanks.blocks_sight(bot, eye, far), "fog switched off: no effect on sight")
	FogBanks.enabled = true
	fog.weather.banks.clear()
	bot.queue_free()
	await _ticks(2)
	_check_fog_along_matches_full_walk()


## fog_along() samples only where the line is inside a bank; on random long lines through a
## foggy hour it must add up the same fog as a walk of every sample, and be quicker.
func _check_fog_along_matches_full_walk() -> void:
	var w := FogWeather.new(7, 1.0)
	w.spread = 900.0
	w.advance(400.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var worst := 0.0
	var fast_us := 0
	var full_us := 0
	for k in range(300):
		var a := Vector3(rng.randf_range(-1000, 1000), rng.randf_range(2.0, 40.0), rng.randf_range(-1000, 1000))
		var b := a + Vector3(rng.randf_range(-1500, 1500), rng.randf_range(-20.0, 20.0), rng.randf_range(-1500, 1500))
		var t0 := Time.get_ticks_usec()
		var fast := w.fog_along(a, b)
		var t1 := Time.get_ticks_usec()
		var steps := maxi(1, ceili(a.distance_to(b) / FogWeather.SIGHT_SAMPLE))
		var full := 0.0
		for i in range(steps):
			full += w.fog_at(a.lerp(b, (i + 0.5) / steps)) * a.distance_to(b) / steps
		full_us += Time.get_ticks_usec() - t1
		fast_us += t1 - t0
		worst = maxf(worst, absf(fast - full))
	_check(w.banks.size() > 0 and worst < 0.01,
			"fog_along matches a walk of every sample on 300 long lines (%d banks, worst %.4f m)" % [w.banks.size(), worst])
	print("  info  fog_along %d us, full walk %d us for 300 lines" % [fast_us, full_us])


func _test_switches() -> void:
	print("\n-- The kill-switches")
	FxPool.enabled = false
	FogBanks.enabled = false
	var pool := _pool()
	_check(pool == null, "effects off: no pool")
	FxPool.explosion(map, RANGE_POS, 6.0)
	var rocket := (load(ROCKET_SCENE) as PackedScene).instantiate() as RocketProjectile
	map.add_child(rocket)
	rocket.global_position = RANGE_POS + Vector3(0, 6, 0)
	rocket.launch(Vector3(0, 0, -1))
	_check(rocket.get_node_or_null("SmokeTrail") == null, "no rocket trail")
	rocket.queue_free()
	_check(FogBanks.attach(map as Node3D) == null, "fog off: no fog banks")
	FxPool.enabled = true
	FogBanks.enabled = true
	await _ticks(1)
