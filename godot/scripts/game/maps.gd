## Maps — the playable maps the main menu offers, in the same style as Kits.
## `id` is a stable string (for saved options and network messages), `scene` the map's path.

class_name Maps
extends RefCounted

const ALL: Array[Dictionary] = [
	{
		"id": "test_desert",
		"name": "Test Desert",
		"scene": "res://scenes/maps/test_desert.tscn",
		"description": "Flat 8 km desert: two main bases, two neutral flags, a runway and every vehicle.",
	},
	{
		"id": "graybox_desert",
		"name": "Desert Outpost",
		"scene": "res://scenes/maps/graybox_desert.tscn",
		"description": "Graybox: bases 2.8 km apart, five flags (one forward flag each), hills, a town and walled compounds.",
	},
]


static func is_valid(map_id: String) -> bool:
	for m in ALL:
		if m["id"] == map_id:
			return true
	return false


## The map with this id, or the first map if there is none.
static func get_map(map_id: String) -> Dictionary:
	for m in ALL:
		if m["id"] == map_id:
			return m
	return ALL[0]


## The map whose scene is `scene_path`, or an empty Dictionary.
static func find_by_scene(scene_path: String) -> Dictionary:
	for m in ALL:
		if m["scene"] == scene_path:
			return m
	return {}
