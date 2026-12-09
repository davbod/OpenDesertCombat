## TankController — Tracks-based tank using RigidBody3D.
## The hull is frictionless (tank.tscn); the tracks are modelled here as forces at the centre of
## mass while the hull rests on the ground: drive (force- then power-limited, governed at
## max_speed), brakes that also hold the tank on a slope, sideways grip, and steering that
## commands a turn rate. Ground friction no longer decides whether the tank can move or turn.
## Turret yaw is driven by mouse X; barrel pitch by mouse Y (clamped). The occupant's camera
## rides on the turret (get_camera_mount): the chase view turns with the turret, the sight (V)
## with the gun.
## Left-click fires the main cannon (hitscan HE shell: direct hit + splash via Explosion);
## passengers supported via enter/exit contract.
## Armour (ArmourProfile): rifles never hurt it, heavy rounds take 50 hits, a launcher rocket 4
## on the front, 2 on the side, 1 up the rear or through the roof. Destroyed, it explodes: the
## crew dies and so does everyone within DEATH_BLAST_RADIUS; the wreck cannot be boarded.

extends RigidBody3D
class_name TankController

## --- Vehicle Contract ---
var vehicle_name: String = "Main Battle Tank"
## The gunner's eye sits SIGHT_OFFSET to the right of the barrel axis and a little above it, so the
## (thin) barrel is off to one side of the crosshair instead of covering it.
const SIGHT_OFFSET: float = 0.8  ## m right of the barrel axis
const SIGHT_HEIGHT: float = 0.8  ## m above the barrel axis: clear of the turret roof, so it never blocks the view down
const SIGHT_Z: float = -1.4  ## m, hull-frame: near the turret front (roof ends at -2.0), so only a steep look-down meets the roof
const BARREL_AXIS_Y: float = 1.1  ## m, hull-frame height of the barrel pivot at rest
var seat_positions: Array[Vector3] = [Vector3(SIGHT_OFFSET, BARREL_AXIS_Y + SIGHT_HEIGHT, SIGHT_Z)]
var chase_camera_offset: Vector3 = Vector3(SIGHT_OFFSET, 3.5, 9.0)
var is_occupied: bool = false
var team: int = Teams.NONE  ## Crew's team while occupied, NONE when empty

## --- Drive ---
@export var drive_force: float = 330000.0  ## N, tractive force at low speed (≈ 0.54 g: climbs ≈ 30° slopes)
@export var engine_power: float = 1100000.0  ## W (≈ 1,500 hp): above ~3.3 m/s the pull is power / speed
@export var max_speed: float = 17.0  ## m/s forward (≈ 61 km/h), governed
@export var max_reverse_speed: float = 7.0  ## m/s
@export var brake_force: float = 400000.0  ## N, off the throttle or against the direction of travel (≈ 0.65 g)
@export var track_grip: float = 0.9  ## Most sideways or slope-holding force the tracks give, × weight
@export var lateral_grip_rate: float = 8.0  ## 1/s, how fast sideways slip is cancelled
@export var ground_check_distance: float = 1.0  ## m below the hull origin (track bottoms are at 0.55)

## --- Steering ---
@export var pivot_turn_rate: float = 30.0  ## deg/s, full steer at a standstill
@export var max_speed_turn_rate: float = 15.0  ## deg/s, full steer at max_speed
@export var turn_torque: float = 400000.0  ## Nm, the most the tracks put into turning
@export var turn_response: float = 6.0  ## 1/s, how hard the tracks chase the commanded turn rate
@export var angular_damping_factor: float = 4.5  ## Pitch and roll damping (suspension)

## --- Turret ---
@export var barrel_pitch_min: float = -5.0   ## degrees, below horizontal
@export var barrel_pitch_max: float = 15.0   ## degrees, above horizontal
@export var turret_mouse_sensitivity: float = 0.0018
@export var turret_stabilized: bool = true  ## While crewed, the turret holds its world heading when the hull turns; only the mouse turns it

## --- Cannon ---
# Hitscan high-explosive shell: the body it hits takes cannon_damage, and a blast around the
# impact hurts infantry (and, a little, vehicles) nearby. The tracer is visual only.
const CANNON_HIT_MASK: int = 7  ## World (1) + Players (2) + Vehicles (4)

@export var cannon_damage: float = 250.0  ## Direct hit on a soldier or vehicle
@export var cannon_speed: float = 580.0  ## Tracer speed
@export var cannon_range: float = 1800.0
@export var fire_cooldown_time: float = 3.5
@export var splash_radius: float = 6.0
@export var splash_infantry_damage: float = 150.0  ## At the impact; falls off to 0 at splash_radius
@export var splash_vehicle_damage: float = 40.0  ## At the impact; falls off to 0 at splash_radius
@export var splash_impulse: float = 15000.0

## --- Armour and destruction ---
@export var armour: ArmourProfile = preload("res://data/armour/tank.tres")
const DEATH_BLAST_RADIUS: float = 5.0  ## m: everyone this close dies when the tank blows up
const DEATH_BLAST_INFANTRY: float = 1000000.0  ## Lethal right up to the edge of the blast, despite the falloff
const DEATH_BLAST_VEHICLE: float = 120.0  ## Unarmoured vehicles nearby; armour takes the HE share
const DEATH_BLAST_IMPULSE: float = 30000.0

const BRAKE_TIME: float = 0.1  ## s, time constant of the brakes below their force limit

var on_ground: bool = false  ## The tracks rest on the ground
var _fire_cooldown: float = 0.0
var _turret_yaw: float = 0.0
var _barrel_pitch: float = 0.0
var _last_hull_yaw: float = NAN  ## Hull heading at the last physics tick (NAN: start again)
var occupant: Node3D = null  ## Driver/pilot while occupied
var _chase_mount: Node3D = null
var _sight_mount: Node3D = null
var _cannon_scene: PackedScene = preload("res://scenes/weapons/cannon_shell.tscn")
var _wrecked: bool = false

@onready var turret_pivot: Node3D = $TurretPivot
@onready var barrel_pivot: Node3D = $TurretPivot/BarrelPivot
@onready var muzzle: Node3D = $TurretPivot/BarrelPivot/Muzzle


## ---- Vehicle Contract ------------------------------------------------

## Where the occupant's camera rides (PlayerController asks on entering and on V). The chase
## camera turns with the turret but not with the barrel, so you look where the gun points and
## the horizon stays put as it elevates; the sight turns and elevates with the gun. Both are
## children of the turret, so the turret stays the authority: no follow lag. With the turret
## centred and the barrel level their frames are the hull's, so chase_camera_offset and
## seat_positions keep their hull coordinates and swing with the turret from there.
func get_camera_mount(chase: bool) -> Node3D:
	return _chase_mount if chase else _sight_mount


func enter_vehicle(player: Node3D) -> int:
	if _wrecked:
		return -1
	is_occupied = true
	team = Teams.of(player)
	occupant = player
	return 0  # driver seat


func exit_vehicle(_player: Node3D) -> void:
	is_occupied = false
	team = Teams.NONE
	occupant = null


## ---- Input -----------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not is_occupied:
		return

	if event is InputEventMouseMotion:
		# The user's sensitivity multiplier and invert-Y on top of the tuned turret speed
		var relative := (event as InputEventMouseMotion).relative
		var user_settings := UserSettings.get_instance()
		var d: Vector2 = user_settings.look_delta(relative) if user_settings else relative
		_turret_yaw -= d.x * turret_mouse_sensitivity
		_barrel_pitch -= d.y * turret_mouse_sensitivity
		_barrel_pitch = clampf(
			_barrel_pitch,
			deg_to_rad(barrel_pitch_min),
			deg_to_rad(barrel_pitch_max)
		)
		if turret_pivot:
			turret_pivot.rotation.y = _turret_yaw
		if barrel_pivot:
			barrel_pivot.rotation.x = _barrel_pitch

	if event.is_action_pressed("fire") and _fire_cooldown <= 0.0:
		_fire_cannon()


## ---- Physics Process -------------------------------------------------

func _ready() -> void:
	# The tracks below are the tank's only drag and grip. Replace (not combine with) the
	# project's default damping, which would cap the top speed and fight the steering.
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp = 0.0

	# Camera mounts: placed so their frame is the hull's at rest (see get_camera_mount)
	VehicleEngineAudio.attach(self, VehicleEngineAudio.Kind.TANK)
	_chase_mount = _add_camera_mount(turret_pivot, "ChaseCameraMount", turret_pivot.position)
	_sight_mount = _add_camera_mount(barrel_pivot, "SightCameraMount",
			turret_pivot.position + barrel_pivot.position)
	var hc := get_node_or_null("HealthComponent") as HealthComponent
	if hc:
		hc.died.connect(_on_destroyed)


## A Node3D under `pivot` whose origin, at rest, is the hull's origin (`pivot_offset` is the
## pivot's rest position in the hull).
func _add_camera_mount(pivot: Node3D, mount_name: String, pivot_offset: Vector3) -> Node3D:
	var mount := Node3D.new()
	mount.name = mount_name
	mount.position = -pivot_offset
	pivot.add_child(mount)
	return mount


func _physics_process(delta: float) -> void:
	_fire_cooldown = maxf(0.0, _fire_cooldown - delta)

	# An empty tank keeps its brakes on, so it stays put (also on a slope)
	var throttle: float = 0.0
	var steer: float = 0.0
	if is_occupied and not _wrecked:
		throttle = Input.get_axis("move_backward", "move_forward")
		steer = Input.get_axis("move_right", "move_left")

	var b: Basis = global_transform.basis
	_stabilize_turret(b)
	on_ground = _tracks_on_ground(b)
	if on_ground:
		_apply_tracks(b, throttle, steer)

	# Damp pitch and roll (suspension); yaw is the steering's job
	var yaw_rate: float = angular_velocity.dot(b.y)
	var tilt_rate: Vector3 = angular_velocity - b.y * yaw_rate
	angular_velocity = b.y * yaw_rate + tilt_rate.lerp(Vector3.ZERO, angular_damping_factor * delta)

	# Keep tank upright (prevent tumbling)
	var up_error: Vector3 = b.y.cross(Vector3.UP)
	apply_torque(up_error * mass * 15.0)


## Turret stabiliser: while crewed, take the hull's change of heading off the turret's angle,
## so the gun (and the camera on it) keeps pointing where the mouse put it while the hull turns.
## An empty tank's turret stays fixed to the hull.
func _stabilize_turret(b: Basis) -> void:
	var hull_yaw := atan2(-b.z.x, -b.z.z)
	if not (turret_stabilized and is_occupied) or is_nan(_last_hull_yaw):
		_last_hull_yaw = hull_yaw
		return
	var turned := wrapf(hull_yaw - _last_hull_yaw, -PI, PI)
	_last_hull_yaw = hull_yaw
	if absf(turned) < 0.000001:
		return
	_turret_yaw = wrapf(_turret_yaw - turned, -PI, PI)
	if turret_pivot:
		turret_pivot.rotation.y = _turret_yaw


## Track forces at the centre of mass, in the hull's frame (the hull lies on the ground).
func _apply_tracks(b: Basis, throttle: float, steer: float) -> void:
	var forward: Vector3 = -b.z
	var right: Vector3 = b.x
	var gravity: Vector3 = get_gravity()
	var v_forward: float = linear_velocity.dot(forward)
	var v_right: float = linear_velocity.dot(right)

	# Along the hull: drive, or brake to a stop and hold against gravity (off the throttle, or
	# when the throttle is against the direction of travel)
	if absf(throttle) > 0.01 and v_forward * throttle > -0.5:
		var direction: float = signf(throttle)
		var speed: float = v_forward * direction
		var limit: float = max_speed if direction > 0.0 else max_reverse_speed
		var pull: float = drive_force * absf(throttle)
		if speed > 0.0:
			pull = minf(pull, engine_power / speed)
		if speed < limit:
			pull *= clampf(limit - speed, 0.0, 1.0)  # governor: fades out over the last 1 m/s
		else:
			pull = -minf(mass * (speed - limit) / BRAKE_TIME, brake_force)  # downhill: hold the limit
		apply_central_force(forward * direction * pull)
	else:
		var hold: float = -mass * (v_forward / BRAKE_TIME + gravity.dot(forward))
		apply_central_force(forward * clampf(hold, -brake_force, brake_force))

	# Sideways: grip cancels slip, and gravity across a slope
	var grip: float = -mass * (v_right * lateral_grip_rate + gravity.dot(right))
	var max_grip: float = track_grip * mass * gravity.length()
	apply_central_force(right * clampf(grip, -max_grip, max_grip))

	# Steering commands a turn rate, slower at speed; the yaw inertia turns it into a torque
	var up: Vector3 = b.y
	var speed_fraction: float = clampf(absf(v_forward) / max_speed, 0.0, 1.0)
	var target_rate: float = steer * deg_to_rad(lerpf(pivot_turn_rate, max_speed_turn_rate, speed_fraction))
	var yaw_inertia: float = 1.0 / maxf(up.dot(get_inverse_inertia_tensor() * up), 1e-9)
	var torque: float = yaw_inertia * (target_rate - angular_velocity.dot(up)) * turn_response
	apply_torque(up * clampf(torque, -turn_torque, turn_torque))


## True while the tracks rest on the ground (World layer) below the hull.
func _tracks_on_ground(b: Basis) -> bool:
	var query := PhysicsRayQueryParameters3D.create(global_position, global_position - b.y * ground_check_distance, 1)
	query.exclude = [get_rid()]
	return not get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## ---- Cannon Fire -----------------------------------------------------

## Where the gunner's eye is (the sight camera's rest position), in world space.
func get_sight_origin() -> Vector3:
	return _sight_mount.to_global(seat_positions[0]) if _sight_mount else muzzle.global_position


## The point under the crosshair: the sight line (the eye looking along the gun) meets World,
## Players or Vehicles, else its far end at cannon_range. A hit closer than the muzzle is
## ignored (the muzzle would be past it), so shots never turn back on the tank.
func get_aim_point() -> Vector3:
	var origin := get_sight_origin()
	var dir: Vector3 = -muzzle.global_transform.basis.z
	var far := origin + dir * cannon_range
	var query := PhysicsRayQueryParameters3D.create(origin, far, CANNON_HIT_MASK)
	query.exclude = [get_rid()]
	var result := get_world_3d().direct_space_state.intersect_ray(query)
	if result and (result.position - muzzle.global_position).dot(dir) > 1.0:
		return result.position
	return far


## Parallax correction: the shell leaves the muzzle for the aim point, so it lands where the
## crosshair points although the barrel is off to one side of the eye.
func get_shot_direction() -> Vector3:
	return (get_aim_point() - muzzle.global_position).normalized()


func _fire_cannon() -> void:
	_fire_cooldown = fire_cooldown_time
	if not muzzle:
		return
	Sfx.play_3d(self, Sfx.TANK_CANNON, muzzle.global_position)

	# Hitscan with fast projectile visualization
	var space_state := get_world_3d().direct_space_state
	var origin: Vector3 = muzzle.global_position
	var forward: Vector3 = get_shot_direction()
	var query := PhysicsRayQueryParameters3D.create(origin, origin + forward * cannon_range, CANNON_HIT_MASK)
	query.exclude = [get_rid()]
	var result := space_state.intersect_ray(query)

	var hit_pos: Vector3 = result.position if result else origin + forward * cannon_range

	# HE detonation: direct hit takes cannon_damage, the rest of the blast takes splash.
	# The occupant is the attacker, for friendly fire and kill credit.
	if result:
		Explosion.detonate(self, hit_pos, splash_radius, splash_vehicle_damage, splash_infantry_damage,
				splash_impulse, occupant, result.get("collider") as Object, cannon_damage, Damage.Kind.HE, forward)

	# Visual tracer that stops at the impact point
	var shell := _cannon_scene.instantiate() as CannonShell
	var scene_root: Node = get_tree().current_scene if get_tree().current_scene else get_tree().root
	scene_root.add_child(shell)
	shell.global_position = origin
	shell.max_distance = origin.distance_to(hit_pos)
	shell.launch(forward * cannon_speed, Vector3.ZERO, self)

	# Muzzle flash
	_spawn_muzzle_flash(origin)


func _spawn_muzzle_flash(pos: Vector3) -> void:
	var flash := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 1.2
	sphere.height = 2.4
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.75, 0.2, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.6, 0.1)
	mat.emission_energy_multiplier = 6.0
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sphere.material = mat
	flash.mesh = sphere
	var scene_root: Node = get_tree().current_scene if get_tree().current_scene else get_tree().root
	scene_root.add_child(flash)
	flash.global_position = pos
	var tween: Tween = flash.create_tween()
	tween.set_parallel(true)
	tween.tween_property(flash, "scale", Vector3.ONE * 2.5, 0.12)
	tween.tween_property(mat, "albedo_color:a", 0.0, 0.12)
	tween.chain().tween_callback(flash.queue_free)


## ---- Destruction ---------------------------------------------------------

## True once the tank has been destroyed: a wreck nobody can board or drive.
func is_wrecked() -> bool:
	return _wrecked


## The hull is gone: it blows up. The crew dies through PlayerController._on_vehicle_destroyed
## (connected when they boarded); the blast kills everyone within DEATH_BLAST_RADIUS whichever
## team they are on, so it is credited to nobody (an attacker's teammates would be spared).
func _on_destroyed(_attacker: Node3D) -> void:
	if _wrecked:
		return
	_wrecked = true
	_fire_cooldown = INF
	Explosion.detonate(self, global_position + global_transform.basis.y, DEATH_BLAST_RADIUS,
			DEATH_BLAST_VEHICLE, DEATH_BLAST_INFANTRY, DEATH_BLAST_IMPULSE, null)
	_scorch(self)


## Darkens every mesh of the wreck.
func _scorch(node: Node) -> void:
	for child in node.get_children():
		if child is MeshInstance3D:
			var mat := StandardMaterial3D.new()
			mat.albedo_color = Color(0.08, 0.08, 0.08)
			mat.roughness = 1.0
			(child as MeshInstance3D).material_override = mat
		_scorch(child)
