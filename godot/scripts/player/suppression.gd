## How pinned down a soldier is, 0..1. Rounds passing close and hits add to it; it decays after
## a delay, faster in cover. Bots read it to take cover and to fire less. WS0 skeleton: add()
## and reset() work as specified; tick(), the hit handler and report_shot() are filled in by
## stream B.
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

var body: PlayerController = null
var value: float = 0.0  ## 0..1
var suppressed: bool = false  ## Set at >= SUPPRESSED_AT; cleared at < RECOVERED_AT
var in_cover: bool = false  ## Set by tick(): the chest ray from threat_pos is blocked by World
var threat: Node3D = null  ## Who fired the last shot that counted
var threat_pos: Vector3 = Vector3.ZERO  ## Their muzzle (shot origin)
var since_stimulus: float = INF
var frozen: bool = false  ## Tests: tick() neither decays nor re-checks cover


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
	_update_flag()


func tick(_delta: float) -> void:
	pass


## Value 0, flag false (emits changed if it was true), threat cleared.
func reset() -> void:
	value = 0.0
	threat = null
	threat_pos = Vector3.ZERO
	since_stimulus = INF
	in_cover = false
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


## Skeleton: suppresses nobody. Returns how many soldiers it suppressed.
static func report_shot(_shooter: Node3D, _from: Vector3, _to: Vector3, _hit: Object) -> int:
	return 0


func _on_damaged(_amount: float, _attacker: Node3D) -> void:
	pass  # Stream B: add HIT_AMOUNT from the attacker's eye


func _update_flag() -> void:
	var was := suppressed
	if not suppressed and value >= SUPPRESSED_AT:
		suppressed = true
	elif suppressed and value < RECOVERED_AT:
		suppressed = false
	if suppressed != was:
		changed.emit(suppressed)
