## Desert Outpost — the first graybox map (Sprint 4.4): two main bases 2.8 km apart on a
## north–south axis, five flags between them (one forward flag per team, three neutral), hills,
## ridges and wadis from GrayboxTerrain, a town and walled compounds from GrayboxBuildings and
## cover along the routes from GrayboxCover. The layout lives in graybox_desert.tscn; this
## script only starts the map.

extends Node3D
class_name GrayboxDesertMap


func _ready() -> void:
	var version: String = ProjectSettings.get_setting("application/config/version", "")
	print("OpenDesertCombat v%s — Desert Outpost (graybox) loaded" % version)
	EnvironmentTimeOfDay.apply_from_match(self)
	FogBanks.attach(self)
