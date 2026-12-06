extends Node
## Persistent, validated local settings. Saved only in user://.

signal setting_changed(key: StringName, value: Variant)
signal settings_saved

const SAVE_PATH := "user://fighting_go_settings.cfg"
const SECTION := "settings"
const DEFAULTS := {
	"graphics_quality": 0,
	"resolution_scale": 0.65,
	"master_volume": 0.8,
	"music_volume": 0.55,
	"sfx_volume": 0.85,
	"ambient_volume": 0.5,
	"camera_sensitivity": 1.0,
	"control_sensitivity": 1.0,
	"preferred_camera": 0,
	"control_layout": 0,
	"left_handed": false,
	"show_fps": false,
}

var values: Dictionary = {}
var _config := ConfigFile.new()

func _ready() -> void:
	values = DEFAULTS.duplicate(true)
	load_settings()
	apply_all()

func load_settings() -> void:
	var error := _config.load(SAVE_PATH)
	if error != OK and error != ERR_FILE_NOT_FOUND:
		push_warning("Settings could not be read; safe defaults will be used: %s" % error_string(error))
	for key: String in DEFAULTS:
		var default_value: Variant = DEFAULTS[key]
		var loaded: Variant = _config.get_value(SECTION, key, default_value)
		values[key] = _validated(key, loaded, default_value)
	# A missing/corrupt file is safely replaced on the next save.
	if error == ERR_FILE_NOT_FOUND:
		save_settings()

func save_settings() -> void:
	for key: String in values:
		_config.set_value(SECTION, key, values[key])
	var error := _config.save(SAVE_PATH)
	if error != OK:
		push_error("Unable to save settings: %s" % error_string(error))
	else:
		settings_saved.emit()

func get_setting(key: StringName, fallback: Variant = null) -> Variant:
	if values.has(String(key)):
		return values[String(key)]
	return fallback

func set_setting(key: StringName, value: Variant, save_now: bool = true) -> void:
	var text_key := String(key)
	if not DEFAULTS.has(text_key):
		push_warning("Ignored unknown setting: %s" % text_key)
		return
	values[text_key] = _validated(text_key, value, DEFAULTS[text_key])
	apply_key(text_key)
	setting_changed.emit(key, values[text_key])
	if save_now:
		save_settings()

func reset_defaults() -> void:
	values = DEFAULTS.duplicate(true)
	apply_all()
	save_settings()
	for key: String in values:
		setting_changed.emit(StringName(key), values[key])

func apply_all() -> void:
	_apply_audio()
	_apply_video()

func apply_key(key: String) -> void:
	if key.ends_with("volume"):
		_apply_audio()
	elif key in ["graphics_quality", "resolution_scale"]:
		_apply_video()

func _apply_audio() -> void:
	_set_bus_volume("Master", float(values["master_volume"]))
	_set_bus_volume("Music", float(values["music_volume"]))
	_set_bus_volume("SFX", float(values["sfx_volume"]))
	_set_bus_volume("Ambient", float(values["ambient_volume"]))

func _set_bus_volume(bus_name: String, linear: float) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index >= 0:
		AudioServer.set_bus_volume_db(index, linear_to_db(clampf(linear, 0.0001, 1.0)))
		AudioServer.set_bus_mute(index, linear <= 0.001)

func _apply_video() -> void:
	if not is_inside_tree():
		return
	var viewport := get_viewport()
	if viewport == null:
		return
	viewport.scaling_3d_scale = clampf(float(values["resolution_scale"]), 0.5, 0.70)
	match int(values["graphics_quality"]):
		0:
			viewport.msaa_3d = Viewport.MSAA_DISABLED
			viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
		1:
			viewport.msaa_3d = Viewport.MSAA_2X
			viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
		_:
			viewport.msaa_3d = Viewport.MSAA_4X
			viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED

func _validated(key: String, value: Variant, fallback: Variant) -> Variant:
	match key:
		"graphics_quality":
			if typeof(value) in [TYPE_INT, TYPE_FLOAT]:
				return clampi(int(value), 0, 2)
		"resolution_scale":
			if typeof(value) in [TYPE_INT, TYPE_FLOAT]:
				return snappedf(clampf(float(value), 0.5, 1.0), 0.05)
		"master_volume", "music_volume", "sfx_volume", "ambient_volume":
			if typeof(value) in [TYPE_INT, TYPE_FLOAT]:
				return clampf(float(value), 0.0, 1.0)
		"camera_sensitivity", "control_sensitivity":
			if typeof(value) in [TYPE_INT, TYPE_FLOAT]:
				return clampf(float(value), 0.2, 2.5)
		"preferred_camera":
			if typeof(value) in [TYPE_INT, TYPE_FLOAT]:
				return clampi(int(value), 0, 1)
		"control_layout":
			if typeof(value) in [TYPE_INT, TYPE_FLOAT]:
				return clampi(int(value), 0, 1)
		"left_handed", "show_fps":
			if typeof(value) == TYPE_BOOL:
				return value
	return fallback