## WeaponState — the live ammo and timers of one carried weapon.

class_name WeaponState
extends RefCounted

var def: WeaponDef
var in_mag: int = 0
var reserve: int = 0
var cooldown_left: float = 0.0
var reload_left: float = 0.0  ## > 0 while reloading
var reload_total: float = 0.0


func _init(p_def: WeaponDef) -> void:
	def = p_def
	refill()


## Full magazine and full reserve; ends any reload.
func refill() -> void:
	in_mag = def.mag_size
	reserve = def.reserve_start
	reload_left = 0.0
	reload_total = 0.0


func total_rounds() -> int:
	return in_mag + reserve


func loadout_total() -> int:
	return def.mag_size + def.reserve_start


func is_reloading() -> bool:
	return reload_left > 0.0


## "" if a reload can start, else "busy" (already reloading), "full" or "no_ammo".
func can_reload() -> String:
	if is_reloading():
		return "busy"
	if in_mag >= def.mag_size:
		return "full"
	if reserve <= 0:
		return "no_ammo"
	return ""


## Moves min(mag_size - in_mag, reserve) rounds from the reserve into the magazine.
func finish_reload() -> void:
	var moved := mini(def.mag_size - in_mag, reserve)
	if moved > 0:
		in_mag += moved
		reserve -= moved
	reload_left = 0.0
	reload_total = 0.0
