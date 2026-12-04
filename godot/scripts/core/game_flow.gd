## GameFlow — switches between the main menu and matches (autoload `Game`). Holds no match
## state: start_match() puts a copy of the MatchSettings on the new map's MatchManager before
## the map enters the tree, and the map takes it from there.
##
## The scene change itself is deferred, so a caller in the old scene (a button handler) is
## never pulled out of the tree in the middle of a call. A second call while a change is
## pending is refused with ERR_BUSY.
##
## Reach it with GameFlow.get_instance(), not the bare `Game` name: headless `--script` test
## runs compile every class script before autoload names exist, so `Game.x` fails to compile.

class_name GameFlow
extends Node

const MAIN_MENU := "res://scenes/ui/main_menu.tscn"
const AUTOLOAD_NAME := "Game"

var _changing: bool = false


## The `Game` autoload, or null when it isn't loaded.
static func get_instance() -> GameFlow:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(AUTOLOAD_NAME) as GameFlow


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


## Loads settings.map_path, injects a copy of `settings` and switches to the map.
## ERR_FILE_NOT_FOUND on a bad map_path (the current scene stays), ERR_BUSY while a change is
## already pending.
func start_match(settings: MatchSettings) -> Error:
	if _changing:
		return ERR_BUSY
	if settings == null or settings.map_path.is_empty() or not ResourceLoader.exists(settings.map_path, "PackedScene"):
		return ERR_FILE_NOT_FOUND
	var scene := load(settings.map_path) as PackedScene
	if scene == null:
		return ERR_FILE_NOT_FOUND
	var map := scene.instantiate()
	if map == null:
		return ERR_CANT_CREATE
	if not inject_settings(map, settings):
		push_warning("GameFlow: %s has no MatchManager; starting it without match settings" % settings.map_path)
	_change_to(map)
	return OK


## Leaves the match (or any scene) for the main menu.
func quit_to_menu() -> void:
	if _changing:
		return
	var scene := load(MAIN_MENU) as PackedScene
	if scene == null:
		push_error("GameFlow: can't load %s" % MAIN_MENU)
		return
	_change_to(scene.instantiate())


func quit_game() -> void:
	get_tree().paused = false
	get_tree().quit()


## Puts a copy of `settings` on the MatchManager inside `map` (a scene not yet in the tree).
## Returns false if the map has no MatchManager.
static func inject_settings(map: Node, settings: MatchSettings) -> bool:
	if map == null or settings == null:
		return false
	var match_manager := map as MatchManager
	if match_manager == null:
		match_manager = map.find_child("MatchManager", true, false) as MatchManager
	if match_manager == null:
		var found := map.find_children("*", "MatchManager", true, false)
		match_manager = found[0] as MatchManager if not found.is_empty() else null
	if match_manager == null:
		return false
	match_manager.settings = settings.duplicate() as MatchSettings
	return true


func _change_to(scene_root: Node) -> void:
	_changing = true
	get_tree().paused = false
	_swap_scene.call_deferred(scene_root)


func _swap_scene(scene_root: Node) -> void:
	get_tree().paused = false
	var err := get_tree().change_scene_to_node(scene_root)
	if err != OK:
		push_error("GameFlow: scene change failed (%s)" % error_string(err))
		scene_root.queue_free()
		_changing = false
		return
	get_tree().scene_changed.connect(_on_scene_changed, CONNECT_ONE_SHOT)


func _on_scene_changed() -> void:
	_changing = false
