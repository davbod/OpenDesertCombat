## How pinned down a soldier is, 0..1. Rounds passing close and hits add to it; it decays after
## a delay, faster in cover. Bots read it to take cover and to fire less. Humans carry the
## value too: the HUD's SuppressionVignette shows it and a near miss plays a whiz-by.
class_name Suppression
extends Node

signal changed(suppressed: bool)  ## Emitted when the suppressed flag flips (hysteresis)

const GROUP: StringName = &"suppressible"  ## The node joins it in _enter_tree
const NEAR_MISS_RADIUS: float = 4.0
const NEAR_MISS_BASE: float = 0.03  ## amount = BASE + GAIN * (1 - d / RADIUS)
const NEAR_MISS_GAIN: float = 0.12
const HIT_AMOUNT: float = 0.3
const DECAY_DELAY: float = 0.8  ## No decay this long after the last stimulus
const DECAY_OPEN: float = 0.15  ## Per second
const DECAY_COVER: float = 0.4
const SUPPRESSED_AT: float = 0.5
const RECOVERED_AT: float = 0.2
const COVER_CHECK_INTERVAL: float = 0.3
const THREAT_MEMORY: float = 8.0
const WHIZ_VOLUME_DB: float = -4.0  ## The whiz-by is derived from an impact take: keep it modest

var body: PlayerController = null
var value: float = 0.0  ## 0..1
var suppressed: bool = false  ## Set at >= SUPPRESSED_AT; cleared at < RECOVERED_AT
var in_cover: bool = false  ## Set by tick(): the chest ray from threat_pos is blocked by World
var threat: Node3D = null  ## Who fired the last shot that counted
var threat_pos: Vector3 = Vector3.ZERO  ## Their muzzle (shot origin)
var since_stimulus: float = INF
var frozen: bool = false  ## Tests: tick() neither decays nor re-checks cover

var _cover_timer: float = 0.0


func _enter_tree() -> void:
	add_to_group(GROUP)


func attach(soldier: PlayerController) -> void:
	body = soldier
	if soldier.health_component and not soldier.health_component.damaged.is_connected(_on_damaged):
		soldier.health_component.damaged.connect(_on_damaged)


## Clamps to 1, updates the flag, the threat and since_stimulus = 0.
func add(amount: float, from_pos: Vector3, shooter: Node3D = null) -> void:
	value = clampf(value + amount, 0.0, 1.0)
	threat = shooter
	threat_pos = from_pos
	since_stimulus = 0.0
	_cover_timer = 0.0  # Re-check cover against the new threat at the next tick
	_update_flag()


func tick(delta: float) -> void:
	since_stimulus += delta
	if frozen or body == null:
		return
	if value > 0.0 and has_threat():
		_cover_timer -= delta
		if _cover_timer <= 0.0:
			_cover_timer = COVER_CHECK_INTERVAL
			in_cover = CoverFinder.is_covered(body.get_world_3d(), body.global_position - Vector3(0.0, CoverFinder.FEET_BELOW_ORIGIN, 0.0), threat_pos)
	elif value <= 0.0:
		in_cover = false
	if value > 0.0 and since_stimulus > DECAY_DELAY:
		value = maxf(value - (DECAY_COVER if in_cover else DECAY_OPEN) * delta, 0.0)
		_update_flag()


## Value 0, flag false (emits changed if it was true), threat cleared.
func reset() -> void:
	value = 0.0
	threat = null
	threat_pos = Vector3.ZERO
	since_stimulus = INF
	in_cover = false
	_cover_timer = 0.0
	_update_flag()


## True while the last counted shot is newer than THREAT_MEMORY.
func has_threat() -> bool:
	return since_stimulus < THREAT_MEMORY


## 0 beyond the radius.
static func near_miss_amount(distance: float) -> float:
	if distance > NEAR_MISS_RADIUS:
		return 0.0
	return NEAR_MISS_BASE + NEAR_MISS_GAIN * (1.0 - distance / NEAR_MISS_RADIUS)


## Distance from point p to the segment a-b (a zero-length segment is a point).
static func segment_distance(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var len_sq := ab.length_squared()
	if len_sq <= 0.000001:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
	return p.distance_to(a + ab * t)


## The point on the segment a-b nearest to p.
static func nearest_point(p: Vector3, a: Vector3, b: Vector3) -> Vector3:
	var ab := b - a
	var len_sq := ab.length_squared()
	if len_sq <= 0.000001:
		return a
	return a + ab * clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)


## Near-miss suppression: every soldier whose chest is within NEAR_MISS_RADIUS of the segment
## from -> to gains near_miss_amount(distance). No physics query. It skips the shooter, the body
## that was hit (the hit handler covers it), teammates of the shooter, and soldiers who are
## dead, out of the tree or in a vehicle. Returns how many it suppressed. A near miss on a human (the local player) also
## plays Sfx.BULLET_WHIZ at the nearest point of the shot's path.
static func report_shot(shooter: Node3D, from: Vector3, to: Vector3, hit: Object) -> int:
	if shooter == null or not shooter.is_inside_tree():
		return 0
	var shooter_team := Teams.of(shooter)
	var count := 0
	for node in shooter.get_tree().get_nodes_in_group(GROUP):
		var supp := node as Suppression
		if supp == null or supp.body == null or not supp.body.is_inside_tree():
			continue
		var soldier := supp.body
		if soldier == shooter or soldier == hit or not soldier.is_alive() or soldier.is_in_vehicle:
			continue
		if shooter_team != Teams.NONE and Teams.of(soldier) == shooter_team:
			continue
		var chest := soldier.global_position + Vector3(0.0, BotBrain.SOLDIER_CHEST, 0.0)
		var d := segment_distance(chest, from, to)
		if d > NEAR_MISS_RADIUS:
			continue
		supp.add(near_miss_amount(d), from, shooter)
		if not soldier.is_bot:
			Sfx.play_3d(soldier, Sfx.BULLET_WHIZ, nearest_point(chest, from, to), WHIZ_VOLUME_DB)
		count += 1
	return count


## A hit from an enemy adds HIT_AMOUNT, from the attacker's eye. Same-team and self damage
## (friendly fire) hurt but add nothing.
func _on_damaged(_amount: float, attacker: Node3D) -> void:
	if attacker == null or not is_instance_valid(attacker) or body == null or attacker == body:
		return
	var attacker_team := Teams.of(attacker)
	if attacker_team != Teams.NONE and attacker_team == Teams.of(body):
		return
	var eye := attacker.global_position
	var shooter := attacker as PlayerController
	if shooter and shooter.camera:
		eye = shooter.camera.global_position
	add(HIT_AMOUNT, eye, attacker)


func _update_flag() -> void:
	var was := suppressed
	if not suppressed and value >= SUPPRESSED_AT:
		suppressed = true
	elif suppressed and value < RECOVERED_AT:
		suppressed = false
	if suppressed != was:
		changed.emit(suppressed)
