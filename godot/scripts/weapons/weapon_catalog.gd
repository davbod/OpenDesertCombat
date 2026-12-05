## WeaponCatalog — which weapons a soldier carries. Phase 1: every kit gets the team's rifle
## and launcher.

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


## [rifle, launcher] for every kit in phase 1.
static func loadout(team: int, _kit_id: int) -> Array[WeaponDef]:
	var result: Array[WeaponDef] = [rifle_for(team), launcher_for(team)]
	return result
