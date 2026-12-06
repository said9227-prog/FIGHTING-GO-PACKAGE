extends CanvasLayer
## Persistent graphics/audio/control settings screen.
signal closed

var _controls: Dictionary = {}
var _value_labels: Dictionary = {}

func _ready() -> void:
	layer = 30
	var shade := ColorRect.new()
	shade.color = Color(0.01, 0.015, 0.012, 0.9)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := UIStyle.panel()
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(minf(get_viewport().get_visible_rect().size.x - 40.0, 650), 0)
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	box.add_child(UIStyle.label("SETTINGS", 30))
	_add_quality(box)
	_add_slider(box, "Resolution scale", "resolution_scale", 0.5, 1.0, 0.05)
	_add_slider(box, "Master volume", "master_volume", 0.0, 1.0, 0.05)
	_add_slider(box, "Music volume", "music_volume", 0.0, 1.0, 0.05)
	_add_slider(box, "SFX volume", "sfx_volume", 0.0, 1.0, 0.05)
	_add_slider(box, "Ambient volume", "ambient_volume", 0.0, 1.0, 0.05)
	_add_slider(box, "Camera sensitivity", "camera_sensitivity", 0.2, 2.5, 0.05)
	_add_slider(box, "Touch sensitivity", "control_sensitivity", 0.2, 2.5, 0.05)
	_add_option(box, "Preferred camera", "preferred_camera", ["First person", "Third person"])
	_add_option(box, "Control layout", "control_layout", ["Standard", "Left-handed / mirrored"])
	var fps_toggle := CheckButton.new()
	fps_toggle.text = "Show FPS counter"
	fps_toggle.button_pressed = bool(SaveManager.get_setting("show_fps", false))
	_controls["show_fps"] = fps_toggle
	box.add_child(fps_toggle)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	buttons.add_theme_constant_override("separation", 12)
	box.add_child(buttons)
	var reset := UIStyle.button("RESET", Vector2(120, 58))
	reset.pressed.connect(_reset)
	buttons.add_child(reset)
	var save := UIStyle.button("SAVE", Vector2(150, 58))
	save.pressed.connect(_save_and_close)
	buttons.add_child(save)

func _add_quality(parent: VBoxContainer) -> void:
	_add_option(parent, "Graphics quality", "graphics_quality", ["Low", "Medium", "High"])

func _add_option(parent: VBoxContainer, title: String, key: String, options: Array[String]) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	var label := UIStyle.label(title, 18)
	label.custom_minimum_size.x = 245
	row.add_child(label)
	var option := OptionButton.new()
	option.custom_minimum_size = Vector2(290, 48)
	for item: String in options:
		option.add_item(item)
	option.select(clampi(int(SaveManager.get_setting(key, 0)), 0, options.size() - 1))
	row.add_child(option)
	_controls[key] = option
	parent.add_child(row)

func _add_slider(parent: VBoxContainer, title: String, key: String, minimum: float, maximum: float, step: float) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var label := UIStyle.label(title, 17)
	label.custom_minimum_size.x = 215
	row.add_child(label)
	var slider := HSlider.new()
	slider.min_value = minimum
	slider.max_value = maximum
	slider.step = step
	slider.custom_minimum_size = Vector2(250, 36)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.value = float(SaveManager.get_setting(key, minimum))
	row.add_child(slider)
	var value_label := UIStyle.label("", 16)
	value_label.custom_minimum_size.x = 58
	row.add_child(value_label)
	_controls[key] = slider
	_value_labels[key] = value_label
	_update_value_label(key)
	slider.value_changed.connect(func(_value: float) -> void:
		_update_value_label(key)
	)
	parent.add_child(row)

func _update_value_label(key: String) -> void:
	var slider := _controls[key] as HSlider
	_value_labels[key].text = "%.2f" % slider.value

func _save_and_close() -> void:
	for key: String in _controls:
		var control: Control = _controls[key]
		if control is HSlider:
			SaveManager.set_setting(key, (control as HSlider).value, false)
		elif control is OptionButton:
			SaveManager.set_setting(key, (control as OptionButton).selected, false)
		elif control is CheckButton:
			SaveManager.set_setting(key, (control as CheckButton).button_pressed, false)
	SaveManager.save_settings()
	GameManager.apply_graphics()
	EffectsManager.play_ui_click()
	closed.emit()
	hide()

func _reset() -> void:
	SaveManager.reset_defaults()
	GameManager.apply_graphics()
	EffectsManager.play_ui_click()
	closed.emit()
	hide()

func show_menu() -> void:
	show()