## SoundBank — maps a sound id to its variants (AudioStreams under res://assets/audio/).
##
## Streams load lazily, the first time an id is asked for, through ResourceLoader (never a
## compile-time preload, so a missing file cannot break a script). A file that is missing is
## skipped and the id warns once with push_warning(); an id with no stream at all is a silent
## no-op for callers (Sfx plays nothing). Ids that are loops get a forward loop over the whole
## file if the importer did not already set one from the WAV's own loop points.
##
## Each id has a default bus (SFX, UI or Ambience) and an optional base pitch.
##
## Files are numbered <prefix>_01.wav .. <prefix>_NN.wav, or a single <prefix>.wav for loops;
## tools/process_audio.py writes them. Adding a variant means bumping its count here.

class_name SoundBank
extends RefCounted

const ROOT := "res://assets/audio/"

## id -> [path prefix, variant count (0 = one file named <prefix>.wav), bus, is_loop, base pitch]
const TABLE: Dictionary = {
	&"rifle_m16a2": ["weapons/m16a2_fire", 2, &"SFX", false, 1.0],
	&"rifle_akm": ["weapons/akm_fire", 2, &"SFX", false, 1.0],
	&"launcher_rpg7": ["weapons/rpg7_launch", 2, &"SFX", false, 1.0],
	&"launcher_smaw": ["weapons/smaw_launch", 2, &"SFX", false, 1.0],
	&"weapon_dry_fire": ["weapons/dry_fire", 1, &"SFX", false, 1.0],
	&"weapon_reload": ["weapons/reload", 1, &"SFX", false, 1.0],
	&"weapon_switch": ["weapons/switch", 1, &"SFX", false, 1.0],
	&"explosion_heavy": ["explosions/heavy", 2, &"SFX", false, 1.0],
	&"explosion_rocket": ["explosions/rocket", 2, &"SFX", false, 1.0],
	&"tank_cannon": ["vehicles/tank_cannon", 2, &"SFX", false, 1.0],
	&"heli_rocket_pod": ["vehicles/heli_rocket_pod", 1, &"SFX", false, 1.0],
	&"jet_cannon": ["vehicles/jet_cannon", 1, &"SFX", false, 1.0],
	&"jet_bomb_drop": ["vehicles/jet_bomb_drop", 1, &"SFX", false, 1.0],
	&"impact_sand": ["impacts/sand", 2, &"SFX", false, 1.0],
	&"impact_metal": ["impacts/metal", 2, &"SFX", false, 1.0],
	&"bullet_whiz": ["impacts/whiz", 2, &"SFX", false, 1.0],
	&"footstep_sand": ["foley/footstep_sand", 3, &"SFX", false, 1.0],
	&"soldier_hit": ["foley/soldier_hit", 2, &"SFX", false, 1.0],
	&"soldier_death": ["foley/soldier_hit", 2, &"SFX", false, 0.8],  # Same takes, lower and slower
	&"ui_click": ["ui/click", 1, &"UI", false, 1.0],
	&"flag_captured": ["ui/flag_captured", 1, &"UI", false, 1.0],
	&"resupply_complete": ["ui/resupply_complete", 1, &"UI", false, 1.0],
	&"loop_tank_engine": ["vehicles/tank_engine_loop", 0, &"SFX", true, 1.0],
	&"loop_hmmwv_engine": ["vehicles/hmmwv_engine_loop", 0, &"SFX", true, 1.0],
	&"loop_heli_rotor": ["vehicles/heli_rotor_loop", 0, &"SFX", true, 1.0],
	&"loop_jet_engine": ["vehicles/jet_engine_loop", 0, &"SFX", true, 1.0],
	&"loop_desert_wind": ["ambience/desert_wind_loop", 0, &"Ambience", true, 1.0],
}

static var _streams: Dictionary = {}  ## id -> Array[AudioStream], filled on first use
static var _warned: Dictionary = {}  ## ids already warned about


static func has_id(id: StringName) -> bool:
	return TABLE.has(id)


static func all_ids() -> Array:
	return TABLE.keys()


## The default bus of an id (&"SFX" for an unknown one).
static func bus_of(id: StringName) -> StringName:
	return TABLE[id][2] if TABLE.has(id) else &"SFX"


static func is_loop(id: StringName) -> bool:
	return TABLE.has(id) and TABLE[id][3]


static func base_pitch(id: StringName) -> float:
	return TABLE[id][4] if TABLE.has(id) else 1.0


## The res:// paths an id may have (whether or not the files exist).
static func paths_of(id: StringName) -> PackedStringArray:
	var out := PackedStringArray()
	if not TABLE.has(id):
		return out
	var row: Array = TABLE[id]
	var count: int = row[1]
	if count == 0:
		out.append("%s%s.wav" % [ROOT, row[0]])
	else:
		for i in range(count):
			out.append("%s%s_%02d.wav" % [ROOT, row[0], i + 1])
	return out


## The loaded variants of an id; empty for an unknown id or when no file exists.
static func streams(id: StringName) -> Array:
	if _streams.has(id):
		return _streams[id]
	var list: Array = []
	for path in paths_of(id):
		if not ResourceLoader.exists(path):
			continue
		var stream := load(path) as AudioStream
		if stream == null:
			continue
		if is_loop(id):
			_force_loop(stream)
		list.append(stream)
	if TABLE.has(id):
		_streams[id] = list
		if list.is_empty() and not _warned.has(id):
			_warned[id] = true
			push_warning("SoundBank: no audio files for '%s'; it will be silent" % id)
	return list


static func variant_count(id: StringName) -> int:
	return streams(id).size()


## Drops the cache (tests, or after files change on disk).
static func clear_cache() -> void:
	_streams.clear()
	_warned.clear()


static func _force_loop(stream: AudioStream) -> void:
	var wav := stream as AudioStreamWAV
	if wav == null or wav.loop_mode != AudioStreamWAV.LOOP_DISABLED:
		return
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = roundi(wav.get_length() * float(wav.mix_rate))
