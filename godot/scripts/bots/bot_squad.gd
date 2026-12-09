## A fire team of up to four bots of one team. Every THINK_INTERVAL it picks a mode from the
## contacts it knows (MOVE, CONTACT, ASSAULT) and hands each living member a SquadOrder:
##   MOVE    travel in a formation behind a leader (file when tight or far, wedge, diamond near a
##           flag), closing up as members fall.
##   CONTACT fan out into a line facing the threat and advance by fire and manoeuvre: the rearmost
##           half bounds forward (to cover when there is some) while the rest halt and fire.
##   ASSAULT everyone is FREE: the individual charge.
## A squad whose members are all suppressed holds (no bounds). It reads only member nodes
## (position, is_alive, team, suppression) and never touches a
## brain; brains report what they see through report_contact().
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
const FOLLOWER_SPRINT: float = 4.0
const LEADER_SLOW: float = 15.0
const LEADER_WAIT: float = 30.0
const DRAIN_EVERY: int = 3  ## The squad searches on every third physics frame; the brains' own searches get the rest
const LAG_TIMEOUT: float = 10.0  ## A follower lagging beyond LEADER_WAIT this long stops holding the leader up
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
const ASSAULT_HYSTERESIS: float = 5.0  ## Once assaulting, the squad stays in until the contact is this much farther
const CONTACT_MERGE: float = 5.0  ## Unnamed contacts this close are the same one
const MAX_CONTACTS: int = 8
const SUPPRESSION_CONTACT_AGE: float = THINK_INTERVAL * 2.0
const STUCK_PENALTY: float = BOUND_TIMEOUT * 2.0  ## A mover that never arrived sits out this long
const MIN_BOUND_ROOM: float = 1.0  ## A bound shorter than this is not worth ordering
const FEET_BELOW_ORIGIN: float = 0.9
const PROBE_HEIGHT: float = 0.3  ## Above the soldier's origin: chest height
const WORLD_MASK: int = 1
const LEAD_SPRINT_DISTANCE: float = 60.0
const FACE_AHEAD: float = 10.0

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
## Set by the director. Used to find the nearest enemy when no flag is left to take; optional.
var match_manager: MatchManager = null
## The APC trip this squad is on (BotDirector sets and clears it). While its members ride, think()
## stands down; while they board, it overrides their orders.
var transport: BotTransport = null
var ride_after: float = 0.0  ## Clock time before which the squad plans no new trip

var _members: Array[PlayerController] = [null, null, null, null]
var _think_left: float = 0.0
var _free_order: SquadOrder = SquadOrder.new()
var _orders: Dictionary = {}  ## Instance id of the soldier -> SquadOrder, rebuilt every think
var _slot_targets: Dictionary = {}  ## Instance id -> Vector3: the fanned-out line (CONTACT)
var _contacts: Array[Dictionary] = []  ## {"node", "named", "pos", "t"}
var _last_switch: float = -INF  ## Clock time of the last formation change
var _next_probe: float = 0.0
var _tight: bool = false
var _bound: Dictionary = {}  ## Instance id -> the BOUND SquadOrder in flight
var _bound_started: float = 0.0
var _rest_until: float = 0.0  ## Lone member: no new bound before this
var _stuck_until: Dictionary = {}  ## Instance id -> clock time before which it is not picked to move
var _cover_pending: Array[int] = []  ## Bound movers still waiting for a cover search (one per physics frame)
var _lag_since: Dictionary = {}  ## Instance id -> clock time a follower fell more than LEADER_WAIT behind (MOVE)
var _claimed: Dictionary = {}  ## Instance ids that hold a cover claim from this squad


func _init(squad_team: int = Teams.NONE, squad_id: int = 0) -> void:
	team = squad_team
	id = squad_id


# --- Membership ---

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


## Alive and in the tree, by slot. A member crewing a vehicle (BotCrew) is left out until it gets out.
func living() -> Array[PlayerController]:
	var out: Array[PlayerController] = []
	for i in range(MAX_MEMBERS):
		if _slot_valid(i) and _members[i].is_alive() and _members[i].is_inside_tree() and _members[i].crew_of == null:
			out.append(_members[i])
	return out


## Among the living, the lowest slot with the most other living members within FREE_DISTANCE.
## A lone respawned member far from the rest never leads. Null if none alive.
func leader() -> PlayerController:
	var alive := living()
	if alive.is_empty():
		return null
	var best: PlayerController = null
	var best_near := -1
	for m in alive:
		var near := 0
		for other in alive:
			if other != m and _flat_dist(m.global_position, other.global_position) <= FREE_DISTANCE:
				near += 1
		if near > best_near:
			best_near = near
			best = m
	return best


# --- Thinking ---

## Clock += delta; think() every THINK_INTERVAL.
func update(delta: float) -> void:
	clock += delta
	_think_left -= delta
	if _think_left <= 0.0:
		_think_left = THINK_INTERVAL
		think()
	else:
		_drain_cover_search()


## One decision pass now (tests call it): contacts, mode, formation, then one order per member.
func think() -> void:
	_orders = {}
	var alive := living()
	if alive.is_empty():
		mode = Mode.MOVE
		_end_bounding()
		return
	if transport != null and transport.is_riding():
		# The vehicle moves the riders: no orders, no bounds. Members on foot hunt on their own (FREE)
		mode = Mode.MOVE
		_end_bounding()
		return
	_gather_suppression_contacts(alive)
	_prune_contacts()
	var lead := leader()
	var lead_pos := lead.global_position
	var contact := nearest_contact(lead_pos)
	var contact_dist := INF
	if not contact.is_empty():
		contact_dist = _flat_dist(lead_pos, contact["pos"] as Vector3)
	var assault_at := ASSAULT_RANGE + (ASSAULT_HYSTERESIS if mode == Mode.ASSAULT else 0.0)
	var was := mode
	if contact_dist <= assault_at:
		mode = Mode.ASSAULT
	elif contact_dist <= CONTACT_RANGE:
		mode = Mode.CONTACT
	else:
		mode = Mode.MOVE
	if mode != Mode.CONTACT and was == Mode.CONTACT:
		_end_bounding()
	if mode != Mode.MOVE:
		_lag_since.clear()
	# Anyone far from the leader hunts alone (FREE, the default order)
	var group: Array[PlayerController] = [lead]
	for m in alive:
		if m != lead and _flat_dist(m.global_position, lead_pos) <= FREE_DISTANCE:
			group.append(m)
	match mode:
		Mode.MOVE:
			_think_move(lead, group)
		Mode.CONTACT:
			_think_contact(lead, group, contact["pos"] as Vector3)
		_:
			_end_bounding()
	if transport != null:
		transport.adjust_orders(_orders)


## Never null; FREE for non-members or before the first think.
func order_for(bot: PlayerController) -> SquadOrder:
	if bot == null:
		return _free_order
	return _orders.get(bot.get_instance_id(), _free_order) as SquadOrder


## A brain saw `enemy` at `pos` (or a suppressed member was shot from there: `enemy` null).
func report_contact(enemy: Node3D, pos: Vector3) -> void:
	var entry: Dictionary = {}
	for c in _contacts:
		if enemy != null:
			if c["named"] as bool and c["node"] == enemy:
				entry = c
				break
		elif not (c["named"] as bool) and _flat_dist(c["pos"] as Vector3, pos) <= CONTACT_MERGE:
			entry = c
			break
	if entry.is_empty():
		entry = {"node": enemy, "named": enemy != null, "pos": pos, "t": clock}
		_contacts.append(entry)
		if _contacts.size() > MAX_CONTACTS:
			_contacts.remove_at(0)
	entry["pos"] = pos
	entry["t"] = clock


## {"node": Node3D or null, "pos": Vector3, "age": float}; {} if none.
func nearest_contact(from: Vector3) -> Dictionary:
	var best: Dictionary = {}
	var best_d := INF
	for c in _contacts:
		var age := clock - (c["t"] as float)
		if age > CONTACT_MEMORY or not _contact_valid(c):
			continue
		var d := _flat_dist(from, c["pos"] as Vector3)
		if d < best_d:
			best_d = d
			best = {"node": c["node"] as Node3D, "pos": c["pos"] as Vector3, "age": age}
	return best


## A contact within CONTACT_RANGE of the leader.
func has_contact() -> bool:
	var lead := leader()
	if lead == null:
		return false
	var c := nearest_contact(lead.global_position)
	return not c.is_empty() and _flat_dist(lead.global_position, c["pos"] as Vector3) <= CONTACT_RANGE


## Members with a BOUND order right now.
func movers() -> Array[PlayerController]:
	var out: Array[PlayerController] = []
	for m in living():
		if order_for(m).kind == SquadOrder.Kind.BOUND:
			out.append(m)
	return out


## Where a member would stand in the fanned-out line this think (CONTACT mode); its own
## position when the squad is not in contact.
func slot_target_for(bot: PlayerController) -> Vector3:
	return _slot_targets.get(bot.get_instance_id(), bot.global_position) as Vector3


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


static func _flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func _flat_dir(from: Vector3, to: Vector3, fallback: Vector3) -> Vector3:
	var d := Vector3(to.x - from.x, 0.0, to.z - from.z)
	return d.normalized() if d.length_squared() > 0.0001 else fallback


# --- Contacts ---

func _contact_valid(c: Dictionary) -> bool:
	if not (c["named"] as bool):
		return true
	if not is_instance_valid(c["node"]):
		return false  # The enemy has been freed
	var node := c["node"] as Node3D
	if node is PlayerController and not (node as PlayerController).is_alive():
		return false
	return true


func _prune_contacts() -> void:
	var keep: Array[Dictionary] = []
	for c in _contacts:
		if clock - (c["t"] as float) <= CONTACT_MEMORY and _contact_valid(c):
			keep.append(c)
	_contacts = keep


## Members that were just shot at know where from, even when no brain has seen the enemy.
func _gather_suppression_contacts(alive: Array[PlayerController]) -> void:
	for m in alive:
		var s := m.suppression
		if s != null and s.since_stimulus < SUPPRESSION_CONTACT_AGE and s.threat_pos != Vector3.ZERO:
			var who: Node3D = s.threat if is_instance_valid(s.threat) else null
			report_contact(who, s.threat_pos)


# --- MOVE ---

func _think_move(lead: PlayerController, group: Array[PlayerController]) -> void:
	_end_bounding()
	var lead_pos := lead.global_position
	var is_flag := _pick_objective(lead)
	var dist := _flat_dist(lead_pos, objective) if has_objective else 0.0
	if has_objective and dist > 1.0:
		heading = _flat_dir(lead_pos, objective, heading)
	_choose_formation(lead, is_flag, dist)
	var offsets := formation_offsets(formation, group.size())
	var slots: Array[Vector3] = []
	for i in range(group.size()):
		slots.append(slot_world(lead_pos, heading, offsets[i]))
	var worst_lag := 0.0
	var lagging: Dictionary = {}
	for i in range(1, group.size()):
		var uid := group[i].get_instance_id()
		var lag := _flat_dist(group[i].global_position, slots[i])
		if lag > LEADER_WAIT:
			var since := _lag_since.get(uid, clock) as float
			lagging[uid] = since
			if clock - since >= LAG_TIMEOUT:
				continue  # Stuck for too long: the squad goes on without waiting for it
		worst_lag = maxf(worst_lag, lag)
	_lag_since = lagging
	var reached := is_flag and dist <= FLAG_REACHED
	var lead_order := SquadOrder.new()
	if not has_objective or reached or worst_lag > LEADER_WAIT:
		lead_order.kind = SquadOrder.Kind.HOLD
		lead_order.face = lead_pos + heading * FACE_AHEAD
	else:
		lead_order.kind = SquadOrder.Kind.MOVE
		lead_order.move_to = lead_pos + heading * minf(LEAD_DISTANCE, dist)
		lead_order.sprint = dist > LEAD_SPRINT_DISTANCE and worst_lag <= LEADER_SLOW
		lead_order.face = lead_order.move_to
	_orders[lead.get_instance_id()] = lead_order
	for i in range(1, group.size()):
		var o := SquadOrder.new()
		o.kind = SquadOrder.Kind.MOVE
		o.move_to = slots[i]
		o.sprint = _flat_dist(group[i].global_position, slots[i]) > FOLLOWER_SPRINT
		o.face = slots[i] + heading * FACE_AHEAD
		_orders[group[i].get_instance_id()] = o


## Nearest capturable flag the team does not own; failing that the nearest living enemy.
## Returns true when the objective is a flag.
func _pick_objective(lead: PlayerController) -> bool:
	var from := lead.global_position
	var best := INF
	var found := false
	for node in lead.get_tree().get_nodes_in_group(CapturePoint.GROUP):
		var point := node as CapturePoint
		if point == null or not point.capturable or point.owning_team == team:
			continue
		var d := from.distance_squared_to(point.global_position)
		if d < best:
			best = d
			objective = point.global_position
			found = true
	if found:
		has_objective = true
		return true
	if match_manager != null and is_instance_valid(match_manager):
		for p in match_manager.get_participants():
			if not p.alive or p.team == team or p.team == Teams.NONE:
				continue
			var actor := p.actor
			if actor == null or not is_instance_valid(actor) or not actor.is_inside_tree():
				continue
			var d := from.distance_squared_to(actor.global_position)
			if d < best:
				best = d
				objective = actor.global_position
				found = true
	has_objective = found
	return false


func _choose_formation(lead: PlayerController, is_flag: bool, dist: float) -> void:
	if clock >= _next_probe:
		_next_probe = clock + TIGHT_INTERVAL
		_tight = _probe_tight(lead)
	var want := Formation.WEDGE
	if _tight or (has_objective and dist > FAR_TRAVEL):
		want = Formation.FILE
	elif has_objective and is_flag and dist <= SECURE_RADIUS:
		want = Formation.DIAMOND
	_set_formation(want, false)


## A switch needs FORMATION_HOLD since the last one, unless `immediate`.
func _set_formation(want: Formation, immediate: bool) -> void:
	if want == formation:
		return
	if immediate or clock - _last_switch >= FORMATION_HOLD:
		formation = want
		_last_switch = clock


## Both sides of the leader blocked within TIGHT_PROBE: no room for a wedge.
func _probe_tight(lead: PlayerController) -> bool:
	var space := lead.get_world_3d().direct_space_state
	var from := lead.global_position + Vector3(0.0, PROBE_HEIGHT, 0.0)
	var right := heading.cross(Vector3.UP)
	for side: float in [1.0, -1.0]:
		var q := PhysicsRayQueryParameters3D.create(from, from + right * side * TIGHT_PROBE, WORLD_MASK)
		q.exclude = [lead.get_rid()]
		if space.intersect_ray(q).is_empty():
			return false
	return true


# --- CONTACT: fan out, then fire and manoeuvre ---

func _think_contact(lead: PlayerController, group: Array[PlayerController], threat: Vector3) -> void:
	var origin := lead.global_position
	var axis := _flat_dir(origin, threat, heading)
	heading = axis
	_set_formation(Formation.LINE, true)
	var right := axis.cross(Vector3.UP)
	_compute_slot_targets(group, origin, axis, right)

	if _all_suppressed(group):
		# Pinned down: nobody breaks cover to advance until someone can fire back again
		_end_bounding()
		for m in group:
			var held := SquadOrder.new()
			held.kind = SquadOrder.Kind.HOLD
			held.face = threat
			_orders[m.get_instance_id()] = held
		return

	var k := bound_size(group.size())
	var by_id: Dictionary = {}
	for m in group:
		by_id[m.get_instance_id()] = m
	var active: Array[PlayerController] = []
	for uid: int in _bound.keys():
		if by_id.has(uid):
			active.append(by_id[uid] as PlayerController)
		else:
			_bound.erase(uid)  # Dead, or gone off to hunt alone
	var start_new := false
	if active.is_empty() or active.size() > k:
		start_new = true
	elif clock - _bound_started >= BOUND_TIMEOUT:
		# Whoever has not arrived is stuck: someone else goes next
		for m in active:
			if not _arrived(m, _bound[m.get_instance_id()] as SquadOrder):
				_stuck_until[m.get_instance_id()] = clock + STUCK_PENALTY
		start_new = true
	else:
		start_new = true
		for m in active:
			if not _arrived(m, _bound[m.get_instance_id()] as SquadOrder):
				start_new = false
				break
	if start_new and group.size() == 1:
		# A lone member rests between bounds
		if not active.is_empty():
			_bound.clear()
			_rest_until = clock + rng.randf_range(LONE_HOLD_MIN, LONE_HOLD_MAX)
			start_new = false
		elif clock < _rest_until:
			start_new = false
	if start_new:
		_bound.clear()
		if not _start_bound(group, k, origin, axis, right, threat):
			# Nobody can advance without closing inside the assault range: go in
			mode = Mode.ASSAULT
			_end_bounding()
			return
	for m in group:
		var uid := m.get_instance_id()
		var o: SquadOrder
		if _bound.has(uid):
			o = _bound[uid] as SquadOrder
			o.face = threat
		else:
			o = SquadOrder.new()
			o.kind = SquadOrder.Kind.OVERWATCH
			o.face = threat
			o.fire_at = threat
			o.has_fire_at = true
		_orders[uid] = o


## The line: members sorted by lateral position take the LINE slots, centred on where the squad
## is, so a file fans out sideways without anyone crossing.
func _compute_slot_targets(group: Array[PlayerController], origin: Vector3, axis: Vector3, right: Vector3) -> void:
	_slot_targets = {}
	var centre := 0.0
	for m in group:
		centre += (m.global_position - origin).dot(right)
	centre /= float(group.size())
	var sorted: Array[PlayerController] = group.duplicate()
	sorted.sort_custom(func(a: PlayerController, b: PlayerController) -> bool:
		return (a.global_position - origin).dot(right) < (b.global_position - origin).dot(right))
	var xs: Array[float] = []
	var mean := 0.0
	for off in formation_offsets(Formation.LINE, group.size()):
		xs.append(off.x)
		mean += off.x
	mean /= float(maxi(xs.size(), 1))
	xs.sort()
	for i in range(sorted.size()):
		var m := sorted[i]
		var depth := (m.global_position - origin).dot(axis)
		var spot := origin + axis * depth + right * (centre + xs[i] - mean)
		spot.y = m.global_position.y
		_slot_targets[m.get_instance_id()] = spot


## True when every member of `group` is suppressed (and the group is not empty).
func _all_suppressed(group: Array[PlayerController]) -> bool:
	for m in group:
		if m.suppression == null or not m.suppression.suppressed:
			return false
	return not group.is_empty()


func _arrived(m: PlayerController, o: SquadOrder) -> bool:
	if m.suppression != null and m.suppression.suppressed:
		return true
	return _flat_dist(m.global_position, o.move_to) <= BOUND_ARRIVE


## Sends the k rearmost members forward. False when none of them has room to advance.
func _start_bound(group: Array[PlayerController], k: int, origin: Vector3, axis: Vector3, right: Vector3, threat: Vector3) -> bool:
	var cap := (threat - origin).dot(axis) - (ASSAULT_RANGE - 5.0)
	var front := -INF
	for m in group:
		front = maxf(front, (m.global_position - origin).dot(axis))
	var ranked: Array[PlayerController] = group.duplicate()
	ranked.sort_custom(func(a: PlayerController, b: PlayerController) -> bool:
		var ka := _mover_rank(a)
		var kb := _mover_rank(b)
		if ka != kb:
			return ka < kb
		var pa := (a.global_position - origin).dot(axis)
		var pb := (b.global_position - origin).dot(axis)
		if not is_equal_approx(pa, pb):
			return pa < pb
		return slot_of(a) < slot_of(b))
	_bound_started = clock
	_cover_pending.clear()
	for m in ranked:
		if _bound.size() >= k:
			break
		var uid := m.get_instance_id()
		var p := (m.global_position - origin).dot(axis)
		var p_t := minf(clampf(front + BOUND_LEAD, p + BOUND_MIN, p + BOUND_MAX), cap)
		if p_t - p < MIN_BOUND_ROOM:
			continue
		var slot_pos := _slot_targets.get(uid, m.global_position) as Vector3
		var o := SquadOrder.new()
		o.kind = SquadOrder.Kind.BOUND
		o.sprint = true
		o.face = threat
		o.move_to = origin + axis * p_t + right * (slot_pos - origin).dot(right)
		o.move_to.y = m.global_position.y
		_release_claim(uid)
		_bound[uid] = o
		_cover_pending.append(uid)  # Searched on a later frame: the quota is one per physics frame
	return not _bound.is_empty()


## One cover search for the first waiting bound mover, in update() frames without a think so
## the brains keep that frame's quota. The order is edited in place: the brain reads it each tick.
func _drain_cover_search() -> void:
	if Engine.get_physics_frames() % DRAIN_EVERY != 0:
		return
	while not _cover_pending.is_empty():
		var uid := _cover_pending[0]
		var m := _member_by_id(uid)
		if not _bound.has(uid) or m == null:
			_cover_pending.pop_front()
			continue
		if not CoverFinder.try_begin_search():
			return
		_cover_pending.pop_front()
		var o := _bound[uid] as SquadOrder
		var feet := o.move_to - Vector3(0.0, FEET_BELOW_ORIGIN, 0.0)
		var spot := CoverFinder.find_cover(m.get_world_3d(), feet, o.face, BOUND_COVER_SEARCH, uid)
		if spot.found and _flat_dist(spot.point, o.face) >= ASSAULT_RANGE - 5.0:
			o.move_to = spot.point + Vector3(0.0, FEET_BELOW_ORIGIN, 0.0)
			o.to_cover = true
			CoverFinder.claim(uid, spot.point)
			_claimed[uid] = true
		return


func _member_by_id(uid: int) -> PlayerController:
	for m in _members:
		if m != null and is_instance_valid(m) and m.get_instance_id() == uid:
			return m
	return null


## Lower moves first: members that are not suppressed and have not just failed to arrive.
func _mover_rank(m: PlayerController) -> int:
	var rank := 0
	if m.suppression != null and m.suppression.suppressed:
		rank += 1
	if (_stuck_until.get(m.get_instance_id(), -INF) as float) > clock:
		rank += 2
	return rank


func _release_claim(uid: int) -> void:
	if _claimed.erase(uid):
		CoverFinder.release(uid)


func _end_bounding() -> void:
	_bound.clear()
	_cover_pending.clear()
	_slot_targets = {}
	for uid: int in _claimed.keys():
		CoverFinder.release(uid)
	_claimed.clear()
