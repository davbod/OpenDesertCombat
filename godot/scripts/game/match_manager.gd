## MatchManager — the authority for who is in the match, where they may spawn, and the score.
## Clients *request* (join, spawn, pause, suicide, restart); MatchManager validates and acts.
## Every request_*() returns "" on success, otherwise the reason. Today the only client is the
## local player's GameUI; bots (Sprint 5) and network peers (Sprint 6) use the same calls.
##
## - Settings: one MatchSettings per match (injected by GameFlow, else the defaults).
## - Participant registry: id, name, team, kit, kills, deaths, score.
## - Deaths: costs the victim's team a ticket (ConquestManager), credits the killer.
## - Spawning: respawn timer per participant, spawn points owned by the requested team only.
## - Flags: soldiers on a flag when it is captured or neutralised score for it.
## - Round: relays ConquestManager.game_over as round_ended; afterwards spawns and suicides
##   are rejected and a restart may be requested.

extends Node
class_name MatchManager

signal participant_joined(participant: Participant)
signal participant_spawned(participant: Participant)
signal participant_died(participant: Participant, killer: Participant)
signal score_changed(participant: Participant)
signal round_ended(winning_team: int)  ## Relayed from ConquestManager.game_over
signal pause_changed(paused: bool)

const GROUP: StringName = &"match_manager"
const SCORE_KILL: int = 10
const SCORE_TEAMKILL: int = -20
const SCORE_CAPTURE: int = 20
const SCORE_NEUTRALISE: int = 10

## This match's options. Injected by GameFlow before the map enters the tree; null means the
## defaults. Always a private copy once in the tree, so changes never leak into another match.
@export var settings: MatchSettings

var participants: Dictionary = {}  # id -> Participant
var match_time: float = 0.0  ## Seconds since the match started (physics clock; stops while paused)
var round_over: bool = false
var winning_team: int = Teams.NONE
var round_end_time: float = 0.0  ## match_time when the round ended

var _next_id: int = 1
var _conquest: ConquestManager = null
var _settings_owned: bool = false
var _paused_by_us: bool = false


func _enter_tree() -> void:
	add_to_group(GROUP)
	if not _settings_owned:
		_settings_owned = true
		settings = settings.duplicate() as MatchSettings if settings else MatchSettings.new()
		if settings.map_path.is_empty() and owner:
			settings.map_path = owner.scene_file_path


func _ready() -> void:
	_conquest = _find_conquest()
	if _conquest:
		_conquest.reset_tickets(settings.tickets)
		_conquest.game_over.connect(_on_game_over)
	for node in get_tree().get_nodes_in_group(CapturePoint.GROUP):
		var point := node as CapturePoint
		if point:
			point.captured.connect(_on_flag_changed.bind(point))
	if BotDirector.enabled and settings.bots_per_team > 0:
		var director := BotDirector.new()
		director.name = "BotDirector"
		director.match_manager = self
		add_child(director)
		director.fill_teams.call_deferred()


func _exit_tree() -> void:
	if _paused_by_us:
		_paused_by_us = false
		get_tree().paused = false


## The ConquestManager of this map: searched in the map first, then the whole tree.
func _find_conquest() -> ConquestManager:
	var scope: Node = owner if owner else get_parent()
	var found: ConquestManager = null
	if scope:
		found = scope.find_child("ConquestManager", true, false) as ConquestManager
	if found == null:
		found = get_tree().root.find_child("ConquestManager", true, false) as ConquestManager
	return found


func _physics_process(delta: float) -> void:
	match_time += delta


## --- Registry ---

## Adds a soldier to the match. The actor is assumed alive and already placed in the world,
## unless settings.deploy_on_join: then they join dead (no respawn wait), the actor is taken
## out of the world (despawn()) and they deploy from the deploy screen.
func register(actor: Node3D, display_name: String, team: int, is_local: bool = false) -> Participant:
	var existing := participant_for(actor)
	if existing:
		return existing
	var p := Participant.new()
	p.id = _next_id
	_next_id += 1
	p.display_name = display_name
	p.team = team
	p.actor = actor
	p.is_local = is_local
	p.kit_id = int(actor.get("active_kit_id")) if "active_kit_id" in actor else 0
	participants[p.id] = p
	var hc := _health_of(actor)
	if hc:
		hc.died.connect(_on_actor_died.bind(p))
	if settings.deploy_on_join:
		p.alive = false
		p.death_time = -INF
		if actor.has_method("despawn"):
			actor.call("despawn")
	participant_joined.emit(p)
	return p


func get_participant(id: int) -> Participant:
	return participants.get(id)


## Every participant, sorted by id.
func get_participants() -> Array[Participant]:
	var result: Array[Participant] = []
	for p: Participant in participants.values():
		result.append(p)
	result.sort_custom(func(a: Participant, b: Participant) -> bool: return a.id < b.id)
	return result


## The participant behind any node: their own actor, or the crew of a vehicle.
func participant_for(node: Object) -> Participant:
	if node == null or not is_instance_valid(node):
		return null
	for p: Participant in participants.values():
		if p.actor == node:
			return p
	if "occupant" in node:
		var occupant: Object = node.get("occupant")
		if occupant and occupant != node:
			return participant_for(occupant)
	return null


func get_team_participants(team: int) -> Array[Participant]:
	var result: Array[Participant] = []
	for p: Participant in participants.values():
		if p.team == team:
			result.append(p)
	return result


## --- Spawning ---

func get_spawn_points(team: int) -> Array[SpawnPoint]:
	var result: Array[SpawnPoint] = []
	if team == Teams.NONE:
		return result
	for node in get_tree().get_nodes_in_group(SpawnPoint.GROUP):
		var spawn := node as SpawnPoint
		if spawn and spawn.get_team() == team:
			result.append(spawn)
	return result


func time_until_spawn(p: Participant) -> float:
	if p == null or p.alive:
		return 0.0
	return maxf(0.0, p.death_time + settings.respawn_time - match_time)


## Why a spawn request would fail right now, or "" if it would succeed.
func validate_spawn(p: Participant, team: int, kit_id: int, spawn: SpawnPoint) -> String:
	if not _is_participant(p):
		return "Not in the match"
	if round_over:
		return "Round over"
	if p.alive:
		return "Already deployed"
	if not (team in Teams.PLAYABLE):
		return "Pick a team"
	if not Kits.is_valid(kit_id):
		return "Pick a kit"
	if spawn == null or not is_instance_valid(spawn):
		return "Pick a spawn point"
	if spawn.get_team() != team:
		return "%s is not held by %s" % [spawn.get_display_name(), Teams.name_of(team)]
	if time_until_spawn(p) > 0.0:
		return "Wait %d s" % ceili(time_until_spawn(p))
	return ""


## Deploys a dead participant if the request is valid. Returns "" on success, else the reason.
func request_spawn(p: Participant, team: int, kit_id: int, spawn: SpawnPoint) -> String:
	var reason := validate_spawn(p, team, kit_id, spawn)
	if not reason.is_empty():
		return reason
	p.team = team
	p.kit_id = kit_id
	p.alive = true
	if p.actor and is_instance_valid(p.actor) and p.actor.has_method("spawn_at"):
		p.actor.call("spawn_at", spawn.get_spawn_transform(), team, kit_id)
	participant_spawned.emit(p)
	return ""


## --- Requests: pause, suicide, restart ---

## Pauses or resumes the match for `p`. Single-player menus pause the whole SceneTree;
## with settings.allow_pause off (multiplayer) pausing is refused and the world keeps running.
func request_pause(p: Participant, paused: bool) -> String:
	if not _is_participant(p):
		return "Not in the match"
	if paused and not settings.allow_pause:
		return "Pausing is off in this match"
	_set_paused(paused)
	return ""


## Kills `p`'s soldier as a self-inflicted death: no kill credit, −1 ticket, +1 death.
func request_suicide(p: Participant) -> String:
	if not _is_participant(p):
		return "Not in the match"
	if round_over:
		return "Round over"
	var hc := _health_of(p.actor)
	if not p.alive or hc == null or hc.is_dead():
		return "Not deployed"
	hc.take_damage(maxf(hc.current_health, 1.0), p.actor)
	return ""


## Starts the same match again (same settings, fresh map) once the round is over.
func request_restart(p: Participant) -> String:
	if not _is_participant(p):
		return "Not in the match"
	if not round_over:
		return "Round still running"
	var game := GameFlow.get_instance()
	if game == null:
		return "Can't restart without GameFlow"
	var err := game.start_match(settings)
	if err != OK:
		return "Can't restart (%s)" % error_string(err)
	return ""


func is_paused() -> bool:
	return is_inside_tree() and get_tree().paused


## True when this hit applies: always between enemies, to yourself, or with no attacker;
## between teammates only with friendly fire on.
func allows_damage(attacker: Object, victim: Object) -> bool:
	return settings.friendly_fire or not Teams.is_friendly_fire(attacker, victim)


## Tickets `team` has left (so the UI only needs MatchManager).
func get_tickets(team: int) -> int:
	return int(_conquest.tickets.get(team, 0)) if _conquest else 0


func _set_paused(paused: bool) -> void:
	if not is_inside_tree() or get_tree().paused == paused:
		return
	get_tree().paused = paused
	_paused_by_us = paused
	pause_changed.emit(paused)


func _is_participant(p: Participant) -> bool:
	return p != null and participants.get(p.id) == p


func _health_of(actor: Node) -> HealthComponent:
	if actor == null or not is_instance_valid(actor):
		return null
	return actor.find_child("HealthComponent", true, false) as HealthComponent


## --- Deaths & score ---

func _on_actor_died(attacker: Node3D, victim: Participant) -> void:
	if not victim.alive:
		return
	victim.alive = false
	victim.deaths += 1
	victim.death_time = match_time

	var killer := participant_for(attacker)
	if killer and killer != victim:
		if killer.team != victim.team:
			killer.kills += 1
			_add_score(killer, SCORE_KILL)
		else:
			_add_score(killer, SCORE_TEAMKILL)
	else:
		killer = null  # suicide, crash or unknown
	score_changed.emit(victim)

	if _conquest:
		_conquest.on_player_killed(victim.team)
	participant_died.emit(victim, killer)


func _on_game_over(winner: int) -> void:
	if round_over:
		return
	round_over = true
	winning_team = winner
	round_end_time = match_time
	round_ended.emit(winner)


func _on_flag_changed(_point_name: String, new_team: int, point: CapturePoint) -> void:
	# Captured → the new owner's soldiers on the flag score; neutralised → the attackers score
	var points := SCORE_CAPTURE
	var scoring_team := new_team
	if new_team == Teams.NONE:
		points = SCORE_NEUTRALISE
		var counts := point.get_team_counts()
		scoring_team = Teams.USMC if counts[Teams.USMC] > counts[Teams.OPFOR] else Teams.OPFOR
	for body in point.get_bodies():
		if Teams.of(body) != scoring_team:
			continue
		var p := participant_for(body)
		if p and p.alive:
			_add_score(p, points)


func _add_score(p: Participant, amount: int) -> void:
	p.score += amount
	score_changed.emit(p)
