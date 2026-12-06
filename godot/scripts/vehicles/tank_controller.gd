## TankController — Tracks-based tank using RigidBody3D.
## The hull is frictionless (tank.tscn); the tracks are modelled here as forces at the centre of
## mass while the hull rests on the ground: drive (force- then power-limited, governed at
## max_speed), brakes that also hold the tank on a slope, sideways grip, and steering that
## commands a turn rate. Ground friction no longer decides whether the tank can move or turn.
## Turret yaw is driven by mouse X; barrel pitch by mouse Y (clamped). The occupant's camera
## rides on the turret (get_camera_mount): the chase view turns with the turret, the sight (V)
## with the gun.
## Crew (seats, keys 1–2 to change): the **driver** (seat 0) drives, aims the turret, fires the
## main gun (left mouse) and the coaxial 7.62 mm machine gun (right mouse), and picks the shell
## with B: 20 HE (blast) and 20 AP (an anti-armour hit, almost no blast). The **roof gunner**
## (seat 1) works a 12.7 mm machine gun on its own mount on the turret roof and stands exposed:
## rifles can hit them (SeatHitbox). Parked in a friendly flag or base zone, the tank takes on a
## shell every refill_interval. Each main-gun shot slides the tank about 30 cm back against the
## gun and rocks it. Bots use the same seats and the calls fire_cannon(), fire_coax(),
## fire_roof_gun() and set_roof_gun().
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
## Roof gun mount on the turret roof, left of centre (the sight is on the right), in the
## turret's frame; the roof gunner's eye sits behind and above it.
const ROOF_MOUNT: Vector3 = Vector3(-0.6, 0.375, 0.4)
const ROOF_GUN_HEIGHT: float = 0.55  ## m above the roof: the gun's pivot
const ROOF_EYE: Vector3 = Vector3(0.0, 0.85, 0.75)  ## From the roof mount, at rest
const TURRET_REST: Vector3 = Vector3(0.0, 1.0, -0.6)  ## TurretPivot's position in tank.tscn
signal occupant_changed(seat: int, soldier: Node3D)  ## soldier is null when the seat was vacated
const SEAT_DRIVER: int = 0
const SEAT_ROOF: int = 1
var seat_names: PackedStringArray = ["Driver", "Roof gunner"]
var seat_count: int = 2
var seat_positions: Array[Vector3] = [Vector3(SIGHT_OFFSET, BARREL_AXIS_Y + SIGHT_HEIGHT, SIGHT_Z),
		TURRET_REST + ROOF_MOUNT + ROOF_EYE]
var chase_camera_offset: Vector3 = Vector3(SIGHT_OFFSET, 3.5, 9.0)
var occupants: Array[Node3D] = []  ## One entry per seat, null while free
var is_occupied: bool = false  ## Anybody aboard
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
@export var turret_slew_rate: float = 40.0  ## deg/s, how fast a bot turns the turret (aim_at)
@export var barrel_slew_rate: float = 20.0  ## deg/s, how fast a bot elevates the gun
@export var turret_stabilized: bool = true  ## While crewed, the turret holds its world heading when the hull turns; only the mouse turns it

## --- Cannon ---
# Hitscan high-explosive shell: the body it hits takes cannon_damage, and a blast around the
# impact hurts infantry (and, a little, vehicles) nearby. The tracer is visual only.
const CANNON_HIT_MASK: int = 7  ## World (1) + Players (2) + Vehicles (4)

@export var cannon_damage: float = 250.0  ## Direct hit on a soldier or vehicle
@export var cannon_speed: float = 580.0  ## Tracer speed
@export var cannon_range: float = 1800.0
@export var fire_cooldown_time: float = 3.5
@export var splash_radius: float = 5.0  ## HE shell
@export var splash_infantry_damage: float = 200.0  ## At the impact; falls off to 0 at splash_radius (kills within ≈ 2.5 m)
@export var splash_vehicle_damage: float = 40.0  ## At the impact; falls off to 0 at splash_radius
@export var splash_impulse: float = 15000.0

## --- Shells: HE (blast) and AP (anti-armour, Damage.Kind.AT); B switches ---
enum Shell { HE, AP }
const SHELL_NAMES: Dictionary = {Shell.HE: "HE", Shell.AP: "AP"}
@export var he_capacity: int = 20
@export var ap_capacity: int = 20
@export var ap_damage: float = 300.0  ## Direct hit on a soldier or an unarmoured vehicle (armour: an AT hit)
@export var ap_splash_radius: float = 1.5
@export var ap_splash_infantry_damage: float = 60.0
@export var refill_interval: float = 2.0  ## s per shell while parked in a friendly flag or base zone
@export var refill_max_speed: float = 1.0  ## m/s: "parked"

## --- Coaxial 7.62 mm machine gun (driver, right mouse): small arms ---
@export var coax_damage: float = 22.0
@export var coax_interval: float = 0.09
@export var coax_range: float = 800.0
@export var coax_spread: float = 0.005  ## rad

## --- Roof 12.7 mm machine gun (roof gunner): heavy ---
@export var roof_damage: float = 34.0
@export var roof_interval: float = 0.11
@export var roof_range: float = 1200.0
@export var roof_spread: float = 0.006  ## rad
@export var roof_pitch_min: float = -10.0  ## degrees
@export var roof_pitch_max: float = 60.0
@export var roof_mouse_sensitivity: float = 0.0022

## --- Recoil: each main-gun shot slides the parked tank about 30 cm back (the brakes stop
## RECOIL_SPEED in RECOIL_SPEED² / (2 × 6.5 m/s²)) and rocks it ---
const RECOIL_SPEED: float = 2.0  ## m/s, along the gun, backwards
const RECOIL_ROCK: float = 0.3  ## rad/s: a shot tips the hull on its suspension, the gun side up (peak ≈ 1.5°)
const ROCK_SPRING: float = 60.0  ## 1/s², the suspension's stiffness (≈ 1.2 Hz)
const ROCK_DAMPING: float = 6.0  ## 1/s, settles in about a second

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
var shells: Dictionary = {}  ## Shell -> rounds left
var shell: int = Shell.HE  ## The shell the main gun fires next
var _refill_left: float = 0.0
var _coax_cooldown: float = 0.0
var _roof_cooldown: float = 0.0
var _roof_yaw: float = 0.0
var _roof_pitch: float = 0.0
var roof_yaw_pivot: Node3D = null
var roof_pitch_pivot: Node3D = null
var roof_muzzle: Node3D = null
var roof_hitbox: SeatHitbox = null
var _roof_chase_mount: Node3D = null
var _roof_sight_mount: Node3D = null
var suspension: Node3D = null  ## Carries HullMesh and TurretPivot; tilted by the recoil rock
var _rock: Vector2 = Vector2.ZERO  ## (pitch about the hull's X, roll about its Z), radians
var _rock_rate: Vector2 = Vector2.ZERO
var _drive_throttle: float = 0.0  ## Bot driver controls (drive())
var _drive_steer: float = 0.0
var _drive_brake: float = 0.0
var _aim_point: Vector3 = Vector3.ZERO  ## Bot gunnery (aim_at())
var _has_aim_point: bool = false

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


## The camera mount for `seat`: the driver rides the turret (chase) or the gun (sight), the
## roof gunner the roof gun's mount (chase) or the gun itself (sight).
func get_seat_camera_mount(seat: int, chase: bool) -> Node3D:
	if seat == SEAT_ROOF:
		return _roof_chase_mount if chase else _roof_sight_mount
	return _chase_mount if chase else _sight_mount


## ---- Seats (the APC's API: free_seat, occupy, leave, change_seat, ...) ----

## The first free seat (the driver's first), or -1 when full or wrecked.
func free_seat() -> int:
	if _wrecked:
		return -1
	for i in range(seat_count):
		if occupants[i] == null:
			return i
	return -1


func is_full() -> bool:
	return free_seat() < 0


func crew_count() -> int:
	var n := 0
	for s in occupants:
		if s != null:
			n += 1
	return n


func seat_of(soldier: Node3D) -> int:
	return occupants.find(soldier) if soldier != null else -1


func seat_name(seat: int) -> String:
	return seat_names[seat] if seat >= 0 and seat < seat_names.size() else "Seat"


## Any team may take an empty tank; once crewed, only the crew's team may join.
func can_enter(soldier: Node3D) -> bool:
	if soldier == null or free_seat() < 0:
		return false
	return not is_occupied or Teams.of(soldier) == team


## Seats `soldier` in `seat`; false (nothing changes) for a bad or taken seat, a wreck, a
## soldier already aboard or one of another team than the crew.
func occupy(soldier: Node3D, seat: int) -> bool:
	if soldier == null or not is_instance_valid(soldier) or _wrecked:
		return false
	if seat < 0 or seat >= seat_count or occupants[seat] != null or occupants.has(soldier):
		return false
	if is_occupied and Teams.of(soldier) != team:
		return false
	occupants[seat] = soldier
	if not soldier.tree_exiting.is_connected(leave.bind(soldier)):
		soldier.tree_exiting.connect(leave.bind(soldier), CONNECT_ONE_SHOT)
	_refresh_crew()
	occupant_changed.emit(seat, soldier)
	return true


func leave(soldier: Node3D) -> void:
	var seat := seat_of(soldier)
	if seat < 0:
		return
	occupants[seat] = null
	if soldier.tree_exiting.is_connected(leave.bind(soldier)):
		soldier.tree_exiting.disconnect(leave.bind(soldier))
	_refresh_crew()
	occupant_changed.emit(seat, null)


## Moves `soldier`, already aboard, to the free `seat` (number keys for a person).
func change_seat(soldier: Node3D, seat: int) -> bool:
	var from := seat_of(soldier)
	if from < 0 or _wrecked or seat < 0 or seat >= seat_count or seat == from or occupants[seat] != null:
		return false
	occupants[from] = null
	occupants[seat] = soldier
	_refresh_crew()
	occupant_changed.emit(from, null)
	occupant_changed.emit(seat, soldier)
	return true


## Vehicle contract (PlayerController): the first free seat, or -1 if refused.
func enter_vehicle(player: Node3D) -> int:
	var seat := free_seat()
	if seat < 0 or not can_enter(player) or not occupy(player, seat):
		return -1
	return seat


func exit_vehicle(player: Node3D) -> void:
	leave(player)


## occupant: the driver, else whoever is aboard (kill credit, friendly fire); the roof
## gunner shows on the roof.
func _refresh_crew() -> void:
	var first: Node3D = null
	for s in occupants:
		if s != null:
			first = s
			break
	var driver := occupants[SEAT_DRIVER]
	occupant = driver if driver != null else first
	is_occupied = first != null
	team = Teams.of(first) if first != null else Teams.NONE
	if roof_hitbox:
		roof_hitbox.set_soldier(occupants[SEAT_ROOF])


## A soldier a person plays (input reaches the tank through Input only for them).
## ---- Bot controls ------------------------------------------------------------

## Driver controls for a bot: throttle -1..1 (forward positive), steer -1..1 (left positive, as
## the A key), brake 0..1 (any brake: off the throttle, so the tracks brake). They hold until the
## next call. Ignored while a person drives.
func drive(throttle: float, steer: float, brake_amount: float = 0.0) -> void:
	_drive_throttle = clampf(throttle, -1.0, 1.0)
	_drive_steer = clampf(steer, -1.0, 1.0)
	_drive_brake = clampf(brake_amount, 0.0, 1.0)


## Speed along the nose, m/s (negative reversing).
func forward_speed() -> float:
	return linear_velocity.dot(-global_transform.basis.z)


## Asks the turret and gun to slew onto a world point (a bot gunner), at turret_slew_rate and
## barrel_slew_rate. The sight line is what's aimed (the shell flies from the muzzle to where the
## sight line meets something), so the crosshair ends on the point. Held until clear_aim().
## Ignored while a person drives.
func aim_at(point: Vector3) -> void:
	_aim_point = point
	_has_aim_point = true


func clear_aim() -> void:
	_has_aim_point = false


## True when the sight line points within `tolerance` radians of the point given to aim_at().
func is_aimed(tolerance: float = 0.01) -> bool:
	if not _has_aim_point or not muzzle:
		return false
	return (-muzzle.global_transform.basis.z).angle_to(_aim_point - get_sight_origin()) <= tolerance


## Turns the turret and gun toward the aim point from the eye (re-solved every tick: the eye
## moves with the turret). Runs after the stabiliser, so the two never both correct a hull turn.
func _update_bot_aim(delta: float) -> void:
	if not _has_aim_point or _wrecked or occupants.is_empty() or is_human(occupants[SEAT_DRIVER]):
		return
	var local := global_transform.basis.inverse() * (_aim_point - get_sight_origin())
	if local.length_squared() < 0.01:
		return
	var yaw := atan2(-local.x, -local.z)
	var pitch := clampf(atan2(local.y, Vector2(local.x, local.z).length()),
			deg_to_rad(barrel_pitch_min), deg_to_rad(barrel_pitch_max))
	var yaw_step := deg_to_rad(turret_slew_rate) * delta
	_turret_yaw = wrapf(_turret_yaw + clampf(wrapf(yaw - _turret_yaw, -PI, PI), -yaw_step, yaw_step), -PI, PI)
	_barrel_pitch = move_toward(_barrel_pitch, pitch, deg_to_rad(barrel_slew_rate) * delta)
	if turret_pivot:
		turret_pivot.rotation.y = _turret_yaw
	if barrel_pivot:
		barrel_pivot.rotation.x = _barrel_pitch


static func is_human(soldier: Node3D) -> bool:
	return soldier != null and is_instance_valid(soldier) and "is_bot" in soldier and not soldier.get("is_bot")


## The HUD vehicle panel's status: the person's seat, and for the driver the shells with the
## loaded one in brackets: "Driver · [HE] 20 · AP 20".
func get_hud_status() -> String:
	for i in range(occupants.size()):
		if is_human(occupants[i]):
			if i == SEAT_DRIVER:
				var parts: Array[String] = []
				for kind: int in [Shell.HE, Shell.AP]:
					var label: String = SHELL_NAMES[kind]
					parts.append(("[%s] %d" if kind == shell else "%s %d") % [label, shells_left(kind)])
				return "%s · %s" % [seat_name(i), " · ".join(parts)]
			return "%s · 12.7 mm" % seat_name(i)
	return ""


## ---- Input -----------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not is_occupied or _wrecked:
		return
	var driver_human := is_human(occupants[SEAT_DRIVER])
	if not driver_human and is_human(occupants[SEAT_ROOF]):
		if event is InputEventMouseMotion:
			var rel := (event as InputEventMouseMotion).relative
			var settings := UserSettings.get_instance()
			var dr: Vector2 = settings.look_delta(rel) if settings else rel
			set_roof_gun(_roof_yaw - dr.x * roof_mouse_sensitivity, _roof_pitch - dr.y * roof_mouse_sensitivity)
		return
	if not driver_human:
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
	elif event.is_action_pressed("fire_mode"):
		toggle_shell()


## ---- Physics Process -------------------------------------------------

func _ready() -> void:
	# The tracks below are the tank's only drag and grip. Replace (not combine with) the
	# project's default damping, which would cap the top speed and fight the steering.
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp = 0.0

	# The hull and turret ride on a Suspension node, so a shot can rock them (identity at rest:
	# hull-frame positions below, and the camera and aim maths, are unchanged)
	suspension = Node3D.new()
	suspension.name = "Suspension"
	add_child(suspension)
	for part: Node in [get_node_or_null("HullMesh"), turret_pivot]:
		if part:
			part.reparent(suspension, false)

	# Camera mounts: placed so their frame is the hull's at rest (see get_camera_mount)
	VehicleEngineAudio.attach(self, VehicleEngineAudio.Kind.TANK)
	var dust_spots: Array[Vector3] = [Vector3(-2.1, -0.5, 3.0), Vector3(2.1, -0.5, 3.0)]  # Track ends
	DustTrail.attach(self, dust_spots)
	_chase_mount = _add_camera_mount(turret_pivot, "ChaseCameraMount", turret_pivot.position)
	_sight_mount = _add_camera_mount(barrel_pivot, "SightCameraMount",
			turret_pivot.position + barrel_pivot.position)
	var hc := get_node_or_null("HealthComponent") as HealthComponent
	if hc:
		hc.died.connect(_on_destroyed)
	occupants.resize(seat_count)
	shells = {Shell.HE: he_capacity, Shell.AP: ap_capacity}
	_build_roof_gun()
	_roof_chase_mount = _add_camera_mount(roof_yaw_pivot, "RoofChaseMount", turret_pivot.position + roof_yaw_pivot.position)
	_roof_sight_mount = _add_camera_mount(roof_pitch_pivot, "RoofSightMount",
			turret_pivot.position + roof_yaw_pivot.position + roof_pitch_pivot.position)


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
	_coax_cooldown = maxf(0.0, _coax_cooldown - delta)
	_roof_cooldown = maxf(0.0, _roof_cooldown - delta)

	# An empty tank keeps its brakes on, so it stays put (also on a slope). Only a person in
	# the driver's seat drives it from the keys.
	var throttle: float = 0.0
	var steer: float = 0.0
	if is_occupied and not _wrecked:
		if is_human(occupants[SEAT_DRIVER]):
			throttle = Input.get_axis("move_backward", "move_forward")
			steer = Input.get_axis("move_right", "move_left")
			if Input.is_action_pressed("aim"):
				fire_coax()
		elif occupants[SEAT_DRIVER] != null:
			# A bot drives through drive(); the brake is the tracks' own (off the throttle)
			throttle = 0.0 if _drive_brake > 0.0 else _drive_throttle
			steer = _drive_steer
		if is_human(occupants[SEAT_ROOF]) and Input.is_action_pressed("fire"):
			fire_roof_gun()
		_refill(delta)

	_step_rock(delta)
	var b: Basis = global_transform.basis
	_stabilize_turret(b)
	_update_bot_aim(delta)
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


## Fires the loaded shell if the gun is ready and a round of it is left. Returns whether it fired.
func fire_cannon() -> bool:
	if _fire_cooldown > 0.0 or _wrecked or shells_left(shell) <= 0:
		return false
	_fire_cannon()
	return true


func _fire_cannon() -> void:
	if _wrecked or shells_left(shell) <= 0:
		return  # Dry: nothing of this kind left
	_fire_cooldown = fire_cooldown_time
	if not muzzle:
		return
	shells[shell] = shells_left(shell) - 1
	Sfx.play_3d(self, Sfx.TANK_CANNON, muzzle.global_position)
	_recoil(-muzzle.global_transform.basis.z)
	Recoil.kick_view(occupant, Recoil.TANK_GUN)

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
	if result and shell == Shell.AP:
		Explosion.detonate(self, hit_pos, ap_splash_radius, 0.0, ap_splash_infantry_damage,
				splash_impulse * 0.3, occupant, result.get("collider") as Object, ap_damage, Damage.Kind.AT, forward)
	elif result:
		Explosion.detonate(self, hit_pos, splash_radius, splash_vehicle_damage, splash_infantry_damage,
				splash_impulse, occupant, result.get("collider") as Object, cannon_damage, Damage.Kind.HE, forward)

	# Visual tracer that stops at the impact point
	var tracer := _cannon_scene.instantiate() as CannonShell
	var scene_root: Node = get_tree().current_scene if get_tree().current_scene else get_tree().root
	scene_root.add_child(tracer)
	tracer.global_position = origin
	tracer.max_distance = origin.distance_to(hit_pos)
	tracer.launch(forward * cannon_speed, Vector3.ZERO, self)

	# Muzzle flash
	_spawn_muzzle_flash(origin)
	FxPool.muzzle_smoke(self, origin, forward)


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
func _on_destroyed(attacker: Node3D) -> void:
	if _wrecked:
		return
	_wrecked = true
	_fire_cooldown = INF
	# A person aboard dies through PlayerController._on_vehicle_destroyed; whoever is still
	# seated after the signal has gone round (a stand-in, a bot not yet told) dies here
	_clear_crew.call_deferred(attacker)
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


## ---- Shells ------------------------------------------------------------------

func shells_left(kind: int) -> int:
	return int(shells.get(kind, 0))


func shell_capacity(kind: int) -> int:
	return ap_capacity if kind == Shell.AP else he_capacity


func select_shell(kind: int) -> void:
	if kind == Shell.HE or kind == Shell.AP:
		shell = kind


## B: the other shell.
func toggle_shell() -> void:
	select_shell(Shell.AP if shell == Shell.HE else Shell.HE)


## Parked in a zone of a flag (or base) the crew's team holds: one shell every
## refill_interval, the loaded kind first.
func _refill(delta: float) -> void:
	if shells_left(Shell.HE) >= he_capacity and shells_left(Shell.AP) >= ap_capacity:
		_refill_left = refill_interval
		return
	if linear_velocity.length() > refill_max_speed or not _in_friendly_zone():
		_refill_left = refill_interval
		return
	_refill_left -= delta
	if _refill_left > 0.0:
		return
	_refill_left = refill_interval
	var other := Shell.AP if shell == Shell.HE else Shell.HE
	var kind := shell if shells_left(shell) < shell_capacity(shell) else other
	shells[kind] = shells_left(kind) + 1


func _in_friendly_zone() -> bool:
	if team == Teams.NONE or not is_inside_tree():
		return false
	for node in get_tree().get_nodes_in_group(CapturePoint.GROUP):
		var point := node as CapturePoint
		if point and point.owning_team == team and point.has_body(self):
			return true
	return false


## ---- Recoil ------------------------------------------------------------------

## The shot pushes the tank back along the gun (flat) and rocks it: the hull and turret tip on
## their suspension, the gun side up (firing ahead lifts the nose, to the side the flank), and
## settle again. The rock is the Suspension node's, not the body's: a rigid hull flat on the
## ground can't pitch without digging its far edge in, and the contact solver takes it out.
func _recoil(gun_forward: Vector3) -> void:
	var back := Vector3(-gun_forward.x, 0.0, -gun_forward.z)
	if back.length_squared() < 1e-6:
		return
	back = back.normalized()
	apply_central_impulse(back * mass * RECOIL_SPEED)
	var gun_local := global_transform.basis.inverse() * -back  # Nose is −Z, right is +X
	_rock_rate += Vector2(-gun_local.z, gun_local.x) * RECOIL_ROCK


## A damped spring takes the rock back to level.
func _step_rock(delta: float) -> void:
	if _rock == Vector2.ZERO and _rock_rate == Vector2.ZERO:
		return
	_rock_rate += (-ROCK_SPRING * _rock - ROCK_DAMPING * _rock_rate) * delta
	_rock += _rock_rate * delta
	if _rock.length() < 1e-4 and _rock_rate.length() < 1e-3:
		_rock = Vector2.ZERO
		_rock_rate = Vector2.ZERO
	if suspension:
		suspension.basis = Basis.from_euler(Vector3(_rock.x, 0.0, _rock.y))


## The hull's tilt on its suspension right now: (pitch, roll) in radians, nose and right side up positive.
func get_rock() -> Vector2:
	return _rock


## ---- Machine guns -------------------------------------------------------------

## The coaxial machine gun beside the main gun (driver): small arms, toward the crosshair.
func fire_coax() -> bool:
	if _coax_cooldown > 0.0 or _wrecked or not muzzle:
		return false
	_coax_cooldown = coax_interval
	var origin := barrel_pivot.global_position + barrel_pivot.global_transform.basis.x * 0.45
	var dir := (get_aim_point() - origin).normalized()
	var none: Array[RID] = []
	_machine_gun(origin, dir, coax_spread, coax_range, coax_damage, Damage.Kind.SMALL_ARMS, occupant,
			GameplayAudio.rifle_id(team), -4.0, none)
	Recoil.kick_view(occupant, Recoil.COAX)
	return true


## The roof gunner's 12.7 mm: heavy, along its own barrel.
func fire_roof_gun() -> bool:
	if _roof_cooldown > 0.0 or _wrecked or roof_muzzle == null:
		return false
	_roof_cooldown = roof_interval
	var gunner := occupants[SEAT_ROOF]
	var shooter: Node3D = gunner if gunner != null else occupant
	var excludes: Array[RID] = []
	if roof_hitbox:
		excludes.append(roof_hitbox.get_rid())
	_machine_gun(roof_muzzle.global_position, -roof_muzzle.global_transform.basis.z, roof_spread, roof_range,
			roof_damage, Damage.Kind.HEAVY, shooter, Sfx.JET_CANNON, -8.0, excludes)
	Recoil.kick_view(shooter, Recoil.HEAVY_MG)
	return true


func _machine_gun(origin: Vector3, forward: Vector3, spread: float, reach: float, damage: float,
		kind: int, shooter: Node3D, sound: StringName, sound_db: float, excludes: Array[RID]) -> void:
	var b := Basis.looking_at(forward, Vector3.UP if absf(forward.y) < 0.99 else Vector3.BACK)
	forward = forward.rotated(b.x, randf_range(-spread, spread)).rotated(b.y, randf_range(-spread, spread))
	var query := PhysicsRayQueryParameters3D.create(origin, origin + forward * reach, CANNON_HIT_MASK)
	var ex: Array[RID] = [get_rid()]
	ex.append_array(excludes)
	query.exclude = ex
	var result := get_world_3d().direct_space_state.intersect_ray(query)
	var end: Vector3 = result.position if result else origin + forward * reach
	Sfx.play_3d(self, sound, origin, sound_db)
	if result:
		var body: Object = result.get("collider")
		GameplayAudio.play_impact(self, result.position, body, -6.0)
		FxPool.impact(self, result.position, result.normal, body)
		Damage.deal(body, damage, shooter, kind, forward)
	if TracerPool.enabled:
		var pool := TracerPool.pool_for(self)
		if pool:
			pool.fire(origin, end, team)


## Points the roof gun: yaw (radians, on the turret; positive turns left, wraps) and pitch
## (radians, clamped to roof_pitch_min..max).
func set_roof_gun(yaw: float, pitch: float) -> void:
	_roof_yaw = wrapf(yaw, -PI, PI)
	_roof_pitch = clampf(pitch, deg_to_rad(roof_pitch_min), deg_to_rad(roof_pitch_max))
	if roof_yaw_pivot:
		roof_yaw_pivot.rotation.y = _roof_yaw
	if roof_pitch_pivot:
		roof_pitch_pivot.rotation.x = _roof_pitch


func get_roof_yaw() -> float:
	return _roof_yaw


func get_roof_pitch() -> float:
	return _roof_pitch


## The roof gun, its cupola and the exposed gunner, built from primitives on the turret roof.
func _build_roof_gun() -> void:
	roof_yaw_pivot = Node3D.new()
	roof_yaw_pivot.name = "RoofGunYaw"
	roof_yaw_pivot.position = ROOF_MOUNT
	turret_pivot.add_child(roof_yaw_pivot)
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.22, 0.23, 0.2)
	var cupola := MeshInstance3D.new()
	cupola.name = "Cupola"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.36
	cyl.bottom_radius = 0.4
	cyl.height = 0.25
	cyl.material = steel
	cupola.mesh = cyl
	cupola.position = Vector3(0, 0.12, 0)
	roof_yaw_pivot.add_child(cupola)
	roof_pitch_pivot = Node3D.new()
	roof_pitch_pivot.name = "RoofGunPitch"
	roof_pitch_pivot.position = Vector3(0, ROOF_GUN_HEIGHT, 0)
	roof_yaw_pivot.add_child(roof_pitch_pivot)
	var receiver := MeshInstance3D.new()
	receiver.name = "RoofGunReceiver"
	var box := BoxMesh.new()
	box.size = Vector3(0.14, 0.16, 0.55)
	box.material = steel
	receiver.mesh = box
	receiver.position = Vector3(0, 0, -0.1)
	roof_pitch_pivot.add_child(receiver)
	var barrel := MeshInstance3D.new()
	barrel.name = "RoofGunBarrel"
	var tube := CylinderMesh.new()
	tube.top_radius = 0.028
	tube.bottom_radius = 0.028
	tube.height = 1.1
	tube.material = steel
	barrel.mesh = tube
	barrel.rotation = Vector3(PI / 2.0, 0, 0)
	barrel.position = Vector3(0, 0.02, -0.9)
	roof_pitch_pivot.add_child(barrel)
	roof_muzzle = Node3D.new()
	roof_muzzle.name = "RoofMuzzle"
	roof_muzzle.position = Vector3(0, 0.02, -1.5)
	roof_pitch_pivot.add_child(roof_muzzle)
	# The gunner, head and shoulders out of the hatch behind the gun
	roof_hitbox = SeatHitbox.new()
	roof_hitbox.name = "RoofGunnerHitbox"
	roof_hitbox.position = Vector3(0, 0.55, 0.45)
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.28
	capsule.height = 1.0
	shape.shape = capsule
	roof_hitbox.add_child(shape)
	var figure := MeshInstance3D.new()
	figure.name = "Gunner"
	var cm := CapsuleMesh.new()
	cm.radius = 0.26
	cm.height = 0.95
	figure.mesh = cm
	roof_hitbox.add_child(figure)
	roof_yaw_pivot.add_child(roof_hitbox)
