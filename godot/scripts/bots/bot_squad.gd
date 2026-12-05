## A fire team of up to four bots of one team. WS0 skeleton: membership, living(), leader() and
## the static formation helpers work; think() does nothing and order_for() always says FREE, so
## bots behave exactly as before. Stream C writes the decisions.
##
## A squad reads only member nodes (position, is_alive, team, suppression) and never touches a
## brain.
class_name BotSquad
extends RefCounted

enum Formation { WEDGE, LINE, FILE, DIAMOND }
enum Mode { MOVE, CONTACT, ASSAULT }

const MAX_MEMBERS: int = 4
const THINK_INTERVAL: float = 0.2  ## 5 Hz, on a clock of summed update() deltas
const CONTACT_RANGE: float = 120.0
const ASSAULT_RANGE: float = 35.0
const CONTACT_MEMORY: float = 5.0
const FAR_TRAVEL: float = 150.0
const SECURE_RADIUS: float = 40.0
const TIGHT_PROBE: float = 10.0
const TIGHT_INTERVAL: float = 1.0
const FORMATION_HOLD: float = 2.0
const SPACING_FILE: float = 6.0
const SPACING_WEDGE: float = 8.0
const SPACING_LINE: float = 10.0
const SPACING_DIAMOND: float = 8.0
const LEAD_DISTANCE: float = 25.0
const FOLLOWER_SPRINT: float = 10.0
const LEADER_SLOW: float = 15.0
const LEADER_WAIT: float = 30.0
const FREE_DISTANCE: float = 80.0
const BOUND_MIN: float = 15.0
const BOUND_MAX: float = 30.0
const BOUND_LEAD: float = 5.0
const BOUND_TIMEOUT: float = 6.0
const BOUND_ARRIVE: float = 2.0
const BOUND_COVER_SEARCH: float = 8.0
const LONE_HOLD_MIN: float = 2.5
const LONE_HOLD_MAX: float = 4.0
const FLAG_REACHED: float = 2.5

const _H: float = 0.7071

var id: int = 0
var team: int = Teams.NONE
var formation: Formation = Formation.WEDGE
var mode: Mode = Mode.MOVE
var heading: Vector3 = Vector3.FORWARD  ## Flat unit vector
var objective: Vector3 = Vector3.ZERO
var has_objective: bool = false
var clock: float = 0.0
var rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _members: Array[PlayerController] = [null, null, null, null]
var _think_left: float = 0.0
var _free_order: SquadOrder = SquadOrder.new()


func _init(squad_team: int = Teams.NONE, squad_id: int = 0) -> void:
	team = squad_team
	id = squad_id


## Slot 0..3, or -1 (full, wrong team, already in).
func add_member(bot: PlayerController) -> int:
	if bot == null or bot.team != team or slot_of(bot) >= 0:
		return -1
	for i in range(MAX_MEMBERS):
		if not _slot_valid(i):
			_members[i] = bot
			return i
	return -1


func remove_member(bot: PlayerController) -> void:
	var slot := slot_of(bot)
	if slot >= 0:
		_members[slot] = null


## Null for a free slot.
func member_at(slot: int) -> PlayerController:
	if slot < 0 or slot >= MAX_MEMBERS or not _slot_valid(slot):
		return null
	return _members[slot]


## -1 if not a member.
func slot_of(bot: PlayerController) -> int:
	if bot == null:
		return -1
	for i in range(MAX_MEMBERS):
		if _slot_valid(i) and _members[i] == bot:
			return i
	return -1


## Members, dead ones included.
func size() -> int:
	var n := 0
	for i in range(MAX_MEMBERS):
		if _slot_valid(i):
			n += 1
	return n


func is_full() -> bool:
	return size() >= MAX_MEMBERS


## Alive and in the tree, by slot.
func living() -> Array[PlayerController]:
	var out: Array[PlayerController] = []
	for i in range(MAX_MEMBERS):
		if _slot_valid(i) and _members[i].is_alive() and _members[i].is_inside_tree():
			out.append(_members[i])
	return out


## Skeleton: the lowest living slot. Real rule: among those with the most other living members
## within FREE_DISTANCE. Null if none alive.
func leader() -> PlayerController:
	var alive := living()
	return alive[0] if not alive.is_empty() else null


## Clock += delta; think() every THINK_INTERVAL.
func update(delta: float) -> void:
	clock += delta
	_think_left -= delta
	if _think_left <= 0.0:
		_think_left = THINK_INTERVAL
		think()


## One decision pass now (tests call it). Skeleton: does nothing.
func think() -> void:
	pass


## Never null; FREE for non-members or before the first think.
func order_for(_bot: PlayerController) -> SquadOrder:
	return _free_order


## Skeleton: ignored. `enemy` may be null (suppression threat).
func report_contact(_enemy: Node3D, _pos: Vector3) -> void:
	pass


## {"node": Node3D or null, "pos": Vector3, "age": float}; {} if none.
func nearest_contact(_from: Vector3) -> Dictionary:
	return {}


## A contact within CONTACT_RANGE of the leader.
func has_contact() -> bool:
	return false


## Members with a BOUND order right now.
func movers() -> Array[PlayerController]:
	var out: Array[PlayerController] = []
	return out


static func spacing_of(f: Formation) -> float:
	match f:
		Formation.FILE:
			return SPACING_FILE
		Formation.WEDGE:
			return SPACING_WEDGE
		Formation.LINE:
			return SPACING_LINE
	return SPACING_DIAMOND


## x = right, y = back, metres; index 0 = (0, 0). Indices past 3 clamp to 3.
static func slot_offset(f: Formation, index: int) -> Vector2:
	var s := spacing_of(f)
	var i := clampi(index, 0, MAX_MEMBERS - 1)
	if i == 0:
		return Vector2.ZERO
	match f:
		Formation.FILE:
			return Vector2(0.0, s * i)
		Formation.WEDGE:
			return [Vector2(-_H * s, _H * s), Vector2(_H * s, _H * s), Vector2(-2.0 * _H * s, 2.0 * _H * s)][i - 1]
		Formation.LINE:
			return [Vector2(-s, 0.0), Vector2(s, 0.0), Vector2(-2.0 * s, 0.0)][i - 1]
	return [Vector2(-s, s), Vector2(s, s), Vector2(0.0, 2.0 * s)][i - 1]


static func formation_offsets(f: Formation, count: int) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for i in range(clampi(count, 0, MAX_MEMBERS)):
		out.append(slot_offset(f, i))
	return out


## Anchor + right * x + back * y, where heading_dir is the flat forward direction.
static func slot_world(anchor: Vector3, heading_dir: Vector3, offset: Vector2) -> Vector3:
	var fwd := Vector3(heading_dir.x, 0.0, heading_dir.z)
	fwd = fwd.normalized() if fwd.length_squared() > 0.000001 else Vector3.FORWARD
	var right := fwd.cross(Vector3.UP)
	return anchor + right * offset.x - fwd * offset.y


## 0 if 0; 1 if 1; else maxi(1, floori(n / 2.0)).
static func bound_size(living_count: int) -> int:
	if living_count <= 0:
		return 0
	if living_count == 1:
		return 1
	return maxi(1, floori(living_count / 2.0))


func _slot_valid(slot: int) -> bool:
	return _members[slot] != null and is_instance_valid(_members[slot])
