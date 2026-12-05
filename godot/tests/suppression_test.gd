## Headless test for Suppression: near-miss and hit maths, which soldiers a shot counts for,
## hysteresis, decay (slower in the open than behind a wall), reset on spawn and despawn, and
## what suppression does to a bot's fire. Uses test_desert, no director: soldiers are placed by
## hand, bot brains are seeded, and the silenced soldiers have their brain detached.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/suppression_test.gd
## Exits non-zero if any check fails. Helpers live in test_base.gd.

extends "res://tests/test_base.gd"

const PLAYER_SCENE := "res://scenes/infantry/player.tscn"
const FIELD := Vector3(-300.0, 0.0, 200.0)  ## Empty desert, far from flags and buildings
const BIG_HEALTH: float = 100000.0

var mm: MatchManager
var player: PlayerController
var _count: int = 0


func _run() -> void:
	if not _load_map(TEST_DESERT):
		_finish()
		return
	player = _find("Player") as PlayerController
	mm = _find("MatchManager") as MatchManager
	if not (player and mm):
		_fail("test_desert.tscn is missing the Player or MatchManager")
		_finish()
		return
	await _ticks(10)
	player.despawn()
	seed(4242)

	_test_maths()
	await _test_report_shot()
	await _test_hits()
	await _test_hysteresis()
	await _test_decay()
	await _test_reset()
	await _test_fire_drops()
	await _test_live_near_miss()
	_finish()


# --- Maths ---

func _test_maths() -> void:
	print("\n-- Near-miss maths")
	_check(is_equal_approx(Suppression.near_miss_amount(0.0), 0.15), "0 m adds 0.15 (%.3f)" % Suppression.near_miss_amount(0.0))
	_check(is_equal_approx(Suppression.near_miss_amount(4.0), 0.03), "4 m adds 0.03 (%.3f)" % Suppression.near_miss_amount(4.0))
	_check(Suppression.near_miss_amount(4.1) == 0.0, "4.1 m adds nothing")
	var a := Vector3(0, 0, 0)
	var b := Vector3(10, 0, 0)
	_check(is_equal_approx(Suppression.segment_distance(Vector3(5, 3, 0), a, b), 3.0), "segment distance beside the middle")
	_check(is_equal_approx(Suppression.segment_distance(Vector3(-4, 3, 0), a, b), 5.0), "segment distance beyond the start is to the start")
	_check(is_equal_approx(Suppression.segment_distance(Vector3(13, 4, 0), a, b), 5.0), "segment distance beyond the end is to the end")
	_check(is_equal_approx(Suppression.segment_distance(Vector3(3, 4, 0), a, a), 5.0), "a zero-length segment is a point")


# --- Which soldiers a shot counts for ---

func _test_report_shot() -> void:
	print("\n-- report_shot with real soldiers")
	var shooter := await _soldier(Teams.OPFOR, FIELD + Vector3(0, 0, 60))
	var victim := await _soldier(Teams.USMC, FIELD)
	var chest := victim.global_position + Vector3(0, BotBrain.SOLDIER_CHEST, 0)
	var from := chest + Vector3(1, 0, 50)
	var to := chest + Vector3(1, 0, -50)
	var n := Suppression.report_shot(shooter, from, to, null)
	_check(n >= 1 and is_equal_approx(victim.suppression.value, Suppression.near_miss_amount(1.0)), "a shot 1 m off raises the value by near_miss_amount(1) (%.3f)" % victim.suppression.value)
	_check(victim.suppression.threat == shooter and victim.suppression.threat_pos == from, "and records the shooter and the muzzle")
	victim.suppression.reset()
	Suppression.report_shot(shooter, chest + Vector3(6, 0, 50), chest + Vector3(6, 0, -50), null)
	_check(victim.suppression.value == 0.0, "a shot 6 m off changes nothing")
	Suppression.report_shot(victim, from, to, null)
	_check(victim.suppression.value == 0.0, "the shooter is never suppressed by its own shot")
	Suppression.report_shot(shooter, from, to, victim)
	_check(victim.suppression.value == 0.0, "the soldier that was hit gets no near-miss")
	var mate := await _soldier(Teams.USMC, FIELD + Vector3(0, 0, 70))
	Suppression.report_shot(mate, from, to, null)
	_check(victim.suppression.value == 0.0, "a teammate's shot passing close adds nothing")
	victim.is_in_vehicle = true
	Suppression.report_shot(shooter, from, to, null)
	_check(victim.suppression.value == 0.0, "a soldier in a vehicle is not suppressed")
	victim.is_in_vehicle = false
	victim.despawn()
	Suppression.report_shot(shooter, from, to, null)
	_check(victim.suppression.value == 0.0, "a dead soldier is not suppressed")
	_remove(shooter)
	_remove(victim)
	_remove(mate)


func _test_hits() -> void:
	print("\n-- Hits")
	var attacker := await _soldier(Teams.OPFOR, FIELD + Vector3(0, 0, 30))
	var mate := await _soldier(Teams.USMC, FIELD + Vector3(10, 0, 30))
	var victim := await _soldier(Teams.USMC, FIELD)
	victim.health_component.take_damage(10.0, attacker)
	_check(is_equal_approx(victim.suppression.value, Suppression.HIT_AMOUNT), "an enemy hit adds HIT_AMOUNT (%.2f)" % victim.suppression.value)
	_check(victim.suppression.threat == attacker and victim.suppression.threat_pos.is_equal_approx(attacker.camera.global_position), "from the attacker's eye")
	victim.suppression.reset()
	mm.settings.friendly_fire = true
	var before := victim.health_component.current_health
	victim.health_component.take_damage(10.0, mate)
	_check(victim.health_component.current_health < before and victim.suppression.value == 0.0, "friendly fire on: a teammate's hit damages but adds no suppression")
	mm.settings.friendly_fire = false
	before = victim.health_component.current_health
	victim.health_component.take_damage(10.0, mate)
	_check(victim.health_component.current_health == before and victim.suppression.value == 0.0, "friendly fire off: nothing happens")
	victim.health_component.take_damage(10.0, victim)
	_check(victim.suppression.value == 0.0, "self damage adds nothing")
	_remove(attacker)
	_remove(mate)
	_remove(victim)


# --- Flag and decay ---

func _test_hysteresis() -> void:
	print("\n-- Hysteresis")
	var s := Suppression.new()
	map.add_child(s)
	var log: Array = []
	s.changed.connect(func(on: bool) -> void: log.append(on))
	s.add(0.49, Vector3.ZERO)
	_check(not s.suppressed and log.is_empty(), "0.49 is not suppressed")
	s.add(0.01, Vector3.ZERO)
	_check(s.suppressed and log == [true], "0.5 sets the flag and emits changed(true) once")
	s.add(-0.2, Vector3.ZERO)
	_check(s.suppressed and log.size() == 1, "0.3 keeps the flag")
	s.add(-0.11, Vector3.ZERO)
	_check(not s.suppressed and log == [true, false], "0.19 clears it and emits changed(false) once")
	s.add(1.0, Vector3.ZERO)
	s.add(1.0, Vector3.ZERO)
	_check(s.value == 1.0, "the value clamps to 1")
	s.reset()
	_check(s.value == 0.0 and not s.suppressed and log == [true, false, true, false], "reset clears it and emits")
	s.queue_free()


func _test_decay() -> void:
	print("\n-- Decay")
	var open := await _soldier(Teams.USMC, FIELD)
	var hidden := await _soldier(Teams.USMC, FIELD + Vector3(30, 0, 0))
	var wall := _make_box(FIELD + Vector3(30, 0, 10), Vector3(20.0, 3.0, 1.0))
	var threat_open := FIELD + Vector3(0, 1.5, 40)
	var threat_hidden := FIELD + Vector3(30, 1.5, 40)
	open.suppression.add(0.8, threat_open)
	hidden.suppression.add(0.8, threat_hidden)
	await _seconds(0.7)
	_check(is_equal_approx(open.suppression.value, 0.8), "no decay inside DECAY_DELAY (%.3f)" % open.suppression.value)
	await _seconds(1.3)
	var expected := 0.8 - 0.15 * (2.0 - 0.8)
	_check(absf(open.suppression.value - expected) < 0.03, "in the open, 2 s on: %.3f (about %.3f)" % [open.suppression.value, expected])
	_check(not open.suppression.in_cover, "in the open it is not in cover")
	_check(hidden.suppression.in_cover, "behind a 3 m wall it is in cover")
	var open_drop := 0.8 - open.suppression.value
	var hidden_drop := 0.8 - hidden.suppression.value
	_check(hidden_drop >= 2.5 * open_drop, "behind the wall it decays at least 2.5x as fast (%.3f vs %.3f)" % [hidden_drop, open_drop])
	_remove(open)
	_remove(hidden)
	_remove(wall)


func _test_reset() -> void:
	print("\n-- Reset")
	var s := await _soldier(Teams.USMC, FIELD)
	s.suppression.add(0.9, FIELD + Vector3(0, 1.5, 40))
	s.despawn()
	_check(s.suppression.value == 0.0 and not s.suppression.suppressed, "despawn brings the value to 0")
	s.suppression.add(0.9, FIELD + Vector3(0, 1.5, 40))
	s.spawn_at(Transform3D(Basis(), FIELD + Vector3(0, 1.0, 0)), Teams.USMC, 0)
	_check(s.suppression.value == 0.0 and not s.suppression.suppressed and not s.suppression.has_threat(), "spawn_at brings the value to 0 and forgets the threat")
	_remove(s)


# --- Effect on a bot's fire ---

func _test_fire_drops() -> void:
	print("\n-- Suppressed bots fire less (rooted, 30 m, open ground)")
	var target := _make_target(FIELD + Vector3(0, 0, -30))
	var control := await _shots_in(7, 6.0, -1.0)
	var suppressed := await _shots_in(7, 6.0, 0.9)
	_check(control > 0, "the control bot shoots (%d shots)" % control)
	_check(float(suppressed) <= 0.5 * float(control), "at value 0.9 it fires at most half as much (%d vs %d)" % [suppressed, control])
	_check(BotBrain.new().effective_cone_deg() == BotBrain.new().aim_cone_deg, "unsuppressed, the cone is the base cone")

	var bot := await _new_bot(FIELD, 0.0, 7)
	bot.walk_speed = 0.0
	bot.sprint_speed = 0.0
	bot.suppression.frozen = true
	bot.suppression.value = 0.9
	_check(bot._brain.effective_cone_deg() >= 2.3 * bot._brain.aim_cone_deg, "at 0.9 the cone is at least 2.3x (%.2f deg)" % bot._brain.effective_cone_deg())
	await _seconds(0.5)
	bot.suppression.value = 0.15
	bot.suppression.frozen = false
	await _seconds(1.2)
	_check(bot.suppression.value == 0.0, "unfrozen it decays to 0 (%.3f)" % bot.suppression.value)
	var shots: Array = [0]
	bot.weapons.fired.connect(func(_slot: int) -> void: shots[0] += 1)
	await _seconds(6.0)
	var rate_after := float(shots[0]) / 6.0
	_check(rate_after >= 0.7 * float(control) / 6.0, "once recovered it fires at at least 70%% of the control rate (%.2f/s vs %.2f/s)" % [rate_after, float(control) / 6.0])
	_remove(bot)
	_remove(target)


## Rounds an OPFOR bot fires in `seconds`, rooted. value < 0 leaves it unsuppressed; otherwise
## the value is frozen at it (no threat is recorded, so the bot looks for no cover).
func _shots_in(seed_value: int, seconds: float, value: float) -> int:
	var bot := await _new_bot(FIELD, 0.0, seed_value)
	bot.walk_speed = 0.0
	bot.sprint_speed = 0.0
	if value >= 0.0:
		bot.suppression.frozen = true
		bot.suppression.value = value
	var shots: Array = [0]
	bot.weapons.fired.connect(func(_slot: int) -> void: shots[0] += 1)
	await _seconds(seconds)
	_remove(bot)
	return shots[0]


func _test_live_near_miss() -> void:
	print("\n-- Live near-miss")
	var victim := await _soldier(Teams.USMC, FIELD)
	victim.health_component.is_invincible = true
	mm.register(victim, "Victim", Teams.USMC)
	var bystander := await _soldier(Teams.USMC, FIELD + Vector3(2, 0, 5))
	bystander.health_component.is_invincible = true
	var shooters: Array[PlayerController] = []
	for i in range(2):
		var b := await _new_bot(FIELD + Vector3(float(i) - 0.5, 0, 40), PI, 30 + i)
		b.walk_speed = 0.0
		b.sprint_speed = 0.0
		shooters.append(b)
	var raised := false
	var shooter_peak := 0.0
	var elapsed := 0.0
	while elapsed < 6.0:
		await _ticks(6)
		elapsed += 0.1
		raised = raised or bystander.suppression.value > 0.0
		for b in shooters:
			shooter_peak = maxf(shooter_peak, b.suppression.value)
		if raised and elapsed > 3.0:
			break
	_check(raised, "the bystander 2 m off the line is suppressed within 6 s (%.2f)" % bystander.suppression.value)
	_check(shooter_peak == 0.0, "no OPFOR bot is ever suppressed (%.2f)" % shooter_peak)
	for b in shooters:
		_remove(b)
	_remove(bystander)
	_remove(victim)


# --- Helpers ---

## A soldier on `team` at `pos` whose brain is detached: it stands still and does nothing.
func _soldier(team: int, pos: Vector3) -> PlayerController:
	var soldier := (load(PLAYER_SCENE) as PackedScene).instantiate() as PlayerController
	soldier.is_bot = true
	_count += 1
	soldier.name = "Soldier_%d" % _count
	soldier.team = team
	map.add_child(soldier)
	await _ticks(2)
	soldier.spawn_at(Transform3D(Basis(), pos + Vector3(0, 1.0, 0)), team, 0)
	soldier._brain.body = null
	await _ticks(2)
	return soldier


## A live OPFOR bot at `pos` facing `yaw`, brain seeded.
func _new_bot(pos: Vector3, yaw: float, seed_value: int) -> PlayerController:
	var bot := (load(PLAYER_SCENE) as PackedScene).instantiate() as PlayerController
	bot.is_bot = true
	_count += 1
	bot.name = "Bot_%d" % _count
	bot.team = Teams.OPFOR
	map.add_child(bot)
	await _ticks(2)
	bot._brain.rng.seed = seed_value
	bot.spawn_at(Transform3D(Basis(Vector3.UP, yaw), pos + Vector3(0, 1.0, 0)), Teams.OPFOR, 0)
	await _ticks(2)
	return bot


## A USMC stand-in (capsule on the Players layer) with endless invincible health, registered.
func _make_target(pos: Vector3) -> CharacterBody3D:
	var script := GDScript.new()
	script.source_code = "extends CharacterBody3D\nvar team: int = 0\n"
	script.reload()
	var body := CharacterBody3D.new()
	body.set_script(script)
	body.set("team", Teams.USMC)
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
	hc.is_invincible = true
	body.add_child(hc)
	body.name = "Dummy"
	map.add_child(body)
	body.global_position = pos + Vector3(0, 0.9, 0)
	mm.register(body, "Dummy", Teams.USMC)
	return body


func _make_box(pos: Vector3, size: Vector3) -> StaticBody3D:
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	wall.add_child(shape)
	map.add_child(wall)
	wall.global_position = Vector3(pos.x, size.y * 0.5, pos.z)
	return wall


func _remove(node: Node) -> void:
	var p := mm.participant_for(node)
	if p:
		p.alive = false
	if node is PlayerController:
		(node as PlayerController).despawn()
	node.queue_free()
