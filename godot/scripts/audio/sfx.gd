## Sfx — plays the game's sounds from pooled players. One pool node per scene, found through
## GROUP (like TracerPool); it lives under the current scene and goes with it.
##
##   Sfx.play_3d(self, Sfx.RIFLE_M16A2, muzzle_pos)            # positional, one-shot
##   Sfx.play_2d(self, Sfx.UI_CLICK)                            # flat (UI, the player's own cues)
##   var p := Sfx.make_loop_player(vehicle, Sfx.LOOP_TANK_ENGINE)   # engine: you set volume/pitch
##
## At most MAX_VOICES_3D AudioStreamPlayer3D and MAX_VOICES_2D AudioStreamPlayer nodes exist.
## When all are busy the quietest voice goes (an estimate: volume minus distance falloff from
## the camera; ties go to the oldest). Unknown ids and ids without files are silent no-ops.
##
## Tests: `enabled` is the kill-switch (tests/test_base.gd turns it off); while off nothing is
## played or recorded. With it on, `last` and `counts` record every request for a known id,
## whether or not it had audio files, so a suite can assert "this action made that sound".

class_name Sfx
extends Node

const GROUP: StringName = &"sfx_pool"

# Sound ids (see SoundBank.TABLE for the files behind them)
const RIFLE_M16A2: StringName = &"rifle_m16a2"
const RIFLE_AKM: StringName = &"rifle_akm"
const LAUNCHER_RPG7: StringName = &"launcher_rpg7"
const LAUNCHER_SMAW: StringName = &"launcher_smaw"
const WEAPON_DRY_FIRE: StringName = &"weapon_dry_fire"
const WEAPON_RELOAD: StringName = &"weapon_reload"
const WEAPON_SWITCH: StringName = &"weapon_switch"
const EXPLOSION_HEAVY: StringName = &"explosion_heavy"
const EXPLOSION_ROCKET: StringName = &"explosion_rocket"
const TANK_CANNON: StringName = &"tank_cannon"
const HELI_ROCKET_POD: StringName = &"heli_rocket_pod"
const JET_CANNON: StringName = &"jet_cannon"
const JET_BOMB_DROP: StringName = &"jet_bomb_drop"
const IMPACT_SAND: StringName = &"impact_sand"
const IMPACT_METAL: StringName = &"impact_metal"
const BULLET_WHIZ: StringName = &"bullet_whiz"  ## A round passing close to the local player
const FOOTSTEP_SAND: StringName = &"footstep_sand"
const FOOTSTEP_TRIM_DB: float = -4.0  ## Footsteps play this much below the recording (were slightly too loud)
const SOLDIER_HIT: StringName = &"soldier_hit"
const SOLDIER_DEATH: StringName = &"soldier_death"
const UI_CLICK: StringName = &"ui_click"
const FLAG_CAPTURED: StringName = &"flag_captured"
const RESUPPLY_COMPLETE: StringName = &"resupply_complete"
const LOOP_TANK_ENGINE: StringName = &"loop_tank_engine"
const LOOP_HMMWV_ENGINE: StringName = &"loop_hmmwv_engine"
const LOOP_HELI_ROTOR: StringName = &"loop_heli_rotor"
const LOOP_JET_ENGINE: StringName = &"loop_jet_engine"
const LOOP_DESERT_WIND: StringName = &"loop_desert_wind"

const MAX_VOICES_3D: int = 32  ## Ring buffer cap for positional one-shots
const MAX_VOICES_2D: int = 8
const UNIT_SIZE: float = 8.0  ## Metres at which a sound is at its recorded level
const MAX_DISTANCE: float = 250.0  ## Beyond this a positional sound is silent
const DEFAULT_PITCH_JITTER: float = 0.05

static var enabled: bool = true  ## Kill-switch; tests/test_base.gd sets it false
## Picks variants and jitter. Seed it for repeatable runs (Sfx.rng.seed = 1).
static var rng := RandomNumberGenerator.new()
## The latest request: {id, pos (Vector3.ZERO for 2D), bus, variant, count (requests so far), is_3d}
static var last: Dictionary = {}
## id -> number of requests since reset_record()
static var counts: Dictionary = {}
static var _total: int = 0
static var _last_variant: Dictionary = {}  ## id -> variant index last played

var _voices_3d: Array[AudioStreamPlayer3D] = []
var _voice_serial_3d: PackedInt32Array = PackedInt32Array()
var _voice_db_3d: PackedFloat32Array = PackedFloat32Array()
var _voices_2d: Array[AudioStreamPlayer] = []
var _voice_serial_2d: PackedInt32Array = PackedInt32Array()
var _next_serial: int = 0


## Plays `id` at `pos` (world space). `volume_db` is added to the recording's level and the
## pitch varies by up to +-`pitch_jitter` (a fraction). The bus is the id's own.
static func play_3d(context: Node, id: StringName, pos: Vector3, volume_db: float = 0.0,
		pitch_jitter: float = DEFAULT_PITCH_JITTER) -> void:
	if not _should_play(context, id):
		return
	var variant := _pick_variant(id)
	_record(id, pos, SoundBank.bus_of(id), variant, true)
	var list := SoundBank.streams(id)
	if list.is_empty():
		return
	var pool := pool_for(context)
	if pool:
		pool._play_3d(id, list[variant], pos, volume_db, pitch_jitter)


## Plays `id` flat. `bus` empty (the default) means the id's own bus (UI sounds on UI, and so on).
static func play_2d(context: Node, id: StringName, bus: StringName = &"") -> void:
	if not _should_play(context, id):
		return
	var variant := _pick_variant(id)
	var the_bus := bus if bus != &"" else SoundBank.bus_of(id)
	_record(id, Vector3.ZERO, the_bus, variant, false)
	var list := SoundBank.streams(id)
	if list.is_empty():
		return
	var pool := pool_for(context)
	if pool:
		pool._play_2d(id, list[variant], the_bus)


## A looping AudioStreamPlayer3D child of `context`, so it follows that node (a vehicle). It is
## already playing (unless Sfx is disabled or the id has no file); the caller sets volume_db and
## pitch_scale every frame. Null only when `context` is null or not a known loop id.
static func make_loop_player(context: Node, id: StringName, bus: StringName = &"") -> AudioStreamPlayer3D:
	if context == null or not SoundBank.has_id(id):
		return null
	var player := AudioStreamPlayer3D.new()
	player.name = "Loop_%s" % id
	player.bus = bus if bus != &"" else SoundBank.bus_of(id)
	_configure_3d(player)
	player.volume_db = -80.0 if SoundBank.streams(id).is_empty() else 0.0
	var list := SoundBank.streams(id)
	if not list.is_empty():
		player.stream = list[0]
	context.add_child(player)
	if enabled and player.stream and context.is_inside_tree():
		player.play(rng.randf() * player.stream.get_length())  # Engines side by side stay out of phase
	return player


## The pool under the current scene, made on first use. Null when `context` is out of the tree.
static func pool_for(context: Node) -> Sfx:
	var tree := context.get_tree() if context else null
	if tree == null:
		return null
	var existing := tree.get_first_node_in_group(GROUP) as Sfx
	if existing:
		return existing
	var pool := Sfx.new()
	pool.name = "Sfx"
	var parent: Node = tree.current_scene if tree.current_scene else tree.root
	parent.add_child(pool)
	return pool


## Clears `last` and `counts` (tests).
static func reset_record() -> void:
	last = {}
	counts = {}
	_total = 0
	_last_variant = {}


## Number of requests for `id` since reset_record().
static func count_of(id: StringName) -> int:
	return counts.get(id, 0)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # Sounds finish while paused
	if not is_in_group(GROUP):
		add_to_group(GROUP)


## 3D voices made so far, and how many are playing now.
func voice_count_3d() -> int:
	return _voices_3d.size()


func playing_count_3d() -> int:
	var n := 0
	for p in _voices_3d:
		if p.playing:
			n += 1
	return n


func voice_count_2d() -> int:
	return _voices_2d.size()


# --- Internals ---

static func _should_play(context: Node, id: StringName) -> bool:
	return enabled and context != null and context.is_inside_tree() and SoundBank.has_id(id)


static func _pick_variant(id: StringName) -> int:
	var n := SoundBank.variant_count(id)
	if n <= 1:
		return 0
	var v := rng.randi_range(0, n - 1)
	if _last_variant.get(id, -1) == v:
		v = (v + 1 + rng.randi_range(0, n - 2)) % n  # Never the same take twice running
	_last_variant[id] = v
	return v


static func _record(id: StringName, pos: Vector3, bus: StringName, variant: int, is_3d: bool) -> void:
	_total += 1
	counts[id] = counts.get(id, 0) + 1
	last = {"id": id, "pos": pos, "bus": bus, "variant": variant, "count": _total, "is_3d": is_3d}


static func _configure_3d(player: AudioStreamPlayer3D) -> void:
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	player.unit_size = UNIT_SIZE
	player.max_distance = MAX_DISTANCE
	player.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED


func _play_3d(id: StringName, stream: AudioStream, pos: Vector3, volume_db: float, jitter: float) -> void:
	var slot := _take_voice_3d(pos, volume_db)
	if slot < 0:
		return  # Every voice is louder than this sound
	var player := _voices_3d[slot]
	player.stop()
	player.stream = stream
	player.bus = SoundBank.bus_of(id)
	player.global_position = pos
	player.volume_db = volume_db
	player.pitch_scale = maxf(0.1, SoundBank.base_pitch(id) * (1.0 + rng.randf_range(-jitter, jitter)))
	_next_serial += 1
	_voice_serial_3d[slot] = _next_serial
	_voice_db_3d[slot] = volume_db
	player.play()


func _play_2d(id: StringName, stream: AudioStream, bus: StringName) -> void:
	var slot := -1
	for i in range(_voices_2d.size()):
		if not _voices_2d[i].playing:
			slot = i
			break
	if slot < 0:
		if _voices_2d.size() < MAX_VOICES_2D:
			var made := AudioStreamPlayer.new()
			add_child(made)
			_voices_2d.append(made)
			_voice_serial_2d.append(0)
			slot = _voices_2d.size() - 1
		else:
			slot = 0
			for i in range(1, _voices_2d.size()):
				if _voice_serial_2d[i] < _voice_serial_2d[slot]:
					slot = i
	var player := _voices_2d[slot]
	player.stop()
	player.stream = stream
	player.bus = bus
	player.volume_db = 0.0
	player.pitch_scale = SoundBank.base_pitch(id)
	_next_serial += 1
	_voice_serial_2d[slot] = _next_serial
	player.play()


## A free 3D voice, a new one under the cap, else the quietest busy one (oldest on a tie).
## -1 when the new sound would itself be the quietest, so it is dropped.
func _take_voice_3d(pos: Vector3, volume_db: float) -> int:
	for i in range(_voices_3d.size()):
		if not _voices_3d[i].playing:
			return i
	if _voices_3d.size() < MAX_VOICES_3D:
		var made := AudioStreamPlayer3D.new()
		_configure_3d(made)
		add_child(made)
		_voices_3d.append(made)
		_voice_serial_3d.append(0)
		_voice_db_3d.append(0.0)
		return _voices_3d.size() - 1
	var listener := _listener_position()
	var worst := 0
	var worst_level := INF
	for i in range(_voices_3d.size()):
		var level := _level_estimate(_voice_db_3d[i], _voices_3d[i].global_position, listener)
		if level < worst_level or (is_equal_approx(level, worst_level) and _voice_serial_3d[i] < _voice_serial_3d[worst]):
			worst = i
			worst_level = level
	if _level_estimate(volume_db, pos, listener) < worst_level:
		return -1
	return worst


func _listener_position() -> Vector3:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	return cam.global_position if cam else Vector3.ZERO


## Rough loudness at the listener: the level in dB less the inverse-distance falloff.
static func _level_estimate(volume_db: float, from: Vector3, listener: Vector3) -> float:
	var d := maxf(from.distance_to(listener) / UNIT_SIZE, 1.0)
	return volume_db - 20.0 * log(d) / log(10.0)
