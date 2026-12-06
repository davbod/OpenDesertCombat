## End-to-end test for the bot tactics together: squads move in formation, fire team and
## manoeuvre team bound and overwatch, suppressed bots take cover and fire less, and tracers
## show it. Three phases on test_desert, all seeded:
##   A. one OPFOR squad with no enemies heads for a flag in formation;
##   B. a squad pinned by suppression takes cover, holds, and fires far less than the other side;
##   C. two full squads fight across open ground with cover boxes in front of each.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/tactics_e2e_test.gd

extends "res://tests/test_base.gd"

const SEED: int = 4242
const SAMPLE_TICKS: int = 15  ## 0.25 s
const FORM_TIME: float = 12.0
const PIN_TIME: float = 8.0
const FIGHT_TIME: float = 45.0
const BIG_HEALTH: float = 100000.0
const START_X: float = -300.0
const OPFOR_Z: float = 160.0
const USMC_Z: float = 260.0
const SPACING: float = 6.0
const CROWD_TIME: float = 24.0
const FROZEN_LIMIT: float = 15.0  ## An engaged bot changes state at least this often

var mm: MatchManager
var director: BotDirector
var shots: Dictionary = {}  ## team -> rifle_shot count


func _run() -> void:
	seed(SEED)
	await _test_formation()
	await _test_pinned_squad()
	await _test_fight()
	await _test_crowd()
	BotDirector.enabled = false
	_finish()


# --- Setup ---

## Loads test_desert with 4 bots a team, waits until all eight are alive, switches the map's own
## flags off and seeds every random source.
func _start() -> bool:
	BotDirector.enabled = true
	seed(SEED)
	var s := MatchSettings.new()
	s.bots_per_team = 4
	s.respawn_time = 3.0
	if not _load_map(TEST_DESERT, s):
		return false
	var player := _find("Player") as PlayerController
	mm = _find("MatchManager") as MatchManager
	director = _find("BotDirector") as BotDirector
	if not (player and mm and director):
		_fail("test_desert.tscn is missing the Player, MatchManager or BotDirector")
		return false
	director.transport_enabled = false  # These scenarios are about bots on foot: no APC trips (bot_transport_test covers those)
	await _ticks(5)
	player.despawn()
	for node in get_nodes_in_group(CapturePoint.GROUP):
		(node as CapturePoint).capturable = false
	var waited := 0.0
	while waited < 15.0 and not _all_alive():
		await _ticks(SAMPLE_TICKS)
		waited += 0.25
	_check(director.bots.size() == 8 and _all_alive(), "all eight bots are deployed (%d bots)" % director.bots.size())
	director.rng.seed = SEED
	var n := 0
	for squad in director.squads:
		squad.rng.seed = SEED + n
		n += 1
	n = 0
	shots = {Teams.USMC: 0, Teams.OPFOR: 0}
	for bot in director.bots:
		bot.get_brain().rng.seed = SEED + 100 + n
		n += 1
		var team := bot.team
		bot.rifle_shot.connect(func(_from: Vector3, _to: Vector3, _hit: Object) -> void: shots[team] += 1)
	return director.bots.size() == 8


func _all_alive() -> bool:
	for bot in director.bots:
		if not bot.is_alive():
			return false
	return not director.bots.is_empty()


func _team(team: int) -> Array[PlayerController]:
	var out: Array[PlayerController] = []
	for bot in director.bots:
		if bot.team == team:
			out.append(bot)
	return out


## Puts a team in a line along x at depth `z`, all facing the same way (-z), and refills health.
func _line_up(team: int, z: float) -> void:
	var bots := _team(team)
	for i in range(bots.size()):
		var x := START_X + (float(i) - 1.5) * SPACING
		bots[i].spawn_at(Transform3D(Basis(), Vector3(x, 1.0, z)), team, 0)
		var hc := bots[i].find_child("HealthComponent", true, false) as HealthComponent
		hc.max_health = BIG_HEALTH
		hc.current_health = BIG_HEALTH


## Takes a team out of the world for good (no respawn).
func _remove_team(team: int) -> void:
	for bot in _team(team):
		bot.despawn()
		var p := bot.participant
		p.alive = false
		p.death_time = INF


func _make_box(pos: Vector3, size: Vector3) -> StaticBody3D:
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	wall.add_child(shape)
	map.add_child(wall)
	wall.global_position = Vector3(pos.x, size.y * 0.5, pos.z)
	wall.add_to_group(CoverFinder.GROUP)
	wall.set_meta(CoverFinder.RADIUS_META, 1.5)
	return wall


func _cover_row(z: float) -> void:
	for x: float in [START_X - 12.0, START_X, START_X + 12.0]:
		_make_box(Vector3(x, 0.0, z), Vector3(3.0, 2.2, 1.0))


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## Mean distance of the living members from their formation slots, the leader's own slot first.
func _slot_lag(squad: BotSquad) -> float:
	var living := squad.living()
	var lead := squad.leader()
	var offsets := BotSquad.formation_offsets(squad.formation, living.size())
	var total := 0.0
	for i in range(living.size()):
		total += _flat(living[i].global_position, BotSquad.slot_world(lead.global_position, squad.heading, offsets[i]))
	return total / float(maxi(living.size(), 1))


func _centroid(bots: Array[PlayerController]) -> Vector3:
	var sum := Vector3.ZERO
	var n := 0
	for bot in bots:
		if bot.is_alive():
			sum += bot.global_position
			n += 1
	return sum / float(maxi(n, 1))


# --- A. Formation ---

func _test_formation() -> void:
	print("\n-- A squad moves in formation toward a flag")
	if not await _start():
		return
	_remove_team(Teams.USMC)
	var flag := CapturePoint.new()
	flag.point_name = "Objective"
	map.add_child(flag)
	flag.global_position = Vector3(START_X, 0.0, OPFOR_Z - 200.0)
	_line_up(Teams.OPFOR, OPFOR_Z)
	await _ticks(10)
	var squad := director.squad_of(_team(Teams.OPFOR)[0])
	_check(squad != null and squad.size() == 4, "the OPFOR bots form one squad of four")
	if squad == null:
		return
	var lead_start := squad.leader().global_position
	var start_gap := _flat(lead_start, flag.global_position)
	var elapsed := 0.0
	var fired := 0
	var lag_sum := 0.0
	var lag_n := 0
	while elapsed < FORM_TIME:
		await _ticks(SAMPLE_TICKS)
		elapsed += 0.25
		if elapsed > FORM_TIME - 4.0:
			lag_sum += _slot_lag(squad)
			lag_n += 1
	fired = shots[Teams.OPFOR]
	var lead := squad.leader()
	var progress := start_gap - _flat(lead.global_position, flag.global_position)
	_check(progress >= 30.0, "the leader advanced %.0f m toward the flag in %.0f s (at least 30)" % [progress, FORM_TIME])
	var mean := lag_sum / float(maxi(lag_n, 1))
	_check(mean < 8.0, "members sat %.1f m from their slots on average over the last 4 s (under 8)" % mean)
	_check(fired == 0, "no shots without an enemy (%d)" % fired)
	_check(squad.mode == BotSquad.Mode.MOVE, "the squad is moving, not in contact")


# --- B. A pinned squad ---

func _test_pinned_squad() -> void:
	print("\n-- A squad that is pinned takes cover, holds and fires less")
	if not await _start():
		return
	_cover_row(USMC_Z - 4.0)  # Cover may not be more than a couple of metres nearer the threat than the bot
	_line_up(Teams.OPFOR, OPFOR_Z)
	_line_up(Teams.USMC, USMC_Z)
	await _ticks(10)
	var usmc := _team(Teams.USMC)
	var threat_pos := Vector3(START_X, 1.5, OPFOR_Z)
	for bot in usmc:
		bot.suppression.add(1.0, threat_pos, null)
		bot.suppression.frozen = true  # Stays pinned: no decay for this phase
	var squad := director.squad_of(usmc[0])
	var seen_bound := false
	var seen_cover := false
	var covered := false
	var seen_hold := false
	shots = {Teams.USMC: 0, Teams.OPFOR: 0}
	var elapsed := 0.0
	while elapsed < PIN_TIME:
		await _ticks(SAMPLE_TICKS)
		elapsed += 0.25
		for bot in usmc:
			if not bot.is_alive():
				continue
			var order := squad.order_for(bot)
			seen_bound = seen_bound or order.kind == SquadOrder.Kind.BOUND
			seen_hold = seen_hold or order.kind == SquadOrder.Kind.HOLD
			var state := bot.get_brain().state
			if state == BotBrain.State.TAKE_COVER or state == BotBrain.State.PEEK:
				seen_cover = true
				var feet := bot.global_position - Vector3(0.0, CoverFinder.FEET_BELOW_ORIGIN, 0.0)
				if state == BotBrain.State.TAKE_COVER and CoverFinder.is_covered(bot.get_world_3d(), feet, bot.suppression.threat_pos):
					covered = true
	_check(seen_cover, "pinned bots go to cover (TAKE_COVER or PEEK)")
	_check(covered, "a pinned bot sat in TAKE_COVER on a spot that is covered from the threat")
	_check(squad.mode != BotSquad.Mode.MOVE, "the pinned squad knows about the enemy (%s)" % str(squad.mode))
	_check(seen_hold, "a squad with every member suppressed holds")
	_check(not seen_bound, "a squad with every member suppressed never orders a bound")
	var usmc_shots: int = shots[Teams.USMC]
	var opfor_shots: int = shots[Teams.OPFOR]
	_check(opfor_shots > 0, "the unsuppressed side fires (%d shots)" % opfor_shots)
	_check(usmc_shots * 2 <= opfor_shots, "the pinned side returns less than half the fire (%d vs %d shots)" % [usmc_shots, opfor_shots])


# --- C. The fight ---

func _test_fight() -> void:
	print("\n-- Two squads fight, with bounding, suppression, cover and tracers")
	if not await _start():
		return
	_cover_row(OPFOR_Z + 25.0)
	_cover_row(USMC_Z - 25.0)
	_line_up(Teams.OPFOR, OPFOR_Z)
	_line_up(Teams.USMC, USMC_Z)
	await _ticks(10)
	var start_gap := _flat(_centroid(_team(Teams.USMC)), _centroid(_team(Teams.OPFOR)))
	var min_gap := start_gap
	var start_pos: Dictionary = {}
	var alive_throughout: Dictionary = {}
	var moved: Dictionary = {}
	var samples: Dictionary = {}
	var unstuck: Dictionary = {}
	for bot in director.bots:
		var uid := bot.get_instance_id()
		start_pos[uid] = bot.global_position
		alive_throughout[uid] = true
		moved[uid] = 0.0
		samples[uid] = 0
		unstuck[uid] = 0
	var tracers_seen := false
	var max_supp := 0.0
	var in_cover_seen := false
	var bound_seen := false
	var overwatch_seen := false
	var movers_ok := true
	var worst_movers := 0
	var kill_seen := false
	var elapsed := 0.0
	var met := false
	while elapsed < FIGHT_TIME and not met:
		await _ticks(SAMPLE_TICKS)
		elapsed += 0.25
		for node in get_nodes_in_group(TracerPool.GROUP):
			if (node as TracerPool).active_count() > 0:
				tracers_seen = true
		for squad in director.squads:
			var living := squad.living()
			var movers := 0
			for bot in living:
				var kind := squad.order_for(bot).kind
				if kind == SquadOrder.Kind.BOUND:
					movers += 1
					bound_seen = true
				elif kind == SquadOrder.Kind.OVERWATCH:
					overwatch_seen = true
			worst_movers = maxi(worst_movers, movers)
			if movers > BotSquad.bound_size(living.size()):
				movers_ok = false
		for bot in director.bots:
			var uid := bot.get_instance_id()
			if not bot.is_alive():
				if alive_throughout[uid]:
					kill_seen = true
				alive_throughout[uid] = false
				continue
			samples[uid] += 1
			max_supp = maxf(max_supp, bot.suppression.value)
			var brain := bot.get_brain()
			if brain.state == BotBrain.State.UNSTICK:
				unstuck[uid] += 1
			if brain.state == BotBrain.State.TAKE_COVER:
				var feet := bot.global_position - Vector3(0.0, CoverFinder.FEET_BELOW_ORIGIN, 0.0)
				if CoverFinder.is_covered(bot.get_world_3d(), feet, bot.suppression.threat_pos):
					in_cover_seen = true
			moved[uid] = maxf(moved[uid] as float, _flat(bot.global_position, start_pos[uid] as Vector3))
		min_gap = minf(min_gap, _flat(_centroid(_team(Teams.USMC)), _centroid(_team(Teams.OPFOR))))
		met = shots[Teams.USMC] > 0 and shots[Teams.OPFOR] > 0 and tracers_seen and max_supp >= 0.5 \
				and in_cover_seen and bound_seen and overwatch_seen and (start_gap - min_gap >= 20.0 or kill_seen) \
				and elapsed >= 15.0
	_check(shots[Teams.USMC] > 0 and shots[Teams.OPFOR] > 0, "both teams fire (USMC %d, OPFOR %d shots)" % [shots[Teams.USMC], shots[Teams.OPFOR]])
	_check(tracers_seen, "the tracer pool was active")
	_check(max_supp >= 0.5, "some bot was suppressed to %.2f (at least 0.5)" % max_supp)
	_check(in_cover_seen, "some bot was in TAKE_COVER on a covered spot")
	_check(bound_seen, "BOUND orders were seen")
	_check(overwatch_seen, "OVERWATCH orders were seen")
	_check(movers_ok, "never more movers than bound_size(living) in a squad (at most %d at once)" % worst_movers)
	_check(start_gap - min_gap >= 20.0 or kill_seen, "the squads closed %.0f m (or a kill happened: %s)" % [start_gap - min_gap, str(kill_seen)])
	var stuck_bad := 0
	var idle := 0
	for bot in director.bots:
		var uid := bot.get_instance_id()
		var n := samples[uid] as int
		if n > 0 and float(unstuck[uid] as int) / float(n) > 0.4:
			stuck_bad += 1
		if alive_throughout[uid] and (moved[uid] as float) < 3.0:
			idle += 1
	_check(stuck_bad == 0, "no bot spent more than 40%% of the samples in UNSTICK (%d did)" % stuck_bad)
	_check(idle == 0, "every bot that lived throughout moved at least 3 m (%d did not)" % idle)
	_check(elapsed <= FIGHT_TIME, "the fight ran within %.0f s (%.1f s)" % [FIGHT_TIME, elapsed])


# --- D. Thirty-two bots: cover fighting at scale ---

## Sixteen a team across a front with cover in front of each: engaged bots stay tethered and keep
## cycling between peeking and hiding (none frozen), and the cover searches stay inside the budget
## (one per physics tick, never more than 60 rays in a tick, a low average).
func _test_crowd() -> void:
	print("\n-- Thirty-two bots fight from cover: tethered, none frozen, searches within budget")
	BotDirector.enabled = true
	seed(SEED)
	var settings := MatchSettings.new()
	settings.bots_per_team = 16
	settings.respawn_time = 3.0
	if not _load_map(TEST_DESERT, settings):
		return
	var player := _find("Player") as PlayerController
	mm = _find("MatchManager") as MatchManager
	director = _find("BotDirector") as BotDirector
	if not (player and mm and director):
		_fail("test_desert.tscn is missing the Player, MatchManager or BotDirector")
		return
	await _ticks(5)
	player.despawn()
	for node in get_nodes_in_group(CapturePoint.GROUP):
		(node as CapturePoint).capturable = false
	var waited := 0.0
	while waited < 20.0 and not _all_alive():
		await _ticks(SAMPLE_TICKS)
		waited += 0.25
	_check(director.bots.size() == 32 and _all_alive(), "all 32 bots are deployed (%d)" % director.bots.size())
	var n := 0
	for squad in director.squads:
		squad.rng.seed = SEED + n
		n += 1
	n = 0
	for bot in director.bots:
		bot.get_brain().rng.seed = SEED + 100 + n
		n += 1
	for team: int in [Teams.OPFOR, Teams.USMC]:
		var z := OPFOR_Z if team == Teams.OPFOR else USMC_Z
		var bots := _team(team)
		for i in range(bots.size()):
			bots[i].spawn_at(Transform3D(Basis(), Vector3(START_X + (float(i) - 7.5) * 8.0, 1.0, z)), team, 0)
			var hc := bots[i].find_child("HealthComponent", true, false) as HealthComponent
			hc.max_health = BIG_HEALTH
			hc.current_health = BIG_HEALTH
		for x in range(-60, 61, 12):
			_make_box(Vector3(START_X + float(x), 0.0, z + (25.0 if team == Teams.OPFOR else -25.0)), Vector3(3.0, 2.2, 1.0))
	await _ticks(10)
	var last_state: Dictionary = {}
	var last_change: Dictionary = {}
	var worst_still := 0.0
	var worst_tether := 0.0
	var engaged_samples := 0
	var peek_seen := 0
	var max_rays := 0
	var total_rays := 0
	var frames := 0
	var elapsed := 0.0
	var ticks_run := 0
	while elapsed < CROWD_TIME:
		var rays_before := CoverFinder.rays_cast
		await _ticks(1)
		ticks_run += 1
		var used := CoverFinder.rays_cast - rays_before
		max_rays = maxi(max_rays, used)
		total_rays += used
		frames += 1
		elapsed += 1.0 / 60.0
		if ticks_run % 15 != 0:
			continue
		for bot in director.bots:
			if not bot.is_alive():
				continue
			var uid := bot.get_instance_id()
			var brain := bot.get_brain()
			if brain.state == BotBrain.State.PEEK:
				peek_seen += 1
			if last_state.get(uid, -1) != brain.state:
				last_state[uid] = brain.state
				last_change[uid] = elapsed
			if brain._cover_engage and brain._cover != null and brain._cover_mode != BotBrain.CoverMode.NONE:
				if brain._cover_arrived:
					engaged_samples += 1
					worst_tether = maxf(worst_tether, _flat(bot.global_position, brain._cover.point))
				worst_still = maxf(worst_still, elapsed - (last_change.get(uid, elapsed) as float))
			else:
				last_change[uid] = elapsed
	_check(engaged_samples > 30, "bots fought from engaged cover (%d samples)" % engaged_samples)
	_check(peek_seen > 5, "and peeked (%d samples)" % peek_seen)
	_check(worst_tether <= BotBrain.TETHER + 0.3, "engaged bots stayed within the tether (worst %.2f m)" % worst_tether)
	_check(worst_still < FROZEN_LIMIT, "no engaged bot went %.0f s without changing state (worst %.1f s)" % [FROZEN_LIMIT, worst_still])
	_check(max_rays <= 70, "no tick used more than 70 cover rays (max %d)" % max_rays)
	_check(float(total_rays) / float(maxi(frames, 1)) <= 30.0, "the average is a low %.1f rays a tick" % (float(total_rays) / float(maxi(frames, 1))))
