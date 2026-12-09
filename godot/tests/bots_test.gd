## Headless test for BotBrain: a bot built on the player scene hunts an enemy at once, steers
## round a wall, gets itself unstuck, fires only with line of sight, aims badly at range and
## well up close, reloads, heads for a flag with nobody to fight, and never takes the camera or
## the HUD. Uses test_desert and no director: bots and targets are placed by hand, the
## brain's rng is seeded, and the waits are short.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/bots_test.gd
## Exits non-zero if any check fails. Helpers live in test_base.gd.

extends "res://tests/test_base.gd"

const PLAYER_SCENE := "res://scenes/infantry/player.tscn"
const FIELD := Vector3(-300.0, 0.0, 200.0)  ## Empty desert, far from flags and buildings
const BIG_HEALTH: float = 100000.0

var player: PlayerController
var mm: MatchManager
var hud: GameHUD
var cam_before: Camera3D
var local_before: Object


func _run() -> void:
	if not _load_map(TEST_DESERT):
		_finish()
		return
	player = _find("Player") as PlayerController
	mm = _find("MatchManager") as MatchManager
	hud = _find("GameHUD") as GameHUD
	if not (player and mm):
		_fail("test_desert.tscn is missing the Player or MatchManager")
		_finish()
		return
	await _ticks(10)
	player.despawn()  # The human is out of play: bots must not hunt a dead or waiting soldier
	cam_before = root.get_viewport().get_camera_3d()
	local_before = hud.local_player if hud else null

	_test_aim_maths()
	await _test_closes_distance()
	await _test_steers_round_wall()
	await _test_unsticks()
	await _test_line_of_sight()
	await _test_burst_rifle()
	await _test_aim_live()
	await _test_reload()
	await _test_patrol()
	await _test_reset()
	_test_isolation()
	_finish()


# --- Aim maths ---

func _test_aim_maths() -> void:
	print("\n-- Aim error")
	var cone := 3.5
	var near := BotBrain.hit_chance(8.0, cone)
	var far := BotBrain.hit_chance(120.0, cone)
	var ten := BotBrain.hit_chance(10.0, cone)
	_check(far < 0.05, "hit_chance at 120 m is under 5%% (%.4f)" % far)
	_check(near > 10.0 * far, "hit_chance at 8 m is far above 120 m (%.3f vs %.4f)" % [near, far])
	_check(ten > 0.15 and ten < 0.6, "hit_chance at 10 m is real but not certain (%.3f)" % ten)
	_check(BotBrain.hit_chance(3.0, cone) == 1.0, "point-blank is always a hit")
	_check(BotBrain.hit_chance(200.0, cone) < BotBrain.hit_chance(100.0, cone), "hit_chance falls with range")
	_check(BotBrain.new().aim_cone_deg == cone, "the brain's default cone is the one tuned here (%.1f)" % BotBrain.new().aim_cone_deg)

	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var inside_near := 0
	var inside_far := 0
	var unit_ok := true
	var within_cone := true
	for i in range(200):
		var d := BotBrain.aim_offset(rng, cone)
		unit_ok = unit_ok and absf(d.length() - 1.0) < 0.0001 and d.z < 0.0
		within_cone = within_cone and rad_to_deg(acos(-d.z)) <= cone + 0.0001
		if _lateral(d, 8.0) <= BotBrain.HIT_RADIUS:
			inside_near += 1
		if _lateral(d, 120.0) <= BotBrain.HIT_RADIUS:
			inside_far += 1
	_check(unit_ok, "aim_offset returns unit directions that point forward")
	_check(within_cone, "aim_offset stays inside the cone")
	_check(inside_near >= 5 * maxi(inside_far, 1), "sampled: far more shots land at 8 m than at 120 m (%d vs %d of 200)" % [inside_near, inside_far])
	_check(inside_far <= 4, "sampled: almost none land at 120 m (%d of 200)" % inside_far)
	var rng_a := RandomNumberGenerator.new()
	var rng_b := RandomNumberGenerator.new()
	rng_a.seed = 7
	rng_b.seed = 7
	_check(BotBrain.aim_offset(rng_a, cone) == BotBrain.aim_offset(rng_b, cone), "the same seed gives the same offset")


## How far from the aim point a shot along `dir` passes a target `range_m` ahead.
func _lateral(dir: Vector3, range_m: float) -> float:
	var hit := dir * (range_m / -dir.z)
	return Vector2(hit.x, hit.y).length()


# --- Behaviour ---

func _test_closes_distance() -> void:
	print("\n-- Hunting")
	var target := _make_target(FIELD + Vector3(0, 0, -40), true)
	var bot := await _new_bot(FIELD, PI, 1)  # Facing away: it has to turn
	var start := _flat(bot, target)
	_check(BotBrain.new().state == BotBrain.State.HUNT, "a new brain starts in HUNT")
	await _seconds(0.2)
	_check(bot._brain.target == target, "it picks the enemy at once (target set within 0.2 s)")
	await _seconds(5.8)
	var now := _flat(bot, target)
	# It shoots on the way in, and every shot fired on the move knocks it back (recoil), so it
	# closes a little slower than it walks
	_check(now < 0.6 * start, "it closes to under 60 %% of the distance in 6 s (%.1f m from %.1f m)" % [now, start])
	_check(bot._brain.state == BotBrain.State.ENGAGE, "close to a visible enemy it is in ENGAGE (%d)" % bot._brain.state)
	_remove(bot)
	_remove(target)


func _test_steers_round_wall() -> void:
	print("\n-- Steering round a wall")
	var target := _make_target(FIELD + Vector3(0, 0, -40), true)
	var wall := _make_box(FIELD + Vector3(0, 0, -20), Vector3(14.0, 5.0, 1.0))
	var bot := await _new_bot(FIELD, 0.0, 2)
	bot._brain._cover_cooldown = 1000.0  # This is about steering: no taking cover from the dummy behind the wall
	var past := false
	for i in range(int(16.0 * 60.0 / 6.0)):
		await _ticks(6)
		if bot.global_position.z < FIELD.z - 22.0:
			past = true
			break
	_check(past, "it gets round a 14 m wall and reaches the far side (z %.1f, wall at %.1f)" % [bot.global_position.z, FIELD.z - 20.0])
	_remove(bot)
	_remove(target)
	_remove(wall)


func _test_unsticks() -> void:
	print("\n-- Getting unstuck")
	var target := _make_target(FIELD + Vector3(0, 0, -40), true)
	# A wide, knee-high wall: the whiskers pass over it, the body does not
	var wall := _make_box(FIELD + Vector3(0, 0, -20), Vector3(60.0, 0.6, 1.0), 0.0)
	var bot := await _new_bot(FIELD, 0.0, 3)
	var saw_unstick := false
	var passed := false
	var elapsed := 0.0
	while elapsed < 12.0:
		await _ticks(3)
		elapsed += 3.0 / 60.0
		saw_unstick = saw_unstick or bot._brain.state == BotBrain.State.UNSTICK
		if bot.global_position.z < FIELD.z - 22.5:
			passed = true
			break
	_check(saw_unstick, "a wall it cannot walk through puts it in UNSTICK")
	_check(passed, "after unsticking it carries on and crosses the wall (z %.1f)" % bot.global_position.z)
	_remove(bot)
	_remove(target)
	_remove(wall)


func _test_line_of_sight() -> void:
	print("\n-- Firing needs line of sight")
	var target := _make_target(FIELD + Vector3(0, 0, -30), true)
	var wall := _make_box(FIELD + Vector3(0, 0, -15), Vector3(600.0, 12.0, 1.0))
	var bot := await _new_bot(FIELD, 0.0, 4)
	var shots: Array = [0]
	bot.weapons.fired.connect(func(_slot: int) -> void: shots[0] += 1)
	await _seconds(3.0)
	_check(shots[0] == 0, "behind a wall it fires nothing (%d shots)" % shots[0])
	_check(bot._brain.state != BotBrain.State.ENGAGE, "behind a wall it is not in ENGAGE")
	wall.queue_free()
	await _seconds(2.5)
	_check(shots[0] > 0, "with the wall gone it fires after its reaction delay (%d shots)" % shots[0])
	_remove(bot)
	_remove(target)


func _test_burst_rifle() -> void:
	print("\n-- A USMC bot (M16A2, burst mode) still fights")
	var target := _make_target(FIELD + Vector3(0, 0, -10), false, Teams.OPFOR)
	var bot := await _new_bot(FIELD, 0.0, 31, Teams.USMC)
	bot.walk_speed = 0.0
	bot.sprint_speed = 0.0
	_check(bot.weapons.current().fire_mode() == WeaponDef.FireMode.BURST and bot.weapons.held_trigger_repeats, "the bot's M16A2 is on BURST and its held trigger repeats")
	var shots: Array = [0]
	bot.weapons.fired.connect(func(_slot: int) -> void: shots[0] += 1)
	var health := _hc(target)
	await _seconds(6.0)
	_check(shots[0] >= 6, "it keeps firing bursts (%d rounds in 6 s)" % shots[0])
	_check(BIG_HEALTH - health.current_health > 0.0, "and hits (%.0f damage)" % (BIG_HEALTH - health.current_health))
	_check(bot.weapons.active_slot == 0 and bot.weapons.states.size() == 1, "it carries the rifle only")
	_remove(bot)
	_remove(target)


func _test_aim_live() -> void:
	print("\n-- Aim in play (bot rooted, target alive and still)")
	var near := await _damage_dealt(10.0, 8.0, 21, true)
	_check(near > 0.0, "a still target at 10 m is hit within 8 s (%.0f damage)" % near)
	var far := await _damage_dealt(120.0, 8.0, 22, false)
	_check(far <= 25.0, "a still target at 120 m is hit at most once in 8 s (%.0f damage)" % far)
	var point_blank := await _damage_dealt(3.0, 3.0, 23, false)
	_check(point_blank >= 75.0, "at 3 m a burst lands (%.0f damage in 3 s)" % point_blank)


## Roots a bot `range_m` from a target with plenty of health, lets it shoot for `seconds`, and
## returns the damage it dealt (stopping at the first hit if asked). Also checks that it did shoot.
func _damage_dealt(range_m: float, seconds: float, seed_value: int, stop_on_hit: bool) -> float:
	var target := _make_target(FIELD + Vector3(0, 0, -range_m), false)
	var bot := await _new_bot(FIELD, 0.0, seed_value)
	bot.walk_speed = 0.0
	bot.sprint_speed = 0.0
	var shots: Array = [0]
	bot.weapons.fired.connect(func(_slot: int) -> void: shots[0] += 1)
	var health := _hc(target)
	var elapsed := 0.0
	while elapsed < seconds:
		await _ticks(6)
		elapsed += 0.1
		if stop_on_hit and BIG_HEALTH - health.current_health > 0.0:
			break
	var dealt := BIG_HEALTH - health.current_health
	_check(shots[0] > 0, "the bot shoots at %.0f m (%d shots)" % [range_m, shots[0]])
	_remove(bot)
	_remove(target)
	return dealt


func _test_reload() -> void:
	print("\n-- Reloading")
	var bot := await _new_bot(FIELD, 0.0, 5)  # No enemy anywhere
	var started: Array = [0]
	bot.weapons.reload_started.connect(func(_slot: int, _t: float) -> void: started[0] += 1)
	var mag := bot.weapons.current().def.mag_size
	bot.weapons.current().in_mag = 0
	await _seconds(0.2)
	_check(started[0] == 1, "an empty magazine starts a reload")
	await _seconds(3.0)
	_check(bot.weapons.current().in_mag == mag, "and the magazine is full again (%d)" % bot.weapons.current().in_mag)
	bot.weapons.current().in_mag = mag / 3
	await _seconds(0.2)
	_check(started[0] == 2, "an idle bot at a third of the magazine reloads")
	await _seconds(2.5)
	_check(bot.weapons.current().in_mag == mag, "and tops up (%d)" % bot.weapons.current().in_mag)
	bot.weapons.current().in_mag = mag / 2
	await _seconds(0.5)
	_check(started[0] == 2, "above a third it keeps its rounds")
	bot.weapons.switch_to(1)
	await _ticks(3)
	_check(bot.weapons.active_slot == 0, "it always goes back to the rifle")
	_remove(bot)


func _test_patrol() -> void:
	print("\n-- Nothing to fight: head for a flag")
	var alpha := _find("CapturePointAlpha") as CapturePoint
	var bravo := _find("CapturePointBravo") as CapturePoint
	if not (alpha and bravo):
		_fail("test_desert.tscn is missing a capture point")
		return
	var pos := Vector3(-100.0, 0.0, -30.0)  # Alpha is the nearer neutral flag
	var bot := await _new_bot(pos, PI, 6)
	var alpha_start := _flat_to(bot, alpha.global_position)
	_check(alpha_start < _flat_to(bot, bravo.global_position), "(Alpha is the nearer flag)")
	await _seconds(0.3)
	_check(bot._brain.target == null and bot._brain.state == BotBrain.State.PATROL, "with no enemy alive it patrols")
	await _seconds(5.0)
	var alpha_now := _flat_to(bot, alpha.global_position)
	_check(alpha_now < alpha_start - 20.0, "it heads for the nearest neutral flag (%.0f m from %.0f m)" % [alpha_now, alpha_start])
	_remove(bot)


func _test_reset() -> void:
	print("\n-- Dying and respawning")
	var target := _make_target(FIELD + Vector3(0, 0, -40), true)
	var bot := await _new_bot(FIELD, 0.0, 7)
	await _seconds(0.5)
	_check(bot._brain.target == target, "it has a target")
	bot.despawn()
	_check(bot._brain.target == null and bot._brain.state == BotBrain.State.HUNT, "despawning clears the target and the state")
	_check(bot.controls.move == Vector2.ZERO and not bot.controls.fire, "and the controls")
	var pos_dead := bot.global_position
	await _seconds(0.5)
	_check(bot.global_position.distance_to(pos_dead) < 0.01, "a dead bot does not move")
	bot.spawn_at(Transform3D(Basis(), FIELD + Vector3(0, 1.0, 0)), Teams.OPFOR, 0)
	await _seconds(0.3)
	_check(bot._brain.target == target, "after spawning it finds the enemy again")
	_remove(bot)
	_remove(target)


func _test_isolation() -> void:
	print("\n-- Bots leave the view and the HUD alone")
	_check(root.get_viewport().get_camera_3d() == cam_before, "the current camera never changed")
	_check(hud == null or hud.local_player == local_before, "the HUD's local player never changed")


# --- Helpers ---

## A bot on the OPFOR side standing at `pos` (feet height is handled) facing `yaw`, brain seeded.
func _new_bot(pos: Vector3, yaw: float, seed_value: int, team: int = Teams.OPFOR) -> PlayerController:
	var bot := (load(PLAYER_SCENE) as PackedScene).instantiate() as PlayerController
	bot.is_bot = true
	bot.display_name = "Bot %d" % seed_value
	bot.name = "Bot_%d" % seed_value
	bot.team = team
	map.add_child(bot)
	await _ticks(2)
	bot._brain.rng.seed = seed_value
	bot.spawn_at(Transform3D(Basis(Vector3.UP, yaw), pos + Vector3(0, 1.0, 0)), team, 0)
	await _ticks(2)
	return bot


## A USMC stand-in soldier (capsule on the Players layer, with health) registered in the match.
func _make_target(pos: Vector3, invincible: bool, team: int = Teams.USMC) -> CharacterBody3D:
	var script := GDScript.new()
	script.source_code = "extends CharacterBody3D\nvar team: int = 0\n"
	script.reload()
	var body := CharacterBody3D.new()
	body.set_script(script)
	body.set("team", team)
	body.collision_layer = 2
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.4
	capsule.height = 1.8
	shape.shape = capsule
	body.add_child(shape)
	var hc := HealthComponent.new()
	hc.name = "HealthComponent"
	hc.max_health = BIG_HEALTH
	hc.is_invincible = invincible
	body.add_child(hc)
	body.name = "Dummy"
	map.add_child(body)
	body.global_position = pos + Vector3(0, 0.9, 0)
	mm.register(body, "Dummy", team)
	return body


## A static box on the world layer. `centre_y` overrides the height of its middle.
func _make_box(pos: Vector3, size: Vector3, centre_y: float = INF) -> StaticBody3D:
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	wall.add_child(shape)
	map.add_child(wall)
	wall.global_position = Vector3(pos.x, size.y * 0.5 if centre_y == INF else size.y * 0.5 + centre_y, pos.z)
	return wall


## Takes a bot, target or wall out of the game, and out of the match as a candidate target.
func _remove(node: Node) -> void:
	var p := mm.participant_for(node)
	if p:
		p.alive = false
	if node is PlayerController:
		(node as PlayerController).despawn()
	node.queue_free()


func _hc(body: Node) -> HealthComponent:
	return body.find_child("HealthComponent", true, false) as HealthComponent


func _flat(a: Node3D, b: Node3D) -> float:
	return _flat_to(a, b.global_position)


func _flat_to(a: Node3D, point: Vector3) -> float:
	var d := point - a.global_position
	return Vector2(d.x, d.z).length()
