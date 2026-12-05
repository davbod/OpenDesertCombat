## Capture rig: flies a camera along a scripted shot over the test map with every HUD and
## menu hidden, so a milestone clip can be re-recorded identically at any time.
##
## Record a clip with Godot's Movie Maker (opens a window; frames are rendered at a fixed
## rate however slow the machine is). From the repository root:
##   "$GODOT" --path godot/ --resolution 1920x1080 --fixed-fps 60 \
##     --write-movie "$PWD/build/clips/flyover.avi" \
##     --script res://tests/visual/capture_flyby.gd -- flyover
## Shots: flyover (default), orbit, runway. List them with "-- list".
## Convert for sharing (optional, needs ffmpeg):
##   ffmpeg -i build/clips/flyover.avi -c:v libx264 -crf 18 -pix_fmt yuv420p flyover.mp4
##
## Headless (no --write-movie) it just plays the shot and checks the camera reached its
## end, which is how the logic is verified without a window:
##   "$GODOT" --headless --path godot/ --script res://tests/visual/capture_flyby.gd -- orbit
##
## Shots are anchored on named map nodes (bases, flags, vehicle spawns), not coordinates,
## so they follow the layout when the map changes.

extends SceneTree

const MAP := "res://scenes/maps/test_desert.tscn"
const SHOTS: PackedStringArray = ["flyover", "orbit", "runway"]
## Seconds the world runs before the camera starts, so vehicles settle on the ground.
const SETTLE_TIME := 1.0

## One keyframe: camera position and the point it looks at, in world space.
class ShotKey:
	var pos: Vector3
	var look: Vector3

	func _init(p: Vector3, l: Vector3) -> void:
		pos = p
		look = l


var _shot: String = "flyover"
var _keys: Array[ShotKey] = []
var _duration: float = 10.0
var _cam: Camera3D
var _map: Node
var _time: float = -SETTLE_TIME
var _started: bool = false


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		_shot = args[0]
	if _shot == "list":
		print("shots: " + ", ".join(SHOTS))
		quit(0)
		return
	if not SHOTS.has(_shot):
		push_error("capture_flyby: unknown shot '%s' (shots: %s)" % [_shot, ", ".join(SHOTS)])
		quit(2)
		return
	var scene := load(MAP) as PackedScene
	_map = scene.instantiate()
	root.add_child(_map)
	current_scene = _map


func _process(delta: float) -> bool:
	if not _map:
		return true  # quitting: "list" or an unknown shot
	if not _started:
		_start()
		_started = true
	_time += delta
	if _time < 0.0:
		_place(0.0)
		return false
	var u: float = clampf(_time / _duration, 0.0, 1.0)
	_place(_ease(u))
	if u >= 1.0:
		_report()
		return true  # quit
	return false


func _start() -> void:
	_hide_ui(root)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_cam = Camera3D.new()
	_cam.name = "CaptureCamera"
	_cam.fov = 60.0
	_cam.far = 8000.0
	_map.add_child(_cam)
	_cam.make_current()
	match _shot:
		"orbit":
			_build_orbit()
		"runway":
			_build_runway()
		_:
			_build_flyover()
	print("capture_flyby: shot '%s', %d keys, %.1f s" % [_shot, _keys.size(), _duration])


# --- Shots ---

## High crane shot that weaves over both bases and every flag, south to north.
func _build_flyover() -> void:
	var usmc := _at("BaseUSMC")
	var opfor := _at("BaseOPFOR")
	var north := (opfor - usmc).normalized()  # direction of travel
	var side := north.cross(Vector3.UP).normalized()
	# Bases and every flag, in the order the camera passes them
	var anchors: Array[Vector3] = [usmc, opfor]
	for cp: Node in _map.get_tree().get_nodes_in_group("capture_points"):
		var p: Vector3 = (cp as Node3D).global_position
		if not anchors.has(p):
			anchors.append(p)
	anchors.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.dot(north) < b.dot(north))
	var first: Vector3 = anchors[0]
	var last: Vector3 = anchors[anchors.size() - 1]
	_duration = 6.0 + 4.0 * float(anchors.size())
	_keys = [ShotKey.new(first - north * 140.0 + Vector3.UP * 70.0 + side * 30.0, first)]
	for i: int in anchors.size():
		var look: Vector3 = anchors[mini(i + 1, anchors.size() - 1)]
		var swing: float = 30.0 if i % 2 == 0 else -30.0  # weave left and right
		_keys.append(ShotKey.new(anchors[i] + Vector3.UP * (40.0 + 6.0 * float(i)) + side * swing, look))
	_keys.append(ShotKey.new(last + north * 60.0 + Vector3.UP * 90.0 + side * 60.0, last))


## Slow 360° orbit around the Alpha flag, rising as it goes.
func _build_orbit() -> void:
	var flag := _at("CapturePointAlpha")
	var target := flag + Vector3.UP * 4.0
	_duration = 14.0
	_keys = []
	var steps := 12
	for i: int in steps + 1:
		var a: float = TAU * float(i) / float(steps)
		var height: float = lerpf(10.0, 22.0, float(i) / float(steps))
		_keys.append(ShotKey.new(flag + Vector3(cos(a) * 38.0, height, sin(a) * 38.0), target))


## Low pass down the runway past the parked jet, climbing out at the far end.
func _build_runway() -> void:
	var jet := _at("JetSpawn")
	var runway := _node("Runway") as Node3D
	var along := Vector3.FORWARD
	if runway:
		along = -runway.global_basis.z.normalized()  # the runway's long axis
	var side := along.cross(Vector3.UP).normalized()
	_duration = 12.0
	_keys = [
		ShotKey.new(jet - along * 60.0 + side * 18.0 + Vector3.UP * 5.0, jet + Vector3.UP * 2.0),
		ShotKey.new(jet + side * 14.0 + Vector3.UP * 4.0, jet + along * 40.0),
		ShotKey.new(jet + along * 200.0 + side * 6.0 + Vector3.UP * 8.0, jet + along * 450.0),
		ShotKey.new(jet + along * 420.0 + Vector3.UP * 60.0, jet + along * 420.0 - Vector3.UP * 20.0 + along * 300.0),
	]


# --- Camera motion ---

## Puts the camera at shot progress t (0..1), Catmull-Rom through the keyframes.
func _place(t: float) -> void:
	if _keys.size() < 2:
		return
	var segs: int = _keys.size() - 1
	var f: float = t * float(segs)
	var i: int = mini(int(floor(f)), segs - 1)
	var local: float = f - float(i)
	var k0: ShotKey = _keys[maxi(i - 1, 0)]
	var k1: ShotKey = _keys[i]
	var k2: ShotKey = _keys[i + 1]
	var k3: ShotKey = _keys[mini(i + 2, segs)]
	var pos: Vector3 = k1.pos.cubic_interpolate(k2.pos, k0.pos, k3.pos, local)
	var look: Vector3 = k1.look.cubic_interpolate(k2.look, k0.look, k3.look, local)
	_cam.global_position = pos
	if not pos.is_equal_approx(look):
		_cam.look_at(look, Vector3.UP)


## Ease in and out, so the clip starts and ends still.
func _ease(u: float) -> float:
	return u * u * (3.0 - 2.0 * u)


func _report() -> void:
	var end: ShotKey = _keys[_keys.size() - 1]
	var err: float = _cam.global_position.distance_to(end.pos)
	if err < 0.5:
		print("capture_flyby: shot '%s' finished at its last key (%.2f m)" % [_shot, err])
	else:
		push_error("capture_flyby: camera ended %.1f m from the last key" % err)


# --- Helpers ---

func _node(node_name: String) -> Node:
	return _map.find_child(node_name, true, false)


## World position of a named map node; the map origin if it's missing.
func _at(node_name: String) -> Vector3:
	var n := _node(node_name) as Node3D
	if not n:
		push_warning("capture_flyby: no node '%s' in %s" % [node_name, MAP])
		return Vector3.ZERO
	return n.global_position


## Hides every HUD and menu: all CanvasLayers, and top-level Controls.
func _hide_ui(node: Node) -> void:
	for child: Node in node.get_children():
		if child is CanvasLayer:
			(child as CanvasLayer).visible = false
		elif child is Control and not (child.get_parent() is Control):
			(child as Control).visible = false
		_hide_ui(child)
