## WeaponCatalog — which weapons a soldier carries. Every kit has the team's rifle in slot 1;
## only the Engineer also has the team's launcher (slot 2). Medic and Sniper keep the rifle
## until their own weapons (M249 / RPK, M40A1 / SVD) are built.

class_name WeaponCatalog
extends RefCounted

const M16A2: WeaponDef = preload("res://data/weapons/m16a2.tres")
const AKM: WeaponDef = preload("res://data/weapons/akm.tres")
const SMAW: WeaponDef = preload("res://data/weapons/smaw.tres")
const RPG7: WeaponDef = preload("res://data/weapons/rpg7.tres")


static func rifle_for(team: int) -> WeaponDef:
	return AKM if team == Teams.OPFOR else M16A2


static func launcher_for(team: int) -> WeaponDef:
	return RPG7 if team == Teams.OPFOR else SMAW


## [rifle] for every kit but the Engineer, [rifle, launcher] for the Engineer.
static func loadout(team: int, kit_id: int) -> Array[WeaponDef]:
	var result: Array[WeaponDef] = [rifle_for(team)]
	if kit_id == Kits.ENGINEER:
		result.append(launcher_for(team))
	return result
