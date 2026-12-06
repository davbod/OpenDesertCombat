## DamageOverlay — full-screen feedback for the local soldier's health: a very short red flash
## when hit, and on death a red that fades to black over one second with the killer's name,
## then a reveal of the spectator view (hint line only).
##
## GameHUD owns one and adds it as its last child, so it draws over the world and the HUD
## widgets and under every menu. It never takes the mouse. The flash counts rendered frames,
## not seconds, so a hit shows for at least HIT_FLASH_FRAMES frames, and at least HIT_MIN_TIME
## seconds (at 120 Hz two frames are too quick to notice). It is a red tint plus a stronger
## red edge vignette.
## States: CLEAR → FLASH → CLEAR (a hit); CLEAR/FLASH → DYING → BLACK → REVEALING → SPECTATING.

extends Control
class_name DamageOverlay

signal faded_out  ## The death fade reached black (once per death)

const HIT_FLASH_FRAMES := 2
const HIT_MIN_TIME := 0.04  ## Seconds; the flash lasts at least this long whatever the frame rate
const HIT_COLOR := Color(1.0, 0.0, 0.0, 0.6)
const HIT_EDGE_ALPHA := 0.9  ## The edge vignette is stronger than the centre tint
const HIT_EDGE_CLEAR := 0.3  ## Gradient offset where the edge red begins
const DEATH_START_COLOR := Color(0.7, 0.0, 0.0, 0.55)
const DEATH_FADE_TIME := 1.0
const REVEAL_TIME := 0.5

enum State { CLEAR, FLASH, DYING, BLACK, REVEALING, SPECTATING }

var tint: ColorRect
var hit_edge: TextureRect
var headline: Label
var killer_label: Label
var hint: Label

var _state: State = State.CLEAR
var _flash_frames: int = 0
var _flash_time: float = 0.0
var _t: float = 0.0
var _built: bool = false


func _init() -> void:
	_build()


func _build() -> void:
	if _built:
		return
	_built = true
	name = "DamageOverlay"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false

	tint = ColorRect.new()
	tint.name = "Tint"
	tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tint.color = Color(0, 0, 0, 0)
	add_child(tint)

	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, HIT_EDGE_CLEAR, 1.0])
	gradient.colors = PackedColorArray([Color(1, 0, 0, 0), Color(1, 0, 0, 0), Color(1, 0, 0, 1)])
	var tex := GradientTexture2D.new()
	tex.gradient = gradient
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 256
	tex.height = 256
	hit_edge = TextureRect.new()
	hit_edge.name = "HitEdge"
	hit_edge.texture = tex
	hit_edge.stretch_mode = TextureRect.STRETCH_SCALE
	hit_edge.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	hit_edge.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hit_edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hit_edge.modulate.a = HIT_EDGE_ALPHA
	hit_edge.visible = false
	add_child(hit_edge)

	headline = _make_label("Headline", 28)
	killer_label = _make_label("Killer", 48)
	hint = _make_label("Hint", 24)
	hint.anchor_top = 1.0
	hint.anchor_bottom = 1.0
	hint.offset_top = -90.0
	hint.offset_bottom = -40.0
	_layout_labels(true)
	_hide_labels()


func _make_label(label_name: String, font_size: int) -> Label:
	var label := Label.new()
	label.name = label_name
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.anchor_left = 0.0
	label.anchor_right = 1.0
	label.anchor_top = 0.5
	label.anchor_bottom = 0.5
	label.offset_left = 0.0
	label.offset_right = 0.0
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color(1, 1, 1))
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	label.add_theme_constant_override("outline_size", 6)
	add_child(label)
	return label


## With a killer line the headline sits above the centre and the killer below it; alone, the
## headline is the big 48 px style in the middle.
func _layout_labels(with_killer: bool) -> void:
	if with_killer:
		headline.add_theme_font_size_override("font_size", 28)
		headline.offset_top = -80.0
		headline.offset_bottom = -30.0
	else:
		headline.add_theme_font_size_override("font_size", 48)
		headline.offset_top = -40.0
		headline.offset_bottom = 40.0
	killer_label.offset_top = -20.0
	killer_label.offset_bottom = 50.0


func _hide_labels() -> void:
	headline.visible = false
	killer_label.visible = false
	hint.visible = false


## --- API ---

## A hit on the local soldier: a quick red flash. Ignored while dying or spectating.
func flash_hit() -> void:
	if _state != State.CLEAR and _state != State.FLASH:
		return
	_state = State.FLASH
	_flash_frames = HIT_FLASH_FRAMES
	_flash_time = 0.0
	tint.color = HIT_COLOR
	tint.visible = true
	hit_edge.visible = true
	visible = true


## The local soldier died: red fades to black over DEATH_FADE_TIME with the headline and the
## killer line (empty = no killer line).
func show_death(headline_text: String, killer_line: String) -> void:
	_flash_frames = 0
	hit_edge.visible = false
	_state = State.DYING
	_t = 0.0
	tint.color = DEATH_START_COLOR
	tint.visible = true
	visible = true
	headline.text = headline_text
	headline.modulate.a = 1.0
	killer_label.modulate.a = 1.0
	headline.visible = true
	killer_label.text = killer_line
	killer_label.visible = not killer_line.is_empty()
	hint.visible = false
	_layout_labels(not killer_line.is_empty())


## After the black: fades the tint and the labels out over REVEAL_TIME, leaving the hint.
func reveal() -> void:
	if _state != State.BLACK and _state != State.DYING:
		return
	_state = State.REVEALING
	_t = 0.0
	hint.visible = not hint.text.is_empty()


func set_hint(text: String) -> void:
	hint.text = text
	hint.visible = not text.is_empty() and (_state == State.REVEALING or _state == State.SPECTATING)


func clear() -> void:
	_state = State.CLEAR
	_flash_frames = 0
	_flash_time = 0.0
	hit_edge.visible = false
	_t = 0.0
	tint.color = Color(0, 0, 0, 0)
	headline.text = ""
	killer_label.text = ""
	hint.text = ""
	_hide_labels()
	visible = false


func get_state() -> State:
	return _state


func get_tint_color() -> Color:
	return tint.color


## [headline, killer line] for a death: a null killer or a suicide has no killer line.
static func death_lines(victim: Participant, killer: Participant) -> PackedStringArray:
	if killer == null or killer == victim:
		return PackedStringArray(["YOU DIED", ""])
	var line := "KILLED BY %s" % killer.display_name
	if victim != null and killer.team == victim.team:
		line += " (TEAMMATE)"
	return PackedStringArray(["YOU DIED", line])


## --- Per frame ---

func _process(delta: float) -> void:
	match _state:
		State.FLASH:
			if _flash_frames > 0:
				_flash_frames -= 1
				_flash_time += delta
			elif _flash_time < HIT_MIN_TIME:
				_flash_time += delta
			else:
				clear()
		State.DYING:
			_t += delta
			var k := clampf(_t / DEATH_FADE_TIME, 0.0, 1.0)
			var rgb := Color(DEATH_START_COLOR.r, DEATH_START_COLOR.g, DEATH_START_COLOR.b).lerp(Color(0, 0, 0), k)
			tint.color = Color(rgb.r, rgb.g, rgb.b, lerpf(DEATH_START_COLOR.a, 1.0, k))
			if _t >= DEATH_FADE_TIME:
				_state = State.BLACK
				tint.color = Color(0, 0, 0, 1)
				faded_out.emit()
		State.REVEALING:
			_t += delta
			var k := clampf(_t / REVEAL_TIME, 0.0, 1.0)
			var a := 1.0 - k
			tint.color = Color(0, 0, 0, a)
			headline.modulate.a = a
			killer_label.modulate.a = a
			if _t >= REVEAL_TIME:
				_state = State.SPECTATING
				tint.visible = false
				headline.visible = false
				killer_label.visible = false
