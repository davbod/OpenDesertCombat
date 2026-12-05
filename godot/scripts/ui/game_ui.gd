## GameUI — the local player's UI in a match: the HUD and every in-match screen (deploy,
## scoreboard, pause, round end), one instance per map (game_ui.tscn).
##
## It is the only thing in a match that changes mouse capture, pause and screen visibility,
## and it only reacts to events for its own participant (the first is_local one). Screens
## never change the game: they emit signals, and GameUI turns those into MatchManager
## request_*() calls. After every change _refresh() asks the match to pause or resume, sets
## the mouse mode, and gates the soldier's input (actor.input_enabled).
##
## Layers: HUD 1, deploy 10, scoreboard 20, pause 30, round end 40 (higher draws on top).
## Esc (`menu`) and Tab (`scoreboard`) are read in _input(), so they work while paused.
##
## Death view: when the local soldier dies the deploy screen is opened as before but its layer is
## hidden; the HUD's DamageOverlay fades red to black with the killer's name, then a
## SpectatorCamera shows the busiest fight. Space, Enter / controller A, a left click, the end of
## the respawn timer or "Change team / kit" bring the deploy layer back (show_deploy_screen).

extends Node
class_name GameUI

const GROUP: StringName = &"game_ui"

@export var round_end_delay: float = 3.0  ## Winner banner first, then the round-end screen

const WIND_VOLUME_DB: float = -10.0  ## The desert wind under everything else (also scaled by the Ambience bus)

enum DeathView { NONE, FADING, SPECTATING, DEPLOY }

var participant: Participant = null  ## The first is_local participant
var spectator: SpectatorCamera = null  ## Created in _ready; the view after a death

var _match: MatchManager = null
var _death_view: DeathView = DeathView.NONE
var _killer_name: String = ""
var _conquest: ConquestManager = null
var _resupply: ResupplyTracker = null  ## The local soldier's tracker we listen to

## The desert wind loop: a flat player on the Ambience bus, a child of this node but PAUSABLE
## (GameUI itself is ALWAYS), so it stops with the pause menu. Null when sound is off or the
## file is missing; stopped (not freed) when the round ends.
var ambience_player: AudioStreamPlayer = null

@onready var hud: GameHUD = %GameHUD
@onready var deploy_screen: DeployScreen = %DeployScreen
@onready var scoreboard: Scoreboard = %Scoreboard
@onready var pause_menu: PauseMenu = %PauseMenu
@onready var round_end_screen: RoundEndScreen = %RoundEndScreen
@onready var _round_end_timer: Timer = $RoundEndTimer
@onready var _deploy_layer: CanvasLayer = $DeployLayer


func _enter_tree() -> void:
	add_to_group(GROUP)


func _ready() -> void:
	deploy_screen.deploy_requested.connect(_on_deploy_requested)
	deploy_screen.closed.connect(_refresh)
	pause_menu.resume_pressed.connect(close_pause_menu)
	pause_menu.change_team_kit_pressed.connect(open_change_team_kit)
	pause_menu.suicide_pressed.connect(_on_suicide_pressed)
	pause_menu.quit_to_menu_pressed.connect(_quit_to_menu)
	round_end_screen.restart_pressed.connect(_on_restart_pressed)
	round_end_screen.menu_pressed.connect(_quit_to_menu)
	_round_end_timer.timeout.connect(_show_round_end)

	spectator = SpectatorCamera.new()
	spectator.name = "SpectatorCamera"
	spectator.process_mode = Node.PROCESS_MODE_PAUSABLE  # GameUI itself is ALWAYS
	spectator.current = false
	add_child(spectator)
	var overlay := hud.get_damage_overlay()
	if overlay:
		overlay.faded_out.connect(_on_death_faded_out)

	_match = _find_match()
	if _match:
		_match.participant_joined.connect(_on_participant_joined)
		_match.participant_spawned.connect(_on_participant_spawned)
		_match.participant_died.connect(_on_participant_died)
		_match.round_ended.connect(_on_round_ended)
		for p in _match.get_participants():
			if p.is_local:
				_bind(p)
				break
		_conquest = _find_in_owner("ConquestManager") as ConquestManager
		if _conquest == null:
			_conquest = get_tree().root.find_child("ConquestManager", true, false) as ConquestManager
		if _conquest:
			_conquest.point_captured.connect(_on_point_captured)
	_start_ambience()
	_refresh()


## --- Public API ---

## What Esc does: round end ignores it; the pause menu goes back or closes; CHANGE mode
## closes; otherwise the pause menu opens (also on top of the deploy screen).
func handle_menu_action() -> void:
	if round_end_screen.is_open() or _is_round_over():
		return
	if pause_menu.is_open():
		if not pause_menu.back():
			close_pause_menu()
		return
	if deploy_screen.is_open() and deploy_screen.mode == DeployScreen.Mode.CHANGE:
		deploy_screen.close()
		_refresh()
		return
	open_pause_menu()


## Tab held / released. Ignored while the pause menu or the round-end screen is open.
func set_scoreboard_held(held: bool) -> void:
	if held and not pause_menu.is_open() and not round_end_screen.is_open() and _match:
		if not scoreboard.is_open():
			scoreboard.open(_match, participant)
	else:
		scoreboard.close()


func open_pause_menu() -> void:
	if round_end_screen.is_open() or _is_round_over():
		return
	scoreboard.close()
	pause_menu.open(participant != null and participant.alive and not _is_round_over())
	_refresh()


func close_pause_menu() -> void:
	pause_menu.close()
	_refresh()


## Pause menu → Change team / kit: alive, the deploy screen opens in CHANGE mode (applies at
## the next deploy); dead, the deploy screen is already up.
func open_change_team_kit() -> void:
	pause_menu.close()
	if _match and participant and not _is_round_over():
		if not participant.alive:
			show_deploy_screen()
		if participant.alive:
			deploy_screen.open(_match, participant, DeployScreen.Mode.CHANGE)
		elif not deploy_screen.is_open():
			deploy_screen.open(_match, participant, DeployScreen.Mode.DEPLOY)
	_refresh()


## Brings the deploy screen back in front of the death fade or the spectator view. The
## spectator camera stays current behind it.
func show_deploy_screen() -> void:
	if _death_view != DeathView.FADING and _death_view != DeathView.SPECTATING:
		return
	hud.clear_death_view()
	_deploy_layer.visible = true
	_death_view = DeathView.DEPLOY
	if deploy_screen.is_open():
		(func() -> void:
			if is_instance_valid(deploy_screen.confirm_button) and deploy_screen.confirm_button.is_visible_in_tree():
				deploy_screen.confirm_button.grab_focus()
		).call_deferred()


func get_death_view() -> DeathView:
	return _death_view


## The soldier is deployed and no deploy, pause or round-end screen is open.
func wants_mouse_captured() -> bool:
	if participant == null or not participant.alive or _is_round_over():
		return false
	return not (deploy_screen.is_open() or pause_menu.is_open() or round_end_screen.is_open())


## The pause menu is open, or the deploy screen in CHANGE mode.
func wants_pause() -> bool:
	if pause_menu.is_open():
		return true
	return deploy_screen.is_open() and deploy_screen.mode == DeployScreen.Mode.CHANGE


## --- Input ---

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("menu"):
		handle_menu_action()
		get_viewport().set_input_as_handled()
	elif event.is_action("scoreboard") and not pause_menu.is_open() and not round_end_screen.is_open():
		# While the pause menu or the round-end screen is open, Tab is left to GUI focus navigation
		set_scoreboard_held(event.is_pressed())
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if _death_view == DeathView.SPECTATING and not pause_menu.is_open() and not round_end_screen.is_open():
		if event.is_action_pressed("jump") or event.is_action_pressed("ui_accept") \
				or event.is_action_pressed("fire"):
			show_deploy_screen()
			get_viewport().set_input_as_handled()
			return
	# A click back into the game window recaptures the mouse
	if event is InputEventMouseButton and event.is_pressed() and wants_mouse_captured():
		_apply_mouse()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN and is_node_ready():
		_apply_mouse()


## --- Match events ---

func _bind(p: Participant) -> void:
	participant = p
	_bind_resupply()
	if not p.alive and not _is_round_over():
		deploy_screen.open(_match, p, DeployScreen.Mode.DEPLOY)


## Listens to the local soldier's resupply tracker (once per tracker).
func _bind_resupply() -> void:
	if participant == null or not is_instance_valid(participant.actor):
		return
	var tracker := participant.actor.get("resupply") as ResupplyTracker
	if tracker == null or tracker == _resupply:
		return
	_resupply = tracker
	tracker.completed.connect(_on_resupply_completed)


## Resupply cue for the local player only. It is flat (not positional): it is their own ammo.
func _on_resupply_completed() -> void:
	Sfx.play_2d(self, Sfx.RESUPPLY_COMPLETE)


## Flag cue: only when the local player's team takes a flag. The enemy taking one and a flag
## being neutralised are silent (the HUD already shows them).
func _on_point_captured(_point_name: String, team: int) -> void:
	if participant != null and team != Teams.NONE and team == participant.team:
		Sfx.play_2d(self, Sfx.FLAG_CAPTURED)


func _start_ambience() -> void:
	if not Sfx.enabled or ambience_player != null:
		return
	var id := Sfx.LOOP_DESERT_WIND
	var streams := SoundBank.streams(id)
	if streams.is_empty():
		return
	ambience_player = AudioStreamPlayer.new()
	ambience_player.name = "DesertWind"
	ambience_player.process_mode = Node.PROCESS_MODE_PAUSABLE
	ambience_player.stream = streams[0] as AudioStream
	ambience_player.bus = SoundBank.bus_of(id)
	ambience_player.volume_db = WIND_VOLUME_DB
	add_child(ambience_player)
	ambience_player.play(Sfx.rng.randf() * maxf(ambience_player.stream.get_length() - 0.1, 0.0))


func _stop_ambience() -> void:
	if ambience_player != null and is_instance_valid(ambience_player):
		ambience_player.stop()


func _on_participant_joined(p: Participant) -> void:
	if participant == null and p.is_local:
		_bind(p)
		_refresh()


func _on_participant_spawned(p: Participant) -> void:
	if p != participant:
		return
	_bind_resupply()
	deploy_screen.close()
	_end_death_view()
	spectator.deactivate()
	_refresh()


func _on_participant_died(victim: Participant, killer: Participant) -> void:
	if victim != participant or _is_round_over():
		return
	# From CHANGE mode this switches to DEPLOY and keeps the choices
	deploy_screen.open(_match, participant, DeployScreen.Mode.DEPLOY)
	# The screen stays open (countdown, queued deploy) but out of sight while the death view runs
	_death_view = DeathView.FADING
	_deploy_layer.visible = false
	_killer_name = killer.display_name if killer and killer != victim else ""
	hud.show_death(DamageOverlay.death_lines(victim, killer))
	_refresh()


## The fade reached black: switch to the spectator view, unless the player already deployed or
## brought the deploy screen back.
func _on_death_faded_out() -> void:
	if _death_view != DeathView.FADING or participant == null or participant.alive:
		return
	spectator.activate(_match, participant)
	hud.reveal_death()
	_death_view = DeathView.SPECTATING


## Leaves the death view: no overlay, deploy layer visible again.
func _end_death_view() -> void:
	hud.clear_death_view()
	_deploy_layer.visible = true
	_death_view = DeathView.NONE


func _process(_delta: float) -> void:
	if _death_view != DeathView.SPECTATING or _match == null or participant == null:
		return
	var overlay := hud.get_damage_overlay()
	var wait := _match.time_until_spawn(participant)
	var parts := PackedStringArray()
	if not _killer_name.is_empty():
		parts.append("KILLED BY %s" % _killer_name)
	if wait > 0.0:
		parts.append("Deploy in %d s" % ceili(wait))
		parts.append("[SPACE] Choose deployment")
	else:
		parts.append("Ready to deploy")
		parts.append("[SPACE] Choose deployment")
	hud.set_spectate_hint("  \u00b7  ".join(parts))
	if wait <= 0.0 and overlay and overlay.get_state() == DamageOverlay.State.SPECTATING:
		show_deploy_screen()


func _on_deploy_requested(team: int, kit_id: int, spawn: SpawnPoint) -> void:
	if not _match or not participant:
		return
	var reason := _match.request_spawn(participant, team, kit_id, spawn)
	if reason.is_empty():
		deploy_screen.close()
	else:
		deploy_screen.report_spawn_failed(reason)
	_refresh()


func _on_suicide_pressed() -> void:
	if not _match or not participant:
		return
	var reason := _match.request_suicide(participant)
	if reason.is_empty():
		close_pause_menu()  # the death has already opened the deploy screen
	else:
		pause_menu.set_status(reason)


func _on_round_ended(_winning_team: int) -> void:
	_stop_ambience()
	deploy_screen.close()
	pause_menu.close()
	scoreboard.close()
	# The winner banner and the round-end screen must not sit behind black; a dead player sees
	# the fight behind them
	_end_death_view()
	if participant and not participant.alive and _match and not spectator.is_active():
		spectator.activate(_match, participant)
	if round_end_delay <= 0.0:
		_show_round_end()
	else:
		_round_end_timer.start(round_end_delay)
		_refresh()


func _show_round_end() -> void:
	if not _match:
		return
	round_end_screen.open(_match, _match.winning_team, participant)
	_refresh()


func _on_restart_pressed() -> void:
	# The screen disables Restart on press (no double load), so every refusal says why
	var reason := "Not in the match"
	if _match and participant:
		reason = _match.request_restart(participant)
	if not reason.is_empty():
		push_warning("GameUI: restart refused: %s" % reason)
		round_end_screen.set_restart_enabled(false)
		round_end_screen.set_status(reason)


func _quit_to_menu() -> void:
	_stop_ambience()
	var game := GameFlow.get_instance()
	if game:
		game.quit_to_menu()


## --- State ---

## Applies the screens' wishes: pause (through the match), mouse mode and the soldier's input.
func _refresh() -> void:
	if _match and participant:
		var reason := _match.request_pause(participant, wants_pause())
		if pause_menu.is_open() and not reason.is_empty():
			pause_menu.set_status(reason)
	_apply_mouse()
	if participant and is_instance_valid(participant.actor) and "input_enabled" in participant.actor:
		participant.actor.set("input_enabled", wants_mouse_captured())


func _apply_mouse() -> void:
	var want := Input.MOUSE_MODE_CAPTURED if wants_mouse_captured() else Input.MOUSE_MODE_VISIBLE
	if Input.mouse_mode != want:
		Input.mouse_mode = want


func _is_round_over() -> bool:
	return _match != null and _match.round_over


## The MatchManager of this map (the one sharing our owner), else the first in the group.
func _find_match() -> MatchManager:
	var first: MatchManager = null
	for node in get_tree().get_nodes_in_group(MatchManager.GROUP):
		var mm := node as MatchManager
		if mm == null:
			continue
		if owner and mm.owner == owner:
			return mm
		if first == null:
			first = mm
	return first


func _find_in_owner(node_name: String) -> Node:
	return owner.find_child(node_name, true, false) if owner else null
