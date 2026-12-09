## SeatHitbox — the exposed part of a soldier manning an open seat (the tank's roof gunner).
## A body on the Players layer that rides on the vehicle; shots and blasts that hit it are
## passed on to the soldier in the seat (Damage.deal asks damage_target()), so the gunner can be
## shot off the roof while the hull's armour stays out of it. Off (no layer, hidden) while the
## seat is empty.

class_name SeatHitbox
extends AnimatableBody3D

const PLAYERS_LAYER: int = 2

var soldier: Node3D = null  ## Who sits in the seat, or null


func _ready() -> void:
	sync_to_physics = false  # Moved by the vehicle it rides on, not by itself
	collision_mask = 0
	set_soldier(null)


## Puts `who` in the seat (null empties it): the hitbox turns on and shows, in their team's colour.
func set_soldier(who: Node3D) -> void:
	soldier = who if who != null and is_instance_valid(who) else null
	collision_layer = PLAYERS_LAYER if soldier != null else 0
	visible = soldier != null
	if soldier != null:
		for child in get_children():
			if child is MeshInstance3D:
				var mat := StandardMaterial3D.new()
				mat.albedo_color = Teams.color_of(Teams.of(soldier)).darkened(0.35)
				(child as MeshInstance3D).material_override = mat


## Where a hit on this box really lands: the soldier in the seat (null when empty).
func damage_target() -> Node:
	return soldier if soldier != null and is_instance_valid(soldier) else null
