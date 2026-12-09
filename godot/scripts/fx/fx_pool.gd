## FxPool — smoke and dust. One pool per map (found through GROUP, made on first use, like
## TracerPool). Each effect kind is a small ring of one-shot GPUParticles3D bursts that are moved
## to the spot and restarted, so a burst allocates nothing and the node count is fixed: when every
## slot of a kind is busy the oldest is reused. Particles live in world space (local_coords off),
## so a puff stays where it was made. Everything is procedural (soft round sprites from a
## gradient), lit, billboarded and soft against the ground (proximity fade).
##
## Kinds: EXPLOSION_SMOKE (a grey column that rises and spreads, ≈ 7 s), EXPLOSION_DUST (a tan
## ring thrown out low, ≈ 3.5 s), IMPACT_DUST (a small tan puff off the ground or a wall where a
## round lands, ≈ 1 s), MUZZLE_SMOKE (the tank gun's blast, ≈ 2.5 s). A burst farther than its
## kind's MAX_DISTANCE from the camera is skipped. Rocket trails: attach_trail() gives a rocket a
## continuous emitter that follows it; release_trail() leaves it behind to fade when it hits.
## Vehicles carry their own DustTrail.
##
## Visual only: no physics, and bots see through smoke.
class_name FxPool
extends Node3D

const GROUP: StringName = &"fx_pool"

enum Kind { EXPLOSION_SMOKE, EXPLOSION_DUST, IMPACT_DUST, MUZZLE_SMOKE }

const SLOTS: Dictionary = {Kind.EXPLOSION_SMOKE: 8, Kind.EXPLOSION_DUST: 8, Kind.IMPACT_DUST: 24, Kind.MUZZLE_SMOKE: 6}
const MAX_DISTANCE: Dictionary = {Kind.EXPLOSION_SMOKE: 3000.0, Kind.EXPLOSION_DUST: 1500.0, Kind.IMPACT_DUST: 220.0, Kind.MUZZLE_SMOKE: 1500.0}
const LIFETIME: Dictionary = {Kind.EXPLOSION_SMOKE: 7.0, Kind.EXPLOSION_DUST: 3.5, Kind.IMPACT_DUST: 0.9, Kind.MUZZLE_SMOKE: 2.5}
const AMOUNT: Dictionary = {Kind.EXPLOSION_SMOKE: 28, Kind.EXPLOSION_DUST: 22, Kind.IMPACT_DUST: 6, Kind.MUZZLE_SMOKE: 12}
const SMOKE_COLOR := Color(0.32, 0.31, 0.30, 0.85)  ## Explosion smoke, darkest at the start
const MUZZLE_COLOR := Color(0.75, 0.74, 0.72, 0.6)
const DUST_COLOR := Color(0.78, 0.68, 0.52, 0.75)  ## Namib sand
const TRAIL_COLOR := Color(0.86, 0.86, 0.84, 0.55)
const TRAIL_LIFETIME: float = 2.2
const TRAIL_AMOUNT: int = 48
const BLAST_SCALE_PER_METRE: float = 1.0 / 6.0  ## A 6 m blast is scale 1
const MAX_TRAILS: int = 24  ## Live rocket trails at once; past this a rocket flies without one

static var enabled: bool = true  ## Kill-switch for every smoke and dust effect

static var _quad: QuadMesh = null
static var _sprite: Texture2D = null

var _slots: Dictionary = {}  ## Kind -> Array[GPUParticles3D]
var _next: Dictionary = {}  ## Kind -> next slot index
var bursts: Dictionary = {}  ## Kind -> bursts made (tests read it)
var culled: int = 0  ## Bursts skipped for distance
var trails_live: int = 0
var _trail_process: ParticleProcessMaterial = _trail_material()  ## Shared by every trail
var _trail_sprite: StandardMaterial3D = _sprite_material(TRAIL_COLOR)


# --- Static API: the hooks call these ---

## The first pool in GROUP, else a new one under the current scene (else the root).
static func pool_for(context: Node) -> FxPool:
	if not enabled or context == null or not context.is_inside_tree():
		return null
	var tree := context.get_tree()
	var existing := tree.get_first_node_in_group(GROUP) as FxPool
	if existing:
		return existing
	var pool := FxPool.new()
	pool.name = "FxPool"
	var parent: Node = tree.current_scene if tree.current_scene else tree.root
	parent.add_child(pool)
	return pool


## A blast of `radius` metres: a smoke column and a dust ring, both scaled by the radius.
static func explosion(context: Node, pos: Vector3, radius: float) -> void:
	var pool := pool_for(context)
	if pool == null:
		return
	var s := clampf(radius * BLAST_SCALE_PER_METRE, 0.4, 3.0)
	pool.burst(Kind.EXPLOSION_SMOKE, pos, s)
	pool.burst(Kind.EXPLOSION_DUST, pos, s)


## A round landing at `pos` on `collider` (surface `normal`): dust off sand, ground and walls;
## nothing off soldiers or metal (GameplayAudio decides the surface, so sound and dust agree).
static func impact(context: Node, pos: Vector3, normal: Vector3, collider: Object) -> void:
	if GameplayAudio.impact_id_for(collider) != Sfx.IMPACT_SAND:
		return
	var pool := pool_for(context)
	if pool:
		pool.burst(Kind.IMPACT_DUST, pos, 1.0, normal)


## The tank gun's blast: smoke pushed out along the barrel.
static func muzzle_smoke(context: Node, pos: Vector3, forward: Vector3) -> void:
	var pool := pool_for(context)
	if pool:
		pool.burst(Kind.MUZZLE_SMOKE, pos, 1.0, forward)


## Gives `rocket` a smoke trail (a child emitter, world-space particles). Null when off, or when
## MAX_TRAILS are already flying.
static func attach_trail(rocket: Node3D) -> GPUParticles3D:
	var pool := pool_for(rocket)
	if pool == null or pool.trails_live >= MAX_TRAILS:
		return null
	pool.trails_live += 1
	var trail := GPUParticles3D.new()
	trail.name = "SmokeTrail"
	trail.amount = TRAIL_AMOUNT
	trail.lifetime = TRAIL_LIFETIME
	trail.local_coords = false
	trail.visibility_aabb = AABB(Vector3(-200, -60, -200), Vector3(400, 120, 400))
	trail.process_material = pool._trail_process
	trail.draw_pass_1 = _quad_mesh()
	trail.material_override = pool._trail_sprite
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rocket.add_child(trail)
	return trail


## Leaves the rocket's trail where it is (it stops emitting and fades), then frees it.
static func release_trail(rocket: Node3D) -> void:
	var trail := rocket.get_node_or_null("SmokeTrail") as GPUParticles3D
	if trail == null:
		return
	var pool := pool_for(rocket)
	var keep := trail.global_transform
	trail.emitting = false
	if pool == null:
		trail.queue_free()
		return
	trail.reparent(pool, false)
	trail.global_transform = keep
	pool.get_tree().create_timer(TRAIL_LIFETIME + 0.2, false).timeout.connect(pool._drop_trail.bind(trail))


# --- The pool ---

func _enter_tree() -> void:
	add_to_group(GROUP)


func _ready() -> void:
	for kind: int in SLOTS:
		var ring: Array[GPUParticles3D] = []
		for i in range(int(SLOTS[kind])):
			ring.append(_make_slot(kind, i))
		_slots[kind] = ring
		_next[kind] = 0
		bursts[kind] = 0


## One burst of `kind` at `pos`, `scale` times its size, thrown along `direction` (up by
## default). False when skipped (too far from the camera).
func burst(kind: int, pos: Vector3, scale_by: float = 1.0, direction: Vector3 = Vector3.UP) -> bool:
	if _slots.is_empty() or not _slots.has(kind):
		return false
	if GameplayAudio.listener_distance(self, pos) > float(MAX_DISTANCE[kind]):
		culled += 1
		return false
	var ring: Array[GPUParticles3D] = _slots[kind]
	var i: int = _next[kind]
	_next[kind] = (i + 1) % ring.size()
	var p := ring[i]
	p.global_position = pos
	_tune(kind, p.process_material as ParticleProcessMaterial, scale_by, direction)
	p.restart()
	bursts[kind] = int(bursts[kind]) + 1
	return true


func slot_count(kind: int) -> int:
	return (_slots[kind] as Array).size() if _slots.has(kind) else 0


func _drop_trail(trail: Node) -> void:
	trails_live = maxi(0, trails_live - 1)
	if is_instance_valid(trail):
		trail.queue_free()


func _make_slot(kind: int, index: int) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "%s_%d" % [Kind.keys()[kind], index]
	p.one_shot = true
	p.emitting = false
	p.explosiveness = 0.9 if kind != Kind.EXPLOSION_SMOKE else 0.6
	p.amount = int(AMOUNT[kind])
	p.lifetime = float(LIFETIME[kind])
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-60, -10, -60), Vector3(120, 90, 120))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.draw_pass_1 = _quad_mesh()
	var color := DUST_COLOR
	if kind == Kind.EXPLOSION_SMOKE:
		color = SMOKE_COLOR
	elif kind == Kind.MUZZLE_SMOKE:
		color = MUZZLE_COLOR
	p.material_override = _sprite_material(color)
	p.process_material = _base_material(kind)
	add_child(p)
	return p


## Per-burst size and direction on the slot's own material.
func _tune(kind: int, m: ParticleProcessMaterial, s: float, direction: Vector3) -> void:
	m.direction = direction.normalized() if direction.length_squared() > 0.0001 else Vector3.UP
	match kind:
		Kind.EXPLOSION_SMOKE:
			m.emission_sphere_radius = 1.2 * s
			m.initial_velocity_min = 1.5 * s
			m.initial_velocity_max = 3.5 * s
			m.scale_min = 2.5 * s
			m.scale_max = 4.5 * s
		Kind.EXPLOSION_DUST:
			m.emission_sphere_radius = 0.8 * s
			m.initial_velocity_min = 4.0 * s
			m.initial_velocity_max = 9.0 * s
			m.scale_min = 1.6 * s
			m.scale_max = 3.2 * s
		Kind.IMPACT_DUST:
			m.initial_velocity_min = 0.8
			m.initial_velocity_max = 2.4
			m.scale_min = 0.25
			m.scale_max = 0.55
		Kind.MUZZLE_SMOKE:
			m.initial_velocity_min = 4.0
			m.initial_velocity_max = 10.0
			m.scale_min = 0.8
			m.scale_max = 1.8


static func _base_material(kind: int) -> ParticleProcessMaterial:
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	m.emission_sphere_radius = 0.3
	m.angle_min = 0.0
	m.angle_max = 360.0
	m.angular_velocity_min = -20.0
	m.angular_velocity_max = 20.0
	m.scale_curve = _grow_curve(0.5 if kind != Kind.IMPACT_DUST else 0.6)
	m.color_ramp = _fade_ramp()
	match kind:
		Kind.EXPLOSION_SMOKE:
			m.spread = 35.0
			m.gravity = Vector3(0, 0.6, 0)  # Hot smoke rises
			m.damping_min = 0.4
			m.damping_max = 0.8
		Kind.EXPLOSION_DUST:
			m.spread = 85.0
			m.flatness = 0.6
			m.gravity = Vector3(0, -2.5, 0)
			m.damping_min = 2.0
			m.damping_max = 3.5
		Kind.IMPACT_DUST:
			m.spread = 30.0
			m.gravity = Vector3(0, -1.5, 0)
			m.damping_min = 1.5
			m.damping_max = 2.5
			m.emission_sphere_radius = 0.05
		Kind.MUZZLE_SMOKE:
			m.spread = 18.0
			m.gravity = Vector3(0, 0.3, 0)
			m.damping_min = 3.0
			m.damping_max = 5.0
			m.emission_sphere_radius = 0.2
	return m


static func _trail_material() -> ParticleProcessMaterial:
	var m := ParticleProcessMaterial.new()
	m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	m.emission_sphere_radius = 0.08
	m.direction = Vector3.UP
	m.spread = 180.0
	m.initial_velocity_min = 0.1
	m.initial_velocity_max = 0.5
	m.gravity = Vector3(0, 0.25, 0)
	m.damping_min = 0.5
	m.damping_max = 1.0
	m.scale_min = 0.35
	m.scale_max = 0.6
	m.scale_curve = _grow_curve(0.3)
	m.angle_max = 360.0
	m.color_ramp = _fade_ramp()
	return m


## Particle size over life: starts at `start` and grows to full.
static func _grow_curve(start: float) -> CurveTexture:
	var c := Curve.new()
	c.add_point(Vector2(0.0, start))
	c.add_point(Vector2(1.0, 1.0))
	var t := CurveTexture.new()
	t.curve = c
	return t


## Alpha over life: in fast, out slowly.
static func _fade_ramp() -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.08, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 0.0), Color(1, 1, 1, 1.0), Color(1, 1, 1, 0.0)])
	var t := GradientTexture1D.new()
	t.gradient = g
	return t


static func _quad_mesh() -> QuadMesh:
	if _quad == null:
		_quad = QuadMesh.new()
		_quad.size = Vector2.ONE
	return _quad


## A soft round sprite: white in the middle, clear at the rim.
static func sprite_texture() -> Texture2D:
	if _sprite == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
		g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.45), Color(1, 1, 1, 0)])
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		t.width = 64
		t.height = 64
		_sprite = t
	return _sprite


static func _sprite_material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.vertex_color_use_as_albedo = true
	m.albedo_color = color
	m.albedo_texture = sprite_texture()
	m.proximity_fade_enabled = true
	m.proximity_fade_distance = 1.2
	m.disable_receive_shadows = true
	return m
