## First-Person Player Controller
## CharacterBody3D-based FPS controller with vehicle enter/exit, health and kits.
## It wires no menus and never touches the mouse mode: GameUI opens the deploy screen, asks
## MatchManager to spawn the soldier and sets `input_enabled` while a screen is up.

extends CharacterBody3D
class_name PlayerController

const SEAT_KEYS: int = 6  ## Input actions seat_1..seat_6 (keys 1–6) pick a vehicle seat

## --- Movement ---
@export var walk_speed: float = 5.0
@export var sprint_speed: float = 8.5
@export var crouch_speed: float = 2.5
@export var jump_velocity: float = 4.5
@export var mouse_sensitivity: float = 0.002
## Firing while moving knocks the soldier back along the aim at this × walking speed per shot
## (decaying in KNOCK_TIME); standing still, shots don't move them.
@export var recoil_knock_fraction: float = 0.8
const KNOCK_TIME: float = 0.1  ## s, time constant of the knock-back
const VIEW_KICK_TIME: float = 0.09  ## s, time constant of the view kick's recovery
const VIEW_KICK_MAX_DEG: float = 8.0

## --- Camera ---
@export var camera_pitch_min: float = -89.0
@export var camera_pitch_max: float = 89.0

## --- State ---
var is_in_vehicle: bool = false
var current_vehicle: Node3D = null
var current_seat: int = -1
var use_chase_camera: bool = false
var hud: GameHUD = null
var weapons: WeaponInventory = null  ## Ammo, rate of fire and reloads; its `fired` signal makes the shot
var resupply: ResupplyTracker = null  ## Flag resupply timer
var rocket_scene: PackedScene = preload("res://scenes/weapons/rocket_projectile.tscn")

## --- Team & Kit ---
@export_enum("Neutral", "USMC", "OPFOR") var team: int = Teams.USMC
var active_kit_id: int = 0  # 0=Assault, 1=Engineer, 2=Medic, 3=Sniper
var speed_multiplier: float = 1.0  ## From the kit
var participant: Participant = null  ## This soldier's entry in the MatchManager registry
@export var is_bot: bool = false  ## Driven by a BotBrain instead of the Input map; set before the node enters the tree
var display_name: String = "Player"  ## Shown on the scoreboard; set before the node enters the tree
var controls: SoldierControls = SoldierControls.new()  ## What this soldier is told to do; filled by local input or the brain
var input_enabled: bool = true  ## Look, move, jump, fire and interact; GameUI turns it off while a screen is up
var _is_dead: bool = false
var _step_distance: float = 0.0  ## Metres walked since the last footstep sound
var _knock: Vector3 = Vector3.ZERO  ## Knock-back velocity from shots fired on the move (flat)
var _view_kick: float = 0.0  ## Radians the camera is tipped up by recoil, recovering
var _kick_on_camera: bool = false  ## The camera still carries a kick to take off

## --- Nodes ---
@onready var camera_pivot: Node3D = $CameraPivot
@onready var camera: Camera3D = $CameraPivot/Camera3D
@onready var interaction_ray: RayCast3D = $CameraPivot/InteractionRay
@onready var collision_shape: CollisionShape3D = $PlayerCollision
@onready var health_component: HealthComponent = $HealthComponent

var gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _match: MatchManager = null
var _team_material: StandardMaterial3D = null
var _brain: BotBrain = null
var view_model: WeaponModelView = null  ## First-person weapon on the camera (humans only)
var carried_model: WeaponModelCarried = null  ## The weapon others see this soldier holding
var body_model: SoldierModel = null  ## The uniform and class gear others see (hidden for the local player)
var _body_model_key: String = ""
var crew_of: RefCounted = null  ## The BotCrew this bot crews a vehicle for; its squad leaves it out meanwhile
var suppression: Suppression = null  ## How pinned down this soldier is; bots read it; for the local human the HUD vignette shows it

## Every rifle shot, human or bot: where the muzzle ray started, where it ended, and what it hit (or null).
signal rifle_shot(from: Vector3, to: Vector3, collider: Object)


func _ready() -> void:
	weapons = WeaponInventory.new()
	weapons.name = "Weapons"
	add_child(weapons)
	weapons.fired.connect(_on_weapon_fired)
	weapons.dry_fired.connect(_on_weapon_dry_fired)
	weapons.reload_started.connect(_on_weapon_reload_started)
	weapons.held_trigger_repeats = is_bot
	# The weapon models listen for the switch that setup() announces, so they come first
	carried_model = WeaponModelCarried.new()
	carried_model.attach(self)
	if not is_bot:
		view_model = WeaponModelView.new()
		view_model.attach(self)
		camera.set_cull_mask_value(2, false)  # Layer 2 holds this body's own carried weapon
	weapons.setup(get_loadout())
	resupply = ResupplyTracker.new()
	resupply.name = "Resupply"
	add_child(resupply)
	suppression = Suppression.new()
	suppression.name = "Suppression"
	add_child(suppression)
	suppression.attach(self)

	if not is_bot:
		hud = get_tree().root.find_child("GameHUD", true, false) as GameHUD
	_match = get_tree().root.find_child("MatchManager", true, false) as MatchManager
	if _match:
		participant = _match.register(self, display_name, team, not is_bot)
		participant.is_bot = is_bot

	if health_component:
		health_component.died.connect(_on_player_died)
		health_component.damaged.connect(_on_damaged_sound)
		health_component.health_changed.connect(_on_health_changed)

	if hud:
		hud.set_local_player(self)
	_apply_team_visuals()
	_apply_body_model()

	if is_bot:
		# A bot never owns the view or the HUD, and takes no view settings
		camera.clear_current()
		_brain = BotBrain.new()
		_brain.name = "BotBrain"
		_brain.body = self
		add_child(_brain)
		_brain.set_physics_process(false)  # The body calls think() itself, ahead of the common path
		# The director owns a bot's first spawn unless the match deploys everyone on join
		if _match and not _match.settings.deploy_on_join:
			despawn()
		return

	camera.make_current()
	var user_settings := UserSettings.get_instance()
	if user_settings and not user_settings.changed.is_connected(_apply_view_settings):
		user_settings.changed.connect(_apply_view_settings)
	_apply_view_settings()


## --- View settings ---

## Applies the player's field of view to the camera. The same Camera3D is reparented into
## vehicles, so the FOV carries over with no vehicle code. Aim-down-sights zoom (later)
## should scale this value rather than replace it.
func _apply_view_settings() -> void:
	var user_settings := UserSettings.get_instance()
	if user_settings and camera:
		camera.fov = user_settings.fov


## --- Team ---

func is_alive() -> bool:
	return not _is_dead


## The body that represents this soldier in the world: their vehicle while seated, else themselves.
func get_presence_body() -> Node3D:
	return current_vehicle if is_in_vehicle and current_vehicle else self


func set_team(new_team: int) -> void:
	team = new_team
	_apply_team_visuals()
	if carried_model:
		carried_model.refresh()
	if view_model:
		view_model.refresh()


## The body others see: the team's uniform with the class's gear. Rebuilt only when the team or
## the kit changed. The local player's own body is never drawn in their view (the camera sits
## in the head), so theirs stays hidden; the old capsule is hidden for everyone.
func _apply_body_model() -> void:
	var key := "%d:%d" % [team, active_kit_id]
	if body_model != null and is_instance_valid(body_model) and key == _body_model_key:
		return
	if body_model != null and is_instance_valid(body_model):
		remove_child(body_model)
		body_model.queue_free()
	_body_model_key = key
	body_model = SoldierModel.build(active_kit_id, team)
	add_child(body_model)
	body_model.attach(self)
	body_model.visible = is_bot
	var capsule := get_node_or_null("PlayerMesh") as MeshInstance3D
	if capsule:
		capsule.visible = false


func _apply_team_visuals() -> void:
	var mesh := get_node_or_null("PlayerMesh") as MeshInstance3D
	if not mesh:
		return
	if not _team_material:
		_team_material = StandardMaterial3D.new()
		_team_material.roughness = 0.85
		mesh.material_override = _team_material
	# Desert tan uniform with a strong team tint, so sides read at a glance
	_team_material.albedo_color = Color(0.68, 0.6, 0.44).lerp(Teams.color_of(team), 0.55)


## Without a MatchManager (e.g. a bare test scene): any spawn point our team holds.
func _get_fallback_spawn() -> SpawnPoint:
	for node in get_tree().get_nodes_in_group(SpawnPoint.GROUP):
		var spawn := node as SpawnPoint
		if spawn and spawn.get_team() == team:
			return spawn
	return null


func _unhandled_input(event: InputEvent) -> void:
	if is_bot or _is_dead or not input_enabled:
		return

	# Mouse look (only when on foot): the user's sensitivity multiplier and invert-Y on top of
	# the tuned mouse_sensitivity
	if event is InputEventMouseMotion and not is_in_vehicle:
		var relative := (event as InputEventMouseMotion).relative
		var user_settings := UserSettings.get_instance()
		var d: Vector2 = user_settings.look_delta(relative) if user_settings else relative
		controls.add_look(d.x * mouse_sensitivity, d.y * mouse_sensitivity)

	if event.is_action_pressed("interact"):
		controls.interact_pressed = true

	# Toggle 1st-person / 3rd-person camera in vehicle (V key)
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_V:
		controls.chase_toggle_pressed = true

	# Weapon switch (1 = rifle, 2 = launcher) and reload
	if event.is_action_pressed("weapon_1"):
		controls.weapon_slot = 1
	elif event.is_action_pressed("weapon_2"):
		controls.weapon_slot = 2
	elif event.is_action_pressed("reload"):
		controls.reload_pressed = true
	elif event.is_action_pressed("fire_mode"):
		controls.fire_mode_pressed = true

	# Seat keys (1–6, shared with the weapon keys: seats count only aboard a vehicle)
	for i in range(SEAT_KEYS):
		if event.is_action_pressed("seat_%d" % (i + 1)):
			controls.seat_key = i + 1

	# Act at once, so an event takes effect without waiting for the next physics tick
	_apply_look()
	_consume_edges()


## Local input that is polled, not event-driven (humans only). With input off, nothing is read.
func _poll_local_input() -> void:
	if not input_enabled:
		controls.clear_all()
		return
	controls.move = Input.get_vector("move_left", "move_right", "move_forward", "move_backward")
	controls.sprint = Input.is_action_pressed("sprint")
	controls.crouch = Input.is_action_pressed("crouch")
	controls.fire = Input.is_action_pressed("fire")
	controls.jump_pressed = Input.is_action_just_pressed("jump")


## Turns the accumulated look into yaw on the body and pitch on the camera pivot. Look is
## discarded while seated: vehicles read their own input.
func _apply_look() -> void:
	var delta_look := controls.consume_look()
	if is_in_vehicle or delta_look == Vector2.ZERO:
		return
	rotate_y(-delta_look.x)
	camera_pivot.rotate_x(-delta_look.y)
	camera_pivot.rotation.x = clampf(
		camera_pivot.rotation.x,
		deg_to_rad(camera_pitch_min),
		deg_to_rad(camera_pitch_max)
	)


## Acts once on the one-shot flags (jump is handled with the movement) and clears them.
func _consume_edges() -> void:
	var interact := controls.interact_pressed
	var chase := controls.chase_toggle_pressed
	var slot := controls.weapon_slot
	var reload := controls.reload_pressed
	var fire_mode := controls.fire_mode_pressed
	var seat_key := controls.seat_key
	controls.interact_pressed = false
	controls.chase_toggle_pressed = false
	controls.weapon_slot = 0
	controls.reload_pressed = false
	controls.fire_mode_pressed = false
	controls.seat_key = 0

	if interact:
		if is_in_vehicle:
			_exit_vehicle()
		else:
			_try_enter_vehicle()
	elif seat_key > 0 and is_in_vehicle:
		change_seat(seat_key - 1)
	if chase and is_in_vehicle:
		use_chase_camera = not use_chase_camera
		_apply_vehicle_camera_offset()
	if not is_in_vehicle:
		if slot == 1:
			_play_switch_sound(weapons.switch_to(0))
		elif slot == 2:
			_play_switch_sound(weapons.switch_to(1))  # False, and no sound, if the kit has no launcher
		elif reload:
			weapons.request_reload()
		elif fire_mode:
			weapons.cycle_fire_mode()


func _physics_process(delta: float) -> void:
	if not _is_dead:
		suppression.tick(delta)
	var round_over := _match != null and _match.round_over
	if is_in_vehicle or _is_dead or (is_bot and round_over):
		if is_bot:
			controls.clear_all()
		weapons.cancel_burst()  # A burst started before boarding, dying or the round end stops here
		weapons.tick(delta, false)  # Timers keep running; nothing fires
		return

	if is_bot:
		_brain.think(delta)
	else:
		_poll_local_input()
	_apply_look()
	_consume_edges()

	# Check interactable vehicle prompt
	if hud and interaction_ray:
		var target_vehicle := _get_targeted_vehicle()
		if target_vehicle:
			hud.set_interact_prompt("[E] Enter %s" % target_vehicle.vehicle_name)
		else:
			hud.set_interact_prompt("")

	# Gravity (also while input is off)
	if not is_on_floor():
		velocity.y -= gravity * delta

	if controls.jump_pressed and is_on_floor():
		velocity.y = jump_velocity
	controls.jump_pressed = false

	var speed := walk_speed
	if controls.sprint:
		speed = sprint_speed
	elif controls.crouch:
		speed = crouch_speed
	speed *= speed_multiplier

	var direction := (transform.basis * Vector3(controls.move.x, 0, controls.move.y)).normalized()

	if direction:
		velocity.x = direction.x * speed
		velocity.z = direction.z * speed
	else:
		velocity.x = move_toward(velocity.x, 0.0, speed)
		velocity.z = move_toward(velocity.z, 0.0, speed)
	if _knock != Vector3.ZERO:
		velocity.x += _knock.x
		velocity.z += _knock.z
		_knock *= exp(-delta / KNOCK_TIME)
		if _knock.length() < 0.05:
			_knock = Vector3.ZERO

	move_and_slide()
	_update_footsteps(delta)

	weapons.tick(delta, input_enabled and controls.fire)


func _process(delta: float) -> void:
	_recover_view_kick(delta)
	if _is_dead:
		return

	if is_in_vehicle and current_vehicle and hud:
		var v_name: String = current_vehicle.vehicle_name if "vehicle_name" in current_vehicle else "Vehicle"
		var alt: float = current_vehicle.altitude_agl if "altitude_agl" in current_vehicle else 0.0
		var spd: float = current_vehicle.linear_velocity.length() if current_vehicle is RigidBody3D else 0.0
		var status: String = current_vehicle.call("get_hud_status") if current_vehicle.has_method("get_hud_status") else ""
		if current_vehicle.has_method("change_seat") and "seat_count" in current_vehicle:
			status += "   ·   keys 1–%d: seat" % mini(current_vehicle.get("seat_count") as int, SEAT_KEYS)
		hud.update_vehicle_hud(v_name, alt, spd, status)


## The loadout for the current team and kit.
func get_loadout() -> Array[WeaponDef]:
	return WeaponCatalog.loadout(team, active_kit_id)


func _on_weapon_fired(slot: int) -> void:
	var forward := -camera.global_transform.basis.z
	if slot == 0:
		_fire_rifle()
	else:
		_fire_rpg()
	_knock_back(forward)
	Recoil.kick_view(self, Recoil.RIFLE if slot == 0 else Recoil.LAUNCHER)


## ---- Recoil --------------------------------------------------------------

## A shot fired on the move knocks the soldier back along the aim (flat) at
## recoil_knock_fraction × their walking speed; standing still it doesn't move them.
func _knock_back(forward: Vector3) -> void:
	if is_in_vehicle or controls.move.length_squared() < 0.01:
		return
	var back := Vector3(-forward.x, 0.0, -forward.z)
	if back.length_squared() < 1e-6:
		return
	_knock = back.normalized() * walk_speed * speed_multiplier * recoil_knock_fraction


## The knock-back velocity still acting (flat, m/s).
func get_knock() -> Vector3:
	return _knock


## Tips the view up by `degrees` (a person only: bots aim their own way); it recovers on its own.
## On foot the rifle aims along the camera, so the next shot of a burst goes a little higher.
func kick_view(degrees: float) -> void:
	if is_bot or _is_dead:
		return
	_view_kick = minf(_view_kick + deg_to_rad(degrees), deg_to_rad(VIEW_KICK_MAX_DEG))


## How far the view is tipped up by recoil right now, radians.
func get_view_kick() -> float:
	return _view_kick


func _recover_view_kick(delta: float) -> void:
	if _view_kick > 0.0:
		_view_kick *= exp(-delta / VIEW_KICK_TIME)
		if _view_kick < 1e-4 or _is_dead:
			_view_kick = 0.0
	# The camera is only touched while a kick is on (and once more to level it after), so
	# nothing else that turns the camera is overridden
	if camera and (_view_kick > 0.0 or _kick_on_camera):
		camera.rotation.x = _view_kick
		_kick_on_camera = _view_kick > 0.0


## The rifle's shot effect only: ammo and rate are the inventory's business.
func _fire_rifle() -> void:
	var space_state := get_world_3d().direct_space_state
	var origin := camera.global_position
	var forward := -camera.global_transform.basis.z
	var rifle: WeaponDef = weapons.states[0].def if weapons and not weapons.states.is_empty() else null
	var reach: float = rifle.range_m if rifle else 300.0
	var damage: float = rifle.ammo.infantry_damage if rifle and rifle.ammo else 25.0
	var query := PhysicsRayQueryParameters3D.create(origin, origin + forward * reach, 7)  # World + Players + Vehicles
	query.exclude = [get_rid()]
	var result := space_state.intersect_ray(query)
	var end: Vector3 = result.position if result else origin + forward * reach
	Sfx.play_3d(self, GameplayAudio.rifle_id(team), origin + forward * GameplayAudio.MUZZLE_OFFSET)
	var collider: Object = result.get("collider") if result else null
	if result:
		# The rifle's damage to whatever it hit: small arms, so armour stops it
		var body: Object = result.get("collider")
		Damage.deal(body, damage, self, Damage.Kind.SMALL_ARMS, forward)

		GameplayAudio.play_impact(self, result.position, body)
		FxPool.impact(self, result.position, result.normal, body)

		# Spark VFX
		var spark := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3.ONE * 0.18
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(1.0, 0.85, 0.3)
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.7, 0.2)
		box.material = mat
		spark.mesh = box
		var scene_root: Node = get_tree().current_scene if get_tree().current_scene else get_tree().root
		scene_root.add_child(spark)
		spark.global_position = result.position
		get_tree().create_timer(0.18, false).timeout.connect(spark.queue_free)
	var muzzle := view_model.muzzle_position() if view_model else Vector3.INF
	TracerPool.emit(self, camera.global_transform, end, team, muzzle)
	Suppression.report_shot(self, origin, end, collider)
	rifle_shot.emit(origin, end, collider)


func _fire_rpg() -> void:
	var rocket := rocket_scene.instantiate() as RocketProjectile
	var scene_root: Node = get_tree().current_scene if get_tree().current_scene else get_tree().root
	scene_root.add_child(rocket)
	var forward := -camera.global_transform.basis.z
	rocket.global_position = camera.global_position + forward * 1.4
	rocket.launch(forward, velocity, self)
	Sfx.play_3d(self, GameplayAudio.launcher_id(team), rocket.global_position)


func _get_targeted_vehicle() -> Node3D:
	if not interaction_ray:
		return null
	interaction_ray.force_raycast_update()
	if interaction_ray.is_colliding():
		var node: Node = interaction_ray.get_collider()
		while node:
			if node.has_method("enter_vehicle"):
				# A vehicle with seats says whether this soldier may board (team, free seat)
				if node.has_method("can_enter") and not node.call("can_enter", self):
					return null
				return node as Node3D
			node = node.get_parent()
	return null


func _try_enter_vehicle() -> void:
	var vehicle := _get_targeted_vehicle()
	if vehicle:
		_enter_vehicle(vehicle)


## Boards `vehicle` (the first free seat, or `wanted_seat` when given and the vehicle has seats
## to choose from). False when it refuses: wrong team, or the seat or every seat taken.
func _enter_vehicle(vehicle: Node3D, wanted_seat: int = -1) -> bool:
	var seat: int = -1
	if wanted_seat >= 0 and vehicle.has_method("occupy"):
		seat = wanted_seat if vehicle.call("occupy", self, wanted_seat) else -1
	else:
		seat = vehicle.enter_vehicle(self)
	if seat < 0:
		return false
	is_in_vehicle = true
	current_vehicle = vehicle
	current_seat = seat
	use_chase_camera = true

	visible = false
	if collision_shape:
		collision_shape.disabled = true

	_apply_vehicle_camera_offset()

	# If the vehicle is destroyed while we're inside, we go down with it
	var vehicle_hc := _find_health_component(vehicle)
	if vehicle_hc and not vehicle_hc.died.is_connected(_on_vehicle_destroyed):
		vehicle_hc.died.connect(_on_vehicle_destroyed)

	if hud:
		hud.set_interact_prompt("")
	return true


## Moves to `seat` (counted from 0) of the vehicle this soldier is in, when it has seats to
## choose from and that one is free; the camera follows to the new seat. False otherwise.
func change_seat(seat: int) -> bool:
	if not is_in_vehicle or current_vehicle == null or not current_vehicle.has_method("change_seat"):
		return false
	if not current_vehicle.call("change_seat", self, seat):
		return false
	current_seat = seat
	_apply_vehicle_camera_offset()
	return true


## Bot hook (BotTransport): boards `vehicle` in `seat` (-1: the first free one) without the
## interaction ray. False when refused. A bot seated in a vehicle is moved by the vehicle:
## its brain does not run, and whoever drives keeps the body at the vehicle's position.
func board_vehicle(vehicle: Node3D, seat: int = -1) -> bool:
	if _is_dead or is_in_vehicle or vehicle == null or not is_instance_valid(vehicle):
		return false
	return _enter_vehicle(vehicle, seat)


## Bot hook: leaves the vehicle and stands at `spot` (the body's origin), facing `yaw`
## (radians, as rotation.y). A no-op when not seated.
func dismount_to(spot: Vector3, yaw: float) -> void:
	if not is_in_vehicle:
		return
	_exit_vehicle()
	global_position = spot
	rotation = Vector3(0.0, yaw, 0.0)
	velocity = Vector3.ZERO
	_knock = Vector3.ZERO


## Moves the camera onto the vehicle for the current view (chase or seat) and places it.
## A vehicle can offer a mount per view with get_camera_mount(chase) (the tank's turret, so the
## view turns with the gun); otherwise the camera rides on the vehicle body. The offsets are in
## the vehicle's frame: a mount's frame matches it while the turret is centred.
func _apply_vehicle_camera_offset() -> void:
	if not current_vehicle or is_bot:
		return  # A bot owns no view: its camera stays on the body
	var mount: Node3D = current_vehicle
	if current_vehicle.has_method("get_seat_camera_mount"):
		# Seats that ride a turret (the APC's gunner); null: the camera rides on the hull
		var seat_mount := current_vehicle.call("get_seat_camera_mount", current_seat, use_chase_camera) as Node3D
		if seat_mount:
			mount = seat_mount
	elif current_vehicle.has_method("get_camera_mount"):
		var offered := current_vehicle.call("get_camera_mount", use_chase_camera) as Node3D
		if offered:
			mount = offered
	if camera_pivot.get_parent() != mount:
		camera_pivot.get_parent().remove_child(camera_pivot)
		mount.add_child(camera_pivot)
	if use_chase_camera and "chase_camera_offset" in current_vehicle:
		camera_pivot.position = current_vehicle.chase_camera_offset
		camera_pivot.rotation = Vector3(deg_to_rad(-10.0), 0.0, 0.0)
	else:
		var seat_pos: Vector3 = Vector3.ZERO
		if current_seat >= 0 and current_seat < current_vehicle.seat_positions.size():
			seat_pos = current_vehicle.seat_positions[current_seat]
		camera_pivot.position = seat_pos
		camera_pivot.rotation = Vector3.ZERO
	RenderBudget.apply_view(camera, RenderBudget.is_aircraft(current_vehicle))


func _exit_vehicle() -> void:
	if not current_vehicle:
		return

	var vehicle_hc := _find_health_component(current_vehicle)
	if vehicle_hc and vehicle_hc.died.is_connected(_on_vehicle_destroyed):
		vehicle_hc.died.disconnect(_on_vehicle_destroyed)

	camera_pivot.get_parent().remove_child(camera_pivot)
	add_child(camera_pivot)
	camera_pivot.position = Vector3(0, 0.6, 0)
	camera_pivot.rotation = Vector3.ZERO
	RenderBudget.apply_view(camera, false)

	# Place player safely beside vehicle
	var side_offset: Vector3 = current_vehicle.global_transform.basis.x * 3.5
	side_offset.y = 0.0
	global_position = current_vehicle.global_position + side_offset + Vector3.UP * 1.5
	velocity = Vector3.ZERO
	_knock = Vector3.ZERO

	current_vehicle.exit_vehicle(self)
	current_vehicle = null
	current_seat = -1
	is_in_vehicle = false
	visible = true
	if collision_shape:
		collision_shape.disabled = false

	if hud:
		hud.hide_vehicle_hud()


## --- Health / Death / Respawn ---

func get_brain() -> BotBrain:
	return _brain


func _find_health_component(node: Node) -> HealthComponent:
	return node.find_child("HealthComponent", true, false) as HealthComponent if node else null


func _on_vehicle_destroyed(attacker: Node3D) -> void:
	_exit_vehicle()
	if health_component:
		health_component.take_damage(health_component.current_health, attacker)

func _on_player_died(_attacker: Node3D) -> void:
	if is_bot:
		Sfx.play_3d(self, Sfx.SOLDIER_DEATH, _sound_position())
	else:
		Sfx.play_2d(self, Sfx.SOLDIER_DEATH)
	weapons.cancel_reload()
	_take_out_of_world()
	# MatchManager listens to the same signal: it records the death, tickets and score, and
	# GameUI opens the deploy screen.
	if _match and participant:
		return
	# Fallback without a match: respawn at a spawn our team holds after 5 s
	await get_tree().create_timer(5.0, false).timeout
	var spawn := _get_fallback_spawn()
	var xform := spawn.get_spawn_transform() if spawn else Transform3D(Basis(), Vector3(0.0, 2.0, 14.0))
	spawn_at(xform, team, active_kit_id)


## Takes the soldier out of the world without a death (joining on the deploy screen).
## spawn_at() puts them back.
func despawn() -> void:
	_take_out_of_world()


func _take_out_of_world() -> void:
	controls.clear_all()
	suppression.reset()
	if _brain:
		_brain.reset()
	if is_in_vehicle:
		_exit_vehicle()
	_is_dead = true
	visible = false
	if collision_shape:
		collision_shape.disabled = true
	velocity = Vector3.ZERO
	_knock = Vector3.ZERO


## Puts this soldier back in the world. Called by MatchManager once a spawn is approved.
func spawn_at(xform: Transform3D, new_team: int, kit_id: int) -> void:
	set_team(new_team)
	active_kit_id = kit_id
	_apply_body_model()
	var kit := Kits.get_kit(kit_id)
	speed_multiplier = kit.get("speed", 1.0) as float
	if health_component:
		health_component.max_health = kit.get("health", 100.0) as float
		health_component.reset()
	if weapons:
		weapons.setup(get_loadout())
	_is_dead = false
	visible = true
	if collision_shape:
		collision_shape.disabled = false
	global_position = xform.origin
	rotation = Vector3(0.0, xform.basis.get_euler().y, 0.0)
	camera_pivot.rotation = Vector3.ZERO
	velocity = Vector3.ZERO
	_knock = Vector3.ZERO
	controls.clear_all()
	suppression.reset()
	if _brain:
		_brain.reset()
	if not is_bot:
		camera.make_current()  # takes the view back from the spectator camera


func _on_health_changed(current: float, maximum: float) -> void:
	# Forward to HUD if it has a health bar (Sprint 3 feature — guard with has_method)
	if hud and hud.has_method("update_health"):
		hud.call("update_health", current, maximum)


## --- Sound ---

## Where this soldier's own noises come from: chest height at the body.
func _sound_position() -> Vector3:
	return global_position + Vector3.UP * 1.2


func _on_weapon_dry_fired(_slot: int) -> void:
	Sfx.play_3d(self, Sfx.WEAPON_DRY_FIRE, _sound_position())


func _on_weapon_reload_started(_slot: int, _time: float) -> void:
	Sfx.play_3d(self, Sfx.WEAPON_RELOAD, _sound_position())


func _play_switch_sound(switched: bool) -> void:
	if switched:
		Sfx.play_3d(self, Sfx.WEAPON_SWITCH, _sound_position())


## A hit that leaves the soldier alive. The killing blow makes the death sound instead.
func _on_damaged_sound(_amount: float, _attacker: Node3D) -> void:
	if _is_dead or (health_component and health_component.current_health <= 0.0):
		return
	if is_bot:
		Sfx.play_3d(self, Sfx.SOLDIER_HIT, _sound_position())
	else:
		Sfx.play_2d(self, Sfx.SOLDIER_HIT)


## One footstep per stride walked on the ground (by distance, so the cadence follows speed).
## Bots only make them near the camera, which keeps the voice pool for what you can hear.
func _update_footsteps(delta: float) -> void:
	var flat_speed := Vector2(velocity.x, velocity.z).length()
	if _is_dead or is_in_vehicle or not is_on_floor() or flat_speed < GameplayAudio.MIN_STEP_SPEED:
		_step_distance = 0.0
		return
	var stride := GameplayAudio.stride_for(controls.sprint, controls.crouch)
	_step_distance += flat_speed * delta
	if _step_distance < stride:
		return
	_step_distance = fmod(_step_distance, stride)
	var pos := global_position
	var volume := Sfx.FOOTSTEP_TRIM_DB + (-4.0 if controls.crouch else 0.0)
	if is_bot:
		if GameplayAudio.listener_distance(self, pos) > GameplayAudio.BOT_FOOTSTEP_RANGE:
			return
		volume -= 3.0
	Sfx.play_3d(self, Sfx.FOOTSTEP_SAND, pos, volume)
