## Headless test for CoverFinder and for how BotBrain uses cover and orders: it finds a spot on
## the far side of a tall obstacle, never in the open, behind a low wall or inside a body; the
## search quota and claims work; a suppressed bot runs to cover, peeks, fires much less, and
## never stays pinned for good; and hand-set squad orders (MOVE, OVERWATCH, BOUND) do what they
## say. Uses test_desert, no director: bots and cover are placed by hand and brains are seeded.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/cover_test.gd
## Exits non-zero if any check fails. Helpers live in test_base.gd.

extends "res://tests/test_base.gd"

const PLAYER_SCENE := "res://scenes/infantry/player.tscn"
const FIELD := Vector3(-300.0, 0.0, 200.0)  ## Empty desert, far from flags and buildings
const BIG_HEALTH: float = 100000.0

var mm: MatchManager
var player: PlayerController
var _count: int = 0


func _run() -> void:
	if not _load_map(TEST_DESERT):
		_finish()
		return
	player = _find("Player") as PlayerController
	mm = _find("MatchManager") as MatchManager
	if not (player and mm):
		_fail("test_desert.tscn is missing the Player or MatchManager")
		_finish()
		return
	await _ticks(10)
	player.despawn()
	seed(777)
	CoverFinder.clear_claims()

	await _test_finds_cover()
	await _test_no_cover()
	await _test_not_inside_body()
	await _test_quota()
	await _test_claims()
	await _test_live_cover()
	await _test_orders()
	await _test_area_fire()
	CoverFinder.clear_claims()
	_finish()


# --- CoverFinder ---

func _test_finds_cover() -> void:
	print("\n-- Finds cover")
	var box := _make_box(FIELD + Vector3(0, 0, -6), Vector3(4.0, 2.5, 1.0), true)
	await _ticks(2)
	var threat := FIELD + Vector3(0, 1.5, 40)
	var world := _world()
	var spot := CoverFinder.find_cover(world, FIELD, threat, 20.0)
	_check(spot.found, "a spot is found behind a 4 x 2.5 x 1 m box")
	if spot.found:
		_check(CoverFinder.is_covered(world, spot.point, threat, CoverFinder.MAX_GAP), "it is covered from the threat")
		_check(spot.point.z < box.global_position.z, "it is on the far side of the box (z %.1f, box at %.1f)" % [spot.point.z, box.global_position.z])
		var flat_bot := Vector2(FIELD.x, FIELD.z).distance_to(Vector2(threat.x, threat.z))
		var flat_spot := Vector2(spot.point.x, spot.point.z).distance_to(Vector2(threat.x, threat.z))
		_check(flat_spot >= flat_bot - CoverFinder.CLOSER_SLACK, "it is no closer to the threat than the bot minus the slack")
		_check(Vector2(spot.point.x - FIELD.x, spot.point.z - FIELD.z).length() <= 20.0, "it is within max_dist")
		_check(absf(spot.point.y) < 0.3, "it is on the ground (y %.2f)" % spot.point.y)
		_check(spot.has_peek and CoverFinder.is_covered(world, spot.peek, threat) == false, "it has a peek point with a clear line to the threat")
	_check(not CoverFinder.is_covered(world, FIELD, threat), "open ground is not covered")
	_remove_node(box)
	await _ticks(3)


func _test_no_cover() -> void:
	print("\n-- No cover")
	var world := _world()
	var threat := FIELD + Vector3(0, 1.5, 40)
	var open := CoverFinder.find_cover(world, FIELD, threat, 20.0)
	_check(not open.found, "open ground gives found = false")
	var low := _make_box(FIELD + Vector3(0, 0, -6), Vector3(4.0, 1.0, 1.0), true)
	await _ticks(2)
	var spot := CoverFinder.find_cover(world, FIELD, threat, 20.0)
	_check(not spot.found, "a 1.0 m wall is too low to count")
	_remove_node(low)
	await _ticks(3)


func _test_not_inside_body() -> void:
	print("\n-- Never inside a body")
	var world := _world()
	var threat := FIELD + Vector3(0, 1.5, 40)
	# A tall block where the 5 m and 10 m ring samples fall inside it
	var block := _make_box(FIELD + Vector3(0, 0, -8), Vector3(8.0, 4.0, 8.0), true)
	await _ticks(2)
	var spot := CoverFinder.find_cover(world, FIELD, threat, 20.0)
	var chest := spot.point + Vector3(0, CoverFinder.CHEST_ABOVE_FEET, 0)
	var box_pos := block.global_position
	var inside := absf(chest.x - box_pos.x) < 4.0 and absf(chest.z - box_pos.z) < 4.0 and chest.y < 4.0
	_check(not (spot.found and inside), "no spot is inside the 8 x 4 x 8 m block (found %s at %s)" % [spot.found, spot.point])
	_check(spot.found, "a spot behind it is still found")
	_remove_node(block)
	await _ticks(3)


func _test_quota() -> void:
	print("\n-- Search quota")
	await _ticks(2)
	var first := CoverFinder.try_begin_search()
	var second := CoverFinder.try_begin_search()
	_check(first and not second, "one search a physics tick, then none")
	await _ticks(1)
	_check(CoverFinder.try_begin_search(), "the next tick has a slot again")


func _test_claims() -> void:
	print("\n-- Claims")
	var box := _make_box(FIELD + Vector3(0, 0, -6), Vector3(4.0, 2.5, 1.0), true)
	await _ticks(2)
	var world := _world()
	var threat := FIELD + Vector3(0, 1.5, 40)
	var a := RefCounted.new()
	var b := RefCounted.new()
	var id_a := a.get_instance_id()
	var id_b := b.get_instance_id()
	var spot_a := CoverFinder.find_cover(world, FIELD, threat, 20.0, id_a)
	CoverFinder.claim(id_a, spot_a.point)
	var spot_b := CoverFinder.find_cover(world, FIELD, threat, 20.0, id_b)
	_check(spot_a.found and spot_b.found, "both claimants find a spot")
	var apart := Vector2(spot_a.point.x - spot_b.point.x, spot_a.point.z - spot_b.point.z).length()
	_check(apart >= CoverFinder.CLAIM_RADIUS, "they are at least CLAIM_RADIUS apart (%.2f m)" % apart)
	var own := CoverFinder.find_cover(world, FIELD, threat, 20.0, id_a)
	_check(own.found and own.point.is_equal_approx(spot_a.point), "a claimant's own claim does not block it")
	CoverFinder.release(id_a)
	var freed := CoverFinder.find_cover(world, FIELD, threat, 20.0, id_b)
	_check(freed.found and freed.point.is_equal_approx(spot_a.point), "after release the spot is free again")
	CoverFinder.clear_claims()
	_remove_node(box)
	await _ticks(3)


# --- Live: a suppressed bot ---

## Bot at FIELD + x_off facing -z, a box 8 m to its side (cover from the target), an invincible
## USMC dummy 40 m ahead. Returns {bot, target, box, threat}.
func _layout(x_off: float, seed_value: int, with_box: bool = true) -> Dictionary:
	var base := FIELD + Vector3(x_off, 0, 0)
	var target := _make_target(base + Vector3(0, 0, -40))
	var box: StaticBody3D = null
	if with_box:
		box = _make_box(base + Vector3(8, 0, 0), Vector3(4.0, 2.5, 1.0), true)
	var bot := await _new_bot(base, 0.0, seed_value)
	return {"bot": bot, "target": target, "box": box, "threat": base + Vector3(0, 1.5, -40), "base": base}


func _free_layout(l: Dictionary) -> void:
	_remove(l["bot"] as Node)
	_remove(l["target"] as Node)
	if l["box"]:
		_remove_node(l["box"] as Node)


func _test_live_cover() -> void:
	print("\n-- A suppressed bot takes cover, peeks, fires less, never freezes")
	var control_l := await _layout(-60.0, 11, false)  # Unsuppressed
	var pinned_l := await _layout(0.0, 11)  # Value held at 1
	var natural_l := await _layout(60.0, 11)  # Value left to decay
	var control: PlayerController = control_l["bot"]
	var pinned: PlayerController = pinned_l["bot"]
	var natural: PlayerController = natural_l["bot"]
	var shots: Array = [0, 0]
	control.weapons.fired.connect(func(_s: int) -> void: shots[0] += 1)
	pinned.weapons.fired.connect(func(_s: int) -> void: shots[1] += 1)

	pinned.suppression.add(1.0, pinned_l["threat"] as Vector3)
	pinned.suppression.frozen = true
	natural.suppression.add(0.8, natural_l["threat"] as Vector3)

	var t := 0.0
	var natural_in_cover := false
	var natural_state_cover := false
	var natural_covered := false
	var pinned_entered := -1.0
	var pinned_peeked := -1.0
	var pinned_left := -1.0
	var pinned_reentered := -1.0
	var shots_at_8 := -1
	var shots_at_left := -1
	var control_at_8 := -1
	var natural_left := -1.0
	var natural_low := -1.0
	while t < 12.6 + CoverFinder_cooldown():
		await _ticks(6)
		t += 0.1
		var ns := natural._brain.state
		var n_cover := ns == BotBrain.State.TAKE_COVER or ns == BotBrain.State.PEEK
		if n_cover:
			natural_state_cover = true
			if natural._brain._cover != null and CoverFinder.is_covered(_world(), natural._brain._cover.point, natural_l["threat"] as Vector3):
				natural_covered = true
			natural_in_cover = natural_in_cover or natural.suppression.in_cover
		if natural_low < 0.0 and natural.suppression.value < 0.2:
			natural_low = t
		if natural_low >= 0.0 and natural_left < 0.0 and not n_cover:
			natural_left = t
		var ps := pinned._brain.state
		var p_cover := ps == BotBrain.State.TAKE_COVER or ps == BotBrain.State.PEEK
		if p_cover and pinned_entered < 0.0:
			pinned_entered = t
		if ps == BotBrain.State.PEEK and pinned_peeked < 0.0:
			pinned_peeked = t
		if pinned_entered >= 0.0 and pinned_left < 0.0 and not p_cover:
			pinned_left = t
			shots_at_left = shots[1]
		if pinned_left >= 0.0 and pinned_reentered < 0.0 and p_cover:
			pinned_reentered = t
		if shots_at_8 < 0 and t >= 8.0:
			shots_at_8 = shots[1]
			control_at_8 = shots[0]
		if pinned_left >= 0.0 and t - pinned_left > BotBrain.COVER_COOLDOWN and natural_left >= 0.0:
			break

	_check(natural_state_cover, "a bot at 0.8 goes into TAKE_COVER")
	_check(natural_covered, "at a spot where is_covered is true")
	_check(natural_in_cover, "and its suppression reports in_cover")
	_check(natural_low >= 0.0 and natural_left >= 0.0 and natural_left - natural_low <= 6.0, "it leaves cover within 6 s of the value dropping under 0.2 (low at %.1f s, left at %.1f s)" % [natural_low, natural_left])
	_check(pinned_entered >= 0.0 and pinned_entered < 6.0, "a pinned bot is in cover within 6 s (%.1f s)" % pinned_entered)
	_check(pinned_peeked >= 0.0 and pinned_peeked - pinned_entered <= BotBrain.MAX_HIDE + 3.0, "it peeks at least once (at %.1f s)" % pinned_peeked)
	_check(shots_at_8 >= 0 and shots_at_8 < control_at_8, "it fires fewer rounds in 8 s than an unsuppressed bot (%d vs %d)" % [shots_at_8, control_at_8])
	_check(shots_at_left > 0, "but not never: it fired blind or peeking bursts while pinned (%d rounds)" % shots_at_left)
	_check(pinned_left >= 0.0 and pinned_left - pinned_entered <= BotBrain.MAX_PINNED + 0.6, "pinned at 1.0 it leaves cover after MAX_PINNED (%.1f s in cover)" % (pinned_left - pinned_entered))
	_check(pinned_reentered < 0.0, "and does not go back for COVER_COOLDOWN (re-entered: %.1f)" % pinned_reentered)
	_free_layout(control_l)
	_free_layout(pinned_l)
	_free_layout(natural_l)


func CoverFinder_cooldown() -> float:
	return BotBrain.COVER_COOLDOWN + 0.5


# --- Orders by hand ---

func _test_orders() -> void:
	print("\n-- Orders set by hand")
	var move_l := await _layout(120.0, 21, false)
	var watch_l := await _layout(180.0, 22, false)
	var bound_l := await _layout(240.0, 23, false)
	var mover: PlayerController = move_l["bot"]
	var watcher: PlayerController = watch_l["bot"]
	var bounder: PlayerController = bound_l["bot"]
	var shots: Array = [0, 0, 0]
	mover.weapons.fired.connect(func(_s: int) -> void: shots[0] += 1)
	watcher.weapons.fired.connect(func(_s: int) -> void: shots[1] += 1)
	bounder.weapons.fired.connect(func(_s: int) -> void: shots[2] += 1)

	var move_goal := (move_l["base"] as Vector3) + Vector3(14, 0, 0)
	var move_order := SquadOrder.new()
	move_order.kind = SquadOrder.Kind.MOVE
	move_order.move_to = move_goal
	move_order.face = move_goal + Vector3(0, 0, -20)
	mover._brain.order_override = move_order

	var watch_order := SquadOrder.new()
	watch_order.kind = SquadOrder.Kind.OVERWATCH
	watch_order.face = (watch_l["base"] as Vector3) + Vector3(0, 0, -20)
	watcher._brain.order_override = watch_order
	var watch_start := watcher.global_position

	var bound_goal := (bound_l["base"] as Vector3) + Vector3(24, 0, 0)
	var bound_order := SquadOrder.new()
	bound_order.kind = SquadOrder.Kind.BOUND
	bound_order.move_to = bound_goal
	bound_order.face = bound_goal + Vector3(0, 0, -20)
	bounder._brain.order_override = bound_order

	var t := 0.0
	var watch_drift := 0.0
	var sprinted := false
	var bound_reached := -1.0
	var move_reached := -1.0
	var mover_state_ok := true
	while t < 7.0:
		await _ticks(6)
		t += 0.1
		watch_drift = maxf(watch_drift, _flat_between(watcher.global_position, watch_start))
		sprinted = sprinted or bounder.controls.sprint
		if bound_reached < 0.0 and _flat_between(bounder.global_position, bound_goal) <= BotSquad.BOUND_ARRIVE + 0.5:
			bound_reached = t
		if move_reached < 0.0 and _flat_between(mover.global_position, move_goal) <= 2.0:
			move_reached = t
		mover_state_ok = mover_state_ok and mover._brain.state != BotBrain.State.ENGAGE
	_check(move_reached >= 0.0, "MOVE walks the bot to move_to (reached at %.1f s)" % move_reached)
	_check(shots[0] == 0 and mover_state_ok, "and it fires nothing on the way (%d shots)" % shots[0])
	_check(shots[1] > 0, "OVERWATCH with a visible target fires (%d shots)" % shots[1])
	_check(watch_drift < 0.5, "and stays put (moved %.2f m)" % watch_drift)
	_check(watcher._brain.state == BotBrain.State.OVERWATCH, "in the OVERWATCH state")
	_check(sprinted and bound_reached >= 0.0, "BOUND sprints to move_to (reached at %.1f s)" % bound_reached)
	_check(shots[2] == 0 or bound_reached >= 0.0, "and the mover does not stop to fire")
	_free_layout(move_l)
	_free_layout(watch_l)
	_free_layout(bound_l)


func _test_area_fire() -> void:
	print("\n-- OVERWATCH area fire (no enemy anywhere)")
	var bot := await _new_bot(FIELD, 0.0, 31)
	var order := SquadOrder.new()
	order.kind = SquadOrder.Kind.OVERWATCH
	order.face = FIELD + Vector3(0, 0, -30)
	order.fire_at = FIELD + Vector3(0, 0, -30)
	order.has_fire_at = true
	bot._brain.order_override = order
	var shots: Array = [0]
	bot.weapons.fired.connect(func(_s: int) -> void: shots[0] += 1)
	await _seconds(4.0)
	_check(shots[0] > 0, "with a clear line it area-fires at fire_at (%d shots)" % shots[0])
	var wall := _make_box(FIELD + Vector3(0, 0, -5), Vector3(30.0, 6.0, 1.0), true)
	await _seconds(1.0)  # Let a burst in progress end
	var before: int = shots[0]
	await _seconds(3.0)
	_check(shots[0] == before, "with a wall 5 m ahead it does not (%d new shots)" % (shots[0] - before))
	_remove(bot)
	_remove_node(wall)


# --- Helpers ---

func _world() -> World3D:
	return (map as Node3D).get_world_3d()


func _flat_between(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _new_bot(pos: Vector3, yaw: float, seed_value: int) -> PlayerController:
	var bot := (load(PLAYER_SCENE) as PackedScene).instantiate() as PlayerController
	bot.is_bot = true
	_count += 1
	bot.name = "Bot_%d" % _count
	bot.team = Teams.OPFOR
	map.add_child(bot)
	await _ticks(2)
	bot._brain.rng.seed = seed_value
	bot.spawn_at(Transform3D(Basis(Vector3.UP, yaw), pos + Vector3(0, 1.0, 0)), Teams.OPFOR, 0)
	await _ticks(2)
	return bot


func _make_target(pos: Vector3) -> CharacterBody3D:
	var script := GDScript.new()
	script.source_code = "extends CharacterBody3D\nvar team: int = 0\n"
	script.reload()
	var body := CharacterBody3D.new()
	body.set_script(script)
	body.set("team", Teams.USMC)
	body.collision_layer = 2
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.4
	capsule.height = 1.8
	shape.shape = capsule
	body.add_child(shape)
	var hc := HealthComponent.new()
	hc.name = "HealthComponent"
	hc.max_health = BIG_HEALTH
	hc.is_invincible = true
	body.add_child(hc)
	body.name = "Dummy"
	map.add_child(body)
	body.global_position = pos + Vector3(0, 0.9, 0)
	mm.register(body, "Dummy", Teams.USMC)
	return body


## A static box on the world layer standing on the ground; `in_group` adds it to the cover group.
func _make_box(pos: Vector3, size: Vector3, in_group: bool) -> StaticBody3D:
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	wall.add_child(shape)
	map.add_child(wall)
	wall.global_position = Vector3(pos.x, size.y * 0.5, pos.z)
	if in_group:
		wall.add_to_group(CoverFinder.GROUP)
	return wall


func _remove_node(node: Node) -> void:
	if node.is_in_group(CoverFinder.GROUP):
		node.remove_from_group(CoverFinder.GROUP)
	node.queue_free()


func _remove(node: Node) -> void:
	var p := mm.participant_for(node)
	if p:
		p.alive = false
	if node is PlayerController:
		(node as PlayerController).despawn()
	node.queue_free()
