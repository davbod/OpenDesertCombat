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
		return
	for bot in bots:
		if not is_instance_valid(bot):
			continue
		var p := bot.participant
		if p == null or p.alive or match_manager.time_until_spawn(p) > 0.0:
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
	var claimed: Dictionary = {}
	for t: BotTransport in transports:
		claimed[t.apc.get_instance_id()] = true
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
