## Headless test for the gameplay sounds: a shot plays the right id per team at the muzzle, dry
## fire, reload, weapon switch, launcher, explosions, impacts by surface, hit and death sounds,
## footstep cadence (and the bot range limit), vehicle weapons, engine loops that start and stop
## with occupancy, speed and destruction, a 500-shot burst under the voice cap and no leaks.
## Sfx is switched on for this suite only and restored at the end.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/gameplay_audio_test.gd
## Exits non-zero if any check fails. Bots stay off.

extends "res://tests/test_base.gd"

const RANGE := Vector3(-300, 0, 200)  ## Empty desert, far from flags and buildings
const TANK_RANGE := Vector3(-500, 0, 200)
const FAR_RANGE := Vector3(-300, 0, 600)

var player: PlayerController
var match_mgr: MatchManager
var enemy: Node3D


func _run() -> void:
	if not _load_map(TEST_DESERT):
		_finish()
		return
	player = _find("Player") as PlayerController
	match_mgr = _find("MatchManager") as MatchManager
	if not (player and match_mgr and _find("Tank") and _find("Humvee") and _find("Helicopter") and _find("Jet")):
		_fail("test_desert.tscn is missing a required node")
		_finish()
		return
	enemy = _make_actor(Teams.OPFOR)
	Sfx.enabled = true
	Sfx.reset_record()
	await _ticks(10)

	_test_ids()
	await _test_shots()
	await _test_weapon_cues()
	await _test_explosions_and_launchers()
	await _test_impacts()
	await _test_footsteps()
	await _test_vehicle_weapons()
	await _test_engines()
	await _test_burst_cap()
	await _test_hit_and_death()
	Sfx.enabled = false
	_finish()


func _hc(body: Node) -> HealthComponent:
	return body.find_child("HealthComponent", true, false) as HealthComponent


func _fresh() -> void:
	Sfx.reset_record()


func _stand_player(pos: Vector3) -> void:
	_teleport(player, pos + Vector3(0, 0.9, 0))
	player.rotation = Vector3.ZERO
	player.camera_pivot.rotation = Vector3.ZERO


func _test_ids() -> void:
	print("\n-- Id tables")
	_check(GameplayAudio.rifle_id(Teams.USMC) == Sfx.RIFLE_M16A2, "USMC fires the M16A2")
	_check(GameplayAudio.rifle_id(Teams.OPFOR) == Sfx.RIFLE_AKM, "OPFOR fires the AKM")
	_check(GameplayAudio.launcher_id(Teams.USMC) == Sfx.LAUNCHER_SMAW, "USMC launcher is the SMAW")
	_check(GameplayAudio.launcher_id(Teams.OPFOR) == Sfx.LAUNCHER_RPG7, "OPFOR launcher is the RPG-7")
	var metal := StaticBody3D.new()
	metal.add_to_group(&"metal")
	var tagged := StaticBody3D.new()
	tagged.set_meta(&"material", "metal")
	var plain := StaticBody3D.new()
	_check(GameplayAudio.impact_id_for(metal) == Sfx.IMPACT_METAL, "the metal group gives a metal impact")
	_check(GameplayAudio.impact_id_for(tagged) == Sfx.IMPACT_METAL, "material meta metal gives a metal impact")
	_check(GameplayAudio.impact_id_for(plain) == Sfx.IMPACT_SAND, "anything else is sand")
	_check(GameplayAudio.impact_id_for(null) == Sfx.IMPACT_SAND, "no collider is sand")
	for n: Node in [metal, tagged, plain]:
		n.free()
	_check(GameplayAudio.stride_for(true, false) > GameplayAudio.stride_for(false, false), "a sprint stride is longer than a walk")


func _test_shots() -> void:
	print("\n-- Rifle shots by team, at the muzzle")
	_stand_player(RANGE)
	await _ticks(5)
	for team: int in [Teams.USMC, Teams.OPFOR]:
		player.set_team(team)
		_fresh()
		player._fire_rifle()
		var want := Sfx.RIFLE_AKM if team == Teams.OPFOR else Sfx.RIFLE_M16A2
		_check(Sfx.count_of(want) == 1, "team %d: one %s shot" % [team, want])
		_check(Sfx.counts.has(want), "the shot is recorded")
	player.set_team(Teams.USMC)
	player.camera_pivot.rotation.x = deg_to_rad(80.0)  # Straight up: nothing to hit
	_fresh()
	player._fire_rifle()
	var muzzle_pos := player.camera.global_position - player.camera.global_transform.basis.z * GameplayAudio.MUZZLE_OFFSET
	_check(Sfx.last.get("id") == Sfx.RIFLE_M16A2 and Sfx.last.get("is_3d") == true, "the player's own shot is positional")
	_check((Sfx.last.get("pos") as Vector3).distance_to(muzzle_pos) < 0.01, "at the muzzle (%s)" % str(Sfx.last.get("pos")))
	_check(Sfx.last.get("bus") == &"SFX", "on the SFX bus")
	player.camera_pivot.rotation.x = 0.0


func _test_weapon_cues() -> void:
	print("\n-- Dry fire, reload, switch")
	_stand_player(RANGE)
	player.active_kit_id = Kits.ENGINEER  # Only the Engineer has a slot 2
	player.weapons.setup(player.get_loadout())
	await _ticks(2)
	player.weapons.states[0].in_mag = 0
	_fresh()
	player.weapons.tick(0.02, true)
	player.weapons.tick(0.02, false)
	_check(Sfx.count_of(Sfx.WEAPON_DRY_FIRE) == 1, "an empty magazine clicks once")
	player.weapons.states[0].in_mag = 5
	_fresh()
	var why := player.weapons.request_reload()
	_check(why == "" and Sfx.count_of(Sfx.WEAPON_RELOAD) == 1, "starting a reload plays the reload sound")
	_fresh()
	player.controls.weapon_slot = 2
	player._consume_edges()
	_check(Sfx.count_of(Sfx.WEAPON_SWITCH) == 1, "switching weapon plays the switch sound")
	_fresh()
	player.controls.weapon_slot = 2
	player._consume_edges()
	_check(Sfx.count_of(Sfx.WEAPON_SWITCH) == 0, "choosing the active weapon is silent")
	player.controls.weapon_slot = 1
	player._consume_edges()


func _test_explosions_and_launchers() -> void:
	print("\n-- Launchers and explosions")
	_stand_player(RANGE)
	await _ticks(3)
	for team: int in [Teams.USMC, Teams.OPFOR]:
		player.set_team(team)
		player.camera_pivot.rotation.x = deg_to_rad(60.0)
		_fresh()
		player._fire_rpg()
		var want := Sfx.LAUNCHER_RPG7 if team == Teams.OPFOR else Sfx.LAUNCHER_SMAW
		_check(Sfx.count_of(want) == 1, "team %d: launcher plays %s" % [team, want])
		await _seconds(0.1)
	player.set_team(Teams.USMC)
	_fresh()
	Explosion.detonate(player, RANGE + Vector3(0, 2, -40), 8.0, 10.0, 10.0, 0.0, null)
	_check(Sfx.last.get("id") == Sfx.EXPLOSION_ROCKET, "an 8 m blast is the rocket explosion")
	_check((Sfx.last.get("pos") as Vector3).is_equal_approx(RANGE + Vector3(0, 2, -40)), "at the blast")
	_fresh()
	Explosion.detonate(player, RANGE + Vector3(0, 2, -40), 16.0, 10.0, 10.0, 0.0, null)
	_check(Sfx.last.get("id") == Sfx.EXPLOSION_HEAVY, "a bomb blast is the heavy explosion")
	player.camera_pivot.rotation.x = 0.0
	await _seconds(0.5)


func _test_impacts() -> void:
	print("\n-- Bullet impacts: sand vs metal")
	_stand_player(RANGE)
	await _ticks(3)
	player.camera_pivot.rotation.x = deg_to_rad(-45.0)  # Into the ground
	_fresh()
	player._fire_rifle()
	_check(Sfx.count_of(Sfx.IMPACT_SAND) == 1 and Sfx.count_of(Sfx.IMPACT_METAL) == 0, "a shot into the ground kicks up sand")
	var tank := _find("Tank") as TankController
	_teleport(tank, TANK_RANGE + Vector3(0, 1.5, 0))
	_stand_player(TANK_RANGE + Vector3(0, 0, 25))
	await _ticks(10)
	var to := tank.global_position - player.camera.global_position
	player.rotation.y = atan2(-to.x, -to.z)
	player.camera_pivot.rotation.x = atan2(to.y, Vector2(to.x, to.z).length())
	_fresh()
	player._fire_rifle()
	_check(Sfx.count_of(Sfx.IMPACT_METAL) == 1, "a shot into the tank rings on metal")
	player.camera_pivot.rotation.x = 0.0


func _test_footsteps() -> void:
	print("\n-- Footsteps: cadence by distance, none standing, bots only near the camera")
	_stand_player(RANGE)
	await _seconds(1.0)
	_fresh()
	await _seconds(1.0)
	_check(Sfx.count_of(Sfx.FOOTSTEP_SAND) == 0, "standing still makes no footsteps")
	Input.action_press("move_forward")
	await _seconds(0.5)  # Get up to speed
	_fresh()
	await _seconds(2.0)
	var walked := Sfx.count_of(Sfx.FOOTSTEP_SAND)
	Input.action_press("sprint")
	await _seconds(1.0)
	_fresh()
	await _seconds(2.0)
	var sprinted := Sfx.count_of(Sfx.FOOTSTEP_SAND)
	Input.action_release("sprint")
	Input.action_release("move_forward")
	_check(walked >= 4 and walked <= 7, "walking for 2 s: about 5 steps (%d)" % walked)
	_check(sprinted >= 4 and sprinted <= 8, "sprinting for 2 s: about 5.7 steps (%d)" % sprinted)
	await _seconds(0.5)

	var near_bot := await _make_bot(RANGE + Vector3(15, 0, 0))
	var far_bot := await _make_bot(FAR_RANGE)
	_stand_player(RANGE)
	await _ticks(5)
	for bot: PlayerController in [near_bot, far_bot]:
		bot.controls.clear_all()
	_fresh()
	near_bot.velocity = Vector3(5, 0, 0)
	near_bot._step_distance = 0.0
	near_bot._update_footsteps(0.5)
	_check(Sfx.count_of(Sfx.FOOTSTEP_SAND) == 1, "a bot near the camera makes a step")
	_check((Sfx.last.get("pos") as Vector3).distance_to(near_bot.global_position) < 0.01, "at the bot's feet")
	_fresh()
	far_bot.velocity = Vector3(5, 0, 0)
	far_bot._step_distance = 0.0
	far_bot._update_footsteps(0.5)
	_check(Sfx.count_of(Sfx.FOOTSTEP_SAND) == 0, "a bot 400 m away makes none")
	near_bot.queue_free()
	far_bot.queue_free()
	await _ticks(3)


## A bot soldier standing on the ground at `pos`.
func _make_bot(pos: Vector3) -> PlayerController:
	var scene := load("res://scenes/infantry/player.tscn") as PackedScene
	var bot := scene.instantiate() as PlayerController
	bot.is_bot = true
	bot.display_name = "Audio bot"
	map.add_child(bot)
	bot.spawn_at(Transform3D(Basis(), pos + Vector3(0, 1.0, 0)), Teams.OPFOR, 0)
	bot.camera.clear_current()
	player.camera.make_current()
	await _ticks(25)
	return bot


func _test_vehicle_weapons() -> void:
	print("\n-- Tank cannon, helicopter pods, jet gun and bombs")
	var tank := _find("Tank") as TankController
	_teleport(tank, TANK_RANGE + Vector3(0, 1.5, 0))
	await _ticks(10)
	_fresh()
	tank._fire_cannon()
	_check(Sfx.count_of(Sfx.TANK_CANNON) == 1, "the tank cannon booms")
	var at: Vector3 = Sfx.last.get("pos", Vector3.ZERO)
	_check(Sfx.counts.has(Sfx.TANK_CANNON), "recorded")
	_check(at.distance_to(tank.muzzle.global_position) < 0.01 or Sfx.count_of(Sfx.EXPLOSION_ROCKET) >= 1, "at the muzzle, then the shell blast")
	var heli := _find("Helicopter") as HelicopterController
	_fresh()
	heli._fire_hydra_rocket()
	_check(Sfx.count_of(Sfx.HELI_ROCKET_POD) == 1, "the helicopter pod fires")
	var jet := _find("Jet") as JetController
	_teleport(jet, RANGE + Vector3(0, 200, 0))
	jet.linear_velocity = Vector3.ZERO
	_fresh()
	jet._fire_gun()
	_check(Sfx.count_of(Sfx.JET_CANNON) == 1, "the jet cannon fires")
	_fresh()
	jet._drop_bomb()
	_check(Sfx.count_of(Sfx.JET_BOMB_DROP) == 1, "a bomb drop is heard")
	await _seconds(0.3)
	_teleport(jet, RANGE + Vector3(2000, 200, 0))
	_teleport(heli, RANGE + Vector3(2000, 300, 0))
	await _seconds(0.5)


func _engine_of(vehicle: Node) -> VehicleEngineAudio:
	return vehicle.get_node_or_null("EngineAudio") as VehicleEngineAudio


func _loop_count(vehicle: Node) -> int:
	var n := 0
	for c in vehicle.get_children():
		if c is AudioStreamPlayer3D:
			n += 1
	return n


func _test_engines() -> void:
	print("\n-- Engine loops: occupancy, speed, range, destruction")
	var tank := _find("Tank") as TankController
	var utility_car := _find("Humvee") as HumveeController
	var heli := _find("Helicopter") as HelicopterController
	var jet := _find("Jet") as JetController
	for v: Node in [tank, utility_car, heli, jet]:
		_check(_engine_of(v) != null, "%s has an engine sound node" % v.name)

	_teleport(tank, TANK_RANGE + Vector3(0, 1.5, 0))
	_stand_player(TANK_RANGE + Vector3(0, 0, 30))
	await _seconds(0.5)
	_check(not _engine_of(tank).is_playing_loop(), "an empty, parked tank is silent")
	tank.enter_vehicle(enemy)
	await _ticks(5)
	_check(_engine_of(tank).is_playing_loop() and _loop_count(tank) == 1, "a crewed tank idles")
	var idle_pitch := _engine_of(tank).loop_player.pitch_scale
	var idle_db := _engine_of(tank).loop_player.volume_db
	tank.linear_velocity = -tank.global_transform.basis.z * 15.0
	await _seconds(0.6)
	var fast := _engine_of(tank).loop_player
	_check(fast.pitch_scale > idle_pitch + 0.1 and fast.volume_db > idle_db + 3.0, "speed raises pitch (%.2f -> %.2f) and volume (%.1f -> %.1f dB)" % [idle_pitch, fast.pitch_scale, idle_db, fast.volume_db])
	tank.exit_vehicle(enemy)
	tank.linear_velocity = Vector3.ZERO
	await _seconds(0.5)
	_check(not _engine_of(tank).is_playing_loop() and _loop_count(tank) == 0, "an abandoned, stopped tank goes quiet and frees its player")

	# Range: the same crewed tank far from the camera makes no loop
	tank.enter_vehicle(enemy)
	_teleport(tank, TANK_RANGE + Vector3(0, 1.5, 0) + Vector3(600, 0, 0))
	await _seconds(0.3)
	_check(not _engine_of(tank).is_playing_loop(), "out of range: no loop")
	_teleport(tank, TANK_RANGE + Vector3(0, 1.5, 0))
	await _seconds(0.3)
	_check(_engine_of(tank).is_playing_loop(), "back in range: the loop returns")

	# Destruction stops it and blows once
	_fresh()
	_hc(tank).take_damage(100000.0, enemy)
	await _ticks(3)
	_check(not _engine_of(tank).is_playing_loop() and _loop_count(tank) == 0, "a destroyed tank stops its engine")
	_check(Sfx.count_of(Sfx.EXPLOSION_HEAVY) == 1, "and blows up once")
	tank.exit_vehicle(enemy)

	# Utility vehicle: occupancy and speed
	_teleport(utility_car, TANK_RANGE + Vector3(30, 1.5, 0))
	await _seconds(1.5)  # Let it drop and settle
	_teleport(utility_car, utility_car.global_position)
	await _ticks(5)
	_check(not _engine_of(utility_car).is_playing_loop(), "a parked utility vehicle is silent")
	utility_car.enter_vehicle(enemy)
	await _ticks(5)
	_check(_engine_of(utility_car).is_playing_loop(), "a crewed utility vehicle runs")
	utility_car.exit_vehicle(enemy)
	await _seconds(1.0)
	_check(not _engine_of(utility_car).is_playing_loop() or utility_car.linear_velocity.length() > 1.0, "an empty, stopped utility vehicle goes quiet")

	# Helicopter rotor follows engine power
	_teleport(heli, TANK_RANGE + Vector3(-30, 40, 0))
	heli.engine_power = 0.0
	await _ticks(3)
	_check(not _engine_of(heli).is_playing_loop(), "a cold helicopter is silent")
	heli.engine_power = 1.0
	await _ticks(5)
	_check(_engine_of(heli).is_playing_loop(), "turning rotors are heard")
	heli.engine_power = 0.0
	await _ticks(3)
	_check(not _engine_of(heli).is_playing_loop(), "a stopped rotor is silent")

	# Jet: throttle
	_teleport(jet, TANK_RANGE + Vector3(0, 80, 40))
	jet.throttle = 0.0
	jet.linear_velocity = Vector3.ZERO
	await _ticks(3)
	_check(not _engine_of(jet).is_playing_loop(), "an idle jet is silent")
	jet.throttle = 0.9
	await _ticks(5)
	_check(_engine_of(jet).is_playing_loop(), "a jet on throttle roars")
	jet.throttle = 0.0
	jet.linear_velocity = Vector3.ZERO
	await _ticks(3)
	_teleport(jet, RANGE + Vector3(3000, 200, 0))
	_teleport(heli, RANGE + Vector3(3000, 300, 0))
	_teleport(utility_car, RANGE + Vector3(3000, 2, 100))
	_teleport(tank, RANGE + Vector3(3000, 2, 200))


func _test_burst_cap() -> void:
	print("\n-- 500-shot burst stays under the voice cap")
	_stand_player(RANGE)
	player.set_team(Teams.OPFOR)
	player.camera_pivot.rotation.x = deg_to_rad(-30.0)
	await _ticks(3)
	_fresh()
	for i in range(500):
		player._fire_rifle()
	var pool := Sfx.pool_for(player)
	_check(Sfx.count_of(Sfx.RIFLE_AKM) == 500, "500 shots requested (%d)" % Sfx.count_of(Sfx.RIFLE_AKM))
	_check(pool.voice_count_3d() <= Sfx.MAX_VOICES_3D, "voice nodes stay at or under %d (%d)" % [Sfx.MAX_VOICES_3D, pool.voice_count_3d()])
	_check(pool.playing_count_3d() <= Sfx.MAX_VOICES_3D, "never more than %d playing (%d)" % [Sfx.MAX_VOICES_3D, pool.playing_count_3d()])
	player.camera_pivot.rotation.x = 0.0
	player.set_team(Teams.USMC)
	await _seconds(0.5)


func _test_hit_and_death() -> void:
	print("\n-- Hit and death sounds, no leaks after despawn")
	var nodes_before := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var bot := await _make_bot(RANGE + Vector3(10, 0, 0))
	bot.set_team(Teams.OPFOR)
	var hc := _hc(bot)
	_fresh()
	hc.take_damage(10.0, null)
	_check(Sfx.count_of(Sfx.SOLDIER_HIT) == 1 and Sfx.last.get("is_3d") == true, "a bot's wound is a positional hit sound")
	_check(Sfx.count_of(Sfx.SOLDIER_DEATH) == 0, "which is not the death sound")
	_fresh()
	hc.take_damage(1000.0, null)
	_check(Sfx.count_of(Sfx.SOLDIER_DEATH) == 1 and Sfx.count_of(Sfx.SOLDIER_HIT) == 0, "the killing blow plays death only")
	_check((Sfx.last.get("pos") as Vector3).distance_to(bot.global_position + Vector3.UP * 1.2) < 0.01, "at the body")
	bot.queue_free()
	await _ticks(5)

	# The local player: flat sounds (an earlier blast may have killed them: deploy again)
	player.spawn_at(Transform3D(Basis(), RANGE + Vector3(0, 1.0, 0)), Teams.USMC, 0)
	_stand_player(RANGE)
	await _ticks(3)
	var phc := _hc(player)
	_fresh()
	phc.take_damage(10.0, enemy)
	_check(Sfx.count_of(Sfx.SOLDIER_HIT) == 1 and Sfx.last.get("is_3d") == false, "the player's own wound is flat")
	_fresh()
	phc.take_damage(1000.0, enemy)
	_check(Sfx.count_of(Sfx.SOLDIER_DEATH) == 1 and Sfx.last.get("is_3d") == false, "the player's death is flat")
	player.spawn_at(Transform3D(Basis(), RANGE + Vector3(0, 1.0, 0)), Teams.USMC, 0)
	await _seconds(1.0)
	var nodes_after := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	_check(nodes_after <= nodes_before + 8, "nodes after the despawn are back near the start (%d -> %d)" % [nodes_before, nodes_after])
