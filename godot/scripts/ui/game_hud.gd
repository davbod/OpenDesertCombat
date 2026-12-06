## HUD for OpenDesertCombat
## Displays team tickets, flag capture progress, crosshair, interact prompt, and vehicle telemetry.

extends CanvasLayer
class_name GameHUD

@onready var usmc_tickets_label: Label = $MarginContainer/TopBar/USMCTickets
@onready var opfor_tickets_label: Label = $MarginContainer/TopBar/OPFORTickets
@onready var center_message: Label = $CenterMessage
@onready var interact_prompt: Label = $InteractPrompt
@onready var crosshair: Label = $Crosshair
@onready var vehicle_indicator: Label = $VehiclePanel/VBox/VehicleIndicator
@onready var altitude_label: Label = $VehiclePanel/VBox/AltitudeDisplay
@onready var speed_label: Label = $VehiclePanel/VBox/SpeedDisplay
@onready var status_label: Label = $VehiclePanel/VBox/StatusDisplay if has_node("VehiclePanel/VBox/StatusDisplay") else null
@onready var vehicle_panel: PanelContainer = $VehiclePanel
@onready var capture_panel: Control = $CapturePanel if has_node("CapturePanel") else null
@onready var capture_label: Label = $CapturePanel/CaptureLabel if has_node("CapturePanel/CaptureLabel") else null
@onready var capture_bar: ProgressBar = $CapturePanel/CaptureBar if has_node("CapturePanel/CaptureBar") else null

@onready var weapon_panel: Control = $WeaponPanel if has_node("WeaponPanel") else null
@onready var weapon_name_label: Label = $WeaponPanel/VBox/WeaponName if has_node("WeaponPanel/VBox/WeaponName") else null
@onready var ammo_label: Label = $WeaponPanel/VBox/AmmoLabel if has_node("WeaponPanel/VBox/AmmoLabel") else null
@onready var fire_mode_label: Label = $WeaponPanel/VBox/FireModeLabel if has_node("WeaponPanel/VBox/FireModeLabel") else null
@onready var reload_bar: ProgressBar = $WeaponPanel/VBox/ReloadBar if has_node("WeaponPanel/VBox/ReloadBar") else null
@onready var reload_prompt: Label = $WeaponPanel/VBox/ReloadPrompt if has_node("WeaponPanel/VBox/ReloadPrompt") else null
@onready var resupply_bar: Control = $WeaponPanel/VBox/ResupplyBar if has_node("WeaponPanel/VBox/ResupplyBar") else null
@onready var resupply_label: Label = $WeaponPanel/VBox/ResupplyBar/ResupplyLabel if has_node("WeaponPanel/VBox/ResupplyBar/ResupplyLabel") else null
@onready var resupply_progress: ProgressBar = $WeaponPanel/VBox/ResupplyBar/ResupplyProgress if has_node("WeaponPanel/VBox/ResupplyBar/ResupplyProgress") else null
@onready var low_ammo_hint: Label = $LowAmmoHint if has_node("LowAmmoHint") else null

const AMMO_COLOR_NORMAL := Color(1, 1, 1)
const AMMO_COLOR_LOW := Color(1, 0.75, 0.3)
const AMMO_COLOR_EMPTY := Color(1, 0.35, 0.35)
const RESUPPLIED_SHOW_TIME := 2.0
const DRY_FLASH_TIME := 0.3

var conquest_manager: ConquestManager
var local_player: PlayerController = null

var _tickets: Dictionary = { Teams.USMC: 0, Teams.OPFOR: 0 }
var _shown_local_team: int = -1
var _capture_fill: StyleBoxFlat
var _hint_left: float = 0.0
var _was_low: bool = false
var _flash_left: float = 0.0
var _resupplied_left: float = 0.0
var _last_resupply_state: StringName = &"idle"
var _overlay: DamageOverlay = null
var _vignette: SuppressionVignette = null
var _widgets_hidden: bool = false
var _damage_source: HealthComponent = null  ## The health component whose hits flash the overlay


func _ready() -> void:
	conquest_manager = get_tree().root.find_child("ConquestManager", true, false) as ConquestManager
	if conquest_manager:
		conquest_manager.ticket_updated.connect(_on_tickets_updated)
		conquest_manager.game_over.connect(_on_game_over)
		conquest_manager.point_captured.connect(_on_point_captured)
		for team in Teams.PLAYABLE:
			_tickets[team] = conquest_manager.tickets.get(team, 0)
	if capture_bar:
		_capture_fill = StyleBoxFlat.new()
		_capture_fill.bg_color = Teams.color_of(Teams.NONE)
		capture_bar.add_theme_stylebox_override("fill", _capture_fill)
		var back := StyleBoxFlat.new()
		back.bg_color = Color(0, 0, 0, 0.55)
		capture_bar.add_theme_stylebox_override("background", back)
	if capture_panel:
		capture_panel.visible = false
	_refresh_ticket_labels()
	if weapon_panel:
		weapon_panel.visible = false
	hide_vehicle_hud()
	# Last children: over the world and the widgets above, under every menu layer. The
	# vignette sits under the damage overlay so a death fade covers it.
	_vignette = SuppressionVignette.new()
	add_child(_vignette)
	_overlay = DamageOverlay.new()
	add_child(_overlay)


## Called by the PlayerController this HUD belongs to (may run before this node's _ready).
func set_local_player(player: PlayerController) -> void:
	local_player = player
	_shown_local_team = -1
	_was_low = false
	var weapons := player.get("weapons") as WeaponInventory
	if weapons and not weapons.dry_fired.is_connected(_on_dry_fired):
		weapons.dry_fired.connect(_on_dry_fired)
	if is_instance_valid(_damage_source) and _damage_source.damaged.is_connected(_on_local_damaged):
		_damage_source.damaged.disconnect(_on_local_damaged)
	_damage_source = player.get("health_component") as HealthComponent
	if _damage_source and not _damage_source.damaged.is_connected(_on_local_damaged):
		_damage_source.damaged.connect(_on_local_damaged)


func _get_local_team() -> int:
	return local_player.team if local_player and is_instance_valid(local_player) else Teams.NONE


func _process(_delta: float) -> void:
	if _get_local_team() != _shown_local_team:
		_refresh_ticket_labels()
	_update_capture_panel()
	_update_weapon_panel(_delta)
	_update_vignette()
	if _is_local_dead():
		_hide_soldier_widgets()
		_widgets_hidden = true
	elif _widgets_hidden:
		_widgets_hidden = false
		crosshair.visible = true


## --- Damage feedback ---

func _is_local_dead() -> bool:
	return local_player != null and is_instance_valid(local_player) and not local_player.is_alive()


## A hit on the local soldier's own health. `damaged` fires before `died` on the killing blow,
## so the health check (not is_alive) keeps the fatal hit from flashing over the death red.
func _on_local_damaged(_amount: float, _attacker: Node3D) -> void:
	if _overlay == null or _damage_source == null or _is_local_dead():
		return
	if _damage_source.current_health > 0.0:
		_overlay.flash_hit()


## While dead the deploy screen no longer covers these (the spectator view is shown instead).
func _hide_soldier_widgets() -> void:
	crosshair.visible = false
	if weapon_panel:
		weapon_panel.visible = false
	if low_ammo_hint:
		low_ammo_hint.visible = false
	interact_prompt.visible = false
	vehicle_panel.visible = false
	_hint_left = 0.0


## The vignette follows the local soldier's suppression value; dead or gone it is clear.
func _update_vignette() -> void:
	if _vignette == null:
		return
	var supp: Suppression = null
	if local_player != null and is_instance_valid(local_player) and not _is_local_dead():
		supp = local_player.get("suppression") as Suppression
	_vignette.set_value(supp.value if supp != null else 0.0)


func get_suppression_vignette() -> SuppressionVignette:
	return _vignette


func get_damage_overlay() -> DamageOverlay:
	return _overlay


func show_death(lines: PackedStringArray) -> void:
	if _overlay:
		_overlay.show_death(lines[0], lines[1])


func reveal_death() -> void:
	if _overlay:
		_overlay.reveal()


func set_spectate_hint(text: String) -> void:
	if _overlay:
		_overlay.set_hint(text)


## Back to the normal view (deploying, round end): no flash, fade or hint.
func clear_death_view() -> void:
	if _vignette:
		_vignette.set_value(0.0)
	if _overlay:
		_overlay.clear()


## --- Weapons ---

func _on_dry_fired(_slot: int) -> void:
	_flash_left = DRY_FLASH_TIME


## Shows the low-ammo hint for `seconds` (counted in frames, so it pauses with the game).
func show_low_ammo_hint(seconds: float = 3.0) -> void:
	_hint_left = seconds
	if low_ammo_hint:
		low_ammo_hint.visible = true


func _update_weapon_panel(delta: float = 0.0) -> void:
	if _hint_left > 0.0:
		_hint_left -= delta
		if _hint_left <= 0.0 and low_ammo_hint:
			low_ammo_hint.visible = false
	if not weapon_panel:
		return
	var weapons: WeaponInventory = null
	if local_player and is_instance_valid(local_player):
		weapons = local_player.get("weapons") as WeaponInventory
	var state: WeaponState = weapons.current() if weapons else null
	var on_foot := state != null and not local_player.is_in_vehicle
	weapon_panel.visible = on_foot
	if not on_foot:
		if low_ammo_hint:
			low_ammo_hint.visible = false
		_hint_left = 0.0
		return

	if weapon_name_label:
		weapon_name_label.text = state.def.display_name
	if fire_mode_label:
		# "BURST [B]" while the weapon has a choice of modes; the launcher just says SEMI
		var mode_text := state.def.mode_name(state.fire_mode())
		fire_mode_label.text = "%s  [B]" % mode_text if state.has_mode_choice() else mode_text
	if ammo_label:
		ammo_label.text = "%d / %d" % [state.in_mag, state.reserve]
		var color := AMMO_COLOR_NORMAL
		if state.in_mag == 0:
			color = AMMO_COLOR_EMPTY
		elif float(state.in_mag) < float(state.def.mag_size) / 3.0:
			color = AMMO_COLOR_LOW
		ammo_label.add_theme_color_override("font_color", color)
		if _flash_left > 0.0:
			_flash_left -= delta
			ammo_label.modulate.a = 0.3 if int(_flash_left * 20.0) % 2 == 0 else 1.0
		if _flash_left <= 0.0:
			ammo_label.modulate.a = 1.0
	var reloading := state.is_reloading()
	if reload_bar:
		reload_bar.visible = reloading
		if reloading and state.reload_total > 0.0:
			reload_bar.value = clampf(1.0 - state.reload_left / state.reload_total, 0.0, 1.0)
	if reload_prompt:
		reload_prompt.visible = state.in_mag == 0 and not reloading
		reload_prompt.text = "[R] RELOAD" if state.reserve > 0 else "NO AMMO"

	var low := weapons.is_low_ammo()
	if low and not _was_low:
		show_low_ammo_hint()
	_was_low = low

	_update_resupply_bar(delta)


func _update_resupply_bar(delta: float) -> void:
	if not resupply_bar:
		return
	var tracker := local_player.get("resupply") as ResupplyTracker
	if tracker == null:
		resupply_bar.visible = false
		return
	var st := tracker.state
	if st != _last_resupply_state:
		if st == ResupplyTracker.RESUPPLIED:
			_resupplied_left = RESUPPLIED_SHOW_TIME
		_last_resupply_state = st
	if st == ResupplyTracker.RESUPPLYING:
		resupply_bar.visible = true
		if resupply_label:
			resupply_label.text = "RESUPPLYING"
	elif st == ResupplyTracker.RESUPPLIED and _resupplied_left > 0.0:
		_resupplied_left -= delta
		resupply_bar.visible = _resupplied_left > 0.0
		if resupply_label:
			resupply_label.text = "RESUPPLIED"
	else:
		resupply_bar.visible = false
	if resupply_progress:
		resupply_progress.value = tracker.get_progress()


## --- Tickets ---

func _on_tickets_updated(team: int, tickets: int) -> void:
	_tickets[team] = tickets
	_refresh_ticket_labels()


func _refresh_ticket_labels() -> void:
	if not usmc_tickets_label or not opfor_tickets_label:
		return
	_shown_local_team = _get_local_team()
	for team in Teams.PLAYABLE:
		var label: Label = usmc_tickets_label if team == Teams.USMC else opfor_tickets_label
		var marker := "» " if team == _shown_local_team else ""
		label.text = "%s%s: %d" % [marker, Teams.name_of(team), _tickets.get(team, 0)]
		label.add_theme_color_override("font_color", Teams.ui_color_of(team))


## --- Flag capture ---

func _current_capture_point() -> CapturePoint:
	if not conquest_manager or not local_player or not is_instance_valid(local_player):
		return null
	if not local_player.is_alive():
		return null
	var body := local_player.get_presence_body()
	for point in conquest_manager.capture_points:
		if point.has_body(body):
			return point
	return null


func _update_capture_panel() -> void:
	if not capture_panel or not capture_label or not capture_bar:
		return
	var point := _current_capture_point()
	if point == null:
		capture_panel.visible = false
		return
	capture_panel.visible = true

	var my_team := _get_local_team()
	var counts := point.get_team_counts()
	var own: int = counts.get(my_team, 0)
	var enemy: int = counts.get(Teams.enemy_of(my_team), 0)
	var state := "CAPTURING"
	capture_bar.visible = point.capturable
	if not point.capturable:
		state = "HOME BASE" if point.owning_team == my_team else "CANNOT BE CAPTURED"
	elif own == enemy:
		state = "CONTESTED"
	elif own < enemy:
		state = "OUTNUMBERED"
	elif point.owning_team == my_team:
		state = "SECURED" if absf(point.capture_progress) >= 1.0 else "SECURING"
	elif point.owning_team != Teams.NONE:
		state = "NEUTRALISING"
	capture_label.text = "%s — %s" % [point.point_name.to_upper(), state]
	capture_bar.value = absf(point.capture_progress)

	var shown := point.owning_team
	if shown == Teams.NONE:
		if point.capture_progress > 0.0:
			shown = Teams.USMC
		elif point.capture_progress < 0.0:
			shown = Teams.OPFOR
	_capture_fill.bg_color = Teams.color_of(shown)


func _on_point_captured(point_name: String, team: int) -> void:
	if team == Teams.NONE:
		_show_message("%s NEUTRALISED" % point_name.to_upper(), Teams.ui_color_of(Teams.NONE), 3.0)
	else:
		_show_message("%s CAPTURED BY %s" % [point_name.to_upper(), Teams.name_of(team)], Teams.ui_color_of(team), 3.0)


func _on_game_over(winning_team: int) -> void:
	_show_message("%s WINS" % Teams.name_of(winning_team), Teams.ui_color_of(winning_team), 0.0)


## Shows a centred banner; duration <= 0 keeps it up.
func _show_message(text: String, color: Color, duration: float) -> void:
	if not center_message:
		return
	center_message.text = text
	center_message.add_theme_color_override("font_color", color)
	center_message.visible = true
	if duration > 0.0:
		# process_always = false: the message stays up while the game is paused
		get_tree().create_timer(duration, false).timeout.connect(func() -> void:
			if is_instance_valid(center_message) and center_message.text == text \
					and conquest_manager and conquest_manager.game_active:
				center_message.visible = false
		)


## --- Prompts & vehicle telemetry ---

func set_interact_prompt(text: String) -> void:
	if interact_prompt:
		interact_prompt.text = text
		interact_prompt.visible = not text.is_empty()


func update_vehicle_hud(vehicle_name: String, altitude: float, speed: float, status: String = "") -> void:
	if vehicle_panel:
		vehicle_panel.visible = true
	if vehicle_indicator:
		vehicle_indicator.text = vehicle_name
	if altitude_label:
		altitude_label.text = "ALT: %d m" % int(altitude)
	if speed_label:
		speed_label.text = "SPD: %d km/h" % int(speed * 3.6)
	if status_label:
		status_label.text = status
		status_label.visible = not status.is_empty()


func hide_vehicle_hud() -> void:
	if vehicle_panel:
		vehicle_panel.visible = false
