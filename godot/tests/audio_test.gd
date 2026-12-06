## Headless test for the audio plumbing: the processed sound files (every id loads, none clips,
## loops loop), SoundBank, the Sfx pool (cap, eviction, variants, records, no-ops) and the bus
## layout. Sfx is switched on for this suite and restored at the end.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/audio_test.gd

extends "res://tests/test_base.gd"

var ctx: Node3D


func _run() -> void:
	Sfx.enabled = true
	Sfx.reset_record()
	ctx = Node3D.new()
	root.add_child(ctx)
	await _frames(2)

	_test_files()
	_test_rifle_shots_short()
	_test_buses()
	_test_noops()
	_test_records_and_buses()
	_test_variants()
	await _test_pool_cap()
	_test_eviction()
	_test_loop_player()
	_test_settings_to_buses()

	Sfx.pool_for(ctx).free()
	ctx.free()
	Sfx.enabled = false
	Sfx.reset_record()
	Sfx.rng.randomize()
	SoundBank.clear_cache()
	_finish()


# --- Files ---

## Peak sample (0..1) of a 16-bit mono PCM WAV, read from the raw file.
func _raw_peak(path: String) -> float:
	var bytes := FileAccess.get_file_as_bytes(path)
	var pos := 12
	while pos + 8 <= bytes.size():
		var tag := bytes.slice(pos, pos + 4).get_string_from_ascii()
		var size := bytes.decode_u32(pos + 4)
		if tag == "data":
			var peak := 0
			var i := pos + 8
			while i + 1 < pos + 8 + size:
				peak = maxi(peak, absi(bytes.decode_s16(i)))
				i += 2
			return float(peak) / 32768.0
		pos += 8 + size + (size % 2)
	return -1.0


## Number of loops declared in the file's own smpl chunk (-1 if there is none).
func _raw_loop_count(path: String) -> int:
	var bytes := FileAccess.get_file_as_bytes(path)
	var pos := 12
	while pos + 8 <= bytes.size():
		var tag := bytes.slice(pos, pos + 4).get_string_from_ascii()
		var size := bytes.decode_u32(pos + 4)
		if tag == "smpl":
			return bytes.decode_u32(pos + 8 + 28)
		pos += 8 + size + (size % 2)
	return -1


func _test_files() -> void:
	print("\n-- Every sound id loads, is audible, does not clip, and loops only when it should")
	var ids := SoundBank.all_ids()
	_check(ids.size() >= 25, "the bank knows %d ids" % ids.size())
	var bad_load: PackedStringArray = []
	var bad_len: PackedStringArray = []
	var bad_peak: PackedStringArray = []
	var bad_loop: PackedStringArray = []
	var files := 0
	for id: StringName in ids:
		var list := SoundBank.streams(id)
		var paths := SoundBank.paths_of(id)
		if list.size() != paths.size():
			bad_load.append(String(id))
		for stream: AudioStream in list:
			if stream.get_length() <= 0.0:
				bad_len.append(String(id))
			var wav := stream as AudioStreamWAV
			var looped := wav != null and wav.loop_mode != AudioStreamWAV.LOOP_DISABLED
			if looped != SoundBank.is_loop(id) or (looped and wav.loop_end <= 0):
				bad_loop.append(String(id))
		for path in paths:
			files += 1
			var peak := _raw_peak(path)
			if peak < 0.0 or peak > 0.9999:
				bad_peak.append("%s (%.4f)" % [path, peak])
	_check(bad_load.is_empty(), "every file of every id loads (%d files) %s" % [files, bad_load])
	_check(bad_len.is_empty(), "every stream has a duration above 0 %s" % [bad_len])
	_check(bad_peak.is_empty(), "no processed file reaches 0 dBFS %s" % [bad_peak])
	_check(bad_loop.is_empty(), "loop ids have a forward loop set, one-shots do not %s" % [bad_loop])
	var bad_smpl: PackedStringArray = []
	var bad_import: PackedStringArray = []
	for id: StringName in ids:
		if not SoundBank.is_loop(id):
			continue
		for path in SoundBank.paths_of(id):
			if _raw_loop_count(path) != 1:
				bad_smpl.append(path)
			var fresh := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as AudioStreamWAV
			if fresh == null or fresh.loop_mode != AudioStreamWAV.LOOP_FORWARD or fresh.loop_begin != 0 or fresh.loop_end <= 0:
				bad_import.append(path)
	_check(bad_smpl.is_empty(), "every loop file declares one loop in its smpl chunk %s" % [bad_smpl])
	_check(bad_import.is_empty(), "the importer reads a forward loop from every loop file without SoundBank's fallback %s" % [bad_import])
	var tank := SoundBank.streams(Sfx.LOOP_TANK_ENGINE)
	var wav := tank[0] as AudioStreamWAV if not tank.is_empty() else null
	_check(wav != null and wav.loop_mode == AudioStreamWAV.LOOP_FORWARD and wav.loop_begin == 0
			and absi(wav.loop_end - roundi(wav.get_length() * float(wav.mix_rate))) <= 2,
			"the engine loop covers the whole file (loop_end %d)" % (wav.loop_end if wav else -1))
	_check(SoundBank.streams(&"no_such_sound").is_empty() and not SoundBank.has_id(&"no_such_sound"),
			"an unknown id has no streams")
	_check(SoundBank.variant_count(Sfx.FOOTSTEP_SAND) == 3 and SoundBank.variant_count(Sfx.RIFLE_M16A2) == 2,
			"spare takes are variants (footsteps 3, M16 2)")


func _test_rifle_shots_short() -> void:
	print("\n-- Rifle shots are short, faded out, and still peak near -1 dBFS; footsteps are trimmed")
	for id: StringName in [Sfx.RIFLE_M16A2, &"rifle_akm"]:
		for stream: AudioStream in SoundBank.streams(id):
			_check(stream.get_length() <= 0.76 and stream.get_length() >= 0.5, "%s shot is about 0.75 s (%.3f)" % [id, stream.get_length()])
		for path in SoundBank.paths_of(id):
			var peak := _raw_peak(path)
			_check(peak > 0.85 and peak < 0.9999, "%s peaks near -1 dBFS (%.3f)" % [path, peak])
			var pcm := FileAccess.get_file_as_bytes(path)
			var last := absi(pcm.decode_s16(pcm.size() - 2)) / 32768.0
			_check(last < 0.01, "%s ends faded out (%.4f)" % [path, last])
	_check(is_equal_approx(Sfx.FOOTSTEP_TRIM_DB, -4.0), "footsteps are trimmed by 4 dB")


func _test_buses() -> void:
	print("\n-- Bus layout")
	for bus_name: String in ["Master", "SFX", "UI", "Ambience", "Music"]:
		_check(AudioServer.get_bus_index(bus_name) >= 0, "bus %s exists" % bus_name)
	for bus_name: String in ["SFX", "UI", "Ambience", "Music"]:
		var idx := AudioServer.get_bus_index(bus_name)
		_check(idx >= 0 and AudioServer.get_bus_send(idx) == &"Master", "%s sends to Master" % bus_name)
	var sfx := AudioServer.get_bus_index("SFX")
	_check(sfx >= 0 and AudioServer.get_bus_effect_count(sfx) >= 1
			and AudioServer.get_bus_effect(sfx, 0) is AudioEffectLimiter, "SFX carries a limiter")


# --- Sfx ---

func _test_noops() -> void:
	print("\n-- Unknown ids, a missing context and the kill-switch are safe no-ops")
	Sfx.reset_record()
	Sfx.play_3d(ctx, &"no_such_sound", Vector3.ONE)
	Sfx.play_2d(ctx, &"no_such_sound")
	_check(Sfx.last.is_empty() and Sfx.counts.is_empty(), "an unknown id records nothing")
	Sfx.play_3d(null, Sfx.RIFLE_AKM, Vector3.ZERO)
	var loose := Node3D.new()
	Sfx.play_3d(loose, Sfx.RIFLE_AKM, Vector3.ZERO)
	_check(Sfx.last.is_empty(), "a null or out-of-tree context plays nothing")
	loose.free()
	Sfx.enabled = false
	Sfx.play_3d(ctx, Sfx.RIFLE_AKM, Vector3.ZERO)
	Sfx.play_2d(ctx, Sfx.UI_CLICK)
	_check(Sfx.last.is_empty(), "Sfx.enabled = false plays and records nothing")
	Sfx.enabled = true
	_check(Sfx.make_loop_player(ctx, &"no_such_sound") == null and Sfx.make_loop_player(null, Sfx.LOOP_JET_ENGINE) == null,
			"make_loop_player() is null for an unknown id or no context")


func _test_records_and_buses() -> void:
	print("\n-- The record and the bus per id")
	Sfx.reset_record()
	Sfx.play_3d(ctx, Sfx.TANK_CANNON, Vector3(1, 2, 3))
	_check(Sfx.last.get("id") == Sfx.TANK_CANNON and Sfx.last.get("pos") == Vector3(1, 2, 3)
			and Sfx.last.get("bus") == &"SFX" and Sfx.last.get("count") == 1 and Sfx.last.get("is_3d"),
			"play_3d records id, position, bus and count")
	Sfx.play_2d(ctx, Sfx.UI_CLICK)
	_check(Sfx.last.get("bus") == &"UI" and Sfx.last.get("count") == 2 and not Sfx.last.get("is_3d"),
			"UI sounds default to the UI bus")
	Sfx.play_2d(ctx, Sfx.UI_CLICK, &"SFX")
	_check(Sfx.last.get("bus") == &"SFX", "an explicit bus wins")
	_check(SoundBank.bus_of(Sfx.LOOP_DESERT_WIND) == &"Ambience", "the wind is on the Ambience bus")
	_check(Sfx.count_of(Sfx.UI_CLICK) == 2 and Sfx.count_of(Sfx.TANK_CANNON) == 1, "counts are per id")
	var pool := Sfx.pool_for(ctx)
	_check(pool != null and pool.get_parent() == root, "the pool is created under the scene root (no current scene here)")
	var player := pool.get_child(0) as AudioStreamPlayer3D
	_check(player != null and player.attenuation_model == AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
			and is_equal_approx(player.unit_size, 8.0) and is_equal_approx(player.max_distance, 250.0)
			and player.doppler_tracking == AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
			and player.bus == &"SFX" and player.global_position.is_equal_approx(Vector3(1, 2, 3)),
			"the 3D voice has inverse-distance falloff, no Doppler, the bus and the position")


func _test_variants() -> void:
	print("\n-- Variants vary under a seed, repeat for the same seed, never twice running")
	var run := func(seed_value: int) -> Array:
		Sfx.rng.seed = seed_value
		Sfx.reset_record()
		var seq: Array = []
		for i in range(30):
			Sfx.play_3d(ctx, Sfx.FOOTSTEP_SAND, Vector3.ZERO)
			seq.append(Sfx.last["variant"])
		return seq
	var a: Array = run.call(7)
	var b: Array = run.call(7)
	var c: Array = run.call(8)
	var distinct := {}
	var repeats := 0
	for i in range(a.size()):
		distinct[a[i]] = true
		if i > 0 and a[i] == a[i - 1]:
			repeats += 1
	_check(distinct.size() == 3, "30 footsteps use all 3 takes (%d)" % distinct.size())
	_check(a == b, "the same seed gives the same sequence")
	_check(a != c, "another seed gives another sequence")
	_check(repeats == 0, "no take plays twice in a row")


func _test_pool_cap() -> void:
	print("\n-- The pool never exceeds its caps")
	Sfx.rng.seed = 3
	Sfx.reset_record()
	var pool := Sfx.pool_for(ctx)
	var ids := [Sfx.RIFLE_M16A2, Sfx.RIFLE_AKM, Sfx.EXPLOSION_HEAVY, Sfx.TANK_CANNON, Sfx.IMPACT_SAND]
	for i in range(200):
		var pos := Vector3(Sfx.rng.randf_range(-100, 100), 0.0, Sfx.rng.randf_range(-100, 100))
		Sfx.play_3d(ctx, ids[i % ids.size()], pos, Sfx.rng.randf_range(-12.0, 0.0))
		if i % 50 == 0:
			await _frames(1)
	_check(Sfx.count_of(Sfx.RIFLE_M16A2) == 40, "200 requests recorded (40 of the first id)")
	_check(pool.voice_count_3d() > 0 and pool.voice_count_3d() <= Sfx.MAX_VOICES_3D,
			"3D voices stay at or under %d (%d)" % [Sfx.MAX_VOICES_3D, pool.voice_count_3d()])
	var player_nodes := 0
	for child in pool.get_children():
		if child is AudioStreamPlayer3D:
			player_nodes += 1
	_check(player_nodes == pool.voice_count_3d(), "no 3D player nodes beyond the pool's own (%d)" % player_nodes)
	for i in range(40):
		Sfx.play_2d(ctx, Sfx.UI_CLICK)
	_check(pool.voice_count_2d() > 0 and pool.voice_count_2d() <= Sfx.MAX_VOICES_2D,
			"2D voices stay at or under %d (%d)" % [Sfx.MAX_VOICES_2D, pool.voice_count_2d()])
	_check(get_nodes_in_group(Sfx.GROUP).size() == 1, "one pool node per scene")


func _test_eviction() -> void:
	print("\n-- A full pool drops the quietest voice")
	var pool := Sfx.pool_for(ctx)
	# Fill every voice with a long loud sound so none is free, whatever the audio driver does
	var long_id := Sfx.EXPLOSION_HEAVY
	for i in range(Sfx.MAX_VOICES_3D + 4):
		Sfx.play_3d(ctx, long_id, Vector3(float(i), 0, 0), -6.0)
	if pool.playing_count_3d() < Sfx.MAX_VOICES_3D:
		print("  (voices do not stay busy in this audio driver; eviction checks skipped)")
		return
	var before_serials := pool._voice_serial_3d.duplicate()
	Sfx.play_3d(ctx, long_id, Vector3(500, 0, 0), -6.0)  # Quieter than all (distance), dropped
	_check(pool._voice_serial_3d == before_serials, "a sound quieter than every voice is dropped")
	Sfx.play_3d(ctx, long_id, Vector3(0, 0, 0), 6.0)  # Louder than all: takes the quietest slot
	_check(pool._voice_serial_3d != before_serials and pool.voice_count_3d() == Sfx.MAX_VOICES_3D,
			"a louder sound takes over a voice without growing the pool")


func _test_loop_player() -> void:
	print("\n-- Loop players follow their node")
	var vehicle := Node3D.new()
	root.add_child(vehicle)
	var p := Sfx.make_loop_player(vehicle, Sfx.LOOP_TANK_ENGINE)
	_check(p != null and p.get_parent() == vehicle, "the loop player is a child of the vehicle")
	_check(p.stream != null and (p.stream as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_FORWARD, "it plays a looping stream")
	_check(p.bus == &"SFX" and p.attenuation_model == AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
			and p.doppler_tracking == AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED, "bus and falloff are set")
	vehicle.global_position = Vector3(10, 0, 0)
	_check(p.global_position.is_equal_approx(Vector3(10, 0, 0)), "it moves with the vehicle")
	var wind := Sfx.make_loop_player(vehicle, Sfx.LOOP_DESERT_WIND)
	_check(wind.bus == &"Ambience", "wind loops on the Ambience bus")
	vehicle.free()


func _test_settings_to_buses() -> void:
	print("\n-- Settings sliders drive the buses")
	var s := user_settings
	s.sfx_volume = 0.5
	s.ui_volume = 0.25
	s.ambience_volume = 0.0
	s.music_volume = 0.8
	s.master_volume = 0.9
	_check(is_equal_approx(AudioServer.get_bus_volume_linear(AudioServer.get_bus_index("SFX")), 0.5), "sfx_volume -> SFX bus")
	_check(is_equal_approx(AudioServer.get_bus_volume_linear(AudioServer.get_bus_index("UI")), 0.25), "ui_volume -> UI bus")
	_check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Ambience")), "ambience_volume 0 mutes the Ambience bus")
	_check(is_equal_approx(AudioServer.get_bus_volume_linear(AudioServer.get_bus_index("Music")), 0.8), "music_volume -> Music bus")
	_check(is_equal_approx(AudioServer.get_bus_volume_linear(AudioServer.get_bus_index("Master")), 0.9), "master_volume -> Master bus")
	s.reset_to_defaults()
	_check(not AudioServer.is_bus_mute(AudioServer.get_bus_index("Ambience"))
			and is_equal_approx(AudioServer.get_bus_volume_linear(AudioServer.get_bus_index("Ambience")), 0.7),
			"reset restores the buses")
