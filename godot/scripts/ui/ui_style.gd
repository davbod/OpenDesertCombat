## UiStyle — shared look for every menu and screen: colours, font sizes, the selected-toggle
## style and a panel style. Team colours stay in Teams (Teams.ui_color_of()).

class_name UiStyle
extends RefCounted

const ACCENT := Color(1.0, 0.8, 0.3)  ## Selection, highlights
const TEXT := Color(0.94, 0.92, 0.88)
const TEXT_DIM := Color(1.0, 1.0, 1.0, 0.7)
const STATUS := Color(1.0, 0.9, 0.3)  ## Countdowns, status and error lines
const BACKDROP := Color(0.0, 0.0, 0.0, 0.72)  ## Full-screen dim behind in-match screens
const MENU_BACKGROUND := Color(0.16, 0.14, 0.11)  ## Main menu background
const PANEL_BG := Color(0.08, 0.08, 0.07, 0.92)

const FONT_TITLE: int = 40
const FONT_HEADING: int = 28
const FONT_SUBHEADING: int = 22
const FONT_BODY: int = 18
const FONT_SMALL: int = 14

const BUTTON_SIZE := Vector2(260, 48)


## Selected toggle buttons get a tinted fill and a bright border, so the choice is obvious.
static func style_toggle(btn: Button, accent: Color) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(accent.r, accent.g, accent.b, 0.35)
	sb.border_color = accent
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(8)
	btn.add_theme_stylebox_override("pressed", sb)
	btn.add_theme_stylebox_override("hover_pressed", sb)
	btn.add_theme_color_override("font_hover_pressed_color", Color.WHITE)


## Dark rounded panel for menu boxes.
static func panel_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = PANEL_BG
	sb.border_color = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.5)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(24)
	return sb


## A plain menu button.
static func make_button(text: String, min_size: Vector2 = BUTTON_SIZE) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = min_size
	btn.add_theme_font_size_override("font_size", FONT_BODY)
	btn.pressed.connect(func() -> void: Sfx.play_2d(btn, Sfx.UI_CLICK))  # every menu button clicks
	return btn


## A label with a font size and colour.
static func make_label(text: String, font_size: int = FONT_BODY, color: Color = TEXT) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label
