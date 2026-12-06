## WeaponModelView — the first-person viewmodel of the local player. A child of the player's
## camera: it shows the active weapon at the lower right, kicks back on a shot, lowers and raises
## through a reload (over the reload time) and rises on a switch. It is hidden when the soldier
## is dead, seated in a vehicle, not looking through this camera (spectating) or has no weapon.
## No collision and no shadows. The muzzle marker feeds the tracer start; a two-frame flash
## sits on it (off in headless runs).
class_name WeaponModelView
extends Node3D

const KICK_BACK: float = 0.05  ## Metres the weapon slides toward the camera at full kick
const KICK_PITCH_DEG: float = 3.0
const KICK_DECAY: float = 14.0  ## Per second, exponential
const RAISE_TIME: float = 0.3
const RAISE_DROP: float = 0.25  ## Metres below the rest pose at the start of a raise
const RELOAD_DIP: float = 0.22
const RELOAD_TILT_DEG: float = 30.0
const RELOAD_EDGE: float = 0.25  ## Fraction of the reload spent lowering, and again raising
const FLASH_FRAMES: int = 2

## A flash is drawn only with a display; a suite turns it on to check it and restores it.
static var flash_enabled: bool = DisplayServer.get_name() != "headless"

var player: PlayerController = null
var model: Node3D = null
var weapon_id: StringName = &""
var kick: float = 0.0  ## 1 on a shot, decaying to 0
var raise_left: float = 0.0
var reload_total: float = 0.0
var reload_left: float = 0.0
var flash_frames: int = 0

var _rest: Transform3D = Transform3D.IDENTITY
var _team: int = -1
var _flash: MeshInstance3D = null


## Parents itself to the player's camera and follows the player's inventory.
func attach(p: PlayerController) -> void:
	player = p
	name = "Viewmodel"
	p.camera.add_child(self)
	p.weapons.weapon_switched.connect(_on_switched)
	p.weapons.fired.connect(_on_fired)
	p.weapons.reload_started.connect(_on_reload_started)
	p.weapons.reload_cancelled.connect(_on_reload_end)
	p.weapons.reload_finished.connect(_on_reload_end)
	refresh()


## Rebuilds the model when the weapon or the team changed; a no-op otherwise.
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
	WeaponModel.apply_visuals(model, 1)
	add_child(model)
	_rest = WeaponModel.view_rest(id)
	var muzzle := WeaponModel.muzzle_of(model)
	if muzzle:
		_flash = _make_flash()
		muzzle.add_child(_flash)
	transform = _rest


func _clear() -> void:
	if model:
		remove_child(model)
		model.queue_free()
	model = null
	_flash = null
	weapon_id = &""
	_team = -1
	flash_frames = 0


func _process(delta: float) -> void:
	advance(delta)
	visible = should_show()


## Steps the animation. Public so a suite can drive it by exact amounts.
func advance(delta: float) -> void:
	raise_left = maxf(raise_left - delta, 0.0)
	reload_left = maxf(reload_left - delta, 0.0)
	kick *= exp(-KICK_DECAY * delta)
	if kick < 0.001:
		kick = 0.0
	if flash_frames > 0:
		flash_frames -= 1
		if flash_frames == 0 and _flash:
			_flash.visible = false
	if model:
		transform = pose()


## The viewmodel's transform now: the rest pose with the kick, raise and reload offsets on top.
func pose() -> Transform3D:
	var drop := 0.0
	var pitch := deg_to_rad(KICK_PITCH_DEG) * kick
	var roll := 0.0
	if raise_left > 0.0:
		var f := raise_left / RAISE_TIME
		drop += RAISE_DROP * f * f
	if reload_total > 0.0 and reload_left > 0.0:
		var w := reload_weight(1.0 - reload_left / reload_total)
		drop += RELOAD_DIP * w
		pitch -= deg_to_rad(RELOAD_TILT_DEG) * w * 0.5
		roll += deg_to_rad(RELOAD_TILT_DEG) * w * 0.5
	var offset := Transform3D(Basis.from_euler(Vector3(pitch, 0.0, roll)), Vector3(0.0, -drop, KICK_BACK * kick))
	return offset * _rest


## 0 at the start and end of a reload, 1 in the middle: lower, hold, raise.
static func reload_weight(progress: float) -> float:
	var p := clampf(progress, 0.0, 1.0)
	if p < RELOAD_EDGE:
		return smoothstep(0.0, RELOAD_EDGE, p)
	if p > 1.0 - RELOAD_EDGE:
		return 1.0 - smoothstep(1.0 - RELOAD_EDGE, 1.0, p)
	return 1.0


func should_show() -> bool:
	if player == null or model == null or not is_instance_valid(player):
		return false
	if not player.is_alive() or player.is_in_vehicle or not player.camera.current:
		return false
	return player.weapons.current() != null


## The muzzle in world space, or Vector3.INF when the viewmodel is not showing.
func muzzle_position() -> Vector3:
	var muzzle := WeaponModel.muzzle_of(model)
	if muzzle == null or not visible or not is_inside_tree():
		return Vector3.INF
	return muzzle.global_position


func flash_visible() -> bool:
	return _flash != null and _flash.visible


func _on_switched(_slot: int) -> void:
	refresh()
	raise_left = RAISE_TIME
	reload_left = 0.0
	reload_total = 0.0
	kick = 0.0
	if model:
		transform = pose()


func _on_fired(slot: int) -> void:
	kick = 1.0 if slot == 0 else 1.6
	var state: WeaponState = player.weapons.states[slot] if slot < player.weapons.states.size() else null
	if state and state.def.kind == WeaponDef.Kind.HITSCAN and _flash and flash_enabled:
		_flash.visible = true
		flash_frames = FLASH_FRAMES


func _on_reload_started(_slot: int, time: float) -> void:
	reload_total = time
	reload_left = time


func _on_reload_end(_slot: int) -> void:
	reload_total = 0.0
	reload_left = 0.0


func _make_flash() -> MeshInstance3D:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.18, 0.18)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(1.0, 0.8, 0.4, 0.9)
	quad.material = mat
	var mi := MeshInstance3D.new()
	mi.name = "Flash"
	mi.mesh = quad
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visible = false
	return mi
