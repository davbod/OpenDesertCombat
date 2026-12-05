## WeaponDef — static data for one weapon: handling, magazine and reload numbers.
## Names are military designations only (M16A2, AKM, SMAW, RPG-7).

class_name WeaponDef
extends Resource

enum Kind { HITSCAN, ROCKET }
enum FireMode { SEMI, BURST, AUTO }

const MODE_NAMES: Dictionary = {FireMode.SEMI: "SEMI", FireMode.BURST: "BURST", FireMode.AUTO: "AUTO"}

@export var id: StringName
@export var display_name: String = ""
@export var kind: Kind = Kind.HITSCAN
@export var ammo: AmmoDef
@export var mag_size: int = 30
@export var reserve_start: int = 150  ## Full loadout reserve
@export var fire_interval: float = 0.11  ## Seconds between shots
## Modes the fire-mode key cycles through; the first is the mode a soldier spawns in.
## AUTO fires while the trigger is held, SEMI once per press, BURST `burst_count` rounds per press.
@export var fire_modes: Array[int] = [FireMode.AUTO]
@export var burst_count: int = 3
@export var burst_interval: float = 0.07  ## Seconds between the rounds of a burst; `fire_interval` follows the last one
@export var reload_time_tactical: float = 2.0  ## Reload with rounds still in the magazine
@export var reload_time_empty: float = 2.6
@export var range_m: float = 300.0
@export var low_ammo_fraction: float = 0.25


func mode_name(mode: int) -> String:
	return MODE_NAMES.get(mode, "") as String
