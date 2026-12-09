## ApcController — armoured personnel carrier: USMC AAVP7A1 (tracked; its look comes from
## Aavp7a1Model through code_model), OPFOR BTR-60PB (8x8, scene meshes).
## A VehicleBody3D tuned like the utility vehicle (see humvee_controller.gd), heavier and
## slower: 8 wheels on four axles (the front axle steers), a governor (max_speed), strong brakes.
## The AAVP7A1 runs on the same 8 wheels, hidden under its tracks: it steers like a wheeled
## vehicle for now (no pivot turns).
##
## Seats (indices): 0 driver, 1 gunner (the turret), 2..5 passengers (inside, they fire nothing).
## One API for humans and bots, none of it needs Input:
##   free_seat() -> int, occupy(soldier, seat) -> bool, leave(soldier), is_full(), occupants,
##   seat_count, occupant_changed(seat, soldier), drive(throttle, steer, brake) for the driver
##   seat, aim_at(point) and fire_gun() for the gunner seat.
## A human takes a seat with E (PlayerController -> enter_vehicle(): the first free seat, the
## driver's first), moves to another free seat with the number keys 1–6 (change_seat) and leaves with E; a human driver is read from the move keys and jump (brake),
## a human gunner turns the turret with the mouse and fires with the fire button. A seat held by
## anyone else (a bot, a test dummy) is driven through drive() / aim_at() / fire_gun().
## Only the owning team can board (owner_team). While empty the vehicle's `team` is NONE, like
## every other vehicle, so empty it can be shot by anybody.
## The turret is not stabilised: it turns with the hull. The gun fires along its barrel with the
## camera on the gun's axis in the sight view (V), so shots land where the sight points.

extends VehicleBody3D
class_name ApcController

signal occupant_changed(seat: int, soldier: Node3D)  ## soldier is null when the seat was vacated

const GROUP: StringName = &"apcs"  ## Every APC in the tree (BotTransport looks one up here)
const SEAT_DRIVER: int = 0
const SEAT_GUNNER: int = 1
const GUN_HIT_MASK: int = 7  ## World (1) + Players (2) + Vehicles (4)
const PARKED_BRAKE: float = 100.0  ## Brake with nobody driving: holds it on a slope (see max_brake_force)

## --- Vehicle contract (same names as the other vehicles) ---
@export var vehicle_name: String = "AAVP7A1"
@export_enum("Neutral", "USMC", "OPFOR") var owner_team: int = 1  ## Only this team may board
@export var seat_names: PackedStringArray = ["Driver", "Gunner", "Passenger", "Passenger", "Passenger", "Passenger"]
@export var seat_positions: Array[Vector3] = [
	Vector3(-0.6, 0.75, -1.6), Vector3(0.0, 1.45, -0.6),
	Vector3(-0.7, 0.55, 0.3), Vector3(0.7, 0.55, 0.3), Vector3(-0.7, 0.55, 1.5), Vector3(0.7, 0.55, 1.5)]
@export var chase_camera_offset: Vector3 = Vector3(0.0, 3.6, 9.5)
## A model built in code (a script with a static apply(vehicle)) that fills the scene's empty
## MeshInstance3D nodes in _ready; null when the scene carries its own meshes.
@export var code_model: GDScript = null

## --- Drive ---
@export var max_engine_force: float = 5200.0  ## N per wheel (all eight pull)
## Brake values are impulses per wheel per physics tick: deceleration ≈ force × 8 wheels × 60 / mass,
## so 250 is about 1 g for 12 tonnes
@export var max_brake_force: float = 250.0
@export var max_steer_angle: float = 0.5  ## rad at a standstill
@export var min_steer_angle: float = 0.16  ## rad at top speed (a hard throw at speed would roll it)
@export var steer_speed: float = 2.5
@export var max_speed: float = 25.0  ## m/s forward (90 km/h), governed
@export var max_reverse_speed: float = 8.0  ## m/s
@export var coast_brake: float = 12.0  ## Off the throttle with a driver: engine braking

## --- Turret and gun ---
@export var turret_mouse_sensitivity: float = 0.0018
@export var turret_slew_rate: float = 1.6  ## rad/s, for aim_at()
@export var gun_pitch_slew_rate: float = 1.0  ## rad/s, for aim_at()
@export var gun_pitch_min: float = -8.0  ## degrees below horizontal
@export var gun_pitch_max: float = 40.0
@export var gun_damage: float = 40.0
@export var gun_interval: float = 0.22
@export var gun_range: float = 1000.0
@export var gun_spread: float = 0.004  ## rad
@export var gun_sound: StringName = Sfx.JET_CANNON
@export var gun_sound_db: float = -5.0
@export var gun_kick_deg: float = Recoil.HEAVY_MG  ## The gunner's view kick per round (see Recoil)
## Hits to kill by kind and facing (Damage.deal): rifles never, heavy rounds 25, AT 2 / 1 / 1.
@export var armour: ArmourProfile = preload("res://data/armour/apc.tres")

var seat_count: int = 6
var occupants: Array[Node3D] = []  ## One entry per seat, null while free
var is_occupied: bool = false  ## Anybody aboard
var team: int = Teams.NONE  ## The crew's team while anybody is aboard, NONE when empty
var occupant: Node3D = null  ## The driver, else whoever is first aboard (the attacker for kill credit)
var current_steer: float = 0.0

var _throttle: float = 0.0
var _steer: float = 0.0
var _brake_in: float = 0.0
var _gun_cooldown: float = 0.0
var _turret_yaw: float = 0.0
var _gun_pitch: float = 0.0
var _aim_point: Vector3 = Vector3.ZERO
var _has_aim_point: bool = false
var _chase_mount: Node3D = null
var _sight_mount: Node3D = null
var _wrecked: bool = false

@onready var turret_pivot: Node3D = $TurretPivot
@onready var gun_pivot: Node3D = $TurretPivot/GunPivot
@onready var muzzle: Node3D = $TurretPivot/GunPivot/Muzzle
@onready var _health: HealthComponent = $HealthComponent


func _ready() -> void:
	add_to_group(GROUP)
	if code_model:
		code_model.call(&"apply", self)
	occupants.resize(seat_count)
	VehicleEngineAudio.attach(self, VehicleEngineAudio.Kind.APC)
	DustTrail.attach_to_wheels(self)
	_chase_mount = _add_camera_mount(turret_pivot, "ChaseCameraMount", turret_pivot.position)
	_sight_mount = _add_camera_mount(gun_pivot, "SightCameraMount", turret_pivot.position + gun_pivot.position)
	if _health:
		_health.died.connect(_on_destroyed)


## A Node3D under `pivot` whose origin, at rest, is the hull's origin: offsets given in hull
## coordinates then swing with the turret from there (as on the tank).
func _add_camera_mount(pivot: Node3D, mount_name: String, pivot_offset: Vector3) -> Node3D:
	var mount := Node3D.new()
	mount.name = mount_name
	mount.position = -pivot_offset
	pivot.add_child(mount)
	return mount


## ---- Seats --------------------------------------------------------------

## The first free seat (the driver's first), or -1 when full or wrecked.
func free_seat() -> int:
	_refresh_crew()
	if _wrecked:
		return -1
	for i in range(seat_count):
		if occupants[i] == null:
			return i
	return -1


func is_full() -> bool:
	return free_seat() < 0


## True once the hull has been destroyed (a wreck: nobody can board or drive it).
func is_wrecked() -> bool:
	return _wrecked


## The number of soldiers aboard.
func crew_count() -> int:
	_refresh_crew()
	var n := 0
	for s in occupants:
		if s != null:
			n += 1
	return n


## The seat `soldier` sits in, or -1.
func seat_of(soldier: Node3D) -> int:
	return occupants.find(soldier) if soldier != null else -1


func seat_name(seat: int) -> String:
	return seat_names[seat] if seat >= 0 and seat < seat_names.size() else "Seat"


## True when `soldier` may board now: their team owns the vehicle, it is not wrecked, and a
## seat is free.
func can_enter(soldier: Node3D) -> bool:
	return Teams.of(soldier) == owner_team and owner_team != Teams.NONE and free_seat() >= 0


## Seats `soldier` in `seat`. False (and nothing changes) for the wrong team, a bad or taken
## seat, a wreck, or a soldier who is already aboard.
func occupy(soldier: Node3D, seat: int) -> bool:
	if soldier == null or not is_instance_valid(soldier) or _wrecked:
		return false
	if seat < 0 or seat >= seat_count:
		return false
	_refresh_crew()
	if occupants[seat] != null or occupants.has(soldier):
		return false
	if Teams.of(soldier) != owner_team or owner_team == Teams.NONE:
		return false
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


## Moves `soldier`, already aboard, to `seat` (number keys 1–6 for a person). False, and
## nothing changes, when they are not aboard, the seat is out of range, taken or their own, or
## the vehicle is a wreck.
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


## A vacated seat lets go of its controls: the driver's pedals and wheel, the gunner's aim.
func _reset_seat(seat: int) -> void:
	if seat == SEAT_DRIVER:
		_throttle = 0.0
		_steer = 0.0
		_brake_in = 0.0
	if seat == SEAT_GUNNER:
		_has_aim_point = false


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
	var driver := occupants[SEAT_DRIVER]
	occupant = driver if driver != null else first
	is_occupied = first != null
	team = owner_team if is_occupied else Teams.NONE


## True for a soldier a person plays: the move keys and mouse reach this vehicle through Input
## only for them. A bot (or anything without `is_bot`) goes through drive() / aim_at() instead.
static func is_human(soldier: Node3D) -> bool:
	return soldier != null and is_instance_valid(soldier) and "is_bot" in soldier and not soldier.get("is_bot")


## What the HUD vehicle panel shows next to the speed: the seat of the person playing.
func get_hud_status() -> String:
	for i in range(occupants.size()):
		if is_human(occupants[i]):
			return seat_name(i)
	return ""


## ---- Camera -------------------------------------------------------------

## Mount for the camera of the person in `seat`: the gunner rides the turret (chase) or the gun
## (sight); everyone else the hull (null: PlayerController uses the vehicle itself).
func get_seat_camera_mount(seat: int, chase: bool) -> Node3D:
	if seat != SEAT_GUNNER:
		return null
	return _chase_mount if chase else _sight_mount


## The camera mount of the plain contract (used when a seat is unknown): the turret.
func get_camera_mount(chase: bool) -> Node3D:
	return _chase_mount if chase else _sight_mount


## ---- Driving ------------------------------------------------------------

## Driver controls for a bot: throttle -1..1 (forward positive), steer -1..1 (left positive,
## as the A key), brake 0..1. They hold until the next call. Ignored while a person drives.
func drive(throttle: float, steer: float, brake_amount: float = 0.0) -> void:
	_throttle = clampf(throttle, -1.0, 1.0)
	_steer = clampf(steer, -1.0, 1.0)
	_brake_in = clampf(brake_amount, 0.0, 1.0)


## Speed along the nose, m/s (negative reversing).
func forward_speed() -> float:
	return linear_velocity.dot(-global_transform.basis.z)


func _physics_process(delta: float) -> void:
	_gun_cooldown = maxf(0.0, _gun_cooldown - delta)
	_refresh_crew()
	var driver := occupants[SEAT_DRIVER]
	if _wrecked:
		engine_force = 0.0
		brake = max_brake_force
		return
	if is_human(driver):
		_throttle = Input.get_axis("move_backward", "move_forward")
		_steer = Input.get_axis("move_right", "move_left")
		_brake_in = 1.0 if Input.is_action_pressed("jump") else 0.0
	_apply_drive(delta, driver != null)
	_update_turret(delta)
	var gunner := occupants[SEAT_GUNNER]
	if is_human(gunner) and Input.is_action_pressed("fire"):
		fire_gun()


func _apply_drive(delta: float, has_driver: bool) -> void:
	if not has_driver:
		engine_force = 0.0
		brake = PARKED_BRAKE
		current_steer = move_toward(current_steer, 0.0, steer_speed * delta)
		steering = current_steer
		return
	var speed := forward_speed()
	var speed_fraction := clampf(absf(speed) / max_speed, 0.0, 1.0)
	var steer_limit := lerpf(max_steer_angle, min_steer_angle, speed_fraction)
	current_steer = move_toward(current_steer, _steer * steer_limit, steer_speed * delta)
	steering = current_steer

	var pull := 0.0
	var braking := _brake_in * max_brake_force
	if _throttle > 0.01:
		# VehicleBody3D pushes toward +Z; the nose is -Z, so forward is a negative force
		pull = _throttle * clampf((max_speed - speed) / 3.0, 0.0, 1.0)
		if speed < -1.0:
			braking = maxf(braking, max_brake_force * 0.6)  # the throttle against the roll: brake first
			pull = 0.0
	elif _throttle < -0.01:
		pull = _throttle * clampf((speed + max_reverse_speed) / 2.0, 0.0, 1.0)
		if speed > 1.0:
			braking = maxf(braking, max_brake_force * 0.6)
			pull = 0.0
	elif _brake_in <= 0.0:
		braking = coast_brake
	engine_force = 0.0 if _brake_in > 0.0 else -pull * max_engine_force
	brake = braking


## ---- Turret and gun -----------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventMouseMotion) or not is_human(occupants[SEAT_GUNNER]):
		return
	var relative := (event as InputEventMouseMotion).relative
	var user_settings := UserSettings.get_instance()
	var d: Vector2 = user_settings.look_delta(relative) if user_settings else relative
	_has_aim_point = false
	set_turret(_turret_yaw - d.x * turret_mouse_sensitivity, _gun_pitch - d.y * turret_mouse_sensitivity)


## Sets the turret's yaw (radians, 0 = along the hull, positive turns left; wraps, no limit)
## and the gun's elevation (radians, clamped to gun_pitch_min..max).
func set_turret(yaw: float, pitch: float) -> void:
	_turret_yaw = wrapf(yaw, -PI, PI)
	_gun_pitch = clampf(pitch, deg_to_rad(gun_pitch_min), deg_to_rad(gun_pitch_max))
	if turret_pivot:
		turret_pivot.rotation.y = _turret_yaw
	if gun_pivot:
		gun_pivot.rotation.x = _gun_pitch


func get_turret_yaw() -> float:
	return _turret_yaw


func get_gun_pitch() -> float:
	return _gun_pitch


## Asks the gunner seat's turret to slew onto a world point (bots). Held until the next call to
## set_turret or a mouse move.
func aim_at(point: Vector3) -> void:
	_aim_point = point
	_has_aim_point = true


## True when the gun points within `tolerance` radians of the point given to aim_at().
func is_aimed(tolerance: float = 0.03) -> bool:
	if not _has_aim_point:
		return false
	return (-muzzle.global_transform.basis.z).angle_to(_aim_point - muzzle.global_position) <= tolerance


func _update_turret(delta: float) -> void:
	if not _has_aim_point or is_human(occupants[SEAT_GUNNER]):
		return
	var local := global_transform.affine_inverse() * _aim_point - turret_pivot.position
	var yaw := atan2(-local.x, -local.z)
	var pitch := atan2(local.y - gun_pivot.position.y, Vector2(local.x, local.z).length())
	var yaw_step := wrapf(yaw - _turret_yaw, -PI, PI)
	var new_yaw := _turret_yaw + clampf(yaw_step, -turret_slew_rate * delta, turret_slew_rate * delta)
	var new_pitch := move_toward(_gun_pitch, pitch, gun_pitch_slew_rate * delta)
	set_turret(new_yaw, new_pitch)


## Fires one round along the barrel if the gun is ready. Returns whether it fired. The gunner
## is the attacker (kill credit, friendly fire); with nobody in the seat the vehicle is.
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
	var shooter: Node3D = occupants[SEAT_GUNNER] if occupants[SEAT_GUNNER] != null else self
	Sfx.play_3d(self, gun_sound, origin, gun_sound_db)
	Recoil.kick_view(shooter, gun_kick_deg)
	if result:
		var body: Object = result.get("collider")
		GameplayAudio.play_impact(self, result.position, body, -6.0)
		FxPool.impact(self, result.position, result.normal, body)
		Damage.deal(body, gun_damage, shooter, Damage.Kind.HEAVY, forward)  # 12.7 mm MG (AAVP7A1) / 14.5 mm MG (BTR-60PB)
	if TracerPool.enabled:
		var pool := TracerPool.pool_for(self)
		if pool:
			pool.fire(origin, end, owner_team)
	return true


## ---- Destruction --------------------------------------------------------

func _on_destroyed(attacker: Node3D) -> void:
	_wrecked = true
	engine_force = 0.0
	brake = max_brake_force
	_has_aim_point = false
	_scorch(self)
	# A person aboard dies through PlayerController._on_vehicle_destroyed (connected when they
	# boarded). Whoever is still seated after that has been told (bots, dummies) is killed or
	# thrown out with damage once this signal has gone round.
	_clear_crew.call_deferred(attacker)


func _clear_crew(attacker: Node3D) -> void:
	for i in range(occupants.size()):
		var s: Variant = occupants[i]
		if s == null or not is_instance_valid(s):
			continue
		var soldier := s as Node3D
		leave(soldier)
		var hc := soldier.find_child("HealthComponent", true, false) as HealthComponent
		if hc:
			hc.take_damage(hc.current_health, attacker)


## Darkens every mesh of the wreck.
func _scorch(node: Node) -> void:
	for child in node.get_children():
		if child is MeshInstance3D:
			var mat := StandardMaterial3D.new()
			mat.albedo_color = Color(0.08, 0.08, 0.08)
			mat.roughness = 1.0
			(child as MeshInstance3D).material_override = mat
		_scorch(child)
