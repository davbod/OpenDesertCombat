## MapArea — the playable area of a map: an XZ rectangle of `size` metres centred on this node
## (rotation is ignored, the rectangle stays axis-aligned). MapOverview uses it as the bounds
## of the top-down map; Sprint 4.4 uses contains() for the out-of-bounds zone.
## One per map, in the "map_area" group. Without one, MapOverview falls back to a box around
## the flags and spawns.

extends Node3D
class_name MapArea

const GROUP: StringName = &"map_area"

@export var size: Vector2 = Vector2(1000, 1000):  ## Width along X, depth along Z (metres)
	set(value):
		size = Vector2(maxf(value.x, 1.0), maxf(value.y, 1.0))
@export var overview_texture: Texture2D  ## Optional pre-baked top-down image of exactly this rectangle, north (−Z) up


func _enter_tree() -> void:
	add_to_group(GROUP)


## The area in world XZ: position = (min x, min z), size = (width, depth).
func get_rect() -> Rect2:
	var centre := global_position if is_inside_tree() else position
	return Rect2(centre.x - size.x * 0.5, centre.z - size.y * 0.5, size.x, size.y)


## True if `world` lies inside the area (height is ignored).
func contains(world: Vector3) -> bool:
	return get_rect().has_point(Vector2(world.x, world.z))
