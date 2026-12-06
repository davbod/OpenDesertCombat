## MusicPlayer — plays the menu track on the Music bus with a fade in and a fade out.
##
##   MusicPlayer.play_menu_music(self)   # main menu, once it is ready
##   MusicPlayer.fade_out_menu_music()   # main menu, when it leaves the tree
##
## The player hangs off the SceneTree root, not the menu, because the menu is freed in the
## frame a match starts and the fade-out has to outlive it. Only one exists at a time (the
## static `current`); the fade-out stops the stream and frees the node, so none is left
## behind. Coming back to the menu during a fade-out turns the fade round instead of making a
## second player. The user's music_volume applies on the Music bus, so the fade only moves
## this player's own volume. A missing track or Music.enabled == false is a silent no-op.

class_name MusicPlayer
extends Node

## The one live player, or null
static var current: MusicPlayer

## The inner stream player (tests read it)
var stream_player: AudioStreamPlayer
## True from the start of a fade-out until the node is freed
var fading_out: bool = false

var _tween: Tween
var _level: float = 0.0  ## Linear 0..1 fade level, what the tween drives


## Starts (or fades back in) the menu music. Returns null when music is off or `context`
## is not in a tree.
static func play_menu_music(context: Node) -> MusicPlayer:
	if not Music.enabled or context == null or not context.is_inside_tree():
		return null
	if is_instance_valid(current) and not current.is_queued_for_deletion():
		current._fade_to(1.0, false)
		return current
	var player := MusicPlayer.new()
	player.name = "MenuMusic"
	current = player
	# The root is busy adding the new scene while the menu's _ready runs
	context.get_tree().root.add_child.call_deferred(player)
	return player


## Fades the menu music out and frees it. No-op when there is none.
static func fade_out_menu_music() -> void:
	if is_instance_valid(current) and not current.is_queued_for_deletion():
		current._fade_to(0.0, true)


func _ready() -> void:
	if fading_out:  # cancelled before it entered the tree
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	var stream := load(Music.TRACK) as AudioStream
	if stream == null:
		push_warning("MusicPlayer: can't load %s" % Music.TRACK)
		queue_free()
		return
	stream_player = AudioStreamPlayer.new()
	stream_player.stream = stream
	stream_player.bus = Music.BUS
	stream_player.volume_db = -80.0
	add_child(stream_player)
	stream_player.play()
	_fade_to(1.0, false)


func _exit_tree() -> void:
	if current == self:
		current = null


func _fade_to(target: float, then_free: bool) -> void:
	if not then_free and not is_inside_tree():
		return  # _ready fades in once the deferred add_child has run
	if fading_out and not then_free:
		fading_out = false
	if then_free:
		fading_out = true
		if not is_inside_tree():  # cancelled before the deferred add_child ran
			if current == self:
				current = null
			queue_free()
			return
	if _tween:
		_tween.kill()
	_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_tween.tween_method(_set_level, _level, target, Music.FADE_SECONDS * absf(target - _level))
	if then_free:
		_tween.tween_callback(_finish_fade_out)


func _set_level(linear: float) -> void:
	_level = linear
	if stream_player:
		stream_player.volume_db = linear_to_db(maxf(linear, 0.0001))


func _finish_fade_out() -> void:
	if stream_player:
		stream_player.stop()
	if current == self:
		current = null
	queue_free()
