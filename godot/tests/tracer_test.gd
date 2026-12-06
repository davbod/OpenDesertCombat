## Headless test for rifle tracers (TracerPool): one streak per shot on the shot line, lifetime,
## frame-rate independence, no leak over many shots, bot shots and team colours, the kill
## switch and a map reload.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/tracer_test.gd

extends "res://tests/test_base.gd"

const PLAYER_SCENE := "res://scenes/infantry/player.tscn"
const RANGE_POS := Vector3(-300, 1.0, 200)  ## Empty desert, far from flags and buildings
const WALL_DISTANCE: float = 20.0
const DT := 1.0 / 60.0

var player: PlayerController


func _run() -> void:
	seed(7)
	if not _load_map(TEST_DESERT):
		_finish()
		return
	player = _find("Player") as PlayerController
	if not player:
		_fail("test_desert.tscn has no Player")
		_finish()
		return
	await _ticks(10)
	TracerPool.enabled = true

	await _test_one_shot()
	await _test_lifetime_and_rate()
	await _test_no_leak()
	await _test_bots_and_teams()
	await _test_kill_switch()
	await _test_new_map()
	TracerPool.enabled = true
	_finish()


func _pool() -> TracerPool:
	return root.get_tree().get_first_node_in_group(TracerPool.GROUP) as TracerPool


func _spawn_player() -> void:
	player.input_enabled = true
	player.spawn_at(Transform3D(Basis(), RANGE_POS), Teams.USMC, 0)
	player.camera_pivot.rotation.x = 0.0


## A 3 m high wall `WALL_DISTANCE` ahead of the soldier (-Z), on the World layer.
func _make_wall() -> StaticBody3D:
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(12, 3, 0.5)
	shape.shape = box
	wall.add_child(shape)
	map.add_child(wall)
	wall.global_position = RANGE_POS + Vector3(0, 1.0, -WALL_DISTANCE)
	return wall


func _test_one_shot() -> void:
	print("\n-- One shot, one tracer on the shot line")
	_spawn_player()
	var wall := _make_wall()
	await _ticks(5)
	var shot: Array = []
	player.rifle_shot.connect(func(from: Vector3, to: Vector3, _c: Object) -> void: shot.append([from, to]))
	var eye := player.camera.global_transform
	# The streak starts at the viewmodel's muzzle when the soldier has one, else the fixed offset
	var start := player.view_model.muzzle_position() if player.view_model else Vector3.INF
	if not start.is_finite():
		start = TracerPool.muzzle_from(eye)
	player._fire_rifle()
	var pool := _pool()
	_check(pool != null, "the first shot makes the pool")
	if pool == null or shot.is_empty():
		_fail("no pool or no rifle_shot")
		return
	_check(pool.active_count() == 1, "one shot gives one tracer (%d)" % pool.active_count())
	var to: Vector3 = (shot[0] as Array)[1]
	var life := maxf((start.distance_to(to) + TracerPool.STREAK_LENGTH) / TracerPool.SPEED, TracerPool.MIN_LIFE)
	pool.advance(0.001)
	var segs := pool.active_segments()
	_check(segs.size() == 1, "one active segment")
	var line := (to - start).normalized()
	var head := segs[0][1]
	_check(((head - start).cross(line)).length() < 0.05, "the head lies on the shot line")
	_check(segs[0][0].distance_to(start) < 0.05, "the tail starts at the muzzle (%.3f m)" % segs[0][0].distance_to(start))
	pool.advance(life * 0.9)
	head = pool.active_segments()[0][1]
	_check(head.distance_to(to) < 0.1, "the head ends at the impact point (%.3f m)" % head.distance_to(to))
	_check(absf(to.z - (RANGE_POS.z - WALL_DISTANCE + 0.25)) < 0.1, "the shot hit the wall face (z %.2f)" % to.z)
	pool.advance(1.0)
	wall.queue_free()


func _test_lifetime_and_rate() -> void:
	print("\n-- Lifetime and frame-rate independence")
	var pool := _pool()
	pool.advance(1.0)
	var from := Vector3(0, 10, 0)
	var to := Vector3(100, 10, 0)
	pool.fire(from, to, Teams.USMC)
	var life := (100.0 + TracerPool.STREAK_LENGTH) / TracerPool.SPEED
	pool.advance(life - 0.01)
	_check(pool.active_count() == 1, "alive just before its life ends")
	pool.advance(0.02)
	_check(pool.active_count() == 0, "gone after %.3f s" % life)

	pool.fire(from, to, Teams.USMC)
	pool.advance(0.5 * life)
	var a := pool.active_segments()[0]
	pool.advance(life)
	pool.fire(from, to, Teams.USMC)
	for i in range(10):
		pool.advance(0.05 * life)
	var b := pool.active_segments()[0]
	_check(a[1].distance_to(b[1]) < 1e-3 and a[0].distance_to(b[0]) < 1e-3, "one step and ten steps leave the same segment")
	pool.advance(life)

	pool.fire(from, from + Vector3(0.2, 0, 0), Teams.USMC)
	_check(pool.active_count() == 0, "a shot under MIN_LENGTH draws nothing")
	pool.fire(from, from + Vector3(1.0, 0, 0), Teams.USMC)
	pool.advance(TracerPool.MIN_LIFE - 0.01)
	_check(pool.active_count() == 1, "a point-blank shot still flashes for MIN_LIFE")
	pool.advance(0.02)
	_check(pool.active_count() == 0, "and is gone after it")

	pool.fire(from, to, Teams.USMC)
	pool.advance(0.05)
	var seg := pool.active_segments()[0]
	_check(seg[1].distance_to(seg[0]) <= TracerPool.STREAK_LENGTH + 1e-3, "the streak is at most STREAK_LENGTH long")
	var node := pool.get_child(0) as MeshInstance3D
	var aabb := node.mesh.get_aabb()
	_check(is_equal_approx(aabb.size.z, 1.0) and aabb.size.x > 0.0, "the shared mesh is one unit long")
	pool.advance(1.0)
	pool.fire(from, from + Vector3(0, 50, 0), Teams.USMC)
	pool.advance(0.02)
	var up_basis := (pool.get_child(0) as MeshInstance3D).transform.basis
	_check(is_finite(up_basis.determinant()) and absf(up_basis.determinant()) > 0.0, "a vertical shot has a valid pose")
	pool.advance(1.0)


func _test_no_leak() -> void:
	print("\n-- No leak over 500 shots")
	var pool := _pool()
	pool.advance(1.0)
	_spawn_player()
	var wall := _make_wall()
	await _seconds(0.5)
	var nodes_before := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	for i in range(500):
		player._fire_rifle()
		pool.advance(DT)
	_check(pool.pooled_count() <= TracerPool.MAX_TRACERS, "never more than MAX_TRACERS nodes (%d)" % pool.pooled_count())
	# A burst with no time passing fills the pool, and the oldest is reused after that
	for i in range(TracerPool.MAX_TRACERS + 50):
		pool.fire(Vector3(0, 5, 0), Vector3(0, 5, -100.0 - i), Teams.USMC)
	_check(pool.pooled_count() == TracerPool.MAX_TRACERS and pool.active_count() == TracerPool.MAX_TRACERS, "a burst fills the pool and stops at MAX_TRACERS (%d, %d active)" % [pool.pooled_count(), pool.active_count()])
	# The shortest streaks have ended after 0.25 s, but the newest (reused over an old one) is alive
	pool.advance(0.25)
	_check(pool.active_count() > 0 and pool.active_count() < TracerPool.MAX_TRACERS, "after reuse the newest streaks are still flying (%d)" % pool.active_count())
	pool.advance(1.0)
	await _seconds(0.5)
	pool.advance(1.0)
	_check(pool.active_count() == 0, "every tracer is done afterwards (%d)" % pool.active_count())
	var nodes_after := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	# The pool grew by its own streak nodes (at most MAX_TRACERS), nothing else leaks
	_check(nodes_after - nodes_before <= TracerPool.MAX_TRACERS + 5, "the node count grew by the pool only (%d before, %d after)" % [nodes_before, nodes_after])
	var nodes_again := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	for i in range(300):
		player._fire_rifle()
		pool.advance(DT)
	await _seconds(0.5)
	_check(absi(int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)) - nodes_again) <= 5, "300 more shots leave the node count within 5")
	wall.queue_free()


func _test_bots_and_teams() -> void:
	print("\n-- Bots shoot tracers too, and the teams differ")
	var pool := _pool()
	pool.advance(1.0)
	var bot := (load(PLAYER_SCENE) as PackedScene).instantiate() as PlayerController
	bot.is_bot = true
	bot.name = "Bot_T"
	bot.team = Teams.OPFOR
	map.add_child(bot)
	await _ticks(3)
	bot._brain.body = null  # Silent: this suite fires by hand
	bot.spawn_at(Transform3D(Basis(), RANGE_POS + Vector3(40, 0, 0)), Teams.OPFOR, 0)
	await _ticks(5)
	var before := pool.active_count()
	bot._fire_rifle()
	_check(pool.active_count() == before + 1, "a bot's shot makes a tracer")
	var opfor_mat := _last_active(pool).material_override as StandardMaterial3D
	pool.advance(1.0)
	_spawn_player()
	player._fire_rifle()
	var usmc_mat := _last_active(pool).material_override as StandardMaterial3D
	_check(opfor_mat != null and usmc_mat != null and opfor_mat != usmc_mat, "the two teams use different materials")
	if opfor_mat and usmc_mat:
		_check(usmc_mat.albedo_color.r > usmc_mat.albedo_color.g and opfor_mat.albedo_color.g > opfor_mat.albedo_color.r, "USMC tracers are red, OPFOR green")
		var og := opfor_mat.albedo_color
		var uc := usmc_mat.albedo_color
		_check(og.g > 0.95 and og.r < 0.45 and og.b < 0.45 and og.g - og.r > 0.6, "OPFOR tracer is a saturated green (%s)" % og)
		_check(uc.r > 0.95 and uc.g < 0.45 and uc.b < 0.3 and uc.r - uc.b > 0.7, "USMC tracer is a saturated red-orange (%s)" % uc)
		_check(TracerPool.OPFOR_COLOR.is_equal_approx(Color(0.25, 1.0, 0.25)) and TracerPool.WIDTH >= 0.05, "the OPFOR colour constant and the wider streak")
		_check(opfor_mat.blend_mode == BaseMaterial3D.BLEND_MODE_ADD and opfor_mat.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED, "the streak is additive and unshaded")
	pool.advance(1.0)
	bot.queue_free()


func _last_active(pool: TracerPool) -> MeshInstance3D:
	var found: MeshInstance3D = null
	for child in pool.get_children():
		if child is MeshInstance3D and (child as MeshInstance3D).visible:
			found = child as MeshInstance3D
	return found


func _test_kill_switch() -> void:
	print("\n-- Kill switch")
	var pool := _pool()
	pool.advance(1.0)
	TracerPool.enabled = false
	_spawn_player()
	player._fire_rifle()
	_check(pool.active_count() == 0, "disabled: a shot adds no tracer")
	TracerPool.enabled = true
	player._fire_rifle()
	_check(pool.active_count() == 1, "enabled again: a tracer appears")
	pool.advance(1.0)
	var loose := Node.new()
	TracerPool.emit(loose, Transform3D.IDENTITY, Vector3(0, 0, -50), Teams.USMC)
	_check(pool.active_count() == 0, "a context outside the tree is ignored")
	loose.free()
	await _ticks(1)


func _test_new_map() -> void:
	print("\n-- A new map gets a new pool")
	var old_id := _pool().get_instance_id()
	_load_map(TEST_DESERT)
	await _ticks(10)
	player = _find("Player") as PlayerController
	_check(not is_instance_valid(instance_from_id(old_id)), "the old pool was freed with its map")
	_check(_pool() == null, "no pool exists before the first shot on the new map")
	_spawn_player()
	player._fire_rifle()
	var fresh := _pool()
	_check(fresh != null and fresh.get_instance_id() != old_id and fresh.active_count() == 1, "the first shot makes a fresh pool")
	_check(fresh != null and fresh.get_parent() == map, "it lives under the new map")
