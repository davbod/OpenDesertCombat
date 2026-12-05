## AmmoDef — one kind of ammunition: its designation and what it does to targets.

class_name AmmoDef
extends Resource

@export var id: StringName
@export var display_name: String = ""  ## Designation, e.g. "5.56 mm"
@export var infantry_damage: float = 25.0
## 0 = bullets do nothing to vehicles (phase 1 keeps today's behaviour).
@export var vehicle_damage: float = 0.0
