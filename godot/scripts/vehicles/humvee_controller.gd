## Utility vehicle controller (wheeled 4×4).
## Uses Godot's VehicleBody3D. The front is -Z (front-wheel steering at -Z); positive steering
## turns those wheels toward -X, i.e. left when driving forward.
## Suspension and tyres are set on the wheels in humvee.tscn: suspension_max_force well above a
## wheel's share of the weight (at the 6,000 N default the springs saturate at rest and the body
## floats on them like a boat), wheel_roll_influence 1.0 so the tyre forces act at the contact
## patch below the lowered centre of mass (the body leans out of a turn, not into it), and
## wheel_friction_slip 1.2 (about 1 g of grip, so a hard throw slides), and dampers soft on
## compression and firm on rebound (1.5 / 5.5) so ground creases don't jolt the body into roll.
## The look is an M1025-style armament carrier built in code (HmmwvModel): the scene's BodyMesh
## and wheel Mesh nodes get their meshes in _ready. The roof gun is scenery for now (one seat).

extends VehicleBody3D
class_name HumveeController

@export var vehicle_name: String = "Utility Vehicle"
@export var max_engine_force: float = 3200.0
@export var max_brake_force: float = 80.0
@export var max_steer_angle: float = 0.45
@export var steer_speed: float = 3.5
@export var seat_positions: Array[Vector3] = [Vector3(-0.45, 0.65, -0.2)]
@export var chase_camera_offset: Vector3 = Vector3(0.0, 2.8, 7.5)

var is_occupied: bool = false
var team: int = Teams.NONE  ## Crew's team while occupied, NONE when empty
var occupant: Node3D = null  ## Driver/pilot while occupied
var current_steer: float = 0.0
var _drive_throttle: float = 0.0  ## Bot driver controls (drive())
var _drive_steer: float = 0.0
var _drive_brake: float = 0.0


func _ready() -> void:
	HmmwvModel.apply(self)
	VehicleEngineAudio.attach(self, VehicleEngineAudio.Kind.HMMWV)
	DustTrail.attach_to_wheels(self)


func _physics_process(delta: float) -> void:
	if not is_occupied:
		engine_force = 0.0
		brake = 15.0
		steering = move_toward(steering, 0.0, steer_speed * delta)
		return

	# Keys only for a person at the wheel; a bot drives through drive()
	var throttle := 0.0
	var target_steer := 0.0
	var braking := false
	if is_human(occupant):
		if Input.is_action_pressed("move_forward"):
			throttle = 1.0
		elif Input.is_action_pressed("move_backward"):
			throttle = -0.65
		if Input.is_action_pressed("move_left"):
			target_steer = max_steer_angle
		elif Input.is_action_pressed("move_right"):
			target_steer = -max_steer_angle
		braking = Input.is_action_pressed("jump")
	else:
		throttle = _drive_throttle if _drive_throttle >= 0.0 else _drive_throttle * 0.65
		target_steer = _drive_steer * max_steer_angle
		braking = _drive_brake > 0.0

	current_steer = move_toward(current_steer, target_steer, steer_speed * delta)
	steering = current_steer

	if braking:
		engine_force = 0.0
		brake = max_brake_force
	else:
		brake = 0.0
		# VehicleBody3D's engine pushes toward the body's +Z, but this vehicle's front (steering
		# wheels, seat, chase camera) is -Z like every other vehicle: forward is a negative force.
		engine_force = -throttle * max_engine_force


## One seat: anyone may take it while it's free.
func can_enter(_soldier: Node3D) -> bool:
	return not is_occupied


static func is_human(soldier: Node3D) -> bool:
	return soldier != null and is_instance_valid(soldier) and "is_bot" in soldier and not soldier.get("is_bot")


## Driver controls for a bot: throttle -1..1 (forward positive; reverse at 65 %), steer -1..1
## (left positive, as the A key), brake 0..1. They hold until the next call. Ignored while a
## person drives.
func drive(throttle: float, steer: float, brake_amount: float = 0.0) -> void:
	_drive_throttle = clampf(throttle, -1.0, 1.0)
	_drive_steer = clampf(steer, -1.0, 1.0)
	_drive_brake = clampf(brake_amount, 0.0, 1.0)


## Speed along the nose, m/s (negative reversing).
func forward_speed() -> float:
	return linear_velocity.dot(-global_transform.basis.z)


func enter_vehicle(player: Node3D) -> int:
	if is_occupied:
		return -1
	is_occupied = true
	team = Teams.of(player)
	occupant = player
	return 0


func exit_vehicle(player: Node3D) -> void:
	if player != occupant:
		return
	is_occupied = false
	team = Teams.NONE
	occupant = null
	_drive_throttle = 0.0
	_drive_steer = 0.0
	_drive_brake = 0.0
	engine_force = 0.0
	brake = 15.0
