## Headless test for Sprint 4.3 — UserSettings (the `Settings` autoload): defaults, load and
## save, bad values, the `changed` signal, look_delta, and that tests never touch the real
## user://settings.cfg.
## Run with godot/tests/run_all.sh, or alone from the repository root (after an --import pass):
##   <godot> --headless --path godot/ --script res://tests/settings_test.gd
## Exits non-zero if any check fails. Helpers live in test_base.gd.

extends "res://tests/test_base.gd"

const REAL_PATH := UserSettings.DEFAULT_PATH

var scratch_path: String = ""
var real_mtime: int = -1


func _run() -> void:
	scratch_path = "user://settings_test_%d_scratch.cfg" % OS.get_process_id()
	if FileAccess.file_exists(REAL_PATH):
		real_mtime = FileAccess.get_modified_time(REAL_PATH)
	await _frames(2)  # let the autoload's _ready load from the redirected path

	_test_autoload_isolated()
	_test_defaults_and_missing_file()
	_test_round_trip()
	_test_bad_values()
	_test_changed_signal()
	_test_look_delta()
	_test_channel_volumes()
	_test_real_file_untouched()
	if FileAccess.file_exists(scratch_path):
		DirAccess.remove_absolute(scratch_path)
	_finish()


func _fresh() -> UserSettings:
	var s := UserSettings.new()
	s.path = scratch_path
	return s


func _test_autoload_isolated() -> void:
	print("\n-- The autoload is redirected for tests")
	_check(user_settings != null, "Settings autoload exists")
	if not user_settings:
		return
	_check(user_settings.path != UserSettings.DEFAULT_PATH, "autoload path is not the real file (%s)" % user_settings.path)
	_check(user_settings.path == settings_path and settings_path.contains(str(OS.get_process_id())), "autoload path is this process's test file")
	_check(is_equal_approx(user_settings.mouse_sensitivity, 1.0) and not user_settings.invert_y
			and is_equal_approx(user_settings.fov, 80.0), "autoload starts at the defaults")


func _test_defaults_and_missing_file() -> void:
	print("\n-- Defaults; a missing file gives the defaults")
	var s := _fresh()
	_check(is_equal_approx(s.mouse_sensitivity, 1.0), "mouse_sensitivity defaults to 1.0")
	_check(not s.invert_y, "invert_y defaults to off")
	_check(is_equal_approx(s.fov, 80.0), "fov defaults to 80")
	_check(is_equal_approx(s.master_volume, 1.0), "master_volume defaults to 1.0")
	_check(not s.fullscreen, "fullscreen defaults to off")
	s.fov = 95.0
	var err := s.load_from_disk("user://settings_test_%d_missing.cfg" % OS.get_process_id())
	_check(err == ERR_FILE_NOT_FOUND, "loading a missing file reports ERR_FILE_NOT_FOUND (%s)" % error_string(err))
	_check(is_equal_approx(s.fov, 80.0), "loading a missing file restores the defaults")
	s.free()


func _test_round_trip() -> void:
	print("\n-- Save and load round trip")
	var s := _fresh()
	s.mouse_sensitivity = 2.25
	s.invert_y = true
	s.fov = 95.0
	s.master_volume = 0.4
	s.fullscreen = true
	_check(s.save_to_disk() == OK, "save_to_disk() succeeds")
	var cfg := ConfigFile.new()
	_check(cfg.load(scratch_path) == OK, "the saved file is a valid ConfigFile")
	_check(cfg.get_value("meta", "version", 0) == UserSettings.VERSION, "[meta] version = %d" % UserSettings.VERSION)
	_check(cfg.has_section_key("input", "mouse_sensitivity") and cfg.has_section_key("input", "invert_y"), "[input] has mouse_sensitivity and invert_y")
	_check(cfg.has_section_key("video", "fov") and cfg.has_section_key("video", "fullscreen"), "[video] has fov and fullscreen")
	_check(cfg.has_section_key("audio", "master_volume"), "[audio] has master_volume")

	var t := _fresh()
	_check(t.load_from_disk() == OK, "load_from_disk() succeeds")
	_check(is_equal_approx(t.mouse_sensitivity, 2.25) and t.invert_y and is_equal_approx(t.fov, 95.0)
			and is_equal_approx(t.master_volume, 0.4) and t.fullscreen, "every value survives the round trip")
	t.reset_to_defaults()
	_check(is_equal_approx(t.mouse_sensitivity, 1.0) and not t.invert_y and is_equal_approx(t.fov, 80.0)
			and is_equal_approx(t.master_volume, 1.0) and not t.fullscreen, "reset_to_defaults() restores every default")
	s.free()
	t.free()


func _test_bad_values() -> void:
	print("\n-- Out-of-range values are clamped, wrong types and corrupt files give the defaults")
	var cfg := ConfigFile.new()
	cfg.set_value("meta", "version", UserSettings.VERSION)
	cfg.set_value("input", "mouse_sensitivity", 50.0)
	cfg.set_value("input", "invert_y", "yes")
	cfg.set_value("video", "fov", 10)
	cfg.set_value("video", "fullscreen", 1)
	cfg.set_value("audio", "master_volume", -2.0)
	cfg.save(scratch_path)
	var s := _fresh()
	s.load_from_disk()
	_check(is_equal_approx(s.mouse_sensitivity, UserSettings.SENSITIVITY_MAX), "sensitivity 50 clamped to %.1f (%.2f)" % [UserSettings.SENSITIVITY_MAX, s.mouse_sensitivity])
	_check(is_equal_approx(s.fov, UserSettings.FOV_MIN), "fov 10 (an int) clamped to %d (%.1f)" % [int(UserSettings.FOV_MIN), s.fov])
	_check(is_equal_approx(s.master_volume, 0.0), "volume -2 clamped to 0 (%.2f)" % s.master_volume)
	_check(not s.invert_y, "invert_y = \"yes\" (a string) falls back to the default")
	_check(not s.fullscreen, "fullscreen = 1 (not a bool) falls back to the default")

	cfg = ConfigFile.new()
	cfg.set_value("video", "fov", "wide")
	cfg.save(scratch_path)
	s.load_from_disk()
	_check(is_equal_approx(s.fov, 80.0), "fov = \"wide\" falls back to the default")

	s.mouse_sensitivity = 0.0
	_check(is_equal_approx(s.mouse_sensitivity, UserSettings.SENSITIVITY_MIN), "setter clamps sensitivity 0 up to %.1f" % UserSettings.SENSITIVITY_MIN)
	s.fov = 500.0
	_check(is_equal_approx(s.fov, UserSettings.FOV_MAX), "setter clamps fov 500 down to %d" % int(UserSettings.FOV_MAX))

	var file := FileAccess.open(scratch_path, FileAccess.WRITE)
	file.store_string("this is [not a valid = config file\n\"")
	file.close()
	print("  (the ConfigFile parse error printed next is expected)")
	var err := s.load_from_disk()
	_check(err != OK, "a corrupt file reports an error (%s)" % error_string(err))
	_check(is_equal_approx(s.mouse_sensitivity, 1.0) and is_equal_approx(s.fov, 80.0), "a corrupt file gives the defaults")
	s.free()


func _test_changed_signal() -> void:
	print("\n-- `changed` fires once per real change, once per batch")
	var s := _fresh()
	var count := [0]
	s.changed.connect(func() -> void: count[0] += 1)
	s.fov = 90.0
	_check(count[0] == 1, "setting a new value emits once (%d)" % count[0])
	s.fov = 90.0
	_check(count[0] == 1, "setting the same value emits nothing (%d)" % count[0])
	s.mouse_sensitivity = 50.0
	s.mouse_sensitivity = 60.0  # clamps to the same maximum
	_check(count[0] == 2, "a value clamped to the current one emits nothing (%d)" % count[0])
	s.invert_y = true
	s.master_volume = 0.5
	_check(count[0] == 4, "each field emits on its own change (%d)" % count[0])
	s.reset_to_defaults()
	_check(count[0] == 5, "reset_to_defaults() emits once for the batch (%d)" % count[0])
	s.reset_to_defaults()
	_check(count[0] == 5, "resetting defaults to defaults emits nothing (%d)" % count[0])
	s.fov = 70.0
	s.invert_y = true
	s.save_to_disk()
	s.reset_to_defaults()
	count[0] = 0
	s.load_from_disk()
	_check(count[0] == 1, "load_from_disk() changing two fields emits once (%d)" % count[0])
	s.load_from_disk()
	_check(count[0] == 1, "loading the same values again emits nothing (%d)" % count[0])
	s.free()


func _test_look_delta() -> void:
	print("\n-- look_delta scales and inverts")
	var s := _fresh()
	var rel := Vector2(10.0, -4.0)
	_check(s.look_delta(rel).is_equal_approx(rel), "1.0×, not inverted: unchanged %s" % s.look_delta(rel))
	s.mouse_sensitivity = 2.0
	_check(s.look_delta(rel).is_equal_approx(Vector2(20.0, -8.0)), "2.0× doubles both axes %s" % s.look_delta(rel))
	s.invert_y = true
	_check(s.look_delta(rel).is_equal_approx(Vector2(20.0, 8.0)), "invert_y flips only Y %s" % s.look_delta(rel))
	s.free()


func _test_channel_volumes() -> void:
	print("\n-- Channel volumes: defaults, clamp, persistence, buses, changed")
	var s := _fresh()
	_check(is_equal_approx(s.sfx_volume, 1.0) and is_equal_approx(s.ui_volume, 1.0)
			and is_equal_approx(s.ambience_volume, 0.7) and is_equal_approx(s.music_volume, 0.7),
			"channel defaults are sfx 1.0, ui 1.0, ambience 0.7, music 0.7")
	s.sfx_volume = 2.0
	s.ui_volume = -1.0
	_check(is_equal_approx(s.sfx_volume, 1.0) and is_equal_approx(s.ui_volume, 0.0), "setters clamp to 0..1")
	s.sfx_volume = 0.5
	s.ui_volume = 0.25
	s.ambience_volume = 0.4
	s.music_volume = 0.3
	for pair: Array in [["SFX", 0.5], ["UI", 0.25], ["Ambience", 0.4], ["Music", 0.3]]:
		var bus := AudioServer.get_bus_index(pair[0])
		_check(bus >= 0 and is_equal_approx(AudioServer.get_bus_volume_linear(bus), pair[1]),
				"%s bus follows its volume (%.2f)" % [pair[0], pair[1]])
	s.ui_volume = 0.0
	_check(AudioServer.is_bus_mute(AudioServer.get_bus_index("UI")), "volume 0 mutes the UI bus")
	s.ui_volume = 0.25
	_check(s.save_to_disk() == OK, "save with channel volumes")
	var cfg := ConfigFile.new()
	cfg.load(scratch_path)
	_check(cfg.has_section_key("audio", "sfx_volume") and cfg.has_section_key("audio", "ui_volume")
			and cfg.has_section_key("audio", "ambience_volume") and cfg.has_section_key("audio", "music_volume"),
			"[audio] has all four channel volumes")
	var t := _fresh()
	var count := [0]
	t.changed.connect(func() -> void: count[0] += 1)
	t.load_from_disk()
	_check(is_equal_approx(t.sfx_volume, 0.5) and is_equal_approx(t.ui_volume, 0.25)
			and is_equal_approx(t.ambience_volume, 0.4) and is_equal_approx(t.music_volume, 0.3),
			"channel volumes survive the round trip")
	_check(count[0] == 1, "the load emits changed once (%d)" % count[0])
	t.reset_to_defaults()
	_check(is_equal_approx(t.sfx_volume, 1.0) and is_equal_approx(t.ambience_volume, 0.7)
			and is_equal_approx(t.music_volume, 0.7), "reset_to_defaults() restores the channel defaults")
	_check(is_equal_approx(AudioServer.get_bus_volume_linear(AudioServer.get_bus_index("SFX")), 1.0),
			"reset applies the defaults to the buses")
	_check(count[0] == 2, "the reset emits changed once more (%d)" % count[0])
	var u := _fresh()
	u.music_volume = 0.1
	var before: int = count[0]
	u.free()
	s.free()
	t.free()
	_check(count[0] == before, "freeing a settings object emits nothing")
	user_settings.reset_to_defaults()


func _test_real_file_untouched() -> void:
	print("\n-- The real settings file is never written")
	if real_mtime < 0:
		_check(not FileAccess.file_exists(REAL_PATH), "no user://settings.cfg was created")
	else:
		_check(FileAccess.get_modified_time(REAL_PATH) == real_mtime, "user://settings.cfg modification time unchanged")
