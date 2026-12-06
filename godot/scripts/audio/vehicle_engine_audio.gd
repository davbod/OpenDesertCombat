## VehicleEngineAudio — the engine loop of one vehicle, a child node of it.
##
## The loop plays while the vehicle is crewed or moving (rotor: while the engine turns), only
## when the camera is within range, and never once its HealthComponent says it is dead. Volume
## and pitch follow speed (ground vehicles), engine power (helicopter) or throttle (jet). The
## loop player is made when the sound starts and freed when it stops, so an idle map holds none.
## A vehicle that is destroyed while this node watches it also gets one big explosion.

class_name VehicleEngineAudio
extends Node

enum Kind { TANK, HMMWV, HELICOPTER, JET, APC }

const GROUND_RANGE: float = 150.0
const AIR_RANGE: float = 250.0
const MOVING_SPEED: float = 1.0  ## m/s: a coasting or rolling vehicle still makes noise
const FOLLOW_RATE: float = 6.0  ## 1/s, how fast volume and pitch follow

var kind: Kind = Kind.TANK
var vehicle: Node3D = null
var loop_player: AudioStreamPlayer3D = null
var intensity: float = 0.0  ## 0..1, smoothed
var _health: HealthComponent = null
var _blast_done: bool = false


## Adds an engine to `vehicle_node`; returns it.
static func attach(vehicle_node: Node3D, engine_kind: Kind) -> VehicleEngineAudio:
	var node := VehicleEngineAudio.new()
	node.name = "EngineAudio"
	node.kind = engine_kind
	node.vehicle = vehicle_node
	vehicle_node.add_child(node)
	return node


func _ready() -> void:
	_health = vehicle.find_child("HealthComponent", true, false) as HealthComponent if vehicle else null
	if _health:
		_health.died.connect(_on_died)


func is_playing_loop() -> bool:
	return loop_player != null and is_instance_valid(loop_player)


func _physics_process(delta: float) -> void:
	if vehicle == null:
		return
	var target := _target_intensity()
	var wanted := target > 0.0 and not _is_destroyed() and Sfx.enabled
	if wanted:
		var range_m := AIR_RANGE if kind == Kind.HELICOPTER or kind == Kind.JET else GROUND_RANGE
		wanted = GameplayAudio.listener_distance(vehicle, vehicle.global_position) <= range_m
	if not wanted:
		_stop()
		intensity = 0.0
		return
	if not is_playing_loop():
		loop_player = Sfx.make_loop_player(vehicle, _loop_id())
		if loop_player == null:
			return
	intensity = lerpf(intensity, target, clampf(FOLLOW_RATE * delta, 0.0, 1.0))
	loop_player.volume_db = lerpf(-14.0, 0.0, intensity)
	loop_player.pitch_scale = pitch_for(kind, intensity)


static func pitch_for(engine_kind: Kind, level: float) -> float:
	match engine_kind:
		Kind.TANK:
			return lerpf(0.75, 1.25, level)
		Kind.HMMWV:
			return lerpf(0.7, 1.4, level)
		Kind.APC:
			return lerpf(0.5, 0.95, level)  # The utility vehicle's loop, lower: a heavier engine
		Kind.HELICOPTER:
			return lerpf(0.85, 1.15, level)
		_:
			return lerpf(0.8, 1.3, level)


func _loop_id() -> StringName:
	match kind:
		Kind.TANK:
			return Sfx.LOOP_TANK_ENGINE
		Kind.HMMWV, Kind.APC:
			return Sfx.LOOP_HMMWV_ENGINE
		Kind.HELICOPTER:
			return Sfx.LOOP_HELI_ROTOR
		_:
			return Sfx.LOOP_JET_ENGINE


## 0 = silent (engine off), else 0.1..1 by speed, engine power or throttle.
func _target_intensity() -> float:
	var occupied: bool = vehicle.get("is_occupied") == true
	var speed := 0.0
	if vehicle is RigidBody3D:
		speed = (vehicle as RigidBody3D).linear_velocity.length()
	match kind:
		Kind.HELICOPTER:
			var power: float = vehicle.get("engine_power")
			return clampf(power, 0.1, 1.0) if power > 0.05 else 0.0
		Kind.JET:
			var throttle: float = vehicle.get("throttle")
			if occupied or throttle > 0.02 or speed > MOVING_SPEED:
				return clampf(maxf(throttle, speed / 250.0), 0.15, 1.0)
			return 0.0
		Kind.TANK:
			return _ground_intensity(occupied, speed, 17.0)
		Kind.APC:
			return _ground_intensity(occupied, speed, 25.0)
		_:
			return _ground_intensity(occupied, speed, 25.0)


static func _ground_intensity(occupied: bool, speed: float, top_speed: float) -> float:
	if not occupied and speed <= MOVING_SPEED:
		return 0.0
	return clampf(speed / top_speed, 0.1, 1.0)


func _is_destroyed() -> bool:
	return _health != null and is_instance_valid(_health) and _health.is_dead()


func _stop() -> void:
	if is_playing_loop():
		loop_player.stop()
		loop_player.queue_free()
	loop_player = null


func _on_died(_attacker: Node3D) -> void:
	_stop()
	if not _blast_done and vehicle and vehicle.is_inside_tree():
		_blast_done = true
		Sfx.play_3d(vehicle, Sfx.EXPLOSION_HEAVY, vehicle.global_position)


func _exit_tree() -> void:
	_stop()
