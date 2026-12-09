## Armour test: typed hits (Damage.deal) against the tank's and the APC's ArmourProfile.
## Facings from the round's direction (front, side, rear, the roof counts as rear); hits to kill
## per kind and facing as decided (tank: rifles never, heavy 50, AT 4/2/1, HE 16/8/4; APC:
## rifles never, heavy 25, AT 2/1/1, HE 4/2/1) whatever the vehicle's heading; unarmoured
## bodies take hits at face value; the real weapons (a rocket, the APC gun, a rifle, an HE
## blast) go through it; a destroyed tank explodes and kills everyone within 5 m, its crew too,
## and its wreck cannot be boarded.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/armour_test.gd

extends "res://tests/test_base.gd"

const LANE := Vector3(-1200, 0, 600)  ## Open desert, as in apc_test.gd
const ROCKET_SCENE := preload("res://scenes/weapons/rocket_projectile.tscn")

var tank: TankController
var apc: ApcController
var humvee: Node3D
var player: PlayerController


func _run() -> void:
	if not _load_map(TEST_DESERT):
		_finish()
		return
	tank = _find("Tank") as TankController
	apc = _find("APC") as ApcController
	humvee = _find("Humvee") as Node3D
	player = _find("Player") as PlayerController
	if not (tank and apc and humvee and player):
		_fail("test_desert.tscn is missing the Tank, APC, Humvee or Player")
		_finish()
		return
	await _ticks(30)
	_test_facings()
	_test_profiles_loaded()
	await _test_hits_to_kill()
	await _test_heading_independent()
	_test_unarmoured()
	await _test_rocket()
	await _test_apc_gun()
	await _test_rifle()
	await _test_he_blast()
	await _test_tank_explodes()
	_finish()


# --- Facings ---

func _test_facings() -> void:
	print("\n-- Facing from the round's direction (the nose is -Z)")
	var b := Basis.IDENTITY
	_check(ArmourProfile.facing_of(b, Vector3(0, 0, 1)) == ArmourProfile.Facing.FRONT, "a round travelling nose to tail hits the front")
	_check(ArmourProfile.facing_of(b, Vector3(0.6, 0, 1)) == ArmourProfile.Facing.FRONT, "31° off head-on is still the front")
	_check(ArmourProfile.facing_of(b, Vector3(1.2, 0, 1)) == ArmourProfile.Facing.SIDE, "50° off head-on is the side")
	_check(ArmourProfile.facing_of(b, Vector3(-1, 0, 0)) == ArmourProfile.Facing.SIDE, "from the right is the side")
	_check(ArmourProfile.facing_of(b, Vector3(0, 0, -1)) == ArmourProfile.Facing.REAR, "tail to nose hits the rear")
	_check(ArmourProfile.facing_of(b, Vector3(0, -0.3, 1)) == ArmourProfile.Facing.FRONT, "a shallow dive at the front is still the front")
	_check(ArmourProfile.facing_of(b, Vector3(0, -1, 0.4)) == ArmourProfile.Facing.REAR, "a steep dive hits the roof: rear")
	_check(ArmourProfile.facing_of(b, Vector3.ZERO) == ArmourProfile.Facing.SIDE, "an unknown direction counts as the side")
	var turned := Basis(Vector3.UP, PI / 2.0)  # nose towards -X
	_check(ArmourProfile.facing_of(turned, Vector3(1, 0, 0)) == ArmourProfile.Facing.FRONT, "turned 90°: the front follows the hull")


func _test_profiles_loaded() -> void:
	print("\n-- The tank and both APCs carry their profiles; the light vehicles none")
	_check(tank.armour != null and tank.armour.heavy_hits == 50, "the tank has the tank profile")
	_check(apc.armour != null and apc.armour.heavy_hits == 25, "the AAVP7A1 has the APC profile")
	var btr := _find("OPFORAPC") as ApcController
	_check(btr != null and btr.armour != null and btr.armour.heavy_hits == 25, "the BTR-60PB has the APC profile")
	_check(Damage.armour_of(humvee) == null and Damage.armour_of(_find("Helicopter")) == null and Damage.armour_of(_find("Jet")) == null,
			"the utility vehicle, helicopter and jet are unarmoured")


# --- Hits to kill ---

## Hits of `kind` from `direction` until `body` dies (the last one included), up to `limit`;
## the body is healed first and stays alive afterwards (health reset).
func _hits_until_dead(body: Node3D, kind: int, direction: Vector3, limit: int = 120) -> int:
	var hc := body.find_child("HealthComponent", true, false) as HealthComponent
	hc.is_invincible = false
	hc.reset()
	var attacker := _make_actor(Teams.OPFOR)
	var hits := 0
	while hits < limit and not hc.is_dead():
		Damage.deal(body, 1000.0, attacker, kind, direction)
		hits += 1
	var result := hits if hc.is_dead() else 0
	hc.reset()
	attacker.queue_free()
	return result


func _test_hits_to_kill() -> void:
	print("\n-- Hits to kill, by kind and facing")
	# Death would wreck them; these counts only need the health, so keep the hulls whole
	_disarm_death(tank)
	_disarm_death(apc)
	var fwd := -tank.global_transform.basis.z
	var right := tank.global_transform.basis.x
	var cases := [
		["tank", tank, Damage.Kind.SMALL_ARMS, -fwd, 0], ["tank", tank, Damage.Kind.HEAVY, -fwd, 50],
		["tank", tank, Damage.Kind.HEAVY, fwd, 50], ["tank", tank, Damage.Kind.AT, -fwd, 4],
		["tank", tank, Damage.Kind.AT, -right, 2], ["tank", tank, Damage.Kind.AT, fwd, 1],
		["tank", tank, Damage.Kind.AT, Vector3.DOWN, 1], ["tank", tank, Damage.Kind.HE, -fwd, 16],
		["tank", tank, Damage.Kind.HE, right, 8], ["tank", tank, Damage.Kind.HE, fwd, 4],
	]
	var afwd := -apc.global_transform.basis.z
	var aright := apc.global_transform.basis.x
	cases.append_array([
		["APC", apc, Damage.Kind.SMALL_ARMS, aright, 0], ["APC", apc, Damage.Kind.HEAVY, -afwd, 25],
		["APC", apc, Damage.Kind.AT, -afwd, 2], ["APC", apc, Damage.Kind.AT, aright, 1],
		["APC", apc, Damage.Kind.AT, afwd, 1], ["APC", apc, Damage.Kind.HE, -afwd, 4],
		["APC", apc, Damage.Kind.HE, -aright, 2], ["APC", apc, Damage.Kind.HE, afwd, 1],
	])
	for c: Array in cases:
		var body := c[1] as Node3D
		var dir := c[3] as Vector3
		var facing: int = ArmourProfile.facing_of(body.global_transform.basis, dir)
		var want := c[4] as int
		var got := _hits_until_dead(body, c[2] as int, dir, 200)
		var label := "never" if want == 0 else str(want)
		_check(got == want, "%s, %s on the %s: %s (got %s)" % [c[0], Damage.KIND_NAMES[c[2]],
				ArmourProfile.FACING_NAMES[facing], label, "never" if got == 0 else str(got)])
	_rearm_death(tank)
	_rearm_death(apc)


func _test_heading_independent() -> void:
	print("\n-- The facing turns with the hull")
	_disarm_death(tank)
	var old := tank.global_transform
	tank.global_transform = Transform3D(Basis(Vector3.UP, 2.0), LANE + Vector3(40, 1.5, 0))
	await _ticks(2)
	var fwd := -tank.global_transform.basis.z
	_check(_hits_until_dead(tank, Damage.Kind.AT, fwd) == 1 and _hits_until_dead(tank, Damage.Kind.AT, -fwd) == 4,
			"turned 115°: one AT hit up the rear kills, the front still takes four")
	tank.global_transform = old
	_teleport(tank, old.origin)
	await _ticks(2)
	_rearm_death(tank)


func _test_unarmoured() -> void:
	print("\n-- Unarmoured bodies take hits at face value")
	var hc := humvee.find_child("HealthComponent", true, false) as HealthComponent
	hc.reset()
	var attacker := _make_actor(Teams.OPFOR)
	var dealt := Damage.deal(humvee, 25.0, attacker, Damage.Kind.SMALL_ARMS, Vector3.FORWARD)
	_check(is_equal_approx(dealt, 25.0) and is_equal_approx(hc.current_health, hc.max_health - 25.0), "a rifle round takes 25 off the utility vehicle")
	hc.reset()
	var soldier := _make_soldier(Teams.USMC, LANE + Vector3(0, 1, -60))
	var shc := soldier.find_child("HealthComponent", true, false) as HealthComponent
	_check(is_equal_approx(Damage.deal(soldier, 30.0, attacker, Damage.Kind.HEAVY), 30.0) and is_equal_approx(shc.current_health, 70.0),
			"a soldier takes the full amount of any kind")
	_check(Damage.deal(_make_actor(Teams.USMC), 30.0, attacker, Damage.Kind.AT) == 0.0, "a body without health takes nothing")
	soldier.queue_free()
	attacker.queue_free()


# --- The real weapons ---

func _test_rocket() -> void:
	print("\n-- A launcher rocket: four from the front, one up the rear")
	_disarm_death(tank)
	await _place_tank()
	var hc := tank.find_child("HealthComponent", true, false) as HealthComponent
	hc.reset()
	var fwd := -tank.global_transform.basis.z
	var shooter := _make_actor(Teams.OPFOR)
	await _fire_rocket_at(tank.global_position + fwd * 30.0 + Vector3.UP * 0.8, shooter)
	_check(is_equal_approx(hc.current_health, hc.max_health * 0.75) or absf(hc.current_health - hc.max_health * 0.75) < 1.0,
			"a rocket into the front takes a quarter (%.0f of %.0f left)" % [hc.current_health, hc.max_health])
	hc.reset()
	await _fire_rocket_at(tank.global_position - fwd * 30.0 + Vector3.UP * 0.8, shooter)
	_check(hc.is_dead(), "a rocket up the rear kills it")
	hc.reset()
	shooter.queue_free()
	_rearm_death(tank)


## Fires a launcher rocket from `from` at the tank's centre and waits for it to land.
func _fire_rocket_at(from: Vector3, shooter: Node3D) -> void:
	var rocket := ROCKET_SCENE.instantiate() as RocketProjectile
	map.add_child(rocket)
	rocket.global_position = from
	rocket.gravity_drop = 0.0
	rocket.launch((tank.global_position + Vector3.UP * 0.8 - from).normalized(), Vector3.ZERO, shooter)
	await _ticks(40)


func _test_apc_gun() -> void:
	print("\n-- The APC's gun is a heavy weapon: 50 hits on a tank")
	_disarm_death(tank)
	await _place_tank()
	var hc := tank.find_child("HealthComponent", true, false) as HealthComponent
	hc.reset()
	apc.global_transform = Transform3D(Basis.IDENTITY, tank.global_position + Vector3(0, 0.5, 30))
	apc.linear_velocity = Vector3.ZERO
	var gunner := _make_actor(Teams.OPFOR)
	apc.owner_team = Teams.OPFOR
	_check(apc.occupy(gunner, ApcController.SEAT_GUNNER), "an OPFOR gunner mans the APC")
	await _ticks(20)
	apc.set_turret(0.0, 0.0)
	apc.aim_at(tank.global_position + Vector3.UP * 0.8)
	await _seconds(2.0)
	apc.gun_spread = 0.0
	var fired := 0
	for i in range(5):
		if apc.fire_gun():
			fired += 1
		await _seconds(apc.gun_interval + 0.02)
	var lost := hc.max_health - hc.current_health
	_check(fired == 5 and absf(lost - hc.max_health * 5.0 / 50.0) < 1.0, "5 rounds take a tenth of the tank (%.1f of %.0f)" % [lost, hc.max_health])
	apc.leave(gunner)
	gunner.queue_free()
	apc.owner_team = Teams.USMC
	hc.reset()
	_rearm_death(tank)


func _test_rifle() -> void:
	print("\n-- A rifle does nothing to armour")
	_disarm_death(tank)
	await _place_tank()
	var hc := tank.find_child("HealthComponent", true, false) as HealthComponent
	hc.reset()
	var ahc := apc.find_child("HealthComponent", true, false) as HealthComponent
	ahc.reset()
	player.set_team(Teams.OPFOR)
	await _aim_player_at(tank)
	for i in range(5):
		player._fire_rifle()
		await _ticks(2)
	_check(is_equal_approx(hc.current_health, hc.max_health), "five rifle rounds leave the tank untouched")
	await _aim_player_at(apc)
	for i in range(5):
		player._fire_rifle()
		await _ticks(2)
	_check(is_equal_approx(ahc.current_health, ahc.max_health), "and the APC")
	var hhc := humvee.find_child("HealthComponent", true, false) as HealthComponent
	hhc.reset()
	await _aim_player_at(humvee)
	player._fire_rifle()
	await _ticks(2)
	_check(hhc.current_health < hhc.max_health, "but still hurt the utility vehicle")
	hhc.reset()
	player.set_team(Teams.USMC)
	_rearm_death(tank)


## Stands the player 20 m in front of `target` and points the camera at its centre.
func _aim_player_at(target: Node3D) -> void:
	var spot := target.global_position + Vector3(0, 0, -20)
	_teleport(player, spot + Vector3.UP * 0.5)
	await _ticks(10)
	var aim := target.global_position + Vector3.UP * 0.6
	player.look_at(Vector3(aim.x, player.global_position.y, aim.z), Vector3.UP)
	player.camera_pivot.rotation.x = 0.0
	player.camera.look_at(aim, Vector3.UP)
	await _ticks(2)


func _test_he_blast() -> void:
	print("\n-- An HE blast beside a tank does the HE share, not its vehicle damage")
	_disarm_death(tank)
	await _place_tank()
	var hc := tank.find_child("HealthComponent", true, false) as HealthComponent
	hc.reset()
	var right := tank.global_transform.basis.x
	var origin := tank.global_position + right * 2.0
	var shooter := _make_actor(Teams.OPFOR)
	Explosion.detonate(tank, origin, 6.0, 40.0, 150.0, 0.0, shooter)
	var lost := hc.max_health - hc.current_health
	var full := hc.max_health / 8.0  # HE on the side: 8 hits
	var falloff := 1.0 - tank.global_position.distance_to(origin) / 6.0
	_check(absf(lost - full * falloff) < 1.0, "splash on the side: an eighth of the hull times the falloff (%.1f, want %.1f)" % [lost, full * falloff])
	hc.reset()
	shooter.queue_free()
	_rearm_death(tank)


# --- The tank's end ---

func _test_tank_explodes() -> void:
	print("\n-- A destroyed tank explodes: everyone within 5 m dies, the wreck stays empty")
	await _place_tank()
	var hc := tank.find_child("HealthComponent", true, false) as HealthComponent
	hc.reset()
	player.set_team(Teams.USMC)
	_teleport(player, tank.global_position + tank.global_transform.basis.x * 4.0 + Vector3.UP)
	await _ticks(5)
	player._enter_vehicle(tank)
	await _ticks(2)
	_check(player.is_in_vehicle and player.current_vehicle == tank, "a crewman is aboard")
	var near := _make_soldier(Teams.USMC, tank.global_position + Vector3(0, 0.9, 4.0))
	var far := _make_soldier(Teams.USMC, tank.global_position + Vector3(0, 0.9, 7.0))
	var foe := _make_soldier(Teams.OPFOR, tank.global_position + Vector3(4.0, 0.9, 0))
	await _ticks(2)
	var killer := _make_actor(Teams.OPFOR)
	Damage.deal(tank, 1.0, killer, Damage.Kind.AT, -tank.global_transform.basis.z)
	await _ticks(3)
	_check(hc.is_dead(), "one AT hit up the rear destroyed it")
	_check(player.health_component.is_dead() and not player.is_in_vehicle, "the crewman died with it")
	_check((near.find_child("HealthComponent", true, false) as HealthComponent).is_dead(), "a soldier 4 m away died in the blast")
	_check((foe.find_child("HealthComponent", true, false) as HealthComponent).is_dead(), "and an enemy 4 m away")
	_check(not (far.find_child("HealthComponent", true, false) as HealthComponent).is_dead(), "a soldier 7 m away lived")
	_check(tank.is_wrecked() and tank.enter_vehicle(far) < 0, "the wreck cannot be boarded")
	for n: Node in [near, far, foe, killer]:
		n.queue_free()


# --- Helpers ---

## Puts the tank level on open ground, nose north, and lets it settle.
func _place_tank() -> void:
	tank.global_transform = Transform3D(Basis.IDENTITY, LANE + Vector3(0, 1.5, 0))
	_teleport(tank, tank.global_position)
	await _ticks(30)


## A soldier stand-in on the Players layer with 100 health and a team.
func _make_soldier(team: int, pos: Vector3) -> CharacterBody3D:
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
	hc.max_health = 100.0
	body.add_child(hc)
	map.add_child(body)
	body.global_position = pos
	return body


## Keeps a vehicle's death from wrecking it while a test only counts hits: its own handler
## is disconnected (the VehicleSpawn's too) and put back by _rearm_death.
var _parked: Dictionary = {}


func _disarm_death(vehicle: Node3D) -> void:
	var hc := vehicle.find_child("HealthComponent", true, false) as HealthComponent
	var saved: Array = []
	for c: Dictionary in hc.died.get_connections():
		saved.append(c["callable"])
		hc.died.disconnect(c["callable"] as Callable)
	_parked[vehicle.get_instance_id()] = saved


func _rearm_death(vehicle: Node3D) -> void:
	var hc := vehicle.find_child("HealthComponent", true, false) as HealthComponent
	for callable: Callable in _parked.get(vehicle.get_instance_id(), []):
		if not hc.died.is_connected(callable):
			hc.died.connect(callable)
	_parked.erase(vehicle.get_instance_id())
