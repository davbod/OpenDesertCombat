## DustTrail — the sand a vehicle throws up behind its wheels or tracks. One continuous emitter
## per given spot (the rear wheels, or the back of each track), particles in world space so the
## dust hangs where it was raised. It emits only while the vehicle is on the ground and moving
## faster than MIN_SPEED; how much it throws grows with speed up to FULL_SPEED.
##
## A vehicle makes its own in _ready with DustTrail.attach(self, spots). Ground contact: a tank's
## `on_ground`, else any VehicleWheel3D in contact. Off when FxPool.enabled is false, and skipped
## when the camera is farther than MAX_DISTANCE.
class_name DustTrail
extends Node3D

const MIN_SPEED: float = 1.5  ## m/s
const FULL_SPEED: float = 14.0  ## m/s: full amount from here
const MAX_DISTANCE: float = 900.0
const AMOUNT: int = 40  ## Per spot
const LIFETIME: float = 2.6
const CHECK_INTERVAL: float = 0.1

var vehicle: RigidBody3D = null
var emitters: Array[GPUParticles3D] = []
var wheels: Array[VehicleWheel3D] = []
var active: bool = false  ## Emitting now (tests read it)
var _check: float = 0.0


## Adds a trail to `vehicle`, one emitter at each of `spots` (vehicle-local, at ground level).
## Null when effects are off.
static func attach(vehicle_body: RigidBody3D, spots: Array[Vector3]) -> DustTrail:
	if not FxPool.enabled:
		return null
	var trail := DustTrail.new()
	trail.name = "DustTrail"
	trail.vehicle = vehicle_body
	for spot: Vector3 in spots:
		trail.emitters.append(_make_emitter(spot))
	vehicle_body.add_child(trail)
	return trail


## Adds a trail at the contact patch of each rearmost VehicleWheel3D of `vehicle` (forward is −Z,
## so the rear is the largest Z).
static func attach_to_wheels(vehicle_body: RigidBody3D) -> DustTrail:
	var rear: Array[VehicleWheel3D] = []
	var rear_z := -INF
	for child: Node in vehicle_body.get_children():
		var w := child as VehicleWheel3D
		if w == null:
			continue
		if w.position.z > rear_z + 0.05:
			rear_z = w.position.z
			rear.clear()
		if w.position.z > rear_z - 0.05:
			rear.append(w)
	var spots: Array[Vector3] = []
	for w: VehicleWheel3D in rear:
		spots.append(w.position + Vector3(0, -w.wheel_radius, 0.2))
	return attach(vehicle_body, spots) if not spots.is_empty() else null


func _ready() -> void:
	for e: GPUParticles3D in emitters:
		add_child(e)
	if vehicle:
		for child: Node in vehicle.get_children():
			if child is VehicleWheel3D:
				wheels.append(child as VehicleWheel3D)


func _physics_process(delta: float) -> void:
	_check -= delta
	if _check > 0.0:
		return
	_check = CHECK_INTERVAL
	update_now()


## Turns the emitters on or off for the vehicle's speed and ground contact (also callable by tests).
func update_now() -> void:
	if vehicle == null or not is_instance_valid(vehicle):
		return
	var v := vehicle.linear_velocity
	var speed := Vector2(v.x, v.z).length()
	var on := speed > MIN_SPEED and _grounded() \
			and GameplayAudio.listener_distance(self, vehicle.global_position) <= MAX_DISTANCE
	var ratio := clampf((speed - MIN_SPEED) / (FULL_SPEED - MIN_SPEED), 0.15, 1.0)
	for e: GPUParticles3D in emitters:
		e.emitting = on
		e.amount_ratio = ratio
	active = on


func _grounded() -> bool:
	if "on_ground" in vehicle:
		return bool(vehicle.get("on_ground"))
	for w: VehicleWheel3D in wheels:
		if w.is_in_contact():
			return true
	return wheels.is_empty()


static func _make_emitter(spot: Vector3) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "Dust"
	p.position = spot
	p.amount = AMOUNT
	p.lifetime = LIFETIME
	p.local_coords = false
	p.emitting = false
	p.visibility_aabb = AABB(Vector3(-40, -5, -40), Vector3(80, 30, 80))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.draw_pass_1 = FxPool._quad_mesh()
	p.material_override = FxPool._sprite_material(FxPool.DUST_COLOR)
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	m.emission_box_extents = Vector3(0.4, 0.1, 0.3)
	m.direction = Vector3(0, 1, 0.6)  # Up and back (+Z is the vehicle's rear)
	m.spread = 40.0
	m.initial_velocity_min = 0.6
	m.initial_velocity_max = 2.0
	m.gravity = Vector3(0, -0.4, 0)
	m.damping_min = 1.0
	m.damping_max = 2.0
	m.scale_min = 0.9
	m.scale_max = 2.0
	m.scale_curve = FxPool._grow_curve(0.35)
	m.angle_max = 360.0
	m.color_ramp = FxPool._fade_ramp()
	p.process_material = m
	return p
