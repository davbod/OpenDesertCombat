## WeaponDef — static data for one weapon: handling, magazine and reload numbers.
## Names are military designations only (M16A2, AKM, SMAW, RPG-7).

class_name WeaponDef
extends Resource

enum Kind { HITSCAN, ROCKET }

@export var id: StringName
@export var display_name: String = ""
@export var kind: Kind = Kind.HITSCAN
@export var ammo: AmmoDef
@export var mag_size: int = 30
@export var reserve_start: int = 150  ## Full loadout reserve
@export var fire_interval: float = 0.11  ## Seconds between shots
@export var automatic: bool = true  ## Hold to fire; the launcher is one shot per press
@export var reload_time_tactical: float = 2.0  ## Reload with rounds still in the magazine
@export var reload_time_empty: float = 2.6
@export var range_m: float = 300.0
@export var low_ammo_fraction: float = 0.25
