## Recoil — how hard each weapon kicks the shooter's view, in one place. A shot calls
## Recoil.kick_view(shooter, degrees): a person's camera tips up by that much and recovers on
## its own (PlayerController.kick_view); bots and anything without a view ignore it.
## On foot the kick also lifts the aim, so a long burst climbs a little. In a vehicle the gun
## aims itself, so the kick is only felt.
##
## The knock-back of a soldier who fires on the move lives in PlayerController
## (recoil_knock_fraction); the tank's slide and rock in TankController._recoil.

class_name Recoil
extends RefCounted

const RIFLE: float = 0.4  ## Degrees per shot
const LAUNCHER: float = 2.5
const TANK_GUN: float = 2.0
const COAX: float = 0.15  ## Tank 7.62 mm
const HEAVY_MG: float = 0.3  ## Tank roof and AAVP7A1 12.7 mm, BTR-60PB 14.5 mm
const HELI_ROCKET: float = 0.5
const HELI_GUN: float = 0.15  ## The attack helicopter's 20 mm chin gun
const JET_GUN: float = 0.12


## Kicks `shooter`'s view up by `degrees` if it has one (a person; bots have none).
static func kick_view(shooter: Object, degrees: float) -> void:
	if shooter is Node and is_instance_valid(shooter) and (shooter as Node).has_method("kick_view"):
		shooter.call("kick_view", degrees)
