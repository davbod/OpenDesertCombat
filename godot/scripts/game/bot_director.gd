## BotDirector — fills both teams with AI soldiers and keeps them deploying.
##
## MatchManager adds one when `BotDirector.enabled` and `settings.bots_per_team > 0`, and
## fill_teams() runs once the humans have registered. Each bot is a PlayerController with
## `is_bot` set, so it takes part in the match like anyone else (registry, tickets, score,
## spawn rules). The director deploys a dead bot as soon as its respawn timer allows, through
## the same request_spawn() a human uses. The hunting itself is the bot's BotBrain.
##
## Bots are grouped into BotSquads of up to four per team. A bot keeps its squad and slot for
## life (also while dead); the director ticks every squad before the bots think, so the orders
## are fresh.

class_name BotDirector
extends Node

const PLAYER_SCENE: PackedScene = preload("res://scenes/infantry/player.tscn")
const PLAN_INTERVAL: float = 1.0  ## Seconds between looks for a squad that could ride

## Global kill-switch. tests/test_base.gd sets it false so no suite gets bots unasked; the
## suites that want them turn it on and reset it in their teardown.
static var enabled: bool = true
## Vehicle crews for new directors (crews_enabled). test_base.gd sets it false, so the bot suites
## keep the vehicles at the base free; bot_crew_test turns it on.
static var crew_default: bool = true

var match_manager: MatchManager
var bots: Array[PlayerController] = []
var squads: Array[BotSquad] = []
## Picks kits. Tests may seed it.
var rng := RandomNumberGenerator.new()
## APC transport (BotTransport): squads with a far objective ride a friendly APC when one is at hand.
var transport_enabled: bool = true
var ride_chance: float = 1.0  ## Chance a squad that could ride does (rolled once per plan)
var trip_time_scale: float = 1.0  ## Multiplies the travel-time cap of a trip
var transports: Array[BotTransport] = []  ## Trips under way
## Vehicle crews (BotCrew): a deploying bot may take a free tank, APC or utility vehicle at its base.
var crews_enabled: bool = crew_default
var crew_share: float = 0.34  ## At most this share of a team's bots crew vehicles
var crew_idle_time: float = 20.0  ## s a vehicle must stand empty at its spawn before a bot takes it
var crew_human_radius: float = 40.0  ## A person this close keeps the vehicle for themselves
var crew_home_radius: float = 25.0  ## m from its VehicleSpawn: still parked at home
var crew_spawn_reach: float = 150.0  ## m from the vehicle to the team spawn the bot deploys at
var crews: Array[BotCrew] = []  ## Crews under way
var _vehicle_idle: Dictionary = {}  ## Vehicle instance id -> s free at home with no person near

var _next_number: int = 1
var _plan_left: float = 0.0
var _next_squad_id: int = 1


func _ready() -> void:
	process_physics_priority = -10  # Orders are set before the bots think


## The squad a bot belongs to, or null.
func squad_of(bot: PlayerController) -> BotSquad:
	for squad in squads:
		if squad.slot_of(bot) >= 0:
			return squad
	return null


func _exit_tree() -> void:
	_drop_transports()


func _physics_process(delta: float) -> void:
	if match_manager == null:
		return
	if match_manager.round_over:
		for t: BotTransport in transports:
			t.end_round()
		_drop_transports()
		_end_crews()
		return
	if crews_enabled:
		_update_vehicle_idle(delta)
	for bot in bots:
		if not is_instance_valid(bot):
			continue
		var p := bot.participant
		if p == null or p.alive or match_manager.time_until_spawn(p) > 0.0:
			continue
		if crews_enabled and _try_crew(bot, p):
			continue
		var spawn := choose_spawn(p)
		if spawn:
			match_manager.request_spawn(p, p.team, choose_kit(p.team), spawn)
	for squad in squads:
		squad.update(delta)
	if transport_enabled:
		_update_transports(delta)
	elif not transports.is_empty():
		for t: BotTransport in transports:  # Switched off mid-trip: everyone gets out where they are
			t.end_round()
		_drop_transports()
	if crews_enabled:
		_update_crews(delta)
	elif not crews.is_empty():
		_end_crews()  # Switched off: everyone gets out where they are


## Ticks the trips under way (ending the finished ones), then now and then offers a ride to squads.
func _update_transports(delta: float) -> void:
	for t: BotTransport in transports.duplicate():
		t.tick(delta)
		if t.is_done():
			var owner_squad := t.get_squad()
			if owner_squad != null:
				owner_squad.transport = null
				owner_squad.ride_after = owner_squad.clock + t.cooldown()
			transports.erase(t)
	_plan_left -= delta
	if _plan_left > 0.0:
		return
	_plan_left = PLAN_INTERVAL
	var claimed := _claimed_vehicles()
	for squad in squads:
		if squad.transport != null or squad.clock < squad.ride_after:
			continue
		var trip := BotTransport.try_plan(squad, claimed, trip_time_scale)
		if trip == null:
			continue
		if ride_chance < 1.0 and rng.randf() >= ride_chance:
			squad.ride_after = squad.clock + BotTransport.COOLDOWN_DONE
			continue
		squad.transport = trip
		transports.append(trip)
		claimed[trip.apc.get_instance_id()] = true


## Every vehicle a trip or a crew has: neither system takes the other's.
func _claimed_vehicles() -> Dictionary:
	var claimed: Dictionary = {}
	for t: BotTransport in transports:
		if is_instance_valid(t.apc):
			claimed[t.apc.get_instance_id()] = true
	for c: BotCrew in crews:
		if is_instance_valid(c.vehicle):
			claimed[c.vehicle.get_instance_id()] = true
	return claimed


# --- Vehicle crews ---

func _update_crews(delta: float) -> void:
	for c: BotCrew in crews.duplicate():
		c.tick(delta)
		if c.is_done():
			crews.erase(c)


func _end_crews() -> void:
	for c: BotCrew in crews:
		c.end_round()
	crews.clear()


## How long each crewable vehicle has stood free at its spawn with no person within
## crew_human_radius (reset to 0 otherwise). A person near, or one who just got out, keeps it.
func _update_vehicle_idle(delta: float) -> void:
	var humans: Array[Vector3] = []
	var waiting_teams: Dictionary = {}  ## Teams with a person not deployed yet (deploy screen, respawn wait)
	for p in match_manager.get_participants():
		if p.is_bot:
			continue
		if p.alive and p.actor != null and is_instance_valid(p.actor) and p.actor.is_inside_tree():
			humans.append(p.actor.global_position)
		elif p.team in Teams.PLAYABLE:
			waiting_teams[p.team] = true
		else:
			for t: int in Teams.PLAYABLE:  # No team picked yet: every team's vehicles wait for them
				waiting_teams[t] = true
	var seen: Dictionary = {}
	for node in get_tree().get_nodes_in_group(VehicleSpawn.GROUP):
		var spawn := node as VehicleSpawn
		if spawn == null or not spawn.has_vehicle() or not BotCrew.is_crewable(spawn.vehicle):
			continue
		var v := spawn.vehicle
		var id := v.get_instance_id()
		seen[id] = true
		var idle := BotCrew.is_free(v) and _flat(v.global_position, spawn.global_position) <= crew_home_radius \
				and not waiting_teams.has(spawn.get_team())
		for h in humans:
			if idle and _flat(h, v.global_position) <= crew_human_radius:
				idle = false
		_vehicle_idle[id] = (float(_vehicle_idle.get(id, 0.0)) + delta) if idle else 0.0
	for id: int in _vehicle_idle.keys():
		if not seen.has(id):
			_vehicle_idle.erase(id)


## Deploys `bot` into a free friendly vehicle at its base and starts a crew, if one qualifies:
## the team's share of crews isn't used up, the vehicle has stood free at home for
## crew_idle_time with no person near (or none of the team waiting to deploy), and a team spawn
## is within crew_spawn_reach. An APC crew waiting at home for its gunner is filled first; then
## tanks, APCs, utility vehicles. True when the bot was deployed (crewing, or on foot if the
## seat was refused).
func _try_crew(bot: PlayerController, p: Participant) -> bool:
	var team_bots := 0
	for b in bots:
		if is_instance_valid(b) and b.team == p.team:
			team_bots += 1
	var crewing := 0
	for c: BotCrew in crews:
		if c.team == p.team:
			crewing += c.crew.size()
	if crewing + 1 > int(floor(team_bots * crew_share)):
		return false
	for c: BotCrew in crews:
		if c.team == p.team and c.wants_gunner():
			var at := _spawn_near(p.team, c.vehicle.global_position)
			if at != null and match_manager.request_spawn(p, p.team, choose_kit(p.team), at).is_empty():
				c.add(bot)
				return true
	var claimed := _claimed_vehicles()
	var pick: Node3D = null
	var pick_spawn: SpawnPoint = null
	for node in get_tree().get_nodes_in_group(VehicleSpawn.GROUP):
		var vs := node as VehicleSpawn
		if vs == null or vs.get_team() != p.team or not vs.has_vehicle():
			continue
		var v := vs.vehicle
		if not BotCrew.is_free(v) or claimed.has(v.get_instance_id()):
			continue
		if float(_vehicle_idle.get(v.get_instance_id(), 0.0)) < crew_idle_time:
			continue
		var sp := _spawn_near(p.team, v.global_position)
		if sp == null:
			continue
		if pick == null or _crew_rank(v) > _crew_rank(pick):
			pick = v
			pick_spawn = sp
	if pick == null:
		return _try_roof_gunner(bot, p)
	if not match_manager.request_spawn(p, p.team, choose_kit(p.team), pick_spawn).is_empty():
		return false
	var crew := BotCrew.new(pick as RigidBody3D, p.team, match_manager, rng.randi())
	if crew.add(bot):
		crews.append(crew)
		_vehicle_idle[pick.get_instance_id()] = 0.0
	return true


## No free vehicle: the bot may take the empty roof gun of a team tank near one of its spawns.
func _try_roof_gunner(bot: PlayerController, p: Participant) -> bool:
	for c: BotCrew in crews:
		if c.team != p.team or not c.wants_roof_gunner():
			continue
		var at := _spawn_near(p.team, c.vehicle.global_position)
		if at != null and match_manager.request_spawn(p, p.team, choose_kit(p.team), at).is_empty():
			c.add(bot)
			return true
	return false


static func _crew_rank(v: Node) -> int:
	if v is TankController:
		return 3
	return 2 if v is ApcController else 1


func _spawn_near(team: int, pos: Vector3) -> SpawnPoint:
	var best: SpawnPoint = null
	var best_d := crew_spawn_reach
	for sp in match_manager.get_spawn_points(team):
		var d := _flat(sp.global_position, pos)
		if d <= best_d:
			best_d = d
			best = sp
	return best


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _drop_transports() -> void:
	for t: BotTransport in transports:
		var owner_squad := t.get_squad()
		if owner_squad != null:
			owner_squad.transport = null
	transports.clear()


## Gives each playable team settings.bots_per_team bots. Humans are not counted: which team a
## human deploys on is only decided later, so counting them would leave the teams lopsided.
func fill_teams() -> void:
	if match_manager == null:
		return
	var per_squad := float(BotSquad.MAX_MEMBERS)
	for team: int in Teams.PLAYABLE:
		var wanted := ceili(match_manager.settings.bots_per_team / per_squad)
		while _squads_of(team).size() < wanted:
			_new_squad(team)
		var have := 0
		for p in match_manager.get_team_participants(team):
			if p.is_bot:
				have += 1
		var need := match_manager.settings.bots_per_team - have
		for i in range(maxi(need, 0)):
			spawn_bot(team)


## Creates one bot on `team`. It starts out of the world; the respawn loop deploys it.
func spawn_bot(team: int) -> PlayerController:
	var bot := PLAYER_SCENE.instantiate() as PlayerController
	if bot == null:
		return null
	bot.is_bot = true
	bot.display_name = "Bot %d" % _next_number
	bot.name = "Bot_%d" % _next_number
	bot.team = team
	_next_number += 1
	_world().add_child(bot)  # _ready registers the participant and takes it out of the world
	var p := bot.participant
	if p and p.alive and not bot.is_alive():
		# Not deployed yet, so no respawn wait: it may deploy on the next tick
		p.alive = false
		p.death_time = -INF
	bots.append(bot)
	var squad := _join_squad(bot)
	var brain := bot.get_brain()
	if brain:
		brain.squad = squad
	return bot


## The team's non-full squad with the fewest members (lowest id on ties), else a new one.
func _join_squad(bot: PlayerController) -> BotSquad:
	var best: BotSquad = null
	for squad in _squads_of(bot.team):
		if not squad.is_full() and (best == null or squad.size() < best.size()):
			best = squad
	if best == null:
		best = _new_squad(bot.team)
	best.add_member(bot)
	return best


func _squads_of(team: int) -> Array[BotSquad]:
	var out: Array[BotSquad] = []
	for squad in squads:
		if squad.team == team:
			out.append(squad)
	return out


func _new_squad(team: int) -> BotSquad:
	var squad := BotSquad.new(team, _next_squad_id)
	_next_squad_id += 1
	squad.rng.seed = rng.randi()
	squad.match_manager = match_manager
	squads.append(squad)
	return squad


## The team's spawn closest to the fighting: nearest to any living enemy, else to the enemy's
## spawns. Only spawns the team holds count; null when it has none.
func choose_spawn(p: Participant) -> SpawnPoint:
	var spawns := match_manager.get_spawn_points(p.team)
	if spawns.is_empty():
		return null
	var anchors: Array[Vector3] = []
	for other in match_manager.get_participants():
		if other.alive and other.team != p.team and other.team in Teams.PLAYABLE:
			var actor := other.actor
			if actor and is_instance_valid(actor) and actor.is_inside_tree():
				anchors.append(actor.global_position)
	if anchors.is_empty():
		for spawn in match_manager.get_spawn_points(Teams.enemy_of(p.team)):
			anchors.append(spawn.global_position)
	if anchors.is_empty():
		return spawns[0]
	var best: SpawnPoint = spawns[0]
	var best_dist := INF
	for spawn in spawns:
		for anchor in anchors:
			var d := spawn.global_position.distance_squared_to(anchor)
			if d < best_dist:
				best_dist = d
				best = spawn
	return best


## A random kit whose slot 1 is a rifle (the brain only fires slot 1). Any kit if none is.
func choose_kit(team: int = Teams.USMC) -> int:
	var ids: Array[int] = []
	for kit in Kits.ALL:
		var kit_id := kit["id"] as int
		var loadout := WeaponCatalog.loadout(team, kit_id)
		if not loadout.is_empty() and loadout[0].kind == WeaponDef.Kind.HITSCAN:
			ids.append(kit_id)
	if ids.is_empty():
		return rng.randi_range(0, Kits.ALL.size() - 1)
	return ids[rng.randi_range(0, ids.size() - 1)]


## Where bots live: the map the match runs in.
func _world() -> Node:
	if match_manager.owner:
		return match_manager.owner
	var parent := match_manager.get_parent()
	return parent if parent else match_manager
