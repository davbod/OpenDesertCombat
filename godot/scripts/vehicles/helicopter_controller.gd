## Helicopter Flight Controller
## Attached to a RigidBody3D representing the helicopter fuselage.
## Implements 6-DOF flight: collective (thrust), cyclic (pitch/roll via mouse),
## tail rotor (yaw), with drag, ground effect, and stability augmentation.
##
## A crew of two, as in the real attack helicopters: seat 0 the pilot, who flies and fires the
## wing rockets; seat 1 the gunner, who aims the chin turret with the mouse and fires its 20 mm
## cannon. The seats are the APC's API (occupy, leave, change_seat, number keys 1–2). A cold
## rotor takes rotor_spin_up_time (5 s) to come up to speed once a pilot is aboard: until then
## the collective stays at idle, which cannot lift the helicopter. The USMC's AH-1W is dressed
## in code (code_model: Ah1wModel); other scenes bring their own meshes.

extends RigidBody3D
class_name HelicopterController

signal occupant_changed(seat: int, soldier: Node3D)  ## soldier is null when the seat was vacated

const SEAT_PILOT: int = 0
const SEAT_GUNNER: int = 1
const GUN_HIT_MASK: int = 7  ## World (1) + Players (2) + Vehicles (4)

## --- Tuning Parameters ---

@export_group("Engine")
@export var max_thrust: float = 85000.0  ## Maximum upward force in Newtons (~1.73 TWR at 5000 kg)
@export var engine_spool_rate: float = 1.2  ## How fast engine RPM responds (0-1 per second)
@export var idle_thrust_fraction: float = 0.42  ## Fraction of max thrust at idle collective
@export var rotor_spin_up_time: float = 5.0  ## s from a stopped rotor to flying speed, with a pilot aboard
@export var rotor_spin_down_time: float = 20.0  ## s for a rotor at speed to stop with no pilot

@export_group("Cyclic (Pitch & Roll)")
@export var pitch_torque: float = 65000.0  ## Nm of torque for pitch
@export var roll_torque: float = 55000.0  ## Nm of torque for roll
@export var cyclic_sensitivity: float = 0.015  ## Mouse sensitivity for cyclic input
@export var max_cyclic_deflection: float = 1.0  ## Max normalized cyclic input (-1 to 1)

@export_group("Tail Rotor (Yaw)")
@export var yaw_torque: float = 35000.0  ## Nm of torque for yaw

@export_group("Stability")
@export var angular_damping_factor: float = 1.4  ## Extra angular damping multiplier
@export var auto_level_strength: float = 4500.0  ## Torque applied to return to level flight
@export var auto_level_deadzone: float = 0.08  ## Radians before auto-level kicks in

@export_group("Aerodynamics")
@export var drag_coefficient: float = 0.35  ## Translational drag
@export var ground_effect_height: float = 15.0  ## Height at which ground effect applies
@export var ground_effect_multiplier: float = 1.25  ## Thrust multiplier at ground level

@export_group("Vehicle")
@export var vehicle_name: String = "Attack Helicopter"
@export var seat_names: PackedStringArray = ["Pilot", "Gunner"]
@export var seat_positions: Array[Vector3] = [Vector3(0.0, 0.8, -1.6), Vector3(0.0, 0.55, -2.6)]
@export var chase_camera_offset: Vector3 = Vector3(0.0, 4.0, 13.0)
## A script whose static apply(vehicle) builds the meshes in _ready (the AH-1W: Ah1wModel)
@export var code_model: GDScript = null

@export_group("Rockets (pilot)")
@export var rocket_pods: Array[Vector3] = [Vector3(2.1, -0.25, -1.2), Vector3(-2.1, -0.25, -1.2)]  ## Fired from in turn
@export var rocket_interval: float = 0.22

@export_group("Chin gun (gunner)")
@export var turret_mouse_sensitivity: float = 0.0018
@export var turret_yaw_limit: float = 100.0  ## degrees either side of the nose
@export var gun_pitch_min: float = -50.0  ## degrees below horizontal
@export var gun_pitch_max: float = 10.0
@export var gun_damage: float = 18.0
@export var gun_interval: float = 0.082  ## s (≈ 730 rounds a minute)
@export var gun_range: float = 1000.0
@export var gun_spread: float = 0.006  ## rad
@export var gun_sound: StringName = Sfx.JET_CANNON
@export var gun_sound_db: float = -3.0
@export var gun_kick_deg: float = Recoil.HELI_GUN  ## The gunner's view kick per round (see Recoil)

var seat_count: int = 2
var occupants: Array[Node3D] = []  ## One entry per seat, null while free
var is_occupied: bool = false  ## Anybody aboard
var team: int = Teams.NONE  ## Crew's team while occupied, NONE when empty
var occupant: Node3D = null  ## The pilot, else whoever is aboard (rocket credit reads this)

## --- State ---

var engine_power: float = 0.0  ## Current engine power (0.0 - 1.0)
var rotor_rpm: float = 0.0  ## Rotor speed, 0 (stopped) to 1 (flying speed)
var collective_input: float = 0.0  ## Current collective (-0.3 - 1.0)
var cyclic_pitch: float = 0.0  ## Current cyclic pitch input (-1 to 1)
var cyclic_roll: float = 0.0  ## Current cyclic roll input (-1 to 1)
var yaw_input: float = 0.0  ## Current yaw input (-1 to 1)
var altitude_agl: float = 0.0  ## Height above ground level

## Rotor & weapon visuals
var rotor_speed: float = 0.0
var fire_cooldown: float = 0.0
var next_pod: int = 0
var rocket_scene: PackedScene = preload("res://scenes/weapons/rocket_projectile.tscn")
var _gun_cooldown: float = 0.0
var _turret_yaw: float = 0.0
var _gun_pitch: float = 0.0
var _chase_mount: Node3D = null
var _sight_mount: Node3D = null
var _wrecked: bool = false
@onready var rotor_node: Node3D = $RotorPivot if has_node("RotorPivot") else null
@onready var tail_rotor_node: Node3D = $TailRotorPivot if has_node("TailRotorPivot") else null
@onready var turret_pivot: Node3D = $TurretPivot
@onready var gun_pivot: Node3D = $TurretPivot/GunPivot
@onready var muzzle: Node3D = $TurretPivot/GunPivot/Muzzle
@onready var _health: HealthComponent = $HealthComponent if has_node("HealthComponent") else null


func _ready() -> void:
	mass = 5000.0
	gravity_scale = 1.0
	linear_damp = 0.1
	angular_damp = 0.5
	if code_model:
		code_model.call(&"apply", self)
	occupants.resize(seat_count)
	VehicleEngineAudio.attach(self, VehicleEngineAudio.Kind.HELICOPTER)
	var turret_at := turret_pivot.position
	# The gunner's chase camera swings and dips with the gun, offsets in hull coordinates from
	# the hull's origin; the sight sits just over the barrels, looking along them.
	_chase_mount = _add_camera_mount(gun_pivot, "ChaseCameraMount", -(turret_at + gun_pivot.position))
	_sight_mount = _add_camera_mount(gun_pivot, "SightCameraMount", Vector3(0.0, 0.3, -0.2) - seat_positions[SEAT_GUNNER])
	if _health:
		_health.died.connect(_on_destroyed)


func _add_camera_mount(pivot: Node3D, mount_name: String, at: Vector3) -> Node3D:
	var mount := Node3D.new()
	mount.name = mount_name
	mount.position = at
	pivot.add_child(mount)
	return mount


## ---- Seats --------------------------------------------------------------

## The first free seat (the pilot's first), or -1 when full or wrecked.
func free_seat() -> int:
	_refresh_crew()
	if _wrecked:
		return -1
	for i in range(seat_count):
		if occupants[i] == null:
			return i
	return -1


func is_wrecked() -> bool:
	return _wrecked


func crew_count() -> int:
	_refresh_crew()
	var n := 0
	for s in occupants:
		if s != null:
			n += 1
	return n


func seat_of(soldier: Node3D) -> int:
	return occupants.find(soldier) if soldier != null else -1


func seat_name(seat: int) -> String:
	return seat_names[seat] if seat >= 0 and seat < seat_names.size() else "Seat"


## True when `soldier` may board now: a seat is free, it is not a wreck, and nobody of the other
## team is aboard (an empty helicopter is anyone's).
func can_enter(soldier: Node3D) -> bool:
	return free_seat() >= 0 and (team == Teams.NONE or Teams.of(soldier) == team)


## Seats `soldier` in `seat`. False (and nothing changes) for a bad or taken seat, a wreck, a
## soldier already aboard, or one whose team is not the crew's.
func occupy(soldier: Node3D, seat: int) -> bool:
	if soldier == null or not is_instance_valid(soldier) or _wrecked:
		return false
	if seat < 0 or seat >= seat_count:
		return false
	_refresh_crew()
	if occupants[seat] != null or occupants.has(soldier):
		return false
	if team != Teams.NONE and Teams.of(soldier) != team:
		return false
	if team == Teams.NONE:
		team = Teams.of(soldier)
	occupants[seat] = soldier
	soldier.tree_exiting.connect(leave.bind(soldier), CONNECT_ONE_SHOT)  # A soldier freed aboard frees the seat
	_refresh_crew()
	occupant_changed.emit(seat, soldier)
	return true


## Takes `soldier` out of whatever seat they hold (a no-op when they are not aboard).
func leave(soldier: Node3D) -> void:
	var seat := seat_of(soldier)
	if seat < 0:
		return
	occupants[seat] = null
	if soldier.tree_exiting.is_connected(leave.bind(soldier)):
		soldier.tree_exiting.disconnect(leave.bind(soldier))
	_reset_seat(seat)
	_refresh_crew()
	occupant_changed.emit(seat, null)


## Moves `soldier`, already aboard, to `seat` (number keys 1–2 for a person). False, and nothing
## changes, when they are not aboard, the seat is out of range, taken or their own, or a wreck.
func change_seat(soldier: Node3D, seat: int) -> bool:
	var from := seat_of(soldier)
	if from < 0 or _wrecked or seat < 0 or seat >= seat_count or seat == from:
		return false
	_refresh_crew()
	if occupants[seat] != null:
		return false
	occupants[from] = null
	_reset_seat(from)
	occupants[seat] = soldier
	_refresh_crew()
	occupant_changed.emit(from, null)
	occupant_changed.emit(seat, soldier)
	return true


## A vacated pilot's seat lets go of the controls.
func _reset_seat(seat: int) -> void:
	if seat == SEAT_PILOT:
		collective_input = 0.0
		cyclic_pitch = 0.0
		cyclic_roll = 0.0
		yaw_input = 0.0


## Vehicle contract, called by PlayerController: the seat taken (first free), or -1 if refused.
func enter_vehicle(player: Node3D) -> int:
	var seat := free_seat()
	if seat < 0 or not occupy(player, seat):
		return -1
	return seat


func exit_vehicle(player: Node3D) -> void:
	leave(player)


func _refresh_crew() -> void:
	var first: Node3D = null
	for s in occupants:
		if s != null:
			first = s
			break
	var pilot := occupants[SEAT_PILOT] if occupants.size() > SEAT_PILOT else null
	occupant = pilot if pilot != null else first
	is_occupied = first != null
	if not is_occupied:
		team = Teams.NONE


## True for a soldier a person plays: the keys and mouse reach this helicopter through Input
## only for the seat they hold.
static func is_human(soldier: Node3D) -> bool:
	return soldier != null and is_instance_valid(soldier) and "is_bot" in soldier and not soldier.get("is_bot")


func _pilot() -> Node3D:
	return occupants[SEAT_PILOT] if occupants.size() > SEAT_PILOT else null


func _gunner() -> Node3D:
	return occupants[SEAT_GUNNER] if occupants.size() > SEAT_GUNNER else null


## True once the rotor is up to flying speed: the collective answers.
func is_spun_up() -> bool:
	return rotor_rpm >= 1.0


## What the HUD vehicle panel shows next to the speed: the person's seat, and the rotor while it
## spins up.
func get_hud_status() -> String:
	for i in range(occupants.size()):
		if is_human(occupants[i]):
			if not is_spun_up() and not _wrecked:
				return "%s   ·   rotor spinning up %d %%" % [seat_name(i), int(rotor_rpm * 100.0)]
			return seat_name(i)
	return ""


## ---- Camera -------------------------------------------------------------

## The gunner's camera rides the chin gun (chase view or sight); the pilot's the hull (null).
func get_seat_camera_mount(seat: int, chase: bool) -> Node3D:
	if seat != SEAT_GUNNER:
		return null
	return _chase_mount if chase else _sight_mount


## ---- Input --------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventMouseMotion):
		return
	var relative := (event as InputEventMouseMotion).relative
	var user_settings := UserSettings.get_instance()
	var d: Vector2 = user_settings.look_delta(relative) if user_settings else relative
	# Mouse controls cyclic (pitch and roll) for a person flying, with the user's sensitivity
	# multiplier and invert-Y on top of the tuned cyclic_sensitivity; the chin gun for a person
	# in the gunner's seat
	if is_human(_pilot()):
		cyclic_pitch = clampf(cyclic_pitch + d.y * cyclic_sensitivity, -max_cyclic_deflection, max_cyclic_deflection)
		cyclic_roll = clampf(cyclic_roll - d.x * cyclic_sensitivity, -max_cyclic_deflection, max_cyclic_deflection)
	elif is_human(_gunner()):
		set_turret(_turret_yaw - d.x * turret_mouse_sensitivity, _gun_pitch - d.y * turret_mouse_sensitivity)


## ---- Flight -------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_update_altitude()
	fire_cooldown = maxf(0.0, fire_cooldown - delta)
	_gun_cooldown = maxf(0.0, _gun_cooldown - delta)
	_refresh_crew()
	var pilot := _pilot()
	var flying := pilot != null and not _wrecked

	if flying:
		rotor_rpm = move_toward(rotor_rpm, 1.0, delta / rotor_spin_up_time)
	else:
		rotor_rpm = move_toward(rotor_rpm, 0.0, delta / rotor_spin_down_time)

	if not flying:
		engine_power = move_toward(engine_power, 0.0, engine_spool_rate * 0.3 * delta)
		_update_rotor(delta)
		_gunner_fires()
		return

	# --- Read Inputs (a person in the pilot's seat) ---
	if is_human(pilot):
		collective_input = 0.0
		if Input.is_action_pressed("heli_collective_up"):
			collective_input = 1.0
		elif Input.is_action_pressed("heli_collective_down"):
			collective_input = -0.35

		# Right-handed Y-up: +Y torque yaws nose left (-Z toward -X), -Y torque yaws nose right
		yaw_input = 0.0
		if Input.is_action_pressed("heli_yaw_left"):
			yaw_input = 1.0
		elif Input.is_action_pressed("heli_yaw_right"):
			yaw_input = -1.0

	# --- Engine Power ---
	# Spinning up, the engine follows the rotor at idle and the collective does nothing
	var target_power: float = idle_thrust_fraction * rotor_rpm
	if is_spun_up():
		target_power = idle_thrust_fraction + (1.0 - idle_thrust_fraction) * maxf(collective_input, 0.0)
		if collective_input < 0.0:
			target_power = idle_thrust_fraction * 0.5
	engine_power = move_toward(engine_power, target_power, engine_spool_rate * delta)

	# --- Ground Effect ---
	var ground_effect: float = 1.0
	if altitude_agl < ground_effect_height:
		var factor: float = 1.0 - (altitude_agl / ground_effect_height)
		ground_effect = lerpf(1.0, ground_effect_multiplier, factor * factor)

	# --- Thrust (Collective along local +Y) ---
	var thrust_magnitude: float = max_thrust * engine_power * ground_effect
	var thrust_direction: Vector3 = transform.basis.y
	apply_central_force(thrust_direction * thrust_magnitude)

	# --- Cyclic (Pitch around local X, Roll around local Z) and Yaw (Tail Rotor around local Y),
	# with the rotors' authority growing as they come up to speed ---
	apply_torque(transform.basis.x * cyclic_pitch * pitch_torque * rotor_rpm)
	apply_torque(transform.basis.z * cyclic_roll * roll_torque * rotor_rpm)
	apply_torque(transform.basis.y * yaw_input * yaw_torque * rotor_rpm)

	# --- Aerodynamic Drag ---
	var velocity_sq: float = linear_velocity.length_squared()
	if velocity_sq > 0.1:
		var drag_force: Vector3 = -linear_velocity.normalized() * velocity_sq * drag_coefficient
		apply_central_force(drag_force)

	# --- Angular Damping (Stability Augmentation) ---
	apply_torque(-angular_velocity * angular_damping_factor * mass)

	# --- Auto-Level (gentle return toward level when no cyclic input) ---
	if absf(cyclic_pitch) < 0.05 and absf(cyclic_roll) < 0.05:
		_apply_auto_level()

	# --- Decay cyclic input smoothly ---
	cyclic_pitch = move_toward(cyclic_pitch, 0.0, 6.0 * delta)
	cyclic_roll = move_toward(cyclic_roll, 0.0, 6.0 * delta)

	_update_rotor(delta)

	if is_human(pilot) and Input.is_action_pressed("fire") and fire_cooldown <= 0.0:
		_fire_hydra_rocket()
		fire_cooldown = rocket_interval
	_gunner_fires()


func _gunner_fires() -> void:
	if is_human(_gunner()) and Input.is_action_pressed("fire"):
		fire_gun()


## One rocket from the next wing pod, along the nose. The pilot is the attacker.
func _fire_hydra_rocket() -> void:
	var rocket := rocket_scene.instantiate() as RocketProjectile
	var scene_root: Node = get_tree().current_scene if get_tree().current_scene else get_tree().root
	scene_root.add_child(rocket)
	var pod_offset: Vector3 = rocket_pods[next_pod % rocket_pods.size()]
	next_pod = (next_pod + 1) % rocket_pods.size()
	rocket.global_position = to_global(pod_offset)
	var forward_dir := -transform.basis.z
	rocket.launch(forward_dir, linear_velocity, self)
	Sfx.play_3d(self, Sfx.HELI_ROCKET_POD, rocket.global_position)
	Recoil.kick_view(occupant, Recoil.HELI_ROCKET)


## ---- Chin gun -----------------------------------------------------------

## Sets the turret's yaw (radians, 0 = along the nose, positive turns left) and the gun's
## elevation (radians), each clamped to the turret's limits.
func set_turret(yaw: float, pitch: float) -> void:
	var yaw_max := deg_to_rad(turret_yaw_limit)
	_turret_yaw = clampf(yaw, -yaw_max, yaw_max)
	_gun_pitch = clampf(pitch, deg_to_rad(gun_pitch_min), deg_to_rad(gun_pitch_max))
	if turret_pivot:
		turret_pivot.rotation.y = _turret_yaw
	if gun_pivot:
		gun_pivot.rotation.x = _gun_pitch


func get_turret_yaw() -> float:
	return _turret_yaw


func get_gun_pitch() -> float:
	return _gun_pitch


## Fires one round along the barrels if the gun is ready. Returns whether it fired. The gunner is
## the attacker (kill credit, friendly fire); with nobody in the seat the helicopter is.
func fire_gun() -> bool:
	if _gun_cooldown > 0.0 or _wrecked or not muzzle:
		return false
	_gun_cooldown = gun_interval
	var b := muzzle.global_transform.basis
	var forward := -b.z
	forward = forward.rotated(b.x, randf_range(-gun_spread, gun_spread))
	forward = forward.rotated(b.y, randf_range(-gun_spread, gun_spread))
	var origin := muzzle.global_position
	var query := PhysicsRayQueryParameters3D.create(origin, origin + forward * gun_range, GUN_HIT_MASK)
	query.exclude = [get_rid()]
	var result := get_world_3d().direct_space_state.intersect_ray(query)
	var end: Vector3 = result.position if result else origin + forward * gun_range
	var shooter: Node3D = _gunner() if _gunner() != null else self
	Sfx.play_3d(self, gun_sound, origin, gun_sound_db)
	Recoil.kick_view(shooter, gun_kick_deg)
	if result:
		var body: Object = result.get("collider")
		GameplayAudio.play_impact(self, result.position, body, -6.0)
		FxPool.impact(self, result.position, result.normal, body)
		Damage.deal(body, gun_damage, shooter, Damage.Kind.HEAVY, forward)  # 20 mm cannon
	if TracerPool.enabled:
		var pool := TracerPool.pool_for(self)
		if pool:
			pool.fire(origin, end, team)
	return true


func _update_altitude() -> void:
	var space_state := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(
		global_position,
		global_position + Vector3.DOWN * 500.0,
		1  # Layer 1 = World
	)
	query.exclude = [get_rid()]
	var result := space_state.intersect_ray(query)
	if result:
		altitude_agl = maxf(0.0, global_position.y - result.position.y)
	else:
		altitude_agl = 500.0


func _apply_auto_level() -> void:
	var current_up: Vector3 = transform.basis.y
	var world_up := Vector3.UP
	var cross := current_up.cross(world_up)
	var dot := clampf(current_up.dot(world_up), -1.0, 1.0)

	if cross.length() > auto_level_deadzone:
		var correction_torque := cross.normalized() * auto_level_strength * (1.0 - dot)
		apply_torque(correction_torque)


func _update_rotor(delta: float) -> void:
	var target_rotor_speed: float = engine_power * 2000.0
	rotor_speed = move_toward(rotor_speed, target_rotor_speed, 800.0 * delta)
	if rotor_node:
		rotor_node.rotate_y(deg_to_rad(rotor_speed * delta))
	if tail_rotor_node:
		tail_rotor_node.rotate_x(deg_to_rad(rotor_speed * 1.5 * delta))


## ---- Destruction --------------------------------------------------------

## A wreck: nobody can board, nothing flies or fires. A person aboard dies through
## PlayerController._on_vehicle_destroyed; anyone else still seated is let go afterwards.
func _on_destroyed(_attacker: Node3D) -> void:
	_wrecked = true
	_clear_crew.call_deferred()


func _clear_crew() -> void:
	for s: Node3D in occupants.duplicate():
		if s != null and is_instance_valid(s):
			leave(s)
