## A bot's brain: decides what its PlayerController does each physics tick by filling
## `body.controls`. This is the stub (it does nothing yet); hunting and aiming come next.

class_name BotBrain
extends Node

var body: PlayerController


## Called by the body's _physics_process while the bot is alive.
func think(_delta: float) -> void:
	pass


## Called by the body when it spawns or despawns: forget the target and any state of the last life.
func reset() -> void:
	pass
