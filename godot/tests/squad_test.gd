## Headless test for BotSquad and the director's squads: formation offsets, membership and the
## leader, how the director fills squads, formation choice (file, wedge, diamond, line), the
## fan-out on contact, shared contacts and bounding overwatch (one half moves while the other
## halts and fires), the lone member, and the assault hand-over.
## The soldiers are real player.tscn bots with silent brains (body = null), placed and moved by
## hand; contacts come in through report_contact(). The squad clock is stepped by hand, so most
## scenarios run without waiting.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/squad_test.gd

extends "res://tests/test_base.gd"

const PLAYER_SCENE := "res://scenes/infantry/player.tscn"
const FIELD := Vector3(-300.0, 0.0, 200.0)  ## Empty desert, far from flags and buildings
const STEP: float = 0.2

var mm: MatchManager
var counter: int = 0


func _run() -> void:
	seed(4242)
	if not _load_map(TEST_DESERT):
		_finish()
		return
	mm = _find("MatchManager") as MatchManager
	var player := _find("Player") as PlayerController
	if not (mm and player):
		_fail("test_desert.tscn is missing the Player or MatchManager")
		_finish()
		return
	await _ticks(10)
	player.despawn()
	for node in get_nodes_in_group(CapturePoint.GROUP):
		(node as CapturePoint).capturable = false  # The test places its own flags

	_test_offsets()
	await _test_membership()
	await _test_formation_choice()
	await _test_orders_and_losses()
	await _test_fan_out()
	await _test_shared_contacts()
	await _test_bounding()
	await _test_bound_events()
	await _test_cover_spread()
	await _test_frozen_follower()
	await _test_lone_and_assault()
	await _test_director()
	BotDirector.enabled = false
	_finish()


# --- Offsets ---

func _test_offsets() -> void:
	print("\n-- Formation offsets")
	var s := 0.7071
	var table := {
		BotSquad.Formation.FILE: [Vector2(0, 6), Vector2(0, 12), Vector2(0, 18)],
		BotSquad.Formation.WEDGE: [Vector2(-s * 8, s * 8), Vector2(s * 8, s * 8), Vector2(-2 * s * 8, 2 * s * 8)],
		BotSquad.Formation.LINE: [Vector2(-10, 0), Vector2(10, 0), Vector2(-20, 0)],
		BotSquad.Formation.DIAMOND: [Vector2(-8, 8), Vector2(8, 8), Vector2(0, 16)],
	}
	var exact := true
	for f: int in table.keys():
		var want: Array = table[f]
		if BotSquad.slot_offset(f as BotSquad.Formation, 0) != Vector2.ZERO:
			exact = false
		for i in range(3):
			if not BotSquad.slot_offset(f as BotSquad.Formation, i + 1).is_equal_approx(want[i] as Vector2):
				exact = false
	_check(exact, "slot_offset matches the table for every formation and index 0..3")
	var sizes_ok := true
	var apart_ok := true
	var spacing_ok := true
	for f: BotSquad.Formation in [BotSquad.Formation.WEDGE, BotSquad.Formation.LINE, BotSquad.Formation.FILE, BotSquad.Formation.DIAMOND]:
		var spacing := BotSquad.spacing_of(f)
		spacing_ok = spacing_ok and spacing >= 6.0 and spacing <= 10.0
		for n in range(1, 5):
			var offsets := BotSquad.formation_offsets(f, n)
			sizes_ok = sizes_ok and offsets.size() == n and offsets[0] == Vector2.ZERO
			for a in range(offsets.size()):
				for b in range(a + 1, offsets.size()):
					apart_ok = apart_ok and offsets[a].distance_to(offsets[b]) >= 0.9 * spacing
	_check(sizes_ok, "formation_offsets(f, n) has n slots and starts at (0, 0), n = 1..4")
	_check(apart_ok, "no two slots are closer than 0.9 x spacing")
	_check(spacing_ok, "spacing is 6 to 10 m for every formation")
	_check(BotSquad.bound_size(0) == 0 and BotSquad.bound_size(1) == 1 and BotSquad.bound_size(2) == 1 and BotSquad.bound_size(3) == 1 and BotSquad.bound_size(4) == 2, "bound_size is 0, 1, 1, 1, 2 for 0..4")
	var w := BotSquad.slot_world(Vector3(10, 0, 10), Vector3(0, 0, -1), Vector2(3, 5))
	_check(w.is_equal_approx(Vector3(13, 0, 15)), "slot_world: x is to the right, y is behind (%s)" % w)


# --- Membership and leader ---

func _test_membership() -> void:
	print("\n-- Membership and leader")
	var squad := BotSquad.new(Teams.OPFOR, 1)
	var bots := await _bots(Teams.OPFOR, 5, FIELD, 6.0)
	var slots: Array[int] = []
	for i in range(4):
		slots.append(squad.add_member(bots[i]))
	_check(slots == [0, 1, 2, 3], "add_member fills slots 0..3 (%s)" % [slots])
	_check(squad.add_member(bots[4]) == -1 and squad.is_full(), "a fifth member is refused: the squad is full")
	var other := await _bots(Teams.USMC, 1, FIELD + Vector3(50, 0, 0), 6.0)
	squad.remove_member(bots[3])
	_check(squad.add_member(other[0]) == -1, "a bot of the other team is refused")
	_check(squad.add_member(bots[0]) == -1, "adding the same bot twice is refused")
	_check(squad.size() == 3 and squad.member_at(3) == null, "remove_member frees the slot")
	_check(squad.add_member(bots[4]) == 3, "the freed slot is reused")
	_check(squad.leader() == bots[0] and squad.slot_of(bots[2]) == 2, "the leader is the lowest living slot")
	_kill(bots[0])
	await _ticks(2)
	squad.think()
	_check(squad.leader() == bots[1], "when the leader dies, the next slot leads within one think")
	_teleport(bots[1], FIELD + Vector3(0, 0.9, -200))
	_check(squad.leader() == bots[2], "a lone member far from the others does not lead the cluster")
	_check(squad.order_for(other[0]).kind == SquadOrder.Kind.FREE and squad.order_for(null).kind == SquadOrder.Kind.FREE, "an unknown or null bot gets a FREE order")
	for b in bots:
		_remove(b)
	_remove(other[0])


# --- Formation choice ---

func _test_formation_choice() -> void:
	print("\n-- Formation choice")
	var bots := await _bots(Teams.OPFOR, 4, FIELD, 6.0)
	var squad := _squad(bots)
	var flag := _flag(FIELD + Vector3(0, 0, -300))
	squad.think()
	_check(squad.formation == BotSquad.Formation.FILE, "a flag 300 m away gives FILE (%d)" % squad.formation)
	_check(squad.mode == BotSquad.Mode.MOVE, "no contact: MOVE")
	flag.global_position = FIELD + Vector3(0, 0, -100)
	squad.clock += 0.5
	squad.think()
	_check(squad.formation == BotSquad.Formation.FILE, "a non-contact switch waits FORMATION_HOLD (still FILE after 0.5 s)")
	squad.clock += BotSquad.FORMATION_HOLD
	squad.think()
	_check(squad.formation == BotSquad.Formation.WEDGE, "a flag 100 m away gives WEDGE")
	flag.global_position = FIELD + Vector3(0, 0, -20)
	squad.clock += BotSquad.FORMATION_HOLD + 0.1
	squad.think()
	_check(squad.formation == BotSquad.Formation.DIAMOND, "a flag 20 m away gives DIAMOND")
	flag.global_position = FIELD + Vector3(0, 0, -100)
	squad.clock += BotSquad.FORMATION_HOLD + 0.1
	var left := _wall(bots[0].global_position + Vector3(-6, 0, 0), Vector3(1, 6, 40))
	var right := _wall(bots[0].global_position + Vector3(6, 0, 0), Vector3(1, 6, 40))
	await _ticks(2)
	squad.think()
	_check(squad.formation == BotSquad.Formation.FILE, "walls 6 m either side of the leader give FILE")
	_free(left)
	_free(right)
	squad.clock += BotSquad.FORMATION_HOLD + BotSquad.TIGHT_INTERVAL + 0.1
	squad.think()
	_check(squad.formation == BotSquad.Formation.WEDGE, "with the walls gone it opens out to WEDGE again")
	squad.report_contact(null, FIELD + Vector3(0, 0, -80))
	squad.think()
	_check(squad.formation == BotSquad.Formation.LINE and squad.mode == BotSquad.Mode.CONTACT, "a contact 80 m away gives LINE and CONTACT at once (%d, %d)" % [squad.formation, squad.mode])
	_free(flag)
	for b in bots:
		_remove(b)


func _test_orders_and_losses() -> void:
	print("\n-- Travelling orders, and closing up after a loss")
	var bots := await _bots(Teams.OPFOR, 4, FIELD, 6.0)
	var squad := _squad(bots)
	var flag := _flag(FIELD + Vector3(0, 0, -100))
	squad.think()
	var lead_order := squad.order_for(bots[0])
	_check(lead_order.kind == SquadOrder.Kind.MOVE and absf(lead_order.move_to.z - (FIELD.z - BotSquad.LEAD_DISTANCE)) < 0.5, "the leader walks %.0f m toward the flag (%s)" % [BotSquad.LEAD_DISTANCE, lead_order.move_to])
	_check(lead_order.sprint, "the leader sprints at 100 m while the followers keep up")
	var follower_ok := true
	for i in range(1, 4):
		var o := squad.order_for(bots[i])
		follower_ok = follower_ok and o.kind == SquadOrder.Kind.MOVE and not o.has_fire_at
	_check(follower_ok, "every follower gets MOVE")
	# A follower more than LEADER_WAIT behind holds the leader
	_teleport(bots[3], bots[3].global_position + Vector3(0, 0, 45))
	squad.think()
	_check(squad.order_for(bots[0]).kind == SquadOrder.Kind.HOLD, "the leader holds when a follower lags more than %.0f m" % BotSquad.LEADER_WAIT)
	_check(squad.order_for(bots[3]).sprint, "the straggler sprints")
	_teleport(bots[3], FIELD + Vector3(0, 0.9, 18))
	# A member lost: the shape closes up
	squad.clock += 3.0
	squad.think()
	var offsets := BotSquad.formation_offsets(squad.formation, 3)
	var before := squad.order_for(bots[3]).move_to
	_kill(bots[1])
	await _ticks(2)
	squad.think()
	var want := BotSquad.slot_world(bots[0].global_position, squad.heading, offsets[2])
	_check(squad.order_for(bots[3]).move_to.is_equal_approx(want) and not squad.order_for(bots[3]).move_to.is_equal_approx(before), "after a loss the last member takes the next slot in (closes up)")
	# The flag is reached
	flag.global_position = bots[0].global_position + Vector3(0, 0, -1)
	squad.think()
	_check(squad.order_for(bots[0]).kind == SquadOrder.Kind.HOLD, "the leader holds once the flag is reached")
	_free(flag)
	for b in bots:
		_remove(b)


# --- Fan-out ---

func _test_fan_out() -> void:
	print("\n-- Fan-out on contact")
	var bots := await _bots(Teams.OPFOR, 4, FIELD, 6.0)  # A file along z
	var squad := _squad(bots)
	var threat := FIELD + Vector3(80, 0, 0)  # Off to the side
	squad.report_contact(null, threat)
	squad.think()
	var axis := (threat - bots[0].global_position)
	axis.y = 0.0
	axis = axis.normalized()
	var right := axis.cross(Vector3.UP)
	var lo := INF
	var hi := -INF
	for b in bots:
		var lat := squad.slot_target_for(b).dot(right)
		lo = minf(lo, lat)
		hi = maxf(hi, lat)
	_check(hi - lo >= 2.0 * BotSquad.SPACING_LINE, "the line slots spread %.1f m across the threat axis (at least %.0f)" % [hi - lo, 2.0 * BotSquad.SPACING_LINE])
	for b in bots:
		_teleport(b, squad.slot_target_for(b))
	squad.think()
	lo = INF
	hi = -INF
	for b in bots:
		var lat := b.global_position.dot(right)
		lo = minf(lo, lat)
		hi = maxf(hi, lat)
	_check(hi - lo >= 2.0 * BotSquad.SPACING_LINE, "once in place the squad really is that wide (%.1f m)" % (hi - lo))
	var still := true
	for b in bots:
		still = still and squad.slot_target_for(b).distance_to(b.global_position) < 1.0
	_check(still, "the line is stable: slots do not drift once filled")
	for b in bots:
		_remove(b)


# --- Shared contacts ---

func _test_shared_contacts() -> void:
	print("\n-- Shared contacts")
	var bots := await _bots(Teams.OPFOR, 4, FIELD, 6.0)
	var squad := _squad(bots)
	var enemy := _make_actor(Teams.USMC)
	enemy.global_position = FIELD + Vector3(0, 0, -90)
	squad.report_contact(enemy, enemy.global_position)  # "Member 1" saw it
	var everyone := true
	for b in bots:
		var c := squad.nearest_contact(b.global_position)
		everyone = everyone and not c.is_empty() and c["node"] == enemy and (c["pos"] as Vector3).is_equal_approx(enemy.global_position)
	_check(everyone, "nearest_contact gives the same contact to every member")
	_check(squad.has_contact(), "has_contact: it is within CONTACT_RANGE of the leader")
	squad.update(STEP)
	_check(squad.mode == BotSquad.Mode.CONTACT, "the squad goes to CONTACT")
	var t := 0.0
	while t < BotSquad.CONTACT_MEMORY + 0.1:
		squad.update(STEP)
		t += STEP
	_check(squad.nearest_contact(bots[0].global_position).is_empty(), "after %.1f s the contact is forgotten" % t)
	_check(squad.mode == BotSquad.Mode.MOVE and not squad.has_contact(), "and the mode goes back to MOVE")
	var far := _make_actor(Teams.USMC)
	far.global_position = FIELD + Vector3(0, 0, -300)
	squad.report_contact(far, far.global_position)
	squad.think()
	_check(squad.mode == BotSquad.Mode.MOVE and not squad.has_contact(), "a contact 300 m away is beyond CONTACT_RANGE")
	far.free()
	squad.think()
	_check(squad.nearest_contact(bots[0].global_position).is_empty(), "a freed enemy drops out of the contacts")
	enemy.free()
	for b in bots:
		_remove(b)


# --- Bounding overwatch ---

## Runs `n` members at a contact 100 m ahead for 30 s of squad time, moving each mover to its
## order's move_to one second after the order was given. Returns the facts the checks need.
func _bound_run(n: int, cover_box: bool = false) -> Dictionary:
	var bots := await _bots(Teams.OPFOR, n, FIELD, 8.0, true)  # A line across x
	var squad := _squad(bots)
	var threat := FIELD + Vector3(0, 0, -100)
	var enemy := _make_actor(Teams.USMC)
	enemy.global_position = threat
	var start_centroid := _centroid(bots)
	var seen := {"mover_sets": [] as Array[String], "bad_count": 0, "bad_overwatch": 0, "bad_delta": 0, "bad_close": 0, "bounds": 0, "think": 0, "assault": false, "min_movers": 99, "max_movers": 0}
	var given: Dictionary = {}  # id -> [clock, move_to]
	var last_sig := ""
	var t := 0.0
	while t < 30.0:
		squad.report_contact(enemy, threat)
		squad.update(STEP)
		t += STEP
		if squad.mode == BotSquad.Mode.ASSAULT:
			seen["assault"] = true
			break
		if squad.mode != BotSquad.Mode.CONTACT:
			continue
		seen["think"] = (seen["think"] as int) + 1
		var movers := squad.movers()
		var living := squad.living()
		seen["min_movers"] = mini(seen["min_movers"] as int, movers.size())
		seen["max_movers"] = maxi(seen["max_movers"] as int, movers.size())
		if movers.size() > BotSquad.bound_size(living.size()) or movers.is_empty():
			seen["bad_count"] = (seen["bad_count"] as int) + 1
		var axis := threat - squad.leader().global_position
		axis.y = 0.0
		axis = axis.normalized()
		var sig := ""
		for m in living:
			var o := squad.order_for(m)
			if o.kind == SquadOrder.Kind.BOUND:
				sig += "%d," % squad.slot_of(m)
				var uid := m.get_instance_id()
				if not given.has(uid) or not (given[uid][1] as Vector3).is_equal_approx(o.move_to):
					given[uid] = [t, o.move_to]
					var d := (o.move_to - m.global_position).dot(axis)
					var capped := (threat - o.move_to).dot(axis) < BotSquad.ASSAULT_RANGE - 4.5
					if not capped and not o.to_cover and (d < BotSquad.BOUND_MIN - 0.5 or d > BotSquad.BOUND_MAX + 0.5):
						seen["bad_delta"] = (seen["bad_delta"] as int) + 1
				if _flat(o.move_to, threat) < BotSquad.ASSAULT_RANGE - 5.0 - 0.01:
					seen["bad_close"] = (seen["bad_close"] as int) + 1
			elif o.kind != SquadOrder.Kind.OVERWATCH or not o.has_fire_at:
				seen["bad_overwatch"] = (seen["bad_overwatch"] as int) + 1
		if sig != last_sig:
			last_sig = sig
			seen["bounds"] = (seen["bounds"] as int) + 1
			(seen["mover_sets"] as Array[String]).append(sig)
		for m in movers:
			var g: Array = given[m.get_instance_id()]
			if t - (g[0] as float) >= 1.0 - 0.001:
				_teleport(m, g[1] as Vector3)
	seen["closed"] = start_centroid.distance_to(threat) - _centroid(bots).distance_to(threat)
	seen["t"] = t
	enemy.free()
	for b in bots:
		_remove(b)
	return seen


func _test_bounding() -> void:
	print("\n-- Bounding overwatch (contact 100 m ahead, 30 s)")
	for n: int in [4, 3, 2]:
		var r := await _bound_run(n)
		var tag := "n=%d" % n
		_check(r["bad_count"] == 0 and r["think"] > 5, "%s: at every think movers are 1..bound_size (%d bad of %d)" % [tag, r["bad_count"], r["think"]])
		_check(r["bad_overwatch"] == 0, "%s: everyone not moving is in OVERWATCH with a fire_at point" % tag)
		_check(r["bounds"] >= 3, "%s: the set of movers changes at least 3 times (%d: %s)" % [tag, r["bounds"], r["mover_sets"]])
		_check(r["bad_delta"] == 0, "%s: an uncapped bound is %.0f to %.0f m farther along the axis" % [tag, BotSquad.BOUND_MIN, BotSquad.BOUND_MAX])
		_check(r["bad_close"] == 0, "%s: no bound ends within %.0f m of the threat" % [tag, BotSquad.ASSAULT_RANGE - 5.0])
		_check(r["assault"] or (r["closed"] as float) >= 20.0, "%s: it reached ASSAULT or closed %.0f m (%s, closed %.0f m)" % [tag, 20.0, r["assault"], r["closed"]])


func _test_bound_events() -> void:
	print("\n-- Bounding: losses, suppression, stuck movers")
	var threat := FIELD + Vector3(0, 0, -100)
	var enemy := _make_actor(Teams.USMC)
	enemy.global_position = threat

	# A loss mid-bound rebalances
	var bots := await _bots(Teams.OPFOR, 4, FIELD, 8.0, true)
	var squad := _squad(bots)
	squad.report_contact(enemy, threat)
	squad.think()
	_check(squad.movers().size() == 2, "n=4: two movers")
	var still: PlayerController = null
	for b in bots:
		if squad.order_for(b).kind != SquadOrder.Kind.BOUND:
			still = b
			break
	_kill(still)
	await _ticks(2)
	squad.report_contact(enemy, threat)
	squad.think()
	_check(squad.movers().size() == 1 and BotSquad.bound_size(3) == 1, "killing one mid-bound rebalances to bound_size(3) = 1 on the next think (%d)" % squad.movers().size())

	# A stuck mover is replaced after BOUND_TIMEOUT
	for b in bots:
		_remove(b)
	bots = await _bots(Teams.OPFOR, 4, FIELD, 8.0, true)
	squad = _squad(bots)
	squad.report_contact(enemy, threat)
	squad.think()
	var first := _mover_slots(squad)
	var t := 0.0
	var changed_early := false
	while t < BotSquad.BOUND_TIMEOUT - 0.5:
		squad.report_contact(enemy, threat)
		squad.update(STEP)
		t += STEP
		changed_early = changed_early or _mover_slots(squad) != first
	_check(not changed_early, "n=4: stuck movers keep the order until the timeout (%s)" % [first])
	while t < BotSquad.BOUND_TIMEOUT + 1.0:
		squad.report_contact(enemy, threat)
		squad.update(STEP)
		t += STEP
	var after := _mover_slots(squad)
	var overlap := false
	for s in after:
		overlap = overlap or first.has(s)
	_check(not after.is_empty() and not overlap, "after %.0f s the other members go instead (%s then %s)" % [BotSquad.BOUND_TIMEOUT, first, after])
	for b in bots:
		_remove(b)

	# A suppressed mover counts as arrived
	bots = await _bots(Teams.OPFOR, 2, FIELD, 8.0, true)
	squad = _squad(bots)
	squad.report_contact(enemy, threat)
	squad.think()
	var mover := squad.movers()[0]
	mover.suppression.frozen = true
	mover.suppression.add(0.6, threat, enemy)
	squad.think()
	var next := squad.movers()
	_check(next.size() == 1 and next[0] != mover, "n=2: a suppressed mover counts as arrived and the other goes next")
	mover.suppression.reset()
	enemy.free()
	for b in bots:
		_remove(b)

## With a cover wall in front of each bound point, both movers of a four-bot squad end up with a
## covered spot: the searches are spread over frames (one per frame), not left to the first mover.
func _test_cover_spread() -> void:
	print("\n-- Bound cover searches across frames")
	var threat := FIELD + Vector3(0, 0, -100)
	var enemy := _make_actor(Teams.USMC)
	enemy.global_position = threat
	var bots := await _bots(Teams.OPFOR, 4, FIELD, 8.0, true)
	var squad := _squad(bots)
	squad.report_contact(enemy, threat)
	squad.think()
	var movers := squad.movers()
	_check(movers.size() == 2, "n=4: two movers")
	var walls: Array[StaticBody3D] = []
	for m in movers:
		var o := squad.order_for(m)
		var wall := _wall(o.move_to + Vector3(0, 0, -3.0), Vector3(6.0, 3.0, 1.0))
		wall.add_to_group(CoverFinder.GROUP)
		walls.append(wall)
	for i in range(12):
		await _ticks(1)
		squad.update(0.0)
	var covered := 0
	for m in movers:
		if squad.order_for(m).to_cover:
			covered += 1
	_check(covered == 2, "both movers get a cover spot (%d of 2)" % covered)
	squad.update(0.0)
	_check(squad.movers().size() == 2, "the movers stay the same while the searches finish")
	for w in walls:
		_free(w)
	enemy.free()
	for b in bots:
		_remove(b)


## One follower that never moves stops holding the leader up after LAG_TIMEOUT.
func _test_frozen_follower() -> void:
	print("\n-- A frozen follower")
	var bots := await _bots(Teams.OPFOR, 4, FIELD, 6.0)
	var squad := _squad(bots)
	var flag := _flag(FIELD + Vector3(0, 0, -100))
	_teleport(bots[3], bots[3].global_position + Vector3(0, 0, 45))
	var lead := squad.leader()
	var early_hold := true
	var t := 0.0
	while t < BotSquad.LAG_TIMEOUT - 1.0:
		squad.update(STEP)
		t += STEP
		early_hold = early_hold and squad.order_for(lead).kind == SquadOrder.Kind.HOLD
	_check(early_hold, "the leader waits for a follower more than %.0f m behind" % BotSquad.LEADER_WAIT)
	while t < BotSquad.LAG_TIMEOUT + 1.0:
		squad.update(STEP)
		t += STEP
	_check(squad.order_for(lead).kind == SquadOrder.Kind.MOVE, "after %.0f s the leader goes on without it" % BotSquad.LAG_TIMEOUT)
	_check(squad.order_for(bots[3]).kind == SquadOrder.Kind.MOVE, "the straggler keeps its order to catch up")
	_teleport(bots[3], lead.global_position + Vector3(0, 0, 6))
	squad.update(STEP)
	_check(not squad._lag_since.has(bots[3].get_instance_id()), "catching up clears the lag timer")
	_free(flag)
	for b in bots:
		_remove(b)


func _mover_slots(squad: BotSquad) -> Array[int]:
	var out: Array[int] = []
	for m in squad.movers():
		out.append(squad.slot_of(m))
	out.sort()
	return out


# --- Lone member and assault ---

func _test_lone_and_assault() -> void:
	print("\n-- A lone member, and the assault")
	var threat := FIELD + Vector3(0, 0, -100)
	var enemy := _make_actor(Teams.USMC)
	enemy.global_position = threat
	var bots := await _bots(Teams.OPFOR, 1, FIELD, 8.0, true)
	var squad := _squad(bots)
	var kinds: Array[int] = []
	var t := 0.0
	var given_at := -1.0
	var given_to := Vector3.ZERO
	while t < 40.0:
		squad.report_contact(enemy, threat)
		squad.update(STEP)
		t += STEP
		if squad.mode != BotSquad.Mode.CONTACT:
			break
		var o := squad.order_for(bots[0])
		if kinds.is_empty() or kinds[kinds.size() - 1] != o.kind:
			kinds.append(o.kind)
		if o.kind == SquadOrder.Kind.BOUND:
			if given_at < 0.0 or not given_to.is_equal_approx(o.move_to):
				given_at = t
				given_to = o.move_to
			elif t - given_at >= 1.0:
				_teleport(bots[0], given_to)
		else:
			given_at = -1.0
	var bounds := kinds.count(SquadOrder.Kind.BOUND)
	var waits := kinds.count(SquadOrder.Kind.OVERWATCH)
	_check(bounds >= 2 and waits >= 1, "a lone member alternates BOUND and OVERWATCH (%d bounds, %d halts: %s)" % [bounds, waits, kinds])
	_check(squad.mode == BotSquad.Mode.ASSAULT or _flat(bots[0].global_position, threat) < 75.0, "and it gets closer to the threat (%.0f m, mode %d)" % [_flat(bots[0].global_position, threat), squad.mode])
	for b in bots:
		_remove(b)

	# Assault: a contact inside ASSAULT_RANGE gives everyone FREE
	bots = await _bots(Teams.OPFOR, 4, FIELD, 8.0, true)
	squad = _squad(bots)
	enemy.global_position = FIELD + Vector3(0, 0, -30)
	squad.report_contact(enemy, enemy.global_position)
	squad.think()
	var all_free := true
	for b in bots:
		all_free = all_free and squad.order_for(b).kind == SquadOrder.Kind.FREE
	_check(squad.mode == BotSquad.Mode.ASSAULT and all_free, "a contact inside %.0f m: ASSAULT, every order FREE" % BotSquad.ASSAULT_RANGE)
	enemy.global_position = FIELD + Vector3(0, 0, -37)
	squad.report_contact(enemy, enemy.global_position)
	squad.think()
	_check(squad.mode == BotSquad.Mode.ASSAULT, "the assault holds a few metres past the line (no flicker)")
	enemy.global_position = FIELD + Vector3(0, 0, -60)
	squad.report_contact(enemy, enemy.global_position)
	squad.think()
	_check(squad.mode == BotSquad.Mode.CONTACT and squad.movers().size() >= 1, "at 60 m it is back to fire and manoeuvre")
	# A member far from the leader hunts alone
	_teleport(bots[3], FIELD + Vector3(0, 0.9, 150))
	squad.think()
	_check(squad.order_for(bots[3]).kind == SquadOrder.Kind.FREE, "a member more than %.0f m from the leader gets FREE" % BotSquad.FREE_DISTANCE)
	enemy.free()
	for b in bots:
		_remove(b)


# --- Director ---

func _test_director() -> void:
	print("\n-- The director's squads")
	var expected := {4: [4], 6: [3, 3], 9: [3, 3, 3], 16: [4, 4, 4, 4]}
	for count: int in expected.keys():
		var s := MatchSettings.new()
		s.bots_per_team = count
		s.respawn_time = 1.0
		BotDirector.enabled = true
		if not _load_map(TEST_DESERT, s):
			continue
		var director := _find("BotDirector") as BotDirector
		var manager := _find("MatchManager") as MatchManager
		await _ticks(5)
		if director == null:
			_fail("no director at %d bots a team" % count)
			continue
		for bot in director.bots:
			bot.get_brain().body = null
		var ok_sizes := true
		var one_team := true
		var branded := true
		for team: int in Teams.PLAYABLE:
			var sizes: Array[int] = []
			for squad in director.squads:
				if squad.team != team:
					continue
				sizes.append(squad.size())
				one_team = one_team and squad.size() <= BotSquad.MAX_MEMBERS
				for i in range(BotSquad.MAX_MEMBERS):
					var m := squad.member_at(i)
					one_team = one_team and (m == null or m.team == team)
			sizes.sort_custom(func(a: int, b: int) -> bool: return a > b)
			ok_sizes = ok_sizes and sizes == (expected[count] as Array)
		for bot in director.bots:
			branded = branded and bot.get_brain().squad != null and bot.get_brain().squad == director.squad_of(bot)
		_check(ok_sizes, "%d a team: squad sizes %s per team" % [count, expected[count]])
		_check(one_team, "%d a team: one team per squad, at most %d members" % [count, BotSquad.MAX_MEMBERS])
		_check(branded, "%d a team: every brain has its squad" % count)
		_check(director.process_physics_priority < 0, "the director runs before the bots (priority %d)" % director.process_physics_priority)
		if count == 6:
			var bot := director.bots[1]
			var squad := director.squad_of(bot)
			var slot := squad.slot_of(bot)
			_kill(bot)
			await _ticks(2)
			await _seconds(1.5)
			_check(bot.is_alive() and director.squad_of(bot) == squad and squad.slot_of(bot) == slot, "after a kill and respawn the bot keeps its squad and slot")
			var clock_before := squad.clock
			await _seconds(0.5)
			_check(squad.clock > clock_before, "the director ticks its squads (clock %.2f to %.2f)" % [clock_before, squad.clock])
		if manager:
			manager.round_over = true


# --- Helpers ---

## n real bots of `team` in a line from `at` (a file along z, or a line across x), silent.
func _bots(team: int, n: int, at: Vector3, gap: float, across: bool = false) -> Array[PlayerController]:
	var out: Array[PlayerController] = []
	for i in range(n):
		counter += 1
		var bot := (load(PLAYER_SCENE) as PackedScene).instantiate() as PlayerController
		bot.is_bot = true
		bot.display_name = "Sq %d" % counter
		bot.name = "Sq_%d" % counter
		bot.team = team
		map.add_child(bot)
		await _ticks(2)
		bot.get_brain().rng.seed = counter
		var pos := at + (Vector3(gap * i, 0.0, 0.0) if across else Vector3(0.0, 0.0, gap * i))
		bot.spawn_at(Transform3D(Basis(), pos + Vector3(0, 1.0, 0)), team, 0)
		bot.get_brain().body = null
		out.append(bot)
	await _ticks(10)
	return out


func _squad(bots: Array[PlayerController]) -> BotSquad:
	var squad := BotSquad.new(bots[0].team, 1)
	squad.rng.seed = 99
	for b in bots:
		squad.add_member(b)
	return squad


func _flag(pos: Vector3) -> CapturePoint:
	var flag := CapturePoint.new()
	flag.point_name = "Test"
	map.add_child(flag)
	flag.global_position = pos
	return flag


func _wall(pos: Vector3, size: Vector3) -> StaticBody3D:
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	wall.add_child(shape)
	map.add_child(wall)
	wall.global_position = Vector3(pos.x, size.y * 0.5, pos.z)
	return wall


## Out of the tree at once (so groups and rays stop seeing it), then freed.
func _free(node: Node) -> void:
	if node.get_parent():
		node.get_parent().remove_child(node)
	node.queue_free()


func _remove(bot: PlayerController) -> void:
	if not is_instance_valid(bot):
		return
	var p := mm.participant_for(bot)
	if p:
		p.alive = false
	bot.despawn()
	_free(bot)


func _kill(bot: PlayerController) -> void:
	var hc := bot.find_child("HealthComponent", true, false) as HealthComponent
	hc.take_damage(hc.current_health + 1.0, null)


func _centroid(bots: Array[PlayerController]) -> Vector3:
	var sum := Vector3.ZERO
	for b in bots:
		sum += b.global_position
	return sum / float(bots.size())


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
