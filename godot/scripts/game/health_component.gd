## HealthComponent — Reusable health/damage node.
## Attach as a child of any actor (Player, vehicle) to give it health.
## Emit signals for HUD, respawn systems, and scoring.
## Whether a teammate's hit applies is the match's call (MatchManager.allows_damage()); with
## no match in the tree, teammate hits are ignored.

extends Node
class_name HealthComponent

@export var max_health: float = 100.0
@export var is_invincible: bool = false

signal damaged(amount: float, attacker: Node3D)
signal healed(amount: float)
signal died(attacker: Node3D)
signal health_changed(current: float, maximum: float)

var current_health: float = 0.0
var _is_dead: bool = false
var _match: MatchManager = null  ## Looked up lazily; re-checked so a freed match is never used


func _ready() -> void:
	current_health = max_health


func take_damage(amount: float, attacker: Node3D = null) -> void:
	if _is_dead or is_invincible or amount <= 0.0:
		return
	if not _allows_damage(attacker, get_parent()):
		return
	current_health = clampf(current_health - amount, 0.0, max_health)
	emit_signal("damaged", amount, attacker)
	emit_signal("health_changed", current_health, max_health)
	if current_health <= 0.0:
		_on_death(attacker)


func heal(amount: float) -> void:
	if _is_dead or amount <= 0.0:
		return
	current_health = clampf(current_health + amount, 0.0, max_health)
	emit_signal("healed", amount)
	emit_signal("health_changed", current_health, max_health)


func reset() -> void:
	_is_dead = false
	current_health = max_health
	emit_signal("health_changed", current_health, max_health)


func is_dead() -> bool:
	return _is_dead


func get_health_ratio() -> float:
	return current_health / max_health if max_health > 0.0 else 0.0


func _allows_damage(attacker: Object, victim: Object) -> bool:
	var match_manager := _get_match()
	if match_manager:
		return match_manager.allows_damage(attacker, victim)
	return not Teams.is_friendly_fire(attacker, victim)


func _get_match() -> MatchManager:
	if not is_instance_valid(_match) or not _match.is_inside_tree():
		_match = null
		if is_inside_tree():
			_match = get_tree().get_first_node_in_group(MatchManager.GROUP) as MatchManager
	return _match


func _on_death(attacker: Node3D) -> void:
	_is_dead = true
	emit_signal("died", attacker)
