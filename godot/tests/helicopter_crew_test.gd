## Headless test for the attack helicopter's crew and look: the AH-1W model (Ah1wModel) at the real
## size with the scene's pivots where the model puts them; the OPFOR helicopter keeping its own
## look; the rotor's 5 s spin-up before liftoff (and a warm rotor back to speed at once); a pilot
## who flies and fires the rockets and a gunner who aims the chin turret (within its limits) and
## fires the 20 mm, each through their own seat only; the team lock; a death freeing the seat.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot --script res://tests/helicopter_crew_test.gd

extends "res://tests/test_base.gd"

const AH1W_SCENE := "res://scenes/vehicles/helicopter.tscn"
const OPFOR_SCENE := "res://scenes/vehicles/helicopter_opfor.tscn"
const MAX_TRIANGLES := 2500  ## All five meshes together

var player: PlayerController
var heli: HelicopterController


func _run() -> void:
	_test_model()
	await _test_scenes()
	if not _load_map(TEST_DESERT):
		_finish()
		return
	player = _find("Player") as PlayerController
	heli = _find("Helicopter") as HelicopterController
	if not (player and heli):
		_fail("test_desert.tscn is missing the Player or Helicopter")
		_finish()
		return
	await _ticks(30)
	await _test_spin_up()
	await _test_gunner()
	await _test_pilot()
	_test_team_lock()
	await _test_death_frees_seat()
	_finish()


static func _triangles(mesh: ArrayMesh) -> int:
	var n := 0
	for i in range(mesh.get_surface_count()):
		n += mesh.surface_get_array_len(i) / 3
	return n


static func _verts(mesh: ArrayMesh) -> PackedVector3Array:
	return mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]


func _test_model() -> void:
	print("\n-- The AH-1W model: real size, one draw call per part")
	var meshes: Array[ArrayMesh] = [Ah1wModel.body(), Ah1wModel.rotor(), Ah1wModel.tail_rotor(), Ah1wModel.turret(), Ah1wModel.gun()]
	var tris := 0
	for m in meshes:
		_check(m.get_surface_count() == 1, "each part is one surface (one draw call)")
		tris += _triangles(m)
	_check(Ah1wModel.body() == meshes[0], "the meshes are built once and shared")
	_check(tris > 400 and tris <= MAX_TRIANGLES, "triangles within budget (%d)" % tris)

	var ground := Ah1wModel.GROUND_Y
	var box := Ah1wModel.body().get_aabb()
	_check(absf(box.size.z - Ah1wModel.LENGTH) < 0.05, "a 13.67 m fuselage, like the real one (%.2f)" % box.size.z)
	_check(absf(box.position.y - ground) < 0.01, "the skids stand on the ground line (%.2f)" % (box.position.y - ground))
	var wing := 0.0
	var waist := 0.0
	for v: Vector3 in _verts(Ah1wModel.body()):
		var h := v.y - ground
		if h > 1.22 and h < 1.34:
			wing = maxf(wing, absf(v.x))
		if v.z > Ah1wModel._z(1.1) and v.z < Ah1wModel._z(3.1) and h > 0.8 and h < 1.4:
			waist = maxf(waist, absf(v.x))
	_check(absf(wing * 2.0 - 3.28) < 0.03, "3.28 m across the stub wings (%.2f)" % (wing * 2.0))
	_check(absf(waist * 2.0 - 0.97) < 0.03, "a 0.97 m wide fuselage (%.2f)" % (waist * 2.0))
	var rotor := Ah1wModel.rotor().get_aabb()
	_check(absf(rotor.size.x - 2.0 * Ah1wModel.ROTOR_R) < 0.05, "a 14.6 m main rotor (%.2f)" % rotor.size.x)
	_check(absf(Ah1wModel.tail_rotor().get_aabb().size.y - 2.0 * Ah1wModel.TAIL_ROTOR_R) < 0.05, "a 2.97 m tail rotor")
	var hub_top := Ah1wModel.ROTOR_POS.y + rotor.end.y - ground
	_check(hub_top > 4.0 and hub_top < 4.3, "the rotor head stands about 4.2 m up (%.2f)" % hub_top)
	var gap := Ah1wModel.TAIL_ROTOR_POS.z - Ah1wModel.ROTOR_POS.z
	_check(gap > Ah1wModel.ROTOR_R + Ah1wModel.TAIL_ROTOR_R, "the main rotor clears the tail rotor (%.2f m apart)" % gap)
	_check(Ah1wModel.TAIL_ROTOR_POS.x > 0.0, "the tail rotor turns on the fin's right")
	var gun_box := Ah1wModel.gun().get_aabb()
	_check(absf(gun_box.position.z - Ah1wModel.MUZZLE_POS.z) < 0.01, "the barrels end at the muzzle (%.2f)" % gun_box.position.z)


func _test_scenes() -> void:
	print("\n-- The scenes: the USMC's AH-1W dressed in code, OPFOR's own look")
	var ah1w := (load(AH1W_SCENE) as PackedScene).instantiate() as HelicopterController
	ah1w.freeze = true
	root.add_child(ah1w)
	await _frames(2)
	_check(ah1w.vehicle_name == "AH-1W", "the USMC flies the AH-1W")
	var parts := {"BodyMesh": Ah1wModel.body(), "RotorPivot/RotorMesh": Ah1wModel.rotor(),
			"TailRotorPivot/TailRotorMesh": Ah1wModel.tail_rotor(), "TurretPivot/TurretMesh": Ah1wModel.turret(),
			"TurretPivot/GunPivot/GunMesh": Ah1wModel.gun()}
	for path: String in parts:
		_check((ah1w.get_node(path) as MeshInstance3D).mesh == parts[path], "%s is dressed in _ready" % path)
	_check(ah1w.rotor_node.position.is_equal_approx(Ah1wModel.ROTOR_POS), "the rotor turns where the model's mast is")
	_check(ah1w.tail_rotor_node.position.is_equal_approx(Ah1wModel.TAIL_ROTOR_POS), "the tail rotor turns where the model's is")
	_check(ah1w.turret_pivot.position.is_equal_approx(Ah1wModel.TURRET_POS), "TurretPivot is the model's chin turret")
	_check(ah1w.gun_pivot.position.is_equal_approx(Ah1wModel.GUN_POS), "GunPivot sits on the gun's axis")
	_check(ah1w.muzzle.position.is_equal_approx(Ah1wModel.MUZZLE_POS), "Muzzle is at the barrels' end")
	var pods_match := ah1w.rocket_pods.size() == Ah1wModel.ROCKET_PODS.size()
	for i in range(mini(ah1w.rocket_pods.size(), Ah1wModel.ROCKET_PODS.size())):
		pods_match = pods_match and ah1w.rocket_pods[i].is_equal_approx(Ah1wModel.ROCKET_PODS[i])
	_check(pods_match, "the rockets leave from the model's wing pods")
	_check(ah1w.seat_positions[0].is_equal_approx(Ah1wModel.PILOT_EYE) and ah1w.seat_positions[1].is_equal_approx(Ah1wModel.GUNNER_EYE),
			"the pilot sits behind and above the gunner")
	_check(ah1w.center_of_mass_mode == RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM and ah1w.center_of_mass.is_equal_approx(Vector3(0.0, 0.1, 0.5))
			and ah1w.inertia.x > 0.0, "the tail hitbox leaves the flight's mass and inertia as they were")
	ah1w.queue_free()

	var opfor := (load(OPFOR_SCENE) as PackedScene).instantiate() as HelicopterController
	opfor.freeze = true
	root.add_child(opfor)
	await _frames(2)
	_check(opfor.code_model == null and opfor.has_node("Fuselage") and opfor.vehicle_name != "AH-1W",
			"the OPFOR helicopter keeps its own look")
	_check(opfor.seat_count == 2 and opfor.muzzle != null, "OPFOR's has the same two seats and a chin gun")
	opfor.queue_free()
	await _frames(1)


## Full collective held from the moment the pilot boards: nothing until the rotor is up to speed.
func _test_spin_up() -> void:
	print("\n-- Spin-up: 5 s of rotor before liftoff")
	var start := heli.global_transform
	var rest := heli.altitude_agl
	_check(is_zero_approx(heli.rotor_rpm) and is_zero_approx(heli.engine_power), "a parked helicopter's rotor is still")
	player._enter_vehicle(heli)
	_check(heli.seat_of(player) == HelicopterController.SEAT_PILOT, "E takes the pilot's seat first")
	Input.action_press("heli_collective_up")
	await _ticks(2)
	_check(heli.get_hud_status().contains("rotor spinning up"), "the HUD says the rotor is spinning up (%s)" % heli.get_hud_status())
	await _seconds(4.6)
	_check(not heli.is_spun_up() and heli.altitude_agl < rest + 0.2,
			"no liftoff during the spin-up, collective held (%.2f m, rotor %.0f %%)" % [heli.altitude_agl - rest, heli.rotor_rpm * 100.0])
	await _seconds(1.5)
	_check(heli.is_spun_up() and heli.altitude_agl > rest + 1.0, "it lifts off once the rotor is at speed (%.2f m up)" % (heli.altitude_agl - rest))
	_check(heli.get_hud_status() == "Pilot", "the HUD shows Pilot (%s)" % heli.get_hud_status())
	Input.action_release("heli_collective_up")
	await _set_down(start)

	player._exit_vehicle()
	await _seconds(1.0)
	_check(heli.rotor_rpm > 0.9 and heli.rotor_rpm < 1.0, "the rotor runs down slowly with nobody flying (%.2f)" % heli.rotor_rpm)
	player._enter_vehicle(heli)
	await _seconds(0.5)
	_check(heli.is_spun_up(), "back aboard, a warm rotor is at speed at once")
	player._exit_vehicle()
	await _ticks(2)


## The gunner's seat alone: the chin gun, never the flight controls or the rockets.
func _test_gunner() -> void:
	print("\n-- Gunner: the chin turret and its 20 mm, nothing else")
	heli.rotor_rpm = 0.0
	heli.engine_power = 0.0
	var rest := heli.altitude_agl
	_check(player._enter_vehicle(heli, HelicopterController.SEAT_GUNNER), "a soldier can board as the gunner")
	_check(heli.get_hud_status().begins_with("Gunner"), "the HUD shows Gunner")
	Input.action_press("heli_collective_up")
	await _seconds(1.0)
	Input.action_release("heli_collective_up")
	_check(is_zero_approx(heli.rotor_rpm) and heli.altitude_agl < rest + 0.1, "a gunner alone can't start the rotor or fly")

	_mouse(Vector2(-20000.0, 0.0))
	_check(is_equal_approx(heli.get_turret_yaw(), deg_to_rad(heli.turret_yaw_limit)), "the turret stops at %.0f° to the left" % heli.turret_yaw_limit)
	_check(is_zero_approx(heli.cyclic_roll) and is_zero_approx(heli.cyclic_pitch), "the gunner's mouse leaves the cyclic alone")
	_mouse(Vector2(40000.0, 0.0))
	_check(is_equal_approx(heli.get_turret_yaw(), -deg_to_rad(heli.turret_yaw_limit)), "and at %.0f° to the right" % heli.turret_yaw_limit)
	_mouse(Vector2(0.0, 20000.0))
	_mouse(Vector2(0.0, -40000.0))
	var high := heli.get_gun_pitch()
	_mouse(Vector2(0.0, 40000.0))
	var low := heli.get_gun_pitch()
	_check(is_equal_approx(high, deg_to_rad(heli.gun_pitch_max)) and is_equal_approx(low, deg_to_rad(heli.gun_pitch_min)),
			"the gun elevates from %.0f° to %.0f°" % [rad_to_deg(low), rad_to_deg(high)])

	heli.set_turret(0.0, 0.0)
	player.use_chase_camera = false
	player._apply_vehicle_camera_offset()
	await _ticks(2)
	var gun_fwd := -heli.muzzle.global_transform.basis.z
	var cam_fwd := -player.camera.global_transform.basis.z
	_check(gun_fwd.angle_to(cam_fwd) < deg_to_rad(1.0) and player.camera.global_position.distance_to(heli.muzzle.global_position) < 2.0,
			"the gunner's sight sits on the gun, looking along it")
	player.use_chase_camera = true
	player._apply_vehicle_camera_offset()

	var foe := _make_contester(Teams.OPFOR, heli.muzzle.global_position + gun_fwd * 40.0)
	var foe_hc := HealthComponent.new()
	foe_hc.name = "HealthComponent"
	foe_hc.max_health = 1000.0
	foe.add_child(foe_hc)
	await _ticks(2)
	Sfx.enabled = true
	Sfx.reset_record()
	Input.action_press("fire")
	await _seconds(0.5)
	Input.action_release("fire")
	var hits := (foe_hc.max_health - foe_hc.current_health) / heli.gun_damage
	var expected := 0.5 / heli.gun_interval
	_check(hits >= expected - 2.0 and hits <= expected + 1.5, "holding fire sends 20 mm rounds at the target (%.0f hits, about %.0f expected)" % [hits, expected])
	_check(Sfx.count_of(Sfx.HELI_ROCKET_POD) == 0, "the gunner fires no rockets")
	Sfx.enabled = false
	foe.queue_free()


## The pilot's seat (moved to with the number key): the cyclic and the rockets, not the gun.
func _test_pilot() -> void:
	print("\n-- Pilot: the cyclic and the rockets, not the gun")
	_check(player.change_seat(HelicopterController.SEAT_PILOT) and heli.seat_of(player) == HelicopterController.SEAT_PILOT,
			"key 1 moves the gunner to the pilot's seat")
	var yaw := heli.get_turret_yaw()
	_mouse(Vector2(-20.0, 0.0))
	_check(heli.cyclic_roll > 0.0 and is_equal_approx(heli.get_turret_yaw(), yaw), "the pilot's mouse moves the cyclic, not the turret")
	Sfx.enabled = true
	Sfx.reset_record()
	Input.action_press("fire")
	await _ticks(3)
	Input.action_release("fire")
	_check(Sfx.count_of(Sfx.HELI_ROCKET_POD) >= 1 and Sfx.count_of(heli.gun_sound) == 0, "the pilot's fire button fires rockets, not the gun")
	Sfx.enabled = false
	player._exit_vehicle()
	await _ticks(2)


func _test_team_lock() -> void:
	print("\n-- Team lock: a crewed helicopter takes only its crew's team")
	var enemy := _make_actor(Teams.OPFOR)
	var friend := _make_actor(Teams.USMC)
	player._enter_vehicle(heli)
	_check(not heli.can_enter(enemy) and not heli.occupy(enemy, HelicopterController.SEAT_GUNNER), "an enemy can't join the crew")
	_check(heli.can_enter(friend) and heli.occupy(friend, HelicopterController.SEAT_GUNNER) and heli.crew_count() == 2,
			"a teammate takes the gunner's seat")
	_check(heli.free_seat() < 0 and not heli.can_enter(_make_actor(Teams.USMC)), "full with two")
	heli.leave(friend)
	player._exit_vehicle()
	_check(heli.team == Teams.NONE and heli.can_enter(enemy), "an empty helicopter is anyone's")
	enemy.queue_free()
	friend.queue_free()


func _test_death_frees_seat() -> void:
	print("\n-- A crew member killed aboard frees the seat")
	player._enter_vehicle(heli, HelicopterController.SEAT_GUNNER)
	var hc := player.find_child("HealthComponent", true, false) as HealthComponent
	hc.take_damage(hc.current_health, null)
	await _ticks(2)
	_check(heli.seat_of(player) < 0 and heli.crew_count() == 0, "the gunner's seat is free again")


## Puts the helicopter back on its pad, stopped.
func _set_down(xform: Transform3D) -> void:
	heli.freeze = true
	heli.global_transform = xform
	_teleport(heli, xform.origin)
	await _ticks(2)
	heli.freeze = false
	await _ticks(30)


## Mouse motion through the viewport, as the mouse would send it (see handling_test._mouse_y).
func _mouse(rel: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.relative = rel
	root.push_input(ev, true)
