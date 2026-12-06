## UserSettings — the player's preferences (autoload `Settings`), kept in user://settings.cfg.
## Holds no match state. Each field clamps on set and emits `changed` only when its value
## really changes; load_from_disk() and reset_to_defaults() emit it once for the whole batch.
## fullscreen and master_volume take effect as soon as they are set.
##
## File layout: [meta] version, [input] mouse_sensitivity + invert_y, [video] fov + fullscreen,
## [audio] master_volume, sfx_volume, ui_volume, ambience_volume, music_volume (each drives the
## audio bus of the same name, see default_bus_layout.tres). A missing or corrupt file gives the defaults; a value of the wrong
## type gives that field's default, an out-of-range one is clamped.
##
## Reach it with UserSettings.get_instance(), not the bare `Settings` name: headless `--script`
## test runs compile every class script before autoload names exist, so `Settings.x` fails.

class_name UserSettings
extends Node

signal changed  ## Once per effective change, or once per load/reset batch

const DEFAULT_PATH := "user://settings.cfg"
const VERSION: int = 1
const AUTOLOAD_NAME := "Settings"

const SENSITIVITY_MIN: float = 0.1
const SENSITIVITY_MAX: float = 3.0
const FOV_MIN: float = 60.0
const FOV_MAX: float = 100.0

const DEFAULT_MOUSE_SENSITIVITY: float = 1.0
const DEFAULT_INVERT_Y: bool = false
const DEFAULT_FOV: float = 80.0
const DEFAULT_MASTER_VOLUME: float = 1.0
const DEFAULT_SFX_VOLUME: float = 1.0
const DEFAULT_UI_VOLUME: float = 1.0
const DEFAULT_AMBIENCE_VOLUME: float = 0.7
const DEFAULT_MUSIC_VOLUME: float = 0.7
const DEFAULT_FULLSCREEN: bool = false

var path: String = DEFAULT_PATH  ## Where load_from_disk()/save_to_disk() go by default (tests redirect it)

## Multiplier on each controller's tuned look speed (1.0 = as tuned)
var mouse_sensitivity: float = DEFAULT_MOUSE_SENSITIVITY:
	set(value):
		var v := clampf(value, SENSITIVITY_MIN, SENSITIVITY_MAX) if not is_nan(value) else DEFAULT_MOUSE_SENSITIVITY
		if v == mouse_sensitivity:
			return
		mouse_sensitivity = v
		_on_field_changed()

var invert_y: bool = DEFAULT_INVERT_Y:
	set(value):
		if value == invert_y:
			return
		invert_y = value
		_on_field_changed()

## Vertical field of view in degrees, like Camera3D.fov (keep_height)
var fov: float = DEFAULT_FOV:
	set(value):
		var v := clampf(value, FOV_MIN, FOV_MAX) if not is_nan(value) else DEFAULT_FOV
		if v == fov:
			return
		fov = v
		_on_field_changed()

## Linear 0–1 on the Master bus; 0 mutes it
var master_volume: float = DEFAULT_MASTER_VOLUME:
	set(value):
		var v := clampf(value, 0.0, 1.0) if not is_nan(value) else DEFAULT_MASTER_VOLUME
		if v == master_volume:
			return
		master_volume = v
		if not _batch:
			_apply_audio()
		_on_field_changed()

## Linear 0–1 on the SFX bus (weapons, impacts, engines, foley); 0 mutes it
var sfx_volume: float = DEFAULT_SFX_VOLUME:
	set(value):
		var v := clampf(value, 0.0, 1.0) if not is_nan(value) else DEFAULT_SFX_VOLUME
		if v == sfx_volume:
			return
		sfx_volume = v
		if not _batch:
			_apply_audio()
		_on_field_changed()

## Linear 0–1 on the UI bus (clicks, flag and resupply cues); 0 mutes it
var ui_volume: float = DEFAULT_UI_VOLUME:
	set(value):
		var v := clampf(value, 0.0, 1.0) if not is_nan(value) else DEFAULT_UI_VOLUME
		if v == ui_volume:
			return
		ui_volume = v
		if not _batch:
			_apply_audio()
		_on_field_changed()

## Linear 0–1 on the Ambience bus (desert wind); 0 mutes it
var ambience_volume: float = DEFAULT_AMBIENCE_VOLUME:
	set(value):
		var v := clampf(value, 0.0, 1.0) if not is_nan(value) else DEFAULT_AMBIENCE_VOLUME
		if v == ambience_volume:
			return
		ambience_volume = v
		if not _batch:
			_apply_audio()
		_on_field_changed()

## Linear 0–1 on the Music bus (no music shipped yet); 0 mutes it
var music_volume: float = DEFAULT_MUSIC_VOLUME:
	set(value):
		var v := clampf(value, 0.0, 1.0) if not is_nan(value) else DEFAULT_MUSIC_VOLUME
		if v == music_volume:
			return
		music_volume = v
		if not _batch:
			_apply_audio()
		_on_field_changed()

## Fullscreen, else the project's maximized window
var fullscreen: bool = DEFAULT_FULLSCREEN:
	set(value):
		if value == fullscreen:
			return
		fullscreen = value
		if not _batch:
			_apply_window()
		_on_field_changed()

var _batch: bool = false
var _batch_before: Array = []  ## The values when the batch began


## The `Settings` autoload, or null when it isn't loaded. It exists (not yet ready) even in a
## test's SceneTree._initialize().
static func get_instance() -> UserSettings:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null(AUTOLOAD_NAME) as UserSettings


func _ready() -> void:
	load_from_disk()
	apply()


## Reads the settings from `from_path` (default: `path`). Every field starts from its default,
## so a missing or corrupt file leaves the defaults. Returns the ConfigFile error (OK if read).
func load_from_disk(from_path: String = "") -> Error:
	var cfg := ConfigFile.new()
	var err := cfg.load(path if from_path.is_empty() else from_path)
	_begin_batch()
	_set_defaults()
	if err == OK:
		mouse_sensitivity = _read_float(cfg, "input", "mouse_sensitivity", DEFAULT_MOUSE_SENSITIVITY)
		invert_y = _read_bool(cfg, "input", "invert_y", DEFAULT_INVERT_Y)
		fov = _read_float(cfg, "video", "fov", DEFAULT_FOV)
		fullscreen = _read_bool(cfg, "video", "fullscreen", DEFAULT_FULLSCREEN)
		master_volume = _read_float(cfg, "audio", "master_volume", DEFAULT_MASTER_VOLUME)
		sfx_volume = _read_float(cfg, "audio", "sfx_volume", DEFAULT_SFX_VOLUME)
		ui_volume = _read_float(cfg, "audio", "ui_volume", DEFAULT_UI_VOLUME)
		ambience_volume = _read_float(cfg, "audio", "ambience_volume", DEFAULT_AMBIENCE_VOLUME)
		music_volume = _read_float(cfg, "audio", "music_volume", DEFAULT_MUSIC_VOLUME)
	_end_batch()
	return err


## Writes the settings to `to_path` (default: `path`).
func save_to_disk(to_path: String = "") -> Error:
	var cfg := ConfigFile.new()
	cfg.set_value("meta", "version", VERSION)
	cfg.set_value("input", "mouse_sensitivity", mouse_sensitivity)
	cfg.set_value("input", "invert_y", invert_y)
	cfg.set_value("video", "fov", fov)
	cfg.set_value("video", "fullscreen", fullscreen)
	cfg.set_value("audio", "master_volume", master_volume)
	cfg.set_value("audio", "sfx_volume", sfx_volume)
	cfg.set_value("audio", "ui_volume", ui_volume)
	cfg.set_value("audio", "ambience_volume", ambience_volume)
	cfg.set_value("audio", "music_volume", music_volume)
	return cfg.save(path if to_path.is_empty() else to_path)


func reset_to_defaults() -> void:
	_begin_batch()
	_set_defaults()
	_end_batch()


## Applies the window mode and the bus volumes. Window calls are skipped in headless runs.
func apply() -> void:
	_apply_window()
	_apply_audio()


## Mouse motion scaled by the sensitivity multiplier, Y flipped when invert_y is on. Each
## controller multiplies the result by its own tuned base sensitivity.
func look_delta(relative: Vector2) -> Vector2:
	return Vector2(relative.x, relative.y * (-1.0 if invert_y else 1.0)) * mouse_sensitivity


# --- Internals ---

func _set_defaults() -> void:
	mouse_sensitivity = DEFAULT_MOUSE_SENSITIVITY
	invert_y = DEFAULT_INVERT_Y
	fov = DEFAULT_FOV
	fullscreen = DEFAULT_FULLSCREEN
	master_volume = DEFAULT_MASTER_VOLUME
	sfx_volume = DEFAULT_SFX_VOLUME
	ui_volume = DEFAULT_UI_VOLUME
	ambience_volume = DEFAULT_AMBIENCE_VOLUME
	music_volume = DEFAULT_MUSIC_VOLUME


func _on_field_changed() -> void:
	if not _batch:
		changed.emit()


func _values() -> Array:
	return [mouse_sensitivity, invert_y, fov, master_volume, sfx_volume, ui_volume,
			ambience_volume, music_volume, fullscreen]


func _begin_batch() -> void:
	_batch = true
	_batch_before = _values()


## Ends a load or reset: applies and emits `changed` once, only if the values really differ.
func _end_batch() -> void:
	_batch = false
	if _values() != _batch_before:
		apply()
		changed.emit()


func _apply_window() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var current := DisplayServer.window_get_mode()
	var is_full := current == DisplayServer.WINDOW_MODE_FULLSCREEN or current == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	if fullscreen and not is_full:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	elif not fullscreen and is_full:
		# Leave a windowed size alone (e.g. --resolution runs); only come back out of fullscreen
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)


func _apply_audio() -> void:
	_apply_bus("Master", master_volume)
	_apply_bus("SFX", sfx_volume)
	_apply_bus("UI", ui_volume)
	_apply_bus("Ambience", ambience_volume)
	_apply_bus("Music", music_volume)


static func _apply_bus(bus_name: String, linear: float) -> void:
	var bus := AudioServer.get_bus_index(bus_name)
	if bus < 0:
		return
	AudioServer.set_bus_volume_linear(bus, linear)
	AudioServer.set_bus_mute(bus, linear <= 0.0)


static func _read_float(cfg: ConfigFile, section: String, key: String, default_value: float) -> float:
	var v: Variant = cfg.get_value(section, key, default_value)
	if v is float or v is int:
		return float(v)
	return default_value


static func _read_bool(cfg: ConfigFile, section: String, key: String, default_value: bool) -> bool:
	var v: Variant = cfg.get_value(section, key, default_value)
	return v if v is bool else default_value
