## SuppressionVignette: a subtle dark vignette whose strength follows the local soldier's
## suppression value (0..1). Visual only: it never touches aim or look. Alpha is
## value * MAX_ALPHA (0.6 at 1.0); at 0 the node is hidden. It never takes the mouse.
## GameHUD owns one, below the damage overlay and every menu.

class_name SuppressionVignette
extends Control

const MAX_ALPHA: float = 0.6
const CLEAR_EDGE: float = 0.4  ## Gradient offset where the dark begins (centre stays clear)

var rect: TextureRect
var _value: float = 0.0
var _built: bool = false


func _init() -> void:
	_build()


func _build() -> void:
	if _built:
		return
	_built = true
	name = "SuppressionVignette"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, CLEAR_EDGE, 1.0])
	gradient.colors = PackedColorArray([Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 1)])
	var tex := GradientTexture2D.new()
	tex.gradient = gradient
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 256
	tex.height = 256
	rect = TextureRect.new()
	rect.name = "Vignette"
	rect.texture = tex
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(rect)


## Sets the strength from a suppression value; 0 (or less) hides it.
func set_value(value: float) -> void:
	_value = clampf(value, 0.0, 1.0)
	rect.modulate.a = _value * MAX_ALPHA
	visible = _value > 0.0


func get_alpha() -> float:
	return rect.modulate.a if visible else 0.0
