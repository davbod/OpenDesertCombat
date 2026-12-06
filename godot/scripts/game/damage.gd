## Damage — typed weapon hits. Every round, rocket, shell and blast reaches a body through
## Damage.deal() with its kind and the way it travelled, so armour (ArmourProfile on a vehicle's
## `armour`) can decide what gets through. Untyped harm (crashes, a suicide, a crew killed with
## its vehicle) still calls HealthComponent.take_damage() directly, and armour ignores it.
##
## Kinds: SMALL_ARMS rifles and 7.62 mm machine guns; HEAVY 12.7 / 14.5 mm machine guns and
## 20–25 mm cannon; AT anti-armour rockets (SMAW, RPG-7, helicopter rockets, bombs) and AP
## shells; HE high-explosive shells and every blast's splash.

class_name Damage
extends RefCounted

enum Kind { SMALL_ARMS, HEAVY, AT, HE }

const KIND_NAMES: Dictionary = {Kind.SMALL_ARMS: "small arms", Kind.HEAVY: "heavy", Kind.AT: "AT", Kind.HE: "HE"}


## Hits `body` (anything with a HealthComponent below it) for `amount`, a hit of `kind` that
## travelled along `direction` (world space; zero when unknown), credited to `attacker`.
## An armoured body takes what its ArmourProfile allows instead of `amount`, times
## `armour_scale` (a blast's falloff for splash). Returns the damage handed to the
## HealthComponent (0 when there is none, or armour stopped the hit); friendly fire and
## invincibility are still the HealthComponent's call.
static func deal(body: Object, amount: float, attacker: Node3D, kind: int, direction: Vector3 = Vector3.ZERO,
		armour_scale: float = 1.0) -> float:
	if not (body is Node) or not is_instance_valid(body):
		return 0.0
	if (body as Node).has_method("damage_target"):  # An exposed crewman's hitbox (SeatHitbox)
		body = (body as Node).call("damage_target")
		if body == null:
			return 0.0
	var hc :=(body as Node).find_child("HealthComponent", true, false) as HealthComponent
	if hc == null:
		return 0.0
	var dealt := amount
	var armour := armour_of(body)
	if armour:
		var facing := ArmourProfile.facing_of((body as Node3D).global_transform.basis, direction)
		dealt = armour.damage_for(kind, facing, hc.max_health) * armour_scale
	if dealt > 0.0:
		hc.take_damage(dealt, attacker)
	return dealt


## The armour of `body` (its `armour` property), or null for an unarmoured body.
static func armour_of(body: Object) -> ArmourProfile:
	if body is Node3D and "armour" in body:
		return body.get("armour") as ArmourProfile
	return null
