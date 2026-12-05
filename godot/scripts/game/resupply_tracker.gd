## ResupplyTracker — a soldier's flag resupply timer. Its parent is the PlayerController, which
## owns `weapons`.
##
## A living soldier on foot who stands inside a flag zone their team owns, with no enemy in the
## zone, fills the timer (`duration`, from MatchSettings.resupply_time). When it completes the
## soldier's weapons are refilled to the loadout and the tracker stays RESUPPLIED until a reset:
## leaving the zone or a vehicle, the flag being contested or lost, dying, or respawning.
## Main bases count as flags for their owning team.

class_name ResupplyTracker
extends Node

signal started()
signal completed()
signal reset(reason: StringName)  ## &"left", &"contested", &"lost", &"died", &"respawned"

const IDLE := &"idle"
const RESUPPLYING := &"resupplying"
const RESUPPLIED := &"resupplied"

var state: StringName = IDLE
var elapsed: float = 0.0
var duration: float = 10.0  ## Read from the match settings; tests override it

var _flag: CapturePoint
var _was_alive: bool = true
var _last_setting: float = -1.0
var _match: MatchManager


func _physics_process(_delta: float) -> void:
	var player := get_parent() as PlayerController
	if player == null:
		return
	_refresh_duration()
	var alive := player.is_alive()
	if not alive:
		if _was_alive:
			_was_alive = false
			_reset(&"died")
		return
	if not _was_alive:
		_was_alive = true
		_reset(&"respawned", true)
	if state != IDLE:
		var reason := _break_reason(player)
		if reason != &"":
			_reset(reason)
	if state == IDLE:
		var flag := _find_flag(player)
		if flag:
			_flag = flag
			state = RESUPPLYING
			elapsed = 0.0
			started.emit()
	if state == RESUPPLYING:
		elapsed += _delta
		if elapsed >= duration:
			_complete()


## 0..1
func get_progress() -> float:
	return clampf(elapsed / duration, 0.0, 1.0) if duration > 0.0 else 0.0


## The CapturePoint being used, or null.
func get_flag() -> Node:
	return _flag if state != IDLE and is_instance_valid(_flag) else null


## Test hook: completes at once through weapons.resupply_to_loadout(). Returns the rounds given.
func resupply_now() -> int:
	return _complete()


func _complete() -> int:
	var owner_weapons: Variant = get_parent().get("weapons") if get_parent() else null
	var given := 0
	if owner_weapons is WeaponInventory:
		given = (owner_weapons as WeaponInventory).resupply_to_loadout()
	state = RESUPPLIED
	elapsed = duration
	completed.emit()
	return given


## Returns to idle. `always` emits `reset` even when already idle (a respawn).
func _reset(reason: StringName, always: bool = false) -> void:
	var was_idle := state == IDLE
	state = IDLE
	elapsed = 0.0
	_flag = null
	if not was_idle or always:
		reset.emit(reason)


## Why the current flag no longer serves this soldier, or &"" if it still does.
func _break_reason(player: PlayerController) -> StringName:
	if player.is_in_vehicle or not is_instance_valid(_flag) or not _flag.has_body(player):
		return &"left"
	if _flag.owning_team != player.team or player.team == Teams.NONE:
		return &"lost"
	if _enemy_present(_flag, player.team):
		return &"contested"
	return &""


func _find_flag(player: PlayerController) -> CapturePoint:
	if player.is_in_vehicle or player.team == Teams.NONE:
		return null
	for node in get_tree().get_nodes_in_group(CapturePoint.GROUP):
		var point := node as CapturePoint
		if point == null or not point.has_body(player):
			continue
		if point.owning_team == player.team and not _enemy_present(point, player.team):
			return point
	return null


func _enemy_present(point: CapturePoint, team: int) -> bool:
	var counts := point.get_team_counts()
	return counts.get(Teams.enemy_of(team), 0) > 0


## Follows MatchSettings.resupply_time; a value set directly on `duration` holds until the
## setting changes.
func _refresh_duration() -> void:
	if not is_instance_valid(_match) or not _match.is_inside_tree():
		_match = get_tree().get_first_node_in_group(MatchManager.GROUP) as MatchManager if is_inside_tree() else null
	var value := _match.settings.resupply_time if _match and _match.settings else 10.0
	if not is_equal_approx(value, _last_setting):
		_last_setting = value
		duration = value
