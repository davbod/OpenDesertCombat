## ResupplyTracker — a soldier's flag resupply timer. Stub: the behaviour arrives with the
## resupply workstream. Its parent is the PlayerController, which owns `weapons`.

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


func _physics_process(_delta: float) -> void:
	pass


## 0..1
func get_progress() -> float:
	return clampf(elapsed / duration, 0.0, 1.0) if duration > 0.0 else 0.0


## The CapturePoint being used, or null.
func get_flag() -> Node:
	return null


## Test hook: completes at once through weapons.resupply_to_loadout(). Returns the rounds given.
func resupply_now() -> int:
	var owner_weapons: Variant = get_parent().get("weapons") if get_parent() else null
	var given := 0
	if owner_weapons is WeaponInventory:
		given = (owner_weapons as WeaponInventory).resupply_to_loadout()
	state = RESUPPLIED
	elapsed = duration
	completed.emit()
	return given
