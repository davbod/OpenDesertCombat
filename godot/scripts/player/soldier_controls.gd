## What a soldier is told to do this tick: held state, accumulated look and one-shot edges.
## The local player's input fills it from the Input map, a bot's brain fills it from its own
## decisions, and PlayerController acts on it through one path either way.

class_name SoldierControls
extends RefCounted

## Held (level) state, overwritten every tick by the filler
var move: Vector2 = Vector2.ZERO  ## x = strafe right, y = backward (forward is negative), like Input.get_vector(left, right, forward, backward)
var sprint: bool = false
var crouch: bool = false
var fire: bool = false
## Accumulated look in radians: x = yaw delta (right is positive), y = pitch delta (down is positive)
var look: Vector2 = Vector2.ZERO
## Edge flags, set by the filler and cleared once acted on
var jump_pressed: bool = false
var interact_pressed: bool = false
var reload_pressed: bool = false
var chase_toggle_pressed: bool = false
var fire_mode_pressed: bool = false
var weapon_slot: int = 0  ## 0 = none, 1 = weapon_1, 2 = weapon_2
var seat_key: int = 0  ## 0 = none, 1..6 = seat_1..seat_6 (a vehicle seat, counted from 1)


func add_look(yaw: float, pitch: float) -> void:
	look += Vector2(yaw, pitch)


## Returns the accumulated look and zeroes it.
func consume_look() -> Vector2:
	var out := look
	look = Vector2.ZERO
	return out


## Clears the one-shot flags (not the held state or the look).
func clear_edges() -> void:
	jump_pressed = false
	interact_pressed = false
	reload_pressed = false
	chase_toggle_pressed = false
	fire_mode_pressed = false
	weapon_slot = 0
	seat_key = 0


## Clears everything: input switched off, or the soldier left the world.
func clear_all() -> void:
	move = Vector2.ZERO
	sprint = false
	crouch = false
	fire = false
	look = Vector2.ZERO
	clear_edges()
