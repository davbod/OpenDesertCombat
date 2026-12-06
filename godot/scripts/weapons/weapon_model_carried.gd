## WeaponModelCarried — the weapon a soldier is seen holding (third person). A child of the body
## at chest height: it follows the active weapon and the team, pitches with the soldier's aim and
## vanishes with the body (dead, or seated in a vehicle). The local player's own copy is on render
## layer 2, which the player's camera does not draw, so it never fills their view.
class_name WeaponModelCarried
extends Node3D

const LOCAL_LAYER: int = 1 << 1

var player: PlayerController = null
var model: Node3D = null
var weapon_id: StringName = &""

var _team: int = -1


func attach(p: PlayerController) -> void:
	player = p
	name = "WeaponCarry"
	position = Vector3(0.0, 0.25, 0.0)
	p.add_child(self)
	p.weapons.weapon_switched.connect(_on_switched)
	refresh()


func refresh() -> void:
	var state := player.weapons.current() if player and player.weapons else null
	if state == null:
		_clear()
		return
	var id: StringName = state.def.id
	if model != null and id == weapon_id and player.team == _team:
		return
	_clear()
	weapon_id = id
	_team = player.team
	model = WeaponModel.build(id, _team)
	WeaponModel.apply_visuals(model, 1 if player.is_bot else LOCAL_LAYER)
	model.transform = WeaponModel.carry_rest(id)
	add_child(model)


func _clear() -> void:
	if model:
		remove_child(model)
		model.queue_free()
	model = null
	weapon_id = &""
	_team = -1


func _process(_delta: float) -> void:
	if model == null or not is_visible_in_tree():
		return
	# Aim: the weapon pitches with the camera pivot while it rides on the body
	if player.camera_pivot.get_parent() == player:
		rotation.x = player.camera_pivot.rotation.x


func muzzle_position() -> Vector3:
	var muzzle := WeaponModel.muzzle_of(model)
	if muzzle == null or not is_inside_tree():
		return Vector3.INF
	return muzzle.global_position


func _on_switched(_slot: int) -> void:
	refresh()
