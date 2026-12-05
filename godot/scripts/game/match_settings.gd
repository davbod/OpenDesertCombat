## MatchSettings — the options for one match: which map, tickets, respawn time, friendly fire,
## pausing and how soldiers join. The single source of truth for match options.
##
## GameFlow injects a copy into the map's MatchManager before the map enters the tree. A map
## loaded directly (dev runs, tests) gets the defaults: MatchManager creates them itself.
## Every field is an @export so Resource.duplicate() copies it.

class_name MatchSettings
extends Resource

const TICKETS_MIN: int = 10
const TICKETS_MAX: int = 5000
const RESPAWN_TIME_MAX: float = 60.0
const RESUPPLY_TIME_MIN: float = 0.1
const RESUPPLY_TIME_MAX: float = 60.0
const BOTS_MIN: int = 0
const BOTS_MAX: int = 16

enum TimeOfDay { DAY, NIGHT }

@export var map_path: String = ""  ## Filled from the map's scene path when a map is loaded directly
@export_range(10, 5000, 10) var tickets: int = 300  ## Starting tickets per team
@export_range(0, 60, 1) var respawn_time: float = 10.0  ## Seconds after death before a soldier may deploy again
@export_range(0.1, 60, 0.1) var resupply_time: float = 10.0  ## Seconds a soldier stands in an owned flag zone to resupply
@export var friendly_fire: bool = false  ## Damage between teammates applies
@export var allow_pause: bool = true  ## Single-player: menus pause the SceneTree. Multiplayer sets it to false
@export var deploy_on_join: bool = false  ## Soldiers join on the deploy screen, not at the map's Player position
@export_range(0, 16, 1) var bots_per_team: int = 4  ## AI soldiers on each team, on top of any humans; 0 = none
## DAY or NIGHT (TimeOfDay). Kept an int: a typed enum var would raise INT_AS_ENUM_WITHOUT_CAST.
@export_enum("Day", "Night") var time_of_day: int = TimeOfDay.DAY


func to_dict() -> Dictionary:
	return {
		"map_path": map_path,
		"tickets": tickets,
		"respawn_time": respawn_time,
		"resupply_time": resupply_time,
		"friendly_fire": friendly_fire,
		"allow_pause": allow_pause,
		"deploy_on_join": deploy_on_join,
		"bots_per_team": bots_per_team,
		"time_of_day": time_of_day,
	}


## Builds settings from a dictionary (a network message or saved options). Missing keys and
## values of the wrong type keep the defaults; numbers are clamped to the allowed ranges.
static func from_dict(d: Dictionary) -> MatchSettings:
	var s := MatchSettings.new()
	var map_value: Variant = d.get("map_path")
	if map_value is String:
		s.map_path = map_value
	var tickets_value: Variant = d.get("tickets")
	if tickets_value is int or tickets_value is float:
		s.tickets = clampi(int(tickets_value), TICKETS_MIN, TICKETS_MAX)
	var respawn_value: Variant = d.get("respawn_time")
	if (respawn_value is int or respawn_value is float) and not is_nan(float(respawn_value)):
		s.respawn_time = clampf(float(respawn_value), 0.0, RESPAWN_TIME_MAX)
	var resupply_value: Variant = d.get("resupply_time")
	if (resupply_value is int or resupply_value is float) and not is_nan(float(resupply_value)):
		s.resupply_time = clampf(float(resupply_value), RESUPPLY_TIME_MIN, RESUPPLY_TIME_MAX)
	var ff_value: Variant = d.get("friendly_fire")
	if ff_value is bool:
		s.friendly_fire = ff_value
	var pause_value: Variant = d.get("allow_pause")
	if pause_value is bool:
		s.allow_pause = pause_value
	var join_value: Variant = d.get("deploy_on_join")
	if join_value is bool:
		s.deploy_on_join = join_value
	var bots_value: Variant = d.get("bots_per_team")
	if (bots_value is int or bots_value is float) and not is_nan(float(bots_value)):
		s.bots_per_team = clampi(int(bots_value), BOTS_MIN, BOTS_MAX)
	var tod_value: Variant = d.get("time_of_day")
	if (tod_value is int or tod_value is float) and not is_nan(float(tod_value)):
		s.time_of_day = clampi(int(tod_value), TimeOfDay.DAY, TimeOfDay.NIGHT)
	return s
